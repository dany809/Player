//
//  PlayerPlayLog.swift
//  Player
//
//  Which songs were really listened to, and for how long. The recap and the
//  mixes are made from it. It stays on this iPhone, in a file of its own, and
//  nothing is written while Incognito is on or songs aren't remembered.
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
    /// More than a year of a lot of music.
    private static let most = 20_000

    private var file: URL { .applicationSupportDirectory.appending(path: "Player/plays.json") }
    private var loaded: [PlayerPlay]?
    /// The song that is on, and what was heard of it so far.
    private var now: (song: Video, heard: Double, last: Double, began: Date)?
    /// Not in Incognito, and not when songs aren't remembered.
    var isAllowed: () -> Bool = { true }

    private enum Key { static let began = "player.plays.began", open = "player.plays.open" }

    private init() {}

    /// Every play, the oldest first.
    var plays: [PlayerPlay] {
        if loaded == nil { take(Self.read(file)) }
        return loaded ?? []
    }

    /// Reads the file off the main thread. A long log would hold up the start.
    func load() async {
        guard loaded == nil else { return }
        let file = file
        let read = await Task.detached(priority: .userInitiated) { Self.read(file) }.value
        if loaded == nil { take(read) }
    }

    private nonisolated static func read(_ file: URL) -> [PlayerPlay] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? Data(contentsOf: file)).flatMap { try? decoder.decode([PlayerPlay].self, from: $0) } ?? []
    }

    /// What was playing when the app was closed is the last one.
    private func take(_ read: [PlayerPlay]) {
        loaded = read
        guard let data = UserDefaults.standard.data(forKey: Key.open) else { return }
        UserDefaults.standard.removeObject(forKey: Key.open)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let open = try? decoder.decode(PlayerPlay.self, from: data) else { return }
        loaded?.append(open)
        save()
    }

    /// Before this, plays are only known from the history: the last one of each song.
    var began: Date? { UserDefaults.standard.object(forKey: Key.began) as? Date }

    /// Starts with what the history knows, once.
    func startIfNeeded(with history: () -> [PlayerPlay]) {
        guard began == nil else { return }
        UserDefaults.standard.set(Date(), forKey: Key.began)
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

    /// What is being heard, if it was listened to.
    private var listened: PlayerPlay? {
        guard let now, now.song.isOnYouTube, isAllowed(),
              now.heard >= Self.least || (now.song.duration > 0 && now.heard > now.song.duration * 0.6) else { return nil }
        return PlayerPlay(now.song, date: now.began, heard: now.heard.rounded())
    }

    /// The song is over, or another one starts.
    func finish() {
        let play = listened
        now = nil
        UserDefaults.standard.removeObject(forKey: Key.open)
        guard let play else { return }
        loaded = Array((plays + [play]).suffix(Self.most))
        save()
    }

    /// The app goes to the background, and iOS may end it there.
    func keepOpen() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        // Reads the log first, so that this isn't taken for an old one.
        _ = plays
        guard let play = listened, let data = try? encoder.encode(play) else { return }
        UserDefaults.standard.set(data, forKey: Key.open)
    }

    /// For the made-up songs of a test.
    func replace(with plays: [PlayerPlay]) {
        loaded = plays
        save()
    }

    // MARK: - Forgetting

    /// Forgets what the history forgets.
    func forget(where isGone: (PlayerPlay) -> Bool = { _ in true }) {
        let left = plays.filter { !isGone($0) }
        if let listened, isGone(listened) {
            now = nil
            UserDefaults.standard.removeObject(forKey: Key.open)
        }
        guard left.count != plays.count else { return }
        loaded = left
        save()
        PlayerMixes.shared.forget()
    }

    /// In order, and off the main thread.
    private func save() {
        guard let loaded else { return }
        let file = file
        Self.writing.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            guard let data = try? encoder.encode(loaded) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    private static let writing = DispatchQueue(label: "player.plays", qos: .utility)
}

extension AppEnvironment {
    /// The first time, the log starts with what the history knows, so that the
    /// mixes and the recap don't begin with nothing.
    func startPlayLog() {
        let settings = settingsManager
        PlayerPlayLog.shared.isAllowed = { !settings.incognitoModeEnabled && settings.saveWatchHistory }
        PlayerPlayLog.shared.startIfNeeded {
            dataManager.watchHistory(limit: 5000).compactMap { entry in
                let song = entry.toVideo()
                return song.isOnYouTube && !song.isLongMix ? PlayerPlay(song, date: entry.updatedAt, heard: entry.watchedSeconds) : nil
            }
        }
    }
}
