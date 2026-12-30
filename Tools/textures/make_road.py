#!/usr/bin/env python3
"""Makes the road's own pictures (Base/theme.json's `shading.road`), 512 px, in Content/Base/textures:

- `road-tarmac.png` and `road-tarmac-n.png`: a crack-free piece of a photograph of worn tarmac (Poly Haven's asphalt_02,
  cropped to 560 px by `fetch_base_textures.sh`), its broad light and dark evened out and its edges crossed over, so
  copies of it lie side by side with no join and no blotch to count.
- `road-cracks.png`, drawn here: what age does to a road, a copy 5 m across, the road running up it. Red is open cracks
  (fine ones, few), green is the bitumen they've been sealed with, blue is where the
  surface has lost its stone.

Plain Python, nothing to install:

    python3 -I Tools/textures/make_road.py <cropped colour.png> <cropped normal.png> [Content/Base/textures]
    python3 -I Tools/textures/make_road.py --cracks [Content/Base/textures]
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_ground import blurred, byte, read, write  # noqa: E402

SIZE = 512
CROSS = 48                                      # pixels over which the photograph's edges cross
COPY = 5.0                                      # metres a copy of the cracks covers


def planes(path):
    rows = read(path)
    return [[[row[x * 3 + c] for x in range(len(row) // 3)] for row in rows] for c in range(3)]


def save(path, picture):
    """Three planes as one picture."""
    write(path, [bytes(byte(v) for px in zip(*rows) for v in px) for rows in zip(*picture)])


def crossed(p, mean):
    """`p` (SIZE + CROSS a side) made to repeat: its last CROSS pixels crossed over its first, as strong as the rest."""
    def rows(p):
        out = []
        for y in range(SIZE):
            if y < CROSS:
                t = (y + 0.5) / CROSS
                a, b = p[y], p[y + SIZE]
                k = 1 / math.hypot(t, 1 - t)
                out.append([mean + ((u - mean) * t + (v - mean) * (1 - t)) * k for u, v in zip(a, b)])
            else:
                out.append(p[y])
        return out
    p = rows(p)
    p = rows([list(c) for c in zip(*p)])
    return [list(c) for c in zip(*p)]


def tarmac(colour, normal, out):
    pic = []
    for p in planes(colour):
        mean = sum(map(sum, p)) / (len(p) * len(p[0]))
        p = crossed(p, mean)
        broad = blurred(p, 20)
        pic.append([[v * mean / b for v, b in zip(r, s)] for r, s in zip(p, broad)])
    save(os.path.join(out, "road-tarmac.png"), pic)
    pic = []
    for i, p in enumerate(planes(normal)):
        mean = sum(map(sum, p)) / (len(p) * len(p[0]))
        p = crossed(p, mean)
        # Level on the whole: the photograph's slow leans would light one side of a copy.
        broad = blurred(p, 20)
        pic.append([[v - b + (127.5 if i < 2 else b) for v, b in zip(r, s)] for r, s in zip(p, broad)])
    save(os.path.join(out, "road-tarmac-n.png"), pic)


# The cracks

def cracks(out):
    rng = random.Random(20)
    crack = [[0.0] * SIZE for _ in range(SIZE)]
    seal = [[0.0] * SIZE for _ in range(SIZE)]
    px = SIZE / COPY

    def stamp(p, x, y, r, k):
        reach = int(r + 2)
        for j in range(int(y) - reach, int(y) + reach + 1):
            for i in range(int(x) - reach, int(x) + reach + 1):
                v = k * min(max(r + 0.5 - math.hypot(i + 0.5 - x, j + 0.5 - y), 0.0), 1.0)
                if v > p[j % SIZE][i % SIZE]:
                    p[j % SIZE][i % SIZE] = v

    def line(a, b, rough):
        """From a to b, broken into short straight pieces, each half thrown aside by a share of its length."""
        pts, spread = [a, b], math.dist(a, b) * rough
        while math.dist(pts[0], pts[1]) > 4:
            nxt = [pts[0]]
            for p, q in zip(pts, pts[1:]):
                d = max(math.dist(p, q), 1e-6)
                o = rng.gauss(0, 1) * spread
                nxt += [((p[0] + q[0]) / 2 - (q[1] - p[1]) / d * o, (p[1] + q[1]) / 2 + (q[0] - p[0]) / d * o), q]
            pts, spread = nxt, spread * 0.56
        return pts

    def draw(pts, wide, k=1.0, sealed=0.0, taper=False):
        n, w = len(pts), rng.random() * 9
        for i, (p, q) in enumerate(zip(pts, pts[1:])):
            t = i / max(n - 1, 1)
            # A crack opens and closes along its length.
            breath = 0.65 + 0.35 * math.sin(t * 23 + w) * math.sin(t * 9.7 + w * 2)
            end = min(t, 1 - t) * 8 if taper else 1.0
            r = wide * breath * min(end, 1.0)
            steps = max(int(math.dist(p, q) * 1.5), 1)
            for s in range(steps):
                x, y = p[0] + (q[0] - p[0]) * s / steps, p[1] + (q[1] - p[1]) * s / steps
                if sealed > 0:
                    stamp(seal, x, y, sealed * (0.8 + 0.3 * breath), 0.9)
                if r > 0.05:
                    stamp(crack, x, y, max(r, 0.3), k * min(r / 0.5, 1.0))

    def walk(a, heading, far, step, kink):
        """A crack as stone breaks: short straight runs, each turned sharply from the last but keeping its heading on the whole
        (one that wanders smoothly reads as a contour line on a map)."""
        pts, side = [a], 1
        while far > 0:
            d = min(rng.uniform(0.5, 1.5) * step, far)
            side = -side if rng.random() < 0.8 else side
            t = heading + side * rng.uniform(0.25, 1.0) * kink
            pts.append((pts[-1][0] + d * math.cos(t), pts[-1][1] + d * math.sin(t)))
            far -= d
        return pts

    def fine(pts):
        """The same, its runs a little rough."""
        out = []
        for a, b in zip(pts, pts[1:]): out += line(a, b, 0.035)[:-1]
        return out + [pts[-1]]

    UP = math.pi / 2
    # Along the road, by the wheels: open cracks a metre or two long, each with a branch or two.
    for x, y, far in ((0.21, 0.05, 210), (0.24, 0.62, 150), (0.77, 0.30, 230)):
        main = walk((x * SIZE, y * SIZE), UP, far, 17, 0.55)
        draw(fine(main), 0.6, 0.85, taper=True)
        for _ in range(3):
            a = main[rng.randrange(2, len(main) - 1)]
            draw(fine(walk(a, UP + rng.choice((-1, 1)) * rng.uniform(0.7, 1.2), rng.uniform(25, 70), 11, 0.5)), 0.4, 0.7, taper=True)
    # Across it: one open from the edge, one sealed, all but straight.
    draw(fine(walk((0.02 * SIZE, 0.47 * SIZE), 0.0, 180, 20, 0.4)), 0.5, 0.8, taper=True)
    draw(fine(walk((0.52 * SIZE, 0.90 * SIZE), 0.0, 220, 40, 0.16)), 0.3, 0.35, sealed=0.014 * px, taper=True)
    # And where the wheels have broken it up: a net of plates a hand across, their joints the borders between scattered points.
    for cx, cy, rx, ry in ((0.23, 0.80, 42, 66), (0.76, 0.12, 36, 58)):
        cx, cy = cx * SIZE, cy * SIZE
        dots = [(cx + rng.uniform(-1.4, 1.4) * rx, cy + rng.uniform(-1.4, 1.4) * ry) for _ in range(int(rx * ry / 32))]
        for j in range(int(cy - ry * 1.2), int(cy + ry * 1.2)):
            for i in range(int(cx - rx * 1.2), int(cx + rx * 1.2)):
                d = sorted(math.hypot(i - a, j - b) for a, b in dots)[:2]
                off = math.hypot((i - cx) / rx, (j - cy) / ry)
                v = min(max(1.25 - (d[1] - d[0]) * 0.9, 0.0), 1.0) * min(max((1.1 - off) * 2.6, 0.0), 1.0) * 0.8
                if v > crack[j % SIZE][i % SIZE]: crack[j % SIZE][i % SIZE] = v
    # Where the surface has gone: close round the open cracks, and in patches of its own.
    def noise(cells, seed):
        r = random.Random(seed)
        g = [[r.random() for _ in range(cells)] for _ in range(cells)]
        def at(x, y):
            u, v = x / SIZE * cells, y / SIZE * cells
            i, j = int(u), int(v)
            u, v = u - i, v - j
            u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
            a, b = g[j % cells], g[(j + 1) % cells]
            return (a[i % cells] * (1 - u) + a[(i + 1) % cells] * u) * (1 - v) + (b[i % cells] * (1 - u) + b[(i + 1) % cells] * u) * v
        return at
    octaves = [(noise(6, 1), 0.4), (noise(17, 2), 0.25), (noise(51, 3), 0.2), (noise(170, 4), 0.15)]
    halo = blurred(crack, 5)
    lost = []
    for y in range(SIZE):
        row = []
        for x in range(SIZE):
            u, v = x + 9 * math.sin(y * math.tau * 5 / SIZE), y + 9 * math.sin(x * math.tau * 4 / SIZE + 1)
            n = sum(f(u % SIZE, v % SIZE) * k for f, k in octaves)
            row.append(min(max((n + halo[y][x] * 0.9 - 0.62) * 7, 0.0), 1.0))
        lost.append(row)
    save(os.path.join(out, "road-cracks.png"), [[[v * 255 for v in r] for r in p] for p in (crack, seal, lost)])


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    base = os.path.join(here, "..", "..", "Content", "Base", "textures")
    args = sys.argv[1:]
    if args[:1] == ["--cracks"]:
        cracks(args[1] if len(args) > 1 else base)
    elif len(args) >= 2:
        out = args[2] if len(args) > 2 else base
        tarmac(args[0], args[1], out)
        cracks(out)
    else:
        sys.exit(__doc__)
