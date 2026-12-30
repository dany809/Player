//
//  PlayerMusicSong+Video.swift
//  Player
//
//  Songs from YouTube Music as the songs that the app plays, saves and shows.
//

#if os(iOS)
import Foundation

extension PlayerMusicSong {
    var video: Video {
        Video(
            id: .global(id), title: title, description: nil,
            author: Author(id: artistID ?? artist, name: artist, hasRealChannelInfo: artistID != nil),
            duration: duration, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
            thumbnails: thumbnails, isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
    }

    private var thumbnails: [Thumbnail] {
        guard pictures.first?.url.host()?.hasSuffix("ytimg.com") == true else {
            // Cover art, which comes in any size that is asked for.
            return PlayerMusicPicture.covers(pictures)
        }
        // The same pictures as in search, plus the sharp one when there is one.
        let base = "https://i.ytimg.com/vi/\(id)/"
        var sizes: [(name: String, quality: Thumbnail.Quality, width: Int, height: Int)] = [
            ("default", .default, 120, 90), ("mqdefault", .medium, 320, 180), ("hqdefault", .high, 480, 360)
        ]
        if pictures.contains(where: { $0.url.path().contains("hq720") }) { sizes.append(("hq720", .maxres, 1280, 720)) }
        return sizes.compactMap { size in
            URL(string: base + size.name + ".jpg").map { Thumbnail(url: $0, quality: size.quality, width: size.width, height: size.height) }
        }
    }
}

extension PlayerMusicPicture {
    /// Sharp enough for the whole screen, and what was offered in case that fails.
    static func covers(_ pictures: [PlayerMusicPicture]) -> [Thumbnail] {
        guard let last = pictures.max(by: { $0.width < $1.width }) else { return [] }
        let sizes: [(side: Int, quality: Thumbnail.Quality)] = [(226, .medium), (544, .high), (1200, .maxres)]
        let covers = sizes.compactMap { size in
            last.sized(size.side).map { Thumbnail(url: $0, quality: size.quality, width: size.side, height: size.side) }
        }
        return covers + [Thumbnail(url: last.url, quality: .default, width: last.width, height: last.height)]
    }

    /// The same picture in another size, square.
    func sized(_ side: Int) -> URL? { asked("=w\(side)-h\(side)", instead: #"=w\d+-h\d+"#) }

    /// A part of the picture in this shape, with the face in it.
    func cut(_ width: Int, _ height: Int) -> URL? { asked("=w\(width)-h\(height)-p-l90-rj", instead: #"=w\d+-h\d+[^=]*$"#) }

    private func asked(_ size: String, instead old: String) -> URL? {
        let text = url.absoluteString
        guard let range = text.range(of: old, options: .regularExpression) else { return nil }
        return URL(string: text.replacingCharacters(in: range, with: size))
    }
}

extension Video {
    /// Where the artist is. An upload names them in its title, and its channel
    /// can be somebody else's.
    var artistPlace: PlayerMusicPlace {
        let named = isArtTrack ? "" : PlayerLyricsMatcher.names(title: title, channel: author.name).first?.artist ?? ""
        guard !named.isEmpty, !PlayerLyricsMatcher.sharesArtist(named, songArtist) else {
            return .artist(PlayerMusicArtist(id: author.id, name: named.isEmpty ? songArtist : named))
        }
        return .artist(PlayerMusicArtist(id: "", name: named), uploader: author.id)
    }

    /// A song from YouTube Music: sound under its cover. The picture that
    /// YouTube has for it is that cover, standing still.
    var isArtTrack: Bool {
        guard case .global(let provider) = id.source, provider == ContentSource.youtubeProvider else { return false }
        return thumbnails.contains { $0.url.host()?.hasSuffix("googleusercontent.com") == true }
    }
}
#endif
