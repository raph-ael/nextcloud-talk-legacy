import SwiftUI

/// A recorded call in the chat (docs/calls.md "Anruf im Chat"): in the middle, without a name
/// or picture. Tap gestures instead of Buttons, which would swallow the list's long press.
struct CallCardView: View {
    let msg: MessageView
    var highlighted = false
    var flash = false
    var onOpen: () -> Void = {}
    private var store: SessionStore { .shared }

    static let summaryHeight: CGFloat = 120

    var body: some View {
        if let call = msg.call {
            let summary = store.callSummary(msg)
            let shape = RoundedRectangle(cornerRadius: 18)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "phone.fill").font(.system(size: 14)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(call.title).font(.system(size: 15, weight: .semibold))
                        if !call.recorded.isEmpty {
                            Text(call.recorded).font(.system(size: 12)).foregroundStyle(Talk.muted)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                if !summary.isEmpty {
                    Capped(height: Self.summaryHeight) {
                        Text(Markdown.render(summary, markdown: true))
                            .font(.system(size: 13))
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mask(alignment: .top) {
                        // Only a text that reaches the lower part fades out.
                        VStack(spacing: 0) {
                            Color.black.frame(height: Self.summaryHeight - 32)
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 32)
                        }
                    }
                    .contentShape(Rectangle())
                    // Links in the text belong to the page; here every tap opens it.
                    .environment(\.openURL, OpenURLAction { _ in onOpen(); return .handled })
                    .onTapGesture(perform: onOpen)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("call-card-summary")
                }
                if let file = call.recording { CallRecordingView(file: file) }
                if call.hasTranscript || call.hasSummary {
                    TextLink(call.hasTranscript ? "Transkript" : "Ganze Zusammenfassung", id: "call-card-texts", action: onOpen)
                }
            }
            .foregroundStyle(Talk.bubbleOtherText)
            .tint(Talk.bubbleOtherText)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: 380, alignment: .leading)
            .background(Talk.bubbleOther, in: shape)
            .overlay {
                shape.fill(Talk.searchMark)
                    .opacity(flash ? 1 : 0)
                    .animation(.easeOut(duration: flash ? 0.15 : 0.6), value: flash)
                    .allowsHitTesting(false)
            }
            .scaleEffect(highlighted ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: highlighted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .task(id: "\(msg.token)/\(msg.id)/\(call.hasSummary)") { await store.loadCallSummary(msg) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("call-card")
        }
    }
}

/// The recording of a call: the player of voice messages; a video opens in Nextcloud.
struct CallRecordingView: View {
    let file: FileAttachment
    @Environment(\.openURL) private var openURL

    var body: some View {
        if file.mimetype.hasPrefix("video/") {
            TextLink("Video ansehen", id: "call-video") {
                if let url = URL(string: file.link) { openURL(url) }
            }
        } else {
            AudioPlayerView(
                source: SessionStore.shared.voice.source(file), size: file.size,
                textColor: Talk.bubbleOtherText, metaColor: Talk.muted, label: "Aufnahme"
            )
            .frame(maxWidth: 300)
        }
    }
}

/// A short action in the accent colour.
struct TextLink: View {
    let title: String
    let id: String
    let action: () -> Void

    init(_ title: String, id: String, action: @escaping () -> Void) {
        self.title = title
        self.id = id
        self.action = action
    }

    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Talk.accent)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(id)
    }
}

/// As high as its content, at most `height`; what is below is cut off (or scrolls).
struct Capped: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) else { return .zero }
        return CGSize(width: size.width, height: min(size.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// What the page of a call shows: a card in the chat or a recording that is still private.
struct CallPageTarget: Identifiable {
    enum Source {
        case message(token: String, id: Int64)
        case notice(Int64)
    }

    let source: Source
    let title: String
    let recorded: String
    let recording: FileAttachment?

    var id: String {
        switch source {
        case .message(let token, let id): "\(token)/\(id)"
        case .notice(let id): "notice/\(id)"
        }
    }

    init?(_ m: MessageView) {
        guard let call = m.call else { return nil }
        source = .message(token: m.token, id: m.id)
        title = call.title
        recorded = call.recorded
        recording = call.recording
    }

    init(_ n: RecordingNotice) {
        source = .notice(n.id)
        title = "Anruf"
        recorded = n.recorded
        recording = n.recording
    }
}

/// The page of a call: player, summary and the whole transcript, each with "Kopieren".
struct CallPage: View {
    let target: CallPageTarget
    @Environment(\.dismiss) private var dismiss
    @State private var texts: CallTexts?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !target.recorded.isEmpty {
                        Text(target.recorded).font(.system(size: 14)).foregroundStyle(Talk.muted)
                    }
                    if let file = target.recording { CallRecordingView(file: file) }
                    if let texts {
                        if !texts.summary.isEmpty {
                            CallPageSection(title: "Zusammenfassung", text: texts.summary, markdown: true)
                        }
                        if !texts.transcript.isEmpty {
                            CallPageSection(title: "Transkript", text: texts.transcript, markdown: false)
                        }
                    } else if let error {
                        Text(error).font(.system(size: 15)).foregroundStyle(Talk.muted)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Talk.surface)
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }.accessibilityIdentifier("call-page-close")
                }
            }
        }
        .presentationBackground(Talk.surface)
        .task {
            do {
                switch target.source {
                case .message(let token, let id): texts = try await SessionStore.shared.callTexts(token, id)
                case .notice(let id): texts = try await SessionStore.shared.recordingTexts(id)
                }
            } catch {
                self.error = CallController.message(error, fallback: "Der Text konnte nicht geladen werden.")
            }
        }
    }
}

private struct CallPageSection: View {
    let title: String
    let text: String
    let markdown: Bool
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                TextLink(copied ? "Kopiert" : "Kopieren", id: "copy:\(title)") {
                    UIPasteboard.general.string = text
                    copied = true
                }
            }
            Text(Markdown.render(text, markdown: markdown))
                .font(.system(size: 15))
                .lineSpacing(3)
                .textSelection(.enabled)
                .accessibilityIdentifier("text:\(title)")
        }
        .foregroundStyle(Talk.onSurface)
        .tint(Talk.accent)
    }
}
