#!/usr/bin/env python3
"""Publish next-track identity immediately and give remote transitions a bounded
iOS background execution window. Preserve actual playing/paused status."""
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path,old,new,count=1):
    p=root/path
    s=p.read_text()
    n=s.count(old)
    assert n==count, f"{path}: expected {count}, found {n}: {old[:100]}"
    p.write_text(s.replace(old,new))
np="Services/Player/NowPlayingService.swift"
edit(np,"""    private var cachedNowPlayingInfo: [String: Any]?""","""    private var cachedNowPlayingInfo: [String: Any]?
    private var artworkTask: Task<Void, Never>?
    private var artworkRequestVideoID: VideoID?
    private var artworkGeneration = UUID()
    #if os(iOS)
    private var pendingTrack = false
    private var remoteSkipTask: Task<Void, Never>?
    private var remoteSkipID: UUID?
    private var remoteBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    #endif""")
edit(np,"""        currentVideo = video

        // Use DeArrow title""","""        if currentVideo?.id != video.id {
            artworkTask?.cancel()
            artworkTask = nil
            artworkRequestVideoID = nil
            artworkGeneration = UUID()
            artworkImage = nil
        }
        currentVideo = video
        #if os(iOS)
        if isPlaying { pendingTrack = false }
        #endif

        // Use DeArrow title""")
edit(np,"""    /// Updates playback time without changing other metadata.""","""    #if os(iOS)
    /// A selected track is visible immediately, at rate zero until audio starts.
    func publishPendingTrack(_ video: Video, startTime: TimeInterval) {
        guard currentVideo?.id != video.id else { return }
        pendingTrack = true
        updateNowPlaying(video: video, currentTime: max(0, startTime),
                         duration: video.duration, isPlaying: false)
        LoggingService.shared.logPlayer("Remote UI: published selected track before stream load")
    }
    #endif

    /// Updates playback time without changing other metadata.""")
edit(np,"""        PerfCounter.count("nowPlaying.update")""","""        #if os(iOS)
        guard !pendingTrack else { return }
        #endif
        PerfCounter.count("nowPlaying.update")""")
edit(np,"""    func updatePlaybackRate(isPlaying: Bool, currentTime: TimeInterval? = nil) {
        LoggingService""","""    func updatePlaybackRate(isPlaying: Bool, currentTime: TimeInterval? = nil) {
        #if os(iOS)
        guard !pendingTrack else { return }
        #endif
        LoggingService""")
edit(np,"""    func updatePlaybackTimeImmediate(_ time: TimeInterval) {
        guard var info""","""    func updatePlaybackTimeImmediate(_ time: TimeInterval) {
        #if os(iOS)
        guard !pendingTrack else { return }
        #endif
        guard var info""")
edit(np,"""    func loadArtwork(from url: URL?, localPath: URL? = nil) async {
        // 1. Try local path""","""    func requestArtwork(for video: Video, localPath: URL? = nil) {
        guard currentVideo?.id == video.id, artworkRequestVideoID != video.id else { return }
        artworkTask?.cancel()
        artworkRequestVideoID = video.id
        let generation = artworkGeneration
        artworkTask = Task { [weak self] in
            await self?.loadArtwork(from: video.reliableThumbnailURL, localPath: localPath,
                                    generation: generation)
        }
    }

    private func loadArtwork(from url: URL?, localPath: URL?, generation: UUID) async {
        guard generation == artworkGeneration, !Task.isCancelled else { return }
        // 1. Try local path""")
edit(np,"""            let (data, _) = try await URLSession.shared.data(from: url)

            #if os(iOS) || os(tvOS)""","""            let (data, _) = try await URLSession.shared.data(from: url)
            guard generation == artworkGeneration, !Task.isCancelled else { return }

            #if os(iOS) || os(tvOS)""")
edit(np,"""    func clearNowPlaying() {
        cachedNowPlayingInfo = nil""","""    func clearNowPlaying() {
        artworkTask?.cancel()
        artworkTask = nil
        artworkRequestVideoID = nil
        artworkGeneration = UUID()
        #if os(iOS)
        pendingTrack = false
        #endif
        cachedNowPlayingInfo = nil""")
