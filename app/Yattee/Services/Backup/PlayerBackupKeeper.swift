//
//  PlayerBackupKeeper.swift
//  Player
//
//  Remembers this iPhone's backup code, keeps the backup up to date, and puts
//  a copy of the library aside every day.
//

import Foundation

@MainActor @Observable
final class PlayerBackupKeeper {
    static let shared = PlayerBackupKeeper()
    private static let safe = KeychainCredentialStore(service: "com.player.backup")
    private enum Key { static let last = "player.backup.last", updates = "player.backup.updates", print = "player.backup.print" }

    private(set) var code: PlayerBackupCode?
    /// When the server got the last one.
    private(set) var last: Date?
    private(set) var isBusy = false
    var updatesDaily: Bool { didSet { UserDefaults.standard.set(updatesDaily, forKey: Key.updates) } }

    private init() {
        code = Self.safe.value(forKey: "code").flatMap { PlayerBackupCode($0) }
        last = UserDefaults.standard.object(forKey: Key.last) as? Date
        updatesDaily = UserDefaults.standard.object(forKey: Key.updates) as? Bool ?? true
    }

    // MARK: - With a code

    /// Makes a backup, or brings the one there is up to date. The code stays.
    func save(_ environment: AppEnvironment) async throws {
        isBusy = true
        defer { isBusy = false }
        let code = code ?? PlayerBackupCode(), backup = environment.makeBackup()
        try await PlayerBackupServer.save(try backup.data(), with: try await code.keys())
        remember(code)
        UserDefaults.standard.set(Self.print(backup), forKey: Key.print)
    }

    func load(_ code: PlayerBackupCode) async throws -> PlayerBackup {
        isBusy = true
        defer { isBusy = false }
        return try PlayerBackup.read(try await PlayerBackupServer.load(with: try await code.keys()))
    }

    /// The code of a backup that was put back is this iPhone's code from then on.
    func remember(_ code: PlayerBackupCode) {
        self.code = code
        _ = Self.safe.set(code.signs, forKey: "code", synchronizable: false)
        last = Date()
        UserDefaults.standard.set(last, forKey: Key.last)
    }

    func erase() async throws {
        guard let code else { return }
        isBusy = true
        defer { isBusy = false }
        try await PlayerBackupServer.erase(with: try await code.keys())
        self.code = nil
        last = nil
        _ = Self.safe.delete(key: "code")
        UserDefaults.standard.removeObject(forKey: Key.last)
    }

    /// Changes when favorites, playlists or settings do.
    private static func print(_ backup: PlayerBackup) -> String {
        var backup = backup
        backup.made = .distantPast
        var hash: UInt64 = 5381
        for byte in (try? backup.data()) ?? Data() { hash = hash &* 33 &+ UInt64(byte) }
        return String(hash, radix: 16)
    }

    // MARK: - By itself

    /// Called when the app opens: a copy on this iPhone, and the one on the server.
    func keepUp(_ environment: AppEnvironment) {
        guard environment.dataManager.storeProblem == nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(12))
            let backup = environment.makeBackup()
            guard !backup.isEmpty else { return }
            Self.copy(backup)
            guard updatesDaily, code != nil, last.map({ $0.timeIntervalSinceNow < -20 * 3600 }) ?? true, !isBusy,
                  Self.print(backup) != UserDefaults.standard.string(forKey: Key.print) else { return }
            try? await save(environment)
        }
    }

    struct Copy: Identifiable, Sendable {
        var id: URL { file }
        let file: URL
        let date: Date
    }

    private static var folder: URL { .applicationSupportDirectory.appending(path: "Player/Copies", directoryHint: .isDirectory) }

    /// The copies on this iPhone, the newest first.
    static var copies: [Copy] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.map { file in
            Copy(file: file, date: (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }.sorted { $0.date > $1.date }
    }

    /// One a day, and the last five.
    private static func copy(_ backup: PlayerBackup) {
        let copies = copies
        guard copies.first.map({ $0.date.timeIntervalSinceNow < -20 * 3600 }) ?? true, let data = try? backup.data() else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = Date().formatted(.iso8601.year().month().day())
        guard (try? data.write(to: folder.appending(path: name + ".json"), options: .atomic)) != nil else { return }
        for old in copies.dropFirst(4) { try? FileManager.default.removeItem(at: old.file) }
    }
}
