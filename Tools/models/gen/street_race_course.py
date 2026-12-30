"""The course's furniture: the gantry over a free ride's line, the crowd barriers and what stands behind the sponsors' boards,
the distance and climb boards and the fork's arrows (Content/Base/models/race), the post-and-rail fence and the solar farm's
tables (.../country), and the telegraph pole (.../street). Written by street_race.py. The ride lays the barriers, the boards
and the fence end to end along the road (RouteDressing.length): each is a length along +z from 0, drawn out to what it fills."""
from street_race_kit import *

STEEL, DARK, WHITE = '#a9aeb5', '#6f757d', '#f1f0ec'
BARRIER, BOARD, FENCE = 2.4, 5.8, 4.0         # as RouteDressing lays them


def feet(m, x, z=0, size=.34, mat='steel', col=STEEL):
    """A post's plate on the ground and its bolts."""
    m.box(mat, (x, .012, z), (size, .024, size), mul(col, .85), b=.006, skip='-y')
    if m.q:
        for i in (-1, 1):
            for j in (-1, 1):
                with m.at((x + i * size * .36, .024, z + j * size * .36)): m.lathe(mat, [(.02, 0), (.018, .016), (0, .018)], 6, mul(col, .7))


# ---------------------------------------------------------------- end to end along the road

def crowd_barrier(m):
    """A crowd barrier's frame, without its bars (the ride draws those): one bent tube with round top corners, a rail along
    the bottom and two flat feet across the line. There are thousands in a city's lap, so its tubes have three sides, shaded
    round: 56 triangles, fewer than square beams would take. `feet` is left out beside a power-up ring."""
    L, r = BARRIER, .14
    top = 1.08; e = .025
    side = lambda z, s: [(0, .16, z), (0, top - r, z)] + [(0, top - r + r * sin(a), z + s * r * (1 - cos(a))) for a in (pi / 4,)] + [(0, top, z + s * r)]
    pts = side(e, 1) + side(L - e, -1)[::-1]
    m.tube('plain', pts, .029, 3, STEEL, caps=False, up=(1, 0, 0))
    m.tube('plain', [(0, .2, e), (0, .2, L - e)], .026, 3, STEEL, caps=False)
    m.part('feet')
    for z in (L * .12, L * .88):                # a foot: a bar of flat steel, its ends on the ground, bowed up to the rail
        y = [(-.32, .012), (0, .2), (.32, .012)]
        for (x0, y0), (x1, y1) in zip(y, y[1:]):
            n = norm((-(y1 - y0), x1 - x0, 0)); w = .03
            q = [(x0, y0, z - w), (x0, y0, z + w), (x1, y1, z + w), (x1, y1, z - w)]
            m.poly('plain', q, DARK, n)


def sponsor_board(m):
    """What holds a sponsors' board up: the printed sheet (the ride's own, leaning back 12 cm in its 1.1 m) in an aluminium
    edge, its back, and raking struts pinned to the ground."""
    L, H, X = BOARD, 1.1, .12; alu = '#c3c7cc'
    lean = lambda y, out=0: (X * y / H + out, y)
    front = norm((-H, X, 0)); back = mulv(front, -1)
    def strip(y0, y1, z0, z1, out, col, n):
        a, b = lean(y0, out), lean(y1, out); m.poly('edge', [(*a, z0), (*a, z1), (*b, z1), (*b, z0)], col, n)
    strip(0, H, 0, L, .035, '#8e939a', back)
    T = lean(H)
    if m.q == 0: return
    m.poly('edge', [(T[0] - .012, H + .012, 0), (T[0] - .012, H + .012, L), (T[0] + .035, H + .012, L), (T[0] + .035, H + .012, 0)], alu, (0, 1, 0))
    for z, s in ((0, -1), (L, 1)):
        a, b = lean(0), lean(H + .012); m.poly('edge', [(a[0] - .012, a[1], z), (b[0] - .012, b[1], z), (b[0] + .035, b[1], z), (a[0] + .035, a[1], z)], alu, (0, 0, s))
    w = .03                                     # the edge, proud of the sheet
    strip(H - w, H + .012, 0, L, -.012, alu, front); strip(.0, w, 0, L, -.012, mul(alu, .8), front)
    strip(0, H, 0, w, -.0125, alu, front); strip(0, H, L - w, L, -.0125, alu, front)
    for z in (.7, L / 2, L - .7):
        m.beam('edge', (X * .8 + .05, H * .8, z), (.4, .03, z), .035, .035, mul(alu, .85), up=(0, 0, 1))
        m.beam('edge', (.04, .03, z), (.42, .03, z), .05, .03, mul(alu, .8)); m.box('plain', (.27, .1, z), (.24, .13, .42), '#7c6f55', b=.05)


