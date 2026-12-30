//
//  PlayerMusicCatalog.swift
//  Player
//
//  What YouTube Music has: songs under their album covers, videos, artists and
//  albums. Asks the way its website does, without a key. Foundation only, so
//  validation/MusicCatalogTests.swift can compile and run it on its own.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - What there is

struct PlayerMusicPicture: Hashable, Sendable {
    let url: URL
    let width: Int
    let height: Int
}

struct PlayerMusicSong: Hashable, Sendable {
    var id: String
    var title: String
    var artist: String
    var artistID: String?
    /// In seconds. 0 when it isn't known.
    var duration = 0.0
    var album: String?
    var albumID: String?
    /// Released by an artist or a label, not uploaded by a listener.
    var isOfficial = false
    /// The song itself, under its cover. Everything else is a video.
    var isTrack = false
    var pictures: [PlayerMusicPicture] = []
}

struct PlayerMusicArtist: Hashable, Sendable {
    let id: String
    let name: String
    /// "72.1M monthly audience"
    var detail = ""
    var pictures: [PlayerMusicPicture] = []
}

struct PlayerMusicAlbum: Hashable, Sendable {
    let id: String
    let title: String
    /// "Album", "Single" or "EP"
    var kind = "Album"
    var artist = ""
    var artistID: String?
    var year = ""
    var pictures: [PlayerMusicPicture] = []
}

/// A page that holds the whole of something that is only shown in part.
struct PlayerMusicLink: Hashable, Sendable {
    let id: String
    var params: String?
}

struct PlayerMusicArtistPage: Sendable {
    let artist: PlayerMusicArtist
    var songs: [PlayerMusicSong] = []
    var allSongs: PlayerMusicLink?
    var albums: [PlayerMusicAlbum] = []
    var allAlbums: PlayerMusicLink?
    var singles: [PlayerMusicAlbum] = []
    var allSingles: PlayerMusicLink?
    var videos: [PlayerMusicSong] = []
    var similar: [PlayerMusicArtist] = []

    var isEmpty: Bool { songs.isEmpty && albums.isEmpty && singles.isEmpty && videos.isEmpty }
}

struct PlayerMusicAlbumPage: Sendable {
    let album: PlayerMusicAlbum
    var tracks: [PlayerMusicSong] = []
    /// The list to share
    var listID: String?
}

/// What to offer while somebody is typing.
struct PlayerMusicHints: Equatable, Sendable {
    var searches: [String] = []
    var artists: [PlayerMusicArtist] = []
}

// MARK: - Reading

/// YouTube Music's answers are boxes in boxes. These find the ones that matter.
enum PlayerMusicAnswer {
    typealias Box = [String: Any]

