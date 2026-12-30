//
//  SearchView.swift
//  Player
//
//  Search: what one looked for before, offers while typing, and what was found.
//

import SwiftUI

struct SearchView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    /// Opened to look for something, such as an artist by name.
    private let initialQuery: String?
    /// The search tab keeps its words outside of this page.
    private let outerText: Binding<String>?
    @State private var ownText = ""
    @State private var model: SearchViewModel?
    @State private var recents: [SearchHistory] = []
    @State private var showsAllRecents = false
    @State private var asksToClear = false
    @AppStorage("songs.asCovers") private var asCovers = false

    init(searchText: Binding<String>? = nil, initialQuery: String? = nil) {
        outerText = searchText
        self.initialQuery = initialQuery
    }

    private var text: Binding<String> { outerText ?? $ownText }
    private var settings: SettingsManager? { appEnvironment?.settingsManager }

    var body: some View {
        Group {
            if text.wrappedValue.isEmpty {
                start
            } else if let model, model.hasSearched {
                PlayerSearchResults(model: model, asCovers: asCovers)
            } else if let model {
                offers(model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PlayerPageBackground() }
        // Opened for an artist, the page carries the name.
        .navigationTitle(initialQuery ?? String(localized: "tabs.search"))
        .toolbarTitleDisplayMode(initialQuery == nil ? .inlineLarge : .inline)
        .toolbar {
            if let model, model.hasSearched, !model.songs.isEmpty, model.kind == .songs || model.kind == .videos {
                ToolbarItem(placement: .primaryAction) { PlayerListMenu(asCovers: $asCovers) }
            }
        }
        .searchable(text: text, prompt: Text(String(localized: "search.placeholder")))
        .onSubmit(of: .search) { model?.search(text.wrappedValue) }
        .onChange(of: text.wrappedValue) { _, new in
            // Words that a tap has put there are searched for already.
            guard let model, new != model.query else { return }
            if new.isEmpty { model.clear() } else { model.offer(for: new) }
        }
        .task {
            guard let appEnvironment, model == nil else { return }
            model = SearchViewModel(appEnvironment)
            loadRecents()
            if !text.wrappedValue.isEmpty { model?.offer(for: text.wrappedValue) } else if let initialQuery { search(initialQuery) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .searchHistoryDidChange)) { _ in loadRecents() }
        .onChange(of: settings?.saveRecentSearches) { loadRecents() }
    }

    private func search(_ words: String) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        model?.search(words)
        text.wrappedValue = model?.query ?? words
    }

    private func loadRecents() {
        guard let settings, settings.saveRecentSearches else { return recents = [] }
        recents = appEnvironment?.dataManager.fetchSearchHistory(limit: settings.searchHistoryLimit) ?? []
    }

    private func forget(_ recent: SearchHistory) { appEnvironment?.dataManager.deleteSearchQuery(recent) }

    // MARK: - Before anything is typed

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PlayerDiscoveryChips(onSearch: search)
                if !recents.isEmpty { recentSearches }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("search.start")
        .confirmationDialog(String(localized: "search.clearAllRecents.confirm"), isPresented: $asksToClear, titleVisibility: .visible) {
            Button(String(localized: "search.clearAllRecents"), role: .destructive) {
                appEnvironment?.dataManager.clearSearchHistory()
                showsAllRecents = false
            }
            Button(String(localized: "common.cancel"), role: .cancel) {}
        }
    }

    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(localized: "search.recentSearches.title"))
                    .font(.playerDisplay(.headline))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { asksToClear = true } label: {
                    Text("Clear")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle())
                .accessibilityHint("Clears all recent searches")
            }
            .padding(.horizontal, PlayerLayout.margin)
            ForEach(showsAllRecents ? recents : Array(recents.prefix(5))) { recent in
                Button { search(recent.query) } label: {
                    row(recent.query, icon: "clock.arrow.circlepath")
                        .padding(.horizontal, PlayerLayout.margin)
                        .padding(.vertical, 8)
                }
                .buttonStyle(PlayerPressStyle(scale: 0.98))
                .swipeActions(actionsArray: [
                    SwipeAction(symbolImage: "trash.fill", tint: .white, background: .red, name: String(localized: "common.delete")) { reset in
                        forget(recent)
                        reset()
                    }
                ])
                .contextMenu {
                    Button(role: .destructive) { forget(recent) } label: { Label(String(localized: "common.delete"), icon: "trash") }
                }
            }
            if recents.count > 5 {
                Button { withAnimation(.snappy) { showsAllRecents.toggle() } } label: {
                    Text(showsAllRecents ? "Show fewer" : "Show all \(recents.count)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, PlayerLayout.margin)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlayerPressStyle())
            }
        }
    }

    // MARK: - While typing

    /// Recent searches that fit, what YouTube Music offers, and artists.
    private func offers(_ model: SearchViewModel) -> some View {
        let words = text.wrappedValue
        let fitting = PlayerRecentSearches.fitting(words, in: recents.map(\.query))
        // The latest searches stand in until there is something that fits.
        let shown = model.suggestions.isEmpty ? fitting : Array(fitting.filter { PlayerRecentSearches.fits(words, $0) }.prefix(3))
        let offers = model.suggestions.filter { offer in !shown.contains { $0.caseInsensitiveCompare(offer) == .orderedSame } }
        return List {
            Group {
                ForEach(shown, id: \.self) { query in
                    Button { search(query) } label: { row(query, icon: "clock.arrow.circlepath") }
                        .accessibilityIdentifier("search.recent")
                        .swipeActions {
                            Button(role: .destructive) { recents.filter { $0.query == query }.forEach(forget) } label: {
                                Label(String(localized: "common.delete"), icon: "trash")
                            }
                        }
                }
                ForEach(offers, id: \.self) { query in
                    Button { search(query) } label: { row(query, icon: "magnifyingglass") }
                        .accessibilityIdentifier("search.offer")
                }
                ForEach(model.hintedArtists, id: \.id) { artist in
                    Button { appEnvironment?.navigationCoordinator.navigate(to: .artist(artist)) } label: { PlayerArtistRow(artist: artist) }
                }
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .animation(.easeOut(duration: 0.18), value: offers)
        .accessibilityIdentifier("search.recents")
    }

    private func row(_ query: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(icon: icon).foregroundStyle(.secondary).frame(width: 24).accessibilityHidden(true)
            PlayerName(query).lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack { SearchView() }.appEnvironment(.preview)
}
