//
//  VideoSwipeActionsModifier.swift
//  Player
//
//  What a song offers when its row is swiped: play it next, share it, and
//  whatever the page adds.
//

import SwiftUI

private struct VideoSwipeActionsModifier: ViewModifier {
    @Environment(\.appEnvironment) private var appEnvironment
    let video: Video
    let fixedActions: [SwipeAction]

    func body(content: Content) -> some View {
        content.swipeActions(actionsArray: [playNext, share] + fixedActions)
    }

    private var playNext: SwipeAction {
        SwipeAction(
            symbolImage: "text.line.first.and.arrowtriangle.forward", tint: Color(uiColor: .systemBackground), background: .primary,
            name: String(localized: "swipeAction.playNext")
        ) { reset in
            PlayerTips.shared.learn(.swipe)
            appEnvironment?.playNext(video)
            reset()
        }
    }

    private var share: SwipeAction {
        SwipeAction(
            symbolImage: "square.and.arrow.up", tint: .primary, background: .primary.opacity(0.16), name: String(localized: "swipeAction.share")
        ) { reset in
            PlayerTips.shared.learn(.swipe)
            openShareSheet()
            reset()
        }
    }

    private func openShareSheet() {
        let sheet = UIActivityViewController(
            activityItems: PlayerShareItem.items(PlayerShared(video, in: appEnvironment)), applicationActivities: nil
        )
        // The full player's window lies over the others, so it goes on top of that.
        guard var top = UIApplication.shared.foregroundWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        // On iPad it is a popover, which needs a place to come from.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
    }
}

extension AppEnvironment {
    /// Next is now when nothing plays yet. A song that waits already moves up.
    func playNext(_ song: Video) {
        let state = playerService.state
        guard state.currentVideo != nil else { return playerService.openVideo(song) }
        if let place = state.queue.firstIndex(where: { $0.video.id == song.id }) {
            if place > 0 { queueManager.moveQueueItem(from: place, to: 0) }
        } else {
            queueManager.playNext(song)
        }
        toastManager.showSuccess(String(localized: "linkAction.done.playNext", defaultValue: "Playing next"), subtitle: song.title)
    }

    func addToQueue(_ song: Video) {
        guard playerService.state.currentVideo != nil else { return playerService.openVideo(song) }
        queueManager.addToQueue(song)
        toastManager.showSuccess(String(localized: "linkAction.done.queue", defaultValue: "Added to queue"), subtitle: song.title)
    }
}

extension View {
    /// - Parameter fixedActions: What only this page offers, such as removing the song from it.
    func videoSwipeActions(video: Video, fixedActions: [SwipeAction] = []) -> some View {
        modifier(VideoSwipeActionsModifier(video: video, fixedActions: fixedActions))
    }
}
