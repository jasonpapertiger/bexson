import Foundation
import Security
import Supabase

/// Stores the Supabase session in the Keychain, in an access group shared by the app
/// and the share extension. If the shared group isn't available (for example an unsigned
/// Simulator build), it falls back to the app's default keychain group.
struct SharedKeychainStorage: AuthLocalStorage {
    let service: String
    let accessGroup: String?

    init(service: String = "com.jasondebiak.bexson.auth", accessGroup: String? = AppConfig.keychainGroup) {
        self.service = service
        self.accessGroup = accessGroup
    }

    func store(key: String, value: Data) throws {
        do {
            try write(key: key, value: value, group: accessGroup)
        } catch let error as KeychainError where error.status == errSecMissingEntitlement && accessGroup != nil {
            try write(key: key, value: value, group: nil)
        }
    }

    func retrieve(key: String) throws -> Data? {
        if let data = try read(key: key, group: accessGroup) { return data }
        if accessGroup != nil { return try read(key: key, group: nil) }
        return nil
    }

    func remove(key: String) throws {
        try delete(key: key, group: accessGroup)
        if accessGroup != nil { try delete(key: key, group: nil) }
    }

    // MARK: - Keychain

    struct KeychainError: Error { let status: OSStatus }

    private func baseQuery(key: String, group: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        return query
    }

    private func write(key: String, value: Data, group: String?) throws {
        let query = baseQuery(key: key, group: group)
        let attributes: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(attributes) { $1 }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    private func read(key: String, group: String?) throws -> Data? {
        var query = baseQuery(key: key, group: group)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound, errSecMissingEntitlement: return nil
        default: throw KeychainError(status: status)
        }
    }

    private func delete(key: String, group: String?) throws {
        let status = SecItemDelete(baseQuery(key: key, group: group) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement else {
            throw KeychainError(status: status)
        }
    }
}
