//
//  QueueListView.swift
//  Yattee
//
//  Shared queue list (history / now playing / up next) used by the queue
//  management sheet, with playback actions reusable by the tvOS queue panel.
//

import SwiftUI

// MARK: - Playback Actions

/// Shared queue playback actions used by `QueueListView` and the tvOS queue panel.
@MainActor
enum QueuePlaybackActions {
    /// Plays the queue item at `index`, pushing the current video and any
    /// skipped items to history.
    static func playVideo(at index: Int, appEnvironment: AppEnvironment?) {
        guard let appEnvironment else { return }
        let playerService = appEnvironment.playerService
        let playerState = playerService.state
        let queueManager = appEnvironment.queueManager
        let settingsManager = appEnvironment.settingsManager

        let queue = playerState.queue
        guard index < queue.count else { return }
        let queuedVideo = queue[index]

        // Push current video to history before switching (skip if incognito or history disabled)
        if let currentVideo = playerState.currentVideo,
           !settingsManager.incognitoModeEnabled,
           settingsManager.saveWatchHistory {
            let currentItem = QueuedVideo(
                video: currentVideo,
                stream: playerState.currentStream,
                audioStream: playerState.currentAudioStream,
                startTime: playerState.currentTime
            )
            playerState.pushToHistory(currentItem)
        }

        // Remove played video and all before it from queue, pushing them to history
        for _ in 0..<index {
            if let item = playerState.queue.first,
               !settingsManager.incognitoModeEnabled,
               settingsManager.saveWatchHistory {
                playerState.pushToHistory(item)
            }
            queueManager.removeFromQueue(at: 0)
        }
        // Remove the one we're about to play
        queueManager.removeFromQueue(at: 0)

        // Play the selected video (always from beginning for queue items)
        Task {
            await playerService.playFromSource(
                video: queuedVideo.video,
                stream: queuedVideo.stream,
                audioStream: queuedVideo.audioStream,
                startTime: 0
            )
        }
    }

    /// Plays the history item at `index`, moving it and the items after it
    /// back into the queue.
    static func playFromHistory(at index: Int, appEnvironment: AppEnvironment?) {
        guard let appEnvironment else { return }
        let playerService = appEnvironment.playerService
        let playerState = playerService.state

        let history = playerState.history
        guard index < history.count else { return }
        let historyItem = history[index]

        // Push current video to front of queue
        if let currentVideo = playerState.currentVideo {
            playerState.insertNext(currentVideo, stream: playerState.currentStream, audioStream: playerState.currentAudioStream)
        }

        // Push all items after this in history to front of queue (in reverse order)
        // so they become "up next" in correct order
        let itemsAfter = Array(history[(index + 1)...])
        for item in itemsAfter.reversed() {
            playerState.insertNext(item.video, stream: item.stream, audioStream: item.audioStream, captions: item.captions)
        }

        // Remove this item and all after it from history
        for _ in index..<history.count {
            _ = playerState.retreatQueue()
        }

        let startTime: TimeInterval? = 0

        // Play the selected history item
        Task {
            await playerService.playFromSource(
                video: historyItem.video,
                stream: historyItem.stream,
                audioStream: historyItem.audioStream,
                startTime: startTime
            )
        }
    }
}

// MARK: - Queue List

