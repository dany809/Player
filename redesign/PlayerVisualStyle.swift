// Player-inspired visual system. Presentation only.
import SwiftUI
#if os(iOS)
import UIKit
import MediaPlayer

extension Color {
    private static func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                           blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
    static let playerCobalt = adaptive(0xD9542B, 0xC4461F)
    static let playerAmber = adaptive(0xFF8A5C, 0xD9542B)
    static let playerInk = Color(red: 18/255, green: 15/255, blue: 14/255)
    static let playerPage = adaptive(0x0D0B0B, 0xFBF9F7)
    static let playerCard = adaptive(0x1C1917, 0xF1EDE9)
    static let playerReadableAccent = adaptive(0xFF8A5C, 0xB83E18)
}

// Undefeated's visual system: native material where it matters, restrained color elsewhere.
struct PlayerHomeHero: View {
    let search: () -> Void
    let favorites: () -> Void
    let playlists: () -> Void
    let history: () -> Void
    let downloads: () -> Void
    let favoriteCount: Int
    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(greeting)
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
            Button(action: search) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                    Text("Find a song or artist")
                    Spacer(minLength: 0)
                }
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .frame(height: 52)
                .glassBackground(.regular, in: .capsule, fallback: .thinMaterial)
            }
            .buttonStyle(PlayerPressStyle())
            VStack(spacing: 0) {
                row("Favorites", subtitle: "\(favoriteCount) saved", icon: "heart.fill", action: favorites)
                Divider().padding(.leading, 60)
                row("Playlists", subtitle: "Your collection", icon: "music.note.list", action: playlists)
                Divider().padding(.leading, 60)
                row("Recently played", subtitle: "Listen again", icon: "clock.arrow.circlepath", action: history)
                Divider().padding(.leading, 60)
                row("Downloads", subtitle: "Offline library", icon: "arrow.down.circle.fill", action: downloads)
            }
        }
        .padding(20)
    }

    private func row(_ title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.playerReadableAccent)
                    .frame(width: 44, height: 44)
                    .background(Color.playerCard, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityElement(children: .combine)
    }
}

struct PlayerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct PlayerSearchHeader: View {
    var body: some View {
        Text("Search")
            .font(.system(.largeTitle, design: .serif, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
    }
}

struct PlayerDiscoveryChips: View {
    let onSearch: (String) -> Void
    private let genres: [(String, String, String, Color)] = [
        ("Hip-hop", "mic.fill", "hip hop music", .indigo),
        ("R&B", "heart.fill", "R&B music", .pink),
        ("Pop", "sparkles", "pop music", .purple),
        ("Chill", "moon.stars", "chill music mix", .teal),
        ("Workout", "bolt.fill", "workout music mix", .orange),
        ("Electronic", "waveform.path", "electronic dance music", .blue),
        ("Throwbacks", "clock.arrow.circlepath", "2000s 2010s music hits", .mint),
        ("Live", "music.mic", "live music performances", .red)
    ]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: [GridItem(.fixed(58)), GridItem(.fixed(58))], spacing: 9) {
                ForEach(genres.indices, id: \.self) { index in
                    let genre = genres[index]
                    Button { onSearch(genre.2) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: genre.1).font(.system(size: 17, weight: .semibold))
                            Text(genre.0).font(.subheadline.weight(.semibold))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.primary)
                        .padding(12)
                        .frame(width: 150, height: 58)
                        .background(genre.3.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 125)
        .accessibilityLabel("Music categories")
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
            Image(systemName: saved ? "heart.fill" : "heart")
                .font(.system(size: compact ? 17 : 21, weight: .semibold))
                .foregroundStyle(saved ? Color.pink : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? "Remove favorite" : "Add favorite")
    }
}

/// A single app-session timer, independent of the lifetime of the player panel.
@MainActor @Observable
final class PlayerSleepTimer {
    static let shared = PlayerSleepTimer()
    private(set) var deadline: Date?
    private var task: Task<Void, Never>?

