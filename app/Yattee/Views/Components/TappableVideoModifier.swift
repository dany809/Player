//
//  TappableVideoModifier.swift
//  Yattee
//
//  View modifier that makes content tappable to play a video.
//

import SwiftUI

/// View modifier that wraps content in a button that plays a video when tapped.
/// When queue is enabled and a video is playing or queued, shows a sheet with queue options.
/// When nothing is playing or queue is disabled, plays the video directly and queues subsequent videos.
struct TappableVideoModifier: ViewModifier {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.presentAppSheet) private var presentAppSheet

    let video: Video
    var startTime: Double? = nil
    var customActions: [VideoContextAction] = []
    var context: VideoContextMenuContext = .default
    var includeContextMenu: Bool = true
    var favoritePlacement: PlayerFavoritePlacement = .hidden
    @AppStorage("player.instantPlay") private var instantPlay = true
    var queueSource: QueueSource? = nil
    /// Display label for the queue source (e.g., playlist title, channel name)
    var sourceLabel: String? = nil

    /// All videos in the list (for auto-queuing subsequent videos)
    var videoList: [Video]? = nil
    /// Index of this video in the list
    var videoIndex: Int? = nil
    /// The list that plays instead, when what shows is only a part of it. Read when it is tapped.
    var wholeList: (() -> [Video])? = nil
    /// What a tap does instead of playing the song from its list.
    var onTap: (() -> Void)? = nil

    /// Whether queue feature is enabled and something is playing or queued,
    /// so "Play Next" / "Add to Queue" are meaningful alternatives to replacing playback.
    private var shouldShowQueueSheet: Bool {
        guard let env = appEnvironment else { return false }
        if instantPlay && !video.isFromMediaSource { return false }
        let queueEnabled = env.settingsManager.queueEnabled
        let state = env.playerService.state
        // A video that played to the end no longer counts: replacing it loses nothing.
        let hasUnfinishedVideo = state.currentVideo != nil && state.playbackState != .ended
        let hasActivePlayback = hasUnfinishedVideo || !state.queue.isEmpty
        return queueEnabled && hasActivePlayback
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if favoritePlacement == .row && !video.isFromLocalFolder {
            HStack(spacing: 4) {
                playbackButton(content: content)
                PlayerFavoriteButton(video: video, compact: true)
            }
        } else if favoritePlacement == .card && !video.isFromLocalFolder {
            playbackButton(content: content)
                .overlay(alignment: .topTrailing) {
                    PlayerFavoriteButton(video: video, compact: true)
                        .background(.regularMaterial, in: Circle())
                        .padding(8)
                }
        } else {
            playbackButton(content: content)
        }
    }

    private func playbackButton(content: Content) -> some View {
        Button {
            dismissKeyboard()
            play()
        } label: {
            content
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .if(includeContextMenu) { view in
            view.videoContextMenu(
                video: video,
                customActions: customActions,
                context: context,
                startTime: startTime
            )
        }
    }
    
    // MARK: - Keyboard Handling
    
    /// Dismisses the iOS software keyboard before playing video
    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    
    // MARK: - Playing

    private func play() {
        if let onTap {
            onTap()
        } else if shouldShowQueueSheet {
            presentAppSheet(.queueAction(video, queueSource: queueSource))
        } else {
            // A song starts at its beginning, unless the page asks for a place in it.
            playVideoWithStartTime(video.isLive ? 0 : startTime ?? 0)
        }
    }

    /// Plays the video with the specified start time.
    private func playVideoWithStartTime(_ time: TimeInterval) {
        guard let env = appEnvironment else { return }

        // If we have a video list, use centralized playFromList
        if let list = wholeList?(), let index = list.firstIndex(where: { $0.id == video.id }) {
            env.queueManager.playFromList(videos: list, index: index, queueSource: queueSource, sourceLabel: sourceLabel, startTime: time)
        } else if let list = videoList, let index = videoIndex {
            env.queueManager.playFromList(
                videos: list,
                index: index,
                queueSource: queueSource,
                sourceLabel: sourceLabel,
                startTime: time
            )
        } else if time > 0 {
            env.playerService.openVideo(video, startTime: time)
        } else {
            env.playerService.openVideo(video, startTime: 0)
        }
    }
}

// MARK: - View Extension

enum PlayerFavoritePlacement: Equatable {
    case hidden, row, card
}

extension View {
    /// Makes the view tappable to play a video with optional context menu.
    ///
    /// - Parameters:
    ///   - video: The video to play when tapped.
    ///   - startTime: Optional start time in seconds.
    ///   - customActions: Custom actions to display at the top of the context menu.
    ///   - context: The view context for customizing built-in menu items.
    ///   - includeContextMenu: Whether to include the video context menu (default: true).
    ///   - queueSource: Optional source for continuation loading when adding to queue.
    ///   - sourceLabel: Display label for the queue source (e.g., playlist title, channel name).
    ///   - videoList: All videos in the current list (for auto-queuing subsequent videos).
    ///   - videoIndex: Index of this video in the list.
    ///   - wholeList: The list that plays, when `videoList` is only a part of it.
    ///   - onTap: What a tap does instead.
    func tappableVideo(
        _ video: Video,
        startTime: Double? = nil,
        customActions: [VideoContextAction] = [],
        context: VideoContextMenuContext = .default,
        includeContextMenu: Bool = true,
        queueSource: QueueSource? = nil,
        sourceLabel: String? = nil,
        videoList: [Video]? = nil,
        videoIndex: Int? = nil,
        wholeList: (() -> [Video])? = nil,
        onTap: (() -> Void)? = nil,
        favoritePlacement: PlayerFavoritePlacement = .hidden
    ) -> some View {
        modifier(TappableVideoModifier(
            video: video,
            startTime: startTime,
            customActions: customActions,
            context: context,
            includeContextMenu: includeContextMenu,
            favoritePlacement: favoritePlacement,
            queueSource: queueSource,
            sourceLabel: sourceLabel,
            videoList: videoList,
            videoIndex: videoIndex,
            wholeList: wholeList,
            onTap: onTap
        ))
    }
}
