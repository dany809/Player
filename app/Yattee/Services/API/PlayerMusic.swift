//
//  PlayerMusic.swift
//  Player
//
//  Asks YouTube Music for the search page, artists and albums, and keeps its
//  answers for a while.
//

#if os(iOS)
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
        guard let (data, response) = try? await URLSession.shared.data(for: request) else {
            try Task.checkCancellation()
            throw PlayerMusicError.noAnswer
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let value = read(data) else {
            LoggingService.shared.logPlayer("YouTube Music: no answer (\((response as? HTTPURLResponse)?.statusCode ?? 0)) from \(request.url?.path() ?? "")")
            throw PlayerMusicError.noAnswer
        }
        return value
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
            try await ask(PlayerMusicCatalog.hints(for: text)) { PlayerMusicCatalog.hints(in: $0) }
        }) ?? PlayerMusicHints()
    }

    // MARK: - Pages

    /// - Parameter artist: Comes with a name at least. An uploader's own channel
    ///   can be known by its ID and still have no music on it.
    static func page(of artist: PlayerMusicArtist) async throws -> Artist {
        try await answer("artist|\(artist.id)|\(artist.name)") {
            var best: PlayerMusicArtistPage?
            if artist.id.hasPrefix("UC") {
                best = try? await artistPage(artist.id)
                if let best, !best.songs.isEmpty { return try await playable(best) }
            }
            let name = best?.artist.name ?? artist.name
            let found = try await search(name, .artists).artists
            if let match = PlayerMusicCatalog.artist(named: name, in: found), match.id != artist.id,
               let named = try? await artistPage(match.id), !named.isEmpty {
                best = named
            }
            guard let best, !best.isEmpty else { throw PlayerMusicError.noPage }
            return try await playable(best)
        }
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
        return Artist(page: page, songs: songs, videos: videos)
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
            pictures.merge(result.videos) { _, new in new }
        }
        // What is left is a video, and shows itself.
        for track in page.tracks where !track.isTrack { pictures[track.id] = track.id }
    }

    // MARK: - Songs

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

    /// The music videos of songs, by the song's ID. Empty when there is none.
    private static var pictures: [String: String] = [:]

    /// The upload to watch for a song that is only sound under its cover.
    static func pictureID(of song: Video) async -> String? {
        let id = song.id.videoID
        if let known = pictures[id] { return known.isEmpty ? nil : known }
        let title = song.title, artist = song.author.name, length = song.duration
        let query = artist + " " + PlayerLyricsMatcher.searchTitle(title)
        var request = PlayerMusicCatalog.search(query, .videos)
        // The song waits for this.
        request.timeoutInterval = 2.5
        guard let found = try? await ask(request, { PlayerMusicCatalog.songs(in: $0).items }) else { return nil }
        let video = PlayerMusicCatalog.video(ofSong: title, by: artist, duration: length, in: found)
        LoggingService.shared.logPlayer("YouTube Music: the video of \(id) is \(video?.id ?? "not there")")
        if pictures.count > 500 { pictures.removeAll() }
        pictures[id] = video?.id ?? ""
        return video?.id
    }
}

// MARK: - As the app's songs

extension PlayerMusicSong {
    var video: Video {
        Video(
            id: .global(id), title: title, description: nil,
            author: Author(id: artistID ?? artist, name: artist, hasRealChannelInfo: artistID != nil),
            duration: duration, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
            thumbnails: thumbnails, isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
    }

    private var thumbnails: [Thumbnail] {
        guard pictures.first?.url.host()?.hasSuffix("ytimg.com") == true else {
            // Cover art, which comes in any size that is asked for.
            return PlayerMusicPicture.covers(pictures)
        }
        // The same pictures as in search, plus the sharp one when there is one.
        let base = "https://i.ytimg.com/vi/\(id)/"
        var sizes: [(name: String, quality: Thumbnail.Quality, width: Int, height: Int)] = [
            ("default", .default, 120, 90), ("mqdefault", .medium, 320, 180), ("hqdefault", .high, 480, 360)
        ]
        if pictures.contains(where: { $0.url.path().contains("hq720") }) { sizes.append(("hq720", .maxres, 1280, 720)) }
        return sizes.compactMap { size in
            URL(string: base + size.name + ".jpg").map { Thumbnail(url: $0, quality: size.quality, width: size.width, height: size.height) }
        }
    }
}

extension PlayerMusicPicture {
    /// Sharp enough for the whole screen, and what was offered in case that fails.
    static func covers(_ pictures: [PlayerMusicPicture]) -> [Thumbnail] {
        guard let last = pictures.max(by: { $0.width < $1.width }) else { return [] }
        let sizes: [(side: Int, quality: Thumbnail.Quality)] = [(226, .medium), (544, .high), (1200, .maxres)]
        let covers = sizes.compactMap { size in
            last.sized(size.side).map { Thumbnail(url: $0, quality: size.quality, width: size.side, height: size.side) }
        }
        return covers + [Thumbnail(url: last.url, quality: .default, width: last.width, height: last.height)]
    }

    /// The same picture in another size, square.
    func sized(_ side: Int) -> URL? { asked("=w\(side)-h\(side)", instead: #"=w\d+-h\d+"#) }

    /// A part of the picture in this shape, with the face in it.
    func cut(_ width: Int, _ height: Int) -> URL? { asked("=w\(width)-h\(height)-p-l90-rj", instead: #"=w\d+-h\d+[^=]*$"#) }

    private func asked(_ size: String, instead old: String) -> URL? {
        let text = url.absoluteString
        guard let range = text.range(of: old, options: .regularExpression) else { return nil }
        return URL(string: text.replacingCharacters(in: range, with: size))
    }
}

extension Video {
    /// Who the song is by, as far as it says. An upload names the artist in its
    /// title, and its channel is somebody else's.
    var musicArtist: PlayerMusicArtist {
        let named = PlayerLyricsMatcher.names(title: title, channel: author.name).first?.artist ?? ""
        let isOwn = named.isEmpty || PlayerLyricsMatcher.sharesArtist(named, songArtist)
        return PlayerMusicArtist(id: isOwn ? author.id : "", name: isOwn ? songArtist : named)
    }

    /// A song from YouTube Music: sound under its cover. The picture that
    /// YouTube has for it is that cover, standing still.
    var isArtTrack: Bool {
        guard case .global(let provider) = id.source, provider == ContentSource.youtubeProvider else { return false }
        return thumbnails.contains { $0.url.host()?.hasSuffix("googleusercontent.com") == true }
    }
}
#endif
