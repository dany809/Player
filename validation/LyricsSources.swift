import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Asks both lyrics databases for the same songs and counts what they have.
/// Prints numbers only, never the words.
@main
struct LyricsSources {
    static let agent = "Player/5.0 (https://github.com/dany809/Player)"

    static func send(_ request: URLRequest) -> (status: Int, data: Data, retry: Double) {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result = (status: 0, data: Data(), retry: 0.0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            let http = response as? HTTPURLResponse
            result = (http?.statusCode ?? -1, data ?? Data(), Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0)
            if let error { print("  error: \(error.localizedDescription)") }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    static func get(_ address: String, _ query: [String: String]) -> (status: Int, data: Data) {
        var parts = URLComponents(string: address)!
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!, timeoutInterval: 20)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        for _ in 0..<3 {
            let answer = send(request)
            guard answer.status == 429 else { return (answer.status, answer.data) }
            print("  429, waits \(answer.retry) s")
            Thread.sleep(forTimeInterval: min(60, max(1, answer.retry)))
        }
        return (429, Data())
    }

    /// The first song YouTube Music finds.
    static func firstSong(_ words: String) -> String? {
        var request = PlayerSongRadio.request(like: "x")
        request.url = URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
        guard var body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] else { return nil }
        body = ["context": body["context"]!, "query": words, "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let text = String(decoding: send(request).data, as: UTF8.self)
        guard let found = text.range(of: #""videoId":"[\w-]{11}""#, options: .regularExpression) else { return nil }
        return String(text[found].dropFirst(11).dropLast())
    }

    /// What the app finds today.
    static func lrclib(_ song: PlayerRadioSong) -> (kind: String, tagged: Bool) {
        typealias M = PlayerLyricsMatcher
        let names = Array(M.names(title: song.title, channel: song.artist).prefix(3))
        guard let first = names.first else { return ("-", false) }
        func kind(_ found: PlayerLyrics?) -> String? {
            switch found {
            case .synced: "lines"
            case .plain: "plain"
            case .instrumental: "instr"
            default: nil
            }
        }
        var tagged = false
        var fallback: String?
        let exact = get("https://lrclib.net/api/get", ["track_name": first.song, "artist_name": first.artist, "duration": String(Int(song.duration.rounded()))])
        if exact.status == 200, let record = try? JSONDecoder().decode(PlayerLyricsRecord.self, from: exact.data) {
            tagged = record.syncedLyrics?.contains("<0") == true
            let found = M.best(in: [record], for: names, duration: song.duration, isVariant: M.isVariant(song.title))
            if case .synced = found { return ("lines", tagged) }
            fallback = kind(found)
        }
        for name in names {
            let answer = get("https://lrclib.net/api/search", ["track_name": M.searchTitle(name.song), "artist_name": name.artist])
            let records = (try? JSONDecoder().decode([PlayerLyricsRecord].self, from: answer.data)) ?? []
            if let found = kind(M.best(in: records, for: names, duration: song.duration, isVariant: M.isVariant(song.title))) { return (found, false) }
        }
        return (fallback ?? "-", false)
    }

    struct Found { var status: Int; var kind = "-"; var length = 0.0; var title = ""; var artist = ""; var lines = 0; var worded = 0; var source = "" }
    nonisolated(unsafe) static var samples: [Data] = []

    static func lastwave(_ query: [String: String]) -> Found {
        let answer = get("https://clashgram.org/v1/lyrics", query)
        guard answer.status == 200, let json = (try? JSONSerialization.jsonObject(with: answer.data)) as? [String: Any] else { return Found(status: answer.status) }
        let lines = json["lines"] as? [[String: Any]] ?? []
        let worded = lines.filter { !(($0["words"] as? [Any]) ?? []).isEmpty }.count
        if samples.count < 3, worded > 0 { samples.append(answer.data) }
        return Found(status: 200, kind: json["syncType"] as? String ?? "?", length: (json["durationMs"] as? Double ?? 0) / 1000,
                     title: json["title"] as? String ?? "", artist: json["artist"] as? String ?? "", lines: lines.count, worded: worded, source: json["source"] as? String ?? "?")
    }

    /// The shape of an answer, with every letter of the lyrics hidden.
    static func masked(_ value: Any, key: String = "") -> Any {
        if let list = value as? [Any] { return list.prefix(key == "words" ? 9 : 4).map { masked($0, key: key) } }
        if let map = value as? [String: Any] { return map.reduce(into: [String: Any]()) { $0[$1.key] = masked($1.value, key: $1.key) } }
        guard let text = value as? String, ["text", "romanized", "syncedLyrics", "plainLyrics"].contains(key) else { return value }
        return String(text.map { $0.isLetter ? "x" : $0 == " " ? "_" : $0 })
    }

    static func main() {
        var total = 0, now = [String: Int](), byID = [String: Int](), byName = [String: Int](), wrong = 0
        var gains = (lyrics: 0, timing: 0, words: 0), tagged = 0
        for words in CommandLine.arguments.dropFirst() {
            guard let seed = firstSong(words) else { print("no song for \(words)"); continue }
            let all = PlayerSongRadio.songs(in: send(PlayerSongRadio.request(like: seed)).data)
            let songs = Array((all.prefix(1) + PlayerSongRadio.suggestions(from: all, for: seed)).prefix(15))
            print("\n== \(words): \(songs.count) songs")
            for song in songs {
                total += 1
                let today = lrclib(song)
                now[today.kind, default: 0] += 1
                if today.tagged { tagged += 1 }
                let id = lastwave(["yt_id": song.id])
                let name = PlayerLyricsMatcher.names(title: song.title, channel: song.artist).first
                let other = lastwave(["title": name?.song ?? song.title, "artist": name?.artist ?? song.artist, "duration": String(Int(song.duration.rounded()))])
                byID[id.status == 200 ? id.kind : "\(id.status)", default: 0] += 1
                byName[other.status == 200 ? other.kind : "\(other.status)", default: 0] += 1
                // Would the app accept this answer for this song?
                func fits(_ found: Found) -> Bool {
                    found.status == 200 && PlayerLyricsMatcher.names(title: song.title, channel: song.artist).contains {
                        PlayerLyricsMatcher.titleKey(found.title) == PlayerLyricsMatcher.titleKey($0.song) && PlayerLyricsMatcher.sharesArtist(found.artist, $0.artist)
                    }
                }
                let best = [id, other].first { fits($0) && abs($0.length - song.duration) <= 3 }
                if other.status == 200, !fits(other) { wrong += 1 }
                if let best {
                    if today.kind == "-" { gains.lyrics += 1 }
                    if today.kind == "plain" { gains.timing += 1 }
                    if best.kind == "word" { gains.words += 1 }
                }
                func show(_ found: Found) -> String {
                    found.status == 200 ? "\(found.kind) \(found.worded)/\(found.lines) \(Int(found.length))s \(found.source)\(fits(found) ? "" : " NAMED \(found.title) | \(found.artist)")" : "\(found.status)"
                }
                print("  \(Int(song.duration))s \(song.title) | \(song.artist)\n      lrclib \(today.kind)\(today.tagged ? "+words" : "")   by id: \(show(id))   by name: \(show(other))")
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        print("\nSongs \(total)\nLRCLIB today: \(now), with word times \(tagged)\nLastWave by YouTube ID: \(byID)\nLastWave by name: \(byName), named differently \(wrong)")
        print("With LastWave as well: \(gains.lyrics) more songs with lyrics, \(gains.timing) more timed, \(gains.words) with real word times")
        for sample in samples {
            if let json = try? JSONSerialization.jsonObject(with: sample),
               let text = try? JSONSerialization.data(withJSONObject: masked(json), options: [.sortedKeys]) { print("\nSHAPE \(String(decoding: text, as: UTF8.self).prefix(2600))") }
        }
    }
}