def post(m, z, h=1.18, w=.15):
    c = '#8a6a48'; b = .02
    if m.q == 0:                               # four sides, coming to a slope on top the rain runs off
        m.box('oak', (.0, (h - .5) / 2, z), (w, h + .5, w), c, skip='-y'); return
    m.box('oak', (0, (h - .5) / 2, z), (w, h + .5, w), c, b=b, skip='-y +y', vary=.06)
    a = w / 2; q = [(-a + b, h, z - a + b), (-a + b, h, z + a - b), (a - b, h, z + a - b), (a - b, h, z - a + b)]; t = (0, h + .05, z)
    for i in range(4): m.poly('oak', [q[i], q[(i + 1) % 4], t], mul(c, 1.12))


def fence(m):
    """A length of post-and-rail fence: its rails and a post at each end (`post-a` at 0, `post-b` at 4 m: the ride leaves out the
    one the last length's stands for). Two rails, each a cleft pole flattened on the face nailed to the posts."""
    m.shade(foot(.5, .66, -.1)); L = FENCE; R = m.rng; c = '#93724e'
    for y in (.55, 1.0):
        if m.q == 0: m.beam('oak', (-.07, y, 0), (-.07, y, L), .05, .12, c, ends=False); continue
        k = m.n(1, 3, 8); n = m.n(4, 5, 10); pts = []; rs = []
        for i in range(k + 1):
            t = i / k; e = 0 if i in (0, k) else 1; pts.append((-.095 + e * R.uniform(-.012, .012), y + e * R.uniform(-.018, .012), t * L)); rs.append(.062 * (1 + e * R.uniform(-.12, .12)))
        m.tube('oak', pts, rs, n, [mul(c, R.uniform(.9, 1.08)) for _ in pts], caps=False, flat=1.15)
        if m.q == 2:
            for z in (.0, L):
                for d in (-.03, .03):
                    with m.at((-.165, y + d, z), roll=90): m.lathe('plain', [(.008, 0), (.006, .006), (0, .007)], 6, '#55524c')
    m.part('post-a'); post(m, 0)
    m.part('post-b'); post(m, L)


