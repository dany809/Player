#!/bin/bash
# Taps through the app in a simulator, like a finger would. Usage: taps.sh APP OUT_DIR
set -uo pipefail
app="$1"; mkdir -p "$2"; out="$(cd "$2" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$here/screens.env" ]; then . "$here/screens.env"; fi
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
# Looks at what the app is doing now and then, to explain a freeze.
( while sleep 7; do
    pid=$(pgrep -f 'Yattee.app/Yattee' | tail -1); [ -n "$pid" ] || continue
    [ "$(ps -o %cpu= -p "$pid" | cut -d. -f1)" -gt 85 ] 2>/dev/null || continue
    count=$(ls "$folder"/busy-*.txt 2>/dev/null | wc -l); [ "$count" -lt 14 ] || continue
    sample "$pid" 2 -mayDie -file "$folder/busy-$(date +%H%M%S).txt" >/dev/null 2>&1
  done ) & looker=$!
# For the smoothness tests: what the app does all the time, in pieces of three seconds.
profiler=""
case "${ONLY:-}" in *testSmooth*)
  ( while sleep 0.2; do
      pid=$(pgrep -f 'Yattee.app/Yattee' | tail -1); [ -n "$pid" ] || continue
      sample "$pid" 3 2 -mayDie -file "$folder/smooth-$(date +%H%M%S).txt" >/dev/null 2>&1
    done ) & profiler=$!;;
esac
only=""; for name in ${ONLY:-}; do only="$only -only-testing:TapTests/TapTests/$name"; done
limit 1500 xcodebuild test -project Taps.xcodeproj -scheme Taps -destination "id=$udid" $only \
  -derivedDataPath "${RUNNER_TEMP:-/tmp}/taps" > "$out/taps.log" 2>&1
echo "xcodebuild: $?"
kill $looker $profiler 2>/dev/null
[ -z "$profiler" ] || python3 "$here/hotspots.py" "$folder" > "$out/smooth.txt" 2>&1
date +"%T done"
for file in "$folder"/*.png; do
  [ -f "$file" ] && sips --resampleWidth 480 -s format jpeg -s formatOptions 80 "$file" --out "$out/$(basename "${file%.png}").jpg" >/dev/null
done
{
  xcrun simctl list runtimes | grep iOS
  grep -E "^Test Case.*(passed|failed|skipped)|error:|Testing failed|TEST (SUCCEEDED|FAILED)" "$out/taps.log" | sort -u
  echo; cat "$folder/notes.txt" 2>/dev/null
  for file in "$folder"/busy-*.txt; do
    [ -f "$file" ] || continue
    echo; echo "== $(basename "$file")"; sed -n '/Call graph/,/Total number/p' "$file" | head -110 | cut -c1-190
  done
} | tee "$out/taps.txt"
rm -f "$out/taps.log.gz"; tail -c 60000 "$out/taps.log" > "$out/taps-log.txt"; rm "$out/taps.log"
