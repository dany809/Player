//
//  PlayerSongLengths.swift
//  Player
//
//  Fills in how long saved songs are. YouTube's search doesn't say it, so songs
//  that were saved from an older search have no length.
//

#if os(iOS)
import Foundation
import SwiftData

@MainActor
enum PlayerSongLengths {
    private static var isRunning = false
    /// Songs that YouTube was asked about since the app started.
    private static var asked = Set<String>()

    /// Looks up the lengths that are missing in Favorites and playlists.
    /// Returns whether there is something new to show.
    @discardableResult
    static func fillIn(_ data: DataManager) async -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        defer { isRunning = false }
        let missing = data.songsWithoutLength()
        guard !missing.isEmpty else { return false }
        // Songs that were played are known already.
        let played = data.playedLengths(of: missing)
        var hasNews = data.setLengths(played)
        let unknown = missing.subtracting(played.keys).subtracting(asked).sorted()
        for start in stride(from: 0, to: unknown.count, by: 50) {
            let some = Array(unknown[start..<min(start + 50, unknown.count)])
            let found = await PlayerDirectCatalog.lengths(of: some)
            // No answer at all: no key or no connection. Try again another time.
            guard !found.isEmpty else { break }
            asked.formUnion(some)
            if data.setLengths(found) { hasNews = true }
        }
        return hasNews
    }
}

extension DataManager {
    /// YouTube IDs of saved songs without a length.
    func songsWithoutLength() -> Set<String> {
        let saved = FetchDescriptor<Bookmark>(predicate: #Predicate { $0.duration == 0 && $0.sourceRawValue == "global" })
        let listed = FetchDescriptor<LocalPlaylistItem>(predicate: #Predicate { $0.duration == 0 && $0.sourceRawValue == "global" })
        let ids = ((try? modelContext.fetch(saved)) ?? []).filter { !$0.isLive }.map(\.videoID)
            + ((try? modelContext.fetch(listed)) ?? []).filter { !$0.isLive }.map(\.videoID)
        return Set(ids)
    }

    /// The lengths that playing these songs has shown.
    func playedLengths(of ids: Set<String>) -> [String: Double] {
        let played = FetchDescriptor<WatchEntry>(predicate: #Predicate { $0.duration > 0 })
        let known = ((try? modelContext.fetch(played)) ?? []).filter { ids.contains($0.videoID) }
        return Dictionary(known.map { ($0.videoID, $0.duration) }, uniquingKeysWith: { first, _ in first })
    }

    /// Stores lengths where there is none yet. Returns whether anything changed.
    func setLengths(_ lengths: [String: Double]) -> Bool {
        let lengths = lengths.filter { $0.value > 0 }
        guard !lengths.isEmpty else { return false }
        var favorites = 0, listed = 0
        for song in (try? modelContext.fetch(FetchDescriptor<Bookmark>(predicate: #Predicate { $0.duration == 0 }))) ?? [] {
            guard let length = lengths[song.videoID] else { continue }
            song.duration = length
            cloudKitSync?.queueBookmarkSave(song)
            favorites += 1
        }
        for song in (try? modelContext.fetch(FetchDescriptor<LocalPlaylistItem>(predicate: #Predicate { $0.duration == 0 }))) ?? [] {
            guard let length = lengths[song.videoID] else { continue }
            song.duration = length
            listed += 1
        }
        guard favorites + listed > 0 else { return false }
        save()
        if favorites > 0 { NotificationCenter.default.post(name: .bookmarksDidChange, object: nil) }
        if listed > 0 { NotificationCenter.default.post(name: .playlistsDidChange, object: nil) }
        return true
    }
}
#endif
