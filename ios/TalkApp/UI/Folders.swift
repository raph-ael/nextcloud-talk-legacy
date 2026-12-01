import SwiftUI

/// Chat folders (docs/folders.md): the row above the chat list, the menu of a folder, the
/// empty folder, the page "Chat-Ordner" and editing an own folder. The core keeps the
/// folders; the chosen one lives in `SessionStore.folder`, in memory only.

/// The row of folders between the search field and the list. It stays put while the list
/// scrolls and runs sideways without a scroll bar; the chosen folder is brought into view.
struct FolderBar: View {
    let store: SessionStore
    let folders: [FolderView]
    /// A tap: the list jumps to the top (also on the chosen folder).
    let onTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The search is open, even before anything is typed: no row (docs/folders.md).
    @Environment(\.isSearching) private var isSearching
    /// Width of the chips with their padding, for the capsule (iOS 26).
    @State private var chipsWidth: CGFloat = 0

    /// Folded away, not removed, and without animation: a row put back while the search
    /// closes stayed invisible on the iPhone (iOS 26), though it still took taps.
    /// Cut off only while folded: else the shadow of the glass would end in an edge.
    var body: some View {
        row
            .frame(height: isSearching ? 0 : nil, alignment: .top)
            .clipShape(Rectangle().inset(by: isSearching ? 0 : -40))
            .opacity(isSearching ? 0 : 1)
            .allowsHitTesting(!isSearching)
            .accessibilityHidden(isSearching)
            .animation(nil, value: isSearching)
    }

    @ViewBuilder private var row: some View {
        if #available(iOS 26, *) {
            // docs/folders.md: no background across the width; the folders lie in a glass
            // capsule as wide as they are, at most as wide as the room, and run inside it.
            chips(spacing: 0, padding: 4)
                .frame(maxWidth: chipsWidth > 0 ? chipsWidth : nil)
                .clipShape(.capsule)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("folder-bar")
        } else {
            chips(spacing: 8, padding: nil)
                // Only behind the row: a plain background would reach up under the navigation
                // bar and cover the large title.
                .background(Talk.background, ignoresSafeAreaEdges: [])
                .accessibilityIdentifier("folder-bar")
        }
    }

    /// The chips in a row that runs sideways; the chosen one is brought into the middle.
    /// `padding` nil: the free chips from iOS 17 and 18.
    private func chips(spacing: CGFloat, padding: CGFloat?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) {
                    ForEach(folders, id: \.id) { f in
                        FolderChip(store: store, folder: f, selected: f.id == store.folder) {
                            if store.folder != f.id { store.folder = f.id }
                            onTap()
                        }
                        .id(f.id)
                    }
                }
                .padding(.horizontal, padding ?? 16)
                .padding(.vertical, padding ?? 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chipsWidth = $0 }
            }
            .scrollBounceBehavior(padding == nil ? .automatic : .basedOnSize, axes: .horizontal)
            .onChange(of: store.folder, initial: true) { _, id in
                if reduceMotion {
                    proxy.scrollTo(id, anchor: .center)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }
}

/// One folder: the name, then the call dot, "@" and the count, the parts of a chat row.
/// The chosen one has a filled background and a stronger font.
private struct FolderChip: View {
    let store: SessionStore
    let folder: FolderView
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(folder.name)
                    .font(.system(size: 15, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Talk.onSurface : Talk.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 190)
                    .fixedSize(horizontal: true, vertical: false)
                if folder.hasCall {
                    Circle().fill(Talk.callDot).frame(width: 8, height: 8).padding(.leading, 2)
                }
                if folder.unreadMention { FolderBadge.mention }
                if folder.unread > 0 {
                    FolderBadge.count(folder.unread, quiet: folder.unreadQuiet)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(selected ? Self.fill : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .contextMenu { FolderMenu(store: store, folder: folder, selected: selected) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(folder))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("folder:\(folder.name)")
    }

    /// The chosen chip: see-through on the glass capsule (iOS 26), else the chip colour.
    private static var fill: Color {
        if #available(iOS 26, *) { return Color(.secondarySystemFill) }
        return Talk.chip
    }

    /// "Arbeit, Ordner, 7 ungelesene Nachrichten, Erwähnung, laufender Anruf".
    static func label(_ f: FolderView) -> String {
        var l = "\(f.name), Ordner"
        if f.unread > 0 { l += f.unread == 1 ? ", 1 ungelesene Nachricht" : ", \(f.unread) ungelesene Nachrichten" }
        if f.unreadMention { l += ", Erwähnung" }
        if f.hasCall { l += ", laufender Anruf" }
        return l
    }
}

/// The count and "@" of a folder, with the metrics of the chat row's badge.
@MainActor
private enum FolderBadge {
    static var mention: some View { pill("@", quiet: false) }

    static func count(_ n: UInt32, quiet: Bool) -> some View {
        pill(n > 99 ? "99+" : "\(n)", quiet: quiet)
    }

    private static func pill(_ text: String, quiet: Bool) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(quiet ? Talk.muted : Talk.accent, in: Capsule())
    }
}

/// Menu of a folder (long press; VoiceOver offers it as an action of the folder).
struct FolderMenu: View {
    let store: SessionStore
    let folder: FolderView
    let selected: Bool

