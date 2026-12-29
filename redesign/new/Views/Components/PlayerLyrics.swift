//
//  PlayerLyrics.swift
//  Player
//
//  Lyrics: loading, the line shown on Now Playing, and the full screen.
//  Words come from LRCLIB (lrclib.net), a free community database. Only the
//  song title, artist and length are sent.
//

import SwiftUI
#if os(iOS)
import UIKit

// MARK: - Loading

enum PlayerLyricsService {
    private struct RequestFailed: Error {}

    static func fetch(title: String, channel: String, duration: Double) async throws -> PlayerLyrics {
        let names = Array(PlayerLyricsMatcher.names(title: title, channel: channel).prefix(3))
        guard let first = names.first else { return .missing }
        let variant = PlayerLyricsMatcher.isVariant(title)

        // An exact lookup first: it is quicker and lighter for the server.
        var fallback: PlayerLyrics?
        if duration > 0, let exact: PlayerLyricsRecord = try await get("get", [
            "track_name": first.song, "artist_name": first.artist, "duration": String(Int(duration.rounded()))
        ]) {
            let found = PlayerLyricsMatcher.best(in: [exact], for: names, duration: duration, isVariant: variant)
            if case .synced = found { return found ?? .missing }
            fallback = found
        }
        for name in names {
            let records: [PlayerLyricsRecord] = try await get("search", [
                "track_name": PlayerLyricsMatcher.searchTitle(name.song), "artist_name": name.artist
            ]) ?? []
            if let found = PlayerLyricsMatcher.best(in: records, for: names, duration: duration, isVariant: variant) { return found }
        }
        return fallback ?? .missing
    }

    /// Nil means the server has no such song.
    private static func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T? {
        var components = URLComponents(string: "https://lrclib.net/api/" + path)
        components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, which servers read as a space.
        let encoded = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encoded
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Player/5.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 404: return nil
        default: throw RequestFailed()
        }
    }
}

/// Lyrics of the current song, shared by Now Playing and the lyrics screen.
@MainActor @Observable
final class PlayerLyricsStore {
    static let shared = PlayerLyricsStore()

    enum Status: Equatable {
        case loading
        case loaded(PlayerLyrics)
        case failed
    }

    private(set) var videoID: String?
    private(set) var status: Status = .loading
    @ObservationIgnored private var cache: [String: PlayerLyrics] = [:]

    func status(for video: Video) -> Status {
        videoID == video.id.videoID ? status : .loading
    }

    func load(_ video: Video, duration: Double) async {
        let id = video.id.videoID
        if let known = cache[id] {
            videoID = id
            status = .loaded(known)
            return
        }
        videoID = id
        status = .loading
        do {
            let found = try await PlayerLyricsService.fetch(title: video.title, channel: video.author.name, duration: duration)
            if cache.count > 100 { cache.removeAll() }
            // Without a real length the timing was never checked, so ask again next time.
            if duration > 0 { cache[id] = found }
            if videoID == id { status = .loaded(found) }
        } catch {
            if videoID == id, !Task.isCancelled { status = .failed }
        }
    }
}

private extension View {
    /// Loads lyrics once the player knows how long the song is.
    func loadsLyrics(for player: PlayerService, attempt: Int = 0) -> some View {
        let state = player.state
        let length = state.duration.isFinite && state.duration > 0 ? state.duration : 0
        return task(id: "\(state.currentVideo?.id.videoID ?? "")|\(length > 0)|\(attempt)") {
            guard let video = state.currentVideo else { return }
            if length == 0 {
                // Playback comes first. Fall back to the listed length after a while.
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
            }
            await PlayerLyricsStore.shared.load(video, duration: length > 0 ? length : video.duration)
        }
    }
}

/// Follows the clock and reports line changes, so only this redraws with time.
private struct PlayerLyricClock: View {
    let state: PlayerState
    let lines: [PlayerLyricLine]
    @Binding var active: Int?

    var body: some View {
        let now = PlayerLyricsMatcher.activeLine(in: lines, at: state.currentTime)
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: now, initial: true) { _, line in active = line }
            .accessibilityHidden(true)
    }
}

