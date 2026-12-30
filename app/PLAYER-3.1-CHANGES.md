# Player Ultimate 3.1
- Mobile data switch is directly on Downloads (both grouped and ungrouped views). It uses the existing persistent setting and background URLSession configuration. Wi-Fi only remains the default to avoid unwanted mobile data charges. The OS cellular permission still applies.
- Network setting session migrations are serialized to avoid overlapping session recreation. Existing in-progress downloads are migrated through the existing download manager logic.
- Native tab bar uses the system appearance rather than forcing an opaque background. New-install defaults favor Favorites, Playlists and Downloads, with Sources available in Settings. Existing customized defaults are respected.
- Default Home shortcuts favor library functions over link/remote control utilities, which remain available via customization. iPhone grid cards omit view counts and publishing dates; detailed video information remains available.
- English bookmark labels are now Favorites; existing bookmark data is not migrated or replaced.
- Original Player icon is available as an additional option under Appearance > App Icon. Other icons remain available.
- Streaming/authentication/server configuration and player services are not changed. DownloadManager is the only modified service.
- Swift syntax and plist/string-catalog parsing validated. Xcode compilation and physical iPhone testing are still necessary.