    var body: some View {
        if hasUnread {
            Button("Alle als gelesen markieren", systemImage: "checkmark.message") {
                let id = folder.id
                Task { await store.folderChange { await $0.markFolderRead(id: id) } }
            }
        }
        if folder.kind == "custom" {
            Button("Ordner bearbeiten", systemImage: "pencil") { store.openFolderSettings(edit: folder.id) }
        } else {
            Button("Ordner-Einstellungen", systemImage: "gearshape") { store.openFolderSettings() }
        }
    }

    /// The chosen folder knows its rows, chats on "Aus" included; for the others the count
    /// says it.
    private var hasUnread: Bool {
        if folder.unread > 0 { return true }
        guard selected else { return false }
        return store.folderRooms(of: folder.id).contains { $0.rooms.contains { $0.unreadMessages > 0 } }
    }
}

/// An empty folder: a line in the middle and a way to fill it.
struct EmptyFolder: View {
    let store: SessionStore
    let folder: FolderView

    var body: some View {
        VStack(spacing: 14) {
            Text(folder.kind == "unread" ? "Keine ungelesenen Chats" : "Keine Chats in diesem Ordner")
                .foregroundStyle(Talk.muted)
                .multilineTextAlignment(.center)
            if folder.kind == "custom" {
                Button("Ordner bearbeiten") { store.openFolderSettings(edit: folder.id) }
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityIdentifier("empty-folder-edit")
            } else {
                Button("Ordner-Einstellungen") { store.openFolderSettings() }
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityIdentifier("empty-folder-settings")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("empty-folder")
    }
}

// MARK: - Page "Chat-Ordner"

/// Settings › Darstellung › Chat-Ordner: the folders of the row with their actions, own
/// folders to open and to move, the suggestions to add.
struct FolderSettingsView: View {
    @Bindable var store: SessionStore
    @State private var creating = false
    @State private var editMode = EditMode.inactive
    /// While moves are on their way: the order shown, ahead of the server.
    @State private var order: [String]?

    var body: some View {
        let all = store.folderSettings()
        let custom = arrange(all.filter { $0.kind == "custom" })
        let builtin = all.filter { $0.kind != "custom" && $0.kind != "all" }
        let suggestions = builtin.filter { !$0.enabled }
        List {
            Section {
                Text("Ordne deine Chats in Ordner und wechsle über der Chatliste zwischen ihnen.")
                    .font(.system(size: 15))
                    .foregroundStyle(Talk.muted)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 0, trailing: 20))
            }

            Section {
                if store.foldersSupported {
                    Button { creating = true } label: {
                        SettingsLabel(icon: "plus", text: "Ordner erstellen")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ordner erstellen")
                    .accessibilityIdentifier("folder-create")
                    .listRowBackground(Talk.groupedRow)
                    .moveDisabled(true)
                }
                if let a = all.first(where: { $0.kind == "all" }) {
                    FolderLine(name: a.name)
                        .accessibilityIdentifier("folder-row:\(a.name)")
                        .listRowBackground(Talk.groupedRow)
                        .moveDisabled(true)
                }
                ForEach(builtin.filter(\.enabled), id: \.id) { f in
                    FolderLine(name: f.name, sub: f.hint) {
                        Button("Entfernen") { setEnabled(f.id, false) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Talk.accent)
                            .accessibilityIdentifier("folder-remove:\(f.name)")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("folder-row:\(f.name)")
                    .listRowBackground(Talk.groupedRow)
                    .moveDisabled(true)
                }
                ForEach(custom, id: \.id) { f in
                    NavigationLink(value: Route.settingsPage(.folder(f.id))) {
                        FolderLine(name: f.name, sub: f.chats == 1 ? "1 Chat" : "\(f.chats) Chats")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("folder-row:\(f.name)")
                    .accessibilityAction(named: "Nach oben") { move(f.id, by: -1, in: custom) }
                    .accessibilityAction(named: "Nach unten") { move(f.id, by: 1, in: custom) }
                    .listRowBackground(Talk.groupedRow)
                }
                .onMove { from, to in
                    guard let i = from.first else { return }
                    let target = to > i ? to - 1 : to
                    move(custom[i].id, by: target - i, in: custom)
                }
            } header: {
                SettingsHeader("Ordner")
            } footer: {
                if !store.foldersSupported {
                    Text("Eigene Ordner gibt es ab Nextcloud Talk 24.")
                        .font(.system(size: 13))
                        .foregroundStyle(Talk.muted)
                }
            }

            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions, id: \.id) { f in
                        FolderLine(name: f.name, sub: f.hint) {
                            Button("Hinzufügen") { setEnabled(f.id, true) }
                                .buttonStyle(.borderless)
                                .foregroundStyle(Talk.accent)
                                .accessibilityIdentifier("folder-add:\(f.name)")
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("folder-suggestion:\(f.name)")
                        .listRowBackground(Talk.groupedRow)
                    }
                } header: {
                    SettingsHeader("Vorgeschlagene Ordner")
                }
            }
        }
        .settingsList("Chat-Ordner")
        .environment(\.editMode, $editMode)
        .toolbar {
            if custom.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editMode.isEditing ? "Fertig" : "Bearbeiten") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .accessibilityIdentifier("folders-sort")
                }
            }
        }
        .sheet(isPresented: $creating) { NewFolderSheet(store: store) }
    }

    /// The server's order, or the one of moves still on their way.
    private func arrange(_ custom: [FolderView]) -> [FolderView] {
        guard let order else { return custom }
        return custom.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
    }

    private func setEnabled(_ id: String, _ on: Bool) {
        Task { await store.folderChange { $0.setFolderEnabled(id: id, on: on) } }
    }

    /// The core moves one place at a time: as many steps as places, one after the other.
    private func move(_ id: String, by places: Int, in custom: [FolderView]) {
        guard places != 0, let i = custom.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(i + places, 0), custom.count - 1)
        guard target != i else { return }
        var ids = custom.map(\.id)
        ids.insert(ids.remove(at: i), at: target)
        order = ids
        let step: Int32 = target > i ? 1 : -1
        let count = abs(target - i)
        Task {
            for _ in 0..<count {
                if !(await store.folderChange { await $0.moveFolder(id: id, offset: step) }) { break }
            }
            order = nil
        }
    }
}

