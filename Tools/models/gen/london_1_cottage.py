"""The cottages on the parks' lake islands, and Battersea Power Station's tube station.

A cottage is built once and fitted, side by side, to the size each route's data gives its island's buildings (the
`--<route>` bakes): every axis keeps its zero and is stretched to the bake's own extents."""
from london_1_kit import *
import london_1_kit as K

WALL, THATCH, RIDGE, TIMBER, BRICK, DOOR = 0xD6C7A2, 0xA08152, 0x7A6242, 0x4A3A2B, 0x95604B, 0x3D4A40


def walls(b, x0, x1, z0, z1, ops, sides="nesw", foot=-0.6, y=3.4, frame=2.2):
    """Limewashed walls in a dark timber frame, on a stone footing. `ops`: side -> openings, from its left end."""
    P = rect(x0, x1, z0, z1)
    for i, s in enumerate("nesw"):
        if s not in sides: continue
        with b.seg(P[i], P[(i + 1) % 4]) as L:
            o = ops.get(s, []); b.wall(0, L, foot, y - (0 if b.lod else 0.08), o, WALL, "render")
            if not b.lod: continue
            b.box(0, L, foot, 0.32, -0.07, 0, 0x8E877B, "rubble", skip="bs"); n = max(1, round(L / frame))
            b.box(0, L, y - 0.2, y, -0.06, 0, TIMBER, "timber", skip="ews")
            for k in range(n + 1):
                x = min(L - 0.1, max(0.1, L * k / n))
                if any(p.x - p.w / 2 - 0.16 < x < p.x + p.w / 2 + 0.16 for p in o): continue
                b.box(x - 0.09, x + 0.09, 0.32, y - 0.2, -0.06, 0, TIMBER, "timber", skip="stb")
                if b.lod > 1 and k < n and not any(L * k / n < p.x + p.w / 2 and p.x - p.w / 2 < L * (k + 1) / n for p in o): b.beam((x, 0.4, -0.02), (x + L / n * 0.8, y - 0.25, -0.02), 0.07, 0.14, TIMBER, "timber", up=(0, 0, 1), caps=False)


