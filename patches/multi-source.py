#!/usr/bin/env python3
"""Bound stream discovery per enabled source, and keep multiple servers enabled."""
from pathlib import Path
root = Path("Player-Yattee/Yattee")
def edit(path, old, new):
    p = root / path
    s = p.read_text()
    assert s.count(old) == 1, f"{path}: expected 1 occurrence, got {s.count(old)}"
    p.write_text(s.replace(old,new,1))

p=root/"Services/Player/PlayerService.swift"
s=p.read_text()
a=s.index("        // Race the proxy-detection HEAD against the video API call")
b=s.index("\n    /// Re-applies proxy URL rewriting",a)
s=s[:a]+r'''        // Prefer the last responsive configured source, without changing the
        // active browsing account. Each source uses its own credentials.
        var candidates = [instance]
        if case .global(let provider) = video.id.source,
           provider == ContentSource.youtubeProvider {
            var seen: Set<URL> = [instance.url]
            for candidate in instancesManager?.enabledInstances ?? [] {
                guard candidate.isYouTubeInstance, seen.insert(candidate.url).inserted else { continue }
                candidates.append(candidate)
            }
            candidates = Array(candidates.prefix(10))
            if let last = preferredPlaybackSourceID,
               let index = candidates.firstIndex(where: { $0.id == last }) {
                let winner = candidates.remove(at: index)
                candidates.insert(winner, at: 0)
            }
        }

        let generation = playbackGeneration
        var lastError: Error = APIError.noStreams
        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            guard generation == playbackGeneration else { throw CancellationError() }
            let started = Date()
            do {
                let result = try await requestFromSource(
                    videoID: video.id.videoID, instance: candidate,
                    limited: candidates.count > 1
                )
                let streams = await InvidiousAPI.proxyStreamsIfNeeded(result.streams, instance: candidate)
                try Task.checkCancellation()
                guard generation == playbackGeneration else { throw CancellationError() }
                guard selectStreamAndBackend(from: streams).stream != nil else {
                    throw APIError.noStreams
                }
                self.originalStreams = result.streams
                self.playbackDetailsSource = (video.id, candidate.id)
                if candidate.isYouTubeInstance {
                    self.preferredPlaybackSourceID = candidate.id
                }
                LoggingService.shared.logPlayer("Playback source \(index + 1) responded in \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
                return (result.video, streams, result.captions, result.storyboards)
            } catch {
                try Task.checkCancellation()
                guard generation == playbackGeneration else { throw CancellationError() }
                guard let apiError = error as? APIError else { throw error }
                switch apiError {
                case .timeout, .connectionFailed, .noStreams, .decodingError:
                    lastError = apiError
                case .httpError(let status, _) where [500, 502, 503, 504].contains(status):
                    lastError = apiError
                default:
                    // Do not rotate around authentication, access restrictions
                    // or explicit rate limits. Offline devices cannot fail over.
                    throw error
                }
                LoggingService.shared.logPlayerError("Playback source \(index + 1) unavailable", error: apiError)
            }
        }
        throw lastError
    }

    private typealias SourceDetails = (video: Video, streams: [Stream], captions: [Caption], storyboards: [Storyboard])

    private func requestFromSource(videoID: String, instance: Instance, limited: Bool) async throws -> SourceDetails {
        let service = contentService
        // Single-source installs retain their normal network timeout.
        guard limited else {
            return try await service.videoWithStreamsAndCaptionsAndStoryboards(id: videoID, instance: instance)
        }
        // URLSession's async data task cooperates with cancellation. Cancel the
        // old request before moving on, instead of flooding all ten servers.
        return try await withThrowingTaskGroup(of: SourceDetails.self) { group in
            group.addTask {
                try await service.videoWithStreamsAndCaptionsAndStoryboards(id: videoID, instance: instance)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw APIError.timeout
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw APIError.noStreams }
            return first
        }
    }
''' +s[b:]
p.write_text(s)
edit("Services/Player/PlayerService.swift","    private var originalStreams: [Stream] = []","""    private var originalStreams: [Stream] = []
    private var preferredPlaybackSourceID: UUID?
    private var playbackDetailsSource: (videoID: VideoID, instanceID: UUID)?""")
edit("Services/Player/PlayerService.swift","""        guard !originalStreams.isEmpty,
              let video = state.currentVideo,
              let instance = try? await findInstance(for: video) else { return }

        let newStreams""","""        guard !originalStreams.isEmpty,
              let video = state.currentVideo else { return }
        let source: Instance?
        if let origin = playbackDetailsSource, origin.videoID == video.id {
            source = instancesManager?.enabledInstances.first { $0.id == origin.instanceID }
        } else {
            source = try? await findInstance(for: video)
        }
        guard let instance = source else { return }

        let newStreams""")
edit("Services/Player/PlayerService.swift","        originalStreams = []\n        availableCaptions = []","        originalStreams = []\n        playbackDetailsSource = nil\n        availableCaptions = []")

edit("Views/Settings/EditSourceView.swift","""        // Check if we're enabling a Yattee Server instance
        let wasDisabled = !instance.isEnabled
        let willBeEnabled = isEnabled
        let isYatteeServer = instance.type == .yatteeServer

        if isYatteeServer && wasDisabled && willBeEnabled {
            let otherEnabled = appEnvironment?.instancesManager.enabledYatteeServerInstances ?? []
            if !otherEnabled.isEmpty {
                showingYatteeServerWarning = true
                return
            }
        }

        performSave()""","""        // Multiple enabled servers are supported for playback failover.
        performSave()""")
edit("Views/Settings/AddSource/AddRemoteServerView.swift","""                        if !appEnvironment.instancesManager.enabledYatteeServerInstances.isEmpty {
                            pendingYatteeServerInstance = instance
                            showingYatteeServerWarning = true
                        } else {
                            appEnvironment.instancesManager.add(instance)
                            finishAdding()
                        }""","""                        appEnvironment.instancesManager.add(instance)
                        finishAdding()""")
print("Multi-source playback lookup and source settings patches applied.")
