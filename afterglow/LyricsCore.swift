//  LyricsCore.swift
//  Yattee
//
//  Strict track identity and LRC parsing shared by the app and the CI tests.

import Foundation

struct LyricIdentity: Hashable, Sendable {
    let title: String
    let artist: String
    let duration: Double

    init?(title: String, artist: String, duration: Double) {
        guard duration.isFinite, (1...3600).contains(duration) else { return nil }
        var name = Self.cleaned(title)
        var by = Self.trim(artist.replacingOccurrences(
            of: #"(?i)(?:\s*[-–—]\s*topic|\s*vevo)\s*$"#, with: "", options: .regularExpression))
        // Only strip the performing artist if the uploader independently agrees.
        // A cover, remix, alternate edition, or featured credit stays distinctive.
        if let dash = name.range(of: #"\s+[-–—|]\s+"#, options: .regularExpression) {
            let prefix = Self.trim(String(name[..<dash.lowerBound]))
            if Self.key(by) == Self.key(prefix) {
                by = prefix
                name = Self.trim(String(name[dash.upperBound...]))
            }
        }
        guard !Self.key(name).isEmpty, !Self.key(by).isEmpty,
              name.count <= 200, by.count <= 150,
              !name.contains("://"), !by.contains("://"),
              !name.hasPrefix("/"), !by.hasPrefix("/") else { return nil }
        self.title = name
        self.artist = by
        self.duration = duration
    }

    private static func trim(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func cleaned(_ text: String) -> String {
        var result = trim(text)
        let noise = #"(?i)\s*(?:[-–—|]\s*|[\[(]\s*)(?:(?:official\s+)?(?:music\s+)?(?:lyric(?:s)?(?:\s+video)?|video|audio|visuali[sz]er)|(?:full\s+)?hd|hq|4k|1080p)(?:\s+(?:hd|hq|4k|1080p))?\s*[\])]?$"#
        while let mark = result.range(of: noise, options: .regularExpression) {
            result = trim(String(result[..<mark.lowerBound]))
        }
        return result
    }

    private static func key(_ raw: String) -> String {
        raw.lowercased().precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[^\p{L}\p{M}\p{N}+#&]+"#, with: "", options: .regularExpression)
    }

    var endpoint: URL? {
        var parts = URLComponents(string: "https://lrclib.net/api/search")
        parts?.queryItems = [URLQueryItem(name: "track_name", value: title),
                             URLQueryItem(name: "artist_name", value: artist)]
        if let query = parts?.percentEncodedQuery {
            parts?.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        }
        return parts?.url
    }

    func select(_ rows: [LyricRecord]) -> LyricDocument? {
        let matches = rows.filter {
            Self.key($0.trackName) == Self.key(title) &&
            Self.key($0.artistName) == Self.key(artist) &&
            abs($0.duration - duration) <= 2
        }
        guard !matches.contains(where: { $0.instrumental }) else { return nil }
        let documents = matches.compactMap { $0.document(limit: duration) }
        guard let first = documents.first else { return nil }
        // Albums and singles often repeat. Accept identical words only. If their
        // time maps disagree, keep the words and drop the disputed timing.
        let words = Self.key(first.text)
        guard !words.isEmpty, documents.allSatisfy({ Self.key($0.text) == words }) else { return nil }
        let timed = documents.filter { !$0.lines.isEmpty }
        if let best = timed.first, timed.allSatisfy({ $0.lines == best.lines }) { return best }
        return LyricDocument(text: first.text, lines: [])
    }
}

struct LyricRecord: Decodable, Sendable {
    let trackName: String
    let artistName: String
    let duration: Double
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?

    func document(limit: Double) -> LyricDocument? {
        let lines = LyricLine.parse(syncedLyrics ?? "", duration: limit)
        let plain = (plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if lines.isEmpty { return plain.isEmpty ? nil : LyricDocument(text: plain, lines: []) }
        return LyricDocument(text: lines.map(\.text).joined(separator: "\n"), lines: lines)
    }
}

struct LyricDocument: Sendable {
    let text: String
    let lines: [LyricLine]

    func active(at time: Double) -> Int? {
        guard time.isFinite else { return nil }
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            if lines[mid].time <= time { lower = mid + 1 } else { upper = mid }
        }
        return lower == 0 ? nil : lower - 1
    }
}

struct LyricLine: Equatable, Sendable {
    let time: Double
    let text: String

    static func parse(_ lrc: String, duration: Double) -> [Self] {
        guard !lrc.isEmpty, lrc.utf8.count < 256_000 else { return [] }
        let rows = lrc.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var offset = 0.0
        for row in rows where row.lowercased().hasPrefix("[offset:") && row.hasSuffix("]") {
            if let ms = Double(row.dropFirst(8).dropLast()), ms.isFinite { offset = ms / 1000 }
        }
        var lines: [Self] = []
        for row in rows {
            var rest = row[...]
            var times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let fields = rest[rest.startIndex..<end].dropFirst().split(separator: ":", omittingEmptySubsequences: false)
                guard fields.count == 2, let m = Int(fields[0]), (0...60).contains(m),
                      let s = Double(fields[1]), s.isFinite, (0..<60).contains(s) else { break }
                times.append(max(0, Double(m * 60) + s - offset))
                rest = rest[rest.index(after: end)...]
            }
            guard !times.isEmpty else { continue }
            let words = String(rest).replacingOccurrences(of: #"<\d+:\d+(?:\.\d+)?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { continue }
            guard lines.count + times.count < 4000, times.allSatisfy({ $0 < duration }) else { return [] }
            for time in times { lines.append(Self(time: time, text: words)) }
        }
        var merged: [Self] = []
        for line in lines.sorted(by: { $0.time < $1.time }) {
            if let previous = merged.last, previous.time == line.time {
                if previous.text != line.text {
                    merged[merged.count-1] = Self(time: line.time, text: previous.text + "\n" + line.text)
                }
            } else { merged.append(line) }
        }
        return merged
    }
}
