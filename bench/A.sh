compile demo; put_on
cat > "$base/looks.py" <<'P'
import subprocess, sys, time, re, pathlib
out=pathlib.Path(sys.argv[1]); end=time.time()+int(sys.argv[2])
while time.time()<end:
    pid=subprocess.run("pgrep -f 'Yattee.app/Yattee' | head -1", shell=True, capture_output=True, text=True).stdout.strip()
    if not pid: time.sleep(1); continue
    stamp=time.strftime("%H%M%S", time.gmtime())
    try: subprocess.run(["sample", pid, "4", "2", "-mayDie", "-file", "/tmp/look2.txt"], capture_output=True, timeout=60)
    except subprocess.TimeoutExpired: continue
    p=pathlib.Path("/tmp/look2.txt")
    if not p.exists(): continue
    t=p.read_text(errors="replace"); p.unlink()
    m=re.search(r'\n    \d+ Thread_[^\n]*(?:Main Thread|com.apple.main-thread)',t)
    if not m: continue
    i=m.start()+1; j=re.search(r'\n    \d+ Thread_',t[i+10:])
    (out/f"look-{stamp}.txt").write_text(t[i:i+10+(j.start() if j else len(t))][:3000000])
    time.sleep(2)
P
( python3 -u "$base/looks.py" "$out" 240 > "$out/looks.txt" 2>&1 ) & eye=$!
taps "TapTests/testSmoothLyrics"
kill $eye 2>/dev/null
