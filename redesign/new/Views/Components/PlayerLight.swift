//
//  PlayerLight.swift
//  Player
//
//  Light in the song's colors: shafts that fall like the bars of the Player
//  mark, the pages they fall on, and the buttons that glow with them.
//  Presentation only.
//

import SwiftUI
#if os(iOS)
import QuartzCore
import UIKit

// MARK: - Accent

/// The song's color as a button.
struct PlayerAccent {
    let top: Color
    let bottom: Color
    /// Text and icons on the button.
    let ink: Color
    /// The light it gives off.
    let glow: Color

    init(_ palette: PlayerPalette, _ scheme: ColorScheme) {
        let main = palette.main
        if scheme == .dark {
            top = main.color(luminance: 0.80, gray: 0.22)
            bottom = main.color(luminance: 0.50, gray: 0.22)
            ink = main.color(luminance: 0.012)
            glow = main.color(luminance: 0.40, gray: 0.22)
        } else {
            top = main.color(luminance: 0.16)
            bottom = main.color(luminance: 0.10)
            ink = .white
            glow = main.color(luminance: 0.22)
        }
    }

    var fill: LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom) }
}

extension PlayerPalette {
    /// Black-and-white covers get a darker page: gray turns foggy long before color does.
    var depth: Double { main.isNeutral ? 0.5 : 1 }
}

extension View {
    /// A lit edge, brighter on the side the light comes from.
    func playerEdge<S: InsettableShape>(_ shape: S, strength: Double = 1) -> some View {
        overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.34 * strength), .white.opacity(0.10 * strength)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                lineWidth: 0.8
            )
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Beams

/// One shaft of light, placed in shares of the view's size.
struct PlayerShaft {
    var x: CGFloat
    var width: CGFloat
    var top: CGFloat
    var height: CGFloat
    var alpha: CGFloat
    /// Uses the cover's second color.
    var isSide = false
    /// Lean in degrees, for the stage.
    var lean: CGFloat = 0
}

enum PlayerBeamStyle: Equatable {
    /// A curtain of light down a whole page.
    case curtain
    /// Close shafts on the right of the Home card.
    case card
    /// Spotlights from above.
    case stage

    var shafts: [PlayerShaft] {
        switch self {
        case .curtain: [
            PlayerShaft(x: 0.10, width: 0.42, top: -0.10, height: 0.95, alpha: 0.55),
            PlayerShaft(x: 0.30, width: 0.20, top: -0.06, height: 0.80, alpha: 0.50, isSide: true),
            PlayerShaft(x: 0.47, width: 0.34, top: -0.16, height: 1.05, alpha: 0.42),
            PlayerShaft(x: 0.64, width: 0.16, top: -0.04, height: 0.72, alpha: 0.60),
            PlayerShaft(x: 0.80, width: 0.46, top: -0.12, height: 0.98, alpha: 0.50, isSide: true),
            PlayerShaft(x: 0.95, width: 0.18, top: -0.05, height: 0.66, alpha: 0.55)
        ]
        case .card: [
            PlayerShaft(x: 0.30, width: 0.22, top: -0.12, height: 1.15, alpha: 0.35),
            PlayerShaft(x: 0.46, width: 0.14, top: -0.05, height: 1.00, alpha: 0.60, isSide: true),
            PlayerShaft(x: 0.60, width: 0.30, top: -0.20, height: 1.30, alpha: 0.55),
            PlayerShaft(x: 0.74, width: 0.12, top: -0.05, height: 0.95, alpha: 0.70),
            PlayerShaft(x: 0.88, width: 0.32, top: -0.15, height: 1.20, alpha: 0.65, isSide: true),
            PlayerShaft(x: 1.00, width: 0.14, top: 0, height: 0.95, alpha: 0.60)
        ]
        case .stage: [
            PlayerShaft(x: 0.50, width: 1.10, top: -0.08, height: 1.00, alpha: 0.45),
            PlayerShaft(x: 0.10, width: 0.62, top: -0.08, height: 1.05, alpha: 0.80, lean: -16),
            PlayerShaft(x: 0.36, width: 0.46, top: -0.08, height: 0.95, alpha: 0.60, isSide: true, lean: -4),
            PlayerShaft(x: 0.66, width: 0.50, top: -0.08, height: 1.00, alpha: 0.75, lean: 6),
            PlayerShaft(x: 0.93, width: 0.64, top: -0.08, height: 1.05, alpha: 0.75, isSide: true, lean: 18)
        ]
        }
    }
}

/// Slowly drifting light. Core Animation moves it, so it costs the app nothing
/// while it runs. It rests when the music does, and with Reduce Motion or Low
/// Power Mode on.
struct PlayerBeams: UIViewRepresentable {
    var palette: PlayerPalette
    var style: PlayerBeamStyle = .curtain
    var luminance = 0.2
    var strength = 1.0
    var isMoving = false

    func makeUIView(context: Context) -> PlayerBeamsView { PlayerBeamsView() }

