//
//  SearchViewModel.swift
//  Yattee
//
//  Shared search logic for InstanceBrowseView and SearchView.
//

import Foundation
import SwiftUI

/// Unified search result item for displaying mixed content types.
enum SearchResultItem: Identifiable, Sendable {
    case video(Video, index: Int)
    case playlist(Playlist)

    var id: String {
        switch self {
        case .video(let video, _):
            return "video-\(video.id.id)"
        case .playlist(let playlist):
            return "playlist-\(playlist.id.id)"
        }
    }
}

/// Observable view model for search functionality.
@Observable
@MainActor
final class SearchViewModel {
    // MARK: - Configuration

    let instance: Instance
    private let contentService: ContentService
    private let deArrowProvider: DeArrowBrandingProvider?
    private weak var dataManager: DataManager?
    private weak var settingsManager: SettingsManager?

    // MARK: - Search State

    var filters = SearchFilters()
    
    /// Hide watched videos (controlled by view options, not filters)
    var hideWatchedVideos: Bool = false

    /// Hide Shorts (controlled by view options, not filters)
    var hideShorts: Bool = false

    /// Unified result items preserving API order (for InstanceBrowseView style display).
    private(set) var resultItems: [SearchResultItem] = []

    /// Separate video array for video queue functionality.
    private(set) var videos: [Video] = []

    /// Separate playlist array (for SearchView style display).
    private(set) var playlists: [Playlist] = []

    #if os(iOS)
    // MARK: - YouTube Music

    /// The tab that is open: songs, videos, artists or albums.
    private(set) var musicKind = PlayerMusic.Kind.songs
    private(set) var artists: [PlayerMusicArtist] = []
    private(set) var albums: [PlayerMusicAlbum] = []
    /// Who was searched for, when it was somebody.
    private(set) var topArtist: PlayerMusicArtist?
    /// Artists to offer while typing.
    private(set) var hintedArtists: [PlayerMusicArtist] = []
    /// How to ask for the next songs, videos, artists or albums.
    private var moreMusic: String?
    private var topArtistTask: Task<Void, Never>?
    /// The words that the artist above was looked up for.
    private var topArtistQuery = ""

    private var searchesMusic: Bool { instance.id == PlayerDirectCatalog.source.id }

    /// Opens another tab for the same words. What was found before is there at once.
    func show(_ kind: PlayerMusic.Kind) {
        guard kind != musicKind else { return }
        musicKind = kind
        guard hasSearched, !lastQuery.isEmpty else { return }
        guard var known = PlayerMusic.knownResults(lastQuery, kind) else {
            Task { await search(query: lastQuery) }
            return
        }
        searchTask?.cancel()
        filterVersion += 1
        if !PlayerSongFilter.asksForMix(lastQuery) { known.songs.removeAll(where: \.isLongMix) }
        videos = filterHiddenVideos(known.songs)
        resultItems = videos.enumerated().map { .video($1, index: $0) }
        artists = known.artists
        albums = known.albums
        moreMusic = known.more
        page = 1
        hasMoreResults = known.more != nil
        isSearching = false
        isLoadingMore = false
        errorMessage = nil
    }
    #endif

    // MARK: - UI State

    private(set) var isSearching = false
    private(set) var hasSearched = false
    private(set) var errorMessage: String?
    private(set) var suggestions: [String] = []
    private(set) var isFetchingSuggestions = false

    // MARK: - Pagination

    private(set) var page = 1
    private(set) var hasMoreResults = true
    private(set) var isLoadingMore = false

    // MARK: - Private

    private var searchTask: Task<Void, Never>?
    private var suggestionsTask: Task<Void, Never>?
    private var lastQuery: String = ""
    
    /// Incremented each time filters change to detect stale results.
    private var filterVersion: Int = 0

    // MARK: - Computed

