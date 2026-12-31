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
            // Not under the status bar, which belongs to the page.
            .background(Color.black, ignoresSafeAreaEdges: [])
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
    /// Where the last video stays when the next one, or its cover, has another shape.
    var alignment = Alignment.center
    /// How large the video of each engine was when its song was on.
    @State private var sizes: [ObjectIdentifier: CGSize] = [:]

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

    private func size(of picture: PlayerLeavingPicture?, id: ObjectIdentifier) -> CGSize {
        guard let picture else { return size }
        if let own = sizes[id] { return own }
        let shape = max(0.2, picture.shape)
        return size.width / shape <= size.height ? CGSize(width: size.width, height: size.width / shape) : CGSize(width: size.height * shape, height: size.height)
    }

    var body: some View {
        let isShown = hasPicture && player.state.showsPicture
        ZStack(alignment: alignment) {
            ForEach(layers) { layer in
                let last = layer.isLeaving ? player.leavingPicture : nil, own = size(of: last, id: layer.id)
                MPVVideoView(backend: layer.engine, playerState: player.state)
                    .frame(width: own.width, height: own.height)
                    .onChange(of: layer.isLeaving ? nil : size, initial: true) { _, new in if let new { sizes[layer.id] = new } }
                    // As one, or the black behind a video would darken the one below while it goes.
                    .compositingGroup()
                    // The first frame has to be there, and enough of what follows
                    .opacity(last != nil ? (last?.fades == nil ? 1 : 0) : isShown ? 1 : 0)
                    .animation(.easeInOut(duration: last?.fades ?? 0.2), value: last != nil ? last?.fades != nil : isShown)
                    .zIndex(layer.isLeaving ? 1 : 0)
                    .allowsHitTesting(!layer.isLeaving)
            }
        }
        .frame(width: size.width, height: size.height, alignment: alignment)
    }
}
