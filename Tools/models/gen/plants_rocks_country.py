"""The country's things: the field bales, a log pile, a beehive, a stone trough, a vineyard post and a washing line
(each with a `.hi`; the bale that's scattered over the fields also `.far` and `.distant`)."""
from plants_rocks_lib import *

COUNTRY = os.path.join(BASE, 'country')
STRAW, STRAW_DARK, STRAW_PALE = (0.80, 0.67, 0.38), (0.55, 0.43, 0.22), (0.90, 0.79, 0.52)


def bale(half, ry, rz, sides, rings, hi=False, seed='bale', slump=0.05, end_rings=2, loose=0):
    """A round bale lying on its side, its axis along x: rolled in layers (the ends show them as rings), net-wrapped
    round its barrel, its shoulders rounded, settled a little flat where it lies."""
    rng = random.Random('bikar-' + seed); m = Model()
    lump = [[rng.uniform(-1, 1) for _ in range(sides)] for _ in range(rings + 1)]
    round_ = min(0.09, half * 0.13)
    # (x, how far in from the full radius)
    prof = [(-half, round_)] + [(-half + round_ + (2 * half - 2 * round_) * i / max(rings - 2, 1), 0) for i in range(rings - 1)] + [(half, round_)] if rings > 2 else [(-half, 0), (half, 0)]
    if rings <= 2: lump = [[0] * sides] * 2
    def at(x, inset, k, i, r=1.0):
        a = 2 * math.pi * k / sides + math.pi / sides
        j = 1 + (0.010 if hi else 0.012) * lump[i % len(lump)][k % sides] * (r if r == 1 else 0)
        y, z = math.cos(a) * (ry * j - inset) * r, math.sin(a) * (rz * j - inset) * r
        if y < -ry + slump: y = -ry + slump
        return (x, y + ry - slump, z)
    band = [rng.uniform(0.93, 1.05) for _ in range(len(prof))]
    def col(p, base, k=1.0): return shade(base, k * (0.62 + 0.38 * smooth(0.0, 0.42, p[1])) * (0.93 + 0.10 * smooth(ry, 2 * ry, p[1])))
    for i in range(len(prof) - 1):
        for k in range(sides):
            ps = [at(*prof[i], k, i), at(*prof[i], k + 1, i), at(*prof[i + 1], k + 1, i + 1), at(*prof[i + 1], k, i + 1)]
            edge = i in (0, len(prof) - 2) and rings > 2
            base = mix(STRAW, STRAW_DARK, 0.15) if edge else STRAW
            streak = 0.94 + 0.10 * ((k * 7919 % 13) / 13)
            c = middle(ps)
            m.poly('straw', ps, [col(ps[0], base, band[i] * streak), col(ps[1], base, band[i] * streak), col(ps[2], base, band[i + 1] * streak), col(ps[3], base, band[i + 1] * streak)],
                   out=(0, c[1] - ry, c[2]) if not edge else (c[0], c[1] - ry, c[2]))
    if end_rings < 0:   # far off: plain ends
        for s in (-1, 1):
            ps = [at(s * half, 0, k, 0) for k in range(sides)]; m.poly('straw', ps, [col(p, STRAW, 0.82) for p in ps], out=(s, 0, 0))
        return m
    # The ends: the roll's layers, ring by ring, each a little proud of or behind the next, wound in a spiral.
    for s in (-1, 1):
        inset = prof[0][1]
        radii = [1.0] + [1 - (i + 1) / (end_rings + 1) for i in range(end_rings)] + [0]
        depth = [0.0] + [rng.uniform(-0.028, 0.012) for _ in range(end_rings - 1)] + [-0.02, -0.035] if rings > 2 else [0] * (end_rings + 2)
        for j in range(len(radii) - 1):
            r0, r1 = radii[j], radii[j + 1]
            dark = 0.70 if j % 2 else 0.98
            for k in range(sides):
                wind = lambda kk, r: r if r in (0, 1.0) else r - (0.5 / (end_rings + 1)) * ((kk % sides) / sides) 
                def pt(r, kk, d):
                    p = at(s * half, inset, kk, 0 if s < 0 else rings, 1.0)
                    q = (0, ry - slump, 0)
                    w = wind(kk, r)
                    return (s * (half + d), q[1] + (p[1] - q[1]) * w, p[2] * w)
                ps = [pt(r0, k, depth[j]), pt(r0, k + 1, depth[j]), pt(r1, k + 1, depth[j + 1]), pt(r1, k, depth[j + 1])]
                if r1 == 0: ps = ps[:3]
                tone = dark * (0.95 + 0.1 * rng.random())
                outer, inner = mix(STRAW, STRAW_PALE, 0.35), mix(STRAW, STRAW_DARK, 0.55)
                cs = [col(ps[0], outer, tone), col(ps[1], outer, tone), col(ps[2], inner, tone)] + ([col(ps[3], inner, tone)] if r1 else [])
                m.poly('straw', ps, cs, out=(s, 0, 0))
    if hi:
        # The net wrap's bands, and stalks standing out of the ends and trodden round its foot.
        for _ in range(loose):
            s = rng.choice((-1, 1)); a, r = rng.uniform(0, 6.28), math.sqrt(rng.random()) * 0.94
            p = (s * (half - 0.03), max(0.03, ry - slump + math.cos(a) * ry * r), math.sin(a) * rz * r)
            q = add(p, (s * rng.uniform(0.04, 0.09), rng.uniform(-0.07, 0.03), rng.uniform(-0.06, 0.06)))
            u = mul(norm(cross(sub(q, p), ball(rng, -1))), 0.004)
            m.poly('straw', [add(p, u), sub(p, u), q], [shade(STRAW, 0.8), shade(STRAW, 0.8), STRAW_PALE], out=(s, 1, 0))
        for _ in range(loose // 2):
            a = rng.uniform(0, 6.28)
            p = (math.cos(a) * half * rng.uniform(0.8, 1.02), 0.012, math.sin(a) * rz * rng.uniform(0.5, 1.0))
            d = flat(rng.uniform(0, 6.28), rng.uniform(0.05, 0.12)); u = mul(norm(cross(d, (0, 1, 0))), 0.005)
            m.poly('straw', [add(p, u), sub(p, u), add(add(p, d), (0, 0.02, 0))], shade(STRAW, 0.85), out=(0, 1, 0))
    return m


def hay_bale(level=''):
    if level == '.hi': m = bale(0.72, 0.60, 0.64, 28, 7, True, 'hay-bale', 0.05, 9, 130)
    elif level == '': m = bale(0.72, 0.60, 0.64, 12, 3, False, 'hay-bale', 0.05, 1)
    else: m = bale(0.72, 0.60, 0.64, 7, 2, False, 'hay-bale', 0.05, -1)
    m.fit((-0.75, 0.0, -0.75), (0.75, 1.2, 0.75))
    return m


def round_bale(level=''):
    m = bale(0.70, 0.75, 0.75, 30, 9, True, 'round-bale', 0.04, 11, 200) if level else bale(0.70, 0.75, 0.75, 20, 4, False, 'round-bale', 0.04, 5)
    m.fit((-0.714, 0, -0.75), (0.714, 1.5, 0.75))
    return m


def log_pile(level=''):
    """Ten felled trunks, 5 m long, stacked four, three, two and one: bark on them, the ends sawn, each its own girth and
    a little out of line, two stakes keeping the bottom ones."""
    hi = bool(level); rng = random.Random('bikar-log-pile-2'); m = Model()
    bark = [(0.44, 0.34, 0.25), (0.38, 0.30, 0.23), (0.49, 0.38, 0.28), (0.41, 0.35, 0.28)]
    sides = 14 if hi else 9
    d, y = 0.405, 0.0
    for row, n in enumerate((4, 3, 2, 1)):
        for k in range(n):
            r = d / 2 * rng.uniform(0.94, 1.02)
            z = (k - (n - 1) / 2) * d * 1.04 + rng.uniform(-0.012, 0.012)
            cy = 0.04 + d / 2 + row * d * 0.862
            half, off = 2.5 * rng.uniform(0.955, 0.985), rng.uniform(-0.035, 0.035)
            c0 = bark[rng.randrange(4)]; turn = rng.uniform(0, 6.28); taper = rng.choice((-1, 1)) * rng.uniform(0.02, 0.05)
            steps = 7 if hi else 2
            bow = rng.uniform(-0.012, 0.012); lobes = (rng.uniform(0, 6.28), rng.uniform(0, 6.28))
            path = [(-half + off + 2 * half * i / (steps - 1), cy + bow * math.sin(math.pi * i / (steps - 1)), z) for i in range(steps)]
            def rad(i, r=r, taper=taper, lobes=lobes, steps=steps):
                g = r * (1 + taper * (2 * i / (steps - 1) - 1))
                if not hi: return g
                return lambda a, g=g, i=i: g * (1 + 0.020 * math.sin(2 * a + lobes[0]) + 0.018 * math.sin(3 * a + lobes[1] + i * 0.4))
            def col(i, kk, c0=c0, row=row):
                a = 2 * math.pi * kk / sides + turn
                low = 0.62 + 0.20 * row / 3 + (0.18 if row == 3 else 0.06)
                return shade(c0, low * (0.92 + 0.12 * math.sin(kk * 2.4 + row) ** 2) * 1.12)
            rings = tube(m, 'logs-x', path, [rad(i) for i in range(steps)], sides, col, turn=turn)
            # The sawn ends: pale sapwood inside the bark's edge, darker at the heart, checked by drying.
            for e, ring in ((-1, rings[0]), (1, rings[-1])):
                c = (ring[0][0] + e * 0.002, middle(ring)[1], middle(ring)[2])
                wood = rng.choice(((0.76, 0.60, 0.40), (0.70, 0.54, 0.35), (0.80, 0.66, 0.46)))
                fr = [(1.0, shade(c0, 0.55)), (0.90, shade(wood, 0.98))] + ([(0.72, shade(wood, 0.90)), (0.70, shade(wood, 1.02)), (0.45, shade(wood, 0.86)), (0.42, shade(wood, 0.76)), (0.16, shade(wood, 0.60))] if hi else []) + [(0, shade(wood, 0.62))]
                check = rng.randrange(sides)
                for (f0, ca), (f1, cb) in zip(fr, fr[1:]):
                    for kk in range(sides):
                        p = lambda f, q: (c[0], c[1] + (ring[q % sides][1] - c[1]) * f, c[2] + (ring[q % sides][2] - c[2]) * f)
                        dk = 0.55 if hi and kk == check and f1 < 0.8 else 1
                        ps = [p(f0, kk), p(f0, kk + 1), p(f1, kk + 1), p(f1, kk)] if f1 else [p(f0, kk), p(f0, kk + 1), c]
                        m.poly('cut' if f0 < 1 else 'logs-x', ps, [shade(ca, dk)] * 2 + [shade(cb, dk)] * (2 if f1 else 1), out=(e, 0, 0))
            if hi and row in (0, 2, 3) and k % 2 == 0:
                # Where a branch was trimmed.
                a = rng.uniform(0.3, 1.2) if k else rng.uniform(1.9, 2.8); x = rng.uniform(-1.6, 1.6)
                o = (0, math.sin(a), math.cos(a) if row else -abs(math.cos(a)))
                b = add((x, cy, z), mul(o, r * 0.9))
                tube(m, 'logs-x', [b, add(b, mul(o, 0.05))], [0.055, 0.04], 8, lambda i, kk, c0=c0: shade(c0, 0.8), caps=(False, True), cap_mat='cut', cap_col=(0.66, 0.50, 0.32))
    for x in (-1.5, 1.5):
        for s in (-1, 1):
            z = s * 0.835
            tube(m, 'logs-x', [(x, 0.0, z), (x + 0.01, 0.62, z + s * 0.012)], [0.032, 0.028], 7 if hi else 5, lambda i, k: (0.36, 0.28, 0.2), caps=(False, True), cap_mat='cut', cap_col=(0.70, 0.55, 0.36))
    m.fit((-2.5, 0.0, -0.87), (2.5, 1.4637, 0.87))
    return m


def beehive(level=''):
    """A working hive: legs and an alighting board, a floor with the bees' entrance, a deep box and two shallower ones
    with their hand holds, and a flat roof cased in metal. Its front (−z) is the entrance's."""
    hi = bool(level); m = Model(); b = 0.008 if hi else 0.006
    wood = (0.40, 0.31, 0.23); metal = (0.60, 0.61, 0.61)
    def ground(base): return lambda p: shade(base, 0.62 + 0.38 * smooth(0, 0.3, p[1]))
    # The stand: four splayed legs, two rails and cross rails.
    for x in (-1, 1):
        for z in (-1, 1):
            tube(m, 'timber-post', [(x * 0.262, 0, z * 0.262), (x * 0.225, 0.26, z * 0.225)], [0.034, 0.034], 4, lambda i, k: shade(wood, 0.6 if i == 0 else 0.95), turn=math.pi / 4)
        box(m, 'timber-z', (x * 0.235 - 0.022, 0.215, -0.29), (x * 0.235 + 0.022, 0.285, 0.29), wood, b, skip=(), col_fn=ground(wood))
    for z in (-0.2, 0.2): box(m, 'timber-x', (-0.214, 0.225, z - 0.02), (0.214, 0.28, z + 0.02), wood, 0, skip=('-x', '+x', '+y'), col_fn=ground(shade(wood, 0.85)))
    # The floor, its alighting board running out in front.
    box(m, 'timber-x', (-0.262, 0.285, -0.262), (0.262, 0.312, 0.262), wood, 0, col_fn=ground(wood))
    m.poly('timber-x', [(-0.22, 0.312, -0.262), (0.22, 0.312, -0.262), (0.22, 0.262, -0.345), (-0.22, 0.262, -0.345)], shade(wood, 1.15), out=(0, 1, -0.3))
    m.poly('timber-x', [(-0.22, 0.285, -0.262), (0.22, 0.285, -0.262), (0.22, 0.242, -0.345), (-0.22, 0.242, -0.345)], shade(wood, 0.5), out=(0, -1, 0))
    m.poly('timber-x', [(-0.22, 0.262, -0.345), (0.22, 0.262, -0.345), (0.22, 0.242, -0.345), (-0.22, 0.242, -0.345)], shade(wood, 0.9), out=(0, 0, -1))
    for s in (-1, 1): m.poly('timber-x', [(s * 0.22, 0.312, -0.262), (s * 0.22, 0.285, -0.262), (s * 0.22, 0.242, -0.345), (s * 0.22, 0.262, -0.345)], shade(wood, 0.8), out=(s, 0, 0))
    # The boxes, each a finger's breadth of shadow from the next, painted; the lowest with the entrance cut in its foot.
    y = 0.312
    for i, h in enumerate((0.265, 0.185, 0.185)):
        w = 0.255 + (0.0015, -0.001, 0.001)[i]
        lo, top = y + 0.004, y + h
        def paint(p, lo=lo, top=top): return shade((1, 1, 1), (0.80 if p[1] < lo + 0.02 else 1.0) * (0.90 + 0.10 * smooth(0.3, 0.7, p[1])))
        faces_skip = ('-y',)
        if i == 0:
            # Front wall round the entrance.
            ex, ey = 0.12, lo + 0.026
            box(m, 'paint', (-w, lo, -w), (w, top, w), None, b, skip=('-y', '-z'), col_fn=paint)
            f = -w; q = w - b; t = top - b
            for ps in ([(-q, ey, f), (q, ey, f), (q, t, f), (-q, t, f)], [(-q, lo, f), (-ex, lo, f), (-ex, ey, f), (-q, ey, f)], [(ex, lo, f), (q, lo, f), (q, ey, f), (ex, ey, f)]):
                m.poly('paint', ps, [paint(p) for p in ps], out=(0, 0, -1))
            m.poly('plain', [(-ex, lo, f + 0.03), (ex, lo, f + 0.03), (ex, ey, f + 0.03), (-ex, ey, f + 0.03)], (0.05, 0.04, 0.03), out=(0, 0, -1))
            m.poly('timber-x', [(-ex, ey, f), (ex, ey, f), (ex, ey, f + 0.03), (-ex, ey, f + 0.03)], shade(wood, 0.6), out=(0, -1, 0))
        else: box(m, 'paint', (-w, lo, -w), (w, top, w), None, b, skip=('-y',), col_fn=paint)
        # The shadow gap below it.
        box(m, 'plain', (-w + 0.006, y - 0.004, -w + 0.006), (w - 0.006, lo + 0.002, w - 0.006), (0.10, 0.09, 0.08), 0, skip=('+y', '-y'))
        # Hand holds: a slot routed in the front, back and sides, its upper face in shadow.
        hy, hw, hh, dp = y + h * 0.62, 0.062, 0.014, 0.0012
        for ax in range(4):
            s = 1 if ax % 2 else -1
            def put(u, v, o): return ((u, v, s * (w + o)) if ax < 2 else (s * (w + o), v, u))
            o = put(0, 0, 0); o = norm((o[0], 0, o[2]))
            m.poly('plain', [put(-hw, hy, dp), put(hw, hy, dp), put(hw, hy + hh, dp), put(-hw, hy + hh, dp)], (0.16, 0.14, 0.12), out=o)
            m.poly('paint', [put(-hw, hy - hh * 1.4, dp), put(hw, hy - hh * 1.4, dp), put(hw, hy, dp), put(-hw, hy, dp)], [(0.80,) * 3, (0.80,) * 3, (0.52,) * 3, (0.52,) * 3], out=o)
            if hi:
                # The corner's nails, and the end grain of its joint.
                for u in (-0.238, 0.238):
                    for v in (0.2, 0.5, 0.8):
                        c = put(u, y + h * v, 0.0008); r = 0.0045
                        a = (1, 0, 0) if ax < 2 else (0, 0, 1)
                        m.poly('steel', [add(c, add(mul(a, math.cos(t) * r), (0, math.sin(t) * r, 0))) for t in [k * math.pi / 3 for k in range(6)]], (0.42, 0.40, 0.38), out=o)
        y = top
    # The crown board and the roof: a timber rim with a metal cap folded down over it, a brick to hold it.
    box(m, 'timber-x', (-0.262, y, -0.262), (0.262, y + 0.012, 0.262), wood, 0, skip=('-y', '+y'))
    lo, top = y - 0.012, 1.075
    box(m, 'timber-x', (-0.292, lo, -0.292), (0.292, lo + 0.05, 0.292), shade(wood, 1.05), 0, skip=('+y',), col_fn=lambda p: shade(wood, 0.72 if p[1] < lo + 0.01 else 1.05))
    box(m, 'steel', (-0.30, lo + 0.036, -0.30), (0.30, top, 0.30), None, 0.010, skip=('-y',), col_fn=lambda p: shade(metal, 0.82 if p[1] < lo + 0.05 else 1.0))
    if hi:
        for s in (-1, 1):   # the folded corners' seams
            for z in (-1, 1): m.poly('steel', [(s * 0.301, lo + 0.04, z * 0.235), (s * 0.301, top - 0.012, z * 0.285), (s * 0.301, lo + 0.04, z * 0.285)], shade(metal, 0.7), out=(s, 0, 0))
    r = random.Random(4)
    fs = hull([(n, d) for n, d in [((1, 0, 0), 0.105), ((-1, 0, 0), 0.105), ((0, 1, 0), 0.029), ((0, -1, 0), 0.029), ((0, 0, 1), 0.05), ((0, 0, -1), 0.05)]])
    if hi: fs = hull(worn(r, [(n, max(dot(p, n) for p in f)) for n, f in fs], (0.003, 0.006), 6))
    for n, f in fs:
        if n[1] < -0.9: continue
        t = lambda p: (p[0] * 0.95 + p[2] * 0.3 + 0.03, p[1] + top + 0.029, p[2] * 0.95 - p[0] * 0.3 + 0.02)
        m.poly('terracotta', [t(p) for p in f], shade((0.56, 0.30, 0.21), 0.9 + 0.15 * n[1]), out=(n[0] * 0.95 + n[2] * 0.3, n[1], n[2] * 0.95 - n[0] * 0.3))
    m.fit((-0.30, 0.0, -0.345), (0.30, 1.133, 0.30))
    return m


def trough(level=''):
    """A village's stone water trough: hollowed from the block on two plinths, full to a hand below its rim, a stone post
    at one end with an iron spout running into it."""
    hi = bool(level); rng = random.Random('bikar-trough'); m = Model()
    stone_ = (0.62, 0.605, 0.575); moss = (0.40, 0.44, 0.30); wet = (0.36, 0.37, 0.34)
    n = 5 if hi else 2
    def outline(hx, hz, r, y):
        ps = []
        for cx, cz, a in ((1, 1, 0), (-1, 1, 1), (-1, -1, 2), (1, -1, 3)):
            for k in range(n + 1):
                t = (a + k / n) * math.pi / 2
                ps.append((cx * (hx - r) + math.cos(t) * r, y, cz * (hz - r) + math.sin(t) * r))
        return ps
    # Rings from the foot outside, over the rim and down to the water: (half x, half z, corner, y, colour)
    rings = [(0.64, 2.03, 0.10, 0.10, shade(mix(stone_, moss, 0.6), 0.55)), (0.69, 2.08, 0.12, 0.17, mix(stone_, moss, 0.45)), (0.70, 2.10, 0.13, 0.48, shade(stone_, 0.92)),
             (0.70, 2.10, 0.13, 0.862, stone_), (0.675, 2.075, 0.12, 0.9, shade(stone_, 1.12)), (0.565, 1.965, 0.10, 0.9, shade(stone_, 1.08)),
             (0.54, 1.94, 0.09, 0.872, shade(stone_, 0.92)), (0.52, 1.92, 0.08, 0.80, shade(mix(stone_, moss, 0.5), 0.62)), (0.515, 1.915, 0.08, 0.70, wet)]
    pts = [outline(a, b, c, y) for a, b, c, y, _ in rings]
    N = len(pts[0])
    tone = [rng.uniform(0.93, 1.05) for _ in range(N)]
    for i in range(len(rings) - 1):
        for k in range(N):
            j = (k + 1) % N
            ps = [pts[i][k], pts[i][j], pts[i + 1][j], pts[i + 1][k]]
            o = middle(ps); inward = i >= 5
            out = (0, 1, 0) if i == 4 else ((-1 if inward else 1) * ps[0][0] - (0), 0.4, (-1 if inward else 1) * ps[0][2])
            e = norm(cross(sub(ps[1], ps[0]), (0, 1, 0)))
            if i != 4:
                if dot(e, (o[0], 0, o[2])) < 0: e = mul(e, -1)
                out = add(mul(e, -1 if inward else 1), (0, 0.25, 0))
            cs = [shade(rings[i][4], tone[k]), shade(rings[i][4], tone[j]), shade(rings[i + 1][4], tone[j]), shade(rings[i + 1][4], tone[k])]
            m.poly('granite', ps, cs, out=out)
    # Plinths.
    for z in (-1.35, 1.35): box(m, 'granite', (-0.56, 0, z - 0.22), (0.56, 0.12, z + 0.22), None, 0, skip=('-y', '+y'), col_fn=lambda p: shade(stone_, 0.45 if p[1] < 0.05 else 0.6))
    m.poly('granite', [(-0.62, 0.10, -2.0), (0.62, 0.10, -2.0), (0.62, 0.10, 2.0), (-0.62, 0.10, 2.0)], shade(stone_, 0.3), out=(0, -1, 0))
    # The water, a shade lighter where the spout stirs it.
    wy = 0.815; W = outline(0.525, 1.925, 0.08, wy); c = (0, wy, 1.36)
    for k in range(N):
        def wc(p): return mix((0.26, 0.36, 0.36), (0.15, 0.23, 0.24), smooth(0.2, 1.8, length(sub(p, c))))
        m.poly('water', [W[k], W[(k + 1) % N], c], [wc(W[k]), wc(W[(k + 1) % N]), (0.44, 0.54, 0.54)], out=(0, 1, 0))
    # The post: chamfered, capped, on its own footing.
    def pc(p): return shade(mix(moss, stone_, smooth(0.0, 0.7, p[1])), 0.62 + 0.40 * smooth(0, 0.5, p[1]))
    box(m, 'granite', (-0.2, 0, 2.2), (0.2, 0.22, 2.6), None, 0.03, skip=('-y',), col_fn=pc)
    box(m, 'granite', (-0.165, 0.2, 2.235), (0.165, 1.80, 2.565), None, 0.04, skip=('-y', '+y'), col_fn=pc)
    box(m, 'granite', (-0.2, 1.80, 2.2), (0.2, 1.87, 2.6), stone_, 0.018)
    for a, b, o in (((-0.185, 2.215), (0.185, 2.215), (0, 1, -1)), ((0.185, 2.215), (0.185, 2.585), (1, 1, 0)), ((0.185, 2.585), (-0.185, 2.585), (0, 1, 1)), ((-0.185, 2.585), (-0.185, 2.215), (-1, 1, 0))):
        m.poly('granite', [(a[0], 1.868, a[1]), (b[0], 1.868, b[1]), (0, 2.0, 2.4)], [stone_, stone_, shade(stone_, 1.1)], out=o)
    # Its spout: an iron rose on the post and a pipe bending down to the water.
    iron = (0.20, 0.20, 0.21); s = 12 if hi else 7
    ir = lambda i, k: shade(iron, 0.9 + 0.2 * ((k * 5 % 7) / 7))
    tube(m, 'iron', [(0, 1.70, 2.24), (0, 1.70, 2.21)], [0.075, 0.062], s, ir, caps=(False, True))
    arc = [(0, 1.70, 2.21), (0, 1.715, 1.75), (0, 1.70, 1.52), (0, 1.655, 1.425), (0, 1.60, 1.40)] if not hi else \
        [(0, 1.70, 2.21), (0, 1.712, 1.95), (0, 1.717, 1.72), (0, 1.710, 1.57), (0, 1.69, 1.48), (0, 1.66, 1.43), (0, 1.625, 1.408), (0, 1.60, 1.40)]
    tube(m, 'iron', arc, [0.036] * (len(arc) - 1) + [0.040], s, ir)
    # The stream, falling a little forward.
    fall = [(0, 1.61, 1.40), (0, 1.40, 1.385), (0, 1.10, 1.365), (0, wy, 1.355)]
    tube(m, 'glow', fall, [0.021, 0.016, 0.018, 0.026], 6 if hi else 4, lambda i, k: ((0.36, 0.43, 0.46), (0.40, 0.48, 0.51), (0.38, 0.46, 0.49), (0.50, 0.58, 0.60))[i] if k % 2 else (0.30, 0.37, 0.40))
    if hi:
        for q, r in enumerate((0.10, 0.19, 0.30)):   # rings on the water
            K = 14
            for k in range(K):
                a, b = 2 * math.pi * k / K, 2 * math.pi * (k + 1) / K
                p = lambda t, rr: (math.cos(t) * rr, wy + 0.003, 1.355 + math.sin(t) * rr)
                m.poly('water', [p(a, r), p(b, r), p(b, r + 0.02), p(a, r + 0.02)], (0.50, 0.59, 0.59), out=(0, 1, 0))
    return m


def vine_post(level=''):
    """A vineyard's post: a cleft chestnut stake, weathered silver, split down one side, its head bevelled, with the
    staples its wires run through at 0.9 and 1.5 m."""
    hi = bool(level); rng = random.Random('bikar-vine-post-2'); m = Model()
    s = 12 if hi else 8; wood = (0.50, 0.44, 0.36)
    lob = [rng.uniform(0.90, 1.05) for _ in range(s)]; split = 2; lob[split] = 0.62
    ys = [0, 0.10, 0.35, 0.7, 1.0, 1.3, 1.655] if hi else [0, 0.16, 0.95, 1.655]
    ring = lambda k: lob[int(round(k / (2 * math.pi) * s)) % s]
    dirt = lambda y: 0.55 if y < 0.05 else 0.78 if y < 0.3 else 1.0
    tube(m, 'timber-post', [(0.005 * math.sin(y * 3), y, 0.005 * math.cos(y * 2.5)) for y in ys], [lambda a, y=y: 0.035 * ring(a) * (1.05 - 0.10 * y / 1.7) for y in ys], s,
         lambda i, k: shade(wood, dirt(ys[i]) * (0.42 if k == split else 0.90 + 0.16 * ((k * 5 % 7) / 7))), caps=(False, True), cap_col=(0.63, 0.56, 0.46), dome=0.045)
    for y in (0.9, 1.5):
        for z in (-1, 1) if hi else (1,):
            arc = [(z * 0.030, y - 0.014, -0.008), (z * 0.043, y - 0.010, 0), (z * 0.043, y + 0.010, 0), (z * 0.030, y + 0.014, 0.008)] if hi else [(0.028, y - 0.012, 0), (0.044, y, 0), (0.028, y + 0.012, 0)]
            tube(m, 'plain', arc, [0.0022 if hi else 0.003] * len(arc), 4 if hi else 3, lambda i, k: (0.45, 0.45, 0.44))
    return m


def washing_line(level=''):
    """A washing line from a wall (the origin, facing −z) to its post 3.55 m off: the line sagging under a towel, a shirt,
    a pair of shorts and a sheet (each its own tint), pegged and moving a little."""
    hi = bool(level); rng = random.Random('bikar-washing-line'); m = Model(); top, L = 2.05, 3.55
    wood = (0.45, 0.38, 0.30)
    def sag(t): return top - 0.075 * 4 * t * (1 - t)
    def on(t, dy=0.0, dx=0.0): return (dx, sag(t) + dy, -L * t)
    # The wall's hook, and the line.
    tube(m, 'plain', [(0, top, 0.05), (0, top, -0.03)], [0.012, 0.008], 6, lambda i, k: (0.30, 0.30, 0.31), caps=(False, True))
    steps = 16 if hi else 8
    tube(m, 'plain', [on(0.008 + i / steps * 0.985) for i in range(steps + 1)], [0.006] * (steps + 1), 5 if hi else 3, lambda i, k: (0.80, 0.80, 0.77))
    # A cloth's outline across (0…1) and down (0…1), as strips: (down, left edge, right edge)
    shapes = {
        'paint-cloth-1': (0.10, 0.26, 0.71, [(0, 0, 1), (1, 0.01, 0.99)], 0),                                              # a towel
        'paint-cloth-2': (0.31, 0.50, 0.87, 'shirt', 1),
        'paint-cloth-3': (0.56, 0.69, 0.55, 'shorts', 2),
        'paint-cloth-4': (0.735, 0.915, 1.03, [(0, 0, 1), (1, 0.0, 1.0)], 3),                                             # a sheet, folded over
    }
    U, V = (14, 14) if hi else (6, 5)
    for mat, (t0, t1, drop, shape, n) in shapes.items():
        ph = n * 1.7
        def cloth(u, v, side=0.0):
            t = t0 + (t1 - t0) * u
            fold = math.sin(u * 13 + ph) * 0.018 + math.sin(u * 23 + ph * 2 + v * 1.2) * 0.008
            blow = 0.075 * v * v * math.sin(ph + 1 + u * 2.2) + 0.05 * v * v
            hang = 0.012 * math.sin(u * math.pi) * (1 - v) + 0.012 * v * math.sin(u * 9 + ph)
            return add(on(t), (fold * (0.35 + 0.65 * v) + blow + side, -v * drop - hang, 0))
        def shadeat(u, v):
            f = math.cos(u * 13 + ph) * 0.6 + math.cos(u * 23 + ph * 2 + v * 1.2) * 0.4
            return shade((1, 1, 1), 0.90 + 0.09 * f - 0.05 * (1 - v) * (1 if v < 0.06 else 0))
        def patch(us, vs, wrap=None):
            """A sheet of cloth over the grid; `wrap(u, v)` moves its corners."""
            g = [[(wrap(u, v) if wrap else (u, v)) for u in us] for v in vs]
            for i in range(len(vs) - 1):
                for j in range(len(us) - 1):
                    q = [g[i][j], g[i][j + 1], g[i + 1][j + 1], g[i + 1][j]]
                    ps = [cloth(*p) for p in q]
                    if length(newell(ps)) < 1e-7: continue
                    m.poly(mat, ps, [shadeat(*p) for p in q], out=(1, 0, 0))
        lin = lambda a, b, k: [a + (b - a) * i / k for i in range(k + 1)]
        if shape == 'shirt':
            # Hung by its hem, upside down as shirts are: the body, tapering a little, its sleeves falling away below.
            patch(lin(0.16, 0.84, U), lin(0, 0.93, V))
            # The shoulders, falling away from a scooped neck.
            patch(lin(0.16, 0.40, max(2, U // 3)), [0.93, 1.0], lambda u, v: (u, 0.93 + (v - 0.93) * smooth(0.02, 0.30, u)))
            patch(lin(0.60, 0.84, max(2, U // 3)), [0.93, 1.0], lambda u, v: (u, 0.93 + (v - 0.93) * smooth(0.98, 0.70, u) if u < 0.98 else v))
            for s in (0, 1):
                k = 3 if hi else 2
                def sleeve(u, v, s=s):   # u 0…1 across the sleeve, v 0…1 along it
                    x, y = mix((0.16 - 0.17 * v, 0.66 + 0.27 * v), (0.16 - 0.06 * v, 0.945 + 0.06 * v), u); return (x if s == 0 else 1 - x, y)
                patch(lin(0, 1, k), lin(0, 1, k), sleeve)
        elif shape == 'shorts':
            patch(lin(0, 1, U), [0, 0.09, 0.52] if not hi else [0, 0.045, 0.09, 0.2, 0.3, 0.4, 0.52])
            legs = lin(0.52, 1, 2 if not hi else 6)
            patch(lin(0, 0.5, max(2, U // 2)), legs, lambda u, v: (u - (v - 0.52) * (0.12 + 0.02 * u), v))
            patch(lin(0.5, 1, max(2, U // 2)), legs, lambda u, v: (u + (v - 0.52) * (0.12 + 0.02 * (1 - u)), v))
        else:
            patch(lin(0, 1, U), lin(0, 1, V))
            # Folded over the line, its back hanging shorter behind.
            back = 0.30 if n == 0 else 0.55
            g = lin(0, 1, U)
            for i in range(len(g) - 1):
                kk = 3 if hi else 1
                for j in range(kk):
                    q = [(g[i], back * j / kk), (g[i + 1], back * j / kk), (g[i + 1], back * (j + 1) / kk), (g[i], back * (j + 1) / kk)]
                    ps = [add(cloth(*p), (-0.014 - 0.03 * p[1] if p[1] else 0, 0, 0)) for p in q]
                    m.poly(mat, ps, [shade(shadeat(*p), 0.86) for p in q], out=(-1, 0, 0))
        # Pegs.
        for u in ((0.10, 0.90) if shape not in ('shirt',) else (0.20, 0.80)) if n != 3 else (0.06, 0.5, 0.94):
            p = cloth(u, 0)
            for s in ((-1, 1) if hi else (1,)):
                w = 0.012 if hi else 0.017
                lo = (p[0] + (0.002 if s > 0 else -0.014) if hi else p[0] - w / 2, p[1] - 0.045, p[2] - 0.006)
                box(m, 'timber-post', lo, (lo[0] + w, p[1] + 0.035, p[2] + 0.006), (0.78, 0.64, 0.44), 0, skip=('-y',))
    # The post, on its own ground: square, chamfered, a cross arm and a cleat for the line.
    m.part('stand', (0.0, 0.0, -L))
    pc = lambda p: shade(wood, 0.55 + 0.45 * smooth(-0.1, 0.45, p[1]))
    box(m, 'timber-post', (-0.04, -0.2, -0.04), (0.04, 2.13, 0.04), None, 0.010, skip=('-y',), col_fn=pc)
    box(m, 'timber-post', (-0.047, 2.13, -0.047), (0.047, 2.15, 0.047), shade(wood, 1.1), 0.004 if hi else 0)
    tube(m, 'plain', [(0, 2.05, 0.036), (0, 2.05, 0.062)], [0.009, 0.013], 6, lambda i, k: (0.30, 0.30, 0.31), caps=(False, True))
    if hi:   # the line's tail, wound on its cleat
        box(m, 'timber-post', (-0.012, 1.15, 0.04), (0.012, 1.29, 0.062), (0.36, 0.28, 0.2), 0.004)
        for y in (1.195, 1.21, 1.225, 1.24): tube(m, 'plain', [(-0.022, y, 0.04), (-0.016, y + 0.004, 0.066), (0.016, y - 0.004, 0.066), (0.022, y, 0.04)], [0.005] * 4, 5, lambda i, k: (0.80, 0.80, 0.77))
        tube(m, 'plain', [(0.0, 2.05, 0.055), (0.014, 1.95, 0.046), (0.012, 1.5, 0.045), (0.004, 1.24, 0.058)], [0.005] * 4, 5, lambda i, k: (0.80, 0.80, 0.77))
    return m


def main():
    counts = {}
    round_ = {'round-bale': ('straw',), 'log-pile': ('logs-x',), 'trough': ('iron', 'glow'), 'vine-post': ('timber-post',), 'washing-line': ('paint-cloth-1', 'paint-cloth-2', 'paint-cloth-3', 'paint-cloth-4')}
    def made(m, name): m.soften(round_.get(name, ())); return m
    for level in ('', '.hi', '.far', '.distant'): m = hay_bale(level); m.soften(('straw',), 1.0); counts['hay-bale' + level] = m.write(COUNTRY, 'hay-bale' + level, 'Round bale in a field')
    for name, fn, title in (('round-bale', round_bale, 'Round bale, lying'), ('log-pile', log_pile, 'Log pile'), ('beehive', beehive, 'Beehive'),
                            ('trough', trough, 'Water trough'), ('vine-post', vine_post, 'Vine row post'), ('washing-line', washing_line, 'Washing line')):
        for level in ('', '.hi'): counts[name + level] = made(fn(level), name).write(COUNTRY, name + level, title)
    return counts


if __name__ == '__main__': main()
