//
//  PlayerSongRows.swift
//  Player
//
//  Songs in rows or as covers, the same on every page that lists some: a tap
//  plays, a long press offers more, and so does a swipe over a row.
//

import SwiftUI

struct PlayerSongRows: View {
    let songs: [Video]
    /// What the queue says it plays from.
    let label: String
    var source: QueueSource = .manual
    var context: VideoContextMenuContext = .default
    var isNumbered = false
    /// Covers side by side instead of rows.
    var asCovers = false
    /// How a row is taken off this list, if it can be.
    var removeTitle = String(localized: "playlist.removeVideo")
    var remove: ((Int) -> Void)?
    /// For a list that goes on: its end is near.
    var reachesEnd: (() -> Void)?
    /// Everything that plays from here, when that can be more than what shows.
    var wholeList: (() -> [Video])?

    /// A list can hold a song twice.
    private struct Row: Identifiable {
        let id: String
        let index: Int
        let song: Video
    }

    private var rows: [Row] {
        var seen: [String: Int] = [:]
        return songs.enumerated().map { index, song in
            let count = seen[song.id.id, default: 0]
            seen[song.id.id] = count + 1
            return Row(id: count == 0 ? song.id.id : "\(song.id.id)#\(count)", index: index, song: song)
        }
    }

    var body: some View {
        if asCovers {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)], spacing: 24) {
                ForEach(rows) { row in
                    playable(PlayerSongCover(song: row.song), row).onAppear { appears(row) }
                }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.vertical, 8)
        } else {
            LazyVStack(spacing: 0) {
                if songs.count > 2 { PlayerSwipeTip() }
                ForEach(rows) { row in
                    playable(VideoRowView(video: row.song, index: isNumbered ? row.index + 1 : nil), row)
                        .padding(.horizontal, PlayerLayout.margin)
                        .padding(.vertical, 7)
                        .videoSwipeActions(video: row.song, fixedActions: swipes(row.index))
                        .onAppear { appears(row) }
                }
            }
        }
    }

    private func playable(_ song: some View, _ row: Row) -> some View {
        song.tappableVideo(
            row.song, customActions: menu(row.index), context: context, queueSource: source, sourceLabel: label,
            videoList: songs, videoIndex: row.index, wholeList: wholeList,
            favoritePlacement: asCovers || context == .bookmarks ? .hidden : .row
        )
    }

    private func appears(_ row: Row) {
        if let reachesEnd, row.index == max(0, songs.count - 4) || row.index == songs.count - 1 { reachesEnd() }
    }

    private func menu(_ index: Int) -> [VideoContextAction] {
        guard let remove else { return [] }
        return [VideoContextAction(removeTitle, systemImage: "trash", role: .destructive) { remove(index) }]
    }

    private func swipes(_ index: Int) -> [SwipeAction] {
        guard let remove else { return [] }
        return [SwipeAction(symbolImage: "trash.fill", tint: .white, background: .red, name: removeTitle) { reset in
            remove(index)
            reset()
        }]
    }
}

/// A cover casting its own color, with the names under it. As wide as its place.
struct PlayerSongCover: View {
    let song: Video
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlayerSongLight(video: song) { palette in
                PlayerSongArt(video: song, cornerRadius: 14)
                    .shadow(color: palette.main.color(luminance: 0.17 * palette.depth).opacity(0.75), radius: 13, y: 9)
            }
            .zoomTransitionSource(id: song.id)
            PlayerName(song.songTitle(using: appEnvironment?.deArrowBrandingProvider))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.top, 10)
            PlayerName(song.songArtist)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// How songs are put in order.
enum PlayerSongOrder: String, CaseIterable {
    case newest, title, artist

    var name: LocalizedStringKey {
        switch self {
        case .newest: "Last added"
        case .title: "Title"
        case .artist: "Artist"
        }
    }

    /// - Parameter songs: The last added first.
    func sorted(_ songs: [Video]) -> [Video] {
        guard self != .newest else { return songs }
        return songs.map { song -> (song: Video, key: String) in
            let title = PlayerSongText.title(song.title, channel: song.author.name), artist = song.songArtist
            return (song, self == .title ? title + " " + artist : artist + " " + title)
        }
        .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        .map(\.song)
    }
}

/// Rows or covers, and the order where there is a choice.
struct PlayerListMenu: View {
    @Binding var asCovers: Bool
    var order: Binding<PlayerSongOrder>?

    var body: some View {
        Menu {
            Picker("Layout", selection: $asCovers) {
                Label("List", icon: "list.bullet").tag(false)
                Label("Covers", icon: "square.grid.2x2").tag(true)
            }
            if let order {
                Picker("Sort by", selection: order) {
                    ForEach(PlayerSongOrder.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
        } label: {
            Label("View Options", icon: "slider.horizontal.3")
        }
        .tint(.primary)
    }
}
