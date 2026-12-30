//
//  PlayerWidgets.swift
//  PlayerWidgets
//
//  Widgets for the Home Screen and the Lock Screen: the song, and what was
//  played before.
//

import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct PlayerWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        RecentlyPlayedWidget()
        LockScreenWidget()
    }
}

// MARK: - What they show

struct ShelfEntry: TimelineEntry {
    let date: Date
    let shelf: PlayerWidgetShelf
}

/// The app reloads the widgets whenever something changes, so there is one entry.
struct ShelfProvider: TimelineProvider {
    /// For the gallery, before anything was played.
    static let sample: PlayerWidgetShelf = {
        let tones: [[Double]] = [
            [0.42, 0.13, 0.10], [0.10, 0.34, 0.24], [0.30, 0.12, 0.42], [0.44, 0.30, 0.08],
            [0.08, 0.28, 0.42], [0.42, 0.10, 0.26], [0.18, 0.20, 0.26], [0.12, 0.12, 0.40]
        ]
        var shelf = PlayerWidgetShelf()
        shelf.isPlaying = true
        shelf.song = PlayerWidgetSong(id: "", title: String(localized: "Your song"), artist: String(localized: "Its artist"), tone: [0.10, 0.13, 0.42])
        for (index, tone) in tones.enumerated() {
            shelf.recent.append(PlayerWidgetSong(id: "\(index)", title: String(localized: "Song"), artist: String(localized: "Artist"), tone: tone))
        }
        return shelf
    }()

