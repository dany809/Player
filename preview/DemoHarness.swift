//
//  DemoHarness.swift
//  Player
//
//  Fills the app with made-up songs so preview.yml can photograph it in a
//  simulator. Only the preview build copies this file in; the IPA never has it.
//

import SwiftUI
import WidgetKit

@MainActor
enum DemoHarness {
    static let screen = ProcessInfo.processInfo.environment["PLAYER_DEMO"] ?? ""
    private static let theme = ProcessInfo.processInfo.environment["PLAYER_THEME"] ?? "dark"
    /// Songs play from this Mac when set, however they are started.
    private static let plays = ProcessInfo.processInfo.environment["PLAYER_PLAYS"] == "yes"
    /// How many seconds it takes to look a song up, as YouTube does.
    private static let lookup = Double(ProcessInfo.processInfo.environment["PLAYER_LOOKUP"] ?? "") ?? 0
    /// A song is in the mini player, whatever page is up.
    private static let holds = ProcessInfo.processInfo.environment["PLAYER_HOLDS"] == "yes"
    /// Search needs no key. With one it goes on when YouTube Music is closed.
    static var searchKey: String? { screen == "search-backup" ? "demo" : nil }
    private static let songs = ProcessInfo.processInfo.environment["PLAYER_TITLES"] == "hebrew" ? hebrewSongs : englishSongs
    private static let englishSongs: [(title: String, channel: String, length: Double)] = [
        ("Nova Lane - Paper Moon (Official Audio)", "Nova Lane", 214),
        ("Slow Harbour", "The Lanterns - Topic", 187),
        ("Mira Sol - Copper Sky [Official Music Video]", "MiraSolVEVO", 236),
        ("Night Bus Home", "Otto Reyes - Topic", 201),
        ("Glass Garden (Lyric Video)", "Halden", 178),
        ("נועה לב - ירח מלא (הקליפ הרשמי)", "נועה לב", 224),
        ("Violet Hour", "Kestrel & Co. - Topic", 252),
        ("Marigold | Official Visualizer", "Juno Park", 193),
        ("Tidewater (Live at the Old Mill)", "The Lanterns", 305),
        ("Say It Plain", "Ama Bright - Topic", 169),
        ("Cassette Summer", "Polar Arcade", 221),
        ("Low Winter Sun", "Idris Vale - Topic", 276),
        ("Half a World Away From the Place We Used to Call Home", "Marlowe", 243),
        ("Ember", "Sana Oduya - Topic", 158),
        ("Long Way Round", "Bram Osei - Topic", 214)
    ]

    /// Names as long as they get, most of them in Hebrew.
    private static let hebrewSongs: [(title: String, channel: String, length: Double)] = [
        ("נועה לב - כל הדרכים מובילות אלייך הביתה כשהלילה יורד על העיר (הקליפ הרשמי)", "נועה לב", 214),
        ("יואב שחר ולהקת הגשר - אם תחזרי אליי לפני שהחורף ייגמר, אולי עוד נספיק לרקוד", "יואב שחר - הערוץ הרשמי", 187),
        ("רחובות ריקים", "להקת הגשר - Topic", 236),
        ("Ama Bright & עידו רון - Say It Plain / תגיד את זה פשוט (Prod. By Halden)", "Ama Bright", 201),
        ("מחרוזת חתונות 2026 של שירי אהבה מזרחיים שכולם מכירים ואוהבים לשיר יחד", "תמיר אלון", 178),
        ("נועה לב - ירח מלא (הקליפ הרשמי)", "נועה לב", 224),
        ("הבטחת לי ים - ליאור מזור מארח את הדר קסם בהופעה חיה בקיסריה (Live)", "ליאור מזור הערוץ הרשמי", 252),
        ("סתיו", "מאיה גל - Topic", 193),
        ("עד שהבוקר יעלה מעל ההרים ונשכח את כל מה שאמרנו אתמול בלילה", "להקת הגשר", 305),
        ("Tidewater (Live at the Old Mill)", "The Lanterns", 169),
        ("אל תלכי עכשיו / Don't Go Now", "עידו רון", 221),
        ("שיר ערש לילד שלא רצה לישון ולאבא שלו שנרדם לפניו על הספה בסלון", "דנה ברק - Topic", 276),
        ("Half a World Away From the Place We Used to Call Home", "Marlowe", 243),
        ("ים", "מאיה גל - Topic", 158),
        ("הדרך הארוכה סביב", "יואב שחר - Topic", 214)
    ]

