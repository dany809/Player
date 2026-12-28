#!/usr/bin/env python3
"""Music-first Home, related tracks, and less network contention during playback."""
from pathlib import Path
root=Path("Player-Yattee/Yattee")
def edit(path, old, new, count=1):
    p=root/path
    s=p.read_text()
    if s.count(old)!=count: raise RuntimeError(f"{path}: expected {count}, found {s.count(old)}: {old[:90]}")
    p.write_text(s.replace(old,new))
home="Views/Home/HomeView.swift"
p=root/home
s=p.read_text()
a=s.index("                        #if os(iOS)\n                        PlayerHomeHero(")
b=s.index("                        homeContent",a)
s=s[:a]+"                        Spacer().frame(height: 12)\n"+s[b:]
p.write_text(s)
edit(home,"    @State private var recentHistory: [WatchEntry] = []","""    @State private var recentHistory: [WatchEntry] = []
    #if os(iOS)
    @State private var suggestedSongs: [Video] = []
    @State private var suggestedSeedID: VideoID?
    @State private var suggestionsLoading = false
    #endif""")
edit(home,"""    private var homeContent: some View {
        #if !os(tvOS)""","""    private var homeContent: some View {
        #if os(iOS)
        if recentBookmarks.isEmpty {
            sectionHeader(title: "Favorites") {
                appEnvironment?.navigationCoordinator.navigate(to: .bookmarks)
            }
            homeMessage("Heart a song to save it here.")
        } else {
            bookmarksSection
        }
        if case .server = historyDisplayMode {
            if let videos = serverHistory?.videos, !videos.isEmpty {
                serverHistorySection(videos: videos)
            } else {
                sectionHeader(title: "History") {
                    appEnvironment?.navigationCoordinator.navigate(to: .history)
                }
                homeMessage("Your recently played songs appear here.")
            }
        } else if recentHistory.isEmpty {
            sectionHeader(title: "History") {
                appEnvironment?.navigationCoordinator.navigate(to: .history)
            }
            homeMessage("Your recently played songs appear here.")
        } else {
            historySection
        }
        recommendationsSection
        #else
        #if !os(tvOS)""")
edit(home,"""        customizeButton
        #endif
    }

    // MARK: - Section Header Helper""","""        customizeButton
        #endif
        #endif
    }

    #if os(iOS)
    private func homeMessage(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
    }

    private func isMusicCandidate(_ video: Video) -> Bool {
        if case .global(let provider) = video.id.source { return provider == ContentSource.youtubeProvider }
        return false
    }

    private var recommendationSeed: Video? {
        guard settingsManager?.incognitoModeEnabled != true else { return nil }
        if let current = appEnvironment?.playerService.state.currentVideo, isMusicCandidate(current) {
            return current
        }
        let history: [Video]
        if case .server = historyDisplayMode {
            history = serverHistory?.videos ?? []
        } else {
            history = recentHistory.map { $0.toVideo() }
        }
        return (history + recentBookmarks.map { $0.toVideo() }).first { isMusicCandidate($0) }
    }

    private var recommendationTaskKey: String {
        let player = appEnvironment?.playerService.state
        let instance = appEnvironment?.instancesManager.activeInstance?.id.uuidString ?? "none"
        let account = contextAccount?.id.uuidString ?? "local"
        return [instance, account, recommendationSeed?.id.videoID ?? "none",
                String(describing: player?.playbackState),
                String(settingsManager?.incognitoModeEnabled == true)].joined(separator: "|")
    }

    private var recommendations: [Video] {
        guard let seed = recommendationSeed else { return [] }
        let items = seed.relatedVideos ?? (suggestedSeedID == seed.id ? suggestedSongs : [])
        var seen = Set<VideoID>()
        return Array(items.filter { $0.id != seed.id && seen.insert($0.id).inserted }.prefix(12))
    }

    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("You May Like")
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 8)
            if recommendations.isEmpty {
                if suggestionsLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(20)
                } else {
                    homeMessage("Recommendations appear as you listen.")
                }
            } else {
                let items = recommendations
                VideoListContent(listStyle: listStyle) {
                    ForEach(Array(items.enumerated()), id: \\.element.id) { index, song in
                        VideoListRow(isLast: index == items.count - 1, rowStyle: .regular, listStyle: listStyle) {
                            VideoRowView(video: song, style: .regular, disableInternalTapHandling: true)
                                .tappableVideo(song, queueSource: .manual, sourceLabel: "You May Like",
                                               videoList: items, videoIndex: index, loadMoreVideos: nil)
                        }
                    }
                }
            }
        }
        .task(id: recommendationTaskKey) {
            await loadRecommendations()
        }
    }

    private func loadRecommendations() async {
        guard let env = appEnvironment, let seed = recommendationSeed else { return }
        // Reuse details from playback. Do not compete with an active stream lookup.
        if let related = seed.relatedVideos {
            suggestedSeedID = seed.id
            suggestedSongs = related
            return
        }
        guard env.playerService.state.currentVideo == nil,
              suggestedSeedID != seed.id,
              let instance = env.instancesManager.instance(for: seed) else { return }
        let key = recommendationTaskKey
        suggestionsLoading = true
        defer { if recommendationTaskKey == key { suggestionsLoading = false } }
        do {
            try await Task.sleep(for: .milliseconds(750))
            try Task.checkCancellation()
            let details = try await env.contentService.video(id: seed.id.videoID, instance: instance)
            guard !Task.isCancelled, recommendationTaskKey == key else { return }
            suggestedSeedID = seed.id
            suggestedSongs = details.relatedVideos ?? []
        } catch {}
    }
    #endif

    // MARK: - Section Header Helper""".replace("\\\\.", "\\."))
