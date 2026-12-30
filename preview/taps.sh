#!/bin/bash
# Uses the app in a simulator like a finger would. Usage: taps.sh APP OUT_DIR [usual|more|small|max]
set -uo pipefail
app="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; mkdir -p "$2"; out="$(cd "$2" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/phones.sh"
if [ -f "$here/screens.env" ]; then . "$here/screens.env"; fi
kind="${3:-usual}"; prefix=""; name=taps
[ "$kind" = usual ] || { prefix="$kind"; name="taps-$kind"; }
[ "$kind" = more ] && ONLY="${MORE:-}"
folder="$HOME/Library/Caches/player-taps"; rm -rf "$folder"; mkdir -p "$folder"
cd "$here/taps"
# To explain a freeze: LOOK=yes in screens.env writes down what the app is doing when
# it is busy or doesn't answer. Not in the usual tests, because the look itself can
# hold the app up for a minute on these Macs.
look() { limit 50 sample "$1" "$2" -mayDie -file "$3" > "$3.said" 2>&1 || echo "sample ended with $?" >> "$3.said"; [ -s "$3" ] || cp "$3.said" "$3"; }
looker="" watcher=""
if [ "${LOOK:-}" = yes ]; then
( while sleep 7; do
    pid=$(pgrep -f 'Yattee.app/Yattee' | tail -1); [ -n "$pid" ] || continue
    [ "$(ps -o %cpu= -p "$pid" | cut -d. -f1)" -gt 85 ] 2>/dev/null || continue
    count=$(ls "$folder"/busy-*.txt 2>/dev/null | wc -l); [ "$count" -lt 14 ] || continue
    look "$pid" 2 "$folder/busy-$(date +%H%M%S).txt"
  done ) & looker=$!
( while sleep 2; do
    [ -f "$folder/state.json" ] && [ $(($(date +%s) - $(stat -f %m "$folder/state.json"))) -ge 5 ] || continue
    pid=$(pgrep -f 'Yattee.app/Yattee' | tail -1); [ -n "$pid" ] || continue
    count=$(ls "$folder"/stuck-*.txt 2>/dev/null | wc -l); [ "$count" -lt 16 ] || continue
    look "$pid" 1 "$folder/stuck-$(date +%H%M%S).txt"
    sleep 3
  done ) & watcher=$!
fi
# For the smoothness tests: what the app does all the time, in pieces of three seconds.
profiler=""
case "${ONLY:-}" in *testSmooth*)
  ( while sleep 0.2; do
      pid=$(pgrep -f 'Yattee.app/Yattee' | tail -1); [ -n "$pid" ] || continue
      sample "$pid" 3 2 -mayDie -file "$folder/smooth-$(date +%H%M%S).txt" >/dev/null 2>&1
    done ) & profiler=$!;;
esac
only=(); for test in ${ONLY:-}; do only+=("-only-testing:TapTests/$test"); done
device=$(phone "$kind"); udid=$(phone_id "$device"); log="$out/$name.log"
date +"%T $kind: $device"
start_phone "$udid" "$app"
# A new simulator is busy with itself for a while, and the first tests would wait.
SIMCTL_CHILD_PLAYER_DEMO=home limit 120 xcrun simctl launch "$udid" stream.yattee.app >/dev/null || echo "The app does not start on $device"
sleep 60; limit 60 xcrun simctl terminate "$udid" stream.yattee.app >/dev/null
echo "== $device" >> "$folder/notes.txt"
TEST_RUNNER_PLAYER_PHONE="$prefix" limit "${LIMIT:-2700}" xcodebuild test -project Taps.xcodeproj -scheme Taps -destination "id=$udid" \
  ${only[@]+"${only[@]}"} -derivedDataPath "${RUNNER_TEMP:-/tmp}/taps" > "$log" 2>&1
echo "xcodebuild on $device: $?"
kill $looker $watcher $profiler 2>/dev/null
[ -z "$profiler" ] || python3 "$here/hotspots.py" "$folder" > "$out/smooth.txt" 2>&1
date +"%T done"
for file in "$folder"/*.png; do
  [ -f "$file" ] && sips --resampleWidth 480 -s format jpeg -s formatOptions 80 "$file" --out "$out/$(basename "${file%.png}").jpg" >/dev/null
done
cp "$folder"/tree-*.txt "$folder"/log-*.txt "$out/" 2>/dev/null
# The longest freezes, and the first ones as they were seen
for file in $(ls "$folder"/stuck-*.txt 2>/dev/null | grep -v said | head -3); do head -c 60000 "$file" > "$out/log-$name-$(basename "$file")"; done
sort -t' ' -k3 -rn "$folder/stalls.txt" 2>/dev/null | head -12 > "$out/log-$name-freezes.txt"
{
  xcrun simctl list runtimes | grep iOS
  grep -E "^Test Case.*(passed|failed|skipped)|error:|Testing failed|TEST (SUCCEEDED|FAILED|EXECUTE)" "$log" | cut -c1-300 | sort -u
  echo; cat "$folder/notes.txt" 2>/dev/null
  ls "$folder"/busy-*.txt >/dev/null 2>&1 && python3 "$here/stacks.py" "$folder"/busy-*.txt
  ls "$folder"/stuck-*.txt >/dev/null 2>&1 && python3 "$here/stacks.py" --all "$folder"/stuck-*.txt
  grep -E "^Test Case.*started|^Test Suite 'ScreenTests'|^Test Suite 'TapTests'" "$log" | tail -40
} | tee "$out/$name.txt"
tail -c 60000 "$log" > "$out/$name-log.txt"; rm "$log"
# Tests ran, and none failed
grep -qE "^Test Case.*passed" "$out/$name.txt" && ! grep -qE "^Test Case.*failed" "$out/$name.txt"
