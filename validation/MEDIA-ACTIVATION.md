# Media activation verification

The native Dynamic Island and lock-screen Now Playing tap is routed by iOS, not by a custom button inside Player. An unsigned IPA cannot establish the identity of the final installed app. Do not modify the bundle ID arbitrarily, hard-code a different app's identity, or use private MediaRemote APIs.

On iPhone: start a song, return to Home, short-tap the compact Dynamic Island (not long-press). It should open Player at the current position. Repeat from the Lock Screen after authentication and Control Center. Search the Player logs for "Media activation". The application-activation event and installed bundle ID distinguish OS activation from restoration inside Player. If tapping does nothing and no activation event is recorded, inspect the signer/app ID and provisioning profile; a foreground-window change cannot fix delivery of an event the app never receives.

For AltStore Classic: My Apps > View App IDs, verify Player's registered identity and use the same signing configuration for updates. Do not delete the installed app to diagnose this: that could remove local library/settings. A signed IPA can be checked for consistency between its CFBundleIdentifier, application-identifier entitlement, and provisioning profile. A matching identity is necessary but not a proof of Dynamic Island behavior.
