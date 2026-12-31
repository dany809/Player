//
//  PlayerLyrics.swift
//  Player
//
//  Lyrics: loading, the line shown on Now Playing, and the full screen.
//  Words come from LRCLIB (lrclib.net) and Lastwave Lyrics (clashgram.org), two
//  free databases. Only the song title, artist and length are sent.
//

import SwiftUI
import UIKit

// MARK: - Loading

enum PlayerLyricsSource: String, Codable, Sendable {
    case lrclib, lastwave

    var name: String { self == .lrclib ? "LRCLIB" : "Lastwave Lyrics" }
    var page: URL { URL(string: self == .lrclib ? "https://lrclib.net" : "https://clashgram.org")! }
}

/// The lyrics of one song, with what is needed to credit and keep them.
struct PlayerFoundLyrics: Equatable, Codable, Sendable {
    var lyrics: PlayerLyrics
    var source: PlayerLyricsSource
    /// The song length they were matched to.
    var duration: Double
    var date = Date()

    /// Databases get better, so lyrics are asked for again after a while.
    var isFresh: Bool { date.timeIntervalSinceNow > -14 * 86400 }
}

enum PlayerLyricsService {
    private struct RequestFailed: Error {}
    private static let lrclib = "https://lrclib.net/api/"
    private static let lastwave = "https://clashgram.org/v1/"
    /// Lastwave Lyrics asks apps to wait when it is busy.
    @MainActor private static var lastwaveRestsUntil = Date.distantPast

    @concurrent static func fetch(title: String, channel: String, duration: Double) async throws -> PlayerLyrics {
        let names = Array(PlayerLyricsMatcher.names(title: title, channel: channel).prefix(3))
        guard let first = names.first else { return .missing }
        let variant = PlayerLyricsMatcher.isVariant(title)

        // An exact lookup first: it is quicker and lighter for the server.
        var fallback: PlayerLyrics?
        if duration > 0, let exact: PlayerLyricsRecord = try await get(lrclib + "get", [
            "track_name": first.song, "artist_name": first.artist, "duration": String(Int(duration.rounded()))
        ]) {
            let found = PlayerLyricsMatcher.best(in: [exact], for: names, duration: duration, isVariant: variant)
            if case .synced = found { return found ?? .missing }
            fallback = found
        }
        for name in names {
            for artist in PlayerLyricsMatcher.searchArtists(name.artist) {
                let records: [PlayerLyricsRecord] = try await get(lrclib + "search", [
                    "track_name": PlayerLyricsMatcher.searchTitle(name.song), "artist_name": artist
                ]) ?? []
                if let found = PlayerLyricsMatcher.best(in: records, for: names, duration: duration, isVariant: variant) { return found }
            }
        }
        return fallback ?? .missing
    }

    /// The song from Lastwave Lyrics, which often knows when each word is sung.
    /// Nil when it doesn't have this recording.
    @concurrent static func timedLines(title: String, channel: String, duration: Double) async -> (lines: [PlayerLyricLine], hasWords: Bool)? {
        guard duration > 0, await lastwaveRestsUntil < Date() else { return nil }
        let names = Array(PlayerLyricsMatcher.names(title: title, channel: channel).prefix(2))
        for (name, artist) in names.flatMap({ name in PlayerLyricsMatcher.searchArtists(name.artist).map { (name.song, $0) } }).prefix(3) {
            guard let song: PlayerTimedSong = try? await get(lastwave + "lyrics", [
                "title": name, "artist": artist, "duration": String(Int(duration.rounded()))
            ]) else { continue }
            if let lines = PlayerLyricsMatcher.lines(in: song, for: names, duration: duration, isVariant: PlayerLyricsMatcher.isVariant(title)) {
                return (lines, PlayerLyricsMatcher.hasTimedWords(song))
            }
        }
        return nil
    }

    /// Nil means the server has no such song.
    private static func get<T: Decodable>(_ address: String, _ query: [String: String]) async throws -> T? {
        var components = URLComponents(string: address)
        components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, which servers read as a space.
        let encoded = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encoded
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        // Both databases ask apps to say who they are.
        request.setValue("Player/5.0 (https://github.com/dany809/Player)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let answer = response as? HTTPURLResponse
        switch answer?.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 404: return nil
        case 429 where address.hasPrefix(lastwave):
            let wait = Double(answer?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
            await MainActor.run { lastwaveRestsUntil = Date().addingTimeInterval(min(3600, max(5, wait))) }
            throw RequestFailed()
        default: throw RequestFailed()
        }
    }
}

/// Lyrics of songs that were played before. They open at once, also offline.
enum PlayerLyricsShelf {
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Lyrics", isDirectory: true)

