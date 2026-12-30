//
//  PlayerLooks.swift
//  Player
//
//  Five ways to see the song on Now Playing: its cover, a record, an orbit,
//  a poster and a tape. In each one the amber dot marks the place in the song.
//  Swipe the artwork to change. Presentation only.
//

import SwiftUI
import UIKit

// MARK: - Choice

enum PlayerLook: String, CaseIterable {
    case cover, vinyl, orbit, poster, tape

    var name: String {
        switch self {
        case .cover: "Cover"
        case .vinyl: "Vinyl"
        case .orbit: "Orbit"
        case .poster: "Poster"
        case .tape: "Tape"
        }
    }
}

/// The look in use, and the swipe that changes it.
@MainActor @Observable
final class PlayerLookStore {
    static let shared = PlayerLookStore()
    private static let key = "player.look"

    private(set) var look = PlayerLook.cover
    /// How far the artwork is pulled sideways.
    private(set) var pull: CGFloat = 0
    private(set) var isForward = true
    /// Shows the look's name for a moment after a change.
    private(set) var showsName = false
    @ObservationIgnored private var nameEnd: Task<Void, Never>?
    @ObservationIgnored private var isSideways: Bool?

    private init() {
        if let saved = PlayerLook(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") { look = saved }
    }

    func drag(_ value: DragGesture.Value) {
        let move = value.translation
        if isSideways == nil { isSideways = abs(move.width) > abs(move.height) * 1.3 }
        if isSideways == true { pull = move.width * 0.75 }
    }

    func release(_ value: DragGesture.Value) {
        guard isSideways == true else { return }
        isSideways = nil
        if abs(value.translation.width) > 30, abs(value.predictedEndTranslation.width) > 110 {
            step(forward: value.predictedEndTranslation.width < 0)
        } else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { pull = 0 }
        }
    }

    /// Puts the artwork back when the system takes the touch away.
    func settle() {
        guard isSideways != nil else { return }
        isSideways = nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { pull = 0 }
    }

    /// Songs that ended or failed show the plain cover, which leaves room for their buttons.
    func shownLook(for state: PlayerState) -> PlayerLook {
        switch state.playbackState {
        case .idle, .failed: .cover
        // Between two songs the look stays.
        case .ended: state.hasNext || state.queueMode == .repeatOne ? look : .cover
        default: look
        }
    }

    func step(forward: Bool) {
        let all = PlayerLook.allCases
        let index = (all.firstIndex(of: look) ?? 0) + (forward ? 1 : all.count - 1)
        choose(all[index % all.count], forward: forward)
    }

    /// Moves the artwork a little, to show that it can be swiped.
    func nudge() async {
        guard isSideways == nil else { return }
        withAnimation(.easeInOut(duration: 0.32)) { pull = -34 }
        try? await Task.sleep(for: .milliseconds(360))
        guard isSideways == nil else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { pull = 0 }
    }

    func choose(_ next: PlayerLook, forward: Bool = true) {
        isForward = forward
        UISelectionFeedbackGenerator().selectionChanged()
        UserDefaults.standard.set(next.rawValue, forKey: Self.key)
        // The old look needs one update to learn which way to leave.
        Task { @MainActor in
            withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) {
                look = next
                pull = 0
                showsName = true
            }
        }
        nameEnd?.cancel()
        nameEnd = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { self?.showsName = false }
        }
    }
}

extension View {
    /// Lets a sideways swipe change the player's look.
    func playerLookSwipe(isEnabled: Bool) -> some View {
        modifier(PlayerLookSwipe(isEnabled: isEnabled))
    }
}

private struct PlayerLookSwipe: ViewModifier {
    let isEnabled: Bool
    @GestureState private var isTouching = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .updating($isTouching) { _, touching, _ in touching = true }
                    .onChanged { PlayerLookStore.shared.drag($0) }
                    .onEnded { PlayerLookStore.shared.release($0) },
                including: isEnabled ? .all : .subviews
            )
            .onChange(of: isTouching) { _, touching in
                if !touching { PlayerLookStore.shared.settle() }
            }
    }
}

// MARK: - Stage

