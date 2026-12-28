#!/usr/bin/env python3
"""Restore the live playback UI on foreground return, and guard stream recovery."""
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path, old, new, count=1):
    p=root/path
    s=p.read_text()
    n=s.count(old)
    if n!=count: raise RuntimeError(f"{path}: {n} matches, expected {count}: {old[:110]}")
    p.write_text(s.replace(old,new))

app="YatteeApp.swift"
edit(app,"    @Environment(\\.scenePhase) private var scenePhase".replace("\\\\","\\"),"""    @Environment(\\.scenePhase) private var scenePhase
    #if os(iOS)
    @State private var restoreNowPlayingOnForeground = false
    #endif""".replace("\\\\","\\"))
edit(app,"""            DeviceRotationManager.shared.handleScenePhase(newPhase)
            #endif""","""            DeviceRotationManager.shared.handleScenePhase(newPhase)

            // iOS does not expose a separate public event for tapping Now Playing
            // artwork/title. Restore the live player whenever the app is brought
            // back from background with a current song. Do not replay or seek it.
            if newPhase == .background {
                restoreNowPlayingOnForeground = true
            } else if newPhase == .active, restoreNowPlayingOnForeground {
                restoreNowPlayingOnForeground = false
                let player = appEnvironment.playerService
                if player.state.currentVideo != nil,
                   player.state.playbackState != .idle,
                   player.state.playbackState != .ended,
                   player.state.pipState != .active {
                    appEnvironment.navigationCoordinator.expandPlayer(animated: false)
                }
            }
            #endif""")

win="Views/Player/ExpandedPlayerWindow.swift"
edit(win,"""        guard expandedWindow == nil else { return }

        self.appEnvironment = appEnvironment""","""        if let existing = expandedWindow {
            // A retained expanded window may have lost key-window status while
            // the app was in the background. Reuse its live player and position.
            if !isHiding, UIApplication.shared.applicationState == .active {
                existing.makeKeyAndVisible()
                appEnvironment.navigationCoordinator.isPlayerWindowVisible = true
            }
            return
        }

        self.appEnvironment = appEnvironment""")
np="Services/Player/NowPlayingService.swift"
edit(np,"""        nowPlayingInfo[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue""","""        nowPlayingInfo[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        nowPlayingInfo[MPNowPlayingInfoPropertyExternalContentIdentifier] = video.id.id""")
svc="Services/Player/PlayerService.swift"
edit(svc,"""            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)""","""            #if os(iOS)
            if session.category != .playback || session.mode != .default {
                try session.setCategory(.playback, mode: .default)
            }
            try session.setActive(true)
            if !hasRegisteredInterruptionObserver {
                UIApplication.shared.beginReceivingRemoteControlEvents()
            }
            #else
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
            #endif""")
# Never keep retrying a URL the native player just rejected.
local="Services/Player/LocalYouTubeKit.swift"
edit(local,"    private static func expiry(for streams: [Stream]) -> Date {","""    static func invalidate(videoID: String) {
        cache.removeValue(forKey: videoID)
        inFlight.removeValue(forKey: videoID)?.task.cancel()
    }

    private static func expiry(for streams: [Stream]) -> Date {""")
edit(local,"""        if cache.count >= 12, let oldest = cache.min(by: { $0.value.date < $1.value.date }) {""","""        try Task.checkCancellation()
        if cache.count >= 12, let oldest = cache.min(by: { $0.value.date < $1.value.date }) {""")
edit(svc,"""    private var streamRefreshAttempts = 0
    private let maxStreamRefreshAttempts = 2""","""    private var streamRefreshAttempts = 0
    private let maxStreamRefreshAttempts = 2
    private var streamRefreshVideoID: VideoID?
    private var streamRefreshInFlight = false""")
edit(svc,"""        // Reset stream refresh counter for new video
        streamRefreshAttempts = 0""","""        // A retry of the same song must not reset its own retry budget.
        if streamRefreshVideoID != video.id {
            streamRefreshVideoID = video.id
            streamRefreshAttempts = 0
        }""")
# Reset the budget on explicit selection of a song, not on recursive retry.
edit(svc,"""        // The opening owns the player from here, before the load task even runs
        playbackGeneration += 1""","""        // The opening owns the player from here, before the load task even runs
        streamRefreshAttempts = 0
        streamRefreshVideoID = video.id
        playbackGeneration += 1""",2)
