import XCTest

/// What every test needs: starting the app with made-up songs, using it like a
/// finger does, and reading what the player says it is doing.
///
/// Artwork, lyrics, search, sound and picture come from this Mac.
@MainActor
class PlayerTestCase: XCTestCase {
    var app: XCUIApplication!

    private static let environment = ProcessInfo.processInfo.environment
    /// Which phone this is, for the names of the pictures. Empty for the usual one.
    static let phone = environment["PLAYER_PHONE"] ?? ""
    static let language = environment["PLAYER_LANGUAGE"] ?? ""

    /// On the Mac, not in the simulator, so that the workflow can pick it up.
    var folder: URL {
        let home = Self.environment["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory()
        let url = URL(fileURLWithPath: home).appendingPathComponent("Library/Caches/player-taps")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    override func setUp() async throws { continueAfterFailure = false; cutOff(false) }
    override func tearDown() async throws { app?.terminate(); cutOff(false) }

    /// Takes the connection away, or gives it back.
    func cutOff(_ isOffline: Bool) {
        let file = folder.appendingPathComponent("offline")
        if isOffline { try? Data().write(to: file) } else { try? FileManager.default.removeItem(at: file) }
    }

    /// - Parameters:
    ///   - plays: Songs that are tapped really play, with sound from this Mac.
    ///   - lookup: Seconds that looking a song up takes, as on YouTube.
    ///   - video: Video mode is on from the start.
    ///   - holds: A song is in the mini player from the start.
    ///   - broken: The library is damaged and can't be opened.
    ///   - sound: "crossfade" lets songs overlap.
    ///   - tips: The hints for new listeners show.
    ///   - clip: "tall" for videos held upright, "old" for those of old televisions.
    ///   - pictureAfter: Seconds until YouTube gives out the picture of a song.
    ///   - traced: Writes down twenty times a second what is heard and seen.
    ///   - slow: How many times slower everything moves, to see what happens on the way.
    func start(
        _ screen: String, opensPlayer: Bool = true, plays: Bool = false, lookup: Double = 0, video: Bool = false, titles: String = "",
        holds: Bool = false, slow: Double = 1, broken: Bool = false, sound: String = "", tips: Bool = false,
        clip: String = "", pictureAfter: Double = 9, traced: Bool = false
    ) {
        app = XCUIApplication(bundleIdentifier: "stream.yattee.app")
        app.launchEnvironment = [
            "PLAYER_DEMO": screen, "PLAYER_THEME": "dark", "PLAYER_REPORT": folder.appendingPathComponent("state.json").path,
            "PLAYER_PLAYS": plays ? "yes" : "", "PLAYER_LOOKUP": "\(lookup)", "PLAYER_TITLES": titles,
            "PLAYER_MODE": video ? "video" : "audio", "PLAYER_HOLDS": holds ? "yes" : "",
            "PLAYER_BROKEN": broken ? "yes" : "", "PLAYER_SOUND": sound, "PLAYER_TIPS": tips ? "yes" : "",
            "PLAYER_CLIP": clip, "PLAYER_PICTURE": "\(pictureAfter)", "PLAYER_TRACE": traced ? "yes" : ""
        ]
        app.launchArguments = Self.language.isEmpty ? [] : ["-AppleLanguages", "(\(Self.language))", "-AppleLocale", "\(Self.language)_IL"]
        if slow != 1 { app.launchArguments += ["-UIAnimationDragCoefficient", "\(slow)"] }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("state.json"))
        app.launch()
        if opensPlayer { XCTAssertTrue(app.buttons["Queue"].waitForExistence(timeout: 40), "the player opens") }
        _ = wait(30) { state["ready"] as? Bool == true }
        rest(opensPlayer ? 2.2 : 1.2)
    }

    func rest(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    func picture(_ name: String) {
        let name = Self.phone.isEmpty ? name : Self.phone + "-" + name
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// Pictures of a movement, one after the other.
    func film(_ name: String, frames: Int, every pause: Double = 0.1) {
        for frame in 0..<frames {
            picture(name + "-" + String(format: "%02d", frame))
            rest(pause)
        }
    }

    func note(_ text: String) {
        let text = Self.phone.isEmpty ? text : "[\(Self.phone)] " + text
        print("NOTE " + text)
        let file = folder.appendingPathComponent("notes.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + text + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// Everything on the screen, by its spoken name. For finding out why a test failed.
    func writeTree(_ name: String) {
        try? app.debugDescription.write(to: folder.appendingPathComponent("tree-\(Self.phone)\(name).txt"), atomically: true, encoding: .utf8)
    }

    /// Keeps what the app wrote down about the player, with times.
    func keepLog(_ name: String) {
        guard let log = try? String(contentsOf: folder.appendingPathComponent("applog.txt"), encoding: .utf8) else { return }
        // And every moment in which the page stood still.
        let stalls = (try? String(contentsOf: folder.appendingPathComponent("stalls.txt"), encoding: .utf8)) ?? ""
        let last = stalls.split(separator: "\n").suffix(40).joined(separator: "\n")
        try? (log + "\n\n== stalls\n" + last)
            .write(to: folder.appendingPathComponent("log-\(Self.phone)\(name).txt"), atomically: true, encoding: .utf8)
    }

    // MARK: What the player says it is doing

    var state: [String: Any] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("state.json")) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
    var stream: String { state["stream"] as? String ?? "" }
    var isPlaying: Bool { state["playback"] as? String == "playing" }
    /// Seconds from choosing the song to hearing it, measured by the app itself.
    var heardAfter: Double { state["heardAfter"] as? Double ?? 0 }
    var time: Double { state["time"] as? Double ?? 0 }
    /// Seconds from the tap on a song until it is heard, from the app's own log.
    /// The page stands still while the player is built, so the app can't time it itself.
    var fromTap: Double? {
        guard let log = try? String(contentsOf: folder.appendingPathComponent("applog.txt"), encoding: .utf8) else { return nil }
        let lines = log.split(separator: "\n")
        func clock(_ line: Substring) -> Double? {
            let parts = line.prefix(12).split(separator: ":").compactMap { Double($0) }
            return parts.count == 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : nil
        }
        guard let heard = lines.lastIndex(where: { $0.contains("first position advance") }),
              let tapped = lines[..<heard].last(where: { $0.contains("expandPlayer(animated") }),
              let from = clock(tapped), let to = clock(lines[heard]), to >= from else { return nil }
        return to - from
    }
    var title: String { state["title"] as? String ?? "" }
    var queue: [String] { state["queue"] as? [String] ?? [] }
    var summary: String {
        "\(state["playback"] ?? "") \(stream) \(state["size"] ?? "") at \(Int(time)) s, waits for picture: \(state["awaitsPicture"] ?? ""), \(title)"
    }

    func wait(_ seconds: Double, until condition: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(seconds)
        while Date() < limit {
            if condition() { return true }
            rest(0.25)
        }
        return condition()
    }

    // MARK: Taps

    /// Taps the place where a button is, as a finger would, whatever is on top of it.
    /// A button of the open player comes before one on the page under it.
    func tap(_ name: String, at share: Double = 0.5, across: Double = 0.5) {
        let named = NSPredicate(format: "label == %@", name)
        let player = app.descendants(matching: .any)["player.expandedSheet"].firstMatch
        var found = player.exists ? player.buttons.matching(named).allElementsBoundByIndex.map(\.frame) : []
        if found.isEmpty { found = app.buttons.matching(named).allElementsBoundByIndex.map(\.frame) }
        // The lyrics card is called Lyrics too. The one in the row is the small one.
        guard let frame = found.min(by: { $0.width < $1.width }) else { return XCTFail("no button \(name)") }
        touch(CGPoint(x: frame.minX + frame.width * across, y: frame.minY + frame.height * share))
    }

    func touch(_ point: CGPoint) { place(point).tap() }

    /// A long press, as for a song's menu. The simulator needs more time than a phone.
    func hold(_ element: XCUIElement, for seconds: Double = 2.5) {
        place(CGPoint(x: element.frame.midX, y: element.frame.midY)).press(forDuration: seconds)
    }

    /// Drags a finger over the middle of the screen, from one share of its height to another.
    func pull(from start: Double, to end: Double) {
        let size = app.frame.size
        place(CGPoint(x: size.width / 2, y: size.height * start))
            .press(forDuration: 0.03, thenDragTo: place(CGPoint(x: size.width / 2, y: size.height * end)), withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// Drags a finger over a row, from its end to its beginning.
    func swipeOpen(_ row: XCUIElement) {
        let y = row.frame.midY, width = app.frame.width
        place(CGPoint(x: width * 0.85, y: y))
            .press(forDuration: 0.03, thenDragTo: place(CGPoint(x: width * 0.5, y: y)), withVelocity: .default, thenHoldForDuration: 0)
    }

    /// Rows of the open player. The page behind it can have the same song.
    func rowsInPlayer(_ name: String) -> XCUIElementQuery {
        app.descendants(matching: .any)["player.expandedSheet"].firstMatch.buttons.matching(NSPredicate(format: "label CONTAINS %@", name))
    }

    /// As far as a thumb goes. The picture is taken before it lets go.
    func swipeFar(_ row: XCUIElement, picture name: String = "") {
        let y = row.frame.midY, width = app.frame.width, folder = self.folder
        if !name.isEmpty {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.6) {
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
            }
        }
        place(CGPoint(x: width * 0.9, y: y))
            .press(forDuration: 0.03, thenDragTo: place(CGPoint(x: width * 0.12, y: y)), withVelocity: name.isEmpty ? .default : .slow, thenHoldForDuration: name.isEmpty ? 0 : 1.2)
    }

    func place(_ point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }
}
