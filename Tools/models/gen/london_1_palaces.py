"""The Houses of Parliament, Buckingham Palace and Battersea Power Station."""
from london_1_kit import *

HS, HD, HW = 0xC4AB80, 0xAF976C, 0xD2BE95          # Anston stone: the wall, its shadowed panels, its mouldings
IRON, GILT = 0x59616A, 0xD3A63A


def pinnacle(b, x, y, z, h, w=0.42, col=HW, gilt=True):
    """A square shaft with a crocketed spirelet, gilded at its tip."""
    k = dict(sides=4, a0=PI / 4, a1=2 * PI + PI / 4, flat=True); r = w * 1.414
    b.lathe([(r, y), (r, y + h * 0.42), (r * 1.25, y + h * 0.46), (r * 0.85, y + h * 0.5), (0, y + h)] if b.lod > 1 or b.lod and w > 0.4 else [(r, y), (r * 1.1, y + h * 0.46), (0, y + h)], col, "moulded", x, z, **k)
    if b.lod > 1:
        for t in (0.7,): s = r * 0.85 * (1 - t) / 0.5 + 0.09; b.lathe([(s * 0.8, y + h * t), (s * 1.25, y + h * t + 0.12), (s * 0.8, y + h * t + 0.2)], col, "moulded", x, z, **k)
    if gilt and b.lod > 1: b.lathe([(0.11, y + h * 0.94), (0.02, y + h * 1.1)], GILT, "gilt", x, z, 4)


def perp(b, a, c, y0, y1, bay, rows, pin=4.6, butt=0.9, ends=True, wallmat="portland"):
    """A Perpendicular front from a to c: tall mullioned lights between buttresses, traceried bands, a pierced parapet."""
    with b.seg(a, c) as L:
        if b.lod == 0: bay *= 2
        n = max(1, round(L / bay)); w = L / n; ops = []; fr = 0xBCA57B
        for k in range(n):
            x = w * (k + 0.5)
            for y, h, ww in rows:
                if b.lod == 0: ops.append(O(x, y, ww * 1.5, h)); continue
                ops.append(O(x, y, ww, h, "seg", d=0.38, frame=fr, bars=(2, 1), tint=0xC4CDD2))
        b.wall(0, L, y0, y1, ops, HS, wallmat)
        if b.lod == 0: b.run([(0, 0), (L, 0)], [(0, y1 - 0.9), (0.3, y1 - 0.7), (0.3, y1 + 1.1), (-0.3, y1 + 1.1)], HW, caps=False)
        if b.lod:
            tops = sorted({round(y + h, 2) for y, h, _ in rows})
            for y, h, ww in rows:                               # panels of blind tracery in the band over each storey
                nxt = min([r[0] for r in rows if r[0] > y + h] + [y1 - 0.6]); gap = nxt - (y + h)
                if gap > 0.9:
                    b.run([(0, 0), (L, 0)], [(0, y + h + 0.28), (0.2, y + h + 0.36), (0, y + h + 0.52)], HW, caps=False)
                    if gap > 1.5:
                        for k in range(n):
                            m = 3; x0 = w * (k + 0.5) - ww / 2 - 0.3; s = (ww + 0.6) / m
                            for j in range(m): p, q, u, v = x0 + s * j + 0.1, x0 + s * (j + 1) - 0.1, y + h + 0.68, min(nxt - 0.25, y + h + 2.2); b.f([(p, u, -0.012), (q, u, -0.012), (q, v - 0.2, -0.012), ((p + q) / 2, v, -0.012), (p, v - 0.2, -0.012)], dim(HD, 0.72), "moulded", (0, 0, -1))
            b.run([(0, 0), (L, 0)], [(0, y1 - 0.55), (0.32, y1 - 0.35), (0.32, y1 - 0.1), (0.12, y1), (0.12, y1 + 1.0), (0.2, y1 + 1.05), (0.2, y1 + 1.2), (-0.25, y1 + 1.2), (-0.25, y1)], HW, caps=False)
            m = round(L / (2.5 if b.lod == 1 else 1.7))
            for k in range(m): p, q = L * (k + 0.22) / m, L * (k + 0.78) / m; b.f([(p, y1 + 0.18, -0.135), (q, y1 + 0.18, -0.135), (q, y1 + 0.85, -0.135), (p, y1 + 0.85, -0.135)], dim(HD, 0.55), "moulded", (0, 0, -1))
        for k in range(0 if ends else 1, n + (1 if ends else 0)):
            x = w * k
            if b.lod: b.box(x - butt / 2, x + butt / 2, y0, y0 + (y1 - y0) * 0.45, -0.95, 0, HW, wallmat, skip="bs"); b.box(x - butt * 0.4, x + butt * 0.4, y0 + (y1 - y0) * 0.45, y1 + 0.6, -0.65, 0, HW, wallmat, skip="bs")
            else: b.box(x - butt / 2, x + butt / 2, y0, y1 + 0.6, -0.7, 0, HW, wallmat, skip="bst")
            if pin: pinnacle(b, x, y1 + 0.5, -0.33, pin, 0.33 if b.lod else 0.45, gilt=b.lod > 1 or k % 2 == 0)


def ridge_roof(b, x0, x1, z0, z1, y, h, hip=0.0):
    b.hip(x0, x1, z0, z1, y, h, hip, IRON, "lead-roof", dim(IRON, 0.8))
    if b.lod and z1 - z0 > 60:                                    # ventilator turrets and rib seams along the ridge
        xm = (x0 + x1) / 2; m = round((z1 - z0) / 25)
        for k in range(m):
            z = z0 + (z1 - z0) * (k + 0.5) / m; b.lathe([(0.95, y + h - 1.0), (0.95, y + h + 1.3), (1.15, y + h + 1.4), (1.05, y + h + 1.6), (0.1, y + h + 4.4), (0, y + h + 4.6)], IRON, "lead-roof", xm, z, 8, flat=True)
        s = 4.2 if b.lod == 1 else 3.4; m = round((z1 - z0) / s)
        for sg, xe in ((-1, x0), (1, x1)):
            for k in range(1, m): z = z0 + (z1 - z0) * k / m; b.beam((xe, y + 0.05, z), (xm, y + h + 0.05, z), 0.14, 0.12, dim(IRON, 1.12), "lead-roof", up=(sg, 1, 0), caps=False, skip=(0,))


def turret(b, x, z, y0, y1, r, cap=6.0, col=HW):
    """An octagonal turret, ringed and panelled, under an ogee cap with a gilded vane."""
    n = 8 if b.lod else 5; k = dict(sides=n, a0=PI / 8, a1=2 * PI + PI / 8, flat=True)
    b.lathe([(r, y0), (r, y1)], col, "portland", x, z, **k)
    if b.lod:
        m = max(1, round((y1 - y0) / 12))
        for i in range(1, m + 1): y = y0 + (y1 - y0) * i / m - 0.4; b.lathe([(r, y - 0.3), (r * 1.13, y), (r * 1.13, y + 0.3), (r, y + 0.45)], col, "moulded", x, z, **k)
        b.lathe([(r * 1.0, y1), (r * 0.78, y1 + cap * 0.16), (r * 0.62, y1 + cap * 0.32), (r * 0.3, y1 + cap * 0.55), (r * 0.12, y1 + cap * 0.85), (0, y1 + cap)], dim(col, 0.94), "moulded", x, z, **k); b.lathe([(0.16, y1 + cap * 0.93), (0.25, y1 + cap), (0, y1 + cap * 1.12)], GILT, "gilt", x, z, 6)
        for i in range(8): a = PI / 4 * i + PI / 8; pinnacle(b, x + r * 0.95 * math.cos(a), y1 - 0.1, z + r * 0.95 * math.sin(a), cap * 0.42, r * 0.1, gilt=False) if r > 2 else None
    else: b.lathe([(r, y1), (0, y1 + cap)], dim(col, 0.94), "moulded", x, z, **k)


