//
//  PlayerWaiting.swift
//  Player
//
//  The shapes of songs and albums that are on their way, with light passing
//  over them.
//

#if os(iOS)
import SwiftUI

/// The shape of a row whose song is on its way.
struct PlayerWaitingRow: View {
    let index: Int
    var side: CGFloat = 54
    var isRound = false

    /// Different enough to look like names.
    private static let widths: [(title: CGFloat, artist: CGFloat)] = [(168, 92), (120, 74), (196, 110), (142, 64), (178, 98)]

    var body: some View {
        let width = Self.widths[index % Self.widths.count]
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: isRound ? side / 2 : 8, style: .continuous).frame(width: side, height: side)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().frame(width: width.title, height: 12)
                Capsule().frame(width: width.artist, height: 9)
            }
            Spacer(minLength: 0)
            if !isRound { Capsule().frame(width: 28, height: 9) }
        }
        .modifier(PlayerWaitingLight())
    }
}

/// The shape of an album that is on its way.
struct PlayerWaitingTile: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).aspectRatio(1, contentMode: .fit)
            Capsule().frame(width: 104, height: 11)
            Capsule().frame(width: 66, height: 9)
        }
        .modifier(PlayerWaitingLight())
    }
}

private struct PlayerWaitingLight: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLit = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color.primary.opacity(isLit ? 0.17 : 0.08))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { isLit = true }
            }
    }
}
#endif
