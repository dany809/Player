//
//  PlayerControlsSettingsView.swift
//  Player
//
//  The few things to choose about the mini player and about video.
//

import SwiftUI

struct PlayerControlsSettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var controls: PlayerControlsChoices?

    var body: some View {
        SettingsFormContainer {
            if let controls, let settings = appEnvironment?.settingsManager {
                Group {
                    miniPlayer(controls, settings)
                    video(controls)
                    lockScreen
                    if controls.isChanged { reset(controls) }
                }
                .listRowBackground(Color.playerCard)
            }
        }
        .navigationTitle(String(localized: "settings.playerControls.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard controls == nil, let service = appEnvironment?.playerControlsLayoutService else { return }
            let controls = PlayerControlsChoices(service)
            await controls.load()
            self.controls = controls
        }
    }

    private func miniPlayer(_ controls: PlayerControlsChoices, _ settings: SettingsManager) -> some View {
        Section {
            if #available(iOS 26, *) {
                Toggle("Shrink while scrolling", isOn: Binding(
                    get: { settings.miniPlayerMinimizeBehavior == .onScrollDown },
                    set: { settings.miniPlayerMinimizeBehavior = $0 ? .onScrollDown : .never }
                ))
            }
            Toggle("Close button", isOn: Binding(
                get: { controls.miniPlayer.buttons.contains { $0.buttonType == .close } },
                set: { isOn in
                    controls.changeMiniPlayer { mini in
                        mini.buttons.removeAll { $0.buttonType == .close }
                        if isOn { mini.add(buttonType: .close) }
                    }
                }
            ))
            Toggle("Moving picture in Video mode", isOn: Binding(
                get: { controls.miniPlayer.showVideo }, set: { isOn in controls.changeMiniPlayer { $0.showVideo = isOn } }
            ))
        } header: {
            Text("Mini player")
        } footer: {
            Text("Scrolling down puts the mini player and the tabs into one row.")
        }
    }

    private func video(_ controls: PlayerControlsChoices) -> some View {
        Section {
            Toggle("Double-tap a side to skip 10 seconds", isOn: Binding(
                get: { controls.gestures.tapGestures.isEnabled }, set: { isOn in controls.changeGestures { $0.tapGestures.isEnabled = isOn } }
            ))
            Toggle("Swipe sideways to move in the video", isOn: Binding(
                get: { controls.gestures.seekGesture.isEnabled }, set: { isOn in controls.changeGestures { $0.seekGesture.isEnabled = isOn } }
            ))
            Toggle("Pinch to fill the screen", isOn: Binding(
                get: { controls.gestures.panscanGesture.isEnabled }, set: { isOn in controls.changeGestures { $0.panscanGesture.isEnabled = isOn } }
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

    private func reset(_ controls: PlayerControlsChoices) -> some View {
        Section {
            Button("Use the original controls") { controls.reset() }
        } footer: {
            Text("Goes back to how the buttons and gestures came with the app.")
        }
    }
}

/// The player's layout as this page changes it. The one that came with the app
/// stays as it is: the first change makes a copy, which is used from then on.
@MainActor @Observable
private final class PlayerControlsChoices {
    private let service: PlayerControlsLayoutService
    private var preset = LayoutPreset.defaultPreset()
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(_ service: PlayerControlsLayoutService) { self.service = service }

    var miniPlayer: MiniPlayerSettings { preset.layout.effectiveMiniPlayerSettings }
    var gestures: GesturesSettings { preset.layout.effectiveGesturesSettings }
    var isChanged: Bool { !preset.isBuiltIn }

    func load() async { preset = await service.activePreset() }

    func changeMiniPlayer(_ change: (inout MiniPlayerSettings) -> Void) {
        var new = miniPlayer
        change(&new)
        save { $0.miniPlayerSettings = new }
    }

    func changeGestures(_ change: (inout GesturesSettings) -> Void) {
        var new = gestures
        change(&new)
        save { $0.gesturesSettings = new }
    }

    private func save(_ change: (inout PlayerControlsLayout) -> Void) {
        var layout = preset.layout
        change(&layout)
        let changed = preset.isBuiltIn
            ? LayoutPreset(name: "My controls", isBuiltIn: false, deviceClass: .current, layout: layout)
            : preset.withUpdatedLayout(layout)
        preset = changed
        // One after the other, so that the last change wins.
        let before = saving
        saving = Task {
            await before?.value
            try? await service.savePreset(changed)
            await service.setActivePresetID(changed.id)
        }
    }

    func reset() {
        let original = LayoutPreset.defaultPreset(), copy = preset
        preset = original
        let before = saving
        saving = Task {
            await before?.value
            await service.setActivePresetID(original.id)
            if !copy.isBuiltIn { try? await service.deletePreset(id: copy.id) }
        }
    }
}

#Preview {
    NavigationStack { PlayerControlsSettingsView() }.appEnvironment(.preview)
}
