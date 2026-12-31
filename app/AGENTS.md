# Player: notes for whoever changes the code

An iPhone app, iOS 18 and later, written in Swift and SwiftUI. It began as the
video app Yattee, so the module, the target and the Xcode project are still
called `Yattee`, and the bundle ID stays `stream.yattee.app`: with another one,
an update would lose everybody's library.

## Where things are

| Folder | What is in it |
|---|---|
| `Yattee/Views` | Pages. `Home`, `Search`, `Music` (artists and albums), `Playlist`, `Listening` (mixes, recap), `Player`, `Settings` |
| `Yattee/Views/Components` | What pages share: `PlayerVisualStyle`, `PlayerAmbience` (colors from the cover), `PlayerSongRows`, `PlayerIcon` |
| `Yattee/Services/Player` | Playback. `PlayerService` is the middle of it, `MPVBackend` makes the sound, `Sound` holds equalizer and crossfade |
| `Yattee/Services/API` | YouTube Music (`PlayerMusic…`) and suggestions |
| `Yattee/Services/Backup`, `../server` | Backup with a code, and the small server for it |
| `Yattee/Data` | The library (SwiftData) |
| `PlayerWidgets`, `PlayerShared` | Widgets, and what they share with the app |
| `Vendor/YouTubeKit` | Finds the address a song plays from. See its `CHANGES.md` |

## Rules

- Don't change how songs are fetched, or YouTubeKit, without being asked to.
- Never delete a library that doesn't open. It is set aside (`LibraryStore`).
- Lyrics that may be wrong are not shown.
- Colors come from the cover: use `PlayerAccent` and `PlayerPalette`, not a fixed blue.
- Icons: `Image(icon:)` and `Label(_, icon:)` pick the app's own ones. New ones go to `icons/source`.
- Every button that is only a picture needs an `accessibilityLabel`.
- mpv says that a song is over two to four seconds before its end is heard. `MPVBackend.playEnd`
  plays them out, so nothing may pause or load a song when mpv says so.
- Two songs that cross play in two engines. mpv turns the sound of the whole app off when one of
  them closes, which `PlayerAudioSession` holds back. A crossfade is only tested when both songs
  are seen to play: `testCrossfade` reads what mpv itself says about them.
- The app is installed with tools that sign it with somebody else's certificate. iOS then doesn't
  know whose song is on the Lock Screen, so `PlayerIdentity` says it. That is not a public call.
- Favorites and playlists are `QueueSource.library`: Shuffle plays all of them and nothing else.
- New files need no change to the Xcode project: its folders follow the disk.

## Checking a change

The app needs a Mac to compile. On GitHub, raising a number starts the work:

- `ipa/BUILD` makes the app file.
- `checks/RUN` runs the app's own tests (`YatteeTests`, Swift Testing).
- `preview/RUN` uses the app in an iPhone simulator with made-up songs. What it does is in `preview/screens.env`, and the pictures land on the branch `previews`.

`ipa/xcode26.py` takes out the few calls that need the iOS 27 SDK, so that Xcode 26 builds the app too.
