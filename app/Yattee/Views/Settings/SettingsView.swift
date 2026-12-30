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
    @AppStorage("player.instantPlay") private var instantPlay = true
    @State private var showsSearchKey = false
    @State private var hasSearchKey = PlayerDirectCatalog.hasKey

    var body: some View {
        iOSSettings
    }

    // MARK: - macOS Settings

    // MARK: - tvOS Settings

    // MARK: - iOS Settings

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
                        NavigationLink { AppearanceSettingsView() } label: { Label("Appearance & app icons", systemImage: "paintbrush") }
                        NavigationLink { PlaybackSettingsView() } label: { Label("Playback & audio", systemImage: "headphones") }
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

                        Button { showsSearchKey = true } label: {
                            HStack {
                                Label("Backup search key", systemImage: "key")
                                Spacer()
                                Text(hasSearchKey ? "Added" : "Not set").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings.row.searchKey")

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
