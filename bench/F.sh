mkdir -p "$out/before"; cp "$HOME/Library/Caches/player-taps"/log-* "$HOME/Library/Caches/player-taps"/notes.txt "$HOME/Library/Caches/player-taps"/stalls.txt "$out/before/" 2>/dev/null; bring
compile demo; put_on
for n in 1 2 3; do taps "VideoTests/testLongAway"; mkdir -p "$out/long-$n"; cp "$HOME/Library/Caches/player-taps"/log-v-away-long* "$HOME/Library/Caches/player-taps"/notes.txt "$out/long-$n/"; bring; done
taps "VideoTests/testNextChangesItsMind VideoTests/testNextStandsReady VideoTests/testPictureThatStandsStill VideoTests/testPictureThatIsRefusedOnce VideoTests/testSmallAndLargeAgain VideoTests/testSongThatBreaksOff"
