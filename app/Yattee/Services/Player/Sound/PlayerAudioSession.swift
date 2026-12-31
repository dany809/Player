//
//  PlayerAudioSession.swift
//  Player
//
//  mpv turns the sound of the whole app off whenever one of its outputs closes, and
//  asks for the settings of a film whenever one opens. That is fine with one song at
//  a time. When two cross, the end of the first would silence the second.
//

import AVFoundation
import os

enum PlayerAudioSession {
    private static let inUse = OSAllocatedUnfairLock(initialState: false)

    /// Whether the player has a song. As long as it has one, the sound stays on,
    /// whatever mpv says. mpv asks from threads of its own.
    static var isInUse: Bool {
        get { inUse.withLock { $0 } }
        set { inUse.withLock { $0 = newValue } }
    }

    /// Puts itself between mpv and iOS. Once, before the first song.
    static let watch: Void = {
        guard let session = object_getClass(AVAudioSession.sharedInstance()) else { return }

        let turn = NSSelectorFromString("setActive:withOptions:error:")
        if let method = class_getInstanceMethod(session, turn) {
            typealias Turn = @convention(c) (AVAudioSession, Selector, Bool, UInt, UnsafeMutableRawPointer?) -> Bool
            let ask = unsafeBitCast(method_getImplementation(method), to: Turn.self)
            let own: @convention(block) (AVAudioSession, Bool, UInt, UnsafeMutableRawPointer?) -> Bool = { session, isOn, options, error in
                if !isOn, isInUse {
                    LoggingService.shared.logPlayer("Sound: an engine is done, and the sound stays on for the song that plays")
                    return true
                }
                return ask(session, turn, isOn, options, error)
            }
            method_setImplementation(method, imp_implementationWithBlock(own))
        }

        // Every change of these settings can interrupt the song that is on.
        let mode = NSSelectorFromString("setMode:error:")
        if let method = class_getInstanceMethod(session, mode) {
            typealias Mode = @convention(c) (AVAudioSession, Selector, NSString, UnsafeMutableRawPointer?) -> Bool
            let ask = unsafeBitCast(method_getImplementation(method), to: Mode.self)
            let own: @convention(block) (AVAudioSession, NSString, UnsafeMutableRawPointer?) -> Bool = { session, name, error in
                if name as String == AVAudioSession.Mode.moviePlayback.rawValue { return true }
                return ask(session, mode, name, error)
            }
            method_setImplementation(method, imp_implementationWithBlock(own))
        }
    }()
}
