import Foundation
import Supabase

// MARK: - Bexson backend contract (backend/README.md)
//
// Everything the app sends to or reads from the Vercel backend lives in this file.
//
//   POST /api/chat                   {threadId?, text, attachments?, deep?, replyToQuestionId?} → text/event-stream
//                                    events: notice, delta, citation, card, memory_update,
//                                    question, refusal, error, done
//   POST /api/questions/{id}/resolve {choice: <option id>} → {question, memoryUpdates, questions, skipped}
//   POST /api/capture                {kind: text|link|photo|pdf, text?, url?, storagePath?}
//                                    → {sourceId, refused, memoryUpdates, questions, skipped}
//   GET  /api/usage                  → {month, totalUsd, limitUsd, warnRatio, level, byModel, byRoute}
//
// Every request carries the signed-in parent's Supabase JWT as a Bearer token.
// Non-stream errors: HTTP status + {error: {code, message}}; `message` is safe to show.

struct BexsonAPI: Sendable {
    let baseURL: URL
    /// Returns a fresh access token (refreshing the session if needed).
    let accessToken: @Sendable () async throws -> String
    var session: URLSession = .shared

    // MARK: Requests

    struct ChatRequest: Encodable, Sendable {
        var threadId: UUID?
        var text: String
        var attachments: [Attachment]?
        var deep: Bool?
        /// Set when the user is answering one of Bexson's questions in their own words.
        var replyToQuestionId: UUID?
    }

    /// {kind: "photo"|"pdf", storagePath} or {kind: "link", url}. Max 5 per message.
    struct Attachment: Codable, Sendable, Hashable {
        var kind: String
        var storagePath: String?
        var url: String?

        static func file(kind: String, storagePath: String) -> Attachment {
            Attachment(kind: kind, storagePath: storagePath, url: nil)
        }

        static func link(_ url: String) -> Attachment {
            Attachment(kind: "link", storagePath: nil, url: url)
        }
    }

    struct CaptureRequest: Encodable, Sendable {
        /// "text", "link", "photo" or "pdf"
        var kind: String
        var text: String?
        var url: String?
        var storagePath: String?
    }

    // MARK: Shared shapes

    struct Citation: Codable, Sendable, Hashable {
        var n: Int
        /// Marker id as it appears in the text, e.g. "F12".
        var id: String?
        var factId: UUID?
        var sourceId: UUID?
        var label: String
        /// "YYYY-MM-DD"
        var date: String?

        enum CodingKeys: String, CodingKey {
            case n, id, label, date
            case factId = "fact_id"
            case sourceId = "source_id"
        }
    }

    /// A to-do Bexson created (flat `card` event, type "todo").
    struct TodoCard: Codable, Sendable, Hashable {
        var id: UUID
        var listId: UUID?
        var listName: String?
        var title: String
        var dueDate: String?
        var remindAt: String?
        var assigneeId: UUID?
        var aboutIds: [UUID]?

        enum CodingKeys: String, CodingKey {
            case id, title
            case listId = "list_id"
            case listName = "list_name"
            case dueDate = "due_date"
            case remindAt = "remind_at"
            case assigneeId = "assignee_id"
            case aboutIds = "about_ids"
        }
    }

    /// Undo = `update memory_facts set status = 'deleted'` directly via Supabase.
    struct MemoryUpdate: Codable, Sendable, Hashable {
        var factId: UUID
        var statement: String

        enum CodingKeys: String, CodingKey {
            case factId = "fact_id"
            case statement
        }
    }

    struct Notice: Codable, Sendable, Hashable {
        /// budget_warning | budget_limit | attachment_failed
        var kind: String
        var message: String
    }

    struct Skipped: Codable, Sendable, Hashable {
        var statement: String
        var reason: String
    }

    // MARK: Stream events

