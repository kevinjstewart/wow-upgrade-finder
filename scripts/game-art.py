#!/usr/bin/env python3
"""Draw the Flappy Gryphon textures and sounds. Needs Pillow and ffmpeg.

Run from anywhere: scripts/game-art.py. Output goes to UpgradeFinder/Flight*.
Scenery is drawn in greys and white so Game.lua can tint it for the time of day.
"""
import math
import random
import struct
import subprocess
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "UpgradeFinder"
SS = 8  # supersampling
INK = (43, 27, 22)


def smooth(points, closed=True, steps=10):
    """Catmull-Rom curve through the points."""
    n, out = len(points), []
    for i in range(n if closed else n - 1):
        if closed:
            p = [points[(i + k) % n] for k in (-1, 0, 1, 2)]
        else:
            p = [points[max(0, min(n - 1, i + k))] for k in (-1, 0, 1, 2)]
        for s in range(steps):
            t = s / steps
            out.append(tuple(
                .5 * (2 * p[1][a] + (p[2][a] - p[0][a]) * t
                      + (2 * p[0][a] - 5 * p[1][a] + 4 * p[2][a] - p[3][a]) * t * t
                      + (3 * p[1][a] - p[0][a] - 3 * p[2][a] + p[3][a]) * t ** 3)
                for a in (0, 1)))
    if not closed:
        out.append(points[-1])
    return out


class Cell:
    """A supersampled canvas in 128-unit coordinates; every part gets an ink outline."""

    def __init__(self, size=128):
        self.size = size
        self.img = Image.new("RGBA", (size * SS, size * SS))

    def mask(self):
        m = Image.new("L", self.img.size)
        return m, ImageDraw.Draw(m)

    def paint(self, mask, color, outline=2.2, shade=None, clip=None):
        if outline:
            grown = mask.filter(ImageFilter.GaussianBlur(outline * SS / 2)).point(
                lambda v: 255 if v > 14 else 0)
            self.img.paste(INK + (255,), (0, 0), grown)
        self.img.paste(color + (255,), (0, 0), mask)
        if shade:
            # Darker underside: the part minus itself shifted up.
            tone, amount = shade
            moved = ImageChops.offset(mask, 0, int(-amount * SS))
            self.img.paste(tone + (255,), (0, 0), ImageChops.subtract(mask, moved))

    def poly(self, points, color, curve=True, **kw):
        m, d = self.mask()
        pts = smooth(points) if curve else points
        d.polygon([(x * SS, y * SS) for x, y in pts], fill=255)
        self.paint(m, color, **kw)

    def line(self, points, width, color, **kw):
        m, d = self.mask()
        pts = smooth(points, closed=False, steps=40)
        for i, (x, y) in enumerate(pts):
            w = width if not isinstance(width, tuple) else (
                width[0] + (width[1] - width[0]) * i / (len(pts) - 1))
            r = w / 2
            d.ellipse([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], fill=255)
        self.paint(m, color, **kw)

    def dot(self, x, y, r, color, **kw):
        m, d = self.mask()
        d.ellipse([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], fill=255)
        self.paint(m, color, **kw)

    def done(self):
        # Premultiplied resize keeps dark fringes away; then bleed color outward.
        small = self.img.convert("RGBa").resize((self.size, self.size), Image.LANCZOS)
        return bleed(small.convert("RGBA"))


def bleed(img, base=INK):
    """Give invisible pixels the ink color so filtering never shows a halo."""
    under = Image.new("RGBA", img.size, base + (0,))
    solid = Image.composite(img, under, img.getchannel("A").point(lambda v: 255 if v else 0))
    solid.putalpha(img.getchannel("A"))
    return solid


def wing(cell, lift, far=False):
    """lift 1 is fully raised, negative is below the body."""
    rx, ry = (64, 57) if not far else (70, 55)
    dark, mid, light = ((104, 63, 38), (139, 88, 50), (181, 125, 72))
    if far:
        dark, mid, light = ((78, 48, 33), (99, 62, 40), (118, 77, 48))
    reach = .78 + .22 * abs(lift)

    def at(x, y):
        # Local space: x runs back from the shoulder, y runs up the raised wing.
        lean = 9 * (1 - abs(lift))
        return rx - x * (1.18 - .18 * abs(lift)) - lean, ry - y * lift * reach

    feathers = [((31, 49), 7.5), ((40, 42), 8), ((44, 33), 8), ((43, 23), 8), ((38, 13), 8)]
    for (tx, ty), w in reversed(feathers):
        base = (4 + tx * .12, ty * .42)
        cell.line([at(*base), at(tx * .62, ty * .82), at(tx, ty)], (w + 3, w * .62), dark, outline=2)
    for tx, ty, w in ((24, 39, 8), (29, 30, 8), (29, 20, 8), (25, 11, 8)):
        cell.line([at(3, ty * .4), at(tx * .6, ty * .85), at(tx, ty)], (w + 2, w * .7), mid, outline=1.6)
    cell.line([at(-3, 0), at(-1, 17), at(6, 33), at(19, 46)], (15, 7), light, outline=1.8)


