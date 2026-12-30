//
//  SearchViewModel.swift
//  Player
//
//  Looks for songs, videos, artists and albums on YouTube Music, and offers
//  searches while somebody types.
//

import SwiftUI

@Observable
@MainActor
final class SearchViewModel {
    /// What the results are for. Empty until something is searched for.
    private(set) var query = ""
    /// The tab that is open.
    private(set) var kind = PlayerMusic.Kind.songs
    /// Songs, or videos on their tab.
    private(set) var songs: [Video] = []
    private(set) var artists: [PlayerMusicArtist] = []
    private(set) var albums: [PlayerMusicAlbum] = []
    /// Who was searched for, when it was somebody.
    private(set) var topArtist: PlayerMusicArtist?
    private(set) var isSearching = false
    private(set) var isLoadingMore = false
    private(set) var problem: String?
    /// The search got no answer, and shows songs that are here already.
    private(set) var showsOwnOnly = false

    /// Offers while typing.
    private(set) var suggestions: [String] = []
    private(set) var hintedArtists: [PlayerMusicArtist] = []

    /// How to ask for the next ones, if there are more.
    private var more: String?
    private var searching: Task<Void, Never>?
    private var offering: Task<Void, Never>?
    private var findingArtist: Task<Void, Never>?
    private weak var library: DataManager?
    private weak var settings: SettingsManager?

    init(_ environment: AppEnvironment) {
        library = environment.dataManager
        settings = environment.settingsManager
    }

    var hasSearched: Bool { !query.isEmpty }
    var hasResults: Bool { !songs.isEmpty || !artists.isEmpty || !albums.isEmpty }
    var hasMore: Bool { more != nil }
    private var isIncognito: Bool { settings?.incognitoModeEnabled == true }

    // MARK: - Searching

    /// A new search starts with songs. The same words again are looked up again.
    func search(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return }
        stopOffering()
        if words != query {
            findingArtist?.cancel()
            (kind, topArtist) = (.songs, nil)
        }
        query = words
        if !isIncognito, settings?.saveRecentSearches != false { library?.addSearchQuery(words) }
        find()
    }

    /// Opens another tab for the same words. What was found before is there at once.
    func show(_ kind: PlayerMusic.Kind) {
        guard kind != self.kind, hasSearched else { return }
        self.kind = kind
        guard let known = PlayerMusic.knownResults(query, kind) else { return find() }
        searching?.cancel()
        empty()
        isSearching = false
        take(known)
    }

    func tryAgain() { if hasSearched { find() } }

    private func find() {
        searching?.cancel()
        LocalYouTubeKit.cancelSearchWarmup()
        empty()
        isSearching = true
        let words = query, kind = kind
        searching = Task {
            do {
                let found = try await results(for: words, kind)
                guard !Task.isCancelled else { return }
                take(found)
                PlayerCoverURLs.prefetch(songs)
                if !isIncognito { LocalYouTubeKit.warmSearchResults(songs) }
                if kind == .songs, topArtist == nil { findArtist(for: words) }
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
            }
            isSearching = false
        }
    }

    func loadMore() async {
        guard let from = more, !isLoadingMore, !isSearching else { return }
        isLoadingMore = true
        let found = try? await results(for: query, kind, after: from)
        // Something else was searched for in the meantime.
        guard more == from else { return }
        isLoadingMore = false
        // Without an answer the end of the list would ask again and again.
        guard let found else { return more = nil }
        take(found)
    }

    private func take(_ found: PlayerMusic.Results) {
        let mixesAreWanted = PlayerSongFilter.asksForMix(query)
        let known = Set(songs.map(\.id))
        songs += found.songs.filter { !known.contains($0.id) && (mixesAreWanted || !$0.isLongMix) }
        artists += found.artists.filter { artist in !artists.contains { $0.id == artist.id } }
        albums += found.albums.filter { album in !albums.contains { $0.id == album.id } }
        more = found.more
        showsOwnOnly = found.isOwnOnly
    }

    private func empty() {
        (songs, artists, albums, more, problem, isLoadingMore) = ([], [], [], nil, nil, false)
        showsOwnOnly = false
    }

    /// What YouTube Music finds. A link finds its song. When there is no answer,
    /// a key and the songs that are saved here help out.
    private func results(for query: String, _ kind: PlayerMusic.Kind, after more: String? = nil) async throws -> PlayerMusic.Results {
        if kind == .songs, more == nil, let id = PlayerDirectCatalog.videoID(from: query) {
            let song = await PlayerDirectCatalog.details(of: id)
            // A word that only looks like an ID is searched for.
            if song.title != id { return PlayerMusic.Results(songs: [song]) }
        }
        do {
            return try await PlayerMusic.search(query, kind, after: more)
        } catch {
            try Task.checkCancellation()
            guard kind == .songs, more == nil else { throw error }
            let own = library?.ownSongs(matching: query) ?? []
            guard let songs = try? await PlayerDirectCatalog.search(query, library: own) else { throw error }
            let known = Set(own.map(\.id))
            return PlayerMusic.Results(songs: songs, isOwnOnly: songs.allSatisfy { known.contains($0.id) })
        }
    }

    private func findArtist(for words: String) {
        findingArtist?.cancel()
        let songs = songs
        findingArtist = Task {
            let artist = await PlayerMusic.artist(for: words, songs: songs)
            guard !Task.isCancelled, query == words, let artist else { return }
            withAnimation(.easeOut(duration: 0.25)) { topArtist = artist }
        }
    }

    // MARK: - Typing

    /// The results of the last search make room for offers. Those stay until new ones are there.
    func offer(for text: String) {
        forgetResults()
        offering?.cancel()
        let words = text.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return stopOffering() }
        offering = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let hints = await PlayerMusic.hints(for: words)
            guard !Task.isCancelled else { return }
            (suggestions, hintedArtists) = (hints.searches, hints.artists)
        }
    }

    /// Nothing is typed any more.
    func clear() {
        forgetResults()
        stopOffering()
    }

    private func stopOffering() {
        offering?.cancel()
        (suggestions, hintedArtists) = ([], [])
    }

    private func forgetResults() {
        guard hasSearched else { return }
        searching?.cancel()
        findingArtist?.cancel()
        LocalYouTubeKit.cancelSearchWarmup()
        empty()
        (query, kind, topArtist, isSearching) = ("", .songs, nil, false)
    }
}