def parliament(b):
    b.thrift = True; b.foot = 0; far = b.lod == 0; R3 = [(0.9, 2.4, 2.3), (5.2, 5.6, 2.9), (14.3, 5.2, 2.9)]; R2 = [(1.2, 3.0, 2.2), (7.0, 4.6, 2.2), (14.6, 4.2, 2.2)] if not far else [(1.2, 17.6, 1.8)]
    if far: R3 = [(0.9, 9.9, 2.4), (14.3, 5.2, 2.4)]
    Y = 24.0
    # The river front, from end pavilion to end pavilion, with the three towers of its middle standing forward.
    P = [(118.0, 10.0, 31.0, 9.0), (64.0, 7.5, 29.0, 8.0), (0.0, 7.5, 29.0, 8.0), (-64.0, 7.5, 29.0, 8.0), (-118.0, 10.0, 31.0, 9.0)]; X = 30.0
    zs = [-126.0] + [v for z, h, *_ in P[::-1] for v in (z - h, z + h)] + [126.0]
    for a, c in zip(zs[::2], zs[1::2]):
        if c - a > 3: perp(b, (X, a), (X, c), -1, Y, 5.9, R3, ends=False)
    for z, h, t, rf in P:
        y1 = t; r = R3 + ([(24.2, 4.4, 2.6)] if t > 30 else [(23.2, 3.6, 2.6)]); perp(b, (33.0, z - h), (33.0, z + h), -1, y1, 5.0, r, ends=False)
        with b.seg((26.0, z - h), (33.0, z - h)) as L: b.wall(0, L, -1, y1 + 1.1, [], HS)
        with b.seg((33.0, z + h), (26.0, z + h)) as L: b.wall(0, L, -1, y1 + 1.1, [], HS)
        for s in (-1, 1): turret(b, 32.8, z + s * h, -1, y1 + 3.2, 1.3, 4.4)
        b.hip(22.0, 33.0, z - h, z + h, y1 + 0.3, rf, 4.6, IRON, "lead-roof", dim(IRON, 1.25)); b.f([(22, Y, z + h), (22, Y, z - h), (22, y1 + 0.4, z - h), (22, y1 + 0.4, z + h)], HS, "portland", (-1, 0, 0))
        for s in (-1, 1): b.f([(22, Y, z + s * h), (26, Y, z + s * h), (26, y1 + 0.4, z + s * h), (22, y1 + 0.4, z + s * h)], HS, "portland", (0, 0, s))
    # The two ends, the west front to Old Palace Yard, and the ranges round the courts within.
    for z, s in ((-126.0, -1), (126.0, 1)):
        a, c = ((-30.0, z), (30.0, z)) if s < 0 else ((30.0, z), (-0.5, z)); perp(b, a, c, -1, Y, 5.0, R3, ends=False); perp(b, *(((-30, -114), (-30, -126)) if s < 0 else ((-30, 104), (-30, 100))), -1, Y, 5.0, R3 if s < 0 else [], ends=False)
        b.hip(-30, 23.0, *sorted((z, z - s * 12)), Y + 0.1, 7.0, 6.0, IRON, "lead-roof") if s < 0 else b.hip(-1, 23.0, 114, 126, Y + 0.1, 7.0, 6.0, IRON, "lead-roof")
    with b.level(1): perp(b, (-30.0, 100.0), (-30.0, -114.0), -1, Y, 7.1, R2, ends=False)
    q = 12.0 if not far else 26.0
    for a, c in (((14, 114), (14, -114)), ((-14, -114), (-14, 104)), ((6, -100), (6, 100)), ((-6, 100), (-6, -100))):      # the courts' plainer walls
        with b.seg(a, c) as L, b.level(0): b.facade(L, -1, Y, q, [(2.0, 3.2, 2.0, dict(d=0.3)), (8.2, 4.2, 2.0, dict(d=0.3)), (15.4, 4.0, 2.0, dict(d=0.3))] if not far and abs(a[0]) > 6 else [], dim(HS, 0.93))
    for z, s in ((-114, 1), (114, -1)):
        with b.seg(*(((14, z), (-14, z)) if s > 0 else ((-0.5, z), (14, z)))) as L: b.wall(0, L, -1, Y, [], dim(HS, 0.93))
    for z in (-84, -42, 0, 42, 84):
        for x in (-10, 10):
            for s in (-1, 1): b.f([(x - 4, -1, z + 5 * s), (x + 4, -1, z + 5 * s), (x + 4, Y, z + 5 * s), (x - 4, Y, z + 5 * s)], dim(HS, 0.93), "portland", (0, 0, s))
            b.f([(x - 4, Y, z - 5), (x + 4, Y, z - 5), (x + 4, Y, z + 5), (x - 4, Y, z + 5)], IRON, "lead-roof", (0, 1, 0))
    for x0, x1, z0, z1, h in ((14, 30, -114, 114, 8.6), (-30, -14, -114, 104, 8.6), (-6, 6, -100, 100, 8.4)): ridge_roof(b, x0, x1, z0, z1, Y + 0.1, h, 7.0 if x0 == -6 else 0.0)
    if not far:
        for x in (15.5, -15.5):                                   # chimney stacks like little towers down the courts' side
            for k in range(8): z = -98 + 28 * k; b.cbox(x, z, 1.5, 2.6, 23, 33.0, HW, "portland", skip="bt"); b.run(rect(x - 0.75, x + 0.75, z - 1.3, z + 1.3), [(0, 32.4), (0.25, 32.6), (0.25, 33.0), (-0.75, 33.1)], HW, closed=True)
    # The Victoria Tower: three tiers of great windows over the Sovereign's Entrance, turrets at its corners, an iron crown.
    T = rect(-23.5, -0.5, 104.5, 127.5)
    for i in range(4):
        with b.seg(T[i], T[(i + 1) % 4]) as L:
            south = i == 2; ops = [O(L / 2, 0, 9.0, 17.0, "gothic", d=2.2, fill=0x3A332A, trim=0.8, frame=False)] if south else []
            tiers = ((24.0, 10.4), (38.0, 10.4), (52.0, 10.4), (66.0, 13.4))
            for y, h in tiers: ops += [O(L / 2 + s * 6.1, y, 3.2, h, "gothic", d=0.8, frame=0xBCA57B, bars=(1, 4) if not far else (0, 0), trim=0.2, tint=0x9FA9AE) for s in (-1, 0, 1)]
            b.wall(0, L, -1, 86.6, ops, HS)
            if south and not far:                               # the inner orders of the great arch and its gates
                for o_, d_ in ((3.9, 0.7), (3.4, 1.4)): b.wall(L / 2 - 4.5, L / 2 + 4.5, 0, 16.9, [O(L / 2, 0, o_ * 2, 8.0 + o_ * 2, "gothic", d=0.6, fill="void", frame=False)], HD, z=d_)
            if not far:
                for y in (20.5, 35.6, 49.6, 63.4, 81.6): b.run([(0, 0), (L, 0)], [(0, y), (0.3, y + 0.15), (0.35, y + 0.5), (0, y + 0.75)], HW, caps=False)
                for y in (21.6, 36.6, 50.6, 64.3, 82.7):
                    m = 13
                    for j in range(m): p, r_ = 2.6 + (L - 5.2) * (j + 0.14) / m, 2.6 + (L - 5.2) * (j + 0.86) / m; v = y + (1.15 if y < 82 else 2.9); b.f([(p, y, -0.015), (r_, y, -0.015), (r_, v - 0.4, -0.015), ((p + r_) / 2, v, -0.015), (p, v - 0.4, -0.015)], dim(HD, 0.68), "moulded", (0, 0, -1))
                for x in (L / 2 - 9.0, L / 2 - 3.05, L / 2 + 3.05, L / 2 + 9.0): b.box(x - 0.42, x + 0.42, 20.5 if south else -1, 87.4, -0.6, 0, HW, "portland", skip="bs"); pinnacle(b, x, 87.2, -0.3, 4.6, 0.36)
            b.run([(0, 0), (L, 0)], [(0, 85.9), (0.55, 86.3), (0.55, 86.8), (0.25, 86.9), (0.25, 88.2), (-0.3, 88.2), (-0.3, 86.6)], HW, caps=False)
    for x in (-23.5, -0.5):
        for z in (104.5, 127.5): turret(b, x, z, -1, 94.0, 2.45, 7.2)
    b.hip(-22.5, -1.5, 105.5, 126.5, 86.7, 5.4, 8.6, IRON, "lead-roof", GILT if not far else None); b.flag(-12, 92, 109.0, 116, 8.6, 4.6)
    # The Central Tower: an octagon of tall lights, flying up into a spire.
    a8 = lambda r, c=(0, -12): [(c[0] + r * math.cos(PI / 8 + PI / 4 * k), c[1] + r * math.sin(PI / 8 + PI / 4 * k)) for k in range(8)]; k8 = dict(sides=8, a0=PI / 8, a1=2 * PI + PI / 8, flat=True)
    b.lathe([(10.0, 20.0), (10.0, 30.0), (8.8, 31.4)], HS, "portland", 0, -12, **k8); A = a8(8.8)
    for i in range(8):
        with b.seg(A[i], A[(i + 1) % 8]) as L:
            b.wall(0, L, 31, 62, [O(L / 2, 35, 3.4, 21.5, "gothic", d=0.6, frame=0xBCA57B, bars=(1, 5) if not far else (0, 0), trim=0.25, tint=0x9FA9AE)], HS)
        x, z = A[i]; dx, dz = (x) / 8.8, (z + 12) / 8.8; b.lathe([(1.05, 28), (1.05, 62.0)], HW, "portland", x, z, sides=6 if not far else 4, flat=True); pinnacle(b, x, 61.8, z, 9.0, 0.62)
    b.lathe([(8.8, 61.4), (9.5, 61.9), (9.5, 63.1), (8.6, 63.4)], HW, "moulded", 0, -12, **k8); b.lathe([(7.4, 63.3), (5.5, 70.0), (4.6, 73.0), (4.9, 73.4), (4.3, 73.9), (0.35, 88.6)] if not far else [(7.4, 63.3), (0, 89)], HS, "portland", 0, -12, **k8)
    if not far:
        for i in range(8):
            a = PI / 8 + PI / 4 * i; b.tube([(7.45 * math.cos(a), 63.3, -12 + 7.45 * math.sin(a)), (4.65 * math.cos(a), 73, -12 + 4.65 * math.sin(a)), (0.4 * math.cos(a), 88.6, -12 + 0.4 * math.sin(a))], [0.22, 0.2, 0.12], HW, "moulded", 4, caps=False)
            with b.at(0, 0, -12, 45 * i): b.box(-0.9, 0.9, 64.5, 68.6, -6.9, -5.2, HW, "portland", skip="bst"); b.f([(-0.6, 64.9, -6.93), (0.6, 64.9, -6.93), (0.6, 67.6, -6.93), (0, 68.5, -6.93), (-0.6, 67.6, -6.93)], 0x24272A, "moulded", (0, 0, -1)); b.prism_z([(-1.15, 68.5), (1.15, 68.5), (0, 71.2)], -7.05, -4.9, HW)
    b.lathe([(0.35, 88.5), (0.6, 88.9), (0.3, 89.3), (0, 90.4)], GILT, "gilt", 0, -12, 6)
    # Westminster Hall: buttressed flanks, its great roof, and the north front's window between two towers.
    E = 19.0
    for a, c in (((-32, -117), (-32, -43)), ((-52, -43), (-52, -117))):
        with b.seg(a, c) as L:
            b.facade(L, -1, E, L / 9 if not far else L / 5, [(11.0, 5.2, 3.0, dict(arch="gothic", d=0.5, frame=0xBCA57B, bars=(1, 1) if not far else (0, 0)))], HS)
            for k in range(1, 9):
                x = L * k / 9; b.prism_z([(x - 0.7, -1), (x + 0.7, -1), (x + 0.7, 14.5), (x - 0.7, 14.5)], -2.1, 0, HW, "portland") if not far else b.box(x - .7, x + .7, -1, 14.5, -2, 0, HW, "portland", skip="bs")
                if not far: b.f([(x - 0.7, 14.5, -2.1), (x + 0.7, 14.5, -2.1), (x + 0.7, 17.0, 0), (x - 0.7, 17.0, 0)], HW, "portland", (0, 1, -1))
            b.run([(0, 0), (L, 0)], [(0, E - 0.6), (0.35, E - 0.4), (0.35, E + 0.7), (-0.2, E + 0.7)], HW, caps=False)
    b.hip(-52.2, -31.8, -116.2, -43, E + 0.1, 12.0, 0.0, 0x6E777E, "slate-roof", IRON)
    for z, s in ((-117, -1), (-43, 1)):
        with b.seg(*(((-52, z), (-32, z)) if s < 0 else ((-32, z), (-52, z)))) as L:
            b.wall(0, L, -1, E, [O(L / 2, 0, 3.6, 6.4, "gothic", d=1.0, fill=0x3A2C20, trim=0.5), O(L / 2, 9.0, 9.0, E - 9.05, d=0.7, frame=0xBCA57B, bars=(5, 3) if not far else (0, 0), cells=(3, 3), tint=0xB4BEC4)] if s < 0 else [], HS)
            if s < 0:                                             # the window's head runs up into the gable
                for sg in (-1, 1): b.f([(L / 2 + sg * 10.2, E, 0), (L / 2 + sg * 4.5, E, 0), (L / 2 + sg * 4.2, E + 2.4, 0), (L / 2 + sg * 2.6, E + 4.9, 0), (L / 2, E + 6.6, 0), (L / 2, E + 12.0, 0)], HS, "portland", (0, 0, -1))
                H = [(L / 2 - 4.5, E - 0.05), (L / 2 + 4.5, E - 0.05), (L / 2 + 4.2, E + 2.4), (L / 2 + 2.6, E + 4.9), (L / 2, E + 6.6), (L / 2 - 2.6, E + 4.9), (L / 2 - 4.2, E + 2.4)]; b.glass(H, L / 2 - 4.5, L / 2 + 4.5, E, E + 6.6, 0.55 if not far else -0.01, 0xB4BEC4)
                if not far:
                    for k in range(1, 6): x = L / 2 - 4.5 + 1.5 * k; t = E + 6.6 * (1 - (abs(x - L / 2) / 4.7) ** 1.6); b.box(x - 0.09, x + 0.09, E, t, 0.4, 0.55, HW, "moulded", skip="stb")
                    for u, v in zip(H[1:], H[2:] + H[:1]):
                        if v[1] > E or u[1] > E: b.beam((*u, 0.1), (*v, 0.1), 0.5, 0.7, HW, "moulded", up=(0, 0, 1), caps=False)
            else: b.f([(0, E, 0), (L, E, 0), (L / 2, E + 12.0, 0)], HS, "portland", (0, 0, -1))
    for x in (-49.5, -34.5):
        for k in range(4):
            with b.at(x, 0, -116, 90 * k): b.wall(-2.5, 2.5, -1, 27.4, [O(0, y, 1.1, 3.4, "gothic", d=0.4, tint=0x9FA9AE) for y in (8.0, 15.0)] + [O(0, 21.2, 1.6, 4.2, "gothic", d=0.4, fill=0x24272A)] if not far else [], HW, z=-2.5); b.run([(-2.5, -2.5), (2.5, -2.5)], [(0, 27.0), (0.3, 27.2), (0.3, 28.4), (-0.2, 28.4)], HW, caps=False)
        b.lathe([(3.3, 27.6), (0, 33.6)], IRON, "lead-roof", x, -116, 4, a0=PI / 4, a1=2 * PI + PI / 4, flat=True)
        for sx in (-1, 1):
            for sz in (-1, 1): pinnacle(b, x + sx * 2.4, 28.0, -116 + sz * 2.4, 3.6, 0.36)
    b.bring("houses-of-parliament", lambda m, P, c: (m not in ("leaves", "sway") and (P[0][1] < 5 and max(p[1] for p in P) < 6 and max(p[2] for p in P) < -119 and max(p[0] for p in P) < -36)))
    for k, (x, y, z, t) in enumerate(b.places("houses-of-parliament")): b.tree(x, y + 0.2, z, 10.4, 3.4, k + 3)


