#!/usr/bin/env python3
"""Bikar's trees, every level of each, into Content/Base/models/trees-and-plants.

    python3 Tools/models/gen/trees.py                # all of them
    python3 Tools/models/gen/trees.py birch olive    # some
    python3 Tools/models/gen/trees.py --hi           # only their Ultra versions
    python3 Tools/models/gen/trees.py --forms        # only the other trees of each kind (FORMS)

Plain Python, nothing to install; the same files every run. Each tree is planned once, after its species: a trunk with
its flare, limbs, and clumps of leaves at the limbs' ends. Then each level is drawn from the plan:

  .hi        Ultra: limbs branching to every sprig, a thousand and more small cards, ridged and rooted trunks
  (full)     the same limbs and clumps, one or a few cards a sprig
  .far       from 70 m: a card or two a clump
  .distant   from 240 m: a solid lump with the crown's outline

Each is fitted to a fixed size (SIZE), which maps' placements and the forests' heights rely on. Leaves are
cards of the world's leaf texture (`leaves`), wood sways (`sway`): AGENTS.md, "Materials the game draws its own way".
"""
import json, math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from trees_kit import *

TREES = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'Content', 'Base', 'models', 'trees-and-plants'))
HI, FULL, FAR, DISTANT = '.hi', '', '.far', '.distant'

# Height over the ground and mean spread (east-west and north-south), metres.
SIZE = {'broadleaf-tree': (6.24, 4.75), 'autumn-tree': (6.3, 4.45), 'birch': (7.63, 3.85), 'olive': (4.5, 4.75), 'willow': (6.25, 6.7),
        'poplar': (14.1, 3.8), 'cypress': (11.1, 2.55), 'pine': (7.7, 5.0), 'pine-snow': (7.7, 5.0), 'fir': (12.0, 5.2),
        'palm': (8.02, 6.55), 'palm-tall': (12.9, 5.1), 'dead-tree': (3.63, 1.45), 'cactus': (4.75, 1.55),
        'forest-beech': (24.0, 16.2), 'forest-oak': (20.0, 18.9), 'forest-pine': (26.0, 9.6), 'forest-spruce': (30.0, 8.4),
        'forest-snag': (15.0, 3.05), 'broadleaf-mid': (13.5, 11.8), 'broadleaf-tall': (22.5, 12.4), 'plane-tree': (22.0, 15.6), 'birch-tall': (18.0, 7.6), 'pine-tall': (22.0, 8.4), 'sapling-beech': (3.0, 2.7), 'sapling-spruce': (3.0, 2.1)}


# A few big cards show less than their size (their corners are clear): how much wider they stand than the crown, so it covers as much.
WIDER = {DISTANT: 1.17, ('willow', DISTANT): 1.27, ('forest-oak', DISTANT): 1.21, ('willow', FAR): 1.12, ('poplar', FAR): 1.14, ('cypress', FAR): 1.17, ('poplar', DISTANT): 1.08, ('cypress', DISTANT): 1.09,
         ('sapling-beech', FAR): .9, ('fir', DISTANT): .88, ('fir', FAR): .95, ('pine', DISTANT): .94, ('pine', FAR): 1.03, ('pine-snow', DISTANT): 1.02, ('pine-snow', FAR): 1.07, ('forest-spruce', FAR): 1.08, ('forest-spruce', DISTANT): 1.05}


def fit(obj, name, level):
    h, w = SIZE[name]; lo, hi = obj.bounds()
    w *= WIDER.get((name, level), WIDER.get(level, 1) if name in BROAD else 1)
    ky = h / hi[1]; kx = w / ((hi[0] - lo[0] + hi[2] - lo[2]) / 2)
    obj.v = [((p[0] * kx, p[1] * ky, p[2] * kx), c) for p, c in obj.v]
    obj.vn = [norm((n[0] / kx, n[1] / ky, n[2] / kx)) for n in obj.vn]
    return kx, ky


def swayer(y0, h, top=0.9, power=1.6):
    return lambda p: 0.0 if p[1] <= y0 else top * min(1.0, (p[1] - y0) / (h - y0)) ** power


# --- Bark ---------------------------------------------------------------------------------------------------------

def bark(low, high, h, foot=0.8, green=0.0):
    """Wood's colour: `low` at the foot to `high` in the crown, dirt at the foot, a bloom of algae on its north side."""
    def f(p, a):
        c = mix(low, high, p[1] / h * 1.3)
        c = shade(c, foot + (1 - foot) * clamp(p[1] / (0.12 * h)))
        c = shade(c, 0.95 + 0.07 * math.cos(3 * a + p[1] * 1.7))
        if green: c = mix(c, (0.36, 0.42, 0.24), green * clamp(-math.sin(a)) * clamp(1.2 - 2.5 * p[1] / h))
        return c
    return f


# --- Broad-crowned trees ------------------------------------------------------------------------------------------

def broad_plan(rng, s):
    """`s['clumps']`: (degrees round, out, height, radius, how high for its width), each on a limb from `s['fork']`."""
    h = s['h']; lx, lz = s.get('lean', (0, 0)); fork = s['fork']
    def axis(y):
        t = y / h
        return (lx * t * t * 1.6 + s.get('wave', 0.03) * h * 0.2 * math.sin(t * 6.0), y, lz * t * t * 1.6 + s.get('wave', 0.03) * h * 0.2 * math.sin(t * 4.3 + 1))
    clumps, limbs = [], []
    for i, (deg, out, y, r, k, *_) in enumerate(s['clumps']):
        a = math.radians(deg + rng.uniform(-9, 9)); b = axis(y)
        c = (b[0] + math.cos(a) * out, y, b[2] + math.sin(a) * out)
        clumps.append(Clump(c, r, k, i, rng.uniform(-1, 1)))
        f = fork[0] + (fork[1] - fork[0]) * clamp((y - s['clumps'][0][2]) / max(0.1, h * 0.3)) if out > 0.25 * s['w'] / 2 else fork[1]
        if s.get('scatter') and out > 0: f = min(fork[1], max(fork[0] * 0.8, f + s['scatter'] * h * (s['clumps'][i][5] if len(s['clumps'][i]) > 5 else 0)))
        if h > 10 and out > 0: f = min(fork[1], max(fork[0] * .85, f + ((i * .618034 + .3) % 1 - .5) * .5 * (fork[1] - fork[0])))      # never all from one height, as a hand's fingers
        start = axis(min(f, y - 0.1 * h)); end = add(c, (0, -r * k * 0.25, 0))
        side = flat(a + math.pi / 2); kink = min(s.get('kink', 0.08), .13) * length(sub(end, start))
        m1, m2 = lerp(start, end, 0.36), lerp(start, end, 0.7)
        rise = s.get('rise', 0.1) * length(sub(end, start))
        m1 = add(add(m1, mul(side, rng.uniform(-kink, kink))), (0, rise * s.get('steep', 0.7), 0)); m2 = add(add(m2, mul(side, rng.uniform(-kink, kink))), (0, rise * 0.3, 0))
        limbs.append([start, m1, m2, end])
    sp = []
    for c in clumps: sp += sprigs(c, s['sprigs'], rng, low=s.get('under', -0.7), size=s.get('sprig', 0.52))
    top = max(c.c[1] for c in clumps)
    trunk = [axis(-0.02 * h)] + [axis(fork[1] * t) for t in (0.06, 0.2, 0.45, 0.72, 1.0)]
    return {'axis': axis, 'clumps': clumps, 'limbs': limbs, 'sprigs': sp, 'trunk': trunk}


def shaded(wood, limb, most=.55):
    """A limb's bark, darker the further it runs into the leaves: its sunlit end would show through them as a bare stick."""
    a = limb[0]; l = max(.01, length(sub(limb[-1], a)))
    return lambda p, t: shade(wood(p, t), 1 - most * clamp((length(sub(p, a)) / l - .2) / .6))


