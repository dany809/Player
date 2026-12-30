//
//  VideoContextMenu.swift
//  Yattee
//
//  Shared context menu for video items.
//

import SwiftUI

// MARK: - Types

/// A custom action to display in the video context menu.
struct VideoContextAction {
    let label: String
    let systemImage: String
    let role: ButtonRole?
    let action: () -> Void

    init(_ label: String, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.role = role
        self.action = action
    }
}

/// Context indicating which view the menu is being shown from.
/// Used to customize built-in menu items based on the current view.
enum VideoContextMenuContext {
    case `default`        // Standard behavior (show all items)
    case history          // Viewing history list
    case bookmarks        // Viewing bookmarks (hide bookmark toggle)
    case playlist         // Viewing a playlist
    case continueWatching // Continue watching section
    case mediaBrowser     // Browsing media source files (hide bookmark toggle, playlist)
    case player           // In player view (hide play action - video already playing)
}

// MARK: - View Modifier

/// View modifier that attaches VideoContextMenu and its required sheets.
struct VideoContextMenuModifier: ViewModifier {
    @Environment(\.appEnvironment) private var appEnvironment

    let video: Video
    var customActions: [VideoContextAction] = []
    var context: VideoContextMenuContext = .default
    var startTime: Double? = nil
    var watchProgress: Double? = nil

    @State private var menuRefreshID = UUID()

    func body(content: Content) -> some View {
        content
            .contextMenu(menuItems: {
                VideoContextMenuContent(
                    video: video,
                    customActions: customActions,
                    context: context,
                    startTime: startTime,
                    appEnvironment: appEnvironment
                )
                .id(menuRefreshID)
            }, preview: {
                VideoRowView(
                    video: video,
                    style: .regular,
                    watchProgress: watchProgress,
                    disableInternalTapHandling: true
                )
                .frame(width: 320)
                .padding()
                .environment(\.appEnvironment, appEnvironment)
            })
            .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in
                menuRefreshID = UUID()
            }
    }
}

// MARK: - Menu Content

/// The actual menu content.
/// All observable values are snapshotted at init time to prevent redraws during playback.
struct VideoContextMenuContent: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.presentAppSheet) private var presentAppSheet

    let video: Video
    var customActions: [VideoContextAction] = []
    var context: VideoContextMenuContext = .default
    var startTime: Double? = nil

    // MARK: - Snapshotted Values (captured at init to prevent observation)

    /// Snapshotted queue enabled setting.
    private let queueEnabled: Bool
    /// Snapshotted bookmark state.
    private let isBookmarked: Bool
    /// Snapshotted state indicating if queue has items (video playing or queued).
    private let hasQueueItems: Bool

    // MARK: - Init

    init(
        video: Video,
        customActions: [VideoContextAction] = [],
        context: VideoContextMenuContext = .default,
        startTime: Double? = nil,
        appEnvironment: AppEnvironment? = nil
    ) {
        self.video = video
        self.customActions = customActions
        self.context = context
        self.startTime = startTime

        // Snapshot observable values to prevent view updates during playback
        self.queueEnabled = appEnvironment?.settingsManager.queueEnabled ?? true
        self.isBookmarked = appEnvironment?.dataManager.isBookmarked(videoID: video.id.videoID) ?? false
        // Queue actions only make sense when there's already a video playing or queued
        let playerState = appEnvironment?.playerService.state
        self.hasQueueItems = playerState?.currentVideo != nil || playerState?.hasNext == true
    }

    // MARK: - Computed Properties (context-based, not observable)

    /// Whether to show the bookmark toggle based on context
    private var showBookmarkToggle: Bool {
        !video.isFromLocalFolder && context != .bookmarks && context != .mediaBrowser
    }

    /// Whether to show add to playlist based on context
    private var showAddToPlaylist: Bool {
        !video.isFromLocalFolder && context != .mediaBrowser
    }

    /// Whether to show Go to channel based on context
    private var showGoToChannel: Bool {
        context != .mediaBrowser
    }

    /// Whether to show the play action based on context
    private var showPlayAction: Bool {
        context != .player
    }

    /// Whether to show queue actions based on context, settings, and queue state
    private var showQueueActions: Bool {
        context != .player && queueEnabled && hasQueueItems
    }

    @ViewBuilder
    private var playShareButtons: some View {
        // Play (hidden in player context since video is already playing)
        if showPlayAction {
            Button {
                appEnvironment?.playerService.openVideo(video, startTime: 0)
            } label: {
                Label(String(localized: "video.context.play"), systemImage: "play.fill")
            }
        }

        favoriteButton

        // Share
        PlayerShareLink(PlayerShared(video, in: appEnvironment)) {
            Label(String(localized: "video.context.share"), systemImage: "square.and.arrow.up")
        }
    }

    /// Add to bookmarks / Remove from bookmarks
    @ViewBuilder
    private var favoriteButton: some View {
        if showBookmarkToggle {
            Button {
                if isBookmarked {
                    appEnvironment?.dataManager.removeBookmark(for: video.id.videoID)
                } else {
                    appEnvironment?.dataManager.addBookmark(for: video)
                }
            } label: {
                // Beside Play and Share there is room for one word.
                Label(isBookmarked ? "Unfavorite" : "Favorite", systemImage: isBookmarked ? "heart.slash" : "heart")
            }
        }
    }

    var body: some View {
        // Custom actions at the top
        ForEach(customActions.indices, id: \.self) { index in
            let action = customActions[index]
            Button(role: action.role) {
                action.action()
            } label: {
                Label(action.label, systemImage: action.systemImage)
            }
        }

        // Divider after custom actions (if any)
        if !customActions.isEmpty {
            Divider()
        }
        
        ControlGroup {
            playShareButtons
        }

        // Queue actions (hidden in player context and when queue feature is disabled)
        if showQueueActions {
            Button {
                appEnvironment?.playNext(video)
            } label: {
                Label(String(localized: "video.context.playNext"), systemImage: "text.line.first.and.arrowtriangle.forward")
            }

            Button {
                appEnvironment?.addToQueue(video)
            } label: {
                Label(String(localized: "video.context.addToQueue"), systemImage: "text.append")
            }
        }

        Divider()

        // Go to artist (hidden for media browser, or when the artist isn't known)
        if showGoToChannel && video.author.hasRealChannelInfo {
            Button {
                appEnvironment?.navigationCoordinator.navigateToArtist(
                    of: video,
                    collapsePlayer: appEnvironment?.navigationCoordinator.isPlayerExpanded == true
                )
            } label: {
                Label(String(localized: "video.context.goToChannel"), systemImage: "person.circle")
            }
        }

        if video.isArtTrack {
            Button {
                guard let appEnvironment else { return }
                let song = video
                Task { await appEnvironment.showAlbum(of: song) }
            } label: {
                Label("Go to Album", systemImage: "square.stack")
            }
        }

        // Add to playlist
        if showAddToPlaylist {
            Button {
                presentAppSheet(.addToPlaylist(video))
            } label: {
                Label(String(localized: "video.context.addToPlaylist"), systemImage: "text.badge.plus")
            }
        }
    }
}

