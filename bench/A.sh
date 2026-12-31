compile demo
app="$(app_of demo)"
LC_ALL=C perl -pi -e 's/78Z5H3M6RJ\.stream\.yattee\.app/78Z5H3M6RJ.com.somebody.else/g' "$app/Yattee"
codesign -f -s - --preserve-metadata=identifier,flags "$app" 2>&1 | tail -1
taps "ScreenTests/testTheIslandControlsTheApp ScreenTests/testTheIslandOpensTheApp"
cp "$HOME/Library/Caches/player-taps/tree-island-open.txt" "$out/" 2>/dev/null; true
