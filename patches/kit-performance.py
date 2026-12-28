#!/usr/bin/env python3
"""Pinned YouTubeKit performance patch. Preserve access checks, stream availability,
request clients, and output selection; avoid repeated JavaScript preprocessing."""
from pathlib import Path
import re
root=Path("Player-Yattee")
vendor=root/"Vendor/YouTubeKit/Sources/YouTubeKit"
def edit(path,old,new,count=1):
    s=path.read_text()
    if s.count(old)!=count:
        # Upstream contains whitespace-only blank lines; normalize only when needed.
        s=re.sub(r"^[ \t]+$", "", s, flags=re.M)
    assert s.count(old)==count, f"{path}: expected {count}, found {s.count(old)}: {old[:100]}"
    path.write_text(s.replace(old,new))
project=root/"Yattee.xcodeproj/project.pbxproj"
s=project.read_text()
pattern=r'\t\tA01F00000000000000000001 /\* XCRemoteSwiftPackageReference "YouTubeKit" \*/ = \{\n.*?\n\t\t\};'
m=re.search(pattern,s,re.S)
assert m and m.group(0).count("revision = 90a6270e62b6db94340e7bd4b09d1280e6ea8073;")==1
s=s[:m.start()]+s[m.end():]
s=s.replace('XCRemoteSwiftPackageReference "YouTubeKit"','XCLocalSwiftPackageReference "YouTubeKit"')
block='''/* Begin XCLocalSwiftPackageReference section */
		A01F00000000000000000001 /* XCLocalSwiftPackageReference "YouTubeKit" */ = {
			isa = XCLocalSwiftPackageReference;
			relativePath = Vendor/YouTubeKit;
		};'''
if "/* Begin XCLocalSwiftPackageReference section */" in s:
    s=s.replace("/* Begin XCLocalSwiftPackageReference section */",block,1)
else:
    s=s.replace("/* Begin XCRemoteSwiftPackageReference section */",block+"\n/* End XCLocalSwiftPackageReference section */\n\n/* Begin XCRemoteSwiftPackageReference section */",1)
project.write_text(s)

solver=vendor/"SignatureSolver.swift"
edit(solver,"    private static let log = OSLog(SignatureSolver.self)","""    private static let log = OSLog(SignatureSolver.self)
    // Store only the last exact player revision's prepared representation.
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
    }""")
edit(solver,"""        let requests = [
            Request(type: .n, challenges: request.nInputs),
            Request(type: .sig, challenges: request.sigInputs)
        ]

        let input = Input(
            type: .player,
            player: self.playerJS,
            preprocessed_player: nil,
            requests: requests,
            output_preprocessed: false
        )

        let response = try solve(with: input)""","""        // No work is needed when a manifest has no challenges.
        if request.nInputs.isEmpty && request.sigInputs.isEmpty {
            return SolveResponse(nMap: [:], sigMap: [:])
        }
        func unique(_ values: [String]) -> [String] {
            var seen = Set<String>()
            return values.filter { seen.insert($0).inserted }
        }
        let requests = [
            Request(type: .n, challenges: unique(request.nInputs)),
            Request(type: .sig, challenges: unique(request.sigInputs))
        ]

        let rawInput = Input(
            type: .player,
            player: self.playerJS,
            preprocessed_player: nil,
            requests: requests,
            output_preprocessed: true
        )

        let response: Response
        if let prepared = Self.prepared(for: playerJS) {
            do {
                let cached = try solve(with: Input(
                    type: .preprocessedPlayer, player: nil,
                    preprocessed_player: prepared, requests: requests,
                    output_preprocessed: false
                ))
                if cached.type == "result", cached.responses.count == requests.count,
                   cached.responses.allSatisfy({ $0.type == .result }) {
                    response = cached
                } else {
                    Self.forget(source: playerJS)
                    response = try solve(with: rawInput)
                }
            } catch {
                Self.forget(source: playerJS)
                response = try solve(with: rawInput)
            }
        } else {
            response = try solve(with: rawInput)
        }
        if response.type == "result", response.responses.count == requests.count,
           response.responses.allSatisfy({ $0.type == .result }),
           let prepared = response.preprocessed_player, !prepared.isEmpty {
            Self.remember(source: playerJS, prepared: prepared)
        }""")
# Do not initialize a JS VM until there is actually a challenge.
ex=vendor/"Extraction.swift"
edit(ex,"""        let solver = try SignatureSolver(js: js)

        var sigInputs""","""        var sigInputs""")
