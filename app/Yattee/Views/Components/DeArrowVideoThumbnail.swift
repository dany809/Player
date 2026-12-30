//
//  DeArrowVideoThumbnail.swift
//  Yattee
//
//  Video thumbnail that automatically fetches and displays DeArrow branding.
//

import SwiftUI

/// A video thumbnail that automatically handles DeArrow integration.
///
/// This view wraps `VideoThumbnailView` and automatically:
/// - Fetches DeArrow branding when the view appears
/// - Displays the DeArrow thumbnail if available and enabled
/// - Falls back to the original thumbnail otherwise
struct DeArrowVideoThumbnail: View {
    @Environment(\.appEnvironment) private var appEnvironment

    let video: Video

    var cornerRadius: CGFloat = 8
    var watchProgress: Double? = nil
    var duration: String? = nil
    var durationAlignment: Alignment = .bottomLeading
    var artworkAspectRatio: CGFloat = 16.0 / 9.0

    @State private var isWatched = false

    private var deArrowProvider: DeArrowBrandingProvider? {
        appEnvironment?.deArrowBrandingProvider
    }

    /// Ordered thumbnail candidates: DeArrow branding (if any) first, then the
    /// video's own thumbnails best-quality-first. The view falls back through
    /// these so a thumbnail always shows even when higher-res variants 404.
    private var thumbnailCandidates: (primary: URL?, fallbacks: [URL]) {
        let videoURLs = video.thumbnailURLsByQuality
        if let deArrowURL = deArrowProvider?.thumbnailURL(for: video) {
            return (deArrowURL, videoURLs)
        }
        return (videoURLs.first, Array(videoURLs.dropFirst()))
    }

    /// Title to show on placeholder while the thumbnail is loading or absent.
    private var placeholderTitle: String? {
        let title = video.displayTitle(using: deArrowProvider)
        return title.isEmpty ? nil : title
    }

    /// Whether to show watched checkmark from settings.
    private var showWatchedCheckmark: Bool {
        appEnvironment?.settingsManager.showWatchedCheckmark ?? true
    }

    /// Whether this video has been fully watched.
    private var isFinishedWatching: Bool {
        guard showWatchedCheckmark else { return false }
        return isWatched
    }

    /// Updates the watched state from the data manager.
    private func updateWatchedState() {
        // Asking the database for every row costs time while scrolling.
        guard showWatchedCheckmark else { return }
        isWatched = appEnvironment?.dataManager.watchEntry(for: video.id.videoID)?.isFinished ?? false
    }

    var body: some View {
        VideoThumbnailView(
            url: thumbnailCandidates.primary,
            fallbackURLs: thumbnailCandidates.fallbacks,
            cornerRadius: cornerRadius,
            watchProgress: watchProgress,
            duration: duration,
            durationAlignment: durationAlignment,
            isLive: video.isLive,
            placeholderTitle: placeholderTitle,
            isWatched: isFinishedWatching,
            artworkAspectRatio: artworkAspectRatio
        )
        .task(id: video.id) {
            deArrowProvider?.fetchIfNeeded(for: video)
        }
        .onAppear { updateWatchedState() }
        .onChange(of: video.id) { updateWatchedState() }
        .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in
            updateWatchedState()
        }
    }
}

// MARK: - Preview

#Preview {
    DeArrowVideoThumbnail(
        video: .preview,
        watchProgress: 0.5,
        duration: "12:34"
    )
    .frame(width: 280)
    .padding()
}
