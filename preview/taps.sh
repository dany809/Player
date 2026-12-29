#!/bin/bash
# Taps through the app in a simulator, like a finger would. Usage: taps.sh APP OUT_DIR
set -uo pipefail
app="$1"; mkdir -p "$2"; out="$(cd "$2" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
device=$(xcrun simctl list devices available | grep -oE 'iPhone [12][0-9] Pro \(' | sed 's/ ($//' | sort -V | tail -1)
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [d["udid"] for k, v in sorted(json.load(sys.stdin)["devices"].items()) if "iOS" in k for d in v if d["name"] == sys.argv[1]]
print(found[-1])' "$device")
date +"%T $device"
limit 600 xcrun simctl bootstatus "$udid" -b >/dev/null
limit 300 xcrun simctl install "$udid" "$app"
folder="$HOME/Library/Caches/player-taps"; rm -rf "$folder"; mkdir -p "$folder"
cd "$here/taps"
limit 1500 xcodebuild test -project Taps.xcodeproj -scheme Taps -destination "id=$udid" \
  -derivedDataPath "${RUNNER_TEMP:-/tmp}/taps" > "$out/taps.log" 2>&1
echo "xcodebuild: $?"
date +"%T done"
for file in "$folder"/*.png; do
  [ -f "$file" ] && sips --resampleWidth 480 -s format jpeg -s formatOptions 80 "$file" --out "$out/$(basename "${file%.png}").jpg" >/dev/null
done
{
  xcrun simctl list runtimes | grep iOS
  grep -E "^Test Case.*(passed|failed|skipped)|error:|Testing failed|TEST (SUCCEEDED|FAILED)" "$out/taps.log" | sort -u
  echo; cat "$folder/notes.txt" 2>/dev/null
} | tee "$out/taps.txt"
rm -f "$out/taps.log.gz"; tail -c 60000 "$out/taps.log" > "$out/taps-log.txt"; rm "$out/taps.log"
