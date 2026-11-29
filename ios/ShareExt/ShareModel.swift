import Foundation
import ImageIO
import Intents
import os
import UIKit
import UniformTypeIdentifiers

/// One shared file, copied into the extension's folder (never read into memory).
struct SharedFile: Identifiable, Equatable {
    let file: PickedFile
    /// An image that goes out like from the app's photo library (downscaled, no metadata):
    /// `image/*` except GIF and SVG, and only when the device can decode it.
    let isImage: Bool
    var id: UUID { file.id }
}

/// The share sheet (docs/sharing.md "iOS"): reads the directory, takes over what was shared,
/// lets the user pick the chat and sends through the core's outbox without sync
/// (`startSending()`), then closes.
@MainActor
final class ShareModel: ObservableObject {
    enum Screen: Equatable {
        case loading
        /// A hint with "Schließen" instead of everything else.
        case notice(String)
        case picker
        case compose
    }

    enum SendState: Equatable {
        case idle
        case sending
        case waiting
        case failed(String)
    }

    @Published var screen: Screen = .loading
    @Published private(set) var accounts: [ShareDirectory.AccountEntry] = []
    @Published private(set) var accountId: String?
    @Published private(set) var rooms: [ShareDirectory.Room] = []
    /// The selected account's app password could not be read.
    @Published private(set) var passwordUnreadable = false
    /// A suggestion led to a chat or account that is gone.
    @Published private(set) var targetGone = false
    @Published var target: ShareDirectory.Room?
    /// Opened from a suggestion: no picker behind the send screen.
    @Published private(set) var fromSuggestion = false

    @Published private(set) var itemsLoaded = false
    @Published var files: [SharedFile] = []
    @Published var text = ""
    @Published var caption = ""
    /// Some shared item could not be read ("Datei konnte nicht gelesen werden").
    @Published var unreadable = false
    /// Small preview of a single image.
    @Published private(set) var preview: UIImage?

    @Published private(set) var sendState: SendState = .idle
    /// Items done and in total ("2 von 5"), progress of the whole 0…1.
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var progress: Double = 0

    /// Longest side of shared photos: half of 12 MP, a quarter of 48 MP, so the decoder
    /// scales while decoding and a photo never lies in memory at full size (the app: 2048).
    nonisolated static let imageEdge: CGFloat = 2016

    private(set) var theme: String?
    private(set) var accent = Accent.byID(nil)

    var items: [NSExtensionItem] = []
    var intent: INIntent?
    /// Closes the sheet: true after sending, false when cancelled.
    var finish: (Bool) -> Void = { _ in }
    /// Swipe-down is blocked while this is true.
    var onLockChange: (Bool) -> Void = { _ in }

    private var session: TalkSession?
    private lazy var listener = ShareListener(model: self)
    private var refs: [String] = []
    /// Set when the sheet ends: a send still preparing images or starting the session
    /// stops there and queues nothing ("Abbrechen" during the preparation).
    private var ended = false
    private var activity: DispatchSemaphore?
    private let logger = Logger(subsystem: "org.wolkenfunk.app", category: "share")

    var isTextOnly: Bool { itemsLoaded && files.isEmpty }
    var isSingleImage: Bool { files.count == 1 && files[0].isImage }
    var locked: Bool { sendState != .idle }
    var canSend: Bool {
        guard itemsLoaded, !locked, target != nil else { return false }
        return isTextOnly ? !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : !files.isEmpty
    }

    // MARK: Start

    func start() {
        Self.clearFolders()
        guard let dir = ShareDirectory.accounts(), !dir.list.isEmpty else {
            screen = .notice("Öffne zuerst Wolkenfunk und melde dich an")
            return
        }
        theme = dir.theme
        accent = Accent.byID(dir.accent)
        accounts = dir.list
        var account = dir.list.first { $0.id == dir.active } ?? dir.list[0]
        var room: ShareDirectory.Room?
        if let id = (intent as? INSendMessageIntent)?.conversationIdentifier {
            if let (a, token) = ShareSuggestions.parse(id),
               let found = dir.list.first(where: { $0.id == a }),
               let r = ShareDirectory.rooms(account: a).first(where: { $0.token == token && $0.canWrite }) {
                account = found
                room = r
            } else {
                targetGone = true
            }
        }
        select(account: account.id)
        Task { await loadItems() }
        if let room, !passwordUnreadable {
            fromSuggestion = true
            target = room
            screen = .compose
        } else {
            screen = .picker
        }
    }

