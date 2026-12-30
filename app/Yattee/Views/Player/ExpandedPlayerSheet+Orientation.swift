//
//  ExpandedPlayerSheet+Orientation.swift
//  Yattee
//
//  iOS-specific orientation, fullscreen, and ambient glow functionality.
//

import SwiftUI

import UIKit

extension ExpandedPlayerSheet {
    // MARK: - Safe Area Helpers

    /// Get safe area insets from the window.
    var windowSafeAreaInsets: UIEdgeInsets {
        UIApplication.shared.foregroundWindow?.safeAreaInsets ?? .zero
    }

    // MARK: - Turning the screen

    /// Whether the player turns with the phone. Only for videos, and not when that was switched off.
    var followsPhone: Bool {
        guard let settings = appEnvironment?.settingsManager else { return false }
        return settings.rotateToMatchAspectRatio && !settings.audioOnlyModeEnabled
    }

    /// The button for full screen, which turns the screen however the phone is held.
    func toggleFullscreen() {
        let orientation = OrientationManager.shared
        // Windowing modes that refuse programmatic rotation (iPhone Duo
        // interior) get the iPad behavior: toggle the details panel instead.
        guard orientation.canRotateProgrammatically else {
            togglePortraitDetailsPanel()
            return
        }
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }

        let size = windowScene.screen.bounds.size
        let asked: UIInterfaceOrientationMask = size.width > size.height ? .portrait : .landscape
        MPVLogging.logTransition("toggleFullscreen", fromSize: size, toSize: CGSize(width: size.height, height: size.width))
        orientation.hold(asked)
        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: asked)) { [self] error in
            // This windowing mode never turns: fill the screen with the video another way.
            MPVLogging.log("toggleFullscreen: requestGeometryUpdate failed: \(error.localizedDescription)")
            if orientation.noteGeometryUpdateFailure(error) { togglePortraitDetailsPanel() } else { orientation.release() }
        }
    }

    /// Fullscreen fallback when rotation isn't available: show/hide the
    /// portrait details panel, mirroring `onToggleDetailsVisibility`.
    private func togglePortraitDetailsPanel() {
        hideControlsDuringTransition = true
        if !isPortraitPanelVisible {
            navigationCoordinator?.pinchPanscan = 0
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            isPortraitPanelVisible.toggle()
        }
        navigationCoordinator?.isPortraitPanelVisible = isPortraitPanelVisible
        appEnvironment?.settingsManager.portraitDetailsPanelLastVisible = isPortraitPanelVisible
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            hideControlsDuringTransition = false
        }
    }
}
