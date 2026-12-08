import SwiftUI

/// "Nicht stören" (docs/do-not-disturb.md): the Nextcloud status `dnd` of the active account.
extension DndView {
    /// Before the first account and for servers without a user status.
    static let unknown = DndView(supported: false, importantSupported: false, on: false, until: nil, bySchedule: false)

    /// "Aus", "Bis 18:00", "Bis morgen, 8:00", "Bis 12.12., 8:00", "Bis zur Arbeitszeit", "An".
    func label(now: Date) -> String {
        guard on else { return "Aus" }
        guard let until else { return bySchedule ? "Bis zur Arbeitszeit" : "An" }
        let end = Date(timeIntervalSince1970: TimeInterval(until))
        let time = Self.format("H:mm", end)
        let c = Calendar.current
        let days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: end)).day ?? 0
        if days <= 0 { return "Bis \(time)" }
        if days == 1 { return "Bis morgen, \(time)" }
        return "Bis \(Self.format("d.M.", end)), \(time)"
    }

    private static func format(_ pattern: String, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = pattern
        return f.string(from: date)
    }
}

/// On the own avatar while "Nicht stören" is on.
struct DndMark: View {
    var body: some View {
        Image(systemName: "moon.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Talk.background)
            .frame(width: 16, height: 16)
            .background(Talk.onSurface, in: Circle())
            .padding(1.5)
            .background(Talk.background, in: Circle())
            .accessibilityHidden(true)
    }
}

/// The page "Nicht stören". It starts over when the account changes while it is open.
struct DndSettingsView: View {
    let store: SessionStore

    var body: some View {
        if let account = store.activeId, let session = store.session {
            DndPage(store: store, account: account, session: session).id(account)
        }
    }
}

/// Every change goes to `session`, the account the page was opened for.
private struct DndPage: View {
    let store: SessionStore
    let session: TalkSession
    @State private var hours: DndHours
    @State private var busy = false
    @Environment(\.scenePhase) private var scenePhase

    init(store: SessionStore, account: String, session: TalkSession) {
        self.store = store
        self.session = session
        _hours = State(initialValue: DndHours(account: account, session: session))
    }

    var body: some View {
        // "Bis morgen" turns into "Bis" at midnight.
        TimelineView(.everyMinute) { context in
            List {
                if store.dnd.supported {
                    state(now: context.date)
                    durations(now: context.date)
                    DndHoursSection(hours: hours)
                } else {
                    Text("Dieser Server kennt keinen Status „Nicht stören“.")
                        .foregroundStyle(Talk.muted)
                        .listRowBackground(Talk.groupedRow)
                }
            }
            .settingsList("Nicht stören")
        }
        .task { if store.dnd.supported { await hours.load() } }
        // A time still resting is saved when the page or the app is left.
        .onDisappear { hours.flush() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { hours.flush() } }
    }

    private func state(now: Date) -> some View {
        let dnd = store.dnd
        return Section {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dnd.on ? "Nicht stören ist an" : "Nicht stören ist aus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Talk.onSurface)
                    if dnd.on, dnd.until != nil || dnd.bySchedule {
                        Text(dnd.label(now: now)).font(.system(size: 15)).foregroundStyle(Talk.muted)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("dnd-state")
                Spacer(minLength: 0)
                if dnd.on {
                    Button("Ausschalten") { run { await $0.clearDnd() } }
                        .buttonStyle(.borderless)
                        .font(.system(size: 17))
                        .tint(Talk.accent)
                        .disabled(busy)
                        .accessibilityIdentifier("dnd-off")
                }
            }
            .frame(minHeight: 48)
            .listRowBackground(Talk.groupedRow)
        }
    }

    private func durations(now: Date) -> some View {
        Section {
            duration("1 Stunde", id: "dnd-1h") { Date().addingTimeInterval(3600) }
            duration("4 Stunden", id: "dnd-4h") { Date().addingTimeInterval(4 * 3600) }
            duration(Self.morning(now).label, id: "dnd-morning") { Self.morning(Date()).at }
            duration("Bis ich es ausschalte", id: "dnd-open") { nil }
        } header: {
            SettingsHeader(store.dnd.on ? "Dauer ändern" : "Einschalten")
        } footer: {
            Text("Keine Benachrichtigungen und keine Anrufe, auf allen Geräten. Andere sehen den Status „Nicht stören“."
                + (store.dnd.importantSupported
                    ? " Ausnahmen: Chat in der Liste lange gedrückt halten, „Benachrichtigungen“." : "")
                + (store.ownStatus.invisible ? " „Als offline anzeigen“ endet damit." : ""))
                .font(.system(size: 13))
                .foregroundStyle(Talk.muted)
        }
    }

