//
//  BookmarksListView.swift
//  Yattee
//
//  Full page view for bookmarked videos.
//

import SwiftUI

struct BookmarksListView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Namespace private var sheetTransition
    @State private var bookmarks: [Bookmark] = []
    /// The same songs, ready to play. Made once, because every row hands the
    /// whole list to the player.
    @State private var savedSongs: [Video] = []

    // View options (persisted)
    @AppStorage("bookmarks.layout") private var layout: VideoListLayout = .list
    @AppStorage("bookmarks.rowStyle") private var rowStyle: VideoRowStyle = .regular
    @AppStorage("bookmarks.gridColumns") private var gridColumns = 2
    @AppStorage("bookmarks.hideWatched") private var hideWatched = false

    /// List style from centralized settings.
    private var listStyle: VideoListStyle {
        appEnvironment?.settingsManager.listStyle ?? .inset
    }

    // UI state
    @State private var showViewOptions = false
    @State private var viewWidth: CGFloat = 0
    @State private var watchEntriesMap: [String: WatchEntry] = [:]
    @State private var searchText = ""

    // Grid layout configuration
    private var gridConfig: GridLayoutConfiguration {
        GridLayoutConfiguration(viewWidth: viewWidth, gridColumns: gridColumns)
    }

    private var dataManager: DataManager? { appEnvironment?.dataManager }

    /// Bookmarks filtered by search and watch status.
    private var filteredBookmarks: [Bookmark] {
        var result = bookmarks

        // Apply search filter
        if !searchText.isEmpty {
            let query = searchText.lowercased()
            result = result.filter { bookmark in
                bookmark.title.lowercased().contains(query) ||
                bookmark.authorName.lowercased().contains(query) ||
                bookmark.videoID.lowercased().contains(query) ||
                bookmark.tags.contains { $0.lowercased().contains(query) } ||
                (bookmark.note?.lowercased().contains(query) ?? false)
            }
        }

        // Apply watch status filter
        if hideWatched {
            result = result.filter { bookmark in
                guard let entry = watchEntriesMap[bookmark.videoID] else { return true }
                return !entry.isFinished
            }
        }

        return result
    }

    /// The songs of `filteredBookmarks`, in the same order.
    private func songs(_ list: [Bookmark]) -> [Video] {
        guard list.count != savedSongs.count else { return savedSongs }
        let known = Dictionary(savedSongs.map { ($0.id.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        return list.map { known[$0.videoID] ?? $0.toVideo() }
    }

    /// Gets the watch progress (0.0-1.0) for a bookmark, or nil if not watched/finished.
    private func watchProgress(for bookmark: Bookmark) -> Double? {
        guard let entry = watchEntriesMap[bookmark.videoID] else { return nil }
        let progress = entry.progress
        // Only show progress bar for partially watched videos
        return progress > 0 && progress < 1 ? progress : nil
    }

    /// Queue source for bookmarks.
    private var bookmarksQueueSource: QueueSource {
        .manual
    }

    /// Stub callback for video queue continuation.
    @Sendable
    private func loadMoreBookmarksCallback() async throws -> ([Video], String?) {
        return ([], nil)
    }

    private var viewOptionsSheetContent: some View {
        ViewOptionsSheet(
            layout: $layout,
            rowStyle: $rowStyle,
            gridColumns: $gridColumns,
            hideWatched: $hideWatched,
            maxGridColumns: gridConfig.maxColumns
        )
    }

    /// View options button lives on the leading edge on macOS, trailing elsewhere.
    private var viewOptionsPlacement: ToolbarItemPlacement {
        .primaryAction
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if filteredBookmarks.isEmpty {
                    emptyView
                } else {
                    switch layout {
                    case .list:
                        listContent
                    case .grid:
                        gridContent
                    }
                }
            }
            .onChange(of: geometry.size.width, initial: true) { _, newWidth in
                viewWidth = newWidth
            }
        }
        .background { PlayerPageBackground() }
        .navigationTitle(String(localized: "home.bookmarks.title"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $searchText, prompt: Text(String(localized: "bookmarks.search.placeholder")))
        .toolbar {
            ToolbarItem(placement: viewOptionsPlacement) {
                Button {
                    showViewOptions = true
                } label: {
                    Label(String(localized: "viewOptions.title"), systemImage: "slider.horizontal.3")
                }
                .tint(Color.primary)
                .liquidGlassTransitionSource(id: "bookmarksViewOptions", in: sheetTransition)
            }
        }
        .sheet(isPresented: $showViewOptions) {
            viewOptionsSheetContent
                .liquidGlassSheetContent(sourceID: "bookmarksViewOptions", in: sheetTransition)
        }
        .onAppear {
            loadBookmarks()
            loadWatchEntries()
        }
        .onReceive(NotificationCenter.default.publisher(for: .bookmarksDidChange)) { _ in
            loadBookmarks()
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in
            loadWatchEntries()
        }
        .onChange(of: hideWatched) { loadWatchEntries() }
        .task {
            // The list reloads by itself when a length is found.
            if let dataManager { await PlayerSongLengths.fillIn(dataManager) }
        }
        .task { await LocalYouTubeKit.prepare(Array(savedSongs.prefix(2)), using: appEnvironment) }
    }

    private var favoritesHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                PlayerCoverStack(videos: filteredBookmarks.prefix(3).map { $0.toVideo() })
                    .frame(width: 104, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Liked songs").font(.playerDisplay(.title3))
                    Text(filteredBookmarks.count == 1 ? "1 song" : "\(filteredBookmarks.count) songs").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { playFavorites(shuffle: false) } label: {
                    Label("Play all", systemImage: "play.fill")
                }
                .buttonStyle(PlayerPillStyle(isProminent: true))
                Button { playFavorites(shuffle: true) } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
                .buttonStyle(PlayerPillStyle())
            }
        }
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func playFavorites(shuffle: Bool) {
        guard let env = appEnvironment else { return }
        let videos = songs(filteredBookmarks)
        guard !videos.isEmpty else { return }
        env.playerService.state.queueMode = shuffle ? .shuffle : .normal
        env.queueManager.playFromList(videos: shuffle ? videos.shuffled() : videos, index: 0, queueSource: .manual, sourceLabel: "Favorites")
    }

    // MARK: - Empty View

    @ViewBuilder
    private var emptyView: some View {
        if !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label(String(localized: "home.bookmarks.title"), systemImage: "heart")
            } description: {
                Text(String(localized: "home.bookmarks.empty"))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - List Layout

    private var listContent: some View {
        let list = filteredBookmarks
        let songs = self.songs(list)
        return VideoListContainer(listStyle: listStyle, rowStyle: rowStyle) {
            favoritesHeader
        } content: {
            ForEach(Array(list.enumerated()), id: \.element.videoID) { index, bookmark in
                VideoListRow(
                    isLast: index == list.count - 1,
                    rowStyle: rowStyle,
                    listStyle: listStyle
                ) {
                    bookmarkRow(bookmark: bookmark, index: index, songs: songs)
                }
                .videoSwipeActions(
                    video: songs[index],
                    fixedActions: [
                        SwipeAction(
                            symbolImage: "trash.fill",
                            tint: .white,
                            background: .red
                        ) { reset in
                            removeBookmark(bookmark)
                            reset()
                        }
                    ]
                )
            }
        }
    }

    // MARK: - Grid Layout

    private var gridContent: some View {
        let list = filteredBookmarks
        let songs = self.songs(list)
        return ScrollView {
            favoritesHeader
            VideoGridContent(columns: gridConfig.effectiveColumns) {
                ForEach(Array(list.enumerated()), id: \.element.videoID) { index, bookmark in
                    BookmarkCardView(
                        bookmark: bookmark,
                        watchProgress: watchProgress(for: bookmark),
                        isCompact: gridConfig.isCompactCards
                    )
                    .tappableVideo(
                        songs[index],
                        queueSource: bookmarksQueueSource,
                        sourceLabel: String(localized: "queue.source.bookmarks"),
                        videoList: songs,
                        videoIndex: index,
                        loadMoreVideos: loadMoreBookmarksCallback,
                        favoritePlacement: .card
                    )
                    .videoContextMenu(
                        video: songs[index],
                        customActions: [
                            VideoContextAction(
                                String(localized: "home.bookmarks.remove"),
                                systemImage: "trash",
                                role: .destructive,
                                action: { removeBookmark(bookmark) }
                            )
                        ],
                        context: .bookmarks
                    )
                }
            }
        }
    }

    // MARK: - Helper Views

    @ViewBuilder
    private func bookmarkRow(bookmark: Bookmark, index: Int, songs: [Video]) -> some View {
        BookmarkRowView(
            bookmark: bookmark,
            style: rowStyle,
            watchProgress: watchProgress(for: bookmark),
            onRemove: { removeBookmark(bookmark) },
            queueSource: bookmarksQueueSource,
            sourceLabel: String(localized: "queue.source.bookmarks"),
            videoList: songs,
            videoIndex: index,
            loadMoreVideos: loadMoreBookmarksCallback
        )
    }

    private func loadBookmarks() {
        bookmarks = dataManager?.bookmarks(limit: 10000) ?? []
        savedSongs = bookmarks.map { $0.toVideo() }
    }

    private func loadWatchEntries() {
        // Only hiding played songs needs the whole history.
        guard hideWatched else { return }
        watchEntriesMap = dataManager?.watchEntriesMap() ?? [:]
    }

    private func removeBookmark(_ bookmark: Bookmark) {
        dataManager?.removeBookmark(for: bookmark.videoID)
        loadBookmarks()
    }
}
