import SwiftUI

/// Conversation list with Signal's layout: the row of folders above it (docs/folders.md),
/// the chats of the chosen folder with "Favoriten" first, 48 pt avatars, two-line previews,
/// unread badges, relative times (port of Android `RoomListScreen.kt`).
struct RoomListView: View {
    @Bindable var store: SessionStore
    @State private var query = ""
    @State private var newMessage = false
    /// Chat for which "Ordner erstellen …" asks the name.
    @State private var newFolderFor: String?
    @State private var folderName = ""
    /// Account menu (two accounts and more) and what follows once it is closed.
    @State private var accountMenu = false
    @State private var afterMenu: AccountMenuAction?
    /// Hits in the messages under the chats (docs/search.md "Suche über alle Chats").
    @State private var search = MessageSearch(limit: 50)

    var body: some View {
        // The chosen folder from the core (docs/folders.md); a search goes over all chats.
        let q = query.trimmingCharacters(in: .whitespaces)
        let sections = store.folderRooms(q)
        let folders = store.folders()
        let current = folders.first { $0.id == store.folder }
        let hits = search.query == query ? search.results : nil
        // Relative times ("5 Min.") need a clock.
        TimelineView(.periodic(from: .now, by: 30)) { context in
          ScrollViewReader { proxy in
            List {
                // Where a tap on a folder jumps to.
                Color.clear
                    .frame(height: 0)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Talk.background)
                    .accessibilityHidden(true)
                    .id(Self.top)
                ForEach(sections, id: \.id) { section in
                    if section.title.isEmpty {
                        rows(section, now: context.date)
                    } else {
                        // "Favoriten", "Chats", "Archiviert": plain titles, nothing collapses.
                        Section {
                            rows(section, now: context.date)
                        } header: {
                            PlainSectionTitle(title: section.title)
                        }
                    }
                }
                if let hits, !hits.hits.isEmpty || hits.chatsDone < hits.chatsTotal {
                    messageHits(hits, now: context.date)
                }
                if sections.isEmpty && (hits?.hits.isEmpty ?? true) {
                    if q.isEmpty, let current, current.kind != "all" {
                        EmptyFolder(store: store, folder: current)
                            .listRowBackground(Talk.background)
                            .listRowSeparator(.hidden)
                    } else {
                        emptyList
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .padding(32)
                            .listRowBackground(Talk.background)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(.compact)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .background(Talk.background)
            // The row of folders: fixed below the search field, gone with only one folder.
            // While searching it folds itself away (a text is only typed into an open search).
            .topBar {
                if folders.count > 1 {
                    FolderBar(store: store, folders: folders) { toTop(proxy) }
                }
            }
            .onChange(of: store.folder) { toTop(proxy) }
          }
        }
        .refreshable { await store.refresh() }
        .searchable(text: $query, prompt: "Suchen")
        .onChange(of: query, initial: true) { _, q in search.set(q, session: store.session) }
        // New messages are found with the next look at the list (docs/search.md).
        .onChange(of: store.roomsEvents) { search.refresh(session: store.session) }
        .task(id: hits?.chatsDone ?? 0 < hits?.chatsTotal ?? 0) {
            // While the history loads, the progress line follows it.
            while !Task.isCancelled, let r = search.results, r.chatsDone < r.chatsTotal {
                try? await Task.sleep(for: .seconds(1))
                search.refresh(session: store.session)
            }
        }
        .navigationTitle("Chats")
        .navigationBarTitleDisplayMode(titleMode)
        .toolbar {
            // docs/connection.md: the state beside and under the title. An empty list still
            // loading has its own spinner instead.
            ToolbarItem(placement: .principal) {
                let hidden = store.rooms.isEmpty && query.isEmpty && store.connection == .connecting
                if #available(iOS 26.0, *) {
                    titleWithConnection(hidden: hidden)
                } else {
                    connectionIndicator(hidden: hidden)
                }
            }
            ToolbarItem(placement: .topBarLeading) { ownAvatar }
            ToolbarItem(placement: .topBarTrailing) {
                Button { newMessage = true } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Neue Nachricht")
                    .accessibilityIdentifier("new-message")
            }
        }
        .sheet(isPresented: $newMessage) { NewMessageSheet(store: store) }
        .sheet(isPresented: $accountMenu, onDismiss: {
            switch afterMenu {
            case .add: store.adding = true
            case .settings: store.listPath = [.settings]
            case nil: break
            }
            afterMenu = nil
        }) {
            AccountMenu(store: store) { afterMenu = $0 }
        }
        .alert("Ordner erstellen", isPresented: Binding(
            get: { newFolderFor != nil },
            set: { if !$0 { newFolderFor = nil } }
        )) {
            TextField("Name des Ordners", text: $folderName)
            Button("Abbrechen", role: .cancel) {}
            Button("Erstellen") {
                let name = folderName.trimmingCharacters(in: .whitespaces)
                if let token = newFolderFor, !name.isEmpty {
                    Task { _ = await store.createFolder(name, tokens: [token]) }
                }
            }
            .disabled(folderName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private static let top = "folder-top"

    private func toTop(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(Self.top, anchor: .top)
    }

    /// "Nachrichten" with the hits under the chats; the next 50 once the end shows.
    @ViewBuilder private func messageHits(_ r: SearchResults, now: Date) -> some View {
        Section {
            ForEach(r.hits, id: \.messageId) { hit in
                Button { store.openRoom(hit.token, at: hit.messageId) } label: {
                    MessageHitRow(hit: hit, avatarVersion: store.room(hit.token)?.avatarVersion ?? "", now: now)
                }
                .buttonStyle(RowPressStyle())
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowBackground(Talk.background)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("hit:\(hit.messageId)")
                .onAppear {
                    if hit.messageId == r.hits.last?.messageId { search.more(session: store.session) }
                }
            }
            if r.chatsDone < r.chatsTotal {
                Text("Ältere Nachrichten werden noch geladen (\(r.chatsDone) von \(r.chatsTotal) Chats)")
                    .font(.system(size: 13))
                    .foregroundStyle(Talk.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 16))
                    .listRowBackground(Talk.background)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("search-loading")
            }
        } header: {
            PlainSectionTitle(title: "Nachrichten")
        }
    }

    /// docs/connection.md "Leere Chatliste": loading (spinner after 500 ms), empty, or nothing
    /// while offline (the header says why).
    @ViewBuilder private var emptyList: some View {
        if !query.isEmpty {
            Text("Keine Treffer").foregroundStyle(Talk.muted)
        } else if store.connection == .online {
            Text("Noch keine Chats").foregroundStyle(Talk.muted)
        } else if store.connection == .connecting && store.connectionShown == .connecting {
            ProgressView()
                .tint(Talk.muted)
                .accessibilityLabel("Verbinde …")
        }
    }

    /// A small title from iOS 26 on, as the row of folders belongs to the top edge of the
    /// list and its soft edge would pale a large one.
    private var titleMode: NavigationBarItem.TitleDisplayMode {
        if #available(iOS 26.0, *) { return .inline }
        return .automatic
    }

    /// The small title (iOS 26): the spinner beside it while connecting, without moving it;
    /// once offline the spinner and "Keine Verbindung" as a line under it.
    private func titleWithConnection(hidden: Bool) -> some View {
        let shown = hidden ? .online : store.connectionShown
        return VStack(spacing: 0) {
            Text("Chats")
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .overlay(alignment: .trailing) {
                    ConnectingSpinner()
                        .offset(x: 22)
                        .opacity(shown == .connecting ? 1 : 0)
                        .accessibilityHidden(shown != .connecting)
                }
                .accessibilityAddTraits(.isHeader)
            if shown == .offline {
                HStack(spacing: 6) {
                    ConnectingSpinner()
                    Text("Keine Verbindung")
                        .font(.system(size: 13))
                        .foregroundStyle(Talk.muted)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("connection-state")
            }
        }
    }

    /// Spinner while connecting, with "Keine Verbindung" once offline.
    private func connectionIndicator(hidden: Bool) -> some View {
        HStack(spacing: 6) {
            if store.connectionShown != .online && !hidden {
                ConnectingSpinner()
                if store.connectionShown == .offline {
                    Text("Keine Verbindung")
                        .font(.system(size: 13))
                        .foregroundStyle(Talk.muted)
                }
            }
        }
        .frame(minHeight: 16)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(store.connectionShown == .online || hidden)
        .accessibilityIdentifier("connection-state")
    }

    /// Own avatar (docs/settings.md, docs/accounts.md): one account opens the settings; from
    /// two on the account menu, with the other accounts' chats with something new. A moon
    /// while "Nicht stören" is on (docs/do-not-disturb.md).
    private var ownAvatar: some View {
        let many = store.accounts.count > 1
        let others = many ? store.otherNewChats : 0
        return Button {
            if many { accountMenu = true } else { store.listPath = [.settings] }
        } label: {
            PersonAvatar(name: store.user, userId: store.userId, size: 32)
                .overlay(alignment: .bottomTrailing) {
                    // Not below the avatar: the toolbar cuts off what leaves its button.
                    if store.dnd.on { DndMark().offset(x: 6) }
                }
                .padding(.top, 4)
                .padding(.trailing, 8)
                .overlay(alignment: .topTrailing) {
                    if others > 0 { CountBadge(count: others, small: true) }
                }
        }
        .accessibilityLabel((many ? (others > 0 ? "Konten, Neues in \(others) \(others == 1 ? "Chat" : "Chats")" : "Konten") : "Einstellungen")
            + (store.dnd.on ? ", Nicht stören ist an" : ""))
        .accessibilityIdentifier("settings")
    }

    /// Row ids carry the part of the list (`teilId:token`).
    private func rows(_ section: SectionView, now: Date) -> some View {
        ForEach(section.rooms.map { (key: "\(section.id):\($0.token)", room: $0) }, id: \.key) { row($0.room, now: now) }
    }

    private func row(_ room: RoomView, now: Date) -> some View {
        // A button instead of a NavigationLink: no disclosure chevron (Signal shows none);
        // the store's active token drives the navigation stack.
        Button { store.openRoom(room.token) } label: {
            RoomRow(room: room, now: now)
        }
        .buttonStyle(RowPressStyle())
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(Talk.background)
        .listRowSeparator(.hidden)
        // Like Signal; a full swipe takes the first one.
        .swipeActions(edge: .leading) {
            Button { ReadChange.run(store, room) } label: {
                Label(room.unreadMessages > 0 ? "Gelesen" : "Ungelesen", systemImage: ReadChange.icon(room))
            }
            .tint(Talk.accent)
            .accessibilityLabel(ReadChange.title(room))
            .accessibilityIdentifier("swipe-read")
            Button { FavoriteChange.run(store, room) } label: {
                Label("Favorit", systemImage: FavoriteChange.icon(room))
            }
            .tint(.orange)
            .accessibilityLabel(FavoriteChange.title(room))
            .accessibilityIdentifier("swipe-favorite")
        }
        // Chat menu (docs/settings.md); VoiceOver offers it as an action of the row.
        .contextMenu {
            ChatMenu(store: store, room: room) { token in
                folderName = ""
                newFolderFor = token
            }
        }
        .accessibilityIdentifier("room:\(room.name)")
    }
}

private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Talk.chip : Color.clear)
    }
}

/// A title in the list ("Favoriten", "Chats", "Archiviert", "Nachrichten"): plain text,
/// a heading for VoiceOver.
private struct PlainSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Talk.onSurface)
            .lineLimit(1)
            .padding(.leading, 8)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("section:\(title)")
    }
}

