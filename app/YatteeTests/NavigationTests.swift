//
//  NavigationTests.swift
//  YatteeTests
//
//  Tests for navigation components.
//

import Testing
import Foundation
import SwiftUI
@testable import Yattee

// MARK: - URLRouter Tests

@Suite("URLRouter Tests")
struct URLRouterTests {
    let router = URLRouter()

    // MARK: - YouTube URL Tests

    @Test("Parse standard YouTube watch URL")
    func standardWatchURL() {
        let url = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
            if case .global = videoID.source {
                // Expected
            } else {
                Issue.record("Expected global source")
            }
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Parse YouTube short URL")
    func shortURL() {
        let url = URL(string: "https://youtu.be/dQw4w9WgXcQ")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Parse YouTube embed URL")
    func embedURL() {
        let url = URL(string: "https://www.youtube.com/embed/dQw4w9WgXcQ")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Parse YouTube shorts URL")
    func shortsURL() {
        let url = URL(string: "https://www.youtube.com/shorts/abc123def")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "abc123def")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Parse YouTube watch URL with timestamp")
    func watchURLWithTimestamp() {
        let url = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=120")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Parse YouTube live URL")
    func liveURL() {
        let url = URL(string: "https://www.youtube.com/live/abc123def")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "abc123def")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Parse mobile YouTube URL")
    func mobileURL() {
        let url = URL(string: "https://m.youtube.com/watch?v=dQw4w9WgXcQ")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination")
        }
    }

    // MARK: - Timestamp Parsing Tests

    @Test("Parse timestamp from youtu.be short URL")
    func timestampFromShortURL() {
        let url = URL(string: "https://youtu.be/GBimVR2VBQU?t=17097")!
        #expect(router.parseTimestamp(url) == 17097)
    }

    @Test("Parse compound timestamp value")
    func compoundTimestampValue() {
        #expect(URLRouter.parseTimestampValue("1h2m3s") == 3723)
        #expect(URLRouter.parseTimestampValue("2m30s") == 150)
        #expect(URLRouter.parseTimestampValue("90s") == 90)
        #expect(URLRouter.parseTimestampValue("90.5") == 90.5)
    }

    @Test("Reject non-finite and negative plain timestamp values")
    func rejectInvalidPlainTimestampValues() {
        // Plain numeric values that are accepted by TimeInterval(_:) but are not
        // valid seek targets must return nil rather than poisoning the player.
        #expect(URLRouter.parseTimestampValue("inf") == nil)
        #expect(URLRouter.parseTimestampValue("infinity") == nil)
        #expect(URLRouter.parseTimestampValue("nan") == nil)
        #expect(URLRouter.parseTimestampValue("-5") == nil)
        // Valid plain seconds still parse.
        #expect(URLRouter.parseTimestampValue("0") == 0)
        #expect(URLRouter.parseTimestampValue("90") == 90)
        #expect(URLRouter.parseTimestampValue("90.5") == 90.5)
    }

    // MARK: - Share Extension Wrapper Tests

    @Test("Unwrap yattee://open wrapper to inner URL with timestamp")
    func unwrapOpenWrapper() {
        // Share extension percent-encoding leaves ?, /, : intact - this is the literal form delivered
        let wrapper = URL(string: "yattee://open?url=https://youtu.be/GBimVR2VBQU?t=17097")!
        let inner = router.unwrapped(wrapper)

        #expect(inner.absoluteString == "https://youtu.be/GBimVR2VBQU?t=17097")
        #expect(router.parseTimestamp(inner) == 17097)

        // Unwrapped URL still routes to the right video
        if case .video(let videoID) = router.route(inner) {
            #expect(videoID.videoID == "GBimVR2VBQU")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Unwrap wrapper with ampersand timestamp form")
    func unwrapOpenWrapperAmpersandForm() {
        let wrapper = URL(string: "yattee://open?url=https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=120")!
        let inner = router.unwrapped(wrapper)

        #expect(router.parseTimestamp(inner) == 120)
        if case .video(let videoID) = router.route(inner) {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination")
        }
    }

    @Test("Unwrapped returns non-wrapper URLs unchanged")
    func unwrapPassthrough() {
        let plain = URL(string: "https://youtu.be/dQw4w9WgXcQ?t=42")!
        #expect(router.unwrapped(plain) == plain)

        let scheme = URL(string: "yattee://subscriptions")!
        #expect(router.unwrapped(scheme) == scheme)
    }

    @Test("route() unwraps yattee://open itself, keeping inner query items")
    func routeUnwrapsOpenWrapper() {
        let wrapper = URL(string: "yattee://open?url=https://www.youtube.com/watch?list=PLtest123&index=2")!
        if case .playlist(.shared(let id, _)) = router.route(wrapper) {
            #expect(id == "PLtest123")
        } else {
            Issue.record("Expected playlist destination")
        }
    }

    @Test("yattee://open with no inner URL routes nowhere")
    func emptyOpenWrapper() {
        #expect(router.route(URL(string: "yattee://open")!) == nil)
        #expect(router.route(URL(string: "yattee://open?url=")!) == nil)
    }

    // MARK: - Local File Rejection

    @Test("File URLs never route, directly or wrapped")
    func fileURLsRejected() {
        #expect(router.route(URL(string: "file:///private/var/mobile/movie.mp4")!) == nil)
        #expect(router.route(URL(string: "yattee://open?url=file:///private/var/mobile/movie.mp4")!) == nil)
    }

    @Test("Remote direct media still routes")
    func remoteDirectMedia() {
        let url = URL(string: "https://example.com/video.mp4")!
        if case .directMedia(let media) = router.route(url) {
            #expect(media == url)
        } else {
            Issue.record("Expected directMedia destination")
        }
    }

    // MARK: - Legacy (1.x) Scheme Tests

    @Test("Legacy yattee:// links route like their web equivalents", arguments: [
        "yattee://watch?v=dQw4w9WgXcQ",
        "yattee://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "yattee://youtube.com/watch?v=dQw4w9WgXcQ&t=30",
        "yattee://youtu.be/dQw4w9WgXcQ",
        "yattee://https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "yattee://shorts/dQw4w9WgXcQ",
    ])
    func legacyVideoLinks(_ string: String) {
        if case .video(let videoID) = router.route(URL(string: string)!) {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination for \(string)")
        }
    }

    @Test("Legacy playlist and artist links")
    func legacyPlaylistAndChannel() {
        if case .playlist(.shared(let id, _)) = router.route(URL(string: "yattee://playlist?list=PLtest123")!) {
            #expect(id == "PLtest123")
        } else {
            Issue.record("Expected playlist destination")
        }
        #expect(router.route(URL(string: "yattee://www.youtube.com/@somehandle")!) == .search("somehandle"))
    }

    @Test("Unknown yattee:// hosts still route nowhere")
    func unknownCustomHost() {
        #expect(router.route(URL(string: "yattee://nonsense")!) == nil)
        #expect(router.route(URL(string: "yattee://example.com/page")!) == nil)
    }

    // MARK: - Custom Scheme Tests

    @Test("Parse yattee:// video URL")
    func customSchemeVideoURL() {
        let url = URL(string: "yattee://video/dQw4w9WgXcQ")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination")
        }
    }

    // MARK: - Edge Cases

    @Test("Pages of other sites go nowhere", arguments: [
        "https://example.com/something", "https://vimeo.com/123456", "https://dailymotion.com/video/123456",
        "https://www.duckduckgo.com/?q=cat+videos", "https://notyoutube.com/watch?v=dQw4w9WgXcQ",
        "https://www.youtube.com/clip/UgkxABC",
    ])
    func otherSites(_ string: String) {
        #expect(router.route(URL(string: string)!) == nil)
    }

    @Test("YouTube watch URL without video ID routes nowhere")
    func urlWithoutVideoID() {
        let url = URL(string: "https://www.youtube.com/watch")!
        #expect(router.route(url) == nil)
    }

    @Test("YouTube pages without a video route nowhere", arguments: [
        "https://www.youtube.com/",
        "https://youtube.com",
        "https://www.youtube.com/feed/subscriptions",
        "https://www.youtube.com/hashtag/music",
        "https://www.youtube.com/results",
        "https://music.youtube.com/browse/MPREb_abc",
    ])
    func youTubeNonVideoPages(_ string: String) {
        #expect(router.route(URL(string: string)!) == nil)
    }

    @Test("YouTube search results link routes to search")
    func youTubeSearchLink() {
        let url = URL(string: "https://www.youtube.com/results?search_query=swift+concurrency")!
        #expect(router.route(url) == .search("swift concurrency"))
    }

    @Test("youtube-nocookie embed routes to video")
    func youTubeNoCookieEmbed() {
        let url = URL(string: "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?start=30")!
        #expect(router.route(url) == .video(.global("dQw4w9WgXcQ")))
    }

    @Test("Look-alike hosts are not YouTube")
    func lookAlikeHosts() {
        #expect(!router.isYouTubeHost("notyoutube.com"))
        #expect(!router.isYouTubeHost("youtube.com.evil.example"))
        #expect(router.isYouTubeHost("music.youtube.com"))
    }

    @Test("Watch link playlist context", arguments: [
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLtest123", "PLtest123"),
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ", nil),
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=WL", nil),
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", nil),
        ("https://www.youtube.com/playlist?list=PLtest123", nil),
    ] as [(String, String?)])
    func playlistContext(_ string: String, _ expected: String?) {
        #expect(router.youTubePlaylistContext(URL(string: string)!) == expected)
    }

    // MARK: - Artist Links

    @Test("An artist's page on YouTube searches for the artist", arguments: [
        ("https://www.youtube.com/@artisthandle", "artisthandle"),
        ("https://www.youtube.com/@artisthandle/videos", "artisthandle"),
        ("https://music.youtube.com/c/ArtistName", "ArtistName"),
        ("https://www.youtube.com/user/ArtistName", "ArtistName"),
    ])
    func artistLinks(_ string: String, _ name: String) {
        #expect(router.route(URL(string: string)!) == .search(name))
    }

    @Test("An artist's page with only a number goes nowhere")
    func artistNumber() {
        #expect(router.route(URL(string: "https://www.youtube.com/channel/UCxyz123")!) == nil)
        #expect(router.route(URL(string: "https://www.youtube.com/@")!) == nil)
    }

    // MARK: - YouTube Playlist URL Tests

    @Test("Parse YouTube playlist URL")
    func parsePlaylistURL() {
        let url = URL(string: "https://www.youtube.com/playlist?list=PLtest123")!
        let destination = router.route(url)

        if case .playlist(.shared(let id, _)) = destination {
            #expect(id == "PLtest123")
        } else {
            Issue.record("Expected playlist destination")
        }
    }

    @Test("YouTube watch URL with list parameter routes to video not playlist")
    func watchURLWithListParameter() {
        // When a URL has both v= and list=, it's a video playing within a playlist
        // We should route to the video, not the playlist
        let url = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLtest123")!
        let destination = router.route(url)

        if case .video(let videoID) = destination {
            #expect(videoID.videoID == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected video destination for watch URL with list parameter")
        }
    }

    // MARK: - Custom Scheme Deep Link Tests

    @Test("Parse yattee:// search URL")
    func customSchemeSearchURL() {
        let url = URL(string: "yattee://search?q=hello%20world")!
        let destination = router.route(url)

        if case .search(let query) = destination {
            #expect(query == "hello world")
        } else {
            Issue.record("Expected search destination")
        }
    }

    @Test("Parse yattee:// search URL without query returns nil")
    func customSchemeSearchURLNoQuery() {
        let url = URL(string: "yattee://search")!
        let destination = router.route(url)
        #expect(destination == nil)
    }

    @Test("Parse yattee:// playlist URL")
    func customSchemePlaylistURL() {
        let url = URL(string: "yattee://playlist/PLtest123")!
        let destination = router.route(url)

        if case .playlist(.shared(let id, _)) = destination {
            #expect(id == "PLtest123")
        } else {
            Issue.record("Expected playlist destination")
        }
    }

    @Test("Parse yattee:// playlists URL")
    func customSchemePlaylistsURL() {
        let url = URL(string: "yattee://playlists")!
        let destination = router.route(url)
        #expect(destination == .playlists)
    }

    @Test("Parse yattee:// bookmarks URL")
    func customSchemeBookmarksURL() {
        let url = URL(string: "yattee://bookmarks")!
        let destination = router.route(url)
        #expect(destination == .bookmarks)
    }

    @Test("Parse yattee:// history URL")
    func customSchemeHistoryURL() {
        let url = URL(string: "yattee://history")!
        let destination = router.route(url)
        #expect(destination == .history)
    }

    @Test("Links to the pages for channels, subscriptions and downloads go nowhere", arguments: [
        "yattee://channel/UCtest123", "yattee://channels", "yattee://subscriptions", "yattee://downloads",
    ])
    func removedPages(_ string: String) {
        #expect(router.route(URL(string: string)!) == nil)
    }

    @Test("Continue watching is a part of the history now")
    func continueWatching() {
        #expect(router.route(URL(string: "yattee://continue-watching")!) == .history)
    }

    @Test("Links to the app start with player-music://")
    func newScheme() throws {
        let link = try #require(URL(string: "player-music://open?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ"))
        #expect(router.route(URLRouter.ownScheme(link)) == .video(.global("dQw4w9WgXcQ")))
        #expect(LinkActionParser().parse(URLRouter.ownScheme(URL(string: "player-music://player/toggle")!)) == .player(.toggle))
        let old = try #require(URL(string: "yattee://playlists"))
        #expect(URLRouter.ownScheme(old) == old)
    }

    @Test("Parse yattee:// settings URL")
    func customSchemeSettingsURL() {
        let url = URL(string: "yattee://settings")!
        let destination = router.route(url)
        #expect(destination == .settings)
    }

    @Test("Links to PeerTube from an earlier version go nowhere", arguments: ["video", "channel", "playlist"])
    func peerTubeLinks(_ kind: String) {
        let url = URL(string: "yattee://\(kind)/abc123?source=peertube&instance=https://peertube.social")!
        #expect(router.route(url) == nil)
    }
}

// MARK: - NavigationDestination Tests

@Suite("NavigationDestination Tests")
struct NavigationDestinationTests {

    @Test("Video destinations are hashable")
    func videoHashable() {
        let video1 = NavigationDestination.video(.global("abc"))
        let video2 = NavigationDestination.video(.global("abc"))
        let video3 = NavigationDestination.video(.global("def"))

        #expect(video1 == video2)
        #expect(video1 != video3)
    }

    @Test("Different destination types are not equal")
    func differentTypes() {
        let video = NavigationDestination.video(.global("abc"))
        let search = NavigationDestination.search("abc")

        #expect(video != search)
    }

    @Test("Settings destination")
    func settingsDestination() {
        let settings1 = NavigationDestination.settings
        let settings2 = NavigationDestination.settings

        #expect(settings1 == settings2)
    }

    @Test("Search destination with query")
    func searchDestination() {
        let search1 = NavigationDestination.search("hello world")
        let search2 = NavigationDestination.search("hello world")
        let search3 = NavigationDestination.search("different query")

        #expect(search1 == search2)
        #expect(search1 != search3)
    }

    @Test("Playlist destination")
    func playlistDestination() {
        #expect(NavigationDestination.playlist(.shared("PLtest")) == .playlist(.shared("PLtest")))
        #expect(NavigationDestination.playlist(.shared("PLtest")) != .playlist(.shared("PLother")))
    }
}

// MARK: - NavigationCoordinator Tests

@Suite("NavigationCoordinator Tests")
@MainActor
struct NavigationCoordinatorTests {

    @Test("Initial state")
    func initialState() {
        let coordinator = NavigationCoordinator()

        #expect(coordinator.router.selection == .home)
        #expect(coordinator.router.stack(for: .home).isEmpty)
    }

    @Test("Navigate pushes onto the selected section's stack")
    func navigateToDestination() {
        let coordinator = NavigationCoordinator()
        let destination = NavigationDestination.video(.global("test123"))

        coordinator.navigate(to: destination)

        #expect(coordinator.router.stack(for: .home) == [destination])
    }

    @Test("Multiple navigations stack in order")
    func multipleNavigations() {
        let coordinator = NavigationCoordinator()

        coordinator.navigate(to: .video(.global("1")))
        coordinator.navigate(to: .video(.global("2")))
        coordinator.navigate(to: .video(.global("3")))

        #expect(coordinator.router.stack(for: .home) == [
            .video(.global("1")),
            .video(.global("2")),
            .video(.global("3")),
        ])
    }

    @Test("Each section keeps its own stack")
    func perSectionStacks() {
        let coordinator = NavigationCoordinator()

        coordinator.navigate(to: .video(.global("1")))
        coordinator.router.select(.search)
        coordinator.navigate(to: .video(.global("2")))

        #expect(coordinator.router.stack(for: .home) == [.video(.global("1"))])
        #expect(coordinator.router.stack(for: .search) == [.video(.global("2"))])
    }

    @Test("Pop to root clears the selected stack only")
    func popToRoot() {
        let coordinator = NavigationCoordinator()
        coordinator.navigate(to: .video(.global("1")))
        coordinator.router.select(.search)
        coordinator.navigate(to: .video(.global("2")))

        coordinator.router.popToRoot()

        #expect(coordinator.router.stack(for: .search).isEmpty)
        #expect(coordinator.router.stack(for: .home).count == 1)
    }

    @Test("The selected stack still pops")
    func selectedStackPops() {
        let router = NavigationRouter()
        router.push(.history)

        router.path(for: .home).wrappedValue = []

        #expect(router.stack(for: .home).isEmpty)
    }

    @Test("Settings open as a sheet of Home")
    func settingsOpenOnHome() {
        let coordinator = NavigationCoordinator()
        coordinator.router.select(.search)

        coordinator.navigate(to: .settings)

        #expect(coordinator.router.selection == .home)
        #expect(coordinator.router.pendingSettingsSheet)
        #expect(coordinator.router.stack(for: .search).isEmpty)
    }
}

// MARK: - ConnectivityMonitor Tests

@Suite("ConnectivityMonitor Tests")
@MainActor
struct ConnectivityMonitorTests {

