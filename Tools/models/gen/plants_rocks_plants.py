"""The low plants and dead wood: bush, ferns, reeds, the grasses, the meadow's flowers, stump, fallen trunk, tumbleweed.

Plants are scattered by the thousand, so the full versions stay light and spend their triangles on outline: narrow
blades, petals with gaps between them, fronds that arch. The `.hi` ones (Ultra) have the same height, reach and colours
with more and finer of everything. Foliage is in `leaves` (cards of the world's leaf picture: v 0 is its top) and `sway`
(the third `vt` number is how far a corner moves in the wind); blossoms are white in `paint`, which each copy colours."""
from plants_rocks_lib import *

TREES = os.path.join(BASE, 'trees-and-plants')
BOX = {
    'bush': ((-0.966, 0.018, -0.887), (0.967, 1.353, 0.977)),
    'fern': ((-1.042, -0.05, -1.006), (1.042, 1.05, 1.006)), 'fern-clump': ((-0.979, 0.006, -0.894), (0.847, 1.0, 1.006)),
    'grass-tall': ((-0.506, -0.02, -0.439), (0.451, 1.0, 0.53)), 'grass-tuft': ((-0.294, -0.02, -0.363), (0.313, 0.6, 0.35)),
    'reeds': ((-0.5, 0.0, -0.5), (0.5, 1.6, 0.5)),
    'stump': ((-0.713, -0.06, -0.772), (0.725, 0.5, 0.807)), 'fallen-trunk': ((-0.893, -0.193, -5.454), (0.88, 1.224, 4.004)),
    'tumbleweed': ((-0.45, 0.0, -0.45), (0.45, 0.90, 0.45)),
}
DENSE, OPEN, BUSH, NEEDLES = (0, 0), (1, 0), (0, 1), (1, 1)
STEM = (0.36, 0.51, 0.24)
WHITE = (0.97, 0.96, 0.95)


def uv(q, u, v): return ((q[0] + 0.03 + 0.94 * u) / 2, (q[1] + 0.03 + 0.94 * v) / 2)


def card(m, c, u, v, q, col, w, heart, dark=0.8):
    """A leaf card about `c`, `u` and `v` its half width and half height (v towards its top)."""
    ps = [add(sub(c, u), v), add(add(c, u), v), sub(add(c, u), v), sub(sub(c, u), v)]
    ns = [norm(sub(p, heart)) for p in ps]
    lo, hi = min(p[1] for p in ps), max(p[1] for p in ps)
    m.poly('leaves', ps, [shade(col, dark + (1 - dark) * (p[1] - lo) / max(hi - lo, 1e-6)) for p in ps],
           uvs=[uv(q, 0, 0), uv(q, 1, 0), uv(q, 1, 1), uv(q, 0, 1)], w=w, ns=ns)


def bush(level):
    """A bush of leafy sprays set as shingles are, each facing out of it, over a dark leafy inside: an uneven outline,
    lobed, taller to one side."""
    rng = random.Random('bikar-bush-5'); m = Model(); heart = (0, 0.42, 0)
    green = (0.300, 0.500, 0.215); hi = level == '.hi'
    if level == '.distant':
        # Two sprays crossed (a solid lump of as few faces is a pointed tent, and a far hedge of them a row of teeth).
        for k, a in enumerate((0.5, 2.07)):
            card(m, (0, 0.68, 0), flat(a, 0.96), (0, 0.67, 0), (DENSE, BUSH)[k], shade(green, 0.86), 0.35, (0, 0.2, 0), 0.72)
        return m
    if level == '.far':
        for k, a in enumerate((0.3, 1.35, 2.40)):
            card(m, (0, 0.68, 0), flat(a, 0.92), (0, 0.66, 0), (BUSH, DENSE, BUSH)[k], shade(green, 0.95), 0.35, (0, 0.3, 0))
        return m
    lobe = lambda a: 1 + 0.13 * math.sin(2 * a + 0.6) + 0.10 * math.sin(3 * a + 2.0)
    # Its inside: sprays in shade, close about the stems, so there's no seeing through it.
    for k in range(9 if hi else 6):
        a = k * 2.4; c = add(flat(a, 0.30), (0, 0.26 + 0.075 * k * (6 / 9 if hi else 1), 0)); o = norm(add(flat(a), (0, 0.15, 0))); u, v = frame(o)
        if v[1] < 0: u, v = mul(u, -1), mul(v, -1)
        card(m, c, mul(u, 0.36), mul(v, 0.36), BUSH, shade(green, rng.uniform(0.50, 0.62)), 0.15, heart, 0.8)
    rows = [(14, 0.64, 0.20, 0.24), (16, 0.72, 0.44, 0.25), (15, 0.66, 0.68, 0.25), (12, 0.50, 0.90, 0.24), (8, 0.31, 1.07, 0.23), (4, 0.12, 1.18, 0.21)] if hi else \
        [(10, 0.62, 0.24, 0.29), (11, 0.68, 0.53, 0.30), (9, 0.54, 0.81, 0.29), (6, 0.31, 1.02, 0.27), (2, 0.10, 1.15, 0.24)]
    for n, r, y, s in rows:
        a0 = rng.uniform(0, 6.28)
        for k in range(n):
            a = a0 + (k + rng.uniform(-0.18, 0.18)) * 2 * math.pi / n; g = lobe(a)
            c = add(flat(a, r * g * rng.uniform(0.92, 1.08)), (0, y * (0.88 + 0.12 * g) + 0.06 * math.sin(a + 1) * y + rng.uniform(-0.04, 0.05), 0))
            o = norm(add(sub(c, heart), mul(ball(rng, -1), 0.24))); o = norm(add(o, flat(a, 0.9 * smooth(0.75, 1.1, y))))
            u, v = frame(o); t = rng.uniform(-0.5, 0.5); u, v = add(mul(u, math.cos(t)), mul(v, math.sin(t))), sub(mul(v, math.cos(t)), mul(u, math.sin(t)))
            if v[1] < 0: u, v = mul(u, -1), mul(v, -1)
            z = s * rng.uniform(0.88, 1.16)
            col = shade(mix(green, (0.39, 0.55, 0.22), rng.uniform(0, 0.55)), rng.uniform(0.84, 1.08) * (0.78 + 0.24 * y))
            card(m, c, mul(u, z), mul(v, z), BUSH if rng.random() < 0.8 or not hi else OPEN, col, 0.2 + 0.22 * y, heart, 0.74)
    for k in range(8 if hi else 3):
        a = rng.uniform(0, 6.28); foot, top = flat(a, rng.uniform(0.02, 0.12)), add(flat(a + 0.3, rng.uniform(0.25, 0.45)), (0, 0.6, 0)); c = (0.27, 0.21, 0.15)
        if not hi: m.poly('sway', [add(foot, flat(a + 1.57, 0.02)), sub(foot, flat(a + 1.57, 0.02)), top], c, w=[0, 0, 0.2], ns=[flat(a)] * 3)
        else: tube(m, 'sway', [foot, add(mix(foot, top, 0.5), (0, 0.06, 0)), top], [0.018, 0.013, 0.005], 4, lambda i, kk: c, w=[0, 0.08, 0.2], round_=True)
    return m


