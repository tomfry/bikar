"""The Leadenhall Building ("the Cheesegrater"), 122 Leadenhall Street, for the London map's City Loop.

What makes it recognisable: a 224.5 m glass wedge whose south face (towards Leadenhall Street) slopes back all the way
up, about 12 degrees off vertical, against a vertical north service core; the steel megaframe braced in big diagonals
on its east and west sides, ringed every 28 m (seven storeys); the core's exposed yellow lift shafts; and the tall open
galleria at its foot, about 28 m high, where the floors above step up towards the street over leaning legs.

Plain Python (city_kit.py): writes leadenhall-building.obj and leadenhall-building.far.obj into the London models.
Modelled square to its OpenStreetMap outline (49 x 58 m), north up, so its yaw is about 0.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))
from london_1_kit import *
from london_1_kit import B

NAME, TITLE = "leadenhall-building", "The Leadenhall Building (122 Leadenhall Street)"
GL, GLS, SP, FR, CORE, YEL, MOT, STONE = 0x9FC0D4, 0x86A7BD, 0x74828C, 0xCDD2D5, 0x5E6369, 0xDCA326, 0xC4532A, 0xB4AFA4
X0, X1 = -24.3, 24.4                 # the floor plates' east and west sides
ZN, ZS, TOP, BASE, ZTOP = -17.5, 27.5, 224.5, 28.0, -14.0   # their north face; the south face's foot and its top
CZ, CX, LX, MOD = (-30.0, -20.8), (-21.5, 21.3), (-7.8, 8.4), 28.0


def slope(y): return ZS + (ZTOP - ZS) * (y - BASE) / (TOP - BASE)


def build(b):
    b.foot = 0; far = b.lod == 0; n = 47 if not far else 12; ys = [BASE + (TOP - BASE) * i / n for i in range(n + 1)]; nx = (4, 12, 16)[b.lod]
    # Every floor: a sheet of glass panes over a dark spandrel line, on the leaning south face and the two sides.
    for i, (ya, yb) in enumerate(zip(ys, ys[1:])):
        ym = ya + (yb - ya) * (0.2 if not far else 0.12); za, zm, zb = slope(ya), slope(ym), slope(yb)
        b.f([(X0, ya, za), (X1, ya, za), (X1, ym, zm), (X0, ym, zm)], SP, "steelwork", (0, 0.2, 1))
        for k in range(nx): u, v = X0 + (X1 - X0) * k / nx, X0 + (X1 - X0) * (k + 1) / nx; b.pane([(u, ym, zm), (v, ym, zm), (v, yb, zb), (u, yb, zb)], GL)
        bay = (12.0, 4.06, 3.05)[b.lod]
        for x, s in ((X0, -1), (X1, 1)):
            b.f([(x, ya, ZN), (x, ya, za), (x, ym, zm), (x, ym, ZN)], SP, "steelwork", (s, 0, 0)); m = max(1, round((zb - ZN) / bay))
            for k in range(m):
                q = [(x, ym, ZN + bay * k), (x, ym, zm if k == m - 1 else ZN + bay * (k + 1)), (x, yb, zb if k == m - 1 else ZN + bay * (k + 1)), (x, yb, ZN + bay * k)]
                b.pane(q if s < 0 else [q[1], q[0], q[3], q[2]], GLS if s < 0 else dim(GLS, 1.04))
    m = (0, 12, 16)[b.lod]
    for k in range(1, m): x = X0 + (X1 - X0) * k / m; b.beam((x, BASE, slope(BASE) + 0.06), (x, TOP, ZTOP + 0.06), 0.16, 0.22, FR, "steelwork", up=(0, 0, 1), caps=False, skip=(3,))
    # The north side of the floors, seen past the core; the plant floor on top behind its louvres.
    b.f([(X0, 12, ZN), (X1, 12, ZN), (X1, TOP, ZN), (X0, TOP, ZN)], dim(SP, 0.9), "steelwork", (0, 0, -1)); b.f([(X0, TOP, ZN), (X1, TOP, ZN), (X1, TOP, ZTOP), (X0, TOP, ZTOP)], CORE, "concrete", (0, 1, 0))
    b.box(X0 + 2, X1 - 2, TOP, TOP + 2.2, ZN + 0.5, ZTOP - 0.5, dim(CORE, 0.85), "steelwork"); b.box(-3, 3, TOP + 2.2, TOP + 4.6, ZN + 0.8, ZTOP - 0.8, FR, "steelwork"); b.beam((0, TOP + 5.0, ZN + 1.5), (0, TOP + 5.0, ZTOP + 9), 0.8, 0.8, FR, "steelwork")
    if not far:
        for k in range(22): x = X0 + 2.6 + (X1 - X0 - 5.2) * k / 21; b.box(x - 0.12, x + 0.12, TOP + 0.1, TOP + 2.0, ZTOP - 0.5, ZTOP - 0.3, FR, "steelwork", skip="nbt")
        b.beam((0, TOP + 4.6, ZTOP + 7.5), (0, TOP + 1.2, ZTOP + 7.5), 0.1, 0.1, CORE, "steelwork"); b.box(-1.6, 1.6, TOP + 0.2, TOP + 1.3, ZTOP + 7.0, ZTOP + 8.0, FR, "steelwork", skip="")
    # The megaframe: a ring every seven floors, great diagonals in diamonds up both sides, columns at the edges, nodes.
    pr, w = 0.5, 0.95; kw = dict(caps=False, skip=()); N = []
    y, k = BASE, 0
    while y <= TOP - 1:
        zs = slope(y); yt = min(TOP, y + MOD); zt = slope(yt); mt, mb = (ZN + zt) / 2, (ZN + zs) / 2
        for x in (X0 - pr, X1 + pr):
            b.beam((x, y, ZN), (x, y, zs), 0.8, 1.2, FR, "steelwork", **kw); s = (1, 0, 0)
            for p, q in (((ZN, mt), (zs, mt)) if k % 2 == 0 else ((mb, ZN), (mb, zt))): b.beam((x, y, p), (x, yt, q), w, 0.8, FR, "steelwork", up=s, **kw)
            N += [(x, y, z) for z in ((ZN, zs) if k % 2 == 0 else (ZN, mb, zs))]
        b.beam((X0 - pr, y, zs + pr), (X1 + pr, y, zs + pr), 0.9, 1.2, FR, "steelwork", caps=False)
        y += MOD; k += 1
    for x in (X0 - pr, X1 + pr):
        b.beam((x, BASE, ZS + pr), (x, TOP, ZTOP + pr), 1.1, 1.1, FR, "steelwork", up=(1, 0, 0)); b.beam((x, 0, ZN), (x, TOP, ZN), 1.1, 1.1, FR, "steelwork", up=(1, 0, 0))
        if not far:                                              # slimmer columns between, every floor's edge carried on them
            for t in (0.33, 0.66): b.beam((x, BASE, ZN + (ZS - ZN) * t), (x, BASE + (TOP - BASE) * (1 - t) - 2, ZN + (ZS - ZN) * t), 0.35, 0.35, FR, "steelwork", up=(1, 0, 0), caps=False)
    if not far:
        for x, y, z in N: s = -1 if x < 0 else 1; b.box(x - 0.62, x + 0.62, y - 1.5, y + 1.5, z - 1.25, z + 1.25, dim(FR, 0.94), "steelwork", skip="e" if s < 0 else "w"); [b.box(x + s * 0.62 - 0.06, x + s * 0.62 + 0.06, y + dy - 0.12, y + dy + 0.12, z + dz - 0.12, z + dz + 0.12, CORE, "steelwork", skip="") for dy in (-1, 1) for dz in (-0.8, 0.8)] if b.lod > 1 else None
    # The galleria: the floors above step up to the street over an open square, with a glazed lobby and escalators.
    st = [(ZN, -2.0, 12.0), (-2.0, 12.0, 20.0), (12.0, ZS, BASE)]
    for z0, z1, y0 in st:
        b.f([(X0, y0, z0), (X1, y0, z0), (X1, y0, z1), (X0, y0, z1)], 0xA9AFB2, "steelwork", (0, -1, 0))
        if not far and y0 < BASE + 1:
            for i in range(9): x = X0 + 3 + (X1 - X0 - 6) * i / 8; b.box(x - 0.2, x + 0.2, y0 - 0.45, y0, z0, z1, FR, "steelwork", skip="tns")
        for x, s in ((X0, -1), (X1, 1)):
            r = max(1, round((BASE - y0) / 4)) if y0 < BASE else 0; c = max(1, round((z1 - z0) / 4.06))
            for i in range(r):
                for j in range(c): ya, yb, u, v = y0 + (BASE - y0) * i / r, y0 + (BASE - y0) * (i + 1) / r, z0 + (z1 - z0) * j / c, z0 + (z1 - z0) * (j + 1) / c; b.pane([(x, ya + .3, u), (x, ya + .3, v), (x, yb, v), (x, yb, u)] if s < 0 else [(x, ya + .3, v), (x, ya + .3, u), (x, yb, u), (x, yb, v)], GLS); b.f([(x, ya, u), (x, ya, v), (x, ya + .3, v), (x, ya + .3, u)], SP, "steelwork", (s, 0, 0))
    for (z0, z1, y0), (_, _, y1) in zip(st, st[1:]):
        for j in range(12 if not far else 3):
            c = 12 if not far else 3; u, v = X0 + (X1 - X0) * j / c, X0 + (X1 - X0) * (j + 1) / c
            [b.pane([(u, a, z1), (v, a, z1), (v, d, z1), (u, d, z1)], GLS) for a, d in ([(y0 + (y1 - y0) * r / 2, y0 + (y1 - y0) * (r + 1) / 2) for r in (0, 1)] if not far else [(y0, y1)])]
            if not far: b.box(u - 0.1, u + 0.1, y0, y1, z1, z1 + 0.18, FR, "steelwork", skip="ntb")
        if not far: [b.box(X0, X1, y - 0.3, y + 0.3, z1, z1 + 0.12, SP, "steelwork", skip="new") for y in ((y0 + y1) / 2, y0 + 0.3)]
    for x in (X0 - pr, X1 + pr):
        for a, c in (((9.0, 0), (ZS + pr, BASE)), ((9.0, 0), (-6.0, 12.0)), ((ZS - 3, 0), (ZS + pr, BASE)), ((-6.0, 12.0), (12.0, BASE))): b.beam((x, a[1], a[0]), (x, c[1], c[0]), 1.2, 1.2, FR, "steelwork", up=(1, 0, 0), caps=False)
    for x in (-12.0, 0.0, 12.0): b.tube([(x, 0, 8.0), (x, 20.0, 8.0)], 0.65, FR, "steelwork", (5, 12, 18)[b.lod], caps=False)
    q = 10 if not far else 3
    for j in range(q):
        u, v = -20 + 40 * j / q, -20 + 40 * (j + 1) / q
        for r in range(2 if not far else 1): h = 9.0 / (2 if not far else 1); b.pane([(u, h * r + 0.1, -5), (v, h * r + 0.1, -5), (v, h * (r + 1), -5), (u, h * (r + 1), -5)], 0xB4C6CE)
        b.box(u - 0.1, u + 0.1, 0, 9, -5.02, -4.75, FR, "steelwork", skip="btn") if not far else None
    b.box(-20.2, 20.2, 9.0, 9.4, -17.5, -4.7, STONE, "concrete"); b.box(-20, 20, 0, 9, -17.5, -5, dim(SP, 0.8), "steelwork", skip="bts")
    b.box(-24, 24, -0.5, 0.2, -5, ZS, STONE, "granite", skip="b")
    if not far:
        for x in (-6.0, 4.0):                                    # the escalators up to the reception
            b.beam((x, 0.7, 14.0), (x, 9.2, -4.6), 2.2, 0.8, 0x8F989E, "steelwork")
            for d in (-1.05, 1.05): b.beam((x + d, 1.9, 14.3), (x + d, 10.4, -4.6), 0.1, 0.12, 0x2A2D30, "steelwork"); b.f([(x + d, 1.0, 14.0), (x + d, 9.6, -4.6), (x + d, 10.3, -4.6), (x + d, 1.8, 14.0)], 0xB9CCD4, "steelwork", (d, 0, 0)); b.f([(x + d, 1.0, 14.0), (x + d, 9.6, -4.6), (x + d, 10.3, -4.6), (x + d, 1.8, 14.0)], 0xB9CCD4, "steelwork", (-d, 0, 0))
        for x0, x1 in ((-23, -15), (15, 23)):
            b.box(x0, x1, 0.2, 0.75, ZS - 3.5, ZS - 1, STONE, "granite", top=0x4A3B2C, tmat="plain")
            for j in range(8): b.ball((x0 + 0.6 + (x1 - x0 - 1.2) * j / 7, 1.0, ZS - 2.25), (0.62, 0.5, 0.85), mix(0x3E5A34, 0x5C7A42, b.rng.random()), "plain", 8, 5)
    # The north core: a dark steel tower of lifts and stairs, its shafts and their counterweights in yellow.
    b.box(*CX, -0.5, TOP, *CZ, CORE, "steelwork"); b.box(*LX, -0.5, TOP, CZ[1], ZN, dim(CORE, 0.8), "steelwork", skip="btns")
    y, h = (7.0, 7.0) if not far else (28.0, 28.0)
    while y < TOP - 1:
        big = (round(y / 7) % 4) == 0; t = 0.7 if big else 0.18; o = 0.35 if big else 0.12
        b.box(CX[0] - o, CX[1] + o, y - t, y + t, CZ[0] - o, CZ[1], FR if big else dim(CORE, 1.35), "steelwork", skip="s" if big else "st"); y += h if not far else 28.0
    cars = [37, 81, 129, 58, 170, 103, 196, 15]; c = 0
    for x0 in (-17.0, -12.4, 8.0, 12.6):
        x1 = x0 + 4.0; z = CZ[0] - 1.6
        if far: b.f([(x0 - .16, 0, CZ[0] - .08), (x1 + .16, 0, CZ[0] - .08), (x1 + .16, TOP - 6, CZ[0] - .08), (x0 - .16, TOP - 6, CZ[0] - .08)], mix(0x3C4248, YEL, 0.12), "steelwork", (0, 0, -1))     # the rungs and braces, at their average
        for x in (x0, (x0 + x1) / 2, x1): b.box(x - 0.16, x + 0.16, 0, TOP - 6, z, CZ[0], YEL, "steelwork", skip="sbt")
        if far: continue
        r = 32
        for i in range(r):
            ya, yb = (TOP - 6) * i / r, (TOP - 6) * (i + 1) / r; b.box(x0, x1, yb - 0.22, yb, z, z + 0.35, YEL, "steelwork", skip="sewt")
            if b.lod > 1 or i % 2 == 0:
                for u in (x0, (x0 + x1) / 2): b.beam((u + 0.16, ya, z + 0.2), (u + 1.84, yb - 0.2, z + 0.2), 0.12, 0.12, dim(YEL, 0.85), "steelwork", caps=False, skip=(2,))
        b.f([(x0, 0, CZ[0] - 0.02), (x1, 0, CZ[0] - 0.02), (x1, TOP - 6, CZ[0] - 0.02), (x0, TOP - 6, CZ[0] - 0.02)], 0x3C4248, "steelwork", (0, 0, -1))
        for j in range(2): y = cars[c % 8]; c += 1; u = x0 + 0.25 + 2 * j; b.box(u, u + 1.5, y, y + 3.2, z + 0.25, z + 1.5, 0xD9DDDF, "steelwork", skip="s")
    for x0, x1 in ((-17.4, -7.9), (7.6, 17.1)):
        b.box(x0, x1, TOP - 6, TOP + 1.5, CZ[0] - 2.0, CZ[0] + 4, MOT, "steelwork", skip="")
        if not far:
            for j in range(6): b.box(x0 + 0.5, x1 - 0.5, TOP - 5.2 + j, TOP - 4.75 + j, CZ[0] - 2.1, CZ[0] - 2.0, dim(MOT, 0.6), "steelwork", skip="s")
    for x in (CX[0] - 0.8, CX[1] + 0.8):
        for z in (-28.4, -25.8, -23.2): b.tube([(x, -0.5, z), (x, TOP - 2, z)], 0.55, dim(FR, 0.94), "steelwork", (4, 9, 14)[b.lod])
    for x in (-19.6, -4.0, 4.0, 19.2): b.box(x - 0.35, x + 0.35, 0, TOP - 4, CZ[0] - 2.2, CZ[0], FR, "steelwork", skip="sb")
    for x, y, z in ((-15.0, TOP + 1.5, -27.0), (15.0, TOP + 1.5, -27.0), (X0 + 2.5, TOP + 2.2, -16.0), (X1 - 2.5, TOP + 2.2, -16.0)):
        b.lathe([(0.55, y), (0.55, y + 0.35), (0.7, y + 0.4), (0.7, y + 0.9), (0.45, y + 1.1), (0, y + 1.15)] if not far else [(0.8, y), (0, y + 1.2)], (0xFF2030), "glow", x, z, (4, 10, 14)[b.lod])

if __name__ == "__main__":
    for l in (0, 1):
        b = B(NAME, l); build(b); b.write(TITLE + (", far" if l == 0 else ""), note="city_leadenhall_building.py, with gen/london_1_kit.py")
