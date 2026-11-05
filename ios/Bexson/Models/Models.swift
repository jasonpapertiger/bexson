import Foundation
import SwiftUI
import Supabase

// Rows mirror supabase/migrations/20261104000100_phase1_schema.sql.
// Column names are snake_case; CodingKeys map them.

// MARK: - People

struct Person: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var householdID: UUID
    var kind: String
    var displayName: String
    var email: String?
    var authUserID: UUID?
    /// "yyyy-MM-dd"
    var birthdate: String?
    var likes: [String]
    var dislikes: [String]
    var notes: String
    var avatarPath: String?
    var colorKey: Int
    var sort: Int

    enum CodingKeys: String, CodingKey {
        case id, kind, email, birthdate, likes, dislikes, notes, sort
        case householdID = "household_id"
        case displayName = "display_name"
        case authUserID = "auth_user_id"
        case avatarPath = "avatar_path"
        case colorKey = "color_key"
    }

    var isParent: Bool { kind == "parent" }
    var tint: PersonTint { PersonTint(key: colorKey) }
    var birthDate: Date? { birthdate.flatMap { DayString.date(from: $0) } }

    /// Age in whole years, computed on read (never stored).
    func age(on today: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let birth = birthDate else { return nil }
        return calendar.dateComponents([.year], from: birth, to: today).year
    }

    /// Sidebar detail: "Parent" or "Age 9".
    var roleLine: String {
        if isParent { return "Parent" }
        if let age = age() { return "Age \(age)" }
        return "Child"
    }
}

/// Fields either parent may edit on a profile.
struct PersonUpdate: Encodable, Sendable {
    var displayName: String
    var birthdate: String?
    var likes: [String]
    var dislikes: [String]
    var notes: String

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name", birthdate, likes, dislikes, notes
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(displayName, forKey: .displayName)
        try c.encode(birthdate, forKey: .birthdate)
        try c.encode(likes, forKey: .likes)
        try c.encode(dislikes, forKey: .dislikes)
        try c.encode(notes, forKey: .notes)
    }
}

// MARK: - To-dos

struct TodoList: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var householdID: UUID
    var name: String
    var color: String
    var shape: String
    var visibility: String
    var ownerID: UUID
    var sort: Int

    enum CodingKeys: String, CodingKey {
        case id, name, color, shape, visibility, sort
        case householdID = "household_id"
        case ownerID = "owner_id"
    }

    var swatch: Color { Color(hexString: color) ?? .bxAccent }
    var glyph: ListShape { ListShape(rawValue: shape) ?? .circle }
    var isShared: Bool { visibility == "shared" }
}

struct NewTodoList: Encodable, Sendable {
    var householdID: UUID
    var name: String
    var color: String
    var shape: String
    var visibility: String
    var sort: Int

    enum CodingKeys: String, CodingKey {
        case name, color, shape, visibility, sort
        case householdID = "household_id"
    }
}

struct Todo: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var listID: UUID
    var householdID: UUID
    var title: String
    var notes: String
    /// "yyyy-MM-dd"
    var dueDate: String?
    var remindAt: Date?
    var assigneeID: UUID?
    var aboutIDs: [UUID]
    var doneAt: Date?
    var doneBy: UUID?
    var sort: Int
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, notes, sort
        case listID = "list_id"
        case householdID = "household_id"
        case dueDate = "due_date"
        case remindAt = "remind_at"
        case assigneeID = "assignee_id"
        case aboutIDs = "about_ids"
        case doneAt = "done_at"
        case doneBy = "done_by"
        case createdAt = "created_at"
    }

    var isDone: Bool { doneAt != nil }
    var due: Date? { dueDate.flatMap { DayString.date(from: $0) } }

    /// Sort key: overdue first, then by date, undated last.
    var urgencyKey: (Int, Date, Int) {
        guard let due else { return (1, .distantFuture, sort) }
        return (0, remindAt ?? due, sort)
    }
}

/// Full editable payload for a to-do. Nil values are sent as null so they clear.
struct TodoWrite: Encodable, Sendable {
    var id: UUID
    var listID: UUID
    var householdID: UUID
    var title: String
    var notes: String
    var dueDate: String?
    var remindAt: Date?
    var assigneeID: UUID?
    var aboutIDs: [UUID]
    var doneAt: Date?
    var sort: Int

    init(_ todo: Todo) {
        id = todo.id
        listID = todo.listID
        householdID = todo.householdID
        title = todo.title
        notes = todo.notes
        dueDate = todo.dueDate
        remindAt = todo.remindAt
        assigneeID = todo.assigneeID
        aboutIDs = todo.aboutIDs
        doneAt = todo.doneAt
        sort = todo.sort
    }

    enum CodingKeys: String, CodingKey {
        case id, title, notes, sort
        case listID = "list_id"
        case householdID = "household_id"
        case dueDate = "due_date"
        case remindAt = "remind_at"
        case assigneeID = "assignee_id"
        case aboutIDs = "about_ids"
        case doneAt = "done_at"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(listID, forKey: .listID)
        try c.encode(householdID, forKey: .householdID)
        try c.encode(title, forKey: .title)
        try c.encode(notes, forKey: .notes)
        try c.encode(dueDate, forKey: .dueDate)
        try c.encode(remindAt, forKey: .remindAt)
        try c.encode(assigneeID, forKey: .assigneeID)
        try c.encode(aboutIDs, forKey: .aboutIDs)
        try c.encode(doneAt, forKey: .doneAt)
        try c.encode(sort, forKey: .sort)
    }
}