def roof(b, x0, x1, z0, z1, y, rise, along="x", gables="ab", over=0.8, valley=None):
    """A thick thatched roof with gables: a bound ridge cut in points, bargeboards, king posts. `valley`:
    where the far end meets another roof, its x at the eaves and at the ridge."""
    t = 0.42 if b.lod else 0.0
    with b.at(0, 0, 0, 0 if along == "x" else 90):              # in here the ridge always runs along x
        if along != "x": x0, x1, z0, z1 = z0, z1, -x1, -x0
        zc, h = (z0 + z1) / 2, (z1 - z0) / 2; sl = rise / h; e = over; X0, X1 = x0 - e, x1 + e
        xe = (lambda q: valley[0] + (valley[1] - valley[0]) * min(1, 1 - abs(q - zc) / (h + e))) if valley else lambda q: X1
        for s in (-1, 1):
            E, R = (y - e * sl, zc + s * (h + e)), (y + rise, zc); n = (0, h, s * rise)
            if not b.lod: b.f([(X0, E[0], E[1]), (xe(E[1]), E[0], E[1]), (xe(R[1]), R[0], R[1]), (X0, R[0], R[1])], THATCH, "thatch", n); continue
            m = 1 if b.lod == 1 else 3; prof = [(E[0] - 0.02, E[1] - s * 0.1), (E[0] - 0.05, E[1]), (E[0] + t * 0.55, E[1] + s * 0.03), (E[0] + t * 1.02, E[1] - s * 0.2)] + [(E[0] + (R[0] - E[0]) * v + t * (1.05 + (0.05 if v < 1 else 0)), E[1] + (zc - E[1]) * v) for v in [(k + 1) / m for k in range(m)]]
            for p, q in zip(prof, prof[1:]): b.f([(X0, *p), (xe(p[1]), *p), (xe(q[1]), *q), (X0, *q)], dim(THATCH, 0.8) if p[0] < E[0] + 0.1 else THATCH, "thatch", n if p[0] > E[0] + 0.1 else (0, 0.2, s))
            b.f([(X0, *prof[0]), (xe(prof[0][1]), *prof[0]), (xe(zc + s * h), y, zc + s * h), (X0, y, zc + s * h)], dim(TIMBER, 0.8), "timber", (0, -1, 0))
            for x, d in ((X0, -1), (X1, 1))[:1 if valley else 2]:
                b.f([(x, R[0], R[1])] + [(x, *p) for p in prof], dim(THATCH, 0.86), "thatch", (d, 0, 0))
                b.beam((x + d * 0.03, E[0] + 0.08, E[1] - s * 0.05), (x + d * 0.03, R[0] + 0.05, zc), 0.07, 0.3, dim(WALL, 1.02), "timber", up=(d, 0, 0), caps=False)
            c = [(X0 - 0.03, 0.0)]; k = max(2, round((X1 - X0) / (1.0 if b.lod == 1 else 0.6)) if x1 - x0 < 9 or b.lod > 1 else round((X1 - X0) / 1.9))            # the ridge's block, cut in points
            r0, z_ = R[0] + t * 1.05 + 0.12, zc
            d = lambda w: (r0 - w * sl * 0.98, zc + s * w)
            if valley: X1 = valley[1] - 0.6; k = 3 if b.lod == 1 else 5
            for i in range(k):
                u, v = X0 - 0.03 + (X1 - X0 + 0.06) * i / k, X0 - 0.03 + (X1 - X0 + 0.06) * (i + 1) / k
                b.f([(u, *d(0)), (v, *d(0)), (v, *d(0.62)), ((u + v) / 2, *d(0.95)), (u, *d(0.62))], RIDGE, "thatch", n)
        for x, d, g in ((x0, -1, "a"), (x1, 1, "b")):
            if g not in gables: continue
            k = 0 if b.lod else 0.08; b.f([(x, y - k, z0), (x, y - k, z1), (x, y + rise - k, zc)], WALL, "render", (d, 0, 0))
            if b.lod:
                b.beam((x + d * 0.03, y, zc), (x + d * 0.03, y + rise * 0.9, zc), 0.06, 0.16, TIMBER, "timber", up=(d, 0, 0), caps=False); b.beam((x + d * 0.03, y + rise * 0.42, z0 + h * 0.46), (x + d * 0.03, y + rise * 0.42, z1 - h * 0.46), 0.06, 0.16, TIMBER, "timber", up=(d, 0, 0), caps=False)
                for s in (-1, 1): b.beam((x + d * 0.03, y + 0.05, zc + s * h * 0.5), (x + d * 0.03, y + rise * 0.42, zc), 0.06, 0.13, TIMBER, "timber", up=(d, 0, 0), caps=False)
                b.lathe([(0.05, y + rise + 0.2), (0.05, y + rise + 1.0), (0.1, y + rise + 1.05), (0, y + rise + 1.35)], TIMBER, "timber", x + d * (e + 0.04), zc, 5)


def win(x, y=1.0, w=1.3, h=1.35, **k): return O(x, y, w, h, None, d=0.16, frame=0xE6E0D0, trim=0.1, tcol=TIMBER, bars=(1, 1), sill=True, **k)
def door(x, w=1.0): return O(x, 0.0, w, 2.15, None, d=0.18, fill=DOOR, trim=0.12, tcol=TIMBER, fmat="timber")


def porch(b, x, z, w, d, top=2.45):
    """Two rustic posts under a little thatched gable; `z` the wall it stands against."""
    with b.level(1): roof(b, x - w / 2, x + w / 2, z - d, z + 0.3, top, w * 0.42, along="z", gables="", over=0.3)
    b.box(x - w / 2 - 0.1, x + w / 2 + 0.1, -0.6, 0.05, z - d - 0.1, z, 0x8E877B, "rubble", skip="bs")
    for s in (-1, 1): b.beam((x + s * (w / 2 - 0.08), 0.05, z - d + 0.1), (x + s * (w / 2 - 0.08), top + 0.1, z - d + 0.1), 0.15, 0.15, TIMBER, "timber", up=(0, 0, 1), caps=False)
    b.f([(x - w / 2, top, z - d + 0.05), (x + w / 2, top, z - d + 0.05), (x, top + w * 0.42, z - d + 0.05)], WALL, "render", (0, 0, -1))


def lantern(b, x, y, z):
    if b.lod: b.cbox(x, z, 0.2, 0.2, y - 0.18, y + 0.14, 0xFFE2A8, "plain", skip=""); b.lathe([(0.17, y + 0.14), (0, y + 0.3)], TIMBER, "plain", x, z, 4); b.beam((x, y + 0.2, z), (x, y + 0.2, z + 0.32), 0.05, 0.05, TIMBER, "plain")
    b.halo((x, y, z), 0.9, 0xFFD890, "halo-1.2")


