//
//  PlayerIdentity.swift
//  Player
//
//  Which app the song on the Lock Screen and in the Dynamic Island belongs to. iOS
//  takes that from the certificate an app is signed with. Tools that sign an app on
//  the iPhone often use one that is made out to another app, or to any, and then a
//  tap on the song finds nothing to open. So the app says who it is.
//

import Foundation

enum PlayerIdentity {
    /// The ID in the app's signature, without the team: "stream.yattee.app", that of
    /// another app, or "*". Nil when there is none.
    static let signed: String? = {
        guard let create = call("SecTaskCreateFromSelf", as: (@convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?).self),
              let copy = call("SecTaskCopyValueForEntitlement", as: (@convention(c) (CFTypeRef, CFString, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?).self),
              let me = create(nil)?.takeRetainedValue(),
              let id = copy(me, "application-identifier" as CFString, nil)?.takeRetainedValue() as? String
        else { return nil }
        return withoutTeam(id)
    }()

    /// "ABCDE12345.stream.yattee.app" is "stream.yattee.app"
    static func withoutTeam(_ id: String) -> String {
        guard let dot = id.firstIndex(of: ".") else { return id }
        return String(id[id.index(after: dot)...])
    }

    /// Tells iOS which app a tap on the song opens. Not needed, and not done, when the
    /// signature already says so. Said again with every song and whenever the app goes
    /// away, because iOS may have forgotten it.
    static func claimSong() {
        guard let own = Bundle.main.bundleIdentifier, signed != own else { return }
        guard let origin = call("MRMediaRemoteGetLocalOrigin", as: (@convention(c) () -> Unmanaged<CFTypeRef>?).self)?()?.takeUnretainedValue(),
              let set = call("MRMediaRemoteSetParentApplication", as: (@convention(c) (CFTypeRef, CFString) -> Void).self)
        else { return LoggingService.shared.logPlayer("Lock Screen: signed as \(signed ?? "nobody"), and iOS can't be told that this is \(own)") }
        set(origin, own as CFString)
        LoggingService.shared.logPlayer("Lock Screen: signed as \(signed ?? "nobody"), a tap on the song opens \(own)")
    }

    /// A function that iOS has but doesn't offer. Without it, everything else still works.
    private static func call<Function>(_ name: String, as type: Function.Type) -> Function? {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        let found = dlsym(everywhere, name)
            ?? dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY).flatMap { dlsym($0, name) }
        return found.map { unsafeBitCast($0, to: type) }
    }
}
