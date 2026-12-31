//
//  MPVPiPBridge.swift
//  Yattee
//
//  Native Picture-in-Picture support for MPV using AVSampleBufferDisplayLayer.
//

import AVKit
import CoreMedia
import CoreVideo
import os

import UIKit
typealias PlatformView = UIView
typealias PlatformColor = UIColor

/// Bridges MPV video output to AVPictureInPictureController using AVSampleBufferDisplayLayer.
/// This enables native PiP for MPV-rendered content.
@MainActor
final class MPVPiPBridge: NSObject {
    // MARK: - Properties

    private let sampleBufferLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?
    private weak var mpvBackend: MPVBackend?
    /// The view currently hosting `sampleBufferLayer`; used to reach the scene's screen while PiP is active.
    private weak var containerView: PlatformView?

    /// Whether PiP is currently active.
    var isPiPActive: Bool {
        pipController?.isPictureInPictureActive ?? false
    }

    /// Whether PiP is possible (controller exists and is not nil).
    var isPiPPossible: Bool {
        pipController?.isPictureInPicturePossible ?? false
    }

    /// Callback for when user wants to restore from PiP to main app.
    var onRestoreUserInterface: (() async -> Void)?

    /// Callback for when PiP active status changes.
    var onPiPStatusChanged: ((Bool) -> Void)?

    /// Callback for when PiP will start (for early UI updates like clearing main view)
    var onPiPWillStart: (() -> Void)?

    /// Callback for when PiP will stop (to resume main view rendering before animation ends)
    var onPiPWillStop: (() -> Void)?

    /// Callback for when PiP stops without restore (user clicked close button in PiP)
    var onPiPDidStopWithoutRestore: (() -> Void)?

    /// Callback for when isPictureInPicturePossible changes
    var onPiPPossibleChanged: ((Bool) -> Void)?

    /// Callback for when PiP render size changes (for resizing capture buffers)
    var onPiPRenderSizeChanged: ((CMVideoDimensions) -> Void)?

    /// KVO observation for isPictureInPicturePossible
    private var pipPossibleObservation: NSKeyValueObservation?

    /// Current video aspect ratio (width / height)
    private var videoAspectRatio: CGFloat = 16.0 / 9.0

    /// Set when AVKit begins stopping PiP; used to detect an ignored stop request
    private var pipStopObserved = false

    /// Track whether restore was requested before PiP stopped
    private var restoreWasRequested = false

    // MARK: - Format Descriptions

    private var currentFormatDescription: CMVideoFormatDescription?
    private var lastPresentationTime: CMTime = .zero

    /// Timebase for controlling sample buffer display timing
    private var timebase: CMTimebase?

    /// Cache last pixel buffer to re-enqueue during close animation
    private var lastPixelBuffer: CVPixelBuffer?

    // MARK: - Playback State (Thread-Safe for nonisolated delegate methods)

    /// Cached duration for PiP time range (thread-safe)
    private let _duration = OSAllocatedUnfairLock(initialState: 0.0)
    /// Cached paused state for PiP (thread-safe)
    private let _isPaused = OSAllocatedUnfairLock(initialState: false)

    /// Update cached playback state from backend (call periodically)
    func updatePlaybackState(duration: Double, currentTime: Double, isPaused: Bool) {
        _duration.withLock { $0 = duration }
        _isPaused.withLock { $0 = isPaused }

        // Update timebase with current playback position
        if let timebase {
            let time = CMTime(seconds: currentTime, preferredTimescale: 90000)
            CMTimebaseSetTime(timebase, time: time)
        }
    }

    // MARK: - Setup

    /// Set up PiP with the given MPV backend and container view.
    /// - Parameters:
    ///   - backend: The MPV backend to connect to
    ///   - containerView: The view to embed the sample buffer layer in
    func setup(backend: MPVBackend, in containerView: PlatformView) {
        self.mpvBackend = backend
        self.containerView = containerView

        // Configure sample buffer layer
        sampleBufferLayer.frame = containerView.bounds
        sampleBufferLayer.videoGravity = .resizeAspect
        sampleBufferLayer.contentsGravity = .resizeAspect
        sampleBufferLayer.backgroundColor = PlatformColor.clear.cgColor

        // Set up timebase for controlling playback timing
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        )
        if let timebase {
            self.timebase = timebase
            sampleBufferLayer.controlTimebase = timebase
            CMTimebaseSetRate(timebase, rate: 1.0)
            CMTimebaseSetTime(timebase, time: .zero)
        }

