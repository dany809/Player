//
//  TabBarItem.swift
//  Yattee
//
//  Configurable tab bar item definitions for compact size class navigation.
//

import Foundation

/// Represents a configurable tab bar item for compact width (iPhone, iPad small window).
enum TabBarItem: String, CaseIterable, Codable, Identifiable, Sendable {
    case bookmarks
    case playlists
    case history
    case sources
    case settings
    case continueWatching

    var id: String { rawValue }

    /// Default order for tab bar items.
    static var defaultOrder: [TabBarItem] {
        [.bookmarks, .playlists, .history, .continueWatching, .sources, .settings]
    }

    /// Music-first defaults. Existing custom tab preferences are preserved.
    static var defaultVisibility: [TabBarItem: Bool] {
        [.bookmarks: true, .playlists: true, .history: false, .sources: false, .settings: false, .continueWatching: false]
    }

    /// SF Symbol icon name.
    var icon: String {
        switch self {
        case .bookmarks: "heart.fill"
        case .playlists: "list.bullet.rectangle"
        case .history: "clock"
        case .sources: "server.rack"
        case .settings: "gear"
        case .continueWatching: "play.circle"
        }
    }

    /// Localized display title.
    var localizedTitle: String {
        switch self {
        case .bookmarks: String(localized: "tabBar.item.bookmarks")
        case .playlists: String(localized: "tabBar.item.playlists")
        case .history: String(localized: "tabBar.item.history")
        case .sources: String(localized: "tabBar.item.sources")
        case .settings: String(localized: "tabBar.item.settings")
        case .continueWatching: String(localized: "tabBar.item.continueWatching")
        }
    }
}
