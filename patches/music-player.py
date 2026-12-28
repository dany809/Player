#!/usr/bin/env python3
"""Apply the Player music-first UI to the exact Undefeated 2 base archive."""
from pathlib import Path

root = Path("Player-Yattee/Yattee")
def replace(path, old, new, count=1):
    p = root / path
    s = p.read_text()
    if s.count(old) != count:
        raise RuntimeError(f"{path}: expected {count} matches, found {s.count(old)}: {old[:100]}")
    p.write_text(s.replace(old, new))

p = root / "Views/Components/PlayerVisualStyle.swift"
s = p.read_text()
start = s.index("    var body: some View {", s.index("struct PlayerMusicDeck: View {"))
end = s.index("    private func formatTime", start)
body = r'''    var body: some View {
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
                        .font(.title3.weight(.bold))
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
                Button { player.togglePlayPause() } label: {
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
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

'''
s = s[:start] + body + s[end:]
s = s.replace("import UIKit\n", "import UIKit\nimport MediaPlayer\n", 1)
end = s.rindex("#endif")
s = s[:end] + r'''private struct PlayerMusicVolume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        view.tintColor = UIColor(Color.playerReadableAccent)
        return view
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

''' + s[end:]
p.write_text(s)

replace("Views/Player/PortraitDetailsPanel.swift",
'''    var body: some View {
        if let video {''',
'''    var body: some View {
        if onMusicDeckVisibilityChanged != nil, let playerService, video != nil {
            ScrollView {
                PlayerMusicDeck(
                    player: playerService,
                    audioOnly: appEnvironment?.settingsManager.audioOnlyModeEnabled ?? false
                )
                .padding(.bottom, 48)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.playerPage)
            .onAppear { onMusicDeckVisibilityChanged?(true) }
        } else if let video {''')

replace("Views/Player/ExpandedPlayerSheet+Layouts.swift",
        "let minPanelHeight: CGFloat = useCompactPanel ? 150 : 200",
        "let minPanelHeight: CGFloat = min(355, max(180, screenHeight * 0.55))")
replace("Views/Player/ExpandedPlayerSheet+Layouts.swift",
        "let maxPanelHeight: CGFloat = useCompactPanel ? (hasExpandedCommentsPill ? 250 : 190) : .infinity",
        "let maxPanelHeight: CGFloat = .infinity")
replace("Views/Player/ExpandedPlayerSheet.swift",
        "        initialPanelVisibility(for: .portrait, settingsManager: settingsManager)",
        """        #if os(iOS)
        return true
        #else
        return initialPanelVisibility(for: .portrait, settingsManager: settingsManager)
        #endif""")

# Make the visible left side of the mini player a single full-width button.
p = root / "Views/Player/MiniPlayerView.swift"
s = p.read_text()
for name, width, height, radius in [
    ("accessoryLayout", "64", "36", "6"),
    ("capsuleLayout", "capsulePreviewSize.width", "capsulePreviewSize.height", "4")
]:
    a = s.index("        HStack(spacing:", s.index("private var " + name))
    a = s.index("\n", a) + 1
    b = s.index("            // Favorite + dynamic buttons", a)
    s = s[:a] + f'''            Button {{
                expandPlayerWithPiPRestore()
            }} label: {{
                HStack(spacing: 8) {{
                    videoPreviewView
                        .frame(width: {width}, height: {height})
                        .clipShape(RoundedRectangle(cornerRadius: {radius}))
                        .reportsMiniPlayerVideoFrame(cornerRadius: {radius}, navigationCoordinator: navigationCoordinator)
                        .allowsHitTesting(false)
                    VStack(alignment: .leading, spacing: 2) {{
                        Text(displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(currentVideo?.author.name ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }}
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
                }}
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }}
            .buttonStyle(.plain)
            .accessibilityLabel("Open now playing")

''' + s[b:]
s = s.replace("navigationCoordinator?.expandPlayer()", "navigationCoordinator?.expandPlayer(animated: false)")
s = s.replace("            progressLine\n        }", "            progressLine.allowsHitTesting(false)\n        }", 1)
p.write_text(s)
replace("Views/Navigation/UnifiedTabView.swift",
        "func iOS26TabFeatures(shouldShowAccessory: Bool, settingsManager: SettingsManager?) -> some View",
        "func iOS26TabFeatures(shouldShowAccessory: Bool, settingsManager: SettingsManager?, appEnvironment: AppEnvironment?) -> some View")
replace("Views/Navigation/UnifiedTabView.swift",
        "                    MiniPlayerView(isTabAccessory: true)",
        "                    MiniPlayerView(isTabAccessory: true)\n                        .environment(\\.appEnvironment, appEnvironment)")
replace("Views/Navigation/CompactTabView.swift",
        ".iOS26TabFeatures(shouldShowAccessory: shouldShowAccessory, settingsManager: settingsManager)",
        ".iOS26TabFeatures(shouldShowAccessory: shouldShowAccessory, settingsManager: settingsManager, appEnvironment: appEnvironment)")

# iOS Now Playing: music-style previous/next, never competing +/- seek commands.
replace("Services/Player/NowPlayingService.swift",
        "        let seekEnabled = mode == .seek",
        """        #if os(iOS)
        let seekEnabled = false
        #else
        let seekEnabled = mode == .seek
        #endif""")
replace("Services/Player/NowPlayingService.swift",
        "        // Only add duration for non-live content",
        """        #if os(iOS)
        nowPlayingInfo[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        if let state = playerService?.state {
            nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackQueueCount] = state.history.count + state.queue.count + 1
            nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackQueueIndex] = state.history.count
        }
        #endif

        // Only add duration for non-live content""")
replace("Models/PlayerControls/BuiltInPresets.swift", "systemControlsMode: .seek,", "systemControlsMode: .skipTrack,", 4)
replace("Models/PlayerControls/GlobalLayoutSettings.swift", "forKey: .systemControlsMode) ?? .seek", "forKey: .systemControlsMode) ?? .skipTrack")
replace("Models/PlayerControls/GlobalLayoutSettings.swift", "systemControlsMode: SystemControlsMode = .seek,", "systemControlsMode: SystemControlsMode = .skipTrack,")
print("Music-first player, mini-player tap, and lock screen patch applied.")