        // IMPORTANT: Hide the layer during normal playback so it doesn't cover
        // the OpenGL rendering. It will be shown when PiP is active.
        sampleBufferLayer.isHidden = true

        // Layer must be in view hierarchy for PiP to work, but can be hidden
        containerView.layer.addSublayer(sampleBufferLayer)

        createPiPController()

        // Observe app lifecycle to handle background transitions while PiP is active
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )

        LoggingService.shared.debug("MPVPiPBridge: Setup complete", category: .mpv)
    }

    /// Puts the layer into the view that holds the picture now. One that stays behind in a
    /// view that is gone can't open the small window any more.
    func move(to view: PlatformView) {
        guard !isPiPActive, sampleBufferLayer.superlayer !== view.layer else { return }
        containerView = view
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.addSublayer(sampleBufferLayer)
        if !view.bounds.isEmpty { sampleBufferLayer.frame = view.bounds }
        CATransaction.commit()
    }

    /// Manually notify current isPiPPossible state.
    /// Call this after setting up onPiPPossibleChanged callback.
    func notifyPiPPossibleState() {
        onPiPPossibleChanged?(isPiPPossible)
    }

    /// Update the video aspect ratio for proper PiP sizing.
    /// Call this when video dimensions are known or change.
    /// - Parameter aspectRatio: Video width divided by height (e.g., 16/9 = 1.777...)
    func updateVideoAspectRatio(_ aspectRatio: CGFloat) {
        guard aspectRatio > 0 else { return }
        videoAspectRatio = aspectRatio

        // On iOS, don't modify bounds when PiP is inactive - this causes frame misalignment
        // (negative Y offset) which breaks the system's PiP restore UI positioning.
        // AVKit gets the aspect ratio from the enqueued video frames.

        // If PiP is active and video changed, calculate and update the layer frame.
        // The superlayer bounds don't update during PiP (view hierarchy hidden),
        // so we calculate the correct frame based on screen width and aspect ratio.
        if isPiPActive {
            // Detect significant aspect ratio change - if so, flush buffer to force AVKit
            // to re-read video dimensions from the new format description
            let currentBounds = sampleBufferLayer.bounds
            if currentBounds.height > 0 {
                let previousRatio = currentBounds.width / currentBounds.height
                let ratioChange = abs(aspectRatio - previousRatio) / previousRatio

                if ratioChange > 0.05 { // >5% change indicates new video
                    // Flush buffer and clear format description to force AVKit to re-read dimensions
                    sampleBufferLayer.sampleBufferRenderer.flush()
                    currentFormatDescription = nil

                    LoggingService.shared.debug("MPVPiPBridge: Flushed buffer for aspect ratio change \(previousRatio) -> \(aspectRatio)", category: .mpv)
                }
            }

            // TODO: Modernization - The UIScreen.main fallback assumes a single display. It is only
            // reached when the container view has no window scene (e.g. layer detached); consider
            // returning early there instead of sizing against a screen the layer may not be on.
            let screenBounds = containerView?.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
            let screenWidth = screenBounds.width
            // Calculate height based on aspect ratio, capped to leave room for details
            let maxHeight = screenBounds.height * 0.6 // Leave 40% for details
            let calculatedHeight = screenWidth / aspectRatio
            let height = min(calculatedHeight, maxHeight)
            let width = height < calculatedHeight ? height * aspectRatio : screenWidth
            let newFrame = CGRect(x: 0, y: 0, width: width, height: height)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sampleBufferLayer.frame = newFrame
            sampleBufferLayer.bounds = CGRect(origin: .zero, size: newFrame.size)
            CATransaction.commit()
            pipController?.invalidatePlaybackState()
            LoggingService.shared.debug("MPVPiPBridge: Updated aspect ratio to \(aspectRatio), calculated layer frame during PiP: \(newFrame)", category: .mpv)
        } else {
            LoggingService.shared.debug("MPVPiPBridge: Updated aspect ratio to \(aspectRatio) (bounds unchanged on iOS)", category: .mpv)
        }
    }

    @objc private func appWillResignActive() {
        guard isPiPActive, let timebase else { return }

        // Sync timebase and pre-buffer frames before iOS throttles/suspends
        if let currentTime = mpvBackend?.currentTime {
            let time = CMTime(seconds: currentTime, preferredTimescale: 90000)
            CMTimebaseSetTime(timebase, time: time)
        }
        CMTimebaseSetRate(timebase, rate: 1.0)
        preBufferFramesForBackgroundTransition()
    }

    @objc private func appDidEnterBackground() {
        guard isPiPActive, let timebase else { return }

        // Ensure timebase is synced and running
        if let currentTime = mpvBackend?.currentTime {
            let time = CMTime(seconds: currentTime, preferredTimescale: 90000)
            CMTimebaseSetTime(timebase, time: time)
        }
        CMTimebaseSetRate(timebase, rate: 1.0)

        // Pre-buffer additional frames as secondary buffer
        preBufferFramesForBackgroundTransition()
    }

    /// Pre-buffer frames with future timestamps to bridge iOS background suspension.
    /// Note: iOS suspends app code for ~300-400ms during background transition.
    /// Pre-buffered frames show the same content but keep the layer fed.
    private func preBufferFramesForBackgroundTransition() {
        guard let pixelBuffer = lastPixelBuffer,
              let formatDescription = currentFormatDescription,
              let timebase else { return }

        let currentTimebaseTime = CMTimebaseGetTime(timebase)
        let frameInterval = CMTime(value: 1, timescale: 30)
        var currentPTS = currentTimebaseTime

        // Pre-enqueue 30 frames (~1 second) to bridge the iOS suspension gap
        for _ in 0..<30 {
            currentPTS = CMTimeAdd(currentPTS, frameInterval)

            var sampleTimingInfo = CMSampleTimingInfo(
                duration: frameInterval,
                presentationTimeStamp: currentPTS,
                decodeTimeStamp: .invalid
            )

            var sampleBuffer: CMSampleBuffer?
            CMSampleBufferCreateReadyWithImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescription: formatDescription,
                sampleTiming: &sampleTimingInfo,
                sampleBufferOut: &sampleBuffer
            )

            guard let sampleBuffer else { continue }

            if sampleBufferLayer.sampleBufferRenderer.status != .failed {
                sampleBufferLayer.sampleBufferRenderer.enqueue(sampleBuffer)
            }
        }

        lastPresentationTime = currentPTS
    }

    /// Validate a rect before it reaches PiP geometry. AppKit traps the whole
    /// app when AVKit's PiP host view derives a non-finite frame from our
    /// layer/window geometry (build 264 crash), so reject NaN/infinite or
    /// degenerate rects and log the site instead of storing poisoned values.
    private func sanitizedGeometry(_ rect: CGRect, from site: String) -> CGRect? {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0
        else {
            LoggingService.shared.debug("MPVPiPBridge: rejected invalid geometry \(rect) from \(site)", category: .mpv)
            return nil
        }
        return rect
    }

    /// Update the layer frame when container bounds change.
    /// On macOS, the frame should be relative to the window's content view.
    func updateLayerFrame(_ frame: CGRect) {
        guard let frame = sanitizedGeometry(frame, from: "updateLayerFrame(_:)") else { return }
        sampleBufferLayer.frame = frame
    }

    /// Flush the sample buffer to clear any displayed frame.
    /// Call this when stopping playback to prevent stale frames when reusing backend.
    func flushBuffer() {
        sampleBufferLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        frameCount = 0
    }

    // MARK: - Frame Enqueueing

    /// Track frame count for logging
    private var frameCount = 0

    /// Enqueue a video frame from MPV for display.
    /// This is called by MPV's render callback when a frame is ready.
    /// - Parameters:
    ///   - pixelBuffer: The decoded video frame as CVPixelBuffer
    ///   - presentationTime: The presentation timestamp for this frame
    func enqueueFrame(_ pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
        frameCount += 1

        // Log first few frames and then periodically
        if frameCount <= 3 || frameCount % 60 == 0 {
            let width = CVPixelBufferGetWidth(pixelBuffer)
            let height = CVPixelBufferGetHeight(pixelBuffer)
            LoggingService.shared.debug("MPVPiPBridge: Enqueue frame #\(frameCount), size: \(width)x\(height), layer status: \(sampleBufferLayer.sampleBufferRenderer.status.rawValue)", category: .mpv)
        }

        // Create format description if needed or if dimensions changed
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        if currentFormatDescription == nil ||
           CMVideoFormatDescriptionGetDimensions(currentFormatDescription!).width != Int32(width) ||
           CMVideoFormatDescriptionGetDimensions(currentFormatDescription!).height != Int32(height) {
            var formatDescription: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescriptionOut: &formatDescription
            )
            currentFormatDescription = formatDescription
        }

        guard let formatDescription = currentFormatDescription else { return }

        // Create sample timing info
        var sampleTimingInfo = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30), // Approximate frame duration
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )

        // Create sample buffer
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &sampleTimingInfo,
            sampleBufferOut: &sampleBuffer
        )

        guard let sampleBuffer else { return }

        // Cache the pixel buffer for re-enqueuing during close animation
        lastPixelBuffer = pixelBuffer

        // Enqueue on sample buffer layer
        if sampleBufferLayer.sampleBufferRenderer.status != .failed {
            sampleBufferLayer.sampleBufferRenderer.enqueue(sampleBuffer)
            lastPresentationTime = presentationTime
        } else {
            // Flush and retry if layer is in failed state
            sampleBufferLayer.sampleBufferRenderer.flush()
            sampleBufferLayer.sampleBufferRenderer.enqueue(sampleBuffer)
        }
    }

    /// Re-enqueue the last frame to prevent placeholder from showing
    private func reenqueueLastFrame() {
        guard let pixelBuffer = lastPixelBuffer,
              let formatDescription = currentFormatDescription else { return }

        // Increment presentation time slightly to avoid duplicate timestamps
        let newPresentationTime = CMTimeAdd(lastPresentationTime, CMTime(value: 1, timescale: 30))

        var sampleTimingInfo = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: newPresentationTime,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &sampleTimingInfo,
            sampleBufferOut: &sampleBuffer
        )

        guard let sampleBuffer else { return }

        if sampleBufferLayer.sampleBufferRenderer.status != .failed {
            sampleBufferLayer.sampleBufferRenderer.enqueue(sampleBuffer)
            lastPresentationTime = newPresentationTime
        }
    }

    /// Create the PiP controller for `sampleBufferLayer` and observe whether PiP is possible.
    private func createPiPController() {
        // Create content source for sample buffer playback
        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: sampleBufferLayer,
            playbackDelegate: self
        )

        // Create PiP controller
        pipController = AVPictureInPictureController(contentSource: contentSource)
        pipController?.delegate = self

        // Observe isPictureInPicturePossible changes via KVO
        // Note: Don't use .initial here - callbacks aren't set up yet when setup() is called.
        // Use notifyPiPPossibleState() after setting up callbacks.
        pipPossibleObservation = pipController?.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] _, change in
            let isPossible = change.newValue ?? false
            Task { @MainActor [weak self] in
                self?.onPiPPossibleChanged?(isPossible)
            }
        }
    }

    // MARK: - PiP Control

    /// Start Picture-in-Picture.
    func startPiP() {
        guard let pipController, pipController.isPictureInPicturePossible else {
            LoggingService.shared.warning("MPVPiPBridge: PiP not possible", category: .mpv)
            return
        }

        // Update layer frame to match current superlayer bounds before starting PiP.
        // This ensures the frame is correct for the current video's player area.
        if let superlayer = sampleBufferLayer.superlayer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sampleBufferLayer.frame = superlayer.bounds
            sampleBufferLayer.bounds = CGRect(origin: .zero, size: superlayer.bounds.size)
            CATransaction.commit()
            LoggingService.shared.debug("MPVPiPBridge: Updated layer frame before PiP: \(superlayer.bounds)", category: .mpv)
        }

        // Show the layer before starting PiP - it needs to be visible for PiP to work
        sampleBufferLayer.isHidden = false

        pipController.startPictureInPicture()
        LoggingService.shared.debug("MPVPiPBridge: Starting PiP", category: .mpv)
    }

    /// Stop Picture-in-Picture.
    func stopPiP() {
        guard let controller = pipController else { return }
        pipStopObserved = false
        controller.stopPictureInPicture()
        // Layer will be hidden in didStopPictureInPicture delegate
        LoggingService.shared.debug("MPVPiPBridge: Stopping PiP", category: .mpv)

    }

}

// MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

extension MPVPiPBridge: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        // Update cached state immediately for responsive UI
        _isPaused.withLock { $0 = !playing }

        Task { @MainActor in
            // Update timebase rate
            if let timebase {
                CMTimebaseSetRate(timebase, rate: playing ? 1.0 : 0.0)
            }

            if playing {
                mpvBackend?.play()
            } else {
                mpvBackend?.pause()
            }
            // Notify PiP system that state changed
            pipController?.invalidatePlaybackState()
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        let duration = _duration.withLock { $0 }
        // Return actual duration if known
        if duration > 0 {
            return CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 90000))
        }
        // Fallback to a reasonable default until we know the actual duration
        return CMTimeRange(start: .zero, duration: CMTime(seconds: 3600, preferredTimescale: 90000))
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        _isPaused.withLock { $0 }
    }

    // Optional: Handle skip by interval (completion handler style to avoid compiler crash)
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping @Sendable () -> Void
    ) {
        Task { @MainActor in
            let currentTime = mpvBackend?.currentTime ?? 0
            let newTime = currentTime + skipInterval.seconds
            await mpvBackend?.seek(to: max(0, newTime))
            completionHandler()
        }
    }

    // Optional: Whether to prohibit background audio
    nonisolated func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false // Allow background audio
    }

    // Required: Handle render size changes
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        Task { @MainActor in
            onPiPRenderSizeChanged?(newRenderSize)
            LoggingService.shared.debug("MPVPiPBridge: PiP render size changed to \(newRenderSize.width)x\(newRenderSize.height)", category: .mpv)
        }
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension MPVPiPBridge: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            // Reset restore flag - will be set if user clicks restore button
            restoreWasRequested = false
            // Show the sample buffer layer when PiP starts
            sampleBufferLayer.isHidden = false

            // Notify to clear main view immediately
            onPiPWillStart?()
            LoggingService.shared.debug("MPVPiPBridge: Will start PiP", category: .mpv)
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            onPiPStatusChanged?(true)
            // Debug: Log layer frame and bounds
            LoggingService.shared.debug("MPVPiPBridge: Did start PiP - layer frame: \(sampleBufferLayer.frame), bounds: \(sampleBufferLayer.bounds), videoGravity: \(sampleBufferLayer.videoGravity.rawValue)", category: .mpv)

        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            // Hide the layer again since PiP failed
            sampleBufferLayer.isHidden = true

            onPiPStatusChanged?(false)
            LoggingService.shared.logMPVError("MPVPiPBridge: Failed to start PiP", error: error)
        }
    }

    nonisolated func pictureInPictureControllerWillStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            pipStopObserved = true

            // Pre-enqueue multiple copies of the last frame to ensure buffer has content
            // throughout the entire close animation (typically ~0.3-0.5 seconds)
            for _ in 0..<30 {
                reenqueueLastFrame()
            }

            // Resume main view rendering before animation ends
            // Keep sampleBufferLayer visible and receiving frames during close animation
            // to avoid showing the "video is playing in picture in picture" placeholder
            onPiPWillStop?()

            LoggingService.shared.debug("MPVPiPBridge: Will stop PiP, pre-enqueued frames", category: .mpv)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            pipStopObserved = true

            // Hide the sample buffer layer when PiP stops
            sampleBufferLayer.isHidden = true

            // Clear cached pixel buffer
            lastPixelBuffer = nil

            onPiPStatusChanged?(false)

            // If restore wasn't requested, notify that PiP stopped without restore
            // (user clicked X button instead of restore button)
            if !restoreWasRequested {
                LoggingService.shared.debug("MPVPiPBridge: Did stop PiP without restore (close button)", category: .mpv)
                onPiPDidStopWithoutRestore?()
            } else {
                LoggingService.shared.debug("MPVPiPBridge: Did stop PiP (with restore)", category: .mpv)
            }
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor in
            // Mark that restore was requested - didStopPictureInPicture will check this
            restoreWasRequested = true
            LoggingService.shared.debug("MPVPiPBridge: Restore requested", category: .mpv)
            await onRestoreUserInterface?()
            completionHandler(true)
        }
    }
}

// MARK: - macOS Layer Resize Timer
