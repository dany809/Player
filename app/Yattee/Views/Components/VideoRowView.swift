//
//  VideoRowView.swift
//  Yattee
//
//  A video row for list layouts.
//

import SwiftUI

/// A video row for list layouts.
///
/// Automatically handles DeArrow integration for titles and thumbnails.
/// On iOS/macOS, supports configurable tap zones for thumbnail and text area.
struct VideoRowView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.videoQueueContext) private var videoQueueContext

    let video: Video
    var style: VideoRowStyle = .regular
    var watchProgress: Double? = nil
    /// Custom metadata text to show instead of views/date (e.g., remaining time).
    var customMetadata: String? = nil
    /// Optional index number to display before thumbnail (for playlists).
    var index: Int? = nil
    /// When true, disables internal tap handling so parent view can handle all taps.
    var disableInternalTapHandling: Bool = false
    /// When false, hides the thumbnail (e.g. details panel related page setting).
    var showThumbnail: Bool = true

    // Platform-specific fonts
    private var titleFont: Font {
        style == .compact ? .subheadline : .callout
    }
    private var authorFont: Font {
        style == .compact ? .caption : .footnote
    }
    private var metadataFont: Font {
        .caption2
    }
    
    @Environment(\.dynamicTypeSize) private var typeSize

    private var thumbnailTapAction: VideoTapAction {
        appEnvironment?.settingsManager.thumbnailTapAction ?? .playVideo
    }
    
    private var textAreaTapAction: VideoTapAction {
        appEnvironment?.settingsManager.textAreaTapAction ?? .playVideo
    }

    private var accessibilityLabelText: String {
        var parts = [video.songTitle(using: appEnvironment?.deArrowBrandingProvider), video.songArtist]
        let duration = video.formattedDuration
        if !duration.isEmpty {
            parts.append(duration)
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // Index number (for playlists)
            if let index {
                Text("\(index)")
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
            }
            
            // Thumbnail
            if showThumbnail {
                thumbnailView
                    .zoomTransitionSource(id: video.id)
            }

            // Info
            infoView

            if style != .compact, !video.formattedDuration.isEmpty {
                Text(video.formattedDuration)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier("video.row.\(video.id.videoID)")
        .accessibilityLabel(accessibilityLabelText)
    }
    
    private var artworkAspectRatio: CGFloat {
        1
    }

    @ViewBuilder
    private var thumbnailView: some View {
        let cornerRadius: CGFloat = style == .large ? 10 : style == .regular ? 8 : 7
        let badgeDuration: String? = nil
        DeArrowVideoThumbnail(
            video: video,
            cornerRadius: cornerRadius,
            watchProgress: watchProgress,
            duration: badgeDuration,
            artworkAspectRatio: artworkAspectRatio
        )
        .frame(width: style.coverSide, height: style.coverSide)
        .overlay {
            if appEnvironment?.playerService.state.currentVideo?.id == video.id {
                PlayerCurrentSongBadge(cornerRadius: cornerRadius)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .if(thumbnailTapAction != .playVideo && !disableInternalTapHandling) { view in
            view.highPriorityGesture(
                TapGesture().onEnded {
                    handleTapAction(thumbnailTapAction)
                }
            )
        }
    }
    
    @ViewBuilder
    private var infoView: some View {
        VStack(alignment: .leading, spacing: 2) {
            PlayerName(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(titleFont.weight(.medium))
                .lineLimit(style == .large || typeSize.isAccessibilitySize ? 2 : 1)

            HStack(spacing: 4) {
                if style == .compact {
                    // In compact mode, show author and duration inline with dot separator
                    let duration = video.formattedDuration
                    let author = video.songArtist
                    Text(duration.isEmpty ? author : "\(author) · \(duration)")
                        .font(authorFont)
                        .foregroundStyle(.secondary)
                } else {
                    PlayerName(video.songArtist)
                        .font(authorFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if style != .compact {
                if let custom = customMetadata {
                    Text(custom)
                        .font(metadataFont)
                        .foregroundStyle(.tertiary)
                } else {
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .if(textAreaTapAction != .playVideo && !disableInternalTapHandling) { view in
            view.highPriorityGesture(
                TapGesture().onEnded {
                    handleTapAction(textAreaTapAction)
                }
            )
        }
    }
    
    private func handleTapAction(_ action: VideoTapAction) {
        guard let env = appEnvironment else { return }
        
        switch action {
        case .playVideo:
            // This should not be called since we only add gesture for non-playVideo actions
            // The .tappableVideo() modifier will handle playVideo actions
            break
        case .openInfo:
            env.navigationCoordinator.navigate(to: .video(.loaded(video), queueContext: videoQueueContext))
        case .none:
            break
        }
    }
}

// MARK: - Preview

#Preview("Row") {
    VideoRowView(
        video: .preview,
        watchProgress: 0.6
    )
    .padding()
}
