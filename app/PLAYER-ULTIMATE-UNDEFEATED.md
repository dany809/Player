# Player Ultimate Undefeated

This version builds on Player Ultimate 3.1. It is a music-first iOS redesign, not a change to the streaming provider, server connection or authentication implementation.

## Redesigned surfaces
- Listen Now: time-of-day greeting, native glass search entry, direct Favorites, Playlists, Recently Played and Downloads cards. Additional configurable utilities are collapsed into More library tools. Existing library and history remain accessible.
- Search: redesigned header, eight genre/mood shortcuts, compact track-list styling, square list artwork, reduced metadata and one-tap favorite controls in both result layouts.
- Favorites: existing persistent bookmark data, dedicated liked-songs header, count, Play All, Shuffle, favorite controls on rows and cards.
- Playlists: one-tap favorite on rows and dedicated shuffle control; existing playback queue and remote continuation logic preserved.
- Now Playing: large artwork in audio mode, muted artwork backdrop, centered transport, independent buttons for shuffle, repeat (including repeat one), queue, add to playlist, heart, audio/video mode, sleep timer (5–120 min). Shuffle and repeat share the existing queue-mode state, so they are mutually exclusive. Existing detailed information is still available, but collapsed by default in the iOS info panel.
- Mini player: native material, heart state and haptic feedback. Existing presets remain.
- Settings: branded header, prioritized music options, organized connections and other preferences, visual six-icon gallery. Original Player remains selectable.
- Download screen: Wi-Fi/cellular selector from 3.1 with a glass card. Wi-Fi only remains the default until enabled. iOS cellular permission and data charges still apply.
- Play on tap: enabled by default for remote tracks to skip the queue-choice popup; turn off in Quick settings to restore the previous behavior. Resume prompts and long-press queue options remain.

## Compatibility / validation
- Retains existing app bundle identifiers, local storage keys, server configuration, download/network logic and playback services. Install with the same signing identity to retain app data, subject to iOS/sideloading behavior.
- Corrected an inherited closure syntax issue in PerformanceCounters.swift without changing its behavior.
- Source syntax parse for the iOS target, ZIP CRC checks and asset metadata validation are performed in the packaging environment. An Xcode build and physical iPhone testing are required; no claim of verified runtime performance or successful IPA compilation is made.
- New advanced features such as crossfade, gapless streaming, synchronized lyrics, equalizer and recommendation algorithms are not implemented by this release.

## GitHub build
Upload this ZIP to the same repo. Keep the archive name your existing successful workflow expects, or update only its unzip filename to `Player-Ultimate-Undefeated-source.zip`. The root folder inside the ZIP remains `Player-Yattee/`.
