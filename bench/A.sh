say "is it the server or the app?"
( for i in $(seq 1 240); do
    t=$(curl -s -m 12 -o /dev/null -w "%{http_code} %{time_total}" -X POST "http://127.0.0.1:8123/youtubei/v1/search?prettyPrint=false" -H "Content-Type: application/json" -d '{"query":"curl nova","params":"EgWKAQIgAWoMEA4QChADEAQQCRAF","context":{}}')
    echo "$(date +%H:%M:%S) $t"; sleep 0.4
  done ) > "$base/curl.log" 2>&1 &
watcher=$!
since=$(date "+%Y-%m-%d %H:%M:%S")
taps "ScreenTests/testAlbumSongThatIsAVideo"
kill $watcher 2>/dev/null
echo "curl, slow or failed ones:"; awk '$3 > 0.3 || $2 != 200' "$base/curl.log" | head -40; wc -l < "$base/curl.log"
grep -v "art[0-9]*.jpg\|cover" "$base/server.log" | grep -v curl | awk '{print $1}' | uniq -c | head -30
limit 90 xcrun simctl spawn "$udid" log show --start "$since" --info --debug --style compact --predicate 'process == "Yattee" AND (subsystem == "com.apple.CFNetwork" OR subsystem == "com.apple.network")' 2>/dev/null > "$base/net.log"
wc -l < "$base/net.log"; cut -c1-330 "$base/net.log" | head -260 > "$out/net-head.txt"; grep -n "timed out\|1001\|8123" "$base/net.log" | cut -c1-330 | head -60 > "$out/net-some.txt"
