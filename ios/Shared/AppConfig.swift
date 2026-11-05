import Foundation

/// Public configuration read from Info.plist (filled from Config/App.xcconfig).
/// Nothing here is secret: the Supabase publishable key is public by design.
enum AppConfig {
    static let supabaseURL: URL = url(for: "BexsonSupabaseURL")
        ?? URL(string: "https://jhmujakhycxnbdqhxnub.supabase.co")!

    static let supabasePublishableKey: String = string(for: "BexsonSupabasePublishableKey") ?? ""

    static let backendURL: URL = url(for: "BexsonBackendURL")
        ?? URL(string: "https://bexson-backend.invalid")!

    static let appGroup: String = string(for: "BexsonAppGroup") ?? "group.com.jasondebiak.bexson"

    /// "<TeamID>.com.jasondebiak.bexson.shared" when signed with a team; without a team
    /// the prefix is empty and the keychain falls back to the app's default group.
    static let keychainGroup: String? = {
        guard let value = string(for: "BexsonKeychainGroup"), !value.hasPrefix("com.") else { return nil }
        return value
    }()

    private static func string(for key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }

    private static func url(for key: String) -> URL? {
        string(for: key).flatMap(URL.init(string:))
    }
}
