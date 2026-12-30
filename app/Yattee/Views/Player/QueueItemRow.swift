//
//  QueueItemRow.swift
//  Yattee
//
//  A row displaying a queued video with drag handle and remove action.
//

import SwiftUI

struct QueueItemRow: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var typeSize

    let queuedVideo: QueuedVideo
    /// Position in queue (nil hides the number, used for history items)
    let index: Int?
    let isCurrentlyPlaying: Bool
    let onRemove: () -> Void
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                // Index number or playing indicator
                Group {
                    if isCurrentlyPlaying {
                        PlayerMark(isPlaying: appEnvironment?.playerService.state.playbackState == .playing, height: 16, tint: .primary)
                    } else if let index {
                        Text("\(index)")
                            .font(.caption.monospacedDigit())
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                    } else {
                        // No index - show empty space (for history items)
                        Color.clear
                    }
                }
                .frame(width: 24)

                // Thumbnail
                DeArrowVideoThumbnail(video: queuedVideo.video, cornerRadius: 8, artworkAspectRatio: 1)
                    .frame(width: 48, height: 48)

                // Video info
                VStack(alignment: .leading, spacing: 2) {
                    PlayerName(queuedVideo.video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                        .font(.callout.weight(isCurrentlyPlaying ? .semibold : .medium))
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    PlayerName(queuedVideo.video.songArtist)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(queuedVideo.video.formattedDuration)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label(String(localized: "queue.item.remove"), systemImage: "trash")
            }
        }
    }
}
