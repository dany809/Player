#!/usr/bin/env python3
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path,old,new,count=1):
    p=root/path
    s=p.read_text()
    assert s.count(old)==count, f"{path}: {s.count(old)} matches, expected {count}: {old[:100]}"
    p.write_text(s.replace(old,new))

# Keep a short-lived cache of locally resolved URLs. Never save URLs to disk.
f="Services/Player/LocalYouTubeKit.swift"
edit(f,"enum LocalYouTubeKit {","""@MainActor
enum LocalYouTubeKit {
    private struct Cached {
        let streams: [Stream]
        let date: Date
    }
    private static var cache: [String: Cached] = [:]""")
edit(f,"""        let source = YouTube(videoID: videoID, methods: [.local])""","""        if let cached = cache[videoID], Date().timeIntervalSince(cached.date) < 90 {
            return cached.streams
        }
        cache = cache.filter { Date().timeIntervalSince($0.value.date) < 90 }
        let source = YouTube(videoID: videoID, methods: [.local])""")
edit(f,"        return supported.map { item in","        let resolved = supported.map { item in")
edit(f,"""        }
    }

    private static func videoCodecName""","""        }
        if cache.count >= 12, let oldest = cache.min(by: { $0.value.date < $1.value.date }) {
            cache.removeValue(forKey: oldest.key)
        }
        cache[videoID] = Cached(streams: resolved, date: Date())
        return resolved
    }

    private static func videoCodecName""")
# Silence old audio while preserving the user's volume/mute setting.
mpv="Services/Player/MPVBackend.swift"
edit(mpv,"    var volume: Float {","""    private var trackTransitionMuted = false

    func silenceForTrackChange() {
        trackTransitionMuted = true
        mpvClient?.setVolume(Double(_volume * 100), muted: true)
        mpvClient?.pause()
        isPlaying = false
    }

    var volume: Float {""")
edit(mpv,"mpvClient?.setVolume(Double(newValue * 100), muted: _isMuted)","mpvClient?.setVolume(Double(newValue * 100), muted: _isMuted || trackTransitionMuted)")
edit(mpv,"mpvClient?.setVolume(Double(_volume * 100), muted: newValue)","mpvClient?.setVolume(Double(_volume * 100), muted: newValue || trackTransitionMuted)")
edit(mpv,"""        mpvClient?.play()
        isPlaying = true
        delegate?.backend(self, didChangeState: .playing)""","""        trackTransitionMuted = false
        mpvClient?.setVolume(Double(_volume * 100), muted: _isMuted)
        mpvClient?.play()
        isPlaying = true
        delegate?.backend(self, didChangeState: .playing)""")
service="Services/Player/PlayerService.swift"
edit(service,"""        // Cancel any previous play task before starting a new one
        currentPlayTask?.cancel()""","""        // Stop hearing the old track immediately, before any new network request.
        if let mpv = currentBackend as? MPVBackend {
            mpv.silenceForTrackChange()
        } else {
            currentBackend?.pause()
        }
        saveProgressAndSync()
        // Cancel any previous play task before starting a new one
        currentPlayTask?.cancel()""",2)
for method in ("playNext", "playPrevious"):
    edit(service,f"""    func {method}() async {{
        // Pause""",f"""    func {method}() async {{
        if let mpv = currentBackend as? MPVBackend {{
            mpv.silenceForTrackChange()
        }}
        currentPlayTask?.cancel()
        // Pause""")
# Avoid extra cache wait on iPhone; MPV still owns network buffering.
edit(service,"""                let remaining = 2.0 - Date().timeIntervalSince(startupStartedAt)
                if bufferTime <= 1 {
                    if remaining > 0.15 {
                        _ = await mpvBackend.waitForBuffer(minimumBuffer: min(bufferTime, 0.5), timeout: min(0.5, remaining))
                    }
                } else {
                    _ = await mpvBackend.waitForBuffer(minimumBuffer: bufferTime, timeout: 5)
                }""","""                // Playback can start as soon as the backend is ready.
                // MPV continues its own cache handling while playing.
                _ = bufferTime""")
