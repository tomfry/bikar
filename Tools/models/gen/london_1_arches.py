"""Horse Guards' clock tower, Marble Arch, Admiralty Arch, the Shaftesbury Memorial (Eros) and the Albert Memorial."""
from london_1_kit import *

STONE, PALE, SOOT = 0xD6CFBF, 0xDFD9CA, 0xB4AD9D
LEAD, SLATE = 0x8A9096, 0x6B7178


def clock(b, x, y, r, z, face=0xEFEBDD, ink=0x1C1D20, mat="plain", gold=None, hands=(10, 9), style="roman"):
    """A dial on a wall facing -z: its face, minute track, numerals as strokes, and the hands."""
    n = (12, 24, 40)[b.lod]; P = lambda q, a: (x - q * math.sin(a), y + q * math.cos(a))
    ring = [P(r, -2 * PI * k / n) for k in range(n)]
    b.f([(p, q, z - 0.05) for p, q in ring], face, mat, (0, 0, -1))
    if b.lod == 0: return
    for ra, rb, c, dz in ((r * 1.0, r * 1.13, gold or ink, 0.12), (r * 0.9, r * 0.93, ink, 0.06), (r * 0.6, r * 0.62, ink, 0.06)):
        for k in range(n):
            a0, a1 = -2 * PI * k / n, -2 * PI * (k + 1) / n
            q = [P(ra, a0), P(ra, a1), P(rb, a1), P(rb, a0)]; b.f([(u, v, z - dz) for u, v in q], c, "plain" if not gold or c == ink else "gilt", (0, 0, -1))
            if dz > 0.1: b.f([(q[2][0], q[2][1], z - dz), (q[3][0], q[3][1], z - dz), (q[3][0], q[3][1], z), (q[2][0], q[2][1], z)], c, "plain" if not gold else "gilt", (q[2][0] - x, q[2][1] - y, 0))
    w = {12: 2, 1: 1, 2: 2, 3: 3, 4: 3, 5: 1, 6: 2, 7: 3, 8: 4, 9: 2, 10: 1, 11: 2}
    for h in range(12):
        a = -2 * PI * h / 12; m = w[h or 12] if b.lod > 1 else 1; t = r * (0.028 if m > 1 else 0.05)
        for j in range(m):
            o = (j - (m - 1) / 2) * t * 2.1; c, s = math.cos(a), math.sin(a)
            Q = [(u * c - v * s, u * s + v * c) for u, v in ((o - t / 2, r * 0.66), (o + t / 2, r * 0.66), (o + t / 2, r * 0.87), (o - t / 2, r * 0.87))]
            b.f([(x + u, y + v, z - 0.065) for u, v in Q], ink, "plain", (0, 0, -1))
    hh, mm = hands
    for ang, l, t, dz in ((2 * PI * (hh + mm / 60) / 12, r * 0.55, r * 0.07, 0.14), (2 * PI * mm / 60, r * 0.86, r * 0.045, 0.18)):
        c, s = math.cos(ang), math.sin(ang); Q = [(-u * c - v * s, -u * -s * -1 + v * c) for u, v in ((-t * 0.6, -l * 0.2), (t * 0.6, -l * 0.2), (t, l * 0.7), (0, l), (-t, l * 0.7))]
        # From the front (looking +z) x runs right to left, so clockwise is towards -x.
        Q = [(-(u * c + v * s), v * c - u * s) for u, v in ((-t * 0.6, -l * 0.2), (t * 0.6, -l * 0.2), (t, l * 0.7), (0, l), (-t, l * 0.7))]
        b.prism_z([(x + u, y + v) for u, v in Q], z - dz, z - dz + 0.03, ink, "plain")


def horse_guards(b):
    H = 3.8
    J = [0.9 + 0.62 * k for k in range(10)] if b.lod else []
    for k in range(4):
        with b.at(yaw=90 * k):
            w = [O(0, 0, 3.0, 5.6, "round", d=1.0, fill=0x2B2A28 if k % 2 else 0x3A3128, trim=0.4, key=True)]
            wall(b, -H, H, 0, 7.0, w, STONE, -H, J)
            b.wall(-H, H, 7.0, 17.0, [O(0, 8.6, 1.7, 3.6, None, trim=0.26, sill=True, hood="tri" if k % 2 == 0 else "seg"), O(0, 13.6, 1.5, 1.9, trim=0.22, sill=True)], STONE, z=-H)
            for sx in (-1, 1): b.pilaster(sx * (H - 0.55), -H, 7.4, 9.0, 0.8, PALE, "ionic")
            b.wall(-H, H, 17.0, 23.0, [], STONE, z=-H)
            clock(b, 0, 20.5, 1.6, -H, hands=(3, 0))
            if b.lod:
                b.run([(-2.3, -H), (2.3, -H)], [(0, 18.0), (0.12, 18.05), (0.12, 18.3), (0, 18.35)], PALE)
                for sx in (-1, 1): b.pilaster(sx * (H - 0.55), -H, 17.5, 5.5, 0.8, PALE, "tuscan")
    P = rect(-H, H, -H, H); b.foot = 0
    b.run(P, [(0, -0.0), (0.16, 0.0), (0.16, 0.55), (0, 0.75)] if False else [(0.0, 7.0), (0.16, 7.06), (0.2, 7.3), (0.0, 7.42)], PALE, closed=True)
    b.cornice(P, 16.2, 1.2, 0.34, PALE, True); b.cornice(P, 23.2, 1.6, 0.4, PALE, True, dent=0.5)
    b.f([(x, 24.8, z) for x, z in P], SOOT, "lead-roof", (0, 1, 0))
    # The attic: arched belfry openings, urns on its corners, then the lead dome and its lantern.
    A = 2.75
    for k in range(4):
        with b.at(yaw=90 * k): b.wall(-A, A, 24.8, 27.0, [O(0, 25.0, 1.5, 1.8, "round", d=0.35, fill=0x2A2C2E, trim=0.18)], STONE, z=-A)
        if b.lod: b.urn(*[(3.3, 24.8, 3.3), (3.3, 24.8, -3.3), (-3.3, 24.8, -3.3), (-3.3, 24.8, 3.3)][k], 1.5, PALE)
    b.cornice(rect(-A, A, -A, A), 26.8, 0.6, 0.3, PALE, True)
    b.lathe([(3.3, 27.4), (3.25, 27.6), (3.05, 27.75), (2.85, 28.3), (2.3, 29.0), (1.6, 29.45), (1.25, 29.6)], LEAD, "lead-roof", sides=(8, 16, 24)[b.lod], a0=PI / 8, a1=2 * PI + PI / 8)
    if b.lod:
        for k in range(8):
            a = PI / 8 + PI / 4 * k; b.tube([(r * math.cos(a), y, r * math.sin(a)) for r, y in ((3.08, 27.75), (2.88, 28.3), (2.33, 29.0), (1.4, 29.55))], 0.07, dim(LEAD, 0.9), "lead-roof", 4, caps=False)
        for k in range(8):
            a = PI / 4 * k; b.tube([(1.1 * math.cos(a), 29.6, 1.1 * math.sin(a)), (1.1 * math.cos(a), 31.2, 1.1 * math.sin(a))], 0.13, PALE, "moulded", 6, caps=False)
        b.lathe([(0.75, 29.6), (0.75, 31.3)], 0x4A5054, "plain", sides=8)
    else: b.lathe([(1.15, 29.6), (1.15, 31.3)], STONE, "moulded")
    b.lathe([(1.2, 31.15), (1.5, 31.35), (1.6, 31.6), (1.35, 31.9), (1.1, 32.6), (0.6, 33.3), (0.25, 33.8), (0.12, 34.2)], LEAD, "lead-roof", sides=(8, 16, 24)[b.lod])
    b.lathe([(0.05, 34.1), (0.05, 35.1), (0.2, 35.25), (0.05, 35.45), (0.0, 36.4)], 0xC9A23C, "gilt", sides=(4, 8, 12)[b.lod])


