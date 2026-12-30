//
//  SavedChoices.swift
//  Yattee
//
//  Reads saved lists of tabs, shortcuts and sections, and leaves out the ones
//  the app no longer has. Decoding such a list as it is fails as a whole when
//  one entry is unknown, and the person's own order would be gone.
//

import Foundation

enum SavedChoices {
    static func list<Item: Decodable>(_ type: Item.Type, from data: Data) -> [Item]? {
        try? JSONDecoder().decode([Entry<Item>].self, from: data).compactMap { entry in
            if case .item(let item) = entry { item } else { nil }
        }
    }

    /// A dictionary with keys like these is saved as a list: key, value, key, value.
    static func switches<Item: Decodable & Hashable>(_ type: Item.Type, from data: Data) -> [Item: Bool]? {
        guard let entries = try? JSONDecoder().decode([Entry<Item>].self, from: data) else { return nil }
        var switches: [Item: Bool] = [:]
        for (key, value) in zip(entries, entries.dropFirst()) {
            if case .item(let item) = key, case .isOn(let isOn) = value { switches[item] = isOn }
        }
        return switches
    }

    private enum Entry<Item: Decodable>: Decodable {
        case item(Item)
        case isOn(Bool)
        case unknown

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let isOn = try? container.decode(Bool.self) {
                self = .isOn(isOn)
            } else if let item = try? container.decode(Item.self) {
                self = .item(item)
            } else {
                self = .unknown
            }
        }
    }
}
