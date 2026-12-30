//
//  PlayerSearchKeyPrompt.swift
//  Player
//
//  Asks for a YouTube API key, which searches when YouTube Music doesn't answer.
//

#if os(iOS)
import SwiftUI

struct PlayerSearchKeyPrompt: ViewModifier {
    @Binding var isPresented: Bool
    var onChange: () -> Void = {}
    @State private var key = ""
    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .alert("Backup search key", isPresented: $isPresented) {
                SecureField("Paste your key", text: $key)
                Button("Save", action: save)
                if PlayerDirectCatalog.hasKey {
                    Button("Remove key", role: .destructive) { store("") }
                }
                Button("Cancel", role: .cancel) { key = "" }
            } message: {
                Text("Search works without a key. With a free YouTube Data API v3 key, it still finds songs when YouTube Music doesn't answer. The key stays on this iPhone.")
            }
            .alert("Could not save the key", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
    }

    private func save() {
        // Saving an empty field would remove the key, which has its own button.
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store(key)
    }

    private func store(_ value: String) {
        key = ""
        if PlayerDirectCatalog.saveKey(value) { onChange() } else { failed = true }
    }
}
#endif