    static func request(_ path: String, _ body: Box, at date: Date = Date()) -> URLRequest {
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "UTC")
        day.dateFormat = "yyyyMMdd"
        let client = ["clientName": "WEB_REMIX", "clientVersion": "1.\(day.string(from: date)).01.00", "hl": "en"]
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/\(path)?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.httpShouldHandleCookies = false
        request.httpBody = try? JSONSerialization.data(withJSONObject: body.merging(["context": ["client": client]]) { $1 })
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        return request
    }

    /// Asks how loud a song is. Only apps are told, so this asks like one.
    static func loudness(of id: String) -> URLRequest {
        let client = ["clientName": "ANDROID_VR", "clientVersion": "1.65.10", "hl": "en"]
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.httpShouldHandleCookies = false
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["videoId": id, "context": ["client": client]])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// Decibels above what YouTube plays songs at.
    static func loudness(in data: Data) -> Double? {
        (box("audioConfig", in: read(data)["playerConfig"])?["loudnessDb"] as? NSNumber)?.doubleValue
    }

    static func read(_ data: Data) -> Box { (try? JSONSerialization.jsonObject(with: data)) as? Box ?? [:] }

    /// The value of a key, wherever it is.
    static func find(_ key: String, in value: Any?) -> Any? {
        if let object = value as? Box {
            if let hit = object[key] { return hit }
            for child in object.values {
                if let hit = find(key, in: child) { return hit }
            }
        } else if let list = value as? [Any] {
            for child in list {
                if let hit = find(key, in: child) { return hit }
            }
        }
        return nil
    }

    static func box(_ key: String, in value: Any?) -> Box? { find(key, in: value) as? Box }

    /// The boxes of a list that are of this kind, in their order.
    static func boxes(_ kind: String, of value: Any?) -> [Box] {
        (value as? [Any] ?? []).compactMap { ($0 as? Box)?[kind] as? Box }
    }

    /// The pieces of a text. Names in it can lead somewhere.
    static func runs(_ value: Any?) -> [Box] {
        let value = value as? Box
        if let plain = value?["simpleText"] as? String { return [["text": plain]] }
        return value?["runs"] as? [Box] ?? []
    }

    static func text(_ value: Any?) -> String { joined(runs(value)) }

    private static func joined(_ runs: [Box]) -> String {
        runs.map { $0["text"] as? String ?? "" }.joined().trimmingCharacters(in: .whitespaces)
    }

    static func pictures(_ value: Any?) -> [PlayerMusicPicture] {
        (find("thumbnails", in: value) as? [Box] ?? []).compactMap { picture in
            (picture["url"] as? String).flatMap { URL(string: $0) }.map {
                PlayerMusicPicture(url: $0, width: picture["width"] as? Int ?? 0, height: picture["height"] as? Int ?? 0)
            }
        }
    }

    /// Where a tap on something leads.
    static func target(_ value: Any?) -> PlayerMusicLink? {
        guard let place = box("browseEndpoint", in: value), let id = place["browseId"] as? String else { return nil }
        return PlayerMusicLink(id: id, params: place["params"] as? String)
    }

    /// "3:28" and "1:00:17"
    static func seconds(_ length: String) -> Double {
        let parts = length.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return 0 }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    /// What stands under a name, such as "Artist & Other • Album • 3:28",
    /// "Artist • 20M views • 3:28" or "Album • Artist • 2019".
    struct Details {
        var kind = ""
        var artist = ""
        var artistID: String?
        var album: String?
        var albumID: String?
        var duration = 0.0
        var year = ""
        /// "72.1M monthly audience"
        var audience = ""

        init(_ runs: [Box]) {
            for piece in runs.split(whereSeparator: { ($0["text"] as? String)?.trimmingCharacters(in: .whitespaces) == "•" }) {
                let piece = Array(piece), text = joined(piece)
                guard !text.isEmpty else { continue }
                let link = piece.lazy.compactMap { target($0) }.first
                if let link, link.id.hasPrefix("MPREb") {
                    (album, albumID) = (text, link.id)
                } else if let link {
                    if artist.isEmpty { (artist, artistID) = (text, link.id) }
                } else if seconds(text) > 0 {
                    duration = seconds(text)
                } else if text.range(of: #"(?i)^(no|[\d.,]+\s?[KMB]?)\s+(plays?|views?|likes?)$"#, options: .regularExpression) != nil {
                    continue
                } else if text.range(of: #"(?i)^[\d.,]+\s?[KMB]?\s+(monthly audience|monthly listeners|subscribers?)$"#, options: .regularExpression) != nil {
                    audience = text
                } else if text.range(of: #"^(19|20)\d\d$"#, options: .regularExpression) != nil, !artist.isEmpty || !kind.isEmpty {
                    year = text
                } else if artist.isEmpty, kind.isEmpty, ["Album", "Single", "EP", "Song", "Video", "Artist"].contains(text) {
                    kind = text
                } else if artist.isEmpty {
                    artist = text
                } else if album == nil {
                    album = text
                }
            }
        }
    }

    /// A song or a video in a list.
    static func song(_ row: Box) -> PlayerMusicSong? {
        let columns = boxes("musicResponsiveListItemFlexColumnRenderer", of: row["flexColumns"]).map { runs($0["text"]) }
        let fixed = boxes("musicResponsiveListItemFixedColumnRenderer", of: row["fixedColumns"]).map { runs($0["text"]) }
        guard let id = (row["playlistItemData"] as? Box)?["videoId"] as? String, id.count == 11,
              let title = columns.first.map(joined), !title.isEmpty else { return nil }
        let dot: Box = ["text": " • "]
        let details = Details(Array((columns.dropFirst() + fixed).joined(separator: [dot])))
        let kind = find("musicVideoType", in: row["overlay"]) ?? find("musicVideoType", in: row["flexColumns"])
        return song(id: id, title: title, details: details, kind: kind, pictures: pictures(row["thumbnail"]))
    }

    static func song(id: String, title: String, details: Details, kind: Any?, pictures: [PlayerMusicPicture]) -> PlayerMusicSong? {
        let kind = kind as? String ?? ""
        guard !kind.hasSuffix("PODCAST_EPISODE") else { return nil }
        return PlayerMusicSong(
            id: id, title: title, artist: details.artist, artistID: details.artistID, duration: details.duration,
            album: details.album, albumID: details.albumID,
            isOfficial: ["_ATV", "_OMV", "_SOURCE_MUSIC"].contains { kind.hasSuffix($0) }, isTrack: kind.hasSuffix("_ATV"),
            pictures: pictures
        )
    }

    /// A song in the list that plays next.
    static func queued(_ item: Box) -> PlayerMusicSong? {
        guard let id = item["videoId"] as? String, id.count == 11, item["unplayableText"] == nil else { return nil }
        let title = text(item["title"])
        guard !title.isEmpty else { return nil }
        var details = Details(runs(item["longBylineText"] ?? item["shortBylineText"]))
        details.duration = seconds(text(item["lengthText"]))
        return song(
            id: id, title: title, details: details, kind: find("musicVideoType", in: item["navigationEndpoint"]),
            pictures: pictures(item["thumbnail"])
        )
    }

    static func album(_ row: Box) -> PlayerMusicAlbum? {
        guard let link = target(row["navigationEndpoint"]), link.id.hasPrefix("MPREb") else { return nil }
        let columns = boxes("musicResponsiveListItemFlexColumnRenderer", of: row["flexColumns"]).map { runs($0["text"]) }
        guard let title = columns.first.map(joined), !title.isEmpty else { return nil }
        return album(link.id, title, Details(columns.dropFirst().first ?? []), pictures(row["thumbnail"]))
    }

    static func album(_ id: String, _ title: String, _ details: Details, _ pictures: [PlayerMusicPicture]) -> PlayerMusicAlbum {
        PlayerMusicAlbum(
            id: id, title: title, kind: details.kind.isEmpty ? "Album" : details.kind,
            artist: details.artist, artistID: details.artistID, year: details.year, pictures: pictures
        )
    }

    static func artist(_ row: Box) -> PlayerMusicArtist? {
        guard let link = target(row["navigationEndpoint"]), link.id.hasPrefix("UC") else { return nil }
        let columns = boxes("musicResponsiveListItemFlexColumnRenderer", of: row["flexColumns"]).map { runs($0["text"]) }
        guard let name = columns.first.map(joined), !name.isEmpty else { return nil }
        return PlayerMusicArtist(
            id: link.id, name: name, detail: Details(columns.dropFirst().first ?? []).audience, pictures: pictures(row["thumbnail"])
        )
    }

    /// What a tile in a row of tiles is.
    enum Tile {
        case album(PlayerMusicAlbum)
        case artist(PlayerMusicArtist)
        case video(PlayerMusicSong)
    }

    static func tile(_ item: Box) -> Tile? {
        let title = text(item["title"]), under = runs(item["subtitle"]), cover = pictures(item["thumbnailRenderer"])
        guard !title.isEmpty else { return nil }
        if let play = item["navigationEndpoint"] as? Box, let watch = play["watchEndpoint"] as? Box, let id = watch["videoId"] as? String {
            return song(id: id, title: title, details: Details(under), kind: find("musicVideoType", in: watch), pictures: cover).map(Tile.video)
        }
        guard let link = target(item["navigationEndpoint"]) else { return nil }
        if link.id.hasPrefix("MPREb") {
            // Under an album of an artist's own page there is only its year.
            let year = joined(under)
            var details = Details(under)
            if details.year.isEmpty, year.count == 4, Int(year) != nil { details.year = year; details.artist = "" }
            return .album(album(link.id, title, details, cover))
        }
        guard link.id.hasPrefix("UC") else { return nil }
        return .artist(PlayerMusicArtist(id: link.id, name: title, detail: Details(under).audience, pictures: cover))
    }

    /// How to ask for what comes after the end of a list.
    static func more(_ list: Box) -> String? {
        if let next = box("nextContinuationData", in: list["continuations"]) { return next["continuation"] as? String }
        let last = boxes("continuationItemRenderer", of: list["contents"] ?? list["continuationItems"]).last
        return box("continuationCommand", in: last)?["token"] as? String
    }
}