/// A line of the folder page: name, the muted line below, an action at the right.
private struct FolderLine<Trailing: View>: View {
    let name: String
    var sub = ""
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 17))
                    .foregroundStyle(Talk.onSurface)
                    .lineLimit(1)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 14))
                        .foregroundStyle(Talk.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: 48)
    }
}

private extension FolderLine where Trailing == EmptyView {
    init(name: String, sub: String = "") {
        self.init(name: name, sub: sub) { EmptyView() }
    }
}

/// An own folder opened for editing: its name, "Chats auswählen", "Ordner löschen".
struct FolderEditView: View {
    @Bindable var store: SessionStore
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saved = ""
    @State private var picking = false
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        let folder = store.customFolders().first { $0.id == id }
        List {
            Section {
                TextField("Name des Ordners", text: $name)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit(rename)
                    .accessibilityLabel("Name des Ordners")
                    .accessibilityIdentifier("folder-name")
                    .listRowBackground(Talk.groupedRow)
            } header: {
                SettingsHeader("Name des Ordners")
            }

            Section {
                Button { picking = true } label: {
                    HStack {
                        SettingsLabel(icon: "person.2", text: "Chats auswählen")
                        if let folder {
                            Text(folder.chats == 1 ? "1 Chat" : "\(folder.chats) Chats")
                                .font(.system(size: 17))
                                .foregroundStyle(Talk.muted)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("folder-pick")
                .listRowBackground(Talk.groupedRow)
            }

            Section {
                Button(role: .destructive) { confirmDelete = true } label: {
                    SettingsLabel(icon: "trash", text: "Ordner löschen", danger: true)
                }
                .accessibilityLabel("Ordner löschen")
                .accessibilityIdentifier("folder-delete")
                .listRowBackground(Talk.groupedRow)
            }
        }
        .settingsList(folder?.name ?? "Ordner")
        .onAppear {
            if let folder, saved.isEmpty {
                name = folder.name
                saved = folder.name
            }
        }
        .onChange(of: nameFocused) { _, on in if !on { rename() } }
        .onDisappear(perform: rename)
        // Deleted here or on another device: back to the page.
        .onChange(of: folder == nil) { _, gone in if gone { dismiss() } }
        .alert("Diesen Chat-Ordner löschen? Die Chats bleiben erhalten.", isPresented: $confirmDelete) {
            Button("Löschen", role: .destructive) {
                Task {
                    if await store.folderChange({ await $0.deleteFolder(id: id) }) { dismiss() }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                ChatPicker(store: store, title: "Chats auswählen", confirm: "Fertig", initial: members()) { tokens in
                    let keep = archivedMembers()
                    let ok = await store.folderChange { await $0.setFolderRooms(id: id, tokens: tokens + keep) }
                    if ok { picking = false }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { picking = false }
                    }
                }
            }
            .tint(Talk.accent)
        }
    }

    private func rename() {
        let new = name.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, new != saved, store.customFolders().contains(where: { $0.id == id }) else { return }
        saved = new
        Task {
            if !(await store.folderChange { await $0.renameFolder(id: id, name: new) }) {
                // Taken back: the field shows the name the folder kept.
                if let f = store.customFolders().first(where: { $0.id == id }) {
                    saved = f.name
                    name = f.name
                }
            }
        }
    }

    private func members() -> Set<String> {
        Set(store.rooms.filter { !$0.isArchived && $0.tagIds.contains(id) }.map(\.token))
    }

    /// Archived chats are not offered, but stay in the folder.
    private func archivedMembers() -> [String] {
        store.rooms.filter { $0.isArchived && $0.tagIds.contains(id) }.map(\.token)
    }
}

/// "Ordner erstellen": first the name, then "Chats auswählen", then the folder.
private struct NewFolderSheet: View {
    @Bindable var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var next = false
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Name des Ordners", text: $name)
                        .focused($focused)
                        .submitLabel(.next)
                        .onSubmit { if !trimmed.isEmpty { next = true } }
                        .accessibilityLabel("Name des Ordners")
                        .accessibilityIdentifier("folder-name")
                        .listRowBackground(Talk.groupedRow)
                } header: {
                    SettingsHeader("Name des Ordners")
                }
            }
            .settingsList("Ordner erstellen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Weiter") { next = true }
                        .fontWeight(.semibold)
                        .disabled(trimmed.isEmpty)
                        .accessibilityIdentifier("folder-next")
                }
            }
            .navigationDestination(isPresented: $next) {
                ChatPicker(store: store, title: "Chats auswählen", confirm: "Erstellen", initial: []) { tokens in
                    if await store.createFolder(trimmed, tokens: tokens) != nil { dismiss() }
                }
            }
            .onAppear { focused = true }
        }
        .tint(Talk.accent)
    }
}

