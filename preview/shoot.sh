#!/bin/bash
# Photographs every demo screen. Usage: shoot.sh APP OUT_DIR
set -euo pipefail
app="$1"; out="$2"; mkdir -p "$out"
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/phones.sh"
# screens.env can narrow a run, for example SCREENS="home player".
if [ -f "$here/screens.env" ]; then . "$here/screens.env"; fi
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
[ "$(uname -m)" = arm64 ] && first=14 next=8 || first=40 next=20

running=""
shoot() { # pro|small|max, theme, file prefix, screens...
  local kind="$1" theme="$2" prefix="$3"; shift 3
  [ $# -gt 0 ] || return 0
  local device udid
  device=$(phone "$kind"); udid=$(phone_id "$device")
  [ -n "$udid" ] || { echo "No phone for $kind"; return 0; }
  # One phone stays on for all its groups. Starting it and installing is the slow part.
  if [ "$udid" != "$running" ]; then
    [ -z "$running" ] || limit 60 xcrun simctl shutdown "$running" || true
    running="$udid"
    date +"%T starting $device"
    start_phone "$udid" "$app"
    date +"%T ready"
  fi
  limit 60 xcrun simctl ui "$udid" appearance "$theme" || true
  limit 60 xcrun simctl ui "$udid" content_size "${TEXT_SIZE:-large}" || true
  local pause=$first language=(); first=$next
  [ -z "${LANGUAGE:-}" ] || language=(-AppleLanguages "($LANGUAGE)" -AppleLocale "${LANGUAGE}_IL")
  for screen in "$@"; do
    SIMCTL_CHILD_PLAYER_DEMO="$screen" SIMCTL_CHILD_PLAYER_THEME="$theme" SIMCTL_CHILD_PLAYER_TITLES="${TITLES:-}" \
      limit 90 xcrun simctl launch --terminate-running-process "$udid" "$bundle" ${language[@]+"${language[@]}"} >/dev/null || echo "launch failed: $screen"
    sleep "$pause"; pause=$next
    limit 60 xcrun simctl io "$udid" screenshot "$out/$prefix$screen.png" >/dev/null 2>&1 || echo "no picture: $screen"
    # Saved one by one, so a run that stops early still leaves its pictures.
    [ ! -f "$out/$prefix$screen.png" ] || { sips --resampleWidth 640 -s format jpeg -s formatOptions 82 "$out/$prefix$screen.png" --out "$out/$prefix$screen.jpg" >/dev/null && rm "$out/$prefix$screen.png"; }
    limit 60 xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || echo "NOT RUNNING at the end: $screen"
    date +"%T $prefix$screen"
  done
}

echo "Usual: $(phone pro). Large: $(phone max). Small: $(phone small)."
shoot pro dark "" ${SCREENS-empty home home-playing search search-results search-artist artist album favorites playlists playlist history settings player player-vinyl player-orbit player-poster player-tape player-vinyl-red player-gray player-paused player-related player-video player-nolyrics queue lyrics lyrics-stage lyrics-booklet lyrics-plain lyrics-hebrew lyrics-none}
shoot pro light "light-" ${LIGHT_SCREENS-home-playing search player playlist}
LANGUAGE=he TITLES=hebrew shoot pro dark "hebrew-" ${HEBREW_SCREENS-home-playing search-results favorites history playlist player queue settings}
TEXT_SIZE=accessibility-large shoot pro dark "bigtext-" ${BIG_SCREENS-home search search-results favorites history settings player queue lyrics}
TEXT_SIZE=accessibility-large TITLES=hebrew shoot small dark "small-bigtext-" ${SMALL_BIG_SCREENS-home player favorites artist album}
shoot small dark "small-" ${SMALL_SCREENS-home search search-results artist album favorites playlist history settings player player-video player-vinyl queue lyrics lyrics-stage}
shoot max dark "max-" ${MAX_SCREENS-home search search-results favorites playlist settings player player-video queue lyrics}
ls -la "$out"
