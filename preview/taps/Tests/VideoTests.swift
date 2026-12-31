import XCTest

/// Video mode: everything one can do with it while music plays.
@MainActor
final class VideoTests: PlayerTestCase {
    private var failures = 0

    @discardableResult
    private func expect(_ condition: Bool, _ what: String, line: UInt = #line) -> Bool {
        note("\(condition ? "ok     " : "FAILED ") \(what)")
        if !condition {
            failures += 1
            let test = name.split(separator: " ").last.map { $0.dropLast() } ?? ""
            writeTree("\(test)-\(line)")
            keepLog("\(test)-\(line)")
            picture("failed-\(test)-\(line)")
            XCTFail(what, line: line)
        }
        return condition
    }

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = true
        failures = 0
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    // MARK: What is heard and seen

    /// One look at every engine that has a song, as mpv has it.
    private struct Look {
        let at: Double, time: Double, stream: String, title: String, hasPicture: Bool, frameAge: Double, old: [String: Any]?, new: [String: Any]?

        static func isHeard(_ song: [String: Any]?) -> Bool {
            guard let song, song["plays"] as? Bool == true, song["pause"] as? String == "no", song["ao-mute"] as? String != "yes" else { return false }
            let left = song["left"] as? Double ?? 0
            return volume(song) > 4 && left > 0.03 && (song["core-idle"] as? String == "no" || (left < 4.5 && song["eof-reached"] as? String == "yes"))
        }
        static func volume(_ song: [String: Any]?) -> Double { Double(song?["ao-volume"] as? String ?? "") ?? -1 }
        var isHeard: Bool { Look.isHeard(old) || Look.isHeard(new) }
    }

