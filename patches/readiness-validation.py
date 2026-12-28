#!/usr/bin/env python3
"""Player 4.8 validation: readiness-aware scheduling, queue and generation fixes.
Do not publish a release from the validation branch."""
from pathlib import Path
import re
root=Path("Player-Yattee/Yattee")
def edit(path,old,new,count=1):
    p=root/path
    s=p.read_text()
    assert s.count(old)==count, f"{path}: expected {count}, found {s.count(old)}: {old[:110]}"
    p.write_text(s.replace(old,new))

# Keep the pinned library's availability and access checks intact. Cache the
# candidates and their independent deadlines, not a batch held until the latest.
f=root/"Services/Player/LocalYouTubeKit.swift"
s=f.read_text()
tail=s[s.index("    private static func videoCodecName"):]

f.write_text(r'''#if os(iOS)
import Foundation
@preconcurrency import YouTubeKit

@MainActor
enum LocalYouTubeKit {
    private struct Candidate {
        let stream: Stream
        let availableAt: Date
        let expiresAt: Date
    }
    private struct Lookup {
        let token: UUID
        let task: Task<[Candidate], Error>
    }
    private static var cache: [String: [Candidate]] = [:]
    private static var cacheOrder: [String] = []
    private static var inFlight: [String: Lookup] = [:]
    private static var searchWarmup: Task<Void, Never>?

    private static func cached(_ id: String, now: Date = Date()) -> [Candidate] {
        let items = (cache[id] ?? []).filter { $0.expiresAt > now }
        if items.isEmpty {
            cache.removeValue(forKey: id)
            cacheOrder.removeAll { $0 == id }
        } else {
            cache[id] = items
        }
        return items
    }

    private static func remember(_ id: String, _ candidates: [Candidate]) {
        cache[id] = candidates
        cacheOrder.removeAll { $0 == id }
        cacheOrder.append(id)
        while cacheOrder.count > 24 {
            cache.removeValue(forKey: cacheOrder.removeFirst())
        }
    }

    static func invalidate(videoID: String) {
        cache.removeValue(forKey: videoID)
        cacheOrder.removeAll { $0 == videoID }
        inFlight.removeValue(forKey: videoID)?.task.cancel()
    }

    // Resolve metadata without waiting for the provider's availability time.
    // In-flight work is shared by a foreground tap and a matching preload.
    private static func candidates(videoID: String, foreground: Bool) async throws -> [Candidate] {
        try Task.checkCancellation()
        let saved = cached(videoID)
        if !saved.isEmpty {
            LoggingService.shared.logPlayer("Local lookup: candidate cache hit")
            return saved
        }
        if foreground {
            for id in Array(inFlight.keys) where id != videoID {
                inFlight.removeValue(forKey: id)?.task.cancel()
            }
        } else if inFlight[videoID] == nil && !inFlight.isEmpty {
            throw CancellationError()
        }
        let lookup: Lookup
        if let pending = inFlight[videoID] {
            lookup = pending
            LoggingService.shared.logPlayer("Local lookup: joined pending preload")
        } else {
            let token = UUID()
            lookup = Lookup(token: token, task: Task { @MainActor in
                try await fetchCandidates(videoID: videoID)
            })
            inFlight[videoID] = lookup
        }
        do {
            let items = try await lookup.task.value
            if inFlight[videoID]?.token == lookup.token {
                inFlight.removeValue(forKey: videoID)
                remember(videoID, items)
            }
            try Task.checkCancellation()
            return items
        } catch {
            if inFlight[videoID]?.token == lookup.token {
                inFlight.removeValue(forKey: videoID)
            }
            throw error
        }
    }

    static func resolve(videoID: String, foreground: Bool = false,
                        canPlay: ([Stream]) -> Bool = { !$0.isEmpty }) async throws -> [Stream] {
        let items = try await candidates(videoID: videoID, foreground: foreground)
        let now = Date()
        if !foreground {
            // Preparation completes once metadata is cached. No media request
            // is made by the preloader, including for unavailable candidates.
            return items.filter { $0.availableAt <= now && $0.expiresAt > now }.map(\.stream)
        }
        guard let plan = PlayerReadiness.earliest(
            items, now: now, availableAt: { $0.availableAt }, expiresAt: { $0.expiresAt },
            playable: { canPlay($0.map(\.stream)) }
        ) else {
            throw APIError.noStreams
        }
        let wait = max(0, plan.time.timeIntervalSinceNow)
        if wait > 0 {
            let start = Date()
            try await Task.sleep(for: .seconds(wait))
            LoggingService.shared.logPlayer("Local lookup: selected availability wait \(String(format: "%.2f", Date().timeIntervalSince(start)))s")
        }
        try Task.checkCancellation()
        let actual = Date()
        let ready = items.filter { $0.availableAt <= actual && $0.expiresAt > actual }.map(\.stream)
        guard canPlay(ready) else { throw APIError.noStreams }
        LoggingService.shared.logPlayer("Local lookup: \(ready.count) ready candidates out of \(items.count)")
        return ready
    }

    static func warm(_ videos: [Video], limit: Int) async {
        var seen = Set<String>()
        var count = 0
        for video in videos {
            guard !Task.isCancelled, count < limit else { return }
            guard case .global(let provider) = video.id.source,
                  provider == ContentSource.youtubeProvider,
                  !video.isLive, !video.isUpcoming,
                  seen.insert(video.id.videoID).inserted else { continue }
            count += 1
            let id = video.id.videoID
            if !cached(id).isEmpty { continue }
            if let pending = inFlight.values.first, inFlight[id] == nil {
                _ = try? await pending.task.value
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard !Task.isCancelled else { return }
            if inFlight[id] == nil && !inFlight.isEmpty { return }
            let start = Date()
            do {
                let items = try await candidates(videoID: id, foreground: false)
                try Task.checkCancellation()
                LoggingService.shared.logPlayer("Preload: metadata ready for \(items.count) candidates in \(String(format: "%.2f", Date().timeIntervalSince(start)))s")
            } catch {
                if Task.isCancelled { return }
            }
        }
    }

    static func cancelSearchWarmup() {
        searchWarmup?.cancel()
        searchWarmup = nil
    }

    static func warmSearchResults(_ videos: [Video]) {
        cancelSearchWarmup()
        searchWarmup = Task { @MainActor in await warm(videos, limit: 3) }
    }

    private static func expiry(_ url: URL, now: Date) -> Date {
        if let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "expire" })?.value,
           let value = Double(raw), value.isFinite {
            return min(now.addingTimeInterval(900), Date(timeIntervalSince1970: value).addingTimeInterval(-90))
        }
        return now.addingTimeInterval(180)
    }

    private static func fetchCandidates(videoID: String) async throws -> [Candidate] {
        let lookupStart = Date()
        let source = YouTube(videoID: videoID, methods: [.local])
        defer {
            for (stage, elapsed) in source.performanceTimings.sorted(by: { $0.key < $1.key }) {
                LoggingService.shared.logPlayer("Kit stage: \(stage) \(String(format: "%.2f", elapsed))s")
            }
        }
        let results = try await source.streams
        LoggingService.shared.logPlayer("Local lookup: library network and extraction \(String(format: "%.2f", Date().timeIntervalSince(lookupStart)))s")
        try Task.checkCancellation()
        let now = Date()
        let items: [Candidate] = results.compactMap { item in
            guard (item.includesAudioTrack || item.includesVideoTrack),
                  ["mp4", "m4a", "webm"].contains(item.fileExtension.rawValue) else { return nil }
            let expires = expiry(item.url, now: now)
            guard expires > max(now, item.availableAt) else { return nil }
            let resolution = item.videoResolution.map { StreamResolution(width: $0 * 16 / 9, height: $0) }
            let stream = Stream(
                url: item.url, resolution: resolution, format: item.fileExtension.rawValue,
                videoCodec: videoCodecName(item.videoCodec), audioCodec: audioCodecName(item.audioCodec),
                bitrate: item.bitrate ?? item.averageBitrate,
                isAudioOnly: item.includesAudioTrack && !item.includesVideoTrack
            )
            return Candidate(stream: stream, availableAt: item.availableAt, expiresAt: expires)
        }
        guard !items.isEmpty else { throw APIError.noStreams }
        try Task.checkCancellation()
        return items
    }

'''+tail)

