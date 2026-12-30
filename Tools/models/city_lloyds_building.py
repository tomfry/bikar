"""Lloyd's building, 1 Lime Street (Richard Rogers, 1986), for the London map's City Loop.

What makes it recognisable: the services worn on the outside. Six stainless-steel satellite towers stand round a
rectangular block of glass and steel, each a cluster of round stair drums, stacked toilet pods with porthole windows,
glass lifts and bundles of ducts, topped with plant rooms and the blue cranes kept up there for maintenance (the
highest about 88 m up). The block between them steps down in terraces from the north (Leadenhall Street) to the
south, its walls banded floor by floor and fronted by round concrete columns, and the atrium at its heart rises
through the terraces under a barrel-vaulted glass roof.

Plain Python (city_kit.py): writes lloyds-building.obj and lloyds-building.far.obj into the London models. Modelled
square to the block (its long side north-south), so its yaw is about 23 degrees.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))
from london_1_kit import *
from london_1_kit import B

NAME, TITLE = "lloyds-building", "Lloyd's building (1 Lime Street)"
ST, ST2, CON, GL, AT, ROOF, BLUE, DARK = 0xBFC4C8, 0x969CA2, 0xA7A39A, 0xA8B8BC, 0xA8C0CC, 0x72757A, 0x2C5CA8, 0x2B3036
X0, X1, Z0, Z1, FL = -27.5, 23.2, -35.8, 34.9, 4.6      # the block, square to its own axes, and its storey
TIERS = [(Z1, 27.6), (21.0, 41.4), (7.0, 55.2), (-23.0, 64.4)]      # terraces, north to south: (south edge, top)
AX, AZ, ATOP = (-14.0, 9.0), (-24.0, 22.0), 64.4                    # the atrium
# The satellite towers: (x0, x1, z0, z1, height, the side they face out on, what they carry).
TOWERS = [(2.3, 17.0, -48.4, -35.8, 79.0, "n", "pods"), (23.2, 33.7, -21.2, -2.1, 75.0, "e", "pods"), (8.7, 23.4, 34.9, 47.6, 63.0, "s", "pods"),
          (-7.3, 8.6, 34.9, 43.7, 50.0, "s", "lifts"), (-37.6, -27.5, -18.7, -10.3, 71.0, "w", "lifts"), (-27.5, -18.0, 24.0, 34.9, 47.0, "w", "pods")]


def tiertop(z): return max(t for zs, t in TIERS if z <= zs + 0.01)


def block(b):
    far = b.lod == 0; bay = (10.8, 5.4, 5.4)[b.lod]
    y0 = 0.0
    for t, (zs, top) in enumerate(TIERS):
        P = rect(X0, X1, Z0, zs); f = round((top - y0) / FL); f = f if not far else max(1, f // 2); h = (top - y0) / f
        for i in range(4):
            with b.seg(P[i], P[(i + 1) % 4]) as L:
                n = max(1, round(L / bay))
                for k in range(f):                              # each floor: a concrete beam's edge, then sparkling glass in steel frames
                    y = y0 + h * k; s = 0.95 if not far else 1.9
                    b.box(0, L, y, y + s, -0.12, 0.3, CON, "concrete", skip="ews") if not far else b.f([(0, y, 0), (L, y, 0), (L, y + s, 0), (0, y + s, 0)], CON, "concrete", (0, 0, -1))
                    for j in range(n):
                        u, v = L * j / n, L * (j + 1) / n; z = 0.3 if not far else 0
                        if far: b.pane([(u, y + s, z), (v, y + s, z), (v, y + h, z), (u, y + h, z)], GL); continue
                        m = min(2, b.lod)
                        for q in range(m): a, c = u + (v - u) * q / m, u + (v - u) * (q + 1) / m; b.pane([(a, y + s, z), (c, y + s, z), (c, y + h, z), (a, y + h, z)], GL)
                        b.box(u - 0.14, u + 0.14, y + s, y + h, -0.02, 0.3, ST, "steelwork", skip="stb")
                        if b.lod > 1: w = (u + v) / 2; b.box(w - 0.06, w + 0.06, y + s, y + h, 0.12, 0.3, ST, "steelwork", skip="stb"); b.box(u, v, y + s + 1.75, y + s + 1.83, 0.2, 0.3, ST, "steelwork", skip="sew")
                        elif not (k + j) % 1: b.f([(u, y + s + 1.75, 0.27), (v, y + s + 1.75, 0.27), (v, y + s + 1.85, 0.27), (u, y + s + 1.85, 0.27)], ST, "steelwork", (0, 0, -1))
        zn = TIERS[t + 1][0] if t + 1 < len(TIERS) else Z0
        b.f([(X0, top, zn), (X1, top, zn), (X1, top, zs), (X0, top, zs)], ROOF, "concrete", (0, 1, 0))
        rail = [(X0, zn), (X0, zs), (X1, zs), (X1, zn)]
        for (a, c), (d, e) in zip(rail, rail[1:]):
            b.box(min(a, d) - 0.12, max(a, d) + 0.12, top, top + 0.45, min(c, e) - 0.12, max(c, e) + 0.12, CON, "concrete")
            if not far:
                n = max(2, round((abs(d - a) + abs(e - c)) / 8))
                for yy in (0.8, 1.15): b.beam((a, top + yy, c), (d, top + yy, e), 0.07, 0.07, ST, "steelwork", caps=False)
                for k in range(n): p = lerp((a, c), (d, e), k / n); b.beam((p[0], top + 0.4, p[1]), (p[0], top + 1.15, p[1]), 0.06, 0.06, ST, "steelwork", caps=False)
        y0 = top
    # Plant on the terraces: louvred boxes and fat steel ducts turned down into the roof.
    for x0, x1, y, z0, z1 in ((-25, -16.5, 27.6, 24, 32), (12, 21, 41.4, 10, 18), (-25, -17, 55.2, -18, -4)):
        b.box(x0, x1, y, y + 2.7, z0, z1, ST2, "steelwork", tmat="steelwork")
        if not far:
            for k in range(6): b.box(x0 - 0.06, x1 + 0.06, y + 0.35 + 0.38 * k, y + 0.5 + 0.38 * k, z0 - 0.06, z1 + 0.06, dim(ST2, 0.62), "steelwork", skip="tb")
            for k in range(3): x = x0 + 1.6 + 2.6 * k; b.tube([(x, y + 2.7, z0 + 2), (x, y + 3.9, z0 + 2), (x, y + 4.2, z0 + 2.6), (x, y + 4.2, z1 - 1.5)], 0.55, ST, "steelwork", 10)


def columns(b):
    """The frame stands outside the walls: round concrete columns, their brackets cast on at every floor."""
    free = lambda x, z: not any(a - 1 < x < c + 1 and d - 1 < z < e + 1 for a, c, d, e, *_ in TOWERS); n = (5, 8, 14)[b.lod]
    S = [(x, z, (1 if x > 0 else -1, 0)) for z in (-31, -21, -10.8, 0, 10.8, 19, 31) for x in (X0 - 1.4, X1 + 1.4)] + [(x, z, (0, 1 if z > 0 else -1)) for x in (-21, -11, -1, 9, 18) for z in (Z0 - 1.4, Z1 + 1.4)]
    for x, z, (dx, dz) in S:
        if not free(x, z): continue
        t = tiertop(min(z, Z1)); b.lathe([(0.6, 0), (0.6, t)] if b.lod else [(0.6, 0), (0.6, t)], CON, "concrete", x, z, n)
        if not b.lod: continue
        for k in range(1, round(t / FL) + 1):
            y = FL * k; a, c = (x - 0.45 * (dx == 0) - (1.4 if dx > 0 else 0), x + 0.45 * (dx == 0) + (1.4 if dx < 0 else 0)), (z - 0.45 * (dz == 0) - (1.4 if dz > 0 else 0), z + 0.45 * (dz == 0) + (1.4 if dz < 0 else 0)); b.box(*a, y - 0.6, y + 0.1, *c, CON, "concrete", skip="")


def atrium(b):
    """The atrium over the terraces: glass in a cross-braced steel frame, and the barrel vault Paxton would have known."""
    (x0, x1), (z0, z1) = AX, AZ; cx, r = (x0 + x1) / 2, (x1 - x0) / 2; far = b.lod == 0; n = (6, 12, 18)[b.lod]; ns = (5, 12, 12)[b.lod]
    y1 = ATOP; P = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    for i in range(4):
        with b.seg(P[i], P[(i + 1) % 4]) as L:
            c = round(L / (3.83 if not far else 11)); f = 8 if not far else 3; b0 = 27.6
            for j in range(c):
                u, v = L * j / c, L * (j + 1) / c; w = P[i][1] + (P[(i + 1) % 4][1] - P[i][1]) * (j + 0.5) / c; base = tiertop(w) if i in (1, 3) else (tiertop(P[i][1] + 0.5) if i == 2 else 64)
                for k in range(f):
                    ya, yb = b0 + (y1 - b0) * k / f, b0 + (y1 - b0) * (k + 1) / f
                    if yb <= base + 0.1: continue
                    b.pane([(u, ya, 0), (v, ya, 0), (v, yb, 0), (u, yb, 0)], AT)
                    if not far: b.box(u, v, yb - 0.12, yb + 0.12, -0.16, 0, ST, "steelwork", skip="sew")
                if not far and base < 60: b.box(u - 0.14, u + 0.14, base, y1, -0.3, 0, ST, "steelwork", skip="stb")
    b.run(P, [(0, y1 - 0.5), (0.6, y1 - 0.4), (0.6, y1 + 0.4), (0, y1 + 0.5)], ST, "steelwork", closed=True)
    arc = [(cx - r * math.cos(PI * k / n), y1 + 0.4 + r * 0.95 * math.sin(PI * k / n)) for k in range(n + 1)]
    for j in range(ns):
        za, zb = z0 + (z1 - z0) * j / ns, z0 + (z1 - z0) * (j + 1) / ns
        for (xa, ya), (xb, yb) in zip(arc, arc[1:]):
            b.pane([(xa, ya, za), (xa, ya, zb), (xb, yb, zb), (xb, yb, za)], AT)
            if not far: b.beam((xa, ya, za), (xa, ya, zb), 0.1, 0.16, ST, "steelwork", up=(xa - cx, ya - y1, 0), caps=False, skip=(3,))
    for j in range(ns + 1):
        z = z0 + (z1 - z0) * j / ns; e = lambda p, o: (p[0] + o * (p[0] - cx) / r, p[1] + o * (p[1] - y1) / r, z)
        for p, q in zip(arc, arc[1:]): b.beam(e(p, 0.2), e(q, 0.2), 0.4, 0.4, ST, "steelwork", up=(0, 0, 1), caps=False, skip=())
    for z, l in ((z0, -1), (z1, 1)):
        for (xa, ya), (xb, yb) in zip(arc, arc[1:]): q = [(xb, y1 + 0.4, z), (xa, y1 + 0.4, z), (xa, ya, z), (xb, yb, z)]; q = [p for i, p in enumerate(q) if math.dist(p, q[i - 1]) > 1e-3]; b.f(q[::-1] if l < 0 else q, dim(AT, 0.45), "steelwork", (0, 0, l))
        if not far:
            for k in range(1, n): b.beam((arc[k][0], y1 + 0.4, z), (arc[k][0], arc[k][1], z), 0.12, 0.3, ST, "steelwork", up=(0, 0, 1), caps=False)
            for k in (0.33, 0.66): w = math.sqrt(1 - k * k) * r; b.beam((cx - w, y1 + 0.4 + k * r * 0.95, z), (cx + w, y1 + 0.4 + k * r * 0.95, z), 0.12, 0.3, ST, "steelwork", up=(0, 0, 1), caps=False)
    b.box(cx - 0.6, cx + 0.6, y1 + 0.4 + r * 0.95 + 0.2, y1 + 0.4 + r * 0.95 + 0.9, z0 - 0.3, z1 + 0.3, ST, "steelwork")


def tower(b, spec, idx):
    """A satellite tower, in a frame of its own: x along its outer face, -z outwards. Capsule-ended stairs in ribbed
    steel, a stack of toilet pods with porthole windows (or glass lifts climbing the face), ducts, a plant room, a crane."""
    x0, x1, z0, z1, h, side, kind = spec; far = b.lod == 0; n = (8, 18, 28)[b.lod]
    c = {"n": (x0, z1, 0), "s": (x1, z0, 180), "e": (x0, z0, 90), "w": (x1, z1, 270)}[side]; W, D = ((x1 - x0), (z1 - z0)) if side in "ns" else ((z1 - z0), (x1 - x0))
    with b.at(c[0], 0, c[1], c[2]):
        fl = lambda u: u if idx % 2 == 0 else W - u; core = 0.5 * W; q = lambda a, c_: tuple(sorted((fl(a), fl(c_))))
        ca, cb = q(0, core); b.box(ca, cb, 0, h - 7, -(D - 2.8), 0, ST2, "cladding", top=ROOF, tmat="concrete")
        # The stair: a round-nosed drum of pressed steel panels, a joint at every half landing.
        r = min(3.4, 0.24 * W, 0.42 * D); u = min(core + r + 0.3, W - r - 0.2); cx, cz = fl(u), -D * 0.52; pr = [(r, 0)]; step = FL; y = step
        b.lathe([(r, 0), (r, h + 1.5), (r - 0.5, h + 1.7), (0, h + 1.8)], ST, "cladding", cx, cz, n)
        if not far:
            while y < h:
                big = round(y / FL * 2) % 6 == 0; b.lathe([(r, y - 0.35), (r + 0.24, y - 0.28), (r + 0.24, y + 0.28), (r, y + 0.35)] if big else [(r + 0.05, y - 0.07), (r + 0.05, y + 0.07)], ST2 if big else dim(ST, 0.78), "steelwork", cx, cz, n); y += step
        # What hangs on the outer face.
        if kind == "pods":
            pa, pb = q(0.3, core - 0.2); m = (pa + pb) / 2; y = FL; w = pb - pa
            while y < h - 9:
                if far: b.box(pa, pb, y, y + 3.6, -D, -(D - 2.9), ST, "steelwork", skip="s"); y += FL; continue
                R = 0.55; pl = [(pa, -(D - 2.8)), (pa, -D + R), (pa + R * 0.3, -D + R * 0.3), (pa + R, -D), (pb - R, -D), (pb - R * 0.3, -D + R * 0.3), (pb, -D + R), (pb, -(D - 2.8))]
                b.prism(pl, y + 0.12, y + 3.5, ST, "cladding", bot=True, top=ST2, skip=(7,)); b.run(pl, [(0.0, y + 3.2), (0.09, y + 3.24), (0.09, y + 3.5)], ST2, "steelwork", caps=False)
                for f in (0.28, 0.72):
                    x = pa + w * f
                    g = 8 if b.lod == 1 else 16; C = [(x + 0.5 * math.cos(2 * PI * k / g), y + 1.95 + 0.5 * math.sin(2 * PI * k / g)) for k in range(g)]; C2 = [(x + 0.66 * math.cos(2 * PI * k / g), y + 1.95 + 0.66 * math.sin(2 * PI * k / g)) for k in range(g)]
                    b.f([(p, v, -D - 0.05) for p, v in C], DARK, "steelwork", (0, 0, -1))
                    for k in range(g): a, c_ = k, (k + 1) % g; b.f([(*C[a], -D - 0.09), (*C[c_], -D - 0.09), (*C2[c_], -D - 0.02), (*C2[a], -D - 0.02)], ST2, "steelwork", ((C2[a][0] - x) * 0.5, (C2[a][1] - y - 1.95) * 0.5, -1))
                y += FL
        else:
            for k in range(2):
                la, lb = q(0.5 + k * core / 2, core / 2 - 0.2 + k * core / 2); lift(b, la, lb, -D, -(D - 2.7), h - 6, 10 + (idx * 17 + k * 23) % 40)
        if W - (u + r) > 3.2: la, lb = q(u + r + 0.4, W - 0.3); lift(b, la, lb, -(D - 0.4), -(D - 3.2), h - 7, 20 + (idx * 13) % 30)
        # The plant room on top: a steel box in ribs, its louvres, and rails round the roof.
        b.box(0, W, h - 7, h, -(D - 1.4), 0, ST, "cladding", skip="", top=ROOF, tmat="concrete")
        if not far:
            m = round(W / 1.5)
            for k in range(m + 1): x = min(W, max(0, W * k / m)); b.box(x - 0.09, x + 0.09, h - 7, h + 0.15, -(D - 1.4) - 0.16, -(D - 1.4), ST2, "steelwork", skip="sb")
            for a_ in range(m):
                if a_ % 3 == 1: [b.f([(W * a_ / m + 0.12, h - 5.8 + 0.5 * j, -(D - 1.4) - 0.03), (W * (a_ + 1) / m - 0.12, h - 5.8 + 0.5 * j, -(D - 1.4) - 0.03), (W * (a_ + 1) / m - 0.12, h - 5.55 + 0.5 * j, -(D - 1.4) - 0.03), (W * a_ / m + 0.12, h - 5.55 + 0.5 * j, -(D - 1.4) - 0.03)], DARK, "steelwork", (0, 0, -1)) for j in range(8)]
            ring = [(0.1, -0.1), (0.1, -(D - 1.5)), (W - 0.1, -(D - 1.5)), (W - 0.1, -0.1)]
            for (a, c_), (d, e) in zip(ring, ring[1:]):
                for yy in (0.6, 1.1): b.beam((a, h + yy, c_), (d, h + yy, e), 0.06, 0.06, ST, "steelwork", caps=False)
                k2 = max(2, round((abs(d - a) + abs(e - c_)) / 5))
                for k in range(k2): p = lerp((a, c_), (d, e), k / k2); b.beam((p[0], h, p[1]), (p[0], h + 1.1, p[1]), 0.06, 0.06, ST, "steelwork", caps=False)
        # Ducts up the far end, bracketed every two floors, turning in over the block.
        for k in range(4):
            v = 1.4 + k * 1.6
            if v > D - 2: break
            t = h - 8.5 - k * 1.5; x = fl(W + 0.8); rr = 0.6
            b.tube([(x, 0, -v), (x, t - 0.9, -v), (x, t - 0.25, -v + 0.25), (x, t, -v + 0.9), (x, t, 4.0)] if not far else [(x, 0, -v), (x, t, -v), (x, t, 4.0)], rr, ST, "steelwork", (3, 8, 14)[b.lod])
            if not far:
                for y in range(9, int(t) - 2, 14): b.lathe([(rr + 0.07, y - 0.12), (rr + 0.07, y + 0.12)], ST2, "steelwork", x, -v, (0, 8, 14)[b.lod])
        # The blue maintenance crane: a slewing post, a lattice jib with its hook, and a counterweight.
        x = fl(W * 0.3); zc = -(D / 2 + 1.0) if side == "n" else -(D / 2 - 1.0); zt, zb = -(D + 4.0), 1.0; Y = h + 6.5
        if far: b.beam((x, h, zc), (x, h + 6, zc), 0.9, 0.9, BLUE, "steelwork", caps=False); b.beam((x, Y, zb), (x, Y, zt), 0.9, 1.0, BLUE, "steelwork"); return
        b.lathe([(0.8, h), (0.8, h + 0.4), (0.5, h + 0.5), (0.45, h + 5.6), (0.85, h + 5.7), (0.85, h + 6.0), (0, h + 6.05)], BLUE, "steelwork", x, zc, 12)
        m = 5 if b.lod == 1 else 12
        for dx, dy in ((-0.45, -0.4), (0.45, -0.4), (0, 0.45)): b.beam((x + dx, Y + dy, zb), (x + dx, Y + dy * (1 if dy > 0 else 0.7), zt), 0.13, 0.13, BLUE, "steelwork")
        for k in range(m):
            a, c_ = zb + (zt - zb) * k / m, zb + (zt - zb) * (k + 1) / m
            for s in (-1, 1): b.beam((x + s * 0.45, Y - 0.4, a), (x, Y + 0.45, (a + c_) / 2), 0.08, 0.08, BLUE, "steelwork", caps=False); b.beam((x, Y + 0.45, (a + c_) / 2), (x + s * 0.45, Y - 0.4, c_), 0.08, 0.08, BLUE, "steelwork", caps=False)
        b.beam((x, h + 2.8, zc - 0.4), (x, Y - 0.5, zc - 3.4), 0.25, 0.25, BLUE, "steelwork"); b.box(x - 1.0, x + 1.0, h + 5.7, h + 7.6, zb - 1.2, zb + 0.9, dim(BLUE, 0.85), "steelwork", skip="")
        b.beam((x, Y - 0.4, zt + 0.5), (x, Y - 3.4, zt + 0.5), 0.05, 0.05, DARK, "steelwork", caps=False); b.box(x - 0.25, x + 0.25, Y - 3.9, Y - 3.3, zt + 0.25, zt + 0.75, DARK, "steelwork", skip="")


def lift(b, a, c, z0, z1, top, y):
    """A lift on the open face: a braced steel guide, and its glass car stopped part way up."""
    if b.lod == 0: b.box(a, c, 0, top, z0, z1, mix(ST2, AT, 0.6), "steelwork", skip="sb"); return
    b.box(a, c, 0, top, z0 + 1.5, z1, dim(ST2, 0.7), "cladding", skip="sb")
    for x in (a + 0.1, c - 0.1): b.box(x - 0.1, x + 0.1, 0, top, z0 + 0.15, z0 + 0.4, ST, "steelwork", skip="b"); 
    k = 0.0
    while k < top - 1: b.box(a, c, k + FL - 0.3, k + FL, z0 + 0.1, z0 + 1.5, ST, "steelwork", skip="s"); b.beam((a + 0.1, k, z0 + 0.3), (c - 0.1, k + FL - 0.3, z0 + 0.3), 0.08, 0.08, ST, "steelwork", caps=False); k += FL
    P = rect(a + 0.3, c - 0.3, z0 - 0.05, z0 + 1.45)
    b.prism(P, y, y + 0.35, ST, "steelwork", bot=True); b.prism(P, y + 2.7, y + 3.1, ST, "steelwork", bot=True)
    for i in range(4):
        with b.seg(P[i], P[(i + 1) % 4]) as L: b.pane([(0, y + 0.35, 0), (L, y + 0.35, 0), (L, y + 2.7, 0), (0, y + 2.7, 0)], 0xBFD2DA)


def build(b):
    b.foot = 0; block(b); columns(b); atrium(b)
    for i, t in enumerate(TOWERS): tower(b, t, i)

if __name__ == "__main__":
    for l in (0, 1):
        b = B(NAME, l); build(b); b.write(TITLE + (", far" if l == 0 else ""), note="city_lloyds_building.py, with gen/london_1_kit.py")
