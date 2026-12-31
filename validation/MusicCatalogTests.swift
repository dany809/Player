import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads answers shaped like YouTube Music's. With words behind the program's
/// name it asks the real one: `music-tests "daft punk" "עומר אדם"`.
@main
struct MusicCatalogTests {
    typealias Box = [String: Any]

    // MARK: Answers, as the website gets them

    static func run(_ text: String, to id: String? = nil) -> Box {
        id.map { ["text": text, "navigationEndpoint": ["browseEndpoint": ["browseId": $0]]] } ?? ["text": text]
    }
    static func words(_ runs: [Box]) -> Box { ["runs": runs] }
    static func words(_ text: String) -> Box { words([run(text)]) }
    static let dot = run(" • ")
    static func cover(_ name: String) -> Box {
        ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [
            ["url": "https://yt3.googleusercontent.com/\(name)=w60-h60-l90-rj", "width": 60, "height": 60],
            ["url": "https://yt3.googleusercontent.com/\(name)=w120-h120-l90-rj", "width": 120, "height": 120]
        ]]]]
    }
    static func watch(_ id: String, _ kind: String) -> Box {
        ["watchEndpoint": ["videoId": id, "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": "MUSIC_VIDEO_TYPE_" + kind]]]]
    }
    static func columns(_ columns: [[Box]]) -> [Box] {
        columns.map { ["musicResponsiveListItemFlexColumnRenderer": ["text": $0.isEmpty ? [:] : words($0)]] }
    }
    static func song(_ id: String, _ kind: String, _ parts: [[Box]], length: String? = nil) -> Box {
        var row: Box = [
            "playlistItemData": ["videoId": id], "thumbnail": cover("cover-" + id), "flexColumns": columns(parts),
            "overlay": ["musicItemThumbnailOverlayRenderer": ["content": ["musicPlayButtonRenderer": ["playNavigationEndpoint": watch(id, kind)]]]],
            "menu": ["menuRenderer": ["items": [["x": run("Go to artist", to: "UC-menu")]]]]
        ]
        if let length { row["fixedColumns"] = [["musicResponsiveListItemFixedColumnRenderer": ["text": words(length)]]] }
        return ["musicResponsiveListItemRenderer": row]
    }
    static func place(_ id: String, _ parts: [[Box]]) -> Box {
        ["musicResponsiveListItemRenderer": [
            "thumbnail": cover("picture-" + id), "flexColumns": columns(parts), "navigationEndpoint": ["browseEndpoint": ["browseId": id]]
        ]]
    }
    static func tile(_ title: String, _ under: [Box], to place: Box) -> Box {
        ["musicTwoRowItemRenderer": ["title": words(title), "subtitle": words(under), "thumbnailRenderer": cover("tile"), "navigationEndpoint": place]]
    }
    static func row(_ title: String, _ tiles: [Box], all: String? = nil) -> Box {
        var header: Box = ["title": words(title)]
        if let all {
            header["moreContentButton"] = ["buttonRenderer": ["navigationEndpoint": ["browseEndpoint": ["browseId": all, "params": "all=" + title]]]]
        }
        return ["musicCarouselShelfRenderer": ["header": ["musicCarouselShelfBasicHeaderRenderer": header], "contents": tiles]]
    }
    static func data(_ box: Box) -> Data { try! JSONSerialization.data(withJSONObject: box) }
    static func results(_ rows: [Box], more: String? = nil) -> Data {
        var shelf: Box = ["contents": rows]
        if let more { shelf["continuations"] = [["nextContinuationData": ["continuation": more]]] }
        return data(["contents": ["tabbedSearchResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": [
            "contents": [["musicShelfRenderer": shelf]], "header": ["chipCloudRenderer": ["chips": [["x": watch("menu0000000", "OMV")]]]]
        ]]]]]]]])
    }

    static func main() async {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { print("FAIL: " + label); exit(1) }
            passed += 1
            print("PASS: " + label)
        }
        typealias Catalog = PlayerMusicCatalog

        // Songs
        let nova = run("Nova Lane", to: "UC-nova")
        let found = Catalog.songs(in: results([
            song("track000001", "ATV", [[run("Paper Moon")], [nova, run(" & "), run("Rue", to: "UC-rue"), dot, run("Moonlight", to: "MPREb_moon"), dot, run("3:20")], [run("55M plays")]]),
            song("track000002", "ATV", [[run("ירח מלא")], [run("נועה לב"), dot, run("ירח"), dot, run("2:47")], [run("1 play")]]),
            song("video000001", "OMV", [[run("Paper Moon (Official Video)")], [nova, dot, run("929M views"), dot, run("3:33")]]),
            song("upload00001", "UGC", [[run("Paper Moon lyrics")], [run("Some Uploads", to: "UC-up"), dot, run("4.2K views"), dot, run("1:02:03")]]),
            song("podcast0001", "PODCAST_EPISODE", [[run("Episode 4")], [run("Talk"), dot, run("3:00")]]),
            place("MPREb_x", [[run("not a song")]])
        ], more: "next-page"))
        check(found.items.map(\.id) == ["track000001", "track000002", "video000001", "upload00001"], "songs are read in order, without podcasts")
        let first = found.items[0]
        check(first.title == "Paper Moon" && first.artist == "Nova Lane & Rue" && first.artistID == "UC-nova", "a song names all of its artists")
        check(first.album == "Moonlight" && first.albumID == "MPREb_moon" && first.duration == 200, "and its album and length")
        check(first.isTrack && first.isOfficial && first.pictures.map(\.width) == [60, 120], "and has its cover")
        check(found.items[1].artist == "נועה לב" && found.items[1].album == "ירח" && found.items[1].albumID == nil && found.items[1].duration == 167, "names that lead nowhere are read as well")
        check(found.items[2].isOfficial && !found.items[2].isTrack && found.items[2].album == nil && found.items[2].duration == 213, "a music video is told from the song, and views aren't an album")
        check(!found.items[3].isOfficial && found.items[3].duration == 3723, "an upload is told from a release")
        check(found.more == "next-page", "there is a next part")
        let part = Catalog.songs(in: data(["continuationContents": ["musicShelfContinuation": ["contents": [
            song("track000003", "ATV", [[run("Glass Tide")], [nova, dot, run("Tide", to: "MPREb_tide"), dot, run("3:28")]])
        ]]]]))
        check(part.items.map(\.title) == ["Glass Tide"] && part.more == nil, "the next part is read, and is the last")
        check(Catalog.songs(in: Data("nothing".utf8)).items.isEmpty, "a broken answer gives nothing")
        check(Catalog.songs(in: data(["contents": ["sectionListRenderer": ["contents": [["itemSectionRenderer": ["contents": [["messageRenderer": ["text": words("No results")]]]]]]]]])).items.isEmpty, "no results are no results")

        // A list on a page of its own
        let list = Catalog.songs(in: data(["contents": ["x": ["musicPlaylistShelfRenderer": ["contents": [
            song("track000004", "ATV", [[run("Instant")], [nova], [run("1.2B plays")], [run("Moonlight", to: "MPREb_moon")]], length: "5:38"),
            ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "rest"]]]]
        ]]]]]))
        check(list.items.first?.duration == 338 && list.items.first?.album == "Moonlight" && list.items.first?.artist == "Nova Lane" && list.more == "rest", "all songs of an artist, with their lengths")

        // Artists and albums
        let artists = Catalog.artists(in: results([
            place("UC-nova", [[run("Nova Lane")], [run("Artist"), dot, run("72.1M monthly audience")]]),
            place("UC-rue", [[run("Rue")], [run("Artist"), dot, run("717 subscribers")]])
        ])).items
        check(artists.map(\.name) == ["Nova Lane", "Rue"] && artists[0].detail == "72.1M monthly audience" && artists[1].detail == "717 subscribers", "artists are read")
        let albums = Catalog.albums(in: results([
            place("MPREb_moon", [[run("Moonlight")], [run("Album"), dot, nova, dot, run("2019")]]),
            place("MPREb_one", [[run("One")], [run("Single"), dot, run("Various Artists"), dot, run("2023")]])
        ])).items
        check(albums.map(\.kind) == ["Album", "Single"] && albums.map(\.year) == ["2019", "2023"] && albums.map(\.artist) == ["Nova Lane", "Various Artists"], "albums are read")
        check(Catalog.artist(named: "nova lane", in: artists)?.id == "UC-nova" && Catalog.artist(named: "Rue & Ada", in: artists)?.id == "UC-rue", "an artist is found by the name")
        check(Catalog.artist(named: "Nova", in: artists) == nil, "and nobody else is taken for them")

        // Pages
        let header: Box = ["musicImmersiveHeaderRenderer": ["title": words("Nova Lane"), "monthlyListenerCount": words("72.1M monthly audience"), "thumbnail": cover("wide")]]
        let sections: [Box] = [
            ["musicShelfRenderer": [
                "title": words("Top songs"), "bottomEndpoint": ["browseEndpoint": ["browseId": "VLOLAK-top", "params": "p"]],
                "contents": [song("track000001", "ATV", [[run("Paper Moon")], [nova], [run("1.2B plays")], [run("Moonlight", to: "MPREb_moon")]])]
            ]],
            row("Albums", [
                tile("Moonlight", [run("2019")], to: ["browseEndpoint": ["browseId": "MPREb_moon"]]), tile("Tide", [run("2016")], to: ["browseEndpoint": ["browseId": "MPREb_tide"]])
            ], all: "MPAD-nova"),
            row("Singles & EPs", [
                tile("Glass", [run("Single"), dot, run("2024")], to: ["browseEndpoint": ["browseId": "MPREb_glass"]]), tile("Small", [run("EP"), dot, run("2022")], to: ["browseEndpoint": ["browseId": "MPREb_small"]])
            ]),
            row("Videos", [tile("Paper Moon", [nova, dot, run("929M views")], to: watch("video000001", "OMV"))]),
            row("Live performances", [tile("Paper Moon (Live)", [nova, dot, run("1M views")], to: watch("video000002", "OMV"))]),
            row("Featured on", [tile("Presenting Nova Lane", [run("Playlist")], to: ["browseEndpoint": ["browseId": "VLRD"]])]),
            row("Fans might also like", [tile("Rue", [run("615M monthly audience")], to: ["browseEndpoint": ["browseId": "UC-rue"]])])
        ]
        let page = Catalog.artistPage("UC-nova", in: data(["header": header, "contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": sections]]]]]]]]))
        check(page?.artist.name == "Nova Lane" && page?.artist.detail == "72.1M monthly audience" && page?.artist.pictures.isEmpty == false, "an artist's page has the name and a picture")
        check(page?.songs.first?.album == "Moonlight" && page?.allSongs == PlayerMusicLink(id: "VLOLAK-top", params: "p"), "the songs that are played most, and where the rest is")
        check(page?.albums.map(\.title) == ["Moonlight", "Tide"] && page?.albums.map(\.year) == ["2019", "2016"] && page?.albums.first?.artist == "", "the albums with their years")
        check(page?.allAlbums == PlayerMusicLink(id: "MPAD-nova", params: "all=Albums") && page?.allSingles == nil, "and where all of them are")
        check(page?.singles.map(\.kind) == ["Single", "EP"] && page?.videos.map(\.id) == ["video000001"] && page?.similar.map(\.name) == ["Rue"], "singles, videos and similar artists")
        check(Catalog.artistPage("UC-none", in: data(["contents": [:]])) == nil, "a channel without a page has none")

        let albumPage = Catalog.albumPage("MPREb_moon", in: data(["contents": ["twoColumnBrowseResultsRenderer": [
            "secondaryContents": ["sectionListRenderer": ["contents": [["musicShelfRenderer": ["contents": [
                song("video000001", "OMV", [[run("Paper Moon")], [], [run("869M plays")]], length: "3:20"),
                song("video000003", "OMV", [[run("Crescent")], [], [run("28M plays")]], length: "3:32"),
                song("track000005", "ATV", [[run("Night")], [nova, run(" & "), run("Rue")], [run("2 plays")]], length: "1:45")
            ]]], row("Releases for you", [tile("Tide", [run("2016")], to: ["browseEndpoint": ["browseId": "MPREb_tide"]])])]]],
            "tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": [["musicResponsiveHeaderRenderer": [
                "title": words("Moonlight"), "subtitle": words([run("Album"), dot, run("2019")]), "straplineTextOne": words([nova]), "thumbnail": cover("moonlight"),
                "buttons": [["musicPlayButtonRenderer": ["playNavigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "OLAK5uy_moon"]]]]]
            ]]]]]]]]
        ]]]))
        check(albumPage?.album.title == "Moonlight" && albumPage?.album.kind == "Album" && albumPage?.album.year == "2019" && albumPage?.album.artistID == "UC-nova", "an album's page has its name, its year and its artist")
        check(albumPage?.listID == "OLAK5uy_moon", "and a list to share")
        let tracks = albumPage?.tracks ?? []
        check(tracks.map(\.title) == ["Paper Moon", "Crescent", "Night"] && tracks.map(\.duration) == [200, 212, 105], "every track with its length")
        check(tracks.allSatisfy { $0.album == "Moonlight" && $0.pictures == albumPage?.album.pictures } && tracks.map(\.artist) == ["Nova Lane", "Nova Lane", "Nova Lane & Rue"], "under the album's cover")

        // The song instead of its video
        func plain(_ id: String, _ title: String, _ length: Double, album: String, track: Bool = true) -> PlayerMusicSong {
            PlayerMusicSong(id: id, title: title, artist: "Nova Lane", artistID: "UC-nova", duration: length, album: "x", albumID: album, isOfficial: true, isTrack: track)
        }
        let songs = Catalog.tracks(tracks, asSongs: [
            plain("remix000001", "Paper Moon (Remix)", 260, album: "MPREb_moon"), plain("other000001", "Crescent", 212, album: "MPREb_best"),
            plain("track000001", "Paper Moon", 200, album: "MPREb_moon"), plain("live0000001", "Night (Live)", 105, album: "MPREb_live")
        ])
        check(songs.tracks.map(\.id) == ["track000001", "other000001", "track000005"], "tracks play the song, not its video")
        check(songs.videos == ["track000001": "video000001", "other000001": "video000003"], "and remember the video")
        check(songs.tracks.map(\.title) == tracks.map(\.title) && songs.tracks[0].pictures == tracks[0].pictures, "with the album's names and cover")

        // The video of a song
        let videos = [
            PlayerMusicSong(id: "cover000001", title: "Paper Moon", artist: "Josh", duration: 200, isOfficial: true),
            PlayerMusicSong(id: "upload00001", title: "Nova Lane - Paper Moon (Lyrics)", artist: "Nova Lane", duration: 200),
            PlayerMusicSong(id: "live0000001", title: "Paper Moon (Live)", artist: "Nova Lane", duration: 210, isOfficial: true),
            PlayerMusicSong(id: "short000001", title: "Paper Moon teaser", artist: "Nova Lane", duration: 30, isOfficial: true),
            PlayerMusicSong(id: "video000001", title: "Nova Lane - Paper Moon (Official Video)", artist: "Nova Lane", duration: 230, isOfficial: true)
        ]
        check(Catalog.video(ofSong: "Paper Moon", by: "Nova Lane & Rue", duration: 200, in: videos)?.id == "video000001", "a song's own video, not a cover, an upload, a concert or a teaser")
        check(Catalog.video(ofSong: "Paper Moon (Live)", by: "Nova Lane", duration: 205, in: videos)?.id == "live0000001", "a live song has its live video")
        check(Catalog.video(ofSong: "Glass Tide", by: "Nova Lane", duration: 200, in: videos) == nil, "and no video is no video")

        // While typing
        let hints = Catalog.hints(in: data(["contents": [
            ["searchSuggestionsSectionRenderer": ["contents": ["nova lane", "nova lane paper moon"].map { query in
                ["searchSuggestionRenderer": ["suggestion": words(query), "navigationEndpoint": ["searchEndpoint": ["query": query]]]]
            }]],
            ["searchSuggestionsSectionRenderer": ["contents": [
                place("UC-nova", [[run("Nova Lane")], [run("72.1M monthly audience")]]), song("track000001", "ATV", [[run("Paper Moon")], [run("Song"), dot, nova]])
            ]]]
        ]]))
        check(hints.searches == ["nova lane", "nova lane paper moon"] && hints.artists.map(\.name) == ["Nova Lane"], "searches and artists are offered while typing")

        // Songs by their IDs
        let known = Catalog.details(in: data(["queueDatas": [["content": ["playlistPanelVideoRenderer": [
            "videoId": "track000001", "title": words("Paper Moon"), "longBylineText": words([nova, dot, run("Moonlight", to: "MPREb_moon"), dot, run("2019")]),
            "lengthText": words("3:20"), "thumbnail": ["thumbnails": [["url": "https://yt3.googleusercontent.com/a=w544-h544", "width": 544, "height": 544]]],
            "navigationEndpoint": watch("track000001", "ATV")
        ]]]]]))
        check(known.first?.title == "Paper Moon" && known.first?.duration == 200 && known.first?.album == "Moonlight" && known.first?.pictures.first?.width == 544, "a song is known by its ID")

        // What YouTube Music really answers
        func ask(_ request: URLRequest) async -> Data {
            for _ in 0..<3 {
                if let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 { return data }
            }
            return Data()
        }
        func show(_ song: PlayerMusicSong) -> String {
            "\(Int(song.duration) / 60):\(String(format: "%02d", Int(song.duration) % 60))  \(song.title)  |  \(song.artist)  |  \(song.album ?? "-")\(song.isTrack ? "" : "  (video)")"
        }
        for query in CommandLine.arguments.dropFirst() {
            print("\n=== \(query)")
            let songs = Catalog.songs(in: await ask(Catalog.search(query, .songs)))
            songs.items.prefix(6).forEach { print("  " + show($0)) }
            check(songs.items.count >= 10 && songs.items.allSatisfy { $0.isTrack && $0.duration > 0 && !$0.artist.isEmpty && $0.album != nil && !$0.pictures.isEmpty }, "songs of \(query) come with everything")
            let more = Catalog.songs(in: await ask(Catalog.moreResults(songs.more ?? "")))
            print("  more: \(more.items.count), new: \(Set(more.items.map(\.id)).subtracting(songs.items.map(\.id)).count)")
            // The last part of a short list repeats some of the first.
            check(!Set(more.items.map(\.id)).isSubset(of: songs.items.map(\.id)), "and there are more")
            let videos = Catalog.songs(in: await ask(Catalog.search(query, .videos)))
            videos.items.prefix(3).forEach { print("  " + show($0)) }
            check(videos.items.count >= 5 && videos.items.allSatisfy { !$0.isTrack && $0.duration > 0 && $0.album == nil }, "videos too")
            let albums = Catalog.albums(in: await ask(Catalog.search(query, .albums))).items
            albums.prefix(5).forEach { print("  \($0.kind)  \($0.title)  |  \($0.artist)  |  \($0.year)") }
            let odd = albums.filter { $0.artist.isEmpty || !["Album", "Single", "EP"].contains($0.kind) || $0.pictures.isEmpty }
            odd.forEach { print("  odd: \($0.kind)  \($0.title)  |  \($0.artist)  |  \($0.year)  |  \($0.pictures.count) pictures") }
            // Now and then a release credits nobody.
            check(albums.count >= 5 && odd.count * 5 <= albums.count, "and albums")
            // Now and then the answer is empty, so the app asks twice.
            var hints = PlayerMusicHints()
            for _ in 0..<2 where hints.searches.isEmpty { hints = Catalog.hints(in: await ask(Catalog.hints(for: String(query.dropLast())))) }
            print("  hints: \(hints.searches)  artists: \(hints.artists.map(\.name))")
            check(!hints.searches.isEmpty, "and there are hints")

            let artists = Catalog.artists(in: await ask(Catalog.search(query, .artists))).items
            artists.prefix(3).forEach { print("  \($0.name)  |  \($0.detail)  |  \($0.id)") }
            guard let artist = artists.first, let page = Catalog.artistPage(artist.id, in: await ask(Catalog.page(PlayerMusicLink(id: artist.id)))) else {
                check(false, "an artist has a page"); return
            }
            print("  page: \(page.artist.name), \(page.artist.detail), \(page.songs.count) songs, \(page.albums.count) albums, \(page.singles.count) singles, \(page.videos.count) videos, like \(page.similar.map(\.name).prefix(4)), picture \(page.artist.pictures.last.map { "\($0.width)x\($0.height)" } ?? "none")")
            check(!page.isEmpty && !page.artist.pictures.isEmpty && !page.similar.isEmpty, "an artist has a page")
            check(page.albums.allSatisfy { $0.year.count == 4 && $0.kind == "Album" } && page.singles.allSatisfy { $0.year.count == 4 }, "with albums from their years")
            let known = Catalog.details(in: await ask(Catalog.details(of: page.songs.map(\.id))))
            check(known.map(\.id) == page.songs.map(\.id) && known.allSatisfy { $0.duration > 0 }, "the songs on it have a length")
            if let link = page.allSongs {
                let all = Catalog.songs(in: await ask(Catalog.page(link)))
                print("  all songs: \(all.items.count), more: \(all.more != nil)")
                check(all.items.count > page.songs.count && all.items.allSatisfy { $0.duration > 0 }, "there is a list of all songs")
            }
            if let link = page.allAlbums {
                let all = Catalog.discography(in: await ask(Catalog.page(link)))
                print("  all albums: \(all.map(\.title).prefix(6))")
                check(all.count >= page.albums.count, "and one of all albums")
            }
            guard let album = page.albums.first ?? page.singles.first, let albumPage = Catalog.albumPage(album.id, in: await ask(Catalog.page(PlayerMusicLink(id: album.id)))) else {
                check(false, "an album has a page"); return
            }
            let looked = Catalog.songs(in: await ask(Catalog.search(albumPage.album.artist + " " + albumPage.album.title, .songs))).items
            let real = Catalog.tracks(albumPage.tracks, asSongs: looked + songs.items)
            print("  album: \(albumPage.album.title), \(albumPage.album.artist), \(albumPage.album.year), list \(albumPage.listID ?? "none"): \(albumPage.tracks.count) tracks, \(albumPage.tracks.filter(\.isTrack).count) of them the song, then \(real.tracks.filter(\.isTrack).count)")
            real.tracks.prefix(4).forEach { print("    " + show($0)) }
            check(!albumPage.tracks.isEmpty && albumPage.tracks.allSatisfy { $0.duration > 0 && !$0.artist.isEmpty && !$0.pictures.isEmpty } && albumPage.listID != nil, "an album has a page")
            var withVideo = 0
            for song in page.songs.prefix(3) {
                let videos = Catalog.songs(in: await ask(Catalog.search(song.artist + " " + PlayerLyricsMatcher.searchTitle(song.title), .videos))).items
                let video = Catalog.video(ofSong: song.title, by: song.artist, duration: known.first { $0.id == song.id }?.duration ?? 0, in: videos)
                print("  video of \(song.title): \(video.map(show) ?? "none")")
                if video != nil { withVideo += 1 }
            }
            check(withVideo > 0, "songs have videos")
        }
        print("\n\(passed) checks passed")
    }
}
