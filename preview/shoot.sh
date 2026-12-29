#!/bin/bash
# Photographs every demo screen. Usage: shoot.sh APP OUT_DIR
set -euo pipefail
app="$1"; out="$2"; mkdir -p "$out"
# screens.env can narrow a run, for example SCREENS="home player".
here="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$here/screens.env" ]; then . "$here/screens.env"; fi
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")

# Nothing here may hang the whole run.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
[ "$(uname -m)" = arm64 ] && first=14 next=8 || first=40 next=20

running=""
shoot() { # device name, theme, file prefix, screens...
  local device="$1" theme="$2" prefix="$3"; shift 3
  [ $# -gt 0 ] || return 0
  local udid
  udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
found = [d["udid"] for k, v in sorted(json.load(sys.stdin)["devices"].items()) if "iOS" in k for d in v if d["name"] == name]
print(found[-1] if found else "")' "$device")
  [ -n "$udid" ] || { echo "No simulator called $device"; return 0; }
  # One phone stays on for all its groups. Starting it and installing is the slow part.
  if [ "$udid" != "$running" ]; then
    [ -z "$running" ] || limit 60 xcrun simctl shutdown "$running" || true
    running="$udid"
    date +"%T booting $device"
    limit 600 xcrun simctl bootstatus "$udid" -b >/dev/null || echo "slow boot: $device"
    date +"%T booted"
    limit 60 xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
    limit 300 xcrun simctl install "$udid" "$app"
    date +"%T installed"
  fi
  limit 60 xcrun simctl ui "$udid" appearance "$theme" || true
  limit 60 xcrun simctl ui "$udid" content_size "${TEXT_SIZE:-large}" || true
  local pause=$first; first=$next
  for screen in "$@"; do
    SIMCTL_CHILD_PLAYER_DEMO="$screen" SIMCTL_CHILD_PLAYER_THEME="$theme" \
      limit 90 xcrun simctl launch --terminate-running-process "$udid" "$bundle" >/dev/null || echo "launch failed: $screen"
    sleep "$pause"; pause=$next
    limit 60 xcrun simctl io "$udid" screenshot "$out/$prefix$screen.png" >/dev/null 2>&1 || echo "no picture: $screen"
    # Saved one by one, so a run that stops early still leaves its pictures.
    [ ! -f "$out/$prefix$screen.png" ] || { sips --resampleWidth 640 -s format jpeg -s formatOptions 82 "$out/$prefix$screen.png" --out "$out/$prefix$screen.jpg" >/dev/null && rm "$out/$prefix$screen.png"; }
    limit 60 xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || echo "NOT RUNNING at the end: $screen"
    date +"%T $screen"
  done
}

pro=$(xcrun simctl list devices available | grep -oE 'iPhone [12][0-9] Pro \(' | sed 's/ ($//' | sort -V | tail -1)
small=$(xcrun simctl list devices available | grep -oE 'iPhone (SE[^(]*|[12][0-9]e|Air) \(' | sed 's/ ($//' | sort -V | head -1)
echo "Large: $pro. Small: $small."
shoot "$pro" dark "" ${SCREENS:-empty home home-playing search favorites playlists playlist history downloads settings player player-vinyl player-orbit player-poster player-tape player-vinyl-red player-gray player-paused player-related player-video player-nolyrics queue lyrics lyrics-stage lyrics-booklet lyrics-plain lyrics-hebrew lyrics-none}
shoot "$pro" light "light-" ${LIGHT_SCREENS-home-playing search player playlist}
TEXT_SIZE=accessibility-large shoot "$pro" dark "bigtext-" ${BIG_SCREENS-home player lyrics}
[ -z "$small" ] || shoot "$small" dark "small-" ${SMALL_SCREENS-player home lyrics}
ls -la "$out"
