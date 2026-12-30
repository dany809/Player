//
//  PlayerSearchResults.swift
//  Player
//
//  What a search found on YouTube Music, in four tabs: songs, videos, artists
//  and albums.
//

#if os(iOS)
import SwiftUI

struct PlayerSearchResults<Songs: View>: View {
    let model: SearchViewModel
    let query: String
    let coverSide: CGFloat
    /// The list or grid of songs, as the view options have it.
    @ViewBuilder let songs: () -> Songs

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .playerPinned { PlayerSearchTabs(selected: model.musicKind) { model.show($0) } }
    }

    @ViewBuilder
    private var content: some View {
        if model.hasResults {
            ScrollView { results.padding(.bottom, 24) }
                .scrollDismissesKeyboard(.immediately)
                .accessibilityIdentifier("search.results")
                .id(model.musicKind)
        } else if model.isSearching {
            PlayerSearchLoading(query: query, kind: model.musicKind, coverSide: coverSide)
        } else if let error = model.errorMessage {
            ContentUnavailableView {
                Label("Couldn't search", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button(String(localized: "common.retry")) { Task { await model.search(query: query) } }
                    .buttonStyle(PlayerPillStyle(isCompact: true))
            }
        } else {
            ContentUnavailableView {
                Label(String(localized: "search.noResults.title"), systemImage: "magnifyingglass")
            } description: {
                Text(String(localized: "search.noResults.description"))
            }
            .accessibilityIdentifier("search.noResults")
        }
    }

    @ViewBuilder
    private var results: some View {
        switch model.musicKind {
        case .songs, .videos:
            if model.musicKind == .songs, let artist = model.topArtist {
                NavigationLink(value: NavigationDestination.artist(artist)) { PlayerArtistCard(artist: artist) }
                    .buttonStyle(PlayerPressStyle(scale: 0.98))
                    .padding(.horizontal, PlayerLayout.margin)
                    .padding(.top, 6)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            songs()
        case .artists:
            LazyVStack(spacing: 0) {
                ForEach(model.artists, id: \.id) { artist in
                    NavigationLink(value: NavigationDestination.artist(artist)) { PlayerArtistRow(artist: artist) }
                        .buttonStyle(PlayerPressStyle(scale: 0.98))
                        .onAppear { if artist.id == model.artists.last?.id { Task { await model.loadMore() } } }
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
            if model.isLoadingMore { waiting }
        case .albums:
            LazyVGrid(columns: PlayerAlbumTile.columns, spacing: 22) {
                ForEach(model.albums, id: \.id) { album in
                    NavigationLink(value: NavigationDestination.album(album)) { PlayerAlbumTile(album: album) }
                        .buttonStyle(PlayerPressStyle(scale: 0.97))
                        .onAppear { if album.id == model.albums.last?.id { Task { await model.loadMore() } } }
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.top, 6)
            if model.isLoadingMore { waiting }
        }
    }

    private var waiting: some View { ProgressView().frame(maxWidth: .infinity).padding() }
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
#endif