    enum ChatEvent: Sendable {
        case notice(Notice)
        case delta(String)
        case citation(Citation)
        case todoCard(TodoCard)
        case memoryUpdate(MemoryUpdate)
        case question(Question)
        /// The question this message replied to is now closed.
        case questionResolved(UUID)
        /// Discard the streamed text and show this instead.
        case refusal(String)
        /// The stream ends without `done`.
        case error(code: String, message: String)
        case done(messageId: UUID?, threadId: UUID?, model: String?)
    }

    // MARK: Responses

    struct ResolveResult: Decodable, Sendable {
        var question: Question?
        var memoryUpdates: [MemoryUpdate]
        var questions: [Question]

        enum CodingKeys: String, CodingKey { case question, memoryUpdates, questions }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            question = try? c.decodeIfPresent(Question.self, forKey: .question)
            memoryUpdates = (try? c.decode([MemoryUpdate].self, forKey: .memoryUpdates)) ?? []
            questions = (try? c.decode([Question].self, forKey: .questions)) ?? []
        }
    }

    struct CaptureResult: Decodable, Sendable {
        var sourceId: UUID?
        var refused: Bool
        var memoryUpdates: [MemoryUpdate]
        var questions: [Question]
        var skipped: [Skipped]

        enum CodingKeys: String, CodingKey { case sourceId, refused, memoryUpdates, questions, skipped }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sourceId = try? c.decodeIfPresent(UUID.self, forKey: .sourceId)
            refused = (try? c.decode(Bool.self, forKey: .refused)) ?? false
            memoryUpdates = (try? c.decode([MemoryUpdate].self, forKey: .memoryUpdates)) ?? []
            questions = (try? c.decode([Question].self, forKey: .questions)) ?? []
            skipped = (try? c.decode([Skipped].self, forKey: .skipped)) ?? []
        }
    }

    struct Usage: Decodable, Sendable, Equatable {
        var month: String?
        var totalUsd: Double
        var limitUsd: Double
        var warnRatio: Double
        /// ok | warning | over
        var level: String

        init(month: String? = nil, totalUsd: Double, limitUsd: Double, warnRatio: Double, level: String? = nil) {
            self.month = month
            self.totalUsd = totalUsd
            self.limitUsd = limitUsd
            self.warnRatio = warnRatio
            self.level = level ?? (totalUsd >= limitUsd ? "over" : totalUsd >= limitUsd * warnRatio ? "warning" : "ok")
        }

        enum CodingKeys: String, CodingKey { case month, totalUsd, limitUsd, warnRatio, level }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                month: try? c.decodeIfPresent(String.self, forKey: .month),
                totalUsd: try c.decode(Double.self, forKey: .totalUsd),
                limitUsd: try c.decode(Double.self, forKey: .limitUsd),
                warnRatio: (try? c.decode(Double.self, forKey: .warnRatio)) ?? 0.8,
                level: try? c.decodeIfPresent(String.self, forKey: .level)
            )
        }
    }

    // MARK: - Calls

    /// Streams a chat reply. Cancel the consuming task to stop the stream.
    func chat(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var urlRequest = try await authorizedRequest(path: "api/chat", method: "POST", body: request)
                    urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    urlRequest.timeoutInterval = 180
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        var data = Data()
                        for try await byte in bytes { data.append(byte) }
                        throw Self.error(status: http.statusCode, data: data)
                    }
                    var parser = SSEParser()
                    for try await line in bytes.lines {
                        if let message = parser.feed(line), let event = Self.decodeEvent(message) {
                            continuation.yield(event)
                        }
                    }
                    if let message = parser.flush(), let event = Self.decodeEvent(message) {
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// `choice` is one of the question's option ids. Throws `.server(409, "already_resolved", …)`
    /// when the other parent answered first.
    func resolveQuestion(id: UUID, choice: String) async throws -> ResolveResult {
        struct Body: Encodable { let choice: String }
        return try await send(path: "api/questions/\(id.uuidString.lowercased())/resolve", method: "POST", body: Body(choice: choice))
    }

    func capture(_ body: CaptureRequest) async throws -> CaptureResult {
        try await send(path: "api/capture", method: "POST", body: body)
    }

    func usage() async throws -> Usage {
        try await send(path: "api/usage", method: "GET", body: Optional<String>.none)
    }

    /// "Now on WQXR". Nil means hide the pill (missing, stale, or not music).
    struct NowPlaying: Decodable, Sendable, Equatable {
        var station: String
        var title: String
        var composer: String
        var performer: String?
        var playlistUrl: URL
    }

    func nowPlaying() async throws -> NowPlaying? {
        struct Envelope: Decodable { var nowPlaying: NowPlaying? }
        let envelope: Envelope = try await send(path: "api/now-playing", method: "GET", body: Optional<String>.none)
        return envelope.nowPlaying
    }

    // MARK: - Plumbing

    enum APIError: LocalizedError {
        case server(status: Int, code: String, message: String)
        case badResponse

        var errorDescription: String? {
            switch self {
            case .server(_, _, let message): message
            case .badResponse: "The server sent something unexpected."
            }
        }

        var code: String? {
            if case .server(_, let code, _) = self { return code }
            return nil
        }
    }

    private func send<T: Decodable>(path: String, method: String, body: (some Encodable)?) async throws -> T {
        let request = try await authorizedRequest(path: path, method: method, body: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw Self.error(status: http.statusCode, data: data) }
        do {
            return try JSONDecoder.bexson.decode(T.self, from: data)
        } catch {
            throw APIError.badResponse
        }
    }

    private func authorizedRequest(path: String, method: String, body: (some Encodable)?) async throws -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    static func error(status: Int, data: Data) -> APIError {
        struct Envelope: Decodable {
            struct Inner: Decodable { let code: String?; let message: String? }
            let error: Inner
        }
        let inner = (try? JSONDecoder().decode(Envelope.self, from: data))?.error
        return .server(
            status: status,
            code: inner?.code ?? "http_\(status)",
            message: inner?.message ?? (status == 401 ? "Sign in again." : "Something went wrong. Try again in a moment.")
        )
    }

    static func decodeEvent(_ message: SSEParser.Message) -> ChatEvent? {
        let data = Data(message.data.utf8)
        let decoder = JSONDecoder.bexson
        switch message.event {
        case "notice":
            return (try? decoder.decode(Notice.self, from: data)).map { .notice($0) }
        case "delta":
            struct Delta: Decodable { let text: String }
            return (try? decoder.decode(Delta.self, from: data)).map { .delta($0.text) }
        case "citation":
            return (try? decoder.decode(Citation.self, from: data)).map { .citation($0) }
        case "card":
            struct Kind: Decodable { let type: String }
            guard (try? decoder.decode(Kind.self, from: data))?.type == "todo" else { return nil }
            return (try? decoder.decode(TodoCard.self, from: data)).map { .todoCard($0) }
        case "memory_update":
            return (try? decoder.decode(MemoryUpdate.self, from: data)).map { .memoryUpdate($0) }
        case "question":
            return (try? decoder.decode(Question.self, from: data)).map { .question($0) }
        case "question_resolved":
            struct Resolved: Decodable { let id: UUID }
            return (try? decoder.decode(Resolved.self, from: data)).map { .questionResolved($0.id) }
        case "refusal":
            struct Refusal: Decodable { let message: String }
            return .refusal((try? decoder.decode(Refusal.self, from: data))?.message ?? "I can't help with that one.")
        case "error":
            struct Failure: Decodable { let code: String?; let message: String? }
            let failure = try? decoder.decode(Failure.self, from: data)
            return .error(code: failure?.code ?? "internal", message: failure?.message ?? "Something went wrong.")
        case "done":
            struct Done: Decodable { let messageId: UUID?; let threadId: UUID?; let model: String? }
            let done = try? decoder.decode(Done.self, from: data)
            return .done(messageId: done?.messageId, threadId: done?.threadId, model: done?.model)
        default:
            return nil
        }
    }
}

