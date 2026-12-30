#!/bin/bash
# Runs every logic test against the app's source files.
set -euo pipefail
app=app/Yattee; out=$(mktemp -d)
swiftc "$app/Services/Player/PlayerReadiness.swift" validation/ReadinessTests.swift -o "$out/readiness" && "$out/readiness"
swiftc "$app/Views/Components/PlayerLyricsMatcher.swift" validation/LyricsTests.swift -o "$out/lyrics" && "$out/lyrics"
swiftc -parse-as-library "$app/Services/Player/PlayerSongRadio.swift" "$app/Views/Components/PlayerLyricsMatcher.swift" \
  validation/SongRadioTests.swift -o "$out/songs" && "$out/songs"
swiftc -parse-as-library "$app/Extensions/String+HTMLEntities.swift" "$app/Views/Search/PlayerRecentSearches.swift" \
  validation/TextTests.swift -o "$out/text" && "$out/text"
swiftc -parse-as-library "$app/Core/Settings/SavedChoices.swift" validation/SavedChoicesTests.swift -o "$out/choices" && "$out/choices"
# Song lookups, against a stand-in for YouTube
swift run --package-path validation/lookup --scratch-path "$out/lookup"