    var hasResults: Bool {
        #if os(iOS)
        if !artists.isEmpty || !albums.isEmpty { return true }
        #endif
        return !resultItems.isEmpty || !videos.isEmpty || !playlists.isEmpty
    }

    // MARK: - Init

    init(
        instance: Instance,
        contentService: ContentService,
        deArrowProvider: DeArrowBrandingProvider? = nil,
        dataManager: DataManager? = nil,
        settingsManager: SettingsManager? = nil
    ) {
        self.instance = instance
        self.contentService = contentService
        self.deArrowProvider = deArrowProvider
        self.dataManager = dataManager
        self.settingsManager = settingsManager
    }

    // MARK: - Search Methods

    /// Performs a search with the given query.
    /// - Parameters:
    ///   - query: The search query
    ///   - resetResults: Whether to reset pagination and clear existing results
    func search(query: String, resetResults: Bool = true) async {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        guard !trimmedQuery.isEmpty else { return }
        
        // Cancel any in-flight search to prevent race conditions
        searchTask?.cancel()
        #if os(iOS)
        if instance.id == PlayerDirectCatalog.source.id {
            LocalYouTubeKit.cancelSearchWarmup()
        }
        #endif
        
        // Increment filter version to invalidate any pending results
        filterVersion += 1
        let versionAtStart = filterVersion
        let filtersAtStart = filters
        
        // Save to history if not in incognito mode and recent searches are enabled
        if resetResults, settingsManager?.incognitoModeEnabled != true,
           settingsManager?.saveRecentSearches != false {
            dataManager?.addSearchQuery(trimmedQuery)
        }

        if resetResults {
            page = 1
            hasMoreResults = true
            resultItems = []
            videos = []
            playlists = []
            #if os(iOS)
            artists = []
            albums = []
            moreMusic = nil
            if trimmedQuery != topArtistQuery { topArtist = nil }
            #endif
        }

        lastQuery = trimmedQuery
        hasSearched = true
        isSearching = true
        errorMessage = nil

        // Store the task so it can be cancelled if filters change
        searchTask = Task {
            do {
                let result: SearchResult
                #if os(iOS)
                if searchesMusic {
                    let found = try await music(for: trimmedQuery, after: resetResults ? nil : moreMusic)
                    guard versionAtStart == filterVersion else { return }
                    artists += found.artists.filter { artist in !artists.contains { $0.id == artist.id } }
                    albums += found.albums.filter { album in !albums.contains { $0.id == album.id } }
                    moreMusic = found.more
                    result = SearchResult(videos: found.songs, channels: [], playlists: [],
                                          orderedItems: found.songs.map { .video($0) }, nextPage: found.more == nil ? nil : page + 1)
                } else {
                    result = try await contentService.search(query: trimmedQuery, instance: instance,
                                                            page: page, filters: filtersAtStart)
                }
                #else
                result = try await contentService.search(query: trimmedQuery, instance: instance,
                                                        page: page, filters: filtersAtStart)
                #endif
                
                // Check if filters changed while we were waiting - discard stale results
                guard versionAtStart == filterVersion else { return }

                if resetResults {
                    // Fresh results
                    videos = filterHiddenVideos(result.videos)
                    #if os(iOS)
                    PlayerCoverURLs.prefetch(videos)
                    #endif
                    playlists = result.playlists

                    // Build unified result items from ordered items
                    resultItems = result.orderedItems.enumerated().compactMap { _, item in
                        switch item {
                        case .video(let video):
                            // Skip watched videos and Shorts if those filters are enabled
                            if isVideoHidden(video) {
                                return nil
                            }
                            if let index = videos.firstIndex(where: { $0.id == video.id }) {
                                return .video(video, index: index)
                            }
                            return nil
                        case .channel:
                            return nil
                        case .playlist(let playlist):
                            return .playlist(playlist)
                        }
                    }
                } else {
                    // Append with deduplication
                    let existingVideoIDs = Set(videos.map(\.id))
                    let existingPlaylistIDs = Set(playlists.map(\.id))

                    let filteredNewVideos = filterHiddenVideos(result.videos)
                    let newVideos = filteredNewVideos.filter { !existingVideoIDs.contains($0.id) }
                    let newPlaylists = result.playlists.filter { !existingPlaylistIDs.contains($0.id) }

                    // Append to separate arrays
                    videos.append(contentsOf: newVideos)
                    playlists.append(contentsOf: newPlaylists)

                    // Append to unified result items
                    for item in result.orderedItems {
                        switch item {
                        case .video(let video):
                            // Skip watched videos and Shorts if those filters are enabled
                            if isVideoHidden(video) {
                                continue
                            }
                            guard !existingVideoIDs.contains(video.id) else { continue }
                            let videoIndex = videos.firstIndex(where: { $0.id == video.id }) ?? videos.count - 1
                            resultItems.append(.video(video, index: videoIndex))
                        case .channel:
                            continue
                        case .playlist(let playlist):
                            guard !existingPlaylistIDs.contains(playlist.id) else { continue }
                            resultItems.append(.playlist(playlist))
                        }
                    }
                }

                hasMoreResults = result.nextPage != nil
                #if os(iOS)
                if searchesMusic, resetResults, settingsManager?.incognitoModeEnabled != true {
                    LocalYouTubeKit.warmSearchResults(videos)
                }
                if searchesMusic, resetResults, musicKind == .songs, trimmedQuery != topArtistQuery { findTopArtist(for: trimmedQuery) }
                if !searchesMusic {
                    prefetchBranding(for: result.videos)
                }
                #else
                prefetchBranding(for: result.videos)
                #endif
            } catch {
                // Check if filters changed - don't show error for stale request
                guard versionAtStart == filterVersion else { return }
                // Don't report cancellation errors
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                    #if os(iOS)
                    // Otherwise the end of the list asks again and again.
                    if searchesMusic, !resetResults { hasMoreResults = false }
                    #endif
                }
            }

            isSearching = false
            isLoadingMore = false
        }
        
