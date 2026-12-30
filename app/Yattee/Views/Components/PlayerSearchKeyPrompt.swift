//
//  PlayerSearchKeyPrompt.swift
//  Player
//
//  Asks for the YouTube API key that searches every song. Opened from Search
//  while there is none, and from Settings.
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
            .alert("YouTube search API key", isPresented: $isPresented) {
                SecureField("Paste your key", text: $key)
                Button("Save", action: save)
                if PlayerDirectCatalog.hasKey {
                    Button("Remove key", role: .destructive) { store("") }
                }
                Button("Cancel", role: .cancel) { key = "" }
            } message: {
                Text("A free YouTube Data API v3 key searches every song. Without one, search finds your own songs and YouTube links. It stays on this iPhone.")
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
