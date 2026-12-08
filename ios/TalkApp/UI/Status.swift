import SwiftUI

/// Online dot and status message (docs/status.md): the sign at the avatar and the page
/// "Status", laid out like Signal's "Info".
extension OwnStatusView {
    /// Before the first account and for servers without a user status.
    static let unknown = OwnStatusView(
        supported: false, kind: "offline", icon: "", message: "", text: "", clearAt: nil, stuck: false, byServer: nil, end: "free"
    )

    var invisible: Bool { kind == "invisible" }

    /// The value of the row "Status" in the settings.
    var rowValue: String? { text.isEmpty ? (invisible ? "Offline angezeigt" : nil) : text }
}

extension View {
    /// The sign at the lower right of an avatar of this size, with a gap cut out of the
    /// picture, so it fits every background.
    @ViewBuilder func statusSign(_ status: StatusView?, size: CGFloat) -> some View {
        if let status, status.kind != "offline" {
            let dot: CGFloat = (size >= 64 ? 16 : size >= 40 ? 12 : size >= 30 ? 10 : 8) + (status.kind == "dnd" ? 3 : 0)
            let inset: CGFloat = size >= 64 ? 3 : size >= 40 ? 0 : -1
            overlay(alignment: .bottomTrailing) {
                Circle()
                    .frame(width: dot + 4, height: dot + 4)
                    .offset(x: 2 - inset, y: 2 - inset)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .accessibilityHidden(true)
            .overlay(alignment: .bottomTrailing) {
                StatusSign(kind: status.kind, size: dot)
                    .offset(x: -inset, y: -inset)
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(status.label)
            }
        } else {
            self
        }
    }
}

/// The same colours in light and dark.
private struct StatusSign: View {
    let kind: String
    let size: CGFloat

    var body: some View {
        ZStack {
            switch kind {
            case "away":
                Circle().strokeBorder(Color(hex: 0xE09B00), lineWidth: size * 0.23)
            case "busy":
                Circle().fill(Color(hex: 0xD93A2B))
                Capsule().fill(.white).frame(width: size * 0.58, height: size * 0.15)
            case "dnd":
                Circle().fill(Talk.onSurface)
                Image(systemName: "moon.fill")
                    .font(.system(size: size * 0.56, weight: .bold))
                    .foregroundStyle(Talk.background)
            default:
                Circle().fill(Color(hex: 0x2FA84F))
            }
        }
        .frame(width: size, height: size)
    }
}

/// The page "Status". It starts over when the account changes while it is open.
struct StatusSettingsView: View {
    let store: SessionStore

    var body: some View {
        if let account = store.activeId, let session = store.session {
            StatusPage(store: store, session: session).id(account)
        }
    }
}

/// Emoji and text as the user edits them.
private struct StatusDraft: Equatable {
    var icon = ""
    var text = ""

    /// A message of the server ("In einem Anruf") is not the user's to edit: the fields stay empty.
    init(_ s: OwnStatusView) {
        guard s.byServer == nil else { return }
        icon = s.icon
        text = s.message
    }

    var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var empty: Bool { icon.isEmpty && trimmed.isEmpty }
}

/// Every change goes to `session`, the account the page was opened for.
private struct StatusPage: View {
    let store: SessionStore
    let session: TalkSession
    @State private var draft: StatusDraft
    /// Chosen at "Löschen"; nil: an edited message keeps its end.
    @State private var end: String?
    @State private var presets: [StatusPreset] = []
    @State private var picking = false
    @State private var busy = false
    /// The switch while its change is under way.
    @State private var switching: Bool?
    @FocusState private var focused: Bool

    /// The server takes no more (counted like there, in code points).
    private static let max = 80

    init(store: SessionStore, session: TalkSession) {
        self.store = store
        self.session = session
        _draft = State(initialValue: StatusDraft(store.ownStatus))
    }

    private var status: OwnStatusView { store.ownStatus }
    private var saved: StatusDraft { StatusDraft(status) }
    private var changed: Bool {
        draft.icon != saved.icon || draft.trimmed != saved.text || (end != nil && !draft.empty)
    }

