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

    /// What the app finds in LRCLIB.
    static func lrclib(_ song: PlayerMusicSong) -> PlayerLyrics {
        typealias M = PlayerLyricsMatcher
        let names = Array(M.names(title: song.title, channel: song.artist).prefix(3))
        guard let first = names.first else { return .missing }
        var fallback: PlayerLyrics?
        let exact = get("https://lrclib.net/api/get", ["track_name": first.song, "artist_name": first.artist, "duration": String(Int(song.duration.rounded()))])
        if exact.status == 200, let record = try? JSONDecoder().decode(PlayerLyricsRecord.self, from: exact.data) {
            let found = M.best(in: [record], for: names, duration: song.duration, isVariant: M.isVariant(song.title))
            if case .synced = found { return found ?? .missing }
            fallback = found
        }
        for name in names {
            let answer = get("https://lrclib.net/api/search", ["track_name": M.searchTitle(name.song), "artist_name": name.artist])
            let records = (try? JSONDecoder().decode([PlayerLyricsRecord].self, from: answer.data)) ?? []
            if let found = M.best(in: records, for: names, duration: song.duration, isVariant: M.isVariant(song.title)) { return found }
        }
        return fallback ?? .missing
    }

    static func kind(_ lyrics: PlayerLyrics) -> String {
        switch lyrics {
        case .synced: "lines"
        case .plain: "plain"
        case .instrumental: "instrumental"
        case .missing: "none"
        }
    }

    /// Asks Lastwave Lyrics and decides the way the app does.
    static func main() {
        typealias M = PlayerLyricsMatcher
        var before = [String: Int](), after = [String: Int](), total = 0
        for words in CommandLine.arguments.dropFirst() {
            guard let seed = firstSong(words) else { print("no song for \(words)"); continue }
            let all = PlayerSongRadio.songs(in: send(PlayerSongRadio.request(like: seed)).data)
            let songs = Array((all.prefix(1) + PlayerSongRadio.suggestions(from: all, for: seed)).prefix(14))
            print("\n== \(words)")
            for song in songs {
                total += 1
                let known = lrclib(song)
                before[kind(known), default: 0] += 1
                let names = Array(M.names(title: song.title, channel: song.artist).prefix(2))
                var result = kind(known), note = ""
                for name in names {
                    let answer = get("https://clashgram.org/v1/lyrics", ["title": name.song, "artist": name.artist, "duration": String(Int(song.duration.rounded()))])
                    guard answer.status == 200, let timed = try? JSONDecoder().decode(PlayerTimedSong.self, from: answer.data) else { note = "Lastwave \(answer.status)"; continue }
                    guard let lines = M.lines(in: timed, for: names, duration: song.duration, isVariant: M.isVariant(song.title)) else { note = "another recording"; continue }
                    let real = M.hasTimedWords(timed)
                    let gap: String = {
                        guard case .synced(let theirs) = known else { return "-" }
                        let place = Dictionary(theirs.map { (M.key($0.text), $0.time) }, uniquingKeysWith: { first, _ in first })
                        let gaps = lines.compactMap { line in place[M.key(line.text)].map { line.time - $0 } }.sorted()
                        return gaps.isEmpty ? "no equal lines" : String(format: "%+.2f s over %d lines", gaps[gaps.count / 2], gaps.count)
                    }()
                    if !M.agrees(lines, with: known) { note = "DISAGREES, \(gap)" }
                    else if case .synced = known, !real { note = "lines only, LRCLIB stays, \(gap)" }
                    else { result = real ? "words" : "lines"; note = "\(lines.count) lines, \(gap)" }
                    break
                }
                after[result, default: 0] += 1
                print("  \(Int(song.duration))s \(song.title) | \(song.artist): \(kind(known)) -> \(result)  (\(note))")
                Thread.sleep(forTimeInterval: 0.9)
            }
        }
        print("\nSongs \(total)\nWith LRCLIB alone: \(before)\nThe way the app does it now: \(after)")
    }
}