def dormer(b, x, z, y, w=1.5, d=2.0):
    """An eyebrow window under the thatch, facing north."""
    b.wall(x - w / 2, x + w / 2, y, y + 1.15, [O(x, y + 0.12, w * 0.66, 0.85, None, d=0.1, frame=0xE6E0D0, bars=(1, 0))], WALL, "render", z=z)
    for s in (-1, 1): b.f([(x + s * w / 2, y, z), (x + s * w / 2, y + 1.15, z), (x + s * w / 2, y + 1.15, z + 1.3)], WALL, "render", (s, 0, 0))
    q = [(-1.0, 0.95), (-0.5, 1.38), (0.0, 1.5), (0.5, 1.38), (1.0, 0.95)]
    for (u, a), (v, c) in zip(q, q[1:]):
        s = w * 0.68; b.f([(x + u * s, y + a, z - 0.35), (x + v * s, y + c, z - 0.35), (x + v * s * 0.7, y + c + 0.75, z + d), (x + u * s * 0.7, y + a + 0.75, z + d)], THATCH, "thatch", (0, 1, -0.3)); b.f([(x + u * s, y + a, z - 0.35), (x + v * s, y + c, z - 0.35), (x + v * s, y + c - 0.22, z - 0.35), (x + u * s, y + a - 0.22, z - 0.35)], dim(THATCH, 0.75), "thatch", (0, 0, -1))


def stack(b, x, z, y1, w=1.3, d=0.9): b.chimney(x, z, w, d, 0 if b.lod == 0 else 5.0, y1, BRICK, "brickwork", 2)


def duck(b):
    """Duck Island's cottage in St James's Park: a long range with a second gabled one behind its east half."""
    b.foot = 0; f = b.lod
    n = [win(x) for x in ((2.5, 6.0, 11.0, 14.4, 21.2, 25.0, 32.0, 36.5, 41.5))] + ([door(17.6, 1.2), door(28.6)] if f else [])
    walls(b, -22.6, 22.6, -6.3, 0.0, {"n": n, "e": [win(1.8), win(4.4)] if f else [], "w": [win(3.1)] if f else [], "s": [win(x) for x in (25.0, 30.0, 35.0, 41.0)] + [door(38)]}, frame=3.8 if f == 1 else 1.8)
    walls(b, 3.6, 22.6, 0.0, 6.25, {"e": [win(1.8), win(4.4)] if f else [], "s": [win(x) for x in (2.2, 6.0, 13.0, 16.8)] + [door(9.5)], "w": [win(3.1)] if f else []}, sides="esw", frame=3.8 if f == 1 else 1.8)
    roof(b, -22.6, 22.6, -6.3, 0.0, 3.4, 5.2); roof(b, 3.6, 22.6, 0.0, 6.25, 3.4, 5.2)
    if f:
        b.f([(3.0, 2.95, 0.0), (23.3, 2.95, 0.0), (23.3, 3.6, 0.55), (3.0, 3.6, 0.55)], 0x6A6F74, "lead-roof", (0, 1, 0))
        for x in (-17.5, 1.5, 9.0, 16.5): dormer(b, x, -6.2, 4.15)
        for x in (8.0, 18.0):
            with b.at(0, 0, 0, 180): dormer(b, -x, -6.15, 4.15)
    stack(b, -12.7, -2.8, 11.3); stack(b, 12.5, -2.8, 10.6)
    if f: porch(b, -5.0, -6.3, 2.6, 1.55)
    lantern(b, -4.0755, 2.2, -7.6646)


def small(b):
    """The smaller island house: a cottage of one room and a cross wing."""
    b.foot = 0; f = b.lod
    walls(b, -3.5, 0.5, -2.65, 0.6, {"n": [win(0.9, w=0.95), door(2.7, 0.95)], "w": [win(1.6, w=1.0)] if f else [], "s": [win(2.2, w=1.0)] if f else []}, sides="nsw", frame=1.35)
    walls(b, 0.5, 3.5, -2.65, 2.65, {"n": [win(1.5, w=1.35)], "e": [win(1.6, w=1.0), win(3.7, w=1.0)] if f else [], "s": [win(1.5, w=1.1)], "w": [win(1.0, w=0.9)] if f else []}, frame=1.35)
    roof(b, -3.5, 0.5, -2.65, 0.6, 3.4, 2.1, gables="a", valley=(0.05, 2.0)); roof(b, 0.5, 3.5, -2.65, 2.65, 3.4, 2.35, along="z")
    stack(b, -2.0, -1.0, 8.18, 0.9, 0.7)
    if f: porch(b, -0.8, -2.65, 1.5, 1.05, 2.3)
    lantern(b, 0.13, 2.2, -4.0301)


