say "the server"
wc -l "$base/server.log"; grep -v "art[0-9]*.jpg\|cover\|\.m4a\|\.mp4" "$base/server.log" | tail -40
ps aux | grep "serving/server.py" | grep -v grep | head -3
ls -la "$HOME/Library/Caches/player-taps/" | head -5; ls -la "$HOME/Library/Caches/player-taps/offline" 2>&1 | tail -1
time curl -s -m 20 -o /dev/null -w "%{http_code} %{time_total}\n" -X POST "http://127.0.0.1:8123/youtubei/v1/search?prettyPrint=false" -H "Content-Type: application/json" -d '{"query":"nova lane","params":"EgWKAQIgAWoMEA4QChADEAQQCRAF","context":{}}'
time curl -s -m 20 -o /dev/null -w "%{http_code} %{time_total}\n" "http://127.0.0.1:8123/art0.jpg"
