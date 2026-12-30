//
//  SoundSettingsView.swift
//  Player
//

import SwiftUI

struct SoundSettingsView: View {
    @State private var sound = PlayerSound.shared

    var body: some View {
        SettingsFormContainer {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Crossfade") {
                            crossfade.monospacedDigit()
                        }
                        Slider(value: $sound.choices.crossfade, in: 0...12, step: 1) { Text("Crossfade") }
                            minimumValueLabel: { Text("0").font(.caption).foregroundStyle(.secondary) }
                            maximumValueLabel: { Text("12").font(.caption).foregroundStyle(.secondary) }
                            .accessibilityValue(crossfade)
                    }
                    .padding(.vertical, 2)
                    Toggle("Albums without pauses", isOn: $sound.choices.joinsAlbums)
                    Toggle("Gentle fades", isOn: $sound.choices.fades)
                } header: {
                    Text("From song to song")
                } footer: {
                    Text("Crossfade lets a song fade out while the next one starts. It works in Audio mode. Gentle fades soften play, pause and skip.")
                }
                Section {
                    Toggle("Same loudness for all songs", isOn: $sound.choices.levels)
                } footer: {
                    Text("Loud songs are turned down to the level of the others, using what YouTube measured. The first seconds of a song may still be louder.")
                }
                Section {
                    Toggle("Equalizer", isOn: $sound.choices.equalizer.animation(.snappy))
                    if sound.choices.equalizer {
                        presets
                        PlayerBands(bands: $sound.choices.bands)
                            .frame(height: 210)
                            .padding(.vertical, 6)
                    }
                } footer: {
                    if sound.choices.equalizer { Text("Drag the bars. A change is heard after a moment.") }
                }
            }
            .listRowBackground(Color.playerCard)
        }
        .navigationTitle("Sound")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var crossfade: Text {
        switch Int(sound.choices.crossfade) {
        case 0: Text("Off")
        case 1: Text("1 second")
        case let seconds: Text("\(seconds) seconds")
        }
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PlayerSound.presets) { preset in
                    let isOn = preset.bands == sound.choices.bands
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.snappy) { sound.choices.bands = preset.bands }
                    } label: {
                        Text(preset.id)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isOn ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.primary))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.primary.opacity(0.09)), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PlayerPressStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
    }
}

/// One bar for each part of the sound, from the lowest to the highest.
private struct PlayerBands: View {
    @Binding var bands: [Double]
    private let most = 12.0

    var body: some View {
        HStack(spacing: 0) {
            ForEach(bands.indices, id: \.self) { index in
                VStack(spacing: 8) {
                    bar(index)
                    Text(name(index)).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).fixedSize()
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel("\(PlayerSound.frequencies[index]) hertz")
                .accessibilityValue("\(Int(bands[index].rounded())) decibels")
                .accessibilityAdjustableAction { direction in
                    set(index, bands[index] + (direction == .increment ? 1 : -1))
                }
            }
        }
    }

    private func name(_ index: Int) -> String {
        let frequency = PlayerSound.frequencies[index]
        return frequency >= 1000 ? "\(frequency / 1000)k" : "\(frequency)"
    }

    private func bar(_ index: Int) -> some View {
        GeometryReader { space in
            let height = space.size.height, middle = height / 2
            let length = CGFloat(abs(bands[index]) / most) * (middle - 8)
            ZStack {
                Capsule().fill(Color.primary.opacity(0.10)).frame(width: 6)
                Capsule().fill(.tint).frame(width: 6, height: length + 6)
                    .offset(y: (bands[index] >= 0 ? -1 : 1) * length / 2)
                Circle().fill(.primary).frame(width: 18, height: 18)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .offset(y: CGFloat(-bands[index] / most) * (middle - 9))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            // Up and down only, so that the page still scrolls beside the bars.
            .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                set(index, Double((middle - drag.location.y) / (middle - 9)) * most)
            })
        }
    }

    private func set(_ index: Int, _ value: Double) {
        // Every half decibel, and it catches in the middle.
        var value = (min(most, max(-most, value)) * 2).rounded() / 2
        if abs(value) < 0.8 { value = 0 }
        guard value != bands[index] else { return }
        if value == 0 || abs(value) == most { UISelectionFeedbackGenerator().selectionChanged() }
        bands[index] = value
    }
}

#Preview {
    NavigationStack { SoundSettingsView() }
}
