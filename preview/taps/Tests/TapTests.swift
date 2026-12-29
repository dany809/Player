import XCTest

/// Uses the app like a finger does, and checks what each tap opens. Artwork,
/// lyrics, sound and picture come from this Mac. Shuffle asks YouTube Music.
@MainActor
final class TapTests: XCTestCase {
    private var app: XCUIApplication!
    /// On the Mac, not in the simulator, so that the workflow can pick it up.
    private var folder: URL {
        let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory()
        let url = URL(fileURLWithPath: home).appendingPathComponent("Library/Caches/player-taps")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { app?.terminate() }

    // MARK: Helpers

    private func start(_ screen: String, opensPlayer: Bool = true) {
        app = XCUIApplication(bundleIdentifier: "stream.yattee.app")
        app.launchEnvironment = ["PLAYER_DEMO": screen, "PLAYER_THEME": "dark", "PLAYER_REPORT": folder.appendingPathComponent("state.json").path]
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("state.json"))
        app.launch()
        if opensPlayer { XCTAssertTrue(app.buttons["Queue"].waitForExistence(timeout: 40), "the player opens") }
        rest(opensPlayer ? 2.2 : 7)
    }

    private func rest(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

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
    private var stream: String { state["stream"] as? String ?? "" }
    private var isPlaying: Bool { state["playback"] as? String == "playing" }
    private var time: Double { state["time"] as? Double ?? 0 }
    private var title: String { state["title"] as? String ?? "" }
    private var queue: [String] { state["queue"] as? [String] ?? [] }
    private var summary: String {
        "\(state["playback"] ?? "") \(stream) \(state["size"] ?? "") at \(Int(time)) s, waits for picture: \(state["awaitsPicture"] ?? ""), \(title)"
    }

    private func wait(_ seconds: Double, until condition: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(seconds)
        while Date() < limit {
            if condition() { return true }
            rest(0.25)
        }
        return condition()
    }

    /// Taps the place where a button is, as a finger would, whatever is on top of it.
    private func tap(_ name: String, at share: Double = 0.5, across: Double = 0.5) {
        // The lyrics card is called Lyrics too. The one in the row is the small one.
        let found = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
        guard let frame = found.map(\.frame).min(by: { $0.width < $1.width }) else { return XCTFail("no button \(name)") }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.minX + frame.width * across, dy: frame.minY + frame.height * share)).tap()
    }

    // MARK: The button row

    private func check(_ name: String, opens expected: @autoclosure () -> Bool, on screen: String = "player") {
        for (place, share, across) in [("middle", 0.5, 0.5), ("top left", 0.08, 0.08), ("bottom right", 0.92, 0.92)] {
            start(screen)
            let size = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.map(\.frame).min { $0.width < $1.width }
            tap(name, at: share, across: across)
            let opened = wait(8) { expected() }
            rest(1)
            let lyrics = app.buttons["Close lyrics"].exists
            note("\(name) \(NSCoder.string(for: size ?? .zero)) \(place): \(opened ? "opens" : "DOES NOT OPEN"), lyrics: \(lyrics)")
            if place == "middle" { picture("tap-\(name.lowercased().replacingOccurrences(of: " ", with: "-"))") }
            XCTAssertTrue(opened && lyrics == (name == "Lyrics"), "\(name) at its \(place)")
            app.terminate()
        }
    }

    func testRow1Lyrics() { check("Lyrics", opens: app.buttons["Close lyrics"].exists) }
    func testRow2Queue() { check("Queue", opens: app.navigationBars["Queue"].exists) }
    func testRow3SleepTimer() { check("Sleep timer", opens: app.buttons["15 minutes"].exists) }
    func testRow4Share() {
        check("Share", opens: app.otherElements["ActivityListView"].exists || app.cells["Copy"].exists || app.buttons["Copy"].exists)
    }

    func testRow5AirPlay() {
        start("player")
        tap("AirPlay")
        rest(2)
        picture("tap-airplay")
        XCTAssertFalse(app.buttons["Close lyrics"].exists, "AirPlay leaves the lyrics alone")
    }

    func testSleepTimerIsSet() {
        start("player")
        tap("Sleep timer")
        XCTAssertTrue(app.buttons["15 minutes"].waitForExistence(timeout: 6))
        app.buttons["15 minutes"].tap()
        XCTAssertTrue(wait(5) { !app.buttons["15 minutes"].exists }, "the sheet closes")
        tap("Sleep timer")
        XCTAssertTrue(app.buttons["Turn off the timer"].waitForExistence(timeout: 6), "the timer runs")
        rest(1)
        picture("sleep-timer-set")
    }

    func testLyricsCardAndStyles() {
        start("player")
        let cards = app.buttons.matching(NSPredicate(format: "label == %@", "Lyrics")).allElementsBoundByIndex
        cards.max { $0.frame.width < $1.frame.width }?.tap()
        XCTAssertTrue(app.buttons["Lyrics style"].waitForExistence(timeout: 6), "the card opens the lyrics")
        app.buttons["Lyrics style"].tap()
        XCTAssertTrue(app.buttons["Stage"].waitForExistence(timeout: 4), "the styles show")
        rest(1)
        picture("lyrics-styles")
        app.buttons["Stage"].tap()
        XCTAssertTrue(wait(5) { !app.buttons["Booklet"].exists }, "the styles step aside")
        picture("lyrics-stage-picked")
        app.buttons["Close lyrics"].tap()
        XCTAssertTrue(wait(5) { !app.buttons["Close lyrics"].exists }, "the lyrics close")
    }

    /// The words come from the database that knows when each one is sung, and it is credited.
    func testLyricsAreCredited() {
        start("player")
        tap("Lyrics")
        XCTAssertTrue(app.buttons["Lyrics style"].waitForExistence(timeout: 6), "the lyrics open")
        rest(2)
        picture("lyrics-by-word")
        for _ in 0..<8 where !app.links["Lyrics from Lastwave Lyrics"].exists && !app.buttons["Lyrics from Lastwave Lyrics"].exists { app.swipeUp(velocity: .fast) }
        let shows = app.links["Lyrics from Lastwave Lyrics"].exists || app.buttons["Lyrics from Lastwave Lyrics"].exists
        note("credit at the end of the lyrics: \(shows ? "shows" : "MISSING")")
        picture("lyrics-credit")
        XCTAssertTrue(shows, "the source is named")
    }

    // MARK: System menus elsewhere

    func testMenuOnHome() {
        start("home", opensPlayer: false)
        let song = app.staticTexts["Paper Moon"].firstMatch
        guard song.waitForExistence(timeout: 10) else { return note("no song on Home") }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: song.frame.midX, dy: song.frame.midY)).press(forDuration: 1.3)
        let opens = app.buttons["Play Next"].waitForExistence(timeout: 8) || app.buttons["Add to Playlist"].exists || app.buttons["Download"].exists
        note("menu of a song on Home: \(opens ? "opens" : "DOES NOT OPEN")")
        picture("menu-home")
    }

    func testMenuInQueue() {
        start("player")
        tap("Queue")
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 6))
        rest(1)
        app.navigationBars["Queue"].buttons.element(boundBy: 0).tap()
        let opens = app.buttons["Shuffle"].waitForExistence(timeout: 10)
        note("menu in the queue: \(opens ? "opens" : "DOES NOT OPEN")")
        picture("menu-queue")
    }

    func testMenuOfASong() {
        start("player-video")
        let song = app.staticTexts["Slow Harbour"].firstMatch.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: song.midX, dy: song.midY)).press(forDuration: 1.3)
        let opens = app.buttons["Play Next"].waitForExistence(timeout: 10)
        note("menu of a song: \(opens ? "opens" : "DOES NOT OPEN")")
        picture("menu-song")
    }

    // MARK: Smoothness

    /// Marks the time, so that the samples of what the app was doing can be told apart.
    private func step(_ name: String, _ work: () -> Void) {
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        let from = clock.string(from: Date())
        work()
        let file = folder.appendingPathComponent("steps.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + "\(from) \(clock.string(from: Date())) \(name)\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// Flings a page up and down without asking the app anything, which would slow it.
    private func fling(_ times: Int, from low: Double = 0.78, to high: Double = 0.30) {
        let page = app.coordinate(withNormalizedOffset: .zero)
        let size = UIScreen.main.bounds.size
        func place(_ share: Double) -> XCUICoordinate { page.withOffset(CGVector(dx: size.width * 0.5, dy: size.height * share)) }
        for turn in 0..<times {
            let up = turn < times / 2 + 1
            place(up ? low : high).press(forDuration: 0.02, thenDragTo: place(up ? high : low), withVelocity: .fast, thenHoldForDuration: 0)
        }
    }

    func testSmoothLists() {
        for screen in ["big-home", "big-favorites", "big-history"] {
            start(screen, opensPlayer: false)
            picture(screen)
            step("scroll \(screen)") { fling(10) }
            step("rest \(screen)") { rest(4) }
            app.terminate()
        }
    }

    func testSmoothPlayer() {
        start("big-player")
        step("player playing") { rest(5) }
        let size = UIScreen.main.bounds.size
        let page = app.coordinate(withNormalizedOffset: .zero)
        step("swipe looks") {
            for _ in 0..<5 {
                page.withOffset(CGVector(dx: size.width * 0.8, dy: size.height * 0.28))
                    .press(forDuration: 0.02, thenDragTo: page.withOffset(CGVector(dx: size.width * 0.15, dy: size.height * 0.28)), withVelocity: .fast, thenHoldForDuration: 0)
                rest(1.2)
            }
        }
        step("scroll player") { fling(8, from: 0.9, to: 0.55) }
        app.terminate()
        start("big-player")
        step("open lyrics") { tap("Lyrics"); rest(2) }
        step("lyrics playing") { rest(6) }
        step("scroll lyrics") { fling(8) }
        app.terminate()
        start("big-player")
        step("open queue") { tap("Queue"); rest(2) }
        step("scroll queue") { fling(8) }
        picture("big-queue")
    }

    func testSmoothSearch() {
        start("big-search", opensPlayer: false)
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 10) else { return note("no search field") }
        step("open keyboard") { field.tap(); rest(1.5) }
        step("type") { field.typeText("paper moon") }
        rest(1)
        picture("big-search")
    }

    // MARK: Sound and picture

    func testVideoComesWhenAskedFor() {
        start("local")
        XCTAssertTrue(wait(30) { isPlaying && time > 1 }, "it plays")
        XCTAssertEqual(stream, "audio", "it starts with sound only")
        note("audio mode: \(summary)")
        app.buttons["Show video"].tap()
        XCTAssertTrue(wait(3) { state["awaitsPicture"] as? Bool == true }, "it says that the picture is on its way")
        picture("video-waiting")
        let before = time
        rest(1.5)
        XCTAssertTrue(isPlaying && time > before, "the sound goes on while it waits")
        XCTAssertTrue(wait(25) { stream == "video" && isPlaying }, "the picture comes")
        rest(4)
        note("after a tap on Video: \(summary)")
        picture("video-on")
        XCTAssertTrue(isPlaying && time > before, "it goes on from the same place")
        app.buttons["Audio only"].tap()
        let place = time
        XCTAssertTrue(wait(15) { stream == "audio" && isPlaying }, "it goes back to sound only")
        rest(3)
        XCTAssertTrue(time > place, "it goes on from the same place, not from the start")
        note("after a tap on Audio: \(summary)")
    }

    func testVideoModeFromTheStart() {
        start("local-video")
        XCTAssertTrue(wait(30) { isPlaying }, "it plays")
        note("video mode, start: \(summary)")
        XCTAssertTrue(wait(25) { stream == "video" && isPlaying }, "the picture joins the sound")
        rest(4)
        note("video mode, later: \(summary)")
        picture("video-from-start")
    }

    /// With the player open, the next song has to start right after the last one.
    func testSongsFollowEachOther() {
        start("local-short")
        XCTAssertTrue(wait(30) { isPlaying && time > 1 }, "it plays")
        let first = title
        XCTAssertTrue(wait(20) { time > 7.5 || title != first }, "it gets near the end")
        let near = Date()
        XCTAssertTrue(wait(20) { title != first && isPlaying && time > 0.2 }, "the next song plays")
        let gap = Date().timeIntervalSince(near)
        note(String(format: "from 7.5 s into a 9 s song to the next one playing: %.1f s", gap))
        picture("next-song")
        XCTAssertLessThan(gap, 5.5, "there is no countdown between songs")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Playing in'")).firstMatch.exists)
    }

    // MARK: Shuffle

    func testShuffleFitsTheSong() {
        start("local")
        XCTAssertTrue(wait(30) { isPlaying && time > 1 }, "it plays")
        note("queue before Shuffle: \(queue)")
        XCTAssertFalse(queue.contains { $0.contains("1 Hour") }, "no hour-long mix waits in the queue")
        app.buttons["Shuffle"].tap()
        XCTAssertTrue(wait(20) { (state["label"] as? String ?? "").hasPrefix("Songs like") }, "matching songs arrive")
        note("queue after Shuffle: \(state["label"] ?? "") \(queue)")
        picture("shuffle-on")
        for _ in 1...2 {
            let next = queue.first
            app.buttons["Next"].tap()
            XCTAssertTrue(wait(30) { title == next && isPlaying }, "what the queue shows is what plays")
            note("playing: \(title)")
        }
        app.buttons["Shuffle"].tap()
        rest(1)
        note("queue after turning Shuffle off: \(queue.prefix(5))")
    }
}