def solar_table(m):
    """A table of a solar farm: twelve panels in aluminium frames on two rails and a pair of legs, tilted to the sun. Its low
    edge is at -x, 5.2 m along z."""
    lo, hi = (-1.6, 1.2), (1.6, 2.5); W = 2.6; d = norm((hi[0] - lo[0], hi[1] - lo[1], 0)); up = (-d[1], d[0], 0); ln = math.hypot(hi[0] - lo[0], hi[1] - lo[1])
    P = lambda u, z, o=0: add(add((lo[0], lo[1], z), mulv(d, u * ln)), mulv(up, o))
    alu = '#c4c8cc'
    def sheet(u0, u1, z0, z1, o, col, n, mat='plain'): m.poly(mat, [P(u0, z0, o), P(u0, z1, o), P(u1, z1, o), P(u1, z0, o)], col, n)
    sheet(0, 1, -W, W, -.04, '#7d8186', mulv(up, -1))
    if m.q == 0:
        sheet(0, 1, -W, W, 0, '#24355c', up); m.box('plain', (0, .8, 0), (.14, 2.2, .14), '#a5a9ae', skip='-y +y'); return
    sheet(0, 1, -W, W, 0, alu, up)
    m.poly('plain', [P(0, -W), P(0, W), P(0, W, -.04), P(0, -W, -.04)], alu, mulv(d, -1)); m.poly('plain', [P(1, -W), P(1, W), P(1, W, -.04), P(1, -W, -.04)], alu, d)
    for s in (-1, 1): m.poly('plain', [P(0, s * W), P(1, s * W), P(1, s * W, -.04), P(0, s * W, -.04)], alu, (0, 0, s))
    R, C = 2, 6; g = .016
    for i in range(R):
        for j in range(C):
            u0, u1 = i / R + g / ln * 1.2, (i + 1) / R - g / ln * 1.2; z0, z1 = -W + 2 * W * j / C + g, -W + 2 * W * (j + 1) / C - g; c = mul('#1d2c52', m.rng.uniform(.9, 1.12))
            m.poly('plain', [P(u0, z0, .004), P(u0, z1, .004), P(u1, z1, .004), P(u1, z0, .004)], [mul(c, .85), mul(c, .85), mul(c, 1.25), mul(c, 1.25)], up)
            for k in range(1, m.n(0, 3, 6)):       # the cells' silver lines
                t = u0 + (u1 - u0) * k / m.n(1, 3, 6); m.poly('plain', [P(t - .0015, z0, .007), P(t - .0015, z1, .007), P(t + .0015, z1, .007), P(t + .0015, z0, .007)], '#7f8fae', up)
            t = (z0 + z1) / 2; m.poly('plain', [P(u0, t - .005, .007), P(u0, t + .005, .007), P(u1, t + .005, .007), P(u1, t - .005, .007)], '#7f8fae', up)
    for u in (.22, .78): m.beam('steel', P(u, -W + .15, -.09), P(u, W - .15, -.09), .06, .09, '#a5a9ae', up=up)
    for z in (-1.5, 1.5):
        f, b = P(.22, z, -.13), P(.78, z, -.13); m.beam('steel', P(.08, z, -.17), P(.92, z, -.17), .07, .08, '#9da1a7', up=up)
        for q in (f, b): m.beam('steel', (q[0], -.35, z), (q[0], q[1], z), .08, .08, '#a5a9ae', up=(1, 0, 0), ends=False)
        m.beam('steel', (f[0], .45, z), (b[0], b[1] - .25, z), .04, .04, '#959aa0', up=(0, 0, 1), ends=False)


def telegraph_pole(m):
    """A telegraph pole: a tapered trunk, dark at its foot, an arm across its top (along x) on two flat braces, a china insulator
    for each of its two wires (at x 0.75 either side, their tops at 7.45 m), a lead cap, its number plate and a danger band."""
    m.shade(lambda p, n, k: .62 + .38 * max(0, min(1, (p[1] + .2) / 1.6)) ** .6 if k == 'oak' else 1); c, d = '#7d6a55', '#6b5a48'
    n = m.n(5, 10, 18); Y = 7.32
    m.lathe('oak', [(.165, -.4), (.16, 0), (.15, 2.6), (.135, 5.4), (.118, 8.0)] if m.q else [(.165, -.4), (.118, 8.0)], n, [mul(c, .8), c, mul(c, 1.05), mul(c, 1.1), mul(c, 1.12)] if m.q else c)
    m.box('oak', (0, Y, -.13 if m.q else 0), (1.9, .11, .1), d, b=.01, skip='' if m.q else '-x +x')
    if m.q == 0: return
    m.lathe('steel', [(.135, 7.97), (.138, 8.02), (.07, 8.07), (0, 8.09)], n, '#7b8087')
    for s in (-1, 1):
        m.beam('steel', (s * .62, Y - .05, -.17), (s * .02, 6.72, -.14), .035, .008, '#7b7f84', up=(0, 0, 1))
        x = s * .75; m.tube('steel', [(x, Y - .08, -.13), (x, Y + .06, -.13)], .011, 5, '#6d7176')
        w = '#e9e7df'
        with m.at((x, 0, -.13)): m.lathe('plain', [(.02, 7.36), (.044, 7.365), (.047, 7.4), (.03, 7.415), (.036, 7.43), (.034, 7.455), (0, 7.47)], m.n(5, 9, 18), w)
    for y in (7.2, 7.44): m.box('steel', (0, y, -.185), (.03, .03, .012), '#6d7176')
    with m.at((0, 1.75, 0)): m.box('plain', (0, 0, -.158), (.1, .14, .008), '#e8e6dd'); m.box('plain', (0, .03, -.163), (.06, .02, .002), '#2c2d30'); m.box('plain', (0, -.02, -.163), (.07, .03, .002), '#2c2d30')
    for i in range(6):                      # the climber's steps, from out of reach up
        s = 1 if i % 2 else -1; y = 3.4 + .55 * i; m.tube('steel', [(s * .1, y, 0), (s * .3, y, 0), (s * .3, y + .035, 0)], .01, 4, '#6d7176')


