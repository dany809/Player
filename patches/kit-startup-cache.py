#!/usr/bin/env python3
"""Reduce cold startup overhead without altering network requests or stream checks."""
from pathlib import Path
import re
root=Path("Player-Yattee/Vendor/YouTubeKit/Sources/YouTubeKit")
def edit(path, old, new, count=1):
    s=path.read_text()
    if s.count(old)!=count:
        s=re.sub(r"^[ \t]+$", "", s, flags=re.M)
    assert s.count(old)==count, f"{path}: expected {count}, found {s.count(old)}: {old[:100]}"
    path.write_text(s.replace(old,new))

# The previous build retained the prepared source but still constructed a
# new JavaScript Function for every batch. Retain the compiled factory in the
# per-script runtime. Each invocation gets a fresh result and local state.
helper=root/"Resources/yt_ejs_helper.js"
edit(helper,"""  function getFromPrepared(code) {
    const resultObj = { n: null, sig: null };
    Function("_result", code)(resultObj);
    return resultObj;
  }""","""  let cachedFactoryCode = null;
  let cachedFactory = null;
  function getFromPrepared(code) {
    if (cachedFactory === null || cachedFactoryCode !== code) {
      cachedFactory = Function("_result", code);
      cachedFactoryCode = code;
    }
    const resultObj = { n: null, sig: null };
    cachedFactory(resultObj);
    return resultObj;
  }""")

solver=root/"SignatureSolver.swift"
edit(solver,"import Foundation","""import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif""")
edit(solver,"""    private static let cacheLimit = 3

    private static func prepared(for source: String) -> String? {""","""    private static let cacheLimit = 3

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
                    (($0.resourceValuesOrNil?.contentModificationDate) ?? .distantPast) >
                    (($1.resourceValuesOrNil?.contentModificationDate) ?? .distantPast)
                }
            for file in files.dropFirst(cacheLimit) { try? fm.removeItem(at: file) }
        } catch {}
    }

    private static func prepared(for source: String) -> String? {""".replace("$0.resourceValuesOrNil","(try? $0.resourceValues(forKeys: [.contentModificationDateKey]))").replace("$1.resourceValuesOrNil","(try? $1.resourceValues(forKeys: [.contentModificationDateKey]))"))
edit(solver,"""        guard let index = preparedEntries.firstIndex(where: { $0.source == source }) else { return nil }
        let entry = preparedEntries.remove(at: index)
        preparedEntries.append(entry)
        return entry.prepared""","""        if let index = preparedEntries.firstIndex(where: { $0.source == source }) {
            let entry = preparedEntries.remove(at: index)
            preparedEntries.append(entry)
            return entry.prepared
        }
        guard let prepared = loadPreparedFromDisk(source: source) else { return nil }
        preparedEntries.append((source: source, prepared: prepared))
        if preparedEntries.count > cacheLimit { preparedEntries.removeFirst() }
        return prepared""")
edit(solver,"""        preparedEntries.append((source: source, prepared: prepared))
        if preparedEntries.count > cacheLimit { preparedEntries.removeFirst() }
    }

    private static func forget""","""        preparedEntries.append((source: source, prepared: prepared))
        if preparedEntries.count > cacheLimit { preparedEntries.removeFirst() }
        savePreparedToDisk(source: source, prepared: prepared)
    }

    private static func forget""")
edit(solver,"""        preparedEntries.removeAll { $0.source == source }
    }

    // Initialize the runtime""","""        preparedEntries.removeAll { $0.source == source }
        if let url = diskURL(for: source) { try? FileManager.default.removeItem(at: url) }
    }

    // Initialize the runtime""")
# Only measure wall time on the real startup path. No artificially shortened
# network timeouts, no skipped availability checks, no change to stream access.
print("Exact-source disk cache and compiled factory reuse applied.")