// MARK: - Asking

enum PlayerMusicCatalog {
    enum Kind: String, CaseIterable, Sendable {
        case songs, videos, artists, albums

        /// Which of the website's tabs to search.
        var params: String {
            let tab = switch self {
            case .songs: "II"
            case .videos: "IQ"
            case .artists: "Ig"
            case .albums: "IY"
            }
            return "EgWKAQ" + tab + "AWoMEA4QChADEAQQCRAF"
        }
    }

    /// A part of a list, and how to ask for the next one.
    struct Part<Item: Sendable>: Sendable {
        var items: [Item] = []
        var more: String?
    }

    static func search(_ query: String, _ kind: Kind) -> URLRequest {
        PlayerMusicAnswer.request("search", ["query": query, "params": kind.params])
    }

    static func moreResults(_ more: String) -> URLRequest { PlayerMusicAnswer.request("search", ["continuation": more]) }

    static func page(_ link: PlayerMusicLink) -> URLRequest {
        var body: [String: Any] = ["browseId": link.id]
        body["params"] = link.params
        return PlayerMusicAnswer.request("browse", body)
    }

    static func morePage(_ more: String) -> URLRequest { PlayerMusicAnswer.request("browse", ["continuation": more]) }

    static func hints(for text: String) -> URLRequest { PlayerMusicAnswer.request("music/get_search_suggestions", ["input": text]) }

