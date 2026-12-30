//
//  PlayerAmbience.swift
//  Player
//
//  The artwork lights the app: colors taken from the song's picture.
//  Presentation only.
//

import SwiftUI
import CoreGraphics
import Nuke
import NukeUI
import UIKit

// MARK: - Palette

/// Two colors from a piece of artwork, used at fixed brightness levels so that
/// text always reads on top of them, whatever the picture looks like.
struct PlayerPalette: Equatable, Sendable {
    struct RGB: Equatable, Sendable {
        var r: Double
        var g: Double
        var b: Double

        private static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        private static func encoded(_ v: Double) -> Double {
            let c = min(1, max(0, v))
            return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        }

        /// The same hue at a chosen relative luminance. Where a hue can't get
        /// that bright, as with blue and red, it turns pastel instead of glaring.
        /// - Parameter gray: How much gray to mix in, which calms very pure colors.
        private func levels(luminance target: Double, gray: Double) -> (Double, Double, Double) {
            let lr = Self.linear(r), lg = Self.linear(g), lb = Self.linear(b)
            let own = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
            guard own > 0.0005 else { return (Self.encoded(target), Self.encoded(target), Self.encoded(target)) }
            func level(_ v: Double) -> Double { v * target / own * (1 - gray) + target * gray }
            var c = (level(lr), level(lg), level(lb))
            let high = max(c.0, c.1, c.2)
            if high > 1 {
                let mix = (high - 1) / (high - target)
                c = (c.0 + (target - c.0) * mix, c.1 + (target - c.1) * mix, c.2 + (target - c.2) * mix)
            }
            return (Self.encoded(c.0), Self.encoded(c.1), Self.encoded(c.2))
        }

        func color(luminance: Double, gray: Double = 0.1) -> Color {
            let c = levels(luminance: luminance, gray: gray)
            return Color(.sRGB, red: c.0, green: c.1, blue: c.2)
        }

        func uiColor(luminance: Double, gray: Double = 0.1) -> UIColor {
            let c = levels(luminance: luminance, gray: gray)
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        }

        /// Whether this is a gray rather than a color.
        var isNeutral: Bool { max(r, g, b) - min(r, g, b) < 0.05 }
    }

    /// The strongest color in the picture.
    var main: RGB
    /// The next one that is clearly different, or a close neighbor.
    var side: RGB

    /// The dot of the Player mark.
    static let warm = RGB(r: 1, g: 168 / 255, b: 65 / 255)

    /// Used before any song has played.
    static let idle = PlayerPalette(main: RGB(r: 0.20, g: 0.26, b: 0.52), side: RGB(r: 0.30, g: 0.32, b: 0.40))
}

