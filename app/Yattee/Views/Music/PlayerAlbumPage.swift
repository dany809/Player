//
//  PlayerAlbumPage.swift
//  Player
//
//  An album: its cover, which lights the page, and its songs in their order.
//

#if os(iOS)
import SwiftUI

struct PlayerAlbumPage: View {
    let album: PlayerMusicAlbum
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.colorScheme) private var colorScheme
    @State private var loaded: PlayerMusic.Album?
    @State private var problem: String?
    @State private var palette: PlayerPalette?
    @State private var isSaved = false

    private static let side: CGFloat = 264

    private var shown: PlayerMusicAlbum { loaded?.page.album ?? album }
    private var songs: [Video] { loaded?.songs ?? [] }
    /// The cover that one tapped stays, so that nothing changes when the page arrives.
    private var covers: [URL] { album.coverURLs.isEmpty ? shown.coverURLs : album.coverURLs }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                if let loaded {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(loaded.songs.enumerated()), id: \.offset) { index, song in row(song, at: index) }
                    }
                    .padding(.top, 14)
                } else if let problem {
                    PlayerPageProblem(text: problem) { Task { await load() } }.padding(.top, 30)
                } else {
                    VStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { PlayerWaitingRow(index: $0, side: 22).padding(.vertical, 9) }
                    }
                    .padding(.horizontal, PlayerLayout.margin)
                    .padding(.top, 20)
                }
            }
            .padding(.bottom, 32)
        }
        .background { PlayerPageBackground() }
        .playerPageTitle(shown.title, after: Self.side + 40)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let list = loaded?.page.listID, let link = URL(string: "https://music.youtube.com/playlist?list=" + list) {
                    let name = shown.artist.isEmpty ? shown.title : "\(shown.title) – \(shown.artist)"
                    PlayerShareLink(PlayerShared(link: link, name: name, pictures: covers)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .tint(.primary)
                }
            }
        }
        .environment(\.playerPalette, palette)
        .task(id: covers) {
            if palette == nil, !covers.isEmpty { palette = await PlayerAmbience.shared.palette(of: covers, id: album.id) }
        }
        .task { if loaded == nil { await load() } }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 18) {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            PlayerArtwork(urls: covers, cornerRadius: 16)
                .frame(width: Self.side, height: Self.side)
                .playerEdge(shape, strength: 0.5)
                .shadow(color: (palette?.main.color(luminance: 0.2) ?? .clear).opacity(0.7), radius: 36, y: 10)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                PlayerName(shown.title, isCentered: true)
                    .font(.playerDisplay(.title2))
                    .lineLimit(3)
                    .accessibilityAddTraits(.isHeader)
                if !shown.artist.isEmpty { artistName }
                Text(details).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, PlayerLayout.margin)
            PlayerPlayButtons { appEnvironment?.play(songs, from: shown.title, shuffled: $0) } more: {
                Button(action: save) { Label(isSaved ? "Saved" : "Save as Playlist", systemImage: isSaved ? "checkmark" : "plus") }
                    .buttonStyle(PlayerRoundStyle())
                    .contentTransition(.symbolEffect(.replace))
                    .disabled(isSaved)
            }
            .disabled(songs.isEmpty)
            .opacity(songs.isEmpty ? 0.5 : 1)
            .padding(.horizontal, PlayerLayout.margin)
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private var artistName: some View {
        let name = PlayerName(shown.artist, isCentered: true).font(.body.weight(.medium)).lineLimit(2)
        if shown.artist == "Various Artists" {
            name.foregroundStyle(.secondary)
        } else {
            NavigationLink(value: NavigationDestination.artist(PlayerMusicArtist(id: shown.artistID ?? "", name: shown.artist))) {
                name.foregroundStyle(PlayerAccent(palette ?? PlayerAmbience.shared.palette, colorScheme).link).contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle())
            .accessibilityIdentifier("album.artist")
        }
    }

    /// "Album · 2001 · 14 songs · 1 hr, 1 min"
    private var details: String {
        var parts = [shown.kind, shown.year]
        if !songs.isEmpty {
            parts.append(songs.count == 1 ? "1 song" : "\(songs.count) songs")
            let length = Duration.seconds(songs.reduce(0) { $0 + $1.duration })
            parts.append(length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Songs

    private func row(_ song: Video, at index: Int) -> some View {
        PlayerTrackRow(number: index + 1, song: song, showsArtist: song.author.name != shown.artist)
            .tappableVideo(
                song, queueSource: .manual, sourceLabel: shown.title, videoList: songs, videoIndex: index, favoritePlacement: .row
            )
            .videoSwipeActions(video: song)
            .padding(.leading, PlayerLayout.margin - 4)
            .padding(.trailing, PlayerLayout.margin)
    }

    private func load() async {
        problem = nil
        do {
            let page = try await PlayerMusic.page(of: album)
            withAnimation(.easeOut(duration: 0.2)) { loaded = page }
            await LocalYouTubeKit.prepare(Array(page.songs.prefix(2)), using: appEnvironment)
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    private func save() {
        guard let appEnvironment, !songs.isEmpty else { return }
        appEnvironment.dataManager.importPlaylist(Playlist(
            id: PlaylistID(source: nil, playlistID: shown.id), title: shown.title, videoCount: songs.count, videos: songs
        ))
        withAnimation { isSaved = true }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        appEnvironment.toastManager.showSuccess("Saved to Playlists", subtitle: shown.title)
    }
}

/// A song of an album: its place in it instead of the cover, which is above.
private struct PlayerTrackRow: View {
    let number: Int
    let song: Video
    let showsArtist: Bool
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        let state = appEnvironment?.playerService.state
        let isCurrent = state?.currentVideo?.id == song.id
        HStack(spacing: 12) {
            Group {
                if isCurrent {
                    PlayerMark(isPlaying: state?.playbackState == .playing, height: 16, tint: .primary)
                } else {
                    Text("\(number)").font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                PlayerName(song.songTitle(using: nil)).font(.callout.weight(isCurrent ? .semibold : .medium)).lineLimit(1)
                if showsArtist { PlayerName(song.author.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Text(song.formattedDuration).font(.footnote.monospacedDigit()).foregroundStyle(.tertiary)
        }
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(number), \(song.songTitle(using: nil)), \(song.author.name), \(song.formattedDuration)")
        .accessibilityIdentifier("album.track")
    }
}
#endif
