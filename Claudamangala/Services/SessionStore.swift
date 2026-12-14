import Foundation
import Security

/// Durable storage for the Firebase auth session (email + refreshToken).
///
/// The session used to live in `UserDefaults`, but this is a non-sandboxed
/// menu-bar agent app: `cfprefsd` batches preference writes and can fail to
/// flush the most recent one to disk before a reboot or a force-terminate,
/// which left the app signed out on the next launch. The login Keychain is
/// written synchronously and survives restarts cleanly, so the refresh token
/// (the only thing needed to restore a session) lives here instead.
enum SessionStore {
    private static let service = "com.sannidhya.claude.firebaseSession"
    private static let account = "default"

    struct StoredSession: Codable {
        var email: String
        var refreshToken: String
    }

    static func load() -> StoredSession? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    static func save(_ session: StoredSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }

        let matchQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        let updateFields: [CFString: Any] = [kSecValueData: data]

        var status = SecItemUpdate(matchQuery as CFDictionary, updateFields as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = matchQuery
            addQuery[kSecValueData] = data
            // Available after the first unlock following a reboot, so a
            // launch-at-login restore works before any manual unlock.
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    static func clear() {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
