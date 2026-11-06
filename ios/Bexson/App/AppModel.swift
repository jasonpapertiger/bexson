import Foundation
import Observation
import Supabase

/// App-wide state: auth, the family, lists, to-dos and Bexson's open questions.
/// With `client == nil` (previews), every change is applied locally only.
@Observable
@MainActor
final class AppModel {
    enum AuthState: Equatable {
        case loading
        case signedOut
        case signedIn
        /// Signed in with Apple, but the account isn't on this family's allowlist.
        case notAllowed
    }

    let client: SupabaseClient?

    var authState: AuthState
    var authMessage: String?
    var userID: UUID?
    var householdID: UUID?

    var people: [Person] = []
    var lists: [TodoList] = []
    var todos: [Todo] = []
    var questions: [MemoryQuestion] = []
    var avatarURLs: [UUID: URL] = [:]

    var isLoading = false
    var errorMessage: String?

    /// Debounced saves while a to-do is being typed into.
    @ObservationIgnored var pendingSaves: [UUID: Task<Void, Never>] = [:]
    /// The last save per to-do; the next save waits for it, so saves land in order.
    @ObservationIgnored var saveChains: [UUID: Task<Void, Never>] = [:]
    /// To-dos that exist on the server (so clearing a title can delete the row there too).
    @ObservationIgnored var persistedTodoIDs: Set<UUID> = []
    @ObservationIgnored private var isSigningIn = false
    /// Signed avatar URLs by storage path, reused until they near expiry so images stay cached.
    @ObservationIgnored private var signedAvatars: [String: (url: URL, expires: Date)] = [:]
    /// Bumps on every sign-in so the UI can reset navigation.
    var sessionID = UUID()

    init(client: SupabaseClient?) {
        self.client = client
        self.authState = client == nil ? .signedIn : .loading
    }

    var api: BexsonAPI? {
        guard let client else { return nil }
        return BexsonAPI(baseURL: AppConfig.backendURL, accessToken: { try await client.auth.session.accessToken })
    }

    // MARK: - Lookups

    var me: Person? { people.first { $0.authUserID != nil && $0.authUserID == userID } ?? (client == nil ? people.first : nil) }
    var parents: [Person] { people.filter(\.isParent) }
    var otherParent: Person? { parents.first { $0.id != me?.id } }

    func person(_ id: UUID?) -> Person? {
        guard let id else { return nil }
        return people.first { $0.id == id }
    }

    func list(_ id: UUID?) -> TodoList? {
        guard let id else { return nil }
        return lists.first { $0.id == id }
    }

    func openTodos(in listID: UUID) -> [Todo] {
        todos.filter { $0.listID == listID && !$0.isDone }
    }

    /// Open to-do count per list, in one pass (Home shows a count for every list).
    var openCountsByList: [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for todo in todos where !todo.isDone { counts[todo.listID, default: 0] += 1 }
        return counts
    }

    /// Open to-dos due today or overdue, most urgent first.
    var dueNow: [Todo] {
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
        return todos
            .filter { !$0.isDone && ($0.due.map { $0 < endOfToday } ?? false) }
            .sortedByUrgency()
    }

    var openQuestions: [MemoryQuestion] { questions.filter { $0.status == "open" } }

    /// "Shared with Sam" or "Just me"
    func sharingLine(for list: TodoList) -> String {
        list.isShared ? "Shared with \(otherParent?.displayName ?? "family")" : "Just me"
    }

    // MARK: - Auth

    /// Follows the stored session and auth events for the life of the app.
    func start() async {
        guard let client else { return }
        for await (event, session) in client.auth.authStateChanges {
            switch event {
            case .initialSession:
                if let session, !session.isExpired {
                    await didSignIn(userID: session.user.id)
                } else if session != nil, let refreshed = try? await client.auth.refreshSession() {
                    await didSignIn(userID: refreshed.user.id)
                } else {
                    authState = .signedOut
                }
            case .signedIn:
                if let session, authState != .signedIn { await didSignIn(userID: session.user.id) }
            case .signedOut:
                resetData()
                if authState != .notAllowed { authState = .signedOut }
            default:
                break
            }
        }
    }

