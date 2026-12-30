"""Things for the quiet country: a length of dry-stone wall (Base/hills.json's `walls`), and two bold 1980s ones that stand by
themselves: a timber barn with a sunset painted on its gable and stripes down its sides, and a radio mast with a striped sunset
disc. All of Bikar's own drawing: no maker's or station's marks. python3 Tools/models/gen/country_landmarks.py"""
from plants_rocks_lib import *

COUNTRY = os.path.join(BASE, 'country'); BUILDINGS = os.path.join(BASE, 'buildings')
NAVY, PLUM, PINK, CORAL, AMBER, GOLD, CREAM, TEAL = [tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)) for h in
    ('2a2350', '6b2f7a', 'e0457b', 'f0703c', 'f59a2e', 'fcd04a', 'f4e8cf', '1f8a8c')]
SUNSET = [NAVY, PLUM, PINK, CORAL, AMBER]


def quad(m, a, b, c, d, col, out, mat='plain'): m.poly(mat, [a, b, c, d], col, out=out)


def box(m, lo, hi, col, dark=0.8, mat='plain'):
    (x0, y0, z0), (x1, y1, z1) = lo, hi; under = shade(col, dark)
    for s, z in ((-1, z0), (1, z1)): quad(m, (x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z), [under, under, col, col], (0, 0, s), mat)
    for s, x in ((-1, x0), (1, x1)): quad(m, (x, y0, z0), (x, y0, z1), (x, y1, z1), (x, y1, z0), [under, under, col, col], (s, 0, 0), mat)
    quad(m, (x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1), shade(col, 1.06), (0, 1, 0), mat)


def wall(level):
    """3 m of dry-stone wall along +z from its origin, so the next length starts where it ends: courses of uneven stones over a
    dark heart, and cope stones on edge along the top."""
    rng = random.Random('bikar-field-wall'); m = Model(); L, H = 3.0, 1.0; grey = (0.60, 0.58, 0.52)
    half = lambda y: 0.36 - 0.12 * y
    for s in (-1, 1):
        quad(m, (s * 0.32, -0.6, 0), (s * 0.32, -0.6, L), (s * 0.20, H - 0.02, L), (s * 0.20, H - 0.02, 0), shade(grey, 0.78 if level == '.far' else 0.42), (s, 0.1, 0))
        if level == '.far': continue
        y = -0.25
        for h in (0.45, 0.33, 0.25, 0.22):
            z = 0.0
            while z < L - 0.02:
                w = min(rng.uniform(0.32, 0.72), L - z); w = L - z if L - z - w < 0.2 else w; g = 0.018; out = rng.uniform(0.0, 0.05)
                col = shade(mix(grey, (0.52, 0.50, 0.40), rng.random()), rng.uniform(0.82, 1.15)); a, b = half(y) + out, half(y + h) + out; j = rng.uniform(-0.03, 0.03)
                quad(m, (s * a, y + g, z + g), (s * a, y + g, z + w - g), (s * b, y + h - g + j, z + w - g), (s * b, y + h - g - j, z + g), [shade(col, 0.78)] * 2 + [col] * 2, (s, 0.1, 0))
                z += w
            y += h
    z = 0.0
    while z < L - 0.02:
        w = min(rng.uniform(0.22, 0.42), L - z); w = L - z if L - z - w < 0.15 else w; h = rng.uniform(0.14, 0.28); col = shade(grey, rng.uniform(0.92, 1.2)); x = rng.uniform(0.19, 0.25)
        a, b = z + 0.01, z + w - 0.01; t = 0.10; top = H - 0.02 + h; y = H - 0.05
        for s in (-1, 1): quad(m, (s * x, y, a), (s * x, y, b), (s * t, top, b), (s * t, top, a), [shade(col, 0.72)] * 2 + [col] * 2, (s, 0.4, 0))
        quad(m, (-t, top, a), (t, top, a), (t, top, b), (-t, top, b), shade(col, 1.08), (0, 1, 0))
        if level != '.far': quad(m, (-x, y, b), (x, y, b), (t, top, b), (-t, top, b), shade(col, 0.7), (0, 0, 1)); quad(m, (-x, y, a), (x, y, a), (t, top, a), (-t, top, a), shade(col, 0.7), (0, 0, -1))
        z += w
    return m


def disc(m, c, r, s, bands, out, sides=40):
    """A sun of level bands facing ±z at `c`, dark gaps between its lower ones, widening downwards."""
    cx, cy, z = c; n = len(bands) * 4; step = 2 * r / n
    for i in range(n):
        y0, y1 = cy + r - step * (i + 1), cy + r - step * i; low = (i - n * 0.42) / (n * 0.58)
        cut = step * (0.16 + 0.42 * low) if low > 0 else 0; y0 += cut
        wide = lambda y: math.sqrt(max(r * r - (y - cy) ** 2, 0))
        t = i / (n - 1) * (len(bands) - 1); k = min(int(t), len(bands) - 2); col = mix(bands[k], bands[k + 1], t - k)
        quad(m, (cx - wide(y0), y0, z), (cx + wide(y0), y0, z), (cx + wide(y1), y1, z), (cx - wide(y1), y1, z), col, (0, 0, s))