/// One conversation with Signal's metrics (48 pt avatar, two-line summary, 84 pt row).
private struct RoomRow: View {
    let room: RoomView
    let now: Date

    var body: some View {
        let unread = room.unreadMessages > 0
        HStack(spacing: 16) {
            Avatar(name: room.name, size: 48, token: room.token, version: room.avatarVersion, status: room.status)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(room.name)
                            .font(.system(size: 16))
                            .foregroundStyle(Talk.onSurface)
                            .lineLimit(1)
                        if muted {
                            Image(systemName: "bell.slash.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Talk.muted)
                                .accessibilityLabel("stummgeschaltet")
                        }
                    }
                    Spacer(minLength: 0)
                    Text(Format.listTime(room.lastActivity, now: now))
                        .font(.system(size: 14, weight: unread ? .bold : .regular))
                        .foregroundStyle(unread ? Talk.onSurface : Talk.muted)
                        .lineLimit(1)
                }
                HStack(alignment: .top, spacing: 6) {
                    (recording + preview)
                        .font(.system(size: 14))
                        .foregroundStyle(Talk.muted)
                        .lineLimit(2, reservesSpace: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if room.hasCall {
                        Circle().fill(Talk.callDot).frame(width: 8, height: 8).padding(.top, 6)
                    }
                    if room.unreadMention { Badge(text: "@") }
                    if room.markedUnread {
                        // "Als ungelesen markieren": no number.
                        Badge(text: "", quiet: quiet)
                            .accessibilityElement()
                            .accessibilityLabel("Als ungelesen markiert")
                    } else if unread { Badge(text: room.unreadMessages > 99 ? "99+" : "\(room.unreadMessages)", quiet: quiet) }
                }
            }
        }
        .frame(minHeight: 84)
        .contentShape(Rectangle())
    }

    /// Notifications "Aus": crossed-out bell after the name.
    private var muted: Bool { room.notificationLevel == 3 }

    /// The count is grey at "Aus", and at "Nur Erwähnungen" unless we were mentioned.
    private var quiet: Bool { muted || (room.notificationLevel == 2 && !room.unreadMention) }

    /// The user's own recording waits in the chat (docs/calls.md "Nach dem Anruf").
    private var recording: Text {
        guard let n = SessionStore.shared.recordingNotices(for: room.token).first else { return Text("") }
        return Text("\(RecordingText.title(n)) · ").fontWeight(.medium).foregroundColor(Talk.accent)
    }

    private var preview: Text {
        guard let last = room.lastMessage else { return Text("") }
        let text = Format.withAttachment(last.text, last.attachment, last.location)
        if text.isEmpty { return Text("Nachricht gelöscht") }
        if last.isSystem { return Text(text).italic() }
        if !room.isGroup { return Text(text) }
        let who = last.isOwn ? "Du" : String(last.author.split(separator: " ").first ?? "")
        return Text("\(who): ").fontWeight(.medium).foregroundColor(Talk.onSurface) + Text(text)
    }
}

private struct Badge: View {
    let text: String
    /// Grey instead of the accent (muted chats).
    var quiet = false
    /// A chat row aligns at the top and moves the badge down a little.
    var top: CGFloat = 2

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(quiet ? Talk.muted : Talk.accent, in: Capsule())
            .padding(.top, top)
    }
}

private extension View {
    /// A bar at the top of a list. From iOS 26 it belongs to the list's top edge, so the
    /// soft edge of the head reaches under it (docs/folders.md); before, a plain inset.
    @ViewBuilder func topBar<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top, spacing: 0, content: content)
        } else {
            safeAreaInset(edge: .top, spacing: 0, content: content)
        }
    }
}
