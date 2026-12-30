//
//  AdvancedSettingsView.swift
//  Player
//

import SwiftUI

struct AdvancedSettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var showsSearchKey = false
    @State private var hasSearchKey = PlayerDirectCatalog.hasKey
    @State private var saved: Int64?
    @State private var asksToClear = false

    var body: some View {
        SettingsFormContainer {
            Group {
                Section {
                    Button { showsSearchKey = true } label: {
                        LabeledContent {
                            Text(hasSearchKey ? "Added" : "Not set")
                        } label: {
                            Label { Text("Backup search key").foregroundStyle(.primary) } icon: { Image("icon.key").foregroundStyle(.tint) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.row.searchKey")
                } footer: {
                    Text("Search works without one. If YouTube Music ever stops answering, a free key from Google lets the search go on.")
                }
                Section {
                    LabeledContent {
                        if let saved { Text(saved, format: .byteCount(style: .file)) } else { ProgressView().controlSize(.small) }
                    } label: {
                        Label("Saved pictures and files", image: "icon.storage")
                    }
                    Button("Clear them", role: .destructive) { asksToClear = true }.disabled(saved == nil)
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Covers and lyrics load again when they are needed. Favorites, playlists and history stay.")
                }
                Section {
                    NavigationLink { ProblemReportView() } label: { Label("Report a problem", image: "icon.problem") }
                } header: {
                    Text("When something goes wrong")
                } footer: {
                    Text("Shows if the app crashed, and lets you share what happened.")
                }
            }
            .listRowBackground(Color.playerCard)
        }
        .navigationTitle(String(localized: "settings.advanced.title"))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(PlayerSearchKeyPrompt(isPresented: $showsSearchKey) { hasSearchKey = PlayerDirectCatalog.hasKey })
        .confirmationDialog("Clear saved pictures and files?", isPresented: $asksToClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { Task { await clear() } }
        }
        .task { saved = await PlayerStorage.size() }
    }

    private func clear() async {
        ImageLoadingService.shared.clearCache()
        URLCache.shared.removeAllCachedResponses()
        await PlayerStorage.clear()
        withAnimation { saved = nil }
        saved = await PlayerStorage.size()
        appEnvironment?.toastManager.showSuccess(String(localized: "Cleared"))
    }
}

/// What the app keeps for speed only.
enum PlayerStorage {
    private nonisolated static var folders: [URL] {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask) + [FileManager.default.temporaryDirectory]
    }

    @concurrent static func size() async -> Int64 {
        var total: Int64 = 0
        for folder in folders {
            guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { continue }
            while let file = files.nextObject() as? URL {
                total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
            }
        }
        return total
    }

    @concurrent static func clear() async {
        for folder in folders {
            for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            // The log of what went wrong is not for speed.
            where item.lastPathComponent != "Logs" { try? FileManager.default.removeItem(at: item) }
        }
    }
}

#Preview {
    NavigationStack { AdvancedSettingsView() }.appEnvironment(.preview)
}
