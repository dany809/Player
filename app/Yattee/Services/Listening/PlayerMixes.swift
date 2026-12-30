//
//  PlayerMixes.swift
//  Player
//
//  Playlists that make themselves from what is played and saved, new every day.
//

import Foundation

struct PlayerMix: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    /// What is in it, in a few words.
    let about: String
    let songs: [PlayerBackup.Song]

    static func == (one: PlayerMix, other: PlayerMix) -> Bool { one.id == other.id && one.songs.map(\.id) == other.songs.map(\.id) }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var videos: [Video] { songs.map(\.video) }
}

/// Chooses the songs. Apart from the app, so that it can be tested.
enum PlayerMixMaker {
    /// What was played most in the last month.
    static func onRepeat(_ plays: [PlayerPlay], now: Date = Date()) -> [PlayerPlay] {
        let recent = plays.filter { $0.date > now.addingTimeInterval(-30 * 86400) }
        return top(recent).filter { $0.count >= 2 }.prefix(30).map(\.play)
    }

    /// Songs that were loved, and then not played for a month. Another order every day.
    static func rediscover(_ plays: [PlayerPlay], favorites: [PlayerPlay], now: Date = Date()) -> [PlayerPlay] {
        let month = now.addingTimeInterval(-30 * 86400)
        let recent = Set(plays.lazy.filter { $0.date > month }.map(\.id))
        let old = top(plays.filter { $0.date <= month }).filter { $0.count >= 2 }.map(\.play)
        let saved = favorites.filter { $0.date <= month }
        var seen = recent, songs: [PlayerPlay] = []
        for song in old + saved where seen.insert(song.id).inserted { songs.append(song) }
        var random = PlayerDailyRandom(day: now)
        return Array(songs.shuffled(using: &random).prefix(30))
    }

    /// The artists that were heard most lately, each with a song to go on from.
    static func artists(_ plays: [PlayerPlay], now: Date = Date()) -> [(name: String, seed: PlayerPlay)] {
        let recent = plays.filter { $0.date > now.addingTimeInterval(-60 * 86400) }
        let named = Dictionary(grouping: recent) { PlayerSongText.artist($0.artist) }.filter { !$0.key.isEmpty && $0.value.count >= 3 }
        return named.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(3).compactMap { name, plays in
            top(plays).first.map { (name, $0.play) }
        }
    }

    private static func top(_ plays: [PlayerPlay]) -> [(play: PlayerPlay, count: Int)] {
        Dictionary(grouping: plays, by: \.id).values.map { (play: $0[$0.count - 1], count: $0.count) }
            // Always in one order, also when two were played as often and at once
            .sorted { ($0.count, $0.play.date, $0.play.id) > ($1.count, $1.play.date, $1.play.id) }
    }
}

/// The same numbers all day long, and others tomorrow.
struct PlayerDailyRandom: RandomNumberGenerator {
    private var state: UInt64

    init(day: Date, _ calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .dayOfYear], from: day)
        state = UInt64(parts.year ?? 0) &* 1000 &+ UInt64(parts.dayOfYear ?? 0) &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

@MainActor @Observable
final class PlayerMixes {
    static let shared = PlayerMixes()
    private(set) var mixes: [PlayerMix] = []
    private var made: Date?
    private var isMaking = false

    private var file: URL { .applicationSupportDirectory.appending(path: "Player/mixes.json") }
    private struct Saved: Codable { var made: Date; var mixes: [PlayerMix] }

    private init() {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        (mixes, made) = (saved.mixes, saved.made)
    }

