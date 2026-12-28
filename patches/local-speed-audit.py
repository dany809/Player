#!/usr/bin/env python3
"""Local-only music experience; reuse in-flight lookups and instrument startup."""
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path,old,new,count=1):
    p=root/path
    s=p.read_text()
    n=s.count(old)
    assert n==count, f"{path}: {n} matches, expected {count}: {old[:100]}"
    p.write_text(s.replace(old,new))

f="Services/Player/LocalYouTubeKit.swift"
edit(f,"""        let date: Date
    }
    private static var cache: [String: Cached] = [:]""","""        let date: Date
        let expires: Date
    }
    private struct Lookup {
        let token: UUID
        let task: Task<[Stream], Error>
    }
    private static var cache: [String: Cached] = [:]
    private static var inFlight: [String: Lookup] = [:]""")
edit(f,"""    static func resolve(videoID: String) async throws -> [Stream] {
        if let cached = cache[videoID], Date().timeIntervalSince(cached.date) < 90 {
            return cached.streams
        }
        cache = cache.filter { Date().timeIntervalSince($0.value.date) < 90 }
        let source""",r'''    static func resolve(videoID: String, foreground: Bool = false) async throws -> [Stream] {
        try Task.checkCancellation()
        if foreground {
            // Keep the selected song's running preload; cancel unrelated work.
            for id in Array(inFlight.keys) where id != videoID {
                inFlight.removeValue(forKey: id)?.task.cancel()
            }
        } else if inFlight[videoID] == nil && !inFlight.isEmpty {
            // At most one speculative request. Never compete with the foreground.
            throw CancellationError()
        }
        if let cached = cache[videoID], cached.expires > Date() {
            LoggingService.shared.logPlayer("Local lookup: cache hit")
            return cached.streams
        }
        cache = cache.filter { $0.value.expires > Date() }
        let lookup: Lookup
        if let pending = inFlight[videoID] {
            lookup = pending
            LoggingService.shared.logPlayer("Local lookup: joined pending preload")
        } else {
            lookup = Lookup(token: UUID(), task: Task { @MainActor in
                try await resolveUncached(videoID: videoID)
            })
            inFlight[videoID] = lookup
        }
        do {
            let streams = try await lookup.task.value
            if inFlight[videoID]?.token == lookup.token { inFlight.removeValue(forKey: videoID) }
            try Task.checkCancellation()
            return streams
        } catch {
            if inFlight[videoID]?.token == lookup.token { inFlight.removeValue(forKey: videoID) }
            throw error
        }
    }

    private static func expiry(for streams: [Stream]) -> Date {
        let now = Date()
        let deadlines = streams.compactMap { stream -> Date? in
            guard let raw = URLComponents(url: stream.url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "expire" })?.value,
                  let seconds = Double(raw), seconds.isFinite else { return nil }
            return Date(timeIntervalSince1970: seconds).addingTimeInterval(-90)
        }
        // Keep prepared songs across a normal track length, but never reuse
        // expired URLs. Be conservative when the upstream expiry is unknown.
        let cap = now.addingTimeInterval(deadlines.count == streams.count ? 900 : 180)
        return min(deadlines.min() ?? cap, cap)
    }

    private static func resolveUncached(videoID: String) async throws -> [Stream] {
        let lookupStart = Date()
        let source''')
edit(f,"""        let results = try await source.streams
        try Task.checkCancellation()""",r'''        let results = try await source.streams
        LoggingService.shared.logPlayer("Local lookup: library network and extraction \(String(format: "%.2f", Date().timeIntervalSince(lookupStart)))s")
        try Task.checkCancellation()''')
edit(f,"""        if let latest = supported.max(by: { $0.availableAt < $1.availableAt }) {
            try await latest.waitUntilAvailable()
        }""",r'''        if let latest = supported.max(by: { $0.availableAt < $1.availableAt }) {
            let waitStart = Date()
            try await latest.waitUntilAvailable()
            LoggingService.shared.logPlayer("Local lookup: stream availability wait \(String(format: "%.2f", Date().timeIntervalSince(waitStart)))s")
        }''')
edit(f,"cache[videoID] = Cached(streams: resolved, date: Date())","cache[videoID] = Cached(streams: resolved, date: Date(), expires: expiry(for: resolved))")