SIZES = {"duck-island-cottage": {"": (55.16127, 15.661377, (-23.4161, 23.4161, -8.2646, 7.0646)), "clapham": (55.12854, 15.6521, (-23.4027, 23.4027, -8.2608, 7.0608)), "hydepark": (55.137329, 15.654572, (-23.4063, 23.4063, -8.2618, 7.0618)), "regents": (55.099854, 15.643921, (-23.3909, 23.3909, -8.2576, 7.0576))},
         "island-cottage-5": {"": (3.421021, 6.575256, (-4.3, 4.3, -4.6301, 3.4301)), "clapham": (3.418945, 6.571289, (-4.3, 4.3, -4.6285, 3.4285)), "hydepark": (3.419495, 6.572296, (-4.3, 4.3, -4.6289, 3.4289)), "regents": (6.567444, 3.41748, (-4.3, 4.3, -4.5, 3.3))}}
SPOT = {"duck-island-cottage": ((-4.0755, -7.6646), (-4.07, -7.6576)), "island-cottage-5": ((0.13, -4.0301), (0.13, -3.9))}


def write(build, name, title, lods):
    for route, (w, d, X) in SIZES[name].items():
        for l in lods:
            b = K.B(name + ("--" + route if route else ""), l); build(b)
            V = [p for prt in b.parts for m, G in prt["groups"].items() if not m.startswith("halo") for f in G for p in (c[0] for c in f)]
            lo, hi = [min(v[i] for v in V) for i in range(3)], [max(v[i] for v in V) for i in range(3)]
            sx = lambda v: v * (X[1] / hi[0] if v > 0 else X[0] / lo[0]); sz = lambda v: v * (X[3] / hi[2] if v > 0 else X[2] / lo[2]); sp = SPOT[name][route == "regents"]
            for prt in b.parts:
                for m, G in prt["groups"].items():
                    for i, f in enumerate(G): G[i] = [((sp[0], c[0][1], sp[1]) if m.startswith("halo") else (sx(c[0][0]), c[0][1], sz(c[0][2])), *c[1:]) for c in f]
            b.write(f"a lake island's cottage, at the size of the island's small buildings in the map's data ({w} × {d} m)" + (", far" if l == 0 else ", detailed" if l == 2 else ""))


def duck_island(name, title, lods): write(duck, name, title, lods)
def island_5(name, title, lods): write(small, name, title, lods)