def wall(b, x0, x1, y0, y1, ops, col, z, joints, mat="portland", jw=0.035, jk=0.62):
    """A rusticated wall: `b.wall` with its courses' joints sunk in shadow lines."""
    if b.lod == 0 or not joints: b.wall(x0, x1, y0, y1, ops, col, mat, z); return
    b.wall(x0, x1, y0, y1, ops, col, mat, z, breaks=())
    d = 0.012
    for y in joints:
        if not y0 < y < y1: continue
        x = x0
        for o in sorted((o for o in ops if o.y < y < o.y + o.h), key=lambda o: o.x) + [None]:
            if o:
                hw = o.w / 2 + o.trim
                if o.arch and y > o.spring:
                    r = o.rise + o.trim; hw = (o.w / 2 + o.trim) * math.sqrt(max(0, 1 - ((y - o.spring) / r) ** 2))
            e = o.x - hw if o else x1
            if e - x > 0.05: b.f([(x, y - jw, z - d), (e, y - jw, z - d), (e, y + jw, z - d), (x, y + jw, z - d)], dim(col, jk), "moulded", (0, 0, -1))
            if o: x = o.x + hw


def marble_arch(b):
    M, D, G = 0xD9D5CB, 0xC8C3B7, 0x2F342E
    X, Z = 9.2, 4.6
    for yaw in (0, 180):
        with b.at(yaw=yaw):
            ops = [O(0, 0, 4.4, 8.5, "round", d=Z, fill="void", trim=0.34, key=True)] + [O(s * 5.6, 0, 2.7, 6.1, "round", d=Z, fill="void", trim=0.26, key=True) for s in (-1, 1)]
            b.wall(-X, X, 0, 9.6, ops, M, z=-Z)
            if b.lod:
                for a, c, w in ((-X, -7.0, 0), (-4.2, -2.25, 0), (2.25, 4.2, 0), (7.0, X, 0)): b.run([(a, -Z), (c, -Z)], [(0, 6.05 if abs(a) < 3 or abs(c) < 3 else 4.5), (0.12, 6.1 if abs(a) < 3 or abs(c) < 3 else 4.55), (0.14, 6.32 if abs(a) < 3 or abs(c) < 3 else 4.8), (0, 6.36 if abs(a) < 3 or abs(c) < 3 else 4.85)], M)
                # The relief panels over the side arches: figures in shallow relief in a sunk frame.
                for s in (-1, 1):
                    x = s * 5.6
                    for u, v, p, q in ((x - 1.45, x + 1.45, 6.85, 7.0), (x - 1.45, x + 1.45, 8.75, 8.9), (x - 1.45, x - 1.3, 7.0, 8.75), (x + 1.3, x + 1.45, 7.0, 8.75)): b.box(u, v, p, q, -Z - 0.12, -Z, M, "moulded", skip="s")
                    for k in range(6 if b.lod > 1 else 4):
                        m = 6 if b.lod > 1 else 4; xx = x + (k - (m - 1) / 2) * 2.3 / m
                        with b.at(xx, 7.02, -Z - 0.02, 12 * (k % 3 - 1), (1, 1, 0.45)): b.figure(0, 0, 0, 0, 1.5 + 0.12 * (k % 2), D, arms=((0.05 + 0.08 * (k % 2), 0.05, 0.1), (0.1, -0.15 + 0.1 * (k % 3), 0.1)))
            for x in (-8.1, -3.1, 3.1, 8.1):
                b.cbox(x, -5.2, 1.3, 1.3, 0, 1.5, M, "portland"); b.run(rect(x - 0.65, x + 0.65, -5.85, -4.6)[0:2] + [(x + 0.65, -4.6)], [(0, 1.42), (0.08, 1.5), (0.08, 1.66), (0, 1.7)], M, caps=False)
                b.f([(x - 0.65, 1.68, -5.85), (x + 0.65, 1.68, -5.85), (x + 0.65, 1.68, -4.6), (x - 0.65, 1.68, -4.6)], M, "moulded", (0, 1, 0)); b.run([(x - 0.65, -4.6), (x - 0.65, -5.85), (x + 0.65, -5.85), (x + 0.65, -4.6)], [(0.1, 0), (0.1, 0.28), (0, 0.4)], M)
                b.column(x, -5.2, 1.7, 7.9, 0.46, "corinthian", M, flutes=(0, 14, 24)[b.lod])
            b.f([(-X, 9.6, -5.7), (X, 9.6, -5.7), (X, 9.6, -Z), (-X, 9.6, -Z)], D, "moulded", (0, -1, 0))
    for s in (-1, 1):
        with b.at(yaw=90 * s):
            b.wall(-Z, Z, 0, 9.6, [O(0, 1.7, 5.4, 5.6, d=0.12, fill=D, fmat="portland")], M, z=-X)
            if b.lod: b.run([(-Z, -X), (Z, -X)], [(0.1, 0), (0.1, 0.9), (0, 1.05)], M, caps=False)
            if b.lod:
                for x in (-3.6, 3.6): b.pilaster(x, -X, 1.05, 8.55, 0.9, M, "corinthian", 0.12)
    # Entablature: breaking forward over each column would be the Arch of Constantine's; here it runs straight.
    P = rect(-9.4, 9.4, -5.65, 5.65); b.prism(P, 9.6, 10.45, M, "portland", cap=False, bot=False)
    if b.lod: b.run(P, [(0, 10.0), (0.05, 10.0), (0.05, 10.12), (0, 10.12)], M, closed=True)
    b.cornice(P, 10.4, 0.7, 0.4, M, True, dent=0.42); b.f([(x, 11.1, z) for x, z in offset(P, 0.36)], D, "moulded", (0, 1, 0))
    A = rect(-8.95, 8.95, -4.35, 4.35); b.prism(A, 11.1, 13.4, M, "portland", cap=False)
    b.run(A, [(0.14, 11.1), (0.14, 11.4), (0, 11.5)], M, closed=True); b.cornice(A, 13.25, 0.62, 0.32, M, True); b.f([(x, 13.87, z) for x, z in A], D, "lead-roof", (0, 1, 0))
    if b.lod:
        for yaw in (0, 180):
            with b.at(yaw=yaw):
                for x, w in ((-6.4, 4.0), (0, 7.4), (6.4, 4.0)): b.wall(x - w / 2, x + w / 2, 11.62, 13.12, [O(x, 11.75, w - 0.3, 1.24, d=0.07, fill=D, fmat="moulded")], M, "moulded", z=-4.42)
    # The bronze gates in the great arch: two leaves of scrolls and roundels.
    for s in (-1, 1):
        x0, x1 = 0.03, 2.17
        with b.at(sc=(s, 1, 1)):
            if b.lod == 0: b.box(x0, x1, 0.05, 5.6, -0.05, 0.05, G, "bronze"); continue
            for u in (x0 + 0.07, x1 - 0.07): b.box(u - 0.07, u + 0.07, 0.05, 5.6, -0.07, 0.07, G, "bronze")
            for v in (0.12, 1.5, 3.0, 4.5, 5.52): b.box(x0 + 0.14, x1 - 0.14, v - 0.07, v + 0.07, -0.05, 0.05, G, "bronze", skip="ew")
            m = 9 if b.lod == 1 else 15
            for k in range(m): u = x0 + 0.14 + (x1 - x0 - 0.28) * (k + 0.5) / m; b.box(u - 0.022, u + 0.022, 0.19, 5.45, -0.025, 0.025, G, "bronze", skip="tb")
            for v in (0.8, 2.25, 3.75, 5.0):
                n = 10 if b.lod == 1 else 20; r = 0.55 if v < 4.9 else 0.36
                for k in range(n):
                    a, c = 2 * PI * k / n, 2 * PI * (k + 1) / n; b.beam((1.1 + r * math.cos(a), v, 0) if False else (1.1 + r * math.cos(a), v + r * math.sin(a), 0), (1.1 + r * math.cos(c), v + r * math.sin(c), 0), 0.12, 0.09, 0x5B5334, "bronze", caps=False, up=(0, 0, 1))
                b.ball((1.1, v, 0), (0.2, 0.24, 0.1), 0x6A6040, "bronze", sides=8, rings=4)


