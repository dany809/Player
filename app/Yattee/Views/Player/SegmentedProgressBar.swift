//
//  SegmentedProgressBar.swift
//  Yattee
//
//  Progress bar with visual chapter segments separated by gaps.
//

import SwiftUI

/// A progress bar that displays chapter boundaries as visual segments with gaps.
/// When no chapters are available, renders as a single continuous bar.
struct SegmentedProgressBar: View {
    let chapters: [VideoChapter]
    let duration: TimeInterval
    let currentTime: TimeInterval
    let bufferedTime: TimeInterval
    let height: CGFloat
    let gapWidth: CGFloat
    let playedColor: Color
    let bufferedColor: Color
    let backgroundColor: Color

    /// Progress as a fraction (0-1).
    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    /// Buffered progress as a fraction (0-1).
    private var bufferedProgress: Double {
        guard duration > 0 else { return 0 }
        return min(bufferedTime / duration, 1)
    }

    var body: some View {
        let _ = PerfCounter.body("SegmentedProgressBar")
        GeometryReader { geometry in
            if chapters.count >= 2 {
                segmentedBar(geometry: geometry)
            } else {
                singleBar(geometry: geometry)
            }
        }
        .frame(height: height)
    }

    // MARK: - Single Bar (No Chapters)

    @ViewBuilder
    private func singleBar(geometry: GeometryProxy) -> some View {
        ZStack(alignment: .leading) {
            // Background
            Rectangle()
                .fill(backgroundColor)

            // Buffered
            Rectangle()
                .fill(bufferedColor)
                .frame(width: geometry.size.width * bufferedProgress)

            // Played
            Rectangle()
                .fill(playedColor)
                .frame(width: geometry.size.width * progress)
        }
    }

    // MARK: - Segmented Bar (With Chapters)

    @ViewBuilder
    private func segmentedBar(geometry: GeometryProxy) -> some View {
        let totalGapWidth = CGFloat(chapters.count - 1) * gapWidth
        let availableWidth = geometry.size.width - totalGapWidth

        HStack(spacing: gapWidth) {
            ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                let segmentWidth = segmentWidth(for: chapter, index: index, availableWidth: availableWidth)
                let chapterEnd = nextChapterStart(after: index)

                // Fractions are clamped here, so only the chapter under the
                // playhead (or buffer edge) gets new inputs on a time update.
                ChapterSegmentView(
                    chapter: chapter,
                    nextChapterStart: chapterEnd,
                    playedProgress: fraction(of: currentTime, from: chapter.startTime, to: chapterEnd),
                    bufferedProgress: fraction(of: bufferedTime, from: chapter.startTime, to: chapterEnd),
                    playedColor: playedColor,
                    bufferedColor: bufferedColor,
                    backgroundColor: backgroundColor
                )
                .equatable()
                .frame(width: segmentWidth, height: height)
            }
        }
    }

    // MARK: - Helpers

    private func segmentWidth(for chapter: VideoChapter, index: Int, availableWidth: CGFloat) -> CGFloat {
        guard duration > 0 else { return 0 }

        let chapterEnd = nextChapterStart(after: index)
        let chapterDuration = chapterEnd - chapter.startTime
        let proportion = chapterDuration / duration

        return max(1, availableWidth * proportion) // Minimum 1pt width
    }

    private func nextChapterStart(after index: Int) -> TimeInterval {
        if index < chapters.count - 1 {
            return chapters[index + 1].startTime
        }
        return duration
    }

    /// How far `time` is through the range, clamped to 0-1.
    private func fraction(of time: TimeInterval, from start: TimeInterval, to end: TimeInterval) -> Double {
        let length = end - start
        guard length > 0 else { return 0 }
        return min(max((time - start) / length, 0), 1)
    }

}

// MARK: - Chapter Segment View

/// A single chapter segment within the progress bar.
private struct ChapterSegmentView: View, Equatable {
    let chapter: VideoChapter
    let nextChapterStart: TimeInterval
    /// How much of this chapter has been played (0-1).
    let playedProgress: Double
    /// How much of this chapter has been buffered (0-1).
    let bufferedProgress: Double
    let playedColor: Color
    let bufferedColor: Color
    let backgroundColor: Color

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.chapter.id == rhs.chapter.id
            && lhs.chapter.startTime == rhs.chapter.startTime
            && lhs.nextChapterStart == rhs.nextChapterStart
            && lhs.playedProgress == rhs.playedProgress
            && lhs.bufferedProgress == rhs.bufferedProgress
            && lhs.playedColor == rhs.playedColor
            && lhs.bufferedColor == rhs.bufferedColor
            && lhs.backgroundColor == rhs.backgroundColor
    }

    var body: some View {
        let _ = PerfCounter.body("ChapterSegmentView")
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                // Background
                Rectangle()
                    .fill(backgroundColor)

                // Buffered
                Rectangle()
                    .fill(bufferedColor)
                    .frame(width: geometry.size.width * bufferedProgress)

                // Played
                Rectangle()
                    .fill(playedColor)
                    .frame(width: geometry.size.width * playedProgress)
            }
        }
    }

}

// MARK: - Preview

#Preview("With Chapters") {
    VStack(spacing: 20) {
        SegmentedProgressBar(
            chapters: [
                VideoChapter(title: "Intro", startTime: 0, endTime: 60),
                VideoChapter(title: "Topic A", startTime: 60, endTime: 180),
                VideoChapter(title: "Topic B", startTime: 180, endTime: 400),
                VideoChapter(title: "Outro", startTime: 400, endTime: 600),
            ],
            duration: 600,
            currentTime: 150,
            bufferedTime: 300,
            height: 4,
            gapWidth: 2,
            playedColor: .red,
            bufferedColor: .white.opacity(0.5),
            backgroundColor: .white.opacity(0.3)
        )
        .frame(width: 300)

        SegmentedProgressBar(
            chapters: [],
            duration: 600,
            currentTime: 150,
            bufferedTime: 300,
            height: 4,
            gapWidth: 2,
            playedColor: .red,
            bufferedColor: .white.opacity(0.5),
            backgroundColor: .white.opacity(0.3)
        )
        .frame(width: 300)
    }
    .padding()
    .background(Color.black)
}
