"""London's building kit parts and street furniture (city-kit.json's `parts`): writes their OBJs.

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/models/gen/london_3_kit.py [name...]      (any python3 with numpy)

The roofs' parts are placed thousands of times and folded into the city's own mesh in their corners' colours, so they are a few
dozen triangles each, with the dirt and shade in the colours; `stack` and `stack-cap` fill a metre cube, sized by the city.
"""
import sys
from london_3_mesh import *
UP, X, Z = V(0, 1, 0), V(1, 0, 0), V(0, 0, 1)
WHITE = (1., 1., 1.)
HEAD = "Made by Tools/models/gen/london_3_kit.py: change it there."


def bx(m, mat, col, x0, x1, y0, y1, z0, z1, skip='y', foot=1.):
    m.box(mat, col, V((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), X * (x1 - x0) / 2, UP * (y1 - y0) / 2, Z * (z1 - z0) / 2, skip=skip, foot=foot)


def rings(m, mat, R, cols, cap=True, under=False):
    """A square shape through rings [(half x, half z, y)...], each with its shade."""
    q = lambda r: [V(sx * r[0], r[2], sz * r[1]) for sx, sz in ((1, 1), (1, -1), (-1, -1), (-1, 1))]
    for (a, ca), (b, cb) in zip(zip(R, cols), zip(R[1:], cols[1:])):
        A, B = q(a), q(b)
        for i in range(4):
            j = (i + 1) % 4; d = (A[i] + A[j]) * V(1, 0, 1); d = unit(d) * abs(b[2] - a[2]) + UP * (np.linalg.norm(A[i] * V(1, 0, 1)) - np.linalg.norm(B[i] * V(1, 0, 1)))
            m.look(mat, [ca, ca, cb, cb], [A[i], A[j], B[j], B[i]], d)
    if cap: m.look(mat, cols[-1], q(R[-1]), UP)
    if under: m.look(mat, shade(cols[0], .5), q(R[0]), -UP)


def g(k): return (k, k, k)


def stack(m): rings(m, 'paint', [(.5, .5, 0), (.5, .5, .05), (.455, .455, .07), (.455, .455, .86), (.5, .5, .89), (.5, .5, 1)], [g(.62), g(.80), g(.84), g(.93), g(.88), g(.96)])
def cap(m):
    c = rgb(0xD6CFC0); rings(m, 'plain', [(.46, .46, 0), (.5, .5, .2), (.5, .5, .62), (.42, .42, 1)], [shade(c, .55), shade(c, .82), shade(c, .97), shade(c, .9)], under=True)


def pot(m, x=0., z=0., y=0., h=.42, r=.12, n=8):
    c = rgb(0xB0603E); R = r / 1.0
    m.lathe('plain', c, V(x, y, z), [(R, 0), (R * .80, .10 * h), (R * .74, .74 * h), (R, .82 * h), (R, h), (R * .72, h), (R * .66, .80 * h)][:6], n, smooth=False, phase=0,
            cols=[shade(c, k) for k in (.62, .82, 1.0, .95, 1.08, .45)])
    m.look('plain', (.05, .045, .04), [V(x + R * .72 * math.cos(2 * math.pi * i / n), y + h - .002, z + R * .72 * math.sin(2 * math.pi * i / n)) for i in range(n)], UP)


def house_stack(m):
    rings(m, 'paint', [(.5, .35, 0), (.5, .35, .10), (.45, .30, .14), (.45, .30, 1.22), (.475, .325, 1.25), (.475, .325, 1.34), (.5, .35, 1.37), (.5, .35, 1.52), (.42, .27, 1.6)], [g(k) for k in (.58, .72, .78, .94, .86, .94, .88, .98, .72)])
    for x in (-.135, .135): pot(m, x, 0, 1.59, .36, .115, 6)


def dormer(m, w=.525, h=1.7, d=.45, win=(.3, .3, 1.45), zg=.47, arch=False):
    """A sash window in a timber (or stone) front under a lead flat: `win` its half width, sill and head."""
    a, b, t = win; e = .035; zf = -d
    # cheeks and back, darker at the slates they come out of
    for s in (1, -1): m.look('paint', [g(.6), g(.6), g(.9), g(.9)], [V(s * (w - e), 0, zf + .02), V(s * (w - e), 0, d), V(s * (w - e), h - .13, d), V(s * (w - e), h - .13, zf + .02)], X * s)
    m.look('paint', [g(.6), g(.6), g(.85), g(.85)], [V(-w + e, 0, d), V(w - e, 0, d), V(w - e, h - .13, d), V(-w + e, h - .13, d)], Z)
    # the front, round the window
    f = zf + .02; q = lambda x0, x1, y0, y1, k0, k1: m.look('paint', [g(k0), g(k0), g(k1), g(k1)], [V(x0, y0, f), V(x1, y0, f), V(x1, y1, f), V(x0, y1, f)], -Z)
    q(-w + e, -a, 0, h - .13, .66, .97); q(a, w - e, 0, h - .13, .66, .97); q(-a, a, 0, b, .66, .8); q(-a, a, t, h - .13, .92, .9)
    # the cornice under the lead
    for (y0, z0), (y1, z1), k in (((h - .13, 0), (h - .08, e), .72), ((h - .08, e), (h, e), 1.)):
        P = lambda o, y: [V(s * (w - e + o), y, zz) for s, zz in ((1, d), (1, zf + .02 - o * .571), (-1, zf + .02 - o * .571), (-1, d))]
        A, B = P(z0, y0), P(z1, y1)
        for i in range(3): m.look('paint', g(k), [A[i], A[i + 1], B[i + 1], B[i]], (A[i] + A[i + 1]) * V(1, 0, 1) - UP * .3 * (1 if k < .9 else 0))
        m.look('paint', g(k), [A[3], A[0], B[0], B[3]], Z)
    m.look('paint-top', g(.95), [V(w, h, d), V(w, h, zf), V(-w, h, zf), V(-w, h, d)], UP)
    # the window: glass set back, its reveal, the sashes' bars, the sill
    glass = rgb(0x2A3440); white = rgb(0xEDEBE4); r = f + .07
    m.look('plain', [shade(glass, .85)] * 2 + [shade(glass, 1.5)] * 2, [V(-a, b, r), V(a, b, r), V(a, t, r), V(-a, t, r)], -Z)
    for s in (1, -1): m.look('plain', shade(white, .72), [V(s * a, b, f), V(s * a, b, r), V(s * a, t, r), V(s * a, t, f)], -X * s)
    m.look('plain', white, [V(-a, b, f), V(a, b, f), V(a, b, r), V(-a, b, r)], UP)
    m.look('plain', shade(white, .5), [V(-a, t, f), V(a, t, f), V(a, t, r), V(-a, t, r)], -UP)
    bar = lambda x0, x1, y0, y1, z: m.look('plain', white, [V(x0, y0, z), V(x1, y0, z), V(x1, y1, z), V(x0, y1, z)], -Z)
    u = .035; mid = (b + t) / 2
    bar(-a, -a + u, b, t, r - .02); bar(a - u, a, b, t, r - .02); bar(-a + u, a - u, t - u, t, r - .02); bar(-a + u, a - u, b, b + u * 1.3, r - .02); bar(-a + u, a - u, mid - .025, mid + .025, r - .03); bar(-.012, .012, b, t, r - .015)
    m.look('plain', shade(white, 1.0), [V(-a - .05, b, f), V(a + .05, b, f), V(a + .05, b - .015, -zg), V(-a - .05, b - .015, -zg)], UP); m.look('plain', shade(white, .8), [V(-a - .05, b - .015, -zg), V(a + .05, b - .015, -zg), V(a + .05, b - .07, -zg), V(-a - .05, b - .07, -zg)], -Z)


def mast(m, h=14.):
    """A lattice mast: four angles, laced, a ladder's worth of battens, and the red light the bake gave it."""
    c = rgb(0x9A9CA4); w = .175; n = 9
    for sx in (1, -1):
        for sz in (1, -1):
            for d, o in ((X * sx, -Z * sz), (Z * sz, -X * sx)):
                p = V(sx * w, 0, sz * w); q = p + o * .055; m.look('plain', [shade(c, .8)] * 2 + [c] * 2, [p, q, q + UP * h, p + UP * h], d)
                p2, q2 = p - d * .006, q - d * .006; m.look('plain', shade(c, .6), [p2, q2, q2 + UP * h, p2 + UP * h], -d)
    for k in range(n):
        y0, y1 = h * k / n, h * (k + 1) / n
        for d, o in ((X, Z), (-X, Z), (Z, X), (-Z, X)):
            s = 1 if k % 2 else -1; a, b = d * (w - .004) + o * w * s + UP * y0, d * (w - .004) - o * w * s + UP * y1; u = unit(np.cross(d, b - a)) * .02
            m.look('plain', shade(c, .92), [a - u, a + u, b + u, b - u], d); m.look('plain', shade(c, .6), [a - u - d * .004, a + u - d * .004, b + u - d * .004, b - u - d * .004], -d)
            m.look('plain', c, [d * w + o * w + UP * (y1 - .04), d * w - o * w + UP * (y1 - .04), d * w - o * w + UP * y1, d * w + o * w + UP * y1], d)
    bx(m, 'plain', shade(c, .8), -.22, .22, h - .05, h, -.22, .22, skip='')
    m.lathe('plain', shade(c, .9), V(.07, h * .62, -.02), [(0, 0), (.02, .02), (.02, 3.4), (0, 3.42)], 5)


LETTERS = {'T': [(0, 5, 3, 6), (1, 0, 2, 5)], 'E': [(0, 0, 1, 6), (1, 5, 3, 6), (1, 2.5, 2.6, 3.5), (1, 0, 3, 1)], 'L': [(0, 0, 1, 6), (1, 0, 3, 1)], 'P': [(0, 0, 1, 6), (1, 5, 3, 6), (1, 2.3, 3, 3.3), (2.1, 3.3, 3, 5)],
           'H': [(0, 0, 1, 6), (2.2, 0, 3.2, 6), (1, 2.5, 2.2, 3.5)], 'O': [(0, 0, 1, 6), (2.2, 0, 3.2, 6), (1, 5, 2.2, 6), (1, 0, 2.2, 1)], 'N': [(0, 0, 1, 6), (2.4, 0, 3.4, 6), (1, 6, 2.4, 0)]}


def phone_box(m, level=1):
    """The red box: `level` 0 far, 1 full, 2 the .hi. Every pane is dark glass with what stands behind it: the shelf, the telephone and its board."""
    red = rgb(0xC01024); black = rgb(0x17171A); W = .475; full, hi = level > 0, level > 1; A, S0, S1 = .345, .60, 1.985          # the window: half its width, its sill and its head
    rings(m, 'plain', [(.49, .49, 0), (.49, .49, .11), (.478, .478, .125)] + [(.478, .478, .15)] * full, [shade(black, .7), black, shade(black, 1.7)] + [shade(red, .55)] * full, cap=False)
    base = .15 if full else .125
    for d, o in ((X, Z), (-X, Z), (Z, X), (-Z, X)):
        P = lambda a, y, k: d * k + o * a + UP * y; door, back = d @ Z > .5, d @ Z < -.5
        q = lambda a0, a1, y0, y1, k, c, mt='plain': m.look(mt, c, [P(a0, y0, k), P(a1, y0, k), P(a1, y1, k), P(a0, y1, k)], d)
        def bar(a0, a1, y0, y1, k0, k1, e, c, ends='abcd'):          # a raised strip: its face and the slopes round it
            F = [(a0 + e, y0 + e), (a1 - e, y0 + e), (a1 - e, y1 - e), (a0 + e, y1 - e)]; B = [(a0, y0), (a1, y0), (a1, y1), (a0, y1)]
            q(a0 + e, a1 - e, y0 + e, y1 - e, k1, c)
            for n, w, v in zip('abcd', (.62, .8, 1.12, .8), (-UP, o, UP, -o)):
                if n in ends: i = 'abcd'.index(n); r = (i + 1) % 4; m.look('plain', shade(c, w), [P(*B[i], k0), P(*B[r], k0), P(*F[r], k1), P(*F[i], k1)], v + d * .5)
        for s in (1, -1): m.look('plain', [shade(red, .68)] * 2 + [shade(red, .98)] * 2, [P(s * A, base, W), P(s * W, base, W), P(s * W, 2.08, W), P(s * A, 2.08, W)], d)
        q(-A, A, S1, 2.08, W, shade(red, .95)); q(-A, A, base, S0, W - .03 if full else W, [shade(red, .62)] * 2 + [shade(red, .92)] * 2)
        if full:          # the fluted frame round the door, mitred at the head, down to the plinth
            prof = [(0, W), (.012, W), (.02, W - .010), (.032, W - .010), (.038, W - .003), (.050, W - .003), (.058, W - .03)] if not hi else [(0, W), (.010, W), (.014, W - .010), (.021, W - .012), (.025, W - .004), (.030, W - .002), (.035, W - .004), (.039, W - .012), (.046, W - .010), (.050, W - .003), (.058, W - .005), (.062, W - .03)]
            tone = [1.05, .7, .5, .95, 1.12, .72] if not hi else [1.05, .72, .45, .8, 1.08, 1.12, .85, .5, .8, 1.08, .75]
            for (x0, k0), (x1, k1), t in zip(prof, prof[1:], tone):
                for s in (1, -1): m.look('plain', [shade(red, t * .72)] * 2 + [shade(red, t)] * 2, [P(s * (A - x0), base, k0), P(s * (A - x1), base, k1), P(s * (A - x1), S1 - x1, k1), P(s * (A - x0), S1 - x0, k0)], d - o * s * .3 * (1 if k1 < k0 else -1))
                m.look('plain', shade(red, t * .85), [P(-A + x0, S1 - x0, k0), P(A - x0, S1 - x0, k0), P(A - x1, S1 - x1, k1), P(-A + x1, S1 - x1, k1)], d - UP * .3 * (1 if k1 < k0 else -1))
        a = A - (.058 if not hi else .062) if full else A; top = S1 - (.058 if not hi else .062) if full else S1; k = W - .062 if full else W + .003; g0, g1 = (.075, .095, .105), (.20, .255, .28)
        w_ = .028 if full else 0; q(-a - w_, a + w_, S0, top + w_, k, [g0, g0, g1, g1])
        if full: m.look('plain', shade(red, .7), [P(-A, base, W), P(A, base, W), P(A, base, W - .031), P(-A, base, W - .031)], UP)
        if full:          # behind the glass
            e = k + .002; dim = lambda c, t=.55: shade(c, t); steel, paper = (.55, .56, .56), (.78, .76, .68)
            if door or back:          # face on: the board on the back wall, the telephone on it, the shelf
                bx0 = .19; q(-bx0, bx0, 1.02, 1.80, e, [dim(steel, .42)] * 2 + [dim(steel, .62)] * 2); q(-.15, .02, 1.56, 1.76, e + .001, dim(paper, .62)); q(-.09, .13, 1.16, 1.50, e + .001, (.045, .05, .055))
                q(-.25, .25, .965, 1.015, e + .002, dim(steel, .75)); q(-.055, .10, 1.34, 1.44, e + .002, dim(steel, .5))
                q(-.135, -.10, 1.18, 1.46, e + .002, (.02, .02, .022))
                for y in (1.17, 1.41): q(-.145, -.09, y, y + .06, e + .003, (.02, .02, .022))
            else:          # from the side: the shelf standing out from the back wall, the telephone over it
                z = -1 if o @ Z > 0 else 1; r = lambda a0, a1, y0, y1, k_, c: q(*sorted((a0 * z, a1 * z)), y0, y1, k_, c)
                r(a, a - .035, 1.0, 1.80, e, dim(steel, .6)); r(a, .03, .965, 1.015, e + .001, dim(steel, .75)); r(a - .035, a - .13, 1.16, 1.50, e + .001, (.045, .05, .055)); r(a - .13, a - .175, 1.22, 1.45, e + .002, (.02, .02, .022))
            bw = W - .038; n0 = -a; pw = .115          # eight rows, a narrow pane either side
            c = shade(red, .97); H = [S0 + (top - S0) * i / 8 for i in range(1, 8)]
            for x in (-a + pw, a - pw): bar(x - .013, x + .013, S0, top, k, bw + .002, .006, c, 'bd')
            for y in H: bar(-a, a, y - .013, y + .013, k, bw, .006, c, 'ac')
            bar(-a, a, S0 - .02, S0 + .028, k, W - .012, .010, c, 'ac')
            bar(-.255, .255, .215, .535, W - .03, W - .016, .016, shade(red, 1.02))          # the panel below, raised
            if hi:
                bar(-.215, .215, .255, .495, W - .016, W - .009, .010, shade(red, 1.06)); q(-a, a, base, base + .05, W - .022, shade(red, .6))
                for x in (-.31, .31): m.lathe('plain', shade(red, .8), P(x, 2.03, W), [(.012, 0), (.012, .003), (0, .006)], 8, axis=d)
            if door:          # the cup handle, and the strap that shuts the door
                brass = rgb(0xB99A55)
                for y in (1.02, 1.24): m.box('plain', brass, P(.262, y, W + .001), o * .012, UP * .012, d * .014, skip='z')
                (m.tube('plain', brass, P(.262, .995, W + .014), P(.262, 1.265, W + .014), .009, 8, cap=True) if hi else m.box('plain', brass, P(.262, 1.13, W + .012), o * .009, UP * .135, d * .008, skip='z'))
                q(.245, .28, .96, 1.30, W - .010, shade(brass, .7))
            if hi and door:
                for y in (.42, 1.2, 1.88): m.tube('plain', shade(red, .75), P(-.350, y - .05, W + .002), P(-.350, y + .05, W + .002), .010, 8, cap=True)
        else:
            for i in range(1, 8): y = S0 + (top - S0) * i / 8; q(-a, a, y - .014, y + .014, k + .003, red)
        # the sign: an opal panel in a frame, lit from inside, and its word
        q(-W, W, 2.10 if full else 2.08, 2.36, W, shade(red, .82) if not full else shade(red, .9))
        sx, y0, y1 = .315, 2.135, 2.315
        if full: bar(-sx - .024, sx + .024, y0 - .024, y1 + .024, W, W + .010, .008, shade(red, 1.05))
        q(-sx, sx, y0, y1, W + (.0115 if full else .004), (.8157, .8157, .7882), 'glow')
        if full:
            word = 'TELEPHONE'; gap = 1.35; wide = {c: max(r[2] for r in LETTERS[c]) for c in word}; L = sum(wide[c] for c in word) + gap * (len(word) - 1); u = .54 / L; x = -L / 2; right = np.cross(UP, d); sg = 1 if o @ right > 0 else -1
            for c in word:
                for i, (x0, v0, x1, v1) in enumerate(LETTERS[c]):
                    a0, a1 = (x + x0) * u, (x + x1) * u; b0, b1 = (y0 + y1) / 2 + (v0 - 3) * u, (y0 + y1) / 2 + (v1 - 3) * u; ink = (.035, .035, .04); f = W + .0135
                    if c == 'N' and i == 2: a2 = 1.1 * u; m.look('plain', ink, [P(sg * (a0 - .0), b0, f), P(sg * (a0 - .0), b0 - 1.9 * u, f), P(sg * a1, b1, f), P(sg * a1, b1 + 1.9 * u, f)], d)
                    else: q(*sorted((sg * a0, sg * a1)), b0, b1, f, ink)
                x += wide[c] + gap
        else: q(-.24, .24, 2.19, 2.255, W + .008, (.30, .30, .30))
    # mouldings under the sign and over it
    if full: rings(m, 'plain', [(W, W, 2.06), (.487, .487, 2.078), (.487, .487, 2.092), (W, W, 2.105)], [shade(red, t) for t in (.62, 1.05, 1.12, .9)], cap=False)
    if full: rings(m, 'plain', [(W, W, 2.355), (.482, .482, 2.372), (.489, .489, 2.40), (.489, .489, 2.43), (.476, .476, 2.44)], [shade(red, t) for t in (.6, .85, 1.0, 1.1, 1.0)], cap=False)
    else: rings(m, 'plain', [(W, W, 2.36), (.489, .489, 2.40), (.476, .476, 2.44)], [shade(red, .7), red, red], cap=False)
    # the dome, part of a sphere cut square, and the segmental pediment its cut leaves over each side
    r = .468; R = (2 * r * r + .27 ** 2) / (2 * .27); top = 2.706; H = lambda a, b: top - R + math.sqrt(R * R - a * a - b * b); n = (3, 8, 14)[level]; at = lambda i: -r + 2 * r * i / n
    N = lambda a, b: unit(V(a, H(a, b) - top + R, b))
    for i in range(n):
        for j in range(n):
            f = [(at(i), at(j)), (at(i), at(j + 1)), (at(i + 1), at(j + 1)), (at(i + 1), at(j))]; m.face('plain', [shade(red, .9 + .7 * (H(*p) - 2.44)) for p in f], [V(p[0], H(*p), p[1]) for p in f], [N(*p) for p in f])
    for d, o in ((X, Z), (-X, Z), (Z, X), (-Z, X)):
        arc = [(at(i), H(at(i), r)) for i in range(n + 1)]; P = lambda a, y, k: d * k + o * a + UP * y
        for (a0, y0), (a1, y1) in zip(arc, arc[1:]):
            if not full: m.look('plain', shade(red, .85), [P(a0, 2.435, r), P(a1, 2.435, r), P(a1, y1, r), P(a0, y0, r)], d); continue
            b = .034; f0, f1 = max(2.437, y0 - b), max(2.437, y1 - b)          # a moulded band round the arc, the face set back under it
            m.look('plain', shade(red, .82), [P(a0, 2.437, r - .014), P(a1, 2.437, r - .014), P(a1, f1, r - .014), P(a0, f0, r - .014)], d)
            m.look('plain', shade(red, .6), [P(a0, f0, r - .014), P(a1, f1, r - .014), P(a1, f1, r + .012), P(a0, f0, r + .012)], -UP)
            m.look('plain', shade(red, 1.08), [P(a0, f0, r + .012), P(a1, f1, r + .012), P(a1, y1, r + .012), P(a0, y0, r + .012)], d)
            m.look('plain', shade(red, 1.0), [P(a0, y0, r + .012), P(a1, y1, r + .012), P(a1, y1, r), P(a0, y0, r)], UP)


def beacon(m):
    k, w = rgb(0x1A1A1C), rgb(0xF0F0EC); r = .05; n = 12; ys = [.06, .48, 1.06, 1.64, 2.22]
    m.lathe('plain', k, V(0, -.1, 0), [(.095, 0), (.095, .125), (.088, .135), (.066, .14), (.058, .19), (r, .20)], n, cols=[shade(k, x) for x in (.8, 1.1, 1.7, 1.2, 1.5, 1.2)])
    for i in range(4): a = math.pi / 4 + math.pi / 2 * i; m.lathe('plain', rgb(0x8C9096), V(.078 * math.cos(a), .036, .078 * math.sin(a)), [(.0095, 0), (0, .009)], 5)          # its bolts
    for i, (a, b) in enumerate(zip(ys, ys[1:])):          # the bands, each a sleeve with a lip where the next begins
        c = w if i % 2 else k; g = lambda y: 1 - .16 * max(0, 1 - y / .9); m.lathe('plain', c, V(0, a, 0), [(r, 0), (r, .10), (r, b - a - .006), (r + .0022, b - a - .004), (r + .0022, b - a)], n, cols=[shade(c, x * g(a + y)) for x, y in ((.86, 0), (1, .1), (1, .5), (1.1, .5), (.8, .5))])
    m.look('plain', shade(k, 1.6), [V(-.022, .20, -r - .002), V(.022, .20, -r - .002), V(.022, .40, -r - .002), V(-.022, .40, -r - .002)], -Z)          # the door to its wiring
    m.look('plain', (.5, .51, .53), [V(-.005, .30, -r - .003), V(.005, .30, -r - .003), V(.005, .31, -r - .003), V(-.005, .31, -r - .003)], -Z)
    m.lathe('plain', k, V(0, 2.19, 0), [(r, 0), (.062, .008), (.086, .024), (.090, .034), (.090, .050), (.074, .058), (.05, .062)], n, cols=[shade(k, x) for x in (1, 1.2, 1.6, 2.0, 1.4, 1.2, 1)])
    o = rgb(0xFFB000); q = 9; prof = [(.19 * math.sin(math.pi * i / q) if 0 < i < q else 0, .16 - .16 * math.cos(math.pi * i / q)) for i in range(q + 1)]
    m.lathe('glow-1.7', o, V(0, 2.22, 0), prof, 16, cols=[mix(o, (1, .85, .4), .35 * math.sin(math.pi * i / q)) for i in range(q + 1)])
    m.lathe('plain', shade(o, .55), V(0, 2.38, 0), [(.1915, -.006), (.1932, 0), (.1915, .006)], 16)          # the seam its two halves meet at


def signal(m, red=False):
    grey, box = rgb(0x70747A), rgb(0x1C1E22)
    m.lathe('plain', grey, V(0, -.2, 0), [(.10, 0), (.10, .24), (.075, .30), (.075, .85), (.065, .88), (.065, 3.52), (.045, 3.55)], 16, cols=[shade(grey, x) for x in (.6, .75, .9, .95, 1, 1.05, 1.1)], cap=True)
    m.lathe('plain', shade(grey, .75), V(0, -.005, 0), [(.135, 0), (.135, .018), (.125, .024), (.10, .024)], 16)          # its flange
    m.lathe('plain', shade(grey, .8), V(0, .84, 0), [(.075, 0), (.080, .006), (.080, .028), (.066, .036)], 16)
    m.look('plain', shade(grey, .7), [V(-.03, .20, -.078), V(.03, .20, -.078), V(.03, .52, -.078), V(-.03, .52, -.078)], -Z)
    for y in (2.52, 3.18):          # clamps round the pole, each with an arm to the head
        bx(m, 'plain', shade(grey, .85), -.03, .03, y - .03, y + .03, -.075, -.05, skip=''); m.lathe('plain', shade(grey, .7), V(0, y - .025, 0), [(.066, 0), (.0745, .004), (.0745, .046), (.066, .05)], 16)
    m.look('plain', (.30, .31, .33), [V(-.004, .24, -.0795), V(.004, .24, -.0795), V(.004, .26, -.0795), V(-.004, .26, -.0795)], -Z)
    # the head: a case with rounded ends, a black board edged in white behind it, a hood over each lens
    def plate(hw, y0, y1, z, c, back=True):
        r = .05; P = []
        for cx, cy, a0 in ((hw - r, y1 - r, 0), (-hw + r, y1 - r, 90), (-hw + r, y0 + r, 180), (hw - r, y0 + r, 270)):
            for a in (0, 45, 90): P.append(V(cx + r * math.cos(math.radians(a0 + a)), cy + r * math.sin(math.radians(a0 + a)), z))
        m.look('plain', c, P, -Z); return P
    zf = -.335
    F = plate(.15, 2.36, 3.34, zf, box); B = [p + Z * .27 for p in F]
    for i in range(len(F)): j = (i + 1) % len(F); m.look('plain', shade(box, 1.25), [F[i], F[j], B[j], B[i]], (F[i] + F[j]) / 2 - V(0, 2.85, zf))
    m.look('plain', shade(box, .8), B, Z)
    W = plate(.18, 2.35, 3.35, -.20, (.93, .93, .91)); plate(.166, 2.364, 3.336, -.2035, (.06, .06, .065)); m.look('plain', (.07, .07, .075), [p + Z * .006 for p in W], Z)
    for y in (2.69, 3.01):          # three doors, one to a lens, and the bolts of the board behind
        m.look('plain', (.028, .028, .03), [V(-.148, y - .005, zf - .001), V(.148, y - .005, zf - .001), V(.148, y + .005, zf - .001), V(-.148, y + .005, zf - .001)], -Z)
        for sx in (1, -1): m.look('plain', shade(box, .45), [V(sx * .1505, y - .005, zf), V(sx * .1505, y - .005, zf + .13), V(sx * .1505, y + .005, zf + .13), V(sx * .1505, y + .005, zf)], X * sx)
    for y in (2.55, 2.85, 3.15):
        for sx in (1, -1): bx(m, 'plain', shade(box, 1.7), *sorted((sx * .149, sx * .158)), y - .03, y + .03, zf + .03, zf + .06, skip='')          # its hinge and catch
    for y in (2.52, 3.18): bx(m, 'plain', shade(grey, .7), -.05, .05, y - .035, y + .035, zf + .27, -.05, skip='z')
    for y, c, lit in ((3.15, (1., .1647, .1020) if red else (.4353, .0471, .0275), red), (2.85, (.4353, .2980, 0.), 0), (2.55, (.0275, .4353, .1804) if red else (.1804, .9804, .4941), not red)):
        n = 18; r = .105; ring = lambda q, z: [V(q * math.cos(2 * math.pi * i / n), y + q * math.sin(2 * math.pi * i / n), z) for i in range(n)]
        A, L2, C = ring(r + .012, zf - .001), ring(r, zf - .008), ring(r * .55, zf - .018)
        for i in range(n):
            j = (i + 1) % n; mt = 'glow-1.4' if lit else 'plain'
            m.look('plain', (.03, .03, .032), [A[i], A[j], L2[j], L2[i]], -Z); m.look(mt, [shade(c, .85)] * 2 + [c] * 2, [L2[i], L2[j], C[j], C[i]], -Z)
        m.look('glow-1.4' if lit else 'plain', c if lit else shade(c, 1.25), C, -Z)
        for t in (-.058, -.029, 0, .029, .058):          # the lens's ribs
            h = math.sqrt(max(0, (r * .93) ** 2 - t * t)); f = zf - .0195; m.look('glow-1.4' if lit else 'plain', shade(c, .72 if not lit else .82), [V(-h, y + t - .0025, f), V(h, y + t - .0025, f), V(h, y + t + .0025, f), V(-h, y + t + .0025, f)], -Z)
        for i in range(n):         # the hood: round the top and sides, shorter below
            a0, a1 = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n; mid = math.sin((a0 + a1) / 2)
            if mid < -.35: continue
            L = lambda a: .05 + .075 * max(0, math.sin(a) + .35); e = lambda a, z, q: V(q * math.cos(a), y + q * math.sin(a), z); q = r + .014
            d = V(math.cos((a0 + a1) / 2), math.sin((a0 + a1) / 2), 0)
            m.look('plain', shade(box, 1.3), [e(a0, zf, q), e(a1, zf, q), e(a1, zf - L(a1), q), e(a0, zf - L(a0), q)], d); m.look('plain', (.04, .04, .042), [e(a0, zf, q - .005), e(a1, zf, q - .005), e(a1, zf - L(a1), q - .005), e(a0, zf - L(a0), q - .005)], -d)
    # the push button's yellow box
    y = rgb(0xE8C020); rings2 = [(.07, 1.0), (.07, 1.24)]
    bx(m, 'plain', y, -.07, .07, 1.0, 1.24, -.15, -.05, skip='', foot=.8); bx(m, 'plain', shade(y, .85), -.075, .075, 1.24, 1.252, -.165, -.05, skip=''); m.look('plain', (.09, .09, .10), [V(-.055, 1.09, -.1512), V(.055, 1.09, -.1512), V(.055, 1.225, -.1512), V(-.055, 1.225, -.1512)], -Z)
    m.lathe('plain', (.82, .83, .85), V(0, 1.045, -.15), [(.024, 0), (.024, .008), (.016, .012), (0, .013)], 10, axis=-Z)


def flag(name):
    """The bake's flag as one cloth: its stripes come as quads floating over one another; here each is cut out of what it lies on, and the
    whole cut into strips from hoist to fly so that it can ripple."""
    src = sources.text('london', name)
    m0, _ = read(src); m = Mesh(); n = 7; navy = m0.f[0]; far = max(navy[2], key=lambda p: p[0]); d = unit(far * V(1, 0, 1)); side = np.cross(UP, d); L = far @ d; H = -min(p[1] for p in navy[2])
    U = {(round(p @ d / L), round(p[1] / H)): u for f in m0.f if hexed(f[1][0]) == hexed(navy[1][0]) for p, u in zip(f[2], f[4])}
    def split(q, a, b):          # a convex polygon cut by the line a-b: (its left, its right)
        l, r = [], []; f = lambda p: (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
        for p, w in zip(q, q[1:] + q[:1]):
            fp, fw = f(p), f(w)
            if fp >= -1e-9: l.append(p)
            if fp <= 1e-9: r.append(p)
            if fp * fw < -1e-14: t = fp / (fp - fw); x = (p[0] + (w[0] - p[0]) * t, p[1] + (w[1] - p[1]) * t); l.append(x); r.append(x)
        return l, r
    area = lambda q: sum(p[0] * w[1] - w[0] * p[1] for p, w in zip(q, q[1:] + q[:1])) / 2
    cloth = []
    layers = {}
    for c in components(m0.f):
        o = np.mean([p @ side for p in corners(c)]); pts = corners(c); g = [(p @ d, p[1]) for p in pts]
        if o < -1e-4: continue
        x = sum(p[0] for p in g) / len(g); y = sum(p[1] for p in g) / len(g); g.sort(key=lambda p: math.atan2(p[1] - y, p[0] - x)); layers[len(layers)] = (o, c[0][1][0], g)
    for o, col, g in sorted(layers.values(), key=lambda q: q[0]):
        g = clip(g, [(0, -H), (L, -H), (L, 0), (0, 0)], split)
        if len(g) < 3: continue
        rest = []
        for c, q in cloth:
            for a, b in zip(g, g[1:] + g[:1]):
                l, r = split(q, a, b)
                if len(r) >= 3 and abs(area(r)) > 1e-6: rest.append((c, r))
                q = l
                if len(q) < 3 or abs(area(q)) < 1e-6: break
        cloth = rest + [(col, g)]
    for col, q in cloth:
        for i in range(n):
            x0, x1 = L * i / n, L * (i + 1) / n; g = clip(q, [(x0, -H), (x1, -H), (x1, 0), (x0, 0)], split)
            if len(g) < 3 or abs(area(g)) < 1e-5: continue
            uv = [tuple((1 + y / H) * ((1 - x / L) * U[0, 0][k] + x / L * U[1, 0][k]) - y / H * ((1 - x / L) * U[0, -1][k] + x / L * U[1, -1][k]) for k in range(3)) for x, y in g]
            m.face('flutter', [shade(col, .9 + .10 * math.sin(x * 5.2)) for x, _ in g], [d * x + UP * y for x, y in g], None, uv)
    return m


def hexed(c): return tuple(int(round(x * 255)) for x in c)
def clip(q, box, split):
    for a, b in zip(box, box[1:] + box[:1]):
        q = split(q, a, b)[0]
        if len(q) < 3: return []
    return q


import sources
PARTS = {'stack': stack, 'stack-cap': cap, 'chimney-pot': pot, 'house-stack': house_stack, 'dormer': dormer, 'mast': mast, 'phone-box': phone_box, 'belisha-beacon': beacon, 'traffic-signal': signal, 'traffic-signal-red': lambda m: signal(m, True),
         'pavilion-dormer': lambda m: dormer(m, .65, 2.3, .6, (.38, .35, 1.95), .62)}
GAME = ('halo', 'glow-2', 'halo-2')

if __name__ == '__main__':
    for n in sys.argv[1:] or list(PARTS) + ['flag', 'flag-small']:
        if n.startswith('flag'): m = flag(n)
        else:
            m = Mesh(); PARTS[n](m)
            src = sources.text('london', n); m0, _ = read(src)
            m.f += [f for f in m0.f if f[0] in GAME]          # the lights unchanged
        if n == 'phone-box':
            for lv, end in ((0, '.far'), (2, '.hi')): q = Mesh(); phone_box(q, lv); q.f += [f for f in m0.f if f[0] in GAME]; print('%-16s %4d' % (n + end, q.write(os.path.join(MODELS, n + end + '.obj'), [n + ' (London).', HEAD], ndp=4)))
        P = np.array([p for f in m.f for p in f[2]]); t = m.write(os.path.join(MODELS, n + '.obj'), [n + ' (London).', HEAD], ndp=4); print('%-16s %4d  %s %s' % (n, t, np.round(P.min(0), 3), np.round(P.max(0), 3)))