    /// Up to 50 songs at once. One that is gone spoils the whole answer.
    static func details(of ids: [String]) -> URLRequest { PlayerMusicAnswer.request("music/get_queue", ["videoIds": ids]) }

    // MARK: Lists

    static func songs(in data: Data) -> Part<PlayerMusicSong> { rows(in: data, PlayerMusicAnswer.song) }
    static func artists(in data: Data) -> Part<PlayerMusicArtist> { rows(in: data, PlayerMusicAnswer.artist) }
    static func albums(in data: Data) -> Part<PlayerMusicAlbum> { rows(in: data, PlayerMusicAnswer.album) }

    /// The rows of a search, or of a page that is one long list.
    private static func rows<Item: Sendable>(in data: Data, _ read: ([String: Any]) -> Item?) -> Part<Item> {
        let answer = PlayerMusicAnswer.read(data)
        let lists = ["musicShelfRenderer", "musicPlaylistShelfRenderer", "musicShelfContinuation", "musicPlaylistShelfContinuation", "appendContinuationItemsAction"]
        guard let list = lists.lazy.compactMap({ PlayerMusicAnswer.box($0, in: answer) }).first else { return Part() }
        let rows = PlayerMusicAnswer.boxes("musicResponsiveListItemRenderer", of: list["contents"] ?? list["continuationItems"])
        return Part(items: rows.compactMap(read), more: PlayerMusicAnswer.more(list))
    }

    static func hints(in data: Data) -> PlayerMusicHints {
        let answer = PlayerMusicAnswer.read(data)
        var hints = PlayerMusicHints()
        for section in PlayerMusicAnswer.boxes("searchSuggestionsSectionRenderer", of: answer["contents"]) {
            hints.searches += PlayerMusicAnswer.boxes("searchSuggestionRenderer", of: section["contents"]).compactMap {
                PlayerMusicAnswer.box("searchEndpoint", in: $0["navigationEndpoint"])?["query"] as? String
            }
            hints.artists += PlayerMusicAnswer.boxes("musicResponsiveListItemRenderer", of: section["contents"]).compactMap(PlayerMusicAnswer.artist)
        }
        return hints
    }

