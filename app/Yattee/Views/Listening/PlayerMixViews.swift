//
//  PlayerMixViews.swift
//  Player
//
//  "Made for you" on Home, and the page of one mix.
//

import SwiftUI

/// The cover of a mix's first song with the name on it, and the next two behind.
struct PlayerMixCover: View {
    let mix: PlayerMix
    var side: CGFloat = 168

    var body: some View {
        let songs = Array(mix.videos.prefix(3))
        ZStack(alignment: .bottom) {
            ForEach(Array(songs.dropFirst().enumerated().reversed()), id: \.offset) { index, song in
                let size = side * (0.90 - 0.10 * CGFloat(index))
                PlayerArtwork(urls: song.thumbnailURLsByQuality, cornerRadius: side * 0.07)
                    .overlay(Color.black.opacity(0.25 + 0.2 * Double(index)), in: RoundedRectangle(cornerRadius: side * 0.07, style: .continuous))
                    .frame(width: size, height: size)
                    .offset(y: -side * 0.15 * CGFloat(index + 1))
                    .accessibilityHidden(true)
            }
            if let first = songs.first { front(first) }
        }
        .frame(width: side, height: side * 1.1, alignment: .bottom)
    }

    private func front(_ song: Video) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.085, style: .continuous)
        return PlayerSongLight(video: song) { palette in
            let dark = palette.main.color(luminance: 0.028 * palette.depth)
            PlayerArtwork(urls: song.thumbnailURLsByQuality, cornerRadius: 0)
                .overlay {
                    LinearGradient(
                        stops: [.init(color: dark.opacity(0), location: 0.25), .init(color: dark.opacity(0.94), location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) {
                    Text(mix.title)
                        .font(.system(size: side * 0.115, weight: .bold).width(.expanded))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.leading)
                        .padding(side * 0.08)
                }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .playerEdge(shape, strength: 0.6)
        .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
    }
}

/// The mixes in a row.
struct PlayerMixShelf: View {
    let mixes: [PlayerMix]
    let open: (PlayerMix) -> Void
    private let side: CGFloat = 168

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(mixes) { mix in
                    Button { open(mix) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            PlayerMixCover(mix: mix, side: side).zoomTransitionSource(id: mix.transitionID)
                            Text(mix.about)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(width: side, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlayerPressStyle(scale: 0.97))
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, PlayerLayout.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

extension PlayerMix {
    var transitionID: AnyHashable { AnyHashable("mix." + id) }
}

struct PlayerMixView: View {
    let mix: PlayerMix
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isSaved = false

    var body: some View {
        let songs = mix.videos
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    PlayerMixCover(mix: mix, side: 156)
                    VStack(alignment: .leading, spacing: 14) {
                        Button { play(songs, shuffled: false) } label: { Label("Play", icon: "play.fill") }
                            .buttonStyle(PlayerPillStyle(isProminent: true))
                        HStack(spacing: 12) {
                            Button { play(songs, shuffled: true) } label: { Label("Shuffle", icon: "shuffle").labelStyle(.iconOnly) }
                                .buttonStyle(PlayerRoundStyle())
                            Button(action: save) { Label("Save as Playlist", icon: isSaved ? "checkmark" : "plus").labelStyle(.iconOnly) }
                                .buttonStyle(PlayerRoundStyle())
                                .disabled(isSaved)
                        }
                    }
                }
                .padding(.horizontal, PlayerLayout.margin)
                .padding(.top, 8)
                .padding(.bottom, 18)
                PlayerSongRows(songs: songs, label: mix.title)
            }
            .padding(.bottom, 24)
        }
        .background { PlayerPageBackground() }
        .navigationTitle(mix.title)
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationSubtitleIfAvailable(mix.about)
        .task { await LocalYouTubeKit.prepare(Array(songs.prefix(2)), using: appEnvironment) }
    }

    private func play(_ songs: [Video], shuffled: Bool) { appEnvironment?.play(songs, from: mix.title, shuffled: shuffled) }

    /// Tomorrow the mix is another one. As a playlist it stays.
    private func save() {
        guard let appEnvironment, !isSaved else { return }
        appEnvironment.dataManager.savePlaylist(named: mix.title + ", " + Date().formatted(.dateTime.day().month()), songs: mix.videos)
        isSaved = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        appEnvironment.toastManager.showSuccess(String(localized: "Saved to Playlists"))
    }
}