    func select(account id: String) {
        accountId = id
        rooms = ShareDirectory.rooms(account: id)
        passwordUnreadable = AccountPassword.read(id) == nil
    }

    var account: ShareDirectory.AccountEntry? { accounts.first { $0.id == accountId } }

    /// Favourites first, then by latest activity; chats one may not write into are left out.
    /// Archived chats only as search hits, at the end.
    func visibleRooms(_ query: String) -> [ShareDirectory.Room] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = rooms.filter(\.canWrite).sorted { a, b in
            a.favorite != b.favorite ? a.favorite : a.lastActivity > b.lastActivity
        }
        guard !q.isEmpty else { return sorted.filter { !$0.archived } }
        let hits = sorted.filter { $0.name.localizedStandardContains(q) }
        return hits.filter { !$0.archived } + hits.filter(\.archived)
    }

    func cancel() {
        if let session {
            for ref in refs { session.discard(referenceId: ref) }
        }
        end(sent: false)
    }

    /// The last file row removed: the sheet closes, nothing is sent.
    func remove(_ f: SharedFile) {
        files.removeAll { $0.id == f.id }
        try? FileManager.default.removeItem(at: f.file.url.deletingLastPathComponent())
        if files.isEmpty { cancel() }
    }

    // MARK: Taking over what was shared

    private enum Loaded {
        case file(SharedFile)
        case url(String)
        case text(String)
        case failed
        case none
    }

    private func loadItems() async {
        var loaded: [Loaded] = []
        for item in items {
            for p in item.attachments ?? [] {
                loaded.append(await Self.load(p))
            }
        }
        var found: [SharedFile] = []
        var url: String?
        var texts: [String] = []
        for l in loaded {
            switch l {
            case .file(let f): found.append(f)
            case .url(let u): if url == nil { url = u }
            case .text(let t): texts.append(t)
            case .failed: unreadable = true
            case .none: break
            }
        }
        let joined = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !found.isEmpty {
            // A file wins over an address that came with it; text becomes the caption.
            files = found
            caption = joined
            if found.count == 1, found[0].isImage {
                let u = found[0].file.url
                preview = await Task.detached { Self.thumbnail(u, maxEdge: 1200) }.value
            }
        } else if let url {
            // An address without a file: the address, a title next to it is not used.
            text = url
        } else if !joined.isEmpty {
            text = joined
        } else {
            screen = .notice("Das lässt sich nicht teilen")
            return
        }
        itemsLoaded = true
    }

    /// Image, video or file first; an address only when there is none of them.
    private nonisolated static func load(_ p: NSItemProvider) async -> Loaded {
        let types = p.registeredTypeIdentifiers.compactMap(UTType.init)
        if let t = types.first(where: { $0.conforms(to: .image) || $0.conforms(to: .audiovisualContent) })
            ?? types.first(where: { $0.conforms(to: .data) && !$0.conforms(to: .text) && !$0.conforms(to: .url) }) {
            return await copy(p, type: t)
        }
        if types.contains(where: { $0.conforms(to: .url) }) {
            let item = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier)
            if let u = item as? URL {
                return u.isFileURL ? copy(fileAt: u, suggested: p.suggestedName) : .url(u.absoluteString)
            }
        }
        if let t = types.first(where: { $0.conforms(to: .text) }) {
            let item = try? await p.loadItem(forTypeIdentifier: t.identifier)
            switch item {
            case let s as String: return .text(s)
            case let s as NSAttributedString: return .text(s.string)
            case let u as URL where u.isFileURL: return copy(fileAt: u, suggested: p.suggestedName)
            case let d as Data:
                if p.suggestedName != nil { return await copy(p, type: t) }
                return String(data: d, encoding: .utf8).map { .text($0) } ?? .failed
            default: return .failed
            }
        }
        return types.isEmpty ? .none : .failed
    }

    /// As a file into its own folder (the name stays), never as `Data` in memory.
    private nonisolated static func copy(_ p: NSItemProvider, type: UTType) async -> Loaded {
        let suggested = p.suggestedName
        return await withCheckedContinuation { c in
            _ = p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                // The URL is gone after this handler.
                c.resume(returning: url.map { copy(fileAt: $0, suggested: suggested, type: type) } ?? .failed)
            }
        }
    }

    private nonisolated static func copy(fileAt url: URL, suggested: String?, type: UTType? = nil) -> Loaded {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var ext = url.pathExtension
        if ext.isEmpty { ext = type?.preferredFilenameExtension ?? "" }
        var name = (suggested?.isEmpty == false ? suggested! : url.deletingPathExtension().lastPathComponent)
            .replacingOccurrences(of: "/", with: "-")
        if !ext.isEmpty, (name as NSString).pathExtension.lowercased() != ext.lowercased() { name += ".\(ext)" }
        let dir = stagingDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let dest = dir.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            return .failed
        }
        // Name, size and type like "Datei" in the app.
        guard let f = PickedFile.read(dest) else { return .failed }
        return .file(SharedFile(file: f, isImage: isImage(f)))
    }

    private nonisolated static func isImage(_ f: PickedFile) -> Bool {
        guard f.mime.hasPrefix("image/"), f.mime != "image/gif", f.mime != "image/svg+xml" else { return false }
        return thumbnail(f.url, maxEdge: 64) != nil
    }

    nonisolated static func thumbnail(_ url: URL, maxEdge: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            ImagePrep.softwareDecode: false,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) }
    }

    // MARK: Sending

    func send() {
        guard canSend, let account, let target else { return }
        guard let password = AccountPassword.read(account.id) else {
            passwordUnreadable = true
            screen = .picker
            return
        }
        setSendState(.sending)
        beginActivity()
        let files = files
        let text = text
        let caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            // Images are prepared before anything is queued: a file that cannot be read
            // stops everything, nothing is sent.
            var prepared: [(path: String, name: String, mime: String, w: Int64, h: Int64)] = []
            for f in files {
                let img: PreparedImage? = f.isImage
                    ? await Task.detached(operation: { ImagePrep.prepare(url: f.file.url, into: Self.stagingDir, hardware: false, edge: Self.imageEdge) }).value
                    : nil
                if ended { return }
                if let img {
                    // The source file's name where there is one (the app: IMG_<second>.jpg).
                    let base = (f.file.name as NSString).deletingPathExtension
                    let name = base.isEmpty ? img.name : base + ".jpg"
                    prepared.append((img.url.path, name, "image/jpeg", Int64(img.width), Int64(img.height)))
                } else if FileManager.default.isReadableFile(atPath: f.file.url.path) {
                    prepared.append((f.file.url.path, f.file.name, f.file.mime, 0, 0))
                } else {
                    unreadableStop(f)
                    return
                }
            }
            let dir = Self.dataDir
            let s: TalkSession
            do {
                s = try TalkSession(server: account.server, user: account.loginName, appPassword: password,
                                    platform: .ios, listener: listener, dataDir: dir.path)
            } catch {
                logger.error("share session: \(String(describing: error), privacy: .public)")
                setSendState(.failed("Nicht gesendet"))
                return
            }
            session = s
            await s.startSending()
            // Cancelled while the session started: `end` has shut it down already.
            if ended { return }
            if files.isEmpty {
                let ref = newReferenceId()
                refs = [ref]
                _ = s.enqueueText(token: target.token, text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                  mentions: [], replyTo: nil, referenceId: ref)
            } else {
                for (i, p) in prepared.enumerated() {
                    let ref = newReferenceId()
                    do {
                        _ = try s.enqueueFile(token: target.token, localPath: p.path, name: p.name, mime: p.mime,
                                              width: p.w, height: p.h, caption: i == prepared.count - 1 ? caption : "",
                                              mentions: [], replyTo: nil, referenceId: ref)
                        refs.append(ref)
                    } catch {
                        for r in refs { s.discard(referenceId: r) }
                        refs = []
                        unreadableStop(files[i])
                        return
                    }
                }
            }
            total = refs.count
            update(s.pending(token: target.token))
        }
    }

    /// "Erneut versuchen": waiting and failed items go again at once.
    func retry() {
        guard let session, let target else { return }
        setSendState(.sending)
        session.networkChanged()
        for p in session.pending(token: target.token) where p.state != .sending && refs.contains(p.message.referenceId) {
            session.retrySend(referenceId: p.message.referenceId)
        }
    }

    /// `OutboxChanged` of the target chat.
    func update(_ pending: [PendingMessage]) {
        guard sendState != .idle, !refs.isEmpty else { return }
        let mine = pending.filter { refs.contains($0.message.referenceId) }
        if mine.isEmpty {
            done = refs.count
            progress = 1
            sent()
            return
        }
        done = refs.count - mine.count
        let current = mine.first { $0.state == .sending }
        progress = (Double(done) + Double(max(0, current?.progress ?? 0))) / Double(max(1, refs.count))
        if let failed = mine.first(where: { $0.state == .failed }) {
            let reason = SendFailure.reason(failed.error)
            setSendState(.failed(reason.map { "Nicht gesendet: \($0)" } ?? "Nicht gesendet"))
        } else if current == nil, mine.contains(where: { $0.state == .waiting }) {
            setSendState(.waiting)
        } else {
            setSendState(.sending)
        }
    }

    private func unreadableStop(_ f: SharedFile) {
        unreadable = true
        files.removeAll { $0.id == f.id }
        session?.shutdown()
        session = nil
        setSendState(.idle)
        endActivity()
        if files.isEmpty && !isTextOnly { cancel() }
    }

    private func sent() {
        guard let account, let target else { return }
        let picture = ShareDirectory.avatarURL(account: account.id, token: target.token, version: target.avatarVersion, dark: false)
            .flatMap { UIImage(contentsOfFile: $0.path) }
        ShareSuggestions.donate(account: account.id, room: target, picture: picture, accent: accent.light.accent)
        end(sent: true)
    }

    private func end(sent: Bool) {
        ended = true
        session?.shutdown()
        session = nil
        refs = []
        Self.clearFolders()
        endActivity()
        finish(sent)
    }

    private func setSendState(_ s: SendState) {
        let was = locked
        sendState = s
        if was != locked { onLockChange(locked) }
    }

    // MARK: Leaving the source app while sending

    /// Asks iOS for time to finish when the sheet's app is left; ends with the sending.
    private func beginActivity() {
        guard activity == nil else { return }
        let sem = DispatchSemaphore(value: 0)
        activity = sem
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Wolkenfunk sendet") { expired in
            if expired { sem.signal() } else { sem.wait() }
        }
    }

    private func endActivity() {
        activity?.signal()
        activity = nil
    }

    // MARK: Folders

    /// The core's data folder of the extension (outbox), emptied at every start: nothing
    /// is ever sent later.
    nonisolated static var dataDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("share", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Copies of the shared items and prepared images.
    nonisolated static var stagingDir: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    nonisolated static func clearFolders() {
        try? FileManager.default.removeItem(at: dataDir)
        try? FileManager.default.removeItem(at: stagingDir)
    }
}

/// Only `OutboxChanged` matters here; `messagesAdded`, `roomsChanged` and the rest are
/// ignored (the extension has no chat list).
final class ShareListener: CoreListener, @unchecked Sendable {
    weak var model: ShareModel?

    init(model: ShareModel) {
        self.model = model
    }

    func onEvent(event: CoreEvent) {
        guard case .outboxChanged(let token, let items) = event else { return }
        Task { @MainActor [weak self] in
            guard let model = self?.model, model.target?.token == token else { return }
            model.update(items)
        }
    }
}
