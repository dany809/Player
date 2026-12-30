//
//  AppearanceSettingsView.swift
//  Yattee
//
//  Appearance settings with theme and accent color selection.
//

import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment

    var body: some View {
        SettingsFormContainer {
            if let settings = appEnvironment?.settingsManager {
                ThemeSection(settings: settings)
                AppIconSection(settings: settings)
                AccentColorSection(settings: settings)
                HomeSection(settings: settings)
                if SettingsManager.deviceSupportsHaptics { HapticsSection(settings: settings) }
            }
        }
        .navigationTitle("Colors and app icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HomeSection: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        SettingsFormSection("Home") {
            Stepper(value: $settings.homeSectionItemsLimit, in: 3...20) {
                LabeledContent("Songs in each row", value: "\(settings.homeSectionItemsLimit)")
            }
        }
    }
}

private struct HapticsSection: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        SettingsFormSection("settings.haptics.title") {
            Toggle("Feel the buttons", isOn: $settings.hapticFeedbackEnabled)
            if settings.hapticFeedbackEnabled {
                Picker(String(localized: "settings.haptics.intensity"), selection: $settings.hapticFeedbackIntensity) {
                    ForEach(HapticFeedbackIntensity.allCases.filter { $0 != .off }, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
        }
    }
}

// MARK: - Theme Section

private struct ThemeSection: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        SettingsFormSection("settings.appearance.theme.header") {
            Picker(
                String(localized: "settings.appearance.theme"),
                selection: $settings.theme
            ) {
                ForEach(AppTheme.allCases, id: \.self) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - App Icon Section

private struct AppIconSection: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        SettingsFormSection("settings.appearance.appIcon.header") {
            NavigationLink {
                AppIconPickerView(settings: settings)
            } label: {
                HStack {
                    Image(settings.appIcon.previewImageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                    Text(settings.appIcon.displayName)
                }
            }
        }
    }
}

private struct AppIconPickerView: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("A look for every mood").font(.title2.bold())
                Text("Choose the icon that appears on your Home Screen.").font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 12)], spacing: 12) {
                    ForEach(AppIcon.allCases, id: \.self) { appIcon in
                        Button {
                            settings.appIcon = appIcon
                        } label: {
                            VStack(spacing: 10) {
                                Image(appIcon.previewImageName)
                                    .resizable().scaledToFit()
                                    .frame(width: 80, height: 80)
                                    .clipShape(RoundedRectangle(cornerRadius: 18))
                                    .shadow(color: .black.opacity(0.13), radius: 7, y: 4)
                                Text(appIcon.displayName).font(.subheadline.weight(.semibold))
                                Image(systemName: settings.appIcon == appIcon ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(settings.appIcon == appIcon ? Color.accentColor : Color.secondary)
                                if let author = appIcon.author {
                                    Text(author).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 158)
                            .padding(8)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
                            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(settings.appIcon == appIcon ? Color.accentColor : Color.primary.opacity(0.06), lineWidth: settings.appIcon == appIcon ? 2 : 1).allowsHitTesting(false) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(settings.appIcon == appIcon ? .isSelected : [])
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle(String(localized: "settings.appearance.appIcon.header"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Accent Color Section

private struct AccentColorSection: View {
    @Bindable var settings: SettingsManager

    var body: some View {
        SettingsFormSection("settings.appearance.accentColor.header", footer: "The first one takes its color from the song.") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 50))], spacing: 16) {
                ForEach(AccentColor.presets, id: \.self) { color in
                    AccentColorButton(accentColor: color, isSelected: settings.accentColor == color) { settings.accentColor = color }
                }
                CustomAccentColorButton(selection: $settings.accentColor, customColor: $settings.customAccentColor)
            }
            .padding(.vertical, 8)
        }
    }
}

// MARK: - Accent Color Button

private struct AccentColorButton: View {
    let accentColor: AccentColor
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                Circle()
                    // The default follows the song.
                    .fill(accentColor == .default ? PlayerAmbience.shared.tint : accentColor.color)
                    .frame(width: 40, height: 40)

                if isSelected {
                    Circle()
                        .strokeBorder(.white, lineWidth: 3)
                        .frame(width: 40, height: 40)

                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accentColor.displayName)
    }
}

// MARK: - Custom Accent Color Button

private struct CustomAccentColorButton: View {
    @Binding var selection: AccentColor
    @Binding var customColor: Color

    private var isSelected: Bool { selection == .custom }

    private var pickedColor: Binding<Color> {
        Binding(
            get: { customColor },
            set: { newColor in
                customColor = newColor
                selection = .custom
            }
        )
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(customColor)
                .frame(width: 40, height: 40)
                .opacity(isSelected ? 1 : 0)

            ColorPicker(
                String(localized: "settings.appearance.accentColor.custom"),
                selection: pickedColor,
                supportsOpacity: false
            )
            .labelsHidden()

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(String(localized: "settings.appearance.accentColor.custom"))
    }
}

// MARK: - Theme Display Names

extension AppTheme {
    var displayName: String {
        switch self {
        case .system: return String(localized: "settings.appearance.theme.system")
        case .light: return String(localized: "settings.appearance.theme.light")
        case .dark: return String(localized: "settings.appearance.theme.dark")
        }
    }
}

// MARK: - Accent Color Display Names

extension AccentColor {
    var displayName: String {
        switch self {
        case .default: return String(localized: "settings.appearance.accentColor.default")
        case .red: return String(localized: "settings.appearance.accentColor.red")
        case .pink: return String(localized: "settings.appearance.accentColor.pink")
        case .orange: return String(localized: "settings.appearance.accentColor.orange")
        case .yellow: return String(localized: "settings.appearance.accentColor.yellow")
        case .green: return String(localized: "settings.appearance.accentColor.green")
        case .teal: return String(localized: "settings.appearance.accentColor.teal")
        case .blue: return String(localized: "settings.appearance.accentColor.blue")
        case .purple: return String(localized: "settings.appearance.accentColor.purple")
        case .indigo: return String(localized: "settings.appearance.accentColor.indigo")
        case .custom: return String(localized: "settings.appearance.accentColor.custom")
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        AppearanceSettingsView()
    }
    .appEnvironment(.preview)
}
