//
//  PlayerHomeShelves.swift
//  Player
//
//  Home's layouts: the card for the current song, a shelf of covers, tiles of
//  songs, and the first-run welcome. Taps, menus and queues are the same as in
//  the lists.
//

import SwiftUI
#if os(iOS)

/// What a song's menu adds in the section it is shown in.
typealias PlayerShelfActions = (Video) -> [VideoContextAction]

/// The song that is playing, or the last one played, as a card lit by its cover.
struct PlayerHomeHero: View {
    let video: Video
    let queueSource: QueueSource
    let sourceLabel: String
    /// The list that Play continues with when the song is not loaded yet.
    var videos: [Video] = []
    var loadMoreVideos: LoadMoreVideosCallback? = nil
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var typeSize

    private var player: PlayerService? { appEnvironment?.playerService }
    private var isCurrent: Bool { player?.state.currentVideo?.id == video.id }
    private var isPlaying: Bool { isCurrent && player?.state.playbackState == .playing }
    private var isLoading: Bool {
        isCurrent && (player?.state.playbackState == .loading || player?.state.playbackState == .buffering)
    }
    /// Nothing moves here while Now Playing covers the page.
    private var isMoving: Bool { isPlaying && appEnvironment?.navigationCoordinator.isPlayerExpanded != true }

