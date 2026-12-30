//
//  Session.swift
//  YouTubeKit
//
//  What a lookup needs besides the video itself. Kept between lookups and launches.
//

import Foundation

@available(iOS 13.0, watchOS 6.0, tvOS 13.0, macOS 10.15, *)
struct Session: Codable {
    /// YouTube's player code and where it came from.
    let jsURL: URL
    let js: String
    let signatureTimestamp: Int?
    let visitorData: String
    let userAgent: String?
    var date = Date()

    /// YouTube changes its player every few days, and goes on accepting the last ones.
    private static let lifetime: TimeInterval = 20 * 3600
    private static let lock = NSLock()
    private static var current: Session?
    private static var hasReadDisk = false
    /// Lookups in a row for which this was not enough.
    private static var misses = 0

    private static var file: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("PlayerKit-session-v1.plist")
    }

    private static func known() -> Session? {
        if !hasReadDisk {
            hasReadDisk = true
            if let file, let data = try? Data(contentsOf: file) { current = try? PropertyListDecoder().decode(Session.self, from: data) }
        }
        guard let current, current.date.timeIntervalSinceNow <= 0, current.date.timeIntervalSinceNow > -lifetime else { return nil }
        return current
    }

    /// The last session, unless it stopped being enough.
    static func recent() -> Session? {
        lock.lock()
        defer { lock.unlock() }
        return misses < 3 ? known() : nil
    }

    /// The player code from this address, if it is the one that was kept.
    static func savedJS(from url: URL) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return known().flatMap { $0.jsURL == url ? $0.js : nil }
    }

    static func remember(_ session: Session) {
        lock.lock()
        defer { lock.unlock() }
        hasReadDisk = true
        current = session
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let file, let data = try? encoder.encode(session) { try? data.write(to: file, options: .atomic) }
    }

    static func forget() {
        lock.lock()
        defer { lock.unlock() }
        hasReadDisk = true
        current = nil
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    static func note(worked: Bool) {
        lock.lock()
        defer { lock.unlock() }
        misses = worked ? 0 : misses + 1
    }

    /// As after a launch. For the tests.
    static func relaunch() {
        lock.lock()
        defer { lock.unlock() }
        current = nil
        hasReadDisk = false
        misses = 0
    }
}
