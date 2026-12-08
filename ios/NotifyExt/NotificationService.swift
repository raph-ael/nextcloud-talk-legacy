import UserNotifications

/// Chat pushes arrive encrypted with an account's device key ("Neue Nachricht" as
/// placeholder); this extension decrypts them with the core (docs/notifications.md). The key
/// that decrypts names the account (docs/accounts.md "Push"). Sender and text come from
/// `pushChatParts`; the extension does not know the conversation list, so the title stays
/// the push's first line ("Bob", in groups "Bob in Projekt"). A reaction looks the same: the
/// core names the reacting person as sender ("Bob", "Bob in Projekt") and gives the text
/// "Hat mit 👍 reagiert auf: „…“", so nothing here tells them apart. From two accounts on the
/// subtitle names the account. Every message adds one to the shared icon number, plays the
/// standard sound and carries the actions "Antworten" and "Als gelesen markieren". Taps open
/// the conversation (`account` and `token` in userInfo, like the app's own notifications).
/// Unreadable pushes keep the placeholder.
final class NotificationService: UNNotificationServiceExtension {
    /// Must match `Notifications.chatCategory` in the app, which registers the actions.
    static let chatCategory = "chat"

    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler handler: @escaping (UNNotificationContent) -> Void) {
        self.handler = handler
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        self.content = content
        content.sound = .default
        if let subject = request.content.userInfo["subject"] as? String,
           let found = decryptPushFor(keys: DeviceKeys.decryptKeys(), subject: subject) {
            let accounts = DeviceKeys.all()
            let line = accounts.count > 1 ? accounts.first { $0.accountId == found.accountId }?.line : nil
            switch found.message {
            case .chat(let token, let nid, let text), .call(let token, let nid, let text):
                let parts = pushChatParts(subject: text, roomName: "")
                content.title = parts.sender
                content.body = parts.text.isEmpty ? "Neue Nachricht" : parts.text
                content.subtitle = line ?? ""
                content.threadIdentifier = "\(found.accountId).\(token)"
                content.userInfo["account"] = found.accountId
                content.userInfo["token"] = token
                content.userInfo["nid"] = nid
                if case .chat = found.message {
                    content.categoryIdentifier = Self.chatCategory
                    content.badge = NSNumber(value: SharedBadge.increment())
                }
            case .recording(let token, let nid, _):
                // Recording, transcript and summary each push: one quiet entry per chat, the
                // next takes its place (docs/notifications.md "Nach einer Aufnahme").
                content.title = "Aufnahme bereit"
                content.body = SharedRooms.names(account: found.accountId)[token] ?? ""
                content.subtitle = line ?? ""
                content.sound = nil
                content.interruptionLevel = .passive
                content.threadIdentifier = "\(found.accountId).recording.\(token)"
                content.userInfo["account"] = found.accountId
                content.userInfo["token"] = token
                content.userInfo["nid"] = nid
                content.userInfo["recording"] = true
                replaceRecording(account: found.accountId, token: token)
                return
            case .other(_, let text) where !text.isEmpty:
                // Not Talk (also "Push testen"): a plain notification, a tap opens the app.
                content.title = "Wolkenfunk"
                content.body = text
                content.subtitle = line ?? ""
                content.userInfo["account"] = found.accountId
            default:
                break
            }
        }
        handler(content)
        self.handler = nil
    }

    private func replaceRecording(account: String, token: String) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { list in
            let old = list.filter {
                let info = $0.request.content.userInfo
                return info["recording"] != nil && info["token"] as? String == token && info["account"] as? String == account
            }
            center.removeDeliveredNotifications(withIdentifiers: old.map(\.request.identifier))
            DispatchQueue.main.async { self.serviceExtensionTimeWillExpire() }
        }
    }

    /// Also hands over what is ready (`replaceRecording`).
    override func serviceExtensionTimeWillExpire() {
        if let handler, let content { handler(content) }
        handler = nil
    }
}
