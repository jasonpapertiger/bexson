import Foundation
import Supabase

/// One Supabase client per process, configured with the shared-keychain session store.
enum SupabaseProvider {
    static let client: SupabaseClient = SupabaseClient(
        supabaseURL: AppConfig.supabaseURL,
        supabaseKey: AppConfig.supabasePublishableKey,
        options: SupabaseClientOptions(
            auth: .init(
                storage: SharedKeychainStorage(),
                emitLocalSessionAsInitialSession: true
            )
        )
    )

    /// The signed-in parent's household id (from their `people` row).
    static func householdID(client: SupabaseClient = client) async throws -> UUID {
        struct Row: Decodable { let household_id: UUID }
        let uid = try await client.auth.session.user.id
        let row: Row = try await client
            .from("people")
            .select("household_id")
            .eq("auth_user_id", value: uid)
            .limit(1)
            .single()
            .execute()
            .value
        return row.household_id
    }
}

/// Storage buckets and path conventions (must match the storage policies).
enum StoragePaths {
    static let memoryBucket = "memory-files"
    static let avatarBucket = "avatars"

    /// memory-files/<household>/<uid>/<uuid>.<ext>
    static func memoryFile(household: UUID, user: UUID, ext: String) -> String {
        "\(household.uuidString.lowercased())/\(user.uuidString.lowercased())/\(UUID().uuidString.lowercased()).\(ext)"
    }

    /// avatars/<household>/<person>-<uuid>.jpg
    static func avatar(household: UUID, person: UUID) -> String {
        "\(household.uuidString.lowercased())/\(person.uuidString.lowercased())-\(UUID().uuidString.lowercased().prefix(8)).jpg"
    }
}
