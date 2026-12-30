//
//  BackupView.swift
//  Player
//
//  Favorites, playlists and settings, saved with a code or as a file, and put
//  back from there.
//

import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var keeper = PlayerBackupKeeper.shared
    @State private var copies = PlayerBackupKeeper.copies
    @State private var problem: String?
    @State private var isTypingCode = false
    @State private var isPickingFile = false
    @State private var asksToErase = false
    @State private var file: PlayerBackupFile?
    /// Read, and waiting for a yes.
    @State private var found: Found?

    private struct Found: Identifiable {
        let id = UUID()
        let backup: PlayerBackup
        var code: PlayerBackupCode?
    }

    var body: some View {
        SettingsFormContainer {
            Group {
                withCode
                asFile
                if !copies.isEmpty { onThisPhone }
            }
            .listRowBackground(Color.playerCard)
        }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isTypingCode) {
            PlayerCodeSheet { code in found = Found(backup: try await keeper.load(code), code: code) }
        }
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.json, .data]) { result in
            read(result.flatMap { url in
                Result {
                    let isGuarded = url.startAccessingSecurityScopedResource()
                    defer { if isGuarded { url.stopAccessingSecurityScopedResource() } }
                    return try Data(contentsOf: url)
                }
            })
        }
        .fileExporter(
            isPresented: Binding { file != nil } set: { if !$0 { file = nil } }, item: file, contentTypes: [.json],
            defaultFilename: file?.name ?? "Player backup"
        ) { result in
            if case .success = result { say("Saved") }
        }
        .alert("Put this backup back?", isPresented: Binding { found != nil } set: { if !$0 { found = nil } }, presenting: found) { found in
            Button("Put it back") { putBack(found) }
            Button("Cancel", role: .cancel) {}
        } message: { found in
            Text("\(found.backup.summary), from \(found.backup.made.formatted(date: .long, time: .shortened)). What you have now stays, and what is missing is added. The settings change to those of the backup.")
        }
        .alert("That didn’t work", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }, presenting: problem) { _ in
            Button("OK") {}
        } message: { Text($0) }
        .confirmationDialog("Delete the backup from the server?", isPresented: $asksToErase, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { run { try await keeper.erase() } }
        } message: {
            Text("The code stops working. Nothing on this iPhone changes.")
        }
        .task { _ = await PlayerBackupServer.find() }
    }

    // MARK: - With a code

    @ViewBuilder
    private var withCode: some View {
        Section {
            if let code = keeper.code {
                VStack(alignment: .leading, spacing: 10) {
                    Text(code.shown)
                        .font(.system(.title2, design: .monospaced, weight: .bold))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .privacySensitive()
                        .accessibilityLabel(code.signs.map(String.init).joined(separator: " "))
                    if let last = keeper.last {
                        Text("Saved \(last.formatted(.relative(presentation: .named)))").font(.footnote).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = code.shown
                            say("Code copied")
                        } label: { Label("Copy", icon: "doc.on.doc") }
                        .buttonStyle(PlayerPillStyle(isCompact: true))
                        ShareLink(item: code.shown) { Label("Share", icon: "square.and.arrow.up") }
                            .buttonStyle(PlayerPillStyle(isCompact: true))
                    }
                }
                .padding(.vertical, 6)
                button("Save again now", icon: "icon.backup") { run { try await keeper.save($0) } }
                Toggle("Save changes every day", isOn: $keeper.updatesDaily)
                Button("Delete it from the server", role: .destructive) { asksToErase = true }.disabled(keeper.isBusy)
            } else {
                button("Make a backup", icon: "icon.backup") { run { try await keeper.save($0) } }
                    .accessibilityIdentifier("backup.make")
            }
            Button { isTypingCode = true } label: { Label("I have a code", image: "icon.key") }
                .disabled(keeper.isBusy)
                .accessibilityIdentifier("backup.restore")
        } header: {
            Text("With a code")
        } footer: {
            Text(
                keeper.code == nil
                    ? "Saves your favorites, playlists and settings and gives you a code. With the code you get them back on any iPhone. They are locked on this iPhone first, so that only the code opens them."
                    : "Keep the code somewhere safe, such as in Notes. Whoever has it can read this backup, and without it nobody can, not even you."
            )
        }
    }

    private func button(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, image: icon)
                Spacer()
                if keeper.isBusy { ProgressView() }
            }
            .contentShape(Rectangle())
        }
        .disabled(keeper.isBusy)
    }

    // MARK: - Files

    private var asFile: some View {
        Section {
            Button {
                guard let backup = appEnvironment?.makeBackup() else { return }
                file = PlayerBackupFile(backup: backup)
            } label: { Label("Save a file", image: "icon.file") }
            Button { isPickingFile = true } label: { Label("Open a file", image: "icon.open") }
        } header: {
            Text("As a file")
        } footer: {
            Text("For the Files app or iCloud Drive. The file isn’t locked.")
        }
    }

    private var onThisPhone: some View {
        Section {
            ForEach(copies) { copy in
                Button { read(Result { try Data(contentsOf: copy.file) }) } label: {
                    LabeledContent(copy.date.formatted(date: .abbreviated, time: .shortened)) { Text("Put back").foregroundStyle(.tint) }
                }
                .foregroundStyle(.primary)
            }
        } header: {
            Text("Copies on this iPhone")
        } footer: {
            Text("Player puts one aside every day and keeps the last five. They go away with the app.")
        }
    }

    // MARK: - Doing it

    private func run(_ action: @escaping (AppEnvironment) async throws -> Void) {
        guard let appEnvironment else { return }
        Task {
            do {
                try await action(appEnvironment)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch { problem = error.localizedDescription }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) { run { (_: AppEnvironment) in try await action() } }

    private func read(_ data: Result<Data, any Error>) {
        do { found = Found(backup: try PlayerBackup.read(try data.get())) } catch { problem = error.localizedDescription }
    }

    private func putBack(_ found: Found) {
        guard let appEnvironment else { return }
        let new = appEnvironment.putBack(found.backup)
        if let code = found.code { keeper.remember(code) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        appEnvironment.toastManager.showSuccess(
            String(localized: "Your backup is back"), subtitle: "\(new.favorites) new favorites, \(new.playlists) new playlists"
        )
    }

    private func say(_ text: LocalizedStringResource) { appEnvironment?.toastManager.showSuccess(String(localized: text)) }
}

/// A backup as a file that people can keep.
struct PlayerBackupFile: Transferable {
    let backup: PlayerBackup
    var name: String { "Player backup " + backup.made.formatted(.iso8601.year().month().day()) }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try $0.backup.data(readable: true) }
    }
}

