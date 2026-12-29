//
//  PlayerLyrics.swift
//  Player
//
//  Lyrics: loading, the line shown on Now Playing, and the full screen.
//  Words come from LRCLIB (lrclib.net), a free community database. Only the
//  song title, artist and length are sent.
//

import SwiftUI
#if os(iOS)
import UIKit

// MARK: - Loading

enum PlayerLyricsService {
    private struct RequestFailed: Error {}

    static func fetch(title: String, channel: String, duration: Double) async throws -> PlayerLyrics {
        let names = Array(PlayerLyricsMatcher.names(title: title, channel: channel).prefix(3))
        guard let first = names.first else { return .missing }
        let variant = PlayerLyricsMatcher.isVariant(title)

        // An exact lookup first: it is quicker and lighter for the server.
        var fallback: PlayerLyrics?
        if duration > 0, let exact: PlayerLyricsRecord = try await get("get", [
            "track_name": first.song, "artist_name": first.artist, "duration": String(Int(duration.rounded()))
        ]) {
            let found = PlayerLyricsMatcher.best(in: [exact], for: names, duration: duration, isVariant: variant)
            if case .synced = found { return found ?? .missing }
            fallback = found
        }
        for name in names {
            let records: [PlayerLyricsRecord] = try await get("search", [
                "track_name": PlayerLyricsMatcher.searchTitle(name.song), "artist_name": name.artist
            ]) ?? []
            if let found = PlayerLyricsMatcher.best(in: records, for: names, duration: duration, isVariant: variant) { return found }
        }
        return fallback ?? .missing
    }

    /// Nil means the server has no such song.
    private static func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T? {
        var components = URLComponents(string: "https://lrclib.net/api/" + path)
        components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, which servers read as a space.
        let encoded = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encoded
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Player/5.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 404: return nil
        default: throw RequestFailed()
        }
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
    @ObservationIgnored private var cache: [String: PlayerLyrics] = [:]

    func status(for video: Video) -> Status {
        videoID == video.id.videoID ? status : .loading
    }

    func load(_ video: Video, duration: Double) async {
        let id = video.id.videoID
        if let known = cache[id] {
            videoID = id
            status = .loaded(known)
            return
        }
        videoID = id
        status = .loading
        do {
            let found = try await PlayerLyricsService.fetch(title: video.title, channel: video.author.name, duration: duration)
            if cache.count > 100 { cache.removeAll() }
            // Without a real length the timing was never checked, so ask again next time.
            if duration > 0 { cache[id] = found }
            if videoID == id { status = .loaded(found) }
        } catch {
            if videoID == id, !Task.isCancelled { status = .failed }
        }
    }
}