    /// Real songs as mixed as somebody's history, with hours-long mixes among them.
    private static let realSongs: [(id: String, title: String, channel: String, length: Double)] = [
        ("fXFLjct5agw", "עומר אדם – קאקדילה (Prod. By Moshe & Ofek)", "עומר אדם - הערוץ הרשמי", 165),
        ("dQw4w9WgXcQ", "Rick Astley - Never Gonna Give You Up (Official Video)", "Rick Astley", 214),
        ("sTwmZksK8Ww", "1 Hour Chill Rap & RnB Mix", "gaurav kotecha", 3617),
        ("YlDAzMpbZso", "فيروز - فيروزيات الصباح", "Fairuz Lovers", 5227),
        ("uPudE8nDog0", "Don't You Want Me", "The Human League", 207)
    ]

    /// Without a connection, as long as a test has put a file beside the report.
    nonisolated static var isCutOff: Bool {
        guard let path = ProcessInfo.processInfo.environment["PLAYER_REPORT"], !path.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("offline").path)
    }

    /// Sound that is there at once and a picture that comes later, the way YouTube
    /// often serves them. YouTube itself turns down the machines that run this.
    static func streams(for id: String) async throws -> [(stream: Stream, delay: Double)]? {
        guard screen.hasPrefix("local") || plays else { return nil }
        if isCutOff { throw URLError(.notConnectedToInternet) }
        lookups += 1
        if lookup > 0 { try await Task.sleep(for: .seconds(lookup)) }
        let base = "http://127.0.0.1:8123/", wishes = ProcessInfo.processInfo.environment
        // The sound settings that come with the app are for songs that end soon.
        let isShort = wishes["PLAYER_SOUND"] == "usual" || screen.hasPrefix("local-cross")
        let sound = ["local-short": "short.m4a", "local-album": "cross.m4a"][screen] ?? (isShort ? "cross.m4a" : "tone.m4a")
        // Every song has a video of its own when they cross. YouTube gives out the picture later than the sound.
        let place = realSongs.firstIndex { $0.id == id } ?? id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        // One without a video among the others
        if wishes["PLAYER_CLIP"] == "mixed", place == 1 {
            return [(Stream(url: URL(string: base + sound + "?id=" + id)!, format: "m4a", audioCodec: "mp4a", bitrate: 128_000, isAudioOnly: true), 0)]
        }
        let clip = isShort ? "cross\(place % 3).mp4" : (wishes["PLAYER_CLIP"].flatMap { $0.isEmpty ? nil : $0 } ?? "clip") + ".mp4"
        return [
            (Stream(url: URL(string: base + sound + "?id=" + id)!, format: "m4a", audioCodec: "mp4a", bitrate: 128_000, isAudioOnly: true), 0),
            // YouTube calls every one of them 720p, whatever its shape
            (Stream(url: URL(string: base + clip + "?id=" + id)!, resolution: StreamResolution(width: 1280, height: 720), format: "mp4", videoCodec: "avc1"),
             Double(wishes["PLAYER_PICTURE"] ?? "") ?? 9),
            (Stream(url: URL(string: base + clip + "?id=" + id + "&small=yes")!, resolution: StreamResolution(width: 640, height: 360), format: "mp4", videoCodec: "avc1"),
             Double(wishes["PLAYER_PICTURE"] ?? "") ?? 9)
        ]
    }

    private static var lookups = 0
    /// Whether the asked page is up.
    private static var isReady = false
    /// How long the last song took from being chosen to being heard, and
    /// which one is being waited for.
    private static var heardAfter = 0.0
    private static var awaited: (song: String, since: Date?) = ("", nil)

    /// Tells the tap test what the player is doing.
    private static func report(_ env: AppEnvironment) {
        guard let path = ProcessInfo.processInfo.environment["PLAYER_REPORT"], !path.isEmpty else { return }
        Task { @MainActor in
            var round = 0
            while !Task.isCancelled {
                let state = env.playerService.state
                let song = state.currentVideo?.id.videoID ?? ""
                if song != awaited.song { awaited = (song, Date()) }
                if let since = awaited.since, state.playbackState == .playing, state.currentTime > 0.05 {
                    heardAfter = Date().timeIntervalSince(since)
                    awaited.since = nil
                }
                round += 1
                try? await Task.sleep(for: .milliseconds(25))
                guard round % 4 == 0 else { continue }
                let shelf = await PlayerWidgetPlace.read()
                let info: [String: Any] = [
                    "playback": "\(state.playbackState)", "time": state.currentTime, "title": state.currentVideo?.title ?? "",
                    "stream": state.currentStream.map { $0.isAudioOnly ? "audio" : "video" } ?? "none",
                    "size": state.currentStream?.resolution.map { "\($0.width)x\($0.height)" } ?? "",
                    // Whose sound and picture it is, which can be a music video's
                    "source": state.currentStream?.url.query() ?? "",
                    "videoMode": !env.settingsManager.audioOnlyModeEnabled, "awaitsPicture": state.isAwaitingVideo,
                    "queue": state.queue.map(\.video.title), "label": env.queueManager.currentQueueSourceLabel ?? "",
                    "lookups": lookups, "expanded": env.navigationCoordinator.isPlayerExpanded,
                    "mode": state.queueMode.rawValue, "history": state.history.count, "crossing": env.playerService.leaving != nil,
                    // Not only the player says so, mpv has one as well
                    "picture": state.showsPicture && (env.playerService.currentBackend as? MPVBackend)?.demoHasPicture == true,
                    "pip": state.pipState == .active ? "active" : "no", "pipPossible": state.isPiPPossible,
                    "signed": PlayerIdentity.signed ?? "nobody",
                    "ready": isReady, "heardAfter": heardAfter, "inFront": UIApplication.shared.applicationState == .active,
                    "libraryProblem": env.dataManager.storeProblem != nil,
                    "favorites": env.dataManager.bookmarksCount(), "playlists": env.dataManager.playlists().count,
                    "widgets": shelf.map { [$0.song?.title ?? "", "\($0.isPlaying)", "\($0.recent.count)"] } ?? [],
                    "setAside": (try? FileManager.default.contentsOfDirectory(atPath: LibraryStore.asideFolder.path).count) ?? 0
                ]
                if let data = try? JSONSerialization.data(withJSONObject: info) {
                    try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
                }
                if round % 40 == 0 { writeLog(beside: path) }
            }
        }
    }

    /// What both songs are doing while one goes over into the next, as mpv has it.
    private static func traceCrossing(_ env: AppEnvironment) {
        guard let path = ProcessInfo.processInfo.environment["PLAYER_REPORT"], !path.isEmpty else { return }
        let file = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("crossing.txt")
        try? Data().write(to: file)
        Task { @MainActor in
            var after = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let player = env.playerService, state = player.state
                let isNearEnd = state.duration > 0 && state.duration - state.currentTime < 9 && state.playbackState == .playing
                if player.leaving != nil || isNearEnd { after = 25 } else { after -= 1 }
                guard after > 0 else { continue }
                var line: [String: Any] = [
                    "at": Date().timeIntervalSince1970, "playback": "\(state.playbackState)", "title": state.currentVideo?.title ?? "", "time": state.currentTime
                ]
                if let old = player.leaving?.engine { line["old"] = old.demoSound() }
                if let new = player.currentBackend as? MPVBackend { line["new"] = new.demoSound() }
                guard let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys), let handle = try? FileHandle(forWritingTo: file) else { continue }
                handle.seekToEndOfFile(); handle.write(data + Data("\n".utf8)); try? handle.close()
            }
        }
    }

    /// What is heard and seen, twenty times a second: every engine with a song, as mpv has it.
    private static func traceEverything(_ env: AppEnvironment) {
        guard ProcessInfo.processInfo.environment["PLAYER_TRACE"] == "yes",
              let path = ProcessInfo.processInfo.environment["PLAYER_REPORT"], !path.isEmpty else { return }
        let file = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("trace.txt")
        try? Data().write(to: file)
        Task { @MainActor in
            guard let handle = try? FileHandle(forWritingTo: file) else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                let player = env.playerService, state = player.state
                var line: [String: Any] = [
                    "at": Date().timeIntervalSince1970, "playback": "\(state.playbackState)", "title": state.currentVideo?.title ?? "", "time": state.currentTime,
                    "stream": state.currentStream.map { $0.isAudioOnly ? "audio" : "video" } ?? "none", "picture": state.showsPicture
                ]
                if let old = player.leaving?.engine { line["old"] = old.demoSound() }
                if let new = player.currentBackend as? MPVBackend { line["new"] = new.demoSound() }
                guard let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys) else { continue }
                handle.write(data + Data("\n".utf8))
            }
        }
    }

    /// The app's own log of what the player did, with times.
    private static func writeLog(beside path: String) {
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss.SSS"
        let lines = LoggingService.shared.entries.filter { $0.category == .player || $0.category == .mpv || $0.level == .error }
            .sorted { $0.timestamp < $1.timestamp }.suffix(500)
            .map { "\(clock.string(from: $0.timestamp)) \($0.category.rawValue) \($0.message)\($0.details.map { " | " + $0 } ?? "")" }
        let file = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("applog.txt")
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    static func video(_ index: Int, related: [Video]? = nil) -> Video {
        let song = songs[index]
        return Video(
            id: .global("demo00000\(String(format: "%02d", index))"),
            title: song.title, description: nil,
            author: Author(id: "demo\(index)", name: song.channel),
            duration: song.length, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
            thumbnails: [Thumbnail(url: URL(string: "http://127.0.0.1:8123/art\(index).jpg")!, quality: .maxres)],
            isLive: false, isUpcoming: false, scheduledStartTime: nil, relatedVideos: related, isShort: false
        )
    }

    /// One of hundreds of songs, each with its own picture address.
    private static func many(_ index: Int) -> Video {
        let song = songs[index % songs.count]
        return Video(
            id: .global("many\(String(format: "%07d", index))"), title: "\(song.title) \(index)", description: nil,
            author: Author(id: "demo\(index % 40)", name: song.channel), duration: song.length, publishedAt: nil, publishedText: nil,
            viewCount: nil, likeCount: nil,
            thumbnails: [Thumbnail(url: URL(string: "http://127.0.0.1:8123/art\(index % songs.count).jpg?song=\(index)")!, quality: .maxres)],
            isLive: false, isUpcoming: false, scheduledStartTime: nil, isShort: false
        )
    }

    private static func seedMany(_ env: AppEnvironment) {
        let data = env.dataManager
        guard data.bookmarksCount() < 100 else { return }
        for index in 0..<220 { data.addBookmark(for: many(index)) }
        for index in 0..<260 { data.updateWatchProgressLocal(for: many(index + 100), seconds: 150, duration: 200) }
    }

    /// Notes every moment in which the app doesn't answer, as a finger would feel it.
    private static func watchForStalls() {
        guard let path = ProcessInfo.processInfo.environment["PLAYER_REPORT"], !path.isEmpty else { return }
        let file = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("stalls.txt")
        let screen = self.screen
        Thread.detachNewThread {
            let clock = DateFormatter()
            clock.dateFormat = "HH:mm:ss.SSS"
            while true {
                let asked = Date()
                let answered = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { answered.signal() }
                answered.wait()
                let wait = Date().timeIntervalSince(asked)
                if wait > 0.1 {
                    let line = "\(clock.string(from: asked)) \(screen) \(Int(wait * 1000)) ms\n"
                    if let handle = try? FileHandle(forWritingTo: file) {
                        handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
                    } else { try? Data(line.utf8).write(to: file) }
                }
                Thread.sleep(forTimeInterval: 0.012)
            }
        }
    }

    private static func seed(_ env: AppEnvironment) {
        let data = env.dataManager
        // Those that another test has made
        for playlist in data.playlists() where !["Late drives", "Sunday kitchen", "Focus"].contains(playlist.title) { data.deletePlaylist(playlist) }
        // The songs of another run may have other names.
        if data.bookmarksCount() > 0 {
            guard data.bookmarks(limit: 1).first?.title != songs[9].title else { return }
            for bookmark in data.bookmarks(limit: 1000) { data.removeBookmark(for: bookmark.videoID) }
            for playlist in data.playlists() { data.deletePlaylist(playlist) }
            data.clearWatchHistory()
        }
        for index in [9, 6, 12, 4, 7, 1, 2, 0].reversed() { data.addBookmark(for: video(index)) }
        for index in [13, 5, 8, 3, 11, 10, 2, 1, 0].reversed() {
            data.updateWatchProgressLocal(for: video(index), seconds: index == 8 ? 120 : songs[index].length, duration: songs[index].length)
        }
        for (name, items) in [("Late drives", [3, 11, 6, 13]), ("Sunday kitchen", [7, 2, 9]), ("Focus", [12, 4, 10, 1, 0])] {
            let playlist = data.createPlaylist(title: name)
            for index in items { data.addToPlaylist(video(index), playlist: playlist) }
        }
        for query in ["the lanterns live", "nova lane", "rainy day mix"] { data.addSearchQuery(query) }
    }

    private static func play(_ env: AppEnvironment, _ index: Int, audio: Bool, paused: Bool = false, at start: Double = 84) {
        env.settingsManager.audioOnlyModeEnabled = audio
        let state = env.playerService.state
        state.setCurrentVideo(
            video(index, related: screen == "player-related" ? [1, 7, 9, 10].map { video($0) } : nil),
            stream: Stream(url: URL(string: "http://127.0.0.1:8123/none.m4a")!, format: "m4a", audioCodec: "mp4a.40.2", isAudioOnly: audio)
        )
        state.duration = songs[index].length
        state.currentTime = start
        state.isFirstFrameReady = audio
        state.isBufferReady = true
        state.setPlaybackState(paused ? .paused : .playing)
        state.addToQueue([1, 2, 7, 3, 10].map { video($0) }, queueSource: .manual)
        guard !paused else { return }
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                state.currentTime += 0.25
            }
        }
    }

    /// Three months of music, so that there is something to make mixes and a recap from.
    private static func listen() {
        var dice = PlayerDailyRandom(day: Date(timeIntervalSince1970: 1_800_000_000))
        let now = Date(), log = PlayerPlayLog.shared
        var plays: [PlayerPlay] = []
        for day in stride(from: 88, through: 0, by: -1) {
            for turn in 0..<Int.random(in: 2...7, using: &dice) {
                // Some songs are played far more than others, and some only at first
                let index = day > 45 ? [2, 6, 9, 12, 13, 4][Int.random(in: 0..<6, using: &dice)] : [0, 0, 0, 1, 1, 10, 7, 11, 0, 14, 1, 3][Int.random(in: 0..<12, using: &dice)]
                let date = now.addingTimeInterval(-Double(day) * 86400 - Double(turn) * 1500)
                plays.append(PlayerPlay(video(index), date: date, heard: songs[index].length * Double.random(in: 0.6...1, using: &dice)))
            }
        }
        log.replace(with: plays.sorted { $0.date < $1.date })
        PlayerMixes.shared.forget()
    }

    static var wordsWindow: UIWindow?
    /// Runs before the library is opened.
    static func beforeLibrary() {
        guard !screen.isEmpty else { return }
        // The hints for new listeners only show where a test asks for them
        let known = ProcessInfo.processInfo.environment["PLAYER_TIPS"] == "yes" ? [] : PlayerTip.allCases.map(\.rawValue)
        UserDefaults.standard.set(known, forKey: PlayerTips.key)
        for key in ["songs.asCovers", "favorites.order"] { UserDefaults.standard.removeObject(forKey: key) }
        // A phone that knows no backup
        if screen == "backup-empty" { _ = KeychainCredentialStore(service: "com.player.backup").delete(key: "code") }
        guard ProcessInfo.processInfo.environment["PLAYER_BROKEN"] == "yes" else { return }
        let home = LibraryStore.home
        try? FileManager.default.createDirectory(at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        for end in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: home.path + end) }
        try? Data(String(repeating: "this is not a database ", count: 400).utf8).write(to: home)
    }

    static func run(_ env: AppEnvironment, showLyrics: Binding<Bool>) async {
        guard !screen.isEmpty else { return }
        LoggingService.shared.isEnabled = true
        // Every run starts as the app comes, whatever the last one left.
        env.settingsManager.audioOnlyModeEnabled = ProcessInfo.processInfo.environment["PLAYER_MODE"] != "video"
        report(env)
        traceCrossing(env)
        traceEverything(env)
        watchForStalls()
        Task { @MainActor in
            while !Task.isCancelled {
                env.connectivityMonitor.pretend(online: !isCutOff)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        if screen.hasPrefix("big-") { seedMany(env) }
        env.settingsManager.theme = theme == "light" ? .light : .dark
        let nav = env.navigationCoordinator
        UserDefaults.standard.removeObject(forKey: PlayerLyricStyle.key)
        PlayerLookStore.shared.choose(.cover)
        // Songs cross only where a test asks for it. "usual" is what comes with the app.
        PlayerSound.shared.choices = PlayerSoundChoices()
        let sound = ProcessInfo.processInfo.environment["PLAYER_SOUND"]
        if sound != "usual" { PlayerSound.shared.choices.crossfade = sound == "crossfade" ? 5 : 0 }
        env.playerService.state.queueMode = .normal
        if screen == "backup-empty" {
            for bookmark in env.dataManager.bookmarks(limit: 1000) { env.dataManager.removeBookmark(for: bookmark.videoID) }
            for playlist in env.dataManager.playlists() { env.dataManager.deletePlaylist(playlist) }
        } else if screen != "empty" { seed(env) }
        if screen == "home-listener" || screen == "recap" || screen == "mix" { listen() }
        await PlayerAmbience.shared.follow(env.dataManager.watchHistory(limit: 1).first?.toVideo())
        try? await Task.sleep(for: .milliseconds(600))
        if holds { play(env, 2, audio: true) }

        switch screen {
        case "big-home", "big-search": play(env, 2, audio: true); if screen == "big-search" { nav.router.select(.search) }
        case "big-favorites": play(env, 2, audio: true); nav.navigate(to: .bookmarks)
        case "big-history": play(env, 2, audio: true); nav.navigate(to: .history)
        case "big-player":
            play(env, 0, audio: true)
            env.playerService.state.addToQueue((0..<60).map { many($0) }, queueSource: .manual)
            nav.expandPlayer(animated: false)
        case "home-playing": play(env, 2, audio: true)
        case "search": nav.router.select(.search)
        case "search-results": nav.navigate(to: .search("paper"))
        case "search-artist": nav.navigate(to: .search("the lanterns"))
        case "search-backup": nav.navigate(to: .search("backup"))
        case "search-slow": nav.navigate(to: .search("slow song"))
        case "search-nothing": nav.navigate(to: .search("nothing"))
        case "search-refused": nav.navigate(to: .search("refused"))
        case "artist": nav.navigate(to: .music(.artist(PlayerMusicArtist(id: "UClanterns", name: "The Lanterns"))))
        case "artist-named": nav.navigate(to: .music(.artist(PlayerMusicArtist(id: "", name: "Juno Park"))))
        case "album": nav.navigate(to: .music(.album(PlayerMusicAlbum(id: "MPREbharbour", title: "Harbour Lights", artist: "The Lanterns"))))
        case "album-film": nav.navigate(to: .music(.album(PlayerMusicAlbum(id: "MPREbhome", title: "Rooms by the Sea", artist: "Marlowe"))))
        case "favorites": nav.navigate(to: .bookmarks)
        case "playlists": nav.navigate(to: .playlists)
        case "playlist":
            if let playlist = env.dataManager.playlists().first(where: { $0.title == "Late drives" }) {
                nav.navigate(to: .playlist(.local(playlist.id, title: playlist.title)))
            }
        case "history": nav.navigate(to: .history)
        case "widgets": play(env, 0, audio: true)
        case "crash":
            // Falls over on purpose, to see that it is written down
            isReady = true
            try? await Task.sleep(for: .seconds(1.5))
            print(songs[songs.count + env.dataManager.playlists().count])
        case "words-lines":
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 50
            window.rootViewController = UIHostingController(rootView: WordsExperiment(state: env.playerService.state))
            window.makeKeyAndVisible()
            wordsWindow = window
        case "recap": nav.navigate(to: .recap(PlayerRecap.months(in: PlayerPlayLog.shared.plays).first ?? Date()))
        case "mix":
            await PlayerMixes.shared.refresh(env)
            if let mix = PlayerMixes.shared.mixes.first { nav.navigate(to: .mix(mix)) }
        case "settings", "backup-empty": nav.navigate(to: .settings)
        case "player": play(env, 0, audio: true); nav.expandPlayer(animated: false)
        case "player-vinyl", "player-orbit", "player-poster", "player-tape":
            let look = PlayerLook(rawValue: String(screen.dropFirst(7))) ?? .cover
            let songs: [PlayerLook: Int] = [.vinyl: 6, .orbit: 1, .poster: 2, .tape: 7]
            PlayerLookStore.shared.choose(look)
            play(env, songs[look] ?? 0, audio: true)
            nav.expandPlayer(animated: false)
        case "player-vinyl-red": PlayerLookStore.shared.choose(.vinyl); play(env, 9, audio: true); nav.expandPlayer(animated: false)
        case "player-warm": play(env, 7, audio: true); nav.expandPlayer(animated: false)
        case "player-gray": play(env, 11, audio: true); nav.expandPlayer(animated: false)
        case "player-paused": play(env, 6, audio: true, paused: true); nav.expandPlayer(animated: false)
        case "player-related": play(env, 4, audio: true); nav.expandPlayer(animated: false)
        case "player-video": play(env, 2, audio: false); nav.expandPlayer(animated: false)
        case "player-nolyrics": play(env, 3, audio: true); nav.expandPlayer(animated: false)
        case "player-loading":
            PlayerLookStore.shared.choose(.vinyl)
            play(env, 6, audio: true, paused: true, at: 0)
            env.playerService.state.setPlaybackState(.loading)
            env.playerService.state.isBufferReady = false
            nav.expandPlayer(animated: false)
        case "home-loading":
            play(env, 2, audio: true, paused: true, at: 0)
            env.playerService.state.setPlaybackState(.loading)
        case "queue":
            play(env, 0, audio: true)
            nav.expandPlayer(animated: false)
            try? await Task.sleep(for: .seconds(2))
            nav.presenter.present(.queue(halfHeight: false))
        case "local-album":
            // Songs of one album, which follow without a pause
            let videos = ["Harbour Lights", "Slow Harbour", "Tidewater"].enumerated().map { index, name in
                Video(
                    id: .global("album0000\(String(format: "%02d", index))"), title: name, description: nil, author: Author(id: "UClanterns", name: "The Lanterns"),
                    duration: 26, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
                    thumbnails: [Thumbnail(url: URL(string: "https://lh3.googleusercontent.com/cover\(index)")!, quality: .maxres)],
                    isLive: false, isUpcoming: false, scheduledStartTime: nil
                )
            }
            env.queueManager.playFromList(videos: videos, index: 0, queueSource: .playlist(playlistID: "MPREbharbour", continuation: nil), sourceLabel: "Harbour Lights")
        case "local-words-video":
            // A video with words, near the first of them
            env.settingsManager.audioOnlyModeEnabled = false
            env.playerService.state.queueMode = .normal
            let place = songs.firstIndex { $0.title.contains("Copper Sky") } ?? 0
            env.queueManager.playFromList(videos: [video(place), video(place + 1)], index: 0, queueSource: .manual, sourceLabel: "Words")
            for _ in 0..<200 where env.playerService.state.playbackState != .playing { try? await Task.sleep(for: .milliseconds(100)) }
            await env.playerService.seek(to: 59)
        case "local", "local-video", "local-short", "local-cross", "local-cross-video":
            env.settingsManager.audioOnlyModeEnabled = !screen.hasSuffix("-video")
            env.playerService.state.queueMode = .normal
            let videos = realSongs.map { song in
                Video(
                    id: .global(song.id), title: song.title, description: nil, author: Author(id: song.channel, name: song.channel),
                    duration: song.length, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil,
                    thumbnails: [Thumbnail(url: URL(string: "https://i.ytimg.com/vi/\(song.id)/hqdefault.jpg")!, quality: .high)],
                    isLive: false, isUpcoming: false, scheduledStartTime: nil
                )
            }
            // Short ones follow each other, so without the hour-long mix.
            let list = screen == "local-short" || screen.hasPrefix("local-cross") ? videos.filter { $0.duration < 600 } : videos
            env.queueManager.playFromList(videos: list, index: 0, queueSource: .manual, sourceLabel: String(localized: "queue.source.history"))
        case "lyrics-long": play(env, 14, audio: true); showLyrics.wrappedValue = true
        case "lyrics": play(env, 0, audio: true); showLyrics.wrappedValue = true
        case "lyrics-stage", "lyrics-booklet":
            UserDefaults.standard.set(String(screen.dropFirst(7)), forKey: PlayerLyricStyle.key)
            play(env, 0, audio: true)
            showLyrics.wrappedValue = true
        case "lyrics-plain": play(env, 4, audio: true); showLyrics.wrappedValue = true
        case "lyrics-hebrew": play(env, 5, audio: true); showLyrics.wrappedValue = true
        case "lyrics-none": play(env, 3, audio: true); showLyrics.wrappedValue = true
        default: break
        }
        isReady = true
    }
}

// MARK: - Widgets

extension EnvironmentValues { @Entry var demoWidgetFamily = WidgetFamily.systemSmall }

extension View {
    func demoWidgetBackground(@ViewBuilder _ content: () -> some View) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background { content() }
    }
}

