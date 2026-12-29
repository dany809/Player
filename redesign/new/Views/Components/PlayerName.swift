//
//  PlayerName.swift
//  Player
//

import SwiftUI

/// A song's title or artist, or the name of a playlist, laid out in its own
/// direction. In an English app a long Hebrew name otherwise loses its first
/// words instead of its last, and its punctuation jumps to the wrong side.
struct PlayerName: View {
    let name: String
    init(_ name: String) { self.name = name }

    var body: some View {
        let isRightToLeft = PlayerLyricsMatcher.isRightToLeft(name)
        // Lines stay on the left, like everything else in the app.
        Text(name)
            .multilineTextAlignment(isRightToLeft ? .trailing : .leading)
            .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
    }
}
