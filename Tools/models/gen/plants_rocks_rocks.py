"""Bikar's rocks: `rock`, `boulder`, `snow-rock`, `mars-rock`, `mars-boulder` (each also `.hi`, `.far` and `.distant`),
`sea-rock` and `cairn`.

Each is a broken, weathered mass: two to four convex blocks grown into each other, wide at the foot, with pieces of
every size broken off them, dark in the creases. Their faces are truly flat, so the picture (laid in the world, each
face by the way it faces) meets its seams only on an edge. The detailed versions are the same blocks with every edge
worn and chipped; the far ones the outline of the whole in about twenty triangles. Snow and turf are soft drifts that
follow the rock beneath. Each keeps to a fixed box, as maps place things by their size."""
import sys
from plants_rocks_lib import *

ROCKS = os.path.join(BASE, 'rocks')
BOX = {'rock': ((-1.005, -0.287, -0.942), (1.204, 1.147, 1.156)), 'boulder': ((-2.153, -0.641, -1.959), (2.735, 2.494, 1.663)),
       'snow-rock': ((-0.959, -0.485, -0.894), (0.883, 0.913, 0.859)), 'mars-rock': ((-1.169, -0.465, -1.091), (0.969, 1.228, 1.175)),
       'mars-boulder': ((-2.641, -0.815, -2.011), (2.535, 2.144, 1.881))}
COL = {'rock': (0.50, 0.485, 0.46), 'boulder': (0.56, 0.525, 0.475), 'snow-rock': (0.44, 0.448, 0.475)}
TITLE = {'rock': 'Rock', 'boulder': 'Boulder', 'snow-rock': 'Snow-capped rock', 'mars-rock': 'Mars rock', 'mars-boulder': 'Mars boulder'}
SEED = {'rock': 11, 'boulder': 12, 'snow-rock': 13, 'mars-rock': 14, 'mars-boulder': 15, 'sea-rock': 16}


def shift(planes, by): return [(n, d + dot(n, by)) for n, d in planes]


# The masses of each: (half its size, sides, pieces off it, how far its sides lean, where), the main one first.
MASSES = {
    'rock': [((0.92, 0.74, 0.80), 7, 17, 0.55, (0, 0, 0)), ((0.62, 0.52, 0.56), 6, 7, 0.6, (0.50, -0.20, 0.32)), ((0.46, 0.34, 0.44), 5, 4, 0.7, (-0.50, -0.30, 0.38))],
    'boulder': [((0.98, 0.72, 0.76), 8, 18, 0.5, (0, 0, 0)), ((0.60, 0.50, 0.56), 6, 8, 0.55, (0.54, -0.18, 0.28)), ((0.46, 0.36, 0.42), 5, 5, 0.7, (-0.60, -0.28, 0.36))],
    'snow-rock': [((0.88, 0.74, 0.82), 7, 9, 0.75, (0, 0, 0)), ((0.60, 0.44, 0.52), 5, 3, 0.6, (0.44, -0.24, 0.40))],
    'mars-rock': [((0.95, 0.66, 0.78), 7, 15, 0.55, (0, 0, 0)), ((0.56, 0.50, 0.56), 6, 7, 0.55, (-0.40, -0.10, -0.24)), ((0.48, 0.34, 0.42), 5, 5, 0.7, (0.46, -0.28, 0.40))],
    'mars-boulder': [((1.0, 0.60, 0.74), 8, 17, 0.55, (0, 0, 0)), ((0.58, 0.56, 0.54), 6, 8, 0.45, (-0.36, 0.0, 0.05)), ((0.50, 0.34, 0.40), 5, 5, 0.7, (0.54, -0.24, 0.40))],
    'sea-rock': [((0.86, 0.95, 0.78), 9, 14, 0.24, (0, 0, 0)), ((0.58, 0.62, 0.56), 7, 6, 0.35, (0.40, -0.30, 0.38)), ((0.54, 0.50, 0.56), 6, 5, 0.4, (-0.48, -0.40, -0.28))],
}
# The seeds the search below settles on; take one out to have it looked for again (a minute or so).
FOUND = {'rock': 1122, 'boulder': 1237, 'snow-rock': 1319, 'mars-rock': 1419, 'mars-boulder': 1525, 'sea-rock': 1628}
FLAT = {'snow-rock': 0.26, 'sea-rock': 0.14}