    @MainActor private static let discSide: CGFloat = min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 390 ? 172 : 150

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        ZStack(alignment: .trailing) {
            if !typeSize.isAccessibilitySize {
                PlayerPictureDisc(video: video, isPlaying: isMoving, state: isCurrent ? player?.state : nil)
                    .frame(width: Self.discSide, height: Self.discSide)
                    .padding(.trailing, 14)
                    .allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 0) {
                status
                Spacer(minLength: 14)
                title
                Spacer(minLength: 16)
                HStack(spacing: 10) {
                    playButton
                    PlayerFavoriteButton(video: video)
                        .background(.white.opacity(0.14), in: Circle())
                        .playerEdge(Circle(), strength: 0.6)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 216)
        .background { backdrop }
        .clipShape(shape)
        .playerEdge(shape, strength: 0.9)
        .shadow(color: .black.opacity(0.28), radius: 22, y: 14)
        .frame(maxWidth: 620)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, PlayerLayout.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.4), value: video.id)
    }

    private var status: some View {
        HStack(spacing: 8) {
            PlayerMark(isPlaying: isMoving, height: 15).accessibilityHidden(true)
            Text(isPlaying ? "Playing" : isLoading ? "Loading" : isCurrent ? "Paused" : "Last played")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            PlayerName(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(.playerDisplay(.title3))
                .lineLimit(3)
                .minimumScaleFactor(0.75)
            PlayerName(video.songArtist)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.trailing, typeSize.isAccessibilitySize ? 0 : Self.discSide + 4)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var playButton: some View {
        if isCurrent, let player {
            let isReady = PlayerTransport.canControl(player.state)
            Button { player.togglePlayPause() } label: {
                PlayerHeroPill(title: isPlaying ? "Pause" : "Play", icon: isPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(PlayerPressStyle(scale: 0.95))
            .disabled(!isReady)
            .opacity(isReady ? 1 : 0.55)
        } else if let session = appEnvironment?.session(with: video) {
            // With the queue it had, instead of a new one.
            Button { appEnvironment?.bringBack(session) } label: { PlayerHeroPill(title: "Play", icon: "play.fill") }
                .buttonStyle(PlayerPressStyle(scale: 0.95))
        } else {
            PlayerHeroPill(title: "Play", icon: "play.fill")
                .tappableVideo(
                    video, includeContextMenu: false, queueSource: queueSource, sourceLabel: sourceLabel,
                    videoList: videos.isEmpty ? nil : videos, videoIndex: videos.firstIndex { $0.id == video.id }, loadMoreVideos: loadMoreVideos
                )
        }
    }

    /// Behind the buttons, the card itself opens the song or plays it.
    @ViewBuilder
    private var backdrop: some View {
        if isCurrent {
            Button(action: open) { light.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel("Open now playing")
        } else {
            light
                .tappableVideo(
                    video, queueSource: queueSource, sourceLabel: sourceLabel,
                    videoList: videos.isEmpty ? nil : videos, videoIndex: videos.firstIndex { $0.id == video.id }, loadMoreVideos: loadMoreVideos
                )
                .accessibilityHidden(true)
        }
    }

    private var light: some View {
        PlayerSongLight(video: video) { palette in
            let depth = palette.depth
            ZStack {
                LinearGradient(
                    colors: [palette.main.color(luminance: 0.016 * depth), palette.main.color(luminance: 0.052 * depth)],
                    startPoint: UnitPoint(x: 0, y: 0.35), endPoint: UnitPoint(x: 1, y: 0.65)
                )
                PlayerBeams(palette: palette, style: .card, luminance: 0.24 * depth, strength: 1.1, isMoving: isMoving)
                PlayerGrain()
            }
        }
    }

    /// Opens Now Playing, bringing the video back from Picture in Picture first.
    private func open() {
        guard let navigation = appEnvironment?.navigationCoordinator else { return }
        guard let backend = player?.currentBackend as? MPVBackend, backend.isPiPActive else {
            navigation.expandPlayer(animated: false)
            return
        }
        backend.stopPiP()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            navigation.expandPlayer(animated: false)
        }
    }
}

private struct PlayerHeroPill: View {
    let title: LocalizedStringKey
    let icon: String

    var body: some View {
        let accent = PlayerAccent(PlayerAmbience.shared.palette, .dark)
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).contentTransition(.symbolEffect(.replace))
            Text(title).font(.callout.weight(.bold))
        }
        .foregroundStyle(accent.ink)
        .padding(.leading, 16)
        .padding(.trailing, 20)
        .frame(height: 44)
        .background(accent.fill, in: Capsule())
        .playerEdge(Capsule(), strength: 1.5)
        .contentShape(Capsule())
    }
}

/// A record with the cover pressed into it. The dot goes around it once per song.
struct PlayerPictureDisc: View {
    let video: Video
    var isPlaying: Bool
    /// Set for the current song, which has a place to show.
    var state: PlayerState?

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let disc = side - 26
            let palette = PlayerAmbience.shared.palette
            let glow = palette.main.color(luminance: 0.30 * palette.depth)
            ZStack {
                RadialGradient(colors: [glow.opacity(0.6), glow.opacity(0)], center: .center, startRadius: side * 0.3, endRadius: side * 0.68)
                    .frame(width: side * 1.36, height: side * 1.36)
                ZStack {
                    Circle().fill(.black).padding(1).shadow(color: .black.opacity(0.45), radius: 14, y: 9)
                    PlayerPlatter(isSpinning: isPlaying, period: 14) {
                        PlayerArtwork(urls: video.thumbnailURLsByQuality, cornerRadius: disc / 2)
                    }
                    PlayerGrooves(inner: 0.16, color: .black, strength: 1.7)
                    PlayerSheen(color: .white, strength: 0.30)
                    Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.7)
                    Circle().fill(palette.main.color(luminance: 0.022 * palette.depth))
                        .overlay { Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1) }
                        .frame(width: disc * 0.115, height: disc * 0.115)
                }
                .frame(width: disc, height: disc)
                PlayerDiscProgress(state: state).frame(width: side - 6, height: side - 6)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct PlayerDiscProgress: View {
    let state: PlayerState?

    var body: some View {
        GeometryReader { geometry in
            let radius = min(geometry.size.width, geometry.size.height) / 2
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: 2.5)
                if let state, !state.isLive {
                    let progress = min(1, max(0, state.progress))
                    Circle().trim(from: 0, to: progress)
                        .stroke(PlayerAccent(PlayerAmbience.shared.palette, .dark).top, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Circle().fill(Color.playerAmber)
                        .frame(width: 11, height: 11)
                        .shadow(color: .playerAmber.opacity(0.8), radius: 6)
                        .offset(y: -radius)
                        .rotationEffect(.degrees(progress * 360))
                }
            }
        }
    }
}

