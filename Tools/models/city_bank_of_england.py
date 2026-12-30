"""The Bank of England, Threadneedle Street, for the London map's City Loop.

What makes it recognisable: Soane's windowless curtain wall of Portland stone, about 9.5 m high, wrapped round the
whole irregular three-acre site, its plain face relieved by blind arcading and groups of engaged Corinthian columns,
under a cornice and balustrade; the Tivoli Corner, where the wall curves round the acute north-west corner
(Princes Street and Lothbury) behind a screen of columns, with a domed drum and a gilded figure above it; and Baker's
1920s-30s Bank rising behind the wall, set back, seven storeys and an attic of windows with a central pavilion of
giant columns over the main entrance on Threadneedle Street.

Plain Python (city_kit.py): writes bank-of-england.obj and bank-of-england.far.obj into the London models. Modelled
with Threadneedle Street (the entrance front, which faces south-south-east) to the north and Princes Street to the
east, so its yaw is about 156 degrees.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))
from london_1_kit import *
from london_1_kit import B

NAME, TITLE = "bank-of-england", "Bank of England"
S, D, DK, SOOT = 0xB4AEA0, 0xBFB9AC, 0x9B9585, 0x64625E
LEAD, BRONZE, GOLD = 0x7C838A, 0x4A3E30, 0xD6A63C

# The site, square to Threadneedle Street (north) and Princes Street (east), clockwise from above: the north-east
# corner (Threadneedle and Princes), the Tivoli Corner (Princes and Lothbury, sharp), Lothbury running back
# south-west to Bartholomew Lane, and Bartholomew Lane back to Threadneedle Street.
SITE = [(-61.6, -55.3), (51.3, -55.3), (51.3, 81.9), (-61.6, 22.5)]
TIVOLI = (37.5, 58.5)            # the middle of the domed temple behind the corner


def plan(d, radii, steps):
    """The site moved in by d with its corners rounded (an arc's `steps` a corner)."""
    P = offset(SITE, -d); out = []
    for i, p in enumerate(P):
        a, c = P[i - 1], P[(i + 1) % 4]; u = unit((a[0] - p[0], 0, a[1] - p[1])); v = unit((c[0] - p[0], 0, c[1] - p[1])); r, n = radii[i], steps[i]
        if not n: out.append(p); continue
        h = math.acos(u[0] * v[0] + u[2] * v[2]) / 2; t = r / math.tan(h); m = unit(add(u, v)); o = (p[0] + m[0] * r / math.sin(h), p[1] + m[2] * r / math.sin(h))
        q0, q1 = (p[0] + u[0] * t, p[1] + u[2] * t), (p[0] + v[0] * t, p[1] + v[2] * t); a0 = math.atan2(q0[1] - o[1], q0[0] - o[0]); a1 = math.atan2(q1[1] - o[1], q1[0] - o[0]); a1 += 2 * PI if a1 < a0 else 0
        out += [(o[0] + r * math.cos(a0 + (a1 - a0) * k / n), o[1] + r * math.sin(a0 + (a1 - a0) * k / n)) for k in range(n + 1)]
    return out


def col(b, x, z, y, h, r):
    if b.lod: b.small_column(x, z, y, h, r, D, (0, 8, 12)[b.lod])
    else: b.column(x, z, y, h, r, "corinthian", D, sides=4)


def build(b):
    b.thrift = True; b.foot = 0; b.soot = (7.75, 13.3, 30.4, 35.1); b.reveal = 0.64; far = b.lod == 0
    # Soane's wall: windowless, rusticated below and plain above, with blind doorways and groups of Corinthian columns.
    W = plan(0, (3.5, 3.5, 11.0, 3.0), ((1, 1, 4, 1), (3, 3, 10, 3), (4, 4, 14, 4))[b.lod]); N = len(W); E = [(W[i], W[(i + 1) % N]) for i in range(N)]
    groups = {0: (-46.0, -6.5, 6.5, 36.0), 1: (-36.0, 14.0, 46.0), 2: (0.5,), 3: (0.5,)}
    side = 0
    for a, c in E:
        L = math.dist(a, c)
        with b.seg(a, c):
            if L < 8:
                b.wall(0, L, 0, 8.3, [], S)
                if a[1] > 66 and a[0] > 36 and L > 1.0:             # the screen of columns round the Tivoli Corner
                    if not far: b.wall(L / 2 - 0.9, L / 2 + 0.9, 2.0, 7.0, [O(L / 2, 2.2, 1.3, 4.4, "round", d=0.12, fill=dim(DK, 0.7), fmat="moulded")], D, z=-0.03) if L > 1.9 else None
                    col(b, 0, -0.62, 1.05, 6.75, 0.42)
                continue
            mid = [(g - a[0]) if side == 0 else (g - a[1]) if side == 1 else g * L for g in groups[side]]; near = lambda x, d: any(abs(x - g) < d for g in mid)
            k = int(L / 9.0); xs = [L * (i + 0.5) / k for i in range(k)]
            ops = [] if far else [O(x, 1.9, 1.9, 4.7, None if i % 2 else "round", d=0.28, fill=dim(S, 0.86), fmat="portland", trim=0.26, hood=("tri" if i % 2 else None), key=i % 2 == 0) for i, x in enumerate(xs) if not near(x, 6.4)]
            if side == 0: ops.append(O(-a[0], 0.0, 3.4, 5.6, "round", d=0.7, fill=BRONZE, fmat="bronze", trim=0.35, key=True))
            b.wall(0, L, 0, 8.3, ops, S)
            if not far:
                if side == 0:
                    for x in (-0.86, 0.86):
                        for y in (0.5, 1.6, 2.7): b.box(-a[0] + x - 0.6, -a[0] + x + 0.6, y, y + 0.85, 0.62, 0.7, dim(BRONZE, 1.25), "bronze", skip="sb")
                for g in mid:                                    # each group: a shallow bay forward, four columns and its own attic
                    b.box(g - 5.6, g + 5.6, 1.05, 8.3, -0.22, 0, S, "portland", skip="sbt") if side else None
                    for q in ((-4.9, -2.9, 2.9, 4.9) if side else (-4.0, -2.3, 2.3, 4.0) if abs(g + a[0]) < 9 else (-4.5, -1.5, 1.5, 4.5)):
                        if side == 0 and abs(g + q + a[0]) < 2.4: continue
                        col(b, g + q, -0.72, 1.05, 6.75, 0.42)
                    if side: b.wall(g - 1.3, g + 1.3, 1.9, 7.4, [O(g, 2.0, 1.9, 4.6, "round", d=0.1, fill=dim(DK, 0.72), fmat="moulded")], D, z=-0.25)
                for y in (2.35, 3.05): b.f([(0.2, y, -0.012), (L - 0.2, y, -0.012), (L - 0.2, y + 0.06, -0.012), (0.2, y + 0.06, -0.012)], dim(S, 0.62), "plain", (0, 0, -1)) if b.lod > 1 and False else None
        side += 1
    b.run(W, [(0, 0), (0.35, 0), (0.35, 0.85), (0.2, 1.05), (0, 1.05)] if not far else [(0.35, 0), (0.35, 1.0), (0, 1.0)], DK, "portland", closed=True)
    b.run(W, [(0, 7.75), (1.05, 7.75), (1.05, 8.3), (0, 8.3)], D, closed=True) if not far else None
    b.cornice(W, 8.3, 0.95, 0.72 if far else 1.1, D, True, dent=2.0); b.flat(W, 9.24, SOOT)
    b.balustrade(offset(W, -0.25), 9.25, 1.15, D, True, bay=6.0, solid=True)
    if not far:
        for a, c in E:
            L = math.dist(a, c)
            if L < 8: continue
            with b.seg(a, c):                                    # sunk panels of scrolled balusters between the dies
                k = round(L / 4.5)
                for i in range(k): x0, x1 = L * i / k + 0.42, L * (i + 1) / k - 0.42; b.f([(x0, 9.5, 0.07), (x1, 9.5, 0.07), (x1, 10.2, 0.07), (x0, 10.2, 0.07)], dim(DK, 0.62), "moulded", (0, 0, -1)); b.box(x1 + 0.14, x1 + 0.7, 9.25, 10.46, -0.02, 0.5, D, "moulded")
                if b.lod > 1:
                    for i in range(k):
                        x0, x1 = L * i / k + 0.42, L * (i + 1) / k - 0.42
                        for j in range(7): x = x0 + (x1 - x0) * (j + 0.5) / 7; b.box(x - 0.09, x + 0.09, 9.5, 10.2, -0.0, 0.07, D, "moulded", skip="stb")
    # Baker's Bank behind it: five tall storeys, a cornice, and two floors of attic under a lead roof with dormers.
    P = plan(7.0, (2, 2, 9.0, 2), ((0, 0, 3, 0), (0, 0, 6, 0), (0, 0, 9, 0))[b.lod]); n = len(P)
    trim = dict(d=0.35, trim=0.2); rows = [(14.6, 3.2, 1.6, dict(**trim, alt=dict(hood="flat"), hood="tri")), (19.4, 2.7, 1.5, dict(d=0.35, sill=True)), (23.6, 2.7, 1.5, dict(d=0.35)), (27.4, 2.1, 1.5, dict(d=0.35))]
    if far: rows = [(10.6, 7.2, 2.6, {}), (19.4, 10.0, 2.6, {})]
    bay = 8.6 if far else 6.0
    for i in range(n):
        a, c = P[i], P[(i + 1) % n]
        with b.seg(a, c) as L:
            if L < 2.4: b.wall(0, L, 9.2, 31, [], S); continue
            with b.level(1): b.facade(L, 9.2, 31, bay, rows, S, margin=0.6 if L > 8 else 0)
            if not far and L > 8:                                # giant pilasters rise through the upper floors
                k = round((L - 1.2) / bay)
                for j in range(0, k + 1, 2): b.pilaster(min(L - 0.6, max(0.6, 0.6 + (L - 1.2) * j / k)), 0, 14.0, 16.4, 0.95, D, "corinthian", 0.28)
    if not far: b.run(P, [(0, 13.3), (0.3, 13.4), (0.34, 13.8), (0, 13.95)], D, closed=True)
    b.cornice(P, 30.4, 1.5, 1.0, D, True, dent=2.0); A = offset(P, -1.6)
    b.f([(x, 31.9, z) for x, z in P], SOOT, "lead-roof", (0, 1, 0)) if far else b.run(P, [(-0.05, 31.92), (-1.7, 31.94)], LEAD, "lead-roof", closed=True)
    for i in range(n):
        with b.seg(A[i], A[(i + 1) % n]) as L:
            if L < 2.4: b.wall(0, L, 31.9, 35.2, [], S)
            else:
                with b.level(0): b.facade(L, 31.9, 35.2, bay, [(32.4, 2.0, 1.5 if not far else 2.6, dict(d=0.25))], S, margin=0.6 if L > 8 else 0)
    b.run(A, [(0, 35.1), (0.35, 35.2), (0.35, 35.45), (0, 35.5)], D, closed=True); R = offset(A, -3.2); b.run(A, [(0, 35.5), (-3.2, 38.2)], LEAD, "lead-roof", closed=True)
    b.flat(R, 38.2, dim(LEAD, 0.85))
    if not far:
        for i in range(n):
            with b.seg(A[i], A[(i + 1) % n]) as L:
                if L > 12:
                    k = round(L / 10.8)
                    with b.level(1):
                        for j in range(k): b.dormer(L * (j + 0.5) / k, 35.6, 0.5, 1.7, 1.7, 2.4, D, LEAD, "lead-roof")
        for x, z, w, d in ((-36, -14, 12, 16), (4, -20, 20, 12), (8, 8, 14, 18), (30, 24, 10, 14)):        # roof lights and plant
            b.box(x - w / 2, x + w / 2, 38.2, 39.1, z - d / 2, z + d / 2, LEAD, "lead-roof"); m = 2
            for sg in (-1, 1):
                for j in range(m): z0, z1 = z - d / 2 + 0.3 + (d - 0.6) * j / m, z - d / 2 + 0.3 + (d - 0.6) * (j + 1) / m; q = [(x + sg * (w / 2 - 0.3), 39.1, z0), (x + sg * (w / 2 - 0.3), 39.1, z1 - 0.12), (x, 40.4, z1 - 0.12), (x, 40.4, z0)]; b.pane(q if newell(q)[1] > 0 else [q[1], q[0], q[3], q[2]], 0x9FB2BC)
            for zz, l in ((z - d / 2 + 0.3, -1), (z + d / 2 - 0.3, 1)): b.f([(x - w / 2 + 0.3, 39.1, zz), (x + w / 2 - 0.3, 39.1, zz), (x, 40.4, zz)], LEAD, "lead-roof", (0, 0, l))
        with b.level(1):
            for x, z in ((-52, -30), (-52, 6), (42, -30), (42, 20), (-20, -44), (20, -44)): b.chimney(x, z, 1.6, 3.6, 36, 41.0, D, "portland", pots=3, along="z")
    # The pavilion over Threadneedle Street: a loggia of paired columns two floors high, a pediment and its sculpture.
    zf = -51.2; b.box(-17, 17, 9.2, 30.4, zf, -48.0, S, "portland", skip="sbn"); z = zf
    op = [O(x, 14.4, 2.0, 5.0, "round", d=0.4, trim=0.24, key=not far, bars=(0, 0)) for x in (-10.4, -5.2, 0, 5.2, 10.4)] + [O(x, 21.4, 1.9, 3.2, d=0.4, trim=0.2, hood="tri" if not far else None) for x in (-10.4, -5.2, 0, 5.2, 10.4)] + [O(x, 26.4, 1.7, 1.9, d=0.35) for x in (-10.4, -5.2, 0, 5.2, 10.4)] + [O(x, 10.2, 1.9, 2.0, d=0.35) for x in (-10.4, -5.2, 0, 5.2, 10.4)]
    with b.level(1): b.wall(-17, 17, 9.2, 30.4, op, dim(S, 0.95), z=zf); b.box(-15.4, 15.4, 12.6, 13.6, zf - 2.3, zf, D, "moulded", skip="s")
    for x in (-12.9, -7.8, -2.6, 2.6, 7.8, 12.9):
        for dx in ((-0.82, 0.82) if not far else (0,)): col(b, x + dx, zf - 1.35, 13.6, 13.6, 0.62 if not far else 1.1)
    b.box(-15.2, 15.2, 27.2, 28.8, zf - 2.2, zf, S, "moulded", skip="st"); b.cornice([(-15.2, zf), (-15.2, zf - 2.2), (15.2, zf - 2.2), (15.2, zf)], 28.8, 1.6, 0.9, D, dent=1.0)
    b.box(-15.2, 15.2, 30.4, 36.0, zf - 1.2, -44.5, S, "portland", skip="sb"); b.cornice([(-15.2, -45), (-15.2, zf - 1.2), (15.2, zf - 1.2), (15.2, -45)], 35.4, 1.0, 0.7, D, dent=1.0)
    if not far:
        with b.level(1):
          for x in (-12.9, -7.8, -2.6, 2.6, 7.8, 12.9): b.figure(x, 30.42, zf - 1.75, 0, 3.6, D, arms=((0.3, -0.2, 0.05), (0.32, -0.05 if x > 0 else -0.3, 0.12)))
        with b.level(1): b.wall(-15.2, 15.2, 30.6, 35.3, [O(x, 31.4, 1.7, 2.8, d=0.3, trim=0.18) for x in (-10.4, -5.2, 0, 5.2, 10.4)], S, z=zf - 1.24)
    b.pediment(-15.2, 15.2, 36.4, 5.4, zf - 1.2, 9.0, D, LEAD, "lead-roof", 0.7)
    b.f([(15.2, 36.4, -44.5), (-15.2, 36.4, -44.5), (0, 41.8, -44.5)], S, "portland", (0, 0, 1))
    with b.level(0 if b.lod < 2 else 1):                         # the Lady of the Bank, seated in the pediment, coin at her side
        b.figure(0, 36.9, zf - 1.35, 0, 3.6, D, seated=True, arms=((0.35, -0.1, 0.1), (0.3, -0.25, 0.15)))
        for sx in (-1, 1): b.figure(sx * 3.0, 36.9, zf - 1.25, 0, 2.6, S); b.figure(sx * 5.6, 36.8, zf - 1.2, 0, 1.9, S, seated=True)
    # The Tivoli Corner: an attic on scrolls over the screen, and behind it the little domed temple with Ariel on top.
    C = [p for p in W if p[1] > 66 and p[0] > 36]
    if len(C) > 1:
        b.run(offset(C, -0.3, False), [(0, 10.4), (0, 12.2), (0.3, 12.3), (0.3, 12.7), (-0.9, 12.75), (-0.9, 10.4)], D, "portland")
        if not far:
            for p in C[1:-1:2]: b.urn(p[0] - 0.4, 12.7, p[1] - 0.7, 1.5, D)
    x, z = TIVOLI; n = (8, 20, 32)[b.lod]
    b.lathe([(6.8, 31.0), (6.8, 32.9), (7.1, 33.0), (7.1, 33.4), (0, 33.45)], S, "portland", x, z, n); b.lathe([(4.3, 33.4), (4.3, 40.4)], dim(S, 0.9), "portland", x, z, n)
    m = 12 if not far else 6
    for k in range(m):
        a = 2 * PI * (k + 0.5) / m; col(b, x + 5.75 * math.cos(a), z + 5.75 * math.sin(a), 33.4, 6.6, 0.42 if not far else 0.6)
        if not far:
            with b.at(x, 0, z, 360 * (k + 0.5) / m + 90 + 15): b.f([(-0.5, 34.2, -4.4), (0.5, 34.2, -4.4), (0.5, 37.8, -4.4), (0.35, 38.15, -4.4), (0, 38.3, -4.4), (-0.35, 38.15, -4.4), (-0.5, 37.8, -4.4)], 0x3A4046, "moulded", (0, 0, -1))
    b.lathe([(4.2, 39.95), (6.3, 40.0), (6.3, 40.9), (6.6, 41.0), (6.95, 41.3), (6.95, 41.6), (5.9, 41.7), (5.7, 42.3)], D, "moulded", x, z, n)
    b.lathe([(5.6, 42.2), (5.4, 43.4), (4.7, 44.7), (3.6, 45.8), (2.2, 46.6), (1.0, 47.0)], LEAD, "lead-roof", x, z, n)
    if not far:
        for k in range(12):
            a = 2 * PI * k / 12; P2 = [(5.6, 42.2), (5.4, 43.4), (4.7, 44.7), (3.6, 45.8), (2.2, 46.6)]
            b.tube([(x + (r + 0.03) * math.cos(a), y, z + (r + 0.03) * math.sin(a)) for r, y in P2], 0.09, dim(LEAD, 1.15), "lead-roof", 4, caps=False)
    b.lathe([(1.0, 46.9), (1.1, 47.2), (0.75, 47.4), (0.7, 48.1), (0.95, 48.2), (0.0, 48.5)], D, "moulded", x, z, (5, 10, 16)[b.lod])
    if not far: b.fine = True; b.figure(x, 48.3, z, 145, 2.5, GOLD, "gilt", robe=False, arms=((0.3, 0.32, 0.1), (0.35, 0.05, -0.1)), wings=True); b.ball((x, 48.35, z), 0.35, GOLD, "gilt")
    else: b.lathe([(0.35, 48.3), (0.3, 50.0), (0, 51.0)], GOLD, "gilt", x, z, 4)

if __name__ == "__main__":
    for l in (0, 1):
        b = B(NAME, l); build(b); b.write(TITLE + (", far" if l == 0 else ""), note="city_bank_of_england.py, with gen/london_1_kit.py")
