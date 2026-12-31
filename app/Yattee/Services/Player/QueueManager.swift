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

    /// The songs come from an album's page, in its order.
    var isPlayingAlbum: Bool {
        if case .playlist(let id, _) = currentQueueSource { id.hasPrefix("MPREb") } else { false }
    }

    /// Context for media browser queue playback (if playing from media browser).
    private(set) var mediaBrowserContext: MediaBrowserQueueContext?

    // MARK: - Initialization

    init(contentService: ContentService) {
        self.contentService = contentService
    }

    func setPlayerState(_ state: PlayerState) {
        self.playerState = state
        state.onQueueModeChange = { [weak self] old in self?.queueModeChanged(from: old) }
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

    /// Puts a song next. One that waits already moves up. It counts as added by hand then,
    /// so Shuffle leaves it there.
    func playNext(_ video: Video, queueSource: QueueSource? = nil) {
        guard isQueueEnabled else { return }
        if let waiting = playerState?.queue.first(where: { $0.video.id == video.id }) { playerState?.removeFromQueue(id: waiting.id) }
        playerState?.insertNext(video, queueSource: queueSource ?? .manual)

        // Update queue source if this is the first item
        if currentQueueSource == nil {
            currentQueueSource = queueSource
        }
        refreshPreloadAfterQueueEdit()
    }

    private func refreshPreloadAfterQueueEdit() {
        if playerState?.playbackState == .playing { preloadNextQueueStream() }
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
        shuffleTask?.cancel()
        shuffleTask = nil
        fillers = []
        list = []
        library = nil
        isOwnList = false
        heardOfList = []
        lastOfList = nil
        hasMatchingSongs = false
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

        clearQueue()
        if case .library(let id) = queueSource { library = id }
        isOwnList = Self.isPutTogether(queueSource, label: sourceLabel, count: videos.count)
        currentQueueSource = queueSource
        currentQueueSourceLabel = sourceLabel
        list = videos.map { video in
            let found = streamProvider?(video)
            return QueuedVideo(
                video: video, stream: found?.stream, audioStream: found?.audioStream, captions: found?.captions ?? [],
                queueSource: queueSource ?? .manual
            )
        }

        let after = list[(index + 1)...].filter { isOwnList || !$0.video.isLongMix }
        if isOwnList, playerState?.queueMode == .shuffle {
            // Shuffle plays all of the list, also what is above the song that was tapped.
            fill(with: after + list[..<index])
            shuffleUpcoming()
        } else {
            fill(with: after)
            // What is above it is where Previous leads to (skip if incognito or history disabled)
            if index > 0, settingsManager?.incognitoModeEnabled != true, settingsManager?.saveWatchHistory != false {
                playerState?.clearHistory()
                list[..<index].forEach { playerState?.pushToHistory($0) }
            }
            if playerState?.queueMode == .shuffle { shuffleUpcoming() }
        }

        // Play the video
        let videoToPlay = videos[index]
        if let stream = list[index].stream {
            playerService?.openVideo(videoToPlay, stream: stream, audioStream: list[index].audioStream)
        } else if let startTime {
            playerService?.openVideo(videoToPlay, startTime: startTime)
        } else {
            playerService?.openVideo(videoToPlay)
        }
    }

    /// Called when a song starts, also while the app is in the background.
    @ObservationIgnored var onSongStarted: (() -> Void)?

    // MARK: - Shuffle

    /// Upcoming songs that came with a list or from Shuffle. Songs that were
    /// added by hand are not among them: those play first and always stay.
    @ObservationIgnored private var fillers: Set<QueuedVideo.ID> = []
    /// Every song of the list that plays, in its own order.
    @ObservationIgnored private var list: [QueuedVideo] = []
    /// Whether the list is one that somebody put together, like a playlist or
    /// Favorites, rather than a place where a song was found, like Search.
    @ObservationIgnored private var isOwnList = false
    /// The ID in `QueueSource.library` when it is Favorites or a playlist. Then its own
    /// songs play and no others.
    @ObservationIgnored private var library: String?
    /// Songs of the list that were on since it began, or since it began again.
    @ObservationIgnored private var heardOfList: Set<VideoID> = []
    /// The last of them, for when another song was put in between.
    @ObservationIgnored private var lastOfList: VideoID?
    /// Reads Favorites or a playlist, by that ID.
    @ObservationIgnored var readLibrary: ((String) -> [Video]?)?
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
        if case .library = source { return true }
        guard count > 1, let label else { return false }
        if case .search = source { return false }
        let places = [
            String(localized: "queue.source.history"), String(localized: "queue.source.continueWatching"),
            String(localized: "videoInfo.section.relatedVideos"), "You May Like", "Related Songs"
        ]
        return !places.contains(label)
    }

    private static func mark(_ video: Video) -> PlayerSongMark {
        PlayerSongMark(title: video.title, artist: video.author.name)
    }

    private func queueModeChanged(from old: QueueMode) {
        shuffleTask?.cancel()
        shuffleTask = nil
        guard let playerState else { return }
        if playerState.queueMode == .shuffle {
            let songs = isOwnList && playerState.currentVideo != nil ? wholeList(besidesCurrent: true) : []
            if !songs.isEmpty { fill(with: songs) }
            shuffleUpcoming()
            switch playerState.playbackState {
            case .playing, .paused, .buffering, .ready, .ended: continueShuffle()
            default: break // It follows when the song starts.
            }
        } else if old == .shuffle {
            if isOwnList, playerState.currentVideo != nil, !wholeList().isEmpty {
                fill(with: restOfList())
            } else {
                // What is left of the list goes back to its own order.
                let place = Dictionary(list.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
                let queue = playerState.queue
                let known = queue.filter { place[$0.id] != nil }.sorted { place[$0.id, default: 0] < place[$1.id, default: 0] }
                playerState.setQueue(queue.filter { !fillers.contains($0.id) } + known
                    + queue.filter { fillers.contains($0.id) && place[$0.id] == nil })
            }
        }
        keepListGoing()
        refreshPreloadAfterQueueEdit()
    }

    // MARK: - The list

    /// Songs that were added by hand stay in front, and these follow. One that is among
    /// both is on once.
    private func fill(with songs: [QueuedVideo]) {
        guard let playerState else { return }
        let added = playerState.queue.filter { !fillers.contains($0.id) }, inFront = Set(added.map(\.video.id))
        // What was only waiting above the song that was tapped is not played yet.
        let waiting = Set(songs.map(\.id))
        playerState.removeFromHistory { waiting.contains($0.id) }
        fillers = waiting
        playerState.setQueue(added + songs.filter { !inFront.contains($0.video.id) })
    }

    /// The list as it is now. A favorite that was added since is one of them, and
    /// one that was taken away isn't.
    private func wholeList(besidesCurrent: Bool = false) -> [QueuedVideo] {
        if let library, let now = readLibrary?(library), !now.isEmpty {
            let there = Set(now.map(\.id)), known = Set(list.map(\.video.id))
            list = list.filter { there.contains($0.video.id) }
                + now.filter { !known.contains($0.id) }.map { QueuedVideo(video: $0, queueSource: .library(id: library)) }
        }
        let current = playerState?.currentVideo?.id
        return besidesCurrent ? list.filter { $0.video.id != current } : list
    }

    /// What comes after the song that is on, in the order of the list. When it repeats,
    /// what comes before it follows.
    private func restOfList() -> [QueuedVideo] {
        let songs = wholeList()
        let current = playerState?.currentVideo?.id
        guard let place = songs.firstIndex(where: { $0.video.id == current }) ?? songs.firstIndex(where: { $0.video.id == lastOfList })
        else { return songs }
        let rest = Array(songs[(place + 1)...])
        return playerState?.queueMode == .repeatAll ? rest + songs[..<place] : rest
    }

    /// The same songs again, for a list that begins once more: a queue can't hold one twice.
    private func anew(_ songs: [QueuedVideo]) -> [QueuedVideo] {
        songs.map { QueuedVideo(video: $0.video, stream: $0.stream, audioStream: $0.audioStream, captions: $0.captions, queueSource: $0.queueSource) }
    }

    /// Favorites and playlists begin again when all of their songs were on, in a new
    /// order with Shuffle. So does every list that repeats. The queue always shows how it goes on.
    private func keepListGoing() {
        guard let playerState, isOwnList, let current = playerState.currentVideo else { return }
        switch playerState.queueMode {
        case .shuffle:
            guard library != nil, playerState.queue.count < 2 else { return }
            let songs = wholeList()
            guard songs.count > 1 else { return }
            // Those that were just on, or are about to be, come last this time.
            let last = playerState.queue.last?.video ?? current
            heardOfList = Set(playerState.queue.map(\.video.id) + [current.id])
            var next = anew(inNewOrder(songs, after: last))
            // In a list of two, the same song could be on twice in a row.
            if next.first?.video.id == last.id { next.append(next.removeFirst()) }
            fillers.formUnion(next.map(\.id))
            playerState.setQueue(playerState.queue + next)
            LoggingService.shared.logPlayer("Shuffle: all \(songs.count) songs of the list again")
        case .repeatAll:
            guard playerState.queue.isEmpty else { return }
            let rest = restOfList()
            // A list of one song is that song again.
            let next = anew(rest.isEmpty ? wholeList() : rest)
            guard !next.isEmpty else { return }
            fillers = Set(next.map(\.id))
            playerState.setQueue(next)
        case .normal, .repeatOne: break
        }
    }

    /// Shuffled, and those that were on already come after the others.
    private func inNewOrder(_ songs: [QueuedVideo], after last: Video?) -> [QueuedVideo] {
        var dice = SystemRandomNumberGenerator(), result: [QueuedVideo] = []
        for part in [songs.filter { !heardOfList.contains($0.video.id) }, songs.filter { heardOfList.contains($0.video.id) }] {
            result += PlayerSongRadio.shuffled(
                part, artist: \.video.author.name, after: (result.last?.video ?? last)?.author.name ?? "", window: part.count, using: &dice
            )
        }
        return result
    }

    /// Puts the upcoming songs in shuffled order, so that the queue shows what
    /// really comes next and the next song can be prepared.
    private func shuffleUpcoming() {
        guard let playerState else { return }
        let queue = playerState.queue
        let added = queue.filter { !fillers.contains($0.id) }, others = queue.filter { fillers.contains($0.id) }
        playerState.setQueue(added + inNewOrder(others, after: added.last?.video ?? playerState.currentVideo))
    }

    /// With Shuffle on, keeps songs coming that go with the one playing. An album
    /// or a mix plays through first. Favorites and playlists stay among themselves.
    private func continueShuffle() {
        guard let playerState, playerState.queueMode == .shuffle, library == nil,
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
            source: currentQueueSource, label: currentQueueSourceLabel, fillers: fillers,
            // Favorites and playlists are read again
            list: library?.isEmpty == false ? nil : list, library: library,
            isOwnList: isOwnList, hasMatchingSongs: hasMatchingSongs
        )
    }

    private func take(_ shelf: PlayerSession.Shelf) {
        currentQueueSource = shelf.source
        currentQueueSourceLabel = shelf.label
        fillers = shelf.fillers
        list = shelf.list ?? []
        isOwnList = shelf.isOwnList
        hasMatchingSongs = shelf.hasMatchingSongs
        // The version before this one only kept the name.
        let isFavorites = shelf.isOwnList && !shelf.hasMatchingSongs && shelf.label == String(localized: "queue.source.bookmarks")
        library = shelf.library ?? (isFavorites ? QueueSource.favorites : nil)
    }

    /// Undoes clearing the queue.
    func putBack(_ songs: [QueuedVideo], _ shelf: PlayerSession.Shelf) {
        playerState?.setQueue(songs)
        take(shelf)
        refreshPreloadAfterQueueEdit()
    }

    /// Puts a queue back the way it was.
    func bringBack(_ session: PlayerSession) {
        clearQueue()
        playerState?.clearHistory()
        session.history.forEach { playerState?.pushToHistory($0) }
        playerState?.setQueue(session.queue)
        take(session.shelf)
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
        if isOwnList {
            heardOfList.insert(song.id)
            if list.contains(where: { $0.video.id == song.id }) { lastOfList = song.id }
        }
        let mark = Self.mark(song)
        // A song that was picked somewhere else asks for songs like itself.
        if hasMatchingSongs, !shuffledIn.contains(song.id), !heard.contains(mark) { hasMatchingSongs = false }
        heard.removeAll { $0 == mark }
        heard.append(mark)
        if heard.count > 150 { heard.removeFirst(heard.count - 150) }
    }

    // MARK: - Proactive Continuation Loading

    /// Called when a video starts playing to trigger proactive loading.
    /// This ensures next videos are pre-loaded before the user reaches the end of the queue,
    /// and preloads streams for the next video for seamless transitions.
    func onVideoStarted() {
        guard isQueueEnabled else { return }
        onSongStarted?()
        rememberHeard()
        continueShuffle()
        keepListGoing()

        // Preload streams for next video
        preloadNextQueueStream()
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

        // Skip if already has stream loaded
        guard nextItem.stream == nil else { return }

        // Skip preloading for media source videos (SMB, etc.) - streams are resolved locally
        guard !nextItem.video.isFromMediaSource else { return }

        // Cancel any existing preload
        preloadTask?.cancel()

        preloadTask = Task {
            // Give the selected song priority over speculative network requests.
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, playerState.playbackState == .playing,
                  playerState.queue.first?.id == nextItem.id else { return }
            await performStreamPreload(for: nextItem, at: 0)
        }
    }

    private func performStreamPreload(for item: QueuedVideo, at index: Int) async {
        if case .global(let provider) = item.video.id.source,
           provider == ContentSource.youtubeProvider,
           !item.video.isLive, !item.video.isUpcoming {
            // Warm the short-lived resolver cache. Don't retain expiring stream
            // URLs in queue items, and don't invoke the slow server on failure.
            _ = try? await LocalYouTubeKit.resolve(videoID: item.video.id.videoID)
            return
        }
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
}
