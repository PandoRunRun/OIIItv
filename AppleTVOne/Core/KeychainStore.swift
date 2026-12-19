import Foundation
import Security

enum KeychainStore {
    private static let service = "one.applemusic.tv"
    private static let fallbackPrefix = "tv_keychain_fallback_"
    private static var memoryCache: [String: String] = [:]

    static func save(_ value: String, forKey key: String) {
        memoryCache[key] = value

        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)

        var attrs = query
        attrs[kSecValueData as String] = data
        let status = SecItemAdd(attrs as CFDictionary, nil)

        if status != errSecSuccess {
            // Unsigned simulator builds lack keychain-access-groups entitlement (-34018).
            UserDefaults.standard.set(value, forKey: fallbackPrefix + key)
        } else {
            UserDefaults.standard.removeObject(forKey: fallbackPrefix + key)
        }
    }

    static func load(forKey key: String) -> String? {
        if let cached = memoryCache[key] {
            return cached
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) {
            memoryCache[key] = value
            return value
        }

        if let fallback = UserDefaults.standard.string(forKey: fallbackPrefix + key) {
            memoryCache[key] = fallback
            return fallback
        }
        return nil
    }

    static func delete(forKey key: String) {
        memoryCache.removeValue(forKey: key)
        UserDefaults.standard.removeObject(forKey: fallbackPrefix + key)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