BIG = [(-94.0, -26.0), (-81.59, -51.71), (-78.41, -58.29), (-66.0, -84.0), (-51.55, -84.0), (-45.05, -84.0), (41.45, -84.0), (47.95, -84.0), (68.0, -84.0), (78.3, -54.45), (80.7, -47.55)]
SMALL = [(-89.95, -34.38), (-85.9, -42.75), (-74.1, -67.25), (-70.05, -75.6), (-32.4, -84.0), (-20.4, -84.0), (16.8, -84.0), (28.8, -84.0), (58.3, -84.0), (71.36, -74.35), (74.72, -64.7), (84.28, -37.3), (87.64, -27.65)]
MAIN = [(-7.4, -84.0), (3.8, -84.0)]


def forecourt(b, col):
    """The railings to the Mall: iron bars with gilded spearheads on a stone kerb, between piers with urns and lanterns, and
    five pairs of gates; the middle ones under a gilded overthrow with a crowned shield."""
    IR = 0x1B1C20; far = b.lod == 0; hi = b.lod > 1; lean = not (far or hi or b.detail)
    walls = [((-66.0, -84.0), (-51.55, -84.0)), ((-45.05, -84.0), (-7.4, -84.0)), ((3.8, -84.0), (41.45, -84.0)), ((47.95, -84.0), (68.0, -84.0)), ((-78.41, -58.29), (-66.0, -84.0)), ((-94.0, -26.0), (-81.59, -51.71)), ((68.0, -84.0), (78.3, -54.45)), ((80.7, -47.55), (87.64, -27.65))]
    for a, c in walls:
        with b.seg(a, c) as L:
            b.box(0, L, -0.6, 0.85, -0.27, 0.27, col, "portland", skip="ewb"); b.box(0, L, 0.85, 0.97, -0.33, 0.33, dim(col, 1.04), "moulded", skip="ew")
            if far: b.box(0, L, 1.0, 3.0, -0.01, 0.01, 0x3A3A3C, "iron", skip="tbew"); continue
            for y in (1.28, 2.95): b.box(0, L, y, y + 0.09, -0.045, 0.045, IR, "iron", skip="ew")
            n = round(L / (0.24 if hi else 0.5))
            for k in range(n):
                x = L * (k + 0.5) / n; tall = k % 6 == 0; y1 = 3.4 if tall else 3.2
                if x < 0.5 or x > L - 0.5: continue
                if lean: [b.f([(x - 0.03, 0.97, 0.008 * q), (x + 0.03, 0.97, 0.008 * q), (x + 0.03, y1, 0.008 * q), (x - 0.03, y1, 0.008 * q)], IR, "iron", (0, 0, q)) for q in (-1, 1)]
                else: b.lathe([(0.03, 0.97), (0.03, y1)], IR, "iron", x, 0, 3, flat=True)
                if lean: [b.f([(x - 0.065, y1 - 0.02, 0.008 * q), (x + 0.065, y1 - 0.02, 0.008 * q), (x, y1 + (0.46 if tall else 0.36), 0.008 * q)], GILT, "gilt", (0, 0, q)) for q in (-1, 1)]
                else: b.lathe([(0.03, y1), (0.075, y1 + 0.1), (0, y1 + (0.48 if tall else 0.38))] if hi else [(0.062, y1 - 0.02), (0, y1 + (0.46 if tall else 0.36))], GILT, "gilt", x, 0, 4 if hi else 3)
    ang = {(-81.59, -51.71): 26, (-78.41, -58.29): 26, (-94.0, -26.0): 26, (-89.95, -34.38): 26, (-85.9, -42.75): 26, (-74.1, -67.25): 26, (-70.05, -75.6): 26, (78.3, -54.45): -19, (80.7, -47.55): -19, (71.36, -74.35): -19, (74.72, -64.7): -19, (84.28, -37.3): -19, (87.64, -27.65): -19}
    for P, w, y1 in ((BIG, 1.3, 4.5), (SMALL, 0.85, 3.6), (MAIN, 2.0, 6.1)):
        for x, z in P:
            with b.at(x, 0, z, -ang.get((x, z), 0)):
                h = w / 2; lit = w > 1.9 or w > 1 and (x, z) not in (BIG[0], BIG[3], BIG[8]); top = y1 + 0.3
                b.cbox(0, 0, w, w, 0.9 if not far else -0.6, y1, col, "portland", skip="bt")
                if far: b.cbox(0, 0, w + 0.26, w + 0.26, y1, top, dim(col, 1.04), "moulded", skip=""); continue
                b.cbox(0, 0, w + 0.16, w + 0.16, -0.6, 0.9, dim(col, 0.94), "portland", skip="b")
                R = [(-h, -h), (h, -h), (h, h), (-h, h)]; b.run(R, [(0, y1 - 0.28), (0.05, y1 - 0.22), (0.05, y1 - 0.12), (0.15, y1 + 0.06), (0.15, y1 + 0.2), (0, top)] if not lean else [(0, y1 - 0.2), (0.15, y1 + 0.06), (0.15, y1 + 0.2), (0, top)], dim(col, 1.04), "moulded", closed=True); b.f([(u, top, v) for u, v in R], col, "moulded", (0, 1, 0))
                for k in (0,) if not hi else range(4):      # a sunk panel, and a swag of fruit across its head
                    with b.at(yaw=90 * k):
                        e = h - 0.16; b.f([(-e, 1.15, -h - 0.004), (e, 1.15, -h - 0.004), (e, y1 - 0.5, -h - 0.004), (-e, y1 - 0.5, -h - 0.004)], dim(col, 0.84), "moulded", (0, 0, -1))
                        if w > 1: b.tube([(e * math.sin(t * 1.2), y1 - 0.72 - 0.3 * w * 0.5 * math.cos(t * 1.4) , -h - 0.05) for t in ((-1, -0.5, 0, 0.5, 1) if not lean else (-1, 0, 1))], [0.05, 0.09, 0.12, 0.09, 0.05] if not lean else [0.05, 0.12, 0.05], col, "moulded", 5 if not lean else 4)
                if not lit:
                    H = 1.25 if w > 1 else 0.95
                    if hi: b.urn(0, top, 0, H, dim(col, 1.03))
                    else: b.lathe([(u * H, top + v * H) for u, v in ((0.2, 0.0), (0.07, 0.15), (0.27, 0.55), (0.25, 0.7), (0.14, 0.77), (0, 1.0))], dim(col, 1.03), "moulded", sides=6 if lean else 8)
                    continue
                g0 = 7.6 if w > 1.9 else 6.0                    # the lantern round its light, on an iron post
                b.lathe([(0.3, top), (0.3, top + 0.1), (0.12, top + 0.25), (0.08, top + 0.45), (0.13, top + 0.6), (0.06, top + 0.75), (0.06, g0 - 0.18), (0.22, g0 - 0.06), (0.24, g0)] if not lean else [(0.3, top), (0.3, top + 0.1), (0.1, top + 0.3), (0.06, g0 - 0.18), (0.24, g0)], IR, "iron", 0, 0, 8 if hi else 6)
                b.lathe([(0.14, top + 0.55), (0.17, top + 0.62), (0.14, top + 0.69)], GILT, "gilt", 0, 0, 6)
                for sx in (-1, 1):
                    for sz in (-1, 1): b.beam((sx * 0.255, g0, sz * 0.255), (sx * 0.255, g0 + 0.62, sz * 0.255), 0.05, 0.05, IR, "iron", up=(0, 0, 1), caps=False)
                k4 = dict(sides=4, a0=PI / 4, a1=2 * PI + PI / 4, flat=True); b.lathe([(0.4, g0 + 0.6), (0.44, g0 + 0.66), (0.17, g0 + 0.92), (0.12, g0 + 0.96), (0.12, g0 + 1.02)], IR, "iron", **k4)
                b.lathe([(0.13, g0 + 1.02), (0.17, g0 + 1.14), (0.08, g0 + 1.24), (0.04, g0 + 1.3), (0, g0 + 1.36)] if not lean else [(0.13, g0 + 1.02), (0.17, g0 + 1.14), (0, g0 + 1.36)], GILT, "gilt", 0, 0, 5 if lean else 6)
    def scroll(x, y, r, s, v=1):                               # a gilded C-scroll, curling in at its end
        if lean:                                               # a flat ribbon, seen from both sides
            q = [(x + s * r * (1 - 0.75 * t) * math.cos(4.6 * t), y + v * r * (1 - 0.75 * t) * math.sin(4.6 * t), 1 - 0.09 / r) for t in [k / 7 for k in range(8)]]
            for (x0, y0, k), (x1, y1, _) in zip(q, q[1:]):
                w = [(x0, y0), (x1, y1), (x + (x1 - x) * k, y + (y1 - y) * k), (x + (x0 - x) * k, y + (y0 - y) * k)]
                for z in (-1, 1): b.f([(u, j, 0.01 * z) for u, j in w], GILT, "gilt", (0, 0, z))
            return
        n = 7 if not hi else 12; P = [(x + s * r * (1 - 0.75 * t) * math.cos(4.6 * t), y + v * r * (1 - 0.75 * t) * math.sin(4.6 * t), 0) for t in [k / n for k in range(n + 1)]]; b.tube(P, [0.045 - 0.015 * k / n for k in range(n + 1)], GILT, "gilt", 3 if not hi else 5, caps=False)
    for a, c, H in (((-50.9, -84.0), (-45.7, -84.0), 3.7), ((42.1, -84.0), (47.3, -84.0), 3.7), ((-6.4, -84.0), (2.8, -84.0), 4.7), ((-81.3, -52.29), (-78.7, -57.71), 3.7), ((78.53, -53.84), (80.47, -48.16), 3.7)):
        with b.seg(a, c) as L:
            m, big = L / 2, H > 4; arch = lambda x: H + (0.75 if big else 0.4) * (1 - abs(x - m) / m) ** 1.0
            if far: b.f([(0, 0.4, 0), (L, 0.4, 0), (L, H, 0), (m, arch(m), 0), (0, H, 0)], 0x2C2C2E, "iron", (0, 0, -1)); b.f([(0, 0.4, 0), (L, 0.4, 0), (L, H, 0), (m, arch(m), 0), (0, H, 0)], 0x2C2C2E, "iron", (0, 0, 1)); continue
            for x in (0.05, m - 0.09, m + 0.09, L - 0.05): b.box(x - 0.055, x + 0.055, 0.4, arch(x), -0.055, 0.055, IR, "iron")
            for y, g in ((0.5, IR), (H * 0.42, IR), (H * 0.42 + 0.42, IR), (H - 0.12, IR)): b.box(0, L, y, y + 0.09, -0.04, 0.04, g, "iron", skip="ew")
            for s in (-1, 1): b.beam((m, arch(m), 0), (m + s * m, H, 0), 0.09, 0.09, GILT, "gilt", caps=False)
            n = round(L / (0.24 if hi else 0.4))
            for k in range(n):
                x = L * (k + 0.5) / n
                if abs(x - m) < 0.16: continue
                if lean: [b.f([(x - 0.026, 0.5, 0.008 * q), (x + 0.026, 0.5, 0.008 * q), (x + 0.026, arch(x), 0.008 * q), (x - 0.026, arch(x), 0.008 * q)], IR, "iron", (0, 0, q)) for q in (-1, 1)]
                else: b.lathe([(0.026, 0.5), (0.026, arch(x))], IR, "iron", x, 0, 3, flat=True)
                b.lathe([(0.055, arch(x)), (0, arch(x) + 0.3)], GILT, "gilt", x, 0, 3)
            q = round(L / 2 / (0.44 if not hi else 0.3))
            for s in (-1, 1):                                   # a gilt band of rings across the lock rail, a scrolled panel over it
                for k in range(q): 
                    u = m + s * (0.2 + (m - 0.3) * (k + 0.5) / q)
                    if not hi: [b.f([(u - 0.17, H * 0.42 + 0.255, zz), (u, H * 0.42 + 0.09, zz), (u + 0.17, H * 0.42 + 0.255, zz), (u, H * 0.42 + 0.42, zz)], GILT, "gilt", (0, 0, zz)) for zz in (-0.02, 0.02)]; continue
                    b.tube([(u + 0.15 * math.cos(t), H * 0.42 + 0.255 + 0.15 * math.sin(t), 0) for t in [2 * PI * j / 6 for j in range(7)]], 0.025, GILT, "gilt", 3, caps=False)
                for v in (-1, 1): scroll(m + s * m * 0.5, H * 0.72, 0.36 * (1.3 if big else 1), s * v, v)
            if big:                                             # the overthrow: scrolls climbing to the royal arms and a crown
                for s in (-1, 1): scroll(m + s * 0.95, arch(m) + 0.12, 0.55, -s); scroll(m + s * 1.95, arch(m) - 0.2, 0.42, -s); scroll(m + s * 2.8, arch(m) - 0.42, 0.3, -s)
                y = arch(m) + 0.15; sh = [(-0.42, 1.0), (0.42, 1.0), (0.42, 0.42), (0.24, 0.12), (0, -0.05), (-0.24, 0.12), (-0.42, 0.42)]
                b.prism_z([(m + u, y + v) for u, v in sh], -0.07, 0.07, GILT, "gilt", back=True)
                for zz, lk in ((-0.08, -1), (0.08, 1)): b.f([(m + u * 0.78, y + 0.1 + v * 0.8, zz) for u, v in sh], 0x9C2230, "plain", (0, 0, lk)); b.f([(m - 0.33, y + 0.5, zz * 1.1), (m, y + 0.5, zz * 1.1), (m, y + 0.9, zz * 1.1), (m - 0.33, y + 0.9, zz * 1.1)], 0x27418C, "plain", (0, 0, lk))
                b.lathe([(0.26, y + 1.02), (0.3, y + 1.16), (0.24, y + 1.2), (0.3, y + 1.36), (0.2, y + 1.52), (0.05, y + 1.58), (0.08, y + 1.66), (0, y + 1.74)], GILT, "gilt", m, 0, 8)
            else: b.lathe([(0.09, arch(m)), (0.14, arch(m) + 0.12), (0.05, arch(m) + 0.24), (0, arch(m) + 0.55)], GILT, "gilt", m, 0, 6)


