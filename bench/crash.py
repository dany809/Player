"""Prints the newest crash reports of the app in few lines. usage: crash.py [how many]"""
import glob, json, os, subprocess, sys
files = sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/Yattee*.ips")) + glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/Player*.ips")), key=os.path.getmtime)
print(len(files), "crash reports")
for path in files[-int(sys.argv[1] if len(sys.argv) > 1 else 1):]:
    head, body = open(path).read().split("\n", 1)
    report = json.loads(body)
    print("==", os.path.basename(path), report.get("captureTime"))
    print("exception:", report.get("exception"), "| termination:", {k: v for k, v in (report.get("termination") or {}).items() if k != "byPid"})
    print("says:", json.dumps(report.get("asi"))[:1500])
    images = report["usedImages"]
    def frames(list_, most=40):
        for frame in list_[:most]:
            image = images[frame["imageIndex"]] if frame.get("imageIndex", -1) < len(images) else {}
            name = subprocess.run(["xcrun", "swift-demangle", "-compact", frame.get("symbol", "")], capture_output=True, text=True).stdout.strip() if frame.get("symbol") else hex(frame.get("imageOffset", 0))
            print("  ", (image.get("name") or "?")[:28].ljust(28), name[:200], frame.get("sourceFile", ""), frame.get("sourceLine", ""))
    if report.get("lastExceptionBacktrace"): print("exception backtrace:"); frames(report["lastExceptionBacktrace"])
    for thread in report["threads"]:
        if thread.get("triggered"): print("thread", thread.get("name") or thread.get("queue")); frames(thread["frames"])