def gryphon(lift, hurt=False):
    c = Cell()
    tan, tan_dark = (201, 145, 78), (160, 105, 56)
    cream, cream_dark = (250, 242, 222), (214, 192, 160)
    gold, gold_dark = (247, 178, 44), (208, 130, 30)
    wing(c, lift * .92, far=True)
    # Tail with its tuft.
    c.line([(36, 72), (24, 76), (15, 70), (12, 61)], 4.6, tan)
    c.poly([(13, 64), (6, 58), (7, 47), (13, 51), (18, 56)], (110, 66, 40))
    # Far legs, body, near legs.
    c.line([(46, 78), (38, 87), (28, 89)], (10, 5), tan_dark)
    c.line([(76, 80), (80, 90), (73, 95)], (7, 4), gold_dark)
    c.poly([(34, 70), (42, 60), (60, 56), (78, 55), (88, 63), (84, 78), (68, 86), (46, 84), (36, 79)],
           tan, shade=(tan_dark, 5))
    c.line([(47, 77), (45, 87), (34, 93)], (14, 6), tan, shade=(tan_dark, 2))
    c.line([(80, 80), (87, 89), (81, 96)], (8, 4.6), gold)
    for toe in ((76, 99), (83, 100)):
        c.line([(81, 95), toe], 3, gold, outline=1.3)
    # Feathered neck and chest.
    c.poly([(72, 60), (76, 48), (85, 40), (100, 44), (98, 58), (95, 72), (88, 84), (83, 78),
            (77, 80), (76, 72), (70, 72)], cream, shade=(cream_dark, 5))
    # Ear tufts and head.
    c.poly([(84, 42), (73, 29), (89, 33)], cream_dark, curve=False)
    c.poly([(90, 38), (82, 22), (98, 33)], cream, curve=False)
    c.poly([(82, 46), (84, 36), (94, 31), (105, 35), (109, 44), (104, 54), (92, 57), (84, 53)],
           cream, shade=(cream_dark, 4))
    # Hooked beak.
    if hurt:
        c.poly([(102, 53), (112, 55), (114, 61), (105, 60)], gold_dark)
    c.poly([(104, 38), (113, 39), (120, 46), (119, 57), (114, 51), (104, 52)], gold, shade=(gold_dark, 3))
    if hurt:
        for a, b in (((94, 39), (101, 46)), ((101, 39), (94, 46))):
            c.line([a, b], 2.6, INK, outline=0)
    else:
        c.dot(98, 43, 4.4, INK, outline=0)
        c.dot(99.5, 41.4, 1.6, (255, 255, 255), outline=0)
        c.line([(91, 36.5), (98, 37), (103, 39.5)], 2.4, INK, outline=0)
    # Blue saddle cloth, so the wing sits on something.
    c.poly([(53, 57), (72, 55), (74, 70), (64, 74), (54, 70)], (52, 97, 176), shade=((233, 184, 66), 3))
    wing(c, lift)
    return c.done()


def coin():
    c = Cell(64)
    c.dot(32, 32, 26, (196, 196, 196), outline=3.4)
    c.dot(32, 30.5, 23, (246, 246, 246), outline=0)
    c.dot(32, 32, 18.5, (214, 214, 214), outline=0)
    star = [(32 + r * math.sin(i * math.pi / 5), 32 - r * math.cos(i * math.pi / 5))
            for i in range(10) for r in [13.5 if i % 2 == 0 else 5.8]]
    c.poly(star, (255, 255, 255), curve=False, outline=1.4)
    return c.done()


def feather():
    c = Cell(64)
    c.poly([(10, 50), (16, 34), (34, 18), (54, 10), (50, 28), (36, 44), (20, 52)], (244, 232, 206),
           shade=((206, 178, 138), 5), outline=3)
    c.line([(6, 56), (24, 38), (46, 17)], 2.4, (150, 108, 70), outline=0)
    return c.done()