# Use the on-device resolver for queue prefetch, even with no configured server.
queue="Services/Player/QueueManager.swift"
edit(queue,"""            try? await Task.sleep(for: .seconds(3))""","""            try? await Task.sleep(for: .milliseconds(800))""")
edit(queue,"""    private func performStreamPreload(for item: QueuedVideo, at index: Int) async {
        guard let instance""","""    private func performStreamPreload(for item: QueuedVideo, at index: Int) async {
        #if os(iOS)
        if case .global(let provider) = item.video.id.source,
           provider == ContentSource.youtubeProvider,
           !item.video.isLive, !item.video.isUpcoming {
            // Warm the short-lived resolver cache. Don't retain expiring stream
            // URLs in queue items, and don't invoke the slow server on failure.
            _ = try? await LocalYouTubeKit.resolve(videoID: item.video.id.videoID)
            return
        }
        #endif
        guard let instance""")
# Local discovery does not need an Oracle instance. The official catalog API
# key stays on this device. Without a key, use saved tracks and pasted links.
(root/"Services/API/PlayerDirectCatalog.swift").write_text(r'''#if os(iOS)
import Foundation
import Security

@MainActor
enum PlayerDirectCatalog {
    static let source = Instance(
        id: UUID(uuidString: "A03C0000-0000-4000-8000-000000000001")!,
        type: .invidious, url: URL(string: "https://www.youtube.com")!,
        name: "On-device search"
    )
    private static let credentials = KeychainCredentialStore(service: "com.player.catalog")
    static var hasKey: Bool { !(credentials.value(forKey: "api-key") ?? "").isEmpty }
    static func saveKey(_ value: String) -> Bool {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            let status = credentials.delete(key: "api-key")
            return status == errSecSuccess || status == errSecItemNotFound
        }
        return credentials.set(key, forKey: "api-key", synchronizable: false) == errSecSuccess
    }
    enum CatalogError: LocalizedError {
        case keyNeeded, rejected, quota, unavailable
        var errorDescription: String? {
            switch self {
            case .keyNeeded: return "Add a YouTube Data API key using the key button, or paste a YouTube link."
            case .rejected: return "YouTube search rejected the request. Check your API key and restrictions."
            case .quota: return "YouTube search quota reached. Saved songs and links still work."
            case .unavailable: return "Search is unavailable. Try again or paste a YouTube link."
            }
        }
    }
    private struct Response: Decodable {
        let items: [Item]
        struct Item: Decodable {
            let id: ID
            let snippet: Snippet
        }
        struct ID: Decodable { let videoId: String? }
        struct Snippet: Decodable {
            let title: String
            let description: String?
            let channelId: String
            let channelTitle: String
            let liveBroadcastContent: String?
            let thumbnails: [String: Image]?
        }
        struct Image: Decodable { let url: URL; let width: Int?; let height: Int? }
    }
    private struct Entry { let videos: [Video]; let date: Date }
    private static var cache: [String: Entry] = [:]

    static func videoID(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var id: String?
        if let url = URLComponents(string: trimmed), let host = url.host?.lowercased() {
            if host == "youtu.be" {
                id = url.path.split(separator: "/").first.map(String.init)
            } else if ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"].contains(host) {
                id = url.queryItems?.first { $0.name == "v" }?.value
                if id == nil, let first = url.path.split(separator: "/").first,
                   ["shorts", "embed", "live"].contains(first) {
                    id = url.path.split(separator: "/").dropFirst().first.map(String.init)
                }
            }
        } else { id = trimmed }
        guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return id
    }

    static func search(_ query: String, library: [Video] = []) async throws -> [Video] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = videoID(from: term) {
            return [library.first { $0.id.videoID == id } ?? Video.metadataPlaceholder(for: id)]
        }
        let local = library.filter {
            $0.title.localizedCaseInsensitiveContains(term) || $0.author.name.localizedCaseInsensitiveContains(term)
        }
        guard let key = credentials.value(forKey: "api-key"), !key.isEmpty else {
            if !local.isEmpty { return unique(local) }
            throw CatalogError.keyNeeded
        }
        let cacheKey = term.lowercased()
        if let cached = cache[cacheKey], Date().timeIntervalSince(cached.date) < 600 {
            return unique(cached.videos + local)
        }
        var url = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
        url.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "videoCategoryId", value: "10"),
            URLQueryItem(name: "maxResults", value: "25"),
            URLQueryItem(name: "q", value: term),
            URLQueryItem(name: "key", value: key)
        ]
        var request = URLRequest(url: url.url!)
        request.timeoutInterval = 10
        request.setValue(Bundle.main.bundleIdentifier ?? "Player", forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch {
            try Task.checkCancellation()
            if !local.isEmpty { return unique(local) }
            throw CatalogError.unavailable
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw CatalogError.unavailable }
        guard http.statusCode == 200 else {
            if !local.isEmpty { return unique(local) }
            if http.statusCode == 429 { throw CatalogError.quota }
            if http.statusCode == 403 && String(decoding: data, as: UTF8.self).contains("quotaExceeded") {
                throw CatalogError.quota
            }
            throw CatalogError.rejected
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let videos = decoded.items.compactMap { item -> Video? in
            guard let id = item.id.videoId else { return nil }
            let s = item.snippet
            let thumbnails = (s.thumbnails ?? [:]).map { name, image in
                Thumbnail(url: image.url, quality: Thumbnail.Quality(rawValue: name) ?? .default,
                          width: image.width, height: image.height)
            }
            return Video(id: .global(id), title: s.title, description: s.description,
                         author: Author(id: s.channelId, name: s.channelTitle),
                         duration: 0, publishedAt: nil, publishedText: nil,
                         viewCount: nil, likeCount: nil, thumbnails: thumbnails,
                         isLive: s.liveBroadcastContent == "live",
                         isUpcoming: s.liveBroadcastContent == "upcoming", scheduledStartTime: nil)
        }
        if cache.count >= 40, let oldest = cache.min(by: { $0.value.date < $1.value.date }) {
            cache.removeValue(forKey: oldest.key)
        }
        cache[cacheKey] = Entry(videos: videos, date: Date())
        return unique(videos + local)
    }

    static func unique(_ videos: [Video]) -> [Video] {
        var seen = Set<VideoID>()
        return videos.filter { seen.insert($0.id).inserted }
    }

    static func recommendations(seed: Video, library: [Video]) async -> [Video] {
        let artist = seed.author.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = library.filter { $0.id != seed.id && $0.author.name == seed.author.name }
        guard !artist.isEmpty, hasKey else { return Array(unique(local).prefix(12)) }
        let found = (try? await search(artist, library: local)) ?? local
        return Array(unique(found).filter { $0.id != seed.id }.prefix(12))
    }

    static func withRelated(_ video: Video, _ related: [Video]) -> Video {
        Video(id: video.id, title: video.title, description: video.description, author: video.author,
              duration: video.duration, publishedAt: video.publishedAt, publishedText: video.publishedText,
              viewCount: video.viewCount, likeCount: video.likeCount, thumbnails: video.thumbnails,
              isLive: video.isLive, isUpcoming: video.isUpcoming, scheduledStartTime: video.scheduledStartTime,
              relatedVideos: related, isShort: video.isShort)
    }
}
#endif
''')
sv="Views/Search/SearchView.swift"
edit(sv,"    @State private var showFilterSheet = false","""    @State private var showFilterSheet = false
    #if os(iOS)
    @State private var showCatalogKey = false
    @State private var catalogKey = ""
    @State private var catalogKeyError = false
    #endif""")