    /// `end` is asked when tapped; nil: until it is switched off.
    private func duration(_ title: String, id: String, end: @escaping () -> Date?) -> some View {
        Button {
            let until = end().map { Int64($0.timeIntervalSince1970) }
            run { await $0.setDnd(until: until) }
        } label: {
            Text(title)
                .foregroundStyle(Talk.onSurface)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier(id)
        .listRowBackground(Talk.groupedRow)
    }

    private func run(_ change: @escaping (TalkSession) async -> String?) {
        busy = true
        Task {
            let error = await change(session)
            busy = false
            if let error { Toast.show(error) }
        }
    }

    /// The next 8:00: after midnight that is today.
    private static func morning(_ now: Date) -> (label: String, at: Date) {
        let c = Calendar.current
        let today = c.component(.hour, from: now) < 8
        let day = today ? now : c.date(byAdding: .day, value: 1, to: now) ?? now
        let at = c.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
        return (today ? "Bis 8:00" : "Bis morgen, 8:00", at)
    }
}

/// "Nur in der Arbeitszeit benachrichtigen" of one account. It keeps the session it was made
/// for, so a change still waiting or under way never reaches another account.
@MainActor
@Observable
private final class DndHours {
    /// What the page shows, nil until loaded; "Von" may lie after "Bis" while editing.
    private(set) var plan: DndScheduleView?
    private(set) var failed = false

    @ObservationIgnored private let account: String
    @ObservationIgnored private let session: TalkSession
    /// What the server has: a failed change goes back to it.
    @ObservationIgnored private var saved: DndScheduleView?
    /// The wheels report every step: a time is saved once it rests.
    @ObservationIgnored private var resting: Task<Void, Never>?
    /// The newest change not sent yet; one is under way at a time.
    @ObservationIgnored private var next: DndScheduleView?
    /// Saving per account: a page opened again meanwhile waits before it loads.
    private static var saving: [String: Task<Void, Never>] = [:]

    init(account: String, session: TalkSession) {
        self.account = account
        self.session = session
    }

    var valid: Bool { plan.map { $0.from < $0.to } ?? true }

    func load() async {
        guard plan == nil else { return }
        failed = false
        await Self.saving[account]?.value
        do {
            let p = try await session.dndSchedule()
            guard plan == nil else { return }
            saved = p
            plan = p
        } catch {
            failed = plan == nil
        }
    }

    func set(on: Bool) {
        guard var p = plan else { return }
        p.on = on
        // The switch always counts, with the last good times.
        if !valid, let saved {
            p.from = saved.from
            p.to = saved.to
        }
        plan = p
        save()
    }

    /// At least one day stays.
    func toggle(day: String) {
        guard let p = plan else { return }
        let days = DndHoursSection.days.map(\.id).filter { p.days.contains($0) != ($0 == day) }
        guard !days.isEmpty else { return }
        plan?.days = days
        save()
    }

    func set(from: UInt16? = nil, to: UInt16? = nil) {
        guard let p = plan else { return }
        plan?.from = from ?? p.from
        plan?.to = to ?? p.to
        resting?.cancel()
        resting = Task {
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { flush() }
        }
    }

    /// Saves a time that still rests.
    func flush() {
        if resting != nil { save() }
    }

    private func save() {
        resting?.cancel()
        resting = nil
        guard valid, let plan else { return }
        next = plan
        guard Self.saving[account] == nil else { return }
        Self.saving[account] = Task {
            while let p = next {
                next = nil
                await send(p)
            }
            Self.saving[account] = nil
        }
    }

    private func send(_ p: DndScheduleView) async {
        // Signed out meanwhile.
        guard SessionStore.shared.accounts.contains(where: { $0.id == account }) else { return }
        let error = await session.setDndSchedule(
            on: p.on == true, days: p.days, from: p.from, to: p.to, timezone: TimeZone.current.identifier
        )
        guard let error else {
            saved = p
            return
        }
        Toast.show(error)
        if next == nil, resting == nil { plan = saved }
    }
}

/// The switch with days and times, or the link where the app cannot show them.
private struct DndHoursSection: View {
    let hours: DndHours

