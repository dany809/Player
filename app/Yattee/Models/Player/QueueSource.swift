//
//  QueueSource.swift
//  Yattee
//
//  Tracks the origin of queued videos for continuation loading.
//

import Foundation

/// Tracks the origin of queued videos for continuation loading.
enum QueueSource: Codable, Equatable, Hashable, Sendable {
    /// The ID of Favorites in `library`.
    static let favorites = "favorites"

    /// Videos from a playlist.
    case playlist(playlistID: String, continuation: String?)

    /// Videos from search results.
    case search(query: String, continuation: String?)

    /// Manually added individual videos (no continuation).
    case manual

    /// Favorites (`favorites`) or a playlist of one's own, by its ID. Without an ID
    /// it is a part of one, such as what a search in Favorites found.
    case library(id: String)

    /// Videos from a media browser folder (WebDAV/SMB/local folder).
    /// Folder contents are loaded upfront, so no continuation is needed.
    case mediaBrowser(sourceID: UUID, folderPath: String)

    /// Whether this source supports loading more items.
    var supportsContinuation: Bool {
        switch self {
        case .playlist(_, let continuation),
             .search(_, let continuation):
            return continuation != nil
        case .manual, .library, .mediaBrowser:
            return false
        }
    }

    /// The continuation token, if available.
    var continuation: String? {
        switch self {
        case .playlist(_, let continuation),
             .search(_, let continuation):
            return continuation
        case .manual, .library, .mediaBrowser:
            return nil
        }
    }

    /// Returns a new QueueSource with an updated continuation token.
    func withContinuation(_ newContinuation: String?) -> QueueSource {
        switch self {
        case .playlist(let playlistID, _):
            return .playlist(playlistID: playlistID, continuation: newContinuation)
        case .search(let query, _):
            return .search(query: query, continuation: newContinuation)
        case .manual, .library, .mediaBrowser:
            return self // Nothing to go on with
        }
    }

    /// The content source for this queue source, used for instance selection.
    /// Returns nil for sources that don't use API-based continuation (manual, mediaBrowser).
    var contentSource: ContentSource? {
        switch self {
        case .playlist, .search:
            // Playlists and search are YouTube content
            return .global(provider: ContentSource.youtubeProvider)
        case .manual, .library, .mediaBrowser:
            return nil
        }
    }
}