/// What plays now, what comes next, and what played before. Opens at the song
/// that plays; the songs before it wait at the end, folded.
struct QueueListView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    /// A song was picked.
    var onPlay: (() -> Void)?
    var showHistory = true
    var showNowPlaying = true
    @State private var scroll = ScrollPosition()
    @State private var showsPlayed = false

    private var queueManager: QueueManager? { appEnvironment?.queueManager }
    private var state: PlayerState? { appEnvironment?.playerService.state }
    private var queue: [QueuedVideo] { state?.queue ?? [] }
    private var history: [QueuedVideo] { showHistory ? state?.history ?? [] : [] }
    private var current: Video? { showNowPlaying ? state?.currentVideo : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let current {
                    header(String(localized: "queue.section.nowPlaying"))
                    QueueItemRow(song: current, isPlaying: true).padding(.horizontal, 20)
                }
                if !queue.isEmpty { upNext }
                if !history.isEmpty { played }
            }
            .padding(.bottom, 24)
        }
        .scrollPosition($scroll)
        .overlay {
            if queue.isEmpty, history.isEmpty, current == nil {
                ContentUnavailableView(
                    String(localized: "queue.sheet.empty"), icon: "list.bullet", description: Text(String(localized: "queue.sheet.emptyHint"))
                )
            }
        }
    }

    // MARK: - Up next

    @ViewBuilder
    private var upNext: some View {
        header(String(localized: "queue.section.upNext"), count: queue.count) {
            Button("Clear", action: clear)
                .font(.subheadline.weight(.medium))
                .buttonStyle(PlayerPressStyle())
                .foregroundStyle(.secondary)
        }
        PlayerReorderStack(items: queue, scroll: $scroll) { from, to in
            // The list counts a place before the song is taken out.
            queueManager?.moveQueueItem(from: from, to: to > from ? to + 1 : to)
        } row: { item, index, handle in
            HStack(spacing: 0) {
                Button { play(index) } label: { QueueItemRow(song: item.video).contentShape(Rectangle()) }
                    .buttonStyle(PlayerPressStyle(scale: 0.98))
                handle
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .swipeActions(actionsArray: [
                SwipeAction(symbolImage: "trash.fill", tint: .white, background: .red, name: String(localized: "queue.item.remove")) { reset in
                    withAnimation(.snappy) { queueManager?.removeFromQueue(id: item.id) }
                    reset()
                }
            ])
        }
        if queueManager?.hasMoreItems() == true {
            Button { Task { try? await queueManager?.loadMoreQueueItems() } } label: {
                Text(String(localized: "queue.sheet.loadMore")).opacity(queueManager?.isLoadingMore == true ? 0 : 1)
                    .overlay { if queueManager?.isLoadingMore == true { ProgressView().controlSize(.small) } }
            }
            .buttonStyle(PlayerPillStyle())
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
    }

    private func play(_ index: Int) {
        QueuePlaybackActions.playVideo(at: index, appEnvironment: appEnvironment)
        onPlay?()
    }

    /// Empty at once, with a way back.
    private func clear() {
        guard let state, let appEnvironment, !queue.isEmpty else { return }
        let songs = queue
        withAnimation(.snappy) { queueManager?.clearQueue() }
        _ = appEnvironment.toastManager.show(
            category: .info, title: String(localized: "Queue cleared"), icon: "checkmark",
            action: ToastAction(label: String(localized: "Undo")) { [weak state] in state?.setQueue(songs) }, autoDismissDelay: 6
        )
    }

    // MARK: - Played before

    @ViewBuilder
    private var played: some View {
        Button { withAnimation(.snappy) { showsPlayed.toggle() } } label: {
            HStack(spacing: 8) {
                Text(String(localized: "queue.section.previously")).font(.headline)
                Text("\(history.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showsPlayed ? 180 : 0))
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 14)
        .accessibilityValue(showsPlayed ? Text("Open") : Text("Closed"))
        if showsPlayed {
            LazyVStack(spacing: 0) {
                // The last one first
                ForEach(Array(history.enumerated().reversed()), id: \.element.id) { index, item in
                    Button {
                        QueuePlaybackActions.playFromHistory(at: index, appEnvironment: appEnvironment)
                        onPlay?()
                    } label: {
                        QueueItemRow(song: item.video).padding(.horizontal, 20).contentShape(Rectangle())
                    }
                    .buttonStyle(PlayerPressStyle(scale: 0.98))
                }
            }
        }
    }

    private func header(_ title: String, count: Int? = nil, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if let count { Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(minHeight: 44)
    }
}
