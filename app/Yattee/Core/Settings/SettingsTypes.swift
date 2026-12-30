//
//  SettingsTypes.swift
//  Yattee
//
//  Type definitions for settings values.
//

import Foundation
import SwiftUI
import UIKit

// MARK: - Theme & Appearance

enum AppTheme: String, CaseIterable, Codable {
    case system
    case light
    case dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum AccentColor: String, CaseIterable, Codable {
    case `default`
    case red
    case pink
    case orange
    case yellow
    case green
    case teal
    case blue
    case purple
    case indigo
    case custom

    /// Fixed swatches shown in the settings grid; `.custom` is rendered
    /// separately as a color picker, and `.indigo` is retired from the grid
    /// but still resolves for users who selected it before it was removed.
    static var presets: [AccentColor] {
        allCases.filter { $0 != .custom && $0 != .indigo }
    }

    /// The color for `.custom` lives in settings storage — resolve through
    /// `SettingsManager.resolvedAccentColor` instead of this property.
    var color: Color {
        switch self {
        case .default, .custom:
            return .playerReadableAccent
        case .red: return .red
        case .pink: return .pink
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .blue: return Color(red: 0.082, green: 0.396, blue: 0.753)  // Darker blue #1565c0
        case .purple: return .purple
        case .indigo: return .indigo
        }
    }
}

enum AppIcon: String, CaseIterable, Codable {
    case `default`
    case classic
    case original
    case nightwave
    case sunset
    case mascot

    var alternateIconName: String? {
        switch self {
        case .default: return nil
        case .classic: return "YatteeClassic"
        case .original: return "PlayerOriginal"
        case .nightwave: return "YatteeNightwave"
        case .sunset: return "YatteeSunset"
        case .mascot: return "YatteeMascot"
        }
    }

    var previewImageName: String {
        switch self {
        case .default: return "AppIconPreview"
        case .classic: return "AppIconPreviewClassic"
        case .original: return "AppIconPreviewOriginal"
        case .nightwave: return "AppIconPreviewNightwave"
        case .sunset: return "AppIconPreviewSunset"
        case .mascot: return "AppIconPreviewMascot"
        }
    }

    var displayName: String {
        switch self {
        case .default: return "Glass"
        case .classic: return "Classic"
        case .original: return "Original Player"
        case .nightwave: return "Nightwave"
        case .sunset: return "Sunset"
        case .mascot: return "Mascot"
        }
    }

    var author: String? {
        switch self {
        case .mascot: return "by Carolus Vitalis"
        default: return nil
        }
    }
}

// MARK: - Video Quality

/// Playback quality preference.
enum VideoQuality: String, CaseIterable, Codable {
    case auto
    case hd4k = "4k"
    case hd1440p = "1440p"
    case hd1080p = "1080p"
    case hd720p = "720p"
    case sd480p = "480p"
    case sd360p = "360p"

    // Custom decoding to migrate legacy values
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)

        // Migrate legacy values
        switch rawValue {
        case "medium":
            self = .sd480p
        case "low":
            self = .sd360p
        default:
            if let quality = VideoQuality(rawValue: rawValue) {
                self = quality
            } else {
                self = .auto
            }
        }
    }

    /// Returns the recommended quality for the current platform
    static var recommendedForPlatform: VideoQuality {
        // iPad vs iPhone would be determined at runtime
        return .hd720p
    }

    /// Returns the maximum resolution for this quality setting
    var maxResolution: StreamResolution? {
        switch self {
        case .auto:
            return nil
        case .hd4k:
            return .p2160
        case .hd1440p:
            return .p1440
        case .hd1080p:
            return .p1080
        case .hd720p:
            return .p720
        case .sd480p:
            return .p480
        case .sd360p:
            return .p360
        }
    }
}

// MARK: - Haptic Feedback

/// Intensity levels for haptic feedback.
enum HapticFeedbackIntensity: String, CaseIterable, Codable {
    case off
    case light
    case medium
    case heavy

