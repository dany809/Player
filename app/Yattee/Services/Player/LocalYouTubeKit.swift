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
    /// Mobile data, a hotspot or Low Data Mode: fewer songs are looked up ahead.
    static var isMetered = false
    /// Video mode is on.
    static var wantsPicture = false
    /// Called when all addresses have become useless.
    static var onForgotten: (() -> Void)?

    /// What to ask YouTube for. A song under its cover has no picture of its
    /// own, so in Video mode its music video plays, when there is one.
    static func source(of video: Video) async -> String {
        guard wantsPicture, video.isArtTrack else { return video.id.videoID }
        return await PlayerMusic.pictureID(of: video) ?? video.id.videoID
    }

    /// Whether a song was looked up already.
    static func knows(_ video: Video) async -> Bool { await !cached(source(of: video)).isEmpty }

    /// Whether YouTube will serve a picture, but not yet.
    static func isPictureComing(for video: Video) async -> Bool {
        await cached(source(of: video)).contains { !$0.stream.isAudioOnly && $0.availableAt > Date() }
    }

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

    static func invalidate(_ video: Video) async {
        for videoID in Set([video.id.videoID, await source(of: video)]) {
            cache.removeValue(forKey: videoID)
            cacheOrder.removeAll { $0 == videoID }
            inFlight.removeValue(forKey: videoID)?.task.cancel()
        }
    }

    /// YouTube ties a stream's address to the connection it was asked from, so
    /// they are of no use after a change between Wi-Fi and mobile data.
    static func forgetAddresses() {
        onForgotten?()
        guard !cache.isEmpty else { return }
        cache.removeAll()
        cacheOrder.removeAll()
        LoggingService.shared.logPlayer("Local lookup: the connection changed, looking songs up again")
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
            let task: Task<[Candidate], Error>
            // Asks at once, before the player page is built.
            if foreground, #available(iOS 26.0, *) {
                task = Task.immediate { @MainActor in try await fetchCandidates(videoID: videoID) }
            } else {
                task = Task { @MainActor in try await fetchCandidates(videoID: videoID) }
            }
            lookup = Lookup(token: token, task: task)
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

    /// - Parameter prefers: A better set, such as one with a picture. It may
    ///   hold up the start for a moment, because changing streams later is audible.
    static func resolve(videoID: String, foreground: Bool = false,
                        canPlay: ([Stream]) -> Bool = { !$0.isEmpty },
                        prefers: (([Stream]) -> Bool)? = nil) async throws -> [Stream] {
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
        var start = plan.time
        if let prefers, let better = PlayerReadiness.earliest(
            items, now: now, availableAt: { $0.availableAt }, expiresAt: { $0.expiresAt },
            playable: { set in
                let streams = set.map(\.stream)
                return canPlay(streams) && prefers(streams)
            }
        ), better.time.timeIntervalSinceNow <= 1.5 {
            start = better.time
        }
        let wait = max(0, start.timeIntervalSinceNow)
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
            let id = await source(of: video)
            guard !Task.isCancelled else { return }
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

    /// Has songs ready that one is likely to tap: what a page shows first.
    static func prepare(_ videos: [Video], using environment: AppEnvironment?) async {
        guard let environment, !environment.settingsManager.incognitoModeEnabled,
              environment.connectivityMonitor.isOnline, !environment.connectivityMonitor.isConstrained,
              environment.playerService.state.playbackState != .loading else { return }
        wantsPicture = !environment.settingsManager.audioOnlyModeEnabled
        await warm(videos, limit: isMetered ? 2 : 5)
    }

    static func cancelSearchWarmup() {
        searchWarmup?.cancel()
        searchWarmup = nil
    }

    static func warmSearchResults(_ videos: [Video]) {
        cancelSearchWarmup()
        searchWarmup = Task { @MainActor in await warm(videos, limit: isMetered ? 3 : 6) }
    }

    private static func expiry(_ url: URL, now: Date) -> Date {
        if let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "expire" })?.value,
           let value = Double(raw), value.isFinite {
            return min(now.addingTimeInterval(2700), Date(timeIntervalSince1970: value).addingTimeInterval(-90))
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

    private static func videoCodecName(_ codec: YouTubeKit.VideoCodec?) -> String? {
        guard let codec else { return nil }
        switch codec {
        case .mp4v: return "mp4v"
        case .av1: return "av01"
        case .avc1: return "avc1"
        case .vp9: return "vp9"
        case .unknown(let name): return name
        }
    }

    private static func audioCodecName(_ codec: YouTubeKit.AudioCodec?) -> String? {
        guard let codec else { return nil }
        switch codec {
        case .mp4a: return "mp4a"
        case .opus: return "opus"
        case .ec3: return "ec-3"
        case .ac3: return "ac-3"
        case .unknown(let name): return name
        }
    }

    static func isAccessDenied(_ error: Error) -> Bool {
        if let e = error as? YouTubeKitError {
            switch e {
            case .videoUnavailable, .videoAgeRestricted, .videoPrivate, .membersOnly, .videoRegionBlocked, .recordingUnavailable:
                return true
            default:
                return false
            }
        }
        return false
    }
}