def glow():
    """A soft disc for the sun, the moon and puffs."""
    n = 128
    img = Image.new("RGBA", (n, n), (255, 255, 255, 0))
    px = img.load()
    for y in range(n):
        for x in range(n):
            r = math.hypot(x - 63.5, y - 63.5) / 63.5
            disc = max(0, min(1, (.46 - r) * 32))
            halo = max(0, 1 - r) ** 2 * .55
            px[x, y] = (255, 255, 255, int(255 * max(disc, halo)))
    return img


def cloud(seed, w=256, h=96):
    rng = random.Random(seed)
    big = Image.new("L", (w * 4, h * 4))
    d = ImageDraw.Draw(big)
    base = h * .86
    for i in range(9):
        t = (i + .5) / 9
        r = (h * .14 + h * .2 * math.sin(math.pi * t)) * rng.uniform(.85, 1.2)
        x = w * (.12 + .76 * t)
        y = base - r * rng.uniform(.75, 1.15)
        d.ellipse([(x - r) * 4, (y - r) * 4, (x + r) * 4, (y + r) * 4], fill=255)
    d.rounded_rectangle([w * .1 * 4, (base - h * .2) * 4, w * .9 * 4, base * 4], h * .4, fill=255)
    alpha = big.resize((w, h), Image.LANCZOS)
    img = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    px, a = img.load(), alpha.load()
    for y in range(h):
        v = int(255 - 50 * max(0, (y / h - .35) / .5))
        for x in range(w):
            px[x, y] = (min(v, 255), min(v + 3, 255), 255, a[x, y])
    return img


def ridge(w, seed, base, waves):
    """Rolling skyline heights that repeat every w pixels."""
    rng = random.Random(seed)
    parts = [(k, a, rng.uniform(0, math.tau)) for k, a in waves]
    return [base + sum(a * math.sin(k * math.tau * x / w + p) for k, a, p in parts) for x in range(w)]


def scenery():
    """Two horizontally repeating strips: far peaks on top, near forest below."""
    w, h, k = 1024, 128, 3
    sheet = Image.new("RGBA", (w, h * 2))
    # Overlapping peaks, tallest at the back, each with a lit and a shaded side.
    img = Image.new("RGBA", (w * k, h * k))
    d = ImageDraw.Draw(img)
    rng = random.Random(21)
    peaks = [((i + rng.uniform(-.3, .3)) * w / 15, rng.uniform(50, 112) if i % 2 else rng.uniform(38, 70))
             for i in range(15)]
    for x, tall in sorted(peaks, key=lambda peak: -peak[1]):
        half, y = tall * rng.uniform(1.0, 1.25), h - tall
        # The crest wanders down from the summit and splits light from shade.
        crest = [(x, y)] + [(x + rng.uniform(-.1, .22) * tall * t, y + tall * t) for t in (.2, .42, .68, 1)]
        left = [(x - half * t + rng.uniform(-3, 3) * (t < 1), y + tall * t) for t in (1, .75, .5, .25)]
        right = [(x + half * t + rng.uniform(-3, 3) * (t < 1), y + tall * t) for t in (.25, .5, .75, 1)]
        snow = tall * .3
        teeth = [(x + half * .3 * (1 - i / 3), y + snow * (1.35 if i % 2 else .85)) for i in range(1, 6)]
        for ox in (-w, 0, w):
            def pts(line):
                return [((px + ox) * k, py * k) for px, py in line]
            d.polygon(pts(left + crest), fill=(208, 208, 208, 255))
            d.polygon(pts(crest[::-1] + right), fill=(168, 168, 168, 255))
            if tall > 62:
                d.polygon(pts([(x, y), (x + half * .3, y + snow)] + teeth[:3] + [crest[1]]), fill=(226, 226, 226, 255))
                d.polygon(pts([(x, y), crest[1]] + teeth[2:] + [(x - half * .3, y + snow)]), fill=(255, 255, 255, 255))
    sheet.paste(img.resize((w, h), Image.LANCZOS), (0, 0))

    # Rolling hills with pines. Trees near an edge are drawn twice to wrap.
    hill = ridge(w * k, 5, 78, ((2, 9), (5, 6), (9, 3)))
    img = Image.new("RGBA", (w * k, h * k))
    d = ImageDraw.Draw(img)
    rng = random.Random(8)
    for row, (tone, drop) in enumerate(((150, 0), (190, 16))):
        trees = sorted((rng.randrange(w * k), rng.uniform(16, 34)) for _ in range(74))
        for x, size in trees:
            y = hill[x] + drop + 3
            shade = tone + rng.randint(-12, 12)
            for ox in (-w * k, 0, w * k):
                for tier in range(3):
                    ty = y - size * (.95 - tier * .27)
                    half = size * (.15 + tier * .07)
                    d.polygon([((x + ox), ty * k), ((x + ox) - half * k, (ty + size * .42) * k),
                               ((x + ox) + half * k, (ty + size * .42) * k)],
                              fill=(shade - tier * 6,) * 3 + (255,))
        for x in range(w * k):
            d.line([(x, (hill[x] + drop) * k), (x, h * k)], fill=(tone + 14,) * 3 + (255,))
    sheet.paste(img.resize((w, h), Image.LANCZOS), (0, h))
    return bleed(sheet, (190, 190, 190))


