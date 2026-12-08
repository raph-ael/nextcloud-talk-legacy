import Foundation
import Security

/// The names of an account's chats for the Notification Service Extension: the push about a
/// recording does not say which chat it belongs to (docs/notifications.md "Nach einer
/// Aufnahme"). Like `SharedBadge` in the keychain group of the push keys (`TalkKeychainGroup`),
/// so the extension needs no app group. Only the most recently active chats.
enum SharedRooms {
    private static let service = "org.wolkenfunk.app.rooms"
    static let count = 100

    nonisolated private static func query(_ account: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let g = Bundle.main.object(forInfoDictionaryKey: "TalkKeychainGroup") as? String ?? ""
        if !g.isEmpty && !g.hasPrefix(".") { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    nonisolated static func names(account: String) -> [String: String] {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    /// Writes only what changed.
    nonisolated static func write(_ names: [String: String], account: String) {
        guard names != self.names(account: account), let data = try? JSONEncoder().encode(names) else { return }
        let update = [kSecValueData as String: data]
        if SecItemUpdate(query(account) as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var q = query(account)
            q[kSecValueData as String] = data
            // Readable after the first unlock: pushes arrive while the phone is locked.
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    nonisolated static func remove(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