def frond(m, a, reach, rise, width, tones, rng, hi=False, bare=0.16, droop=1.0, roll=0.0):
    """A fern's frond from the crown at the origin: out towards `a`, up `rise` and over, a feathered blade narrowing to its
    tip. Close up (`hi`) it's a rib with its leaflets in pairs."""
    d, s = flat(a), flat(a + math.pi / 2)
    def spine(t): return add(mul(d, reach * (0.10 * t + 0.90 * t ** 1.35)), (0, rise * (2.35 * t - (1.35 + 0.35 * droop) * t * t), 0))
    def tangent(t): return norm(sub(spine(t + 0.02), spine(t - 0.02)))
    def over(t):
        n = norm(cross(s, tangent(t))); return n if n[1] > 0 else mul(n, -1)
    def across(t): return norm(add(mul(s, math.cos(roll)), mul(over(t), math.sin(roll))))
    col = lambda t: mix(tones[0], tones[1], smooth(0.1, 1.0, t))
    sway = lambda t: 0.7 * t * t
    up = lambda t: norm(add((0, 1, 0), mul(d, 0.5)))
    if not hi:   # its rib, bent twice, and leaflets in four pairs, swept forward and overlapping along it
        rib = [0, 0.42, 0.82]; hw = [0.011, 0.009, 0.005]
        rc = lambda t: shade(mix((0.34, 0.30, 0.14), tones[1], 0.3 + 0.7 * t), 0.9)
        for i in range(2):
            t0, t1 = rib[i], rib[i + 1]; a0, a1 = mul(across(max(t0, 0.02)), hw[i]), mul(across(t1), hw[i + 1])
            q = [(sub(spine(t0), a0), t0), (add(spine(t0), a0), t0), (add(spine(t1), a1), t1)] + [(sub(spine(t1), a1), t1)]
            m.poly('sway', [p for p, _ in q], [rc(t) for _, t in q], w=[sway(t) for _, t in q], ns=[up(t) for _, t in q])
        for t, L in ((0.20, 1.10), (0.38, 1.18), (0.56, 0.95), (0.74, 0.62)):
            if t < 0.3 and reach < 0.75: continue   # (the short inner fronds start higher)
            p, tg, ac = spine(t), tangent(t), across(t); wide = 0.125 * reach
            for sd in (-1, 1):
                o = norm(add(add(mul(ac, sd), mul(tg, 0.62)), mul(over(t), -0.16))); c = shade(col(t), rng.uniform(0.88, 1.06))
                m.poly('leaves', [sub(p, mul(tg, wide)), add(p, mul(tg, wide)), add(p, mul(o, width * L))], [shade(c, 0.80), shade(c, 0.80), c],
                       uvs=[uv(NEEDLES, 0, 1), uv(NEEDLES, 1, 1), uv(NEEDLES, 0.5, 0.02)], w=[sway(t)] * 2 + [min(1, sway(t) + 0.06)], ns=[up(t)] * 3)
        a0 = mul(across(0.82), width * 0.36)
        m.poly('leaves', [sub(spine(0.80), a0), add(spine(0.80), a0), spine(1.03)], col(1.0), uvs=[uv(NEEDLES, 0, 1), uv(NEEDLES, 1, 1), uv(NEEDLES, 0.5, 0.0)],
               w=[sway(0.82)] * 2 + [sway(1.0)], ns=[up(1)] * 3)
        return
    ts = [0, 0.25, 0.5, 0.75, 0.98]
    tube(m, 'sway', [spine(t) for t in ts], [0.009, 0.007, 0.0055, 0.004, 0.0015], 3, lambda i, k: shade(mix((0.34, 0.30, 0.14), tones[1], ts[i]), 0.85), w=[sway(t) for t in ts], round_=True)
    pairs = 11
    for i in range(pairs):
        t = bare + (0.97 - bare) * (i / pairs) ** 0.95
        k = (t - bare) / (1 - bare)
        L = width * (1.35 * (1 - k) ** 0.85 + 0.06) * (0.75 if i == 0 else 1)
        wide = 0.80 * reach * (1 - bare) / pairs
        p, tg, ac = spine(t), tangent(t), across(t)
        for sd in (-1, 1):
            o = norm(add(add(mul(ac, sd), mul(tg, 0.38)), mul(over(t), -0.16 - rng.uniform(0, 0.12))))
            q = add(p, mul(o, L * rng.uniform(0.92, 1.06)))
            c = shade(mix(col(t), (0.46, 0.56, 0.24), rng.uniform(0, 0.25)), rng.uniform(0.88, 1.06))
            m.poly('leaves', [sub(p, mul(tg, wide)), add(p, mul(tg, wide)), q], [shade(c, 0.82), shade(c, 0.82), c],
                   uvs=[uv(NEEDLES, 0, 1), uv(NEEDLES, 1, 1), uv(NEEDLES, 0.5, 0.02)], w=[sway(t)] * 2 + [min(1, sway(t) + 0.06)], ns=[up(t)] * 3)
    m.poly('leaves', [sub(spine(0.93), mul(across(0.93), 0.05)), add(spine(0.93), mul(across(0.93), 0.05)), spine(1.03)], col(1.0),
           uvs=[uv(NEEDLES, 0.1, 1), uv(NEEDLES, 0.9, 1), uv(NEEDLES, 0.5, 0.0)], w=[sway(0.93)] * 2 + [sway(1.0)], ns=[up(1)] * 3)


def fern(level, clump=False):
    rng = random.Random('bikar-fern-' + ('clump' if clump else 'one')); m = Model()
    tones = ((0.20, 0.335, 0.125), (0.385, 0.525, 0.21)) if clump else ((0.205, 0.37, 0.145), (0.36, 0.555, 0.24))
    if level == '.far':
        for a in (0.5, 2.07): card(m, (0, 0.5, 0), flat(a, 1.18), (0, 0.55, 0), OPEN, mix(*tones, 0.6), 0.3, (0, -0.6, 0), 0.7)
        return m
    n = 7
    for i in range(n if level == '' else n + 4):
        k = n if level == '' else n + 4
        inner = i % 3 == 2
        frond(m, 2 * math.pi * i / k + rng.uniform(-0.2, 0.2), rng.uniform(0.9, 1.08) * (0.62 if inner else 1), rng.uniform(0.92, 1.1) * (1.22 if inner else 1),
              rng.uniform(0.20, 0.25) * (0.85 if inner else 1) * 1.3, [shade(t, rng.uniform(0.9, 1.08)) for t in tones], rng, level == '.hi', roll=rng.uniform(-0.45, 0.45))
    return m


def reeds(level):
    """A stand of bulrush: a thick clump of slim blades, tall and short, leaning and bent over, and brown round heads like
    cigars on stiff stalks among them."""
    rng = random.Random('bikar-reeds-3'); m = Model(); hi = level == '.hi'
    low, high, dry = (0.33, 0.42, 0.18), (0.55, 0.62, 0.30), (0.72, 0.68, 0.42)
    if level == '.far':
        for i in range(4):   # four slim sprays
            c, e = flat(i * 1.57 + 0.4, 0.24), flat(i * 1.57 + (0.4 if i % 2 else 1.97), 0.15); q = mix(low, high, 0.6)
            m.poly('leaves', [sub(c, e), add(c, e), add(mul(c, 1.5), (0, 1.6 - 0.12 * (i % 3), 0))], [shade(q, 0.75)] * 2 + [q], uvs=[uv(NEEDLES, 0, 1), uv(NEEDLES, 1, 1), uv(NEEDLES, 0.5, 0)], w=[0, 0, 0.55], ns=[norm((c[0], 1, c[2]))] * 3)
        return m
    tones = (low, high, dry)
    for i in range(46 if hi else 21):
        n = 46 if hi else 21; f = (i + 0.4) / n; a = i * 2.4 + rng.uniform(-0.4, 0.4)
        blade(m, flat(a, 0.33 * math.sqrt(f)), a + rng.uniform(-0.7, 0.7), rng.uniform(0.62, 1.0) * 1.42 * (1 - 0.18 * f), rng.uniform(0.0, 0.16) + 0.08 * f, rng.uniform(0.0, 0.30) * (1 if i % 3 else 1.6),
              0.021 if hi else 0.030, tones, rng, 4 if hi else (2 if i % 3 else 3) if i % 2 else 1, 0.55)
    head, spike_ = (0.33, 0.20, 0.115), (0.62, 0.52, 0.32)
    for i in range(7 if hi else 4):
        a = i * 2.4 + 0.9; foot = flat(a, 0.07 + 0.045 * i * (0.6 if hi else 1)); lean = flat(a + rng.uniform(-0.5, 0.5), rng.uniform(0.04, 0.15))
        top = add(foot, add(lean, (0, (1.50, 1.24, 1.38, 1.08, 1.44, 1.16, 1.30)[i], 0))); d = norm(sub(top, foot)); L = rng.uniform(0.15, 0.19); R = 0.0165
        s = mul(norm(cross(d, (0.3, 0, 1))), 0.006); b = sub(top, mul(d, L)); k = norm(add((0, 1, 0), flat(a, 0.3))); w = 0.5
        if hi: tube(m, 'sway', [foot, mix(foot, b, 0.5), b], [0.006, 0.0055, 0.005], 4, lambda ii, kk: mix(low, high, 0.3 + 0.35 * ii), w=[0, 0.2, w], round_=True)
        else: m.poly('sway', [sub(foot, s), add(foot, s), b], [shade(low, 0.95)] * 2 + [high], w=[0, 0, w], ns=[k] * 3)
        path = [add(b, mul(d, L * t)) for t in ((0, 0.05, 0.18, 0.82, 0.95, 1.0) if hi else (0, 0.12, 0.88, 1.0))]
        rad = [0.004, R * 0.75, R, R, R * 0.75, 0.004] if hi else [0.0001, R, R, 0.0001]
        shades = lambda ii, kk: shade(head, 0.82 + 0.34 * (0.5 + 0.5 * math.sin(kk * 2.1)) + 0.05 * ii)
        if hi:
            tube(m, 'sway', path, rad, 9, shades, w=[w] * 6, round_=True)
            tube(m, 'sway', [top, add(top, mul(d, 0.07))], [0.004, 0.0008], 4, lambda ii, kk: spike_, w=[w, w], round_=True)
        else:
            # Three-sided, but its normals are round. Its ends come to points: triangles.
            u, v = frame(d); ring = lambda c: [(add(c, mul(o, R * 1.15)), o) for o in [add(mul(u, math.cos(t)), mul(v, math.sin(t))) for t in (0.3, 2.394, 4.489)]]
            r0, r1 = ring(path[1]), ring(path[2])
            for j in range(3):
                q = (j + 1) % 3
                m.poly('sway', [r0[j][0], r0[q][0], r1[q][0], r1[j][0]], [shades(0, j), shades(0, q), shades(2, q), shades(2, j)], w=w, ns=[r0[j][1], r0[q][1], r1[q][1], r1[j][1]], out=add(r0[j][1], r0[q][1]))
                m.poly('sway', [r1[j][0], r1[q][0], add(top, mul(d, 0.012))], [shades(1, j), shades(1, q), shade(head, 1.2)], w=w, ns=[r1[j][1], r1[q][1], d], out=add(r1[j][1], r1[q][1]))
                m.poly('sway', [r0[j][0], r0[q][0], path[0]], shade(head, 0.7), w=w, ns=[r0[j][1], r0[q][1], mul(d, -1)], out=add(r0[j][1], r0[q][1]))
            e = mul(s, 0.55); m.poly('sway', [sub(top, e), add(top, e), add(top, mul(d, 0.08))], spike_, w=w, ns=[k] * 3)
    return m


GRASS = ((0.40, 0.58, 0.26), (0.53, 0.68, 0.32), (0.82, 0.80, 0.50))
MEADOW = ((0.46, 0.68, 0.27), (0.58, 0.79, 0.33), (0.72, 0.86, 0.40))
MEADOW_DRY = ((0.50, 0.48, 0.27), (0.72, 0.65, 0.38), (0.90, 0.82, 0.55))


