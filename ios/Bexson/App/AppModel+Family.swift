import Foundation
import Supabase
import UIKit

/// Family profiles, avatars, and what Bexson knows about each person.
extension AppModel {
    func update(_ person: Person) async {
        if let index = people.firstIndex(where: { $0.id == person.id }) { people[index] = person }
        guard let client else { return }
        do {
            try await client.from("people")
                .update(PersonUpdate(displayName: person.displayName, birthdate: person.birthdate,
                                     likes: person.likes, dislikes: person.dislikes, notes: person.notes),
                        returning: .minimal)
                .eq("id", value: person.id)
                .execute()
        } catch {
            report(error, "Couldn't save \(person.displayName)'s profile.")
        }
    }

    /// Uploads a square JPEG to avatars/<household>/<person>-<id>.jpg and links it.
    func uploadAvatar(_ imageData: Data, for person: Person) async {
        guard let jpeg = Self.avatarJPEG(from: imageData) else {
            report(CocoaError(.fileReadCorruptFile), "That photo couldn't be read.")
            return
        }
        guard let client else { return }
        do {
            let path = StoragePaths.avatar(household: person.householdID, person: person.id)
            try await client.storage.from(StoragePaths.avatarBucket)
                .upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))
            struct AvatarUpdate: Encodable { let avatar_path: String }
            try await client.from("people")
                .update(AvatarUpdate(avatar_path: path), returning: .minimal)
                .eq("id", value: person.id)
                .execute()
            if let index = people.firstIndex(where: { $0.id == person.id }) { people[index].avatarPath = path }
            if let url = try? await client.storage.from(StoragePaths.avatarBucket).createSignedURL(path: path, expiresIn: 3600) {
                avatarURLs[person.id] = url
            }
        } catch {
            report(error, "Couldn't upload that photo.")
        }
    }

    /// Downscales to 512pt square-ish JPEG.
    nonisolated static func avatarJPEG(from data: Data, maxSide: CGFloat = 512) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.85)
    }

    // MARK: - Memory facts

    /// Current facts linked to a person, newest first.
    func facts(about person: Person) async throws -> [MemoryFact] {
        guard let client else { return SampleData.facts }
        return try await client.from("memory_facts")
            .select("id,household_id,root_id,statement,status,visibility,source_id,sensitive,created_at,memory_sources(kind,title,created_at),memory_fact_people!inner(person_id)")
            .eq("memory_fact_people.person_id", value: person.id)
            .eq("status", value: "current")
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// "Correct": saves a new version and marks the old one superseded (history is kept).
    func correct(_ fact: MemoryFact, statement: String) async throws -> MemoryFact {
        let trimmed = statement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client else {
            var copy = fact
            copy.id = UUID()
            copy.statement = trimmed
            copy.createdAt = .now
            return copy
        }
        struct Link: Codable { let fact_id: UUID; let person_id: UUID }
        let links: [Link] = try await client.from("memory_fact_people")
            .select("fact_id,person_id").eq("fact_id", value: fact.id).execute().value

        var newFact: MemoryFact = try await client.from("memory_facts")
            .insert(NewFactVersion(householdID: fact.householdID, rootID: fact.rootID ?? fact.id, supersedesID: fact.id,
                                   statement: trimmed, visibility: fact.visibility, sourceID: fact.sourceID,
                                   sensitive: fact.sensitive))
            .select("id,household_id,root_id,statement,status,visibility,source_id,sensitive,created_at,memory_sources(kind,title,created_at)")
            .single()
            .execute()
            .value
        if !links.isEmpty {
            try await client.from("memory_fact_people")
                .insert(links.map { Link(fact_id: newFact.id, person_id: $0.person_id) })
                .execute()
        }
        try await setStatus("superseded", forFact: fact.id)
        newFact.source = newFact.source ?? fact.source
        return newFact
    }

    /// Delete (soft): the fact stops being used, history stays.
    func forget(_ factID: UUID) async throws {
        try await setStatus("deleted", forFact: factID)
    }

    private func setStatus(_ status: String, forFact id: UUID) async throws {
        guard let client else { return }
        struct StatusUpdate: Encodable { let status: String }
        try await client.from("memory_facts")
            .update(StatusUpdate(status: status), returning: .minimal)
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Questions

    /// Answers one of Bexson's questions. Returns follow-up questions (e.g. a conflict
    /// surfaced by confirming a sensitive fact), which are added to the open list.
    @discardableResult
    func resolve(_ question: MemoryQuestion, choice: String) async -> BexsonAPI.ResolveResult? {
        let previous = questions
        questions.removeAll { $0.id == question.id }
        guard let api else { return nil }
        do {
            let result = try await api.resolveQuestion(id: question.id, choice: choice)
            for follow in result.questions where follow.status == "open" && !questions.contains(where: { $0.id == follow.id }) {
                questions.append(follow)
            }
            return result
        } catch let error as BexsonAPI.APIError where error.code == "already_resolved" {
            await refreshQuestions()
            report(error, "That one was already answered.")
            return nil
        } catch {
            questions = previous
            report(error, error.localizedDescription)
            return nil
        }
    }

    /// Undo for "Memory updated": a direct update (RLS allows it).
    func undoMemoryUpdate(_ factID: UUID) async {
        do { try await forget(factID) } catch { report(error, "Couldn't undo that.") }
    }

    /// Undo for a to-do Bexson created in Chat: delete the row.
    func undoCreatedTodo(_ id: UUID) {
        if let todo = todo(id) { delete(todo) }
    }

    // MARK: - Usage

    /// This month's AI spend. Uses the backend, falling back to the usage ledger directly.
    func usageThisMonth() async throws -> BexsonAPI.Usage {
        guard let client else { return BexsonAPI.Usage(totalUsd: 6.42, limitUsd: 30, warnRatio: 0.8) }
        if let usage = try? await api?.usage() { return usage }

        struct UsageRow: Decodable { let cost_usd: Double }
        struct BudgetRow: Decodable { let monthly_limit_usd: Double; let warn_ratio: Double }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let monthStart = utc.date(from: utc.dateComponents([.year, .month], from: .now)) ?? .now
        let rows: [UsageRow] = try await client.from("ai_usage")
            .select("cost_usd")
            .gte("created_at", value: monthStart.ISO8601Format())
            .execute().value
        let budget: [BudgetRow] = (try? await client.from("ai_budget").select("monthly_limit_usd,warn_ratio").limit(1).execute().value) ?? []
        return BexsonAPI.Usage(
            totalUsd: rows.reduce(0) { $0 + $1.cost_usd },
            limitUsd: budget.first?.monthly_limit_usd ?? 30,
            warnRatio: budget.first?.warn_ratio ?? 0.8
        )
    }
}
