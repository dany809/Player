//
//  PlayerSearchLoading.swift
//  Player
//
//  Stands in for the songs while a search runs: what is searched for, and the
//  shape of the list with light passing over it.
//

#if os(iOS)
import SwiftUI

struct PlayerSearchLoading: View {
    let query: String
    var coverSide: CGFloat = 54
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLit = false

    /// Different enough to look like names.
    private static let widths: [(title: CGFloat, artist: CGFloat)] = [(168, 92), (120, 74), (196, 110), (142, 64), (178, 98)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Searching for “\(query)”")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                ForEach(0..<10, id: \.self) { row($0) }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.top, 12)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Searching for \(query)")
        .accessibilityIdentifier("search.loading")
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { isLit = true }
        }
    }

    private func row(_ index: Int) -> some View {
        let width = Self.widths[index % Self.widths.count]
        return HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).frame(width: coverSide, height: coverSide)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().frame(width: width.title, height: 12)
                Capsule().frame(width: width.artist, height: 9)
            }
            Spacer(minLength: 0)
            Capsule().frame(width: 28, height: 9)
        }
        .foregroundStyle(Color.primary.opacity(isLit ? 0.17 : 0.08))
    }
}
#endif
