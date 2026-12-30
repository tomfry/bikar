#!/usr/bin/env python3
"""Draws Content/Base/textures/crowd-prints.png: what the crowd's people have on, over their clothes' own colours: the folds
and hems of a top, 80s prints on some, and a pair of jeans' seams, pockets and fades. All drawn here, nothing taken from
anywhere else. Plain Python, nothing to install:

    python3 -I Tools/textures/make_crowd_prints.py [out.png]

512 x 512 px in sixteen squares of 128. CrowdRig lays one on each person's top and one on their trousers, straight from the
front (and the back), and says which: 0 a plain top, 1 to 8 the prints, 9 to 11 the trousers (jeans, faded jeans, plain
ones). In a square, u is 48 cm across the body and v runs down from the shoulders to the hips (a top), or from the
waist to the ankles.

A pixel says what one of faces.png's does (make_faces.py): its colour multiplies the cloth's own, and where its alpha is
under 1 it's a colour of its own, `2 * (1 - alpha)` of it.
"""
import math
import os
import random
import struct
import sys
import zlib

SIZE, CELL = 512, 128
PINK, CYAN, YELLOW, VIOLET, ORANGE, CREAM, INK = ((1.0, .03, .26), (.02, .72, 1.0), (1.0, .72, .05), (.24, .09, .95), (1.0, .22, .03), (.92, .86, .72), (.03, .02, .08))
SS = 3


def bell(d, wide):
    return math.exp(-(d / wide) ** 2)