// MARK: - Question (a memory_questions row)

extension BexsonAPI {
    struct Question: Identifiable, Codable, Hashable, Sendable {
        struct Option: Codable, Hashable, Sendable {
            var id: String
            var label: String
        }

        var id: UUID
        /// sensitive_confirm | conflict | weekly_review | uncertain
        var kind: String
        var status: String
        var prompt: String
        var options: [Option]
        var factIDs: [UUID]
        var payload: [String: AnyJSON]?
        var createdAt: Date?

        enum CodingKeys: String, CodingKey {
            case id, kind, status, prompt, options, payload
            case factIDs = "fact_ids"
            case createdAt = "created_at"
        }

        init(id: UUID, kind: String, status: String = "open", prompt: String, options: [Option],
             factIDs: [UUID] = [], payload: [String: AnyJSON]? = nil, createdAt: Date? = .now) {
            self.id = id
            self.kind = kind
            self.status = status
            self.prompt = prompt
            self.options = options
            self.factIDs = factIDs
            self.payload = payload
            self.createdAt = createdAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            kind = try c.decode(String.self, forKey: .kind)
            status = (try? c.decode(String.self, forKey: .status)) ?? "open"
            prompt = try c.decode(String.self, forKey: .prompt)
            factIDs = (try? c.decode([UUID].self, forKey: .factIDs)) ?? []
            payload = try? c.decodeIfPresent([String: AnyJSON].self, forKey: .payload)
            createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
            if let objects = try? c.decode([Option].self, forKey: .options) {
                options = objects
            } else if let strings = try? c.decode([String].self, forKey: .options) {
                options = strings.map { Option(id: $0, label: $0) }
            } else {
                options = []
            }
        }

