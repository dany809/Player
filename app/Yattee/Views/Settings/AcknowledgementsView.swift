//
//  AcknowledgementsView.swift
//  Player
//
//  Whose work is in the app.
//

import SwiftUI

struct AcknowledgementsView: View {
    var body: some View {
        SettingsFormContainer {
            Group {
                Section {
                    credit("Yattee", "The app that Player is built on. © Arkadiusz Fal and contributors, AGPL-3.0.")
                    credit("YouTubeKit", "Finds the sound of a song on YouTube. © Alexander Eichhorn, MIT.")
                    credit("mpv, FFmpeg and MPVKit", "Play the music. LGPL.")
                    credit("Nuke", "Loads the covers. © Alexander Grebenyuk, MIT.")
                } header: {
                    Text("Software")
                }
                Section("Lyrics") {
                    credit("LRCLIB", "lrclib.net")
                    credit("Lastwave Lyrics", "clashgram.org")
                }
                Section {
                    credit("Phosphor Icons", "Some of the icons. © 2020 Phosphor Icons, MIT.")
                } header: {
                    Text("Icons")
                } footer: {
                    Text(Self.mit)
                }
                Section {
                    if let source = URL(string: "https://github.com/dany809/Player") {
                        Link(destination: source) { Label("Source code of Player", image: "icon.link") }
                    }
                } footer: {
                    Text("Player is free software. You may use, study, share and change it under the GNU Affero General Public License, version 3.")
                }
            }
            .listRowBackground(Color.playerCard)
        }
        .navigationTitle("Credits and licenses")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func credit(_ name: String, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.body.weight(.medium))
            Text(what).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private static let mit = "MIT License: Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files, to deal in the Software without restriction, provided that the copyright notice above and this permission notice are included in all copies. The Software is provided “as is”, without warranty of any kind."
}

#Preview {
    NavigationStack { AcknowledgementsView() }
}
