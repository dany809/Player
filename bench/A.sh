compile demo; put_on
( python3 -u "$fresh/bench/watch.py" "$out" 1500 > "$out/watch.txt" 2>&1 ) & eye=$!
taps "TapTests/testLyricLinesChange TapTests/testLyricsCardAndStyles TapTests/testSmoothPlayer VideoTests/testWordsOnTheVideo TapTests/testLyricsScrollForLong"
kill $eye 2>/dev/null
