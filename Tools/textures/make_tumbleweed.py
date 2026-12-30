#!/usr/bin/env python3
"""Draws Content/Base/textures/tumbleweed.png: a tangle of dry twigs, cut out, for the curved patches a tumbleweed
(Tools/models/gen/plants_rocks_plants.py) is made of.

    python3 Tools/textures/make_tumbleweed.py [Content/Base/textures/tumbleweed.png]

Plain Python, nothing to install, nothing taken from anywhere else. Stems wander and curl through one another, forking
into finer and finer twigs; each is drawn round (a lit side, a dark side), over a shadow on what it crosses, the lower
ones darker. The picture is pale, so a copy's own tint makes its straw. Its middle is thick enough to stay whole as it
shrinks with distance (about half of it is twig) and it thins to loose ends before its edges. Down the left and right
edges, which meet when it repeats, runs a strip of solid wood (u within 0.03 of 0 or 1) for the twigs that are modelled.
The twigs' colour runs on under the clear parts, so no edge picks up a fringe.
"""
import math, os, random, struct, sys, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '..', '..', 'Content', 'Base', 'textures', 'tumbleweed.png')
SIZE, SS, STRIP = 512, 3, 16
N = SIZE * SS
R = random.Random(20261222)
tone, warm, solid = [0.0] * (N * N), [0.0] * (N * N), bytearray(N * N)
REACH = 0.455 * N


def edge(x, y):
    """How far out a point is: 0 the middle, 1 the rounded square the twigs keep to."""
    a, b = abs(x - N / 2) / REACH, abs(y - N / 2) / REACH
    return (a ** 3.2 + b ** 3.2) ** (1 / 3.2)


def twig(x, y, d, ln, w, shade, hue, curl, depth, height):
    """One twig from (x, y) heading `d`, `ln` long and `w` wide at its foot (pixels of the big picture), and its forks."""
    n = max(4, int(ln / 0.8)); turn = curl; path = []
    for i in range(n):
        turn = turn * 0.997 + R.gauss(0, 0.00055); d += turn * 0.8 + R.gauss(0, 0.007)
        x += math.cos(d) * 0.8; y += math.sin(d) * 0.8
        if edge(x, y) > 1: break
        path.append((x, y, d))
    n = len(path)
    if n < 8: return
    for i, (px, py, pd) in enumerate(path):
        t = i / n; r = max(0.75, w * (1 - 0.72 * t) * min(1, 0.35 + i / (w * 5))) * (1.0 + 0.18 * math.exp(-((i % 97) / 5.0) ** 2)) / 2   # a knot now and then
        sx, sy = -math.sin(pd), math.cos(pd); lit = 1 if sx * -0.5 + sy * -0.86 > 0 else -1; bright = abs(sx * -0.5 + sy * -0.86)
        grain = 0.05 * math.sin(i * 0.21 + hue * 9) + R.gauss(0, 0.02)
        s = r * 2.2
        while s > r:                                  # its shadow on what lies under
            q = int(py - sy * lit * s + 0.5) * N + int(px - sx * lit * s + 0.5)
            if 0 <= q < N * N and solid[q] and tone[q] > 0.3: tone[q] *= 0.965
            s -= 0.7
        s = -r
        while s <= r:
            k = s / r * lit; q = int(py + sy * s + 0.5) * N + int(px + sx * s + 0.5)
            if 0 <= q < N * N:
                tone[q] = shade * (0.74 + 0.20 * k * (0.35 + 0.65 * bright) + 0.12 * (1 - k * k) + grain); warm[q] = hue; solid[q] = 1
            s += 0.6
    if depth:
        for k in range(R.randint(3, 5)):
            i = R.randrange(int(n * 0.12), max(int(n * 0.12) + 1, int(n * 0.92))); px, py, pd = path[i]; side = R.choice((-1, 1))
            twig(px, py, pd + side * R.uniform(0.45, 0.95), ln * R.uniform(0.28, 0.55), w * (1 - 0.6 * i / n) * 0.66, shade * R.uniform(0.94, 1.05), hue, -side * R.uniform(0.0005, 0.006), depth - 1, height)


def draw():
    layers = 5
    for layer in range(layers):
        h = layer / (layers - 1)
        for _ in range(10):
            a, r = R.uniform(0, 2 * math.pi), REACH * math.sqrt(R.random()) * 0.80
            x, y = N / 2 + math.cos(a) * r, N / 2 + math.sin(a) * r
            # Mostly running round or through the middle, so the loose ends are at the edges.
            d = a + math.pi + R.uniform(-1.3, 1.3)
            twig(x, y, d, N * R.uniform(0.35, 0.75), SS * R.uniform(2.6, 5.2), 0.56 + 0.44 * h, R.random(), R.choice((-1, 1)) * R.uniform(0.0004, 0.0042), 2, h)
    for y in range(N):                                # the strip of wood, its grain along it
        g = 0.03 * math.sin(y * 0.013) + 0.02 * math.sin(y * 0.041 + 1)
        for x in range(-STRIP * SS, STRIP * SS):
            q = y * N + x % N; tone[q] = 0.84 + g + 0.05 * math.sin(x * 0.55 + math.sin(y * 0.02) * 1.5); warm[q] = 0.5; solid[q] = 1


def main():
    draw()
    px = [None] * (SIZE * SIZE); alpha = bytearray(SIZE * SIZE); full = SS * SS
    for y in range(SIZE):
        for x in range(SIZE):
            c = t = w = 0
            for j in range(SS):
                for q in range((y * SS + j) * N + x * SS, (y * SS + j) * N + x * SS + SS):
                    if solid[q]: c += 1; t += tone[q]; w += warm[q]
            if c:
                t = max(0.0, min(1.0, t / c)); w /= c
                px[y * SIZE + x] = (t, t * (0.965 - 0.035 * w), t * (0.90 - 0.10 * w)); alpha[y * SIZE + x] = round(255 * c / full)
    mid = [alpha[y * SIZE + x] / 255 for y in range(SIZE // 4, SIZE * 3 // 4) for x in range(SIZE // 4, SIZE * 3 // 4)]
    seen = [p for p in px if p]; mean = tuple(sum(p[i] for p in seen) / len(seen) for i in range(3))
    front = [i for i, p in enumerate(px) if p]        # the twigs' colour run on under the clear parts
    while front:
        fresh = {}
        for i in front:
            x, y = i % SIZE, i // SIZE
            for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                j = (y + b) % SIZE * SIZE + (x + a) % SIZE
                if px[j] is None: fresh.setdefault(j, []).append(px[i])
        for j, ps in fresh.items(): px[j] = tuple(0.9 * sum(p[k] for p in ps) / len(ps) + 0.1 * mean[k] for k in range(3))
        front = list(fresh)
    raw = bytearray()
    for y in range(SIZE):
        raw.append(0)
        for x in range(SIZE):
            i = y * SIZE + x; raw += bytes(round(255 * v) for v in px[i]); raw.append(alpha[i])
    chunk = lambda k, d: struct.pack('>I', len(d)) + k + d + struct.pack('>I', zlib.crc32(k + d))
    with open(OUT + '.tmp', 'wb') as h:
        h.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', SIZE, SIZE, 8, 6, 0, 0, 0)) + chunk(b'sRGB', b'\0') + chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b''))
    os.replace(OUT + '.tmp', OUT)
    print('%s: twig over %.0f%% of its middle, mean colour %.2f %.2f %.2f' % (os.path.normpath(OUT), 100 * sum(mid) / len(mid), *mean))


main()