    func placeholder(in context: Context) -> ShelfEntry { ShelfEntry(date: .now, shelf: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (ShelfEntry) -> Void) {
        let isPreview = context.isPreview
        Task {
            let shelf = await PlayerWidgetPlace.read() ?? PlayerWidgetShelf()
            completion(ShelfEntry(date: .now, shelf: isPreview && shelf.song == nil ? Self.sample : shelf))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShelfEntry>) -> Void) {
        Task {
            let entry = ShelfEntry(date: .now, shelf: await PlayerWidgetPlace.read() ?? PlayerWidgetShelf())
            completion(Timeline(entries: [entry], policy: .never))
        }
    }
}

// MARK: - The widgets

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "player.now", provider: ShelfProvider()) { NowPlayingView(shelf: $0.shelf) }
            .configurationDisplayName("Now Playing")
            .description("The song with its cover. Play, pause and skip from here.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

struct RecentlyPlayedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "player.recent", provider: ShelfProvider()) { RecentlyPlayedView(shelf: $0.shelf) }
            .configurationDisplayName("Recently Played")
            .description("Tap a cover and the song plays.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "player.lock", provider: ShelfProvider()) { LockScreenView(shelf: $0.shelf) }
            .configurationDisplayName("Player")
            .description("The song, on the Lock Screen.")
            .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Now playing

struct NowPlayingView: View {
    let shelf: PlayerWidgetShelf
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if let song = shelf.song {
                if family == .systemSmall { small(song) } else { medium(song) }
            } else {
                EmptyShelf()
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { backdrop }
    }

    @ViewBuilder
    private var backdrop: some View {
        let tone = shelf.song?.color ?? Color(red: 0.07, green: 0.08, blue: 0.14)
        if family == .systemSmall, let song = shelf.song {
            SongCover(song: song)
                .overlay {
                    LinearGradient(
                        stops: [.init(color: tone.opacity(0.15), location: 0.2), .init(color: tone.opacity(0.96), location: 0.9)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
        } else {
            LinearGradient(colors: [tone.mix(with: .white, by: 0.12), tone], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func small(_ song: PlayerWidgetSong) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Tinted and clear widgets come without their backdrop
            if mode != .fullColor {
                SongCover(song: song).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                SongNames(song: song, size: 15)
                ToggleButton(isPlaying: shelf.isPlaying, side: 38)
            }
        }
        .padding(14)
    }

    private func medium(_ song: PlayerWidgetSong) -> some View {
        HStack(spacing: 16) {
            SongCover(song: song)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 0) {
                WidgetMark(height: 15)
                Spacer(minLength: 6)
                SongNames(song: song, size: 18)
                Spacer(minLength: 10)
                HStack(spacing: 10) {
                    ToggleButton(isPlaying: shelf.isPlaying, side: 44)
                    Button(intent: PlayerNextIntent()) {
                        Image("icon.next").font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
    }
}

struct ToggleButton: View {
    let isPlaying: Bool
    let side: CGFloat

    var body: some View {
        Button(intent: PlayerToggleIntent()) {
            Image(isPlaying ? "icon.pause" : "icon.play").font(.system(size: side * 0.44, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: side, height: side)
                .background(.white, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}

// MARK: - Recently played

struct RecentlyPlayedView: View {
    let shelf: PlayerWidgetShelf
    @Environment(\.widgetFamily) private var family

    private var songs: [PlayerWidgetSong] {
        ([shelf.song].compactMap { $0 } + shelf.recent).reduce(into: []) { list, song in
            if !list.contains(where: { $0.id == song.id }) { list.append(song) }
        }
    }

    var body: some View {
        let songs = songs
        Group {
            if songs.isEmpty {
                EmptyShelf()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Recently played").font(.system(size: 14, weight: .bold).width(.expanded)).lineLimit(1).allWidth()
                        WidgetMark(height: 14)
                    }
                    row(songs.prefix(4))
                    if family == .systemLarge {
                        row(songs.dropFirst(4).prefix(4))
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            let tone = songs.first?.color ?? Color(red: 0.07, green: 0.08, blue: 0.14)
            LinearGradient(colors: [tone.mix(with: .white, by: 0.1), tone], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func row(_ songs: ArraySlice<PlayerWidgetSong>) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(songs)) { song in
                Link(destination: song.link ?? URL(string: "player-music://")!) {
                    VStack(alignment: .leading, spacing: 5) {
                        SongCover(song: song)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        Text(song.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).allWidth()
                        if family == .systemLarge { Text(song.artist).font(.system(size: 10, weight: .medium)).opacity(0.7).lineLimit(1).allWidth() }
                    }
                }
                .accessibilityLabel("\(song.title), \(song.artist)")
            }
            // Fewer than four keep their size
            ForEach(0..<max(0, 4 - songs.count), id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
        }
    }
}

// MARK: - Lock Screen

struct LockScreenView: View {
    let shelf: PlayerWidgetShelf
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(shelf.song.map { "\($0.title) – \($0.artist)" } ?? String(localized: "Player"), systemImage: "music.note")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    WidgetMark(height: 26, dot: .primary)
                }
                .accessibilityLabel("Open Player")
            default:
                HStack(spacing: 10) {
                    WidgetMark(height: 28, dot: .primary).widgetAccentable()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shelf.song?.title ?? String(localized: "Player")).font(.headline).lineLimit(1).allWidth()
                        Text(shelf.song?.artist ?? String(localized: "Play something")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).allWidth()
                    }
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
}

// MARK: - Parts

private extension View {
    /// The Home Screen measures names a hair wider than here, and would cut one short that just fits.
    func allWidth() -> some View { minimumScaleFactor(0.9).frame(maxWidth: .infinity, alignment: .leading) }
}

private struct EmptyShelf: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetMark(height: 30)
            Spacer(minLength: 0)
            Text("Play something").font(.system(size: 16, weight: .bold).width(.expanded)).allWidth()
            Text("Your songs show up here.").font(.system(size: 12, weight: .medium)).opacity(0.75).allWidth()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
    }
}

private struct SongNames: View {
    let song: PlayerWidgetSong
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(song.title).font(.system(size: size, weight: .bold)).lineLimit(2).allWidth()
            Text(song.artist).font(.system(size: size * 0.8, weight: .medium)).opacity(0.78).lineLimit(1).allWidth()
        }
        .multilineTextAlignment(.leading)
    }
}

private struct SongCover: View {
    let song: PlayerWidgetSong

    var body: some View {
        if let cover = song.cover, let picture = UIImage(data: cover) {
            Image(uiImage: picture).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
        } else {
            LinearGradient(colors: [song.color.mix(with: .white, by: 0.35), song.color], startPoint: .top, endPoint: .bottom)
                .overlay { Image("icon.song").font(.title2).foregroundStyle(.white.opacity(0.55)) }
        }
    }
}

/// The mark from the app's icon: four bars of a sound wave, and the dot on one of them.
private struct WidgetMark: View {
    var height: CGFloat
    var dot = Color(red: 1, green: 0.66, blue: 0.2)
    private static let bars: [(top: CGFloat, length: CGFloat)] = [(0.23, 0.50), (0.38, 0.62), (0, 0.96), (0.26, 0.44)]

    var body: some View {
        HStack(alignment: .top, spacing: height * 0.105) {
            ForEach(0..<4, id: \.self) { index in
                let bar = Self.bars[index]
                ZStack(alignment: .top) {
                    Capsule().frame(width: height * 0.2, height: height * bar.length).offset(y: height * bar.top)
                    if index == 1 { Circle().fill(dot).frame(width: height * 0.22, height: height * 0.22).offset(y: height * 0.04) }
                }
                .frame(width: height * 0.2, height: height, alignment: .top)
            }
        }
        .accessibilityHidden(true)
    }
}

private extension PlayerWidgetSong {
    var color: Color { tone.count == 3 ? Color(red: tone[0], green: tone[1], blue: tone[2]) : .black }
}
