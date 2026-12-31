//
//  PlayerVisualStyle.swift
//  Player
//
//  Player's visual system. Presentation only.
//
//  Two ideas hold it together:
//  1. The artwork lights the app. Color comes from the song (PlayerAmbience).
//  2. The amber dot from the Player mark is the playhead. It only ever means
//     "you are here": on the scrubber, in the lyrics, and on the playing song.
//
import SwiftUI
import MediaPlayer
import UIKit

// MARK: - Color

extension Color {
    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1
            )
        })
    }

    /// From the Player mark.
    static let playerCobalt = adaptive(dark: 0x2B57FF, light: 0x1644F6)
    static let playerAmber = Color(red: 1, green: 168 / 255, blue: 65 / 255)

    static let playerPage = adaptive(dark: 0x000000, light: 0xFFFFFF)
    /// Clear enough for the page's light to show through.
    static let playerCard = Color(uiColor: UIColor { traits in
        UIColor(white: 1, alpha: traits.userInterfaceStyle == .dark ? 0.09 : 0.6)
    })
    /// Cobalt, light enough for text on black.
    static let playerReadableAccent = adaptive(dark: 0x6C8AFF, light: 0x1644F6)
}

// MARK: - Layout

enum PlayerLayout {
    /// The system's own side margin, so content lines up with navigation titles.
    @MainActor static let margin: CGFloat = min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) >= 414 ? 20 : 16

    /// Whether the screen ends in straight corners, as on an iPhone SE. Nothing
    /// keeps a full-screen page away from the edges there.
    @MainActor static var hasHomeButton: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        return windows.first.map { $0.safeAreaInsets.bottom == 0 } ?? false
    }
}

// MARK: - Type

extension Font {
    /// Titles use the wide cut of the system face, like the bars of the mark.
    static func playerDisplay(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .system(style, weight: weight).width(.expanded)
    }
}

enum PlayerTypography {
    /// Gives navigation titles the display face. Call once at launch.
    @MainActor static func install() {
        let large = UIFont.systemFont(ofSize: 29, weight: .bold, width: .expanded)
        let small = UIFont.systemFont(ofSize: 16, weight: .semibold, width: .expanded)
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small, maximumPointSize: 22)]
    }
}

extension Video {
    /// The title without upload labels such as "(Official Video)".
    @MainActor
    func songTitle(using provider: DeArrowBrandingProvider?) -> String {
        PlayerSongText.title(displayTitle(using: provider), channel: author.name)
    }

    /// The channel without "- Topic" or "VEVO".
    var songArtist: String { PlayerSongText.artist(author.name) }
}

/// Song wording for display. Cached, because lists ask on every redraw.
enum PlayerSongText {
    nonisolated(unsafe) private static let titles = NSCache<NSString, NSString>()
    nonisolated(unsafe) private static let artists = NSCache<NSString, NSString>()

    static func title(_ title: String, channel: String) -> String {
        let key = "\(channel)\u{1}\(title)" as NSString
        if let hit = titles.object(forKey: key) { return hit as String }
        let text = PlayerLyricsMatcher.displayTitle(title: title, channel: channel)
        titles.setObject(text as NSString, forKey: key)
        return text
    }

    static func artist(_ channel: String) -> String {
        let key = channel as NSString
        if let hit = artists.object(forKey: key) { return hit as String }
        let text = PlayerLyricsMatcher.cleanChannel(channel)
        artists.setObject(text as NSString, forKey: key)
        return text
    }
}

// MARK: - Buttons

/// Presses in slightly, so every tap is felt.
struct PlayerPressStyle: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The one filled button on a page, and its quieter partner.
struct PlayerPillStyle: ButtonStyle {
    var isProminent = false
    /// Hugs its label instead of filling the width.
    var isCompact = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.playerPalette) private var own

    func makeBody(configuration: Configuration) -> some View {
        let accent = PlayerAccent(own ?? PlayerAmbience.shared.palette, colorScheme)
        return configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, isCompact ? 20 : 14)
            .frame(maxWidth: isCompact ? nil : .infinity, minHeight: isCompact ? 44 : 50)
            .foregroundStyle(isProminent ? AnyShapeStyle(accent.ink) : AnyShapeStyle(.primary))
            .background(isProminent ? AnyShapeStyle(accent.fill) : AnyShapeStyle(Color.primary.opacity(0.10)), in: Capsule())
            .playerEdge(Capsule(), strength: isProminent ? 1.4 : 0.6)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Round icon buttons that sit beside a pill.
