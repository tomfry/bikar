#!/usr/bin/env python3
"""Bikar's street furniture and race furniture: every model in Content/Base/models/street and .../race, each with its
Ultra version (.hi) and its far one (.far) where it has them.

    python3 Tools/models/gen/street_race.py [name ...]           writes the models (all, or those named)
    python3 Tools/models/gen/street_race.py --materials F.json   writes their materials ({"base": {...}}), to go in Base/materials.json

Plain Python, nothing to install. The mesh kit is street_race_kit.py; the race's arches, gantries and gates are
street_race_race.py, what lines the course (barriers, boards, the line's gantry, the fence) street_race_course.py, the neon signs street_race_signs.py, the race's livery street_race_livery.py; the workout gantries keep their own script (Tools/models/workout_gantry.py)."""
import json, math, os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from street_race_kit import *

MATS = {}


def look(model, name, picture=None, tile=1, contrast=1, grain=None, color=None, **more):
    d = {}
    if picture: d.update(texture=f'base:{picture}.png', project='box', normal=f'base:{picture}-n.png', tile=tile)
    if picture and contrast != 1: d['contrast'] = contrast
    if grain: d['grain'] = grain
    if color: d['color'] = color
    d.update(more); MATS[f'{model}/{name}'] = d


# ---------------------------------------------------------------- pieces

IRON, STEEL, OAK, STONE = '#2b2d32', '#a4a8ae', '#8a6a48', '#cfc7b6'


def stud(m, mat, c, r, h, col, axis='y', n=6):
    """A bolt's head on a face looking along axis (+/-x, y, z)."""
    if m.q == 0: return
    f = {'y': {}, '-y': dict(pitch=180), 'z': dict(pitch=90), '-z': dict(pitch=-90), 'x': dict(roll=-90), '-x': dict(roll=90)}[axis]
    with m.at(c, **f): m.lathe(mat, [(r, 0), (r, h * .6), (r * .7, h), (0, h)] if m.q == 2 else [(r, 0), (r * .85, h), (0, h)], n if m.q == 2 else min(n, 5), col, crease=50)


def halo(m, c, size, col):
    m.poly('halo', [c] * 4, col, (0, 1, 0), [(0, 0, size), (1, 0, size), (1, 1, size), (0, 1, size)])


def lamp_light(m, warm='#ffffff'):
    """The village lamps' halo, their pool of light on the road and the point the road is lit from: where they've always been."""
    halo(m, (0, 4.25, 0), .005, '#fed399')
    r = 5.5
    m.poly('light', [(-r, .06, -r), (r, .06, -r), (r, .06, r), (-r, .06, r)], '#66533a', (0, 1, 0), [(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)])
    m.poly('lamplight', [(.02, 4.1, 0), (-.01, 4.1, .0173), (-.01, 4.1, -.0173)], warm, (0, 1, 0))


def leaves(m, c, r, count, size, greens, spray=2, weight=.3, up=.25, seed=0):
    """A bush of leaf cards round c (r its three radii), over a dark heart so it isn't seen through."""
    if m.q == 0:
        m.ball('plain', c, mulv(r, .95), 7, 4, lambda d: mix(mul(greens[0], .7), greens[-1], (d[1] + 1) / 2), warp=.16, seed=seed); return
    m.ball('plain', c, mulv(r, .7), 7, 4, lambda d: mul(greens[0], .45 + .2 * d[1]), warp=.15, seed=seed)
    k = count * (2 if m.q == 2 else 1); g = pi * (3 - math.sqrt(5)); R = m.rng
    for i in range(k):
        y = 1 - (i + .5) / k * (1.35 if up > 0 else 2); a = i * g + seed; h = math.sqrt(max(0, 1 - y * y)); d = (h * cos(a), y, h * sin(a))
        p = add(c, (d[0] * r[0] * .86, d[1] * r[1] * .86, d[2] * r[2] * .86)); s = size * R.uniform(.8, 1.2) * (.8 if m.q == 2 else 1)
        n = norm(add(d, (R.uniform(-.5, .5), R.uniform(-.1, .6), R.uniform(-.5, .5))))
        m.leaf_card(p, s, s, n, mul(R.choice(greens), .72 + .32 * (y + 1) / 2 + R.uniform(-.06, .06)), spray, weight, R.uniform(-.9, .9))


def bloom(m, mat, c, r, tilt=(0, 1, 0), petals=5, heart='#e8b83a', shade=1.0, cup=.25):
    """A flower facing tilt: petals round a yellow heart. Its colour is its material's (a tint), its shades its corners'."""
    n = norm(tilt); u = norm(cross(n, (0.3, .1, 1))); v = cross(n, u); a0 = m.rng.uniform(0, 6)
    if m.q == 0: petals = 4
    def P(a, k, h): return add(c, add(mulv(n, h * r), add(mulv(u, cos(a) * r * k), mulv(v, sin(a) * r * k))))
    for i in range(petals):
        a = a0 + 2 * pi * i / petals; w = pi / petals
        nn = norm(add(n, mulv(add(mulv(u, cos(a)), mulv(v, sin(a))), .5)))
        c0, c1, c2 = (shade * x for x in (.62, .96, 1))
        if m.q < 2: m.poly(mat, [c, P(a - w * .92, .72, cup), P(a, 1, cup * .9), P(a + w * .92, .72, cup)], [(c0,) * 3, (c1,) * 3, (c2,) * 3, (c1,) * 3], nn)
        else:
            m.poly(mat, [c, P(a - w * .7, .4, cup * .8), P(a, .45, cup * .55), P(a + w * .7, .4, cup * .8)], [(c0,) * 3, (.85 * shade,) * 3, (.8 * shade,) * 3, (.85 * shade,) * 3], nn)
            m.poly(mat, [P(a - w * .7, .4, cup * .8), P(a - w * .95, .78, cup * 1.1), P(a - w * .4, 1, cup * .8), P(a + w * .4, 1, cup * .8), P(a + w * .95, .78, cup * 1.1), P(a + w * .7, .4, cup * .8), P(a, .45, cup * .55)],
                   [(.85 * shade,) * 3, (c1,) * 3, (c2,) * 3, (c2,) * 3, (c1,) * 3, (.85 * shade,) * 3, (.8 * shade,) * 3], nn)
    if m.q and heart:
        k = 5 if m.q == 1 else 8
        for i in range(k):
            a, b = 2 * pi * i / k, 2 * pi * (i + 1) / k
            m.poly('plain', [add(c, mulv(n, r * .3)), P(a, .2, .16), P(b, .2, .16)], [heart, mul(heart, .75), mul(heart, .75)], n)


