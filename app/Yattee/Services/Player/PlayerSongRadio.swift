//
//  PlayerSongRadio.swift
//  Player
//
//  Songs that go with a song, as YouTube Music's radio picks them, and the
//  order in which Shuffle plays them. Foundation only, so
//  validation/SongRadioTests.swift can compile and run it without the app.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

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

    static func request(like videoID: String) -> URLRequest {
        PlayerMusicAnswer.request("next", [
            "enablePersistentPlaylistPanel": true, "isAudioOnly": true, "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
            "videoId": videoID, "playlistId": "RDAMVM" + videoID, "params": "wAEB"
        ])
    }

    /// Every song of an answer in its order. The first is the one asked about.
    static func songs(in data: Data) -> [PlayerMusicSong] {
        let list = PlayerMusicAnswer.box("playlistPanelRenderer", in: PlayerMusicAnswer.read(data))
        return (list?["contents"] as? [[String: Any]] ?? []).compactMap { row in
            // A song that also has a video can come wrapped together with it.
            let wrapped = (row["playlistPanelVideoWrapperRenderer"] as? [String: Any])?["primaryRenderer"] as? [String: Any]
            return ((wrapped ?? row)["playlistPanelVideoRenderer"] as? [String: Any]).flatMap(PlayerMusicAnswer.queued)
        }
    }

    /// "PT3M28S" and "P1DT2H"
    static func seconds(iso length: String) -> Double {
        guard let match = length.wholeMatch(of: #/P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?/#) else { return 0 }
        func number(_ part: Substring?) -> Double { part.flatMap { Double($0) } ?? 0 }
        return number(match.1) * 86400 + number(match.2) * 3600 + number(match.3) * 60 + number(match.4)
    }

    // MARK: - Choosing

    /// Songs that are not among those already known, and no song twice.
    static func fresh<Song>(_ songs: [Song], mark: (Song) -> PlayerSongMark, besides known: [PlayerSongMark]) -> [Song] {
        var known = known
        return songs.filter { song in
            let own = mark(song)
            guard !known.contains(where: { $0.isSameSong(as: own) }) else { return false }
            known.append(own)
            return true
        }
    }

    /// One song each, none twice, and none of them the song itself. Releases
    /// come before listeners' uploads, which are often not songs at all.
    static func suggestions(from songs: [PlayerMusicSong], for videoID: String) -> [PlayerMusicSong] {
        func mark(_ song: PlayerMusicSong) -> PlayerSongMark { PlayerSongMark(title: song.title, artist: song.artist) }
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
        // Their places, which move faster than the songs themselves: a list can be long.
        var left: [Int] = []
        for start in stride(from: 0, to: songs.count, by: max(1, window)) {
            left += (start..<min(songs.count, start + max(1, window))).shuffled(using: &generator)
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
            let next = left.prefix(12).firstIndex { names(artist(songs[$0])).isDisjoint(with: previous) } ?? 0
            let song = songs[left.remove(at: next)]
            previous = names(artist(song))
            result.append(song)
        }
        return result
    }
}
