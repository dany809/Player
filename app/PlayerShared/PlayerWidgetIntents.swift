//
//  PlayerWidgetIntents.swift
//  Player
//
//  The buttons in the widgets. iOS runs them in the app, which it starts in the
//  background if it has to, so the app says what they do.
//

import AppIntents

@MainActor
enum PlayerWidgetActions {
    static var toggle: @MainActor () async -> Void = {}
    static var next: @MainActor () async -> Void = {}
}

struct PlayerToggleIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        await PlayerWidgetActions.toggle()
        return .result()
    }
}

struct PlayerNextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        await PlayerWidgetActions.next()
        return .result()
    }
}
