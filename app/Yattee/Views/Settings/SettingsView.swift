//
//  SettingsView.swift
//  Yattee
//
//  Main settings view.
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment

    var showCloseButton: Bool = true
    #if os(iOS)
    @AppStorage("player.instantPlay") private var instantPlay = true
    @State private var showsSearchKey = false
    @State private var hasSearchKey = PlayerDirectCatalog.hasKey
    #endif

    #if os(macOS)
    @State private var selectedSection: SettingsSection? = .sources
    #endif

    var body: some View {
        #if os(macOS)
        macOSSettings
            .frame(minWidth: 600, minHeight: 520)
        #elseif os(tvOS)
        tvOSSettings
        #else
        iOSSettings
        #endif
    }

    // MARK: - macOS Settings

    #if os(macOS)
    /// Accounts stays out of the list until a source that can hold one exists
    /// (or an account survives its source and needs cleaning up).
    private var visibleSections: [SettingsSection] {
        SettingsSection.allCases.filter {
            $0 != .accounts || AccountsListView.showsSettingsEntry(in: appEnvironment)
        }
    }

    private var macOSSettings: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(visibleSections, selection: $selectedSection) { section in
                    HStack {
                        Label(section.title, systemImage: section.icon)

                        if section == .accounts, AccountsListView.needsAttention(in: appEnvironment) {
                            Spacer()
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                    .tag(section)
                }
                .listStyle(.sidebar)

                Divider()
                macOSSidebarFooter
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            if appEnvironment != nil {
                NavigationStack {
                    Group {
                        switch selectedSection {
                        case .sources:
                            SourcesListView()
                        case .accounts:
                            AccountsListView()
                        case .icloud:
                            iCloudSettingsView()
                        case .appearance:
                            AppearanceSettingsView()
                        case .layoutNavigation:
                            LayoutNavigationSettingsView()
                        case .playback:
                            PlaybackSettingsView()
                        case .playerControls:
                            PlayerControlsSettingsView()
                        case .downloads:
                            DownloadSettingsView()
                        case .privacy:
                            PrivacySettingsView()
                        case .youtubeEnhancements:
                            YouTubeEnhancementsSettingsView()
                        case .advanced:
                            AdvancedSettingsView()
                        case .about:
                            AboutView()
                        case .none:
                            Text(String(localized: "settings.placeholder.selectSection"))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                // Covers all section pages and their pushed sub-pages, which
                // otherwise sit on the translucent wallpaper-tinted material.
                .opaqueWindowBackground()
            }
        }
    }

    private var macOSSidebarFooter: some View {
        VStack(spacing: 6) {
            Image("AppIconPreview")
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            Text(verbatim: "Player")
                .font(.callout)
                .fontWeight(.semibold)

            Text("\(appVersion) (\(buildNumber))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .allowsHitTesting(false)
    }
    #endif

    // MARK: - tvOS Settings

    #if os(tvOS)
    private var tvOSSettings: some View {
        List {
            if let appEnvironment {
                    NavigationLink {
                        SourcesListView()
                    } label: {
                        HStack {
                            Label(String(localized: "sources.title"), systemImage: "server.rack")
                            Spacer()
                            if appEnvironment.mediaSourcesManager.hasSourcesNeedingPassword {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.row.sources")

                    if AccountsListView.showsSettingsEntry(in: appEnvironment) {
                        NavigationLink {
                            AccountsListView()
                        } label: {
                            HStack {
                                Label(String(localized: "accounts.title"), systemImage: "person.crop.circle")
                                Spacer()
                                if AccountsListView.needsAttention(in: appEnvironment) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.row.accounts")
                    }

                    NavigationLink {
                        TVSidebarDetailContainer(systemImage: "icloud", title: String(localized: "settings.icloud.title")) { iCloudSettingsView() }
                    } label: {
                        HStack {
                            Label(String(localized: "settings.icloud.title"), systemImage: "icloud")
                            if AppIdentifiers.isCloudKitDevelopmentEnvironment {
                                Spacer()
                                Text(String(localized: "settings.icloud.dev.badge"))
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.orange, in: Capsule())
                            }
                        }
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "paintbrush", title: String(localized: "settings.appearance.sectionTitle")) { AppearanceSettingsView() } } label: {
                        Label(String(localized: "settings.appearance.sectionTitle"), systemImage: "paintbrush")
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "hand.tap", title: String(localized: "settings.layoutNavigation.title")) { LayoutNavigationSettingsView() } } label: {
                        Label(String(localized: "settings.layoutNavigation.title"), systemImage: "hand.tap")
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "rectangle.on.rectangle.angled", title: String(localized: "settings.topShelf.title", defaultValue: "Top Shelf")) { TopShelfSettingsView() } } label: {
                        Label(String(localized: "settings.topShelf.title", defaultValue: "Top Shelf"), systemImage: "rectangle.on.rectangle.angled")
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "play.circle", title: String(localized: "settings.playback.sectionTitle")) { PlaybackSettingsView() } } label: {
                        Label(String(localized: "settings.playback.sectionTitle"), systemImage: "play.circle")
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "hand.raised", title: String(localized: "settings.privacy.title")) { PrivacySettingsView() } } label: {
                        Label(String(localized: "settings.privacy.title"), systemImage: "hand.raised")
                    }

                    if appEnvironment.instancesManager.enabledInstances.contains(where: \.isYouTubeInstance) {
                        NavigationLink { TVSidebarDetailContainer(systemImage: "puzzlepiece.extension", title: String(localized: "settings.youtubeEnhancements.title")) { YouTubeEnhancementsSettingsView() } } label: {
                            Label(String(localized: "settings.youtubeEnhancements.title"), systemImage: "puzzlepiece.extension")
                        }
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "gearshape.2", title: String(localized: "settings.advanced.title")) { AdvancedSettingsView() } } label: {
                        Label(String(localized: "settings.advanced.title"), systemImage: "gearshape.2")
                    }

                    NavigationLink { TVSidebarDetailContainer(systemImage: "info.circle", title: String(localized: "settings.about.title")) { AboutView() } } label: {
                        Label(String(localized: "settings.about.title"), systemImage: "info.circle")
                    }
                }
            }
            .listStyle(.grouped)
            .safeAreaInset(edge: .leading) {
                VStack(spacing: 20) {
                    Spacer()

                    Image("AppIconPreview")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 200, height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 46))

                    Text(verbatim: "Player")
                        .font(.title2)
                        .fontWeight(.semibold)

                    Text("\(appVersion) (\(buildNumber))")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Spacer()
                }
                .frame(width: 400)
                .allowsHitTesting(false)
            }
            .accessibilityIdentifier("settings.view")
    }
    #endif

    // MARK: - iOS Settings

    #if os(iOS)
    private var iOSSettings: some View {
        NavigationStack {
            List {
                Group {
                if let appEnvironment {
                    Section {
                        HStack(spacing: 14) {
                            Image(appEnvironment.settingsManager.appIcon.previewImageName)
                                .resizable().scaledToFit().frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 15))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Player").font(.playerDisplay(.title3))
                                Text("Ultimate Undefeated").font(.subheadline.weight(.medium)).foregroundStyle(.tint)
                                Text("Make it yours.").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                    Section("Quick settings") {
                        Toggle(isOn: $instantPlay) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Play on tap")
                                Text("Skip the queue-choice popup when selecting a song.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button { showsSearchKey = true } label: {
                            HStack {
                                Label("Search API key", systemImage: "key")
                                Spacer()
                                Text(hasSearchKey ? "Added" : "Not set").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings.row.searchKey")
                        NavigationLink { AppearanceSettingsView() } label: { Label("Appearance & app icons", systemImage: "paintbrush") }
                        NavigationLink { PlaybackSettingsView() } label: { Label("Playback & audio", systemImage: "headphones") }
                        NavigationLink { DownloadSettingsView() } label: { Label("Downloads & mobile data", systemImage: "arrow.down.circle") }
                        NavigationLink { PlayerControlsSettingsView() } label: { Label("Player controls", systemImage: "slider.horizontal.below.rectangle") }
                    }
                    Section("More preferences") {
                        NavigationLink {
                            iCloudSettingsView()
                        } label: {
                            HStack {
                                Label(String(localized: "settings.icloud.title"), systemImage: "icloud")
                                if AppIdentifiers.isCloudKitDevelopmentEnvironment {
                                    Spacer()
                                    Text(String(localized: "settings.icloud.dev.badge"))
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.orange, in: Capsule())
                                }
                            }
                        }

                        NavigationLink {
                            LayoutNavigationSettingsView()
                        } label: {
                            Label(String(localized: "settings.layoutNavigation.title"), systemImage: "hand.tap")
                        }

                        NavigationLink {
                            PrivacySettingsView()
                        } label: {
                            Label(String(localized: "settings.privacy.title"), systemImage: "hand.raised")
                        }

                        if appEnvironment.instancesManager.enabledInstances.contains(where: \.isYouTubeInstance) {
                            NavigationLink {
                                YouTubeEnhancementsSettingsView()
                            } label: {
                                Label(String(localized: "settings.youtubeEnhancements.title"), systemImage: "puzzlepiece.extension")
                            }
                        }

                        NavigationLink {
                            AdvancedSettingsView()
                        } label: {
                            Label(String(localized: "settings.advanced.title"), systemImage: "gearshape.2")
                        }
                    }

                    Section {
                        NavigationLink {
                            AboutView()
                        } label: {
                            Label(String(localized: "settings.about.title"), systemImage: "info.circle")
                        }
                    }

                    Section {
                        VStack(spacing: 4) {
                            Text(verbatim: "Player")
                                .font(.headline)
                            Text("\(appVersion) (\(buildNumber))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    }
                }
                }
                .listRowBackground(Color.playerCard)
            }
            .playerFormPage()
            .navigationTitle(String(localized: "settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showCloseButton {
                    sheetCloseToolbarItem(identifier: "settings.doneButton") { dismiss() }
                }
            }
            .accessibilityIdentifier("settings.view")
            .modifier(PlayerSearchKeyPrompt(isPresented: $showsSearchKey) { hasSearchKey = PlayerDirectCatalog.hasKey })
        }
    }
    #endif

    // MARK: - App Info

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
    }
}

// MARK: - Settings Sections

enum SettingsSection: String, CaseIterable, Identifiable {
    case sources
    case accounts
    case icloud
    case appearance
    case layoutNavigation
    case playback
    case playerControls
    case downloads
    case privacy
    case youtubeEnhancements
    case advanced
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sources: return String(localized: "sources.title")
        case .accounts: return String(localized: "accounts.title")
        case .icloud: return String(localized: "settings.icloud.title")
        case .appearance: return String(localized: "settings.appearance.sectionTitle")
        case .layoutNavigation: return String(localized: "settings.layoutNavigation.title")
        case .playback: return String(localized: "settings.playback.sectionTitle")
        case .playerControls: return String(localized: "settings.playerControls.title")
        case .downloads: return String(localized: "settings.downloads.title")
        case .privacy: return String(localized: "settings.privacy.title")
        case .youtubeEnhancements: return String(localized: "settings.youtubeEnhancements.title")
        case .advanced: return String(localized: "settings.advanced.title")
        case .about: return String(localized: "settings.about.title")
        }
    }

    var icon: String {
        switch self {
        case .sources: return "server.rack"
        case .accounts: return "person.crop.circle"
        case .icloud: return "icloud"
        case .appearance: return "paintbrush"
        case .layoutNavigation: return "hand.tap"
        case .playback: return "play.circle"
        case .playerControls: return "slider.horizontal.below.rectangle"
        case .downloads: return "arrow.down.circle"
        case .privacy: return "hand.raised"
        case .youtubeEnhancements: return "puzzlepiece.extension"
        case .advanced: return "gearshape.2"
        case .about: return "info.circle"
        }
    }
}

#Preview {
    SettingsView()
        .appEnvironment(.preview)
}
