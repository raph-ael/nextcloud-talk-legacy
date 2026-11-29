import Foundation

/// The small directory the share extension reads (docs/sharing.md "Was die Erweiterung
/// liest"): the accounts and per account the chats and the avatars of the 50 most recently
/// active ones, written by the app into the app group (`TalkAppGroup`). Messages are not in
/// it. The core's database stays in the app's own folder: an SQLite file in the shared folder
/// can make iOS end the app when it is suspended. Builds without the group write nothing.
///
/// Below `<group>/share/`: `accounts.json`, `rooms-<account id>.json` and
/// `avatars-<account id>/<token>-<version hash>-<light|dark>.png`. Each file is replaced as a
/// whole (atomically) and only when its content changed.
enum ShareDirectory {
    /// One account, without its password (that stays in the app's Keychain).
    struct AccountEntry: Codable, Equatable, Sendable {
        let id: String
        let server: String
        let loginName: String
        let userId: String
        let name: String
        let serverLabel: String
    }

    struct Accounts: Codable, Equatable, Sendable {
        /// The app's active account: preselected in the extension.
        var active: String?
        var list: [AccountEntry]
        /// "Darstellung" of the app (docs/settings.md): `Appearance.Theme` raw value and
        /// accent id, so the sheet looks like the app.
        var theme: String?
        var accent: String?
    }

    /// One chat as the extension lists it.
    struct Room: Codable, Equatable, Sendable {
        let token: String
        let name: String
        /// `RoomView.roomType`.
        let type: UInt8
        let lastActivity: Int64
        let favorite: Bool
        let archived: Bool
        /// May post here (`canChat` and not read-only).
        let canWrite: Bool
        let avatarVersion: String
    }

    /// Avatars for this many chats per account, the most recently active.
    static let avatarCount = 50

    nonisolated static var groupId: String? {
        let g = Bundle.main.object(forInfoDictionaryKey: "TalkAppGroup") as? String ?? ""
        return g.isEmpty ? nil : g
    }

    nonisolated static var root: URL? {
        guard let groupId,
              let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId) else { return nil }
        return base.appendingPathComponent("share", isDirectory: true)
    }

    // MARK: Writing (app)

    nonisolated static func writeAccounts(_ accounts: Accounts) {
        write(accounts, "accounts.json")
    }

    nonisolated static func writeRooms(_ rooms: [Room], account: String) {
        write(rooms, roomsFile(account))
    }

    /// The chats that get an avatar file: the most recently active.
    nonisolated static func avatarRooms(_ rooms: [Room]) -> [Room] {
        Array(rooms.sorted { $0.lastActivity > $1.lastActivity }.prefix(avatarCount))
    }

    nonisolated static func hasAvatar(account: String, token: String, version: String, dark: Bool) -> Bool {
        avatarURL(account: account, token: token, version: version, dark: dark)
            .map { FileManager.default.fileExists(atPath: $0.path) } ?? true
    }

    nonisolated static func writeAvatar(_ png: Data, account: String, token: String, version: String, dark: Bool) {
        guard let url = avatarURL(account: account, token: token, version: version, dark: dark) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Removes avatar files of chats that dropped out of `keep` or changed their picture.
    nonisolated static func pruneAvatars(account: String, keep: [Room]) {
        guard let dir = avatarDir(account),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        var wanted = Set<String>()
        for r in keep {
            for dark in [false, true] { wanted.insert(avatarName(r.token, r.avatarVersion, dark)) }
        }
        for n in names where !wanted.contains(n) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(n))
        }
    }

    /// Sign-out: the account's part goes, with its avatars.
    nonisolated static func remove(account: String) {
        guard let root else { return }
        try? FileManager.default.removeItem(at: root.appendingPathComponent(roomsFile(account)))
        if let dir = avatarDir(account) { try? FileManager.default.removeItem(at: dir) }
    }

    // MARK: Reading (extension)

    nonisolated static func accounts() -> Accounts? {
        read(Accounts.self, "accounts.json")
    }

    nonisolated static func rooms(account: String) -> [Room] {
        read([Room].self, roomsFile(account)) ?? []
    }

    nonisolated static func avatarURL(account: String, token: String, version: String, dark: Bool) -> URL? {
        avatarDir(account)?.appendingPathComponent(avatarName(token, version, dark))
    }

    // MARK: -

    nonisolated private static func roomsFile(_ account: String) -> String { "rooms-\(account).json" }

    nonisolated private static func avatarDir(_ account: String) -> URL? {
        root?.appendingPathComponent("avatars-\(account)", isDirectory: true)
    }

    /// The version is the server's hash; anything outside [A-Za-z0-9] is dropped for the name.
    nonisolated private static func avatarName(_ token: String, _ version: String, _ dark: Bool) -> String {
        let v = String(version.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.prefix(40))
        return "\(token)-\(v.isEmpty ? "0" : v)-\(dark ? "dark" : "light").png"
    }

    nonisolated private static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let root else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        guard let data = try? enc.encode(value) else { return }
        let url = root.appendingPathComponent(name)
        if (try? Data(contentsOf: url)) == data { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    nonisolated private static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let root, let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
