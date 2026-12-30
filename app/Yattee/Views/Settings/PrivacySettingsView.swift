//
//  PrivacySettingsView.swift
//  Player
//
//  What the app remembers, and what it sends to whom.
//

import SwiftUI

struct PrivacySettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        SettingsFormContainer {
            Group {
                if let settings = appEnvironment?.settingsManager {
                    @Bindable var settings = settings
                    Section {
                        Toggle(isOn: $settings.incognitoModeEnabled) {
                            Label(String(localized: "settings.behavior.incognitoMode"), image: "icon.incognito")
                        }
                    } footer: {
                        Text("While this is on, songs and searches aren't remembered.")
                    }
                    Section {
                        Toggle("Songs you play", isOn: $settings.saveWatchHistory)
                        Picker("Keep them for", selection: $settings.historyRetentionDays) {
                            ForEach([30, 90, 180, 365], id: \.self) { days in
                                Text(days == 365 ? "A year" : "\(days) days").tag(days)
                            }
                            Text("Forever").tag(0)
                        }
                        Toggle("Searches", isOn: $settings.saveRecentSearches)
                    } header: {
                        Text("What Player remembers")
                    } footer: {
                        Text("Your mixes and the monthly recap are made from the songs you play, on this iPhone.")
                    }
                }
                Section {
                    sent("YouTube", "what you search for, and which songs you play. It works without an account.")
                    sent("Lyrics services", "the name, artist and length of a song, to find its words: LRCLIB and Lastwave Lyrics.")
                    sent("Backup server", "only a locked file, and only if you make a backup with a code.")
                } header: {
                    Text("What leaves your iPhone")
                } footer: {
                    Text("Player has no accounts, no ads and no tracking. Favorites, playlists and history stay on this iPhone.")
                }
            }
            .listRowBackground(Color.playerCard)
        }
        .navigationTitle(String(localized: "settings.privacy.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sent(_ who: LocalizedStringKey, _ what: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(who).font(.body.weight(.medium))
            Text(what).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { PrivacySettingsView() }.appEnvironment(.preview)
}