enum PlayerPaletteReader {
    /// Reads the two main colors of the picture's center square.
    nonisolated static func palette(from image: CGImage) -> PlayerPalette? {
        let side = 36
        let width = CGFloat(image.width), height = CGFloat(image.height)
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        // Fill the square with the center of the picture, past any black bars.
        let visible = PlayerArtwork.isLetterboxed(CGSize(width: width, height: height)) ? height * 0.75 : height
        let scale = CGFloat(side) / min(width, visible)
        let size = CGSize(width: width * scale, height: height * scale)
        let frame = CGRect(
            x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2,
            width: size.width, height: size.height
        )
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: frame)
            return true
        }
        guard drawn else { return nil }

        struct Bin { var weight = 0.0, r = 0.0, g = 0.0, b = 0.0 }
        let binCount = 18
        var bins = [Bin](repeating: Bin(), count: binCount)
        var gray = Bin()
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            let chroma = high - low
            gray.weight += 1
            gray.r += r; gray.g += g; gray.b += b
            guard chroma > 0.08, high > 0.12 else { continue }
            var hue: Double
            if high == r { hue = (g - b) / chroma } else if high == g { hue = 2 + (b - r) / chroma } else { hue = 4 + (r - g) / chroma }
            hue = (hue < 0 ? hue + 6 : hue) / 6
            let index = min(binCount - 1, Int(hue * Double(binCount)))
            // Vivid and bright areas are what the eye remembers.
            let weight = pow(chroma, 1.8) * (0.4 + 0.6 * high)
            bins[index].weight += weight
            bins[index].r += r * weight
            bins[index].g += g * weight
            bins[index].b += b * weight
        }

        func rgb(_ bin: Bin) -> PlayerPalette.RGB {
            PlayerPalette.RGB(r: bin.r / bin.weight, g: bin.g / bin.weight, b: bin.b / bin.weight)
        }
        let total = bins.reduce(0) { $0 + $1.weight }
        guard gray.weight > 0 else { return nil }
        // Nearly colorless pictures stay neutral.
        let colorfulness = total / gray.weight
        guard colorfulness > 0.008,
              let top = bins.indices.max(by: { bins[$0].weight < bins[$1].weight }) else {
            let tone = rgb(gray)
            return PlayerPalette(main: tone, side: tone)
        }
        let second = bins.indices
            .filter { index in
                let distance = abs(index - top)
                return min(distance, binCount - distance) >= 3 && bins[index].weight > bins[top].weight * 0.18
            }
            .max(by: { bins[$0].weight < bins[$1].weight })
        let amount = min(1, colorfulness / 0.05)
        let main = enriched(rgb(bins[top]), by: amount)
        return PlayerPalette(main: main, side: second.map { enriched(rgb(bins[$0]), by: amount) } ?? main)
    }

    /// Puts back the richness that averaging takes out, and leans yellow
    /// toward orange, because yellow turns olive when it is darkened.
    nonisolated private static func enriched(_ color: PlayerPalette.RGB, by amount: Double) -> PlayerPalette.RGB {
        let high = max(color.r, color.g, color.b), low = min(color.r, color.g, color.b)
        let chroma = high - low
        guard chroma > 0.001 else { return color }
        var hue: Double
        if high == color.r {
            hue = (color.g - color.b) / chroma
        } else if high == color.g {
            hue = 2 + (color.b - color.r) / chroma
        } else {
            hue = 4 + (color.r - color.g) / chroma
        }
        hue = (hue < 0 ? hue + 6 : hue) * 60
        if hue > 34, hue <= 60 { hue = 34 + (hue - 34) * 0.3 } else if hue > 60, hue < 80 { hue = 41.8 + (hue - 60) * 1.91 }

        var saturation = chroma / high
        saturation += max(0, min(1, 0.35 + 0.75 * saturation) - saturation) * amount

        // Back to RGB at the same brightness.
        func channel(_ offset: Double) -> Double {
            let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
            return high * (1 - saturation * max(0, min(k, 4 - k, 1)))
        }
        return PlayerPalette.RGB(r: channel(5), g: channel(3), b: channel(1))
    }
}

// MARK: - Store

/// The palette of the song in focus, shared by every screen.
@MainActor @Observable
final class PlayerAmbience {
    static let shared = PlayerAmbience()

    private var current = PlayerPalette.idle
    /// Counts announcements, so that every view that shows a color hears them.
    private var echo = 0
    @ObservationIgnored private var echoes: Task<Void, Never>?
    @ObservationIgnored private var videoID: String?
    @ObservationIgnored private var cache: [String: PlayerPalette] = [:]
    private static let key = "player.lastColors"

    /// Opens in the colors it closed with. Only the colors are kept, not the song.
    private init() {
        guard let saved = UserDefaults.standard.array(forKey: Self.key) as? [Double], saved.count == 6 else { return }
        current = PlayerPalette(main: .init(r: saved[0], g: saved[1], b: saved[2]), side: .init(r: saved[3], g: saved[4], b: saved[5]))
    }

    var palette: PlayerPalette {
        _ = echo
        return current
    }

