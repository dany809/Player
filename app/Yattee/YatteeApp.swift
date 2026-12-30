//
//  YatteeApp.swift
//  Player
//
//  Where the app starts.
//

import Nuke
import SwiftUI
import UIKit

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

@main
struct YatteeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appEnvironment = AppEnvironment.shared
    @State private var launchTasksDone = false
    @State private var restoreNowPlayingOnForeground = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        ImageLoadingService.shared.configure()
        PlayerTypography.install()
        BackgroundDiagnostics.shared.start(playerService: AppEnvironment.shared.playerService)
        PerformanceMonitor.shared.start(appEnvironment: AppEnvironment.shared)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .appEnvironment(appEnvironment)
                .tint(appEnvironment.settingsManager.resolvedAccentColor)
                // For sheets as well, which don't belong to a tab.
                .accentColor(appEnvironment.settingsManager.resolvedAccentColor)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                    restoreNowPlayingOnForeground = true
                    appEnvironment.sessions.keep(appEnvironment)
                    LoggingService.shared.logPlayer("Media activation: application entered background")
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    LoggingService.shared.logPlayer("Media activation: application did become active; bundle=" + (Bundle.main.bundleIdentifier ?? "unknown"))
                    restoreActivePlayerIfNeeded()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in
                    restoreActivePlayerIfNeeded()
                }
                .onOpenURL(perform: open)
                .onAppear {
                    SettingsManager.applyTheme(appEnvironment.settingsManager.theme)
                    guard !launchTasksDone else { return }
                    launchTasksDone = true
                    startPlayLog()
                    clearOldHistory()
                    PlayerBackupKeeper.shared.keepUp(appEnvironment)
                }
                .onReceive(NotificationCenter.default.publisher(for: .openDescriptionLink)) { notification in
                    if let url = notification.object as? URL { openFromDescription(url) }
                }
        }
        .commands {
            PlaybackCommands(appEnvironment: appEnvironment)
            NavigationCommands(appEnvironment: appEnvironment)
        }
        .onChange(of: scenePhase) { _, phase in
            LoggingService.shared.info("[ScenePhase] Transition to: \(phase)", category: .general)
            appEnvironment.playerService.handleScenePhase(phase)
            DeviceRotationManager.shared.handleScenePhase(phase)
            switch phase {
            case .active: restoreActivePlayerIfNeeded()
            case .background:
                restoreNowPlayingOnForeground = true
                saveInBackground()
            default: break
            }
        }
    }

    // MARK: - Coming and going

    /// iOS doesn't say when somebody taps the song on the lock screen, so the
    /// player opens whenever the app comes back while a song is on.
    // UIKit and SwiftUI may announce activation in different orders.
    @MainActor
    private func restoreActivePlayerIfNeeded() {
        guard restoreNowPlayingOnForeground,
              UIApplication.shared.applicationState == .active,
              UIApplication.shared.connectedScenes.contains(where: {
                  $0 is UIWindowScene && $0.activationState == .foregroundActive
              }) else { return }
        restoreNowPlayingOnForeground = false
        let player = appEnvironment.playerService
        guard player.state.currentVideo != nil,
              player.state.playbackState != .idle,
              player.state.playbackState != .ended,
              player.state.pipState != .active else { return }
        appEnvironment.navigationCoordinator.expandPlayer(animated: false)
        ExpandedPlayerWindowManager.shared.show(with: appEnvironment, animated: false)
        LoggingService.shared.logPlayer("Media activation: restored current player without restarting playback")
    }

    /// iOS ends an app that still holds the library's file open while it sleeps
    /// (0xdead10cc), so what is not saved yet is saved now.
    private func saveInBackground() {
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "PersistOnBackground") {
            LoggingService.shared.warning("Background task PersistOnBackground expired", category: .diagnostics)
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            task = .invalid
        }
        appEnvironment.dataManager.save()
        PlayerPlayLog.shared.keepOpen()
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        task = .invalid
    }

    /// The plays behind the mixes and the recap. The first time it starts with what
    /// the history knows, so that Home isn't empty.
    private func startPlayLog() {
        let settings = appEnvironment.settingsManager
        PlayerPlayLog.shared.isAllowed = { !settings.incognitoModeEnabled && settings.saveWatchHistory }
        PlayerPlayLog.shared.startIfNeeded {
            appEnvironment.dataManager.watchHistory(limit: 5000).compactMap { entry in
                let song = entry.toVideo()
                return song.isOnYouTube && !song.isLongMix ? PlayerPlay(song, date: entry.updatedAt, heard: entry.watchedSeconds) : nil
            }
        }
    }

    /// Songs older than the history is kept for.
    private func clearOldHistory() {
        let days = appEnvironment.settingsManager.historyRetentionDays
        guard days > 0, let date = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return }
        appEnvironment.dataManager.clearWatchHistory(olderThan: date)
    }

    // MARK: - Links

    private func open(_ link: URL) {
        let url = URLRouter.ownScheme(link)
        let callback = XCallback(url)
        if let action = LinkActionParser().parse(url) {
            if action.dismissesPresentations { appEnvironment.navigationCoordinator.dismissPresentations() }
            Task {
                let result = await LinkActionPerformer(appEnvironment: appEnvironment).perform(action)
                callback?.open(for: result)
            }
            return
        }
        if let callback {
            // Something that Player can't do: tell the app that asked
            reportUnhandledDeepLink(url)
            callback.open(for: .failure(
                code: "unsupportedAction", message: String(localized: "deepLink.unsupported.title", defaultValue: "Can't open link")
            ))
            return
        }
        // Open sheets stay when the link goes nowhere
        guard let destination = URLRouter().route(url) else { return reportUnhandledDeepLink(url) }
        appEnvironment.navigationCoordinator.dismissPresentations()
        open(destination, from: URLRouter().unwrapped(url))
    }

    private func open(_ destination: NavigationDestination, from url: URL) {
        switch destination {
        case .video, .directMedia: Task { await play(url) }
        default: appEnvironment.navigationCoordinator.navigate(to: destination)
        }
    }

    private func reportUnhandledDeepLink(_ url: URL) {
        LoggingService.shared.warning("Deep link not handled: \(url.absoluteString)", category: .general)
        appEnvironment.toastManager.showError(
            String(localized: "deepLink.unsupported.title", defaultValue: "Can't open link"), subtitle: url.absoluteString
        )
    }

    /// A link in the text about a song. While one plays, it asks whether to
    /// play now or later.
    private func openFromDescription(_ url: URL) {
        guard let destination = URLRouter().route(url) else { return }
        guard case .video = destination, appEnvironment.playerService.state.currentVideo != nil else {
            return open(destination, from: url)
        }
        Task {
            guard let song = await song(at: url) else { return }
            appEnvironment.navigationCoordinator.presenter.present(.queueAction(song))
        }
    }

    private func play(_ url: URL) async {
        guard let song = await song(at: url) else { return }
        await LinkVideoResolver(appEnvironment: appEnvironment).play(song, from: url, startTime: URLRouter().parseTimestamp(url))
    }

    private func song(at url: URL) async -> Video? {
        let toast = appEnvironment.toastManager.show(
            scopes: [.main, .player], category: .loading,
            title: String(localized: "deepLink.loading.title", defaultValue: "Loading song…"), autoDismissDelay: 30.0
        )
        defer { appEnvironment.toastManager.dismiss(id: toast) }
        do { return try await LinkVideoResolver(appEnvironment: appEnvironment).song(at: url) } catch {
            appEnvironment.toastManager.showError(
                String(localized: "deepLink.unsupported.title", defaultValue: "Can't open link"), subtitle: error.localizedDescription
            )
            return nil
        }
    }
}