    var displayName: String {
        switch self {
        case .off: return String(localized: "settings.haptics.intensity.off")
        case .light: return String(localized: "settings.haptics.intensity.light")
        case .medium: return String(localized: "settings.haptics.intensity.medium")
        case .heavy: return String(localized: "settings.haptics.intensity.heavy")
        }
    }
}

/// Events that can trigger haptic feedback.
enum HapticEvent {
    case pinButton
    case playerShow
    case playerDismiss
    case commentsDismiss
    case seekGestureActivation
    case seekGestureBoundary
}

// MARK: - Floating Panel

/// Which side the details panel appears on in the standard wide layout.
enum FloatingPanelSide: String, CaseIterable, Codable {
    case left
    case right

    /// Localized name for the settings picker.
    var displayName: String {
        switch self {
        case .left: return String(localized: "panel.side.left")
        case .right: return String(localized: "panel.side.right")
        }
    }

    /// The edge for alignment.
    var edge: Edge {
        switch self {
        case .left: return .leading
        case .right: return .trailing
        }
    }

    /// The horizontal alignment.
    var alignment: HorizontalAlignment {
        switch self {
        case .left: return .leading
        case .right: return .trailing
        }
    }
}

// MARK: - Link Action

// MARK: - Mini Player Video Tap Action

/// Action to perform when tapping on video in mini player.
enum MiniPlayerVideoTapAction: String, CaseIterable, Codable {
    case startPiP
    case expandPlayer

    var displayName: String {
        switch self {
        case .startPiP:
            return String(localized: "settings.behavior.miniPlayer.videoTapAction.startPiP")
        case .expandPlayer:
            return String(localized: "settings.behavior.miniPlayer.videoTapAction.expandPlayer")
        }
    }
}

// MARK: - Navigation Style

// MARK: - Mini Player Minimize Behavior

/// Behavior for minimizing the mini player (iOS 26+ only).
@available(iOS 26, *)
enum MiniPlayerMinimizeBehavior: String, CaseIterable, Codable {
    case onScrollDown
    case never

    var displayName: String {
        switch self {
        case .onScrollDown:
            return String(localized: "settings.behavior.miniPlayer.minimizeBehavior.onScrollDown")
        case .never:
            return String(localized: "settings.behavior.miniPlayer.minimizeBehavior.never")
        }
    }
}

// MARK: - Video Tap Action

// MARK: - Video Info Actions

// MARK: - Resume Action

// MARK: - Volume Mode

/// How volume is controlled during playback.
enum VolumeMode: String, CaseIterable, Codable {
    /// In-app volume control via MPV.
    case mpv
    /// Use device system volume (hardware buttons/OS controls).
    case system

    var displayName: String {
        switch self {
        case .mpv: return String(localized: "settings.playback.volume.mode.inApp")
        case .system: return String(localized: "settings.playback.volume.mode.system")
        }
    }
}

// MARK: - System Controls

/// Mode for system control buttons (Control Center, Lock Screen).
enum SystemControlsMode: String, CaseIterable, Codable {
    /// Skip forward/backward by duration.
    case seek
    /// Navigate to previous/next video in queue.
    case skipTrack

    var displayName: String {
        switch self {
        case .seek: return String(localized: "settings.playback.systemControls.mode.seek")
        case .skipTrack: return String(localized: "settings.playback.systemControls.mode.skipTrack")
        }
    }
}

/// Duration for seek operations in system controls.
enum SystemControlsSeekDuration: Int, CaseIterable, Codable {
    case fiveSeconds = 5
    case tenSeconds = 10
    case fifteenSeconds = 15
    case thirtySeconds = 30
    case sixtySeconds = 60

    var displayName: String { "\(rawValue)s" }
    var timeInterval: TimeInterval { TimeInterval(rawValue) }
}

// MARK: - Video Swipe Actions

