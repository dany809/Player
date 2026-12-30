"""Draws made-up cover art for the preview songs. Usage: make_art.py OUT_DIR"""
import math, pathlib, random, sys
from PIL import Image, ImageDraw, ImageFilter

OUT = pathlib.Path(sys.argv[1]); OUT.mkdir(parents=True, exist_ok=True)
S = 720


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def ramp(top, bottom, size=(S, S)):
    strip = Image.new("RGB", (1, size[1]))
    for y in range(size[1]):
        strip.putpixel((0, y), mix(top, bottom, y / (size[1] - 1)))
    return strip.resize(size)


def grain(image, amount=9):
    rng = random.Random(4)
    noise = Image.frombytes("L", (240, 240), bytes(rng.randrange(256) for _ in range(240 * 240))).resize(image.size)
    return Image.blend(image, Image.merge("RGB", [noise] * 3), amount / 255)


def waves(image, colors, base, height, freq, seed=0):
    d = ImageDraw.Draw(image)
    for i, color in enumerate(colors):
        y0 = base + i * height
        pts = [(x, y0 + math.sin(x / freq + i * 1.7 + seed) * 26 + math.sin(x / (freq * 0.43) + i) * 9) for x in range(0, S + 8, 8)]
        d.polygon(pts + [(S, S), (0, S)], fill=color)
    return image


def moon():
    im = ramp((10, 16, 44), (44, 70, 150)); d = ImageDraw.Draw(im)
    d.ellipse((190, 120, 530, 460), fill=(240, 232, 208)); d.ellipse((250, 90, 570, 410), fill=(20, 30, 74))
    for i in range(9):
        d.rectangle((0, 520 + i * 24, S, 526 + i * 24), fill=mix((60, 90, 180), (14, 20, 50), i / 9))
    return im


def harbour():
    return waves(ramp((178, 226, 219), (92, 178, 176)), [(38, 132, 138), (22, 100, 112), (13, 70, 86), (8, 44, 60)], 330, 90, 88)


def copper():
    im = ramp((250, 176, 84), (190, 66, 34)); d = ImageDraw.Draw(im)
    d.ellipse((160, 150, 560, 550), fill=(255, 226, 160))
    for i in range(8):
        d.rectangle((0, 380 + i * 42, S, 380 + i * 42 + 8 + i * 4), fill=(150, 44, 30))
    return im


def windows():
    im = ramp((26, 14, 40), (8, 6, 16)); d = ImageDraw.Draw(im); rng = random.Random(7)
    for x in range(6):
        for y in range(8):
            c = rng.choice([(255, 196, 84), (232, 64, 140), (52, 32, 74), (52, 32, 74), (40, 24, 60)])
            d.rounded_rectangle((60 + x * 102, 50 + y * 80, 60 + x * 102 + 74, 50 + y * 80 + 50), 6, fill=c)
    return im


def glass():
    im = ramp((206, 232, 206), (70, 140, 96)); rng = random.Random(3)
    for i in range(16):
        layer = Image.new("RGBA", (S, S)); d = ImageDraw.Draw(layer)
        cx, cy, r = rng.randrange(S), rng.randrange(S), rng.randrange(90, 230)
        a = rng.random() * 6
        d.polygon([(cx + r * math.cos(a + k * 2.1), cy + r * math.sin(a + k * 2.1)) for k in range(3)], fill=rng.choice([(16, 92, 58, 90), (232, 250, 190, 90), (40, 150, 96, 100)]))
        im.paste(layer, (0, 0), layer)
    return im


def full_moon():
    im = ramp((58, 40, 120), (16, 12, 44)); d = ImageDraw.Draw(im); rng = random.Random(9)
    for _ in range(90):
        x, y = rng.randrange(S), rng.randrange(S); d.ellipse((x, y, x + 3, y + 3), fill=(220, 210, 255))
    d.ellipse((230, 200, 490, 460), fill=(250, 244, 226))
    return im


def violet():
    im = ramp((120, 60, 190), (54, 20, 90)); d = ImageDraw.Draw(im)
    for i in range(11):
        r = 640 - i * 56
        d.ellipse((S / 2 - r / 2, S - r / 2, S / 2 + r / 2, S + r / 2), fill=mix((244, 170, 220), (70, 26, 120), i / 11))
    return im


