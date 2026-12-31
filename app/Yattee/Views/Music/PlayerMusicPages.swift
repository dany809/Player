//
//  PlayerMusicPages.swift
//  Player
//
//  Pages about an artist or an album on YouTube Music, and what they share.
//

import SwiftUI

/// Something on YouTube Music that has a page of its own.
enum PlayerMusicPlace: Hashable, Sendable {
    /// Can come with no more than a name. The uploader's page stands in when
    /// there is nobody by that name.
    case artist(PlayerMusicArtist, uploader: String? = nil)
    case album(PlayerMusicAlbum)
    /// Every song of an artist.
    case songs(PlayerMusicLink, title: String)
    /// Every album or single of an artist.
    case albums(PlayerMusicLink, title: String)

    @ViewBuilder
    var page: some View {
        switch self {
        case .artist(let artist, let uploader): PlayerArtistPage(artist: artist, uploader: uploader)
        case .album(let album): PlayerAlbumPage(album: album)
        case .songs(let link, let title): PlayerAllSongsPage(link: link, title: title)
        case .albums(let link, let title): PlayerAllAlbumsPage(link: link, title: title)
        }
    }

    /// Lets an album's cover grow into its page.
    var transitionID: AnyHashable? {
        guard case .album(let album) = self else { return nil }
        return "album-" + album.id
    }
}

extension NavigationDestination {
    static func artist(_ artist: PlayerMusicArtist) -> NavigationDestination { .music(.artist(artist)) }
    static func album(_ album: PlayerMusicAlbum) -> NavigationDestination { .music(.album(album)) }
}

// MARK: - Playing

extension AppEnvironment {
    /// Opens the album that a song from YouTube Music is on.
    func showAlbum(of video: Video) async {
        let id = video.id.videoID
        guard let song = await PlayerMusic.details(of: [id])[id], let albumID = song.albumID else {
            toastManager.show(category: .playerStatus, title: "No album found", icon: "square.stack", iconColor: .secondary, autoDismissDelay: 3)
            return
        }
        if navigationCoordinator.isPlayerExpanded {
            navigationCoordinator.isPlayerCollapsing = true
            navigationCoordinator.isPlayerExpanded = false
        }
        navigationCoordinator.navigate(to: .album(PlayerMusicAlbum(
            id: albumID, title: song.album ?? "", artist: song.artist, artistID: song.artistID, pictures: song.pictures
        )))
    }

    /// Plays songs that belong together, from the first or from any of them.
    /// - Parameter library: The listener's own list that they are, as in `QueueSource.library`.
    func play(_ songs: [Video], from title: String, album: String? = nil, library: String? = nil, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        // What was on goes, so that it isn't put into a new order first.
        queueManager.clearQueue()
        // Repeating stays as it was chosen.
        if shuffled { playerService.state.queueMode = .shuffle }
        else if playerService.state.queueMode == .shuffle { playerService.state.queueMode = .normal }
        let source = library.map { QueueSource.library(id: $0) } ?? album.map { .playlist(playlistID: $0, continuation: nil) } ?? .manual
        queueManager.playFromList(
            videos: songs, index: shuffled ? Int.random(in: songs.indices) : 0, queueSource: source, sourceLabel: title
        )
    }
}

/// Play, and what else can be done with everything on a page.
struct PlayerPlayButtons<More: View>: View {
    var isBusy = false
    let play: (_ shuffled: Bool) -> Void
    @ViewBuilder let more: () -> More

    var body: some View {
        HStack(spacing: 12) {
            Button { play(false) } label: {
                // The label keeps its size while the songs are being fetched.
                Label("Play", icon: "play.fill").opacity(isBusy ? 0 : 1).overlay { if isBusy { ProgressView() } }
            }
            .buttonStyle(PlayerPillStyle(isProminent: true))
            Button { play(true) } label: { Label("Shuffle", icon: "shuffle") }
                .buttonStyle(PlayerRoundStyle())
            more()
        }
        .disabled(isBusy)
    }
}

/// A name over a row of things, which can lead to all of them.
struct PlayerSectionTitle: View {
    let title: String
    var all: PlayerMusicPlace?

    var body: some View {
        Group {
            if let all {
                NavigationLink(value: NavigationDestination.music(all)) {
                    HStack(spacing: 6) {
                        Text(title).font(.playerDisplay(.headline))
                        Image(icon: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text(title).font(.playerDisplay(.headline))
            }
        }
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 32)
        .padding(.bottom, 12)
    }
}

/// Things side by side, that scroll from edge to edge.
struct PlayerShelf<Content: View>: View {
    var spacing: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing, content: content)
                .padding(.horizontal, PlayerLayout.margin)
                // Room for the shadows.
                .padding(.vertical, 6)
        }
        .scrollClipDisabled()
    }
}

/// A row for a song in a list that plays as a whole.
struct PlayerListedSong: View {
    let song: Video
    let songs: [Video]
    let label: String

