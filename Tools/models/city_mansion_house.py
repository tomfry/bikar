"""Mansion House, the Lord Mayor's residence, for the London map's City Loop.

What makes it recognisable: a Palladian block of Portland stone, seven bays across its front, which faces Bank
junction; a portico of six Corinthian columns under a pediment of sculpture, raised on a rusticated basement and
reached by a double flight of steps; heavy rustication along the ground floor, two tall storeys of windows above it,
a cornice and balustrade; and over the middle of the roof the raised clerestory of the Egyptian Hall.

Plain Python (city_kit.py): writes mansion-house.obj and mansion-house.far.obj into the London models. Modelled with
the portico to the north, so its yaw is about 20 degrees (the front faces north-north-east, towards the junction).
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))
from london_1_kit import *
from london_1_kit import B

NAME, TITLE = "mansion-house", "Mansion House"
S, D, R, DK = 0xCFC8B8, 0xDCD5C6, 0xC2BAA9, 0x9A9283
LEAD, DOOR, IRON = 0x7C838A, 0x2F3A34, 0x23272A
X0, X1, Z0, Z1 = -15.1, 14.9, -30.7, 32.5
BASE, CORN = 6.4, 20.4            # the piano nobile's floor (and the portico's), and the cornice's foot
PX0, PX1, PZ = -10.6, 10.4, -34.4


def rusticated(b, x0, x1, y0, y1, ops, col, z=0.0):
    """Ashlar in deep-jointed courses: the joints are cut as dark lines, each with the shadow of the course over it."""
    b.wall(x0, x1, y0, y1, ops, col, z=z)
    if b.lod == 0: return
    n = round((y1 - y0) / 0.72)
    for k in range(1, n):
        y = y0 + (y1 - y0) * k / n; cuts = sorted((o.x - o.w / 2 - 0.12, o.x + o.w / 2 + 0.12) for o in ops if o.y < y < o.y + o.h + 0.2); x = x0
        for u, v in cuts + [(x1, x1)]:
            if u - x > 0.05: b.f([(x, y - 0.05, z - 0.012), (u, y - 0.05, z - 0.012), (u, y + 0.03, z - 0.012), (x, y + 0.03, z - 0.012)], dim(col, 0.6), "moulded", (0, 0, -1))
            x = max(x, v)


def build(b):
    b.foot = 0; far = b.lod == 0; P = rect(X0, X1, Z0, Z1); xm = (PX0 + PX1) / 2; bars = (1, 3) if b.lod > 1 else (1, 2) if b.lod else (0, 0)
    for i in range(4):
        with b.seg(P[i], P[(i + 1) % 4]) as L:
            n = 7 if i in (0, 2) else (14 if not far else 7); xs = [L * (k + 0.5) / n for k in range(n)]; front = i == 0
            base = [O(x, 1.2, 1.5, 3.6, "round", d=0.45, key=not far, bars=(1, 2) if b.lod > 1 else (0, 0)) for k, x in enumerate(xs) if not (front and 1 <= k <= 5) and not (not far and i in (1, 3) and k in (3, 10))]
            if not far and i in (1, 3): base += [O(xs[k], 0, 2.2, 4.4, "round", d=0.6, fill=DOOR, trim=0.25, key=True) for k in (3, 10)]
            rusticated(b, 0, L, 0, BASE, base, R)
            w = [O(x, 8.0, 1.65, 4.3, d=0.4, trim=0.28, sill=True, hood=None if far else ("tri" if k % 2 == 0 else "flat"), bars=bars) for k, x in enumerate(xs)]
            w += [O(x, 15.2, 1.6, 2.5, d=0.4, trim=0.22, sill=True, bars=(1, 1) if b.lod > 1 else (0, 0)) for x in xs]
            if front: w = [o for o in w if o.y > 9 or not abs(o.x - L / 2) < 2] + [O(L / 2, 6.6, 2.6, 5.4, "round", d=0.6, fill=DOOR, trim=0.35, key=not far)]
            b.wall(0, L, BASE, CORN, w, S)
            ps = [L * k / n for k in range(n + 1)] if n < 10 else [L * k / 7 for k in range(8)]
            for x in ps: b.pilaster(min(L - 0.5, max(0.5, x)), 0, 7.2, 11.8, 0.95, D, "corinthian", 0.3)
    b.run(P, [(0, 0), (0.42, 0), (0.42, 0.75), (0.25, 0.9), (0, 0.9)], DK, "portland", closed=True)
    b.run(P, [(0, BASE - 0.1), (0.35, BASE), (0.4, BASE + 0.45), (0.3, BASE + 0.6), (0.3, BASE + 0.8), (0, BASE + 0.85)], D, closed=True)
    b.run(P, [(0, 19.0), (0.32, 19.0), (0.32, 19.5), (0.36, 19.55), (0.36, CORN), (0, CORN)], D, closed=True)
    b.cornice(P, CORN, 1.0, 0.7, D, True, dent=0.75); b.flat(P, CORN + 0.98, 0x6E6C68); b.balustrade(offset(P, -0.25), CORN + 1.0, 1.7, D, True, bay=4.3, step=0.55)
    # The attic over the Egyptian Hall: round-headed windows under a hipped lead roof; the stacks of the State rooms.
    A = rect(-8.2, 8.2, -9.0, 19.0)
    for i in range(4):
        with b.seg(A[i], A[(i + 1) % 4]) as L: b.facade(L, CORN + 1, 27.4, 3.4 if not far else 7, [(22.6, 3.4, 1.7 if not far else 3.0, dict(arch="round", d=0.3, trim=0.2, bars=(1, 2) if b.lod > 1 else (0, 0)))], S)
    b.cornice(A, 27.0, 0.9, 0.5, D, True, dent=0.8); b.hip(-8.5, 8.5, -9.3, 19.3, 27.9, 3.3, 6.0, LEAD, "lead-roof", dim(LEAD, 1.15))
    for x in (-11.8, 11.6):
        for z in (-22.0, 2.0, 26.0): b.chimney(x, z, 1.4, 3.4, CORN + 1, 26.6, D, "portland", pots=(2, 3, 4)[b.lod], along="z")
    if not far:
        for z in (-24.5, -17.0): b.hip(-7, 7, z - 2.6, z + 2.6, CORN + 1.4, 1.8, 1.8, 0x59646C, "lead-roof"); b.box(-7, 7, CORN + 1, CORN + 1.42, z - 2.6, z + 2.6, D, "moulded", skip="tb")
    # The portico: six giant Corinthian columns on the rusticated basement, the pediment and the City triumphing in it.
    q = rect(PX0, PX1, PZ, Z0)
    for i, L0 in ((3, None), (0, None), (1, None)):
        with b.seg(q[i], q[(i + 1) % 4]) as L: rusticated(b, 0, L, 0, BASE, [O(L / 2, 0, 2.4, 4.0, "round", d=0.5, fill=DOOR, trim=0.25, key=not far)] + [O(L / 2 + s * 5.6, 1.4, 1.4, 3.0, "round", d=0.4) for s in (-1, 1)] if i == 0 else [], R)
    b.f([(PX0, BASE, PZ), (PX1, BASE, PZ), (PX1, BASE, Z0), (PX0, BASE, Z0)], DK, "granite", (0, 1, 0)); b.run([(PX0, Z0), (PX0, PZ), (PX1, PZ), (PX1, Z0)], [(0, BASE - 0.4), (0.25, BASE - 0.3), (0.25, BASE), (0, BASE + 0.01)], D)
    n = (6, 16, 24)[b.lod]; xs = [PX0 + 1.3 + k * (PX1 - PX0 - 2.6) / 5 for k in range(6)]
    for x in xs: b.column(x, PZ + 1.2, BASE, 12.6, 0.74, "corinthian", D, sides=n, flutes=0)
    for x in (xs[0], xs[-1]): b.column(x, Z0 - 0.85, BASE, 12.6, 0.7, "corinthian", D, sides=n) if not far else None
    b.f([(PX0, 19.0, PZ + 0.3), (PX1, 19.0, PZ + 0.3), (PX1, 19.0, Z0), (PX0, 19.0, Z0)], dim(S, 0.75), "moulded", (0, -1, 0))
    F = [(PX0, Z0), (PX0, PZ + 0.35), (PX1, PZ + 0.35), (PX1, Z0)]; b.run(F, [(0, 19.0), (0, 19.55), (0.06, 19.6), (0.06, CORN), (0, CORN)], D); b.cornice(F, CORN, 1.0, 0.7, D, dent=0.75)
    b.pediment(PX0, PX1, CORN + 1.0, 4.6, PZ + 0.35, 8.0, D, LEAD, "lead-roof", 0.7); b.f([(PX1, CORN + 1, PZ + 8.35), (PX0, CORN + 1, PZ + 8.35), (xm, CORN + 5.6, PZ + 8.35)], S, "portland", (0, 0, 1))
    if not far:
        with b.at(xm, CORN + 1.15, PZ + 0.45):
            b.figure(0, 0, 0, 0, 3.3, D, arms=((0.36, 0.05, 0.12), (0.3, -0.2, 0.1)))
            for sx in (-1, 1): b.figure(sx * 1.9, 0, 0.05, 0, 2.3, S, arms=((0.3, -0.1, 0.1), (0.3, -0.3, 0.1))); b.figure(sx * 3.7, 0, 0.05, sx * -20, 2.0, S, seated=True); b.ball((sx * 5.6, 0.35, 0.05), (0.8, 0.45, 0.35), S, "moulded"); b.ball((sx * 7.0, 0.2, 0.08), (0.7, 0.25, 0.25), S, "moulded")
        b.balustrade([(xs[0] + 1.0, PZ + 0.35), (xs[-1] - 1.0, PZ + 0.35)], BASE, 1.05, D, bay=3.4)
    # The double flight, its two arms climbing from either end to the middle of the portico, balustraded.
    z0, z1 = PZ - 2.9, PZ; m = 10 if not far else 4
    for sx in (-1, 1):
        xo, xi = xm + sx * 10.3, xm + sx * 2.0
        for k in range(m):
            u, v = xo + (xi - xo) * k / m, xo + (xi - xo) * (k + 1) / m; y0, y1 = BASE * k / m, BASE * (k + 1) / m
            b.f([(u, y0, z0 + 0.2), (u, y0, z1), (u, y1, z1), (u, y1, z0 + 0.2)], D, "granite", (sx, 0, 0)); b.f([(u, y1, z0 + 0.2), (v, y1, z0 + 0.2), (v, y1, z1), (u, y1, z1)], DK, "granite", (0, 1, 0))
        b.f([(xo, 0, z0), (xi, 0, z0), (xi, BASE + 0.1, z0), (xo, 0.1, z0)], R, "portland", (0, 0, -1)); b.f([(xo, 0.1, z0), (xi, BASE + 0.1, z0), (xi, BASE + 0.1, z0 + 0.35), (xo, 0.1, z0 + 0.35)], D, "moulded", (sx, 2, 0))
        b.f([(xo, 0, z0), (xo, 0, z0 + 0.2), (xo, 0.1, z0 + 0.2), (xo, 0.1, z0)], D, "moulded", (sx, 0, 0))
        if not far:
            b.beam((xo, 1.05, z0 + 0.17), (xi, BASE + 1.05, z0 + 0.17), 0.36, 0.2, D, "moulded"); st = 26 if b.lod == 1 else 30
            for k in range(st): t = (k + 0.5) / st; x, y = xo + (xi - xo) * t, BASE * t; b.box(x - 0.08, x + 0.08, y + 0.05, y + 1.0, z0 + 0.09, z0 + 0.25, D, "moulded", skip="tb")
            b.cbox(xo - sx * 0.1, z0 + 0.17, 0.55, 0.55, 0, 1.45, D, "moulded"); b.lathe([(0.05, 1.45), (0.05, 3.2), (0.25, 3.3), (0.3, 3.9), (0.1, 4.1), (0, 4.25)], IRON, "bronze", xo - sx * 0.1, z0 + 0.17, 8)
        else: b.f([(xo, 0, z0 + 0.1), (xi, BASE, z0 + 0.1), (xi, BASE + 1.1, z0 + 0.1), (xo, 1.1, z0 + 0.1)], D, "moulded", (0, 0, -1))
    with b.at(0, 0, z0): b.wall(xm - 2.0, xm + 2.0, 0, BASE, [O(xm, 0, 1.8, 3.4, "round", d=0.6, fill=0x26282A, trim=0.2)] if not far else [], R)
    b.f([(xm - 2, BASE, z0), (xm + 2, BASE, z0), (xm + 2, BASE, z1), (xm - 2, BASE, z1)], DK, "granite", (0, 1, 0)); b.balustrade([(xm - 2, z0 + 0.17), (xm + 2, z0 + 0.17)], BASE, 1.05, D, bay=2.0)

if __name__ == "__main__":
    for l in (0, 1):
        b = B(NAME, l); build(b); b.write(TITLE + (", far" if l == 0 else ""), note="city_mansion_house.py, with gen/london_1_kit.py")
