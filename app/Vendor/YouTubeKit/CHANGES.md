# Changes to YouTubeKit in this app

This is [YouTubeKit](https://github.com/alexeichhorn/YouTubeKit) at commit
`90a6270e62b6db94340e7bd4b09d1280e6ea8073`, with changes for a faster start:

- `Session.swift` (new): keeps the player code, its timestamp and the visitor for
  up to 20 hours, so that most lookups need three requests instead of five or more.
- `YouTube.swift`: a quick lookup with the kept session, and the complete one as
  a fallback. Notes how long each stage takes.
- `SignatureSolver.swift` and `Resources/yt_ejs_helper.js`: the prepared player
  code is used again instead of being prepared for every song.
- `Extraction.swift`: small speed changes.

`validation/lookup` tests the lookup against a stand-in for YouTube.