    var body: some View {
        List {
            if status.supported {
                message
                suggestions
                if status.end == "free", !draft.empty { ending }
                visibility
            } else {
                Text("Dieser Server kennt keinen Status.")
                    .foregroundStyle(Talk.muted)
                    .listRowBackground(Talk.groupedRow)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .settingsList("Status")
        .toolbar {
            if status.supported {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern", action: save)
                        .disabled(!changed || busy)
                        .accessibilityIdentifier("status-save")
                }
            }
        }
        // Saved, or changed elsewhere.
        .onChange(of: saved) { _, new in
            draft = new
            end = nil
        }
        .task { presets = await session.statusPresets() }
    }

    // MARK: Message

    private var message: some View {
        Section {
            HStack(spacing: 8) {
                Button { picking = true } label: {
                    Group {
                        if draft.icon.isEmpty {
                            Image(systemName: "face.smiling").font(.system(size: 20)).foregroundStyle(Talk.muted)
                        } else {
                            Text(draft.icon).font(.system(size: 22))
                        }
                    }
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(draft.icon.isEmpty ? "Emoji wählen" : "Emoji \(draft.icon) ändern")
                .accessibilityIdentifier("status-emoji")
                .background {
                    if picking {
                        EmojiCatcher(active: true, onPick: { draft.icon = $0; picking = false }, onCancel: { picking = false })
                            .frame(width: 1, height: 1)
                            .opacity(0.02)
                    }
                }
                TextField("Was machst du gerade?", text: $draft.text)
                    .foregroundStyle(Talk.onSurface)
                    .focused($focused)
                    .submitLabel(.done)
                    .onChange(of: draft.text) { _, t in
                        if t.unicodeScalars.count > Self.max { draft.text = Self.cut(t) }
                    }
                    .accessibilityLabel("Statusmeldung")
                    .accessibilityIdentifier("status-text")
                let left = Self.max - draft.text.unicodeScalars.count
                if left < Self.max / 2 {
                    Text("\(left)")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(Talk.muted)
                        .accessibilityLabel("Noch \(left) Zeichen")
                        .accessibilityIdentifier("status-left")
                }
                if !draft.icon.isEmpty || !draft.text.isEmpty {
                    Button {
                        draft.icon = ""
                        draft.text = ""
                        end = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(Talk.muted)
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Eingabe löschen")
                    .accessibilityIdentifier("status-clear")
                }
            }
            .frame(minHeight: 48)
            .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 8))
            .listRowBackground(Talk.groupedRow)
        } footer: {
            if !hints.isEmpty {
                Text(hints.joined(separator: "\n"))
                    .font(.system(size: 13))
                    .foregroundStyle(Talk.muted)
                    .accessibilityIdentifier("status-hint")
            }
        }
    }

    private var hints: [String] {
        var list: [String] = []
        if !draft.empty, status.end == "dnd" { list.append("Die Meldung wird gelöscht, wenn „Nicht stören“ endet.") }
        if changed, status.kind == "dnd", status.byServer == "hours" {
            list.append("Speichern beendet „Nicht stören“ bis zum nächsten Feierabend.")
        }
        if changed, status.byServer == "absence" {
            list.append("Speichern beendet „Nicht stören“ und die Abwesenheit, die andere als deinen Status sehen.")
        }
        return list
    }

    /// A tap fills in emoji, text and end; nothing is saved yet.
    @ViewBuilder private var suggestions: some View {
        if !presets.isEmpty {
            Section {
                ForEach(presets, id: \.self) { p in
                    Button {
                        focused = false
                        draft.icon = p.icon
                        draft.text = Self.cut(p.message)
                        end = p.end
                    } label: {
                        HStack(spacing: 14) {
                            Text(p.icon).font(.system(size: 20)).frame(width: 28).accessibilityHidden(true)
                            Text(p.message).foregroundStyle(Talk.onSurface)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("status-preset:\(p.message)")
                    // Lower than other rows, so that "Löschen" shows below them.
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(Talk.groupedRow)
                }
            }
        }
    }

    private var ending: some View {
        let keep = status.byServer == nil ? status.clearAt : nil
        return Section {
            Picker("Löschen", selection: Binding(
                get: { end ?? (keep == nil ? "never" : "keep") },
                set: { end = $0 == "keep" ? nil : $0 }
            )) {
                if let keep { Text(StatusEnd.label(keep)).tag("keep") }
                ForEach(StatusEnd.all, id: \.id) { Text($0.label).tag($0.id) }
            }
            .pickerStyle(.menu)
            .foregroundStyle(Talk.onSurface)
            .tint(Talk.muted)
            .frame(minHeight: 48)
            .accessibilityIdentifier("status-end")
            .listRowBackground(Talk.groupedRow)
        }
    }

    private func save() {
        guard changed, !busy else { return }
        focused = false
        picking = false
        busy = true
        let (icon, text, empty) = (draft.icon, draft.trimmed, draft.empty)
        let at = end.map { StatusEnd.at($0) } ?? (status.byServer == nil ? status.clearAt : nil)
        Task {
            let error = await session.setStatus(icon: icon, message: text, clearAt: at)
            store.readOwnStatus(session)
            busy = false
            if let error { return Toast.show(error) }
            end = nil
            Toast.show(empty ? "Status gelöscht" : "Status gespeichert")
        }
    }

    private static func cut(_ text: String) -> String {
        var t = text
        while t.unicodeScalars.count > max { t.removeLast() }
        return t
    }

    // MARK: Visibility

    /// "Als offline anzeigen", and a way out of a status that is stuck.
    private var visibility: some View {
        Section {
            if status.stuck {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Du stehst fest auf „\(status.kind == "busy" ? "Beschäftigt" : "Abwesend")“").foregroundStyle(Talk.onSurface)
                        Text("In Nextcloud eingestellt oder nach einem Anruf stehen geblieben")
                            .font(.system(size: 13))
                            .foregroundStyle(Talk.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("status-stuck")
                    Spacer(minLength: 0)
                    Button("Zurücksetzen") { setInvisible(false) }
                        .buttonStyle(.borderless)
                        .tint(Talk.accent)
                        .disabled(busy)
                        .accessibilityIdentifier("status-reset")
                }
                .frame(minHeight: 48)
                .listRowBackground(Talk.groupedRow)
            }
            Toggle(isOn: Binding(get: { switching ?? status.invisible }, set: { switching = $0; setInvisible($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Als offline anzeigen").foregroundStyle(Talk.onSurface)
                    Text(status.kind == "dnd"
                        ? "Beendet „Nicht stören“. Andere sehen nicht, dass du online bist"
                        : "Andere sehen nicht, dass du online bist. Benachrichtigungen kommen weiter")
                        .font(.system(size: 13))
                        .foregroundStyle(Talk.muted)
                }
            }
            .tint(Talk.accent)
            .frame(minHeight: 48)
            .disabled(busy)
            .accessibilityIdentifier("status-invisible")
            .listRowBackground(Talk.groupedRow)
        } footer: {
            Text("Sonst sehen andere einen grünen Punkt, solange du am Rechner bist oder die App am Handy offen ist. Deine Statusmeldung sehen sie immer.")
                .font(.system(size: 13))
                .foregroundStyle(Talk.muted)
        }
    }

    private func setInvisible(_ on: Bool) {
        busy = true
        Task {
            let error = await session.setInvisible(on: on)
            store.readOwnStatus(session)
            busy = false
            switching = nil
            if let error { Toast.show(error) }
        }
    }
}

/// When a message goes away, in local time.
private enum StatusEnd {
    static let all: [(id: String, label: String)] = [
        ("never", "Nie"), ("m15", "Nach 15 Minuten"), ("m30", "Nach 30 Minuten"), ("h1", "Nach 1 Stunde"),
        ("h4", "Nach 4 Stunden"), ("day", "Heute um Mitternacht"), ("week", "Am Ende der Woche"),
    ]

    /// Unix seconds; the week ends with Sunday.
    static func at(_ id: String, now: Date = Date()) -> Int64? {
        if let minutes = ["m15": 15, "m30": 30, "h1": 60, "h4": 240][id] {
            return Int64(now.timeIntervalSince1970) + Int64(minutes * 60)
        }
        guard id == "day" || id == "week" else { return nil }
        let c = Calendar(identifier: .gregorian)
        // Sunday is 1.
        let days = id == "day" ? 1 : (8 - c.component(.weekday, from: now)) % 7 + 1
        return c.date(byAdding: .day, value: days, to: c.startOfDay(for: now)).map { Int64($0.timeIntervalSince1970) }
    }

    /// "Um 14:30", "Um Mitternacht", "Am 12.12. um 14:30".
    static func label(_ at: Int64) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        let date = Date(timeIntervalSince1970: TimeInterval(at))
        let midnight = self.at("day") ?? at
        if at == midnight { return "Um Mitternacht" }
        f.dateFormat = at < midnight ? "'Um' H:mm" : "'Am' d.M. 'um' H:mm"
        return f.string(from: date)
    }
}