struct PlayerRoundStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .frame(width: 50, height: 50)
            .foregroundStyle(isEnabled ? .primary : .secondary)
            .background(Color.primary.opacity(0.10), in: Circle())
            .playerEdge(Circle(), strength: 0.6)
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// A small independent button so playback list gestures do not need a database refresh.
struct PlayerFavoriteButton: View {
    @Environment(\.appEnvironment) private var appEnvironment
    let video: Video
    var compact: Bool = false
    private var saved: Bool {
        appEnvironment?.dataManager.isBookmarked(videoID: video.id.videoID) ?? false
    }
    var body: some View {
        Button {
            guard let data = appEnvironment?.dataManager else { return }
            if saved { data.removeBookmark(for: video.id.videoID) }
            else { data.addBookmark(for: video) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(icon: saved ? "heart.fill" : "heart")
                .font(.system(size: compact ? 16 : 21, weight: .medium))
                .foregroundStyle(saved ? AnyShapeStyle(Color.pink) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: saved)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? "Remove favorite" : "Add favorite")
    }
}

// MARK: - Search

/// Ways into search, as solid color tiles.
struct PlayerDiscoveryChips: View {
    let onSearch: (String) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 92
    private struct Genre: Identifiable {
        let id: String
        let icon: String
        let query: String
        let color: UInt32
    }
    private let genres: [Genre] = [
        Genre(id: "Hip-hop", icon: "mic.fill", query: "hip hop songs", color: 0x1644F6),
        Genre(id: "R&B", icon: "heart.fill", query: "R&B songs", color: 0xB3245A),
        Genre(id: "Pop", icon: "sparkles", query: "pop songs", color: 0xD9480F),
        Genre(id: "Chill", icon: "moon.stars.fill", query: "chill songs", color: 0x12747A),
        Genre(id: "Workout", icon: "bolt.fill", query: "workout songs", color: 0xB07400),
        Genre(id: "Electronic", icon: "waveform.path", query: "electronic dance songs", color: 0x5B2BB5),
        Genre(id: "Throwbacks", icon: "clock.arrow.circlepath", query: "2000s 2010s hit songs", color: 0x2F7A3E),
        Genre(id: "Live", icon: "music.mic", query: "live song performance", color: 0x8E1F2F)
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(genres) { genre in
                Button { onSearch(genre.query) } label: { tile(genre) }
                    .buttonStyle(PlayerPressStyle(scale: 0.97))
            }
        }
        .padding(.horizontal, PlayerLayout.margin)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Music categories")
    }