/// "Chats auswählen": a search, then every chat that is not archived with avatar, name and
/// a round check, like "Mitglieder hinzufügen".
struct ChatPicker: View {
    let store: SessionStore
    let title: String
    let confirm: String
    let initial: Set<String>
    let onConfirm: @MainActor ([String]) async -> Void
    @State private var picked: Set<String>?
    @State private var query = ""
    @State private var busy = false

    var body: some View {
        let chosen = picked ?? initial
        // The order of the list; a search looks in all chats, archived ones left out.
        let rooms = store.folderRooms(of: "all", query: query.trimmingCharacters(in: .whitespaces))
            .filter { $0.id != "archived" }
            .flatMap(\.rooms)
        List {
            if rooms.isEmpty {
                Text(query.isEmpty ? "Noch keine Chats" : "Keine Treffer")
                    .foregroundStyle(Talk.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .pickRow()
            }
            ForEach(rooms, id: \.token) { r in
                let on = chosen.contains(r.token)
                Button { toggle(r.token, in: chosen) } label: {
                    HStack(spacing: 14) {
                        Avatar(name: r.name, size: 40, token: r.token, version: r.avatarVersion)
                        Text(r.name)
                            .font(.system(size: 16))
                            .foregroundStyle(Talk.onSurface)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        RoundCheck(selected: on)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(r.name), \(on ? "ausgewählt" : "nicht ausgewählt")")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("pick:\(r.name)")
                .pickRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Talk.background)
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Suchen")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if busy {
                    ProgressView()
                } else {
                    Button(confirm) {
                        busy = true
                        // In the list's order, not the order of the taps.
                        let all = store.folderRooms(of: "all").filter { $0.id != "archived" }.flatMap(\.rooms)
                        let tokens = all.map(\.token).filter { chosen.contains($0) }
                        Task {
                            await onConfirm(tokens)
                            busy = false
                        }
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("pick-done")
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func toggle(_ token: String, in chosen: Set<String>) {
        Haptics.light()
        var s = chosen
        if s.contains(token) { s.remove(token) } else { s.insert(token) }
        picked = s
    }
}

private extension View {
    func pickRow() -> some View {
        listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
