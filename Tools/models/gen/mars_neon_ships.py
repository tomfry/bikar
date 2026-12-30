"""The starship and its launch for mars-neon.py. One ship, built twice: standing on its legs (`starship`, its materials textured), and on
its launch table over the blast pit (`starship-launch`: life.json's timeline lifts `stage-1` and shows `flame`; a timeline draws
no pictures, so that one is all vertex colours, and its panels are shapes). Heights, radii and parts are the ones the game reads."""
import math
from mars_neon_kit import *

STEEL, TILE, DARK, FRAME = (.70, .715, .735), (.115, .12, .13), (.07, .073, .08), (.43, .44, .46)
CONCRETE, GLASS, WARM = (.56, .52, .48), (.10, .14, .19), (.95, .78, .50)


def space(p, n, c, mat):
    """Heat's straw tint towards the engines, soot at the foot, a little shade underneath."""
    k = noise(p, 3.3); s = (.965 + .07 * k) * (1 if n[1] > -.3 else 1 + .35 * n[1])
    f = clamp(1 - (p[1] - 1.0) / 7) ** 2 * (.35 + .4 * noise(p, .9)) if mat not in ("concrete", "launch-7a6f66") else 0
    return dim(lerp(c, (.30, .25, .21), f * .6), s)


def ship(m, y0, prof, M, fore, aft, tiles, windows):
    """The ship from its skirt up. `prof`: (radius, height) points, the first the skirt's foot. `tiles`: the side the heat shield is on
    (+1: +z). `windows`: the side the crew's windows are on. `M`: the materials for steel, tiles and dark things."""
    steel, tile, dark = M
    seg = m.q(12, 36, 60); f = on_lathe((0, 0, 0), prof); top = len(prof) - 1
    u0 = .25 if tiles > 0 else .75                                                    # the shield's middle, in turns from +x to +z
    if m.far:
        for i in range(seg):
            for j in range(top):
                a, b = i / seg, (i + 1) / seg; dk = math.sin(TAU * (a + b) / 2) * tiles > .1
                q = [f(a, j, 0), f(b, j, 0), f(b, j + .9999, 0), f(a, j + .9999, 0)]
                if j == top - 1: q = q[:3]
                m.face([x[0] for x in q], TILE if dk or j == top - 1 else STEEL, tile if dk or j == top - 1 else steel, [x[1] for x in q])
    else:
        # The barrel: rings of plate 1.8 m high, welded, each its own shade, two panels deep; the shield's tiles in blocks over them.
        def shade(i, j): return dim(STEEL, .95 + .075 * rnd(j, 3) + .03 * rnd(i // 3, j, 5))
        def hs(j): r = f(0, j, 0)[0][0]; return seg // 2 - 1 if r > 1.2 else seg // 2 - 1
        def is_tile(i): return math.sin(TAU * (i + .5) / seg) * tiles > .06
        vs = [0]
        for j in range(top):
            h = math.dist(prof[j], prof[j + 1]); k = max(1, round(h / 1.8)); vs += [j + (t + 1) / k for t in range(k)]
        vs[-1] = top - 1e-6
        for j in range(len(vs) - 1):
            a, b = vs[j], vs[j + 1] - (1e-6 if vs[j + 1] == int(vs[j + 1]) else 0); tip = f(0, a, 0)[0][0] < 1.7
            wa, wb = f(0, a, 0)[0][1], f(0, b, 0)[0][1]
            for i in range(seg):
                t = is_tile(i) or tip; u, w = i / seg, (i + 1) / seg
                if not t:
                    g = .022 / max(.2, math.dist(prof[min(int(a), top - 1)], prof[min(int(a), top - 1) + 1]))
                    q = [f(u, a + g, 0), f(w, a + g, 0), f(w, b, 0), f(u, b, 0)]; m.face([x[0] for x in q], shade(i, j), steel, [x[1] for x in q])
                    q = [f(u, a, -.004), f(w, a, -.004), f(w, a + g, 0), f(u, a + g, 0)]; m.face([x[0] for x in q], dim(STEEL, .70), steel, [x[1] for x in q])
                else:
                    if b >= top - .001:
                        q = [f(u, a, .03), f(w, a, .03), f(u, b, 0)]; m.face([x[0] for x in q], TILE, tile, [x[1] for x in q]); continue
                    rows = m.q(1, 2, 3); q = [f(u, a, .02), f(w, a, .02), f(w, b, .02), f(u, b, .02)]
                    m.face([x[0] for x in q], dim(TILE, .45), tile, [x[1] for x in q])
                    for r in range(rows):
                        c, d = a + (b - a) * r / rows + g_(a, b, rows), a + (b - a) * (r + 1) / rows; e = .05 / TAU / max(1, f(0, a, 0)[0][0])
                        q = [f(u + e, c, .05), f(w, c, .05), f(w, d, .05), f(u + e, d, .05)]
                        m.face([x[0] for x in q], dim(TILE, .85 + .42 * rnd(i, j, r) ** 2), tile, [x[1] for x in q])
        # The shield's edge, a stepped band down each side.
        for s in (-1, 1):
            u = 0 if s > 0 else .5; ps = [f(u, v, .045)[0] for v in vs if f(u, v, 0)[0][1] < 43 + y0]
            for p, q in zip(ps, ps[1:]): m.bar(p, q, .16, .06, dim(TILE, .9), tile, up=(s, 0, 0), caps=False)
    # The dark ring at its foot, and what's under the skirt.
    r = prof[0][0]; y = prof[0][1]; n = m.q(12, 36, 60)
    m.lathe([(r + .04, y - .02), (r + .06, y + .55), (r + .01, y + .6)], n, dim(DARK, 1.5), dark)
    m.lathe([(r - .28, y + .9), (r - .28, y - .02), (r + .04, y - .02)], n, DARK, dark, crease=.99)
    m.lathe([(0, y + .5), (r - .28, y + .5)], n, dim(DARK, .8), dark)
    if m.far:
        for side in (-1, 1):
            for o in (fore, aft):
                for z, c, k, nz in ((.17, *((TILE, tile) if tiles > 0 else (FRAME, steel)), 1), (-.17, *((TILE, tile) if tiles < 0 else (FRAME, steel)), -1)):
                    m.face([(side * x, yy, z) for x, yy in o], c, k, (0, 0, nz))
        return
    # Hoops and stringers round the engine bay, a cable raceway up its lee side, access doors, thrusters, vents.
    lee = -tiles
    for i in range(seg):
        if is_tile(i): continue
        p, q = f(i / seg, .02, .02), f(i / seg, min(.999, 2.6 / math.dist(prof[0], prof[1])), .02); m.bar((p[0][0], y + .7, p[0][2]), (q[0][0], y + 3.0, q[0][2]), .07, .06, dim(STEEL, .82), steel, up=p[1], caps=False)
    R = max(p[0] for p in prof); H = y0 + 33.5
    with m.push((0, 0, 0), yaw=52):
        m.box((-.32, y + 3.2, lee * (R - .04)), (.02, H, lee * (R + .13)), dim(STEEL, .88), steel, bevel=.03, skip="y")
        for yy in steps(y + 4.5, H - 1, m.q(1, 9, 18)): m.box((-.36, yy, lee * (R - .02)), (.06, yy + .10, lee * (R + .16)), dim(STEEL, .7), steel, skip="z" if lee > 0 else "Z")
    def plate(u, ya, yb, w, col, mat, bolt=True):                                    # a door on the barrel, following its curve
        k = max(1, round(w / R / TAU * seg)); i0 = round(u * seg - k / 2); c = [(i0 + i) / seg for i in range(k + 1)]      # on the barrel's own facets
        P = lambda a, h, o: ((R + o) * math.cos(TAU * a), h, (R + o) * math.sin(TAU * a)); N = lambda a: (math.cos(TAU * a), 0, math.sin(TAU * a))
        for a, b in zip(c, c[1:]):
            m.quad(P(a, ya - .06, .012), P(b, ya - .06, .012), P(b, yb + .06, .012), P(a, yb + .06, .012), dim(STEEL, .5), steel, [N(a), N(b), N(b), N(a)])
            m.quad(P(a, ya, .035), P(b, ya, .035), P(b, yb, .035), P(a, yb, .035), col, mat, [N(a), N(b), N(b), N(a)])
        for a in (c[0], c[-1]): m.bar(P(a, ya - .06, .03), P(a, yb + .06, .03), .07, .05, dim(STEEL, .5), steel, up=N(a), caps=False)
    lu = .75 if tiles > 0 else .25
    plate(lu + .085, y + 4.2, y + 5.6, 1.0, dim(STEEL, .92), steel); plate(lu - .11, y + 1.0, y + 2.2, .9, dim(STEEL, .9), steel); plate(lu + .06, y0 + 20.5, y0 + 21.9, 1.0, dim(STEEL, .93), steel)
    plate(lu + .0 + .10, y0 + 23.0, y0 + 29.5, 4.6, dim(STEEL, .985), steel)                                          # the payload bay's door
    for s in (-1, 1):
        for yy in (y0 + 22.0, y0 + 35.2 - 2.5):                                          # thruster pods
            a = TAU * (lu + s * .19); c = (R * math.cos(a), yy, R * math.sin(a)); e = (math.cos(a), 0, math.sin(a)); t = (-e[2], 0, e[0])
            m.lathe([(.34, -.05), (.30, .16), (.18, .22), (0, .22)], m.q(6, 12, 18), dim(STEEL, .75), steel, at=c, axis=e)
            for q in (-.11, .11): m.cyl(add(c, add(mul(t, q), mul(e, .18))), add(c, add(mul(t, q), mul(e, .27))), .05, .075, n=m.q(4, 8, 12), col=DARK, mat=dark, caps=(False, True))
    # The crew's windows: panes in a dark band, framed.
    wy, wz = y0 + 29.75, windows
    k = 7
    for i in range(k):
        a0, a1 = [math.radians((90 if wz > 0 else 270) + (t - k / 2) * 11) for t in (i, i + 1)]
        P = lambda a, h, o: ((R + o) * math.cos(a), h, (R + o) * math.sin(a)); N = lambda a: (math.cos(a), 0, math.sin(a))
        m.quad(P(a0, wy - .12, .06), P(a1, wy - .12, .06), P(a1, wy + .72, .06), P(a0, wy + .72, .06), DARK, dark, [N(a0), N(a1), N(a1), N(a0)])
        b0, b1 = a0 + .022, a1 - .022
        m.quad(P(b0, wy, .075), P(b1, wy, .075), P(b1, wy + .6, .075), P(b0, wy + .6, .075), [GLASS, GLASS, (.30, .40, .50), (.30, .40, .50)], dark, [N(b0), N(b1), N(b1), N(b0)])
        m.bar(P(a0, wy - .12, .08), P(a0, wy + .72, .08), .06, .07, FRAME, steel, up=N(a0), caps=False)
        for h in (wy - .12, wy + .72): m.bar(P(a0, h, .08), P(a1, h, .08), .07, .08, FRAME, steel, up=N(a0), caps=False)
        if i == k - 1: m.bar(P(a1, wy - .12, .08), P(a1, wy + .72, .08), .06, .07, FRAME, steel, up=N(a1), caps=False)
    for s in (-1, 1): [flap(m, o, s, r0_, M, tiles) for o, r0_ in ((fore, .46), (aft, .56))]


def g_(a, b, rows): return (b - a) / rows * .06


def flap(m, o, side, thick, M, tiles):
    """A flap: a tapered slab from its hinge (o[0], o[1], low to high) out to its tip (o[3], o[2]), tiled to windward, ribbed to lee,
    on a hinge with its fairing."""
    steel, tile, dark = M
    A, B, C, D = o; nu, nv = m.q(1, 3, 6), m.q(1, 6, 12)
    def P(u, v): lo, hi = lerp(A, D, u), lerp(B, C, u); return lerp(lo, hi, v)
    def T(u, v): return (thick * (1 - u) + .16 * u) / 2 * (1 if .001 < u * 1 < .999 or u < .5 else .75)
    V = lambda u, v, s: (side * P(u, v)[0], P(u, v)[1], s * T(u, v))
    for s in (-1, 1):
        shield = s == tiles; c, k = (TILE, tile) if shield else (dim(STEEL, .86), steel)
        for i in range(nu):
            for j in range(nv):
                a, b, e, d = i / nu, (i + 1) / nu, j / nv, (j + 1) / nv; g = .012
                m.quad(V(a, e, s), V(b, e, s), V(b, d, s), V(a, d, s), dim(c, .5 if shield else .72), k, (0, 0, s))
                q = [V(a + g, e + g * .5, s), V(b, e + g * .5, s), V(b, d, s), V(a + g, d, s)]; q = [(x, y, z + s * .02) for x, y, z in q]
                m.quad(*q, dim(c, .88 + (.4 if shield else .12) * rnd(i, j, side + 3, int(A[1]))), k, (0, 0, s))
    E = [(0, 0), (1, 0), (1, 1), (0, 1)]
    for i in range(3 if not m.hi else 3):                                               # its three free edges, blunt
        (u0, v0), (u1, v1) = E[i], E[i + 1]; a, b = V(u0, v0, 1), V(u1, v1, 1); c, d = V(u1, v1, -1), V(u0, v0, -1)
        mid = P(.5, .5); n = (side * ((P(u0, v0)[0] + P(u1, v1)[0]) / 2 - mid[0]), (P(u0, v0)[1] + P(u1, v1)[1]) / 2 - mid[1], 0)
        d2 = sub(b, a); n = norm(sub(n, mul(d2, dot(n, d2) / dot(d2, d2))))
        x, y = [tuple((add(p, mul(n, .07)))) for p in (lerp(a, d, .5), lerp(b, c, .5))]
        m.quad(a, b, y, x, dim(TILE, 1.2), tile, norm(add(n, (0, 0, .8)))); m.quad(x, y, c, d, dim(TILE, 1.2), tile, norm(add(n, (0, 0, -.8))))
    # The hinge: a drum along the root, knuckles on it, the fairing over it.
    a, b = (side * A[0], A[1] - .02, 0), (side * B[0], B[1] + .02, 0); n = m.q(6, 12, 14); L = length(sub(b, a)); d = norm(sub(b, a))
    m.cyl(a, b, .36, n=n, col=dim(TILE, 1.15), mat=dark, bevel=.06)
    for t in steps(.08, .92, m.q(1, 4, 4)): p = lerp(a, b, t); m.cyl(sub(p, mul(d, .22)), add(p, mul(d, .22)), .43, n=n, col=FRAME, mat=steel, bevel=.04)


def engine(m, at, r, h, M, big=False):
    """An engine: a bell with its cooling hoops, the throat and the plumbing above. `at` is the middle of its mouth."""
    steel, tile, dark = M; x, y, z = at; n = m.q(8, 20, 18)
    prof = [(r, 0), (r * .96, h * .14), (r * .84, h * .34), (r * .64, h * .56), (r * .42, h * .74), (r * .27, h * .84)]
    m.lathe(prof, n, [dim(FRAME, .60), dim(FRAME, .66), dim(FRAME, .74), dim(FRAME, .82), FRAME], steel, at=at, crease=.6)
    m.lathe([(q * .95, yy + .004) for q, yy in prof][::-1], n, [dim(DARK, .5), DARK, DARK, dim(DARK, 1.4), dim(DARK, 1.9)], dark, at=at, crease=.6)
    m.lathe([(r * .95, .004), (r, 0)], n, FRAME, steel, at=at)
    if m.far: return
    for t in ((.02, .20, .44) if m.hi else (.02, .34)):
        q = next(p0[0] + (p1[0] - p0[0]) * (t - p0[1] / h) / ((p1[1] - p0[1]) / h) for p0, p1 in zip(prof, prof[1:]) if p0[1] / h <= t <= p1[1] / h)
        m.ring((x, y + h * t, z), (0, 1, 0), q + .01, .028, m.q(3, 20, 16), 3, dim(FRAME, 1.05), steel)
    m.lathe([(r * .27, h * .84), (r * .30, h * .88), (r * .30, h * 1.0)], m.q(5, 10, 16), dim(FRAME, .9), steel, at=at)


def feet(m, M, r, y1):
    """Six short legs with pads, from the skirt to the ground."""
    steel, tile, dark = M
    for i in range(6):
        a = TAU * (i + .5) / 6; e = (math.cos(a), 0, math.sin(a)); p = lambda R, y: (e[0] * R, y, e[2] * R)
        m.cyl(p(r - .22, y1 + .35), p(r - .35, .12), .15, .12, n=m.q(4, 10, 10), col=FRAME, mat=steel); m.cyl(p(r - .95, y1 + .45), p(r - .38, .3), .07, n=m.q(3, 6, 10), col=dim(FRAME, .8), mat=steel)
        m.lathe([(.44, 0), (.46, .06), (.18, .16), (0, .16)], m.q(6, 14, 14), dim(FRAME, .8), steel, at=p(r - .40, 0))


def starship(m):
    m.weather = space; M = ("steel", "tiles", "dark")
    prof = [(4.46, 1.4), (4.46, 31.0), (4.41, 34.0), (4.26, 36.5), (3.98, 39.0), (3.55, 41.4), (3.0, 43.6), (2.35, 45.7), (1.62, 47.6), (.9, 49.05), (0, 50.0)]
    if m.far: prof = [prof[0], prof[1], prof[3], prof[5], prof[7], prof[10]]
    ship(m, 1.4, prof, M, [(4.0, 37.5), (3.0, 45.6), (6.2, 43.5), (7.4, 38.0)], [(4.5, 1.6), (4.5, 14.5), (8.3, 9.5), (8.55, 2.0)], 1, -1)
    feet(m, M, 4.46, 1.4)
    for k in range(3): a = math.radians(90 + 120 * k); engine(m, (1.25 * math.cos(a), .55, -1.25 * math.sin(a)), .72, 1.4, M)
    if not m.far:
        for k in range(3): a = math.radians(30 + 120 * k); engine(m, (2.9 * math.cos(a), .42, -2.9 * math.sin(a)), 1.05, 1.5, M)


def launch(m):
    m.weather = space; M = ("launch-c9ccd0", "launch-1c1c20", "launch-1c1c20")
    pad = "launch-7a6f66"; stl = "launch-9a9ea4"
    # The pad: slabs round a round blast pit, scorched, a launch table over it on six legs, water pipes and lamps' posts.
    n = m.q(12, 24, 48); R = 6.2
    def burn(p): d = math.hypot(p[0], p[2]); return lerp(dim(CONCRETE, .93 + .14 * noise(p, 2.2)), (.15, .135, .125), clamp((1 - (d - 5) / 8)) * (.5 + .5 * noise((math.atan2(p[2], p[0]) * 4, d * .2, 0), .7)))
    def sq(a, k): c, s = math.cos(a), math.sin(a); q = 13 / max(abs(c), abs(s)); return ((R + (q - R) * k) * c, .3, (R + (q - R) * k) * s)
    rings = m.q([0, 1], [0, .25, .55, 1], [0, .15, .35, .6, 1])
    ang = sorted(set([TAU * i / n for i in range(n)] + [TAU * (i + .5) / 4 for i in range(4)]))
    for i, a in enumerate(ang):
        b = ang[i + 1] if i + 1 < len(ang) else TAU + ang[0]
        for k0, k1 in zip(rings, rings[1:]):
            q = [sq(a, k0), sq(a, k1), sq(b, k1), sq(b, k0)]; m.face(q, [burn(p) for p in q], pad, (0, 1, 0))
        P = lambda t, r, y: (r * math.cos(t), y, r * math.sin(t))
        m.quad(P(a, R, .3), P(b, R, .3), P(b, R - .5, -1.7), P(a, R - .5, -1.7), [(.24, .21, .19), (.24, .21, .19), (.12, .11, .10), (.12, .11, .10)], pad, [(-math.cos(a), .2, -math.sin(a)), (-math.cos(b), .2, -math.sin(b))] * 1 + [(-math.cos(b), .2, -math.sin(b)), (-math.cos(a), .2, -math.sin(a))])
        m.face([P(a, R - .5, -1.7), P(b, R - .5, -1.7), (0, -.9, 0)], [(.12, .11, .10), (.12, .11, .10), (.17, .155, .145)], pad, [norm((math.cos(a) * .3, 1, math.sin(a) * .3)), norm((math.cos(b) * .3, 1, math.sin(b) * .3)), (0, 1, 0)])
    m.box((-13, -2.1, -13), (13, .3, 13), dim(CONCRETE, .85), pad, skip="yY")
    if not m.far:
        for s in (-1, 1):
            for t in (-6.5, 0, 6.5):                                                    # the slabs' joints, and tie-down plates
                m.box((t - .04, .285, s * 6.6), (t + .04, .315, s * 13), dim(CONCRETE, .38), pad, skip="y"); m.box((s * 6.6, .285, t - .04), (s * 13, .315, t + .04), dim(CONCRETE, .38), pad, skip="y")
            for x, z in ((s * 9.8, 9.8), (s * 9.8, -9.8)): m.box((x - .5, .3, z - .5), (x + .5, .36, z + .5), dim(FRAME, .8), stl, bevel=.02, skip="y"); m.ring((x, .42, z), (1, 0, 0), .2, .045, m.q(4, 10, 16), 4, FRAME, stl)
        # The table: four arcs of box girder (open where the fins' hinges hang), clamps on them, legs down into the pit's lip.
        for quarter in range(4):
            c0 = quarter * 90 + 45; half = 31; k = m.q(2, 5, 10)
            for t0, t1 in zip(steps(c0 - half, c0 + half, k), steps(c0 - half, c0 + half, k)[1:]):
                a, b = math.radians(t0), math.radians(t1); P = lambda t, r, y: (r * math.cos(t), y, r * math.sin(t)); N = lambda t, s, y=0: (s * math.cos(t), y, s * math.sin(t))
                m.quad(P(a, 5.7, 1.05), P(b, 5.7, 1.05), P(b, 5.7, 1.62), P(a, 5.7, 1.62), dim(FRAME, .75), stl, [N(a, 1), N(b, 1), N(b, 1), N(a, 1)])
                m.quad(P(a, 4.75, 1.05), P(b, 4.75, 1.05), P(b, 4.75, 1.62), P(a, 4.75, 1.62), dim(FRAME, .5), stl, [N(a, -1), N(b, -1), N(b, -1), N(a, -1)])
                m.quad(P(a, 4.75, 1.62), P(b, 4.75, 1.62), P(b, 5.7, 1.62), P(a, 5.7, 1.62), dim(FRAME, .85), stl, (0, 1, 0)); m.quad(P(a, 4.75, 1.05), P(b, 4.75, 1.05), P(b, 5.7, 1.05), P(a, 5.7, 1.05), dim(FRAME, .5), stl, (0, -1, 0))
            for t in (c0 - half, c0 + half):
                a = math.radians(t); m.face([(r * math.cos(a), y, r * math.sin(a)) for r, y in ((4.75, 1.05), (5.7, 1.05), (5.7, 1.62), (4.75, 1.62))], dim(FRAME, .7), stl, (math.sin(a) * (1 if t < c0 else -1), 0, -math.cos(a) * (1 if t < c0 else -1)))
            for t in (c0 - 22, c0 + 22):
                a = math.radians(t); p = lambda r, y: (r * math.cos(a), y, r * math.sin(a))
                m.cyl(p(5.35, 1.08), p(6.75, .3), .24, n=m.q(5, 10, 16), col=dim(FRAME, .8), mat=stl); m.lathe([(.5, 0), (.5, .1), (.3, .16)], m.q(5, 10, 16), dim(FRAME, .7), stl, at=p(6.8, .3), caps=(False, True))
                m.bar(p(5.2, 1.9), p(4.66, 1.98), .5, .26, (.62, .42, .13), stl); m.bar(p(5.3, 1.6), p(5.2, 2.0), .42, .42, dim(FRAME, .9), stl, up=(math.cos(a), 0, math.sin(a))); m.cyl(p(5.4, 1.75), p(5.4, 2.35), .07, n=6, col=STEEL, mat=stl)
        for s in (-1, 1):                                                               # the deluge main, its nozzles over the pit
            ps = [(s * 12.2, .62, -9), (s * 12.2, .62, 3.5), (s * 11.4, .62, 4.3), (s * 8.2, .62, 4.3)]
            m.tube(ps, .22, m.q(4, 10, 16), (.30, .40, .52), stl); [m.box((s * 12.2 - .3, .3, z - .12), (s * 12.2 + .3, .5, z + .12), dim(FRAME, .7), stl, skip="y") for z in (-8, -4, 0, 3)]
            m.cyl((s * 8.2, .62, 4.3), (s * 7.0, .9, 3.7), .22, .34, n=m.q(4, 10, 16), col=dim(FRAME, .8), mat=stl)
            m.flange((s * 12.2, .62, -5.9), (0, 0, 1), .36, .12, FRAME, stl, bolts=8)
    m.part("stage-1")
    r = 4.5; y0 = 1.8; prof = [(r, y0), (r, 37.8)]
    for k in range(1, 7): prof.append((r * math.cos(math.pi / 2 * (k / 6) ** 1.0) if k < 6 else 0, 37.8 + 12 * (k / 6)))
    nose = lambda t: r * math.sqrt(max(0, 1 - t ** 2.05))
    prof = [(r, y0), (r, 37.8)] + [(nose(t), 37.8 + 12 * t) for t in (m.q((.3, .6, .85), (.14, .28, .42, .55, .67, .78, .87, .94, .985), (.14, .28, .42, .55, .67, .78, .87, .94, .985)))] + [(0, 49.8)]
    ship(m, 1.8, prof, M, [(4.35, 38.8), (3.75, 45.3), (7.6, 43.4), (8.5, 39.6)], [(4.5, 1.6), (4.5, 14.3), (9.0, 9.6), (9.5, 2.2)], -1, 1)
    for k in range(3): a = TAU * k / 3; engine(m, (1.6 * math.cos(a), -.10, 1.6 * math.sin(a)), 1.05, 2.0, M)
    # The flame: sheaths of light one inside another, the hottest shortest (drawn added together, one colour for all), and its shocks.
    m.part("flame"); nf = m.q(10, 20, 28)
    sheath = lambda col, prof_: m.lathe(prof_, nf, col, "launch-flame")
    C = (1.0, .62, .22)
    sheath(C, [(.4, -40), (1.1, -31), (1.75, -20), (2.2, -9), (2.4, -2.5), (2.15, 0)]); sheath(C, [(0, -27), (.75, -19), (1.35, -10), (1.75, -3.5), (1.8, 0)])
    if not m.far:
        for k in range(3): a = TAU * k / 3; m.lathe([(0, -13), (.35, -9), (.62, -4), (.8, -.1)], m.q(6, 12, 18), C, "launch-flame", at=(1.6 * math.cos(a), 0, 1.6 * math.sin(a)))
        for i in range(m.q(0, 4, 5)): y = -3.2 - 3.4 * i; w = .95 * (1 - i * .13); m.lathe([(0, y - 1.3), (w, y), (0, y + 1.3)], m.q(6, 12, 18), C, "launch-flame")
