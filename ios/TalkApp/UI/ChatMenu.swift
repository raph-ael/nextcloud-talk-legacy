import SwiftUI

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
        if room.unreadMessages > 0 {
            Button("Als gelesen markieren", systemImage: "checkmark.message") {
                store.menuChange { await $0.markRoomRead(token: token) }
            }
        }
        Button(room.isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen",
               systemImage: room.isFavorite ? "star.slash" : "star") {
            let on = !room.isFavorite
            store.menuChange { await $0.setFavorite(token: token, on: on) }
        }
        if store.foldersSupported {
            folders
            removeFromFolder
        }
        notifications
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
