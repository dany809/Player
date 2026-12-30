//
//  PlayerSearchResults.swift
//  Player
//
//  What a search found on YouTube Music, in four tabs: songs, videos, artists
//  and albums.
//

#if os(iOS)
import NukeUI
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

// MARK: - Artists and albums

struct PlayerArtistPicture: View {
    let pictures: [PlayerMusicPicture]
    let side: CGFloat

    var body: some View {
        Color.primary.opacity(0.08)
            .overlay {
                FallbackLazyImage(urls: urls) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.fill").font(.system(size: side * 0.38)).foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .playerEdge(Circle(), strength: 0.6)
            .accessibilityHidden(true)
    }

    private var urls: [URL] {
        guard let picture = pictures.max(by: { $0.width < $1.width }) else { return [] }
        return [picture.sized(side > 80 ? 544 : 226), picture.url].compactMap { $0 }
    }
}

struct PlayerArtistRow: View {
    let artist: PlayerMusicArtist

    var body: some View {
        HStack(spacing: 14) {
            PlayerArtistPicture(pictures: artist.pictures, side: 60)
            VStack(alignment: .leading, spacing: 3) {
                PlayerName(artist.name).font(.callout.weight(.medium)).lineLimit(1)
                Text(artist.detail.isEmpty ? "Artist" : artist.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("artist.row")
    }
}

/// The artist that was searched for, above the songs.
struct PlayerArtistCard: View {
    let artist: PlayerMusicArtist

    var body: some View {
        HStack(spacing: 16) {
            PlayerArtistPicture(pictures: artist.pictures, side: 72)
            VStack(alignment: .leading, spacing: 4) {
                PlayerName(artist.name).font(.playerDisplay(.title3)).lineLimit(1).minimumScaleFactor(0.7)
                Text(artist.detail.isEmpty ? "Artist" : "Artist · " + artist.detail)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color.playerCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .playerEdge(RoundedRectangle(cornerRadius: 20, style: .continuous), strength: 0.5)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search.topArtist")
    }
}

struct PlayerAlbumTile: View {
    let album: PlayerMusicAlbum
    /// On the artist's own page the name would say nothing new.
    var showsArtist = true

    @MainActor static var columns: [GridItem] { [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PlayerArtwork(urls: album.coverURLs, cornerRadius: 12)
                .aspectRatio(1, contentMode: .fit)
                .zoomTransitionSource(id: AnyHashable("album-" + album.id))
                .playerEdge(RoundedRectangle(cornerRadius: 12, style: .continuous), strength: 0.4)
                .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
            VStack(alignment: .leading, spacing: 2) {
                PlayerName(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                PlayerName(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("album.tile")
    }

    private var detail: String {
        let kind = album.kind == "Album" ? "" : album.kind
        let parts = showsArtist ? [album.artist, kind.isEmpty ? album.year : kind] : [kind, album.year]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension PlayerMusicAlbum {
    /// The sharpest first.
    var coverURLs: [URL] { PlayerMusicPicture.covers(pictures).sorted { $0.quality > $1.quality }.map(\.url) }
}
#endif
