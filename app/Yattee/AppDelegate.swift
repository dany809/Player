//
//  AppDelegate.swift
//  Player
//

import UIKit

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // The library opens here rather than in `YatteeApp.init()`, which also
        // runs when iOS only warms the app up and suspends it before
        // `UIApplicationMain` (0xdead10cc if a lock on the file is held). The
        // task keeps a launch in the background running until it is open.
        PlayerCrashLog.start()
        DataManager.didFinishLaunching = true
        var storeTask: UIBackgroundTaskIdentifier = .invalid
        storeTask = application.beginBackgroundTask(withName: "OpenDataStore") {
            LoggingService.shared.warning("Background task OpenDataStore expired", category: .diagnostics)
            if storeTask != .invalid { application.endBackgroundTask(storeTask) }
            storeTask = .invalid
        }
        LoggingService.shared.info(
            "didFinishLaunching", category: .diagnostics,
            details: "applicationState: \(application.applicationState.rawValue), "
                + "prewarm: \(ProcessInfo.processInfo.environment["ActivePrewarm"] == "1"), "
                + "assertion: \(storeTask != .invalid)"
        )
        AppEnvironment.shared.dataManager.openStore(trigger: "didFinishLaunching")
        AppEnvironment.shared.settingsManager.startWithAudioOnce()
        AppEnvironment.shared.settingsManager.forgetHiddenChoicesOnce()
        AppEnvironment.shared.startPlayLog()
        PlayerWidgetUpdater.shared.start(AppEnvironment.shared)
        if storeTask != .invalid { application.endBackgroundTask(storeTask) }
        storeTask = .invalid
        return true
    }

    func application(
        _ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationManager.shared.supportedOrientations
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        LoggingService.shared.debug("[Memory] Received memory warning - draining backend pool", category: .general)
        NotificationCenter.default.post(name: .memoryWarning, object: nil)
    }
}

extension Notification.Name {
    static let memoryWarning = Notification.Name("memoryWarning")
}
