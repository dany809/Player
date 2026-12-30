//
//  PlayerShare.swift
//  Player
//
//  Sharing a song, an artist, an album or a playlist. The link goes out with its
//  name and cover, so that nobody gets to see only "youtube.com".
//

import SwiftUI
#if !os(tvOS)
import CoreTransferable
import UniformTypeIdentifiers
#if os(iOS)
import LinkPresentation
import Nuke
import UIKit
#endif

/// A link, with what people should see of it.
struct PlayerShared {
    let link: URL
    let name: String
    var pictures: [URL] = []

    init(link: URL, name: String, pictures: [URL] = []) {
        self.link = link
        self.name = name
        self.pictures = pictures
    }

    /// A song goes out as "Title – Artist".
    @MainActor init(_ video: Video, in environment: AppEnvironment?) {
        let title = video.songTitle(using: environment?.deArrowBrandingProvider)
        let artist = video.songArtist
        link = environment?.shareURL(for: video) ?? video.shareURL
        name = artist.isEmpty ? title : "\(title) – \(artist)"
        pictures = video.thumbnailURLsByQuality
    }
}

/// The cover in the share sheet. It is only loaded once the sheet asks for it.
struct PlayerSharedCover: Transferable {
    let pictures: [URL]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { try await $0.jpeg() }
    }

    @concurrent func jpeg() async throws -> Data {
        #if os(iOS)
        for url in PlayerCoverURLs.fitting(180, pictures) {
            guard let picture = try? await ImagePipeline.shared.image(for: ImageRequest(url: url)),
                  let data = Self.square(picture).jpegData(compressionQuality: 0.88) else { continue }
            return data
        }
        #endif
        throw URLError(.resourceUnavailable)
    }

    #if os(iOS)
    /// The middle of the picture, without the black bars that some have built in.
    private static func square(_ picture: UIImage) -> UIImage {
        let size = picture.size
        let bars = PlayerArtwork.isLetterboxed(size)
        let side = min(size.width, bars ? size.height * 3 / 4 : size.height)
        guard side > 0 else { return picture }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let edge = min(side, 480)
        return UIGraphicsImageRenderer(size: CGSize(width: edge, height: edge), format: format).image { _ in
            let scale = edge / side
            picture.draw(in: CGRect(
                x: (edge - size.width * scale) / 2, y: (edge - size.height * scale) / 2,
                width: size.width * scale, height: size.height * scale
            ))
        }
    }
    #endif
}

/// A share button. Chats get the name together with the link.
struct PlayerShareLink<Label: View>: View {
    let shared: PlayerShared
    let label: Label

    init(_ shared: PlayerShared, @ViewBuilder label: () -> Label) {
        self.shared = shared
        self.label = label()
    }

    var body: some View {
        ShareLink(
            item: shared.link,
            subject: Text(verbatim: shared.name),
            message: Text(verbatim: shared.name),
            preview: SharePreview(shared.name, image: PlayerSharedCover(pictures: shared.pictures))
        ) { label }
    }
}

#if os(iOS)
/// The same for where the share sheet is opened by hand.
final class PlayerShareItem: NSObject, UIActivityItemSource {
    private let shared: PlayerShared

    init(_ shared: PlayerShared) { self.shared = shared }

    /// What to hand to the share sheet.
    static func items(_ shared: PlayerShared) -> [Any] { [PlayerShareItem(shared), shared.name] }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { shared.link }

    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { shared.link }

    func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { shared.name }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.originalURL = shared.link
        metadata.url = shared.link
        metadata.title = shared.name
        let cover = PlayerSharedCover(pictures: shared.pictures)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .jpeg) { done in
            Task {
                do { done(try await cover.jpeg(), nil) } catch { done(nil, error) }
            }
            return nil
        }
        metadata.imageProvider = provider
        return metadata
    }
}
#endif
#endif
