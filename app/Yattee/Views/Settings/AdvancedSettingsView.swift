//
//  AdvancedSettingsView.swift
//  Yattee
//
//  Advanced settings including debugging and logging options.
//

import SwiftUI
import Nuke

struct AdvancedSettingsView: View {
    @Environment(\.appEnvironment) private var appEnvironment
    @State private var showingClearDataConfirmation = false
    @State private var userAgentText: String = ""

    // Storage diagnostics state
    @State private var storageDiagnostics: StorageDiagnostics?
    @State private var isScanningStorage = false

    var body: some View {
        SettingsFormContainer {
            streamDetailsSection
            mpvSection
            settingsSection
            storageSection
            developerSection
        }
        .navigationTitle(String(localized: "settings.advanced.title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            String(localized: "settings.advanced.data.clearCache.confirmation"),
            isPresented: $showingClearDataConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "settings.advanced.data.clearCache"), role: .destructive) {
                clearCache()
            }
            Button(String(localized: "common.cancel"), role: .cancel) {}
        }
        .presentationCompactAdaptation(.sheet)
        .onAppear {
            userAgentText = settingsManager.customUserAgent
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var settingsSection: some View {
        if let settingsManager = appEnvironment?.settingsManager {
            userAgentSection(settingsManager: settingsManager)
            deviceNameSection
        }
    }

    @ViewBuilder
    private func userAgentSection(settingsManager: SettingsManager) -> some View {
        SettingsFormSection("settings.advanced.userAgent.sectionTitle", footer: "settings.advanced.userAgent.footer") {
            Toggle(isOn: Binding(
                get: { settingsManager.randomizeUserAgentPerRequest },
                set: {
                    settingsManager.randomizeUserAgentPerRequest = $0
                    appEnvironment?.updateUserAgent()
                }
            )) {
                Label(String(localized: "settings.advanced.userAgent.randomizePerRequest"), systemImage: "shuffle")
            }

            if !settingsManager.randomizeUserAgentPerRequest {
                TextField(
                    String(localized: "settings.advanced.userAgent.placeholder"),
                    text: $userAgentText,
                    axis: .vertical
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .lineLimit(3...6)
                .onChange(of: userAgentText) { _, newValue in
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        settingsManager.customUserAgent = trimmed
                        appEnvironment?.updateUserAgent()
                    }
                }

                Button {
                    settingsManager.randomizeUserAgent()
                    userAgentText = settingsManager.customUserAgent
                    appEnvironment?.updateUserAgent()
                } label: {
                    Label(String(localized: "settings.advanced.userAgent.randomize"), systemImage: "arrow.trianglehead.2.clockwise")
                }
            }
        }
    }

    @ViewBuilder
    private var streamDetailsSection: some View {
        if let settingsManager = appEnvironment?.settingsManager {
            SettingsFormSection(footer: "settings.advanced.stream.showDetails.footer") {
                Toggle(isOn: Binding(
                    get: { settingsManager.showAdvancedStreamDetails },
                    set: { settingsManager.showAdvancedStreamDetails = $0 }
                )) {
                    Label(String(localized: "settings.advanced.stream.showDetails"), systemImage: "list.bullet.rectangle")
                }
            }
        }
    }

    @ViewBuilder
    private var mpvSection: some View {
        if let settingsManager = appEnvironment?.settingsManager {
            SettingsFormSection("settings.advanced.mpv.title") {
                PlatformMenuPicker(selection: Binding(
                    get: { settingsManager.mpvBufferSeconds },
                    set: { settingsManager.mpvBufferSeconds = $0 }
                )) {
                    ForEach(Self.mpvBufferOptions, id: \.self) { seconds in
                        Text(formatBufferOption(seconds)).tag(seconds)
                    }
                } label: {
                    Label(String(localized: "settings.advanced.mpv.buffer"), systemImage: "hourglass")
                }

                Toggle(isOn: Binding(
                    get: { settingsManager.mpvUseEDLStreams },
                    set: { settingsManager.mpvUseEDLStreams = $0 }
                )) {
                    Label(String(localized: "settings.advanced.mpv.edl"), systemImage: "arrow.trianglehead.merge")
                }

                SettingsNavigationRow("settings.advanced.mpv.options", systemImage: "slider.horizontal.3") {
                    MPVOptionsSettingsView()
                }
            }
        }
    }

    private static let mpvBufferOptions: [Double] = [1.0, 2.0, 3.0, 4.0, 5.0]

    private func formatBufferOption(_ seconds: Double) -> String {
        if seconds == 1.0 {
            return String(localized: "settings.advanced.mpv.bufferSecond")
        } else {
            return String(localized: "settings.advanced.mpv.bufferSeconds \(Int(seconds))")
        }
    }

    @ViewBuilder
    private var storageSection: some View {
        SettingsFormSection("settings.advanced.storage.title") {
            // Storage diagnostic button
            HStack {
                Button {
                    runStorageDiagnostics()
                } label: {
                    Label(String(localized: "settings.advanced.storage.scan"), systemImage: "internaldrive")
                }
                .disabled(isScanningStorage)

                if isScanningStorage {
                    ProgressView()
                        .controlSize(.small)
                } else if let diagnostics = storageDiagnostics {
                    Text(diagnostics.formattedTotal)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            // Show storage breakdown if scanned
            if let diagnostics = storageDiagnostics {
                ForEach(diagnostics.items.sorted(by: { $0.size > $1.size }).prefix(10)) { item in
                    HStack {
                        Text(item.name)
                            .font(.subheadline)
                        Spacer()
                        Text(formatBytes(item.size))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Clear cache button
            HStack {
                Button(role: .destructive) {
                    showingClearDataConfirmation = true
                } label: {
                    Label(String(localized: "settings.advanced.data.clearCache"), systemImage: "trash")
                }
                Spacer()
            }
        } footer: {
            if storageDiagnostics == nil {
                Text(String(localized: "settings.advanced.storage.tapToScan"))
            }
        }
    }

    @ViewBuilder
    private var deviceNameSection: some View {
        if let settingsManager = appEnvironment?.settingsManager {
            SettingsFormSection("settings.advanced.remoteControl.sectionTitle") {
                TextField(
                    LocalNetworkService.systemDeviceName,
                    text: Binding(
                        get: { settingsManager.remoteControlCustomDeviceName },
                        set: { newValue in
                            settingsManager.remoteControlCustomDeviceName = newValue
                            appEnvironment?.localNetworkService.updateDeviceName()
                        }
                    )
                )
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

                Toggle(isOn: Binding(
                    get: { settingsManager.remoteControlHideWhenBackgrounded },
                    set: { settingsManager.remoteControlHideWhenBackgrounded = $0 }
                )) {
                    Label(String(localized: "remoteControl.hideWhenBackgrounded"), systemImage: "moon.fill")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "settings.advanced.remoteControl.footer"))
                    Text(String(localized: "settings.advanced.remoteControl.hideWhenBackgrounded.footer"))
                }
            }
        }
    }

    @ViewBuilder
    private var developerSection: some View {
        SettingsFormSection(footer: "settings.developer.footer") {
            SettingsNavigationRow("settings.developer.title", systemImage: "hammer") {
                DeveloperSettingsView()
            }

            if appEnvironment?.legacyMigrationService.hasLegacyDataToImport() == true {
                SettingsNavigationRow("migration.accounts.title", systemImage: "person.badge.key") {
                    LegacyDataImportView()
                }
            }
        }
    }

    // MARK: - Computed Properties

    private var settingsManager: SettingsManager {
        appEnvironment?.settingsManager ?? SettingsManager()
    }

    // MARK: - Actions

    private func clearCache() {
        Task {
            // Clear Nuke image cache
            ImageLoadingService.shared.clearCache()

            // Clear DeArrow cache
            await appEnvironment?.deArrowBrandingProvider.clearCache()

            // Clear URL cache
            URLCache.shared.removeAllCachedResponses()

            // Clear temp directory (can contain large leftover files from playback)
            let tempURL = FileManager.default.temporaryDirectory
            if let contents = try? FileManager.default.contentsOfDirectory(at: tempURL, includingPropertiesForKeys: nil, options: []) {
                for item in contents {
                    try? FileManager.default.removeItem(at: item)
                }
                LoggingService.shared.info("Cleared \(contents.count) temp files", category: .general)
            }

            // Clear system cache directories
            if let cachesURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let systemCacheDirs = [
                    "com.apple.nsurlsessiond",
                    "com.apple.nsurlcache",
                    "fsCachedData"
                ]
                for dirName in systemCacheDirs {
                    let dirURL = cachesURL.appendingPathComponent(dirName)
                    if FileManager.default.fileExists(atPath: dirURL.path) {
                        try? FileManager.default.removeItem(at: dirURL)
                    }
                }
            }

            // Log the action
            LoggingService.shared.info("All caches and temp files cleared by user", category: .general)
        }
    }

    private func runStorageDiagnostics() {
        isScanningStorage = true
        let diagnostics = scanAppStorage()
        diagnostics.logDiagnostics()
        storageDiagnostics = diagnostics
        isScanningStorage = false
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        AdvancedSettingsView()
    }
}
