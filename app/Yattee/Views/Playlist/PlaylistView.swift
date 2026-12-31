//
//  PlaylistView.swift
//  Player
//
//  One playlist: one's own, or one from YouTube that somebody shared.
//

import SwiftUI

/// Where a playlist comes from.
enum PlaylistSource: Hashable {
    case local(UUID, title: String? = nil)
    /// One of YouTube's, by its ID.
    case shared(String, title: String? = nil)

    var title: String? {
        switch self {
        case .local(_, let title), .shared(_, let title): title
        }
    }

    var transitionID: AnyHashable {
        switch self {
        case .local(let id, _): AnyHashable(id)
        case .shared(let id, _): AnyHashable(id)
        }
    }
}

struct PlaylistView: View {
    let source: PlaylistSource
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var about: String?
    @State private var covers: [URL] = []
    @State private var songs: [Video] = []
    @State private var isLoading = true
    @State private var problem: String?
    @State private var isEditing = false
    @State private var isDeleting = false
    @State private var isSorting = false
    @State private var isSaved = false
    @State private var showsWholeText = false
    @State private var scroll = ScrollPosition()

    private var dataManager: DataManager? { appEnvironment?.dataManager }

    /// Read again each time: a playlist that was deleted can't be kept.
    private var own: LocalPlaylist? {
        guard case .local(let id, _) = source else { return nil }
        return dataManager?.playlist(forID: id)
    }

    private var name: String { title.isEmpty ? source.title ?? "" : title }

    /// "5 songs · 17 min"
    private var summary: String {
        guard !isLoading || !songs.isEmpty else { return String(localized: "common.loading") }
        let count = String(localized: "playlist.videoCount \(songs.count)")
        let minutes = Int(songs.reduce(0) { $0 + $1.duration } / 60)
        guard minutes > 0 else { return count }
        return count + " · " + (minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                content
            }
            .padding(.bottom, 24)
        }
        .scrollPosition($scroll)
        .refreshable { if case .shared = source { await load() } }
        .background { PlayerPageBackground() }
        .navigationTitle(name.isEmpty ? String(localized: "playlist.title") : name)
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationSubtitleIfAvailable(summary)
        .toolbar {
            if isSorting {
                ToolbarItem(placement: .primaryAction) {
                    Button("Done") { withAnimation(.snappy) { isSorting = false } }.fontWeight(.semibold).tint(.primary)
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let own {
                PlaylistFormSheet(mode: .edit(own)) { title, description in
                    dataManager?.updatePlaylist(own, title: title, description: description)
                }
            }
        }
        .confirmationDialog(
            String(localized: "playlist.delete.confirm.named \(name)"), isPresented: $isDeleting, titleVisibility: .visible
        ) {
            Button(String(localized: "common.delete"), role: .destructive) {
                guard let own else { return }
                dismiss()
                dataManager?.deletePlaylist(own)
            }
        }
        .task {
            await load()
            Task { await LocalYouTubeKit.prepare(Array(songs.prefix(2)), using: appEnvironment) }
            if case .local = source, let dataManager { _ = await PlayerSongLengths.fillIn(dataManager) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .playlistsDidChange)) { _ in loadOwn() }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            if #unavailable(iOS 26) { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
            HStack(spacing: 16) {
                PlayerArtwork(urls: covers + (songs.first?.thumbnailURLsByQuality ?? []), cornerRadius: 14)
                    .frame(width: 148, height: 148)
                    .playerEdge(RoundedRectangle(cornerRadius: 14, style: .continuous), strength: 0.5)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 14) {
                    if !songs.isEmpty {
                        Button { play(shuffled: false) } label: { Label(String(localized: "playlist.play"), icon: "play.fill") }
                            .buttonStyle(PlayerPillStyle(isProminent: true))
                    }
                    HStack(spacing: 12) {
                        if !songs.isEmpty {
                            Button { play(shuffled: true) } label: { Label("Shuffle playlist", icon: "shuffle").labelStyle(.iconOnly) }
                                .buttonStyle(PlayerRoundStyle())
                        }
                        if own != nil || !songs.isEmpty { menu }
                    }
                }
            }
            if let about, !about.isEmpty {
                ExpandableText(text: about, lineLimit: 2, isExpanded: $showsWholeText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.vertical, 16)
    }

    private var menu: some View {
        Menu {
            if own == nil {
                Button(action: save) { Label(String(localized: "playlist.saveToLibrary"), icon: "plus") }.disabled(isSaved)
                if case .shared(let id, _) = source, let link = URL(string: "https://www.youtube.com/playlist?list=" + id) {
                    PlayerShareLink(PlayerShared(link: link, name: name, pictures: covers + (songs.first?.thumbnailURLsByQuality ?? []))) {
                        Label(String(localized: "common.share"), icon: "square.and.arrow.up")
                    }
                }
            } else {
                Button { isEditing = true } label: { Label(String(localized: "playlist.edit"), icon: "pencil") }
                if songs.count > 1 {
                    Button { withAnimation(.snappy) { isSorting = true } } label: { Label("Change order", icon: "arrow.up.arrow.down") }
                }
                Button(role: .destructive) { isDeleting = true } label: { Label(String(localized: "playlist.delete"), icon: "trash") }
            }
        } label: {
            Image(icon: "ellipsis")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 50, height: 50)
                .background(Color.primary.opacity(0.10), in: Circle())
                .foregroundStyle(Color.primary)
                .accessibilityLabel("More")
        }
        .menuIndicator(.hidden)
    }

