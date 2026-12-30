//
//  VideoThumbnailView.swift
//  Yattee
//
//  Reusable video thumbnail component with consistent 16:9 aspect ratio and optional overlays.
//

import SwiftUI
#if os(iOS)
import Nuke
#endif
import NukeUI

/// A `LazyImage` that steps through candidate URLs, advancing to the next
/// (lower-quality) one when a load fails.
///
/// YouTube's CDN (and the backends that wrap it) frequently advertise
/// `maxresdefault`/`sddefault` thumbnails that don't exist for older or
/// low-resolution uploads and return 404. Pass best-quality-first candidates
/// (e.g. `video.thumbnailURLsByQuality`) so a valid thumbnail is always shown.
struct FallbackLazyImage<Content: View>: View {
    let urls: [URL]
    @ViewBuilder let content: (LazyImageState) -> Content

    /// Index into `urls` of the URL currently being attempted.
    @State private var candidateIndex = 0
    /// How often none of them could be loaded, and which try this is.
    @State private var failures = 0
    @State private var attempt = 0

    private var currentURL: URL? {
        guard urls.indices.contains(candidateIndex) else { return urls.last }
        return urls[candidateIndex]
    }

    var body: some View {
        LazyImage(url: currentURL) { state in
            content(state)
        }
        .onCompletion { result in
            guard case .failure(let error) = result else { return }
            if candidateIndex < urls.count - 1 {
                candidateIndex += 1
            } else if Self.mayWorkLater(error) {
                failures += 1
            }
        }
        .id(attempt)
        .onChange(of: urls) {
            candidateIndex = 0
            failures = 0
        }
        .task(id: failures) {
            // A cover that failed without a connection comes once there is one.
            guard (1...4).contains(failures) else { return }
            try? await Task.sleep(for: .seconds([2, 5, 12, 30][failures - 1]))
            guard !Task.isCancelled else { return }
            candidateIndex = 0
            attempt += 1
        }
    }

    /// Whether the connection was the problem, and not the picture.
    private static func mayWorkLater(_ error: any Error) -> Bool {
        #if os(iOS)
        (error as? ImagePipeline.Error)?.dataLoadingError is URLError
        #else
        false
        #endif
    }
}

#if os(iOS)
/// Small covers load small pictures. The full-size still of a video takes 16
/// times the memory of one that fits a row, and pushes the others out of the cache.
enum PlayerCoverURLs {
    /// The same candidates, led by one that fits a cover of this height.
    static func fitting(_ height: CGFloat, _ urls: [URL]) -> [URL] {
        guard height > 0, height <= 200 else { return urls }
        var result: [URL] = []
        for url in urls {
            guard let small = variant(of: url, isRow: height <= 76), !result.contains(small) else { continue }
            result.append(small)
        }
        return result + urls.filter { !result.contains($0) }
    }

    /// Where covers come from. A server of one's own may be gone by now.
    private static let pictureHosts = ["ytimg.com", "googleusercontent.com", "ggpht.com"]

    /// The covers of a YouTube song. Google's come first, and there is always
    /// one, also for songs that were saved without a picture or with one from a
    /// server that no longer answers.
    static func youTube(_ own: [URL], videoID: String) -> [URL] {
        let google = own.filter { url in
            url.isFileURL || pictureHosts.contains { url.host()?.hasSuffix($0) == true }
        }
        if google.count == own.count, !own.isEmpty { return own }
        guard videoID.count == 11 else { return own }
        let always = ["hqdefault", "mqdefault"].compactMap { URL(string: "https://i.ytimg.com/vi/\(videoID)/\($0).jpg") }
        return google + always.filter { !google.contains($0) } + own.filter { !google.contains($0) }
    }

    private static let prefetcher: ImagePrefetcher = {
        let prefetcher = ImagePrefetcher(destination: .memoryCache, maxConcurrentRequestCount: 4)
        prefetcher.priority = .low
        return prefetcher
    }()

