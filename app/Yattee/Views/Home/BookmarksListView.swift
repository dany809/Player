//
//  BookmarksListView.swift
//  Player
//
//  Every favorite.
//

import SwiftUI

struct BookmarksListView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    /// The last added first.
    @State private var songs: [Video] = []
    /// What fits the search, in the chosen order. Kept, because sorting takes a moment.
    @State private var shown: [Video] = []
    @State private var searchText = ""
    @AppStorage("songs.asCovers") private var asCovers = false
    @AppStorage("favorites.order") private var order = PlayerSongOrder.newest

    private var dataManager: DataManager? { appEnvironment?.dataManager }

    var body: some View {
        ScrollView {
            if !shown.isEmpty {
                VStack(spacing: 0) {
                    header
                    PlayerSongRows(
                        songs: shown, label: String(localized: "queue.source.bookmarks"), source: .library(id: QueueSource.favorites),
                        context: .bookmarks, asCovers: asCovers, removeTitle: String(localized: "home.bookmarks.remove")
                    ) { index in
                        dataManager?.removeBookmark(for: shown[index].id.videoID)
                    } wholeList: {
                        // One that was looked up plays with all the others around it.
                        order.sorted(songs)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .overlay { if shown.isEmpty { empty } }
        .background { PlayerPageBackground() }
        .navigationTitle(String(localized: "home.bookmarks.title"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $searchText, prompt: Text(String(localized: "bookmarks.search.placeholder")))
        .toolbar {
            if !songs.isEmpty {
                ToolbarItem(placement: .primaryAction) { PlayerListMenu(asCovers: $asCovers, order: $order) }
            }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .bookmarksDidChange)) { _ in load() }
        .onChange(of: searchText) { choose() }
        .onChange(of: order) { withAnimation(.snappy) { choose() } }
        .task {
            // The list reloads by itself when a length is found.
            if let dataManager { await PlayerSongLengths.fillIn(dataManager) }
        }
        .task { await LocalYouTubeKit.prepare(Array(shown.prefix(2)), using: appEnvironment) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                PlayerCoverStack(videos: Array(shown.prefix(3))).frame(width: 104, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Liked songs").font(.playerDisplay(.title3))
                    Text(shown.count == 1 ? "1 song" : "\(shown.count) songs").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { play(shuffled: false) } label: { Label("Play all", icon: "play.fill") }
                    .buttonStyle(PlayerPillStyle(isProminent: true))
                Button { play(shuffled: true) } label: { Label("Shuffle", icon: "shuffle") }
                    .buttonStyle(PlayerPillStyle())
            }
        }
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var empty: some View {
        if searchText.isEmpty {
            ContentUnavailableView(
                String(localized: "home.bookmarks.title"), icon: "heart", description: Text(String(localized: "home.bookmarks.empty"))
            )
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func play(shuffled: Bool) {
        appEnvironment?.play(
            shown, from: String(localized: "queue.source.bookmarks"), library: searchText.isEmpty ? QueueSource.favorites : "", shuffled: shuffled
        )
    }

    private func load() {
        songs = (dataManager?.bookmarks(limit: 10_000) ?? []).map { $0.toVideo() }
        choose()
    }

    private func choose() {
        let fitting = searchText.isEmpty ? songs : songs.filter {
            $0.title.localizedStandardContains(searchText) || $0.author.name.localizedStandardContains(searchText)
        }
        shown = order.sorted(fitting)
    }
}

#Preview {
    NavigationStack { BookmarksListView() }.appEnvironment(.preview)
}
