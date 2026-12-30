//
//  PlayerIcon.swift
//  Player
//
//  The app's own icons. Pages ask for them by the names Apple gives such icons,
//  and get Apple's where there is none of ours.
//

import SwiftUI

enum PlayerIcon {
    private static let own: [String: String] = [
        "play": "play", "play.fill": "play", "pause.fill": "pause", "forward.fill": "next", "backward.fill": "previous",
        "shuffle": "shuffle", "repeat": "repeat", "repeat.1": "repeat.one", "list.bullet": "queue",
        "text.append": "play.last", "text.line.first.and.arrowtriangle.forward": "play.next", "text.badge.plus": "add",
        "quote.bubble": "lyrics", "moon": "sleep", "moon.fill": "sleep.fill", "headphones": "audio.fill", "video.fill": "video.fill",
        "heart": "heart", "heart.fill": "heart.fill", "heart.slash": "unheart", "square.and.arrow.up": "share",
        "music.note": "song", "music.note.list": "playlists", "list.bullet.rectangle": "playlists", "play.square.stack": "playlists",
        "person.fill": "artist", "person.circle": "artist", "square.stack": "album", "sparkles": "sparkle",
        "magnifyingglass": "search", "xmark": "close", "plus": "plus", "ellipsis": "more", "pencil": "edit",
        "trash": "trash", "trash.fill": "trash", "checkmark": "check", "checkmark.circle": "checkmark.circle",
        "checkmark.circle.fill": "checkmark.circle", "line.3.horizontal": "handle", "arrow.up.arrow.down": "order",
        "slider.horizontal.3": "sound", "square.grid.2x2": "grid", "gear": "settings", "gearshape": "settings", "info.circle": "info",
        "clock": "clock", "clock.arrow.circlepath": "history", "calendar": "calendar", "arrow.clockwise": "retry",
        "wifi.slash": "offline", "wifi.exclamationmark": "offline", "exclamationmark.triangle": "warning",
        "exclamationmark.triangle.fill": "warning", "doc.on.doc": "copy", "link": "link", "bolt.slash": "problem"
    ]

    /// The name of our icon in the app's pictures, if there is one.
    static func own(_ name: String) -> String? { own[name].map { "icon." + $0 } }
}

extension Image {
    init(icon name: String) {
        if let own = PlayerIcon.own(name) { self.init(own) } else { self.init(systemName: name) }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: LocalizedStringKey, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }

    @_disfavoredOverload
    init(_ title: some StringProtocol, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ title: LocalizedStringKey, icon: String, description: Text? = nil) {
        self.init { SwiftUI.Label(title, icon: icon) } description: { description }
    }

    @_disfavoredOverload
    init(_ title: some StringProtocol, icon: String, description: Text? = nil) {
        self.init { SwiftUI.Label(title, icon: icon) } description: { description }
    }
}
