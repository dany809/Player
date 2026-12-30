# What a Mac of the bench can do. For sourcing.
fresh="$base/fresh"; out="$base/out"; phonelog="$base/phone"
xc=$(xcodebuild -version 2>/dev/null); xc=$(grep -oE 'Xcode [0-9]+' <<< "$xc" | grep -oE '[0-9]+')
. "$fresh/preview/phones.sh"
git config --global credential.helper ""
while security delete-internet-password -s github.com >/dev/null 2>&1; do :; done
say() { echo "$(date -u +%H:%M:%S) $*"; }

# Asks for what there is so far to be brought.
bring() { touch "$base/bring"; }

# Puts the newest source in place. Files that didn't change keep their time, so only the rest is compiled again.
source_of() { # plain|demo
  rm -rf "$base/new"; cp -Rc "$fresh" "$base/new"
  ( cd "$base/new" && if [ "$1" = demo ]; then python3 preview/apply.py; elif [ "$xc" -lt 27 ]; then python3 ipa/xcode26.py; fi ) || return 1
  python3 "$fresh/bench/sync.py" "$base/new" "$base/$1" app/build
  rm -rf "$base/new"
}

packages() { # plain|demo
  local other=plain; [ "$1" = plain ] && other=demo
  [ -d "$base/$1/app/build/SourcePackages/checkouts" ] && return
  mkdir -p "$base/$1/app/build"
  if [ -d "$base/$other/app/build/SourcePackages/checkouts" ]; then cp -Rc "$base/$other/app/build/SourcePackages" "$base/$1/app/build/"; fi
  for try in 1 2 3 4; do
    ( cd "$base/$1/app" && xcodebuild -resolvePackageDependencies -project Yattee.xcodeproj -scheme Yattee -derivedDataPath build ) > "$base/packages.log" 2>&1 && break
    tail -3 "$base/packages.log"; sleep $((try * 10))
  done
}

fixed=(ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO)

# compile plain|demo
compile() {
  say "compile $1"; source_of "$1" || { say "FAILED to prepare $1"; return 1; }
  packages "$1"
  ( cd "$base/$1/app" && xcodebuild -project Yattee.xcodeproj -scheme Yattee -configuration Debug -destination 'generic/platform=iOS Simulator' \
      -derivedDataPath build ARCHS="$(uname -m)" "${fixed[@]}" build ) > "$base/$1.log" 2>&1
  local result=$?
  [ $result = 0 ] && say "COMPILES $1" || say "DOES NOT COMPILE $1"
  grep -E 'error:|fatal' "$base/$1.log" | sed "s#$base/$1/app/##" | sort -u | head -80
  grep -E 'warning:' "$base/$1.log" | sed "s#$base/$1/app/##" | grep -v "SourcePackages\|Vendor" | sort -u | head -40 | sed 's/^/WARN /'
  tail -2 "$base/$1.log"
  return $result
}

# The phone that the app is made for. It stays on.
turn_on() {
  [ -n "${udid:-}" ] && return
  udid=$(phone_id "$(phone usual)")
  say "phone $(phone usual) $udid"
  limit 600 xcrun simctl bootstatus "$udid" -b >/dev/null || say "slow boot"
  limit 60 xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
  for domain in com.apple.keyboard.preferences com.apple.Preferences; do
    limit 30 xcrun simctl spawn "$udid" defaults write "$domain" DidShowContinuousPathIntroduction -bool true || true
  done
}

# What the made-up songs come from
songs() {
  if ! curl -s -o /dev/null --max-time 2 http://127.0.0.1:8123/art1.jpg; then
    if [ ! -f "$base/art/clip.mp4" ]; then
      python3 -m pip install --quiet --break-system-packages pillow >/dev/null 2>&1 || python3 -m pip install --quiet pillow
      ( cd "$base" && python3 "$fresh/preview/make_art.py" art && bash "$fresh/preview/make_media.sh" art ) >/dev/null 2>&1 || say "no sound and picture"
    fi
  fi
  # The newest server
  pkill -f preview/server.py; sleep 1
  rm -rf "$base/serving"; cp -R "$fresh/preview" "$base/serving"
  ( cd "$base" && nohup python3 "$base/serving/server.py" art > "$base/server.log" 2>&1 & ) ; sleep 1
}

app_of() { echo "$base/$1/app/build/Build/Products/Debug-iphonesimulator/Yattee.app"; }

put_on() { # the demo app on the phone
  turn_on; songs
  limit 300 xcrun simctl install "$udid" "$(app_of demo)" || say "could not install"
}