def blade(m, root, a, h, lean, bend, width, tones, rng, joints=2, w_top=0.95):
    """A blade of grass: up from `root`, out towards `a` by `lean` of its height, arching over by `bend`. One triangle
    (`joints` 1) or tapered in steps. Its normals point up: lit as the ground it grows from."""
    d, s = flat(a), flat(a + math.pi / 2 + rng.uniform(-0.7, 0.7))
    def at(t): return add(root, add(mul(d, h * (lean * t + bend * t * t)), (0, h * (t - 0.42 * bend * t * t), 0)))
    tone, dry = rng.uniform(0.90, 1.08), rng.uniform(0.0, 0.55)
    tip = mix(tones[2], tones[1], dry)
    def col(t): return shade(mix(shade(tones[0], 0.84), tones[1], t / 0.6) if t < 0.6 else mix(tones[1], tip, (t - 0.6) / 0.4), tone)
    n = norm(add((0, 1, 0), mul(d, 0.3)))
    face = sub((0, 1, 0), d)   # its upper side, all the way along
    sw = lambda t: w_top * t ** 1.3
    ts = {1: [0], 2: [0, 0.55], 3: [0, 0.36, 0.70], 4: [0, 0.28, 0.55, 0.80]}[joints]
    hw = lambda t: width / 2 * (0.8 + 0.6 * t if t < 0.4 else 1.04 * (1 - (t - 0.4) * 0.95))
    for t0, t1 in zip(ts, ts[1:]):
        p, q = at(t0), at(t1)
        m.poly('sway', [sub(p, mul(s, hw(t0))), add(p, mul(s, hw(t0))), add(q, mul(s, hw(t1))), sub(q, mul(s, hw(t1)))], [col(t0)] * 2 + [col(t1)] * 2, w=[sw(t0)] * 2 + [sw(t1)] * 2, ns=[n] * 4, out=face)
    t = ts[-1]; p = at(t); k = hw(t) if joints > 1 else width / 2
    m.poly('sway', [sub(p, mul(s, k)), add(p, mul(s, k)), at(1)], [col(t)] * 2 + [col(1)], w=[sw(t)] * 2 + [sw(1)], ns=[n] * 3, out=face)


def seed_head(m, root, top, col, head, rng, hi=False, size=0.05):
    """A flowering stalk: a thin stem and its seed head."""
    d = norm(sub(top, root)); s = flat(rng.uniform(0, 6.28)); n = (0, 1, 0)
    m.poly('sway', [sub(root, mul(s, 0.0045)), add(root, mul(s, 0.0045)), top], [shade(col, 0.85)] * 2 + [col], w=[0, 0, 0.7], ns=[n] * 3)
    tip = add(top, mul(d, size)); mid = add(top, mul(d, -size * 0.25)); b = add(top, mul(d, -size * 1.3))
    a0 = rng.uniform(0, 3.14)
    for j in range(2 if hi else 1):
        e = flat(a0 + 1.57 * j)
        m.poly('sway', [b, add(mid, mul(e, size * 0.17)), tip, sub(mid, mul(e, size * 0.17))], [shade(head, 0.82), head, shade(head, 1.12), head], w=[0.6, 0.65, 0.75, 0.65], ns=[n] * 4)
    if hi:
        for z in range(5):
            q = mix(b, tip, 0.1 + 0.17 * z); g = flat(z * 2.4)
            m.poly('sway', [q, add(q, mul(d, size * 0.3)), add(q, add(mul(g, size * 0.32), mul(d, size * 0.45)))], shade(head, 0.9 + 0.05 * z), w=0.7, ns=[n] * 3)


def tuft(level, tall):
    rng = random.Random('bikar-tuft-' + ('tall' if tall else 'low')); m = Model(); H = 1.0 if tall else 0.6; hi = level == '.hi'
    n = 44 if hi else 12
    for i in range(n):
        a = i * 2.4 + rng.uniform(-0.3, 0.3); f = (i + 0.5) / n   # the middle ones stand, the outer ones lean and arch
        blade(m, add(flat(a, 0.012 + 0.07 * f), (0, -0.02, 0)), a, H * rng.uniform(0.82, 1.0) * (1 - 0.30 * f), 0.05 + 0.24 * f, 0.12 + 0.58 * f,
              (0.013 if hi else 0.017) * (1.25 if tall else 1), GRASS, rng, 4 if hi else 3)
    for i in range(34 if hi else 28):   # the short growth at its foot
        a = i * 2.4 + 1
        blade(m, add(flat(a, rng.uniform(0.02, 0.10)), (0, -0.02, 0)), a, H * rng.uniform(0.30, 0.78), rng.uniform(0.12, 0.6), 0.2, 0.012 if hi else 0.014, GRASS, rng, 2 if hi else 1)
    if hi:
        for i in range(5):
            a = rng.uniform(0, 6.28); seed_head(m, flat(a, 0.03), add(flat(a, H * rng.uniform(0.08, 0.28)), (0, H * rng.uniform(0.80, 0.93), 0)), GRASS[1], (0.76, 0.70, 0.44), rng, True, 0.055)
    return m


SWARD, HAY, BUNCH, HERBS = (0, 0), (1, 0), (0, 1), (1, 1)     # grasses.png's quarters (Tools/textures/make_grasses.py)
SWARD_GREEN, SWARD_DRY = (0.405, 0.575, 0.300), (0.610, 0.575, 0.440)


def grass_card(m, x, z, a, half, tall, q, col, top=0.0, lean=0.0, w=0.8):
    """Grass as a picture: a card standing on the ground at (x, z) across the way `a`, `half` its half width, its top leaning
    by `lean`; `top` how much of the picture's own top is left off. Lit as the ground is (its normals point up), a little to
    the side it leans. One weight in the wind for the card (it's packed over the picture's place); the shader holds its foot still."""
    u, o = flat(a, half), flat(a + math.pi / 2); foot = (x, -0.03, z); head = add((x, tall, z), mul(o, lean)); n = norm(add((0, 1, 0), mul(o, 0.22)))
    m.poly('leaves-grass', [sub(head, u), add(head, u), add(foot, u), sub(foot, u)], col, uvs=[uv(q, 0, top), uv(q, 1, top), uv(q, 1, 1), uv(q, 0, 1)], w=[w] * 4, ns=[n] * 4)


def meadow(level, name, height, seeds, dry=False):
    """A patch of sward a stride across: cards of the grasses' picture standing at all angles, low turf with taller stems
    (`seeds`) or a dry bunch among it. Their feet are close enough together that patches side by side are one sward."""
    rng = random.Random('bikar-' + name); m = Model(); hi = level == '.hi'
    green = SWARD_DRY if dry else SWARD_GREEN
    tone = lambda: shade(mix(green, (0.52, 0.62, 0.34) if not dry else (0.55, 0.53, 0.40), rng.uniform(0, 0.4)), rng.uniform(0.92, 1.07))
    n = 7 if hi else 4
    for i in range(n):
        a = i * math.pi / n + rng.uniform(-0.2, 0.2); r = 0.17 * math.sqrt((i + 0.3) / n); b = i * 2.4
        tall = seeds > 2 and i % 2 == 0; q = BUNCH if dry and i % 3 != 2 else HAY if tall else SWARD
        h = height * (1.0 if q == HAY else 0.88 if q == BUNCH else rng.uniform(0.62, 0.80) if seeds > 2 else rng.uniform(0.9, 1.15))
        grass_card(m, math.cos(b) * r, math.sin(b) * r, a, (0.34 if q == BUNCH else 0.40 if tall else 0.32) * rng.uniform(0.9, 1.08), h, q, tone(), 0.24 if q in (SWARD, BUNCH) else 0.0, rng.uniform(-0.10, 0.10))
    return m


def herbs(m, rng, n, reach, tall, half=0.24):
    """The leaves a clump of flowers stands in."""
    for i in range(n):
        a = i * math.pi / n + rng.uniform(-0.25, 0.25); b = i * 2.4; r = reach * math.sqrt((i + 0.2) / n)
        grass_card(m, math.cos(b) * r, math.sin(b) * r, a, half * rng.uniform(0.9, 1.1), tall * rng.uniform(0.85, 1.05), HERBS, shade((0.42, 0.57, 0.27), rng.uniform(0.92, 1.08)), 0.30, rng.uniform(-0.04, 0.04), 0.2)


def sage(level):
    """A low grey desert shrub: a dome of small-leaved sprays on a few woody stems."""
    rng = random.Random('bikar-sage'); m = Model(); hi = level == '.hi'
    for i in range(9 if hi else 5):
        a = i * 2.4; r = 0.16 if i else 0.0
        grass_card(m, math.cos(a) * r, math.sin(a) * r, a * 1.7, 0.36 * rng.uniform(0.85, 1.1), 0.50 * rng.uniform(0.8, 1.05), HERBS if i % 2 else BUNCH, shade(mix((0.52, 0.54, 0.42), (0.62, 0.58, 0.42), rng.random()), rng.uniform(0.9, 1.08)), 0.28, 0.10, 0.4)
    return m


def pebbles(level, big=False):
    """What lies along a road's edge and on dry ground: a few cleaved stones, half in the soil. `big`: two or three you'd
    step round, and the small ones that came off them."""
    rng = random.Random('bikar-stones-' + ('big' if big else 'small')); m = Model(); hi = level == '.hi'
    sizes = [0.24, 0.16, 0.10, 0.06, 0.05] if big else [0.085, 0.065, 0.05, 0.045, 0.035, 0.03]
    for i, k in enumerate(sizes):
        a = i * 2.4 + rng.uniform(-0.5, 0.5); r = (0.08 + 0.11 * i) if big else 0.42 * math.sqrt((i + 0.2) / len(sizes)); c = add(flat(a, r), (0, k * 0.12, 0))
        col = shade(mix((0.66, 0.65, 0.61), (0.60, 0.54, 0.46), rng.random()), rng.uniform(0.84, 1.10))
        for n, f in hull(stone(rng, 5 if k > 0.1 else 2, (1.0, 0.72, 0.86), 0.5, depth=(0.25, 0.5), jitter=0.3), 6.0):
            ps = [add(c, mul(p, k)) for p in f]
            if n[1] < -0.55 or max(p[1] for p in ps) < 0: continue
            m.poly('plain', ps, [shade(col, (0.62 + 0.40 * smooth(-0.02, k * 0.7, p[1])) * rng.uniform(0.95, 1.05)) for p in ps], out=n)
    return m