# ---------------------------------------------------------------- boards on their own legs

def framed(m, w, h, y, depth, face, edge, r=.05):
    """A board's case about (0, y, 0), its front at -depth, where the ride's own words go."""
    if m.q == 0: m.box('case', (0, y, -depth / 2), (w, h, depth), edge); return
    with m.at((0, y, 0)):
        o = rounded(w, h, r, m.n(1, 3, 6)); m.plate('case', o, -depth, 0, edge, back=False)
        m.poly2('case', [(x, yy, -depth) for x, yy in o[::-1]], face, (0, 0, -1))


def distance_marker(m):
    """The board a distance goes on: 2.6 m by 1.08 on two legs, the road's number at the riders' eye height."""
    m.shade(foot(.4, .7, -.1)); y = 1.8
    framed(m, 2.74, 1.22, y, .07, '#0d0c14', '#3a3d46')
    for s in (-1, 1):
        x = s * .7
        if m.q == 0: m.box('steel', (x, .7, .05), (.08, 2.3, .06), STEEL, skip='-y +y'); continue
        m.tube('steel', [(x, -.9, .045), (x, 2.3, .045)], .038, m.n(4, 8, 14), STEEL); feet(m, x, .045, .24)
        for yy in (1.42, 2.18): m.box('steel', (x, yy, .02), (.13, .05, .1), mul(STEEL, .85), b=.006)
        m.beam('steel', (x, 1.1, .05), (x, .02, .62), .035, .035, mul(STEEL, .92), up=(1, 0, 0)); m.box('steel', (x, .01, .62), (.14, .02, .14), mul(STEEL, .8), skip='-y')


def climb_board(m):
    """The board before a climb: 7 m by 1.82 across a frame of truss, two masts of it and a beam along the top and bottom."""
    m.shade(foot(.6, .7, -.1)); y, w, h = 3.4, 7.0, 1.82
    framed(m, w + .16, h + .16, y, .08, '#0d0c14', '#3a3d46', .06)
    # Its back, which a road alongside sees: a low sun in the menus' colours, barred, on a night blue, over three stripes.
    W, H, z = w / 2, h / 2, .006
    def flat(p, c, k=0): m.poly2('plain', [(a, y + b, z + .004 * k) for a, b in p], c, (0, 0, 1))
    flat([(-W, -H), (W, -H), (W, H), (-W, H)], '#221a52')
    for i, c in enumerate(('#ff2e88', '#ff6b5a', '#ffb52e')): flat([(-W, -H + .1 * i), (W, -H + .1 * i), (W, -H + .1 * i + .1), (-W, -H + .1 * i + .1)], c, 1)
    R, foot_ = .92, -H + .42; half = lambda t: R * math.sqrt(max(0, 1 - t * t))
    for a, b, c in ((0, .13, '#ff2e88'), (.2, .36, '#ff5f66'), (.42, .60, '#ff8a4a'), (.65, 1, '#ffc23e')):
        n = 1 if m.q == 0 else m.n(1, 2, 4) * (3 if b == 1 else 1); t = [a + (b - a) * i / n for i in range(n + 1)]
        flat([(half(q), foot_ + R * q) for q in t] + [(-half(q), foot_ + R * q) for q in t[::-1] if q < 1 or m.q == 0], c, 1)
    for s in (-1, 1):
        x = s * 2.25
        if m.q == 0: m.box('steel', (x, 1.75, .17), (.24, 4.9, .24), mul(STEEL, .8), skip='-y +y -z'); continue
        truss(m, (x, -1.1, .17), (x, 4.42, .17), .24, 11)
        m.box('steel', (x, .015, .17), (.62, .03, .62), mul(STEEL, .8), b=.006, skip='-y')
        m.beam('steel', (x, 2.2, .28), (x, .03, 1.35), .05, .05, mul(STEEL, .92), up=(1, 0, 0)); m.box('steel', (x, .015, 1.35), (.3, .03, .3), mul(STEEL, .8), skip='-y')
        for k in (0, 1): m.box('plain', (x, .1 + .13 * k, .72 + .1 * k), (.46, .13, .3), mul('#2f3136', 1 + .15 * k), b=.025)
    if m.q:
        for yy in (y - h / 2 + .12, y + h / 2 - .12): m.beam('steel', (-w / 2 + .1, yy, .03), (w / 2 - .1, yy, .03), .05, .05, mul(STEEL, .9))


