"""Fuego Array, Pulse Tower and Harbour City's three blocks for mars-neon.py. The lamps, glows and tints are the ones the landmark
book and the tests know; a block's walls are its `paint`, its panes the world's drawn windows (`windows`)."""
import math
from mars_neon_kit import *
from mars_neon_base import dish, door, cabinet, pipe, lamp

STEEL, WHITE, DARK, CONCRETE = (.55, .58, .61), (.86, .855, .84), (.14, .15, .165), (.62, .60, .565)
RED = (1.0, .19, .19)


# Fuego Array ---------------------------------------------------------------------------------------------------------------
def box_girder(m, a, b, w0, w1, col, mat, up=(1, 0, 0), panels=None):
    """A tapering welded girder with stiffening frames round it."""
    d = norm(sub(b, a)); L = length(sub(b, a)); s, u = frame(d, up)
    P = lambda t, x, y: add(lerp(a, b, t), add(mul(s, x * (w0 + (w1 - w0) * t) / 2), mul(u, y * (w0 + (w1 - w0) * t) / 2)))
    C = [(-1, -1), (1, -1), (1, 1), (-1, 1)]; k = panels or m.q(1, max(2, round(L / 5)), max(2, round(L / 5)))
    for i in range(k):
        for q in range(4):
            c0, c1 = C[q], C[(q + 1) % 4]; n = norm(add(mul(s, c0[0] + c1[0]), mul(u, c0[1] + c1[1])))
            m.face([P(i / k, *c0), P(i / k, *c1), P((i + 1) / k, *c1), P((i + 1) / k, *c0)], dim(col, .94 + .1 * rnd(i, q, int(L * 7))), mat, n)
        if not m.far and i:
            c = lerp(a, b, i / k); w = w0 + (w1 - w0) * i / k + .09; m.bar(sub(c, mul(d, .05)), add(c, mul(d, .05)), w, w, dim(col, .85), mat, up=up)


