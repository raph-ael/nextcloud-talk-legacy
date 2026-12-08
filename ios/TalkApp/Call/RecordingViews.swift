import SwiftUI

/// Call recording (docs/calls.md, "Aufnahme"): the server's recording backend records,
/// the app only starts/stops it, shows that it runs and offers the result afterwards.
enum RecordingText {
    /// Ongoing recording (indicator shows a red dot).
    static func isActive(_ r: CallRecording) -> Bool { r == .audio || r == .video }

    static func isStarting(_ r: CallRecording) -> Bool { r == .startingAudio || r == .startingVideo }

    /// The call screen's indicator text, nil when nothing is shown.
    static func indicator(_ c: CallView) -> String? {
        switch c.recording {
        case .audio, .video: return "Aufnahme läuft"
        case .startingAudio, .startingVideo: return "Aufnahme startet …"
        case .failed: return c.canRecord ? "Aufnahme fehlgeschlagen" : nil
        case .off: return nil
        }
    }

    static let announcement = "Dieser Anruf wird aufgezeichnet"

    /// In the chat list and the notification.
    static func title(_ n: RecordingNotice) -> String {
        n.canShare || n.failure.isEmpty ? "Aufnahme bereit" : n.failure
    }
}

/// Red dot that pulses gently while recording.
struct RecordingDot: View {
    var size: CGFloat = 8
    var pulsing = true
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(Color(hex: 0xFF3B30))
            .frame(width: size, height: size)
            .opacity(pulsing && dim ? 0.35 : 1)
            .onAppear {
                guard pulsing else { return }
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// Top of the call screen: "● Aufnahme läuft" / "Aufnahme startet …" / failure.
struct RecordingIndicator: View {
    let call: CallView

    var body: some View {
        if let text = RecordingText.indicator(call) {
            HStack(spacing: 6) {
                if RecordingText.isActive(call.recording) {
                    RecordingDot()
                } else if call.recording == .failed {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                } else {
                    ProgressView().controlSize(.mini).tint(.white)
                }
                Text(text).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.35), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("call-recording")
        }
    }
}

/// The user's recordings nobody else sees yet (docs/calls.md "Nach dem Anruf"), at the top of
/// their chat: the newest, the others on demand. They scroll when they need more than
/// `maxHeight`.
struct RecordingCards: View {
    let notices: [RecordingNotice]
    let maxHeight: CGFloat
    let onOpen: (RecordingNotice) -> Void
    @State private var all = false

    var body: some View {
        if !notices.isEmpty {
            Capped(height: maxHeight) {
                ViewThatFits(in: .vertical) {
                    list
                    ScrollView { list }
                }
            }
        }
    }

    private var list: some View {
        let more = notices.count - 1
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(all ? notices : Array(notices.prefix(1)), id: \.id) { n in
                RecordingNoticeCard(notice: n) { onOpen(n) }
            }
            if more > 0 {
                TextLink(all ? "Weniger anzeigen" : more == 1 ? "1 weitere Aufnahme" : "\(more) weitere Aufnahmen",
                         id: "recordings-more") { all.toggle() }
                    .padding(.horizontal, 14)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

private struct RecordingNoticeCard: View {
    let notice: RecordingNotice
    let onOpen: () -> Void
    private var store: SessionStore { .shared }

    var body: some View {
        let n = notice
        let what = n.recording != nil ? "Aufnahme" : n.hasTranscript ? "Transkript" : "Zusammenfassung"
        VStack(alignment: .leading, spacing: 8) {
            if n.canShare {
                head(n.recorded.isEmpty ? what : "\(what) vom \(n.recorded)",
                     (n.textsPosted ? "Die Aufnahme siehst nur du. Der Text steht schon im Chat." : "Nur du siehst sie.")
                         + (n.failure.isEmpty ? "" : " \(n.failure)."))
                if let file = n.recording { CallRecordingView(file: file) }
                if n.hasTranscript || n.hasSummary {
                    TextLink(n.hasTranscript ? "Transkript" : "Zusammenfassung", id: "recording-texts", action: onOpen)
                }
                // Side by side where both fit, else the wider one on top.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { keep; share }
                    VStack(spacing: 8) { share; keep }
                }
                .frame(maxWidth: .infinity)
            } else {
                head(n.failure.isEmpty ? "Aufnahme" : n.failure, n.recorded.isEmpty ? "" : "Anruf vom \(n.recorded)")
                button("OK", id: "recording-ok", primary: false) { store.dismissRecording(n) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Talk.chip, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording-card")
    }

    private func head(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Talk.onSurface)
            if !text.isEmpty { Text(text).font(.system(size: 13)).foregroundStyle(Talk.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var keep: some View {
        button("Nur für mich behalten", id: "recording-keep", primary: false) { store.dismissRecording(notice) }
    }

    private var share: some View {
        button("Für alle in den Chat stellen", id: "recording-share", primary: true) { store.shareRecording(notice) }
    }

    private func button(_ title: String, id: String, primary: Bool, action: @escaping () -> Void) -> some View {
        RecordingButton(title: title, id: id, primary: primary, busy: store.recordingBusy.contains(notice.id), action: action)
    }
}

struct RecordingButton: View {
    let title: String
    let id: String
    let primary: Bool
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(primary ? .white : Talk.onSurface)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(primary ? Talk.bubbleOwn : Talk.surfaceVariant, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(busy ? 0.5 : 1)
        .disabled(busy)
        .accessibilityIdentifier(id)
    }
}
