#!/usr/bin/env python3
"""Bikar's forest: full-size forest trees, their young, the dead wood and the forest floor, each `<name>.obj` (with its
`.far.obj` and `.distant.obj` where it has them) in Content/Base/models/trees-and-plants.

    python3 Tools/models/forest.py                 # every model
    python3 Tools/models/forest.py forest-pine     # some

Plain Python, nothing to install. The models are original, after real species as they grow in a closed forest:

  forest-pine     Scots pine, 26 m: a straight trunk bare to 60% of its height (grey and plated low down, warm orange
                  higher up), a few dead stubs, and a flat-topped crown of a few dense clumps on long branches
  forest-spruce   Norway spruce, 30 m: a tall narrow cone of drooping tiers, the lowest 3 m bare and twiggy
  forest-beech    beech, 24 m: a smooth grey trunk forking at 9 m into a broad dome of lobes
  forest-oak      oak, 20 m: a short thick bole, crooked limbs and a wide, uneven crown
  sapling-spruce, sapling-beech   the same young, about 3 m
  forest-snag     a dead standing trunk, 15 m, broken off at the top, a few bare branches, silver-grey
  stump           a sawn stump, 0.5 m, its roots flaring into the ground
  grass-tuft, grass-tall          0.6 m and 1 m tufts of blades, green at the root and straw at the tips
  flowers         a clump of stems with blossoms in `paint`, so each copy takes a colour from a palette in data
  fern-clump      eight arching fronds, 1 m

And the meadow's (Base/forests.json's `meadows`), after the plants of a European hay meadow and verge:

  meadow-grass      a patch of fine grass: 34 thin blades over a disc 1.2 m across, two seed heads above (0.34 m)
  meadow-grass-tall the same taller and seeding (0.6 m)
  meadow-grass-dry  the same gone over: straw and pale gold, its seed heads ripe (a Mediterranean field in summer)
  daisies           ox-eye daisies: eight flat heads of rays round a golden middle, the rays in `paint` (white, cream)
  poppies           eight wide open cups on wiry stems, in `paint` (poppies red, buttercups, cornflowers by their palette)
  flower-spikes     spikes of small flowers up the top of five stems (lupin, loosestrife, salvia), the spikes in `paint`
  umbels            four tall stems each topped with a flat umbel (cow parsley, yarrow), the umbels in `paint`

Each is drawn the way the base's own trees are (AGENTS.md, "Materials the game draws its own way"): wood in `sway`,
tapered tubes with normals so they're shaded round; foliage in `leaves`, cards showing a quarter of the world's leaf
texture (dense broadleaf for the beech and oak, the needle spray for the conifers and the fern), their normals pointing
out of the crown so it's lit as one mass. Every corner's `vt` third number is how far it moves in the wind: nothing on a
tall tree below its crown, rising to about one at the very top, so the trees sway gently overhead and the trunks stand
still. Origins at the foot (the big trunks run 15 cm into the ground, for slopes), y up, front -z, metres.

Each tree is laid out once (its trunk, limbs and crown's lobes, from a fixed seed) and its three versions are drawn from
that plan: the full one, the far one (from 70 m: fewer, bigger cards on the same lobes) and the distant one (from 240 m:
a solid crown over a solid trunk), so all three stand the same height with the same outline.
"""
import json, math, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TREES = os.path.normpath(os.path.join(HERE, '..', '..', 'Content', 'Base', 'models', 'trees-and-plants'))

# The leaf texture's quarters (`vt` u and v under or over a half; v runs down the picture): Packages/BikarEngine/Sources/BikarEngine/Ride3D/LeafTexture.swift.
DENSE, OPEN, BUSH, NEEDLES = (0, 0), (1, 0), (0, 1), (1, 1)


# --- Vectors ------------------------------------------------------------------------------------------------------

def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def length(a): return math.sqrt(dot(a, a))
def lerp(a, b, t): return tuple(a[i] + (b[i] - a[i]) * t for i in range(len(a)))
def norm(a):
    l = length(a)
    return (a[0] / l, a[1] / l, a[2] / l) if l > 1e-9 else (0.0, 1.0, 0.0)
def shade(c, k): return tuple(max(0.0, min(1.0, x * k)) for x in c)
def horizontal(a): return (math.cos(a), 0.0, math.sin(a))


def frame(d):
    """Two directions across `d`."""
    up = (0, 1, 0) if abs(d[1]) < 0.95 else (1, 0, 0)
    u = norm(cross(d, up))
    return u, norm(cross(u, d))


# --- Writing ------------------------------------------------------------------------------------------------------

class OBJ:
    """A model's corners (position, sRGB colour, `vt`, normal) and its triangles by material."""

    ORDER = ('sway', 'leaves', 'paint')

    def __init__(self):
        self.v, self.vt, self.vn = [], [], []
        self.faces = {m: [] for m in self.ORDER}

    def vertex(self, p, col, uv, w, n):
        self.v.append((p, col))
        self.vt.append((uv[0], uv[1], max(0.0, min(1.0, w))))
        self.vn.append(norm(n))
        return len(self.v)          # OBJ counts from 1

    def tri(self, mat, a, b, c):
        self.faces[mat].append((a, b, c))

    def triangles(self):
        return sum(len(f) for f in self.faces.values())

    def bounds(self):
        ps = [p for p, _ in self.v]
        return [min(p[i] for p in ps) for i in range(3)], [max(p[i] for p in ps) for i in range(3)]

    def write(self, path, title):
        out = [f'# {title}: {self.triangles()} triangles.',
               "# Generated by Tools/models/forest.py (run it again to change it); its materials are in the folder's materials.json."]
        for (p, c) in self.v:
            out.append('v %.4f %.4f %.4f %.4f %.4f %.4f' % (p[0], p[1], p[2], c[0], c[1], c[2]))
        for t in self.vt:
            out.append('vt %.4f %.4f %.4f' % t)
        for n in self.vn:
            out.append('vn %.4f %.4f %.4f' % n)
        for mat in self.ORDER:
            if not self.faces[mat]:
                continue
            out.append(f'usemtl {mat}')
            for a, b, c in self.faces[mat]:
                out.append(f'f {a}/{a}/{a} {b}/{b}/{b} {c}/{c}/{c}')
        open(path, 'w').write('\n'.join(out) + '\n')


# --- Pieces -------------------------------------------------------------------------------------------------------

def tube(obj, path, radii, sides, colour, weight, rng, rough=0.0, twist=0.0, mat='sway', closed_top=False):
    """A tapered tube through `path`, radius `radii[i]` at each point, shaded round. `colour(p, a)` is a ring corner's
    colour (`a` its angle round), `weight(p)` how much it sways; `rough` jitters the radius corner by corner."""
    rings = []
    n = len(path)
    for i, p in enumerate(path):
        d = norm(sub(path[min(i + 1, n - 1)], path[max(i - 1, 0)]))
        u, v = frame(d)
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides + twist * i
            out = add(mul(u, math.cos(a)), mul(v, math.sin(a)))
            r = radii[i] * (1 + rng.uniform(-rough, rough))
            ring.append(obj.vertex(add(p, mul(out, r)), colour(p, a), (0, 0), weight(p), out))
        rings.append(ring)
    for i in range(n - 1):
        a, b = rings[i], rings[i + 1]
        for k in range(sides):
            k2 = (k + 1) % sides
            obj.tri(mat, a[k], a[k2], b[k])
            obj.tri(mat, a[k2], b[k2], b[k])
    if closed_top:
        p = path[-1]
        top = obj.vertex(add(p, mul(norm(sub(path[-1], path[-2])), radii[-1] * 0.6)), colour(p, 0), (0, 0), weight(p),
                         norm(sub(path[-1], path[-2])))
        last = rings[-1]
        for k in range(sides):
            obj.tri(mat, last[k], last[(k + 1) % sides], top)
    return rings


def spike(obj, base, tip, r, sides, col, w0, w1, mat='sway'):
    """A thin cone from `base` (radius `r`) to a point at `tip`: a twig, a stub, a dead branch."""
    d = norm(sub(tip, base))
    u, v = frame(d)
    ring = []
    for k in range(sides):
        a = 2 * math.pi * k / sides
        out = add(mul(u, math.cos(a)), mul(v, math.sin(a)))
        ring.append(obj.vertex(add(base, mul(out, r)), col, (0, 0), w0, out))
    t = obj.vertex(tip, shade(col, 1.08), (0, 0), w1, d)
    for k in range(sides):
        obj.tri(mat, ring[k], ring[(k + 1) % sides], t)


def card(obj, centre, normal, up_hint, width, height, quarter, col, w, out_dir, rng, v0=0.015, v1=0.485, flip=None):
    """A leaf card: a quad at `centre` facing `normal`, its top (the texture's top: a needle spray's tip) towards
    `up_hint`, showing `quarter` of the leaf texture (rows `v0` to `v1` of it), its corners' normals `out_dir` (out of
    the crown). `w` is its sway, a number or (top, bottom)."""
    n = norm(normal)
    side = cross(up_hint, n)
    side = norm(side) if length(side) > 1e-4 else frame(n)[0]
    up = norm(cross(n, side))
    hw, hh = width * 0.5, height * 0.5
    qu, qv = quarter[0] * 0.5, quarter[1] * 0.5
    flip = rng.random() < 0.5 if flip is None else flip
    u0, u1 = (qu + 0.485, qu + 0.015) if flip else (qu + 0.015, qu + 0.485)
    wt, wb = (w, w) if not isinstance(w, tuple) else w
    corners = [(add(add(centre, mul(side, -hw)), mul(up, hh)), (u0, qv + v0), wt),
               (add(add(centre, mul(side, hw)), mul(up, hh)), (u1, qv + v0), wt),
               (add(add(centre, mul(side, -hw)), mul(up, -hh)), (u0, qv + v1), wb),
               (add(add(centre, mul(side, hw)), mul(up, -hh)), (u1, qv + v1), wb)]
    ids = [obj.vertex(p, col, uv, cw, out_dir) for p, uv, cw in corners]
    obj.tri('leaves', ids[0], ids[1], ids[2])
    obj.tri('leaves', ids[1], ids[3], ids[2])


