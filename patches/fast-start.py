#!/usr/bin/env python3
"""Bound optional iPhone startup waits and prepare queued tracks early."""
from pathlib import Path

root = Path("Player-Yattee/Yattee")

def replace(path, old, new):
    p = root / path
    s = p.read_text()
    n = s.count(old)
    if n != 1:
        raise RuntimeError(f"{path}: expected one match, found {n}: {old[:80]}")
    p.write_text(s.replace(old, new, 1))

service = "Services/Player/PlayerService.swift"
replace(service, """                // Honor a user's explicit larger buffer setting. Fast default caps
                // the extra startup wait; MPV still buffers during playback.
                _ = await mpvBackend.waitForBuffer(minimumBuffer: bufferTime, timeout: bufferTime <= 1 ? 2 : 5)""", """                // Aim to request playback within two seconds of entering play().
                // Never hold back a ready stream for extra cache after that budget.
                // MPV's own cache and network recovery remain enabled.
                let remaining = 2.0 - Date().timeIntervalSince(startupStartedAt)
                if remaining > 0.15 {
                    _ = await mpvBackend.waitForBuffer(
                        minimumBuffer: max(0.1, min(bufferTime, 0.3)),
                        timeout: min(0.30, remaining)
                    )
                }""")

mpv = "Services/Player/MPVBackend.swift"
replace(mpv, """            // Give MPV a moment to process the loadfile command
            try await Task.sleep(for: .milliseconds(100))""", """            // The readiness loop below still waits for the real file-loaded event.
            #if os(iOS)
            try await Task.sleep(for: .milliseconds(25))
            #else
            try await Task.sleep(for: .milliseconds(100))
            #endif""")
replace(mpv, """            try await Task.sleep(for: .milliseconds(100))
        }

        // If we have an external audio track""", """            #if os(iOS)
            try await Task.sleep(for: .milliseconds(25))
            #else
            try await Task.sleep(for: .milliseconds(100))
            #endif
        }

        // If we have an external audio track""")
replace(mpv, '                try await Task.sleep(for: .milliseconds(100))\n            }\n            LoggingService.shared.debug("MPV: External audio track loaded"', '                #if os(iOS)\n                try await Task.sleep(for: .milliseconds(25))\n                #else\n                try await Task.sleep(for: .milliseconds(100))\n                #endif\n            }\n            LoggingService.shared.debug("MPV: External audio track loaded"')

q = "Services/Player/QueueManager.swift"
# Start preparation when the user edits the queue while a track is playing.
p = root / q
s = p.read_text()
for name in ["func addToQueue(_ video: Video,", "func addToQueue(_ videos: [Video],", "func playNext(_ video: Video,"]:
    a = s.index(name)
    b = s.index("\n    }", a)
    s = s[:b] + "\n        preloadIfPlaying()" + s[b:]
for call in ["playerState?.removeFromQueue(at: index)", "playerState?.removeFromQueue(id: id)", "playerState?.moveQueueItem(from: sourceIndex, to: destinationIndex)"]:
    assert s.count(call) == 1
    s = s.replace(call, call + "\n        preloadIfPlaying()", 1)
p.write_text(s)
replace(q, "        playerState?.clearQueue()\n        currentQueueSource = nil", """        preloadTask?.cancel()
        preloadItemID = nil
        playerState?.clearQueue()
        currentQueueSource = nil""")
replace(q, "            currentQueueSource = source.withContinuation(result.continuation)", """            currentQueueSource = source.withContinuation(result.continuation)
            preloadIfPlaying()""")
replace(q, "    private var preloadTask: Task<Void, Never>?", """    private var preloadTask: Task<Void, Never>?
    private var preloadItemID: String?

    private func preloadIfPlaying() {
        guard let state = playerState,
              state.playbackState == .playing || state.playbackState == .paused else { return }
        preloadNextQueueStream()
    }""")
replace(q, """        // Cancel any existing preload
        preloadTask?.cancel()

        preloadTask = Task {
            await performStreamPreload(for: nextItem, at: 0)
        }""", """        // Do not restart an in-flight request for the same queued track.
        guard preloadItemID != nextItem.id else { return }
        preloadTask?.cancel()
        preloadItemID = nextItem.id

        preloadTask = Task {
            defer {
                if preloadItemID == nextItem.id && !Task.isCancelled {
                    preloadItemID = nil
                }
            }
            await performStreamPreload(for: nextItem, at: 0)
        }""")
replace(q, """            let (stream, audioStream) = playerService.selectStreamsForPreload(from: result.streams)""", """            let streams = await InvidiousAPI.proxyStreamsIfNeeded(result.streams, instance: instance)
            guard !Task.isCancelled, index < playerState.queue.count,
                  playerState.queue[index].id == item.id else { return }
            let (stream, audioStream) = playerService.selectStreamsForPreload(from: streams)""")
print("Fast startup changes applied.")
