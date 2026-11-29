import SwiftUI

/// The sheet: hint, "Senden an" (picker) or "An: {Chat}" (send screen), docs/sharing.md "iOS".
struct ShareRoot: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        Group {
            switch model.screen {
            case .loading:
                ProgressView()
            case .notice(let text):
                NoticeView(text: text) { model.cancel() }
            case .picker:
                NavigationStack {
                    PickerView(model: model)
                        .navigationDestination(isPresented: Binding(
                            get: { model.target != nil },
                            set: { if !$0 { model.target = nil } }
                        )) {
                            ComposeView(model: model)
                        }
                }
            case .compose:
                NavigationStack { ComposeView(model: model) }
            }
        }
        .tint(Color(hex: model.accent.light.accent))
        .preferredColorScheme(model.theme == "light" ? .light : model.theme == "dark" ? .dark : nil)
    }
}

struct NoticeView: View {
    let text: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text(text)
                .font(.system(size: 17))
                .multilineTextAlignment(.center)
            Button("Schließen", action: close)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - "Senden an"

struct PickerView: View {
    @ObservedObject var model: ShareModel
    @State private var query = ""

    var body: some View {
        let rooms = model.visibleRooms(query)
        List {
            if model.targetGone {
                Text("Diesen Chat gibt es nicht mehr")
                    .foregroundStyle(.secondary)
            }
            if model.accounts.count >= 2 {
                Section {
                    ForEach(model.accounts, id: \.id) { a in
                        Button { model.select(account: a.id) } label: {
                            AccountLine(account: a, selected: a.id == model.accountId, accent: model.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if model.passwordUnreadable {
                Text("Die Anmeldung ist gerade nicht lesbar. Öffne Wolkenfunk und versuche es noch einmal.")
            } else {
                Section {
                    ForEach(rooms, id: \.token) { r in
                        Button { model.target = r } label: {
                            HStack(spacing: 12) {
                                ShareAvatar(room: r, account: model.accountId ?? "", accent: model.accent, size: 40)
                                Text(r.name)
                                    .font(.system(size: 17))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if rooms.isEmpty && !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Keine Chats gefunden").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle("Senden an")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Abbrechen") { model.cancel() }
            }
        }
    }
}

/// An account line as in the account menu (docs/accounts.md): avatar 36, name, server below,
/// check mark at the chosen one.
struct AccountLine: View {
    let account: ShareDirectory.AccountEntry
    let selected: Bool
    let accent: Accent

    var body: some View {
        HStack(spacing: 12) {
            Initials(name: account.name, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(account.name).font(.system(size: 17)).lineLimit(1)
                Text(account.serverLabel).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: accent.light.accent))
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct Initials: View {
    let name: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Color(hex: NameMark.color(for: name))
            Text(NameMark.initials(name))
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// The chat's picture from the directory (50 most recent chats), else its initials;
/// "Notizen an mich" its glyph on the accent.
struct ShareAvatar: View {
    let room: ShareDirectory.Room
    let account: String
    let accent: Accent
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if room.type == 6 {
            ZStack {
                Color(hex: scheme == .dark ? accent.dark.accent : accent.light.accent)
                NoteGlyph()
                    .stroke(.white, style: StrokeStyle(lineWidth: 1.8 * size / 48, lineCap: .round, lineJoin: .round))
                    .frame(width: size / 2, height: size / 2)
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
        } else if let url = ShareDirectory.avatarURL(account: account, token: room.token, version: room.avatarVersion, dark: scheme == .dark),
                  let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityHidden(true)
        } else {
            Initials(name: room.name, size: size)
        }
    }
}

// MARK: - "An: {Chat}"

struct ComposeView: View {
    @ObservedObject var model: ShareModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.locked {
                progress
            } else if !model.itemsLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.isTextOnly {
                TextEditor(text: $model.text)
                    .font(.system(size: 17))
                    .padding(.horizontal, 12)
                    .focused($focused)
            } else if model.isSingleImage {
                ScrollView {
                    if let image = model.preview {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .padding(16)
                    }
                }
                captionField
            } else {
                List {
                    ForEach(model.files) { f in fileRow(f) }
                }
                .listStyle(.plain)
                captionField
            }
            if model.unreadable && !model.locked {
                Text("Datei konnte nicht gelesen werden")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
        }
        .navigationTitle("An: \(model.target?.name ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if model.locked || model.fromSuggestion {
                    Button("Abbrechen") { model.cancel() }
                } else {
                    Button("Zurück") { model.target = nil }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if !model.locked {
                    Button("Senden") { model.send() }
                        .fontWeight(.semibold)
                        .disabled(!model.canSend)
                }
            }
        }
    }

    private var captionField: some View {
        TextField("Beschreibung hinzufügen", text: $model.caption, axis: .vertical)
            .lineLimit(1...5)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }

    private func fileRow(_ f: SharedFile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: f.isImage ? "photo" : f.file.mime.hasPrefix("video/") ? "film" : "doc")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.file.name).font(.system(size: 16)).lineLimit(1).truncationMode(.middle)
                Text(ByteCountFormatter.string(fromByteCount: f.file.size, countStyle: .file))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button { model.remove(f) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Entfernen")
        }
    }

    private var progress: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView(value: model.progress)
                .padding(.horizontal, 40)
            if model.total > 1 {
                Text("\(min(model.done + 1, model.total)) von \(model.total)")
                    .font(.system(size: 15).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            switch model.sendState {
            case .waiting:
                Text("Wartet auf Netz …").foregroundStyle(.secondary)
                Button("Erneut versuchen") { model.retry() }
            case .failed(let message):
                Text(message)
                Button("Erneut versuchen") { model.retry() }
            default:
                EmptyView()
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