/// The song on Now Playing, in the look the listener has chosen.
struct PlayerArtworkStage: View {
    let image: Image?
    var isLetterboxed: Bool
    let player: PlayerService
    /// In landscape there is no page for the poster to melt into.
    var allowsPoster = true

    var body: some View {
        let store = PlayerLookStore.shared
        let current = store.shownLook(for: player.state)
        let look = current == .poster && !allowsPoster ? PlayerLook.cover : current
        let picture = PlayerLookPicture(image: image, isLetterboxed: isLetterboxed)
        GeometryReader { geometry in
            let side = max(1, min(geometry.size.width, geometry.size.height))
            ZStack {
                Group {
                    switch look {
                    case .cover: PlayerSleeve(picture: picture, isPlaying: player.state.playbackState != .paused)
                    case .vinyl: PlayerVinylLook(picture: picture, player: player, side: side)
                    case .orbit: PlayerOrbitLook(picture: picture, player: player, side: side)
                    case .poster: Color.clear
                    case .tape: PlayerTapeLook(picture: picture, player: player, side: side)
                    }
                }
                .frame(width: side, height: side)
                .id(look)
                .transition(.asymmetric(
                    insertion: .offset(x: store.isForward ? side : -side).combined(with: .opacity),
                    removal: .offset(x: store.isForward ? -side : side).combined(with: .opacity)
                ))
            }
            .offset(x: store.pull)
            .opacity(1 - min(0.5, abs(store.pull) / side))
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                PlayerLooksTip()
                PlayerLookDots()
            }
            .padding(.bottom, 5)
        }
    }

    /// Where the loading mark goes in each look, as a share of the square.
    static func loadingSpot(_ look: PlayerLook) -> (center: UnitPoint, size: CGFloat)? {
        switch look {
        case .cover: nil
        case .vinyl: (UnitPoint(x: 188 / 402, y: 208 / 402), 124 / 402)
        case .orbit: (UnitPoint(x: 0.5, y: 206 / 402), 208 / 402)
        case .poster: (.center, 0.28)
        case .tape: (UnitPoint(x: 0.5, y: 252 / 402), 0.28)
        }
    }
}

/// Fits the loading, finished and error covers to the artwork under them.
struct PlayerOverlayPlacement: ViewModifier {
    let showsSleeve: Bool
    let isLoading: Bool
    let side: CGFloat
    let container: CGSize

    func body(content: Content) -> some View {
        if !showsSleeve {
            content.frame(width: container.width, height: container.height)
        } else if isLoading, let spot = PlayerArtworkStage.loadingSpot(PlayerLookStore.shared.look) {
            content
                .frame(width: side * spot.size, height: side * spot.size)
                .clipShape(Circle())
                .offset(x: (spot.center.x - 0.5) * side, y: (spot.center.y - 0.5) * side)
        } else {
            let inner = max(1, side - PlayerSleeve.inset * 2)
            content
                .frame(width: inner, height: inner)
                .clipShape(RoundedRectangle(cornerRadius: PlayerSleeve.cornerRadius, style: .continuous))
        }
    }
}