edit(svc,"""        // Check if we've exceeded refresh attempts
        streamRefreshAttempts += 1""","""        guard !streamRefreshInFlight else { return }
        streamRefreshInFlight = true
        defer { streamRefreshInFlight = false }
        let refreshGeneration = playbackGeneration
        if streamRefreshVideoID != video.id {
            streamRefreshVideoID = video.id
            streamRefreshAttempts = 0
        }

        // Check if we've exceeded refresh attempts
        streamRefreshAttempts += 1""")
edit(svc,"""            // Fetch fresh streams
            let (_, streams, captions) = try await fetchVideoStreamsAndCaptions(for: video)

            guard !streams.isEmpty else {""","""            // Fetch fresh streams; don't hand the backend its failed cached URL.
            #if os(iOS)
            if case .global(let provider) = video.id.source, provider == ContentSource.youtubeProvider {
                LocalYouTubeKit.invalidate(videoID: video.id.videoID)
            }
            #endif
            let (_, streams, captions) = try await fetchVideoStreamsAndCaptions(for: video)
            try Task.checkCancellation()
            guard playbackGeneration == refreshGeneration, state.currentVideo?.id == video.id else { return }

            guard !streams.isEmpty else {""")
edit(svc,"""            // Reset refresh counter on success
            streamRefreshAttempts = 0

            // Show success toast""","""            // play() reports errors internally. Keep the retry budget bounded
            // and do not report success unless this refresh actually started.
            guard playbackGeneration == refreshGeneration + 1,
                  state.currentVideo?.id == video.id,
                  state.playbackState == .playing || state.playbackState == .buffering else { return }

            // Show success toast""")
edit(svc,"""        } catch {
            LoggingService.shared.logPlayerError("Stream refresh failed", error: error)""","""        } catch {
            guard !Task.isCancelled, playbackGeneration == refreshGeneration,
                  state.currentVideo?.id == video.id else { return }
            LoggingService.shared.logPlayerError("Stream refresh failed", error: error)""")
edit(svc,"""        // Cancel any ongoing stream loading
        currentPlayTask?.cancel()
        currentPlayTask = nil""","""        // Cancel any ongoing stream loading
        currentPlayTask?.cancel()
        currentPlayTask = nil
        streamRefreshVideoID = nil
        streamRefreshAttempts = 0""")
# Old queue/history URLs can survive longer than the actual remote signature.
# Reuse the resolver's expiry-aware cache rather than raw stored network URLs.
for item in ("queuedVideo","previous"):
    a=f"""            var stream = {item}.stream
            var audioStream = {item}.audioStream"""
    b=a+f"""
            #if os(iOS)
            if case .global(let provider) = {item}.video.id.source,
               provider == ContentSource.youtubeProvider,
               stream?.url.isFileURL != true {{
                stream = nil
                audioStream = nil
            }}
            #endif"""
    edit(svc,a,b)
edit(svc,"""            if case .global = queuedVideo.video.id.source {
                Task { [weak self] in
                    await self?.loadOnlineStreams()
                }
            }""","""            if stream != nil, stream?.url.isFileURL != true,
               case .global = queuedVideo.video.id.source,
               state.currentVideo?.id == queuedVideo.video.id {
                Task { [weak self] in
                    await self?.loadOnlineStreams()
                }
            }""")
# A stale backend or stale async refresh must not start the previous track again.
edit(svc,"""    func backend(_ backend: any PlayerBackend, didRequestStreamRefresh atTime: TimeInterval?) {
        LoggingService.shared.logPlayer("Stream refresh requested at time: \\(atTime ?? -1)")

        Task {
            await refreshStreamsAndResume(atTime: atTime)
        }
    }""".replace("\\\\","\\"),"""    func backend(_ backend: any PlayerBackend, didRequestStreamRefresh atTime: TimeInterval?) {
        guard let currentBackend, currentBackend === backend else { return }
        let generation = playbackGeneration
        LoggingService.shared.logPlayer("Stream refresh requested at time: \\(atTime ?? -1)")

        Task {
            guard generation == playbackGeneration else { return }
            await refreshStreamsAndResume(atTime: atTime)
        }
    }""".replace("\\\\","\\"))
print("Foreground restoration, system media identity, and bounded stream recovery applied.")
