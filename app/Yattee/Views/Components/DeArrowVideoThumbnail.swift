//
//  DeArrowVideoThumbnail.swift
//  Player
//
//  The cover of a song. When its picture fails, the next best one takes over.
//

import SwiftUI

struct DeArrowVideoThumbnail: View {
    let video: Video
    var cornerRadius: CGFloat = 8
    var artworkAspectRatio: CGFloat = 16.0 / 9.0
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        let own = video.thumbnailURLsByQuality
        // A better one that people sent in, if that is switched on
        let better = appEnvironment?.deArrowBrandingProvider.thumbnailURL(for: video)
        VideoThumbnailView(
            url: better ?? own.first,
            fallbackURLs: better == nil ? Array(own.dropFirst()) : own,
            cornerRadius: cornerRadius,
            isLive: video.isLive,
            placeholderTitle: video.title,
            artworkAspectRatio: artworkAspectRatio
        )
        .task(id: video.id) { appEnvironment?.deArrowBrandingProvider.fetchIfNeeded(for: video) }
    }
}

#Preview {
    DeArrowVideoThumbnail(video: .preview).frame(width: 280).padding()
}
