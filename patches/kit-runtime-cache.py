#!/usr/bin/env python3
"""Bounded runtime and exact-source cache reuse, preserving existing solver semantics."""
from pathlib import Path
import re
vendor=Path("Player-Yattee/Vendor/YouTubeKit/Sources/YouTubeKit")
def edit(path, old, new, count=1):
    s=path.read_text()
    if s.count(old)!=count:
        s=re.sub(r"^[ \t]+$", "", s, flags=re.M)
    assert s.count(old)==count, f"{path}: expected {count}, found {s.count(old)}: {old[:100]}"
    path.write_text(s.replace(old,new))
solver=vendor/"SignatureSolver.swift"
edit(solver,"""    // Store only the last exact player revision's prepared representation.
    // A lock protects the immutable strings; JSContext remains per instance.
    private static let preparedLock = NSLock()
    private static var preparedEntry: (source: String, prepared: String)?

    private static func prepared(for source: String) -> String? {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        guard let entry = preparedEntry, entry.source == source else { return nil }
        return entry.prepared
    }

    private static func remember(source: String, prepared: String) {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        preparedEntry = (source, prepared)
    }

    private static func forget(source: String) {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        if preparedEntry?.source == source { preparedEntry = nil }
    }""","""    // Keep a small LRU of exact player revisions. Never reuse data for
    // a different script. No stream URLs or per-video results are stored.
    private static let preparedLock = NSLock()
    private static var preparedEntries: [(source: String, prepared: String)] = []
    private static let cacheLimit = 3

    private static func prepared(for source: String) -> String? {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        guard let index = preparedEntries.firstIndex(where: { $0.source == source }) else { return nil }
        let entry = preparedEntries.remove(at: index)
        preparedEntries.append(entry)
        return entry.prepared
    }

    private static func remember(source: String, prepared: String) {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        preparedEntries.removeAll { $0.source == source }
        preparedEntries.append((source: source, prepared: prepared))
        if preparedEntries.count > cacheLimit { preparedEntries.removeFirst() }
    }

    private static func forget(source: String) {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        preparedEntries.removeAll { $0.source == source }
    }

    // Initialize the runtime only once per exact script, and serialize all
    // use of its context. Discard the context on any thrown solver error.
    private static let runtimeQueue = DispatchQueue(label: "Player.YouTubeKit.runtime", qos: .userInitiated)
    private static var runtimes: [SignatureSolver] = []

    static func solveReusingRuntime(js: String, request: SolveRequest) throws -> SolveResponse {
        try runtimeQueue.sync {
            let runtime: SignatureSolver
            if let index = runtimes.firstIndex(where: { $0.playerJS == js }) {
                runtime = runtimes.remove(at: index)
            } else {
                runtime = try SignatureSolver(js: js)
            }
            do {
                let result = try runtime.batchSolve(request: request)
                runtimes.append(runtime)
                if runtimes.count > 2 { runtimes.removeFirst() }
                return result
            } catch {
                throw error
            }
        }
    }""")
# Keep transient request data out of retained contexts after evaluation.
edit(solver,"""        ctx.setObject(json, forKeyedSubscript: "swiftInput" as NSString)
        let js = "JSON.stringify(jsc.default(JSON.parse(swiftInput)))" """.rstrip(),"""        ctx.setObject(json, forKeyedSubscript: "swiftInput" as NSString)
        defer { ctx.setObject(NSNull(), forKeyedSubscript: "swiftInput" as NSString) }
        let js = "JSON.stringify(jsc.default(JSON.parse(swiftInput)))" """.rstrip())
ex=vendor/"Extraction.swift"
edit(ex,"""        let solver = try SignatureSolver(js: js)
        let request = SignatureSolver.SolveRequest(nInputs: nInputs, sigInputs: sigInputs)
        let response = try solver.batchSolve(request: request)""","""        let request = SignatureSolver.SolveRequest(nInputs: nInputs, sigInputs: sigInputs)
        let response = try SignatureSolver.solveReusingRuntime(js: js, request: request)""")
yt=vendor/"YouTube.swift"
edit(yt,"""                        do {
                            try await Extraction.applySignature(streamManifest: &streamManifest, videoInfo: videoInfo, js: js)""","""                        let solveStart = Date()
                        do {
                            try await Extraction.applySignature(streamManifest: &streamManifest, videoInfo: videoInfo, js: js)""")
edit(yt,"""                        // filter out dubbed audio tracks
                        streamManifest = Extraction.filterOutDubbedAudio""","""                        self.recordTiming("JavaScript solve (includes retry)", since: solveStart)
                        // filter out dubbed audio tracks
                        streamManifest = Extraction.filterOutDubbedAudio""")
print("Bounded exact-revision caches, serialized runtime reuse, and solver-specific timing applied.")
