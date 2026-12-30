//
//  PlayerArtistPage.swift
//  Player
//
//  An artist: the picture, the songs that are played most, albums, singles,
//  videos and who else to listen to.
//

#if os(iOS)
import NukeUI
import SwiftUI

struct PlayerArtistPage: View {
    /// Can come with no more than a name, from a song that plays.
    let artist: PlayerMusicArtist
    var uploader: String?
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var loaded: PlayerMusic.Artist?
    @State private var isMissing = false
    @State private var problem: String?
    @State private var palette: PlayerPalette?
    /// Every song, for Play and Shuffle.
    @State private var allSongs: [Video] = []
    @State private var isFetching = false

    private nonisolated static let height: CGFloat = 400

    private var shown: PlayerMusicArtist { loaded?.page.artist ?? artist }
    private var label: String { "Top songs · " + shown.name }

    var body: some View {
        if isMissing {
            // No page for this name. The search still finds songs.
            SearchView(initialQuery: artist.name)
        } else {
            page
        }
    }

    private var page: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                if let loaded {
                    shelves(loaded)
                } else if let problem {
                    PlayerPageProblem(text: problem) { Task { await load() } }
                } else {
                    waiting
                }
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top)
        .background { PlayerPageBackground() }
        .playerPageTitle(shown.name, after: Self.height - 70, isOverPicture: true)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if shown.id.hasPrefix("UC"), let link = URL(string: "https://music.youtube.com/channel/" + shown.id) {
                    PlayerShareLink(PlayerShared(link: link, name: shown.name, pictures: PlayerMusicPicture.covers(shown.pictures).map(\.url))) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .tint(.primary)
                }
            }
        }
        .environment(\.playerPalette, palette)
        .task { await load() }
        .task(id: shown.pictures) {
            guard palette == nil, let picture = shown.pictures.max(by: { $0.width < $1.width }) else { return }
            palette = await PlayerAmbience.shared.palette(of: [picture.url], id: "artist-" + shown.id)
        }
    }

    // MARK: - The picture

    private var hero: some View {
        Color.primary.opacity(0.05)
            .overlay {
                FallbackLazyImage(urls: heroURLs) { state in
                    ZStack {
                        if let image = state.image {
                            image.resizable().scaledToFill().transition(.opacity)
                        } else if loaded != nil, !state.isLoading {
                            Image(systemName: "person.fill").font(.system(size: 90)).foregroundStyle(.quaternary)
                        }
                    }
                    .animation(.easeOut(duration: 0.35), value: state.image != nil)
                }
            }
            .frame(height: Self.height)
            .clipped()
            // Melts into the light of the page.
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5), .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            // Pulled down, the picture grows.
            .visualEffect { content, geometry in
                let pull = max(0, geometry.frame(in: .scrollView).minY)
                return content.scaleEffect(1 + pull / Self.height, anchor: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    PlayerName(shown.name)
                        .font(.system(size: 42, weight: .heavy).width(.expanded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.45)
                        .shadow(color: .black.opacity(0.35), radius: 12)
                        .accessibilityAddTraits(.isHeader)
                    if !shown.detail.isEmpty {
                        Text(shown.detail).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, PlayerLayout.margin)
                .padding(.bottom, 10)
            }
    }

    /// The page's own picture, which is much wider than a phone. Google cuts it
    /// to the shape that is asked for, around the face.
    private var heroURLs: [URL] {
        guard loaded != nil, let picture = shown.pictures.max(by: { $0.width < $1.width }) else { return [] }
        return [picture.cut(1290, 1200), picture.url].compactMap { $0 }
    }

    // MARK: - What there is

    @ViewBuilder
    private func shelves(_ artist: PlayerMusic.Artist) -> some View {
        let page = artist.page, name = page.artist.name
        if !artist.songs.isEmpty {
            PlayerPlayButtons(isBusy: isFetching) { shuffled in Task { await play(shuffled: shuffled) } } more: { EmptyView() }
                .padding(.horizontal, PlayerLayout.margin)
                .padding(.top, 14)
            PlayerSectionTitle(title: "Top songs", all: page.allSongs.map { .songs($0, title: "Songs · " + name) })
            ForEach(artist.songs) { song in
                PlayerListedSong(song: song, songs: allSongs.contains { $0.id == song.id } ? allSongs : artist.songs, label: label)
            }
        }
        albums(page.albums, "Albums", all: page.allAlbums, of: name)
        albums(page.singles, "Singles & EPs", all: page.allSingles, of: name)
        if !artist.videos.isEmpty {
            PlayerSectionTitle(title: "Videos")
            PlayerShelf {
                ForEach(Array(artist.videos.enumerated()), id: \.element.id) { index, video in
                    PlayerVideoTile(video: video)
                        .tappableVideo(video, queueSource: .manual, sourceLabel: "Videos · " + name, videoList: artist.videos, videoIndex: index)
                }
            }
        }
        if !page.similar.isEmpty {
            PlayerSectionTitle(title: "Fans also like")
            PlayerShelf(spacing: 18) {
                ForEach(page.similar, id: \.id) { other in
                    NavigationLink(value: NavigationDestination.artist(other)) {
                        VStack(spacing: 10) {
                            PlayerArtistPicture(pictures: other.pictures, side: 116)
                            PlayerName(other.name, isCentered: true).font(.footnote.weight(.medium)).lineLimit(2)
                        }
                        .frame(width: 116)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlayerPressStyle())
                    .accessibilityIdentifier("artist.similar")
                }
            }
        }
    }

    @ViewBuilder
    private func albums(_ albums: [PlayerMusicAlbum], _ title: String, all: PlayerMusicLink?, of name: String) -> some View {
        if !albums.isEmpty {
            PlayerSectionTitle(title: title, all: all.map { .albums($0, title: title + " · " + name) })
            PlayerShelf {
                ForEach(albums, id: \.id) { album in
                    NavigationLink(value: NavigationDestination.album(album)) {
                        PlayerAlbumTile(album: album, showsArtist: false).frame(width: 158)
                    }
                    .buttonStyle(PlayerPressStyle(scale: 0.97))
                }
            }
        }
    }

    private var waiting: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { PlayerWaitingRow(index: $0).padding(.vertical, 7) }
        }
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading \(artist.name)")
    }

    // MARK: - Loading and playing

    private func load() async {
        guard loaded == nil else { return }
        problem = nil
        do {
            let page = try await PlayerMusic.page(of: artist, uploader: uploader)
            withAnimation(.easeOut(duration: 0.25)) { loaded = page }
            async let ready: Void = LocalYouTubeKit.prepare(Array(page.songs.prefix(2)), using: appEnvironment)
            // Play starts sooner when the list is there already.
            if !LocalYouTubeKit.isMetered { await fetchAll(page) }
            await ready
        } catch PlayerMusicError.noPage {
            isMissing = true
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    private func fetchAll(_ artist: PlayerMusic.Artist) async {
        guard allSongs.isEmpty, let link = artist.page.allSongs, let songs = try? await PlayerMusic.songs(link).songs else { return }
        allSongs = songs
    }

    private func play(shuffled: Bool) async {
        guard let loaded, !isFetching else { return }
        if allSongs.isEmpty {
            isFetching = true
            await fetchAll(loaded)
            isFetching = false
        }
        appEnvironment?.play(allSongs.isEmpty ? loaded.songs : allSongs, from: label, shuffled: shuffled)
    }
}

/// A music video, as wide as it is filmed.
struct PlayerVideoTile: View {
    let video: Video

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VideoThumbnailView(url: video.thumbnailURLsByQuality.first, fallbackURLs: Array(video.thumbnailURLsByQuality.dropFirst()), cornerRadius: 12)
                .frame(width: 244, height: 137)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .playerEdge(RoundedRectangle(cornerRadius: 12, style: .continuous), strength: 0.4)
                .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
            PlayerName(video.songTitle(using: nil)).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .frame(width: 244, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("artist.video")
    }
}
#endif
