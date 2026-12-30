app=app/Yattee
music=("$app/Services/API/PlayerMusicCatalog.swift" "$app/Services/Player/PlayerSongRadio.swift" "$app/Views/Components/PlayerLyricsMatcher.swift")
swiftc -parse-as-library "${music[@]}" validation/MusicCatalogTests.swift -o /tmp/catalog
/tmp/catalog "daft punk" "עומר אדם" "travis scott"
swiftc -parse-as-library "${music[@]}" validation/SongRadioTests.swift -o /tmp/songs
/tmp/songs dQw4w9WgXcQ fXFLjct5agw | tail -45