def bodies(name):
    """The masses a rock is made of: the first throw of its seeds whose lesser ones are truly grown into the main one,
    that has no great flat face left, and a level top where something has to lie on it."""
    best = None
    for seed in [FOUND[name]] if name in FOUND else range(SEED[name] * 100, SEED[name] * 100 + 40):
        rng = random.Random(f'bikar-mass-{name}-{seed}')
        sets = [shift(mass(rng, h, n, chips, foot, (0.03, 0.22), FLAT.get(name, 0.5) if not i or name not in FLAT else 0.3, 0.10, 0.34), at) for i, (h, n, chips, foot, at) in enumerate(MASSES[name])]
        main = corners(hull(sets[0])); size = [max(p[i] for p in main) - min(p[i] for p in main) for i in range(3)]; h = MASSES[name][0][0]
        bad = sum(max(0, 0.80 - size[i] / (2 * h[i] * (1 if i != 1 else 0.8))) * 4 for i in range(3))
        for o in sets[1:]:
            cs = corners(hull(o)); foot = [p for p in cs if p[1] < min(q[1] for q in cs) + 0.05]
            bad += max(0, 0.45 - sum(inside(p, sets[0]) for p in cs) / len(cs)) * 4 + (0 if any(inside(p, sets[0]) for p in foot) else 1)
        seen = max(length(newell(f)) / 2 for i, o in enumerate(sets) for n, f in hull(o) if n[1] > -0.9)
        bad += max(0, seen - 0.40) * 2
        if name in FLAT:
            n = [top_of(sets, math.cos(k) * 0.4, math.sin(k) * 0.4) for k in range(6)]
            bad += sum(1 for q in n if not q or q[1] < 0.78) * 0.5
        if best is None or bad < best[0]: best = (bad, sets, seed)
        if bad < 0.02: break
    FOUND[name] = best[2]   # (so each level is the same stone)
    return best[1]


def finer(rng, sets, big):
    """The masses close up: every edge worn, small pieces off the corners, and rubble at the foot."""
    sets = [worn(rng, b, (0.012, 0.034), 14 if i == 0 else 7, sharp=0.45) for i, b in enumerate(sets)]
    sets = [tidy(b, 0.016, 0) for b in sets]
    for k in range(5 if big else 3):
        a = rng.uniform(0, 6.28); r = rng.uniform(0.10, 0.17)
        sets.append(shift(mass(rng, (r, r * 0.8, r * 0.9), 5, 4, 0.5, (0.01, 0.05), slim=0.02), (math.cos(a) * 0.86, -0.36, math.sin(a) * 0.74)))
    return sets


def outline(sets, most=20):
    """All of it as one plain stone of no more than `most` triangles."""
    cs = [p for b in sets for p in corners(hull(b))]
    around = [(n, max(dot(p, n) for p in cs) * 0.97) for n, d in sets[0] if n[1] > -0.9]
    around.sort(key=lambda q: 0)
    k = len(around)
    while True:
        got = fewer([((0, -1, 0), 0.5)] + around, k); faces = [f for f in hull(got) if f[0][1] > -0.95]
        if sum(len(f) - 2 for _, f in faces) <= most: return got
        k -= 1


SNOW, SNOW_SHADE = (0.90, 0.925, 0.96), (0.60, 0.70, 0.86)
# Mars's: a face's sides, what looks down, and the ground's own dust lying on what looks up. (Every version of a rock is
# coloured by this alone, so they match.)
SIDE, UNDER, DUST = (0x78 / 255, 0x5A / 255, 0x5C / 255), (0x50 / 255, 0x3A / 255, 0x42 / 255), (0xC0 / 255, 0x82 / 255, 0x5E / 255)


def surface(sets, c, d):
    """How far out of the masses you come, going from `c` (inside them) the way `d`."""
    spans = []
    for planes in sets:
        lo, hi = 0.0, 1e9
        for n, k in planes:
            v, r = dot(n, d), k - dot(n, c)
            if abs(v) < 1e-9:
                if r < 0: hi = -1
            elif v > 0: hi = min(hi, r / v)
            else: lo = max(lo, r / v)
        if hi > lo: spans.append((lo, hi))
    out = 0.0
    for lo, hi in sorted(spans):
        if lo <= out + 0.02: out = max(out, hi)
    return out


