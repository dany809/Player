//
//  QueueManager.swift
//  Yattee
//
//  Manages the player queue with source tracking and continuation loading.
//

import Foundation

/// Context for media browser queue playback.
/// Stores folder info needed for on-demand stream/caption resolution.
struct MediaBrowserQueueContext: Sendable {
    let source: MediaSource
    let allFilesInFolder: [MediaFile]
    let folderPath: String
}

/// Manages the player queue with advanced features like continuation loading.
@MainActor
@Observable
final class QueueManager {
    // MARK: - Dependencies

    private let contentService: ContentService
    private weak var playerState: PlayerState?
    private weak var playerService: PlayerService?
    private weak var settingsManager: SettingsManager?
    private weak var instancesManager: InstancesManager?

    // MARK: - State

    /// The current queue source for loading more items.
    private(set) var currentQueueSource: QueueSource?

    /// Display label for the current queue source (e.g., playlist title, channel name).
    private(set) var currentQueueSourceLabel: String?

    /// Whether a continuation load is in progress.
    private(set) var isLoadingMore = false

    /// The threshold for triggering proactive continuation loading.
    /// When remaining items fall to this number or below, more items are loaded.
    private let continuationThreshold = 2

    /// Context for media browser queue playback (if playing from media browser).
    private(set) var mediaBrowserContext: MediaBrowserQueueContext?

    // MARK: - Initialization

    init(contentService: ContentService) {
        self.contentService = contentService
    }

    func setPlayerState(_ state: PlayerState) {
        self.playerState = state
        #if os(iOS)
        state.onQueueModeChange = { [weak self] in self?.queueModeChanged() }
        #endif
    }

    func setPlayerService(_ service: PlayerService) {
        self.playerService = service
    }

    func setSettingsManager(_ manager: SettingsManager) {
        self.settingsManager = manager
    }

    func setInstancesManager(_ manager: InstancesManager) {
        self.instancesManager = manager
    }

    // MARK: - Queue Feature Toggle

    /// Whether the queue feature is enabled.
    var isQueueEnabled: Bool {
        settingsManager?.queueEnabled ?? true
    }

    // MARK: - Queue Operations

    /// Adds a video to the end of the queue.
    func addToQueue(_ video: Video, queueSource: QueueSource? = nil) {
        guard isQueueEnabled else { return }
        playerState?.addToQueue(video, queueSource: queueSource ?? .manual)

        // Update queue source if this is the first item or source is more specific
        if currentQueueSource == nil || queueSource != nil {
            currentQueueSource = queueSource
        }
        refreshPreloadAfterQueueEdit()
    }

    /// Adds multiple videos to the end of the queue.
    func addToQueue(_ videos: [Video], queueSource: QueueSource? = nil) {
        guard isQueueEnabled, !videos.isEmpty else { return }
        playerState?.addToQueue(videos, queueSource: queueSource ?? .manual)

        // Update queue source
        if currentQueueSource == nil || queueSource != nil {
            currentQueueSource = queueSource
        }
        refreshPreloadAfterQueueEdit()
    }

    /// Inserts a video to play next (after the current item).
    func playNext(_ video: Video, queueSource: QueueSource? = nil) {
        guard isQueueEnabled else { return }
        playerState?.insertNext(video, queueSource: queueSource ?? .manual)

        // Update queue source if this is the first item
        if currentQueueSource == nil {
            currentQueueSource = queueSource
        }
        refreshPreloadAfterQueueEdit()
    }

    private func refreshPreloadAfterQueueEdit() {
        #if os(iOS)
        if playerState?.playbackState == .playing { preloadNextQueueStream() }
        #endif
    }

    /// Removes a video from the queue at the specified index.
    func removeFromQueue(at index: Int) {
        playerState?.removeFromQueue(at: index)
        refreshPreloadAfterQueueEdit()
    }

    /// Removes a video from the queue by its ID.
    func removeFromQueue(id: QueuedVideo.ID) {
        playerState?.removeFromQueue(id: id)
        refreshPreloadAfterQueueEdit()
    }

