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
/// Download status is automatically shown from the download manager.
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
    #if os(tvOS)
    private var titleFont: Font {
        style == .compact ? .caption : .body
    }
    private var authorFont: Font {
        style == .compact ? .caption2 : .subheadline
    }
    private var metadataFont: Font {
        style == .compact ? .caption2 : .caption
    }
    #elseif os(macOS)
    private var titleFont: Font {
        style == .compact ? .subheadline : .body
    }
    private var authorFont: Font {
        style == .compact ? .caption : .subheadline
    }
    private var metadataFont: Font {
        style == .compact ? .caption2 : .caption
    }
    #else
    private var titleFont: Font {
        style == .compact ? .subheadline : .callout
    }
    private var authorFont: Font {
        style == .compact ? .caption : .footnote
    }
    private var metadataFont: Font {
        .caption2
    }
    #endif
    
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var typeSize
    #endif

    #if !os(tvOS)
    private var thumbnailTapAction: VideoTapAction {
        appEnvironment?.settingsManager.thumbnailTapAction ?? .playVideo
    }
    
    private var textAreaTapAction: VideoTapAction {
        #if os(iOS)
        appEnvironment?.settingsManager.textAreaTapAction ?? .playVideo
        #else
        appEnvironment?.settingsManager.textAreaTapAction ?? .openInfo
        #endif
    }
    #endif

    private var accessibilityLabelText: String {
        #if os(iOS)
        var parts = [video.songTitle(using: appEnvironment?.deArrowBrandingProvider), video.songArtist]
        #else
        var parts = [video.displayTitle(using: appEnvironment?.deArrowBrandingProvider), video.author.name]
        #endif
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
                    #if os(iOS)
                    .font(.footnote.weight(.medium).monospacedDigit())
                    #else
                    .font(.subheadline)
                    #endif
                    .foregroundStyle(.secondary)
                    #if os(tvOS)
                    .lineLimit(1)
                    .frame(width: 60, alignment: .trailing)
                    #elseif os(iOS)
                    .frame(width: 22)
                    #else
                    .frame(width: 32)
                    #endif
            }
            
            // Thumbnail
            if showThumbnail {
                thumbnailView
                    .zoomTransitionSource(id: video.id)
            }

            // Info
            infoView

            #if os(iOS)
            if style != .compact, !video.formattedDuration.isEmpty {
                Text(video.formattedDuration)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            #endif
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier("video.row.\(video.id.videoID)")
        .accessibilityLabel(accessibilityLabelText)
    }
    
    private var artworkAspectRatio: CGFloat {
        #if os(iOS)
        1
        #else
        16.0 / 9.0
        #endif
    }

    @ViewBuilder
    private var thumbnailView: some View {
        #if os(iOS)
        let cornerRadius: CGFloat = style == .large ? 10 : style == .regular ? 8 : 7
        let badgeDuration: String? = nil
        #else
        let cornerRadius: CGFloat = style == .compact ? 9 : style == .regular ? 12 : 16
        let badgeDuration = style == .compact ? nil : video.formattedDuration
        #endif
        DeArrowVideoThumbnail(
            video: video,
            cornerRadius: cornerRadius,
            watchProgress: watchProgress,
            duration: badgeDuration,
            artworkAspectRatio: artworkAspectRatio
        )
        #if os(iOS)
        .frame(width: style.coverSide, height: style.coverSide)
        .overlay {
            if appEnvironment?.playerService.state.currentVideo?.id == video.id {
                PlayerCurrentSongBadge(cornerRadius: cornerRadius)
            }
        }
        #else
        .frame(width: style.thumbnailWidth, height: style.thumbnailHeight)
        #endif
        .clipped()
        #if !os(tvOS)
        .contentShape(Rectangle())
        .if(thumbnailTapAction != .playVideo && !disableInternalTapHandling) { view in
            view.highPriorityGesture(
                TapGesture().onEnded {
                    handleTapAction(thumbnailTapAction)
                }
            )
        }
        #endif
    }
    
    @ViewBuilder
    private var infoView: some View {
        VStack(alignment: .leading, spacing: 2) {
            #if os(iOS)
            PlayerName(video.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(titleFont.weight(.medium))
                .lineLimit(style == .large || typeSize.isAccessibilitySize ? 2 : 1)
            #else
            Text(video.displayTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(titleFont.weight(.semibold))
                .lineLimit(style == .large ? 3 : style == .regular ? 2 : 1)
            #endif

            HStack(spacing: 4) {
                if style == .compact {
                    // In compact mode, show author and duration inline with dot separator
                    let duration = video.formattedDuration
                    #if os(iOS)
                    let author = video.songArtist
                    #else
                    let author = video.author.name
                    #endif
                    Text(duration.isEmpty ? author : "\(author) · \(duration)")
                        .font(authorFont)
                        .foregroundStyle(.secondary)
                } else {
                    #if os(iOS)
                    PlayerName(video.songArtist)
                        .font(authorFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    #else
                    Text(video.author.name)
                        .font(authorFont)
                        .foregroundStyle(.secondary)
                    #endif
                }
            }

            if style != .compact {
                if let custom = customMetadata {
                    Text(custom)
                        .font(metadataFont)
                        .foregroundStyle(.tertiary)
                } else {
                    #if !os(iOS)
                    if video.viewCount != nil || video.formattedPublishedDate != nil {
                        VideoMetadataLine(viewCount: video.formattedViewCount, publishedText: video.formattedPublishedDate)
                            .font(metadataFont)
                            .foregroundStyle(.tertiary)
                    }
                    #endif
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if !os(tvOS)
        .contentShape(Rectangle())
        .if(textAreaTapAction != .playVideo && !disableInternalTapHandling) { view in
            view.highPriorityGesture(
                TapGesture().onEnded {
                    handleTapAction(textAreaTapAction)
                }
            )
        }
        #endif
    }
    
    #if !os(tvOS)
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
    #endif
}

// MARK: - Preview

#Preview("Row") {
    VideoRowView(
        video: .preview,
        watchProgress: 0.6
    )
    .padding()
}