def stone(img, box, rows, cols, seed, light=1.0):
    """Paint wrapped courses of rounded blocks across the box."""
    rng = random.Random(seed)
    x0, y0, x1, y1 = box
    d = ImageDraw.Draw(img)
    d.rectangle(box, fill=(66, 58, 58, 255))
    rh = (y1 - y0) / rows
    for r in range(rows):
        cw = (x1 - x0) / cols
        shift = cw / 2 if r % 2 else 0
        for c in range(-1, cols + 1):
            a, b = x0 + c * cw + shift, x0 + (c + 1) * cw + shift
            a, b = max(a, x0), min(b, x1)
            if b - a < 2:
                continue
            tone = rng.uniform(.88, 1.08)
            mid = ((a + b) / 2 - x0) / (x1 - x0)
            # Round the tower: bright left of center, dark at both edges.
            tone *= light * (1.12 - 1.25 * abs(mid - .36) ** 1.5)
            fill = tuple(int(min(255, v * tone)) for v in (176, 160, 142))
            hi = tuple(min(255, int(v * 1.16)) for v in fill)
            lo = tuple(int(v * .8) for v in fill)
            g = SS * .5
            top, bottom = y0 + r * rh + g, y0 + (r + 1) * rh - g
            d.rounded_rectangle([a + g, top, b - g, bottom], SS * 1.6, fill=lo)
            d.rounded_rectangle([a + g, top, b - g, bottom - SS * 1.4], SS * 1.6, fill=hi)
            d.rounded_rectangle([a + g + SS * .9, top + SS * 1.2, b - g, bottom - SS * 1.4], SS * 1.4, fill=fill)


def tower():
    """64x128, repeats vertically."""
    img = Image.new("RGBA", (64 * SS, 128 * SS), INK + (255,))
    stone(img, (2 * SS, 0, 62 * SS, 128 * SS), 8, 3, 3)
    return img.resize((64, 128), Image.LANCZOS)


def cap():
    """A battlement ledge, 128x64, with a gold band that faces the gap."""
    img = Image.new("RGBA", (128 * SS, 64 * SS))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([2 * SS, 4 * SS, 126 * SS, 62 * SS], 5 * SS, fill=INK + (255,))
    stone(img, (6 * SS, 26 * SS, 122 * SS, 58 * SS), 1, 4, 9, 1.12)
    for y, color in ((8, (255, 222, 122)), (12, (231, 172, 58)), (20, (168, 110, 36))):
        d.rectangle([6 * SS, y * SS, 122 * SS, 24 * SS], fill=color + (255,))
    for x in range(16, 122, 16):
        d.ellipse([(x - 2.4) * SS, 13.4 * SS, (x + 2.4) * SS, 18.2 * SS], fill=(122, 76, 30, 255))
    return bleed(img.resize((128, 64), Image.LANCZOS))


