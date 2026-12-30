//
//  QueueManagementSheet.swift
//  Player
//
//  The queue, over the player.
//

import SwiftUI

struct QueueManagementSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appEnvironment) private var appEnvironment

    private var state: PlayerState? { appEnvironment?.playerService.state }

    var body: some View {
        NavigationStack {
            QueueListView(onPlay: { dismiss() })
                .navigationTitle(appEnvironment?.queueManager.currentQueueSourceLabel ?? String(localized: "queue.sheet.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { modes }
                    sheetCloseToolbarItem { dismiss() }
                }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
        // Lit by the song, like the player it belongs to.
        .presentationBackground { PlayerNowPlayingBackdrop().overlay(Color.black.opacity(0.3)) }
        .environment(\.colorScheme, .dark)
    }

    private var modes: some View {
        Menu {
            ForEach(QueueMode.allCases, id: \.self) { mode in
                Button { state?.queueMode = mode } label: { Label(mode.displayName, icon: mode.icon) }
                    .disabled(state?.queueMode == mode)
            }
        } label: {
            Image(icon: state?.queueMode.icon ?? "list.bullet").foregroundStyle(.primary)
        }
        .accessibilityLabel("Shuffle and repeat")
        .accessibilityValue(state?.queueMode.displayName ?? QueueMode.normal.displayName)
    }
}

#Preview {
    Text("Tap to open").sheet(isPresented: .constant(true)) { QueueManagementSheet().appEnvironment(.preview) }
}
