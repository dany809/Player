//
//  SidebarManager.swift
//  Yattee
//
//  Manages sidebar content by loading user data (playlists, sources)
//  and generating sidebar items for the TabSection-based navigation.
//

import Foundation
import Combine

/// Manages sidebar state and content generation.
@Observable @MainActor
final class SidebarManager {
    // MARK: - Published Items

    /// Playlist items for the Playlists section, following the data context the
    /// same way the Playlists screen does. Remote lists are read live from the
    /// cache so a create/rename/delete made anywhere shows up here too.
    var playlistItems: [SidebarItem] {
        if case let .account(accountID) = effectiveContext {
            guard var playlists = remotePlaylistsCache?.playlists(for: accountID) else { return [] }
            if settingsManager?.sidebarPlaylistsLimitEnabled ?? false {
                let maxPlaylists = settingsManager?.sidebarMaxPlaylists ?? SettingsManager.defaultSidebarMaxPlaylists
                playlists = Array(playlists.prefix(maxPlaylists))
            }
            return playlists.map { SidebarItem.from(remotePlaylist: $0, accountID: accountID) }
        }
        return localPlaylistItems
    }

    /// The local half behind the computed section above.
    private var localPlaylistItems: [SidebarItem] = []

    /// Media source items for the Media Sources section.
    private(set) var mediaSourceItems: [SidebarItem] = []

    /// Instance items for the Sources section.
    private(set) var instanceItems: [SidebarItem] = []

    /// All source items (instances + media sources) combined and sorted.
    /// This is the primary property to use for displaying sources in a unified list.
    private(set) var sortedSourceItems: [SidebarItem] = []

    /// Whether there are no source items at all.
    var hasNoSources: Bool {
        instanceItems.isEmpty && mediaSourceItems.isEmpty
    }

    // MARK: - Dependencies

    private weak var dataManager: DataManager?
    private weak var settingsManager: SettingsManager?
    private weak var mediaSourcesManager: MediaSourcesManager?
    private weak var instancesManager: InstancesManager?
    private weak var accountsManager: AccountsManager?
    private weak var remotePlaylistsCache: RemotePlaylistsCache?
    private weak var contextValidator: DataContextValidator?
    private var cancellables = Set<AnyCancellable>()

    /// The context the sections follow — the same fallback the data screens
    /// apply, so an unavailable account leaves the sidebar on local data too.
    private var effectiveContext: DataContext {
        contextValidator?.effectiveContext ?? accountsManager?.currentContext ?? .local
    }

    /// One fetch per account per visit: a cold cache triggers a load, a failed
    /// one stays empty until the context is switched again.
    private var attemptedPlaylistFetches: Set<UUID> = []
    
    // MARK: - Cached Data (to avoid repeated DB queries during layout)
    
    private var cachedPlaylists: [LocalPlaylist] = []

    // MARK: - Initialization

    init() {
        setupNotificationObservers()
    }

    /// Configure the manager with dependencies.
    func configure(
        dataManager: DataManager,
        settingsManager: SettingsManager,
        mediaSourcesManager: MediaSourcesManager? = nil,
        instancesManager: InstancesManager? = nil,
        accountsManager: AccountsManager? = nil,
        remotePlaylistsCache: RemotePlaylistsCache? = nil,
        contextValidator: DataContextValidator? = nil
    ) {
        self.dataManager = dataManager
        self.settingsManager = settingsManager
        self.mediaSourcesManager = mediaSourcesManager
        self.instancesManager = instancesManager
        self.accountsManager = accountsManager
        self.remotePlaylistsCache = remotePlaylistsCache
        self.contextValidator = contextValidator
        loadData()
    }

    // MARK: - Data Loading

    /// Loads playlists, media sources, and instances.
    func loadData() {
        loadPlaylists()
        loadSources()
    }

    /// Warms the remote playlists cache for the current account once; the
    /// computed `playlistItems` reads the cache live, so nothing to apply here.
    private func fetchRemotePlaylistsIfNeeded() {
        guard case let .account(accountID) = effectiveContext,
              let remotePlaylistsCache,
              remotePlaylistsCache.playlists(for: accountID) == nil,
              let accountsManager,
              let account = accountsManager.account(id: accountID),
              let instance = accountsManager.instance(for: account),
              instance.type.accountCapabilities.supportsPlaylistReads,
              !attemptedPlaylistFetches.contains(accountID)
        else { return }
        attemptedPlaylistFetches.insert(accountID)

        Task {
            try? await remotePlaylistsCache.refreshList(for: account)
        }
    }

