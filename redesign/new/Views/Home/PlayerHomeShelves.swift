//
//  PlayerHomeShelves.swift
//  Player
//
//  Home's layouts: a shelf of covers, a grid of songs, and the first-run
//  welcome. Taps, menus and queues are the same as in the lists.
//

import SwiftUI
#if os(iOS)

/// What a song's menu adds in the section it is shown in.
typealias PlayerShelfActions = (Video) -> [VideoContextAction]

/// Large covers in a row.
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
            PlayerSongArt(video: video, cornerRadius: 12)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
                .zoomTransitionSource(id: video.id)
            Text(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.top, 10)
            Text(video.songArtist)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(width: side, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Songs in columns of three, so a dozen fit in one swipe.
struct PlayerSongGrid: View {
    let videos: [Video]
    let queueSource: QueueSource
    let sourceLabel: String
    var loadMoreVideos: LoadMoreVideosCallback? = nil
    var context: VideoContextMenuContext = .default
    var actions: PlayerShelfActions = { _ in [] }
    @Environment(\.appEnvironment) private var appEnvironment
    private let rowHeight: CGFloat = 64

    var body: some View {
        let rows = min(3, max(1, videos.count))
        ScrollView(.horizontal) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(rowHeight), spacing: 4), count: rows), spacing: 16) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    row(video)
                        .tappableVideo(
                            video, customActions: actions(video), context: context, queueSource: queueSource,
                            sourceLabel: sourceLabel, videoList: videos, videoIndex: index, loadMoreVideos: loadMoreVideos
                        )
                        .containerRelativeFrame(.horizontal) { width, _ in
                            min(420, videos.count > 3 ? width - 28 : width)
                        }
                }
            }
            .scrollTargetLayout()
            .frame(height: CGFloat(rows) * rowHeight + CGFloat(rows - 1) * 4)
        }
        .contentMargins(.horizontal, PlayerLayout.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func row(_ video: Video) -> some View {
        HStack(spacing: 14) {
            PlayerSongArt(video: video, cornerRadius: 8)
                .frame(width: 54, height: 54)
                .zoomTransitionSource(id: video.id)
            VStack(alignment: .leading, spacing: 2) {
                Text(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(video.songArtist)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(height: rowHeight)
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