def strip_card(obj, spine, widths, across, quarter, cols, weights, normals, rng):
    """A card bent along `spine` (points from its foot to its tip, the texture's bottom to its top), `widths[i]` across
    it at each point in the direction `across[i]`: a fern's frond, arching."""
    qu, qv = quarter[0] * 0.5, quarter[1] * 0.5
    flip = rng.random() < 0.5
    ul, ur = (qu + 0.485, qu + 0.015) if flip else (qu + 0.015, qu + 0.485)
    n = len(spine)
    rows = []
    for i, p in enumerate(spine):
        v = qv + 0.485 - 0.47 * i / (n - 1)
        if widths[i] < 1e-3:
            rows.append([obj.vertex(p, cols[i], ((ul + ur) / 2, v), weights[i], normals[i])])
        else:
            h = mul(across[i], widths[i] * 0.5)
            rows.append([obj.vertex(sub(p, h), cols[i], (ul, v), weights[i], normals[i]),
                         obj.vertex(add(p, h), cols[i], (ur, v), weights[i], normals[i])])
    for a, b in zip(rows, rows[1:]):
        if len(a) == 2 and len(b) == 2:
            obj.tri('leaves', a[0], a[1], b[0])
            obj.tri('leaves', a[1], b[1], b[0])
        elif len(a) == 2:
            obj.tri('leaves', a[0], a[1], b[0])
        elif len(b) == 2:
            obj.tri('leaves', a[0], b[1], b[0])


def solid(obj, rings, apex_top, apex_bottom, col_of, w_of, centre):
    """A closed solid round `centre`: rings of points (each the same count) between a bottom point and a top point,
    shaded round (normals out from `centre`). A distant tree's crown."""
    def vid(p):
        return obj.vertex(p, col_of(p), (0, 0), w_of(p), norm(sub(p, centre)))
    ids = [[vid(p) for p in ring] for ring in rings]
    n = len(rings[0])
    if apex_bottom is not None:
        b = vid(apex_bottom)
        for k in range(n):
            obj.tri('sway', b, ids[0][(k + 1) % n], ids[0][k])
    for ra, rb in zip(ids, ids[1:]):
        for k in range(n):
            k2 = (k + 1) % n
            obj.tri('sway', ra[k], ra[k2], rb[k])
            obj.tri('sway', ra[k2], rb[k2], rb[k])
    t = vid(apex_top)
    for k in range(n):
        obj.tri('sway', ids[-1][k], ids[-1][(k + 1) % n], t)


# --- Crowns -------------------------------------------------------------------------------------------------------

class Lobe:
    """A mass of foliage: an ellipsoid at `c`, `rx` across and `ry` high; `flat` squashes its top (a pine's clump)."""
    def __init__(self, c, rx, ry, flat=1.0):
        self.c, self.rx, self.ry, self.flat = c, rx, ry, flat

    def inside(self, p):
        d = sub(p, self.c)
        ry = self.ry * (self.flat if d[1] > 0 else 1.0)
        return math.sqrt((d[0] / self.rx) ** 2 + (d[1] / ry) ** 2 + (d[2] / self.rx) ** 2)

    def point(self, rng, shell=0.8):
        """A point in the lobe, mostly near its surface; and its direction out."""
        while True:
            d = (rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))
            if 0.05 < dot(d, d) <= 1:
                break
        r = length(d)
        r = 0.62 + 0.38 * r ** 0.35 if rng.random() < shell else r
        d = mul(norm(d), r)
        ry = self.ry * (self.flat if d[1] > 0 else 1.0)
        return (self.c[0] + d[0] * self.rx, self.c[1] + d[1] * ry, self.c[2] + d[2] * self.rx), d

    def top(self):
        return self.c[1] + self.ry * self.flat


def spread_cards(obj, lobes, count, rng, *, size, quarters, colour, weight, crown_c, aspect=(0.85, 1.1),
                 tip_out=False, tilt=0.7, up_bias=0.25, hidden=0.72):
    """`count` cards over the lobes (each lobe's share by its surface), none buried deep inside another lobe."""
    areas = [l.rx * (l.rx + 2 * l.ry * (1 + l.flat) / 2) for l in lobes]
    total = sum(areas)
    made = 0
    tries = 0
    while made < count and tries < count * 40:
        tries += 1
        x = rng.uniform(0, total)
        li = 0
        while x > areas[li]:
            x -= areas[li]
            li += 1
        lobe = lobes[li]
        p, d = lobe.point(rng)
        if any(o is not lobe and o.inside(p) < hidden for o in lobes):
            continue
        made += 1
        inner = min(1.0, length(d))
        out_l = norm((d[0], d[1] * 0.8 + 0.2, d[2]))
        out_c = norm(sub(p, crown_c))
        out = norm(add(add(mul(out_l, 0.55), mul(out_c, 0.45)), (0, up_bias, 0)))
        facing = norm(add(out, (rng.uniform(-tilt, tilt), rng.uniform(-0.3, tilt), rng.uniform(-tilt, tilt))))
        q = quarters(rng, inner, d)
        s = size * rng.uniform(0.78, 1.18)
        if tip_out:
            up_hint = norm((d[0], max(0.2, d[1]) + 0.35, d[2]))
        else:
            up_hint = (0, 1, 0)
        # Each lobe lit on its top and shaded underneath, so the crown reads as masses (a pine's as plates).
        lit = 0.8 + 0.34 * (0.5 + 0.5 * max(-1.0, min(1.0, d[1] * 1.3)))
        card(obj, p, facing, up_hint, s, s * rng.uniform(*aspect), q, shade(colour(p, inner, rng), lit), weight(p), out, rng)
    return made


def far_cards(obj, lobes, rng, *, per_lobe, size_k, quarter, colour, weight, crown_c):
    """A far crown: on each lobe, a few big cards crossed upright through it (seen from the side, as a tree 70 to 240 m
    off is), and one lying over its top."""
    for lobe in lobes:
        n = per_lobe(lobe)
        a0 = rng.uniform(0, math.pi)
        for k in range(n):
            if k == n - 1 and n >= 3:
                # Over the top, tipped a little.
                p = add(lobe.c, (0, lobe.ry * 0.45 * lobe.flat, 0))
                facing = norm((rng.uniform(-0.3, 0.3), 1, rng.uniform(-0.3, 0.3)))
                w, h = lobe.rx * 2 * size_k, lobe.rx * 2 * size_k
            else:
                a = a0 + math.pi * k / max(1, n - (1 if n >= 3 else 0))
                facing = norm((math.cos(a), rng.uniform(-0.15, 0.25), math.sin(a)))
                p = add(lobe.c, (rng.uniform(-0.2, 0.2) * lobe.rx, 0, rng.uniform(-0.2, 0.2) * lobe.rx))
                w = lobe.rx * 2 * size_k
                h = lobe.ry * (1 + lobe.flat) * size_k
            out = norm(add(sub(p, crown_c), (0, 0.3, 0)))
            card(obj, p, facing, (0, 1, 0), w, h, quarter, colour(p, 0.85, rng), weight(p), out, rng)


def outline(lobes, y, sides, rot=0.0, centre=(0.0, 0.0), k=1.0):
    """How far the crown reaches from `centre` (its lobes seen from above), round `sides` directions, times `k`: a
    distant crown's ring at height `y`."""
    ring = []
    for i in range(sides):
        a = rot + 2 * math.pi * i / sides
        d = horizontal(a)
        best = max(0.3, max((l.c[0] - centre[0]) * d[0] + (l.c[2] - centre[1]) * d[2] + l.rx for l in lobes))
        ring.append((centre[0] + d[0] * best * k, y, centre[1] + d[2] * best * k))
    return ring


# --- Wind ---------------------------------------------------------------------------------------------------------

def sway_above(y0, h, top=0.95, power=1.7):
    """Nothing below `y0`, rising to `top` at the height `h`."""
    def w(p):
        if p[1] <= y0:
            return 0.0
        return top * min(1.0, (p[1] - y0) / (h - y0)) ** power
    return w


def mixc(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def jitter(c, rng, k=0.08, hue=0.03):
    s = rng.uniform(1 - k, 1 + k)
    h = rng.uniform(-hue, hue)
    return shade((c[0] * (1 + h), c[1], c[2] * (1 - h)), s)


# --- Scots pine ---------------------------------------------------------------------------------------------------

def pine_plan(rng, h=26.0):
    bare = h * 0.6
    lean = (rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25))
    def axis(y):
        t = y / h
        return (lean[0] * t * t + 0.12 * math.sin(t * 5.1), y, lean[1] * t * t + 0.1 * math.sin(t * 3.7 + 1))
    a0 = rng.uniform(0, 2 * math.pi)
    # The clumps: (angle, out, height, across, high). The top one sits over the leader, flat; the rest on long branches.
    spec = [(a0 + 3.4, 0.5, h - 1.1, 2.7, 1.35),
            (a0, 2.1, h - 3.4, 2.4, 1.2),
            (a0 + 2.3, 2.3, h - 5.6, 2.3, 1.1),
            (a0 + 4.3, 2.0, h - 7.8, 2.0, 1.0),
            (a0 + 1.1, 1.9, bare - 0.5, 1.5, 0.8)]
    lobes = []
    for a, out, y, rx, ry in spec:
        c = axis(y)
        c = (c[0] + math.cos(a) * out, y, c[2] + math.sin(a) * out)
        lobes.append(Lobe(c, rx, ry, flat=0.45))
    # The top clump's top is the tree's height.
    top = lobes[0]
    top.c = (top.c[0], h - top.ry * top.flat, top.c[2])
    return {'h': h, 'bare': bare, 'axis': axis, 'lobes': lobes, 'a0': a0}


PINE_BARK_LOW, PINE_BARK_HIGH = (0.35, 0.29, 0.24), (0.74, 0.45, 0.27)
PINE_NEEDLES = (0.22, 0.32, 0.24)


