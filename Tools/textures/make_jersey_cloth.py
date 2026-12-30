#!/usr/bin/env python3
"""Draws Content/Base/textures/jersey-cloth.png: how the cloth of a cycling jersey takes the light, a grey picture laid
over every jersey's own colours (it multiplies them), whatever its design. Plain Python, nothing to install:

    python3 Tools/textures/make_jersey_cloth.py

It's a jersey as sewn, a little relief in millimetres (`body`, `sleeve`) lit from the collar, so a fold is a light side and a
dark side and never an outline. 512 px square, with a layout of its own that Tools/models/rider.py lays on the rider:

- the body in the rows down to 359: x once round it from the middle of the chest over the rider's left side (128), the back
  (256) and the right (384), y down it at 586 px a metre from 0.095 m above the shoulders, the hem about row 347;
- the sleeves below that, the left in the left half and the right in the other: x once round the arm from the elbow's side,
  y down it from the shoulder to the hem.

FLAT is cloth with nothing on it. RiderModel (`clothBody`) lights it back up by as much, so a jersey keeps its colours.
"""
import math
import os
import random
import struct
import zlib

N = 512
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Content", "Base", "textures", "jersey-cloth.png")
FLAT = 0.78
PX = 1.75                                                           # millimetres to a pixel, near enough both ways
BODY = 360                                                          # the sleeves start here
SLEEVE = 364, 146                                                   # their shoulder's row, and the rows to their hem


def ease(a, b, x):
    t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)


def bell(d, wide):
    return math.exp(-(d / wide) ** 2)


def stitched(d):
    """A sewn seam `d` pixels away: the cloth dips to it, and puckers up a little either side."""
    return -0.42 * bell(d, 0.9) + 0.16 * bell(abs(d) - 2.6, 1.5)


