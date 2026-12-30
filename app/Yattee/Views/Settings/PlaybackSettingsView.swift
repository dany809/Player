//
//  PlaybackSettingsView.swift
//  Player
//

import SwiftUI

struct PlaybackSettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @AppStorage("player.instantPlay") private var instantPlay = true

    var body: some View {
        SettingsFormContainer {
            if let settings = appEnvironment?.settingsManager {
                @Bindable var settings = settings
                Section {
                    Toggle("Play on tap", isOn: $instantPlay)
                } footer: {
                    Text(instantPlay ? "A tap plays the song right away." : "While a song plays, a tap asks whether to play the new one now, next or last.")
                }
                .listRowBackground(Color.playerCard)

                Section {
                    Picker("On Wi-Fi", selection: $settings.preferredQuality) { qualities }
                    Picker("On mobile data", selection: $settings.cellularQuality) { qualities }
                    Toggle("Full screen when the phone is turned", isOn: $settings.rotateToMatchAspectRatio)
                } header: {
                    Text("Video")
                } footer: {
                    Text("Only for Video mode. Audio always plays in the best quality YouTube has.")
                }
                .listRowBackground(Color.playerCard)
            }
        }
        .navigationTitle("Playback")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var qualities: some View {
        ForEach(VideoQuality.allCases, id: \.self) { Text($0.displayName).tag($0) }
    }
}

extension VideoQuality {
    var displayName: String {
        switch self {
        case .auto: String(localized: "settings.playback.quality.best")
        case .hd4k: "4K"
        case .hd1440p: "1440p"
        case .hd1080p: "1080p"
        case .hd720p: "720p"
        case .sd480p: "480p"
        case .sd360p: "360p"
        }
    }
}

#Preview {
    NavigationStack { PlaybackSettingsView() }.appEnvironment(.preview)
}
