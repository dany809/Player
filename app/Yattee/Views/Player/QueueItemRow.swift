//
//  QueueItemRow.swift
//  Player
//
//  A song of the queue.
//

import SwiftUI

struct QueueItemRow: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var typeSize
    let song: Video
    var isPlaying = false

    var body: some View {
        HStack(spacing: 12) {
            DeArrowVideoThumbnail(video: song, cornerRadius: 8, artworkAspectRatio: 1)
                .frame(width: 48, height: 48)
                .overlay { if isPlaying { PlayerCurrentSongBadge(cornerRadius: 8) } }
            VStack(alignment: .leading, spacing: 2) {
                PlayerName(song.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                    .font(.callout.weight(isPlaying ? .semibold : .medium))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                PlayerName(song.songArtist)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(song.formattedDuration)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
