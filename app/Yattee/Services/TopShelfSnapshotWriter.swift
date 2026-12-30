//
//  TopShelfSnapshotWriter.swift
//  Yattee
//
//  Builds Top Shelf snapshots from app data and persists them to the App Group
//  UserDefaults suite so the tvOS Top Shelf extension can read them without
//  touching SwiftData. No-op on non-tvOS platforms.
//

import Foundation
import SwiftData

@MainActor
enum TopShelfSnapshotWriter {

    /// Re-writes the snapshot sections from current app data.
    /// Call on app launch and after bookmark/watch mutations.
    static func writeAll(dataManager: DataManager?, settingsManager: SettingsManager? = nil) {
    }

    /// Registers NotificationCenter observers so bookmark/history changes
    /// elsewhere in the app keep the snapshot in sync. Idempotent.
    static func startObserving(dataManager: DataManager?) {
    }

    static func writeContinueWatching(dataManager: DataManager?) {
    }

    static func writeBookmarks(dataManager: DataManager?) {
    }

}
