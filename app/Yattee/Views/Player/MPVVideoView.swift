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