def pine_bark(plan, rng):
    h = plan['h']
    def colour(p, a):
        t = (p[1] - h * 0.25) / (h * 0.25)
        base = mixc(PINE_BARK_LOW, PINE_BARK_HIGH, t)
        return shade(base, (0.86 + 0.14 * math.cos(a - 0.8)) * rng.uniform(0.94, 1.06))
    return colour


def pine_needles(plan):
    h, bare = plan['h'], plan['bare']
    def colour(p, inner, rng):
        up = (p[1] - bare) / (h - bare)
        return jitter(shade(PINE_NEEDLES, (0.74 + 0.26 * inner) * (0.9 + 0.2 * up)), rng, 0.09, 0.04)
    return colour


def pine_full(plan, rng):
    obj = OBJ()
    h, bare, axis, lobes = plan['h'], plan['bare'], plan['axis'], plan['lobes']
    w = sway_above(bare * 0.8, h)
    ys = [-0.15, 0.7, 5.0, 10.0, 15.0, 19.5, 23.0, h - 0.6]
    radii = [0.36, 0.27, 0.245, 0.215, 0.18, 0.14, 0.1, 0.05]
    tube(obj, [axis(y) for y in ys], radii, 7, pine_bark(plan, rng), w, rng, rough=0.05)
    # Dead stubs on the bare trunk, grey, angled out and a little down.
    for i in range(6):
        y = rng.uniform(4.0, bare - 0.5)
        a = rng.uniform(0, 2 * math.pi)
        c = axis(y)
        base = add(c, mul(horizontal(a), 0.15))
        tip = add(base, add(mul(horizontal(a), rng.uniform(0.45, 1.1)), (0, rng.uniform(-0.25, 0.15), 0)))
        spike(obj, base, tip, 0.045, 3, (0.42, 0.39, 0.35), w(base), w(tip))
    # Long branches out to each clump, curving up.
    for lobe in lobes[1:]:
        c = lobe.c
        start = axis(c[1] - 1.1 - 0.25 * length(sub((c[0], 0, c[2]), (axis(c[1])[0], 0, axis(c[1])[2]))))
        mid = lerp(start, c, 0.55)
        mid = (mid[0], start[1] + (c[1] - start[1]) * 0.35, mid[2])
        end = (c[0], c[1] - lobe.ry * 0.25, c[2])
        tube(obj, [start, mid, end], [0.11, 0.075, 0.04], 5, pine_bark(plan, rng), w, rng)
    crown_c = (axis(h - 5)[0], h - 5.5, axis(h - 5)[2])
    def quarters(rng, inner, d):
        x = rng.random()
        if inner < 0.8:
            return BUSH if x < 0.5 else NEEDLES
        return NEEDLES if x < 0.62 else OPEN
    spread_cards(obj, lobes, 246, rng, size=1.7, quarters=quarters, colour=pine_needles(plan), weight=w,
                 crown_c=crown_c, tip_out=True, tilt=0.7, up_bias=0.5)
    return obj


def pine_far(plan, rng):
    """From 70 m: each clump two big upright cards crossed through it and a needle spray pointing out along its branch
    (a fourth lying over the top clump), so the crown keeps the full tree's uneven stack of ragged clumps rather than
    spreading into a flat disc on a stick; and a trunk thick enough not to vanish."""
    obj = OBJ()
    h, bare, axis, lobes = plan['h'], plan['bare'], plan['axis'], plan['lobes']
    w = sway_above(bare * 0.8, h)
    tube(obj, [axis(y) for y in (-0.15, bare, h - 1.0)], [0.42, 0.29, 0.11], 4, pine_bark(plan, rng), w, rng)
    for lobe in lobes[1:4]:
        tube(obj, [axis(lobe.c[1] - 1.4), lobe.c], [0.12, 0.06], 3, pine_bark(plan, rng), w, rng)
    colour = pine_needles(plan)
    crown_c = (axis(h - 5)[0], h - 5.5, axis(h - 5)[2])
    for i, lobe in enumerate(lobes):
        a0 = rng.uniform(0, math.pi)
        at = axis(lobe.c[1])
        c = (at[0] + (lobe.c[0] - at[0]) * 0.9, lobe.c[1] + lobe.ry * 0.1, at[2] + (lobe.c[2] - at[2]) * 0.9)
        out = norm(add(sub(c, crown_c), (0, 0.3, 0)))
        for k in range(2):
            a = a0 + k * math.pi / 2 + rng.uniform(-0.2, 0.2)
            facing = norm((math.cos(a), rng.uniform(-0.1, 0.2), math.sin(a)))
            wd = lobe.rx * rng.uniform(2.0, 2.3)
            ht = lobe.ry * rng.uniform(2.7, 3.1)
            card(obj, c, facing, (0, 1, 0), wd, ht, BUSH, shade(colour(c, 0.85, rng), 1.0 if k else 0.92), w(c), out, rng)
        # The needles at the branch's end, pointing out and a little up.
        d = sub(lobe.c, at)
        d = norm((d[0], 0, d[2])) if length((d[0], 0, d[2])) > 0.3 else horizontal(a0)
        side = norm(add(cross(d, (0, 1, 0)), (0, 0.25, 0)))
        p = add(c, mul(d, lobe.rx * 0.35))
        card(obj, p, side, norm(add(d, (0, 0.45, 0))), lobe.ry * 2.6, lobe.rx * 1.9, NEEDLES, shade(colour(p, 1, rng), 1.05),
             w(p), out, rng)
        if i == 0:
            q = add(c, (0, lobe.ry * 0.4, 0))
            card(obj, q, norm((0.2, 1, -0.1)), (0, 0, 1), lobe.rx * 2.0, lobe.rx * 2.0, BUSH, shade(colour(q, 1, rng), 1.08),
                 w(q), (0, 1, 0), rng)
    return obj


def crossed_trunk(obj, foot, top, r, bark, w):
    """A distant tree's trunk: two thin upright blades, crossed."""
    for a in (0.4, 0.4 + math.pi / 2):
        d = horizontal(a)
        n = horizontal(a + math.pi / 2)
        ids = [obj.vertex(add(foot, mul(d, -r)), bark, (0, 0), w(foot), n), obj.vertex(add(foot, mul(d, r)), bark, (0, 0), w(foot), n),
               obj.vertex(top, shade(bark, 1.1), (0, 0), w(top), n)]
        obj.tri('sway', *ids)


def distant_tree(plan, rng, *, trunk_r, bark, leaf, low=0.12, high=0.55, k_low=0.8, k_high=1.02):
    """A distant tree: a solid crown following the lobes' outline (a square ring low in it, another turned 45 degrees
    higher up, a top point, closed underneath) over a trunk of two crossed blades: 16 triangles."""
    obj = OBJ()
    h, lobes = plan['h'], plan['lobes']
    w = sway_above(plan.get('sway_from', h * 0.45), h)
    bottom = min(l.c[1] - l.ry for l in lobes)
    cx = sum(l.c[0] * l.rx for l in lobes) / sum(l.rx for l in lobes)
    cz = sum(l.c[2] * l.rx for l in lobes) / sum(l.rx for l in lobes)
    ya, yb = bottom + (h - bottom) * low, bottom + (h - bottom) * high
    ra = outline(lobes, ya, 4, rot=0.2, centre=(cx, cz), k=k_low)
    rb = outline(lobes, yb, 4, rot=0.2 + math.pi / 4, centre=(cx, cz), k=k_high)
    centre = (cx, (bottom + h) / 2, cz)
    def col(p):
        t = (p[1] - bottom) / (h - bottom)
        return shade(leaf, 0.72 + 0.36 * t)
    ids_a = [obj.vertex(p, col(p), (0, 0), w(p), norm(sub(p, centre))) for p in ra]
    ids_b = [obj.vertex(p, col(p), (0, 0), w(p), norm(sub(p, centre))) for p in rb]
    top = (cx, h, cz)
    t = obj.vertex(top, col(top), (0, 0), w(top), (0, 1, 0))
    for k in range(4):
        k2 = (k + 1) % 4
        obj.tri('sway', ids_a[k], ids_a[k2], ids_b[k])
        obj.tri('sway', ids_b[k], ids_a[k2], ids_b[k2])
        obj.tri('sway', ids_b[k], ids_b[k2], t)
    obj.tri('sway', ids_a[0], ids_a[2], ids_a[1])
    obj.tri('sway', ids_a[0], ids_a[3], ids_a[2])
    axis = plan.get('axis', lambda y: (0, y, 0))
    crossed_trunk(obj, axis(-0.15), (cx, ya + (yb - ya) * 0.3, cz), trunk_r, bark, w)
    return obj


def pine_distant(plan, rng):
    h, bare = plan['h'], plan['bare']
    plan = dict(plan, sway_from=bare * 0.8)
    lobes = plan['lobes']
    bottom = min(l.c[1] - l.ry for l in lobes)
    return distant_tree(plan, rng, trunk_r=0.45, bark=mixc(PINE_BARK_LOW, PINE_BARK_HIGH, 0.6),
                        leaf=shade(PINE_NEEDLES, 0.9), low=0.06, high=0.66, k_low=0.66, k_high=0.92)


# --- Norway spruce ------------------------------------------------------------------------------------------------

SPRUCE_BARK, SPRUCE_NEEDLES = (0.37, 0.29, 0.23), (0.15, 0.25, 0.155)


def spruce_plan(rng, h=30.0, bare=3.0, reach=3.0, spacing=1.2, boughs=(3, 8), leader=1.4, first=1.5):
    """The tiers: the first `first` metres over the bare stretch (its boughs droop back down to it)."""
    tiers = []
    y = bare + first
    level = 0
    while y < h - leader:
        t = (y - bare) / (h - bare)
        # Narrow at the top, widest a little above the bare stretch (the lowest tiers, shaded, are shorter).
        r = 0.3 + (reach - 0.3) * (1 - t) ** 0.92 * (0.82 + 0.18 * min(1.0, t / 0.12))
        n = int(round(boughs[0] + (boughs[1] - boughs[0]) * (1 - t)))
        a0 = level * 2.39996 + rng.uniform(-0.2, 0.2)
        tiers.append((y, r, n, a0))
        y += spacing * rng.uniform(0.88, 1.12) * (0.8 + 0.2 * (1 - t))
        level += 1
    return {'h': h, 'bare': bare, 'reach': reach, 'tiers': tiers}