class Pull:
    """A soft fold along a bow from `a` by `b` to `c`, `wide` pixels across and `high` millimetres, dying away at both ends."""

    def __init__(self, a, b, c, wide, high):
        self.points = [tuple((1 - t) ** 2 * p + 2 * t * (1 - t) * q + t * t * r for p, q, r in zip(a, b, c)) for t in (k / 14 for k in range(15))]
        self.wide, self.high = wide, high
        xs, ys = [p[0] for p in self.points], [p[1] for p in self.points]
        self.box = min(xs) - 3 * wide, max(xs) + 3 * wide, min(ys) - 3 * wide, max(ys) + 3 * wide

    def at(self, x, y):
        if not (self.box[0] < x < self.box[1] and self.box[2] < y < self.box[3]):
            return 0.0
        best, along = 1e9, 0.0
        for k, ((ax, ay), (bx, by)) in enumerate(zip(self.points, self.points[1:])):
            dx, dy = bx - ax, by - ay
            t = min(max(((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy), 0), 1)
            d = (x - ax - t * dx) ** 2 + (y - ay - t * dy) ** 2
            if d < best:
                best, along = d, (k + t) / 14
        return self.high * math.sin(math.pi * min(max(along, 0.03), 0.97)) ** 0.8 * bell(math.sqrt(best), self.wide * (0.65 + 0.5 * along))


# The body's folds, by pixels from the middle of the back (the other side mirrors them, a little differently): where a rider
# bent over the bars pulls the cloth.
PULLS = [
    ((126, 138), (88, 150), (30, 206), 11.0, 6.4),                  # from the armpit in under the shoulder blade, to the spine
    ((128, 158), (96, 184), (52, 240), 11.0, 5.9),                  # and down towards the small of the back
    ((132, 180), (117, 210), (98, 262), 9.0, 4.5),                  # down the ribs
    ((92, 66), (98, 98), (118, 128), 10.0, 3.9),                    # over the shoulder into the sleeve
    ((130, 232), (84, 252), (14, 232), 9.5, 5.3),                   # slack at the waist, over the pockets
    ((136, 210), (100, 226), (58, 212), 8.0, 3.6),
    ((60, 296), (34, 306), (4, 300), 8.5, 3.4),                     # and across the full pockets
    ((110, 318), (76, 326), (44, 312), 8.0, 3.4),
    ((40, 96), (24, 128), (16, 172), 12.0, 2.8),                    # beside the spine
    ((138, 208), (176, 236), (226, 226), 9.0, 3.9),                 # gathered across the belly
    ((134, 252), (164, 250), (206, 268), 8.0, 4.2),
    ((146, 286), (192, 284), (236, 262), 9.5, 3.4),
    ((134, 150), (160, 168), (200, 160), 9.0, 3.9),                 # from the armpit across the chest
]
FACE = 105                                                          # the pockets' outer sides, from the middle of the back
PARTS = 34                                                          # and the seams between them


def opening(b):
    """The row of the pockets' top hem, `b` pixels round from the middle of the back: each dips a little between its seams, and
    the row falls away towards the sides."""
    middle, half = (0, PARTS) if abs(b) < PARTS else ((PARTS + FACE) / 2, (FACE - PARTS) / 2)
    return 262.5 + 5.0 * (abs(b) / FACE) ** 2 + 3.0 * max(1 - ((abs(b) - middle) / half) ** 2, 0)


def raglan(y):
    """How far round from the middle of the back (or of the chest) the sleeve's seam is, from the collar to the armpit."""
    t = min(max((y - 58) / 92, 0), 1)
    return 56 + 62 * t ** 0.75


def body(x, y, pulls):
    b = (x - 256 + N / 2) % N - N / 2                                # from the middle of the back
    a = abs(b)
    h = sum(p.at(b, y) for p in pulls)
    # The sleeves' seams, front and back, and the panels under the arms.
    if y < 150:
        slant = 0.72
        h += stitched((a - raglan(y)) * slant) + stitched((256 - a - raglan(y) * 0.92) * slant)
    else:
        lean = 7 * ease(150, 340, y)
        h += (stitched(a - 112 - lean) + stitched(a - 146 - lean * 0.6)) * ease(148, 158, y)
    # The full-length zip in its placket, and its puller at the collar.
    f = 256 - a
    h += 0.5 * bell(f, 3.0) - 0.5 * bell(f - 5.2, 1.0)
    # Three pockets in a row, full where they hang, flat at the seams between them.
    if a < FACE + 3:
        inside = 1 - ease(FACE - 5, FACE, a)
        below = y - opening(b)
        middle, half = (0, PARTS) if a < PARTS else ((PARTS + FACE) / 2, (FACE - PARTS) / 2)
        full = max(1 - ((a - middle) / half) ** 2, 0) ** 0.7
        if below > 0:
            hem = 1 - ease(6.0, 7.2, below)                          # the opening's own hem: doubled cloth with elastic in it
            h += inside * ease(0, 1.6, below) * (0.55 + 0.35 * hem + 2.3 * full * math.sin(math.pi * min(below / 84, 1)) ** 0.8)
            h += inside * -0.30 * bell(below - 7.4, 0.8)
            h += -0.42 * bell(a - PARTS, 1.1) * ease(1, 4, below) - 0.42 * bell(a - FACE, 1.1) * ease(1, 4, below)
    # The hem's gripper.
    h += -0.32 * bell(y - 337, 0.9) + 0.30 * ease(336, 339, y)
    return h


def sleeve(u, s, pulls):
    """`u` round the arm (0 to 1 from the elbow's side, 0.5 its front), `s` rows down it."""
    x = u * 256
    h = sum(p.at(x, s) for p in pulls)
    band = SLEEVE[1] - 22
    h += stitched((u - 0.25) * 256) * (1 - ease(band - 2, band, s))  # sewn up under the arm
    return h + -0.42 * bell(s - band, 0.9) + 0.40 * ease(band - 1, band + 2, s)


def hidden(x, y):
    """Shade no slope gives: under the pockets' lip, in the armpits."""
    b = abs((x - 256 + N / 2) % N - N / 2)
    if y >= BODY:
        return 0.09 * bell(y - SLEEVE[0], 18) + 0.10 * ease(100, 138, y - SLEEVE[0]) * (1 - ease(122, 124, y - SLEEVE[0]))
    above = opening(b) - y
    mouth = 0.17 * bell(above - 0.6, 1.5) * (1 - ease(FACE - 6, FACE - 1, b)) if above > -1 else 0
    # The back's own shape: darker down the spine, under the blades, in the small of the back and round its sides, where it turns
    # from the sky. Broad, so that it's there from as far off as you ride behind it.
    form = 0.10 * bell(b, 9) * ease(40, 110, y) * (1 - ease(250, 330, y)) + 0.09 * bell(b - 52, 30) * bell(y - 176, 26)
    form += 0.08 * bell(y - 246, 20) * bell(b, 80) + 0.16 * bell(b - 128, 34) * ease(90, 170, y) + 0.06 * ease(290, 350, y)
    return mouth + form + 0.10 * bell(b - 128, 18) * bell(y - 146, 20)


def draw():
    r = random.Random(29)

    def near(p):
        return tuple(c + r.uniform(-4, 4) for c in p)
    pulls = [Pull(*(tuple((side * p[0], p[1])) for p in map(near, points)), wide * r.uniform(0.9, 1.15), high * r.uniform(0.8, 1.15))
             for side in (-1, 1) for *points, wide, high in PULLS]
    arm = [Pull((60, 26), (112, 44), (164, 34), 9, 3.0), Pull((70, 58), (118, 80), (178, 66), 9, 3.2), Pull((84, 94), (128, 110), (180, 98), 8, 2.6),
           Pull((196, 22), (214, 56), (206, 98), 10, 2.2), Pull((20, 30), (34, 66), (24, 104), 10, 2.0)]
    height = []
    for y in range(-1, N + 1):
        row = []
        for x in range(-1, N + 1):
            if y < BODY:
                row.append(body((x + 0.5) % N, y + 0.5, pulls))
            else:
                u = (x + 0.5) % 256 / 256
                row.append(sleeve(u, min(max(y + 0.5 - SLEEVE[0], 0), SLEEVE[1]), arm))
        height.append(row)
    rows = []
    noise = random.Random(3)
    for y in range(N):
        row = bytearray()
        for x in range(N):
            i, j = y + 1, x + 1
            down = (height[i + 1][j] - height[i - 1][j]) / (2 * PX) if y not in (BODY - 1, BODY) else 0
            over = (height[i][j + 1] - height[i][j - 1]) / (2 * PX)
            # Lit from the collar and a little from each side, as the sky does; a slope facing away is darker than one facing it is light.
            tilt = -(down * 0.95 + over * (0.35 if x < 256 else -0.35))
            light = 0.62 * tilt if tilt < 0 else 0.42 * tilt
            knit = 0.012 * ((x + y) % 2) + 0.010 * noise.random()    # the knit, close to
            v = FLAT * (1 + min(max(light, -0.46), 0.26)) - hidden(x + 0.5, y + 0.5) - knit
            row.append(round(255 * min(max(v, 0), 1)))
        rows.append(bytes(row))
    return rows


def write_png(path, rows):
    def chunk(kind, body):
        c = kind + body
        return struct.pack(">I", len(body)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)
    data = zlib.compress(b"".join(b"\0" + r for r in rows), 9)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 0, 0, 0, 0)) + chunk(b"IDAT", data) + chunk(b"IEND", b""))


if __name__ == "__main__":
    write_png(os.environ.get("CLOTH_OUT", OUT), draw())
