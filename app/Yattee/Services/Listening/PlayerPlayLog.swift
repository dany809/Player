//
//  PlayerPlayLog.swift
//  Player
//
//  Which songs were really listened to, and for how long. The recap and the
//  mixes are made from it. It stays on this iPhone, in a file of its own, and
//  nothing is written while Incognito is on or the history is off.
//

import Foundation

struct PlayerPlay: Codable, Equatable, Sendable {
    var date: Date
    var id: String
    var title: String
    var artist: String
    var artistID: String
    var cover: String?
    var length: Double
    /// Seconds that were heard.
    var heard: Double

    var video: Video {
        PlayerBackup.Song(id: id, title: title, artist: artist, artistID: artistID, length: length, cover: cover, added: nil).video
    }
}

@MainActor
final class PlayerPlayLog {
    static let shared = PlayerPlayLog()
    /// Shorter than this wasn't listening.
    private static let least = 30.0
    /// About two years of a lot of music.
    private static let most = 30_000

    private var file: URL { .applicationSupportDirectory.appending(path: "Player/plays.json") }
    private var loaded: [PlayerPlay]?
    /// The song that is on, and what was heard of it so far.
    private var now: (song: Video, heard: Double, last: Double, began: Date)?
    var isAllowed: () -> Bool = { true }
    /// A new play is in the log.
    var onPlay: () -> Void = {}

    private init() {}

    /// Every play, the oldest first.
    var plays: [PlayerPlay] {
        if let loaded { return loaded }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let plays = (try? Data(contentsOf: file)).flatMap { try? decoder.decode([PlayerPlay].self, from: $0) } ?? []
        loaded = plays
        return plays
    }

    /// Before this, plays are only known from the history: one for each song.
    var began: Date? { UserDefaults.standard.object(forKey: "player.plays.began") as? Date }

    /// Starts with what the history knows, once.
    func startIfNeeded(with history: () -> [PlayerPlay]) {
        guard began == nil else { return }
        UserDefaults.standard.set(Date(), forKey: "player.plays.began")
        guard plays.isEmpty else { return }
        loaded = history().filter { $0.heard >= Self.least }.sorted { $0.date < $1.date }
        save()
    }

    /// Called as a song goes on. Only what really plays counts, not a jump.
    func hears(_ song: Video, at time: Double) {
        if now?.song.id != song.id {
            finish()
            now = (song, 0, time, Date())
            return
        }
        let step = time - (now?.last ?? time)
        // Going back to the start is another play of the same song.
        if step < -20, time < 5, now?.heard ?? 0 >= Self.least {
            finish()
            now = (song, 0, time, Date())
            return
        }
        now?.last = time
        if step > 0, step < 3 { now?.heard += step }
    }

    /// The song is over, or another one starts.
    func finish() {
        guard let played = now else { return }
        now = nil
        let song = played.song
        guard played.heard >= Self.least || (song.duration > 0 && played.heard > song.duration * 0.6), song.isOnYouTube, isAllowed() else { return }
        _ = plays
        loaded?.append(PlayerPlay(
            date: played.began, id: song.id.videoID, title: song.title, artist: song.author.name, artistID: song.author.id,
            cover: song.bestThumbnail?.url.absoluteString, length: song.duration, heard: played.heard.rounded()
        ))
        if let count = loaded?.count, count > Self.most { loaded?.removeFirst(count - Self.most) }
        save()
        onPlay()
    }

    func forget() {
        now = nil
        loaded = []
        save()
    }

    /// Forgets what the history forgets.
    func forget(since date: Date) {
        loaded = plays.filter { $0.date < date }
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let loaded, let data = try? encoder.encode(loaded) else { return }
        let file = file
        // In order, and off the main thread
        Self.writing.async {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    private static let writing = DispatchQueue(label: "player.plays", qos: .utility)
}

// MARK: - Recap

/// A month in music.
struct PlayerRecap: Hashable, Sendable {
    struct Top: Hashable, Sendable, Identifiable {
        let id: String
        let name: String
        let detail: String
        let covers: [URL]
        let plays: Int
        let minutes: Int
    }

    /// The first day of the month.
    let month: Date
    let minutes: Int
    let plays: Int
    let songs: [Top]
    let songCount: Int
    let artists: [Top]
    let artistCount: Int
    /// Songs that weren't played in the months before.
    let discoveries: Int
    /// 0…23, when most was heard.
    let hour: Int?
    let bestDay: Date?
    let bestDayMinutes: Int
    let days: Int

    static func start(of date: Date, _ calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    /// The months with enough music to tell something, the newest first.
    static func months(in plays: [PlayerPlay], _ calendar: Calendar = .current) -> [Date] {
        Dictionary(grouping: plays) { start(of: $0.date, calendar) }.filter { $0.value.count >= 5 }.keys.sorted(by: >)
    }

    init?(of month: Date, in all: [PlayerPlay], _ calendar: Calendar = .current) {
        guard let span = calendar.dateInterval(of: .month, for: month) else { return nil }
        let plays = all.filter { span.start <= $0.date && $0.date < span.end }
        guard !plays.isEmpty else { return nil }
        func minutes(_ plays: [PlayerPlay]) -> Int { Int((plays.reduce(0) { $0 + $1.heard } / 60).rounded()) }
        self.month = span.start
        self.minutes = minutes(plays)
        self.plays = plays.count

        let bySong = Dictionary(grouping: plays, by: \.id)
        songCount = bySong.count
        songs = bySong.map { id, plays in
            let song = plays[plays.count - 1]
            return Top(
                id: id, name: PlayerSongText.title(song.title, channel: song.artist), detail: PlayerSongText.artist(song.artist),
                covers: song.video.thumbnailURLsByQuality, plays: plays.count, minutes: minutes(plays)
            )
        }.sorted { ($0.plays, $0.minutes, $1.name) > ($1.plays, $1.minutes, $0.name) }

        // An artist is known by the name: the same one can have several channels.
        let byArtist = Dictionary(grouping: plays) { PlayerSongText.artist($0.artist) }.filter { !$0.key.isEmpty }
        artistCount = byArtist.count
        artists = byArtist.map { name, plays in
            let count = Set(plays.map(\.id)).count
            let favorite = Dictionary(grouping: plays, by: \.id).max { $0.value.count < $1.value.count }?.value.first
            return Top(
                id: name, name: name, detail: count == 1 ? "1 song" : "\(count) songs", covers: favorite?.video.thumbnailURLsByQuality ?? [],
                plays: plays.count, minutes: minutes(plays)
            )
        }.sorted { ($0.minutes, $0.plays, $1.name) > ($1.minutes, $1.plays, $0.name) }

        let before = Set(all.lazy.filter { $0.date < span.start }.map(\.id))
        discoveries = before.isEmpty ? 0 : bySong.keys.filter { !before.contains($0) }.count
        hour = Dictionary(grouping: plays) { calendar.component(.hour, from: $0.date) }
            .max { ($0.value.reduce(0) { $0 + $1.heard }, $1.key) < ($1.value.reduce(0) { $0 + $1.heard }, $0.key) }?.key
        let byDay = Dictionary(grouping: plays) { calendar.startOfDay(for: $0.date) }
        days = byDay.count
        let best = byDay.max { minutes($0.value) < minutes($1.value) }
        bestDay = best?.key
        bestDayMinutes = best.map { minutes($0.value) } ?? 0
    }
}
