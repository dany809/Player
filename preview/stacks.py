"""Says in few words what an app was doing, from the files of macOS "sample".

Usage: stacks.py FILE... [--all]. Prints where the main thread spent most of the
time, and with --all also every other thread, to find two that wait for each other.
"""
import re
import sys

LINE = re.compile(r"^([\s+!:|]*)(\d+) (.*)$")


def threads(text):
    if "Call graph:" not in text:
        return []
    body = text.split("Call graph:", 1)[1].split("Total number in stack", 1)[0]
    roots, stack = [], []
    for line in body.splitlines():
        match = LINE.match(line)
        if not match:
            continue
        node = (len(match[1]), int(match[2]), re.sub(r"\s+\[0x[0-9a-f, x.]+\]", "", match[3]).strip(), [])
        while stack and stack[-1][0] >= node[0]:
            stack.pop()
        (stack[-1][3] if stack else roots).append(node)
        stack.append(node)
    return roots


def heaviest(node):
    path = []
    while node[3]:
        node = max(node[3], key=lambda child: child[1])
        path.append((node[1], node[2]))
    return path


every = "--all" in sys.argv
for name in [a for a in sys.argv[1:] if not a.startswith("--")]:
    print(f"\n== {name.rsplit('/', 1)[-1]}")
    for index, thread in enumerate(threads(open(name, errors="replace").read())):
        main = index == 0
        path = heaviest(thread)
        if not main and (not every or not path):
            continue
        # An idle thread is not worth its lines, a waiting one is.
        if not main and re.search(r"workq_kernreturn|start_wqthread$", path[-1][1]):
            continue
        print(f"-- {thread[2][:110]}  ({thread[1]})")
        keep = 34 if main else 12
        ours = [f for f in path[:-keep] if "in Yattee" in f[1]]
        for count, frame in ours[-14:] + path[-keep:]:
            print(f"   {count:5} {frame[:170]}")