// MARK: - View Extension

extension View {
    /// Attaches a video context menu with optional custom actions and context.
    ///
    /// - Parameters:
    ///   - video: The video to show the context menu for.
    ///   - customActions: Custom actions to display at the top of the menu.
    ///   - context: The view context, used to customize built-in menu items.
    ///   - startTime: Optional start time in seconds for the Play action.
    ///   - watchProgress: Optional watch progress (0-1) for the preview thumbnail.
    func videoContextMenu(
        video: Video,
        customActions: [VideoContextAction] = [],
        context: VideoContextMenuContext = .default,
        startTime: Double? = nil,
        watchProgress: Double? = nil
    ) -> some View {
        modifier(VideoContextMenuModifier(
            video: video,
            customActions: customActions,
            context: context,
            startTime: startTime,
            watchProgress: watchProgress
        ))
    }
}

// MARK: - Dropdown Menu View

/// A dropdown menu view for videos, showing context menu actions.
/// Used in player views where the video is already playing.
struct VideoContextMenuView: View {
    @Environment(\.appEnvironment) private var appEnvironment

    let video: Video
    let accentColor: Color
    var buttonSize: CGFloat = 32
    var buttonBackgroundStyle: ButtonBackgroundStyle = .none
    var theme: ControlsTheme = .dark

    @State private var refreshID = UUID()

    private var frameSize: CGFloat {
        buttonBackgroundStyle.glassStyle != nil ? buttonSize * 1.15 : buttonSize
    }

    var body: some View {
        Menu {
            VideoContextMenuContent(
                video: video,
                context: .player,
                appEnvironment: appEnvironment
            )
        } label: {
            contextMenuLabel
        }
        .id(refreshID)
        .menuIndicator(.hidden)
        .onReceive(NotificationCenter.default.publisher(for: .bookmarksDidChange)) { _ in
            refreshID = UUID()
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in
            refreshID = UUID()
        }
    }

    @ViewBuilder
    private var contextMenuLabel: some View {
        if let glassStyle = buttonBackgroundStyle.glassStyle {
            Image(systemName: "ellipsis")
                .font(.title2)
                .foregroundStyle(accentColor)
                .frame(width: frameSize, height: frameSize)
                .glassBackground(glassStyle, in: .circle, fallback: .ultraThinMaterial, colorScheme: theme.colorScheme)
                .contentShape(Circle())
        } else {
            Image(systemName: "ellipsis")
                .font(.title3)
                .foregroundStyle(accentColor)
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(Rectangle())
        }
    }
}
