//
//  PlayerMusicTiles.swift
//  Player
//
//  Artists and albums in lists, rows and grids.
//

#if os(iOS)
import NukeUI
import SwiftUI

struct PlayerArtistPicture: View {
    let pictures: [PlayerMusicPicture]
    let side: CGFloat

    var body: some View {
        Color.primary.opacity(0.08)
            .overlay {
                FallbackLazyImage(urls: urls) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.fill").font(.system(size: side * 0.38)).foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .playerEdge(Circle(), strength: 0.6)
            .accessibilityHidden(true)
    }

    private var urls: [URL] {
        guard let picture = pictures.max(by: { $0.width < $1.width }) else { return [] }
        return [picture.sized(side > 80 ? 544 : 226), picture.url].compactMap { $0 }
    }
}

struct PlayerArtistRow: View {
    let artist: PlayerMusicArtist

    var body: some View {
        HStack(spacing: 14) {
            PlayerArtistPicture(pictures: artist.pictures, side: 60)
            VStack(alignment: .leading, spacing: 3) {
                PlayerName(artist.name).font(.callout.weight(.medium)).lineLimit(1)
                Text(artist.detail.isEmpty ? "Artist" : artist.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("artist.row")
    }
}

/// The artist that was searched for, above the songs.
struct PlayerArtistCard: View {
    let artist: PlayerMusicArtist

    var body: some View {
        HStack(spacing: 16) {
            PlayerArtistPicture(pictures: artist.pictures, side: 72)
            VStack(alignment: .leading, spacing: 4) {
                PlayerName(artist.name).font(.playerDisplay(.title3)).lineLimit(1).minimumScaleFactor(0.7)
                Text(artist.detail.isEmpty ? "Artist" : "Artist · " + artist.detail)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color.playerCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .playerEdge(RoundedRectangle(cornerRadius: 20, style: .continuous), strength: 0.5)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search.topArtist")
    }
}

struct PlayerAlbumTile: View {
    let album: PlayerMusicAlbum
    /// On the artist's own page the name would say nothing new.
    var showsArtist = true

    @MainActor static var columns: [GridItem] { [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PlayerArtwork(urls: album.coverURLs, cornerRadius: 12)
                .aspectRatio(1, contentMode: .fit)
                .zoomTransitionSource(id: AnyHashable("album-" + album.id))
                .playerEdge(RoundedRectangle(cornerRadius: 12, style: .continuous), strength: 0.4)
                .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
            VStack(alignment: .leading, spacing: 2) {
                PlayerName(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                PlayerName(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("album.tile")
    }

    private var detail: String {
        let kind = album.kind == "Album" ? "" : album.kind
        let parts = showsArtist ? [album.artist, kind.isEmpty ? album.year : kind] : [kind, album.year]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension PlayerMusicAlbum {
    /// The sharpest first.
    var coverURLs: [URL] { PlayerMusicPicture.covers(pictures).sorted { $0.quality > $1.quality }.map(\.url) }
}
#endif
