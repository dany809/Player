echo "== hints"
day=$(date -u +%Y%m%d)
for version in "1.$day.01.00" "1.20261215.01.00"; do
for input in "daft pun" "daft" "travis sco"; do
  code=$(curl -s -m 12 -o hints.json -w "%{http_code}" -X POST "https://music.youtube.com/youtubei/v1/music/get_search_suggestions?prettyPrint=false" -H "Content-Type: application/json" -H "Origin: https://music.youtube.com" -H "Cookie: SOCS=CAI" -A "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15" -d "{\"input\":\"$input\",\"context\":{\"client\":{\"clientName\":\"WEB_REMIX\",\"clientVersion\":\"$version\",\"hl\":\"en\"}}}")
  echo "$version '$input': $code, $(wc -c < hints.json) bytes"
  head -c 900 hints.json; echo
done; done
python3 - <<'PY'
import json
def shape(x, depth=0, path=""):
    if depth > 9: return
    if isinstance(x, dict):
        for k, v in x.items():
            if k in ("trackingParams", "clickTrackingParams", "responseContext", "loggingContext"): continue
            print("  " * depth + k + (": " + str(v)[:70] if not isinstance(v, (dict, list)) else ""))
            shape(v, depth + 1)
    elif isinstance(x, list) and x:
        print("  " * depth + f"[{len(x)}]"); shape(x[0], depth + 1)
shape(json.load(open("hints.json")))
PY
