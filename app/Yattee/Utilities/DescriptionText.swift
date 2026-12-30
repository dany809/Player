//
//  DescriptionText.swift
//  Yattee
//
//  Utilities for parsing and formatting video description text with clickable links and timestamps.
//

import Foundation
import SwiftUI
import UIKit

// MARK: - Description Text Utilities

enum DescriptionText {
    /// Creates an attributed string with clickable URLs and timestamps.
    /// Timestamps are converted to `yattee-seek://SECONDS` URLs.
    static func attributed(_ text: String, linkColor: Color = .accentColor) -> AttributedString {
        var attributedString = AttributedString(text)

        // URL regex pattern
        let urlPattern = #"https?://[^\s<>\"\']+"#

        if let regex = try? NSRegularExpression(pattern: urlPattern, options: []) {
            let nsRange = NSRange(text.startIndex..., in: text)
            let matches = regex.matches(in: text, options: [], range: nsRange)

            for match in matches {
                guard let range = Range(match.range, in: text),
                      let attributedRange = Range(range, in: attributedString),
                      let url = URL(string: String(text[range])) else {
                    continue
                }

                attributedString[attributedRange].link = url
                attributedString[attributedRange].foregroundColor = linkColor
            }
        }

        // Timestamp pattern: matches formats like 0:00, 00:00, 0:00:00, 00:00:00
        // Must be at word boundary (not part of a larger number sequence)
        let timestampPattern = #"(?<![:\d])(\d{1,2}:\d{2}(?::\d{2})?)(?![:\d])"#

        if let timestampRegex = try? NSRegularExpression(pattern: timestampPattern, options: []) {
            let nsRange = NSRange(text.startIndex..., in: text)
            let matches = timestampRegex.matches(in: text, options: [], range: nsRange)

            for match in matches {
                guard let range = Range(match.range, in: text),
                      let attributedRange = Range(range, in: attributedString) else {
                    continue
                }

                let timestampString = String(text[range])
                guard let seconds = parseTimestamp(timestampString),
                      let url = URL(string: "yattee-seek://\(seconds)") else {
                    continue
                }

                attributedString[attributedRange].link = url
                attributedString[attributedRange].foregroundColor = linkColor
            }
        }

        return attributedString
    }

    /// Parses a timestamp string (MM:SS or H:MM:SS) into total seconds.
    /// Returns nil when a component is out of its valid range (e.g. `1:99`,
    /// `0:60`, `1:99:30`); those strings are matched by the link regex above
    /// but are not valid clock positions, so they must not become seek links.
    /// This mirrors the range validation in `ChapterParser`.
    static func parseTimestamp(_ timestamp: String) -> Int? {
        let components = timestamp.split(separator: ":").compactMap { Int($0) }
        switch components.count {
        case 2: // MM:SS
            let seconds = components[1]
            guard seconds < 60 else { return nil }
            return components[0] * 60 + seconds
        case 3: // H:MM:SS
            let minutes = components[1]
            let seconds = components[2]
            guard minutes < 60, seconds < 60 else { return nil }
            return components[0] * 3600 + minutes * 60 + seconds
        default:
            return nil
        }
    }

    /// URL scheme used for seek timestamps.
    static let seekScheme = "yattee-seek"

    /// Extracts the seconds value from a seek URL, if valid.
    static func seekSeconds(from url: URL) -> Int? {
        guard url.scheme == seekScheme else { return nil }
        return Int(url.host ?? "")
    }
}

// MARK: - OpenURL Action for Seeking

/// Opens `url` in the user's default system browser (Safari on iOS/tvOS,
/// default browser on macOS). Used as the fallback when short-link resolution
/// fails or the destination isn't a URL the app can handle.
@MainActor
private func openInSystemBrowser(_ url: URL) {
    UIApplication.shared.open(url)
    // tvOS has no system browser and no way to tap description links in the
    // first place — this path is unreachable there.
}

extension View {
    /// Adds a URL handler that intercepts timestamp links (seeks the player) and
    /// known content URLs — YouTube video/channel/playlist links and external
    /// video URLs — so they open in-app instead of the browser.
    ///
    /// When the user has enabled "Resolve Short Links" in YouTube Enhancements,
    /// taps on known URL shorteners (bit.ly, tinyurl, t.co, …) whose hosts aren't
    /// themselves routable are resolved asynchronously: if the redirect target is
    /// a supported URL, it's opened in-app; otherwise we fall back to the system
    /// browser with the original URL.
    func handleTimestampLinks(using playerService: PlayerService?) -> some View {
        self.modifier(HandleTimestampLinksModifier(playerService: playerService))
    }
}

private struct HandleTimestampLinksModifier: ViewModifier {
    let playerService: PlayerService?
    @Environment(\.appEnvironment) private var appEnvironment

    func body(content: Content) -> some View {
        let resolveShortLinks = appEnvironment?.settingsManager.resolveShortLinksEnabled ?? false
        return content.environment(\.openURL, OpenURLAction { url in
            if let seconds = DescriptionText.seekSeconds(from: url) {
                Task {
                    await playerService?.seek(to: TimeInterval(seconds))
                }
                return .handled
            }

            let router = URLRouter()

            // What the app can open itself
            if router.route(url) != nil {
                NotificationCenter.default.post(name: .openDescriptionLink, object: url)
                return .handled
            }

            // A short link hides where it goes, so that is looked up first
            if resolveShortLinks && URLShortenerResolver.isShortener(url) {
                Task { @MainActor in
                    guard let resolved = await URLShortenerResolver.resolve(url), router.route(resolved) != nil else {
                        openInSystemBrowser(url)
                        return
                    }
                    NotificationCenter.default.post(name: .openDescriptionLink, object: resolved)
                }
                return .handled
            }

            return .systemAction
        })
    }
}