# taps "ScreenTests/testHome ..." : uses the app like a finger would
taps() {
  put_on
  local folder="$HOME/Library/Caches/player-taps" name="taps${2:-}"; rm -rf "$folder"; mkdir -p "$folder"
  local only=(); for test in $1; do only+=("-only-testing:TapTests/$test"); done
  rm -rf "$base/tests"; cp -R "$fresh/preview/taps" "$base/tests"
  say "taps on $(echo $1 | wc -w) tests"
  ( cd "$base/tests" && limit "${LIMIT:-3000}" xcodebuild test -project Taps.xcodeproj -scheme Taps -destination "id=$udid" \
      ${only[@]+"${only[@]}"} -derivedDataPath "$base/taps-build" ) > "$base/$name.log" 2>&1
  say "xcodebuild test: $?"
  grep -aE "^Test Case.*(passed|failed|skipped)|error:|Testing failed|TEST (SUCCEEDED|FAILED|EXECUTE)" "$base/$name.log" | cut -c1-400 | awk '!seen[$0]++'
  cat "$folder/notes.txt" 2>/dev/null
  for file in "$folder"/*.png; do
    [ -f "$file" ] && sips --resampleWidth 480 -s format jpeg -s formatOptions 65 "$file" --out "$out/$(basename "${file%.png}").jpg" >/dev/null
  done
  cp "$folder"/tree-*.txt "$folder"/log-*.txt "$out/" 2>/dev/null
  tail -c 40000 "$base/$name.log" > "$out/$name-end.txt"
}

# pictures PREFIX "home search ..." : THEME, TEXT_SIZE, LANGUAGE, PAUSE and WIDTH can be set before it
pictures() {
  [ -n "${ready:-}" ] || { put_on; ready=yes; }
  limit 60 xcrun simctl ui "$udid" appearance "${THEME:-dark}" || true
  limit 60 xcrun simctl ui "$udid" content_size "${TEXT_SIZE:-large}" || true
  local language=(); [ -z "${LANGUAGE:-}" ] || language=(-AppleLanguages "($LANGUAGE)" -AppleLocale "${LANGUAGE}_IL")
  for screen in $2; do
    SIMCTL_CHILD_PLAYER_DEMO="$screen" SIMCTL_CHILD_PLAYER_THEME="${THEME:-dark}" SIMCTL_CHILD_PLAYER_TITLES="${TITLES:-}" \
      limit 90 xcrun simctl launch --terminate-running-process "$udid" stream.yattee.app ${language[@]+"${language[@]}"} >/dev/null || say "launch failed: $screen"
    sleep "${PAUSE:-7}"
    limit 60 xcrun simctl io "$udid" screenshot "$base/shot.png" >/dev/null 2>&1 || say "no picture: $screen"
    sips --resampleWidth "${WIDTH:-560}" -s format jpeg -s formatOptions 78 "$base/shot.png" --out "$out/$1$screen.jpg" >/dev/null
    limit 60 xcrun simctl terminate "$udid" stream.yattee.app >/dev/null 2>&1 || say "NOT RUNNING at the end: $screen"
  done
  limit 60 xcrun simctl ui "$udid" content_size large || true
  say "pictures $1: $2"
}

# unit ["YatteeTests/Suite ..."] : the app's own tests
unit() {
  source_of plain || return 1
  packages plain; turn_on
  local only=(-only-testing:YatteeTests); [ -z "${1:-}" ] || { only=(); for test in $1; do only+=("-only-testing:$test"); done; }
  say "unit tests"
  ( cd "$base/plain/app" && limit 3600 xcodebuild test -project Yattee.xcodeproj -scheme Yattee -configuration Debug -destination "id=$udid" \
      -derivedDataPath build "${only[@]}" -skip-testing:YatteeTests/InvidiousAPIIntegrationTests -parallel-testing-enabled NO \
      ARCHS="$(uname -m)" "${fixed[@]}" ) > "$base/unit.log" 2>&1
  say "xcodebuild test: $?"
  grep -aE "error:|fatal" "$base/unit.log" | grep -v "Test case\|Expectation" | sed "s#$base/plain/app/##" | sort -u | head -60
  say "$(grep -acE "^Test case '.*' passed|^✔ Test " "$base/unit.log") passed, $(grep -acE "^Test case '.*' failed|^✘ Test " "$base/unit.log") failed"
  grep -aE "^Test case '.*' failed|^✘|Expectation failed|recorded an issue" "$base/unit.log" | cut -c1-500 | sort -u | head -150
  tail -c 30000 "$base/unit.log" > "$out/unit-end.txt"
}

# What the app says when it falls over
crashes() { python3 "$fresh/bench/crash.py" "${1:-1}"; }

# tryout "home player" : starts the app on these screens, and says whether it stays on
tryout() {
  put_on
  for screen in $1; do
    limit 90 xcrun simctl terminate "$udid" stream.yattee.app >/dev/null 2>&1
    # What it prints, until it ends or the time is over
    SIMCTL_CHILD_PLAYER_DEMO="$screen" limit "${PAUSE:-25}" xcrun simctl launch --console-pty --terminate-running-process "$udid" stream.yattee.app > "$base/said.txt" 2>&1
    if pgrep -f 'Yattee.app/Yattee' >/dev/null; then say "stays on: $screen"; else
      say "FALLS OVER: $screen"; tail -c 5000 "$base/said.txt"; ls -t ~/Library/Logs/DiagnosticReports | head -5; crashes
      limit 60 xcrun simctl spawn "$udid" log show --last 1m --style compact --predicate 'process == "Yattee" OR eventMessage CONTAINS "stream.yattee.app"' 2>/dev/null | grep -iE "fault|error|crash|terminat|exit|abort|denied|exception|Yattee\[" | tail -40 | cut -c1-400
    fi
    limit 60 xcrun simctl io "$udid" screenshot "$base/shot.png" >/dev/null 2>&1; sips --resampleWidth 560 -s format jpeg -s formatOptions 78 "$base/shot.png" --out "$out/try-$screen.jpg" >/dev/null
  done
  bring
}
