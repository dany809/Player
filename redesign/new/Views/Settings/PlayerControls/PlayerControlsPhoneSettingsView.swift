//
//  PlayerControlsPhoneSettingsView.swift
//  Player
//
//  The few things to choose about the player on iPhone. The page used to edit
//  the button layouts of a video player, which Now Playing doesn't use.
//

#if os(iOS)
import SwiftUI

struct PlayerControlsSettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var model: PlayerControlsSettingsViewModel?

    var body: some View {
        SettingsFormContainer {
            if let model, let settings = appEnvironment?.settingsManager {
                Group {
                    miniPlayer(model, settings)
                    video(model)
                    lockScreen
                    reset(model)
                }
                .listRowBackground(Color.playerCard)
            }
        }
        .navigationTitle(String(localized: "settings.playerControls.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard model == nil, let appEnvironment else { return }
            let model = PlayerControlsSettingsViewModel(
                layoutService: appEnvironment.playerControlsLayoutService, settingsManager: appEnvironment.settingsManager
            )
            await model.loadPresets()
            self.model = model
        }
    }

    private func miniPlayer(_ model: PlayerControlsSettingsViewModel, _ settings: SettingsManager) -> some View {
        Section {
            if #available(iOS 26, *) {
                Toggle("Shrink while scrolling", isOn: Binding(
                    get: { settings.miniPlayerMinimizeBehavior == .onScrollDown },
                    set: { settings.miniPlayerMinimizeBehavior = $0 ? .onScrollDown : .never }
                ))
            }
            Toggle("Close button", isOn: Binding(
                get: { model.miniPlayerButtons.contains { $0.buttonType == .close } },
                set: { isOn in
                    model.change { model in
                        model.updateMiniPlayerSettingsSync { mini in
                            mini.buttons.removeAll { $0.buttonType == .close }
                            if isOn { mini.add(buttonType: .close) }
                        }
                    }
                }
            ))
            Toggle("Moving picture in Video mode", isOn: Binding(
                get: { model.miniPlayerShowVideo },
                set: { isOn in model.change { $0.syncMiniPlayerShowVideo(isOn) } }
            ))
        } header: {
            Text("Mini player")
        } footer: {
            Text("Scrolling down puts the mini player and the tabs into one row.")
        }
    }

    private func video(_ model: PlayerControlsSettingsViewModel) -> some View {
        Section {
            Toggle("Double-tap a side to skip 10 seconds", isOn: Binding(
                get: { model.gesturesSettings.tapGestures.isEnabled },
                set: { isOn in model.change { $0.updateTapGesturesSettingsSync { $0.isEnabled = isOn } } }
            ))
            Toggle("Swipe sideways to move in the video", isOn: Binding(
                get: { model.seekGestureSettings.isEnabled },
                set: { isOn in model.change { $0.updateSeekGestureSettingsSync { $0.isEnabled = isOn } } }
            ))
            Toggle("Pinch to fill the screen", isOn: Binding(
                get: { model.panscanGestureSettings.isEnabled },
                set: { isOn in model.change { $0.updatePanscanGestureSettingsSync { $0.isEnabled = isOn } } }
            ))
        } header: {
            Text("Full-screen video")
        }
    }

    /// iPhone shows previous and next for music, so there is nothing to choose.
    private var lockScreen: some View {
        Section {
            LabeledContent("Buttons", value: String(localized: "Previous and next song"))
        } header: {
            Text("Lock screen and headphones")
        } footer: {
            Text("To jump within a song, drag its progress bar on the lock screen or in Control Center.")
        }
    }

    @ViewBuilder
    private func reset(_ model: PlayerControlsSettingsViewModel) -> some View {
        if model.canEditActivePreset, let original = model.originalPreset {
            Section {
                Button("Use the original controls") { model.selectPreset(original) }
            } footer: {
                Text("Goes back to how the buttons and gestures came with the app.")
            }
        }
    }
}

#Preview {
    NavigationStack { PlayerControlsSettingsView() }
        .appEnvironment(.preview)
}
#endif