def spruce_needles(plan):
    h, bare = plan['h'], plan['bare']
    def colour(p, inner, rng):
        up = (p[1] - bare) / (h - bare)
        return jitter(shade(SPRUCE_NEEDLES, (0.7 + 0.3 * inner) * (0.92 + 0.18 * up)), rng, 0.08, 0.03)
    return colour


def spruce_boughs(obj, plan, rng, w, size_k=1.0, side_cards=True, keep=1.0):
    colour = spruce_needles(plan)
    h = plan['h']
    made = 0
    for (y, r, n, a0) in plan['tiers']:
        for k in range(n):
            if rng.random() > keep:
                continue
            a = a0 + 2 * math.pi * k / n + rng.uniform(-0.25, 0.25)
            d = horizontal(a)
            along = r * rng.uniform(0.85, 1.08)
            droop = 0.28 * along + 0.15
            centre = add((0, y - droop * 0.45, 0), mul(d, along * 0.52))
            out = norm((d[0], 0.35, d[2]))
            tip_dir = norm(sub(add(mul(d, along), (0, -droop, 0)), (0, 0, 0)))
            length_ = along * 1.08 * size_k + 0.3
            width = along * 0.95 * size_k + 0.35
            # Lying along the bough, tipped down towards its end.
            flat_n = norm(add((0, 1, 0), mul(d, 0.55 + 0.25 * rng.random())))
            card(obj, centre, flat_n, tip_dir, width, length_, NEEDLES, colour(centre, 0.85, rng), w(centre), out, rng)
            made += 1
            if side_cards:
                # The bough seen from the side: upright, along it, its point drooping outward.
                side_n = norm(add(cross(d, (0, 1, 0)), (0, rng.uniform(-0.15, 0.15), 0)))
                c2 = add(centre, (0, -0.1 * droop, 0))
                card(obj, c2, side_n, tip_dir, width * 0.82, length_, NEEDLES, colour(c2, 0.95, rng), w(c2), out, rng)
                made += 1
    return made


def spruce_full(plan, rng):
    obj = OBJ()
    h, bare = plan['h'], plan['bare']
    w = sway_above(h * 0.4, h)
    ys = [-0.15, 0.6, 3.0, 8.0, 14.0, 20.0, 25.0, h - 0.3]
    radii = [0.42, 0.3, 0.27, 0.23, 0.18, 0.13, 0.08, 0.03]
    tube(obj, [(0, y, 0) for y in ys], radii, 7,
         lambda p, a: shade(SPRUCE_BARK, (0.82 + 0.18 * math.cos(a - 0.8)) * rng.uniform(0.93, 1.07)), w, rng, rough=0.05)
    # The bare bottom: dead twigs, grey, drooping.
    for i in range(9):
        y = rng.uniform(0.7, bare + 0.3)
        a = rng.uniform(0, 2 * math.pi)
        base = add((0, y, 0), mul(horizontal(a), 0.2))
        tip = add(base, add(mul(horizontal(a), rng.uniform(0.6, 1.5)), (0, rng.uniform(-0.45, -0.05), 0)))
        spike(obj, base, tip, 0.035, 3, (0.4, 0.36, 0.32), 0, 0)
    spruce_boughs(obj, plan, rng, w)
    # Dark needles round the trunk inside the crown, and the leader at the top.
    colour = spruce_needles(plan)
    for i in range(14):
        y = rng.uniform(bare + 1, h - 3)
        a = rng.uniform(0, 2 * math.pi)
        p = add((0, y, 0), mul(horizontal(a), 0.35))
        card(obj, p, horizontal(a + rng.uniform(-0.5, 0.5)), (0, 1, 0), 1.3, 1.5, NEEDLES, shade(colour(p, 0.3, rng), 0.85),
             w(p), norm((math.cos(a), 0.3, math.sin(a))), rng)
    for k in range(3):
        a = k * math.pi / 3
        p = (0, h - 1.05, 0)
        card(obj, p, horizontal(a), (0, 1, 0), 1.0, 2.1, NEEDLES, colour(p, 1.0, rng), (w((0, h, 0)), w((0, h - 2.1, 0))),
             (0, 1, 0), rng)
    return obj


def spruce_far(plan, rng):
    obj = OBJ()
    h, bare = plan['h'], plan['bare']
    w = sway_above(h * 0.4, h)
    tube(obj, [(0, -0.15, 0), (0, bare + 2, 0), (0, h - 1.5, 0)], [0.32, 0.24, 0.06], 3, lambda p, a: SPRUCE_BARK, w, rng)
    colour = spruce_needles(plan)
    # The whole cone, crossed three ways, upright: the needle spray is itself a stepped cone.
    for k in range(3):
        a = k * math.pi / 3 + 0.2
        c = (0, (bare + h) / 2, 0)
        card(obj, c, horizontal(a), (0, 1, 0), plan['reach'] * 2.25, h - bare + 0.3, NEEDLES, colour(c, 0.9, rng),
             (w((0, h, 0)), 0.0), norm((math.cos(a), 0.3, math.sin(a))), rng, v0=0.02, v1=0.48)
    # And every other tier's boughs, to break its edge.
    sub_plan = dict(plan, tiers=plan['tiers'][::3])
    spruce_boughs(obj, dict(sub_plan, tiers=[(y, r, max(3, n - 2), a0) for (y, r, n, a0) in sub_plan['tiers']]), rng, w,
                  size_k=1.15, side_cards=False)
    return obj


def spruce_distant(plan, rng):
    obj = OBJ()
    h, bare, reach = plan['h'], plan['bare'], plan['reach']
    w = sway_above(h * 0.4, h)
    crossed_trunk(obj, (0, -0.15, 0), (0, bare + 2.0, 0), 0.32, SPRUCE_BARK, w)
    sides = 6
    base_y = bare + 0.2
    centre = (0, base_y + (h - base_y) * 0.3, 0)
    col = lambda p: shade(SPRUCE_NEEDLES, 0.85 + 0.25 * (p[1] - base_y) / (h - base_y))
    ring = [obj.vertex(p, col(p), (0, 0), w(p), norm(sub(p, centre)))
            for p in [(math.cos(2 * math.pi * k / sides) * reach * 1.0, base_y, math.sin(2 * math.pi * k / sides) * reach * 1.0)
                      for k in range(sides)]]
    t = obj.vertex((0, h, 0), col((0, h, 0)), (0, 0), w((0, h, 0)), (0, 1, 0))
    for k in range(sides):
        obj.tri('sway', ring[k], ring[(k + 1) % sides], t)
    for k in range(1, sides - 1):
        obj.tri('sway', ring[0], ring[k + 1], ring[k])
    return obj


# --- Beech --------------------------------------------------------------------------------------------------------

BEECH_BARK, BEECH_LEAVES = (0.56, 0.54, 0.49), (0.35, 0.46, 0.2)


def beech_plan(rng, h=24.0, fork=9.0, scale=1.0):
    s = scale
    a0 = rng.uniform(0, 2 * math.pi)
    lean = (rng.uniform(-0.2, 0.2) * s, rng.uniform(-0.2, 0.2) * s)
    trunk = [(0, -0.15 * s, 0), (0, 0.6 * s, 0), (lean[0] * 0.4, fork * 0.5, lean[1] * 0.4), (lean[0], fork, lean[1])]
    stems = []
    lobes = [Lobe((lean[0], h - 3.9 * s, lean[1]), 4.3 * s, 3.9 * s)]
    for k in range(3):
        a = a0 + 2 * math.pi * k / 3 + rng.uniform(-0.3, 0.3)
        d = horizontal(a)
        out = rng.uniform(2.6, 3.4) * s
        top = trunk[-1][1] + rng.uniform(7.0, 8.5) * s
        mid = add(trunk[-1], add(mul(d, out * 0.45), (0, (top - fork) * 0.5, 0)))
        end = add((lean[0], top, lean[1]), mul(d, out))
        stems.append([trunk[-1], mid, end])
    for k in range(5):
        a = a0 + 0.6 + 2 * math.pi * k / 5 + rng.uniform(-0.25, 0.25)
        d = horizontal(a)
        out = rng.uniform(3.4, 4.2) * s
        y = rng.uniform(14.6, 17.2) * s
        lobes.append(Lobe(add((lean[0], y, lean[1]), mul(d, out)), rng.uniform(3.1, 3.7) * s, rng.uniform(2.7, 3.2) * s))
    top = lobes[0]
    top.c = (top.c[0], h - top.ry, top.c[2])
    return {'h': h, 'fork': fork, 'trunk': trunk, 'stems': stems, 'lobes': lobes, 's': s}


def beech_bark(rng, plan):
    def colour(p, a):
        low = max(0.0, 1 - p[1] / 3.0)
        c = shade(BEECH_BARK, (0.84 + 0.16 * math.cos(a - 0.8)) * (1 - 0.15 * low) * rng.uniform(0.95, 1.05))
        # A green bloom of algae on one side, low down.
        if math.cos(a + 2.2) > 0.6 and p[1] < plan['fork']:
            c = mixc(c, (0.42, 0.47, 0.36), 0.35)
        return c
    return colour


def broad_leaves(base, plan):
    h = plan['h']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    def colour(p, inner, rng):
        up = (p[1] - bottom) / (h - bottom)
        return jitter(shade(base, (0.68 + 0.32 * inner) * (0.86 + 0.26 * up)), rng, 0.09, 0.04)
    return colour