    private static func file(_ id: String) -> URL? {
        let isPlain = !id.isEmpty && id.count <= 64 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        return isPlain ? folder.appendingPathComponent(id + ".json") : nil
    }

    @concurrent static func read(_ id: String) async -> PlayerFoundLyrics? {
        guard let file = file(id), let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(PlayerFoundLyrics.self, from: data)
    }

    @concurrent static func save(_ found: PlayerFoundLyrics, for id: String) async {
        guard let file = file(id), let data = try? JSONEncoder().encode(found) else { return }
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        // Room for about 600 songs. The ones saved first make place.
        guard let all = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]), all.count > 600 else { return }
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        for old in all.map({ ($0, date($0)) }).sorted(by: { $0.1 < $1.1 }).prefix(all.count - 500) { try? manager.removeItem(at: old.0) }
    }
}

/// Lyrics of the current song, shared by Now Playing and the lyrics screen.
@MainActor @Observable
final class PlayerLyricsStore {
    static let shared = PlayerLyricsStore()

    enum Status: Equatable {
        case loading
        case loaded(PlayerLyrics)
        case failed
    }

    private(set) var videoID: String?
    private(set) var status: Status = .loading
    /// Whom to credit for the lyrics on screen.
    private(set) var source = PlayerLyricsSource.lrclib
    @ObservationIgnored private var cache: [String: PlayerFoundLyrics] = [:]
    /// Both screens may ask for the same song at the same time.
    @ObservationIgnored private var asking: [String: Task<PlayerFoundLyrics?, Never>] = [:]

    func status(for video: Video) -> Status {
        videoID == video.id.videoID ? status : .loading
    }

    /// Shows lyrics that are here already. Returns whether there are any.
    func showKnown(_ video: Video) async -> Bool {
        let id = video.id.videoID
        if cache[id] == nil, let saved = await PlayerLyricsShelf.read(id) { cache[id] = saved }
        guard !Task.isCancelled, let known = cache[id] else { return false }
        videoID = id
        show(known, for: id)
        return true
    }

    func load(_ video: Video, duration: Double) async {
        let id = video.id.videoID
        let isShown = await showKnown(video)
        guard !Task.isCancelled else { return }
        if isShown, let known = cache[id], known.isFresh, duration <= 0 || abs(known.duration - duration) <= 2 { return }
        if !isShown {
            videoID = id
            status = .loading
        }
        if let found = await ask(video, duration: duration).value {
            show(found, for: id)
        } else if !isShown, videoID == id, !Task.isCancelled {
            status = .failed
        }
    }

    /// Gets the lyrics of a song that plays next, so that they are there when it starts.
    func prepare(_ video: Video) async {
        let id = video.id.videoID
        guard video.duration > 0, !video.isLive, !video.isFromLocalFolder, cache[id] == nil else { return }
        if let saved = await PlayerLyricsShelf.read(id), saved.isFresh {
            cache[id] = saved
        } else if !Task.isCancelled {
            _ = await ask(video, duration: video.duration).value
        }
    }

    private func show(_ found: PlayerFoundLyrics, for id: String) {
        guard videoID == id else { return }
        source = found.source
        if status != .loaded(found.lyrics) { status = .loaded(found.lyrics) }
    }

    private func ask(_ video: Video, duration: Double) -> Task<PlayerFoundLyrics?, Never> {
        let id = video.id.videoID
        if let task = asking[id] { return task }
        let task = Task { [weak self] () -> PlayerFoundLyrics? in
            defer { self?.asking[id] = nil }
            let found = try? await self?.find(video, duration: duration)
            // Without a real length the timing was never checked, so ask again next time.
            if let self, let found, duration > 0 {
                if self.cache.count > 100 { self.cache.removeAll() }
                self.cache[id] = found
                if found.lyrics != .missing { await PlayerLyricsShelf.save(found, for: id) }
            }
            return found
        }
        asking[id] = task
        return task
    }

