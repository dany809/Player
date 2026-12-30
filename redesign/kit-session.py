#!/usr/bin/env python3
"""Starts songs faster: reuses what every YouTube lookup needs and no single video changes.

A complete lookup first loads the video's watch page (about 1 MB) and, after a
launch, YouTube's player code. All that is taken from them is the player code,
its timestamp and the visitor that YouTube gave us, so those are kept. When a
lookup with them finds nothing, the complete one runs as before.
"""
from pathlib import Path

root = Path("Player-Yattee/Vendor/YouTubeKit/Sources/YouTubeKit")


def edit(path, *pairs):
    text = path.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, f"{path}: expected 1, found {text.count(old)}: {old[:100]}"
        text = text.replace(old, new)
    path.write_text(text)


(root / "Session.swift").write_text('''//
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
''')

edit(root / "YouTube.swift",
     # The player code from the last launch
     ('''            if YouTube.__jsURL != jsURL || YouTube.__js == nil {
                let start = Date()''', '''            if YouTube.__jsURL != jsURL || YouTube.__js == nil, let saved = Session.savedJS(from: jsURL) {
                _js = saved
                YouTube.__js = saved
                YouTube.__jsURL = jsURL
            } else if YouTube.__jsURL != jsURL || YouTube.__js == nil {
                let start = Date()'''),
     ('''                            YouTube.__js = nil
                            YouTube.__jsURL = nil
''', '''                            YouTube.__js = nil
                            YouTube.__jsURL = nil
                            Session.forget()
'''),
     # Quick first
     ('''    public var streams: [Stream] {
        get async throws {
            let availabilityStart = Date()''', '''    public var streams: [Stream] {
        get async throws {
#if canImport(JavaScriptCore)
            var missed = false
            if _fmtStreams == nil, methods.first == .local, let session = Session.recent() {
                if let quick = try await quickStreams(session) {
                    Session.note(worked: true)
                    _fmtStreams = quick
                    return quick
                }
                missed = true
            }
#endif
            let availabilityStart = Date()'''),
     ('''            _fmtStreams = result
            return result
        }
    }
''', '''            _fmtStreams = result
#if canImport(JavaScriptCore)
            if result.contains(where: { $0.includesAudioTrack }) {
                // The video was fine, so it was the session that was not enough.
                if missed { Session.note(worked: false) }
                if let js = _js, let jsURL = _jsURL, let visitor = _ytcfg?.visitorData {
                    Session.remember(Session(jsURL: jsURL, js: js, signatureTimestamp: _signatureTimestamp,
                                             visitorData: visitor, userAgent: _ytcfg?.userAgent))
                }
            }
#endif
            return result
        }
    }

#if canImport(JavaScriptCore)
    /// The lookup without the watch page. Nil when it finds nothing to play,
    /// and then the complete lookup starts from the beginning.
    private func quickStreams(_ session: Session) async throws -> [Stream]? {
        let start = Date()
        defer { recordTiming("quick lookup", since: start) }
        _js = session.js
        _jsURL = session.jsURL
        _signatureTimestamp = session.signatureTimestamp
        _ytcfg = Extraction.YtCfg(
            VISITOR_DATA: session.visitorData,
            INNERTUBE_CONTEXT: .init(client: .init(visitorData: session.visitorData, userAgent: session.userAgent)),
            WEB_PLAYER_CONTEXT_CONFIGS: nil
        )
        do {
            var streams = [Stream]()
            var existingITags = Set<Int>()
            for videoInfo in try await videoInfos {
                guard let streamingData = videoInfo.streamingData else { continue }
                var manifest = Extraction.filterOutDubbedAudio(
                    streamManifest: Extraction.applyDescrambler(streamData: streamingData)
                ).filter { !existingITags.contains($0.itag) }
                if manifest.isEmpty { continue }
                try Extraction.applySignature(streamManifest: &manifest, videoInfo: videoInfo, js: session.js)
                for stream in manifest.compactMap({ try? Stream(format: $0, availableAt: videoInfo.streamsAvailableAt) })
                where existingITags.insert(stream.itag.itag).inserted {
                    streams.append(stream)
                }
            }
            if streams.contains(where: { $0.includesAudioTrack }) { return streams }
        } catch {
            try Task.checkCancellation()
        }
        _js = nil
        _jsURL = nil
        _signatureTimestamp = nil
        _ytcfg = nil
        _videoInfos = nil
        return nil
    }
#endif
'''))
print("Lookups reuse the last session.")