def stalk(m, root, top, col, w, hi, r=0.0045):
    if hi:
        mid = add(mix(root, top, 0.5), (0.35 * (root[0] - top[0]) * 0.3, 0.02, 0.1 * (root[2] - top[2])))
        tube(m, 'sway', [root, mid, top], [r * 1.1, r * 0.9, r * 0.7], 3, lambda i, k: shade(col, 0.85 + 0.12 * i), w=[0, w * 0.5, w], round_=True)
    else:
        s = norm(cross(sub(top, root), (0.3, 0, 1)))
        m.poly('sway', [sub(root, mul(s, r * 1.7)), add(root, mul(s, r * 1.7)), top], [shade(col, 0.85)] * 2 + [shade(col, 1.15)], w=[0, 0, w], ns=[(0, 1, 0.25)] * 3)


def leaf(m, root, a, reach, up, width, col, w, hi=False):
    """A leaf lying out from `root`: a folded lance (two triangles), or three close up."""
    d, s = flat(a), flat(a + math.pi / 2)
    mid, tip = add(root, add(mul(d, reach * 0.5), (0, up, 0))), add(root, add(mul(d, reach), (0, up * 0.8, 0)))
    c1 = shade(col, 1.18); n = norm(add((0, 1, 0), mul(d, 0.3)))
    if hi:
        m.poly('sway', [root, add(mid, add(mul(s, width), (0, 0.008, 0))), mid], [shade(col, 0.8), c1, col], w=[0, w * 0.4, w * 0.4], ns=[n] * 3)
        m.poly('sway', [root, mid, add(mid, add(mul(s, -width), (0, 0.008, 0)))], [shade(col, 0.8), col, c1], w=[0, w * 0.4, w * 0.4], ns=[n] * 3)
        m.poly('sway', [mid, add(mid, add(mul(s, width), (0, 0.008, 0))), tip], [col, c1, c1], w=[w * 0.4, w * 0.4, w], ns=[n] * 3)
        m.poly('sway', [mid, tip, add(mid, add(mul(s, -width), (0, 0.008, 0)))], [col, c1, c1], w=[w * 0.4, w, w * 0.4], ns=[n] * 3)
    else: m.poly('sway', [add(root, mul(s, width * 0.5)), add(root, mul(s, -width * 0.5)), tip], [shade(col, 0.85)] * 2 + [c1], w=[0, 0, w], ns=[n] * 3)


def spots(rng, n, reach, low, high):
    """Heads spread evenly over a clump, the middle ones tallest."""
    out = []
    for i in range(n):
        f = math.sqrt((i + 0.3) / n); a = i * 2.4 + rng.uniform(-0.35, 0.35)
        out.append(add(flat(a, reach * f), (0, high - (high - low) * f * rng.uniform(0.6, 1.0), 0)))
    return out


def tilted(rng, k): return norm((rng.uniform(-k, k), 1, rng.uniform(-k, k)))


def petals(m, c, up, n, r0, r1, width, cup, w, rng, hi=False, tone=(0.80, 1.0), layers=1, notch=False):
    """`n` petals round `c`, facing `up`: from `r0` out to `r1`, `width` across, their tips `cup` higher. Full: a triangle
    each, broad at the tip, so there are gaps between; close up, rounded and cupped."""
    u, v = frame(up); a0 = rng.uniform(0, 6.28)
    for l in range(layers):
        for i in range(n):
            a = a0 + (i + 0.5 * l + rng.uniform(-0.12, 0.12)) * 2 * math.pi / n; r = r1 * rng.uniform(0.92, 1.06) * (1 - 0.18 * l)
            d = add(mul(u, math.cos(a)), mul(v, math.sin(a))); s = cross(up, d)
            def at(t, x, z): return add(c, add(add(mul(d, r0 + (r - r0) * t), mul(s, x * width)), mul(up, z * cup + 0.004 * l)))
            k = rng.uniform(0.94, 1.03); c0, c1 = shade(WHITE, tone[0] * k), shade(WHITE, tone[1] * k)
            nn = lambda x: norm(add(up, add(mul(d, -0.25), mul(s, x * 0.3))))
            if hi:
                ps = [at(0, -0.14, 0), at(0, 0.14, 0), at(0.55, 0.50, 0.45), at(0.90, 0.36, 0.95), at(1.0, 0, 1.0 - (0.12 if notch else 0)), at(0.90, -0.36, 0.95), at(0.55, -0.50, 0.45)]
                cs = [c0, c0, mix(c0, c1, 0.6), c1, c1, c1, mix(c0, c1, 0.6)]
                mid, mc = at(0.55, 0, 0.32), shade(mix(c0, c1, 0.6), 0.94)
                for q in range(7): m.poly('paint', [mid, ps[q], ps[(q + 1) % 7]], [mc, cs[q], cs[(q + 1) % 7]], w=w, ns=[nn(0)] * 3, out=up)
            elif width > 0.045: m.poly('paint', [at(0, 0, 0), at(0.72, 0.5, 0.55), at(1, 0, 1), at(0.72, -0.5, 0.55)], [c0, shade(c1, 0.96), c1, shade(c1, 0.92)], w=w, ns=[nn(0), nn(1), nn(0), nn(-1)], out=up)
            else: m.poly('paint', [at(0, 0, 0), at(1, 0.5, 1), at(1, -0.5, 1)], [c0, c1, shade(c1, 0.94)], w=w, ns=[nn(0), nn(1), nn(-1)], out=up)


def button(m, c, up, r, h, col, w, sides, rings=1):
    """A flower's middle: a low dome."""
    u, v = frame(up); prev = None
    for j in range(rings):
        rr, z = r * math.cos(j / rings * 1.35), h * math.sin(j / rings * 1.35)
        ring = [add(c, add(mul(add(mul(u, math.cos(2 * math.pi * k / sides)), mul(v, math.sin(2 * math.pi * k / sides))), rr), mul(up, z))) for k in range(sides)]
        cc = shade(col, 0.8 + 0.2 * j / rings)
        if prev:
            for k in range(sides): m.poly('sway', [prev[k], prev[(k + 1) % sides], ring[(k + 1) % sides], ring[k]], cc, w=w, ns=[up] * 4, out=up)
        prev = ring
    top = add(c, mul(up, h))
    if sides < 5: m.poly('sway', prev, col, w=w, ns=[up] * sides, out=up); return
    for k in range(sides): m.poly('sway', [prev[k], prev[(k + 1) % sides], top], [shade(col, 0.88)] * 2 + [col], w=w, ns=[up] * 3, out=up)


def daisies(level):
    rng = random.Random('bikar-daisies-2'); m = Model(); hi = level == '.hi'
    for i, top in enumerate(spots(rng, 9 if hi else 5, 0.25, 0.40, 0.60)):
        up = tilted(rng, 0.38)
        stalk(m, (top[0] * 0.35, -0.02, top[2] * 0.35), top, STEM, 0.2, hi)
        petals(m, top, up, 13 if hi else 10, 0.010, rng.uniform(0.052, 0.062), 0.026 if hi else 0.035, 0.006, 0.2, rng, hi, (0.88, 1.0))
        button(m, add(top, mul(up, 0.004)), up, 0.018 if hi else 0.020, 0.012, (0.93, 0.70, 0.10), 0.2, 8 if hi else 5, 2 if hi else 1)
    herbs(m, rng, 5 if hi else 3, 0.13, 0.30)
    return m


