//
//  MPVBackend.swift
//  Yattee
//
//  MPV-based player backend supporting all video formats.
//

import Foundation
import AVFoundation
import SwiftUI
import Combine
import Libmpv
import CoreMedia
import CoreVideo

import UIKit

/// MPV-based player backend implementation.
/// Supports all video formats including VP9, AV1, and DASH.
@MainActor
final class MPVBackend: PlayerBackend {
    // MARK: - PlayerBackend Properties

    let backendType: PlayerBackendType = .mpv

    weak var delegate: PlayerBackendDelegate?

    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var bufferedTime: TimeInterval = 0
    private(set) var isReady: Bool = false
    private(set) var isPlaying: Bool = false
    private(set) var hasReachedEOF: Bool = false

    var rate: Float {
        get { _rate }
        set {
            _rate = newValue
            mpvClient?.setProperty("speed", Double(newValue))
        }
    }

    private var trackTransitionMuted = false

    func silenceForTrackChange() {
        let wasPlaying = isPlaying
        isPlaying = false
        guard wasPlaying, PlayerSound.shared.choices.fades else { return silence() }
        fade(to: 0, over: 0.14) { [weak self] in self?.silence() }
    }

    private func silence() {
        trackTransitionMuted = true
        applyVolume()
        mpvClient?.pause()
    }

    // MARK: - Fades

    /// From 0, silent, to 1. On top of the volume.
    private var fadeLevel: Float {
        get {
            let part = fading.seconds > 0 ? (ContinuousClock.now - fading.start) / .seconds(fading.seconds) : 1
            return Float(MPVClient.fadeLevel(from: fading.from, to: fading.to, part: part))
        }
        set { fading = (Double(newValue), Double(newValue), 0, .now) }
    }
    private var fading: (from: Double, to: Double, seconds: Double, start: ContinuousClock.Instant) = (1, 1, 0, .now)
    private var fadeTask: Task<Void, Never>?
    /// How long the next start takes to swell.
    private var swell = 0.0

    private func applyVolume() {
        // A fade that is on its way goes on.
        mpvClient?.setVolume(Double(_volume * 100), fade: fadeTask == nil ? Double(fadeLevel) : nil, muted: _isMuted || trackTransitionMuted)
    }

