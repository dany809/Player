//
//  PlayerLyricsMatcher.swift
//  Player
//
//  Finds the right lyrics for a video title. Foundation only, so
//  validation/LyricsTests.swift can compile and run it on its own.
//

import Foundation

struct PlayerLyricLine: Identifiable, Equatable, Sendable {
    let id: Int
    let time: Double
    let text: String
}

enum PlayerLyrics: Equatable, Sendable {
    /// Timed lines, only used when the recording lengths agree.
    case synced([PlayerLyricLine])
    case plain(String)
    case instrumental
    case missing
}

/// One LRCLIB record.
struct PlayerLyricsRecord: Decodable, Sendable {
    var trackName: String?
    var artistName: String?
    var duration: Double?
    var instrumental: Bool?
    var plainLyrics: String?
    var syncedLyrics: String?
}

struct PlayerSongName: Equatable, Sendable {
    var song: String
    var artist: String
}

enum PlayerLyricsMatcher {
    /// Words that describe the upload rather than the song.
    private static let noise = #"(official|oficial|officiel|video|videoclip|clip|audio|lyrics?|letra|visuali[sz]er|remaster(ed)?|explicit|colou?r coded|full album|hd|hq|4k|8k|m/?v|prod\.?|premiere|הקליפ|קליפ|רשמי|הרשמי|מילים)"#

    /// Words that mean this is a different performance, so timing can't be trusted.
    private static let variant = #"(?i)\b(live|remix|cover|sped[ -]?up|slowed|reverb|nightcore|acoustic|karaoke|8d|mashup|session|extended)\b"#

    // MARK: - Names

    static func isVariant(_ title: String) -> Bool {
        title.range(of: variant, options: .regularExpression) != nil
    }

