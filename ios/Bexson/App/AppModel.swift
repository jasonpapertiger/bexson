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

    /// Open to-dos due today or overdue, most urgent first.
    var dueNow: [Todo] {
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
        return todos
            .filter { !$0.isDone && ($0.due.map { $0 < endOfToday } ?? false) }
            .sorted { $0.urgencyKey < $1.urgencyKey }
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
        self.userID = userID
        await loadAll()
        if client != nil, me == nil, errorMessage == nil {
            // Signed in, but not linked to a parent in this family.
            authState = .notAllowed
            try? await client?.auth.signOut()
            return
        }
        authState = .signedIn
    }

    private func resetData() {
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
            self.todos = try await todos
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

    func refreshAvatarURLs() async {
        guard let client else { return }
        var urls: [UUID: URL] = [:]
        for person in people {
            guard let path = person.avatarPath, !path.isEmpty else { continue }
            if let url = try? await client.storage.from(StoragePaths.avatarBucket).createSignedURL(path: path, expiresIn: 3600) {
                urls[person.id] = url
            }
        }
        avatarURLs = urls
    }

    func report(_ error: Error, _ message: String) {
        errorMessage = message
    }
}