    /// Moves a queue item from one position to another.
    func moveQueueItem(from sourceIndex: Int, to destinationIndex: Int) {
        playerState?.moveQueueItem(from: sourceIndex, to: destinationIndex)
        refreshPreloadAfterQueueEdit()
    }

    /// Clears the entire queue.
    func clearQueue() {
        cancelStreamPreload()
        playerState?.clearQueue()
        currentQueueSource = nil
        currentQueueSourceLabel = nil
        mediaBrowserContext = nil
        #if os(iOS)
        shuffleTask?.cancel()
        shuffleTask = nil
        fillers = []
        listOrder = []
        hasMatchingSongs = false
        #endif
    }

    // MARK: - Play from List

    /// Stream info provider for pre-resolved streams.
    typealias StreamProvider = (Video) -> (stream: Stream?, audioStream: Stream?, captions: [Caption])?

    /// Plays a video from a list, setting up queue and history appropriately.
    /// - Parameters:
    ///   - videos: All videos in the list
    ///   - index: Index of video to play
    ///   - queueSource: Source for continuation loading
    ///   - sourceLabel: Display label for the queue source (e.g., playlist title, channel name)
    ///   - startTime: Optional start time for the video
    ///   - streamProvider: Optional closure to get stream info (for media files)
    func playFromList(
        videos: [Video],
        index: Int,
        queueSource: QueueSource?,
        sourceLabel: String? = nil,
        startTime: TimeInterval? = nil,
        streamProvider: StreamProvider? = nil
    ) {
        guard isQueueEnabled, !videos.isEmpty, index >= 0, index < videos.count else {
            // If queue disabled or invalid params, just play the video directly
            if index >= 0, index < videos.count {
                let video = videos[index]
                if let provider = streamProvider, let result = provider(video) {
                    playerService?.openVideo(video, stream: result.stream!, audioStream: result.audioStream)
                } else if let startTime {
                    playerService?.openVideo(video, startTime: startTime)
                } else {
                    playerService?.openVideo(video)
                }
            }
            return
        }

        // 1. Clear queue
        #if os(iOS)
        // Skipping ahead in Up Next keeps the songs that Shuffle has found.
        let keptLabel = sourceLabel == "Up Next" && hasMatchingSongs ? currentQueueSourceLabel : nil
        #endif
        clearQueue()

        // 2. Populate history with preceding videos (skip if incognito or history disabled)
        if index > 0, settingsManager?.incognitoModeEnabled != true, settingsManager?.saveWatchHistory != false {
            playerState?.clearHistory()

            for i in 0..<index {
                let video = videos[i]
                if let provider = streamProvider, let result = provider(video) {
                    let item = QueuedVideo(video: video, stream: result.stream, audioStream: result.audioStream, captions: result.captions, queueSource: queueSource)
                    playerState?.pushToHistory(item)
                } else {
                    let item = QueuedVideo(video: video, queueSource: queueSource)
                    playerState?.pushToHistory(item)
                }
            }
        }

        // 3. Queue subsequent videos
        #if os(iOS)
        isOwnList = Self.isPutTogether(queueSource, label: sourceLabel, count: videos.count)
        let subsequentVideos = videos.dropFirst(index + 1).filter { isOwnList || !$0.isLongMix }
        #else
        let subsequentVideos = Array(videos.dropFirst(index + 1))
        #endif
        for video in subsequentVideos {
            if let provider = streamProvider, let result = provider(video) {
                playerState?.addToQueue(video, stream: result.stream, audioStream: result.audioStream, captions: result.captions, queueSource: queueSource)
            } else {
                playerState?.addToQueue(video, queueSource: queueSource ?? .manual)
            }
        }

        // 4. Set queue source for continuation
        currentQueueSource = queueSource
        currentQueueSourceLabel = sourceLabel
        #if os(iOS)
        listOrder = playerState?.queue.map(\.id) ?? []
        fillers = Set(listOrder)
        if let keptLabel {
            hasMatchingSongs = true
            currentQueueSourceLabel = keptLabel
        } else if playerState?.queueMode == .shuffle {
            shuffleUpcoming()
        }
        #endif

        // 5. Play the video
        let videoToPlay = videos[index]
        if let provider = streamProvider, let result = provider(videoToPlay) {
            playerService?.openVideo(videoToPlay, stream: result.stream!, audioStream: result.audioStream)
        } else if let startTime {
            playerService?.openVideo(videoToPlay, startTime: startTime)
        } else {
            playerService?.openVideo(videoToPlay)
        }
    }