        /// "Which is right?", "Okay to save?", …
        var heading: String {
            switch kind {
            case "conflict": "Which is right?"
            case "sensitive_confirm": "Okay to save?"
            case "uncertain": "Is this right?"
            case "weekly_review": "This week"
            default: "Question"
            }
        }

        /// Optional provenance line, if the backend includes one in the payload.
        var sourceLine: String? {
            payload?["source"]?.stringValue ?? payload?["source_label"]?.stringValue
        }
    }
}

extension JSONDecoder {
    /// ISO 8601 timestamps with or without fractional seconds; date-only strings too.
    static let bexson: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(string, strategy: .iso8601) { return date }
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) { return date }
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle().year().month().day()) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(string)"))
        }
        return decoder
    }()
}

// MARK: - Server-sent events

/// Minimal SSE parser: collects `event:` and `data:` lines until a blank line.
/// Lines starting with ":" (such as the opening ": ok") are comments.
struct SSEParser: Sendable {
    struct Message: Sendable, Equatable {
        var event: String
        var data: String
    }

    private var event = "message"
    private var dataLines: [String] = []

    /// Feed one line (without the newline). Returns a message when one completes.
    mutating func feed(_ line: String) -> Message? {
        if line.isEmpty { return flush() }
        if line.hasPrefix(":") { return nil }
        let (field, value) = Self.split(line)
        switch field {
        case "event":
            // A new event line also ends any unterminated previous message.
            let pending = dataLines.isEmpty ? nil : flush()
            event = value
            return pending
        case "data":
            dataLines.append(value)
        default:
            break
        }
        // `URLSession.AsyncBytes.lines` skips blank lines, so the blank-line terminator may
        // never arrive. Every payload here is one line of JSON, so complete JSON ends the message.
        if field == "data", Self.looksComplete(dataLines.joined(separator: "\n")) {
            return flush()
        }
        return nil
    }

    mutating func flush() -> Message? {
        defer { event = "message"; dataLines = [] }
        guard !dataLines.isEmpty else { return nil }
        return Message(event: event, data: dataLines.joined(separator: "\n"))
    }

    private static func split(_ line: String) -> (String, String) {
        guard let colon = line.firstIndex(of: ":") else { return (line, "") }
        let field = String(line[..<colon])
        var value = line[line.index(after: colon)...]
        if value.first == " " { value = value.dropFirst() }
        return (field, String(value))
    }

    private static func looksComplete(_ json: String) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])) != nil
    }
}
