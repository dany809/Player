compile demo; put_on
for n in 1 2; do
  SIMCTL_CHILD_PLAYER_DEMO=lyrics-scrolling SIMCTL_CHILD_PLAYER_THEME=dark limit 90 xcrun simctl launch --terminate-running-process "$udid" stream.yattee.app
  sleep 14
  pid=$(pgrep -f 'Yattee.app/Yattee' | head -1); say "pid $pid"
  sample "$pid" 8 1 -mayDie -file "$base/s.txt" > /dev/null 2>&1; ls -la "$base/s.txt"
  python3 - "$base/s.txt" "$out/scroll-$n.txt" <<'P'
import sys,re
t=open(sys.argv[1],errors='replace').read()
m=re.search(r'\n    \d+ Thread_[^\n]*(?:Main Thread|com.apple.main-thread)',t); i=m.start()+1
j=re.search(r'\n    \d+ Thread_',t[i+10:]); part=t[i:i+10+(j.start() if j else len(t))]
open(sys.argv[2],'w').write(part[:3500000])
k=t.find('Sort by top of stack'); open(sys.argv[2].replace('scroll-','tops-'),'w').write(t[k:k+9000])
P
  sleep 12
done