    // MARK: - Play from Media Browser

    /// Plays a video from a media browser folder, setting up queue with all playable files.
    /// Stream and captions are resolved on-demand when each video plays.
    /// - Parameters:
    ///   - files: All playable files in the folder (videos only, sorted)
    ///   - index: Index of the video to play
    ///   - source: The media source (WebDAV/SMB/local folder)
    ///   - allFilesInFolder: All files including subtitles (for subtitle discovery)
    func playFromMediaBrowser(
        files: [MediaFile],
        index: Int,
        source: MediaSource,
        allFilesInFolder: [MediaFile]
    ) {
        guard !files.isEmpty, index >= 0, index < files.count else { return }

        let folderPath = (files[index].path as NSString).deletingLastPathComponent
        let queueSource = QueueSource.mediaBrowser(sourceID: source.id, folderPath: folderPath)

        // If queue is disabled, just play the single video
        guard isQueueEnabled else {
            let video = files[index].toVideo()
            playerService?.openVideo(video)
            return
        }

        // 1. Clear queue
        clearQueue()

        // 2. Store media browser context for on-demand stream/caption resolution
        mediaBrowserContext = MediaBrowserQueueContext(
            source: source,
            allFilesInFolder: allFilesInFolder,
            folderPath: folderPath
        )

        // 3. Populate history with preceding files (skip if incognito or history disabled)
        if index > 0, settingsManager?.incognitoModeEnabled != true, settingsManager?.saveWatchHistory != false {
            playerState?.clearHistory()
            for i in 0..<index {
                let video = files[i].toVideo()
                let item = QueuedVideo(video: video, queueSource: queueSource)
                playerState?.pushToHistory(item)
            }
        }

        // 4. Queue subsequent files (without resolving streams yet - done on-demand)
        for file in files.dropFirst(index + 1) {
            let video = file.toVideo()
            playerState?.addToQueue(video, queueSource: queueSource)
        }

        // 5. Set queue source and label (just folder name)
        currentQueueSource = queueSource
        currentQueueSourceLabel = (folderPath as NSString).lastPathComponent

        // 6. Play the selected video
        // PlayerService will detect media browser context and resolve stream/captions on-demand
        let videoToPlay = files[index].toVideo()
        playerService?.openVideo(videoToPlay)
    }

    /// Whether there are more items that can be loaded from the queue source.
    func hasMoreItems() -> Bool {
        guard let source = currentQueueSource else { return false }
        return source.supportsContinuation
    }

    #if os(iOS)
    /// Called when a song starts, also while the app is in the background.
    @ObservationIgnored var onSongStarted: (() -> Void)?

    // MARK: - Shuffle

    /// Upcoming songs that came with a list or from Shuffle. Songs that were
    /// added by hand are not among them: those play first and always stay.
    @ObservationIgnored private var fillers: Set<QueuedVideo.ID> = []
    /// The list in its own order, for when Shuffle is turned off.
    @ObservationIgnored private var listOrder: [QueuedVideo.ID] = []
    /// Whether the list is one that somebody put together, like a playlist or
    /// Favorites, rather than a place where a song was found, like Search.
    @ObservationIgnored private var isOwnList = false
    /// Whether the queue already holds songs that go with what is playing.
    @ObservationIgnored private var hasMatchingSongs = false
    @ObservationIgnored private var shuffleTask: Task<Void, Never>?
    /// Songs of this session, so that Shuffle doesn't repeat them.
    @ObservationIgnored private var heard: [PlayerSongMark] = []
    /// The song that Shuffle started with. It sets the style.
    @ObservationIgnored private var shuffleSeed: Video?
    /// Songs that Shuffle put in the queue.
    @ObservationIgnored private var shuffledIn: Set<VideoID> = []