def admiralty_arch(b):
    b.foot = 0; X, Z = 40.0, 9.0
    J = [0.75 + 0.68 * k for k in range(10)]
    bays = [15.09 + 3.83 * k for k in range(7)]
    for yaw in (0, 180):
        with b.at(yaw=yaw):
            arches = [O(0, -1, 14.0, 13.5, "seg", d=Z, fill="void", trim=0.55, key=True)] + [O(s * 11.25, -1, 3.5, 10.0, "round", d=Z, fill="void", trim=0.32, key=True) for s in (-1, 1)]
            gnd = arches + [O(s * x, 1.7, 1.75, 3.9, "round", d=0.4, trim=0.0, sill=True, bars=(1, 2)) for s in (-1, 1) for x in bays]
            # The great arches rise through the rusticated ground floor into the storey above, so the front is one wall.
            up = [O(s * x, 9.0, 1.6, 3.7, d=0.35, trim=0.24, sill=True, hood=("tri", "seg")[i % 2]) for s in (-1, 1) for i, x in enumerate(bays)]
            up += [O(s * x, 14.9, 1.6, 2.5, d=0.35, trim=0.22, sill=True) for s in (-1, 1) for x in bays]
            up += [O(s * 11.25, 10.4, 1.8, 3.2, d=0.35, trim=0.24, sill=True, hood="flat") for s in (-1, 1)] + [O(x, 14.9, 1.8, 2.5, d=0.35, trim=0.24, sill=True) for x in (-11.25, -5, -1.7, 1.7, 5, 11.25)]
            low = [o for o in gnd if o not in arches]
            for s in (-1, 1): wall(b, *sorted((s * X, s * 13.55)), -1, 7.4, [o for o in low if o.x * s > 0], STONE, -Z, J)
            for s in (-1, 1): b.wall(*sorted((s * X, s * 13.55)), 7.4, 21.0, [o for o in up if o.x * s > 13], STONE, z=-Z)
            wall(b, -13.55, 13.55, -1, 14.0, arches + [o for o in up if o.y < 14 and abs(o.x) < 13], STONE, -Z, J)
            b.wall(-13.55, 13.55, 14.0, 21.0, [o for o in up if o.y > 14 and abs(o.x) < 13], STONE, z=-Z)
            b.wall(-X, X, 21.0, 22.0, [], STONE, z=-Z)
            for s in (-1, 1): b.run([(s * X, -Z), (s * 13.6, -Z)] if s < 0 else [(13.6, -Z), (X, -Z)], [(0, 7.4), (0.2, 7.48), (0.26, 7.78), (0, 7.9)], PALE); b.run([(s * X, -Z), (s * 13.6, -Z)] if s < 0 else [(13.6, -Z), (X, -Z)], [(0.14, -1), (0.14, 0.5), (0, 0.65)], SOOT)
            # The giant order: Corinthian columns beside the arches, pilasters down the wings.
            for x in (-13.6, -8.95, 8.95, 13.6):
                b.box(x - 0.95, x + 0.95, -1, 4.0, -Z - 1.45, -Z, SOOT, "portland", skip="bs"); b.run([(x - 0.95, -Z), (x - 0.95, -Z - 1.45), (x + 0.95, -Z - 1.45), (x + 0.95, -Z)], [(0, 3.9), (0.12, 4.0), (0.12, 4.25), (0, 4.3)], PALE, caps=False)
                b.f([(x - 0.95, 4.28, -Z - 1.45), (x + 0.95, 4.28, -Z - 1.45), (x + 0.95, 4.28, -Z), (x - 0.95, 4.28, -Z)], PALE, "moulded", (0, 1, 0)); b.column(x, -Z - 0.72, 4.28, 14.4, 0.62, "corinthian", PALE, flutes=(0, 0, 20)[b.lod])
            for s in (-1, 1):
                for i in range(8):
                    x = 13.2 + 3.83 * i - (0.0 if i else -0.0)
                    if i and x < 39.8: b.pilaster(s * x, -Z, 7.9, 12.1, 0.85, PALE, "corinthian", 0.22)
            b.box(-15.0, 15.0, 18.7, 20.2, -Z - 1.45, -Z, PALE, "portland", skip="s"); b.cornice([(-15.0, -Z), (-15.0, -Z - 1.45), (15.0, -Z - 1.45), (15.0, -Z)], 20.0, 1.0, 0.45, PALE, dent=0.55, caps=False)
            b.f([(-15.4, 21.0, -Z - 1.85), (15.4, 21.0, -Z - 1.85), (15.4, 21.0, -Z), (-15.4, 21.0, -Z)], SOOT, "moulded", (0, 1, 0))
            for s in (-1, 1): b.run([(s * 40, -Z), (s * 15, -Z)] if s < 0 else [(15, -Z), (40, -Z)], [(0, 20.0), (0.1, 20.05), (0.12, 20.3), (0, 20.35)], PALE, caps=False)
            # The attic over the arches with its long inscription, statues at its ends.
            b.wall(-39, 39, 23.2, 27.2, [O(s * x, 24.1, 1.5, 2.1, d=0.3, trim=0.2, sill=True) for s in (-1, 1) for x in bays[1:]], STONE, z=-8.0)
            b.wall(-15.0, 15.0, 23.2, 27.4, [O(0, 24.0, 27.0, 2.5, d=0.12, fill=dim(STONE, 0.93), fmat="moulded")], PALE, z=-8.5); b.box(-15, 15, 27.38, 27.4, -8.5, -8.0, PALE, "moulded", skip="bns")
            for s in (-1, 1): b.f([(s * 15, 23.2, -8.5), (s * 15, 27.4, -8.5), (s * 15, 27.4, -8), (s * 15, 23.2, -8)], PALE, "portland", (s, 0, 0))
            if b.lod: inscription(b, 0, -8.40, 26.05, 24.0, 3, 0x857C68)
            if b.lod:
                for s in (-1, 1): b.figure(s * 13.3, 21.05, -9.8, s * -8, 2.7, PALE, seated=True, arms=((0.18, -0.1, 0.12), (0.15, -0.18, 0.2)))
            for s in (-1, 1): b.halo((s * 9.5, 7.5, -10.0) if False else (s * 9.5, 7.5, -10.0), 3.2, 0xFFD890) if yaw == 0 else None
        with b.at(yaw=yaw + 90):
            ends = [O(x, y, 1.5, h, "round" if y < 2 else None, d=0.35, trim=0.0 if y < 2 else 0.2, sill=True, bars=(1, 2) if y < 2 else (0, 0)) for x in (-5.4, -1.8, 1.8, 5.4) for y, h in ((1.7, 3.9), (9.0, 3.7), (14.9, 2.5))]
            wall(b, -Z, Z, -1, 7.4, [o for o in ends if o.y < 2], STONE, -X, J); b.wall(-Z, Z, 7.4, 22.0, [o for o in ends if o.y > 2], STONE, z=-X)
            b.run([(-Z, -X), (Z, -X)], [(0, 7.4), (0.2, 7.48), (0.26, 7.78), (0, 7.9)], PALE, caps=False); b.wall(-8, 8, 23.2, 27.2, [O(x, 24.1, 1.5, 2.1, d=0.3, trim=0.2) for x in (-5.4, 0, 5.4)], STONE, z=-39)
            for x in (-Z + 0.5, Z - 0.5): b.pilaster(x, -X, 7.9, 12.1, 0.85, PALE, "corinthian", 0.22)
    P = rect(-X, X, -Z, Z); b.cornice(P, 22.0, 1.2, 0.5, PALE, True, dent=0.6); b.f([(x, 23.2, z) for x, z in P], SOOT, "lead-roof", (0, 1, 0))
    if b.lod: b.balustrade(offset(P, -0.2), 23.2, 0.0001, PALE, True) if False else None
    A = rect(-39, 39, -8, 8); b.cornice(A, 27.1, 0.7, 0.35, PALE, True); b.f([(x, 27.8, z) for x, z in A], SOOT, "lead-roof", (0, 1, 0))
    b.mansard(-37, 37, -6, 6, 27.8, 2.0, 1.4, SLATE, top=0x858B90)
    if b.lod:
        for x in (-33, -22, -11, 11, 22, 33):
            b.cbox(x, 0, 3.4, 1.3, 27.8, 31.6, STONE, "portland"); b.cbox(x, 0, 3.8, 1.7, 31.3, 31.7, PALE, "moulded", skip="")
            for k in range(4): b.lathe([(0.17, 31.7), (0.14, 32.5)], 0xA9674A, "plain", x - 1.2 + 0.8 * k, 0, 6)
    for s in (-1, 1):
        x = s * 37.0; b.cbox(x, -6, 4.0, 4.0, 27.7, 29.8, STONE, "portland"); b.run(rect(x - 2, x + 2, -8, -4), [(0, 29.55), (0.12, 29.62), (0.12, 29.8), (-0.1, 29.85)], PALE, closed=True)
        b.figure(x - s * 0.5, 29.8, -6, 0, 3.1, PALE, arms=((0.2, 0.1, 0.1), (0.1, -0.2, 0.15))); b.lathe([(0.7, 29.8), (0.62, 30.6), (0.0, 31.3)], PALE, "moulded", x + s * 0.6, -5.6)