edit(np,"""    /// Configures remote commands based on current settings.""","""    #if os(iOS)
    // iOS may suspend the app while the old song is paused and the new stream
    // is loading. Request a finite background task for this user action only.
    private func startRemoteSkip(forward: Bool) {
        guard let playerService else { return }
        remoteSkipTask?.cancel()
        if let old = remoteSkipID { finishRemoteSkip(old) }
        let id = UUID()
        remoteSkipID = id
        let started = Date()
        if UIApplication.shared.applicationState != .active {
            remoteBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Track transition") { [weak self] in
                Task { @MainActor in
                    guard let self, self.remoteSkipID == id else { return }
                    self.remoteSkipTask?.cancel()
                    self.finishRemoteSkip(id)
                }
            }
        }
        remoteSkipTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.finishRemoteSkip(id) }
            guard !Task.isCancelled else { return }
            if forward {
                await playerService.playNext()
            } else {
                await playerService.playPrevious()
            }
            LoggingService.shared.logPlayer("Remote UI: transition took " + String(format: "%.2f", Date().timeIntervalSince(started)) + "s")
        }
    }

    private func finishRemoteSkip(_ id: UUID) {
        guard remoteSkipID == id else { return }
        remoteSkipID = nil
        remoteSkipTask = nil
        if remoteBackgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(remoteBackgroundTask)
            remoteBackgroundTask = .invalid
        }
    }
    #endif

    /// Configures remote commands based on current settings.""")
for fn,flag in [("playNext","true"),("playPrevious","false")]:
    edit(np,f"""            Task {{
                await self.playerService?.{fn}()
            }}
            return .success""",f"""            #if os(iOS)
            Task {{ @MainActor in self.startRemoteSkip(forward: {flag}) }}
            #else
            Task {{
                await self.playerService?.{fn}()
            }}
            #endif
            return .success""")
svc="Services/Player/PlayerService.swift"
edit(svc,"""    /// Plays a video with optional starting time.""","""    #if os(iOS)
    private func publishPendingNowPlaying(_ video: Video, startTime: TimeInterval = 0) {
        nowPlayingService.publishPendingTrack(video, startTime: startTime)
        requestNowPlayingArtwork(for: video)
    }
    #endif

    private func requestNowPlayingArtwork(for video: Video) {
        var localThumbnailURL: URL?
        if let downloadManager,
           let download = downloadManager.download(for: video.id),
           let path = download.localThumbnailPath {
            localThumbnailURL = downloadManager.downloadsDirectory().appendingPathComponent(path)
        }
        nowPlayingService.requestArtwork(for: video, localPath: localThumbnailURL)
    }

    /// Plays a video with optional starting time.""")
edit(svc,"""        // Set up audio session when playback actually starts (not at app launch)
        setupAudioSession()""","""        #if os(iOS)
        publishPendingNowPlaying(video, startTime: startTime ?? 0)
        #endif

        // Set up audio session when playback actually starts (not at app launch)
        setupAudioSession()""")
# The same comment appears in two playback entry points. Apply only within Next.
p=root/svc
s=p.read_text()
a=s.index("    func playNext() async {")
import re
m=re.search(r"^    (?:private )?func ",s[a+1:],flags=re.M)
b=a+1+m.start() if m else len(s)
segment=s[a:b]
anchor="        // Check if this is a media source video needing on-demand resolution"
if segment.count(anchor)==1:
    segment=segment.replace(anchor,"""        #if os(iOS)
        publishPendingNowPlaying(queuedVideo.video)
        #endif
"""+anchor)
    p.write_text(s[:a]+segment+s[b:])
# If the Next implementation has no such anchor, the common play entry below
# already publishes the selected item before its stream fetch.
edit(svc,"""            // Play the previous video, resuming from saved position
            await play(video: previous.video""","""            #if os(iOS)
            publishPendingNowPlaying(previous.video)
            #endif
            // Play the previous video, resuming from saved position
            await play(video: previous.video""")
# Also publish when selecting an item in the app before its async load task starts.
for args in ["video, stream: nil","video, stream: stream, audioStream: audioStream"]:
    edit(svc,f"""        state.setCurrentVideo({args})

        // Expand player immediately""",f"""        state.setCurrentVideo({args})
        #if os(iOS)
        publishPendingNowPlaying(video)
        #endif

        // Expand player immediately""")
p=root/svc
s=p.read_text()
a=s.index("            // Load artwork asynchronously (can happen in parallel with playback)")
b=s.index("            // Start playback",a)
s=s[:a]+"""            // Artwork has already been requested on iOS at selection time.
            // Other platforms use the same guarded request here.
            requestNowPlayingArtwork(for: videoForNowPlaying)

"""+s[b:]
p.write_text(s)
# Prevent a superseded remote operation from publishing metadata or changing state.
edit(svc,"""                // Check for cancellation after network fetch
                try Task.checkCancellation()

                self.availableStreams""","""                // Check for cancellation after network fetch
                try Task.checkCancellation()
                guard startupGeneration == playbackGeneration else { return }

                self.availableStreams""")
edit(svc,"""            LoggingService.shared.logPlayer("Setting up Now Playing info before backend.play()")""","""            try Task.checkCancellation()
            guard startupGeneration == playbackGeneration else { return }
            LoggingService.shared.logPlayer("Setting up Now Playing info before backend.play()")""")
print("Immediate system metadata, stale artwork protection, and finite remote transition execution applied.")
