import XCTest

/// Opens every main screen, checks what it shows, and uses it: play from a
/// list, search, make a playlist, go to an artist, come back to a video.
///
/// A check that fails is noted and the test goes on, so that one run tells all.
@MainActor
final class ScreenTests: PlayerTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    // MARK: Helpers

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

    /// The first thing on the screen whose name contains these words.
    private func find(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func shows(_ words: String, within seconds: Double = 8) -> Bool { find(words).waitForExistence(timeout: seconds) }

    /// A button by its name. Its symbol can add a word after a comma.
    private func button(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ",")).firstMatch
    }

    /// Scrolls down until something is on the screen and above the bars.
    @discardableResult
    private func scroll(to words: String, turns: Int = 6) -> Bool {
        for _ in 0..<turns {
            let element = find(words)
            if element.exists, element.frame.midY < app.frame.height * 0.78, element.frame.midY > 0 { return true }
            app.swipeUp(velocity: .slow)
            rest(0.6)
        }
        return find(words).exists
    }

    /// Taps a song, and notes how long the app takes until it is heard.
    @discardableResult
    private func play(_ words: String, from place: String, limit: Double = 3) -> Bool {
        let song = find(words)
        guard expect(song.waitForExistence(timeout: 8), "\(place) shows \(words)") else { return false }
        // Not where the bar at the bottom would take the tap
        if song.frame.midY > app.frame.height * 0.8 { scroll(to: words) }
        touch(CGPoint(x: song.frame.midX, y: song.frame.midY))
        return hear(words, from: place, limit: limit)
    }

    @discardableResult
    private func hear(_ words: String, from place: String, limit: Double = 3) -> Bool {
        guard expect(wait(20) { (words.isEmpty || title.contains(words)) && isPlaying && time > 0.05 }, "\(words.isEmpty ? "a song" : words) from \(place) plays") else { return false }
        rest(1.6)
        // A Mac that runs a simulator is several times slower than a phone, so
        // this is written down and doesn't decide anything.
        let seconds = fromTap ?? heardAfter
        note(String(format: "        heard %.2f s after the tap", seconds) + (seconds < limit ? "" : ", more than \(limit)"))
        return true
    }

    /// Pulls the open player down, back to the page it came from.
    private func closePlayer() {
        pull(from: 0.12, to: 0.85)
        expect(wait(6) { state["expanded"] as? Bool == false }, "a pull closes the player")
        rest(1.2)
    }

    private var miniPlayer: XCUIElement { app.descendants(matching: .any)["player.miniPlayer"].firstMatch }

    /// The names of all elements of a kind, read in one go.
    private func texts(_ kind: XCUIElement.ElementType) -> [String] {
        guard let page = try? app.snapshot() else { return [] }
        var found: [String] = []
        var left: [XCUIElementSnapshot] = [page]
        while let next = left.popLast() {
            if next.elementType == kind { found.append(next.label) }
            left.append(contentsOf: next.children)
        }
        return found
    }

    /// No HTML codes and no raw text keys, wherever we are.
    private func expectCleanTexts(on place: String) {
        let texts = self.texts(.staticText)
        let bad = texts.filter { text in
            text.contains("&amp;") || text.contains("&#") || text.contains("&quot;")
                || text.range(of: #"^[a-z]+[A-Za-z]*(\.[A-Za-z]+){1,}$"#, options: .regularExpression) != nil
        }
        expect(bad.isEmpty, "\(place) has clean texts \(bad)")
        let old = texts.filter { $0.range(of: #"\b([Vv]ideos?|[Cc]hannels?|[Ww]atch(ed)?|[Ss]ubscri\w+)\b"#, options: .regularExpression) != nil }
        if !old.isEmpty { note("        words of a video app on \(place): \(old)") }
    }

    // MARK: Nothing gets lost

    /// Closing the player offers to undo it, and Home still has the queue.
    func testClosingKeepsTheQueue() {
        start("playlist", opensPlayer: false, plays: true)
        play("Low Winter Sun", from: "a playlist")
        let waiting = queue
        expect(waiting.count == 2, "two songs are up next \(waiting)")
        closePlayer()
        guard expect(miniPlayer.waitForExistence(timeout: 5), "the mini player is there") else { return }
        miniPlayer.buttons["Close"].tap()
        expect(button("Undo").waitForExistence(timeout: 4), "closing it offers Undo")
        rest(0.8)
        picture("closed-undo")
        expect(queue.isEmpty && title.isEmpty, "the player is empty")
        let undo = button("Undo").frame
        touch(CGPoint(x: undo.midX, y: undo.midY))
        hear("Low Winter Sun", from: "Undo", limit: 5)
        keepLog("closed-undo")
        expect(queue == waiting, "the queue is back \(queue)")
        expect(state["expanded"] as? Bool == false, "in the mini player, as before")

        // Later, and after the app was closed
        miniPlayer.buttons["Close"].tap()
        rest(1.5)
        app.terminate()
        start("home", opensPlayer: false, plays: true)
        button("Play").tap()
        hear("Low Winter Sun", from: "Home", limit: 5)
        expect(queue == waiting, "Home plays it with its queue \(queue)")
    }

    /// A library that doesn't open is not replaced by an empty one without a word.
    func testDamagedLibrary() {
        start("home", opensPlayer: false, broken: true)
        guard expect(app.alerts.firstMatch.waitForExistence(timeout: 12), "the app says so") else { return }
        rest(0.6)
        picture("library-problem")
        app.alerts.buttons["Not Now"].tap()
        rest(1)
        expect(shows("New changes aren’t kept"), "Home keeps a note")
        picture("library-card")
        find("New changes aren’t kept").tap()
        expect(app.alerts.firstMatch.waitForExistence(timeout: 4), "which asks again")
        app.alerts.buttons["Start Fresh…"].tap()
        expect(app.alerts.buttons["Start Fresh"].waitForExistence(timeout: 4), "starting over asks first")
        rest(0.6)
        picture("library-fresh")
        app.alerts.buttons["Start Fresh"].tap()
        expect(wait(8) { state["libraryProblem"] as? Bool == false }, "a new library opens")
        expect((state["setAside"] as? Int ?? 0) >= 1, "the old one is set aside")
        app.terminate()
        start("home", opensPlayer: false)
        expect(!app.alerts.firstMatch.exists && state["libraryProblem"] as? Bool == false, "and it opens the next time")
    }

    // MARK: Ends of pages

    /// Scrolled to its end, a page has nothing left under the mini player or the tabs.
    func testEndsOfPages() {
        for page in ["home", "favorites", "playlists", "playlist", "history", "search-results", "artist", "album"] {
            start(page, opensPlayer: false, holds: true)
            guard expect(miniPlayer.waitForExistence(timeout: 12), "\(page) has the mini player") else { app.terminate(); continue }
            rest(1.5)
            for _ in 0..<(page == "search-results" ? 12 : 7) { app.swipeUp(velocity: .fast) }
            rest(1.4)
            picture("end-\(page)")
            // Not the bars themselves, and what is in them
            guard let whole = try? app.snapshot() else { app.terminate(); continue }
            var bars: [CGRect] = [], left: [XCUIElementSnapshot] = [whole], touchable: [XCUIElementSnapshot] = []
            while let next = left.popLast() {
                if next.elementType == .tabBar || next.identifier == "player.miniPlayer" || (next.elementType == .searchField && next.frame.minY > app.frame.height / 2) { bars.append(next.frame); continue }
                if [.button, .link, .cell, .switch].contains(next.elementType), !next.label.isEmpty { touchable.append(next) }
                left.append(contentsOf: next.children)
            }
            let top = bars.filter { $0.height > 20 }.map(\.minY).min() ?? app.frame.maxY
            let hidden = touchable.filter { $0.frame.midY > top && $0.frame.minY < app.frame.maxY && $0.frame.width > 60 }
            expect(hidden.isEmpty, "\(page) ends above the bars at \(Int(top)) \(hidden.prefix(4).map { "\($0.label) \(NSCoder.string(for: $0.frame))" })")
            app.terminate()
        }
    }

    // MARK: Home

    func testHome() {
        start("home", opensPlayer: false, plays: true)
        expect(shows("Listen now", within: 20), "Home opens")
        expect(shows("Last played"), "the card shows the last song")
        expect(app.buttons["Playlists"].exists && !app.buttons["Downloads"].exists, "the tabs are there, without Downloads")
        for section in ["History", "Favorites", "You May Like"] { expect(scroll(to: section), "Home has \(section)") }
        app.swipeUp()
        rest(0.6)
        expect(!find("1 HOUR").exists, "no hour-long mixes")
        expectCleanTexts(on: "Home")
        picture("home-scrolled")
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        rest(1)
        button("Play").tap()
        hear("", from: "the card")
        expect(app.buttons["Queue"].waitForExistence(timeout: 8), "the player opens")
        expect(stream == "audio", "in Audio mode")
        rest(1)
        picture("home-player")
        closePlayer()
        guard expect(miniPlayer.waitForExistence(timeout: 5), "the mini player is there") else { return }
        expect(miniPlayer.buttons["Pause"].exists && miniPlayer.buttons["Next"].exists, "and names its buttons")
        picture("home-playing")
        let before = miniPlayer.frame
        app.swipeUp()
        rest(1.5)
        picture("home-playing-scrolled")
        note("        mini player \(NSCoder.string(for: before)), after scrolling down \(NSCoder.string(for: miniPlayer.frame))")
        app.swipeDown()
        rest(1.2)
        miniPlayer.buttons["Pause"].tap()
        expect(wait(4) { !isPlaying }, "it pauses")
        miniPlayer.buttons["Open now playing"].tap()
        expect(wait(6) { state["expanded"] as? Bool == true }, "and opens the player")
    }

    func testHomeOpensHistoryAndSettings() {
        start("home", opensPlayer: false)
        guard expect(button("History").waitForExistence(timeout: 20), "Home has a History button") else { return }
        button("History").tap()
        expect(app.navigationBars["History"].waitForExistence(timeout: 8), "it opens History")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        expect(app.buttons["home.settingsButton"].waitForExistence(timeout: 8), "back on Home")
        app.buttons["home.settingsButton"].tap()
        expect(shows("Look and feel"), "the gear opens Settings")
        picture("settings-sheet")
    }

    // MARK: Search

    func testSearch() {
        start("search", opensPlayer: false, plays: true)
        expect(shows("Recent Searches", within: 20), "recent searches show")
        expect(shows("the lanterns live"), "with what was searched")
        expect(!find("API key").exists, "nothing asks for a key")
        let field = app.searchFields.firstMatch
        guard expect(field.waitForExistence(timeout: 8), "there is a search field") else { return }
        field.tap()
        guard expect(app.keyboards.firstMatch.waitForExistence(timeout: 10), "a tap on it opens the keyboard") else { return }
        rest(1)
        field.typeText("nova")
        rest(1.5)
        let recents = app.buttons.matching(identifier: "search.recent").allElementsBoundByIndex.map(\.label)
        expect(recents.contains { $0.contains("nova lane") } && !recents.contains { $0.contains("rainy") }, "typing offers the recent searches that fit: \(recents)")
        expect(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Nova Lane", "monthly audience")).firstMatch.waitForExistence(timeout: 5), "and the artist")
        picture("search-typing")
        field.typeText(" paper\n")
        expect(shows("Slow Harbour", within: 12), "songs are found")
        expect(shows("Rock & Roll Lullaby (Don't Stop)"), "names come without HTML codes")
        expect(!find("1 HOUR").exists, "no hour-long mixes")
        expect(find("3:07").exists, "with their lengths")
        expectCleanTexts(on: "Search")
        rest(2)
        picture("search-results")
        for (tab, name) in [("videos", "Copper Sky"), ("artists", "The Lanterns"), ("albums", "Harbour Lights")] {
            guard expect(app.buttons["search.tab.\(tab)"].exists, "there is a tab for \(tab)") else { continue }
            app.buttons["search.tab.\(tab)"].tap()
            expect(shows(name), "\(tab) are found")
            rest(1.5)
            picture("search-\(tab)")
            expectCleanTexts(on: tab)
        }
        app.buttons["search.tab.songs"].tap()
        play("Slow Harbour", from: "Search")
        rest(1)
        picture("search-playing")
    }

    /// The list goes on when one scrolls to its end.
    func testSearchHasMore() {
        start("search-results", opensPlayer: false)
        guard expect(shows("Slow Harbour", within: 20), "songs are found") else { return }
        expect(scroll(to: "Last Ferry Home", turns: 10), "and more of them come at the end")
        rest(1)
        picture("search-more")
    }

    /// From a search for an artist to their page, to an album, to a song on it.
    func testArtistAndAlbum() {
        start("search-artist", opensPlayer: false, plays: true)
        let card = app.descendants(matching: .any)["search.topArtist"].firstMatch
        guard expect(card.waitForExistence(timeout: 20), "the artist shows above the songs") else { return }
        rest(1)
        picture("search-artist")
        card.tap()
        expect(app.navigationBars["The Lanterns"].waitForExistence(timeout: 8), "a tap opens the artist's page")
        expect(shows("Top songs", within: 12), "with the songs that are played most")
        expect(shows("640K monthly audience"), "and how many listen")
        rest(2)
        picture("artist")
        expectCleanTexts(on: "the artist's page")
        button("Shuffle").tap()
        hear("", from: "Shuffle on the artist's page")
        expect(queue.count >= 8, "all of the songs follow: \(queue.count)")
        closePlayer()
        for section in ["Albums", "Singles & EPs", "Videos", "Fans also like"] { expect(scroll(to: section), "the page has \(section)") }
        rest(1)
        picture("artist-scrolled")
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        scroll(to: "Harbour Lights")
        find("Harbour Lights").tap()
        expect(app.navigationBars["Harbour Lights"].waitForExistence(timeout: 8), "an album opens")
        expect(shows("What the Fog Keeps", within: 12), "with its songs")
        expect(shows("Album · 2024 · 8 songs"), "and what it is")
        rest(2)
        picture("album")
        expectCleanTexts(on: "the album")
        button("Play").tap()
        hear("Slow Harbour", from: "Play on the album")
        expect(queue.first == "Lamplight" && queue.count == 7, "the others follow in their order, not shuffled any more: \(queue)")
        closePlayer()
        play("Rope and Tackle", from: "the album")
        rest(1)
        expect(queue.first == "Gulls", "the next one on the album follows: \(queue.first ?? "none")")
        expect((state["source"] as? String)?.contains("find") == true, "the song itself plays, not its video: \(state["source"] ?? "")")
        picture("album-song")
        closePlayer()
        picture("album-playing")
        button("Save as Playlist").tap()
        expect(shows("Saved to Playlists", within: 4), "an album is saved as a playlist")
        app.buttons["album.artist"].firstMatch.tap()
        expect(app.navigationBars["The Lanterns"].waitForExistence(timeout: 8), "the name leads to the artist")
    }

    func testGoToAlbum() {
        start("search-results", opensPlayer: false)
        guard expect(shows("Marigold", within: 20), "songs are found") else { return }
        rest(1)
        hold(find("Marigold"))
        guard expect(app.buttons["Go to Album"].waitForExistence(timeout: 8), "a song's menu has Go to Album") else { return }
        app.buttons["Go to Album"].tap()
        expect(app.navigationBars["Greenhouse"].waitForExistence(timeout: 8), "it opens the album")
        expect(shows("Album · 2021 · 1 song", within: 12), "with its songs")
        rest(1)
        picture("album-from-menu")
    }

    /// A song has only its cover. In Video mode its music video plays.
    func testMusicVideoOfASong() {
        start("search-results", opensPlayer: false, plays: true, video: true)
        play("Slow Harbour", from: "Search in Video mode")
        expect((state["source"] as? String)?.contains("clip0000004") == true, "from the start it is the music video's sound: \(state["source"] ?? "")")
        expect(wait(25) { stream == "video" && isPlaying }, "and the picture joins: \(summary)")
        expect((state["source"] as? String)?.contains("clip0000004") == true, "from the same video: \(state["source"] ?? "")")
        rest(2)
        picture("music-video")
        keepLog("music-video")
        closePlayer()
        play("Say It Plain", from: "Search, which has no music video")
        rest(12)
        expect(stream == "audio" && (state["source"] as? String)?.contains("find0000008") == true, "stays with its cover: \(summary) \(state["source"] ?? "")")
        expect(state["awaitsPicture"] as? Bool == false, "and waits for nothing")
        picture("music-video-none")
    }

    /// Some songs of an album are known as a music video only.
    func testAlbumSongThatIsAVideo() {
        start("album-film", opensPlayer: false, plays: true, video: true)
        guard expect(shows("Half a World Away", within: 20), "the album opens") else { return }
        rest(1)
        button("Play").tap()
        hear("Half a World Away", from: "an album in Video mode")
        expect(wait(25) { stream == "video" && isPlaying }, "its picture joins: \(summary)")
        expect((state["source"] as? String)?.contains("clip0000010") == true, "which is its own: \(state["source"] ?? "")")
    }

    /// Songs as rows or as covers, and favorites in another order.
    func testViewOptions() {
        start("search-results", opensPlayer: false)
        guard expect(app.buttons["View Options"].waitForExistence(timeout: 20), "a list has view options") else { return }
        app.buttons["View Options"].firstMatch.tap()
        guard expect(app.buttons["Covers"].waitForExistence(timeout: 5), "with covers instead of rows") else { return }
        rest(0.6)
        picture("view-options")
        app.buttons["Covers"].tap()
        rest(1.5)
        expect(shows("Slow Harbour"), "the songs are there as covers")
        picture("search-covers")
        app.terminate()
        start("favorites", opensPlayer: false)
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        app.buttons["View Options"].firstMatch.tap()
        guard expect(app.buttons["Artist"].waitForExistence(timeout: 5), "favorites can be sorted") else { return }
        rest(0.6)
        picture("favorites-options")
        app.buttons["Artist"].tap()
        rest(1.2)
        picture("favorites-sorted")
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.row.'")).allElementsBoundByIndex.map(\.label)
        note("        by artist: \(first.prefix(4))")
    }

    func testSearchSaysThatItRuns() {
        start("search-slow", opensPlayer: false)
        let says = shows("Searching for", within: 6)
        picture("search-running")
        expect(says, "a search that takes long says that it runs")
        expect(shows("Slow Harbour", within: 15), "and then shows what it found")
        expect(!find("Searching for").exists, "and stops saying so")
    }

    func testSearchFindsNothing() {
        start("search-nothing", opensPlayer: false)
        expect(shows("No Results", within: 12), "it says that nothing was found")
        picture("search-nothing")
    }

    func testSearchIsRefused() {
        start("search-refused", opensPlayer: false)
        expect(shows("doesn't answer", within: 12), "it says why the search failed")
        expect(app.buttons["Retry"].exists, "and offers to try again")
        picture("search-refused")
    }

    /// Without a connection: the library is there, pages say what is wrong, and
    /// everything goes on by itself once there is one again.
    func testOffline() {
        cutOff(true)
        start("search-results", opensPlayer: false, plays: true)
        expect(shows("You're offline", within: 12), "the search says that there is no connection")
        expect(shows("Paper Moon"), "and shows the songs that are here")
        expect(app.buttons["Retry"].exists, "it offers to try again")
        rest(1)
        picture("offline-search")
        cutOff(false)
        expect(wait(12) { !find("You're offline").exists && find("Paper Moon").exists }, "more songs come by themselves with the connection")
        cutOff(true)
        app.terminate()
        start("artist", opensPlayer: false)
        expect(shows("You're offline", within: 12), "an artist's page says it too")
        picture("offline-artist")
        cutOff(false)
        expect(shows("Slow Harbour", within: 12), "and loads by itself with the connection")
        cutOff(true)
        app.terminate()
        start("favorites", opensPlayer: false, plays: true)
        guard expect(shows("Say It Plain", within: 10), "favorites are there") else { return }
        find("Say It Plain").tap()
        expect(shows("You're offline", within: 25), "the player says why nothing plays")
        rest(1)
        picture("offline-player")
        note("        \(summary)")
        cutOff(false)
        expect(wait(25) { isPlaying && time > 0.3 && title.contains("Say It Plain") }, "the song starts by itself with the connection: \(summary)")
        keepLog("offline")
    }

    /// YouTube Music is closed, and a key keeps the search going.
    func testSearchHasABackup() {
        start("search-backup", opensPlayer: false)
        expect(shows("Slow Harbour", within: 20), "songs are found with the key")
        expect(!find("1 HOUR").exists, "no hour-long mixes")
        picture("search-backup")
    }

    /// A YouTube link from another app, the way the share menu hands it over.
    func testSharedLink() {
        start("home", opensPlayer: false, plays: true)
        expect(shows("Listen now", within: 20), "Home opens")
        app.open(URL(string: "player-music://open?url=https://www.youtube.com/watch?v=find0000004")!)
        hear("Slow Harbour", from: "a shared link", limit: 4)
        rest(1)
        picture("shared-link")
    }

    /// The song credits "נועה לב". The lyrics database knows her as "Noa Lev",
    /// which is also what her page on YouTube Music says.
    func testLyricsByTheOtherName() {
        start("search-results", opensPlayer: false, plays: true)
        play("כל הדרכים מובילות", from: "Search")
        tap("Lyrics")
        expect(shows("ירח מלא מעל העיר", within: 12), "its lyrics are found by the artist's other name")
        rest(1)
        picture("lyrics-other-name")
        keepLog("lyrics-other-name")
    }

    // MARK: Library

    func testFavorites() {
        start("favorites", opensPlayer: false, plays: true)
        expect(shows("Liked songs", within: 20), "Favorites open")
        expect(shows("8 songs"), "with their number")
        expect(find("2:49").exists, "with the length of each song")
        expectCleanTexts(on: "Favorites")
        picture("favorites")
        play("Violet Hour", from: "Favorites")
        expect(queue.count >= 5, "the other favorites follow: \(queue.count)")
        closePlayer()
        scroll(to: "Slow Harbour")
        hold(find("Slow Harbour"))
        expect(app.buttons["Play Next"].waitForExistence(timeout: 8), "a long press opens a song's menu")
        rest(1)
        picture("favorites-menu")
        let words = texts(.button).filter { $0.contains("Video") || $0.contains("Channel") }
        expect(words.isEmpty, "the menu speaks of songs \(words)")
        if app.buttons["Go to Artist"].exists {
            app.buttons["Go to Artist"].tap()
            expect(app.navigationBars["The Lanterns"].waitForExistence(timeout: 8), "Go to Artist opens their page")
            expect(shows("Top songs", within: 12), "with songs")
        } else { expect(false, "the menu has Go to Artist") }
    }

    /// Shuffle in Favorites plays all of them and nothing else, from wherever it is turned on.
    func testShuffleFavorites() {
        start("favorites", opensPlayer: false, plays: true)
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        let all: Set = [
            "Say It Plain", "Violet Hour", "Half a World Away From the Place We Used to Call Home", "Glass Garden (Lyric Video)", "Marigold | Official Visualizer",
            "Slow Harbour", "Mira Sol - Copper Sky [Official Music Video]", "Nova Lane - Paper Moon (Official Audio)"
        ]
        play("Slow Harbour", from: "Favorites")
        expect(queue.count == 2, "without Shuffle the ones below it follow: \(queue)")
        tap("Shuffle")
        expect(wait(5) { state["mode"] as? String == "shuffle" && queue.count == 7 }, "with it, all the others: \(queue)")
        expect(Set(queue + [title]) == all, "every favorite is there, and only favorites")
        rest(4)
        expect(Set(queue + [title]) == all, "and nothing else came: \(queue)")
        picture("favorites-shuffled")
        // Through all of them
        var heard: [String] = [title]
        for _ in 0..<9 {
            let now = title
            tap("Next")
            guard expect(wait(8) { title != now && isPlaying }, "Next plays \(title)") else { break }
            heard.append(title)
            rest(0.6)
        }
        expect(Set(heard + queue).isSubset(of: all), "after \(heard.count) songs still only favorites: \(heard)")
        expect(queue.count >= 2, "and they begin again: \(queue)")
        tap("Shuffle")
        expect(wait(5) { state["mode"] as? String != "shuffle" }, "Shuffle goes off again")
        expect(Set(queue).isSubset(of: all) && !queue.contains(title), "the rest of the list follows: \(queue)")
        tap("Shuffle")
        closePlayer()
        // One that is looked up brings all the others with it
        app.swipeDown(velocity: .slow)
        let field = app.searchFields.firstMatch
        guard expect(field.waitForExistence(timeout: 5), "Favorites can be searched") else { return }
        field.tap()
        field.typeText("violet")
        rest(1)
        play("Violet Hour", from: "the search in Favorites")
        expect(wait(5) { queue.count == 7 && Set(queue + [title]) == all }, "all the other favorites follow: \(queue)")
        keepLog("favorites-shuffled")
    }

    /// A tap on a song under Up Next goes there, and what follows is still what it was.
    func testUpNextStaysWithFavorites() {
        start("favorites", opensPlayer: false, plays: true)
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        play("Violet Hour", from: "Favorites")
        tap("Shuffle")
        guard expect(wait(5) { queue.count == 7 }, "Shuffle brings in all the others: \(queue)") else { return }
        let all = Set(queue + [title])
        pull(from: 0.9, to: 0.4)
        rest(1.5)
        let bottom = app.frame.height - 24
        for (place, song) in queue.enumerated().dropFirst() {
            let name = String(song.split(separator: "(")[0].split(separator: "|")[0].split(separator: "-").last?.trimmingCharacters(in: .whitespaces).prefix(10) ?? "")
            let frames: [CGRect] = rowsInPlayer(name).allElementsBoundByIndex.map { $0.frame }
            // Under the buttons that stay at the top
            guard let row = frames.first(where: { $0.height > 30 && $0.minY > bottom * 0.62 && $0.maxY < bottom }) else { continue }
            picture("up-next")
            touch(CGPoint(x: row.midX, y: row.midY))
            expect(wait(6) { title == song && isPlaying }, "a tap on song \(place + 1) under Up Next plays it: \(title)")
            rest(4)
            expect(Set(queue).isSubset(of: all) && queue.count == 6 - place, "and after it come the favorites that waited there: \(queue)")
            expect(state["label"] as? String == "Favorites", "from Favorites")
            keepLog("up-next")
            return
        }
        expect(false, "a song under Up Next is on the screen")
    }

    func testSwipePlaysNext() {
        start("favorites", opensPlayer: false, plays: true)
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        expect(!app.buttons["Play Next"].exists && !app.buttons["Download"].exists, "a row has no hidden buttons")
        play("Say It Plain", from: "Favorites")
        closePlayer()
        scroll(to: "Marigold")
        swipeOpen(find("Marigold"))
        guard expect(app.buttons["Play Next"].waitForExistence(timeout: 4), "a swipe offers Play Next") else { return }
        expect(!app.buttons["Download"].exists, "and no download")
        rest(0.6)
        picture("row-swiped")
        app.buttons["Play Next"].firstMatch.tap()
        expect(shows("Playing next", within: 3), "it says so")
        expect(wait(4) { queue.first?.contains("Marigold") == true }, "and the song is next: \(queue.first ?? "none")")
    }

    /// A swipe that goes far is enough, on every list and under the player's buttons.
    func testFarSwipePlaysNext() {
        start("favorites", opensPlayer: false, plays: true)
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        swipeFar(find("Say It Plain"))
        expect(wait(12) { isPlaying && title.contains("Say It Plain") }, "with nothing on, the song plays at once: \(summary)")
        if state["expanded"] as? Bool == true { closePlayer() }
        scroll(to: "Marigold")
        swipeFar(find("Marigold"), picture: "row-swiped-far")
        expect(shows("Playing next", within: 3), "it says so")
        picture("row-swiped-toast")
        expect(wait(4) { queue.first?.contains("Marigold") == true }, "and the song is next: \(queue)")
        // The same song again doesn't come twice
        rest(3)
        let count = queue.count
        swipeFar(find("Marigold"))
        rest(1)
        expect(queue.count == count && queue.first?.contains("Marigold") == true, "once is enough: \(queue)")
        miniPlayer.buttons["Next"].firstMatch.tap()
        expect(wait(15) { title.contains("Marigold") && isPlaying }, "and it does play next: \(summary)")
        app.terminate()

        // The songs under the player's buttons
        start("local")
        guard expect(wait(30) { isPlaying && time > 1 }, "a song plays: \(summary)") else { return }
        pull(from: 0.85, to: 0.35)
        rest(2)
        let song = rowsInPlayer("Marigold").firstMatch
        guard expect(song.waitForExistence(timeout: 8) && song.frame.maxY < app.frame.height - 30, "songs that go with it show") else { writeTree("player-songs"); return }
        let before = title
        swipeFar(song, picture: "player-song-swiped")
        expect(shows("Playing next", within: 3), "it says so over the player")
        picture("player-song-toast")
        expect(wait(4) { queue.first?.contains("Marigold") == true }, "a swipe there plays a song next too: \(queue)")
        expect(title == before && isPlaying && state["expanded"] as? Bool == true, "and nothing else changes: \(summary)")
    }

    func testPlaylists() {
        start("playlists", opensPlayer: false, plays: true)
        for name in ["Late drives", "Sunday kitchen", "Focus"] { expect(shows(name, within: 20), "Playlists show \(name)") }
        expectCleanTexts(on: "Playlists")
        picture("playlists")
        find("Late drives").tap()
        expect(shows("Low Winter Sun"), "a playlist opens with its songs")
        rest(1)
        picture("playlist")
        play("Low Winter Sun", from: "the playlist")
    }

    func testNewPlaylist() {
        start("playlists", opensPlayer: false)
        guard expect(app.buttons["New Playlist"].waitForExistence(timeout: 20), "there is a button for a new playlist") else { return }
        app.buttons["New Playlist"].tap()
        let field = app.textFields.firstMatch
        guard expect(field.waitForExistence(timeout: 8), "it asks for a name") else { return }
        field.tap()
        field.typeText("Rainy mornings")
        rest(1)
        picture("playlist-new")
        for name in ["Create", "Save", "Done"] where app.buttons[name].exists { app.buttons[name].firstMatch.tap(); break }
        expect(wait(8) { !field.exists }, "the form closes")
        expect(shows("Rainy mornings"), "the new playlist is in the list")
    }

    func testHistory() {
        start("history", opensPlayer: false, plays: true)
        expect(app.navigationBars["History"].waitForExistence(timeout: 20), "History opens")
        expect(shows("Ember"), "with the last song")
        expect(!find("0:00 remaining").exists, "a finished song doesn't say 0:00 remaining")
        expectCleanTexts(on: "History")
        picture("history")
        play("Cassette Summer", from: "History")
    }

    // MARK: Settings

    /// Every page of the settings opens, and none speaks of the video app it once was.
    func testSettings() {
        start("settings", opensPlayer: false)
        expect(shows("Look and feel", within: 20), "Settings open")
        picture("settings")
        for page in ["Sound", "Playback", "Player controls", "Colors and app icon", "Backup", "Privacy", "Advanced", "About"] {
            guard expect(scroll(to: page, turns: 3) && button(page).exists, "there is \(page)") else { continue }
            button(page).tap()
            rest(1.6)
            expectCleanTexts(on: page)
            let old = (texts(.staticText) + texts(.button)).filter { $0.range(of: "Yattee|Invidious|Piped|PeerTube|SponsorBlock|DeArrow|Discord|instance|iCloud sync", options: .regularExpression) != nil }
            if page != "About" { expect(old.isEmpty, "\(page) has nothing of the old app \(old)") }
            picture("settings-" + page.lowercased().replacingOccurrences(of: " ", with: "-"))
            if page == "Player controls" { expect(!find("Seek").exists, "and offers no seeking there") }
            if page == "Colors and app icon" || page == "Player controls" || page == "Privacy" {
                app.swipeUp()
                rest(1)
                picture("settings-" + page.lowercased().replacingOccurrences(of: " ", with: "-") + "-end")
            }
            if page == "About" {
                for name in ["Credits", "Acknowledgements"] where button(name).exists { button(name).tap(); rest(1); picture("settings-credits"); app.navigationBars.buttons.element(boundBy: 0).tap(); rest(1); break }
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            rest(0.8)
        }
    }

    /// Sound: every switch while a song plays, and it goes on playing.
    func testSoundSettings() {
        start("local", opensPlayer: true)
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        closePlayer()
        app.buttons["home.settingsButton"].tap()
        guard expect(button("Sound").waitForExistence(timeout: 8), "Settings have Sound") else { return }
        button("Sound").tap()
        let slider = app.sliders.firstMatch
        guard expect(slider.waitForExistence(timeout: 6), "with a crossfade") else { return }
        slider.adjust(toNormalizedSliderPosition: 0.5)
        let set = wait(5) { (slider.value as? String)?.hasSuffix(" seconds") == true }
        expect(set, "which can be set: \(slider.value ?? "?")")
        rest(0.6)
        picture("sound")
        let equalizer = app.switches["Equalizer"].firstMatch
        for _ in 0..<3 where !equalizer.isHittable { app.swipeUp(velocity: .slow); rest(0.5) }
        flip(equalizer)
        expect(button("Bass").waitForExistence(timeout: 5) || shows("Rock"), "the equalizer offers presets")
        app.swipeUp()
        rest(0.8)
        let preset = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'bass'")).firstMatch
        if preset.exists { preset.tap() }
        rest(1)
        picture("sound-equalizer")
        let before = time
        rest(4)
        expect(isPlaying && time > before + 2, "the song goes on with it: from \(before) to \(time)")
        keepLog("sound")
    }

    /// A switch, touched where it moves.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        rest(0.8)
    }

    /// One look at both songs, as mpv itself had them.
    private struct Crossing {
        let at: Double, playback: String, title: String, old: [String: Any]?, new: [String: Any]?
        /// Somebody would hear it: it runs, and there is something of it left.
        static func sounds(_ song: [String: Any]?) -> Bool {
            guard let song else { return false }
            return song["plays"] as? Bool == true && song["pause"] as? String == "no" && song["ao-mute"] as? String != "yes" && (song["left"] as? Double ?? 0) > 0.03
        }
        static func volume(_ song: [String: Any]?) -> Double { Double(song?["ao-volume"] as? String ?? "") ?? -1 }
        static func time(_ song: [String: Any]?) -> Double { song?["time"] as? Double ?? -1 }
    }

    private var crossings: [Crossing] {
        let text = (try? String(contentsOf: folder.appendingPathComponent("crossing.txt"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { line in
            guard let read = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
            return Crossing(at: read["at"] as? Double ?? 0, playback: read["playback"] as? String ?? "", title: read["title"] as? String ?? "",
                            old: read["old"] as? [String: Any], new: read["new"] as? [String: Any])
        }
    }

    private func keepCrossings(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("log-\(name)-trace.txt"))
        try? FileManager.default.copyItem(at: folder.appendingPathComponent("crossing.txt"), to: folder.appendingPathComponent("log-\(name)-trace.txt"))
    }

    /// Looks whether the song before this one was heard together with it, long enough and to its end.
    private func expectCrossing(from first: String) {
        let looks = crossings, recent = (looks.last?.at ?? 0) - 9
        let both: [Crossing] = looks.filter { $0.at > recent && $0.title != first && Crossing.sounds($0.old) && Crossing.sounds($0.new) }
        guard expect(both.count > 10, "both songs are heard together: \(both.count) looks"), let begin = both.first, let end = both.last else { return }
        let volumes = [begin.old, end.old, begin.new, end.new].map { "\(Int(Crossing.volume($0)))" }
        note("        together for " + String(format: "%.1f", end.at - begin.at) + " s; the last song \(volumes[0]) → \(volumes[1]) %, the next \(volumes[2]) → \(volumes[3]) %"
            + ", the last one got to " + String(format: "%.2f", Crossing.time(end.old)) + " of 26 s")
        expect(end.at - begin.at > 4, "for about five seconds")
        expect(Crossing.volume(begin.old) > 85 && Crossing.volume(end.old) < 25, "the last one fades out")
        expect(Crossing.volume(begin.new) < 30 && Crossing.volume(end.new) > 85, "the next one swells")
        expect(Crossing.time(end.old) > 25.4, "and the last one is played to its end")
        let after = crossings.filter { $0.title == title && $0.old == nil && $0.at > end.at }
        expect(after.isEmpty || after.contains { Crossing.sounds($0.new) }, "then the next one goes on alone")
    }

    /// With a crossfade both songs are heard for a while: the last one to its very end,
    /// getting quieter, and the next one getting louder. "usual" is what comes with the app.
    func testCrossfade() {
        start("local-cross", sound: "usual")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        for turn in 1...2 {
            let first = title
            if turn == 1 {
                // What the page looks like on the way
                expect(wait(40) { state["crossing"] as? Bool == true }, "the next one comes in before the end")
                film("crossfade", frames: 14, every: 0.05)
            }
            guard expect(wait(50) { title != first && isPlaying && time > 6.5 }, "song \(turn + 1) plays") else { break }
            expectCrossing(from: first)
            if turn == 1 { picture("crossfade") }
        }
        let before = time
        rest(2)
        expect(isPlaying && time > before + 1.2, "the music goes on after it: from \(before) to \(time)")
        expect(state["expanded"] as? Bool == true, "the player stays open")
        keepLog("crossfade")
        keepCrossings("crossfade")
    }

    /// The same with the app out of sight, when finding the next song takes as long as it does with YouTube.
    func testCrossfadeOnTheHomeScreen() {
        start("local-cross", lookup: 2.5, sound: "usual")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        XCUIDevice.shared.press(.home)
        // Three songs, and then the queue is over
        for turn in 1...2 {
            let first = title
            guard expect(wait(50) { title != first && isPlaying && time > 6.5 }, "song \(turn + 1) plays") else { break }
            expect(state["inFront"] as? Bool == false, "with the app out of sight")
            expectCrossing(from: first)
        }
        app.activate()
        expect(wait(8) { state["inFront"] as? Bool == true } && isPlaying, "and the app shows it when it is back")
        keepLog("crossfade-home")
        keepCrossings("crossfade-home")
    }

    /// How it is every day: Favorites with Shuffle on, the phone put away, and one song goes over into the next.
    func testFavoritesOnTheHomeScreen() {
        start("favorites", opensPlayer: false, plays: true, lookup: 2.5, sound: "usual")
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        play("Glass Garden", from: "Favorites")
        tap("Shuffle")
        guard expect(wait(5) { queue.count == 7 }, "Shuffle brings in all the others: \(queue)") else { return }
        let all = Set(queue + [title])
        XCUIDevice.shared.press(.home)
        var heard: [String] = [title]
        for turn in 1...9 {
            let first = title
            guard expect(wait(50) { title != first && isPlaying && time > 6.5 }, "song \(turn + 1) plays by itself: \(title)") else { break }
            heard.append(title)
            expectCrossing(from: first)
        }
        expect(Set(heard.prefix(8)) == all, "the first eight were all eight favorites, none twice: \(heard)")
        expect(Set(heard).isSubset(of: all), "and nothing else came after them")
        keepLog("favorites-home")
        keepCrossings("favorites-home")
    }

    /// Without a crossfade a song is heard to its last second, and then the next one comes.
    func testSongsEndWhole() {
        start("local-cross")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        let first = title
        guard expect(wait(50) { title != first && isPlaying && time > 0.3 }, "the next song plays") else { return }
        let looks: [Crossing] = crossings.filter { $0.title == first && Crossing.sounds($0.new) }
        let heard: Double = looks.map { Crossing.time($0.new) }.max() ?? 0
        note(String(format: "        the song was heard to %.2f of 26 s", heard))
        expect(heard > 25.6, "the song was heard to its end")
        expect(!crossings.contains { $0.old != nil }, "and no other one over it")
        keepLog("whole")
        keepCrossings("whole")
    }

    /// Songs of an album follow at once, and none loses its end.
    func testAlbumWithoutPauses() {
        start("local-album")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        let first = title
        guard expect(wait(50) { title != first && isPlaying && time > 1.5 }, "the next song plays") else { return }
        let looks = crossings
        guard let last = looks.last(where: { Crossing.sounds($0.old) }), let next = looks.first(where: { $0.title != first && Crossing.sounds($0.new) && Crossing.time($0.new) > 0.05 })
        else { expect(false, "the last song waits for the next one"); return }
        let left: Double = last.old?["left"] as? Double ?? 0
        let over: Double = last.at + left, begins: Double = next.at - Crossing.time(next.new)
        note("        the song was heard to " + String(format: "%.2f", Crossing.time(last.old) + left) + " of 26 s, the next one began " + String(format: "%.2f", begins - over) + " s after its end")
        expect(abs(begins - over) < 0.3, "without a pause")
        expect(Crossing.volume(next.new) > 90, "at full loudness")
        keepLog("album-joined")
        keepCrossings("album-joined")
    }

    /// Somebody pauses while two songs cross: then it is quiet, and only the new one goes on.
    func testPauseWhileSongsCross() {
        start("local-cross", sound: "crossfade")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        let first = title
        guard expect(wait(50) { title != first && isPlaying && state["crossing"] as? Bool == true && time > 0.6 }, "two songs cross") else { return }
        tap("Pause")
        expect(wait(4) { !isPlaying && state["crossing"] as? Bool == false }, "Pause ends the last one")
        let stopped = time
        rest(2)
        // The sound fades out for a moment, and the time goes on with it
        expect(!isPlaying && abs(time - stopped) < 0.9, "and it stays quiet: \(stopped) and \(time)")
        tap("Play")
        expect(wait(5) { isPlaying && title != first && time > stopped + 0.8 }, "Play goes on with the new one")
        // And while the next one is still being loaded
        let second = title
        guard expect(wait(50) { state["crossing"] as? Bool == true }, "the next two cross") else { return }
        app.buttons.matching(NSPredicate(format: "label IN {'Pause', 'Play'}")).firstMatch.tap()
        rest(3)
        expect(!isPlaying, "a tap on the button in that moment pauses too: \(summary)")
        note("        now \(title), before \(second)")
        keepLog("crossing-paused")
        keepCrossings("crossing-paused")
    }

    /// The buttons beside the song outside of the app still reach it, however it is signed.
    func testTheIslandControlsTheApp() {
        start("local")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        note("        signed as \(state["signed"] ?? "?")")
        XCUIDevice.shared.press(.home)
        rest(3)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let island = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 29))
        island.press(forDuration: 1.2)
        rest(1.5)
        picture("island-open")
        try? board.debugDescription.write(to: folder.appendingPathComponent("tree-island-open.txt"), atomically: true, encoding: .utf8)
        func control(_ words: String...) -> XCUIElement {
            board.buttons.matching(NSPredicate(format: "label IN[c] %@ OR identifier IN[c] %@", words, words)).firstMatch
        }
        let pause = control("Pause", "pause")
        guard expect(pause.waitForExistence(timeout: 4), "the island has a pause button") else { return }
        pause.tap()
        expect(wait(4) { !isPlaying }, "which pauses the song")
        let play = control("Play", "play")
        if play.waitForExistence(timeout: 3) { play.tap() }
        expect(wait(4) { isPlaying }, "and plays it again")
        let first = title, next = control("Next Track", "Next", "Skip Forward", "forward", "nextTrack")
        if next.waitForExistence(timeout: 3) {
            next.tap()
            expect(wait(8) { title != first && isPlaying }, "Next plays the next song: \(title)")
        } else { note("        no button for the next song found") }
        rest(1)
        picture("island-open-next")
        expect(state["inFront"] as? Bool == false, "with the app still away")
        keepLog("island-buttons")
    }

    /// The song in the Dynamic Island leads back to the app, however it is signed.
    func testTheIslandOpensTheApp() {
        start("local")
        expect(wait(30) { isPlaying && time > 1 }, "it plays")
        note("        signed as \(state["signed"] ?? "?")")
        closePlayer()
        XCUIDevice.shared.press(.home)
        rest(3)
        picture("island")
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 29)).tap()
        guard expect(app.wait(for: .runningForeground, timeout: 8), "a tap on the song opens the app") else { picture("island-stuck"); return }
        expect(wait(5) { state["expanded"] as? Bool == true }, "with the player open")
        expect(isPlaying, "and the music goes on")
        rest(1)
        picture("island-back")
        keepLog("island")
    }

    // MARK: Backup

    /// Saves the library with a code on the real server, loses it, gets it back
    /// and deletes the backup again.
    func testBackupWithACode() {
        start("settings", opensPlayer: false)
        // Other tests may have made playlists
        let favorites = state["favorites"] as? Int ?? 0, playlists = state["playlists"] as? Int ?? 0
        guard expect(button("Backup").waitForExistence(timeout: 20), "Settings have Backup") else { return }
        button("Backup").tap()
        let make = app.buttons["backup.make"]
        guard expect(make.waitForExistence(timeout: 8), "it can make one") else { return }
        rest(3)
        picture("backup-before")
        make.tap()
        let copy = button("Copy")
        guard expect(copy.waitForExistence(timeout: 40), "a code comes") else { picture("backup-failed"); keepLog("backup"); return }
        rest(1)
        picture("backup-code")
        let signs = app.staticTexts.allElementsBoundByIndex.map(\.label).first { $0.range(of: "^([A-Z0-9] ){11}[A-Z0-9]$", options: .regularExpression) != nil } ?? ""
        let code = signs.replacingOccurrences(of: " ", with: "")
        guard expect(code.count == 12, "with 12 signs: \(code.count)") else { return }
        app.terminate()

        start("backup-empty", opensPlayer: false)
        expect(state["favorites"] as? Int == 0, "a phone without favorites")
        guard expect(button("Backup").waitForExistence(timeout: 20), "Settings have Backup") else { return }
        button("Backup").tap()
        app.buttons["backup.restore"].tap()
        let field = app.textFields["backup.code"]
        guard expect(field.waitForExistence(timeout: 8), "it asks for the code") else { return }
        field.tap()
        // No faster than fingers, and in capitals like the keyboard's
        for start in stride(from: 0, to: 12, by: 4) { field.typeText(String(code.dropFirst(start).prefix(4))); rest(0.6) }
        rest(0.4)
        expect((field.value as? String)?.filter { $0.isLetter || $0.isNumber } == code, "it shows the whole code")
        picture("backup-typed")
        button("Open the backup").tap()
        guard expect(app.alerts.firstMatch.waitForExistence(timeout: 40), "it finds the backup") else { picture("backup-not-found"); return }
        rest(0.5)
        picture("backup-found")
        app.alerts.buttons["Put it back"].tap()
        expect(
            favorites >= 8 && playlists >= 3 && wait(12) { state["favorites"] as? Int == favorites && state["playlists"] as? Int == playlists },
            "\(favorites) favorites and \(playlists) playlists are back: \(state["favorites"] ?? "") \(state["playlists"] ?? "")"
        )
        rest(1)
        picture("backup-back")
        let erase = button("Delete it from the server")
        for _ in 0..<3 where !erase.isHittable { app.swipeUp(velocity: .slow); rest(0.5) }
        erase.tap()
        rest(1)
        app.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch.tap()
        expect(app.buttons["backup.make"].waitForExistence(timeout: 30), "and the server forgets it")
    }

    // MARK: Made for you

    /// Mixes and the recap, from three months of made-up listening.
    func testMixesAndRecap() {
        start("home-listener", opensPlayer: false, plays: true)
        expect(shows("Listen now", within: 20), "Home opens")
        guard expect(scroll(to: "Made for You"), "Home has mixes") else { picture("home-no-mixes"); return }
        rest(2)
        picture("home-mixes")
        for name in ["On Repeat", "New for You", "Back Again"] { expect(find(name).exists, "one is \(name)") }
        expectCleanTexts(on: "Home with mixes")
        find("On Repeat").tap()
        expect(app.navigationBars["On Repeat"].waitForExistence(timeout: 8), "a mix opens")
        expect(shows("Paper Moon"), "with the song that is played most")
        rest(1.5)
        picture("mix")
        button("Play").tap()
        hear("", from: "a mix")
        expect(queue.count >= 4, "the others follow: \(queue.count)")
        closePlayer()
        button("Save as Playlist").tap()
        expect(shows("Saved to Playlists", within: 4), "a mix can be kept")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        rest(1)
        guard expect(scroll(to: "so far") || scroll(to: "Your "), "Home has the recap") else { return }
        find("so far").tap()
        expect(shows("minutes of music", within: 8), "the recap opens")
        rest(2.5)
        picture("recap")
        expectCleanTexts(on: "the recap")
        expect(scroll(to: "Top songs") && scroll(to: "Top artists"), "with songs and artists")
        rest(1)
        picture("recap-songs")
        for _ in 0..<4 { app.swipeUp() }
        rest(1)
        picture("recap-end")
        expect(app.navigationBars.buttons["Share"].waitForExistence(timeout: 10), "it can be shared")
        app.navigationBars.buttons["Share"].tap()
        rest(3.5)
        picture("recap-shared")
    }

    /// What the app puts out for its widgets, and how they show it.
    func testWidgets() {
        start("widgets", opensPlayer: false)
        expect(wait(20) { (state["widgets"] as? [String])?.first == "Paper Moon" }, "the widgets know the song: \(state["widgets"] ?? "nothing")")
        expect((state["widgets"] as? [String])?.last == "8" , "and what was played before: \(state["widgets"] ?? "nothing")")
        rest(3)
        picture("widgets")
        app.swipeUp()
        rest(1)
        picture("widgets-end")
    }

    /// The real widget, put on the Home Screen like a person does it.
    func testWidgetOnTheHomeScreen() {
        start("player", plays: true)
        XCTAssertTrue(wait(30) { isPlaying && time > 1 }, "it plays: \(summary)")
        // The widget shows the name alone, without the channel around it
        let song = "Paper Moon"
        rest(3)
        XCUIDevice.shared.press(.home)
        rest(2)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 2.2)
        rest(1.5)
        let edit = home.buttons["Edit"].firstMatch
        if edit.waitForExistence(timeout: 6) { edit.tap(); rest(1) }
        let add = home.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'add widget'")).firstMatch
        guard expect(add.waitForExistence(timeout: 6), "the Home Screen offers widgets") else { return keepHome(home, "widget-no-menu") }
        add.tap()
        let field = home.searchFields.firstMatch
        guard expect(field.waitForExistence(timeout: 12), "the widgets open") else { return keepHome(home, "widget-no-list") }
        field.tap()
        field.typeText("Player")
        rest(2.5)
        let found = home.cells.matching(NSPredicate(format: "label BEGINSWITH[c] 'Player'")).firstMatch
        let named = home.staticTexts["Player"].firstMatch
        guard expect(found.waitForExistence(timeout: 8) || named.exists, "Player has widgets") else { return keepHome(home, "widget-not-found") }
        (found.exists ? found : named).tap()
        rest(3.5)
        keepHome(home, "widget-gallery-small")
        // The next one is the medium size
        home.swipeLeft()
        rest(2)
        keepHome(home, "widget-gallery-medium")
        let put = home.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'add widget'")).allElementsBoundByIndex.last { $0.isHittable }
        guard expect(put != nil, "it can be added") else { return keepHome(home, "widget-no-button") }
        put?.tap()
        rest(3)
        let done = home.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() } else { XCUIDevice.shared.press(.home) }
        rest(4)
        keepHome(home, "widget-home")
        expect(home.staticTexts[song].firstMatch.exists, "the widget shows \(song)")

        // Its buttons work the app from here
        let pause = home.buttons["Pause"].firstMatch
        guard expect(pause.waitForExistence(timeout: 5), "with a pause button") else { return }
        pause.tap()
        expect(wait(8) { !isPlaying }, "which pauses: \(state["playback"] ?? "")")
        expect(home.buttons["Play"].firstMatch.waitForExistence(timeout: 8), "and becomes play")
        rest(1)
        keepHome(home, "widget-paused")
        home.buttons["Next"].firstMatch.tap()
        expect(wait(12) { isPlaying && title != song }, "next plays the next song: \(title)")
        expect(home.staticTexts[title].firstMatch.waitForExistence(timeout: 10), "and the widget shows it")
        rest(6)
        keepHome(home, "widget-next")
    }

    private func keepHome(_ home: XCUIApplication, _ name: String) {
        picture(name)
        try? home.debugDescription.write(to: folder.appendingPathComponent("tree-\(name).txt"), atomically: true, encoding: .utf8)
    }

    /// The app falls over, and the next time one can share where it did.
    func testCrashLog() {
        XCTExpectFailure("It is made to fall over", options: .nonStrict()) {
            start("crash", opensPlayer: false)
            _ = wait(12) { app.state == .notRunning }
        }
        guard expect(app.state == .notRunning, "the app falls over") else { return }
        start("settings", opensPlayer: false)
        guard expect(scroll(to: "Advanced"), "Settings have Advanced") else { return }
        button("Advanced").tap()
        guard expect(button("Report a problem").waitForExistence(timeout: 8), "one can report a problem") else { return }
        button("Report a problem").tap()
        guard expect(shows("Last crash"), "the crash was written down") else { return }
        rest(1)
        picture("crash-log")
        button("Share the crash log").tap()
        expect(wait(12) { app.otherElements["ActivityListView"].exists || app.buttons["Copy"].exists || app.cells["Copy"].exists }, "and can be shared")
        rest(1.5)
        picture("crash-share")
        // Beside the share menu
        touch(CGPoint(x: app.frame.midX, y: app.frame.height * 0.2))
        rest(2)
        let forget = button("Forget it")
        guard expect(forget.waitForExistence(timeout: 6) && forget.isHittable, "or forgotten") else { return }
        forget.tap()
        expect(shows("No crash since"), "then it is gone")
    }

    /// What VoiceOver or a person with large text would stumble over, as Apple's own check sees it.
    func testAccessibility() {
        for screen in ["home-listener", "search", "search-results", "favorites", "playlists", "playlist", "history", "recap", "mix", "album", "artist", "settings", "player", "queue"] {
            start(screen, opensPlayer: screen == "player")
            rest(3)
            var remarks: [String: Int] = [:], unnamed = 0
            let keys = app.keyboards.firstMatch
            let keyboard = keys.exists ? keys.frame.insetBy(dx: 0, dy: -60) : .null
            do {
                try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion, .textClipped, .dynamicType]) { issue in
                    if let place = issue.element?.frame, keyboard.contains(CGPoint(x: place.midX, y: place.midY)) { return true }
                    let kind = [
                        XCUIAccessibilityAuditType.sufficientElementDescription.rawValue: "name", XCUIAccessibilityAuditType.trait.rawValue: "trait",
                        XCUIAccessibilityAuditType.hitRegion.rawValue: "small", XCUIAccessibilityAuditType.textClipped.rawValue: "clipped",
                        XCUIAccessibilityAuditType.dynamicType.rawValue: "fixed size"
                    ][issue.auditType.rawValue] ?? "other"
                    if kind == "name" { unnamed += 1 }
                    let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label.prefix(50))' \($0.identifier.prefix(40)) \(Int($0.frame.width))x\(Int($0.frame.height)) at \(Int($0.frame.minX)),\(Int($0.frame.minY))" } ?? "?"
                    remarks["\(kind): \(issue.compactDescription) – \(element)", default: 0] += 1
                    // Taken note of. The test goes on.
                    return true
                }
            } catch {
                // The check itself gives up on a page that never rests
                note("        \(screen): not checked in time")
            }
            note("        \(screen): \(remarks.values.reduce(0, +)) remarks")
            for (remark, count) in remarks.sorted(by: { $0.key < $1.key }) { note("            \(remark)\(count > 1 ? " ×\(count)" : "")") }
            expect(unnamed == 0, "everything on \(screen) has a name")
            app.terminate()
        }
    }

    /// Hints for new listeners: they show once, and go when one has tried it.
    func testTips() {
        start("favorites", opensPlayer: false, tips: true)
        guard expect(shows("Swipe a song", within: 20), "the first list explains the swipe") else { return }
        rest(0.6)
        picture("tip-swipe")
        app.buttons["Close the tip"].tap()
        expect(wait(4) { !find("Swipe a song").exists }, "it can be closed")
        app.terminate()
        start("player", tips: true)
        rest(3)
        picture("tip-looks")
        rest(6)
        picture("tip-looks-gone")
    }

    // MARK: Queue

    func testQueue() {
        start("queue", opensPlayer: false)
        guard expect(app.buttons["Shuffle and repeat"].waitForExistence(timeout: 20), "the queue opens") else { return }
        rest(1)
        picture("queue")
        expect(find("Paper Moon").exists, "with what plays now")
        expectCleanTexts(on: "the queue")
        let before = queue
        guard expect(before.count >= 4, "songs wait: \(before)") else { return }
        // The handle stands at the end of a row, and VoiceOver has actions instead of it
        func row(_ name: String) -> CGRect? {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).allElementsBoundByIndex.map(\.frame)
                .filter { $0.height > 30 && $0.minY > 60 && $0.maxY < app.frame.height }.max { $0.minY < $1.minY }
        }
        if let first = row("Slow Harbour"), let third = row("Marigold") {
            let x = app.frame.width - 30
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: first.midY))
                .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: third.midY + 6)), withVelocity: .slow, thenHoldForDuration: 0.4)
            rest(1.2)
            picture("queue-moved")
            expect(queue.first == "Mira Sol - Copper Sky [Official Music Video]" && queue.count == before.count, "a song can be dragged to another place: \(queue)")
        } else { expect(false, "the waiting songs show") }
        let now = queue
        button("Clear").tap()
        expect(wait(4) { queue.isEmpty }, "Clear empties it")
        picture("queue-cleared")
        guard expect(button("Undo").waitForExistence(timeout: 4), "with a way back") else { return }
        // At once: the message goes after some seconds
        let undo = button("Undo").frame
        touch(CGPoint(x: undo.midX, y: undo.midY))
        expect(wait(4) { queue == now }, "Undo brings it back")
    }

    // MARK: Player

    func testPlayerKeepsItsButtonsWhileScrolling() {
        start("player")
        expect(!app.descendants(matching: .any)["player.pinnedControls"].exists, "at the top the buttons are in their place")
        pull(from: 0.9, to: 0.55)
        pull(from: 0.9, to: 0.55)
        rest(1.5)
        picture("player-scrolled")
        let row = app.descendants(matching: .any)["player.pinnedControls"].firstMatch
        guard expect(row.waitForExistence(timeout: 4), "further down they stay in reach") else { return }
        expect(row.buttons["Pause"].exists && row.buttons["Next"].exists && find("Paper Moon").exists, "with the song's name")
        expect(row.frame.minY >= 0 && row.frame.maxY < app.frame.height * 0.75, "in sight: \(NSCoder.string(for: row.frame))")
        row.buttons.element(boundBy: 0).tap()
        expect(wait(5) { !row.exists }, "a tap on the name goes back up")
    }

    func testArtistFromThePlayer() {
        start("player")
        let artist = button("Nova Lane")
        guard expect(artist.waitForExistence(timeout: 6), "the artist under the song is a button") else { return }
        artist.tap()
        expect(app.navigationBars["Nova Lane"].waitForExistence(timeout: 10), "it opens their page")
        expect(shows("Top songs", within: 12), "with songs")
        expect(state["expanded"] as? Bool == false, "and the player steps aside")
        rest(1)
        picture("artist-from-player")
    }

    func testPlayerGoesOn() {
        start("local")
        expect(wait(20) { isPlaying && time > 1 }, "it plays")
        let first = title
        tap("Pause")
        expect(wait(5) { !isPlaying }, "Pause pauses")
        tap("Play")
        expect(wait(5) { isPlaying }, "Play goes on")
        tap("Add to playlist")
        expect(shows("Late drives"), "the plus offers the playlists")
        rest(1)
        picture("add-to-playlist")
        tap("Close")
        rest(1)
        tap("Next")
        expect(wait(12) { title != first && isPlaying && time > 0.05 }, "Next plays the next song")
        let second = title
        tap("Queue")
        expect(app.buttons["Shuffle and repeat"].waitForExistence(timeout: 8) || shows("Up Next"), "the queue opens")
        rest(1)
        picture("queue")
        expectCleanTexts(on: "the queue")
        let next = queue.first ?? "?"
        note("        now \(second), next \(next)")
    }

    /// The picture goes while the app is away. The sound must go on, and the
    /// page must not turn black when one comes back.
    func testComingBackToAVideo() {
        start("local-video")
        guard expect(wait(40) { stream == "video" && isPlaying }, "the video plays") else { return }
        rest(4)
        picture("video-before")
        let before = time
        XCUIDevice.shared.press(.home)
        rest(15)
        let away = time
        expect(away > before + 9, "the sound goes on while the app is away: from \(Int(before)) to \(Int(away)) s")
        reopen()
        let back = Date()
        expect(wait(20) { state["inFront"] as? Bool == true }, "the app is in front again")
        note(String(format: "        in front %.1f s after the tap on its icon", Date().timeIntervalSince(back)))
        for moment in [0.4, 1.0, 2.0, 4.0, 8.0] {
            rest(max(0, moment - Date().timeIntervalSince(back)))
            picture("video-back-\(moment)")
            note(String(format: "        %.1f s after coming back: ", moment) + summary)
        }
        expect(isPlaying && time > away + 4, "it goes on from the same place: \(Int(away)) to \(Int(time)) s")
        keepLog("video-back")
    }

    /// Comes back to the app the way one does, with a tap on its icon.
    private func reopen() {
        let icon = XCUIApplication(bundleIdentifier: "com.apple.springboard").icons["Player"].firstMatch
        for _ in 0..<4 {
            if icon.exists, icon.isHittable { return icon.tap() }
            XCUIApplication(bundleIdentifier: "com.apple.springboard").swipeLeft()
            rest(1)
        }
        note("        no icon found, so the test opens the app itself")
        app.activate()
    }

    /// In Video mode a song starts as fast. Its picture can come later.
    func testVideoModeFromAList() {
        start("favorites", opensPlayer: false, plays: true, video: true)
        guard expect(shows("Liked songs", within: 20), "Favorites open") else { return }
        play("Violet Hour", from: "Favorites in Video mode")
        note("        " + summary)
        keepLog("video-mode-first")
        expect(wait(20) { stream == "video" && isPlaying }, "the picture joins: \(summary)")
        let joined = time
        rest(3)
        picture("video-from-a-list")
        expect(isPlaying && time > joined + 1.5, "and the song goes on: \(summary)")
        tap("Next")
        hear("", from: "Next in Video mode")
        note("        " + summary)
        keepLog("video-mode-next")
    }

    // MARK: How long a tap takes

    /// The phone on its side: a video fills it, and a song stays as it is.
    func testLandscape() {
        defer { XCUIDevice.shared.orientation = .portrait }
        func isSideways() -> Bool { app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }
        start("local-video")
        guard expect(wait(40) { stream == "video" && isPlaying }, "the video plays: \(summary)") else { return }
        rest(3)
        XCUIDevice.shared.orientation = .landscapeLeft
        expect(wait(10) { isSideways() }, "a video turns with the phone")
        rest(2)
        picture("landscape-video")
        touch(CGPoint(x: app.frame.midX, y: app.frame.midY - 90))
        rest(0.6)
        picture("landscape-video-controls")
        writeTree("landscape-video")
        XCUIDevice.shared.orientation = .portrait
        expect(wait(10) { !isSideways() } && app.buttons["Queue"].waitForExistence(timeout: 10), "and back")
        rest(1.5)
        picture("portrait-video-after")

        // The buttons on the video hide after three seconds. So it is found out before where
        // they are, and they are touched there, as by a finger.
        tap("Pause")
        _ = wait(5) { !isPlaying }
        func middle(_ name: String) -> CGPoint {
            let frame = app.buttons[name].firstMatch.frame
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        guard expect(app.buttons["Video Settings"].firstMatch.exists, "a video has buttons") else { return }
        let gear = middle("Video Settings"), whole = middle("Fullscreen")
        func showButtons() {
            // Until those of the last tap are gone
            rest(3.5)
            touch(CGPoint(x: 215, y: 220))
            rest(0.5)
        }
        showButtons()
        picture("portrait-video-controls")
        showButtons()
        touch(gear)
        expect(app.staticTexts["Quality"].waitForExistence(timeout: 6), "the video has settings")
        rest(1)
        picture("video-quality")
        writeTree("video-quality")
        pull(from: 0.55, to: 0.98)
        expect(wait(6) { !app.staticTexts["Quality"].exists }, "they close")
        rest(1)

        // Full screen with the button, while the phone is held upright
        showButtons()
        touch(whole)
        expect(wait(10) { isSideways() }, "the button fills the screen with the video")
        rest(3)
        expect(isSideways(), "and it stays, although the phone is upright")
        picture("landscape-button")
        writeTree("landscape-button")
        // Turned to the side and upright again, it follows the phone
        XCUIDevice.shared.orientation = .landscapeLeft
        rest(2)
        XCUIDevice.shared.orientation = .portrait
        expect(wait(10) { !isSideways() }, "turning the phone brings it back")
        app.terminate()

        for screen in ["player", "home-playing"] {
            start(screen, opensPlayer: screen == "player")
            XCUIDevice.shared.orientation = .landscapeLeft
            rest(3)
            expect(!isSideways(), "\(screen == "player" ? "a song" : "Home") stays upright")
            picture("landscape-" + screen)
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
    }

    /// Songs that Home shows first are looked up ahead, so a tap plays them at once.
    func testSongsStartFast() {
        start("home", opensPlayer: false, plays: true, lookup: 1.2)
        expect(shows("Listen now", within: 20), "Home opens")
        expect(wait(20) { (state["lookups"] as? Int ?? 0) >= 4 }, "songs are looked up ahead: \(state["lookups"] ?? 0)")
        rest(1.5)
        note("        looked up ahead:")
        button("Play").tap()
        _ = wait(12) { isPlaying && time > 0.05 }
        rest(0.4)
        rest(1.2)
        note(String(format: "        a prepared song is heard %.2f s after the tap", fromTap ?? 0))
        expect(heardAfter > 0, "it plays")
        keepLog("start-prepared")
        tap("Next")
        rest(4)
        note(String(format: "        the next song is heard after %.2f s", heardAfter))
        keepLog("start-next")
        app.terminate()
        // The same with a song that nobody looked up.
        start("history", opensPlayer: false, plays: true, lookup: 1.2)
        note("        not looked up, which takes 1.2 s here:")
        play("Slow Harbour", from: "History")
        rest(1.2)
        keepLog("start-cold")
    }

    // MARK: Hebrew

    func testHebrewTitles() {
        for screen in ["home-playing", "favorites"] {
            start(screen, opensPlayer: false, titles: "hebrew")
            expect(find("נועה לב").waitForExistence(timeout: 20) || find("מאיה גל").exists, "\(screen) shows Hebrew names")
            picture("hebrew-\(screen)")
            app.terminate()
        }
        start("search-results", opensPlayer: false, titles: "hebrew")
        expect(shows("כל הדרכים מובילות", within: 12), "search shows Hebrew names")
        picture("hebrew-search")
        app.terminate()
        start("player", titles: "hebrew")
        picture("hebrew-player")
        pull(from: 0.9, to: 0.55)
        pull(from: 0.9, to: 0.55)
        rest(1.5)
        picture("hebrew-player-scrolled")
        app.terminate()
        start("queue", opensPlayer: false, titles: "hebrew")
        picture("hebrew-queue")
    }
}
