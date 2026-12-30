//
//  NavigationDestination.swift
//  Player
//
//  Every page that can open on top of another one.
//

import SwiftUI

enum NavigationDestination: Hashable {
    case playlist(PlaylistSource)
    case playlists
    case bookmarks
    case history
    case settings
    case search(String)
    /// An artist or an album on YouTube Music.
    case music(PlayerMusicPlace)
    /// One of the mixes on Home.
    case mix(PlayerMix)
    /// What was played in a month.
    case recap(Date)
    /// A song that a link names. It plays, and has no page.
    case video(VideoID)
    /// A file on the web that plays as it is.
    case directMedia(URL)
}

extension NavigationDestination {
    /// What a page grows out of, if it does.
    var transitionID: AnyHashable? {
        switch self {
        case .playlist(let source): source.transitionID
        case .music(let place): place.transitionID
        case .mix(let mix): mix.transitionID
        default: nil
        }
    }

    @ViewBuilder
    func view() -> some View {
        switch self {
        case .playlist(let source): PlaylistView(source: source)
        case .playlists: PlaylistsListView()
        case .bookmarks: BookmarksListView()
        case .history: HistoryListView()
        case .search(let query): SearchView(initialQuery: query)
        case .music(let place): place.page
        case .mix(let mix): PlayerMixView(mix: mix)
        case .recap(let month): PlayerRecapView(month: month)
        case .settings, .video, .directMedia: EmptyView()
        }
    }
}

/// Lets the pages of a navigation stack open every other page.
private struct NavigationDestinationHandlerModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .opaqueWindowBackground()
            .navigationDestination(for: NavigationDestination.self) { destination in
                Group {
                    if let transitionID = destination.transitionID {
                        destination.view().zoomTransitionDestination(id: transitionID)
                    } else {
                        destination.view()
                    }
                }
                .opaqueWindowBackground()
            }
    }
}

extension View {
    func withNavigationDestinations() -> some View { modifier(NavigationDestinationHandlerModifier()) }
}