def guard(b, x, y, z, yaw, rifle=True):
    """A Guardsman at attention: bearskin, scarlet tunic with its white belt, a rifle at the slope. 1.8 m to his crown."""
    R, K, N, SK = 0xA82430, 0x16171A, 0x1E222C, 0xC99A7C; lean = b.lod == 1 and not b.detail; n = 4 if lean else 5
    with b.at(x, y, z, yaw):
        for s in (-1, 1): b.tube([(s * 0.09, 0, 0), (s * 0.1, 0.92, 0)], [0.07, 0.1], N, "canvas", n - 1, caps=False); b.box(s * 0.09 - 0.055, s * 0.09 + 0.055, 0, 0.09, -0.2, 0.05, K, "plain", skip="bs" if lean else "b")
        for h0, h1, r0, r1, c in ((0.8, 1.0, 0.205, 0.18, R), (1.0, 1.06, 0.185, 0.185, 0xE4E0D6), (1.06, 1.34, 0.18, 0.23, R), (1.34, 1.48, 0.23, 0.08, R)): b.tube([(0, h0, 0), (0, h1, 0)], [(r0, r0 * 0.68), (r1, r1 * 0.68)], c, "canvas", n + 1, caps=False, up=(0, 0, 1))
        for s in (-1, 1):
            up = rifle and s < 0; b.tube([(s * 0.235, 1.41, 0), (s * 0.29, 1.13, 0.03), ((s * 0.27, 1.12, -0.22) if up else (s * 0.265, 0.86, -0.02))], [0.062, 0.052, 0.042], R, "canvas", n - 1); b.ball((s * 0.27, 1.12, -0.26) if up else (s * 0.265, 0.82, -0.02), 0.05, 0xE4E0D6, "plain", *((4, 2) if lean else (5, 3)))
        b.ball((0, 1.58, -0.01), (0.09, 0.12, 0.1), SK, "plain", n, 3); b.ball((0, 1.76, 0.015), (0.15, 0.21, 0.165), K, "canvas", n + 1, 4, a0=-0.7)
        for j in (1.36, 1.27, 1.18) if b.lod > 1 else (): b.f([(-0.02, j - 0.02, -0.168), (0.02, j - 0.02, -0.168), (0.02, j + 0.02, -0.168), (-0.02, j + 0.02, -0.168)], GILT, "gilt", (0, 0, -1))
        if rifle: b.beam((-0.25, 1.05, -0.28), (-0.2, 1.78, 0.32), 0.045, 0.07, 0x3A2A1E, "plain")


