#!/usr/bin/env python3
"""Makes the app icon in its six colors, for Apple's Icon Composer.

Four bars of a sound wave, with a dot that jumps on one of them like a beat.
iOS adds the glass, the dark and the tinted looks by itself.
"""
import json, pathlib
import numpy as np
from PIL import Image

APP = pathlib.Path(__file__).resolve().parent.parent / "app"
S, W, GAP = 1024, 114, 44
LEFT = (S - 4 * W - 3 * GAP) / 2
BARS = [(244, 512), (306, 615), (470, 512), (214, 512)]  # height, middle
DOT = (LEFT + (W + GAP) + W / 2, 358)


def color(code, alpha=1.0):
    return "srgb:" + ",".join(f"{int(code[i:i + 2], 16) / 255:.5f}" for i in (1, 3, 5)) + f",{alpha:.5f}"


def fade(top, bottom, start=0.0, stop=1.0):
    return {"linear-gradient": [color(top), color(bottom)], "orientation": {"start": {"x": 0.5, "y": start}, "stop": {"x": 0.5, "y": stop}}}


def glow(path, code):
    """The light around the dot."""
    y, x = np.mgrid[0:S, 0:S]
    far = np.hypot(x - DOT[0], y - DOT[1])
    alpha = 0.62 * np.exp(-(far / 96) ** 2) + 0.20 * np.exp(-(far / 210) ** 2)
    rgb = [int(code[i:i + 2], 16) for i in (1, 3, 5)]
    pixels = np.zeros((S, S, 4), np.uint8)
    pixels[..., :3] = rgb
    pixels[..., 3] = np.clip(alpha * 255, 0, 255)
    Image.fromarray(pixels, "RGBA").save(path, optimize=True)


AMBER = ("#FFC56B", "#FF9320", "#FFA938")
GOLD = ("#FFE49A", "#FFC02F", "#FFCF5C")
LOOKS = {
    # name: background by day, by night, bars, dot
    "Player": (("#4A63FF", "#141B73"), ("#2B2D38", "#08080B"), ("#FFFFFF", "#CFD8FF"), AMBER),
    "PlayerBlack": (("#2B2D38", "#08080B"), ("#1D1E26", "#050507"), ("#FFFFFF", "#D3D6E2"), AMBER),
    "PlayerWhite": (("#FFFFFF", "#E9E6DF"), ("#2B2D38", "#08080B"), ("#2B2C34", "#101116"), AMBER),
    "PlayerGreen": (("#2FD08A", "#07563F"), ("#0B3B2D", "#04130F"), ("#FFFFFF", "#D5F7E7"), GOLD),
    "PlayerPurple": (("#A06BFF", "#35127D"), ("#2C1559", "#0B0518"), ("#FFFFFF", "#E6D9FF"), AMBER),
    "PlayerRose": (("#FF6F91", "#8E1546"), ("#4B1028", "#14040B"), ("#FFFFFF", "#FFDCE6"), GOLD),
}


def main():
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{}</svg>\n'
    bars = "".join(f'<rect x="{LEFT + i * (W + GAP):g}" y="{middle - h / 2:g}" width="{W}" height="{h}" rx="{W / 2:g}"/>' for i, (h, middle) in enumerate(BARS))
    dot_y = DOT[1] / S
    for name, (day, night, bar, dot) in LOOKS.items():
        folder = APP / "Yattee/Icons" / f"{name}.icon"
        (folder / "Assets").mkdir(parents=True, exist_ok=True)
        (folder / "Assets/bars.svg").write_text(svg.format(bars))
        (folder / "Assets/dot.svg").write_text(svg.format(f'<circle cx="{DOT[0]:g}" cy="{DOT[1]:g}" r="{W / 2:g}"/>'))
        # On dark, dark bars would be lost
        bar_fill = {"fill-specializations": [{"value": fade(*bar, 0.2, 0.8)}, {"appearance": "dark", "value": fade("#FFFFFF", "#D3D6E2", 0.2, 0.8)}]}
        groups = [
            {"layers": [{"fill": fade(dot[0], dot[1], dot_y - 0.06, dot_y + 0.06), "glass": True, "hidden": False, "image-name": "dot.svg", "name": "dot"}],
             "shadow": {"kind": "layer-color", "opacity": 0.6}, "specular": True, "translucency": {"enabled": False, "value": 0.5}},
            {"layers": [{**bar_fill, "glass": True, "hidden": False, "image-name": "bars.svg", "name": "bars"}],
             "shadow": {"kind": "neutral", "opacity": 0.5}, "specular": True, "translucency": {"enabled": True, "value": 0.2}},
        ]
        if dot[2]:
            glow(folder / "Assets/glow.png", dot[2])
            groups.append({"layers": [{"glass": False, "hidden-specializations": [{"value": False}, {"appearance": "tinted", "value": True}], "image-name": "glow.png", "name": "glow"}],
                           "shadow": {"kind": "none", "opacity": 0}, "specular": False, "translucency": {"enabled": False, "value": 0.5}})
        icon = {"fill-specializations": [{"value": fade(*day)}, {"appearance": "dark", "value": fade(*night)}],
                "groups": groups, "supported-platforms": {"squares": ["iOS"]}}
        (folder / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
    print(len(LOOKS), "app icons")


if __name__ == "__main__":
    main()