    /// The title without "(Official Video)" and similar.
    static func cleanTitle(_ title: String) -> String {
        var text = replace(title, #"(?i)\s*[\(\[\{【][^\)\]\}】]*(?<![\p{L}])"# + noise + #"(?![\p{L}])[^\)\]\}】]*[\)\]\}】]"#, "")
        // "Song | Official Video" and "Song // Lyrics"
        let parts = replace(text, #"\s*(\||//|•)\s*"#, "\u{1}").components(separatedBy: "\u{1}")
        if parts.count > 1 {
            let kept = parts.filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
                    && $0.range(of: #"(?i)(?<![\p{L}])"# + noise + #"(?![\p{L}])"#, options: .regularExpression) == nil
            }
            text = kept.first ?? parts[0]
        }
        // A trailing "- Video" or "Official Video" with no brackets
        text = replace(text, #"(?i)\s+[-–—]\s+(official\s+)?(music\s+|lyrics?\s+)?(video|audio|visuali[sz]er)\s*$"#, "")
        text = replace(text, #"(?i)\s+(official\s+(music\s+|lyrics?\s+)?|music\s+|lyrics?\s+)(video|audio|visuali[sz]er)\s*$"#, "")
        let trimmed = trim(text)
        return trimmed.isEmpty ? trim(title) : trimmed
    }

    /// The channel without "- Topic", "VEVO" and similar.
    static func cleanChannel(_ channel: String) -> String {
        var text = replace(channel, #"(?i)\s*-\s*topic$"#, "")
        text = replace(text, #"(?i)\s*vevo$"#, "")
        text = replace(text, #"(?i)\s+(official|music|tv|channel)(\s+channel)?$"#, "")
        let trimmed = trim(text)
        return trimmed.isEmpty ? trim(channel) : trimmed
    }

    /// Likely readings of a title, best first.
    static func names(title: String, channel: String) -> [PlayerSongName] {
        let clean = cleanTitle(title)
        let owner = cleanChannel(channel)
        var result: [PlayerSongName] = []

        func add(_ song: String, _ artist: String) {
            let name = PlayerSongName(song: withoutFeature(song), artist: withoutFeature(artist))
            guard !key(name.song).isEmpty, !key(name.artist).isEmpty, !result.contains(name) else { return }
            result.append(name)
        }

        if let dash = clean.range(of: #"\s+[-–—]\s+|\s*[–—]\s*"#, options: .regularExpression) {
            let left = String(clean[..<dash.lowerBound])
            let right = String(clean[dash.upperBound...])
            if sharesArtist(right, owner), !sharesArtist(left, owner) {
                add(left, right)
                add(right, left)
            } else {
                add(right, left)
                add(left, right)
            }
        } else if let quoted = clean.range(of: #"(?<=\s)["“'‘「『][^"“”‘’「」『』]{2,}["”'’」』](?=\s|$)"#, options: .regularExpression),
                  quoted.lowerBound > clean.startIndex {
            let song = String(clean[quoted].dropFirst().dropLast())
            add(song, String(clean[..<quoted.lowerBound]))
        }
        add(clean, owner)
        return result
    }

    /// The title to show: no upload noise, and no artist when the channel already says it.
    static func displayTitle(title: String, channel: String) -> String {
        let clean = cleanTitle(title)
        guard let dash = clean.range(of: #"\s+[-–—]\s+"#, options: .regularExpression) else { return clean }
        let left = String(clean[..<dash.lowerBound])
        let right = trim(String(clean[dash.upperBound...]))
        return key(left) == key(cleanChannel(channel)) && !right.isEmpty ? right : clean
    }

    /// The title to search for, without brackets that a database may not carry.
    static func searchTitle(_ song: String) -> String {
        let short = trim(replace(withoutFeature(song), #"\s*[\(\[\{][^\)\]\}]*[\)\]\}]"#, " "))
        return short.isEmpty ? song : short
    }

    // MARK: - Matching

    /// Picks lyrics for the first reading that has a record with the same song
    /// and artist. The wrong lyrics are worse than none, so nothing is guessed.
    static func best(
        in records: [PlayerLyricsRecord],
        for names: [PlayerSongName],
        duration: Double,
        isVariant: Bool = false
    ) -> PlayerLyrics? {
        for name in names {
            let matches = records.filter { record in
                titleKey(record.trackName ?? "") == titleKey(name.song)
                    && sharesArtist(record.artistName ?? "", name.artist)
            }
            guard !matches.isEmpty else { continue }

            func gap(_ record: PlayerLyricsRecord) -> Double {
                guard duration > 0, let length = record.duration, length > 0 else { return .greatestFiniteMagnitude }
                return abs(length - duration)
            }
            let ordered = matches.sorted { gap($0) < gap($1) }
            let tolerance = isVariant ? 0.75 : 3.0

            for record in ordered where gap(record) <= tolerance {
                let lines = parse(record.syncedLyrics ?? "")
                if !lines.isEmpty { return .synced(lines) }
                if record.instrumental == true { return .instrumental }
            }
            for record in ordered {
                if let text = record.plainLyrics.map(trim), !text.isEmpty { return .plain(text) }
                let lines = parse(record.syncedLyrics ?? "")
                if !lines.isEmpty { return .plain(lines.map(\.text).joined(separator: "\n")) }
            }
            if matches.allSatisfy({ $0.instrumental == true }) { return .instrumental }
        }
        return nil
    }

    // MARK: - Timed lines

    /// Reads "[mm:ss.xx] words". A line may carry several times.
    static func parse(_ raw: String) -> [PlayerLyricLine] {
        guard let stamp = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#) else { return [] }
        var timed: [(time: Double, text: String)] = []
        for row in raw.components(separatedBy: .newlines) {
            let whole = NSRange(row.startIndex..., in: row)
            let found = stamp.matches(in: row, range: whole)
            guard let last = found.last, let end = Range(last.range, in: row)?.upperBound else { continue }
            let text = trim(String(row[end...]))
            for match in found {
                guard let m = Range(match.range(at: 1), in: row), let s = Range(match.range(at: 2), in: row),
                      let minutes = Double(row[m]),
                      let seconds = Double(row[s].replacingOccurrences(of: ":", with: ".")) else { continue }
                timed.append((minutes * 60 + seconds, text))
            }
        }
        timed.sort { $0.time < $1.time }

        // An empty line is a pause. Show it only when it lasts.
        var lines: [PlayerLyricLine] = []
        for (index, item) in timed.enumerated() {
            if item.text.isEmpty {
                let next = index + 1 < timed.count ? timed[index + 1].time : item.time
                guard next - item.time >= 4 else { continue }
            }
            lines.append(PlayerLyricLine(id: lines.count, time: item.time, text: item.text.isEmpty ? "♪" : item.text))
        }
        return lines.contains { $0.text != "♪" } ? lines : []
    }

    /// The line being sung at a time, or nil before the first one.
    static func activeLine(in lines: [PlayerLyricLine], at time: Double) -> Int? {
        var low = 0
        var high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= time + 0.15 { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? low - 1 : nil
    }

    /// Whether text reads right to left, going by its first letters.
    static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            return (0x0590...0x08FF).contains(scalar.value) || (0xFB1D...0xFEFC).contains(scalar.value)
        }
        return false
    }

    // MARK: - Keys

    /// Letters and digits only, without case or accents.
    static func key(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(folded.replacingOccurrences(of: "&", with: "and").filter { $0.isLetter || $0.isNumber })
    }

    /// The key of a title without brackets, features and "- Remastered 2011".
    static func titleKey(_ title: String) -> String {
        var text = withoutFeature(title)
        text = replace(text, #"\s*[\(\[\{][^\)\]\}]*[\)\]\}]"#, " ")
        text = replace(text, #"(?i)\s+[-–—]\s+[^-–—]*(remaster|version|edit|mono|stereo|single)[^-–—]*$"#, "")
        let short = key(text)
        return short.isEmpty ? key(title) : short
    }

    /// Whether two credits name at least one of the same artists.
    static func sharesArtist(_ first: String, _ second: String) -> Bool {
        let a = artistKeys(first)
        let b = artistKeys(second)
        return !a.isEmpty && !a.isDisjoint(with: b)
    }

    private static func artistKeys(_ credit: String) -> Set<String> {
        let split = replace(credit, #"(?i)\s*(,|&|;|/|\+|\s+x\s+|\s+and\s+|\s+with\s+|\(?\bfeat\.?\s|\(?\bft\.?\s)\s*"#, "\u{1}")
        var keys = Set(split.components(separatedBy: "\u{1}").map(key).filter { !$0.isEmpty })
        let whole = key(credit)
        if !whole.isEmpty { keys.insert(whole) }
        // "The Beatles" and "Beatles"
        for item in keys where item.hasPrefix("the") && item.count > 5 { keys.insert(String(item.dropFirst(3))) }
        return keys
    }

    // MARK: - Text

    private static func withoutFeature(_ text: String) -> String {
        trim(replace(text, #"(?i)\s*[\(\[]?\s*\b(feat|ft|featuring)\b\.?\s.*$"#, ""))
    }

    private static func replace(_ text: String, _ pattern: String, _ with: String) -> String {
        text.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }

    private static func trim(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