    private static func isPutTogether(_ source: QueueSource?, label: String?, count: Int) -> Bool {
        guard count > 1, let label else { return false }
        if case .search = source { return false }
        let places = [
            String(localized: "queue.source.history"), String(localized: "queue.source.continueWatching"),
            String(localized: "videoInfo.section.relatedVideos"), "You May Like", "Related Songs", "Up Next"
        ]
        return !places.contains(label)
    }

    private static func mark(_ video: Video) -> PlayerSongMark {
        PlayerSongMark(title: video.title, artist: video.author.name)
    }

    private func queueModeChanged() {
        shuffleTask?.cancel()
        shuffleTask = nil
        guard let playerState else { return }
        if playerState.queueMode == .shuffle {
            shuffleUpcoming()
            switch playerState.playbackState {
            case .playing, .paused, .buffering, .ready, .ended: continueShuffle()
            default: break // It follows when the song starts.
            }
        } else {
            // What is left of the list goes back to its own order.
            let place = Dictionary(listOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let queue = playerState.queue
            let list = queue.filter { place[$0.id] != nil }.sorted { place[$0.id, default: 0] < place[$1.id, default: 0] }
            playerState.setQueue(queue.filter { !fillers.contains($0.id) } + list
                + queue.filter { fillers.contains($0.id) && place[$0.id] == nil })
        }
        refreshPreloadAfterQueueEdit()
    }

    /// Puts the upcoming songs in shuffled order, so that the queue shows what
    /// really comes next and the next song can be prepared.
    private func shuffleUpcoming() {
        guard let playerState else { return }
        let queue = playerState.queue
        let list = queue.filter { fillers.contains($0.id) }
        var dice = SystemRandomNumberGenerator()
        playerState.setQueue(queue.filter { !fillers.contains($0.id) } + PlayerSongRadio.shuffled(
            list, artist: \.video.author.name, after: playerState.currentVideo?.author.name ?? "",
            window: list.count, using: &dice
        ))
    }

    /// With Shuffle on, keeps songs coming that go with the one playing. A
    /// playlist or Favorites plays through first.
    private func continueShuffle() {
        guard let playerState, playerState.queueMode == .shuffle,
              let song = playerState.currentVideo, PlayerSongSuggestions.canSuggest(for: song) else { return }
        let replacesList = !isOwnList && !hasMatchingSongs
        guard replacesList || playerState.queue.count < (hasMatchingSongs ? 6 : 2) else { return }
        if !hasMatchingSongs { shuffleSeed = song }
        let seed = shuffleSeed ?? song
        let upcoming = replacesList ? playerState.queue.filter { !fillers.contains($0.id) } : playerState.queue
        let coming = upcoming.map { Self.mark($0.video) } + [Self.mark(song)]
        let past = heard
        shuffleTask?.cancel()
        shuffleTask = Task { [weak self] in
            var next = await PlayerSongSuggestions.next(after: song, seed: seed, besides: coming + past)
            // After hours of one style, the songs from the start may come again.
            if next.count < 5 {
                next = await PlayerSongSuggestions.next(after: song, seed: seed, besides: coming + past.suffix(20))
            }
            guard !Task.isCancelled, let self else { return }
            defer { self.shuffleTask = nil }
            guard !next.isEmpty, let playerState = self.playerState, playerState.queueMode == .shuffle,
                  playerState.currentVideo?.id == song.id else { return }

            let queue = playerState.queue
            let kept = replacesList ? queue.filter { !self.fillers.contains($0.id) } : queue
            var dice = SystemRandomNumberGenerator()
            let items = PlayerSongRadio.shuffled(
                next, artist: \.author.name, after: (kept.last?.video ?? song).author.name, using: &dice
            ).prefix(25).map { QueuedVideo(video: $0, queueSource: .manual) }
            playerState.setQueue(kept + items)
            self.fillers = self.fillers.union(items.map(\.id))
            self.shuffledIn = self.shuffledIn.union(items.map(\.video.id))
            self.hasMatchingSongs = true
            self.currentQueueSource = .manual
            self.currentQueueSourceLabel = "Songs like \(PlayerSongText.title(seed.title, channel: seed.author.name))"
            LoggingService.shared.logPlayer("Shuffle: \(items.count) songs that go with \(seed.id.videoID)")
            self.preloadNextQueueStream()
        }
    }

    /// Where the songs of the queue came from, to keep with a session.
    var shelf: PlayerSession.Shelf {
        PlayerSession.Shelf(
            source: currentQueueSource, label: currentQueueSourceLabel, fillers: fillers, order: listOrder,
            isOwnList: isOwnList, hasMatchingSongs: hasMatchingSongs
        )
    }

    /// Puts a queue back the way it was.
    func bringBack(_ session: PlayerSession) {
        clearQueue()
        playerState?.clearHistory()
        session.history.forEach { playerState?.pushToHistory($0) }
        playerState?.setQueue(session.queue)
        currentQueueSource = session.shelf.source
        currentQueueSourceLabel = session.shelf.label
        fillers = session.shelf.fillers
        listOrder = session.shelf.order
        isOwnList = session.shelf.isOwnList
        hasMatchingSongs = session.shelf.hasMatchingSongs
    }

    /// Gives songs that go with the current one a moment to arrive, before a
    /// song from the list they are about to replace is played instead.
    func shuffleArrives() async {
        let limit = Date().addingTimeInterval(2.5)
        while !isOwnList, !hasMatchingSongs, shuffleTask != nil, Date() < limit {
            try? await Task.sleep(for: .milliseconds(80))
        }
    }

    private func rememberHeard() {
        guard let song = playerState?.currentVideo else { return }
        let mark = Self.mark(song)
        // A song that was picked somewhere else asks for songs like itself.
        if hasMatchingSongs, !shuffledIn.contains(song.id), !heard.contains(mark) { hasMatchingSongs = false }
        heard.removeAll { $0 == mark }
        heard.append(mark)
        if heard.count > 150 { heard.removeFirst(heard.count - 150) }
    }
    #endif

    // MARK: - Proactive Continuation Loading

    /// Called when a video starts playing to trigger proactive loading.
    /// This ensures next videos are pre-loaded before the user reaches the end of the queue,
    /// and preloads streams for the next video for seamless transitions.
    func onVideoStarted() {
        guard isQueueEnabled else { return }
        #if os(iOS)
        onSongStarted?()
        rememberHeard()
        continueShuffle()
        #endif

        let queueCount = playerState?.queue.count ?? 0

        // Load more videos when approaching the end of the queue
        if queueCount <= continuationThreshold && hasMoreItems() && !isLoadingMore {
            Task {
                try? await loadMoreQueueItems()
            }
        }

        // Preload streams for next video
        preloadNextQueueStream()
    }

    /// Loads more items from the queue source using continuation.
    func loadMoreQueueItems() async throws {
        guard let source = currentQueueSource,
              source.supportsContinuation,
              let contentSource = source.contentSource,
              let instance = instancesManager?.instance(for: contentSource),
              !isLoadingMore else {
            return
        }

        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let result = try await loadVideosFromSource(source, instance: instance)
            #if os(iOS)
            let before = Set(playerState?.queue.map(\.id) ?? [])
            playerState?.addToQueue(result.videos, queueSource: source)
            fillers = fillers.union(playerState?.queue.map(\.id).filter { !before.contains($0) } ?? [])
            #else
            playerState?.addToQueue(result.videos, queueSource: source)
            #endif

            // Update continuation token for next load
            currentQueueSource = source.withContinuation(result.continuation)
        } catch {
            // Log error but don't throw - continuation loading is best-effort
            LoggingService.shared.logPlayerError("Failed to load more queue items", error: error)
        }
    }