def truss(m, a, b, w, bays, mat='steel', col='#b4b8be', r=.022, lace=None):
    """A length of square stage truss from a to b, w across: four tubes and the zigzag between them, each bay crossed once a side."""
    f = norm(sub(b, a)); u = (0, 0, 1) if abs(f[2]) < .9 else (1, 0, 0); v = cross(f, u); h = w / 2 - r
    C = [add(mulv(u, i * h), mulv(v, j * h)) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))]; n = m.n(3, 6, 10)
    for c in C: m.tube(mat, [add(a, c), add(b, c)], r, n, col, caps=m.q == 2)
    for k in range(bays):
        p, q = add(a, mulv(sub(b, a), k / bays)), add(a, mulv(sub(b, a), (k + 1) / bays))
        for i in range(4):
            j = (i + 1) % 4; s, e = (i, j) if k % 2 else (j, i); m.tube(mat, [add(p, C[s]), add(q, C[e])], r * .5, 3 if m.q == 1 else 6, mul(col, .92), caps=False)


def fork_marker(m):
    """Between the two roads at a fork: a green board, an arrow each way, on two posts."""
    m.shade(foot(.4, .7, -.1)); green = '#0d5c3a'; y = 2.2; w, h = 3.0, .72; d = .035
    with m.at((0, y, 0)):
        o = rounded(w, h, .06, m.n(1, 3, 6)) if m.q else [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]; m.plate('case', o, -d, d, green, side='#a9adb1')
        for f in (-1, 1):
            z = f * (d + .004); n = (0, 0, f)
            def flat(p, c=WHITE, zz=z): m.poly2('plain', [(a, b, zz) for a, b in p], c, n)
            if m.q:
                i, j = rounded(w - .06, h - .06, .045, 3), rounded(w - .11, h - .11, .03, 3)
                for k in range(len(i)): e = (k + 1) % len(i); flat([i[k], i[e], j[e], j[k]])
            for s in (-1, 1):
                flat([(s * .28, -.055), (s * .86, -.055), (s * .86, .055), (s * .28, .055)]); flat([(s * .78, -.21), (s * 1.24, 0), (s * .78, .21)])
                if m.q: flat([(s * .78, -.21), (s * .86, 0), (s * .78, .21)], green, z + f * .002)
    for s in (-1, 1):
        x = s * 1.0
        if m.q == 0: m.box('steel', (x, .8, 0), (.07, 2.2, .06), '#8d9197', skip='-y +y'); continue
        m.tube('steel', [(x, -.9, 0), (x, 1.86, 0)], .036, m.n(4, 8, 14), '#9a9ea4'); feet(m, x, 0, .22)


# ---------------------------------------------------------------- the line's gantry

