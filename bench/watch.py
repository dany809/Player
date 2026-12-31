"""watch.py OUT  looks into the app while a test uses it, and keeps what it sees once the main thread stands still.
Frozen is: in four looks in a row it is never back at waiting for something to do."""
import re, subprocess, sys, time, pathlib, shutil
out = pathlib.Path(sys.argv[1]); seconds = int(sys.argv[2]); marks = 0; kept = 0; last = None
end = time.time() + seconds
while time.time() < end:
    time.sleep(3)
    pid = subprocess.run("pgrep -f 'Yattee.app/Yattee' | head -1", shell=True, capture_output=True, text=True).stdout.strip()
    if not pid: marks = 0; continue
    try: subprocess.run(["sample", pid, "1", "5", "-mayDie", "-file", "/tmp/look.txt"], capture_output=True, timeout=40)
    except subprocess.TimeoutExpired: print("sample takes too long", flush=True); continue
    text = pathlib.Path("/tmp/look.txt").read_text(errors="replace") if pathlib.Path("/tmp/look.txt").exists() else ""
    part = re.search(r"\n    (\d+) Thread_\d+[^\n]*(?:Main Thread|com.apple.main-thread)[^\n]*\n(.*?)(?=\n    \d+ Thread_|\nTotal number)", text, re.S)
    if not part: continue
    whole = int(part[1])
    idle = sum(int(n) for n in re.findall(r"(\d+) mach_msg2_trap", part[2]))
    busy = whole > 20 and idle < whole * 0.04
    marks = marks + 1 if busy and pid == last else (1 if busy else 0); last = pid
    if marks:
        cpu = subprocess.run(["ps", "-o", "%cpu=", "-p", pid], capture_output=True, text=True).stdout.strip()
        print(time.strftime("%H:%M:%S", time.gmtime()), "busy", marks, "cpu", cpu, "idle", idle, "of", whole, flush=True)
    if marks >= 4 and kept < 4:
        kept += 1
        (out / f"frozen-{kept}.txt").write_text(text[:260000])
        print("FROZEN, kept", kept, flush=True)
