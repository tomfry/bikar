#!/usr/bin/env python3
"""Paints Porto Velora's wall advert, a sign-writer's from the eighties gone chalky in the sun:
Content/Maps/velora/textures/mural-fizzwheel.png. The brand is Bikar's own invention.

    python3 Tools/textures/make_velora_mural.py [Content/Maps/velora/textures]     (needs Pillow)
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

N, UP = 512, 4
CREAM, PINK, ORANGE, TEAL, NAVY, PLASTER = (243, 228, 196), (222, 74, 118), (240, 142, 62), (38, 138, 146), (36, 40, 84), (196, 186, 160)

# Letters as strokes in a box a unit wide and high (y down), drawn with a round brush.
LETTERS = {
    "F": [[(0, 1), (0, 0), (0.8, 0)], [(0, .5), (.65, .5)]], "I": [[(0, 0), (0, 1)]],
    "Z": [[(0, 0), (.85, 0), (0, 1), (.85, 1)]], "W": [[(0, 0), (.32, 1), (.65, .25), (.98, 1), (1.3, 0)]],
    "H": [[(0, 0), (0, 1)], [(.8, 0), (.8, 1)], [(0, .5), (.8, .5)]], "E": [[(.75, 0), (0, 0), (0, 1), (.75, 1)], [(0, .5), (.65, .5)]],
    "L": [[(0, 0), (0, 1), (.7, 1)]], "A": [[(0, 1), (.42, 0), (.84, 1)], [(.17, .62), (.67, .62)]],
    "C": [[(.42 + .42 * math.cos(a), .5 + .5 * math.sin(a)) for a in [math.radians(d) for d in range(-48, -313, -12)]]],
    "O": [[(.42 + .42 * math.cos(a), .5 + .5 * math.sin(a)) for a in [math.radians(d) for d in range(0, 373, 12)]]],
}
WIDE = {"I": 0, "W": 1.3, "Z": .85, "H": .8, "E": .75, "L": .7, "F": .8, "A": .84, "C": .8, "O": .84}


def write(d, text, x, y, wide, high, brush, colour, slant=0.0):
    """`text` from x, `wide` pixels across in all, its top at y."""
    units = sum(WIDE[c] for c in text)
    gap = brush * 1.55
    k = (wide - gap * (len(text) - 1)) / units
    for c in text:
        for stroke in LETTERS[c]:
            pts = [(x + px * k + slant * (1 - py) * high, y + py * high) for px, py in stroke]
            d.line(pts, fill=colour, width=int(brush), joint="curve")
            for px, py in pts:
                d.ellipse([px - brush / 2, py - brush / 2, px + brush / 2, py + brush / 2], fill=colour)
        x += WIDE[c] * k + gap


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "Content/Maps/velora/textures"
    random.seed(1984)
    # Painted twice as tall as it's wide, as it stands on the wall, then pressed into a square.
    W, H = N * UP, N * UP * 2
    p = Image.new("RGB", (W, H), CREAM)
    d = ImageDraw.Draw(p)
    m = W * .05
    d.rectangle([m, m, W - m, H - m], outline=NAVY, width=int(W * .02))
    # A sun over the sea, cut into bands.
    cx, cy, r = W * .5, W * .56, W * .36
    for i in range(1600):
        y = cy - r + 2 * r * i / 1600
        if y > cy + r * .62:
            break
        t = i / 1200
        w = math.sqrt(max(r * r - (y - cy) ** 2, 0))
        if y > cy - r * .1 and ((y - cy) / r * 5.5) % 1 < .3:
            continue
        d.rectangle([cx - w, y, cx + w, y + 2 * r / 1600 + 1], fill=tuple(int(a + (b - a) * min(t, 1)) for a, b in zip(ORANGE, PINK)))
    # The fizz going up, and three stripes under it.
    for k, c in enumerate((TEAL, ORANGE, PINK)):
        y = W * (.83 + k * .045)
        d.rectangle([m * 1.8, y, W - m * 1.8, y + W * .028], fill=c)
    for x, y, q in [(.17, .30, .042), (.25, .18, .026), (.14, .46, .026), (.83, .26, .038), (.87, .42, .026), (.77, .15, .020)]:
        d.ellipse([W * (x - q), W * (y - q), W * (x + q), W * (y + q)], outline=TEAL, width=int(W * .014))
    write(d, "FIZZ", W * .15 + 14, W * 1.06 + 14, W * .66, W * .25, W * .062, PINK, .10)
    write(d, "FIZZ", W * .15, W * 1.06, W * .66, W * .25, W * .062, NAVY, .10)
    write(d, "WHEEL", W * .13 + 14, W * 1.39 + 14, W * .72, W * .25, W * .058, PINK, .08)
    write(d, "WHEEL", W * .13, W * 1.39, W * .72, W * .25, W * .058, NAVY, .08)
    write(d, "COLA", W * .27, W * 1.71, W * .46, W * .14, W * .046, TEAL)
    p = p.resize((N, N), Image.LANCZOS)
    # Worn: the paint chalky and thin in soft patches, chipped to the plaster, most at its foot and its edges.
    def noise(cells, blur):
        g = Image.new("L", (cells, cells))
        g.putdata([random.randrange(256) for _ in range(cells * cells)])
        return g.resize((N, N), Image.BICUBIC).filter(ImageFilter.GaussianBlur(blur)).load()
    big, mid, fine = noise(9, 6), noise(48, 1.2), noise(170, .5)
    q = p.load()
    for y in range(N):
        for x in range(N):
            soft = big[x, y] / 255
            fade = .10 + .22 * soft
            q[x, y] = tuple(int(v + (232 - v) * fade - 14 * (mid[x, y] / 255 - .5)) for v in q[x, y])
            edge = min(x, y, N - 1 - x, N - 1 - y)
            worn = mid[x, y] * .5 + fine[x, y] * .5 + 62 * soft + 34 * max(0, 1 - edge / 14) + 22 * max(0, (y - 400) / 112)
            if worn > 241:
                q[x, y] = PLASTER
    p.save(os.path.join(out, "mural-fizzwheel.png"), optimize=True)


main()