def parasol(m, canopy, r, rim, top, ribs=8, pole=('timber-post', '#b08a5c', .022), foot_y=0., twist=.2, valance=.14, metal='#b9bcc0'):
    """A parasol on its pole: gores drawn tight over their ribs, a valance, a cap and a vent, the ribs and struts under it."""
    k = m.n(1, 2, 4); rings = m.n(1, 3, 6); hh = top - rim - .06
    def P(i, t):
        a = twist + 2 * pi * i / (ribs * k); f = (i % k) / k
        w = 4 * f * (1 - f) * .5
        rr = (.05 + (r - .05) * t) * (1 - (1 - cos(pi / ribs)) * w * 2 * .9)
        return (rr * cos(a), top - .06 - hh * (t ** 1.08) - .05 * w * t, rr * sin(a)), a, f
    def nrm(a): return norm((cos(a) * hh, r, sin(a) * hh))
    N = ribs * k
    for i in range(N):
        gore = .97 if (i // k) % 2 else 1.
        for j in range(rings):
            t0, t1 = j / rings, (j + 1) / rings
            q = [P(i, t0), P(i, t1), P((i + 1) % N, t1), P((i + 1) % N, t0)]
            am = twist + 2 * pi * (i + .5) / N
            m.poly(canopy, [x[0] for x in q], [(gore * (.93 + .07 * (abs(2 * x[2] - 1))),) * 3 for x in q], [nrm(am + (x[1] - am) * .5 if abs(x[1] - am) < 1 else am) for x in q])
            if m.q: m.poly(canopy, [add(x[0], (0, -.012, 0)) for x in q], [(.6,) * 3] * 4, [mulv(nrm(am), -1)] * 4)
        a, b = P(i, 1)[0], P((i + 1) % N, 1)[0]; am = twist + 2 * pi * (i + .5) / N; out = (cos(am), 0, sin(am))
        if m.q:
            drop = valance * (1 + .0 * (i % 2)); mid = lambda p, d: (p[0] * 1.004, p[1] - d, p[2] * 1.004)
            c = mulv(add(a, b), .5)
            m.poly(canopy, [a, mid(a, drop * .72), mid(c, drop), mid(b, drop * .72), b], [(.95,) * 3, (.84,) * 3, (.84,) * 3, (.84,) * 3, (.95,) * 3], out)
    m.lathe(canopy, [(.055 if m.q == 0 else .16, top - .085), (.02, top - .035), (0, top - .034)], m.n(6, 8, 16), (.9,) * 3)
    pm, pc, pr = pole
    m.tube(pm, [(0, foot_y, 0), (0, top - .03, 0)], pr, m.n(4, 8, 14), pc, caps=False)
    if m.q == 0: return
    m.lathe(pm, [(.02, top - .04), (.028, top - .015), (.02, top), (0, top + .0)], m.n(4, 6, 10), pc)
    hub = rim + hh * .28
    m.lathe('steel', [(pr, hub - .05), (.04, hub - .04), (.04, hub + .03), (pr, hub + .04)], m.n(4, 8, 12), metal)
    for i in range(ribs):
        e = P(i * k, .97)[0]; h = P(i * k, .5)[0]; s = P(i * k, .03)[0]; d = (0, -.022, 0)
        m.beam(pm, add(s, d), add(e, d), .014, .018, mul(pc, .8), ends=False)
        a = twist + 2 * pi * i / ribs
        m.beam(pm, (.035 * cos(a), hub, .035 * sin(a)), add(h, d), .012, .014, mul(pc, .75), ends=False)


def rope(m, mat, pts, r, col, n=None, twist=0):
    m.tube(mat, pts, r, n or m.n(3, 6, 10), col)


# ---------------------------------------------------------------- the villages' furniture

def bench(m):
    m.shade(foot(.18, .6)); m.shade(under(.7))
    iron, wood = '#26282b', '#94704a'
    # Cast ends: a front leg that curls up into the arm, a raked back leg that carries the back, a scrolled brace.
    for z in (-.66, .66):
        n, k = m.n(3, 5, 11), m.n(1, 2, 7); few = (lambda p, *i: [p[j] for j in i]) if m.q == 0 else (lambda p, *i: p)
        front = curve(few([(.185, .015, z), (.15, .16, z), (.165, .32, z), (.19, .44, z), (.182, .56, z), (.15, .645, z), (.07, .682, z), (-.05, .688, z), (-.172, .67, z)], 0, 3, 5, 8), k)
        back = curve(few([(-.205, .015, z), (-.155, .18, z), (-.125, .36, z), (-.14, .5, z), (-.185, .74, z), (-.225, .95, z)], 0, 3, 5), k)
        m.tube('iron', front, .021, n, iron, flat=1.3); m.tube('iron', back, .021, n, iron, flat=1.3)
        m.tube('iron', [(-.135, .425, z), (.185, .425, z)], .017, n, iron, caps=False)
        if m.q:
            s = [(x, y, z) for x, y in arc(.02, .3, .075, 200, 520, m.n(4, 13, 20))]
            m.tube('iron', s, .009, m.n(3, 3, 8), iron)
            m.tube('iron', curve([(-.15, .2, z), (-.05, .245, z), (.06, .24, z), (.155, .2, z)], m.n(1, 1, 4)), .011, m.n(3, 4, 8), iron, caps=False)
        for x in (.185, -.205) if m.q else ():
            m.lathe_at('iron', (x, 0, z), [(.036, 0), (.034, .016), (.02, .03)], m.n(4, 6, 14), iron)
    if m.q:
        m.tube('iron', [(-.03, .21, -.66), (-.03, .21, .66)], .009, m.n(3, 4, 8), iron, caps=False)
    # Slats, each its own shade, the seat dished a little.
    b, L = m.n(0, 0, .007), 1.6
    for x, y, r in ((-.105, .452, 5), (-.03, .444, 1), (.045, .444, 0), (.12, .452, -4), (.185, .462, -14)):
        with m.at((x, y, 0), roll=r): m.box('timber-z', (0, 0, 0), (.062, .028, L), wood, b=b, vary=.1)
    for t in (.63, .74, .85, .955):
        x = -.14 - (t - .5) * .21 + .035
        with m.at((x, t, 0), roll=12.5): m.box('timber-z', (0, 0, 0), (.026, .078, L), wood, b=b, vary=.1)
    if m.q == 2:
        for z in (-.66, .66):
            for x, y in ((-.105, .467), (-.03, .459), (.045, .459), (.12, .467)): stud(m, 'iron', (x, y, z), .008, .005, '#55585c', n=m.n(4, 5, 8))


def bike_rack(m):
    m.shade(foot(.12, .7)); c = '#b4b8bd'
    k, n = m.n(1, 3, 9), m.n(4, 7, 16)
    for i in range(4):
        z = -1.5 + i; r, w, h = .14, .35, .755
        p = [(-w, 0, z)] + [(x, y, z) for x, y in arc(-w + r, h - r, r, 180, 90, k)] + [(x, y, z) for x, y in arc(w - r, h - r, r, 90, 0, k)] + [(w, 0, z)]
        m.tube('steel', p, .025, n, c, caps=False)
        for x in (-w + .0, w):
            sx = -1 if x < 0 else 1
            if m.q:
                with m.at((x, 0, z)):
                    m.lathe('steel', [(.055, 0), (.055, .008), (.05, .012), (.03, .012), (.0255, .02)] if m.q == 2 else [(.055, 0), (.053, .011), (.0255, .016)], m.n(6, 9, 24), mul(c, .92), crease=30)
                    for a in range(3):
                        t = 2 * pi * a / 3 + .5; stud(m, 'steel', (.041 * cos(t), .012, .041 * sin(t)), .008, .007, '#7e8288', n=m.n(3, 4, 6))
        if m.q: m.tube('steel', [(-w, .33, z), (w, .33, z)], .016, m.n(4, 6, 12), c, caps=False)
        # A band of black rubber where bikes lean.
        if m.q: m.tube('rubber', [(-.13, h, z), (.13, h, z)], .0275, n, '#1c1d20', caps=m.q == 2)


def bollard(m):
    m.shade(foot(.14, .6)); c = '#26282c'; g = '#c39a35'
    n = m.n(6, 16, 32)
    f = (lambda a, y, r: r * (1 + .035 * cos(a * 10)) if .24 < y < .62 else r) if m.q == 2 else None
    m.lathe('iron', [(.14, 0), (.14, .05), (.128, .075), (.112, .1), (.106, .2), (.112, .215), (.112, .235), (.098, .25), (.094, .4), (.088, .61), (.1, .63), (.106, .65), (.1, .67), (.09, .685), (.088, .72)] if m.q else [(.14, 0), (.13, .08), (.1, .1), (.09, .72)], n, c, warp=f)
    m.lathe('gilt' if m.q else 'plain', [(.09, .72), (.103, .73), (.107, .745), (.103, .762), (.09, .77)], n, g)
    m.lathe('iron', [(.09, .77), (.084, .8), (.094, .83), (.126, .85), (.13, .866), (.12, .885), (.085, .905)] if m.q else [(.09, .77), (.13, .86), (.085, .905)], n, c)
    m.lathe('gilt' if m.q else 'plain', [(.085, .905), (.075, .93), (.055, .955), (.032, .968), (.028, .977), (.034, .99), (.026, 1.012), (0, 1.02)] if m.q else [(.085, .905), (.03, .97), (0, 1.02)], n, g)


def quay_bollard(m):
    m.shade(foot(.2, .62)); m.shade(mottle(.14, 6)); c = '#33353a'
    n = m.n(8, 20, 40)
    body = [p[:2] for p in curve([(.235, .06, 0), (.21, .11, 0), (.188, .22, 0), (.178, .4, 0), (.186, .55, 0), (.22, .645, 0), (.268, .692, 0), (.296, .735, 0), (.3, .78, 0), (.282, .825, 0), (.225, .858, 0), (.12, .876, 0), (0, .88, 0)], m.n(1, 1, 3))]
    m.lathe('iron', [(.3, 0), (.3, .035), (.285, .05)] + body if m.q else [(.3, 0), (.29, .05), (.21, .1), (.18, .42), (.3, .74), (.25, .85), (0, .88)], n, c)
    for i in range(6):
        a = 2 * pi * i / 6; stud(m, 'iron', (.262 * cos(a), .046, .262 * sin(a)), .018, .018, '#4a4b4e')
    if m.q == 0: return
    # A warp made fast: three turns round the neck and a tail let down onto the quay.
    k = 40 if m.q == 1 else 96; pts = []
    for i in range(k + 1):
        t = i / k; a = t * 2 * pi * 3 + .4; r = .215 + .008 * sin(a * 2.3); pts.append((r * cos(a), .25 + t * .135 + .008 * sin(a * 1.7), r * sin(a)))
    a = .4
    tail = curve([(.3 * cos(a - .75), .021, .3 * sin(a - .75) - .0), (.275 * cos(a - .55), .07, .275 * sin(a - .55)), (.235 * cos(a - .3), .18, .235 * sin(a - .3)), pts[0]], 4)[:-1]
    m.tube('hemp', tail + pts, .021, m.n(3, 6, 10), '#b79f73')


def planter(m):
    m.shade(foot(.12, .62)); m.shade(mottle(.1, 3))
    c = '#b57a5e'; y0 = .05
    m.poly('terracotta', [(-.4, y0, -.4), (.4, y0, -.4), (.4, y0, .4), (-.4, y0, .4)], mul(c, .5), (0, -1, 0))
    for x in (-.3, .3):
        for z in (-.3, .3): m.box('terracotta', (x, .025, z), (.16, .05, .16), mul(c, .85), skip='+y')
    # A square pot, its sides leaning out, a panel moulded in each and a rolled rim.
    def ring(y0, h0, y1, h1, col, col1=None, b=.03):
        o0, o1 = rounded(2 * h0, 2 * h0, b, m.n(0, 1, 3)), rounded(2 * h1, 2 * h1, b, m.n(0, 1, 3)); k = len(o0)
        for i in range(k):
            j = (i + 1) % k; p, q, r, s = o0[i], o0[j], o1[j], o1[i]; g = (q[0] - p[0], q[1] - p[1]); l = math.hypot(*g)
            slope = (h0 - h1); e = norm((g[1] / l * (y1 - y0), slope, -g[0] / l * (y1 - y0)))
            def nn(v): return e if m.q < 1 or l > .2 else e
            m.poly('terracotta', [(p[0], y0, p[1]), (q[0], y0, q[1]), (r[0], y1, r[1]), (s[0], y1, s[1])], [col, col, col1 or col, col1 or col], e)
    ring(y0, .41, .47, .455, c)
    if m.q:
        ring(.47, .455, .475, .497, mul(c, .8)); ring(.475, .497, .488, .5, c); ring(.488, .5, .585, .5, c); ring(.585, .5, .6, .488, mul(c, 1.08)); ring(.6, .488, .6, .43, mul(c, 1.08)); ring(.6, .43, .53, .43, mul(c, .6))
        for k in range(4):
            with m.at((0, .26, 0), yaw=90 * k):
                with m.at((0, 0, .434), pitch=6.1):
                    w, h, t = .56, .24, .022
                    for sx in (-1, 1): m.box('terracotta', (sx * w / 2, 0, 0), (t, h + t, .022), mul(c, 1.04), b=.007, skip='-z')
                    for sy in (-1, 1): m.box('terracotta', (0, sy * h / 2, 0), (w - t, t, .022), mul(c, 1.04), b=.007, skip='-z -x +x')
                    m.lathe_z('terracotta', (0, 0, 0), [(.07, 0), (.068, .012), (.045, .018), (.03, .012), (.02, .02), (0, .022)], m.n(6, 12, 20), mul(c, 1.04))
    else: ring(.47, .5, .6, .5, c)
    m.poly('plain', [(-.44, .545 if m.q else .59, -.44), (.44, .545 if m.q else .59, -.44), (.44, .545 if m.q else .59, .44), (-.44, .545 if m.q else .59, .44)], '#3a2c20', (0, 1, 0))
    leaves(m, (0, .66, 0), (.5, .25, .5), 46, .3, ['#3f6b2c', '#55823a', '#6a9446'], weight=.2)
    g = pi * (3 - math.sqrt(5)); N = m.n(8, 30, 48)
    for i in range(N):
        t = (i + .5) / N; r = math.sqrt(t) * .4; a = i * g; y = .93 - 1.05 * r * r + m.rng.uniform(-.02, .035)
        d = (cos(a) * r, 1 - r, sin(a) * r)
        bloom(m, 'paint', (cos(a) * r, min(y, .96) - m.n(.035, 0, 0), sin(a) * r), m.rng.uniform(.045, .06) * m.n(1.6, 1, .95), add(d, (m.rng.uniform(-.25, .25), 0, m.rng.uniform(-.25, .25))), shade=m.rng.uniform(.82, 1))


def flower_trough(m):
    m.shade(foot(.14, .72, -.1))
    W, L, H = .34, 1.1, .42
    if m.q:
        for sx in (-1, 1):
            for i in range(3): m.box('paint', (sx * (W / 2 - .012), -.032 + i * .134, 0), (.022, .131, L - .07), (.96,) * 3, b=.005, vary=.05)
        for sz in (-1, 1):
            for i in range(3): m.box('paint', (0, -.032 + i * .134, sz * (L / 2 - .024)), (W - .06, .131, .022), (.96,) * 3, b=.005, vary=.05)
            for sx in (-1, 1): m.box('paint', (sx * (W / 2 - .02), .1, sz * (L / 2 - .02)), (.04, .4, .04), (.9,) * 3, b=.005)
        for sx in (-1, 1): m.box('paint', (sx * (W / 2 - .025), .31, 0), (.05, .02, L), (1,) * 3, b=.005)
        for sz in (-1, 1): m.box('paint', (0, .31, sz * (L / 2 - .025)), (W - .1, .02, .05), (1,) * 3, b=.005)
        for z in (-.3, .3): m.box('iron', (0, .1, z), (W + .0, .39, .018), '#2a2c30', skip='+y')
    else: m.box('paint', (0, .11, 0), (W, H, L), (.95,) * 3)
    m.poly('plain', [(-.14, .285, -.52), (.14, .285, -.52), (.14, .285, .52), (-.14, .285, .52)], '#3a2c20', (0, 1, 0)) if m.q else None
    for j in range(3):
        z = j * .34 - .34; leaves(m, (0, .315, z), (.17, .11, .2), 16, .17, ['#44702e', '#5a8a3c', '#739c4a'], weight=.16, seed=j + 1)
        N = m.n(3, 13, 22); g = pi * (3 - math.sqrt(5))
        for i in range(N):
            t = (i + .5) / N; r = math.sqrt(t); a = i * g + j; x, zz = cos(a) * r * .15, sin(a) * r * .165
            bloom(m, f'paint-bloom-{j + 1}', (x, m.n(.415, .438, .438) - .1 * r * r + m.rng.uniform(-.015, .012), z + zz), m.rng.uniform(.028, .038) * m.n(1.9, 1, .95), (cos(a) * r, 1.1 - r * .7, sin(a) * r), shade=m.rng.uniform(.82, 1), petals=5)
    # Trailers over the front and back.
    if m.q:
        for sx in (-1, 1):
            for i in range(6 if m.q == 1 else 11):
                z = m.rng.uniform(-.48, .48); m.leaf_card((sx * .175, m.rng.uniform(.2, .29), z), .15, .16, (sx, .3, 0), m.rng.choice(['#4c7a32', '#6a9446']), 1, .12, m.rng.uniform(-.4, .4))


def chair(m, metal, wood):
    """A folding bistro chair, facing -x (its back at +x), 0.44 across; the seat's middle over 0, 0."""
    n = m.n(3, 4, 8); r = .0095
    if m.q == 0:
        m.box('iron', (0, .45, 0), (.38, .025, .4), wood); m.box('iron', (.2, .72, 0), (.02, .26, .4), wood)
        for x in (-.16, .18):
            for z in (-.18, .18): m.beam('iron', (x, 0, z), (x, .45, z), .025, .025, metal, ends=False)
        return
    for z in (-.19, .19):
        m.tube('iron', curve([(-.19, 0, z), (.0, .25, z), (.165, .47, z), (.205, .62, z), (.225, .87, z)], m.n(1, 2, 5)), r, n, metal)     # the back's upright runs on to the front foot
        m.tube('iron', [(.2, 0, z * .9), (-.17, .44, z * .9)], r, n, metal)
    for x, y, w in ((-.185, .012, .19), (.195, .012, .171), (.225, .865, .19)): m.tube('iron', [(x, y, -w), (x, y, w)], r, n, metal)
    for i in range(6):
        m.box('timber-z', (-.17 + i * .064, .455 - .004 * sin(i / 5 * pi) * 2, 0), (.05, .016, .42), wood, b=m.n(0, 0, .004), vary=.08, skip='')
    for y, x in ((.64, .2), (.79, .208)):
        k = m.n(1, 2, 6)            # two bowed slats for the back
        for i in range(k):
            a, b = -1 + 2 * i / k, -1 + 2 * (i + 1) / k
            f = lambda t: (x + .022 * (1 - t * t), y, t * .2)
            m.beam('timber-z', f(a), f(b), .014, .075, wood, ends=k == 1 or i in (0, k - 1))


def cafe_table(m):
    m.shade(foot(.1, .7)); iron = '#2f3a36'
    n = m.n(8, 20, 40)
    # A marble top with a brass band, on a cast pedestal of three feet.
    m.lathe('marble', [(0, .722), (.43, .722), (.445, .73), (.45, .74), (.45, .752), (.445, .76), (0, .76)] if m.q == 2 else [(0, .722), (.445, .722), (.45, .738), (.447, .76), (0, .76)] if m.q else [(.45, .72), (.45, .76), (0, .76)], n, '#ece7dc', crease=30)
    if m.q: m.lathe('gilt', [(.447, .728), (.4535, .731), (.4535, .751), (.449, .754)] if m.q == 2 else [(.453, .729), (.453, .752)], n, '#b08c3e')
    m.lathe('iron', lean(m, [(.055, .06), (.05, .12), (.032, .16), (.028, .4), (.042, .43), (.028, .46), (.028, .62), (.05, .69), (.12, .72)], .006) if m.q else [(.04, 0), (.04, .72)], m.n(4, 8, 18), iron)
    if m.q:
        for i in range(3):
            a = 2 * pi * i / 3 + 1.6
            m.tube('iron', curve([(0, .15, 0), (.1 * cos(a), .13, .1 * sin(a)), (.2 * cos(a), .06, .2 * sin(a)), (.29 * cos(a), .018, .29 * sin(a))], m.n(1, 2, 6)), [.03] * (m.n(1, 2, 6) * 2) + [.018] * (m.n(1, 2, 6) + 1), m.n(3, 5, 12), iron, flat=1.2)
    for a in (.6, 2.5, 4.4):
        with m.at((.73 * cos(a), 0, .73 * sin(a)), yaw=math.degrees(a)): chair(m, iron, '#a87c4e')
    if m.q:         # two coffees and a menu
        for a, r in ((.75, .25), (2.6, .27)):
            with m.at((r * cos(a), .76, r * sin(a))):
                m.lathe('plain', [(0, .001), (.035, .002), (.062, .012), (.06, .015), (.036, .006), (.0, .006)] if m.q == 2 else [(.03, .001), (.062, .013), (.0, .006)], m.n(6, 8, 20), '#8fa9b4')
                m.lathe('plain', [(.018, .008), (.03, .025), (.036, .05), (.034, .05), (.028, .038), (0, .038)], m.n(6, 7, 20), ['#8fa9b4'] * 4 + ['#3a2214'] * 2)
    parasol(m, 'paint', 1.37, 2.12, 2.55, twist=.35, foot_y=.7)


def quay_table(m):
    m.shade(foot(.1, .7)); steel, n = '#4a4f54', m.n(8, 18, 40)
    if m.q:
        k = 9
        for i in range(k):            # the top's boards, cut to a round
            x0, x1 = -.44 + .88 * i / k + .004, -.44 + .88 * (i + 1) / k - .004
            f = lambda x: math.sqrt(max(0, .45 ** 2 - x * x)); st = m.n(1, 2, 4)
            o = [(x0 + (x1 - x0) * j / st, f(x0 + (x1 - x0) * j / st)) for j in range(st, -1, -1)]; o = o + [(x, -y) for x, y in reversed(o)]
            with m.at((0, .74, 0), pitch=-90): m.plate('boards', o, -.02, .015 + (.0), mul('#d9d0bd', m.rng.uniform(.9, 1.06)), b=m.n(0, 0, .004))
        m.lathe('iron', [(.41, .7), (.43, .7), (.43, .72), (.41, .72)], n, steel, crease=20)
        for a in (0, 90): 
            with m.at((0, .71, 0), yaw=a): m.box('iron', (0, 0, 0), (.82, .02, .03), steel)
    else: m.lathe('boards', [(.45, .72), (.45, .755), (0, .755)], n, '#d9d0bd')
    m.lathe('iron', lean(m, [(.3, 0), (.3, .02), (.28, .035), (.08, .05), (.05, .08), (.04, .12), (.036, .68), (.07, .705)], .01) if m.q else [(.05, 0), (.05, .72)], m.n(4, 14, 24), steel)
    for a in (.6, 2.7, 4.6):          # barrel stools with leather tops
        with m.at((.75 * cos(a), 0, .75 * sin(a))):
            nn = m.n(6, 12, 24)
            m.lathe('staves', lean(m, [(.145, 0), (.17, .1), (.18, .2), (.172, .31), (.152, .4)], .004), nn, mul('#8a6440', .9)) if m.q else m.lathe('staves', [(.15, 0), (.18, .2), (.15, .4)], nn, '#8a6440')
            if m.q:
                for y, r in ((.05, .16), (.12, .176), (.29, .1775), (.36, .165)): m.lathe('iron', [(r + .001, y - .014), (r + .004, y), (r, y + .014)] if m.q == 2 else [(r + .003, y - .014), (r + .003, y + .014)], nn, '#5b5f64')
            m.lathe('plain', [(.155, .4), (.172, .405), (.18, .425), (.172, .443), (.12, .452), (0, .455)] if m.q == 2 else [(.165, .4), (.18, .425), (.165, .446), (0, .455)] if m.q else [(.17, .4), (.17, .44), (0, .455)], nn, ['#3f5a66', '#48646f', '#53717d', '#5b7a86', '#628390', '#628390'] if m.q == 2 else ['#3f5a66', '#53717d', '#5b7a86', '#628390'] if m.q else '#53717d')
    parasol(m, 'paint', 1.18, 1.97, 2.35, twist=.2, foot_y=.7, pole=('steel', '#d5d8da', .02))


def valance(m, stripes, x, y, z0, z1, drop, out, along='z'):
    """An awning's hanging edge: each stripe cut to a round scallop."""
    k = len(stripes); st = m.n(1, 3, 8)
    for i, (mat, c) in enumerate(stripes):
        a, b = z0 + (z1 - z0) * i / k, z0 + (z1 - z0) * (i + 1) / k
        pts = [(a, y), (b, y)] + [(b + (a - b) * j / st, y - drop * (.62 + .38 * sin(pi * j / st))) for j in range(st + 1)]
        P = [(x, p[1], p[0]) if along == 'z' else (p[0], p[1], x) for p in pts]
        m.poly2(mat, P, mul(c, .9), out)


def canopy(m, stripes, x0, y0, x1, y1, z0, z1, sag=.03):
    """A striped cloth from (x0, y0) up to (x1, y1), sagging between its rails, with a pale underside."""
    st, k = m.n(1, 3, 8), len(stripes); nn = norm((-(y1 - y0), x1 - x0, 0))
    def P(t, z, d=0): return (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t - sag * 4 * t * (1 - t) - d, z)
    def N(t): return norm((-(y1 - y0) + sag * 4 * (1 - 2 * t), x1 - x0, 0))
    for i, (mat, c) in enumerate(stripes):
        a, b = z0 + (z1 - z0) * i / k, z0 + (z1 - z0) * (i + 1) / k
        for j in range(st):
            t0, t1 = j / st, (j + 1) / st
            m.poly(mat, [P(t0, a), P(t0, b), P(t1, b), P(t1, a)], c, [N(t0), N(t0), N(t1), N(t1)])
            if m.q: m.poly(mat, [P(t0, a, .012), P(t1, a, .012), P(t1, b, .012), P(t0, b, .012)], mul(c, .62), mulv(nn, -1))


def crate(m, mat, c, size, col, yaw=0, slats=3, lid=True, post=.035, gap=.018, inside=None):
    """A slatted box standing on c."""
    w, h, d = size
    with m.at(c, yaw=yaw):
        if m.q == 0: m.box(mat, (0, h / 2, 0), size, col, skip='-y'); return
        t = .016; sh = (h - gap * (slats - 1)) / slats
        for sx in (-1, 1):
            for sz in (-1, 1): m.box(mat, (sx * (w / 2 - t - post / 2), h / 2, sz * (d / 2 - t - post / 2)), (post, h - .005, post), mul(col, .8), skip='-y')
        for i in range(slats):
            y = sh / 2 + i * (sh + gap)
            for s in (-1, 1):
                m.box(mat, (s * (w / 2 - t / 2), y, 0), (t, sh, d), col, b=m.n(0, 0, .004), vary=.12)
                m.box(mat, (0, y, s * (d / 2 - t / 2)), (w - 2 * t, sh, t), col, b=m.n(0, 0, .004), vary=.12, skip='-x +x')
        if lid:
            k = max(3, round(w / .16)); sw = w / k
            for i in range(k): m.box(mat, (-w / 2 + sw * (i + .5), h - t / 2 + .001, 0), (sw - .012, t, d), col, b=m.n(0, 0, .004), vary=.12)
            for z in (-d / 2 + .09, d / 2 - .09): m.box(mat, (0, h + t / 2 - .003, z), (w, t, .07), mul(col, .92), b=m.n(0, 0, .004), skip='-y')
        m.box('plain', (0, h * .46 if lid else h * .3, 0), (w - .05, h * .9 if lid else h * .58, d - .05), '#1d1712', skip='-y') if inside is None else inside(m)


def fish(m, c, l, col, yaw, belly='#a9b3b6', spots=None):
    """A fish lying on its side, l long, its head at -x: dark along the back (+z), silver under, a gill's edge behind the
    head, a forked tail, fins and a ringed eye. Only what shows over the ice it lies on is drawn."""
    n = m.n(2, 3, 8); back = mul(col, .55)
    # along the body: where, half its depth, how thick it lies, how far its middle is off the line
    S = [(0, .012, .01, 0), (.07, .07, .05, 0), (.2, .125, .082, 0), (.24, .132, .086, 0), (.42, .14, .09, .004), (.62, .098, .066, .006), (.8, .042, .03, .004), (.87, .036, .014, 0)]
    if m.q == 2: S = [S[0], (.03, .042, .032, 0), S[1], (.13, .102, .07, 0), S[2], (.215, .131, .087, 0), S[3], (.33, .14, .09, .002), S[4], (.52, .124, .081, .006), S[5], (.71, .068, .047, .006), S[6], S[7]]
    if m.q == 1: S = [S[0], S[1], S[2], S[3], S[4], S[5], S[7]]
    def P(k, j):
        t, d, h, o = S[k]; w = pi * j / n; x = (t - .5) * l; z = (o + d * cos(w)) * l; y = h * l * 1.25 * sin(w)
        f = (cos(w) + 1) / 2; k2 = max(0, min(1, (f - .3) * 2.2)); cc = mix(belly, back, k2)
        if .3 < f < .75: cc = mix(cc, col, .55)
        if t in (.2, .215): cc = mul(cc, .62)                       # the gill's edge
        elif t < .2: cc = mul(mix(cc, col, .3), .92)
        return (x, y, z), norm((0, sin(w) / .7, cos(w))), mul(cc, .55 + .5 * sin(w) ** .5 if 0 < j < n else .55)
    with m.at(c, yaw=yaw):
        for k in range(len(S) - 1):
            for j in range(n):
                q = [P(k, j), P(k, j + 1), P(k + 1, j + 1), P(k + 1, j)]; m.poly('plain', [v[0] for v in q], [v[2] for v in q], [v[1] for v in q])
        x, e = .355 * l, .03 * l; T = mul(col, .7); tip = mul(col, .42)
        for sz in (-1, 1): m.poly('plain', [(x, .016 * l, 0), (x + .02 * l, .01 * l, sz * .035 * l), (.5 * l, .012 * l, sz * .135 * l), (.445 * l, .014 * l, 0)], [T, T, tip, mul(T, .85)], (0, 1, 0))
        if m.q == 0: return
        m.poly('plain', [(-.17 * l, .02 * l, .125 * l), (-.08 * l, .012 * l, .2 * l), (.1 * l, .012 * l, .155 * l), (.13 * l, .018 * l, .1 * l)], [T, tip, tip, T], (0, 1, 0))       # the back's fin
        m.poly('plain', [(-.02 * l, .02 * l, -.12 * l), (.05 * l, .012 * l, -.185 * l), (.09 * l, .02 * l, -.1 * l)], [T, tip, T], (0, 1, 0))
        m.poly('plain', [(-.25 * l, .112 * l, -.015 * l), (-.13 * l, .117 * l, -.075 * l), (-.12 * l, .122 * l, -.02 * l)], [mul(T, 1.1), tip, T], (0, 1, 0))                      # the side's
        ex, ey, ez = -.405 * l, .07 * l, .018 * l; k = m.n(4, 5, 10); r = .021 * l
        ring = [(ex + r * cos(2 * pi * i / k), ey, ez + r * sin(2 * pi * i / k)) for i in range(k)]
        m.poly2('plain', ring, '#d8c88a', (0, 1, 0)); m.poly2('plain', [(ex + (p[0] - ex) * .62, ey + .0016, ez + (p[2] - ez) * .62) for p in ring], '#0d0e10', (0, 1, 0))
        if spots:
            for i in range(m.n(0, 4, 11)):
                w = .3 + .5 * (i % 3) / 2; t = .3 + .42 * i / m.n(1, 3, 10); d = .14 if t < .5 else .1
                p = ((t - .5) * l, d * .66 * l * 1.25 * sin(w * 1.5) + .004, d * l * cos(w * 1.5)); g = .011 * l
                m.poly('plain', [(p[0] - g, p[1], p[2]), (p[0], p[1] - .3 * g, p[2] + g), (p[0] + g, p[1], p[2]), (p[0], p[1] + .3 * g, p[2] - g)], spots, norm((0, 1, .5)))


def fish_stall(m):
    m.shade(foot(.2, .62)); steel = '#9ba0a5'
    for x in (-.9, .9):
        for z in (-1.4, 1.4):
            m.tube('steel', [(x, 0, z), (x, 2.18 if x < 0 else 2.26, z)], .026, m.n(3, 6, 14), steel, caps=m.q == 2)
            if m.q: m.box('steel', (x, .01, z), (.14, .02, .14), mul(steel, .85), b=m.n(0, 0, .004), skip='-y')
    if m.q:
        for x, y in ((-.9, 2.16), (.9, 2.24)): m.tube('steel', [(x, y, -1.44), (x, y, 1.44)], .02, m.n(4, 5, 10), steel)
        for z in (-1.4, 0, 1.4): m.tube('steel', [(-1.1, 2.15, z), (1.1, 2.24, z)], .016, m.n(4, 4, 10), steel, caps=False)
        for z in (-1.4, 1.4): m.tube('steel', [(.9, .25, z), (-.9, 1.1, z)], .012, m.n(3, 4, 8), steel, caps=False)
    white, S = '#efece2', []
    for i in range(10): S.append(('paint', (1, 1, 1)) if i % 2 == 0 else ('canvas', rgb(white)))
    canopy(m, S, -1.13, 2.2, 1.13, 2.3, -1.5, 1.5, .02)
    valance(m, S, -1.135, 2.2, -1.5, 1.5, .2, (-1, 0, 0)); valance(m, S, 1.135, 2.3, -1.5, 1.5, .2, (1, 0, 0))
    # The counter: boards on a frame, a sloping steel tray of ice.
    wood = '#93734f'
    if m.q:
        for sx in (-1, 1):
            for i in range(13): m.box('planks', (sx * .5, .41, -1.2 + i * .2), (.022, .74, .19), wood, b=m.n(0, 0, .004), vary=.1, skip='-y')
        for sz in (-1, 1):
            for i in range(5): m.box('planks', (-.4 + i * .2, .41, sz * 1.29), (.19, .74, .022), wood, b=m.n(0, 0, .004), vary=.1, skip='-y')
        m.box('planks', (0, .05, 0), (1.06, .1, 2.62 - .03), mul(wood, .7), skip='-y')
    else: m.box('planks', (0, .4, 0), (1.04, .8, 2.6), wood, skip='-y')
    m.box('steel', (0, .81, 0), (1.1, .07, 2.6), '#c3c8cc', b=m.n(0, 0, .012))
    ice = lambda p: mix('#a3bac6', '#dde8ec', noise(p, 14))
    for i, blue in enumerate(('#2f6fa4', '#2f6fa4', '#2f6fa4')):
        z = -.85 + i * .85; w, d, h, y = .86, .7, .13, .845
        for sx in (-1, 1): m.box('plain', (sx * (w / 2 - .01), y + h / 2, z), (.02, h, d), blue, b=m.n(0, 0, .004), skip='-y')
        for sz in (-1, 1): m.box('plain', (0, y + h / 2, z + sz * (d / 2 - .01)), (w - .04, h, .02), blue, b=m.n(0, 0, .004), skip='-y -x +x')
        g = m.n(1, 5, 14)           # crushed ice, heaped
        def I(a, b): x, zz = -w / 2 + .02 + (w - .04) * a / g, z - d / 2 + .02 + (d - .04) * b / g; return (x, y + .085 + .03 * noise((x, 0, zz), 17) * (1 if 0 < a < g and 0 < b < g else 0), zz)
        for a in range(g):
            for b in range(g):
                q = [I(a, b), I(a, b + 1), I(a + 1, b + 1), I(a + 1, b)]; m.poly('plain', q[:3], [ice(p) for p in q[:3]]); m.poly('plain', [q[0], q[2], q[3]], [ice(q[0]), ice(q[2]), ice(q[3])])
        kinds = [('#54788c', .37, 5, None), ('#d2583f', .34, 5, None), ('#8a8a5e', .36, 5, '#4c4a2c')][i]
        if m.q:                     # laid head to tail in a row, each a little askew on its ice
            for k in range(4 if m.q == 1 else 5):
                for side in (-1, 1):
                    fish(m, (side * .195 + m.rng.uniform(-.015, .015), y + .1, z - .235 + (.156 if m.q == 1 else .118) * k + .02 * side), kinds[1] * m.rng.uniform(.94, 1.06), mul(kinds[0], m.rng.uniform(.88, 1.12)), m.rng.uniform(-9, 9) + (0 if side < 0 else 180), spots=kinds[3])
            with m.at((-.4, y + .1, z + .27), roll=-12):       # its price, on a card
                m.box('plain', (0, .1, 0), (.008, .1, .15), '#22282c'); m.box('plain', (-.0055, .115, 0), (.002, .014, .1), '#e9e7df'); m.box('plain', (-.0055, .088, .01), (.002, .012, .07), '#e9e7df')
        else: m.box('plain', (0, y + .1, z), (.6, .03, .5), kinds[0])


def market_stall(m):
    m.shade(foot(.22, .6)); wood = '#93734f'
    for x in (-.65, .65):
        for z in (-1.2, 1.2):
            top = 2.4 + .3 * (x + .9) / 1.8 - .05; m.box('timber-post', (x, top / 2, z), (.075, top, .075), wood, b=m.n(0, 0, .008), vary=.05, skip='-y')
    if m.q:
        for x in (-.65, .65): m.box('timber-z', (x, 2.4 + .3 * (x + .9) / 1.8 - .09, 0), (.05, .07, 2.86), wood, b=m.n(0, 0, .006))
        for z in (-1.2, 1.2):
            m.beam('timber-x', (-.88, 2.345, z), (.88, 2.635, z), .045, .045, wood)
            for x in (-.65, .65): m.beam('timber-x', (x, 2.0, z * .99), (x, 2.4 + .3 * (x + .9) / 1.8 - .08, z * .99 - math.copysign(.34, z)), .04, .04, mul(wood, .9))
    S = [('paint-stripe', (1, 1, 1)) if i % 2 == 0 else ('canvas', rgb('#f0ece0')) for i in range(10)]
    canopy(m, S, -.9, 2.42, .9, 2.7, -1.5, 1.5, .035)
    valance(m, S, -.9, 2.42, -1.5, 1.5, .2, (-1, 0, 0)); valance(m, S, .9, 2.7, -1.5, 1.5, .16, (1, 0, 0))
    if m.q:
        for sx in (-1, 1):
            for i in range(4): m.box('planks-z', (sx * .69, .115 + i * .21, 0), (.022, .2, 2.56), wood, b=m.n(0, 0, .005), vary=.13)
        for sz in (-1, 1):
            for i in range(4): m.box('planks-x', (0, .115 + i * .21, sz * 1.27), (1.36, .2, .022), wood, b=m.n(0, 0, .005), vary=.13)
            for sx in (-1, 1): m.box('timber-post', (sx * .67, .43, sz * 1.25), (.06, .86, .06), mul(wood, .85), skip='-y')
        for i in range(5): m.box('planks-z', (-.56 + i * .28, .885, 0), (.272, .03, 2.6), mul(wood, 1.08), b=m.n(0, 0, .005), vary=.08)
        m.box('plain', (0, .5, 0), (1.3, .7, 2.46), '#17120d', skip='-y')
    else: m.box('planks', (0, .45, 0), (1.4, .9, 2.6), wood, skip='-y')
    # A cloth in the stall's colour hung over the counter's front edge, and cards of it in the trays.
    z0, z1, k = -1.29, 1.29, m.n(1, 9, 24)
    fold = lambda z, d: -.706 - (.006 + d * (.012 + .010 * sin(z * 21) + .006 * sin(z * 47 + 1))) * (1 if m.q else 0)
    for i in range(k):
        a, b = z0 + (z1 - z0) * i / k, z0 + (z1 - z0) * (i + 1) / k; ln = lambda z: .30 + (.012 * sin(z * 5) if m.q else 0)
        T = lambda z: (.88 + .12 * sin(z * 21),) * 3; nn = lambda z: norm((-1, .1, .22 * cos(z * 21)))
        m.poly('paint', [(fold(a, 0), .904, a), (fold(b, 0), .904, b), (-.56, .904, b), (-.56, .904, a)], (.97,) * 3, (0, 1, 0))
        m.poly('paint', [(fold(a, 1), .904 - ln(a), a), (fold(b, 1), .904 - ln(b), b), (fold(b, 0), .904, b), (fold(a, 0), .904, a)], [T(a), T(b), (.95,) * 3, (.95,) * 3], [nn(a), nn(b), norm((-1, .6, 0)), norm((-1, .6, 0))])
    # The goods: trays of fruit in its own colours, greens and loaves in baskets.
    R = m.rng
    def fruit(x, z, r, cols, long=1., stalk='#4c4a22', w=.5, d=.42):
        t, h = .014, .1
        for sx in (-1, 1): m.box('planks-z', (x + sx * (w / 2 + t / 2), .904 + h / 2, z), (t, h, d + 2 * t), '#b99a6c', vary=.08, skip='-y')
        for sz in (-1, 1): m.box('planks-x', (x, .904 + h / 2, z + sz * (d / 2 + t / 2)), (w, h, t), '#b99a6c', vary=.08, skip='-x +x -y')
        m.poly('plain', [(x - w / 2, .955, z - d / 2), (x + w / 2, .955, z - d / 2), (x + w / 2, .955, z + d / 2), (x - w / 2, .955, z + d / 2)], mul(cols[0], .3), (0, 1, 0))
        nx, nz = int(w / (2 * r * long) + .15), int(d / (1.8 * r) + .15); sx, sz = w / nx, d / nz
        def one(px, py, pz):
            c = rgb(R.choice(cols)); k = R.uniform(.88, 1.04); tilt, yaw = R.uniform(-28, 28), R.uniform(-30, 30); blush = R.uniform(0, 6)
            def col(q):
                if stalk and q[1] > .97: return mix(c, stalk, .75)
                g = mul(c, k * (.62 + .42 * max(0, q[1] * .75 + .25))); return mix(g, cols[-1], .35 * max(0, cos(math.atan2(q[2], q[0]) - blush)))
            with m.at((px, py, pz), yaw=yaw, roll=tilt): m.ball('plain', (0, 0, 0), (r * long, r * .94, r), m.n(4, 5, 9), m.n(1, 2, 4), col, bottom=m.n(0, -.12, -.5))
        for i in range(nx):
            for j in range(nz): one(x - w / 2 + sx * (i + .5) + R.uniform(-.005, .005), .955 + r * .5 + R.uniform(-.004, .006), z - d / 2 + sz * (j + .5) + R.uniform(-.005, .005))
        for i in range(nx - 1):         # a second layer in the hollows
            for j in range(nz - 1):
                if m.q == 1 and (i + j) % 2: continue
                one(x - w / 2 + sx * (i + 1), .955 + r * 1.75 + R.uniform(-.005, .005), z - d / 2 + sz * (j + 1))
    if m.q:
        fruit(-.33, -1.0, .064, ['#e0761c', '#e88524', '#d96a16']); fruit(-.33, -.5, .064, ['#a81f22', '#b52a26', '#8f1a1f', '#d9a03a']); fruit(-.33, 0, .056, ['#e3bd2c', '#ecca3c', '#d8ae24'], 1.28, None)
        fruit(.3, -1.0, .064, ['#7f9f36', '#8fae42', '#719030', '#b9b84a']); fruit(.3, -.5, .058, ['#4a2346', '#58294f', '#3a1c3c'], 1.2); fruit(.3, 0, .064, ['#d98a4a', '#e09a55', '#c4502f'])
        for x, z, kind in ((-.33, .62, 0), (.3, .62, 1), (-.33, 1.05, 1), (.3, 1.05, 0)):
            r = .205
            m.lathe_at('straw', (x, 0, z), [(r * .72, .9), (r * .9, .96), (r, 1.03), (r * 1.03, 1.045), (r * .96, 1.045), (r * .86, .98)] if m.q == 2 else [(r * .72, .904), (r * 1.02, 1.04), (r * .95, 1.045), (r * .84, .97)], m.n(6, 9, 24), '#b28e58', warp=lambda a, y, q: q * (1 + .02 * cos(a * 14)) if m.q == 2 else q)
            if kind == 0:
                for i in range(m.n(0, 4, 5)):
                    a = i * 2 * pi / (4 if m.q == 2 else 3); p = (x, 1.08, z) if i == (4 if m.q == 2 else 3) else (x + .1 * cos(a), 1.02, z + .1 * sin(a))
                    m.ball('plain', p, (.088, .075, .088), m.n(5, 6, 14), m.n(2, 2, 6), lambda q: mix('#4d7a30', '#a9c46a', max(0, q[1]) * .8 + .1), warp=.13, seed=i, bottom=m.n(0, -.3, -.8))
            else:
                for i in range(m.n(0, 4, 5)):
                    with m.at((x + (i % 3 - 1) * .1, 1.025 + .05 * (i > 2), z + (.03 if i > 2 else 0)), yaw=8 * i - 12):
                        m.ball('plain', (0, 0, 0), (.05, .045, .15), m.n(5, 6, 12), m.n(2, 2, 6), lambda q: mix('#8f5a28', '#d9a35c', max(0, q[1])), warp=.05, seed=i, bottom=m.n(0, -.3, -.8))
        for z in (-1.0, -.5, 0):        # what they cost
            with m.at((-.6, .93, z), roll=-14): m.box('paint', (0, .055, 0), (.006, .085, .13), (1,) * 3); m.box('plain', (-.0045, .062, 0), (.002, .016, .08), '#26282c', skip='+x')
    else:
        for z, c in ((-1.0, '#d9741f'), (-.5, '#a32824'), (0, '#dcb52e')): m.box('plain', (-.33, .98, z), (.5, .13, .43), c, skip='-y')
        m.box('plain', (.32, .97, -.5), (.55, .12, 1.4), '#7a6a3c', skip='-y'); m.box('plain', (0, .98, .85), (1.0, .16, .7), '#8f8a4c', skip='-y')


def quay_crates(m):
    m.shade(foot(.12, .6)); m.shade(mottle(.08, 4))
    crate(m, 'planks', (0, 0, 0), (.9, .7, .9), '#c2a070', 0, 4)
    crate(m, 'painted-planks', (0, 0, -1.1), (.9, .7, .9), '#3d678c', math.degrees(-.2), 4)
    crate(m, 'planks', (0, 0, -2.2), (.9, .7, .9), '#b8935f', math.degrees(-.4), 4)
    # Beside them a heap of green trawl net, its floats and a coil of rope.
    k, l = m.n(9, 18, 36), m.n(3, 5, 10); c = (0, -.02, 1.6)
    net = lambda d: mul(mix('#2f6b55', '#5a9c80', max(0, min(1, .25 + d[1] * .7))), .85 + .3 * noise((d[0] * 9, d[1] * 9, d[2] * 9)))
    with m.at(c, yaw=math.degrees(-.4)):
        m.ball('net', (0, 0, 0), (.8, .5, .7), k, l, net, warp=.13, bottom=0, seed=3)
        if m.q:
            R = m.rng
            for i in range(m.n(0, 6, 9)):            # folds and loose loops lying over the heap
                a, s = i * .7, R.uniform(.45, .85); p = []
                for j in range(7 if m.q == 1 else 14):
                    t = -1 + 2 * j / (6 if m.q == 1 else 13); x, z = .8 * .93 * (t * cos(a) - s * .55 * sin(a)), .7 * .93 * (t * sin(a) + s * .55 * cos(a)); u = 1 - (x / .8) ** 2 - (z / .7) ** 2
                    if u > .02: p.append((x, .5 * math.sqrt(u) * 1.02 + .01, z))
                if len(p) > 2: m.tube('net', p, .022, m.n(3, 4, 8), mul('#4b8d72', R.uniform(.75, 1.15)))
            for i in range(9):
                a = i * 2.4; r = .3 + .05 * (i % 5); x, z = .8 * r * 1.5 * cos(a), .7 * r * 1.5 * sin(a); u = max(.03, 1 - (x / .8) ** 2 - (z / .7) ** 2)
                m.ball('plain', (x, .5 * math.sqrt(u) + .03, z), (.062, .055, .062), m.n(5, 6, 14), m.n(2, 3, 8), mul('#d9812e' if i % 3 else '#d8c23a', R.uniform(.8, 1)), bottom=m.n(0, -.25, -1))
            pts = []
            N = 25 if m.q == 1 else 100
            for i in range(N): a = i / N * 2 * pi * 4; r = .19 - .008 * (i / N * 4); pts.append((-.05 + r * cos(a), .53 + .017 * (i / N * 4) + .004 * sin(a * 3), .02 + r * sin(a)))
            m.tube('hemp', pts, .017, m.n(3, 4, 7), '#b79f73', caps=m.q == 2)


def fountain(m, R=2.4):
    big = R > 3; stone = '#d2c9b7'
    m.shade(foot(.16, .66)); m.shade(mottle(.09, 2.5))
    m.shade(lambda p, n, mt: 1 - .3 * noise((math.atan2(p[2], p[0]) * R * 3, p[1] * .8, 0), 2.2) * max(0, 1 - n[1]) if mt == 'granite' else 1)     # the water's streaks down the stone
    n = m.n(10, 28, 60) + (4 if big and m.q == 2 else 0)
    # The basin: a moulded foot, a panelled wall, a broad rolled rim.
    w = R - .19
    P = [(R, 0), (R, .07), (R - .035, .1), (R - .075, .115), (w + .02, .17), (w, .2), (w - .01, .47), (w + .02, .5), (w + .07, .54), (w + .1, .56), (R - .035, .575), (R, .615), (R, .68), (R - .025, .725), (R - .07, .75), (R - .33, .75), (R - .37, .735), (R - .385, .7), (R - .385, .5)]
    m.lathe('granite', lean(m, P, .012) if m.q else [(R, 0), (w, .15), (w, .5), (R, .6), (R, .75), (R - .385, .75), (R - .385, .6)], n, stone)
    k = 12 if big else 8
    if m.q:
        for i in range(k):            # piers round the wall, a raised panel between each pair
            a = 360 * i / k
            with m.at(yaw=a):
                m.box('granite', (w + .025, .335, 0), (.09, .39, .22), mul(stone, 1.04), b=m.n(0, 0, .012), skip='-x -y +y')
            hw = pi / k; r = w + .014; st = m.n(1, 2, 6); a0, a1 = math.radians(-a) + .36 * hw * 1.0, math.radians(-a) + 2 * hw - .36 * hw
            for j in range(st):
                b0, b1 = a0 + (a1 - a0) * j / st, a0 + (a1 - a0) * (j + 1) / st; y0, y1, e = .245, .43, .016
                f = lambda t, y, rr=r: (rr * cos(t), y, rr * sin(t)); nn = lambda t: (cos(t), 0, sin(t))
                m.poly('granite', [f(b0, y0), f(b1, y0), f(b1, y1), f(b0, y1)], mul(stone, 1.03), [nn(b0), nn(b1), nn(b1), nn(b0)])
                for ya, yb, ny in ((y1, y1 + e, 1), (y0, y0 - e, -1)): m.poly('granite', [f(b0, ya), f(b1, ya), f(b1, yb, w - .012), f(b0, yb, w - .012)], mul(stone, .86 if ny < 0 else 1.05), [norm((cos(t), ny, sin(t))) for t in (b0, b1, b1, b0)])
    # The water, darker towards the middle, paler where the streams break it.
    y, rw = .665, R - .384; br, tr = R * .42, R * .2; land = br + .2
    deep, pale = '#2f6a78', '#7fb2ba'
    rings = [(.3, deep), (land * .8, '#38747f'), (land, pale), (land * 1.14, '#4a8893'), (rw, '#3a7884')] if m.q == 2 else [(.3, deep), (land * .85, '#38747f'), (land, pale), (rw, '#3a7884')] if m.q else [(.3, deep), (rw, '#3f7c88')]
    for (a, ca), (b, cb) in zip(rings, rings[1:]): m.lathe('water', [(b, y), (a, y)], n, [cb, ca], crease=0)
    # The pedestal, a turned baluster, the lower bowl.
    def turn(pts, nn, f=None): m.lathe('granite', pts, nn, stone, warp=f)
    s = 1.18 if big else 1.; nb = m.n(6, 14, 32)
    turn(lean(m, [(.42 * s, .5), (.42 * s, .8), (.4 * s, .84), (.34 * s, .86), (.33 * s, .93), (.27 * s, .97), (.2 * s, 1.05), (.185 * s, 1.15), (.22 * s, 1.35), (.27 * s, 1.52), (.275 * s, 1.62), (.23 * s, 1.75), (.17 * s, 1.87), (.155 * s, 1.95), (.2 * s, 1.99), (.21 * s, 2.03), (.165 * s, 2.07), (.16 * s, 2.14), (.22 * s, 2.2)], .013) if m.q else [(.42 * s, .6), (.2 * s, 1.1), (.27 * s, 1.55), (.18 * s, 2.2)], nb)
    lobes = 12 if big else 8
    def gad(a, yy, r): return r * (1 + .03 * cos(a * lobes * 2)) if m.q == 2 and 2.28 < yy < 2.62 else r
    nl = m.n(6, 22, 60) if not big else m.n(6, 19, 64)
    turn(lean(m, [(.22 * s, 2.2), (.3 * s, 2.215), (br * .55, 2.29), (br * .8, 2.42), (br * .92, 2.56), (br * .945, 2.65), (br * .985, 2.67), (br, 2.7), (br, 2.735), (br * .985, 2.75), (br * .93, 2.75), (br * .9, 2.73), (br * .8, 2.62)], .014) if m.q else [(.22 * s, 2.2), (br * .7, 2.36), (br, 2.74)], nl, gad)
    m.lathe('water', [(br * m.n(1, .915, .915), 2.725 + m.n(.015, 0, 0)), (.14, 2.725)], nl, ['#5b97a1', '#38747f'], crease=0)
    turn(lean(m, [(.21 * s, 2.7), (.21 * s, 2.8), (.17 * s, 2.84), (.11 * s, 2.92), (.1 * s, 3.0), (.135 * s, 3.18), (.14 * s, 3.26), (.1 * s, 3.4), (.085 * s, 3.48), (.115 * s, 3.52), (.1 * s, 3.57), (.13 * s, 3.63)], .01) if m.q else [(.21 * s, 2.7), (.12 * s, 2.95), (.1 * s, 3.62)], m.n(4, 10, 28))
    turn(lean(m, [(.13 * s, 3.63), (tr * .6, 3.7), (tr * .88, 3.83), (tr * .97, 3.93), (tr, 3.96), (tr, 3.985), (tr * .97, 4.), (tr * .88, 4.), (tr * .8, 3.95)], .012) if m.q else [(.13 * s, 3.63), (tr, 3.98)], m.n(6, 14, 40))
    m.lathe('water', [(tr * m.n(1, .86, .86), 3.978), (.06, 3.978)], m.n(5, 14, 40), ['#6aa3ac', '#4a8893'], crease=0)
    # An artichoke on top.
    leaf = (lambda a, yy, r: r * (1 + .1 * abs(cos(a * 5 + yy * 40)))) if m.q == 2 else None
    turn(lean(m, [(.085, 3.95), (.085, 4.03), (.055, 4.06), (.05, 4.1), (.085, 4.15), (.105, 4.22), (.098, 4.3), (.07, 4.38), (.035, 4.45), (0, 4.5)], .008) if m.q else [(.08, 3.95), (.1, 4.2), (0, 4.5)], m.n(3, 8, 36), leaf)
    # Falling water: from each lip a stream that leaves level, narrows as it drops and breaks at the foot.
    def stream(a, r0, y0, r1, y1, wd):
        """A sheet wd wide over the lip that draws in as it drops and parts into strands."""
        k, S, sub_ = m.n(1 if r0 < br * .5 else 2, 4, 12), m.n(1, 3, 6), m.n(1, 1, 2); ph = m.rng.uniform(0, 6)
        def P(t, u, g):                 # t down the fall, u across it (-1 to 1), g the strand's own middle
            wv = wd * (1 - .52 * t ** .6) / 2; v = g + (u - g) * (1 - .55 * max(0, t - .22)) ; r = r0 + (r1 - r0) * t + .05 * wd * sin(g * 9 + ph) * t
            x = v * wv + .02 * wd * sin(t * 9 + g * 5 + ph) * t; b = -.12 * wd * v * v
            return ((r + b) * cos(a) - x * sin(a), y0 - (y0 - y1) * t * t + .004 * (1 - t), (r + b) * sin(a) + x * cos(a)), norm((cos(a) - v * .5 * sin(a), .25, sin(a) + v * .5 * cos(a)))
        for j in range(S):
            u0, u1 = -1 + 2 * j / S, -1 + 2 * (j + 1) / S; g = (u0 + u1) / 2; tone = m.rng.uniform(.8, 1)
            for i in range(k):
                for h in range(sub_):
                    a0, a1 = u0 + (u1 - u0) * h / sub_, u0 + (u1 - u0) * (h + 1) / sub_; q = [P(i / k, a0, g), P(i / k, a1, g), P((i + 1) / k, a1, g), P((i + 1) / k, a0, g)]
                    c = lambda t: mul(mix('#8fbcc6', '#f4f9fa', min(1, .15 + t * .95)), tone)
                    m.poly('falls', [x[0] for x in q], [c(i / k), c(i / k), c((i + 1) / k), c((i + 1) / k)], [x[1] for x in q])
    def splash(a, r, yy, s):
        c = (r * cos(a), yy, r * sin(a)); k = m.n(0, 4 if big else 5, 12)
        if not m.q: return
        for i in range(k):
            t0, t1 = 2 * pi * i / k, 2 * pi * (i + 1) / k; f = lambda t, q, h: add(c, (cos(t) * s * q, h, sin(t) * s * q))
            m.poly('falls', [add(c, (0, .055 * s / .12, 0)), f(t0, .45, .03), f(t1, .45, .03)], '#f7fbfb', (0, 1, 0))
            m.poly('water', [f(t0, .45, .028), f(t0, 1, .004), f(t1, 1, .004), f(t1, .45, .028)], ['#dcebed', '#79adb6', '#79adb6', '#dcebed'], (0, 1, 0))
    N = lobes
    for i in range(N if m.q else 5):
        a = 2 * pi * (i + .5) / (N if m.q else 5); stream(a, br * .985, 2.742, land, y, .3 if m.q else .24); splash(a, land, y, .2)
    for i in range(6 if m.q else 3):
        a = 2 * pi * i / (6 if m.q else 3) + .2; stream(a, tr * .985, 3.995, tr + (br - tr) * .42, 2.725, .16 if m.q else .13); splash(a, tr + (br - tr) * .42, 2.725, .11)
    # Lamps under the water round the pedestal, and the soft light over it.
    for i in range(4 if m.q else 0):
        a = 2 * pi * (i + .5) / 4
        with m.at((.62 * s * cos(a), .655, .62 * s * sin(a))): m.lathe('glow', [(.055, 0), (.05, .018), (0, .022)], m.n(5, 6, 14), ['#5a9fb4', '#8fcbd8', '#bfe6ec'])
    if m.q == 0: m.lathe('glow', [(.5 * s, .668), (.44 * s, .669)], 6, '#4c93a8', crease=0)
    halo(m, (0, 1.4, 0), .0272 if big else .0192, '#19435c')


def fountain_tiered(m): fountain(m, 3.4)


def flagpole(m):
    m.shade(foot(.4, .7)); st = '#aeaaa0'; white = '#e2e4e6'
    m.box('concrete', (0, .055, 0), (1.2, .11, 1.2), mul(st, .95), b=.015, skip='-y'); m.box('concrete', (0, .19, 0), (.86, .16, .86), st, b=.015, skip='-y'); m.box('concrete', (0, .28, 0), (.5, .04, .5), mul(st, 1.04), b=.01, skip='-y')
    if m.q:
        for x in (-.17, .17):
            for z in (-.17, .17): stud(m, 'steel', (x, .3, z), .018, .02, '#8c9096')
    n = m.n(5, 12, 20)
    m.lathe('steel', [(.15, .3), (.15, .32), (.095, .34), (.09, .5), (.075, .52), (.07, 2.5), (.058, 6), (.04, 8.72), (.055, 8.74), (.055, 8.79), (.03, 8.81)] if m.q else [(.09, .3), (.07, 3), (.04, 8.8)], n, white)
    m.ball('gilt' if m.q else 'plain', (0, 8.89, 0), .105, m.n(5, 12, 24), m.n(3, 8, 14), '#c9a13c')
    if m.q:         # the halyard, down to a cleat
        for z in (.075, -.02): m.tube('plain', [(.02, 8.7, z * .7), (.03, 5, z + .012), (.025, 1.35, z + .01)], .006, 3 if m.q == 1 else 5, '#d8d4c6', caps=False)
        m.tube('steel', [(.085, 1.22, .03), (.095, 1.28, .03), (.095, 1.42, .03), (.085, 1.48, .03)], .011, m.n(3, 5, 8), '#8c9096')
    # The flag: sea blue with a white wave across it, flying from the hoist.
    nx, bands = m.n(5, 12, 22), [(0, .36, '#1f5f8f'), (.36, .5, '#f0f2f0'), (.5, .64, '#2f9fb8'), (.64, 1, '#1f5f8f')]
    for y0, y1, c in bands:
        for i in range(nx):
            a, b = i / nx, (i + 1) / nx; w = lambda t: .045 * sin(t * 2 * pi) * (1 if 0 < 1 else 0)
            f = lambda t, y: (2.2 * t, 8.6 - .3 * t - 1.2 * y + (w(t) if 0 < y < 1 else 0), 0)
            sh = lambda t: mul(c, .9 + .1 * cos(t * 9))
            m.poly('flutter', [f(a, y1), f(b, y1), f(b, y0), f(a, y0)], [sh(a), sh(b), sh(b), sh(a)], (0, 0, 1), [(a, 0, a * .98), (b, 0, b * .98), (b, 0, b * .98), (a, 0, a * .98)])


def maypole(m):
    m.shade(foot(.3, .65))
    H, n = 11., m.n(6, 14, 24); cream, blue = '#ece4d2', '#3a6ea5'
    # The pole: painted white, a ribbon of colour spiralling up it.
    rad = lambda y: .125 - .045 * y / H
    turns, rows = 7, m.n(1, 40, 84)
    if m.q == 1:                        # a round pole, the stripe a ribbon laid on it corner for corner
        n = 10; m.lathe('painted-post', [(rad(0), 0), (rad(10.7), 10.7)], n, cream); w = 10.7 / turns * .29
        for i in range(turns * n):
            P = []
            for t, u in ((i, 0), (i + 1, 0), (i + 1, 1), (i, 1)):
                yy = 10.7 * t / (turns * n) + w * u - w; yy = max(0., min(10.7, yy)); a = -2 * pi * t / n; r = rad(yy) + .0025; P.append(((r * cos(a), yy, r * sin(a)), (cos(a), 0, sin(a))))
            m.poly('painted-post', [p[0] for p in P], blue, [p[1] for p in P])
    elif m.q:
        for i in range(rows):
            y0, y1 = 10.7 * i / rows, 10.7 * (i + 1) / rows
            for j in range(n):
                a, b = 2 * pi * j / n, 2 * pi * (j + 1) / n; off = 2 * pi * turns
                f = lambda t, y: (rad(y) * cos(t + off * y / 10.7), y, rad(y) * sin(t + off * y / 10.7)); nn = lambda t, y: (cos(t + off * y / 10.7), 0, sin(t + off * y / 10.7))
                c = blue if j < n * .29 else cream
                m.poly('painted-post', [f(a, y0), f(b, y0), f(b, y1), f(a, y1)], c, [nn(a, y0), nn(b, y0), nn(b, y1), nn(a, y1)])
    else: m.tube('painted-post', [(0, 0, 0), (0, 10.7, 0)], [.125, .082], n, mix(cream, blue, .28))
    m.lathe('plain', [(.082, 10.7), (.115, 10.72), (.12, 10.76), (.08, 10.79), (.11, 10.87), (.09, 10.96), (0, 11.0)], n, '#c9a13c')
    m.lathe('stone-dressed', [(.42, 0), (.42, .1), (.38, .13), (.3, .14), (.28, .22), (.14, .25)], m.n(6, 16, 28), '#a8a294')
    # The crown: a wreath hung level from the pole's head, bound with greens and flowers.
    y, r = 10.38, .82; k = m.n(8, 24, 52)
    m.tube('plain', [(r * cos(2 * pi * i / k), y, r * sin(2 * pi * i / k)) for i in range(k)], .06, m.n(4, 5, 8), '#2f5f2a', closed=True)
    if m.q:
        for i in range(k * 2):
            a = 2 * pi * i / (k * 2); p = 2 * pi * m.rng.random(); d = (cos(a) * cos(p), sin(p), sin(a) * cos(p))
            m.leaf_card(add((r * cos(a), y, r * sin(a)), mulv(d, .07)), .24, .24, d, m.rng.choice(['#3f7030', '#56883a', '#2f5f2a']), 2, .06, m.rng.uniform(-3, 3))
        for i in range(k):
            a = 2 * pi * (i + .5) / k; p = m.rng.uniform(-1.3, 1.1); d = (cos(a) * cos(p), sin(p), sin(a) * cos(p)); c = ['#d8483a', '#f2efe4', '#e6b93a', '#d9779a'][i % 4]
            m.tone = c; bloom_plain(m, add((r * cos(a), y, r * sin(a)), mulv(d, .13)), .075, d, c)
        for i in range(6):
            a = 2 * pi * i / 6; m.tube('plain', [(r * cos(a), y, r * sin(a)), (.08 * cos(a), 10.68, .08 * sin(a))], .008, 3, '#8a7a58', caps=False)
    # Twelve ribbons let down to pegs, a flat band each, hanging a little slack.
    cols = ['#c8403a', '#f0ede2', '#2f69a8', '#e6bf3c', '#3a8a5a', '#d9783a']; N = 6 if m.q == 0 else 12
    for i in range(N):
        a = 2 * pi * i / N; c = cols[i % 6]; st = m.n(1, 8, 16); w = .045; t = (-sin(a), 0, cos(a)); R = 2.2; P = []
        for j in range(st + 1):
            u = j / st; q = .82 + (R - .82) * u; P.append((q * cos(a), 10.34 + (.27 - 10.34) * u - .55 * sin(pi * u) * (1 if m.q else 0), q * sin(a)))
        for j in range(st):
            f = lambda p, s, j_: add(p, mulv(norm(add(mulv(t, cos(j_ * .55)), (0, 0, 0) if True else p)), s * w))
            nn = norm((cos(a), .25, sin(a)))
            m.poly('plain', [f(P[j], -1, 0), f(P[j], 1, 0), f(P[j + 1], 1, 0), f(P[j + 1], -1, 0)], [mul(c, .9 + .1 * cos(j * 1.4)), mul(c, .9 + .1 * cos(j * 1.4 + 1)), mul(c, .9 + .1 * cos(j * 1.4 + 2)), mul(c, .9 + .1 * cos(j * 1.4 + 1))], nn)
        with m.at((R * cos(a), 0, R * sin(a)), yaw=-math.degrees(a)):
            m.tube('timber-post', [(0, 0, 0), (.05, .34, 0)], [.045, .035], m.n(4, 8, 12), '#7a5a3c')
            if m.q: m.tube('plain', [(.036, .245, 0), (.041, .285, 0)], .048, 8, c, caps=False)
            if m.q: m.beam('timber-z', (.0, .012, -.14), (.0, .012, .14), .07, .03, '#6a4e36')


def bloom_plain(m, c, r, n, col):
    q = norm(n); u = norm(cross(q, (.3, .1, 1))); v = cross(q, u); k = 6
    for i in range(k):
        a, b = 2 * pi * i / k, 2 * pi * (i + 1) / k; f = lambda t, s, h: add(c, add(mulv(q, h * r), add(mulv(u, cos(t) * r * s), mulv(v, sin(t) * r * s))))
        m.poly('plain', [c, f(a, .75, .2), f((a + b) / 2, 1, .1), f(b, .75, .2)], [mul(col, .6), mul(col, .95), col, mul(col, .95)], q)


# ---------------------------------------------------------------- lamps

def lantern_hex(m, mat, col, sides=6, bottom=.165, top=.27, y0=3.97, y1=4.52, bar=.013):
    """Panes of lit glass between glazing bars; wider at the top."""
    A = [2 * pi * i / sides for i in range(sides)]
    f = lambda a, t, k=1.: ((bottom + (top - bottom) * t) * k * cos(a), y0 + (y1 - y0) * t, (bottom + (top - bottom) * t) * k * sin(a))
    st = m.n(1, 2, 8); glow = lambda t: mix('#e9ab5e', '#ffe6bd', math.sin(pi * min(1, max(0, .12 + t * .8))))
    for i, a in enumerate(A):
        b = a + 2 * pi / sides; mid = (a + b) / 2; nn = norm((cos(mid), -(top - bottom) / (y1 - y0), sin(mid)))
        for j in range(st): m.poly('glow-1.1', [f(a, j / st), f(b, j / st), f(b, (j + 1) / st), f(a, (j + 1) / st)], [glow(j / st)] * 2 + [glow((j + 1) / st)] * 2, nn)
        if m.q:
            m.tube(mat, [f(a, 0, 1.0), f(a, 1, 1.0)], bar, m.n(3, 4, 8), col, caps=False)
            for t in (0, 1): m.tube(mat, [f(a, t), f(b, t)], bar * 1.15, m.n(3, 3, 8), col, caps=False)
            m.tube(mat, [f(a, .74), f(b, .74)], bar * .55, m.n(3, 3, 4), col, caps=False)


def lamp_ornate(m):
    m.shade(foot(.5, .66, -.05)); c = '#26292b'; n = m.n(6, 10, 28)
    flute = (lambda a, y, r: r * (1 + .05 * cos(a * 14 / 1)) if .98 < y < 3.3 else r) if m.q == 2 else None
    nn = n if m.q < 2 else 56
    m.lathe('iron', lean(m, [(.22, -.2), (.22, .04), (.205, .06), (.205, .12), (.185, .16), (.16, .2), (.15, .24), (.145, .56), (.165, .6), (.168, .635), (.15, .66), (.11, .7), (.09, .76), (.1, .8), (.1, .83), (.082, .86), (.074, .92), (.071, .99), (.07, 1.1), (.055, 3.2), (.052, 3.3), (.07, 3.32), (.078, 3.36), (.07, 3.4), (.05, 3.42), (.046, 3.6), (.05, 3.66), (.075, 3.72), (.082, 3.76), (.06, 3.8), (.05, 3.84), (.1, 3.9), (.18, 3.94), (.185, 3.975), (.15, 3.98)], .0125) if m.q else [(.22, -.2), (.21, .1), (.15, .2), (.15, .6), (.08, .8), (.05, 3.8), (.18, 3.94), (.15, 3.98)], nn, c, warp=flute)
    if m.q:
        for i in range(8):             # panels round the pedestal
            with m.at((0, .4, 0), yaw=45 * i): m.box('iron', (.146, 0, 0), (.02, .24, .062), mul(c, 1.2), b=m.n(0, 0, .006), skip='-x -y' if m.q == 1 else '-x')
        m.tube('iron', [(-.3, 3.5, 0), (.3, 3.5, 0)], .013, m.n(3, 4, 10), c)         # the ladder's rest
        for x in (-.3, .3): m.ball('gilt', (x, 3.5, 0), .025, m.n(4, 5, 12), m.n(2, 2, 8), '#b8923a')
        for a in range(4):             # brackets carrying the lantern's floor
            t = math.radians(45 + 90 * a); m.tube('iron', curve([(.05 * cos(t), 3.62, .05 * sin(t)), (.15 * cos(t), 3.66, .15 * sin(t)), (.2 * cos(t), 3.8, .2 * sin(t)), (.165 * cos(t), 3.93, .165 * sin(t))], m.n(1, 1, 8)), .011, m.n(3, 3, 8), c, caps=False)
        m.lathe('gilt', [(.078, 3.345), (.083, 3.36), (.078, 3.375)] if m.q == 2 else [(.081, 3.342), (.081, 3.378)], n, '#b8923a')
    lantern_hex(m, 'iron', c)
    six = 6
    m.lathe('iron', [(.27, 4.51), (.335, 4.53), (.34, 4.555), (.3, 4.6), (.2, 4.66), (.13, 4.71), (.115, 4.73)] if m.q == 2 else [(.27, 4.51), (.34, 4.545), (.2, 4.655), (.115, 4.73)] if m.q else [(.27, 4.51), (.34, 4.55), (.115, 4.73)], six, mul(c, 1.1), crease=0)
    m.lathe('iron', [(.115, 4.73), (.115, 4.775), (.135, 4.785), (.1, 4.82), (.04, 4.84), (.025, 4.86), (.03, 4.875), (.018, 4.895), (0, 4.9)] if m.q == 2 else [(.115, 4.73), (.13, 4.782), (.035, 4.845), (.028, 4.88), (0, 4.9)] if m.q else [(.115, 4.73), (.11, 4.78), (0, 4.9)], m.n(6, 8, 28), c)
    if m.q:
        for i in range(6):             # a crocket at each corner of the roof
            a = 2 * pi * i / 6; m.ball('iron', (.325 * cos(a), 4.575, .325 * sin(a)), (.018, .03, .018), m.n(3, 4, 8), m.n(2, 2, 5), c)
    lamp_light(m)


def lamp_alpine(m):
    m.shade(foot(.6, .66, -.1)); wood, iron = '#6b4d36', '#2a2c2f'
    m.box('stone-dressed', (0, -.02, 0), (.42, .36, .38), '#9a968c', b=.03, skip='-y')
    m.box('timber-post', (0, 2.0, 0), (.155, 3.72, .155), wood, b=.022, skip='-y')
    if m.q:
        for x in (-.09, .09):
            m.box('iron', (x, .36, 0), (.014, .42, .1), iron, b=.004)
            for y in (.24, .36, .48): stud(m, 'iron', (x + math.copysign(.007, x), y, 0), .014, .01, '#50545a', 'x' if x > 0 else '-x')
        for y in (3.3, 3.36): m.box('timber-post', (0, y, 0), (.185, .03, .185), mul(wood, .85), b=.008)
        for k in range(4):             # four braces under the lantern's floor
            with m.at(yaw=90 * k): m.beam('timber-post', (.07, 3.5, 0), (.225, 3.86, 0), .05, .05, mul(wood, .92), bev=.007)
    m.box('timber-x', (0, 3.915, 0), (.56, .06, .56), wood, b=.012)
    # A timber lantern: four posts, panes between, a steep shingled roof.
    st = m.n(1, 4, 8); h = .185; glow = lambda t: mix('#e9ab5e', '#ffe6bd', math.sin(pi * min(1, max(0, .12 + t * .8))))
    for k in range(4):
        with m.at(yaw=90 * k):
            for j in range(st): m.poly('glow-1.1', [(h, 3.95 + .58 * j / st, h), (h, 3.95 + .58 * j / st, -h), (h, 3.95 + .58 * (j + 1) / st, -h), (h, 3.95 + .58 * (j + 1) / st, h)], [glow(j / st)] * 2 + [glow((j + 1) / st)] * 2, (1, 0, 0))
            m.box('timber-post', (h + .005, 4.24, h + .005), (.045, .6, .045), wood, b=.006, skip='-y +y')
            if m.q:
                m.box('timber-post', (h + .006, 4.24, 0), (.014, .56, .018), wood); m.box('timber-x', (h + .006, 4.3, 0), (.014, .018, .34), wood)
                m.box('timber-x', (h + .01, 3.965, 0), (.035, .04, .345), wood, b=.005); m.box('timber-x', (h + .01, 4.515, 0), (.035, .04, .345), wood, b=.005)
    m.box('timber-x', (0, 4.545, 0), (.56, .03, .56), mul(wood, .8), b=.005)
    rows = m.n(1, 4, 6)
    for r in range(rows):              # courses of shingles, each lapping the one below
        y0, y1 = 4.555 + .3 * r / rows, 4.555 + .3 * (r + 1) / rows; w0, w1 = .335 * (1 - r / rows) + .03, .335 * (1 - (r + 1) / rows) + .03
        for k in range(4):
            with m.at(yaw=90 * k):
                L = .015 if m.q else 0; nn = norm((.3, .335, 0))
                m.poly('shingles', [(w0 + L, y0 + L, -w0 - L), (w0 + L, y0 + L, w0 + L), (w1, y1 + L * .4, w1), (w1, y1 + L * .4, -w1)], mul('#7a5f48', m.rng.uniform(.92, 1.06)), nn)
                if L: m.poly('shingles', [(w0 + L, y0 + L, -w0 - L), (w0, y0 - .003, -w0), (w0, y0 - .003, w0), (w0 + L, y0 + L, w0 + L)], '#4a382a', (1, 0, 0))
    m.lathe('iron', [(.045, 4.84), (.04, 4.86), (.02, 4.87), (.028, 4.885), (0, 4.9)] if m.q else [(.045, 4.84), (0, 4.9)], m.n(4, 8, 14), iron)
    lamp_light(m)


def road_lamp(m, H, glowmat, light, style):
    """A lamp column behind the kerb (its foot at z 1.12), its arm out over the road to the lantern at z -0.88."""
    m.shade(foot(.7, .68, -.1)); z0, zl, yl = 1.12, -.88, H - .15
    c = {'city': '#454a50', 'coast': '#a9b0b5', 'village': '#24302b'}[style]; n = m.n(6, 12, 20); eight = 8 if style == 'coast' else n
    with m.at((0, 0, z0)):
        if style == 'village':
            m.lathe('iron', [(.11, -.3), (.11, .3), (.095, .34), (.09, 1.1), (.105, 1.13), (.105, 1.17), (.07, 1.22), (.062, 1.3), (.05, H - .85), (.062, H - .83), (.062, H - .78), (.045, H - .75), (.04, H - .1), (.05, H - .08), (.045, H - .03), (.02, H - .01), (0, H + .03)] if m.q else [(.11, -.3), (.09, 1.15), (.06, 1.25), (.04, H)], n, c)
        else:
            m.lathe('iron', [(.11, -.3), (.11, .02), (.108, .9), (.1, 1.0), (.082, 1.06), (.05, H - .55)] if m.q else [(.11, -.3), (.1, 1), (.05, H - .55)], eight, c, crease=35 if eight > 8 else 0)
        if m.q:                         # the door to its wiring
            m.box('iron', (0, .62, -.1), (.1, .44, .022), mul(c, .92), b=.006, skip='+z'); m.box('iron', (.03, .62, -.113), (.014, .03, .008), '#8c9096')
            m.lathe('concrete', [(.19, -.02), (.18, .012), (.11, .02)], n, '#8f8b82')
    k = m.n(3, 9, 18)
    if style == 'village':              # a swan neck with a scroll under it, a bell shade over the lamp
        neck = curve([(0, H - .8, z0), (0, H - .52, z0 - .3), (0, H - .12, z0 - .72), (0, H + .055, z0 - 1.25), (0, H + .04, z0 - 1.72), (0, H - .03, zl)], max(1, k // 3))
        m.tube('iron', neck, .026, m.n(4, 8, 12), c)
        if m.q:
            # a brace that swells out from the post and curls back up into the neck
            m.tube('iron', curve([(0, H - 1.42, z0 - .045), (0, H - 1.3, z0 - .1), (0, H - 1.08, z0 - .3), (0, H - .8, z0 - .46), (0, H - .56, z0 - .49), (0, H - .4, z0 - .44)], m.n(1, 3, 6)), .015, m.n(3, 5, 8), c, caps=False)
            m.tube('iron', [(0, H - .8 - .02 + .085 * sin(t), z0 - .137 + .085 * cos(t)) for t in [2 * pi * i / m.n(6, 12, 20) for i in range(m.n(6, 12, 20))]], .011, m.n(3, 5, 8), c, closed=True)
        with m.at((0, 0, zl)):
            m.lathe('iron', [(.05, H + .0), (.07, H - .01), (.09, H - .035), (.16, H - .06), (.29, H - .1), (.345, H - .135), (.35, H - .15), (.33, H - .14), (.2, H - .1), (.1, H - .085)] if m.q else [(.05, H), (.35, H - .15), (.1, H - .1)], m.n(8, 18, 32), c)
            m.lathe(glowmat, [(0, H - .27), (.08, H - .262), (.14, H - .235), (.16, H - .2), (.15, H - .13)] if m.q else [(0, H - .27), (.16, H - .2), (.15, H - .13)], m.n(6, 14, 24), [mix(light, '#ffffff', .35)] * (2 if m.q else 1) + [light] * (3 if m.q else 2))
        return
    if style == 'coast': arm = curve([(0, H - .62, z0), (0, H - .3, z0 - .12), (0, H - .1, z0 - .5), (0, H - .06, z0 - 1.1), (0, H - .085, zl + .3)], max(1, k // 3))
    else: arm = [(0, H - .6, z0)] + [(0, y, z) for z, y in arc(z0 - .55, H - .6, .55, 0, 90, k, ry=.53)] + [(0, H - .075, zl + .3)]
    m.tube('iron', arm, [.05 - .016 * i / (len(arm) - 1) for i in range(len(arm))], m.n(4, 10, 16), c)
    # The head: a cast housing, finned on top, over a lit lens.
    L, W = .72, .33; y = yl + .02
    out = rounded(W, L, .07 if style == 'city' else .15, m.n(1, 3, 7))
    with m.at((0, y, zl), pitch=-90):
        m.plate('iron', out, 0, .062, mul(c, 1.05), b=.022, back=False)
        ins = rounded(W - .05, L - .06, .05 if style == 'city' else .125, m.n(1, 3, 7))
        m.plate('iron', out, -.004, 0, mul(c, .8), back=False, sides=True) if m.q else None
        m.plate(glowmat, ins, -.055, .0, mix(light, '#ffffff', .1), back=True, side=mul(light, .92))
        if m.q:
            for i in range(7): m.box('iron', (0, -.2 + i * .045, .068), (W * .62, .01, .024), mul(c, .9), skip='-z')
            for i in range(3 if m.q == 1 else 6):    # rows of lamps, a little brighter, on the lens
                for j in (-1, 0, 1):
                    kk = 3 if m.q == 1 else 6; yy = -.24 + .48 * (i + .5) / kk
                    m.poly(glowmat, [(j * .08 - .024, yy - .03, -.0565), (j * .08 - .024, yy + .03, -.0565), (j * .08 + .024, yy + .03, -.0565), (j * .08 + .024, yy - .03, -.0565)], mix(light, '#ffffff', .55), (0, 0, -1))
    if m.q: m.tube('iron', [(0, H - .08, zl + .42), (0, H - .09, zl + .26)], .05, m.n(4, 10, 14), mul(c, .9))


# ---------------------------------------------------------------- the road's signs and posts

ARMS = {'': ('painted-planks-z', '#efece2', '#24262b', 1.17, .2), '-alpine': ('painted-planks-z', '#e6be34', '#efece4', 1.12, .18), '-coast': ('painted-planks-z', '#efece2', '#2e68a8', 1.17, .2),
        '-desert': ('painted-planks-z', '#2f644a', '#efece4', 1.47, .3), '-forest': ('timber-z', '#8f6d4a', '#e0bc3c', 1.17, .2), '-mars': ('painted-planks-z', '#dfddd6', '#d8923a', 1.27, .24), '-neon': ('paint', '#ffffff', '#ffffff', 1.6, .24)}


def strip(m, mat, pts, w, z, col, front=True, closed=False):
    """A painted line of width w along points in the xy plane at z."""
    k = len(pts); q = pts + ([pts[0]] if closed else [])
    L = []
    for i in range(k):
        a, b, c = (pts[i - 1] if closed or i else None), pts[i], (pts[(i + 1) % k] if closed or i + 1 < k else None)
        d = lambda u, v: ((v[0] - u[0]) / (math.hypot(v[0] - u[0], v[1] - u[1]) or 1), (v[1] - u[1]) / (math.hypot(v[0] - u[0], v[1] - u[1]) or 1))
        e0 = d(a, b) if a else d(b, c); e1 = d(b, c) if c else d(a, b); mx, my = -e0[1] - e1[1], e0[0] + e1[0]; t = w / max(mx * mx + my * my, .4)
        L.append(((b[0] + mx * t, b[1] + my * t), (b[0] - mx * t, b[1] - my * t)))
    for i in range(k if closed else k - 1):
        a, b = L[i], L[(i + 1) % k]; m.poly(mat, [(*a[1], z), (*b[1], z), (*b[0], z), (*a[0], z)], col, (0, 0, 1 if front else -1))


def bicycle(m, mat, c, s, z, col, front):
    """A bicycle's outline, s across, for a cycle route's sign."""
    k = m.n(8, 12, 22); w = s * .06; r = s * .2; X = 1 if front else -1
    P = lambda x, y: (c[0] + X * x * s, c[1] + y * s)
    for x in (-.29, .29): strip(m, mat, [P(x + .2 * cos(2 * pi * i / k), -.1 + .2 * sin(2 * pi * i / k)) for i in range(k)], w, z, col, front, True)
    for l in ([(-.29, -.1), (-.02, -.1), (-.12, .15), (-.29, -.1)], [(-.02, -.1), (.2, .15), (-.12, .15)], [(.29, -.1), (.17, .24), (.27, .26)], [(-.12, .15), (-.15, .23)], [(-.22, .235), (-.07, .235)]): strip(m, mat, [P(*p) for p in l], w, z, col, front)


def finger_arm(m, kind):
    mat, c, tip, L, H = ARMS[kind]
    with m.at(yaw=-90):                # its length runs out along x here (north, -z), its faces to +z and -z (east and west)
        if kind == '-neon':
            # A tube of light bent round the arm's outline, over a dim lit board, and an arrow; its colour is the copy's.
            o = [(.1, .03), (L - .22, .03), (L - .03, H / 2), (L - .22, H - .03), (.1, H - .03)]
            m.plate('paint', [(.13, .055), (L - .24, .055), (L - .09, H / 2), (L - .24, H - .055), (.13, H - .055)], -.02, .02, (.16,) * 3, b=.004)
            m.tube('paint', [(x, y, 0) for x, y in o], .028, m.n(4, 8, 14), (1,) * 3, closed=True)
            for f, z in ((True, .032), (False, -.032)):
                for i in range(3): x = L - .62 + i * .13; m.tube('paint', [(x, .065, z), (x + .07, H / 2, z), (x, H - .065, z)], .011, m.n(3, 6, 10), (1,) * 3)
                strip(m, 'paint', [(.24, H / 2), (L - .76, H / 2)], .02, z, (.75,) * 3, f)
            for y in (.05, H - .05): m.box('paint', (.11, y, 0), (.03, .05, .19), (.45,) * 3, b=.004)
            return
        t = L - .1 - (H - .18) * .6; T = .021
        edge = mul(c, .86)
        body = [(.08, 0), (t, 0), (t, H), (.08, H)]; point = [(t, 0), (t + .0, 0), (L - .012, H / 2 - .012), (L, H / 2), (L - .012, H / 2 + .012), (t, H)]
        point = [(t, 0), (L - .01, H / 2 - .014), (L, H / 2), (L - .01, H / 2 + .014), (t, H)]
        b = .006
        m.box(mat, ((.08 + t) / 2, H / 2, 0), (t - .08, H, 2 * T), c, b=b, skip='+x')
        m.plate('plain', point, -T, T, tip, b=0, sides=False); 
        for p, q in zip(point, point[1:]):
            l = math.hypot(q[0] - p[0], q[1] - p[1]); nn = ((q[1] - p[1]) / l, -(q[0] - p[0]) / l, 0); m.poly('plain', [(*p, -T), (*q, -T), (*q, T), (*p, T)], mul(tip, .85), nn)
        ink = tip
        for f in (True, False):
            z = (T + .0025) * (1 if f else -1); i = .022
            strip(m, 'plain', [(.08 + i, i), (t - i * .6, i), (t - i * .6, H - i), (.08 + i, H - i)], .008, z, ink, f, True)
            bicycle(m, 'plain', (.3, H / 2), H * .86, z, ink, f)
            x = .3 + H * .75; a = min(.055, H * .22)           # an arrow the way it points
            strip(m, 'plain', [(x, H / 2), (t - .1, H / 2)], .02, z, ink, f); strip(m, 'plain', [(t - .1 - a, H / 2 + a), (t - .085, H / 2), (t - .1 - a, H / 2 - a)], .02, z, ink, f)
        # An iron strap round its root, bolted, and a cap that keeps the rain off its top edge.
        for x in (.105,): m.box('iron', (x, H / 2, 0), (.034, H * .98, .06), '#33363a', b=.004)
        for y in (H * .28, H * .72):
            for a, z in (('z', .03), ('-z', -.03)): stud(m, 'iron', (.105, y, z), .009, .006, '#6a6e74', a)


def warning_sign(m):
    m.shade(foot(.5, .72, -.1)); steel = '#a4a8ad'
    m.tube('steel', [(0, -.2, 0), (0, 3.02, 0)], .038, m.n(5, 12, 20), steel)
    if m.q: m.lathe_at('plain', (0, 3.02, 0), [(.041, -.02), (.041, .012), (.03, .022), (0, .024)], m.n(5, 10, 16), '#3a3c40'); m.lathe_at('concrete', (0, 0, 0), [(.15, -.02), (.14, .015), (.04, .025)], 12, '#98948a')
    def tri(k, r, n):
        """The sign's outline drawn in by k, its corners rounded by r."""
        V = [(-.6, 2.2), (.6, 2.2), (0, 3.2)]; g = (0, 2.2 + 1 / 3 * 1.0); out = []
        a = [math.atan2(1.0, .6), 0]; ins = lambda i: V[i]
        A = V; cen = (0, 2.2 + (1.2 * .5 * 2 / (1.2 + 2 * math.hypot(.6, 1)) * 1.0)); rin = cen[1] - 2.2; s = (rin - k - r) / rin
        C = [(cen[0] + (v[0] - cen[0]) * s, cen[1] + (v[1] - cen[1]) * s) for v in V]; sl = math.degrees(math.atan2(.6, 1.0))
        for c, a0, a1 in ((C[0], 180 - sl, 270), (C[1], 270, 360 + sl), (C[2], sl, 180 - sl)): out += arc(c[0], c[1], r, a0, a1, n)
        return out
    n = m.n(1, 4, 9)
    with m.at(yaw=-90):
        o = tri(0, .05, n); m.plate('steel', o, .04, .052, '#8d9298', b=0, back=True, side='#c9cccf')
        a, b = tri(.004, .046, n), tri(.095, .03, n); k = len(a)
        for i in range(k): j = (i + 1) % k; m.poly('plain', [(*a[i], .0535), (*a[j], .0535), (*b[j], .0535), (*b[i], .0535)], '#bf2230', (0, 0, 1))
        m.poly2('plain', [(*p, .0535) for p in b], '#eeeeea', (0, 0, 1))
        y = 2.32; ink = '#17181b'; z = .058
        if m.q: m.poly2('plain', [(-.034, y + .19, z), (.034, y + .19, z), (.058, y + .5, z), (.05, y + .54, z), (0, y + .56, z), (-.05, y + .54, z), (-.058, y + .5, z)], ink, (0, 0, 1)); m.poly2('plain', [(p[0], p[1], z) for p in arc(0, y + .1, .046, 0, 360, m.n(6, 12, 20))[:-1]], ink, (0, 0, 1))
        else: m.poly('plain', [(-.04, y + .06, z), (.04, y + .06, z), (.05, y + .55, z), (-.05, y + .55, z)], ink, (0, 0, 1))
        if m.q:
            for yy in (2.42, 2.8):
                m.box('steel', (0, yy, .0), (.12, .03, .088), '#7f848a', b=.004)
                for x in (-.05, .05): stud(m, 'steel', (x, yy, -.044), .009, .008, '#6a6e74', '-z')
    return


def snow_pole(m):
    m.shade(foot(.35, .7, -.1)); n = m.n(5, 12, 20); red, white = '#c8283a', '#eceeed'
    r = .058
    for i in range(5):
        y0, y1 = -.2 + i * .45, .25 + i * .45
        m.lathe('painted-post', [(r, y0), (r, y1)], n, red if i % 2 == 0 else white)
        if m.q and i: m.lathe('plain', [(r, y0 - .02), (r + .003, y0 - .018), (r + .003, y0 + .018), (r, y0 + .02)], n, '#d5d8da')
    m.lathe('glow-1.2', [(r, 2.05), (.066, 2.06), (.069, 2.075), (.069, 2.13), (.06, 2.15)] if m.q else [(.068, 2.05), (.068, 2.15)], n, ['#d84a30', '#ff6040', '#ff7a58', '#ff7a58', '#ff6040'] if m.q else '#ff6040')
    m.lathe('plain', [(.06, 2.15), (.066, 2.155), (.05, 2.166), (0, 2.17)], n, '#2a2c30')
    if m.q:                             # reflectors facing both ways along the road, clamped on
        for s in (1, -1):
            with m.at((0, 1.72, 0), yaw=0 if s > 0 else 180):
                m.box('plain', (0, 0, r + .004), (.07, .16, .012), '#24262a', b=.004); m.box('plain', (0, 0, r + .0115), (.054, .14, .006), '#e8a33a', b=.002, skip='-z')
        m.lathe('steel', [(.07, -.02), (.07, .05), (.062, .06)], n, '#8d9298')


def marker_light(m, lamp=('#2f8fd0', '#4ab8ff', '#8ad4ff')):
    """A marker at the road's edge on Mars, its lamp half its full brightness: a reflector by day, and the ride's glow more
    than doubles after dark."""
    m.shade(foot(.3, .62, -.1)); m.shade(mottle(.12, 7)); c = '#c4b8ac'
    o = lambda w: rounded(w, w, .035, m.n(0, 2, 4))
    def shaft(y0, w0, y1, w1, col):
        a, b = o(w0), o(w1); k = len(a)
        for i in range(k):
            j = (i + 1) % k; g = lambda p, q: norm((p[0] if abs(p[0]) > abs(p[1]) * 1.02 or m.q and abs(abs(p[0]) - abs(p[1])) < .03 else 0, 0, p[1] if abs(p[1]) > abs(p[0]) * 1.02 or m.q and abs(abs(p[0]) - abs(p[1])) < .03 else 0))
            e = (a[j][1] - a[i][1], a[i][0] - a[j][0]); nn = norm((e[0], 0, e[1]))
            m.poly('concrete', [(a[i][0], y0, a[i][1]), (a[j][0], y0, a[j][1]), (b[j][0], y1, b[j][1]), (b[i][0], y1, b[i][1])], col, nn)
        m.poly2('concrete', [(p[0], y1, p[1]) for p in b], mul(col, .95), (0, 1, 0))
    shaft(-.2, .23, .5, .19, c)
    if m.q:
        shaft(-.05, .25, .04, .245, mul(c, .85))
        for s in (0, 180):
            with m.at((0, .3, 0), yaw=s): m.box('plain', (0, 0, .102), (.1, .035, .012), '#d8923a', b=.003, skip='-z'); m.box('plain', (0, -.06, .1035), (.1, .012, .01), '#4a4642', skip='-z')
    # The lamp: a lit ring between a dark collar and a cap on four little posts.
    n = m.n(6, 16, 28)
    m.lathe('steel', [(.1, .5), (.12, .515), (.12, .55), (.1, .56)], n, '#4a4d52')
    m.lathe('glow-0.9', [(.1, .555), (.118, .565), (.122, .6), (.118, .635), (.1, .645)] if m.q else [(.12, .55), (.12, .65)], n, [lamp[0], lamp[1], lamp[2], lamp[1], lamp[0]] if m.q else lamp[1])
    m.lathe('steel', [(.1, .64), (.13, .648), (.13, .662), (.11, .678), (.06, .687), (0, .69)], n, '#5a5e64')
    if m.q:
        for i in range(4): a = pi / 4 + pi / 2 * i; m.tube('steel', [(.126 * cos(a), .54, .126 * sin(a)), (.126 * cos(a), .652, .126 * sin(a))], .007, m.n(3, 5, 8), '#4a4d52', caps=False)


def neon_post(m, pink='#ff2e88', far='#e8327f'):
    """A dark post, a bay let into each of its four sides with a glass tube of light standing in it: black caps at the
    tube's ends, steel clips holding it off the bay's painted back, the bay's walls lit by it. A lit crown on top."""
    dark, steel = '#23212f', '#8d92a0'; m.shade(foot(.3, .7)); y0, y1 = .2, 3.3; h, d, w = .082, .036, .066     # half the post, how deep a bay is, half its width
    m.lathe('housing', [(.13, 0), (.13, .035), (.122, .05), (.1, .055)] if m.q else [(.13, 0), (.12, .06)], m.n(6, 16, 28), dark)
    if m.q == 0:
        m.box('housing', (0, 1.7, 0), (2 * h, 3.3, 2 * h), dark, skip='-y +y')
        for k in range(4):
            with m.at(yaw=90 * k): m.poly('glow', [(h + .002, y0, -w), (h + .002, y0, w), (h + .002, y1, w), (h + .002, y1, -w)], far, (1, 0, 0))
    else:
        for z in (-1, 1):               # bolts through the foot
            for x in (-1, 1): stud(m, 'housing', (x * .078, .053, z * .078), .011, .014, steel)
        for k in range(4):
            with m.at(yaw=90 * k):
                b = m.n(0, .008, .01); ys = [y0 + (y1 - y0) * i / m.n(1, 3, 8) for i in range(m.n(1, 3, 8) + 1)]
                f = lambda x0, z0, x1, z1, ya, yb, c, nn, mt='housing': m.poly(mt, [(x0, ya, z0), (x1, ya, z1), (x1, yb, z1), (x0, yb, z0)], c, nn)
                for s in (-1, 1):       # the post's corner either side of the bay, its edge rounded off
                    f(h, s * w, h, s * (h - b), .05, 3.36, dark, (1, 0, 0))
                    for ya, yb in zip(ys, ys[1:]): f(h - d, s * w, h, s * w, ya, yb, [mix(dark, pink, .62), mix(dark, pink, .3), mix(dark, pink, .3), mix(dark, pink, .62)], (0, 0, -s))
                f(h, h - b, h - b, h, .05, 3.36, mul(dark, 1.25), norm((1, 0, 1)))
                for ya, yb in ((.05, y0), (y1, 3.36)): f(h, -w, h, w, ya, yb, dark, (1, 0, 0))
                for ya, yb in zip(ys, ys[1:]): f(h - d, -w, h - d, w, ya, yb, mix(dark, pink, .8), (1, 0, 0), 'glow')      # its back lit up, so it's a post of light from the road
                m.poly('housing', [(h - d, y0, -w), (h, y0, -w), (h, y0, w), (h - d, y0, w)], mix(dark, pink, .4), (0, 1, 0)); m.poly('housing', [(h - d, y1, -w), (h, y1, -w), (h, y1, w), (h - d, y1, w)], mix(dark, pink, .3), (0, -1, 0))
                x = h - .012; n = m.n(3, 7, 14); r = .019; e = .085     # the tube, whitest along its middle
                cols = lambda a: mix(pink, '#ffffff', .62 * max(0, cos(a)) ** 3)
                for ya, yb in ((y0 + e, 1.72 - .02), (1.72 + .02, y1 - e)):
                    for j in range(n):
                        a, c = 2 * pi * j / n - pi / 2 + pi / 2, 2 * pi * (j + 1) / n - pi / 2 + pi / 2
                        m.poly('glow', [(x + r * cos(a), ya, r * sin(a)), (x + r * cos(c), ya, r * sin(c)), (x + r * cos(c), yb, r * sin(c)), (x + r * cos(a), yb, r * sin(a))], [cols(a), cols(c), cols(c), cols(a)], [(cos(a), 0, sin(a)), (cos(c), 0, sin(c)), (cos(c), 0, sin(c)), (cos(a), 0, sin(a))])
                for ya, yb in ((y0 + .012, y0 + e), (y1 - e, y1 - .012), (1.70, 1.74)):       # the caps, a brass collar at each
                    m.lathe_at('housing', (x, 0, 0), [(.024, ya), (.024, yb)], n, '#101014' if yb - ya > .05 else '#17171d'); 
                    if yb - ya > .05: m.lathe_at('housing', (x, 0, 0), [(.0255, (yb if ya < 1 else ya) - .009), (.0255, (yb if ya < 1 else ya) + .009)], n, '#b3a27a')
                for yy in (.62, 1.2, 2.24, 2.82):                                             # its clips
                    m.box('housing', (h - d / 2 - .004, yy, 0), (d - .008, .022, .018), steel, skip='-x +x'); m.lathe_at('housing', (x, 0, 0), [(.0225, yy - .011), (.0225, yy + .011)], n, steel)
    # Its crown: a lit slab between two dark plates.
    m.box('housing', (0, 3.385, 0), (.24, .05, .24), dark, b=m.n(0, .01, .014))
    rr = lambda v: rounded(v, v, .06, m.n(1, 3, 6))
    with m.at((0, 3.46, 0), pitch=-90):
        m.plate('glow-1.6', rr(.6), -.028, .028, '#ffffff', b=m.n(0, .014, .016))
        m.plate('housing', rr(.5), .028, .06, dark, b=.012, back=False); m.plate('housing', rr(.5), -.05, -.028, dark, back=True, sides=m.q > 0)
        for i in range(m.n(0, 2, 2)): strip(m, 'glow-1.6', rr(.36 - .16 * i), .022, .0615, pink, True, True)


def neon_pyramid(m):
    v, dark = '#8b5cff', '#171029'; B, H = 19.8, 39.; tiers = m.n(4, 13, 26); y0 = -1.
    half = lambda y: B * (1 - (y - y0) / 40.)
    for k in range(4):
        with m.at(yaw=90 * k):
            nn = norm((1, B / 40., 0)); g = .16 if m.q else 0
            for i in range(tiers):
                a, b = y0 + 40. * i / tiers, y0 + 40. * (i + 1) / tiers; hi = b - (g if i < tiers - 1 else 0)
                cols = max(1, m.n(1, round((tiers - i) / 1.6), round((tiers - i) / 1.6)))
                for j in range(cols):
                    f = lambda y, t, d=0.: (half(y) - d, y, half(y) * (2 * t - 1)); u0, u1 = j / cols, (j + 1) / cols; e = .08 / max(half(a), .8) if m.q else 0
                    c = mul(dark, m.rng.uniform(.75, 1.45)) if m.q else dark
                    if i == tiers - 1: m.poly('panels', [f(a, 0), f(a, 1), (0, H, 0)], c, nn)
                    else: m.poly('panels', [f(a, u0 + e), f(a, u1 - e), f(hi, u1 - e), f(hi, u0 + e)], c, nn)
                if m.q and i < tiers - 1:       # the seam between tiers, a dim line of light set back, brighter every third
                    m.poly('glow-1.4', [f(hi, 0), f(hi, 1), f(b, 1), f(b, 0)], mul(v, .75 if i % 3 == 2 else .2), nn)
            if m.q: m.poly('plain', [(half(y0) - .12, y0, -half(y0)), (half(y0) - .12, y0, half(y0)), (-.12, H, 0)], '#07050d', nn)
            m.beam('glow-1.4', (B * 1.012, y0, B * 1.012), (.05, H + .02, .05), .25, .25, v, ends=False)
            m.beam('glow-1.4', (B * 1.01, y0, -B * 1.01), (B * 1.01, y0, B * 1.01), .25, .25, v, ends=False)
            if m.q:                              # a way in: a lit portal in each face
                w, h, d = 3.2, 6.2, .5; x0, x1 = half(y0) + .15, half(y0 + h) - .6
                for s in (-1, 1): m.box('panels', ((x0 + x1) / 2 + .2, y0 + h / 2, s * w), (x0 - x1 + .5, h, .7), '#231a3a', b=.06, skip='-x -y')
                m.box('panels', ((x0 + x1) / 2 + .2, y0 + h + .3, 0), (x0 - x1 + .5, .7, 2 * w + 1.3), '#2a2044', b=.06, skip='-x')
                X = x0 + .27
                m.tube('glow-1.4', [(X, y0 + .1, -w + .5), (X, y0 + h - .2, -w + .5), (X, y0 + h - .2, w - .5), (X, y0 + .1, w - .5)], .09, m.n(3, 6, 10), '#22e4ff', caps=False)
                m.poly('glow-1.4', [(x1 + .55, y0, -w + .4), (x1 + .55, y0, w - .4), (x1 + .55, y0 + h, w - .4), (x1 + .55, y0 + h, -w + .4)], ['#3a2470', '#3a2470', '#120b28', '#120b28'], (1, 0, 0))


# ---------------------------------------------------------------- the squares' paving

def paving(m, W, L, col):
    """A village square's floor, 0.15 m up: setts in panels between bands of granite, a stone kerb and a ring round
    the middle where a fountain or a pole stands."""
    top, bot = .15, -.4; kerb = .35; band = .42; dress = mul(mix(col, '#a8a39a', .5), .82)
    tone = lambda p, a=.13: 1 - a + a * 1.5 * noise((p[0], 0, p[2]), .45) + .05 * (noise((p[0], 3, p[2]), 2.1) - .5)
    X, Z = W / 2, L / 2
    # The kerb: blocks about a metre long, their outer edge rounded.
    for sx, sz, n, half, o in ((1, 0, round(L), Z, X), (-1, 0, round(L), Z, X), (0, 1, round(W), X, Z), (0, -1, round(W), X, Z)):
        n = 3 if m.q == 0 else n
        for i in range(n):
            a, b = -half + 2 * half * i / n, -half + 2 * half * (i + 1) / n; g = .004 if m.q else 0
            i0, i1 = max(a, -half + kerb) if sz else a, min(b, half - kerb) if sz else b
            if sz and i1 <= i0: continue
            c = mul(dress, m.rng.uniform(.88, 1.04)); size = (kerb, top - bot, b - a - 2 * g) if sx else (i1 - i0 - 2 * g, top - bot, kerb)
            cen = (sx * (o - kerb / 2), (top + bot) / 2, (a + b) / 2) if sx else ((i0 + i1) / 2, (top + bot) / 2, sz * (o - kerb / 2))
            if m.q == 1:                # its top, its rounded edge and its outer face: all that shows
                e, t0, t1 = .022, (a if sx else i0), (b if sx else i1); q = lambda r0, y0_, r1, y1_, nn, cc: m.poly('granite', [(sx * r0, y0_, t0), (sx * r0, y0_, t1), (sx * r1, y1_, t1), (sx * r1, y1_, t0)] if sx else [(t0, y0_, sz * r0), (t1, y0_, sz * r0), (t1, y1_, sz * r1), (t0, y1_, sz * r1)], cc, nn)
                up, ou = (0, 1, 0), (sx, 0, sz); q(o - kerb, top, o - e, top, up, c); q(o - e, top, o, top - e, [up, up, ou, ou], c); q(o, top - e, o, bot, ou, [c, c, mul(c, .6), mul(c, .6)])
                if sx and i in (0, n - 1): t = t0 if i == 0 else t1; m.poly('granite', [(sx * (o - kerb), bot, t), (sx * o, bot, t), (sx * o, top - e, t), (sx * (o - e), top, t), (sx * (o - kerb), top, t)], mul(c, .9), (0, 0, -1 if i == 0 else 1))
                continue
            m.box('granite', cen, size, c, b=m.n(0, .02, .025), skip='-y')
    # The floor: a grid of lines; the stripes on them are granite, the rest setts.
    def lines(h, n):
        out = [-h]; w = (2 * h - (n - 1) * band) / n
        for i in range(n):
            a = -h + i * (w + band); k = m.n(1, 3 if L < 30 else 2, 4); out += [a + w * (j + 1) / k for j in range(k)]
            if i < n - 1: out.append(a + w + band)
        return out, [(-h + i * (w + band) + w, -h + (i + 1) * (w + band)) for i in range(n - 1)]
    xs, bx = lines(X - kerb, 4); zs, bz = lines(Z - kerb, 5 if L < 30 else 6)
    isb = lambda a, b, B: any(abs(a - p) < 1e-6 and abs(b - q) < 1e-6 for p, q in B); y = top - .006
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1):
            a, b, c, d = xs[i], xs[i + 1], zs[j], zs[j + 1]; s = isb(a, b, bx) or isb(c, d, bz)
            slab = m.rng.uniform(.9, 1.06); P = [(a, y, c), (a, y, d), (b, y, d), (b, y, c)]
            m.poly('granite' if s else 'cobbles', P, [mul(dress if s else col, tone(p) * (slab if s else .97)) for p in P], (0, 1, 0))
    if m.q:                                      # drains, and iron covers
        for x, z in ((-X + 1.1, -Z * .5), (-X + 1.1, Z * .5), (X - 1.1, 0)):
            m.box('iron', (x, y + .004, z), (.42, .012, .42), '#4a4c50', skip='-y')
            for k in range(6): zz = z - .15 + k * .06; m.poly('plain', [(x - .16, y + .0115, zz - .011), (x + .16, y + .0115, zz - .011), (x + .16, y + .0115, zz + .011), (x - .16, y + .0115, zz + .011)], '#131417', (0, 1, 0))
    r0, r1, n = 4.0, 4.55, m.n(12, 36, 96); h = top + .004
    for i in range(n):
        a, b = 2 * pi * i / n, 2 * pi * (i + 1) / n; g = .012 / r1 if m.q else 0; c = mul(dress, m.rng.uniform(.86, 1.02)) if m.q else mul(dress, .95)
        f = lambda t, r, yy=h: (r * cos(t), yy, r * sin(t))
        m.poly('granite', [f(a + g, r0), f(b - g, r0), f(b - g, r1), f(a + g, r1)], c, (0, 1, 0))
        if m.q == 2:
            for r, s in ((r1, 1), (r0, -1)): t = (a + b) / 2; m.poly('granite', [f(a + g, r, y - .002), f(b - g, r, y - .002), f(b - g, r), f(a + g, r)], mul(c, .8), (s * cos(t), 0, s * sin(t)))


# ---------------------------------------------------------------- what's written

def _lathe_at(s, mat, c, prof, n, col, **k):
    with s.at(c): s.lathe(mat, prof, n, col, **k)
def _lathe_z(s, mat, c, prof, n, col, **k):
    with s.at(c, pitch=90): s.lathe(mat, prof, n, col, **k)
Model.lathe_at, Model.lathe_z = _lathe_at, _lathe_z

ALL = (0, 1, 2); NEAR = (1, 2)
STREET = {
    'bench': ('village-bench', 'Village bench', bench, ALL), 'rack': ('bike-rack', 'Bike rack', bike_rack, ALL), 'bollard': ('bollard', 'Bollard', bollard, ALL), 'quay-bollard': ('quay-bollard', 'Mooring bollard', quay_bollard, ALL),
    'planter': ('planter', 'Planter', planter, ALL), 'trough': ('flower-trough', 'Flower trough', flower_trough, ALL), 'cafe': ('cafe-table', 'Cafe table', cafe_table, ALL), 'quay-table': ('quay-table', 'Quayside table', quay_table, ALL),
    'fish': ('fish-stall', 'Fish stall', fish_stall, ALL), 'market': ('market-stall', 'Market stall', market_stall, ALL), 'crates': ('quay-crates', 'Crates and nets on a quay', quay_crates, ALL),
    'fountain': ('fountain', 'Fountain', fountain, ALL), 'fountain-tiered': ('fountain-tiered', 'Fountain, large', fountain_tiered, ALL), 'flagpole': ('flagpole', 'Flagpole', flagpole, ALL), 'maypole': ('maypole', 'Maypole', maypole, ALL),
    'ornate': ('street-lamp-ornate', 'Street lamp, cast iron', lamp_ornate, ALL), 'alpine': ('street-lamp-alpine', 'Street lamp, timber', lamp_alpine, ALL),
    'city': ('street-lamp-city', 'Street lamp, city', lambda m: road_lamp(m, 7.5, 'glow-1.8', '#ffb061', 'city'), ALL), 'coast': ('street-lamp-coast', 'Street lamp, coast road', lambda m: road_lamp(m, 6.5, 'glow-1.4', '#cae0f8', 'coast'), ALL),
    'village': ('street-lamp-village', 'Street lamp, village', lambda m: road_lamp(m, 6., 'glow-1.5', '#fad097', 'village'), ALL),
    'warning': ('warning-sign', 'Warning sign', warning_sign, ALL), 'snow-pole': ('snow-pole', 'Snow pole', snow_pole, ALL), 'marker': ('marker-light', 'Mars road marker light', marker_light, ALL),
    'marker-amber': ('marker-light-amber', 'Mars road marker light, amber', lambda m: marker_light(m, ('#c05a20', '#ff8a3d', '#ffb98a')), ALL),
    'neon-post': ('neon-post', 'Neon post', neon_post, ALL),
    'neon-post-cyan': ('neon-post-cyan', 'Neon post, cyan', lambda m: neon_post(m, '#22e4ff', '#1fcbe4'), ALL), 'pyramid': ('neon-pyramid', 'Neon pyramid', neon_pyramid, ALL),
    'paving-1': ('square-paving-22x28', 'A square\'s paving, 22 by 28 m', lambda m: paving(m, 22, 28, '#cfc4ae'), ALL), 'paving-2': ('square-paving-22x28-grey', 'A square\'s paving, 22 by 28 m, grey', lambda m: paving(m, 22, 28, '#9a9890'), ALL),
    'paving-3': ('square-paving-28x34', 'A square\'s paving, 28 by 34 m', lambda m: paving(m, 28, 34, '#cfc4ae'), ALL),
}
for _k in ARMS: STREET['arm' + _k] = ('fingerpost-arm' + _k, 'Fingerpost arm' + (', ' + _k[1:] if _k else ''), (lambda k: lambda m: finger_arm(m, k))(_k), NEAR)

for _m in ('bollard', 'cafe-table', 'flagpole', 'street-lamp-ornate'): look(_m, 'gilt', 'painted-metal', .7, .4, roughness=.35)
for _m in ('bollard', 'street-lamp-ornate', 'street-lamp-alpine', 'street-lamp-city', 'street-lamp-coast', 'street-lamp-village', 'village-bench', 'cafe-table', 'quay-table', 'square-paving-22x28', 'square-paving-22x28-grey', 'square-paving-28x34', 'flower-trough'): look(_m, 'iron', 'painted-metal', .9, .4, roughness=.5)
look('quay-bollard', 'iron', 'painted-metal-worn', 1.2, .4)
for _m in ('bike-rack', 'fish-stall', 'flagpole', 'cafe-table', 'quay-table', 'snow-pole', 'marker-light', 'marker-light-amber', 'warning-sign'): look(_m, 'steel', 'painted-metal', .7, .4, roughness=.4)
for _m in ('quay-bollard', 'quay-crates'): look(_m, 'hemp', 'thatch', .16, .8)
look('quay-crates', 'net', 'thatch', .5, .8)
look('planter', 'terracotta', 'render', .9, .8); look('cafe-table', 'marble', 'granite', 1.4, .7)
look('quay-table', 'boards', 'planks-weathered', 1, 1, 'z'); look('quay-table', 'staves', 'planks-weathered', .8, 1)
for _m in ('cafe-table', 'quay-table', 'fish-stall'): look(_m, 'paint', 'canvas', .5, .8, color='#e7e7e7')
look('market-stall', 'paint-stripe', 'canvas', .5, .8, color='#e7e7e7'); look('market-stall', 'paint', color='#e7e7e7')
for _m in ('market-stall', 'fish-stall'): look(_m, 'canvas', 'canvas', .5, .8)
look('flower-trough', 'paint', 'planks-weathered', 1, .5, 'z', color='#e7e7e7')
for _m in ('neon-post', 'neon-post-cyan'): look(_m, 'housing', 'painted-metal', .7, .4, roughness=.4)
look('neon-pyramid', 'panels', 'metal-plates', 5, .5, roughness=.3)
look('flagpole', 'concrete', 'granite', 1, .7)


def main():
    a = sys.argv[1:]
    import street_race_race as race
    RACE = race.MODELS_; race.looks(look)
    import street_race_course as course, street_race_signs as signs, street_race_livery as livery
    course.looks(look); signs.looks(look); livery.looks(look)
    if '--materials' in a:
        p = a[a.index('--materials') + 1]
        with open(p + '.tmp', 'w') as f: json.dump({'base': MATS}, f, indent=1, sort_keys=True)
        os.replace(p + '.tmp', p); print(len(MATS), 'materials'); return
    todo = {v[0]: ('street',) + v[1:] for v in STREET.values()}; todo.update({k: ('race',) + v for k, v in RACE.items()}); todo.update(course.COURSE); todo.update(signs.SIGNS); todo.update(livery.LIVERY)
    for name, (folder, note, build, levels) in todo.items():
        if a and name not in a: continue
        got = []
        for q in levels:
            m = Model(name, q, folder, note); build(m); got.append(m.write())
        print(f'{name:28s}', dict(zip([('far', 'full', 'hi')[q] for q in levels], got)))


if __name__ == '__main__': main()
