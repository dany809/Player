import XCTest

/// Uses the app like a finger does, and checks what each tap opens.
/// The songs, artwork and lyrics are made up, except in the last two tests,
/// which play real songs.
@MainActor
final class TapTests: XCTestCase {
    private var app: XCUIApplication!
    private let environment = ProcessInfo.processInfo.environment
    /// On the Mac, not in the simulator, so that the workflow can pick it up.
    private var folder: URL {
        let url = URL(fileURLWithPath: environment["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory())
            .appendingPathComponent("Library/Caches/player-taps")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    override func setUp() async throws { continueAfterFailure = true }

    private func start(_ screen: String, old: String = "") {
        app = XCUIApplication(bundleIdentifier: "stream.yattee.app")
        app.launchEnvironment = ["PLAYER_DEMO": screen, "PLAYER_THEME": "dark", "PLAYER_OLD": old, "PLAYER_REPORT": folder.appendingPathComponent("state.json").path]
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("state.json"))
        app.launch()
    }

    private func picture(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
    }

    private func note(_ text: String) {
        print("NOTE " + text)
        let file = folder.appendingPathComponent("notes.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + text + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// What the player says it is doing.
    private var state: [String: Any] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("state.json")) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func wait(_ seconds: Double, until condition: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(seconds)
        while Date() < limit {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }

    private func tap(_ point: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    private var lyricsAreOpen: Bool { app.buttons["Close lyrics"].exists }

    private static let row = ["AirPlay", "Lyrics", "Queue", "Sleep timer", "Share"]

    private func button(_ name: String) -> XCUIElement {
        // The lyrics card is called Lyrics too. The one in the row is the small one.
        let found = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
        return found.filter(\.exists).min { $0.frame.width < $1.frame.width } ?? app.otherElements[name].firstMatch
    }

    /// Where every button of the row takes its taps: in the middle and near its top and bottom.
    private func tapRow(_ screen: String, old: String = "", edges: Bool = false) -> [String] {
        var wrong: [String] = []
        for name in Self.row {
            for (place, share) in edges ? [("middle", 0.5), ("top", 0.1), ("bottom", 0.9)] : [("middle", 0.5)] {
                start(screen, old: old)
                guard app.buttons["Queue"].waitForExistence(timeout: 40) else { wrong.append("\(name): no player"); break }
                // Lyrics are moving by then.
                RunLoop.current.run(until: Date().addingTimeInterval(2.2))
                let frame = button(name).frame
                tap(CGPoint(x: frame.midX, y: frame.minY + frame.height * share))
                RunLoop.current.run(until: Date().addingTimeInterval(1.6))
                let lyrics = lyricsAreOpen
                var opened = lyrics ? "lyrics" : "something else"
                switch name {
                case "Queue": if app.navigationBars.count > 0, !lyrics { opened = "queue" }
                case "Sleep timer": if app.buttons["15 minutes"].exists { opened = "timer" }
                case "Share": if app.otherElements["ActivityListView"].exists || app.navigationBars["UIActivityContentView"].exists { opened = "share sheet" }
                default: break
                }
                note("\(old.isEmpty ? "now" : "old " + old) \(screen) \(name) \(place) \(NSCoder.string(for: frame)) -> \(opened)")
                if place == "middle" { picture("tap-\(old.isEmpty ? "" : "old-" + old + "-")\(screen)-\(name.lowercased().replacingOccurrences(of: " ", with: "-"))") }
                if lyrics != (name == "Lyrics") { wrong.append("\(name) (\(place)) opened \(opened)") }
                app.terminate()
            }
        }
        return wrong
    }

    func testEveryButtonDoesItsOwnJob() {
        XCTAssertEqual(tapRow("player", edges: true), [])
    }

    func testEveryButtonDoesItsOwnJobInVideoMode() {
        XCTAssertEqual(tapRow("player-video"), [])
    }

    /// The layout before the fix. Shows whether these taps can find the bug at all.
    func testLayoutBeforeTheFix() {
        note("before the fix, wrong: \(tapRow("player", old: "all"))")
        note("only the glass from before, wrong: \(tapRow("player", old: "glass"))")
    }

    func testLyricsCardAndSwitch() {
        start("player")
        XCTAssertTrue(app.buttons["Queue"].waitForExistence(timeout: 40))
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        let cards = app.buttons.matching(NSPredicate(format: "label == %@", "Lyrics")).allElementsBoundByIndex
        let card = cards.max { $0.frame.width < $1.frame.width }
        tap(CGPoint(x: card?.frame.midX ?? 0, y: card?.frame.midY ?? 0))
        XCTAssertTrue(app.buttons["Close lyrics"].waitForExistence(timeout: 4), "the card opens the lyrics")
        app.buttons["Close lyrics"].tap()
        XCTAssertTrue(wait(5) { !lyricsAreOpen }, "the lyrics close")
        app.buttons["Show video"].tap()
        XCTAssertTrue(app.buttons["Audio only"].waitForExistence(timeout: 4), "the switch changes to video")
    }

    // MARK: - Real songs

    /// YouTube sometimes turns down the machines that run this.
    private func startRealSongs() throws {
        start("real")
        guard wait(60, until: { state["playback"] as? String == "playing" && (state["time"] as? Double ?? 0) > 1 }) else {
            note("real songs: not playing after 60 s, \(state)")
            picture("real-stuck")
            throw XCTSkip("YouTube didn't play here: \(state)")
        }
    }

    func testVideoShowsThePicture() throws {
        try startRealSongs()
        note("real song started: \(state)")
        XCTAssertEqual(state["stream"] as? String, "audio", "it starts with sound only")
        picture("real-audio")
        app.buttons["Show video"].tap()
        let shows = wait(40) { state["stream"] as? String == "video" && state["playback"] as? String == "playing" }
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        note("after a tap on Video: \(state)")
        picture("real-video")
        XCTAssertTrue(shows, "the picture is there")
        app.buttons["Audio only"].tap()
        XCTAssertTrue(wait(20) { state["stream"] as? String == "audio" && state["playback"] as? String == "playing" }, "it goes back to sound only")
        note("after a tap on Audio: \(state)")
        // A song that starts in video mode
        app.buttons["Show video"].tap()
        _ = wait(30) { state["stream"] as? String == "video" }
        app.buttons["Next"].tap()
        let title = state["title"] as? String
        XCTAssertTrue(wait(60) { state["title"] as? String != title && state["stream"] as? String == "video" && state["playback"] as? String == "playing" }, "the next song has its picture too")
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        note("next song in video mode: \(state)")
        picture("real-video-next")
    }

    func testShuffleFitsTheSong() throws {
        try startRealSongs()
        note("queue before shuffle: \(state["queue"] ?? "")")
        app.buttons["Shuffle"].tap()
        XCTAssertTrue(wait(15) { (state["label"] as? String ?? "").hasPrefix("Songs like") }, "matching songs arrive")
        note("queue after shuffle: \(state["label"] ?? "") \(state["queue"] ?? "")")
        let next = (state["queue"] as? [String])?.first
        app.buttons["Next"].tap()
        XCTAssertTrue(wait(60) { state["title"] as? String == next && state["playback"] as? String == "playing" }, "what the queue shows is what plays")
        note("playing: \(state["title"] ?? "")")
        picture("real-shuffle")
        app.buttons["Queue"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        picture("real-shuffle-queue")
    }
}
