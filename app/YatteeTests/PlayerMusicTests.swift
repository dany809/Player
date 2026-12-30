//
//  PlayerMusicTests.swift
//  YatteeTests
//
//  Songs from YouTube Music as the app's own songs. How its answers are read is
//  tested in validation/MusicCatalogTests.swift.
//

#if os(iOS)
import Foundation
import Testing
@testable import Yattee

@Suite("YouTube Music songs")
struct PlayerMusicTests {
    private func picture(_ url: String, _ width: Int, _ height: Int) -> PlayerMusicPicture {
        PlayerMusicPicture(url: URL(string: url)!, width: width, height: height)
    }

    private func upload(_ title: String, by channel: String, id: String = "UCsomebody") -> Video {
        Video(
            id: .global("upload00001"), title: title, description: nil, author: Author(id: id, name: channel), duration: 200,
            publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
            thumbnails: [Thumbnail(url: URL(string: "https://i.ytimg.com/vi/upload00001/hqdefault.jpg")!, quality: .high)],
            isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
    }

    @Test("A song comes with its cover in the sizes that the app shows")
    func covers() {
        let song = PlayerMusicSong(
            id: "track000001", title: "Paper Moon", artist: "Nova Lane & Rue", artistID: "UCnova", duration: 214, isOfficial: true, isTrack: true,
            pictures: [picture("https://lh3.googleusercontent.com/a=w60-h60-l90-rj", 60, 60), picture("https://lh3.googleusercontent.com/a=w120-h120-l90-rj", 120, 120)]
        ).video
        #expect(song.id.videoID == "track000001" && song.duration == 214)
        #expect(song.author.id == "UCnova" && song.author.name == "Nova Lane & Rue")
        #expect(song.thumbnailURLsByQuality.first?.absoluteString == "https://lh3.googleusercontent.com/a=w1200-h1200-l90-rj")
        #expect(song.thumbnails.count == 4)
        #expect(song.isArtTrack, "its picture on YouTube is that cover, standing still")
    }

    @Test("A music video comes with its own picture")
    func videoPictures() {
        let video = PlayerMusicSong(
            id: "video000001", title: "Paper Moon (Official Video)", artist: "Nova Lane", isOfficial: true,
            pictures: [picture("https://i.ytimg.com/vi/video000001/hq720.jpg?sqp=x", 400, 225)]
        ).video
        #expect(video.thumbnailURLsByQuality.first?.absoluteString == "https://i.ytimg.com/vi/video000001/hq720.jpg")
        #expect(!video.isArtTrack)
    }

    @Test("Google cuts a picture to the shape of the page")
    func cut() {
        let wide = picture("https://yt3.googleusercontent.com/b=w2880-h1200-p-l90-rj", 2880, 1200)
        #expect(wide.cut(1290, 1200)?.absoluteString == "https://yt3.googleusercontent.com/b=w1290-h1200-p-l90-rj")
        #expect(wide.sized(544)?.absoluteString == "https://yt3.googleusercontent.com/b=w544-h544-p-l90-rj")
        #expect(picture("https://i.ytimg.com/vi/x/hqdefault.jpg", 480, 360).cut(1290, 1200) == nil)
    }

    @Test("The artist of an upload is the one in its title")
    func artists() {
        let nova = PlayerMusicArtist(id: "UCnova", name: "Nova Lane")
        #expect(upload("Nova Lane - Paper Moon (Official Video)", by: "NovaLaneVEVO", id: "UCnova").artistPlace == .artist(nova))
        #expect(upload("Paper Moon", by: "Nova Lane - Topic", id: "UCnova").artistPlace == .artist(nova))
        #expect(upload("Nova Lane - Paper Moon (Lyrics)", by: "Some Uploads").artistPlace
            == .artist(PlayerMusicArtist(id: "", name: "Nova Lane"), uploader: "UCsomebody"))
    }
}
#endif