/// Every widget in its size, with what the app has put out for them.
struct DemoWidgetGallery: View {
    @State private var shelf = PlayerWidgetShelf()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 24) {
                    place(170, 170, .systemSmall) { NowPlayingView(shelf: shelf) }
                    place(170, 170, .systemSmall) { NowPlayingView(shelf: PlayerWidgetShelf()) }
                }
                place(364, 170, .systemMedium) { NowPlayingView(shelf: shelf) }
                place(364, 170, .systemMedium, margin: 16) { RecentlyPlayedView(shelf: shelf) }
                place(364, 382, .systemLarge, margin: 16) { RecentlyPlayedView(shelf: shelf) }
                HStack(spacing: 24) {
                    place(172, 76, .accessoryRectangular, radius: 0) { LockScreenView(shelf: shelf) }
                    place(76, 76, .accessoryCircular, radius: 38) { LockScreenView(shelf: shelf) }
                }
                .foregroundStyle(.white)
            }
            .padding(33)
        }
        .background(LinearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .task {
            for _ in 0..<40 {
                if let read = await PlayerWidgetPlace.read() { shelf = read }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func place(
        _ width: CGFloat, _ height: CGFloat, _ family: WidgetFamily, margin: CGFloat = 0, radius: CGFloat = 26, @ViewBuilder _ content: () -> some View
    ) -> some View {
        content()
            .padding(margin)
            .environment(\.demoWidgetFamily, family)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct DemoHarnessModifier: ViewModifier {
    let environment: AppEnvironment
    @State private var showLyrics = false

    func body(content: Content) -> some View {
        content
            .task { await DemoHarness.run(environment, showLyrics: $showLyrics) }
            .fullScreenCover(isPresented: .constant(DemoHarness.screen == "widgets")) { DemoWidgetGallery() }
            .fullScreenCover(isPresented: $showLyrics) {
                PlayerLyricsView(player: environment.playerService)
                    .appEnvironment(environment)
            }
    }
}


struct WordsExperiment: View {
    let state: PlayerState
    @State private var page = 0
    @State private var heights: [String: CGFloat] = [:]
    @State private var note = "running"
    static let perPage = 20
    static let configs: [(name: String, font: Font, width: CGFloat, alignment: TextAlignment, spacing: CGFloat)] = [
        ("video", .system(size: 27, weight: .bold), 592, .center, 0),
        ("list", .system(.title, weight: .bold), 374, .leading, 4),
        ("strip", .headline, 340, .leading, 0),
        ("stage", .system(size: 35, weight: .heavy).width(.expanded), 382, .center, 6)
    ]
    static let slacks: [CGFloat] = [0, 1, 2, -1]
    static let lines: [String] = {
        var random = Plain(state: 77)
        let english = "street light hums above the station rain is writing on glass I keep a seat for your reflection every window that pass paper moon hold little longer morning tickets fading in my pocket names of cities outgrew all maps were only road was you nothing here made keeping still we water pane Sleeping shoulder town never thought would remember don't mind other headlight passes by without me takes longest way around hills so am following I'll be coming home to you".split(separator: " ").map(String.init)
        let hebrew = "\u{05D9}\u{05E8}\u{05D7} \u{05DE}\u{05DC}\u{05D0} \u{05DE}\u{05E2}\u{05DC} \u{05D4}\u{05E2}\u{05D9}\u{05E8} \u{05D5}\u{05D0}\u{05E0}\u{05D9} \u{05E2}\u{05D5}\u{05D3} \u{05DE}\u{05D7}\u{05DB}\u{05D4} \u{05DB}\u{05DC} \u{05D4}\u{05D7}\u{05DC}\u{05D5}\u{05E0}\u{05D5}\u{05EA} \u{05D3}\u{05D5}\u{05DC}\u{05E7}\u{05D9}\u{05DD} \u{05D5}\u{05E8}\u{05E7} \u{05E9}\u{05DC}\u{05DA} \u{05DB}\u{05D1}\u{05D5}\u{05D9} \u{05EA}\u{05D2}\u{05D9}\u{05D3}\u{05D9} \u{05DE}\u{05D4} \u{05E0}\u{05E9}\u{05D0}\u{05E8} \u{05DC}\u{05D9}".split(separator: " ").map(String.init)
        return (0..<160).map { n in
            let words = n % 4 == 3 ? hebrew : english
            return (0..<(3 + Int(random.next() % 6))).map { _ in words[Int(random.next() % UInt64(words.count))] }.joined(separator: " ")
        }
    }()
    struct Plain: RandomNumberGenerator { var state: UInt64; mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state >> 33 } }

    private var total: Int { Self.configs.count * Self.slacks.count * (Self.lines.count / Self.perPage) }

    func line(_ text: String, _ index: Int) -> PlayerLyricLine {
        PlayerLyricLine(id: index, time: 0, text: text, words: text.split(separator: " ").map { PlayerLyricWord(text: String($0), start: 0, end: 0.01) })
    }

    var body: some View {
        let pages = Self.lines.count / Self.perPage
        let c = min(page, total - 1) / (Self.slacks.count * pages), s = min(page, total - 1) / pages % Self.slacks.count, p = min(page, total - 1) % pages
        let config = Self.configs[c], slack = Self.slacks[s]
        VStack(spacing: 6) {
            Text(note).font(.caption)
            Text(verbatim: "Ag").font(config.font).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[config.name] = $0 }
            ForEach(Self.perPage * p..<Self.perPage * (p + 1), id: \.self) { n in
                let key = "\(config.name)|\(Int(slack))|\(n)"
                PlayerKaraokeText(line: line(Self.lines[n], n), state: state, isActive: true, dim: 0.5, dotSize: 0, slack: slack, countKey: key)
                    .font(config.font).lineSpacing(config.spacing).multilineTextAlignment(config.alignment)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[key] = $0 }
                    .frame(width: config.width, alignment: config.alignment == .center ? .center : .leading)
                    .environment(\.layoutDirection, n % 4 == 3 ? .rightToLeft : .leftToRight)
            }
        }
        .id(page)
        .scaleEffect(0.35)
        .frame(width: 430, height: 932).background(Color.gray)
        .task {
            while page < total { try? await Task.sleep(for: .milliseconds(220)); page += 1 }
            write()
        }
    }

    func write() {
        var text = ""
        for config in Self.configs {
            let one = heights[config.name] ?? 1
            for slack in Self.slacks {
                var more = 0, fewer = 0, seen = 0, examples: [String] = []
                for n in Self.lines.indices {
                    let key = "\(config.name)|\(Int(slack))|\(n)"
                    guard let height = heights[key], let drawn = KaraokeCount.lock.withLock({ KaraokeCount.rows[key] }) else { continue }
                    seen += 1
                    let rows = Int(((height + config.spacing) / (one + config.spacing)).rounded())
                    if drawn > rows { more += 1; if examples.count < 3 { examples.append(Self.lines[n]) } } else if drawn < rows { fewer += 1 }
                }
                text += "\(config.name) slack \(Int(slack)): \(seen) lines, \(more) drawn with more rows than room, \(fewer) with fewer. \(examples)\n"
            }
        }
        if let path = ProcessInfo.processInfo.environment["PLAYER_REPORT"] {
            try? text.write(to: URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("words.txt"), atomically: true, encoding: .utf8)
        }
        note = "done"
    }
}
