taps "ScreenTests/testAlbumSongThatIsAVideo ScreenTests/testArtistFromThePlayer"
cat "$base/server.log" | grep -v "art[0-9]*.jpg\|cover" | tail -20
