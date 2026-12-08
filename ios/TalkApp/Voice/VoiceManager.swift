import AVFoundation
import Observation
import UIKit

/// A recording in progress. `locked`: hands-free (slid up), else the finger holds the mic.
struct RecordingUi: Equatable {
    /// Account and conversation the recording belongs to.
    let account: String
    let token: String
    var durationMs: Int64 = 0
    /// Last levels 0…1, oldest first.
    var levels: [Float] = []
    var locked = false
    /// Close to the one-hour limit.
    var warn = false
}

/// Something the player can play: a message's audio or the recording of a call.
struct VoiceSource {
    let key: String
    let title: String
    let artist: String
    /// The local file, downloaded once.
    let file: @MainActor () async -> String?
}

/// Voice messages (port of Android `VoiceManager.kt`): Signal's hold / slide-to-cancel /
/// slide-up-to-lock recording, drafts that survive interruptions and restarts, playback.
///
/// Like Signal, a recording stops and stays as draft when the app leaves the foreground
/// (screen off, app switch, call), audio is interrupted or one hour is reached; the screen
/// stays on while recording.
@MainActor
@Observable
final class VoiceManager {
    static let levelBars = 40
    static let warnBeforeMs: Int64 = 5 * 60 * 1000
    /// Free space needed to start (an hour is ~29 MB).
    static let minFreeBytes: Int64 = 40 * 1024 * 1024
    /// Received voice messages up to this size are fetched right away (waveform).
    static let autoFetchBytes: Int64 = 15 * 1024 * 1024

    private(set) var recording: RecordingUi?
    /// Unsent recording per account and conversation (`key`; absent: not loaded yet).
    private(set) var drafts: [String: VoiceDraft] = [:]
    @ObservationIgnored private var loadedDrafts = Set<String>()

    let player = VoicePlayer()

    @ObservationIgnored private weak var store: SessionStore?
    @ObservationIgnored private var core: VoiceRecording?
    @ObservationIgnored private var capture: VoiceCapture?
    @ObservationIgnored private let maxMs = Int64(voiceMaxDurationMs())
    /// Observed: a bubble shows the waveform as soon as it is known, even if it was re-created.
    private var infos: [String: AudioInfo] = [:]
    /// Running fetch + analysis per message: not tied to a view, so scrolling or a cell
    /// reconfiguration does not cancel (and restart) the download.
    @ObservationIgnored private var infoTasks: [String: Task<AudioInfo?, Never>] = [:]
    /// Transcripts shown whole ("Ganzer Text") and voice messages the server is turning into
    /// text right now (docs/transcripts.md), by `messageKey`.
    private(set) var openTexts = Set<String>()
    private(set) var transcribing = Set<String>()

    init(store: SessionStore) {
        self.store = store
        player.onEnded = { [weak self] key in self?.playNext(after: key) }
    }

    private var session: TalkSession? { store?.session }

    /// Drafts and waveforms per account (docs/accounts.md): tokens and message ids of
    /// different servers overlap.
    private var account: String { store?.activeId ?? "" }

    private func key(_ token: String) -> String { "\(account)/\(token)" }

    func draft(_ token: String) -> VoiceDraft? { drafts[key(token)] }

    /// The recording of this chat in the active account.
    func recording(for token: String) -> RecordingUi? {
        recording.flatMap { $0.token == token && $0.account == account ? $0 : nil }
    }

    // MARK: Recording

