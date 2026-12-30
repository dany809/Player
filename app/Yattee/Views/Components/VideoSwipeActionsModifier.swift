//
//  VideoSwipeActionsModifier.swift
//  Yattee
//
//  View modifier that applies configurable swipe actions to video rows.
//

import SwiftUI

#if !os(tvOS)
/// View modifier that applies user-configurable swipe actions plus fixed context-specific actions.
struct VideoSwipeActionsModifier: ViewModifier {
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.presentAppSheet) private var presentAppSheet

    let video: Video
    var fixedActions: [SwipeAction] = []

    func body(content: Content) -> some View {
        content
            .swipeActions(actionsArray: allActions())
    }

    private var visibleActions: [VideoSwipeAction] {
        guard let appEnvironment else { return [] }
        let actions = appEnvironment.settingsManager.visibleVideoSwipeActions()
        #if os(iOS)
        let hasQueue = appEnvironment.queueManager.isQueueEnabled
        return actions.filter { action in
            switch action {
            case .playNext, .addToQueue: hasQueue
            default: true
            }
        }
        #else
        return actions
        #endif
    }

    /// Next is now when nothing plays yet.
    private func playNext() {
        guard let appEnvironment else { return }
        guard appEnvironment.playerService.state.currentVideo != nil else {
            appEnvironment.playerService.openVideo(video)
            return
        }
        appEnvironment.queueManager.playNext(video)
        appEnvironment.toastManager.showSuccess(
            String(localized: "linkAction.done.playNext", defaultValue: "Playing next"), subtitle: video.title
        )
    }

    private func allActions() -> [SwipeAction] {
        var actions = visibleActions.map { swipeAction(for: $0) }
        actions.append(contentsOf: fixedActions)
        return actions
    }

    private func swipeAction(for action: VideoSwipeAction) -> SwipeAction {
        switch action {
        case .playNext:
            return SwipeAction(
                symbolImage: action.symbolImage,
                tint: action.tint,
                background: action.backgroundColor,
                name: action.displayName
            ) { reset in
                playNext()
                reset()
            }

        case .addToQueue:
            return SwipeAction(
                symbolImage: action.symbolImage,
                tint: action.tint,
                background: action.backgroundColor,
                name: action.displayName
            ) { reset in
                appEnvironment?.queueManager.addToQueue(video)
                appEnvironment?.toastManager.showSuccess(
                    String(localized: "linkAction.done.queue", defaultValue: "Added to queue"), subtitle: video.title
                )
                reset()
            }

        case .share:
            return SwipeAction(
                symbolImage: action.symbolImage,
                tint: action.tint,
                background: action.backgroundColor,
                name: action.displayName
            ) { reset in
                shareVideo()
                reset()
            }

        case .videoInfo:
            return SwipeAction(
                symbolImage: action.symbolImage,
                tint: action.tint,
                background: action.backgroundColor,
                name: action.displayName
            ) { reset in
                appEnvironment?.navigationCoordinator.navigate(to: .video(.loaded(video)))
                reset()
            }

        case .goToChannel:
            return SwipeAction(
                symbolImage: action.symbolImage,
                tint: action.tint,
                background: action.backgroundColor,
                name: action.displayName
            ) { reset in
                appEnvironment?.navigationCoordinator.navigateToArtist(of: video)
                reset()
            }

        case .addToBookmarks:
            return bookmarkSwipeAction(action: action)

        case .addToPlaylist:
            return SwipeAction(
                symbolImage: action.symbolImage,
                tint: action.tint,
                background: action.backgroundColor,
                name: action.displayName
            ) { reset in
                presentAppSheet(.addToPlaylist(video))
                reset()
            }

        case .markWatched:
            return watchedSwipeAction(action: action)
        }
    }

    private func bookmarkSwipeAction(action: VideoSwipeAction) -> SwipeAction {
        let isBookmarked = appEnvironment?.dataManager.isBookmarked(videoID: video.id.videoID) ?? false

        return SwipeAction(
            symbolImage: isBookmarked ? "heart.slash" : action.symbolImage,
            tint: action.tint,
            background: action.backgroundColor,
            name: isBookmarked ? String(localized: "video.context.removeFromBookmarks") : action.displayName
        ) { reset in
            if isBookmarked {
                appEnvironment?.dataManager.removeBookmark(for: video.id.videoID)
            } else {
                appEnvironment?.dataManager.addBookmark(for: video)
            }
            reset()
        }
    }

    private func watchedSwipeAction(action: VideoSwipeAction) -> SwipeAction {
        let isWatched = appEnvironment?.dataManager.watchEntry(for: video.id.videoID)?.isFinished ?? false

        return SwipeAction(
            symbolImage: isWatched ? "eye.slash" : action.symbolImage,
            tint: action.tint,
            background: action.backgroundColor,
            name: action.displayName
        ) { reset in
            if isWatched {
                appEnvironment?.dataManager.markAsUnwatched(videoID: video.id.videoID)
            } else {
                appEnvironment?.dataManager.markAsWatched(video: video)
            }
            reset()
        }
    }

    private func shareVideo() {
        #if os(iOS)
        let activityVC = UIActivityViewController(
            activityItems: PlayerShareItem.items(PlayerShared(video, in: appEnvironment)),
            applicationActivities: nil
        )
        // The key window is the expanded player's while it is up, so the
        // share sheet opens above it rather than behind it.
        if let rootVC = UIApplication.shared.foregroundWindow?.rootViewController {
            // Find the top-most view controller
            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }
            // On iPad UIActivityViewController is presented as a popover and
            // requires an anchor; without sourceView/barButtonItem UIKit aborts
            // in -[UIPopoverPresentationController presentationTransitionWillBegin].
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = topVC.view
                popover.sourceRect = CGRect(x: topVC.view.bounds.midX,
                                            y: topVC.view.bounds.midY,
                                            width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            topVC.present(activityVC, animated: true)
        }
        #elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString((appEnvironment?.shareURL(for: video) ?? video.shareURL).absoluteString, forType: .string)
        #endif
    }

}

// MARK: - View Extension

extension View {
    /// Applies user-configurable video swipe actions with optional fixed context-specific actions.
    ///
    /// - Parameters:
    ///   - video: The video to apply swipe actions for.
    ///   - fixedActions: Context-specific fixed actions (e.g., delete for history).
    ///                   These appear to the right of configurable actions.
    func videoSwipeActions(
        video: Video,
        fixedActions: [SwipeAction] = []
    ) -> some View {
        modifier(VideoSwipeActionsModifier(video: video, fixedActions: fixedActions))
    }
}
#endif