def marigold():
    im = ramp((255, 206, 72), (240, 150, 26)); d = ImageDraw.Draw(im)
    for ring, (r, color) in enumerate([(330, (226, 104, 20)), (250, (255, 184, 40)), (165, (190, 70, 16))]):
        for k in range(14):
            a = k / 14 * math.tau + ring * 0.2
            x, y = S / 2 + math.cos(a) * r * 0.6, S / 2 + math.sin(a) * r * 0.6
            d.ellipse((x - r * 0.28, y - r * 0.28, x + r * 0.28, y + r * 0.28), fill=color)
    d.ellipse((300, 300, 420, 420), fill=(96, 36, 12))
    return im


def tide():
    return waves(ramp((236, 214, 176), (214, 186, 140)), [(120, 190, 178), (62, 150, 146), (28, 104, 110)], 260, 130, 120, 2)


def plain_red():
    im = Image.new("RGB", (S, S), (240, 234, 224)); d = ImageDraw.Draw(im)
    d.ellipse((130, 190, 470, 530), fill=(212, 38, 44)); d.rectangle((400, 0, 420, S), fill=(24, 22, 26))
    return im


def arcade():
    im = ramp((255, 110, 190), (70, 40, 160)); d = ImageDraw.Draw(im)
    for i in range(13):
        d.line((S / 2, 400, -700 + i * 178, S), fill=(110, 240, 250), width=4)
    for i in range(7):
        y = 400 + i * i * 9; d.line((0, y, S, y), fill=(110, 240, 250), width=4)
    d.polygon([(200, 400), (360, 170), (520, 400)], fill=(255, 224, 90))
    return im


def winter():
    return waves(ramp((226, 226, 226), (170, 170, 170)), [(138, 138, 138), (100, 100, 100), (62, 62, 62), (30, 30, 30)], 280, 100, 70, 1)


def away():
    im = Image.new("RGB", (S, S), (28, 92, 210)); d = ImageDraw.Draw(im)
    d.pieslice((-200, -200, 560, 560), 0, 90, fill=(246, 246, 240)); d.pieslice((200, 200, 960, 960), 180, 270, fill=(250, 196, 60))
    return im


def ember():
    im = Image.new("RGB", (S, S), (14, 8, 8)); d = ImageDraw.Draw(im)
    for i in range(20):
        r = 300 - i * 14; d.ellipse((S / 2 - r, S / 2 - r, S / 2 + r, S / 2 + r), fill=mix((40, 10, 8), (255, 120, 40), (i / 20) ** 1.6))
    return im.filter(ImageFilter.GaussianBlur(10))


def person(cover):
    """Somebody on a stage, in the colors of a cover, as wide as an artist's picture."""
    im = cover.resize((1440, 1440)).crop((0, 420, 1440, 1020)).filter(ImageFilter.GaussianBlur(70))
    glow = Image.new("L", im.size); d = ImageDraw.Draw(glow)
    d.ellipse((430, 10, 1010, 590), fill=150)
    im = Image.composite(Image.blend(im, Image.new("RGB", im.size, (255, 244, 230)), 0.55), im, glow.filter(ImageFilter.GaussianBlur(90)))
    body = Image.new("L", im.size); d = ImageDraw.Draw(body)
    d.ellipse((640, 110, 800, 320), fill=255)
    d.rounded_rectangle((684, 280, 756, 420), 30, fill=255)
    d.polygon([(560, 600), (580, 450), (670, 385), (770, 385), (860, 450), (880, 600)], fill=255)
    d.line([(860, 600), (905, 330), (800, 262)], fill=255, width=34, joint="curve")
    return Image.composite(Image.new("RGB", im.size, (16, 12, 18)), im, body.filter(ImageFilter.GaussianBlur(2)))


ALL = [moon, harbour, copper, windows, glass, full_moon, violet, marigold, tide, plain_red, arcade, winter, away, ember]
for index, draw in enumerate(ALL):
    cover = grain(draw().convert("RGB"))
    cover.save(OUT / f"cover{index}.jpg", quality=90)
    person(cover).save(OUT / f"wide{index}.jpg", quality=88)
    if index in (4, 10):
        # Like YouTube's hqdefault: 4:3 with black bars above and below.
        still = Image.new("RGB", (640, 480)); wide = cover.resize((640, 640)).crop((0, 140, 640, 500)); still.paste(wide, (0, 60))
    elif index in (2, 5, 7, 8):
        still = cover.resize((1280, 1280)).crop((0, 280, 1280, 1000))
    else:
        # Like an uploaded single: the cover in the middle, blurred sides.
        still = cover.resize((1280, 1280)).crop((0, 280, 1280, 1000)).filter(ImageFilter.GaussianBlur(40)); still.paste(cover, (280, 0))
    still.save(OUT / f"art{index}.jpg", quality=90)