private extension View {
    /// Loads lyrics once the player knows how long the song is.
    func loadsLyrics(for player: PlayerService, attempt: Int = 0) -> some View {
        let state = player.state
        let length = state.duration.isFinite && state.duration > 0 ? state.duration : 0
        return task(id: "\(state.currentVideo?.id.videoID ?? "")|\(length > 0)|\(attempt)") {
            guard let video = state.currentVideo else { return }
            if length == 0 {
                // Playback comes first. Fall back to the listed length after a while.
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
            }
            await PlayerLyricsStore.shared.load(video, duration: length > 0 ? length : video.duration)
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
    @State private var active: Int?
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
            let index = active ?? -1
            let current = lines.indices.contains(index) ? lines[index] : nil
            let next = lines.indices.contains(index + 1) ? lines[index + 1] : nil
            VStack(alignment: .leading, spacing: 6) {
                if let current, !current.isBreak {
                    PlayerKaraokeText(
                        line: current, state: player.state, isActive: true,
                        glow: PlayerAccent(PlayerAmbience.shared.palette, .dark).glow, glowRadius: 8, dotSize: 7
                    )
                    .font(.headline)
                    .lineLimit(2)
                } else {
                    PlayerMark(isPlaying: player.state.playbackState == .playing, height: 20)
                }
                if let next, !next.isBreak {
                    Text(verbatim: next.text).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)
            .id(index)
            .transition(.push(from: .bottom))
            .animation(.spring(response: 0.4, dampingFraction: 0.9), value: index)
            .padding(.top, 5)
            .background { PlayerLyricClock(state: player.state, lines: lines, active: $active) }
        }
    }

    private func quiet(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "quote.bubble")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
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
            .padding(.bottom, 4)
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
            PlayerArtwork(urls: video?.thumbnailURLsByQuality ?? [], cornerRadius: 9)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(video?.songTitle(using: appEnvironment?.deArrowBrandingProvider) ?? "").font(.headline).lineLimit(1)
                Text(video?.songArtist ?? "").font(.subheadline).opacity(0.65).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showsStyles.toggle() }
            } label: {
                Image(systemName: "textformat").roundButton()
            }
            .buttonStyle(PlayerPressStyle(scale: 0.88))
            .accessibilityLabel("Lyrics style")
            .accessibilityValue(style.name)
            Button { dismiss() } label: { Image(systemName: "chevron.down").roundButton() }
                .buttonStyle(PlayerPressStyle(scale: 0.88))
                .accessibilityLabel("Close lyrics")
        }
        .padding(.horizontal, 26)
        .padding(.top, 8)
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
                    UISelectionFeedbackGenerator().selectionChanged()
                    style = item
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showsStyles = false }
                    }
                } label: {
                    Label(item.name, systemImage: item.icon)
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
                .environment(\.layoutDirection, isRightToLeft(lines) ? .rightToLeft : .leftToRight)
            }
        } else {
            notice("Nothing is playing", detail: "Play a song to see its lyrics.")
        }
    }

    private func isRightToLeft(_ lines: [PlayerLyricLine]) -> Bool {
        PlayerLyricsMatcher.isRightToLeft(lines.first { !$0.isBreak }?.text ?? "")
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

    private func plain(_ text: String) -> some View {
        ScrollView {
            Text(verbatim: text)
                .font(isPaper ? .system(.title3, design: .serif, weight: .medium).italic() : .title2.weight(.semibold))
                .lineSpacing(9)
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
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            isBrowsing = false
                            Task { await player.seek(to: line.time) }
                        } label: {
                            row(line)
                        }
                        .buttonStyle(PlayerPressStyle(scale: 0.98))
                        .id(line.id)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 200)
            }
            .scrollIndicators(.hidden)
            .mask { edgeFade }
            .onScrollPhaseChange { _, phase in browse(phase) }
            .onAppear { follow(proxy, animated: false) }
            .onChange(of: active) { _, _ in follow(proxy, animated: true) }
            .onChange(of: isBrowsing) { _, browsing in if !browsing { follow(proxy, animated: true) } }
        }
    }

    private func row(_ line: PlayerLyricLine) -> some View {
        let distance = abs(line.id - (active ?? 0)) + (active == nil ? 1 : 0)
        let isActive = distance == 0
        let isPlaying = player.state.playbackState == .playing
        let dim = isActive ? 0.36 : isBrowsing ? 0.62 : max(0.16, 0.46 - Double(distance) * 0.06)
        return Group {
            if line.isBreak {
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
        .blur(radius: isPaper || isBrowsing || reduceMotion ? CGFloat(0) : min(2.6, CGFloat(max(0, distance - 1)) * 0.75))
        .scaleEffect(isActive || reduceMotion ? 1 : isPaper ? 0.80 : 0.965, anchor: .leading)
        .padding(.vertical, isPaper ? 7 : 11)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: isActive)
        .animation(.easeOut(duration: 0.3), value: isBrowsing)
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
        // Each line comes toward the listener and passes by.
        let change: AnyTransition = reduceMotion ? .opacity : .asymmetric(
            insertion: .scale(scale: 0.86).combined(with: .opacity), removal: .scale(scale: 1.10).combined(with: .opacity)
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
                    UISelectionFeedbackGenerator().selectionChanged()
                    Task { await player.seek(to: next.time) }
                } label: {
                    Text(verbatim: next.text).font(.headline).multilineTextAlignment(.center).opacity(0.5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle(scale: 0.98))
                .id(next.id)
                .transition(.opacity)
            }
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
#endif
