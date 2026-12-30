//
//  NavigationRouter.swift
//  Player
//
//  Which tab is open, and which pages are open in each of them.
//

import SwiftUI

@Observable
@MainActor
final class NavigationRouter {
    var selection: AppTab = .home

    /// The pages on top of each tab's own one.
    private(set) var stacks: [AppTab: [NavigationDestination]] = [:]

    var searchText = ""

    /// Settings open as a sheet of Home, which looks here.
    var pendingSettingsSheet = false

    func path(for tab: AppTab) -> Binding<[NavigationDestination]> {
        Binding(get: { self.stacks[tab] ?? [] }, set: { self.stacks[tab] = $0 })
    }

    func stack(for tab: AppTab) -> [NavigationDestination] { stacks[tab] ?? [] }

    /// Opens a page in the tab that is open.
    func push(_ destination: NavigationDestination) { stacks[selection, default: []].append(destination) }

    func popToRoot(_ tab: AppTab? = nil) { stacks[tab ?? selection] = [] }

    func select(_ tab: AppTab) { selection = tab }

    func openSettings() {
        selection = .home
        pendingSettingsSheet = true
    }
}