    /// Loads the covers of a list before it is scrolled into view.
    static func prefetch(_ songs: some Sequence<Video>) {
        prefetcher.startPrefetching(with: songs.prefix(24).compactMap { fitting(54, $0.thumbnailURLsByQuality).first })
    }

    /// The sharpest picture of a song that needs no loading.
    static func pictureInMemory(for video: Video) -> UIImage? {
        let cache = ImagePipeline.shared.cache
        for url in video.thumbnailURLsByQuality + fitting(180, video.thumbnailURLsByQuality) + fitting(50, video.thumbnailURLsByQuality) {
            if let picture = cache[ImageRequest(url: url)]?.image { return picture }
        }
        return nil
    }

    private static func variant(of url: URL, isRow: Bool) -> URL? {
        let host = url.host() ?? ""
        if host.hasSuffix("ytimg.com") {
            // Every video has this still. It is 320 by 180, without black bars.
            let parts = url.pathComponents
            guard isRow, parts.count == 4, parts[1] == "vi" || parts[1] == "vi_webp" else { return nil }
            return URL(string: "https://i.ytimg.com/vi/\(parts[2])/mqdefault.jpg")
        }
        if host.hasSuffix("googleusercontent.com") || host.hasSuffix("ggpht.com") {
            // Cover art comes in any size that is asked for.
            let text = url.absoluteString
            guard let size = text.range(of: #"=w\d+-h\d+"#, options: .regularExpression) else { return nil }
            let side = isRow ? 226 : 544
            return URL(string: text.replacingCharacters(in: size, with: "=w\(side)-h\(side)"))
        }
        return nil
    }
}
#endif

/// A reusable video thumbnail view with 16:9 aspect ratio.
///
/// Supports optional overlays for:
/// - Watch progress bar
/// - Duration badge
/// - Download status (completed checkmark or progress indicator)
/// - Live badge
struct VideoThumbnailView: View {
    let url: URL?

    /// Lower-quality URLs to try, in priority order, if `url` fails to load.
    ///
    /// YouTube's CDN (and the backends that wrap it) frequently advertise
    /// `maxresdefault`/`sddefault` thumbnails that don't exist for older or
    /// low-resolution uploads and return 404. When the primary `url` fails we
    /// step through these so a valid thumbnail is always shown.
    var fallbackURLs: [URL] = []

    var cornerRadius: CGFloat = 8
    var watchProgress: Double? = nil
    var duration: String? = nil
    var durationAlignment: Alignment = .bottomLeading
    var isDownloaded: Bool = false
    var downloadProgress: Double? = nil
    /// When true, shows a spinner instead of progress arc (for unknown file sizes)
    var downloadProgressIndeterminate: Bool = false
    var isLive: Bool = false
    var placeholderTitle: String? = nil
    var isWatched: Bool = false
    var artworkAspectRatio: CGFloat = 16.0 / 9.0

    /// De-duplicated candidate URLs, best-quality first.
    private var candidates: [URL] {
        var seen = Set<URL>()
        return ([url] + fallbackURLs).compactMap { $0 }.filter { seen.insert($0).inserted }
    }

