//
//  AppTab.swift
//  Player
//

import Foundation

/// The tabs at the bottom.
enum AppTab: String, CaseIterable, Identifiable {
    case home, bookmarks, playlists, search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: String(localized: "tabs.home")
        case .bookmarks: String(localized: "home.bookmarks.title")
        case .playlists: String(localized: "home.playlists.title")
        case .search: String(localized: "tabs.search")
        }
    }

    /// The icon, filled while the tab is open.
    func icon(isOpen: Bool) -> String {
        switch self {
        case .home: isOpen ? "icon.home.fill" : "icon.home"
        case .bookmarks: isOpen ? "icon.heart.fill" : "icon.heart"
        case .playlists: isOpen ? "icon.playlists.fill" : "icon.playlists"
        case .search: "icon.search"
        }
    }
}
