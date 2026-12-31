//
//  PlayerService+Ahead.swift
//  Player
//
//  The next song stands ready in an engine of its own, loaded and paused, while the one before
//  still plays. So it starts at once when it is wanted, and songs cross on the second, also
//  where the connection is slow.
//

import SwiftUI

/// A song that was loaded before anybody asked for it.
struct PlayerSongAhead {
    let song: VideoID
    let engine: MPVBackend
    /// Whether it was Video mode
    let wantsPicture: Bool
    /// What YouTube has of it, and which of its videos that is
    let streams: [Stream]
    let source: String
    let stream: Stream
    let sound: Stream?
    /// Only the sound of a video, because the app was away
    let isWithoutPicture: Bool
    /// YouTube's addresses don't last for ever.
    let loadedAt = Date()
}

extension PlayerService {
    private var wantsPicture: Bool { settingsManager?.audioOnlyModeEnabled != true }

    /// Whether the song that comes next stands ready.
    var isNextSongReady: Bool { state.queue.first.map { songAhead(for: $0.video) != nil } ?? false }

    /// Lets go of a song that can't be played as it was loaded: YouTube's addresses belong to one connection.
    func followConnection() {
        LocalYouTubeKit.onForgotten = { [weak self] in
            if self?.ahead?.engine.hasWholeSong != true { self?.dropSongAhead() }
        }
    }

    /// A picture can't be kept while the app is away, and is wanted again when it is back.
    func songAheadFollows(_ phase: ScenePhase) {
        guard let ahead else { return }
        if phase == .background ? !ahead.stream.isAudioOnly : phase == .active && ahead.isWithoutPicture { dropSongAhead() }
    }

    /// Called as the song goes on. Loads the next one, once this one has all that it needs.
    func getNextSongReady(at time: TimeInterval) {
        guard aheadTask == nil, time > 1.5, Date() > aheadRests else { return }
        aheadRests = Date().addingTimeInterval(1)
        guard let next = songWorthLoading, songAhead(for: next) == nil else { return }
        aheadTask = Task { @MainActor [weak self] in
            await self?.loadAhead(next)
            self?.aheadTask = nil
        }
    }

    /// The song that comes next, unless something speaks against loading it now.
    private var songWorthLoading: Video? {
        guard state.playbackState == .playing, leaving == nil, !isCrossing, state.pipState != .active,
              state.queueMode != .repeatOne, !PlayerSleepTimer.shared.stopsAfterSong,
              let song = state.currentVideo, !song.isLive,
              let next = state.queue.first?.video, next.id != song.id, next.id != aheadRefused,
              next.isOnYouTube, !next.isLive, !next.isUpcoming,
              connectivityMonitor?.isOnline != false, connectivityMonitor?.isConstrained != true else { return nil }
        // The song that is on comes first.
        let left = state.duration - state.untrackedCurrentTime
        guard left > 4, state.untrackedBufferedTime - state.untrackedCurrentTime > min(12, left - 3) else { return nil }
        // A video costs a lot of mobile data.
        if wantsPicture, LocalYouTubeKit.isMetered || UIApplication.shared.applicationState == .inactive { return nil }
        return next
    }

    private func loadAhead(_ song: Video) async {
        let wantsPicture = wantsPicture
        // It was looked up when this song started. Nobody is asked twice.
        guard await LocalYouTubeKit.knows(song), let found = try? await localStreams(of: song), !Task.isCancelled else { return }
        let choice = selectStreamAndBackend(from: found.streams)
        // As in `play`: nobody sees the picture while the app is away.
        let isAway = UIApplication.shared.applicationState == .background
        let onlySound = isAway && choice.stream?.isVideoOnly == true ? choice.audioStream : nil
        let sound = onlySound == nil ? choice.audioStream : nil
        // YouTube serves the sound of a video first. There is time to wait for its picture.
        if wantsPicture, choice.stream?.isAudioOnly == true, await LocalYouTubeKit.isPictureComing(for: song) { return }
        guard !Task.isCancelled, let stream = onlySound ?? choice.stream, choice.backend == .mpv, !isAway || stream.isAudioOnly,
              let engine = try? ahead?.engine ?? resting ?? (backendFactory.createBackend(type: .mpv, replaces: false) as? MPVBackend) else { return }
        ahead = nil
        if resting === engine { resting = nil }
        do {
            let started = Date()
            try await engine.loadAhead(stream: stream, audioStream: sound, useEDL: settingsManager?.mpvUseEDLStreams ?? true)
            try Task.checkCancellation()
            ahead = PlayerSongAhead(
                song: song.id, engine: engine, wantsPicture: wantsPicture, streams: found.streams, source: found.source,
                stream: stream, sound: sound, isWithoutPicture: onlySound != nil
            )
            LoggingService.shared.logPlayer("Next song: ready after \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
        } catch {
            putAside(engine)
            guard !Task.isCancelled else { return }
            // It is asked for in the usual way when its turn comes. Here nobody tries again and again.
            aheadRefused = song.id
            LoggingService.shared.logPlayer("Next song: not ready, \(error.localizedDescription)")
        }
    }

    /// The song, if it stands ready and is still what the player would load now.
    func songAhead(for song: Video) -> PlayerSongAhead? {
        guard let ahead, ahead.song == song.id, ahead.engine.standsReady, ahead.wantsPicture == wantsPicture, state.pipState != .active,
              Date().timeIntervalSince(ahead.loadedAt) < 2400 else { return nil }
        return ahead
    }

    /// Hands over to the engine in which this song stands ready. The one of the last song goes silent and rests.
    func takeSongAhead(_ song: VideoID, _ stream: Stream, _ sound: Stream?) {
        // Something else is wanted, and it comes first.
        aheadTask?.cancel()
        guard let ready = ahead, ready.song == song, ready.stream.url == stream.url, ready.sound?.url == sound?.url, state.pipState != .active else { return }
        ahead = nil
        if let last = currentBackend as? MPVBackend {
            last.delegate = nil
            letGoOfBackend()
            Task { [weak self] in
                // The last moment of it fades out.
                try? await Task.sleep(for: .milliseconds(220))
                self?.putAside(last)
            }
        }
        resting = ready.engine
        LoggingService.shared.logPlayer("Next song: stood ready")
    }

    /// Whatever stands ready isn't wanted any more.
    func dropSongAhead() {
        aheadTask?.cancel()
        guard let engine = ahead?.engine else { return }
        ahead = nil
        putAside(engine)
    }

    private func putAside(_ engine: MPVBackend) {
        engine.stop()
        if resting == nil { resting = engine }
    }
}
