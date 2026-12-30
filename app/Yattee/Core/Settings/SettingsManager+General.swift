//
//  SettingsManager+General.swift
//  Yattee
//
//  General settings: theme, feed, queue, notifications, privacy, user agent, links.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension SettingsManager {
    // MARK: - Theme Settings

    var theme: AppTheme {
        get {
            if let cached = _theme { return cached }
            #if os(iOS)
            return AppTheme(rawValue: string(for: .theme) ?? "") ?? .dark
            #else
            return AppTheme(rawValue: string(for: .theme) ?? "") ?? .system
            #endif
        }
        set {
            _theme = newValue
            set(newValue.rawValue, for: .theme)
            Self.applyTheme(newValue)
        }
    }

    /// Forces the theme onto the platform windows directly. SwiftUI's
    /// `.preferredColorScheme` fails to revert from dark back to light/system
    /// while a sheet is presented, and on macOS it never covered secondary
    /// window scenes (Settings), so the override is applied at the
    /// UIKit/AppKit level instead.
    static func applyTheme(_ theme: AppTheme) {
        #if os(iOS)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = theme.userInterfaceStyle
            }
        }
        #elseif os(macOS)
        NSApp.appearance = theme.appearance
        #endif
    }

    var accentColor: AccentColor {
        get {
            if let cached = _accentColor { return cached }
            return AccentColor(rawValue: string(for: .accentColor) ?? "") ?? .default
        }
        set {
            _accentColor = newValue
            set(newValue.rawValue, for: .accentColor)
        }
    }

    var customAccentColor: Color {
        get {
            let hex = _customAccentColor ?? string(for: .customAccentColor) ?? ""
            return Color(hex: hex) ?? AccentColor.default.color
        }
        set {
            let hex = newValue.toHexString()
            _customAccentColor = hex
            set(hex, for: .customAccentColor)
        }
    }

    /// Whether the user picked a separate accent color for dark mode.
    var useSeparateDarkAccentColor: Bool {
        get {
            if let cached = _useSeparateDarkAccentColor { return cached }
            return bool(for: .useSeparateDarkAccentColor, default: false)
        }
        set {
            _useSeparateDarkAccentColor = newValue
            set(newValue, for: .useSeparateDarkAccentColor)
        }
    }

    /// Accent color choice for dark mode. Falls back to the light selection until explicitly set.
    var accentColorDark: AccentColor {
        get {
            if let cached = _accentColorDark { return cached }
            if let raw = string(for: .accentColorDark), let value = AccentColor(rawValue: raw) {
                return value
            }
            return accentColor
        }
        set {
            _accentColorDark = newValue
            set(newValue.rawValue, for: .accentColorDark)
        }
    }

    /// Custom accent color for dark mode. Falls back to the light custom color until explicitly set.
    var customAccentColorDark: Color {
        get {
            if let hex = _customAccentColorDark ?? string(for: .customAccentColorDark),
               let color = Color(hex: hex) {
                return color
            }
            return customAccentColor
        }
        set {
            let hex = newValue.toHexString()
            _customAccentColorDark = hex
            set(hex, for: .customAccentColorDark)
        }
    }

    /// Light (or shared) accent color, resolving `.custom` to the user-picked value.
    private var resolvedLightAccentColor: Color {
        #if os(iOS)
        // The default accent is the color of the song in focus.
        if accentColor == .default { return PlayerAmbience.shared.tint }
        #endif
        return accentColor == .custom ? customAccentColor : accentColor.color
    }

    /// Dark accent color, resolving `.custom` to the user-picked value.
    private var resolvedDarkAccentColor: Color {
        #if os(iOS)
        if accentColorDark == .default { return PlayerAmbience.shared.tint }
        #endif
        return accentColorDark == .custom ? customAccentColorDark : accentColorDark.color
    }

    /// The effective accent color. When a separate dark color is enabled this is a
    /// dynamic platform color that resolves per trait environment, so all consumers
    /// (root tint and direct readers) adapt to light/dark automatically.
    var resolvedAccentColor: Color {
        #if os(tvOS)
        // tvOS keeps the system default accent; user-picked colors (possibly
        // synced from iOS via iCloud) must never override it.
        return .accentColor
        #else
        let light = resolvedLightAccentColor
        guard useSeparateDarkAccentColor else { return light }
        let dark = resolvedDarkAccentColor
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(isDark ? dark : light)
        }))
        #else
        return Color(uiColor: UIColor { traits in
            UIColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
        #endif
        #endif
    }

    // MARK: - App Icon Settings

    var appIcon: AppIcon {
        get {
            if let cached = _appIcon { return cached }
            guard let rawValue = localDefaults.string(forKey: "appIcon"),
                  let icon = AppIcon(rawValue: rawValue) else {
                return .default
            }
            return icon
        }
        set {
            _appIcon = newValue
            localDefaults.set(newValue.rawValue, forKey: "appIcon")

            // Apply the icon change
            Task { @MainActor in
                #if os(iOS)
                do {
                    try await UIApplication.shared.setAlternateIconName(newValue.alternateIconName)
                } catch {
                    LoggingService.shared.error("Failed to set alternate icon: \(error)", category: .general)
                }
                #elseif os(macOS)
                SettingsManager.applyMacAppIcon(newValue)
                #endif
            }
        }
    }

    #if os(macOS)
    static func applyMacAppIcon(_ icon: AppIcon) {
        if icon == .default {
            NSApp.applicationIconImage = nil
        } else if let source = NSImage(named: icon.previewImageName) {
            NSApp.applicationIconImage = makeMacIconImage(from: source)
        }
    }

    /// Paints the source image onto a 1024×1024 canvas with the standard macOS
    /// squircle mask and transparent padding so the Dock renders it like a
    /// native app icon.
    private static func makeMacIconImage(from source: NSImage) -> NSImage {
        let canvasSize: CGFloat = 1024
        // macOS icon grid: artwork occupies ~824×824 centered in a 1024 canvas,
        // with a ~185pt corner radius on the masked rect.
        let artworkSize: CGFloat = 824
        let cornerRadius: CGFloat = 185
        let inset = (canvasSize - artworkSize) / 2
        let artworkRect = NSRect(x: inset, y: inset, width: artworkSize, height: artworkSize)

        let image = NSImage(size: NSSize(width: canvasSize, height: canvasSize))
        image.lockFocus()
        let path = NSBezierPath(roundedRect: artworkRect, xRadius: cornerRadius, yRadius: cornerRadius)
        path.addClip()
        source.draw(in: artworkRect,
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0,
                    respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.high.rawValue])
        image.unlockFocus()
        return image
    }
    #endif

    /// Whether to show a checkmark badge on fully watched video thumbnails.
    /// Default is true (enabled).
    var showWatchedCheckmark: Bool {
        get {
            if let cached = _showWatchedCheckmark { return cached }
            return bool(for: .showWatchedCheckmark, default: true)
        }
        set {
            _showWatchedCheckmark = newValue
            set(newValue, for: .showWatchedCheckmark)
        }
    }

    /// Whether the account switcher is offered outside Settings — the toolbar
    /// menus, the tvOS buttons, the macOS sidebar row. The switcher on the
    /// accounts settings screen stays regardless: it is where this is turned
    /// back on. Default is true (visible).
    var showAccountPickers: Bool {
        get {
            if let cached = _showAccountPickers { return cached }
            return bool(for: .showAccountPickers, default: true)
        }
        set {
            _showAccountPickers = newValue
            set(newValue, for: .showAccountPickers)
        }
    }

    // MARK: - Custom User-Agent

    /// Returns the current effective User-Agent string.
    /// If randomize per request is enabled, generates a new random UA.
    /// Otherwise, returns the stored custom user agent.
    /// This is nonisolated so it can be called from any context.
    nonisolated static func currentUserAgent() -> String {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "randomizeUserAgentPerRequest") {
            return UserAgentGenerator.generateRandom()
        }
        return defaults.string(forKey: "customUserAgent") ?? UserAgentGenerator.defaultUserAgent
    }

    /// The custom User-Agent string used for all HTTP requests.
    /// This setting is stored locally only and not synced to iCloud.
    var customUserAgent: String {
        get {
            if let cached = _customUserAgent { return cached }
            // Only read from local defaults - never sync this setting
            return localDefaults.string(forKey: "customUserAgent") ?? UserAgentGenerator.defaultUserAgent
        }
        set {
            _customUserAgent = newValue
            // Store only in local defaults - this setting should not sync
            localDefaults.set(newValue, forKey: "customUserAgent")
        }
    }

    /// Randomizes the custom User-Agent to a new random value.
    func randomizeUserAgent() {
        customUserAgent = UserAgentGenerator.generateRandom()
    }

    /// Whether to generate a new random User-Agent for each HTTP request.
    /// When enabled, customUserAgent is ignored and a fresh random UA is used per request.
    /// This setting is stored locally only and not synced to iCloud.
    var randomizeUserAgentPerRequest: Bool {
        get {
            if let cached = _randomizeUserAgentPerRequest { return cached }
            return localDefaults.bool(forKey: "randomizeUserAgentPerRequest")
        }
        set {
            _randomizeUserAgentPerRequest = newValue
            localDefaults.set(newValue, forKey: "randomizeUserAgentPerRequest")
        }
    }

    // MARK: - Queue Settings

    /// Whether the queue feature is enabled. Default is true.
    /// When disabled, tapping videos plays them directly without queue options.
    var queueEnabled: Bool {
        get {
            if let cached = _queueEnabled { return cached }
            // Default to true if not set
            let value: Bool
            if localDefaults.object(forKey: "queueEnabled") == nil {
                value = true
            } else {
                value = localDefaults.bool(forKey: "queueEnabled")
            }
            _queueEnabled = value  // Cache on first read
            return value
        }
        set {
            _queueEnabled = newValue
            localDefaults.set(newValue, forKey: "queueEnabled")
        }
    }

    /// Whether auto-play next video in queue is enabled. Default is true.
    /// When enabled, the next video in queue plays automatically when current video ends.
    var queueAutoPlayNext: Bool {
        get {
            if let cached = _queueAutoPlayNext { return cached }
            // Default to true if not set
            if localDefaults.object(forKey: "queueAutoPlayNext") == nil {
                return true
            }
            return localDefaults.bool(forKey: "queueAutoPlayNext")
        }
        set {
            _queueAutoPlayNext = newValue
            localDefaults.set(newValue, forKey: "queueAutoPlayNext")
        }
    }

    /// Countdown duration in seconds before auto-playing next video. Default is 5.
    /// Range: 1-15 seconds. On iOS songs follow each other without one, unless it is set.
    var queueAutoPlayCountdown: Int {
        get {
            if let cached = _queueAutoPlayCountdown { return cached }
            // Default to 5 if not set
            if localDefaults.object(forKey: "queueAutoPlayCountdown") == nil {
                #if os(iOS)
                return 0
                #else
                return 5
                #endif
            }
            return localDefaults.integer(forKey: "queueAutoPlayCountdown")
        }
        set {
            // Clamp to valid range
            #if os(iOS)
            let clamped = max(0, min(15, newValue))
            #else
            let clamped = max(1, min(15, newValue))
            #endif
            _queueAutoPlayCountdown = clamped
            localDefaults.set(clamped, forKey: "queueAutoPlayCountdown")
        }
    }

    // MARK: - Clipboard

    /// Whether to detect video URLs from clipboard when app becomes active.
    /// Only applies to external site URLs (not YouTube). Default is false.
    var clipboardURLDetectionEnabled: Bool {
        get {
            if let cached = _clipboardURLDetectionEnabled { return cached }
            // Default to false
            let value = localDefaults.object(forKey: "clipboardURLDetectionEnabled") as? Bool
            return value ?? false
        }
        set {
            _clipboardURLDetectionEnabled = newValue
            localDefaults.set(newValue, forKey: "clipboardURLDetectionEnabled")
        }
    }

    // MARK: - Privacy Settings

    /// Whether incognito mode is enabled. When enabled, watch history is not recorded.
    /// This is a local-only setting (not synced to iCloud). Default is false.
    var incognitoModeEnabled: Bool {
        get {
            if let cached = _incognitoModeEnabled { return cached }
            let value = localDefaults.object(forKey: "incognitoModeEnabled") as? Bool
            return value ?? false
        }
        set {
            _incognitoModeEnabled = newValue
            localDefaults.set(newValue, forKey: "incognitoModeEnabled")
        }
    }

    /// Number of days after which watch history entries are automatically deleted.
    /// Set to 0 to disable auto-deletion. Default is 90 days.
    static let defaultHistoryRetentionDays = 90

    var historyRetentionDays: Int {
        get {
            if let cached = _historyRetentionDays { return cached }
            if localDefaults.object(forKey: "historyRetentionDays") == nil {
                return Self.defaultHistoryRetentionDays
            }
            return localDefaults.integer(forKey: "historyRetentionDays")
        }
        set {
            _historyRetentionDays = newValue
            localDefaults.set(newValue, forKey: "historyRetentionDays")
        }
    }

    /// Whether to save watch history entries. Default is true.
    /// When disabled, new watch history entries won't be saved. Existing entries remain visible.
    /// Incognito mode overrides this setting.
    var saveWatchHistory: Bool {
        get {
            if let cached = _saveWatchHistory { return cached }
            if localDefaults.object(forKey: "saveWatchHistory") == nil {
                return true
            }
            let value = localDefaults.bool(forKey: "saveWatchHistory")
            _saveWatchHistory = value
            return value
        }
        set {
            _saveWatchHistory = newValue
            localDefaults.set(newValue, forKey: "saveWatchHistory")
        }
    }

    /// Whether to save recent search queries. Default is true.
    /// When disabled, new search queries won't be saved. Existing entries remain visible.
    /// Incognito mode overrides this setting.
    var saveRecentSearches: Bool {
        get {
            if let cached = _saveRecentSearches { return cached }
            if localDefaults.object(forKey: "saveRecentSearches") == nil {
                return true
            }
            let value = localDefaults.bool(forKey: "saveRecentSearches")
            _saveRecentSearches = value
            return value
        }
        set {
            _saveRecentSearches = newValue
            localDefaults.set(newValue, forKey: "saveRecentSearches")
        }
    }

    /// Whether to save recently visited playlists. Default is true.
    /// When disabled, new playlist visits won't be saved. Existing entries remain visible.
    /// Incognito mode overrides this setting.
    var saveRecentPlaylists: Bool {
        get {
            if let cached = _saveRecentPlaylists { return cached }
            if localDefaults.object(forKey: "saveRecentPlaylists") == nil {
                return true
            }
            let value = localDefaults.bool(forKey: "saveRecentPlaylists")
            _saveRecentPlaylists = value
            return value
        }
        set {
            _saveRecentPlaylists = newValue
            localDefaults.set(newValue, forKey: "saveRecentPlaylists")
        }
    }

    /// Number of search queries to keep in history. Default is 25.
    var searchHistoryLimit: Int {
        get {
            if let cached = _searchHistoryLimit { return cached }
            let value = localDefaults.integer(forKey: "searchHistoryLimit")
            return value > 0 ? value : 25  // Default to 25
        }
        set {
            _searchHistoryLimit = newValue
            localDefaults.set(newValue, forKey: "searchHistoryLimit")
        }
    }

    // MARK: - Handoff Settings

    /// Whether Apple Handoff is enabled on this device. Default is false.
    /// When enabled, the app broadcasts its current activity for continuation on other devices.
    /// This is a local-only setting (not synced to iCloud).
    var handoffEnabled: Bool {
        get {
            if let cached = _handoffEnabled { return cached }
            // Default to false if not set
            if localDefaults.object(forKey: "handoffEnabled") == nil {
                return false
            }
            return localDefaults.bool(forKey: "handoffEnabled")
        }
        set {
            _handoffEnabled = newValue
            localDefaults.set(newValue, forKey: "handoffEnabled")
        }
    }

    // MARK: - Sharing Settings

    /// Whether share links to YouTube videos point at the active instance's
    /// web watch page instead of youtube.com. Default is true.
    /// Videos the active instance can't serve keep their original URL.
    /// This is a local-only setting (not synced to iCloud).
    var privacyFrontendSharingEnabled: Bool {
        get {
            if let cached = _privacyFrontendSharingEnabled { return cached }
            // Default to true if not set
            if localDefaults.object(forKey: "privacyFrontendSharingEnabled") == nil {
                return true
            }
            return localDefaults.bool(forKey: "privacyFrontendSharingEnabled")
        }
        set {
            _privacyFrontendSharingEnabled = newValue
            localDefaults.set(newValue, forKey: "privacyFrontendSharingEnabled")
        }
    }

    // MARK: - Link Action Settings

    /// Default action when opening links from share extension or URL schemes.
    /// Options: Open (play), Download, Ask every time. Default is "open".
    /// This is a local-only setting (not synced to iCloud).
    var defaultLinkAction: DefaultLinkAction {
        get {
            if let cached = _defaultLinkAction { return cached }
            guard let rawValue = localDefaults.string(forKey: "defaultLinkAction"),
                  let action = DefaultLinkAction(rawValue: rawValue) else {
                return .open
            }
            return action
        }
        set {
            _defaultLinkAction = newValue
            localDefaults.set(newValue.rawValue, forKey: "defaultLinkAction")
        }
    }

    /// Whether URL scheme actions that change saved state (queue, bookmark,
    /// download, subscribe) run without asking first. Off by default: any web
    /// page can open a yattee:// link. Local-only, like `defaultLinkAction`.
    var linkActionsRunWithoutConfirmation: Bool {
        get {
            if let cached = _linkActionsRunWithoutConfirmation { return cached }
            return localDefaults.bool(forKey: "linkActionsRunWithoutConfirmation")
        }
        set {
            _linkActionsRunWithoutConfirmation = newValue
            localDefaults.set(newValue, forKey: "linkActionsRunWithoutConfirmation")
        }
    }

    // MARK: - Video Tap Actions (iOS/macOS only)

    #if !os(tvOS)
    /// Action to perform when tapping on video thumbnails. Default is playVideo.
    var thumbnailTapAction: VideoTapAction {
        get {
            if let cached = _thumbnailTapAction { return cached }
            guard let rawValue = localDefaults.string(forKey: "thumbnailTapAction"),
                  let action = VideoTapAction(rawValue: rawValue) else {
                return .playVideo
            }
            return action
        }
        set {
            _thumbnailTapAction = newValue
            localDefaults.set(newValue.rawValue, forKey: "thumbnailTapAction")
        }
    }

    /// Action to perform when tapping on video text area (title/author/metadata). Default is openInfo.
    var textAreaTapAction: VideoTapAction {
        get {
            if let cached = _textAreaTapAction { return cached }
            guard let rawValue = localDefaults.string(forKey: "textAreaTapAction"),
                  let action = VideoTapAction(rawValue: rawValue) else {
                #if os(iOS)
                return .playVideo
                #else
                return .openInfo
                #endif
            }
            return action
        }
        set {
            _textAreaTapAction = newValue
            localDefaults.set(newValue.rawValue, forKey: "textAreaTapAction")
        }
    }

    /// Where the video info view shows its actions. Default is the toolbar.
    var videoInfoActionsLayout: VideoInfoActionsLayout {
        get {
            if let cached = _videoInfoActionsLayout { return cached }
            guard let rawValue = localDefaults.string(forKey: "videoInfoActionsLayout"),
                  let layout = VideoInfoActionsLayout(rawValue: rawValue) else {
                return .toolbar
            }
            return layout
        }
        set {
            _videoInfoActionsLayout = newValue
            localDefaults.set(newValue.rawValue, forKey: "videoInfoActionsLayout")
        }
    }

    /// Action pinned to the video info toolbar (toolbar layout only). Default is download
    /// because the hero thumbnail already plays on tap.
    var videoInfoPrimaryAction: VideoInfoPrimaryAction {
        get {
            if let cached = _videoInfoPrimaryAction { return cached }
            guard let rawValue = localDefaults.string(forKey: "videoInfoPrimaryAction"),
                  let action = VideoInfoPrimaryAction(rawValue: rawValue) else {
                return .download
            }
            return action
        }
        set {
            _videoInfoPrimaryAction = newValue
            localDefaults.set(newValue.rawValue, forKey: "videoInfoPrimaryAction")
        }
    }
    #endif

    // MARK: - Video Tap Action (tvOS only)

    #if os(tvOS)
    /// Action to perform when clicking a video cell on tvOS. Default is openInfo.
    var tvOSVideoTapAction: VideoTapAction {
        get {
            if let cached = _tvOSVideoTapAction { return cached }
            guard let rawValue = localDefaults.string(forKey: "tvOSVideoTapAction"),
                  let action = VideoTapAction(rawValue: rawValue) else {
                return .openInfo
            }
            return action
        }
        set {
            _tvOSVideoTapAction = newValue
            localDefaults.set(newValue.rawValue, forKey: "tvOSVideoTapAction")
        }
    }
    #endif

    // MARK: - Onboarding

    /// Whether onboarding has been completed on this device.
    /// This is a local-only setting (not synced to iCloud) so each device shows onboarding once.
    var onboardingCompleted: Bool {
        get { localDefaults.bool(forKey: SettingsKey.onboardingCompleted.rawValue) }
        set { localDefaults.set(newValue, forKey: SettingsKey.onboardingCompleted.rawValue) }
    }
}