def poppies(level):
    rng = random.Random('bikar-poppies-2'); m = Model(); hi = level == '.hi'; hairy = (0.33, 0.43, 0.22)
    for i, top in enumerate(spots(rng, 8 if hi else 5, 0.22, 0.36, 0.57)):
        up = tilted(rng, 0.45)
        stalk(m, (top[0] * 0.35, -0.02, top[2] * 0.35), top, hairy, 0.2, hi)
        r = rng.uniform(0.058, 0.072)
        # Four broad petals in two pairs, one inside the other, dark at the heart.
        if hi: petals(m, top, up, 2, 0.004, r, r * 1.75, r * 0.52, 0.2, rng, True, (0.45, 1.0)); petals(m, add(top, mul(up, 0.004)), up, 2, 0.004, r * 0.94, r * 1.7, r * 0.72, 0.2, rng, True, (0.45, 0.96))
        else:
            u, v = frame(up); a0 = rng.uniform(0, 6.28)
            for k in range(4):   # each a rounded fan, the inner pair standing closer
                b = a0 + k * math.pi / 2; inner = k % 2; g = r * (0.93 if inner else 1.05)
                def at(t, x, z): return add(top, add(mul(add(mul(u, math.cos(b + t)), mul(v, math.sin(b + t))), g * x), mul(up, r * z * (1.25 if inner else 1))))
                ps = [top, at(-0.88, 0.86, 0.50), at(-0.32, 1.05, 0.60), at(0.34, 1.0, 0.66), at(0.88, 0.84, 0.48)]; t = 0.90 if inner else 1.0
                m.poly('paint', ps, [shade(WHITE, 0.36), shade(WHITE, 0.88 * t), shade(WHITE, t), shade(WHITE, 0.97 * t), shade(WHITE, 0.85 * t)], w=0.2, ns=[up] * 5, out=up)
        button(m, add(top, mul(up, 0.006)), up, 0.013 if hi else 0.015, 0.016, (0.13, 0.14, 0.09), 0.2, 7 if hi else 4, 2 if hi else 1)
        if hi:
            u, v = frame(up)
            for k in range(12):   # its stamens
                d = add(mul(u, math.cos(k * 0.524)), mul(v, math.sin(k * 0.524))); p = add(top, add(mul(d, 0.011), mul(up, 0.006)))
                q = add(top, add(mul(d, 0.021), mul(up, 0.019))); s = mul(cross(up, d), 0.0022)
                m.poly('sway', [p, add(q, s), sub(q, s)], (0.10, 0.09, 0.10), w=0.2, ns=[up] * 3)
    for i in range(4 if hi else 2):   # buds, nodding on their stalks
        a = 1 + i * 2.2; top = add(flat(a, 0.13 + 0.03 * i), (0, 0.33 + 0.04 * i, 0)); stalk(m, (top[0] * 0.35, -0.02, top[2] * 0.35), top, hairy, 0.2, hi)
        e = flat(a, 0.018); b, t = add(top, (0, 0.008, 0)), add(top, add(e, (0, -0.038, 0))); s = flat(a + 1.57, 0.012)
        for sd in ((s, mul(s, -1), flat(a, 0.012), flat(a, -0.012)) if hi else (s, mul(s, -1))): m.poly('sway', [b, add(mix(b, t, 0.5), sd), t], shade(hairy, 1.05), w=0.2, ns=[norm(sd)] * 3)
    herbs(m, rng, 5 if hi else 3, 0.12, 0.28)
    return m


def flowers(level):
    """Wild flowers by the road: five-petalled, on branching stems."""
    rng = random.Random('bikar-flowers-2'); m = Model(); hi = level == '.hi'
    for i, top in enumerate(spots(rng, 9 if hi else 6, 0.20, 0.48, 0.83)):
        up = tilted(rng, 0.45); root = (top[0] * 0.3, -0.02, top[2] * 0.3)
        stalk(m, root, top, STEM, 0.12, hi)
        petals(m, top, up, 5, 0.006, rng.uniform(0.050, 0.062), 0.060, 0.020, 0.12, rng, hi, (0.72, 1.0), notch=True)
        button(m, add(top, mul(up, 0.004)), up, 0.012 if hi else 0.014, 0.009, (0.82, 0.74, 0.30), 0.12, 7 if hi else 4, 2 if hi else 1)
        for k in range(2 if hi else 1):
            t = 0.45 + 0.2 * k; leaf(m, mix(root, top, t), i * 2.4 + k * 2.9, 0.10, 0.045, 0.018 if hi else 0.028, STEM, 0.12, hi)
    herbs(m, rng, 5 if hi else 3, 0.10, 0.40)
    return m


def flower_spikes(level):
    """Spikes of small flowers, opening from the foot up: whorls of florets round each stem, closing to buds at the top."""
    rng = random.Random('bikar-spikes-2'); m = Model(); hi = level == '.hi'
    for i, top in enumerate(spots(rng, 6 if hi else 3, 0.16, 0.66, 0.93)):
        root = (top[0] * 0.35, -0.02, top[2] * 0.35); foot = mix(root, top, 0.50)
        stalk(m, root, mix(root, top, 0.97), STEM, 0.15, hi, 0.006)
        d = norm(sub(top, foot)); u, v = frame(d); whorls = 9 if hi else 13; L = length(sub(top, foot))
        for j in range(whorls):
            f = j / whorls; r = (0.043 if hi else 0.040) * (1 - 0.70 * f) * (0.85 if j == 0 else 1); c = mix(foot, top, f); h = L / whorls
            n = 6 if hi else 1
            for k in range(n):
                a = j * (0.9 if hi else 2.4) + (k + rng.uniform(-0.1, 0.1)) * 2 * math.pi / n
                o = add(mul(u, math.cos(a)), mul(v, math.sin(a))); s = cross(d, o); tone = rng.uniform(0.86, 1.02) * (1 - 0.12 * f)
                if hi:
                    q = add(c, add(mul(o, r), mul(d, h * 0.35))); hw = r * 0.55
                    m.poly('paint', [c, add(add(c, mul(o, r * 0.55)), add(mul(s, hw * 0.7), mul(d, h * 0.45))), q, add(add(c, mul(o, r * 0.55)), add(mul(s, -hw * 0.7), mul(d, h * 0.45)))],
                           [shade(WHITE, 0.62 * tone), shade(WHITE, 0.92 * tone), shade(WHITE, tone), shade(WHITE, 0.92 * tone)], w=0.15, ns=[o] * 4)
                    m.poly('paint', [add(c, mul(d, -h * 0.1)), add(add(c, mul(o, r * 0.8)), add(mul(s, hw * 0.6), mul(d, -h * 0.12))), add(add(c, mul(o, r * 0.8)), add(mul(s, -hw * 0.6), mul(d, -h * 0.12)))],
                           [shade(WHITE, 0.55 * tone), shade(WHITE, 0.85 * tone), shade(WHITE, 0.85 * tone)], w=0.15, ns=[o] * 3)
                else:
                    # Florets up the stem in a spiral, each a cupped, pointed petal wrapping a third of the way round it.
                    g = r * rng.uniform(1.0, 1.2); side = lambda sg: add(add(c, mul(d, h * rng.uniform(0.7, 1.0))), mul(add(mul(o, 0.42), mul(s, sg)), g * 0.95))
                    m.poly('paint', [sub(c, mul(d, h * 0.45)), side(1), add(add(c, mul(o, g * 1.15)), mul(d, h * rng.uniform(1.3, 1.8))), side(-1)],
                           [shade(WHITE, 0.50 * tone), shade(WHITE, 0.82 * tone), shade(WHITE, 1.04 * tone), shade(WHITE, 0.82 * tone)], w=0.15,
                           ns=[o, norm(add(o, mul(s, 0.8))), norm(add(o, mul(d, 0.5))), norm(add(o, mul(s, -0.8)))], out=o)
    herbs(m, rng, 4 if hi else 2, 0.08, 0.40)
    return m


def umbels(level):
    """Cow parsley: each stem opens into rays, each ray into a small flat cluster of flowers."""
    rng = random.Random('bikar-umbels-2'); m = Model(); hi = level == '.hi'
    for i, top in enumerate(spots(rng, 5 if hi else 3, 0.15, 0.80, 1.08)):
        up = tilted(rng, 0.2); u, v = frame(up); root = (top[0] * 0.3, -0.02, top[2] * 0.3); hub = add(top, mul(up, -0.06))
        stalk(m, root, hub, STEM, 0.3, hi, 0.006)
        n = 11 if hi else 7; R = rng.uniform(0.085, 0.105)
        if not hi:
            # Tufts of flowers strewn over a dome, small and overlapping, daylight between them at its broken rim.
            for q in range(20):
                f = math.sqrt((q + 0.35) / 20); t = q * 2.4 + rng.uniform(-0.2, 0.2); z = rng.uniform(0.78, 1.03); e = R * rng.uniform(0.23, 0.31); b = rng.uniform(0, 6.28)
                o = add(mul(u, math.cos(t)), mul(v, math.sin(t))); c = add(top, add(mul(o, R * 1.08 * f), mul(up, 0.036 * (1 - f * f) + rng.uniform(-0.004, 0.004))))
                nn = norm(add(up, add(mul(o, 0.55 * f), mul(ball(rng, -1), 0.22)))); x, y = frame(nn)
                m.poly('paint', [add(c, add(mul(x, math.cos(b + g) * e), mul(y, math.sin(b + g) * e))) for g in (0, 2.0944, 4.18879)], [shade(WHITE, z), shade(WHITE, z * 0.86), shade(WHITE, z * 0.95)], w=0.3, ns=[nn] * 3, out=up)
        for k in range(n if hi else 0):
            f = 0 if k == 0 else (1 if not hi or k % 2 else 0.58); a = k * 2 * math.pi / (n - 1)
            o = add(mul(u, math.cos(a)), mul(v, math.sin(a))); c = add(top, add(mul(o, R * f), mul(up, 0.042 * (1 - f * f) + rng.uniform(-0.004, 0.004))))
            if hi:
                s = mul(cross(up, o), 0.0014); m.poly('sway', [add(hub, s), sub(hub, s), c], shade(STEM, 1.1), w=0.3, ns=[up] * 3)
                for q in range(7):
                    b = q * 2.4; e = 0.031 * math.sqrt((q + 0.2) / 7); p = add(c, add(add(mul(u, math.cos(b) * e), mul(v, math.sin(b) * e)), mul(up, 0.006 - 0.006 * q / 7)))
                    z = [add(p, add(mul(u, math.cos(b + t) * 0.0095), mul(v, math.sin(b + t) * 0.0095))) for t in (0, 1.57, 3.14, 4.71)]
                    m.poly('paint', z, shade(WHITE, rng.uniform(0.86, 1.02)), w=0.3, ns=[up] * 4, out=up)
        if not hi:   # its rays
            for q in (add(mul(u, 0.5), mul(v, 0.87)), mul(u, -1), add(mul(u, 0.5), mul(v, -0.87))):
                g = 0.9; m.poly('sway', [add(hub, mul(up, 0.004)), sub(hub, mul(up, 0.004)), add(top, mul(q, R * g))], shade(STEM, 1.05), w=0.3, ns=[(0, 0.5, 1)] * 3)
    if not hi:   # leaves up the stems, each from a sheath
        for i, (t, a) in enumerate(((0.28, 0.6), (0.42, 3.4), (0.36, 5.2))):
            p = add(flat(i * 2.4, 0.03), (0, 1.0 * t, 0))
            for sp in (-0.42, 0.42): leaf(m, p, a + sp, 0.17, 0.07, 0.045, shade(STEM, 1.12), 0.2)
    herbs(m, rng, 5 if hi else 3, 0.10, 0.46, 0.27)
    return m


