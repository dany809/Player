//
//  PlayerTips.swift
//  Player
//
//  Short hints for what one can't see: that a song's row can be swiped, and that
//  the cover has other styles. Each shows until it was closed or tried.
//

import SwiftUI

enum PlayerTip: String, CaseIterable {
    case swipe, looks
}

@MainActor @Observable
final class PlayerTips {
    static let shared = PlayerTips()
    static let key = "player.tips.learned"
    private var learned: Set<String>

    private init() { learned = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? []) }

    func isDue(_ tip: PlayerTip) -> Bool { !learned.contains(tip.rawValue) }

    func learn(_ tip: PlayerTip) {
        guard learned.insert(tip.rawValue).inserted else { return }
        UserDefaults.standard.set(learned.sorted(), forKey: Self.key)
    }
}

/// On top of the first list of songs one opens.
struct PlayerSwipeTip: View {
    var body: some View {
        if PlayerTips.shared.isDue(.swipe) {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            HStack(spacing: 14) {
                Image(systemName: "hand.draw.fill").font(.title3).foregroundStyle(.secondary).accessibilityHidden(true)
                Text("Swipe a song to the left to play it next or share it. Hold it for more.")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { PlayerTips.shared.learn(.swipe) } } label: {
                    Image(icon: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle())
                .accessibilityLabel("Close the tip")
            }
            .padding(.leading, 16)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.08), in: shape)
            .playerEdge(shape, strength: 0.5)
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.vertical, 8)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}

/// Over the cover on Now Playing, together with a small nudge of the cover.
struct PlayerLooksTip: View {
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isShown {
                Label { Text("Swipe for other styles") } icon: { Image(systemName: "hand.draw.fill") }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(.black.opacity(0.6), in: Capsule())
                    .playerEdge(Capsule(), strength: 0.6)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            guard PlayerTips.shared.isDue(.looks) else { return }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, PlayerTips.shared.isDue(.looks) else { return }
            withAnimation(.snappy) { isShown = true }
            if !reduceMotion { await PlayerLookStore.shared.nudge() }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { isShown = false }
            PlayerTips.shared.learn(.looks)
        }
        .onChange(of: PlayerLookStore.shared.look) {
            PlayerTips.shared.learn(.looks)
            withAnimation(.easeOut(duration: 0.2)) { isShown = false }
        }
    }
}
