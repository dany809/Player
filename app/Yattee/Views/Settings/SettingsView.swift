//
//  SettingsView.swift
//  Player
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment
    var showCloseButton = true

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if let appEnvironment {
                        about(appEnvironment.settingsManager)
                        Section("Music") {
                            NavigationLink { SoundSettingsView() } label: { Label("Sound", image: "icon.equalizer") }
                            NavigationLink { PlaybackSettingsView() } label: { Label("Playback", image: "icon.play") }
                            NavigationLink { PlayerControlsSettingsView() } label: { Label("Player controls", image: "icon.controls") }
                        }
                        Section("Look and feel") {
                            NavigationLink { AppearanceSettingsView() } label: { Label("Colors and app icon", image: "icon.look") }
                        }
                        Section("Your data") {
                            NavigationLink { BackupView() } label: { Label("Backup", image: "icon.backup") }
                                .accessibilityIdentifier("settings.row.backup")
                            NavigationLink { PrivacySettingsView() } label: { Label(String(localized: "settings.privacy.title"), image: "icon.privacy") }
                        }
                        Section("More") {
                            NavigationLink { AdvancedSettingsView() } label: { Label(String(localized: "settings.advanced.title"), image: "icon.advanced") }
                                .accessibilityIdentifier("settings.row.advanced")
                            NavigationLink { AboutView() } label: { Label(String(localized: "settings.about.title"), image: "icon.info") }
                        }
                    }
                }
                .listRowBackground(Color.playerCard)
            }
            .playerFormPage()
            .navigationTitle(String(localized: "settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showCloseButton { sheetCloseToolbarItem(identifier: "settings.doneButton") { dismiss() } }
            }
            .accessibilityIdentifier("settings.view")
        }
    }

    private func about(_ settings: SettingsManager) -> some View {
        Section {
            HStack(spacing: 14) {
                Image(settings.appIcon.previewImageName)
                    .resizable().scaledToFit().frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Player").font(.playerDisplay(.title3))
                    Text("Ultimate Undefeated").font(.subheadline.weight(.medium)).foregroundStyle(.tint)
                    Text("Version \(PlayerVersion.number)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        }
    }
}

enum PlayerVersion {
    /// "5.1"
    static var number: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }
}

#Preview {
    SettingsView().appEnvironment(.preview)
}
