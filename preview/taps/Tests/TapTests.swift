import XCTest

/// The player's buttons, menus, sound and picture, and how smoothly pages
/// scroll. Shuffle asks YouTube Music, everything else comes from this Mac.
@MainActor
final class TapTests: PlayerTestCase {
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
    func testRow2Queue() { check("Queue", opens: app.buttons["Shuffle and repeat"].exists) }
    func testRow3SleepTimer() { check("Sleep timer", opens: app.buttons["15 minutes"].exists) }
    func testRow4Share() {
        check("Share", opens: app.otherElements["ActivityListView"].exists || app.cells["Copy"].exists || app.buttons["Copy"].exists)
        // What is shared has a name, and not only an address
        start("player")
        tap("Share")
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Paper Moon – Nova Lane")).firstMatch
        let shows = named.waitForExistence(timeout: 12)
        rest(3)
        picture("share-sheet")
        writeTree("share")
        XCTAssertTrue(shows, "the share sheet names the song and the artist")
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
        app.buttons["Stop after this song"].tap()
        rest(1.5)
        tap("Sleep timer")
        rest(1)
        picture("sleep-timer-song")
        XCTAssertFalse(app.buttons["Stop after this song"].exists, "it is set for the end of the song")
    }

    /// The music stops at the end of the song, and not in the middle of the next one.
    func testStopsAfterThisSong() {
        start("local-short")
        XCTAssertTrue(wait(30) { isPlaying && time > 0.5 }, "it plays")
        tap("Sleep timer")
        XCTAssertTrue(app.buttons["Stop after this song"].waitForExistence(timeout: 6))
        app.buttons["Stop after this song"].tap()
        let first = title
        rest(16)
        note("after the end of the song: \(summary)")
        XCTAssertTrue(!isPlaying, "it is quiet")
        XCTAssertTrue(title == first || time < 1, "and the next song has not begun")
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

    /// In slow motion, to see that no words show twice while the lines change.
    func testLyricLinesChange() {
        start("player", slow: 6)
        film("line-card", frames: 26)
        tap("Lyrics")
        XCTAssertTrue(app.buttons["Lyrics style"].waitForExistence(timeout: 12), "the lyrics open")
        rest(3)
        film("line-lines", frames: 22)
        app.terminate()
        start("lyrics-stage", opensPlayer: false, slow: 6)
        rest(2)
        film("line-stage", frames: 26)
    }

    // MARK: System menus elsewhere

    func testMenuOnHome() {
        start("home", opensPlayer: false)
        let song = app.staticTexts["Paper Moon"].firstMatch
        guard song.waitForExistence(timeout: 10) else { return note("no song on Home") }
        hold(song)
        let opens = app.buttons["Play Next"].waitForExistence(timeout: 8) || app.buttons["Add to Playlist"].exists
        note("menu of a song on Home: \(opens ? "opens" : "DOES NOT OPEN")")
        picture("menu-home")
    }

    func testMenuInQueue() {
        start("player")
        tap("Queue")
        XCTAssertTrue(app.buttons["Shuffle and repeat"].waitForExistence(timeout: 6))
        rest(1)
        app.buttons["Shuffle and repeat"].firstMatch.tap()
        let opens = app.buttons["Shuffle"].waitForExistence(timeout: 10)
        note("menu in the queue: \(opens ? "opens" : "DOES NOT OPEN")")
        picture("menu-queue")
    }

    func testMenuOfASong() {
        start("player-video")
        // The one in the player, and not on the page behind it.
        let player = app.descendants(matching: .any)["player.expandedSheet"].firstMatch
        // The first of Up Next, or of the related songs once they are there. A row is
        // one button that says the song, the artist and the length.
        let rows = player.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Slow Harbour, ", "Paper Moon, "))
        guard rows.firstMatch.waitForExistence(timeout: 10) else {
            writeTree("menu-song")
            picture("menu-song-missing")
            return XCTFail("the player shows no other songs")
        }
        hold(rows.firstMatch)
        let opens = app.buttons["Play Next"].waitForExistence(timeout: 10)
        note("menu of a song: \(opens ? "opens" : "DOES NOT OPEN")")
        picture("menu-song")
        XCTAssertTrue(opens, "a long press on a song in the player opens its menu")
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

    /// The lyrics stay alive, however long somebody scrolls through them while they move on.
    func testLyricsScrollForLong() {
        for turn in 0..<8 {
            start("big-player")
            tap("Lyrics")
            rest(turn % 2 == 0 ? 1 : 4)
            for pause in [0.0, 3.3, 0.8] { fling(8); rest(pause) }
            XCTAssertTrue(app.buttons["Close lyrics"].waitForExistence(timeout: 20), "round \(turn + 1)")
            keepLog("lyrics-long-\(turn)")
            app.terminate()
        }
    }

    /// No other long page stands still either.
    func testPagesScrollForLong() {
        for screen in ["big-home", "big-favorites", "big-history", "artist", "search-results"] {
            start(screen, opensPlayer: false)
            rest(2)
            for pause in [0.0, 0.7, 2.0, 0.2] { fling(8); rest(pause) }
            XCTAssertTrue(app.buttons["Search"].firstMatch.waitForExistence(timeout: 20), screen)
            app.terminate()
        }
        start("big-player")
        for pause in [0.0, 0.7, 2.0, 0.2] { fling(8, from: 0.9, to: 0.55); rest(pause) }
        tap("Queue")
        rest(1)
        for pause in [0.0, 0.7, 2.0, 0.2] { fling(8); rest(pause) }
        XCTAssertTrue(app.buttons["Shuffle and repeat"].waitForExistence(timeout: 20), "the queue")
    }

    /// How the lyrics page feels under a finger.
    func testSmoothLyrics() {
        for turn in 0..<2 {
            start("big-player")
            rest(4)
            step("open lyrics") { tap("Lyrics"); rest(2) }
            step("lyrics playing") { rest(6) }
            picture("smooth-playing-\(turn)")
            step("scroll lyrics") { fling(8) }
            rest(1)
            picture("smooth-lyrics-\(turn)")
            let steps = (try? String(contentsOf: folder.appendingPathComponent("steps.txt"), encoding: .utf8)) ?? ""
            let stalls = (try? String(contentsOf: folder.appendingPathComponent("stalls.txt"), encoding: .utf8)) ?? ""
            try? (steps + "== stalls\n" + stalls).write(to: folder.appendingPathComponent("log-smooth-lyrics-\(turn).txt"), atomically: true, encoding: .utf8)
            app.terminate()
        }
    }

    func testLyricsFrames() {
        for turn in 0..<2 {
            let file = folder.appendingPathComponent("frames.txt")
            try? FileManager.default.removeItem(at: file)
            start("lyrics-scrolling", opensPlayer: false)
            rest(20)
            picture("frames-\(turn)")
            _ = wait(40) { FileManager.default.fileExists(atPath: file.path) }
            for line in ((try? String(contentsOf: file, encoding: .utf8)) ?? "nothing").split(separator: "\n") { note(String(line)) }
            app.terminate()
        }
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
        // Unless it took so long until here that the picture is there already.
        XCTAssertTrue(wait(3) { state["awaitsPicture"] as? Bool == true || stream == "video" }, "it says that the picture is on its way")
        picture("video-waiting")
        let before = time
        // On a slow Mac the picture can be there already, and is being loaded.
        XCTAssertTrue(wait(10) { isPlaying && time > before + 1 }, "the sound goes on while it waits")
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
            tap("Next")
            XCTAssertTrue(wait(30) { title == next && isPlaying }, "what the queue shows is what plays")
            note("playing: \(title)")
        }
        app.buttons["Shuffle"].tap()
        rest(1)
        note("queue after turning Shuffle off: \(queue.prefix(5))")
    }
}
