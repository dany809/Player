# Finds the simulators that the pictures and the tests use. For sourcing.

# Nothing here may hang the whole run.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }

# The newest simulator with this name, as an id. Empty when there is none.
phone_id() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [d["udid"] for k, v in sorted(json.load(sys.stdin)["devices"].items()) if "iOS" in k for d in v if d["name"] == sys.argv[1]]
print(found[-1] if found else "")' "$1"
}

# The first of these phones that the newest iOS runs on. Makes it when it isn't there.
one_of() {
  local runtime name
  runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
print(([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and "iOS" in r["identifier"]] or [""])[-1])')
  for name in "$@"; do
    [ -n "$(phone_id "$name")" ] || xcrun simctl create "$name" "$name" "$runtime" >/dev/null 2>&1 || continue
    echo "$name"; return
  done
}

# phone usual|small|max -> its name. The usual one has the screen of the phone
# that the app is made for (430 x 932 points).
phone() {
  local names; names=$(xcrun simctl list devices available)
  case "$1" in
    small)
      one_of "iPhone SE (3rd generation)" "iPhone 13 mini" "iPhone 12 mini" | grep . \
        || grep -oE 'iPhone ([12][0-9]e|Air|[12][0-9]) \(' <<< "$names" | sed 's/ ($//' | sort -V | head -1;;
    max) grep -oE 'iPhone [12][0-9] Pro Max \(' <<< "$names" | sed 's/ ($//' | sort -V | tail -1;;
    *)
      one_of "iPhone 16 Plus" "iPhone 15 Pro Max" "iPhone 15 Plus" "iPhone 14 Pro Max" | grep . \
        || grep -oE 'iPhone [12][0-9] Pro \(' <<< "$names" | sed 's/ ($//' | sort -V | tail -1;;
  esac
}

# Starts a phone with the app on it. Usage: start_phone ID APP
start_phone() {
  limit 600 xcrun simctl bootstatus "$1" -b >/dev/null || echo "slow boot: $1"
  limit 60 xcrun simctl status_bar "$1" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
  # A new phone explains its keyboard first, on top of what the test wants to type.
  for domain in com.apple.keyboard.preferences com.apple.Preferences; do
    limit 30 xcrun simctl spawn "$1" defaults write "$domain" DidShowContinuousPathIntroduction -bool true || true
  done
  limit 300 xcrun simctl install "$1" "$2"
}
