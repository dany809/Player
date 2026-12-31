//
//  ExpandedPlayerSheet+Overlays.swift
//  Yattee
//
//  Overlay views and playback actions for the expanded player sheet.
//

import SwiftUI

extension ExpandedPlayerSheet {
    // MARK: - Playback Actions

    /// Starts playback of the current video.
    func startPlayback() {
        guard let playerService, let video = playerState?.currentVideo else { return }

        Task {
            await playerService.playFromSource(video: video)
        }
    }

    /// Restarts playback from the beginning.
    ///
    /// The video this offers has finished, so playing it again is a new watch —
    /// which is the player's to know about, not the overlay's.
    func restartPlayback() {
        guard let playerService else { return }

        Task {
            await playerService.replayCurrentVideo()
        }
    }

    /// Retries playback after a failure.
    func retryPlayback() {
        guard let playerService, let video = playerState?.currentVideo else { return }
        // A song that failed halfway goes on from there.
        let position = playerState?.currentTime

        Task {
            await playerService.play(video: video, startTime: position)
        }
    }

    /// Tries to play a fallback stream.
    func tryFallbackStream(_ stream: Stream) {
        guard let playerService else { return }

        Task {
            await playerService.selectStreamManually(stream, audioStream: nil)
        }
    }

    /// Returns the first muxed stream available.
    var firstMuxedStream: Stream? {
        playerService?.availableStreams.first { $0.isMuxed }
    }

    // MARK: - Thumbnail Overlay Content

    /// Main overlay content that switches based on playback state.
    @ViewBuilder
    func thumbnailOverlayContent(
        isIdle: Bool,
        isEnded: Bool,
        isFailed: Bool,
        isLoading: Bool,
        hasPageBelow: Bool = false
    ) -> some View {
        ZStack {
            if isIdle {
                PlayerOverlayButton(icon: "play.fill", action: startPlayback)
                    .transition(.opacity)
            } else if isEnded, isGoingOn {
                // The next song starts in a moment.
                Color.clear
            } else if isEnded {
                endedOverlay(hasPageBelow: hasPageBelow)
                    .transition(.opacity)
            } else if isFailed {
                loadFailedOverlay
                    .transition(.opacity)
            } else if playerState?.retryState.exhausted == true {
                retryExhaustedOverlay
                    .transition(.opacity)
            } else if isLoading {
                loadingOverlay
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isIdle)
        .animation(.easeInOut(duration: 0.3), value: isEnded)
        .animation(.easeInOut(duration: 0.3), value: isFailed)
        .animation(.easeInOut(duration: 0.3), value: isLoading)
    }

    // MARK: - State Overlays

    /// Whether a song has ended and the next one follows without a countdown.
    private var isGoingOn: Bool {
        isAutoPlayEnabled && nextQueuedVideo != nil && autoPlayCountdownDuration == 0
    }

    /// Overlay shown while video is loading.
    @ViewBuilder
    var loadingOverlay: some View {
        LoadingOverlayView(bufferProgress: playerState?.bufferProgress)
    }

    /// Over the cover of a song that doesn't load.
    @ViewBuilder
    var loadFailedOverlay: some View {
        let isOffline = appEnvironment?.connectivityMonitor.isOnline == false
        Color.black.opacity(0.5)
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Image(icon: isOffline ? "wifi.slash" : "exclamationmark.triangle").font(.title2).accessibilityHidden(true)
                Text(isOffline ? "You're offline" : "This song doesn't play").font(.headline)
                if isOffline {
                    Text("The song starts when the connection is back.").font(.footnote).multilineTextAlignment(.center).opacity(0.8)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)

            HStack(spacing: 12) {
                failedButton(String(localized: "player.error.retry"), icon: "arrow.clockwise", action: retryPlayback)
                    .accessibilityLabel(String(localized: "player.error.retry.accessibilityLabel"))
                // Without a connection the next one wouldn't play either.
                if nextQueuedVideo == nil {
                    failedButton(String(localized: "player.close"), icon: "xmark", action: closeVideo)
                        .accessibilityLabel(String(localized: "player.close.accessibilityLabel"))
                } else if !isOffline {
                    failedButton(String(localized: "Next song"), icon: "forward.fill", action: playNextInQueue)
                }
            }
            if !isOffline {
                Button { presentSheet(.errorDetails(playerState?.errorMessage ?? "Unknown error")) } label: {
                    Text("What went wrong").font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func failedButton(_ name: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(name, icon: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .glassBackground(.regular, in: .capsule, fallback: .ultraThinMaterial)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    /// Overlay shown when retry attempts are exhausted.
    @ViewBuilder
    var retryExhaustedOverlay: some View {
        Color.black.opacity(0.4)
        VStack(spacing: 16) {
            PlayerOverlayButton(icon: "arrow.clockwise", action: retryPlayback)
            Text(String(localized: "player.retry.button"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))

            // Fallback muxed stream button (if available and different from current)
            if let fallbackStream = firstMuxedStream,
               fallbackStream.id != playerState?.currentStream?.id {
                Button(action: { tryFallbackStream(fallbackStream) }) {
                    Text(String(localized: "player.retry.tryResolution \(fallbackStream.resolution?.description ?? "")"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Overlay shown when video playback ends.
    /// - Parameter hasPageBelow: The songs that go with it are right below, and so are the buttons.
    @ViewBuilder
    func endedOverlay(hasPageBelow: Bool) -> some View {
        let showCountdown = isAutoPlayEnabled && nextQueuedVideo != nil && !isAutoplayCancelled && autoplayCountdown > 0
        let relatedVideos = playerState?.currentVideo?.relatedVideos

        Color.black.opacity(0.4)

        if showCountdown, let nextVideo = nextQueuedVideo {
            // Autoplay countdown UI
            autoplayCountdownOverlay(nextVideo: nextVideo)
        } else if hasPageBelow {
            PlayerOverlayButton(icon: "arrow.counterclockwise", action: restartPlayback)
                .accessibilityLabel("Play again")
        } else if let videos = relatedVideos, !videos.isEmpty {
            // Show recommended videos carousel with replay/close buttons
            recommendedVideosOverlay(videos: videos)
        } else if nextQueuedVideo == nil && isQueueEnabled && hasQueueItems == false {
            // End of queue - show message and replay button
            endOfQueueOverlay
        } else {
            // No autoplay or cancelled - show replay button and close button
            replayWithCloseButtons
        }
    }
}
