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
        let fitting = recents.filter { fits(text, $0) }
        return Array((fitting.isEmpty ? recents : fitting).prefix(limit))
    }

    static func fits(_ text: String, _ recent: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).allSatisfy { recent.localizedStandardContains($0) }
    }
}
