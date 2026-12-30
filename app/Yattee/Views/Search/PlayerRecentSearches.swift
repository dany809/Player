//
//  PlayerRecentSearches.swift
//  Player
//
//  Which recent searches to offer while somebody types.
//

import Foundation

enum PlayerRecentSearches {
    /// Those that hold every word typed so far. When none does, the latest ones,
    /// so that the page is never empty.
    static func fitting(_ text: String, in recents: [String], limit: Int = 8) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace)
        let fitting = recents.filter { recent in words.allSatisfy { recent.localizedStandardContains($0) } }
        return Array((fitting.isEmpty ? recents : fitting).prefix(limit))
    }
}
