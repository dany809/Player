//
//  PlayerMusic.swift
//  Player
//
//  Asks YouTube Music for the search page, artists and albums, and keeps its
//  answers for a while.
//

import Foundation

enum PlayerMusicError: LocalizedError {
    case noAnswer
    /// It knows nobody by this name.
    case noPage

    var errorDescription: String? {
        switch self {
        case .noAnswer: "YouTube Music doesn't answer. Check the connection and try again."
        case .noPage: "YouTube Music has no page for this artist."
        }
    }
}

@MainActor
enum PlayerMusic {
    typealias Kind = PlayerMusicCatalog.Kind

    /// What a tab of the search page shows, or the next part of it.
    struct Results: Sendable {
        var songs: [Video] = []
        var artists: [PlayerMusicArtist] = []
        var albums: [PlayerMusicAlbum] = []
        /// How to ask for what comes next.
        var more: String?
        /// There was no answer, so these are only songs that are here already.
        var isOwnOnly = false

        var isEmpty: Bool { songs.isEmpty && artists.isEmpty && albums.isEmpty }
    }

    /// An artist's page with songs that can play.
    struct Artist: Sendable {
        let page: PlayerMusicArtistPage
        let songs: [Video]
        let videos: [Video]
    }

    struct Album: Sendable {
        let page: PlayerMusicAlbumPage
        let songs: [Video]
    }

    // MARK: - Asking

    private static var answers: [String: (value: any Sendable, date: Date)] = [:]
    private static var asking: [String: Task<any Sendable, Error>] = [:]

    /// The answer from before, when it is not old. Two pages that want the same
    /// thing ask once.
    private static func answer<Value: Sendable>(_ key: String, _ ask: @escaping @MainActor @Sendable () async throws -> Value) async throws -> Value {
        if let hit: Value = known(key) { return hit }
        let task = asking[key] ?? Task { try await ask() }
        asking[key] = task
        defer { asking[key] = nil }
        guard let value = try await task.value as? Value else { throw PlayerMusicError.noAnswer }
        if answers.count >= 80, let oldest = answers.min(by: { $0.value.date < $1.value.date }) { answers[oldest.key] = nil }
        answers[key] = (value, Date())
        return value
    }

    private static func known<Value>(_ key: String) -> Value? {
        guard let hit = answers[key], hit.date.timeIntervalSinceNow > -1800 else { return nil }
        return hit.value as? Value
    }

