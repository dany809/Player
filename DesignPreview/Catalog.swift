//  Catalog.swift
//  Yattee
//
//  Silent preview fixtures. The inks below are shared by the illustrated
//  covers and the interface. No player, persistence or network dependency.

import Foundation
import SwiftUI

func ink(_ value: Int) -> Color {
    Color(red: Double((value >> 16) & 255) / 255,
          green: Double((value >> 8) & 255) / 255,
          blue: Double(value & 255) / 255)
}

struct DemoTrack: Sendable {
    let title: String
    let artist: String
    let duration: Int
    let paper: Int
    let accent: Int
    let deep: Int
    let light: Int

    init(_ title: String, _ artist: String, _ duration: Int,
         _ paper: Int, _ accent: Int, _ deep: Int, _ light: Int) {
        self.title = title
        self.artist = artist
        self.duration = duration
        self.paper = paper
        self.accent = accent
        self.deep = deep
        self.light = light
    }
}

let catalog = [
    DemoTrack("Afterlight", "Mira Vale", 263, 0xEC6341, 0xFF996F, 0x23171F, 0xFFDEA4),
    DemoTrack("Phase Shift", "Forma", 218, 0x161327, 0xB8A1FF, 0x171428, 0xEFE8FF),
    DemoTrack("Soft Bloom", "Cleo Iris", 224, 0xF6BEB2, 0xFF91A4, 0x2A101A, 0xFFDFD0),
    DemoTrack("Blue Hour", "Sora Lane", 317, 0x1647AE, 0x7CB7FF, 0x101B38, 0xC3E8FF),
    DemoTrack("Palmera", "Sol Leone", 201, 0xFFB735, 0xFFCD71, 0x291C18, 0xFFE5AD),
    DemoTrack("Orbit", "Theo June", 249, 0xCFED65, 0xCFED65, 0x191F17, 0xEBF6C0)
]

func clockText(_ seconds: Int) -> String {
    let tail = seconds % 60
    return "\(seconds / 60):" + (tail < 10 ? "0" : "") + String(tail)
}
