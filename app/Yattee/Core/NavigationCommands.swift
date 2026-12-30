//
//  NavigationCommands.swift
//  Player
//
//  Moves between the tabs with a keyboard.
//

import SwiftUI

struct NavigationCommands: Commands {
    let appEnvironment: AppEnvironment

    private var router: NavigationRouter { appEnvironment.navigationCoordinator.router }

    var body: some Commands {
        CommandMenu(String(localized: "menu.navigation")) {
            Button(String(localized: "menu.navigation.home")) { router.select(.home) }.keyboardShortcut("1")
            Button(AppTab.bookmarks.title) { router.select(.bookmarks) }.keyboardShortcut("2")
            Button(AppTab.playlists.title) { router.select(.playlists) }.keyboardShortcut("3")
            Button(String(localized: "menu.navigation.search")) { router.select(.search) }.keyboardShortcut("f")
            Divider()
            Button(String(localized: "menu.navigation.settings")) { router.openSettings() }.keyboardShortcut(",")
        }
    }
}
