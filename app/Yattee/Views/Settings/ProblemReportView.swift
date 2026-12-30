//
//  ProblemReportView.swift
//  Player
//
//  The last crash, and what the app did, to share with whoever can help.
//

import SwiftUI
import UniformTypeIdentifiers

struct ProblemReportView: View {
    @AppStorage("loggingEnabled") private var isLogging = false
    @State private var crash = PlayerCrashLog.crash

    var body: some View {
        SettingsFormContainer {
            Group {
                Section {
                    if let crash {
                        LabeledContent("Last crash", value: crash.date.formatted(date: .abbreviated, time: .shortened))
                        ShareLink(item: PlayerReport(name: "Player crash", text: crash.text), preview: SharePreview("Player crash log")) {
                            Label("Share the crash log", image: "icon.share")
                        }
                        Button("Forget it", role: .destructive) {
                            PlayerCrashLog.forget()
                            withAnimation { self.crash = nil }
                        }
                    } else {
                        Label("No crash since the last one was cleared", image: "icon.checkmark.circle")
                    }
                } header: {
                    Text("Crashes")
                } footer: {
                    Text("The log says where in the app it stopped, with the version of Player and iOS. No songs and no searches are in it.")
                }
                Section {
                    Toggle("Write down what the app does", isOn: $isLogging)
                    if isLogging {
                        NavigationLink { LogViewerView() } label: { Label("Look at it", image: "icon.songs") }
                        ShareLink(item: PlayerReport(name: "Player log", text: nil), preview: SharePreview("Player log")) {
                            Label("Share it", image: "icon.share")
                        }
                    }
                } header: {
                    Text("Activity log")
                } footer: {
                    Text("Turn it on, do again what went wrong, then share it. It has the names of songs in it, and stays on this iPhone until you share it.")
                }
            }
            .listRowBackground(Color.playerCard)
        }
        .onChange(of: isLogging) { _, isOn in LoggingService.shared.isEnabled = isOn }
        .navigationTitle("Report a problem")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A text that is shared as a file. Without a text, it is the activity log of
/// the moment it is shared.
private struct PlayerReport: Transferable {
    let name: String
    let text: String?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { report in
            let text = if let text = report.text { text } else { await MainActor.run { LoggingService.shared.exportLogs() } }
            let file = FileManager.default.temporaryDirectory.appending(path: report.name + ".txt")
            try Data(text.utf8).write(to: file)
            return SentTransferredFile(file)
        }
    }
}

#Preview {
    NavigationStack { ProblemReportView() }.appEnvironment(.preview)
}
