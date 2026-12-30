# Player

A music app for iPhone, made from [Yattee](https://github.com/yattee/yattee).

| Folder | What is in it |
|---|---|
| `app` | The source code. Open `app/Yattee.xcodeproj` in Xcode. |
| `app/Vendor/YouTubeKit` | Finds the address a song plays from. A copy with changes, see its `CHANGES.md`. |
| `ipa` | What the app file needs. Raising the number in `ipa/BUILD` builds one. |
| `validation` | Logic tests. `bash validation/run.sh` runs them on a Mac. |
| `preview` | Uses the app in an iPhone simulator with made-up songs. `preview/RUN` starts it, and the pictures land on the branch `previews`. |
| `checks` | Builds every commit by itself and runs the app's own tests. `checks/RUN` starts it. |

## Get the app file

1. On GitHub, open `ipa/BUILD`, raise the number and commit.
2. Open Actions, then the newest run of "Build Player 5.0 redesign".
3. Download `Player-5.0-redesign` under Artifacts. It holds `Player.ipa`, which is not signed.

The license is in `app/LICENSE`.
