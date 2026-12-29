//
//  PlayerSongRadio.swift
//  Player
//
//  Songs that go with a song, as YouTube Music's radio picks them, and the
//  order in which Shuffle plays them. Foundation only, so
//  validation/SongRadioTests.swift can compile and run it on its own.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A song that YouTube Music suggests.
struct PlayerRadioSong: Equatable, Sendable {
    struct Picture: Equatable, Sendable {
        let url: URL
        let width: Int
        let height: Int
    }

    let id: String
    let title: String
    let artist: String
    let artistID: String?
    /// In seconds. 0 when it isn't known.
    let duration: Double
    /// Released by an artist or a label, not uploaded by a listener.
    let isOfficial: Bool
    let pictures: [Picture]
}

/// Tells a song from a video with dozens of songs in it.
enum PlayerSongFilter {
    /// Hardly any song is longer. What is longer is a mix, an album or a concert.
    static let longestSong = 15.0 * 60

    static func isMix(title: String, duration: Double) -> Bool {
        if duration > longestSong { return true }
        // At this length it is a song, even one called "Club Mix".
        if duration > 0, duration <= 10 * 60 { return false }
        return matches(title, #"\d+\s*\+?\s*(hours?|hrs?|h)|(one|two|three)\s+hours?|playlist|full\s+(album|ep|concert|set)|compilation|greatest\s+hits|best\s+songs|top\s*\d+|mega\s?mix|mixtape|mix\s*(20\d\d|vol\.?)|(dj|party|summer|workout|gym|chill|club|dance|house|rap|lofi|lo-fi)\s+mix|non[- ]?stop|(live|dj)\s+set|songs\s+(to|for|that|you)|שעה\s+של|שעות|מיקס|פלייליסט|האלבום\s+המלא|אוסף|ساعة|ساعات|كوكتيل|ميكس|сборник|микс|плейлист"#)
    }

    /// Whether somebody is looking for a long mix on purpose.
    static func asksForMix(_ query: String) -> Bool {
        matches(query, #"mix(es|tape)?|mega\s?mix|playlists?|hours?|\d+\s*h|albums?|compilation|concert|podcast|non[- ]?stop|medley|מיקס|פלייליסט|שעה|שעות|אלבום|הופעה|מחרוזת|ساعة|ساعات|كوكتيل|ميكس|حفلة|сборник|микс|плейлист|альбом|концерт"#)
    }

    private static func matches(_ text: String, _ words: String) -> Bool {
        text.range(of: #"(?i)(?<![\p{L}\d])("# + words + #")(?![\p{L}\d])"#, options: .regularExpression) != nil
    }
}

/// What tells one song from another, whoever uploaded it.
struct PlayerSongMark: Equatable, Sendable {
    /// The name of the song. There are two when a title can be read both ways,
    /// like "Paper Moon - Nova Lane" from a channel that is neither.
    let names: Set<String>
    /// The pieces of the title. "Paper Moon - Rue Remix" has two.
    let parts: Set<String>
    let whole: String

    init(title: String, artist: String) {
        typealias Matcher = PlayerLyricsMatcher
        let readings = Matcher.names(title: title, channel: artist)
        var names: Set<String> = []
        if let first = readings.first {
            names.insert(Matcher.titleKey(first.song))
            if readings.count > 2, !Matcher.sharesArtist(first.artist, Matcher.cleanChannel(artist)) {
                names.insert(Matcher.titleKey(readings[1].song))
            }
        }
        self.names = names.filter { !$0.isEmpty }
        let split = title.replacingOccurrences(
            of: #"(?i)\s+[-–—]\s+|\s*[–—|/:•\(\)\[\]\{\}"“”]\s*|\s+(feat|ft|featuring|prod)\b\.?\s*"#, with: "\u{1}", options: .regularExpression
        )
        parts = Set(split.components(separatedBy: "\u{1}").map(Matcher.key).filter { !$0.isEmpty })
        whole = Matcher.key(title)
    }

    /// Another upload, a remix, a cover, a live or a sped-up version counts as the same song.
    func isSameSong(as other: PlayerSongMark) -> Bool { isNamed(in: other) || other.isNamed(in: self) }

    private func isNamed(in other: PlayerSongMark) -> Bool {
        names.contains { other.parts.contains($0) || ($0.count >= 7 && other.whole.contains($0)) }
    }
}

enum PlayerSongRadio {
    // MARK: - YouTube Music

    static func request(like videoID: String, at date: Date = Date()) -> URLRequest {
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "UTC")
        day.dateFormat = "yyyyMMdd"
        let client = ["clientName": "WEB_REMIX", "clientVersion": "1.\(day.string(from: date)).01.00", "hl": "en"]
        let body: [String: Any] = [
            "context": ["client": client],
            "enablePersistentPlaylistPanel": true,
            "isAudioOnly": true,
            "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
            "videoId": videoID,
            "playlistId": "RDAMVM" + videoID,
            "params": "wAEB"
        ]
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/next?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.httpShouldHandleCookies = false
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        return request
    }

    /// Every song of an answer in its order. The first is the one asked about.
    static func songs(in data: Data) -> [PlayerRadioSong] {
        guard let answer = try? JSONSerialization.jsonObject(with: data),
              let list = find("playlistPanelRenderer", in: answer) as? [String: Any],
              let rows = list["contents"] as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            // A song that also has a video comes wrapped together with it.
            let wrapped = (row["playlistPanelVideoWrapperRenderer"] as? [String: Any])?["primaryRenderer"] as? [String: Any]
            return ((wrapped ?? row)["playlistPanelVideoRenderer"] as? [String: Any]).flatMap(song)
        }
    }

    private static func song(_ item: [String: Any]) -> PlayerRadioSong? {
        guard let id = item["videoId"] as? String, id.count == 11, item["unplayableText"] == nil else { return nil }
        let title = runs(item["title"]).map(text).joined()
        let kind = find("musicVideoType", in: item["navigationEndpoint"] ?? [:]) as? String ?? ""
        guard !title.isEmpty, !kind.hasSuffix("PODCAST_EPISODE") else { return nil }

        // "Artist & Other • Album • 2019" or "Artist • 20M views • 142K likes"
        var artist = ""
        var artistID: String?
        for run in runs(item["longBylineText"] ?? item["shortBylineText"]) {
            let piece = text(run)
            if piece.trimmingCharacters(in: .whitespaces) == "•" { break }
            artist += piece
            if artistID == nil { artistID = find("browseId", in: run) as? String }
        }
        let length = runs(item["lengthText"]).map(text).joined()
        let pictures = ((item["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] ?? []).compactMap { picture in
            (picture["url"] as? String).flatMap { URL(string: $0) }.map {
                PlayerRadioSong.Picture(url: $0, width: picture["width"] as? Int ?? 0, height: picture["height"] as? Int ?? 0)
            }
        }
        return PlayerRadioSong(
            id: id, title: title, artist: artist.trimmingCharacters(in: .whitespaces), artistID: artistID,
            duration: seconds(length), isOfficial: ["_ATV", "_OMV", "_SOURCE_MUSIC"].contains { kind.hasSuffix($0) },
            pictures: pictures
        )
    }

    /// "3:28" and "1:00:17"
    static func seconds(_ length: String) -> Double {
        let parts = length.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.count <= 3, !parts.contains(nil) else { return 0 }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    /// "PT3M28S" and "P1DT2H"
    static func seconds(iso length: String) -> Double {
        guard let match = length.wholeMatch(of: #/P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?/#) else { return 0 }
        func number(_ part: Substring?) -> Double { part.flatMap { Double($0) } ?? 0 }
        return number(match.1) * 86400 + number(match.2) * 3600 + number(match.3) * 60 + number(match.4)
    }

    private static func runs(_ value: Any?) -> [[String: Any]] {
        let value = value as? [String: Any]
        if let plain = value?["simpleText"] as? String { return [["text": plain]] }
        return value?["runs"] as? [[String: Any]] ?? []
    }

    private static func text(_ run: [String: Any]) -> String { run["text"] as? String ?? "" }

    /// The value of a key, wherever it is.
    private static func find(_ key: String, in value: Any) -> Any? {
        if let object = value as? [String: Any] {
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

    // MARK: - Choosing

    /// Songs that are not among those already known, and no song twice.
    static func fresh<Song>(_ songs: [Song], mark: (Song) -> PlayerSongMark, besides known: [PlayerSongMark]) -> [Song] {
        var known = known
        return songs.filter { song in
            let mark = mark(song)
            guard !known.contains(where: { $0.isSameSong(as: mark) }) else { return false }
            known.append(mark)
            return true
        }
    }

    /// One song each, none twice, and none of them the song itself. Releases
    /// come before listeners' uploads, which are often not songs at all.
    static func suggestions(from songs: [PlayerRadioSong], for videoID: String) -> [PlayerRadioSong] {
        func mark(_ song: PlayerRadioSong) -> PlayerSongMark { PlayerSongMark(title: song.title, artist: song.artist) }
        let single = songs.filter {
            $0.id != videoID && ($0.duration == 0 || $0.duration >= 45)
                && !PlayerSongFilter.isMix(title: $0.title, duration: $0.duration)
        }
        let released = single.filter(\.isOfficial)
        return fresh(
            released.count >= 12 ? released : released + single.filter { !$0.isOfficial },
            mark: mark, besides: songs.filter { $0.id == videoID }.map(mark)
        )
    }

    /// A fresh order each time. What fits best still comes first, and no artist
    /// plays twice in a row while there is somebody else.
    static func shuffled<Song>(
        _ songs: [Song], artist: (Song) -> String, after last: String = "", window: Int = 10,
        using generator: inout some RandomNumberGenerator
    ) -> [Song] {
        var left: [Song] = []
        for start in stride(from: 0, to: songs.count, by: max(1, window)) {
            left += songs[start..<min(songs.count, start + max(1, window))].shuffled(using: &generator)
        }
        // Each name is read once, because a playlist can be long.
        var read: [String: Set<String>] = [:]
        func names(_ credit: String) -> Set<String> {
            if let known = read[credit] { return known }
            let found = PlayerLyricsMatcher.artistKeys(credit)
            read[credit] = found
            return found
        }
        var result: [Song] = []
        var previous = names(last)
        while !left.isEmpty {
            let next = left.prefix(12).firstIndex { names(artist($0)).isDisjoint(with: previous) } ?? 0
            let song = left.remove(at: next)
            previous = names(artist(song))
            result.append(song)
        }
        return result
    }
}