/// Which look is on, and its name just after a change.
private struct PlayerLookDots: View {
    var body: some View {
        let store = PlayerLookStore.shared
        ZStack {
            if store.showsName {
                Text(verbatim: store.look.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    ForEach(PlayerLook.allCases, id: \.self) { look in
                        Capsule()
                            .fill(.white.opacity(look == store.look ? 0.95 : 0.34))
                            .frame(width: look == store.look ? 16 : 6, height: 6)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(height: 16)
        .shadow(color: .black.opacity(0.35), radius: 3)
        .contentShape(.accessibility, Rectangle().inset(by: -14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Player look")
        .accessibilityValue(store.look.name)
        .accessibilityAdjustableAction { direction in store.step(forward: direction == .increment) }
    }
}

// MARK: - Parts

/// The song's picture cropped to its frame, or a quiet fill while it loads.
struct PlayerLookPicture: View {
    let image: Image?
    var isLetterboxed: Bool

    var body: some View {
        Color.black
            .overlay {
                if let image {
                    image.resizable().scaledToFill().scaleEffect(isLetterboxed ? 4 / 3 : 1)
                } else {
                    Color.white.opacity(0.08)
                }
            }
            .clipped()
    }
}

/// Light around the artwork, in its own color.
private struct PlayerLookGlow: View {
    var radius: CGFloat
    var strength = 0.55

    var body: some View {
        let palette = PlayerAmbience.shared.palette
        let color = palette.main.color(luminance: 0.30 * palette.depth)
        RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }
}

/// Turns its content like a platter: it spins up, and coasts to a stop.
struct PlayerPlatter<Content: View>: View {
    var isSpinning: Bool
    /// Seconds for one turn. 1.8 is a record at 33⅓.
    var period = 1.8
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = Motion()
    @State private var isResting = true

    private struct Motion {
        var turns = 0.0
        var speed = 0.0
        var target = 0.0
        var since = Date.distantPast
        private let ease = 0.45

        func now(_ date: Date) -> (turns: Double, speed: Double) {
            let t = min(1e6, max(0, date.timeIntervalSince(since)))
            let decay = exp(-t / ease)
            return (turns + target * t + (speed - target) * ease * (1 - decay), target + (speed - target) * decay)
        }

        mutating func aim(at next: Double, from date: Date) {
            let current = now(date)
            turns = current.turns.truncatingRemainder(dividingBy: 1)
            speed = current.speed
            target = next
            since = date
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: isResting)) { timeline in
            content.rotationEffect(.degrees(motion.now(timeline.date).turns * 360))
        }
        .onChange(of: isSpinning && !reduceMotion, initial: true) { _, spinning in
            guard spinning || motion.target != 0 else { return }
            motion.aim(at: spinning ? 1 / period : 0, from: .now)
            if spinning { isResting = false }
        }
        .task(id: isSpinning) {
            guard !isSpinning else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { isResting = true }
        }
    }
}

/// The fine lines of a record.
struct PlayerGrooves: View {
    /// Where the grooves begin, as a share of the radius.
    var inner = 0.42
    var color = Color.white
    var strength = 1.0

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let count = max(12, Int(radius * (1 - inner) / 2.1))
            for index in 0..<count {
                // Three wider gaps, as between the songs on a side.
                if index == count / 4 || index == count / 2 || index == count * 4 / 5 { continue }
                let r = radius * (inner + (0.96 - inner) * CGFloat(index) / CGFloat(count - 1))
                let circle = Path(ellipseIn: CGRect(x: size.width / 2 - r, y: size.height / 2 - r, width: r * 2, height: r * 2))
                context.stroke(circle, with: .color(color.opacity((0.035 + 0.012 * Double(index * 7 % 5)) * strength)), lineWidth: 0.8)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Two reflections that stay put while the record turns under them.
struct PlayerSheen: View {
    var color: Color
    var strength = 0.40

    var body: some View {
        Circle().fill(AngularGradient(
            stops: [
                .init(color: color.opacity(0), location: 0.033), .init(color: color.opacity(strength), location: 0.106),
                .init(color: color.opacity(0), location: 0.194), .init(color: color.opacity(0), location: 0.533),
                .init(color: color.opacity(strength * 0.8), location: 0.606), .init(color: color.opacity(0), location: 0.694)
            ],
            center: .center, angle: .degrees(-90)
        ))
        .accessibilityHidden(true)
    }
}

// MARK: - Cover

/// The large cover. It settles back a little while paused.
struct PlayerSleeve: View {
    let picture: PlayerLookPicture
    var isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let inset: CGFloat = 26
    static let cornerRadius: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        let palette = PlayerAmbience.shared.palette
        picture
            .clipShape(shape)
            .playerEdge(shape, strength: 0.8)
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: palette.main.color(luminance: 0.26 * palette.depth).opacity(0.55), radius: 38)
            .shadow(color: .black.opacity(0.45), radius: 20, y: 14)
            .padding(Self.inset)
            .scaleEffect(isPlaying || reduceMotion ? 1 : 0.88)
            .animation(.spring(response: 0.45, dampingFraction: 0.72), value: isPlaying)
    }
}

// MARK: - Vinyl

/// A record pressed in the song's color. The needle moves inward as it plays.
private struct PlayerVinylLook: View {
    let picture: PlayerLookPicture
    let player: PlayerService
    let side: CGFloat

    var body: some View {
        let unit = side / 402
        let palette = PlayerAmbience.shared.palette, depth = palette.depth
        let radius = 163 * unit
        let center = CGPoint(x: 188 * unit, y: 208 * unit)
        ZStack {
            PlayerLookGlow(radius: 236 * unit).position(center)
            ZStack {
                Circle().fill(RadialGradient(
                    stops: [
                        .init(color: palette.main.color(luminance: 0.060 * depth), location: 0),
                        .init(color: palette.main.color(luminance: 0.018 * depth), location: 0.62),
                        .init(color: palette.main.color(luminance: 0.036 * depth), location: 0.96),
                        .init(color: palette.main.color(luminance: 0.130 * depth), location: 1)
                    ],
                    center: .center, startRadius: 0, endRadius: radius
                ))
                // Shadows belong to what stands still, so they are not redrawn on every turn.
                .shadow(color: .black.opacity(0.5), radius: 22, y: 16)
                PlayerGrooves()
                PlayerSheen(color: palette.main.color(luminance: 0.7, gray: 0.25))
                    .mask { Circle().strokeBorder(.black, lineWidth: radius * 0.60) }
                PlayerPlatter(isSpinning: player.state.playbackState == .playing) {
                    picture
                        .frame(width: 124 * unit, height: 124 * unit)
                        .clipShape(Circle())
                        .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1) }
                }
                Circle().fill(palette.main.color(luminance: 0.014 * depth))
                    .overlay { Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1) }
                    .frame(width: 12 * unit, height: 12 * unit)
                Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1)
            }
            .frame(width: radius * 2, height: radius * 2)
            .position(center)
            PlayerTonearm(player: player, unit: unit, center: center, radius: radius)
        }
    }
}

private struct PlayerTonearm: View {
    let player: PlayerService
    let unit: CGFloat
    let center: CGPoint
    let radius: CGFloat

