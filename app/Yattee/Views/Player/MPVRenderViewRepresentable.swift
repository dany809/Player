//
//  MPVRenderViewRepresentable.swift
//  Yattee
//
//  SwiftUI representable wrapper for MPVRenderView.
//

import SwiftUI

import UIKit

/// UIViewRepresentable wrapper for MPVRenderView on iOS/tvOS.
/// Uses a container view to properly swap the player view when backend changes.
struct MPVRenderViewRepresentable: UIViewRepresentable {
    let backend: MPVBackend

    /// Optional player state to update PiP availability
    var playerState: PlayerState?

    /// Stretch the video to fill the view instead of letterboxing it (the mini
    /// player's tiny preview, where bars look like a glitch).
    var fillsFrame = false

    func makeUIView(context: Context) -> UIView {
        // Create a container that will hold the actual player view
        let container = MPVContainerView()
        container.backgroundColor = .black
        container.backend = backend
        container.fillsFrame = fillsFrame

        MPVLogging.log("MPVRenderViewRepresentable.makeUIView: creating container",
            details: "hasPlayerView:\(backend.playerView != nil)")

        // Add the backend's player view
        if let playerView = backend.playerView {
            container.setPlayerView(playerView)
        }

        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        MPVLogging.log("MPVRenderViewRepresentable.updateUIView",
            details: "hasPlayerView:\(backend.playerView != nil)")

        // Swap the player view if backend changed
        if let container = uiView as? MPVContainerView,
           let playerView = backend.playerView {
            container.backend = backend
            container.setPlayerView(playerView)
        }

        // Set up PiP - backend handles window availability check internally
        // and will complete setup via onDidMoveToWindow if needed
        backend.setupPiPIfNeeded(in: uiView, playerState: playerState)
    }
}

extension Notification.Name {
    /// Posted (synchronously, object: the player view) when a container adopts
    /// the shared player view — lets the expanded player hide its window in the
    /// same pass the mini player takes the video over.
    static let mpvPlayerViewDidChangeContainer = Notification.Name("mpvPlayerViewDidChangeContainer")
}

/// Container view that properly manages player view swapping
private class MPVContainerView: UIView {
    private weak var currentPlayerView: UIView?
    private let containerID = UUID()

    /// Applied to the backend whenever this container takes the player view
    weak var backend: MPVBackend?
    var fillsFrame = false

    // Track all living containers to enable view transfer on deinit
    private static var livingContainers = NSHashTable<MPVContainerView>.weakObjects()

    override init(frame: CGRect) {
        super.init(frame: frame)
        MPVContainerView.livingContainers.add(self)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        MPVContainerView.livingContainers.add(self)
    }

    deinit {
        MPVLogging.log("MPVContainerView deinit",
            details: "id:\(containerID.uuidString.prefix(8)) hasPlayerView:\(currentPlayerView != nil)")

        // If we have the player view, transfer it to another living container
        if let playerView = currentPlayerView {
            // Find another container that's still alive and in the view hierarchy.
            // Not one that belongs to another engine, such as that of the next song.
            for container in MPVContainerView.livingContainers.allObjects {
                if container !== self && container.window != nil && backend != nil && container.backend === backend {
                    MPVLogging.log("MPVContainerView deinit: transferring player view to surviving container",
                        details: "from:\(containerID.uuidString.prefix(8)) to:\(container.containerID.uuidString.prefix(8))")
                    container.setPlayerView(playerView, force: true)
                    return
                }
            }
            MPVLogging.warn("MPVContainerView deinit: no surviving container to transfer player view to!")

            // Detach the shared view now instead of leaving it bound to this
            // deallocating container: otherwise SwiftUI keeps reconciling a
            // half-alive view and spins the main-thread trait update loop (100%
            // CPU hang when opening a settings detail during playback, issue #956).
            // Guard by superview: currentPlayerView is a stale weak ref when another
            // (not yet windowed) container has stolen the view — don't rip it out.
            if playerView.superview === self {
                playerView.removeFromSuperview()
            }
        }
    }

    /// A player view waiting for this container's first layout (see setPlayerView)
    private weak var pendingPlayerView: UIView?

    override func layoutSubviews() {
        super.layoutSubviews()
        if let playerView = pendingPlayerView, !bounds.isEmpty {
            pendingPlayerView = nil
            setPlayerView(playerView, force: true)
        }
    }

    /// - Parameter force: adopt now even while this container is still unsized.
    func setPlayerView(_ playerView: UIView, force: Bool = false) {
        // Skip only if same view AND actually our subview
        // (weak ref can point to a view that's been stolen by another container)
        if playerView === currentPlayerView && playerView.superview === self {
            MPVLogging.log("MPVContainerView.setPlayerView: same view, skipping")
            return
        }

        // A freshly made container is zero-sized until SwiftUI lays it out.
        // Taking a view that's on screen elsewhere now would show it unsized
        // (blank) there and leave a black hole where it was, so wait for the
        // first layout, where it is sized and redrawn in the same frame.
        if !force && bounds.isEmpty && playerView.window != nil {
            pendingPlayerView = playerView
            setNeedsLayout()
            return
        }
        pendingPlayerView = nil

        // Check if player view is in another container
        let isInAnotherContainer = playerView.superview is MPVContainerView && playerView.superview !== self

        MPVLogging.log("MPVContainerView.setPlayerView: adding view",
            details: "container:\(containerID.uuidString.prefix(8)) wasInOtherContainer:\(isInAnotherContainer) new:\(ObjectIdentifier(playerView))")

        // Remove old view if present (different from the one we're adding)
        if let oldView = currentPlayerView, oldView !== playerView {
            MPVLogging.log("MPVContainerView: removing old view from superview")
            oldView.removeFromSuperview()
        }

        // Add new view - this automatically removes it from its current superview
        playerView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(playerView)
        NSLayoutConstraint.activate([
            playerView.topAnchor.constraint(equalTo: topAnchor),
            playerView.bottomAnchor.constraint(equalTo: bottomAnchor),
            playerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        currentPlayerView = playerView
        backend?.setVideoFillsFrame(fillsFrame)
        backend?.pictureMoved(to: self)
        // Size it (and re-render its framebuffer) before anyone reacts to the move
        if !bounds.isEmpty {
            layoutIfNeeded()
        }
        NotificationCenter.default.post(name: .mpvPlayerViewDidChangeContainer, object: playerView)
    }
}