def broad(plan, s, level, rng):
    o = OBJ(); h = s['h']; r = s['trunk']; wood = bark(*s['bark'], h, green=s.get('green', 0.0)) if 'paint' not in s else s['paint']
    solid = plan['clumps'] + ([Clump(add(mul(flat(.3 + k * 1.571), .27 * s['w']), (0, .42 * h, 0)), .19 * s['w'], 1.0) for k in range(4)] if 'curtain' in s else [])
    crown = Crown(plan['sprigs'] if level != DISTANT else solid, *s['leaf'], vary=s.get('vary', 0.05))
    w = swayer(s['fork'][0] * 0.9, h)
    flare = roots(0.055 * h, s.get('flare', 0.55), s.get('roots', 5), 0.7, s.get('ridges', 0.02))
    limb_r = s.get('limb', 0.42) * r
    trunk_wood = lambda p, a: shade(wood(p, a), 1 - .6 * clamp((p[1] - crown.lo + .06 * h) / (.3 * (crown.hi - crown.lo))))      # in the crown's shade
    q = lambda g: g.choices(s['quarters'][0], s['quarters'][1])[0]
    if level == DISTANT:
        # The crown's outline in the leaf picture: three cards crossed through its middle, two clumps off it to break the
        # outline and one lying flat for the view from above. The dense quarters only: the open one thins out to nothing here.
        cs = sorted(plan['clumps'], key=lambda c: -math.hypot(c.c[0] - crown.c[0], c.c[2] - crown.c[2])); mid = Clump(crown.c, crown.ry, 1, 0, 0); cy = (crown.lo + crown.hi) / 2; tall = crown.hi - crown.lo
        slim = tall > 2.6 * crown.rx and 'curtain' not in s      # one picture drawn out over so tall a crown is all streaks: two crossed pairs, one over the other, and one clump fewer
        for k in range(4 if slim else 3):
            y, up = (cy + (k // 2 - .5) * .46 * tall, k // 2) if slim else (cy, 0)
            card(o, (crown.c[0], y, crown.c[2]), flat(.35 + (k % 2 * 1.571 + up * .785 if slim else k * 1.047)), (0, 1, 0), crown.rx * (2.25 - .75 * up), tall * (.66 if slim else 1.12), (DENSE, BUSH)[k % 2], crown.light(mid, rng), w, crown.out(mid), rng)
        for k, c in enumerate((cs[0], cs[min(3, len(cs) - 1)])[:1 if s.get('few') or slim else 2] if 'curtain' not in s else [Clump(add(x.c, (0, -.10 * tall, 0)), x.r * 1.9, 1.0) for x in (solid[-4], solid[-2])]):
            card(o, c.c, add(flat(1.0 + k * 1.571), (0, .3, 0)), (0, 1, 0), c.r * 2.5, c.r * 2.3, (BUSH, DENSE)[k], crown.light(c, rng), w, crown.out(c), rng)
        card(o, (crown.c[0], cy + tall * .1, crown.c[2]), (.12, 1, .08), (1, 0, .3), crown.rx * 2.1, crown.rx * 2.1, DENSE, crown.light(mid, rng), w, crown.out(mid), rng)
        blades(o, plan['axis'](0), plan['axis'](crown.lo + .45 * tall), r * 1.05, shade(wood((0, h * .2, 0), 0), .9), w, 1 if s.get('few') else 2)
        return o
    if level == FAR:
        tube(o, [plan['axis'](-0.02 * h), plan['axis'](crown.lo + .42 * (crown.hi - crown.lo))], [r * 1.12, r * .22], 3, lambda p, a: trunk_wood((p[0], max(p[1], .2 * h), p[2]), a), w)      # thin by its open end, up in the crown
        for i in s.get('farlimbs', ()): a, c = plan['limbs'][i][0], plan['clumps'][i].c; tube(o, [a, c], [limb_r, limb_r * .3], 3, shaded(wood, [a, c]), w, point=True)
        if s.get('far2'):       # a round crown: each clump a card facing out of the tree and one across it, so it has its width from any side;
            # nearly upright, or a rider below sees the near ones edge on, as spikes
            top = max(plan['clumps'], key=lambda c: c.c[1]); q = s.get('farquarter', DENSE)
            for i, c in enumerate(plan['clumps']):
                d = sub(c.c, crown.c); a = math.atan2(d[2], d[0]); up = c.c[1] - crown.lo > .55 * (crown.hi - crown.lo)
                for k, t in enumerate((a + s.get('farturn', .3), a + s.get('farturn', .3) + 1.571) if c is not top else (.4, 1.971)):
                    tip = (0, .12 if k == 0 else 0, 0); z = c.r * (2.5 if c is top else 2.75 if up else 2.6)
                    p = c.c if c is top else add(c.c, mul((d[0], 0, d[2]), .16 if up else -.10 * (k == 0)))      # the shoulders out, so it's a dome and not a cone
                    card(o, p, add(flat(t), tip), (0, 1, 0), z * (1.12 if k == 0 and not up else 1), z * (.5 + .5 * c.k), q, crown.light(c, rng), w, crown.out(c, 0.45), rng)
        else:
            for i, c in enumerate(plan['clumps']):
                f = norm(add(flat(1.25 * i), (0, 0.3, 0)))
                card(o, c.c, f, (0, 1, 0), c.r * 2.6, c.r * 2.6 * (0.5 + 0.5 * c.k), s.get('farquarter', DENSE), crown.light(c, rng), w, crown.out(c, 0.45), rng)
        if not s.get('far2') and 'curtain' not in s:     # the crown's middle, two big cards crossed, so it's whole from any side
            mid = Clump(crown.c, crown.ry, 1, 0, 0)
            for k in range(2): card(o, add(crown.c, (0, crown.ry * .1, 0)), flat(.5 + k * 1.571), (0, 1, 0), crown.rx * 1.75, crown.ry * 2.15, s.get('farquarter', DENSE), crown.light(mid, rng), w, crown.out(mid, .3), rng)
        curtains(o, plan, s, level, rng, crown, w)
        return o
    hi = level == HI
    lead = max(range(len(plan['clumps'])), key=lambda i: plan['clumps'][i].c[1])      # the full trunk's own top narrows to a point on its way to the highest clump: further, and it's a pole up the crown's middle
    if hi: trunk = [plan['axis'](t * s['fork'][1]) for t in (-0.03, 0.015, 0.05, 0.1, 0.17, 0.27, 0.4, 0.53, 0.66, 0.78, 0.9, 1.0)]
    elif h > 10: trunk = [planted(plan['axis'], s['fork'][0])(y) for y in FOOT + tuple(t * s['fork'][1] for t in s.get('trunk_rings', (0.5, 1.0)))]
    else: trunk = [plan['axis'](t * s['fork'][1]) for t in s.get('trunk_rings', (-0.03, 0.1, 0.5, 1.0))]
    rr = [r * (1 - (1 - s.get('taper', 0.68)) * clamp(p[1] / s['fork'][1])) for p in trunk]
    if hi: tube(o, trunk, rr, 14, trunk_wood, w, shape=flare, cap=True)
    else: tube(o, trunk + [lerp(trunk[-1], plan['limbs'][lead][-1], .55)], rr + [0], s.get('sides', 5), trunk_wood, w, shape=footed(s) if h > 10 else roots(0.055 * h, s.get('flare', 0.55) * 1.1, 1, 0), point=True)
    for i, (l, c) in enumerate(zip(plan['limbs'], plan['clumps'])):
        k = clamp(c.r / max(x.r for x in plan['clumps']), 0.55, 1) * s.get('heavy', {}).get(i, 1)
        dark = shaded(wood, l)
        if hi:
            pts = smooth(l, 8); tube(o, pts, [limb_r * k * (1 - 0.8 * j / 7) for j in range(8)], 7, dark, w, point=True)
            for sp in plan['sprigs']:
                if sp.limb != i: continue
                e = sub(sp.c, pts[-1]); j = 4 if dot(e, sub(pts[-1], pts[3])) < 0 else 5
                j = min(j + rng.randrange(0, 2), 6)
                m = add(lerp(pts[j], sp.c, 0.5), (rng.uniform(-.1, .1) * c.r, 0.08 * c.r, rng.uniform(-.1, .1) * c.r))
                tube(o, [pts[j], m, sp.c], [limb_r * k * 0.34, limb_r * k * 0.2, 0], 3, dark, w, point=True)
        elif i in s.get('fulllimbs', range(9)) and i != lead:
            if s.get('limb2') and h > 10:      # a bend on its way out, and two branches from it into the leaves, one of them low
                t = limb_r * k; tube(o, l, [t, t * .74, t * .44, 0], s.get('limb_sides', 3), dark, w, point=True)
                own = sorted((x for x in plan['sprigs'] if x.limb == i), key=lambda x: x.c[1])
                for x, j, g in ((own[0], 1, .42), (own[len(own) // 2], 2, .36)) if own and s.get('twigs', True) else ():
                    m = l[j]; tube(o, [m, x.c], [t * g, 0], 3, shaded(wood, [m, x.c], .6), w, point=True)
            else: tube(o, [l[0], l[2], l[3]] if s.get('limb2') else [l[0], l[3]], [limb_r * k, limb_r * k * .6, 0] if s.get('limb2') else [limb_r * k, 0], s.get('limb_sides', 3), dark, w, point=True)
    up = s.get('up')
    if hi: leaves(o, crown, plan['sprigs'], s['cards'][1], s['size'][1] * .88, q, w, rng, up=up, spread=0.8, tilt=1.15, aspect=s.get('aspect', 1), stand=.4)
    else: leaves(o, crown, plan['sprigs'], s['cards'][0], s['size'][0] * .88, q, w, rng, up=up, aspect=s.get('aspect', 1), tilt=s.get('tilt', 0.45), uneven=s.get('uneven', .15), stand=.4)
    curtains(o, plan, s, level, rng, crown, w)
    if not hi and h > 10: litter(o, r * (1 + .8 * s.get('foot', .5)), rng)
    return o


# A big tree's foot in the full version, metres: buried for the downhill side of a slope, its roots spread at the ground and
# gone by 1.2 m. Four roots on eight sides; on seven, three uneven ones. `foot`, how far they spread, keeps each tree's
# foot within a small radius: trees stand close to roads and walls.
FOOT = (-0.9, 0.0, 0.35, 1.2)
def footed(s): return roots(0.45, s['foot'], 4 if s.get('sides', 5) == 8 else 3, math.pi if s.get('sides', 5) == 8 else 5.5)
def litter(o, spread, rng):
    """Long grass a mower can't reach, three cards of it round the foot, dark at the root: the trunk stands in the ground, not on it."""
    for k in range(3):
        a = .5 + k * 2.094 + rng.uniform(-.3, .3); w = rng.uniform(1.0, 1.35); hh = w * .42; c = mul(flat(a), spread); low = o.faces['leaves']; n = len(low)
        card(o, (c[0], hh * .5 - .16, c[2]), flat(a), (0, 1, 0), w, hh, (k % 2, 0), lambda p: (.30, .36, .17), lambda p: 0.1, lambda p: (0, 1, 0), rng)
        o.faces['leaves-grass'] += low[n:]; del low[n:]


def planted(axis, to):
    """The trunk's middle, brought over the tree's origin at the ground and back to its own line `to` metres up."""
    def f(y): p = axis(y); k = clamp(y / to); return (p[0] * k, y, p[2] * k)
    return f


def curtains(o, plan, s, level, rng, crown, w):
    """A willow's hanging shoots: narrow sprays, lit side up, from the crown's rim nearly to the ground."""
    if 'curtain' not in s: return
    n = s['curtain'][{HI: 0, FULL: 1, FAR: 2}[level]]
    for i in range(n):
        a = i * GOLDEN + rng.uniform(-0.15, 0.15)      # evenly round, each under the clump nearest
        c = max(plan['clumps'][1:], key=lambda c: c.c[0] * math.cos(a) + c.c[2] * math.sin(a))
        ring = rng.uniform(0.4, 1.0) if level == HI else (0.9, 0.74, 0.98, 0.55)[i % 4]
        d = flat(a); reach = crown.rx * ring * (0.90 + 0.08 * math.sin(5 * a) if level == HI else 0.92)
        x, z = crown.c[0] + d[0] * reach, crown.c[2] + d[2] * reach
        top = c.c[1] + c.r * (0.95 - 0.6 * ring ** 2) + rng.uniform(-0.45, 0.25)
        foot = {HI: 0.35 + 2.7 * rng.random() ** 1.6, FULL: 0.4 + 1.9 * rng.random() ** 1.5, FAR: 0.9}[level] + (1 - ring) * 1.3
        wd = {HI: rng.uniform(0.32, 0.55), FULL: rng.uniform(1.0, 1.3), FAR: 2.0}[level]; q = rng.choice((DENSE, BUSH) if level != HI else (DENSE, BUSH, OPEN))
        top += 0.12 * (top - foot); foot -= 0.1 * (top - foot)
        p = (x, (top + foot) / 2, z); f = add(flat(a + rng.uniform(-1.0, 1.0)), (0, 0.1, 0)); hh = top - foot
        lit = 0.80 + 0.2 * ring; base = crown.light(Clump(p, hh / 2, 1, 0, c.hue), rng)
        light = lambda q, base=base, lit=lit: shade(base(q), lit * (0.86 + 0.2 * clamp((q[1] - foot) / hh)))
        nrm = lambda q, a=a: add(flat(a), (0, 0.45, 0))
        if level == HI:
            spine = [(x - d[0] * .12, top, z - d[2] * .12), (x + d[0] * .1, top - .35 * hh, z + d[2] * .1), (x + d[0] * .02, foot, z + d[2] * .02)]
            frond(o, spine[::-1], [wd * .9, wd * 1.05, wd], norm(cross((0, 1, 0), f)), q, light, w, nrm, rng)
        else: card(o, p, f, (0, 1, 0), wd, hh, q, light, w, nrm, rng)


LEAF = {  # (the colour, sunlit, in the crown's shade), sRGB
    'broadleaf-tree': ((0.27, 0.37, 0.16), (0.41, 0.49, 0.22), (0.13, 0.20, 0.09)), 'birch': ((0.38, 0.46, 0.20), (0.53, 0.58, 0.28), (0.20, 0.27, 0.11)),
    'autumn-tree': ((0.53, 0.31, 0.13), (0.68, 0.47, 0.19), (0.29, 0.15, 0.08)), 'olive': ((0.38, 0.42, 0.31), (0.56, 0.59, 0.46), (0.19, 0.22, 0.15)),
    'willow': ((0.35, 0.43, 0.22), (0.49, 0.55, 0.30), (0.19, 0.25, 0.11)), 'poplar': ((0.27, 0.36, 0.16), (0.39, 0.47, 0.22), (0.14, 0.21, 0.09)),
    'beech': ((0.27, 0.37, 0.17), (0.40, 0.48, 0.23), (0.13, 0.20, 0.08)), 'oak': ((0.27, 0.35, 0.15), (0.41, 0.47, 0.22), (0.12, 0.17, 0.07)),
    'cypress': ((0.16, 0.24, 0.13), (0.27, 0.36, 0.19), (0.07, 0.12, 0.06)), 'fir': ((0.17, 0.28, 0.19), (0.29, 0.41, 0.27), (0.07, 0.13, 0.09)),
    'pine': ((0.23, 0.32, 0.18), (0.38, 0.46, 0.26), (0.10, 0.16, 0.09)), 'spruce': ((0.17, 0.26, 0.15), (0.29, 0.38, 0.21), (0.07, 0.12, 0.07)),
}
# How rich each species' greens are, and which way they lean (red, green, blue): spring-bright beech, deep oak and cypress,
# blue-green spruce and fir, silver olive. By day a tree is a colour, not a grey.
RICH = {'broadleaf-tree': (1.25, (.98, 1.07, .92)), 'birch': (1.18, (1.02, 1.06, .88)), 'autumn-tree': (1.12, (1.05, 1.0, .92)), 'olive': (1.13, (.99, 1.03, 1.0)),
        'willow': (1.20, (1.03, 1.08, .88)), 'poplar': (1.23, (1.0, 1.09, .90)), 'beech': (1.27, (1.02, 1.12, .88)), 'oak': (1.22, (1.03, 1.04, .86)),
        'cypress': (1.26, (.88, 1.06, .98)), 'fir': (1.23, (.92, 1.06, .99)), 'pine': (1.22, (.98, 1.07, .94)), 'spruce': (1.23, (.90, 1.05, .98)), 'plane': (1.23, (1.02, 1.08, .90))}
def rich(kind, tones):
    k, hue = RICH[kind]; k = 1 + (k - 1) * .35; hue = (hue[0], hue[1], hue[2] * 1.14 if hue[2] < .95 else hue[2])
    def one(c): y = .3 * c[0] + .59 * c[1] + .11 * c[2]; return tuple(round(clamp((y + (x - y) * k) * h, .03, 1), 3) for x, h in zip(c, hue))
    return tuple(one(c) for c in tones)
def tones(kind, three):
    """A crown's three greens: its own in the middle, sunlit not far above it, for the light does the rest, and in the shade a
    deeper green, never a black one."""
    own, sun, shadow = three; return rich(kind, (own, mix(own, sun, .95), mix(shadow, own, .24)))
LEAF = {k: tones(k, v) for k, v in LEAF.items()}
OAK_BARK, BROWN, GREY = ((0.36, 0.31, 0.25), (0.44, 0.38, 0.31)), ((0.33, 0.25, 0.19), (0.40, 0.31, 0.24)), ((0.50, 0.48, 0.44), (0.58, 0.56, 0.51))


def birch_bark(h):
    """White, black and cracked at the foot, dark scars where branches left it, its branches brown."""
    def f(p, a):
        t = p[1] / h; r = math.hypot(p[0], p[2])
        c = mix((0.80, 0.78, 0.72), (0.86, 0.84, 0.79), t)
        c = mix((0.20, 0.18, 0.16), c, clamp(t / 0.07) * (0.7 + 0.3 * math.cos(3 * a)) + clamp((t - 0.05) * 9))
        if math.sin(p[1] * 7.3 + 2.1 * a) > 0.93: c = shade(c, 0.45)
        return mix(c, (0.38, 0.29, 0.24), clamp((r - 0.35) * 1.6))
    return f


BROAD = {
    'broadleaf-tree': dict(h=6.24, w=4.75, trunk=0.2, bark=OAK_BARK, green=0.25, fork=(1.55, 2.6), lean=(0.1, -0.08), limb=0.5, sprigs=7, fulllimbs=(0, 1, 2, 3), leaf=LEAF['broadleaf-tree'],
        clumps=[(20, 1.35, 3.0, 1.0, .8), (100, 1.4, 3.35, 1.05, .8), (170, 1.3, 2.85, .95, .8), (245, 1.4, 3.3, 1.05, .8), (315, 1.35, 3.6, 1.0, .85), (60, .5, 4.6, 1.3, .9), (215, .5, 4.7, 1.3, .9)],
        quarters=((DENSE, BUSH), (3, 1)), cards=(2.55, 27), size=(1.92, 1.2), uneven=.30, tilt=.45, sides=6),
    'birch': dict(h=7.63, w=3.85, trunk=0.115, paint=birch_bark(7.63), fork=(2.4, 5.4), lean=(0.3, 0.15), wave=0.06, taper=0.4, limb=0.36, flare=0.35, sprigs=6, sprig=0.5, fulllimbs=(0, 1, 2, 3), under=-0.9, leaf=LEAF['birch'],
        clumps=[(30, .95, 3.45, .9, 1.1), (150, .85, 3.75, 1.0, 1.15), (265, .95, 4.05, .95, 1.15), (80, .7, 4.75, 1.05, 1.1), (205, .75, 5.05, .95, 1.15), (320, .55, 5.6, .95, 1.15), (100, .15, 6.35, .85, 1.4)],
        quarters=((OPEN, DENSE), (1, 1)), cards=(2.05, 27), size=(2.3, 1.2), limb2=True, sides=7, up=lambda d, g: (d[0] * .5, 1, d[2] * .5), aspect=1.15),
    'olive': dict(h=4.5, w=4.75, trunk=0.3, bark=((0.42, 0.38, 0.31), (0.50, 0.46, 0.39)), fork=(0.95, 1.55), lean=(0.35, -0.25), wave=0.16, kink=0.22, limb=0.5, flare=0.6, roots=4, ridges=0.12, sprigs=7, fulllimbs=(0, 1, 2, 3, 4), sides=6, leaf=LEAF['olive'],
        clumps=[(10, 1.45, 2.55, .85, .72), (85, 1.4, 2.8, .88, .72), (160, 1.5, 2.5, .85, .72), (235, 1.35, 2.85, .9, .72), (305, 1.4, 2.65, .85, .72), (45, .55, 3.6, .92, .75), (220, .5, 3.55, .9, .75)],
        quarters=((OPEN, BUSH), (2, 1)), cards=(1.0, 27), size=(2.9, 1.08), rings=((0.2, 0.9), (0.6, 0.95))),
    'willow': dict(h=6.25, w=6.7, trunk=0.33, bark=BROWN, green=0.2, fork=(1.6, 2.5), lean=(-0.3, 0.2), limb=0.5, ridges=0.05, sprigs=5, under=-0.2, kink=0.14, fulllimbs=(1, 2, 3, 4, 5), leaf=LEAF['willow'],
        clumps=[(0, .1, 5.1, 1.3, .8), (20, 1.6, 4.55, 1.3, .8), (92, 1.75, 4.25, 1.2, .8), (165, 1.55, 4.75, 1.3, .8), (235, 1.75, 4.2, 1.2, .8), (308, 1.6, 4.6, 1.25, .8)],
        quarters=((DENSE, OPEN), (2, 1)), cards=(1.5, 24), size=(2.4, 1.1), limb2=True, sides=7, curtain=(560, 66, 10), rings=((0.1, 0.8), (0.62, 1.0))),
}
BROAD['autumn-tree'] = dict(BROAD['broadleaf-tree'], h=6.3, w=4.45, leaf=LEAF['autumn-tree'], bark=BROWN, vary=0.075, lean=(-0.12, 0.1),
        clumps=[(95, 1.3, 2.95, 1.0, .82), (172, 1.35, 3.35, 1.05, .82), (243, 1.25, 2.9, .98, .82), (318, 1.35, 3.25, 1.05, .82), (28, 1.3, 3.5, 1.0, .85), (135, .72, 4.15, 1.4, .92), (290, .62, 4.6, 1.38, .95)])

# The forests' trees: grown close, so tall trunks under their crowns. More clumps, more cards.
BROAD['forest-beech'] = dict(farturn=.75, h=24, w=16.2, trunk=0.42, bark=GREY, green=0.4, fork=(7.5, 13), lean=(0.4, 0.3), wave=0.02, limb=0.55, taper=0.62, flare=0.75, foot=.54, ridges=0.0, rise=0.14, sprigs=11, sides=8, limb_sides=5, limb2=True, leaf=LEAF['beech'],
        clumps=[(10, 4.6, 13.2, 3.0, .7), (75, 4.5, 14.6, 3.1, .7), (140, 4.7, 13.0, 3.0, .7), (205, 4.5, 14.9, 3.1, .7), (268, 4.7, 13.4, 3.0, .7), (330, 4.5, 15.0, 3.0, .7), (40, 2.9, 18.2, 3.1, .75), (160, 2.9, 18.6, 3.1, .75), (285, 2.9, 18.0, 3.1, .75), (100, .5, 21.0, 3.0, .85)],
        quarters=((DENSE, OPEN), (4, 1)), cards=(2.71, 13), size=(1.94, .95), farlimbs=(0, 2, 4), far2=True)
BROAD['forest-oak'] = dict(farturn=.75, h=20, w=18.9, trunk=0.56, bark=OAK_BARK, green=0.35, fork=(4.6, 8.0), lean=(0.3, -0.3), wave=0.05, kink=0.2, limb=0.52, taper=0.78, flare=0.7, foot=.6, roots=6, ridges=0.05, rise=0.1, sprigs=11, sides=8, limb_sides=5, limb2=True, leaf=LEAF['oak'],
        clumps=[(0, 6.1, 9.6, 3.0, .72), (62, 5.9, 10.8, 3.1, .72), (120, 6.2, 9.2, 2.9, .72), (182, 5.8, 10.9, 3.1, .72), (240, 6.2, 9.5, 3.0, .72), (300, 5.9, 10.6, 3.1, .72), (30, 3.4, 14.2, 3.2, .78), (150, 3.4, 14.6, 3.2, .78), (270, 3.3, 14.0, 3.2, .78), (80, .6, 16.9, 3.3, .85)],
        quarters=((DENSE, BUSH), (2, 1)), cards=(2.71, 13), size=(1.94, .95), farlimbs=(0, 1, 2, 3, 4, 5), far2=True)
BROAD['sapling-beech'] = dict(h=3.0, w=2.7, trunk=0.035, bark=GREY, fork=(0.7, 2.3), lean=(0.15, 0.1), wave=0.05, limb=0.5, taper=0.4, flare=0.3, sprigs=6, under=-0.6, leaf=LEAF['beech'], sides=4,
        clumps=[(20, .8, 1.25, .48, .6), (140, .82, 1.4, .5, .6), (262, .8, 1.6, .5, .6), (75, .6, 1.95, .5, .65), (200, .55, 2.1, .5, .65), (330, .4, 2.35, .48, .7), (0, .05, 2.65, .42, .85)],
        quarters=((DENSE, OPEN), (2, 1)), cards=(2.9, 9), size=(1.7, 1.5), uneven=.38, tilt=.8)


# --- Columns: cypress and Lombardy poplar -------------------------------------------------------------------------

def column(s, level, rng):
    """A tall narrow tree: a skin of upright sprays over a spindle `s['girth'](t)` (0 at the crown's foot, 1 its top)."""
    o = OBJ(); h, foot = s['h'], s['foot']; w = swayer(h * 0.12, h, 0.8, 1.4); wood = bark(*s['bark'], h)
    girth = lambda t: s['r'] * s['girth'](t)
    # A little wander, and shoots standing proud of the outline.
    bulge = lambda a, t: 1 + 0.13 * math.sin(2 * a + 9 * t) + 0.08 * math.sin(3 * a - 15 * t + 1)
    at = lambda a, t, k: (math.cos(a) * girth(t) * bulge(a, t) * k, foot + (h - foot) * t, math.sin(a) * girth(t) * bulge(a, t) * k)
    crown = Crown([Clump(at(0, t, 0), max(0.2, girth(t)), 1) for t in (0.1, 0.35, 0.6, 0.85)], *s['leaf'], vary=0.05)
    def light(k):
        j = 1 + rng.uniform(-0.09, 0.09)
        def f(p):
            t = clamp((p[1] - foot) / (h - foot)); d = math.hypot(p[0], p[2]) / max(0.15, girth(t))
            x = 0.62 * clamp(d) ** 1.6 * k + 0.25 * t
            return shade(mix(s['leaf'][2], s['leaf'][0], x * 2) if x < 0.5 else mix(s['leaf'][0], s['leaf'][1], x * 2 - 1), j)
        return f
    nrm = lambda p: add(norm((p[0], 0, p[2])), (0, 0.4, 0))
    if level == DISTANT:
        lo = foot * .5; m = (h - lo)
        for k in range(2):
            card(o, (0, lo + m * .31, 0), flat(.4 + k * 1.571), (0, 1, 0), girth(.3) * 2.6, m * .66, (BUSH, DENSE)[k], light(1.05), w, nrm, rng)
            card(o, (0, h - m * .29, 0), flat(1.1 + k * 1.571), (0, 1, 0), girth(.58) * 2.9, m * .58, NEEDLES, light(1.05), w, nrm, rng)
        blades(o, (0, 0, 0), (0, foot + 1.5, 0), s['trunk'], s['bark'][0], w, 1)
        return o
    if level == FAR:
        tube(o, [(0, -.1, 0), (0, foot + 1.2, 0)], [s['trunk'] * 1.2, s['trunk']], 3, wood, w)
        for k in range(8):
            t = (0.2, 0.2, 0.42, 0.42, 0.62, 0.62, 0.82, 0.82)[k]; a = 0.3 + k * 1.571 + (k // 2) * 0.5
            c = at(a, t, 0.08); hh = (h - foot) * (0.42 if t < .8 else .36)
            card(o, c, flat(a), (0, 1, 0), girth(t) * (2.5 if t < .8 else 2.9), hh * 1.02, BUSH if t < .8 else NEEDLES, light(1.05), w, nrm, rng)
        return o
    hi = level == HI
    tube(o, [(0, y, 0) for y in ((-.15, .05, .3, .8, foot + 1, h * .4, h * .9) if hi else (-.12, foot + 1.4))], [s['trunk'] * k for k in ((1.35, 1.2, 1.05, 1, .9, .6, .1) if hi else (1.25, .9))],
         12 if hi else 4, wood, w, shape=roots(.35, .5, 5, .3, .04) if hi else None)
    if hi and s.get('limbs'):       # a poplar's limbs run up inside it, nearly upright
        for i in range(s['limbs']):
            t = 0.02 + 0.72 * i / s['limbs']; a = i * GOLDEN; b = at(a, t, 0); e = at(a, min(.97, t + .2), .85); m = at(a, t + .07, .6)
            tube(o, smooth([b, m, e], 5), [s['trunk'] * .32 * (1.1 - t), 0], 4, wood, w, point=True)
    if not hi:
        tiers = s['tiers']
        for j in range(tiers):
            t = (j + .42) / tiers; g = max(girth(t - .06), girth(t)); hh = (h - foot) / tiers * 1.95
            for i in range(4):
                a = i * 1.571 + j * .785 + rng.uniform(-.2, .2); y = min(foot + (h - foot) * t, h - hh * .46)
                d = flat(a); c = add((0, y + rng.uniform(-.1, .1) * hh, 0), mul(d, g * .42))
                card(o, c, add(d, (0, .12, 0)), (0, 1, 0), g * 2.15 * rng.uniform(.88, 1.08), hh, (BUSH, DENSE)[(i + j) % 2], light(1.05), w, nrm, rng, .07)
        hh = (h - foot) * .24
        for k in range(2): card(o, (0, h - hh / 2, 0), flat(k * 1.571 + .4), (0, 1, 0), s['r'] * .85, hh, NEEDLES if s['foot'] < 1 else DENSE, light(1.1), w, nrm, rng)
        return o
    n = s['cards'][1]
    for i in range(n):
        t = ((i + 0.5) / n); t = t ** s.get('pack', 0.85) * 0.97; a = i * GOLDEN + rng.uniform(-.2, .2)
        inner = hi and i % 5 == 0
        k = (0.45 if inner else rng.uniform(.7, .98)) if hi else 0.5
        c = at(a, t, k)
        wd, hh = s['spray'][1 if hi else 0]; sm = 0.5 + 0.5 * min(1, 1.5 * s['girth'](t)); wd *= sm * rng.uniform(.85, 1.15); hh *= sm * rng.uniform(.85, 1.2)
        c = (c[0], min(c[1], h - hh * .5), c[2])
        q = rng.choices(s['quarters'][0], s['quarters'][1])[0]
        lean = -s.get('lean', .12); d = flat(a + (rng.uniform(-1.05, 1.05) if hi else (1.25 if i % 2 else .1)))
        card(o, c, add(d, (0, rng.uniform(-.25, .55), 0)), add((0, 1, 0), mul(flat(a), .15)), wd, hh, q, light(1.12 if not inner else .5), w, nrm, rng, .06)
    for k in range(3 if hi else 2):
        hh = s['spray'][0][1] * (.8 if hi else 1.1); card(o, (0, h - hh / 2, 0), flat(k * math.pi / (3 if hi else 2) + .4), (0, 1, 0), s['r'] * .8, hh, NEEDLES, light(1.1), w, nrm, rng)
    return o


COLUMN = {
    'cypress': dict(h=11.1, foot=0.35, r=1.15, trunk=0.17, bark=((0.36, 0.29, 0.23), (0.40, 0.32, 0.26)), leaf=LEAF['cypress'], girth=lambda t: (min(1, .55 + 2.2 * t) * (1 - clamp((t - .22) / .78) ** 1.55)) + .03,
        tiers=11, cards=(0, 1900), spray=((2.1, 3.3), (.40, .95)), quarters=((BUSH, NEEDLES, DENSE), (4, 1, 3)), pack=.95),
    'poplar': dict(h=14.1, foot=1.3, r=1.65, trunk=0.2, bark=((0.40, 0.36, 0.30), (0.46, 0.42, 0.36)), leaf=LEAF['poplar'], girth=lambda t: min(1, .5 + 2.4 * t) * (1 - clamp((t - .3) / .7) ** 1.9) + .04,
        tiers=10, cards=(0, 1750), spray=((3.1, 4.4), (.56, 1.15)), quarters=((DENSE, BUSH, OPEN), (3, 1, 1)), limbs=34, pack=.9),
}


# --- Conifers with boughs: fir, pine, spruces ---------------------------------------------------------------------

def boughs(s, rng, hi):
    """Every bough: (height on the trunk, direction, length, droop). Set in a spiral, not in floors, so the tree isn't a
    stack of plates; shorter below where the shade kills them, and uneven."""
    h, y0 = s['h'], s['bare']; out = []; n = s['boughs']; pack = s.get('packs', (1.25, 1.25))[hi]
    for i in range(n):
        t = ((i + .5) / n) ** pack; y = y0 + (h * s.get('last', .955) - y0) * t
        if s.get('whorl'): y = y0 + round((y - y0) / s['whorl']) * s['whorl'] + rng.uniform(-.07, .07) * s['whorl']
        r = s['r'] * s['profile'](t) * rng.uniform(.84, 1.1)
        out.append((y, i * GOLDEN + rng.uniform(-.25, .25), max(r, (.004 if s.get('forest') else .028) * h), s['droop'] + (s['lift'] - s['droop']) * t))
    return out


def conifer(plan, s, level, rng):
    """`s['droop']` and `s['lift']`: how far a bough's tip falls (or rises, positive) for its length, at the foot and top."""
    o = OBJ(); h, y0 = s['h'], s['bare']; w = swayer(h * .25, h, .8, 1.5); wood = bark(*s['bark'], h, green=.15); snow = s.get('snow')
    L = s['leaf']; f = s['foliage']
    def light(k, white=0.0):
        j, hue = 1 + rng.uniform(-.1, .1), rng.uniform(-.04, .04)
        def col(p):
            t = clamp((p[1] - y0) / (h - y0)); d = clamp(math.hypot(p[0], p[2]) / (s['r'] * max(.12, s['profile'](t))))
            x = (.70 * d ** 1.2 + .18 * t) * k
            c = mix(L[2], L[0], x * 2) if x < .5 else mix(L[0], L[1], x * 2 - 1)
            c = shade((c[0] * (1 + hue), c[1], c[2] * (1 - hue)), j)
            return mix(c, shade((.90, .935, .97), .80 + .2 * d), white * clamp(.35 + d)) if white else c
        return col
    nrm = lambda p: add(norm((p[0], 0, p[2])), (0, .55, 0))
    def heart(white):       # the dark inside of the tree, seen between its boughs
        c = mix(mix(L[2], L[0], .5 + .5 * s.get('longer', 0)), (.62, .68, .72), white); return lambda p: mix(shade(c, .85 + .3 * clamp((p[1] - y0) / (h - y0))), (.86, .90, .94), white * 1.6 * clamp((p[1] - y0) / (h - y0)) ** 2)
    if level == DISTANT:
        lo = y0 * .82
        for k in range(3): card(o, (0, (lo + h) / 2, 0), flat(.3 + k * 1.047), (0, 1, 0), s['r'] * s['farcards'][1], h - lo, NEEDLES, light(.95, .55 * bool(snow)), w, nrm, rng)
        if s.get('forest'):      # so tall that one picture draws out thin: a second pair fills its lower half
            for k in range(2): card(o, (0, lo + .30 * (h - lo), 0), flat(.8 + k * 1.571), (0, 1, 0), s['r'] * 2.0, .62 * (h - lo), NEEDLES, light(.8, 0), w, nrm, rng)
        blades(o, (0, -.03 * h, 0), (0, y0 + .12 * h, 0), s['trunk'] * 1.1, s['bark'][0], w, 1)
        return o
    if level == FAR:
        tube(o, [(0, -.1, 0), (0, y0 + .15 * h, 0)], [s['trunk'] * 1.2, s['trunk'] * .8], 3, wood, w)
        m, wide = s['farcards']
        for k in range(2):      # the whole tree seen from the side: the needle picture is itself a stepped cone
            c = (0, (y0 * .82 + h) / 2, 0); card(o, c, flat(.3 + k * math.pi / 2), (0, 1, 0), s['r'] * wide, h - y0 * .82, NEEDLES, light(.72, .42 * bool(snow)), w, nrm, rng)
        for i in range(m):
            t = .06 + .8 * (i + .5) / m; a = i * GOLDEN; r = s['r'] * s['profile'](t); d = flat(a); y = y0 + (h - y0) * t
            q = s['droop']; card(o, add((0, y + q * r * .5, 0), mul(d, r * .55)), norm(add((0, 1, 0), mul(d, .45 - q * .6))), add(d, (0, q, 0)), r * 1.5, r * 1.12, NEEDLES, light(.95, .85 * bool(snow)), w, nrm, rng)
        return o
    hi = level == HI
    ys = (-.02, .004, .02, .05, .12, .25, .4, .6, .8, .97) if hi else s.get('trunk_full', (-.012, .8))
    if not hi: ys = tuple(y / h for y in FOOT) + ys if s.get('forest') else ys
    tip = () if hi else (s.get('trunk_top', .75),)       # the full trunk runs on to a point inside the boughs
    tube(o, [(math.sin(y * 5) * .008 * h * (0 < y < .9), y * h, math.sin(y * 4 + 1) * .006 * h * (0 < y < .9)) for y in ys + tip], [s['trunk'] * max(.08, (1.12 - 1.06 * max(0, y))) for y in ys] + [0] * len(tip), 12 if hi else s.get('sides', 5), wood, w,
         shape=roots(.02 * h, .55, 5, .4, .025) if hi else (footed(s) if s.get('forest') else None), point=not hi)
    for i in range(s.get('stubs', 0) * (2 if hi else 1)):       # dead twigs on the bare stretch
        y = rng.uniform(.06 * h, y0 * 1.05); d = flat(i * GOLDEN); b = add((0, y, 0), mul(d, s['trunk'] * .6))
        tube(o, [b, add(b, add(mul(d, rng.uniform(.025, .055) * h), (0, rng.uniform(-.02, .004) * h, 0)))], [.0016 * h, 0], 3, lambda p, a: (.40, .37, .33), w, point=True)
    for m, (y, a, r, droop) in enumerate(plan['hi'] if hi else plan['full']):
        tt = clamp((y - y0) / (h - y0)); r *= 1 + s.get('hilonger' if hi else 'longer', 0) * (tt if not s.get('forest') else 1.6 * tt * (1 - tt ** 3))      # each a single card up there, so a little longer than its place on the cone
        d = flat(a); side = cross((0, 1, 0), d); base = (0, y, 0); ti = (droop if hi else droop + s.get('shingle', -.35)) * r
        path = lambda k: add(base, add(mul(d, r * k), (0, ti * (k ** f.get('arc', 1.3)) + f.get('tipup', 0) * r * max(0, k - .7), 0)))
        t = clamp((y - y0) / (h - y0))
        if not hi:
            wd = r * f['width'][0] * (1 + .6 * s.get('longer', 0) * t); k0 = light(1.0, snow * (.85, .30, .62)[m % 3] if snow else 0)
            c = path(.56); face = norm(add(cross(norm(sub(path(1), path(.1))), side), mul(side, rng.uniform(-1, 1) * (.28 + .5 * s.get('longer', 0) * t))))
            if face[1] < 0: face = mul(face, -1)
            card(o, c, face, norm(sub(path(1), path(.1))), wd, r * 1.08, NEEDLES, k0, w, nrm, rng, .05)
            if s.get('hang'):       # and seen from the side, hanging under it
                card(o, add(path(.55), (0, -r * .1, 0)), add(side, (0, rng.uniform(-.2, .2), 0)), norm(sub(path(1), path(.1))), wd * .62, r * 1.02, NEEDLES, light(.92, 0), w, nrm, rng, .05)
            continue
        # Ultra: the bough's own wood, sprays in pairs along it, one at its tip, and short ones hanging and standing.
        tube(o, [path(k) for k in (0, .45, .9)], [s['trunk'] * .16 * (1.15 - t), s['trunk'] * .1 * (1.15 - t), 0], 3, wood, w, point=True)
        pairs = max(2, int(round(f['pairs'] * (.45 + .55 * clamp(r / s['r'])))))
        for j in range(pairs):
            k = .22 + .68 * (j + .5) / pairs; p = path(k); ln = r * f['spray'] * (1.12 - .55 * k) + .012 * h
            for sg in (-1, 1):
                out = norm(add(add(mul(side, sg * rng.uniform(.75, 1.05)), mul(d, .8)), (0, droop * .5 + f.get('fan', 0) + rng.uniform(-.15, .12), 0)))
                up = norm(add((rng.uniform(-.3, .3), 1, rng.uniform(-.3, .3)), mul(d, .15)))
                face = norm(sub(up, mul(out, dot(up, out)))); c = add(p, mul(out, ln * .47))
                card(o, c, face, out, ln * f['width'][1], ln, NEEDLES, light(1.0, .6 if snow else 0), w, nrm, rng, .07)
                if snow: card(o, add(c, (0, .035, 0)), face, out, ln * f['width'][1] * .86, ln * .86, NEEDLES, light(1.1, 1.0), w, nrm, rng, .07)
        ln = r * f['spray'] * .9 + .012 * h; tip = norm(sub(path(1), path(.8)))
        card(o, add(path(.92), mul(tip, ln * .2)), norm(add((0, 1, 0), mul(side, rng.uniform(-.3, .3)))), tip, ln * f['width'][1], ln, NEEDLES, light(1.1, .9 if snow else 0), w, nrm, rng, .06)
        if not snow or rng.random() < .5: card(o, add(path(.5), (0, -r * .04, 0)), add(side, (0, .15, 0)), tip, r * .42, r * .95, NEEDLES, light(.7, 0), w, nrm, rng, .06)
    for k in range(3 if hi else 2):       # the leader
        hh = (.1 if hi else .09 if s.get('forest') else .20) * h; card(o, (0, h - hh / 2, 0), flat(k * (1.047 if hi else 1.571)), (0, 1, 0), hh * (.42 if hi else .52), hh, NEEDLES, light(1.1, .7 if snow else 0), w, nrm, rng)
    if not hi:       # the dark heart behind the boughs, in crossed tiers
        n = s.get('core', 3); lo = y0 * .95
        for i in range(n):
            top = .92 if s.get('forest') else .82; t = (i + .5) / n * top; hh = (h - lo) * top / n * 1.7; r = s['r'] * s['profile'](t) * s.get('corewide', .56) * (1.05 - .45 * t)
            for k in range(2): card(o, (0, lo + (h - lo) * t + .05 * hh, 0), flat(.6 + k * 1.571 + i * .8), (0, 1, 0), r * 2.3, hh, (DENSE, BUSH)[(i + k) % 2], heart(.3 if snow else 0), w, nrm, rng)
    if hi:
        for i in range(s.get('heart', 40)):
            t = .93 * (i + .5) / s.get('heart', 40); y = y0 + (h * .92 - y0) * t; a = i * GOLDEN; r = s['r'] * s['profile'](t) * .34
            card(o, add((0, y, 0), mul(flat(a), r * .5)), flat(a + .5), (0, 1, 0), r * 2.1, .09 * h, NEEDLES, light(.6, .3 if snow else 0), w, nrm, rng)
    return o


CONIFER = {
    'fir': dict(h=12, bare=.75, r=2.5, trunk=.17, bark=((.36, .30, .25), (.40, .34, .29)), leaf=LEAF['fir'], profile=lambda t: (1 - t) ** .66 * min(1, .74 + 1.6 * t), widest=.12, shingle=-.14, droop=-.5, lift=-.02, boughs=(98, 125), packs=(.70, .98), longer=.9, core=2, corewide=.42,
        foliage=dict(width=(1.25, .74), pairs=5, spray=.44, tipup=.25), farcards=(6, 2.1), trunk_full=(-.01, .16)),
    'pine': dict(h=7.7, bare=1.35, r=2.35, trunk=.135, bark=((.38, .29, .23), (.58, .38, .25)), leaf=LEAF['pine'], profile=lambda t: (1 - t ** 1.35) ** .85 * min(1, .74 + 2.2 * t), widest=.2, shingle=-.3, droop=-.14, lift=.3, whorl=.62, boughs=(94, 79), packs=(.78, .86), longer=.6,
        foliage=dict(width=(1.15, .85), pairs=5, spray=.46, arc=1.7, tipup=.35, fan=.18), farcards=(6, 2.05), trunk_full=(-.01, .3)),
    'forest-spruce': dict(h=30, bare=2.6, r=4.2, trunk=.34, bark=((.36, .29, .24), (.42, .34, .28)), leaf=LEAF['spruce'], profile=lambda t: (1 - t) ** .78 * min(1, .80 + 1.6 * t), widest=.14, droop=-.62, lift=-.2, shingle=-.06, longer=.45, hilonger=.5, boughs=(205, 160), packs=(.84, 1.0), forest=True, hang=True,
        foliage=dict(width=(1.05, .78), pairs=5, spray=.54, tipup=.45, arc=1.15), farcards=(28, 2.15), trunk_full=(.35,), foot=.28, trunk_top=.8, sides=8, stubs=9, core=6, corewide=.6, heart=60, last=.985),
    'sapling-spruce': dict(h=3, bare=.12, r=1.05, trunk=.035, bark=((.36, .29, .24), (.42, .34, .28)), leaf=LEAF['spruce'], profile=lambda t: (1 - t) ** .9 * min(1, .82 + 2 * t), widest=.12, droop=-.2, lift=.35, shingle=-.15, boughs=(46, 64), packs=(1.2, 1.2), hang=True,
        foliage=dict(width=(1.05, .78), pairs=4, spray=.56, tipup=.3), farcards=(9, 2.2), trunk_full=(-.017, .3), heart=26),
}
CONIFER['pine-snow'] = dict(CONIFER['pine'], snow=.92)


# --- Full-grown trees, for cities, parks and real woods ------------------------------------------------------------
# At their true size, so nothing need stretch a garden tree to 20 m: trunks 0.4 to 0.9 m through, sprays of ordinary leaves.

TALL = dict(foot=.56, uneven=.38, tilt=.8, limb2=True, sides=7, taper=.62, flare=.6, wave=.03)
# The common park tree: an oak, wider than it's tall, on a short stout trunk, its great limbs low and nearly level.
BROAD['broadleaf-mid'] = dict(TALL, h=12.2, w=12.0, trunk=.32, bark=OAK_BARK, green=.3, fork=(2.5, 4.6), lean=(.3, -.2), limb=.52, kink=.2, rise=.05, farturn=.6, sprigs=9, fulllimbs=(0, 1, 2, 3, 4), leaf=LEAF['broadleaf-tree'],
        clumps=[(10, 4.0, 5.3, 2.0, .72), (82, 3.9, 6.2, 2.1, .74), (154, 4.1, 5.1, 2.0, .72), (227, 3.9, 6.4, 2.1, .74), (300, 4.0, 5.5, 2.05, .72), (46, 2.8, 8.3, 2.3, .72), (172, 2.9, 8.6, 2.3, .72), (290, 2.8, 8.1, 2.3, .72), (100, .4, 9.9, 2.3, .70)],
        quarters=((DENSE, BUSH), (3, 1)), cards=(3.0, 25), size=(1.62, .82), farlimbs=(0, 2), far2=True)
# A lime: a tall dense egg of a crown, its lowest boughs well down, drawn up to a point.
BROAD['broadleaf-tall'] = dict(TALL, h=22.5, w=11.4, trunk=.35, bark=OAK_BARK, green=.35, fork=(3.6, 13.5), lean=(.3, .2), limb=.36, kink=.08, rise=.2, sprigs=9, fulllimbs=(0, 1, 2, 3, 4), leaf=LEAF['beech'],
        clumps=[(25, 2.9, 6.6, 2.5, .95), (145, 3.0, 7.4, 2.5, .95), (265, 2.9, 6.9, 2.5, .95), (85, 3.0, 10.9, 2.8, 1.0), (205, 3.1, 11.6, 2.8, 1.0), (325, 3.0, 11.1, 2.8, 1.0), (50, 1.7, 15.4, 2.6, 1.05), (230, 1.7, 15.9, 2.6, 1.05), (120, .2, 19.6, 1.9, 1.35)],
        quarters=((DENSE, BUSH), (3, 1)), cards=(3.03, 25), size=(1.70, .69), farlimbs=(0, 2), far2=True)
def plane_bark(p, a):
    """A London plane's: olive and grey plates flaking from cream, more cream higher up; dark at the foot."""
    k = math.sin(p[1] * 2.9 + 3 * a) + math.sin(p[1] * 1.7 - 2 * a + 1.3) + .8 * math.sin(p[1] * 5.3 + 5 * a + .6)
    c = (.66, .63, .50) if k > .9 - p[1] * .05 else (.42, .42, .31) if k > -.7 else (.50, .47, .40)
    return shade(c, .62 + .38 * clamp(p[1] / 1.6))
# A plane: a long clear trunk, then wide upswept arms, its crown broadest above the middle, open between its masses.
BROAD['plane-tree'] = dict(TALL, farturn=.5, h=22.0, w=15.6, trunk=.42, paint=plane_bark, fork=(8.2, 14.0), lean=(-.3, .35), limb=.52, kink=.2, rise=.2, taper=.66, flare=.45, foot=.44, sprigs=9, fulllimbs=(0, 1, 2, 3, 4), leaf=tones('plane', ((.30, .39, .18), (.44, .51, .25), (.14, .21, .09))),
        clumps=[(0, 4.0, 12.4, 2.3, .74), (72, 4.9, 14.4, 2.7, .74), (143, 4.1, 12.0, 2.3, .74), (216, 4.9, 14.8, 2.7, .74), (290, 4.8, 13.4, 2.6, .74), (36, 3.1, 18.0, 2.9, .72), (162, 3.1, 18.4, 2.8, .72), (278, 3.2, 17.7, 2.9, .72), (90, .4, 20.2, 2.6, .72)],
        quarters=((DENSE, OPEN), (3, 1)), cards=(2.93, 25), size=(1.70, .69), farlimbs=(0, 2, 4), far2=True, trunk_rings=(.25, .5, .75, 1.0))
BROAD['birch-tall'] = dict(TALL, h=18.0, w=7.6, trunk=.19, paint=birch_bark(18.0), fork=(5.6, 13.5), lean=(.5, .25), wave=.05, taper=.4, limb=.34, flare=.4, foot=.7, sprigs=8, under=-.9, fulllimbs=(0, 1, 2, 3), leaf=LEAF['birch'],
        clumps=[(30, 1.9, 7.3, 1.6, 1.15), (150, 1.8, 8.2, 1.75, 1.15), (265, 1.95, 9.0, 1.7, 1.15), (75, 1.6, 10.3, 1.85, 1.15), (200, 1.55, 11.3, 1.75, 1.15), (320, 1.35, 12.6, 1.75, 1.15), (90, .9, 13.9, 1.6, 1.15), (230, .5, 15.4, 1.45, 1.2), (10, .1, 16.5, 1.1, 1.4)],
        quarters=((OPEN, DENSE), (1, 1)), cards=(3.52, 27), size=(1.78, .78), up=lambda d, g: (d[0] * .5, 1, d[2] * .5), aspect=1.15, farlimbs=(), far2=True)



# --- Scots pine, as it grows in a forest --------------------------------------------------------------------------

BROAD['forest-pine'] = dict(h=26, w=9.6, trunk=.3, bark=None, fork=(15.0, 25.0), lean=(.35, -.25), wave=.02, limb=.36, taper=.3, flare=.45, foot=.43, rise=.2, kink=.12, sprigs=9, sides=8, limb_sides=4, limb2=True, leaf=tones('pine', ((.24, .35, .20), (.40, .50, .28), (.09, .15, .09))), under=-.35, short=False,
        clumps=[(20, 2.3, 16.4, 1.35, .55), (200, 2.7, 18.0, 1.6, .55), (310, 2.6, 19.3, 1.6, .55), (95, 2.9, 19.9, 1.75, .55), (225, 2.5, 21.6, 1.75, .55), (340, 2.3, 22.6, 1.75, .55), (110, 2.0, 23.4, 1.75, .55), (260, .4, 24.7, 1.95, .6)],
        quarters=((NEEDLES, BUSH), (3, 1)), up=lambda d, g: norm((d[0] + g.uniform(-.4, .4), max(.25, d[1]) + .35, d[2] + g.uniform(-.4, .4))), cards=(4.77, 21), size=(1.75, 1.05), far2=True, farquarter=BUSH, rings=((.2, .75), (.66, .95)), stubs=8, twigs=False)
def scots(p, a):
    t = p[1] / 26
    c = mix((.36, .31, .26), (.60, .41, .28), (t - .22) / .3); c = shade(c, .8 + .2 * clamp(p[1] / 2.5))
    return shade(c, .95 + .07 * math.cos(3 * a + p[1]))
BROAD['forest-pine']['paint'] = scots
# The pine of parks and warm coasts: a bare red trunk and flat plates of needles, one over another, under a wide flat top.
BROAD['pine-tall'] = dict(BROAD['forest-pine'], h=22, w=8.4, trunk=.31, fork=(9.4, 19.5), lean=(.7, -.4), wave=.05, limb=.42, rise=.12, kink=.16, sprigs=7, sides=7, foot=.42, stubs=0, under=-.2, few=True,
        clumps=[(15, 2.5, 11.2, 1.45, .36), (195, 2.7, 13.0, 1.6, .36), (300, 2.5, 14.8, 1.6, .36), (100, 2.8, 16.2, 1.8, .36), (345, 2.6, 18.6, 1.9, .36), (165, 2.6, 19.0, 1.9, .36), (255, 2.4, 19.4, 1.8, .36), (60, .5, 20.6, 2.2, .40)],
        cards=(3.95, 22), quarters=((BUSH,), (1,)), size=(1.62, .95))


# --- Dead wood ----------------------------------------------------------------------------------------------------

def dead(s, level, rng, prng):
    """A dead trunk with a broken top, a few bare limbs, kinked and snapped, forking in the finer levels."""
    o = OBJ(); h, r, mat = s['h'], s['trunk'], s['mat']; hi = level == HI; far = level in (FAR, DISTANT)
    axis = lambda y: (s['lean'] * (y / h) ** 2 * h + .012 * h * math.sin(y / h * 7), y, .010 * h * math.sin(y / h * 5 + 1))
    top = h * s['snap']
    def wood(p, a):
        t = p[1] / h; c = mix(s['colour'][0], s['colour'][1], clamp(t * 1.6 + .25 * math.cos(2 * a + 1 + 4 * t)))
        if 'barkline' in s:      # bark still on the foot, its torn edge uneven; bare weathered wood above
            on = clamp((s['barkline'] + .07 * math.sin(2 * a + 1.2) + .035 * math.sin(5 * a) - t) / .03 + .5); c = mix(shade(s['colour'][1], 1.12 + .08 * math.sin(4 * a + 9 * t)), (.30, .245, .20), on)
        return shade(c, (.72 + .28 * clamp(p[1] / (.09 * h))) * (.95 + .07 * math.cos(3 * a + 5 * t)))
    w = lambda p: 0.0
    if level == DISTANT and s['mat'] == 'sway':
        blades(o, (0, -.01 * h, 0), axis(h), r * 1.05, s['colour'][1], w, 3)
        for (y, a, ln, up) in s['limbs'][:2]:
            b = axis(y * h); d = flat(math.radians(a)); e = add(b, mul(add(mul(d, .9), (0, up, 0)), ln))
            x, z = o.vertex(add(b, (0, -.09, 0)), s['colour'][1], (d[2], 0, -d[0])), o.vertex(add(b, (0, .09, 0)), s['colour'][1], (d[2], 0, -d[0])); o.tri(mat, x, z, o.vertex(e, s['colour'][1], (d[2], 0, -d[0])))
        return o
    ys = {HI: [-.01, .004, .02, .045, .09, .16, .25, .36, .48, .6, .72, .84, .93, 1], FULL: s['rings']}.get(level, [-.01, 1])
    sides = {HI: 14, FULL: s['sides']}.get(level, 4)
    flare = roots(.05 * h, .75, 5, .5, .05) if hi else roots(.05 * h, .5 if level == FULL else .15, 5 if sides > 6 else 1, .5)
    if level == FULL and 'barkline' in s: flare = footed(s)
    rings = tube(o, [axis(top * y) for y in ys], [r * (1 - (1 - s['taper']) * max(0, y)) for y in ys], sides, wood, w, mat, flare)
    # The snapped top: splinters of uneven height round a hollow, one tall.
    last = rings[-1]; c = axis(top); rt = r * s['taper']; n = len(last)
    if hi or level == FULL:
        low = o.vertex(add(c, (0, -.25 * rt, 0)), shade(s['colour'][0], .5), (0, 1, 0))
        for k in range(n):
            j = (k + 1) % n; m = lerp(o.v[last[k] - 1][0], o.v[last[j] - 1][0], .5); d = (m[0] - c[0], 0, m[2] - c[2])
            tall = (h - top) * (1 if k == 1 else .62 if k == 2 else .3 if k == 0 else (.12, .48, .05, .30, .16)[k % 5])
            t = o.vertex(add(m, add(mul(d, .06 if 'barkline' in s else -.25), (0, tall, 0))), s['colour'][1], add(d, (0, .1, 0)))
            o.tri(mat, last[k], t, last[j]); o.tri(mat, last[j], t, low)
    else:
        t = o.vertex(axis(h), s['colour'][1], (0, 1, 0))
        for k in range(n): o.tri(mat, last[k], t, last[(k + 1) % n])
    def standing(y):         # the trunk's middle as it's drawn: straight between its rings, so a limb never floats beside a bend
        p = [axis(top * k) for k in ys]
        for u, v in zip(p, p[1:]):
            if y <= v[1]: return lerp(u, v, clamp((y - u[1]) / (v[1] - u[1])))
        return p[-1]
    for i, (y, a, ln, up) in enumerate(s['limbs']):
        if far and i >= s.get('farlimbs', 3): break
        a = math.radians(a); d = flat(a); sd = flat(a + 1.571); b = add(standing(y * h), mul(d, r * .2)); k = prng.uniform(-.2, .2)
        p1 = add(b, mul(add(add(mul(d, 1), mul(sd, k)), (0, up * .5, 0)), ln * .4)); p2 = add(b, mul(add(add(mul(d, .95), mul(sd, -k)), (0, up, 0)), ln * .72)); e = add(b, mul(add(mul(d, 1), (0, up * 1.25, 0)), ln))
        lr = r * s['limb'] * (1 - .35 * y)
        if far: tube(o, [b, e], [lr, 0], 3, wood, w, mat, point=True); continue
        pts = smooth([b, p1, p2, e], 9) if hi else smooth([b, p1, p2, e], 6)
        tube(o, pts, [lr * (1.15 - .95 * j / (len(pts) - 1)) for j in range(len(pts))], 8 if hi else s.get('limb_sides', 3), wood, w, mat, point=True)
        for m in range(6 if hi else s.get('forks', 1)):          # twigs off it
            q = pts[2 + m % 6] if hi else pts[2]; aa = a + (.95 if m % 2 else -.95) + prng.uniform(-.5, .5); l2 = ln * (.5 if not hi else (.52 - .06 * m) * prng.uniform(.7, 1.15)); lift = up * prng.uniform(.2, 1.3)
            e2 = add(q, mul(add(flat(aa), (0, lift, 0)), l2)); mid = add(lerp(q, e2, .5), (prng.uniform(-.12, .12) * l2, prng.uniform(-.14, .1) * l2, prng.uniform(-.12, .12) * l2))
            tube(o, [q, mid, e2] if hi else [q, e2], [lr * .45, lr * .28, 0] if hi else [lr * .5, 0], 5 if hi else 3, wood, w, mat, point=True)
            if hi and m < 4:
                for z in (-1, 1): e3 = add(mid, mul(add(flat(aa + z * prng.uniform(.5, 1.1)), (0, prng.uniform(-.1, .8), 0)), l2 * prng.uniform(.3, .55))); tube(o, [mid, e3], [lr * .17, 0], 3, wood, w, mat, point=True)
    return o


DEAD = {
    'dead-tree': dict(h=3.63, trunk=.17, mat='bark', lean=.10, snap=.88, taper=.45, sides=7, rings=(-.01, .1, .5, 1), limb=.52, colour=((.40, .35, .29), (.60, .56, .50)), limbs=[(.40, 15, 1.0, .5), (.55, 170, .95, .7), (.67, 285, .8, .65), (.76, 75, .65, .95)], farlimbs=3),
    'forest-snag': dict(h=15, trunk=.40, mat='sway', lean=.02, snap=.90, taper=.56, sides=8, rings=(-.9 / 13.5, 0, .35 / 13.5, 1.2 / 13.5, .36, .43, .72, 1), foot=.44, barkline=.40, limb=.24, colour=((.38, .32, .27), (.58, .55, .50)),
        limbs=[(.44, 40, 1.7, .35), (.62, 190, 1.65, .4), (.74, 300, 1.4, .5), (.84, 110, 1.0, .6), (.30, 250, .75, .05), (.36, 120, .6, .0), (.53, 330, .8, .1), (.68, 20, .7, .2), (.80, 215, .75, .3)], farlimbs=4),
}


# --- Palm ---------------------------------------------------------------------------------------------------------

# The promenade's palm: a tall slender trunk, a round head of arching fronds and a skirt of dry ones folded down under it.
AVENUE = dict(path=[(0, -.2, 0), (.38, 1.5, .03), (.98, 4.4, .06), (1.38, 7.9, .06), (1.42, 10.9, .04)], girth=1.22, taper=.36, fronds=(26, 17, 13), pairs=(17, 10, 4), long=2.85, open=1.95,
              nuts=False, skirt=(10, 5, 2))

def palm(level, rng, path=None, girth=1, taper=.31, fronds=(24, 14, 12), pairs=(21, 13, 0), long=3.55, open=1.55, nuts=True, skirt=(0, 0, 0)):
    """A coconut palm: a ringed grey-brown trunk leaning in a curve from a swollen foot, and a head of arching fronds, each
    a midrib with its leaflets hanging from it; old ones brown and folded down, nuts under them in the finer levels."""
    o = OBJ(); hi, full = level == HI, level == FULL; nth = 0 if hi else 1 if full else 2
    path = path or [(.45, -.15, .1), (.25, 1.3, .05), (-.25, 3.6, -.05), (-.62, 5.6, -.12), (-.75, 6.35, -.15)]; head = path[-1]
    n = 24 if hi else 7 if full else 4; pts = smooth(path, n); top = head[1]; w = swayer(1.2, top + 1.65, .45, 1.7)
    def wood(p, a):
        c = mix((.40, .33, .26), (.52, .44, .35), p[1] / top); return shade(c, (.75 + .25 * clamp(p[1] / .7)) * (.95 + .06 * math.cos(3 * a + p[1] * 2)))
    rr = [.145 * girth * (1 - taper * i / (n - 1)) * (1 + .75 * math.exp(-max(0, pts[i][1]) / .35)) * ((1.07 if i % 2 else .96) if hi else 1) * (1.25 if i == n - 1 else 1) for i in range(n)]
    tube(o, pts, rr, 10 if hi else 7 if full else 4, wood, w, 'sway-bark', cap=hi or full)
    frs, dry = fronds[nth], skirt[nth]
    for i in range(frs + dry):
        old = i >= frs; t = 1.12 + .10 * (i % 3) if old else (i + .5) / frs; a = i * GOLDEN; d = flat(a); side = cross((0, 1, 0), d)        # t: 0 the youngest, upright; 1 the oldest, hanging
        el = 1.42 - open * t; ln = long * (.52 if old else .82 + .18 * math.sin(math.pi * min(1, t * 1.3))) * rng.uniform(.95, 1.05); fall = 1.0 + .55 * t
        def at(k):
            x = ln * k; ang = el - fall * k * 1.05
            return add(head, add(mul(d, x * (math.cos(el) + math.cos(ang)) / 2), (0, .12 + x * (math.sin(el) + math.sin(ang)) / 2, 0)))
        green = mix((.42, .60, .16), (.17, .40, .13), t * 1.2); dead_ = old or not dry and t > .93 and (hi or full)
        if dead_: green = (.50, .40, .24)
        green = shade(green, rng.uniform(.92, 1.08)); rib = (.52, .54, .28) if not dead_ else (.44, .34, .22)
        segs = 6; ks = [j / segs for j in range(segs + 1)]
        if hi: tube(o, [at(k) for k in ks], [.034 * (1 - .85 * k) for k in ks], 3, lambda p, a: rib, w, point=True)
        elif full:       # its stalk and midrib, one long blade each way up
            x = [o.vertex(add(head, mul(side, z * .07)), rib, (0, 1, 0), w(head)) for z in (-1, 1)] + [o.vertex(add(at(.55), (0, .02, 0)), rib, (0, 1, 0), w(at(.55)))]
            o.tri('sway', *x)
        m = pairs[nth]
        if m == 0:      # far: the whole frond, folded along its midrib
            c = [at(k) for k in (0, .5, 1)]; half = .46 * long / 3.55
            v = [o.vertex(p, shade(green, .92 + .12 * j), (0, 1, 0), w(p)) for j, p in enumerate(c)]
            for sg in (-1, 1):
                q = add(add(at(.42), mul(side, sg * half)), (0, -.2, 0)); z = o.vertex(q, shade(green, .85), add(mul(side, sg * .6), (0, 1, 0)), w(q)); o.tri('sway', v[0], z, v[1]); o.tri('sway', v[1], z, v[2])
            continue
        for j in range(m):
            k = .13 + .86 * (j + .5) / m; p = at(k); step = .86 / m; l2 = .78 * (long / 3.55) ** .7 * math.sin(math.pi * clamp(.16 + .78 * k)) ** .7 * (1 if hi else 1.08)
            dirn = norm(sub(at(min(1, k + .03)), at(k - .03)))
            for sg in (-1, 1):
                hang = .45 + .35 * t + (.6 if dead_ else 0) + rng.uniform(-.1, .1); half = ln * step * (.42 if hi else .66 if full else .76)
                out = norm(add(add(mul(side, sg * 1), mul(dirn, .62 + .6 * k)), (0, -hang * .55, 0))); e = add(add(p, mul(out, l2)), (0, -hang * .22 * l2, 0))
                up = norm(add((0, 1, 0), mul(side, sg * .45))); a_, b_ = sub(p, mul(dirn, half)), add(p, mul(dirn, half)); sh = rng.uniform(.88, 1.1)
                c0, c1 = shade(green, .72 * sh), shade(mix(green, (.62, .68, .32) if not dead_ else green, .28), 1.08 * sh)
                A, B = o.vertex(a_, c0, up, w(a_)), o.vertex(b_, c0, up, w(b_)); E_ = o.vertex(e, c1, add(up, mul(side, sg * .3)), w(e))
                if hi:
                    md = add(lerp(p, e, .5), (0, .05 * l2, 0)); M, N = o.vertex(sub(md, mul(dirn, half * .8)), shade(green, sh), up, w(md)), o.vertex(add(md, mul(dirn, half * .8)), shade(green, sh), up, w(md))
                    o.tri('sway', A, M, B); o.tri('sway', B, M, N); o.tri('sway', M, E_, N)
                else: o.tri('sway', A, E_, B)
    if hi:          # nuts, and the brown sheaths at the fronds' feet
        for i in range(6 if nuts else 0):
            c = add(head, add(mul(flat(i * GOLDEN), .2 + .05 * (i % 3)), (0, -.08 - .09 * (i % 3), 0))); col = ((.36, .44, .18), (.45, .40, .18), (.38, .27, .16))[i % 3]
            ring = [[o.vertex(add(c, (math.cos(q) * .105 * math.sin(z), .13 * math.cos(z), math.sin(q) * .105 * math.sin(z))), shade(col, .8 + .25 * math.cos(z)), (math.cos(q) * math.sin(z), math.cos(z), math.sin(q) * math.sin(z)), w(c)) for q in [k * math.pi / 3.5 for k in range(7)]] for z in [k * math.pi / 5 for k in range(6)]]
            for x, y in zip(ring, ring[1:]):
                for k in range(7): j = (k + 1) % 7; o.tri('sway', x[k], x[j], y[k]); o.tri('sway', x[j], y[j], y[k])
        for i in range(14):
            d = flat(i * GOLDEN); tube(o, [add(head, add(mul(d, .1), (0, -.3, 0))), add(head, add(mul(d, .2), (0, .1, 0))), add(head, add(mul(d, .34), (0, .32, 0)))], [.07, .055, 0], 4, lambda p, a: (.42, .32, .21), w, 'sway-bark', point=True)
    return o


# --- Saguaro ------------------------------------------------------------------------------------------------------

def cactus(level, rng):
    """A saguaro: a pleated column narrowing to a round crown, and arms that leave it, elbow and grow up."""
    o = OBJ(); hi, full = level == HI, level == FULL; w = lambda p: 0.0
    def stem(path, radii, ribs, n, dome):
        sides = ribs * 2 if hi else ribs * 2 if full else ribs
        def shape(p, a): return 1 + (.12 if hi else .10) * math.cos(a * ribs) if hi or full else 1.0
        def col(p, a):
            c = mix((.31, .36, .24), (.41, .47, .31), p[1] / 3.8); c = mix((.42, .37, .26), c, clamp(p[1] / .5 + .15))
            return shade(c, (1.0 + .24 * math.cos(a * ribs)) if hi or full else 1.0)
        pts = smooth(path, n) if n else list(path)
        L = len(pts); rr = [lerp((radii[0],), (radii[1],), i / (L - 1))[0] for i in range(L)]
        if path[0][1] <= 0: rr[0] *= .84
        up = norm(sub(pts[-1], pts[-2])); tip = pts[-1]; r = rr[-1]
        for k in ((.35, .6, .8, .93) if hi else (.62,) if full else ()): pts.append(add(tip, mul(up, dome * k))); rr.append(r * math.sqrt(1 - k * k))
        pts.append(add(tip, mul(up, dome))); rr.append(0)
        start = len(o.v); rings = tube(o, pts, rr, sides, col, w, 'cactus', shape, point=True)
        if hi:          # areoles: a pale tuft of spines every hand's breadth down each rib
            for ring, p in list(zip(rings, pts))[1:-1]:
                for q in range(0, sides, 2):
                    v, c = o.v[ring[q] - 1]; d = norm(sub(v, p)); s = cross(d, (0, 1, 0)); s = norm(s) if length(s) > .1 else (1, 0, 0)
                    for z in (-1, 0, 1):
                        b = add(v, mul(d, -.004)); e = add(add(v, mul(d, .055)), add(mul(s, z * .035), (0, -.02 + .025 * abs(z), 0)))
                        A, B, C = o.vertex(add(b, mul(s, .006)), (.62, .57, .45), d), o.vertex(add(b, mul(s, -.006)), (.62, .57, .45), d), o.vertex(e, (.80, .75, .62), d); o.tri('cactus', A, B, C)
    m = {HI: 26, FULL: 0}.get(level, 0)
    stem([(0, -.05, 0), (.02, 2.2, 0), (0, 4.42, 0)] if not (level in (FAR, DISTANT)) else [(0, -.05, 0), (0, 4.42, 0)], (.36, .31), 13 if hi else 7 if full else 6, m, .33)
    if hi or full:
        A1 = [(-.2, 1.5, 0), (-.62, 1.5, .02), (-.88, 1.78, .03), (-.9, 2.4, .02), (-.88, 3.0, .02)]; A2 = [(.2, 2.05, 0), (.62, 2.06, -.03), (.86, 2.3, -.04), (.9, 3.3, -.04)]
        stem(A1, (.19, .2), 9 if hi else 3, 18 if hi else 7, .2); stem(A2, (.17, .18), 9 if hi else 3, 17 if hi else 6, .18)
    else:
        stem([(-.2, 1.45, 0), (-.88, 1.65, .02), (-.89, 3.0, .02)], (.19, .2), 4, 0, .2); stem([(.2, 2.0, 0), (.86, 2.15, -.04), (.9, 3.3, -.04)], (.17, .18), 4, 0, .18)
    return o


# --- All of them --------------------------------------------------------------------------------------------------

TITLES = {'broadleaf-tree': 'Broadleaf tree', 'autumn-tree': 'Autumn tree', 'birch': 'Birch', 'olive': 'Olive tree', 'willow': 'Willow', 'poplar': 'Lombardy poplar', 'cypress': 'Cypress',
          'pine': 'Pine', 'pine-snow': 'Pine under snow', 'fir': 'Fir', 'palm': 'Palm', 'palm-tall': 'Promenade palm (13 m)', 'dead-tree': 'Dead tree', 'cactus': 'Cactus', 'forest-beech': 'Beech (forest, 24 m)', 'forest-oak': 'Oak (forest, 20 m)',
          'forest-pine': 'Scots pine (forest, 26 m)', 'forest-spruce': 'Norway spruce (forest, 30 m)', 'forest-snag': 'Dead standing trunk (snag)', 'sapling-beech': 'Beech sapling', 'sapling-spruce': 'Spruce sapling',
          'broadleaf-mid': 'Broadleaf tree (13.5 m)', 'broadleaf-tall': 'Broadleaf tree (22.5 m)', 'plane-tree': 'London plane (22 m)', 'birch-tall': 'Birch (18 m)', 'pine-tall': 'Pine (22 m)'}
SAY = {HI: 'in detail, Ultra', FULL: 'full', FAR: 'far', DISTANT: 'distant'}


# --- Forms: other trees of the same kind --------------------------------------------------------------------------
# No two trees of a kind grow alike. Each form is another tree of its species, grown from its recipe: its own limbs, forks,
# crown and lean, the same leaves, bark and budget. `<name>-2`, `-3`…; Base/forests.json's `forms` says which stand in for
# which, and a ride picks one for each spot.
#
#   spread  how wide its crown is for its height      low     how far its lowest boughs come down (a share of its height)
#   fork    how high its trunk runs before it forks    girth   its trunk's thickness
#   side    how much heavier its crown is on one side  lean    its trunk's lean at the top (a share of its height)
#   heavy   limbs as thick as a second trunk           bare    a conifer's clean trunk; taper  its outline (over 1 narrower on top)

FORMS = {
    'plane-tree': [dict(spread=1.14, fork=.72, girth=1.2, low=-.03, lean=.025, heavy=2),           # old, broad, forking low
                   dict(spread=.84, fork=1.14, girth=.84, low=.05, lean=.01),                       # young and upright
                   dict(spread=1.0, fork=.92, girth=1.0, side=.32, lean=.06, heavy=1),              # leaning, heavy on one side
                   dict(spread=.95, fork=.58, girth=1.1, low=-.01, lean=.02, heavy=3)],             # in three great limbs from low down
    'broadleaf-mid': [dict(spread=1.16, fork=.75, girth=1.15, low=-.03, lean=.03, heavy=2), dict(spread=.84, fork=1.2, girth=.86, low=.04, lean=.015), dict(spread=1.0, fork=.95, side=.32, lean=.06, heavy=1)],
    'broadleaf-tall': [dict(spread=1.14, fork=.75, girth=1.2, low=-.03, lean=.03, heavy=2), dict(spread=.84, fork=1.15, girth=.84, low=.05, lean=.01), dict(spread=1.0, fork=.9, side=.32, lean=.055, heavy=1)],
    'broadleaf-tree': [dict(spread=1.12, fork=.8, girth=1.12, low=-.03, lean=.04, heavy=1), dict(spread=.86, fork=1.2, girth=.86, low=.03, side=.2, lean=.03)],
    'autumn-tree': [dict(spread=1.12, fork=.8, girth=1.12, low=-.03, lean=.04, heavy=1), dict(spread=.86, fork=1.2, girth=.86, low=.03, side=.2, lean=.03)],
    'birch': [dict(spread=1.14, fork=.8, girth=1.05, low=-.03, side=.2, lean=.07), dict(spread=.84, fork=1.15, girth=.88, low=.04, lean=.03)],
    'birch-tall': [dict(spread=1.16, fork=.75, girth=1.1, low=-.04, side=.2, lean=.07, heavy=1), dict(spread=.84, fork=1.15, girth=.86, low=.05, lean=.03)],
    'olive': [dict(spread=1.12, fork=.7, girth=1.25, low=-.02, side=.2, lean=.09, heavy=2), dict(spread=.88, fork=1.25, girth=.8, low=.03, lean=.05)],
    'willow': [dict(spread=1.1, fork=.8, girth=1.15, side=.2, lean=.06, heavy=1), dict(spread=.88, fork=1.15, girth=.88, lean=.03)],
    'forest-beech': [dict(spread=1.1, fork=.75, girth=1.15, low=-.03, lean=.02, heavy=2), dict(spread=.86, fork=1.15, girth=.84, low=.05, lean=.02), dict(spread=1.0, fork=.95, side=.32, lean=.05, heavy=1)],
    'forest-oak': [dict(spread=1.1, fork=.75, girth=1.18, low=-.03, lean=.02, heavy=2), dict(spread=.86, fork=1.2, girth=.84, low=.05, lean=.03), dict(spread=1.0, fork=.95, side=.32, lean=.055, heavy=1)],
    'forest-pine': [dict(spread=1.18, fork=.86, girth=1.12, low=-.04, side=.2, lean=.03), dict(spread=.95, fork=1.0, girth=.9, low=-.02, lean=.05)],
    'forest-spruce': [dict(spread=1.08, girth=1.12, bare=1.7, taper=.85, lean=.008), dict(spread=.8, girth=.84, bare=1.9, taper=1.15, lean=.02)],
    'pine': [dict(spread=1.12, girth=1.12, bare=1.3, taper=.85, lean=.04), dict(spread=.84, girth=.88, bare=1.35, taper=1.15, lean=.025)],
    'pine-snow': [dict(spread=1.12, girth=1.12, bare=1.3, taper=.85, lean=.04), dict(spread=.84, girth=.88, bare=1.35, taper=1.15, lean=.025)],
    'pine-tall': [dict(spread=1.14, fork=.84, girth=1.12, low=-.05, side=.25, lean=.06), dict(spread=.86, fork=1.08, girth=.88, low=.03, lean=.03)],
    'fir': [dict(spread=1.1, girth=1.12, bare=1.5, taper=.85, lean=.01), dict(spread=.82, girth=.88, bare=1.7, taper=1.15, lean=.02)],
    'poplar': [dict(spread=1.16, girth=1.1, bare=1.25, taper=.8, lean=.012), dict(spread=.86, girth=.9, bare=1.35, taper=1.2, lean=.02)],
    'cypress': [dict(spread=1.12, girth=1.1, bare=1.2, taper=.75, lean=.012), dict(spread=.82, girth=.9, bare=1.6, taper=1.25, lean=.02)],
    'palm': [dict(path=[(.05, -.15, 0), (.05, 1.3, .02), (.12, 3.6, .04), (.05, 5.9, .08), (0, 6.75, .1)], tall=1.07), dict(path=[(1.0, -.15, .2), (.55, 1.1, .1), (-.35, 2.9, -.1), (-1.15, 4.5, -.25), (-1.45, 5.1, -.3)], tall=.88)],
    'palm-tall': [dict(path=[(0, -.2, 0), (.5, 1.4, -.04), (1.2, 4.1, -.1), (1.62, 7.0, -.12), (1.66, 9.0, -.12)], tall=.86), dict(path=[(0, -.2, 0), (.1, 1.5, .1), (.42, 5.0, .5), (1.05, 9.0, .62), (1.5, 12.2, .5)], tall=1.11)],
    'dead-tree': [dict(lean=.16, snap=.80, turn=70), dict(lean=.05, snap=.93, turn=200)],
    'forest-snag': [dict(lean=.045, snap=.74, turn=80), dict(lean=.01, snap=.95, turn=210)],
}
BENDS = {}      # a form's lean, for the kinds whose recipe hasn't one


def gathered(clumps):
    """Every clump up against its neighbours: one that stands off by itself comes in, and up, to the nearest two, so no crown
    has a ball of leaves on a stick or a gap round its middle."""
    at = lambda c: (c[1] * math.cos(math.radians(c[0])), c[2], c[1] * math.sin(math.radians(c[0])))
    for _ in range(3):
        for i, c in enumerate(clumps):
            p = at(c); near = sorted((length(sub(at(o), p)) - .74 * (c[3] + o[3]), j) for j, o in enumerate(clumps) if j != i)[:2]
            for gap, j in near:
                if gap <= 0: continue
                q = at(clumps[j]); p = lerp(p, q, min(.5, gap / max(.01, length(sub(q, p)))))
            clumps[i] = (math.degrees(math.atan2(p[2], p[0])), math.hypot(p[0], p[2]), p[1], *c[3:])
    return clumps


def grown(s, f, g):
    """A broad-crowned recipe `s` grown another way (`f`, FORMS): every clump of leaves moved, and its limb with it."""
    h, tau = s['h'], 2 * math.pi; ys = [c[2] for c in s['clumps']]; lo, hi = min(ys), max(ys)
    turn, heavy_side, way = g.uniform(0, 360), g.uniform(0, tau), g.uniform(0, tau); clumps = []
    for n, (deg, out, y, r, k) in enumerate(s['clumps']):
        t = (y - lo) / max(.01, hi - lo); a = deg + turn + g.uniform(-20, 20)
        one = 1 + f.get('side', 0) * math.cos(math.radians(a) - heavy_side) * (1 - .4 * t)
        up = (g.uniform(-.045, .045) + f.get('low', 0) * (1 - t)) * h * (1 if t < .97 else 0)
        clumps.append((a, out * g.uniform(.84, 1.16) * one, y + up, r * g.uniform(.96, 1.16) * (.6 + .4 * one) * max(1, f['spread']) ** .6, k * g.uniform(.95, 1.12), g.uniform(-1, 1)))
    clumps = gathered(clumps)
    fork = (s['fork'][0] * f.get('fork', 1), max(s['fork'][0] * f.get('fork', 1) * 1.15, s['fork'][1] * (.5 + .5 * f.get('fork', 1))))
    out = dict(s, clumps=clumps, w=s['w'] * f['spread'], trunk=s['trunk'] * f.get('girth', 1), fork=fork, scatter=.07, kink=s.get('kink', .08) * 1.5,
               lean=(math.cos(way) * f['lean'] * h, math.sin(way) * f['lean'] * h), wave=s.get('wave', .03) * g.uniform(1.1, 1.7))
    # The heavy limbs: the widest low ones the full level draws, opposite one another as far as they go.
    drawn = [i for i in s.get('fulllimbs', range(9)) if i < len(clumps)]
    out['heavy'] = {i: 1.55 for i in drawn[::2][:f.get('heavy', 0)]}
    return out


PALMS = {'palm-tall': AVENUE}


def register():
    for base, forms in FORMS.items():
        for n, f in enumerate(forms, 2):
            name = f'{base}-{n}'; g = random.Random(f'bikar-{name}-form'); h, w = SIZE[base]
            SIZE[name] = (h * f.get('tall', 1), w * f.get('spread', 1)); TITLES[name] = f'{TITLES[base]}, another ({n})'
            for l in (FAR, DISTANT):
                if (base, l) in WIDER: WIDER[(name, l)] = WIDER[(base, l)]
            for l in (HI, FAR, DISTANT):
                if base + l in MATCH: MATCH.setdefault(name + l, MATCH[base + l])
            if base in BROAD: BROAD[name] = grown(BROAD[base], f, g)
            elif base in CONIFER:
                s = CONIFER[base]; p, k = s['profile'], f['taper']
                CONIFER[name] = dict(s, r=s['r'] * f['spread'], trunk=s['trunk'] * f['girth'], bare=s['bare'] * f['bare'], profile=lambda t, p=p, k=k: p(t) ** k, droop=s['droop'] + g.uniform(-.02, .08))
            elif base in COLUMN:
                s = COLUMN[base]; p, k = s['girth'], f['taper']
                COLUMN[name] = dict(s, r=s['r'] * f['spread'], trunk=s['trunk'] * f['girth'], foot=s['foot'] * f['bare'], girth=lambda t, p=p, k=k: p(t) ** k)
            elif base in DEAD:
                s = DEAD[base]
                DEAD[name] = dict(s, lean=f['lean'], snap=f['snap'], limbs=[(min(y * g.uniform(.86, 1.1), f['snap'] * .93), a + f['turn'] + g.uniform(-30, 30), l * g.uniform(.75, 1.2), u * g.uniform(.8, 1.3)) for y, a, l, u in s['limbs']])
            else: PALMS[name] = dict(AVENUE if base == 'palm-tall' else {}, path=f['path'])
            if base in CONIFER or base in COLUMN:
                a = g.uniform(0, 2 * math.pi); BENDS[name] = (math.cos(a) * f['lean'], math.sin(a) * f['lean'])




def bend(o, name):
    """Leans a tree over in a curve from its foot (after `fit`, so its trunk stays on its spot)."""
    bx, bz = BENDS.get(name, (0, 0)); h = SIZE[name][0]
    if bx or bz: o.v = [((p[0] + bx * h * max(0, p[1] / h) ** 1.7, p[1], p[2] + bz * h * max(0, p[1] / h) ** 1.7), c) for p, c in o.v]


def make(name, level):
    prng, rng = random.Random(f'bikar-{name}-plan'), random.Random(f'bikar-{name}{level}')
    if name in BROAD: return broad(broad_plan(prng, BROAD[name]), BROAD[name], level, rng)
    if name in COLUMN: return column(COLUMN[name], level, rng)
    if name in CONIFER:
        s = CONIFER[name]; return conifer({k: boughs(dict(s, boughs=n), prng, k == 'hi') for k, n in zip(('full', 'hi'), s['boughs'])}, s, level, rng)
    if name in DEAD: return dead(DEAD[name], level, rng, prng)
    if name in PALMS: return palm(level, rng, **PALMS[name])
    return {'palm': palm, 'cactus': cactus}[name](level, rng)


def matched(o, name, level):
    """The far versions' leaves brought to the full tree's average colour (MATCH, measured by drawing both: a few big cards
    catch more light than a crown full of small ones), so the change from one to the other doesn't show."""
    k = MATCH.get(name + level)
    if not k: return
    dim = lambda c, m: (lambda x: x * 12.92 if x <= .0031308 else 1.055 * x ** (1 / 2.4) - .055)(clamp((c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4) * m))
    used = {i for f in o.faces['leaves'] for i in f}
    o.v = [(p, tuple(dim(c[j], k[j]) for j in range(3))) if i + 1 in used else (p, c) for i, (p, c) in enumerate(o.v)]


MATCH = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'trees_match.json')))
register()


def main(args):
    levels = [l for l in (HI, FAR, DISTANT) if '-' + l.replace('.', '-') in args] or [HI, FULL, FAR, DISTANT]
    for name in [a for a in args if not a.startswith('--')] or [n for n in TITLES if '--forms' not in args or n[-2] == '-' and n[-1].isdigit()]:
        said = []
        for level in levels:
            if name.startswith('sapling') and level == DISTANT: continue
            o = make(name, level); k = fit(o, name, level); bend(o, name); matched(o, name, level)
            o.write(os.path.join(TREES, name + level + '.obj'), f'{TITLES[name]} (base:{name}, {SAY[level]})')
            said.append(f'{level or "full"} {o.count()} (x{k[0]:.2f} y{k[1]:.2f})')
        print(f'{name}: ' + ', '.join(said))


if __name__ == '__main__':
    main(sys.argv[1:])
