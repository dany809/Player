//
//  PlayerSearchResults.swift
//  Player
//
//  What a search found on YouTube Music, in four tabs: songs, videos, artists
//  and albums.
//

import SwiftUI

struct PlayerSearchResults: View {
    let model: SearchViewModel
    let asCovers: Bool

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .playerPinned { PlayerSearchTabs(selected: model.kind) { model.show($0) } }
    }

    @ViewBuilder
    private var content: some View {
        if model.hasResults {
            ScrollView {
                VStack(spacing: 0) {
                    if model.showsOwnOnly { PlayerOwnSongsNote { model.tryAgain() } }
                    results
                    if model.isLoadingMore { ProgressView().frame(maxWidth: .infinity).padding() }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("search.results")
            .id(model.kind)
        } else if model.isSearching {
            PlayerSearchLoading(query: model.query, kind: model.kind)
        } else if let problem = model.problem {
            PlayerPageProblem(title: "Couldn't search", text: problem) { model.tryAgain() }
        } else {
            ContentUnavailableView(
                String(localized: "search.noResults.title"), icon: "magnifyingglass",
                description: Text(String(localized: "search.noResults.description"))
            )
            .accessibilityIdentifier("search.noResults")
        }
    }

    @ViewBuilder
    private var results: some View {
        switch model.kind {
        case .songs, .videos:
            if model.kind == .songs, let artist = model.topArtist {
                NavigationLink(value: NavigationDestination.artist(artist)) { PlayerArtistCard(artist: artist) }
                    .buttonStyle(PlayerPressStyle(scale: 0.98))
                    .padding(.horizontal, PlayerLayout.margin)
                    .padding(.top, 6)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            PlayerSongRows(
                songs: model.songs, label: String(localized: "queue.source.search \(model.query)"),
                source: .search(query: model.query, continuation: nil), asCovers: asCovers, reachesEnd: loadMore
            )
        case .artists:
            LazyVStack(spacing: 0) {
                ForEach(model.artists, id: \.id) { artist in
                    NavigationLink(value: NavigationDestination.artist(artist)) { PlayerArtistRow(artist: artist) }
                        .buttonStyle(PlayerPressStyle(scale: 0.98))
                        .onAppear { if artist.id == model.artists.last?.id { loadMore() } }
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
        case .albums:
            LazyVGrid(columns: PlayerAlbumTile.columns, spacing: 22) {
                ForEach(model.albums, id: \.id) { album in
                    NavigationLink(value: NavigationDestination.album(album)) { PlayerAlbumTile(album: album) }
                        .buttonStyle(PlayerPressStyle(scale: 0.97))
                        .onAppear { if album.id == model.albums.last?.id { loadMore() } }
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.top, 6)
        }
    }

    private func loadMore() { Task { await model.loadMore() } }
}

/// Above the results when nothing but the songs on this iPhone could be searched.
private struct PlayerOwnSongsNote: View {
    let retry: () -> Void
    @Environment(\.appEnvironment) private var appEnvironment

    private var isOffline: Bool { appEnvironment?.connectivityMonitor.isOnline == false }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 14) {
            Image(icon: isOffline ? "wifi.slash" : "exclamationmark.triangle").font(.title3).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(isOffline
                ? "You're offline. These are songs you saved or played before."
                : "YouTube Music doesn't answer. These are songs you saved or played before.")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: retry) {
                Image(icon: "arrow.clockwise").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())
            .accessibilityLabel(String(localized: "common.retry"))
        }
        .padding(.leading, 16)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.08), in: shape)
        .playerEdge(shape, strength: 0.5)
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 6)
        .padding(.bottom, 8)
        // By itself, once the connection is back.
        .onChange(of: isOffline) { _, offline in if !offline { retry() } }
    }
}

// MARK: - Tabs

struct PlayerSearchTabs: View {
    let selected: PlayerMusic.Kind
    let choose: (PlayerMusic.Kind) -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = PlayerAccent(PlayerAmbience.shared.palette, colorScheme)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PlayerMusic.Kind.allCases, id: \.self) { kind in
                    let isOn = kind == selected
                    Button {
                        guard !isOn else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        choose(kind)
                    } label: {
                        Text(kind.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isOn ? AnyShapeStyle(accent.ink) : AnyShapeStyle(.primary))
                            .padding(.horizontal, 17)
                            .frame(minHeight: 38)
                            .background(isOn ? AnyShapeStyle(accent.fill) : AnyShapeStyle(Color.primary.opacity(0.10)), in: Capsule())
                            .playerEdge(Capsule(), strength: isOn ? 1.4 : 0.6)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PlayerPressStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("search.tab.\(kind.rawValue)")
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .padding(.vertical, 8)
        .animation(.easeOut(duration: 0.2), value: selected)
    }
}

extension PlayerMusicCatalog.Kind {
    var name: String {
        switch self {
        case .songs: "Songs"
        case .videos: "Videos"
        case .artists: "Artists"
        case .albums: "Albums"
        }
    }
}

extension View {
    /// Keeps something at the top while the page scrolls under it.
    @ViewBuilder
    func playerPinned(@ViewBuilder _ bar: () -> some View) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .top, spacing: 0) { bar().background(.ultraThinMaterial) }
        }
    }
}
