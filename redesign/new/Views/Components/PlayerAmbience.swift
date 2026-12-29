//
//  PlayerAmbience.swift
//  Player
//
//  The artwork lights the app: colors taken from the song's picture, and the
//  backgrounds drawn with them. Presentation only.
//

import SwiftUI
#if os(iOS)
import CoreGraphics
import Nuke
import NukeUI
import UIKit

// MARK: - Palette

/// Two colors from a piece of artwork, used at fixed brightness levels so that
/// white text always reads on top of them, whatever the picture looks like.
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

        /// The same hue at a chosen relative luminance.
        func color(luminance target: Double) -> Color {
            let lr = Self.linear(r), lg = Self.linear(g), lb = Self.linear(b)
            let own = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
            guard own > 0.0005 else {
                let gray = Self.encoded(target)
                return Color(.sRGB, red: gray, green: gray, blue: gray)
            }
            // A touch of gray keeps very pure colors from glaring.
            let scale = target / own
            func level(_ v: Double) -> Double { Self.encoded(v * scale * 0.9 + target * 0.1) }
            return Color(.sRGB, red: level(lr), green: level(lg), blue: level(lb))
        }
    }

    /// The strongest color in the picture.
    var main: RGB
    /// The next one that is clearly different, or a close neighbor.
    var side: RGB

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

    private(set) var palette = PlayerPalette.idle
    private(set) var videoID: String?
    @ObservationIgnored private var cache: [String: PlayerPalette] = [:]

    func follow(_ video: Video?) async {
        guard let video else { return }
        let id = video.id.videoID
        guard id != videoID else { return }
        if let known = cache[id] {
            show(known, for: id)
            return
        }
        for url in video.thumbnailURLsByQuality.reversed() {
            // The smallest picture is enough for color, and is usually cached.
            guard let image = try? await ImagePipeline.shared.image(for: ImageRequest(url: url)).cgImage else {
                if Task.isCancelled { return }
                continue
            }
            let found = await Task.detached(priority: .utility) { PlayerPaletteReader.palette(from: image) }.value
            guard !Task.isCancelled else { return }
            if let found {
                if cache.count > 200 { cache.removeAll() }
                cache[id] = found
                show(found, for: id)
            }
            return
        }
    }

    private func show(_ palette: PlayerPalette, for id: String) {
        videoID = id
        withAnimation(.easeInOut(duration: 0.7)) { self.palette = palette }
    }
}

extension View {
    /// Keeps the app's light on the current song, or on the last one played.
    func playerAmbience(_ environment: AppEnvironment) -> some View {
        modifier(PlayerAmbienceFollower(environment: environment))
    }
}

private struct PlayerAmbienceFollower: ViewModifier {
    let environment: AppEnvironment

    func body(content: Content) -> some View {
        let current = environment.playerService.state.currentVideo
        content.task(id: current?.id.videoID) {
            await PlayerAmbience.shared.follow(
                current ?? environment.dataManager.watchHistory(limit: 1).first?.toVideo()
            )
        }
    }
}

// MARK: - Backgrounds

/// Full-window background for Now Playing and lyrics. Always dark.
struct PlayerNowPlayingBackdrop: View {
    @State private var ambience = PlayerAmbience.shared

    var body: some View {
        let palette = ambience.palette
        ZStack {
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.55, 0], [1, 0],
                    [0, 0.45], [0.42, 0.52], [1, 0.38],
                    [0, 1], [0.5, 1], [1, 1]
                ],
                colors: [
                    palette.main.color(luminance: 0.095), palette.main.color(luminance: 0.078), palette.side.color(luminance: 0.11),
                    palette.main.color(luminance: 0.046), palette.main.color(luminance: 0.036), palette.side.color(luminance: 0.042),
                    palette.side.color(luminance: 0.011), palette.main.color(luminance: 0.007), palette.main.color(luminance: 0.009)
                ]
            )
            // A new song fades in rather than sliding between hues.
            .id(ambience.videoID)
            .transition(.opacity)
        }
        .background(Color.black)
        .accessibilityHidden(true)
    }
}

/// Page background for the rest of the app: the song's light falls from the top.
struct PlayerPageBackground: View {
    @State private var ambience = PlayerAmbience.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = ambience.palette
        let dark = colorScheme == .dark
        ZStack(alignment: .top) {
            Color.playerPage
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: palette.main.color(luminance: dark ? 0.062 : 0.60), location: 0),
                        .init(color: palette.main.color(luminance: dark ? 0.026 : 0.76), location: 0.4),
                        .init(color: palette.main.color(luminance: dark ? 0.007 : 0.90), location: 0.75),
                        .init(color: Color.playerPage, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [palette.side.color(luminance: dark ? 0.10 : 0.6).opacity(0.7), palette.side.color(luminance: dark ? 0.10 : 0.6).opacity(0)],
                    center: UnitPoint(x: 0.92, y: 0), startRadius: 0, endRadius: 300
                )
            }
            .mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }
            .frame(height: 560)
            .id(ambience.videoID)
            .transition(.opacity)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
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

    nonisolated static func isLetterboxed(_ size: CGSize) -> Bool {
        guard size.height > 0 else { return false }
        let ratio = size.width / size.height
        return ratio > 1.3 && ratio < 1.37
    }

    var body: some View {
        Color.primary.opacity(0.07)
            .overlay {
                FallbackLazyImage(urls: urls) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                            .scaleEffect(state.isLetterboxed ? 4 / 3 : 1)
                    } else {
                        Image(systemName: "music.note").font(.title3).foregroundStyle(.tertiary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// The large cover on Now Playing. It settles back a little while paused.
struct PlayerSleeve: View {
    let image: Image
    var isLetterboxed: Bool
    var isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let inset: CGFloat = 26
    static let cornerRadius: CGFloat = 14

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        Color.black
            .overlay { image.resizable().scaledToFill().scaleEffect(isLetterboxed ? 4 / 3 : 1) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.10), lineWidth: 0.5) }
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
            .padding(Self.inset)
            .scaleEffect(isPlaying || reduceMotion ? 1 : 0.88)
            .animation(.spring(response: 0.45, dampingFraction: 0.72), value: isPlaying)
    }
}

// MARK: - Mark

/// The Player mark: three bars falling into the amber dot. Marks the song
/// that is playing, and moves while it plays.
struct PlayerMark: View {
    var isPlaying: Bool
    var height: CGFloat = 18
    var tint: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        HStack(spacing: height * 0.16) {
            ForEach(0..<3, id: \.self) { index in
                let full = [1.0, 0.7, 0.42][index]
                Capsule().fill(tint)
                    .frame(width: height * 0.19, height: height * full)
                    .scaleEffect(y: lifted ? [0.5, 1.15, 1.6][index] : 1)
                    .animation(
                        lifted ? .easeInOut(duration: 0.42 + Double(index) * 0.09).repeatForever(autoreverses: true) : .easeOut(duration: 0.2),
                        value: lifted
                    )
            }
            Circle().fill(Color.playerAmber).frame(width: height * 0.22, height: height * 0.22)
        }
        .frame(height: height)
        .onAppear { lifted = isPlaying && !reduceMotion }
        .onChange(of: isPlaying) { _, playing in lifted = playing && !reduceMotion }
        .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}
#endif
