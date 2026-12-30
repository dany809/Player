import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Always the same "random" numbers, so that a failure can be repeated.
struct Dice: RandomNumberGenerator {
    var state: UInt64 = 42
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 31)
    }
}

@main
struct SongRadioTests {
    static func main() {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else {
                print("FAIL: " + label)
                exit(1)
            }
            passed += 1
            print("PASS: " + label)
        }

        // Mixes
        check(PlayerSongFilter.isMix(title: "Paper Moon", duration: 3600), "an hour is not a song")
        check(!PlayerSongFilter.isMix(title: "Paper Moon (Club Mix)", duration: 412), "a club mix of one song is a song")
        check(!PlayerSongFilter.isMix(title: "24 Hours", duration: 214), "a song about hours is a song")
        check(PlayerSongFilter.isMix(title: "1 Hour Chill Rap & RnB Mix", duration: 0), "a mix is known by its title")
        check(PlayerSongFilter.isMix(title: "מיקס מזרחית 2026", duration: 0), "a Hebrew mix is known by its title")
        check(!PlayerSongFilter.isMix(title: "Mixed Emotions", duration: 0), "a word that starts like mix is fine")
        check(!PlayerSongFilter.isMix(title: "עומר אדם - פרצופים", duration: 0), "a Hebrew song is a song")
        check(PlayerSongFilter.isMix(title: "Summer Party Playlist", duration: 720), "a twelve minute playlist is not a song")
        check(!PlayerSongFilter.isMix(title: "Paper Moon Suite", duration: 720), "a twelve minute song is a song")
        check(PlayerSongFilter.asksForMix("chill rap mix") && PlayerSongFilter.asksForMix("1 hour rain"), "a search can ask for a mix")
        check(!PlayerSongFilter.asksForMix("omer adam") && !PlayerSongFilter.asksForMix("mixed signals"), "other searches don't")