    private func tile(_ genre: Genre) -> some View {
        Color(red: Double((genre.color >> 16) & 0xFF) / 255, green: Double((genre.color >> 8) & 0xFF) / 255, blue: Double(genre.color & 0xFF) / 255)
            .overlay(alignment: .bottomTrailing) {
                Image(icon: genre.icon)
                    .font(.system(size: 62, weight: .bold))
                    .foregroundStyle(.white.opacity(0.22))
                    .rotationEffect(.degrees(-14))
                    .offset(x: 14, y: 16)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .topLeading) {
                Text(genre.id)
                    .font(.playerDisplay(.subheadline))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(14)
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A single app-session timer, independent of the lifetime of the player panel.
@MainActor @Observable
final class PlayerSleepTimer {
    static let shared = PlayerSleepTimer()
    private(set) var deadline: Date?
    /// The music stops when the song that is on is over.
    private(set) var stopsAfterSong = false
    private var task: Task<Void, Never>?

    var isOn: Bool { deadline != nil || stopsAfterSong }

    func start(minutes: Int, player: PlayerService) {
        cancel()
        deadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
        task = Task { @MainActor [weak self, weak player] in
            do { try await Task.sleep(for: .seconds(minutes * 60)) }
            catch { return }
            guard !Task.isCancelled else { return }
            if player?.state.currentVideo != nil { player?.fadeAway() }
            self?.deadline = nil
            self?.task = nil
        }
    }

    func stopAfterSong() {
        cancel()
        stopsAfterSong = true
    }

    /// Asked when a song is over. Only counts once.
    func takeStopAfterSong() -> Bool {
        defer { stopsAfterSong = false }
        return stopsAfterSong
    }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = nil
        stopsAfterSong = false
    }
}

// MARK: - Now Playing

/// Elapsed time and the amber playhead. Reads the clock on its own, so the
/// rest of Now Playing is not redrawn several times a second.
struct PlayerScrubber: View {
    let player: PlayerService
    var isEnabled: Bool
    /// The part already played. The song's color unless set.
    var tint: Color?
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragging = false
    @State private var isSeeking = false
    @State private var dragStart: Double = 0
    @State private var dragValue: Double = 0
    @GestureState private var isTouching = false

    private var state: PlayerState { player.state }
    private var duration: Double { state.duration.isFinite ? max(0, state.duration) : 0 }
    /// Until the song has loaded, as long as its list said.
    private var length: Double { duration > 0 ? duration : max(0, state.currentVideo?.duration ?? 0) }
    private var position: Double { state.currentTime.isFinite ? min(max(0, state.currentTime), duration) : 0 }
    private var canSeek: Bool { isEnabled && duration > 0 }

    var body: some View {
        let shown = isDragging ? dragValue : position
        let fraction = duration > 0 ? min(1, max(0, shown / duration)) : 0
        let fill = tint ?? PlayerAccent(PlayerAmbience.shared.palette, colorScheme).top
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let dot: CGFloat = isDragging ? 22 : 13
                let track: CGFloat = isDragging ? 7 : 4
                let head = (width - dot) * fraction
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.22)).frame(height: track)
                    Capsule().fill(fill).frame(width: head + dot / 2, height: track)
                    Circle().fill(Color.playerAmber)
                        .frame(width: dot, height: dot)
                        .shadow(color: .playerAmber.opacity(0.75), radius: isDragging ? 12 : 7)
                        .offset(x: head)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(drag(width: width))
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isDragging)
            }
            .frame(height: 32)
            HStack {
                Text(Self.time(shown))
                Spacer()
                Text("-" + Self.time(max(0, length - shown)))
            }
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(isDragging ? .primary : .secondary)
        }
        .opacity(canSeek ? 1 : 0.5)
        // Time runs left to right in every language.
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: isTouching) { _, touching in
            // A drag that the system cancels ends without a value.
            guard !touching else { return }
            Task { @MainActor in if !isSeeking { isDragging = false } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Self.time(shown)) of \(Self.time(length))")
        .accessibilityAdjustableAction { direction in
            guard canSeek else { return }
            let target = direction == .increment ? position + 10 : position - 10
            Task { await player.seek(to: min(duration, max(0, target))) }
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                guard canSeek else { return }
                if !isDragging {
                    dragStart = position
                    isDragging = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                dragValue = min(duration, max(0, dragStart + Double(value.translation.width / width) * duration))
            }
            .onEnded { _ in
                guard isDragging else { return }
                isSeeking = true
                let target = dragValue
                Task { @MainActor in
                    await player.seek(to: target)
                    isSeeking = false
                    isDragging = false
                }
            }
    }

    static func time(_ value: Double) -> String {
        guard value.isFinite, value >= 0, value < Double(Int.max) else { return "0:00" }
        let seconds = Int(value)
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Previous, play and next. Shared by Now Playing and the lyrics screen.
struct PlayerTransport: View {
    let player: PlayerService
    var showsModes = true
    /// Dark buttons for a light page, as in the lyrics booklet.
    var paper: PlayerPalette?
    private var state: PlayerState { player.state }
    private var isPlaying: Bool { state.playbackState == .playing }
    private var isBusy: Bool { state.playbackState == .loading || state.playbackState == .buffering }
    static func canControl(_ state: PlayerState) -> Bool {
        switch state.playbackState {
        case .playing, .paused, .ready, .ended: true
        default: false
        }
    }

    private var accent: PlayerAccent { PlayerAccent(paper ?? PlayerAmbience.shared.palette, paper == nil ? .dark : .light) }

    var body: some View {
        let accent = self.accent
        HStack(spacing: 0) {
            if showsModes {
                mode("Shuffle", icon: "shuffle", isOn: state.queueMode == .shuffle) {
                    state.queueMode = state.queueMode == .shuffle ? .normal : .shuffle
                }
            }
            skip("Previous", icon: "backward.fill") { Task { await player.playPrevious() } }
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle().fill(accent.fill)
                    if isBusy {
                        ProgressView().tint(accent.ink)
                    } else {
                        Image(icon: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(accent.ink)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(x: isPlaying ? 0 : 2)
                    }
                }
                .playerEdge(Circle(), strength: 1.6)
                .frame(width: 74, height: 74)
                .shadow(color: paper == nil ? accent.glow.opacity(0.45) : .clear, radius: 20, y: 6)
                .contentShape(Circle())
            }
            .buttonStyle(PlayerPressStyle(scale: 0.9))
            .disabled(!Self.canControl(state))
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            .frame(maxWidth: .infinity)
            skip("Next", icon: "forward.fill") { Task { await player.playNext() } }
                .disabled(!Self.canSkip(state))
                .opacity(Self.canSkip(state) ? 1 : 0.35)
            if showsModes {
                mode("Repeat mode: " + state.queueMode.displayName,
                     icon: state.queueMode == .repeatOne ? "repeat.1" : "repeat",
                     isOn: state.queueMode == .repeatAll || state.queueMode == .repeatOne) {
                    switch state.queueMode {
                    case .repeatAll: state.queueMode = .repeatOne
                    case .repeatOne: state.queueMode = .normal
                    default: state.queueMode = .repeatAll
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    static func canSkip(_ state: PlayerState) -> Bool {
        state.hasNext || state.queueMode == .repeatOne || (state.queueMode == .repeatAll && !state.history.isEmpty)
    }

    private func skip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(icon: icon).font(.system(size: 27, weight: .semibold))
                .frame(width: 56, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.85))
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
        .frame(maxWidth: .infinity)
    }

    private func mode(_ title: String, icon: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(icon: icon).font(.system(size: 17, weight: .semibold))
                .frame(width: 40, height: 40)
                .foregroundStyle(isOn ? AnyShapeStyle(accent.ink) : AnyShapeStyle(.secondary))
                .background(isOn ? AnyShapeStyle(accent.fill) : AnyShapeStyle(.clear), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.88))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .frame(maxWidth: .infinity)
    }
}

/// The song and its buttons in one row, while the page is scrolled down to the
/// songs that follow.
struct PlayerPinnedControls: View {
    @Environment(\.appEnvironment) private var appEnvironment
    let player: PlayerService
    let onTitleTap: () -> Void
    private var state: PlayerState { player.state }

    var body: some View {
        let isPlaying = state.playbackState == .playing
        HStack(spacing: 0) {
            Button(action: onTitleTap) {
                VStack(alignment: .leading, spacing: 1) {
                    PlayerName(state.currentVideo?.songTitle(using: appEnvironment?.deArrowBrandingProvider) ?? "")
                        .font(.subheadline.weight(.semibold))
                    PlayerName(state.currentVideo?.songArtist ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Goes back up to the player")
            .padding(.trailing, 8)
            button("Previous", icon: "backward.fill") { Task { await player.playPrevious() } }
            button(isPlaying ? "Pause" : "Play", icon: isPlaying ? "pause.fill" : "play.fill", size: 22) { player.togglePlayPause() }
                .disabled(!PlayerTransport.canControl(state))
            button("Next", icon: "forward.fill") { Task { await player.playNext() } }
                .disabled(!PlayerTransport.canSkip(state))
                .opacity(PlayerTransport.canSkip(state) ? 1 : 0.35)
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .glassBackground(.regular, in: .capsule, fallback: .ultraThinMaterial)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.pinnedControls")
    }

    private func button(_ title: String, icon: String, size: CGFloat = 17, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(icon: icon).font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.85))
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
    }
}

/// Extra music controls use the same live state and callbacks as the native player.
/// Existing video, queue, details and playback controls remain available.
struct PlayerMusicDeck: View {
    @Environment(\.appEnvironment) private var appEnvironment
    let player: PlayerService
    let audioOnly: Bool
    /// Tells whether the play button is scrolled away.
    var onControlsLeave: ((Bool) -> Void)?
    @State private var timer = PlayerSleepTimer.shared
    @State private var changingMode = false
    @State private var showsLyrics = false
    @State private var showsTimer = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var state: PlayerState { player.state }
    private var isBusy: Bool { state.playbackState == .loading || state.playbackState == .buffering }
    private var currentVideo: Video? { state.currentVideo }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            PlayerScrubber(player: player, isEnabled: PlayerTransport.canControl(state))
                .padding(.top, 6)
            PlayerTransport(player: player)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).midY < 16 } action: { onControlsLeave?($0) }
                .padding(.top, 8)
                .padding(.horizontal, -8)
            HStack(spacing: 10) {
                Image(icon: "speaker.fill").font(.caption2)
                PlayerMusicVolume().frame(height: 30)
                Image(icon: "speaker.wave.3.fill").font(.caption2)
            }
            .foregroundStyle(.secondary)
            .padding(.top, 10)
            tools
                .padding(.top, 10)
                // On top of the lyrics card, so that every button gets its own taps.
                .zIndex(1)
            if let currentVideo, !currentVideo.isFromLocalFolder {
                PlayerLyricStrip(player: player, video: currentVideo) { showsLyrics = true }
                    .padding(.top, 14)
            }
        }
        .padding(.horizontal, PlayerSleeve.inset)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fullScreenCover(isPresented: $showsLyrics) {
            PlayerLyricsView(player: player)
        }
        .sheet(isPresented: $showsTimer) {
            PlayerSleepTimerSheet(player: player)
        }
    }

    private var title: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                PlayerName(currentVideo?.songTitle(using: appEnvironment?.deArrowBrandingProvider) ?? "Now playing")
                    .font(.playerDisplay(.title3))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                artist
            }
            Spacer(minLength: 8)
            if let currentVideo {
                tool("Add to playlist", icon: "plus") {
                    appEnvironment?.navigationCoordinator.presenter.present(.addToPlaylist(currentVideo, halfHeight: true))
                }
                if !currentVideo.isFromLocalFolder {
                    PlayerFavoriteButton(video: currentVideo)
                }
            }
        }
    }

    /// A tap shows more songs of the artist.
    @ViewBuilder
    private var artist: some View {
        let name = PlayerName(currentVideo?.songArtist ?? "")
            .font(.body)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        if let currentVideo, !currentVideo.isFromLocalFolder, !currentVideo.songArtist.isEmpty {
            Button {
                appEnvironment?.navigationCoordinator.navigateToArtist(of: currentVideo, collapsePlayer: true)
            } label: {
                name.contentShape(Rectangle())
            }
            .buttonStyle(PlayerPressStyle(scale: 0.98))
            .accessibilityHint("Shows more songs of this artist")
        } else {
            name
        }
    }

    private static let toolWidth: CGFloat = 40

    private var tools: some View {
        HStack(spacing: 0) {
            PlayerModeSwitch(isAudio: audioOnly, isWaiting: state.isAwaitingVideo || state.isPictureReturning) {
                changingMode = true
                UISelectionFeedbackGenerator().selectionChanged()
                Task { @MainActor in
                    await player.setAudioMode(!audioOnly)
                    changingMode = false
                }
            }
            // While the picture is on its way, a tap goes back to audio.
            .disabled((changingMode || isBusy) && !state.isAwaitingVideo)
            .padding(.trailing, 2)
            // Measured first, so it shows its name wherever that fits.
            .layoutPriority(1)
            // The system's button does the work, under an icon that fits the others.
            AirPlayButton(tintColor: .clear)
                .frame(minWidth: Self.toolWidth, maxWidth: .infinity)
                .frame(height: toolHeight)
                .overlay { face("AirPlay", Image("icon.airplay")).allowsHitTesting(false) }
                .accessibilityLabel("AirPlay")
            if let currentVideo, !currentVideo.isFromLocalFolder {
                tool("Lyrics", name: "Lyrics", icon: "quote.bubble", width: nil) { showsLyrics = true }
            }
            tool("Queue", name: "Queue", icon: "list.bullet", width: nil) {
                appEnvironment?.navigationCoordinator.presenter.present(.queue(halfHeight: true))
            }
            // A sheet, because a system menu froze the app when it opened from here.
            tool("Sleep timer", name: "Timer", icon: timer.isOn ? "moon.fill" : "moon", width: nil) { showsTimer = true }
            if let currentVideo {
                PlayerShareLink(PlayerShared(currentVideo, in: appEnvironment)) {
                    face("Share", Image(icon: "square.and.arrow.up"))
                        .frame(minWidth: Self.toolWidth, maxWidth: .infinity)
                        .frame(height: toolHeight)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Share")
            }
        }
        .buttonStyle(PlayerPressStyle(scale: 0.88))
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .glassBackground(.regular, in: .capsule, fallback: .ultraThinMaterial)
    }

    /// The names are left out where letters are so large that they wouldn't fit.
    private var showsNames: Bool { typeSize <= .xxLarge }
    private var toolHeight: CGFloat { showsNames ? 50 : 44 }

    private func face(_ name: String?, _ icon: Image) -> some View {
        VStack(spacing: 2) {
            icon.font(.system(size: 19, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 26)
            if showsNames, let name {
                Text(name).font(.system(size: 10, weight: .semibold)).lineLimit(1).fixedSize().opacity(0.8)
            }
        }
        .foregroundStyle(Color.primary)
    }

    /// Without a width it takes taps in all of its share of the row, so that a
    /// finger that is a little off still gets the button it meant.
    private func tool(_ title: String, name: String? = nil, icon: String, width: CGFloat? = 44, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            face(name, Image(icon: icon))
                .frame(minWidth: width ?? Self.toolWidth, maxWidth: width ?? .infinity)
                .frame(height: name == nil ? 44 : toolHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.88))
        .accessibilityLabel(title)
    }
}

