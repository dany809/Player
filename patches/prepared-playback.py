#!/usr/bin/env python3
"""Reduce visible extraction delay by warming likely selections before playback."""
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path,old,new,count=1):
    p=root/path
    s=p.read_text()
    n=s.count(old)
    assert n==count, f"{path}: {n} matches, expected {count}: {old[:100]}"
    p.write_text(s.replace(old,new))

local="Services/Player/LocalYouTubeKit.swift"
edit(local,"    private static var inFlight: [String: Lookup] = [:]","""    private static var inFlight: [String: Lookup] = [:]
    private static var searchWarmup: Task<Void, Never>?

    // One extraction at a time. Warm only a small number of likely
    // selections, without downloading audio or starting playback.
    static func warm(_ videos: [Video], limit: Int) async {
        var seen = Set<String>()
        var candidates = 0
        for video in videos {
            guard !Task.isCancelled, candidates < limit else { return }
            guard case .global(let provider) = video.id.source,
                  provider == ContentSource.youtubeProvider,
                  !video.isLive, !video.isUpcoming,
                  seen.insert(video.id.videoID).inserted else { continue }
            candidates += 1
            let id = video.id.videoID
            if let entry = cache[id], entry.expires > Date() { continue }
            // Do not compete with another resolver, including a foreground tap.
            if let pending = inFlight.values.first, inFlight[id] == nil {
                _ = try? await pending.task.value
                // Give the original request owner a chance to clear its slot.
                try? await Task.sleep(for: .milliseconds(150))
            }
            guard !Task.isCancelled else { return }
            if inFlight[id] == nil && !inFlight.isEmpty { return }
            let start = Date()
            do {
                _ = try await resolve(videoID: id)
                try Task.checkCancellation()
                LoggingService.shared.logPlayer("Preload: prepared candidate in " + String(format: "%.2f", Date().timeIntervalSince(start)) + "s")
            } catch {
                if Task.isCancelled { return }
            }
        }
    }

    static func cancelSearchWarmup() {
        searchWarmup?.cancel()
        searchWarmup = nil
    }

    static func warmSearchResults(_ videos: [Video]) {
        cancelSearchWarmup()
        searchWarmup = Task { @MainActor in
            await warm(videos, limit: 2)
        }
    }""")
# Prefer a ready cache before canceling a different already-running preload.
edit(local,"""        try Task.checkCancellation()
        if foreground {""","""        try Task.checkCancellation()
        if let cached = cache[videoID], cached.expires > Date() {
            LoggingService.shared.logPlayer("Local lookup: cache hit")
            return cached.streams
        }
        if foreground {""")
edit(local,"""        if let cached = cache[videoID], cached.expires > Date() {
            LoggingService.shared.logPlayer("Local lookup: cache hit")
            return cached.streams
        }
        cache = cache.filter""","""        cache = cache.filter""")

vm="ViewModels/SearchViewModel.swift"
edit(vm,"""        // Cancel any in-flight search to prevent race conditions
        searchTask?.cancel()""","""        // Cancel any in-flight search to prevent race conditions
        searchTask?.cancel()
        #if os(iOS)
        if instance.id == PlayerDirectCatalog.source.id {
            LocalYouTubeKit.cancelSearchWarmup()
        }
        #endif""")
edit(vm,"""                hasMoreResults = result.nextPage != nil
                #if os(iOS)""","""                hasMoreResults = result.nextPage != nil
                #if os(iOS)
                if instance.id == PlayerDirectCatalog.source.id, resetResults,
                   settingsManager?.incognitoModeEnabled != true {
                    LocalYouTubeKit.warmSearchResults(videos)
                }""")
edit(vm,"""    func clearResults() {
        searchTask?.cancel()""","""    func clearResults() {
        searchTask?.cancel()
        #if os(iOS)
        if instance.id == PlayerDirectCatalog.source.id { LocalYouTubeKit.cancelSearchWarmup() }
        #endif""")

q="Services/Player/QueueManager.swift"
edit(q,"""        guard let playerState, let nextItem = playerState.queue.first else { return }

        // Skip if already has stream loaded""","""        guard let playerState, let nextItem = playerState.queue.first else { return }

        #if os(iOS)
        if case .global(let provider) = nextItem.video.id.source,
           provider == ContentSource.youtubeProvider {
            let upcoming = Array(playerState.queue.prefix(3).map { $0.video })
            preloadTask?.cancel()
            preloadTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, playerState.playbackState == .playing,
                      playerState.queue.first?.id == nextItem.id else { return }
                // Use the shared expiry-aware cache, including history items
                // with old stored URLs. Prepare up to three sequentially.
                await LocalYouTubeKit.warm(upcoming, limit: 3)
            }
            return
        }
        #endif

        // Skip if already has stream loaded""")
edit(q,"""        playerState?.moveQueueItem(from: sourceIndex, to: destinationIndex)
    }""","""        playerState?.moveQueueItem(from: sourceIndex, to: destinationIndex)
        refreshPreloadAfterQueueEdit()
    }""")
edit(q,"""        playerState?.removeFromQueue(at: index)
    }""","""        playerState?.removeFromQueue(at: index)
        refreshPreloadAfterQueueEdit()
    }""")
edit(q,"""        playerState?.removeFromQueue(id: id)
    }""","""        playerState?.removeFromQueue(id: id)
        refreshPreloadAfterQueueEdit()
    }""")
edit(q,"""        // Update queue source if this is the first item
        if currentQueueSource == nil {
            currentQueueSource = queueSource
        }

    }""","""        // Update queue source if this is the first item
        if currentQueueSource == nil {
            currentQueueSource = queueSource
        }
        refreshPreloadAfterQueueEdit()
    }

    private func refreshPreloadAfterQueueEdit() {
        #if os(iOS)
        if playerState?.playbackState == .playing { preloadNextQueueStream() }
        #endif
    }""")
edit(q,"""    func clearQueue() {
        playerState?.clearQueue()""","""    func clearQueue() {
        cancelStreamPreload()
        playerState?.clearQueue()""")
# On iPhone, old server feeds are no longer part of the music-only experience.
feed="Services/SubscriptionFeedCache.swift"
edit(feed,"""    func refresh(using appEnvironment: AppEnvironment) async {
        guard !isLoading else {""","""    func refresh(using appEnvironment: AppEnvironment) async {
        #if os(iOS)
        // No Yattee feed in the music-only iPhone build.
        return
        #else
        guard !isLoading else {""")
edit(feed,"""        }.value
    }

    /// Refreshes feed for local account using Yattee Server.""","""        }.value
        #endif
    }

    /// Refreshes feed for local account using Yattee Server.""")
print("Bounded search/queue warmup and retired server-feed refresh applied.")