def palace(b):
    """Buckingham Palace: the Portland stone east front, the Bath stone ranges round the quadrangle, the wings behind."""
    b.thrift = True; b.foot = 0; far = b.lod == 0; F, FD, C, CD, RF = 0xB9B3A5, 0xC3BDAF, 0xBDAE8D, 0xC6B898, 0x7F868D; Y = 23.4; b.soot = (6.4, 18.4, 22.8); b.reveal = 0.64; lean = b.lod == 1 and not b.detail; back = 0 if lean else b.lod
    def rust(L, y0, y1, col, cuts):
        if far or lean and col != F: return
        n = round((y1 - y0) / 0.78)
        for k in range(1, n):
            y = y0 + (y1 - y0) * k / n; x = 0
            for u, v in sorted(cuts(y)) + [(L, L)]:
                if u - x > 0.1: b.f([(x, y - 0.05, -0.012), (u, y - 0.05, -0.012), (u, y + 0.03, -0.012), (x, y + 0.03, -0.012)], dim(col, 0.62), "moulded", (0, 0, -1))
                x = max(x, v)
    def grand(a, c, col, cd, giant=True, arch=()):
        with b.level(2 if col == F and a[1] < -38 else 0 if min(a[1], c[1]) > -19 else 1): grand_(a, c, col, cd, giant, arch)
    def grand_(a, c, col, cd, giant, arch):
        """Three storeys and an attic between giant Corinthian pilasters: a rusticated base, pedimented piano nobile."""
        with b.seg(a, c) as L:
            n = max(1, round(L / (9.6 if far else 4.4 if col == F else 5.6))); w = L / n; xs = [w * (k + 0.5) for k in range(n)]
            g = [O(x, 1.4, 1.6, 3.4, "seg", d=0.4, key=not far and b.lod > 1) for x in xs if not any(abs(x - q) < 2.6 for q in arch)] + [O(q, -0.4, 3.3 if abs(q - L / 2) < 1 else 2.6, 6.2 if abs(q - L / 2) < 1 else 5.4, "round", d=1.2, fill=0x2B2926, trim=0.3, key=True) for q in arch]
            if far: g = [O(x, 1.4, 2.4, 3.4) for x in xs]
            b.wall(0, L, -0.6 if col == F else -2.5, 6.8, g, col); rust(L, 0.4, 6.4, col, lambda y: [(o.x - o.w / 2 - 0.1, o.x + o.w / 2 + 0.1) for o in g if o.y < y < o.y + o.h + 0.35])
            r = [O(x, 8.1, 1.75, 4.5, d=0.4, trim=0.26, hood=None if col != F else "tri" if k % 2 == 0 else "flat", bars=(1, 3) if b.lod > 1 else (0, 0)) for k, x in enumerate(xs)] + [O(x, 14.5, 1.65, 2.5, d=0.4, trim=0.2 if col == F else 0, sill=True, bars=(1, 1) if b.lod > 1 else (0, 0)) for x in xs] + [O(x, 20.7, 1.3, 1.6, d=0.3) for x in xs]
            if far: r = [O(x, 8.1, 2.6, 9.0) for x in xs] + [O(x, 20.7, 2.0, 1.6) for x in xs]
            b.wall(0, L, 6.8, Y, r, col)
            if giant and not far:
                for k in range(n + 1): x = min(L - 0.5, max(0.5, w * k)); b.pilaster(x, 0, 7.7, 10.7, 0.9, cd, "corinthian", 0.32) if col == F else b.box(x - 0.45, x + 0.45, 7.7, 18.4, -0.3, 0, cd, "portland", skip="stb"); b.box(x - 0.42, x + 0.42, 20.0, Y - 0.2, -0.2, 0, cd, "moulded", skip="stb") if not lean or col == F else None
    def bands(path, cd, closed=False, giant=True):
        b.run(path, [(0, -0.6), (0.35, -0.6), (0.35, 0.3), (0, 0.45)], dim(cd, 0.85), "portland", closed, caps=False) if not far else None
        b.run(path, [(0, 6.4), (0.4, 6.6), (0.45, 7.1), (0.3, 7.25), (0.3, 7.6), (0, 7.7)] if not far else [(0, 6.4), (0.4, 6.6), (0.4, 7.3), (0, 7.4)], cd, closed=closed, caps=False)
        b.cornice(path, 18.4, 1.5, 0.75, cd, closed, dent=0 if far or cd != FD else 1.5, caps=False); b.cornice(path, Y - 0.6, 0.6, 0.45, cd, closed, caps=False)
    # The quadrangle's outer walls. The east front: end pavilions and middle standing forward, with the arches to the Mall.
    X0, X1, Zf, Zp, Zb = -55.4, 51.8, -38.4, -40.6, 79.5
    E = [(X0, Zp), (-42.0, Zp), (-42.0, Zf), (-11.4, Zf), (-11.4, Zp - 0.4), (7.8, Zp - 0.4), (7.8, Zf), (38.4, Zf), (38.4, Zp), (X1, Zp)]
    for i in range(0, 10, 2): grand(E[i], E[i + 1], F, FD, arch=(4.0, 9.6, 15.2) if i == 4 else ())
    for i in range(1, 9, 2):
        with b.seg(E[i], E[i + 1]) as L: b.wall(0, L, -0.6, Y, [], F)
    grand((X1, Zp), (X1, -18.0), F, FD); grand((X0, -18.0), (X0, Zp), F, FD); grand((X1, -18.0), (X1, 45.0), C, CD); grand((X0, Zb), (X0, -18.0), C, CD)
    grand((X1, Zb), (6.0, Zb), C, CD); grand((-12.4, Zb), (X0, Zb), C, CD); grand((X1, 45.0), (X1, Zb), C, CD)
    bow = [(-3.2 + 9.3 * math.cos(t), Zb + 6.6 * math.sin(t)) for t in [PI * k / (10 if not far else 4) for k in range((10 if not far else 4) + 1)]]
    for p, q in zip(bow, bow[1:]):                               # the garden front's bow, its French windows and its columns
        with b.level(back), b.seg(p, q) as L: b.wall(0, L, -2.5, Y, [O(L / 2, 0.6, 1.4, 4.6, "round", d=0.35), O(L / 2, 8.0, 1.5, 5.4, "round", d=0.35, trim=0.2), O(L / 2, 14.7, 1.4, 2.3, d=0.3), O(L / 2, 20.7, 1.1, 1.6, d=0.3)] if not far else [O(L / 2, 8, 2.4, 9)], C)
        if not far: b.small_column(p[0] + (p[0] + 3.2) * 0.06, p[1] + (p[1] - Zb) * 0.06 + 0.2, 7.7, 10.7, 0.52, CD, 8 if b.lod == 1 else 12) if not lean else b.box(p[0] - 0.45, p[0] + 0.45, 7.7, 18.4, p[1] - 0.1, p[1] + 0.8, CD, "portland", skip="bt")
    bands([(X1, -18.0), *E[::-1], (X0, -18.0)][::-1], FD); bands([(X1, -18.0), (X1, Zb), *bow, (X0, Zb), (X0, -18.0)], CD)
    b.lathe([(5.9, 24.6), (5.9, 25.5), (5.6, 25.7), (5.2, 26.5), (4.2, 27.4), (2.8, 28.0), (1.2, 28.3), (0, 28.35)], RF, "lead-roof", -3.2, 80.1, (8, 14 if lean else 20, 32)[b.lod]); b.lathe([(0.45, 28.2), (0.3, 28.7), (0.5, 29.0), (0, 29.5)], GILT, "gilt", -3.2, 80.1, 8)
    # The court's walls (Nash's), its portico to the Grand Entrance.
    Q = [(-40.0, -24.6), (-40.0, 46.1), (35.0, 46.1), (35.0, -24.6)]
    for i in range(4):                                           # (never seen from the road: flat windows)
        with b.seg(Q[i], Q[(i + 1) % 4]) as L, b.level(0):
            b.facade(L, -0.6, Y, 9.3 if not far else 12, [(1.4, 3.3, 1.5, dict(d=0.3)), (8.0, 4.4, 1.6, dict(d=0.3)), (14.4, 2.4, 1.5, dict(d=0.3)), (20.7, 1.5, 1.3, dict(d=0.3))] if not far else [(8, 9, 2.6, {})], C)
            for y in (6.9, 18.9, 23.0): b.run([(0, 0), (L, 0)], [(0, y), (0.3, y + 0.15), (0.35, y + 0.5), (0, y + 0.6)], CD, caps=False)
            if not far and not lean:
                for k in range(round(L / 9.3) + 1): x = min(L - 0.4, max(0.4, L * k / round(L / 9.3))); b.box(x - 0.4, x + 0.4, 7.6, 18.9, -0.25, 0, CD, "portland", skip="stb")
    with b.level(0):
      if not far:
        b.box(-10.7, 5.7, 7.6, 9.4, 29.6, 36, CD, "moulded", skip=""); b.pediment(-10.7, 5.7, 9.6, 2.6, 29.6, 6.4, CD, RF, "lead-roof", 0.4)
        for x in (-9.7, -8.5, -5.2, -4.2, 0.0, 1.0, 3.5, 4.7): b.small_column(x, 30.4, -0.4, 8.0, 0.42, CD, 10) if not lean else b.box(x - 0.38, x + 0.38, -0.4, 7.6, 30.0, 30.8, CD, "moulded", skip="bt")
        b.box(-11, 6, -0.6, -0.35, 29, 36, CD, "granite")
        with b.at(0, 0, 36): b.wall(-11, 6, -0.6, 21.0, [O(-2.5 + 4.6 * k, 0.4, 2.0, 5.4, "round", d=0.4, fill=0x2B2926) for k in (-1, 0, 1)] + [O(-2.5 + 4.6 * k, 10.6, 1.8, 5.0, "round", d=0.35, trim=0.2) for k in (-1, 0, 1)], C)
        b.box(-11, 6, -0.6, 21.0, 36.01, 46, C, "portland", skip="bsn", top=RF, tmat="lead-roof"); b.cornice([(-11, 46), (-11, 36), (6, 36), (6, 46)], 20.2, 0.8, 0.5, CD, dent=1.0, caps=False)
    b.f([(-40, 0.03, -24.6), (35, 0.03, -24.6), (35, 0.03, 46.1), (-40, 0.03, 46.1)], 0xA88672, "concrete", (0, 1, 0))
    # Roofs behind the parapets: lead hips, the Picture Gallery's skylight, ranks of chimneys, balustrades with urns.
    b.f([(X0, Y, Zb), (X1, Y, Zb), (X1, Y, 46), (X0, Y, 46)], RF, "lead-roof", (0, 1, 0)); b.f([(X0, Y, -24.5), (X1, Y, -24.5), (X1, Y, Zf), (X0, Y, Zf)], RF, "lead-roof", (0, 1, 0))
    for x0, x1 in ((X0, -40), (35, X1)): b.f([(x0, Y, 46), (x1, Y, 46), (x1, Y, -24.5), (x0, Y, -24.5)], RF, "lead-roof", (0, 1, 0))
    for x, z, w in ((-48.7, Zp, 13.4), (45.1, Zp, 13.4)): b.f([(x - w / 2, Y, Zf), (x + w / 2, Y, Zf), (x + w / 2, Y, z), (x - w / 2, Y, z)], RF, "lead-roof", (0, 1, 0))
    for r in ((X0 + 1.4, X1 - 1.4, -37.0, -26.0), (X0 + 1.4, X1 - 1.4, 47.4, 57.6), (X0 + 1.4, X1 - 1.4, 68.4, 78.0)): b.hip(*r, Y + 0.05, 2.3, 4.5, RF, "lead-roof")
    for r in ((X0 + 1.4, -41.2, -26.0, 47.4), (36.2, X1 - 1.4, -26.0, 47.4)): b.hip(*r, Y + 0.05, 2.3, 0.0, RF, "lead-roof")
    m = 15 if not far and not lean else 1
    for k in range(m):
        for s in (-1, 1): x0, x1 = -26.0 + 46.0 * k / m, -26.0 + 46.0 * (k + 1) / m; q = [(x0, Y, 62.8 + s * 5.4), (x1, Y, 62.8 + s * 5.4), (x1, 26.1, 62.8), (x0, 26.1, 62.8)]; b.pane(q if s > 0 else [q[1], q[0], q[3], q[2]], 0xB6CAD4); b.beam((x0, Y, 62.8 + s * 5.4), (x0, 26.15, 62.8), 0.12, 0.12, RF, "lead-roof", caps=False) if not far else None
    cs = [(-48.8 + 10.8 * k, z, "x") for k in range(10) for z in (-31.7, 52.5) if abs(-48.8 + 10.8 * k + 1.8) > 4] + [(x, z, "z") for x in (-47.7, 43.4) for z in (-12, 2, 16, 30)]
    for x, z, al in cs:
        with b.level(1 if z < -20 else back): b.chimney(x, z, *((3.4, 1.3) if al == "x" else (1.3, 3.4)), Y + 0.4, 27.2, FD, "portland", pots=2 if z < -20 else 0, along=al)
    for path in ([(X1 - 0.3, -18.0), *[(x + (0.3 if x < -50 else -0.3 if x > 50 else 0), z + 0.3) for x, z in E[::-1]], (X0 + 0.3, -18.0)][::-1], [(X1 - 0.3, -18.0), (X1 - 0.3, Zb - 0.3), (6.0, Zb - 0.3)], [(-12.4, Zb - 0.3), (X0 + 0.3, Zb - 0.3), (X0 + 0.3, -18.0)]):
        col = FD if path[1][1] < -30 else CD; b.balustrade(path, Y, 1.15, col, bay=4.4, step=1.0, solid=col != FD)
        if not far:
            for (ax, az), (cx, cz) in zip(path, path[1:]):
                l = math.hypot(cx - ax, cz - az); n = round(l / 8.8)
                if col != FD:
                    with b.seg((ax, az), (cx, cz)):
                        for k in range(round(l / 5.6)): x0, x1 = 5.6 * k + 0.5, 5.6 * k + 5.1; b.f([(x0, Y + 0.25, -0.19), (x1, Y + 0.25, -0.19), (x1, Y + 0.95, -0.19), (x0, Y + 0.95, -0.19)], dim(CD, 0.6), "moulded", (0, 0, -1))
                    continue
                for k in range(n if b.lod == 1 or col == FD else 0):
                    x, z = lerp((ax, az), (cx, cz), (k + 0.5) / n)
                    with b.level(1):
                        if lean: b.lathe([(u * 1.2, Y + 1.15 + v * 1.2) for u, v in ((0.2, 0.0), (0.07, 0.2), (0.27, 0.55), (0.14, 0.78), (0, 1.0))], col, "moulded", x, z, 6)
                        else: b.urn(x, Y + 1.15, z, 1.2, col)
    # The front's pediments: the royal arms over the middle, and one at either end.
    b.box(-11.4, 7.8, Y, Y + 0.6, Zp - 0.4, -31, F, "portland", skip="b"); b.pediment(-11.4, 7.8, Y + 0.6, 4.4, Zp - 0.4, 10.0, FD, RF, "lead-roof", 0.6); b.f([(7.8, Y + .6, -31), (-11.4, Y + .6, -31), (-1.8, Y + 5, -31)], F, "portland", (0, 0, 1))
    for x in (-48.7, 45.1): b.pediment(x - 6.7, x + 6.7, Y + 0.3, 3.0, Zp, 7.0, FD, RF, "lead-roof", 0.5); b.f([(x + 6.7, Y + .3, Zp + 7), (x - 6.7, Y + .3, Zp + 7), (x, Y + 3.3, Zp + 7)], F, "portland", (0, 0, 1))
    if not far:
        with b.level(min(1, b.lod)), b.at(-1.8, Y + 0.75, Zp - 0.35):
            b.f([(-0.85, 2.6, -0.1), (0.85, 2.6, -0.1), (0.85, 1.3, -0.1), (0, 0.5, -0.1), (-0.85, 1.3, -0.1)], 0xB4252F, "plain", (0, 0, -1)); b.f([(0, 1.6, -0.12), (0.85, 1.6, -0.12), (0.85, 1.3, -0.12), (0, 0.5, -0.12)], 0x27418C, "plain", (0, 0, -1)); b.f([(-0.6, 2.65, -0.14), (0.6, 2.65, -0.14), (0.7, 3.2, -0.14), (0.3, 2.95, -0.14), (0, 3.4, -0.14), (-0.3, 2.95, -0.14), (-0.7, 3.2, -0.14)], GILT, "gilt", (0, 0, -1))
            if lean: b.fine = 4
            [b.figure(s * 1.9, 0, 0, 0, 1.7, FD, seated=True) for s in (-1, 1)]
            for s in (-1, 1): b.figure(s * 4.0, 0, 0, 0, 1.5, FD); b.figure(s * 5.6, -0.1, 0, 0, 1.1, FD, seated=True)
        # The balcony the family stands on, on its brackets.
        with b.at(0, 0, Zp - 0.4):
            b.box(-8.4, 4.8, 6.9, 7.35, -1.7, 0, FD, "moulded", skip="s"); b.balustrade([(-8.4, 0), (-8.4, -1.55), (4.8, -1.55), (4.8, 0)], 7.35, 1.05, FD, bay=4.4, step=0.5); [b.box(x - 0.22, x + 0.22, 5.9, 6.9, -1.4, 0, FD, "moulded", skip="st") for x in (-8, -5.2, -4.0, 0.4, 1.6, 4.4)]
    # The wings: the Queen's Gallery and the Royal Mews' side to the south, the offices to the north.
    def wing(x0, x1, z0, z1, y1, rows, sides="nesw", bay_=8.2, lod=1):
        P = rect(x0, x1, z0, z1)
        for i, s in enumerate("nesw"):
            if s not in sides: continue
            with b.level(lod if not lean or s in "n" or s == ("e" if x0 > 0 else "w") else 0), b.seg(P[i], P[(i + 1) % 4]) as L:
                b.facade(L, -2.5, y1, bay_ if not far else 14, [(y, h, 1.5, dict(d=0.32, sill=j == 1 and not far)) for j, (y, h) in enumerate(rows)] if not far else [(rows[0][0], rows[-1][0] + rows[-1][1] - rows[0][0], 2.4, {})], C); b.run([(0, 0), (L, 0)], [(0, -2.5), (0.2, -2.5), (0.2, 0.4), (0, 0.6)], dim(CD, 0.85), "portland", caps=False)
                if not far and (b.lod or not lean): [b.box(x - 0.3, x + 0.3, 0.6, y1 - 0.8, -0.18, 0, CD, "portland", skip="stb") for x in [min(L - 0.3, max(0.3, L * k / max(1, round(L / bay_)))) for k in range(0, max(1, round(L / bay_)) + 1)]]; b.run([(0, 0), (L, 0)], [(0, 5.9), (0.18, 6.0), (0.18, 6.35), (0, 6.45)], CD, caps=False)
        with b.level(back if lod == 0 or z0 > 40 else b.lod): b.cornice(P, y1 - 0.9, 0.9, 0.5, CD, True)
        b.run(P, [(0, y1 - 0.02), (0, y1 + 0.75), (-0.35, y1 + 0.75), (-0.35, y1)], CD, "portland", closed=True); b.flat(P, y1, RF)
    wing(51.8, 91.0, -18.0, 32.0, 14.8, [(1.4, 3.0), (7.4, 3.6)], "nes"); wing(61.0, 82.0, 46.4, 83.0, 24.0, [(1.4, 3.0), (7.4, 3.8), (13.4, 3.2), (18.8, 2.4)], lod=0); wing(82.0, 106.0, 32.0, 82.0, 12.0, [(1.4, 3.0), (6.8, 3.0)], lod=0); wing(62.5, 120.0, 83.0, 103.4, 10.0, [(1.4, 3.0), (6.6, 2.2)], lod=0); wing(51.8, 61.0, 32.0, 79.5, 13.0, [(1.4, 3.0), (7.4, 3.0)], "e")
    wing(-70.0, -55.4, 71.0, 101.4, 12.0, [(1.4, 3.0), (6.8, 3.0)], "nws"); wing(-94.0, -55.4, -19.4, -14.4, 9.0, [(1.4, 3.0), (6.2, 1.8)], "nws")
    b.hip(62, 81, 47.4, 82, 24.3, 3.6, 8.0, 0x5E666E, "slate-roof")
    for k in range(5 if not far else 1):
        for s in (-1, 1): d = 14.5 / (5 if not far else 1); q = [(71.5 + s * 1.9, 27.4, 57.6 + d * k), (71.5 + s * 1.9, 27.4, 57.6 + d * (k + 1) - 0.15), (71.5, 29.0, 57.6 + d * (k + 1) - 0.15), (71.5, 29.0, 57.6 + d * k)]; b.pane(q if s < 0 else [q[1], q[0], q[3], q[2]], 0xB6CAD4)
    for i in range(6 if not far else 2):                         # the terrace and its steps to the garden
        j = i if not far else i * 5; b.box(-3.2 - 7.5 - 0.55 * (5 - j), -3.2 + 7.5 + 0.55 * (5 - j), -2.5, -2.2 + 0.4 * j, 86, 94.0 - 0.75 * j, CD, "granite", skip="bn")
    b.box(-48, 42, -2.5, 0.4, Zb, 90, dim(CD, 0.92), "portland", skip="bn", top=dim(CD, 0.95), tmat="granite")
    if not far: b.balustrade([(-48, Zb), (-48, 90), (-13, 90)], 0.4, 1.0, CD, bay=5, step=0.62, solid=lean); b.balustrade([(6.6, 90), (42, 90), (42, Zb)], 0.4, 1.0, CD, bay=5, step=0.62, solid=lean)
    # Kept from the model before: the lamps' lights and the Royal Standard on its staff.
    b.bring("buckingham-palace", lambda m, P, c: m if m in ("flutter", "glow", "halo-1.3") else "plain" if P[0][1] > 26 and m == "plain" and min(c) > 0.9 else None)
    forecourt(b, FD)
    G = [(-66.4, -84.8), (68.0, -84.8), (91.8, -18.1), (51.8, -18.1), (51.8, -40.3), (-55.4, -40.3), (-55.4, -19.3), (-94.5, -19.3), (-94.5, -25.0)]
    b.f([(x, 0.3, z) for x, z in G], 0xA58C80, "concrete", (0, 1, 0)); b.run(G, [(0, -2.5), (0, 0.3)], 0xB9B0A0, "granite", closed=True)
    for q in ([(-55.4, -43.6), (51.8, -43.6), (51.8, -39.5), (-55.4, -39.5)], [(-64.0, -81.5), (66.0, -81.5), (67.2, -84.4), (-65.6, -84.4)], [(-4.8, -81.5), (1.2, -81.5), (1.2, -43.6), (-4.8, -43.6)]): b.f([(x, 0.33, z) for x, z in q], 0xC4BCAE, "granite", (0, 1, 0))
    if far: return
    for x0, yaw in ((-18.0, 90), (-16.8, 90), (13.2, -90), (14.4, -90)):
        for k in range(3): guard(b, x0, 0.32, -64.4 + k * 1.4, yaw)
    guard(b, -14.2, 0.32, -63.0, 90, rifle=False); guard(b, 10.6, 0.32, -63.0, -90, rifle=False); guard(b, -14.2, 0.32, -61.9, 90, rifle=False)
    b.tube([(-13.85, 1.2, -61.9), (-13.75, 3.6, -61.9)], 0.025, GILT, "gilt", 5); b.f([(-13.76, 3.5, -61.9), (-13.79, 2.6, -61.9), (-14.85, 2.5, -61.75), (-14.9, 3.4, -61.8)], 0x8C1A2C, "canvas", (0, 0, -1)); b.f([(-13.76, 3.5, -61.9), (-13.79, 2.6, -61.9), (-14.85, 2.5, -61.75), (-14.9, 3.4, -61.8)], 0x8C1A2C, "canvas", (0, 0, 1))
    for x in (-32.9, -20.3, 16.7, 29.1):
        guard(b, x, 0.35, -41.7, 0)
        with b.at(x + 1.5, 0.33, -39.9):                         # a sentry box
            b.box(-0.55, 0.55, 0, 2.3, -0.5, 0.55, 0x23262B, "iron", skip="nb"); b.wall(-0.55, 0.55, 0, 2.3, [O(0, 0.05, 0.8, 2.05, "round", d=0.8, fill=0x15171A)], 0x23262B, "iron", z=-0.5); b.prism_z([(-0.68, 2.3), (0.68, 2.3), (0, 2.85)], -0.62, 0.66, 0x3A3E44, "iron", back=True)
    b.f([(-6.4, 7.0, Zp - 2.2), (2.8, 7.0, Zp - 2.2), (2.8, 8.2, Zp - 2.2), (-6.4, 8.2, Zp - 2.2)], 0x9C2230, "canvas", (0, 0, -1)); b.f([(-6.4, 7.0, Zp - 2.21), (2.8, 7.0, Zp - 2.21), (2.8, 7.16, Zp - 2.21), (-6.4, 7.16, Zp - 2.21)], GILT, "gilt", (0, 0, -1))