    static func details(in data: Data) -> [PlayerMusicSong] {
        (PlayerMusicAnswer.read(data)["queueDatas"] as? [[String: Any]] ?? []).compactMap { item in
            PlayerMusicAnswer.box("playlistPanelVideoRenderer", in: item).flatMap(PlayerMusicAnswer.queued)
        }
    }

    // MARK: Pages

    static func artistPage(_ id: String, in data: Data) -> PlayerMusicArtistPage? {
        typealias Answer = PlayerMusicAnswer
        let answer = Answer.read(data)
        guard let header = answer["header"] as? [String: Any],
              let top = (header["musicImmersiveHeaderRenderer"] ?? header["musicVisualHeaderRenderer"] ?? header["musicHeaderRenderer"]) as? [String: Any]
        else { return nil }
        let name = Answer.text(top["title"])
        guard !name.isEmpty else { return nil }
        let subscribers = Answer.text(Answer.box("subscribeButtonRenderer", in: top)?["subscriberCountText"])
        let audience = Answer.text(top["monthlyListenerCount"])
        var page = PlayerMusicArtistPage(artist: PlayerMusicArtist(
            id: id, name: name,
            detail: !audience.isEmpty ? audience : subscribers.isEmpty ? "" : subscribers + (subscribers.contains("subscriber") ? "" : " subscribers"),
            pictures: Answer.pictures(top["thumbnail"] ?? top["foregroundThumbnail"])
        ))
        let sections = Answer.box("sectionListRenderer", in: answer["contents"])?["contents"] as? [[String: Any]] ?? []
        for section in sections {
            if let shelf = section["musicShelfRenderer"] as? [String: Any], page.songs.isEmpty {
                page.songs = Answer.boxes("musicResponsiveListItemRenderer", of: shelf["contents"]).compactMap(Answer.song)
                page.allSongs = Answer.target(shelf["bottomEndpoint"])
            }
            guard let row = section["musicCarouselShelfRenderer"] as? [String: Any] else { continue }
            let tiles = Answer.boxes("musicTwoRowItemRenderer", of: row["contents"]).compactMap(Answer.tile)
            let all = Answer.target(Answer.box("musicCarouselShelfBasicHeaderRenderer", in: row["header"])?["moreContentButton"])
            var albums: [PlayerMusicAlbum] = [], videos: [PlayerMusicSong] = [], artists: [PlayerMusicArtist] = []
            for tile in tiles {
                switch tile {
                case .album(let album): albums.append(album)
                case .artist(let artist): artists.append(artist)
                case .video(let video): videos.append(video)
                }
            }
            if !albums.isEmpty {
                // Singles say so. An album's row can hold an EP, and the other way round.
                if albums.filter({ $0.kind == "Album" }).count * 2 >= albums.count, page.albums.isEmpty {
                    (page.albums, page.allAlbums) = (albums, all)
                } else if page.singles.isEmpty {
                    (page.singles, page.allSingles) = (albums, all)
                }
            }
            if !videos.isEmpty, page.videos.isEmpty { page.videos = videos }
            if !artists.isEmpty, page.similar.isEmpty { page.similar = artists }
        }
        return page
    }

    static func albumPage(_ id: String, in data: Data) -> PlayerMusicAlbumPage? {
        typealias Answer = PlayerMusicAnswer
        let answer = Answer.read(data)
        guard let header = Answer.box("musicResponsiveHeaderRenderer", in: answer["contents"]) else { return nil }
        let title = Answer.text(header["title"])
        guard !title.isEmpty else { return nil }
        let who = Answer.Details(Answer.runs(header["straplineTextOne"]))
        // "Album • 2001"
        let what = Answer.text(header["subtitle"]).components(separatedBy: "•").map { $0.trimmingCharacters(in: .whitespaces) }
        let album = PlayerMusicAlbum(
            id: id, title: title, kind: what.first.flatMap { $0.isEmpty ? nil : $0 } ?? "Album", artist: who.artist, artistID: who.artistID,
            year: what.last { $0.count == 4 && Int($0) != nil } ?? "", pictures: Answer.pictures(header["thumbnail"])
        )
        let rows = Answer.box("musicShelfRenderer", in: Answer.box("twoColumnBrowseResultsRenderer", in: answer["contents"])?["secondaryContents"])?["contents"]
        let tracks = Answer.boxes("musicResponsiveListItemRenderer", of: rows).compactMap(Answer.song).map { track in
            var track = track
            if track.artist.isEmpty { (track.artist, track.artistID) = (album.artist, album.artistID) }
            (track.album, track.albumID, track.pictures) = (album.title, album.id, album.pictures)
            return track
        }
        let list = Answer.find("playlistId", in: header["buttons"]) as? String
        return PlayerMusicAlbumPage(album: album, tracks: tracks, listID: list.flatMap { $0.hasPrefix("OLAK") ? $0 : nil })
    }

