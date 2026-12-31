//
//  PlayerRecapViews.swift
//  Player
//
//  The monthly recap: a card on Home, its page, and the picture that is shared.
//

import Nuke
import SwiftUI

/// On Home, lit by the song that was played most.
struct PlayerRecapCard: View {
    let recap: PlayerRecap
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button(action: open) {
            PlayerSongLight(video: recap.songs[0].song.video) { palette in
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recap.title).font(.playerDisplay(.headline))
                        Text("\(recap.minutes.formatted()) minutes, \(recap.songs.count) songs").font(.subheadline).opacity(0.78)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize {
                        PlayerCoverStack(videos: recap.songs.prefix(3).map(\.song.video)).frame(width: 104, height: 66)
                    }
                }
                .foregroundStyle(.white)
                .padding(.vertical, 16)
                .padding(.horizontal, 18)
                .background(LinearGradient(
                    colors: [palette.main.color(luminance: 0.105 * palette.depth), palette.side.color(luminance: 0.04 * palette.depth)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            }
            .clipShape(shape)
            .playerEdge(shape, strength: 0.7)
            .contentShape(shape)
        }
        .buttonStyle(PlayerPressStyle(scale: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .padding(.horizontal, PlayerLayout.margin)
    }
}

struct PlayerRecapView: View {
    let month: Date
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var chosen: Date?
    @State private var months: [Date] = []
    @State private var recap: PlayerRecap?
    @State private var isRead = false
    @State private var poster: UIImage?

    var body: some View {
        ScrollView {
            if let recap {
                VStack(alignment: .leading, spacing: 0) {
                    hero(recap)
                    songs(recap)
                    artists(recap)
                    facts(recap)
                }
                .padding(.bottom, 24)
                .id(recap.month)
                .transition(.opacity)
            }
        }
        .overlay {
            if isRead, recap == nil {
                ContentUnavailableView("Not enough music yet", icon: "music.note", description: Text("Play a few songs and come back."))
            }
        }
        .background { PlayerPageBackground() }
        .navigationTitle(recap?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if months.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Month", selection: Binding { chosen ?? month } set: { chosen = $0 }) {
                            ForEach(months, id: \.self) { Text($0.formatted(.dateTime.month(.wide).year())).tag($0) }
                        }
                    } label: { Label("Month", icon: "calendar") }
                    .tint(.primary)
                }
            }
            if let recap, let poster {
                ToolbarItem(placement: .primaryAction) {
                    let picture = Image(uiImage: poster)
                    ShareLink(item: picture, preview: SharePreview(recap.title, image: picture)) { Label("Share", icon: "square.and.arrow.up") }
                        .tint(.primary)
                }
            }
        }
        .task(id: chosen ?? month) {
            await PlayerPlayLog.shared.load()
            let found = await PlayerRecap.read(PlayerPlayLog.shared.plays, month: chosen ?? month)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { (recap, months, isRead, poster) = (found.recap, found.months, true, nil) }
            guard let recap = found.recap else { return }
            poster = await PlayerRecapPoster.picture(of: recap)
        }
    }

    // MARK: - The top of the page

    /// The cover of the month, melting into the page, with the minutes on it.
    private func hero(_ recap: PlayerRecap) -> some View {
        let top = recap.songs[0].song.video
        return PlayerSongLight(video: top) { palette in
            let dark = palette.main.color(luminance: 0.02 * palette.depth)
            Color.clear
                .aspectRatio(0.94, contentMode: .fit)
                .overlay { PlayerArtwork(urls: top.thumbnailURLsByQuality, cornerRadius: 0) }
                .overlay {
                    LinearGradient(
                        stops: [.init(color: dark.opacity(0.1), location: 0.2), .init(color: dark.opacity(0.92), location: 0.86), .init(color: dark, location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(recap.title).font(.playerDisplay(.title3))
                        Text(recap.minutes.formatted())
                            .font(.system(size: 78, weight: .heavy).width(.expanded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(recap.minutes == 1 ? "minute of music" : "minutes of music").font(.playerDisplay(.title3))
                        Text(summary(recap)).font(.subheadline).opacity(0.8).padding(.top, 8)
                    }
                    .foregroundStyle(.white)
                    .padding(22)
                    .accessibilityElement(children: .combine)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .playerEdge(RoundedRectangle(cornerRadius: 28, style: .continuous), strength: 0.8)
        .shadow(color: .black.opacity(0.3), radius: 20, y: 12)
        .frame(maxWidth: 560)
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 8)
        .environment(\.colorScheme, .dark)
    }

    /// "56 songs by 21 artists, on 18 days"
    private func summary(_ recap: PlayerRecap) -> String {
        let songs = recap.songs.count == 1 ? String(localized: "1 song") : String(localized: "\(recap.songs.count) songs")
        let artists = recap.artists.count == 1 ? String(localized: "1 artist") : String(localized: "\(recap.artists.count) artists")
        let days = recap.days == 1 ? String(localized: "1 day") : String(localized: "\(recap.days) days")
        return String(localized: "\(songs) by \(artists), on \(days)")
    }

    // MARK: - Songs and artists

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.playerDisplay(.headline))
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.top, 34)
            .padding(.bottom, 10)
    }

    @ViewBuilder
    private func songs(_ recap: PlayerRecap) -> some View {
        let top = Array(recap.songs.prefix(10)), videos = top.map(\.song.video)
        title("Top songs")
        ForEach(Array(top.enumerated()), id: \.element.id) { index, song in
            HStack(spacing: 14) {
                Text("\(index + 1)")
                    .font(.playerDisplay(.headline))
                    .monospacedDigit()
                    .foregroundStyle(index == 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .frame(minWidth: 26)
                PlayerSongArt(video: videos[index]).frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    PlayerName(song.name).font(.body.weight(.medium)).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    PlayerName(song.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    if typeSize.isAccessibilitySize { count(song.plays) }
                }
                Spacer(minLength: 8)
                if !typeSize.isAccessibilitySize { count(song.plays) }
            }
            .padding(.horizontal, PlayerLayout.margin)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .tappableVideo(videos[index], queueSource: .manual, sourceLabel: recap.title, videoList: videos, videoIndex: index)
            .videoSwipeActions(video: videos[index])
        }
    }

    private func count(_ plays: Int) -> some View {
        Text(plays == 1 ? "1 play" : "\(plays) plays").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
    }

    @ViewBuilder
    private func artists(_ recap: PlayerRecap) -> some View {
        if !recap.artists.isEmpty {
            title("Top artists")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(recap.artists.prefix(10)) { artist in
                        Button {
                            appEnvironment?.navigationCoordinator.navigate(to: .music(.artist(PlayerMusicArtist(id: "", name: artist.name))))
                        } label: {
                            VStack(spacing: 2) {
                                PlayerArtwork(urls: artist.song.video.thumbnailURLsByQuality, cornerRadius: 55)
                                    .frame(width: 110, height: 110)
                                    .playerEdge(Circle(), strength: 0.6)
                                    .padding(.bottom, 8)
                                PlayerName(artist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(artist.minutes == 1 ? "1 minute" : "\(artist.minutes) minutes").font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(width: 118)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PlayerPressStyle(scale: 0.96))
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                    }
                }
            }
            .contentMargins(.horizontal, PlayerLayout.margin, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    // MARK: - More about the month

    @ViewBuilder
    private func facts(_ recap: PlayerRecap) -> some View {
        title("More about it")
        VStack(alignment: .leading, spacing: 16) {
            if let found = recap.discoveries, found > 0 {
                fact("sparkles", found == 1 ? "One song you hadn’t played before" : "\(found) songs you hadn’t played before")
            }
            if let hour = recap.hour, let time = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: recap.month) {
                fact("clock", "Most music around \(time.formatted(date: .omitted, time: .shortened))")
            }
            if let day = recap.bestDay {
                fact("calendar", "\(day.formatted(.dateTime.day().month(.wide))) was the biggest day, with \(recap.bestDayMinutes) minutes")
            }
            if let began = PlayerPlayLog.shared.began, Calendar.current.isDate(began, equalTo: recap.month, toGranularity: .month) || began > recap.month {
                Text("Player counts every play since \(began.formatted(date: .long, time: .omitted)). From before that it only knows when you last played a song.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 4)
    }

    private func fact(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(icon: icon).font(.title3).foregroundStyle(.secondary).frame(width: 28).accessibilityHidden(true)
            Text(text).font(.body)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - The picture

/// What is shared: a card with the month's cover, minutes and songs.
private struct PlayerRecapPoster: View {
    let recap: PlayerRecap
    let cover: UIImage?
    let palette: PlayerPalette

    static let size = CGSize(width: 360, height: 450)

    @MainActor static func picture(of recap: PlayerRecap) async -> UIImage? {
        let song = recap.songs[0].song.video
        var cover: UIImage?
        for url in PlayerCoverURLs.fitting(360, song.thumbnailURLsByQuality) {
            cover = try? await ImagePipeline.shared.image(for: ImageRequest(url: url))
            if cover != nil { break }
        }
        let palette = await PlayerAmbience.shared.palette(for: song) ?? .idle
        guard !Task.isCancelled else { return nil }
        let renderer = ImageRenderer(content: PlayerRecapPoster(recap: recap, cover: cover, palette: palette).environment(\.colorScheme, .dark))
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }

    var body: some View {
        let dark = palette.main.color(luminance: 0.02 * palette.depth)
        ZStack(alignment: .bottomLeading) {
            dark
            if let cover {
                Image(uiImage: cover).resizable().scaledToFill()
                    .scaleEffect(PlayerArtwork.isLetterboxed(cover.size) ? 4 / 3 : 1)
                    .frame(width: Self.size.width, height: Self.size.width)
                    .clipped()
                    .frame(height: Self.size.height, alignment: .top)
            }
            LinearGradient(
                stops: [.init(color: dark.opacity(0.15), location: 0), .init(color: dark.opacity(0.88), location: 0.55), .init(color: dark, location: 0.8)],
                startPoint: .top, endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 0) {
                Text(recap.month.formatted(.dateTime.month(.wide).year())).font(.system(size: 17, weight: .bold).width(.expanded))
                Text(recap.minutes.formatted()).font(.system(size: 66, weight: .heavy).width(.expanded)).lineLimit(1).minimumScaleFactor(0.5)
                Text(recap.minutes == 1 ? "minute of music" : "minutes of music").font(.system(size: 17, weight: .bold).width(.expanded)).padding(.bottom, 16)
                ForEach(Array(recap.songs.prefix(4).enumerated()), id: \.element.id) { index, song in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)").font(.system(size: 14, weight: .bold).width(.expanded)).opacity(0.65).frame(width: 14)
                        Text(song.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        Text(song.detail).font(.system(size: 13)).opacity(0.7).lineLimit(1).layoutPriority(-1)
                    }
                    .padding(.vertical, 2.5)
                }
                HStack(spacing: 8) {
                    PlayerMark(isPlaying: false, height: 14)
                    Text("Player").font(.system(size: 13, weight: .bold).width(.expanded))
                }
                .padding(.top, 14)
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}