    func updateUIView(_ view: PlayerBeamsView, context: Context) {
        view.show(PlayerBeamsView.Design(palette: palette, style: style, luminance: luminance, strength: strength))
        view.setMoving(isMoving && !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}

final class PlayerBeamsView: UIView {
    struct Design: Equatable {
        var palette: PlayerPalette
        var style: PlayerBeamStyle
        var luminance: Double
        var strength: Double
    }

    private let stage = CALayer()
    private var shown: Design?
    private var shafts: [(spec: PlayerShaft, layer: CALayer)] = []
    private var laidOut = CGSize.zero
    private var hasMotion = false
    private var isMoving = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.addSublayer(stage)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ design: Design) {
        guard design != shown else { return }
        shown = design
        let isCone = design.style == .stage
        let main = Self.picture(design.palette.main.uiColor(luminance: design.luminance), isCone: isCone)
        let side = Self.picture(design.palette.side.uiColor(luminance: design.luminance), isCone: isCone)
        shafts.forEach { $0.layer.removeFromSuperlayer() }
        shafts = design.style.shafts.map { spec in
            let shaft = CALayer()
            shaft.contents = spec.isSide ? side : main
            shaft.anchorPoint = CGPoint(x: 0.5, y: 0)
            shaft.opacity = Float(min(1, spec.alpha * design.strength))
            stage.addSublayer(shaft)
            return (spec, shaft)
        }
        laidOut = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut, bounds.width > 0, bounds.height > 0 else { return }
        laidOut = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (spec, shaft) in shafts {
            shaft.bounds = CGRect(x: 0, y: 0, width: spec.width * bounds.width, height: spec.height * bounds.height)
            shaft.position = CGPoint(x: spec.x * bounds.width, y: spec.top * bounds.height)
            shaft.setAffineTransform(CGAffineTransform(rotationAngle: spec.lean * .pi / 180))
        }
        CATransaction.commit()
        hasMotion = false
        if isMoving { addMotion() }
    }

    func setMoving(_ moving: Bool) {
        guard moving != isMoving else { return }
        isMoving = moving
        if moving {
            if !hasMotion { addMotion() }
            let paused = stage.timeOffset
            stage.speed = 1
            stage.timeOffset = 0
            stage.beginTime = 0
            stage.beginTime = stage.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else {
            let now = stage.convertTime(CACurrentMediaTime(), from: nil)
            stage.speed = 0
            stage.timeOffset = now
        }
    }

    private func addMotion() {
        guard laidOut != .zero else { return }
        hasMotion = true
        for (index, item) in shafts.enumerated() {
            let (spec, shaft) = item
            shaft.removeAllAnimations()
            let step = Double(index)
            // Starting halfway through each move avoids a jump from the resting place.
            if spec.lean == 0 {
                let reach = bounds.width * (0.05 + 0.02 * CGFloat(index % 3))
                add("position.x", to: shaft, from: shaft.position.x - reach, to: shaft.position.x + reach, lasting: 7 + step * 1.3, startingAt: 0.5)
            } else {
                let lean = spec.lean * .pi / 180
                add("transform.rotation.z", to: shaft, from: lean - 0.09, to: lean + 0.09, lasting: 6 + step * 1.1, startingAt: 0.5)
            }
            let full = CGFloat(shaft.opacity)
            add("opacity", to: shaft, from: full * 0.4, to: full, lasting: 3.4 + step * 0.9, startingAt: 1)
        }
    }

    private func add(_ key: String, to shaft: CALayer, from: CGFloat, to end: CGFloat, lasting: Double, startingAt: Double) {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = from
        move.toValue = end
        move.duration = lasting
        move.autoreverses = true
        move.repeatCount = .infinity
        move.timeOffset = lasting * startingAt
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        move.isRemovedOnCompletion = false
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 40, preferred: 30)
        shaft.add(move, forKey: key)
    }

    /// A soft bar, or a cone that opens downward, in one color.
    private static func picture(_ color: UIColor, isCone: Bool) -> CGImage? {
        let width = isCone ? 160 : 64, height = 320
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func smooth(_ from: Double, _ to: Double, _ v: Double) -> Double {
            let t = min(1, max(0, (v - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var noise: UInt32 = 2_463_534_242
        for y in 0..<height {
            let v = (Double(y) + 0.5) / Double(height)
            let fade: Double, spread: Double
            if isCone {
                spread = 0.018 + 0.19 * v
                fade = pow(1 - v, 1.25)
            } else {
                spread = 0.17
                fade = smooth(0, 0.16, v) * (1 - smooth(0.28, 1, v))
            }
            for x in 0..<width {
                let u = (Double(x) + 0.5) / Double(width) - 0.5
                // A little noise hides the steps between levels.
                noise ^= noise << 13; noise ^= noise >> 17; noise ^= noise << 5
                let grain = (Double(noise % 1000) / 1000 - 0.5) * 0.012
                let edge = 1 - smooth(0.40, 0.5, abs(u))
                let level = min(1, max(0, exp(-pow(u / spread, 2)) * fade * edge + (fade > 0.02 ? grain * edge : 0)))
                let i = (y * width + x) * 4
                pixels[i] = UInt8(Double(red) * level * 255)
                pixels[i + 1] = UInt8(Double(green) * level * 255)
                pixels[i + 2] = UInt8(Double(blue) * level * 255)
                pixels[i + 3] = UInt8(level * 255)
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}

/// Fine grain over dark light, so its steps never show as bands.
struct PlayerGrain: View {
    var opacity = 1.0

    private static let picture: UIImage? = {
        let side = 192
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        var noise: UInt32 = 88_172_645
        for i in stride(from: 0, to: pixels.count, by: 4) {
            noise ^= noise << 13; noise ^= noise >> 17; noise ^= noise << 5
            let v = Double(noise % 2001) / 1000 - 1
            let alpha = UInt8(abs(v) * 13)
            pixels[i] = v > 0 ? alpha : 0
            pixels[i + 1] = v > 0 ? alpha : 0
            pixels[i + 2] = v > 0 ? alpha : 0
            pixels[i + 3] = alpha
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: image, scale: 3, orientation: .up)
    }()

    var body: some View {
        if let picture = Self.picture {
            Image(uiImage: picture)
                .resizable(resizingMode: .tile)
                .opacity(opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Pages

/// Full-window background for Now Playing and lyrics. Always dark.
struct PlayerNowPlayingBackdrop: View {
    var style = PlayerBeamStyle.curtain
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        let ambience = PlayerAmbience.shared
        let palette = ambience.palette, depth = palette.depth
        let isPlaying = appEnvironment?.playerService.state.playbackState == .playing
        ZStack {
            ZStack {
                if style == .stage {
                    LinearGradient(
                        colors: [
                            palette.main.color(luminance: 0.034 * depth), palette.main.color(luminance: 0.017 * depth),
                            palette.main.color(luminance: 0.007 * depth)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    PlayerBeams(palette: palette, style: .stage, luminance: 0.34 * depth, strength: 0.85, isMoving: isPlaying)
                } else {
                    MeshGradient(
                        width: 3, height: 3,
                        points: [
                            [0, 0], [0.55, 0], [1, 0],
                            [0, 0.45], [0.42, 0.52], [1, 0.38],
                            [0, 1], [0.5, 1], [1, 1]
                        ],
                        colors: [
                            palette.main.color(luminance: 0.082 * depth), palette.main.color(luminance: 0.070 * depth), palette.side.color(luminance: 0.092 * depth),
                            palette.main.color(luminance: 0.044 * depth), palette.main.color(luminance: 0.036 * depth), palette.side.color(luminance: 0.042 * depth),
                            palette.side.color(luminance: 0.012 * depth), palette.main.color(luminance: 0.008 * depth), palette.main.color(luminance: 0.010 * depth)
                        ]
                    )
                    PlayerBeams(palette: palette, luminance: 0.22 * depth, strength: 0.80, isMoving: isPlaying)
                }
            }
            // A new song fades in rather than sliding between hues.
            .id(ambience.videoID)
            .transition(.opacity)
            PlayerGrain()
        }
        .background(Color.black)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The page behind the rest of the app, lit by the song from top to bottom.
struct PlayerPageBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ambience = PlayerAmbience.shared
        let palette = ambience.palette
        let dark = colorScheme == .dark
        let depth = dark ? palette.depth : 1
        ZStack {
            ZStack(alignment: .top) {
                LinearGradient(
                    stops: [
                        .init(color: palette.main.color(luminance: dark ? 0.066 * depth : 0.62), location: 0),
                        .init(color: palette.main.color(luminance: dark ? 0.032 * depth : 0.76), location: 0.36),
                        .init(color: palette.main.color(luminance: dark ? 0.017 * depth : 0.86), location: 0.72),
                        .init(color: palette.main.color(luminance: dark ? 0.011 * depth : 0.90), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [
                        palette.side.color(luminance: dark ? 0.10 * depth : 0.62).opacity(0.6),
                        palette.side.color(luminance: dark ? 0.10 * depth : 0.62).opacity(0)
                    ],
                    center: UnitPoint(x: 0.95, y: 0), startRadius: 0, endRadius: 320
                )
                PlayerBeams(palette: palette, luminance: dark ? 0.17 * depth : 0.88, strength: dark ? 0.50 : 0.55)
                    .frame(height: 540)
            }
            .id(ambience.videoID)
            .transition(.opacity)
            PlayerGrain()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif

extension View {
    /// Puts a form or list on the song-lit page.
    @ViewBuilder
    func playerFormPage() -> some View {
        #if os(iOS)
        scrollContentBackground(.hidden).background { PlayerPageBackground() }
        #else
        self
        #endif
    }
}
