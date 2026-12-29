// Lyrics view. Lyrics come from LRCLIB (lrclib.net), a free community database.
import SwiftUI
#if os(iOS)
import UIKit
import CoreImage
import Nuke

enum PlayerArtPalette {
    /// Average artwork color, lifted so it reads as a background tint.
    @MainActor
    static func color(for video: Video?) async -> Color {
        guard let url = video?.thumbnailURLsByQuality.first,
              let image = try? await ImagePipeline.shared.image(for: ImageRequest(url: url)),
              let input = CIImage(image: image),
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                  kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)]),
              let output = filter.outputImage else { return .clear }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &pixel, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                blue: CGFloat(pixel[2]) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(min(1, s * 1.3)), brightness: Double(max(0.45, b)))
    }
}

struct PlayerLyricLine: Identifiable {
    let id: Int
    let time: Double
    let text: String
}

enum PlayerLyrics {
    case synced([PlayerLyricLine])
    case plain(String)
    case none
    case failed
}

private struct LyricsRecord: Decodable {
    let trackName: String?
    let artistName: String?
    let duration: Double?
    let plainLyrics: String?
    let syncedLyrics: String?
}

enum PlayerLyricsService {
    /// Turns a video title and channel name into a likely artist and song name.
    static func songAndArtist(title: String, channel: String) -> (song: String, artist: String) {
        var clean = title.replacingOccurrences(
            of: #"(?i)\s*[\(\[][^\)\]]*(official|video|audio|lyric|visuali[sz]er|remaster|\bhd\b|\b4k\b|\bmv\b)[^\)\]]*[\)\]]"#,
            with: "", options: .regularExpression)
        clean = clean.replacingOccurrences(of: #"(?i)\s+(ft\.?|feat\.?)\s.*$"#, with: "", options: .regularExpression)
        var artist = channel
        for suffix in [" - Topic", "VEVO", " Official"] {
            artist = artist.replacingOccurrences(of: suffix, with: "", options: .caseInsensitive)
        }
        if let dash = clean.range(of: #"\s[-–—]\s"#, options: .regularExpression) {
            artist = String(clean[..<dash.lowerBound])
            clean = String(clean[dash.upperBound...])
        }
        return (clean.trimmingCharacters(in: .whitespaces), artist.trimmingCharacters(in: .whitespaces))
    }

    private static func key(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return String(folded.filter { $0.isLetter || $0.isNumber })
    }

    @MainActor
    static func load(title: String, channel: String, duration: Double) async -> PlayerLyrics {
        let (song, artist) = songAndArtist(title: title, channel: channel)
        guard !key(song).isEmpty, !key(artist).isEmpty else { return .none }
        var components = URLComponents(string: "https://lrclib.net/api/search")
        components?.queryItems = [URLQueryItem(name: "track_name", value: song),
                                  URLQueryItem(name: "artist_name", value: artist)]
        guard let url = components?.url else { return .none }
        do {
            var request = URLRequest(url: url, timeoutInterval: 12)
            request.setValue("Player/5.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .failed }
            let records = try JSONDecoder().decode([LyricsRecord].self, from: data)
            // Strict match: same song and artist. A wrong song is worse than none.
            let matches = records.filter {
                key($0.trackName ?? "") == key(song) && key($0.artistName ?? "").contains(key(artist))
            }
            func gap(_ r: LyricsRecord) -> Double { abs((r.duration ?? 0) - duration) }
            let close = matches.filter { duration <= 0 || gap($0) <= 15 }.sorted { gap($0) < gap($1) }
            // Timing is only trusted when the lengths agree.
            if duration > 0, let timed = close.first(where: { gap($0) <= 3 && !($0.syncedLyrics ?? "").isEmpty }) {
                let lines = parse(timed.syncedLyrics ?? "")
                if !lines.isEmpty { return .synced(lines) }
            }
            if let text = close.compactMap(\.plainLyrics).first(where: { !$0.isEmpty }) { return .plain(text) }
            return .none
        } catch {
            return .failed
        }
    }

    /// Parses "[mm:ss.xx] words" lines.
    static func parse(_ raw: String) -> [PlayerLyricLine] {
        var lines: [PlayerLyricLine] = []
        for row in raw.split(separator: "\n") {
            guard row.hasPrefix("["), let close = row.firstIndex(of: "]") else { continue }
            let stamp = row[row.index(after: row.startIndex)..<close].split(separator: ":")
            guard stamp.count == 2, let minutes = Double(stamp[0]), let seconds = Double(stamp[1]) else { continue }
            let text = row[row.index(after: close)...].trimmingCharacters(in: .whitespaces)
            lines.append(PlayerLyricLine(id: lines.count, time: minutes * 60 + seconds,
                                         text: text.isEmpty ? "♪" : text))
        }
        return lines
    }
}

struct PlayerLyricsView: View {
    let player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lyrics: PlayerLyrics?
    @State private var tint: Color = .clear
    @State private var attempt = 0

    private var video: Video? { player.state.currentVideo }
    /// Wait for the player's real length before matching.
    private var requestID: String {
        "\(video?.id.videoID ?? "")|\(Int(player.state.duration.isFinite ? player.state.duration : 0))|\(attempt)"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            LinearGradient(colors: [tint.opacity(0.75), tint.opacity(0.2)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                controls
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .task(id: requestID) {
            lyrics = nil
            guard let video else { lyrics = PlayerLyrics.none; return }
            let color = await PlayerArtPalette.color(for: video)
            guard !Task.isCancelled else { return }
            tint = color
            let length = player.state.duration > 0 ? player.state.duration : video.duration
            let result = await PlayerLyricsService.load(title: video.title, channel: video.author.name, duration: length)
            guard !Task.isCancelled else { return }
            lyrics = result
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(video?.title ?? "").font(.headline).lineLimit(1)
                Text(video?.author.name ?? "").font(.subheadline).opacity(0.65).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.headline)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .accessibilityLabel("Close lyrics")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var content: some View {
        switch lyrics {
        case nil:
            ProgressView().tint(.white)
        case .some(.synced(let lines)):
            synced(lines)
        case .some(.plain(let text)):
            ScrollView {
                Text(text)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .lineSpacing(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
            }
        case .some(.none):
            message("No lyrics yet", "There are no matching lyrics for this song.")
        case .some(.failed):
            VStack(spacing: 16) {
                message("Couldn’t load lyrics", "Check your connection, then try again.")
                Button("Try again") { attempt += 1 }.buttonStyle(.bordered).tint(.white)
            }
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.system(.title, design: .serif, weight: .semibold))
            Text(detail).opacity(0.65).multilineTextAlignment(.center)
        }
        .padding(32)
    }

    private func synced(_ lines: [PlayerLyricLine]) -> some View {
        let now = player.state.currentTime
        let active = lines.last(where: { $0.time <= now + 0.2 })?.id
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(lines) { line in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            Task { await player.seek(to: line.time) }
                        } label: {
                            Text(line.text)
                                .font(.system(.title, design: .serif, weight: .bold))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .opacity(line.id == active ? 1 : 0.32)
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 160)
            }
            .onAppear { if let active { proxy.scrollTo(active, anchor: .center) } }
            .onChange(of: active) { _, line in
                guard let line else { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.85)) {
                    proxy.scrollTo(line, anchor: .center)
                }
            }
        }
    }

    private var controls: some View {
        let playing = player.state.playbackState == .playing
        return HStack(spacing: 48) {
            Button { Task { await player.playPrevious() } } label: {
                Image(systemName: "backward.fill").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous")
            Button { player.togglePlayPause() } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.largeTitle).frame(width: 64, height: 64)
            }
            .accessibilityLabel(playing ? "Pause" : "Play")
            Button { Task { await player.playNext() } } label: {
                Image(systemName: "forward.fill").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Next")
        }
        .padding(.vertical, 8)
    }
}
#endif
