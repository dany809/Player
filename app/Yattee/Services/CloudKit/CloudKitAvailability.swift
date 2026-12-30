//
//  CloudKitAvailability.swift
//  Player
//

import Foundation

/// iCloud needs a right that Apple gives to one paid developer account only, for the
/// one container that belongs to it. Whoever signs this app doesn't have it, so the app
/// no longer asks for it, and backups with a code do the work instead.
enum CloudKitAvailability {
    /// Apple's framework ends an app that opens a container without the right, so
    /// nothing may touch it.
    static let isAvailable = false
}
