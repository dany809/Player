//
//  PlayerWidgetUpdater.swift
//  Player
//
//  Keeps the widgets up to date, and does what their buttons ask for.
//

import SwiftUI
import UIKit
import WidgetKit

@MainActor
final class PlayerWidgetUpdater {
    static let shared = PlayerWidgetUpdater()
    private var environment: AppEnvironment?
    private var shown: PlayerWidgetShelf?
    private var making: Task<Void, Never>?
    /// Covers that were made small already.
    private var small: [String: (cover: Data, tone: [Double])] = [:]

    private init() {}

    func start(_ environment: AppEnvironment) {
        guard self.environment == nil else { return }
        self.environment = environment
        PlayerWidgetActions.toggle = { [weak self] in await self?.toggle() }
        PlayerWidgetActions.next = { [weak self] in await self?.next() }
        NotificationCenter.default.addObserver(forName: .watchHistoryDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateSoon() }
        }
        watch()
        updateSoon()
    }

    /// Goes on while the app is in the background and only the music plays.
    private func watch() {
        guard let state = environment?.playerService.state else { return }
        withObservationTracking {
            _ = state.currentVideo?.id
            _ = state.playbackState
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.watch()
                self?.updateSoon()
            }
        }
    }

    /// A song that starts changes a few things in a row.
    private func updateSoon() {
        making?.cancel()
        making = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await update()
        }
    }

    // MARK: - What they show

    private func update() async {
        guard let environment else { return }
        let state = environment.playerService.state
        // Songs that aren't remembered don't show on the Home Screen either.
        let current = environment.settingsManager.incognitoModeEnabled ? nil : state.currentVideo
        let played = environment.dataManager.watchHistory(limit: 40).map { $0.toVideo() }.filter { $0.isOnYouTube && !$0.isLongMix }
        let song = current ?? played.first
        var new = PlayerWidgetShelf()
        if let song { new.song = await self.song(song, side: 480) }
        new.isPlaying = current != nil && [.playing, .buffering, .loading].contains(state.playbackState)
        for other in played where other.id != song?.id && new.recent.count < 8 { new.recent.append(await self.song(other, side: 180)) }
        guard !Task.isCancelled, new != shown else { return }
        shown = new
        new.date = Date()
        guard let data = new.data else { return }
        await Task.detached { PlayerWidgetPlace.write(data) }.value
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func song(_ song: Video, side: CGFloat) async -> PlayerWidgetSong {
        var made = PlayerWidgetSong(id: song.id.videoID, title: PlayerSongText.title(song.title, channel: song.author.name), artist: song.songArtist)
        let key = "\(song.id.videoID) \(Int(side))"
        if small[key] == nil, let cover = try? await PlayerSharedCover(pictures: song.thumbnailURLsByQuality).jpeg(side: side) {
            let palette = await PlayerAmbience.shared.palette(for: song) ?? .idle
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            UIColor(palette.main.color(luminance: 0.03 * palette.depth)).getRed(&red, green: &green, blue: &blue, alpha: nil)
            if small.count > 40 { small.removeAll() }
            small[key] = (cover, [red, green, blue].map { (Double($0) * 1000).rounded() / 1000 })
        }
        if let known = small[key] { (made.cover, made.tone) = (known.cover, known.tone) }
        return made
    }

    // MARK: - Their buttons

    private func toggle() async {
        guard let environment else { return }
        let player = environment.playerService
        if player.state.currentVideo != nil, player.state.playbackState != .idle {
            let wasPlaying = player.state.playbackState == .playing
            player.togglePlayPause()
            await settle { ($0 == .playing) != wasPlaying }
        } else if let session = environment.sessions.last {
            environment.bringBack(session, expands: false)
            await settle { $0 == .playing }
        } else if let song = environment.dataManager.watchHistory(limit: 20).map({ $0.toVideo() }).first(where: \.isOnYouTube) {
            player.openVideo(song, startTime: 0, forceStartTime: true, expands: false)
            await settle { $0 == .playing }
        }
    }

    private func next() async {
        guard let environment else { return }
        guard environment.playerService.state.currentVideo != nil else { return await toggle() }
        await environment.playerService.playNext()
        await settle { $0 == .playing }
    }

    /// iOS draws the widget again when this is over, so it has to be right by then.
    private func settle(_ isDone: (PlaybackState) -> Bool) async {
        guard let state = environment?.playerService.state else { return }
        let limit = Date().addingTimeInterval(6)
        while Date() < limit, !isDone(state.playbackState) { try? await Task.sleep(for: .milliseconds(120)) }
        making?.cancel()
        await update()
    }
}
