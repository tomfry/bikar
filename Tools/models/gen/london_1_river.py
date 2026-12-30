"""County Hall, Trafalgar Square with Nelson's Column and the National Gallery, and HMS Belfast."""
from london_1_kit import *
from london_1_arches import wall, STONE, PALE, SOOT, LEAD, SLATE

TILE, GRAN = 0x8E4B38, 0xA9A59C


def county_hall(b):
    """Knott's river front: a granite base, a colonnade round a crescent, a steep tiled roof with its chimneys and fleche."""
    b.thrift = True; b.foot = 0; S, D = 0xD5CDBB, 0xE0D9C9; R = 93.2; CZ = -14.7 - R; n = 19
    arc = lambda r, m: [(r * math.sin(t), CZ + r * math.cos(t)) for t in [math.asin(45.0 / R) * (2 * k / m - 1) for k in range(m + 1)]]
    base = dict(arch="round", d=0.45, bars=(1, 1) if b.lod > 1 else (0, 0)); pr = dict(d=0.35, sill=True)
    rows = [(6.0, 3.3, 1.7, dict(d=0.35, trim=0.22, sill=True, hood="tri" if b.lod else None, alt=dict(hood="flat" if b.lod else None))), (11.2, 2.6, 1.6, pr), (15.6, 2.4, 1.6, dict(d=0.35)), (19.6, 1.9, 1.5, dict(d=0.35))]
    bk = dict(d=0.35)
    plain = [(6.0, 3.3, 1.7, bk), (11.2, 2.6, 1.6, bk), (15.6, 2.4, 1.6, bk), (19.6, 1.9, 1.5, bk)]
    if b.lod == 0:                      # far: one tall pane stands for two floors
        rows = plain = [(6.0, 7.8, 2.0, dict(d=0.3)), (15.6, 5.9, 2.0, dict(d=0.3))]
    J = [0.3 + 0.75 * k for k in range(6)]; bay = 5.1 if b.lod else 9.5
    def side(a, c, rows, m=0.0):
        with b.seg(a, c) as L:
            k = max(1, round((L - 2 * m) / bay)); ops = [O(m + (L - 2 * m) * (i + 0.5) / k, 0.6, 2.2, 3.7, **base) for i in range(k)]
            wall(b, 0, L, -1, 5.0, ops if b.lod else [], GRAN, 0, J if b.lod > 1 else J[1::2], "granite", 0.05)
            xs = b.facade(L, 5.0, 24.0, bay, rows, S, margin=m)
            if b.lod: b.run([(0, 0), (L, 0)], [(0, 4.8), (0.28, 4.9), (0.32, 5.2), (0, 5.35)], D, caps=False); b.run([(0, 0), (L, 0)], [(0, 18.6), (0.14, 18.65), (0.18, 18.85), (0, 18.95)], D, caps=False)
            return xs
    X, Z = 101.0, 25.0
    A = [(-X, -Z), (-X + 17, -Z), (-X + 17, -Z + 1.2), (-45.0, -Z + 1.2)]; B_ = [(-p, q) for p, q in A[::-1]]
    # Pavilions at the ends stand forward of the wings between them and the crescent.
    for W in (A, B_):
        for i in (0, 1, 2):
            if math.dist(W[i], W[i + 1]) > 2: side(W[i], W[i + 1], rows, 0.8)
            else:
                with b.seg(W[i], W[i + 1]) as L: b.wall(0, L, -1, 24, [], S)
    for a, c, r in (((X, -Z), (X, Z), rows), ((X, Z), (-X, Z), plain), ((-X, Z), (-X, -Z), rows)): side(a, c, r, 0.8)
    if b.lod:
        for sx in (-1, 1):
            for x in (sx * (X - 0.7), sx * (X - 16.3)): b.pilaster(x, -Z, 5.3, 18.4, 1.1, D, "tuscan", 0.3)
            for z in (-Z + 0.8, Z - 0.8):
                with b.at(yaw=90 * sx): b.pilaster(sx * z, -X, 5.3, 18.4, 1.1, D, "tuscan", 0.3)
    # The crescent: an arcaded granite base, columns before a recessed wall, and rounded returns.
    ins, out = arc(R + 3.4, n), arc(R - 1.2, n)
    for i in range(n):
        with b.seg(out[i], out[i + 1]) as L: wall(b, 0, L, -1, 5.0, [O(L / 2, -0.2, 2.6, 4.2, "round", d=0.7, fill="glass", bars=(1, 1) if b.lod > 1 else (0, 0), trim=0.0)], GRAN, 0, J if b.lod > 1 else J[1::2], "granite", 0.05)
        if b.lod or i % 2 == 0:
            j = i + 1 if b.lod else min(n, i + 2)
            with b.seg(ins[i], ins[j]) as L: b.facade(L, 5.0, 21.0, 4.6, [(5.6, 3.9, 2.0, dict(d=0.3, trim=0.22, sill=False)), (11.0, 2.9, 1.7, pr), (15.8, 2.4, 1.7, pr)] if b.lod else [(5.6, 12.6, 2.4, dict(d=0.2))], dim(S, 0.92), n=1 if b.lod else 2)
    b.f([(x, 5.0, z) for x, z in out] + [(x, 5.0, z) for x, z in ins[::-1]], D, "moulded", (0, 1, 0))
    for sx in (-1, 1):
        e = sorted([out[0 if sx < 0 else -1], ins[0 if sx < 0 else -1], (sx * 45, -Z + 1.2)], key=lambda p: p[1])
        b.f([(sx * 45, y, z) for y, z in ((-1, -Z), (24, -Z), (24, -10), (-1, -10))], S, "portland", (-sx, 0, 0))
    b.run(out, [(0, 4.7), (0.25, 4.85), (0.3, 5.1), (0, 5.15)], D, caps=False)
    m = 20 if b.lod else 10; T = math.asin(42.0 / R)
    for k in range(m):
        t = T * (2 * k / (m - 1) - 1); b.column(R * math.sin(t), CZ + R * math.cos(t), 5.0, 16.0, 0.82, "ionic", D, sides=(5, 9, 14)[b.lod])
    if b.lod: b.balustrade(arc(R - 0.75, 10), 5.02, 1.05, D, bay=9, step=0.9 if b.lod == 1 else 0.7)
    ent = arc(R - 0.95, n); b.f([(x, 21.0, z) for x, z in ent] + [(x, 21.0, z) for x, z in ins[::-1]], S, "moulded", (0, -1, 0)); b.run(ent, [(0, 21.0), (0, 24.0)], S, "portland", caps=False)
    if b.lod: b.run(ent, [(0, 22.0), (0.12, 22.05), (0.12, 22.25), (0, 22.3)], D, caps=False)
    # Cornice, parapet, and the roofs.
    P = [*A, *[(x, z) for x, z in ent[1:-1]], *B_, (X, Z), (-X, Z)]
    b.cornice(P, 24.0, 1.6, 0.7, D, True, dent=0.9 if b.lod else 0)
    Q = offset(P, -0.7); b.run(Q, [(0, 25.6), (0, 27.0), (-0.4, 27.0), (-0.4, 25.6)], S, "portland", closed=True); b.flat(P, 25.62, SOOT)
    for sx in (-1, 1):
        x0, x1 = sorted((sx * 98.5, sx * 46)); b.hip(x0, x1, -21.5, 21.5, 26.0, 11.0, 12.5, TILE, "tile-roof", 0x7A4030)
        for k in range(7 if b.lod else 0):
            x = x0 + 9.5 + (x1 - x0 - 19) * k / 6; b.dormer(x, 27.2, -19.7, 2.2, 2.2, 4.0, D, TILE, "tile-roof")
            with b.at(yaw=180): b.dormer(-x, 27.2, -19.7, 2.2, 2.2, 4.0, D, TILE, "tile-roof")
        with b.at(yaw=90 * sx):
            for k in range(5 if b.lod else 0): b.dormer(sx * (-12 + 6 * k), 27.2, -96.2, 2.2, 2.2, 4.0, D, TILE, "tile-roof") if True else None
        for x, z in ((x0 + 9, 9), (x0 + 9, -9), (x1 - 9, 9), (x1 - 9, -9), ((x0 + x1) / 2, 8)): b.chimney(x, z, 4.4, 1.8, 30, 40.2, D, "portland", pots=(3, 3, 5)[b.lod])
    b.hip(-47.5, 47.5, -8.2, 21.5, 26.0, 10.2, 0.0, TILE, "tile-roof", 0x7A4030)
    if b.lod:
        for k in range(12): b.dormer(-41.2 + 7.5 * k, 27.4, -6.2, 2.2, 2.2, 3.6, D, TILE, "tile-roof")
        with b.at(yaw=180):
            for k in range(12): b.dormer(-41.2 + 7.5 * k, 27.4, -19.4, 2.2, 2.2, 3.6, D, TILE, "tile-roof")
    for x in (-30, 30): b.chimney(x, 10.5, 5.0, 2.0, 31, 41.0, D, "portland", pots=(3, 4, 5)[b.lod])
    # The copper fleche over the middle, and the flag on it.
    CU = 0x7FA693; k8 = dict(sides=8, a0=PI / 8, a1=2 * PI + PI / 8, flat=True); b.cbox(0, 6.65, 5.0, 5.0, 33, 37.0, CU, "lead-roof")
    b.lathe([(2.5, 37.0), (2.5, 37.4), (1.9, 37.6), (1.9, 40.2), (2.3, 40.4), (2.2, 40.8), (1.2, 42.4), (0.5, 43.8), (0.15, 44.6)], CU, "lead-roof", 0, 6.65, **k8)
    if b.lod:
        for k in range(8): a = PI / 4 * k; c, s = math.cos(a), math.sin(a); b.beam((1.80 * c, 37.8, 6.65 + 1.80 * s), (1.80 * c, 40.0, 6.65 + 1.80 * s), 0.9, 0.08, 0x3A4C46, "lead-roof", up=(c, 0, s))
    b.flag(0, 38, 45, 9.6, 4.6, 2.5)