    /// Reading an answer takes a moment, so it stays off the main thread.
    @concurrent private nonisolated static func ask<Value: Sendable>(
        _ request: URLRequest, _ read: @Sendable (Data) -> Value?
    ) async throws -> Value {
        let place = request.url?.lastPathComponent ?? ""
        // A connection that just got lost often works the second time. What a
        // song waits for is asked for once.
        for wait in request.timeoutInterval > 5 ? [5, request.timeoutInterval] : [request.timeoutInterval] {
            var request = request
            request.timeoutInterval = wait
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200, let value = read(data) else {
                    LoggingService.shared.logPlayer("YouTube Music: \(place) says \(status), which can't be read")
                    throw PlayerMusicError.noAnswer
                }
                return value
            } catch let error as URLError {
                try Task.checkCancellation()
                LoggingService.shared.logPlayer("YouTube Music: \(place) got no answer, \(error.localizedDescription)")
                if error.code == .notConnectedToInternet { break }
            }
        }
        throw PlayerMusicError.noAnswer
    }

    // MARK: - Search

    static func search(_ query: String, _ kind: Kind, after more: String? = nil) async throws -> Results {
        let request = more.map(PlayerMusicCatalog.moreResults) ?? PlayerMusicCatalog.search(query, kind)
        return try await answer(key(query, kind, more)) {
            try await ask(request) { data in
                switch kind {
                case .songs, .videos:
                    let part = PlayerMusicCatalog.songs(in: data)
                    return Results(songs: part.items.map(\.video), more: part.more)
                case .artists:
                    let part = PlayerMusicCatalog.artists(in: data)
                    return Results(artists: part.items, more: part.more)
                case .albums:
                    let part = PlayerMusicCatalog.albums(in: data)
                    return Results(albums: part.items, more: part.more)
                }
            }
        }
    }

    /// Results that need no asking, for going back to a tab.
    static func knownResults(_ query: String, _ kind: Kind) -> Results? { known(key(query, kind, nil)) }

    private static func key(_ query: String, _ kind: Kind, _ more: String?) -> String {
        "\(kind.rawValue)|\(more ?? query.lowercased())"
    }

    /// The artist that somebody searched for, to show above the songs. Known by
    /// the name, or because nearly every song is theirs: names are spelled in
    /// another alphabet at times.
    static func artist(for query: String, songs: [Video]) async -> PlayerMusicArtist? {
        guard let found = try? await search(query, .artists).artists else { return nil }
        let key = PlayerLyricsMatcher.key(query)
        if let named = found.first(where: { PlayerLyricsMatcher.key($0.name) == key }) { return named }
        guard let first = found.first else { return nil }
        let top = songs.prefix(8)
        return top.count >= 4 && top.filter({ $0.author.id == first.id }).count * 4 >= top.count * 3 ? first : nil
    }

    static func hints(for text: String) async -> PlayerMusicHints {
        (try? await answer("hints|" + text.lowercased()) {
            // Now and then the answer is empty, and right a moment later. An empty one isn't kept.
            for _ in 0..<2 {
                let hints = try await ask(PlayerMusicCatalog.hints(for: text)) { PlayerMusicCatalog.hints(in: $0) }
                if !hints.searches.isEmpty { return hints }
            }
            throw PlayerMusicError.noAnswer
        }) ?? PlayerMusicHints()
    }

    // MARK: - Pages

    /// - Parameters:
    ///   - artist: Comes with a name at least. A channel can be known by its ID
    ///     and still have no songs on its page.
    ///   - uploader: Whose page to show when nobody has the name.
    static func page(of artist: PlayerMusicArtist, uploader: String? = nil) async throws -> Artist {
        try await answer("artist|\(artist.id)|\(artist.name)") {
            var best: PlayerMusicArtistPage?
            if artist.id.hasPrefix("UC") {
                best = try? await artistPage(artist.id)
                if let best, !best.songs.isEmpty { return try await playable(best) }
            }
            for name in [artist.name, best?.artist.name ?? ""] where !name.isEmpty {
                let found = try await search(name, .artists).artists
                if let match = PlayerMusicCatalog.artist(named: name, in: found), match.id != artist.id,
                   let page = try? await artistPage(match.id), !page.songs.isEmpty {
                    return try await playable(page)
                }
            }
            if let uploader, uploader.hasPrefix("UC"), let page = try? await artistPage(uploader), !page.songs.isEmpty {
                return try await playable(page)
            }
            guard let best, !best.isEmpty else { throw PlayerMusicError.noPage }
            return try await playable(best)
        }
    }

    /// What YouTube Music calls the artist of a song, when the song credits them
    /// by another name: "Eden Hason" for "עדן חסון". Known by the artist's ID, so
    /// it is surely the same one.
    static func otherName(ofArtistOf song: Video) async -> String? {
        let id = song.author.id
        guard id.hasPrefix("UC"), let name = try? await answer("name|" + id, { try await artistPage(id).artist.name }),
              !PlayerLyricsMatcher.sharesArtist(name, song.author.name) else { return nil }
        return name
    }

    private static func artistPage(_ id: String) async throws -> PlayerMusicArtistPage {
        try await ask(PlayerMusicCatalog.page(PlayerMusicLink(id: id))) { PlayerMusicCatalog.artistPage(id, in: $0) }
    }

    /// The page doesn't say how long its songs are.
    private static func playable(_ page: PlayerMusicArtistPage) async throws -> Artist {
        let known = await details(of: page.songs.map(\.id))
        let songs = page.songs.map { song in
            var song = song
            if let length = known[song.id]?.duration { song.duration = length }
            if song.artist.isEmpty { (song.artist, song.artistID) = (page.artist.name, page.artist.id) }
            return song.video
        }
        let videos = page.videos.map { video in
            var video = video
            if video.artist.isEmpty { (video.artist, video.artistID) = (page.artist.name, page.artist.id) }
            return video.video
        }
        // An album that is opened from here shows at once whose it is.
        func own(_ albums: [PlayerMusicAlbum]) -> [PlayerMusicAlbum] {
            albums.map { album in
                var album = album
                if album.artist.isEmpty { (album.artist, album.artistID) = (page.artist.name, page.artist.id) }
                return album
            }
        }
        var whole = page
        (whole.albums, whole.singles) = (own(page.albums), own(page.singles))
        return Artist(page: whole, songs: songs, videos: videos)
    }

    /// Every song of an artist, a hundred at a time.
    static func songs(_ link: PlayerMusicLink, after more: String? = nil) async throws -> Results {
        let request = more.map(PlayerMusicCatalog.morePage) ?? PlayerMusicCatalog.page(link)
        return try await answer("list|\(more ?? link.id)") {
            try await ask(request) { data in
                let part = PlayerMusicCatalog.songs(in: data)
                return part.items.isEmpty ? nil : Results(songs: part.items.map(\.video), more: part.more)
            }
        }
    }

    /// A playlist that somebody shared, with all of its songs.
    struct Playlist: Sendable {
        var title: String
        var covers: [URL]
        var songs: [Video]
    }

    static func playlist(_ id: String) async throws -> Playlist {
        try await answer("playlist|" + id) {
            let first = try await ask(PlayerMusicCatalog.page(PlayerMusicLink(id: "VL" + id))) { data in
                PlayerMusicCatalog.playlist(in: data).map { page in
                    (Playlist(title: page.title, covers: PlayerMusicPicture.covers(page.pictures).map(\.url), songs: page.songs.items.map(\.video)), page.songs.more)
                }
            }
            var (list, more) = first
            // Up to about 1,000 songs
            for _ in 0..<10 {
                guard let next = more, let part = try? await songs(PlayerMusicLink(id: id), after: next), !part.songs.isEmpty else { break }
                list.songs += part.songs
                more = part.more
            }
            guard !list.songs.isEmpty else { throw PlayerMusicError.noAnswer }
            return list
        }
    }

    static func albums(_ link: PlayerMusicLink) async throws -> [PlayerMusicAlbum] {
        try await answer("albums|\(link.id)|\(link.params ?? "")") {
            try await ask(PlayerMusicCatalog.page(link)) { data in
                let albums = PlayerMusicCatalog.discography(in: data)
                return albums.isEmpty ? nil : albums
            }
        }
    }

    static func page(of album: PlayerMusicAlbum) async throws -> Album {
        try await answer("album|" + album.id) {
            var page = try await ask(PlayerMusicCatalog.page(PlayerMusicLink(id: album.id))) { PlayerMusicCatalog.albumPage(album.id, in: $0) }
            guard !page.tracks.isEmpty else { throw PlayerMusicError.noAnswer }
            await useSongs(in: &page)
            return Album(page: page, songs: page.tracks.map(\.video))
        }
    }

    /// Puts the songs themselves in place of their music videos.
    private static func useSongs(in page: inout PlayerMusicAlbumPage) async {
        let query = page.album.artist + " " + page.album.title
        var part = PlayerMusicCatalog.Part<PlayerMusicSong>()
        for round in 0..<2 where !page.tracks.allSatisfy(\.isTrack) {
            var request = round == 0 ? PlayerMusicCatalog.search(query, .songs) : part.more.map(PlayerMusicCatalog.moreResults)
            request?.timeoutInterval = 3
            guard let request, let next = try? await ask(request, { PlayerMusicCatalog.songs(in: $0) }), !next.items.isEmpty else { break }
            part = next
            let result = PlayerMusicCatalog.tracks(page.tracks, asSongs: next.items)
            guard !result.videos.isEmpty else { break }
            page.tracks = result.tracks
            pictures.merge(result.videos.mapValues { ($0, 0) }) { known, new in known.length > 0 ? known : new }
        }
        // What is left is a video under the album's cover, and shows itself.
        for track in page.tracks where !track.isTrack { pictures[track.id] = (track.id, .infinity) }
    }

    // MARK: - Songs

    static func loudness(of id: String) async -> Double? {
        try? await ask(PlayerMusicAnswer.loudness(of: id)) { PlayerMusicAnswer.loudness(in: $0) }
    }

    /// What is known about these songs, by ID. For any number of them.
    static func details(of ids: [String]) async -> [String: PlayerMusicSong] {
        var found: [String: PlayerMusicSong] = [:]
        var requests = 0
        var waiting = stride(from: 0, to: ids.count, by: 50).map { Array(ids[$0..<min($0 + 50, ids.count)]) }
        while let some = waiting.popLast(), requests < 40, !Task.isCancelled {
            guard !some.isEmpty else { continue }
            requests += 1
            if let songs = try? await ask(PlayerMusicCatalog.details(of: some), { PlayerMusicCatalog.details(in: $0) }) {
                for song in songs { found[song.id] = song }
            } else if some.count > 1 {
                // One that is gone spoils the answer for the others.
                waiting += [Array(some[..<(some.count / 2)]), Array(some[(some.count / 2)...])]
            }
        }
        return found
    }

    /// The music videos of songs, by the song's ID. Empty when there is none, and
    /// 0 when nobody said how long it is.
    private static var pictures: [String: (id: String, length: Double)] = [:]

    /// Whether the music video of a song still runs at this time. It can be a
    /// third shorter than the song.
    static func hasPicture(of song: Video, at time: Double) -> Bool {
        guard let known = pictures[song.id.videoID], !known.id.isEmpty else { return false }
        return time < (known.length > 0 ? known.length - 3 : max(1, song.duration * 0.68))
    }

    /// The upload to watch for a song that is only sound under its cover.
    static func pictureID(of song: Video) async -> String? {
        let id = song.id.videoID
        if let known = pictures[id] { return known.id.isEmpty ? nil : known.id }
        let title = song.title, artist = song.author.name, length = song.duration
        let query = artist + " " + PlayerLyricsMatcher.searchTitle(title)
        var request = PlayerMusicCatalog.search(query, .videos)
        // The song waits for this.
        request.timeoutInterval = 2.5
        guard let found = try? await ask(request, { PlayerMusicCatalog.songs(in: $0).items }) else { return nil }
        let video = PlayerMusicCatalog.video(ofSong: title, by: artist, duration: length, in: found)
        LoggingService.shared.logPlayer("YouTube Music: the video of \(id) is \(video?.id ?? "not there")")
        if pictures.count > 500 { pictures.removeAll() }
        pictures[id] = (video?.id ?? "", video?.duration ?? 0)
        return video?.id
    }
}
