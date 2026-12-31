compile demo
app="$(app_of demo)"
LC_ALL=C perl -pi -e 's/78Z5H3M6RJ\.stream\.yattee\.app/78Z5H3M6RJ.com.somebody.else/g' "$app/Yattee"
codesign -f -s - --preserve-metadata=identifier,flags "$app" 2>&1 | tail -1
since=$(date "+%Y-%m-%d %H:%M:%S")
taps "ScreenTests/testTheIslandOpensTheApp ScreenTests/testCrossfade ScreenTests/testShuffleFavorites"
limit 90 xcrun simctl spawn "$udid" log show --start "$since" --info --debug --style compact --predicate 'process == "mediaremoted" AND (eventMessage CONTAINS "ParentAppBundle" OR eventMessage CONTAINS "effectiveBundle")' 2>/dev/null | grep -i "yattee\|somebody" | cut -c1-330 | head -12
