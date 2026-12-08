import SwiftUI

/// "Als gelesen markieren", without anything unread "Als ungelesen markieren" (docs/status.md):
/// in the chat menu and when swiping a row to the right.
@MainActor
enum ReadChange {
    static func title(_ r: RoomView) -> String { r.unreadMessages > 0 ? "Als gelesen markieren" : "Als ungelesen markieren" }
    static func icon(_ r: RoomView) -> String { r.unreadMessages > 0 ? "checkmark.message" : "message.badge" }

    static func run(_ store: SessionStore, _ r: RoomView) {
        let read = r.unreadMessages > 0
        store.menuChange { read ? await $0.markRoomRead(token: r.token) : await $0.markRoomUnread(token: r.token) }
    }
}

/// The favourite, in the same two places.
@MainActor
enum FavoriteChange {
    static func title(_ r: RoomView) -> String { r.isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen" }
    static func icon(_ r: RoomView) -> String { r.isFavorite ? "star.slash" : "star" }

    static func run(_ store: SessionStore, _ r: RoomView) {
        store.menuChange { await $0.setFavorite(token: r.token, on: !r.isFavorite) }
    }
}

/// Chat menu on a row of the conversation list (docs/settings.md "Chat-Menü"), opened by a
/// long press as a context menu. Changes go to the core; errors come back as toasts.
/// Favorite and "Als gelesen" show at once (the core sends `RoomsChanged` first).
struct ChatMenu: View {
    let store: SessionStore
    let room: RoomView
    /// "Ordner erstellen …": the list asks for the name in an alert.
    let onNewFolder: (String) -> Void

    private var token: String { room.token }

    var body: some View {
        // The order of Signal: read, pinned (here favourite), notifications, folders.
        Button(ReadChange.title(room), systemImage: ReadChange.icon(room)) { ReadChange.run(store, room) }
        Button(FavoriteChange.title(room), systemImage: FavoriteChange.icon(room)) { FavoriteChange.run(store, room) }
        notifications
        if store.foldersSupported {
            folders
            removeFromFolder
        }
        Button(GroupInfoView.title(room), systemImage: GroupInfoView.applies(room) ? "gearshape" : "info.circle") {
            store.openGroupSettings(token)
        }
    }

    /// "Zu Ordner hinzufügen" (docs/folders.md "Chat-Menü"): own folders with a tick each,
    /// then "Ordner erstellen …". A tick closes the menu: iOS does not redraw an open menu,
    /// so the tick would only show on the next opening.
    private var folders: some View {
        Menu {
            let custom = store.customFolders()
            ForEach(custom, id: \.id) { c in
                Toggle(c.name, isOn: Binding(
                    get: { (store.room(token) ?? room).tagIds.contains(c.id) },
                    set: { on in toggle(c.id, on: on, custom: custom.map(\.id)) }
                ))
            }
            if !custom.isEmpty { Divider() }
            Button("Ordner erstellen …", systemImage: "plus") { onNewFolder(token) }
        } label: {
            Label("Zu Ordner hinzufügen", systemImage: "folder.badge.plus")
        }
    }

    /// "Aus Ordner entfernen": only while an own folder is chosen and the chat is in it.
    @ViewBuilder private var removeFromFolder: some View {
        let id = store.folder
        let current = (store.room(token) ?? room).tagIds
        if current.contains(id), store.customFolders().contains(where: { $0.id == id }) {
            Button("Aus Ordner entfernen", systemImage: "folder.badge.minus") {
                let ids = current.filter { $0 != id }
                store.menuChange { await $0.setRoomFolders(token: token, ids: ids) }
            }
        }
    }

    private func toggle(_ id: String, on: Bool, custom: [String]) {
        // From the current list, not the one captured when the menu opened.
        var ids = (store.room(token) ?? room).tagIds.filter { custom.contains($0) && $0 != id }
        if on { ids.append(id) }
        store.menuChange { await $0.setRoomFolders(token: token, ids: ids) }
    }

    /// 1 "Alle Nachrichten", 2 "Nur Erwähnungen" (not in one-to-one chats), 3 "Aus"; below
    /// them the exception from "Nicht stören" (docs/do-not-disturb.md "Ausnahmen").
    private var notifications: some View {
        let direct = [1, 5, 6].contains(room.roomType)
        let levels: [(UInt8, String)] = direct
            ? [(1, "Alle Nachrichten"), (3, "Aus")]
            : [(1, "Alle Nachrichten"), (2, "Nur Erwähnungen"), (3, "Aus")]
        return Menu {
            Picker(selection: Binding(
                get: { room.notificationLevel },
                set: { level in store.menuChange { await $0.setNotificationLevel(token: token, level: level) } }
            )) {
                ForEach(levels, id: \.0) { Text($0.1).tag($0.0) }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
            if store.dnd.importantSupported {
                Divider()
                Toggle("Auch bei „Nicht stören“", isOn: Binding(
                    get: { (store.room(token) ?? room).isImportant },
                    set: { on in store.menuChange { await $0.setImportant(token: token, on: on) } }
                ))
            }
        } label: {
            Label("Benachrichtigungen", systemImage: "bell")
        }
    }
}
