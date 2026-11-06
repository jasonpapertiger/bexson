import Foundation
import Observation
import Supabase
import UIKit

/// One chat thread: history, streaming replies, attachments.
@Observable
@MainActor
final class ChatModel {
    enum Role: Sendable { case user, assistant }

    struct Item: Identifiable {
        var id = UUID()
        var role: Role
        var text: String
        var date: Date
        var citations: [BexsonAPI.Citation] = []
        var todoIDs: [UUID] = []
        var undoneTodoIDs: Set<UUID> = []
        var memoryUpdates: [BexsonAPI.MemoryUpdate] = []
        var undoneFactIDs: Set<UUID> = []
        var questionIDs: [UUID] = []
        var notices: [String] = []
        var attachmentLabels: [String] = []
        var isStreaming = false
        var error: String?
    }

    struct PendingAttachment: Identifiable, Equatable {
        var id = UUID()
        var label: String
        var attachment: BexsonAPI.Attachment?
        var isUploading: Bool { attachment == nil }
    }

    /// One instance so the conversation survives screen changes.
    static let shared = ChatModel()

    var items: [Item] = []
    var threadID: UUID?
    var draft = ""
    var pending: [PendingAttachment] = []
    var isSending = false
    var hasLoaded = false
    /// A question card the user tapped to answer in their own words.
    var replyingTo: MemoryQuestion?

    private var streamTask: Task<Void, Never>?

    var canSend: Bool {
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !pending.contains(where: \.isUploading)
    }

    // MARK: - History

    /// Loads this parent's one continuous chat (threads are private to their owner): the newest 200 messages.
    func loadLatest(app: AppModel) async {
        guard !hasLoaded, let client = app.client else { return }
        hasLoaded = true
        do {
            let threads: [ChatThread] = try await client.from("chat_threads")
                .select("id,title,updated_at").order("updated_at", ascending: false).limit(1)
                .execute().value
            guard let thread = threads.first else { return }
            let rows: [ChatMessageRow] = try await client.from("chat_messages")
                .select("id,role,text,citations,cards,memory_updates,created_at")
                .eq("thread_id", value: thread.id)
                .order("created_at", ascending: false)
                .limit(200)
                .execute().value
            threadID = thread.id
            items = rows.reversed().map { row in
                Item(id: row.id, role: row.role == "user" ? .user : .assistant, text: row.text,
                     date: row.createdAt ?? .now, citations: row.citations, todoIDs: row.todoIDs,
                     memoryUpdates: row.memoryUpdates)
            }
        } catch {
            hasLoaded = false
        }
    }

    /// Clears everything (sign-out): the next parent must never see this thread.
    func reset() {
        streamTask?.cancel()
        streamTask = nil
        items = []
        threadID = nil
        draft = ""
        pending = []
        replyingTo = nil
        isSending = false
        hasLoaded = false
    }

    /// Starts a free-text reply to one of Bexson's questions.
    func reply(to question: MemoryQuestion) {
        replyingTo = question
    }

    // MARK: - Sending

    func send(app: AppModel) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        guard let api = app.api else {
            // No backend (demo mode or not signed in): say so instead of silently doing nothing.
            items.append(Item(role: .user, text: text, date: .now))
            items.append(Item(role: .assistant, text: "", date: .now,
                              error: "Bexson isn't connected right now. Sign in to chat."))
            draft = ""
            return
        }
        var attachments = pending.compactMap(\.attachment)
        for url in Self.links(in: text) where attachments.count < 5 && !attachments.contains(where: { $0.url == url }) {
            attachments.append(.link(url))
        }
        items.append(Item(role: .user, text: text, date: .now, attachmentLabels: pending.map(\.label)))
        draft = ""
        pending = []
        isSending = true
        let replyID = UUID()
        items.append(Item(id: replyID, role: .assistant, text: "", date: .now, isStreaming: true))