def battersea(b):
    """Scott's cathedral of brick: four fluted white chimneys on stepped, ribbed towers, the turbine halls either side."""
    BR, BL, BD, WH, SKY = 0x9A5E47, 0xA86B52, 0x6E4335, 0xD9D4C6, 0xB6CAD4; far = b.lod == 0; b.foot = 0; M = "brickwork"
    def ribbed(a, c, y0, y1, n, ow, oh, oy, rib=0.65, out=0.6, fr=(1, 9), head=2.4):
        """Brickwork in tall flat ribs with a slot of steel-framed glazing in each bay, a stepped parapet over it."""
        with b.seg(a, c) as L:
            n = n if not far else max(1, n // 2); w = L / n; ops = [O(w * (k + 0.5), oy, ow * (1 if not far else 1.7), oh, d=0.55, frame=0x55605E, bars=fr if not far else (0, 0), cells=(1, 4 if not far else 2), tint=0xBCC8CC) for k in range(n)] if ow else []
            b.wall(0, L, y0, y1, ops, BR, M)
            if not far:
                for k in range(n + 1): x = min(L - rib, max(rib, w * k)); b.box(x - rib, x + rib, y0, y1 - head, -out, 0, BL, M, skip="bs"); b.box(x - rib * 0.6, x + rib * 0.6, y0, y1 - head * 0.5, -out - 0.22, -out, BL, M, skip="bs")
                if ow:
                    for o in ops: b.box(o.x - ow / 2 - 0.35, o.x + ow / 2 + 0.35, oy + oh + 0.3, oy + oh + 0.75, -0.18, 0, WH, "portland", skip="s"); b.box(o.x - ow / 2 - 0.2, o.x + ow / 2 + 0.2, oy - 0.35, oy, -0.22, 0, WH, "portland", skip="s")
            b.run([(0, 0), (L, 0)], [(0, y1 - head * 0.45), (0.28, y1 - head * 0.45), (0.28, y1 - 0.45), (0.5, y1 - 0.45), (0.5, y1), (-0.8, y1)] if not far else [(0, y1 - 1.2), (0.4, y1 - 1.2), (0.4, y1), (-0.8, y1)], BD, M, caps=False)
    # The boiler house between the towers; its roof garden and glazing sunk behind the parapet.
    for z, s in ((-30.5, -1), (30.5, 1)):
        ribbed(*(((-69.2, z), (69.2, z)) if s < 0 else ((69.2, z), (-69.2, z))), 24, 51.0, 20, 2.6, 17.0, 29.0)
    for x, s in ((-73.0, -1), (79.0, 1)): ribbed(*(((x, 12.4), (x, -12.4)) if s < 0 else ((x, -12.4), (x, 12.4))), -1, 51.0, 6, 1.7, 40.0, 6.0)
    b.flat(rect(-73, 79, -30.5, -18), 50.0, 0x6C6A66, "concrete"); b.flat(rect(-73, 79, 18, 30.5), 50.0, 0x6C6A66, "concrete"); b.flat(rect(-73, -58, -18, 18), 50.0, 0x6C6A66, "concrete"); b.flat(rect(62, 79, -18, 18), 50.0, 0x6C6A66, "concrete"); b.flat(rect(-58, 62, -18, 18), 45.0, 0x5C7A3E, "plain")
    for z, s in ((-18, 1), (18, -1)): b.f([(-58, 45, z), (62, 45, z), (62, 50.4, z), (-58, 50.4, z)], BR, M, (0, 0, s))
    for x, s in ((-58, 1), (62, -1)): b.f([(x, 45, -18), (x, 45, 18), (x, 50.4, 18), (x, 50.4, -18)], BR, M, (s, 0, 0))
    def glazed(x0, x1, z0, z1, y, h, n, m):
        for sz in (-1, 1):
            for i in range(n):
                for j in range(m):
                    zc = (z0 + z1) / 2; e = z0 if sz < 0 else z1; p = lambda t: (y + h * t, e + (zc - e) * t); (ya, za), (yb, zb) = p(j / m), p((j + 1) / m); u, v = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n
                    q = [(u, ya, za), (v, ya, za), (v, yb, zb), (u, yb, zb)]; b.pane(q if sz > 0 else [q[1], q[0], q[3], q[2]], SKY)
                if not far: b.beam((u, y + 0.05, e), (u, y + h + 0.05, zc), 0.16, 0.16, 0x8C949A, "steelwork", caps=False)
        for x, s in ((x0, -1), (x1, 1)): b.f([(x, y, z0), (x, y, z1), (x, y + h, (z0 + z1) / 2)], 0x8C949A, "steelwork", (s, 0, 0))
    for x0, x1 in ((-44, 10), (18, 46)): b.box(x0 - 0.5, x1 + 0.5, 45, 45.9, -10.5, 10.5, WH, "concrete", skip="b"); glazed(x0, x1, -10, 10, 45.9, 1.9, round((x1 - x0) / 4.5) if not far else 1, 2 if not far else 1)
    b.box(-72, -60, 50, 52.4, -8, 8, 0xA09E99, "steelwork"); glazed(66, 76, -9, 9, 50.0, 2.0, 4 if not far else 1, 2 if not far else 1)
    if not far:
        for z in (-24.5, 24.5):
            for k in range(11):
                x = -62 + 13 * k * 0.98
                if abs(x) > 68: continue
                b.cbox(x, z, 5.0, 4.4, 50, 52.3, 0x9C9E9E, "steelwork"); [b.box(x - 2.55, x + 2.55, 50.4 + 0.45 * j, 50.6 + 0.45 * j, z - 2.25, z + 2.25, 0x6E7274, "steelwork", skip="tb") for j in range(4)]; b.lathe([(0.8, 52.3), (0.8, 52.7), (0.65, 52.75), (0.65, 52.5), (0, 52.5)], 0x777B7D, "steelwork", x - 1.2, z, 10); b.lathe([(0.8, 52.3), (0.8, 52.7), (0.65, 52.75), (0.65, 52.5), (0, 52.5)], 0x777B7D, "steelwork", x + 1.2, z, 10)
                b.cbox(x + 6.4, z, 3.0, 3.0, 50, 50.6, 0x8C949A, "steelwork", skip="bt"); b.pane([(x + 4.95, 50.62, z + 1.45), (x + 7.85, 50.62, z + 1.45), (x + 7.85, 50.62, z - 1.45), (x + 4.95, 50.62, z - 1.45)], SKY)
    # The turbine halls (A to the south, B to the north) and the lower switch houses that join them to the middle.
    for x0, x1, z0, z1, y, xa, xb, za, zb, y2 in ((-55.0, 61.4, -80.0, -54.0, 32.0, -72.0, 72.8, -54.0, -30.5, 27.0), (-61.0, 72.4, 58.0, 80.0, 32.0, -79.0, 72.6, 30.5, 58.0, 26.0)):
        s = 1 if z0 > 0 else -1; P = rect(x0, x1, z0, z1)
        for i in range(4):
            a, c = P[i], P[(i + 1) % 4]; n = round(math.dist(a, c) / 6.45); hidden = (i == 0 and s > 0) or (i == 2 and s < 0)
            if hidden:
                with b.seg(a, c) as L: b.wall(0, L, y2 - 1, y, [], BR, M)
            else: ribbed(a, c, -1, y, n, 2.2, 23.0, 4.0)
        b.flat(P, y - 1.0, 0x77716C, "concrete"); P = rect(xa, xb, za, zb)
        for i in (1, 3): ribbed(P[i], P[(i + 1) % 4], -1, y2, 4, 2.2, 17.5, 4.0)
        with b.seg(*((P[0], (x0, P[0][1])) if s < 0 else ((x0, P[2][1]), P[3]))) as L: b.wall(0, L, -1, y2, [], BR, M)
        with b.seg(*(((x1, P[0][1]), P[1]) if s < 0 else (P[2], (x1, P[2][1])))) as L: b.wall(0, L, -1, y2, [], BR, M) if L > 0.3 else None
        b.flat(P, y2 - 0.6, 0x77716C, "concrete"); b.box(xa + 4, xb - 4, y2 - 0.6, y2 + 0.2, *((-52, -44) if s < 0 else (33, 55.5)), 0x5C7A3E, "plain", skip="b")
        if not far:
            m = 12
            for k in range(m):
                x = x0 + (x1 - x0) * (k + 0.5) / m
                for z in ((z0 + z1) / 2 - 6, (z0 + z1) / 2 + 6): b.cbox(x, z, 3.4, 3.4, y - 1, y - 0.35, 0x8C949A, "steelwork", skip="bt"); b.pane([(x - 1.65, y - 0.33, z + 1.65), (x + 1.65, y - 0.33, z + 1.65), (x + 1.65, y - 0.33, z - 1.65), (x - 1.65, y - 0.33, z - 1.65)], SKY)
                if k % 3 == 1: b.cbox(x + 4.4, (z0 + z1) / 2, 5, 5, y - 1, y + 1.2, 0x9C9E9E, "steelwork"); [b.box(x + 1.85, x + 6.95, y - 0.6 + 0.45 * j, y - 0.4 + 0.45 * j, (z0 + z1) / 2 - 2.55, (z0 + z1) / 2 + 2.55, 0x6E7274, "steelwork", skip="tb") for j in range(4)]
    # The towers: ribs all the way up, then the famous steps in, and the chimneys standing on them.
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * 77.2, sz * 24.5; P = rect(x - 8.0, x + 8.0, z - 12.4, z + 12.4)
            for i in range(4): ribbed(P[i], P[(i + 1) % 4], -1, 53.0, 6 if i % 2 == 0 else 10, 0, 0, 0, 0.62, 0.42, head=2.2)
            y = 53.0
            for w, d, h, c in ((14.2, 23.0, 1.6, BD), (12.8, 19.4, 1.5, BR), (12.2, 14.6, 1.3, BL)):
                b.cbox(x, z, w, d, y - 0.05, y + h, c, M, skip="b", tmat=M)
                if not far and w > 12.5:                         # corbelled fins between the steps
                    for k in range(7): u = z - d / 2 + d * (k + 0.5) / 7; [b.box(x + s * w / 2, x + s * (w / 2 + 0.3), y, y + h - 0.3, u - 0.45, u + 0.45, BL, M, skip="b") for s in (-1, 1)]
                    for k in range(4): u = x - w / 2 + w * (k + 0.5) / 4; [b.box(u - 0.45, u + 0.45, y, y + h - 0.3, z + s * d / 2, z + s * (d / 2 + 0.3), BL, M, skip="b") for s in (-1, 1)]
                y += h
            b.cbox(x, z, 11.4, 11.4, 57.35, 58.6, WH, "concrete"); n = (12, 28, 48)[b.lod]
            b.lathe([(5.75, 58.55), (5.75, 59.4), (5.35, 59.7), (5.35, 60.3)], WH, "concrete", x, z, n)
            fl = 24; R = [(60.2, 5.0), (81.0, 4.6), (99.6, 4.25)]                                       # shallow flutes, cut in facets
            for (ya, ra), (yb, rb) in zip(R, R[1:]) if not far else [((60.2, 5.0), (99.6, 4.25))]:
                if far: b.lathe([(ra, ya), (rb, yb)], WH, "concrete", x, z, 12); continue
                for k in range(fl):
                    q = [2 * PI * (k + v) / fl for v in ((0, 0.26, 1.0) if b.lod == 1 else (0, 0.24, 0.44, 0.8, 1.0))]; dd = [1, 1, 1] if b.lod == 1 else [1, 1, 0.965, 0.965, 1]
                    for i in range(len(q) - 1):
                        sh = 0.8 if i else 1.0; p = [(x + r * dd[j] * math.cos(q[j]), yy, z + r * dd[j] * math.sin(q[j])) for j, r, yy in ((i, ra, ya), (i + 1, ra, ya), (i + 1, rb, yb), (i, rb, yb))]; b.f(p, dim(WH, sh if b.lod == 1 else (1.0 if i != 2 else 0.84)), "concrete", (math.cos(q[i]), 0, math.sin(q[i])))
            b.lathe([(4.25, 99.5), (4.75, 99.9), (4.75, 101.2), (4.5, 101.4)], WH, "concrete", x, z, n); b.lathe([(4.8, 101.3), (4.8, 102.3), (3.9, 102.35), (3.9, 100.4), (0, 100.4)], 0x2F3134, "concrete", x, z, n)
    # The lamps up the chimneys and the trees on the roofs, from the source model.
    b.bring("battersea-power-station", lambda m, P, c: m.startswith("halo") or m == "glow" or (m == "plain" and c[0] > 0.6 and c[1] < 0.35 and P[0][1] > 100))
    for k, (x, y, z, t) in enumerate(b.places("battersea-power-station", near=1.5)): b.tree(x, y + 0.1, z, (t - y) * 1.75, (t - y) * 0.68, k, cards=11 if b.lod else 6)
