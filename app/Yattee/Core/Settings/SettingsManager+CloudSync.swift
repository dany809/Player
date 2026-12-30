//
//  SettingsManager+CloudSync.swift
//  Yattee
//
//  iCloud sync settings and sync category toggles.
//

import Foundation

extension SettingsManager {
    // MARK: - iCloud Sync Settings

    /// Whether iCloud sync is enabled. When disabled, all data is stored locally only.
    /// Default is false (disabled).
    var iCloudSyncEnabled: Bool {
        get {
            if let cached = _iCloudSyncEnabled { return cached }
            // Only check local defaults for this setting - it should not sync to iCloud
            return localDefaults.bool(forKey: "iCloudSyncEnabled")
        }
        set {
            _iCloudSyncEnabled = newValue
            // Store only in local defaults - this setting should not sync
            localDefaults.set(newValue, forKey: "iCloudSyncEnabled")

            if newValue {
                // When enabling, update last sync time
                updateLastSyncTime()
            }
        }
    }

    /// The last time data was synced with iCloud.
    var lastSyncTime: Date? {
        get {
            if let cached = _lastSyncTime { return cached }
            return localDefaults.object(forKey: "lastSyncTime") as? Date
        }
        set {
            _lastSyncTime = newValue
            localDefaults.set(newValue, forKey: "lastSyncTime")
        }
    }

    /// Updates the last sync time to now.
    func updateLastSyncTime() {
        lastSyncTime = Date()
    }

    // MARK: - iCloud Sync Category Toggles

    /// Whether instances should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncInstances: Bool {
        get {
            if let cached = _syncInstances { return cached }
            // Default to true if not set (for backwards compatibility)
            if localDefaults.object(forKey: "syncInstances") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncInstances")
        }
        set {
            _syncInstances = newValue
            localDefaults.set(newValue, forKey: "syncInstances")
        }
    }

    /// Whether subscriptions should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncSubscriptions: Bool {
        get {
            if let cached = _syncSubscriptions { return cached }
            if localDefaults.object(forKey: "syncSubscriptions") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncSubscriptions")
        }
        set {
            _syncSubscriptions = newValue
            localDefaults.set(newValue, forKey: "syncSubscriptions")
        }
    }

    /// Whether bookmarks should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncBookmarks: Bool {
        get {
            if let cached = _syncBookmarks { return cached }
            if localDefaults.object(forKey: "syncBookmarks") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncBookmarks")
        }
        set {
            _syncBookmarks = newValue
            localDefaults.set(newValue, forKey: "syncBookmarks")
        }
    }

    /// Whether playback history should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncPlaybackHistory: Bool {
        get {
            if let cached = _syncPlaybackHistory { return cached }
            if localDefaults.object(forKey: "syncPlaybackHistory") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncPlaybackHistory")
        }
        set {
            _syncPlaybackHistory = newValue
            localDefaults.set(newValue, forKey: "syncPlaybackHistory")
        }
    }

    /// Whether playlists should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncPlaylists: Bool {
        get {
            if let cached = _syncPlaylists { return cached }
            if localDefaults.object(forKey: "syncPlaylists") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncPlaylists")
        }
        set {
            _syncPlaylists = newValue
            localDefaults.set(newValue, forKey: "syncPlaylists")
        }
    }

    /// Whether settings should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncSettings: Bool {
        get {
            if let cached = _syncSettings { return cached }
            if localDefaults.object(forKey: "syncSettings") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncSettings")
        }
        set {
            _syncSettings = newValue
            localDefaults.set(newValue, forKey: "syncSettings")
        }
    }

    /// Whether media sources (WebDAV only) should be synced to iCloud. Default is true when iCloud sync is enabled.
    /// Note: Local folder sources are never synced as they are device-specific.
    var syncMediaSources: Bool {
        get {
            if let cached = _syncMediaSources { return cached }
            if localDefaults.object(forKey: "syncMediaSources") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncMediaSources")
        }
        set {
            _syncMediaSources = newValue
            localDefaults.set(newValue, forKey: "syncMediaSources")
        }
    }

    /// Whether search history should be synced to iCloud. Default is true when iCloud sync is enabled.
    var syncSearchHistory: Bool {
        get {
            if let cached = _syncSearchHistory { return cached }
            if localDefaults.object(forKey: "syncSearchHistory") == nil {
                return true
            }
            return localDefaults.bool(forKey: "syncSearchHistory")
        }
        set {
            _syncSearchHistory = newValue
            localDefaults.set(newValue, forKey: "syncSearchHistory")
        }
    }

    /// Enables all sync categories. Called when enabling iCloud sync for the first time.
    func enableAllSyncCategories() {
        syncInstances = true
        syncSubscriptions = true
        syncBookmarks = true
        syncPlaybackHistory = true
        syncPlaylists = true
        syncSettings = true
        syncMediaSources = true
        syncSearchHistory = true
    }

    // MARK: - Sync Operations

    /// Syncs local settings to iCloud (called when enabling iCloud sync).
    /// Only syncs if settings sync is enabled.
    func syncToiCloud() {
        guard syncSettings else { return }

        // Copy all local settings to iCloud
        for key in SettingsKey.allCases {
            // Skip local-only keys (device-specific settings that shouldn't sync)
            if key.isLocalOnly {
                continue
            }

            let pKey = platformKey(key)
            if let value = localDefaults.object(forKey: pKey) {
                ubiquitousStore.set(value, forKey: pKey)
            }
        }
        ubiquitousStore.synchronize()
        updateLastSyncTime()
    }

    /// Replaces local settings with iCloud data (called when enabling iCloud sync).
    /// Only replaces if settings sync is enabled.
    func replaceWithiCloudData() {
        guard syncSettings else { return }

        ubiquitousStore.synchronize()

        // Copy all iCloud settings to local defaults
        for key in SettingsKey.allCases {
            // Skip local-only keys (device-specific settings that shouldn't sync)
            if key.isLocalOnly {
                continue
            }

            let pKey = platformKey(key)
            if let value = ubiquitousStore.object(forKey: pKey) {
                localDefaults.set(value, forKey: pKey)
            }
        }

        clearCache()
        updateLastSyncTime()

        Self.applyTheme(theme)
    }

    /// Refreshes settings from iCloud by copying iCloud values to local storage.
    /// When `changedKeys` is provided (from the notification), only those keys are synced.
    func refreshFromiCloud(changedKeys: Set<String>? = nil) {
        guard syncSettings else { return }

        // Copy settings from iCloud to local defaults
        for key in SettingsKey.allCases {
            // Skip local-only keys (device-specific settings that shouldn't sync)
            if key.isLocalOnly {
                continue
            }

            let pKey = platformKey(key)

            // If we have a changed-keys set, skip keys that didn't change
            if let changedKeys, !changedKeys.contains(pKey) {
                continue
            }

            if let value = ubiquitousStore.object(forKey: pKey) {
                localDefaults.set(value, forKey: pKey)
            }
        }

        // Clear caches to force re-read from local storage
        clearCache()

        // Re-apply the theme in case it was among the synced changes —
        // it is enforced at the window level, not via SwiftUI state.
        Self.applyTheme(theme)
    }
}