def stump(level):
    """A sawn stump, its bark running down into the roots; the cut face with its rings, a crack, and moss on one side."""
    rng = random.Random('bikar-stump-5'); m = Model(); hi = level == '.hi'; s = 30 if hi else 12
    roots = [(0.35, 1.0, 0.95), (1.55, 0.85, 0.9), (2.75, 1.0, 1.0), (4.0, 0.80, 0.9), (5.15, 0.95, 1.0)]
    if not hi: roots = [(round(a / (2 * math.pi / s)) * 2 * math.pi / s, r, w) for a, r, w in roots]
    bark, moss = (0.42, 0.335, 0.25), (0.30, 0.40, 0.17)
    ys = [-0.06, 0.0, 0.05, 0.12, 0.22, 0.35, 0.5] if hi else [-0.06, 0.07, 0.24, 0.5]
    def radius(y, a):
        t = max(0, 1 - max(y, 0) / 0.30)
        flare = 0
        for ra, rr, _ in roots:
            d = abs((a - ra + math.pi) % (2 * math.pi) - math.pi)
            flare = max(flare, rr * math.exp(-(d / (0.30 if hi else 0.36)) ** 2))
        return 0.31 + 0.03 * t + 0.035 * math.sin(3 * a + 1) * 0.5 + (0.42 * t ** 2.1 + 0.04) * flare + (0.007 * math.sin(a * 17) if hi else 0)
    P = [[(math.cos(2 * math.pi * k / s) * radius(y, 2 * math.pi * k / s), y - (0.02 if i == 0 else 0), math.sin(2 * math.pi * k / s) * radius(y, 2 * math.pi * k / s)) for k in range(s)] for i, y in enumerate(ys)]
    jag = [rng.uniform(-0.012, 0.012) for _ in range(s)]
    P[-1] = [(p[0], p[1] + jag[k], p[2]) for k, p in enumerate(P[-1])]
    N = [[(0, 0, 0)] * s for _ in ys]
    for i in range(len(ys)):
        for k in range(s):
            du = sub(P[i][(k + 1) % s], P[i][k - 1]); dv = sub(P[min(i + 1, len(ys) - 1)][k], P[max(i - 1, 0)][k])
            n = norm(cross(dv, du)); N[i][k] = n if n[0] * P[i][k][0] + n[2] * P[i][k][2] > 0 else mul(n, -1)
    def col(i, k):
        a = 2 * math.pi * k / s; y = ys[i]
        c = shade(bark, (0.55 + 0.45 * smooth(-0.05, 0.25, y)) * (0.92 + 0.14 * math.sin(a * 5 + 1) ** 2))
        return mix(c, shade(moss, 0.85 + 0.2 * smooth(0, 0.3, y)), 0.75 * smooth(0.35, 0.9, math.cos(a - 3.6)) * smooth(0.5, 0.1, y))
    for i in range(len(ys) - 1):
        for k in range(s):
            j = (k + 1) % s
            m.poly('sway', [P[i][k], P[i][j], P[i + 1][j], P[i + 1][k]], [col(i, k), col(i, j), col(i + 1, j), col(i + 1, k)], ns=[N[i][k], N[i][j], N[i + 1][j], N[i + 1][k]], out=add(N[i][k], N[i][j]))
    # The cut: the bark's rim, sapwood, rings, heart.
    wood = (0.72, 0.59, 0.41); top = P[-1]; c = (0.03, 0.497, -0.02)
    rings = [(1.0, shade(bark, 0.65)), (0.90, shade(wood, 1.02))] + ([(0.80, shade(wood, 0.88)), (0.78, shade(wood, 1.04)), (0.64, shade(wood, 0.84)), (0.62, shade(wood, 0.98)), (0.46, shade(wood, 0.78)), (0.44, shade(wood, 0.92)), (0.25, shade(wood, 0.70))] if hi else []) + [(0, shade(wood, 0.62))]
    crack = 7 if hi else -1
    for (f0, c0), (f1, c1) in zip(rings, rings[1:]):
        for k in range(s):
            q = lambda f, kk: add(mix(c, top[kk % s], f), (0, 0.004 * math.sin(kk * 1.3) * f if hi else 0, 0))
            dk = 0.45 if k in (crack, crack + 13) and f1 < 0.85 else 1; wv = 0.94 + 0.08 * math.sin(k * 0.9)
            m.poly('sway-cut', [q(f0, k), q(f0, k + 1), q(f1, k + 1), q(f1, k)] if f1 else [q(f0, k), q(f0, k + 1), c], [shade(c0, dk * wv)] * 2 + [shade(c1, dk * wv)] * (2 if f1 else 1), ns=[(0, 1, 0)] * (4 if f1 else 3), out=(0, 1, 0))
    if hi:   # the splinters left along the hinge where it fell
        for i in range(9):
            a = 2.2 + i * 0.045; p = add(flat(a, 0.24 - 0.004 * abs(i - 4) ** 2), (0, 0.49, 0)); d = flat(a + 1.57, 0.008)
            m.poly('sway-cut', [add(p, d), sub(p, d), add(p, (rng.uniform(-0.01, 0.01), rng.uniform(0.01, 0.03), 0))], shade(wood, rng.uniform(0.8, 1.1)), ns=[(0, 1, 0)] * 3)
    return m