    private struct NoAnswer: Error {}

    /// An answer that may still be on its way.
    @MainActor private final class Answer<Value> {
        var value: Value?
        var isHere = false
    }

    /// Asks for the song as it is called here, and then by its artist's other name.
    private func find(_ video: Video, duration: Double) async throws -> PlayerFoundLyrics {
        let known = try await find(video, title: video.title, channel: video.author.name, duration: duration)
        switch known.lyrics {
        case .synced, .instrumental: return known
        case .plain, .missing: break
        }
        // The databases can know "עדן חסון" as "Eden Hason", or the other way round.
        guard let song = PlayerLyricsMatcher.names(title: video.title, channel: video.author.name).first?.song,
              PlayerLyricsMatcher.isVariant(song) == PlayerLyricsMatcher.isVariant(video.title),
              let artist = await PlayerMusic.otherName(ofArtistOf: video),
              let found = try? await find(video, title: song, channel: artist, duration: duration) else { return known }
        if case .synced = found.lyrics { return found }
        return known.lyrics == .missing ? found : known
    }

    /// Asks both databases at once.
    private func find(_ video: Video, title: String, channel: String, duration: Double) async throws -> PlayerFoundLyrics {
        let lines = Answer<PlayerLyrics>()
        let timed = Answer<(lines: [PlayerLyricLine], hasWords: Bool)>()
        Task {
            lines.value = try? await PlayerLyricsService.fetch(title: title, channel: channel, duration: duration)
            lines.isHere = true
        }
        Task {
            timed.value = await PlayerLyricsService.timedLines(title: title, channel: channel, duration: duration)
            timed.isHere = true
        }

        /// What the answers so far add up to. Real word times win, as long as both agree on the song.
        func best() -> PlayerFoundLyrics? {
            func found(_ lyrics: PlayerLyrics, _ source: PlayerLyricsSource) -> PlayerFoundLyrics {
                PlayerFoundLyrics(lyrics: lyrics, source: source, duration: duration)
            }
            guard let known = lines.value else { return timed.value.map { found(.synced($0.lines), .lastwave) } }
            guard let better = timed.value, PlayerLyricsMatcher.agrees(better.lines, with: known) else { return found(known, .lrclib) }
            if case .synced = known, !better.hasWords { return found(known, .lrclib) }
            return found(.synced(better.lines), .lastwave)
        }

        var firstAnswer: Date?
        var isShown = false
        while !lines.isHere || !timed.isHere {
            try? await Task.sleep(for: .milliseconds(40))
            guard !isShown, lines.value != nil || timed.value != nil else { continue }
            let since = firstAnswer ?? Date()
            firstAnswer = since
            // One slow database doesn't hold up the lyrics of the other. LRCLIB's
            // show almost at once, Lastwave's get a little longer to be confirmed.
            guard Date().timeIntervalSince(since) > (lines.value != nil ? 0.5 : 2.5),
                  let early = best(), early.lyrics != .missing else { continue }
            isShown = true
            show(early, for: video.id.videoID)
        }
        guard let result = best() else { throw NoAnswer() }
        return result
    }
}

private extension View {
    /// Loads lyrics once the player knows how long the song is.
    func loadsLyrics(for player: PlayerService, attempt: Int = 0) -> some View {
        let state = player.state
        let length = state.duration.isFinite && state.duration > 0 ? state.duration : 0
        return task(id: "\(state.currentVideo?.id.videoID ?? "")|\(Int(length.rounded()))|\(attempt)") {
            guard let video = state.currentVideo else { return }
            let store = PlayerLyricsStore.shared
            if length == 0 {
                // Lyrics that are here already can't be in the way. Otherwise playback
                // comes first, and the listed length has to do after a while.
                if await store.showKnown(video) { return }
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
            }
            await store.load(video, duration: length > 0 ? length : video.duration)
            // Then the next song's, once this one is well on its way.
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let next = state.queue.first?.video else { return }
            await store.prepare(next)
        }
    }
}

/// Follows the clock and reports line changes, so only this redraws with time.
private struct PlayerLyricClock: View {
    let state: PlayerState
    let lines: [PlayerLyricLine]
    @Binding var active: Int?

    var body: some View {
        let now = PlayerLyricsMatcher.activeLine(in: lines, at: state.currentTime)
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: now, initial: true) { _, line in active = line }
            .accessibilityHidden(true)
    }
}

