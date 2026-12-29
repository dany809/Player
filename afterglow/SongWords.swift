//  SongWords.swift
//  Yattee
//
//  On-demand LRCLIB lyrics. The player remains the only clock and seek owner.

#if os(iOS)
import Foundation
import SwiftUI

private actor SongWordsLookup {
    static let shared = SongWordsLookup()
    private let session = URLSession(configuration: .ephemeral)
    private var retryAfter = Date.distantPast

    func find(_ identity: LyricIdentity) async throws -> LyricDocument? {
        guard let url = identity.endpoint else { return nil }
        guard Date() >= retryAfter else { throw URLError(.resourceUnavailable) }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Player v5.0 (https://github.com/dany809/Player)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { return nil }
        if http.statusCode == 429 {
            let seconds = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
            retryAfter = Date().addingTimeInterval(max(1, seconds))
        }
        guard http.statusCode == 200, data.count < 4_000_000 else { throw URLError(.badServerResponse) }
        return identity.select(try JSONDecoder().decode([LyricRecord].self, from: data))
    }
}

struct AfterglowPlayerShell: ViewModifier {
    let player: PlayerService?
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .environment(\.presentSongWords, { showing = true })
            .fullScreenCover(isPresented: $showing) {
                if let player {
                    SongWordsScreen(player: player)
                        .modifier(AfterglowTheme(player: player))
                }
            }
            .onChange(of: player?.state.currentVideo?.id) { _, id in
                if id == nil { showing = false }
            }
    }
}

/// Restrict the gesture to the title and cover. A swipe in the related list
/// still scrolls it, and the sliders retain their own horizontal gestures.
struct SongWordsSwipe: ViewModifier {
    @Environment(\.presentSongWords) private var open
    func body(content: Content) -> some View {
        content.simultaneousGesture(DragGesture(minimumDistance: 26).onEnded { event in
            let movement = event.translation
            if movement.height < -54 && -movement.height > abs(movement.width) * 1.65 { open?() }
        })
    }
}

struct SongWordsButton: View {
    @Environment(\.presentSongWords) private var open

    var body: some View {
        Button { open?() } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.up").font(.caption.bold())
                Text("Lyrics").font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.primary.opacity(0.065), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(SongWordsSwipe())
        .accessibilityHint("Open full-screen lyrics")
    }
}

private struct SongWordsScreen: View {
    let player: PlayerService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.afterglow) private var palette
    @Environment(\.appEnvironment) private var environment

    var body: some View {
        ZStack {
            palette.night.ignoresSafeArea()
            if let video = player.state.currentVideo {
                let length = player.state.duration > 0 ? player.state.duration : video.duration
                let identity = LyricIdentity(title: video.title, artist: video.author.name,
                                             duration: length.rounded())
                let isPrivate = environment?.settingsManager.incognitoModeEnabled == true
                VStack(spacing: 0) {
                    header(video)
                    if isPrivate {
                        unavailable("No lyrics yet", reason: "Lyrics lookup is off in private mode.")
                    } else if let identity, !player.state.isLive, !video.isLive {
                        SongWordsBody(player: player, videoID: video.id, identity: identity)
                            .id(LookupID(videoID: video.id, identity: identity))
                    } else {
                        unavailable("No lyrics yet", reason: "There isn’t a reliable match for this track.")
                    }
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        .accessibilityAction(.escape) { dismiss() }
    }

    private struct LookupID: Hashable {
        let videoID: VideoID
        let identity: LyricIdentity
    }

    private func header(_ video: Video) -> some View {
        HStack(spacing: 13) {
            FallbackLazyImage(urls: video.thumbnailURLsByQuality) { state in
                if let art = state.image { art.resizable().scaledToFill() }
                else { Image(systemName: "music.note") }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .id(video.id)
            VStack(alignment: .leading, spacing: 3) {
                Text(video.title).font(.headline).lineLimit(2)
                Text(video.author.name).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.headline)
                    .frame(width: 44, height: 44).background(.white.opacity(0.1), in: Circle())
            }.accessibilityLabel("Close lyrics")
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded {
            if $0.translation.height > 54 { dismiss() }
        })
    }

    private func unavailable(_ title: String, reason: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "quote.bubble")
        } description: { Text(reason) }
    }
}