edit(sv,"        selectedSearchInstance ?? appEnvironment?.instancesManager.activeInstance","""        #if os(iOS)
        selectedSearchInstance ?? PlayerDirectCatalog.source
        #else
        selectedSearchInstance ?? appEnvironment?.instancesManager.activeInstance
        #endif""")
edit(sv,"        appEnvironment?.instancesManager.enabledInstances ?? []","""        #if os(iOS)
        [PlayerDirectCatalog.source] + (appEnvironment?.instancesManager.enabledInstances ?? [])
        #else
        appEnvironment?.instancesManager.enabledInstances ?? []
        #endif""")
edit(sv,"""        tvOSOrDefaultContent
        #if !os(macOS)""","""        tvOSOrDefaultContent
        #if os(iOS)
        .alert("YouTube search API key", isPresented: $showCatalogKey) {
            SecureField("Paste your key", text: $catalogKey)
            Button("Save") {
                if PlayerDirectCatalog.saveKey(catalogKey) {
                    catalogKey = ""
                    if !searchTextBinding.wrappedValue.isEmpty {
                        Task { await searchViewModel?.search(query: searchTextBinding.wrappedValue) }
                    }
                } else { catalogKeyError = true }
            }
            Button("Cancel", role: .cancel) { catalogKey = "" }
        } message: {
            Text("Optional for saved songs and links. A YouTube Data API v3 key enables full music search and recommendations without Oracle. Stored only on this device.")
        }
        .alert("Could not save the key", isPresented: $catalogKeyError) {
            Button("OK", role: .cancel) {}
        }
        #endif
        #if !os(macOS)""")