    @Test("Initial state assumes online")
    func initialState() {
        let monitor = ConnectivityMonitor()

        // By default, assume online until NWPathMonitor reports otherwise
        #expect(monitor.isOnline == true)
    }
}

// MARK: - LinkActionParser Tests

@Suite("LinkActionParser Tests")
struct LinkActionParserTests {
    let parser = LinkActionParser()

    private func parse(_ string: String) -> LinkAction? {
        parser.parse(URL(string: string)!)
    }

    @Test("Encoded and raw url= give the same inner link with its own query")
    func encodedAndRawTargets() {
        let inner = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123")!
        #expect(parse("yattee://queue?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ%26list%3DPL123") == .addToQueue(inner))
        #expect(parse("yattee://queue?url=https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123") == .addToQueue(inner))
    }

    @Test("Play takes the action's t, falling back to the link's own")
    func playStartTime() {
        #expect(parse("yattee://play?url=https://youtu.be/dQw4w9WgXcQ&t=1m30s")
            == .play(URL(string: "https://youtu.be/dQw4w9WgXcQ")!, startTime: 90))
        #expect(parse("yattee://play?url=https%3A%2F%2Fyoutu.be%2FdQw4w9WgXcQ%3Ft%3D42")
            == .play(URL(string: "https://youtu.be/dQw4w9WgXcQ?t=42")!, startTime: 42))
        #expect(parse("yattee://play?url=https://youtu.be/dQw4w9WgXcQ")
            == .play(URL(string: "https://youtu.be/dQw4w9WgXcQ")!, startTime: nil))
    }

    @Test("x-callback parameters end the raw url")
    func callbackParametersEndURL() {
        let action = parse("yattee://bookmark?url=https://www.youtube.com/watch?v=dQw4w9WgXcQ&x-success=shortcuts://done")
        #expect(action == .bookmark(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!))
    }

    @Test("Every target verb parses", arguments: [
        ("play-next", LinkAction.playNext(URL(string: "https://youtu.be/abc")!)),
        ("queue", .addToQueue(URL(string: "https://youtu.be/abc")!)),
    ])
    func targetVerbs(_ verb: String, _ expected: LinkAction) {
        #expect(parse("yattee://\(verb)?url=https://youtu.be/abc") == expected)
    }

    @Test("Missing, local or non-web targets are rejected")
    func badTargets() {
        #expect(parse("yattee://play") == nil)
        #expect(parse("yattee://play?url=") == nil)
        #expect(parse("yattee://play?url=file:///etc/hosts") == nil)
        #expect(parse("yattee://queue?url=javascript:alert(1)") == nil)
    }

    @Test("Player commands")
    func playerCommands() {
        #expect(parse("yattee://player/pause") == .player(.pause))
        #expect(parse("yattee://player/play") == .player(.play))
        #expect(parse("yattee://player/toggle") == .player(.toggle))
        #expect(parse("yattee://player/next") == .player(.next))
        #expect(parse("yattee://player/previous") == .player(.previous))
        #expect(parse("yattee://player/close") == .player(.close))
        #expect(parse("yattee://player/seek?t=90") == .player(.seek(to: 90)))
        #expect(parse("yattee://player/seek?t=1m") == .player(.seek(to: 60)))
        #expect(parse("yattee://player/seek?by=-10") == .player(.seekBy(-10)))
        #expect(parse("yattee://player/rate?value=1.5") == .player(.rate(1.5)))
    }

    @Test("Invalid player commands are rejected")
    func badPlayerCommands() {
        #expect(parse("yattee://player") == nil)
        #expect(parse("yattee://player/explode") == nil)
        #expect(parse("yattee://player/seek") == nil)
        #expect(parse("yattee://player/seek?by=nan") == nil)
        #expect(parse("yattee://player/rate?value=0") == nil)
        #expect(parse("yattee://player/rate?value=inf") == nil)
    }

    @Test("Screen links are not actions, and the router leaves action hosts alone")
    func separationFromRouter() {
        #expect(parse("yattee://playlist/PL123") == nil)
        #expect(parse("yattee://video/abc") == nil)
        #expect(URLRouter().route(URL(string: "yattee://play?url=https://youtu.be/abc")!) == nil)
        #expect(URLRouter().route(URL(string: "yattee://player/pause")!) == nil)
    }

    @Test("Only play dismisses sheets")
    func actionTraits() {
        let url = URL(string: "https://youtu.be/abc")!
        #expect(LinkAction.play(url, startTime: nil).dismissesPresentations)
        #expect(!LinkAction.player(.pause).dismissesPresentations)
        #expect(!LinkAction.bookmark(url).dismissesPresentations)
    }
}

