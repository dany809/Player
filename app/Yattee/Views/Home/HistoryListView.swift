//
//  HistoryListView.swift
//  Player
//
//  Every song that was played, the last one first.
//

import SwiftUI

struct HistoryListView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var songs: [Video] = []
    @State private var searchText = ""
    @State private var clearing: Span?

    private var dataManager: DataManager? { appEnvironment?.dataManager }

    private var shown: [Video] {
        searchText.isEmpty ? songs : songs.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) || $0.author.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        ScrollView {
            let shown = shown
            PlayerSongRows(
                songs: shown, label: String(localized: "queue.source.history"), context: .history,
                removeTitle: String(localized: "home.history.remove")
            ) { index in
                dataManager?.removeFromHistory(videoID: shown[index].id.videoID)
                load()
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .overlay { if shown.isEmpty { empty } }
        .background { PlayerPageBackground() }
        .navigationTitle(String(localized: "home.history.title"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $searchText, prompt: Text(String(localized: "history.search.placeholder")))
        .toolbar {
            if !songs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(Span.allCases, id: \.self) { span in
                            Button(role: .destructive) { clearing = span } label: { Label(span.title, systemImage: span.icon) }
                        }
                    } label: {
                        Label("Clear history", systemImage: "trash")
                    }
                    .tint(.primary)
                }
            }
        }
        .confirmationDialog(
            clearing?.question ?? "", isPresented: Binding { clearing != nil } set: { if !$0 { clearing = nil } }, titleVisibility: .visible,
            presenting: clearing
        ) { span in
            Button(String(localized: "home.history.clear"), role: .destructive) { clear(span) }
            Button(String(localized: "common.cancel"), role: .cancel) {}
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .watchHistoryDidChange)) { _ in load() }
    }

    @ViewBuilder
    private var empty: some View {
        if searchText.isEmpty {
            ContentUnavailableView(
                String(localized: "home.history.title"), systemImage: "clock", description: Text(String(localized: "home.history.empty"))
            )
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func load() {
        songs = (dataManager?.watchHistory(limit: 5000) ?? []).map { $0.toVideo() }
    }

    private func clear(_ span: Span) {
        if let date = span.start { dataManager?.clearWatchHistory(since: date) } else { dataManager?.clearWatchHistory() }
        load()
    }

    /// How much of the history to clear.
    private enum Span: CaseIterable {
        case hour, day, week, month, all

        var title: String {
            switch self {
            case .hour: String(localized: "home.history.clear.lastHour")
            case .day: String(localized: "home.history.clear.lastDay")
            case .week: String(localized: "home.history.clear.lastWeek")
            case .month: String(localized: "home.history.clear.lastMonth")
            case .all: String(localized: "home.history.clear.all")
            }
        }

        var question: String {
            self == .all ? String(localized: "home.history.clear.confirm") : String(localized: "home.history.clear.confirm.timeRange \(title)")
        }

        var icon: String {
            switch self {
            case .hour: "clock"
            case .day: "sun.max"
            case .week: "calendar"
            case .month: "calendar.badge.clock"
            case .all: "trash"
            }
        }

        var start: Date? {
            switch self {
            case .hour: Calendar.current.date(byAdding: .hour, value: -1, to: Date())
            case .day: Calendar.current.date(byAdding: .day, value: -1, to: Date())
            case .week: Calendar.current.date(byAdding: .weekOfYear, value: -1, to: Date())
            case .month: Calendar.current.date(byAdding: .month, value: -1, to: Date())
            case .all: nil
            }
        }
    }
}
