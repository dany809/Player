//
//  PlayerKaraoke.swift
//  Player
//
//  Lyrics that light up word by word, with the amber dot hopping along on top.
//  Presentation only.
//

import SwiftUI
import UIKit

/// The playback time between the player's own updates, so words light up smoothly.
@MainActor
final class PlayerSongClock {
    private var reported = -1.0
    private var reportedAt = Date.distantPast
    private var shown = 0.0

    func time(of state: PlayerState, at date: Date) -> Double {
        let now = state.untrackedCurrentTime
        if now != reported {
            reported = now
            reportedAt = date
        }
        let guess = now + min(0.6, max(0, date.timeIntervalSince(reportedAt))) * state.rate.rawValue
        // A late report must not take a word back. A jump must.
        shown = abs(guess - shown) < 0.3 ? max(guess, shown) : guess
        return shown
    }

    /// Forgets the last report, so that a long pause doesn't count as playing.
    func rest() { reported = -1 }
}

/// Tells the renderer which word a piece of text belongs to.
private struct PlayerWordMark: TextAttribute {
    let index: Int
}

/// Draws a line in its quiet color, then the words that have been sung on top.
private struct PlayerKaraokeRenderer: TextRenderer {
    let words: [PlayerLyricWord]
    var time: Double
    /// How visible words are before they are sung.
    var dim: Double
    /// 0 while the line waits, 1 while it is sung.
    var light: Double
    var dotSize: CGFloat = 0
    var dotRim: Color?

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(light, dim) }
        set {
            light = newValue.first
            dim = newValue.second
        }
    }

    /// Room at the sides, as little as possible.
    var slack: CGFloat = 0

    /// Room above for the dot. None at the sides, because iOS would break and
    /// align the lines as if the text were that much wider than the page.
    var displayPadding: EdgeInsets { EdgeInsets(top: 40, leading: slack, bottom: 40, trailing: slack) }

    private struct Frame {
        var rect: CGRect
        /// The top of the capital letters.
        var top: CGFloat
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if dim > 0 {
            var quiet = context
            quiet.opacity = dim
            for line in layout { quiet.draw(line) }
        }
        guard light > 0.01 else { return }

        var frames: [Int: Frame] = [:]
        for line in layout {
            for run in line {
                guard let index = run[PlayerWordMark.self]?.index else { continue }
                let bounds = run.typographicBounds
                let rect = bounds.rect
                let top = rect.minY + bounds.ascent * 0.26
                if let known = frames[index] {
                    frames[index] = Frame(rect: known.rect.union(rect), top: min(known.top, top))
                } else {
                    frames[index] = Frame(rect: rect, top: top)
                }
            }
        }

        var sung = context
        sung.opacity = light
        for line in layout {
            for run in line {
                guard let index = run[PlayerWordMark.self]?.index, words.indices.contains(index) else { continue }
                let word = words[index]
                if time >= word.end {
                    sung.draw(run)
                } else if time > word.start, let frame = frames[index] {
                    let share = (time - word.start) / max(0.01, word.end - word.start)
                    sung.drawLayer { part in
                        Self.reveal(frame.rect, share: share, fromRight: word.isRightToLeft, in: &part)
                        part.draw(run)
                    }
                }
            }
        }
        drawDot(frames, in: context)
    }

    /// Shows the sung part of a word, with a soft edge.
    private static func reveal(_ rect: CGRect, share: Double, fromRight: Bool, in context: inout GraphicsContext) {
        let soft = min(14, rect.width * 0.35)
        let reach = (rect.width + soft * 2) * share
        let edge = fromRight ? rect.maxX + soft - reach : rect.minX - soft + reach
        let area = rect.insetBy(dx: -30, dy: -30)
        context.clipToLayer { mask in
            mask.fill(Path(area), with: .linearGradient(
                Gradient(colors: fromRight ? [.clear, .black] : [.black, .clear]),
                startPoint: CGPoint(x: edge - soft, y: 0), endPoint: CGPoint(x: edge + soft, y: 0)
            ))
        }
    }

    // MARK: Dot

    private func drawDot(_ frames: [Int: Frame], in context: GraphicsContext) {
        guard dotSize > 0, let place = dotPlace(frames) else { return }
        var context = context
        context.opacity = light * place.opacity
        let rect = CGRect(x: place.point.x - dotSize / 2, y: place.point.y - dotSize / 2, width: dotSize, height: dotSize)
        if let dotRim {
            context.fill(Path(ellipseIn: rect.insetBy(dx: -1.5, dy: -1.5)), with: .color(dotRim))
        } else {
            context.addFilter(.shadow(color: .playerAmber.opacity(0.85), radius: dotSize * 0.7))
        }
        context.fill(Path(ellipseIn: rect), with: .color(.playerAmber))
    }

    /// The dot rests on the word being sung, and hops so that it lands on the
    /// next one just as that word starts.
    private func dotPlace(_ frames: [Int: Frame]) -> (point: CGPoint, opacity: Double)? {
        guard let first = words.first, let last = words.last else { return nil }
        func landing(_ index: Int) -> CGPoint? {
            frames[index].map { CGPoint(x: $0.rect.midX, y: $0.top - dotSize / 2 - 3) }
        }
        if time < first.start {
            guard let ground = landing(0) else { return nil }
            let wait = min(1, (first.start - time) / 0.3)
            return (CGPoint(x: ground.x, y: ground.y - 18 * wait), 1 - wait)
        }
        guard let index = words.lastIndex(where: { $0.start <= time }), let here = landing(index) else { return nil }
        guard index + 1 < words.count, let there = landing(index + 1) else {
            // The line is over: the dot lifts off.
            let after = min(1, max(0, (time - last.end) / 0.35))
            return (CGPoint(x: here.x, y: here.y - 16 * after), 1 - after)
        }
        let gap = max(0.05, words[index + 1].start - words[index].start)
        let hop = min(gap, 0.42)
        let share = min(1, max(0, 1 - (words[index + 1].start - time) / hop))
        let height = min(20, 7 + abs(there.x - here.x) * 0.07)
        return (
            CGPoint(x: here.x + (there.x - here.x) * share, y: here.y + (there.y - here.y) * share - height * 4 * share * (1 - share)),
            1
        )
    }
}