# Existing section views keep the same data, rows, and navigation.
edit(home,'sectionHeader(title: "home.recentBookmarks.title")','sectionHeader(title: "Favorites")')
edit(home,'sectionHeader(title: "home.recentHistory.title")','sectionHeader(title: "History")',2)
edit(home,"""    private func loadData() {
        loadPlaylistsData()""","""    private func loadData() {
        #if os(iOS)
        loadBookmarksData()
        loadHistoryData()
        #else
        loadPlaylistsData()""")
edit(home,"""        appEnvironment?.settingsManager.removeAllHomeMediaSourceSections()
    }""","""        appEnvironment?.settingsManager.removeAllHomeMediaSourceSections()
        #endif
    }""")
edit(home,"""        .task {
            await feedCache.loadFromDiskIfNeeded()""","""        .task {
            #if !os(iOS)
            await feedCache.loadFromDiskIfNeeded()""")
edit(home,"""            await refreshHomeInstanceContent()
        }""","""            await refreshHomeInstanceContent()
            #endif
        }""")
for method in ("loadPlaylistsData()", "loadChannelsData()", "refreshFeedIfNeeded()"):
    p=root/home
    s=p.read_text()
    # Wrap calls made by notifications without changing declarations.
    start=s.index("    private func dataObservers")
    end=s.index("    // MARK: - Main Content",start)
    chunk=s[start:end].replace("            "+method, "            #if !os(iOS)\n            "+method+"\n            #endif")
    p.write_text(s[:start]+chunk+s[end:])

# Music deck is inserted by music-player.py first.
panel="Views/Player/PortraitDetailsPanel.swift"
edit(panel,"""                PlayerMusicDeck(
                    player: playerService,
                    audioOnly: appEnvironment?.settingsManager.audioOnlyModeEnabled ?? false
                )
                .padding(.bottom, 48)""","""                VStack(alignment: .leading, spacing: 12) {
                    PlayerMusicDeck(
                        player: playerService,
                        audioOnly: appEnvironment?.settingsManager.audioOnlyModeEnabled ?? false
                    )
                    let related = playerService.state.currentVideo?.relatedVideos ?? []
                    let queued = playerService.state.queue.map { $0.video }
                    let songs = related.isEmpty ? queued : related
                    if !songs.isEmpty {
                        Divider().padding(.horizontal, 20)
                        Text(related.isEmpty ? "Up Next" : "Related Songs")
                            .font(.title3.weight(.bold))
                            .padding(.horizontal, 20)
                        LazyVStack(spacing: 10) {
                            ForEach(Array(songs.enumerated()), id: \\.offset) { index, song in
                                VideoRowView(video: song, style: .regular, disableInternalTapHandling: true)
                                    .tappableVideo(song, queueSource: .manual,
                                                   sourceLabel: related.isEmpty ? "Up Next" : "Related Songs",
                                                   videoList: songs, videoIndex: index, loadMoreVideos: nil)
                                if index < songs.count - 1 { Divider().padding(.leading, 100) }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.bottom, 16)""".replace("\\\\.", "\\."))

# Restore MPV readiness timing and original queue behavior by not applying fast-start.py.
# Retain a shorter optional cache wait, but don't shorten network timeouts.
service="Services/Player/PlayerService.swift"
edit(service,"        let startupStartedAt = Date()","""        let startupStartedAt = Date()
        #if os(iOS)
        queueManager?.cancelStreamPreload()
        #endif""")
edit(service,"""                _ = await mpvBackend.waitForBuffer(minimumBuffer: bufferTime, timeout: bufferTime <= 1 ? 2 : 5)""","""                let remaining = 2.0 - Date().timeIntervalSince(startupStartedAt)
                if bufferTime <= 1 {
                    if remaining > 0.15 {
                        _ = await mpvBackend.waitForBuffer(minimumBuffer: min(bufferTime, 0.5), timeout: min(0.5, remaining))
                    }
                } else {
                    _ = await mpvBackend.waitForBuffer(minimumBuffer: bufferTime, timeout: 5)
                }""")
queue="Services/Player/QueueManager.swift"
edit(queue,"    private var preloadTask: Task<Void, Never>?","""    private var preloadTask: Task<Void, Never>?

    func cancelStreamPreload() {
        preloadTask?.cancel()
        preloadTask = nil
    }""")
edit(queue,"""        preloadTask = Task {
            await performStreamPreload(for: nextItem, at: 0)
        }""","""        preloadTask = Task {
            #if os(iOS)
            // Give the selected song priority over speculative network requests.
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, playerState.playbackState == .playing,
                  playerState.queue.first?.id == nextItem.id else { return }
            #endif
            await performStreamPreload(for: nextItem, at: 0)
        }""")
print("Home, related songs, and playback network priority patches applied.")