    static let days: [(id: String, short: String, name: String)] = [
        ("MO", "Mo", "Montag"), ("TU", "Di", "Dienstag"), ("WE", "Mi", "Mittwoch"), ("TH", "Do", "Donnerstag"),
        ("FR", "Fr", "Freitag"), ("SA", "Sa", "Samstag"), ("SU", "So", "Sonntag"),
    ]

    var body: some View {
        Section {
            if hours.failed {
                Button { Task { await hours.load() } } label: {
                    Text("Arbeitszeit laden")
                        .foregroundStyle(Talk.accent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dnd-load")
                .listRowBackground(Talk.groupedRow)
            } else if let plan = hours.plan, plan.on == nil {
                link(plan)
            } else {
                toggle
                if let plan = hours.plan, plan.on == true {
                    if plan.custom { link(plan) } else { editor(plan) }
                }
            }
        } footer: {
            if let plan = hours.plan, plan.on == true, !plan.custom {
                VStack(alignment: .leading, spacing: 6) {
                    if !hours.valid {
                        Text("„Von“ muss vor „Bis“ liegen.")
                            .foregroundStyle(Talk.danger)
                            .accessibilityIdentifier("dnd-invalid")
                    }
                    Text("Diese Zeiten nutzt auch der Nextcloud-Kalender, wenn andere Termine mit dir planen.")
                        .foregroundStyle(Talk.muted)
                }
                .font(.system(size: 13))
            }
        }
    }

    private var toggle: some View {
        Toggle(isOn: Binding(get: { hours.plan?.on == true }, set: { hours.set(on: $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Nur in der Arbeitszeit benachrichtigen").foregroundStyle(Talk.onSurface)
                Text("Außerhalb davon schaltet der Server „Nicht stören“ ein, mit ein paar Minuten Verzug")
                    .font(.system(size: 13))
                    .foregroundStyle(Talk.muted)
            }
        }
        .tint(Talk.accent)
        .frame(minHeight: 48)
        .disabled(hours.plan == nil)
        .accessibilityIdentifier("dnd-hours")
        .listRowBackground(Talk.groupedRow)
    }

    @ViewBuilder private func editor(_ plan: DndScheduleView) -> some View {
        HStack(spacing: 4) {
            ForEach(Self.days, id: \.id) { day in
                let on = plan.days.contains(day.id)
                Button { hours.toggle(day: day.id) } label: {
                    Text(day.short)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Talk.onSurface)
                        .frame(width: 38, height: 38)
                        .background(on ? Talk.accent : Color(.secondarySystemFill), in: Circle())
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.name)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("dnd-day:\(day.id)")
            }
        }
        // The line below starts at the edge, not at the first letter.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .listRowBackground(Talk.groupedRow)
        time("Von", id: "dnd-from", minutes: plan.from) { hours.set(from: $0) }
        time("Bis", id: "dnd-to", minutes: plan.to) { hours.set(to: $0) }
    }

    private func time(_ title: String, id: String, minutes: UInt16, set: @escaping (UInt16) -> Void) -> some View {
        DatePicker(title, selection: Binding(get: { Self.date(minutes) }, set: { set(Self.minutes($0)) }),
                   displayedComponents: .hourAndMinute)
            .datePickerStyle(.compact)
            .environment(\.locale, Locale(identifier: "de_DE"))
            .foregroundStyle(Talk.onSurface)
            .tint(Talk.accent)
            .frame(minHeight: 48)
            .accessibilityIdentifier(id)
            .listRowBackground(Talk.groupedRow)
    }

    @ViewBuilder private func link(_ plan: DndScheduleView) -> some View {
        if let url = URL(string: plan.url) {
            Link(destination: url) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Arbeitszeit in Nextcloud einstellen").foregroundStyle(Talk.onSurface)
                        if plan.custom {
                            Text("In Nextcloud eingestellt, mit genaueren Zeiten als hier möglich")
                                .font(.system(size: 13))
                                .foregroundStyle(Talk.muted)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.forward").font(.system(size: 13)).foregroundStyle(Talk.muted)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 48)
            }
            .accessibilityIdentifier("dnd-link")
            .listRowBackground(Talk.groupedRow)
        }
    }

    /// The picker wants a date: a fixed day, so that no change of the clocks moves the time.
    private static func date(_ minutes: UInt16) -> Date {
        let parts = DateComponents(year: 2001, month: 1, day: 15, hour: Int(minutes) / 60, minute: Int(minutes) % 60)
        return Calendar(identifier: .gregorian).date(from: parts) ?? Date()
    }

    private static func minutes(_ date: Date) -> UInt16 {
        let c = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: date)
        return UInt16((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }
}
