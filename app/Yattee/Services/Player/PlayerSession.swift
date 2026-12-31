//
//  PlayerSession.swift
//  Player
//
//  What was playing and what was to come. Kept when the player is closed and
//  when the app leaves the screen, so that a queue never just disappears.
//

import Foundation

struct PlayerSession: Codable, Sendable {
    var video: Video
    /// Where in the song it was.
    var time: TimeInterval
    var queue: [QueuedVideo]
    var history: [QueuedVideo]
    var shelf: Shelf
    var savedAt = Date()

    /// What the queue knows about where its songs came from.
    struct Shelf: Codable, Sendable {
        var source: QueueSource?
        var label: String?
        var fillers: Set<QueuedVideo.ID> = []
        /// All songs of the list. Favorites and playlists are read again instead.
        var list: [QueuedVideo]?
        /// Which of them it is.
        var library: String?
        var isOwnList = false
        var hasMatchingSongs = false
    }
}

/// Holds on to the last session, also on disk.
@MainActor @Observable
final class PlayerSessionKeeper {
    private(set) var last: PlayerSession?
    @ObservationIgnored private let file: URL

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("Player/session.json")) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        last = try? JSONDecoder().decode(PlayerSession.self, from: data)
    }

    /// Keeps what plays now. Without a song there is nothing to keep, and the last session stays.
    @discardableResult
    func keep(_ environment: AppEnvironment) -> PlayerSession? {
        let state = environment.playerService.state
        guard let video = state.currentVideo, !video.isLive, !video.isFromMediaSource,
              !environment.settingsManager.incognitoModeEnabled else { return nil }
        // Addresses of sound and picture are only good for some hours.
        func plain(_ items: [QueuedVideo]) -> [QueuedVideo] {
            items.filter { !$0.video.isFromMediaSource }.map { item in
                QueuedVideo(
                    id: item.id, video: item.video, stream: nil, audioStream: nil, captions: [],
                    startTime: nil, addedAt: item.addedAt, queueSource: item.queueSource
                )
            }
        }
        var shelf = environment.queueManager.shelf
        shelf.list = shelf.list.map(plain)
        let session = PlayerSession(video: video, time: state.currentTime, queue: plain(state.queue), history: plain(state.history), shelf: shelf)
        last = session
        let file = self.file
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(session) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return session
    }

    func forget() {
        last = nil
        try? FileManager.default.removeItem(at: file)
    }
}

extension AppEnvironment {
    /// Stops the music and puts the player away. The queue comes back with Undo,
    /// or by playing the same song from Home.
    func closePlayer() {
        let state = playerService.state
        let session = sessions.keep(self)
        let wasOpen = navigationCoordinator.isPlayerExpanded
        state.isClosingVideo = true
        queueManager.clearQueue()
        // The sound goes first, so that nothing of it is left when the window closes.
        playerService.stop()
        navigationCoordinator.isPlayerExpanded = false
        guard let session else { return }
        let waiting = session.queue.count
        toastManager.show(
            scopes: [.main], category: .info, title: String(localized: "Player closed"),
            subtitle: waiting == 0 ? nil : waiting == 1 ? String(localized: "1 song was up next") : String(localized: "\(waiting) songs were up next"),
            action: ToastAction(label: String(localized: "Undo")) { [weak self] in
                self?.bringBack(session, at: session.time, expands: wasOpen)
            },
            autoDismissDelay: 7
        )
    }

    /// Plays a kept session again, with its queue.
    func bringBack(_ session: PlayerSession, at time: TimeInterval = 0, expands: Bool = true) {
        queueManager.bringBack(session)
        playerService.openVideo(session.video, startTime: time, forceStartTime: true, expands: expands)
    }

    /// The kept session, if it was this song that played.
    func session(with video: Video) -> PlayerSession? {
        guard let last = sessions.last, last.video.id == video.id, !last.queue.isEmpty else { return nil }
        return last
    }
}
