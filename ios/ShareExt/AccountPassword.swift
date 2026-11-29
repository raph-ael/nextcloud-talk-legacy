import Foundation
import Security

/// The app password of an account, read from the app's own keychain group
/// (`TalkAccountKeychainGroup`, the app's default group): the items stay where they are
/// (docs/accounts.md). The extension never writes or deletes there. Must match `Keychain`
/// in the app.
enum AccountPassword {
    private static let service = "org.wolkenfunk.app.account"

    /// nil when it cannot be read: a read failure is not "no account", nothing is deleted.
    static func read(_ id: String) -> String? {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let g = Bundle.main.object(forInfoDictionaryKey: "TalkAccountKeychainGroup") as? String,
           !g.isEmpty, !g.hasPrefix(".") {
            q[kSecAttrAccessGroup as String] = g
        }
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }
}
