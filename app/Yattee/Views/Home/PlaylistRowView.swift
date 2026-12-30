//
//  PlaylistRowView.swift
//  Yattee
//
//  Row view for displaying a playlist in lists.
//

import SwiftUI
import NukeUI

struct PlaylistRowView: View {
    let playlist: LocalPlaylist
    var style: VideoRowStyle = .regular

    private var titleFont: Font {
        style == .compact ? .subheadline.weight(.medium) : .callout.weight(.medium)
    }

    var body: some View {
        HStack(spacing: 14) {
            PlayerArtwork(urls: [playlist.thumbnailURL].compactMap { $0 }, cornerRadius: style == .compact ? 7 : 9)
                .frame(width: style.playlistSide, height: style.playlistSide)

            // Info
            VStack(alignment: .leading, spacing: 4) {
                PlayerName(playlist.title)
                    .font(titleFont)
                    .lineLimit(style == .large ? 2 : 1)

                Text("playlist.videoCountDuration \(playlist.videoCount) \(playlist.formattedTotalDuration)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
    }
}
