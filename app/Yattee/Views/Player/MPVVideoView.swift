//
//  MPVVideoView.swift
//  Player
//
//  The picture of a video, as mpv draws it. The controls lie on top of it.
//

import SwiftUI

struct MPVVideoView: View {
    let backend: MPVBackend
    let playerState: PlayerState

    var body: some View {
        MPVRenderViewRepresentable(backend: backend, playerState: playerState)
            .background(Color.black)
            // The mini player pauses the drawing when its small picture goes away.
            .onAppear { backend.resumeRendering() }
    }
}

/// The video that plays. While one song crosses into the next, the last video lies over it
/// and goes away as slowly as its sound. Each engine keeps its own view all the time, so
/// that nothing is taken off the screen and put back.
struct PlayerPictures: View {
    let player: PlayerService
    /// Whether the player has a song to show at all.
    let hasPicture: Bool
    let size: CGSize

    private struct Layer: Identifiable {
        let engine: MPVBackend
        var isLeaving = false
        var id: ObjectIdentifier { ObjectIdentifier(engine) }
    }

    private var layers: [Layer] {
        var layers: [Layer] = []
        if hasPicture, let engine = player.currentBackend as? MPVBackend { layers.append(Layer(engine: engine)) }
        if let last = player.leavingPicture?.engine, last !== player.currentBackend { layers.append(Layer(engine: last, isLeaving: true)) }
        return layers
    }

    var body: some View {
        let isShown = hasPicture && player.state.showsPicture
        ZStack {
            ForEach(layers) { layer in
                let last = layer.isLeaving ? player.leavingPicture : nil
                MPVVideoView(backend: layer.engine, playerState: player.state)
                    .frame(width: size.width, height: last.map { size.width / max(0.2, $0.shape) } ?? size.height)
                    // As one, or the black behind a video would darken the one below while it goes.
                    .compositingGroup()
                    // The first frame has to be there, and enough of what follows
                    .opacity(last != nil ? (last?.fades == nil ? 1 : 0) : isShown ? 1 : 0)
                    .animation(.easeInOut(duration: last?.fades ?? 0.2), value: last != nil ? last?.fades != nil : isShown)
                    .zIndex(layer.isLeaving ? 1 : 0)
                    .allowsHitTesting(!layer.isLeaving)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
