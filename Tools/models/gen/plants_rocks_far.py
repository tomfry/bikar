"""The far versions of the country things, rocks and logs that are placed in numbers: the same outline, box, materials and
average colour as the full model, in a few dozen triangles, closed. (The field bale, bush, fern, reeds and scattered rocks
make their own in their own scripts; the low plants are under 90 triangles and only grow by the road.)"""
from plants_rocks_lib import *
import plants_rocks_country as country, plants_rocks_plants as plants, plants_rocks_rocks as rocks


def linear(x): return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
def coded(x): return x * 12.92 if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055


def match(m, full, key=lambda mat, n: mat):
    """Brings each material's average colour (by area, in light) to the full model's; `key` splits it further."""
    def sums(q):
        out = {}
        for _, _, ms in q.parts:
            for mat, fs in ms.items():
                for f in fs:
                    n = newell([c[0] for c in f]); a = length(n) / 2; k = key(mat, norm(n)); s = out.setdefault(k, [0, 0, 0, 0])
                    for i in range(3): s[i] += a * sum(linear(c[1][i]) for c in f) / len(f)
                    s[3] += a
        return out
    want, have = sums(full), sums(m)
    for _, _, ms in m.parts:
        for mat, fs in ms.items():
            for f in fs:
                k = key(mat, norm(newell([c[0] for c in f])))
                if k not in want: continue
                g = [want[k][i] / want[k][3] / max(have[k][i] / have[k][3], 1e-6) for i in range(3)]
                f[:] = [(c[0], tuple(min(1, coded(linear(c[1][i]) * g[i])) for i in range(3)), *c[2:]) for c in f]
    return m


def round_bale(full):
    m = country.bale(0.70, 0.75, 0.75, 16, 2, False, 'round-bale', 0.04, -1)
    match(m, full, lambda mat, n: abs(n[0]) > 0.8); m.fit(*full.bounds()); m.soften(('straw',)); return m


def vine_post(full):
    m = Model(); wood = (0.50, 0.44, 0.36)
    tube(m, 'timber-post', [(0, 0, 0), (0, 1.7, 0)], [0.036, 0.034], 4, lambda i, k: shade(wood, 0.75 if i == 0 else 1), caps=(False, True), cap_col=(0.63, 0.56, 0.46), turn=math.pi / 4)
    match(m, full); m.fit(*full.bounds()); m.soften(('timber-post',)); return m


def beehive(full):
    m = Model(); wood = (0.40, 0.31, 0.23)
    for x in (-1, 1):
        for z in (-1, 1): tube(m, 'timber-post', [(x * 0.262, 0, z * 0.262), (x * 0.225, 0.29, z * 0.225)], [0.04, 0.04], 3, lambda i, k: shade(wood, 0.6 + 0.35 * i))
    box(m, 'timber-x', (-0.262, 0.225, -0.262), (0.262, 0.312, 0.262), wood, skip=('+y',))
    m.poly('timber-x', [(-0.22, 0.312, -0.262), (0.22, 0.312, -0.262), (0.22, 0.25, -0.345), (-0.22, 0.25, -0.345)], shade(wood, 1.15), out=(0, 1, -0.3))
    box(m, 'paint', (-0.255, 0.312, -0.255), (0.255, 0.95, 0.255), (0.95,) * 3, skip=('-y', '+y'))
    box(m, 'steel', (-0.30, 0.935, -0.30), (0.30, 1.075, 0.30), (0.60, 0.61, 0.61))
    box(m, 'terracotta', (-0.08, 1.075, -0.05), (0.13, 1.133, 0.07), (0.56, 0.30, 0.21), skip=('-y',))
    match(m, full); m.fit(*full.bounds()); return m