    // MARK: - Songs

    @ViewBuilder
    private var content: some View {
        if isSorting {
            PlayerReorderStack(items: songs, scroll: $scroll) { from, to in
                songs.insert(songs.remove(at: from), at: to)
                if let own { dataManager?.moveInPlaylist(own, from: from, to: to) }
            } row: { song, _, handle in
                HStack(spacing: 4) {
                    VideoRowView(video: song, style: .regular, disableInternalTapHandling: true)
                    handle
                }
                .padding(.leading, PlayerLayout.margin)
                .padding(.trailing, 8)
                .padding(.vertical, 7)
            }
        } else if !songs.isEmpty {
            PlayerSongRows(
                songs: songs, label: name, source: queueSource, context: .playlist, isNumbered: true,
                remove: own == nil ? nil : { index in
                    if let own { dataManager?.removeVideoFromPlaylist(at: index, playlist: own) }
                }
            )
        } else if isLoading {
            ForEach(0..<8, id: \.self) { PlayerWaitingRow(index: $0).padding(.vertical, 7) }
                .padding(.horizontal, PlayerLayout.margin)
        } else if let problem {
            PlayerPageProblem(text: problem) { Task { await load() } }.padding(.top, 24)
        } else if own == nil {
            ContentUnavailableView(
                String(localized: "playlist.notFound"), icon: "music.note.list",
                description: Text(String(localized: "playlist.notFound.description"))
            )
        } else {
            ContentUnavailableView(
                String(localized: "playlist.empty"), icon: "music.note.list",
                description: Text(String(localized: "playlist.empty.description"))
            )
        }
    }

    private var queueSource: QueueSource {
        switch source {
        case .shared(let id, _): .playlist(playlistID: id, continuation: nil)
        case .local(let id, _): .library(id: id.uuidString)
        }
    }

    // MARK: - Actions

    private func load() async {
        switch source {
        case .local:
            loadOwn()
        case .shared(let id, _):
            isLoading = true
            problem = nil
            do {
                let list = try await PlayerMusic.playlist(id)
                (title, covers, songs) = (list.title.isEmpty ? title : list.title, list.covers, list.songs)
            } catch {
                if songs.isEmpty { problem = error.localizedDescription }
            }
        }
        isLoading = false
    }

    private func loadOwn() {
        guard case .local = source, let own else { return }
        title = own.title
        about = own.playlistDescription
        songs = own.sortedItems.map { $0.toVideo() }
    }

    private func play(shuffled: Bool) {
        var library: String?
        if case .local(let id, _) = source { library = id.uuidString }
        appEnvironment?.play(songs, from: name, library: library, shuffled: shuffled)
    }

    private func save() {
        guard let dataManager, !songs.isEmpty else { return }
        dataManager.savePlaylist(named: name, songs: songs)
        isSaved = true
        appEnvironment?.toastManager.showSuccess(String(localized: "playlist.imported.title"))
    }
}

#Preview {
    NavigationStack { PlaylistView(source: .local(UUID())) }
        .appEnvironment(.preview)
}