def fallen_trunk(level):
    """A fallen tree, 8 m of it: its root plate torn up at one end (−z), snapped at the other, sunk a little in the ground;
    moss along its top, bracket fungus down one side, the stubs of its boughs."""
    rng = random.Random('bikar-fallen-2'); m = Model(); hi = level == '.hi'; s = 20 if hi else 10
    bark, moss, wood = (0.43, 0.335, 0.255), (0.33, 0.45, 0.20), (0.66, 0.50, 0.33)
    zs = [-4.0, -3.7, -3.2, -2.4, -1.5, -0.6, 0.4, 1.4, 2.4, 3.2, 3.7] if hi else [-4.0, -3.4, -1.6, 0.6, 2.6, 3.7]
    def r(z): return 0.36 + 0.10 * smooth(-1.0, -4.0, z) + 0.07 * smooth(-3.0, -4.0, z) - 0.055 * smooth(0, 4, z)
    def centre(z): return (0.10 * math.sin(z * 0.55), r(z) * 0.80 + 0.02 * math.sin(z * 1.1), z)
    def lob(z, a): return 1 + 0.045 * math.sin(2 * a + 0.5 + z * 0.15) + 0.03 * math.sin(3 * a + 2 - z * 0.3) + (0.016 * math.sin(a * 9 + z) if hi else 0)
    def pt(z, a, k=1.0, o=0.0): 
        c = centre(z); q = r(z) * lob(z, a) * k + o
        return (c[0] + math.cos(a) * q, c[1] + math.sin(a) * q, z)
    A = [2 * math.pi * (k + 0.5) / s for k in range(s + 1)]
    def col(z, a):
        up = math.sin(a); return shade(bark, (0.62 + 0.38 * smooth(-0.9, 0.5, up)) * (0.93 + 0.12 * math.sin(a * 4 + z * 0.8) ** 2))
    for z0, z1 in zip(zs, zs[1:]):
        for a, b in zip(A, A[1:]):
            ps = [pt(z0, a), pt(z0, b), pt(z1, b), pt(z1, a)]; n = (math.cos((a + b) / 2), math.sin((a + b) / 2), 0)
            if n[1] < -0.93 and not hi: continue
            m.poly('bark', ps, [col(z0, a), col(z0, b), col(z1, b), col(z1, a)], out=n)
    # The snapped end: long splinters round a hollow of raw wood.
    z0 = zs[-1]; heart = add(centre(z0), (0.02, -0.03, -0.12))
    for a, b in zip(A, A[1:]):
        L = rng.uniform(0.05, 0.30); tip = pt(z0, (a + b) / 2, 0.86); tip = (tip[0], tip[1], z0 + L)
        n = (math.cos(a), math.sin(a), 0.1)
        m.poly('bark', [pt(z0, a), pt(z0, b), tip], [col(z0, a), col(z0, b), shade(bark, 0.9)], out=n)
        w1, w2 = shade(wood, rng.uniform(0.85, 1.1)), shade(wood, 0.55)
        m.poly('plain', [pt(z0, a, 0.97), tip, heart], [w1, shade(w1, 1.1), w2], out=(0, 0, 1)); m.poly('plain', [tip, pt(z0, b, 0.97), heart], [shade(w1, 1.1), w1, w2], out=(0, 0, 1))
    # The root plate: a ragged disc of roots and packed earth, broken roots reaching out of it.
    c = centre(-4.0); soil = (0.30, 0.235, 0.17); n = 18 if hi else 9
    rim = [(c[0] + math.cos(2 * math.pi * k / n) * q, c[1] + math.sin(2 * math.pi * k / n) * q * 0.95, -4.28 + rng.uniform(-0.09, 0.07)) for k in range(n) for q in [rng.uniform(0.56, 0.72)]]
    back = (c[0], c[1], -4.52)
    for k in range(n):
        j = (k + 1) % n; t = 2 * math.pi * k / n; q0, q1 = pt(-3.93, t, 0.96), pt(-3.93, 2 * math.pi * (k + 1) / n, 0.96)
        if min(rim[k][1], rim[j][1]) > -0.35:
            m.poly('bark', [q0, q1, rim[j], rim[k]], [shade(bark, 0.7)] * 2 + [shade(soil, 0.95)] * 2, out=(math.cos(t), math.sin(t), 0.4))
            m.poly('soil', [rim[k], rim[j], back], [shade(soil, rng.uniform(0.85, 1.1))] * 2 + [shade(soil, 0.7)], out=(0, 0, -1))
    for k in range(13 if hi else 6):
        a = (0.25 + k * 2 * math.pi / (13 if hi else 6)); up = math.sin(a)
        if up < -0.55: a = math.pi + 0.3 if math.cos(a) < 0 else -0.3; up = math.sin(a)
        d = (math.cos(a), up, -rng.uniform(0.3, 0.9)); L = rng.uniform(0.45, 0.85) * (1 if k % 2 == 0 else 0.7)
        p0 = (c[0] + math.cos(a) * 0.38, c[1] + up * 0.36, -4.18); p1 = add(p0, mul(norm(d), L * 0.55)); p2 = add(p1, mul(norm(add(d, (rng.uniform(-0.5, 0.5), rng.uniform(-0.7, 0.1), -0.7))), L * 0.7))
        tube(m, 'bark', [p0, p1, p2], [0.085, 0.05, 0.012], 7 if hi else 4, lambda i, kk: shade(bark, 0.72 + 0.12 * i))
    # The stubs of two boughs.
    for z, a in ((-0.9, 2.35), (1.9, 0.95)) + (((0.6, 2.8),) if hi else ()):
        o = (math.cos(a), math.sin(a), 0.35); p = pt(z, a, 0.85); q = add(p, mul(norm(o), 0.42 if z < 0 else 0.30))
        tube(m, 'bark', [p, q], [0.085, 0.06], 9 if hi else 5, lambda i, kk: shade(bark, 0.85 + 0.1 * (kk % 2)), caps=(False, True), cap_mat='plain', cap_col=shade(wood, 0.85), dome=0.035)
    # Moss: a ragged mat over its top, thinning out down its sides.
    mz = [-3.3 + 0.42 * i for i in range(15)] if hi else [-3.2, -1.9, -0.5, 0.9, 2.3]
    ma = [i for i, a in enumerate(A) if 0.62 < a < 2.55]
    for i in range(len(mz) - 1):
        for j in ma[:-1]:
            edge = (i in (0, len(mz) - 2)) + (j in (ma[0], ma[-2]))
            def q(ii, jj):
                rimmed = jj in (ma[0], ma[-1]) or ii in (0, len(mz) - 1)
                wob = 0.12 * math.sin(ii * 2.1 + jj * 1.7) if rimmed else 0
                return pt(mz[ii] + (wob * 1.5 if ii in (0, len(mz) - 1) else 0), A[jj] + (wob if jj in (ma[0], ma[-1]) else 0), 1, 0.004 if rimmed else 0.034 + 0.010 * math.sin(ii * 3 + jj * 2))
            cc = lambda ii, jj: shade(moss, (0.78 if jj in (ma[0], ma[-1]) else 1.0) * (0.92 + 0.12 * math.sin(ii * 1.9 + jj * 2.6)))
            m.poly('moss', [q(i, j), q(i, j + 1), q(i + 1, j + 1), q(i + 1, j)], [cc(i, j), cc(i, j + 1), cc(i + 1, j + 1), cc(i + 1, j)], out=(0, 1, 0))
    # Bracket fungus, in tiers down the side to +x.
    for z, a, w in ((-2.35, 0.30, 0.19), (-2.12, -0.05, 0.15), (0.25, 0.28, 0.18), (0.45, 0.0, 0.13), (2.9, 0.2, 0.15)) + (((-2.6, -0.1, 0.11), (0.05, 0.55, 0.11), (3.1, 0.42, 0.10)) if hi else ()):
        b = pt(z, a, 0.95); k = 9 if hi else 4; arc = [(-1 + 2 * i / k) * math.pi / 2 for i in range(k + 1)]
        def e(t, f, y): return (b[0] + math.cos(t) * w * 0.95 * f, b[1] + y, b[2] + math.sin(t) * w * f)
        zone = [(1.0, (0.90, 0.82, 0.62), 0.0), (0.80, (0.74, 0.52, 0.28), 0.022), (0, (0.48, 0.33, 0.20), 0.050)] if hi else [(1.0, (0.86, 0.72, 0.48), 0.0), (0, (0.52, 0.36, 0.21), 0.045)]
        for (f0, c0, y0), (f1, c1, y1) in zip(zone, zone[1:]):
            for i in range(k): m.poly('plain', [e(arc[i], f0, y0), e(arc[i + 1], f0, y0), e(arc[i + 1], f1, y1), e(arc[i], f1, y1)] if f1 else [e(arc[i], f0, y0), e(arc[i + 1], f0, y0), e(0, 0, y1)], [c0, c0] + [c1] * (2 if f1 else 1), out=(0.2, 1, 0))
        m.poly('plain', [e(t, 0.99, -0.004) for t in arc] + [e(0, 0, -0.055)], [(0.70, 0.62, 0.48)] * (k + 1) + [(0.40, 0.33, 0.25)], out=(0.3, -1, 0))
    return m


def tumbleweed(level):
    """A dried bush broken off at its root and rolled round by the wind until it's a ball: a tangle of thin curling twigs,
    loose ends out. Curved patches of a picture of twigs (tumbleweed.png, cut out: Tools/textures/make_tumbleweed.py) cross
    one another round the ball and through it, and modelled twigs break its outline, coloured from the strip of plain wood
    down the picture's edges. White in `paint` (its straw is the tint), dark within. Its middle is 0.45 m up and its reach
    0.45, the ball life.json rolls."""
    rng = random.Random('bikar-tumbleweed-8'); m = Model(); hi = level == '.hi'; C = (0, 0.45, 0)
    def col(p, k=1.0):
        g = k * (0.42 + 0.60 * smooth(0.12, 0.42, length(sub(p, C)))) * (0.80 + 0.20 * smooth(0.0, 0.6, p[1])); return (g, g * 0.985, g * 0.95)
    def patch(e, half, cells, dome, lean, k, wave=0.0, top=0.42):
        """A square of the picture `2 * half` across, facing `e`, bent over the ball: `dome(x, y)` its height out along `e`
        at x, y (-1…1), one side `lean`ing out and the other in. Any of the picture's eight ways up."""
        t1 = norm(cross(e, ball(rng, -1))); t2 = cross(e, t1); flip, turn = rng.random() < 0.5, rng.randrange(4)
        def at(i, j):
            x, y = 2 * i / cells - 1, 2 * j / cells - 1; h = dome(x, y) + lean * x + wave * math.sin(2.2 * y + 1.5 * x)
            p = add(C, add(mul(e, h), add(mul(t1, x * half), mul(t2, y * half)))); o = sub(p, C)
            if length(o) > top: p = add(C, mul(norm(o), top))
            u, v = (-x if flip else x), y
            for _ in range(turn): u, v = -v, u
            return p, (0.5 + 0.455 * u, 0.5 + 0.455 * v)
        for i in range(cells):
            for j in range(cells):
                q = [at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)]
                for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])) if (i < cells / 2) == (j < cells / 2) else ((q[0], q[1], q[3]), (q[1], q[2], q[3])):
                    m.poly('paint', [p for p, _ in tri], [col(p, k) for p, _ in tri], uvs=[t for _, t in tri], out=e)
    def ribbon(ps, ws, k):
        for i in range(len(ps) - 1):
            d = norm(sub(ps[i + 1], ps[i])); s = norm(cross(d, norm(add(sub(ps[i], C), (0.01, 0.02, 0.03)))))
            a, b, u, v = ps[i], ps[i + 1], mul(s, ws[i]), mul(s, ws[i + 1]); y0, y1 = i * 0.2, (i + 1) * 0.2
            q, t = ([sub(a, u), add(a, u), add(b, v), sub(b, v)], [(-0.012, y0), (0.012, y0), (0.012, y1), (-0.012, y1)]) if ws[i + 1] > 0 else ([sub(a, u), add(a, u), b], [(-0.012, y0), (0.012, y0), (0, y1)])
            m.poly('paint', q, [col(p, k) for p in q], uvs=t, out=sub(a, C))
    # The outside: patches round the ball, each leaning so that one side comes out over its neighbour's.
    shells, cells = (12, 6) if hi else (8, 3)
    for i in range(shells):
        y = 1 - 2 * (i + 0.5) / shells; a = i * 2.39996 + 0.4; e = (math.cos(a) * math.sqrt(1 - y * y), y, math.sin(a) * math.sqrt(1 - y * y))
        half, r = rng.uniform(0.29, 0.34), rng.uniform(0.35, 0.41)
        patch(e, half, cells, lambda x, y: math.sqrt(max(0.0, r * r - half * half * (x * x + y * y) * 0.92)), rng.choice((-1, 1)) * rng.uniform(0.04, 0.10), rng.uniform(0.92, 1.08), 0.02, rng.uniform(0.39, 0.43))
    # Through the middle, so there's always more twig behind a gap.
    for i in range(7 if hi else 5):
        y = 1 - 2 * (i + 0.5) / (7 if hi else 5); a = i * 2.39996 + 1.7; e = (math.cos(a) * math.sqrt(1 - y * y), y, math.sin(a) * math.sqrt(1 - y * y))
        patch(e, 0.33, 5 if hi else 2, lambda x, y: 0.10 - 0.11 * (x * x + y * y), 0.0, 1.0, 0.05)
    n, seg = (60, 7) if hi else (18, 3)
    for i in range(n):
        # A twig: up out of the tangle, running round just over it and off at a loose end.
        y = 1 - 2 * (i + 0.5) / n; a = i * 2.39996; e = (math.cos(a) * math.sqrt(1 - y * y), y, math.sin(a) * math.sqrt(1 - y * y))
        t1 = norm(cross(e, ball(rng, -1))); t2 = cross(e, t1); r0, r1 = rng.uniform(0.30, 0.37), rng.uniform(0.41, 0.45); turn, curl = rng.uniform(0.7, 1.5), rng.uniform(-0.5, 0.5)
        ps = []
        for k in range(seg + 1):
            t = k / seg; g = turn * (t - 0.35); d = add(add(mul(e, math.cos(g)), mul(t1, math.sin(g))), mul(t2, curl * math.sin(t * 3.0) + rng.uniform(-0.05, 0.05)))
            ps.append(add(C, mul(norm(d), r0 + (r1 - r0) * smooth(0, 0.7, t))))
        w = 0.0021 if hi else 0.0024; tone = rng.uniform(0.82, 1.05)
        ribbon(ps, [w * (1 - 0.6 * k / seg) for k in range(seg)] + [0], tone)
        for k in range(4 if hi else 1):   # side twigs
            j = rng.randrange(1, seg); p = ps[j]; d = norm(add(sub(ps[j + 1], p), mul(ball(rng, -1), 0.09))); q = add(p, mul(d, rng.uniform(0.07, 0.14))); o = sub(q, C)
            if length(o) > 0.45: q = add(C, mul(norm(o), 0.45))
            mid = add(mix(p, q, 0.5), mul(ball(rng, -1), 0.015))
            if hi: ribbon([p, mid, q], [0.0016, 0.0013, 0], tone)
            else: ribbon([p, q], [0.0019, 0], tone)
    return m


