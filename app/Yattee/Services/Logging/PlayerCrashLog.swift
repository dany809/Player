//
//  PlayerCrashLog.swift
//  Player
//
//  Writes down where the app was when it crashed, so that the next launch can
//  offer to share it. Everything stays on the iPhone until somebody does.
//

import Foundation
import UIKit

/// What a crash can still write to: opened before, since a crashing app may not
/// ask for anything new. Set once, at launch.
nonisolated(unsafe) private var crashFile: Int32 = -1

private let fatalSignals: [Int32] = [SIGABRT, SIGILL, SIGSEGV, SIGFPE, SIGBUS, SIGTRAP]

/// Runs inside the crash. Only calls that are allowed there.
private func noteSignal(_ signal: Int32) {
    guard crashFile >= 0 else { return }
    withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 16) { text in
        // "signal 11\n"
        let head: StaticString = "signal "
        _ = write(crashFile, head.utf8Start, head.utf8CodeUnitCount)
        text[0] = UInt8(48 + (signal / 10) % 10)
        text[1] = UInt8(48 + signal % 10)
        text[2] = 10
        _ = write(crashFile, text.baseAddress, 3)
    }
    withUnsafeTemporaryAllocation(of: UnsafeMutableRawPointer?.self, capacity: 64) { frames in
        backtrace_symbols_fd(frames.baseAddress!, backtrace(frames.baseAddress!, 64), crashFile)
    }
    fsync(crashFile)
}

enum PlayerCrashLog {
    struct Crash: Sendable {
        let date: Date
        let text: String
    }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Player", directoryHint: .isDirectory)
    }
    private static var running: URL { folder.appending(path: "crash-now.txt") }
    private static var last: URL { folder.appending(path: "crash-last.txt") }

    /// Keeps what the last launch wrote, and gets ready for this one.
    @MainActor
    static func start() {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        if let text = try? String(contentsOf: running, encoding: .utf8), text.contains("signal ") || text.contains("exception ") {
            try? files.removeItem(at: last)
            try? files.moveItem(at: running, to: last)
            LoggingService.shared.error("The app crashed last time", category: .diagnostics)
        }
        let head = "Player \(PlayerVersion.number) (\(PlayerVersion.build)), iOS \(UIDevice.current.systemVersion), \(model)\nstarted \(Date().formatted(.iso8601))\n"
        try? Data(head.utf8).write(to: running)
        crashFile = open(running.path, O_WRONLY | O_APPEND)

        // Objective-C says why it stops. Then the signal below follows.
        NSSetUncaughtExceptionHandler { exception in
            guard crashFile >= 0 else { return }
            let text = "exception \(exception.name.rawValue): \(exception.reason ?? "")\n" + exception.callStackSymbols.joined(separator: "\n") + "\n"
            Data(text.utf8).withUnsafeBytes { _ = write(crashFile, $0.baseAddress, $0.count) }
        }
        for number in fatalSignals {
            var action = sigaction()
            action.__sigaction_u.__sa_handler = { number in
                noteSignal(number)
                // The system's own report follows.
                signal(number, SIG_DFL)
                raise(number)
            }
            // A stack of its own would be needed after an overflow. Without one, that crash isn't noted.
            action.sa_flags = Int32(bitPattern: UInt32(SA_RESETHAND)) | SA_NODEFER
            sigaction(number, &action, nil)
        }
    }

    static var crash: Crash? {
        guard let text = try? String(contentsOf: last, encoding: .utf8), !text.isEmpty else { return nil }
        let date = (try? FileManager.default.attributesOfItem(atPath: last.path)[.modificationDate] as? Date) ?? Date()
        return Crash(date: date, text: text)
    }

    static func forget() { try? FileManager.default.removeItem(at: last) }

    /// "iPhone17,2"
    static var model: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
