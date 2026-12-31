# As a tool on the iPhone would sign it: with the ID of somebody else's app
app="$(app_of demo)"
LC_ALL=C perl -pi -e 's/78Z5H3M6RJ\.stream\.yattee\.app/78Z5H3M6RJ.com.somebody.else/g' "$app/Yattee"
codesign -f -s - --preserve-metadata=identifier,flags "$app" 2>&1 | tail -1
segedit "$app/Yattee" -extract __TEXT __entitlements /dev/stdout 2>/dev/null | grep -A1 application-identifier
since=$(date "+%Y-%m-%d %H:%M:%S")
taps "ScreenTests/testTheIslandOpensTheApp"
limit 90 xcrun simctl spawn "$udid" log show --start "$since" --info --debug --style compact --predicate 'process == "mediaremoted" AND (eventMessage CONTAINS "ParentAppBundle" OR eventMessage CONTAINS "effectiveBundle" OR eventMessage CONTAINS "teamIDIsValid")' 2>/dev/null | grep -i "yattee\|somebody" | cut -c1-330 | head -20
unit "YatteeTests/QueueTests YatteeTests/SignatureTests YatteeTests/SoundTests"
