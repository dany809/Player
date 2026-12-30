//
//  SettingsManager+Home.swift
//  Player
//

import Foundation

extension SettingsManager {
    /// Number of items to show in each home section. Default is 5.
    /// Shelves scroll sideways, so they hold more than a list would.
    static let defaultHomeSectionItemsLimit = 12

    var homeSectionItemsLimit: Int {
        get {
            if let cached = _homeSectionItemsLimit { return cached }
            return integer(for: .homeSectionItemsLimit, default: Self.defaultHomeSectionItemsLimit)
        }
        set {
            _homeSectionItemsLimit = newValue
            set(newValue, for: .homeSectionItemsLimit)
        }
    }
}
