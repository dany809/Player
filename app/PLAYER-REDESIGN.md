# Player visual edition — Yattee source fork

This source package is a native SwiftUI redesign of the supplied Yattee 2 source, inspired by the supplied Player IPA. It is not a compiled IPA. Original AGPL license and copyright notices are preserved.

## Changes
- Cobalt and amber branding, adaptive dark/light surfaces, new default dark appearance and Player app icon on iOS.
- New record-art home banner and search entry, original Home sections and shortcut actions preserved.
- Search header, card surfaces, thumbnails, row typography, native tabs, mini-player styling, audio-only record artwork and player detail typography.
- Original service, model, player backend, source/account, networking, lock-screen and queue implementation preserved byte-for-byte; UI controls retain existing callbacks.

## Validation and limitations
- Modified Swift files passed frontend syntax parsing for iOS, macOS and tvOS. This is not type checking, compilation, or device testing.
- Whole-project parsing using the Linux Swift compiler reported an error in the original unchanged `Yattee/Services/Logging/PerformanceCounters.swift` (anonymous closure argument in defer). Verify with the original project's required Apple toolchain.
- No Xcode or iOS SDK in this environment. Signing and provisioning are not changed. The app must be built with a compatible Apple Xcode toolchain and valid signing configuration before installing on an iPhone. The upstream project uses iOS 27 APIs; use the corresponding SDK.
- Some system-native navigation, settings, source setup, video-specific panels and other advanced screens remain structurally as in Yattee. Typography uses native rounded system fonts rather than the embedded web fonts; this is not an exact pixel-level clone. No measured speedup or playback reliability claim. Yattee still needs a compatible configured content source.
- No code from PlayerStreams.dylib or its web playback implementation was copied.

## Build
Open `Yattee.xcodeproj` in the appropriate version of Xcode, resolve package dependencies, select the Yattee scheme and your iOS target, configure signing and any required entitlements for your Apple developer account, and build. Original bundle IDs remain unchanged, so installation may conflict with an existing Yattee install.

## Modified files
- `Yattee.xcodeproj/project.pbxproj`
- `Yattee/Assets.xcassets/AccentColor.colorset/Contents.json`
- `Yattee/Assets.xcassets/AppIcon.appiconset/Contents.json`
- `Yattee/Assets.xcassets/AppIconPreview.imageset/AppIconPreview.png`
- `Yattee/Assets.xcassets/AppIconPreview.imageset/AppIconPreview@2x.png`
- `Yattee/Assets.xcassets/AppIconPreview.imageset/AppIconPreview@3x.png`
- `Yattee/Core/Settings/SettingsManager+General.swift`
- `Yattee/Core/Settings/SettingsTypes.swift`
- `Yattee/Views/Components/ListBackgroundStyle.swift`
- `Yattee/Views/Components/VideoCardView.swift`
- `Yattee/Views/Components/VideoListContent.swift`
- `Yattee/Views/Components/VideoRowView.swift`
- `Yattee/Views/Home/HomeView.swift`
- `Yattee/Views/Navigation/CompactTabView.swift`
- `Yattee/Views/Player/ExpandedPlayerSheet+Layouts.swift`
- `Yattee/Views/Player/MiniPlayerView.swift`
- `Yattee/Views/Player/Panels/InfoPanelPage.swift`
- `Yattee/Views/Player/PlayerControlsView.swift`
- `Yattee/Views/Player/PortraitDetailsPanel.swift`
- `Yattee/Views/Search/SearchView.swift`
- `Yattee/Assets.xcassets/AppIcon.appiconset/Player1024.png`
- `Yattee/Views/Components/PlayerVisualStyle.swift`