service="Services/Player/PlayerService.swift"
edit(service,"let streams = try await LocalYouTubeKit.resolve(videoID: video.id.videoID)","let streams = try await LocalYouTubeKit.resolve(videoID: video.id.videoID, foreground: true)")
edit(service,"""                if LocalYouTubeKit.isAccessDenied(error) { throw error }
                LoggingService.shared.logPlayerError("YouTubeKit local lookup failed; trying existing source", error: error)""","""                LoggingService.shared.logPlayerError("Local playback lookup failed", error: error)
                throw error""")
# Do not use old server settings for live/upcoming YouTube items, either.
edit(service,"""        #endif

        guard let instance = try await findInstance(for: video) else {
            throw APIError.noInstance
        }

        // For extracted videos""","""        if case .global(let provider) = video.id.source,
           provider == ContentSource.youtubeProvider {
            throw APIError.notSupported
        }
        #endif

        guard let instance = try await findInstance(for: video) else {
            throw APIError.noInstance
        }

        // For extracted videos""")
# A combined stream avoids two concurrent demuxer opens on automatic quality.
# Explicit quality and audio-only preferences remain respected.
edit(service,"""        // Try to find the best video-only stream + audio (for MPV which supports all formats)""","""        #if os(iOS)
        if userPreferredQuality == .auto, !isLiveStream,
           let combined = muxedStreams.filter({
               $0.isMuxed && $0.format.lowercased() == "mp4"
                   && ($0.resolution?.height ?? 0) > 0
                   && ($0.resolution?.height ?? 0) <= min(maxResolution?.height ?? 720, 720)
           }).max(by: { ($0.resolution?.height ?? 0) < ($1.resolution?.height ?? 0) }) {
            return (combined, nil)
        }
        #endif

        // Try to find the best video-only stream + audio (for MPV which supports all formats)""")
edit(service,"""            try await backend.load(stream: selectedStream, audioStream: selectedAudioStream, autoplay: false, useEDL: useEDL)""",r'''            let backendLoadStartedAt = Date()
            try await backend.load(stream: selectedStream, audioStream: selectedAudioStream, autoplay: false, useEDL: useEDL)
            LoggingService.shared.logPlayer("Startup: native backend load \(String(format: "%.2f", Date().timeIntervalSince(backendLoadStartedAt)))s")''')
edit(service,"""            backend.play()

            // Update Handoff""",r'''            backend.play()
            LoggingService.shared.logPlayer("Startup: play command after \(String(format: "%.2f", Date().timeIntervalSince(startupStartedAt)))s")

            // Update Handoff''')
# Suppress optional competing SponsorBlock/dislike requests on the iOS music path.
edit(service,"""        if stream == nil, case .global = video.id.source, settingsManager?.sponsorBlockEnabled == true {""","""        #if !os(iOS)
        if stream == nil, case .global = video.id.source, settingsManager?.sponsorBlockEnabled == true {""")
edit(service,"""                await fetchSponsorBlockSegments(for: video.id.videoID, generation: startupGeneration)
            }
        }

        do {""","""                await fetchSponsorBlockSegments(for: video.id.videoID, generation: startupGeneration)
            }
        }
        #endif

        do {""")
edit(service,"""            if stream == nil, case .global = video.id.source {
                Task { [weak self] in
                    guard let self, self.playbackGeneration == startupGeneration else { return }
                    await self.fetchReturnYouTubeDislikeCounts(for: video.id.videoID)
                }
            }""","""            #if !os(iOS)
            if stream == nil, case .global = video.id.source {
                Task { [weak self] in
                    guard let self, self.playbackGeneration == startupGeneration else { return }
                    await self.fetchReturnYouTubeDislikeCounts(for: video.id.videoID)
                }
            }
            #endif""")
mpv="Services/Player/MPVBackend.swift"
edit(mpv,"""    private let retryDelays: [TimeInterval] = [1, 3, 5]  // Delays between attempts (3 delays = 4 attempts)
    private let loadTimeouts: [TimeInterval] = [3, 3, 10, 10]  // Timeout per attempt""","""    #if os(iOS)
    // Avoid 35 seconds of repeated opens of the same failed URL.
    private let retryDelays: [TimeInterval] = [0.25]
    private let loadTimeouts: [TimeInterval] = [5, 5]
    #else
    private let retryDelays: [TimeInterval] = [1, 3, 5]
    private let loadTimeouts: [TimeInterval] = [3, 3, 10, 10]
    #endif""")

