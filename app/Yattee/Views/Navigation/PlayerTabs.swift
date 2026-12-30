//
//  PlayerTabs.swift
//  Player
//
//  The tabs, with the mini player above them.
//

import SwiftUI

struct PlayerTabs: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Bindable var router: NavigationRouter
    @Namespace private var zoomTransition

    private var showsMiniPlayer: Bool {
        guard let state = appEnvironment?.playerService.state else { return false }
        return state.currentVideo != nil && !state.isClosingVideo
    }

    var body: some View {
        TabView(selection: $router.selection) {
            Tab(value: AppTab.home) {
                page(.home) { HomeView() }
            } label: { label(.home) }
            .accessibilityIdentifier("tab.home")

            Tab(value: AppTab.bookmarks) {
                page(.bookmarks) { BookmarksListView() }
            } label: { label(.bookmarks) }
            .accessibilityIdentifier("tab.bookmarks")

            Tab(value: AppTab.playlists) {
                page(.playlists) { PlaylistsListView() }
            } label: { label(.playlists) }
            .accessibilityIdentifier("tab.playlists")

            Tab(value: AppTab.search, role: .search) {
                page(.search) { SearchView(searchText: $router.searchText) }
            } label: { label(.search) }
            .accessibilityIdentifier("tab.search")
        }
        .zoomTransitionNamespace(zoomTransition)
        .zoomTransitionsEnabled(true)
        .miniPlayerAboveTabs(showsMiniPlayer, appEnvironment)
    }

    private func page(_ tab: AppTab, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack(path: router.path(for: tab)) { content().withNavigationDestinations() }
    }

    private func label(_ tab: AppTab) -> some View {
        Label(tab.title, image: tab.icon(isOpen: router.selection == tab))
    }
}

private extension View {
    /// iOS 26.1 has a place for it. Before, it floats above the tabs.
    @ViewBuilder
    func miniPlayerAboveTabs(_ isShown: Bool, _ appEnvironment: AppEnvironment?) -> some View {
        if #available(iOS 26.1, *) {
            let shrinks = appEnvironment?.settingsManager.miniPlayerMinimizeBehavior != .never
            tabViewBottomAccessory(isEnabled: isShown) {
                MiniPlayerView(isTabAccessory: true).environment(\.appEnvironment, appEnvironment)
            }
            .tabBarMinimizeBehavior(shrinks ? .onScrollDown : .never)
            // iOS 27 stopped opening the keyboard with the search tab.
            .tabViewSearchActivation(.searchTabSelection)
        } else {
            self
        }
    }
}

#Preview {
    PlayerTabs(router: NavigationRouter()).appEnvironment(.preview)
}
