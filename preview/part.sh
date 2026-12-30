#!/bin/bash
# Does one part of the work on one Mac. Usage: part.sh pictures|taps|taps-more|taps-small|taps-max APP OUT_DIR
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python3 -m pip install --quiet --break-system-packages pillow || python3 -m pip install --quiet pillow
python3 "$here/make_art.py" art
bash "$here/make_media.sh" art || echo "No sound and picture for the test"
python3 "$here/server.py" art > server.log 2>&1 &
sleep 1
result=0
case "$1" in
  taps) bash "$here/taps.sh" "$2" "$3" usual; result=$?;;
  taps-*) bash "$here/taps.sh" "$2" "$3" "${1#taps-}"; result=$?;;
  pictures) bash "$here/shoot.sh" "$2" "$3"; result=$?;;
esac
sort server.log | uniq -c | sort -rn | head -40
exit $result