    /// New ones once a day. Those that need a connection are tried again after a while.
    func refresh(_ environment: AppEnvironment) async {
        guard !isMaking, environment.settingsManager.incognitoModeEnabled != true else { return }
        let isWhole = mixes.contains { $0.id == "new" }
        if let made, Calendar.current.isDateInToday(made), !mixes.isEmpty, isWhole || Date().timeIntervalSince(made) < 20 * 60 { return }
        isMaking = true
        defer { isMaking = false }
        await PlayerPlayLog.shared.load()
        let plays = PlayerPlayLog.shared.plays
        let favorites = environment.dataManager.bookmarks(limit: 2000).map { PlayerPlay($0.toVideo(), date: $0.createdAt) }
        var new: [PlayerMix] = []
        func add(_ id: String, _ title: String, _ about: String, _ songs: [PlayerBackup.Song], least: Int = 5) {
            if songs.count >= least { new.append(PlayerMix(id: id, title: title, about: about, songs: songs)) }
        }
        add("repeat", String(localized: "On Repeat"), String(localized: "What you play most right now"), PlayerMixMaker.onRepeat(plays).map(\.song))
        let artists = PlayerMixMaker.artists(plays)

        // Songs that are new to this iPhone, close to what is played most
        let known = Set(plays.map(\.id)).union(favorites.map(\.id))
        let seeds = artists.map(\.seed) + favorites.prefix(3)
        var fresh: [[PlayerBackup.Song]] = []
        for seed in seeds.prefix(4) {
            let songs = await PlayerSongSuggestions.songs(like: seed.video).map(\.video)
            fresh.append(songs.filter { !known.contains($0.id.videoID) }.map { PlayerBackup.Song($0) })
        }
        var seen = Set<String>(), mixed: [PlayerBackup.Song] = []
        for place in 0..<20 {
            for list in fresh where list.indices.contains(place) && seen.insert(list[place].id).inserted { mixed.append(list[place]) }
        }
        add("new", String(localized: "New for You"), String(localized: "Songs you haven’t played yet"), Array(mixed.prefix(30)), least: 8)

        add("back", String(localized: "Back Again"), String(localized: "Songs you loved a while ago"),
            PlayerMixMaker.rediscover(plays, favorites: favorites).map(\.song))
        for artist in artists.prefix(2) {
            let songs = await PlayerSongSuggestions.songs(like: artist.seed.video).map { PlayerBackup.Song($0.video) }
            add("artist:" + artist.name, String(localized: "\(artist.name) Mix"), String(localized: "\(artist.name) and music like it"),
                Array(([artist.seed.song] + songs).prefix(30)), least: 8)
        }
        // Without a connection those from before stay.
        if fresh.allSatisfy(\.isEmpty) {
            new += mixes.filter { old in (old.id == "new" || old.id.hasPrefix("artist:")) && !new.contains { $0.id == old.id } }
        }
        guard !new.isEmpty else { return }
        (mixes, made) = (Self.withOwnCovers(new), Date())
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Saved(made: Date(), mixes: mixes)) { try? data.write(to: file, options: .atomic) }
    }

    /// A mix wears the cover of its first song. No two of them the same one.
    private static func withOwnCovers(_ mixes: [PlayerMix]) -> [PlayerMix] {
        var worn = Set<String>()
        return mixes.map { mix in
            var songs = mix.songs
            if let first = songs.firstIndex(where: { !worn.contains($0.id) && $0.cover != nil }), first > 0 { songs.insert(songs.remove(at: first), at: 0) }
            if let first = songs.first { worn.insert(first.id) }
            return PlayerMix(id: mix.id, title: mix.title, about: mix.about, songs: songs)
        }
    }

    func forget() {
        (mixes, made) = ([], nil)
        try? FileManager.default.removeItem(at: file)
    }
}

extension PlayerPlay {
    init(_ song: Video, date: Date, heard: Double = 0) {
        self.init(
            date: date, id: song.id.videoID, title: song.title, artist: song.author.name, artistID: song.author.id,
            cover: song.bestThumbnail?.url.absoluteString, length: song.duration, heard: heard
        )
    }

    var song: PlayerBackup.Song { .init(id: id, title: title, artist: artist, artistID: artistID, length: length, cover: cover, added: nil) }
}
