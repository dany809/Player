//
//  DataManager+Subscriptions.swift
//  Yattee
//
//  Subscriptions of an earlier version. The app doesn't show them any more, but
//  they stay in the library and in iCloud.
//

import Foundation
import SwiftData

extension DataManager {
    // MARK: - Subscriptions

    /// Gets a subscription by channel ID.
    func subscription(for channelID: String) -> Subscription? {
        let descriptor = FetchDescriptor<Subscription>(
            predicate: #Predicate { $0.channelID == channelID }
        )

        do {
            return try modelContext.fetch(descriptor).first
        } catch {
            return nil
        }
    }

    /// Gets all subscriptions matching a channel ID. The same ID can exist
    /// under multiple source scopes; callers that care about a specific
    /// source must pick the matching entity themselves.
    func subscriptions(forChannelID channelID: String) -> [Subscription] {
        let descriptor = FetchDescriptor<Subscription>(
            predicate: #Predicate { $0.channelID == channelID }
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    /// Gets all subscriptions.
    func subscriptions() -> [Subscription] {
        let descriptor = FetchDescriptor<Subscription>(
            sortBy: [SortDescriptor(\.name)]
        )

        do {
            return try modelContext.fetch(descriptor)
        } catch {
            LoggingService.shared.logCloudKitError("Failed to fetch subscriptions", error: error)
            return []
        }
    }

    /// Inserts a subscription that arrived from iCloud.
    func insertSubscription(_ subscription: Subscription) {
        // Check for duplicates within the same source scope - the same
        // channel ID can legitimately exist under different sources
        let channelID = subscription.channelID
        let descriptor = FetchDescriptor<Subscription>(
            predicate: #Predicate { $0.channelID == channelID }
        )
        let scopeSuffix = subscription.sourceScopeSuffix

        do {
            let existing = try modelContext.fetch(descriptor)
            if !existing.contains(where: { $0.sourceScopeSuffix == scopeSuffix }) {
                modelContext.insert(subscription)
                save()
            }
        } catch {
            // Insert anyway if we can't check
            modelContext.insert(subscription)
            save()
        }
    }

    /// Deletes a subscription from the database.
    func deleteSubscription(_ subscription: Subscription) {
        modelContext.delete(subscription)
        // Note: caller is responsible for calling save() after batch operations
    }
}

// MARK: - Source Scope

private extension Subscription {
    /// Record-name scope suffix used to distinguish same-ID entities across sources.
    var sourceScopeSuffix: String {
        SourceScope.from(
            sourceRawValue: sourceRawValue,
            globalProvider: providerName,
            instanceURLString: instanceURLString,
            externalExtractor: nil
        ).recordNameSuffix
    }
}