    /// Moves the loudness evenly for the ear. The last call wins, and what an
    /// earlier one wanted to do afterwards doesn't happen. The steps are made
    /// beside the app's own work, which would hold them up.
    func fade(to target: Float, over seconds: Double, then done: (@MainActor () -> Void)? = nil) {
        fadeTask?.cancel()
        fadeTask = nil
        let from = fadeLevel
        guard seconds > 0.02, abs(from - target) > 0.01 else {
            fadeLevel = target
            applyVolume()
            done?()
            return
        }
        fading = (Double(from), Double(target), seconds, .now)
        mpvClient?.fade(from: Double(from), to: Double(target), over: seconds)
        fadeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.fadeTask = nil
            self?.fadeLevel = target
            done?()
        }
    }

    /// The next `play()` swells over this many seconds.
    func startSoftly(over seconds: Double) { swell = seconds }

    private func startFade() {
        // A song that begins has a beginning of its own. One that goes on swells.
        let seconds = swell > 0 ? swell : PlayerSound.shared.choices.fades && currentTime > 0.3 ? 0.3 : 0
        swell = 0
        // A song that just fades out comes back from where it is.
        if !isPlaying, seconds > 0 { if fadeTask == nil || fadeLevel >= 1 { fadeLevel = 0 } } else { fadeLevel = 1 }
        // Before the song starts. The first step of the fade can come a moment after it, and
        // until then the song would be as loud as the one before.
        applyVolume()
        fade(to: 1, over: seconds)
    }

    // MARK: - Sound

    /// The equalizer, for the song that is on and the next ones.
    func applyEqualizer() {
        let filter = PlayerSound.filter(PlayerSound.shared.choices)
        // Setting the same one again would hold up a song that stands ready.
        guard let mpvClient, filter != equalizer else { return }
        equalizer = filter
        mpvClient.setProperty("af", filter)
    }

    private var equalizer: String?

    /// Turns the song up or down by decibels, so that all are as loud.
    func setGain(_ decibels: Double) { mpvClient?.setProperty("volume-gain", decibels) }

    /// Seconds until the song is over, as far as it is known.
    var timeLeft: Double { duration > 0 ? max(0, duration - audibleTime) : .infinity }

    /// Called once, when the song is over. For one that plays under the next one and tells nobody else.
    var onSongOver: (() -> Void)?

    /// mpv is through with the song, and the last of it is still being heard.
    private var isPlayingEnd = false
    private var endTask: Task<Void, Never>?
    /// When `currentTime` was right.
    private var timeSeenAt = ContinuousClock.now

    var volume: Float {
        get { _volume }
        set {
            _volume = newValue
            applyVolume()
        }
    }

    var isMuted: Bool {
        get { _isMuted }
        set {
            _isMuted = newValue
            applyVolume()
        }
    }

    // MARK: - Public Properties

    /// MPV version and build information (available after initialization).
    private(set) var versionInfo: MPVVersionInfo?

    // MARK: - Private Properties

    private var mpvClient: MPVClient?
    private var videoFillsFrame = false
    #if targetEnvironment(simulator)
    private var renderView: MPVSoftwareRenderView?
    #else
    private var renderView: MPVRenderView?
    #endif

    private var _rate: Float = 1.0
    private var _volume: Float = 1.0
    private var _isMuted: Bool = false

    private var currentStream: Stream?
    private var currentCaption: Caption?

    // Retry mechanism: 4 attempts with increasing timeouts and delays
    // Attempt 1: 3s timeout, 1s delay | Attempt 2: 3s timeout, 3s delay
    // Attempt 3: 10s timeout, 5s delay | Attempt 4: 10s timeout, fail
    private var retryCount = 0
    // Avoid 35 seconds of repeated opens of the same failed URL.
    private let retryDelays: [TimeInterval] = [0.25]
    private let loadTimeouts: [TimeInterval] = [5, 5]
    private var isInitialLoading = false  // Prevents event handler from interfering during load
    private var currentLoadingID: UUID?   // Tracks current load operation for cancellation
    private var isWaitingForExternalAudio = false  // True when waiting for external audio track to load

    // Captured detail from the most recent failed load attempt (mpv error string + recent log lines).
    // Surfaced through BackendError.loadFailed so users see the underlying cause.
    private var lastLoadErrorDetail: String?
    // Set when MPV reports an END_FILE error during initial load so waitForReady can fail fast.
    private var loadFailedDuringWait = false

    // Buffer stall detection - triggers stream refresh when buffer stuck at 0% for too long
    private var bufferStallStartTime: Date?
    private let bufferStallTimeout: TimeInterval = 30  // Trigger refresh after 30 seconds of stall
    private var bufferStallCheckTask: Task<Void, Never>?

    // Periodic playback stats logging so exported user logs can diagnose
    // stuttering / cache starvation remotely (GitHub #947/#949)
    private var decoderWatch: Task<Void, Never>?

    // Video dimensions for aspect ratio detection
    private var videoWidth: Int = 0
    private var videoHeight: Int = 0
    /// mpv opened this file, and has everything for its start. Until then the size is that of the last one.
    private var hasLoadedFile = false
    private var hasRestarted = false
    /// A frame of the picture was really drawn since it was asked for.
    private var hasDrawnPicture = false
    /// mpv told the size of a picture that was added to the song.
    private var knowsPictureSize = false
    // Coalesces separate width/height property events into one PiP size update
    private var pipVideoSizeUpdateTask: Task<Void, Never>?
    // Cached video FPS to avoid sync fetch on main thread
    private var containerFps: Double = 0
    // Cached cache state to avoid sync fetch on main thread
    private var demuxerCacheTime: Double = 0
    private var cacheBufferingState: Int = 0
    private var pausedForCache: Bool = false
    // Cached codec info for hwdec diagnostics
    private var videoCodec: String = ""
    private var hwdecCurrent: String = ""
    private var hwdecInterop: String = ""
    // Software-fallback detection (logged + toasted only with "Enable Logging" on).
    // mpv falls back to software one-way and does not always emit a property
    // event for it, so the stats loop also polls hwdec-current.
    private var hwdecTrackingArmed = false
    private var hwdecUsedForCurrentFile: String?
    private var hwdecFallbackReported = false
    private var hwdecFallbackAlertPending = false
    private var lastScenePhase: ScenePhase = .active
    private var lastScenePhaseChange: Date?
    
    // Async initialization tracking
    private var setupTask: Task<Void, Error>?
    private(set) var isSetupComplete = false
    private let setupStartTime = Date()

    #if targetEnvironment(simulator)
    private var _playerView: MPVSoftwareRenderView?
    #else
    private var _playerView: MPVRenderView?
    #endif
    var playerView: UIView? { _playerView }

    // PiP support using AVSampleBufferDisplayLayer bridge
    private var pipBridge: MPVPiPBridge?

    /// Whether PiP is currently active.
    var isPiPActive: Bool { pipBridge?.isPiPActive ?? false }

    /// Whether PiP is possible.
    var isPiPPossible: Bool { pipBridge?.isPiPPossible ?? false }

    /// Callback for when user wants to restore from PiP to main app.
    /// Set by PlayerService to expand the player sheet.
    var onRestoreFromPiP: (() async -> Void)?

    /// Callback for when PiP starts.
    /// Set by PlayerService to collapse the player sheet.
    var onPiPDidStart: (() -> Void)?

    /// Layer mirroring the rendered frames for the tabletop reflection
    /// (`MPVReflectionView`). Frames flow only while `setReflectionEnabled(true)`.
    var reflectionLayer: CALayer? { _playerView?.reflectionLayer }

    func setReflectionEnabled(_ enabled: Bool) {
        guard let view = _playerView, view.isReflectionEnabled != enabled else { return }
        MPVLogging.log("MPVBackend.setReflectionEnabled", details: "enabled:\(enabled)")
        view.isReflectionEnabled = enabled
    }

    /// Pause video rendering (for smooth panscan animation)
    func pauseRendering() {
        MPVLogging.log("MPVBackend.pauseRendering called")
        _playerView?.pauseRendering()
    }

    /// Stretch the video over the whole view (ignoring its aspect ratio)
    /// instead of letterboxing it.
    func setVideoFillsFrame(_ fills: Bool) {
        guard fills != videoFillsFrame else { return }
        videoFillsFrame = fills
        mpvClient?.setProperty("keepaspect", !fills)
    }

    /// Resume video rendering
    func resumeRendering() {
        MPVLogging.log("MPVBackend.resumeRendering called")
        _playerView?.resumeRendering()
    }

    // MARK: - Initialization

    init() {
        // Don't call setupMPV() here - it will be called via beginSetup()
        // This makes init() fast and non-blocking
    }

    deinit {
        MainActor.assumeIsolated {
            cleanup()
        }
    }
    
    /// Begin async initialization (non-blocking).
    /// Call this immediately after creating the backend to start setup in background.
    func beginSetup() {
        guard setupTask == nil else {
            MPVLogging.log("MPVBackend.beginSetup: already started")
            return
        }
        
        MPVLogging.log("MPVBackend.beginSetup: starting async setup")
        
        setupTask = Task { @MainActor in
            await setupMPVAsync()
        }
    }
    
    /// Wait for setup to complete.
    /// Call this before loading streams to ensure backend is ready.
    func waitForSetup() async throws {
        guard let task = setupTask else {
            // Not started yet - begin now
            MPVLogging.log("MPVBackend.waitForSetup: setup not started, beginning now")
            beginSetup()
            guard let task = setupTask else {
                throw MPVRenderError.openGLSetupFailed
            }
            try await task.value
            return
        }
        try await task.value
    }

    /// Whether mpv itself runs, and whether its setup is over.
    private var isEngineRunning = false
    private var hasSetupEnded = false

    /// Sound needs only mpv. The view for the picture takes up to two more
    /// seconds right after a launch, and the first song must not wait for it.
    private func waitForEngine() async throws {
        if setupTask == nil { beginSetup() }
        while !isEngineRunning, !hasSetupEnded { try await Task.sleep(for: .milliseconds(10)) }
    }

    // MARK: - Setup

    /// Async setup - moves heavy OpenGL initialization off main thread.
    private func setupMPVAsync() async {
        defer { hasSetupEnded = true }
        let startTime = Date()
        MPVLogging.log("setupMPVAsync: starting")

        // Create MPV client (fast, no blocking)
        let client = MPVClient()
        client.delegate = self
        mpvClient = client

        // Create render view (fast on main thread)
        #if targetEnvironment(simulator)
        // Use software rendering in simulator (OpenGL ES not available)
        let view = MPVSoftwareRenderView()
        renderView = view
        _playerView = view
        MPVLogging.log("setupMPVAsync: software render view created (iOS simulator)")
        #else
        let view = MPVRenderView()
        renderView = view
        _playerView = view
        MPVLogging.log("setupMPVAsync: OpenGL render view created (iOS device)")
        #endif

        // Set up first-frame callback for accurate ready detection
        view.onFirstFrameRendered = { [weak self] in
            self?.handleFirstFrameRendered()
        }

        // Set up window callback for PiP setup (view needs to be in window for PiP)
        view.onDidMoveToWindow = { [weak self] containerView in
            guard let self, !self.isPiPSetUp, self.pipPlayerState != nil else { return }
            // Store container reference for updating layer frame after layout
            self.pipContainerView = containerView
            // Complete PiP setup now that view is in a window
            self.setupPiP(in: containerView)
            self.isPiPSetUp = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                // Update sampleBufferLayer frame now that container has been laid out
                if let containerView = self?.pipContainerView, containerView.bounds.size != .zero {
                    self?.pipBridge?.updateLayerFrame(containerView.bounds)
                }
                self?.pipPlayerState?.isPiPPossible = self?.isPiPPossible ?? false
            }
        }

        // Initialize MPV and setup render view (HEAVY WORK - now async)
        do {
            MPVLogging.log("setupMPVAsync: initializing client")
            try client.initialize()
            isEngineRunning = true

            // iOS doesn't let an app draw while it is away, and may end it for trying.
            await Self.untilInFront()
            MPVLogging.log("setupMPVAsync: setting up render view (OpenGL)")
            let glSetupStart = Date()
            try await view.setupAsync(with: client) // NEW: async version moves OpenGL off main thread
            let glSetupTime = Date().timeIntervalSince(glSetupStart)
            MPVLogging.log("setupMPVAsync: OpenGL setup complete", 
                          details: "time=\(String(format: "%.3f", glSetupTime))s")

            // Capture version info asynchronously
            Task { [weak self] in
                guard let self, let client = self.mpvClient else { return }
                self.versionInfo = await client.getVersionInfoAsync()
            }

            let totalTime = Date().timeIntervalSince(startTime)
            let timeSinceInit = Date().timeIntervalSince(setupStartTime)
            
            LoggingService.shared.logMPV("MPV backend initialized", 
                                         details: "setup=\(String(format: "%.3f", totalTime))s, sinceInit=\(String(format: "%.3f", timeSinceInit))s, gl=\(String(format: "%.3f", glSetupTime))s")
            MPVLogging.log("setupMPVAsync: complete")
            
            isSetupComplete = true
        } catch {
            LoggingService.shared.logMPVError("Failed to initialize MPV", error: error)
            MPVLogging.warn("setupMPVAsync: FAILED", details: "\(error)")
        }
    }

    /// Waits until the app is on the screen, and iOS lets it draw for certain.
    static func untilInFront() async {
        guard UIApplication.shared.applicationState == .background else { return }
        for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) { break }
    }

    private func cleanup() {
        // Stop buffer stall detection
        stopBufferStallDetection()
        stopWatchingDecoder()

        // Remove player view from its superview to prevent orphaned views
        // covering new player views in the view hierarchy
        _playerView?.removeFromSuperview()

        mpvClient?.destroy()
        mpvClient = nil
        renderView = nil
        _playerView = nil
    }

    // MARK: - The next song

    /// The song that was loaded before anybody asked for it, and stands at its start.
    private var ahead: (stream: URL, sound: URL?)?
    /// What mpv found in the file, for a player that asks for it later
    private var tracks: [MPVTrack] = []

    /// Loads the next song and leaves it paused at its start. The player hears nothing of it.
    /// Of a video only the first seconds are loaded until it plays.
    func loadAhead(stream: Stream, audioStream: Stream?, useEDL: Bool) async throws {
        delegate = nil
        ahead = nil
        try await waitForEngine()
        applyEqualizer()
        holdBack(!stream.isAudioOnly)
        do {
            try await load(stream: stream, audioStream: audioStream, autoplay: false, useEDL: useEDL)
            ahead = (stream.url, audioStream?.url)
        } catch {
            holdBack(false)
            throw error
        }
    }

    /// Whether the song that was loaded ahead can start
    var standsReady: Bool { ahead != nil && isReady && !hasReachedEOF }

    /// Whether the song needs no network any more
    var hasWholeSong: Bool { duration > 0 && demuxerCacheTime > duration - 1 }

    private func holdBack(_ holds: Bool) { mpvClient?.setProperty("cache-secs", holds ? 15.0 : 36_000.0) }

    /// Whether this is the song that stands ready. From here on it is one like any other.
    private func takeAhead(_ stream: Stream, _ audioStream: Stream?) -> Bool {
        guard let ahead else { return false }
        let isIt = standsReady && ahead.stream == stream.url && ahead.sound == audioStream?.url
        self.ahead = nil
        holdBack(false)
        return isIt
    }

    /// Tells the player everything that it would have heard while the song was loading.
    private func tellAll() {
        delegate?.backend(self, didUpdateRetryState: 0, maxRetries: maxRetries, isRetrying: false, exhausted: false)
        delegate?.backend(self, didUpdateTracks: tracks)
        if duration > 0 { delegate?.backend(self, didUpdateDuration: duration) }
        if loadedStreamHasVideo, videoWidth > 0, videoHeight > 0 { delegate?.backend(self, didUpdateVideoSize: videoWidth, height: videoHeight) }
        delegate?.backend(self, didUpdateBufferedTime: bufferedTime)
        delegate?.backend(self, didChangeState: .ready)
        if loadedStreamHasVideo {
            // Whatever was drawn until now, nobody saw it. The cover waits for the next frame.
            hasDrawnPicture = false
            renderView?.resetFirstFrameTracking()
        }
        announcePicture(for: currentLoadingID)
    }

    // MARK: - Playback Control

    func load(stream: Stream, audioStream: Stream?, autoplay: Bool, useEDL: Bool) async throws {
        if takeAhead(stream, audioStream) {
            LoggingService.shared.logMPV("The song stood ready")
            tellAll()
            if autoplay { play() }
            return
        }
        // Wait for setup to complete before loading
        MPVLogging.log("MPVBackend.load: waiting for setup")
        // While the app is away only the sound is needed, and the view for the picture can't be made.
        // An engine that rested meanwhile still has it off from its last song.
        isVideoDisabledForBackground = !stream.isAudioOnly && !isPiPActive && UIApplication.shared.applicationState == .background
        if stream.isAudioOnly && audioStream == nil || isVideoDisabledForBackground {
            try await waitForEngine()
        } else {
            try await waitForSetup()
        }
        MPVLogging.log("MPVBackend.load: setup complete, proceeding with load")
        
        // Disable EDL for live streams - MPV's EDL doesn't handle live streams properly
        // (live streams have no fixed duration and infinite length, which breaks EDL demuxer)
        let actualUseEDL = useEDL && !stream.isLive
        if stream.isLive && useEDL {
            LoggingService.shared.debug("MPV: Disabling EDL for live stream (live streams not compatible with EDL)", category: .mpv)
        }
        
        resetHwdecFallbackTracking()
        LoggingService.shared.logMPV("MPV loading stream", details:"\(stream.qualityLabel) - \(stream.format)\n\(stream.url.absoluteString)\nEDL: \(actualUseEDL) (requested: \(useEDL), isLive: \(stream.isLive))\nStream info: videoCodec=\(stream.videoCodec ?? "nil"), audioCodec=\(stream.audioCodec ?? "nil")")
        if let audioStream {
            LoggingService.shared.logMPV("MPV loading separate audio track", details: "\(audioStream.audioLanguage ?? "default") - \(audioStream.format)\n\(audioStream.url.absoluteString)\nAudio codec: \(audioStream.audioCodec ?? "nil")")
        }

        // Cancel any previous loading operation by changing the ID
        let loadingID = UUID()
        currentLoadingID = loadingID
        
        // IMMEDIATELY mark as loading to protect against .stop events from previous stream
        // This must happen before any async work to prevent race conditions where .stop
        // events from the previous stream see isInitialLoading=false and report idle state
        isInitialLoading = true

        // Store for potential retries
        currentStream = stream
        retryCount = 0
        loadedStreamHasVideo = !stream.isAudioOnly

        // Reset retry state in UI
        delegate?.backend(self, didUpdateRetryState: 0, maxRetries: maxRetries, isRetrying: false, exhausted: false)

        // Try loading with retries
        try await loadWithRetry(stream: stream, audioStream: audioStream, autoplay: autoplay, useEDL: actualUseEDL, loadingID: loadingID)
    }

    private func loadWithRetry(stream: Stream, audioStream: Stream?, autoplay: Bool, useEDL: Bool, loadingID: UUID) async throws {
        // Check if this load operation was cancelled (a new load started)
        guard currentLoadingID == loadingID else {
            LoggingService.shared.debug("MPV load operation cancelled - newer load in progress", category: .mpv)
            throw CancellationError()
        }

        // Reset state (but keep videoWidth/videoHeight for smooth aspect ratio transition)
        leaveEnd()
        isReady = false
        isPictureReturning = false
        isInitialLoading = true
        loadFailedDuringWait = false
        lastLoadErrorDetail = nil
        mpvClient?.clearRecentLogLines()
        isSeeking = false
        hasDisplayedVideo = false
        (hasLoadedFile, hasRestarted) = (false, false)
        hasDrawnPicture = false
        hasPictureOff = false
        pictureTrack = "auto"
        pictureToAdd = isVideoDisabledForBackground && audioStream != nil && !useEDL ? stream.url : nil
        pictureIsInStep()
        hasStartedPlayback = false
        hasReachedEOF = false
        pendingPlayAfterSeek = false
        // Note: pendingInitialSeek is NOT reset here - it's set by prepareForInitialSeek()
        // before load() is called, and cleared when seek() starts
        currentTime = 0
        duration = 0
        bufferedTime = 0
        demuxerCacheTime = 0
        containerFps = 0
        renderView?.videoFPS = 60
        // When loading with external audio (non-EDL mode), wait for PLAYBACK_RESTART after audio is added
        // With EDL, both streams load atomically so no waiting needed
        isWaitingForExternalAudio = audioStream != nil && !useEDL

        // Clear any subtitles from previous video
        currentCaption = nil
        mpvClient?.removeAllSubtitlesAsync()

        // Clear stale track info; the observer repopulates it once the new file loads
        tracks = []
        delegate?.backend(self, didUpdateTracks: [])

        // Reset first-frame tracking for new content
        renderView?.resetFirstFrameTracking()
        applyStreamFrameRateHint(stream)

        // Pause MPV before loading new content to prevent audio from playing
        // before the thumbnail hides. This is critical when reusing the backend
        // for a new video - without this, MPV may output audio during buffering.
        mpvClient?.pause()

        // The last picture goes once the cover has taken its place, or the player is black for a moment.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if let self, currentLoadingID == loadingID, !hasDrawnPicture { renderView?.clearToBlack() }
        }
        #if !targetEnvironment(simulator)
        // Audio-only streams have nothing to draw; don't render at display rate.
        renderView?.hasNoVideo = stream.isAudioOnly
        #endif

        // Load the stream
        do {
            try mpvClient?.loadFile(
                stream.url,
                audioURL: audioStream?.url,
                httpHeaders: stream.httpHeaders,
                useEDL: useEDL,
                disableVideoTrack: stream.requiresVideoTrackDisabled || isVideoDisabledForBackground
            )
            
            // Log diagnostics asynchronously (background priority) - don't block video loading
            // These are non-critical diagnostic logs that shouldn't impact UI responsiveness
            Task.detached(priority: .background) { [weak self] in
                guard let mpvClient = await self?.mpvClient else { return }
                let idleActive = await mpvClient.getFlagAsync("idle-active")
                let coreIdle = await mpvClient.getFlagAsync("core-idle")
                let seeking = await mpvClient.getFlagAsync("seeking")
                LoggingService.shared.debug(
                    "MPV: After loadfile - idle-active=\(idleActive?.description ?? "nil"), core-idle=\(coreIdle?.description ?? "nil"), seeking=\(seeking?.description ?? "nil")",
                    category: .mpv
                )
            }

            // Wait for file to be loaded
            try await waitForReady(loadingID: loadingID)

            // Check again after waiting
            guard currentLoadingID == loadingID else {
                LoggingService.shared.debug("MPV load operation cancelled after ready - newer load in progress", category: .mpv)
                throw CancellationError()
            }

            // Reset retry state on success
            isInitialLoading = false
            resetRetryState()

            if autoplay {
                play()
            }

            LoggingService.shared.logMPV("MPV stream loaded successfully")
        } catch is CancellationError {
            // Re-throw cancellation errors without retry.
            // Only reset isInitialLoading if we're still the active load operation.
            LoggingService.shared.debug("MPV: loadWithRetry cancelled", category: .mpv)
            if currentLoadingID == loadingID {
                isInitialLoading = false
            }
            throw CancellationError()
        } catch {
            // Check if cancelled before retrying
            guard currentLoadingID == loadingID else {
                LoggingService.shared.debug("MPV load operation cancelled - newer load in progress", category: .mpv)
                // Don't reset isInitialLoading - a newer load owns it now
                throw CancellationError()
            }

            // Retry if we haven't exhausted attempts
            if retryCount < maxRetries {
                let delay = retryDelays[min(retryCount, retryDelays.count - 1)]
                retryCount += 1

                // Notify delegate that retry is starting
                delegate?.backend(self, didUpdateRetryState: retryCount, maxRetries: maxRetries, isRetrying: true, exhausted: false)

                let nextTimeout = loadTimeouts[min(retryCount, loadTimeouts.count - 1)]
                LoggingService.shared.warning("MPV stream load retry", category: .mpv, details: "Waiting \(Int(delay))s before attempt \(retryCount + 1)/\(maxRetries + 1) (timeout: \(Int(nextTimeout))s)")

                // Wait before retrying
                try await Task.sleep(for: .seconds(delay))

                // Check if cancelled after delay
                guard currentLoadingID == loadingID, !Task.isCancelled else {
                    LoggingService.shared.debug("MPV load operation cancelled during retry delay", category: .mpv)
                    // Don't reset isInitialLoading - a newer load owns it now
                    throw CancellationError()
                }
                try await loadWithRetry(stream: stream, audioStream: audioStream, autoplay: autoplay, useEDL: useEDL, loadingID: loadingID)
            } else {
                // All retries exhausted
                isInitialLoading = false
                LoggingService.shared.logMPVError("MPV stream load failed after \(retryDelays.count + 1) attempts")

                // Notify delegate that all retries exhausted
                delegate?.backend(self, didUpdateRetryState: maxRetries, maxRetries: maxRetries, isRetrying: false, exhausted: true)

                resetRetryState()
                throw error
            }
        }
    }

    /// Maximum number of retries
    private var maxRetries: Int {
        retryDelays.count
    }

    /// Timeout for current attempt
    private var currentLoadTimeout: TimeInterval {
        loadTimeouts[min(retryCount, loadTimeouts.count - 1)]
    }

    private func resetRetryState() {
        retryCount = 0
        currentStream = nil
        delegate?.backend(self, didUpdateRetryState: 0, maxRetries: maxRetries, isRetrying: false, exhausted: false)
    }

    func play() {
        guard isReady else {
            // Not ready yet - set pending flag to auto-play when ready
            LoggingService.shared.debug("MPV: play() called while not ready, setting pendingPlayAfterSeek", category: .mpv)
            fadeTask?.cancel()
            fadeTask = nil
            (trackTransitionMuted, fadeLevel) = (false, 1)
            applyVolume()
            pendingPlayAfterSeek = true
            return
        }

        LoggingService.shared.debug("MPV: play() called, isReady=\(isReady), cacheTime=\(demuxerCacheTime)s", category: .mpv)
        trackTransitionMuted = false
        startFade()
        if isPlayingEnd {
            // Paused during its last seconds. What was still to be heard of them is gone, so they are asked for again.
            leaveEnd()
            mpvClient?.seekAsync(to: currentTime)
        }
        timeSeenAt = .now
        mpvClient?.play()
        isPlaying = true
        delegate?.backend(self, didChangeState: .playing)
    }

    /// Wait for sufficient buffer before starting playback.
    /// This prevents the initial pause/stutter that occurs when MPV starts playing
    /// before enough content is buffered.
    /// - Parameters:
    ///   - minimumBuffer: Minimum buffer time required before playback starts (default 3.0 seconds)
    ///   - timeout: Maximum time to wait for buffer (default 5 seconds)
    /// - Returns: The buffer time when wait completed
    func waitForBuffer(minimumBuffer: Double = 3.0, timeout: TimeInterval = 5.0) async -> Double {
        let startTime = Date()
        var lastLogTime = startTime

        // First, wait for any pending seek to complete
        // After a seek, the buffer at the new position needs to refill
        while isSeeking {
            if Task.isCancelled { return 0 }
            if Date().timeIntervalSince(startTime) >= timeout {
                LoggingService.shared.debug("MPV: Buffer wait timeout while waiting for seek", category: .mpv)
                return 0
            }
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }

        LoggingService.shared.debug("MPV: Seek complete, now waiting for buffer to fill", category: .mpv)

        // After seek completes, give the demuxer a moment to start filling the buffer
        // at the new position. Without this, we might read stale cache values.
        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms

        // Fast-path: If cache is already satisfied, return immediately
        // This handles fully buffered content (short videos, previously buffered, etc.)
        let initialBufferingState = cacheBufferingState
        let initialPausedForCache = pausedForCache
        if initialBufferingState >= 100 && !initialPausedForCache {
            return demuxerCacheTime
        }

        // Capture the initial cache time as a baseline
        // demuxer-cache-time returns total cached content from file start, not from seek position
        // So when seeking to 100s, cache might already be 100s even though buffer at that position is empty
        let initialCacheTime = demuxerCacheTime
        let targetCacheTime = initialCacheTime + minimumBuffer

        // Now wait for sufficient buffer at the current position
        // We check multiple conditions:
        // 1. demuxer-cache-time: seconds of video buffered (relative to baseline)
        // 2. cache-buffering-state: 0-100% of how full the cache is until MPV will unpause
        // 3. paused-for-cache: whether MPV would pause due to insufficient cache
        var lastCacheTime: Double = initialCacheTime
        var noProgressCount = 0

        while true {
            if Task.isCancelled { return demuxerCacheTime }
            // Use cached values (updated via property observation) to avoid sync fetch on main thread
            let cacheTime = demuxerCacheTime
            let bufferingState = cacheBufferingState
            let isPausedForCache = pausedForCache

            // Calculate progress as percentage towards our minimum buffer target
            // Use the delta from initial cache time to show meaningful progress after seeks
            let bufferedSinceStart = max(0, cacheTime - initialCacheTime)
            let bufferProgress = min(Int((bufferedSinceStart / minimumBuffer) * 100), 99)
            delegate?.backend(self, didUpdateBufferProgress: bufferProgress)

            // Log progress every 0.5 seconds
            if Date().timeIntervalSince(lastLogTime) >= 0.5 {
                LoggingService.shared.debug("MPV: Waiting for buffer... cacheTime=\(String(format: "%.2f", cacheTime))s (delta=\(String(format: "%.2f", bufferedSinceStart))s), bufferingState=\(bufferingState)%, pausedForCache=\(isPausedForCache), target=\(minimumBuffer)s, progress=\(bufferProgress)%", category: .mpv)
                lastLogTime = Date()
            }

            // Primary condition: We have enough cached time relative to where we started
            let hasEnoughTime = cacheTime >= targetCacheTime

            if hasEnoughTime {
                LoggingService.shared.debug("MPV: Buffer ready, cacheTime=\(String(format: "%.2f", cacheTime))s (delta=\(String(format: "%.2f", bufferedSinceStart))s), bufferingState=\(bufferingState)%, reason=enough time", category: .mpv)
                return cacheTime
            }

            // Track if buffer isn't growing (video fully downloaded or other issue)
            if cacheTime <= lastCacheTime {
                noProgressCount += 1
            } else {
                noProgressCount = 0
                lastCacheTime = cacheTime
            }

            // Fallback: If MPV's cache is satisfied AND buffer isn't growing for 0.5s (10 checks),
            // the video is likely short/fully buffered, so proceed
            let cacheIsSatisfied = bufferingState >= 100 && !isPausedForCache
            if cacheIsSatisfied && noProgressCount >= 10 {
                LoggingService.shared.debug("MPV: Buffer ready, cacheTime=\(String(format: "%.2f", cacheTime))s (delta=\(String(format: "%.2f", bufferedSinceStart))s), bufferingState=\(bufferingState)%, reason=cache satisfied (no progress)", category: .mpv)
                return cacheTime
            }

            // Check timeout
            if Date().timeIntervalSince(startTime) >= timeout {
                LoggingService.shared.debug("MPV: Buffer wait timeout, proceeding with cacheTime=\(String(format: "%.2f", cacheTime))s, bufferingState=\(bufferingState)%", category: .mpv)
                return cacheTime
            }

            // Wait a bit before checking again
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }
    }

    func pause() {
        let wasPlaying = isPlaying
        if isPlayingEnd {
            endTask?.cancel()
            currentTime = min(duration, audibleTime)
            // mpv has nothing left to pause, and the renderer would go on.
            if !PlayerSound.shared.choices.fades { (trackTransitionMuted, isPlaying) = (true, false); applyVolume() }
        }
        isPlaying = false
        if wasPlaying, PlayerSound.shared.choices.fades {
            fade(to: 0, over: 0.22) { [weak self] in self?.mpvClient?.pause() }
        } else if fadeTask == nil || fadeLevel <= 0.01 || !PlayerSound.shared.choices.fades {
            // Not in the middle of a fade that ends with a pause
            mpvClient?.pause()
        }
        delegate?.backend(self, didChangeState: .paused)
    }

    func stop() {
        // Stop PiP if active before stopping playback
        if pipBridge?.isPiPActive == true {
            stopPiP()
        }
        // Flush PiP buffer to clear stale frames when reusing backend
        pipBridge?.flushBuffer()
        // Immediately reset PiP-related state (don't wait for async callbacks)
        // This ensures the next video can start with clean state
        _playerView?.isPiPActive = false
        _playerView?.captureFramesForPiP = false
        pipPlayerState?.pipState = .inactive
        // Note: Don't clear onFrameReady/onFirstFrameRendered callbacks - they're
        // set once in setupMPV() and needed for subsequent video loads when reusing backend

        // Stop buffer stall detection
        stopBufferStallDetection()
        stopWatchingDecoder()

        leaveEnd()
        onSongOver = nil
        if ahead != nil {
            ahead = nil
            holdBack(false)
        }
        mpvClient?.stop()
        isPlaying = false
        isReady = false
        hasReachedEOF = false
        pendingInitialSeek = false
        currentTime = 0
        duration = 0
        bufferedTime = 0
        currentStream = nil
        loadedStreamHasVideo = false
        hasPictureOff = false
        isPictureReturning = false
        resetHwdecFallbackTracking()
        delegate?.backend(self, didChangeState: .idle)
    }

    func prepareForInitialSeek() {
        // Signal that an initial seek will be performed after load completes.
        // This defers backendDidBecomeReady until the seek completes.
        pendingInitialSeek = true
        LoggingService.shared.debug("MPV: Preparing for initial seek", category: .mpv)
    }

    func seek(to time: TimeInterval, showLoading: Bool = false) async {
        // Clear pending initial seek flag - we're now doing the seek
        pendingInitialSeek = false

        // Clear EOF state when seeking (e.g., restart from beginning)
        leaveEnd()
        hasReachedEOF = false

        // For initial resume seeks (before playback has really started),
        // or when explicitly requested (so that no wrong picture shows),
        // reset ready state so we keep showing loading until video at new position is visible
        let shouldShowLoading = !hasStartedPlayback || showLoading

        if shouldShowLoading {
            LoggingService.shared.debug("MPV: Seek with loading state - resetting for new position", category: .mpv)
            hasDisplayedVideo = false
            hasStartedPlayback = false
            renderView?.resetFirstFrameTracking()

            // Pause MPV during seek to prevent brief playback at wrong position
            if isPlaying {
                mpvClient?.pause()
                pendingPlayAfterSeek = true
            }

            if isReady {
                isReady = false
                // Tell UI to go back to loading state
                delegate?.backend(self, didChangeState: .loading)
            }
        }

        // Set seeking immediately - don't wait for MPV's property update
        isSeeking = true

        // Use async seek to avoid blocking the main thread
        // Seek completion is tracked via MPV's "seeking" property observation
        mpvClient?.seekAsync(to: time)
        currentTime = time
        timeSeenAt = .now
        delegate?.backend(self, didUpdateTime: time)
    }

    /// Tracks if we need to resume playback after initial seek completes
    private var pendingPlayAfterSeek = false

    /// Tracks if MPV is currently seeking
    private var isSeeking = false

    /// Tracks if we've actually displayed video (first frame rendered)
    private var hasDisplayedVideo = false

    /// Tracks if real playback has started (user has seen video playing at intended position)
    /// This distinguishes initial resume seeks from user-initiated seeks during playback
    private var hasStartedPlayback = false

    /// Tracks if an initial seek is pending after load completes
    /// When true, handleFirstFrameRendered won't call backendDidBecomeReady until seek completes
    private var pendingInitialSeek = false

    // MARK: - Subtitles

    /// Load and display a caption/subtitle track.
    /// - Parameter caption: The caption to load, or nil to disable subtitles
    func loadCaption(_ caption: Caption?) {
        // Remove any existing subtitles first (async to not block UI)
        mpvClient?.removeAllSubtitlesAsync()

        guard let caption else {
            // Disable subtitles
            mpvClient?.disableSubtitles()
            currentCaption = nil
            LoggingService.shared.debug("MPV: Subtitles disabled", category: .mpv)
            return
        }

        // Load the new subtitle asynchronously to avoid blocking UI during download
        LoggingService.shared.debug("MPV: Loading subtitle: \(caption.displayName)", category: .mpv)
        mpvClient?.addSubtitleAsync(caption.url, select: true)
        currentCaption = caption
    }

    // MARK: - Embedded Tracks

    /// Select an embedded audio track by mpv track id (live, no reload).
    func selectEmbeddedAudioTrack(_ trackID: Int) {
        mpvClient?.setAudioTrack(trackID)
    }

    /// Select an embedded subtitle track by mpv track id (nil = off).
    /// Deliberately no `sub-remove`: external captions stay loaded so the user
    /// can switch back without a re-download. Selection is no longer
    /// represented by a Caption, so `currentCaption` is cleared.
    func selectEmbeddedSubtitleTrack(_ trackID: Int?) {
        currentCaption = nil
        mpvClient?.setSubtitleTrack(trackID)
    }

    /// Update subtitle appearance settings on the active MPV instance.
    /// Call this after changing subtitle settings to apply them immediately without restarting playback.
    func updateSubtitleSettings() {
        mpvClient?.updateSubtitleSettings()
    }

    /// Push the current tvOS audio-delay setting into the running MPV instance.
    /// Caller passes milliseconds; MPVClient converts to seconds.
    func updateAudioDelay(milliseconds: Double) {
        mpvClient?.updateAudioDelay(milliseconds: milliseconds)
    }

    // MARK: - Background Playback

    func handleScenePhase(_ phase: ScenePhase, isPiPActive: Bool) {
        let pipActive = self.isPiPActive || isPiPActive

        MPVLogging.logAppLifecycle("handleScenePhase(\(phase))",
            isPiPActive: pipActive, isRendering: nil)

        if phase != lastScenePhase {
            lastScenePhase = phase
            lastScenePhaseChange = Date()
        }
        if phase == .active, hwdecFallbackAlertPending {
            hwdecFallbackAlertPending = false
            delegate?.backendDidFallBackToSoftwareDecoding(self)
        }

        if phase == .active {
            restoreVideoAfterBackground()
        }

        guard !pipActive else {
            MPVLogging.log("handleScenePhase: skipping (pip:\(pipActive))")
            return
        }

        switch phase {
        case .background:
            // Just pause rendering - don't touch video track or output properties
            // This preserves the demuxer cache and avoids rebuffering on resume
            // Same approach as handlePlayerSheetVisibility
            LoggingService.shared.debug("MPV: Pausing rendering for background", category: .mpv)
            MPVLogging.log("handleScenePhase: pausing rendering for background")
            #if targetEnvironment(simulator)
            (playerView as? MPVSoftwareRenderView)?.pauseRendering()
            #else
            (playerView as? MPVRenderView)?.pauseRendering()
            #endif
            scheduleBackgroundVideoDisable()

        case .active:
            // Resume rendering
            LoggingService.shared.debug("MPV: Resuming rendering for foreground", category: .mpv)
            MPVLogging.log("handleScenePhase: resuming rendering for foreground")
            #if targetEnvironment(simulator)
            (playerView as? MPVSoftwareRenderView)?.resumeRendering()
            #else
            (playerView as? MPVRenderView)?.resumeRendering()
            #endif

        default:
            break
        }
    }

    // MARK: - Background Video Decoding

    /// Seconds in the background before video decoding is turned off, so a
    /// quick app switch returns without the resync hitch.
    private static let backgroundVideoDisableDelay: TimeInterval = 5

    private var backgroundVideoDisableWork: DispatchWorkItem?

    /// Whether the picture is loading again after the app was away.
    private var isPictureReturning = false {
        didSet {
            guard isPictureReturning != oldValue else { return }
            delegate?.backend(self, isBringingBackPicture: isPictureReturning)
        }
    }
    private var pictureReturnTask: Task<Void, Never>?
    private var pictureJoinTask: Task<Void, Never>?
    private var isPictureJoining = false

    /// Video decoding is off (`vid=no`) because the app is in the background
    /// without PiP. Pausing rendering alone keeps mpv decoding every frame
    /// (hardware decode plus a copy back to memory) only to drop it, which
    /// heats the device during long background playback.
    private var isVideoDisabledForBackground = false

    /// Whether the loaded stream has a video track to decode. (`currentStream`
    /// is only kept for retries and is cleared once loading succeeds.)
    private var loadedStreamHasVideo = false
    /// Which of its pictures mpv shows. One that was added has a number.
    private var pictureTrack = "auto"
    /// The picture of a song that was loaded without it, because the app was away.
    private var pictureToAdd: URL?
    /// The loaded song has a picture, which is turned off because only its sound is wanted.
    private(set) var hasPictureOff = false

    private func scheduleBackgroundVideoDisable() {
        backgroundVideoDisableWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.disableVideoForBackground()
        }
        backgroundVideoDisableWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.backgroundVideoDisableDelay, execute: work)
    }

    private func disableVideoForBackground() {
        backgroundVideoDisableWork = nil
        guard !isVideoDisabledForBackground, !isPiPActive, loadedStreamHasVideo else { return }
        isVideoDisabledForBackground = true
        isPictureReturning = false
        LoggingService.shared.info("MPV: Disabling video decoding in background", category: .mpv)
        mpvClient?.setProperty("vid", "no")
    }

    private func restoreVideoAfterBackground() {
        backgroundVideoDisableWork?.cancel()
        backgroundVideoDisableWork = nil
        guard isVideoDisabledForBackground else { return }
        isVideoDisabledForBackground = false
        // A stream loaded while disabled may be audio-only (vid stays off)
        guard loadedStreamHasVideo else { return }

        LoggingService.shared.info("MPV: Re-enabling video decoding at \(String(format: "%.2f", currentTime))s", category: .mpv)
        // The sound goes on by itself. mpv loads the picture again and starts it
        // where the sound is by then. A seek here loaded both again, and the
        // player was black and silent for as long as that took.
        renderView?.resetFirstFrameTracking()
        (hasDrawnPicture, knowsPictureSize) = (false, false)
        isPictureReturning = true
        pictureReturnTask?.cancel()
        pictureReturnTask = Task { @MainActor [weak self] in
            // An engine that was made while the app was away has nothing to draw on yet.
            if self?.isSetupComplete == false { try? await self?.waitForSetup() }
            guard let self, !Task.isCancelled, !isVideoDisabledForBackground else { return }
            pictureJoins()
            if let picture = pictureToAdd {
                pictureToAdd = nil
                await addPicture(picture)
            } else {
                mpvClient?.setProperty("vid", pictureTrack)
            }
            await followReturningPicture()
        }
    }

    /// A picture is about to join the song that plays.
    private func pictureJoins() {
        pictureJoinTask?.cancel()
        isPictureJoining = true
        mpvClient?.letPictureFollowClock(true)
    }

    /// Its first frame is there. Some sixty frames later mpv has it in step with the sound.
    private func pictureHasJoined() {
        guard isPictureJoining else { return }
        pictureJoinTask?.cancel()
        pictureJoinTask = Task { @MainActor [weak self] in
            let rate = self?.containerFps ?? 0
            try? await Task.sleep(for: .seconds(min(max(60 / (rate > 0 ? rate : 25), 2), 8)))
            if !Task.isCancelled { self?.pictureIsInStep() }
        }
    }

    private func pictureIsInStep() {
        guard isPictureJoining else { return }
        isPictureJoining = false
        pictureJoinTask?.cancel()
        mpvClient?.letPictureFollowClock(false)
    }

    // MARK: - Turning the picture on and off

    /// Only the sound goes on, without a break.
    func turnPictureOff() {
        pictureReturnTask?.cancel()
        backgroundVideoDisableWork?.cancel()
        backgroundVideoDisableWork = nil
        pictureIsInStep()
        hasPictureOff = loadedStreamHasVideo
        loadedStreamHasVideo = false
        isVideoDisabledForBackground = false
        isPictureReturning = false
        mpvClient?.setProperty("vid", "no")
        #if !targetEnvironment(simulator)
        renderView?.hasNoVideo = true
        #endif
    }

    /// Shows a picture with the song that plays, which goes on being heard: the one that was
    /// turned off, or a new one. False when it doesn't come.
    func turnPictureOn(_ stream: Stream? = nil) async -> Bool {
        guard let client = mpvClient, isReady, stream != nil || hasPictureOff else { return false }
        try? await waitForSetup()
        let loadingID = currentLoadingID
        pictureReturnTask?.cancel()
        (hasDrawnPicture, knowsPictureSize) = (false, false)
        (hasPictureOff, isVideoDisabledForBackground, isPictureReturning) = (false, false, false)
        pictureJoins()
        loadedStreamHasVideo = true
        renderView?.resetFirstFrameTracking()
        #if !targetEnvironment(simulator)
        renderView?.hasNoVideo = false
        #endif
        let start = Date()
        if let picture = stream?.url ?? pictureToAdd {
            pictureToAdd = nil
            await addPicture(picture)
        } else {
            client.setProperty("vid", pictureTrack)
        }
        while Date().timeIntervalSince(start) < 12 {
            try? await Task.sleep(for: .milliseconds(16))
            guard currentLoadingID == loadingID, loadedStreamHasVideo else { return false }
            guard !Task.isCancelled, !isVideoDisabledForBackground else { break }
            // Nobody draws it while the player isn't on the screen.
            guard hasDrawnPicture || (knowsPictureSize && _playerView?.window == nil) else { continue }
            LoggingService.shared.logMPV("MPV: The picture is there after \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
            pictureHasJoined()
            return true
        }
        turnPictureOff()
        hasPictureOff = false
        return false
    }

    // MARK: - A picture that stands still

    /// Since when the picture could be seen moving, without a break.
    private var pictureWatchedSince: ContinuousClock.Instant?

    /// A video's sound is here long before all of its picture. When Wi-Fi goes away in the middle,
    /// the sound goes on by itself, and the picture stands still at the last frame that came.
    private func watchPicture() {
        guard isPlaying, !isPlayingEnd, isReady, loadedStreamHasVideo, hasDrawnPicture, !isVideoDisabledForBackground,
              !isPictureReturning, !isPictureJoining, !isSeeking, !pausedForCache, _playerView?.window != nil,
              duration - currentTime > 8, let mpvClient else { return pictureWatchedSince = nil }
        let since = pictureWatchedSince ?? .now
        pictureWatchedSince = since
        // Some videos have only a frame a second.
        guard ContinuousClock.now - max(since, mpvClient.lastFrame) > .seconds(max(4, containerFps > 0 ? 5 / containerFps : 0)) else { return }
        pictureWatchedSince = nil
        delegate?.backendPictureStandsStill(self)
    }

    /// Lets mpv open a picture beside the song and show it. One that is on already goes on until then.
    private func addPicture(_ url: URL) async {
        guard let client = mpvClient else { return }
        LoggingService.shared.logMPV("MPV adds the picture", details: url.absoluteString)
        let loadingID = currentLoadingID, latest = Date().addingTimeInterval(12)
        let last = await client.getStringAsync("vid")
        client.addPictureAsync(url)
        while Date() < latest, currentLoadingID == loadingID, loadedStreamHasVideo, !Task.isCancelled, !isVideoDisabledForBackground {
            try? await Task.sleep(for: .milliseconds(25))
            guard let track = await client.getStringAsync("vid"), Int(track) != nil, track != last else { continue }
            pictureTrack = track
            break
        }
        (hasDrawnPicture, knowsPictureSize) = (false, _playerView?.window == nil)
        renderView?.resetFirstFrameTracking()
    }

    /// What the picture is as wide as it is high, when there is one.
    var pictureShape: Double? { videoWidth > 0 && videoHeight > 0 ? Double(videoWidth) / Double(videoHeight) : nil }

    /// Checks that the picture came back.
    private func followReturningPicture() async {
        let loadingID = currentLoadingID
        let start = Date()
        while isPictureReturning {
            // The picture's address stops working after some hours. Ask for a new one.
            if Date().timeIntervalSince(start) > 12, isReady, isPlaying {
                LoggingService.shared.warning("MPV: The picture didn't come back, asking for the streams again", category: .mpv)
                delegate?.backend(self, didRequestStreamRefresh: currentTime)
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, currentLoadingID == loadingID, !isVideoDisabledForBackground else { return }
        }
        LoggingService.shared.info("MPV: Picture back after \(String(format: "%.1f", Date().timeIntervalSince(start)))s", category: .mpv)
        pictureHasJoined()
    }

    /// Handles player sheet visibility changes for background audio playback.
    /// - Parameter isVisible: true when sheet appears, false when it disappears
    ///
    /// Note: We only pause/resume rendering, NOT disable the video track.
    /// Disabling the video track (`vid=no`) stops video decoding while audio continues,
    /// causing severe A/V desync when video is re-enabled. Instead, we keep decoding
    /// running but pause the display link to save GPU while maintaining sync.
    func handlePlayerSheetVisibility(isVisible: Bool) {
        let hasFirstFrame = hasDisplayedVideo
        let currentlyPlaying = isPlaying
        let ready = isReady
        LoggingService.shared.debug("MPV: handlePlayerSheetVisibility(isVisible=\(isVisible)) - hasDisplayedVideo=\(hasFirstFrame), isPlaying=\(currentlyPlaying), isReady=\(ready), _playerView=\(_playerView != nil)", category: .mpv)
        MPVLogging.log("handlePlayerSheetVisibility(isVisible:\(isVisible))",
            details: "hasFirstFrame:\(hasFirstFrame) playing:\(currentlyPlaying) ready:\(ready)")

        if isVisible {
            LoggingService.shared.debug("MPV: Resuming rendering for sheet display", category: .mpv)
            MPVLogging.log("handlePlayerSheetVisibility: resuming rendering")
            _playerView?.resumeRendering()
        } else {
            LoggingService.shared.debug("MPV: Pausing rendering - sheet dismissed", category: .mpv)
            MPVLogging.log("handlePlayerSheetVisibility: pausing rendering")
            _playerView?.pauseRendering()
        }
    }

    // MARK: - Picture-in-Picture (iOS)

    /// Tracks whether PiP has been set up
    private var isPiPSetUp = false

    /// Reference to the player state for updating isPiPPossible
    private weak var pipPlayerState: PlayerState?

    /// Reference to the container view for updating PiP layer frame after layout
    private weak var pipContainerView: UIView?

    /// Set up PiP if not already set up.
    /// Called from the representable when the view is updated.
    func setupPiPIfNeeded(in containerView: UIView, playerState: PlayerState?) {
        // Always store playerState so we have it when onDidMoveToWindow fires
        pipPlayerState = playerState

        // Only proceed with actual setup if not already done and view is in window
        guard !isPiPSetUp, containerView.window != nil else { return }

        // Store container reference for updating layer frame after layout
        pipContainerView = containerView

        setupPiP(in: containerView)
        isPiPSetUp = true

        // Update player state after a short delay to let PiP controller initialize
        // and container to be laid out with proper bounds
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            // Update sampleBufferLayer frame now that container has been laid out
            if let containerView = self?.pipContainerView, containerView.bounds.size != .zero {
                self?.pipBridge?.updateLayerFrame(containerView.bounds)
            }
            playerState?.isPiPPossible = self?.isPiPPossible ?? false
        }
    }

    /// The picture is in another view of the player now.
    func pictureMoved(to view: UIView) {
        guard isPiPSetUp, !isPiPActive else { return }
        pipContainerView = view
        pipBridge?.move(to: view)
    }

    /// Set up PiP with the given container view.
    /// - Parameters:
    ///   - containerView: The view to embed the PiP layer in
    func setupPiP(in containerView: UIView) {
        // Create PiP bridge if needed
        if pipBridge == nil {
            pipBridge = MPVPiPBridge()
        }

        guard let pipBridge else { return }

        // Set up the bridge with this backend and the container
        pipBridge.setup(backend: self, in: containerView)

        // Use the restore callback set by PlayerService
        pipBridge.onRestoreUserInterface = { [weak self] in
            await self?.onRestoreFromPiP?()
        }

        // Update render view's PiP status to control main view rendering
        pipBridge.onPiPStatusChanged = { [weak self] isActive in
            self?._playerView?.isPiPActive = isActive
            // Also update player state
            self?.pipPlayerState?.pipState = isActive ? .active : .inactive
            if isActive {
                // Notify that PiP started (to collapse player sheet)
                self?.onPiPDidStart?()
            } else {
                // Disable frame capture when PiP stops (after animation completes)
                self?._playerView?.captureFramesForPiP = false
            }
        }

        // Clear main view to black immediately when PiP starts animating
        pipBridge.onPiPWillStart = { [weak self] in
            // Enable frame capture - this handles system-triggered PiP (when user minimizes app)
            // where captureFramesForPiP wasn't set beforehand
            self?._playerView?.captureFramesForPiP = true
            // Stop presenting to main view immediately
            self?._playerView?.isPiPActive = true
            // Clear to black
            self?._playerView?.clearMainViewForPiP()
        }

        // Note: Main view rendering resumes in onPiPStatusChanged(false) after animation completes.
        // This allows the system "playing in PiP" placeholder to show during close animation.
        pipBridge.onPiPWillStop = { [weak self] in
            // Keep isPiPActive = true so main view shows placeholder during close animation
            _ = self  // Silence unused warning
        }

        // Connect frame capture from render view to PiP bridge
        _playerView?.onFrameReady = { [weak self] pixelBuffer, presentationTime in
            self?.enqueueFrameForPiP(pixelBuffer, presentationTime: presentationTime)
        }

        LoggingService.shared.debug("MPV: PiP setup complete", category: .mpv)
    }

    /// Start Picture-in-Picture.
    func startPiP() {
        guard pipBridge != nil else {
            LoggingService.shared.warning("MPV: Cannot start PiP - not set up", category: .mpv)
            return
        }

        startPiPInternal()
    }

    /// Internal method to actually start PiP after any fullscreen handling
    private func startPiPInternal() {
        // Enable frame capture for PiP - start capturing BEFORE requesting PiP
        // so the sample buffer layer has content
        _playerView?.captureFramesForPiP = true

        // Wait a moment for frames to be captured, then start PiP
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pipBridge?.startPiP()
        }
    }

    /// Stop Picture-in-Picture.
    func stopPiP() {
        pipBridge?.stopPiP()
        // Frame capture is disabled in onPiPStatusChanged callback after animation completes
    }

    /// Toggle Picture-in-Picture.
    func togglePiP() {
        if isPiPActive {
            stopPiP()
        } else {
            startPiP()
        }
    }

    /// Called by render view when a frame is ready for PiP display.
    func enqueueFrameForPiP(_ pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
        guard let pipBridge else { return }

        // Update playback state for PiP controls
        pipBridge.updatePlaybackState(
            duration: duration,
            currentTime: currentTime,
            isPaused: !isPlaying
        )

        pipBridge.enqueueFrame(pixelBuffer, presentationTime: presentationTime)
    }

    // MARK: - Private Methods

    /// Called when the render view has rendered its first frame.
    /// This is used to track that we've actually displayed video content.
    private func handleFirstFrameRendered() {
        // Verify this callback belongs to a current load operation
        // (defends against stale callbacks from a previous video)
        guard currentLoadingID != nil else {
            LoggingService.shared.debug("MPV: Ignoring stale first frame callback (no active load)", category: .mpv)
            return
        }

        hasDisplayedVideo = true
        hasDrawnPicture = true
        isPictureReturning = false
        LoggingService.shared.debug("MPV: First frame rendered, hasDisplayedVideo = true, pendingInitialSeek = \(pendingInitialSeek), cacheTime = \(demuxerCacheTime)s", category: .mpv)

        // If we're waiting to mark ready after a resume seek, do it now
        // Don't mark ready if an initial seek is pending - wait until seek completes
        if !isReady && !isSeeking && !pendingInitialSeek {
            isReady = true
            hasStartedPlayback = true

            // Resume playback if we paused for initial seek
            if pendingPlayAfterSeek {
                pendingPlayAfterSeek = false
                mpvClient?.play()
                LoggingService.shared.debug("MPV: First frame rendered, resuming playback after initial seek", category: .mpv)
            }

            // Notify UI that we're ready to show video
            delegate?.backendDidBecomeReady(self)
            delegate?.backend(self, didChangeState: isPlaying ? .playing : .ready)
        }
    }

    /// Pick the most informative recent mpv log line and combine with the END_FILE error string.
    /// Used to populate `BackendError.loadFailed` so the user sees the underlying cause.
    private func composeLoadErrorDetail(errorCode: Int32, errorString: String?) -> String {
        let logLines = mpvClient?.recentLogLines() ?? []
        let preferred = pickMostInformativeLogLine(logLines)
        if let preferred {
            if let errorString, !errorString.isEmpty {
                return "\(errorString): \(preferred)"
            }
            return preferred
        }
        return errorString ?? "unknown error (code \(errorCode))"
    }

    /// Returns ` — <line>` for inclusion in a timeout message if a useful log line exists; otherwise empty.
    private func logBufferDetailIfAny() -> String {
        guard let mpvClient else { return "" }
        if let line = pickMostInformativeLogLine(mpvClient.recentLogLines()) {
            return " — \(line)"
        }
        return ""
    }

    /// Pick the most relevant line: prefer error-level entries containing keywords like
    /// "HTTP error", "Failed", "error", falling back to the most recent error/warn line.
    private func pickMostInformativeLogLine(_ lines: [MPVLogLine]) -> String? {
        guard !lines.isEmpty else { return nil }
        let keywords = ["HTTP error", "Failed", "Cannot open", "No such", "refused", "timed out", "resolve"]

        // Search most-recent-first.
        let reversed = Array(lines.reversed())

        if let keywordHit = reversed.first(where: { line in
            line.severity >= 3 && keywords.contains(where: { line.text.localizedCaseInsensitiveContains($0) })
        }) {
            return keywordHit.formatted
        }

        if let errorLine = reversed.first(where: { $0.severity >= 4 }) {
            return errorLine.formatted
        }

        return reversed.first(where: { $0.severity >= 3 })?.formatted
    }

    /// How often a start looks whether the song is there. Every look too late
    /// is silence.
    private static let readyCheckInterval: Duration = .milliseconds(20)

    private func waitForReady(loadingID: UUID) async throws {
        let start = Date()
        let timeout = currentLoadTimeout

        LoggingService.shared.debug("MPV: Waiting for stream ready (timeout: \(Int(timeout))s, attempt \(retryCount + 1)/\(maxRetries + 1))", category: .mpv)

        // Wait for video to be ready
        while !isReady {
            // Check if this load was cancelled
            guard currentLoadingID == loadingID else {
                throw CancellationError()
            }

            // Fail fast: MPV already reported an END_FILE error for this load.
            if loadFailedDuringWait {
                let detail = lastLoadErrorDetail ?? "MPV reported load error"
                throw BackendError.loadFailed("Failed to load stream: \(detail)")
            }

            if Date().timeIntervalSince(start) > timeout {
                let detail = lastLoadErrorDetail.map { " — \($0)" } ?? logBufferDetailIfAny()
                throw BackendError.loadFailed("Timeout waiting for MPV to load stream (\(Int(timeout))s)\(detail)")
            }

            try await Task.sleep(for: Self.readyCheckInterval)
        }

        // If we have an external audio track, wait for PLAYBACK_RESTART after audio is added
        if isWaitingForExternalAudio {
            LoggingService.shared.debug("MPV: Waiting for external audio track to load", category: .mpv)
            while isWaitingForExternalAudio {
                guard currentLoadingID == loadingID else {
                    throw CancellationError()
                }

                if loadFailedDuringWait {
                    let detail = lastLoadErrorDetail ?? "MPV reported load error"
                    throw BackendError.loadFailed("Failed to load audio track: \(detail)")
                }

                if Date().timeIntervalSince(start) > timeout {
                    let detail = lastLoadErrorDetail.map { " — \($0)" } ?? logBufferDetailIfAny()
                    throw BackendError.loadFailed("Timeout waiting for audio track (\(Int(timeout))s)\(detail)")
                }

                try await Task.sleep(for: Self.readyCheckInterval)
            }
            LoggingService.shared.debug("MPV: External audio track loaded", category: .mpv)
        }

        delegate?.backend(self, didChangeState: .ready)
        announcePicture(for: loadingID)
    }

    /// The cover stays until there really is a picture, or the player would be black for a
    /// moment. The song doesn't wait for it.
    private func announcePicture(for loadingID: UUID?) {
        guard loadedStreamHasVideo, !isVideoDisabledForBackground, !hasDrawnPicture, UIApplication.shared.applicationState != .background else {
            delegate?.backendDidBecomeReady(self)
            return
        }
        Task { @MainActor [weak self] in
            let start = Date()
            while let self, !hasDrawnPicture, Date().timeIntervalSince(start) < 2 {
                guard currentLoadingID == loadingID else { return }
                // The player puts the view on the screen now that the song is there. If it
                // doesn't, because the player is small, nobody draws and nobody looks.
                if _playerView?.window == nil, Date().timeIntervalSince(start) > 0.15 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard let self, currentLoadingID == loadingID else { return }
            delegate?.backendDidBecomeReady(self)
        }
    }
}