        let request = BexsonAPI.ChatRequest(threadId: threadID, text: String(text.prefix(8000)),
                                            attachments: attachments.isEmpty ? nil : Array(attachments.prefix(5)),
                                            replyToQuestionId: replyingTo?.id)
        replyingTo = nil
        streamTask = Task { [weak self] in
            do {
                for try await event in api.chat(request) {
                    self?.apply(event, to: replyID, app: app)
                }
            } catch is CancellationError {
            } catch {
                self?.update(replyID) { $0.error = error.localizedDescription }
            }
            self?.update(replyID) { item in
                item.isStreaming = false
                if item.text.isEmpty && item.error == nil && item.todoIDs.isEmpty && item.memoryUpdates.isEmpty
                    && item.questionIDs.isEmpty && item.notices.isEmpty {
                    item.error = "No reply came back. Try again in a moment."
                }
            }
            self?.isSending = false
        }
    }

    private func apply(_ event: BexsonAPI.ChatEvent, to id: UUID, app: AppModel) {
        switch event {
        case .notice(let notice):
            update(id) { $0.notices.append(notice.message) }
        case .delta(let text):
            update(id) { $0.text += text }
        case .citation(let citation):
            update(id) { item in
                if !item.citations.contains(where: { $0.n == citation.n }) { item.citations.append(citation) }
            }
        case .todoCard(let card):
            if app.todo(card.id) == nil, let todo = Self.todo(from: card, app: app) {
                app.todos.append(todo)
            }
            update(id) { $0.todoIDs.append(card.id) }
        case .memoryUpdate(let memory):
            update(id) { $0.memoryUpdates.append(memory) }
        case .question(let question):
            if !app.questions.contains(where: { $0.id == question.id }) { app.questions.append(question) }
            update(id) { $0.questionIDs.append(question.id) }
        case .questionResolved(let questionID):
            app.questions.removeAll { $0.id == questionID }
        case .refusal(let message):
            update(id) { item in
                item.text = message
                item.citations = []
            }
        case .error(_, let message):
            update(id) { $0.error = message }
        case .done(_, let threadID, _):
            if let threadID { self.threadID = threadID }
            update(id) { $0.isStreaming = false }
        }
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    // MARK: - Undo

    func undoMemory(_ factID: UUID, in itemID: UUID, app: AppModel) {
        update(itemID) { $0.undoneFactIDs.insert(factID) }
        Task { await app.undoMemoryUpdate(factID) }
    }

    func undoTodo(_ todoID: UUID, in itemID: UUID, app: AppModel) {
        update(itemID) { $0.undoneTodoIDs.insert(todoID) }
        app.undoCreatedTodo(todoID)
    }

    // MARK: - Attachments

    /// Uploads to memory-files/<household>/<uid>/<file> and queues it for the next message.
    func attach(data: Data, kind: String, ext: String, label: String, contentType: String, app: AppModel) async {
        guard pending.count < 5 else {
            app.errorMessage = "Up to 5 attachments per message."
            return
        }
        let placeholder = PendingAttachment(label: label, attachment: nil)
        pending.append(placeholder)
        guard let client = app.client, let household = app.householdID, let user = app.userID else {
            // Previews: pretend the upload worked.
            replacePending(placeholder.id, with: .file(kind: kind, storagePath: "preview/\(label)"))
            return
        }
        do {
            let path = StoragePaths.memoryFile(household: household, user: user, ext: ext)
            try await client.storage.from(StoragePaths.memoryBucket)
                .upload(path, data: data, options: FileOptions(contentType: contentType))
            replacePending(placeholder.id, with: .file(kind: kind, storagePath: path))
        } catch {
            pending.removeAll { $0.id == placeholder.id }
            app.errorMessage = "Couldn't upload \(label.lowercased())."
        }
    }

    func removePending(_ id: UUID) {
        pending.removeAll { $0.id == id }
    }

    private func replacePending(_ id: UUID, with attachment: BexsonAPI.Attachment) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending[index].attachment = attachment
    }

    /// Photos go up as JPEG, at most 2048 px on the long side (backend limit is 5 MB).
    nonisolated static func photoJPEG(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 2048
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.82)
    }

    // MARK: - Helpers

    static func links(in text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap { $0.url }
            .filter { $0.scheme == "https" }
            .map(\.absoluteString)
    }

    static func todo(from card: BexsonAPI.TodoCard, app: AppModel) -> Todo? {
        guard let listID = card.listId ?? app.lists.first?.id else { return nil }
        let remind = card.remindAt.flatMap { try? Date($0, strategy: .iso8601) }
            ?? card.remindAt.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
        return Todo(id: card.id, listID: listID, householdID: app.list(listID)?.householdID ?? app.householdID ?? UUID(),
                    title: card.title, notes: "", dueDate: card.dueDate, remindAt: remind,
                    assigneeID: card.assigneeId, aboutIDs: card.aboutIds ?? [], doneAt: nil, doneBy: nil,
                    sort: 0, createdAt: .now)
    }

    // MARK: - Preview

    static func preview() -> ChatModel {
        let model = ChatModel()
        model.hasLoaded = true
        let cal = Calendar.current
        let at = cal.date(bySettingHour: 9, minute: 38, second: 0, of: .now) ?? .now
        model.items = [
            Item(role: .user, text: "What should Theo bring to soccer on Saturday?", date: at),
            Item(role: .assistant,
                 text: "Shin guards, cleats, and the blue jersey. The team switched to blue in October [F1]. It's Sam's turn to bring orange slices for halftime [F2].\n\nI don't know whether the game moved indoors. Nothing saved mentions it.",
                 date: at,
                 citations: [
                    .init(n: 1, id: "F1", factId: UUID(), sourceId: UUID(), label: "Note by Sam", date: "2026-10-14"),
                    .init(n: 2, id: "F2", factId: UUID(), sourceId: UUID(), label: "Snack schedule", date: "2026-09-02"),
                 ]),
            Item(role: .user, text: "Remind me to sign Theo's field trip form tomorrow night", date: at.addingTimeInterval(120)),
            Item(role: .assistant, text: "Added to Family. Tap to change anything.", date: at.addingTimeInterval(120),
                 todoIDs: [SampleData.todos[1].id],
                 memoryUpdates: [.init(factId: UUID(), statement: "Theo has a field trip on Friday")]),
        ]
        return model
    }
}
