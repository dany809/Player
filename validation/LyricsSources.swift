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

    /// What the search of the app finds.
    static func songs(_ words: String) -> [PlayerMusicSong] {
        PlayerMusicCatalog.songs(in: send(PlayerMusicCatalog.search(words, .songs)).data).items
    }

    /// Another name of the artist, which YouTube Music knows by their ID.
    static func otherName(_ song: PlayerMusicSong) -> String? {
        guard let id = song.artistID, id.hasPrefix("UC") else { return nil }
        let name = names[id] ?? PlayerMusicCatalog.artistPage(id, in: send(PlayerMusicCatalog.page(PlayerMusicLink(id: id))).data)?.artist.name ?? ""
        names[id] = name
        return name.isEmpty || PlayerLyricsMatcher.sharesArtist(name, song.artist) ? nil : name
    }
    nonisolated(unsafe) static var names: [String: String] = [:]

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
            for artist in M.searchArtists(name.artist) {
                let answer = get("https://lrclib.net/api/search", ["track_name": M.searchTitle(name.song), "artist_name": artist])
                let records = (try? JSONDecoder().decode([PlayerLyricsRecord].self, from: answer.data)) ?? []
                if let found = M.best(in: records, for: names, duration: song.duration, isVariant: M.isVariant(song.title)) { return found }
            }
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

    /// Asks Lastwave Lyrics too and decides the way the app does.
    static func find(_ song: PlayerMusicSong) -> (kind: String, note: String) {
        typealias M = PlayerLyricsMatcher
        let known = lrclib(song)
        let names = Array(M.names(title: song.title, channel: song.artist).prefix(2))
        for (title, artist) in names.flatMap({ name in M.searchArtists(name.artist).map { (name.song, $0) } }).prefix(3) {
            let answer = get("https://clashgram.org/v1/lyrics", ["title": title, "artist": artist, "duration": String(Int(song.duration.rounded()))])
            guard answer.status == 200, let timed = try? JSONDecoder().decode(PlayerTimedSong.self, from: answer.data) else { continue }
            guard let lines = M.lines(in: timed, for: names, duration: song.duration, isVariant: M.isVariant(song.title)) else { continue }
            let real = M.hasTimedWords(timed)
            let gap: String = {
                guard case .synced(let theirs) = known else { return "-" }
                let place = Dictionary(theirs.map { (M.key($0.text), $0.time) }, uniquingKeysWith: { first, _ in first })
                let gaps = lines.compactMap { line in place[M.key(line.text)].map { line.time - $0 } }.sorted()
                return gaps.isEmpty ? "no equal lines" : String(format: "%+.2f s over %d lines", gaps[gaps.count / 2], gaps.count)
            }()
            if !M.agrees(lines, with: known) { return (kind(known), "Lastwave DISAGREES, \(gap)") }
            if case .synced = known, !real { return (kind(known), "Lastwave has lines only, \(gap)") }
            return (real ? "words" : "lines", "Lastwave, \(gap)")
        }
        return (kind(known), "")
    }

    static func main() {
        var before = [String: Int](), after = [String: Int](), total = 0
        for words in CommandLine.arguments.dropFirst() {
            print("\n== \(words)")
            for song in songs(words).prefix(10) {
                total += 1
                let own = find(song)
                before[own.kind, default: 0] += 1
                var result = own, name = ""
                if own.kind == "none" || own.kind == "plain", let other = otherName(song),
                   let title = PlayerLyricsMatcher.names(title: song.title, channel: song.artist).first?.song {
                    var again = song
                    (again.title, again.artist, name) = (title, other, " as " + other)
                    let found = find(again)
                    if own.kind == "none" || found.kind == "lines" || found.kind == "words" { result = found }
                }
                after[result.kind, default: 0] += 1
                print("  \(Int(song.duration))s \(song.title) | \(song.artist): \(own.kind) -> \(result.kind)\(name)  \(result.note)")
                Thread.sleep(forTimeInterval: 0.9)
            }
        }
        print("\nSongs \(total)\nBy the name that the song has: \(before)\nAlso by the artist's other name: \(after)")
    }
}
