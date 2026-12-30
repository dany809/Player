//
//  LibraryStore.swift
//  Player
//
//  Where the library is kept: favorites, playlists, history and searches.
//  Nothing in here ever deletes one.
//

import Foundation
import SwiftData

enum LibraryStore {
    private static var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("Player", isDirectory: true) }

    /// In the app's own folder. SwiftData itself prefers the shared folder of the
    /// app group, which depends on the certificate the app was signed with:
    /// another certificate, and the library would seem to be empty.
    static var home: URL { folder.appendingPathComponent("library.store") }

    /// Where a library that couldn't be opened is put when one starts over.
    static var asideFolder: URL { folder.appendingPathComponent("Set aside", isDirectory: true) }

    /// Where to open the library. The first time, it is copied from where
    /// earlier versions kept it. Their files stay as they are.
    static func place(_ home: URL = home, before: [URL]? = nil) -> URL {
        guard !exists(home) else { return home }
        let before = before ?? [
            ModelConfiguration(schema: DataManager.schema, cloudKitDatabase: .none).url,
            URL.applicationSupportDirectory.appendingPathComponent("default.store")
        ]
        guard let old = before.first(where: exists) else {
            try? FileManager.default.createDirectory(at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
            return home
        }
        do {
            try copy(old, to: home)
            LoggingService.shared.info("Library copied to the app's own folder", category: .diagnostics, details: "from: \(old.path)")
            return home
        } catch {
            LoggingService.shared.error("The library stays where it was", category: .diagnostics, details: "\(error)")
            return old
        }
    }

    /// Puts a library that doesn't open away, so that a new one can start. Returns where it is now.
    @discardableResult
    static func setAside(_ home: URL = home, in aside: URL = asideFolder, on date: Date = Date()) throws -> URL {
        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let place = aside.appendingPathComponent(name.string(from: date), isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        for file in files(of: home) where exists(file) {
            try FileManager.default.moveItem(at: file, to: place.appendingPathComponent(file.lastPathComponent))
        }
        return place
    }

    // MARK: - Files

    /// SQLite keeps what was written last in a file beside the store.
    private static func files(of store: URL) -> [URL] {
        let folder = store.deletingLastPathComponent(), name = store.lastPathComponent
        let extra = "." + store.deletingPathExtension().lastPathComponent + "_SUPPORT"
        return [name, name + "-wal", name + "-shm", extra].map { folder.appendingPathComponent($0) }
    }

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// The store itself comes last, so that half a copy is never taken for a library.
    private static func copy(_ old: URL, to new: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (from, to) in zip(files(of: old), files(of: new)).reversed() where !from.lastPathComponent.hasSuffix("-shm") {
            guard exists(from) else { continue }
            let half = to.appendingPathExtension("copying")
            try? manager.removeItem(at: half)
            try manager.copyItem(at: from, to: half)
            if exists(to) { try manager.removeItem(at: to) }
            try manager.moveItem(at: half, to: to)
        }
    }
}