def skin(sets, rings, seed):
    """One closed skin over all the masses, its corners on their surface: `rings` corners round the foot, then round each
    ring above it, and a peak. Of many throws of the corners, the one that follows the rock best and has no level top."""
    foot = min(p[1] for p in corners(hull(sets[0]))); c = (0.0, foot + 0.30, 0.0)
    checks = [norm((math.cos(i * 2.39996) * math.sqrt(1 - y * y), y, math.sin(i * 2.39996) * math.sqrt(1 - y * y))) for i in range(90) for y in [-0.15 + 1.13 * (i + 0.5) / 90]]
    true = [surface(sets, c, d) for d in checks]; best = None
    for throw in range(160):
        rng = random.Random(f'bikar-skin-{seed}-{throw}'); P = []
        for i, n in enumerate(rings):
            a0 = rng.uniform(0, 6.28); row = []
            for k in range(n):
                a = a0 + (k + rng.uniform(-0.28, 0.28)) * 2 * math.pi / n
                if i == 0: o = (0.0, foot, 0.0); d = flat(a); r = surface(sets, add(o, (0, 0.002, 0)), d)
                else:
                    e = (i / len(rings)) * 1.45 - 0.12 + rng.uniform(-0.16, 0.16); o = c; d = norm(add(flat(a, math.cos(e)), (0, math.sin(e), 0))); r = surface(sets, o, d)
                row.append((a % (2 * math.pi), add(o, mul(d, r))))
            P.append([q for _, q in sorted(row)])
        t = flat(rng.uniform(0, 6.28), rng.uniform(0.05, 0.3)); peak = norm((t[0], 1, t[2])); peak = add(c, mul(peak, surface(sets, c, peak)))
        tri = []
        ang = lambda p: math.atan2(p[2], p[0]) % (2 * math.pi)
        for A, B in zip(P, P[1:]):          # a band between two rings, stepping round whichever is behind
            j = min(range(len(B)), key=lambda q: abs((ang(B[q]) - ang(A[0]) + math.pi) % (2 * math.pi) - math.pi)); i0 = i = 0; j0 = j; n, m_ = len(A), len(B)
            while i < n or j - j0 < m_:
                p, q = A[i % n], B[j % m_]
                if j - j0 >= m_ or (i < n and length(sub(A[(i + 1) % n], q)) <= length(sub(B[(j + 1) % m_], p))): tri.append((p, A[(i + 1) % n], q)); i += 1
                else: tri.append((p, B[(j + 1) % m_], q)); j += 1
        tri += [(P[-1][k], P[-1][(k + 1) % len(P[-1])], peak) for k in range(len(P[-1]))]
        faces = []; bad = 0
        for f in tri:
            n = newell(f); n = n if dot(n, sub(middle(f), c)) > 0 else mul(n, -1); area = length(n) / 2; n = norm(n); faces.append((n, list(f)))
            if n[1] > 0.93: bad += area * 0.5                                   # level
            if n[1] < -0.25: bad += area                                        # hanging
            if area < 0.02 or area / max(length(sub(f[i], f[i - 1])) for i in range(3)) ** 2 < 0.09: bad += 0.05   # a sliver
        for d, r in zip(checks, true):
            hit = [dot(sub(f[0], c), n) / dot(d, n) for n, f in faces if abs(dot(d, n)) > 1e-6 and within(c, d, n, f)]
            bad += abs(max(hit, default=0) - r) / len(checks) * 6
        if best is None or bad < best[0]: best = (bad, faces, P[0])
    return best[1] + [((0, -1, 0), best[2])]


def within(c, d, n, f):
    t = dot(sub(f[0], c), n) / dot(d, n)
    if t <= 0: return False
    p = add(c, mul(d, t)); s = [dot(cross(sub(f[i], f[i - 1]), sub(p, f[i - 1])), n) for i in range(3)]
    return all(x >= -1e-7 for x in s) or all(x <= 1e-7 for x in s)


