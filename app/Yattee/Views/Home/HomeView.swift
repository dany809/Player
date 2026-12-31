//
//  HomeView.swift
//  Player
//
//  Home: the song on the card, what was played and saved, and what goes with it.
//

import SwiftUI

struct HomeView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var sheetTransition
    /// Ready to show. Making them takes a moment, and this page redraws whenever
    /// playback changes.
    @State private var savedSongs: [Video] = []
    /// Without hours-long mixes, which stay on the History page.
    @State private var playedSongs: [Video] = []
    @State private var historyReload: Task<Void, Never>?
    @State private var suggestedSongs: [Video] = []
    @State private var suggestedSeedID: VideoID?
    @State private var isSuggesting = false
    @State private var showsSettings = false
    @State private var mixes = PlayerMixes.shared
    @State private var recap: PlayerRecap?

    /// Songs in a section.
    private static let length = 12

    private var dataManager: DataManager? { appEnvironment?.dataManager }
    private var settingsManager: SettingsManager? { appEnvironment?.settingsManager }

    var body: some View {
        page
            .navigationTitle("Listen now")
            .navigationSubtitleIfAvailable(
                settingsManager?.incognitoModeEnabled == true ? String(localized: "home.incognitoMode.subtitle") : nil
            )
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsSettings = true } label: { Image(icon: "gear") }
                        .tint(Color.primary)
                        .accessibilityIdentifier("home.settingsButton")
                        .accessibilityLabel(String(localized: "settings.title"))
                        .liquidGlassTransitionSource(id: "homeSettings", in: sheetTransition)
                }
            }
            .sheet(isPresented: $showsSettings) {
                SettingsView().liquidGlassSheetContent(sourceID: "homeSettings", in: sheetTransition)
            }
            .dismissesOnExternalNavigation($showsSettings)
            .onAppear {
                load()
                openPendingSettings()
            }
            .onChange(of: appEnvironment?.navigationCoordinator.router.pendingSettingsSheet) { openPendingSettings() }
            .onChange(of: scenePhase) { if scenePhase == .active { load() } }
            .onChange(of: appEnvironment?.navigationCoordinator.isPlayerExpanded) { _, isExpanded in
                if isExpanded == false { reloadHistorySoon() }
            }
            .onChange(of: appEnvironment?.navigationCoordinator.router.selection) { _, tab in
                if tab == .home { load() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .bookmarksDidChange)) { _ in loadSaved() }
            .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in reloadHistorySoon() }
    }

    private var page: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if dataManager?.storeProblem != nil { PlayerLibraryCard() }
                if isEmpty {
                    PlayerHomeWelcome { appEnvironment?.navigationCoordinator.router.select(.search) }
                } else {
                    sections
                }
            }
            // The first header needs less air than the ones between sections.
            .padding(.top, -18)
            .padding(.bottom, 24)
        }
        .background { PlayerPageBackground() }
        .task(id: likelySongs.map(\.id)) {
            // Not while the page itself is still coming in.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await LocalYouTubeKit.prepare(likelySongs, using: appEnvironment)
        }
        // Also the next morning, when the app was never closed, and once there is a connection.
        .task(id: "\(scenePhase == .active) \(isOffline)") {
            guard scenePhase == .active else { return }
            // Mixes ask YouTube Music a few times, so they wait until Home has settled.
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let appEnvironment else { return }
            await mixes.refresh(appEnvironment)
        }
    }

    /// Nothing saved, played or suggested yet.
    private var isEmpty: Bool { savedSongs.isEmpty && playedSongs.isEmpty && seed == nil }

    // MARK: - Sections

    /// The song on the card: the current one, or the last one played.
    private var heroSong: Video? { appEnvironment?.playerService.state.currentVideo ?? playedSongs.first }

    @ViewBuilder
    private var sections: some View {
        if let heroSong {
            PlayerHomeHero(
                video: heroSong, queueSource: .manual, sourceLabel: String(localized: "queue.source.history"), videos: played
            )
            .padding(.top, 22)
        }
        history
        madeForYou
        favorites
        suggestions
    }

    private var played: [Video] { Array(playedSongs.prefix(Self.length)) }

    @ViewBuilder
    private var history: some View {
        header("History") { appEnvironment?.navigationCoordinator.navigate(to: .history) }
        if played.isEmpty {
            message("Your recently played songs appear here.", icon: "clock")
        } else {
            PlayerSongTiles(
                videos: played, queueSource: .manual, sourceLabel: String(localized: "queue.source.history"), context: .history
            ) { video in
                [VideoContextAction(String(localized: "home.history.remove"), systemImage: "trash", role: .destructive) {
                    dataManager?.removeFromHistory(videoID: video.id.videoID)
                    load()
                }]
            }
        }
    }

    /// Mixes and the recap of the month, once there is enough to make them from.
    @ViewBuilder
    private var madeForYou: some View {
        if settingsManager?.incognitoModeEnabled != true {
            if !mixes.mixes.isEmpty {
                title("Made for You")
                PlayerMixShelf(mixes: mixes.mixes) { appEnvironment?.navigationCoordinator.navigate(to: .mix($0)) }
            }
            if let recap {
                PlayerRecapCard(recap: recap) { appEnvironment?.navigationCoordinator.navigate(to: .recap(recap.month)) }
                    .padding(.top, 34)
            }
        }
    }

    @ViewBuilder
    private var favorites: some View {
        header("Favorites") { appEnvironment?.navigationCoordinator.navigate(to: .bookmarks) }
        if savedSongs.isEmpty {
            message("Heart a song to save it here.", icon: "heart")
        } else {
            PlayerCoverShelf(
                videos: Array(savedSongs.prefix(Self.length)), queueSource: .library(id: QueueSource.favorites),
                sourceLabel: String(localized: "queue.source.bookmarks"), context: .bookmarks
            ) { video in
                [VideoContextAction(String(localized: "home.bookmarks.remove"), systemImage: "trash", role: .destructive) {
                    dataManager?.removeBookmark(for: video.id.videoID)
                    load()
                }]
            } wholeList: {
                dataManager?.songs(inLibrary: QueueSource.favorites) ?? []
            }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("You May Like", space: 8)
            let songs = recommendations
            if !songs.isEmpty {
                PlayerSongRows(songs: songs, label: "You May Like")
            } else if isSuggesting {
                ForEach(0..<4, id: \.self) { PlayerWaitingRow(index: $0).padding(.vertical, 6) }
                    .padding(.horizontal, PlayerLayout.margin)
            } else {
                if isOffline {
                    message("You're offline. Recommendations come back with the connection.", icon: "wifi.slash")
                } else {
                    message("Recommendations appear as you listen.", icon: "sparkles")
                }
            }
        }
        .task(id: suggestionKey) { await suggest() }
    }

    // MARK: - Parts

    /// The title of a section that has no page of its own.
    private func title(_ title: LocalizedStringKey, space: CGFloat = 14) -> some View {
        Text(title)
            .font(.playerDisplay(.headline))
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.top, 34)
            .padding(.bottom, space)
    }

    /// The title of a section, which opens its page.
    private func header(_ title: LocalizedStringKey, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Text(title).font(.playerDisplay(.headline))
                Image(icon: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle(scale: 0.98))
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 34)
        .padding(.bottom, 14)
    }

    private func message(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(icon: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 54, height: 54)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.vertical, 6)
    }

    // MARK: - Suggestions

    private func isFromYouTube(_ video: Video) -> Bool {
        if case .global(let provider) = video.id.source { return provider == ContentSource.youtubeProvider }
        return false
    }

    /// The song that suggestions go with.
    private var seed: Video? {
        guard settingsManager?.incognitoModeEnabled != true else { return nil }
        if let current = appEnvironment?.playerService.state.currentVideo, isFromYouTube(current) { return current }
        return playedSongs.first(where: isFromYouTube) ?? savedSongs.first(where: isFromYouTube)
    }

    private var isOffline: Bool { appEnvironment?.connectivityMonitor.isOnline == false }

    private var suggestionKey: String {
        [isOffline ? "offline" : "", seed?.id.videoID ?? "none", String(describing: appEnvironment?.playerService.state.playbackState),
         String(settingsManager?.incognitoModeEnabled == true)].joined(separator: "|")
    }

    private var recommendations: [Video] {
        guard let seed else { return [] }
        let songs = seed.relatedVideos ?? (suggestedSeedID == seed.id ? suggestedSongs : [])
        var seen = Set<VideoID>()
        return Array(songs.filter { $0.id != seed.id && seen.insert($0.id).inserted }.prefix(12))
    }

    private func suggest() async {
        guard let appEnvironment, let seed else { return }
        // What playback has found already. Nothing competes with looking a song up.
        if let related = seed.relatedVideos {
            PlayerCoverURLs.prefetch(related)
            suggestedSeedID = seed.id
            suggestedSongs = related
            return
        }
        guard appEnvironment.playerService.state.currentVideo == nil, suggestedSeedID != seed.id else { return }
        let key = suggestionKey
        isSuggesting = true
        defer { if suggestionKey == key { isSuggesting = false } }
        let songs = await PlayerDirectCatalog.recommendations(seed: seed) { savedSongs + playedSongs }
        guard !Task.isCancelled, suggestionKey == key else { return }
        PlayerCoverURLs.prefetch(songs)
        suggestedSeedID = seed.id
        suggestedSongs = songs
    }

    /// The songs one is most likely to tap: on the card, and first in each row.
    private var likelySongs: [Video] {
        [heroSong].compactMap { $0 } + playedSongs.prefix(2) + savedSongs.prefix(2) + recommendations.prefix(1)
    }

    // MARK: - Loading

    private func load() {
        loadSaved()
        loadHistory()
    }

    private func loadSaved() {
        savedSongs = (dataManager?.bookmarks(limit: 50) ?? []).map { $0.toVideo() }
    }

    private func loadHistory() {
        playedSongs = (dataManager?.watchHistory(limit: 50) ?? []).map { $0.toVideo() }.filter { !$0.isLongMix }
        Task {
            await PlayerPlayLog.shared.load()
            let found = await PlayerRecap.read(PlayerPlayLog.shared.plays).recap
            // At the start of a month the last one is still worth a look.
            recap = found.flatMap { $0.isOver && Date().timeIntervalSince($0.month) > 45 * 86400 ? nil : $0 }
        }
    }

    /// A song change writes to the history more than once, and closing the player
    /// moves the whole screen. One reload after that is enough.
    private func reloadHistorySoon() {
        historyReload?.cancel()
        historyReload = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            loadHistory()
        }
    }

    /// Opens Settings when something outside of Home asks for them. A moment
    /// later, because the same request also closes sheets.
    private func openPendingSettings() {
        guard let router = appEnvironment?.navigationCoordinator.router, router.pendingSettingsSheet else { return }
        router.pendingSettingsSheet = false
        Task { showsSettings = true }
    }
}
