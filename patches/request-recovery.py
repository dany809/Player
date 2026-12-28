#!/usr/bin/env python3
"""Recover transient playback requests without increasing normal startup time."""
from pathlib import Path
p=Path("Player-Yattee/Yattee/Services/Player/PlayerService.swift")
s=p.read_text()
old="""        // Race the proxy-detection HEAD against the video API call so the
        // verdict is (usually) ready by the time streams come back. Cheap
        // when there's nothing to do — it returns immediately if the
        // verdict is already cached, or if no prior CDN sample exists.
        async let _: Void = InvidiousAPI.prewarmProxyDetection(for: instance)

        // Fetch full video details, streams, captions, and storyboards in a single API call
        // (for Invidious, this is a single request; for other backends, calls are made in parallel)
        let result = try await contentService.videoWithStreamsAndCaptionsAndStoryboards(id: video.id.videoID, instance: instance)

        // Store original (unproxied) streams so we can re-apply proxy when settings change
        self.originalStreams = result.streams

        // Apply proxy URL rewriting for instances that support it
        let streams = await InvidiousAPI.proxyStreamsIfNeeded(result.streams, instance: instance)

        return (result.video, streams, result.captions, result.storyboards)"""
new="""        // Only try sources the listener already configured and enabled.
        // A slow or unavailable primary must not trigger a cascade of requests.
        var selectedInstance = instance
        let result: (video: Video, streams: [Stream], captions: [Caption], storyboards: [Storyboard])
        let started = Date()
        do {
            result = try await requestPlaybackDetails(video: video, instance: instance)
        } catch let error as APIError {
            try Task.checkCancellation()
            switch error {
            case .timeout, .connectionFailed, .noConnection:
                break
            case .httpError(let status, _) where [502, 503, 504].contains(status):
                break
            default:
                throw error
            }
            // Never retry authentication, rate limits, or unavailable videos.
            let alternative: Instance?
            if case .global(let provider) = video.id.source, provider == ContentSource.youtubeProvider {
                alternative = instancesManager?.instances.first {
                    $0.isEnabled && $0.isYouTubeInstance && $0.id != instance.id && $0.url != instance.url
                }
            } else {
                alternative = nil
            }
            if let alternative {
                selectedInstance = alternative
                LoggingService.shared.logPlayer("Primary stream request failed; trying configured backup")
                result = try await requestPlaybackDetails(video: video, instance: alternative)
            } else if Date().timeIntervalSince(started) < 3 {
                // One retry for an immediate transient failure, never double the
                // 30-second wait of an already timed-out request.
                try await Task.sleep(for: .milliseconds(350))
                try Task.checkCancellation()
                result = try await requestPlaybackDetails(video: video, instance: instance)
            } else {
                throw error
            }
        }
        try Task.checkCancellation()
        self.originalStreams = result.streams
        let streams = await InvidiousAPI.proxyStreamsIfNeeded(result.streams, instance: selectedInstance)
        return (result.video, streams, result.captions, result.storyboards)
    }

    private func requestPlaybackDetails(video: Video, instance: Instance) async throws -> (video: Video, streams: [Stream], captions: [Caption], storyboards: [Storyboard]) {
        async let _: Void = InvidiousAPI.prewarmProxyDetection(for: instance)
        let started = Date()
        do {
            let result = try await contentService.videoWithStreamsAndCaptionsAndStoryboards(id: video.id.videoID, instance: instance)
            try Task.checkCancellation()
            LoggingService.shared.logPlayer("Playback details received in \\(String(format: "%.2f", Date().timeIntervalSince(started)))s")
            return result
        } catch {
            LoggingService.shared.logPlayerError("Playback details request failed", error: error)
            throw error
        }"""
assert s.count(old)==1, "Unexpected playback service base"
p.write_text(s.replace(old,new))
print("Playback request recovery patch applied.")
