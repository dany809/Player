//
//  SettingsManager+Haptics.swift
//  Yattee
//
//  Haptic feedback settings (iOS only).
//

import CoreHaptics
import Foundation
import UIKit

extension SettingsManager {
    // MARK: - Haptic Feedback Settings

    /// Whether haptic feedback is enabled. Default is true.
    var hapticFeedbackEnabled: Bool {
        get {
            if let cached = _hapticFeedbackEnabled { return cached }
            return bool(for: .hapticFeedbackEnabled, default: true)
        }
        set {
            _hapticFeedbackEnabled = newValue
            set(newValue, for: .hapticFeedbackEnabled)
        }
    }

    /// Haptic feedback intensity. Default is light.
    var hapticFeedbackIntensity: HapticFeedbackIntensity {
        get {
            if let cached = _hapticFeedbackIntensity { return cached }
            return HapticFeedbackIntensity(rawValue: string(for: .hapticFeedbackIntensity) ?? "") ?? .light
        }
        set {
            _hapticFeedbackIntensity = newValue
            set(newValue.rawValue, for: .hapticFeedbackIntensity)
        }
    }

    /// Whether the device supports haptic feedback.
    static var deviceSupportsHaptics: Bool {
        CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    /// Triggers haptic feedback for the specified event if enabled.
    func triggerHapticFeedback(for event: HapticEvent) {
        guard Self.deviceSupportsHaptics else { return }
        guard hapticFeedbackEnabled else { return }

        // Determine style - some events override intensity
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        switch event {
        case .seekGestureActivation:
            style = .light // Always light for activation
        case .seekGestureBoundary:
            style = .medium // Always medium for boundary
        default:
            switch hapticFeedbackIntensity {
            case .off: return
            case .light: style = .light
            case .medium: style = .medium
            case .heavy: style = .heavy
            }
        }

        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }
}

/// What a finger feels on a button, a slider or a row, unless it is turned off in Settings.
@MainActor
enum PlayerHaptics {
    private static var strength: HapticFeedbackIntensity {
        let settings = AppEnvironment.shared.settingsManager
        return settings.hapticFeedbackEnabled ? settings.hapticFeedbackIntensity : .off
    }

    /// A touch on something. Never lighter than what is chosen in Settings.
    static func knock(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        switch strength {
        case .off: return
        case .light: UIImpactFeedbackGenerator(style: style).impactOccurred()
        case .medium: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .heavy: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }

    /// Another choice, or one more step.
    static func tick() {
        if strength != .off { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// Something is done, or went wrong.
    static func tell(_ result: UINotificationFeedbackGenerator.FeedbackType) {
        if strength != .off { UINotificationFeedbackGenerator().notificationOccurred(result) }
    }
}