def inscription(b, x, z, y, w, lines, ink):
    """Lines of cut capitals, as short strokes: it reads as lettering, and says nothing."""
    r = random.Random(4); lh = 0.72
    for l in range(lines):
        u = x - w / 2; yy = y - l * lh; h = 0.42
        while u < x + w / 2 - 0.4:
            k = r.choice("IIHLTEAOVNR"); s = 0.065; W = 0.32
            bar = lambda a0, a1, c0, c1: b.f([(a0, c0, z), (a1, c0, z), (a1, c1, z), (a0, c1, z)], ink, "plain", (0, 0, -1))
            bar(u, u + s, yy - h, yy)
            if b.lod > 1:
                if k in "HNAOR": bar(u + W - s, u + W, yy - h, yy)
                if k in "HAER": bar(u + s, u + W - s, yy - h / 2 - s / 2, yy - h / 2 + s / 2)
                if k in "TEAORN": bar(u + s, u + W - s, yy - s, yy)
                if k in "LEO": bar(u + s, u + W - s, yy - h, yy - h + s)
            elif k not in "IV": bar(u + s, u + W, yy - (s if k in "TAOR" else h), yy - (0 if k in "TAOR" else h - s))
            u += (W if k not in "I" else s) + 0.16 + (0.35 if r.random() < 0.18 else 0)