    func start(minutes: Int, player: PlayerService) {
        cancel()
        deadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
        task = Task { @MainActor [weak self, weak player] in
            do { try await Task.sleep(for: .seconds(minutes * 60)) }
            catch { return }
            guard !Task.isCancelled else { return }
            if player?.state.currentVideo != nil { player?.pause() }
            self?.deadline = nil
            self?.task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = nil
    }
}

/// Extra music controls use the same live state and callbacks as the native player.
/// Existing video, queue, details and playback controls remain available.
struct PlayerMusicDeck: View {
    @Environment(\.appEnvironment) private var appEnvironment
    let player: PlayerService
    let audioOnly: Bool
    @State private var timer = PlayerSleepTimer.shared
    @State private var changingMode = false
    @State private var isSeeking = false
    @State private var seekValue: Double = 0
    @State private var tint: Color = .clear
    @State private var showLyrics = false
    private var state: PlayerState { player.state }
    private var isPlaying: Bool { state.playbackState == .playing }
    private var isBusy: Bool { state.playbackState == .loading || state.playbackState == .buffering }
    private var currentVideo: Video? { state.currentVideo }
    private var canControl: Bool {
        switch state.playbackState {
        case .playing, .paused, .ready, .ended: true
        default: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 2) {
                let duration = state.duration.isFinite ? max(0, state.duration) : 0
                let position = state.currentTime.isFinite ? min(max(0, state.currentTime), duration) : 0
                Slider(value: Binding(
                    get: { isSeeking ? min(max(0, seekValue), max(1, duration)) : position },
                    set: { seekValue = $0 }
                ), in: 0...max(1, duration), onEditingChanged: { editing in
                    if editing {
                        seekValue = position
                        isSeeking = true
                    } else {
                        let target = min(max(0, seekValue), duration)
                        Task { @MainActor in
                            await player.seek(to: target)
                            isSeeking = false
                        }
                    }
                })
                .tint(Color.playerReadableAccent)
                .disabled(!canControl || duration <= 0)
                .accessibilityLabel("Playback position")
                HStack {
                    Text(formatTime(isSeeking ? seekValue : position))
                    Spacer()
                    Text("-" + formatTime(max(0, duration - (isSeeking ? seekValue : position))))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(currentVideo?.title ?? "Now playing")
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .lineLimit(2)
                    Text(currentVideo?.author.name ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let currentVideo, !currentVideo.isFromLocalFolder {
                    PlayerFavoriteButton(video: currentVideo)
                }
            }
            HStack(spacing: 0) {
                Button {
                    state.queueMode = state.queueMode == .shuffle ? .normal : .shuffle
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(state.queueMode == .shuffle ? Color.playerReadableAccent : Color.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Shuffle")
                .frame(maxWidth: .infinity)
                control("Previous", icon: "backward.end.fill") {
                    Task { await player.playPrevious() }
                }
                .frame(maxWidth: .infinity)
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    player.togglePlayPause()
                } label: {
                    Group {
                        if isBusy { ProgressView().tint(.white) }
                        else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 27, weight: .semibold))
                        }
                    }
                    .frame(width: 68, height: 68)
                    .foregroundStyle(.white)
                    .background(Color.playerCobalt, in: Circle())
                    .shadow(color: Color.playerCobalt.opacity(0.35), radius: 16, y: 8)
                    .contentTransition(.symbolEffect(.replace))
                }
                .disabled(!canControl)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                .frame(maxWidth: .infinity)
                control("Next", icon: "forward.end.fill") {
                    Task { await player.playNext() }
                }
                .disabled(!state.hasNext && state.queueMode != .repeatOne && !(state.queueMode == .repeatAll && !state.history.isEmpty))
                .frame(maxWidth: .infinity)
                Button {
                    switch state.queueMode {
                    case .repeatAll: state.queueMode = .repeatOne
                    case .repeatOne: state.queueMode = .normal
                    default: state.queueMode = .repeatAll
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: state.queueMode == .repeatOne ? "repeat.1" : "repeat")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(state.queueMode == .repeatAll || state.queueMode == .repeatOne ? Color.playerReadableAccent : Color.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Repeat mode: " + state.queueMode.displayName)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .padding(.vertical, 12)
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.caption)
                PlayerMusicVolume().frame(height: 34)
                Image(systemName: "speaker.wave.3.fill").font(.caption)
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 0) {
                if let currentVideo {
                    control("Add to playlist", icon: "plus") {
                        appEnvironment?.navigationCoordinator.presenter.present(.addToPlaylist(currentVideo, halfHeight: true))
                    }
                    .frame(maxWidth: .infinity)
                }
                control(audioOnly ? "Show video" : "Audio only", icon: audioOnly ? "video" : "headphones") {
                    changingMode = true
                    Task { @MainActor in
                        await player.setAudioMode(!audioOnly)
                        changingMode = false
                    }
                }
                .disabled(changingMode || isBusy)
                .frame(maxWidth: .infinity)
                AirPlayButton(tintColor: .label)
                    .frame(width: 44, height: 44)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("AirPlay")
                control("Queue", icon: "list.bullet") {
                    appEnvironment?.navigationCoordinator.presenter.present(.queue(halfHeight: true))
                }
                .frame(maxWidth: .infinity)
                Menu {
                    ForEach([5, 10, 15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                        Button("\(minutes) minutes") { timer.start(minutes: minutes, player: player) }
                    }
                    if timer.deadline != nil {
                        Button("Cancel timer", role: .destructive) { timer.cancel() }
                    }
                } label: {
                    Image(systemName: timer.deadline == nil ? "moon" : "moon.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(timer.deadline == nil ? Color.secondary : Color.playerReadableAccent)
                        .frame(width: 44, height: 44)
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Sleep timer")
                if let currentVideo {
                    ShareLink(item: appEnvironment?.shareURL(for: currentVideo) ?? currentVideo.shareURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Share")
                }
            }
            .buttonStyle(.plain)
            if let currentVideo, !currentVideo.isFromLocalFolder {
                Button { showLyrics = true } label: {
                    Label("Lyrics", systemImage: "quote.bubble")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PlayerPressStyle())
                .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
                    if value.translation.height < -20 { showLyrics = true }
                })
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            LinearGradient(colors: [tint.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 320)
                .allowsHitTesting(false)
        }
        .task(id: currentVideo?.id.videoID) {
            let color = await PlayerArtPalette.color(for: currentVideo)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.6)) { tint = color }
        }
        .fullScreenCover(isPresented: $showLyrics) {
            PlayerLyricsView(player: player)
        }
    }

    private func formatTime(_ value: Double) -> String {
        guard value.isFinite, value >= 0, value < Double(Int.max) else { return "0:00" }
        let seconds = Int(value)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func control(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }


}

private struct PlayerMusicVolume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        view.tintColor = UIColor(Color.playerReadableAccent)
        return view
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

#endif
