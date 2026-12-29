//  Afterglow.swift
//  Yattee
//
//  The artwork palette is presentation state. Sample only the existing Nuke
//  cache so a color change never competes with a track load.

#if os(iOS)
import Foundation
import Nuke
import SwiftUI
import UIKit

struct AfterglowPalette {
    var night = Color(red: 0.125, green: 0.088, blue: 0.117)
    var highlight = Color(red: 1, green: 0.655, blue: 0.478)
    var daylight = Color(red: 0.59, green: 0.2, blue: 0.10)

    static func sample(_ image: UIImage) -> Self {
        guard let source = image.cgImage else { return Self() }
        let side = 16
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: 4 * side, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return Self() }

        // Weight colorful regions, ignoring black letterboxing and white type.
        var buckets = [Int: (weight: Double, rgb: SIMD3<Double>)]()
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i+3] > 220 {
            let rgb = SIMD3(Double(bytes[i]), Double(bytes[i+1]), Double(bytes[i+2])) / 255
            let high = max(rgb.x, rgb.y, rgb.z)
            let low = min(rgb.x, rgb.y, rgb.z)
            guard high > 0.12, low < 0.9 else { continue }
            let id = Int(rgb.x * 4) * 25 + Int(rgb.y * 4) * 5 + Int(rgb.z * 4)
            let weight = 0.08 + 3 * (high - low)
            let old = buckets[id] ?? (0, SIMD3<Double>.zero)
            buckets[id] = (old.0 + weight, old.1 + rgb * weight)
        }
        guard let prominent = buckets.values.max(by: { $0.weight < $1.weight }) else { return Self() }
        let rgb = prominent.rgb / prominent.weight
        let hue = rgb / max(rgb.x, rgb.y, rgb.z)
        func swatch(_ base: Double, _ intensity: Double) -> Color {
            Color(red: base + hue.x * intensity, green: base + hue.y * intensity, blue: base + hue.z * intensity)
        }
        return Self(night: swatch(0.037, 0.115), highlight: swatch(0.62, 0.38), daylight: swatch(0.04, 0.37))
    }
}

extension EnvironmentValues {
    @Entry var afterglow = AfterglowPalette()
    @Entry var afterglowFeature = false
    @Entry var presentSongWords: (() -> Void)? = nil
}

struct AfterglowTheme: ViewModifier {
    let player: PlayerService?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var palette = AfterglowPalette()

    func body(content: Content) -> some View {
        let urls = player?.state.currentVideo?.thumbnailURLsByQuality ?? []
        content.environment(\.afterglow, palette)
            .task(id: urls) {
                let fallback = AfterglowPalette()
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { palette = fallback }
                guard !urls.isEmpty else { return }
                for wait in [0, 200, 550, 1200, 2500, 4000] {
                    if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
                    guard !Task.isCancelled else { return }
                    for url in urls {
                        let request = ImageRequest(url: url)
                        if let image = ImagePipeline.shared.cache.cachedImage(for: request)?.image {
                            let next = AfterglowPalette.sample(image)
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.46)) { palette = next }
                            return
                        }
                    }
                }
            }
    }
}

struct AfterglowPaper: View {
    @Environment(\.afterglow) private var palette
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color.playerPage
            if scheme == .dark { palette.night.opacity(0.82) }
            else { palette.highlight.opacity(0.085) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct AfterglowMiniMaterial: View {
    @Environment(\.afterglow) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            if scheme == .dark {
                palette.night.opacity(0.9)
                palette.highlight.opacity(0.13)
            } else { palette.highlight.opacity(0.25) }
        }.allowsHitTesting(false)
    }
}

struct AfterglowHint: View {
    let message: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3.weight(.medium)).foregroundStyle(Color.playerReadableAccent)
                .frame(width: 50, height: 50)
                .background(Color.playerReadableAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                .accessibilityHidden(true)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 20)
    }
}

struct AfterglowCover: View {
    let artwork: Image
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.playerInk
                artwork.resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped().blur(radius: 26).opacity(0.48)
                artwork.resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.15), lineWidth: 0.8)
                    }
                    .shadow(color: .black.opacity(0.38), radius: 10, y: 5)
                    .padding(10)
            }.frame(width: geo.size.width, height: geo.size.height).clipped()
        }
    }
}
#endif
