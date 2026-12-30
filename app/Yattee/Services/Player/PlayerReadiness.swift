import Foundation

/// Determines when a set becomes playable without requesting a candidate
/// before its declared availability or after its expiry.
enum PlayerReadiness {
    static func earliest<T>(_ items: [T], now: Date,
                            availableAt: (T) -> Date, expiresAt: (T) -> Date,
                            playable: ([T]) -> Bool) -> (time: Date, items: [T])? {
        let cutoffs = Set([now] + items.map { max(now, availableAt($0)) }).sorted()
        for cutoff in cutoffs {
            let ready = items.filter { availableAt($0) <= cutoff && expiresAt($0) > cutoff }
            if !ready.isEmpty && playable(ready) { return (cutoff, ready) }
        }
        return nil
    }
}
