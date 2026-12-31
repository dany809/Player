//
//  PlayerFeatureTests.swift
//  YatteeTests
//
//  Backup, sound, the play log with its recap and mixes, and the widgets.
//

import AVFoundation
import Foundation
import Testing
@testable import Yattee

private func song(_ id: String, _ title: String = "Song", by artist: String = "Artist", length: Double = 200) -> PlayerBackup.Song {
    .init(id: id, title: title, artist: artist, artistID: "UC" + artist, length: length, cover: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg", added: nil)
}

private func play(_ id: String, _ date: Date, by artist: String = "Artist", heard: Double = 180) -> PlayerPlay {
    PlayerPlay(song(id, "Title " + id, by: artist).video, date: date, heard: heard)
}

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func day(_ day: Int, _ month: Int = 12, hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

// MARK: - Backup

@Suite("Backup code")
struct BackupCodeTests {
    @Test("A new code has twelve signs that can't be mixed up, and never comes twice")
    func newCodes() {
        let codes = (0..<200).map { _ in PlayerBackupCode() }
        #expect(codes.allSatisfy { $0.signs.count == 12 && $0.signs.allSatisfy { !"IO01".contains($0) } })
        #expect(Set(codes.map(\.signs)).count == 200)
    }

    @Test("Reads what people type", arguments: ["ABCD-EFGH-JKLM", "abcdefghjklm", " ABCD EFGH\nJKLM "])
    func typed(_ text: String) {
        #expect(PlayerBackupCode(text)?.signs == "ABCDEFGHJKLM")
        #expect(PlayerBackupCode(text)?.shown == "ABCD-EFGH-JKLM")
    }

    @Test("Refuses what isn't a code", arguments: ["", "ABCD-EFGH", "ABCD-EFGH-JKLMN", "ABCD-EFGH-JK!M", "ABCD-EFGH-JKL0"])
    func refused(_ text: String) {
        #expect(PlayerBackupCode(text) == nil)
    }

    @Test("Only the right code opens a backup")
    func lock() async throws {
        let data = Data((0..<5000).map { UInt8($0 % 251) })
        let keys = try await PlayerBackupCode("ABCDEFGHJKLM")!.keys(), other = try await PlayerBackupCode("ABCDEFGHJKLN")!.keys()
        let locked = try PlayerBackupCode.lock(data, with: keys)
        #expect(locked != data)
        #expect(try PlayerBackupCode.unlock(locked, with: keys) == data)
        #expect(throws: (any Error).self) { try PlayerBackupCode.unlock(locked, with: other) }
        #expect(keys.place != other.place && keys.token != other.token)
        // The server learns the place and the token. Neither holds the code.
        #expect(keys.place.count == 32 && keys.token.count == 64)
        #expect(!keys.place.uppercased().contains("ABCDEFGHJKLM"))
        let again = try await PlayerBackupCode("abcd-efgh-jklm")!.keys()
        #expect(again.place == keys.place && again.token == keys.token)
    }

    @Test("The server is only asked over a safe connection")
    func address() {
        #expect(PlayerBackupServer.address("https://player-backup.example.workers.dev\n")?.host() == "player-backup.example.workers.dev")
        #expect(PlayerBackupServer.address("http://player-backup.example.workers.dev") == nil)
        #expect(PlayerBackupServer.address("") == nil)
        #expect(PlayerBackupServer.address("nonsense") == nil)
    }
}

@Suite("Backup")
@MainActor
struct BackupTests {
    @Test("A file comes back as it was")
    func file() throws {
        var backup = PlayerBackup()
        backup.favorites = [song("a", "ירח מלא", by: "נועה לב"), song("b")]
        backup.playlists = [.init(title: "Late drives", about: "For the road", songs: [song("b"), song("c")])]
        backup.settings.haptics = false
        backup.settings.sound = PlayerSoundChoices()
        let read = try PlayerBackup.read(try backup.data(readable: true))
        #expect(read.favorites == backup.favorites)
        #expect(read.playlists.first?.songs == backup.playlists.first?.songs)
        #expect(read.settings.haptics == false)
        #expect(read.summary == "2 favorites and 1 playlist")
    }

    @Test("Other files are refused", arguments: ["{}", "[1, 2]", "hello", #"{"app":"Other","version":1}"#])
    func strange(_ text: String) {
        #expect(throws: (any Error).self) { try PlayerBackup.read(Data(text.utf8)) }
    }

    @Test("Putting one back adds what is missing and takes nothing away")
    func putBack() throws {
        let library = try DataManager(inMemory: true)
        library.addBookmark(for: song("own").video)
        library.addBookmark(for: song("both").video)
        let list = library.createPlaylist(title: "Late drives")
        library.addToPlaylist(song("x").video, playlist: list)
        let environment = AppEnvironment(dataManager: library)

        var backup = PlayerBackup()
        backup.favorites = [song("both"), song("new1"), song("new2")]
        backup.playlists = [.init(title: "Late drives", songs: [song("x"), song("y")]), .init(title: "Focus", songs: [song("z")])]
        let added = environment.putBack(backup)

        #expect(added.favorites == 2 && added.playlists == 1)
        #expect(Set(library.bookmarks(limit: 100).map(\.videoID)) == ["own", "both", "new1", "new2"])
        #expect(library.playlists().count == 2)
        #expect(library.playlists().first { $0.title == "Late drives" }?.sortedItems.map(\.videoID) == ["x", "y"])

        // The same one again changes nothing
        let again = environment.putBack(backup)
        #expect(again.favorites == 0 && again.playlists == 0)
        #expect(library.bookmarks(limit: 100).count == 4)

        // And what is made from here has all of it
        let made = environment.makeBackup()
        #expect(made.favorites.count == 4 && made.playlists.count == 2)
    }

    @Test("No key and no history go into a backup")
    func nothingPrivate() throws {
        let library = try DataManager(inMemory: true)
        library.addBookmark(for: song("a").video)
        library.updateWatchProgressLocal(for: song("secretly-played").video, seconds: 100, duration: 200)
        library.addSearchQuery("a private search")
        let text = String(decoding: try AppEnvironment(dataManager: library).makeBackup().data(readable: true), as: UTF8.self)
        #expect(!text.contains("secretly-played") && !text.contains("a private search"))
        #expect(!text.lowercased().contains("apikey") && !text.lowercased().contains("api-key") && !text.lowercased().contains("password"))
    }
}

// MARK: - Sound

@Suite("Sound")
struct SoundTests {
    @Test("The equalizer is left out while it is off or flat")
    func flat() {
        var choices = PlayerSoundChoices()
        #expect(PlayerSound.filter(choices).isEmpty)
        choices.equalizer = true
        #expect(PlayerSound.filter(choices).isEmpty)
        choices.bands[0] = 6
        choices.equalizer = false
        #expect(PlayerSound.filter(choices).isEmpty)
    }

    @Test("What is raised is made quieter as a whole, so that it doesn't distort")
    func raised() {
        var choices = PlayerSoundChoices()
        choices.equalizer = true
        choices.bands[1] = 5
        choices.bands[9] = -3.5
        #expect(PlayerSound.filter(choices) == "lavfi=[volume=-5.0dB,equalizer=f=64:t=o:w=1:g=5.0,equalizer=f=16000:t=o:w=1:g=-3.5]")
    }

    @Test("Two songs that cross are as loud together as each was alone", arguments: [0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0])
    func crossing(part: Double) {
        let leaves = MPVClient.fadeLevel(from: 1, to: 0, part: part), comes = MPVClient.fadeLevel(from: 0, to: 1, part: part)
        #expect(abs(leaves * leaves + comes * comes - 1) < 0.001)
        #expect(MPVClient.fadeLevel(from: 0.4, to: 1, part: 0) == 0.4)
        #expect(MPVClient.fadeLevel(from: 1, to: 0, part: 1.5) < 0.001)
    }

    @Test("Every preset has a band for each frequency")
    func presets() {
        #expect(PlayerSound.presets.allSatisfy { $0.bands.count == PlayerSound.frequencies.count })
        #expect(Set(PlayerSound.presets.map(\.id)).count == PlayerSound.presets.count)
    }

    @Test("Loud songs are turned down, quiet ones up only a little")
    func loudness() {
        #expect(PlayerSound.gain(forLoudness: 6) == -6)
        #expect(PlayerSound.gain(forLoudness: -10) == 3)
        #expect(PlayerSound.gain(forLoudness: 40) == -15)
        #expect(PlayerSound.gain(forLoudness: nil) == 0)
    }

    @Test("Songs cross unless somebody doesn't want it")
    func crossfadeIsOn() throws {
        #expect(PlayerSoundChoices().crossfade == 5)
        let off = try JSONDecoder().decode(PlayerSoundChoices.self, from: Data(#"{"crossfade": 0}"#.utf8))
        #expect(off.crossfade == 0)
    }

    @Test("Choices of another version are read as far as they go")
    func oldChoices() throws {
        let read = try JSONDecoder().decode(PlayerSoundChoices.self, from: Data(#"{"crossfade": 40, "bands": [1, 2]}"#.utf8))
        #expect(read.crossfade == 12)
        #expect(read.bands == PlayerSoundChoices().bands)
        #expect(read.fades)
    }
}

// MARK: - Recap

@Suite("Monthly recap")
struct RecapTests {
    private var plays: [PlayerPlay] {
        [play("old", day(20, 11), by: "Before")]
            + [play("a", day(1), by: "Nova"), play("a", day(2), by: "Nova"), play("a", day(2, hour: 22), by: "Nova - Topic", heard: 240)]
            + [play("b", day(3), by: "Halden"), play("old", day(4), by: "Before"), play("c", day(5), by: "Nova", heard: 60)]
    }

    @Test("Counts one month and nothing else")
    func month() throws {
        let recap = try #require(PlayerRecap(of: day(15), in: plays, calendar))
        #expect(recap.month == calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        #expect(recap.plays == 6)
        #expect(recap.minutes == 17)
        #expect(recap.songs.map(\.id) == ["a", "b", "old", "c"])
        #expect(recap.songs.first?.plays == 3)
        #expect(recap.days == 5)
    }

    @Test("An artist with two channels is one artist")
    func artists() throws {
        let recap = try #require(PlayerRecap(of: day(15), in: plays, calendar))
        #expect(recap.artists.map(\.name) == ["Nova", "Before", "Halden"] || recap.artists.map(\.name) == ["Nova", "Halden", "Before"])
        #expect(recap.artists.first?.plays == 4)
        #expect(recap.artists.first?.minutes == 11)
    }

    @Test("Knows what was new, the hour and the biggest day")
    func facts() throws {
        let recap = try #require(PlayerRecap(of: day(15), in: plays, calendar))
        #expect(recap.discoveries == 3)
        #expect(recap.hour == 12)
        #expect(recap.bestDay == calendar.startOfDay(for: day(2)))
        #expect(recap.bestDayMinutes == 7)
        #expect(try #require(PlayerRecap(of: day(15), in: Array(plays.dropFirst()), calendar)).discoveries == nil)
    }

    @Test("A month with hardly any music has no recap")
    func quiet() {
        #expect(PlayerRecap(of: day(20, 11), in: plays, calendar) == nil)
        #expect(PlayerRecap(of: day(20, 10), in: plays, calendar) == nil)
        #expect(PlayerRecap.months(in: plays, calendar) == [calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!])
        #expect(PlayerRecap.months(in: [], calendar).isEmpty)
    }
}

// MARK: - Mixes

@Suite("Mixes")
struct MixTests {
    private let now = day(30)

    @Test("On Repeat has what was played more than once lately, the most first")
    func onRepeat() {
        let plays = [play("old", day(1, 10)), play("old", day(2, 10)), play("once", day(28))]
            + [play("two", day(20)), play("two", day(21))] + [play("three", day(10)), play("three", day(11)), play("three", day(12))]
        #expect(PlayerMixMaker.onRepeat(plays, now: now).map(\.id) == ["three", "two"])
    }

    @Test("Back Again has what was loved and then not played for a month, in another order every day")
    func rediscover() {
        let plays = (0..<12).flatMap { [play("loved\($0)", day(1, 9)), play("loved\($0)", day(5, 9))] }
            + [play("still", day(1, 9)), play("still", day(2, 9)), play("still", day(29)), play("once", day(1, 9))]
        let favorites = [play("saved", day(1, 8)), play("saved lately", day(28)), play("still", day(1, 8))]
        let today = PlayerMixMaker.rediscover(plays, favorites: favorites, now: now).map(\.id)
        #expect(Set(today) == Set((0..<12).map { "loved\($0)" } + ["saved"]))
        #expect(today == PlayerMixMaker.rediscover(plays, favorites: favorites, now: now.addingTimeInterval(3600)).map(\.id))
        #expect(today != PlayerMixMaker.rediscover(plays, favorites: favorites, now: now.addingTimeInterval(86400)).map(\.id))
    }

    @Test("Artists need a few plays, and channels of one artist count together")
    func artists() {
        let plays = [play("a", day(20), by: "Nova"), play("b", day(21), by: "Nova - Topic"), play("b", day(22), by: "Nova")]
            + [play("c", day(20), by: "Halden"), play("d", day(21), by: "Halden")]
        let found = PlayerMixMaker.artists(plays, now: now)
        #expect(found.map(\.name) == ["Nova"])
        #expect(found.first?.seed.id == "b")
    }
}

// MARK: - Widgets

@Suite("Widgets")
struct WidgetTests {
    @Test("A song's link plays that song")
    func link() throws {
        let link = try #require(PlayerWidgetSong(id: "dQw4w9WgXcQ", title: "A & B", artist: "C").link)
        #expect(link.scheme == "player-music")
        #expect(URLRouter().route(URLRouter.ownScheme(link)) == .video(.global("dQw4w9WgXcQ")))
    }

    @Test("The shelf comes back as it was")
    func shelf() throws {
        var shelf = PlayerWidgetShelf()
        shelf.song = PlayerWidgetSong(id: "a", title: "Title", artist: "Artist", cover: Data([1, 2, 3]), tone: [0.1, 0.2, 0.3])
        shelf.isPlaying = true
        shelf.recent = [PlayerWidgetSong(id: "b", title: "Other", artist: "Artist")]
        shelf.date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(PlayerWidgetShelf(shelf.data) == shelf)
    }

    @Test("The app hands the shelf over when nothing is shared", .timeLimit(.minutes(1)))
    func handedOver() async throws {
        // As much as eight covers
        let data = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        PlayerWidgetCounter.offer(data)
        var got: Data?
        for _ in 0..<20 where got == nil {
            got = await PlayerWidgetCounter.ask()
            if got == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        #expect(got == data)
        // And the newest one next
        PlayerWidgetCounter.offer(Data([1, 2, 3]))
        var next: Data?
        for _ in 0..<20 where next?.count != 3 {
            try await Task.sleep(for: .milliseconds(100))
            next = await PlayerWidgetCounter.ask()
        }
        #expect(next == Data([1, 2, 3]))
    }
}

// MARK: - The engine

/// Plays tones through the real engine into a file, and measures what came out.
@Suite("Sound engine", .serialized, .timeLimit(.minutes(3)))
struct SoundEngineTests {
    private static let pitches = [64.0, 1000, 8000]

    @Test("The song comes out as it is")
    func plain() async throws {
        let levels = try await Self.levels { _ in }
        #expect(levels.allSatisfy { abs($0) < 0.5 }, "\(levels)")
    }

    @Test("The equalizer raises and lowers what it says")
    func equalizer() async throws {
        var choices = PlayerSoundChoices()
        choices.equalizer = true
        choices.bands[1] = 6
        choices.bands[8] = -6
        let filter = PlayerSound.filter(choices)
        let levels = try await Self.levels { $0.setProperty("af", filter) }
        // All of it 6 dB down, so that the raised bass has room
        #expect(abs(levels[0]) < 1 && abs(levels[1] + 6) < 1 && abs(levels[2] + 12) < 1.5, "\(levels)")
    }

    @Test("Every preset is one that the engine takes", arguments: PlayerSound.presets.dropFirst().map(\.id))
    func presets(_ id: String) async throws {
        var choices = PlayerSoundChoices()
        choices.equalizer = true
        choices.bands = try #require(PlayerSound.presets.first { $0.id == id }).bands
        let filter = PlayerSound.filter(choices), loudest = choices.bands.max() ?? 0
        let levels = try await Self.levels { $0.setProperty("af", filter) }
        let expected = [1, 5, 8].map { choices.bands[$0] - max(0, loudest) }
        // Neighbors add a little to each other
        #expect(zip(levels, expected).allSatisfy { abs($0 - $1) < 3.5 }, "\(levels) for \(expected)")
    }

    @Test("Loudness turns the whole song up or down")
    func loudness() async throws {
        let levels = try await Self.levels { $0.setProperty("volume-gain", PlayerSound.gain(forLoudness: 6)) }
        #expect(levels.allSatisfy { abs($0 + 6) < 0.5 }, "\(levels)")
    }

    @Test("A fade at a quarter sounds like a quarter")
    func fade() async throws {
        let levels = try await Self.levels { $0.setVolume(100, fade: 0.25, muted: false) }
        #expect(levels.allSatisfy { abs($0 + 12) < 0.7 }, "\(levels)")
    }

    /// In decibels, how much louder each pitch comes out than it went in.
    private static func levels(_ prepare: (MPVClient) -> Void) async throws -> [Double] {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "in.wav"), result = folder.appending(path: "out.wav")
        try write(to: source)
        let engine = MPVClient()
        try engine.initialize()
        engine.setProperty("ao-pcm-file", result.path)
        engine.setProperty("ao", "pcm")
        prepare(engine)
        try engine.loadFile(source)
        engine.play()
        var isOver = false
        let latest = Date().addingTimeInterval(20)
        while !isOver, Date() < latest {
            try await Task.sleep(for: .milliseconds(100))
            isOver = await engine.getFlagAsync("eof-reached") == true
        }
        #expect(isOver, "The engine didn't get to the end")
        // Closes the file
        engine.destroy()
        try await Task.sleep(for: .milliseconds(300))
        let before = try measure(source), after = try measure(result)
        return zip(after, before).map { 20 * log10($0 / $1) }
    }

    private static func write(to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100 * 4)!
        buffer.frameLength = buffer.frameCapacity
        for index in 0..<Int(buffer.frameLength) {
            let time = Double(index) / 44_100
            let sample = pitches.reduce(0) { $0 + 0.08 * sin(2 * .pi * $1 * time) }
            for channel in 0..<2 { buffer.floatChannelData![channel][index] = Float(sample) }
        }
        try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16
        ]).write(from: buffer)
    }

    /// How loud each pitch is in the two seconds in the middle.
    private static func measure(_ url: URL) throws -> [Double] {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = try #require(buffer.floatChannelData)[0], first = Int(rate), count = Int(rate) * 2
        try #require(Int(buffer.frameLength) > first + count)
        return pitches.map { pitch in
            var (real, imaginary) = (0.0, 0.0)
            for index in 0..<count {
                let angle = 2 * .pi * pitch * Double(index) / rate, sample = Double(samples[first + index])
                real += sample * cos(angle)
                imaginary += sample * sin(angle)
            }
            return 2 * (real * real + imaginary * imaginary).squareRoot() / Double(count)
        }
    }
}

// MARK: - Playlists

@Suite("Order of a playlist")
@MainActor
struct PlaylistOrderTests {
    @Test("A song can be moved", arguments: [(0, 2, ["b", "c", "a", "d"]), (3, 0, ["d", "a", "b", "c"]), (1, 1, ["a", "b", "c", "d"])])
    func move(_ from: Int, _ to: Int, _ expected: [String]) throws {
        let library = try DataManager(inMemory: true)
        let list = library.createPlaylist(title: "Order")
        for id in ["a", "b", "c", "d"] { library.addToPlaylist(song(id).video, playlist: list) }
        library.moveInPlaylist(list, from: from, to: to)
        #expect(library.playlist(forID: list.id)?.sortedItems.map(\.videoID) == expected)
    }
}

// MARK: - The song on the Lock Screen

@Suite("Signature")
struct SignatureTests {
    @Test("The team is not part of the app's ID")
    func team() {
        #expect(PlayerIdentity.withoutTeam("ABCDE12345.stream.yattee.app") == "stream.yattee.app")
        #expect(PlayerIdentity.withoutTeam("ABCDE12345.*") == "*")
        #expect(PlayerIdentity.withoutTeam("nothing") == "nothing")
    }
}
