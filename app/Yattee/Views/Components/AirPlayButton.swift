//
//  AirPlayButton.swift
//  Player
//
//  The system's button for choosing where the sound comes out.
//

import AVKit
import SwiftUI
import UIKit

struct AirPlayButton: UIViewRepresentable {
    /// The color of the system's icon. `.clear` leaves only the button, for an icon of the app's own.
    var tintColor: UIColor = .white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let button = AVRoutePickerView()
        color(button)
        return button
    }

    func updateUIView(_ button: AVRoutePickerView, context: Context) { color(button) }

    private func color(_ button: AVRoutePickerView) {
        button.tintColor = tintColor
        // Another color while the sound goes to a speaker or to headphones. It would
        // show the system's icon under the app's own.
        button.activeTintColor = tintColor
    }
}
