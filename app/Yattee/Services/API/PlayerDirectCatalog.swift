#if os(iOS)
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
            if let own = library.first(where: { $0.id.videoID == id }) { return [own] }
            return [await details(of: id)]
        }
        let local = library.filter {
            $0.title.localizedCaseInsensitiveContains(term) || $0.author.name.localizedCaseInsensitiveContains(term)
        }
        guard let key = credentials.value(forKey: "api-key"), !key.isEmpty else {
            if !local.isEmpty { return unique(local) }
            throw CatalogError.keyNeeded
        }
        // Songs only, unless the words ask for a mix or an album.
        let allowsMixes = PlayerSongFilter.asksForMix(term)
        let own = allowsMixes ? local : local.filter { !$0.isLongMix }
        let cacheKey = term.lowercased()
        if let cached = cache[cacheKey], Date().timeIntervalSince(cached.date) < 600 {
            return unique(cached.videos + own)
        }
        var videos: [Video]
        do {
            videos = try await page(term, key: key)
            if !allowsMixes {
                videos = videos.filter { !$0.isLongMix }
                // Some searches find little but mixes. Ask again for short videos.
                if videos.count < 6 {
                    let short = (try? await page(term, key: key, length: "short")) ?? []
                    videos = unique(videos + short.filter { !$0.isLongMix })
                }
            }
        } catch {
            try Task.checkCancellation()
            if !own.isEmpty { return unique(own) }
            throw error
        }
        try Task.checkCancellation()
        if cache.count >= 40, let oldest = cache.min(by: { $0.value.date < $1.value.date }) {
            cache.removeValue(forKey: oldest.key)
        }
        cache[cacheKey] = Entry(videos: videos, date: Date())
        return unique(videos + own)
    }

    /// One page of results, with the length of each.
    private static func page(_ term: String, key: String, length: String? = nil) async throws -> [Video] {
        var query = ["part": "snippet", "type": "video", "videoCategoryId": "10", "maxResults": "25", "q": term]
        if let length { query["videoDuration"] = length }
        let request = apiRequest("search", query, key: key, timeout: 10)
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch {
            try Task.checkCancellation()
            throw CatalogError.unavailable
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw CatalogError.unavailable }
        guard http.statusCode == 200 else {
            if http.statusCode == 429 { throw CatalogError.quota }
            if http.statusCode == 403 && String(decoding: data, as: UTF8.self).contains("quotaExceeded") {
                throw CatalogError.quota
            }
            throw CatalogError.rejected
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let seconds = await lengths(of: decoded.items.compactMap(\.id.videoId), key: key)
        return decoded.items.compactMap { item -> Video? in
            item.id.videoId.map { video($0, item.snippet, seconds: seconds[$0] ?? 0) }
        }
    }

    private static func apiRequest(_ path: String, _ query: [String: String], key: String, timeout: Double) -> URLRequest {
        var url = URLComponents(string: "https://www.googleapis.com/youtube/v3/" + path)!
        url.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "key", value: key)]
        var request = URLRequest(url: url.url!)
        request.timeoutInterval = timeout
        request.setValue(Bundle.main.bundleIdentifier ?? "Player", forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        return request
    }

    private static func video(_ id: String, _ s: Response.Snippet, seconds: Double) -> Video {
        let thumbnails = (s.thumbnails ?? [:]).map { name, image in
            Thumbnail(url: image.url, quality: Thumbnail.Quality(rawValue: name) ?? .default,
                      width: image.width, height: image.height)
        }
        return Video(id: .global(id), title: s.title.decodingHTMLEntities, description: s.description?.decodingHTMLEntities,
                     author: Author(id: s.channelId, name: s.channelTitle.decodingHTMLEntities),
                     duration: seconds, publishedAt: nil, publishedText: nil,
                     viewCount: nil, likeCount: nil, thumbnails: thumbnails,
                     isLive: s.liveBroadcastContent == "live",
                     isUpcoming: s.liveBroadcastContent == "upcoming", scheduledStartTime: nil)
    }

    /// The song behind a link. With a key its length is known too. Without one
    /// YouTube still tells the name, the channel and the cover.
    static func details(of id: String) async -> Video {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Details: Decodable { let duration: String? }
                let snippet: Response.Snippet
                let contentDetails: Details?
            }
            let items: [Item]
        }
        struct Card: Decodable { let title: String; let author_name: String?; let thumbnail_url: URL? }
        if let key = credentials.value(forKey: "api-key"), !key.isEmpty {
            let request = apiRequest("videos", ["part": "snippet,contentDetails", "id": id], key: key, timeout: 5)
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let item = try? JSONDecoder().decode(Answer.self, from: data).items.first {
                return video(id, item.snippet, seconds: PlayerSongRadio.seconds(iso: item.contentDetails?.duration ?? ""))
            }
        }
        var request = URLRequest(url: URL(string: "https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=\(id)")!)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let card = try? JSONDecoder().decode(Card.self, from: data) else { return .metadataPlaceholder(for: id) }
        return Video(id: .global(id), title: card.title, description: nil,
                     author: Author(id: "", name: card.author_name ?? ""), duration: 0, publishedAt: nil, publishedText: nil,
                     viewCount: nil, likeCount: nil, thumbnails: card.thumbnail_url.map { [Thumbnail(url: $0, quality: .high)] } ?? [],
                     isLive: false, isUpcoming: false, scheduledStartTime: nil)
    }

    /// How long these songs are, for up to 50 of them. Empty without a key.
    static func lengths(of ids: [String]) async -> [String: Double] {
        guard let key = credentials.value(forKey: "api-key"), !key.isEmpty else { return [:] }
        return await lengths(of: ids, key: key)
    }

    /// Search doesn't say how long a video is. This costs 1 unit of the key's
    /// quota, where a search costs 100.
    private static func lengths(of ids: [String], key: String) async -> [String: Double] {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Details: Decodable { let duration: String? }
                let id: String
                let contentDetails: Details?
            }
            let items: [Item]
        }
        guard !ids.isEmpty else { return [:] }
        let request = apiRequest("videos", ["part": "contentDetails", "id": ids.joined(separator: ","), "fields": "items(id,contentDetails/duration)"],
                              key: key, timeout: 4)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return [:] }
        return Dictionary(answer.items.map { ($0.id, PlayerSongRadio.seconds(iso: $0.contentDetails?.duration ?? "")) },
                          uniquingKeysWith: { first, _ in first })
    }

    static func unique(_ videos: [Video]) -> [Video] {
        var seen = Set<VideoID>()
        return videos.filter { seen.insert($0.id).inserted }
    }

    /// - Parameter library: Saved and played songs. Only read when YouTube Music
    ///   has no answer, because loading hundreds of them holds up the screen.
    static func recommendations(seed: Video, library: () -> [Video]) async -> [Video] {
        // YouTube Music knows best what goes with a song, and needs no key.
        let songs = await PlayerSongSuggestions.songs(like: seed)
        if !songs.isEmpty { return songs.prefix(20).map(\.video) }
        let artist = seed.author.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = library().filter { $0.id != seed.id && $0.author.name == seed.author.name && !$0.isLongMix }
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