def eros(b):
    BR, BL, ST, AL = 0x4A5B4E, 0x5C6E5E, 0xB3AC9E, 0xC2C6C9
    a0 = PI / 8
    def octa(prof, col, mat, n=8): b.lathe(prof, col, mat, sides=n, a0=a0, a1=a0 + 2 * PI, flat=True)
    # Granite steps, octagonal, each with a worn nosing.
    for r, y0, y1 in ((5.73, -0.2, 0.18), (5.2, 0.18, 0.4), (4.7, 0.4, 0.62), (4.2, 0.62, 0.84), (3.75, 0.84, 1.2)):
        octa([(r, y0), (r, y1 - 0.03), (r - 0.03, y1), (r - 0.75, y1)] if b.lod else [(r, y0), (r, y1), (r - 0.75, y1)], dim(ST, 0.92 + 0.02 * r / 2), "granite")
    octa([(3.05, 1.2), (0, 1.2)], ST, "granite")
    # The lower basin's bronze sides, swelling, with a rolled lip, dolphins and shells at its angles.
    octa([(2.35, 1.2), (2.45, 1.4), (2.2, 1.55), (2.3, 1.9), (2.7, 2.45), (2.95, 2.72), (2.98, 2.9), (2.85, 3.0), (2.6, 2.92)], BR, "bronze"); octa([(2.6, 2.92), (1.2, 2.86)], 0x3E5A60, "bronze")
    n = (8, 16, 28)[b.lod]
    b.lathe([(1.3, 2.9), (1.35, 3.1), (1.12, 3.3), (0.98, 3.8), (1.08, 4.3), (0.9, 4.8), (0.78, 5.2), (0.95, 5.45), (1.5, 5.68), (2.1, 5.95), (2.22, 6.1), (2.18, 6.22), (2.0, 6.18), (0.75, 6.12)], BR, "bronze", sides=n)
    b.lathe([(0.7, 6.1), (0.72, 6.3), (0.58, 6.5), (0.5, 6.95), (0.6, 7.25), (0.44, 7.6), (0.36, 7.95), (0.5, 8.05), (0.6, 8.15), (0.58, 8.28), (0.3, 8.36), (0.0, 8.42)], BR, "bronze", sides=n)
    if b.lod:
        for k in range(8):
            a = a0 + PI / 4 * k; c, s = math.cos(a), math.sin(a); P = lambda r, y, o=0: (r * c - o * s, y, r * s + o * c)
            b.tube([P(2.75, 2.5), P(2.7, 2.15), P(2.55, 1.75), P(2.75, 1.45)], [0.17, 0.15, 0.1, 0.06], BL, "bronze", 6); b.ball(P(2.8, 2.6), (0.2, 0.22, 0.2), BL, "bronze", 7, 4)     # a fish, its head at the lip
            b.tube([P(1.08, 4.35), P(1.45, 4.55), P(1.35, 4.95), P(0.98, 4.8)], [0.13, 0.12, 0.1, 0.05], BL, "bronze", 6)                                                                    # a scroll under the upper bowl
            if k % 2 == 0:                                                                                                                                                                 # cherubs round the stem
                b.ball(P(1.18, 3.95), 0.17, BL, "bronze", 7, 4); b.tube([P(1.15, 3.8), P(1.28, 3.5), P(1.2, 3.12)], [0.15, 0.2, 0.13], BL, "bronze", 7)
                b.tube([P(1.2, 3.72, 0.1), P(1.35, 3.55, 0.3), P(1.2, 3.7, 0.42)], 0.05, BL, "bronze", 5); b.tube([P(1.2, 3.72, -0.1), P(1.35, 3.55, -0.3), P(1.2, 3.7, -0.42)], 0.05, BL, "bronze", 5)
            for q in range(2): e = a + PI / 8 + (q - 0.5) * 0.22; b.tube([(2.12 * math.cos(e), 6.0, 2.12 * math.sin(e)), (2.24 * math.cos(e), 5.85, 2.24 * math.sin(e))], [0.1, 0.03], BL, "bronze", 5)
    # Anteros in aluminium, on the ball of his left foot, leaning into the shot; his bow in his left hand (+x).
    al = "aluminium"; m = (4, 9, 16)[b.lod]; T = lambda p, r, k=0: b.tube(p, r, AL, al, max(4, m - k))
    T([(0.0, 8.42, 0.0), (-0.02, 8.62, 0.0), (0.05, 9.0, 0.0), (0.0, 9.42, 0.0)], [0.05, 0.055, 0.075, 0.115], 1); T([(-0.06, 8.42, 0), (0.12, 8.44, 0)], [0.05, 0.035], 3)
    T([(-0.05, 9.42, 0.0), (-0.3, 9.12, -0.05), (-0.72, 9.02, 0.02), (-0.92, 9.12, 0.02)], [0.115, 0.08, 0.05, 0.035], 1)
    T([(-0.02, 9.36, 0), (0.05, 9.6, 0), (0.17, 9.88, 0), (0.24, 10.08, 0), (0.29, 10.16, 0)], [(0.125, 0.12), (0.105, 0.1), (0.15, 0.115), (0.12, 0.09), (0.05, 0.05)])
    T([(0.28, 10.12, 0), (0.36, 10.3, 0)], 0.05, 3); b.ball((0.41, 10.4, 0), (0.105, 0.135, 0.105), AL, al, m)
    T([(0.26, 10.05, 0.12), (0.62, 10.1, 0.16), (1.02, 10.2, 0.05)], [0.06, 0.045, 0.035], 3); T([(0.2, 10.04, -0.12), (-0.05, 9.95, -0.32), (0.3, 10.12, -0.36)], [0.06, 0.045, 0.035], 3)
    bow = [(1.02 + 0.32 * math.cos(t), 10.2 + 0.85 * math.sin(t), 0.05) for t in [(-1.45 + 2.9 * k / 8) for k in range(9)]]; T([(x - 0.3, y, z) for x, y, z in bow], [0.012 + 0.014 * math.sin(PI * k / 8) for k in range(9)], 5)
    for sg in (-1, 1):
        W = [(0.08, 9.95), (-0.18, 10.5), (-0.5, 10.95), (-0.72, 11.2), (-0.86, 10.95), (-0.8, 10.6), (-0.62, 10.25), (-0.4, 9.98), (-0.15, 9.78)]; P = [(x, y, sg * (0.1 + 0.5 * max(0, 0.1 - x) + 0.05 * i % 0.1)) for i, (x, y) in enumerate(W)]; Q = [(x, y, z + sg * 0.05) for x, y, z in P]
        for F, lk in ((P, -sg), (Q, sg)):
            for i in range(1, len(W) - 1): b.f([F[0], F[i], F[i + 1]], dim(AL, 0.9 if i % 2 else 1.0), al, (0, 0, lk))
        for i in range(len(W)): j = (i + 1) % len(W); b.f([P[i], P[j], Q[j], Q[i]], AL, al, (W[i][0] + W[j][0] + 0.8, W[i][1] + W[j][1] - 20.8, 0))
    T([(-0.1, 9.42, 0.1), (0.05, 9.36, 0.14), (0.16, 9.5, 0.05), (0.02, 9.2, -0.1), (-0.3, 9.25, -0.2)], [0.05, 0.06, 0.05, 0.06, 0.02], 4)