svc="Services/Player/PlayerService.swift"
edit(svc,"""                let streams = try await LocalYouTubeKit.resolve(videoID: video.id.videoID, foreground: true)""","""                let streams = try await LocalYouTubeKit.resolve(videoID: video.id.videoID, foreground: true) { candidates in
                    self.selectStreamAndBackend(from: candidates).stream != nil
                }""")
# Do not pause on an invalid next action.
edit(svc,"""    func playNext() async {
        if let mpv = currentBackend as? MPVBackend {""","""    func playNext() async {
        guard state.queueMode == .repeatOne || !state.queue.isEmpty
                || (state.queueMode == .repeatAll && !state.history.isEmpty) else { return }
        if let mpv = currentBackend as? MPVBackend {""")
# A cancelled task for the same song must never clear the new task's loading gate.
edit(svc,"""            if loadingVideoID == video.id { loadingVideoID = nil }""","""            if startupGeneration == playbackGeneration, loadingVideoID == video.id { loadingVideoID = nil }""")
edit(svc,"""            guard loadingVideoID == video.id else {""","""            guard startupGeneration == playbackGeneration, loadingVideoID == video.id else {""")
# Backend is already reused. Measure actual progress as a better proxy for
# audible playback than issuing the play command, and correlate by generation.
edit(svc,"""    private let nowPlayingService = NowPlayingService()""","""    private let nowPlayingService = NowPlayingService()
    private var firstAdvanceProbe: (generation: Int, started: Date, initial: TimeInterval)?""")
