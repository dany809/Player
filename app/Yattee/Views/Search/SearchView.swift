//
//  SearchView.swift
//  Yattee
//
//  Search tab with source filtering and results.
//

import SwiftUI

struct SearchView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Namespace private var sheetTransition

    /// Initial query for deep linking. When set, auto-executes search on appear.
    var initialQuery: String? = nil

    /// External search text binding (from CompactTabView iOS 18+ integration)
    private var externalSearchText: Binding<String>?

    /// Internal search text state (for standalone usage)
    @State private var internalSearchText = ""

    /// Computed binding to use external or internal search text
    private var searchTextBinding: Binding<String> {
        externalSearchText ?? $internalSearchText
    }

    @State private var showFilterSheet = false
    @State private var selectedSearchInstance: Instance?
    @State private var searchViewModel: SearchViewModel?
    @State private var searchHistory: [SearchHistory] = []
    @State private var recentPlaylists: [RecentPlaylist] = []
    @State private var showingClearAllRecentsConfirmation = false
    @State private var showViewOptions = false
    @State private var isSearchHistoryExpanded = false

    /// Suppresses the next onChange suggestion-fetch when the search text is set
    /// programmatically (recent search / suggestion tap / deep link), so it goes
    /// straight to results instead of re-showing suggestions.
    @State private var suppressNextTextChangeSearch = false

    @AppStorage("searchFilters") private var savedFiltersData: Data?

    // Persisted search instance selection
    @AppStorage("searchInstanceID") private var savedSearchInstanceID: String?

    // View options (persisted, separate from subscriptions)
    @AppStorage("searchLayout") private var layout: VideoListLayout = .list
    @AppStorage("searchRowStyle") private var rowStyle: VideoRowStyle = .regular
    @AppStorage("searchGridColumns") private var gridColumns = 2
    @AppStorage("searchHideWatched") private var hideWatched = false
    @AppStorage("searchHideShorts") private var hideShorts = false

    /// List style from centralized settings.
    private var listStyle: VideoListStyle {
        appEnvironment?.settingsManager.listStyle ?? .inset
    }

    // Privacy toggle tracking (establishes @Observable observation)
    private var saveRecentSearches: Bool {
        appEnvironment?.settingsManager.saveRecentSearches ?? true
    }
    private var saveRecentPlaylists: Bool {
        appEnvironment?.settingsManager.saveRecentPlaylists ?? true
    }

    // Grid layout configuration
    @State private var viewWidth: CGFloat = 0
    @State private var watchEntriesMap: [String: WatchEntry] = [:]
    private var gridConfig: GridLayoutConfiguration {
        GridLayoutConfiguration(viewWidth: viewWidth, gridColumns: gridColumns)
    }

    /// The instance to use for searching.
    /// Defaults to the active instance if none is explicitly selected.
    private var searchInstance: Instance? {
        PlayerDirectCatalog.source
    }

    /// All enabled instances available for searching.
    private var availableInstances: [Instance] {
        [PlayerDirectCatalog.source]
    }

    private var hasResults: Bool {
        searchViewModel?.hasResults ?? false
    }

    /// Initialize SearchView with optional external search text binding
    init(searchText: Binding<String>? = nil, initialQuery: String? = nil) {
        self.externalSearchText = searchText
        self.initialQuery = initialQuery
    }

    /// View options button lives on the leading edge on macOS, trailing elsewhere.
    private var viewOptionsPlacement: ToolbarItemPlacement {
        .primaryAction
    }

    var body: some View {
        tvOSOrDefaultContent
        .sheet(isPresented: $showViewOptions) {
            viewOptionsSheetContent
            .liquidGlassSheetContent(sourceID: "searchViewOptions", in: sheetTransition)
        }
        .onChange(of: searchTextBinding.wrappedValue) { _, newValue in
            if suppressNextTextChangeSearch {
                suppressNextTextChangeSearch = false
                return
            }
            if newValue.isEmpty {
                searchViewModel?.clearResults()  // Clear everything when empty
                searchViewModel?.filters = .defaults
                saveFilters(.defaults)
            } else {
                // Clear results but keep suggestions visible until new ones load
                searchViewModel?.clearSearchResults()
                searchViewModel?.fetchSuggestions(for: newValue)
            }
        }
        .task {
            initializeViewModel()
        }
        .task(id: initialQuery) {
            // Auto-execute search when opened with an initial query
            if let query = initialQuery, !query.isEmpty, searchTextBinding.wrappedValue.isEmpty {
                suppressNextTextChangeSearch = true
                searchTextBinding.wrappedValue = query
                searchViewModel?.cancelSuggestions()
                searchViewModel?.filters.type = .video
                if let filters = searchViewModel?.filters {
                    saveFilters(filters)
                }
                Task { await searchViewModel?.search(query: query) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .searchHistoryDidChange)) { _ in
            loadSearchHistory()
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in
            loadWatchEntries()
        }
        .task {
            loadWatchEntries()
        }
        .onReceive(NotificationCenter.default.publisher(for: .recentPlaylistsDidChange)) { _ in
            loadRecentPlaylists()
        }
        .onReceive(NotificationCenter.default.publisher(for: .instancesDidChange)) { _ in
            handleInstancesChanged()
        }
        .onChange(of: hideWatched) { _, newValue in
            searchViewModel?.hideWatchedVideos = newValue
        }
        .onChange(of: hideShorts) { _, newValue in
            searchViewModel?.hideShorts = newValue
        }
        .onChange(of: saveRecentSearches) { _, _ in
            loadSearchHistory()
        }
        .onChange(of: saveRecentPlaylists) { _, _ in
            loadRecentPlaylists()
        }
    }

    private var searchFiltersSheetContent: some View {
        SearchFiltersSheet(onApply: {
            if hasResults {
                Task { await searchViewModel?.search(query: searchTextBinding.wrappedValue) }
            }
        }, filters: Binding(
            get: { searchViewModel?.filters ?? .defaults },
            set: { newFilters in
                searchViewModel?.filters = newFilters
                saveFilters(newFilters)
            }
        ))
    }

    private var viewOptionsSheetContent: some View {
        // The search on iPhone can't tell Shorts apart, so it offers no switch for them.
        let shorts: Binding<Bool>? = nil
        return ViewOptionsSheet(
            layout: $layout,
            rowStyle: $rowStyle,
            gridColumns: $gridColumns,
            hideWatched: $hideWatched,
            hideShorts: shorts,
            maxGridColumns: gridConfig.maxColumns
        )
    }

    @ViewBuilder
    private var tvOSOrDefaultContent: some View {
        VStack(spacing: 8) { searchContent }
        .background { PlayerPageBackground() }
        // Opened for an artist, the page carries the name.
        .navigationTitle(initialQuery ?? String(localized: "tabs.search"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            // View options first so it is the leftmost navigation item on macOS.
            ToolbarItem(placement: viewOptionsPlacement) {
                Button {
                    showViewOptions = true
                } label: {
                    Label(String(localized: "viewOptions.title"), systemImage: "slider.horizontal.3")
                }
                .tint(Color.primary)
                .liquidGlassTransitionSource(id: "searchViewOptions", in: sheetTransition)
            }
        }
        .searchable(text: searchTextBinding, prompt: Text(String(localized: "search.placeholder")))
        .onSubmit(of: .search) {
            searchViewModel?.cancelSuggestions()
            // On macOS the content type picker is always visible, so preserve the
            // user's chosen type instead of resetting it to .video on each submit.
            searchViewModel?.filters.type = .video
            if let filters = searchViewModel?.filters {
                saveFilters(filters)
            }
            Task { await searchViewModel?.search(query: searchTextBinding.wrappedValue) }
        }
        .onChange(of: searchViewModel?.filters.type) { _, _ in
            if let filters = searchViewModel?.filters {
                saveFilters(filters)
            }
            Task { await searchViewModel?.search(query: searchTextBinding.wrappedValue) }
        }
    }

    @ViewBuilder
    private var searchContent: some View {
        Group {
            if searchTextBinding.wrappedValue.isEmpty {
                emptySearchView
            } else if let vm = searchViewModel {
                if vm.hasSearched {
                    PlayerSearchResults(model: vm, query: searchTextBinding.wrappedValue, coverSide: rowStyle.coverSide) {
                        songResults
                    }
                } else {
                    whileTyping(vm)
                }
            } else {
                Spacer()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func initializeViewModel() {
        guard let appEnvironment, searchViewModel == nil else { return }

        // Restore persisted instance selection if available
        if selectedSearchInstance == nil, let savedID = savedSearchInstanceID,
           let savedUUID = UUID(uuidString: savedID),
           let restoredInstance = availableInstances.first(where: { $0.id == savedUUID }) {
            selectedSearchInstance = restoredInstance
        } else if selectedSearchInstance == nil, savedSearchInstanceID != nil {
            // Saved instance no longer exists, clear the saved ID
            savedSearchInstanceID = nil
        }

        guard let instance = searchInstance else { return }
        searchViewModel = SearchViewModel(
            instance: instance,
            contentService: appEnvironment.contentService,
            deArrowProvider: appEnvironment.deArrowBrandingProvider,
            dataManager: appEnvironment.dataManager,
            settingsManager: appEnvironment.settingsManager
        )
        searchViewModel?.hideWatchedVideos = hideWatched
        searchViewModel?.hideShorts = hideShorts
        loadFilters()
        loadSearchHistory()
        loadRecentPlaylists()
    }

    private func switchToInstance(_ instance: Instance) {
        guard let appEnvironment else { return }
        selectedSearchInstance = instance
        savedSearchInstanceID = instance.id.uuidString

        // Recreate ViewModel for new instance
        let hadResults = hasResults
        searchViewModel = SearchViewModel(
            instance: instance,
            contentService: appEnvironment.contentService,
            deArrowProvider: appEnvironment.deArrowBrandingProvider,
            dataManager: appEnvironment.dataManager,
            settingsManager: appEnvironment.settingsManager
        )
        searchViewModel?.hideWatchedVideos = hideWatched
        searchViewModel?.hideShorts = hideShorts
        loadFilters()

        // Re-run search if we had results
        if hadResults {
            Task { await searchViewModel?.search(query: searchTextBinding.wrappedValue) }
        }
    }

    /// Handles instance list changes by invalidating stale references.
    private func handleInstancesChanged() {
        // Check if selected instance was removed
        if let selected = selectedSearchInstance,
           !availableInstances.contains(where: { $0.id == selected.id }) {
            selectedSearchInstance = nil
            savedSearchInstanceID = nil
        }

        // Check if the current VM's instance was removed
        if let vm = searchViewModel,
           !availableInstances.contains(where: { $0.id == vm.instance.id }) {
            searchViewModel = nil
            // Re-initialize with a valid instance
            initializeViewModel()
        }
    }

    private func loadFilters() {
        guard let data = savedFiltersData,
              let decoded = try? JSONDecoder().decode(SearchFilters.self, from: data) else {
            return
        }
        searchViewModel?.filters = decoded
    }

    private func saveFilters(_ filters: SearchFilters) {
        savedFiltersData = try? JSONEncoder().encode(filters)
    }

    // MARK: - Views

    private var recentItemsSpacing: CGFloat {
        0
    }

    private var horizontalCardSpacing: CGFloat {
        16
    }

    /// Instance picker for selecting search source when multiple instances are available
    @ViewBuilder
    private var instancePickerView: some View {
        if availableInstances.count > 1 {
            HStack {
                Text(String(localized: "search.source.title"))
                    .font(.headline)
                    .padding(.leading, listStyle == .inset ? 8 : 0)

                Spacer()

                Menu {
                    ForEach(availableInstances, id: \.id) { instance in
                        Button {
                            switchToInstance(instance)
                        } label: {
                            if instance.id == searchInstance?.id {
                                Label(instance.displayName, systemImage: "checkmark")
                            } else {
                                Text(instance.displayName)
                            }
                        }
                    }
                } label: {
                    Text(searchInstance?.displayName ?? "")
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(listStyle == .inset ? 4 : 0)
            .background(listStyle == .inset ? ListBackgroundStyle.card.color : .clear)
            .clipShape(.rect(cornerRadius: 10))
            .padding(.horizontal)
        }
    }

    private var filtersIconName: String {
        (searchViewModel?.filters.isDefault ?? true)
            ? "line.3.horizontal.decrease.circle"
            : "line.3.horizontal.decrease.circle.fill"
    }

    // Content type segmented picker
    private var contentTypePicker: some View {
        Picker("", selection: Binding(
            get: { searchViewModel?.filters.type ?? .video },
            set: { searchViewModel?.filters.type = $0 }
        )) {
            ForEach(SearchContentType.offered) { type in
                Text(type.title).tag(type)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: - Search History Helpers

    private var displayedSearchHistory: [SearchHistory] {
        if isSearchHistoryExpanded || searchHistory.count <= 5 {
            return searchHistory
        } else {
            return Array(searchHistory.prefix(5))
        }
    }

    private var hasMoreSearchHistory: Bool {
        searchHistory.count > 5
    }

    /// What the search page shows before anything is typed.
    private var browseHeader: some View {
        PlayerDiscoveryChips(onSearch: executeSearch)
            .padding(.top, 8)
    }

    private var showsBrowseOnly: Bool {
        searchHistory.isEmpty && recentPlaylists.isEmpty
    }

    private var emptySearchView: some View {
        Group {
            if showsBrowseOnly {
                ScrollView { browseHeader.padding(.bottom, 24) }
            } else if searchHistory.isEmpty && recentPlaylists.isEmpty {
                // Empty state with icon
                VStack(spacing: 24) {
                    Spacer(minLength: 60)

                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)

                    Text(String(localized: "search.empty.description"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Spacer()
                }
                .padding()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("search.empty")
            } else {
                // Recent searches and playlists in scrollable view
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24, pinnedViews: []) {
                        browseHeader

                        // Recent search queries section
                        if !searchHistory.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                // Header - tappable to expand/collapse when more than 5 items
                                Button {
                                    if hasMoreSearchHistory {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            isSearchHistoryExpanded.toggle()
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Text(String(localized: "search.recentSearches.title"))
                                            .font(.playerDisplay(.headline))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if hasMoreSearchHistory {
                                            Image(systemName: isSearchHistoryExpanded ? "chevron.up" : "chevron.down")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(!hasMoreSearchHistory)
                                .padding(.horizontal)
                                .padding(.bottom, 8)

                                // Items
                                VStack(spacing: recentItemsSpacing) {
                                    ForEach(displayedSearchHistory) { history in
                                        Button {
                                            executeSearch(history.query)
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "clock.arrow.circlepath")
                                                    .foregroundStyle(.secondary)
                                                Text(history.query)
                                                    .foregroundStyle(.primary)
                                                Spacer()
                                            }
                                            .padding(.horizontal, listStyle == .inset ? 16 : 0)
                                            .padding(.vertical, 12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .swipeActions {
                                            SwipeAction(
                                                symbolImage: "trash",
                                                tint: .white,
                                                background: .red,
                                                font: .body,
                                                size: CGSize(width: 38, height: 38)
                                            ) { reset in
                                                deleteHistory(history)
                                                reset()
                                            }
                                        }
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                deleteHistory(history)
                                            } label: {
                                                Label(String(localized: "common.delete"), systemImage: "trash")
                                            }
                                        }

                                        if history.id != displayedSearchHistory.last?.id {
                                            Divider()
                                                .padding(.leading, 52)
                                        }
                                    }
                                }
                                .background(listStyle == .inset ? ListBackgroundStyle.card.color : Color.clear)
                                .clipShape(.rect(cornerRadius: listStyle == .inset ? 10 : 0))
                                .padding(.horizontal)
                            }
                        }

                        // Recent playlists section
                        if !recentPlaylists.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                // Header
                                HStack {
                                    Text(String(localized: "search.recentPlaylists.title"))
                                        .font(.headline)
                                    Spacer()
                                }
                                .padding(.horizontal)

                                // Horizontal scroll
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: horizontalCardSpacing) {
                                        ForEach(recentPlaylists) { recentPlaylist in
                                            NavigationLink(value: NavigationDestination.playlist(.remote(playlistIDFromRecent(recentPlaylist), instance: nil, title: recentPlaylist.title))) {
                                                PlaylistCardView(
                                                    playlist: playlistFromRecent(recentPlaylist),
                                                    isCompact: false
                                                )
                                                .frame(width: 200)
                                            }
                                            .zoomTransitionSource(id: playlistIDFromRecent(recentPlaylist))
                                            .buttonStyle(.plain)
                                            .contextMenu {
                                                Button(role: .destructive) {
                                                    deleteRecentPlaylist(recentPlaylist)
                                                } label: {
                                                    Label(String(localized: "common.delete"), systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        // Clear All Recents button at bottom
                        Button {
                            showingClearAllRecentsConfirmation = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash")
                                Text(String(localized: "search.clearAllRecents"))
                                    .fontWeight(.semibold)
                            }
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                        .padding(.bottom, 32)
                    }
                    .padding(.vertical)
                }
                .accessibilityIdentifier("search.recents")
                .confirmationDialog(
                    String(localized: "search.clearAllRecents.confirm"),
                    isPresented: $showingClearAllRecentsConfirmation,
                    titleVisibility: .visible
                ) {
                    Button(String(localized: "search.clearAllRecents"), role: .destructive) {
                        clearAllRecents()
                    }
                    Button(String(localized: "common.cancel"), role: .cancel) {}
                }
                .presentationCompactAdaptation(.sheet)
            }
        }
    }

    /// While typing: recent searches that fit, what YouTube Music offers, and artists.
    private func whileTyping(_ vm: SearchViewModel) -> some View {
        let text = searchTextBinding.wrappedValue
        let recents = PlayerRecentSearches.fitting(text, in: searchHistory.map(\.query))
        // The latest searches stand in until there is something that fits.
        let shown = vm.suggestions.isEmpty ? recents : Array(recents.filter { PlayerRecentSearches.fits(text, $0) }.prefix(3))
        let offers = vm.suggestions.filter { offer in !shown.contains { $0.caseInsensitiveCompare(offer) == .orderedSame } }
        return List {
            ForEach(shown, id: \.self) { query in
                searchRow(query, icon: "clock.arrow.circlepath")
                    .accessibilityIdentifier("search.recent")
                    .swipeActions {
                        Button(role: .destructive) {
                            searchHistory.filter { $0.query == query }.forEach(deleteHistory)
                        } label: {
                            Label(String(localized: "common.delete"), systemImage: "trash")
                        }
                    }
            }
            ForEach(offers, id: \.self) { query in
                searchRow(query, icon: "magnifyingglass")
                    .accessibilityIdentifier("search.offer")
            }
            ForEach(vm.hintedArtists, id: \.id) { artist in
                Button {
                    dismissKeyboard()
                    appEnvironment?.navigationCoordinator.navigate(to: .artist(artist))
                } label: {
                    PlayerArtistRow(artist: artist)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .animation(.easeOut(duration: 0.18), value: offers)
        .accessibilityIdentifier("search.recents")
    }

    private func searchRow(_ query: String, icon: String) -> some View {
        Button {
            executeSearch(query)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                PlayerName(query).lineLimit(2)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Songs or videos as a list or a grid.
    private var songResults: some View {
        Group {
            if layout == .list { listResultsContent } else { gridResultsContent }
        }
        .background(
            GeometryReader { geometry in
                Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in viewWidth = width }
            }
        )
    }

    /// Queue source for search results
    private var searchQueueSource: QueueSource {
        return .search(query: searchTextBinding.wrappedValue, continuation: nil)
    }

    /// Unified results combining all content types for display.
    /// Uses the API's original ordering when type is .all, otherwise prioritizes the selected type.
    private var unifiedResults: [SearchResultItem] {
        guard let vm = searchViewModel else { return [] }

        // For .all type, use resultItems which preserves API order
        if vm.filters.type == .all {
            return vm.resultItems
        }

        // For specific types, prioritize that type first
        var results: [SearchResultItem] = []

        switch vm.filters.type {
        case .video:
            // Show videos first, but also include any playlists the server returned
            for (index, video) in vm.videos.enumerated() {
                results.append(.video(video, index: index))
            }
            for playlist in vm.playlists {
                results.append(.playlist(playlist))
            }
        case .playlist:
            // Show playlists first, then any videos the server returned
            for playlist in vm.playlists {
                results.append(.playlist(playlist))
            }
            for (index, video) in vm.videos.enumerated() {
                results.append(.video(video, index: index))
            }
        case .all, .channel:
            // Already handled above, or not offered
            break
        }

        return results
    }

    @ViewBuilder
    private var listResultsContent: some View {
        if searchViewModel != nil {
            if listStyle == .inset {
                insetListContent
            } else {
                plainListContent
            }
        }
    }

    @ViewBuilder
    private var insetListContent: some View {
        if let vm = searchViewModel {
            VStack(spacing: 0) {
                // Card container
                VideoListContent(listStyle: .inset) {
                    ForEach(Array(unifiedResults.enumerated()), id: \.element.id) { resultIndex, item in
                        searchResultRow(item: item, resultIndex: resultIndex, vm: vm)
                    }

                    LoadMoreTrigger(
                        isLoading: vm.isLoadingMore || (vm.isSearching && vm.page == 1),
                        hasMore: vm.hasMoreResults
                    ) {
                        Task { await vm.loadMore() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var plainListContent: some View {
        if let vm = searchViewModel {
            VStack(spacing: 0) {
                VideoListContent(listStyle: .plain) {
                    ForEach(Array(unifiedResults.enumerated()), id: \.element.id) { resultIndex, item in
                        searchResultRow(item: item, resultIndex: resultIndex, vm: vm)
                    }

                    LoadMoreTrigger(
                        isLoading: vm.isLoadingMore || (vm.isSearching && vm.page == 1),
                        hasMore: vm.hasMoreResults
                    ) {
                        Task { await vm.loadMore() }
                    }
                }
            }
        }
    }

    /// Single row for a search result item (video or playlist).
    @ViewBuilder
    private func searchResultRow(item: SearchResultItem, resultIndex: Int, vm: SearchViewModel) -> some View {
        VideoListRow(
            isLast: resultIndex == unifiedResults.count - 1,
            rowStyle: rowStyle,
            listStyle: listStyle,
        ) {
            switch item {
            case .video(let video, let videoIndex):
                VideoRowView(video: video, style: rowStyle, watchProgress: watchProgress(for: video))
                    .tappableVideo(
                        video,
                        queueSource: searchQueueSource,
                        sourceLabel: String(localized: "queue.source.search \(searchTextBinding.wrappedValue)"),
                        videoList: vm.videos,
                        videoIndex: videoIndex,
                        loadMoreVideos: loadMoreSearchResultsCallback,
                        favoritePlacement: .row
                    )
                    .videoSwipeActions(video: video)
                    .onAppear {
                        if resultIndex == unifiedResults.count - 3 {
                            Task { await vm.loadMore() }
                        }
                    }

            case .playlist(let playlist):
                NavigationLink(value: NavigationDestination.playlist(.remote(playlist.id, instance: nil, title: playlist.title))) {
                    SearchPlaylistRowView(playlist: playlist, style: rowStyle)
                        .contentShape(Rectangle())
                }
                .zoomTransitionSource(id: playlist.id)
                .buttonStyle(.plain)
                .onAppear {
                    if resultIndex == unifiedResults.count - 3 {
                        Task { await vm.loadMore() }
                    }
                }

            }
        }
    }

    @ViewBuilder
    private var gridResultsContent: some View {
        if let vm = searchViewModel {
            LazyVStack(spacing: 16) {
                // Single grid with mixed content preserving order
                VideoGridContent(columns: gridConfig.effectiveColumns) {
                    ForEach(Array(unifiedResults.enumerated()), id: \.element.id) { resultIndex, item in
                        switch item {
                        case .video(let video, let videoIndex):
                            VideoCardView(
                                video: video,
                                watchProgress: watchProgress(for: video),
                                isCompact: gridConfig.isCompactCards
                            )
                            .frame(maxHeight: .infinity, alignment: .top)
                            .tappableVideo(
                                video,
                                queueSource: searchQueueSource,
                                sourceLabel: String(localized: "queue.source.search \(searchTextBinding.wrappedValue)"),
                                videoList: vm.videos,
                                videoIndex: videoIndex,
                                loadMoreVideos: loadMoreSearchResultsCallback,
                                favoritePlacement: .card
                            )
                            .onAppear {
                                if resultIndex == unifiedResults.count - 3 {
                                    Task { await vm.loadMore() }
                                }
                            }

                        case .playlist(let playlist):
                            NavigationLink(value: NavigationDestination.playlist(.remote(playlist.id, instance: nil, title: playlist.title))) {
                                PlaylistCardView(playlist: playlist, isCompact: gridConfig.isCompactCards)
                                    .frame(maxHeight: .infinity, alignment: .top)
                                    .contentShape(Rectangle())
                            }
                            .zoomTransitionSource(id: playlist.id)
                            .buttonStyle(.plain)
                            .onAppear {
                                if resultIndex == unifiedResults.count - 3 {
                                    Task { await vm.loadMore() }
                                }
                            }

                        }
                    }
                }

                // Loading indicator at bottom
                if vm.isLoadingMore || (vm.isSearching && vm.page == 1) {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            }
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: - Search History Helpers

    private func loadWatchEntries() {
        watchEntriesMap = appEnvironment?.dataManager.watchEntriesMap() ?? [:]
    }

    private func watchProgress(for video: Video) -> Double? {
        guard let entry = watchEntriesMap[video.id.videoID] else { return nil }
        let progress = entry.progress
        return progress > 0 && progress < 1 ? progress : nil
    }

    private func loadSearchHistory() {
        guard appEnvironment?.settingsManager.saveRecentSearches != false else {
            searchHistory = []
            return
        }
        guard let limit = appEnvironment?.settingsManager.searchHistoryLimit else { return }
        searchHistory = appEnvironment?.dataManager.fetchSearchHistory(limit: limit) ?? []
    }

    private func deleteHistory(_ history: SearchHistory) {
        appEnvironment?.dataManager.deleteSearchQuery(history)
    }

    private func executeSearch(_ query: String) {
        dismissKeyboard()
        suppressNextTextChangeSearch = (query != searchTextBinding.wrappedValue)
        searchTextBinding.wrappedValue = query
        searchViewModel?.cancelSuggestions()
        searchViewModel?.filters.type = .video
        if let filters = searchViewModel?.filters {
            saveFilters(filters)
        }
        Task { await searchViewModel?.search(query: query) }
    }

    // MARK: - Recent Playlists Helpers

    private func loadRecentPlaylists() {
        guard appEnvironment?.settingsManager.saveRecentPlaylists != false else {
            recentPlaylists = []
            return
        }
        guard let limit = appEnvironment?.settingsManager.searchHistoryLimit else { return }
        recentPlaylists = appEnvironment?.dataManager.fetchRecentPlaylists(limit: limit) ?? []
    }

    private func deleteRecentPlaylist(_ playlist: RecentPlaylist) {
        appEnvironment?.dataManager.deleteRecentPlaylist(playlist)
    }

    private func clearAllRecents() {
        appEnvironment?.dataManager.clearSearchHistory()
        appEnvironment?.dataManager.clearRecentChannels()
        appEnvironment?.dataManager.clearRecentPlaylists()
        isSearchHistoryExpanded = false
    }

    /// Converts RecentPlaylist to Playlist for display
    private func playlistFromRecent(_ recent: RecentPlaylist) -> Playlist {
        Playlist(
            id: playlistIDFromRecent(recent),
            title: recent.title,
            author: Author(id: "", name: recent.authorName),
            videoCount: recent.videoCount,
            thumbnailURL: recent.thumbnailURLString.flatMap { URL(string: $0) }
        )
    }

    /// Reconstructs PlaylistID from RecentPlaylist
    private func playlistIDFromRecent(_ recent: RecentPlaylist) -> PlaylistID {
        PlaylistID(
            source: sourceFromRawValue(recent.sourceRawValue, instanceURL: recent.instanceURLString),
            playlistID: recent.playlistID
        )
    }

    /// Reconstructs ContentSource from raw values
    private func sourceFromRawValue(_ rawValue: String, instanceURL: String?) -> ContentSource {
        switch rawValue {
        case "global":
            return .global(provider: ContentSource.youtubeProvider)
        case "federated":
            if let urlString = instanceURL, let url = URL(string: urlString) {
                return .federated(provider: ContentSource.peertubeProvider, instance: url)
            }
            return .global(provider: ContentSource.youtubeProvider)
        case "extracted":
            if let urlString = instanceURL, let url = URL(string: urlString) {
                return .extracted(extractor: "generic", originalURL: url)
            }
            return .global(provider: ContentSource.youtubeProvider)
        default:
            return .global(provider: ContentSource.youtubeProvider)
        }
    }

    // MARK: - Video Queue Continuation

    @Sendable
    private func loadMoreSearchResultsCallback() async throws -> ([Video], String?) {
        guard let searchViewModel else {
            throw NSError(
                domain: "SearchView",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Search view model not initialized"]
            )
        }

        // Check if there are more results to load
        guard searchViewModel.hasMoreResults else {
            return ([], nil)
        }

        // Load more results using SearchViewModel's pagination
        await searchViewModel.loadMore()

        // Return newly loaded videos and next page as continuation
        let videos = searchViewModel.videos
        let nextPage = searchViewModel.page
        let hasMore = searchViewModel.hasMoreResults

        // Convert next page to continuation string (only if there are more results)
        let continuation = hasMore ? String(nextPage) : nil

        return (videos, continuation)
    }
}

// MARK: - Search Filters Sheet

struct SearchFiltersSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onApply: () -> Void

    @Binding var filters: SearchFilters

    var body: some View {
        NavigationStack {
            filtersForm
            .navigationTitle(String(localized: "search.filters"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.cancel")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.apply")) {
                        onApply()
                        dismiss()
                    }
                }
            }
        }
    }

    private var filtersForm: some View {
        Form {
            // Sort, Upload Date, Duration in one section
            Section {
                Picker(String(localized: "search.sort"), selection: $filters.sort) {
                    ForEach(SearchSortOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }

                Picker(String(localized: "search.uploadDate"), selection: $filters.date) {
                    ForEach(SearchDateFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }

                Picker(String(localized: "search.duration"), selection: $filters.duration) {
                    ForEach(SearchDurationFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            }

            // Reset Button
            Section {
                Button(role: .destructive) {
                    let currentType = filters.type
                    filters = .defaults
                    filters.type = currentType
                } label: {
                    HStack {
                        Spacer()
                        Text(String(localized: "search.filters.reset"))
                        Spacer()
                    }
                }
                .disabled(filters.isDefault)
            }
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        SearchView()
    }
    .appEnvironment(.preview)
}
