# Player Ultimate UI Upgrade

## What changed

### Visual / UX
- Mini player restyled with a glass-material look.
- Playback deck restyled with a glass card look.
- Saved/favorites visuals now use heart icons in key navigation areas.
- Default app icon refreshed to a cleaner glassy music-note logo.

### Favorites
- Added a one-tap heart/favorite button to the mini player.
- Added a one-tap Favorite/Favorited button to the playback deck.
- Video info favorite action now uses a heart icon and Favorite/Favorited copy.
- Favorites use the existing bookmark storage underneath, so it stays compatible with current saved data.

### Multiple logos in Settings
Added extra switchable app icons:
- Glass (default)
- Classic
- Nightwave
- Sunset
- Mascot

## Main files touched
- `Yattee/Views/Player/MiniPlayerView.swift`
- `Yattee/Views/Components/PlayerVisualStyle.swift`
- `Yattee/Views/Video/VideoInfoView.swift`
- `Yattee/Core/Settings/SettingsTypes.swift`
- `Yattee/Info.plist`
- icon assets / alternate icon assets

## Notes
- This is a source package update. It still needs to be opened and built in Xcode.
- I focused on UI/UX improvements without disturbing the main playback architecture.