// MARK: - Now Playing strip

/// A button that is only a place to tap. What it belongs to shows the press.
private struct PlayerPressReporter: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, pressed in isPressed = pressed }
    }
}

/// The line being sung, under the controls. Tap or swipe up for the full screen.
struct PlayerLyricStrip: View {
    let player: PlayerService
    let video: Video
    let open: () -> Void
    @State private var store = PlayerLyricsStore.shared
    /// The line on show, -1 before the first one. Nil until the clock has said it.
    @State private var active: Int?
    @State private var jumps = 0
    @State private var isPressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .frame(maxWidth: .infinity, minHeight: hasWords ? 58 : 22, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Color.primary.opacity(0.09), in: shape)
            .clipShape(shape)
            .playerEdge(shape, strength: 0.6)
            .scaleEffect(isPressed ? 0.98 : 1)
            .opacity(isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isPressed)
            // The words draw past the card while they move. Only the card itself
            // may take taps, or it would take those of the buttons above it.
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay {
                Button(action: open) { shape.fill(.clear).contentShape(shape) }
                    .buttonStyle(PlayerPressReporter(isPressed: $isPressed))
                    .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                        if value.translation.height < -40, abs(value.translation.width) < 60 { open() }
                    })
                    .accessibilityLabel("Lyrics")
                    .accessibilityValue(spokenLine)
                    .accessibilityHint("Opens the lyrics")
            }
            .onChange(of: video.id.videoID) { active = nil }
            .loadsLyrics(for: player)
    }

    /// The line being sung, for VoiceOver.
    private var spokenLine: String {
        guard case .loaded(.synced(let lines)) = store.status(for: video), let active, lines.indices.contains(active),
              !lines[active].isBreak else { return "" }
        return lines[active].text
    }

    private var hasWords: Bool {
        switch store.status(for: video) {
        case .loaded(.synced), .loaded(.plain): true
        default: false
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.status(for: video) {
        case .loading:
            quiet("Finding lyrics…")
        case .failed:
            quiet("Couldn’t load lyrics. Tap to try again.")
        case .loaded(.missing):
            quiet("No lyrics for this song yet")
        case .loaded(.instrumental):
            quiet("This one is instrumental")
        case .loaded(.plain(let text)):
            Text(text.split(separator: "\n").prefix(2).joined(separator: "\n"))
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        case .loaded(.synced(let lines)):
            let now = active ?? PlayerLyricsMatcher.activeLine(in: lines, at: player.state.untrackedCurrentTime) ?? -1
            PlayerRollingLines(lines: lines, state: player.state, index: now)
                .id(jumps)
                .transition(.playerSwap)
                .padding(.top, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { PlayerLyricClock(state: player.state, lines: lines, active: following) }
                .environment(\.layoutDirection, PlayerLyricsMatcher.isRightToLeft(lines) ? .rightToLeft : .leftToRight)
        }
    }

    /// From one line to the next the words roll. Anywhere else they are swapped.
    private var following: Binding<Int?> {
        Binding { active } set: { line in
            let line = line ?? -1
            if let active, line != active, line != active + 1 { jumps += 1 }
            active = line
        }
    }

    private func quiet(_ text: LocalizedStringKey) -> some View {
        Label(text, icon: "quote.bubble")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Over a video

/// The line being sung, over a video that fills the screen. Only lyrics that are timed for
/// this very upload show, and a button beside the queue turns them off.
struct PlayerVideoLyrics: View {
    let player: PlayerService
    let video: Video
    /// The buttons show and need the room below.
    let isRaised: Bool
    @State private var store = PlayerLyricsStore.shared
    @State private var active: Int?
    @AppStorage(Self.key) private var isOn = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let key = "player.lyricsOnVideo"

    static func hasLines(_ video: Video?) -> Bool {
        if let video, case .loaded(.synced) = PlayerLyricsStore.shared.status(for: video) { true } else { false }
    }

    private var lines: [PlayerLyricLine] {
        if case .loaded(.synced(let lines)) = store.status(for: video) { lines } else { [] }
    }

    var body: some View {
        let lines = self.lines
        ZStack(alignment: .bottom) {
            Color.clear
            if isOn, let active, lines.indices.contains(active), !lines[active].isBreak {
                PlayerKaraokeText(line: lines[active], state: player.state, isActive: true, dim: 0.5, dotSize: 0, slack: 1)
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.75), radius: 6, y: 1)
                    .shadow(color: .black.opacity(0.35), radius: 18)
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 24)
                    .id(active)
                    // One line is gone before the next one comes. Two at once can't be read.
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: reduceMotion ? 0 : 8)).animation(.easeOut(duration: 0.24).delay(0.1)),
                        removal: .opacity.animation(.easeIn(duration: 0.1))
                    ))
            }
        }
        .padding(.bottom, isRaised ? 92 : 30)
        .animation(.easeOut(duration: 0.28), value: active)
        .animation(.easeInOut(duration: 0.25), value: isRaised)
        .animation(.easeInOut(duration: 0.2), value: isOn)
        .environment(\.layoutDirection, PlayerLyricsMatcher.isRightToLeft(lines) ? .rightToLeft : .leftToRight)
        .background { if !lines.isEmpty { PlayerLyricClock(state: player.state, lines: lines, active: $active) } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: video.id.videoID) { active = nil }
        .loadsLyrics(for: player)
    }
}

