//
//  PlaylistSelectorSheet.swift
//  Player
//
//  Which playlist a song goes into.
//

import SwiftUI

struct PlaylistSelectorSheet: View {
    let video: Video
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var playlists: [LocalPlaylist] = []
    @State private var isNaming = false
    @State private var addedTo: UUID?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Button { isNaming = true } label: {
                        HStack(spacing: 14) {
                            Image(icon: "plus")
                                .font(.system(size: 20, weight: .medium))
                                .frame(width: 52, height: 52)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(String(localized: "playlist.new")).font(.callout.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    ForEach(playlists) { row($0) }
                }
                .buttonStyle(.plain)
                .playerRows()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(String(localized: "playlist.addTo"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { sheetCloseToolbarItem { dismiss() } }
            .sheet(isPresented: $isNaming) {
                PlaylistFormSheet(mode: .create) { title, about in
                    guard let playlist = appEnvironment?.dataManager.createPlaylist(title: title, description: about) else { return }
                    playlists.insert(playlist, at: 0)
                    add(to: playlist)
                }
            }
            .onAppear { playlists = appEnvironment?.dataManager.playlists() ?? [] }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ playlist: LocalPlaylist) -> some View {
        let isIn = addedTo == playlist.id || playlist.contains(videoID: video.id.videoID)
        return Button { add(to: playlist) } label: {
            HStack(spacing: 8) {
                PlaylistRowView(playlist: playlist, opens: false)
                Image(icon: isIn ? "checkmark" : "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isIn ? .primary : .secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28)
            }
            .contentShape(Rectangle())
        }
        .disabled(isIn)
        .accessibilityValue(isIn ? Text("Already in it") : Text(""))
    }

    private func add(to playlist: LocalPlaylist) {
        // Shows the check mark, then goes away. A second tap in between does nothing.
        guard addedTo == nil else { return }
        appEnvironment?.dataManager.addToPlaylist(video, playlist: playlist)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.snappy) { addedTo = playlist.id }
        Task {
            try? await Task.sleep(for: .milliseconds(550))
            dismiss()
        }
    }
}