// MARK: - Memory

struct MemorySource: Codable, Hashable, Sendable {
    var kind: String
    var title: String?
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case kind, title
        case createdAt = "created_at"
    }

    /// "Chat", "Photo", "Note", …
    var label: String {
        if let title, !title.isEmpty { return title }
        switch kind {
        case "chat": return "Chat"
        case "typed", "dictated": return "Note"
        case "photo": return "Photo"
        case "pdf": return "PDF"
        case "link": return "Link"
        case "share_text": return "Shared text"
        case "calendar": return "Calendar"
        default: return kind.capitalized
        }
    }
}

struct MemoryFact: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var householdID: UUID
    var rootID: UUID?
    var statement: String
    var status: String
    var visibility: String
    var sourceID: UUID?
    var sensitive: Bool
    var createdAt: Date?
    var source: MemorySource?

    enum CodingKeys: String, CodingKey {
        case id, statement, status, visibility, sensitive
        case householdID = "household_id"
        case rootID = "root_id"
        case sourceID = "source_id"
        case createdAt = "created_at"
        case source = "memory_sources"
    }

    /// "From Chat · Oct 14"
    var sourceLine: String {
        var parts = ["From \(source?.label ?? "Bexson")"]
        if let date = source?.createdAt ?? createdAt { parts.append(DateText.relativeDay(date)) }
        return parts.joined(separator: " · ")
    }
}

/// A new version of a fact (used by "Correct").
struct NewFactVersion: Encodable, Sendable {
    var householdID: UUID
    var rootID: UUID
    var supersedesID: UUID
    var statement: String
    var visibility: String
    var sourceID: UUID?
    var sensitive: Bool

    enum CodingKeys: String, CodingKey {
        case statement, visibility, sensitive
        case householdID = "household_id"
        case rootID = "root_id"
        case supersedesID = "supersedes_id"
        case sourceID = "source_id"
    }
}

struct MemoryQuestion: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var kind: String
    var status: String
    var prompt: String
    var options: [String]
    var payload: [String: AnyJSON]?
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, kind, status, prompt, options, payload
        case createdAt = "created_at"
    }

    init(id: UUID, kind: String, status: String = "open", prompt: String, options: [String],
         payload: [String: AnyJSON]? = nil, createdAt: Date? = .now) {
        self.id = id
        self.kind = kind
        self.status = status
        self.prompt = prompt
        self.options = options
        self.payload = payload
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        status = (try? c.decode(String.self, forKey: .status)) ?? "open"
        prompt = try c.decode(String.self, forKey: .prompt)
        payload = try? c.decodeIfPresent([String: AnyJSON].self, forKey: .payload)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        // options: ["A", "B"] or [{"label": "A"}, …]
        if let strings = try? c.decode([String].self, forKey: .options) {
            options = strings
        } else if let objects = try? c.decode([[String: AnyJSON]].self, forKey: .options) {
            options = objects.compactMap { $0["label"]?.stringValue ?? $0["text"]?.stringValue }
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

    /// Source line from the payload, if the backend provides one.
    var sourceLine: String? {
        payload?["source"]?.stringValue ?? payload?["source_label"]?.stringValue
    }
}

// MARK: - Chat

struct ChatThread: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title
        case updatedAt = "updated_at"
    }
}

/// A stored chat message. jsonb columns are decoded leniently.
struct ChatMessageRow: Identifiable, Decodable, Sendable {
    var id: UUID
    var role: String
    var text: String
    var citations: [BexsonAPI.Citation]
    var todoIDs: [UUID]
    var memoryUpdates: [BexsonAPI.MemoryUpdate]
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, role, text, citations, cards
        case memoryUpdates = "memory_updates"
        case createdAt = "created_at"
    }

    private struct StoredCitation: Decodable {
        var n: Int
        var label: String?
        var date: String?
        var fact_id: UUID?
        var source_id: UUID?
        var factId: UUID?
        var sourceId: UUID?
    }

    private struct StoredCard: Decodable {
        var type: String
        var id: UUID?
    }

    private struct StoredUpdate: Decodable {
        var fact_id: UUID?
        var factId: UUID?
        var statement: String
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(String.self, forKey: .role)
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        let stored = (try? c.decode([StoredCitation].self, forKey: .citations)) ?? []
        citations = stored.map {
            BexsonAPI.Citation(n: $0.n, label: $0.label ?? "Source", date: $0.date,
                               factId: $0.fact_id ?? $0.factId, sourceId: $0.source_id ?? $0.sourceId)
        }
        todoIDs = ((try? c.decode([StoredCard].self, forKey: .cards)) ?? []).filter { $0.type == "todo" }.compactMap(\.id)
        memoryUpdates = ((try? c.decode([StoredUpdate].self, forKey: .memoryUpdates)) ?? []).compactMap { update in
            guard let id = update.fact_id ?? update.factId else { return nil }
            return BexsonAPI.MemoryUpdate(factId: id, statement: update.statement)
        }
    }
}

// MARK: - Day strings

/// Postgres `date` columns travel as "yyyy-MM-dd" in the device's calendar.
enum DayString {
    static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(from string: String, calendar: Calendar = .current) -> Date? {
        let parts = string.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