    /// Changes color in one step. The backgrounds do the fading themselves
    /// (PlayerBeamsView). A window that is just opening can miss an animated
    /// change and keep the last song's color, so this is also said again.
    private func show(_ next: PlayerPalette) {
        current = next
        echoes?.cancel()
        echoes = Task { @MainActor [weak self] in
            for pause in [0.4, 1.0] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let self else { return }
                self.echo += 1
            }
        }
    }

    /// The song's color for tabs, checkmarks, links and switches. Black-and-white
    /// covers leave it to the warm dot of the Player mark.
    var tint: Color {
        let main = palette.main.isNeutral ? PlayerPalette.warm : palette.main
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? main.uiColor(luminance: 0.46, gray: 0.2) : main.uiColor(luminance: 0.13)
        })
    }

    /// The flat color of a page that has no room for light.
    var page: Color {
        let main = palette.main, depth = palette.depth
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? main.uiColor(luminance: 0.014 * depth) : main.uiColor(luminance: 0.90)
        })
    }

    func follow(_ video: Video?) async {
        guard let video else { return }
        let id = video.id.videoID
        guard id != videoID, let found = await palette(for: video), !Task.isCancelled else { return }
        videoID = id
        guard found != current else { return }
        show(found)
        UserDefaults.standard.set([found.main.r, found.main.g, found.main.b, found.side.r, found.side.g, found.side.b], forKey: Self.key)
    }

    /// The colors of a song that has been read before.
    func knownPalette(for video: Video) -> PlayerPalette? { cache[video.id.videoID] }

    /// Loads the large cover and the colors of a song that plays next.
    func prepare(_ video: Video) async {
        _ = await palette(for: video)
        for url in video.thumbnailURLsByQuality {
            if Task.isCancelled { return }
            if (try? await ImagePipeline.shared.image(for: ImageRequest(url: url))) != nil { return }
        }
    }

    /// The colors of any song's cover.
    func palette(for video: Video) async -> PlayerPalette? {
        await palette(of: video.thumbnailURLsByQuality, id: video.id.videoID)
    }

    /// The colors of an album's cover or an artist's picture.
    func palette(of pictures: [URL], id: String) async -> PlayerPalette? {
        if let known = cache[id] { return known }
        // The picture that rows show is enough for color, and is usually here already.
        for url in PlayerCoverURLs.fitting(50, pictures) {
            guard let image = try? await ImagePipeline.shared.image(for: ImageRequest(url: url)).cgImage else {
                if Task.isCancelled { return nil }
                continue
            }
            let found = await Task.detached(priority: .utility) { PlayerPaletteReader.palette(from: image) }.value
            if let found {
                if cache.count > 300 { cache.removeAll() }
                cache[id] = found
            }
            return found
        }
        return nil
    }
}

/// Gives its content the colors of one song's own cover.
struct PlayerSongLight<Content: View>: View {
    let video: Video
    @ViewBuilder let content: (PlayerPalette) -> Content
    @State private var found: PlayerPalette?

    var body: some View {
        content(found ?? PlayerAmbience.shared.knownPalette(for: video) ?? .idle)
            .animation(.easeOut(duration: 0.3), value: found)
            .task(id: video.id) { found = await PlayerAmbience.shared.palette(for: video) }
    }
}

extension View {
    /// Keeps the app's light and tint on the current song, or on the last one played.
    func playerAmbience(_ environment: AppEnvironment) -> some View {
        modifier(PlayerAmbienceFollower(environment: environment))
    }
}

private struct PlayerAmbienceFollower: ViewModifier {
    let environment: AppEnvironment

