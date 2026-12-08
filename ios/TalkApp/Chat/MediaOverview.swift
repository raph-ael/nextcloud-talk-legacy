import SwiftUI
import UIKit

/// What was shared in a chat (docs/media.md): the info page of a chat that is no group, the
/// newest pictures on both info pages, and the overview with its tabs.

/// "Chat-Info": picture, name, notifications and media.
struct ChatInfoView: View {
    let store: SessionStore
    let token: String

    var body: some View {
        Group {
            if let room = store.room(token) {
                List {
                    Section {
                        VStack(spacing: 12) {
                            Avatar(name: room.name, size: 80, token: token, version: room.avatarVersion, status: room.status)
                            Text(room.name)
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(Talk.onSurface)
                                .multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("chat-info-name")
                            if let line = room.status?.line, !line.isEmpty {
                                Text(line)
                                    .font(.system(size: 15))
                                    .foregroundStyle(Talk.muted)
                                    .multilineTextAlignment(.center)
                                    .padding(.top, -6)
                                    .accessibilityIdentifier("chat-info-status")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    Section { NotificationsRow(store: store, room: room) }
                    MediaStrip(store: store, token: token)
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(20)
                .scrollContentBackground(.hidden)
                .background(Talk.groupedBackground)
            } else {
                Talk.groupedBackground.ignoresSafeArea()
            }
        }
        .navigationTitle("Chat-Info")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Talk.groupedBackground, for: .navigationBar)
    }
}

/// On the info pages: the newest pictures and "Alle anzeigen".
struct MediaStrip: View {
    let store: SessionStore
    let token: String
    @State private var recent: [MediaItem] = []
    @State private var viewing: MediaViewerTarget?

    var body: some View {
        Section {
            if !recent.isEmpty {
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { i in
                        if i < recent.count {
                            MediaTile(item: recent[i], radius: 8) { MediaOpen.tile(recent[i], among: recent, viewing: $viewing) }
                        } else {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                .listRowBackground(Talk.groupedRow)
            }
            Button("Alle anzeigen") { store.openMedia(token) }
                .frame(minHeight: 44)
                .accessibilityIdentifier("media-all")
                .listRowBackground(Talk.groupedRow)
                // Again after the overview, where something may have been deleted.
                .task {
                    guard let s = try? await store.session?.mediaSummary(token: token) else { return }
                    recent = Array(s.recent.prefix(4))
                }
                .fullScreenCover(item: $viewing) { MediaViewer(target: $0) }
        } header: {
            SettingsHeader("Medien, Dateien und Links")
        }
    }
}

extension MediaItem {
    /// Shows in the viewer; everything else in the tab opens elsewhere.
    var isPicture: Bool { attachment.map { $0.isImage && $0.previewAvailable } ?? false }
}

@MainActor
private enum MediaOpen {
    static func tile(_ item: MediaItem, among items: [MediaItem], viewing: Binding<MediaViewerTarget?>) {
        guard let a = item.attachment else { return }
        if item.isPicture {
            viewing.wrappedValue = MediaViewerTarget(items: items.filter(\.isPicture), start: item.key)
        } else if a.mimetype.hasPrefix("video/") {
            url(a.link)
        } else {
            FileOpener.shared.open(a)
        }
    }

    static func url(_ link: String) {
        if let url = URL(string: link) { UIApplication.shared.open(url) }
    }
}

/// A square preview; a video or a picture without one shows its name.
private struct MediaTile: View {
    let item: MediaItem
    var radius: CGFloat = 0
    let onOpen: () -> Void
    @State private var image: UIImage?

    var body: some View {
        if let a = item.attachment {
            let video = a.mimetype.hasPrefix("video/")
            let media = SessionStore.shared.media
            let shown = image ?? media.cachedTile(a.id)
            Button(action: onOpen) {
                Talk.chip
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let shown {
                            Image(uiImage: shown).resizable().scaledToFill()
                        } else if !a.previewAvailable {
                            Text(a.name)
                                .font(.system(size: 12))
                                .foregroundStyle(Talk.muted)
                                .lineLimit(video ? 1 : 3)
                                .truncationMode(.middle)
                                .multilineTextAlignment(.center)
                                .padding(6)
                                // Below the play button.
                                .frame(maxHeight: .infinity, alignment: video ? .bottom : .center)
                        }
                    }
                    .overlay {
                        if video {
                            Image(systemName: "play.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(.black.opacity(0.5), in: Circle())
                        } else if FileOpener.shared.isLoading(a) {
                            ProgressView()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: radius))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .task(id: a.id) {
                guard a.previewAvailable, shown == nil else { return }
                image = await media.tile(a.id)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(video ? "Video" : "Bild") \(a.name)")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("media-tile")
        }
    }
}

// MARK: - Overview

private extension MediaTab {
    static let shown: [MediaTab] = [.media, .files, .audio, .links, .recordings]

    var label: String {
        switch self {
        case .media: "Medien"
        case .files: "Dateien"
        case .audio: "Audio"
        case .links: "Links"
        case .recordings: "Aufnahmen"
        }
    }

    var empty: String {
        switch self {
        case .media: "Keine Bilder oder Videos"
        case .files: "Keine Dateien"
        case .audio: "Keine Sprachnachrichten oder Audiodateien"
        case .links: "Keine Links"
        case .recordings: "Keine Aufnahmen"
        }
    }
}

struct MediaOverview: View {
    let store: SessionStore
    let token: String
    @State private var tab = MediaTab.media
    @State private var recordings = false

    var body: some View {
        VStack(spacing: 0) {
            tabs
            if let room = store.room(token) {
                MediaList(store: store, room: room, tab: tab).id(tab)
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Talk.background)
        .navigationTitle(store.room(token)?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Talk.background, for: .navigationBar)
        .task {
            if let s = try? await store.session?.mediaSummary(token: token) { recordings = s.hasRecordings }
        }
    }

    /// The chips of the folder row above the chat list, narrower: five of them fit.
    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(MediaTab.shown.filter { $0 != .recordings || recordings }, id: \.self) { t in
                        let selected = t == tab
                        Button { tab = t } label: {
                            Text(t.label)
                                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Talk.onSurface : Talk.muted)
                                .padding(.horizontal, 11)
                                .frame(minHeight: 36)
                                .background(selected ? Talk.surfaceVariant : Color.clear, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("media-tab:\(t.label)")
                        .id(t)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: tab) { _, t in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(t) } }
        }
    }
}

private struct MediaList: View {
    let store: SessionStore
    let room: RoomView
    let tab: MediaTab

    @State private var items: [MediaItem] = []
    @State private var loaded = false
    @State private var cursor: Int64?
    @State private var incomplete = false
    @State private var failed = false
    @State private var loading = false
    @State private var viewing: MediaViewerTarget?
    @State private var call: CallPageTarget?
    @State private var deleting: MediaItem?
    @State private var busy = false
    private var token: String { room.token }

    private struct Group: Identifiable {
        let id: String
        var items: [MediaItem]
    }

    private var groups: [Group] {
        var out: [Group] = []
        for item in items {
            let label = Format.mediaSection(item.call.flatMap { Format.callStart($0.started) } ?? item.timestamp)
            if out.last?.id == label {
                out[out.count - 1].items.append(item)
            } else {
                out.append(Group(id: label, items: [item]))
            }
        }
        return out
    }

    var body: some View {
        ScrollView {
            if tab == .media {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) { sections }
                    .padding(.horizontal, 2)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) { sections }
            }
            footer
        }
        .accessibilityIdentifier("media-list")
        .task { if !loaded { load(nil) } }
        .fullScreenCover(item: $viewing) { MediaViewer(target: $0) }
        .sheet(item: $call) { target in
            CallPage(target: target, onShare: room.canChat ? { await share(target) } : nil)
        }
        .confirmationDialog(
            deleting?.call != nil ? "Aus dem Chat löschen?" : "Nachricht löschen?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { item in
            Button("Löschen", role: .destructive) { remove(item) }
            Button("Abbrechen", role: .cancel) {}
        } message: { item in
            Text(ChatView.deleteQuestion(call: item.call != nil, own: true, author: "", file: item.attachment != nil))
        }
    }

    private var sections: some View {
        ForEach(groups) { g in
            Section {
                ForEach(g.items, id: \.key) { item in
                    entry(item).contextMenu { menu(item) }
                }
            } header: {
                Text(g.id)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Talk.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, tab == .media ? 14 : 16)
                    .padding(.top, 14)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if failed {
            LoadFailed(text: store.connection == .offline ? "Keine Verbindung" : "Konnte nicht geladen werden") { load(cursor) }
        } else if !loaded || cursor != nil {
            // Comes into view at the end: the next page, and again while it still shows.
            LazyVStack {
                ProgressView().padding(24).task(id: cursor) { if loaded, let cursor { load(cursor) } }
            }
        } else if items.isEmpty {
            note(tab.empty).padding(.top, 40).accessibilityIdentifier("media-empty")
        }
        if incomplete && loaded && cursor == nil { note("Ältere Links fehlen vielleicht noch.") }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Talk.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(24)
    }

    @ViewBuilder private func entry(_ item: MediaItem) -> some View {
        if tab == .media {
            MediaTile(item: item) { MediaOpen.tile(item, among: items, viewing: $viewing) }
        } else if let c = item.call {
            MediaCallRow(store: store, token: token, item: item, info: c) { call = CallPageTarget(item, token: token) }
        } else if !item.url.isEmpty {
            MediaRow(icon: "link", title: Self.bare(item.url), sub: item.text, who: who(item)) { MediaOpen.url(item.url) }
        } else if let a = item.attachment, a.isAudio {
            VStack(alignment: .leading, spacing: 4) {
                AudioPlayerView(
                    source: store.voice.source(item, a), size: a.size, textColor: Talk.onSurface, metaColor: Talk.muted,
                    page: true, label: a.voiceMessage ? "Sprachnachricht" : a.name
                )
                MediaRowText(title: a.voiceMessage ? "Sprachnachricht" : a.name, sub: item.text, who: who(item))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Talk.background)
        } else if let a = item.attachment {
            let contact = !a.contactName.isEmpty
            MediaRow(
                icon: FileIcon.name(a.mimetype), contact: a.contactName, loading: FileOpener.shared.isLoading(a),
                title: contact ? a.contactName : a.name, sub: item.text,
                who: "\(contact ? "Kontakt" : Format.fileSize(a.size)) · \(who(item))"
            ) { FileOpener.shared.open(a) }
        }
    }

    private func who(_ item: MediaItem) -> String {
        "\(item.isOwn ? "Du" : item.author) · \(Format.listTime(item.timestamp))"
    }

    private static func bare(_ url: String) -> String {
        let s = String(url.replacing(/^https?:\/\/(www\.)?/, with: ""))
        return s.hasSuffix("/") ? String(s.dropLast()) : s
    }

    @ViewBuilder private func menu(_ item: MediaItem) -> some View {
        if item.messageId > 0 {
            Button("Im Chat anzeigen", systemImage: "bubble.left") { store.showInChat(token, item.messageId) }
        }
        if !item.url.isEmpty {
            Button("Link kopieren", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = item.url
                Toast.show("Link kopiert")
            }
        }
        if let a = item.attachment, !a.path.isEmpty {
            Button("Teilen", systemImage: "square.and.arrow.up") { FileOpener.shared.share(a) }
        }
        if item.call?.private == true, room.canChat, let target = CallPageTarget(item, token: token) {
            Button("Für alle in den Chat stellen", systemImage: "person.2") { Task { _ = await share(target) } }
        }
        if !item.ownIds.isEmpty && room.canChat {
            Button("Löschen", systemImage: "trash", role: .destructive) { deleting = item }
                // The icon would take the app's accent colour.
                .tint(Talk.danger)
        }
    }

    // MARK: Actions

    private func load(_ from: Int64?) {
        guard !loading, let s = store.session else { return }
        loading = true
        failed = false
        // Not tied to a row: scrolling must not cancel it.
        Task {
            do {
                let page = try await s.mediaPage(token: token, tab: tab, cursor: from)
                items = from == nil ? page.items : items + page.items
                cursor = page.cursor
                incomplete = page.incomplete
                loaded = true
            } catch {
                failed = true
            }
            loading = false
        }
    }

    private func share(_ target: CallPageTarget) async -> Bool {
        guard !busy, let s = store.session, case .media(let token, let key) = target.source else { return false }
        busy = true
        defer { busy = false }
        do {
            try await s.shareOwnRecording(token: token, key: key)
        } catch {
            Toast.show(CallController.message(error, fallback: "Hat nicht geklappt"))
            return false
        }
        Toast.show("Die Aufnahme steht jetzt im Chat")
        load(nil)
        return true
    }

    private func remove(_ item: MediaItem) {
        guard !busy, let s = store.session else { return }
        busy = true
        Task {
            var error: String?
            for id in item.ownIds {
                error = await s.deleteMessage(token: token, messageId: id)
                if error != nil { break }
            }
            busy = false
            if let error { Toast.show(error) }
            // A recording stays with the user: only the server knows what is left of the entry.
            if item.call != nil {
                load(nil)
            } else if error == nil {
                withAnimation(.easeOut(duration: 0.2)) { items.removeAll { $0.key == item.key } }
            }
        }
    }
}

private struct MediaRowText: View {
    let title: String
    let sub: String
    let who: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Talk.onSurface).lineLimit(1).truncationMode(.middle)
            if !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundStyle(Talk.muted).lineLimit(2) }
            if !who.isEmpty { Text(who).font(.system(size: 13)).foregroundStyle(Talk.muted).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}

private struct MediaRow: View {
    let icon: String
    var contact = ""
    var loading = false
    let title: String
    let sub: String
    let who: String
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                ZStack {
                    if !contact.isEmpty && !loading {
                        Avatar(name: contact, size: 40)
                    } else {
                        Circle().fill(Talk.chip)
                        if loading {
                            ProgressView()
                        } else {
                            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Talk.onSurface)
                        }
                    }
                }
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
                MediaRowText(title: title, sub: sub, who: who)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Talk.background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("media-row")
    }
}

/// One entry per call: when, the first line of its summary, how long and who has it.
private struct MediaCallRow: View {
    let store: SessionStore
    let token: String
    let item: MediaItem
    let info: MediaCall
    let onOpen: () -> Void
    @State private var summary = ""

    var body: some View {
        let state = info.private ? (item.messageId > 0 ? "Aufnahme nur bei dir" : "Nur du") : item.isOwn ? "Von dir geteilt" : ""
        MediaRow(
            icon: "phone.fill", title: info.recorded.isEmpty ? info.title : info.recorded,
            sub: Format.summaryLine(info.summary.isEmpty ? summary : info.summary),
            who: [info.recorded.isEmpty ? "" : info.title, state].filter { !$0.isEmpty }.joined(separator: " · "),
            onOpen: onOpen
        )
        // Only what is looked at: every summary is a file of its own.
        .task(id: item.key) {
            guard info.hasSummary, info.summary.isEmpty, summary.isEmpty else { return }
            if let texts = try? await store.session?.mediaCallTexts(token: token, key: item.key) { summary = texts.summary }
        }
    }
}

// MARK: - Viewer

struct MediaViewerTarget: Identifiable {
    let items: [MediaItem]
    let start: String
    var id: String { start }
}

/// The loaded pictures in full screen: swipe to the next, pinch or double tap to zoom, drag
/// down to close.
struct MediaViewer: View {
    let target: MediaViewerTarget
    @Environment(\.dismiss) private var dismiss
    @State private var shown: String

    init(target: MediaViewerTarget) {
        self.target = target
        _shown = State(initialValue: target.start)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            TabView(selection: $shown) {
                ForEach(target.items, id: \.key) { item in
                    if let a = item.attachment { MediaViewerPage(file: a) { dismiss() }.ignoresSafeArea().tag(item.key) }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .accessibilityLabel("Schließen")
            .accessibilityIdentifier("viewer-close")
        }
        .statusBarHidden()
    }
}

private struct MediaViewerPage: View {
    let file: FileAttachment
    let onClose: () -> Void
    @State private var full: UIImage?

    var body: some View {
        let media = SessionStore.shared.media
        ZStack {
            if let image = full ?? media.cachedPreview(file.id) ?? media.cachedTile(file.id) {
                ZoomImage(image: image, onClose: onClose)
                    .accessibilityElement()
                    .accessibilityLabel(file.name)
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("viewer-image")
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: file.id) { if full == nil { full = await media.fullImage(file.id) } }
        // Large pictures: only the one shown and its neighbours stay decoded.
        .onDisappear { full = nil }
    }
}

/// A scroll view of its own: while the picture is not zoomed, sideways drags go to the pages.
private struct ZoomImage: UIViewRepresentable {
    let image: UIImage
    let onClose: () -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView() }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.onClose = onClose
        view.show(image)
    }

    static func dismantleUIView(_ view: ZoomView, coordinator: ()) { view.onClose = nil }
}

private final class ZoomView: UIScrollView, UIScrollViewDelegate {
    var onClose: (() -> Void)?
    private let picture = UIImageView()
    private var laidOut = CGSize.zero
    private lazy var closePan = UIPanGestureRecognizer(target: self, action: #selector(dragged))

    init() {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 6
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        bouncesZoom = true
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        picture.contentMode = .scaleAspectFit
        addSubview(picture)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        double.numberOfTapsRequired = 2
        addGestureRecognizer(double)
        addGestureRecognizer(closePan)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: UIImage) {
        guard picture.image !== image else { return }
        picture.image = image
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut, bounds.width > 0 else { return }
        laidOut = bounds.size
        zoomScale = 1
        picture.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g === closePan {
            let v = closePan.velocity(in: self)
            return zoomScale <= 1 && v.y > abs(v.x)
        }
        if g === panGestureRecognizer && zoomScale <= 1 { return false }
        return super.gestureRecognizerShouldBegin(g)
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        if g.state == .ended && g.translation(in: self).y > 120 { onClose?() }
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if zoomScale > 1 {
            setZoomScale(1, animated: true)
        } else {
            let p = g.location(in: picture), size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