def albert_memorial(b):
    b.fine = (3, 5, 7)[b.lod]
    ST, GR, PK, GO, WH = 0xBDB6A8, 0xA8A49C, 0xA2766A, 0xC79A35, 0xDAD5CA
    # The steps: four broad flights (the ground is stepped 1.0 m a tier), each edged as five steps.
    tiers = [(31.0, -0.4, 1.0), (27.0, 1.0, 2.0), (23.0, 2.0, 3.0), (19.0, 3.0, 4.0), (10.5, 4.0, 5.0)]
    for i, (r, y0, y1) in enumerate(tiers):
        m = 1 if b.lod == 0 else 6; rn = tiers[i + 1][0] if i + 1 < len(tiers) else 0; step = 0.36
        for k in range(m):
            e = r - step * k; ya, yb = (y0 if k == 0 else y1 - (y1 - max(y0, y1 - 1)) * (m - k) / m), y1 - (y1 - max(y0, y1 - 1)) * (m - k - 1) / m; q = r - step * (k + 1) if k < m - 1 else rn
            b.prism(rect(-e, e, -e, e), ya, yb, dim(ST, 0.98 + 0.03 * (k % 2)), "granite", cap=False)
            if q > 0:
                for s4 in range(4):
                    with b.at(yaw=90 * s4): b.f([(-e, yb, -e), (e, yb, -e), (q, yb, -q), (-q, yb, -q)], dim(ST, 1.02), "granite", (0, 1, 0))
            else: b.f([(-e, yb, -e), (e, yb, -e), (e, yb, e), (-e, yb, e)], ST, "granite", (0, 1, 0))
    # The podium and its Frieze of Parnassus: a rank of poets and painters round it.
    p = 9.5; b.prism(rect(-p, p, -p, p), 5.0, 8.4, WH, "portland", cap=False)
    P = rect(-p, p, -p, p); b.run(P, [(0.32, 5.0), (0.32, 5.5), (0.1, 5.75), (0, 5.78)], GR, closed=True); b.cornice(P, 8.15, 0.95, 0.5, WH, True); b.f([(x, 9.1, z) for x, z in P], WH, "moulded", (0, 1, 0))
    if b.lod:
        c = 9 if b.lod == 1 else 15
        for s4 in range(4):
            with b.at(yaw=90 * s4):
                for k in range(c):
                    x = -7.6 + 15.2 * k / (c - 1)
                    with b.at(x, 5.76, -p - 0.05, 14 * (k % 3 - 1), (1, 1, 0.55)): b.figure(0, 0, 0, 0, 2.2 - 0.14 * (k % 3), dim(WH, 0.95 + 0.03 * (k % 2)), robe=k % 4 != 1, coat=True, arms=((0.04 + 0.07 * (k % 2), -0.1 - 0.12 * (k % 3), 0.12), (0.1, 0.02 * (k % 4) - 0.15, 0.14)))
    # The Continents at the outer corners and the Industries at the podium's: groups round a seated figure.
    for i, (sx, sz) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1))):
        x, z = sx * 25, sz * 25; yaw = math.degrees(math.atan2(sx, -sz))
        b.cbox(x, z, 7.0, 7.0, 1.0, 3.6, GR, "granite"); b.cbox(x, z, 5.7, 5.7, 3.6, 5.6, WH, "portland"); Q = rect(x - 2.85, x + 2.85, z - 2.85, z + 2.85); b.run(Q, [(0.25, 3.6), (0.25, 3.85), (0, 4.05)], WH, closed=True); b.cornice(Q, 5.35, 0.5, 0.25, WH, True); b.f([(u, 5.85, v) for u, v in Q], WH, "moulded", (0, 1, 0))
        with b.at(x, 5.85, z, yaw):
            beast = [("ox", 0xD3CEC2), ("bison", 0xD3CEC2), ("elephant", 0xD3CEC2), ("camel", 0xD3CEC2)][i]; big = 1.35 if beast[0] == "elephant" else 1.12; n = (5, 8, 14)[b.lod]
            b.tube([(0, 0.6, 1.5), (0, 0.8 * big, 1.1), (0, 0.95 * big, 0.0), (0, 1.05 * big, -0.9), (0, 0.9 * big, -1.25)], [(0.25, 0.3), (0.7, 0.75), (0.75, 0.85), (0.6, 0.75), (0.35, 0.45)], beast[1], "moulded", n)
            b.tube([(0, 1.2 * big, -1.1), (0, 1.25 * big, -1.55), (0, 0.85 * big, -1.95)], [(0.34, 0.4), (0.3, 0.34), (0.15, 0.17)], beast[1], "moulded", n)
            if beast[0] == "elephant": b.tube([(0, 1.2, -1.9), (0, 0.7, -2.15), (0, 0.25, -2.1), (0, 0.15, -2.35)], [0.16, 0.12, 0.09, 0.07], beast[1], "moulded", 7)
            if beast[0] == "camel": b.ball((0, 1.75, 0.1), (0.4, 0.45, 0.45), beast[1], "moulded", n, n // 2)
            if b.lod:
                for q in (-1, 1): b.tube([(q * 0.45, 0.5, -0.9), (q * 0.55, 0.18, -1.35), (q * 0.4, 0.14, -1.7)], [0.25, 0.17, 0.12], beast[1], "moulded", 7); b.ball((q * 0.62, 0.5, 0.95), (0.35, 0.5, 0.55), beast[1], "moulded", 8, 5); b.tube([(q * 0.26, 1.45 * big, -1.35), (q * 0.55, 1.6 * big, -1.35)], [0.1, 0.03], beast[1], "moulded", 5)
            b.figure(0, 1.6 * big - 0.15, 0.1, 0, 2.0, WH, seated=True, arms=((0.2, -0.1, 0.1), (0.1, 0.15, 0.12)))
            if b.lod == 0: four = ()
            else: four = ((-1.75, -1.3, -20), (1.75, -1.3, 20), (-1.8, 1.3, -120), (1.8, 1.3, 120))
            for q, (u, v, a) in enumerate(four): b.figure(u, 0, v, a, 2.15 - 0.1 * (q % 2), dim(WH, 0.98), robe=q != 1, coat=True, arms=((0.12, -0.12 + 0.1 * q % 0.2, 0.1), (0.15, 0.05, 0.12)))
        x, z = sx * 9.6, sz * 9.6
        b.cbox(x, z, 4.0, 4.0, 5.0, 8.7, WH, "portland") if b.lod else b.cbox(x, z, 4.0, 4.0, 5.0, 9.0, WH, "portland")
        if b.lod: b.cornice(rect(x - 2, x + 2, z - 2, z + 2), 8.6, 0.5, 0.25, WH, True)
        b.f([(x + u, 9.1, z + v) for u, v in ((-2, -2), (2, -2), (2, 2), (-2, 2))], WH, "moulded", (0, 1, 0))
        with b.at(x, 9.1, z, yaw):
            b.lathe([(1.2, 0), (0.9, 0.5), (0.5, 0.9)], dim(WH, 0.95), "moulded", 0, 0.3)
            b.figure(0, 0.75, 0.25, 0, 2.3, WH, arms=((0.2, 0.05, 0.1), (0.15, 0.2, 0.05)))
            for u, v, a, st in () if b.lod == 0 else ((-1.0, -0.7, -25, True), (1.05, -0.6, 25, False), (0.0, 1.3, 180, True)): b.figure(u, 0, v, a, 1.45 if st else 1.9, WH, seated=st, robe=st, coat=True, arms=((0.1, -0.1, 0.12), (0.18, -0.05, 0.1)))
    # Albert, gilt, seated under the canopy with the Exhibition's catalogue, looking south (towards the Hall).
    b.cbox(0, 0, 4.4, 4.4, 9.1, 12.3, WH, "portland"); Q = rect(-2.2, 2.2, -2.2, 2.2); b.run(Q, [(0.35, 9.1), (0.35, 9.5), (0, 9.8)], WH, closed=True); b.cornice(Q, 11.9, 0.45, 0.25, WH, True); b.f([(u, 12.34, v) for u, v in Q], WH, "moulded", (0, 1, 0))
    b.cbox(0, 0.15 - 0.0, 1.9, 1.7, 12.34, 13.7, GO, "gilt"); b.prism_z([(-0.95, 13.6), (0.95, 13.6), (0.95, 14.7), (0.55, 15.0), (0.0, 15.7), (-0.55, 15.0), (-0.95, 14.7)], -1.05, -0.8, GO, "gilt", back=True)
    if b.lod:
        for sx in (-1, 1): b.box(sx * 0.8, sx * 1.0, 13.6, 14.35, -0.9, 0.85, GO, "gilt"); b.lathe([(0.13, 14.7), (0.16, 14.9), (0.0, 15.3)], GO, "gilt", sx * 0.95, -0.92, 8)
        b.prism_z([(-0.6, 13.75), (0.6, 13.75), (0.6, 14.6), (0, 15.2), (-0.6, 14.6)], -1.1, -1.05, dim(GO, 0.72), "gilt")
    with b.at(0, 12.3, 0.2, 180): b.fine = None; b.figure(0, 0, 0, 0, 4.0, GO, "gilt", seated=True, arms=((0.1, -0.22, 0.2), (0.08, -0.2, 0.22)))
    b.fine = (3, 5, 7)[b.lod]
    b.box(-0.2, 0.2, 13.8, 13.85, 0.9 - 0.2, 0.9 + 0.2, 0xA6822B, "glow", skip="")
    # The four clustered granite columns that carry the canopy.
    for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, z = sx * 6, sz * 6; n = (6, 10, 16)[b.lod]
        b.lathe([(1.35, 9.1), (1.35, 9.5), (1.1, 9.8), (1.15, 10.0)], WH, "moulded", x, z, n)
        b.lathe([(0.62, 9.95), (0.62, 20.0)], PK, "granite", x, z, n)
        for k in range(4):
            a = PI / 4 + PI / 2 * k; u, v = x + 0.72 * math.cos(a), z + 0.72 * math.sin(a)
            if b.lod: b.lathe([(0.27, 9.95), (0.27, 19.8)], dim(PK, 0.75) if k % 2 else GR, "granite", u, v, n - 3)
        if b.lod: b.lathe([(0.75, 14.55), (0.75, 15.05)], GO, "gilt", x, z, n)
        b.lathe([(0.95, 19.8), (0.98, 20.1), (0.9, 20.3), (1.15, 21.0), (1.5, 21.4), (1.5, 21.62)], GO, "gilt", x, z, n)
        if b.lod:
            for k in range(8): a = PI / 4 * k; b.tube([(x + 0.92 * math.cos(a), 20.3, z + 0.92 * math.sin(a)), (x + 1.4 * math.cos(a), 21.1, z + 1.4 * math.sin(a))], [0.2, 0.09], dim(GO, 1.08), "gilt", 5)
    # The canopy: a trefoiled arch under a gable on each side, the tympanum in gold mosaic.
    for s4 in range(4):
        with b.at(yaw=90 * s4):
            z = -7.6; n = (4, 10, 18)[b.lod]; w = 4.9; A = [(-w * math.cos(PI * k / n), 21.62 + 2.6 * math.sin(PI * k / n)) for k in range(n + 1)]
            T = [(-7.6, 23.2)] + [(-7.6 + 15.2 * k / n, 23.2) for k in range(1, n)] + [(7.6, 23.2)]
            L = [(-7.6, 21.62)] + A + [(7.6, 21.62)]; slope = lambda x: 23.0 + (7.6 - abs(x)) * 1.0
            for a, c in zip(L, L[1:]):
                xa, xb = (a[0], c[0]) if abs(a[0] - c[0]) > 1e-6 else (a[0], c[0]); b.f([(a[0], a[1], z), (c[0], c[1], z), (c[0], 24.4, z), (a[0], 24.4, z)], WH, "portland", (0, 0, -1)); b.f([(a[0], a[1], z), (c[0], c[1], z), (c[0], c[1], z + 1.0), (a[0], a[1], z + 1.0)], dim(GO, 0.8), "gilt", (0, -1, 0))
            b.f([(-7.6, 21.62, z + 1.0), (7.6, 21.62, z + 1.0), (7.6, 24.4, z + 1.0), (-7.6, 24.4, z + 1.0)], dim(GO, 0.7), "gilt", (0, 0, 1)) if False else None
            b.f([(-6.3, 24.4, z), (6.3, 24.4, z), (0, 30.4, z)], 0xB98F34, "gilt", (0, 0, -1))
            if b.lod:
                MOS = [0x2F5C8C, 0x8C2E2A, 0xE0DBC8, 0x2E6B4C, 0x6A3D78]
                b.tube([(math.cos(t) * 1.55, 26.3 + math.sin(t) * 1.55, z - 0.05) for t in [2 * PI * k / (2 * n) for k in range(2 * n + 1)]], 0.13, 0x2F5C8C, "gilt", 4, caps=False)
                b.figure(0, 24.75, z - 0.02, 0, 2.6, MOS[s4], "gilt", seated=True)
                for sx in (-1, 1): b.figure(sx * 2.6, 24.5, z - 0.02, 0, 1.9, MOS[(s4 + 2) % 5], "gilt"); b.figure(sx * 4.0, 24.5, z - 0.02, 0, 1.15, MOS[(s4 + 3) % 5], "gilt", seated=True)
            for sx in (-1, 1):
                a, c = (sx * 7.7, 23.1), (0, 30.75); b.prism_z([a, c, (0, 31.5), (sx * 7.7, 23.85)] if sx < 0 else [c, a, (7.7, 23.85), (0, 31.5)], z - 0.35, z + 0.25, WH)
                if b.lod:
                    for k in range(1, 8 if b.lod == 1 else 12): m = 8 if b.lod == 1 else 12; q = lerp((sx * 7.7, 23.85), (0, 31.5), k / m); b.ball((q[0], q[1] + 0.12, z - 0.1), (0.2, 0.26, 0.16), GO, "gilt", 4, 2)
                b.f([(sx * 7.7, 23.7, z + 0.2), (0, 31.3, z + 0.2), (0, 31.3, 0)], 0x5F6672, "lead-roof", (sx, 1, 0))
            b.run([(-7.6, z), (7.6, z)], [(0, 23.0), (0.2, 23.1), (0.2, 23.3), (0, 23.4)], GO, "gilt", caps=False)
            b.lathe([(0.12, 31.4), (0.3, 31.8), (0.1, 32.2), (0.0, 33.0)], GO, "gilt", 0, z, (4, 6, 10)[b.lod])
            # Gilt angels climb the spire; pinnacles stand on the corners.
            if b.lod: b.figure(0, 35.9, -2.75, 0, 2.1, GO, "gilt", wings=True, arms=((0.12, 0.3, 0.05), (0.12, 0.3, 0.05))); b.figure(0, 43.2, -1.35, 0, 1.6, GO, "gilt", wings=True, arms=((0.1, 0.3, 0.0), (0.1, 0.3, 0.0)))
    b.f([(-7, 23.4, -7), (7, 23.4, -7), (7, 23.4, 7), (-7, 23.4, 7)], 0x2A3C66, "plain", (0, -1, 0))
    b.f([(-6, 21.7, -6.0), (6, 21.7, -6.0), (6, 21.7, 6), (-6, 21.7, 6)], 0x243A6A, "plain", (0, -1, 0)) if False else None
    for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, z = sx * 6.7, sz * 6.7; k8 = dict(sides=8, a0=PI / 8, a1=PI / 8 + 2 * PI, flat=True)
        b.cbox(x, z, 1.9, 1.9, 21.62, 25.2, WH, "portland"); b.cornice(rect(x - .95, x + .95, z - .95, z + .95), 24.9, 0.4, 0.2, WH, True) if b.lod else None
        if b.lod:
            for k in range(4): a = PI / 4 + PI / 2 * k; b.tube([(x + 0.72 * math.cos(a), 25.2, z + 0.72 * math.sin(a)), (x + 0.72 * math.cos(a), 28.0, z + 0.72 * math.sin(a))], 0.12, PK, "granite", 6, caps=False)
            b.figure(x, 25.3, z, math.degrees(math.atan2(sx, -sz)), 2.2, GO, "gilt")
        else: b.cbox(x, z, 1.2, 1.2, 25.2, 28.0, WH, "portland")
        b.lathe([(1.05, 27.9), (1.05, 28.3), (0.75, 28.6), (0.3, 31.6), (0.32, 31.8), (0.12, 32.1), (0.2, 32.5), (0.0, 33.7)], GO, "gilt", x, z, **(k8 if b.lod else dict(sides=4)))
    k8 = dict(sides=8, a0=PI / 8, a1=PI / 8 + 2 * PI, flat=True)
    b.lathe([(3.4, 28.4), (3.0, 31.6), (2.9, 34.6), (3.25, 35.0), (3.25, 35.5), (2.3, 36.0)], WH, "portland", **k8)
    b.lathe([(2.2, 35.9), (1.55, 42.3), (1.75, 42.55), (1.75, 43.0), (1.1, 43.4)], GO, "gilt", **k8); b.lathe([(1.0, 43.3), (0.42, 49.6), (0.62, 49.8), (0.62, 50.1), (0.3, 50.4), (0.42, 50.75), (0.12, 51.0)], GO, "gilt", **k8)
    if b.lod:
        for k in range(8):
            a = PI / 8 + PI / 4 * k; c, s = math.cos(a), math.sin(a)
            for r0, y0, r1, y1, m in ((2.2, 36.0, 1.55, 42.3, 6), (1.0, 43.4, 0.42, 49.6, 6)):
                for q in range(1, m if b.lod == 1 else 2 * m): t = q / (m if b.lod == 1 else 2 * m); r = r0 + (r1 - r0) * t; b.ball((r * c, y0 + (y1 - y0) * t, r * s), 0.12 if r0 > 2 else 0.09, dim(GO, 1.1), "gilt", 4, 2)
            a += PI / 8; c, s = math.cos(a), math.sin(a); b.tube([(2.86 * c, 29.3, 2.86 * s), (2.72 * c, 34.4, 2.72 * s)], 0.14, 0x32507E, "granite", 6, caps=False)
    b.box(-0.14, 0.14, 50.9, 54.0, -0.14, 0.14, GO, "gilt"); b.box(-0.95, 0.95, 52.5, 52.85, -0.12, 0.12, GO, "gilt", skip="")
    if b.lod: [b.ball(p, 0.2, GO, "gilt", 6, 4) for p in ((-0.98, 52.68, 0), (0.98, 52.68, 0), (0, 53.95, 0))]