    /// Asks for the microphone (first time) – `true` once allowed.
    func ensurePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied:
            Toast.show("Mikrofon in den Einstellungen erlauben, um Sprachnachrichten aufzunehmen.")
            return false
        default:
            return await AVAudioApplication.requestRecordPermission()
        }
    }

    var permissionGranted: Bool { AVAudioApplication.shared.recordPermission == .granted }

    /// Starts recording for `token` (permission must be granted). `false`: not started.
    func start(_ token: String) -> Bool {
        guard core == nil, let s = session else { return false }
        let free = (try? SessionStore.dataDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? Int64.max
        if free < Self.minFreeBytes {
            Toast.show("Zu wenig freier Speicher für eine Aufnahme.")
            return false
        }
        if CallAudio.shared.inCall || VoiceCapture.callActive() {
            Toast.show("Während eines Anrufs kann nicht aufgenommen werden.")
            return false
        }
        player.stop()
        do {
            try VoiceCapture.prepareSession()
        } catch {
            Toast.show("Das Mikrofon lässt sich nicht öffnen.")
            return false
        }
        let rate = VoiceCapture.inputSampleRate()
        let rec: VoiceRecording
        do {
            rec = try s.startVoice(token: token, sampleRate: UInt32(rate))
        } catch {
            Toast.show("Aufnahme nicht möglich: \(error.localizedDescription)")
            return false
        }
        let cap = VoiceCapture(recording: rec, sampleRate: Double(UInt32(rate)))
        cap.onStatus = { [weak self] st in self?.status(st) }
        cap.onInterrupted = { [weak self] notice in
            Task { await self?.stopToDraft(notice: notice) }
        }
        guard cap.start() else {
            rec.cancel()
            Toast.show("Das Mikrofon lässt sich nicht öffnen.")
            return false
        }
        core = rec
        capture = cap
        recording = RecordingUi(account: account, token: token)
        Log.voice.info("recording at \(Int(rate)) Hz")
        UIApplication.shared.isIdleTimerDisabled = true
        Haptics.tap()
        return true
    }

    private func status(_ st: RecordingStatus) {
        guard var r = recording else { return }
        r.durationMs = Int64(st.durationMs)
        r.levels.append(st.level)
        if r.levels.count > Self.levelBars { r.levels.removeFirst(r.levels.count - Self.levelBars) }
        r.warn = r.durationMs >= maxMs - Self.warnBeforeMs
        recording = r
    }

    func lock() {
        recording?.locked = true
        Haptics.light()
    }

    /// The recording's core handle, capture and draft key.
    private func endCapture() -> (VoiceRecording, VoiceCapture?, String)? {
        guard let rec = core, let r = recording else { return nil }
        let token = "\(r.account)/\(r.token)"
        let cap = capture
        core = nil
        capture = nil
        UIApplication.shared.isIdleTimerDisabled = false
        return (rec, cap, token)
    }

    /// Ends the recording as the chat's draft. Returns it (`nil`: shorter than a second).
    @discardableResult
    func stopToDraft(notice: String? = nil) async -> VoiceDraft? {
        guard let (rec, cap, token) = endCapture() else { return nil }
        let draft: VoiceDraft? = await Task.detached {
            cap?.stop()
            do {
                return try rec.finish()
            } catch {
                Log.voice.error("finish failed: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }.value
        Log.voice.info("stopped: draft \(draft.map { "\($0.durationMs) ms" } ?? "none", privacy: .public)")
        recording = nil
        drafts[token] = draft
        loadedDrafts.insert(token)
        if let notice, draft != nil { Toast.show(notice) }
        return draft
    }

    /// Fire-and-forget `stopToDraft` (app left the foreground, chat closed).
    func interrupt() {
        if core != nil { Task { await stopToDraft() } }
    }

    /// A call starts: a recording becomes a draft, playback stops (rule 12 of docs/calls.md).
    func stopForCall() {
        interrupt()
        player.stop()
    }

    func cancel() {
        guard let (rec, cap, _) = endCapture() else { return }
        recording = nil
        Haptics.light()
        Task.detached {
            cap?.stop()
            rec.cancel()
        }
    }

    /// Released finger or send button of the locked bar: stop and send.
    func sendRecording(replyTo: MessageView?, onSent: @escaping () -> Void) {
        guard let token = recording?.token else { return }
        Task {
            if await stopToDraft() == nil {
                Toast.show("Zum Aufnehmen gedrückt halten")
            } else {
                sendDraft(token, replyTo: replyTo, onSent: onSent)
            }
        }
    }

    func loadDraft(_ token: String) {
        guard recording(for: token) == nil, let s = session else { return }
        // Under the account it was asked for, even if another one is active by now.
        let key = key(token)
        Task.detached {
            let d = s.voiceDraft(token: token)
            await MainActor.run {
                self.drafts[key] = d
                self.loadedDrafts.insert(key)
            }
        }
    }

    func discardDraft(_ token: String) {
        if let d = drafts[key(token)] { player.stop(draftKey(d)) }
        drafts[key(token)] = nil
        guard let s = session else { return }
        Task.detached { s.discardVoiceDraft(token: token) }
    }

    func sendDraft(_ token: String, replyTo: MessageView?, onSent: @escaping () -> Void = {}) {
        guard let s = session else { return }
        if let d = drafts[key(token)] { player.stop(draftKey(d)) }
        do {
            _ = try s.sendVoiceDraft(token: token, name: Format.voiceFileName(), replyTo: replyTo?.toReply, referenceId: newReferenceId())
        } catch {
            Toast.show("Senden nicht möglich: \(error.localizedDescription)")
            return
        }
        store?.donateShare(token)
        drafts[key(token)] = nil
        BackgroundSender.shared.queued()
        onSent()
    }

    /// Sign-out of the active account: nothing of it may keep running.
    func reset() {
        cancel()
        player.stop()
        infoTasks.values.forEach { $0.cancel() }
        infoTasks.removeAll()
    }

    /// A removed account's drafts and waveforms.
    func forget(account id: String) {
        let prefix = "\(id)/"
        drafts = drafts.filter { !$0.key.hasPrefix(prefix) }
        loadedDrafts = loadedDrafts.filter { !$0.hasPrefix(prefix) }
        infos = infos.filter { !$0.key.hasPrefix(prefix) }
        openTexts = openTexts.filter { !$0.hasPrefix(prefix) }
    }

    // MARK: Playback

    func draftKey(_ d: VoiceDraft) -> String { "draft:\(d.id)" }

    func messageKey(_ m: UiMessage) -> String { "\(account)/\(m.key)" }

    /// Local file of a message's audio: the outbox copy while pending, else downloaded once.
    func localFile(_ m: UiMessage) async -> String? {
        guard let a = m.msg.attachment else { return nil }
        if let local = m.localFile, m.status != nil || a.id.isEmpty { return local }
        return await localFile(a)
    }

    private func localFile(_ a: FileAttachment) async -> String? {
        guard let s = session else { return nil }
        do {
            return try await s.fetchFile(path: a.path, size: a.size)
        } catch {
            Log.media.error("fetch \(a.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Duration and waveform (cached in memory; the core caches on disk).
    func info(_ key: String, path: String) async -> AudioInfo? {
        if let hit = infos[key] { return hit }
        guard let s = session else { return nil }
        do {
            let i = try await s.audioInfo(localPath: path)
            infos[key] = i
            return i
        } catch {
            Log.media.error("audio info \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func cachedInfo(_ key: String) -> AudioInfo? { infos[key] }

    /// Downloads (if needed) and analyses an audio file once.
    func loadInfo(_ source: VoiceSource) async -> AudioInfo? {
        let key = source.key
        if let hit = infos[key] { return hit }
        if let running = infoTasks[key] { return await running.value }
        let task = Task { [weak self] () -> AudioInfo? in
            guard let self, let path = await source.file() else { return nil }
            return await self.info(key, path: path)
        }
        infoTasks[key] = task
        let result = await task.value
        infoTasks[key] = nil
        return result
    }

    private func author(_ m: UiMessage) -> String { m.msg.author.isEmpty || m.msg.isOwn ? "Du" : m.msg.author }

    func source(_ m: UiMessage) -> VoiceSource {
        VoiceSource(key: messageKey(m), title: "Sprachnachricht", artist: author(m)) { [weak self] in await self?.localFile(m) }
    }

    /// A file that is not a message of its own: the recording of a call.
    func source(_ a: FileAttachment) -> VoiceSource {
        VoiceSource(key: "\(account)/file:\(a.id)", title: "Aufnahme", artist: "Anruf") { [weak self] in await self?.localFile(a) }
    }

    /// A voice message or audio file in the media overview.
    func source(_ item: MediaItem, _ a: FileAttachment) -> VoiceSource {
        VoiceSource(
            key: "\(account)/file:\(a.id)", title: a.voiceMessage ? "Sprachnachricht" : a.name,
            artist: item.isOwn ? "Du" : item.author
        ) { [weak self] in await self?.localFile(a) }
    }

    func toggle(_ s: VoiceSource) {
        player.toggle(s.key, title: s.title, artist: s.artist, resolve: s.file)
    }

    func seek(_ s: VoiceSource, fraction: Double) {
        player.seek(s.key, fraction: fraction, title: s.title, artist: s.artist, resolve: s.file)
    }

    func toggleDraft(_ d: VoiceDraft) {
        let path = d.path
        player.toggle(draftKey(d), title: "Entwurf", artist: "Sprachnachricht") { path }
    }

    func seekDraft(_ d: VoiceDraft, fraction: Double) {
        let path = d.path
        player.seek(draftKey(d), fraction: fraction, title: "Entwurf", artist: "Sprachnachricht") { path }
    }

    /// After a voice message ends, the next newer one of the open chat follows.
    private func playNext(after key: String) {
        guard let store, let token = store.activeToken, let messages = store.chats[token]?.messages,
              let i = messages.firstIndex(where: { messageKey($0) == key }) else { return }
        guard let next = messages[(i + 1)...].first(where: { $0.status == nil && $0.msg.attachment?.voiceMessage == true })
        else { return }
        toggle(source(next))
    }

    // MARK: Transcripts (docs/transcripts.md)

    /// "Ganzer Text" / "Weniger".
    func toggleText(_ m: UiMessage) {
        let key = messageKey(m)
        if openTexts.remove(key) == nil { openTexts.insert(key) }
    }

    /// "Transkribieren": the text comes with `messagesUpdated` and stays on this device.
    func transcribe(_ m: UiMessage) {
        let key = messageKey(m)
        guard let s = session, transcribing.insert(key).inserted else { return }
        Task {
            let error = await s.transcribe(token: m.msg.token, messageId: m.msg.id)
            transcribing.remove(key)
            if let error { Toast.show(error) }
        }
    }
}