def barn(level):
    """A big timber barn, front to the north (-z): 9 m wide, 14 deep, 8 to its ridge."""
    m = Model(); W, D, E, R = 4.5, 7.0, 4.8, 8.2; far = level == '.far'; tin, wood = (0.55, 0.30, 0.24), (0.47, 0.24, 0.17)
    edge = lambda y: W if y <= E else W * (R - y) / (R - E)
    # Its painted front: the evening sky in bands from plum down to amber, up into the gable.
    levels = [-1.0, 1.1, 2.0, 2.9, 3.8, 4.8, 6.0, 7.1, R]; sky = [TEAL, AMBER, CORAL, PINK, shade(mix(PINK, PLUM, 0.5), 1), PLUM, mix(PLUM, NAVY, 0.5), NAVY]
    for s in (-1, 1):
        for a, b, col in zip(levels, levels[1:], sky):
            if s > 0: col = shade(wood, 0.95 + 0.02 * a)
            quad(m, (-edge(a), a, s * D), (edge(a), a, s * D), (edge(b), b, s * D), (-edge(b), b, s * D), col, (0, 0, s))
    disc(m, (0, 4.05, -D - 0.03), 2.35, -1, [GOLD, AMBER, CORAL, PINK], 1)
    # Hills in front of it, and a road running to the sun.
    for xs, col in (([(-W, 2.2), (-2.6, 3.0), (-0.9, 2.0), (0.4, 2.4), (2.4, 3.2), (W, 2.1)], mix(NAVY, TEAL, 0.35)), ([(-W, 1.5), (-1.5, 1.9), (1.2, 1.45), (3.2, 2.0), (W, 1.6)], NAVY)):
        z = -D - (0.06 if col != NAVY else 0.09)
        for (x0, y0), (x1, y1) in zip(xs, xs[1:]): quad(m, (x0, -0.5, z), (x1, -0.5, z), (x1, y1, z), (x0, y0, z), col, (0, 0, -1))
    m.poly('plain', [(-1.25, -0.5, -D - 0.12), (1.25, -0.5, -D - 0.12), (0.10, 1.62, -D - 0.12), (-0.02, 1.62, -D - 0.12)], CREAM, out=(0, 0, -1))
    # Its sides: boards in barn red, and five stripes running the length of them, stepping up to the front.
    stripe = [TEAL, GOLD, AMBER, CORAL, PINK]; n = 6 if far else 14
    for s in (-1, 1):
        for i in range(n):
            z0, z1 = -D + 2 * D * i / n, -D + 2 * D * (i + 1) / n; col = shade(wood, 0.92 + 0.16 * ((i * 7) % 5) / 5)
            quad(m, (s * W, -1, z0), (s * W, -1, z1), (s * W, E, z1), (s * W, E, z0), [shade(col, 0.8)] * 2 + [col] * 2, (s, 0, 0))
        for k, col in enumerate(stripe):
            y = 1.15 + 0.5 * k; x = s * (W + 0.03); path = [(D, y - 0.6), (0.8, y - 0.6), (-1.6, y + 0.55), (-D, y + 0.55)]
            for (z0, y0), (z1, y1) in zip(path, path[1:]): quad(m, (x, y0, z0), (x, y1, z1), (x, y1 + 0.43, z1), (x, y0 + 0.43, z0), col, (s, 0, 0))
    # Its tin roof, a bay at a time, over the eaves all round.
    n = 4 if far else 12; slope = (R - E) / W; ov = 0.5
    for s in (-1, 1):
        for i in range(n):
            z0, z1 = -D - ov + (2 * D + 2 * ov) * i / n, -D - ov + (2 * D + 2 * ov) * (i + 1) / n; col = shade(tin, 0.93 + 0.14 * ((i * 5) % 4) / 4)
            quad(m, (s * (W + ov), E - slope * ov + 0.12, z0), (s * (W + ov), E - slope * ov + 0.12, z1), (0, R + 0.12, z1), (0, R + 0.12, z0), [shade(col, 0.9)] * 2 + [col] * 2, (s, 1, 0))
        for e in (-1, 1): quad(m, (s * (W + ov), E - slope * ov - 0.12, e * (D + ov)), (0, R - 0.12, e * (D + ov)), (0, R + 0.12, e * (D + ov)), (s * (W + ov), E - slope * ov + 0.12, e * (D + ov)), CREAM, (0, 0, e))
        for e in (-1, 1): quad(m, (s * (W + ov), E - slope * ov, e * (D + ov)), (0, R, e * (D + ov)), (0, R, e * D), (s * W, E, e * D), shade(wood, 0.5), (0, -1, 0))
        quad(m, (s * (W + ov), E - slope * ov, -D - ov), (s * (W + ov), E - slope * ov, D + ov), (s * W, E, D), (s * W, E, -D), shade(wood, 0.45), (0, -1, 0))
    # A door at the back.
    box(m, (-1.6, -0.4, D), (1.6, 3.4, D + 0.08), shade(CREAM, 0.85))
    return m


