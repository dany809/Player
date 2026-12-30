//
//  PlayerBackup.swift
//  Player
//
//  What goes into a backup: favorites, playlists and settings. No history, no
//  searches, and never the search key.
//

import Foundation
import SwiftData

struct PlayerBackup: Codable, Sendable {
    struct Song: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var artist: String
        var artistID: String
        var length: Double
        var cover: String?
        var added: Date?
    }

    struct List: Codable, Sendable {
        var title: String
        var about: String?
        var songs: [Song]
    }

    struct Settings: Codable, Sendable {
        var theme: String?
        var accent: String?
        var customAccent: String?
        var wifiQuality: String?
        var mobileQuality: String?
        var haptics: Bool?
        var playsOnTap: Bool?
        var keepsHistory: Bool?
        var keepsSearches: Bool?
        var historyDays: Int?
        var songsOnHome: Int?
        var turnsForVideo: Bool?
        var sound: PlayerSoundChoices?
    }

    var app = "Player"
    var version = 1
    var made = Date()
    var favorites: [Song] = []
    var playlists: [List] = []
    var settings = Settings()

    var isEmpty: Bool { favorites.isEmpty && playlists.isEmpty }

    /// "120 favorites and 4 playlists"
    var summary: String {
        let favorites = favorites.count == 1 ? "1 favorite" : "\(favorites.count) favorites"
        let lists = playlists.count == 1 ? "1 playlist" : "\(playlists.count) playlists"
        return favorites + " and " + lists
    }

    enum Problem: LocalizedError {
        case notABackup, newerVersion
        var errorDescription: String? {
            switch self {
            case .notABackup: String(localized: "This isn’t a backup of Player.")
            case .newerVersion: String(localized: "This backup was made by a newer version of Player. Update the app first.")
            }
        }
    }

    func data(readable: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = readable ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys]
        return try encoder.encode(self)
    }

    static func read(_ data: Data) throws -> PlayerBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        struct Head: Decodable { var app: String?; var version: Int? }
        guard let head = try? decoder.decode(Head.self, from: data), head.app == "Player" else { throw Problem.notABackup }
        guard head.version ?? 1 <= 1 else { throw Problem.newerVersion }
        guard let backup = try? decoder.decode(PlayerBackup.self, from: data) else { throw Problem.notABackup }
        return backup
    }
}

extension PlayerBackup.Song {
    init(_ song: Video, added: Date? = nil) {
        self.init(
            id: song.id.videoID, title: song.title, artist: song.author.name, artistID: song.author.id, length: song.duration,
            cover: song.bestThumbnail?.url.absoluteString, added: added
        )
    }

    var video: Video {
        Video(
            id: .global(id), title: title, description: nil, author: Author(id: artistID, name: artist), duration: length,
            publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
            thumbnails: Thumbnail.fallbackChain(for: cover.flatMap(URL.init(string:))), isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
    }
}

// MARK: - Making one, and putting it back

extension AppEnvironment {
    func makeBackup() -> PlayerBackup {
        var backup = PlayerBackup()
        backup.favorites = dataManager.bookmarks(limit: 100_000)
            .map { ($0.toVideo(), $0.createdAt) }.filter { $0.0.isOnYouTube }.map { .init($0.0, added: $0.1) }
        backup.playlists = dataManager.playlists().map { list in
            .init(
                title: list.title, about: list.playlistDescription,
                songs: list.sortedItems.map { ($0.toVideo(), $0.addedAt) }.filter { $0.0.isOnYouTube }.map { .init($0.0, added: $0.1) }
            )
        }
        let settings = settingsManager
        backup.settings = .init(
            theme: settings.theme.rawValue, accent: settings.accentColor.rawValue,
            customAccent: UserDefaults.standard.string(forKey: settings.platformKey(.customAccentColor)),
            wifiQuality: settings.preferredQuality.rawValue, mobileQuality: settings.cellularQuality.rawValue,
            haptics: settings.hapticFeedbackEnabled, playsOnTap: UserDefaults.standard.object(forKey: "player.instantPlay") as? Bool,
            keepsHistory: settings.saveWatchHistory, keepsSearches: settings.saveRecentSearches,
            historyDays: settings.historyRetentionDays, songsOnHome: settings.homeSectionItemsLimit,
            turnsForVideo: settings.rotateToMatchAspectRatio, sound: PlayerSound.shared.choices
        )
        return backup
    }

    /// Adds what isn't there yet. Nothing that is there goes away. Returns how
    /// many favorites and playlists are new.
    @discardableResult
    func putBack(_ backup: PlayerBackup) -> (favorites: Int, playlists: Int) {
        let new = dataManager.putBack(backup)
        let old = backup.settings, settings = settingsManager
        if let theme = old.theme.flatMap(AppTheme.init(rawValue:)) { settings.theme = theme }
        if let custom = old.customAccent { settings.set(custom, for: .customAccentColor) }
        if let accent = old.accent.flatMap(AccentColor.init(rawValue:)) { settings.accentColor = accent }
        if let quality = old.wifiQuality.flatMap(VideoQuality.init(rawValue:)) { settings.preferredQuality = quality }
        if let quality = old.mobileQuality.flatMap(VideoQuality.init(rawValue:)) { settings.cellularQuality = quality }
        if let haptics = old.haptics { settings.hapticFeedbackEnabled = haptics }
        if let taps = old.playsOnTap { UserDefaults.standard.set(taps, forKey: "player.instantPlay") }
        if let keeps = old.keepsHistory { settings.saveWatchHistory = keeps }
        if let keeps = old.keepsSearches { settings.saveRecentSearches = keeps }
        if let days = old.historyDays { settings.historyRetentionDays = days }
        if let songs = old.songsOnHome { settings.homeSectionItemsLimit = min(20, max(3, songs)) }
        if let turns = old.turnsForVideo { settings.rotateToMatchAspectRatio = turns }
        if let sound = old.sound { PlayerSound.shared.choices = sound }
        settings.clearCache()
        return new
    }
}

extension DataManager {
    fileprivate func putBack(_ backup: PlayerBackup) -> (favorites: Int, playlists: Int) {
        var known = Set(allBookmarks().map(\.videoID)), favorites = 0
        var place = (allBookmarks().map(\.sortOrder).max() ?? -1) + 1
        // The oldest first, as they were added
        for song in backup.favorites.reversed() where !song.id.isEmpty && known.insert(song.id).inserted {
            let bookmark = Bookmark.from(video: song.video, sortOrder: place)
            if let added = song.added { bookmark.createdAt = added }
            modelContext.insert(bookmark)
            cachedBookmarkedVideoIDs.insert(song.id)
            place += 1
            favorites += 1
        }
        // A playlist with the same name gets the songs it lacks
        var playlists = 0
        let own = Dictionary(self.playlists().map { ($0.title, $0) }, uniquingKeysWith: { first, _ in first })
        for list in backup.playlists.reversed() {
            let playlist: LocalPlaylist
            if let same = own[list.title] { playlist = same } else {
                playlist = LocalPlaylist(title: list.title, description: list.about)
                modelContext.insert(playlist)
                playlists += 1
            }
            var songs = Set((playlist.items ?? []).map(\.videoID))
            for song in list.songs where !song.id.isEmpty && songs.insert(song.id).inserted { playlist.addVideo(song.video) }
        }
        save()
        NotificationCenter.default.post(name: .bookmarksDidChange, object: nil)
        NotificationCenter.default.post(name: .playlistsDidChange, object: nil)
        return (favorites, playlists)
    }
}
