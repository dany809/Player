#!/bin/bash
# Makes three minutes of sound and of picture for the tap test. Usage: make_media.sh OUT_DIR
set -euo pipefail
out="$1"
python3 - "$out/tone.wav" <<'PY'
import array, math, sys, wave
rate = 44100
with wave.open(sys.argv[1], "wb") as file:
    file.setnchannels(1); file.setsampwidth(2); file.setframerate(rate)
    for second in range(180):
        pitch = 220 * 2 ** ([0, 3, 7, 12][second % 4] / 12)
        file.writeframes(array.array("h", (int(6000 * math.sin(2 * math.pi * pitch * n / rate)) for n in range(rate))).tobytes())
PY
afconvert -f m4af -d aac "$out/tone.wav" "$out/tone.m4a"
python3 - "$out/tone.wav" "$out/short.wav" <<'PY'
import sys, wave
with wave.open(sys.argv[1], "rb") as long, wave.open(sys.argv[2], "wb") as short:
    short.setparams(long.getparams())
    short.writeframes(long.readframes(44100 * 9))
PY
afconvert -f m4af -d aac "$out/short.wav" "$out/short.m4a"
# Long enough for two songs to cross
python3 - "$out/tone.wav" "$out/cross.wav" <<'PY'
import sys, wave
with wave.open(sys.argv[1], "rb") as long, wave.open(sys.argv[2], "wb") as cross:
    cross.setparams(long.getparams())
    cross.writeframes(long.readframes(44100 * 26))
PY
afconvert -f m4af -d aac "$out/cross.wav" "$out/cross.m4a"
rm "$out/tone.wav" "$out/short.wav" "$out/cross.wav"
swiftc -parse-as-library "$(dirname "$0")/make_clip.swift" -o /tmp/make-clip
/tmp/make-clip "$out/clip.mp4"
# Three videos that cross into each other, one held upright, and one from the old days
/tmp/make-clip "$out/cross0.mp4" 1280 720 26 0.48
/tmp/make-clip "$out/cross1.mp4" 1280 720 26 0.80
/tmp/make-clip "$out/cross2.mp4" 1280 720 26 0.02
/tmp/make-clip "$out/tall.mp4" 720 1280 120 0.60
/tmp/make-clip "$out/old.mp4" 960 720 120 0.12
ls -la "$out"/tone.m4a "$out"/*.mp4