    /// The name and cover of a playlist that somebody made, and its first songs.
    static func playlist(in data: Data) -> (title: String, pictures: [PlayerMusicPicture], songs: Part<PlayerMusicSong>)? {
        let answer = PlayerMusicAnswer.read(data)
        let header = PlayerMusicAnswer.box("musicResponsiveHeaderRenderer", in: answer) ?? PlayerMusicAnswer.box("musicDetailHeaderRenderer", in: answer)
        let title = PlayerMusicAnswer.text(header?["title"])
        let songs = songs(in: data)
        guard !title.isEmpty || !songs.items.isEmpty else { return nil }
        return (title, PlayerMusicAnswer.pictures(header?["thumbnail"]), songs)
    }

    /// Every album or single of an artist.
    static func discography(in data: Data) -> [PlayerMusicAlbum] {
        let grid = PlayerMusicAnswer.box("gridRenderer", in: PlayerMusicAnswer.read(data)["contents"])
        return PlayerMusicAnswer.boxes("musicTwoRowItemRenderer", of: grid?["items"]).compactMap { item in
            if case .album(let album) = PlayerMusicAnswer.tile(item) { album } else { nil }
        }
    }

    // MARK: The song and its video

    /// A track that has a music video comes as that video, which can have other
    /// sound and another length. The search knows the song itself.
    static func tracks(_ tracks: [PlayerMusicSong], asSongs found: [PlayerMusicSong]) -> (tracks: [PlayerMusicSong], videos: [String: String]) {
        var videos: [String: String] = [:]
        var taken = Set<String>()
        let result = tracks.map { track in
            guard !track.isTrack else { return track }
            let key = PlayerLyricsMatcher.titleKey(track.title)
            func fits(_ song: PlayerMusicSong) -> Bool {
                song.isTrack && !taken.contains(song.id) && abs(song.duration - track.duration) <= 2
                    && PlayerLyricsMatcher.titleKey(song.title) == key
            }
            // The same recording can be on another release as well.
            guard let song = found.first(where: { $0.albumID == track.albumID && fits($0) })
                    ?? found.first(where: { fits($0) && PlayerLyricsMatcher.sharesArtist($0.artist, track.artist) }) else { return track }
            taken.insert(song.id)
            videos[song.id] = track.id
            var own = track
            (own.id, own.isTrack, own.isOfficial) = (song.id, true, true)
            return own
        }
        return (result, videos)
    }

    /// The music video of a song, among the videos that a search found.
    static func video(ofSong title: String, by artist: String, duration: Double, in found: [PlayerMusicSong]) -> PlayerMusicSong? {
        let mark = PlayerSongMark(title: title, artist: artist)
        return found.first { video in
            video.isOfficial && !video.isTrack
                && PlayerLyricsMatcher.sharesArtist(video.artist, artist)
                && PlayerLyricsMatcher.isVariant(video.title) == PlayerLyricsMatcher.isVariant(title)
                && (duration <= 0 || video.duration <= 0 || (duration * 0.7...duration * 1.6).contains(video.duration))
                && PlayerSongMark(title: video.title, artist: video.artist).isSameSong(as: mark)
        }
    }

    /// The artist that somebody means by a name.
    static func artist(named name: String, in found: [PlayerMusicArtist]) -> PlayerMusicArtist? {
        let key = PlayerLyricsMatcher.key(name)
        return found.first { PlayerLyricsMatcher.key($0.name) == key }
            ?? found.first { PlayerLyricsMatcher.artistKeys(name).contains(PlayerLyricsMatcher.key($0.name)) }
    }
}