        // Reading an answer
        func row(_ id: String, _ title: String, _ artist: String, _ length: String, _ kind: String) -> String {
            """
            {"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"\(title)"}]},"longBylineText":{"runs":[
            {"text":"\(artist)","navigationEndpoint":{"browseEndpoint":{"browseId":"UC-\(artist)"}}},{"text":" & "},{"text":"Guest"},
            {"text":" • "},{"text":"20M views"}]},"thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com/vi/\(id)/hqdefault.jpg","width":400,"height":225}]},
            "lengthText":{"runs":[{"text":"\(length)"}]},"videoId":"\(id)","navigationEndpoint":{"watchEndpoint":
            {"watchEndpointMusicSupportedConfigs":{"watchEndpointMusicConfig":{"musicVideoType":"MUSIC_VIDEO_TYPE_\(kind)"}}}}}}
            """
        }
        func answer(_ rows: [String]) -> Data {
            Data(#"{"contents":{"a":{"b":[{"c":{"playlistPanelRenderer":{"title":"x","contents":["#.utf8) + Data(rows.joined(separator: ",").utf8)
                + Data(#"]}}}]}}}"#.utf8)
        }
        let wrapped = #"{"playlistPanelVideoWrapperRenderer":{"primaryRenderer":"# + row("wrapped0001", "Paper Sun", "Rue", "2:59", "ATV")
            + #","counterpart":[{"counterpartRenderer":"# + row("counterpart", "Paper Sun Video", "Rue", "3:10", "OMV") + "}]}}"
        let rows = [
            row("seed0000001", "Paper Moon", "Nova Lane", "3:20", "OMV"), row("other000001", "Glass Tide", "Rue", "3:28", "OMV"),
            row("upload00001", "Nova Lane - Paper Moon (Lyrics)", "Some Uploads", "3:21", "UGC"),
            row("upload00002", "Driving through Poland", "Nature", "3:48", "UGC"), wrapped,
            row("hourlong001", "Best Rap", "DJ", "1:00:17", "UGC"), row("podcast0001", "Episode 4", "Talk", "3:00", "PODCAST_EPISODE"),
            #"{"automixPreviewVideoRenderer":{}}"#
        ]
        let songs = PlayerSongRadio.songs(in: answer(rows))
        check(songs.map(\.id) == ["seed0000001", "other000001", "upload00001", "upload00002", "wrapped0001", "hourlong001"], "songs are read in order, without video twins and podcasts")
        check(songs[0].artist == "Nova Lane & Guest" && songs[0].artistID == "UC-Nova Lane", "every artist is named, without the view count")
        check(songs[1].duration == 208 && songs[5].duration == 3617, "lengths are read")
        check(songs[0].isOfficial && !songs[2].isOfficial, "releases are told from uploads")
        check(PlayerSongRadio.songs(in: Data("nothing".utf8)).isEmpty, "a broken answer gives nothing")
        check(PlayerSongRadio.seconds(iso: "PT3M28S") == 208 && PlayerSongRadio.seconds(iso: "PT1H17S") == 3617, "search lengths are read")
        check(PlayerSongRadio.seconds(iso: "P1DT2H") == 93600 && PlayerSongRadio.seconds(iso: "") == 0, "odd search lengths are read")

        // Choosing
        let few = PlayerSongRadio.suggestions(from: songs, for: "seed0000001")
        check(few.map(\.id) == ["other000001", "wrapped0001", "upload00002"], "no song itself, no other upload of it, no mix, releases first")
        let many = songs + (0..<14).map { index in
            PlayerMusicSong(id: "many\(index)", title: "Song \(index)", artist: "Artist \(index % 3)", artistID: nil, duration: 200, isOfficial: true, pictures: [])
        }
        check(!PlayerSongRadio.suggestions(from: many, for: "seed0000001").contains { !$0.isOfficial }, "uploads are left out when there are enough releases")

        // The same song from somebody else
        func same(_ first: (String, String), _ second: (String, String)) -> Bool {
            PlayerSongMark(title: first.0, artist: first.1).isSameSong(as: PlayerSongMark(title: second.0, artist: second.1))
        }
        let moon = ("Paper Moon", "Nova Lane")
        check(same(moon, ("Nova Lane - Paper Moon (Lyrics)", "Some Uploads")), "a lyrics upload is the same song")
        check(same(moon, ("Paper Moon - Nova Lane (sped up)", "nightcore4you")), "a sped-up upload with the names swapped is the same song")
        check(same(moon, ("Paper Moon - Rue Remix", "Nova Lane")), "a remix is the same song")
        check(same(moon, ("nova lane paper moon slowed reverb", "x")), "an upload without any dash is the same song")
        check(same(moon, ("Paper Moon (Live at the Dome)", "Nova Lane")), "a live version is the same song")
        check(same(("עומר אדם – קאקדילה (Prod. By Moshe & Ofek)", "עומר אדם - הערוץ הרשמי"), ("קאקדילה", "Omer Adam")), "a Hebrew upload is the same song")
        check(!same(moon, ("Glass Tide", "Nova Lane")), "another song of the artist is another song")
        check(!same(("Nova Lane - Paper Moon", "Nova Lane"), ("Nova Lane - Glass Tide", "Nova Lane")), "the artist's name doesn't make two songs the same")
        check(!same(("Stay", "Rue"), ("Stayin' Alive", "Bee Gees")), "a short name inside another word is another song")

        // Order
        var dice = Dice()
        let list = (0..<30).map { (id: $0, artist: ["Nova Lane", "Rue", "Ada"][$0 % 3]) }
        let order = PlayerSongRadio.shuffled(list, artist: \.artist, after: "Rue", using: &dice)
        check(Set(order.map(\.id)) == Set(0..<30), "every song plays once")
        check(order.map(\.id) != Array(0..<30), "the order is new")
        check(order[0].artist != "Rue" && zip(order, order.dropFirst()).filter { $0.artist == $1.artist }.count <= 1, "artists take turns")
        check(order.prefix(10).filter { $0.id < 20 }.count == 10, "what fits best comes first")
        let same = PlayerSongRadio.shuffled([1, 2, 3], artist: { _ in "Nova Lane" }, after: "Nova Lane", using: &dice)
        check(same.sorted() == [1, 2, 3], "one artist's songs still all play")

        // What YouTube Music really answers
        for seed in CommandLine.arguments.dropFirst() {
            let done = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var data = Data()
            URLSession.shared.dataTask(with: PlayerSongRadio.request(like: seed)) { body, _, _ in
                data = body ?? Data()
                done.signal()
            }.resume()
            done.wait()
            let all = PlayerSongRadio.songs(in: data)
            let good = PlayerSongRadio.suggestions(from: all, for: seed)
            let next = PlayerSongRadio.shuffled(good, artist: \.artist, after: all.first?.artist ?? "", using: &dice)
            print("\nAfter \(all.first?.title ?? "?") by \(all.first?.artist ?? "?"): \(all.count) songs, \(good.count) kept")
            for song in next.prefix(12) {
                print("  \(Int(song.duration) / 60):\(String(format: "%02d", Int(song.duration) % 60))  \(song.title)  |  \(song.artist)")
            }
            let marks = next.map { PlayerSongMark(title: $0.title, artist: $0.artist) }
            check(!marks.indices.contains { i in marks[(i + 1)...].contains { $0.isSameSong(as: marks[i]) } }, "no song comes twice")
            if let first = all.first {
                check(!marks.contains { $0.isSameSong(as: PlayerSongMark(title: first.title, artist: first.artist)) }, "the song itself doesn't come back")
            }
            print("  pictures: \(next.first?.pictures.map { "\($0.width)x\($0.height) \($0.url.absoluteString.prefix(60))" } ?? [])")
            check(good.count >= 15, "enough songs go with \(seed)")
            check(!good.contains { $0.duration < 45 || $0.duration > PlayerSongFilter.longestSong }, "all of them are single songs")
        }
        print("\n\(passed) checks passed")
    }
}
