#!/usr/bin/env python3
"""Makes the app's icons.

Every file in source/ becomes a symbol of its own in the asset catalog, to be
used like Apple's: it follows the text size and takes any color. Lines are drawn
in one thickness, so that all of them look like one hand made them.

Needs rsvg-convert, numpy, scikit-image and Pillow. Run it after a change:
    python3 icons/build.py
"""
import io, json, pathlib, re, shutil, subprocess
import numpy as np
from PIL import Image
from skimage import measure

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "app/Yattee/Assets.xcassets/Icons"
LINE = 20          # of a page that is 256 wide
PIXELS = 4096      # how finely the shape is read
SIDE = 132.0       # the width of the page on the drawing sheet of a symbol
CAP = 70.459       # the height of a capital letter there


def drawing(file, line=LINE):
    """The picture in black, with every line in the same thickness."""
    text = file.read_text().replace("currentColor", "#000")
    return re.sub(r'stroke-width="[\d.]+"', f'stroke-width="{line}"', text)


def outlines(svg):
    """The edges of the drawn shape, in units of the 256 page."""
    png = subprocess.run(["rsvg-convert", "-w", str(PIXELS), "-h", str(PIXELS), "-f", "png"], input=svg.encode(), stdout=subprocess.PIPE, check=True).stdout
    ink = np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[..., 3] / 255.0
    ink = np.pad(ink, 2)
    result = []
    for edge in measure.find_contours(ink, 0.5, positive_orientation="high"):
        if len(edge) < 12: continue
        edge = measure.approximate_polygon(edge, 0.3)
        points = (edge[:, ::-1] - 2 + 0.5) * 256 / PIXELS
        result.append(points[:-1])
    return result


def symbol(paths):
    """A symbol sheet with one weight, since the app sets one, in the three sizes.
    Without the large one, bars and lists of iOS leave the picture out."""
    guide = 'style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;"'
    lines = shapes = ""
    x0 = 1400.0
    for name, base, size in (("S", 696, 0.783), ("M", 1126, 1.0), ("L", 1556, 1.29)):
        scale = SIDE * size / 256
        # Centered on the middle of a capital letter, like Apple's symbols.
        top = -CAP / 2 - SIDE * size / 2
        xs = np.concatenate([p[:, 0] for p in paths]) * scale
        left, right, margin = xs.min(), xs.max(), 9.0 * size
        d = ""
        for points in paths:
            placed = points * scale + np.array([margin - left, top])
            d += "M" + "L".join(f"{x:.2f} {y:.2f}" for x, y in placed) + "Z"
        lines += f'<line id="Baseline-{name}" {guide} x1="263" x2="3036" y1="{base}" y2="{base}"/>'
        lines += f'<line id="Capline-{name}" {guide} x1="263" x2="3036" y1="{base - CAP:.3f}" y2="{base - CAP:.3f}"/>'
        for side, x in (("left", x0), ("right", x0 + right - left + 2 * margin)):
            lines += f'<line id="{side}-margin-Regular-{name}" {guide} x1="{x:.2f}" x2="{x:.2f}" y1="{base - 95.215:.3f}" y2="{base + 24.121:.3f}"/>'
        shapes += f'<g id="Regular-{name}" transform="matrix(1 0 0 1 {x0:.2f} {base})"><path d="{d}"/></g>'
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">
<g id="Notes"><rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/><text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;text-anchor:end;" transform="matrix(1 0 0 1 3036 1933)">Template v.3.0</text></g>
<g id="Guides">{lines}</g>
<g id="Symbols">{shapes}</g>
</svg>
'''


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    info = {"info": {"author": "xcode", "version": 1}}
    (OUT / "Contents.json").write_text(json.dumps(info, indent=2) + "\n")
    names = []
    for file in sorted((HERE / "source").glob("*.svg")):
        name = "icon." + file.stem
        folder = OUT / (name + ".symbolset")
        folder.mkdir()
        (folder / (name + ".svg")).write_text(symbol(outlines(drawing(file))))
        (folder / "Contents.json").write_text(json.dumps({**info, "symbols": [{"filename": name + ".svg", "idiom": "universal"}]}, indent=2) + "\n")
        names.append(name)
    print(len(names), "symbols")


if __name__ == "__main__":
    main()
