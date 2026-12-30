"""Vehicles on wheels: Velora's parked car, Mars's buggy and rovers, the Neon Quarter's parked bikes."""
import math
from vehicles_lib import *

LAND = os.path.join(BASE, 'vehicles')

CHROME, RUBBER, BLACK = '#c4c8cd', '#1c1c1e', '#141517'


# --- Velora's parked car: a rounded little two-door of the 1960s, round lamps and chrome bumpers ---
def car(m):
    HW, HL = .785, 1.70; WZ, WR, AR = 1.15, .29, .345
    # The body is one sheet of rings from the sills up over the shoulders to the waist, then the cabin's rings to the roof.
    # Its columns run from the middle of the nose (0) round the right side to the middle of the tail.
    arch = [WZ * -1 - AR * math.cos(math.radians(a)) for a in m.n((0, 50, 90, 130, 180), (0, 20, 40, 65, 90, 115, 140, 160, 180), (0, 13, 26, 39, 52, 65, 78, 90, 102, 115, 128, 141, 154, 167, 180))]
    mid = m.n([-.45, .24, .32], [-.70, -.55, -.30, 0, .24, .32, .55, .70], [-.74, -.66, -.52, -.36, -.18, 0, .14, .24, .32, .44, .58, .70])
    zs = arch + mid + [-z for z in arch[::-1]]
    nose = m.n([0, 34], [0, 14, 28, 41, 53], [0, 8, 16, 24, 32, 40, 48, 56])     # angles round the nose, short of the arch
    e = .62
    def ring(hw, hl):
        """The plan's outline at each column."""
        side = lambda z: hw * (1 - max(0, (abs(z) - .72) / (hl - .72)) ** 6) ** .35
        p = [(hw * math.sin(math.radians(a)) ** e if a else 0, -(.72 + (hl - .72) * math.cos(math.radians(a)) ** (1 / 1.35))) for a in nose]
        # the nose's columns keep to the same outline as the sides
        q = [(side(z), z) for z in zs]; n0 = [(side(z), z) for z in ()]
        lim = q[0][0]; p = [(x * lim / (hw * math.sin(math.radians(nose[-1] + 9)) ** e), z) for x, z in p]
        zn = q[0][1]; p = [(x, -(hl - (hl + zn) * (abs(x) / lim) ** 3.2)) for x, z in p]
        return p + q + [(x, -z) for x, z in p[::-1]]
    C = len(nose) * 2 + len(zs); o0 = ring(HW, HL); a0 = len(nose); a1 = a0 + len(arch); b0 = a1 + len(mid); b1 = b0 + len(arch)
    zc = [p[1] for p in o0]
    def bottom(j):
        z = zc[j]
        for w in (-WZ, WZ):
            d = AR * AR - (z - w) ** 2
            if abs(z - w) <= AR + 1e-6: return max(.245 + (.02 if abs(z) > 1.4 else 0), WR + math.sqrt(max(d, 0)) * 1.0)
        return .245 if abs(z) < 1.2 else curve([(1.45, .265), (1.70, .33)], abs(z))
    top = [curve([(-1.70, .715), (-1.45, .765), (-1.0, .81), (-.4, .845), (.5, .85), (1.1, .815), (1.5, .765), (1.70, .715)], z) for z in zc]
    bulge = [(0, .955), (.12, .975), (.4, 1.0), (.62, .998), (.85, .985), (1, .955)]
    rows = m.n([0, .5, 1], [0, .1, .28, .5, .72, .9, 1], [0, .06, .14, .28, .42, .56, .70, .82, .92, 1])
    G = []
    for t in rows:
        r = []
        for j in range(C):
            y = lerp(bottom(j), top[j], t); h = (y - .245) / (top[j] - .245); k = curve(bulge, h); x, z = o0[j]
            fl = 0
            if a0 <= j < a1 or b0 <= j < b1: fl = .018 * (1 - smooth(t * 3.2))                              # the arches' lips stand out a little
            nk = lerp(1, curve([(0, .965), (.3, 1.0), (.6, .99), (1, .945)], h), smooth((abs(z) - 1.1) / .6)); r.append(V(x * k + (fl if x > .3 else 0), y, z * nk))
        G.append(r)
    # The cabin's plan at the waist, column for column with the body's.
    wf, wr, ww = -.80, 1.36, .655
    def cab(s, front, rear, half):
        """The cabin's ring: `front` and `rear` its windscreen's and back window's middles, bowed, `half` its half width."""
        out = []; cz0, cz1 = front + .13 * s, rear - .17 * s
        n1 = a1                                      # columns up to the A pillar's foot
        side = m.n([.13, .55, .72], None)[0] if False else None
        for j in range(C):
            if j < a1: t = (o0[j][0] / o0[a1 - 1][0]) if j < a0 else lerp(o0[a0][0] / HW, 1, (j - a0) / (a1 - 1 - a0)); u = t * .985; x = half * u; z = front + (cz0 - front) * u ** 2.6
            elif j >= b0: q = C - 1 - j; t = (o0[q][0] / o0[a1 - 1][0]) if q < a0 else lerp(o0[a0][0] / HW, 1, (q - a0) / (a1 - 1 - a0)); u = t * .97; x = half * u; z = rear - (rear - cz1) * u ** 2.6
            else: t = (zc[j] - zc[a1 - 1]) / (zc[b0] - zc[a1 - 1]); z = lerp(cz0 + .03, cz1 - .03, t); x = half * (1 + .02 * math.sin(math.pi * t))
            out.append((x, z))
        return out
    waist = cab(1, wf, wr, ww); wy = [curve([(-.80, .90), (-.4, .885), (.6, .885), (1.36, .875)], p[1]) for p in waist]
    inner = m.n([.35], [.05, .16, .4, .7], [.025, .07, .16, .32, .52, .76])
    for t in inner:
        r = []
        for j in range(C):
            a, b = G[len(rows) - 1][j], V(waist[j][0], wy[j], waist[j][1]); h = math.sin(math.pi / 2 * t) ** .75
            out = .03 * math.sin(math.pi * min(1, t * 1.0)) * (1 if abs(zc[j]) > .8 else 0)
            q = a + (b - a) * t; q[1] = a[1] + (b[1] - a[1]) * h + out; r.append(q)
        G.append(r)
    G.append([V(p[0], y, p[1]) for p, y in zip(waist, wy)])
    body = len(G) - 1
    # up the cabin: the windows' feet, their heads, the gutter and the roof
    up = [(.02, .025), (.95, .955)] if m.far else [(.03, .03), (.35, .37), (.68, .71), (.93, .955)] if not m.hi else [(.03, .03), (.25, .27), (.48, .51), (.70, .73), (.93, .955)]
    lvl = [(t, h) for t, h in up] + ([(1.0, 1.0)] if m.far else [(.985, .995), (1.05, 1.035)])
    ytop = 1.335
    for t, h in lvl:
        c = cab(1, lerp(wf, -.30, t), lerp(wr, .80, t ** 1.15), lerp(ww, .545, t ** 1.2))
        G.append([V(p[0], lerp(wy[j], ytop + .02 * math.cos(p[0] * 2), h), p[1]) for j, p in enumerate(c)])
    c = G[-1]; mz = .27
    for s_, y in m.n([(.55, 1.45)], [(.88, 1.408), (.62, 1.448), (.3, 1.467)], [(.93, 1.395), (.80, 1.424), (.60, 1.449), (.38, 1.463), (.18, 1.469)]): G.append([V(p[0] * s_, y, mz + (p[2] - mz) * s_) for p in c])
    # Its windows: columns and rows of the cabin's rings left out, set back in rubber.
    w0 = body + 1; w1 = body + len(up)
    pillar = 2 if not m.far else 1; bz = [j for j in range(a1, b0) if abs(zc[j] - .24) < .01][0]
    wins = [(0, a1 - pillar)] + [(a1 - 1 if m.far else a1 - 1, bz), (bz + 1, b0 if not m.far else b0)] + [(b0 + pillar - (0 if m.far else 0), C - 1)]
    isw = lambda i, j: w0 <= i < w1 and any(a <= j < b for a, b in wins)
    nu, nv = len(G), C
    apex = V(0, 1.47, mz)
    P = [p for r in G for p in r] + [apex]
    idx = lambda i, j: i * nv + j; F = []
    for i in range(nu - 1):
        for j in range(nv - 1):
            if not isw(i, j): F.append([idx(i, j), idx(i, j + 1), idx(i + 1, j + 1), idx(i + 1, j)])
    for j in range(nv - 1): F.append([idx(nu - 1, j), idx(nu - 1, j + 1), len(P) - 1])
    # both halves in one piece, so the middle's smooth
    Q = P + [p * V(-1, 1, 1) for p in P]; o = len(P); F2 = [f[::-1] for f in F] + [[o + x for x in f] for f in F]
    m.piece(Q, F2, 'paint', WHITE, crease=48, flip=False)
    gn = lambda i, j: unit(np.cross(G[i][min(j + 1, nv - 1)] - G[i][max(j - 1, 0)], G[min(i + 1, nu - 1)][j] - G[max(i - 1, 0)][j]))
    if np.dot(gn(len(rows) // 2, (a1 + b0) // 2), X) < 0: q0 = gn; gn = lambda i, j: -q0(i, j)
    glass = '#26313a'
    for k, (a, b) in enumerate(wins):
        dn = .012 if not m.far else 0
        pane = [[G[i][j] - gn(i, j) * dn for j in range(a, b + 1)] for i in range(w0, w1 + 1)]
        half = k in (0, 3)
        for s_ in (1, -1):
            with m.at(R=np.diag([s_, 1, 1])): m.grid(pane, 'glass', glass, ao=.4, flip=True, crease=80)
        if m.far: continue
        edge = [G[w0][j] for j in range(a, b + 1)] + [G[i][b] for i in range(w0 + 1, w1 + 1)] + [G[w1][j] for j in range(b - 1, a - 1, -1)] + [G[i][a] for i in range(w1 - 1, w0, -1)]
        if half:
            line = [G[w0][j] for j in range(a, b + 1)] + [G[i][b] for i in range(w0 + 1, w1 + 1)] + [G[w1][j] for j in range(b - 1, a - 1, -1)] if k == 0 else [G[w0][j] for j in range(b, a - 1, -1)] + [G[i][a] for i in range(w0 + 1, w1 + 1)] + [G[w1][j] for j in range(a + 1, b + 1)]
            m.tube(line + [p * V(-1, 1, 1) for p in line[-2:0:-1]], .013, m.n(3, 5, 6), 'dark', BLACK, closed=True)
        else:
            for _ in m.sides(): m.tube(edge, .011, m.n(3, 5, 6), 'hub' if k == 1 else 'hub', CHROME, closed=True)
    # Under the sills: the arches' lips turned in, the wells and the floor.
    b = G[0]; arc = [abs(abs(p[2]) - WZ) <= AR + .001 for p in b]
    lip = [p - (V(.022, 0, 0) if a else unit(V(p[0], 0, p[2] if abs(p[2]) > 1.4 else 0)) * .03) for p, a in zip(b, arc)]
    deep = [V(.55, p[1] + .004, p[2]) if a else V(p[0] * .90, p[1] + .03, p[2] * .94) for p, a in zip(b, arc)]
    for _ in m.sides():
        m.grid([b, lip], 'paint', '#d8d8d8', flip=False, crease=70); m.grid([lip, deep], 'dark', '#0c0c0d', flip=False, crease=70, ao=0)
    m.box((0, .42, 0), (1.20, .36, 3.05), 'dark', '#0b0b0c', ao=0); m.box((0, .47, 0), (1.44, .44, 1.52), 'dark', '#0b0b0c', ao=0)
    for z in (-1, 1):
        for _ in m.sides(): m.box((.665, .475, z * WZ), (.10, .01, .6), 'dark', '#0b0b0c', ao=0) if not m.far else None
    for z in (-WZ, WZ):
        for _ in m.sides(): wheel(m, (.695, WR, z), WR, .15, .185, face='#d9d3c2' if not m.far else CHROME, cap=CHROME, side=1, wall='#d8d4c8' if not m.far else None)
    # Bumpers: a chrome blade round each end, with overriders, on brackets.
    for s_ in (1, -1):
        pts = []; q = [p for p in o0[:a0 + 2]]
        for x, z in q: k = 1.02; pts.append(V(x * k, .40, s_ * (z * 1.0 - .058)))
        pts = bez(pts, m.n(4, 10, 16)); line = [p * V(-1, 1, 1) for p in pts[:0:-1]] + pts
        m.tube(line, .034 if not m.far else .04, m.n(4, 8, 12), 'hub', CHROME, flat=.62 if False else 1., up=Y)
        if m.far: continue
        for _ in m.sides():
            z = float(np.interp(.30, [p[0] for p in pts], [p[2] for p in pts])); m.ball((.30, .405, z + s_ * -.012), .030, 10, 'hub', CHROME, squash=(.8, 2.1, 1.1))
            m.box((.36, .41, z + s_ * .08), (.035, .03, .16), 'dark', BLACK)
        m.box((0, .505 if s_ < 0 else .53, s_ * -(1.692 if s_ > 0 else 1.692)), (.46 if s_ > 0 else .46, .105, .012), 'trim', '#e8e6da' if s_ > 0 else '#e3c542', bevel=.003)
        m.text('VEL 60' if s_ > 0 else 'VEL 60', (0, .505 if s_ < 0 else .53, s_ * -1.6995), np.column_stack([-X * s_, Y, -Z * s_]), .062, 'dark', '#151515', w=.38)
    surf = lambda x, y, z0: None
    def nosez(x, y, s_):
        """Where the body's skin is, ahead of (or behind) x, y."""
        T = [(p, n) for f in m.F if f[0] == 'paint' for p, n in [(f[1], f[2])]]
        return T
    tri = BVHTree.FromPolygons([Vector(p) for f in m.F if f[0] == 'paint' for p in f[1]], _polys([f for f in m.F if f[0] == 'paint']))
    hit = lambda o, d: tri.ray_cast(Vector(o), Vector(d))
    # Round lamps in the wings, chrome rims; the grille's bars between them.
    for _ in m.sides():
        x, y = .53, .625; h = hit((x, y, -3), (0, 0, 1))[0]; z = h.z - .012
        if m.far: m.lathe([(.0, .085), (.035, .06), (.045, 0)], 8, 'headlamp', '#a6aaa8', at=(x, y, z), axis=-Z, flip=False)
        else:
            m.lathe([(-.12, .098), (.0, .100), (.028, .094), (.036, .084), (.026, .078)], m.n(8, 22, 32), 'hub', CHROME, at=(x, y, z), axis=-Z, flip=False)
            m.lathe([(.024, .080), (.038, .062), (.048, .034), (.051, 0)], m.n(8, 22, 32), 'headlamp', lambda i, j: ('#7d8288', '#a6aaa8', '#dcdccf')[min(i, 2)], at=(x, y, z), axis=-Z, flip=False, crease=80)
            x, y = .50, .475; h = hit((x, y, -3), (0, 0, 1))[0]; m.lathe([(-.03, .034), (.012, .033), (.026, .024), (.032, 0)], 12, 'trim', '#d9771c', at=(x, y, h.z), axis=-Z, flip=False)
        x, y = .575, .60; h = hit((x, y, 3), (0, 0, -1))[0]; n = hit((x, y, 3), (0, 0, -1))[1]; R = frame(V(n) if n.z > 0 else -V(n))
        with m.at(V(h), R):
            if m.far: m.box((0, 0, .0), (.085, .16, .04), 'tail')
            else:
                m.prism(rrect(.098, .205, .046, 4), -.03, .016, 'hub', CHROME, bevel=.006); m.prism(rrect(.074, .180, .035, 4), .0, .032, 'tail', WHITE, bevel=.012)
    if m.far: m.box((0, .62, -1.695), (.46, .09, .05), 'dark', BLACK)
    else:
        P0 = rrect(.54, .125, .055, 5); GY = .625
        for grow, d, mt, cl in ((1.0, .012, 'dark', '#0c0d0e'),):
            G2 = [[V(x * r, GY + y * r, hit((x * r, GY + y * r, -3), (0, 0, 1))[0].z - .009) for x, y in P0] for r in (1, .85, .7, .5, .3, .1)]; m.grid(G2, mt, cl, closed_v=True, cap=(False, True), flip=None, ao=0)
        rim = [V(x, GY + y, hit((x, GY + y, -3), (0, 0, 1))[0].z - .012) for x, y in P0]; m.tube(rim, .010, 6, 'hub', CHROME, closed=True)
        for y in (-.036, 0, .036):
            w = .262 if y == 0 else .245; pts = [V(x, GY + y, hit((x, GY + y, -3), (0, 0, 1))[0].z - .017) for x in np.linspace(-w, w, 9)]; m.tube(pts, .0065, 5, 'hub', CHROME)
        m.prism(ngon(.032, 14), 0, .018, 'trim', '#8c2420', axis=-Z, bevel=.004, at=(0, .735, hit((0, .735, -3), (0, 0, 1))[0].z + .006))
    if m.far: return dict(reach=.8, strength=.7, ground=0, dirt=(.1, .6, '#6b5b48', .3))
    # Shut lines: the doors, the bonnet, the boot; handles, hinges, mirrors, wipers, the side strips.
    gap = lambda ij, w=.009, col='#2b2b2b': m.ribbon([G[i][j] for i, j in ij], [gn(i, j) for i, j in ij], w, 'dark', col, off=.0022, ao=0)
    dj = a1 + (0 if not m.hi else 1); k0 = 1
    for _ in m.sides():
        gap([(i, dj) for i in range(k0, body + 1)]); gap([(i, bz) for i in range(k0, body + 1)]); gap([(k0, j) for j in range(dj, bz + 1)])
        s0 = len(rows) - 1 - (2 if not m.hi else 3)
        strip = [G[s0][j] + gn(s0, j) * .006 for j in range(a1 - 1, b0 + 1)]; m.tube(strip, .008, 5, 'hub', CHROME)
        jl = a1 - 3 if not m.hi else a1 - 4; ib = len(rows) + 1
        gap([(i, jl) for i in range(ib, body + 1)][::-1]); gap([(ib, j) for j in range(0, jl + 1)])
        jr = C - 1 - jl; gap([(i, jr) for i in range(ib, body + 1)][::-1]); gap([(ib, j) for j in range(jr, C)])
        h = hit((3, .775, .10), (-1, 0, 0)); p = V(h[0]) + X * .022
        m.tube([p + V(-.026, 0, -.085), p + V(0, 0, -.07), p + V(.003, 0, 0), p + V(0, 0, .06), p + V(-.026, 0, .075)], .0085, 6, 'hub', CHROME, flat=1.4)
        h = hit((3, .84, -.60), (-1, 0, 0)); p = V(h[0]); q = p + V(.030, .085, -.02)
        m.tube([p + V(-.02, -.01, 0), p + V(.02, .03, -.005), q], .006, 6, 'hub', CHROME)
        with m.at(q + V(.01, .025, 0), rot(Y, -8)): m.lathe([(-.026, 0), (-.022, .030), (-.004, .052), (.008, .055), (.010, .050)], 16, 'hub', CHROME, axis=Z, flip=False); m.lathe([(.009, .051), (.010, 0)], 16, 'glass', '#7d8a94', axis=Z, flip=False)
        i, jw = body, 3; p = G[body][jw] + V(0, .012, -.035); q = G[w0 + 2][min(jw + 4, a1 - 2)] + gn(w0 + 2, 4) * .016
        m.ball(p, .016, 8, 'hub', CHROME); m.tube([p, lerp(p, q, .5) + gn(w0, 4) * .01, q], .005, 5, 'dark', BLACK); d = unit(q - p); m.tube([q - d * .16 + V(-.05, 0, 0), q + d * .06 + V(.01, 0, 0)], .006, 4, 'dark', BLACK)
        m.tube([(.42, .285, 1.45), (.42, .275, 1.74)], .019, 8, 'hub', '#7b7d80') if _ > 0 else None
    # The boot's handle and the fuel cap.
    h = hit((0, .735, 3), (0, 0, -1)); p = V(h[0]); m.box(p + V(0, 0, .008), (.13, .028, .026), 'hub', CHROME, bevel=.008)
    h = hit((3, .70, 1.02), (-1, 0, 0)); m.lathe([(0, .042), (.012, .040), (.016, .030), (.016, 0)], 16, 'hub', CHROME, at=V(h[0]), axis=X, flip=False)
    return dict(reach=.8, strength=.75, ground=0, dirt=(.1, .55, '#6b5b48', .35))

def slab(m, zy, x0, x1, mat, col=WHITE, **k):
    """A side view, [(z, y)...], as thick as x0 to x1."""
    m.prism([(-z, y) for z, y in zy], x0, x1, mat, col, axis=X, **k)
def bolt(m, p, axis, r, mat='metalwork', col='#7c8086', h=None, n=6): m.lathe([(0, r), (h or r * .7, r), (h or r * .7, 0)], n, mat, col, at=p, axis=axis, flip=False, crease=30, ao=0, cast=False)
def coil(m, a, b, r, w, turns, mat, col):
    a, b = V(a), V(b); R = frame(b - a); L_ = np.linalg.norm(b - a); n = int(turns * m.n(0, 7, 14))
    if n: m.tube([a + R @ V(r * math.cos(2 * math.pi * turns * i / n), r * math.sin(2 * math.pi * turns * i / n), L_ * i / n) for i in range(n + 1)], w, m.n(3, 3, 6), mat, col, cast=False)
def shock(m, a, b, mat='metalwork', spring='#c9a52a'):
    a, b = V(a), V(b); m.tube([a, lerp(a, b, .6)], .030, m.n(4, 8, 12), mat, '#3c3f44'); m.tube([lerp(a, b, .5), b], .015, m.n(4, 6, 10), mat, '#c9ccd0'); coil(m, lerp(a, b, .12), lerp(a, b, .92), .046, .011, 5, mat, spring)


# --- Mars's buggy: the open runabout the base's people drive ---
def buggy(m):
    MW, PL, AC, STEEL, DK = 'metalwork', 'plating', 'accent', '#a9adb3', '#2c2e33'
    AXX, AZ, R_, W_ = .98, 1.2, .5, .34; seg = m.n(4, 7, 12)
    for _ in m.sides():
        for z in (-AZ, AZ): wheel(m, (AXX, R_, z), .475 if not m.far else .5, W_, .285, metal=MW, tyre='tyre', style='spokes', lugs=6, tread=.027, rubber='#232325', face='#b9bdc2', cap='#6d7178', n=m.n(12, 18, 27))
        for z, q in ((-AZ, -1), (AZ, 1)):
            # double wishbones, the upright, the damper with its spring, the drive shaft and a mudguard on its stays
            hub = V(AXX - .13, R_, z)
            for y0, y1 in ((.60, -.10), (.76, .10)):
                if m.far and y0 > .7: continue
                m.tube([V(.66, y0, z - .24), hub + V(-.01, y1, 0), V(.66, y0, z + .24)], .024, seg - 2, MW, STEEL)
            if not m.far:
                m.box(hub + V(-.01, 0, 0), (.06, .26, .09), MW, '#5b5f66', bevel=.012); m.tube([(.55, .62, z), hub], .026, 8, MW, '#4a4d53'); shock(m, (.62, 1.02, z + q * .02), hub + V(-.06, .08, .05 * q))
            a = [math.radians(t) for t in (np.linspace(24, 156, m.n(5, 11, 17)))]
            xs = m.n([-.21, .21], [-.21, -.185, -.09, .09, .185, .21], [-.21, -.195, -.17, -.09, 0, .09, .17, .195, .21])
            m.plate([[V(AXX + x, R_ + (.605 + .035 * (1 - (abs(x) / .21) ** 4)) * math.sin(t), z + (.60 + .035 * (1 - (abs(x) / .21) ** 4)) * math.cos(t)) for x in xs] for t in a], .012, 'paint', '#8a8a8a', back='#f4f4f4')
            if not m.far:
                for dz in (-.3, .3): m.tube([(.70, .72, z + dz * .9), (.80, .98, z + dz), (AXX - .06, R_ + .605 * math.sqrt(1 - (dz / .6) ** 2) - .005, z + dz)], .012, 6, MW, STEEL)
    # The tub: a plated pan with a belly, side rails and sills.
    slab(m, [(-1.60, .56), (-1.30, .50), (1.35, .50), (1.55, .60), (1.55, .78), (-1.60, .78)], -.70, .70, PL, '#a8a6a2', bevel=.02)
    for _ in m.sides():
        m.tube(bez([(.30, .60, -1.88), (.62, .66, -1.70), (.735, .77, -1.35), (.735, .80, -.8), (.735, .80, .9), (.70, .82, 1.55)], m.n(4, 14, 24)), .034, seg, MW, STEEL)
        m.tube([(.735, .56, -.72), (.735, .56, .72)], .028, seg, MW, STEEL)
        if not m.far:
            for z in (-.72, -.24, .24, .72): m.tube([(.735, .56, z), (.735, .80, z)], .018, 6, MW, STEEL)
            m.prism(rrect(1.36, .20, .03, 2), .705, .722, 'paint', '#ececec', axis=X, at=(0, .68, 0), bevel=.004)
            m.box((.90, .545, 0), (.26, .025, .62), PL, '#8b8d90', bevel=.006); [m.tube([(.72, .545, z), (.90, .53, z)], .014, 6, MW, STEEL) for z in (-.25, .25)]
    # The nose: a painted cowl with a rounded front, lamps let into it, a tow bar and a winch.
    G = []
    for z, y1, w, r in m.n([(-1.92, .70, .60, .05), (-1.45, .92, .69, .09), (-.86, 1.03, .69, .09)], [(-1.925, .655, .56, .03), (-1.91, .71, .615, .05), (-1.80, .79, .655, .07), (-1.55, .885, .68, .09), (-1.2, .97, .69, .09), (-.86, 1.03, .69, .09)],
                            [(-1.925, .655, .56, .03), (-1.92, .69, .60, .045), (-1.89, .735, .625, .06), (-1.80, .79, .655, .07), (-1.65, .85, .672, .08), (-1.5, .90, .682, .09), (-1.3, .95, .69, .09), (-1.08, 1.0, .69, .09), (-.86, 1.03, .69, .09)]):
        y0 = max(.52, .60 - (z + 1.92) * .2); q = rrect(w * 2, y1 - y0, min(r, (y1 - y0) * .45), m.n(1, 3, 5), 0, (y0 + y1) / 2); G.append([V(x, y + .035 * (1 - (x / w) ** 2) * ((y - y0) / (y1 - y0)), z - .05 * (1 - (x / w) ** 2) * (1 if z < -1.4 else .3)) for x, y in q])
    m.grid(G, 'paint', '#f6f6f6', closed_v=True, cap=(True, True), crease=42)
    for _ in m.sides():
        with m.at((.47, .665, -1.905), rot(X, 8) @ rot(Y, -6)):
            if m.far: m.box((0, .01, -.045), (.24, .09, .03), 'glow', (1, .95, .8))
            else:
                m.prism(rrect(.27, .125, .035, 4), -.05, .035, MW, '#26282c', axis=-Z, bevel=.01)
                m.prism(rrect(.225, .085, .02, 4), .0, .040, 'glow', (.62, .58, .48), axis=-Z, bevel=.006)
                for x in (-.055, .055): m.lathe([(.040, .034), (.046, .02), (.048, 0)], 14, 'glow', (1, .95, .8), axis=-Z, at=(x, 0, 0), flip=False)
    if not m.far:
        n_ = lambda x, z, dy=0: V(x, float(np.interp(z, [-1.8, -1.55, -1.2, -.86], [.79, .885, .97, 1.03])) + .035 * (1 - (x / .68) ** 2) + dy, z - .03)
        for x in (-.40, .40): m.ribbon([n_(x, z) for z in np.linspace(-1.74, -.92, 8)], [Y + Z * -.25] * 8, .010, 'tyre', '#1d1e20', off=.004)
        m.ribbon([n_(x, -1.74) for x in np.linspace(-.40, .40, 7)], [Y + Z * -.35] * 7, .010, 'tyre', '#1d1e20', off=.004)
        for k in range(5): m.box(n_(0, -1.30 + k * .065, .008), (.46, .012, .026), 'tyre', '#202225', R=rot(X, 14))
        for x in (-.33, .33): m.box(n_(x, -1.70, .010), (.05, .016, .035), MW, '#3a3c40', bevel=.004)
    m.tube(bez([(-.62, .62, -1.80), (-.42, .50, -1.90), (0, .49, -1.925), (.42, .50, -1.90), (.62, .62, -1.80)], m.n(4, 14, 22)), .030, seg, MW, '#4a4d53')
    if not m.far:
        m.lathe([(-.10, .045), (-.10, .05), (.10, .05), (.10, .045)], 12, MW, '#8b8f95', at=(0, .555, -1.84), axis=X, cap=(True, True)); [m.box((x, .555, -1.84), (.03, .13, .13), MW, '#33363b', bevel=.008) for x in (-.12, .12)]
        m.tube([(0, .50, -1.90), (0, .455, -1.93), (.03, .43, -1.93), (.045, .455, -1.93)], .010, 6, MW, '#c0502c')
    # The dash: a hooded console with a lit screen, switches, grab bars and a T-handle.
    slab(m, [(-.95, .78), (-.62, .78), (-.60, 1.05), (-.80, 1.185), (-.95, 1.05)], -.66, .66, 'paint', '#d2d2d2', bevel=.03 if not m.far else 0, steps=m.n(1, 2, 3))
    tilt = rot(X, 34 - 90); c = V(-.15, 1.128, -.695)
    with m.at(c, np.column_stack([X, unit(V(0, .135, -.20)), unit(V(0, .20, .135))])):
        m.prism(rrect(.56, .165, .02, 3), -.01, .014, MW, '#1b1d20', bevel=.004); m.prism(rrect(.50, .125, .01, 2), .010, .0165, 'glow', (.18, .46, .55))
        if not m.far:
            for i, (x, w, y) in enumerate(((-.17, .10, .03), (-.17, .10, .0), (-.17, .07, -.03), (.0, .16, .035), (.02, .12, -.035), (.17, .09, .02), (.17, .09, -.02))): m.box((x, y, .0175), (w, .008, .001), 'glow', (.35, .85, 1.) if i % 3 else (1., .62, .2))
            for i in range(4): m.lathe([(0, .013), (.016, .011), (.017, 0)], 10, MW, ('#c0392b', '#d8d8d8', '#d8d8d8', '#e0b030')[i], at=(.36 + .05 * i, .035, 0), flip=False)
            for i in range(4): m.box((.36 + .05 * i, -.03, .004), (.022, .036, .012), MW, '#e2e2de', bevel=.003)
    if not m.far:
        for x in (.38,): m.tube([(x, .80, -.55), (x, 1.0, -.44), (x, 1.10, -.36)], .018, 8, MW, DK); m.tube([(x - .10, 1.115, -.35), (x + .10, 1.115, -.35)], .017, 8, 'tyre', '#1b1b1d')
        for _ in m.sides(): m.tube(bez([(.20, 1.17, -.80), (.22, 1.24, -.80), (.42, 1.24, -.80), (.44, 1.17, -.80)], 8), .012, 6, MW, '#d9b02c')
    # Two shell seats, padded, with head rests and belts.
    for x in (-.38, .38):
        prof = m.n([(-.05, .95), (.32, .90), (.42, 1.0), (.50, 1.50)], [(-.09, .90), (-.07, .95), (.0, .965), (.18, .935), (.32, .925), (.385, .965), (.42, 1.08), (.45, 1.26), (.48, 1.45), (.495, 1.52)], [(-.095, .89), (-.085, .93), (-.05, .962), (.02, .965), (.12, .945), (.24, .925), (.33, .925), (.375, .95), (.402, 1.0), (.42, 1.08), (.438, 1.18), (.455, 1.30), (.472, 1.40), (.485, 1.47), (.497, 1.525)])
        xs = m.n([-1, 0, 1], [-1, -.86, -.62, -.3, .3, .62, .86, 1], [-1, -.94, -.82, -.66, -.45, -.2, .2, .45, .66, .82, .94, 1]); G = []
        for i, (z, y) in enumerate(prof):
            a = V(0, *(np.array(prof[min(i + 1, len(prof) - 1)]) - np.array(prof[max(i - 1, 0)]))[::-1]); nn = unit(np.cross(a, X)); w = .245 if y < 1.05 else lerp(.245, .20, (y - 1.05) / .47)
            if nn[1] < 0 and y < 1.0: nn = -nn
            if y >= 1.0 and nn[2] > 0: nn = -nn
            G.append([V(x + u * w, y, z) + nn * (.055 * smooth((abs(u) - .35) / .45) * (1 - .5 * smooth((abs(u) - .9) / .1))) for u in xs])
        m.plate(G, .055, 'accent', '#f2f2f2', back='#55575b', crease=70)
        m.prism(rrect(.27, .15, .05, m.n(1, 3, 5)), -.035, .035, 'accent', '#e6e6e6', bevel=.02, steps=m.n(1, 2, 3), at=(x, 1.61, .487))
        if m.far: continue
        for s_ in (-1, 1): m.tube([(x + s_ * .07, 1.50, .52), (x + s_ * .07, 1.58, .50)], .009, 6, MW, STEEL); m.tube([(x + s_ * .20, .80, .0), (x + s_ * .20, .89, .02)], .014, 6, MW, DK); m.tube([(x + s_ * .20, .80, .36), (x + s_ * .20, .91, .36)], .014, 6, MW, DK)
        for s_ in (-1, 1): m.ribbon([(x + s_ * .09, 1.46, .435), (x + s_ * .10, 1.25, .408), (x + s_ * .09, 1.06, .372), (x + s_ * .05, .985, .30)], [V(0, .15, -1), V(0, .15, -1), V(0, .4, -1), V(0, 1, -.4)], .045, 'tyre', '#26282d', off=.008)
        m.box((x, .982, .275), (.07, .022, .06), MW, '#b03a2a', bevel=.006)
    # The cage: two bent hoops, rails, braces, a mesh roof and the beacon.
    cage = lambda z0, z1, top: [(-.735, .80, z0), (-.70, 1.2, lerp(z0, z1, .4)), (-.63, top - .12, z1), (-.54, top, z1), (.54, top, z1), (.63, top - .12, z1), (.70, 1.2, lerp(z0, z1, .4)), (.735, .80, z0)]
    for z0, z1, top in ((.62, .62, 1.985), (-.98, -.72, 1.82)): p = cage(z0, z1, top); m.tube(p if m.far else rounded3(p, .10, m.n(1, 3, 5)), .036, seg, MW, STEEL)
    for _ in m.sides():
        m.tube([(.57, 1.97, .62), (.57, 1.80, -.72)], .030, seg, MW, STEEL); m.tube([(.69, 1.70, .64), (.70, .84, 1.50)], .028, seg, MW, STEEL)
        if not m.far:
            m.tube([(.70, 1.25, .62), (.73, .82, -.05)], .020, 6, MW, STEEL)
            for p in ((.57, 1.965, .60), (.57, 1.815, -.70), (.70, 1.25, .62)): m.ball(p, .044, 8, MW, STEEL)
    if not m.far:
        m.tube([(-.60, 1.0, .62), (.60, 1.0, .62)], .022, 6, MW, STEEL); m.tube([(-.54, 1.93, .62), (.60, 1.02, .62)], .020, 6, MW, STEEL)
    m.prism(rrect(1.06, 1.20, .05, m.n(1, 3)), -.006, .006, PL, '#9ca0a5', axis=unit(V(0, 1.32, -.17)), up=Z, at=(0, 1.905, -.05))
    if not m.far:
        [m.tube([(x, 1.988, .55), (x, 1.835, -.65)], .012, 6, MW, STEEL) for x in (-.27, 0, .27)]
        for x in (-.40, -.20, .20, .40):   # work lamps along the front hoop
            with m.at((x, 1.885, -.735), rot(X, 10)): m.lathe([(-.03, .02), (-.02, .05), (.03, .055), (.032, .048)], 14, MW, '#2a2c30', axis=-Z, flip=False); m.lathe([(.024, .049), (.031, 0)], 14, 'glow', (.5, .47, .4), axis=-Z, flip=False)
    m.lathe([(0, .075), (.03, .075), (.035, .06)], m.n(6, 14, 20), MW, '#2a2c30', at=(0, 2.0, .62), axis=Y, flip=False); m.lathe([(0, .055), (.075, .052), (.10, .034), (.108, 0)], m.n(6, 14, 20), 'glow', (1., .55, .15), at=(0, 2.0, .62), axis=Y, flip=False)
    # Behind: a rack with the battery, two gas bottles, a case and a rolled tarp; the mast with its dish.
    m.box((0, .815, 1.14), (1.38, .03, .84), PL, '#8f9296', bevel=.006)
    m.tube([(-.68, 1.0, .74), (-.68, 1.0, 1.55), (.68, 1.0, 1.55), (.68, 1.0, .74)], .018, seg - 2, MW, STEEL)
    if not m.far: [m.tube([(x, .82, z), (x, 1.0, z)], .013, 6, MW, STEEL) for x, z in ((-.68, 1.15), (.68, 1.15), (-.68, 1.55), (-.23, 1.55), (.23, 1.55), (.68, 1.55))]
    m.box((-.36, 1.035, 1.10), (.52, .40, .54), PL, '#c9c7c0', bevel=.02)
    if not m.far:
        for k in range(7): m.box((-.36, .89 + k * .045, 1.378), (.40, .018, .025), MW, '#3b3e43')
        for z in (.95, 1.25): m.ribbon([(-.624, .84, z), (-.624, 1.238, z), (-.096, 1.238, z), (-.096, .84, z)], [-X - Y * 0, -X + Y, X + Y, X], .035, 'tyre', '#c2611f', off=.004)
        m.text('BATT 2', (-.36, 1.10, .826), np.column_stack([-X, Y, -Z]), .07, 'tyre', '#2a2c30')
        m.tube(bez([(-.12, 1.15, 1.25), (-.02, 1.18, 1.30), (.02, .95, 1.42), (.0, .84, 1.45)], 10), .014, 6, 'tyre', '#1f2023')
    for i, x in enumerate((.14, .36)):
        c_ = '#d6d8d8' if i else '#4f7fa8'; m.lathe([(-.27, .0), (-.255, .07), (-.22, .098), (.17, .098), (.22, .07), (.25, .03), (.27, .028), (.27, 0)] if not m.far else [(-.27, 0), (-.24, .098), (.18, .098), (.25, 0)], m.n(6, 16, 24), PL, c_, at=(x, .935, 1.13), axis=Z, crease=45)
        if not m.far: m.lathe([(.26, .02), (.30, .02), (.30, .035), (.325, .035), (.325, 0)], 8, MW, '#c6a24a', at=(x, .935, 1.13), axis=Z, flip=False)
    if not m.far:
        for z in (.98, 1.24): m.tube([(.03, .84, z), (.05, 1.0, z), (.14, 1.045, z), (.36, 1.045, z), (.45, 1.0, z), (.47, .84, z)], .009, 5, MW, DK)
        m.tube(bez([(-.55, 1.29, 1.02), (0, 1.285, 1.03), (.0, 1.285, 1.03)], 2), .0, 3, MW) if False else None
        m.lathe([(-.33, 0), (-.33, .075), (.33, .075), (.33, 0)], 14, 'accent', '#b9ad92', at=(-.36, 1.31, 1.08), axis=X, crease=50); [m.tube([V(-.36 + dx, 1.31, 1.08) + V(0, .079 * math.sin(a), .079 * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 13)[:-1]], .007, 4, 'tyre', '#2a2c30', closed=True) for dx in (-.2, .2)]
    m.tube([(.56, .82, 1.42), (.56, 2.52, 1.42)], [.024, .018], seg, MW, STEEL)
    if not m.far: m.tube([(.56, 1.35, 1.42), (.66, .98, 1.50)], .010, 5, MW, STEEL); m.lathe([(0, .034), (.07, .034)], 10, MW, DK, at=(.56, 1.6, 1.42), cap=(True, True))
    with m.at((.56, 2.55, 1.42), rot(X, 24)):
        m.lathe([(.0, .0), (.012, .10), (.045, .20), (.10, .28), (.106, .28), (.05, .198), (.02, .10), (.01, 0)], m.n(10, 22, 32), MW, '#dfe0de', axis=Y, crease=60)
        m.lathe([(-.06, .03), (.0, .04)], 8, MW, DK, axis=Y, cap=(True, True))
        if not m.far: m.tube([(0, .01, 0), (0, .12, 0)], .008, 6, MW, STEEL); m.lathe([(.11, .02), (.135, .03), (.14, 0)], 10, MW, DK, axis=Y, cap=(True, False)); [m.tube([(.22 * math.cos(a), .06, .22 * math.sin(a)), (0, .13, 0)], .004, 4, MW, STEEL) for a in (0, 2.09, 4.19)]
    for _ in m.sides(): m.box((.55, .70, 1.565), (.16, .05, .02), 'glow', (.75, .08, .04), bevel=.004)
    m.after = lambda: (m.dirt(.15, 1.1, '#9a5638', .55, ('tyre', 'metalwork', 'plating')), m.dirt(.1, 1.1, '#c9b8ac', .25, ('paint',)))
    return dict(reach=.9, strength=.7, ground=0)


def rounded3(p, r, seg):
    """A bent pipe's line: the corners of p rounded to about r."""
    p = [V(q) for q in p]; o = [p[0]]
    for a, b, c in zip(p, p[1:], p[2:]):
        u, v = unit(a - b), unit(c - b); d = min(r, .45 * np.linalg.norm(a - b), .45 * np.linalg.norm(c - b))
        for k in range(seg + 1): t = k / seg; o.append((1 - t)**2 * (b + u * d) + 2 * t * (1 - t) * b + t * t * (b + v * d))
    return o + [p[-1]]


# --- The rovers: Bikar's own six-wheelers ---
def drive(m, c, r, w, side, metal, n, struts=6):
    """A machined wheel: a thin ribbed drum on curved springs, its motor in the hub."""
    h = w / 2; al, dk = '#8d9096', '#33353a'
    with m.at(c, np.diag([side, 1, 1])):
        R0 = r * .955 if not m.far else r
        m.lathe([(-h, R0 * .90), (-h, R0 * .985), (-h * .9, R0), (0, R0 * 1.005), (h * .9, R0), (h, R0 * .985), (h, R0 * .90), (h * .85, R0 * .955), (-h * .85, R0 * .955)][::1] + [(-h, R0 * .90)], n, metal, al, axis=X, crease=30, flip=True if False else None) if not m.far else m.lathe([(-h, R0 * .86), (-h, R0), (h, R0), (h, R0 * .86), (-h, R0 * .86)], n, metal, al, axis=X, crease=30)
        if not m.far:
            k = m.n(0, max(14, n * 3 // 4), 36)
            for i in range(k):
                a = 2 * math.pi * i / k; q = lambda x, d, y: V(x, (R0 + y) * math.cos(a + d), (R0 + y) * math.sin(a + d)); bend = .10
                m.tube([q(-h * .97, 0, .008), q(0, bend, .010), q(h * .97, 0, .008)], .014 * r / .5 + .003, m.n(3, 3, 4), metal, '#a3a6ab', cast=False)
            for i in range(struts):
                a = 2 * math.pi * i / struts; q = lambda rr, d: V(h * (.10 + .55 * (rr / R0)), rr * math.cos(a + d), rr * math.sin(a + d))
                m.plate([[p - X * w * .16, p + X * w * .16] for p in (q(R0 * f, d) for f, d in ((.24, 0), (.42, .10), (.62, .30), (.80, .46), (.95, .50)))], .010 * r / .5 + .002, metal, '#c9ccd1', crease=70)
        else:
            m.lathe([(h * .4, R0 * .9), (h * .5, 0)], n, metal, dk, axis=X, flip=False); m.lathe([(-h * .4, 0), (-h * .4, R0 * .9)], n, metal, dk, axis=X, flip=True if False else None)
        m.lathe([(-h * 1.02, 0), (-h * 1.02, r * .20), (-h * .1, r * .25), (h * .60, r * .25), (h * .80, r * .20), (h * .84, r * .10), (h * .84, 0)], m.n(6, 14, 20), metal, dk, axis=X, crease=40)
        if not m.far: [bolt(m, V(h * .70, r * .17 * math.cos(a), r * .17 * math.sin(a)), X, r * .03, metal, '#b9bcc1') for a in np.linspace(0, 2 * math.pi, 7)[:-1]]


def rover(m):
    WHT, GOLD, DK, AL = '#e4e2dc', '#c9a040', '#2b2d31', '#8a8d93'; seg = m.n(5, 8, 12)
    # Its tracks in the dust behind it: two pressed ruts between low banks, a cleat's mark every quarter of a metre.
    for _ in m.sides():
        zs = np.linspace(-1.3, -23.8, m.n(10, 61, 91)); dust = '#5a2e1f'; G = []; cols = []
        for i, z in enumerate(zs):
            c = 1.27 - .13 * (1 - math.cos((z + 1.3) * .28)) * .8 + .02 * math.sin(z * .9); mark = i % 2; j = lambda k: .012 * math.sin(i * 12.9 + k * 7.7 + _)
            G.append([V(c + x, y + (0 if y < .1 else j(q)), z + (.10 if abs(x) < .05 and not m.far else 0)) for q, (x, y) in enumerate([(-.36, -.16), (-.20, .185), (-.15, .225), (-.115, .165 + .018 * mark), (0, .165 + .022 * mark), (.115, .165 + .018 * mark), (.15, .225), (.20, .185), (.36, -.16)])])
        m.grid(G, 'drape-tracks', lambda i, j: ('#5a2e1f', '#6d3a27', '#5e3021', '#41211a', '#41211a', '#5e3021', '#6d3a27', '#5a2e1f')[j] if i % 2 or m.far else ('#5a2e1f', '#6d3a27', '#54291c', '#361a14', '#361a14', '#54291c', '#6d3a27', '#5a2e1f')[j], flip=False, crease=50, ao=0, cast=False)
    # Six wheels, each on its own ground; the front and back ones steer.
    k = 0
    for sx in (-1, 1):
        for z in (-1.1, .05, 1.15):
            k += 1
            with m.named(f'stand-{k}', (sx * 1.25, 0, z)):
                drive(m, (sx * 1.25, .5, z), .5, .38, sx, 'wheel', m.n(12, 28, 48))
                if z != .05:
                    m.tube([(sx * 1.04, .5, z), (sx * 1.03, .60, z), (sx * 1.05, .78, z), (sx * 1.15, 1.03, z), (sx * 1.25, 1.04, z)][:5 if not m.far else 5], .034, seg, 'steel', AL)
                else: m.tube([(sx * 1.04, .5, z), (sx * 1.05, .70, z)], .034, seg, 'steel', AL)
    # The rocker and the bogie: they take up the ground's rise and fall between the wheels.
    for _ in m.sides():
        dr = lambda pts, r: m.tube(pts, r, seg, 'drape', '#d3d2cc')
        dr([(1.25, 1.06, 1.15), (1.20, 1.10, .95), (.98, 1.03, .20)], .046); dr([(.98, 1.03, .20), (1.10, 1.02, -.20), (1.16, .98, -.52)], .046)
        dr([(1.16, .98, -.52), (1.18, .98, -.75), (1.25, 1.06, -1.10)], .042); dr([(1.16, .98, -.52), (1.10, .86, -.25), (1.06, .72, .05)], .042)
        if not m.far: [m.lathe([(-.05, .0), (-.05, .075), (.05, .075), (.05, 0)], 14, 'drape', '#8d8f94', at=p, axis=X, crease=40) for p in ((.98, 1.03, .20), (1.16, .98, -.52))]; [m.lathe([(-.06, 0), (-.06, .062), (.10, .062), (.10, 0)], 12, 'drape', '#4a4c52', at=(1.25, 1.03, z), crease=40) for z in (1.15, -1.10)]
        m.tube([(.70, 1.03, .20), (1.0, 1.03, .20)], .055, seg, 'steel', AL)
    # The body: a warm box in gold foil under a white deck that overhangs it.
    b = .035
    slab(m, [(-1.10, .80), (-.95, .62), (1.05, .62), (1.30, .80), (1.30, 1.02), (-1.10, 1.02)], -.66, .66, 'plain', GOLD, bevel=b, steps=m.n(1, 2, 2))
    m.prism(rrect(1.62, 2.52, .10, m.n(1, 3, 5)), 0, .10, 'panels', WHT, axis=Y, up=Z, at=(0, 1.02, .12), bevel=.018)
    if not m.far:
        for z in np.linspace(-.95, 1.15, 8):    # the foil's creased quilting
            for _ in m.sides(): m.ribbon([(.661, .66, z), (.661, .99, z + .03)], [X, X], .012, 'plain', '#8f6d25', off=.003)
        for _ in m.sides(): m.ribbon([(.661, .83, -1.0), (.661, .81, .2), (.661, .84, 1.22)], [X] * 3, .012, 'plain', '#8f6d25', off=.003)
    # On the deck: the electronics' boxes, the hexagonal dish, the vent, the sundial, the rails and the looms.
    m.box((.42, 1.20, -.55), (.60, .18, .62), 'panels', '#d8d6cf', bevel=.02); m.box((-.40, 1.18, -.30), (.52, .14, .42), 'panels', '#cfcdc6', bevel=.018)
    m.box((.40, 1.175, .30), (.40, .12, .34), 'plain', GOLD, bevel=.02)
    if not m.far:
        for z in np.linspace(-.80, -.30, 8): m.box((.42, 1.297, z), (.46, .014, .028), 'steel', '#5b5e64')
        for x, z in ((-.62, -1.0), (.62, -1.0), (-.62, 1.24), (.62, 1.24), (0, 1.24), (0, -1.0), (-.70, .1), (.70, .1)): bolt(m, (x, 1.12, z), Y, .022, 'steel', '#6b6e74', h=.012)
        m.lathe([(0, .085), (.014, .085), (.018, .075), (.018, 0)], 20, 'panels', '#f0efe9', at=(.12, 1.12, .98), flip=False); m.lathe([(.018, .05), (.021, .0)], 20, 'steel', '#4d4f55', at=(.12, 1.12, .98), flip=False); m.tube([(.12, 1.13, .98), (.12, 1.20, .98)], .006, 5, 'steel', DK)
        for i, c in enumerate(('#b8402e', '#3f6fa8', '#4e8a50', '#d9b23a')): m.box((.12 + .067 * (i % 2 * 2 - 1), 1.128, .98 + .067 * (i // 2 * 2 - 1)), (.03, .018, .03), 'panels', c)
        for p in ([(-.42, 1.18, -.11), (-.43, 1.145, .0), (-.41, 1.135, .4), (-.45, 1.135, .70), (-.45, 1.16, .92)], [(.14, 1.18, -.5), (.06, 1.14, -.4), (.02, 1.135, .1), (.10, 1.14, .30), (.22, 1.165, .30)], [(.40, 1.165, .46), (.41, 1.135, .58), (.39, 1.135, .95), (.40, 1.13, 1.20), (.44, 1.09, 1.375)], [(-.36, 1.17, -.50), (-.36, 1.135, -.62), (-.2, 1.135, -.85), (.06, 1.135, -.93), (.12, 1.16, -.95)]): m.tube(bez(p, m.n(3, 12, 20)), .014, 6, 'steel', '#34363b')
        for x in (-.76, .76): m.tube(rounded3([(x, 1.12, -.7), (x, 1.19, -.7), (x, 1.19, .7), (x, 1.12, .7)], .05, 3), .012, 6, 'steel', AL)
    with m.at((.45, 1.42, -.72), rot(X, -28) @ rot(Z, -14)):
        m.prism(ngon(.27, 6, a0=.26), -.018, .018, 'panels', '#e9e8e2', axis=Y, up=Z, bevel=.006)
        if not m.far: m.prism(ngon(.235, 6, a0=.26), .018, .021, 'steel', '#c5c3b8', axis=Y, up=Z); [m.ribbon([V(-.2 * c, .021, .2 * s_ * 1), V(.2 * c, .021, .2 * s_)], [Y, Y], .006, 'steel', '#8d8b82') for s_, c in ((-.7, .75), (-.35, 1), (0, 1.1), (.35, 1), (.7, .75))]
    m.tube([(.45, 1.28, -.72), (.45, 1.40, -.72)], .035, seg, 'steel', DK); m.ball((.45, 1.35, -.72), .055, m.n(6, 12, 16), 'steel', AL)
    m.tube([(-.62, 1.12, -.92), (-.62, 1.62, -.92)], [.012, .006], 5, 'steel', '#c9ccd0'); m.lathe([(0, .055), (.20, .055), (.22, .03), (.22, 0)], m.n(6, 14, 20), 'panels', '#dddbd4', at=(.18, 1.12, -.98), flip=False)
    # The mast: a jointed foot, the column, and the head with its eyes, lit.
    m.lathe([(0, .10), (.06, .10), (.08, .075), (.16, .075), (.17, 0)], m.n(6, 16, 24), 'steel', AL, at=(-.45, 1.12, 1.0), flip=False)
    m.tube([(-.45, 1.22, 1.0), (-.45, 2.12, 1.0)], .048, m.n(6, 14, 20), 'panels', WHT)
    if not m.far:
        for y in (1.45, 1.78, 2.05): m.lathe([(-.025, .053), (-.02, .06), (.02, .06), (.025, .053)], 14, 'steel', AL, at=(-.45, y, 1.0), flip=False, cast=False)
        m.tube(bez([(-.38, 1.16, .97), (-.385, 1.5, .965), (-.395, 1.9, .965), (-.41, 2.13, .97)], 10), .012, 6, 'steel', '#34363b')
    m.lathe([(-.05, .07), (.05, .07)], m.n(6, 14, 20), 'steel', DK, at=(-.45, 2.13, 1.0), cap=(True, True))
    m.box((-.45, 2.28, .97), (.46, .22, .20), 'panels', WHT, bevel=.022); m.box((-.45, 2.40, .95), (.36, .03, .15), 'steel', AL, bevel=.008)
    for x in (-.59, -.31):
        m.lathe([(-.03, .062), (.0, .062), (.012, .055), (.012, .045)], m.n(6, 16, 24), 'steel', DK, at=(x, 2.255, 1.075), axis=Z, flip=False); m.lathe([(.0, .048), (.014, .032), (.020, 0)], m.n(6, 16, 24), 'glow-1.1', (.2752, .6648, .9628), at=(x, 2.255, 1.073), axis=Z, flip=False)
    if not m.far: m.lathe([(-.03, .075), (.02, .075), (.028, .066), (.010, .060), (.006, 0)], 20, 'steel', '#1d1f24', at=(-.45, 2.31, 1.075), axis=Z, flip=False); m.lathe([(.007, .04), (.016, 0)], 16, 'glow-1.1', (.05, .12, .2), at=(-.45, 2.31, 1.075), axis=Z, flip=False)
    # The arm, folded across the front, a drill and brushes in its hand.
    J = [(.50, .92, 1.36), (.50, 1.02, 1.62), (-.30, 1.00, 1.74), (-.32, .92, 1.90), (.22, .84, 1.96)]
    for i, (a, c) in enumerate(zip(J, J[1:])): m.tube([a, c], .040 if i % 2 else .034, seg, 'steel' if i != 1 else 'panels', AL if i != 1 else WHT)
    for p in J[:4]: m.lathe([(-.075, 0), (-.075, .058), (.075, .058), (.075, 0)], m.n(6, 14, 20), 'steel', '#4c4f55', at=p, crease=40)
    m.lathe([(-.10, 0), (-.10, .095), (.08, .10), (.11, .07), (.11, 0)], m.n(6, 16, 24), 'steel', '#5b5e64', at=J[-1], axis=Z, crease=40)
    if not m.far:
        for a, r, l in ((.4, .035, .13), (2.2, .045, .10), (3.9, .03, .16), (5.3, .04, .11)): p = V(J[-1]) + V(.085 * math.cos(a), .085 * math.sin(a), 0); m.lathe([(-.05, r), (l * .8, r), (l, r * .5), (l, 0)], 12, 'steel', ('#c9a040', '#d5d3cc', '#33353a', '#a8abb0')[int(a) % 4], at=p, axis=Z, cap=(True, False), crease=40)
        for x in (-.18, .18): m.box((x, .90, 1.315), (.09, .06, .05), 'panels', WHT, bevel=.01); m.lathe([(0, .024), (.012, .02), (.014, 0)], 12, 'steel', '#15161a', at=(x, .90, 1.34), axis=Z, flip=False)
    # The power unit at the back: a finned cylinder leaning out on its struts.
    with m.at((0, 1.02, -1.66), rot(X, -122)):
        m.lathe([(-.42, 0), (-.42, .16), (-.38, .20), (.38, .20), (.42, .16), (.42, 0)], m.n(8, 20, 28), 'plain', DK, crease=40)
        n_ = 8
        for i in range(n_): a = 2 * math.pi * i / n_; R = rot(Y, math.degrees(a)); m.prism([(.19, -.36), (.36, -.31), (.36, .31), (.19, .36)], -.007, .007, 'plain', '#36383d', at=(0, 0, 0), axis=R @ Z, up=Y) if not m.far or i % 2 else None
        if not m.far: [m.tube([V(.36 * math.cos(a), y, .36 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 17)[:-1]], .008, 5, 'steel', '#5b5e64', closed=True) for y in (-.30, .30)]
    for _ in m.sides(): m.tube([(.40, .86, -1.05), (.20, .92, -1.50)], .024, seg, 'steel', AL); m.tube([(.30, 1.05, -1.10), (.13, 1.22, -1.42)], .020, seg, 'steel', AL)
    return dict(reach=.8, strength=.75, ground=None, dirt=(.0, 1.05, '#8a4a30', .5, ('wheel', 'plain', 'panels', 'steel', 'drape')))


def small_rover(m):
    GOLD, DK, AL, seg = '#c9a040', '#2b2d31', '#b9bcc0', m.n(4, 6, 10)
    for sx in (-1, 1):
        for z in (-.26, 0, .26): drive(m, (sx * .305, .122, z), .122, .088, sx, 'wheel', m.n(10, 18, 36), struts=5)
        # the bogies: a rocker each side and the drops to its wheels
        m.tube([(sx * .245, .215, -.26), (sx * .235, .27, -.13), (sx * .245, .215, 0)], .012, seg, 'panels', AL); m.tube([(sx * .235, .27, -.13), (sx * .235, .285, .05), (sx * .245, .215, .26)], .012, seg, 'panels', AL)
        for z in (-.26, 0, .26): m.tube([(sx * .245, .215, z), (sx * .247, .122, z)], .011, seg, 'panels', AL)
        m.tube([(sx * .18, .285, .03), (sx * .24, .285, .03)], .018, seg + 2, 'panels', '#5b5e64')
    slab(m, [(-.31, .24), (-.27, .185), (.27, .185), (.31, .24), (.31, .385), (-.31, .385)], -.20, .20, 'plain', GOLD, bevel=.012, steps=m.n(1, 2, 2))
    m.box((0, .398, 0), (.47, .014, .67), 'panels', '#d5d3cc', bevel=.004)
    m.box((0, .410, -.035), (.45, .010, .58), 'plain', '#141c33', bevel=.003)
    if not m.far:
        nx, nz = 5, 7; cw, cl = .45 / nx, .58 / nz
        for i in range(nx):
            for j in range(nz): m.piece([V(-.225 + cw * (i + .5) + q[0] * (cw - .006), .4165, -.325 + cl * (j + .5) + q[1] * (cl - .006)) for q in ((-.4, -.5), (.4, -.5), (.5, -.4), (.5, .4), (.4, .5), (-.4, .5), (-.5, .4), (-.5, -.4))], [list(range(8))[::-1]], 'panels', ('#1f2f5e', '#22356a', '#1c2a55')[(i * 3 + j) % 3], flip=False, cast=False)
        for z in np.linspace(-.24, .24, 5): [m.ribbon([(sx * .2005, .205, z), (sx * .2005, .375, z + .012)], [X * sx] * 2, .006, 'plain', '#8f6d25', off=.0015) for sx in (-1, 1)]
        for x in (-.10, .10): m.lathe([(-.01, .022), (.012, .022), (.015, .017)], 14, 'panels', '#d5d3cc', at=(x, .30, .312), axis=Z, flip=False); m.lathe([(.010, .018), (.016, 0)], 14, 'plain', '#10141c', at=(x, .30, .312), axis=Z, flip=False)
        m.box((0, .245, .322), (.20, .035, .03), 'panels', AL, bevel=.006); m.box((.06, .30, -.318), (.18, .09, .03), 'plain', DK, bevel=.006); [m.box((.06, .27 + .02 * k, -.336), (.15, .007, .012), 'panels', '#5b5e64') for k in range(4)]
        m.tube(bez([(-.12, .41, .30), (-.13, .44, .31), (-.03, .44, .30), (.03, .415, .27)], 8), .006, 5, 'plain', DK)
        m.tube([(-.19, .405, -.31), (-.19, .68, -.31)], [.004, .0022], 5, 'panels', '#c9ccd0'); m.lathe([(0, .013), (.02, .010), (.022, 0)], 8, 'plain', DK, at=(-.19, .405, -.31), flip=False)
    m.lathe([(0, .026), (.02, .026), (.026, .016)], m.n(5, 12, 18), 'panels', AL, at=(.10, .404, .275), flip=False); m.tube([(.10, .41, .275), (.10, .75, .275)], .0115, m.n(4, 10, 14), 'panels', '#e0ded8')
    m.box((.10, .795, .275), (.16, .075, .07), 'panels', '#e4e2dc', bevel=.010); m.box((.10, .795, .311), (.15, .055, .006), 'plain', DK, bevel=.002)
    for x in (.06, .14):
        if not m.far: m.lathe([(0, .021), (.016, .021), (.018, .016)], 14, 'plain', '#3a3d43', at=(x, .795, .312), axis=Z, flip=False); m.lathe([(.010, .017), (.017, 0)], 14, 'plain', '#22405e', at=(x, .795, .312), axis=Z, flip=False)
    if not m.far: m.tube(bez([(.112, .42, .262), (.114, .6, .26), (.11, .755, .262)], 6), .004, 4, 'plain', DK)
    return dict(reach=.3, strength=.75, ground=0, dirt=(.0, .42, '#8a4a30', .5))


# --- The Neon Quarter's parked bikes: the one its riders ride (rider_neon.py), at its charge point. Its front is to the south (+z) ---
RIDDEN = os.path.join(BASE, '..', '..', 'Maps', 'velora', 'models')
def neon_bike(m, neon):
    """The ridden bike's own frame, wheels and crank, unlit parts near black and its lines in `neon`: run this again when that changes."""
    hot = tuple(V(hexc(neon))); core = tuple(np.minimum(1, V(hot) * .55 + .45))
    paint = {'neon_panel': '#0f1119', 'neon_ring': '#1c1f29', 'carbon': '#14161d', 'rubber': '#101115', 'saddle': '#1a1c22', 'neon_glass': '#10233f', 'metal': '#565b69'}
    path = os.path.join(RIDDEN, 'rider-neon.far.obj' if m.far else 'rider-neon.obj')
    about = np.diag([-1., 1., -1.])      # it faces south
    def take(part, at):
        first = len(m.F)
        with m.at(V(at) * V(-1, 1, -1), R=about): m.load(path, keep=lambda p, mat, last: last == part)
        for f in m.F[first:]:
            lit = f[0] in ('rim_light', 'neon_core')
            f[3] = [hexc(core if f[0] == 'neon_core' else hot if lit else paint.get(f[0], '#14161d'))] * len(f[1]); f[0] = 'glow-2' if lit else 'shell'; f[4] = None
    take('bike', (0, 0, 0)); take('crank', (0, .29, .06)); take('wheel', (0, .34, .5)); take('wheel', (0, .34, -.52))
    m.parts.clear()
    m.tube([(-.03, .27, -.10), (-.17, .012, -.20)], .009, m.n(3, 6, 8), 'shell', '#565b69')      # its stand
    m.halo((0, .55, 0), 1.3, tuple(V(hot) * .4))
    return dict(reach=.4, strength=.5, ground=0)


def _polys(fs):
    n, o = 0, []
    for f in fs: o.append(tuple(range(n, n + len(f[1])))); n += len(f[1])
    return o


MODELS = {
    'velora-car': (VELORA, car, ["Velora's parked car: a rounded two-door of the 1960s, its body `paint`. Front to the north (-z), wheels on the ground at y 0."], {}),
    'mars-buggy': (VELORA, buggy, ["Jezero's buggy: the open runabout the base's people drive. Its body is `paint`, its seats `accent`. Front to the north (-z)."], {}),
    'mars-rover': (LAND, rover, ["A six-wheeled Mars rover of Bikar's own, its tracks in the dust behind it (to the north): its front to the south."], {}),
    'mars-rover-small': (LAND, small_rover, ["A small Mars rover of Bikar's own, a sun-powered box on six wheels: its front to the south."], {}),
    **{f'light-cycle-{n}': (LAND, neon_bike, [f"The Neon Quarter's bike, parked, {n}: its front to the south (+z)."], {'neon': c}) for n, c in (('cyan', '#22e4ff'), ('magenta', '#ff2e88'), ('orange', '#ff8a3d'))},
}