def beech_full(plan, rng):
    obj = OBJ()
    h, s = plan['h'], plan['s']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    w = sway_above(bottom * 0.85, h)
    bark = beech_bark(rng, plan)
    tube(obj, plan['trunk'], [0.5 * s, 0.39 * s, 0.35 * s, 0.31 * s], 7, bark, w, rng, rough=0.03)
    for stem in plan['stems']:
        tube(obj, stem, [0.23 * s, 0.16 * s, 0.06 * s], 6, bark, w, rng)
        # A limb off it towards the lobe beyond.
        a = math.atan2(stem[2][2] - stem[0][2], stem[2][0] - stem[0][0]) + rng.choice((-0.9, 0.9))
        tip = add(stem[1], add(mul(horizontal(a), 3.8 * s), (0, 3.4 * s, 0)))
        tube(obj, [stem[1], lerp(stem[1], tip, 0.5), tip], [0.1 * s, 0.07 * s, 0.03 * s], 4, bark, w, rng)
    crown_c = (plan['trunk'][-1][0], (bottom + h) / 2 + 1.0 * s, plan['trunk'][-1][2])
    def quarters(rng, inner, d):
        return OPEN if inner > 0.85 and rng.random() < 0.22 else DENSE
    spread_cards(obj, plan['lobes'], 270, rng, size=2.45 * s, quarters=quarters, colour=broad_leaves(BEECH_LEAVES, plan),
                 weight=w, crown_c=crown_c)
    return obj


def beech_far(plan, rng):
    obj = OBJ()
    h, s = plan['h'], plan['s']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    w = sway_above(bottom * 0.85, h)
    bark = beech_bark(rng, plan)
    tube(obj, [plan['trunk'][0], plan['trunk'][-1]], [0.42 * s, 0.31 * s], 4, bark, w, rng)
    for stem in plan['stems']:
        tube(obj, [stem[0], stem[2]], [0.18 * s, 0.07 * s], 3, bark, w, rng)
    crown_c = (plan['trunk'][-1][0], (bottom + h) / 2, plan['trunk'][-1][2])
    far_cards(obj, plan['lobes'], rng, per_lobe=lambda l: 4 if l is plan['lobes'][0] else 3, size_k=1.05, quarter=DENSE,
              colour=broad_leaves(BEECH_LEAVES, plan), weight=w, crown_c=crown_c)
    return obj


def beech_distant(plan, rng):
    h = plan['h']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    plan = dict(plan, sway_from=bottom * 0.85)
    return distant_tree(plan, rng, trunk_r=0.4, bark=BEECH_BARK, leaf=shade(BEECH_LEAVES, 0.85), low=0.1, high=0.62)


# --- Oak ----------------------------------------------------------------------------------------------------------

OAK_BARK, OAK_LEAVES = (0.43, 0.38, 0.32), (0.29, 0.38, 0.17)


def oak_plan(rng, h=20.0):
    a0 = rng.uniform(0, 2 * math.pi)
    bole = [(0, -0.2, 0), (0, 0.5, 0), (0.15, 2.8, 0.05), (0.1, 5.0, -0.1)]
    limbs = []
    lobes = []
    for k in range(5):
        a = a0 + 2 * math.pi * k / 5 + rng.uniform(-0.35, 0.35)
        d = horizontal(a)
        side = horizontal(a + math.pi / 2)
        y0 = rng.uniform(4.2, 5.3)
        start = (bole[-1][0], y0, bole[-1][2])
        p = [start]
        reach = rng.uniform(5.2, 6.8)
        rise = rng.uniform(5.0, 7.5)
        for j, (fo, fu) in enumerate(((0.32, 0.4), (0.68, 0.75), (1.0, 1.0))):
            kink = mul(side, rng.uniform(-0.8, 0.8)) if j < 2 else (0, 0, 0)
            p.append(add(add(start, mul(d, reach * fo)), add((0, rise * fu + rng.uniform(-0.4, 0.4), 0), kink)))
        limbs.append(p)
        rx = rng.uniform(2.8, 3.5)
        lobes.append(Lobe(add(p[-1], (0, rng.uniform(0.6, 1.4), 0)), rx, rx * rng.uniform(0.72, 0.85)))
    leader = [(bole[-1][0], 4.8, bole[-1][2]), (0.4, 9.5, 0.2), (0.2, 14.5, -0.3)]
    limbs.append(leader)
    lobes.append(Lobe((0.3, h - 3.3, -0.2), 4.0, 3.3))
    for k in range(2):
        a = a0 + math.pi / 5 + math.pi * k + rng.uniform(-0.3, 0.3)
        lobes.append(Lobe(add((0, rng.uniform(14.5, 15.8), 0), mul(horizontal(a), rng.uniform(3.0, 3.8))), 3.2, 2.6))
    top = lobes[5]
    top.c = (top.c[0], h - top.ry, top.c[2])
    return {'h': h, 'bole': bole, 'limbs': limbs, 'lobes': lobes}


def oak_bark(rng):
    def colour(p, a):
        # Deep furrows: alternate corners darker.
        return shade(OAK_BARK, (0.84 + 0.16 * math.cos(a - 0.8)) * rng.uniform(0.86, 1.08))
    return colour


def oak_full(plan, rng):
    obj = OBJ()
    h = plan['h']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    w = sway_above(bottom * 0.8, h)
    bark = oak_bark(rng)
    tube(obj, plan['bole'], [0.68, 0.5, 0.45, 0.42], 8, bark, w, rng, rough=0.08)
    for limb in plan['limbs'][:5]:
        tube(obj, limb, [0.27, 0.19, 0.13, 0.06], 6, bark, w, rng, rough=0.05)
        # A side branch off its middle.
        a = rng.uniform(0, 2 * math.pi)
        tip = add(limb[2], add(mul(horizontal(a), 2.6), (0, 2.0, 0)))
        tube(obj, [limb[1], lerp(limb[1], tip, 0.5), tip], [0.1, 0.07, 0.03], 4, bark, w, rng)
    tube(obj, plan['limbs'][5], [0.26, 0.17, 0.06], 6, bark, w, rng)
    crown_c = (0.2, (bottom + h) / 2 + 0.5, 0)
    def quarters(rng, inner, d):
        return BUSH if rng.random() < 0.3 else DENSE
    spread_cards(obj, plan['lobes'], 230, rng, size=2.45, quarters=quarters, colour=broad_leaves(OAK_LEAVES, plan),
                 weight=w, crown_c=crown_c, hidden=0.7)
    return obj


def oak_far(plan, rng):
    obj = OBJ()
    h = plan['h']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    w = sway_above(bottom * 0.8, h)
    bark = oak_bark(rng)
    tube(obj, [plan['bole'][0], plan['bole'][-1]], [0.6, 0.42], 4, bark, w, rng)
    for limb in plan['limbs'][:5]:
        tube(obj, [limb[0], limb[3]], [0.22, 0.06], 3, bark, w, rng)
    crown_c = (0.2, (bottom + h) / 2, 0)
    far_cards(obj, plan['lobes'], rng, per_lobe=lambda l: 3 if l.rx < 3.8 else 4, size_k=1.08, quarter=DENSE,
              colour=broad_leaves(OAK_LEAVES, plan), weight=w, crown_c=crown_c)
    return obj


def oak_distant(plan, rng):
    h = plan['h']
    bottom = min(l.c[1] - l.ry for l in plan['lobes'])
    plan = dict(plan, sway_from=bottom * 0.8)
    return distant_tree(plan, rng, trunk_r=0.55, bark=OAK_BARK, leaf=shade(OAK_LEAVES, 0.85), low=0.1, high=0.62)


# --- The young ----------------------------------------------------------------------------------------------------

def sapling_spruce_full(plan, rng):
    obj = OBJ()
    h = plan['h']
    w = sway_above(0.4, h, top=0.6, power=1.4)
    tube(obj, [(0, -0.05, 0), (0, 1.2, 0), (0, h - 0.15, 0)], [0.05, 0.035, 0.012], 5,
         lambda p, a: shade(SPRUCE_BARK, 0.9 + 0.1 * math.cos(a)), w, rng)
    spruce_boughs(obj, plan, rng, w)
    colour = spruce_needles(plan)
    for k in range(2):
        p = (0, h - 0.32, 0)
        card(obj, p, horizontal(k * math.pi / 2 + 0.4), (0, 1, 0), 0.32, 0.64, NEEDLES, colour(p, 1, rng),
             (w((0, h, 0)), w((0, h - 0.64, 0))), (0, 1, 0), rng)
    return obj


def sapling_spruce_far(plan, rng):
    obj = OBJ()
    h, reach = plan['h'], plan['reach']
    w = sway_above(0.4, h, top=0.6, power=1.4)
    tube(obj, [(0, -0.05, 0), (0, 1.0, 0)], [0.05, 0.04], 3, lambda p, a: SPRUCE_BARK, w, rng)
    colour = spruce_needles(plan)
    for k in range(3):
        a = k * math.pi / 3 + 0.3
        c = (0, (plan['bare'] + h) / 2, 0)
        card(obj, c, horizontal(a), (0, 1, 0), reach * 2.3, h - plan['bare'] + 0.1, NEEDLES, colour(c, 0.9, rng),
             (w((0, h, 0)), 0.0), norm((math.cos(a), 0.3, math.sin(a))), rng, v0=0.02, v1=0.48)
    sub_plan = dict(plan, tiers=[(y, r, 3, a0) for (y, r, n, a0) in plan['tiers'][::3]])
    spruce_boughs(obj, sub_plan, rng, w, size_k=1.1, side_cards=False)
    return obj


def sapling_beech_full(plan, rng):
    obj = OBJ()
    h = plan['h']
    w = sway_above(0.3, h, top=0.6, power=1.3)
    bark = lambda p, a: shade(BEECH_BARK, 0.85 + 0.15 * math.cos(a - 0.8))
    tube(obj, plan['stem'], [0.045, 0.034, 0.022, 0.01], 5, bark, w, rng)
    for b in plan['branches']:
        tube(obj, b, [0.018, 0.012, 0.006], 3, bark, w, rng)
    crown_c = (0, h - 0.8, 0)
    spread_cards(obj, plan['lobes'], 36, rng, size=0.72, quarters=lambda r, i, d: DENSE if r.random() < 0.7 else OPEN,
                 colour=broad_leaves((0.4, 0.52, 0.22), plan), weight=w, crown_c=crown_c, hidden=0.6)
    return obj