// MARK: - XCallback Tests

@Suite("XCallback Tests")
struct XCallbackTests {
    private func url(_ string: String) -> URL { URL(string: string)! }

    @Test("x-callback-url requests parse to the same actions as plain links")
    func actionsThroughXCallback() {
        let parser = LinkActionParser()
        #expect(parser.parse(url("yattee://x-callback-url/player/seek?t=9&x-success=shortcuts%3A%2F%2Fok")) == .player(.seek(to: 9)))
        #expect(parser.parse(url("yattee://x-callback-url/player/state")) == .player(.state))
        #expect(parser.parse(url("yattee://x-callback-url/queue?url=https://www.youtube.com/watch?v=abc&list=PL1&x-success=shortcuts%3A%2F%2Fok"))
            == .addToQueue(url("https://www.youtube.com/watch?v=abc&list=PL1")))
        #expect(parser.parse(url("yattee://x-callback-url/play?url=https%3A%2F%2Fyoutu.be%2Fabc&t=30"))
            == .play(url("https://youtu.be/abc"), startTime: 30))
        #expect(parser.parse(url("yattee://x-callback-url")) == nil)
        #expect(parser.parse(url("yattee://x-callback-url/explode")) == nil)
    }

    @Test("Callbacks are read from the request, and only for x-callback-url")
    func callbacksParse() throws {
        let callback = try #require(XCallback(url("yattee://x-callback-url/player/pause?x-success=shortcuts%3A%2F%2Fx-callback-url%2Fok%3Fid%3D1&x-error=shortcuts%3A%2F%2Ferr&x-cancel=shortcuts%3A%2F%2Fcancel&x-source=Shortcuts")))
        #expect(callback.success == url("shortcuts://x-callback-url/ok?id=1"))
        #expect(callback.error == url("shortcuts://err"))
        #expect(callback.cancel == url("shortcuts://cancel"))
        #expect(callback.source == "Shortcuts")
        #expect(XCallback(url("yattee://player/pause?x-success=shortcuts%3A%2F%2Fok")) == nil)
    }

    @Test("File and script callbacks are ignored")
    func unsafeCallbacks() throws {
        let callback = try #require(XCallback(url("yattee://x-callback-url/player/pause?x-success=file%3A%2F%2F%2Ftmp%2Fx&x-error=javascript%3Aalert(1)")))
        #expect(callback.success == nil)
        #expect(callback.error == nil)
    }

    @Test("Success appends values, keeping the callback's own query, escaping & = +")
    func successURL() throws {
        let callback = try #require(XCallback(url("yattee://x-callback-url/play?x-success=shortcuts%3A%2F%2Fok%3Fid%3D1")))
        let result = try #require(callback.url(for: .success(["title": "Rock & Roll = 1+1", "videoID": "abc"])))
        #expect(result.absoluteString == "shortcuts://ok?id=1&title=Rock%20%26%20Roll%20%3D%201%2B1&videoID=abc")
        let items = URLComponents(url: result, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items?.first { $0.name == "title" }?.value == "Rock & Roll = 1+1")
    }

    @Test("Failure goes to x-error; cancel to x-cancel, else x-error")
    func failureAndCancel() throws {
        let both = try #require(XCallback(url("yattee://x-callback-url/play?x-error=app%3A%2F%2Ferr&x-cancel=app%3A%2F%2Fcancel")))
        #expect(both.url(for: .failure(code: "noSource", message: "No source"))?.absoluteString == "app://err?errorCode=noSource&errorMessage=No%20source")
        #expect(both.url(for: .cancelled) == url("app://cancel"))
        #expect(both.url(for: .success()) == nil)

        let errorOnly = try #require(XCallback(url("yattee://x-callback-url/play?x-error=app%3A%2F%2Ferr")))
        #expect(errorOnly.url(for: .cancelled)?.absoluteString == "app://err?errorCode=cancelled&errorMessage=Cancelled")
    }

    @Test("The router leaves x-callback-url alone")
    func routerIgnoresXCallback() {
        #expect(URLRouter().route(url("yattee://x-callback-url/play?url=https://youtu.be/abc")) == nil)
    }
}