def tube(b):
    """Battersea Power Station's tube station: a low pavilion, glazed all round under a deep canopy with a planted roof."""
    far = b.lod == 0; b.foot = -0.6; WH, ST, MT = 0xE3DFD3, 0xC2BBAF, 0x4E555B
    base = [(8.47, 19.38), (8.47, -18.15), (-12.89, -15.0), (-3.37, 21.11)]; slab = [(7.67, 18.68), (7.67, -17.23), (-11.88, -14.34), (-2.78, 20.21)]; up = [(4.87, 16.26), (4.87, -13.98), (-8.38, -12.03), (-0.71, 17.08)]; gl = [(5.3, 16.7), (5.3, -11.3), (-6.95, -9.5), (-1.1, 17.5)]
    cw = lambda P: P[::-1]                                       # clockwise from above, so a wall's outside is outside
    b.prism(base, -0.6, 0.18, ST, "granite")
    if not far: b.run(cw(base), [(0, 0.02), (0.45, 0.02), (0.45, -0.6)], dim(ST, 0.92), "granite", closed=True)
    # The canopy: a shadow gap, a bright fascia, a slatted soffit with its lights, and the planted roof behind an upstand.
    b.f([(x, 5.1, z) for x, z in slab], 0xCFC8B6, "timber", (0, -1, 0)); b.run(cw(slab), [(0, 5.1), (0.04, 5.12), (0.04, 5.95), (-0.06, 6.0), (-0.06, 6.14), (-0.5, 6.14), (-0.5, 6.0)] if not far else [(0, 5.1), (0, 6.1), (-0.5, 6.1)], WH, "aluminium", closed=True)
    b.f([(x, 6.0, z) for x, z in slab], 0x8A8880, "gravelled", (0, 1, 0)); b.run(cw(up), [(0, 6.0), (0, 6.62), (0.06, 6.62), (0.06, 6.74), (-0.3, 6.74), (-0.3, 6.6)] if not far else [(0, 6.0), (0, 6.74), (-0.3, 6.7)], WH, "aluminium", closed=True)
    b.f([(x, 6.62, z) for x, z in up], 0x7C8456, "plain", (0, 1, 0))
    if not far:
        for i in range(4):                                       # joints in the fascia, slats in the soffit
            with b.seg(cw(slab)[i], cw(slab)[(i + 1) % 4]) as L:
                m = round(L / 1.5)
                for k in range(1, m): x = L * k / m; b.box(x - 0.015, x + 0.015, 5.14, 5.93, -0.05, -0.03, 0x8C8A82, "plain", skip="stb")
        z = -13.9
        while z < 19.6:
            def cut(z_):
                xs = []
                for (ax, az), (cx, cz) in zip(slab, slab[1:] + slab[:1]):
                    if (az - z_) * (cz - z_) < 0: xs.append(ax + (cx - ax) * (z_ - az) / (cz - az))
                return min(xs), max(xs)
            x0, x1 = cut(z); b.box(x0 + 0.25, x1 - 0.2, 5.0, 5.1, z - 0.05, z + 0.05, 0xB49A72, "timber", skip="tew"); z += 0.9 if b.lod == 1 else 0.45
        r = random.Random(4)
        for _ in range(60 if b.lod == 1 else 150):               # sedum in clumps
            u, v = 0.08 + 0.84 * r.random(), 0.06 + 0.88 * r.random(); p = lerp(lerp(up[0], up[1], u), lerp(up[3], up[2], u), v)
            if -13 < p[1] < 1.4 and -3.8 < p[0] < 4 or (p[0] > -1.8 and p[1] > 1.4 and p[0] < 3.2): continue
            s = 0.22 + 0.3 * r.random(); b.lathe([(s, 6.6), (s * 0.7, 6.6 + s * 0.45), (0, 6.6 + s * 0.6)], (0x6E8048, 0x8C7A4C, 0x7F9156)[r.randrange(3)], "plain", *p, 6)
    # The glass walls under it: storey-high panes between slim fins, doors in the entrance's end.
    G = cw(gl)
    for i in range(4):
        with b.seg(G[i], G[(i + 1) % 4]) as L:
            south = G[i][1] < -8 and G[(i + 1) % 4][1] < -8; n = max(1, round(L / (3.0 if not far else 9)))
            if not far: b.box(0, L, 0.18, 0.42, -0.08, 0.08, 0x5A5F63, "aluminium", skip="bew")
            b.box(0, L, 4.55, 5.1, -0.12, 0.12, MT, "aluminium", skip="tew")
            for k in range(n):
                x0, x1 = L * k / n, L * (k + 1) / n
                if south and not far and 1 <= k < n - 1:          # open doorways to the ticket hall
                    b.box(x0 + 0.06, x1 - 0.06, 2.75, 2.95, -0.1, 0.1, MT, "aluminium", skip="ew"); b.pane([(x0, 2.95, 0), (x1, 2.95, 0), (x1, 4.55, 0), (x0, 4.55, 0)], 0xB4C8D0); b.f([(x0, 0.18, 0.5), (x1, 0.18, 0.5), (x1, 2.75, 0.5), (x0, 2.75, 0.5)], 0x4A4640, "plain", (0, 0, -1)); b.f([(x0 + 0.5, 2.5, 0.48), (x1 - 0.5, 2.5, 0.48), (x1 - 0.5, 2.62, 0.48), (x0 + 0.5, 2.62, 0.48)], 0xF3E7CE, "glow", (0, 0, -1)); continue
                b.pane([(x0, 0.42 if not far else 0.18, 0), (x1, 0.42 if not far else 0.18, 0), (x1, 4.55, 0), (x0, 4.55, 0)], (0xB4C8D0, 0xA8BEC8, 0xBED0D6)[(k * 7 + i) % 3])
                if not far: b.box(x0 + 0.05, x1 - 0.05, 2.78, 2.86, -0.05, 0.05, MT, "aluminium", skip="ew")
            if not far:
                for k in range(n + 1): x = L * k / n; b.box(x - 0.04, x + 0.04, 0.18, 4.55, -0.2, 0.1, MT, "aluminium", skip="tb")
    for x, z in [(6.6, 17.7), (6.6, 11.5), (6.6, 5.3), (6.6, -0.9), (6.6, -7.1), (6.6, -13.3), (6.6, -16.1), (0.6, -15.1), (-5.4, -14.2), (-10.4, -13.45), (-8.9, -7.0), (-7.3, -0.6), (-5.4, 6.0), (-3.7, 12.5), (-2.0, 19.0)]:
        b.lathe([(0.15, 0.18), (0.15, 5.1)] if b.lod < 2 else [(0.24, 0.18), (0.24, 0.24), (0.15, 0.26), (0.15, 4.96), (0.22, 5.0), (0.22, 5.1)], WH, "aluminium", x, z, (5, 14, 20)[b.lod])
    # The lantern over the escalators, and the small roof lights.
    lan = rect(-3.21, 3.47, -12.58, 0.93); n = 6 if not far else 1
    b.run(lan, [(0.12, 6.6), (0.12, 6.95), (0, 7.0)], MT, "aluminium", closed=True)
    for k in range(n):
        z0, z1 = -12.58 + 13.51 * k / n, -12.58 + 13.51 * (k + 1) / n
        b.pane([(-3.21, 7.0, z0), (-3.21, 7.0, z1), (-2.6, 7.95, z1), (-2.6, 7.95, z0)], 0x9FB8C6); b.pane([(3.47, 7.0, z1), (3.47, 7.0, z0), (2.86, 7.95, z0), (2.86, 7.95, z1)], 0x9FB8C6)
        for x0, x1 in ((-2.6, 0.13), (0.13, 2.86)): b.pane([(x0, 7.95, z1), (x1, 7.95, z1), (x1, 7.95, z0), (x0, 7.95, z0)], 0xA9C0CC)
        if not far:
            for z in ((z0,) if k < n - 1 else (z0, z1)): [b.beam(p, q, 0.1, 0.09, MT, "aluminium", caps=False) for p, q in (((-3.21, 7.0, z), (-2.6, 8.0, z)), ((-2.6, 8.0, z), (2.86, 8.0, z)), ((2.86, 8.0, z), (3.47, 7.0, z)))]
    for z, s in ((-12.58, -1), (0.93, 1)): q = [(3.47, 7.0, z), (-3.21, 7.0, z), (-2.6, 7.95, z), (2.86, 7.95, z)]; b.pane(q if s < 0 else [q[1], q[0], q[3], q[2]], 0x9FB8C6)
    for k in range(4):
        for x in (-0.9 + 0.45 * k, 1.5 + 0.45 * k):
            z = 3.3 + 3.6 * k
            if x > 3.0 or z > 15: continue
            b.cbox(x, z, 1.4, 1.4, 6.6, 6.85, MT, "aluminium", skip="bt"); b.pane([(x - 0.68, 6.86, z + 0.68), (x + 0.68, 6.86, z + 0.68), (x + 0.68, 6.86, z - 0.68), (x - 0.68, 6.86, z - 0.68)], 0xA9C0CC)
    # What the signs stand on, the totem, and the lights in the canopy.
    for x, y1, z in ((-2.1, 8.1, -15.9), (-9.7, 7.2, -5.7), (7.35, 7.2, -8.2)): b.cbox(x, z, 0.12, 0.12, 6.0, y1, MT, "aluminium")
    b.cbox(9.2, -24.2, 0.75, 0.75, -0.6, 0.06, ST, "granite"); b.cbox(9.2, -24.2, 0.17, 0.17, 0.05, 6.2, 0x353A40, "aluminium"); b.cbox(9.2, -24.2, 0.36, 0.36, 0.05, 0.12, 0x353A40, "aluminium") if not far else None
    for x, z in ((-6.8865, -12.3496), (-1.7627, -13.1061), (3.3611, -13.8627)):
        b.box(x - 0.8, x + 0.8, 4.96, 5.05, z - 0.8, z + 0.8, 0xF3E7CE, "glow", skip="t"); b.halo((x, 4.7, z), 1.4, 0xFFE6B8, "halo-1.3")
    if not far:                                                  # benches and bollards on the paving
        for z in (4.0, 9.0, 14.0):
            b.box(7.2, 7.75, 0.52, 0.62, z - 1.1, z + 1.1, 0xA98A5E, "timber", skip=""); [b.box(7.28, 7.67, 0.18, 0.52, z + s * 0.85 - 0.05, z + s * 0.85 + 0.05, MT, "aluminium", skip="tb") for s in (-1, 1)]
        for k in range(6): x = -10.6 + 3.55 * k; z = -15.0 - (x + 12.89) * 3.15 / 21.36 + 0.5; b.lathe([(0.1, 0.18), (0.1, 1.05), (0.07, 1.12), (0, 1.13)], 0x8E9498, "aluminium", x, z, 10)