edit(svc,"""            backend.play()
            LoggingService.shared.logPlayer("Startup: play command after""","""            firstAdvanceProbe = (startupGeneration, startupStartedAt, seekTime)
            lastNowPlayingTimeBucket = nil
            backend.play()
            LoggingService.shared.logPlayer("Startup: play command after""")
edit(svc,"""        guard loadingVideoID == nil else { return }

        state.currentTime = time""",r'''        guard loadingVideoID == nil else { return }
        guard let currentBackend, currentBackend === backend else { return }
        if let probe = firstAdvanceProbe {
            if probe.generation != playbackGeneration {
                firstAdvanceProbe = nil
            } else if state.playbackState == .playing, time > probe.initial + 0.05 {
                firstAdvanceProbe = nil
                LoggingService.shared.logPlayer("Startup: first position advance generation \(probe.generation) after \(String(format: "%.2f", Date().timeIntervalSince(probe.started)))s")
            }
        }

        state.currentTime = time''')
edit(svc,"""    func backendDidFinishPlaying(_ backend: any PlayerBackend) {
        // Mark""","""    func backendDidFinishPlaying(_ backend: any PlayerBackend) {
        guard let currentBackend, currentBackend === backend,
              loadingVideoID == nil else { return }
        // Mark""")
# Queue insertion and append should both refresh the preload plan.
q="Services/Player/QueueManager.swift"
edit(q,"""        if currentQueueSource == nil || queueSource != nil {
            currentQueueSource = queueSource
        }

    }""","""        if currentQueueSource == nil || queueSource != nil {
            currentQueueSource = queueSource
        }
        refreshPreloadAfterQueueEdit()
    }""",2)
# Avoid possible unnecessary canonical-host redirect; preserve all parameters.
yt=root.parent/"Vendor/YouTubeKit/Sources/YouTubeKit/YouTube.swift"
s=yt.read_text()
old='https://youtube.com/watch?v='
assert s.count(old)==2
yt.write_text(s.replace(old,'https://www.youtube.com/watch?v='))
print("Player readiness-aware cache, generation guards, queue refresh, and startup progress probe applied.")