/// Where a code is typed. Lines between the groups come by themselves.
private struct PlayerCodeSheet: View {
    let open: (PlayerBackupCode) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    @State private var isBusy = false
    @FocusState private var isTyping: Bool

    private var code: PlayerBackupCode? { PlayerBackupCode(text) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Type your code").font(.playerDisplay(.title2))
                TextField("ABCD-EFGH-JKLM", text: $text)
                    .font(.system(.title2, design: .monospaced, weight: .semibold))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.go)
                    .focused($isTyping)
                    .onSubmit(go)
                    .padding(16)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityIdentifier("backup.code")
                    .onChange(of: text) { _, new in
                        problem = nil
                        let groups = grouped(new)
                        if groups != new { text = groups }
                    }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                HStack(spacing: 10) {
                    Button(action: go) {
                        Text("Open the backup").opacity(isBusy ? 0 : 1).overlay { if isBusy { ProgressView() } }
                    }
                    .buttonStyle(PlayerPillStyle(isProminent: true))
                    .disabled(code == nil || isBusy)
                    if text.isEmpty {
                        PasteButton(payloadType: String.self) { texts in
                            Task { @MainActor in if let first = texts.first { text = grouped(first) } }
                        }
                        .buttonBorderShape(.capsule)
                        .labelStyle(.iconOnly)
                    }
                }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { isTyping = true }
        .presentationDetents([.height(280), .medium])
        .playerSheet()
    }

    private func grouped(_ text: String) -> String {
        let signs = Array(text.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(PlayerBackupCode.length))
        return stride(from: 0, to: signs.count, by: 4).map { String(signs[$0..<min($0 + 4, signs.count)]) }.joined(separator: "-")
    }

    private func go() {
        guard let code, !isBusy else { return }
        isBusy = true
        Task {
            do {
                try await open(code)
                dismiss()
            } catch {
                problem = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            isBusy = false
        }
    }
}

#Preview {
    NavigationStack { BackupView() }.appEnvironment(.preview)
}
