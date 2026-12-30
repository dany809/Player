//
//  PlayerLyricsMatcher.swift
//  Player
//
//  Finds the right lyrics for a video title. Foundation only, so
//  validation/LyricsTests.swift can compile and run it on its own.
//

import Foundation

struct PlayerLyricLine: Identifiable, Equatable, Codable, Sendable {
    let id: Int
    let time: Double
    let text: String
    var words: [PlayerLyricWord] = []

    /// A pause between lines, shown as a mark instead of words.
    var isBreak: Bool { text == "♪" }
}

struct PlayerLyricWord: Equatable, Codable, Sendable {
    let text: String
    let start: Double
    let end: Double
    /// Some scripts, such as Chinese, have no spaces.
    var hasSpace = true
    var isRightToLeft = false
}

enum PlayerLyrics: Equatable, Codable, Sendable {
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

/// One Lastwave Lyrics record, which knows when each word is sung. Times are
/// in milliseconds.
struct PlayerTimedSong: Decodable, Sendable {
    struct Line: Decodable, Sendable {
        var start: Double
        var end: Double?
        var text: String
        /// A voice behind the main one.
        var isBg: Bool?
        var words: [Word]?
    }

    /// A word, or a syllable of one.
    struct Word: Decodable, Sendable {
        var text: String
        var start: Double
        var end: Double?
    }

    var title: String?
    var artist: String?
    var durationMs: Double?
    var lines: [Line]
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

    // MARK: - Songs timed word by word

    /// The lines of a record, if it is this song by this artist at this length.
    static func lines(
        in song: PlayerTimedSong,
        for names: [PlayerSongName],
        duration: Double,
        isVariant: Bool = false
    ) -> [PlayerLyricLine]? {
        guard duration > 0, let length = song.durationMs, abs(length / 1000 - duration) <= (isVariant ? 0.75 : 3),
              names.contains(where: { titleKey(song.title ?? "") == titleKey($0.song) && sharesArtist(song.artist ?? "", $0.artist) })
        else { return nil }
        let lines = lines(from: song.lines)
        // Words after the end belong to a longer recording.
        guard let last = lines.last, last.time < duration + 1 else { return nil }
        return lines
    }

    /// Whether most lines have the real time of each word.
    static func hasTimedWords(_ song: PlayerTimedSong) -> Bool {
        let lines = song.lines.filter { !key($0.text).isEmpty }
        return !lines.isEmpty && lines.filter { !timedWords($0).isEmpty }.count * 2 > lines.count
    }

