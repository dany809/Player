//
//  VideoCardView.swift
//  Yattee
//
//  Reusable video card component with thumbnail, progress, and metadata.
//

import SwiftUI

/// A video card for grid/horizontal scroll layouts.
///
/// Automatically handles DeArrow integration for titles and thumbnails.
struct VideoCardView: View {
    @Environment(\.appEnvironment) private var appEnvironment

    let video: Video
    var watchProgress: Double? = nil
    /// Use compact styling for dense grids (3+ columns).
    var isCompact: Bool = false
    /// Custom metadata text to show instead of views/date (e.g., progress percentage).
    var customMetadata: String? = nil
    /// Custom duration text to show on thumbnail (e.g., remaining time). If nil, uses video.formattedDuration.
    var customDuration: String? = nil

    // Platform-specific fonts
    private var titleFont: Font { isCompact ? .footnote : .subheadline }
    private var authorFont: Font { isCompact ? .caption : .footnote }
    private var metadataFont: Font { isCompact ? .caption2 : .caption }
    

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 4 : 8) {
            // Thumbnail with overlays
            thumbnailView

            // Metadata
            metadataView
        }
        .contentShape(Rectangle())
        .zoomTransitionSource(id: video.id)
    }
    
    private var artworkAspectRatio: CGFloat {
        1
    }

    @ViewBuilder
    private var thumbnailView: some View {
        let radius: CGFloat = isCompact ? 9 : 12
        DeArrowVideoThumbnail(
            video: video,
            cornerRadius: radius,
            watchProgress: watchProgress,
            duration: customDuration ?? video.formattedDuration,
            artworkAspectRatio: artworkAspectRatio
        )
        .overlay {
            if appEnvironment?.playerService.state.currentVideo?.id == video.id {
                PlayerCurrentSongBadge(cornerRadius: radius)
            }
        }
        .contentShape(Rectangle())
    }
    
    @ViewBuilder
    private var metadataView: some View {
        VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
            PlayerName(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(titleFont)
                .fontWeight(.semibold)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            PlayerName(video.songArtist)
                .lineLimit(1)
                .font(authorFont)
                .foregroundStyle(.secondary)

            if let custom = customMetadata {
                Text(custom)
                    .font(metadataFont)
                    .foregroundStyle(.tertiary)
            } else {
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - Preview

#Preview("Card") {
    VideoCardView(
        video: .preview,
        watchProgress: 0.4
    )
    .frame(width: 280)
    .padding()
}

#Preview("Card Compact") {
    VideoCardView(
        video: .preview,
        watchProgress: 0.4,
        isCompact: true
    )
    .frame(width: 110)
    .padding()
}
