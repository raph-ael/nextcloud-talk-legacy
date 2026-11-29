import Intents
import SwiftUI
import UIKit

/// Chats in the system's share sheet (docs/sharing.md "Chats im Teilen-Menü"): every own
/// send donates an `INSendMessageIntent` for the chat; iOS decides which it shows. The
/// conversation and group identifier is `<account>|<token>`, like the notifications. Names
/// and pictures go to the device's system, not to a server. Used by the app and the share
/// extension.
enum ShareSuggestions {
    nonisolated static func identifier(account: String, token: String) -> String { "\(account)|\(token)" }

    nonisolated static func parse(_ identifier: String) -> (account: String, token: String)? {
        let parts = identifier.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    /// After an own send. Not for chats one may not write into. `picture`: the chat's avatar
    /// when it is at hand; otherwise the initials on the chat's colour, for "Notizen an mich"
    /// its glyph on the accent.
    nonisolated static func donate(account: String, room: ShareDirectory.Room, picture: UIImage?, accent: UInt32,
                                   done: (@Sendable (Error?) -> Void)? = nil) {
        guard room.canWrite else { return }
        let id = identifier(account: account, token: room.token)
        let intent = INSendMessageIntent(
            recipients: nil, outgoingMessageType: .outgoingMessageText, content: nil,
            speakableGroupName: INSpeakableString(spokenPhrase: room.name), conversationIdentifier: id,
            serviceName: nil, sender: nil, attachments: nil
        )
        if let png = image(room: room, picture: picture, accent: accent) {
            intent.setImage(INImage(imageData: png), forParameterNamed: \.speakableGroupName)
        }
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .outgoing
        interaction.groupIdentifier = id
        interaction.donate(completion: done)
    }

    /// Leaving a chat, signing out: its suggestions go.
    nonisolated static func remove(account: String, tokens: [String]) {
        for t in tokens {
            INInteraction.delete(with: identifier(account: account, token: t), completion: nil)
        }
    }

    // MARK: Picture

    nonisolated static func image(room: ShareDirectory.Room, picture: UIImage?, accent: UInt32) -> Data? {
        let side: CGFloat = 120
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        return renderer.pngData { ctx in
            UIBezierPath(ovalIn: rect).addClip()
            if room.type == 6 {
                UIColor(hex: accent).setFill()
                ctx.fill(rect)
                let g = side / 2
                let path = NoteGlyph().path(in: CGRect(x: (side - g) / 2, y: (side - g) / 2, width: g, height: g))
                let ui = UIBezierPath(cgPath: path.cgPath)
                ui.lineWidth = 1.8 * side / 48
                ui.lineCapStyle = .round
                ui.lineJoinStyle = .round
                UIColor.white.setStroke()
                ui.stroke()
            } else if let picture {
                picture.draw(in: rect)
            } else {
                UIColor(hex: NameMark.color(for: room.name)).setFill()
                ctx.fill(rect)
                let text = NameMark.initials(room.name) as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: side * 0.4, weight: .semibold),
                    .foregroundColor: UIColor.white,
                ]
                let size = text.size(withAttributes: attrs)
                text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attrs)
            }
        }
    }
}