/// The line being sung, and under it the one that follows. A line stays the same
/// view while it moves up and lights up, so its words are never seen twice.
private struct PlayerRollingLines: View {
    let lines: [PlayerLyricLine]
    let state: PlayerState
    /// -1 before the first line.
    let index: Int
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// One row of words. A waiting line shows no more than that.
    @ScaledMetric(relativeTo: .headline) private var row = 22.0

    private struct Row: Identifiable {
        let id: Int
        /// Nil for a break, where the mark takes the place of the words.
        let line: PlayerLyricLine?
        let isNow: Bool
    }

    private var rows: [Row] {
        func words(_ index: Int) -> PlayerLyricLine? {
            lines.indices.contains(index) && !lines[index].isBreak ? lines[index] : nil
        }
        let next = words(index + 1)
        return [Row(id: index, line: words(index), isNow: true)] + (next == nil ? [] : [Row(id: index + 1, line: next, isNow: false)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { row in
                content(row)
                    .transition(reduceMotion ? .playerSwap : .asymmetric(
                        // What takes the place of a line at once, like the mark of a break, waits until that has left.
                        insertion: row.isNow ? .opacity.animation(.easeOut(duration: 0.25).delay(0.2)) : .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.94), value: index)
    }

    @ViewBuilder
    private func content(_ item: Row) -> some View {
        if let line = item.line {
            PlayerKaraokeText(
                line: line, state: state, isActive: item.isNow, dim: item.isNow ? 0.4 : 0.55,
                glow: PlayerAccent(PlayerAmbience.shared.palette, .dark).glow, glowRadius: 8, dotSize: 7
            )
            .font(.headline)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            // The words break where they will when the line is sung, so that they don't jump then.
            .frame(height: item.isNow ? nil : row, alignment: .topLeading)
            .mask { Rectangle().padding(.horizontal, -60).padding(.vertical, item.isNow ? -60 : 0) }
            .scaleEffect(item.isNow ? 1 : 0.9, anchor: direction == .rightToLeft ? .topTrailing : .topLeading)
        } else {
            PlayerMark(isPlaying: state.playbackState == .playing, height: 20)
        }
    }
}

extension AnyTransition {
    /// One leaves before the other comes, for words that would be hard to read through each other.
    static var playerSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.24).delay(0.11)),
            removal: .opacity.animation(.easeIn(duration: 0.11))
        )
    }
}

// MARK: - Styles

/// How the full screen sets the words.
enum PlayerLyricStyle: String, CaseIterable {
    /// The whole song, scrolling.
    case lines
    /// One line at a time, under spotlights.
    case stage
    /// Ink on paper, like the booklet in a CD case.
    case booklet

    static let key = "player.lyricStyle"

    var name: String {
        switch self {
        case .lines: "Lines"
        case .stage: "Stage"
        case .booklet: "Booklet"
        }
    }

    var icon: String {
        switch self {
        case .lines: "text.alignleft"
        case .stage: "music.mic"
        case .booklet: "book"
        }
    }
}