def mast(level):
    """A 24 m lattice radio mast in cream and coral, a striped sunset disc near its top facing both ways, and its hut."""
    m = Model(); far = level == '.far'; H = 24.0; bays = 6 if far else 12; w = lambda y: 1.15 - 0.85 * y / H; t = 0.07 if not far else 0.09
    ring = [(-1, -1), (1, -1), (1, 1), (-1, 1)]; at = lambda k, y: (ring[k % 4][0] * w(y), y, ring[k % 4][1] * w(y))
    def bar(a, b, r, col):
        d = norm(sub(b, a)); u, v = frame(d)
        ps = [add(mul(u, math.cos(q) * r), mul(v, math.sin(q) * r)) for q in (0.5, 2.6, 4.7)]
        for i in range(3): quad(m, add(a, ps[i]), add(a, ps[(i + 1) % 3]), add(b, ps[(i + 1) % 3]), add(b, ps[i]), col, add(ps[i], ps[(i + 1) % 3]))
    for i in range(bays):
        y0, y1 = -0.4 + (H + 0.4) * i / bays, -0.4 + (H + 0.4) * (i + 1) / bays; col = CORAL if (i * 6 // bays) % 2 == 0 else CREAM
        for k in range(4):
            bar(at(k, y0), at(k, y1), t, col)
            bar(at(k, y0) if (i + k) % 2 else at(k + 1, y0), at(k + 1, y1) if (i + k) % 2 else at(k, y1), t * 0.55, col)
            if not far: bar(at(k, y1), at(k + 1, y1), t * 0.55, col)
    bar((0, H, 0), (0, H + 3.2, 0), 0.05, CREAM)
    # The disc: a dark drum with the sun on both its faces.
    cy, r, z = 17.6, 3.0, 0.95; n = 16 if far else 32
    P = lambda i, q, zz: (math.cos(2 * math.pi * i / n) * q, cy + math.sin(2 * math.pi * i / n) * q, zz)
    for i in range(n):
        o = (math.cos(2 * math.pi * (i + 0.5) / n), math.sin(2 * math.pi * (i + 0.5) / n), 0)
        quad(m, P(i, r + 0.22, -z), P(i + 1, r + 0.22, -z), P(i + 1, r + 0.22, z), P(i, r + 0.22, z), CREAM, o)
        for s in (-1, 1): m.poly('plain', [(0, cy, s * z), P(i, r + 0.22, s * z), P(i + 1, r + 0.22, s * z)], NAVY, out=(0, 0, s))
    for s in (-1, 1): disc(m, (0, cy, s * (z + 0.04)), r - 0.12, s, [GOLD, AMBER, CORAL, PINK], s)
    # Its hut, striped as the barn is.
    box(m, (1.9, -0.6, -1.4), (4.9, 2.5, 1.6), CREAM); box(m, (1.7, 2.5, -1.6), (5.1, 2.68, 1.8), PLUM)
    for k, col in enumerate((TEAL, AMBER, PINK)):
        y = 0.75 + 0.36 * k
        for s, zz in ((-1, -1.43), (1, 1.63)): quad(m, (1.9, y, zz), (4.9, y, zz), (4.9, y + 0.3, zz), (1.9, y + 0.3, zz), col, (0, 0, s))
        for s, x in ((-1, 1.87), (1, 4.93)): quad(m, (x, y, -1.4), (x, y, 1.6), (x, y + 0.3, 1.6), (x, y + 0.3, -1.4), col, (s, 0, 0))
    return m


MODELS = {'field-wall': (COUNTRY, wall, 'A length of dry-stone wall', ('', '.far')), 'barn-sunset': (BUILDINGS, barn, 'A barn with a sunset painted on it', ('', '.far')),
          'sunset-mast': (BUILDINGS, mast, 'A radio mast with a sunset disc', ('', '.far'))}


def main():
    return {name + l: fn(l).write(folder, name + l, title, script='country_landmarks.py') for name, (folder, fn, title, levels) in MODELS.items() for l in levels}


if __name__ == '__main__': main()
