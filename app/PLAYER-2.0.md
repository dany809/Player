# Player 2.0 update

This update is based on the previously supplied Player-Yattee-Redesign-source.zip. The original Player icon artwork from Player-keyless-test(1).ipa is restored for normal and dark icon appearances and the in-app brand tile. iOS system tinting may still change the appearance. The original Player artwork is upscaled from the supplied 180px icon.

## New features
- Music deck in the player details panel: elapsed time, scrubbing, previous/play-pause/next, native queue mode menu (normal, shuffle, repeat all, repeat one), audio/video mode toggle, and sleep timer (15–90 minutes).
- Discovery chips for music genres in the search screen, wired to the existing search function.
- Sleep timer uses the existing pause callback, survives panel dismissal during the app session, and is best-effort if iOS suspends or terminates the app. Test it with the screen locked.

No server credentials, backend settings, bundle IDs, networking, or playback service files were changed. Existing controls and details remain accessible. Installing as an update with the same bundle ID/signing setup should preserve app data; back up before installing. A different signing identity or bundle ID can create a separate installation or require deleting the existing app.

## Validation
Changed Swift files were syntax-parsed using the local Swift compiler. No iOS SDK or Xcode is available here; type checking, compilation, playback, timer behavior, and device performance must be verified on an iPhone. This is source, not an IPA. No crossfade or equalizer has been added.

## Build
Replace the old Player-Yattee-Redesign-source.zip in the repository with this ZIP, keeping the filename the same. Run the existing successful GitHub Actions workflow. The top-level Player-Yattee directory and Yattee.xcodeproj structure are unchanged.
