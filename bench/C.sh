compile demo; put_on
folder="$HOME/Library/Caches/player-taps"; mkdir -p "$folder"; rm -f "$folder/stalls.txt"
for n in 1 2; do
  SIMCTL_CHILD_PLAYER_DEMO=related SIMCTL_CHILD_PLAYER_THEME=dark SIMCTL_CHILD_PLAYER_REPORT="$folder/state.json" limit 90 xcrun simctl launch --terminate-running-process "$udid" stream.yattee.app
  sleep 11
  pid=$(pgrep -f 'Yattee.app/Yattee' | head -1); say "pid $pid"
  [ $n = 1 ] || { sample "$pid" 7 1 -mayDie -file "$base/s.txt" > /dev/null 2>&1; ls -la "$base/s.txt"; }
  sleep 9
  cp "$folder/stalls.txt" "$out/stalls-$n.txt"
done
python3 - "$base/s.txt" "$out/related.txt" <<'P'
import sys,re
t=open(sys.argv[1],errors='replace').read()
m=re.search(r'\n    \d+ Thread_[^\n]*(?:Main Thread|com.apple.main-thread)',t); i=m.start()+1
j=re.search(r'\n    \d+ Thread_',t[i+10:]); part=t[i:i+10+(j.start() if j else len(t))]
open(sys.argv[2],'w').write(part[:4500000])
P
