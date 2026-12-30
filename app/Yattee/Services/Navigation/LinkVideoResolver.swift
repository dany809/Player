//
//  LinkVideoResolver.swift
//  Player
//
//  Turns a link into the song behind it, and plays it.
//

import Foundation

@MainActor
struct LinkVideoResolver {
    let appEnvironment: AppEnvironment

    /// The song behind a link: one on YouTube, or a sound file.
    func song(at url: URL) async throws -> Video {
        let router = URLRouter()
        switch router.route(url) {
        case .video(let id): return await PlayerDirectCatalog.details(of: id.videoID)
        case .directMedia(let file): return DirectMediaHelper.createVideo(from: file)
        default: throw router.isYouTubeHost(url.host) ? LinkResolveError.unsupportedYouTubeLink : LinkResolveError.notAVideo
        }
    }

    /// Plays a song that was opened from a link. A link into a playlist plays
    /// it with the playlist around it.
    func play(_ song: Video, from url: URL?, startTime: TimeInterval?) async {
        let router = URLRouter()
        if let url, let listID = router.youTubePlaylistContext(router.unwrapped(url)),
           let list = try? await PlayerMusic.playlist(listID),
           let index = list.songs.firstIndex(where: { $0.id.videoID == song.id.videoID }) {
            appEnvironment.queueManager.playFromList(
                videos: list.songs, index: index, queueSource: .playlist(playlistID: listID, continuation: nil),
                sourceLabel: list.title, startTime: startTime
            )
            return
        }
        appEnvironment.playerService.openVideo(song, startTime: startTime, forceStartTime: startTime != nil)
    }
}

enum LinkResolveError: LocalizedError {
    case notAVideo
    case unsupportedYouTubeLink

    var errorDescription: String? {
        switch self {
        case .notAVideo: String(localized: "openLink.notAVideo")
        case .unsupportedYouTubeLink: String(localized: "openLink.unsupportedYouTubeLink")
        }
    }
}