/// One line of lyrics. Give it a font and a foreground style like any text.
struct PlayerKaraokeText: View {
    let line: PlayerLyricLine
    let state: PlayerState
    var isActive: Bool
    /// How visible the line is while it waits, and its words before they are sung.
    var dim = 0.4
    var glow: Color?
    var glowRadius: CGFloat = 12
    var dotSize: CGFloat = 9
    var dotRim: Color?
    /// In some sizes iOS says that a line fits, and breaks one in seven when it draws it, with
    /// no room for the second half. One point more at each side is enough to draw it whole.
    var slack: CGFloat = 0
    @State private var clock = PlayerSongClock()
    /// Whether the line is on the screen. Nobody sees the light run through one that was scrolled away.
    @State private var isSeen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPlaying = state.playbackState == .playing
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !isActive || !isPlaying || !isSeen)) { timeline in
            let now = time(at: timeline.date, isPlaying: isPlaying)
            // The quiet words, the sung ones and the dot are one drawing. Words that
            // were a layer of their own came after the line while that moved, and
            // showed twice.
            Self.words(of: line)
                .textRenderer(PlayerKaraokeRenderer(
                    words: line.words, time: now, dim: dim, light: isActive ? 1 : 0,
                    dotSize: reduceMotion ? 0 : dotSize, dotRim: dotRim, slack: slack
                ))
                .background {
                    // The light around them needs a layer, to spill past the text. It is
                    // only a blur, in which no word can be read.
                    if isActive, let glow {
                        Self.words(of: line)
                            .textRenderer(PlayerKaraokeRenderer(words: line.words, time: now, dim: 0, light: 1))
                            .foregroundStyle(glow)
                            .blur(radius: glowRadius * 0.5)
                            // Comes when the line has settled, and leaves at once
                            .transition(.asymmetric(
                                insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.35)), removal: .opacity.animation(.easeIn(duration: 0.12))
                            ))
                    }
                }
                .animation(.easeOut(duration: 0.35), value: isActive)
                .animation(.easeOut(duration: 0.35), value: dim)
        }
        .background {
            if isActive {
                Color.clear.onGeometryChange(for: Bool.self) { place in
                    guard let window = place.bounds(of: .scrollView) else { return true }
                    return window.insetBy(dx: 0, dy: -40).intersects(CGRect(origin: .zero, size: place.size))
                } action: { isSeen = $0 }
            }
        }
        // Moves as one piece.
        .geometryGroup()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.text)
    }

    private func time(at date: Date, isPlaying: Bool) -> Double {
        // A line that has passed fades out with all its words lit.
        guard isActive else { return .greatestFiniteMagnitude }
        guard isPlaying else {
            clock.rest()
            return state.currentTime
        }
        return clock.time(of: state, at: date)
    }

    /// The words by themselves, which break into rows in the same places.
    static func words(of line: PlayerLyricLine) -> Text {
        guard !line.words.isEmpty else { return Text(verbatim: line.text) }
        return line.words.enumerated().reduce(Text(verbatim: "")) { text, item in
            let isLast = item.offset == line.words.count - 1
            return text + Text(verbatim: item.element.text).customAttribute(PlayerWordMark(index: item.offset))
                + Text(verbatim: item.element.hasSpace && !isLast ? " " : "")
        }
    }
}