    private var isOnRecord: Bool {
        switch player.state.playbackState {
        case .playing, .paused, .buffering, .ready: true
        default: false
        }
    }

    var body: some View {
        let state = player.state
        let isDown = isOnRecord && state.playbackState != .paused
        let pivot = CGPoint(x: 356 * unit, y: 50 * unit)
        let length = 208 * unit
        let progress = min(1, max(0, state.progress))
        // From the outer groove to the last one, or beside the record.
        let reach = isOnRecord ? radius * (0.93 - 0.50 * progress) : radius * 1.12
        let width = length + 46 * unit
        arm(length: length / unit)
            .frame(width: width, height: 60 * unit)
            .rotationEffect(angle(from: pivot, length: length, reach: reach), anchor: UnitPoint(x: 34 * unit / width, y: 0.5))
            .position(x: pivot.x + width / 2 - 34 * unit, y: pivot.y)
            .shadow(color: .black.opacity(0.45), radius: isDown ? 4 : 9, x: isDown ? 1 : 5, y: isDown ? 6 : 15)
            .animation(.easeInOut(duration: 0.55), value: reach)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: isDown)
    }

    /// The angle that puts the needle this far from the middle of the record.
    private func angle(from pivot: CGPoint, length: CGFloat, reach: CGFloat) -> Angle {
        let dx = center.x - pivot.x, dy = center.y - pivot.y
        let distance = hypot(dx, dy)
        let cosine = (distance * distance + length * length - reach * reach) / (2 * distance * length)
        return .radians(Double(atan2(dy, dx) - acos(min(1, max(-1, cosine)))))
    }