// MARK: - Now Playing strip

/// The line being sung, under the controls. Tap or swipe up for the full screen.
struct PlayerLyricStrip: View {
    let player: PlayerService
    let video: Video
    let open: () -> Void
    @State private var store = PlayerLyricsStore.shared
    @State private var active: Int?

    var body: some View {
        Button(action: open) {
            content
                .frame(maxWidth: .infinity, minHeight: hasWords ? 58 : 22, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PlayerPressStyle(scale: 0.98))
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.translation.height < -40, abs(value.translation.width) < 60 { open() }
        })
        .loadsLyrics(for: player)
        .accessibilityLabel("Lyrics")
        .accessibilityHint("Opens the lyrics")
    }

    private var hasWords: Bool {
        switch store.status(for: video) {
        case .loaded(.synced), .loaded(.plain): true
        default: false
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.status(for: video) {
        case .loading:
            quiet("Finding lyrics…")
        case .failed:
            quiet("Couldn’t load lyrics. Tap to try again.")
        case .loaded(.missing):
            quiet("No lyrics for this song yet")
        case .loaded(.instrumental):
            quiet("This one is instrumental")
        case .loaded(.plain(let text)):
            Text(text.split(separator: "\n").prefix(2).joined(separator: "\n"))
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        case .loaded(.synced(let lines)):
            let index = active ?? -1
            let current = lines.indices.contains(index) ? lines[index].text : "♪"
            let next = lines.indices.contains(index + 1) ? lines[index + 1].text : ""
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(Color.playerAmber).frame(width: 7, height: 7)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                VStack(alignment: .leading, spacing: 5) {
                    Text(current).font(.headline).lineLimit(2)
                    if !next.isEmpty {
                        Text(next).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                .id(index)
                .transition(.push(from: .bottom))
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.9), value: index)
            .clipped()
            .background { PlayerLyricClock(state: player.state, lines: lines, active: $active) }
        }
    }

    private func quiet(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "quote.bubble")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Full screen

struct PlayerLyricsView: View {
    let player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = PlayerLyricsStore.shared
    @State private var active: Int?
    @State private var isBrowsing = false
    @State private var browseEnd: Task<Void, Never>?
    @State private var attempt = 0

    private var video: Video? { player.state.currentVideo }

    var body: some View {
        VStack(spacing: 0) {
            header
            words
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 4) {
                PlayerScrubber(player: player, isEnabled: PlayerTransport.canControl(player.state))
                PlayerTransport(player: player, showsModes: false)
                    .padding(.horizontal, 24)
            }
            .padding(.horizontal, 26)
            .padding(.top, 10)
            .padding(.bottom, 4)
        }
        .background { PlayerNowPlayingBackdrop().ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .loadsLyrics(for: player, attempt: attempt)
        .onDisappear { browseEnd?.cancel() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            PlayerArtwork(urls: video?.thumbnailURLsByQuality ?? [], cornerRadius: 8)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(video?.songTitle(using: appEnvironment?.deArrowBrandingProvider) ?? "").font(.headline).lineLimit(1)
                Text(video?.songArtist ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 16, weight: .bold))
                    .frame(width: 44, height: 44)
                    .glassBackground(.regular, in: .circle, fallback: .ultraThinMaterial)
                    .contentShape(Circle())
            }
            .buttonStyle(PlayerPressStyle(scale: 0.88))
            .accessibilityLabel("Close lyrics")
        }
        .padding(.horizontal, 26)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height > 60 { dismiss() }
        })
    }

    // MARK: Words

    @ViewBuilder
    private var words: some View {
        if let video {
            switch store.status(for: video) {
            case .loading:
                ProgressView().controlSize(.large).tint(.white)
            case .failed:
                notice("Couldn’t load lyrics", detail: "Check your connection, then try again.") { attempt += 1 }
            case .loaded(.missing):
                notice("No lyrics yet", detail: "Nobody has added words for this song.")
            case .loaded(.instrumental):
                notice("Instrumental", detail: "This song has no words.")
            case .loaded(.plain(let text)):
                plain(text)
            case .loaded(.synced(let lines)):
                synced(lines)
            }
        } else {
            notice("Nothing is playing", detail: "Play a song to see its lyrics.")
        }
    }

    private func notice(_ title: LocalizedStringKey, detail: LocalizedStringKey, retry: (() -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.playerDisplay(.title2))
            Text(detail).font(.body).foregroundStyle(.secondary)
            if let retry {
                Button("Try again", action: retry)
                    .buttonStyle(PlayerPillStyle())
                    .frame(width: 180)
                    .padding(.top, 12)
            }
        }
        .multilineTextAlignment(.center)
        .padding(32)
    }

    private func plain(_ text: String) -> some View {
        ScrollView {
            Text(text)
                .font(.title2.weight(.semibold))
                .lineSpacing(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 26)
                .padding(.vertical, 28)
        }
        .scrollIndicators(.hidden)
        .mask { edgeFade }
        .environment(\.layoutDirection, PlayerLyricsMatcher.isRightToLeft(text) ? .rightToLeft : .leftToRight)
    }

    private func synced(_ lines: [PlayerLyricLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            isBrowsing = false
                            Task { await player.seek(to: line.time) }
                        } label: {
                            PlayerLyricRow(line: line, distance: distance(to: line.id), isBrowsing: isBrowsing)
                        }
                        .buttonStyle(PlayerPressStyle(scale: 0.98))
                        .id(line.id)
                    }
                }
                .padding(.trailing, 26)
                .padding(.vertical, 200)
            }
            .scrollIndicators(.hidden)
            .mask { edgeFade }
            .onScrollPhaseChange { _, phase in browse(phase) }
            .background { PlayerLyricClock(state: player.state, lines: lines, active: $active) }
            .onAppear { follow(proxy, animated: false) }
            .onChange(of: active) { _, _ in follow(proxy, animated: true) }
            .onChange(of: isBrowsing) { _, browsing in if !browsing { follow(proxy, animated: true) } }
        }
        .environment(\.layoutDirection, PlayerLyricsMatcher.isRightToLeft(lines.first { $0.text != "♪" }?.text ?? "") ? .rightToLeft : .leftToRight)
    }

    private var edgeFade: some View {
        LinearGradient(
            stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private func distance(to id: Int) -> Int { abs(id - (active ?? 0)) + (active == nil ? 1 : 0) }

    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        guard !isBrowsing else { return }
        // The line sits a little above the middle, where reading starts.
        let anchor = UnitPoint(x: 0.5, y: 0.36)
        guard animated, !reduceMotion else {
            proxy.scrollTo(active ?? 0, anchor: anchor)
            return
        }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.88)) { proxy.scrollTo(active ?? 0, anchor: anchor) }
    }

    /// Scrolling by hand pauses following, which resumes after a short rest.
    private func browse(_ phase: ScrollPhase) {
        switch phase {
        case .interacting:
            browseEnd?.cancel()
            isBrowsing = true
        case .idle where isBrowsing:
            browseEnd?.cancel()
            browseEnd = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { isBrowsing = false }
            }
        default:
            break
        }
    }
}

private struct PlayerLyricRow: View {
    let line: PlayerLyricLine
    let distance: Int
    let isBrowsing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        let isActive = distance == 0
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Circle().fill(Color.playerAmber)
                .frame(width: 9, height: 9)
                .scaleEffect(isActive ? 1 : 0.01)
                .opacity(isActive ? 1 : 0)
                .frame(width: 26)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 6 }
            Text(line.text)
                .font(.title.weight(.bold))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(isActive ? 1 : isBrowsing ? 0.6 : max(0.16, 0.44 - Double(distance) * 0.06))
                .scaleEffect(isActive || reduceMotion ? 1 : 0.965, anchor: layoutDirection == .rightToLeft ? .trailing : .leading)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: isActive)
        .animation(.easeOut(duration: 0.3), value: isBrowsing)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
#endif