# The internal synthetic catalog instance remains for existing model compatibility.
# No saved remote source is selectable by the iPhone music search.
sv="Views/Search/SearchView.swift"
edit(sv,"selectedSearchInstance ?? PlayerDirectCatalog.source","PlayerDirectCatalog.source")
edit(sv,"[PlayerDirectCatalog.source] + (appEnvironment?.instancesManager.enabledInstances ?? [])","[PlayerDirectCatalog.source]")
# Remove the iOS source picker rather than merely disabling it.
edit(sv,"""                        // Instance picker at top when multiple instances available
                        instancePickerView""","""                        #if !os(iOS)
                        instancePickerView
                        #endif""")
p=root/"Views/Settings/SettingsView.swift"
s=p.read_text()
a=s.index('                    Section("Connections") {',s.index("private var iOSSettings"))
b=s.index('                    Section("More preferences") {',a)
s=s[:a]+s[b:]
p.write_text(s)
edit("Core/Settings/SettingsManager+Home.swift","""        return tabBarItemOrder
            .filter { visibility[$0] ?? false }""","""        return tabBarItemOrder
            #if os(iOS)
            .filter { $0 != .sources }
            #endif
            .filter { visibility[$0] ?? false }""")
edit("Core/Settings/SettingsManager+Home.swift","""        return sidebarMainItemOrder
            .filter { $0.isAvailableOnCurrentPlatform }""","""        return sidebarMainItemOrder
            #if os(iOS)
            .filter { $0 != .sources }
            #endif
            .filter { $0.isAvailableOnCurrentPlatform }""")
edit("Core/Settings/SettingsManager+Home.swift","""            if let cached = _sidebarSourcesEnabled { return cached }
            return bool(for: .sidebarSourcesEnabled, default: true)""","""            #if os(iOS)
            return false
            #else
            if let cached = _sidebarSourcesEnabled { return cached }
            return bool(for: .sidebarSourcesEnabled, default: true)
            #endif""")
edit("Views/Settings/TabBarSettingsView.swift","""        settingsManager?.tabBarItemOrder ?? TabBarItem.allCases""","""        #if os(iOS)
        (settingsManager?.tabBarItemOrder ?? TabBarItem.allCases).filter { $0 != .sources }
        #else
        settingsManager?.tabBarItemOrder ?? TabBarItem.allCases
        #endif""")
edit("Views/Settings/SidebarSettingsView.swift","""            mainNavigationSection
            sourcesSection
            channelsSection""","""            mainNavigationSection
            #if !os(iOS)
            sourcesSection
            #endif
            channelsSection""")
edit("Views/Settings/SidebarSettingsView.swift","""        mainItemOrder = settings.sidebarMainItemOrder""","""        #if os(iOS)
        mainItemOrder = settings.sidebarMainItemOrder.filter { $0 != .sources }
        #else
        mainItemOrder = settings.sidebarMainItemOrder
        #endif""")
# Home recommendations always use the direct catalog, even on upgrades from
# an installation that still has a saved server.
p=root/"Views/Home/HomeView.swift"
s=p.read_text()
a=s.index("        if env.instancesManager.instance(for: seed) == nil {",s.index("private func loadRecommendations()"))
b=s.index("\n    }\n    #endif",a)
s=s[:a]+"""        let library = recentBookmarks.map { $0.toVideo() } + recentHistory.map { $0.toVideo() }
        let key = recommendationTaskKey
        suggestionsLoading = true
        defer { if recommendationTaskKey == key { suggestionsLoading = false } }
        let items = await PlayerDirectCatalog.recommendations(seed: seed, library: library)
        guard !Task.isCancelled, recommendationTaskKey == key else { return }
        suggestedSeedID = seed.id
        suggestedSongs = items"""+s[b:]
p.write_text(s)
# Do not attempt optional branding requests for direct catalog results.
edit("ViewModels/SearchViewModel.swift","""                prefetchBranding(for: result.videos)""","""                #if os(iOS)
                if instance.id != PlayerDirectCatalog.source.id {
                    prefetchBranding(for: result.videos)
                }
                #else
                prefetchBranding(for: result.videos)
                #endif""")
print("Local-only navigation, shared lookup cache, combined automatic stream, retry limits and startup diagnostics applied.")