private struct SongWordsBody: View {
    let player: PlayerService
    let videoID: VideoID
    let identity: LyricIdentity

    private enum Phase {
        case loading, failed, empty, ready(LyricDocument)
    }
    @State private var phase: Phase = .loading
    @State private var attempt = 0

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView("Finding lyrics…").tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                ContentUnavailableView {
                    Label("Couldn’t load lyrics", systemImage: "cloud")
                } description: {
                    Text("Your music can keep playing.")
                } actions: {
                    Button("Try again") { attempt += 1 }.buttonStyle(.bordered)
                }
            case .empty:
                ContentUnavailableView {
                    Label("No lyrics yet", systemImage: "quote.bubble")
                } description: {
                    Text("There isn’t a verified match for this recording.")
                }
            case .ready(let document):
                VStack(spacing: 0) {
                    if document.lines.isEmpty {
                        ScrollView {
                            Text(document.text).font(.title2.weight(.semibold)).lineSpacing(9)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(24)
                        }
                    } else {
                        SyncedSongWords(player: player, videoID: videoID, document: document)
                    }
                    Text("Lyrics from LRCLIB").font(.caption).foregroundStyle(.white.opacity(0.65))
                        .padding(.vertical, 12)
                }
            }
        }
        .task(id: attempt) {
            phase = .loading
            do {
                try await Task.sleep(for: .milliseconds(250))
                let result = try await SongWordsLookup.shared.find(identity)
                guard !Task.isCancelled, player.state.currentVideo?.id == videoID else { return }
                if let result { phase = .ready(result) } else { phase = .empty }
            } catch {
                if !Task.isCancelled && player.state.currentVideo?.id == videoID { phase = .failed }
            }
        }
    }
}

private struct SyncedSongWords: View {
    let player: PlayerService
    let videoID: VideoID
    let document: LyricDocument
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var highContrast
    @State private var browsing = false
    @State private var resumeGeneration = 0

    var body: some View {
        let index = document.active(at: player.state.currentTime)
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(document.lines.indices, id: \.self) { i in
                            line(i, selected: index == i).id(i)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, geometry.size.height * 0.45)
                }
                .onScrollPhaseChange { _, next in
                    if next == .interacting {
                        browsing = true
                        resumeGeneration += 1
                    } else if next == .idle && browsing {
                        resumeGeneration += 1
                    }
                }
                .onChange(of: index, initial: true) { previous, next in
                    guard !browsing else { return }
                    scroll(proxy, to: next ?? 0, animated: previous != next)
                }
                .task(id: resumeGeneration) {
                    guard browsing else { return }
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }
                    guard !Task.isCancelled else { return }
                    browsing = false
                    scroll(proxy, to: document.active(at: player.state.currentTime) ?? 0, animated: true)
                }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: Int, animated: Bool) {
        withAnimation(reduceMotion || !animated ? nil : .easeInOut(duration: 0.42)) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    private func line(_ index: Int, selected: Bool) -> some View {
        let item = document.lines[index]
        return Button {
            browsing = false
            resumeGeneration += 1
            Task { @MainActor in
                guard player.state.currentVideo?.id == videoID else { return }
                await player.seek(to: item.time)
            }
        } label: {
            Text(item.text)
                .font(.title.weight(.bold))
                .multilineTextAlignment(.leading)
                .foregroundStyle(.white.opacity(selected ? 1 : highContrast ? 0.7 : 0.42))
                .scaleEffect(selected || reduceMotion ? 1 : 0.88, anchor: .leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Jump to this line")
    }
}
#endif