def sapling_beech_far(plan, rng):
    obj = OBJ()
    h = plan['h']
    w = sway_above(0.3, h, top=0.6, power=1.3)
    tube(obj, [plan['stem'][0], plan['stem'][-1]], [0.04, 0.012], 3, lambda p, a: BEECH_BARK, w, rng)
    far_cards(obj, plan['lobes'], rng, per_lobe=lambda l: 3, size_k=1.1, quarter=DENSE,
              colour=broad_leaves((0.4, 0.52, 0.22), plan), weight=w, crown_c=(0, h - 0.8, 0))
    return obj


def sapling_beech_plan(rng, h=3.0):
    stem = [(0, -0.05, 0), (0.03, 1.0, 0.02), (-0.04, 2.0, 0.05), (0.02, h - 0.1, 0.0)]
    branches, lobes = [], []
    a0 = rng.uniform(0, 2 * math.pi)
    for k, y in enumerate((1.25, 1.75, 2.2)):
        a = a0 + k * 2.4
        d = horizontal(a)
        start = (stem[1][0], y, stem[1][2])
        tip = add(start, add(mul(d, 0.75), (0, 0.45, 0)))
        branches.append([start, lerp(start, tip, 0.5), tip])
        lobes.append(Lobe(add(tip, (0, 0.08, 0)), 0.55, 0.36))
    lobes.append(Lobe((0.02, h - 0.38, 0.0), 0.5, 0.38))
    return {'h': h, 'stem': stem, 'branches': branches, 'lobes': lobes}


# --- Dead wood ----------------------------------------------------------------------------------------------------

SNAG_GREY, SNAG_BARK = (0.56, 0.53, 0.48), (0.36, 0.3, 0.25)


def snag_plan(rng, h=15.0):
    lean = (rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35))
    def axis(y):
        t = y / h
        return (lean[0] * t * t + 0.08 * math.sin(t * 4), y, lean[1] * t * t)
    branches = []
    for i, y in enumerate((6.5, 9.2, 11.4, 13.0)):
        a = rng.uniform(0, 2 * math.pi) if i == 0 else branches[-1][3] + rng.uniform(1.8, 2.8)
        reach = rng.uniform(1.2, 2.4) * (1.0 - 0.15 * i)
        branches.append((y, reach, rng.uniform(0.3, 1.0), a))
    return {'h': h, 'axis': axis, 'branches': branches}


def snag_colour(rng, h):
    def colour(p, a):
        low = max(0.0, 1 - p[1] / 4.0)
        c = shade(SNAG_GREY, (0.82 + 0.18 * math.cos(a - 0.8)) * rng.uniform(0.92, 1.06))
        # What's left of the bark hangs on low down.
        if low > 0 and math.cos(a * 2 + 1) > -0.2:
            c = mixc(c, SNAG_BARK, low * 0.85)
        return c
    return colour


def snag_body(obj, plan, rng, sides, ring_ys, branch_sides, stubs):
    h, axis = plan['h'], plan['axis']
    w = lambda p: 0.0
    colour = snag_colour(rng, h)
    top_y = h - 1.3
    ys = [y for y in ring_ys if y < top_y] + [top_y]
    radii = [0.4 - 0.019 * y for y in ys]
    radii[0] = 0.5
    rings = tube(obj, [axis(y) for y in ys], radii, sides, colour, w, rng, rough=0.06)
    # The broken top: two splinters of different heights over the last ring.
    last = rings[-1]
    c = axis(top_y)
    tips = [add(axis(h), (0.06, 0, 0.0)), add(axis(h - 0.7), (-0.12, 0, 0.05))]
    t0 = obj.vertex(tips[0], shade(SNAG_GREY, 1.1), (0, 0), 0, (0.3, 1, 0))
    t1 = obj.vertex(tips[1], shade(SNAG_GREY, 1.05), (0, 0), 0, (-0.3, 1, 0))
    half = sides // 2
    for k in range(sides):
        t = t0 if k < half else t1
        obj.tri('sway', last[k], last[(k + 1) % sides], t)
    obj.tri('sway', last[half], t1, t0) if sides > 3 else None
    obj.tri('sway', last[0], t0, t1) if sides > 3 else None
    for (y, reach, rise, a) in plan['branches']:
        base = add(axis(y), mul(horizontal(a), 0.15))
        tip = add(base, add(mul(horizontal(a), reach), (0, rise, 0)))
        if branch_sides:
            mid = add(lerp(base, tip, 0.55), (0, 0.15, 0))
            tube(obj, [base, mid, tip], [0.07, 0.045, 0.012], branch_sides, colour, w, rng)
        else:
            spike(obj, base, tip, 0.06, 3, shade(SNAG_GREY, 0.95), 0, 0)
    for i in range(stubs):
        y = rng.uniform(3.0, 12.0)
        a = rng.uniform(0, 2 * math.pi)
        base = add(axis(y), mul(horizontal(a), 0.12))
        spike(obj, base, add(base, add(mul(horizontal(a), rng.uniform(0.3, 0.6)), (0, 0.05, 0))), 0.04, 3,
              shade(SNAG_GREY, 0.9), 0, 0)


def snag_full(plan, rng):
    obj = OBJ()
    snag_body(obj, plan, rng, 7, [-0.15, 0.5, 4.0, 9.0], 3, 2)
    return obj


def snag_far(plan, rng):
    obj = OBJ()
    snag_body(obj, plan, rng, 4, [-0.15], 0, 0)
    return obj


def snag_distant(plan, rng):
    obj = OBJ()
    h, axis = plan['h'], plan['axis']
    tube(obj, [axis(-0.15), axis(h - 0.4)], [0.34, 0.14], 3, lambda p, a: shade(SNAG_GREY, 0.95), lambda p: 0, rng)
    y, reach, rise, a = plan['branches'][1]
    base = axis(y)
    tip = add(base, add(mul(horizontal(a), reach), (0, rise, 0)))
    side = mul(horizontal(a + math.pi / 2), 0.08)
    ids = [obj.vertex(add(base, side), SNAG_GREY, (0, 0), 0, (0, 0, 1)), obj.vertex(sub(base, side), SNAG_GREY, (0, 0), 0, (0, 0, 1)),
           obj.vertex(tip, SNAG_GREY, (0, 0), 0, (0, 0, 1))]
    obj.tri('sway', *ids)
    return obj


def stump_full(rng):
    obj = OBJ()
    sides = 8
    colour = lambda p, a: shade((0.36, 0.29, 0.22), (0.82 + 0.18 * math.cos(a - 0.8)) * rng.uniform(0.92, 1.08))
    still = lambda p: 0.0
    top_y = 0.5
    # The bole, its foot wider.
    rings = tube(obj, [(0, -0.06, 0), (0, 0.16, 0), (0, top_y, 0)], [0.47, 0.37, 0.33], sides, colour, still, rng, rough=0.05)
    # Sawn across: pale wood, darker at the rim (the bark's edge); a fan to the middle.
    top = rings[-1]
    mid = obj.vertex((0.02, top_y + 0.012, -0.01), (0.78, 0.66, 0.48), (0, 0), 0, (0, 1, 0))
    rim = [obj.vertex(obj.v[top[k] - 1][0], (0.5, 0.39, 0.27), (0, 0), 0, (0, 1, 0)) for k in range(sides)]
    for k in range(sides):
        obj.tri('sway', rim[k], mid, rim[(k + 1) % sides])
    # Roots flaring into the ground: low, broad humps.
    for k in range(4):
        a = k * math.pi / 2 + rng.uniform(-0.35, 0.35)
        d, s = horizontal(a), horizontal(a + math.pi / 2)
        end = rng.uniform(0.7, 0.85)
        tl = add(mul(d, end), add(mul(s, 0.07), (0, -0.03, 0)))
        tr = add(mul(d, end), add(mul(s, -0.07), (0, -0.03, 0)))
        hump = add(mul(d, 0.36), (0, rng.uniform(0.12, 0.16), 0))
        l = add(mul(d, 0.26), add(mul(s, 0.21), (0, -0.04, 0)))
        r = add(mul(d, 0.26), add(mul(s, -0.21), (0, -0.04, 0)))
        foot = add(mul(d, 0.2), (0, 0.22, 0))
        c = (0.34, 0.27, 0.21)
        lo = obj.vertex(l, shade(c, 0.9), (0, 0), 0, add(s, (0, 0.6, 0)))
        hu = obj.vertex(hump, shade(c, 1.08), (0, 0), 0, (0, 1, 0))
        til = obj.vertex(tl, shade(c, 0.95), (0, 0), 0, add(add(d, s), (0, 0.8, 0)))
        tir = obj.vertex(tr, shade(c, 0.95), (0, 0), 0, add(sub(d, s), (0, 0.8, 0)))
        ri = obj.vertex(r, shade(c, 0.9), (0, 0), 0, add(mul(s, -1), (0, 0.6, 0)))
        fo = obj.vertex(foot, c, (0, 0), 0, add(d, (0, 0.3, 0)))
        obj.tri('sway', lo, til, hu)
        obj.tri('sway', hu, til, tir)
        obj.tri('sway', hu, tir, ri)
        obj.tri('sway', lo, hu, fo)
        obj.tri('sway', hu, ri, fo)
    return obj


# --- The forest floor ---------------------------------------------------------------------------------------------

GRASS_ROOT, GRASS_MID, GRASS_TIP = (0.4, 0.58, 0.26), (0.53, 0.68, 0.32), (0.82, 0.8, 0.5)