def mars(name, level):
    """A Mars rock: the masses, broken as the others are, closed underneath (they lie about on slopes), violet-grey basalt with
    dust on every ledge. `.far` and `.distant` are one skin laid over them."""
    rng = random.Random(f'bikar-mass-shade-{name}'); m = Model(); sets = bodies(name)
    if level == '.hi': sets = finer(rng, sets, 'boulder' in name)
    drawn = []
    if level in SKIN: drawn = [(n, f, ()) for n, f in skin(sets, SKIN[level], name + level)]
    for i, planes in enumerate(sets if level not in SKIN else ()):
        others = [o for j, o in enumerate(sets) if j != i]
        for n, f in hull(planes):
            if any(all(inside(p, o) for p in f) for o in others): continue
            drawn.append((n, f, others))
    dust = lambda n: smooth(0.42, 0.92, n[1])
    key = lambda p: tuple(round(x, 3) for x in p); at = {}
    for n, f, _ in drawn:
        for p in f: at.setdefault(key(p), []).append(dust(n))
    foot = min(p[1] for _, f, _ in drawn for p in f)
    for n, f, others in drawn:
        k = 1 + rng.uniform(-0.05, 0.05); warm = rng.uniform(-0.015, 0.015)
        def c(p):
            d = 0.7 * dust(n) + 0.3 * sum(at[key(p)]) / len(at[key(p)])       # a little of it blown over the edges
            col = mix(mix(SIDE, UNDER, smooth(0.0, -0.45, n[1])), DUST, d)
            g = k * (0.86 + 0.16 * smooth(foot, foot + 0.55, p[1])) * (0.80 if any(inside(p, o, -0.015) for o in others) else 1)
            return (col[0] * g * (1 + warm), col[1] * g, col[2] * g * (1 - warm))
        m.poly('rock', f, [c(p) for p in f], out=n)
    # The more faces, the more of them in a crease's shade: brought back, so that every version's sides average the same.
    m.fit(*BOX[name]); fs = m.parts[-1][2]['rock']; total, area = 0.0, 0.0
    for f in fs:
        n = newell([c[0] for c in f]); w = length(n)
        if -0.2 < n[1] / w < 0.42: total += w * sum(c[1][0] for c in f) / len(f); area += w
    g = SIDE[0] * 0.98 / (total / area)
    for f in fs: f[:] = [(c[0], tuple(min(x * g, y) for x, y in zip(c[1], DUST)), *c[2:]) for c in f]
    return m


MARS = ('mars-rock', 'mars-boulder')
SKIN = {'.far': (9, 8, 6), '.distant': (6, 4)}   # corners round the foot, and round each ring above it


def draw(name, level):
    if name in MARS: return mars(name, level)
    rng = random.Random(f'bikar-mass-shade-{name}')
    m = Model(); snow = name == 'snow-rock'; col = COL[name]; sets = bodies(name)
    if level == '.far':
        white = lambda n, f: ('plain', lambda p, n: mix(SNOW_SHADE, SNOW, smooth(0.2, 0.9, n[1]))) if snow and n[1] > 0.62 else None
        add_stone(m, 'rock', [q for q in hull(outline(sets)) if q[0][1] > -0.95], col, rng, ground=-0.42, high=0.25, mats=white, dark=0.60)
    else:
        near = sets
        if level == '.hi': sets = finer(rng, sets, 'boulder' in name)
        add_mass(m, 'rock', sets, col, rng, ground=-0.42, high=0.25, cut=-0.5, vary=0.08 if level == '.hi' else 0.11, dark=0.55)
        if snow:
            hi = level == '.hi'
            white = lambda t, n: mix(SNOW, SNOW_SHADE, min(1, 0.85 * t ** 3 + 0.9 * (1 - smooth(0.35, 0.95, n[1]))))
            for (x, z), reach, thick, spokes, rings in (((-0.06, -0.04), 0.90, 0.085, 14, 3), ((0.62, 0.52), 0.42, 0.07, 9, 2)):
                drift(m, 'plain', near, (x, z), reach, thick, spokes * 2 if hi else spokes, rings * 2 if hi else rings, random.Random(5), white, steep=0.70)
    lo, hi = BOX[name]
    m.fit(lo, hi)
    return m