def ground():
    """256x64, repeats horizontally: grass on top of packed earth."""
    w, h, k = 256, 64, 4
    rng = random.Random(4)
    img = Image.new("RGBA", (w * k, h * k))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 12 * k, w * k, h * k], fill=(133, 92, 58, 255))
    d.rectangle([0, 36 * k, w * k, h * k], fill=(108, 73, 48, 255))
    for _ in range(46):
        x, y, r = rng.uniform(0, w), rng.uniform(24, 60), rng.uniform(1.5, 4)
        tone = rng.choice(((158, 114, 74), (90, 60, 40), (150, 138, 122)))
        for ox in (-w, 0, w):
            d.ellipse([(x + ox - r * 1.5) * k, (y - r) * k, (x + ox + r * 1.5) * k, (y + r) * k], fill=tone + (255,))
    for color, top, depth in (((58, 92, 40), 9, 12), ((96, 148, 58), 6, 9), ((142, 190, 78), 5, 3)):
        d.rectangle([0, (top + 2) * k, w * k, (top + depth) * k], fill=color + (255,))
        for i in range(64):
            x = i * 4 + rng.uniform(-1, 1)
            up, down = rng.uniform(1, 5), rng.uniform(1, 5)
            for ox in (-w, 0, w):
                d.polygon([((x + ox - 2.4) * k, (top + 3) * k), ((x + ox + 1) * k, (top + 2 - up) * k),
                           ((x + ox + 2.4) * k, (top + 3) * k)], fill=color + (255,))
                d.polygon([((x + ox - 2.6) * k, (top + depth - 1) * k), ((x + ox) * k, (top + depth + down) * k),
                           ((x + ox + 2.6) * k, (top + depth - 1) * k)], fill=color + (255,))
    return bleed(img.resize((w, h), Image.LANCZOS), (58, 92, 40))


def save(img, name):
    img.convert("RGBA").save(OUT / f"{name}.tga", compression=None)


def sound(name, seconds, sample, volume):
    rate = 44100
    data = [sample(i / rate) for i in range(int(seconds * rate))]
    peak = max(abs(v) for v in data)
    fade = int(.004 * rate)
    pcm = b"".join(struct.pack("<h", int(32767 * volume * v / peak * min(1, i / fade, (len(data) - i) / fade)))
                   for i, v in enumerate(data))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(rate), "-ac", "1", "-i", "-",
                    "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
                    "-c:a", "libvorbis", "-q:a", "4", str(OUT / f"{name}.ogg")], input=pcm, check=True)


def noise(seed, cutoff):
    """One-pole low-passed noise; cutoff is a function of time."""
    rng, state = random.Random(seed), [0.0, 0.0]

    def sample(t):
        a = 1 - math.exp(-math.tau * cutoff(t) / 44100)
        state[0] += a * (rng.uniform(-1, 1) - state[0])
        state[1] += a * (state[0] - state[1])
        return state[1]
    return sample


def bell(t, start, pitch, decay):
    if t < start:
        return 0
    t -= start
    return math.exp(-t * decay) * (math.sin(math.tau * pitch * t) + .3 * math.sin(math.tau * pitch * 2.76 * t) * math.exp(-t * 20))


def sounds():
    whoosh = noise(1, lambda t: 350 + 1500 * math.exp(-((t - .05) / .045) ** 2))
    sound("FlightFlap", .2, lambda t: whoosh(t) * math.exp(-((t - .055) / .045) ** 2), .30)
    sound("FlightGate", .3, lambda t: bell(t, 0, 880, 16), .16)
    sound("FlightCoin", .5, lambda t: bell(t, 0, 1319, 22) + bell(t, .07, 1976, 11), .20)
    thud = noise(2, lambda t: 900 * math.exp(-t * 12) + 120)
    sound("FlightCrash", .45, lambda t: thud(t) * 9 * math.exp(-t * 14)
          + math.sin(math.tau * (60 * t + 5 * (1 - math.exp(-t * 18)))) * math.exp(-t * 11), .45)


def main():
    sprites = Image.new("RGBA", (512, 256), INK + (0,))
    for i, lift in enumerate((1.0, .6, .15, -.35, -.68, -.15)):
        sprites.paste(gryphon(lift), (i % 4 * 128, i // 4 * 128))
    sprites.paste(gryphon(.85, hurt=True), (256, 128))
    sprites.paste(coin(), (384, 128))
    sprites.paste(feather(), (448, 128))
    save(sprites, "FlightSprites")
    save(scenery(), "FlightScenery")
    save(tower(), "FlightTower")
    save(ground(), "FlightGround")
    parts = Image.new("RGBA", (512, 256), (255, 255, 255, 0))
    parts.paste(cloud(2), (0, 0))
    parts.paste(cloud(7), (256, 0))
    parts.paste(glow(), (0, 112))
    parts.paste(cap(), (128, 112))
    save(parts, "FlightParts")
    sounds()


if __name__ == "__main__":
    main()
