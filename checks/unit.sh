#!/bin/bash
# Runs the tests that came with the app. Usage: unit.sh SOURCE_FOLDER
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/../preview/phones.sh"
udid=$(phone_id "$(phone pro)"); log="$PWD/unit.log"
cd "$1" || exit 1
for try in 1 2 3 4; do
  xcodebuild -resolvePackageDependencies -project Yattee.xcodeproj -scheme Yattee -derivedDataPath build > packages.log 2>&1 && break
  tail -3 packages.log; sleep $((try * 15))
done
limit 600 xcrun simctl bootstatus "$udid" -b >/dev/null
# One suite asks a server on the internet, so it is left out.
limit 3600 xcodebuild test -project Yattee.xcodeproj -scheme Yattee -configuration Debug -destination "id=$udid" \
  -derivedDataPath build -only-testing:YatteeTests -skip-testing:YatteeTests/InvidiousAPIIntegrationTests \
  -parallel-testing-enabled NO \
  ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$log" 2>&1
result=$?
grep -E "error:|fatal" "$log" | grep -v "Test case\|Expectation" | sort -u | head -40
passed=$(grep -cE "^Test case '.*' passed|^✔ Test " "$log"); failed=$(grep -cE "^Test case '.*' failed|^✘ Test " "$log")
echo "$passed passed, $failed failed"
grep -E "^Test case '.*' failed|^✘|Expectation failed|recorded an issue" "$log" | cut -c1-400 | sort -u | head -150
[ "$passed" -gt 0 ] || tail -30 "$log"
exit $result
