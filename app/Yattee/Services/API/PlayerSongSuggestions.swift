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
        return songs.map { PlayerSuggestion(video: $0.video, mark: PlayerSongMark(title: $0.title, artist: $0.artist)) }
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
}

extension Video {
    /// Dozens of songs in one video, or a stream that never ends.
    var isLongMix: Bool {
        guard case .global(let provider) = id.source, provider == ContentSource.youtubeProvider else { return false }
        return isLive || isUpcoming || PlayerSongFilter.isMix(title: title, duration: duration)
    }
}
#endif