def spray(m, c, a, half, q, col, w, tip, dark=0.8):
    """A leafy card lying over the ground about `c`, turned `a`, its outer edge tipped up by `tip` radians. Lit as the ground is."""
    u = flat(a + math.pi / 2, half); v = add(flat(a, half * math.cos(tip)), (0, half * math.sin(tip), 0)); n = norm(add((0, 1, 0), flat(a, 0.25)))
    ps = [add(sub(c, u), v), add(add(c, u), v), sub(add(c, u), v), sub(sub(c, u), v)]
    m.poly('leaves', ps, [col, col, shade(col, dark), shade(col, dark)], uvs=[uv(q, 0, 0), uv(q, 1, 0), uv(q, 1, 1), uv(q, 0, 1)], w=w, ns=[n] * 4)


def ivy(level):
    """Ivy over a bank: overlapping sprays of small dark leaves a hand off the soil, ragged round the edge."""
    rng = random.Random('bikar-ivy-mat'); m = Model(); n = 16 if level == '.hi' else 9
    for i in range(n):
        r = 0.78 * math.sqrt((i + 0.2) / n); a = i * 2.4
        spray(m, add(flat(a, r), (0, rng.uniform(0.10, 0.20) * (1.3 - r), 0)), a + rng.uniform(-0.6, 0.6), rng.uniform(0.34, 0.46), BUSH if i % 3 else DENSE,
              shade(mix((0.150, 0.275, 0.115), (0.265, 0.420, 0.165), rng.random()), rng.uniform(0.92, 1.08)), 0.06, rng.uniform(0.15, 0.5), 0.62)
    return m


def bramble(level):
    """A tangle of bramble: a low mound of leaves over arching canes, some of them out past it."""
    rng = random.Random('bikar-bramble'); m = Model(); hi = level == '.hi'; heart = (0, 0.05, 0)
    for k, (n, r, y, s) in enumerate(((9, 0.62, 0.22, 0.30), (7, 0.44, 0.44, 0.29), (4, 0.18, 0.60, 0.26)) if hi else ((6, 0.58, 0.22, 0.36), (4, 0.34, 0.46, 0.33), (1, 0.05, 0.60, 0.28))):
        for i in range(n):
            a = i * 2 * math.pi / n + k * 0.7 + rng.uniform(-0.25, 0.25); g = 1 + 0.22 * math.sin(2 * a + 0.8); c = add(flat(a, r * g), (0, y * rng.uniform(0.85, 1.12), 0))
            o = norm(add(flat(a), (0, 0.35 + 0.5 * k, 0))); u = flat(a + math.pi / 2, s); v = mul(norm(cross(o, u)), s)
            if v[1] < 0: v = mul(v, -1)
            card(m, c, u, v, BUSH, shade(mix((0.225, 0.375, 0.150), (0.355, 0.485, 0.205), rng.random()), rng.uniform(0.9, 1.08)), 0.18, heart, 0.5)
    for i in range(6 if hi else 3):
        a = i * 2.1 + 0.4; p = flat(a, 0.3); q = add(flat(a + 0.15, 0.85), (0, 0.62, 0)); e = add(flat(a + 0.3, 1.18), (0, 0.10, 0)); s = flat(a + math.pi / 2, 0.014); col = (0.36, 0.24, 0.17)
        m.poly('sway', [sub(p, s), add(p, s), add(q, s), sub(q, s)], col, w=[0, 0, 0.2, 0.2], ns=[(0, 1, 0)] * 4); m.poly('sway', [sub(q, s), add(q, s), e], col, w=[0.2, 0.2, 0.1], ns=[(0, 1, 0)] * 3)
    return m


def leaf_drift(level):
    """Last year's leaves blown into a hollow: a low heap of russet and brown, nearly flat."""
    rng = random.Random('bikar-leaf-drift'); m = Model(); n = 12 if level == '.hi' else 7
    for i in range(n):
        r = 0.62 * math.sqrt((i + 0.1) / n); a = i * 2.4
        spray(m, add(flat(a, r), (0, 0.10 * (1 - r), 0)), a + rng.uniform(-1, 1), rng.uniform(0.32, 0.44), OPEN if i % 2 else BUSH,
              shade(mix((0.330, 0.205, 0.110), (0.520, 0.335, 0.160), rng.random()), rng.uniform(0.9, 1.1)), 0.01, rng.uniform(0.05, 0.16), 0.8)
    return m


def roots(level):
    """A tree's roots where a bank has washed from under them: three or four, forking and running down it into the soil."""
    rng = random.Random('bikar-bank-roots'); m = Model(); sides = 5 if level == '.hi' else 3
    for i in range(4):
        a = math.pi / 2 + (i - 1.5) * 0.42; p = (0, 0.02, -0.75); path = [p]
        for k in range(1, 5):
            a += rng.uniform(-0.35, 0.35); p = add(p, flat(a, 0.42)); path.append((p[0], (0.10, 0.09, 0.05, -0.05)[k - 1], p[2]))
        r0 = rng.uniform(0.07, 0.10)
        tube(m, 'sway', path, [r0, r0 * 0.9, r0 * 0.7, r0 * 0.5, 0.02], sides, lambda i, k: shade((0.37, 0.29, 0.21), 0.8 + 0.08 * i), round_=True)
    return m


PLANTS = {
    'ivy-mat': (ivy, 'Ivy on a bank', ('', '.hi')), 'bramble': (bramble, 'Brambles', ('', '.hi')),
    'leaf-drift': (leaf_drift, 'Drift of leaves', ('', '.hi')), 'bank-roots': (roots, 'Roots in a bank', ('', '.hi')),
    'bush': (bush, 'Bush', ('', '.hi', '.far', '.distant')), 'fern': (fern, 'Fern', ('', '.hi', '.far')),
    'fern-clump': (lambda l: fern(l, True), 'Fern clump', ('', '.hi')), 'reeds': (reeds, 'Reeds', ('', '.hi', '.far')),
    'grass-tuft': (lambda l: tuft(l, False), 'Grass tuft', ('', '.hi')), 'grass-tall': (lambda l: tuft(l, True), 'Tall grass', ('', '.hi')),
    'meadow-grass': (lambda l: meadow(l, 'meadow-grass', 0.46, 2), 'Meadow grass', ('', '.hi')),
    'meadow-grass-tall': (lambda l: meadow(l, 'meadow-grass-tall', 0.64, 3), 'Meadow grass (tall)', ('', '.hi')),
    'meadow-grass-dry': (lambda l: meadow(l, 'meadow-grass-dry', 0.46, 3, True), 'Meadow grass (dry)', ('', '.hi')),
    'daisies': (daisies, 'Ox-eye daisies', ('', '.hi')), 'poppies': (poppies, 'Poppies', ('', '.hi')), 'flowers': (flowers, 'Wild flowers', ('', '.hi')),
    'flower-spikes': (flower_spikes, 'Flower spikes', ('', '.hi')), 'umbels': (umbels, 'Umbels (cow parsley)', ('', '.hi')),
    'sage': (sage, 'Desert sage', ('', '.hi')), 'pebbles': (pebbles, 'Pebbles', ('', '.hi')), 'verge-stones': (lambda l: pebbles(l, True), 'Stones on a verge', ('', '.hi')),
    'stump': (stump, 'Tree stump', ('', '.hi')), 'fallen-trunk': (fallen_trunk, 'Fallen trunk', ('', '.hi')), 'tumbleweed': (tumbleweed, 'Tumbleweed', ('', '.hi')),
}


# What the engine will shade round once it draws a model's own normals on plain faces.
ROUND = {'fallen-trunk': ('bark', 'moss', 'plain')}


def main(only=()):
    counts = {}
    for name, (fn, title, levels) in PLANTS.items():
        if only and name not in only: continue
        for level in levels:
            m = fn(level); m.fit(*BOX[name]) if name in BOX else None; m.soften(ROUND.get(name, ())); counts[name + level] = m.write(TREES, name + level, title)
    return counts


if __name__ == '__main__': main()
