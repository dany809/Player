//
//  PlayerService+Sound.swift
//  Player
//
//  How songs follow each other. A song that crosses into the next one, or joins
//  it without a pause, plays on in an engine of its own while the next one
//  starts in another.
//

import Foundation

/// The song before, which still plays while the next one starts.
struct PlayerLeavingSong {
    let engine: MPVBackend
    /// Seconds that the two are heard together.
    let overlap: Double
}

/// The video before. It stays on the screen over the next song, and goes away as slowly as its sound.
struct PlayerLeavingPicture {
    let engine: MPVBackend
    /// How wide it is for its height
    let shape: Double
    /// Seconds that it takes to go, once the next song has begun.
    var fades: Double?
}

extension PlayerService {
    private var sound: PlayerSoundChoices { PlayerSound.shared.choices }

    /// Listens to the sound settings, for the song that is on.
    func followSoundChoices() {
        PlayerSound.shared.onChange = { [weak self] old in
            guard let self, let engine = currentBackend as? MPVBackend else { return }
            let new = PlayerSound.shared.choices
            if PlayerSound.filter(new) != PlayerSound.filter(old) { engine.applyEqualizer() }
            if new.levels != old.levels { level(engine) }
        }
    }

    /// One loudness for all songs. What isn't known yet is asked for while the
    /// song already plays.
    func level(_ engine: MPVBackend) {
        guard let song = state.currentVideo else { return }
        guard sound.levels, song.isOnYouTube else { return engine.setGain(0) }
        let id = song.id.videoID
        if let known = PlayerLoudness.ofKnown(id) { return engine.setGain(PlayerSound.gain(forLoudness: known)) }
        engine.setGain(0)
        Task { [weak self, weak engine] in
            let loudness = await PlayerLoudness.of(id)
            guard let self, let engine, currentBackend === engine, state.currentVideo?.id == song.id, sound.levels else { return }
            engine.setGain(PlayerSound.gain(forLoudness: loudness))
        }
    }

    /// Looks up the next song's loudness early, so that it starts right.
    func lookUpLoudness(of song: Video?) {
        guard sound.levels, let song, song.isOnYouTube, PlayerLoudness.ofKnown(song.id.videoID) == nil else { return }
        Task { _ = await PlayerLoudness.of(song.id.videoID) }
    }

    // MARK: - From one song into the next

    /// How long the song that is on and the next one overlap: some seconds for a
    /// crossfade, almost nothing for an album. Nil when the next one just follows.
    private var overlap: Double? {
        guard !PlayerSleepTimer.shared.stopsAfterSong, state.queueMode != .repeatOne, let song = state.currentVideo, !song.isLive,
              settingsManager?.queueAutoPlayNext != false, (settingsManager?.queueAutoPlayCountdown ?? 0) == 0,
              let next = state.queue.first?.video, !next.isLive,
              // The small window over other apps shows one video at a time.
              state.pipState != .active, state.rate == .x1 else { return nil }
        let isAlbum = sound.joinsAlbums && song.isArtTrack && next.isArtTrack && song.author.id == next.author.id
            && state.queueMode != .shuffle && queueManager?.isPlayingAlbum == true
        // Songs of an album belong together as they are.
        if isAlbum { return 0.04 }
        let seconds = sound.crossfade
        return seconds >= 1 && state.duration > seconds * 2 + 8 ? seconds : nil
    }

    /// Called as the song goes on. Near its end, it moves on to the next one.
    func crossIfDue(at time: TimeInterval) {
        guard leaving == nil, state.playbackState == .playing, state.duration > 20, time > 5 else { return }
        let left = state.duration - time
        guard left < 15, left > 0.1, let overlap, let engine = currentBackend as? MPVBackend else { return }
        // The next one needs a moment to load, unless it stands ready. Then it waits for its turn.
        let isReady = isNextSongReady
        guard isReady || left > 0.6, left <= overlap + (isReady ? 0.8 : overlap < 1 ? 2.5 : 1.6) else { return }
        LoggingService.shared.logPlayer("Sound: goes on to the next song \(String(format: "%.1f", left))s before the end, overlap \(overlap)s")
        leaving = PlayerLeavingSong(engine: engine, overlap: overlap)
        if state.showsPicture { leavingPicture = PlayerLeavingPicture(engine: engine, shape: state.displayAspectRatio) }
        engine.delegate = nil
        letGoOfBackend()
        isCrossing = true
        state.keepsPlaying = true
        // When the next one takes longer than this one still plays, it shows that it loads.
        engine.onSongOver = { [weak self] in
            guard let self, state.keepsPlaying else { return }
            state.keepsPlaying = false
            state.setPlaybackState(.loading)
        }
        songEnded()
    }

    /// Waits with the next song until the last one is as good as over.
    func waitForLeavingSong() async {
        guard let leaving else { return }
        let engine = leaving.engine, latest = Date().addingTimeInterval(leaving.overlap + 4)
        while self.leaving?.engine === engine, engine.timeLeft > leaving.overlap, engine.isPlaying, Date() < latest, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(engine.timeLeft - leaving.overlap > 0.3 ? 60 : 8))
        }
    }

    /// The next song starts now.
    func startAfterLeavingSong(_ engine: MPVBackend) {
        state.keepsPlaying = false
        level(engine)
        guard let leaving else { return }
        if leaving.overlap >= 1 {
            // The next one may have come late. Then there is less time for both.
            let seconds = min(leaving.overlap, max(0.4, leaving.engine.timeLeft))
            leavingPicture?.fades = seconds
            engine.startSoftly(over: seconds)
            leaving.engine.fade(to: 0, over: seconds) { [weak self] in self?.finishLeaving() }
        } else {
            // The album goes on at full loudness, from the first moment.
            engine.startSoftly(over: 0.01)
            leavingPicture?.fades = 0.35
            let last = leaving.engine
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                if self?.leaving?.engine === last { self?.finishLeaving() }
            }
        }
    }

    /// The next one can't be played. The last one still ends as it should.
    func letLeavingSongEnd() {
        state.keepsPlaying = false
        guard let engine = leaving?.engine else { return }
        leavingPicture?.fades = min(3, engine.timeLeft)
        engine.fade(to: 0, over: min(3, engine.timeLeft)) { [weak self] in
            if self?.leaving?.engine === engine { self?.finishLeaving() }
        }
    }

    /// The last song is over, or it has to be: somebody paused, skipped or closed.
    func finishLeaving() {
        state.keepsPlaying = false
        if leavingPicture != nil { leavingPicture = nil }
        guard let engine = leaving?.engine else { return }
        leaving = nil
        engine.stop()
        // Rests until the next change, which spares making a new one.
        resting = engine
    }

    // MARK: - Stopping softly

    /// For the sleep timer: the music goes away slowly, then it pauses.
    func fadeAway(over seconds: Double = 8) {
        guard state.playbackState == .playing, let engine = currentBackend as? MPVBackend else { return pause() }
        engine.fade(to: 0, over: seconds) { [weak self] in
            guard let self, currentBackend === engine else { return }
            pause()
        }
    }
}

extension Video {
    var isOnYouTube: Bool { if case .global(let provider) = id.source { provider == ContentSource.youtubeProvider } else { false } }
}