    func signInWithApple(idToken: String, nonce: String) async {
        guard let client else { return }
        authMessage = nil
        do {
            let session = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
            )
            await didSignIn(userID: session.user.id)
        } catch {
            if Self.isAllowlistRejection(error) {
                authState = .notAllowed
            } else {
                authMessage = "Sign in didn't work. Please try again."
            }
        }
    }

    func signOut() async {
        try? await client?.auth.signOut()
        resetData()
        authState = .signedOut
    }

    private func didSignIn(userID: UUID) async {
        // signInWithApple and the .signedIn auth event both land here; load once.
        guard !isSigningIn, !(authState == .signedIn && self.userID == userID) else { return }
        isSigningIn = true
        defer { isSigningIn = false }
        self.userID = userID
        await loadAll()
        if client != nil, me == nil, errorMessage == nil {
            // Signed in, but not linked to a parent in this family.
            authState = .notAllowed
            try? await client?.auth.signOut()
            return
        }
        sessionID = UUID()
        authState = .signedIn
    }

    private func resetData() {
        // Chat threads are private to each parent: never carry one over to the next sign-in.
        ChatModel.shared.reset()
        CalendarStore.shared.reset()
        NowPlayingModel.shared.current = nil
        pendingSaves.values.forEach { $0.cancel() }
        pendingSaves = [:]
        saveChains = [:]
        persistedTodoIDs = []
        signedAvatars = [:]
        userID = nil
        householdID = nil
        people = []
        lists = []
        todos = []
        questions = []
        avatarURLs = [:]
    }

    static func isAllowlistRejection(_ error: Error) -> Bool {
        let text = "\(error) \(error.localizedDescription)".lowercased()
        return text.contains("private to one family") || text.contains("signups not allowed")
            || text.contains("hook") || text.contains("403")
    }

    // MARK: - Loading

    func loadAll() async {
        guard let client else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            async let people: [Person] = client.from("people").select().order("sort").execute().value
            async let lists: [TodoList] = client.from("todo_lists").select().order("sort").execute().value
            async let todos: [Todo] = client.from("todos").select().order("sort").execute().value
            async let questions: [MemoryQuestion] = client.from("memory_questions")
                .select("id,kind,status,prompt,options,fact_ids,payload,created_at")
                .eq("status", value: "open")
                .order("created_at")
                .execute().value
            self.people = try await people
            self.lists = try await lists
            // Keep any to-do that's being edited (unsaved typing) instead of the server copy.
            let loaded = try await todos
            let editing = self.todos.filter { pendingSaves[$0.id] != nil }
            let editingIDs = Set(editing.map(\.id))
            self.todos = loaded.filter { !editingIDs.contains($0.id) } + editing
            self.persistedTodoIDs = Set(loaded.map(\.id))
            self.questions = (try? await questions) ?? []
            self.householdID = me?.householdID ?? self.people.first?.householdID
            errorMessage = nil
            await refreshAvatarURLs()
        } catch {
            errorMessage = "Couldn't load the family notebook. Pull to try again."
        }
    }

    func refreshQuestions() async {
        guard let client else { return }
        if let rows: [MemoryQuestion] = try? await client.from("memory_questions")
            .select("id,kind,status,prompt,options,fact_ids,payload,created_at")
            .eq("status", value: "open")
            .order("created_at")
            .execute().value {
            questions = rows
        }
    }

    /// Signs all avatar paths in one request, reusing links that are still good for an hour or more
    /// (same URL means AsyncImage's cache keeps working instead of re-downloading every refresh).
    func refreshAvatarURLs() async {
        guard let client else { return }
        let lifetime = 24 * 3600
        let soon = Date.now.addingTimeInterval(3600)
        let paths = Set(people.compactMap { $0.avatarPath }.filter { !$0.isEmpty })
        let stale = paths.filter { (signedAvatars[$0]?.expires ?? .distantPast) < soon }
        if !stale.isEmpty,
           let results = try? await client.storage.from(StoragePaths.avatarBucket)
               .createSignedURLs(paths: Array(stale), expiresIn: lifetime) {
            let expires = Date.now.addingTimeInterval(TimeInterval(lifetime))
            for result in results {
                if case .success(let path, let url) = result { signedAvatars[path] = (url, expires) }
            }
        }
        var urls: [UUID: URL] = [:]
        for person in people {
            if let path = person.avatarPath, let signed = signedAvatars[path] { urls[person.id] = signed.url }
        }
        if urls != avatarURLs { avatarURLs = urls }
    }

    func report(_ error: Error, _ message: String) {
        errorMessage = message
    }
}
