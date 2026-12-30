//
//  OrientationManager.swift
//  Player
//
//  Which way the screen may turn. Pages and songs stay upright. A video that is
//  open turns with the phone, and stays the way that was asked for with a button.
//

import Observation
import UIKit

@MainActor
@Observable
final class OrientationManager {
    static let shared = OrientationManager()

    /// Whether the app may turn the screen by itself. It may not where windows are
    /// freely sized, and on the inner display of a phone that folds. There the
    /// system decides, and full screen hides what is around the video instead.
    var canRotateProgrammatically = true {
        didSet { if !canRotateProgrammatically { release() } }
    }

    /// A video is open that turns with the phone.
    var followsPhone = false {
        didSet {
            guard followsPhone != oldValue else { return }
            if followsPhone {
                UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            } else {
                UIDevice.current.endGeneratingDeviceOrientationNotifications()
            }
            announce()
        }
    }

    /// What was asked for with a button. It holds until the phone is turned that way too.
    private var held: UIInterfaceOrientationMask?

    private init() {
        NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { OrientationManager.shared.phoneTurned() }
        }
    }

    var supportedOrientations: UIInterfaceOrientationMask {
        if let held { return held }
        guard UIDevice.current.userInterfaceIdiom == .phone else { return .all }
        return followsPhone || !canRotateProgrammatically ? .allButUpsideDown : .portrait
    }

    // MARK: - With a button

    func hold(_ orientation: UIInterfaceOrientationMask) {
        guard canRotateProgrammatically else { return }
        held = orientation
        announce()
    }

    func release() {
        guard held != nil else { return }
        held = nil
        announce()
    }

    /// Pages are upright, however the phone is held when a video closes.
    func comeBackUpright() {
        followsPhone = false
        release()
        guard canRotateProgrammatically, UIDevice.current.userInterfaceIdiom == .phone, let scene = Self.scene,
              scene.screen.bounds.width > scene.screen.bounds.height else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
    }

    private func phoneTurned() {
        guard followsPhone, let held else { return }
        let phone = UIDevice.current.orientation
        let isThere = held == .portrait ? phone == .portrait : phone.isLandscape
        if isThere { release() }
    }

    // MARK: - The system

    /// `UISceneErrorDomain` code for windows whose orientation the app can't change.
    static let orientationChangeForbiddenErrorCode = 101

    /// Remembers that the system refuses to turn the screen. Returns whether that was the reason.
    @discardableResult
    func noteGeometryUpdateFailure(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == UISceneErrorDomain, nsError.code == Self.orientationChangeForbiddenErrorCode else { return false }
        canRotateProgrammatically = false
        return true
    }

    private static var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
    }

    /// Has the system ask again.
    private func announce() {
        for window in Self.scene?.windows ?? [] { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }
}
