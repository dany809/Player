[ -d "$(app_of demo)" ] || compile demo; put_on
( taps "TapTests/testLyricsScrollForLong" ) & job=$!
sleep 30; n=0
for i in $(seq 110); do
  kill -0 $job 2>/dev/null || break
  pid=$(pgrep -f "Yattee.app/Yattee" | head -1)
  if [ -n "$pid" ]; then
    cpu=$(ps -o %cpu= -p "$pid" | tr -d ' '); say "cpu $cpu"
    if [ "${cpu%.*}" -gt 85 ]; then busy=$((${busy:-0}+1)); else busy=0; fi
    if [ "$busy" -ge 3 ]; then sample "$pid" 1 -mayDie -file "$base/s.txt" >/dev/null 2>&1; n=$((n+1)); head -c 150000 "$base/s.txt" > "$out/sample-$((n % 6)).txt"; date -u +%H:%M:%S >> "$out/sample-$((n % 6)).txt"; touch "$base/bring"; fi
  fi
  sleep 5
done
wait $job