edit(sv,"""            if searchTextBinding.wrappedValue.isEmpty {
                PlayerSearchHeader()""","""            Button {
                showCatalogKey = true
            } label: {
                Label(PlayerDirectCatalog.hasKey ? "Search API key" : "Set up full music search", systemImage: "key")
                    .font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 16)
            if searchTextBinding.wrappedValue.isEmpty {
                PlayerSearchHeader()""")
vm="ViewModels/SearchViewModel.swift"
edit(vm,"""                let result = try await contentService.search(
                    query: trimmedQuery,
                    instance: instance,
                    page: page,
                    filters: filtersAtStart
                )""","""                let result: SearchResult
                #if os(iOS)
                if instance.id == PlayerDirectCatalog.source.id {
                    let library = (dataManager?.bookmarks(limit: 500).map { $0.toVideo() } ?? [])
                        + (dataManager?.watchHistory(limit: 500).map { $0.toVideo() } ?? [])
                    let songs = try await PlayerDirectCatalog.search(trimmedQuery, library: library)
                    result = SearchResult(videos: songs, channels: [], playlists: [],
                                          orderedItems: songs.map { .video($0) }, nextPage: nil)
                } else {
                    result = try await contentService.search(query: trimmedQuery, instance: instance,
                                                            page: page, filters: filtersAtStart)
                }
                #else
                result = try await contentService.search(query: trimmedQuery, instance: instance,
                                                        page: page, filters: filtersAtStart)
                #endif""")
edit(vm,"""                let results = try await contentService.searchSuggestions(""","""                #if os(iOS)
                if instance.id == PlayerDirectCatalog.source.id {
                    suggestions = [trimmedQuery]
                    isFetchingSuggestions = false
                    return
                }
                #endif
                let results = try await contentService.searchSuggestions(""")
# Populate the music deck with same-artist suggestions only after playback starts.
edit(service,"""            notifyVideoStarted()

            #if os(iOS)""","""            notifyVideoStarted()

            #if os(iOS)
            if settingsManager?.incognitoModeEnabled != true,
               let seed = state.currentVideo,
               case .global(let provider) = seed.id.source,
               provider == ContentSource.youtubeProvider,
               seed.relatedVideos?.isEmpty != false {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard let self, self.playbackGeneration == startupGeneration,
                          self.state.currentVideo?.id == seed.id else { return }
                    let library = self.dataManager.bookmarks(limit: 200).map { $0.toVideo() }
                        + self.dataManager.watchHistory(limit: 200).map { $0.toVideo() }
                    let related = await PlayerDirectCatalog.recommendations(seed: seed, library: library)
                    guard self.playbackGeneration == startupGeneration,
                          let current = self.state.currentVideo, current.id == seed.id,
                          !related.isEmpty else { return }
                    self.state.setCurrentVideo(PlayerDirectCatalog.withRelated(current, related),
                                               stream: self.state.currentStream, audioStream: self.state.currentAudioStream)
                }
            }
            #endif

            #if os(iOS)""")
home="Views/Home/HomeView.swift"
edit(home,"""        guard env.playerService.state.currentVideo == nil,
              suggestedSeedID != seed.id,
              let instance = env.instancesManager.instance(for: seed) else { return }""","""        guard env.playerService.state.currentVideo == nil, suggestedSeedID != seed.id else { return }
        if env.instancesManager.instance(for: seed) == nil {
            let library = recentBookmarks.map { $0.toVideo() } + recentHistory.map { $0.toVideo() }
            let key = recommendationTaskKey
            suggestionsLoading = true
            defer { if recommendationTaskKey == key { suggestionsLoading = false } }
            let items = await PlayerDirectCatalog.recommendations(seed: seed, library: library)
            guard !Task.isCancelled, recommendationTaskKey == key else { return }
            suggestedSeedID = seed.id
            suggestedSongs = items
            return
        }
        guard let instance = env.instancesManager.instance(for: seed) else { return }""")
print("Applied on-device discovery, immediate track transition and local queue warming.")