def blade(obj, root, a, lean, height, width, bend, rng):
    """A broad, soft blade of grass from `root`, leaning out towards `a` by `lean` and arching over by `bend`: wide to
    above its middle, then a short tip (three triangles). Its normals point up, so it's lit as the ground under it is
    rather than dark against it."""
    d = horizontal(a)
    across = horizontal(a + math.pi / 2 + rng.uniform(-0.35, 0.35))
    def at(t):
        return add(root, add(mul(d, lean * height * t + bend * height * t * t), (0, height * (t - 0.3 * bend * t * t), 0)))
    n = norm(add((0, 1, 0), mul(d, 0.3)))
    tipc = mixc(GRASS_TIP, GRASS_MID, rng.uniform(0, 0.3))
    rows = []
    for t, k in ((0.0, 1.0), (0.62, 0.8), (1.0, 0.0)):
        p = at(t)
        col = mixc(GRASS_ROOT, GRASS_MID, t / 0.62) if t <= 0.62 else tipc
        col = shade(col, rng.uniform(0.95, 1.05))
        w = min(1.0, t ** 1.2 * rng.uniform(0.9, 1.05))
        if k == 0:
            rows.append([obj.vertex(p, col, (0, 0), w, n)])
        else:
            half = width * k * 0.5
            rows.append([obj.vertex(add(p, mul(across, -half)), col, (0, 0), w, n),
                         obj.vertex(add(p, mul(across, half)), col, (0, 0), w, n)])
    (a0, a1), (b0, b1), (t,) = rows
    obj.tri('sway', a0, a1, b0)
    obj.tri('sway', a1, b1, b0)
    obj.tri('sway', b0, b1, t)


def grass(rng, height, blades, width):
    """A tuft: `blades` broad blades (three triangles each) fanning out from a small clump, the tallest in the middle."""
    obj = OBJ()
    for i in range(blades):
        a = 2 * math.pi * i / blades + rng.uniform(-0.35, 0.35)
        root = mul(horizontal(a), rng.uniform(0.02, 0.08))
        root = (root[0], -0.02, root[2])
        tall = rng.uniform(0.6, 1.0)
        blade(obj, root, a, rng.uniform(0.1, 0.3) + 0.15 * (1 - tall), height * tall, width * rng.uniform(0.85, 1.15),
              rng.uniform(0.25, 0.5), rng)
    return obj


def flowers(rng):
    obj = OBJ()
    stem_col = (0.25, 0.39, 0.16)
    heads = [(0.0, 0.0, 0.88), (0.17, 0.08, 0.72), (-0.13, 0.12, 0.66), (0.08, -0.17, 0.78), (-0.12, -0.1, 0.55),
             (0.2, -0.05, 0.5)]
    for (x, z, hgt) in heads:
        hgt *= rng.uniform(0.95, 1.05)
        root = (x * 0.3, -0.02, z * 0.3)
        top = (x, hgt, z)
        across = norm(cross(sub(top, root), (0.3, 0, 1)))
        # The stem: a thin upright strip, swaying only a little, so its blossom stays on it.
        ids = [obj.vertex(add(root, mul(across, -0.012)), stem_col, (0, 0), 0, (0, 0.3, 1)),
               obj.vertex(add(root, mul(across, 0.012)), stem_col, (0, 0), 0, (0, 0.3, 1)),
               obj.vertex(add(top, mul(across, 0.006)), shade(stem_col, 1.15), (0, 0), 0.12, (0, 0.3, 1)),
               obj.vertex(add(top, mul(across, -0.006)), shade(stem_col, 1.15), (0, 0), 0.12, (0, 0.3, 1))]
        obj.tri('sway', ids[0], ids[1], ids[2])
        obj.tri('sway', ids[0], ids[2], ids[3])
        # The blossom: a shallow cup of four petals round its middle, white so `paint` gives it its colour.
        r = rng.uniform(0.07, 0.09)
        c = obj.vertex(add(top, (0, 0.012, 0)), (0.82, 0.8, 0.72), (0, 0), 0, (0, 1, 0))
        rim = []
        a0 = rng.uniform(0, math.pi)
        tilt = (rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25))
        for k in range(4):
            a = a0 + k * math.pi / 2
            p = add(top, (math.cos(a) * r, 0.03 + tilt[0] * math.cos(a) * r + tilt[1] * math.sin(a) * r, math.sin(a) * r))
            rim.append(obj.vertex(p, (0.97, 0.96, 0.95), (0, 0), 0, (math.cos(a), 0.8, math.sin(a))))
        for k in range(4):
            obj.tri('paint', c, rim[(k + 1) % 4], rim[k])
    # Leaves at the foot: a few broad blades.
    for k in range(4):
        a = k * math.pi / 2 + rng.uniform(-0.3, 0.3)
        blade_obj_root = (0, -0.02, 0)
        d = horizontal(a)
        s = horizontal(a + math.pi / 2)
        tip = add(mul(d, 0.26), (0, 0.18, 0))
        ids = [obj.vertex(add(blade_obj_root, mul(s, -0.035)), stem_col, (0, 0), 0, (0, 1, 0)),
               obj.vertex(add(blade_obj_root, mul(s, 0.035)), stem_col, (0, 0), 0, (0, 1, 0)),
               obj.vertex(tip, shade(stem_col, 1.25), (0, 0), 0.25, (0, 1, 0))]
        obj.tri('sway', *ids)
    return obj


# --- The meadow ---------------------------------------------------------------------------------------------------

STEM = (0.25, 0.39, 0.16)
DRY_ROOT, DRY_MID, DRY_TIP = (0.55, 0.52, 0.3), (0.74, 0.66, 0.4), (0.9, 0.82, 0.56)


def stem(obj, root, top, width, col, sway_top):
    """A thin upright strip from `root` to `top` (two triangles), swaying a little at the top."""
    across = norm(cross(sub(top, root), (0.3, 0, 1)))
    ids = [obj.vertex(add(root, mul(across, -width)), col, (0, 0), 0, (0, 0.3, 1)),
           obj.vertex(add(root, mul(across, width)), col, (0, 0), 0, (0, 0.3, 1)),
           obj.vertex(add(top, mul(across, width * 0.5)), shade(col, 1.15), (0, 0), sway_top, (0, 0.3, 1)),
           obj.vertex(add(top, mul(across, -width * 0.5)), shade(col, 1.15), (0, 0), sway_top, (0, 0.3, 1))]
    obj.tri('sway', ids[0], ids[1], ids[2])
    obj.tri('sway', ids[0], ids[2], ids[3])


def disc(obj, centre, r, n, mat, col, w, tilt=(0.0, 0.0), rise=0.0, rng=None, a0=0.0):
    """A flat fan of `n` triangles round `centre`, radius `r`, its rim `rise` above its middle (a shallow cup)."""
    c = obj.vertex(centre, col, (0, 0), w, (0, 1, 0))
    rim = []
    for k in range(n):
        a = a0 + 2 * math.pi * k / n
        rr = r * (rng.uniform(0.85, 1.1) if rng else 1)
        p = add(centre, (math.cos(a) * rr, rise + tilt[0] * math.cos(a) * rr + tilt[1] * math.sin(a) * rr, math.sin(a) * rr))
        rim.append(obj.vertex(p, col, (0, 0), w, (math.cos(a) * 0.3, 1, math.sin(a) * 0.3)))
    for k in range(n):
        obj.tri(mat, c, rim[(k + 1) % n], rim[k])


def foot_leaves(obj, rng, n, reach, col):
    """Broad leaves at the foot: one triangle each, lying out from the middle."""
    for k in range(n):
        a = k * 2 * math.pi / n + rng.uniform(-0.3, 0.3)
        d, s = horizontal(a), horizontal(a + math.pi / 2)
        tip = add(mul(d, reach * rng.uniform(0.8, 1.15)), (0, reach * 0.6, 0))
        ids = [obj.vertex(mul(s, -0.035), col, (0, 0), 0, (0, 1, 0)), obj.vertex(mul(s, 0.035), col, (0, 0), 0, (0, 1, 0)),
               obj.vertex(tip, shade(col, 1.25), (0, 0), 0.25, (0, 1, 0))]
        obj.tri('sway', *ids)


MEADOW = ((0.46, 0.68, 0.27), (0.58, 0.79, 0.33), (0.72, 0.86, 0.4))
MEADOW_DRY = ((0.5, 0.48, 0.27), (0.72, 0.65, 0.38), (0.9, 0.82, 0.55))


def grass_patch(rng, height, blades=34, radius=0.62, seeds=2, dry=False):
    """A patch of fine grass: `blades` thin blades (one triangle each) standing over a disc `radius` across, leaning
    every way, dark at the root and pale at the tip (the ground's own green under it), with `seeds` seed heads on
    stalks above them. Laid 1.4 m apart, the patches are a sward."""
    obj = OBJ()
    root_c, mid_c, tip_c = MEADOW_DRY if dry else MEADOW
    for _ in range(blades):
        a, r = rng.uniform(0, 2 * math.pi), radius * math.sqrt(rng.random())
        base = (math.cos(a) * r, -0.02, math.sin(a) * r)
        lean = horizontal(rng.uniform(0, 2 * math.pi))
        h = height * rng.uniform(0.5, 1.0)
        tip = add(base, add(mul(lean, h * rng.uniform(0.1, 0.4)), (0, h, 0)))
        across = horizontal(rng.uniform(0, 2 * math.pi))
        w = rng.uniform(0.016, 0.028)
        n = norm(add((0, 1, 0), mul(lean, 0.3)))
        rc = shade(mixc(root_c, mid_c, rng.uniform(0, 0.4)), rng.uniform(0.92, 1.06))
        tc = shade(mixc(mid_c, tip_c, rng.uniform(0.4, 1)), rng.uniform(0.94, 1.06))
        ids = [obj.vertex(add(base, mul(across, -w)), rc, (0, 0), 0, n), obj.vertex(add(base, mul(across, w)), rc, (0, 0), 0, n),
               obj.vertex(tip, tc, (0, 0), rng.uniform(0.6, 0.95), n)]
        obj.tri('sway', *ids)
    head_col = (0.82, 0.75, 0.48) if dry else (0.6, 0.62, 0.38)
    for _ in range(seeds):
        a, r = rng.uniform(0, 2 * math.pi), radius * 0.6 * math.sqrt(rng.random())
        root = (math.cos(a) * r, -0.02, math.sin(a) * r)
        lean = mul(horizontal(rng.uniform(0, 2 * math.pi)), rng.uniform(0.05, 0.15))
        top = add(root, (lean[0], height * rng.uniform(1.15, 1.4), lean[2]))
        stem(obj, root, top, 0.005, mid_c, 0.6)
        spike(obj, top, add(top, mul(norm(sub(top, root)), height * 0.22)), 0.016, 3, head_col, 0.6, 0.7)
    return obj