def telescope(m, R, axle, legs_x, foot, leg_z, tilt, depth, focus, big, seed=0):
    """A dish of radius R on two A-frames about an elevation axle: the frame's origin is on the ground at its middle."""
    ay = axle; n = m.q(18, 40, 72) if big else m.q(10, 26, 44); w = 1.5 if big else .5; k = R / 24
    for s in (-1, 1):
        for z in (-1, 1): box_girder(m, (s * legs_x, foot, z * leg_z), (s * legs_x, ay, 0), w * 1.1, w * .8, STEEL, "plating")
        m.bar((s * legs_x, (foot + ay) / 2 - k * 1.2, -leg_z * .5), (s * legs_x, (foot + ay) / 2 - k * 1.2, leg_z * .5), w * .7, col=STEEL, mat="plating", up=(1, 0, 0), caps=False)
        q = 1.2 * (k if not big else 1) * (1 if big else 1.25)
        if m.far: m.box((s * legs_x - q, ay - q, -q), (s * legs_x + q, ay + q, q), DARK, "metalwork"); continue
        # The bearing housing: a cast block, its cap bolted on, the drive on its outside.
        m.box((s * legs_x - q * .95, ay - q, -q * 1.1), (s * legs_x + q * .95, ay + q * .75, q * 1.1), dim(STEEL, .8), "metalwork", bevel=q * .16)
        m.cyl((s * (legs_x + q * .9), ay, 0), (s * (legs_x + q * 1.12), ay, 0), q * .74, n=m.q(6, 20, 32), col=dim(STEEL, .92), mat="metalwork", bevel=q * .06)
        if m.hi: m.bolts((s * (legs_x + q * 1.12), ay, 0), (s, 0, 0), q * .58, 12, q * .06, q * .05, DARK, "metalwork")
        if big:
            for z in (-1, 1): m.bar((s * legs_x, 8.4, z * leg_z * .74), (s * legs_x, 14.0, z * leg_z * .54 * -1 * .0 + 0), .34, col=dim(STEEL, .92), mat="plating", up=(1, 0, 0), caps=False)
    m.cyl((-legs_x, ay, 0), (legs_x, ay, 0), w * .52, n=m.q(5, 16, 24), col=dim(STEEL, .95), mat="metalwork", caps=(False, False))
    if big and not m.far:
        # A platform and rail outside each bearing, and the stairs up the east frame.
        for s in (-1, 1):
            x0, x1 = s * (legs_x + 1.35), s * (legs_x + 2.6); m.box((min(x0, x1), ay - 1.5, -1.9), (max(x0, x1), ay - 1.38, 1.9), dim(STEEL, .75), "metalwork"); m.rail([(x0, ay - 1.38, -1.9), (x1, ay - 1.38, -1.9), (x1, ay - 1.38, 1.9), (x0, ay - 1.38, 1.9)], 1.1, STEEL, "metalwork", every=1.3)
            for z in (-1.5, 1.5): m.bar((s * (legs_x + .5), ay - 3.6, z * .7), (x1, ay - 1.5, z), .14, col=STEEL, mat="metalwork")
        m.ladder((legs_x + 1.95, foot + .1, 2.4), (legs_x + 1.95, ay - .3, 2.05), (0, 0, 1), dim(STEEL, .95), "metalwork", w=.55, hoops=True)
        for y in steps(foot + 4, ay - 4, m.q(1, 4, 6)): m.bar((legs_x + .4, y, (ay - y) / (ay - foot) * leg_z * .9), (legs_x + 1.95, y, 2.2), .1, col=STEEL, mat="metalwork", up=(1, 0, 0), caps=False)
    ax = (0, math.cos(math.radians(tilt)), math.sin(math.radians(tilt)))
    v = add((0, ay, 0), mul(ax, 3.9 * k * (1 if big else 1.0)))
    # The tipping frame: a hub drum on the axle, arms out to the counterweights, the elevation wheel's toothed arc.
    if not m.far:
        with m.push((0, ay, 0), pitch=tilt):
            m.lathe([(R * .20, 2.6 * k), (R * .17, .4 * k), (R * .11, -1.6 * k), (0, -1.6 * k)][::-1], m.q(6, 18, 28), dim(STEEL, .9), "metalwork")
            for s in (-1, 1):
                for a, b in (((s * legs_x * .72, 0, 0), (s * R * .62, 3.9 * k + depth * .38 - .5 * k, 0)), ((s * legs_x * .72, 0, 0), (s * R * .34, 3.9 * k + depth * .11 - .9 * k, R * .3)), ((s * legs_x * .72, 0, 0), (s * R * .34, 3.9 * k + depth * .11 - .9 * k, -R * .3))): m.cyl(a, b, .26 * k + .03, n=m.q(3, 8, 12), col=STEEL, mat="metalwork", caps=(False, False))
                m.box((s * R * .13 - .8 * k, -6.4 * k, -1.5 * k), (s * R * .13 + .8 * k, -3.2 * k, 1.5 * k), dim(STEEL, .62), "metalwork", bevel=.12 * k); m.bar((s * R * .13, 0, 0), (s * R * .13, -3.4 * k, 0), .8 * k, col=STEEL, mat="metalwork", up=(0, 0, 1), caps=False)
        ang = [math.radians(t) for t in steps(200, 340, m.q(4, 14, 28))]; r = 7.2 * k
        with m.push((0, ay, 0), pitch=tilt + 46):
            for a, b in zip(ang, ang[1:]): m.bar((0, r * math.sin(a), r * math.cos(a)), (0, r * math.sin(b), r * math.cos(b)), .7 * k, .5 * k, dim(STEEL, .7), "metalwork", up=(0, math.sin(a), math.cos(a)), caps=False)
            for a in (ang[0], ang[len(ang) // 2], ang[-1]): m.bar((0, 0, 0), (0, r * math.sin(a), r * math.cos(a)), .45 * k, col=STEEL, mat="metalwork", up=(1, 0, 0), caps=False)
    with m.push(v, pitch=tilt):
        dish(m, R, depth, rim=.16 * k + .02, ribs=m.q(8, 20, 28) if big else m.q(6, 12, 16), n=n, feed=False, col=WHITE)
        # The receiver's cone in the middle, four struts, the mirror at the focus with its cabin behind.
        nn = m.q(6, 18, 28); F = focus
        m.lathe([(R * .10, 0), (R * .085, F * .20), (R * .05, F * .27), (R * .05, F * .34), (0, F * .34)], nn, [dim(WHITE, .95), dim(WHITE, .9), STEEL, DARK], "metalwork")
        for q in range(4):
            a = TAU * (q + .5) / 4; e = (math.cos(a), 0, math.sin(a)); A, B = add(mul(e, R * .60), (0, depth * .36, 0)), add(mul(e, R * .075), (0, F * .98, 0))
            if m.far: m.cyl(A, B, .22 * k + .02, n=3, col=STEEL, mat="metalwork", caps=(False, False)); continue
            t = norm(cross(e, (0, 1, 0))); w = .55 * k; C = [mul(t, w), mul(t, -w), mul(e, -w * 1.3)]
            for c in C: m.cyl(add(A, c), add(B, mul(c, .4)), .10 * k + .015, n=m.q(3, 5, 8), col=STEEL, mat="metalwork", caps=(False, False))
            kk = m.q(1, 9 if big else 4, 14 if big else 8)
            for i in range(kk):
                T = lambda t_: (lerp(A, B, t_), 1 - .6 * t_); (p, f0), (r_, f1) = T(i / kk), T((i + 1) / kk)
                for c0, c1 in ((0, 1), (1, 2), (2, 0)): m.cyl(add(p, mul(C[c0], f0)), add(r_, mul(C[c1], f1)), .05 * k + .008, n=3, col=dim(STEEL, .92), mat="metalwork", caps=(False, False))
            m.lathe([(.6 * k, -.1 * k), (.6 * k, .12 * k)], m.q(4, 10, 14), STEEL, "metalwork", at=A, axis=(0, 1, 0), caps=(False, True))
        m.lathe([(0, F * .955), (R * .055, F * .965), (R * .10, F * .985), (R * .10, F * 1.0), (R * .075, F * 1.03), (R * .07, F * 1.09), (R * .045, F * 1.12), (0, F * 1.12)], nn, [WHITE, WHITE, STEEL, STEEL, dim(WHITE, .95), dim(WHITE, .95), dim(WHITE, .95)], "metalwork")


def fuego(m):
    m.weather = town(0, (.58, .34, .20), .42, 2.5)
    EARTH = (.70, .45, .29)
    # The desert banked round it.
    n = m.q(18, 36, 60); rs = [(34, -14), (27.5, -7.0), (21.5, -.45), (19.2, .12), (16.9, .2)]
    for i in range(n):
        for (r0, y0), (r1, y1) in zip(rs, rs[1:]):
            q = [(r0, y0, i), (r0, y0, i + 1), (r1, y1, i + 1), (r1, y1, i)]; ps = [(r * math.cos(TAU * j / n), y, r * math.sin(TAU * j / n)) for r, y, j in q]
            m.face(ps, [dim(EARTH, .82 + .3 * noise(p, 4)) for p in ps], "ground", [norm((p[0] * .3 * (y0 != y1) / 30, .7, p[2] * .3 * (y0 != y1) / 30)) for p in ps])
    # Its ring foundation: a kerb, the track the frames turn on, wheels under each leg.
    nn = m.q(18, 48, 72)
    m.lathe([(17, 0), (17, 1.35), (16.8, 1.6), (14.7, 1.6), (14.7, 1.35), (12.0, 1.35), (12.0, 1.6), (0, 1.6)], nn, [CONCRETE, dim(CONCRETE, 1.05), dim(CONCRETE, 1.05), dim(CONCRETE, .8), dim(CONCRETE, .8), dim(CONCRETE, .8), dim(CONCRETE, .98)], "concrete") if not m.far else m.lathe([(17, 0), (17, 1.6), (0, 1.6)], nn, CONCRETE, "concrete")
    TR = math.hypot(13.44, 8.6)
    if not m.far:
        for r in (TR - .28, TR + .28): m.lathe([(r - .07, 1.6), (r - .05, 1.78), (r + .05, 1.78), (r + .07, 1.6)], nn, (.42, .40, .39), "metalwork", crease=.99)
        for i in range(m.q(1, 48, 96)): a = TAU * i / m.q(1, 48, 96); m.bar((math.cos(a) * (TR - .6), 1.62, math.sin(a) * (TR - .6)), (math.cos(a) * (TR + .6), 1.62, math.sin(a) * (TR + .6)), .28, .05, dim(CONCRETE, .7), "concrete", caps=False)
        for sx in (-1, 1):
            for sz in (-1, 1):
                a = math.atan2(sz * 8.6, sx * 13.44); e = (math.cos(a), 0, math.sin(a)); t = (-e[2], 0, e[0]); c = mul(e, TR)
                with m.push((c[0], 0, c[2]), yaw=-math.degrees(a)):
                    m.box((-.75, 2.35, -1.7), (.75, 3.3, 1.7), dim(STEEL, .85), "plating", bevel=.1)
                    for z in (-1.0, 1.0): m.cyl((-.42, 2.33, z), (.42, 2.33, z), .56, n=m.q(6, 20, 32), col=(.34, .33, .33), mat="metalwork", bevel=.05); m.cyl((.42, 2.33, z), (.62, 2.33, z), .2, n=m.q(4, 10, 16), col=DARK, mat="metalwork")
                    m.box((.75, 2.5, -.5), (1.35, 3.2, .5), (.72, .58, .20), "metalwork", bevel=.05)
        for sx in (-1, 1): box_girder(m, (sx * 13.44, 2.9, -8.6), (sx * 13.44, 2.9, 8.6), 1.0, 1.0, STEEL, "plating")
        for z in (-8.6, 8.6): box_girder(m, (-13.44, 2.9, z), (13.44, 2.9, z), .9, .9, STEEL, "plating")
        for a, b in (((-13.4, 2.9, -8.6), (0, 2.9, 8.6)), ((13.4, 2.9, -8.6), (0, 2.9, 8.6))): m.cyl(a, b, .22, n=m.q(3, 8, 12), col=STEEL, mat="metalwork", caps=(False, False))
    # The pedestal's round plant room under the dish.
    k = m.q(12, 36, 54)
    if m.far: m.lathe([(6, 1.6), (6, 6.0), (5.2, 6.6), (0, 6.6)], k, WHITE, "shell")
    else:
        m.lathe([(6.0, 1.6), (6.0, 2.1), (5.86, 2.15), (5.86, 5.75), (6.05, 5.8), (6.05, 6.15), (5.4, 6.35), (0, 6.6)], k, [CONCRETE, CONCRETE, dim(WHITE, .5), STEEL, STEEL, dim(WHITE, .9), dim(WHITE, .9)], ["concrete", "concrete", "shell", "metalwork", "metalwork", "metalwork", "metalwork"])
        m.patch(lambda u, v, h: (((5.86 + h) * math.cos(TAU * u), v, (5.86 + h) * math.sin(TAU * u)), (math.cos(TAU * u), 0, math.sin(TAU * u))), steps(0, 1, 18), [2.15, 3.9, 5.75], lambda i, j: dim(WHITE, .93 + .1 * rnd(i, j)), "shell", gap=(.0016, .06), lift=.05, sub_=(k // 18, 1), sides=m.hi)
        with m.push((0, 1.62, -5.98)): m.box((-1.0, 0, -.12), (1.0, 2.75, .4), dim(STEEL, .85), "metalwork", bevel=.05, skip="yZ"); m.box((-.75, 0, -.2), (-.02, 2.45, -.12), dim(STEEL, .6), "metalwork", bevel=.02, skip="y"); m.box((.02, 0, -.2), (.75, 2.45, -.12), dim(STEEL, .6), "metalwork", bevel=.02, skip="y"); [m.bar((s * .12, .9, -.24), (s * .12, 1.3, -.24), .04, col=WHITE, mat="plain") for s in (-1, 1)]
        for a in (30, 75, 130, 200, 250, 330): q = math.radians(a); e = (math.cos(q), 0, math.sin(q)); m.push((e[0] * 5.92, 4.8, e[2] * 5.92), yaw=90 - a); m.box((-.8, -.45, 0), (.8, .45, .09), DARK, "plain", skip="z"); [m.bar((-.76, y, .11), (.76, y, .11), .05, .1, STEEL, "metalwork", up=(0, 1, .6), caps=False) for y in steps(-.36, .36, m.q(1, 4, 7))]; m.stack.pop()
        m.stairs((8.6, 1.6 - 1.45, -16.6), (8.6, 1.65, -14.2), 1.4, STEEL, "metalwork") if False else None
        m.tube([(0, 6.5, 0), (0, 26, 0)], .5, m.q(4, 12, 18), DARK, "metalwork", caps=False)                       # the cable wrap up to the hub
        for y in steps(8, 24, m.q(1, 6, 10)): m.ring((0, y, 0), (0, 1, 0), .52, .08, m.q(5, 12, 18), 4, STEEL, "metalwork")
    telescope(m, 24.0, 28.6, 13.44, 3.2 if not m.far else 1.4, 8.6, -46.2, 5.5, 13.4, True)
    # The two smaller dishes on their own bases.
    for cx, cz in ((30, 14), (-31, 10)):
        k = m.q(12, 32, 48); m.lathe([(6, -16), (6, .95), (5.85, 1.2), (0, 1.2)], k, [CONCRETE, dim(CONCRETE, 1.05), dim(CONCRETE, 1.02)], "concrete", at=(cx, 0, cz))
        with m.push((cx, 0, cz)):
            telescope(m, 7.5, 10.2, 4.2, 1.2, 2.9, -46.2, 1.72, 4.3, False)
            if m.far: continue
            for sx in (-1, 1):
                for sz in (-1, 1): m.box((sx * 4.2 - .55, 1.2, sz * 2.9 - .55), (sx * 4.2 + .55, 1.36, sz * 2.9 + .55), dim(STEEL, .8), "metalwork", bevel=.03, skip="y"); m.bolts((sx * 4.2, 1.36, sz * 2.9), (0, 1, 0), .6, 4, .05, .1, STEEL, "metalwork") if m.hi else None
                box_girder(m, (sx * 4.2, 2.1, -2.7), (sx * 4.2, 2.1, 2.7), .35, .35, STEEL, "plating", panels=1)
            m.bar((-4.2, 2.1, 2.7), (4.2, 2.1, 2.7), .32, col=STEEL, mat="plating"); m.tube([(0, 1.2, 0), (0, 9.6, 0)], .2, m.q(4, 10, 14), DARK, "metalwork", caps=False)
            cabinet(m, (-1.5, 1.2, 1.2), (1.5, 3.2, 2.2), WHITE, face="Z", fan=True); m.rail([(5.4 * math.cos(a), 1.2, 5.4 * math.sin(a)) for a in steps(math.radians(-240), math.radians(60), m.q(6, 14, 24))], 1.05, STEEL, "metalwork", every=2.2, toe=False)
    # The control building: a strip of windows looking at the dishes.
    m.box((1.0, -8, 20.0), (15, .35, 28), CONCRETE, "concrete", skip="y")
    if m.far: m.box((1, .3, 20), (15, 4.2, 28), WHITE, "shell", skip="y")
    else:
        for yaw, at, w in ((180, (8, .35, 20.12), 13.8), (0, (8, .35, 27.88), 13.8), (90, (14.9, .35, 24), 7.7), (-90, (1.1, .35, 24), 7.7)):
            with m.push(at, yaw=yaw):
                k = round(w / 1.53); m.patch(on_plane((-w / 2, 0, 0), (1, 0, 0), (0, 1, 0)), steps(0, w, k), [0, 1.85, 3.05, 3.6] if yaw == 180 else [0, 1.8, 3.6], lambda i, j: dim(WHITE, .92 + .09 * rnd(i, j, yaw + 200)), lambda i, j: None if yaw == 180 and j == 1 and 0 < i < k - 1 else "shell", gap=(.05, .05), lift=.05, seam=(dim(WHITE, .45), "shell"), sides=m.hi)
        m.box((.8, 3.95, 19.7), (15.2, 4.2, 28.2), dim(WHITE, .85), "metalwork", bevel=.06)
        for y in (2.1, 3.42): m.box((2.4, y, 19.72), (13.6, y + .1, 20.1), dim(STEEL, .7), "metalwork", skip="Z")
        for x in steps(3.45, 12.55, 6): m.box((x - .06, 2.15, 19.76), (x + .06, 3.45, 20.05), dim(STEEL, .7), "metalwork", skip="yYZ")
        with m.push((2.2 + .2, .35, 28.0), yaw=180): m.box((-.62, 0, -.1), (.62, 2.4, .1), dim(STEEL, .7), "metalwork", bevel=.03, skip="y"); m.box((-.5, .02, -.15), (.5, 2.28, -.1), (.22, .32, .42), "shell", skip="Z")
        cabinet(m, (3, 4.2, 23), (6.4, 5.5, 26), dim(WHITE, .9), fan=True); cabinet(m, (9.5, 4.2, 23.6), (11.4, 5.2, 25.4), dim(WHITE, .88), fan=True)
        m.cyl((13.8, 4.2, 26.8), (13.8, 9.0, 26.8), .06, .03, n=m.q(3, 6, 10), col=STEEL, mat="metalwork")
        with m.push((1.95, 4.2, 21.6), yaw=20, pitch=-40): dish(m, .8, .22, rim=.02, ribs=0, n=m.q(6, 18, 28))
        m.box((4, .0, 18.0), (12, .32, 20.0), CONCRETE, "concrete", bevel=.04, skip="y")
    m.box((3.5, 2.2, 19.9), (12.5, 3.4, 20.0), (.11, .204, .30), "glow", skip="Z")
    # The lamp on its lightning mast, up from the mirror's cabin.
    if not m.far: m.cyl((0, 43.4, -14.2), (0, 47.5, -13.0), .10, n=m.q(3, 6, 10), col=STEEL, mat="metalwork"); m.cyl((0, 46.0, -13.0), (0, 52.0, -13.0), .09, .05, n=m.q(3, 6, 10), col=STEEL, mat="metalwork"); m.bar((0, 46.2, -13.0), (0, 43.6, -12.6), .08, col=STEEL, mat="metalwork", up=(1, 0, 0))
    m.lathe([(.28, 0), (.3, .38), (.18, .54), (0, .6)], m.q(4, 10, 16), RED, "glow-1.4", at=(0, 52, -13))
    m.halo((0, 52.4, -13), 3.0, (1, .125, .188), "halo-1.4")


# Pulse Tower ----------------------------------------------------------------------------------------------------------------
CYAN, PINK, VIOLET = (.125, .878, 1.0), (1.0, .184, .627), (.541, .361, 1.0)
INK, INK2 = (.135, .147, .20), (.098, .107, .145)


def pulse(m):
    m.weather = lambda p, n, c, mat: dim(c, (.93 + .14 * noise(p, 5)) * (1 if n[1] > -.25 else 1 + .3 * n[1]))
    hexa = lambda r, y, k: (r * math.cos(TAU * k / 6), y, r * math.sin(TAU * k / 6))
    def rad(y): return 10.2 - 4.33 * (y - 6) / 89 if y < 95 else 5.87 - 1.77 * (y - 95) / 55
    def face_pt(k, y, t, o, r=None):
        """On the shaft's face k at height y, t from -1 to 1 across it, `o` metres out."""
        r = rad(y) if r is None else r; a, b = hexa(r, y, k), hexa(r, y, k + 1); p = lerp(a, b, (t + 1) / 2); q = TAU * (k + .5) / 6; return add(p, (o * math.cos(q), 0, o * math.sin(q)))
    fn = lambda k: (math.cos(TAU * (k + .5) / 6), 0, math.sin(TAU * (k + .5) / 6))
    bands = [(18 + 11 * i, (PINK, CYAN, VIOLET)[(0, 1, 2)[i % 3]]) for i in range(12)]
    # The podium: a hexagon 10 m high in battered panels between fins, a lit line round its deck.
    pr = lambda y: 30.0 if y < 5 else 30 - (y - 5) * 1.0
    if m.far:
        for k in range(6): m.quad(hexa(30, -4, k), hexa(30, -4, k + 1), hexa(30, 6, k + 1), hexa(30, 6, k), INK2, "plating", fn(k)); m.face([hexa(30, 6, k), hexa(30, 6, k + 1), (0, 6, 0)], INK, "plating", (0, 1, 0))
    else:
        for k in range(6):
            n = fn(k); a, b = hexa(29.6, 0, k), hexa(29.6, 0, k + 1); U = norm(sub(b, a)); L = length(sub(b, a)); o = add(a, (0, -4, 0))
            if dot(cross(U, (0, 1, 0)), n) < 0: o, U = add(b, (0, -4, 0)), mul(U, -1)
            f = on_plane(o, U, (0, 1, 0)); cols = 10
            door_ = lambda i, j: i in (4, 5) and j < 3
            m.patch(f, steps(0, L, cols), [0, 4.0, 5.9, 7.8, 9.3], lambda i, j: dim(INK2 if (i + j) % 2 else INK, .85 + .4 * rnd(i, j, k)), lambda i, j: None if door_(i, j) else "plating", gap=(.12, .12), lift=.16, seam=((.05, .055, .08), "plating"), sides=True)
            for i in range(cols + 1):                                                               # fins, the deck's coping on them
                if i == 5: continue
                p = add(o, mul(U, L * i / cols)); m.bar(add(p, mul(n, .22)), add(add(p, mul(n, .22)), (0, 9.6, 0)), .22, .5, dim(INK, 1.25), "metalwork", up=n, caps=False)
            c = add(add(o, mul(U, L / 2)), mul(n, .2))                                                  # an entrance in the middle of each side: lit glass, a canopy, steps
            P = lambda x, y, z: add(add(add(c, mul(U, x)), (0, y, 0)), mul(n, z))
            m.quad(P(-2.6, 4, .05), P(2.6, 4, .05), P(2.6, 7.3, .05), P(-2.6, 7.3, .05), (.10, .30, .40), "glow-1.4", n)
            for x in (-2.7, -1.35, 0, 1.35, 2.7): m.bar(P(x, 4, .12), P(x, 7.4, .12), .10, .14, dim(INK, 1.4), "metalwork", up=n, caps=False)
            for y in (6.3, 7.35): m.bar(P(-2.75, y, .12), P(2.75, y, .12), .10, .14, dim(INK, 1.4), "metalwork", up=(0, 1, 0))
            m.bar(P(-3.4, 7.75, 1.2), P(3.4, 7.75, 1.2), 2.4, .22, dim(INK, 1.2), "metalwork"); m.bar(P(-3.3, 7.63, 2.38), P(3.3, 7.63, 2.38), .06, .10, PINK if k % 2 else CYAN, "glow-1.4")
            for s in range(3): m.bar(P(-3.2, 3.85 - .2 * s, .7 + .4 * s), P(3.2, 3.85 - .2 * s, .7 + .4 * s), .9, .22, dim(INK, 1.5), "concrete")
            m.bar(add(hexa(30, 5.75, k), (0, 0, 0)), add(hexa(30, 5.75, k + 1), (0, 0, 0)), .9 * 0 + .7, .45, dim(INK, 1.35), "metalwork")
            # The deck: paving in rings, planters with light under their rims, a glass balustrade.
            for r0, r1, q in ((11.4, 17.2, 3), (17.3, 23.1, 4), (23.2, 26.9, 5), (27.4, 29.8, 5)):
                for i in range(q):
                    t0, t1 = -1 + 2 * i / q, -1 + 2 * (i + 1) / q; g = .008
                    A = lambda r, t: (lerp(hexa(r, 6, k), hexa(r, 6, k + 1), (t + 1) / 2))
                    m.face([A(r0, t0 + g), A(r1, t0 + g), A(r1, t1 - g), A(r0, t1 - g)], dim(INK, 1.2 + .35 * rnd(i, k, int(r0))), "concrete", (0, 1, 0))
            m.face([hexa(29.6, 5.95, k), hexa(29.6, 5.95, k + 1), (0, 5.95, 0)], (.05, .055, .08), "concrete", (0, 1, 0))
            for t in (-.5, .5):
                A = lambda r, t_, y: add(lerp(hexa(r, 0, k), hexa(r, 0, k + 1), (t_ + 1) / 2), (0, y, 0)); a, b = A(20.2, t - .22, 6), A(20.2, t + .22, 6)
                m.bar(add(a, (0, .42, 0)), add(b, (0, .42, 0)), 1.5, .84, dim(INK, 1.3), "concrete"); m.bar(add(add(a, (0, .72, 0)), mul(n, .78)), add(add(b, (0, .72, 0)), mul(n, .78)), .06, .07, VIOLET, "glow-1.4")
                for i in range(m.q(0, 3, 6)): p = add(lerp(a, b, (i + .5) / m.q(1, 3, 6)), (0, .84, 0)); m.lathe([(.55, 0), (.75, .35), (.6, .8), (.25, 1.15), (0, 1.25)], m.q(5, 7, 10), dim((.12, .20, .15), .8 + .5 * rnd(i, k, 3)), "plain", at=p)
            a, b = hexa(29.75, 6, k), hexa(29.75, 6, k + 1); kk = m.q(1, 8, 12)
            m.tube([add(a, (0, 1.1, 0)), add(b, (0, 1.1, 0))], .05, m.q(3, 5, 8), dim(INK, 1.8), "metalwork"); [m.bar(lerp(a, b, i / kk), add(lerp(a, b, i / kk), (0, 1.1, 0)), .05, .09, dim(INK, 1.8), "metalwork", up=n, caps=False) for i in range(kk)]
    for k in range(6):                                                                                  # the lit line in the deck
        for r0, r1, y0, y1, no in ((27.2, 27.2, 6.0, 6.5, 1),): m.quad(hexa(r0, y0, k), hexa(r0, y0, k + 1), hexa(r1, y1, k + 1), hexa(r1, y1, k), CYAN, "glow-1.5", fn(k))
        if not m.far: m.quad(hexa(26.95, 6.0, k), hexa(26.95, 6.0, k + 1), hexa(26.95, 6.5, k + 1), hexa(26.95, 6.5, k), CYAN, "glow-1.5", mul(fn(k), -1)); m.quad(hexa(26.95, 6.5, k), hexa(26.95, 6.5, k + 1), hexa(27.2, 6.5, k + 1), hexa(27.2, 6.5, k), CYAN, "glow-1.5", (0, 1, 0))
    # The shaft: six faces of panels, each storey between two lit bands, piers at the corners, some of its slots lit.
    ys = [6] + [y for y, _ in bands] + [150]
    for k in range(6):
        n = fn(k)
        if m.far:
            for y0, y1 in ((6, 95), (95, 150)): m.quad(face_pt(k, y0, -1, 0), face_pt(k, y0, 1, 0), face_pt(k, y1, 1, 0), face_pt(k, y1, -1, 0), INK if k % 2 else INK2, "plating", n)
        else:
            for j, (a, b) in enumerate(zip(ys, ys[1:])):
                y0, y1 = a + (1.0 if j else 0), b
                m.quad(face_pt(k, y0 - (1 if j else 0), -1, -.10), face_pt(k, y0 - (1 if j else 0), 1, -.10), face_pt(k, y1, 1, -.10), face_pt(k, y1, -1, -.10), (.045, .05, .072), "plating", n)
                rows = m.q(1, 3, 4)
                for q in range(rows):
                    c0, c1 = y0 + (y1 - y0) * q / rows + .10, y0 + (y1 - y0) * (q + 1) / rows - .10
                    for i, (t0, t1) in enumerate(((-.86, -.30), (-.26, .26), (.30, .86))):
                        lit = i == 1 and rnd(j, q, k, 5) < .42; o = .0 if i == 1 else .10
                        if i == 1:                                                                # the middle: a glazed slot with louvres
                            m.quad(face_pt(k, c0, t0, -.04), face_pt(k, c0, t1, -.04), face_pt(k, c1, t1, -.04), face_pt(k, c1, t0, -.04), dim((.16, .34, .46), .55 + .5 * rnd(j, q, k)) if lit else (.075, .10, .15), "glow-1.4" if lit else "glass", n)
                            for h in steps(c0, c1, m.q(1, 3, 5))[1:-1]: m.bar(face_pt(k, h, t0, .02), face_pt(k, h, t1, .02), .10, .14, dim(INK, 1.3), "metalwork", caps=False)
                        else:
                            q4 = [face_pt(k, c0, t0, o), face_pt(k, c0, t1, o), face_pt(k, c1, t1, o), face_pt(k, c1, t0, o)]; m.face(q4, dim(INK, .8 + .5 * rnd(j, q, i, k)), "plating", n)
                            z = [face_pt(k, c0, t0, -.1), face_pt(k, c0, t1, -.1), face_pt(k, c1, t1, -.1), face_pt(k, c1, t0, -.1)]
                            for e in ((2, 3), (1, 2) if i == 0 else (3, 0)): A, B = e; m.quad(q4[A], q4[B], z[B], z[A], dim(INK, .7), "plating", norm(sub(lerp(q4[A], q4[B], .5), lerp(q4[0], q4[2], .5))))
        # The corner piers (every other one carries a line of light, all the way up).
        e = (math.cos(TAU * k / 6), 0, math.sin(TAU * k / 6))
        for y0, y1 in ((6, 95), (95, 150)): m.bar(hexa(rad(y0) + .02, y0, k), hexa(rad(y1) + .02, y1, k), .9 if m.far else 1.0, .34, dim(INK, 1.15), "metalwork" if not m.far else "plating", up=e, caps=False)
        if k % 2 == 0: m.bar(hexa(10.42, 6, k), hexa(rad(95) + (.42 if m.far else .24), 95, k), .5, .18, CYAN, "glow-1.5", up=e); m.bar(hexa(rad(95) + (.42 if m.far else .24), 95, k), hexa(rad(146) + (.42 if m.far else .24), 146, k), .5, .18, CYAN, "glow-1.5", up=e)
    for y, c in bands:                                                                                   # the bands: a lit face in a dark channel
        g = "glow-1.4" if c is VIOLET else "glow-1.5"
        for k in range(6):
            n = fn(k); r = rad(y) + .25
            m.quad(hexa(r, y, k), hexa(r, y, k + 1), hexa(r - .06, y + 1, k + 1), hexa(r - .06, y + 1, k), c, g, n)
            if m.far: continue
            for h in (y - .16, y + 1.0): m.bar(hexa(r + .03, h + .08, k), hexa(r + .03, h + .08, k + 1), .5, .16, dim(INK, 1.4), "metalwork", caps=False)
    # The pod: a dish of panels flaring out to the lit gallery, a dome back in over it.
    seg = m.q(16, 36, 54); low = [(3.9, 145.5), (5.6, 146.6), (9.4, 149.4), (13.0, 152.0), (13.6, 152.5)]; up = [(13.6, 154.5), (13.1, 155.1), (11.3, 158.2), (9.5, 160.35)]; cap = [(9.4, 160.95), (7.4, 162.4), (4.4, 163.6), (2.2, 164.0)]
    if m.far: m.lathe(low + [(13.6, 154.5)] + up[1:] + cap + [(0, 164)], seg, INK, "plating", crease=.6)
    else:
        for prof, sd in ((low, 1), (up, 2), (cap, 3)): m.patch(on_lathe((0, 0, 0), prof), steps(0, 1, 18), [i + (1e-6 if i == 0 else 0) for i in range(len(prof) - 1)] + [len(prof) - 1 - 1e-6], lambda i, j, sd=sd: dim(INK if (i + j) % 2 else INK2, .95 + .45 * rnd(i, j, sd)), "plating", gap=(.004, .025), lift=.09, seam=((.045, .05, .072), "plating"), sub_=(seg // 18, 1), sides=m.hi)
        m.lathe([(13.9, 152.28), (13.95, 152.4), (13.95, 152.56), (13.5, 152.6)], seg, dim(INK, 1.4), "metalwork"); m.lathe([(13.5, 154.4), (13.95, 154.44), (13.95, 154.62), (13.4, 154.75)], seg, dim(INK, 1.4), "metalwork")
        for i in range(seg if m.hi else 36): a = TAU * i / (seg if m.hi else 36); e = (math.cos(a), 0, math.sin(a)); m.bar(add(mul(e, 13.86), (0, 152.56, 0)), add(mul(e, 13.86), (0, 154.44, 0)), .10, .16, dim(INK, 1.3), "metalwork", up=e, caps=False)
        for i in range(12): a = TAU * (i + .5) / 12; e = (math.cos(a), 0, math.sin(a)); m.bar(add(mul(e, 5.2), (0, 146.2, 0)), add(mul(e, 12.9), (0, 151.8, 0)), .28, .7, dim(INK, 1.2), "metalwork", up=add(e, (0, -1.3, 0)), caps=False)
        m.rail([(10.6 * math.cos(a), 159.3, 10.6 * math.sin(a)) for a in steps(0, TAU, m.q(6, 18, 36))[:-1]], 1.15, dim(INK, 1.7), "metalwork", r=.035, every=1.9, closed=True, toe=False)
    m.lathe([(13.8, 152.6), (13.8, 154.4)], seg, PINK, "glow-1.5"); m.lathe([(9.6, 160.4), (9.6, 160.9)], seg, CYAN, "glow-1.5")
    # The crown: six raking legs to a collar, the mast in three lengths with its aerials, the lamp.
    for k in range(6):
        a = TAU * k / 6; e = (math.cos(a), 0, math.sin(a)); m.bar(add(mul(e, 3.0), (0, 163.9, 0)), add(mul(e, 1.2), (0, 176.1, 0)), .4, .5, dim(INK, 1.15), "metalwork" if not m.far else "plating", up=e)
        if not m.far:
            f_ = (math.cos(a + TAU / 6), 0, math.sin(a + TAU / 6))
            for y in (167, 170, 173): r = 3.0 - 1.8 * (y - 163.9) / 12.2; m.cyl(add(mul(e, r), (0, y, 0)), add(mul(f_, r), (0, y, 0)), .06, n=m.q(3, 5, 8), col=dim(INK, 1.5), mat="metalwork", caps=(False, False)); r2 = r - .44; m.cyl(add(mul(e, r), (0, y, 0)), add(mul(f_, r2), (0, y + 3, 0)), .045, n=m.q(3, 4, 6), col=dim(INK, 1.5), mat="metalwork", caps=(False, False))
    n = m.q(6, 12, 20)
    m.lathe([(1.1, 164), (.95, 176), (.62, 176.9), (.55, 186), (.32, 186.6), (.20, 197), (0, 197)], n, dim(INK, 1.15), "metalwork" if not m.far else "plating")
    for k in range(6): m.quad(hexa(1.5, 176, k), hexa(1.5, 176, k + 1), hexa(1.5, 176.7, k + 1), hexa(1.5, 176.7, k), CYAN, "glow-1.5", fn(k))
    if not m.far:
        m.lathe([(1.0, 175.8), (1.62, 175.86), (1.62, 176.0), (1.42, 176.02), (1.42, 176.7), (1.62, 176.72), (1.62, 176.86), (.6, 176.95)], 12, dim(INK, 1.3), ["metalwork"] * 3 + [None] + ["metalwork"] * 3)
        for y in (180, 183): 
            for q in range(4): a = TAU * q / 4 + .4; e = (math.cos(a), 0, math.sin(a)); m.box((e[0] * .95 - .14, y - .9, e[2] * .95 - .14), (e[0] * .95 + .14, y + .9, e[2] * .95 + .14), dim(WHITE, .7), "metalwork", bevel=.05); m.bar((e[0] * .5, y, e[2] * .5), (e[0] * .9, y, e[2] * .9), .1, col=dim(INK, 1.6), mat="metalwork")
        for y, w in ((188.5, 1.3), (190.4, 1.05), (192.2, .85), (194, .65)): m.cyl((-w, y, 0), (w, y, 0), .045, n=m.q(3, 5, 8), col=dim(INK, 1.8), mat="metalwork"); m.cyl((0, y + .3, -w), (0, y + .3, w), .045, n=m.q(3, 5, 8), col=dim(INK, 1.8), mat="metalwork")
    m.lathe([(.42, 197), (.45, 197.5), (.3, 197.8), (0, 197.9)], n, RED, "glow-1.5", caps=(True, False))
    m.halo((0, 197.6, 0), 5.0, (1, .125, .188), "halo-1.5"); m.halo((0, 154, 0), 30.0, (.7977, .1384, .4966), "halo"); m.halo((0, 90, 0), 26.0, (.0543, .5102, .5838), "halo")


# Harbour City ---------------------------------------------------------------------------------------------------------------
STONE, IRON, LEAD, GLASS = (.74, .70, .62), (.13, .14, .15), (.42, .44, .47), (.13, .17, .21)


def wall_row(m, w, y0, y1, holes, col, mat, depth, reveal=None, z=0.0, stain=True):
    """A storey of wall in the plane z, looking +z, x from -w/2 to w/2, with a row of holes [(x0, x1, ya, yb)]; their reveals run in `depth`."""
    if m.far: m.quad((-w / 2, y0, z), (w / 2, y0, z), (w / 2, y1, z), (-w / 2, y1, z), col, mat, (0, 0, 1)); return
    ya, yb = holes[0][2], holes[0][3]; X = [-w / 2] + [x for h in holes for x in h[:2]] + [w / 2]
    lo = dim(col, .90) if stain else col
    m.quad((-w / 2, yb, z), (w / 2, yb, z), (w / 2, y1, z), (-w / 2, y1, z), [col, col, lo, lo], mat, (0, 0, 1))
    if ya > y0 + .01: m.quad((-w / 2, y0, z), (w / 2, y0, z), (w / 2, ya, z), (-w / 2, ya, z), [col, col, lo, lo], mat, (0, 0, 1))
    for a, b in zip(X[::2], X[1::2]): m.quad((a, ya, z), (b, ya, z), (b, yb, z), (a, yb, z), col, mat, (0, 0, 1))
    r = reveal or dim(col, .78); d = z - depth
    for a, b, *_ in holes:
        m.quad((a, ya, z), (a, yb, z), (a, yb, d), (a, ya, d), r, mat, (1, 0, 0)); m.quad((b, ya, z), (b, yb, z), (b, yb, d), (b, ya, d), r, mat, (-1, 0, 0))
        m.quad((a, yb, z), (b, yb, z), (b, yb, d), (a, yb, d), dim(r, .75), mat, (0, -1, 0))
        if m.hi or ya < y0 + .3 and y0 > 1: m.quad((a, ya, z), (b, ya, z), (b, ya, d), (a, ya, d), r, mat, (0, 1, 0))


def around(W, D):
    """The four sides of a block: (frame, width, which): 0 the front."""
    return (((0, 0, -D / 2), 180, W, 0), ((W / 2, 0, 0), 90, D, 1), ((0, 0, D / 2), 0, W, 2), ((-W / 2, 0, 0), -90, D, 3))


def balcony(m, x, y, w, out=.95, col=STONE, mat="stonework", iron=IRON):
    if m.far: m.quad((x - w / 2, y, out), (x + w / 2, y, out), (x + w / 2, y, 0), (x - w / 2, y, 0), col, mat, (0, 1, 0)); m.quad((x - w / 2, y - .16, out), (x + w / 2, y - .16, out), (x + w / 2, y + .12, out), (x - w / 2, y + .12, out), col, mat, (0, 0, 1)); return; m.quad((x - w / 2, y, out), (x + w / 2, y, out), (x + w / 2, y + 1, out), (x - w / 2, y + 1, out), iron, "glass", (0, 0, 1)) if False else None; return
    m.box((x - w / 2, y - .18, 0), (x + w / 2, y, out), col, mat, bevel=.03 if m.hi else 0, skip="z")
    for s in (-1, 1): m.prism([(0, 0), (.55, .0), (.5, -.12), (.18, -.22), (.10, -.48), (0, -.52)], -.07, .07, dim(col, .9), mat) if False else m.box((x + s * w * .36 - .08, y - .5, 0), (x + s * w * .36 + .08, y - .18, .42), dim(col, .92), mat, bevel=.03 if m.hi else 0, skip="zY")
    q = [(x - w / 2 + .05, y, .0), (x - w / 2 + .05, y, out - .06), (x + w / 2 - .05, y, out - .06), (x + w / 2 - .05, y, .0)]
    for a, b in zip(q, q[1:]):
        no = norm((b[2] - a[2], 0, a[0] - b[0])); no = mul(no, -1 if dot(no, sub(lerp(a, b, .5), (x, y, 0))) < 0 else 1); flat = lambda p, q, u, v: [add(p, u), add(q, u), add(q, v), add(p, v)]
        if m.hi: m.bar(add(a, (0, 1.0, 0)), add(b, (0, 1.0, 0)), .06, .045, iron, "metalwork"); m.bar(add(a, (0, .10, 0)), add(b, (0, .10, 0)), .035, .035, iron, "metalwork", caps=False)
        else: o = mul(no, .02); m.quad(*flat(a, b, add(o, (0, .96, 0)), add(o, (0, 1.02, 0))), iron, "metalwork", no); m.quad(*flat(a, b, add(o, (0, 1.02, 0)), add(mul(no, -.03), (0, 1.02, 0))), iron, "metalwork", (0, 1, 0))
        L = length(sub(b, a)); k = max(1, round(L / m.q(1, .72, .14)))
        for i in range(0 if a[2] == y * 0 else 1, k + 1):
            p = lerp(a, b, i / k); h = add(p, (0, 1.0, 0))
            if m.hi: m.bar(p, h, .02, .02, iron, "metalwork", up=(1, 0, 0), caps=False)
            else: e = mul(norm(sub(b, a)), .018); m.quad(sub(p, e), add(p, e), add(h, e), sub(h, e), iron, "metalwork", no)


def window(m, x0, x1, y0, y1, z, seed, frame_=(.90, .89, .86), sill=None, mat="metalwork"):
    """A drawn window in its frame, and a sill under it."""
    if m.far: z = .03
    m.pane((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z), seed)
    if m.hi:
        for a, b in (((x0, y0), (x0, y1)), ((x1, y0), (x1, y1)), ((x0, y1), (x1, y1)), ((x0, y0), (x1, y0))): m.bar((*a, z + .03), (*b, z + .03), .09, .06, frame_, mat, up=(0, 0, 1), caps=False)
        m.bar(((x0 + x1) / 2, y0, z + .03), ((x0 + x1) / 2, y1, z + .03), .07, .05, frame_, mat, up=(0, 0, 1), caps=False); m.bar((x0, y0 + (y1 - y0) * .62, z + .03), (x1, y0 + (y1 - y0) * .62, z + .03), .05, .05, frame_, mat, up=(0, 0, 1), caps=False)
    if sill and not m.far and not m.hi: X0, X1, Y0, Y1, Z = x0 - .12, x1 + .12, y0 - .12, y0 + .015, sill[1]; m.quad((X0, Y0, Z), (X1, Y0, Z), (X1, Y1, Z), (X0, Y1, Z), sill[0], sill[2], (0, 0, 1)); m.quad((X0, Y1, Z), (X1, Y1, Z), (X1, Y1, z), (X0, Y1, z), sill[0], sill[2], (0, 1, 0)) if y0 < 14 else m.quad((X0, Y0, 0), (X1, Y0, 0), (X1, Y0, Z), (X0, Y0, Z), dim(sill[0], .6), sill[2], (0, -1, 0)) if y0 < 18 else None
    elif sill and not m.far: m.box((x0 - .12, y0 - .12, z), (x1 + .12, y0 + .015, sill[1]), sill[0], sill[2], bevel=.02 if m.hi else 0, skip="z")


def shopfront(m, x0, x1, y1, seed, col, z=-.35, dr=False):
    """A shop's front in its opening: glass on a stallriser under a fascia, a door in some."""
    c = (x0 + x1) / 2
    if m.far: m.quad((x0, .3, .03), (x1, .3, .03), (x1, y1 - .6, .03), (x0, y1 - .6, .03), (.12, .14, .16), "glass", (0, 0, 1)); m.quad((x0, y1 - .6, .04), (x1, y1 - .6, .04), (x1, y1, .04), (x0, y1, .04), col, "metalwork", (0, 0, 1)); return
    m.box((x0, 0, z - .05), (x1, .45, z + .12), col, "metalwork", skip="yz" + "xX")
    m.quad((x0, .45, z), (x1, .45, z), (x1, y1 - .62, z), (x0, y1 - .62, z), [(.20, .19, .17), (.20, .19, .17), (.09, .12, .15), (.09, .12, .15)], "glass", (0, 0, 1))
    if not m.far:
        for i in range(m.q(0, 2, 5)):                                                                # what's in the window
            a = x0 + (x1 - x0) * (i + .5) / m.q(1, 2, 5); h = .35 + .8 * rnd(seed, i); m.quad((a - .18, .45, z + .015), (a + .18, .45, z + .015), (a + .18, .45 + h, z + .015), (a - .18, .45 + h, z + .015), lerp((.55, .45, .32), (.35, .42, .50), rnd(seed, i, 2)), "plain", (0, 0, 1))
        for a in steps(x0, x1, 3 if x1 - x0 > 2 else 2) if m.hi else [(x0 + x1) / 2 + (.62 if dr else 0)]: m.bar((a, .0, z + .05), (a, y1 - .6, z + .05), .09, .12, dim(col, 1.1), "metalwork", up=(0, 0, 1), caps=False)
        m.bar((x0, y1 - 1.25, z + .05), (x1, y1 - 1.25, z + .05), .07, .10, dim(col, 1.1), "metalwork", up=(0, 0, 1), caps=False)
        if dr: m.box((c - .5, .02, z + .1), (c + .5, 2.15, z + .16), col, "metalwork", bevel=.02 if m.hi else 0, skip="zy" if m.hi else "zyxX"); m.quad((c - .36, .75, z + .17), (c + .36, .75, z + .17), (c + .36, 2.0, z + .17), (c - .36, 2.0, z + .17), GLASS, "glass", (0, 0, 1)); m.bar((c + .42, .95, z + .2), (c + .42, 1.35, z + .2), .035, col=(.75, .62, .35), mat="metalwork", caps=False)
    m.box((x0, y1 - .62, z - .02), (x1, y1, z + .34), col, "metalwork", bevel=.03 if m.hi else 0, skip="xXz")


def awning(m, x0, x1, y, out, col, col2):
    if m.far: m.quad((x0, y - .75, out), (x1, y - .75, out), (x1, y, .02), (x0, y, .02), lerp(col, col2, .4), "awning", (0, .7, .7)); return
    k = max(4, round((x1 - x0) / m.q(.5, .42, .32)))
    for i in range(k):
        a, b = x0 + (x1 - x0) * i / k, x0 + (x1 - x0) * (i + 1) / k; c = col if i % 2 == 0 else col2
        m.quad((a, y - .75, out), (b, y - .75, out), (b, y, .02), (a, y, .02), c, "awning", (0, .8, .6)); m.quad((a, y - .78, out), (b, y - .78, out), (b, y - .03, .02), (a, y - .03, .02), dim(c, .55), "awning", (0, -.8, -.6)) if m.hi else None
        m.face([(a, y - .75, out), (b, y - .75, out), (b, y - .92, out + .02), *([((a + b) / 2, y - .98, out + .02)] if m.hi else []), (a, y - .92, out + .02)], dim(c, .92), "awning", (0, 0, 1))
    if not m.hi: m.quad((x0, y - .78, out), (x1, y - .78, out), (x1, y - .03, .02), (x0, y - .03, .02), dim(lerp(col, col2, .5), .55), "awning", (0, -.8, -.6))
    for a in (x0 + .05, x1 - .05) if m.hi else (): m.bar((a, y - .80, out - .02), (a, y - .95, .02), .03, col=IRON, mat="metalwork", caps=False)


def roof_plant(m, W, D, y, seed, wx, wz):
    """What stands on a flat roof: the lift house at (wx, wz), air handlers, ducts, hatches, pipes."""
    m.box((wx - 1.2, y, wz - 1.5), (wx + 1.2, y + 1.58, wz + 1.5), (.58, .59, .60), "corrugated", skip="y"); m.box((wx - 1.3, y + 1.5, wz - 1.6), (wx + 1.3, y + 1.6, wz + 1.6), LEAD, "metalwork")
    if m.far: return
    m.box((wx - .42, y + .02, wz - 1.55), (wx + .42, y + 1.45, wz - 1.5), IRON, "metalwork", skip="Z")
    for i, (x, z, w, d, h) in enumerate(((-W * .22, D * .18, 2.6, 1.6, 1.25), (-W * .22, -D * .16, 1.6, 1.6, 1.05), (W * .24, D * .22, 2.2, 1.4, 1.1))): cabinet(m, (x - w / 2, y + .12, z - d / 2), (x + w / 2, y + h, z + d / 2), (.66, .67, .68), fan=m.hi) if m.hi or i != 1 else None; m.box((x - w / 2, y, z - d / 2 + .1), (x + w / 2, y + .12, z + d / 2 - .1), IRON, "metalwork", skip="yY") if m.hi or i != 1 else None
    pipe(m, [(-W * .22 + 1.3, y + .6, D * .18), (W * .05, y + .6, D * .18), (W * .05, y + .6, D * .02), (W * .05, y - .02, D * .02)], .22, (.68, .69, .70), n=m.q(4, 6, 14), flange=False)
    for x, z in ((-W * .35, -D * .33), (W * .02, -D * .3), (W * .36, -D * .02), (-W * .06, D * .36)): m.cyl((x, y, z), (x, y + .55, z), .09, n=m.q(3, 5, 12), col=LEAD, mat="metalwork"); m.cyl((x, y + .55, z), (x, y + .65, z), .15, n=m.q(3, 5, 12), col=dim(LEAD, .8), mat="metalwork")


def block(m):
    """A mansion block: shops under stone, seven floors of drawn windows, balconies, a bracketed cornice."""
    m.weather = town(0, base=.34); W, D, GF, FH, NF, H = 18.0, 16.0, 4.2, 3.2, 7, 28.0; P = (1, 1, 1)
    TR = (.80, .77, .70)
    for at, yaw, w, side in around(W, D):
        with m.push(at, yaw=yaw):
            bays = 5; bw = w / bays; cx = [-w / 2 + bw * (i + .5) for i in range(bays)]
            # The ground floor: rusticated piers, shopfronts; the block's own door in the middle of the front.
            hw = bw / 2 - .36; holes = [(x - hw, x + hw, 0.02, 3.35) for x in cx]
            wall_row(m, w, 0, GF - .25, holes, STONE, "stonework", .5, stain=False, z=.0)
            for i, x in enumerate(cx):
                if side in (0, 2) and i == 2:
                    zz = .03 if m.far else -.45; m.quad((x - hw, .02, zz), (x + hw, .02, zz), (x + hw, 3.35, zz), (x - hw, 3.35, zz), GLASS, "glass", (0, 0, 1))
                    if not m.far:
                        for s in (-1, 1): m.box((x + s * .47 - .43, .02, -.45), (x + s * .47 + .43, 2.35, -.36), (.16, .26, .22), "metalwork", bevel=.02 if m.hi else 0, skip="zy"); m.box((x + s * .47 - .28, .9, -.37), (x + s * .47 + .28, 2.15, -.345), GLASS, "glass", skip="z"); m.cyl((x + s * .1, 1.1, -.34), (x + s * .1, 1.1, -.27), .04, n=8, col=(.75, .62, .35), mat="metalwork")
                        m.box((x - hw, 2.4, -.46), (x + hw, 2.55, -.33), TR, "metalwork", skip="z"); m.box((x - bw * .52, 3.38, 0), (x + bw * .52, 3.58, .75), TR, "stonework", bevel=.04, skip="z")
                    continue
                c = [(.17, .25, .33), (.36, .13, .13), (.16, .27, .20), (.24, .22, .20)][int(rnd(side, i // 2, 4) * 4)]
                shopfront(m, x - hw, x + hw, 3.35, side * 20 + i, c, dr=i % 2 == 0)
                if rnd(side, i, 9) < .5: awning(m, x - hw, x + hw, 3.32, .95, *([((.62, .20, .17), (.86, .82, .74)), ((.18, .34, .28), (.86, .82, .74)), ((.20, .28, .42), (.86, .82, .74))][int(rnd(side, i, 2) * 3)]))
            m.box((-w / 2 - .12, GF - .28, -.05), (w / 2 + .12, GF, .16), TR, "stonework", bevel=0 if m.far else .04, skip="z" + "xX")
            # The floors above.
            for f in range(NF):
                y0 = GF + FH * f; y1 = y0 + FH; tall = f == 0; ww = .84; ya, yb = y0 + (.45 if tall else .85), y0 + 2.72
                if f == NF - 1: y1 = H - .9
                holes = [(x - ww, x + ww, ya, yb) for x in cx]
                wall_row(m, w, y0, y1, holes, dim(P, .97 if f % 2 else 1.0), "paint", .22)
                for i, x in enumerate(cx):
                    window(m, x - ww, x + ww, ya, yb, -.19, side * 1000 + f * 50 + i, sill=(TR, .09, "stonework"))
                    if m.far: continue
                    if f in ((0, 1, 2) if m.hi else (0, 1)): m.box((x - ww - .12, yb, 0), (x + ww + .12, yb + .24, .07), TR, "stonework", bevel=.02 if m.hi else 0, skip="z" if m.hi else "zxXY")          # lintels, keystones, hoods
                    if f == 0: m.box((x - ww - .2, yb + .24, 0), (x + ww + .2, yb + .34, .24), TR, "stonework", skip="z" if m.hi else "zYxX")
                bal = {2: (1, 3)}.get(f, ()) if side != 2 else {1: (0, 4), 3: (0, 4)}.get(f, ())
                if f == 0 and side != 2: balcony(m, 0, y0 + .30, w - .5, .8, TR) if side == 0 else [balcony(m, cx[i], y0 + .30, 2.3, .7, TR) for i in range(0, bays, 2)]
                elif f: [balcony(m, cx[i], y0 + .62, 2.3, .75, TR) for i in bal]
            if not m.far:                                                                                     # quoins, a string course, downpipes
                q = 22 if m.hi else 8
                for i in range(q):
                    y0 = GF + (H - .9 - GF) * i / q; h = (H - .9 - GF) / q
                    for s in (-1, 1): L = .62 if (i + (side % 2)) % 2 else .38; m.box((s * w / 2 - (L if s > 0 else -.045), y0 + .02, 0), (s * w / 2 + (.045 if s > 0 else L), y0 + h - .03, .045), TR, "stonework", skip="z" if m.hi else "zyYxX")
                m.box((-w / 2, GF + FH * 3 - .13, 0), (w / 2, GF + FH * 3 + .06, .10), TR, "stonework", skip="zxX")
                x = cx[0] + bw / 2 if side in (1, 3) else cx[-1] - bw / 2; m.cyl((x, .1, .11), (x, H - 1.0, .11), .055, n=m.q(3, 5, 10), col=IRON, mat="metalwork", caps=(False, False)); [m.box((x - .1, y, 0), (x + .1, y + .07, .18), IRON, "metalwork", skip="z") for y in steps(3.9, H - 2, m.q(1, 2, 8))]
            # The cornice: a frieze, brackets, the overhang, and the parapet over it (to the footprint's edge).
            m.quad((-w / 2, H - .9, .03), (w / 2, H - .9, .03), (w / 2, H - .3, .03), (-w / 2, H - .3, .03), TR, "stonework", (0, 0, 1))
            if not m.far: [m.box((x - .07, H - .62, .03), (x + .07, H - .3, .17), dim(TR, .95), "stonework", bevel=.02 if m.hi else 0, skip="zY") for x in steps(-w / 2 + .3, w / 2 - .3, m.q(5, 7, 20))]
    m.box((-9.2, H - .3, -8.2), (9.2, H - .02, 8.2), TR, "stonework", bevel=0 if m.far else .06)
    for lo, hi in (((-9.12, H - .02, -8.12), (9.12, H + .6, -7.82)), ((-9.12, H - .02, 7.82), (9.12, H + .6, 8.12)), ((-9.12, H - .02, -7.82), (-8.82, H + .6, 7.82)), ((8.82, H - .02, -7.82), (9.12, H + .6, 7.82))): m.box(lo, hi, dim(TR, .95), "stonework", skip="y" + ("zZ" if hi[2] - lo[2] > 1 else ""), bevel=0)
    m.quad((-8.82, H + .02, 7.82), (8.82, H + .02, 7.82), (8.82, H + .02, -7.82), (-8.82, H + .02, -7.82), (.36, .37, .39), "roofing", (0, 1, 0))
    roof_plant(m, W, D, H + .02 + .6 - .6, 3, 2.83, -3.6); m.box((1.63, 28.6, -5.1), (4.03, 30.2, -2.1), (.54, .55, .58), "corrugated", skip="y") if m.far else None


def tower(m):
    """An office tower: a glazed lobby behind columns, eighteen floors of curtain wall, a louvred crown with its cradle crane and mast."""
    m.weather = town(0, base=.25); W, D, GF, FH, NF, H = 18.0, 16.0, 6.0, 3.6, 18, 72.0; P = (1, 1, 1); DK = (.20, .22, .25)
    top = GF + FH * NF
    for at, yaw, w, side in around(W, D):
        with m.push(at, yaw=yaw):
            bays = 10 if w == W else 8; cw = w - 2.0; bw = cw / bays; X = steps(-cw / 2, cw / 2, bays); mid = (bays // 2 - 1, bays // 2)
            zof = lambda i: -.75 if i in mid and not m.far else -.22                                                 # the middle bays set back in a shaft up the tower
            st = m.q(bays // 2, 1, 1)
            for f in range(NF):
                y0 = GF + FH * f; yb, yt = y0 + 1.0, y0 + FH - .02
                plant = f == 9
                for i in range(0, bays, st):
                    z = zof(i); a, b = X[i], X[min(i + st, bays)]
                    if plant: m.quad((a, y0, z), (b, y0, z), (b, y0 + FH, z), (a, y0 + FH, z), DK, "metalwork", (0, 0, 1)); [m.bar((a, y, z + .08), (b, y, z + .08), .10, .20, dim(P, .8), "paint", up=(0, .5, 1), caps=False) for y in steps(y0 + .2, y0 + FH - .2, 9)] if m.hi else None; continue
                    m.pane((a, yb, z), (b, yb, z), (b, yt, z), (a, yt, z), side * 1000 + f * 37 + i)
                    if not m.far and not m.hi: continue
                    m.quad((a, y0, z + .05), (b, y0, z + .05), (b, yb, z + .05), (a, yb, z + .05), dim(P, .94 + .07 * rnd(f, i, side)), "paint", (0, 0, 1))
                    if not m.far: m.quad((a, yb, z + .05), (b, yb, z + .05), (b, yb, z), (a, yb, z), dim(P, .7), "paint", (0, 1, 0))
                if not m.far and not m.hi:                                                             # spandrels (or the plant floor's louvres) in three runs
                    for r, (a, b, z) in enumerate(((X[0], X[mid[0]], -.22), (X[mid[0]], X[mid[1] + 1], -.75), (X[mid[1] + 1], X[-1], -.22))):
                        if plant: [m.quad((a, y, z + .16), (b, y, z + .16), (b, y + .22, z + .02), (a, y + .22, z + .02), dim(P, .8), "paint", (0, .5, 1)) for y in steps(y0 + .15, y0 + FH - .4, 6)]; continue
                        c = dim(P, .94 + .07 * rnd(f, r, side)); m.quad((a, y0, z + .05), (b, y0, z + .05), (b, yb, z + .05), (a, yb, z + .05), c, "paint", (0, 0, 1)); m.quad((a, yb, z + .05), (b, yb, z + .05), (b, yb, z), (a, yb, z), dim(P, .7), "paint", (0, 1, 0)) if r != 1 else None
                if not m.far:                                                                          # each floor's transom and shading blade
                    for a, b, z in ((X[0], X[mid[0]], -.22), (X[mid[1] + 1], X[-1], -.22)):
                        if m.hi: m.bar((a, y0 + FH - .02, z + .14), (b, y0 + FH - .02, z + .14), .32, .07, dim(P, .86), "paint", caps=False); continue
                        yy = y0 + FH - .06; m.quad((a, yy, z + .3), (b, yy, z + .3), (b, yy + .07, z + .3), (a, yy + .07, z + .3), dim(P, .86), "paint", (0, 0, 1)); m.quad((a, yy, z), (b, yy, z), (b, yy, z + .3), (a, yy, z + .3), dim(P, .6), "paint", (0, -1, 0))
            for i, x in enumerate(X):                                                                  # mullions the whole way up
                if m.far and i % 2: continue
                deep = i == mid[0] + 1; e = i in (mid[0], mid[1] + 1); z = -.75 if deep else -.22
                m.box((x - (.16 if e else .05), GF, z), (x + (.16 if e else .05), top, z + (.22 if not e else .30)), dim(P, .80), "paint", skip="zyY")
            for s in (-1, 1): x = X[mid[0]] if s < 0 else X[mid[1] + 1]; m.quad((x, GF, -.22), (x, GF, -.75), (x, top, -.75), (x, top, -.22), dim(P, .6), "paint", (-s, 0, 0))
            for s in (-1, 1):                                                                          # the corner piers, in panels a floor high
                a, b = sorted((s * w / 2, s * cw / 2)); k = m.q(1, NF // 2, NF * 2)
                m.quad((a, 0, -.03 * 0), (b, 0, 0), (b, top, 0), (a, top, 0), dim(P, .62 if not m.far else .97), "paint", (0, 0, 1)); m.quad((s * cw / 2, 0, 0), (s * cw / 2, top, 0), (s * cw / 2, top, -.8), (s * cw / 2, 0, -.8), dim(P, .8), "paint", (-s, 0, 0))
                if not m.far: [m.quad((a + .02, GF + (top - GF) * i / k + .03, .04), (b - .02, GF + (top - GF) * i / k + .03, .04), (b - .02, GF + (top - GF) * (i + 1) / k - .03, .04), (a + .02, GF + (top - GF) * (i + 1) / k - .03, .04), dim(P, .93 + .09 * rnd(i, side, s + 1)), "paint", (0, 0, 1)) for i in range(k)]
            # The lobby: tall glass set back behind round columns, a canopy over the doors.
            m.quad((-cw / 2, 0, -2.0), (cw / 2, 0, -2.0), (cw / 2, GF, -2.0), (-cw / 2, GF, -2.0), [(.26, .24, .20), (.26, .24, .20), (.12, .15, .18), (.12, .15, .18)], "glass", (0, 0, 1))
            for s in (-1, 1): m.quad((s * cw / 2, 0, -.8), (s * cw / 2, GF, -.8), (s * cw / 2, GF, -2.0), (s * cw / 2, 0, -2.0), DK, "metalwork", (-s, 0, 0))
            m.quad((-cw / 2, GF - .45, 0), (cw / 2, GF - .45, 0), (cw / 2, GF - .45, -2.0), (-cw / 2, GF - .45, -2.0), (.55, .55, .54), "metalwork", (0, -1, 0)); m.box((-cw / 2, GF - .45, -.8), (cw / 2, GF + .12, -.02), dim(P, .85), "paint", skip="xXzy")
            if m.far: continue
            for x in X[::2]: m.bar((x, 0, -1.94), (x, GF - .45, -1.94), .08, .14, DK, "metalwork", up=(0, 0, 1), caps=False)
            for y in (2.7, 4.3): m.bar((-cw / 2, y, -1.94), (cw / 2, y, -1.94), .08, .12, DK, "metalwork", up=(0, 0, 1), caps=False)
            for i in range(2, bays - 1, 2):
                m.cyl((X[i], .12, -.75), (X[i], GF - .45, -.75), .32, n=m.q(5, 8, 24), col=(.70, .70, .69), mat="concrete", caps=(False, False)); m.lathe([(.44, 0), (.44, .12), (.33, .2)], m.q(5, 7, 24), DK, "metalwork", at=(X[i], 0, -.75))
            m.quad((-w / 2, .03, 0), (w / 2, .03, 0), (w / 2, .03, -2.0), (-w / 2, .03, -2.0), (.52, .51, .49), "concrete", (0, 1, 0))
            if side in (0, 2):
                for s in (-1, 1): m.box((s * .55 - .5, .05, -1.95), (s * .55 + .5, 2.6, -1.85), DK, "metalwork", bevel=.02 if m.hi else 0, skip="yz"); m.box((s * .55 - .42, .15, -1.86), (s * .55 + .42, 2.5, -1.84), GLASS, "glass", skip="z"); m.bar((s * .14, .9, -1.78), (s * .14, 1.5, -1.78), .04, col=(.8, .8, .8), mat="metalwork")
                m.box((-2.2, 2.9, -1.95), (2.2, 3.08, .20 - .02), DK, "metalwork", bevel=.03 if m.hi else 0)
    # The crown.
    m.box((-9.0, top, -8.0), (9.0, H + .0, 8.0), DK, "metalwork", skip="yY")
    if not m.far:
        for at, yaw, w, side in around(W, D):
            with m.push(at, yaw=yaw):
                for x in steps(-w / 2 + .2, w / 2 - .2, m.q(1, 10, 48)): m.bar((x, top, .10), (x, H + .5, .10), .09, .22, dim(P, .9), "paint", up=(0, 0, 1), caps=False)
    m.box((-9.2, H, -8.2), (9.2, H + .12, 8.2), dim(P, .8), "paint", bevel=0 if m.far else .03)
    for lo, hi in (((-9.2, H + .12, -8.2), (9.2, H + .6, -7.95)), ((-9.2, H + .12, 7.95), (9.2, H + .6, 8.2)), ((-9.2, H + .12, -7.95), (-8.95, H + .6, 7.95)), ((8.95, H + .12, -7.95), (9.2, H + .6, 7.95))): m.box(lo, hi, dim(P, .86), "paint", skip="y")
    m.quad((-8.95, H + .15, 7.95), (8.95, H + .15, 7.95), (8.95, H + .15, -7.95), (-8.95, H + .15, -7.95), (.38, .39, .41), "roofing", (0, 1, 0))
    m.box((1.63, H + .15, -5.11), (4.03, H + 2.2, -2.11), (.54, .55, .58), "corrugated", skip="y")
    if not m.far:
        for x, z in ((-5.0, 3.6), (.2, 3.6)): cabinet(m, (x - 1.3, H + .3, z - 1.5), (x + 1.3, H + 1.9, z + 1.5), (.64, .65, .67), fan=True)
        pipe(m, [(-6.5, H + .5, 1.6), (5.2, H + .5, 1.6), (5.2, H + .5, -1.5), (2.8, H + 1.2, -1.9)], .16, (.60, .62, .64), flange=False); pipe(m, [(-6.5, H + .5, 1.2), (4.8, H + .5, 1.2), (4.8, H + .5, -1.2)], .16, (.60, .62, .64), flange=False)
        for z in (-6.9, -5.7): m.bar((-8.2, H + .25, z), (8.2, H + .25, z), .12, .16, LEAD, "metalwork")                            # the cradle crane on its rails
        m.box((-5.6, H + .4, -7.1), (-3.4, H + 1.5, -5.5), (.75, .62, .22), "metalwork", bevel=.06 if m.hi else 0); m.cyl((-4.5, H + 1.5, -6.3), (-4.5, H + 2.8, -6.3), .28, n=m.q(5, 12, 18), col=(.75, .62, .22), mat="metalwork"); m.bar((-6.4, H + 2.95, -5.2), (-1.2, H + 3.3, -8.6), .28, .36, (.75, .62, .22), "metalwork"); m.box((-2.0, H + .7, -8.75), (.0, H + 1.6, -8.25), LEAD, "metalwork", bevel=.03 if m.hi else 0, skip="Y"); [m.cyl((x, H + 1.6, -8.5), (-1.3, H + 3.2, -8.5), .015, n=3, col=IRON, mat="plain", caps=(False, False)) for x in (-1.9, -.1)]
        m.rail([(-8.8, H + .6, -7.8 + .0), (-8.8, H + .6, 7.8), (8.8, H + .6, 7.8), (8.8, H + .6, -7.8)], .6, LEAD, "metalwork", every=2.2 if m.hi else 3.4, toe=False)
    n = m.q(4, 10, 16); m.lathe([(.34, H + .15), (.34, H + .4), (.15, H + .5), (.14, H + 6.0), (.09, H + 6.1), (.05, H + 12.6)], n, LEAD, "metalwork", caps=(False, True))
    if not m.far:
        for k in range(3): a = TAU * k / 3 + .4; m.cyl((0, H + 5.8, 0), (2.4 * math.cos(a), H + .15, 2.4 * math.sin(a)), .018, n=3, col=LEAD, mat="plain", caps=(False, False))
        for y, l in ((7.5, .8), (8.6, .65), (9.6, .5)): m.cyl((-l, H + y, 0), (l, H + y, 0), .025, n=m.q(3, 4, 6), col=LEAD, mat="metalwork")


def shutter(m, x, y0, y1, w, col, side=""):
    """A louvred shutter against the wall at x (its middle)."""
    if m.far: m.quad((x - w / 2, y0, .03), (x + w / 2, y0, .03), (x + w / 2, y1, .03), (x - w / 2, y1, .03), col, "shutters", (0, 0, 1)); return
    m.box((x - w / 2, y0, .02), (x + w / 2, y1, .075), col, "shutters", skip="z" if m.hi else "zyY" + side, bevel=.012 if m.hi else 0)
    if m.far: return
    for i in range(m.q(0, 0, 12)):
        k = m.q(1, 3, 12); y = y0 + .1 + (y1 - y0 - .2) * (i + .5) / k; m.quad((x - w / 2 + .06, y - (y1 - y0) / k * .32, .10), (x + w / 2 - .06, y - (y1 - y0) / k * .32, .10), (x + w / 2 - .06, y + (y1 - y0) / k * .32, .078), (x - w / 2 + .06, y + (y1 - y0) / k * .32, .078), dim(col, .82), "shutters", (0, .4, 1))


def arch_bay(m, x, hw, spring, y1, bw, col, mat, depth, z=0.0):
    """A bay of wall `bw` wide with a round-headed opening (half width `hw`, springing at `spring`), up to y1; its reveal and voussoirs."""
    if m.far: m.quad((x - bw / 2, 0, z), (x + bw / 2, 0, z), (x + bw / 2, y1, z), (x - bw / 2, y1, z), col, mat, (0, 0, 1)); return
    n = m.q(6, 8, 20); arc = [(x - hw * math.cos(math.pi * i / n), spring + hw * math.sin(math.pi * i / n)) for i in range(n + 1)]
    for s in (-1, 1): a, b = sorted((x + s * bw / 2, x + s * hw)); m.quad((a, 0, z), (b, 0, z), (b, spring, z), (a, spring, z), col, mat, (0, 0, 1)); m.quad((x + s * hw, 0, z), (x + s * hw, spring, z), (x + s * hw, spring, z - depth), (x + s * hw, 0, z - depth), dim(col, .78), mat, (-s, 0, 0))
    for (xa, ya), (xb, yb) in zip(arc, arc[1:]):
        A = (x - bw / 2 if xa <= x - hw + 1e-6 else xa); B = (x + bw / 2 if xb >= x + hw - 1e-6 else xb)
        m.quad((xa, ya, z), (xb, yb, z), (xb if xb < x + hw - 1e-6 else xb, y1, z), (xa, y1, z), col, mat, (0, 0, 1))
        e = norm((x - (xa + xb) / 2, spring - (ya + yb) / 2, 0)); m.quad((xa, ya, z), (xb, yb, z), (xb, yb, z - depth), (xa, ya, z - depth), dim(col, .68), mat, e)
    for s in (-1, 1): a, b = sorted((x + s * bw / 2, x + s * hw)); m.quad((a, spring, z), (b, spring, z), (b, y1, z), (a, y1, z), col, mat, (0, 0, 1))
    if not m.far:
        v = m.q(1, 5, 13)
        for i in range(v):
            a, b = math.pi * (i + .06) / v, math.pi * (i + .94) / v; o = .09 if i == v // 2 else .045; P = lambda t, r: (x - r * math.cos(t), spring + r * math.sin(t)); R = hw + (.36 if i == v // 2 else .28)
            if not m.hi: m.quad(*[(*p, z + o) for p in (P(a, hw - .01), P(b, hw - .01), P(b, R), P(a, R))][::-1], dim(STONE, .93 + .12 * rnd(i, int(x * 7))), "stonework", (0, 0, 1)); continue
            m.prism([P(a, hw - .01), P(b, hw - .01), P(b, R), P(a, R)], z, z + o, dim(STONE, .93 + .12 * rnd(i, int(x * 7))), "stonework", caps=(False, True))
        for s in (-1, 1): m.box((x + s * (hw + .13) - .19, spring - .16, z), (x + s * (hw + .13) + .19, spring, z + .08), STONE, "stonework", bevel=.02 if m.hi else 0, skip="z" if m.hi else "zYxX")


def harbour(m):
    """A quayside house of four floors: an arcade of shops, shuttered windows, iron balconies, a hipped roof of terracotta."""
    m.weather = town(0, base=.36); W, D, GF, FH, NF, H = 18.0, 16.0, 4.1, 3.2, 3, 14.0; P = (1, 1, 1)
    SH = (.22, .37, .34); n_ = 0
    for at, yaw, w, side in around(W, D):
        with m.push(at, yaw=yaw):
            bays = 5 if w == W else 4; bw = w / bays; cx = [-w / 2 + bw * (i + .5) for i in range(bays)]
            for i, x in enumerate(cx):
                hw = .98; arch_bay(m, x, hw, 2.35, GF - .12, bw, P, "paint", .45)
                z = .03 if m.far else -.45; k = m.q(3, 10, 20)
                pts = [(x - hw, 0), (x + hw, 0)] + [(x + hw * math.cos(math.pi * j / k), 2.35 + hw * math.sin(math.pi * j / k)) for j in range(k + 1)]
                kind = "door" if (side in (0, 2) and i == 2) else "shop" if side == 0 or rnd(side, i, 5) < .55 else "gate"
                if kind == "gate":                                                                     # boarded doors to a store
                    m.fan([(a, b, z) for a, b in pts], dim(SH, .85), "shutters", (0, 0, 1))
                    if not m.far: [m.box((x - hw + .03, y, z), (x + hw - .03, y + .14, z + .05), dim(SH, .7), "shutters", skip="z" if m.hi else "zxX") for y in (.35, 1.25, 2.2)]; m.box((x - .02, .02, z), (x + .02, 3.2, z + .03), dim(SH, .35), "shutters", skip="z"); [m.ring((x + .18, 1.25, z + .08), (0, 0, 1), .07, .014, m.q(4, 8, 14), 4, IRON, "metalwork") for _ in range(1 if m.hi else 0)]
                else:
                    m.fan([(a, b, z) for a, b in pts], (.12, .15, .18), "glass", (0, 0, 1))
                    if not m.far:
                        fr = (.80, .77, .70) if kind == "shop" else (.35, .21, .13)
                        for a in ((-hw + .04, 0, hw - .04) if m.hi and kind == "shop" else (-hw + .04, hw - .04) if m.hi else (0,)): m.bar((x + a, 0, z + .05), (x + a, 2.35 + (hw * .97 if a == 0 else 0), z + .05), .08, .08, fr, "metalwork", up=(0, 0, 1), caps=False)
                        m.bar((x - hw, 2.38, z + .05), (x + hw, 2.38, z + .05), .1, .1, fr, "metalwork", up=(0, 0, 1), caps=False)
                        for q in (45, 135) if m.hi else (): t = math.radians(q); m.bar((x, 2.38, z + .05), (x + hw * .97 * math.cos(t), 2.38 + hw * .97 * math.sin(t), z + .05), .05, .06, fr, "metalwork", up=(0, 0, 1), caps=False)
                        if kind == "door":
                            for s in (-1, 1): m.box((x + s * .46 - .44, .02, z), (x + s * .46 + .44, 2.3, z + .08), fr, "shutters", bevel=.02 if m.hi else 0, skip="zy"); [m.box((x + s * .46 - .3, a, z + .08), (x + s * .46 + .3, b, z + .10), dim(fr, 1.2), "shutters", skip="z") for a, b in ((.25, .95), (1.1, 2.1))]
                            m.cyl((x + .1, 1.05, z + .08), (x + .1, 1.05, z + .16), .04, n=8, col=(.75, .62, .35), mat="metalwork")
                        else: m.box((x - hw, 0, z), (x + hw, .5, z + .10), dim(fr, .8), "metalwork", skip="yzxX"); [m.quad((x + a - .15, .5, z + .02), (x + a + .15, .5, z + .02), (x + a + .15, .5 + h, z + .02), (x + a - .15, .5 + h, z + .02), c, "plain", (0, 0, 1)) for a, h, c in ((-.6, .5 + .5 * rnd(i, side), (.52, .40, .26)), (-.2, .4, (.30, .38, .42)), (.35, .7 * rnd(i, side, 2) + .3, (.55, .30, .22)), (.7, .45, (.42, .44, .30)))]
                        if kind == "shop" and i % 2 == side % 2: awning(m, x - 1.15, x + 1.15, 3.5, .95, *(((.60, .22, .16), (.88, .84, .74)) if i % 4 < 2 else ((.18, .36, .40), (.88, .84, .74))))
            if not m.far:
                m.box((-w / 2, 0, 0), (w / 2, .0, .0), STONE, "stonework") if False else None
                for x in [-w / 2 + bw * i for i in range(bays + 1)]: e = .42 if -w / 2 < x < w / 2 else .22; a, b = max(-w / 2 - .04, x - e), min(w / 2 + .04, x + e); m.box((a, 0, 0), (b, .72, .06), STONE, "stonework", skip="yz", bevel=.0)
            m.box((-w / 2 - .06, GF - .14, 0), (w / 2 + .06, GF + .04, .10), STONE, "stonework", skip="zxX", bevel=0)
            for f in range(NF):
                y0 = GF + FH * f; y1 = min(y0 + FH, H - .1); french = f == 0 or (f == 1 and side in (0, 2)); ww = .56; ya, yb = y0 + (.16 if french else .92), y0 + 2.42
                holes = [(x - ww, x + ww, ya, yb) for x in cx]; wall_row(m, w, y0, y1, holes, P, "paint", .24)
                for i, x in enumerate(cx):
                    sd = side * 700 + f * 40 + i
                    window(m, x - ww, x + ww, ya, yb, -.2, sd, sill=None if french else (STONE, .1, "stonework"))
                    if not m.far:                                                                       # a painted surround, shutters: most open, a few shut
                        if not m.hi: [m.quad((a, b, .03), (c, b, .03), (c, d, .03), (a, d, .03), (.93, .90, .82), "render-wall", (0, 0, 1)) for a, b, c, d in ((x - ww - .10, ya, x - ww, yb), (x + ww, ya, x + ww + .10, yb), (x - ww - .10, yb, x + ww + .10, yb + .14))[2 if not french else 0:]]
                        for a, b, c, d in () if not m.hi else ((x - ww - .10, ya, x - ww, yb), (x + ww, ya, x + ww + .10, yb), (x - ww - .10, yb, x + ww + .10, yb + .14)): m.box((a, b, 0), (c, d, .03), (.93, .90, .82), "render-wall", skip="z" if m.hi else "zyY" if d - b > .5 else "zxX")
                    if rnd(sd, 6) < .12 and not french: m.box((x - ww, ya, -.12), (x + ww, yb, .04 if m.far else -.07), SH, "shutters", skip="z"); m.box((x - .015, ya, -.08), (x + .015, yb, -.05), dim(SH, .4), "shutters", skip="z") if not m.far else None
                    else: [shutter(m, x + s * (ww + .10 + .29), ya + .02, yb - .02, .54, dim(SH, .94 + .12 * rnd(sd, s + 2)), "X" if s < 0 else "x") for s in (-1, 1)]
                    if french and (i % 2 == 1 or f == 0 and (m.hi or m.far or side in (0, 2))): balcony(m, x, y0 + .16, 2.3, .85, STONE)
                    if not m.far and not french and rnd(sd, 8) < (.45 if m.hi else .32):                                       # flowers on a sill
                        m.box((x - .45, ya + .015, .0), (x + .45, ya + .2, .2), (.62, .33, .22), "metalwork", skip="z"); [m.lathe([(.05, -.05), (.12, .05), (.08, .16), (0, .2)], m.q(4, 4, 8), [(.24, .38, .18), (.24, .38, .18), ((.75, .22, .26), (.86, .55, .22), (.80, .40, .58))[int(rnd(sd, q) * 3)]], "plain", at=(x - .36 + .18 * q, ya + .2, .1)) for q in range(5 if m.hi else 0)]; None if m.hi else m.lathe([(.10, -.42), (.14, 0), (.10, .42)], 4, (.30, .40, .20), "plain", at=(x, ya + .22, .1), axis=(1, 0, 0), caps=(True, True))
            if not m.far:                                                                                  # quoins, a downpipe, lanterns
                q = m.q(1, 10, 26)
                for i in range(q):
                    h = (H - .3 - GF) / q; y = GF + h * i
                    for s in (-1, 1): L = .55 if (i + side) % 2 else .34; m.box((s * w / 2 - (L if s > 0 else -.04), y + .02, 0), (s * w / 2 + (.04 if s > 0 else L), y + h - .02, .04), STONE, "stonework", skip="z" if m.hi else "zyYxX")
                x = w / 2 - .75; m.cyl((x, .15, .14), (x, H - .15, .14), .05, n=m.q(3, 5, 12), col=(.45, .30, .20), mat="metalwork", caps=(False, False)); [m.box((x - .08, y, 0), (x + .08, y + .05, .2), IRON, "metalwork", skip="z") for y in ((1.5, 4.4, 7.6, 10.8) if m.hi else (4.4, 10.8))]
                for i in (1, bays - 2) if m.hi or side in (0, 2) else ():
                    xx = cx[i] + bw / 2; m.bar((xx, 3.15, 0), (xx, 3.3, .42), .03, col=IRON, mat="metalwork", caps=m.hi); m.lathe([(.05, -.42), (.12, -.36), (.15, -.08), (.17, -.06), (.02, .06)], m.q(4, 4, 6), [IRON, (.96, .86, .62), IRON, IRON], ["metalwork", "plain", "metalwork", "metalwork"], at=(xx, 3.28, .42))
    # The roof: four slopes over a boarded eave, capping tiles along its hips and ridge, a gutter, two chimneys.
    ey, ry = 14.02, 16.72; ex, ez = 9.40, 8.40; rx = ex - ez + .0; TILE, SOF = (.66, .34, .23), (.52, .40, .29)
    c = [(-ex, ey, -ez), (ex, ey, -ez), (ex, ey, ez), (-ex, ey, ez)]; r = [(-rx, ry, 0), (rx, ry, 0)]
    def slope(a, b, u, v, sd):
        no = norm(newell([a, b, u] if v is None else [a, b, u, v])); no = mul(no, 1 if no[1] > 0 else -1); rows = m.q(1, 5, 14)
        for i in range(rows):
            t0, t1 = i / rows, (i + 1) / rows; V = v or u; o = mul(no, .035 if not m.far else 0)
            q = [lerp(a, V, t0), lerp(b, u, t0), lerp(b, u, t1), lerp(a, V, t1)]
            if i == rows - 1 and v is None: q = q[:2] + [u]
            q = [add(q[0], o), add(q[1], o)] + q[2:]; m.face(q, [dim(TILE, .90 + .22 * noise(p, 1.4)) for p in q], "roof-tile", no)
            if m.hi and i: m.quad(add(lerp(a, V, t0), o), add(lerp(b, u, t0), o), lerp(b, u, t0), lerp(a, V, t0), dim(TILE, .55), "roof-tile", norm(sub(lerp(a, b, .5), lerp(V, u, .5))))
    slope(c[1], c[0], r[0], r[1], 0); slope(c[3], c[2], r[1], r[0], 1); slope(c[2], c[1], r[1], None, 2); slope(c[0], c[3], r[0], None, 3)
    m.quad(*[(x, ey - .06, z) for x, _, z in c], SOF, "shutters", (0, -1, 0))
    if m.far:
        for a, b in zip(c, c[1:] + c[:1]): m.quad(add(a, (0, -.1, 0)), add(b, (0, -.1, 0)), b, a, dim(TILE, .7), "roof-tile", ((a[0] + b[0]) / 2, 0, (a[2] + b[2]) / 2))
        for x, z in ((-4.2, 1.4), (4.8, -1.2)): m.box((x - .4, 14.6, z - .55), (x + .4, 16.8, z + .55), P, "paint", skip="y")
        return
    for a, b in zip(c, c[1:] + c[:1]):
        d = norm(sub(b, a)); o = norm((a[0] + b[0], 0, a[2] + b[2])); m.tube([add(add(a, mul(o, .0)), (0, -.02, 0)), add(b, (0, -.02, 0))], .075, m.q(4, 7, 12), (.45, .30, .20), "metalwork"); L = length(sub(b, a)); k = round(L / m.q(1, 3.0, .6))
        for i in range(k): p = lerp(a, b, (i + .5) / k); m.bar(add(add(p, mul(o, -.06)), (0, -.13, 0)), add(add(p, mul(o, -.50)), (0, -.13, 0)), .11, .15, dim(SOF, .75), "shutters", caps=m.hi)
    for a, b in ((c[0], r[0]), (c[3], r[0]), (c[1], r[1]), (c[2], r[1]), (r[0], r[1])):                                        # half-round caps, lapped
        L = length(sub(b, a)); k = max(1, round(L / m.q(1, 2.8, .4))); d = norm(sub(b, a))
        for i in range(k): p, q = lerp(a, b, i / k), lerp(a, b, (i + 1.12) / k if i < k - 1 else 1); m.cyl(add(p, (0, .03, 0)), add(q, (0, .0, 0)), .135, .105, n=m.q(3, 5, 12), col=dim(TILE, .88 + .26 * rnd(i, int(L * 9), int(a[0]))), mat="roof-tile", caps=(True, False))
    for x, z in ((-4.2, 1.4), (4.8, -1.2)):
        m.box((x - .4, 14.7, z - .55), (x + .4, 16.45, z + .55), P, "paint", skip="yY"); m.box((x - .48, 16.36, z - .63), (x + .48, 16.5, z + .63), STONE, "stonework", bevel=.03); m.box((x - .5, 15.05, z - .65), (x + .5, 15.35, z + .65), LEAD, "metalwork") if False else None
        for q in (-.28, .28): m.lathe([(.14, 0), (.12, .28), (.15, .3)], m.q(4, 7, 14), TILE, "roof-tile", at=(x, 16.5, z + q)); m.lathe([(0, .25), (.12, .25)], m.q(4, 7, 14), IRON, "plain", at=(x, 16.5, z + q))
