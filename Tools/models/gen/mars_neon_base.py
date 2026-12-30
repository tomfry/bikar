"""Mars's buildings for mars-neon.py: Jezero's seven (jezero-*) and Olympus Base. Each function builds one model into a kit Mesh at
the mesh's level (far, full, hi). The footprints, lamps and parts are the ones the maps place and the tests read: the plinths, the
stands and their pivots, the lit windows, the red lamps, and the pad's markings."""
import math
from mars_neon_kit import *

SHELL, PALE, STEEL, DARK = (.84, .835, .81), (.70, .70, .69), (.55, .56, .59), (.17, .175, .19)
CONCRETE, WARM, RED, AMBER = (.66, .62, .57), (1.0, .86, .62), (1.0, .25, .18), (1.0, .72, .25)
ORANGE, BLUE, BLACK, GOLD = (.78, .35, .12), (.20, .36, .56), (.075, .08, .09), (.72, .56, .28)
GLASS = (.12, .16, .20)


# Pieces ----------------------------------------------------------------------------------------------------------------
def plinth(m, x0, z0, x1, z1, top, bay=4.0):
    """A cast slab on a footing 2 m into the ground, its top in bays with joints between them."""
    m.box((x0, -2.0, z0), (x1, top - (0 if m.far else .04), z1), CONCRETE if m.far else dim(CONCRETE, .72), "concrete", bevel=0 if m.far else .05)
    if m.far: return
    nx, nz = max(1, round((x1 - x0) / bay)), max(1, round((z1 - z0) / bay))
    s = m.q(1, 1, 2)
    m.patch(on_plane((x0, top - .04, z1), (1, 0, 0), (0, 0, -1)), steps(.06, x1 - x0 - .06, nx), steps(.06, z1 - z0 - .06, nz),
            lambda i, j: dim(CONCRETE, .93 + .12 * rnd(i, j, int(x1 * 3))), "concrete", gap=(.06, .06), lift=.04, sub_=(s, s))
    if m.hi:                                                                         # lifting eyes at the corners
        for x in (x0 + .5, x1 - .5):
            for z in (z0 + .5, z1 - .5): m.ring((x, top + .05, z), (1, 0, 0), .09, .018, 10, 5, STEEL, "metalwork")


def door(m, w, h, glow, col=SHELL):
    """A pressure door in the plane z 0, facing -z, its foot at y 0: lit round its leaf and through its window."""
    if m.far: m.face([(w / 2, 0, -.06), (-w / 2, 0, -.06), (-w / 2, h, -.06), (w / 2, h, -.06)], WARM, glow); return
    t = .16
    for x in (-1, 1): m.box((x * (w / 2 + t / 2) - t / 2, -.02, -.16), (x * (w / 2 + t / 2) + t / 2, h, .02), dim(STEEL, .8), "metalwork", bevel=.02)
    m.box((-w / 2 - t, h, -.20), (w / 2 + t, h + t, .02), dim(STEEL, .8), "metalwork", bevel=.02)
    m.face([(w / 2, 0, -.03), (-w / 2, 0, -.03), (-w / 2, h, -.03), (w / 2, h, -.03)], WARM, glow)
    a, b, c = w / 2 - .07, h - .07, m.q(0, .12, .16)
    leaf = [(-a + c, .06), (a - c, .06), (a, .06 + c), (a, b - c), (a - c, b), (-a + c, b), (-a, b - c), (-a, .06 + c)]
    m.prism(leaf, -.11, -.05, col, "shell", caps=(True, False))
    y = h * .70; n = m.q(6, 12, 20)
    m.cyl((0, y, -.11), (0, y, -.15), .27, n=n, col=DARK, mat="metalwork", caps=(True, False))
    m.lathe([(0, 0), (.20, 0)], n, WARM, glow, at=(0, y, -.156), axis=(0, 0, -1))
    m.box((-a * .62, h * .30, -.135), (a * .62, h * .34, -.11), ORANGE, "plain", skip="Z")
    m.bar((a * .55, h * .42, -.16), (a * .55, h * .54, -.16), .035, col=dim(STEEL, .7), mat="metalwork")
    if m.hi:
        m.ring((-a * .25, h * .43, -.17), (0, 0, 1), .13, .016, 18, 6, dim(STEEL, .7), "metalwork")
        for q in range(3):
            e = TAU * q / 3 + .3; m.bar((-a * .25, h * .43, -.17), (-a * .25 + .13 * math.cos(e), h * .43 + .13 * math.sin(e), -.17), .02, col=dim(STEEL, .7), mat="metalwork")
        m.cyl((-a * .25, h * .43, -.11), (-a * .25, h * .43, -.18), .03, n=8, col=DARK, mat="metalwork")
        m.bolts((0, y, -.15), (0, 0, -1), .238, 12, .012, .012, STEEL, "metalwork")
        for yy in (h * .2, h * .5, h * .8): m.cyl((-a - .02, yy - .09, -.13), (-a - .02, yy + .09, -.13), .035, n=8, col=dim(STEEL, .7), mat="metalwork")


def lamp(m, at, out, glow="glow-1.2", col=WARM):
    """A bulkhead lamp on a wall, looking the way `out`."""
    if m.far: return
    o = norm(out); s, u = frame(o)
    p = lambda a, b, c: add(add(at, mul(o, a)), add(mul(s, b), mul(u, c)))
    m.bar(p(0, 0, 0), p(.10, 0, 0), .34, .16, DARK, "plain")
    m.face([p(.105, -.14, -.05), p(.105, .14, -.05), p(.105, .14, .05), p(.105, -.14, .05)], col, glow, o)


def cabinet(m, lo, hi, col, face="z", fan=False):
    """A services cabinet: a cased box with a door's joint, a vent and a lifting frame."""
    m.box(lo, hi, col, "shell", bevel=0 if m.far or m.trim else .04, skip="y")
    if m.far: return
    w, h = hi[0] - lo[0], hi[1] - lo[1]
    z = lo[2] if face == "z" else hi[2]; s = -1 if face == "z" else 1
    for k in range(max(1, round(w / .9))):
        a = lo[0] + w * k / max(1, round(w / .9)); b = a + w / max(1, round(w / .9))
        m.box((a + .07, lo[1] + .12, z), (b - .07, hi[1] - .1, z + s * .025), dim(col, .93), "shell", skip="Z" if s < 0 else "z")
        if m.trim: m.quad((a + .14, lo[1] + h * .62, z + s * .03), (b - .14, lo[1] + h * .62, z + s * .03), (b - .14, lo[1] + h * .62 + .18, z + s * .03), (a + .14, lo[1] + h * .62 + .18, z + s * .03), lerp(DARK, col, .5), "plain", (0, 0, s)); continue
        for q in range(m.q(0, 3, 6)): m.box((a + .14, lo[1] + h * .62 + q * .07, z + s * .025), (b - .14, lo[1] + h * .62 + q * .07 + .035, z + s * .05), DARK, "plain", skip="Z" if s < 0 else "z")
        m.bar((b - .13, lo[1] + h * .4, z + s * .05), (b - .13, lo[1] + h * .52, z + s * .05), .025, col=DARK, mat="plain")
    if fan:
        c = ((lo[0] + hi[0]) / 2, hi[1], (lo[2] + hi[2]) / 2); r = min(w, hi[2] - lo[2]) * .38
        m.lathe([(r, 0), (r, .14), (r * .88, .14), (r * .84, .02), (0, .02)], m.q(8, 14, 24), [dim(col, .9), dim(col, .9), DARK, BLACK], "metalwork", at=c)
        for q in range(m.q(0, 4, 6)):
            a = TAU * q / m.q(1, 4, 6); m.bar(add(c, (0, .09, 0)), add(c, (r * .86 * math.cos(a), .09, r * .86 * math.sin(a))), .09, .015, STEEL, "metalwork", caps=False)


def pipe(m, ps, r, col, mat="metalwork", flange=True, n=None):
    """A pipe with rounded bends and a flange either end."""
    if m.far: return m.tube(ps, r, 4, col, mat)
    k = m.q(1, 2, 4); out = [ps[0]]
    for a, b, c in zip(ps, ps[1:], ps[2:]):
        e = min(r * 3.2, length(sub(a, b)) * .45, length(sub(c, b)) * .45); A, C = add(b, mul(norm(sub(a, b)), e)), add(b, mul(norm(sub(c, b)), e))
        for t in steps(0, 1, k): out.append(lerp(lerp(A, b, t), lerp(b, C, t), t))
    out.append(ps[-1])
    m.tube(out, r, n or m.q(4, 8, 12), col, mat)
    if flange:
        for p, d in ((ps[0], sub(ps[1], ps[0])), (ps[-1], sub(ps[-2], ps[-1]))): m.flange(add(p, mul(norm(d), .05)), d, r * 1.7, .06, dim(col, .85), mat, bolts=8, n=n or m.q(6, 10, 16))


def valve(m, at, r, col=ORANGE):
    """A hand wheel on its stem."""
    if m.far: return
    m.cyl(at, add(at, (0, r * 1.6, 0)), r * .14, n=6, col=STEEL, mat="metalwork")
    m.ring(add(at, (0, r * 1.6, 0)), (0, 1, 0), r, r * .11, m.q(6, 10, 18), m.q(3, 4, 6), col, "plain")
    for q in range(2): e = (r * math.cos(q * math.pi / 2 + .4), 0, r * math.sin(q * math.pi / 2 + .4)); m.bar(add(add(at, (0, r * 1.6, 0)), e), sub(add(at, (0, r * 1.6, 0)), e), r * .14, col=col, mat="plain", caps=False)


def bottles(m, at, k, r=.16, h=1.25, col=BLUE):
    """A rack of gas bottles along x."""
    if m.far: return
    x, y, z = at
    for i in range(k):
        c = (x + (i + .5) * r * 2.35, y, z)
        m.lathe([(r * .9, .05), (r, .1), (r, h - r * 1.1), (r * .78, h - r * .45), (r * .3, h - r * .1), (r * .28, h + .05), (r * .34, h + .06), (r * .34, h + .15)], m.q(6, 10, 16), [col, col, SHELL, SHELL, STEEL, STEEL, STEEL], "shell", at=c, caps=(False, True))
    L = k * r * 2.35
    for yy in (.32, h * .68):
        for s in (-1, 1): m.bar((x - .06, y + yy, z + s * (r + .025)), (x + L + .06, y + yy, z + s * (r + .025)), .03, .05, DARK, "metalwork")
    for e in (-.05, L + .05):
        for s in (-1, 1): m.bar((x + e, y, z + s * (r + .025)), (x + e, y + h * .8, z + s * (r + .025)), .05, col=DARK, mat="metalwork", up=(1, 0, 0))


def crate(m, at, size, yaw, col):
    if m.far: return
    w, h, d = size
    with m.push(at, yaw):
        m.box((-w / 2, .05, -d / 2), (w / 2, h, d / 2), col, "shell", bevel=.03)
        for x in (-w * .3, w * .3): m.box((x - .035, .04, -d / 2 - .015), (x + .035, h + .015, d / 2 + .015), DARK, "plain", skip="y")
        for x in (-w * .42, w * .42): m.box((x - .06, 0, -d / 2), (x + .06, .05, d / 2), DARK, "plain", skip="Y")


def mast_light(m, at, r=.2, glow="glow-2", h=.4):
    """A red obstruction lamp: a glass on a base."""
    n = m.q(4, 10, 16)
    if m.far: m.box((at[0] - r, at[1], at[2] - r), (at[0] + r, at[1] + h, at[2] + r), RED, glow, skip="y"); return
    m.lathe([(r * 1.15, 0), (r * 1.15, h * .14), (r * .95, h * .18)], n, DARK, "metalwork", at=at)
    m.lathe([(r * .9, h * .18), (r * .92, h * .7), (r * .65, h * .93), (0, h)], n, RED, glow, at=at)
    if m.hi:
        for q in range(4): a = TAU * q / 4; m.tube([add(at, (r * 1.05 * math.cos(a), h * .16, r * 1.05 * math.sin(a))), add(at, (r * 1.05 * math.cos(a), h * .75, r * 1.05 * math.sin(a))), add(at, (0, h * 1.06, 0))], r * .05, 4, DARK, "metalwork")


