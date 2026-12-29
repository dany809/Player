"""Sums up what the app's main thread did in each step of the smoothness test."""
import collections, pathlib, re, sys

folder = pathlib.Path(sys.argv[1])
IDLE = ("mach_msg", "__CFRunLoopServiceMachPort", "semaphore_wait", "__psynch", "__ulock_wait", "__workq_kernreturn")


def seconds(text):
    h, m, s = (int(x) for x in text.split(":"))
    return h * 3600 + m * 60 + s


steps = []
for line in (folder / "steps.txt").read_text().splitlines() if (folder / "steps.txt").exists() else []:
    a, b, name = line.split(" ", 2)
    steps.append((seconds(a), seconds(b), name))

stalls = collections.defaultdict(list)
for line in (folder / "stalls.txt").read_text().splitlines() if (folder / "stalls.txt").exists() else []:
    clock, screen, ms, _ = line.split(" ")
    at = seconds(clock.split(".")[0])
    name = next((n for a, b, n in steps if a <= at <= b), "starting " + screen)
    stalls[name].append(int(ms))

line_shape = re.compile(r"^([ +!:|]*)(\d+) (.*)$")
total, busy = collections.Counter(), collections.Counter()
inside, own = collections.defaultdict(collections.Counter), collections.defaultdict(collections.Counter)
for file in sorted(folder.glob("smooth-*.txt")):
    stamp = file.stem.split("-")[1]
    begin = int(stamp[:2]) * 3600 + int(stamp[2:4]) * 60 + int(stamp[4:])
    name = next((n for a, b, n in steps if a <= begin + 1.5 <= b), None)
    if name is None:
        continue
    rows, on = [], False
    for row in file.read_text(errors="replace").splitlines():
        found = line_shape.match(row)
        if not found:
            if on and rows:
                break
            continue
        depth, count, text = len(found[1]), int(found[2]), found[3]
        if text.startswith("Thread_"):
            if on:
                break
            on = "main-thread" in text or "Main Thread" in text
            rows = []
            continue
        if on:
            rows.append((depth, count, text))
    path = []
    for i, (depth, count, text) in enumerate(rows):
        while path and path[-1][0] >= depth:
            path.pop()
        path.append((depth, text))
        children, j = 0, i + 1
        first = rows[j][0] if j < len(rows) else 0
        while j < len(rows) and rows[j][0] > depth:
            if rows[j][0] == first:
                children += rows[j][1]
            j += 1
        mine = count - children
        if mine <= 0:
            continue
        total[name] += mine
        if any(word in text for word in IDLE):
            continue
        busy[name] += mine
        seen = set()
        for _, frame in path:
            symbol = re.sub(r"  \\[0x.*|  \+ .*", "", re.sub(r"  \[0x[^]]*\].*", "", frame))
            symbol = re.sub(r" \+ [\d,.x]+", "", symbol)
            if symbol not in seen:
                seen.add(symbol)
                inside[name][symbol] += mine
        own[name][re.sub(r" \+ [\d,.x]+", "", re.sub(r"  \[0x[^]]*\].*", "", text))] += mine

for a, b, name in steps:
    if not total[name]:
        print(f"\n## {name}: no samples, stalls {sorted(stalls[name], reverse=True)[:8]}")
        continue
    print(f"\n## {name}: main thread busy {100 * busy[name] // total[name]}%, stalls over 100 ms: {len(stalls[name])} {sorted(stalls[name], reverse=True)[:8]}")
    ours = [(s, c) for s, c in inside[name].most_common(2500) if "Yattee" in s and "main" != s[:4]]
    for symbol, count in ours[:26]:
        print(f"  {100 * count / total[name]:5.1f}%  {symbol[:170]}")
    print("  -- system, at the end of the path")
    for symbol, count in own[name].most_common(8):
        print(f"  {100 * count / total[name]:5.1f}%  {symbol[:120]}")
for name in stalls:
    if name.startswith("starting"):
        print(f"\n## {name}: stalls {sorted(stalls[name], reverse=True)[:10]}")
