#!/bin/bash
# Runs every logic test against the real source files. Works after redesign/assemble.sh.
set -euo pipefail
app=Player-Yattee/Yattee; out=$(mktemp -d)
swiftc validation/PlayerReadiness.swift validation/ReadinessTests.swift -o "$out/readiness" && "$out/readiness"
swiftc "$app/Views/Components/PlayerLyricsMatcher.swift" validation/LyricsTests.swift -o "$out/lyrics" && "$out/lyrics"
swiftc -parse-as-library "$app/Services/Player/PlayerSongRadio.swift" "$app/Views/Components/PlayerLyricsMatcher.swift" \
  validation/SongRadioTests.swift -o "$out/songs" && "$out/songs"