    private func arm(length: CGFloat) -> some View {
        Canvas { context, size in
            context.translateBy(x: 34 * unit, y: size.height / 2)
            context.scaleBy(x: unit, y: unit)
            func gray(_ white: Double) -> GraphicsContext.Shading { .color(Color(white: white)) }
            context.fill(Path(roundedRect: CGRect(x: -34, y: -7.5, width: 26, height: 15), cornerRadius: 4), with: gray(0.34))
            context.fill(
                Path(roundedRect: CGRect(x: -10, y: -2.2, width: length - 8, height: 4.4), cornerRadius: 2.2),
                with: .linearGradient(Gradient(colors: [Color(white: 0.99), Color(white: 0.80), Color(white: 0.57)]), startPoint: CGPoint(x: 0, y: -2.2), endPoint: CGPoint(x: 0, y: 2.2))
            )
            var head = context
            head.translateBy(x: length - 14, y: 0)
            head.rotate(by: .degrees(-14))
            head.fill(Path(roundedRect: CGRect(x: -12, y: -6.5, width: 34, height: 13), cornerRadius: 3.5), with: gray(0.93))
            head.fill(Path(ellipseIn: CGRect(x: 8.8, y: -4.2, width: 8.4, height: 8.4)), with: .color(.playerAmber))
            context.fill(Path(ellipseIn: CGRect(x: -17, y: -17, width: 34, height: 34)), with: gray(0.90))
            context.stroke(Path(ellipseIn: CGRect(x: -16.5, y: -16.5, width: 33, height: 33)), with: .color(.white.opacity(0.8)), lineWidth: 1)
            context.fill(Path(ellipseIn: CGRect(x: -8, y: -8, width: 16, height: 16)), with: gray(0.61))
        }
    }
}

// MARK: - Orbit