def head_spots(rng, n, reach, low, high):
    """Where `n` flower heads stand in a clump: spread over a disc `reach` across, between `low` and `high` metres up."""
    return [(math.cos(a) * r, rng.uniform(low, high), math.sin(a) * r)
            for a, r in ((rng.uniform(0, 2 * math.pi), reach * math.sqrt(rng.random())) for _ in range(n))]


def thin_stem(obj, root, top, col, sway_top):
    """A stem as one thin triangle, from `root` to `top`."""
    across = norm(cross(sub(top, root), (0.3, 0, 1)))
    obj.tri('sway', obj.vertex(add(root, mul(across, -0.01)), col, (0, 0), 0, (0, 0.3, 1)),
            obj.vertex(add(root, mul(across, 0.01)), col, (0, 0), 0, (0, 0.3, 1)),
            obj.vertex(top, shade(col, 1.15), (0, 0), sway_top, (0, 0.3, 1)))


def daisies(rng):
    obj = OBJ()
    for (x, y, z) in head_spots(rng, 8, 0.28, 0.42, 0.66):
        top = (x, y, z)
        thin_stem(obj, (x * 0.4, -0.02, z * 0.4), top, STEM, 0.2)
        tilt = (rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3))
        # The rays, white in `paint` (a palette gives them white, cream or yellow), and the golden middle over them.
        disc(obj, add(top, (0, 0.006, 0)), rng.uniform(0.075, 0.09), 6, 'paint', (0.97, 0.96, 0.95), 0.2, tilt, -0.005, rng, rng.uniform(0, 1))
        disc(obj, add(top, (0, 0.016, 0)), 0.02, 3, 'sway', (0.93, 0.72, 0.1), 0.2, tilt, 0.004, None, rng.uniform(0, 1))
    foot_leaves(obj, rng, 3, 0.2, STEM)
    return obj


def poppies(rng):
    obj = OBJ()
    for (x, y, z) in head_spots(rng, 8, 0.26, 0.34, 0.6):
        top = (x, y, z)
        thin_stem(obj, (x * 0.4, -0.02, z * 0.4), top, STEM, 0.2)
        # An open cup of petals facing up (a poppy, a buttercup, a cornflower by its palette), its colour from `paint`.
        disc(obj, add(top, (0, 0.006, 0)), rng.uniform(0.085, 0.1), 6, 'paint', (0.97, 0.96, 0.95), 0.2,
             (rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35)), 0.035, rng, rng.uniform(0, 1))
    foot_leaves(obj, rng, 3, 0.2, STEM)
    return obj


def flower_spikes(rng):
    obj = OBJ()
    for (x, y, z) in head_spots(rng, 5, 0.2, 0.65, 0.95):
        start = (x * 0.95, y * 0.5, z * 0.95)
        thin_stem(obj, (x * 0.3, -0.02, z * 0.3), start, STEM, 0.15)
        # The spike: a tapering three-sided prism of flowers, its colour from `paint`.
        spike(obj, start, (x, y, z), rng.uniform(0.045, 0.055), 3, (0.95, 0.94, 0.93), 0.15, 0.35, mat='paint')
    foot_leaves(obj, rng, 3, 0.24, STEM)
    return obj


def umbels(rng):
    obj = OBJ()
    for (x, y, z) in head_spots(rng, 4, 0.22, 0.8, 1.1):
        top = (x, y, z)
        thin_stem(obj, (x * 0.2, -0.02, z * 0.2), top, STEM, 0.3)
        # A flat head of tiny flowers, slightly domed, white in `paint` (cream, or a yarrow's pink).
        disc(obj, add(top, (0, 0.01, 0)), rng.uniform(0.1, 0.13), 7, 'paint', (0.97, 0.96, 0.95), 0.3,
             (rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2)), -0.015, rng, rng.uniform(0, 1))
    foot_leaves(obj, rng, 3, 0.28, STEM)
    return obj


def fern(rng, fronds=8):
    obj = OBJ()
    base, tip_col = (0.24, 0.39, 0.15), (0.4, 0.54, 0.22)
    for i in range(fronds):
        a = 2 * math.pi * i / fronds + rng.uniform(-0.25, 0.25)
        d = horizontal(a)
        across_h = horizontal(a + math.pi / 2)
        L = rng.uniform(0.85, 1.05)
        rise = rng.uniform(1.25, 1.55)
        spine = []
        for t in (0.0, 0.35, 0.7, 1.0):
            out = L * (0.12 + 0.88 * t)
            up = rise * (1.6 * t - 1.25 * t * t) + 0.02
            spine.append(add(mul(d, out * (0.15 + 0.85 * t)), (0, up, 0)))
        # The frond rolled a little about its spine, so it's seen from the side as well as from above.
        roll = rng.uniform(0.35, 0.6) * (1 if i % 2 else -1)
        across = []
        normals = []
        for j in range(len(spine)):
            tang = norm(sub(spine[min(j + 1, 3)], spine[max(j - 1, 0)]))
            flat = norm(cross(tang, across_h))
            if flat[1] < 0:
                flat = mul(flat, -1)
            ac = norm(add(mul(across_h, math.cos(roll)), mul(flat, math.sin(roll))))
            across.append(ac)
            normals.append(norm(add(mul(d, 0.6), (0, 1, 0))))
        widths = [0.18, 0.5, 0.36, 0.0]
        widths = [x * rng.uniform(0.9, 1.1) for x in widths]
        cols = [shade(base, 0.8), base, mixc(base, tip_col, 0.6), tip_col]
        cols = [jitter(c, rng, 0.06, 0.03) for c in cols]
        weights = [0.0, 0.3, 0.65, 0.9]
        strip_card(obj, spine, widths, across, OPEN if i % 2 else NEEDLES, cols, weights, normals, rng)
    return obj


# --- The list -----------------------------------------------------------------------------------------------------

def seeded(name):
    return random.Random(f'bikar-forest-{name}')


def trees():
    """Each model's versions: (file suffix, builder, budget)."""
    out = {}
    def tree(name, plan_fn, levels):
        def build():
            made = []
            for suffix, fn, budget in levels:
                plan = plan_fn(seeded(name))
                made.append((suffix, fn(plan, seeded(name + suffix)), budget))
            return made
        out[name] = build
    # The forests' trees, their saplings and the snag are made by gen/trees.py.
    # The stump, grasses, ferns and flowers are made by gen/plants_rocks_plants.py.
    return out


TITLES = {
    'forest-pine': 'Scots pine (forest)', 'forest-spruce': 'Norway spruce (forest)', 'forest-beech': 'Beech (forest)',
    'forest-oak': 'Oak (forest)', 'sapling-spruce': 'Spruce sapling', 'sapling-beech': 'Beech sapling',
    'forest-snag': 'Dead standing trunk (snag)', 'stump': 'Tree stump', 'grass-tuft': 'Grass tuft', 'grass-tall': 'Tall grass',
    'flowers': 'Wild flowers', 'fern-clump': 'Fern clump', 'meadow-grass': 'Meadow grass', 'meadow-grass-tall': 'Meadow grass (tall)',
    'meadow-grass-dry': 'Meadow grass (dry)',
    'daisies': 'Ox-eye daisies', 'poppies': 'Poppies', 'flower-spikes': 'Flower spikes', 'umbels': 'Umbels (cow parsley)',
}


HEIGHTS = {
    'forest-pine': 26.0, 'forest-spruce': 30.0, 'forest-beech': 24.0, 'forest-oak': 20.0, 'sapling-spruce': 3.0,
    'sapling-beech': 3.0, 'forest-snag': 15.0, 'stump': 0.5, 'grass-tuft': 0.6, 'grass-tall': 1.0, 'flowers': 0.85,
    'fern-clump': 1.0, 'meadow-grass': 0.34, 'meadow-grass-tall': 0.6, 'meadow-grass-dry': 0.52,
    'daisies': 0.62, 'poppies': 0.6, 'flower-spikes': 0.95, 'umbels': 1.12,
}


def fit(obj, h):
    """Stretches or squashes the model upright (what's above its foot) so that it stands exactly `h` tall."""
    top = max(p[1] for p, _ in obj.v)
    k = h / top
    obj.v = [((p[0], p[1] * k if p[1] > 0 else p[1], p[2]), c) for p, c in obj.v]


def catalogue(counts):
    """Keeps the models' triangle counts in Base/models/catalog.json (Bikar Models' list) in step, line by line."""
    path = os.path.join(TREES, '..', 'catalog.json')
    lines = open(path).read().split('\n')
    for i, line in enumerate(lines):
        body = line.strip().rstrip(',')
        if not body.startswith('{'):
            continue
        entry = json.loads(body)
        if entry.get('id') in counts:
            entry['triangles'] = counts[entry['id']]
            lines[i] = line[:len(line) - len(line.lstrip())] + json.dumps(entry, ensure_ascii=False) + (',' if line.rstrip().endswith(',') else '')
    open(path, 'w').write('\n'.join(lines))


def main(names):
    built = trees()
    bad = False
    counts = {}
    for name in names:
        for suffix, obj, budget in built[name]():
            fit(obj, HEIGHTS[name])
            counts.setdefault(name, []).append(obj.triangles())
            n = obj.triangles()
            lo, hi = obj.bounds()
            path = os.path.join(TREES, name + suffix + '.obj')
            obj.write(path, f'{TITLES[name]} (base:{name}{suffix})')
            flag = '' if n <= budget else f'  OVER BUDGET ({budget})'
            bad = bad or n > budget
            print(f'{name + suffix + ".obj":28s} {n:4d} triangles  {hi[1]:6.2f} m tall, '
                  f'{hi[0] - lo[0]:5.2f} x {hi[2] - lo[2]:5.2f} m, foot at {lo[1]:+.2f}{flag}')
    catalogue(counts)
    if bad:
        sys.exit(1)


if __name__ == '__main__':
    main(sys.argv[1:] or list(trees()))
