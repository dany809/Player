//
//  PlayerWidgetShelf.swift
//  Player
//
//  What the app puts out for its widgets: the song, a few that were played
//  before, and small covers. Part of the app and of the widgets.
//

import Foundation
import Security

struct PlayerWidgetSong: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var artist: String
    /// A small JPEG.
    var cover: Data?
    /// A dark tone of the cover: red, green, blue.
    var tone: [Double] = [0.07, 0.08, 0.14]

    /// Opens the app and plays the song.
    var link: URL? {
        var link = URLComponents(string: "player-music://open")
        link?.queryItems = [URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=" + id)]
        return link?.url
    }
}

struct PlayerWidgetShelf: Codable, Equatable, Sendable {
    /// What plays, or played last.
    var song: PlayerWidgetSong?
    var isPlaying = false
    /// Played before, the newest first.
    var recent: [PlayerWidgetSong] = []

    // MARK: - Where it lies

    static func read() -> PlayerWidgetShelf? {
        let data: Data?
        if let folder = PlayerWidgetPlace.folder {
            data = try? Data(contentsOf: folder.appending(path: "widgets.json"))
        } else {
            data = PlayerWidgetPlace.readKeychain()
        }
        return data.flatMap { try? JSONDecoder().decode(PlayerWidgetShelf.self, from: $0) }
    }

    /// Says whether the widgets can read it.
    @discardableResult
    func write() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        if let folder = PlayerWidgetPlace.folder {
            let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            return (try? data.write(to: folder.appending(path: "widgets.json"), options: options)) != nil
        }
        return PlayerWidgetPlace.writeKeychain(data)
    }
}

/// A place that the app and its widgets both reach. Which one there is depends on
/// how the app was signed, so this looks for what the certificate allows.
enum PlayerWidgetPlace {
    /// The shared folder of an app group, if the app was signed with one.
    static let folder: URL? = {
        let groups = ["group.stream.yattee.app.shared"] + (rights["com.apple.security.application-groups"] as? [String] ?? []).sorted()
        for group in groups {
            if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return folder }
        }
        return nil
    }()

    /// What the certificate allows. It is written down in the app, and the widgets
    /// lie inside of the app.
    private static let rights: [String: Any] = {
        var app = Bundle.main.bundleURL
        if app.pathExtension == "appex" { app = app.deletingLastPathComponent().deletingLastPathComponent() }
        guard let file = try? Data(contentsOf: app.appending(path: "embedded.mobileprovision")),
              let start = file.range(of: Data("<?xml".utf8)),
              let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound..<file.endIndex),
              let list = try? PropertyListSerialization.propertyList(from: file[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return [:] }
        return list["Entitlements"] as? [String: Any] ?? [:]
    }()

    // MARK: - Without a group

    /// Certificates for all apps of a team let these share a keychain.
    private static let keychain: [CFString: Any]? = {
        guard let team = (rights["keychain-access-groups"] as? [String])?.first(where: { $0.hasSuffix(".*") }) else { return nil }
        return [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "com.player.widgets", kSecAttrAccount: "shelf",
            kSecAttrAccessGroup: String(team.dropLast()) + "com.player.shared"
        ]
    }()

    static func readKeychain() -> Data? {
        guard var query = keychain else { return nil }
        query[kSecReturnData] = true
        var found: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }

    static func writeKeychain(_ data: Data) -> Bool {
        guard let query = keychain else { return false }
        let new: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, new as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(new) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }
}