    private var looks: [Look] {
        let text = (try? String(contentsOf: folder.appendingPathComponent("trace.txt"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { line in
            guard let read = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
            return Look(
                at: read["at"] as? Double ?? 0, time: read["time"] as? Double ?? 0, stream: read["stream"] as? String ?? "", title: read["title"] as? String ?? "",
                hasPicture: read["picture"] as? Bool == true && (read["new"] as? [String: Any])?["vid"] as? String ?? "no" != "no", frameAge: read["frameAge"] as? Double ?? 0, old: read["old"] as? [String: Any], new: read["new"] as? [String: Any]
            )
        }
    }

    /// The longest time without any sound since a moment, and the longest without the picture.
    private func gaps(since start: Date, until end: Date = Date()) -> (sound: Double, picture: Double, clock: Double) {
        let part = looks.filter { $0.at > start.timeIntervalSince1970 && $0.at < end.timeIntervalSince1970 }
        func longest(_ isThere: (Look) -> Bool) -> Double {
            var last = part.first?.at ?? 0, most = 0.0
            for look in part { if isThere(look) { last = look.at } else { most = max(most, look.at - last) } }
            return most
        }
        // How long the time under the song stood still
        var most = 0.0, since = part.first
        for look in part { if look.time != since?.time { since = look } else if let since { most = max(most, look.at - since.at) } }
        return (longest(\.isHeard), longest(\.hasPicture), most)
    }

    private func noteGaps(_ what: String, since start: Date) {
        rest(0.3)
        let found = gaps(since: start)
        let part = looks.filter { $0.at > start.timeIntervalSince1970 && $0.hasPicture }
        // How far the picture was behind the sound, and how much faster than the clock it went
        let behind = part.map { abs(Double($0.new?["avsync"] as? String ?? "") ?? 0) }.max() ?? 0
        note(String(format: "        %@: no sound for %.2f s, no picture for %.2f s, the time stood still for %.2f s, sound and picture %.2f s apart", what, found.sound, found.picture, found.clock, behind))
    }

    /// The player asked for a picture again that stood still. Only a broken connection may lead to that.
    private var asksForPicture: Bool {
        ((try? String(contentsOf: folder.appendingPathComponent("applog.txt"), encoding: .utf8)) ?? "").contains("the picture stands still")
    }

    private func keepTrace(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("log-\(name)-trace.txt"))
        try? FileManager.default.copyItem(at: folder.appendingPathComponent("trace.txt"), to: folder.appendingPathComponent("log-\(name)-trace.txt"))
    }

    private var hasPicture: Bool { state["picture"] as? Bool == true }
    private var isSideways: Bool { app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }
    /// The middle of the video in the upright player.
    private let onVideo = CGPoint(x: 215, y: 170)

    private func startsWithPicture(_ screen: String = "local-video", clip: String = "", after seconds: Double = 0, sound: String = "") -> Bool {
        start(screen, sound: sound, clip: clip, pictureAfter: seconds, traced: true)
        return expect(wait(40) { stream == "video" && isPlaying && hasPicture && time > 1 }, "a video plays: \(summary)")
    }

    // MARK: Looking around

    func testStart() {
        start("local-video", opensPlayer: false, pictureAfter: 4, traced: true)
        let begin = Date()
        film("v-start", frames: 36, every: 0.02)
        expect(wait(30) { stream == "video" && isPlaying && hasPicture }, "the picture joins the sound: \(summary)")
        rest(3)
        noteGaps("from the start until the picture is there", since: begin.addingTimeInterval(3))
        picture("v-start-later")
        keepLog("v-start")
        keepTrace("v-start")
    }

    /// A picture that can't be added to the sound still comes, together with it.
    func testPictureThatIsRefusedOnce() {
        start("local-video", clip: "flaky", pictureAfter: 4, traced: true)
        let begin = Date()
        expect(wait(60) { stream == "video" && isPlaying && hasPicture && time > 5 }, "it comes the second time: \(summary)")
        rest(2)
        noteGaps("until the picture is there", since: begin.addingTimeInterval(3))
        picture("v-flaky")
        keepLog("v-flaky")
    }

    func testPages() {
        guard startsWithPicture() else { return }
        rest(2)
        picture("v-portrait")
        writeTree("v-portrait")
        touch(onVideo)
        rest(0.7)
        picture("v-portrait-buttons")
        writeTree("v-portrait-buttons")
        rest(4)
        picture("v-portrait-buttons-gone")
        for (index, name) in ["Lyrics", "Queue", "Sleep timer", "Share"].enumerated() {
            if index > 0 { app.terminate(); guard startsWithPicture() else { return } }
            tap(name)
            rest(2.2)
            picture("v-page-" + (name.split(separator: " ").last ?? "").lowercased())
            writeTree("v-page-" + (name.split(separator: " ").last ?? "").lowercased())
        }
        app.terminate()
        guard startsWithPicture() else { return }
        for turn in 1...3 {
            app.swipeUp(velocity: .slow)
            rest(1.2)
            picture("v-scrolled-\(turn)")
        }
        writeTree("v-scrolled")
    }

    func testNextAndPrevious() {
        guard startsWithPicture() else { return }
        rest(3)
        // After some seconds, Previous goes to the start of the song. Then to the one before.
        for (index, name) in ["Next", "Previous", "Previous", "Next"].enumerated() {
            let before = title, begin = Date(), restarts = index == 1
            tap(name)
            film("v-\(index)-\(name.lowercased())", frames: restarts ? 4 : 26, every: 0.02)
            if restarts {
                expect(wait(3) { title == before && isPlaying && time < 3 }, "Previous goes to the start: \(summary)")
            } else {
                expect(wait(20) { title != before && stream == "video" && isPlaying && hasPicture }, "\(name): \(summary)")
                rest(3)
            }
            noteGaps(restarts ? "to the start" : name, since: begin)
            if !restarts { picture("v-\(index)-\(name.lowercased())-later") }
        }
        keepLog("v-next")
        keepTrace("v-next")
    }

    // MARK: The next song stands ready

    private var isNextReady: Bool { let next = state["next"] as? String ?? ""; return !next.isEmpty && state["ahead"] as? String == next }
    /// What mpv has open is the song that the player shows.
    private var isRightSong: Bool {
        let id = state["id"] as? String ?? ""
        return !id.isEmpty && (state["opened"] as? String ?? "").contains(id)
    }

    /// Next is heard at once, with only sound and with a video, and it is always the right song.
    func testNextStandsReady() {
        for video in [false, true] {
            let kind = video ? "video" : "sound"
            start(video ? "local-video" : "local", pictureAfter: 0, traced: true)
            guard expect(wait(40) { isPlaying && time > 1 && stream == (video ? "video" : "audio") }, "\(kind) plays: \(summary)") else { return }
            // There are three songs of a usual length.
            for turn in 1...2 {
                let since = Date()
                guard expect(wait(20) { isNextReady }, "the next \(kind) stands ready") else { break }
                note(String(format: "        it was ready %.1f s later, at %.1f s", Date().timeIntervalSince(since), time))
                let before = title
                // One of them stands there for longer than the server waits
                rest(turn == 2 ? 35 : 1.5)
                let begin = Date()
                tap("Next")
                expect(wait(10) { title != before && isPlaying && time > 0.6 && isRightSong && (!video || hasPicture) }, "it plays: \(summary)")
                noteGaps("Next, \(kind) \(turn)", since: begin)
                expect(gaps(since: begin).sound < 0.35, "it is heard at once")
                picture("ready-\(kind)-\(turn)")
                // Everything of it is loaded now, or goes on loading.
                let place = time
                rest(turn == 2 ? 20 : 1)
                expect(wait(3) { isPlaying && time > place + (turn == 2 ? 18 : 0.7) }, "and goes on: \(summary), loaded until \(Int(state["loaded"] as? Double ?? 0)) s")
            }
            keepLog("ready-\(kind)")
            keepTrace("ready-\(kind)")
            app.terminate()
        }
    }

    /// The connection breaks off in the middle. The song goes on from there, and doesn't make way for the next one.
    func testSongThatBreaksOff() {
        start("local", clip: "breaks", pictureAfter: 0, traced: true)
        guard expect(wait(40) { isPlaying && time > 1 }, "a song plays: \(summary)") else { return }
        let song = title
        note("        loaded until \(Int(state["loaded"] as? Double ?? 0)) s")
        expect(wait(90) { time > 66 || title != song }, "it goes on: \(summary)")
        expect(title == song && isPlaying && isRightSong, "and it is still the same song: \(summary)")
        noteGaps("where it broke off", since: Date().addingTimeInterval(-20))
        keepLog("breaks-off")
        keepTrace("breaks-off")
    }

    /// The connection of the picture breaks off, as on the way out of the house. The sound has all that it needs.
    func testPictureThatStandsStill() {
        guard startsWithPicture(clip: "halts") else { return }
        let song = title, begin = Date()
        expect(wait(120) { time > 80 || title != song }, "it goes on: \(summary)")
        expect(title == song && isPlaying && hasPicture, "and it is still the same video: \(summary)")
        expect((state["frameAge"] as? Double ?? 99) < 1.5, "the picture moves: the last frame came \(state["frameAge"] ?? "?") s ago")
        let part = looks.filter { $0.at > begin.timeIntervalSince1970 + 3 }
        note(String(format: "        it stood still for %.1f s at most, and there was no sound for %.2f s", part.map(\.frameAge).max() ?? 0, gaps(since: begin).sound))
        picture("v-halts")
        expect(asksForPicture, "the player noticed it")
        keepLog("v-halts")
        keepTrace("v-halts")
    }

    /// The rest of the picture can't be had at all. The sound goes on, under the cover.
    func testPictureThatIsGone() {
        guard startsWithPicture(clip: "ends") else { return }
        let song = title, begin = Date()
        expect(wait(120) { time > 90 || title != song }, "it goes on: \(summary)")
        expect(title == song && isPlaying && stream == "audio" && !hasPicture, "only the sound, and the same song: \(summary)")
        note(String(format: "        there was no sound for %.2f s", gaps(since: begin).sound))
        picture("v-gone")
        keepLog("v-gone")
        keepTrace("v-gone")
    }

    /// Something else comes next, after one stood ready already. It never plays under the wrong name.
    func testNextChangesItsMind() {
        start("local", pictureAfter: 0, traced: true)
        guard expect(wait(40) { isPlaying && time > 1 }, "a song plays: \(summary)"), expect(wait(20) { isNextReady }, "the next one stands ready") else { return }
        // Another mode
        tap("Show video")
        expect(wait(20) { stream == "video" && hasPicture && isPlaying }, "its video shows: \(summary)")
        expect(wait(20) { isNextReady }, "the next video stands ready")
        tap("Audio only")
        rest(0.3)
        var before = title
        tap("Next")
        expect(wait(12) { title != before && stream == "audio" && isPlaying && time > 0.6 && isRightSong }, "Next right after a change to Audio: \(summary)")
        // Another order
        expect(wait(20) { isNextReady }, "the next one stands ready")
        let ready = state["ahead"] as? String ?? ""
        tap("Shuffle")
        rest(2.5)
        note("        shuffled: \(state["next"] as? String == ready ? "the same one comes next" : "another one comes next")")
        before = title
        tap("Next")
        expect(wait(12) { title != before && isPlaying && time > 0.6 && isRightSong }, "Next in another order: \(summary)")
        // Quickly, before anything can be ready
        for turn in 1...4 {
            before = title
            guard state["next"] as? String != "" else { break }
            tap("Next")
            expect(wait(12) { title != before && isPlaying && time > 0.2 && isRightSong }, "Next in a hurry, \(turn): \(summary)")
        }
        // Away and back
        app.terminate()
        guard startsWithPicture() else { return }
        expect(wait(20) { isNextReady }, "the next video stands ready")
        XCUIDevice.shared.press(.home)
        rest(6)
        app.activate()
        expect(wait(20) { hasPicture && isPlaying }, "the picture is back: \(summary)")
        before = title
        var begin = Date()
        tap("Next")
        expect(wait(15) { title != before && isPlaying && hasPicture && time > 0.6 && isRightSong }, "Next right after coming back: \(summary)")
        noteGaps("Next after coming back", since: begin)
        // It stood ready while the connection went away
        expect(wait(20) { isNextReady }, "the next video stands ready")
        before = title
        begin = Date()
        tap("Previous")
        rest(1)
        tap("Previous")
        expect(wait(15) { title != before && isPlaying && hasPicture && isRightSong }, "Previous: \(summary)")
        keepLog("ready-other")
        keepTrace("ready-other")
    }

    func testSmallAndLargeAgain() {
        guard startsWithPicture() else { return }
        rest(2)
        let begin = Date()
        pull(from: 0.06, to: 0.85)
        film("v-small", frames: 22, every: 0.02)
        expect(wait(6) { state["expanded"] as? Bool == false }, "a pull closes the player")
        rest(2)
        picture("v-mini")
        writeTree("v-mini")
        let mini = app.descendants(matching: .any)["player.miniPlayer"].firstMatch
        // On its name
        touch(CGPoint(x: mini.frame.minX + mini.frame.width * 0.35, y: mini.frame.midY))
        film("v-large", frames: 22, every: 0.02)
        expect(wait(6) { state["expanded"] as? Bool == true }, "and a tap opens it")
        rest(2)
        picture("v-large-later")
        noteGaps("small and large again", since: begin)
        // Next while it is small
        pull(from: 0.06, to: 0.85)
        _ = wait(6) { state["expanded"] as? Bool == false }
        rest(1.5)
        let first = title
        app.buttons.matching(NSPredicate(format: "label == 'Next'")).firstMatch.tap()
        expect(wait(20) { title != first && isPlaying && stream == "video" && hasPicture }, "Next in the small player: \(summary)")
        rest(2)
        picture("v-mini-next")
        touch(CGPoint(x: mini.frame.minX + mini.frame.width * 0.35, y: mini.frame.midY))
        rest(3)
        picture("v-large-next")
        keepLog("v-small")
        keepTrace("v-small")
    }

    func testSideways() {
        guard startsWithPicture() else { return }
        rest(2)
        let begin = Date()
        XCUIDevice.shared.orientation = .landscapeLeft
        film("v-turn", frames: 18, every: 0.02)
        expect(wait(10) { isSideways }, "a video turns with the phone")
        rest(2)
        picture("v-wide")
        func showButtons() { rest(3.6); touch(CGPoint(x: app.frame.midX, y: app.frame.midY - 90)); rest(0.6) }
        showButtons()
        picture("v-wide-buttons")
        writeTree("v-wide-buttons")
        let first = title
        let next = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Next'")).firstMatch
        if next.exists {
            let place = CGPoint(x: next.frame.midX, y: next.frame.midY)
            showButtons()
            touch(place)
            film("v-wide-next", frames: 20, every: 0.02)
            expect(wait(20) { title != first && isPlaying && stream == "video" && hasPicture }, "Next while it is sideways: \(summary)")
            rest(3)
            picture("v-wide-next-later")
            expect(isSideways, "and it stays sideways")
        } else { note("        no button for the next song") }
        noteGaps("sideways", since: begin)
        XCUIDevice.shared.orientation = .portrait
        film("v-turn-back", frames: 18, every: 0.02)
        expect(wait(10) { !isSideways }, "and back")
        rest(2)
        picture("v-upright-again")
        keepLog("v-sideways")
        keepTrace("v-sideways")
    }

    /// The small window over other apps. Not every simulator has it.
    func testSmallWindow() {
        guard startsWithPicture() else { return }
        for round in 1...2 {
            rest(2)
            note("        a small window is \(state["pipPossible"] as? Bool == true ? "" : "not ")possible")
            touch(onVideo)
            rest(0.6)
            tap("Picture in Picture")
            let opened = wait(6) { state["pip"] as? String == "active" }
            note("        round \(round): the small window \(opened ? "opens" : "doesn't open"): \(summary)")
            picture("v-window-\(round)")
            guard opened else { continue }
            XCUIDevice.shared.press(.home)
            rest(3)
            picture("v-window-\(round)-home")
            app.activate()
            rest(2)
            picture("v-window-\(round)-back")
            // The player opens again, and the window goes
            let mini = app.descendants(matching: .any)["player.miniPlayer"].firstMatch
            if state["expanded"] as? Bool != true, mini.exists { touch(CGPoint(x: mini.frame.minX + mini.frame.width * 0.35, y: mini.frame.midY)) }
            expect(wait(8) { state["expanded"] as? Bool == true && state["pip"] as? String != "active" && isPlaying }, "the player is large again: \(summary)")
            rest(2)
            picture("v-window-\(round)-large")
        }
        keepLog("v-window")
    }

    /// The arrow on the video makes the player small. The music goes on.
    func testArrow() {
        guard startsWithPicture() else { return }
        rest(1)
        let before = title
        touch(onVideo)
        rest(0.6)
        tap("Make the player small")
        expect(wait(5) { state["expanded"] as? Bool == false && isPlaying && title == before }, "the arrow makes the player small: \(summary)")
        rest(1.5)
        picture("v-arrow")
        app.terminate()
        guard startsWithPicture() else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        _ = wait(8) { isSideways }
        func showButtons() { rest(3.8); touch(CGPoint(x: app.frame.midX, y: app.frame.midY - 90)); rest(0.5) }
        showButtons()
        picture("v-arrow-wide")
        showButtons()
        let arrow = app.buttons["player.closeButton"].firstMatch
        guard expect(arrow.waitForExistence(timeout: 2), "there is an arrow sideways too") else { return }
        let place = CGPoint(x: arrow.frame.midX, y: arrow.frame.midY)
        showButtons()
        touch(place)
        expect(wait(5) { state["expanded"] as? Bool == false && isPlaying }, "and sideways: \(summary)")
        rest(2)
        picture("v-arrow-wide-small")
    }

    // MARK: Between sound and picture

    func testAudioAndVideo() {
        guard startsWithPicture() else { return }
        rest(3)
        for turn in 1...2 {
            var begin = Date(), place = time
            tap("Audio only")
            film("v-to-audio-\(turn)", frames: 22, every: 0.02)
            expect(wait(15) { stream == "audio" && isPlaying && time > place }, "Audio: \(summary)")
            rest(3)
            noteGaps("from Video to Audio", since: begin)
            picture("v-audio-\(turn)")
            begin = Date(); place = time
            tap("Show video")
            film("v-to-video-\(turn)", frames: 26, every: 0.02)
            expect(wait(20) { stream == "video" && isPlaying && hasPicture && time > place }, "Video: \(summary)")
            rest(3)
            noteGaps("from Audio to Video", since: begin)
            picture("v-video-\(turn)")
        }
        keepLog("v-switch")
        keepTrace("v-switch")
    }

    func testAwayAndBack() {
        guard startsWithPicture() else { return }
        rest(2)
        for seconds in [2.0, 14.0] {
            XCUIDevice.shared.press(.home)
            rest(seconds)
            let begin = Date()
            app.activate()
            film("v-back-\(Int(seconds))", frames: 24, every: 0.02)
            expect(wait(20) { state["inFront"] as? Bool == true && isPlaying && hasPicture }, "after \(Int(seconds)) s away the picture is back: \(summary)")
            rest(3)
            noteGaps("back after \(Int(seconds)) s", since: begin)
            expect(!asksForPicture, "the picture never counted as standing still")
            picture("v-back-\(Int(seconds))-later")
        }
        keepLog("v-away")
        keepTrace("v-away")
    }

    /// One video goes over into the next while somebody looks at something else.
    func testCrossingWhileAway() {
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        _ = wait(20) { time > 9 }
        let first = title, begin = Date()
        XCUIDevice.shared.press(.home)
        guard expect(wait(40) { title != first && isPlaying && time > 7 && state["crossing"] as? Bool == false }, "away, the second song plays: \(summary)") else { return }
        noteGaps("from one into the next while away", since: begin)
        let back = Date(), second = title
        app.activate()
        film("v-away-cross", frames: 24, every: 0.02)
        expect(wait(15) { state["inFront"] as? Bool == true && isPlaying && hasPicture }, "and its picture is there: \(summary)")
        noteGaps("back in the app", since: back)
        // The engine of the first song plays the third one. It rested while the app was away.
        guard expect(wait(40) { title != second && isPlaying && time > 6 && state["crossing"] as? Bool == false }, "the third song follows: \(summary)") else { return }
        expect(hasPicture, "with its picture: \(summary)")
        picture("v-away-cross-third")
        keepLog("v-away-cross")
        keepTrace("v-away-cross")
    }

    /// Two songs later somebody looks at the phone again.
    func testLongAway() {
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        let first = title, begin = Date()
        XCUIDevice.shared.press(.home)
        guard expect(wait(50) { title != first && isPlaying && time > 7 }, "away, the second song plays: \(summary)") else { return }
        let second = title
        guard expect(wait(50) { title != second && isPlaying && time > 7 && state["crossing"] as? Bool == false }, "and the third one: \(summary)") else { return }
        noteGaps("two songs later", since: begin)
        let back = Date()
        app.activate()
        film("v-away-long", frames: 24, every: 0.02)
        expect(wait(15) { state["inFront"] as? Bool == true && isPlaying && hasPicture }, "its picture is there: \(summary)")
        rest(2)
        noteGaps("back in the app", since: back)
        picture("v-away-long-later")
        keepLog("v-away-long")
        keepTrace("v-away-long")
    }

    /// Two videos of an album, or two that follow without a crossfade, and what a tap does meanwhile.
    func testTouchingWhileCrossing() {
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        // Next while both are on the screen: the third one comes, and nothing of the others stays
        let first = title
        guard expect(wait(40) { title != first && state["crossing"] as? Bool == true && time > 1 }, "two videos cross: \(summary)") else { return }
        let second = title
        tap("Next")
        film("v-touch-next", frames: 14, every: 0.02)
        expect(wait(20) { title != second && title != first && isPlaying && hasPicture && state["crossing"] as? Bool == false }, "Next while they cross: \(summary)")
        rest(2)
        picture("v-touch-next-later")
        app.terminate()
        // Pause and go on
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        let start = title
        guard expect(wait(40) { title != start && state["crossing"] as? Bool == true && time > 1 }, "two videos cross again: \(summary)") else { return }
        tap("Pause")
        rest(1.5)
        picture("v-touch-pause")
        let place = time
        expect(state["playback"] as? String == "paused" && title != start, "it pauses: \(summary)")
        rest(1)
        expect(abs(time - place) < 0.3, "and stays there: \(summary)")
        tap("Play")
        expect(wait(5) { isPlaying && time > place + 1 && hasPicture }, "and goes on: \(summary)")
        picture("v-touch-play")
        app.terminate()
        // Audio while they cross
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        let before = title
        guard expect(wait(40) { title != before && state["crossing"] as? Bool == true && time > 1 }, "two videos cross a third time: \(summary)") else { return }
        let begin = Date()
        tap("Audio only")
        film("v-touch-audio", frames: 14, every: 0.02)
        expect(wait(8) { stream == "audio" && isPlaying }, "Audio while they cross: \(summary)")
        rest(4)
        noteGaps("Audio while they cross", since: begin)
        picture("v-touch-audio-later")
        keepLog("v-touch")
        keepTrace("v-touch")
    }

    func testShapes() {
        for clip in ["tall", "old"] {
            guard startsWithPicture(clip: clip) else { return }
            rest(2)
            picture("v-\(clip)")
            touch(onVideo)
            rest(0.7)
            picture("v-\(clip)-buttons")
            let whole = app.buttons["Fullscreen"].firstMatch
            if whole.exists { touch(CGPoint(x: whole.frame.midX, y: whole.frame.midY)) }
            rest(2.5)
            picture("v-\(clip)-whole")
            touch(CGPoint(x: app.frame.midX, y: app.frame.midY - 100))
            rest(0.6)
            picture("v-\(clip)-whole-buttons")
            writeTree("v-\(clip)-whole")
            app.terminate()
            guard startsWithPicture(clip: clip) else { return }
            XCUIDevice.shared.orientation = .landscapeLeft
            rest(3)
            picture("v-\(clip)-wide")
            XCUIDevice.shared.orientation = .portrait
            rest(2)
            picture("v-\(clip)-upright-again")
            app.terminate()
        }
    }

    /// The words over a video that fills the screen.
    func testWordsOnTheVideo() {
        guard startsWithPicture("local-words-video") else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        guard expect(wait(8) { isSideways }, "it turns") else { return }
        _ = wait(20) { time > 63 }
        film("v-words", frames: 24, every: 0.08)
        let toggle = app.buttons["Lyrics on the video"].firstMatch
        /// The buttons go by themselves. A tap brings them back, and one more would hide them.
        func showButtons() -> Bool {
            for _ in 0..<4 {
                if toggle.exists, toggle.isHittable { return true }
                touch(CGPoint(x: app.frame.midX, y: app.frame.midY - 100))
                if toggle.waitForExistence(timeout: 1.5) { return true }
            }
            return false
        }
        guard expect(showButtons(), "there is a button for them") else { writeTree("v-words"); return }
        rest(0.4)
        picture("v-words-buttons")
        /// On a slow Mac the buttons can go in the moment between looking and tapping.
        func turn(_ wanted: String) -> Bool {
            for _ in 0..<4 {
                guard showButtons() else { continue }
                if toggle.value as? String == wanted { return true }
                toggle.tap()
                rest(0.4)
            }
            return false
        }
        rest(5)
        expect(turn("Off"), "it turns them off")
        rest(5)
        picture("v-words-off")
        expect(turn("On"), "and on")
        rest(5)
        picture("v-words-on")
        keepLog("v-words")
    }

    /// Two taps on a side of the video skip ten seconds.
    func testDoubleTaps() {
        guard startsWithPicture() else { return }
        rest(4)
        for (x, name) in [(330.0, "forward"), (330.0, "forward again"), (90.0, "back")] {
            let before = time, begin = Date()
            place(CGPoint(x: x, y: 170)).doubleTap()
            film("v-double-\(name.split(separator: " ").joined(separator: "-"))", frames: 8, every: 0.02)
            rest(1.5)
            let moved = time - before - Date().timeIntervalSince(begin)
            expect(abs(moved - (name == "back" ? -10 : 10)) < 2.5, "\(name): \(String(format: "%.1f", moved)) s, \(summary)")
        }
        expect(wait(6) { isPlaying && hasPicture }, "and it goes on: \(summary)")
        // One tap still shows the buttons
        rest(3.5)
        touch(onVideo)
        rest(0.7)
        picture("v-double-buttons")
        expect(app.buttons["Video Settings"].firstMatch.isHittable, "one tap shows the buttons")
        keepLog("v-double")
    }

    /// Another quality: only the picture changes.
    func testQuality() {
        guard startsWithPicture() else { return }
        rest(2)
        for (name, size) in [("360p", "640x360"), ("720p", "1280x720")] {
            touch(onVideo)
            rest(0.6)
            tap("Video Settings")
            guard expect(app.staticTexts["Quality"].waitForExistence(timeout: 6), "the video has settings") else { return }
            rest(0.8)
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            guard expect(row.exists, "one can choose \(name)") else { return }
            picture("v-quality-\(name)-sheet")
            let begin = Date()
            row.tap()
            film("v-quality-\(name)", frames: 18, every: 0.02)
            expect(wait(12) { state["size"] as? String == size && isPlaying && hasPicture }, "\(name): \(summary)")
            rest(3)
            noteGaps(name, since: begin)
        }
        keepLog("v-quality")
        keepTrace("v-quality")
    }

    // MARK: From one video into the next

    func testCrossing() {
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        for turn in 1...2 {
            let first = title, begin = Date()
            expect(wait(40) { title != first || state["crossing"] as? Bool == true }, "the next one comes in")
            film("v-cross-\(turn)", frames: 24, every: 0.05)
            guard expect(wait(50) { title != first && isPlaying && time > 6.5 && hasPicture }, "video \(turn + 1) plays: \(summary)") else { break }
            noteGaps("from one video into the next", since: begin)
        }
        expect(!asksForPicture, "no picture counted as standing still")
        keepLog("v-cross")
        keepTrace("v-cross")
    }

    /// A video, a song that only has a cover, and a video again.
    func testCrossingWithACover() {
        guard startsWithPicture("local-cross-video", clip: "mixed", sound: "usual") else { return }
        for turn in 1...2 {
            let first = title, begin = Date()
            expect(wait(40) { title != first || state["crossing"] as? Bool == true }, "the next one comes in")
            film("v-mixed-\(turn)", frames: 24, every: 0.05)
            guard expect(wait(50) { title != first && isPlaying && time > 6.5 && hasPicture == (turn == 2) }, "song \(turn + 1) plays: \(summary)") else { break }
            noteGaps("from \(turn == 1 ? "a video into a cover" : "a cover into a video")", since: begin)
            picture("v-mixed-\(turn)-later")
        }
        keepLog("v-mixed")
        keepTrace("v-mixed")
    }

    /// With the phone held sideways, and in the small player.
    func testCrossingElsewhere() {
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        _ = wait(8) { isSideways }
        var first = title, begin = Date()
        expect(wait(40) { title != first && state["crossing"] as? Bool == true }, "the next one comes in sideways")
        film("v-cross-wide", frames: 18, every: 0.05)
        expect(isSideways, "and it stays sideways")
        _ = wait(20) { title != first && time > 6.5 }
        noteGaps("sideways", since: begin)
        XCUIDevice.shared.orientation = .portrait
        _ = wait(8) { !isSideways }
        rest(1)
        pull(from: 0.06, to: 0.85)
        _ = wait(6) { state["expanded"] as? Bool == false }
        first = title; begin = Date()
        expect(wait(40) { title != first && state["crossing"] as? Bool == true }, "and in the small player")
        film("v-cross-mini", frames: 18, every: 0.05)
        expect(wait(20) { title != first && time > 6.5 && isPlaying && hasPicture }, "it goes on there: \(summary)")
        noteGaps("in the small player", since: begin)
        picture("v-cross-mini-later")
        keepLog("v-elsewhere")
        keepTrace("v-elsewhere")
    }

    /// The last one of the queue ends.
    func testLastVideoEnds() {
        guard startsWithPicture("local-cross-video", sound: "usual") else { return }
        for _ in 1...2 {
            let first = title
            tap("Next")
            _ = wait(15) { title != first && isPlaying && hasPicture }
            rest(1)
        }
        expect(wait(45) { state["playback"] as? String == "ended" || (state["queue"] as? [String])?.isEmpty == false }, "the last video ends: \(summary)")
        rest(1.5)
        picture("v-ended")
        writeTree("v-ended")
        note("        \(summary)")
    }

    /// Somebody can't decide between Audio and Video.
    func testQuickChanges() {
        guard startsWithPicture() else { return }
        rest(2)
        let begin = Date()
        for name in ["Audio only", "Show video", "Audio only", "Show video", "Audio only", "Show video"] {
            tap(name)
            // The buttons are somewhere else then
            rest(0.6)
        }
        expect(wait(15) { stream == "video" && isPlaying && hasPicture }, "it ends with the video: \(summary)")
        rest(4)
        noteGaps("to and fro", since: begin)
        expect(stream == "video" && isPlaying && hasPicture, "and stays there: \(summary)")
        picture("v-quick")
        for name in ["Audio only", "Show video", "Audio only"] {
            tap(name)
            rest(0.6)
        }
        rest(4)
        expect(stream == "audio" && isPlaying && !hasPicture, "and with the sound: \(summary)")
        picture("v-quick-audio")
        keepLog("v-quick")
        keepTrace("v-quick")
    }

    /// The page moves when a video takes the place of the cover. Somebody who taps the switch twice doesn't start another song.
    func testSecondTapOnTheSwitch() {
        start("local", pictureAfter: 0, traced: true)
        guard expect(wait(40) { isPlaying && time > 6 }, "a song plays: \(summary)") else { return }
        let song = title
        for name in ["Show video", "Audio only", "Show video"] {
            let button = app.buttons[name].firstMatch
            guard expect(button.waitForExistence(timeout: 6), "there is \(name)") else { break }
            let point = CGPoint(x: button.frame.midX, y: button.frame.midY)
            touch(point)
            _ = wait(4) { (stream == "video") == (name == "Show video") }
            touch(point)
            rest(1.5)
            expect(title == song && isPlaying, "after \(name), the song is the same: \(summary)")
        }
        keepLog("v-switch-twice")
    }

    /// The picture of the next song comes while the two still cross.
    func testCrossingWithALatePicture() {
        start("local-cross-video", sound: "usual", pictureAfter: 30, traced: true)
        expect(wait(30) { isPlaying && time > 1 }, "it plays: \(summary)")
        for turn in 1...2 {
            let first = title, begin = Date()
            expect(wait(40) { title != first || state["crossing"] as? Bool == true }, "the next one comes in")
            film("v-late-\(turn)", frames: 40, every: 0.05)
            guard expect(wait(50) { title != first && isPlaying && time > 6.5 }, "song \(turn + 1) plays: \(summary)") else { break }
            noteGaps("from one song into the next", since: begin)
        }
        keepLog("v-late")
        keepTrace("v-late")
    }
}
