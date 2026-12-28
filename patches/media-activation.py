#!/usr/bin/env python3
"""Make foreground restoration resilient to app/scene activation order.
Native Now Playing tap delivery belongs to iOS and the signed app identity."""
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path, old, new):
    p=root/path
    s=p.read_text()
    assert s.count(old)==1, f"{path}: expected one match, got {s.count(old)}: {old[:100]}"
    p.write_text(s.replace(old,new))

app="YatteeApp.swift"
edit(app,'''                .onOpenURL { url in''','''                #if os(iOS)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                    restoreNowPlayingOnForeground = true
                    LoggingService.shared.logPlayer("Media activation: application entered background")
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    LoggingService.shared.logPlayer("Media activation: application did become active; bundle=" + (Bundle.main.bundleIdentifier ?? "unknown"))
                    restoreActivePlayerIfNeeded()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in
                    restoreActivePlayerIfNeeded()
                }
                #endif
                .onOpenURL { url in''')
edit(app,'''            } else if newPhase == .active, restoreNowPlayingOnForeground {
                restoreNowPlayingOnForeground = false
                let player = appEnvironment.playerService
                if player.state.currentVideo != nil,
                   player.state.playbackState != .idle,
                   player.state.playbackState != .ended,
                   player.state.pipState != .active {
                    appEnvironment.navigationCoordinator.expandPlayer(animated: false)
                }
            }''','''            } else if newPhase == .active {
                restoreActivePlayerIfNeeded()
            }''')
edit(app,'''    var body: some Scene {''','''    #if os(iOS)
    // UIKit and SwiftUI may announce activation in different orders.
    // Consume the restore request only after the actual window scene is active.
    @MainActor
    private func restoreActivePlayerIfNeeded() {
        guard restoreNowPlayingOnForeground,
              UIApplication.shared.applicationState == .active,
              UIApplication.shared.connectedScenes.contains(where: {
                  $0 is UIWindowScene && $0.activationState == .foregroundActive
              }) else { return }
        restoreNowPlayingOnForeground = false
        let player = appEnvironment.playerService
        guard player.state.currentVideo != nil,
              player.state.playbackState != .idle,
              player.state.playbackState != .ended,
              player.state.pipState != .active else { return }
        appEnvironment.navigationCoordinator.expandPlayer(animated: false)
        ExpandedPlayerWindowManager.shared.show(with: appEnvironment, animated: false)
        LoggingService.shared.logPlayer("Media activation: restored current player without restarting playback")
    }
    #endif

    var body: some Scene {''')
# The user may open Player using its icon or Now Playing. UIKit exposes
# activation, not the precise system tap source. Never manufacture a launch.
print("App/scene activation restoration and signed bundle diagnostics applied.")