    // MARK: - Stream Preloading

    /// Task for current preload operation (cancellable).
    private var preloadTask: Task<Void, Never>?

    func cancelStreamPreload() {
        preloadTask?.cancel()
        preloadTask = nil
    }

    /// Preloads streams for the next video in queue for seamless transitions.
    func preloadNextQueueStream() {
        guard isQueueEnabled else { return }
        guard let playerState, let nextItem = playerState.queue.first else { return }

        #if os(iOS)
        if case .global(let provider) = nextItem.video.id.source,
           provider == ContentSource.youtubeProvider {
            let upcoming = Array(playerState.queue.prefix(3).map { $0.video })
            preloadTask?.cancel()
            preloadTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, playerState.playbackState == .playing,
                      playerState.queue.first?.id == nextItem.id else { return }
                // Use the shared expiry-aware cache, including history items
                // with old stored URLs. Prepare up to three sequentially.
                await LocalYouTubeKit.warm(upcoming, limit: 3)
                // The next cover too, so that the change of song has no gap.
                guard !Task.isCancelled else { return }
                await PlayerAmbience.shared.prepare(nextItem.video)
            }
            return
        }
        #endif

        // Skip if already has stream loaded
        guard nextItem.stream == nil else { return }

        // Skip preloading for media source videos (SMB, etc.) - streams are resolved locally
        guard !nextItem.video.isFromMediaSource else { return }

