//
//  PlayerLibraryProblem.swift
//  Player
//
//  Says so when favorites, playlists and history couldn't be opened, and what
//  can be done. Nothing is ever deleted here.
//

#if os(iOS)
import SwiftUI
import UIKit

/// Lets the card on Home ask the question again.
@MainActor @Observable
final class PlayerLibraryHelp {
    static let shared = PlayerLibraryHelp()
    var isAsking = false
}

extension View {
    /// Watches over the library for as long as the app is open.
    func guardsLibrary(_ environment: AppEnvironment) -> some View {
        modifier(PlayerLibraryGuard(data: environment.dataManager, toasts: environment.toastManager))
    }
}

private struct PlayerLibraryGuard: ViewModifier {
    let data: DataManager
    let toasts: ToastManager
    @State private var help = PlayerLibraryHelp.shared
    @State private var hasAsked = false
    @State private var isStartingOver = false

    func body(content: Content) -> some View {
        content
            .onAppear(perform: check)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in check() }
            // Its files can't be read before the iPhone was unlocked once.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                data.reopenStore()
            }
            .alert("Your library didn’t open", isPresented: $help.isAsking) {
                Button("Try Again", action: tryAgain)
                Button("Start Fresh…", role: .destructive) { isStartingOver = true }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Nothing was deleted. Your favorites, playlists and history are still on this iPhone. Until they open again, new changes aren’t kept.")
            }
            .alert("Start with an empty library?", isPresented: $isStartingOver) {
                Button("Start Fresh", role: .destructive, action: startFresh)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The old one is set aside on this iPhone. It is not deleted.")
            }
    }

    /// Asks once. After that the card on Home stays.
    private func check() {
        guard data.storeProblem != nil, UIApplication.shared.applicationState != .background, !data.reopenStore(), !hasAsked else { return }
        hasAsked = true
        help.isAsking = true
    }

    private func tryAgain() {
        if data.reopenStore() {
            toasts.showSuccess(String(localized: "Your library is back"))
        } else {
            toasts.showError(String(localized: "It still doesn’t open"), subtitle: String(localized: "Restarting the iPhone can help"))
        }
    }

    private func startFresh() {
        if data.startFreshStore() {
            toasts.showSuccess(String(localized: "New library started"))
        } else {
            toasts.showError(String(localized: "Couldn’t start a new library"), subtitle: String(localized: "Is there free space on this iPhone?"))
        }
    }
}

/// On top of Home for as long as the library is closed.
struct PlayerLibraryCard: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button { PlayerLibraryHelp.shared.isAsking = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(Color.playerAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your library didn’t open").font(.subheadline.weight(.semibold))
                    Text("New changes aren’t kept. Tap for help.").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .background(Color.playerCard, in: shape)
            .playerEdge(shape, strength: 0.6)
            .contentShape(shape)
        }
        .buttonStyle(PlayerPressStyle(scale: 0.98))
        .padding(.horizontal, PlayerLayout.margin)
        .padding(.top, 22)
    }
}
#endif