        await searchTask?.value
    }

    /// Loads more search results for the current query.
    func loadMore() async {
        guard hasMoreResults, !isLoadingMore, !isSearching, !lastQuery.isEmpty else { return }
        isLoadingMore = true
        page += 1
        await search(query: lastQuery, resetResults: false)
    }

    /// Clears all search results and resets state.
    func clearResults() {
        searchTask?.cancel()
        #if os(iOS)
        if instance.id == PlayerDirectCatalog.source.id { LocalYouTubeKit.cancelSearchWarmup() }
        #endif
        resultItems = []
        videos = []
        playlists = []
        errorMessage = nil
        page = 1
        hasMoreResults = true
        hasSearched = false
        suggestions = []
        suggestionsTask?.cancel()
        lastQuery = ""
        #if os(iOS)
        clearMusic()
        hintedArtists = []
        #endif
    }

    /// Clears search results without clearing suggestions.
    /// Use when user is editing query but suggestions should persist.
    func clearSearchResults() {
        searchTask?.cancel()
        resultItems = []
        videos = []
        playlists = []
        errorMessage = nil
        page = 1
        hasMoreResults = true
        hasSearched = false
        lastQuery = ""
        #if os(iOS)
        clearMusic()
        #endif
    }

    #if os(iOS)
    /// A new search starts with songs.
    private func clearMusic() {
        artists = []
        albums = []
        topArtist = nil
        topArtistTask?.cancel()
        topArtistQuery = ""
        moreMusic = nil
        musicKind = .songs
    }

    /// What YouTube Music finds for the open tab. A link finds its song. When
    /// there is no answer, a key and the songs that are saved here help out.
    private func music(for query: String, after more: String?) async throws -> PlayerMusic.Results {
        if musicKind == .songs, more == nil, let id = PlayerDirectCatalog.videoID(from: query) {
            let song = await PlayerDirectCatalog.details(of: id)
            // A word that only looks like an ID is searched for.
            if song.title != id { return PlayerMusic.Results(songs: [song]) }
        }
        do {
            var found = try await PlayerMusic.search(query, musicKind, after: more)
            if !PlayerSongFilter.asksForMix(query) { found.songs.removeAll(where: \.isLongMix) }
            return found
        } catch {
            try Task.checkCancellation()
            guard musicKind == .songs, more == nil else { throw error }
            let own = dataManager?.ownSongs(matching: query) ?? []
            guard let songs = try? await PlayerDirectCatalog.search(query, library: own) else { throw error }
            return PlayerMusic.Results(songs: songs)
        }
    }

    private func findTopArtist(for query: String) {
        topArtistTask?.cancel()
        topArtistQuery = query
        let songs = videos
        topArtistTask = Task {
            let artist = await PlayerMusic.artist(for: query, songs: songs)
            guard !Task.isCancelled, lastQuery == query, let artist else { return }
            withAnimation(.easeOut(duration: 0.25)) { topArtist = artist }
        }
    }
    #endif

    // MARK: - Suggestions

    /// Fetches search suggestions for the given query with debouncing.
    func fetchSuggestions(for query: String) {
        suggestionsTask?.cancel()

        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        guard !trimmedQuery.isEmpty else {
            suggestions = []
            isFetchingSuggestions = false
            return
        }
        #if os(iOS)
        if searchesMusic {
            suggestionsTask = Task {
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                let hints = await PlayerMusic.hints(for: trimmedQuery)
                guard !Task.isCancelled else { return }
                suggestions = hints.searches
                hintedArtists = hints.artists
            }
            return
        }
        #endif

        isFetchingSuggestions = true

        suggestionsTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms debounce
            guard !Task.isCancelled else { return }

            do {
                let results = try await contentService.searchSuggestions(
                    query: trimmedQuery,
                    instance: instance
                )
                guard !Task.isCancelled else { return }
                suggestions = results
                isFetchingSuggestions = false
            } catch {
                // Only clear suggestions on actual errors, not cancellation
                guard !Task.isCancelled else { return }
                suggestions = []
                isFetchingSuggestions = false
            }
        }
    }

    /// Cancels any pending suggestions fetch.
    func cancelSuggestions() {
        suggestionsTask?.cancel()
        suggestions = []
        #if os(iOS)
        hintedArtists = []
        #endif
        isFetchingSuggestions = false
    }

    // MARK: - Private

    private func prefetchBranding(for videos: [Video]) {
        guard let deArrowProvider else { return }
        let youtubeIDs = videos.compactMap { video -> String? in
            if case .global = video.id.source { return video.id.videoID }
            return nil
        }
        deArrowProvider.prefetch(videoIDs: youtubeIDs)
    }
    
    /// Filters out watched videos and Shorts when those filters are enabled.
    private func filterHiddenVideos(_ videos: [Video]) -> [Video] {
        var videos = videos

        if hideShorts {
            videos = videos.filter { !$0.isKnownShort }
        }

        guard hideWatchedVideos, let dataManager else {
            return videos
        }
        
        let watchMap = dataManager.watchEntriesMap()
        return videos.filter { video in
            guard let entry = watchMap[video.id.videoID] else { return true }
            return !entry.isFinished
        }
    }

    /// Whether the view options hide this video from results.
    private func isVideoHidden(_ video: Video) -> Bool {
        (hideShorts && video.isKnownShort) || (hideWatchedVideos && isVideoWatched(video))
    }
    
    /// Checks if a video is watched (finished).
    private func isVideoWatched(_ video: Video) -> Bool {
        guard let dataManager else { return false }
        let watchMap = dataManager.watchEntriesMap()
        guard let entry = watchMap[video.id.videoID] else { return false }
        return entry.isFinished
    }
}
