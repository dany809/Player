//
//  LinkVideoResolver.swift
//  Yattee
//
//  Turns a link into a video and its streams.
//  Shared by the Open Link sheet and URL scheme actions.
//

import Foundation

@MainActor
struct LinkVideoResolver {
    let appEnvironment: AppEnvironment

    /// Resolves a link to a playable video with its streams, captions and
    /// storyboards: YouTube through the matching source, direct media
    /// as-is, anything else through Yattee Server's extraction.
    func resolve(_ url: URL) async throws -> (Video, [Stream], [Caption], [Storyboard]) {
        let router = URLRouter()
        let destination = router.route(url)

        switch destination {
        case .video(let source, _):
            guard case .id(let videoID) = source else {
                throw LinkResolveError.notAVideo
            }
            // YouTube - use content-aware instance selection
            guard let instance = appEnvironment.instancesManager.instance(for: videoID.source) else {
                return (try await self.video(videoID), [], [], [])
            }
            let (video, streams, captions, storyboards) = try await appEnvironment.contentService
                .videoWithStreamsAndCaptionsAndStoryboards(
                    id: videoID.videoID,
                    instance: instance
                )
            return (video, streams, captions, storyboards)

        case .directMedia(let mediaURL):
            // Direct media URL - no extraction needed, no captions/storyboards
            let video = DirectMediaHelper.createVideo(from: mediaURL)
            let stream = DirectMediaHelper.createStream(from: mediaURL)
            return (video, [stream], [], [])

        case .externalVideo, nil:
            // YouTube pages that hold no video route nowhere; say so instead
            // of asking for an extraction that can only fail
            if destination == nil, router.isYouTubeHost(url.host) {
                throw LinkResolveError.unsupportedYouTubeLink
            }
            // A file mpv plays as-is needs no extraction, no captions/storyboards
            if let probe = await DirectMediaProbe.probe(url) {
                let video = DirectMediaHelper.createVideo(from: url, probe: probe)
                let stream = DirectMediaHelper.createStream(from: url, probe: probe)
                return (video, [stream], [], [])
            }
            // External URL - use Yattee Server (doesn't support storyboards).
            // Without one, a YouTube link Yattee can't parse (clips, posts) is
            // simply unsupported - asking for a server would mislead.
            guard let instance = appEnvironment.instancesManager.yatteeServerInstance else {
                throw router.isYouTubeHost(url.host)
                    ? LinkResolveError.unsupportedYouTubeLink
                    : LinkResolveError.noYatteeServer
            }
            let (video, streams, captions) = try await appEnvironment.contentService
                .extractURL(url, instance: instance)
            return (video, streams, captions, [])

        default:
            throw LinkResolveError.notAVideo
        }
    }

    /// The video behind an ID. An iPhone without a server asks YouTube itself.
    func video(_ videoID: VideoID) async throws -> Video {
        if let instance = appEnvironment.instancesManager.instance(for: videoID.source) {
            return try await appEnvironment.contentService.video(id: videoID.videoID, instance: instance)
        }
        #if os(iOS)
        if case .global(let provider) = videoID.source, provider == ContentSource.youtubeProvider {
            return await PlayerDirectCatalog.details(of: videoID.videoID)
        }
        #endif
        throw LinkResolveError.noInstanceAvailable
    }

    /// Resolves a link to the screen that shows it: a video's details page
    /// (loaded here so a bad link fails before navigating), or the playlist
    /// screen, which loads its own content. A `?t=` timestamp is
    /// carried to the details page's Play.
    func resolveDestination(_ url: URL) async throws -> NavigationDestination {
        let router = URLRouter()
        let url = router.unwrapped(url)
        let startTime = router.parseTimestamp(url)

        func details(_ video: Video) -> NavigationDestination {
            var context = VideoQueueContext.single(video)
            context.linkStartTime = startTime
            return .video(.loaded(video), queueContext: context)
        }

        let destination = router.route(url)
        switch destination {
        case .video(.id(let videoID), _):
            return details(try await self.video(videoID))

        case .video(.loaded(let video), _):
            return details(video)

        case .directMedia, .externalVideo, nil:
            let (video, _, _, _) = try await resolve(url)
            return details(video)

        case .some(let destination):
            return destination
        }
    }

    /// Plays a video opened from a link. A watch link inside a playlist
    /// (`watch?v=X&list=Y`) plays it with the playlist queued around it;
    /// if the playlist can't be loaded, the video plays alone.
    func play(_ video: Video, from url: URL?, startTime: TimeInterval?) async {
        let router = URLRouter()
        if let url, appEnvironment.queueManager.isQueueEnabled,
           let listID = router.youTubePlaylistContext(router.unwrapped(url)) {
            let source = PlaylistSource.remote(.global(listID), instance: nil)
            if let playlist = try? await playlist(for: source),
               let index = playlist.videos.firstIndex(where: { $0.id.videoID == video.id.videoID }) {
                var videos = playlist.videos
                videos[index] = video
                appEnvironment.queueManager.playFromList(
                    videos: videos,
                    index: index,
                    queueSource: .playlist(playlistID: listID, continuation: nil),
                    sourceLabel: playlist.title,
                    startTime: startTime
                )
                return
            }
        }
        appEnvironment.playerService.openVideo(video, startTime: startTime, forceStartTime: startTime != nil)
    }

    /// Loads a remote playlist with its videos from the instance suited to it.
    func playlist(for source: PlaylistSource) async throws -> Playlist {
        guard case .remote(let playlistID, let instance, _, _) = source else {
            throw LinkResolveError.notAVideo
        }
        guard let instance = instance
                ?? playlistID.source.flatMap({ appEnvironment.instancesManager.playlistInstance(for: $0) }) else {
            throw LinkResolveError.noInstanceAvailable
        }
        return try await appEnvironment.contentService.playlist(id: playlistID.playlistID, instance: instance)
    }
}

// MARK: - Errors
enum LinkResolveError: LocalizedError {
    case noInstanceAvailable
    case noYatteeServer
    case notAVideo
    case unsupportedYouTubeLink

    var errorDescription: String? {
        switch self {
        case .noInstanceAvailable:
            return String(localized: "openLink.noInstance")
        case .noYatteeServer:
            return String(localized: "openLink.noYatteeServer")
        case .notAVideo:
            return String(localized: "openLink.notAVideo")
        case .unsupportedYouTubeLink:
            return String(localized: "openLink.unsupportedYouTubeLink")
        }
    }
}