def sea_rock(hi=False):
    """A block of a sea stack (`paint`), ledged and broken, turf lying over its top (`paint-top`). It's
    stretched to 5 to 10 m a side and piled up."""
    rng = random.Random('bikar-sea-rock-9'); m = Model(); near = bodies('sea-rock')
    sets = finer(rng, near, True) if hi else near
    add_mass(m, 'paint', sets, (0.97, 0.96, 0.95), rng, ground=-0.62, high=0.4, dark=0.62, vary=0.09, cut=-0.60)
    drift(m, 'paint-top', near, (-0.02, -0.02), 0.95, 0.05, 24 if hi else 13, 5 if hi else 2, random.Random(3),
          lambda t, n: shade((1, 1, 1), 0.74 + 0.20 * n[1] - 0.14 * t ** 2), steep=0.74, blur=0.08)
    m.fit((-1.007, -0.835, -0.821), (0.777, 0.843, 0.843))
    return m


def cairn(hi=False):
    """A walkers' cairn: flat stones laid in rings, each course resting on the last, smaller to the top."""
    rng = random.Random('bikar-cairn-12'); m = Model()
    y, r, course = -0.10, 0.43, 0
    while r > 0.10:
        n = max(3, round(r * 2 * math.pi / 0.42)) if r > 0.2 else (2 if r > 0.15 else 1)
        h = rng.uniform(0.15, 0.19) if course < 4 else rng.uniform(0.11, 0.14)
        a0 = rng.uniform(0, 6.28)
        for k in range(n):
            a = a0 + (k + rng.uniform(-0.12, 0.12)) * 2 * math.pi / n
            wide = (2 * math.pi * r / n * 0.60) if n > 2 else r * 0.95
            deep = min(0.24, r * 0.72) if n > 2 else r * 0.9
            hh = h * rng.uniform(0.9, 1.15)
            s = stone(rng, 2, (deep, hh / 2, wide), 0.0, depth=(0.25, 0.5), up=-2, jitter=0.2)
            if hi: s = worn(rng, s, (0.006, 0.014), 2, sharp=0.5)
            at = add(flat(a, r - deep * 0.55 if n > 1 else 0), (0, y + hh / 2, 0))
            lean = rng.uniform(-0.05, 0.05)
            faces = []
            for nn, f in hull(s):
                def turn(p): 
                    p = (p[0], p[1] + p[2] * lean, p[2])
                    return (p[0] * math.cos(a) - p[2] * math.sin(a), p[1], p[0] * math.sin(a) + p[2] * math.cos(a))
                g = [add(turn(p), at) for p in f]
                faces.append((norm(turn(nn)), g))
            tone = rng.choice([(0.56, 0.55, 0.52), (0.50, 0.49, 0.46), (0.60, 0.57, 0.51), (0.45, 0.455, 0.45)])
            keep = [q for q in faces if hi or q[0][1] > -0.75]
            if not hi: keep = [q for q in keep if n < 3 or dot(q[0], flat(a)) > -0.75]
            add_stone(m, 'rock', keep, tone, rng, ground=y - 0.03, high=y + hh * 0.7, dark=0.55, cut=-0.09)
        # The heart of the course, seen between the stones.
        if n > 2:
            q = [add(flat(i * math.pi / 3, r - 0.16), (0, y + h * 0.92, 0)) for i in range(6)]
            m.poly('rock', q, (0.25, 0.245, 0.23), out=(0, 1, 0))
        y += h * 0.95; r *= 0.80; course += 1
    m.fit((-0.458, -0.1, -0.548), (0.588, 1.207, 0.524))
    return m


def main(names=()):
    """All of them, or only those named."""
    counts = {}; wanted = lambda n: not names or n in names
    for name in BOX:
        for level in ('', '.hi', '.far', '.distant') if wanted(name) else ():
            counts[name + level] = draw(name, '.far' if level == '.distant' and name not in MARS else level).write(ROCKS, name + level, TITLE[name])
    for level in ('', '.hi'):
        if wanted('sea-rock'): counts['sea-rock' + level] = sea_rock(level == '.hi').write(ROCKS, 'sea-rock' + level, 'Sea rock')
        if wanted('cairn'): counts['cairn' + level] = cairn(level == '.hi').write(ROCKS, 'cairn' + level, 'Cairn')
    return counts


if __name__ == '__main__': main(sys.argv[1:])