edit(ex,"""        let request = SignatureSolver.SolveRequest(nInputs: nInputs, sigInputs: sigInputs)
        let response = try solver.batchSolve(request: request)""","""        if nInputs.isEmpty && sigInputs.isEmpty { return }
        let solver = try SignatureSolver(js: js)
        let request = SignatureSolver.SolveRequest(nInputs: nInputs, sigInputs: sigInputs)
        let response = try solver.batchSolve(request: request)""")
yt=vendor/"YouTube.swift"
edit(yt,"    private var _js: String?","""    /// Wall-clock timing for individual extraction stages, no URLs or credentials.
    public private(set) var performanceTimings: [String: TimeInterval] = [:]

    private func recordTiming(_ label: String, since start: Date) {
        performanceTimings[label, default: 0] += Date().timeIntervalSince(start)
    }

    private var _js: String?""")
edit(yt,"""            var request = URLRequest(url: extendedWatchURL)""","""            let start = Date()
            defer { recordTiming("watch page", since: start) }
            var request = URLRequest(url: extendedWatchURL)""")
edit(yt,"""            if YouTube.__jsURL != jsURL {
                let (data, _) = try await URLSession.shared.data(from: jsURL)""","""            if YouTube.__jsURL != jsURL || YouTube.__js == nil {
                let start = Date()
                defer { recordTiming("player JS download", since: start) }
                let (data, _) = try await URLSession.shared.data(from: jsURL)""")
edit(yt,"""            _signatureTimestamp = try await Extraction.extractSignatureTimestamp(fromJS: js)
            return _signatureTimestamp""","""            let script = try await js
            let start = Date()
            defer { recordTiming("player timestamp parsing", since: start) }
            _signatureTimestamp = Extraction.extractSignatureTimestamp(fromJS: script)
            return _signatureTimestamp""")
edit(yt,"""            _ytcfg = try await Extraction.extractYtCfg(from: watchHTML)
            return _ytcfg!""","""            let html = try await watchHTML
            let start = Date()
            defer { recordTiming("configuration parsing", since: start) }
            _ytcfg = try Extraction.extractYtCfg(from: html)
            return _ytcfg!""")
edit(yt,"""            try await checkAvailability()
            if let cached = _fmtStreams""","""            let availabilityStart = Date()
            try await checkAvailability()
            recordTiming("availability check (includes watch page)", since: availabilityStart)
            if let cached = _fmtStreams""")
edit(yt,"""                    _ = try await self.streamingData
                    let videoInfos = try await self.videoInfos""","""                    let requestStart = Date()
                    _ = try await self.streamingData
                    let videoInfos = try await self.videoInfos
                    self.recordTiming("response collection (includes configuration)", since: requestStart)""")
edit(yt,"""                        var streamManifest = Extraction.applyDescrambler(streamData: streamingData)

                        do {""","""                        let start = Date()
                        defer { self.recordTiming("manifest processing", since: start) }
                        // Duplicate formats already resolved successfully cannot
                        // change the final result. Exclude them before JS work.
                        var streamManifest = Extraction.filterOutDubbedAudio(
                            streamManifest: Extraction.applyDescrambler(streamData: streamingData)
                        ).filter { !existingITags.contains($0.itag) }
                        if streamManifest.isEmpty { return }

                        do {""")
edit(yt,"""                    if !streams.contains(where: { $0.includesVideoAndAudioTrack }) {
                        if let videoInfo = try? await loadAdditionalVideoInfos""","""                    if !streams.contains(where: { $0.includesVideoAndAudioTrack }) {
                        let start = Date()
                        defer { self.recordTiming("additional format lookup", since: start) }
                        if let videoInfo = try? await loadAdditionalVideoInfos""")
edit(yt,"""            let results: [Result<InnerTube.VideoInfo, Error>] = await innertubeClients.concurrentMap""","""            let batchStart = Date()
            let results: [Result<InnerTube.VideoInfo, Error>] = await innertubeClients.concurrentMap""")
edit(yt,"""            var videoInfos = [InnerTube.VideoInfo]()
            var errors = [Error]()""","""            recordTiming("parallel player requests", since: batchStart)
            var videoInfos = [InnerTube.VideoInfo]()
            var errors = [Error]()""")

app=root/"Yattee/Services/Player/LocalYouTubeKit.swift"
edit(app,"""        let results = try await source.streams
        LoggingService.shared.logPlayer""",r'''        defer {
            for (stage, elapsed) in source.performanceTimings.sorted(by: { $0.key < $1.key }) {
                LoggingService.shared.logPlayer("Kit stage: \(stage) \(String(format: "%.2f", elapsed))s")
            }
        }
        let results = try await source.streams
        LoggingService.shared.logPlayer''')
print("Pinned local package: exact-revision preprocessing cache, duplicate elimination and detailed stage timings applied.")
