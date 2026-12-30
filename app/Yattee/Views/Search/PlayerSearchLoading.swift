//
//  PlayerSearchLoading.swift
//  Player
//
//  Stands in for the results while a search runs: what is searched for, and the
//  shape of the list with light passing over it.
//

#if os(iOS)
import SwiftUI

struct PlayerSearchLoading: View {
    let query: String
    var kind = PlayerMusic.Kind.songs
    var coverSide: CGFloat = 54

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
                if kind == .albums {
                    LazyVGrid(columns: PlayerAlbumTile.columns, spacing: 22) {
                        ForEach(0..<6, id: \.self) { _ in PlayerWaitingTile() }
                    }
                } else {
                    ForEach(0..<10, id: \.self) { index in
                        PlayerWaitingRow(index: index, side: kind == .artists ? 60 : coverSide, isRound: kind == .artists)
                    }
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.top, 12)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Searching for \(query)")
        .accessibilityIdentifier("search.loading")
    }
}
#endif