def trough(full):
    m = Model(); stone = (0.62, 0.605, 0.575); foot = (0.45, 0.46, 0.38)
    def ring(x, z, y): return [(x, y, z), (-x, y, z), (-x, y, -z), (x, y, -z)]
    R = [(ring(0.68, 2.08, 0.10), foot), (ring(0.69, 2.09, 0.9), stone), (ring(0.55, 1.95, 0.9), stone), (ring(0.52, 1.92, 0.80), shade(foot, 0.7))]
    for i, ((a, ca), (b, cb)) in enumerate(zip(R, R[1:])):
        for k in range(4):
            j = (k + 1) % 4; o = middle([a[k], a[j]]); s = [1, 0, -1][i]
            m.poly('granite', [a[k], a[j], b[j], b[k]], [ca, ca, cb, cb], out=(o[0] * s, 0.05 if s else 1, o[2] * s))
    m.poly('granite', R[0][0], shade(stone, 0.3), out=(0, -1, 0))
    m.poly('water', ring(0.53, 1.93, 0.815), (0.20, 0.29, 0.29), out=(0, 1, 0))
    for z in (-1.35, 1.35): box(m, 'granite', (-0.56, 0, z - 0.22), (0.56, 0.12, z + 0.22), shade(stone, 0.5), skip=('-y', '+y'))
    box(m, 'granite', (-0.175, 0, 2.225), (0.175, 1.87, 2.575), None, skip=('-y', '+y'), col_fn=lambda p: foot if p[1] < 0.5 else stone)
    P = [(-0.2, 1.87, 2.2), (0.2, 1.87, 2.2), (0.2, 1.87, 2.6), (-0.2, 1.87, 2.6)]
    for k in range(4):
        a, b = P[k], P[(k + 1) % 4]; o = middle([a, b]); m.poly('granite', [a, b, (0, 2, 2.4)], stone, out=(o[0], 0.5, o[2] - 2.4))
    m.poly('granite', P, shade(stone, 0.6), out=(0, -1, 0))
    tube(m, 'iron', [(0, 1.70, 2.24), (0, 1.70, 1.50), (0, 1.60, 1.40)], [0.04] * 3, 3, lambda i, k: (0.20, 0.20, 0.21))
    tube(m, 'glow', [(0, 1.61, 1.40), (0, 0.815, 1.355)], [0.021, 0.024], 3, lambda i, k: (0.38, 0.46, 0.49))
    match(m, full); m.fit(*full.bounds()); return m


def washing_line(full):
    m = Model(); top, L = 2.05, 3.55
    def on(t): return (0, top - 0.3 * t * (1 - t), -L * t)
    tube(m, 'plain', [on(0), on(0.5), on(0.99)], [0.007] * 3, 3, lambda i, k: (0.80, 0.80, 0.77))
    for i, (t0, t1, drop) in enumerate(((0.10, 0.26, 0.71), (0.31, 0.50, 0.87), (0.56, 0.69, 0.55), (0.735, 0.915, 1.03))):
        mat = f'paint-cloth-{i + 1}'; q = lambda t, v, x=0.0: add(on(t), (0.10 * v * v + x, -drop * v, 0))
        a, b = (t0 + 0.16 * (t1 - t0), t1 - 0.16 * (t1 - t0)) if i == 1 else (t0, t1)
        for v0, v1 in ((0, 0.5), (0.5, 1)): m.poly(mat, [q(a, v0), q(b, v0), q(b, v1), q(a, v1)], (0.93,) * 3, out=(1, 0, 0))
        if i == 1:   # the shirt's sleeves
            for s, e in ((a, t0 - 0.004), (b, t1 + 0.004)): m.poly(mat, [q(s, 0.68), q(s, 0.96), q(e, 1.0)], (0.9,) * 3, out=(1, 0, 0))
    m.part('stand', (0.0, 0.0, -L))
    box(m, 'timber-post', (-0.047, -0.2, -0.047), (0.047, 2.15, 0.047), None, skip=('-y',), col_fn=lambda p: shade((0.45, 0.38, 0.30), 0.55 if p[1] < 1 else 1))
    return match(m, full)


def wrapped(full, ys, s, mat, tone, lid, drawn_in=1.0):
    """A plain stone wrapped round the full model: at each of the heights `ys`, `s` corners as far out as the model reaches
    that way there; closed on top in `lid` (material, colour)."""
    m = Model(); ps = []
    for _, _, ms in full.parts:
        for fs in ms.values():
            for f in fs:
                c = [q[0] for q in f]
                for i in range(len(c)):   # points along every edge, so a long face counts at every height it crosses
                    ps += [mix(c[i], c[i - 1], t / 6) for t in range(6)]
    def reach(y, a, band):
        d = flat(a); near = [p for p in ps if abs(p[1] - y) < band and dot(norm((p[0], 0, p[2])), d) > math.cos(math.pi / s)]
        return max((dot(p, d) for p in near), default=0) or reach(y, a, band * 1.6)
    P = [[add(flat(a, reach(y, a, 0.07) * drawn_in), (0, y, 0)) for k in range(s) for a in [2 * math.pi * (k + 0.5 * (i % 2)) / s]] for i, y in enumerate(ys)]
    for i in range(len(ys) - 1):
        for k in range(s):
            j = (k + 1) % s; a, b = P[i], P[i + 1]
            for t in (((a[k], a[j], b[k]), (a[j], b[j], b[k])) if i % 2 == 0 else ((a[k], a[j], b[j]), (a[k], b[j], b[k]))):
                c = middle(t); m.poly(mat, list(t), tone(c[1]), out=(c[0], 0.1, c[2]))
    m.poly(lid[0], P[-1], lid[1], out=(0, 1, 0)); return m


def sea_rock(full):
    rng = random.Random('bikar-sea-rock-far')
    m = wrapped(full, [-0.835, 0.0, 0.70], 8, 'paint', lambda y: (rng.uniform(0.80, 1.0) * (0.72 + 0.28 * smooth(-0.8, 0.1, y)),) * 3, ('paint-top', (0.9,) * 3))
    match(m, full); m.fit(*full.bounds()); return m


