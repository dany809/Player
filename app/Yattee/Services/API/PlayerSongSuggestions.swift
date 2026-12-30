//
//  PlayerSongSuggestions.swift
//  Player
//
//  Songs that go with a song, for Shuffle, Related Songs and You May Like.
//

#if os(iOS)
import Foundation

/// A song with what tells it from others.
struct PlayerSuggestion: Sendable {
    let video: Video
    let mark: PlayerSongMark
}

@MainActor
enum PlayerSongSuggestions {
    private static var found: [String: (songs: [PlayerSuggestion], date: Date)] = [:]
    private static var asking: [String: Task<[PlayerSuggestion], Never>] = [:]

    /// Whether YouTube Music can be asked about this song.
    static func canSuggest(for video: Video) -> Bool {
        guard case .global(let provider) = video.id.source else { return false }
        return provider == ContentSource.youtubeProvider
    }

    /// Single songs only, the closest first. Empty when there is no answer.
    static func songs(like seed: Video) async -> [PlayerSuggestion] {
        guard canSuggest(for: seed) else { return [] }
        let id = seed.id.videoID
        if let hit = found[id], hit.date.timeIntervalSinceNow > -3600 { return hit.songs }
        if let task = asking[id] { return await task.value }
        let task = Task { await ask(id) }
        asking[id] = task
        let songs = await task.value
        asking[id] = nil
        if !songs.isEmpty {
            if found.count >= 60, let oldest = found.min(by: { $0.value.date < $1.value.date }) { found[oldest.key] = nil }
            found[id] = (songs, Date())
        }
        return songs
    }

    /// Reading an answer takes a moment, so it stays off the main thread.
    @concurrent private nonisolated static func ask(_ id: String) async -> [PlayerSuggestion] {
        guard let (data, response) = try? await URLSession.shared.data(for: PlayerSongRadio.request(like: id)),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            LoggingService.shared.logPlayer("Songs like \(id): no answer")
            return []
        }
        let songs = PlayerSongRadio.suggestions(from: PlayerSongRadio.songs(in: data), for: id)
        LoggingService.shared.logPlayer("Songs like \(id): \(songs.count)")
        return songs.map { PlayerSuggestion(video: video($0), mark: PlayerSongMark(title: $0.title, artist: $0.artist)) }
    }

    /// What Shuffle plays next: songs like the one it started with, so that the
    /// style stays. When those run out, songs like the one playing now.
    static func next(after song: Video, seed: Video, besides known: [PlayerSongMark]) async -> [Video] {
        let first = await songs(like: seed)
        var next = await choose(first, besides: known)
        if next.count < 8, seed.id != song.id {
            next = await choose(first + songs(like: song), besides: known)
        }
        return next.map(\.video)
    }

    /// Comparing names takes a moment, so it stays off the main thread.
    @concurrent private nonisolated static func choose(_ songs: [PlayerSuggestion], besides known: [PlayerSongMark]) async -> [PlayerSuggestion] {
        PlayerSongRadio.fresh(songs, mark: \.mark, besides: known)
    }

    private nonisolated static func video(_ song: PlayerRadioSong) -> Video {
        Video(
            id: .global(song.id), title: song.title, description: nil,
            author: Author(id: song.artistID ?? song.artist, name: song.artist, hasRealChannelInfo: song.artistID != nil),
            duration: song.duration, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
            thumbnails: thumbnails(song), isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
    }

    private nonisolated static func thumbnails(_ song: PlayerRadioSong) -> [Thumbnail] {
        guard song.pictures.first?.url.host()?.hasSuffix("ytimg.com") == true else {
            // Square cover art
            return song.pictures.map {
                Thumbnail(url: $0.url, quality: $0.width < 150 ? .default : $0.width < 350 ? .medium : .high, width: $0.width, height: $0.height)
            }
        }
        // The same pictures as in search, plus the sharp one when there is one.
        let base = "https://i.ytimg.com/vi/\(song.id)/"
        var sizes: [(name: String, quality: Thumbnail.Quality, width: Int, height: Int)] = [
            ("default", .default, 120, 90), ("mqdefault", .medium, 320, 180), ("hqdefault", .high, 480, 360)
        ]
        if song.pictures.contains(where: { $0.url.path().contains("hq720") }) { sizes.append(("hq720", .maxres, 1280, 720)) }
        return sizes.compactMap { size in
            URL(string: base + size.name + ".jpg").map { Thumbnail(url: $0, quality: size.quality, width: size.width, height: size.height) }
        }
    }
}

extension Video {
    /// Dozens of songs in one video, or a stream that never ends.
    var isLongMix: Bool {
        guard case .global(let provider) = id.source, provider == ContentSource.youtubeProvider else { return false }
        return isLive || isUpcoming || PlayerSongFilter.isMix(title: title, duration: duration)
    }
}
#endif
