//
//  SignatureSolver.swift
//  YouTubeKit
//
//  Created by Alexander Eichhorn on 04.10.2025.
//

import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(JavaScriptCore)
import JavaScriptCore
import os.log

class SignatureSolver {

    private static let log = OSLog(SignatureSolver.self)
    // Keep a small LRU of exact player revisions. Never reuse data for
    // a different script. No stream URLs or per-video results are stored.
    private static let preparedLock = NSLock()
    private static var preparedEntries: [(source: String, prepared: String)] = []
    private static let cacheLimit = 3

    // Use the exact source digest and a helper-version namespace. Prepared
    // code is public player code, never media URLs, signatures or user data.
    private static func diskURL(for source: String) -> URL? {
        #if canImport(CryptoKit)
        if #available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *) {
            guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
            let digest = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
            return base.appendingPathComponent("PlayerKit-prepared-v1", isDirectory: true)
                .appendingPathComponent(digest + ".js")
        }
        #endif
        return nil
    }

    private static func loadPreparedFromDisk(source: String) -> String? {
        guard let url = diskURL(for: source),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              size.intValue > 0, size.intValue <= 8_000_000,
              let content = try? String(contentsOf: url, encoding: .utf8),
              !content.isEmpty else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return content
    }

    private static func savePreparedToDisk(source: String, prepared: String) {
        guard prepared.utf8.count <= 8_000_000, let url = diskURL(for: source) else { return }
        let fm = FileManager.default
        let folder = url.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try prepared.write(to: url, atomically: true, encoding: .utf8)
            let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
                .filter { $0.pathExtension == "js" }
                .sorted {
                    (((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate) ?? .distantPast) >
                    (((try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate) ?? .distantPast)
                }
            for file in files.dropFirst(cacheLimit) { try? fm.removeItem(at: file) }
        } catch {}
    }

    private static func prepared(for source: String) -> String? {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        if let index = preparedEntries.firstIndex(where: { $0.source == source }) {
            let entry = preparedEntries.remove(at: index)
            preparedEntries.append(entry)
            return entry.prepared
        }
        guard let prepared = loadPreparedFromDisk(source: source) else { return nil }
        preparedEntries.append((source: source, prepared: prepared))
        if preparedEntries.count > cacheLimit { preparedEntries.removeFirst() }
        return prepared
    }

    private static func remember(source: String, prepared: String) {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        preparedEntries.removeAll { $0.source == source }
        preparedEntries.append((source: source, prepared: prepared))
        if preparedEntries.count > cacheLimit { preparedEntries.removeFirst() }
        savePreparedToDisk(source: source, prepared: prepared)
    }

    private static func forget(source: String) {
        preparedLock.lock()
        defer { preparedLock.unlock() }
        preparedEntries.removeAll { $0.source == source }
        if let url = diskURL(for: source) { try? FileManager.default.removeItem(at: url) }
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
    }

    private let vm = JSVirtualMachine()
    private let ctx: JSContext
    
    private let playerJS: String
    
    init(js: String) throws {
        self.playerJS = js
        
        guard let context = JSContext(virtualMachine: vm) else {
            throw SignatureSolverError.contextCreationFailed
        }
        ctx = context
        ctx.exceptionHandler = { _, exc in
            os_log("JSC error: %{public}@", log: Self.log, type: .error, exc?.toString() ?? "<unknown>")
        }
        
        // Minimal DOM/env shims (matches `setupNodes`)
        ctx.evaluateScript(#"""
            globalThis.XMLHttpRequest = { prototype: {} };
            globalThis.URL = class URL {
                constructor(url) {
                    this.href = url;
                    const match = url.match(/^(https?:)\/\/([^/:]+)(:(\d+))?(\/[^?#]*)?(\?[^#]*)?(#.*)?$/);
                    this.protocol = match ? match[1] : '';
                    this.hostname = match ? match[2] : '';
                    this.port = match && match[4] ? match[4] : '';
                    this.pathname = match && match[5] ? match[5] : '/';
                    this.search = match && match[6] ? match[6] : '';
                    this.hash = match && match[7] ? match[7] : '';
                }
            };
            globalThis.navigator = {
                userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36'
            };
            const window = Object.assign(Object.create(null), globalThis);
            window.location = new URL("https://www.youtube.com/watch?v=youtubekit-wins");
            const document = {};
            let self = globalThis;
        """#)
        
        // Load meriyah + astring UMD bundles from package resources
        func evalResource(_ name: String, _ ext: String) throws {
            guard let url = Bundle.module.url(forResource: name, withExtension: ext) else {
                throw SignatureSolverError.resourceNotFound(name: name, extension: ext)
            }
            let src = try String(contentsOf: url, encoding: .utf8)
            ctx.evaluateScript(src)
        }
        try evalResource("meriyah", "umd.js")
        try evalResource("astring", "umd.js")

        // JavaScriptCore lacks `require` (used by yt-ejs to import its dependencies)
        // and `structuredClone` (used by meriyah to clone AST nodes)
        ctx.evaluateScript(#"""
            function require(name) {
                const module = { meriyah: globalThis.meriyah, astring: globalThis.astring }[name];
                if (!module) {
                    throw new Error(`Missing library: ${name}`);
                }
                return module;
            }
            if (typeof globalThis.structuredClone !== "function") {
                globalThis.structuredClone = (value) => JSON.parse(JSON.stringify(value));
            }
        """#)

        // Load generated yt-ejs helper
        try evalResource("yt_ejs_helper", "js")
    }
    
    private struct Request: Codable {
        let type: RequestType
        let challenges: [String]
        
        enum RequestType: String, Codable {
            case n, sig
        }
    }
    
    private struct Input: Codable {
        let type: PlayerType
        let player: String? // raw player JS if type == .player
        let preprocessed_player: String? // otherwise
        let requests: [Request]
        let output_preprocessed: Bool?
        
        enum PlayerType: String, Codable {
            case player
            case preprocessedPlayer = "preprocessed_player"
        }
    }
    
    private struct Response: Codable {
        struct Item: Codable {
            let type: ItemType
            let data: [String: String]?
            let error: String?
            
            enum ItemType: String, Codable {
                case result
                case error
            }
        }
        let type: String
        let responses: [Item]
        let preprocessed_player: String?
    }
    
    private func solve(with input: Input) throws -> Response {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let json = try String(data: encoder.encode(input), encoding: .utf8)!
        
        // Call the solver exported by the global `jsc` module defined by yt-ejs
        ctx.setObject(json, forKeyedSubscript: "swiftInput" as NSString)
        defer { ctx.setObject(NSNull(), forKeyedSubscript: "swiftInput" as NSString) }
        let js = "JSON.stringify(jsc.default(JSON.parse(swiftInput)))"
        guard let result = ctx.evaluateScript(js) else {
            throw SignatureSolverError.evaluationFailed
        }
        
        guard let out = result.toString() else {
            throw SignatureSolverError.resultConversionFailed
        }
        
        guard let data = out.data(using: .utf8) else {
            throw SignatureSolverError.encodingFailed
        }
        
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            os_log("JSC output was: %{public}@", log: Self.log, type: .error, out)
            throw SignatureSolverError.jsonDecodingFailed(error)
        }
    }
    
    // MARK: - Public
    
    struct SolveRequest {
        var nInputs: [String]
        var sigInputs: [String]
    }
    
    struct SolveResponse {
        let nMap: [String: String]
        let sigMap: [String: String]
    }
    
    func batchSolve(request: SolveRequest) throws -> SolveResponse {

        // No work is needed when a manifest has no challenges.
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
        }

        var nMap: [String: String] = [:]
        var sigMap: [String: String] = [:]

        // Responses come back in same order as requests
        for (request, item) in zip(requests, response.responses) {
            switch item.type {
            case .error:
                if let error = item.error {
                    throw SignatureSolverError.solverError(requestType: request.type.rawValue, message: error)
                }
            case .result:
                if let data = item.data {
                    switch request.type {
                    case .n:
                        nMap.merge(data) { _, new in new }
                    case .sig:
                        sigMap.merge(data) { _, new in new }
                    }
                }
            }
        }

        return SolveResponse(nMap: nMap, sigMap: sigMap)
    }
}
#endif
