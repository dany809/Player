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
        #if os(iOS)
        style == .compact ? .subheadline.weight(.medium) : .callout.weight(.medium)
        #else
        style == .compact ? .subheadline : .headline
        #endif
    }

    var body: some View {
        HStack(spacing: 14) {
            #if os(iOS)
            PlayerArtwork(urls: [playlist.thumbnailURL].compactMap { $0 }, cornerRadius: style == .compact ? 7 : 9)
                .frame(width: style.playlistSide, height: style.playlistSide)
            #else
            // Thumbnail
            LazyImage(url: playlist.thumbnailURL) { state in
                if let image = state.image {
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: "music.note.list")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: style.thumbnailWidth, height: style.thumbnailHeight)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            #endif

            // Info
            VStack(alignment: .leading, spacing: 4) {
                PlayerName(playlist.title)
                    .font(titleFont)
                    .lineLimit(style == .large ? 2 : 1)

                Text("playlist.videoCountDuration \(playlist.videoCount) \(playlist.formattedTotalDuration)")
                    #if os(iOS)
                    .font(.footnote.monospacedDigit())
                    #else
                    .font(.caption.monospacedDigit())
                    #endif
                    .foregroundStyle(.secondary)
            }

            #if os(iOS)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
            #endif
        }
    }
}