# Trafalgar Square's kerb along the south, where the traffic comes round it: x, z.
KERB = [(-52, 7.6), (-51, 8.4), (-26.7, 17.0), (1, 21.0), (9.4, 20.6), (29, 15.6), (45, 11.2), (50.5, 7.4), (52, 3.0)]


def square_paving():
    """Trafalgar Square's floor, kerb to kerb: York stone in fields between darker granite bands, one grid of quads (so
    nothing overlaps) on the ground wherever it lies (`drape`), its edge down into it. Each is (corners, colour, the way it faces)."""
    def south(x):
        for (x0, z0), (x1, z1) in zip(KERB, KERB[1:]):
            if x <= x1: return z0 + (z1 - z0) * (x - x0) / (x1 - x0)
        return KERB[-1][1]
    bands = [(-52, -51.2), (-39.3, -38.7), (-13.3, -12.7), (12.7, 13.3), (38.7, 39.3), (51.2, 52)]; xs = sorted({x for b in bands for x in b} | {x for x, _ in KERB}); zs = [-66.4, -46.3, -45.7, -14.9, -14.3, 6.7, 7.3, 21.0]
    for x0, x1 in zip(xs, xs[1:]):
        s0, s1 = south(x0), south(x1); xm = (x0 + x1) / 2; column = sum(xm > b[1] for b in bands); dark = any(b[0] < xm < b[1] for b in bands)
        for j, (z0, z1) in enumerate(zip(zs, zs[1:])):
            q = [(x0, 0.17, z0), (x0, 0.17, max(z0, min(z1, s0))), (x1, 0.17, max(z0, min(z1, s1))), (x1, 0.17, z0)]
            if max(q[1][2], q[2][2]) - z0 > 0.01: yield q, 0x999183 if dark or j % 2 else 0xBAB1A0 if (column + j // 2) % 2 else 0xB4AB9A, (0, 1, 0)
        yield [(x0, 0.17, s0), (x0, -0.4, s0), (x1, -0.4, s1), (x1, 0.17, s1)], 0x8C8577, (0, 0, 1)
    for x in (-52, 52):
        for z0, z1 in zip(zs, zs[1:]):
            if z0 < south(x): z1 = min(z1, south(x)); yield [(x, 0.17, z0), (x, -0.4, z0), (x, -0.4, z1), (x, 0.17, z1)], 0x8C8577, (x, 0, 0)


def trafalgar(b):
    """Nelson's Column among its lions and fountains, and the National Gallery's front along the north side, laid out as they
    stand: the square's own axis (it's turned 14.8 degrees west of north in the map), its plinths and fountains, the terrace's
    wall and the gallery's front all at their surveyed distances from the column."""
    b.fine = (3, None, 9)[b.lod]; b.foot = -0.2; G, P2, BR = 0xABA394, 0xB4AC9B, 0x3A3A33
    for w, y0, y1 in ((17.0, -0.5, 0.1), (15.6, 0.1, 0.6), (14.4, 0.6, 1.1), (13.0, 1.1, 2.1)): b.cbox(0, 0, w, w, y0, y1, G, "granite")
    b.cbox(0, 0, 8.4, 8.4, 2.1, 10.3, P2, "granite", skip="tb"); Q = rect(-4.2, 4.2, -4.2, 4.2)
    b.run(Q, [(0.5, 2.1), (0.5, 2.8), (0.12, 3.3), (0, 3.4)], P2, closed=True); b.cornice(Q, 9.9, 1.2, 0.55, P2, True); b.flat(Q, 11.1, P2, "moulded"); b.cbox(0, 0, 6.0, 6.0, 11.1, 11.5, P2, "granite")
    # The four bronze reliefs: men at the guns, from Nelson's battles.
    for k in range(4):
        with b.at(yaw=90 * k):
            b.box(-3.1, 3.1, 4.0, 8.1, -4.34, -4.2, BR, "bronze", skip="s")
            if b.lod:
                for u, v, p, q in ((-3.1, 3.1, 7.95, 8.2), (-3.1, 3.1, 3.9, 4.1), (-3.2, -3.0, 3.9, 8.2), (3.0, 3.2, 3.9, 8.2)): b.box(u, v, p, q, -4.44, -4.34, dim(BR, 1.25), "bronze", skip="s")
                for i in range(5 if b.lod == 1 else 7):
                    m = 5 if b.lod == 1 else 7
                    with b.at(-2.6 + 5.2 * i / (m - 1), 4.15 + 0.5 * (i * 37 % 3 == 0), -4.36, 20 * (i % 3 - 1), (1, 1, 0.4), 0, 14 * (i % 3 - 1)): b.fine = 4 if b.lod == 1 else 7; b.figure(0, 0, 0, 0, 2.3 - 0.2 * (i % 3), dim(BR, 1.1 + 0.1 * (i % 2)), "bronze", robe=False, coat=True, arms=((0.15, 0.1 * (i % 3) - 0.1, 0.1), (0.2, 0.12 - 0.1 * (i % 2), 0.1)))
                    b.fine = (3, None, 9)[b.lod]
    n = (7, 20, 28)[b.lod]; F = (0, 20, 24)[b.lod]
    b.lathe([(2.5, 11.5), (2.55, 11.9), (2.3, 12.2), (2.35, 12.5), (2.0, 12.8)], P2, "moulded", sides=n)
    if b.lod:
        prof = [(1.95, 12.8), (1.9, 26), (1.78, 38), (1.68, 44.2)]
        for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
            for k in range(F):
                q = [2 * PI * (k + v) / F for v in (0, 0.22, 0.61, 1.0)]; e = [1, 1, 0.93, 1]
                for i in range(3): c0, s0, c1, s1 = math.cos(q[i]) * e[i], math.sin(q[i]) * e[i], math.cos(q[i + 1]) * e[i + 1], math.sin(q[i + 1]) * e[i + 1]; b.f([(r0 * c0, y0, r0 * s0), (r0 * c1, y0, r0 * s1), (r1 * c1, y1, r1 * s1), (r1 * c0, y1, r1 * s0)], dim(P2, 0.85 if i else 1), "granite", (c0 + c1, 0, s0 + s1))
    else: b.lathe([(1.95, 12.8), (1.68, 44.2)], P2, "granite", sides=n)
    # The capital, cast from old guns: bronze acanthus and scrolls, and the square abacus Nelson stands on.
    b.lathe([(1.68, 44.2), (1.85, 44.4), (1.68, 44.6), (1.72, 46.2), (2.15, 47.0), (2.2, 47.3)], BR, "bronze", sides=n)
    if b.lod:
        for tier, (ya, hh, ro, w) in enumerate(((44.6, 1.25, 2.35, 0.42), (45.4, 1.35, 2.6, 0.4))):
            for k in range(8):
                a = 2 * PI * (k + tier / 2) / 8; c, s = math.cos(a), math.sin(a)
                L = [(1.74, ya, w), (1.9, ya + hh * 0.7, w * 1.15), (ro, ya + hh, w * 0.7), (ro + 0.1, ya + hh * 0.78, w * 0.3)]
                Rr = [[(r * c - e * v * s, y, r * s + e * v * c) for e in (-1, 1)] for r, y, v in L]
                for u, v in zip(Rr, Rr[1:]): b.f([u[0], u[1], v[1], v[0]], dim(BR, 1.15), "bronze", (c, 0.2, s)); b.f([u[0], u[1], v[1], v[0]], dim(BR, 0.8), "bronze", (-c, -0.2, -s))
        for k in range(4): a = PI / 4 + PI / 2 * k; c, s = math.cos(a), math.sin(a); b.tube([(1.8 * c, 46.0, 1.8 * s), (2.5 * c, 46.8, 2.5 * s), (2.95 * c, 47.1, 2.95 * s), (2.9 * c, 46.7, 2.9 * s)], [0.18, 0.22, 0.25, 0.1], dim(BR, 1.1), "bronze", 6)
    b.cbox(0, 0, 5.0, 5.0, 47.3, 47.7, BR, "bronze", skip=""); b.cbox(0, 0, 5.4, 5.4, 47.7, 48.1, BR, "bronze", skip=""); b.lathe([(1.3, 48.1), (1.25, 48.3), (1.0, 48.5), (0.95, 49.0), (1.1, 49.2), (1.05, 49.3)], P2, "granite", sides=n)
    # Nelson, 5.3 m, facing Whitehall (+z), his empty right sleeve pinned across, his sword at his left.
    b.figure(0, 49.3, 0, 180, 4.45, 0xA79E8C, "moulded", robe=False, coat=True, hat="bicorne", arms=((0.0, -0.06, 0.1), (0.1, -0.3, 0.06)))
    if b.lod: b.tube([(0.62, 51.4, 0.15), (0.85, 49.35, 0.5)], 0.05, 0x8F8676, "moulded", 5); b.lathe([(0.35, 49.3), (0.3, 50.0), (0.0, 50.1)], 0xA79E8C, "moulded", -0.5, -0.5, 8)
    # Landseer's lions, looking outwards from their granite pedestals.
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.cbox(sx * 5.3, sz * 6.6, 3.4, 6.8, 2.1, 3.5, P2, "granite") if b.lod else b.cbox(sx * 5.3, sz * 6.6, 3.4, 6.8, 2.1, 3.7, P2, "granite")
            if b.lod: q = rect(sx * 5.3 - 1.7, sx * 5.3 + 1.7, sz * 6.6 - 3.4, sz * 6.6 + 3.4); b.run(q, [(0, 3.3), (0.14, 3.4), (0.14, 3.65), (0, 3.7)], P2, closed=True); b.flat(q, 3.7, P2, "moulded")
            b.lion(sx * 5.3, 3.7, sz * 6.7, 0 if sz < 0 else 180, 6.1, BR)
    # Lutyens's fountains: a wide quatrefoil basin, 28 m across, a pedestal with a shallow bowl, bronze tritons, and jets.
    for sx in (-1, 1):
        b.part(f"stand-fountain-{'left' if sx < 0 else 'right'}", (sx * 25.5, 0, -33.2))
        with b.at(0, 0.35, 0):          # its water over the paving, which climbs under it
            x, z = sx * 25.5, -33.2; m = (6, 22, 24)[b.lod]; f = (12, 48, 64)[b.lod]
            q = [(x + r * math.cos(a), z + r * math.sin(a)) for r, a in ((11.7 + 2.3 * math.cos(8 * PI * k / f), 2 * PI * k / f) for k in range(f))]
            b.run(q, [(0, -1.0), (0, 0.35), (0.15, 0.45), (0.15, 0.75), (0, 0.82), (-0.7, 0.82), (-0.75, 0.35)], P2, "granite", closed=True)
            w = offset(q, -0.73); b.f([(u, 0.42, v) for u, v in w], 0x5E8FA0, "water", (0, 1, 0)) if b.lod == 0 else [b.f([(x, 0.42, z), (*w[i][:1], 0.42, w[i][1]), (w[i - 1][0], 0.42, w[i - 1][1])], 0x5E8FA0, "water", (0, 1, 0)) for i in range(f)]
            b.lathe([(1.5, 0.3), (1.5, 0.8), (1.15, 1.1), (0.95, 1.8), (1.25, 2.2), (2.7, 2.62), (3.0, 2.8), (3.0, 3.0), (2.85, 3.02), (2.75, 2.92)], P2, "granite", x, z, m); b.flat(circle(x, z, 2.78, m), 2.93, 0x7FB0C0, "water")
            b.lathe([(0.55, 2.9), (0.42, 3.4), (0.6, 3.7), (0.0, 3.8)], P2, "granite", x, z, m // 2)
            J = 0xEAF6FF
            b.lathe([(0.05, 3.7), (0.16, 6.6), (0.03, 7.1)] if b.lod == 0 else [(0.05, 3.7), (0.07, 5.5), (0.16, 6.6), (0.03, 7.1)], J, "glow-1.5", x, z, (3, 8, 12)[b.lod])
            for k in range(8 if b.lod else 0):
                a = PI / 8 + PI / 4 * k; c, s = math.cos(a), math.sin(a); L = [(5.6 - 2.6 * t, 0.55 + 6.2 * t * (1 - t) + 2.2 * t * t, 0) for t in [i / (2, 5, 7)[b.lod] for i in range((3, 6, 8)[b.lod])]]
                b.tube([(x + r * c, y, z + r * s) for r, y, _ in L], [0.02, *[0.03 + 0.008 * i for i in range(len(L) - 2)], 0.075], J, "glow-1.5", 4, caps=False)
                if b.lod and k % 2 == 0:
                    a += PI / 8; c, s = math.cos(a), math.sin(a)
                    with b.at(x + 7.6 * c, 0.42, z + 7.6 * s, math.degrees(math.atan2(c, -s))): b.tube([(0, 0.0, 0.9), (0, 0.15, 0.4), (0, 0.4, 0.0), (0, 0.95, -0.1)], [0.12, 0.25, 0.28, 0.22], 0x4E6A5C, "bronze", 7); b.ball((0, 1.25, -0.12), (0.15, 0.19, 0.16), 0x4E6A5C, "bronze", 7, 4); b.tube([(0.2, 0.9, -0.1), (0.5, 0.75, -0.35), (0.3, 1.1, -0.6)], 0.08, 0x4E6A5C, "bronze", 5); b.tube([(-0.2, 0.9, -0.1), (-0.5, 0.7, -0.2), (-0.6, 0.35, -0.45)], 0.08, 0x4E6A5C, "bronze", 5); b.ball((0, 0.12, -0.45), (0.28, 0.2, 0.5), 0x4E6A5C, "bronze", 7, 4)
    b.body()
    # The corner plinths: George IV's horse, Havelock and Napier standing, and the fourth plinth's blue cockerel.
    for i, (x, z) in enumerate(((40.6, -58.2), (-40.3, -58.2), (40.4, -10.0), (-39.7, -10.0))):
        b.part(f"stand-plinth-{i + 1}", (x, 0, z)); big = z < -20; b.cbox(x, z, 4.6, 4.6 + 1.2 * big, -0.2, 0.8, G, "granite"); w, d = 3.4, 3.4 + 1.2 * big; q = rect(x - w / 2, x + w / 2, z - d / 2, z + d / 2)
        b.prism(q, 0.8, 5.6, P2, "granite", cap=False); b.run(q, [(0.35, 0.8), (0.35, 1.2), (0, 1.6)], P2, closed=True); b.cornice(q, 5.4, 0.7, 0.36, P2, True); b.flat(q, 6.1, P2, "moulded")
        if i == 0: b.horse(x, 6.1, z + 0.15, 180, 3.0, 0x44463C, rider=0x44463C)
        elif i == 1: cockerel(b, x, 6.1, z)
        else: b.figure(x, 6.1, z, 180, 3.3, 0x44463C, "bronze", robe=False, coat=True, arms=((0.08, -0.25, 0.1), (0.14, -0.12, 0.16)))
    b.body()
    # Charles I, on his island at the head of Whitehall.
    c = 50.1; x = 6.5; b.cbox(x, c, 4.0, 5.0, -0.2, 1.0, G, "granite"); q = rect(x - 1.15, x + 1.15, c - 1.8, c + 1.8); b.prism(q, 1.0, 4.2, P2, "portland", cap=False); b.run(q, [(0.3, 1.0), (0.3, 1.3), (0, 1.7)], P2, closed=True); b.cornice(q, 4.0, 0.7, 0.3, P2, True); b.flat(q, 4.7, P2, "moulded")
    b.horse(x, 4.7, c + 0.1, 180, 2.7, 0x4A4A3E, rider=0x4A4A3E)
    # Lamps: a cast standard with a lantern at each of the square's old lights.
    for x, z in ((-46, -44), (46, -44), (-46, -20), (46, -20), (-18, 9), (18, 9)):
        I = 0x1E2124; b.part(f"stand-lamp-{'w' if x < 0 else 'e'}{abs(z)}", (x, 0, z)); b.lathe([(0.34, 0), (0.1, 1.5), (0.1, 5.95)] if b.lod == 0 else [(0.34, 0), (0.34, 0.5), (0.2, 0.75), (0.16, 1.3), (0.1, 1.5), (0.07, 5.6), (0.14, 5.7), (0.1, 5.95)], I, "painted-iron", x, z, (3, 8, 10)[b.lod]); b.lathe([(0.12, 5.95), (0.24, 6.1), (0.33, 6.75), (0.2, 6.95)], 0xFFE2A8, "glow-1.5", x, z, (4, 8, 14)[b.lod])
        b.lod and b.lathe([(0.36, 6.75), (0.3, 6.95), (0.1, 7.15), (0.0, 7.45)], I, "painted-iron", x, z, (4, 8, 14)[b.lod]); b.halo((x, 7, z), 0.9, 0xFFC878, "halo-1.7")
        if b.lod: b.tube([(x - 0.45, 5.4, z), (x + 0.45, 5.4, z)], 0.035, I, "painted-iron", 5)
    b.body()
    for pts, col, look in square_paving(): b.f(pts, col, "drape", look)
    # The north terrace with its balustrade and the steps down into the square.
    b.box(-52, 52, -3, 2.4, -101, -66.4, G, "granite", skip="bn")
    for i in range(12 if b.lod else 4):
        m = 12 if b.lod else 4; y = 2.4 - 2.6 * i / m; z = -66.4 + 6.4 * i / m; b.box(-10, 10, -0.6, y - 2.6 / m + 2.6 / m * 0, z, z + 6.4 / m, dim(P2, 0.97 + 0.03 * (i % 2)), "granite", skip="bn")
    for sx in (-1, 1): b.balustrade([(sx * 11.2, -66.6), (sx * 51.8, -66.6)] if sx > 0 else [(-51.8, -66.6), (-11.2, -66.6)], 2.4, 1.2, P2, bay=8, step=(2.4, 0.7, 0.5)[b.lod]); b.box(sx * 10, sx * 11.2, -1, 3.2, -66.4, -60.2, P2, "granite", skip="b")
    with b.at(0, 2.4, 0): gallery(b)


def cockerel(b, x, y, z):
    C = 0x2C8FE0; m = "aluminium"; n = (5, 10, 18)[b.lod]
    with b.at(x, y, z, 160):
        b.tube([(0, 1.35, 1.0), (0, 1.5, 0.6), (0, 1.45, 0.0), (0, 1.75, -0.55), (0, 2.4, -0.75), (0, 2.75, -0.8)], [(0.2, 0.3), (0.42, 0.5), (0.52, 0.62), (0.42, 0.5), (0.2, 0.24), (0.18, 0.2)], C, m, n)
        b.ball((0, 2.85, -0.85), (0.19, 0.22, 0.24), C, m, n); b.tube([(0, 2.85, -1.02), (0, 2.76, -1.32)], [0.09, 0.015], C, m, 5)
        b.prism_x([(-0.68, 3.0), (-0.8, 3.38), (-0.9, 3.12), (-1.0, 3.32), (-1.08, 2.98)], 0.045, C, m) if hasattr(b, "prism_x") else [b.ball((0, 3.08 + 0.06 * (k == 1), -0.72 - 0.13 * k), (0.045, 0.2, 0.1), C, m, 6, 4) for k in range(3)]
        b.ball((0, 2.55, -1.05), (0.05, 0.16, 0.08), C, m, 6, 4)
        for k in range(7 if b.lod else 4):
            a = -0.5 + k * (1.0 / (6 if b.lod else 3)); s = 0.16 * (k % 3 - 1); b.tube([(s, 1.55, 0.85), (s * 1.6, 2.4 + a * 0.5, 1.35), (s * 2.0, 2.65 + a, 1.75 + 0.15 * abs(a)), (s * 2.2, 2.2 + a * 1.3, 2.15)], [(0.1, 0.16), (0.09, 0.19), (0.08, 0.17), (0.02, 0.04)], dim(C, 0.9 + 0.05 * (k % 3)), m, 5)
        for sx in (-1, 1):
            b.ball((sx * 0.47, 1.55, 0.15), (0.12, 0.42, 0.68), dim(C, 0.93), m, n, 5); b.tube([(sx * 0.2, 1.0, 0.05), (sx * 0.2, 0.55, 0.12), (sx * 0.2, 0.05, 0.02)], [0.19, 0.08, 0.07], C, m, 6)
            for a in (-0.35, 0, 0.35): b.tube([(sx * 0.2, 0.06, 0.02), (sx * 0.2 + 0.36 * math.sin(a), 0.04, -0.36 * math.cos(a))], [0.06, 0.03], C, m, 4)


def gallery(b):
    """Wilkins's long front: a portico under a dome, pilastered wings, pepperpot turrets."""
    S, D = 0xBBB3A2, 0xC4BCAC; b.soot = (6.6, 17.2); b.reveal = 0.64
    F = 102.0; X = 71.0; BACK = 124.0        # its front from the column, half its length, how far back the model goes
    with b.at(yaw=180):                                   # the front faces the square, +z
        z = F
        rows = [(8.6, 6.4, 1.9, dict(d=0.3, trim=0.24 if b.lod else 0, sill=True, alt=dict(fill=dim(S, 0.86), fmat="portland", hood="tri" if b.lod else None))), (2.6, 3.2, 1.9, dict(d=0.35, trim=0.0, sill=True))]
        for a, c in ((-X, -14.4), (14.4, X)):
            with b.at(a, 0, z):
                k = 13; xs = b.facade(c - a, -1, 18.2, 4.4, rows, S, n=k if b.lod else 8)
                for i in range(k + 1):
                    if b.lod or i % 2 == 0: b.pilaster(min(c - a - 0.5, max(0.5, (c - a) * i / k)), 0, 7.6, 10.4, 0.85, D, "corinthian", 0.25)
                b.run([(0, 0), (c - a, 0)], [(0, 6.6), (0.25, 6.7), (0.3, 7.2), (0, 7.4)], D, caps=False); b.run([(0, 0), (c - a, 0)], [(0.12, -1), (0.12, 1.4), (0, 1.6)], dim(S, 0.9), "portland", caps=False)
        b.wall(-14.4, 14.4, -1, 18.2, [O(0, 2.6, 2.8, 5.6, d=0.5, fill=0x3B2C22, trim=0.4, hood="tri" if b.lod else None)] + [O(s * x, 3.4, 1.9, 4.2, d=0.35, trim=0.24) for s in (-1, 1) for x in (6, 11)], dim(S, 0.92), z=z)
        # The portico: eight Corinthian columns on a tall podium, with stairs either side.
        zp = F - 7.4; b.box(-15, 15, -3, 2.6, zp, z, S, "portland", skip="bs")
    with b.at(yaw=180):
        for x, zc in [(-12.0 + 24.0 * k / 7, F - 5.8) for k in range(8)] + [(s * 12.0, F - 2.3) for s in (-1, 1)]: b.column(x, zc, 2.6, 12.4, 0.66, "corinthian", D, sides=(5, 12, 20)[b.lod])
        b.box(-14, 14, 15.0, 16.6, F - 6.7, F, D, "portland", skip="s"); b.cornice([(-14, F), (-14, F - 6.7), (14, F - 6.7), (14, F)], 16.3, 0.95, 0.55, D, dent=0.55, caps=False); b.pediment(-14, 14, 17.25, 3.4, F - 6.7, 13.0, D, SLATE, out=0.55)
        for s in (-1, 1): b.box(s * 13.5, s * 14.6, -3, 3.6, F - 8.2, F - 7.3, D, "portland")
    # The rest of the block, its entablature and its roofs.
    for a, c in (((X, -F), (X, -BACK)), ((X, -BACK), (-X, -BACK)), ((-X, -BACK), (-X, -F))):
        with b.seg(c, a) as L: b.facade(L, -1, 18.2, 6.6 if b.lod else 14, [(8.6, 5.6, 1.8, dict(d=0.25, fill=dim(S, 0.85), fmat="portland")), (2.6, 3.0, 1.8, dict(d=0.25))], dim(S, 0.95)) if True else None
    P = rect(-X, X, -BACK, -F); b.cornice(P, 18.0, 1.1, 0.6, D, True); b.flat(P, 19.0, SOOT)
    for s in (-1, 1): b.balustrade([(s * (X - 0.4), -F - 0.4), (s * 15.5, -F - 0.4)][::-s], 19.05, 1.2, D, bay=8.6, step=0.95 if b.lod == 1 else 0.8)
    for x0, x1 in ((3 - X, -16), (16, X - 3)): b.hip(x0, x1, 3 - BACK, -F - 3, 19.2, 2.4, 8, SLATE, "slate-roof"); b.box(x0 + 9, x1 - 9, 20.9, 22.4, -F - 13, -F - 9, 0x9FB2BC, "plain", skip="b")
    n = (8, 20, 32)[b.lod]
    b.box(-9, 9, 19, 20.4, -F - 19, -F - 1.5, D, "portland", skip="b")
    b.lathe([(6.2, 20.4), (6.2, 21.0), (5.6, 21.2), (5.6, 23.8), (6.2, 24.1), (6.2, 24.5)], D, "portland", 0, -F - 10.5, n)
    if b.lod:
        for k in range(12): a = 2 * PI * k / 12; b.lathe([(0.24, 21.1), (0.2, 23.8)], D, "moulded", 6.0 * math.cos(a), -F - 10.5 + 6.0 * math.sin(a), 7)
        for k in range(12):
            a = 360 * (k + 0.5) / 12
            with b.at(0, 0, -F - 10.5, a): b.box(-0.55, 0.55, 21.5, 23.3, -5.66, -5.4, 0x39434B, "plain", skip="sb")
    b.lathe([(5.4, 24.5), (5.3, 25.4), (4.7, 26.9), (3.4, 28.1), (1.6, 28.8), (1.0, 28.9)], 0x7F8B92, "lead-roof", 0, -F - 10.5, n); b.lathe([(1.0, 28.8), (0.85, 29.0), (0.85, 30.2), (1.1, 30.35), (0.7, 30.6), (0.15, 31.0), (0.0, 31.6)], D, "moulded", 0, -F - 10.5, n // 2)
    for x in (-50, 50):
        b.cbox(x, -F - 10.5, 6.0, 6.0, 19, 20.6, D, "portland"); b.lathe([(2.6, 20.6), (2.6, 20.9), (2.2, 21.0), (2.2, 23.6), (2.7, 23.9), (2.7, 24.2)], D, "moulded", x, -F - 10.5, n // 2); b.lathe([(2.5, 24.2), (2.45, 24.9), (1.9, 25.9), (0.9, 26.5), (0.3, 26.8), (0.0, 27.5)], 0x7F8B92, "lead-roof", x, -F - 10.5, n // 2)
        if b.lod:
            for k in range(8): a = 2 * PI * k / 8; b.lathe([(0.2, 20.9), (0.17, 23.7)], D, "moulded", x + 2.45 * math.cos(a), -F - 10.5 + 2.45 * math.sin(a), 6)


def belfast(b):
    """The cruiser, bow north-west (-z): her disruptive greys, four triple turrets, tripod masts and raked funnels."""
    b.worn = set(); A, M, K, L_ = 0x8C97A0, 0x66737F, 0x3F4A55, 0xAEB9C2; DK = 0x7C6E5A; BL = 0x17191C
    pl = "plating"
    HB = [(-93.0, 0.15), (-88, 1.7), (-82, 3.6), (-74, 5.6), (-66, 7.1), (-55, 8.6), (-45, 9.3), (-20, 9.6), (20, 9.6), (55, 9.3), (72, 8.3), (84, 6.6), (90, 4.6), (92.4, 2.6), (93.0, 0.2)]
    YD = [(-93, 9.6), (-82, 9.0), (-66, 8.3), (-45, 7.6), (0, 7.2), (55, 7.0), (93, 7.0)]
    def ip(T, z):
        for (a, u), (c, v) in zip(T, T[1:]):
            if z <= c: return u + (v - u) * (z - a) / (c - a)
        return T[-1][1]
    def half(z, y):
        t = min(1, max(0, (y + 1.5) / (ip(YD, z) + 1.5))); w = ip(HB, z); f = 0.42 if z < -45 else 0.0
        k = max(0, (-45 - z) / 48) if z < 0 else max(0, (z - 60) / 33); return max(0.12, w * (1 - (1 - t) ** 1.4 * (0.62 if z < 0 else 0.35) * k ** 0.6))
    # Her sides in bands bounded by raked lines, so the paint's edges are the plates' edges.
    r = random.Random(12)
    for sx in (-1, 1):
        zs = [-93.0]
        while zs[-1] < 90: zs.append(zs[-1] + (r.uniform(4.0, 7.0) if b.lod else 14))
        zs[-1] = 93.0; sl = [0] + [r.uniform(-0.45, 0.45) for _ in zs[1:-1]] + [0]; sp = [r.uniform(1.5, 5.0) for _ in zs]; cs = [[A, M, L_, K][(i * 7 + (sx > 0) * 2) % 4] for i in range(len(zs))]
        def P(i, y): z = min(93, max(-93, zs[i] + sl[i] * (y - 3) * (0 if i in (0, len(zs) - 1) else 1))); return (sx * half(z, y), y, z)
        def nm(p): e = 0.4; z = p[2]; d = (half(min(93, z + e), p[1]) - half(max(-93, z - e), p[1])) / (2 * e); dy = (half(z, p[1] + e) - half(z, p[1] - e)) / (2 * e); return (sx, -dy, -d)
        for i in range(len(zs) - 1):
            grp = i // 2; c0, c1 = [A, M, L_, K][(grp * 3 + (sx > 0)) % 4], [M, L_, K, A][(grp * 3 + (sx > 0) + (grp % 3 == 0)) % 4]
            d0, d1 = ip(YD, zs[i]), ip(YD, zs[i + 1]); lv = [((-1.5, -1.5), (-0.4, -0.4), 0x4A2A26), ((-0.4, -0.4), (0.0, 0.0), BL), ((0.0, 0.0), (sp[i], sp[i + 1]), c0), ((sp[i], sp[i + 1]), (d0, d1), c1)]
            for (a, c), (e, f), col in lv:
                q = [P(i, a), P(i + 1, c), P(i + 1, f), P(i, e)]; b.f(q, col, pl, (sx, 0, 0), nrm=[nm(v) for v in q])
        if b.lod:
            for z in [-70 + 3.2 * k for k in range(46 if b.lod > 1 else 0)]:                  # scuttles
                if abs((z // 3.2) % 5) < 4: h = half(z, 5.2); b.f([(sx * (h + 0.03), 5.2 + 0.2 * math.sin(2 * PI * k / 8), z + 0.2 * math.cos(2 * PI * k / 8)) for k in range(8)], BL, "plain", (sx, 0, 0))
            b.tube([(sx * (half(-80, 6.3) + 0.1), 6.6, -80), (sx * (half(-80, 5) + 0.18), 4.9, -80)], 0.16, K, pl, 6); b.tube([(sx * (half(-81, 4.7) + 0.15), 4.75, -81.0), (sx * (half(-79, 4.7) + 0.15), 4.75, -79.0)], 0.16, K, pl, 6)
    N = 34 if b.lod else 14; dk = [-92.9 + 185.8 * k / N for k in range(N + 1)]
    for z0, z1 in zip(dk, dk[1:]):
        h0, h1, y0, y1 = half(z0, 99), half(z1, 99), ip(YD, z0), ip(YD, z1); b.f([(-h0, y0, z0), (h0, y0, z0), (h1, y1, z1), (-h1, y1, z1)], DK if abs(z0) < 80 else 0x565C60, "hatch-boards" if abs(z0) < 80 else pl, (0, 1, 0))
        if b.lod:
            for sx in (-1, 1):
                b.beam((sx * h0, y0 + 0.08, z0), (sx * h1, y1 + 0.08, z1), 0.14, 0.16, K, pl, caps=False)
                for h in ((1.0,) if b.lod == 1 else (0.4, 0.7, 1.0)): b.beam((sx * (h0 - 0.12), y0 + h, z0), (sx * (h1 - 0.12), y1 + h, z1), 0.04, 0.04, L_, pl, caps=False, skip=(0,) if b.lod == 1 else ())
                for q in range(2 if b.lod == 1 else 3): t = q / (2 if b.lod == 1 else 3); w = lerp((sx * (h0 - 0.12), y0, z0), (sx * (h1 - 0.12), y1, z1), t); b.beam(w, (w[0], w[1] + 1.0, w[2]), 0.05, 0.05, L_, pl, caps=False)
    def house(x0, x1, y0, y1, z0, z1, c, cut=1.2, ports=True):
        """A superstructure block: its corners cut, a coaming round its top, doors and scuttles."""
        k = cut; Q = [(x0 + k, z0), (x1 - k, z0), (x1, z0 + k), (x1, z1 - k), (x1 - k, z1), (x0 + k, z1), (x0, z1 - k), (x0, z0 + k)] if b.lod else rect(x0, x1, z0, z1)
        for i in range(len(Q)):
            a, d = Q[i], Q[(i + 1) % len(Q)]; cc = [c, c, M, c, A, c, K, c][i % 8] if b.lod else c
            b.f([(a[0], y0, a[1]), (d[0], y0, d[1]), (d[0], y1, d[1]), (a[0], y1, a[1])], cc, pl, (d[1] - a[1], 0, a[0] - d[0]))
        b.flat(Q, y1, 0x5B6166, pl)
        if not b.lod: return
        b.run(Q, [(0, y1 - 0.12), (0.14, y1 - 0.1), (0.14, y1), (0, y1 + 0.02)], dim(c, 0.9), pl, closed=True); q = offset(Q, 0.05); m = len(q)
        for i in range(m):
            a, d = q[i], q[(i + 1) % m]; l = math.dist(a, d)
            if l < 1.5: continue
            b.beam((a[0], y1 + 1.0, a[1]), (d[0], y1 + 1.0, d[1]), 0.04, 0.04, L_, pl, caps=False)
            for t in range(max(2, int(l / 2.4)) + 1): t /= max(2, int(l / 2.4)); p = lerp(a, d, t); b.beam((p[0], y1, p[1]), (p[0], y1 + 1.0, p[1]), 0.045, 0.045, L_, pl, caps=False)
            if ports:
                with b.seg(Q[i], Q[(i + 1) % len(Q)]) as L:
                    for t in range(int(L / 2.2)):
                        x = (t + 0.5) * L / int(L / 2.2); y = y1 - 1.1
                        if t % 4 == 2: b.box(x - 0.42, x + 0.42, y0 + 0.2, y0 + 2.1, -0.07, 0, dim(c, 0.8), pl, skip="sb")
                        else: b.f([(x + 0.19 * math.cos(2 * PI * k / 8), y + 0.19 * math.sin(2 * PI * k / 8), -0.03) for k in range(8)], BL, "plain", (0, 0, -1))
    house(-7, 7, 7.0, 10.6, -36, -18, A); house(-6.2, 6.2, 10.6, 13.4, -35, -19.5, L_); house(-5, 5, 13.4, 15.6, -34.5, -25.5, A, 1.6)
    # The bridge: a band of glass under its roof, wings either side, and the 6-inch director above.
    house(-5, 5, 15.6, 17.4, -34.5, -26, L_, 1.8, ports=False); b.box(-9.0, 9.0, 15.4, 15.6, -30.5, -28.0, M, pl, skip="")
    for a, c in (((-3.2, -34.55), (3.2, -34.55)), ((3.2, -34.55), (5.05, -32.7)), ((5.05, -32.7), (5.05, -29.5)), ((-5.05, -29.5), (-5.05, -32.7)), ((-5.05, -32.7), (-3.2, -34.55))):
        with b.seg(a, c) as L:
            m = max(1, round(L / 1.05)) if b.lod else 1
            for k in range(m): b.box(L * k / m + 0.07, L * (k + 1) / m - 0.07, 16.2, 17.0, -0.05, 0, 0x26343E, "plain", skip="sb")
    n = (8, 14, 24)[b.lod]
    def director(y, z, s=1.0):
        b.lathe([(1.5 * s, y - 1.2), (1.5 * s, y), (2.1 * s, y + 0.1), (2.2 * s, y + 1.5), (1.6 * s, y + 2.1), (0, y + 2.2)], A, pl, 0, z, n); b.tube([(-3.2 * s, y + 1.2, z), (3.2 * s, y + 1.2, z)], 0.28 * s, M, pl, (5, 8, 12)[b.lod])
    director(18.4, -29.5); director(14.0, 34.5, 0.9)
    house(-6, 6, 7.0, 9.9, 18, 38, A); house(-4.6, 4.6, 9.9, 12.5, 20, 37, L_); house(-3, 3, 12.5, 13.6, 31.5, 37, A, 0.8, ports=False)
    house(-5.6, 5.6, 7.2, 9.8, -18, 18, M, 0.6); house(-3.6, 3.6, 9.8, 12.2, -12, -3, A, 0.8); house(-3.6, 3.6, 9.8, 12.2, 9.5, 18, A, 0.8)
    # Funnels, raked, with a black cap, a grating and a steam pipe up the fore side.
    for z in (-7.7, 14.3):
        rake = 0.13; FY = [(9.8, 2.85), (10.6, 2.65), (20.2, 2.6)]; e = 0.78
        with b.at(0, 0, z + 1.5, 0, (e, 1, 1)):
            C = lambda y: (y - 9.8) * rake - 1.4
            b.tube([(0, y, C(y)) for y in (9.8, 14.0, 20.3)], [2.75, 2.65, 2.6], A, pl, n, caps=False, up=(0, 0, 1)); b.tube([(0, 20.3, C(20.3)), (0, 23.3, C(23.3))], [2.63, 2.63], BL, pl, n, caps=False, up=(0, 0, 1)); b.tube([(0, 23.1, C(23.1)), (0, 23.4, C(23.4))], [2.78, 2.78], BL, pl, n, caps=False, up=(0, 0, 1))
            b.f([(2.6 * math.cos(2 * PI * k / n), 23.15, C(23.15) + 2.6 * math.sin(2 * PI * k / n)) for k in range(n)], 0x0C0D0E, "plain", (0, 1, 0))
            if b.lod:
                b.tube([(0, 23.4, C(23.4) - 2.75), (0, 23.4, C(23.4) - 2.72)], [0.02, 0.02], BL, pl, 4) if False else None
                for dx in (-0.5, 0.5): b.tube([(dx, 10, C(10) - 2.8), (dx, 23.8, C(23.8) - 2.75)], 0.16, M, pl, 6)
                for y in (12.6, 15.2, 17.8): b.tube([(0, y, C(y)), (0, y + 0.12, C(y))], [2.74, 2.74], M, pl, n, up=(0, 0, 1))
    # Tripod masts, their yards, radar and crow's nests.
    for z, y0, top, s in ((-22, 13.0, 40.0, -1), (24, 12.2, 35.0, 1)):
        k = (4, 8, 12)[b.lod]; b.tube([(0, y0, z), (0, top, z)], [0.36, 0.2], A, pl, k)
        for sx in (-1, 1): b.tube([(sx * 3.0, y0, z + 3.6), (0, top - 9, z + 0.2)], [0.28, 0.2], A, pl, k)
        b.lathe([(1.0, top - 9.5), (1.15, top - 9.2), (1.15, top - 8.1), (1.0, top - 8.1)], M, pl, 0, z, k + 2); b.beam((-5, top - 4, z), (5, top - 4, z), 0.2, 0.2, A, pl); b.beam((-3, top - 6.2, z), (3, top - 6.2, z), 0.16, 0.16, A, pl); b.lathe([(0.75, top - 3), (0.85, top - 2.8), (0.8, top - 1.7), (0.0, top - 1.4)], K, pl, 0, z, k + 2)
        if b.lod:
            for sx in (-1, 1): b.beam((sx * 4.8, top - 4, z), (0, top - 0.6, z), 0.035, 0.035, K, pl, caps=False); b.beam((sx * 4.6, top - 4.0, z), (sx * 5.6, 12.5, z + 1.5), 0.035, 0.035, K, pl, caps=False)
            b.prism_z([(-1.7, top - 7.7), (1.7, top - 7.7), (1.9, top - 6.9), (-1.9, top - 6.9)], z - 1.1, z - 0.95, K, pl, back=True)
        b.halo((0, top + 0.6, z), 0.8, 0xFFFFFF, "halo-1.2"); b.lathe([(0.08, top), (0.08, top + 0.7)], L_, pl, 0, z, 4)
    b.halo((-9.8, 9, -40), 0.6, 0xFF2030, "halo-1.5"); b.halo((9.8, 9, -40), 0.6, 0x30FF60, "halo-1.5")
    for sx, c in ((-1, 0xC02030), (1, 0x209048)): b.box(sx * 9.0, sx * 9.5, 8.75, 9.25, -40.3, -39.7, c, "glow", skip="") ; b.box(sx * 9.05, sx * 9.35, 7.4, 8.75, -40.1, -39.9, A, pl)
    # The four triple 6-inch turrets: long sloped gunhouses on their barbettes, guns trained fore and aft.
    for z, y, d in ((-58, 8.8, 1), (-45, 11.0, 1), (50, 10.4, -1), (63, 8.2, -1)):
        b.lathe([(3.5, 6.8), (3.5, y)], M, pl, 0, z, n)
        with b.at(0, y, z, 0 if d > 0 else 180):
            lo = [(-2.7, -4.3), (2.7, -4.3), (3.8, -2.0), (3.8, 3.0), (2.8, 4.2), (-2.8, 4.2), (-3.8, 3.0), (-3.8, -2.0)]; hi = [(-2.3, -2.9), (2.3, -2.9), (3.3, -1.2), (3.3, 2.6), (2.5, 3.7), (-2.5, 3.7), (-3.3, 2.6), (-3.3, -1.2)]
            for (ya, Qa), (yb, Qb), cc in (((0, lo), (1.3, lo), A), ((1.3, lo), (3.0, hi), L_)):
                for i in range(8): j = (i + 1) % 8; b.f([(Qa[i][0], ya, Qa[i][1]), (Qa[j][0], ya, Qa[j][1]), (Qb[j][0], yb, Qb[j][1]), (Qb[i][0], yb, Qb[i][1])], cc if i % 3 else M, pl, (Qa[i][0] + Qa[j][0], 0.3, Qa[i][1] + Qa[j][1]))
            b.flat(hi, 3.0, M, pl)
            for x in (-1.75, 0, 1.75): b.tube([(x, 1.55, -3.6), (x, 1.62, -5.0), (x, 1.62, -5.1), (x, 1.95, -13.0)], [0.44, 0.4, 0.27, 0.15], K, pl, (5, 10, 16)[b.lod])
            if b.lod: b.box(-1.0, 1.0, 3.0, 3.35, 1.2, 2.6, A, pl); [b.box(s * 3.2, s * 4.4, 1.7, 2.2, 1.6, 2.2, K, pl, skip="") for s in (-1, 1)]
    # Twin 4-inch mountings, 40 mm Bofors, boats in their davits, a crane each side and deck lockers.
    for sx in (-1, 1):
        for z in (-3.5, 5.0) if b.lod else (0,):
            with b.at(sx * 6.9, 9.8, z, 90 * sx):
                b.lathe([(1.2, -2.6), (1.2, 0)], M, pl, 0, 0, max(6, n - 4)); b.prism_z([(-1.2, 0), (1.2, 0), (1.0, 1.9), (-1.0, 1.9)], -0.75, -0.55, A, pl, back=True); b.box(-0.8, 0.8, 0, 1.2, -0.5, 0.7, M, pl)
                for x in (-0.35, 0.35): b.tube([(x, 1.15, -0.5), (x, 2.0, -3.9)], [0.13, 0.08], K, pl, 6)
        for z in (-23.0, 24.5) if b.lod else ():
            with b.at(sx * 7.9, 9.0, z, 90 * sx):
                b.lathe([(1.1, -1.8), (1.1, 0), (1.2, 0.05), (1.2, 0.9), (1.1, 0.9)], A, pl, 0, 0, 10)
                for x in (-0.4, 0.4): b.tube([(x, 0.9, -0.3), (x, 1.7, -2.7)], [0.09, 0.05], K, pl, 5)
        with b.at(sx * 7.7, 9.6, 12.0):
            n2 = 5 if b.lod == 0 else 9; S5 = [(-3.6, 0.1, 0.9), (-2.4, 0.75, 1.0), (0, 1.0, 1.05), (2.4, 0.85, 1.0), (3.6, 0.55, 0.9)]
            R = [[(w * math.sin(-PI / 2 + PI * k / (n2 - 1)), h - h * math.cos(-PI / 2 + PI * k / (n2 - 1)) ** 0.8, z) for k in range(n2)] for z, w, h in S5]
            for u, v in zip(R, R[1:]):
                for k in range(n2 - 1): b.f([u[k], u[k + 1], v[k + 1], v[k]], 0x9FA8AE, pl, (u[k][0] + u[k + 1][0], -0.6, 0))
            b.f([r_[0] for r_ in R] + [r_[-1] for r_ in R[::-1]], 0x6E5C46, "hatch-boards", (0, 1, 0)); b.f(R[-1], 0x9FA8AE, pl, (0, 0, 1))
            if b.lod:
                for z in (-2.9, 2.9): b.tube([(-sx * 1.5, -0.8, z), (-sx * 1.4, 2.2, z), (-sx * 0.5, 2.9, z), (0, 2.8, z)], 0.12, A, pl, 6); b.beam((0, 2.8, z), (0, 0.9, z), 0.03, 0.03, K, pl, caps=False)
        b.tube([(sx * 5.4, 6.9, 3.8), (sx * 5.4, 15.0, 9.2)], [0.35, 0.2], A, pl, (4, 7, 10)[b.lod])
        if b.lod:
            b.beam((sx * 5.4, 15, 9.2), (sx * 5.4, 11.6, 9.2), 0.04, 0.04, K, pl, caps=False); b.beam((sx * 5.4, 15, 9.2), (sx * 4, 19, -0.5), 0.04, 0.04, K, pl, caps=False)
            for z in (-88 + 6, -80, 70, 76): b.lathe([(0.3, ip(YD, z)), (0.22, ip(YD, z) + 0.25), (0.34, ip(YD, z) + 0.6), (0.0, ip(YD, z) + 0.65)], K, pl, sx * 1.4, z, 7)
            for z in (68, 73, 80): b.box(sx * 2.6, sx * 4.0, 7.0, 7.9, z, z + 1.8, A, pl)
    if b.lod:
        b.box(-1.2, 1.2, 8.7, 9.1, -76, -73.4, M, pl); [b.beam((s * 0.8, 9.05, -75), (s * 0.6, 9.6, -88.0), 0.16, 0.12, K, pl) for s in (-1, 1)]
        b.lathe([(0.1, 9.6), (0.06, 13.4)], L_, pl, 0, -91.6, 6); b.lathe([(0.1, 7.0), (0.06, 12.4)], L_, pl, 0, 91.6, 6)
    # Dressed overall: a line of signal flags from the stem over both mastheads to the stern.
    FC = [0xD02030, 0xF2D23C, 0x2050C0, 0xF4F4F4, 0x1A1A1A, 0x30A050]; i = 0
    for a, c, m in (((0, 11.0, -92), (0, 39.8, -22), 24), ((0, 39.8, -22), (0, 34.8, 24), 15), ((0, 34.8, 24), (0, 10.0, 92), 24)):
        sag = 1.6; pt = lambda t: (0, a[1] + (c[1] - a[1]) * t - sag * 4 * t * (1 - t), a[2] + (c[2] - a[2]) * t)
        for k in range(m if b.lod else m // 3):
            q = m if b.lod else m // 3; p0, p1 = pt(k / q), pt((k + 1) / q)
            if b.lod: b.beam(p0, p1, 0.035, 0.035, 0x55585C, pl, caps=False)
            u, v = lerp(p0, p1, 0.2), lerp(p0, p1, 0.8); cc = FC[i % 6]; w = 0.12 * (i % 3 - 1); i += 1; dn = 1.25
            tri = i % 3 == 0; low = [(w, v[1] - dn, v[2]), (w, u[1] - dn, u[2])] if not tri else [(w, (u[1] + v[1]) / 2 - dn, (u[2] + v[2]) / 2)]
            for sg in (-1, 1):
                b.f([(sg * 0.01 + p[0], p[1], p[2]) for p in (u, v, *low)], cc, "plain", (sg, 0, 0))
                if not tri and b.lod: s = FC[(i + 2) % 6]; b.f([(sg * 0.03 + w * 0.5, u[1] - 0.45, lerp(u, v, 0.32)[2]), (sg * 0.03 + w * 0.5, v[1] - 0.45, lerp(u, v, 0.68)[2]), (sg * 0.03 + w * 0.7, v[1] - 0.85, lerp(u, v, 0.68)[2]), (sg * 0.03 + w * 0.7, u[1] - 0.85, lerp(u, v, 0.32)[2])], s, "plain", (sg, 0, 0))