def dish(m, R, depth, rim=.05, ribs=12, feed=True, n=None, col=SHELL, back=STEEL):
    """A dish looking along +y from its vertex at the origin: panelled inside, ribbed behind, a feed on struts."""
    n = n or m.q(12, 28, 48); rings = 3 if m.trim else m.q(2, 4, 6)
    if m.trim: n = 24 if R > 1 else 10; rings = 3 if R > 1 else 1
    prof = [(R * t, depth * t * t) for t in steps(0, 1, rings)]
    if m.far:
        m.lathe(prof, n, col, "shell", crease=.3); m.lathe([(r, y - R * .012) for r, y in prof][::-1], n, dim(col, .7), "shell", crease=.3)
    else:
        for i in range(rings):
            (r0, y0), (r1, y1) = prof[i], prof[i + 1]
            g = 0 if m.trim else min(.035, R * .008)
            def nn(r): return norm((-2 * depth * r / R / R, 1, 0))
            for k in range(n):
                a0, a1 = TAU * k / n, TAU * (k + 1) / n
                P = lambda r, a: (r * math.cos(a), depth * r * r / R / R, r * math.sin(a))
                N = lambda r, a: norm((-2 * depth * r / R / R * math.cos(a), 1, -2 * depth * r / R / R * math.sin(a)))
                c = dim(col, .985 + .03 * rnd(i, k // max(1, n // 16), 5))
                if i == 0: m.face([P(0, a0), P(r1 - g, a0), P(r1 - g, a1)], c, "shell", [N(0, a0), N(r1, a0), N(r1, a1)])
                else: m.face([P(r0 + g, a0), P(r1 - g, a0), P(r1 - g, a1), P(r0 + g, a1)], c, "shell", [N(r0, a0), N(r1, a0), N(r1, a1), N(r0, a1)])
        if not m.trim: m.lathe([(r, y - .03) for r, y in prof], n, dim(col, .5), "shell", crease=.3)       # the joints' floor
        m.lathe([(r, y - .07) for r, y in prof][::-1], n, dim(col, .72), "shell", crease=.3)  # its back
        m.ring((0, depth - .03, 0), (0, 1, 0), R, rim, n, 3 if m.trim else m.q(3, 5, 8), dim(col, .9), "metalwork")
        for k in range(ribs):                                                               # ribs behind, deeper at the hub
            a = TAU * k / ribs; e = (math.cos(a), 0, math.sin(a)); t = norm(cross(e, (0, 1, 0)))
            q = steps(.12, .97, 2 if m.trim else m.q(1, 3, 5)); D = R * .16
            for t0, t1 in zip(q, q[1:]):
                A, B = [add(mul(e, R * x), (0, depth * x * x - .07, 0)) for x in (t0, t1)]
                C, E = [add(mul(e, R * x), (0, depth * x * x - .07 - D * (1 - x) - .03, 0)) for x in (t1, t0)]
                for s in (-1, 1): o = mul(t, s * R * .006); m.face([add(x, o) for x in (A, B, C, E)], back, "metalwork", mul(t, s))
                m.face([add(C, mul(t, R * .006)), sub(C, mul(t, R * .006)), sub(E, mul(t, R * .006)), add(E, mul(t, R * .006))], back, "metalwork", (0, -1, 0))
        for x in (.35, .68) if ribs or not m.trim else (): m.ring((0, depth * x * x - .07 - R * .16 * (1 - x) * .6, 0), (0, 1, 0), R * x, R * .009, n, 3 if m.trim else m.q(3, 4, 6), back, "metalwork")
        m.cyl((0, -.05, 0), (0, -R * .17, 0), R * .16, R * .12, n=m.q(6, 14, 20), col=dim(back, .85), mat="metalwork")
    if feed:
        F = R * R / 4 / depth
        for k in range(3 if m.far else 4):
            a = TAU * (k + .5) / (3 if m.far else 4); b = (R * .72 * math.cos(a), depth * .52, R * .72 * math.sin(a))
            m.cyl(b, (R * .05 * math.cos(a), F, R * .05 * math.sin(a)), R * .012, n=m.q(3, 5, 8), col=back, mat="metalwork", caps=(False, False))
        m.lathe([(0, F - R * .10), (R * .07, F - R * .08), (R * .08, F + R * .02), (R * .05, F + R * .07), (0, F + R * .07)], m.q(6, 12, 18), dim(col, .92), "shell")


def legs_at(half, top, y0, H):
    """The four legs of a lattice mast: each corner's x and z at a height."""
    k = lambda y: half + (top - half) * (y - y0) / (H - y0)
    return lambda sx, sz, y: (sx * k(y), y, sz * k(y))


def lattice(m, at, ys, leg, brace, col, mat, x=True):
    """A braced mast on four round legs: `at` gives a corner at a height, `ys` the bays' joints."""
    C = [(-1, -1), (1, -1), (1, 1), (-1, 1)]; n = m.q(3, 6, 10); bn = 3 if m.trim else m.q(3, 4, 6)
    for c in C: m.cyl(at(*c, ys[0]), at(*c, ys[-1]), leg, leg * .8, n=n, col=col, mat=mat, caps=(False, True))
    for i, (y0, y1) in enumerate(zip(ys, ys[1:])):
        for a, b in zip(C, C[1:] + C[:1]):
            m.cyl(at(*a, y0), at(*b, y1), brace, n=bn, col=col, mat=mat, caps=(False, False))
            if x and not m.far: m.cyl(at(*b, y0), at(*a, y1), brace, n=bn, col=col, mat=mat, caps=(False, False))
            m.cyl(at(*a, y1), at(*b, y1), brace * 1.15, n=bn, col=col, mat=mat, caps=(False, False))
            if m.hi:                                                                # gusset plates where the braces cross and meet
                p = mul(add(add(at(*a, y0), at(*b, y1)), add(at(*b, y0), at(*a, y1))), .25); d = norm(sub(at(*b, y0), at(*a, y0))); o = cross(d, (0, 1, 0))
                m.bar(sub(p, mul(o, .03)), add(p, mul(o, .03)), .22, .22, dim(col, .9), mat)
        if not m.far:
            for c in C: m.cyl(add(at(*c, y1), (0, -.09, 0)), add(at(*c, y1), (0, .09, 0)), leg * 1.45, n=4 if m.trim else n, col=dim(col, .88), mat=mat, caps=(not m.trim,) * 2)
    if not m.far:
        for c in C:
            p = at(*c, ys[0]); m.box((p[0] - leg * 2.6, p[1] - .02, p[2] - leg * 2.6), (p[0] + leg * 2.6, p[1] + .06, p[2] + leg * 2.6), dim(col, .8), mat, bevel=.015)
            for q in range(4): m.face([add(p, (0, .5, 0)), add(p, (0, .06, 0)), add(p, (leg * 2.4 * math.cos(q * TAU / 4), .06, leg * 2.4 * math.sin(q * TAU / 4)))], dim(col, .85), mat) if m.hi else None
            m.bolts((p[0], p[1] + .06, p[2]), (0, 1, 0), leg * 2.7, 4, .03, .05, STEEL, mat) if m.hi else None


# Jezero ----------------------------------------------------------------------------------------------------------------
def tanks(m):
    m.weather = mars(.4)
    plinth(m, -9, -6, 9, 6, .4)
    n = m.q(10, 28, 44); R = 1.6; Y = 2.3
    end = [(0, -4.5), (.55, -4.46), (1.05, -4.30), (1.42, -4.02), (R, -3.62)]
    if m.far: end = [(0, -4.5), (1.15, -4.22), (R, -3.62)]
    for i, x in enumerate((-6.0, -2.0, 2.0, 6.0)):
        tint = BLUE if i < 2 else ORANGE
        c = dim(SHELL, .97 + .05 * rnd(i, 4))
        at = (x, Y, 0)
        m.lathe(end + [(r, -y) for r, y in end[::-1]], n, c, "shell", at=at, axis=(0, 0, 1), crease=.6)
        if m.far:
            for z in (-3, 3): m.box((x - 1.2, .4, z - .25), (x + 1.2, 1.2, z + .25), STEEL, "metalwork", skip="y")
            continue
        # Weld seams and strapping, and the band that says what's in it.
        for z in (-3.6, -1.8, 0, 1.8, 3.6): m.lathe([(R, -.05), (R + .025, -.03), (R + .025, .03), (R, .05)], n, dim(c, .84), "shell", at=(x, Y, z), axis=(0, 0, 1), crease=.99)
        m.lathe([(R + .008, -.34), (R + .008, .34)], n, tint, "shell", at=(x, Y, -2.7), axis=(0, 0, 1))
        for z in (-3.0, 3.0):                                                         # saddles: two webs, a flange round the shell, a base plate
            arc = [(1.66 * math.sin(a), Y - 1.66 * math.cos(a)) for a in steps(math.radians(62), -math.radians(62), m.q(4, 10, 16))]
            prof = arc + [(-1.15, .48), (1.15, .48)]
            for dz in ((-.17, .17) if m.hi else (0,)):
                with m.push((x, 0, z + dz)): m.prism(prof, -.03, .03, STEEL, "metalwork")
            with m.push((x, 0, z)):
                for a, b in zip(arc, arc[1:]): m.bar((*a, 0), (*b, 0), .5, .05, dim(STEEL, .9), "metalwork", up=(a[0] + b[0], a[1] + b[1] - 2 * Y, 0), caps=False)
                m.box((-1.3, .4, -.3), (1.3, .48, .3), dim(STEEL, .85), "metalwork", bevel=.015, skip="y")
                for fx in (-.95, 0, .95): m.box((fx - .025, .48, -.22), (fx + .025, .64 if fx == 0 else 1.0, .22), STEEL, "metalwork", skip="y")
                if m.hi: [m.cyl((a, .48, b), (a, .54, b), .035, n=6, col=STEEL, mat="metalwork") for a in (-1.18, 1.18) for b in (-.2, .2)]
        # The manway in its north end, its gauge, and a relief valve and lifting eyes on top.
        m.cyl((x, Y + .1, -4.36), (x, Y + .1, -4.68), .36, n=m.q(6, 16, 24), col=c, mat="shell", caps=(False, False))
        m.flange((x, Y + .1, -4.70), (0, 0, -1), .45, .10, dim(STEEL, .95), "metalwork", bolts=14, n=m.q(6, 16, 24))
        m.bar((x - .12, Y + .1, -4.80), (x + .12, Y + .1, -4.80), .03, col=DARK, mat="metalwork")
        pipe(m, [(x + .95, 1.35, -4.1), (x + .95, 1.35, -4.42), (x + .95, 3.2, -4.42), (x + .95, 3.2, -4.0)], .03, STEEL, flange=False, n=5)
        m.box((x + .88, 2.1, -4.50), (x + 1.02, 2.6, -4.44), DARK, "plain")
        m.cyl((x, Y + R - .02, -1.0), (x, Y + R + .28, -1.0), .11, n=8, col=STEEL, mat="metalwork"); m.cyl((x, Y + R + .28, -1.0), (x, Y + R + .36, -1.0), .17, n=8, col=tint, mat="plain")
        for z in (-2.2, 2.2): m.ring((x, Y + R + .05, z), (1, 0, 0), .11, .025, m.q(4, 8, 14), 4, STEEL, "metalwork")
        # Its outlet: up over the end, through a valve, to the manifold.
        pipe(m, [(x, 3.55, 4.02), (x, 3.9, 4.35), (x, 3.9, 5.5)], .125, tint if m.hi else STEEL)
        m.box((x - .17, 3.74, 4.72), (x + .17, 4.06, 5.0), dim(STEEL, .8), "metalwork", bevel=.03); valve(m, (x, 4.04, 4.86), .19)
    pipe(m, [(-6.35, 3.9, 5.5), (6.6, 3.9, 5.5), (8.5, 2.2, 5.5), (8.5, .5, 5.5)], .15, STEEL)
    if m.far: return
    for x in (-6, -2, 2, 6): m.flange((x + .5, 3.9, 5.5), (1, 0, 0), .24, .12, dim(STEEL, .85), "metalwork", bolts=8)
    for x in (-8, -4, 0, 4):                                                                   # the manifold's trestles
        m.bar((x, .4, 5.5), (x, 3.72, 5.5), .12, col=STEEL, mat="metalwork", up=(1, 0, 0)); m.box((x - .22, 3.68, 5.35), (x + .22, 3.76, 5.65), STEEL, "metalwork"); m.box((x - .2, .4, 5.3), (x + .2, .45, 5.7), STEEL, "metalwork", skip="y")
    # The transfer pump on its skid, where the manifold comes down, and a cabinet.
    m.box((7.7, .4, 3.4), (8.85, .56, 5.95), dim(STEEL, .7), "metalwork", bevel=.03, skip="y")
    m.cyl((8.4, .95, 3.65), (8.4, .95, 4.6), .30, n=m.q(6, 14, 22), col=BLUE, mat="shell", bevel=.05); m.cyl((8.4, .95, 4.6), (8.4, .95, 5.1), .2, .36, n=m.q(6, 14, 22), col=STEEL, mat="metalwork")
    if m.hi: [m.bar((8.4 + .31 * math.cos(a), .95 + .31 * math.sin(a), 3.75), (8.4 + .31 * math.cos(a), .95 + .31 * math.sin(a), 4.5), .015, .05, dim(BLUE, .9), "plain", up=(math.cos(a), math.sin(a), 0)) for a in steps(0, TAU, 16)[:-1]]
    for z in (3.85, 4.4): m.box((8.15, .56, z - .06), (8.65, .72, z + .06), STEEL, "metalwork")
    cabinet(m, (7.6, .4, -5.6), (8.8, 2.1, -4.9), SHELL)
    # A walkway between the middle tanks up to the valves.
    m.box((-1.0 + .72, 1.9, 4.75), (4.72 - 1.0, 1.96, 5.25), dim(STEEL, .8), "metalwork")
    bottles(m, (-8.7, .4, -5.5), 5)
    crate(m, (-8.2, .4, 5.2), (.9, .7, .7), 12, ORANGE)


def tower(m):
    m.weather = mars(.4)
    H = 26.0; at = legs_at(2.2, .7, 0, H)
    if m.far:
        m.box((-3, -2, -3), (3, .4, 3), CONCRETE, "concrete")
        lattice(m, at, [.4, 7, 13.5, 20, 26], .12, .05, STEEL, "metalwork")
        m.box((-1.6, 20, -1.6), (1.6, 20.3, 1.6), STEEL, "metalwork")
    else:
        plinth(m, -3, -3, 3, 3, .4, 3)
        lattice(m, at, [.4, 4, 8, 12, 16, 20, 23, H], .12, .045, STEEL, "metalwork")
        # The ladder up its south face, the cables beside it, the deck and its rail.
        m.ladder((.35, .4, 2.36), (.35, 20.9, 1.28), (0, 0, 1), dim(STEEL, .9), "metalwork", hoops=True)
        for k in range(m.q(0, 2, 4)): m.tube([(-.5 + k * .09, .4, 2.24), (-.5 + k * .09, 20.0, 1.02)], .03, 4 if not m.hi else 6, BLACK, "plain")
        for y in range(3, 20, m.q(4, 4, 2)): z = 2.2 - 1.5 * y / H; m.box((-.6, y, z - .02), (-.6 + .09 * m.q(1, 3, 5), y + .05, z + .1), STEEL, "metalwork")
        m.box((-1.6, 20.16, -1.6), (1.6, 20.3, 1.6), dim(STEEL, .75), "metalwork", bevel=.02)
        g = m.q(1, 5, 12)
        for i in range(g): x = -1.6 + 3.2 * (i + .5) / g; m.bar((x, 20.32, -1.55), (x, 20.32, 1.55), 3.2 / g * .55, .03, dim(STEEL, .95), "metalwork", caps=False)
        for s in (-1, 1): m.ibeam((-1.55, 20.05, s * 1.1), (1.55, 20.05, s * 1.1), .12, .22, .02, STEEL, "metalwork")
        m.rail([(1.55, 20.3, -.55), (1.55, 20.3, -1.55), (-1.55, 20.3, -1.55), (-1.55, 20.3, 1.55), (0, 20.3, 1.55)], 1.1, dim(STEEL, .95), "metalwork", every=1.05)
        m.rail([(.9, 20.3, 1.55), (1.55, 20.3, 1.55), (1.55, 20.3, .55)], 1.1, dim(STEEL, .95), "metalwork", every=1.05)
        # Panel aerials on the head, whips, a small drum link, and the set's cabinets at the foot.
        for k in range(3):
            a = TAU * k / 3 + math.pi / 2 + .5; c = (math.cos(a), 0, math.sin(a)); p = (c[0] * 1.15, 24.4, c[2] * 1.15)
            with m.push(p, yaw=-math.degrees(a) - 90):
                m.box((-.16, -.95, -.07), (.16, .95, .07), SHELL, "shell", bevel=.05); m.bar((0, 0, .07), (0, 0, .5), .06, col=STEEL, mat="metalwork")
        for x, z, h in ((-.72, -.72, 2.4), (.72, .72, 1.8)): m.cyl((x, H, z), (x, H + h - .02, z), .035, .012, n=m.q(3, 5, 8), col=SHELL, mat="plain")
        with m.push((-1.05, 17.2, -.4), roll=90): m.lathe([(.55, 0), (.55, .3), (.42, .42), (0, .46)], m.q(6, 16, 24), SHELL, "shell"); m.lathe([(0, -.02), (.55, 0)], m.q(6, 16, 24), dim(SHELL, .8), "shell")
        m.bar((-1.05, 17.2, -.4), (-.6, 17.2, -.4), .08, col=STEEL, mat="metalwork")
        cabinet(m, (-1.35, .4, -.9), (-.45, 2.2, -.2), SHELL); cabinet(m, (.0, .4, -.9), (1.3, 1.5, -.1), dim(SHELL, .92), fan=True)
        m.box((-.7, H - .02, -.7), (.7, H + .02, .7), dim(STEEL, .8), "metalwork")
    # The dish, looking east and up, on its yoke off the deck.
    with m.push((1.5, 22.5, 0), roll=-68): dish(m, 2.9, .8, rim=.04, ribs=12, n=m.q(10, 26, 44))
    m.cyl((.55, 20.3, 0), (.95, 22.25, 0), .16, .12, n=m.q(4, 10, 16), col=STEEL, mat="metalwork")
    if not m.far:
        m.box((.72, 21.95, -.35), (1.22, 22.65, .35), dim(STEEL, .75), "metalwork", bevel=.05)
        for s in (-1, 1): m.cyl((1.0, 20.5, s * .75), (1.35, 21.7, s * .5), .04, n=6, col=STEEL, mat="metalwork")
        m.box((.35, 20.3, -.2), (.75, 20.6, .2), STEEL, "metalwork", bevel=.03)
    mast_light(m, (0, H, 0))


def tunnel(m, a, b, r, glow=None, col=PALE, n=None, lite=False):
    """A pressurised passage: a skin on hoops, a flange at each end, blankets lashed between the hoops."""
    n = n or m.q(8, 16 if lite else 20, 24); d = norm(sub(b, a)); L = length(sub(b, a))
    if m.far: m.cyl(a, b, r, n=n, col=col, mat="shell", caps=(False, False)); return
    k = max(2, round(L / 1.15)); f = on_cylinder(a, d, r); s = max(1, n // 8)
    m.patch(f, steps(0, 1, 8), steps(0, L, k), lambda i, j: dim(col, .95 + .1 * rnd(i, j, 3)), "blanket", gap=(.012, .10), lift=.05, seam=(dim(col, .45), "blanket"), sub_=(1 if lite else s, 1))
    for j in range(1, k): m.ring(add(a, mul(d, L * j / k)), d, r + .03, .045, n if not lite else 12, 3 if lite else m.q(3, 4, 5), STEEL, "metalwork")


def hab_window(m, x, y, z0, z1, side, glow):
    """The long lit window down a module's side at x: a strip in a frame with mullions, its corners cut."""
    if m.far: return
    s = side; X = x + .08 * s; k = max(2, round((z1 - z0) / 1.55))
    m.face([(X, y, z0), (X, y + .45, z0), (X, y + .45, z1), (X, y, z1)], WARM, glow, (s, 0, 0))
    out = X + .07 * s
    for yy in (y - .05, y + .47): m.box((x - .1 * s, yy, z0 - .08), (out, yy + .08, z1 + .08), dim(STEEL, .75), "metalwork", bevel=.02, skip="x" if s > 0 else "X")
    for i in range(k + 1): z = z0 + (z1 - z0) * i / k; w = .09 if 0 < i < k else .06; m.box((x - .1 * s, y, z - w), (out, y + .5, z + w), dim(STEEL, .75), "metalwork", skip=("x" if s > 0 else "X") + "yY")


def habs(m):
    m.weather = mars(.5)
    plinth(m, -14, -13, 14, 12, .5)
    n = m.q(12, 32, 48); R, Y = 2.6, 3.4
    for i, x in enumerate((-9.0, 0.0, 9.0)):
        c = SHELL
        end = [(1.35, -10.0), (1.75, -9.9), (2.35, -9.35), (R, -8.9)]
        whole = end + [(r, -z) for r, z in end[::-1]]
        if m.far: m.lathe([(0, -10)] + whole + [(0, 10)], n, c, "shell", at=(x, Y, 0), axis=(0, 0, 1), crease=.6)
        else:
            m.lathe(whole, n, dim(c, .55), "shell", at=(x, Y, 0), axis=(0, 0, 1), crease=.6, caps=(True, True))
            # The shield over the pressure shell: panels round it and along it, one in a while an orange blanket's or a darker spare.
            f = on_cylinder((x, Y, -8.8), (0, 0, 1), R - .02)
            def pc(a, b): q = rnd(a, b, i, 9); return dim(c, .93 + .1 * rnd(a, b, i)) if q > .06 else dim(GOLD, 1.0)
            u = m.q(8, 16, 16); m.patch(f, steps(0, 1, u), steps(0, 17.6, m.q(4, 8, 10)), pc, lambda a, b: "blanket" if rnd(a, b, i, 9) <= .06 else "shell", gap=(.004, .07), lift=.07, sub_=(max(1, n // u), 1), sides=m.hi)
            for s in (-1, 1):                                                        # its end's gores, from the shield in to the hatch's collar
                with m.push((x, Y, 0), pitch=90 * s): m.patch(on_lathe((0, 0, 0), [(R, 8.86), (2.35, 9.33), (1.75, 9.88), (1.38, 9.98)]), steps(0, 1, 12), [1e-6, 1, 2, 3 - 1e-6], lambda a, b: dim(c, .92 + .1 * rnd(a, b, i, s + 5)), "shell", gap=(.006, .03), lift=.05, sub_=(m.q(1, 2, 4), 1))
            for s in (-1, 1):
                m.lathe([(1.35, 0), (1.35, .12), (1.05, .16), (1.0, .06), (0, .06)], m.q(8, 24, 36), [STEEL, STEEL, dim(STEEL, .7), dim(PALE, .85)], "metalwork", at=(x, Y, s * 10.0), axis=(0, 0, s))
                if m.hi: m.bolts((x, Y, s * 10.14), (0, 0, s), 1.22, 24, .035, .03, STEEL, "metalwork")
        # Cradles.
        for z in (-7, -2.5, 2.5, 7):
            if m.far: m.box((x - 1.7, .5, z - .25), (x + 1.7, 1.4, z + .25), STEEL, "metalwork", skip="y"); continue
            arc = [((R + .07) * math.sin(a), Y - (R + .07) * math.cos(a)) for a in steps(math.radians(48), -math.radians(48), m.q(4, 8, 14))]
            with m.push((x, 0, z)):
                for a, b in zip(arc, arc[1:]): m.bar((*a, 0), (*b, 0), .42, .08, dim(STEEL, .9), "metalwork", up=(a[0] + b[0], a[1] + b[1] - 2 * Y, 0), caps=False)
                m.ibeam((-2.1, .72, 0), (2.1, .72, 0), .3, .28, .04, STEEL, "metalwork")
                for q, a in ((-1.9, -46), (1.9, 46), (-1.0, -22), (1.0, 22)): m.bar((q, .84, 0), ((R + .05) * math.sin(math.radians(a)), Y - (R + .05) * math.cos(math.radians(a)), 0), .16, .10, STEEL, "metalwork", caps=False)
                for q in (-1.8, 1.8): m.cyl((q, .5, 0), (q, .6, 0), .26, n=m.q(6, 10, 16), col=dim(STEEL, .8), mat="metalwork"); m.cyl((q, .5, 0), (q, .6, 0), .12, n=6, col=STEEL, mat="metalwork") if m.hi else None
        for s in (-1, 1): hab_window(m, x + s * (R + .06), Y, -7.5, 7.5, s, "glow-1.2")
        # The airlock at its south end.
        if m.far: m.box((x - 1.4, .5, 10), (x + 1.4, 3.6, 12), PALE, "shell", skip="yz")
        else:
            oct_ = lambda e, b: [(x - 1.4 + e + b, .5 + e), (x + 1.4 - e - b, .5 + e), (x + 1.4 - e, .5 + e + b), (x + 1.4 - e, 3.6 - e - b), (x + 1.4 - e - b, 3.6 - e), (x - 1.4 + e + b, 3.6 - e), (x - 1.4 + e, 3.6 - e - b), (x - 1.4 + e, .5 + e + b)]
            m.prism(oct_(0, .35), 10.0, 11.9, PALE, "shell")
            for z in (10.35, 11.2, 11.88): m.prism(oct_(-.05, .35), z - .06, z + .06, dim(STEEL, .85), "metalwork")
            for sx in (-1, 1): m.tube([(x + sx * 1.0, 1.4, 12.1), (x + sx * 1.0, 2.5, 12.1)], .025, m.q(3, 5, 8), ORANGE, "plain"); [m.bar((x + sx * 1.0, yy, 11.9), (x + sx * 1.0, yy, 12.1), .04, col=ORANGE, mat="plain") for yy in (1.42, 2.48)]
            lamp(m, (x, 3.22, 11.94), (0, 0, 1))
        with m.push((x, .6, 11.96), yaw=180): door(m, 1.2, 2.0, "glow-1.5")
        # Radiators on its back: two panels either side of a header, on frames.
        if m.far: m.box((x - 1.6, 6.0, -5), (x + 1.6, 6.15, 5), dim(PALE, 1.05), "shell", skip="y")
        else:
            for z0 in (-5.0, -2.45, .1, 2.65):
                m.box((x - 1.6, 6.08, z0), (x - .1, 6.13, z0 + 2.35), dim(SHELL, 1.03), "shell", skip="y"); m.box((x + .1, 6.08, z0), (x + 1.6, 6.13, z0 + 2.35), dim(SHELL, 1.03), "shell", skip="y")
                for k in range(m.q(0, 4, 7)):
                    z = z0 + 2.35 * (k + .5) / m.q(1, 4, 7)
                    for a, b in ((-1.55, -.12), (.12, 1.55)): m.bar((x + a, 6.14, z), (x + b, 6.14, z), .05, .03, dim(PALE, .8), "metalwork", caps=False)
                for sx in (-1, 1): m.bar((x + sx * 1.35, 5.45, z0 + 1.17), (x + sx * 1.35, 6.08, z0 + 1.17), .06, col=STEEL, mat="metalwork", caps=False, up=(1, 0, 0))
            m.tube([(x, 6.1, -5.3), (x, 6.1, 5.3)], .07, m.q(4, 8, 12), STEEL, "metalwork")
            pipe(m, [(x, 6.1, 5.3), (x, 6.1, 6.4), (x + .9, 5.75, 6.4)], .05, STEEL)
            for z in (-6.4, 7.6): m.lathe([(.32, -.2), (.32, .12), (.42, .16), (.42, .24), (.1, .34)], m.q(6, 12, 18), PALE, "shell", at=(x - .5, 6.05, z), caps=(False, True))
            for s in (-1, 1): m.tube([(x + s * 1.95, 1.85, -9.2), (x + s * 1.95, 1.85, 9.2)], .055, m.q(4, 6, 10), dim(STEEL, .9), "metalwork")
    # The corridor across them.
    if m.far: tunnel(m, (-9, 3.0, -8.5), (9, 3.0, -8.5), 1.4)
    else:
        for a, b in ((-6.5, -2.5), (2.5, 6.5)):
            tunnel(m, (a, 3.0, -8.5), (b, 3.0, -8.5), 1.36)
            m.bar(((a + b) / 2, .5, -8.5), ((a + b) / 2, 1.7, -8.5), .3, .2, STEEL, "metalwork"); m.box(((a + b) / 2 - .4, .5, -8.9), ((a + b) / 2 + .4, .58, -8.1), dim(STEEL, .8), "metalwork", skip="y")
        for s in (-1, 1): m.lathe([(1.55, 0), (1.55, .3), (1.2, .55), (0, .6)], m.q(8, 20, 32), [PALE, PALE, dim(PALE, .9)], "shell", at=(s * 11.35, 3.0, -8.5), axis=(s, 0, 0))
    # The mast, guyed, its lamp red.
    m.cyl((0, 5.9, 4.0), (0, 11.0, 4.0), .09, .05, n=m.q(4, 8, 12), col=STEEL, mat="metalwork")
    if not m.far:
        m.box((-.25, 5.95, 3.75), (.25, 6.1, 4.25), STEEL, "metalwork")
        for a in range(3): q = TAU * a / 3 + .5; m.cyl((0, 9.6, 4), (1.7 * math.cos(q), 5.4 + (.62 if abs(math.cos(q)) < .5 else 0), 4 + 1.7 * math.sin(q)), .012, n=3, col=DARK, mat="plain", caps=(False, False))
        for y, l in ((8.2, .7), (9.0, .55), (9.8, .4)): m.cyl((-l, y, 4), (l, y, 4), .018, n=m.q(3, 4, 6), col=PALE, mat="plain")
        with m.push((.0, 7.4, 3.82), pitch=-70): m.lathe([(0, 0), (.25, .05), (.42, .16)], m.q(6, 14, 20), SHELL, "shell"); m.lathe([(.42, .14), (.25, .03), (0, -.02)], m.q(6, 14, 20), PALE, "shell")
        cabinet(m, (-5.4, .5, 6.2), (-3.6, 2.3, 7.3), SHELL, fan=True); cabinet(m, (3.7, .5, -4.2), (5.3, 1.9, -3.2), dim(SHELL, .9), fan=True)
        pipe(m, [(-3.6, 1.2, 6.7), (-2.95, 1.2, 6.7), (-2.95, 1.2, 5.4), (-2.0, 1.75, 5.4)], .07, STEEL)
        bottles(m, (3.6, .5, 8.6), 6); crate(m, (5.0, .5, 3.4), (1.2, .9, .9), 15, ORANGE); crate(m, (4.2, .5, 2.2), (.9, .7, .8), -20, PALE); crate(m, (-12.6, .5, 9.6), (1.4, 1.0, 1.0), 8, BLUE)
    mast_light(m, (0, 11.0, 4.0), .13, h=.3)


def domes(m):
    m.weather = mars(.4)
    plinth(m, -17, -10, 18, 10, .4)
    for k, (cx, r, h) in enumerate(((-7.0, 9.0, 7.0), (10.5, 6.5, 5.0))): pressure_dome(m, (cx, 0, 0), r, h, .4, 1.6, r + .3, 24 if r > 8 else 20, k, "glow-1.2", (1 / 7, 2 / 7))
    if m.far: tunnel(m, (1.4, 2.4, 0), (4.4, 2.4, 0), 1.3); m.box((-8.5, .4, 8.4), (-5.5, 3.4, 10), PALE, "shell", skip="y")
    else:
        tunnel(m, (1.2, 2.4, 0), (4.9, 2.4, 0), 1.26)
        for x in (2.15, 3.85): m.bar((x, .4, 0), (x, 1.3, 0), .16, .5, STEEL, "metalwork")
        o = lambda e, b: [(-8.5 + b - e, .4), (-5.5 - b + e, .4), (-5.5 + e, .4 + b), (-5.5 + e, 3.4 - b + e), (-5.5 - b + e, 3.4 + e), (-8.5 + b - e, 3.4 + e), (-8.5 - e, 3.4 - b + e), (-8.5 - e, .4 + b)]
        m.prism(o(0, .4), 8.0, 10.1, PALE, "shell")
        for z in (8.9, 10.06): m.prism(o(.06, .4), z - .07, z + .07, dim(STEEL, .85), "metalwork")
        lamp(m, (-7, 3.1, 10.13), (0, 0, 1))
        for s in (-1, 1): m.tube([(-7 + s * 1.05, 1.3, 10.3), (-7 + s * 1.05, 2.4, 10.3)], .025, m.q(3, 5, 8), ORANGE, "plain"); [m.bar((-7 + s * 1.05, y, 10.1), (-7 + s * 1.05, y, 10.3), .04, col=ORANGE, mat="plain") for y in (1.32, 2.38)]
    with m.push((-7, .5, 10.16), yaw=180): door(m, 1.2, 2.1, "glow-1.5")
    if m.far: return
    # Plant between the domes, bottles and stores at the corners.
    cabinet(m, (1.2, .4, 5.2), (3.8, 2.4, 6.6), SHELL, face="Z", fan=True); pipe(m, [(2.0, 2.0, 5.2), (2.0, 2.0, 4.2), (.6, 2.0, 3.6)], .11, STEEL); pipe(m, [(3.2, 1.2, 5.2), (3.2, 1.2, 4.3), (4.9, 1.2, 3.3)], .11, STEEL)
    bottles(m, (-16.4, .4, 8.9), 7); bottles(m, (13.8, .4, -9.2), 6, col=ORANGE)
    crate(m, (16.6, .4, 8.6), (1.3, .9, .9), 20, ORANGE); crate(m, (15.0, .4, 9.0), (.9, .7, .7), -8, PALE); crate(m, (-15.8, .4, -8.8), (1.4, 1.1, 1.0), 4, BLUE)
    for x, z in ((-16.2, 0), (2.7, -7.2)):                                                       # work lamps on posts
        m.cyl((x, .4, z), (x, 4.2, z), .06, .045, n=m.q(4, 8, 12), col=STEEL, mat="metalwork"); m.box((x - .3, 4.15, z - .12), (x + .3, 4.32, z + .12), DARK, "plain", bevel=.03)
        m.face([(x - .25, 4.14, z - .08), (x + .25, 4.14, z - .08), (x + .25, 4.14, z + .08), (x - .25, 4.14, z + .08)], WARM, "glow-1.2", (0, -1, 0))


def pressure_dome(m, c, r, h, foot, spring, base_r, seg, seed, glow, band, deep=None, hub=.16, mat="shell", lite=0):
    """A dome of shield panels on a steel ring, a band of lit windows round it, a hub with vents on top. `band`: the share of the
    way up (0-1, by angle) the windows take; `foot` and `spring` the heights the ring stands from and the dome from."""
    cx, cy, cz = c; at = (cx, spring, cz); k = 1 if m.trim else max(1, m.q(0, 2, 3) - lite); lite = 1 if m.trim else lite; n = m.q(14, seg * k, seg * k); fine = m.hi and not lite; rm = 3 if lite else m.q(3, 4, 5)
    f = on_dome(at, r, h)
    def hoop(y, R, t, col, mat):
        """A pipe round the dome; only its outer half where nobody comes near."""
        if m.trim: m.lathe([(R, -t), (R + t, 0), (R, t)], n, col, mat, at=(cx, y, cz), crease=-1)
        else: m.ring((cx, y, cz), (0, 1, 0), R, t, n, rm, col, mat)
    if m.far:
        vs = [0, band[0], band[1], .5, .75, 1]
        for a, b in zip(vs, vs[1:]):
            for i in range(n):
                q = [f(i / n, a, 0), f((i + 1) / n, a, 0), f((i + 1) / n, b, 0), f(i / n, b, 0)]
                m.face([x[0] for x in q][:3 if b == 1 else 4], WARM if a == band[0] else SHELL, glow if a == band[0] else mat, [x[1] for x in q][:3 if b == 1 else 4])
        m.lathe([(base_r, foot if deep is None else deep), (base_r, spring), (r - .1, spring + .05)], n, STEEL, "metalwork", at=(cx, 0, cz)); return
    top = 1 - hub
    lo = [0, band[0]]; hi = steps(band[1], top, m.q(2, 5, 5 if lite else 6))
    sv = 2 if fine else 1; sm = (dim(SHELL, .42), mat)
    col = lambda i, j: dim(SHELL, .93 + .1 * rnd(i, j, seed))
    m.patch(f, steps(0, 1, seg), lo, col, mat, gap=(.05 / r / TAU * 2, .05 / r), lift=.06, seam=sm, sub_=(k, 1), sides=fine)
    m.patch(f, steps(0, 1, seg), hi, lambda i, j: col(i, j + 7) if rnd(i, j, seed, 2) > .05 else dim(PALE, .82), mat, gap=(.06 / r / TAU * 2, .05 / r), lift=.06, seam=sm, sub_=(k, sv), sides=fine)
    # The lit band: glass behind a frame's sills and mullions.
    for i in range(n):
        q = [f(i / n, band[0], .02), f((i + 1) / n, band[0], .02), f((i + 1) / n, band[1], .02), f(i / n, band[1], .02)]
        m.face([x[0] for x in q], WARM, glow, [x[1] for x in q])
    for v in band:
        p, _ = f(0, v, .04); hoop(p[1], p[0] - cx, .085, dim(STEEL, .7), "metalwork")
    for i in range(seg):
        q = steps(band[0], band[1], 2 if fine else 1); w = .11 if i % 4 else .26
        for a, b in zip(q, q[1:]):
            (A, na), (B, nb) = f(i / seg, a, .05), f(i / seg, b, .05); m.bar(A, B, w, .09, dim(STEEL, .7), "metalwork", up=na, caps=False, sides=(2,) if m.trim else (0, 1, 2, 3))
    # The hub: a collar, a hatch, vents.
    pr, pn = f(0, top, .02); R = pr[0] - cx; y = pr[1]; T = spring + h - y; nn = m.q(8, 16 if lite else 24, 24 if lite else 32)
    m.lathe([(R + .12, -.05), (R + .12, .14), (R * .86, .2), (R * .80, T * .72), (R * .55, T * .86), (0, T * .9)], nn, [dim(STEEL, .8), STEEL, dim(STEEL, .8), PALE, PALE], "metalwork", at=(cx, y, cz), crease=.9)
    m.lathe([(R * .30, 0), (R * .30, T * .1 + .12), (R * .38, T * .1 + .14), (R * .38, T * .1 + .22), (0, T * .1 + .26)], 12 if lite else m.q(6, 14, 22), PALE, mat, at=(cx, y + T * .84, cz))
    for i in range(3 if lite else m.q(0, 4, 6)):
        a = TAU * (i + .3) / (3 if lite else m.q(1, 4, 6)); p = (cx + R * .62 * math.cos(a), y + T * .76, cz + R * .62 * math.sin(a)); m.cyl(p, add(p, (0, .34, 0)), .09, n=4 if m.trim else m.q(4, 8, 8 if lite else 12), col=STEEL, mat="metalwork", caps=(not m.trim,) * 2); m.cyl(add(p, (0, .34, 0)), add(p, (0, .42, 0)), .15, n=5 if m.trim else m.q(4, 8, 8 if lite else 12), col=dim(STEEL, .8), mat="metalwork")
    # The steel ring it stands on: plates between stiffeners, a pipe round it, the dust banked against it.
    y0 = foot if deep is None else foot
    if deep is not None: m.lathe([(base_r, deep), (base_r, foot + .02)], n, dim(CONCRETE, .8), "concrete", at=(cx, 0, cz))
    if m.trim: m.lathe([(base_r + .08, y0), (base_r + .02, y0 + .15), (base_r - .02, spring - .11), (base_r + .06, spring + .02), (r - .1, spring + .05)], n, [dim(STEEL, .8), STEEL, dim(STEEL, .85), dim(STEEL, .85)], "metalwork", at=(cx, 0, cz), crease=.95)
    else: m.lathe([(base_r + .10, y0), (base_r + .10, y0 + .14), (base_r - .02, y0 + .16), (base_r - .02, spring - .12), (base_r + .06, spring - .10), (base_r + .06, spring + .02), (r - .1, spring + .05)], n, [dim(STEEL, .8), dim(STEEL, .8), STEEL, STEEL, dim(STEEL, .85), dim(STEEL, .85)], "metalwork", at=(cx, 0, cz), crease=.95)
    for i in range(seg):
        a = TAU * i / seg; e = (math.cos(a), 0, math.sin(a)); p = lambda R_, y_: (cx + e[0] * R_, y_, cz + e[2] * R_)
        m.bar(p(base_r + .02, y0 + .14), p(base_r + .02, spring - .1), .07, .10, dim(STEEL, .92), "metalwork", up=e, caps=False, sides=(2,) if m.trim else (0, 1, 2, 3))
        if fine: m.cyl(p(base_r + .07, y0 + .14), p(base_r + .07, y0 + .17), .03, n=5, col=STEEL, mat="metalwork", caps=(False, True))
    hoop(y0 + .62, base_r + .13, .05, dim(ORANGE, .9), "plain")


def greenhouse(m):
    m.weather = mars(.8)
    plinth(m, -10.5, -17, 10.5, 19, .8)
    R, L = 4.5, 30.0; n = m.q(6, 16, 18); bays = 10
    def glasscol(p, x):                                                                         # beds of green low down, lamps' pale light above
        h = clamp((p[1] - .8) / R); g = noise(add(p, (x, 0, 0)), .75); g2 = noise(p, 2.1)
        leaf = lerp((.16, .34, .12), (.44, .66, .24), g); air = lerp((.62, .78, .58), (.90, .96, .82), clamp(h * 1.15))
        return lerp(leaf, air, clamp((h - .20 - .28 * g2) / .16))
    for x in (-5.0, 5.0):
        f = lambda u, v, h: ((x + (R + h) * math.cos(math.pi * u), .8 + (R + h) * math.sin(math.pi * u), v), (math.cos(math.pi * u), math.sin(math.pi * u), 0))
        # Its lit glass, painted with what grows inside it.
        cu, cv = (n, 5) if m.far else (m.q(6, 20, 20), m.q(5, 40, 40))
        for i in range(cu):
            for j in range(cv):
                U, V = (i / cu, (i + 1) / cu), (-L / 2 + L * j / cv, -L / 2 + L * (j + 1) / cv)
                q = [f(U[0], V[0], 0), f(U[1], V[0], 0), f(U[1], V[1], 0), f(U[0], V[1], 0)]
                m.face([a[0] for a in q], [glasscol(a[0], x) for a in q], "glow-0.6", [a[1] for a in q])
        for z, s in ((-L / 2, -1), (L / 2, 1)):
            if s > 0: continue                                                                  # (its south end is the plant room's)
            k = m.q(6, 16, 24); rows = m.q(1, 4, 6)
            for i in range(k):
                for j in range(rows):
                    P = lambda a, t: (x + R * t * math.cos(math.pi * a), .8 + R * t * math.sin(math.pi * a), z)
                    c = [P(i / k, j / rows), P((i + 1) / k, j / rows), P((i + 1) / k, (j + 1) / rows), P(i / k, (j + 1) / rows)]
                    if j == 0: c = c[1:]
                    m.face(c, [glasscol(a, x) for a in c], "glow-0.6", (0, 0, s))
        if m.far:
            for j in range(0, bays + 1, 2): z = -L / 2 + L * j / bays; m.tube([f(u, z, .03)[0] for u in steps(0, 1, 6)], .09, 3, STEEL, "metalwork", caps=False)
            continue
        # The ribs, the ridge and purlins, and the glazing bars between.
        for j in range(bays + 1):
            z = -L / 2 + L * j / bays; w = .16
            pts = [f(u, z, .06) for u in steps(0, 1, n)]
            for (A, na), (B, nb) in zip(pts, pts[1:]): m.bar(A, B, w, .16, STEEL, "metalwork", up=add(na, nb), caps=False)
            for u in (0, 1): p = f(u, z, .06)[0]; m.box((p[0] - .2, .8, z - .17), (p[0] + .2, .95, z + .17), dim(STEEL, .8), "metalwork", skip="y")
        for u in (.12, .31, .5, .69, .88):
            p, q = f(u, -L / 2, .06), f(u, L / 2, .06); m.bar(p[0], q[0], .12 if u == .5 else .075, .10, STEEL, "metalwork", up=p[1])
        for j in range(bays * m.q(1, 3, 4)):
            if j % m.q(1, 3, 4) == 0: continue
            z = -L / 2 + L * j / (bays * m.q(1, 3, 4)); pts = [f(u, z, .03) for u in steps(0, 1, n)]
            for (A, na), (B, nb) in zip(pts, pts[1:]): m.bar(A, B, .035, .05, dim(PALE, .95), "metalwork", up=add(na, nb), caps=False)
        for s in (-1, 1): m.box((x + s * (R + .03) - .09, .8, -L / 2), (x + s * (R + .03) + .09, 1.32, L / 2), dim(PALE, .95), "shell", skip="y")       # its kerb
        # Ridge vents that open, and the gable's frame and door.
        for j in range(bays):
            if j % 2: continue
            z = -L / 2 + L * (j + .5) / bays; A, na = f(.53, z, .10); B, nb = f(.60, z, .42); m.bar((A[0], A[1], z - 1.2), (A[0], A[1], z + 1.2), .06, col=STEEL, mat="metalwork")
            m.bar(((A[0] + B[0]) / 2, (A[1] + B[1]) / 2, z - 1.15), ((A[0] + B[0]) / 2, (A[1] + B[1]) / 2, z + 1.15), length(sub(B, A)), .05, PALE, "shell", up=cross(norm(sub(B, A)), (0, 0, 1)))
        z = -L / 2 - .05
        for a in (.2, .35, .65, .8): m.bar((x + R * math.cos(math.pi * a), .8, z), (x + R * math.cos(math.pi * a), .8 + R * math.sin(math.pi * a), z), .09, .1, STEEL, "metalwork", caps=False, up=(0, 0, 1))
        m.bar((x - R * .87, 3.05, z), (x + R * .87, 3.05, z), .1, .1, STEEL, "metalwork")
        m.box((x - .95, .8, z - .35), (x + .95, 3.0, z + .05), PALE, "shell", bevel=.05, skip="y")
        with m.push((x, .82, z - .36)): door(m, 1.1, 1.9, "glow-1.2")
        lamp(m, (x, 3.3, z - .06), (0, 0, -1))
    # The plant room.
    if m.far:
        m.box((-10, .8, 15), (10, 5, 19), SHELL, "shell", skip="y"); m.box((-3, 5, 16), (3, 6.2, 18.5), PALE, "metalwork", skip="y"); return
    m.box((-9.94, .8, 15.06), (9.94, 4.9, 18.94), dim(SHELL, .5), "shell", skip="yY")
    for o, U, w in (((9.94, .8, 18.94), (0, 0, -1), 3.88), ((-9.94, .8, 15.06), (0, 0, 1), 3.88), ((-9.94, .8, 18.94), (1, 0, 0), 19.88), ((9.94, .8, 15.06), (-1, 0, 0), 19.88)):
        k = max(2, round(w / 2.2))
        m.patch(on_plane(o, U, (0, 1, 0)), steps(0, w, k), [0, .5, 2.2, 4.1], lambda i, j: dim(STEEL, .85) if j == 0 else dim(SHELL, .94 + .08 * rnd(i, j, int(w))), lambda i, j: "metalwork" if j == 0 else "shell", gap=(.05, .05), lift=.06, sides=m.hi)
    m.box((-10.12, 4.86, 14.95), (10.12, 5.02, 19.0), dim(PALE, .85), "shell", bevel=.04)
    m.patch(on_plane((-10, 5.02, 18.9), (1, 0, 0), (0, 0, -1)), steps(0, 20, 8), steps(0, 3.8, 2), PALE, "shell", gap=(.06, .06), lift=.03)
    X = 10.08; m.face([(X, 2.4, 15.5), (X, 2.85, 15.5), (X, 2.85, 18.5), (X, 2.4, 18.5)], WARM, "glow-1.2", (1, 0, 0))
    for y in (2.33, 2.85): m.box((9.9, y, 15.4), (10.14, y + .07, 18.6), dim(STEEL, .7), "metalwork", skip="x")
    for z in steps(15.44, 18.56, 4): m.box((9.9, 2.36, z - .05), (10.14, 2.9, z + .05), dim(STEEL, .7), "metalwork", skip="xyY")
    # On its roof: the air handler with its fans, ducts down into each vault, a tank of water.
    m.box((-3, 5.05, 16.1), (3, 6.05, 18.4), PALE, "shell", bevel=.06, skip="y")
    for x in (-2, 0, 2):
        m.lathe([(.82, 0), (.82, .15), (.72, .15), (.68, .02), (0, .02)], m.q(8, 18, 28), [STEEL, STEEL, DARK, BLACK], "metalwork", at=(x, 6.05, 17.25))
        for q in range(m.q(0, 5, 7)): a = TAU * q / m.q(1, 5, 7); m.bar((x, 6.13, 17.25), (x + .7 * math.cos(a), 6.13, 17.25 + .7 * math.sin(a)), .2, .02, STEEL, "metalwork", caps=False)
        for q in range(m.q(0, 4, 8)): m.box((x - .85, 5.25 + q * .6 / m.q(1, 4, 8), 16.04), (x + .85, 5.29 + q * .6 / m.q(1, 4, 8), 16.1), DARK, "plain", skip="Z")
    for s in (-1, 1):
        pipe(m, [(s * 3.0, 5.55, 17.2), (s * 5.0, 5.55, 17.2), (s * 5.0, 5.55, 14.5), (s * 5.0, 5.1, 13.6)], .30, dim(PALE, 1.05), "shell", n=m.q(6, 14, 20))
        m.lathe([(.75, 0), (.8, .05), (.8, 1.0), (.55, 1.2), (.15, 1.28)], m.q(8, 18, 28), BLUE if s < 0 else PALE, "shell", at=(s * 8.3, 5.05, 17.3), caps=(False, True))
    with m.push((-7.0, .8, 19.0), yaw=180): door(m, 1.3, 2.2, "glow-1.2")
    m.ladder((4.6, .8, 19.02), (4.6, 5.6, 19.02), (0, 0, 1), STEEL, "metalwork", hoops=False)
    crate(m, (0, .8, -15.9), (1.1, .8, .8), 10, ORANGE); crate(m, (.1, 1.6, -15.95), (.8, .5, .6), -5, PALE)
    pipe(m, [(0, .95, 15.0), (0, .95, -14.6)], .09, BLUE, flange=False); pipe(m, [(.28, .95, 15.0), (.28, .95, -14.6)], .09, STEEL, flange=False)


def hangar(m):
    m.weather = mars(.4)
    plinth(m, -9, -12, 9, 13, .4, 5)
    R, L, F = 8.0, 24.0, .4; n = m.q(12, 30, 44)
    P = lambda t, r, z: (r * math.cos(math.pi * t), F + r * math.sin(math.pi * t), z); N = lambda t: (math.cos(math.pi * t), math.sin(math.pi * t), 0)
    # The skin, and the lining 0.3 m inside it (never in the same place: a projected material draws both sides).
    for i in range(n):
        a, b = i / n, (i + 1) / n
        m.quad(P(a, R, -12), P(b, R, -12), P(b, R, 12), P(a, R, 12), PALE, "corrugated", [N(a), N(b), N(b), N(a)])
        I = [mul(N(a), -1), mul(N(b), -1), mul(N(b), -1), mul(N(a), -1)]
        dk = lambda z, t: dim((.40, .39, .38), clamp(.95 - .55 * (z + 12) / 24) * (.72 + .28 * abs(math.cos(math.pi * t))))
        zs = [-11.95, 11.7] if m.far else [-11.95, -6, 0, 6, 11.7]
        for z0, z1 in zip(zs, zs[1:]): m.quad(P(a, R - .3, z0), P(b, R - .3, z0), P(b, R - .3, z1), P(a, R - .3, z1), [dk(z0, a), dk(z0, b), dk(z1, b), dk(z1, a)], "plain", I)
        m.quad(P(a, R - .3, -11.97), P(b, R - .3, -11.97), P(b, R, -11.97), P(a, R, -11.97), dim(STEEL, .8), "metalwork", (0, 0, -1))
    back = [P(t, R, 12)[:2] for t in steps(0, 1, n)]
    m.prism(back, 11.98, 12.0, PALE, "corrugated", caps=(False, True)); lin = [P(t, R - .3, 12)[:2] for t in steps(0, 1, n)]
    m.prism(lin, 11.7, 11.72, (.22, .215, .21), "plain", caps=(True, False))
    if m.far:
        for t0, t1 in zip(steps(0, 1, n), steps(0, 1, n)[1:]): m.bar(P(t0, R, -12), P(t1, R, -12), .4, .4, STEEL, "metalwork", up=N(t0), caps=False)
    else:
        # Outside: hoops over the skin, a ridge walk with vents, a door and plant on its side.
        for z in (-7.2, -2.4, 2.4, 7.2, 11.85):
            pts = [(P(t, R + .05, z), N(t)) for t in steps(0, 1, n)]
            for (A, na), (B, nb) in zip(pts, pts[1:]): m.bar(A, B, .22, .12, dim(STEEL, .95), "metalwork", up=add(na, nb), caps=False)
            for s in (-1, 1): m.box((s * 8.05 - .28, .4, z - .3), (s * 8.05 + .28, .75, z + .3), dim(STEEL, .8), "metalwork", bevel=.03, skip="y")
        for z in (-9.6, -4.8, 0, 4.8, 9.6): m.lathe([(.34, -.1), (.34, .28), (.5, .32), (.5, .42), (.0, .56)], m.q(6, 14, 22), STEEL, "metalwork", at=(0, F + R, z))
        # The mouth: a trussed arch, a hood lamp each side, hazard paint on its feet.
        for r, z in ((R + .02, -12.12), (R - .42, -12.12)):
            pts = [(P(t, r, z), N(t)) for t in steps(0, 1, n)]
            for (A, na), (B, nb) in zip(pts, pts[1:]): m.bar(A, B, .2, .13, STEEL, "metalwork", up=add(na, nb), caps=False)
        for i in range(n): a, b = (i / n, (i + 1) / n); m.bar(P(a, R - .03 if i % 2 else R - .4, -12.12), P(b, R - .4 if i % 2 else R - .03, -12.12), .06, col=STEEL, mat="metalwork", caps=False)
        for s in (-1, 1):
            for k in range(6): m.box((s * 7.82 - .34, .42 + k * .3, -12.27), (s * 7.82 + .30, .72 + k * .3, -12.0), (.80, .62, .12) if k % 2 == 0 else BLACK, "plain", skip="yYZ")
            m.box((s * 4.6 - .35, 6.85, -12.55), (s * 4.6 + .35, 7.15, -12.2), DARK, "plain", bevel=.04)
        # Inside: ribs, light fittings, a crane on rails, a bench and stores against the back wall, a rolled-up door.
        for z in (-7.2, -2.4, 2.4, 7.2):
            pts = [(P(t, R - .4, z), N(t)) for t in steps(0, 1, m.q(6, 16, 24))]
            for (A, na), (B, nb) in zip(pts, pts[1:]): m.bar(A, B, .16, .18, (.42, .42, .43), "plain", up=add(na, nb), caps=False)
        for s in (-1, 1): m.ibeam((s * 5.9, 5.0, -11.4), (s * 5.9, 5.0, 11.4), .22, .3, .03, dim(ORANGE, .75), "plain"); [m.bar((s * 5.9, 5.0, z), (s * 6.3, 5.4, z), .1, col=(.42, .42, .43), mat="plain") for z in (-7.2, -2.4, 2.4, 7.2)]
        m.box((-5.9, 5.18, 3.2), (5.9, 5.55, 3.6), ORANGE, "plain", bevel=.02); m.box((-1.4, 4.75, 3.0), (-.6, 5.18, 3.8), (.24, .24, .26), "plain", bevel=.04)
        m.cyl((-1, 3.2, 3.4), (-1, 4.75, 3.4), .02, n=3, col=BLACK, mat="plain"); m.ring((-1, 3.05, 3.4), (0, 0, 1), .13, .035, m.q(4, 8, 14), 4, ORANGE, "plain", arc=(.0, .8))
        m.box((-4.5, 1.25, 10.7), (1.5, 1.35, 11.6), (.42, .36, .30), "plain"); [m.box((x - .05, .4, 10.8), (x + .05, 1.25, 11.5), DARK, "plain", skip="yY") for x in (-4.4, -1.5, 1.4)]
        for x, w, h, c in ((-4.0, .5, .35, BLUE), (-2.9, .7, .5, PALE), (-.6, .4, .3, ORANGE), (.6, .6, .45, DARK)): m.box((x, 1.35, 11.0), (x + w, 1.35 + h, 11.4), c, "plain", bevel=.02, skip="y")
        for y in (.9, 1.8, 2.7): m.box((2.6, y, 10.9), (5.8, y + .06, 11.6), STEEL, "plain"); [m.box((2.7 + k * .78, y + .06, 11.0), (3.3 + k * .78, y + .3 + .35 * rnd(k, y * 10), 11.5), (ORANGE, PALE, BLUE, DARK)[int(rnd(k, y * 10, 3) * 4)], "plain", skip="y") for k in range(4)]
        for x in (2.6, 5.8): m.box((x - .04, .4, 10.9), (x + .04, 3.2, 11.6), STEEL, "plain", skip="y")
        crate(m, (-6.2, .4, 9.8), (1.4, 1.1, 1.1), 10, BLUE); crate(m, (-6.1, 1.5, 9.8), (1.1, .7, .8), -6, PALE); bottles(m, (5.0, .4, 8.6), 5)
        # The side door and an air plant on the east flank.
        with m.push((8.62, .4, -4.8), yaw=-90):
            m.box((-.85, 0, .0), (.85, 2.45, 1.7), PALE, "shell", bevel=.05, skip="yZ"); door(m, 1.0, 2.0, "glow-1.6")
    for z in (-8, 0, 8):
        if m.far: m.box((-2, 7.6, z - .2), (2, 7.8, z + .2), WARM, "glow-1.6", skip="Y"); continue
        m.box((-2.1, 7.72, z - .28), (2.1, 7.9, z + .28), (.3, .3, .31), "plain", skip="y"); m.box((-2, 7.6, z - .2), (2, 7.72, z + .2), WARM, "glow-1.6", skip="Y")
    # The apron on the ground before it: slabs with joints, tyre marks, the line down the middle.
    nx, nz = m.q(1, 4, 6), m.q(1, 5, 8)
    f = on_plane((-9, .05, -12), (1, 0, 0), (0, 0, -1)); g = 0 if m.far else .05
    def apron(x, z):
        t = max(math.exp(-((abs(x) - 1.35) / .55) ** 2), 0) * .30
        return dim(lerp(lerp(CONCRETE, DUST, .22 + .30 * noise((x, 0, z), 2.7)), (.20, .18, .17), t), 1.0)
    q = m.q(1, 3, 4)
    for i in range(nx * q):
        for j in range(nz * 2 if not m.far else 1):
            nj = nz * 2 if not m.far else 1; ea = lambda k, N_, w: w * k / N_
            u0, u1, v0, v1 = ea(i, nx * q, 18), ea(i + 1, nx * q, 18), ea(j, nj, 14), ea(j + 1, nj, 14)
            if g: u0 += g * (i % q == 0); u1 -= g * (i % q == q - 1); v0 += g * (j % 2 == 0); v1 -= g * (j % 2 == 1)
            c = [f(u, v, 0)[0] for u, v in ((u0, v0), (u1, v0), (u1, v1), (u0, v1))]; m.face(c, [apron(a[0], a[2]) for a in c], "drape-concrete", (0, 1, 0))
    for z in (-24, -20, -16): m.quad((-.2, .17, z), (-.2, .17, z + 2), (.2, .17, z + 2), (.2, .17, z), (1, 1, 1), "drape-marking", (0, 1, 0))
    if not m.far:
        for s in (-1, 1): m.quad((s * 8.2, .17, -25.6), (s * 8.2, .17, -12.2), (s * 8.35, .17, -12.2), (s * 8.35, .17, -25.6), (1, 1, 1), "drape-marking", (0, 1, 0))


def pad(m):
    m.weather = mars(0)
    n = m.q(16, 48, 72); R = 16.0
    rs = m.q([0, 5, 12, 16], [0, 1.6, 3.2, 5.0, 6.9, 9, 11, 13, 14.6, 16], [0, 1, 2, 3.2, 4.5, 6, 7.5, 9, 10.5, 12, 13.3, 14.6, 16])
    P = lambda r, a, y: (r * math.sin(a), y, r * math.cos(a))
    def ground(r, a):                                                                             # scorched by the engines, dust blown out to its edge
        p = P(r, a, 0); k = noise(p, 1.6); s = clamp(1 - (r - 1.5 * k) / 7.5) ** 1.3 * (.55 + .5 * noise((a * 3, r * .15, 0), .5)); d = clamp((r - 9) / 8) * .45 + .12 * k
        return lerp(lerp(CONCRETE, DUST, d), (.13, .115, .11), clamp(s * .85))
    for i in range(n):
        a, b = TAU * i / n, TAU * (i + 1) / n
        for r0, r1 in zip(rs, rs[1:]):
            q = [(r0, a), (r1, a), (r1, b), (r0, b)]
            if r0 == 0: q = q[1:] ; q = [(0, a)] + q[:2]
            m.face([P(r, t, .06) for r, t in q], [ground(r, t) for r, t in q], "drape-concrete", (0, 1, 0), raw=True)
    ink = lambda p: dim((1, 1, 1), .72 + .28 * clamp(length(p) / 9) - .18 * noise(p, .8))
    k = 32; sub_n = m.q(1, 1, 2)
    for i in range(0, k, 2):
        for j in range(sub_n):
            a, b = TAU * (i + j / sub_n) / k, TAU * (i + (j + 1) / sub_n) / k; q = [P(12.5, a, .18), P(12.5, b, .18), P(13.3, b, .18), P(13.3, a, .18)]
            m.face(q, [ink(p) for p in q], "drape-marking", (0, 1, 0))
    s = m.q(1, 6, 8)
    for i in range(s):
        z0, z1 = -6 + 12 * i / s, -6 + 12 * (i + 1) / s
        q = [(-.4, .18, z0), (-.4, .18, z1), (.4, .18, z1), (.4, .18, z0)]; m.face(q, [ink(p) for p in q], "drape-marking", (0, 1, 0))
        if z1 <= -.4 or z0 >= .4 or m.far: q = [(p[2], .18, p[0]) for p in q]; m.face(q, [ink(p) for p in q], "drape-marking", (0, 1, 0))
        else:
            for e0, e1 in ((z0, -.4), (.4, z1)):
                if e1 - e0 > .01: q = [(e0, .18, -.4), (e0, .18, .4), (e1, .18, .4), (e1, .18, -.4)]; m.face(q, [ink(p) for p in q], "drape-marking", (0, 1, 0))
    # Its lights: amber glasses on cast bases.
    for i in range(12):
        p = P(15.2, TAU * i / 12, 0)
        if m.far: m.box((p[0] - .2, 0, p[2] - .2), (p[0] + .2, .35, p[2] + .2), AMBER, "glow-2", skip="y"); continue
        nn = m.q(4, 10, 16); m.lathe([(.30, -.12), (.30, .10), (.24, .15)], nn, dim(STEEL, .7), "metalwork", at=p, caps=(False, True))
        m.lathe([(.2, .15), (.2, .27), (.13, .35), (0, .37)], nn, AMBER, "glow-2", at=p)
    # The blast wall round its west side: raked precast panels between buttresses, a steel lip, scorched on the pad's side.
    a0, a1 = math.radians(200), math.radians(340); seg = 14; k = m.q(1, 1, 2); r0 = 18.35
    for i in range(seg):
        A, B = a0 + (a1 - a0) * i / seg, a0 + (a1 - a0) * (i + 1) / seg; g = 0 if m.far else .0022
        for j in range(k):
            a, b = A + g + (B - A - 2 * g) * j / k, A + g + (B - A - 2 * g) * (j + 1) / k; prof = [(r0 - .45, -1.0), (r0 - .45, .25), (r0 - .12, .5), (r0 + .22, 3.0), (r0 + .5, 3.0), (r0 + .5, -1.0)]
            ys = [prof[0], prof[1], prof[2]] + ([] if m.far else [(r0 + .05, 1.75)]) + prof[3:]
            for u, ((q0, y0), (q1, y1)) in enumerate(zip(ys, ys[1:])):
                inner = y1 <= 3.0 and u < len(ys) - 3
                e = lambda r, y, t: dim(lerp(CONCRETE, (.16, .14, .13), (.45 * math.exp(-((t - 1.5 * math.pi) / .55) ** 2) * (.7 + .5 * noise(P(r, t, y), 1.2)) * clamp(1.2 - y / 3.6)) if inner else 0), .96 + .08 * rnd(i, 8))
                m.quad(P(q0, a, y0), P(q0, b, y0), P(q1, b, y1), P(q1, a, y1), [e(q0, y0, a), e(q0, y0, b), e(q1, y1, b), e(q1, y1, a)], "concrete")
            for t, sg in (((a, -1), (b, 1)) if k == 1 else (((a, -1),) if j == 0 else ((b, 1),))): m.face([P(q, t, y) for q, y in ys], dim(CONCRETE, .75), "concrete", mul(P(1, t + math.pi / 2, 0), sg)) if not m.far or i in (0, seg - 1) else None
            if not m.far: m.bar(P(r0 + .36, a, 3.04), P(r0 + .36, b, 3.04), .40, .08, dim(STEEL, .8), "metalwork")
        if not m.far:
            t = (A + B) / 2; c, d = P(r0 + .5, t, 0), P(1, t, 0); tx = P(1, t + math.pi / 2, 0)
            for y0, y1, o in ((-1.0, 2.7, .75),):
                q = [add(c, (0, y0, 0)), add(add(c, mul(d, o)), (0, y0, 0)), add(add(c, mul(d, o)), (0, .5, 0)), add(c, (0, y1, 0))]
                for sg in (-1, 1): m.face([add(x, mul(tx, sg * .14)) for x in q], dim(CONCRETE, .95), "concrete", mul(tx, sg))
                m.quad(add(q[2], mul(tx, -.14)), add(q[2], mul(tx, .14)), add(q[3], mul(tx, .14)), add(q[3], mul(tx, -.14)), CONCRETE, "concrete", add(d, (0, .4, 0)))
                m.quad(add(q[1], mul(tx, -.14)), add(q[1], mul(tx, .14)), add(q[2], mul(tx, .14)), add(q[2], mul(tx, -.14)), CONCRETE, "concrete", d)
            if m.hi: [m.cyl(add(P(r0 - .10 + .11 * y, t + o, .6 + y * .9), (0, 0, 0)), P(r0 - .16 + .11 * y, t + o, .6 + y * .9), .05, n=8, col=DARK, mat="plain") for y in (0, 1, 2) for o in (-.05, .05)]
    # The control hut behind it, its window on the pad.
    if m.far: m.box((-25, -1.5, -3), (-20, 3.2, 3), SHELL, "shell", skip="y"); return
    m.box((-24.94, -1.5, -2.94), (-20.06, 3.1, 2.94), dim(SHELL, .5), "shell", skip="yY")
    m.box((-25.05, -1.5, -3.05), (-19.95, .32, 3.05), dim(CONCRETE, .95), "concrete", bevel=.04, skip="y")
    for o, U, w in (((-20.06, .32, 2.94), (0, 0, -1), 5.88), ((-24.94, .32, -2.94), (0, 0, 1), 5.88), ((-24.94, .32, 2.94), (1, 0, 0), 4.88), ((-20.06, .32, -2.94), (-1, 0, 0), 4.88)):
        m.patch(on_plane(o, U, (0, 1, 0)), steps(0, w, 4 if w > 5 else 3), [0, 1.35, 2.78], lambda i, j: dim(SHELL, .94 + .08 * rnd(i, j, int(w * 9))), "shell", gap=(.05, .05), lift=.05, sides=m.hi)
    m.box((-25.12, 3.08, -3.12), (-19.75, 3.24, 3.12), dim(PALE, .9), "shell", bevel=.04)
    X = -19.92; m.face([(X, 1.8, -2.2), (X, 2.25, -2.2), (X, 2.25, 2.2), (X, 1.8, 2.2)], WARM, "glow-1.2", (1, 0, 0))
    for y in (1.72, 2.25): m.box((-20.1, y, -2.32), (-19.8, y + .08, 2.32), dim(STEEL, .7), "metalwork", skip="x")
    for z in steps(-2.26, 2.26, 4): m.box((-20.1, 1.76, z - .05), (-19.84, 2.3, z + .05), dim(STEEL, .7), "metalwork", skip="xyY")
    with m.push((-22.5, .32, 3.02), yaw=180): door(m, 1.0, 2.0, "glow-1.2")
    m.box((-23.3, -.6, 3.0), (-21.7, .28, 4.0), dim(STEEL, .8), "metalwork", bevel=.02, skip="y"); [m.box((-23.1, -.6, 4.0 + i * .28), (-21.9, .28 - .2 * (i + 1), 4.28 + i * .28), dim(STEEL, .8), "metalwork", skip="yz") for i in range(3)]
    cabinet(m, (-24.6, 3.24, -1.2), (-23.0, 4.1, .6), PALE, fan=True)
    m.cyl((-20.6, 3.2, -2.5), (-20.6, 6.0 - 1.3, -2.5), .045, n=m.q(4, 8, 12), col=STEEL, mat="metalwork")
    with m.push((-20.6, 4.2, -2.42), pitch=70): m.lathe([(0, 0), (.22, .05), (.38, .15)], m.q(6, 14, 22), SHELL, "shell"); m.lathe([(.38, .13), (.22, .03), (0, -.02)], m.q(6, 14, 22), PALE, "shell")
    bottles(m, (-24.6, .0, -3.45), 6)


# Olympus Base ------------------------------------------------------------------------------------------------------------
def rover(m):
    """The pressurised rover, its cab at the east end (+x): 7.5 m long on six wheels."""
    n = m.q(10, 18, 22)
    wheels = [(x, z) for x in (-2.55, .05, 2.65) for z in (-1, 1)]
    body = [(-3.55, 1.25), (3.05, 1.25), (3.62, 1.7), (3.72, 2.35), (3.35, 3.35), (2.75, 3.75), (-3.2, 3.8), (-3.65, 3.4), (-3.75, 1.7)]
    w = 1.55
    if m.far:
        m.prism(body, -w, w, SHELL, "shell")
        for x, z in wheels: m.cyl((x, .55, z * 1.35), (x, .55, z * 1.9), .85, n=n, col=DARK, mat="plain")
        m.quad((3.80, 2.4, 1.4), (3.80, 2.4, -1.4), (3.62, 3.3, -1.4), (3.62, 3.3, 1.4), (.10, .19, .28), "glow", (1, 0, 0)); return
    # The hull: a rounded section carried along, flat sides with shield panels.
    r = m.q(0, .32, .32); k = m.q(1, 3, 5)
    def section(x, lo, hi, w_):
        out = []
        for cx, cy, a0 in ((w_ - r, hi - r, 0), (-w_ + r, hi - r, 90), (-w_ + r, lo + r, 180), (w_ - r, lo + r, 270)):
            for t in steps(0, 90, k): a = math.radians(a0 + t); out.append(((x, cy + r * math.sin(a), cx + r * math.cos(a)), (0, math.sin(a), math.cos(a))))
        return out
    st = [(-3.75, 1.75, 3.35, 1.25), (-3.55, 1.45, 3.65, 1.48), (-3.1, 1.25, 3.8, w), (2.5, 1.25, 3.8, w), (3.1, 1.25, 3.6, 1.5), (3.62, 1.55, 2.5, 1.36)]
    S = [section(*s) for s in st]
    for a, b in zip(S, S[1:]):
        for i in range(len(a)):
            j = (i + 1) % len(a); m.face([a[i][0], a[j][0], b[j][0], b[i][0]], SHELL, "shell", [a[i][1], a[j][1], b[j][1], b[i][1]])
    m.fan([p[0] for p in S[0]], dim(SHELL, .92), "shell", (-1, 0, 0)); m.fan([p[0] for p in S[-1]], dim(SHELL, .92), "shell", (1, 0, 0))
    # The windscreen across the raked front (its lit glass), and the frame round it.
    A = lambda z, t: (3.10 + .52 * t + .06, 3.52 - .98 * t, z)
    m.quad(A(1.30, .92), A(-1.30, .92), A(-1.36, .08), A(1.36, .08), (.10, .19, .28), "glow", (1, .5, 0))
    for z in (-1.36, -.46, .46, 1.36): m.bar(add(A(z, .02), (.03, .02, 0)), add(A(z * .97, .98), (.03, .02, 0)), .09, .06, dim(PALE, .8), "metalwork", up=(1, .5, 0))
    for t in (.02, .98): m.bar(add(A(-1.4, t), (.03, .02, 0)), add(A(1.4, t), (.03, .02, 0)), .10, .07, dim(PALE, .8), "metalwork", up=(1, .5, 0))
    for s in (-1, 1):                                                                                 # side windows, panels, a stripe, a hatch's rails
        z = s * (w + .012)
        m.prism([(1.55, 2.55), (2.45, 2.55), (2.45, 3.2), (2.3, 3.32), (1.7, 3.32), (1.55, 3.2)], z - .02, z + .02, GLASS, "glass")
        m.quad((-3.0, 1.98, z), (2.5, 1.98, z), (2.5, 2.16, z), (-3.0, 2.16, z), ORANGE, "plain", (0, 0, s))
        for x0, x1 in ((-2.95, -1.75), (-1.65, -.45), (-.35, 1.35)): m.quad((x0, 2.28, z), (x1, 2.28, z), (x1, 3.38, z), (x0, 3.38, z), dim(SHELL, .92), "shell", (0, 0, s)); m.quad((x0, 1.45, z), (x1, 1.45, z), (x1, 1.9, z), (x0, 1.9, z), dim(SHELL, .88), "shell", (0, 0, s))
        m.tube([(-2.9, 3.86, s * 1.2), (2.4, 3.86, s * 1.2)], .035, 3 if m.trim else m.q(3, 6, 8), DARK, "metalwork"); [m.bar((x, 3.7, s * 1.2), (x, 3.86, s * 1.2), .05, col=DARK, mat="metalwork") for x in (-2.8, -.3, 2.3)]
        m.box((-3.4, 1.08, s * 1.2 - .12), (3.2, 1.28, s * 1.2 + .12), dim(DARK, 1.2), "metalwork", bevel=0 if m.trim else .02)
        m.cyl((3.55, 1.95, s * 1.0), (3.70, 1.95, s * 1.0), .15, n=m.q(5, 12, 18), col=DARK, mat="metalwork"); m.lathe([(0, 0), (.11, 0)], m.q(5, 12, 18), WARM, "glow", at=(3.706, 1.95, s * 1.0), axis=(1, 0, 0))
    with m.push((-3.76, 1.5, 0), yaw=90): door(m, 1.0, 1.7, "glow")
    for x, z in wheels:
        with m.push((x, .55, z * 1.55), yaw=0 if z > 0 else 180):
            wheel(m, .85, .56, n)
        m.bar((x, .7, z * .7), (x, .62, z * 1.3), .16, col=DARK, mat="metalwork"); m.bar((x, 1.15, z * 1.2), (x + .45, .62, z * 1.24), .12, .10, dim(STEEL, .8), "metalwork"); m.cyl((x - .15, 1.2, z * 1.05), (x, .72, z * 1.18), .06, n=6, col=ORANGE, mat="plain")
    # On the roof: radiators, a mast with its camera, a small dish, bottles behind.
    for x in (-2.6, -1.5): m.box((x, 3.88, -.95), (x + 1.0, 3.93, .95), PALE, "shell"); [m.box((x + .1, 3.93, z - .02), (x + .9, 3.95, z + .02), dim(PALE, .8), "metalwork", skip="yxXzZ" if m.trim else "y") for z in steps(-.8, .8, m.q(1, 5, 9))]
    m.cyl((.6, 3.78, .7), (.6, 4.9, .7), .045, n=m.q(4, 8, 10), col=STEEL, mat="metalwork"); m.box((.42, 4.88, .52), (.80, 5.08, .88), SHELL, "shell", bevel=.03); m.cyl((.80, 4.98, .62), (.84, 4.98, .62), .05, n=8, col=BLACK, mat="glass"); m.cyl((.80, 4.98, .78), (.84, 4.98, .78), .05, n=8, col=BLACK, mat="glass")
    with m.push((.6, 3.95, -.6), yaw=30, pitch=-25): dish(m, .42, .13, rim=.015, ribs=0, n=m.q(6, 16, 24))


def wheel(m, R, w, n):
    """A sprung metal-mesh wheel facing +z: a tread with cleats, a dished hub on spokes."""
    h = w / 2
    if m.trim:                                                                      # a tread, a dark well and spokes drawn flat
        m.lathe([(R * .82, -h), (R, -h * .8), (R, h * .8), (R * .80, h), (R * .77, h * .1), (0, h * .05)], 14, [(.20, .20, .21)] * 3 + [(.12, .12, .13)] * 2, "metalwork", axis=(0, 0, 1), crease=.9)
        for i in range(8):
            a = TAU * i / 8; e = (math.cos(a), math.sin(a), 0); m.bar(add(mul(e, R * .2), (0, 0, h * .55)), add(mul(e, R * .79), (0, 0, h * .15)), R * .13, .035, dim(STEEL, .85), "metalwork", up=(0, 0, 1), caps=False, sides=(2,))
        m.lathe([(R * .28, h * .2), (R * .24, h * .8), (0, h * .86)], 8, dim(STEEL, .9), "metalwork", axis=(0, 0, 1)); return
    m.lathe([(R * .80, -h), (R * .95, -h), (R, -h * .72), (R, h * .72), (R * .95, h), (R * .80, h)], n, (.20, .20, .21), "metalwork", axis=(0, 0, 1), crease=.9)
    m.lathe([(R * .80, h), (R * .77, h * .3), (R * .77, -h * .3), (R * .80, -h)], n, (.12, .12, .13), "metalwork", axis=(0, 0, 1), crease=.5)
    k = m.q(0, 12, 20)
    for i in range(k):
        a = TAU * i / k; e = (math.cos(a), math.sin(a), 0); m.bar(add(mul(e, R + .012), (0, 0, -h * .8)), add(mul(e, R + .012), (0, 0, h * .8)), R * .07, .03, (.27, .27, .28), "metalwork", up=e, caps=False)
    for i in range(8):
        a = TAU * i / 8; e = (math.cos(a), math.sin(a), 0); m.bar(add(mul(e, R * .2), (0, 0, h * .55)), add(mul(e, R * .79), (0, 0, h * .15)), R * .13, .035, dim(STEEL, .85), "metalwork", up=(0, 0, 1), caps=False)
    m.lathe([(R * .28, h * .2), (R * .26, h * .72), (R * .12, h * .86), (0, h * .86)], m.q(6, 14, 20), dim(STEEL, .9), "metalwork", axis=(0, 0, 1))
    if m.hi: m.bolts((0, 0, h * .74), (0, 0, 1), R * .19, 8, .022, .03, STEEL, "metalwork")


def solar_table(m, i):
    """One table of the solar farm on its post: 9 m by 6, tilted 30 degrees to face -z, up to +z."""
    A = 2.6; f = lambda x, t, h=0: (x, 1.2 + 3.0 * t + h * .866, -A + 2 * A * t - h * .5)            # t: 0 its low north edge, 1 its high south one
    up = (0, .866, -.5)
    cell = lerp((.055, .07, .15), (.075, .095, .20), rnd(i, 5))
    if m.far:
        m.face([f(-4.5, 0), f(4.5, 0), f(4.5, 1), f(-4.5, 1)], lerp(cell, DUST, .10), "glass", up, raw=True); m.quad(f(-4.5, 0, -.06), f(4.5, 0, -.06), f(4.5, 1, -.06), f(-4.5, 1, -.06), PALE, "metalwork", mul(up, -1)); m.bar((0, -2, 0), (0, 2.6, 0), .3, col=STEEL, mat="metalwork", up=(1, 0, 0)); return
    m.quad(f(-4.5, 0, -.12), f(4.5, 0, -.12), f(4.5, 1, -.12), f(-4.5, 1, -.12), dim(PALE, .8), "metalwork", up)
    m.quad(f(-4.5, 0, -.14), f(4.5, 0, -.14), f(4.5, 1, -.14), f(-4.5, 1, -.14), dim(PALE, .75), "metalwork", mul(up, -1))
    cols, rows = 6, 3; g = .035
    for a in range(cols):
        for b in range(rows):
            x0, x1 = -4.5 + 9 * a / cols + g, -4.5 + 9 * (a + 1) / cols - g; t0, t1 = b / rows + g / 6, (b + 1) / rows - g / 6
            d = clamp(.55 - .5 * t0) * .4
            s = 1
            for u in range(s): p, q = x0 + (x1 - x0) * u / s, x0 + (x1 - x0) * (u + 1) / s; m.face([f(p + (.012 if u else 0), t0), f(q, t0), f(q, t1), f(p + (.012 if u else 0), t1)], [lerp(cell, DUST, d * (.5 + .6 * rnd(a, b, i))), lerp(cell, DUST, d * (.5 + .6 * rnd(a, b, i, 2))), lerp(cell, DUST, .06), lerp(cell, DUST, .08)], "glass", up, raw=True)
            for k in range(1, 1 if m.trim else m.q(1, 2, 2)): t = t0 + (t1 - t0) * k / m.q(1, 2, 2); m.quad(f(x0, t - .002, .012), f(x1, t - .002, .012), f(x1, t + .002, .012), f(x0, t + .002, .012), (.35, .38, .44), "plain", up)
    if m.trim:                                                                      # each row's middle line in one strip
        for b in range(rows): t = (b + .5) / rows; m.quad(f(-4.46, t - .002, .012), f(4.46, t - .002, .012), f(4.46, t + .002, .012), f(-4.46, t + .002, .012), (.35, .38, .44), "plain", up)
    for t in (0, 1): m.bar(f(-4.54, t, -.06), f(4.54, t, -.06), .06, .17, PALE, "metalwork", up=up, caps=not m.trim, sides=(1, 2, 3) if m.trim else (0, 1, 2, 3))
    for x in (-4.52, 4.52): m.bar(f(x, 0, -.06), f(x, 1, -.06), .06, .17, PALE, "metalwork", up=up, caps=not m.trim, sides=(1, 2, 3) if m.trim else (0, 1, 2, 3))
    for t in (.25, .75) if m.trim else (): m.bar(f(-4.3, t, -.24), f(4.3, t, -.24), .10, .2, STEEL, "metalwork", up=up, caps=False, sides=(0, 1, 3))
    for t in () if m.trim else (.25, .75): m.ibeam(f(-4.3, t, -.24), f(4.3, t, -.24), .10, .2, .02, STEEL, "metalwork", up=up)
    for x in (-1.5, 1.5): m.bar(f(x, .12, -.32), f(x, .88, -.32), .1, .12, STEEL, "metalwork", up=up, caps=not m.trim, sides=(0, 1, 3) if m.trim else (0, 1, 2, 3))
    m.cyl((0, -2, 0), (0, 2.42, 0), .17, n=6 if m.trim else m.q(4, 8, 12), col=STEEL, mat="metalwork", caps=(False, False)); m.cyl((-1.7, 2.42, -.02), (1.7, 2.42, -.02), .13, n=5 if m.trim else m.q(4, 8, 12), col=dim(STEEL, .85), mat="metalwork")
    for x in (-1.5, 1.5): m.cyl((0, 1.0, 0), f(x, .5, -.36), .05, n=3 if m.trim else m.q(3, 5, 6), col=STEEL, mat="metalwork", caps=(False, False))
    m.box((-.42, -.1, -.42), (.42, .16, .42), CONCRETE, "concrete", bevel=.04 if m.hi else 0, skip="y"); m.box((.17, 1.0, -.16), (.42, 1.6, .16), SHELL, "shell", bevel=.02 if m.hi else 0)


def olympus(m):
    m.weather = mars(0, rise=1.6)
    # The main dome, on its foundation.
    pressure_dome(m, (0, 0, 0), 17.0, 14.6, 0, 1.2, 19.4, 32, 1, "glow", (.155, .235), deep=-8, hub=.13, lite=1 if m.hi else 0)
    if not m.far: apron_ring(m, 17.0, 19.4, 1.24)
    for a, b, r in (((15.4, 2.6, 4.45), (21.2, 2.55, 6.2), 2.0), ((-15.2, 2.6, 6.25), (-19.4, 2.55, 8.0), 2.0), ((2.35, 2.6, 15.5), (3.75, 2.55, 25.4), 2.0)):
        a = tuple(a); d = norm((b[0] - a[0], 0, b[2] - a[2])); tunnel(m, sub(a, mul(d, .8)), add(b, mul(d, .9)), r, lite=True)
        if not m.far:
            k = 1 + round(length(sub(b, a)) / 5)
            for i in range(k): p = lerp(a, b, (i + 1) / (k + 1)); s = cross(d, (0, 1, 0)); [m.bar((p[0] + s[0] * e, -1.2, p[2] + s[2] * e), (p[0] + s[0] * e * .7, 1.2, p[2] + s[2] * e * .7), .26, col=STEEL, mat="metalwork", up=d) for e in (-1.5, 1.5)]
    # The domes on their own ground, joined to it.
    for name, piv, r, h, br, band, seg, ends in (("stand-0", (31, 0, 9), 11.0, 9.46, 12.55, (.15, .235), 24, (0, 0)), ("stand-1", (-29, 0, 12), 11.5, 9.89, 13.1, (.15, .235), 24, (0, 0)), ("stand-2", (5, 0, 33), 8.5, 7.31, 9.65, (.15, .235), 20, (0, 0))):
        m.part(name, piv); pressure_dome(m, (0, 0, 0), r, h, 0, 1.2, br, seg, int(r * 7), "glow", band, deep=-8, hub=.16, lite=1)
        if not m.far: apron_ring(m, r, br, 1.24)
    # The main airlock.
    m.part("stand-3", (0, 0, -19))
    if m.far: m.box((-3.25, -3, -3.5), (3.25, 4.6, 3.5), SHELL, "shell", skip="y"); m.box((-1.2, 1.2, -3.6), (1.2, 3.8, -3.5), AMBER, "glow-1.1", skip="Z")
    else:
        o = lambda e, b: [(-3.25 + b - e, -3), (3.25 - b + e, -3), (3.25 + e, -2.9), (3.25 + e, 4.6 - b + e), (3.25 - b + e, 4.6 + e), (-3.25 + b - e, 4.6 + e), (-3.25 - e, 4.6 - b + e), (-3.25 - e, -2.9)]
        m.prism(o(0, .8), -3.4, 3.5, SHELL, "shell")
        for z in (-3.34, -1.2, 1.0): m.prism(o(.1, .8), z - .12, z + .12, dim(STEEL, .85), "metalwork")
        # Its doorway: the lit lobby behind two sliding leaves, ajar.
        for s in (-1, 1):
            m.box((s * 1.36 - .16, 1.0, -3.72), (s * 1.36 + .16, 4.0, -3.4), dim(STEEL, .75), "metalwork", bevel=.03)
            m.box((s * .92 - .34, 1.24, -3.66), (s * .92 + .34, 3.76, -3.61), PALE, "shell", bevel=.02); m.box((s * .92 - .16, 2.65, -3.70), (s * .92 + .16, 3.35, -3.655), GLASS, "glass", skip="Z")
            m.quad((s * .62, 1.24, -3.665), (s * .72, 1.24, -3.665), (s * .72, 3.76, -3.665), (s * .62, 3.76, -3.665), ORANGE, "plain", (0, 0, -1))
            m.box((s * 2.2 - .45, 1.6, -3.55), (s * 2.2 + .45, 3.2, -3.4), dim(PALE, .85), "shell", bevel=.03)
            m.rail([(s * 1.9, 1.2, -3.9), (s * 1.9, 1.2, -5.4), (s * 1.9, .1, -7.4)], 1.0, ORANGE, "plain", every=1.3, toe=False)
        m.box((-1.55, 3.96, -3.85), (1.55, 4.3, -3.4), dim(STEEL, .75), "metalwork", bevel=.04)
        m.box((-1.2, 1.2, -3.6), (1.2, 3.8, -3.5), AMBER, "glow-1.1", skip="Z")
        m.box((-2.0, -2.0, -5.5), (2.0, 1.2, -3.4), dim(CONCRETE, .95), "concrete", bevel=.05, skip="y")
        m.face([(-2.0, 1.2, -5.5), (2.0, 1.2, -5.5), (2.0, -1.4, -7.6 - 1.2), (-2.0, -1.4, -7.6 - 1.2)], CONCRETE, "concrete")
        for s in (-1, 1): m.face([(s * 2, 1.2, -5.5), (s * 2, -1.4, -8.8), (s * 2, -1.4, -5.5)], dim(CONCRETE, .9), "concrete", (s, 0, 0))
        cabinet(m, (-1.6, 4.6, -1.0), (1.6, 5.3, 1.6), PALE, fan=True)
    m.halo((0, 5.4, -3.6), 3.0, (.906, .624, .224), "halo")
    # The mast and its dish.
    m.part("stand-4", (-52, 0, -14)); at = legs_at(2.35, .26, -3, 46)
    if m.far: lattice(m, at, [-3, 12, 27, 46], .2, .08, STEEL, "metalwork", x=False)
    else:
        lattice(m, at, [-3, 3.5, 9, 14, 19, 24, 29, 33.5, 38, 42, 46], .16, .055, STEEL, "metalwork")
        for sx in (-1, 1):
            for sz in (-1, 1): p = at(sx, sz, 0); m.box((p[0] - .55, -3, p[2] - .55), (p[0] + .55, .35, p[2] + .55), CONCRETE, "concrete", bevel=0 if m.trim else .06, skip="y")
        m.ladder((0, .2, 2.32), (0, 44, .42), (0, 0, 1), dim(STEEL, .9), "metalwork", hoops=False, rung=m.q(1, .5, .35))
        m.tube([(-.55, .1, 2.18), (-.18, 44, .26)], .07, m.q(4, 5, 8), BLACK, "plain"); cabinet(m, (2.6, -.2, -1.0), (4.0, 1.9, .2), SHELL); cabinet(m, (2.6, -.2, .4), (4.0, 1.5, 1.5), dim(SHELL, .92), fan=True)
        for y, h in ((34.5, 1.1), (40, .8)):
            for k in range(3): a = TAU * k / 3 + .4; p = (h * math.cos(a), y, h * math.sin(a)); m.push(p, yaw=-math.degrees(a) - 90); m.box((-.15, -.9, -.08), (.15, .9, .08), SHELL, "shell", bevel=0 if m.trim else .04); m.bar((0, 0, .08), (0, 0, .55), .06, col=STEEL, mat="metalwork"); m.stack.pop()
        r = 1.75; m.box((-r, 21.0, -r), (r, 21.12, r), dim(STEEL, .8), "metalwork", bevel=0 if m.trim else .02); m.rail([(-r, 21.12, -r), (-r, 21.12, r), (r, 21.12, r), (r, 21.12, -r)], 1.1, STEEL, "metalwork", every=1.2, closed=True)
    with m.push((0, 26.35, -2.0), pitch=-56.5): dish(m, 6.6, 1.9, rim=.07, ribs=m.q(16, 14, 16), n=m.q(14, 32, 36))
    m.cyl((0, 25.7, -.2), (0, 26.0, -1.6), .5, .42, n=m.q(6, 14, 20), col=dim(STEEL, .8), mat="metalwork")
    if not m.far:
        m.box((-.9, 25.0, -1.0), (.9, 26.4, .95), dim(STEEL, .85), "metalwork", bevel=.08)
        for s in (-1, 1): m.cyl((s * .8, 22.2, -.7), (s * 1.5, 23.4, -2.3), .07, n=6, col=STEEL, mat="metalwork")
    n = m.q(4, 10, 16); m.lathe([(.30, 0), (.31, .4), (.2, .55), (0, .6)], n, (1, .19, .19), "glow-1.5", at=(0, 46, 0)); m.lathe([(.36, -.08), (.36, .02), (.30, .02)], n, DARK, "metalwork", at=(0, 46, 0)) if not m.far else None
    m.halo((0, 46.5, 0), 3.5, (1, .125, .188), "halo-1.5")
    # The solar farm.
    for i in range(15):
        m.part("stand-%d" % (5 + i), (52 + 10.5 * (i % 5), 0, -14 + 11 * (i // 5))); solar_table(m, i)
    # Three tanks standing in cradles.
    for i, x in enumerate((-24, -16.5, -9)):
        m.part("stand-%d" % (20 + i), (x, 0, 36)); tint = (BLUE, ORANGE, SHELL)[i]
        n = 16 if m.trim else m.q(10, 20, 24); r = 2.35
        if m.far: m.lathe([(r, -2), (r, 5.3), (1.5, 6.2), (0, 6.5)], n, SHELL, "shell", crease=.6); continue
        m.lathe([(2.6, -2), (2.6, .35), (2.5, .42)], n, dim(CONCRETE, .95), "concrete", caps=(False, True))
        m.lathe([(1.2, .75), (1.9, .9), (r, 1.4), (r, 5.2), (2.05, 5.75), (1.35, 6.15), (.5, 6.34), (0, 6.36)], n, dim(SHELL, 1.0), "shell", crease=.6, caps=(True, False))
        for y in ((1.45, 2.7, 3.95, 5.2) if m.hi else (1.45, 5.2)): m.lathe([(r + .02, -.05), (r + .02, .05)] if m.trim else [(r, -.05), (r + .03, 0), (r, .05)], n, dim(SHELL, .82), "shell", at=(0, y, 0), crease=.99)
        m.lathe([(r + .01, 4.2), (r + .01, 4.95)], n, tint, "shell")
        for k in range(6): a = TAU * k / 6 + .26; e = (math.cos(a), 0, math.sin(a)); m.bar(add(mul(e, 2.42), (0, .4, 0)), add(mul(e, r + .06), (0, 2.2, 0)), .24, .14, STEEL, "metalwork", up=e); m.trim or m.box((e[0] * 2.42 - .2, .4, e[2] * 2.42 - .2), (e[0] * 2.42 + .2, .47, e[2] * 2.42 + .2), dim(STEEL, .8), "metalwork", skip="y")
        m.ladder((r + .22, .42, 0), (r + .22, 6.1, 0), (1, 0, 0), STEEL, "metalwork", w=.42, hoops=False)
        m.lathe([(.32, 0), (.32, .1), (.36, .1), (.36, .16), (0, .16)], m.q(6, 14, 20), STEEL, "metalwork", at=(0, 6.34, 0)); m.cyl((.9, 6.1, .5), (.9, 6.45, .5), .08, n=6, col=STEEL, mat="metalwork")
        pipe(m, [(-.5, .8, -1.0), (-.5, .62, -2.1), (-.5, .62, -2.72)], .13, tint if i < 2 else STEEL, flange=False); valve(m, (-.5, .72, -2.45), .16)
    m.part("stand-23", (22, 0, -24)); rover(m)




def apron_ring(m, r, br, y):
    """The deck between a dome and its foundation's edge: plates, a rail round it."""
    n = 32 if br > 15 else 24
    m.patch(lambda u, v, h: ((v * math.cos(TAU * u), y - .04 + h, v * math.sin(TAU * u)), (0, 1, 0)), steps(0, 1, n), [r - .2, br + .02], lambda i, j: dim(STEEL, .82 + .1 * rnd(i, int(br))), "metalwork", gap=(.05 / br / TAU, .04), lift=.05)


# The Sunwheel ----------------------------------------------------------------------------------------------------------
def sunwheel(m):
    """Jezero's Sunwheel: a collector shaped as a setting sun, a disc of slats that thin towards its foot, held in a lit hoop on two
    raked legs and a pair of back stays, with a round lookout under it; its slats give a steady light of their own, so it reads against the sun. 29 m to the top; its foot 9 m across each way."""
    m.weather = mars(0, tops=.30)
    R, Y, n = 11.2, 17.2, m.q(28, 64, 96)
    hot, rose, dusk = (.98, .72, .30), (.90, .36, .30), (.50, .20, .44)
    # The sun: a band's height and the gap over it, from the top; its colour by its height.
    y, bands = R - .25, [(7.2, .5), (3.0, .75), (2.5, .95), (1.95, 1.1), (1.4, 1.2), (.9, 1.2)]
    for h, gap in bands:
        lo, cut = y - h, m.q(1, 3, 4) * (2 if h > 5 else 1)
        for k in range(cut):
            a, b = y - h * k / cut, y - h * (k + 1) / cut
            half = lambda v: math.sqrt(max(R * R - v * v, .2)) - .55
            steps_ = m.q(3, 5, 8) if a > 6 else 2
            vs = [b + (a - b) * i / steps_ for i in range(steps_ + 1)]
            poly = [(half(v), Y + v) for v in vs] + [(-half(v), Y + v) for v in reversed(vs)]
            t = clamp((a + R) / (2 * R)); c = lerp(rose, hot, (t - .45) / .5) if t > .45 else lerp(dusk, rose, t / .45)
            m.prism(poly, -.16, .16, c, "glow-0.8")
        if not m.far:                                                       # the spar behind each slat
            w = math.sqrt(max(R * R - ((y + lo) / 2) ** 2, .2))
            m.bar((-w, Y + (y + lo) / 2, .34), (w, Y + (y + lo) / 2, .34), .22, .30, dim(STEEL, .8), "metalwork")
        y = lo - gap
    m.ring((0, Y, 0), (0, 0, 1), R + .15, .42, n, m.q(4, 8, 12), SHELL, "shell")
    for z in (-.44, .44): m.ring((0, Y, z), (0, 0, 1), R + .15, .10, n, m.q(3, 5, 6), WARM, "glow-1.2")
    # The legs, raked out to their feet, and the stay behind.
    for s in (-1, 1):
        a = -.62 if s > 0 else math.pi + .62; top = ((R + .3) * math.cos(a), Y + (R + .3) * math.sin(a), 0)
        foot = (s * 13.0, -5.0, -1.5)
        m.cyl(foot, top, .95, .55, m.q(6, 12, 18), SHELL, "shell")
        m.cyl((s * 12.55, -2, -1.2), (s * 12.45, .7, -1.15), 1.9, 1.5, m.q(6, 14, 20), CONCRETE, "concrete")
        p = lambda k: add(foot, mul(sub(top, foot), k))
        if not m.far:
            m.cyl(p(.72), p(.76), .80, .78, 14, ORANGE, "shell"); m.cyl(p(.79), p(.81), .75, .74, 14, ORANGE, "shell")
        m.cyl((s * 5.2, Y + R * .885, .3), (s * 2.6, -4.0, 13.0), .34, .42, m.q(4, 8, 12), STEEL, "metalwork")
    m.cyl((0, -3, 12.8), (0, .5, 12.6), 3.4, 3.0, m.q(6, 14, 20), CONCRETE, "concrete")
    # The lookout: a saucer on a drum, a lit ring of glass round it.
    k = m.q(12, 28, 40)
    m.lathe([(3.4, -4), (3.2, .9), (5.6, 1.9), (5.9, 2.3), (5.75, 2.5)], k, [CONCRETE, SHELL, SHELL, ORANGE], ["concrete", "shell", "shell", "shell"])
    m.lathe([(5.5, 2.5), (5.0, 3.55)], k, dim(WARM, .8), "glow-0.6")
    m.lathe([(5.45, 3.5), (5.5, 3.75), (3.0, 4.6), (1.0, 4.9), (0, 4.95)], k, [ORANGE, SHELL, SHELL, STEEL], "shell")
    if not m.far:
        for i in range(k // 2):
            q = TAU * i / (k // 2); c, s = math.cos(q), math.sin(q)
            m.bar((5.56 * c, 2.48, 5.56 * s), (5.06 * c, 3.58, 5.06 * s), .12, col=DARK, mat="metalwork", up=(c, .4, s))
        with m.push((0, 0, -3.32)): door(m, 1.3, 2.0, "glow-2")