    /// Loads playlist items from local playlists.
    private func loadPlaylists() {
        guard let dataManager else { return }

        // Cache playlists for use in thumbnailURL(for:)
        cachedPlaylists = dataManager.playlists()
        let sortOrder = settingsManager?.sidebarPlaylistSort ?? .alphabetical
        let limitEnabled = settingsManager?.sidebarPlaylistsLimitEnabled ?? false
        let maxPlaylists = settingsManager?.sidebarMaxPlaylists ?? SettingsManager.defaultSidebarMaxPlaylists

        // Sort playlists
        let sortedPlaylists: [LocalPlaylist]
        switch sortOrder {
        case .alphabetical:
            sortedPlaylists = cachedPlaylists.sorted(by: { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending })
        case .lastUpdated:
            sortedPlaylists = cachedPlaylists.sorted(by: { $0.updatedAt > $1.updatedAt })
        }

        // Apply limit if enabled
        if limitEnabled {
            localPlaylistItems = sortedPlaylists
                .prefix(maxPlaylists)
                .map { SidebarItem.from(playlist: $0) }
        } else {
            localPlaylistItems = sortedPlaylists
                .map { SidebarItem.from(playlist: $0) }
        }

        fetchRemotePlaylistsIfNeeded()
    }

    /// Loads instance and media source items with sorting and limiting.
    /// Builds a unified sortedSourceItems list for display.
    private func loadSources() {
        let sortOrder = settingsManager?.sidebarSourceSort ?? .name
        let limitEnabled = settingsManager?.sidebarSourcesLimitEnabled ?? false
        let maxSources = settingsManager?.sidebarMaxSources ?? SettingsManager.defaultSidebarMaxSources

        // Get raw data
        let instances = instancesManager?.enabledInstances ?? []
        let mediaSources = mediaSourcesManager?.enabledSources ?? []

        // Build combined list with sort keys
        struct SourceEntry {
            let item: SidebarItem
            let name: String
            let date: Date
            let typeOrder: Int  // For type sorting: instances (0-99), media sources (100-199)
        }

        var entries: [SourceEntry] = []

        // Add instances
        for instance in instances {
            let item = SidebarItem.from(instance: instance)
            // Type order: group by instance type (invidious=0, piped=1, yatteeServer=3)
            let typeOrder: Int
            switch instance.type {
            case .invidious: typeOrder = 0
            case .piped: typeOrder = 1
            case .yatteeServer: typeOrder = 3
            }
            entries.append(SourceEntry(item: item, name: instance.displayName, date: instance.dateAdded, typeOrder: typeOrder))
        }

        // Add media sources (type order 100 to come after instances when sorting by type)
        for source in mediaSources {
            let item = SidebarItem.from(mediaSource: source)
            // All media sources use same typeOrder (100) to sort alphabetically together
            entries.append(SourceEntry(item: item, name: source.name, date: source.dateAdded, typeOrder: 100))
        }

        // Sort combined list
        switch sortOrder {
        case .name:
            entries.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .type:
            // Sort by type order, then by name within each type
            entries.sort { a, b in
                if a.typeOrder != b.typeOrder {
                    return a.typeOrder < b.typeOrder
                }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        case .lastAdded:
            entries.sort { $0.date > $1.date }
        }

        // Apply limit if enabled
        if limitEnabled {
            entries = Array(entries.prefix(maxSources))
        }

        // Update the unified sorted list
        sortedSourceItems = entries.map { $0.item }

        // Also update legacy separate lists for backwards compatibility
        instanceItems = sortedSourceItems.filter { $0.isInstance }
        mediaSourceItems = sortedSourceItems.filter { $0.isMediaSource }
    }

    // MARK: - Notification Observers

    private func setupNotificationObservers() {
        NotificationCenter.default.publisher(for: .playlistsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.loadPlaylists()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .mediaSourcesDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.loadSources()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .instancesDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.loadSources()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .sidebarSettingsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.loadData()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .dataContextDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // A fresh visit deserves a fresh attempt, even at a cache that
                // failed to fill last time.
                self?.attemptedPlaylistFetches.removeAll()
                self?.fetchRemotePlaylistsIfNeeded()
            }
            .store(in: &cancellables)
    }

    // MARK: - Playlist Data Access

    /// Returns thumbnail URL for a playlist sidebar item.
    /// Uses cached playlists to avoid repeated DB queries during layout.
    func thumbnailURL(for item: SidebarItem) -> URL? {
        switch item {
        case .playlist(let id, _):
            return cachedPlaylists.first { $0.id == id }?.thumbnailURL
        case .remotePlaylist(let id, _, let accountID):
            return remotePlaylistsCache?.playlists(for: accountID)?
                .first { $0.id == id }?.thumbnailURL
        default:
            return nil
        }
    }
}

// MARK: - Playlist Sort Order

/// Defines how playlists are sorted in the sidebar.
enum SidebarPlaylistSort: String, Codable, CaseIterable, Identifiable {
    case alphabetical
    case lastUpdated

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .alphabetical:
            return String(localized: "sidebar.playlist.sort.alphabetical")
        case .lastUpdated:
            return String(localized: "sidebar.playlist.sort.lastUpdated")
        }
    }
}

// MARK: - Source Sort Order

/// Defines how sources (instances + media sources) are sorted in the sidebar.
enum SidebarSourceSort: String, Codable, CaseIterable, Identifiable {
    case name
    case type       // Remote server vs files server
    case lastAdded

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .name:
            return String(localized: "sidebar.source.sort.name")
        case .type:
            return String(localized: "sidebar.source.sort.type")
        case .lastAdded:
            return String(localized: "sidebar.source.sort.lastAdded")
        }
    }
}