/// Large covers in a row, each casting its own color.
struct PlayerCoverShelf: View {
    let videos: [Video]
    let queueSource: QueueSource
    let sourceLabel: String
    var loadMoreVideos: LoadMoreVideosCallback? = nil
    var context: VideoContextMenuContext = .default
    var actions: PlayerShelfActions = { _ in [] }
    @Environment(\.appEnvironment) private var appEnvironment
    private let side: CGFloat = 168

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    cover(video)
                        .tappableVideo(
                            video, customActions: actions(video), context: context, queueSource: queueSource,
                            sourceLabel: sourceLabel, videoList: videos, videoIndex: index, loadMoreVideos: loadMoreVideos
                        )
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, PlayerLayout.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func cover(_ video: Video) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlayerSongLight(video: video) { palette in
                PlayerSongArt(video: video, cornerRadius: 14)
                    .frame(width: side, height: side)
                    .shadow(color: palette.main.color(luminance: 0.17 * palette.depth).opacity(0.75), radius: 13, y: 9)
            }
            .zoomTransitionSource(id: video.id)
            PlayerName(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.top, 10)
            PlayerName(video.songArtist)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(width: side, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Songs as tiles, two across and three down, each in the color of its cover.
struct PlayerSongTiles: View {
    let videos: [Video]
    let queueSource: QueueSource
    let sourceLabel: String
    var loadMoreVideos: LoadMoreVideosCallback? = nil
    var context: VideoContextMenuContext = .default
    var actions: PlayerShelfActions = { _ in [] }
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 62
    private let gap: CGFloat = 10

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let rows = min(3, max(1, isLarge ? videos.count : (videos.count + 1) / 2))
        ScrollView(.horizontal) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(height), spacing: gap), count: rows), spacing: gap) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    tile(video)
                        .tappableVideo(
                            video, customActions: actions(video), context: context, queueSource: queueSource,
                            sourceLabel: sourceLabel, videoList: videos, videoIndex: index, loadMoreVideos: loadMoreVideos
                        )
                        .containerRelativeFrame(.horizontal) { width, _ in
                            // The edge of a third column shows that there is more.
                            isLarge ? width : min(280, (width - gap) / 2 - (videos.count > 6 ? 6 : 0))
                        }
                }
            }
            .scrollTargetLayout()
            .frame(height: CGFloat(rows) * height + CGFloat(rows - 1) * gap)
        }
        .contentMargins(.horizontal, PlayerLayout.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func tile(_ video: Video) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return PlayerSongLight(video: video) { palette in
            HStack(spacing: 11) {
                PlayerSongArt(video: video, cornerRadius: 0)
                    .frame(width: height, height: height)
                    .zoomTransitionSource(id: video.id)
                VStack(alignment: .leading, spacing: 1) {
                    PlayerName(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(2)
                    PlayerName(video.songArtist)
                        .font(.caption2.weight(.medium))
                        .opacity(0.7)
                        .lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(LinearGradient(
                colors: [palette.main.color(luminance: 0.125 * palette.depth), palette.side.color(luminance: 0.055 * palette.depth)],
                startPoint: .leading, endPoint: .trailing
            ))
            .clipShape(shape)
            .playerEdge(shape, strength: 0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A song's cover with the Player mark over it while it is the current song.
struct PlayerSongArt: View {
    let video: Video
    var cornerRadius: CGFloat = 8
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        let state = appEnvironment?.playerService.state
        let isCurrent = state?.currentVideo?.id == video.id
        PlayerArtwork(urls: urls, cornerRadius: cornerRadius)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if isCurrent {
                    PlayerCurrentSongBadge(cornerRadius: cornerRadius)
                }
            }
            .task(id: video.id) { appEnvironment?.deArrowBrandingProvider.fetchIfNeeded(for: video) }
    }

    private var urls: [URL] {
        let own = video.thumbnailURLsByQuality
        guard let branded = appEnvironment?.deArrowBrandingProvider.thumbnailURL(for: video) else { return own }
        return [branded] + own
    }
}

/// The first few covers of a collection, fanned like sleeves in a crate.
struct PlayerCoverStack: View {
    let videos: [Video]

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.height
            let step = videos.count > 1 ? (geometry.size.width - side) / CGFloat(max(1, videos.count - 1)) : 0
            ZStack(alignment: .leading) {
                ForEach(Array(videos.enumerated().reversed()), id: \.offset) { index, video in
                    PlayerArtwork(urls: video.thumbnailURLsByQuality, cornerRadius: 10)
                        .frame(width: side, height: side)
                        .scaleEffect(1 - CGFloat(index) * 0.12, anchor: .trailing)
                        .shadow(color: .black.opacity(0.35), radius: 6, x: 2, y: 2)
                        .offset(x: step * CGFloat(index))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Dims a cover and shows the mark on it.
struct PlayerCurrentSongBadge: View {
    var cornerRadius: CGFloat
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.black.opacity(0.5))
                .overlay {
                    PlayerMark(
                        isPlaying: appEnvironment?.playerService.state.playbackState == .playing,
                        height: min(34, geometry.size.height * 0.36)
                    )
                }
        }
        .allowsHitTesting(false)
    }
}

/// Home before anything has been played or saved.
struct PlayerHomeWelcome: View {
    let search: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlayerMark(isPlaying: false, height: 72, tint: .primary)
                .accessibilityHidden(true)
            Text("Play something")
                .font(.playerDisplay(.title))
                .padding(.top, 28)
            Text("Songs you play and save collect here, and this page takes its color from them.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Button(action: search) {
                Label("Find a song", systemImage: "magnifyingglass")
            }
            .buttonStyle(PlayerPillStyle(isProminent: true))
            .padding(.top, 28)
        }
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 88)
        .frame(maxWidth: 460, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
