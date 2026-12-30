//
//  DataManager+ChannelNotificationSettings.swift
//  Yattee
//
//  Channel notification settings operations for DataManager.
//

import Foundation
import SwiftData

extension DataManager {
    // MARK: - Channel Notification Settings

    /// Gets the notification settings record for a channel.
    /// - Parameter channelID: The channel ID to get settings for.
    /// - Returns: The settings record, or nil if none exists.
    func channelNotificationSettings(for channelID: String) -> ChannelNotificationSettings? {
        let descriptor = FetchDescriptor<ChannelNotificationSettings>(
            predicate: #Predicate { $0.channelID == channelID }
        )

        do {
            return try modelContext.fetch(descriptor).first
        } catch {
            LoggingService.shared.logCloudKitError("Failed to fetch notification settings", error: error)
            return nil
        }
    }

    /// Gets all channel notification settings.
    /// - Returns: Array of all notification settings records.
    func allChannelNotificationSettings() -> [ChannelNotificationSettings] {
        let descriptor = FetchDescriptor<ChannelNotificationSettings>(
            sortBy: [SortDescriptor(\.channelID)]
        )

        do {
            return try modelContext.fetch(descriptor)
        } catch {
            LoggingService.shared.logCloudKitError("Failed to fetch all notification settings", error: error)
            return []
        }
    }

    /// Gets all notification settings matching a channel ID. The same ID can
    /// exist under multiple source scopes.
    func allChannelNotificationSettings(forChannelID channelID: String) -> [ChannelNotificationSettings] {
        let descriptor = FetchDescriptor<ChannelNotificationSettings>(
            predicate: #Predicate { $0.channelID == channelID }
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    /// Deletes a single notification settings record without queueing a
    /// CloudKit deletion. Used by CloudKitSyncEngine when applying remote deletions.
    func deleteChannelNotificationSettings(_ settings: ChannelNotificationSettings) {
        modelContext.delete(settings)
        save()
    }

    /// Inserts or updates notification settings from CloudKit sync.
    /// - Parameter settings: The notification settings to upsert.
    func upsertChannelNotificationSettings(_ settings: ChannelNotificationSettings) {
        let channelID = settings.channelID
        let descriptor = FetchDescriptor<ChannelNotificationSettings>(
            predicate: #Predicate { $0.channelID == channelID }
        )

        do {
            let existing = try modelContext.fetch(descriptor)

            if let existingSettings = existing.first {
                // Update if incoming is newer
                if settings.updatedAt > existingSettings.updatedAt {
                    existingSettings.notificationsEnabled = settings.notificationsEnabled
                    existingSettings.updatedAt = settings.updatedAt
                    existingSettings.sourceRawValue = settings.sourceRawValue
                    existingSettings.instanceURLString = settings.instanceURLString
                    existingSettings.globalProvider = settings.globalProvider
                }
            } else {
                // Insert new record
                modelContext.insert(settings)
            }
            save()
        } catch {
            LoggingService.shared.logCloudKitError("Failed to upsert notification settings", error: error)
        }
    }
}