    func body(content: Content) -> some View {
        let current = environment.playerService.state.currentVideo
        let tint = environment.settingsManager.resolvedAccentColor
        content
            .tint(tint)
            // Checkmarks and other marks that ask for the app's accent color.
            .accentColor(tint)
            // What the system draws itself, such as alerts and the text cursor.
            .onChange(of: PlayerAmbience.shared.palette, initial: true) { Self.tintWindows(tint) }
            .onChange(of: environment.settingsManager.accentColor) { Self.tintWindows(tint) }
            .task(id: current?.id.videoID) {
                await PlayerAmbience.shared.follow(
                    current ?? environment.dataManager.watchHistory(limit: 1).first?.toVideo()
                )
            }
    }

    private static func tintWindows(_ tint: Color) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { $0.tintColor = UIColor(tint) }
        }
    }
}

// MARK: - Artwork

extension LazyImageState {
    /// Whether the loaded picture has black bars built in.
    @MainActor var isLetterboxed: Bool {
        PlayerArtwork.isLetterboxed(imageContainer?.image.size ?? .zero)
    }
}

/// Artwork cropped to fill its frame. YouTube stills are 16:9, or 4:3 with
/// black bars built in; the bars are always cropped away.
struct PlayerArtwork: View {
    let urls: [URL]
    var cornerRadius: CGFloat = 8
    /// For the song that plays: its large picture is loaded already.
    var usesLargePicture = false

    nonisolated static func isLetterboxed(_ size: CGSize) -> Bool {
        guard size.height > 0 else { return false }
        let ratio = size.width / size.height
        return ratio > 1.3 && ratio < 1.37
    }

    var body: some View {
        Color.primary.opacity(0.07)
            .overlay {
                GeometryReader { geometry in
                    FallbackLazyImage(urls: usesLargePicture ? urls : PlayerCoverURLs.fitting(geometry.size.height, urls)) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                                .scaleEffect(state.isLetterboxed ? 4 / 3 : 1)
                        } else if geometry.size.height > 200, let small = PlayerCoverURLs.pictureInMemory(urls) {
                            // From the row or tile that was tapped, until the large one is here.
                            Image(uiImage: small).resizable().scaledToFill()
                                .scaleEffect(Self.isLetterboxed(small.size) ? 4 / 3 : 1)
                        } else {
                            Image(icon: "music.note").font(.title3).foregroundStyle(.tertiary)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Mark

/// The Player mark, as on the app's icon: four bars of a sound wave, and the amber
/// dot that jumps on one of them. Marks the song that is playing, and moves
/// while it plays.
struct PlayerMark: View {
    var isPlaying: Bool
    var height: CGFloat = 18
    var tint: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    /// Where each bar starts and ends, and how much of it is left when it dips.
    private static let bars: [(top: CGFloat, length: CGFloat, dip: CGFloat)] = [
        (0.23, 0.50, 1.55), (0.38, 0.62, 0.62), (0, 0.96, 0.48), (0.26, 0.44, 1.7)
    ]

    var body: some View {
        HStack(alignment: .top, spacing: height * 0.105) {
            ForEach(0..<4, id: \.self) { index in
                let bar = Self.bars[index]
                ZStack(alignment: .top) {
                    Capsule().fill(tint)
                        .frame(width: height * 0.2, height: height * bar.length)
                        // The one under the dot stands on the ground, the others swing around their middle.
                        .scaleEffect(y: lifted ? bar.dip : 1, anchor: index == 1 ? .bottom : .center)
                        .offset(y: height * bar.top)
                    if index == 1 {
                        Circle().fill(Color.playerAmber)
                            .frame(width: height * 0.22, height: height * 0.22)
                            .offset(y: height * (lifted ? 0.32 : 0.04))
                    }
                }
                .frame(width: height * 0.2, height: height, alignment: .top)
                .animation(
                    lifted ? .easeInOut(duration: [0.44, 0.36, 0.5, 0.58][index]).repeatForever(autoreverses: true) : .easeOut(duration: 0.2),
                    value: lifted
                )
            }
        }
        .frame(height: height)
        .onAppear { lifted = isPlaying && !reduceMotion }
        .onChange(of: isPlaying) { _, playing in lifted = playing && !reduceMotion }
        .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}