        // Cancel any existing preload
        preloadTask?.cancel()

        preloadTask = Task {
            #if os(iOS)
            // Give the selected song priority over speculative network requests.
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, playerState.playbackState == .playing,
                  playerState.queue.first?.id == nextItem.id else { return }
            #endif
            await performStreamPreload(for: nextItem, at: 0)
        }
    }

    private func performStreamPreload(for item: QueuedVideo, at index: Int) async {
        #if os(iOS)
        if case .global(let provider) = item.video.id.source,
           provider == ContentSource.youtubeProvider,
           !item.video.isLive, !item.video.isUpcoming {
            // Warm the short-lived resolver cache. Don't retain expiring stream
            // URLs in queue items, and don't invoke the slow server on failure.
            _ = try? await LocalYouTubeKit.resolve(videoID: item.video.id.videoID)
            return
        }
        #endif
        guard let instance = instancesManager?.instance(for: item.video) else { return }

        do {
            // Fetch streams from API
            let result = try await contentService.videoWithStreamsAndCaptions(
                id: item.video.id.videoID,
                instance: instance
            )

            // Check if cancelled or queue changed
            guard !Task.isCancelled else { return }
            guard let playerState, index < playerState.queue.count,
                  playerState.queue[index].video.id == item.video.id else { return }

            // Select best streams using PlayerService's logic
            guard let playerService else { return }
            let (stream, audioStream) = playerService.selectStreamsForPreload(from: result.streams)

            // Update queue item with full video details and preloaded streams
            playerState.updateQueueItemWithPreload(at: index, video: result.video, stream: stream, audioStream: audioStream)

        } catch {
            // Silent failure - streams will be fetched on-demand when video plays
        }
    }

    // MARK: - Source-Specific Loading

    private func loadVideosFromSource(
        _ source: QueueSource,
        instance: Instance
    ) async throws -> (videos: [Video], continuation: String?) {
        switch source {
        case .playlist(let playlistID, let continuation):
            // For playlists, we need to fetch the playlist and get videos
            // Note: Current API doesn't support playlist continuation, so return empty
            // This can be enhanced when the API supports it
            _ = (playlistID, continuation)
            return ([], nil)

        case .search(let query, _):
            // Search uses page numbers, not continuation tokens
            // For now, we don't support search continuation in queue
            _ = query
            return ([], nil)

        case .manual:
            // Manual entries don't have continuation
            return ([], nil)

        case .mediaBrowser:
            // Media browser folders are fully loaded, no continuation needed
            return ([], nil)
        }
    }

}