/// The dot circles the cover once per song, lighting the bars it has passed.
private struct PlayerOrbitLook: View {
    let picture: PlayerLookPicture
    let player: PlayerService
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let unit = side / 402
        let center = CGPoint(x: 201 * unit, y: 206 * unit)
        let isPlaying = player.state.playbackState == .playing
        let bars = Self.bars(for: player.state.currentVideo?.id.videoID ?? "")
        let lit = PlayerAccent(PlayerAmbience.shared.palette, .dark).top
        ZStack {
            PlayerLookGlow(radius: 230 * unit, strength: 0.7).position(center)
            picture
                .frame(width: 208 * unit, height: 208 * unit)
                .clipShape(Circle())
                .playerEdge(Circle(), strength: 0.8)
                .shadow(color: .black.opacity(0.45), radius: 20, y: 12)
                .scaleEffect(isPlaying || reduceMotion ? 1 : 0.94)
                .animation(.spring(response: 0.45, dampingFraction: 0.72), value: isPlaying)
                .position(center)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying || reduceMotion)) { timeline in
                let progress = min(1, max(0, player.state.progress))
                let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                Canvas { context, _ in
                    context.translateBy(x: center.x, y: center.y)
                    context.scaleBy(x: unit, y: unit)
                    Self.draw(bars, progress: progress, time: reduceMotion ? 0 : time, lit: lit, in: context)
                }
            }
        }
    }

    /// Bar lengths that are always the same for the same song.
    private static func bars(for id: String) -> [Double] {
        var seed = id.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1.value) }
        let phase = Double(seed % 628) / 100
        return (0..<96).map { index in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let random = Double(seed >> 33) / Double(1 << 31)
            let wave = abs(sin(Double(index) * 0.21 + phase) + sin(Double(index) * 0.53)) / 2
            return pow(0.5 * random + 0.5 * wave, 1.3)
        }
    }

    private static func draw(_ bars: [Double], progress: Double, time: Double, lit: Color, in context: GraphicsContext) {
        let track = 121.0
        context.stroke(Path(ellipseIn: CGRect(x: -track, y: -track, width: track * 2, height: track * 2)), with: .color(.white.opacity(0.22)), lineWidth: 1.2)
        for (index, bar) in bars.enumerated() {
            let share = Double(index) / Double(bars.count)
            let sway = 0.80 + 0.20 * sin(time * 4.2 + Double(index) * 0.9) * sin(time * 1.7 + Double(index) * 0.23)
            let start = 134.0, end = start + 8 + 30 * bar * sway
            let angle = share * 2 * .pi - .pi / 2
            var line = Path()
            line.move(to: CGPoint(x: cos(angle) * start, y: sin(angle) * start))
            line.addLine(to: CGPoint(x: cos(angle) * end, y: sin(angle) * end))
            context.stroke(line, with: .color(share <= progress ? lit : .white.opacity(0.26)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        let angle = progress * 2 * .pi - .pi / 2
        let dot = CGPoint(x: cos(angle) * track, y: sin(angle) * track)
        for (radius, opacity) in [(13.0, 0.28), (7.0, 1.0)] {
            context.fill(Path(ellipseIn: CGRect(x: dot.x - radius, y: dot.y - radius, width: radius * 2, height: radius * 2)), with: .color(.playerAmber.opacity(opacity)))
        }
    }
}

// MARK: - Poster

/// The cover edge to edge, melting into the page below.
struct PlayerPosterBackdrop: View {
    let image: Image
    var isLetterboxed: Bool

    var body: some View {
        PlayerLookPicture(image: image, isLetterboxed: isLetterboxed)
            .overlay(alignment: .top) {
                // Keeps the clock readable on bright covers.
                LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130)
            }
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.58), .init(color: .black.opacity(0.55), location: 0.78), .init(color: .clear, location: 0.98)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .offset(x: PlayerLookStore.shared.pull)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Tape

/// A cassette in front of its case. The reels wind from one side to the other,
/// and the dot sits where the play head touches the tape.
private struct PlayerTapeLook: View {
    let picture: PlayerLookPicture
    let player: PlayerService
    let side: CGFloat
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        let unit = side / 402
        ZStack {
            PlayerLookGlow(radius: 250 * unit, strength: 0.5).position(x: 201 * unit, y: 203 * unit)
            picture
                .frame(width: 226 * unit, height: 226 * unit)
                .clipShape(RoundedRectangle(cornerRadius: 8 * unit, style: .continuous))
                .playerEdge(RoundedRectangle(cornerRadius: 8 * unit, style: .continuous), strength: 0.7)
                .shadow(color: .black.opacity(0.4), radius: 18, y: 12)
                .rotationEffect(.degrees(-4))
                .position(x: 201 * unit, y: 133 * unit)
            cassette(unit)
                .frame(width: 336 * unit, height: 212 * unit)
                .rotationEffect(.degrees(3))
                .position(x: 201 * unit, y: 260 * unit)
        }
    }

    private func cassette(_ unit: CGFloat) -> some View {
        let palette = PlayerAmbience.shared.palette
        let ink = palette.main.color(luminance: 0.018)
        let isPlaying = player.state.playbackState == .playing
        let video = player.state.currentVideo
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.scaleBy(x: unit, y: unit)
                Self.drawShell(palette, in: context)
            }
            .shadow(color: .black.opacity(0.5), radius: 18, y: 14)
            VStack(alignment: .leading, spacing: 1 * unit) {
                PlayerName(video?.songTitle(using: appEnvironment?.deArrowBrandingProvider) ?? "")
                    .font(.system(size: 17 * unit, weight: .heavy).width(.expanded))
                PlayerName(video?.songArtist ?? "")
                    .font(.system(size: 11.5 * unit, weight: .semibold)).opacity(0.75)
            }
            .lineLimit(1)
            .foregroundStyle(ink)
            .frame(width: 226 * unit, alignment: .leading)
            .offset(x: 38 * unit, y: 29 * unit)
            Text(verbatim: "A")
                .font(.system(size: 15 * unit, weight: .heavy))
                .foregroundStyle(ink)
                .offset(x: 284 * unit, y: 30 * unit)
            PlayerTapeWindow(player: player, unit: unit)
            ForEach([107.0, 229.0], id: \.self) { x in
                PlayerPlatter(isSpinning: isPlaying, period: -3.2) { hub(palette, unit) }
                    .frame(width: 40 * unit, height: 40 * unit)
                    .position(x: x * unit, y: 100 * unit)
            }
            Rectangle().fill(.white.opacity(0.08))
                .frame(width: 180 * unit, height: 20 * unit)
                .offset(x: 78 * unit, y: 76 * unit)
            Circle().fill(Color.playerAmber)
                .frame(width: 12 * unit, height: 12 * unit)
                .shadow(color: .playerAmber.opacity(isPlaying ? 0.9 : 0.3), radius: isPlaying ? 10 : 4)
                .position(x: 168 * unit, y: 205 * unit)
        }
    }

    private func hub(_ palette: PlayerPalette, _ unit: CGFloat) -> some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: unit, y: unit)
            let light = GraphicsContext.Shading.color(palette.main.color(luminance: 0.8, gray: 0.22))
            context.fill(Path(ellipseIn: CGRect(x: -19, y: -19, width: 38, height: 38)), with: light)
            context.fill(Path(ellipseIn: CGRect(x: -13, y: -13, width: 26, height: 26)), with: .color(palette.main.color(luminance: 0.016)))
            for tooth in 0..<6 {
                var turned = context
                turned.rotate(by: .degrees(Double(tooth) * 60))
                turned.fill(Path(roundedRect: CGRect(x: -2, y: -14, width: 4, height: 6), cornerRadius: 1), with: light)
            }
        }
    }

    private static func drawShell(_ palette: PlayerPalette, in context: GraphicsContext) {
        let width = 336.0, height = 212.0
        func main(_ luminance: Double) -> Color { palette.main.color(luminance: luminance) }
        let shell = Path(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerRadius: 15, style: .continuous)
        context.fill(shell, with: .linearGradient(Gradient(colors: [main(0.28), main(0.15), main(0.075)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
        context.stroke(Path(roundedRect: CGRect(x: 0.6, y: 0.6, width: width - 1.2, height: height - 1.2), cornerRadius: 14.5, style: .continuous), with: .color(.white.opacity(0.35)), lineWidth: 1)
        for (x, y) in [(13.0, 13.0), (width - 13, 13), (13, height - 13), (width - 13, height - 13)] {
            context.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)), with: .color(.black.opacity(0.35)))
            context.fill(Path(CGRect(x: x - 2, y: y - 0.5, width: 4, height: 1)), with: .color(.white.opacity(0.4)))
        }

        // Paper label with two stripes.
        var label = context
        label.clip(to: Path(roundedRect: CGRect(x: 24, y: 20, width: width - 48, height: 128), cornerRadius: 9, style: .continuous))
        label.fill(Path(CGRect(x: 24, y: 20, width: width - 48, height: 128)), with: .color(palette.side.color(luminance: 0.80, gray: 0.22)))
        label.fill(Path(CGRect(x: 24, y: 131, width: width - 48, height: 6)), with: .color(main(0.28)))
        label.fill(Path(CGRect(x: 24, y: 140, width: width - 48, height: 3)), with: .color(main(0.28).opacity(0.5)))

        // Window frame, then the ridge where the head meets the tape.
        context.fill(Path(roundedRect: CGRect(x: 62, y: 74, width: 212, height: 52), cornerRadius: 26), with: .color(main(0.045)))
        var ridge = Path()
        ridge.addLines([CGPoint(x: 66, y: height), CGPoint(x: 78, y: 164), CGPoint(x: 258, y: 164), CGPoint(x: 270, y: height)])
        ridge.closeSubpath()
        context.fill(ridge, with: .color(.black.opacity(0.18)))
        context.stroke(ridge, with: .color(.white.opacity(0.18)), lineWidth: 1)
        for x in [104.0, 232.0] { context.fill(Path(ellipseIn: CGRect(x: x - 6, y: 184, width: 12, height: 12)), with: .color(.black.opacity(0.45))) }
        for x in [138.0, 189.0] { context.fill(Path(roundedRect: CGRect(x: x, y: 184, width: 9, height: 9), cornerRadius: 2), with: .color(.black.opacity(0.45))) }
    }
}

/// The tape itself. It leaves one reel and gathers on the other.
private struct PlayerTapeWindow: View {
    let player: PlayerService
    let unit: CGFloat

    var body: some View {
        let progress = min(1, max(0, player.state.progress))
        Canvas { context, _ in
            context.scaleBy(x: unit, y: unit)
            let window = Path(roundedRect: CGRect(x: 78, y: 76, width: 180, height: 48), cornerRadius: 9)
            context.fill(window, with: .color(Color(white: 0.03)))
            context.clip(to: window)
            for (x, radius) in [(107.0, 24 + 30 * (1 - progress)), (229.0, 24 + 30 * progress)] {
                let reel = Path(ellipseIn: CGRect(x: x - radius, y: 100 - radius, width: radius * 2, height: radius * 2))
                context.fill(reel, with: .color(Color(white: 0.10)))
                context.stroke(reel, with: .color(.white.opacity(0.14)), lineWidth: 1)
            }
        }
    }
}