def fold(u, v, a, b, wide, deep):
    """A crease from `a` to `b`: dark, with a light edge above it, dying away at its ends."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    long = math.hypot(dx, dy)
    t = ((u - a[0]) * dx + (v - a[1]) * dy) / long ** 2
    if not -.1 < t < 1.1:
        return 0.0
    off = ((u - a[0]) * dy - (v - a[1]) * dx) / long * (1 if dx > 0 else -1)
    return deep * max(math.sin(math.pi * min(max((t + .1) / 1.2, 0), 1)), 0) * (.95 * bell(off + 1.9 * wide, wide) - bell(off + .3 * wide, wide * 1.1))


TOP = [((.16, .22), (.42, .40), .022, .55), ((.12, .34), (.36, .60), .024, .5), ((.10, .74), (.44, .82), .022, .6), ((.14, .60), (.40, .70), .020, .4),
       ((.20, .90), (.52, .88), .018, .45), ((.34, .06), (.50, .20), .018, .3)]


def top(u, v):
    k = 1.0
    for a, b, wide, deep in TOP:
        k += fold(u, v, a, b, wide, deep) + fold(1 - u, v + .02, a, b, wide, deep * .85)
    k *= 1 - .34 * bell(abs(u - .5) - .40, .12) * bell(v - .3, .28)      # under the arms
    k *= 1 - .50 * bell(v - .965, .016) - .25 * bell(v - .915, .011)      # the hem's stitching
    neck = math.hypot((u - .5) / .150, (v + .02) / .125)
    return min(.84 * k * (1 - .50 * bell(neck - 1, .17)), 1.12)


def sun(u, v, cu=.5, cv=.40, r=.21):
    """A striped setting sun: where in it (0 its top, 1 its foot), or None."""
    if math.hypot(u - cu, v - cv) > r:
        return None
    t = (v - cv + r) / (2 * r)
    return None if t > .45 and (t - .45) * 9 % 1 < .22 + .5 * (t - .45) else t


def blend(a, b, t):
    return tuple(x + (y - x) * min(max(t, 0), 1) for x, y in zip(a, b))


def p_sun(u, v):
    t = sun(u, v)
    return None if t is None else blend(YELLOW, PINK, t * 1.2)


def p_palm(u, v):
    x, y = u - .5, v - .40
    trunk = abs(x - .05 * (y / .2) ** 2 + .01) < .012 and -.10 < y < .19
    leaf = False
    for a in (-2.8, -2.25, -1.55, -.9, -.35):
        dx, dy = x, y + .10
        r = math.hypot(dx, dy)
        if r < .15:
            way = a + r * 4.2 * (1 if a > -1.57 else -1)
            leaf |= abs((math.atan2(dy, dx) - way + math.pi) % (2 * math.pi) - math.pi) * r < .017 * (1 - r / .16) + .003
    if trunk or leaf:
        return INK
    r = math.hypot(x, y)
    return blend(CYAN, VIOLET, (y + .2) / .4) if r < .20 else CREAM if r < .215 else None


def p_bolt(u, v):
    x, y = (u - .5) / .2, (v - .42) / .26
    def bolt(x, y):
        return (-1 < y < .12 and abs(x - (.25 - .35 * (y + 1))) < .30) or (-.12 < y < 1 and abs(x - (.30 - .55 * y)) < .30 * (1 - y))
    return YELLOW if bolt(x, y) else INK if bolt(x - .14, y - .08) else None


def p_chevrons(u, v):
    y = v - .30 - .45 * abs(u - .5)
    for k, c in enumerate((PINK, ORANGE, YELLOW)):
        if .075 * k < y < .075 * k + .058:
            return c


def p_blocks(u, v):
    return VIOLET if v < .30 + .12 * (u - .5) else PINK if v < .47 + .12 * (u - .5) else CREAM if v < .50 + .12 * (u - .5) else None


def p_shapes(u, v):
    """Scattered shapes: triangles, dots and squiggles."""
    x, y = u * 6, v * 6
    i, j = int(x), int(y)
    r = random.Random(i * 31 + j * 7)
    a, b, kind, c = x - i - .5, y - j - .5, r.randrange(4), r.choice((PINK, CYAN, YELLOW, INK))
    if kind == 0 and abs(a) < .28 * (b + .35) / .6 and abs(b) < .3 or kind == 1 and math.hypot(a, b) < .22 or \
            kind == 2 and abs(b - .13 * math.sin(a * 16)) < .075 and abs(a) < .42:
        return c


def p_grid(u, v):
    """A sun over a grid running off to it."""
    t = sun(u, v, .5, .33, .15)
    if t is not None:
        return blend(ORANGE, PINK, t * 1.3)
    if .46 < v < .72 and abs(u - .5) < .30:
        d = (v - .455) / .265
        return CYAN if abs((u - .5) / (.12 + d) * 7 % 1 - .5) > .41 or abs(1 / (d + .22) * 2.2 % 1 - .5) > .36 else INK


def p_check(u, v):
    if .30 < v < .54:
        return INK if (int(u * 14) + int((v - .30) / .06)) % 2 else CREAM
    return PINK if .265 < v < .30 or .54 < v < .575 else None


def jeans(u, v, fade):
    x = abs(u - .5) * 2                                                   # 0 the middle, about .72 the outside
    leg = .36 + .02 * v                                                   # a leg's middle
    k = 1 + fade * bell(x - leg, .13) * (bell(v - .28, .20) + .55 * bell(v - .62, .14))
    k *= 1 - .52 * bell(x - .66, .034) - .40 * bell(x - .07, .05) * (v > .16)  # the seams, out and in
    k *= 1 - .60 * bell(v - .060, .010) - .4 * bell(v - .012, .010)       # the waistband
    pocket = math.hypot((x - .74) / .36, (v - .03) / .17)
    k *= 1 - .62 * bell(pocket - 1, .085) * (x < .72) * (v > .05)
    k *= 1 - .45 * bell(x, .035) * (.05 < v < .19)                         # the fly
    for at, wide, deep in ((.50, .010, .34), (.535, .011, .30), (.57, .010, .22), (.88, .010, .30), (.915, .010, .34), (.20, .010, .26), (.165, .010, .22)):
        lean = .05 * (x - leg) * (1 if at < .4 else -1)
        k *= 1 - 1.7 * deep * bell(v - at - lean, wide * 1.25) * bell(x - leg, .20) + .9 * deep * bell(v - at - lean + .022, wide) * bell(x - leg, .20)
    return .74 * k * (1 - .28 * bell(v - .985, .010))                     # (a tone down, so the fades can be lighter)


def cell(n, u, v):
    """(multiplier, own colour or None)"""
    if n <= 8:
        art = (None, p_sun, p_palm, p_bolt, p_chevrons, p_blocks, p_shapes, p_grid, p_check)[n]
        return top(u, v), art(u, v) if art else None
    if n <= 11:
        k = jeans(u, v, (.40, .85, .12)[n - 9])
        return k, None
    return 1.0, None


def srgb(x):
    x = min(max(x, 0.0), 1.0)
    return 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "Content", "Base", "textures", "crowd-prints.png")
    rows = []
    for y in range(SIZE):
        row = bytearray(b"\0")
        for x in range(SIZE):
            n = y // CELL * 4 + x // CELL
            shade, own, tint = 0.0, 0, [0.0, 0.0, 0.0]
            for a in range(SS):
                for b in range(SS):
                    k, c = cell(n, (x % CELL + (a + .5) / SS) / CELL, (y % CELL + (b + .5) / SS) / CELL)
                    shade += k
                    if c:
                        own += 1
                        for j in range(3):
                            tint[j] += c[j] * min(k, 1.05)
            shade, share = min(shade / SS ** 2, 1.0), own / SS ** 2
            colour = [shade * (1 - share) + (t / own if own else 0) * share for t in tint]
            row += bytes([round(srgb(c) * 255) for c in colour] + [round((1 - .47 * share) * 255)])
        rows.append(bytes(row))

    def chunk(kind, body):
        c = kind + body
        return struct.pack(">I", len(body)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)
    with open(out, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b""))
    print("wrote", out)


if __name__ == "__main__":
    main()
