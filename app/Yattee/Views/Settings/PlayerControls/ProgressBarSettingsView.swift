//
//  ProgressBarSettingsView.swift
//  Yattee
//
//  View for configuring progress bar appearance settings.
//

#if !os(iOS)
import SwiftUI

/// View for configuring progress bar settings.
struct ProgressBarSettingsView: View {
    @Bindable var viewModel: PlayerControlsSettingsViewModel

    @State private var playedColor: Color = .red
    @State private var showChapters: Bool = true

    var body: some View {
        Form {
            appearanceSection
            chaptersSection
        }
        .navigationTitle(String(localized: "settings.playerControls.progressBar"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #elseif os(macOS)
        .formStyle(.grouped)
        #endif
        .opaqueSettingsFormBackground()
        .onAppear {
            loadSettings()
        }
    }

    // MARK: - Appearance Section

    private var appearanceSection: some View {
        Section {
            #if !os(tvOS)
            ColorPicker(
                String(localized: "settings.playerControls.progressBar.playedColor"),
                selection: $playedColor,
                supportsOpacity: false
            )
            .onChange(of: playedColor) { _, newValue in
                viewModel.updateProgressBarSettingsSync { $0.playedColor = CodableColor(newValue) }
            }
            .disabled(!viewModel.canEditActivePreset)
            #else
            HStack {
                Text(String(localized: "settings.playerControls.progressBar.playedColor"))
                Spacer()
                Circle()
                    .fill(playedColor)
                    .frame(width: 24, height: 24)
            }
            #endif
        } header: {
            Text(String(localized: "settings.playerControls.progressBar.appearance"))
        }
    }

    // MARK: - Chapters Section

    private var chaptersSection: some View {
        Section {
            Toggle(
                String(localized: "settings.playerControls.progressBar.showChapters"),
                isOn: $showChapters
            )
            .onChange(of: showChapters) { _, newValue in
                viewModel.updateProgressBarSettingsSync { $0.showChapters = newValue }
            }
            .disabled(!viewModel.canEditActivePreset)
        } header: {
            Text(String(localized: "settings.playerControls.progressBar.chapters"))
        } footer: {
            Text(String(localized: "settings.playerControls.progressBar.chaptersFooter"))
        }
    }

    // MARK: - Helpers

    private func loadSettings() {
        let progressBarSettings = viewModel.progressBarSettings
        playedColor = progressBarSettings.playedColor.color
        showChapters = progressBarSettings.showChapters
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        ProgressBarSettingsView(
            viewModel: PlayerControlsSettingsViewModel(
                layoutService: PlayerControlsLayoutService(),
                settingsManager: SettingsManager()
            )
        )
    }
}
#endif