    var body: some View {
        framedImage
        .clipped()
        .overlay(alignment: .bottom) {
            watchProgressBar
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(alignment: durationAlignment) {
            durationBadge
        }
        .overlay(alignment: .bottomTrailing) {
            downloadIndicator
        }
        .overlay(alignment: .topTrailing) {
            liveBadge
        }
        .overlay(alignment: .topLeading) {
            watchedCheckmark
        }
    }

    /// The picture, filling a frame of the requested shape. On iOS the frame is
    /// laid out first, so a wide picture cannot stretch a square cover.
    @ViewBuilder
    private var framedImage: some View {
        #if os(iOS)
        Color.clear
            .aspectRatio(artworkAspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    picture(PlayerCoverURLs.fitting(geometry.size.height, candidates))
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        #else
        picture(candidates).aspectRatio(artworkAspectRatio, contentMode: .fit)
        #endif
    }

    private func picture(_ urls: [URL]) -> some View {
        FallbackLazyImage(urls: urls) { state in
            if let image = state.image {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    #if os(iOS)
                    // Crop the black bars built into 4:3 stills.
                    .scaleEffect(artworkAspectRatio < 1.3 && state.isLetterboxed ? 4 / 3 : 1)
                    #endif
            } else {
                Rectangle()
                    #if os(iOS)
                    .fill(Color.primary.opacity(0.07))
                    #else
                    .fill(.quaternary)
                    #endif
                    .overlay {
                        #if os(iOS)
                        if artworkAspectRatio < 1.3 {
                            Image(systemName: "music.note").font(.title3).foregroundStyle(.tertiary)
                        }
                        #endif
                        if let title = placeholderTitle, artworkAspectRatio > 1.3 {
                            Text(title)
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .padding(8)
                        }
                    }
            }
        }
    }

    // MARK: - Overlays

    @ViewBuilder
    private var watchProgressBar: some View {
        #if !os(iOS)
        // Live streams have no fixed timeline, so a progress bar is meaningless
        if !isLive, let progress = watchProgress, progress > 0 && progress < 1 {
            GeometryReader { geo in
                Rectangle()
                    .fill(.red)
                    .frame(width: geo.size.width * progress, height: 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        #endif
    }

    @ViewBuilder
    private var durationBadge: some View {
        if let duration, !duration.isEmpty {
            DurationBadge(text: duration)
                .padding(cornerRadius > 6 ? 6 : 4)
        }
    }

    @ViewBuilder
    private var downloadIndicator: some View {
        if isDownloaded {
            Image(systemName: "arrow.down.circle")
                .font(.caption)
                .foregroundStyle(.white)
                .padding(4)
                .background(.black.opacity(0.8))
                .clipShape(Circle())
                .padding(4)
        } else if let progress = downloadProgress, progress < 1 || downloadProgressIndeterminate {
            DownloadProgressIndicator(
                progress: progress,
                size: cornerRadius > 6 ? 28 : 22,
                isIndeterminate: downloadProgressIndeterminate
            )
            .padding(4)
        }
    }

    @ViewBuilder
    private var liveBadge: some View {
        if isLive {
            Text(String(localized: "video.badge.live"))
                .font(.caption2)
                .fontWeight(.bold)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.red)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .padding(6)
        }
    }

    @ViewBuilder
    private var watchedCheckmark: some View {
        if isWatched && !isLive {
            #if os(tvOS)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: cornerRadius > 6 ? 32 : 22, weight: .bold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Color.black)
                .shadow(color: .black.opacity(0.5), radius: 4, x: 0, y: 2)
                .padding(cornerRadius > 6 ? 4 : 2)
            #else
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: cornerRadius > 6 && artworkAspectRatio > 1.3 ? 20 : 13))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.background, .tint)
                .padding(cornerRadius > 6 ? 3 : 2)
            #endif
        }
    }
}

// MARK: - Preview

#Preview("Default") {
    VideoThumbnailView(url: nil)
        .frame(width: 280)
        .padding()
}

#Preview("With Progress") {
    VideoThumbnailView(
        url: nil,
        watchProgress: 0.6,
        duration: "12:34"
    )
    .frame(width: 280)
    .padding()
}

#Preview("Downloaded") {
    VideoThumbnailView(
        url: nil,
        duration: "1:23:45",
        isDownloaded: true
    )
    .frame(width: 280)
    .padding()
}

#Preview("Live") {
    VideoThumbnailView(
        url: nil,
        isLive: true
    )
    .frame(width: 280)
    .padding()
}

#Preview("Watched") {
    VideoThumbnailView(
        url: nil,
        duration: "12:34",
        isWatched: true
    )
    .frame(width: 280)
    .padding()
}