    private static func lines(from rows: [PlayerTimedSong.Line]) -> [PlayerLyricLine] {
        let rows = rows.filter { !trim($0.text).isEmpty && $0.start >= 0 }.sorted { $0.start < $1.start }
        var lines: [PlayerLyricLine] = []
        var sungUntil = 0.0
        for (index, row) in rows.enumerated() {
            let start = row.start / 1000
            // A second voice may not push away the line that is being sung.
            if row.isBg == true, start < sungUntil - 0.2 { continue }
            let next = rows[(index + 1)...].first { $0.start > row.start && $0.isBg != true }.map { $0.start / 1000 }
            let text = trim(replace(row.text, #"\s+"#, " "))
            let real = timedWords(row)
            let end = row.end.map { $0 / 1000 }.flatMap { $0 > start + 0.1 ? $0 : nil }
            let words = real.isEmpty ? estimatedWords(text, from: start, to: [end, next].compactMap { $0 }.min()) : real
            if !lines.isEmpty, start - sungUntil >= 4 {
                lines.append(PlayerLyricLine(id: lines.count, time: sungUntil, text: "♪"))
            }
            lines.append(PlayerLyricLine(id: lines.count, time: start, text: text, words: words))
            sungUntil = max(sungUntil, words.last?.end ?? start, real.isEmpty ? 0 : min(end ?? 0, next ?? .greatestFiniteMagnitude))
        }
        return lines
    }

    /// The words of a line with their real times. A record may split them into
    /// syllables, so the times are carried over letter by letter. Empty when
    /// the timed words are not the ones in the line.
    private static func timedWords(_ row: PlayerTimedSong.Line) -> [PlayerLyricWord] {
        let given = (row.words ?? []).filter { !key($0.text).isEmpty }
        guard !given.isEmpty, zip(given, given.dropFirst()).allSatisfy({ $0.start <= $1.start }),
              key(given.map(\.text).joined()) == key(row.text) else { return [] }
        let limit = row.end.map { $0 / 1000 } ?? .greatestFiniteMagnitude

        var parts: [(from: Double, to: Double, start: Double, end: Double)] = []
        var place = 0.0
        for (index, piece) in given.enumerated() {
            let start = piece.start / 1000
            let letters = Double(key(piece.text).count)
            // Without an end, a word is held until the next one, but not through a pause.
            let next = index + 1 < given.count ? given[index + 1].start / 1000 : max(limit, start + 0.2)
            let end = piece.end.map { $0 / 1000 }.flatMap { $0 > start ? $0 : nil } ?? min(next, start + 0.5 + beats(piece.text) * 0.45)
            parts.append((place, place + letters, start, max(end, start + 0.04)))
            place += letters
        }
        func time(_ letter: Double, isEnd: Bool) -> Double {
            let part = (isEnd ? parts.first { letter <= $0.to } : parts.last { letter >= $0.from }) ?? parts[parts.count - 1]
            return part.start + (part.end - part.start) * min(1, max(0, (letter - part.from) / max(1, part.to - part.from)))
        }

        var words: [PlayerLyricWord] = []
        place = 0
        for piece in separated(replace(row.text, #"\s+"#, " ")) {
            let letters = Double(key(piece.text).count)
            let start = letters == 0 ? words.last?.end ?? parts[0].start : time(place, isEnd: false)
            let end = letters == 0 ? start : time(place + letters, isEnd: true)
            words.append(PlayerLyricWord(
                text: piece.text, start: start, end: max(end, start + 0.04),
                hasSpace: piece.hasSpace, isRightToLeft: isRightToLeft(piece.text)
            ))
            place += letters
        }
        return words
    }

    /// Whether what one database has goes with what the other one has. Two that
    /// differ can't both be right, and then the first one is kept.
    static func agrees(_ lines: [PlayerLyricLine], with other: PlayerLyrics) -> Bool {
        let theirs: [PlayerLyricLine]
        let text: String
        switch other {
        case .missing: return true
        case .instrumental: return false
        case .plain(let words): (theirs, text) = ([], words)
        case .synced(let timed): (theirs, text) = (timed, timed.map(\.text).joined(separator: "\n"))
        }
        func words(_ text: String) -> Set<String> {
            Set(text.split(whereSeparator: \.isWhitespace).map { key(String($0)) }.filter { !$0.isEmpty })
        }
        let mine = words(lines.map(\.text).joined(separator: "\n")), known = words(text)
        guard !mine.isEmpty, !known.isEmpty,
              Double(mine.intersection(known).count) >= 0.55 * Double(min(mine.count, known.count)) else { return false }

        // The same line has to come at the same time.
        func times(_ lines: [PlayerLyricLine]) -> [String: Double] {
            var once: [String: Double] = [:], often: Set<String> = []
            for line in lines where !line.isBreak {
                let name = key(line.text)
                if once.updateValue(line.time, forKey: name) != nil { often.insert(name) }
            }
            return once.filter { !often.contains($0.key) }
        }
        let place = times(theirs)
        let gaps = times(lines).compactMap { name, time in place[name].map { abs($0 - time) } }.sorted()
        return gaps.count < 3 || gaps[gaps.count / 2] <= 1.5
    }

    // MARK: - Timed lines

    /// Reads "[mm:ss.xx] words". A line may carry several times.
    static func parse(_ raw: String) -> [PlayerLyricLine] {
        guard let stamp = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#) else { return [] }
        var timed: [(time: Double, text: String, words: [PlayerLyricWord])] = []
        for row in raw.components(separatedBy: .newlines) {
            let whole = NSRange(row.startIndex..., in: row)
            let found = stamp.matches(in: row, range: whole)
            guard let last = found.last, let end = Range(last.range, in: row)?.upperBound else { continue }
            let tagged = String(row[end...])
            let text = trim(replace(replace(tagged, wordTag, " "), #"\s+"#, " "))
            // Word times belong to one pass of the line, not to its repeats.
            let words = found.count == 1 ? taggedWords(tagged) : []
            for match in found {
                guard let time = seconds(match, in: row) else { continue }
                timed.append((time, text, words))
            }
        }
        timed.sort { $0.time < $1.time }

        // An empty line is a pause. Show it only when it lasts.
        var lines: [PlayerLyricLine] = []
        for (index, item) in timed.enumerated() {
            let next = timed[(index + 1)...].first { $0.time > item.time }?.time
            if item.text.isEmpty {
                guard let next, next - item.time >= 4 else { continue }
                lines.append(PlayerLyricLine(id: lines.count, time: item.time, text: "♪"))
            } else {
                let words = item.words.isEmpty ? estimatedWords(item.text, from: item.time, to: next) : item.words
                lines.append(PlayerLyricLine(id: lines.count, time: item.time, text: item.text, words: words))
            }
        }
        return lines.contains { !$0.isBreak } ? lines : []
    }

    // MARK: - Timed words

    private static let wordTag = #"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>"#

    private static func seconds(_ match: NSTextCheckingResult, in row: String) -> Double? {
        guard let m = Range(match.range(at: 1), in: row), let s = Range(match.range(at: 2), in: row),
              let minutes = Double(row[m]), let seconds = Double(row[s].replacingOccurrences(of: ":", with: ".")) else { return nil }
        return minutes * 60 + seconds
    }

    /// Reads "<mm:ss.xx> word" pairs, which a few records carry.
    private static func taggedWords(_ row: String) -> [PlayerLyricWord] {
        guard row.contains("<"), let tag = try? NSRegularExpression(pattern: #"<(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)>"#) else { return [] }
        let found = tag.matches(in: row, range: NSRange(row.startIndex..., in: row))
        var words: [PlayerLyricWord] = []
        for (index, match) in found.enumerated() {
            guard let range = Range(match.range, in: row), let start = seconds(match, in: row) else { return [] }
            let following = index + 1 < found.count ? found[index + 1] : nil
            let limit = following.flatMap { Range($0.range, in: row)?.lowerBound } ?? row.endIndex
            let text = trim(String(row[range.upperBound..<limit]))
            guard !text.isEmpty else { continue }
            let end = following.flatMap { seconds($0, in: row) } ?? start + 0.4
            words.append(PlayerLyricWord(text: text, start: start, end: max(end, start + 0.05), isRightToLeft: isRightToLeft(text)))
        }
        // Words that jump back in time can't be trusted.
        return zip(words, words.dropFirst()).allSatisfy { $0.start <= $1.start } ? words : []
    }

    /// Shares a line's time between its words by how long each takes to sing.
    /// Most records only say when a line begins.
    static func estimatedWords(_ line: String, from start: Double, to end: Double?) -> [PlayerLyricWord] {
        let parts = separated(line)
        let weights = parts.map { (sung: 0.55 + beats($0.text), rest: rest(after: $0.text)) }
        let total = weights.reduce(0) { $0 + $1.sung + $1.rest }
        guard total > 0 else { return [] }
        let natural = total * 0.25
        var span = natural * 1.2
        if let end {
            // Singers stretch slow lines, but rarely fill the whole gap before the next one.
            let room = end - start
            span = min(room * 0.92, max(natural, min(room * 0.62, natural * 1.9)))
        }
        var time = start
        return zip(parts, weights).map { part, weight in
            let word = PlayerLyricWord(
                text: part.text, start: time, end: time + weight.sung * span / total,
                hasSpace: part.hasSpace, isRightToLeft: isRightToLeft(part.text)
            )
            time = word.end + weight.rest * span / total
            return word
        }
    }

    /// Splits at spaces, and between the characters of Chinese and Japanese.
    private static func separated(_ line: String) -> [(text: String, hasSpace: Bool)] {
        var parts: [(text: String, hasSpace: Bool)] = []
        for token in line.split(whereSeparator: \.isWhitespace) {
            var piece = ""
            for character in token {
                if isIdeograph(character), !piece.isEmpty, piece.contains(where: { $0.isLetter || $0.isNumber }) {
                    parts.append((piece, false))
                    piece = ""
                } else if let last = piece.last(where: { $0.isLetter || $0.isNumber }), isIdeograph(last), character.isLetter {
                    parts.append((piece, false))
                    piece = ""
                }
                piece.append(character)
            }
            if !piece.isEmpty { parts.append((piece, true)) }
        }
        return parts
    }

    private static func isIdeograph(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) }
    }

    /// Roughly how many syllables a word has.
    static func beats(_ word: String) -> Double {
        let plain = word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        guard !plain.isEmpty else { return 0.5 }
        if plain.contains(where: isIdeograph) { return Double(plain.count) }
        let vowels = Set("aeiouyаеёиоуыэюяіїєαεηιουω")
        var groups = 0
        var wasVowel = false
        for letter in plain {
            let isVowel = vowels.contains(letter)
            if isVowel, !wasVowel { groups += 1 }
            wasVowel = isVowel
        }
        if groups == 0 {
            // Hebrew and Arabic leave vowels out, and digits are read as words.
            let digits = plain.filter(\.isNumber).count
            return max(1, Double(plain.count - digits) / 2 + Double(digits) * 1.4)
        }
        if groups > 1, plain.hasSuffix("e"), !plain.hasSuffix("le") { groups -= 1 }
        return Double(groups)
    }

    /// A breath after punctuation.
    private static func rest(after word: String) -> Double {
        guard let last = word.last(where: { !"\"'”’)]".contains($0) }) else { return 0 }
        if ",;:،".contains(last) { return 0.8 }
        return ".!?…—".contains(last) ? 1.2 : 0
    }

    // MARK: - Reading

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

    static func isRightToLeft(_ lines: [PlayerLyricLine]) -> Bool {
        isRightToLeft(lines.first { !$0.isBreak }?.text ?? "")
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

    /// The names in a credit such as "Santan Dave & Central Cee".
    private static func artists(in credit: String) -> [String] {
        replace(credit, #"(?i)\s*(,|&|;|/|\+|\s+x\s+|\s+and\s+|\s+with\s+|\(?\bfeat\.?\s|\(?\bft\.?\s)\s*"#, "\u{1}")
            .components(separatedBy: "\u{1}").filter { !key($0).isEmpty }
    }

    /// What to look for in a database: the whole credit, and then its first
    /// artist, because a record often names only one of them.
    static func searchArtists(_ credit: String) -> [String] {
        guard let first = artists(in: credit).first, key(first) != key(credit) else { return [credit] }
        return [credit, trim(first)]
    }

    static func artistKeys(_ credit: String) -> Set<String> {
        var keys = Set(artists(in: credit).map(key))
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
