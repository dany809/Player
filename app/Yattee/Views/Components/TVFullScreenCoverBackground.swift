//
//  TVFullScreenCoverBackground.swift
//  Yattee
//
//  Scheme-adaptive opaque background for tvOS full screen covers.
//

import SwiftUI

extension View {
    /// Gives a tvOS full screen cover an opaque, color-scheme-appropriate
    /// background. No-op on other platforms.
    @ViewBuilder
    func tvFullScreenCoverBackground() -> some View {
        self
    }
}