/// Paper in a pale tone of the song's color.
private struct PlayerPaper: View {
    var body: some View {
        let main = PlayerAmbience.shared.palette.main
        ZStack {
            LinearGradient(
                colors: [main.color(luminance: 0.74, gray: 0.34), main.color(luminance: 0.62, gray: 0.30)],
                startPoint: .top, endPoint: .bottom
            )
            PlayerGrain(opacity: 0.9)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Full screen

struct PlayerLyricsView: View {
    let player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var typeScale = 1.0
    @AppStorage(PlayerLyricStyle.key) private var style = PlayerLyricStyle.lines
    @State private var store = PlayerLyricsStore.shared
    @State private var active: Int?
    @State private var isBrowsing = false
    @State private var browseEnd: Task<Void, Never>?
    @State private var attempt = 0
    @State private var showsStyles = false

    private var video: Video? { player.state.currentVideo }
    private var isPaper: Bool { style == .booklet }
    private var palette: PlayerPalette { PlayerAmbience.shared.palette }
    private var ink: Color { isPaper ? palette.main.color(luminance: 0.016) : .white }

    var body: some View {
        VStack(spacing: 0) {
            header
            if showsStyles { styles }
            words
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 4) {
                PlayerScrubber(player: player, isEnabled: PlayerTransport.canControl(player.state), tint: isPaper ? ink : nil)
                PlayerTransport(player: player, showsModes: false, paper: isPaper ? palette : nil)
                    .padding(.horizontal, 24)
            }
            .padding(.horizontal, 26)
            .padding(.top, 10)
            .padding(.bottom, PlayerLayout.hasHomeButton ? 16 : 4)
        }
        .foregroundStyle(ink)
        .background {
            Group {
                switch style {
                case .lines: PlayerNowPlayingBackdrop()
                case .stage: PlayerNowPlayingBackdrop(style: .stage)
                case .booklet: PlayerPaper()
                }
            }
            .id(style)
            .transition(.opacity)
            .ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.4), value: style)
        .environment(\.colorScheme, isPaper ? .light : .dark)
        .statusBarHidden()
        .loadsLyrics(for: player, attempt: attempt)
        .onDisappear { browseEnd?.cancel() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            PlayerArtwork(urls: video?.thumbnailURLsByQuality ?? [], cornerRadius: 9, usesLargePicture: true)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                PlayerName(video?.songTitle(using: appEnvironment?.deArrowBrandingProvider) ?? "").font(.headline).lineLimit(1)
                PlayerName(video?.songArtist ?? "").font(.subheadline).opacity(0.65).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showsStyles.toggle() }
            } label: {
                Image(icon: "textformat").roundButton()
            }
            .buttonStyle(PlayerPressStyle(scale: 0.88))
            .accessibilityLabel("Lyrics style")
            .accessibilityValue(style.name)
            Button { dismiss() } label: { Image(icon: "chevron.down").roundButton() }
                .buttonStyle(PlayerPressStyle(scale: 0.88))
                .accessibilityLabel("Close lyrics")
        }
        .padding(.horizontal, 26)
        .padding(.top, PlayerLayout.hasHomeButton ? 16 : 8)
        .padding(.bottom, 12)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height > 60 { dismiss() }
        })
    }

    /// The three looks. They step aside again once one is picked.
    private var styles: some View {
        HStack(spacing: 8) {
            ForEach(PlayerLyricStyle.allCases, id: \.self) { item in
                Button {
                    PlayerHaptics.tick()
                    style = item
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showsStyles = false }
                    }
                } label: {
                    Label(item.name, icon: item.icon)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ink.opacity(item == style ? 0.22 : 0.09), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PlayerPressStyle())
                .accessibilityAddTraits(item == style ? .isSelected : [])
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 10)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: Words

    @ViewBuilder
    private var words: some View {
        if let video {
            switch store.status(for: video) {
            case .loading:
                ProgressView().controlSize(.large).tint(ink)
            case .failed:
                notice("Couldn’t load lyrics", detail: "Check your connection, then try again.") { attempt += 1 }
            case .loaded(.missing):
                notice("No lyrics yet", detail: "Nobody has added words for this song.")
            case .loaded(.instrumental):
                notice("Instrumental", detail: "This song has no words.")
            case .loaded(.plain(let text)):
                plain(text)
            case .loaded(.synced(let lines)):
                Group {
                    if style == .stage { stage(lines) } else { scroll(lines) }
                }
                .background { PlayerLyricClock(state: player.state, lines: lines, active: $active) }
                .environment(\.layoutDirection, PlayerLyricsMatcher.isRightToLeft(lines) ? .rightToLeft : .leftToRight)
            }
        } else {
            notice("Nothing is playing", detail: "Play a song to see its lyrics.")
        }
    }

    private var lineFont: Font {
        isPaper ? .system(.title, design: .serif, weight: .semibold).italic() : .system(.title, weight: .bold)
    }

    private func notice(_ title: LocalizedStringKey, detail: LocalizedStringKey, retry: (() -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            Text(title).font(isPaper ? .system(.title, design: .serif, weight: .semibold).italic() : .playerDisplay(.title2))
            Text(detail).font(.body).opacity(0.65)
            if let retry {
                Button("Try again", action: retry)
                    .buttonStyle(PlayerPillStyle(isCompact: true))
                    .padding(.top, 12)
            }
        }
        .multilineTextAlignment(.center)
        .padding(32)
    }

    /// Where the words come from. Lastwave Lyrics asks for this wherever its lyrics are shown.
    private func credit(_ font: Font = .footnote) -> some View {
        Link(destination: store.source.page) {
            Text("Lyrics from \(store.source.name)")
                .font(font.weight(.semibold))
                .foregroundStyle(ink.opacity(0.5))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.97))
    }

    private func plain(_ text: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: text)
                    .font(isPaper ? .system(.title3, design: .serif, weight: .medium).italic() : .title2.weight(.semibold))
                    .lineSpacing(9)
                credit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26)
            .padding(.vertical, 28)
        }
        .scrollIndicators(.hidden)
        .mask { edgeFade }
        .environment(\.layoutDirection, PlayerLyricsMatcher.isRightToLeft(text) ? .rightToLeft : .leftToRight)
    }

    // MARK: Lines and booklet

    private func scroll(_ lines: [PlayerLyricLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Not a lazy one. That guesses how high the lines above are, and corrects itself while
                // the page follows the song. Now and then it never came to an end, and the app froze.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Button {
                            PlayerHaptics.tick()
                            isBrowsing = false
                            Task { await player.seek(to: line.time) }
                        } label: {
                            row(line, start: PlayerLyricsMatcher.isRightToLeft(lines) ? .trailing : .leading)
                        }
                        .buttonStyle(PlayerPressStyle(scale: 0.98))
                        .id(line.id)
                    }
                    credit().padding(.top, 28)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 200)
            }
            .scrollIndicators(.hidden)
            .mask { edgeFade }
            .onScrollPhaseChange { _, phase in browse(phase) }
            .onAppear {
                // Opens at the line being sung, instead of rolling there from the top.
                if active == nil { active = PlayerLyricsMatcher.activeLine(in: lines, at: player.state.untrackedCurrentTime) }
                follow(proxy, animated: false)
            }
            .onChange(of: active) { _, _ in follow(proxy, animated: true) }
            .onChange(of: isBrowsing) { _, browsing in if !browsing { follow(proxy, animated: true) } }
        }
    }

    /// `start` is the side where the words begin. Scaling doesn't turn around by itself.
    private func row(_ line: PlayerLyricLine, start: UnitPoint) -> some View {
        let distance = abs(line.id - (active ?? 0)) + (active == nil ? 1 : 0)
        let isActive = distance == 0
        let isPlaying = player.state.playbackState == .playing
        let dim = isActive ? 0.36 : isBrowsing ? 0.62 : max(0.16, 0.46 - Double(distance) * 0.06)
        // Nothing moves in the lines further away than a screen. Plain text there keeps a page
        // of eighty lines as light under a finger as one of ten.
        let isStill = distance > 12
        return Group {
            if isStill, !line.isBreak {
                PlayerKaraokeText.words(of: line)
                    .font(lineFont)
                    .lineSpacing(isPaper ? 7 : 4)
                    .multilineTextAlignment(.leading)
                    .opacity(dim)
            } else if line.isBreak {
                PlayerMark(isPlaying: isActive && isPlaying, height: 26, tint: ink)
                    .opacity(isActive ? 1 : dim)
                    .padding(.vertical, 6)
            } else {
                PlayerKaraokeText(
                    line: line, state: player.state, isActive: isActive, dim: dim,
                    glow: isPaper ? nil : PlayerAccent(palette, .dark).glow, glowRadius: 14,
                    dotSize: 10, dotRim: isPaper ? ink : nil
                )
                .font(lineFont)
                // The dot needs room between the rows of a long line.
                .lineSpacing(isPaper ? 7 : 4)
                .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Lines further away fall out of focus, or shrink on paper.
        .blur(radius: isPaper || isBrowsing || isStill || reduceMotion ? CGFloat(0) : min(2.6, CGFloat(max(0, distance - 1)) * 0.75))
        .scaleEffect(isActive || reduceMotion ? 1 : isPaper ? 0.80 : 0.965, anchor: start)
        .padding(.vertical, isPaper ? 7 : 11)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: isActive)
        .animation(isStill ? nil : .easeOut(duration: 0.3), value: isBrowsing)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var edgeFade: some View {
        LinearGradient(
            stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom
        )
    }

    // MARK: Stage

    private func stage(_ lines: [PlayerLyricLine]) -> some View {
        let index = active ?? -1
        let line = lines.indices.contains(index) ? lines[index] : nil
        let next = lines.indices.contains(index + 1) ? lines[index + 1] : nil
        // Each line passes the listener quickly, and only then the next one comes.
        let change: AnyTransition = reduceMotion ? .playerSwap : .asymmetric(
            insertion: .scale(scale: 0.9).combined(with: .opacity).animation(.spring(response: 0.42, dampingFraction: 0.84).delay(0.11)),
            removal: .scale(scale: 1.06).combined(with: .opacity).animation(.easeIn(duration: 0.12))
        )
        return VStack(spacing: 0) {
            GeometryReader { geometry in
                ZStack {
                    if let line, !line.isBreak {
                        PlayerKaraokeText(
                            line: line, state: player.state, isActive: true, dim: 0.26,
                            glow: PlayerAccent(palette, .dark).bottom, glowRadius: 20, dotSize: 13
                        )
                        .font(stageFont(line, width: geometry.size.width))
                        .lineSpacing(6)
                        .multilineTextAlignment(.center)
                    } else {
                        PlayerMark(isPlaying: player.state.playbackState == .playing, height: 84)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .id(index)
            .transition(change)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let next, !next.isBreak {
                Button {
                    PlayerHaptics.tick()
                    Task { await player.seek(to: next.time) }
                } label: {
                    Text(verbatim: next.text).font(.headline).multilineTextAlignment(.center).opacity(0.5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle(scale: 0.98))
                .id(next.id)
                .transition(.playerSwap)
            }
            credit(.caption2)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 18)
        .animation(.spring(response: 0.5, dampingFraction: 0.86), value: index)
    }

    /// Short lines are set as large as the screen allows, and no word is ever split.
    private func stageFont(_ line: PlayerLyricLine, width: CGFloat) -> Font {
        let size: CGFloat = switch line.text.count {
        case ...14: 48
        case ...26: 41
        case ...44: 35
        case ...70: 30
        default: 25
        }
        let longest = CGFloat(line.words.map(\.text.count).max() ?? line.text.count)
        return .system(size: min(size * min(1.25, typeScale), width / max(1, longest * 0.70)), weight: .heavy).width(.expanded)
    }

    // MARK: Following

    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        guard !isBrowsing else { return }
        // The line sits a little above the middle, where reading starts.
        let anchor = UnitPoint(x: 0.5, y: 0.36)
        guard animated, !reduceMotion else {
            proxy.scrollTo(active ?? 0, anchor: anchor)
            return
        }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.88)) { proxy.scrollTo(active ?? 0, anchor: anchor) }
    }

    /// Scrolling by hand pauses following, which resumes after a short rest.
    private func browse(_ phase: ScrollPhase) {
        switch phase {
        case .interacting:
            browseEnd?.cancel()
            isBrowsing = true
        case .idle where isBrowsing:
            browseEnd?.cancel()
            browseEnd = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { isBrowsing = false }
            }
        default:
            break
        }
    }
}

private extension View {
    /// The round controls at the top of the lyrics.
    func roundButton() -> some View {
        font(.system(size: 16, weight: .bold))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .glassBackground(.regular, in: .circle, fallback: .ultraThinMaterial)
            .contentShape(Circle())
    }
}
