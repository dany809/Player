//
//  PlayerWidgetShelf.swift
//  Player
//
//  What the app puts out for its widgets: the song, a few that were played
//  before, and small covers. Part of the app and of the widgets.
//

import CryptoKit
import Foundation
import Network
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
    /// When the app put it out.
    var date: Date?

    init() {}

    init?(_ data: Data?) {
        guard let data, let shelf = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = shelf
    }

    var data: Data? { try? JSONEncoder().encode(self) }
}

/// A place that the app and its widgets both reach. Which one there is depends on
/// how the app was signed: a shared folder, a shared keychain, or nothing at all.
/// Then the app hands the shelf over itself, for a moment after each change.
enum PlayerWidgetPlace {
    static func write(_ data: Data) {
        if let folder {
            try? data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            writeKeychain(data)
            PlayerWidgetCounter.offer(data)
        }
    }

    /// For the widgets: the newest shelf that they can get.
    static func read() async -> PlayerWidgetShelf? {
        if let folder { return PlayerWidgetShelf(try? Data(contentsOf: folder.appending(path: name))) }
        // The widgets keep a copy of their own, for when the app isn't there to ask.
        let copy = URL.cachesDirectory.appending(path: name)
        if let asked = await PlayerWidgetCounter.ask(), let shelf = PlayerWidgetShelf(asked) {
            try? asked.write(to: copy, options: .atomic)
            return shelf
        }
        return [PlayerWidgetShelf(readKeychain()), PlayerWidgetShelf(try? Data(contentsOf: copy))]
            .compactMap { $0 }.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    private static let name = "widgets.json"

    // MARK: - A shared folder

    private static let folder: URL? = {
        let groups = ["group.stream.yattee.app.shared"] + (rights["com.apple.security.application-groups"] as? [String] ?? []).sorted()
        for group in groups {
            if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return folder }
        }
        return nil
    }()

    /// The app, also when the widgets ask. They lie inside of it.
    static let app: URL = {
        let bundle = Bundle.main.bundleURL
        return bundle.pathExtension == "appex" ? bundle.deletingLastPathComponent().deletingLastPathComponent() : bundle
    }()

    /// What the certificate allows, as it is written down in the app.
    private static let rights: [String: Any] = {
        guard let file = try? Data(contentsOf: app.appending(path: "embedded.mobileprovision")),
              let start = file.range(of: Data("<?xml".utf8)),
              let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound..<file.endIndex),
              let list = try? PropertyListSerialization.propertyList(from: file[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return [:] }
        return list["Entitlements"] as? [String: Any] ?? [:]
    }()

    // MARK: - A shared keychain

    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "com.player.widgets", kSecAttrAccount: "shelf"
    ]

    /// Many tools sign everything with what the certificate says, word for word. Then
    /// the group for all apps of the team is one that the widgets have as well.
    private static let keychains: [String] = (rights["keychain-access-groups"] as? [String] ?? [])
        .filter { $0.hasSuffix(".*") }
        .flatMap { [$0, String($0.dropLast()) + "com.player.shared"] }

    private static func readKeychain() -> Data? {
        // Looks in every group that the signature allows
        let query = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { _, new in new }
        var found: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }

    private static func writeKeychain(_ data: Data) {
        SecItemDelete(item as CFDictionary)
        let new = item.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { _, new in new }
        for group in keychains where SecItemAdd(new.merging([kSecAttrAccessGroup: group]) { _, new in new } as CFDictionary, nil) == errSecSuccess { return }
        SecItemAdd(new as CFDictionary, nil)
    }
}

/// Hands the shelf over inside of this phone, when the signature lets the app and its
/// widgets share nothing. Only they know the word that opens it.
enum PlayerWidgetCounter {
    private static let port: NWEndpoint.Port = 47_813
    /// The folder that iOS put this copy of the app into. Other apps don't know its name.
    private static let word = Data(SHA256.hash(data: Data(("widgets " + PlayerWidgetPlace.app.deletingLastPathComponent().lastPathComponent).utf8)))

    // MARK: - The app

    private static let queue = DispatchQueue(label: "player.widgets")
    nonisolated(unsafe) private static var listener: NWListener?
    nonisolated(unsafe) private static var offered = Data()
    nonisolated(unsafe) private static var offers = 0

    /// Open for a moment, which is when iOS lets the widgets ask.
    static func offer(_ data: Data) {
        queue.async {
            offered = data
            offers += 1
            let offer = offers
            if listener == nil { open() }
            queue.asyncAfter(deadline: .now() + 20) {
                guard offer == offers else { return }
                listener?.cancel()
                listener = nil
            }
        }
    }

    private static func open() {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        guard let new = try? NWListener(using: parameters) else { return }
        new.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: word.count, maximumLength: word.count) { said, _, _, _ in
                guard said == word else { return connection.cancel() }
                connection.send(content: offered, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    queue.asyncAfter(deadline: .now() + 2) { connection.cancel() }
                })
            }
        }
        // iOS takes it away from an app that sleeps
        new.stateUpdateHandler = { state in
            if case .failed = state, listener === new { listener = nil }
        }
        new.start(queue: queue)
        listener = new
    }

    // MARK: - The widgets

    /// Answers with nothing soon when the app isn't there.
    static func ask() async -> Data? {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(host: .ipv4(.loopback), port: port, using: .tcp)
            let answer = Answer { data in
                connection.cancel()
                continuation.resume(returning: data)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: word, completion: .contentProcessed { _ in })
                    answer.read(from: connection)
                case .waiting, .failed: answer.end(nil)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 4) { answer.end(nil) }
        }
    }

    /// Everything happens on the one queue.
    private final class Answer: @unchecked Sendable {
        private var data = Data()
        private var done: ((Data?) -> Void)?

        init(_ done: @escaping (Data?) -> Void) { self.done = done }

        func read(from connection: NWConnection) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 17) { [self] more, _, isOver, error in
                if let more { data += more }
                // The covers are small, so this is never much.
                if isOver { end(data) } else if error != nil || data.count > 4_000_000 { end(nil) } else { read(from: connection) }
            }
        }

        func end(_ data: Data?) {
            done?(data)
            done = nil
        }
    }
}
