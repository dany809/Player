compile demo; put_on
( python3 -u "$fresh/bench/watch.py" "$out" 1500 > "$out/watch.txt" 2>&1 ) & eye=$!
taps "TapTests/testLyricsScrollForLong TapTests/testLyricLinesChange TapTests/testLyricsCardAndStyles TapTests/testSmoothPlayer"
touch "$base/bring"
taps "TapTests/testLyricsScrollForLong" 2
kill $eye 2>/dev/null