// MARK: - MPVClientDelegate

extension MPVBackend: MPVClientDelegate {
    nonisolated func mpvClient(_ client: MPVClient, didUpdateProperty property: String, value: Any?) {
        if PerfCounter.enabled {
            PerfCounter.count("mpv.property." + property)
        }
        Task { @MainActor [weak self] in
            self?.handlePropertyChange(property: property, value: value)
        }
    }

    nonisolated func mpvClient(_ client: MPVClient, didReceiveEvent event: mpv_event_id) {
        Task { @MainActor [weak self] in
            self?.handleEvent(event)
        }
    }

    nonisolated func mpvClient(_ client: MPVClient, didUpdateCacheState cacheState: MPVCacheState) {
        // Cache state is used for buffer display on seek bar - no action needed here
    }

    nonisolated func mpvClient(_ client: MPVClient, didUpdateTrackList tracks: [MPVTrack]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.tracks = tracks
            self.delegate?.backend(self, didUpdateTracks: tracks)
        }
    }

    nonisolated func mpvClientDidEndFile(_ client: MPVClient, reason: MPVEndFileReason, errorCode: Int32, errorString: String?) {
        Task { @MainActor [weak self] in
            self?.handleEndFile(reason: reason, errorCode: errorCode, errorString: errorString)
        }
    }

    // MARK: - The end of a song

    /// Where the song is by now. mpv says it a few times a second. When it says
    /// nothing for longer, the song waits for the network.
    private var audibleTime: Double {
        guard isPlaying else { return currentTime }
        let since = (ContinuousClock.now - timeSeenAt) / .seconds(1)
        return currentTime + (isPlayingEnd ? since : min(since, 1)) * Double(_rate)
    }

    /// mpv says that a song is over when it has handed on the last of its sound. Apple's
    /// renderer holds two to four seconds of that. They are played here by the clock, and
    /// only then the song is over. Without this, every song would lose its end.
    private func playEnd() {
        guard !isPlayingEnd, !hasReachedEOF else { return }
        let time = audibleTime, left = duration - time
        // Not all of it was there: the song just broke off, and the rest has to be loaded again.
        if isPlaying, left >= 8, !hasWholeSong, let delegate {
            LoggingService.shared.logMPV("The song broke off \(Int(left)) s before its end")
            (hasReachedEOF, isPlaying, currentTime) = (true, false, time)
            mpvClient?.pause()
            return delegate.backend(self, didBreakOffAt: time)
        }
        guard isPlaying, left > 0.05, left < 8 || hasWholeSong else { return finishSong() }
        LoggingService.shared.logMPV("The last \(String(format: "%.1f", left))s are being heard")
        isPlayingEnd = true
        currentTime = time
        timeSeenAt = .now
        endTask?.cancel()
        endTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, !Task.isCancelled, isPlayingEnd else { return }
                (currentTime, timeSeenAt) = (min(duration, audibleTime), .now)
                delegate?.backend(self, didUpdateTime: currentTime)
                if currentTime >= duration - 0.01 { return finishSong() }
            }
        }
    }

    private func leaveEnd() {
        isPlayingEnd = false
        endTask?.cancel()
        endTask = nil
    }

    private func finishSong() {
        LoggingService.shared.debug("MPV: EOF reached", category: .mpv)
        leaveEnd()
        hasReachedEOF = true
        isPlaying = false
        // Rests at the end. A renderer that runs without sound costs battery.
        mpvClient?.pause()
        delegate?.backend(self, didChangeState: .ended)
        delegate?.backendDidFinishPlaying(self)
        onSongOver?()
        onSongOver = nil
    }

    // MARK: - Event Handlers

    private func handlePropertyChange(property: String, value: Any?) {
        switch property {
        case "time-pos":
            if let time = value as? Double, time >= 0, !isPlayingEnd {
                // With the last sound handed on, mpv jumps to the end, which nobody has heard yet.
                if isPlaying, !isSeeking, duration > 0, time > duration - 0.35, time > audibleTime + 0.5 { return playEnd() }
                currentTime = time
                timeSeenAt = .now
                renderView?.updateTimePosition(time)
                delegate?.backend(self, didUpdateTime: time)
                watchPicture()
                // Ready state is now handled by handleFirstFrameRendered()
            }

        case "duration":
            if let dur = value as? Double, dur > 0 {
                duration = dur
                delegate?.backend(self, didUpdateDuration: dur)

                // Audio-only streams may become ready once duration is known
                checkAndMarkReadyIfAudioOnlyDetected()
            }

        case "pause":
            if let paused = value as? Bool {
                LoggingService.shared.debug("MPV: pause = \(paused), isReady = \(isReady), hasReachedEOF = \(hasReachedEOF)", category: .mpv)
                isPlaying = !paused
                #if !targetEnvironment(simulator)
                renderView?.isPlaybackPaused = paused
                #endif
                // Only send state changes after we're ready (have actual video)
                // This prevents premature transition from loading to playing
                // Don't override ended state when MPV pauses at EOF (keep-open=yes)
                if isReady && !hasReachedEOF {
                    delegate?.backend(self, didChangeState: paused ? .paused : .playing)
                }
            }

        case "demuxer-cache-time":
            if let cached = value as? Double, cached >= 0 {
                // This is a place in the song, not a length.
                demuxerCacheTime = cached
                bufferedTime = max(currentTime, cached)
                delegate?.backend(self, didUpdateBufferedTime: bufferedTime)
            }

        case "speed":
            if let speed = value as? Double {
                _rate = Float(speed)
            }

        case "core-idle":
            // core-idle indicates MPV is processing, but doesn't mean frames are ready
            break

        case "eof-reached":
            // With keep-open=yes, MPV sends eof-reached=true instead of end-file event
            if let eofReached = value as? Bool {
                if eofReached { playEnd() } else { hasReachedEOF = false }
            }

        case "seeking":
            if let seeking = value as? Bool {
                isSeeking = seeking
                LoggingService.shared.debug("MPV: seeking = \(seeking), hasDisplayedVideo = \(hasDisplayedVideo), isReady = \(isReady)", category: .mpv)

                // When seeking completes, check if we can mark ready
                if !seeking {
                    // Try to mark ready based on video size (fallback for render callback)
                    checkAndMarkReadyIfVideoAvailable()

                    // If we already displayed a frame before seek started, we can mark ready now
                    // This handles the case where handleFirstFrameRendered was deferred due to pendingInitialSeek
                    if hasDisplayedVideo && !isReady {
                        LoggingService.shared.debug("MPV: Seek completed with displayed video, marking ready", category: .mpv)
                        isReady = true
                        hasStartedPlayback = true

                        // Resume playback if we paused for initial seek
                        if pendingPlayAfterSeek {
                            pendingPlayAfterSeek = false
                            mpvClient?.play()
                        }

                        announcePicture(for: currentLoadingID)
                        delegate?.backend(self, didChangeState: isPlaying ? .playing : .ready)
                    }
                }
            }

        case "width":
            if let width = value as? Int64, width > 0 {
                videoWidth = Int(width)
                knowsPictureSize = true
                notifyVideoSizeIfReady()
            }

        case "height":
            if let height = value as? Int64, height > 0 {
                videoHeight = Int(height)
                knowsPictureSize = true
                notifyVideoSizeIfReady()
            }

        case "container-fps":
            if let fps = value as? Double, fps > 0 {
                containerFps = fps
                updateRenderViewFPS()
            }

        case "paused-for-cache":
            if let isPausedForCache = value as? Bool {
                pausedForCache = isPausedForCache
                // Use cached values to avoid sync fetch on main thread
                LoggingService.shared.debug("MPV: paused-for-cache = \(isPausedForCache), cache-time = \(demuxerCacheTime)s", category: .mpv)

                // Check for buffer stall condition
                if isPausedForCache && cacheBufferingState == 0 && !isInitialLoading {
                    startBufferStallDetection()
                } else {
                    stopBufferStallDetection()
                }
            }

        case "cache-buffering-state":
            if let state = value as? Int64 {
                cacheBufferingState = Int(state)
                LoggingService.shared.debug("MPV: cache-buffering-state = \(state)%", category: .mpv)
                delegate?.backend(self, didUpdateBufferProgress: Int(state))

                // If buffer is no longer at 0%, cancel stall detection
                if state > 0 {
                    stopBufferStallDetection()
                }
            }

        case "video-codec":
            if let codec = value as? String {
                videoCodec = codec
            }

        case "hwdec-current":
            if let hwdec = value as? String {
                hwdecCurrent = hwdec
                checkHwdecFallback(hwdec, source: "event")
            }

        case "hwdec-interop":
            if let interop = value as? String {
                hwdecInterop = interop
            }

        default:
            break
        }
    }

    /// Notify delegate of video size when both dimensions are available
    private func notifyVideoSizeIfReady() {
        guard videoWidth > 0, videoHeight > 0 else { return }
        LoggingService.shared.debug("MPV: Video size detected: \(videoWidth)x\(videoHeight)", category: .mpv)
        delegate?.backend(self, didUpdateVideoSize: videoWidth, height: videoHeight)

        // Update PiP capture dimensions and aspect ratio, coalesced.
        // Width and height arrive as separate MPV property events and the old
        // values are kept across video switches, so right after a switch one of
        // them can still be stale (e.g. new width paired with old height).
        // Debounce so capture buffers and the PiP window never see that
        // transient mixed size.
        pipVideoSizeUpdateTask?.cancel()
        pipVideoSizeUpdateTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else { return }
            let width = self.videoWidth
            let height = self.videoHeight
            guard width > 0, height > 0 else { return }
            // Content dimensions must update before the aspect ratio: on macOS
            // the aspect update flushes the PiP sample buffer during active PiP,
            // and a stale-sized frame captured afterwards would make AVKit
            // re-read the old dimensions.
            self.renderView?.videoContentWidth = width
            self.renderView?.videoContentHeight = height
            self.pipBridge?.updateVideoAspectRatio(CGFloat(width) / CGFloat(height))
        }

        // Update render view with video FPS for display link frame rate matching
        updateRenderViewFPS()

        // Use video size detection as a fallback signal that video is ready
        // This handles cases where the render view's first-frame callback doesn't fire
        checkAndMarkReadyIfVideoAvailable()
    }

    /// Seed render/display cadence from API metadata before MPV finishes probing.
    /// MPV will overwrite this later with the exact container FPS when available.
    private func applyStreamFrameRateHint(_ stream: Stream) {
        guard let fps = stream.fps, fps > 0 else { return }
        containerFps = Double(fps)
        updateRenderViewFPS()
    }

    /// Update render view's video FPS for display link frame rate matching
    private func updateRenderViewFPS() {
        // Use cached container-fps (set via property observation to avoid sync fetch on main thread)
        guard containerFps > 0 else { return }
        renderView?.videoFPS = containerFps
        LoggingService.shared.debug("MPV: Video FPS detected: \(containerFps)", category: .mpv)
    }

    /// Mark as ready if we have video dimensions and aren't seeking
    /// This is a fallback for when the render view's first-frame callback doesn't fire
    private func checkAndMarkReadyIfVideoAvailable() {
        guard !isReady, !isSeeking, hasRestarted, videoWidth > 0, videoHeight > 0 else { return }

        LoggingService.shared.debug("MPV: Marking ready based on video size detection", category: .mpv)
        isReady = true
        hasDisplayedVideo = true
        hasStartedPlayback = true

        // Resume playback if we paused for initial seek
        if pendingPlayAfterSeek {
            pendingPlayAfterSeek = false
            mpvClient?.play()
            LoggingService.shared.debug("MPV: Resuming playback after video size detected", category: .mpv)
        }

        // The size is known before anything is drawn
        announcePicture(for: currentLoadingID)
        delegate?.backend(self, didChangeState: isPlaying ? .playing : .ready)
    }

    /// Mark as ready if this is an audio-only stream detected by MPV
    /// Audio-only streams (like SoundCloud) have no video codec and zero dimensions
    /// This is a fallback when no video frames or dimensions are available
    private func checkAndMarkReadyIfAudioOnlyDetected() {
        guard !isReady, !isSeeking else { return }
        // Only apply this path for streams the user actually selected as audio-only.
        // For video streams with a separate audio track (DASH), PLAYBACK_RESTART can
        // fire before mpv has demuxed the video — videoWidth/codec are still 0 — and
        // we'd incorrectly mark ready as audio-only and start playback before video
        // decoding catches up, producing an audible startup A/V desync.
        guard currentStream?.isAudioOnly == true else { return }
        // Detect audio-only: no video codec and no video dimensions from MPV
        guard videoCodec.isEmpty, videoWidth == 0, videoHeight == 0 else { return }
        // Ensure stream metadata is loaded
        guard duration > 0 else { return }

        LoggingService.shared.debug("MPV: Marking ready for audio-only stream (no video track detected)", category: .mpv)
        isReady = true
        hasStartedPlayback = true

        // Resume playback if we paused for initial seek
        if pendingPlayAfterSeek {
            pendingPlayAfterSeek = false
            mpvClient?.play()
            LoggingService.shared.debug("MPV: Resuming playback after audio-only stream ready", category: .mpv)
        }

        delegate?.backendDidBecomeReady(self)
        delegate?.backend(self, didChangeState: isPlaying ? .playing : .ready)
    }

    private func handleEvent(_ event: mpv_event_id) {
        switch event {
        case MPV_EVENT_FILE_LOADED:
            LoggingService.shared.debug("MPV: File loaded", category: .mpv)
            hasLoadedFile = true
            hwdecTrackingArmed = true
            startWatchingDecoder()
            // Log hwdec diagnostics on tvOS (use cached values to avoid sync fetch)
            reactivateAudioSession()

        case MPV_EVENT_PLAYBACK_RESTART:
            // PLAYBACK_RESTART fires when seek/load completes and playback can begin
            // When loading with external audio, this signals the audio track is ready
            LoggingService.shared.debug("MPV: Playback restart event (waitingForAudio=\(isWaitingForExternalAudio))", category: .mpv)
            if isWaitingForExternalAudio {
                isWaitingForExternalAudio = false
            }
            hasRestarted = hasLoadedFile
            checkAndMarkReadyIfVideoAvailable()

            // Audio-only streams become ready when playback can begin
            // (no video frames or dimensions to wait for)
            checkAndMarkReadyIfAudioOnlyDetected()

            reactivateAudioSession()

        case MPV_EVENT_SEEK:
            LoggingService.shared.debug("MPV: Seek completed", category: .mpv)

        case MPV_EVENT_AUDIO_RECONFIG:
            LoggingService.shared.debug("MPV: Audio reconfigured", category: .mpv)
            reactivateAudioSession()

        default:
            break
        }
    }

    // MARK: - Audio Session

    /// Ensures audio session is active for Now Playing integration.
    /// Call this before setting up Now Playing info to ensure the system
    /// recognizes the app as an active media source.
    func ensureAudioSessionActive() {
        reactivateAudioSession()
    }

    /// Re-activates the audio session to ensure Now Playing integration works.
    /// MPV's audio handling can cause iOS to lose track of the active audio source,
    /// so we need to re-activate the session at key playback events.
    private func reactivateAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            // The same settings as PlayerService. When the two differ, every song
            // changes the session twice, which holds up the screen and the sound.
            if session.category != .playback || session.mode != .default {
                try session.setCategory(.playback, mode: .default)
            }
            try session.setActive(true, options: [])
            LoggingService.shared.debug("MPV: Audio session reactivated for Now Playing", category: .mpv)
        } catch {
            LoggingService.shared.error("MPV: Failed to reactivate audio session: \(error.localizedDescription)", category: .mpv)
        }
    }

    private func handleEndFile(reason: MPVEndFileReason, errorCode: Int32 = 0, errorString: String? = nil) {
        // A song that stood ready is gone. It is loaded again when its turn comes.
        if ahead != nil, !isInitialLoading { isReady = false }
        switch reason {
        case .eof:
            LoggingService.shared.debug("MPV: End of file", category: .mpv)
            isPlaying = false
            delegate?.backend(self, didChangeState: .ended)
            delegate?.backendDidFinishPlaying(self)

        case .error:
            // During initial loading, error handling is done in waitForReady() / loadWithRetry()
            // Only report errors here if we're not in initial loading (e.g., mid-playback failure)
            if !isInitialLoading {
                LoggingService.shared.logMPVError("MPV: Playback error")

                // Mid-playback errors are likely due to expired stream URLs
                // Request stream refresh to attempt recovery
                LoggingService.shared.logMPV("MPV: Requesting stream refresh for mid-playback error")
                delegate?.backend(self, didRequestStreamRefresh: currentTime)
            } else {
                // Capture detailed cause for waitForReady to surface in BackendError.loadFailed.
                lastLoadErrorDetail = composeLoadErrorDetail(errorCode: errorCode, errorString: errorString)
                loadFailedDuringWait = true
                LoggingService.shared.debug("MPV: Load error (will retry) — \(lastLoadErrorDetail ?? errorString ?? "unknown")", category: .mpv)
            }

        case .stop:
            // During initial loading (e.g., stream switch), the previous file ends with .stop
            // Don't report idle state as we're loading the new stream
            if !isInitialLoading {
                LoggingService.shared.debug("MPV: Playback stopped", category: .mpv)
                isPlaying = false
                delegate?.backend(self, didChangeState: .idle)
            } else {
                LoggingService.shared.debug("MPV: Previous stream stopped (loading new stream)", category: .mpv)
            }

        default:
            break
        }
    }

    // MARK: - Buffer Stall Detection

    /// Start monitoring for buffer stall (buffer stuck at 0% for too long).
    /// Called when paused-for-cache becomes true with 0% buffer during playback.
    private func startBufferStallDetection() {
        // Don't restart if already tracking
        guard bufferStallStartTime == nil else { return }

        bufferStallStartTime = Date()
        LoggingService.shared.debug("MPV: Buffer stall detection started", category: .mpv)

        // Start a periodic check task
        bufferStallCheckTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))  // Check every 5 seconds

                guard let self, !Task.isCancelled else { return }
                guard let stallStart = self.bufferStallStartTime else { return }

                let stallDuration = Date().timeIntervalSince(stallStart)
                // Use cached values (updated via property observation) to avoid sync fetch
                let bufferingState = self.cacheBufferingState
                let isPausedForCache = self.pausedForCache

                // Log stall progress
                LoggingService.shared.debug("MPV: Buffer stall check - duration=\(Int(stallDuration))s, buffering=\(bufferingState)%, pausedForCache=\(isPausedForCache)", category: .mpv)

                // If buffer is still at 0% and paused for cache after timeout, trigger refresh
                if stallDuration >= self.bufferStallTimeout && bufferingState == 0 && isPausedForCache {
                    LoggingService.shared.logMPV("MPV: Buffer stalled for \(Int(stallDuration))s, requesting stream refresh")
                    self.stopBufferStallDetection()
                    self.delegate?.backend(self, didRequestStreamRefresh: self.currentTime)
                    return
                }
            }
        }
    }

    /// Stop buffer stall monitoring.
    /// Called when buffer recovers, playback resumes, or refresh is triggered.
    private func stopBufferStallDetection() {
        guard bufferStallStartTime != nil else { return }

        bufferStallCheckTask?.cancel()
        bufferStallCheckTask = nil
        bufferStallStartTime = nil
        LoggingService.shared.debug("MPV: Buffer stall detection stopped", category: .mpv)
    }

    // MARK: - Hardware Decoding Fallback Detection

    /// Decoder state for diagnostics heartbeats, from cached values (no mpv fetch).
    var decoderDiagnosticsSummary: String {
        "codec=\(videoCodec.isEmpty ? "none" : videoCodec) hwdec=\(hwdecCurrent.isEmpty ? "none" : hwdecCurrent)"
            + " hwUsedThisFile=\(hwdecUsedForCurrentFile ?? "no") fallbackReported=\(hwdecFallbackReported)"
    }

    private func resetHwdecFallbackTracking() {
        hwdecTrackingArmed = false
        hwdecUsedForCurrentFile = nil
        hwdecFallbackReported = false
    }

    /// Detects mpv dropping from hardware to software decoding mid-file.
    /// Armed at FILE_LOADED so stale events from the previous file are ignored;
    /// only a file that was seen hardware decoded can report a fallback.
    private func checkHwdecFallback(_ hwdec: String, source: String) {
        // The poll sees silent fallbacks the property event misses; keep the cache current.
        if !hwdec.isEmpty { hwdecCurrent = hwdec }
        guard hwdecTrackingArmed, !hwdec.isEmpty else { return }

        guard hwdec == "no" else {
            if hwdecFallbackReported {
                LoggingService.shared.warning("MPV: Hardware decoding resumed (\(hwdec), via \(source))", category: .mpv)
                hwdecFallbackReported = false
            }
            hwdecUsedForCurrentFile = hwdec
            return
        }

        guard let previous = hwdecUsedForCurrentFile, !hwdecFallbackReported,
              LoggingService.shared.isEnabled else { return }
        hwdecFallbackReported = true

        var context = [
            "hwdec: \(previous) -> no (detected via \(source))",
            "codec: \(videoCodec.isEmpty ? "unknown" : videoCodec) \(videoWidth)x\(videoHeight)"
                + " stream=\(currentStream?.qualityLabel ?? "?") \(currentStream?.format ?? "")",
            "playback: time=\(Int(currentTime))/\(Int(duration)) playing=\(isPlaying)",
            "scene: \(lastScenePhase)"
                + (lastScenePhaseChange.map { String(format: " (changed %.0fs ago)", Date().timeIntervalSince($0)) } ?? " (no change since launch)"),
            "thermal: \(ProcessInfo.processInfo.thermalState.rawValue)"
                + " lowPower: \(ProcessInfo.processInfo.isLowPowerModeEnabled)",
        ]
        context.append("pip: \(isPiPActive)")
        let recentLines = mpvClient?.recentLogLines().map(\.formatted) ?? []
        context.append("recent mpv log (\(recentLines.count) lines):")
        context.append(contentsOf: recentLines)

        LoggingService.shared.warning(
            "MPV: Hardware decoding fell back to software mid-playback",
            category: .mpv,
            details: context.joined(separator: "\n")
        )

        if lastScenePhase == .active {
            delegate?.backendDidFallBackToSoftwareDecoding(self)
        } else {
            hwdecFallbackAlertPending = true
        }
    }

    // MARK: - Hardware Decoding

    /// Looks now and then whether the chip still decodes the picture.
    private func startWatchingDecoder() {
        guard decoderWatch == nil else { return }
        decoderWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self, !Task.isCancelled, let client = mpvClient else { return }
                guard hwdecUsedForCurrentFile != nil, let hwdec = await client.getStringAsync("hwdec-current") else { continue }
                checkHwdecFallback(hwdec, source: "poll")
            }
        }
    }

    private func stopWatchingDecoder() {
        decoderWatch?.cancel()
        decoderWatch = nil
    }
}
