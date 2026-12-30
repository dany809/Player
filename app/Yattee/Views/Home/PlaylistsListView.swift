//
//  PlaylistsListView.swift
//  Player
//
//  Every playlist, the one that changed last first.
//

import SwiftUI

struct PlaylistsListView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var playlists: [LocalPlaylist] = []
    @State private var searchText = ""
    @State private var isAdding = false
    @State private var editing: LocalPlaylist?
    @State private var deleting: LocalPlaylist?

    private var dataManager: DataManager? { appEnvironment?.dataManager }

    private var shown: [LocalPlaylist] {
        searchText.isEmpty ? playlists : playlists.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(shown) { row($0) }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .overlay { if shown.isEmpty { empty } }
        .background { PlayerPageBackground() }
        .navigationTitle(String(localized: "home.playlists.title"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $searchText)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { isAdding = true } label: { Label(String(localized: "home.playlists.new"), systemImage: "plus") }
                    .tint(.primary)
            }
        }
        .sheet(isPresented: $isAdding) {
            PlaylistFormSheet(mode: .create) { title, description in
                _ = dataManager?.createPlaylist(title: title, description: description)
            }
        }
        .sheet(item: $editing) { playlist in
            PlaylistFormSheet(mode: .edit(playlist)) { title, description in
                dataManager?.updatePlaylist(playlist, title: title, description: description)
            }
        }
        .confirmationDialog(
            deleting.map { String(localized: "playlist.delete.confirm.named \($0.title)") } ?? "",
            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, titleVisibility: .visible, presenting: deleting
        ) { playlist in
            Button(String(localized: "common.delete"), role: .destructive) {
                // Off the page before it is gone: a deleted playlist can't be read.
                playlists.removeAll { $0.id == playlist.id }
                dataManager?.deletePlaylist(playlist)
            }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .playlistsDidChange)) { _ in load() }
    }

    private func row(_ playlist: LocalPlaylist) -> some View {
        NavigationLink(value: NavigationDestination.playlist(.local(playlist.id, title: playlist.title))) {
            PlaylistRowView(playlist: playlist)
                .padding(.horizontal, PlayerLayout.margin)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.98))
        .contextMenu {
            Button { play(playlist, shuffled: false) } label: { Label(String(localized: "playlist.play"), systemImage: "play.fill") }
            Button { play(playlist, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
            Divider()
            Button { editing = playlist } label: { Label(String(localized: "playlist.edit"), systemImage: "pencil") }
            Button(role: .destructive) { deleting = playlist } label: { Label(String(localized: "playlist.delete"), systemImage: "trash") }
        }
    }

    @ViewBuilder
    private var empty: some View {
        if searchText.isEmpty {
            ContentUnavailableView {
                Label(String(localized: "home.playlists.title"), systemImage: "music.note.list")
            } description: {
                Text(String(localized: "home.empty.description"))
            } actions: {
                Button { isAdding = true } label: { Label(String(localized: "home.playlists.new"), systemImage: "plus") }
                    .buttonStyle(PlayerPillStyle(isProminent: true, isCompact: true))
            }
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func load() { playlists = dataManager?.playlists() ?? [] }

    private func play(_ playlist: LocalPlaylist, shuffled: Bool) {
        appEnvironment?.play(playlist.sortedItems.map { $0.toVideo() }, from: playlist.title, shuffled: shuffled)
    }
}
