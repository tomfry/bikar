"""Aircraft and the cable car: five hot-air balloons, the airship, the cabin that hangs from the rope."""
import math
from vehicles_lib import *

AIR = os.path.join(BASE, 'aircraft')
R_AIR = [(-40, 1.0), (-39.6, 1.75), (-38.6, 2.75), (-37, 3.7), (-35, 4.6), (-32, 5.75), (-28, 7.0), (-23, 8.25), (-17, 9.3), (-10, 9.9), (-2, 10.05), (6, 9.75), (13, 9.05), (20, 7.85), (26, 6.45), (31, 5.0), (35, 3.55), (38, 2.2), (39.5, 1.25), (40, .0)]


# --- The balloons ---
def balloon(m, look, D):
    """29 m tall, D across. look: stripes, zigzag or bands."""
    S = m.n(12, 24, 24); sub = m.n(1, 2, 5); W = D / 2; top, mouth = 29.0, 6.0
    prof = [(6.0, 1.70), (7.0, 2.12), (8.5, 2.98), (10.5, 4.25), (12.5, 5.55), (14.5, 6.78), (16.5, 7.82), (18.5, 8.55), (20.5, 8.83), (22.5, 8.60), (24.5, 7.80), (26.2, 6.45), (27.5, 4.75), (28.4, 2.95), (28.85, 1.45), (29.0, 0)]
    k = W / 8.83; rad = lambda y: curve([(a, b * (1 + (k - 1) * smooth((a - 6) / 8))) for a, b in prof], y)
    arc = [0]; yy = np.linspace(mouth, top, 400)
    for a, b in zip(yy, yy[1:]): arc.append(arc[-1] + math.hypot(b - a, rad(b) - rad(a)))
    at = lambda u: float(np.interp(u * arc[-1], arc, yy)); inv = lambda y: float(np.interp(y, yy, arc)) / arc[-1]
    # Rows of cloth, bent into zigzags where a band's edge runs: (height, how far it zigzags)
    edges = {'stripes': [], 'zigzag': [(17.6, 1.0), (20.0, 1.0)], 'bands': [(11.2, .8), (13.6, .8), (15.2, .8), (18.4, .8), (20.0, .8), (23.0, .8), (24.7, .8)]}[look]
    skirt = 7.15; crown = 27.9; fixed = sorted([mouth, skirt, crown, top] + [e[0] for e in edges]); rows = [(mouth, 0., -1)]
    step = m.n(.125, .058, .030)
    for a, b in zip(fixed, fixed[1:]):
        n = max(1, round((inv(b) - inv(a)) / step)); amp = lambda y: dict(edges).get(y, 0.)
        for i in range(1, n + 1): t = i / n; rows.append((at(lerp(inv(a), inv(b), t)), lerp(amp(a), amp(b), t), sum(1 for e in edges if e[0] <= a + 1e-6)))
    per = 2 if S == 24 else 1; tri = lambda j: 1 - 2 * abs((j / (sub * per)) % 2 - 1) if look != 'stripes' else 0.
    def P(y, a, j, bulge=True):
        y = min(max(y + a * tri(j), mouth), top); f = (j % sub) / sub; b = .022 * 4 * f * (1 - f) * smooth((y - 7) / 5) * smooth((28.6 - y) / 2); r = rad(y) * (1 + b) / (1.022 if sub > 1 else 1)
        t = 2 * math.pi * j / (S * sub); return V(r * math.sin(t), y, -r * math.cos(t))
    n = S * sub; G = [[P(y, a, j) for j in range(n)] for y, a, _ in rows]; yr = [r[0] for r in rows]
    def mat(i, j):
        g = j // sub; y = yr[i]; q = rows[i + 1][2]
        if look == 'stripes': return 'accent' if y < skirt - .01 or y >= crown - .01 else ('paint' if (g // m.n(1, 2, 2)) % 2 else 'accent') if y >= skirt else 'paint'
        if look == 'zigzag': return 'paint-band' if y < skirt - .01 or q == 1 else 'paint'
        if y < skirt - .01: return 'paint-band'
        return 'paint-band' if q in (0, 7) else 'accent' if q in (1, 3, 5) and False else ('paint', 'accent')[q in (1, 3, 5, 6) and q != 6 or q == 6]
    k0 = len(m.F); m.grid(G, mat, lambda i, j: '#ffffff', closed_v=True, crease=60, flip=True)
    if m.far:     # a round thing's own normals, so few sides still shade round
        for f in m.F[k0:]: f[2] = [tuple(unit(V(p[0], -math.hypot(p[0], p[2]) * (rad(min(p[1] + .1, top)) - rad(max(p[1] - .1, mouth))) / .2, p[2]) if p[1] < 28.9 else Y)) for p in f[1]]
    # The inside, seen up through the mouth; the hem, load tapes, seams between the panels.
    ins = [i for i in range(len(rows)) if yr[i] < 12.5 or (i % 2 == 0 and yr[i] < 21)]
    if not m.far: m.grid([[p - unit(p * V(1, 0, 1)) * (.05 + .03 * (yr[i] > 7)) for p in G[i][::sub]] for i in ins], 'plain', lambda i, j: '#8d8478' if i else '#5a544c', closed_v=True, crease=60, flip=False, ao=.4)
    else: m.piece([p * V(1, 1, 1) for p in G[0]], [list(range(n))], 'plain', '#3a352f', flip=True)
    if not m.far:
        for g in range(S):
            j = g * sub; t = 2 * math.pi * g / S; o = V(math.sin(t), 0, -math.cos(t)); idx = list(range(0, len(rows) - 1, m.n(1, 1, 1)))
            m.ribbon([G[i][j] for i in idx], [unit(np.cross(G[min(i + 1, len(G) - 1)][j] - G[max(i - 1, 0)][j], V(o[2], 0, -o[0]))) * (1 if unit(np.cross(G[min(i + 1, len(G) - 1)][j] - G[max(i - 1, 0)][j], V(o[2], 0, -o[0]))) @ o > -.2 and True else -1) for i in idx], .05, 'plain', '#2c2a28', off=.012)
        m.tube([P(mouth, 0, j) for j in range(n)], .035, 4, 'plain', '#2c2a28', closed=True); m.tube([P(skirt, 0, j) for j in range(n)], .022, 3, 'plain', '#2c2a28', closed=True); m.lathe([(0, .28), (.06, .28), (.08, 0)], 16, 'plain', '#54585e', at=(0, top - .03, 0), flip=False)
        vent = [P(crown, 0, j) for j in range(n)]; m.tube(vent, .03, 3, 'plain', '#2c2a28', closed=True)
    # The basket: woven wicker round a rounded square, on skids, a padded leather rim.
    B, H0, H1 = 1.40, .14, 1.62; nb, nr = m.n(8, 48, 112), m.n(1, 9, 26); foot = lambda s: .93 + .07 * s
    pq = 4 * (2 * B - .5) + 2 * math.pi * .25
    def square(u, half, r):
        L_ = 2 * (half - r); c = math.pi * r / 2; q = (u % 1) * 4; side, f = int(q) % 4, (q % 1) * (L_ + c)
        if f < L_: p = V(-half + r + f, 0, -half)
        else: a = (f - L_) / r; p = V(half - r + r * math.sin(a), 0, -half + r - r * math.cos(a))
        return rot(Y, -90 * side) @ p
    ring = lambda y, half, n_, r=.25: [square(j / n_ + (.0 if not m.far else (half - r) / (4 * (2 * (half - r) + math.pi * r / 2)) * 0), half, r) + V(0, y, 0) for j in range(n_)]
    if m.far: m.grid([ring(0, B * .92, 8), ring(H1, B, 8)], 'wicker', '#a37a45', closed_v=True, crease=30, flip=True)
    else:
        G2 = []
        for i in range(nr * 1 + 1):
            t = i / nr; q = ring(lerp(H0, H1, t), B * foot(t), nb); G2.append([p + unit(p * V(1, 0, 1)) * (.016 if (i + j) % 2 else -.002) for j, p in enumerate(q)])
        m.grid(G2, 'wicker', lambda i, j: tuple(V(hexc('#ad8450')) * (1 + .07 * math.sin(i * 2.4) + .05 * math.sin(i * 5.1 + j * 1.7))), closed_v=True, crease=75, flip=True)
        inn = [ring(H1, B - .10, 24), ring(H0 + .10, B * .93 - .10, 24)]; m.grid(inn, 'wicker', '#7d5a32', closed_v=True, crease=40, flip=True)
        for y in (.44, .98): m.tube(ring(y, B * foot((y - H0) / (H1 - H0)) + .035, 32), .028, 5, 'wicker', '#6b4a28', closed=True)
    m.piece([p * V(1, 1, 1) for p in ring(H0 + .12, B * .92, m.n(8, 24, 24))], [list(range(m.n(8, 24, 24)))], 'wicker', '#6e5230', flip=True) if True else None
    m.piece(ring(H0, B * .93, m.n(8, 24, 24)), [list(range(m.n(8, 24, 24)))], 'wicker', '#4e3a22', flip=False)
    if not m.far:
        m.tube(ring(H1 + .02, B - .035, 40), .085, m.n(5, 8, 12), 'plain', '#4b2f22', closed=True); m.tube(ring(H0 + .04, B * .93 + .01, 40), .055, 6, 'plain', '#3a2820', closed=True)
        for x in (-.85, -.28, .28, .85): m.box((x, .055, 0), (.10, .11, 2.55), 'wicker', '#8a6a44', bevel=.015)
        for a in range(4):
            with m.at((0, 0, 0), rot(Y, 90 * a)):
                for x in (-.62, .62): m.tube([(x - .11, .78, -B - .02), (x - .10, .72, -B - .07), (x + .10, .72, -B - .07), (x + .11, .78, -B - .02)], .014, 5, 'plain', '#d8cfb4')
                m.box((0, .62, -B * .97 - .045), (.26, .16, .03), 'plain', '#4b2f22', bevel=.012)    # a step let into the side
                m.lathe([(0, .0), (0, .15), (.95, .15), (1.06, .09), (1.10, .05), (1.16, .05), (1.17, 0)], 12, 'plain', '#b3b7bb', at=(-1.03, H0 + .12, -1.03), flip=False, crease=40)
                m.tube([(-1.03 - .152 * math.cos(t), .75, -1.03 - .152 * math.sin(t)) for t in np.linspace(0, 2 * math.pi, 13)[:-1]], .012, 4, 'plain', '#2c2a28', closed=True)
    # The padded uprights, the frame and its burners, the wires to the mouth.
    fy, fh = 3.86, .62
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.tube([(sx * (B - .10), H1 - .1, sz * (B - .10)), (sx * (B - .22), H1 + .9, sz * (B - .22)), (sx * fh, fy, sz * fh)], .055 if not m.far else .06, m.n(3, 8, 12), 'plain', '#4b2f22')
            for d in ((0, 1, 2) if not m.far else (1,)):
                a = math.atan2(sx, -sz) + (d - 1) * math.pi / 6; e = V(1.70 * math.sin(a), mouth + .02, -1.70 * math.cos(a)); m.tube([(sx * fh, fy, sz * fh), e], .011 if not m.far else .02, 3, 'plain', '#3a3d42', caps=False, cast=False)
                if not m.far: m.box(lerp(V(sx * fh, fy, sz * fh), e, .06), (.035, .06, .02), 'plain', '#b3b7bb')
    fr = [(-fh, fy, -fh), (fh, fy, -fh), (fh, fy, fh), (-fh, fy, fh)]; m.tube(fr, .035, m.n(3, 7, 10), 'plain', '#9ea2a8', closed=True)
    if m.far: m.box((0, fy + .1, 0), (.7, .55, .35), 'plain', '#8b9097')
    else:
        m.tube([(-fh, fy, 0), (fh, fy, 0)], .03, 7, 'plain', '#9ea2a8')
        for x in (-.27, .27):
            m.lathe([(-.26, .0), (-.26, .11), (-.10, .13), (-.08, .17), (.0, .20), (.42, .21), (.44, .22), (.46, .21), (.44, .19), (.06, .17), (.06, 0)], m.n(6, 12, 24), 'plain', lambda i, j: '#6d7278' if i < 3 else '#c2c5c9' if i < 8 else '#3a352f', at=(x, fy + .10, 0), flip=False, crease=35)
            nc = m.n(0, 28, 90); m.tube([V(x + .245 * math.cos(t), fy + .14 + .30 * t / (2 * math.pi * 3), .245 * math.sin(t)) for t in np.linspace(0, 2 * math.pi * 3, nc)], .017, 3, 'plain', '#b98a5a', cast=False)
            m.tube(bez([(x, fy - .16, 0), (x, fy - .75, .1), (x * 2.2, fy - .9, x), (x * 3.4, H1 + .5, 1.0 * (1 if x > 0 else -1)), (x * 3.9, H1 - .1, 1.03 * (1 if x > 0 else -1))], 10), .018, 5, 'plain', '#1f1f21'); m.tube([(x, fy - .12, .12), (x + .02, fy - .12, .30)], .014, 5, 'plain', '#b02a20')
    def fade(p, n_, c, mt):
        c = V(c)
        if mt in ('paint', 'accent', 'paint-band') and p[1] < 9: return c * lerp(.86, 1, smooth((p[1] - 6) / 3))
        return c
    m.after = lambda: m.tone(fade)
    return dict(reach=1.2, strength=.6)


# --- The airship ---
def airship(m):
    CREAM, SEAM, RED, C = '#ece9e2', '#c4bfb4', '#c84030', V(0, 13.35, 0); R = lambda z: curve(R_AIR, z); src = os.path.join(AIR, 'airship' + ('.far', '', '.hi')[m.level] + '.obj'); orig = os.path.join(HERE, 'airship-parts' + ('.far', '', '.hi')[m.level] + '.obj')
    def keep(p, mat, part):
        if part or mat != 'envelope': return True
        c = sum(p) / len(p); return c[1] < 4.0 and -16 < c[2] < 4 and abs(c[0]) < 3.5 and math.hypot(c[0], c[1] - C[1]) > R(c[2]) - .02 and not all(abs(math.hypot(q[0], q[1] - C[1]) - R(q[2])) < .22 for q in p)
    if not os.path.exists(orig):
        k = M_(m.level); k.load(src, keep=keep); k.write('airship-parts', HERE, ["The gondola, its engines and the tail wheel of 'UNDERPOLY: Free Generic Airship' by UNDERPOLY Project (https://sketchfab.com/3d-models/underpoly-free-generic-airship-4e02f913150b4dbb8aefa40742f4fc33), CC BY 4.0, as adapt.py brought them in: read by vehicles_air.py."])
    m.load(orig); pre = len(m.F)
    n = m.n(16, 36, 72); zz = m.n([-40, -39, -36, -31, -24, -14, 0, 13, 24, 33, 38.5, 40], [-40, -39.6, -38.9, -37.6, -35.6, -33, -30, -26.5, -22.5, -18, -13, -8, -3, 2, 7, 12, 16.5, 21, 25, 28.5, 31.5, 34, 36.3, 38, 39.2, 40], None) or sorted({*np.linspace(-37, 37, 36), -40, -39.8, -39.4, -38.8, -38, 38, 38.8, 39.5, 40})
    def P(z, j, off=0.): a = 2 * math.pi * (j + .0) / n; s = (j % 2) * .02 if n == 36 else 0; r = R(z) * (1 + (.004 if n == 36 and j % 2 else .004 * (1 - abs((j % 3) - 1.5) / 1.5) if n == 72 else 0)) + off; return C + V(r * math.sin(a), r * math.cos(a), z)
    m.grid([[P(z, j) for j in range(n)] for z in zz], 'envelope', lambda i, j: RED if i > 1 and zz[i] >= 37.9 else CREAM, closed_v=True, cap=(True, False), crease=80, flip=True)
    nrm = lambda z, a: unit(V(math.sin(a), math.cos(a), -(R(min(z + .2, 40)) - R(max(z - .2, -40))) / .4))
    # Seams between the gores and round the panels; the red line along each flank, and the name.
    if not m.far:
        for j in range(0, n, 2 if n == 36 else 3):
            a = 2 * math.pi * j / n; z = [q for q in zz if -36.5 < q < 37]; m.ribbon([P(q, j) for q in z], [nrm(q, a) for q in z], .07, 'envelope', SEAM, off=.012, ao=.3)
        for z in (-31, -21, -11, -1, 9, 19, 29): m.ribbon([P(z, j) for j in range(n)], [nrm(z, 2 * math.pi * j / n) for j in range(n)], .06, 'envelope', SEAM, off=.016, closed=True, ao=.3)
        for j in range(0, n, 2 if n == 36 else 4):   # nose battens, laced to the mooring cone
            a = 2 * math.pi * j / n; z = [-39.7, -39.2, -38.4, -37.3, -36, -34.3]; m.tube([C + V(math.sin(a) * (R(q) + .04), math.cos(a) * (R(q) + .04), q) for q in z], [.11, .11, .10, .09, .07, .04], 3, 'envelope', '#d8d3c8', cast=False)
        m.lathe([(-40.75, 0), (-40.75, .10), (-40.45, .16), (-40.4, .42), (-40.1, .95), (-39.85, 1.35), (-39.6, 1.72)], m.n(8, 24, 36), 'glass', '#9b9da0', at=C, axis=Z, crease=30, flip=False)
    for s in (-1, 1):
        k = len(m.F); z = [q for q in (zz if m.far else np.linspace(-33, 21, 28)) if -34 < q < 25]
        if not m.far:
            m.ribbon([C + V(s * R(q), -1.9, q) for q in z], [V(s, 0, 0)] * len(z), .55, 'envelope', RED); m.lay(k, 'envelope', V(s, 0, 0), .045, 1.2); k = len(m.F)
            m.text('VELORA', C + V(s * 10.3, .75, -6.5), np.column_stack([-Z * s, Y, X * s]), 3.1, 'envelope', RED, weight=.17); m.lay(k, 'envelope', V(s, 0, 0), .04, .6)
        else: m.grid([[C + V(s * (R(q) + .03) * math.cos(b), (R(q) + .03) * math.sin(b), q) for b in (-.17, -.225)] for q in z], 'envelope', RED, flip=s > 0)
    # The tail's four fins, thick at the root, with their hinged rudders and elevators, posts and wires.
    out = [(5.0, 23.4, 33.6), (7.4, 27.0, 34.3), (9.6, 29.6, 34.9), (10.15, 30.5, 34.9), (10.36, 31.6, 34.7)]; hinge = lambda r: 33.4 + .13 * (r - 5)
    for q in range(4):
        with m.at(C, rot(Z, 90 * q)):
            lim = 10.35; G, E = [], []
            st = m.n(5, 7, 13); rr = [3.6, 5.0, 6.2, 7.4, 8.6, 9.5, 10.0, 10.25, 10.35] if not m.far else [3.6, 7.4, 9.7, 10.35]
            for r in rr:
                z0 = curve([(3.6, 23.0), (5, 24.2), (7.4, 26.6), (9.2, 28.4), (9.9, 29.4), (10.25, 30.4), (10.35, 31.2)], r); z1 = hinge(r); th = lerp(.36, .15, (r - 3.6) / 6.75) * (1 if r < 10.2 else .6 if r < 10.3 else .15); u = np.linspace(0, 1, st)
                sec = [(z0 + (z1 - z0) * t, th * (math.sqrt(max(t, 0)) * 1.0 if t < .25 else .5 + .5 * math.cos((t - .25) * 1.2)) * (2 if t < .25 else 1) * .5 * 2 * (.5 if t < .25 else 1) + .005) for t in u]
                G.append([V(h, r, z) for z, h in sec] + [V(-h, r, z) for z, h in sec[::-1]])
                z2 = curve([(3.6, 36.2), (5, 36.6), (8.5, 36.9), (9.8, 36.7), (10.2, 36.2), (10.35, 35.6)], r); hh = sec[-1][1]; E.append([V(hh * .92, r, z1 + .06), V(hh * .55, r, lerp(z1, z2, .55)), V(.02, r, z2), V(-.02, r, z2), V(-hh * .55, r, lerp(z1, z2, .55)), V(-hh * .92, r, z1 + .06)])
            m.grid(G, 'envelope', CREAM, closed_v=True, cap=(False, True), crease=50)
            E = E[1:] if not m.far else E; m.grid(E, 'envelope', RED, closed_v=True, cap=(True, True), crease=50)
            if m.far: continue
            for s in (-1, 1):
                for z, r0 in ((26.0, R(26)), (31.5, R(31.5))): b = 2 * s * .32; m.tube([(math.sin(b) * r0, math.cos(b) * r0, z), (s * .12, 8.9, 31.2)], .022, 3, 'gondola', '#6a6a6a', cast=False, caps=False)
                for r in (5.6, 7.3, 9.0): m.box((s * .17, r, hinge(r) + .03), (.09, .22, .30), 'gondola', '#7a7a7a', cast=False)
                m.ribbon([(s * (.20 if r < 8 else .16), r, lerp(curve([(5, 24.2), (9.2, 28.4)], r), hinge(r), .5)) for r in (5.6, 7.3, 9.0)], [X * s] * 3, .05, 'envelope', SEAM, off=.03) if False else None
    # Between the gondola and the hull: air scoops, a strobe, handling lines at the nose.
    if not m.far:
        for x in (-1.1, 1.1): m.tube(bez([(x, C[1] - R(-13) - .05, -12.6), (x, C[1] - R(-14) - .9, -13.6), (x * 1.1, C[1] - R(-15) + .1, -14.8)], 6), .22, 10, 'gondola', '#d8d3c8')
        for s in (-1, 1): m.tube(bez([C + V(s * .6, -1.6, -39.5), C + V(s * .9, -3.6, -39.4), C + V(s * .7, -6.0, -39.6)], 6), .035, 5, 'gondola', '#b9a77e', cast=False)
    def grime(p, n_, c, mt):
        if mt != 'envelope': return V(c)
        return V(c) * lerp(.90, 1, smooth((p[1] - 4) / 9)) * (1 - .03 * (math.sin(p[2] * 1.9 + 3 * math.sin(p[0])) > .6))
    m.after = lambda: m.tone(grime)
    return dict(reach=1.6, strength=.5)


# --- The cable car's cabin: it hangs from the rope at y 0 ---
def cabin(m):
    LIGHT, DARK, GL = '#f2f0eb', '#2c2f34', (.0979, .1835, .2691); q = m.n(2, 5, 8); HX, HZ, r = 1.30, 1.70, .42
    def ring(y, ins=0., rr=None):
        rr = max(.05, (rr or r) - ins * .5); hx, hz = HX - ins, HZ - ins; p = []
        for sx, sz, a0 in ((1, -1, 0), (1, 1, 90), (-1, 1, 180), (-1, -1, 270)):
            c = [V(sx * (hx - rr) + rr * math.sin(a), y, sz * (hz - rr) - rr * math.cos(a)) for a in (math.radians(a0 + 90 * i / (q - 1)) for i in range(q))]; t = [V(-math.cos(a), 0, -math.sin(a)) * .05 for a in (math.radians(a0), math.radians(a0 + 90))]
            p += ([c[0] + t[0]] if not m.far else []) + c + ([c[-1] - t[1]] if not m.far else [])
        return p
    n = len(ring(0)); g = lambda ys, mat, col, **k: m.grid([ring(y, i) for y, i in ys], mat, col, closed_v=True, crease=50, **k)
    g([(-6.90, .22), (-6.86, .10), (-6.74, .02), (-6.55, .0)] if not m.far else [(-6.90, .14), (-6.6, 0)], 'plain', DARK, cap=(True, False), flip=True)
    g([(-6.55, 0), (-6.45, .0), (-5.62, .0), (-5.60, .012)] if not m.far else [(-6.6, 0), (-5.60, 0)], 'paint', WHITE, flip=True)
    g([(-5.60, .012), (-5.12, .02), (-5.10, .03)] if not m.far else [(-5.60, 0), (-5.10, .02), (-5.10, .05)], 'plain', LIGHT, flip=True)
    g([(-5.10, .05), (-4.0, .13)] if not m.far else [(-5.10, .05), (-4.0, .13)], 'glow', GL, flip=True, ao=.4)
    g([(-4.02, .095), (-3.98, .085), (-3.80, .10), (-3.70, .17), (-3.62, .32), (-3.57, .62)] if not m.far else [(-4.0, .13), (-4.0, .09), (-3.80, .10), (-3.60, .40)], 'plain', LIGHT, cap=(False, True), flip=True)
    # Pillars between the panes: corners, and the doors on both sides.
    out = lambda y: lerp(.03, .105, (y + 5.10) / 1.10)
    def post(x, z, nx, nz, w, d=.05):
        a, b = V(x - nx * .03, -5.13, z - nz * .03), V(x - nx * .105, -3.97, z - nz * .105); t = V(nz, 0, nx) * w / 2; e = V(nx, 0, nz)
        m.piece([a - t - e * d, a + t - e * d, a + t, a - t, b - t - e * d, b + t - e * d, b + t, b - t], [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]], 'plain', LIGHT if w > .07 else DARK)
    for s in (-1, 1):
        for z in (-1.24, 1.24) + ((-.62, .62) if not m.far else (0,)): post(s * HX, z, s, 0, .09)
        for x in (-.84, .84) + ((0,) if not m.far else ()): post(x, s * HZ, 0, s, .09)
        if m.far: continue
        post(s * HX, 0, s, 0, .06, .045)
        # the two door leaves: gaps, kick rail, handles, the runner over them
        for z in (-.60, 0, .60): m.ribbon([(s * HX, -6.50, z), (s * HX, -5.60, z), (s * (HX - .02), -5.12, z)], [X * s] * 3, .018 if z else .03, 'plain', '#17181a', off=.004)
        m.box((s * (HX - .035), -3.90, 0), (.10, .08, 1.62), 'plain', '#8f9499', bevel=.015); m.box((s * (HX + .012), -6.50, 0), (.04, .05, 1.30), 'plain', '#8f9499', bevel=.01)
        for z in (-.10, .10): m.tube([(s * (HX - .01), -5.72, z), (s * (HX + .045), -5.72, z), (s * (HX + .045), -5.34, z), (s * (HX - .02), -5.34, z)], .012, 6, 'plain', '#b9bdc2')
        # ski racks either side of the doors
        for z in (-.98, .98):
            m.box((s * (HX + .07), -6.38, z), (.15, .10, .46), 'plain', DARK, bevel=.02)
            for y in (-5.80,): m.box((s * (HX + .015), y, z), (.03, .05, .46), 'plain', DARK); [m.box((s * (HX + .07), y, z + d), (.12, .045, .025), 'plain', DARK) for d in (-.2, -.1, 0, .1, .2)]
    if not m.far:
        for y, rr, c in ((-6.52, .035, '#17181a'), (-5.60, .016, '#b9bdc2'), (-5.115, .018, DARK)): m.tube([p for p in ring(y, 0 if y < -5.2 else .02)], rr, m.n(4, 5, 8), 'plain', c, closed=True)
        m.tube(ring(-3.985, .088), .016, 5, 'plain', DARK, closed=True)
        for s in (-1, 1): m.box((0, -5.36, s * (HZ - .012)), (.5, .26, .02), 'plain', DARK, bevel=.0); m.text('VELORA', (0, -5.36, s * (HZ + .001)), np.column_stack([X * s, Y, Z * s]), .12, 'plain', '#f2f0eb', w=.42)
        # inside: a bench each end, a grab pole, through the dark glass nothing else shows; on the roof a hatch and rails
        m.box((.62, -3.535, -.75), (.62, .06, .62), 'plain', '#d9d6cf', bevel=.02); [m.tube(rounded4([(s * .92, -3.62, -1.15), (s * .92, -3.40, -1.15), (s * .92, -3.40, 1.15), (s * .92, -3.62, 1.15)]), .018, 6, 'plain', '#8f9499') for s in (-1, 1)]
        m.box((-.62, -3.52, .75), (.40, .12, .55), 'plain', '#b9b6ae', bevel=.02)
    # The hanger: a bracket on the roof, a swept arm to one side, the damper, the carriage and its grip on the rope.
    st = '#4a4f56'
    if m.far: m.tube([(0, -3.62, 0), (.34, -2.9, 0), (.34, -.8, 0), (.05, -.10, 0)], .085, 4, 'plain', st); m.box((0, -.02, 0), (.30, .34, 1.5), 'plain', '#6d7278')
    else:
        for s in (-1, 1): m.prism([(-.32, 0), (.32, 0), (.13, .34), (-.13, .34)], -.02, .02, 'plain', st, axis=Z, at=(0, -3.59, s * .13), bevel=.006)
        m.box((0, -3.575, 0), (.80, .05, .55), 'plain', st, bevel=.015); m.lathe([(-.19, 0), (-.19, .07), (.19, .07), (.19, 0)], 14, 'plain', '#b9bdc2', at=(0, -3.34, 0), axis=Z, crease=40)
        arm = bez([(0, -3.36, 0), (.10, -3.05, 0), (.38, -2.75, 0), (.38, -1.9, 0), (.38, -1.0, 0), (.32, -.55, 0), (.07, -.34, 0)], m.n(5, 16, 26)); m.tube(arm, .085, m.n(4, 8, 14), 'plain', st, flat=1.6)
        for t in (.30, .68): p = arm[int(t * (len(arm) - 1))]; m.box(p, (.24, .10, .34), 'plain', '#5d636b', bevel=.02)
        for s in (-1, 1): m.tube([(.30, -2.35, s * .10), (.06, -3.32, s * .22)], [.022, .035], 7, 'plain', '#b9bdc2')
        m.box((.05, -.27, 0), (.20, .16, 1.35), 'plain', '#5d636b', bevel=.025)
        for z in (-.62, -.22, .22, .62):
            m.lathe([(-.05, .0), (-.05, .15), (-.035, .165), (-.012, .125), (.012, .125), (.035, .165), (.05, .15), (.05, 0)], m.n(6, 16, 24), 'plain', '#8f9499', at=(0, .125 - .04, z), axis=X, crease=35); [m.box((s * .075, -.05, z), (.022, .36, .10), 'plain', st, bevel=.006) for s in (-1, 1)]; m.tube([(-.10, .085, z), (.10, .085, z)], .022, 7, 'plain', '#c9ccd0')
        m.box((0, -.10, 0), (.15, .10, .22), 'plain', '#b98a2e', bevel=.015); m.tube([(.09, -.13, 0), (.26, -.10, 0), (.26, -.10, .24)], .025, 7, 'plain', '#c9ccd0')
    return dict(reach=.9, strength=.65, dirt=(-6.9, -6.3, '#5b564c', .3, ('plain',)))


def rounded4(p):
    from vehicles_land import rounded3
    return rounded3(p, .10, 3)
HERE = os.path.dirname(os.path.abspath(__file__)); from vehicles_lib import M as M_

BAL = lambda n, look, D: (AIR, balloon, [f"A hot-air balloon ({look}), 29 m tall, its basket on y 0."], {'look': look, 'D': D})
MODELS = {
    'balloon-1': BAL(1, 'stripes', 17.66), 'balloon-2': BAL(2, 'zigzag', 19.76), 'balloon-3': BAL(3, 'bands', 18.0), 'balloon-4': BAL(4, 'stripes', 17.66), 'balloon-5': BAL(5, 'zigzag', 19.76),
    'airship': (AIR, airship, ["The airship, 80 m long, her nose to the north (-z). The hull and tail are Bikar's own; the gondola, its engines and the tail wheel are adapted from 'UNDERPOLY: Free Generic Airship' by UNDERPOLY Project (https://sketchfab.com/3d-models/underpoly-free-generic-airship-4e02f913150b4dbb8aefa40742f4fc33), CC BY 4.0."], {}),
    'cable-car-cabin': (os.path.join(VELORA), cabin, ["The cable car's cabin: y 0 is the rope it hangs from; it travels along z."], {}),
}