def line_gantry(m, cloth='#2c1768', ink='#140b30', says='START', stripes=('#ff2e88', '#ff6b5a', '#ffb52e')):
    """A free ride's line: a stage truss on two towers over the road, a printed banner hung under it with room for the
    route's name (which the ride writes; for a workout's rep, on black, its number in its zone's colour), three stripes along its
    foot in the menus' colours, chequers at both ends, and lamps on arms over it."""
    X, y0, y1 = 6.35, 3.725, 5.55; Y = 5.85
    m.shade(foot(.6, .7, -.1))
    if m.q == 0:
        for s in (-1, 1): m.box('steel', (s * X, 2.75, 0), (.36, 6.5, .36), '#8d9197', skip='-y')
        m.box('steel', (0, Y, 0), (2 * X, .36, .36), '#8d9197', skip='-x +x')
    else:
        for s in (-1, 1):
            truss(m, (s * X, .05, 0), (s * X, 6.02, 0), .36, m.n(1, 12, 12), r=.027)
            m.box('steel', (s * X, .025, 0), (1.05, .05, 1.1), '#5b5f66', b=.012, skip='-y')
            m.box('steel', (s * X, Y, 0), (.42, .42, .42), '#9ca1a8', b=.02); m.box('steel', (s * X, 6.05, 0), (.44, .04, .44), '#83888f', b=.01)
            for z in (-.38, .38): m.box('plain', (s * X, .14, z), (.8, .18, .22), '#2f3136', b=.03)
            for i, c in enumerate((WHITE, ink) * 3):        # a chequered sleeve round each tower's foot, for riders to see
                for z in (-1, 1): m.poly('frame', [(s * X + (i % 3 - 1.5) * .14, .4 + .3 * (i // 3) + .0, z * .2), (s * X + (i % 3 - .5) * .14, .4 + .3 * (i // 3), z * .2), (s * X + (i % 3 - .5) * .14, .7 + .3 * (i // 3), z * .2), (s * X + (i % 3 - 1.5) * .14, .7 + .3 * (i // 3), z * .2)], WHITE if (i + i // 3) % 2 else ink, (0, 0, z))
                for z in (-1, 1): m.poly('frame', [(s * X + z * .21, .4 + .3 * (i // 3), (i % 3 - 1.5) * .133), (s * X + z * .21, .4 + .3 * (i // 3), (i % 3 - .5) * .133), (s * X + z * .21, .7 + .3 * (i // 3), (i % 3 - .5) * .133), (s * X + z * .21, .7 + .3 * (i // 3), (i % 3 - 1.5) * .133)], WHITE if (i + i // 3) % 2 else ink, (z, 0, 0))
        truss(m, (-X + .2, Y, 0), (X - .2, Y, 0), .36, m.n(1, 24, 24), r=.027)
    # The banner.
    W = 5.6; N = m.n(1, 14, 28)
    sag = lambda x: .02 * sin(x * 2.4) * (1 if m.q else 0)          # the cloth breathes a little at its foot
    for f in (-1, 1):
        for i in range(N):
            a, b = -W + 2 * W * i / N, -W + 2 * W * (i + 1) / N
            rows = [(y0 + .11 * k, y0 + .11 * (k + 1), c) for k, c in enumerate(stripes)] + [(y0 + .11 * len(stripes), y1 - .06, cloth), (y1 - .06, y1, stripes[-1])]
            for p, q, c in rows: m.poly('frame', [(a, p, f * .02), (b, p, f * .02), (b, q, f * .02), (a, q, f * .02)], [mul(c, .86 + .1 * (p > 4)), mul(c, .86 + .1 * (p > 4)), c, c], (0, 0, f))
        z = f * .026; cols, rows_ = 5, 5; cw, ch = .3, (y1 - y0 - .45) / 5
        for s in (-1, 1):                       # chequers, thinning out towards the words
            for i in range(cols):
                for j in range(rows_):
                    if (i + j) % 2: continue
                    k = 1 if i < 3 else .62 if i == 3 else .34; cx, cy = s * (W - (i + .5) * cw - .1), y0 + .36 + (j + .5) * ch
                    if m.q == 0 and i > 3: continue
                    m.poly('frame', [(cx - cw / 2 * k, cy - ch / 2 * k, z), (cx + cw / 2 * k, cy - ch / 2 * k, z), (cx + cw / 2 * k, cy + ch / 2 * k, z), (cx - cw / 2 * k, cy + ch / 2 * k, z)], WHITE if i < 3 else stripes[4 - i], (0, 0, f))
    if m.q:
        for y in (y0, y1): m.tube('steel', [(-W - .05, y, 0), (W + .05, y, 0)], .028, m.n(4, 7, 12), '#9aa0a6')
        for i in range(12): x = -W + .2 + (2 * W - .4) * i / 11; m.tube('steel', [(x, y1, 0), (x, Y - .16, 0)], .009, 4, '#3a3d42', caps=False)
        for s in (-1, 1): m.tube('steel', [(s * W, y0, 0), (s * (X - .18), y0 - .12, 0)], .008, 4, '#3a3d42', caps=False); m.tube('steel', [(s * W, y1, 0), (s * (X - .18), y1 + .05, 0)], .008, 4, '#3a3d42', caps=False)
        for x in (-4, -1.35, 1.35, 4):              # lamps on short arms, facing down the banner
            for f in (-1, 1):
                m.tube('steel', [(x, Y + .16, f * .15), (x, Y + .34, f * .45), (x, Y + .3, f * .72)], .016, 5, '#3a3d42', caps=False)
                with m.at((x, Y + .24, f * .74), pitch=f * 32): m.box('steel', (0, 0, 0), (.34, .1, .16), '#2b2d32', b=.02); m.poly('glow-1.5', [(-.15, -.052, -.06), (.15, -.052, -.06), (.15, -.052, .06), (-.15, -.052, .06)], '#fff3d6', (0, -1, 0))
    m.part('words', (0, 0, 0))
    for f in (-1, 1): m.poly('plain', [(-1.9, 4.45, f * .034), (1.9, 4.45, f * .034), (1.9, 5.1, f * .034), (-1.9, 5.1, f * .034)], mix(WHITE, cloth, .4), (0, 0, f)) if m.q == 0 else m.text('plain', says, .72, .15, (0, 4.8), f * .034, WHITE, front=f > 0, widest=3.9)


ALL = (0, 1, 2)
COURSE = {
    'arch-line': ('race', 'Gantry, the line', line_gantry, ALL),
    'arch-effort': ('race', 'Gantry, a workout\'s rep', lambda m: line_gantry(m, '#15121f', '#0b0c0f', 'EFFORT'), ALL),
    'crowd-barrier': ('race', 'Crowd barrier\'s frame', crowd_barrier, (1,)),
    'sponsor-board': ('race', 'Sponsors\' board\'s frame', sponsor_board, ALL), 'distance-marker': ('race', 'Distance marker', distance_marker, ALL),
    'climb-board': ('race', 'Climb board', climb_board, ALL), 'fork-marker': ('race', 'Fork marker', fork_marker, ALL),
    'post-rail-fence': ('country', 'Post-and-rail fence, 4 m', fence, ALL), 'solar-table': ('country', 'Solar farm table', solar_table, ALL),
    'telegraph-pole': ('street', 'Telegraph pole', telegraph_pole, ALL),
}


def looks(look):
    # (All one steel, and the pictures the other arches and fences take: what's near is drawn together, a draw for each different one.)
    for a in ('arch-line', 'arch-effort', 'distance-marker', 'climb-board', 'fork-marker', 'solar-table', 'telegraph-pole'): look(a, 'steel', 'painted-metal', .7, .4, roughness=.4)
    for a in ('distance-marker', 'climb-board', 'fork-marker'): look(a, 'case', 'painted-metal', .7, .4, roughness=.4)
    look('sponsor-board', 'edge', 'painted-metal', .7, .4, roughness=.4)
    for a in ('arch-line', 'arch-effort'): look(a, 'frame', 'canvas', 1.2, .7)
    look('post-rail-fence', 'oak', 'timber-weathered', .9, 1, 'z'); look('telegraph-pole', 'oak', 'timber-weathered', .9)
