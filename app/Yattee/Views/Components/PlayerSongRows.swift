//
//  PlayerSongRows.swift
//  Player
//
//  Songs in rows, the same on every page that lists some: a tap plays, a swipe
//  or a long press offers more.
//

import SwiftUI

struct PlayerSongRows: View {
    let songs: [Video]
    /// What the queue says it plays from.
    let label: String
    var source: QueueSource = .manual
    var context: VideoContextMenuContext = .default
    var isNumbered = false
    /// How a row is taken off this list, if it can be.
    var removeTitle = String(localized: "playlist.removeVideo")
    var remove: ((Int) -> Void)?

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
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in
                VideoListRow(isLast: row.index == songs.count - 1, rowStyle: .regular, listStyle: .plain) {
                    VideoRowView(video: row.song, style: .regular, index: isNumbered ? row.index + 1 : nil)
                        .tappableVideo(
                            row.song, customActions: menu(row.index), context: context, queueSource: source, sourceLabel: label,
                            videoList: songs, videoIndex: row.index, favoritePlacement: context == .bookmarks ? .hidden : .row
                        )
                }
                .videoSwipeActions(video: row.song, fixedActions: swipes(row.index))
            }
        }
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

/// Play and shuffle, as wide as the page.
struct PlayerListButtons: View {
    let play: (_ shuffled: Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { play(false) } label: { Label("Play all", systemImage: "play.fill") }
                .buttonStyle(PlayerPillStyle(isProminent: true))
            Button { play(true) } label: { Label("Shuffle", systemImage: "shuffle") }
                .buttonStyle(PlayerPillStyle())
        }
    }
}
