import Foundation

// MARK: - Bexson backend contract
//
// Everything the app sends to or reads from the Vercel backend lives in this file,
// so the contract is easy to adjust while the backend is built in parallel.
//
//   POST /api/chat                 {threadId?, text, attachments?:[{storagePath, kind}]}
//                                  → text/event-stream: delta, citation, card, memory_update,
//                                    question, done, error
//   POST /api/questions/{id}/resolve {choice}
//   POST /api/capture              {kind, text?, url?, storagePath?}
//   GET  /api/usage
//
// Every request carries the signed-in parent's Supabase JWT as a Bearer token.

struct BexsonAPI: Sendable {
    let baseURL: URL
    /// Returns a fresh access token (refreshing the session if needed).
    let accessToken: @Sendable () async throws -> String
    var session: URLSession = .shared

    // MARK: Request bodies

    struct ChatRequest: Encodable, Sendable {
        var threadId: UUID?
        var text: String
        var attachments: [Attachment]?
    }

    struct Attachment: Codable, Sendable, Hashable {
        var storagePath: String
        /// "photo" or "pdf"
        var kind: String
    }

    struct ResolveRequest: Encodable, Sendable {
        var choice: String
    }

    struct CaptureRequest: Encodable, Sendable {
        /// memory_sources.kind: "share_text", "link", "photo", "pdf", "typed"
        var kind: String
        var text: String?
        var url: String?
        var storagePath: String?
    }

    // MARK: Stream events

    struct Citation: Codable, Sendable, Hashable {
        var n: Int
        var label: String
        var date: String?
        var factId: UUID?
        var sourceId: UUID?
    }

    struct TodoCard: Codable, Sendable, Hashable {
        var id: UUID
        var title: String
        var due_date: String?
        var remind_at: String?
        var assignee_id: UUID?
        var about_ids: [UUID]?
        var list_id: UUID?
    }

    struct MemoryUpdate: Codable, Sendable, Hashable {
        var factId: UUID
        var statement: String
    }

    struct Question: Codable, Sendable, Hashable {
        var id: UUID
        var kind: String
        var prompt: String
        var options: [String]
    }

    enum ChatEvent: Sendable {
        case delta(String)
        case citation(Citation)
        case todoCard(TodoCard)
        case memoryUpdate(MemoryUpdate)
        case question(Question)
        case done(messageId: UUID?, threadId: UUID?)
        case error(String)
    }

    // MARK: Usage

    /// Assumed shape of GET /api/usage. Unknown keys are ignored; see `decodeUsage`.
    struct Usage: Sendable, Equatable {
        var spentUSD: Double
        var limitUSD: Double
        var warnRatio: Double
    }

    // MARK: - Calls

    /// Streams a chat reply. Cancel the consuming task to stop the stream.
    func chat(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var urlRequest = try await authorizedRequest(path: "api/chat", method: "POST", body: request)
                    urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    urlRequest.timeoutInterval = 120
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    try Self.check(response)
                    var parser = SSEParser()
                    for try await line in bytes.lines {
                        if let message = parser.feed(line) {
                            if let event = Self.decodeEvent(message) { continuation.yield(event) }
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

    func resolveQuestion(id: UUID, choice: String) async throws {
        let request = try await authorizedRequest(
            path: "api/questions/\(id.uuidString.lowercased())/resolve",
            method: "POST",
            body: ResolveRequest(choice: choice)
        )
        let (_, response) = try await session.data(for: request)
        try Self.check(response)
    }

    func capture(_ body: CaptureRequest) async throws {
        let request = try await authorizedRequest(path: "api/capture", method: "POST", body: body)
        let (_, response) = try await session.data(for: request)
        try Self.check(response)
    }

    func usage() async throws -> Usage {
        let request = try await authorizedRequest(path: "api/usage", method: "GET", body: Optional<String>.none)
        let (data, response) = try await session.data(for: request)
        try Self.check(response)
        guard let usage = Self.decodeUsage(data) else { throw APIError.badResponse }
        return usage
    }

    // MARK: - Plumbing

    enum APIError: LocalizedError {
        case http(Int, String?)
        case badResponse

        var errorDescription: String? {
            switch self {
            case .http(let code, let message): message ?? "The server returned \(code)."
            case .badResponse: "The server sent something unexpected."
            }
        }
    }

    private func authorizedRequest(path: String, method: String, body: (some Encodable)?) async throws -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw APIError.http(http.statusCode, nil) }
    }

    static func decodeEvent(_ message: SSEParser.Message) -> ChatEvent? {
        let data = Data(message.data.utf8)
        let decoder = JSONDecoder()
        switch message.event {
        case "delta":
            struct Delta: Decodable { let text: String }
            return (try? decoder.decode(Delta.self, from: data)).map { .delta($0.text) }
        case "citation":
            return (try? decoder.decode(Citation.self, from: data)).map { .citation($0) }
        case "card":
            struct Card: Decodable { let type: String; let todo: TodoCard? }
            guard let card = try? decoder.decode(Card.self, from: data), card.type == "todo", let todo = card.todo else { return nil }
            return .todoCard(todo)
        case "memory_update":
            return (try? decoder.decode(MemoryUpdate.self, from: data)).map { .memoryUpdate($0) }
        case "question":
            return (try? decoder.decode(Question.self, from: data)).map { .question($0) }
        case "done":
            struct Done: Decodable { let messageId: UUID?; let threadId: UUID? }
            let done = try? decoder.decode(Done.self, from: data)
            return .done(messageId: done?.messageId, threadId: done?.threadId)
        case "error":
            struct Failure: Decodable { let message: String }
            return .error((try? decoder.decode(Failure.self, from: data))?.message ?? "Something went wrong.")
        default:
            return nil
        }
    }

    /// Accepts {spentUSD|spent_usd|spent, limitUSD|limit_usd|monthly_limit_usd|limit, warnRatio|warn_ratio}.
    static func decodeUsage(_ data: Data) -> Usage? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func number(_ keys: [String]) -> Double? {
            for key in keys {
                if let value = object[key] as? NSNumber { return value.doubleValue }
                if let value = object[key] as? String, let double = Double(value) { return double }
            }
            return nil
        }
        guard let spent = number(["spentUSD", "spent_usd", "spent", "monthSpendUSD", "month_spend_usd"]),
              let limit = number(["limitUSD", "limit_usd", "monthly_limit_usd", "monthlyLimitUSD", "limit"])
        else { return nil }
        return Usage(spentUSD: spent, limitUSD: limit, warnRatio: number(["warnRatio", "warn_ratio"]) ?? 0.8)
    }
}

// MARK: - Server-sent events

/// Minimal SSE parser: collects `event:` and `data:` lines until a blank line.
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
        case "event": event = value
        case "data": dataLines.append(value)
        default: break
        }
        // `URLSession.AsyncBytes.lines` skips blank lines, so the blank-line terminator
        // may never arrive. Every payload in this contract is JSON, so a data block that
        // parses as complete JSON ends the message.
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