def cairn(full):
    rng = random.Random('bikar-cairn-far')
    m = wrapped(full, [-0.10, 0.10, 0.40, 0.72, 1.20], 7, 'rock', lambda y: shade(rng.choice([(0.56, 0.55, 0.52), (0.46, 0.45, 0.43), (0.62, 0.59, 0.53), (0.42, 0.425, 0.42)]), rng.uniform(0.75, 1.15)), ('rock', (0.5, 0.49, 0.46)), 0.93)
    match(m, full); m.fit(*full.bounds()); return m


def stump(full):
    m = Model(); s = 10; bark = (0.42, 0.335, 0.25); wood = (0.72, 0.59, 0.41)
    # Its feet reach out between its roots: five of them, a corner each, the hollows between drawn in.
    P = [[(math.cos(a) * q, y, math.sin(a) * q) for k in range(s) for a in [2 * math.pi * k / s + 0.35] for q in [r1 if k % 2 == 0 else r0]] for y, r1, r0 in ((-0.06, 0.74, 0.40), (0.16, 0.42, 0.35), (0.5, 0.33, 0.31))]
    for i in range(2):
        for k in range(s):
            j = (k + 1) % s; ps = [P[i][k], P[i][j], P[i + 1][j], P[i + 1][k]]; c = middle(ps)
            m.poly('sway', ps, [shade(bark, (0.7, 0.95, 1.05)[t]) for t in (i, i, i + 1, i + 1)], ns=[norm((p[0], 0.25 if i == 0 else 0.0, p[2])) for p in ps], out=(c[0], 0.1, c[2]))
    m.poly('sway-cut', P[-1], wood, ns=[(0, 1, 0)] * s, out=(0, 1, 0))
    match(m, full); m.fit(*full.bounds()); return m


def fallen_trunk(full):
    m = Model(); s = 7; bark, moss, wood, soil = (0.43, 0.335, 0.255), (0.33, 0.45, 0.20), (0.66, 0.50, 0.33), (0.30, 0.235, 0.17)
    rows = [(-4.15, 0.53), (-3.2, 0.44), (0.0, 0.37), (3.75, 0.31)]
    def pt(z, r, k): a = 2 * math.pi * (k + 0.5) / s - math.pi / 2; return (0.10 * math.sin(z * 0.55) + math.cos(a) * r, r * 0.80 + math.sin(a) * r, z)
    for i in range(3):
        for k in range(s):
            ps = [pt(*rows[i], k), pt(*rows[i], k + 1), pt(*rows[i + 1], k + 1), pt(*rows[i + 1], k)]; c = middle(ps); up = c[1] - (rows[i][1] + rows[i + 1][1]) * 0.4
            if k == s - 1: continue   # (what it lies on)
            top = k == s // 2 and i
            m.poly('moss' if top else 'bark', ps, moss if top else shade(bark, 0.8 + 0.3 * smooth(-0.3, 0.3, up)), out=(c[0], up, 0))
    m.poly('plain', [pt(*rows[3], k) for k in range(s)], wood, out=(0, 0, 1))
    c = (-0.08, 0.40, -4.62); n = 8
    rim = [(c[0] + math.cos(2 * math.pi * k / n) * q, c[1] + math.sin(2 * math.pi * k / n) * q, -4.35) for k in range(n) for q in [0.95 if k % 2 else 0.62]]
    for k in range(n):
        a, b = rim[k], rim[(k + 1) % n]
        m.poly('soil', [a, b, c], soil, out=(0, 0, -1)); m.poly('bark', [a, b, (c[0], c[1], -3.7)], shade(bark, 0.7), out=(0, 0, 1))
    match(m, full); m.fit(*full.bounds()); return m


FAR = [('round-bale', round_bale, lambda: country.round_bale(), country.COUNTRY, 'Round bale, lying'), ('vine-post', vine_post, lambda: country.vine_post(), country.COUNTRY, 'Vine row post'),
       ('beehive', beehive, lambda: country.beehive(), country.COUNTRY, 'Beehive'), ('trough', trough, lambda: country.trough(), country.COUNTRY, 'Water trough'),
       ('washing-line', washing_line, lambda: country.washing_line(), country.COUNTRY, 'Washing line'), ('sea-rock', sea_rock, lambda: rocks.sea_rock(), rocks.ROCKS, 'Sea rock'),
       ('cairn', cairn, lambda: rocks.cairn(), rocks.ROCKS, 'Cairn')] + [
       (n, f, lambda n=n: planted(n), plants.TREES, plants.PLANTS[n][1]) for n, f in (('stump', stump), ('fallen-trunk', fallen_trunk))]


def planted(n):
    m = plants.PLANTS[n][0](''); m.fit(*plants.BOX[n]); return m


def main(): return {n + '.far': fn(full()).write(folder, n + '.far', title + ', far off') for n, fn, full, folder, title in FAR}


if __name__ == '__main__': main()
