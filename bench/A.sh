compile demo; put_on
( taps "TapTests/testSmoothPlayer" ) & job=$!
for i in $(seq 60); do
  sleep 6; kill -0 $job 2>/dev/null || break
  pid=$(pgrep -f "Yattee.app/Yattee" | head -1); [ -n "$pid" ] || continue
  cpu=$(ps -o %cpu= -p "$pid" | tr -d ' '); say "cpu $cpu"
  if [ "${cpu%.*}" -gt 85 ] && [ "$(ls "$out"/sample-*.txt 2>/dev/null | wc -l)" -lt 5 ]; then sample "$pid" 2 -mayDie -file "$base/s.txt" >/dev/null 2>&1; head -c 180000 "$base/s.txt" > "$out/sample-$i.txt"; touch "$base/bring"; fi
done
wait $job