    var body: some View {
        VideoRowView(video: song, style: .regular)
            .tappableVideo(
                song, queueSource: .manual, sourceLabel: label, videoList: songs,
                videoIndex: songs.firstIndex { $0.id == song.id } ?? 0, favoritePlacement: .row
            )
            .videoSwipeActions(video: song)
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.vertical, 7)
    }
}

/// Says why a page stays empty, with a way to try again.
struct PlayerPageProblem: View {
    var title: LocalizedStringKey = "Couldn't load"
    let text: String
    let retry: () -> Void
    @Environment(\.appEnvironment) private var appEnvironment

    private var isOffline: Bool { appEnvironment?.connectivityMonitor.isOnline == false }

    var body: some View {
        ContentUnavailableView {
            Label(isOffline ? "You're offline" : title, icon: isOffline ? "wifi.slash" : "exclamationmark.triangle")
        } description: {
            Text(isOffline ? String(localized: "This page loads as soon as there is a connection.") : text)
        } actions: {
            Button(String(localized: "common.retry"), action: retry).buttonStyle(PlayerPillStyle(isCompact: true))
        }
        // By itself, once the connection is back.
        .onChange(of: isOffline) { _, offline in if !offline { retry() } }
    }
}

extension View {
    /// The page's own name in the bar, once the big one has scrolled away.
    /// - Parameter isOverPicture: Until then the bar leaves the picture under it alone.
    func playerPageTitle(_ title: String, after height: CGFloat, isOverPicture: Bool = false) -> some View {
        modifier(PlayerPageTitle(title: title, height: height, isOverPicture: isOverPicture))
    }

    @ViewBuilder
    fileprivate func bareTop(_ isBare: Bool) -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden(isBare, for: .top)
        } else {
            toolbarBackgroundVisibility(isBare ? .hidden : .automatic, for: .navigationBar)
        }
    }
}

private struct PlayerPageTitle: ViewModifier {
    let title: String
    let height: CGFloat
    let isOverPicture: Bool
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > height } action: { _, passed in
                withAnimation(.easeOut(duration: 0.2)) { isShown = passed }
            }
            .bareTop(isOverPicture && !isShown)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    PlayerName(title).font(.playerDisplay(.subheadline)).lineLimit(1).opacity(isShown ? 1 : 0)
                }
            }
    }
}

// MARK: - All of them

/// Every song of an artist. YouTube Music sends a hundred at a time.
struct PlayerAllSongsPage: View {
    let link: PlayerMusicLink
    let title: String
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var songs: [Video] = []
    @State private var more: String?
    @State private var problem: String?
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if !songs.isEmpty {
                    PlayerPlayButtons { appEnvironment?.play(songs, from: title, shuffled: $0) } more: { EmptyView() }
                        .padding(.horizontal, PlayerLayout.margin)
                        .padding(.vertical, 10)
                    ForEach(songs) { song in
                        PlayerListedSong(song: song, songs: songs, label: title)
                            .onAppear { if song.id == songs.last?.id, more != nil { Task { await load() } } }
                    }
                    if isLoading { ProgressView().padding() }
                } else if let problem {
                    PlayerPageProblem(text: problem) { Task { await load() } }.padding(.top, 60)
                } else {
                    ForEach(0..<10, id: \.self) { PlayerWaitingRow(index: $0).padding(.vertical, 7) }
                        .padding(.horizontal, PlayerLayout.margin)
                }
            }
            .padding(.bottom, 24)
        }
        .background { PlayerPageBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if songs.isEmpty { await load() } }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        problem = nil
        do {
            let part = try await PlayerMusic.songs(link, after: more)
            let known = Set(songs.map(\.id))
            songs += part.songs.filter { !known.contains($0.id) }
            more = part.more
        } catch {
            if songs.isEmpty, !Task.isCancelled { problem = error.localizedDescription }
            more = nil
        }
    }
}

struct PlayerAllAlbumsPage: View {
    let link: PlayerMusicLink
    let title: String
    @State private var albums: [PlayerMusicAlbum] = []
    @State private var problem: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: PlayerAlbumTile.columns, spacing: 22) {
                if albums.isEmpty, problem == nil {
                    ForEach(0..<6, id: \.self) { _ in PlayerWaitingTile() }
                }
                ForEach(albums, id: \.id) { album in
                    NavigationLink(value: NavigationDestination.album(album)) { PlayerAlbumTile(album: album, showsArtist: false) }
                        .buttonStyle(PlayerPressStyle(scale: 0.97))
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.vertical, 12)
            if let problem {
                PlayerPageProblem(text: problem) { Task { await load() } }.padding(.top, 60)
            }
        }
        .background { PlayerPageBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if albums.isEmpty { await load() } }
    }

    private func load() async {
        problem = nil
        do { albums = try await PlayerMusic.albums(link) } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
}