/// Pick when the music stops.
private struct PlayerSleepTimerSheet: View {
    let player: PlayerService
    @State private var timer = PlayerSleepTimer.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sleep timer").font(.playerDisplay(.title2))
                    Group {
                        if let deadline = timer.deadline {
                            Text("The music stops at \(deadline.formatted(date: .omitted, time: .shortened)).")
                        } else if timer.stopsAfterSong {
                            Text("The music stops after this song.")
                        } else {
                            Text("The music stops after the time you pick.")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach([5, 10, 15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            timer.start(minutes: minutes, player: player)
                            dismiss()
                        } label: {
                            VStack(spacing: 1) {
                                Text(verbatim: "\(minutes)").font(.playerDisplay(.title3))
                                Text("min").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(Color.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .playerEdge(RoundedRectangle(cornerRadius: 18, style: .continuous), strength: 0.6)
                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(PlayerPressStyle())
                        .accessibilityLabel("\(minutes) minutes")
                    }
                }
                if !timer.stopsAfterSong {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        timer.stopAfterSong()
                        dismiss()
                    } label: { Label("Stop after this song", icon: "music.note") }
                    .buttonStyle(PlayerPillStyle())
                }
                if timer.isOn {
                    Button("Turn off the timer") {
                        timer.cancel()
                        dismiss()
                    }
                    .buttonStyle(PlayerPillStyle())
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 30)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(timer.isOn && !timer.stopsAfterSong ? 400 : 335), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground { PlayerNowPlayingBackdrop().overlay(Color.black.opacity(0.3)) }
        .environment(\.colorScheme, .dark)
    }
}

/// Audio or video, with the one in use lit and named. A tap changes to the other.
private struct PlayerModeSwitch: View {
    let isAudio: Bool
    /// The sound plays, and the picture is on its way.
    var isWaiting = false
    let change: () -> Void
    @Namespace private var space

    var body: some View {
        // Small phones have no room for the name.
        ViewThatFits(in: .horizontal) {
            face(showsName: true)
            face(showsName: false)
        }
    }

    private func face(showsName: Bool) -> some View {
        let accent = PlayerAccent(PlayerAmbience.shared.palette, .dark)
        return Button(action: change) {
            HStack(spacing: 0) {
                side("Audio", icon: "headphones", isOn: isAudio, showsName: showsName, accent: accent)
                side("Video", icon: "video.fill", isOn: !isAudio, showsName: showsName, accent: accent)
            }
            .padding(3)
            .background(Color.primary.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
            .animation(.spring(response: 0.35, dampingFraction: 0.82), value: isAudio)
        }
        .buttonStyle(PlayerPressStyle(scale: 0.95))
        .accessibilityLabel(isAudio ? "Show video" : "Audio only")
    }

    private func side(_ name: LocalizedStringKey, icon: String, isOn: Bool, showsName: Bool, accent: PlayerAccent) -> some View {
        HStack(spacing: 5) {
            Image(icon: icon).font(.system(size: 14, weight: .semibold))
                .opacity(isOn && isWaiting ? 0 : 1)
                .overlay { if isOn, isWaiting { ProgressView().controlSize(.mini).tint(accent.ink) } }
            if isOn, showsName {
                Text(name).font(.system(size: 13, weight: .bold)).fixedSize()
            }
        }
        .foregroundStyle(isOn ? AnyShapeStyle(accent.ink) : AnyShapeStyle(.primary))
        .frame(minWidth: 36, minHeight: 36)
        .padding(.horizontal, isOn && showsName ? 10 : 0)
        .background {
            if isOn {
                Capsule().fill(accent.fill).matchedGeometryEffect(id: showsName ? "named" : "plain", in: space)
            }
        }
    }
}

/// How loud the iPhone is.
struct PlayerMusicVolume: UIViewRepresentable {
    var tint = UIColor.label

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        view.tintColor = tint
        let side: CGFloat = 12
        let thumb = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        view.setVolumeThumbImage(thumb.withRenderingMode(.alwaysOriginal), for: .normal)
        return view
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
