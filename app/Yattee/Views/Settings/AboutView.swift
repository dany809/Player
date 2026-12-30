//
//  AboutView.swift
//  Player
//

import SwiftUI

struct AboutView: View {
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        SettingsFormContainer {
            Group {
                Section {
                    LabeledContent("Version", value: PlayerVersion.number)
                    LabeledContent("Build", value: PlayerVersion.build)
                    LabeledContent("iOS", value: UIDevice.current.systemVersion)
                }
                Section {
                    NavigationLink { AcknowledgementsView() } label: { Label("Credits and licenses", image: "icon.heart") }
                } footer: {
                    Text("Player is built on Yattee, a free app by its contributors, and is free software under the AGPL-3.0 license.")
                }
            }
            .listRowBackground(Color.playerCard)
        }
        .navigationTitle(String(localized: "settings.about.title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { AboutView() }.appEnvironment(.preview)
}
