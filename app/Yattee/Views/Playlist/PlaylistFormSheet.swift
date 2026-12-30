//
//  PlaylistFormSheet.swift
//  Player
//
//  The name of a playlist, and a text about it.
//

import SwiftUI

struct PlaylistFormSheet: View {
    enum Mode {
        case create
        case edit(LocalPlaylist)
    }

    let mode: Mode
    let onSave: (String, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var about = ""
    @FocusState private var isNaming: Bool
    private let longestText = 1000

    init(mode: Mode, onSave: @escaping (String, String?) -> Void) {
        self.mode = mode
        self.onSave = onSave
        if case .edit(let playlist) = mode {
            _title = State(initialValue: playlist.title)
            _about = State(initialValue: playlist.playlistDescription ?? "")
        }
    }

    private var isEditing: Bool { if case .edit = mode { true } else { false } }
    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section(String(localized: "playlist.name")) {
                        TextField(String(localized: "playlist.name"), text: $title)
                            .textInputAutocapitalization(.sentences)
                            .focused($isNaming)
                            .submitLabel(.done)
                    }
                    Section {
                        TextEditor(text: $about)
                            .frame(minHeight: 100)
                            .scrollContentBackground(.hidden)
                            .accessibilityLabel(String(localized: "playlist.description"))
                            .onChange(of: about) { _, text in
                                if text.count > longestText { about = String(text.prefix(longestText)) }
                            }
                    } header: {
                        Text(String(localized: "playlist.description"))
                    } footer: {
                        HStack {
                            Text(String(localized: "playlist.description.optional"))
                            Spacer()
                            if about.count > longestText * 8 / 10 { Text(verbatim: "\(about.count)/\(longestText)").monospacedDigit() }
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .playerRows()
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? String(localized: "playlist.edit") : String(localized: "playlist.new"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? String(localized: "common.save") : String(localized: "common.create"), action: save)
                        .disabled(name.isEmpty)
                }
            }
        }
        .onAppear { isNaming = !isEditing }
        // At half height the keyboard covers the text.
        .presentationDetents([.medium, .large])
        .playerSheet()
    }

    private func save() {
        let text = about.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(name, text.isEmpty ? nil : text)
        dismiss()
    }
}

#Preview {
    PlaylistFormSheet(mode: .create) { _, _ in }
}
