#!/usr/bin/env python3
"""Draws the app's own icons into source/. The others there come from Phosphor (see README.md).

One hand for all of them: a page of 256, lines of 20 with round ends, wide round
corners, and solid shapes for what plays.
"""
import math, pathlib

HERE = pathlib.Path(__file__).resolve().parent / "source"


def rounded(points):
    """A closed shape with corners (x, y, radius) as a path."""
    n, parts = len(points), []
    for i, (x, y, r) in enumerate(points):
        ax, ay, _ = points[i - 1]
        bx, by, _ = points[(i + 1) % n]
        ua, ub = math.hypot(ax - x, ay - y), math.hypot(bx - x, by - y)
        a = ((ax - x) / ua, (ay - y) / ua)
        b = ((bx - x) / ub, (by - y) / ub)
        half = math.acos(max(-1, min(1, a[0] * b[0] + a[1] * b[1]))) / 2
        cut = min(r / math.tan(half), ua / 2, ub / 2)
        size = cut * math.tan(half)
        turn = 1 if a[0] * b[1] - a[1] * b[0] < 0 else 0
        start = (x + a[0] * cut, y + a[1] * cut)
        end = (x + b[0] * cut, y + b[1] * cut)
        parts.append(f"{'M' if i == 0 else 'L'}{start[0]:.2f} {start[1]:.2f}A{size:.2f} {size:.2f} 0 0 {turn} {end[0]:.2f} {end[1]:.2f}")
    return "".join(parts) + "Z"


def line(d): return f'<path d="{d}" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="20"/>'
def solid(d, rule="nonzero"): return f'<path d="{d}" fill="currentColor" fill-rule="{rule}"/>'
def dot(x, y, r): return f'<circle cx="{x}" cy="{y}" r="{r}" fill="currentColor"/>'
def bar(x, y, w, h, r=None): return rounded_rect(x, y, w, h, min(w, h) / 2 if r is None else r)


def rounded_rect(x, y, w, h, r):
    return f"M{x + r} {y}h{w - 2 * r}a{r} {r} 0 0 1 {r} {r}v{h - 2 * r}a{r} {r} 0 0 1 -{r} {r}h-{w - 2 * r}a{r} {r} 0 0 1 -{r} -{r}v-{h - 2 * r}a{r} {r} 0 0 1 {r} -{r}Z"


def arc(cx, cy, r, start, end):
    """Part of a circle, in degrees from the top, clockwise."""
    p = lambda t: (cx + r * math.sin(math.radians(t)), cy - r * math.cos(math.radians(t)))
    a, b = p(start), p(end)
    return f"M{a[0]:.2f} {a[1]:.2f}A{r} {r} 0 {1 if end - start > 180 else 0} 1 {b[0]:.2f} {b[1]:.2f}"


def mask(name, shape, holes, dots=()):
    """A solid shape with lines and dots cut out of it."""
    cut = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#000"/>' for x, y, r in dots) + "".join(f'<path d="{d}" fill="none" stroke="#000" stroke-linecap="round" stroke-linejoin="round" stroke-width="{w}"/>' for d, w in holes)
    return f'<mask id="{name}" maskUnits="userSpaceOnUse" x="0" y="0" width="256" height="256"><rect width="256" height="256" fill="#fff"/>{cut}</mask><g mask="url(#{name})">{solid(shape)}</g>'


house = rounded([(38, 110, 26), (128, 32, 24), (218, 110, 26), (218, 220, 38), (38, 220, 38)])
house_solid = rounded([(28, 105, 32), (128, 19, 32), (228, 105, 32), (228, 230, 48), (28, 230, 48)])
play = lambda x, y, w, h, r: rounded([(x, y, r), (x + w, y + h / 2, r), (x, y + h, r)])

ICONS = {
    "home": line(house) + line("M128 178v42"),
    "home.fill": mask("m", house_solid, [("M128 178v80", 22)]),
    "playlists.fill": mask(
        "m", rounded_rect(24, 24, 208, 208, 52), [("M68 80h120", 18), ("M68 124h48", 18), ("M68 168h30", 18), ("M166 174v-52l24 7", 16)], [(150, 175, 23)]
    ),
    "play": solid(play(66, 36, 158, 184, 22)),
    "pause": solid(bar(62, 42, 48, 172, 18) + bar(146, 42, 48, 172, 18)),
    "next": solid(play(42, 50, 138, 156, 20) + bar(186, 50, 26, 156)),
    "previous": solid(rounded([(214, 50, 20), (214, 206, 20), (76, 128, 20)]) + bar(44, 50, 26, 156)),
    "lyrics": line("M76 212l0 -28H72a40 40 0 0 1 -40 -40V84a40 40 0 0 1 40 -40H184a40 40 0 0 1 40 40V144a40 40 0 0 1 -40 40H112Z") + line("M80 96h96") + line("M80 134h56"),
    "share": line("M92 104H76a32 32 0 0 0 -32 32v48a32 32 0 0 0 32 32H180a32 32 0 0 0 32 -32V136a32 32 0 0 0 -32 -32H164") + line("M128 152V28") + line("M90 64l38 -36l38 36"),
    "airplay": line(arc(128, 122, 98, -142, 142)) + line(arc(128, 122, 56, -132, 132)) + solid(rounded([(128, 128, 12), (186, 224, 16), (70, 224, 16)])),
    "video": line(rounded_rect(24, 62, 144, 132, 36)) + line(rounded([(168, 116, 10), (232, 82, 20), (232, 174, 20), (168, 140, 10)])),
    "video.fill": solid(rounded_rect(16, 54, 156, 148, 44)) + solid(rounded([(186, 108, 14), (242, 70, 22), (242, 186, 22), (186, 148, 14)])),
    "more": dot(52, 128, 17) + dot(128, 128, 17) + dot(204, 128, 17),
    "queue": line("M36 64h184") + line("M36 128h96") + line("M36 192h96") + solid(play(164, 108, 74, 104, 14)),
    "play.next": solid(play(30, 30, 58, 76, 12)) + line("M116 68h104") + line("M40 134h180") + line("M40 196h180"),
    "play.last": line("M40 60h180") + line("M40 122h180") + solid(play(30, 150, 58, 76, 12)) + line("M116 188h104"),
}


def main():
    for name, shapes in ICONS.items():
        (HERE / f"{name}.svg").write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">{shapes}</svg>\n')
    print(len(ICONS), "drawn")


if __name__ == "__main__":
    main()
