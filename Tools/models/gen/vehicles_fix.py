"""The rusted 1940s pickup, made here, and small mends to models adapted from credited artists' (made by Tools/models/adapt.py: run this after it)."""
import math
from vehicles_lib import *
from vehicles_land import LAND, rounded3

BOATS = os.path.join(BASE, 'boats')
RUST, DEEP, PALE, OLD = '#8f5535', '#5a3625', '#b0764a', '#76908c'


def truck(m):
    """A pickup of the 1940s left out for fifty years."""
    WZF, WZR, WR = -1.62, 1.36, .355; B = 'rust'
    # --- the cab: rings of a rounded box, its windows left out of the band under the roof
    fr = [-1, -.045, .045, 1]; q = m.n(2, 4, 6); sd = m.n([-.62, .10], [-.72, -.62, -.25, .10, .16], [-.74, -.68, -.62, -.38, -.14, .10, .16]); rr = [-1, -.55, .55, 1]
    def ring(y, f, r, h, rc, ins=0.):
        f, r, h = f + ins, r - ins, h - ins; p = []; rc = min(max(.03, rc - ins), h * .98, (r - f) * .48)
        sx = lambda z: lerp(f + rc, r - rc, (z + .80) / 1.02)
        for u in fr: p.append(V(u * (h - rc), y, f - .035 * (1 - abs(u)) * (1 if y < 1.6 else .4)))
        for i in range(1, q): a = math.pi / 2 * i / q; p.append(V(h - rc + rc * math.sin(a), y, f + rc - rc * math.cos(a)))
        for z in sd: p.append(V(h + .012, y, sx(z)))
        for i in range(1, q): a = math.pi / 2 * i / q; p.append(V(h - rc + rc * math.cos(a), y, r - rc + rc * math.sin(a)))
        for u in rr[::-1]: p.append(V(u * (h - rc), y, r))
        for i in range(1, q): a = math.pi / 2 * i / q; p.append(V(-(h - rc) - rc * math.sin(a), y, r - rc + rc * math.cos(a)))
        for z in sd[::-1]: p.append(V(-h - .012, y, sx(z)))
        for i in range(1, q): a = math.pi / 2 * i / q; p.append(V(-(h - rc) - rc * math.cos(a), y, f + rc - rc * math.sin(a)))
        return p
    prof = [(.40, -.98, .30, .70, .12), (.52, -1.00, .32, .735, .12), (.80, -1.00, .32, .755, .13), (1.00, -.98, .31, .745, .15), (1.075, -.955, .305, .725, .16), (1.12, -.92, .30, .715, .17), (1.46, -.745, .265, .665, .18), (1.52, -.70, .255, .65, .19), (1.62, -.62, .22, .61, .22), (1.70, -.49, .14, .53, .25), (1.75, -.30, .02, .40, .24), (1.768, -.18, -.08, .15, .05)]
    if m.far: prof = [prof[i] for i in (0, 2, 5, 6, 8, 10)]
    elif m.hi: prof = [tuple(curve([(p[0], p[k]) for p in prof], y) for k in range(5)) for y in (.40, .46, .52, .66, .80, .92, 1.00, 1.05, 1.085, 1.12, 1.23, 1.35, 1.46, 1.50, 1.56, 1.62, 1.665, 1.70, 1.73, 1.75, 1.763, 1.768)]
    ys = [p[0] for p in prof]; G = [ring(*p) for p in prof]; n = len(G[0]); nf, ns, nq = 4, len(sd), q - 1
    c1 = nf + nq; c2 = c1 + ns + nq; c3 = c2 + 4 + nq; k0, k1 = m.n(((0, 1), (1, 3), (5, 6))[0], 0, 0) if False else (0, 0), 0
    sw = [i for i, z in enumerate(sd) if -.63 < z < .11]; sl = lambda c0, a, b: range(c0 + a, c0 + b)
    wins = {'l': range(0, 1), 'r': range(2, 3), 'sr': range(c1 + sw[0], c1 + sw[-1]), 'b': range(c2 + 1, c2 + 2), 'sl': range(c3 + ns - 1 - sw[-1], c3 + ns - 1 - sw[0])}
    band = [i for i in range(len(ys) - 1) if ys[i] >= 1.115 and ys[i + 1] <= 1.465]; hole = lambda i, j: i in band and any(j in w for w in wins.values())
    P = [p for r in G for p in r]; F = [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in range(len(G) - 1) for j in range(n) if not hole(i, j)] + [[(len(G) - 1) * n + j for j in range(n)]]
    m.piece(P, F, B, RUST, crease=45, flip=True)
    if m.far: m.piece([p * V(.97, 1, .97) for p in P], [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in band for j in range(n)], 'glass', '#1d2324', flip=True)
    else:
        I = [ring(p[0], *p[1:], ins=.035) for p in prof]; PI = [p for r in I for p in r]; top = [i for i in range(len(I) - 1) if ys[i] < 1.72]
        m.piece(PI, [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in top for j in range(n) if not hole(i, j)], B, '#3b2a21', flip=False, ao=.7)
        for w, js in wins.items():
            i0, i1 = band[0], band[-1] + 1; js = list(js) + [js[-1] + 1]
            if w != 'sl': pane = [[lerp(G[i][j % n], I[i][j % n], .5) for j in js] for i in range(i0, i1 + 1)]; m.plate(pane if w != 'sr' else pane[:max(2, len(pane) // 2)], .006, 'glass', '#54605c' if w != 'b' else '#3f4a48', ao=.3)
            e = [G[i0][j % n] for j in js] + [G[i][js[-1] % n] for i in range(i0 + 1, i1 + 1)] + [G[i1][j % n] for j in js[-2::-1]] + [G[i][js[0]] for i in range(i1 - 1, i0, -1)]; ie = [I[i0][j % n] for j in js] + [I[i][js[-1] % n] for i in range(i0 + 1, i1 + 1)] + [I[i1][j % n] for j in js[-2::-1]] + [I[i][js[0]] for i in range(i1 - 1, i0, -1)]
            m.grid([e, ie], B, DEEP, closed_v=True, flip=True); m.tube(rounded3(e, .05, m.n(1, 3, 5)) if False else e, .011, 5, B, DEEP, closed=True)
        m.box((0, .62, -.02), (1.30, .22, .46), 'tread', '#4a3524', bevel=.05); m.box((0, .92, .19), (1.28, .52, .12), 'tread', '#4a3524', bevel=.05, R=rot(X, -8))
        m.tube([V(.34 + .19 * math.cos(a), 1.03 + .17 * math.sin(a), -.50 + .09 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, m.n(8, 19, 31))[:-1]], .013, 5, 'tread', '#1d1b19', closed=True); m.tube([(.34, 1.03, -.50), (.34, .80, -.86)], .02, 6, B, DEEP); m.tube([(.15, 1.03, -.50), (.53, 1.03, -.50)], .010, 4, 'tread', '#1d1b19'); m.box((0, .98, -.83), (1.34, .16, .16), B, '#4d3a2e', bevel=.04)
        # doors: shut lines, hinges, handles, one mirror's arm; the drip rail and the wipers' stubs
        for s in (-1, 1):
            y = [.47, .7, .9, 1.06]; X_ = lambda v: curve([(.40, .712), (.52, .747), (.80, .767), (1.0, .757), (1.12, .727)], v)
            for z in (-.72, .17): m.ribbon([(s * X_(v), v, z) for v in y], [X * s] * 4, .016, B, '#1c130e', off=.004)
            m.ribbon([(s * X_(.47), .47, z) for z in (-.72, -.3, .17)], [X * s] * 3, .016, B, '#1c130e', off=.004); m.tube([(s * .765, .93, .07), (s * .81, .93, .07), (s * .815, .925, -.05)], .013, 6, B, '#8f8a80')
            for v in (.62, .96): m.tube([(s * .772, v - .04, -.735), (s * .772, v + .04, -.735)], .016, 7, B, DEEP)
        m.tube([(-.735, 1.10, -.70), (-.90, 1.20, -.76)], .010, 5, B, DEEP); m.lathe([(-.012, 0), (-.012, .07), (.012, .072), (.014, 0)], 14, B, '#7d7a72', at=(-.90, 1.21, -.76), axis=Z, crease=40)
    # --- the bonnet, narrowing to the nose, and its grille
    zs = m.n([-2.30, -1.9, -.94], [-2.33, -2.30, -2.22, -2.05, -1.8, -1.5, -1.2, -.94], [-2.335, -2.325, -2.30, -2.25, -2.17, -2.06, -1.9, -1.72, -1.52, -1.32, -1.12, -.94]); na = m.n(6, 14, 22); H = []
    wid = lambda z: curve([(-2.34, .17), (-2.30, .235), (-2.20, .29), (-1.8, .385), (-1.3, .52), (-.94, .64)], z); tp = lambda z: curve([(-2.34, .98), (-2.30, 1.045), (-2.20, 1.085), (-1.8, 1.125), (-1.3, 1.135), (-.94, 1.11)], z)
    def sect(z, d=0.):
        w, t = wid(z) - d, tp(z) - d; r = []
        for i in range(na + 1): a = math.pi * i / na; cx, sy = math.cos(a), math.sin(a); r.append(V(w * math.copysign(abs(cx) ** .55, cx), .60 + (t - .60) * abs(sy) ** .55 + (.012 * max(0, 1 - abs(cx) * 9) if not m.far else 0), z))
        return r
    H = [sect(z) for z in zs]; m.grid(H, B, RUST, flip=False, cap=(False, False), crease=50)
    front = H[0]; m.piece([V(p[0] * .97, p[1] - .01, p[2] + .02) for p in front], [list(range(len(front)))], B, '#0f0b09', flip=None, ao=0) if m.far else None
    if not m.far:
        g = [[V(x, y, curve([(.45, -2.36), (.7, -2.385), (.9, -2.36), (1.0, -2.33)], y) + .30 * x * x * 4) for x in np.linspace(-.23, .23, 5)] for y in np.linspace(.50, .98, 4)]; m.grid([[p + V(0, 0, .05) for p in r] for r in g], B, '#0f0b09', flip=True, ao=0)
        for i, x in enumerate(np.linspace(-.21, .21, m.n(5, 11, 15))):
            if i in (3, 7) and True: hi_ = .74 if i == 3 else .97
            else: hi_ = .97 - .6 * x * x
            m.tube([(x * (1 - .25 * (y - .5)), y, curve([(.45, -2.36), (.7, -2.385), (.9, -2.36), (1.0, -2.33)], y) + 1.2 * x * x) for y in np.linspace(.50, hi_, 5)], .0125, m.n(3, 5, 7), B, '#9a8f80' if i % 3 else PALE)
        for y in (.50, .975): m.tube([(x, y, curve([(.45, -2.36), (.7, -2.385), (.9, -2.36), (1.0, -2.33)], y) + 1.2 * x * x) for x in np.linspace(-.23, .23, 7)], .022, 6, B, DEEP)
        for _ in m.sides(): m.plate([[V(.215, .46, -2.315), V(.33, .46, -2.25), V(.46, .46, -2.11)], [V(.22, .75, -2.325), V(.34, .75, -2.25), V(.46, .75, -2.11)], [V(.22, 1.0, -2.29), V(.33, .97, -2.21), V(.44, .92, -2.09)]], .012, B, RUST, back=RUST)
        m.tube([(0, tp(z) + .018, z) for z in zs[1:]], .011, 5, B, '#a59b8c')
        for s in (-1, 1):    # the bonnet's side: its shut line and louvres
            y = .90; xx = lambda z, v=.90: wid(z) * (1 - max(0, min(1, ((v - .60) / (tp(z) - .60)))) ** (1 / .275)) ** .275 if v > .60 else wid(z)
            m.ribbon([(s * xx(z), y, z) for z in (-2.1, -1.8, -1.5, -1.2, -.98)], [X * s] * 5, .014, B, '#1c130e', off=.008)
            for i in range(m.n(0, 7, 9)): z = -1.62 + .075 * i; m.box((s * (xx(z, .80) + .004), .80, z), (.022, .13, .030), B, DEEP, bevel=.006)
    else: m.box((0, .73, -2.29), (.62, .52, .12), B, '#7a5f4c')
    # --- wings: a crowned section carried over each wheel
    def wing(path, sec, inner):
        k = m.n(6, 14, 24); c = bez(path, k) if False else None; t = np.linspace(0, 1, k + 1); u = np.linspace(0, 1, len(path)); p = [V(0, curve(list(zip(u, [a[1] for a in path])), x), curve(list(zip(u, [a[0] for a in path])), x)) for x in t]; G = []
        for i in range(k + 1):
            d = unit(p[min(i + 1, k)] - p[max(i - 1, 0)]); nn = V(0, d[2], -d[1]); nn = nn if nn[1] >= 0 or True else -nn; end = 1 - .0 * abs(t[i] - .5); G.append([V(x, 0, 0) + p[i] + nn * o for x, o in sec])
        for _ in m.sides():
            m.plate(G, .012, B, RUST, back='#2a1c15', crease=60)
            if not m.far: m.tube([r[-1] for r in G], .011, 5, B, DEEP)
    fs = m.n([(.40, -.02), (.80, 0), (1.0, -.12), (1.02, -.24)], [(.36, -.03), (.60, .0), (.78, .0), (.90, -.03), (.98, -.10), (1.015, -.19), (1.02, -.27)], [(.36, -.03), (.50, -.005), (.65, .003), (.78, .0), (.86, -.015), (.93, -.05), (.98, -.10), (1.005, -.155), (1.018, -.21), (1.02, -.27)])
    wing([(-2.24, .40), (-2.34, .60), (-2.24, .84), (-1.98, .99), (-1.66, 1.01), (-1.36, .92), (-1.14, .70), (-.98, .43)], fs, .36)
    wing([(.80, .42), (.86, .66), (1.06, .87), (1.36, .945), (1.66, .88), (1.88, .69), (1.96, .43)], [(x if x > .7 else .70, o) for x, o in fs if x >= .6], .70)
    # headlamps, one with its glass gone; the horn
    for s in (-1, 1):
        c = (s * .635, 1.015, -2.10); m.lathe([(-.135, .118), (-.12, .125), (-.07, .118), (.05, .10), (.15, .055), (.19, .0)], m.n(6, 18, 28), B, PALE if s > 0 else RUST, at=c, axis=Z, flip=False, crease=50)
        if s > 0 or m.far: m.lathe([(-.135, .112), (-.155, .08), (-.163, 0)], m.n(6, 18, 28), 'glass', lambda i, j: '#a9aca2' if i else '#989c93', at=c, axis=Z, flip=True)
        else: m.lathe([(-.13, .112), (-.07, .09), (.0, .05), (.01, 0)], 18, B, '#7a7468', at=c, axis=Z, flip=True); m.ball(V(c) + V(0, 0, -.02), .018, 8, 'glass', '#c9c6ba')
        m.box((s * .625, .93, -2.06), (.07, .16, .12), B, DEEP, bevel=.02) if not m.far else None
    # --- running boards, sills, chassis
    for _ in m.sides():
        m.box((.855, .40, -.09), (.31, .035, 1.80), B, DEEP, bevel=.012 if not m.far else 0)
        if not m.far:
            for x in (.76, .82, .88, .94): m.box((x, .420, -.09), (.022, .010, 1.70), 'tread', '#2b2420')
        m.box((.37, .43, .06), (.07, .11, 4.4), B, '#33231b')
    if not m.far:
        m.tube([(-.9, .355, WZF), (.9, .355, WZF)], .035, 8, B, '#33231b'); m.tube([(-.9, .355, WZR), (.9, .355, WZR)], .045, 8, B, '#33231b'); m.ball((.06, .355, WZR), .14, 12, B, '#33231b'); m.tube([(.05, .44, -.9), (.06, .37, WZR - .1)], .03, 7, B, '#33231b'); m.box((0, .62, -1.55), (.42, .52, .85), B, '#2a1c15', bevel=.04)
        for _ in m.sides():
            for z in (WZF, WZR): m.tube(bez([(.52, .44, z - .48), (.52, .33, z), (.52, .44, z + .48)], 8), .035, 5, B, '#33231b')
    # --- the bed: pressed sides, a rolled rail, boards gone grey, the tailgate on its chains
    y0, y1, z0, z1, bx = .60, 1.06, .40, 2.29, .705
    nb = m.n(1, 7, 9)
    for i in range(nb):
        w = 2 * (bx - .02) / nb; x = -bx + .02 + w * (i + .5)
        if i == 4 and not m.far: m.box((x, y0, 1.72), (w - .014, .03, 1.12), 'timber', '#8a7f70'); m.box((x, y0, .60), (w - .014, .03, .36), 'timber', '#857a6b')
        else: m.box((x, y0 + (.004 if i % 2 else 0), (z0 + z1) / 2), (w - .014 if nb > 1 else w, .03, z1 - z0 - .02), 'timber', ('#948878', '#857a6b', '#9b8f7d')[i % 3])
    if not m.far: [m.box((0, y0 - .045, z), (2 * bx - .04, .06, .09), B, DEEP) for z in (.6, 1.1, 1.6, 2.1)]; [m.ribbon([(x, y0 + .021, z0 + .02), (x, y0 + .021, z1 - .02)], [Y, Y], .035, B, DEEP, off=.0) for x in (-.40, 0, .40)]
    for s in (-1, 1):
        m.box((s * bx, (y0 + y1) / 2 - .03, (z0 + z1) / 2), (.022, y1 - y0 + .06, z1 - z0), B, RUST)
        m.tube([(s * (bx + .012), y1, z0 - .01), (s * (bx + .012), y1, z1 + .01)], .030, m.n(4, 9, 14), B, DEEP)
        if not m.far:
            for z in np.linspace(z0 + .03, z1 - .03, 5): m.box((s * (bx + .022), (y0 + y1) / 2 - .02, z), (.035, y1 - y0 + .02, .055), B, RUST, bevel=.008)
            for y in (.72, .94): m.tube([(s * (bx + .012), y, z0), (s * (bx + .012), y, z1)], .012, 5, B, RUST)
    m.box((0, (y0 + y1) / 2 - .02, z0), (2 * bx, y1 - y0 + .04, .025), B, RUST); m.tube([(-bx, y1, z0), (bx, y1, z0)], .025, m.n(4, 8, 12), B, DEEP)
    with m.at((0, y0 - .03, z1), rot(X, 6)):
        m.box((0, .24, 0), (2 * bx - .05, .46, .024), B, OLD); m.tube([(-bx + .03, .475, 0), (bx - .03, .475, 0)], .026, m.n(4, 8, 12), B, DEEP)
        if not m.far: [m.box((0, y, .016), (2 * bx - .22, .022, .016), B, OLD, bevel=.005) for y in (.10, .38)]; [m.box((s * (bx - .10), .24, .016), (.022, .30, .016), B, OLD, bevel=.005) for s in (-1, 1)]
    if not m.far:
        for s in (-1, 1): m.tube(bez([(s * bx, 1.02, 2.16), (s * (bx + .02), .92, 2.26), (s * (bx - .03), .98, 2.35)], 6), .009, 4, B, DEEP)
        m.lathe([(-.03, .0), (-.03, .07), (.02, .07), (.035, .06), (.04, 0)], 14, 'glass', '#5e1a14', at=(-.80, .74, 2.04), axis=Z, flip=False, crease=40); m.tube([(-.72, .70, 2.0), (-.80, .74, 2.02)], .014, 5, B, DEEP)
    # --- bumpers: the front one bent and hanging at one end
    f = [(-.90, .47, -2.30), (-.72, .475, -2.40), (0, .455, -2.445), (.72, .40, -2.41), (.90, .375, -2.30)]; p = bez(f, m.n(4, 12, 20)) if False else rounded3([V(q) for q in f], .25, m.n(1, 3, 5)); G = []
    for r in p: G.append([V(r) + V(0, y, z) for y, z in ((-.065, .02), (-.06, -.004), (-.02, -.018), (.02, -.018), (.06, -.004), (.065, .02))])
    m.plate(G, .008, B, PALE, back=PALE)
    m.box((0, .42, 2.41), (1.62, .11, .03), B, RUST, bevel=.010 if not m.far else 0)
    if not m.far: [m.tube([(s * .37, .43, z), (s * .40, .44, z + d)], .022, 6, B, '#33231b') for s in (-1, 1) for z, d in ((-2.12, -.29), (2.2, .20))]
    k = len(m.F)
    for z in (WZF, WZR):
        for _ in m.sides(): wheel(m, (.83, WR - .028, z), WR, .20, .215, tyre='tread', metal=B, side=1, face='#7a5138', cap='#8b6a50', rubber='#2a2725')
    for q_ in m.F[k:]: q_[1] = [V(p[0] + (.022 * (1 if p[0] > 0 else -1) * (1 if abs(p[0]) > .83 else -1) if q_[0] == 'tread' and p[1] < .05 else 0), max(p[1], .0), p[2]) for p in q_[1]]
    # Fifty years: rust in patches, bare where the paint held longest, soaked dark low down.
    def noise(p, f): return (math.sin(p[0] * 3.1 * f + 1.7 * math.sin(p[2] * 2.3 * f)) + math.sin(p[1] * 4.3 * f + 1.3 * math.sin(p[0] * 2.9 * f + 1)) + math.sin(p[2] * 2.7 * f + 1.9 * math.sin(p[1] * 3.7 * f + 2))) / 3
    def age(p, n_, c, mt):
        c = V(c)
        if mt == 'rust':
            L_ = max(c); a = noise(p, 1.0); b = noise(p, 2.9); c = lerp(c, V(hexc(PALE)) * L_ / .62, .45 * smooth(b * 1.6)); c = lerp(c, V(hexc(DEEP)) * L_ / .5, .50 * smooth(-b * 1.6))
            if L_ > .40 and p[1] > .5: c = lerp(c, V(hexc(OLD)) * L_ / .56, .75 * smooth((a - .22) * 3.5) * smooth((p[1] - .5) * 4))
            return np.clip(c * lerp(.72, 1, smooth((p[1] - .1) / .7)), 0, 1)
        if mt == 'tread': return lerp(c, V(.35, .28, .2), .3 * smooth(1 - p[1] / .5))
        return c
    m.after = lambda: m.tone(age)
    return dict(reach=.8, strength=.7, ground=0)


# --- mends: each reads the model as it stands, so running it again changes nothing ---
def mend(path, name, fn, src=None):
    def run():
        for level in (0, 1, 2):
            f = os.path.join(path, name + ('.far', '', '.hi')[level] + '.obj')
            if not os.path.exists(f): continue
            head = [l[2:].strip() for l in open(f) if l.startswith('# ') and ('Adapted' in l or 'Mended' in l)]; m = M(level); (src or (lambda m, f: m.load(f)))(m, f); fn(m) if not (fn is fishing and any('Mended' in h for h in head)) else print('    already mended: put the adapted file back first')
            if not any('Mended' in h for h in head): head.append('Mended by Tools/models/gen/vehicles_fix.py.')
            m.write(name, path, head)
    return run


def pickup(m):
    """Its headlamps bright behind ribbed glass, instead of a blank grey plate."""
    lamp = [f for f in m.F if f[0] == 'plain' and max(p[2] for p in f[1]) < -2.29 and all(.40 < abs(p[0]) < .70 and .70 < p[1] < .92 for p in f[1]) and max(max(c) - min(c) for c in f[3]) < .1]
    for f in lamp: f[3] = [tuple(np.array([.80, .83, .85]) * (.72 + .28 * smooth((p[1] - .70) / .2))) for p in f[1]]
    if m.far:    # round wheels in place of the ones thinning crumpled
        m.F = [f for f in m.F if not (min(abs(p[0]) for p in f[1]) > .5 and any(all(math.hypot(p[1] - .345, p[2] - z) < .35 for p in f[1]) for z in (-1.67, 1.218)) and f[0] in ('tread', 'steel', 'plain', 'trim', 'interior'))]
        for s in (-1, 1):
            for z in (-1.67, 1.218): wheel(m, (s * .685, .337, z), .335, .25, .215, tyre='tread', metal='steel', side=s, style='disc', lugs=5, n=12, rubber='#1b1b1d', face='#a9adb2')
    if m.far or not lamp: return
    X0 = min(abs(p[0]) for f in lamp for p in f[1]); X1 = max(abs(p[0]) for f in lamp for p in f[1])
    for s in (-1, 1):
        k = len(m.F); xs = np.linspace(X0 + .03, X1 - .03, m.n(0, 9, 13))
        for x in xs: m.piece([V(s * x + d, y, -2.45) for d, y in ((-.0035, .735), (.0035, .735), (.0035, .885), (-.0035, .885))], [[0, 1, 2, 3]], 'plain', '#7d848a', flip=True)
        c = V(s * (X0 + X1) / 2, .81, -2.45); m.piece([c + V(.045 * math.cos(a), .045 * math.sin(a), 0) for a in np.linspace(0, 2 * math.pi, 13)[:-1]], [list(range(12))], 'plain', '#f6f5ee', flip=True)
        m.lay(k, 'plain', -Z, .003, 9)
        for f in m.F[k:]: f[2] = [(0., 0., -1.)] * len(f[2])


def ketch(m):
    """Its deck the colour of oiled boards, not mustard."""
    m.tone(lambda p, n, c, mt: V(c[0] * 1.0, c[1], max(c[2], .56 * c[0])), ('boards',))
def ketch_far(m, f):
    """Its light version made afresh from the full one: the hull, deck, spars and sails thinned, the blocks and small lines left out."""
    if not m.far: m.load(f); return
    import bpy
    k = M(1); k.load(f.replace('.far', '')); keep = {'paint': .38, 'boards': 1.0, 'spar': .075, 'paint-sail': 1.0}
    for mat, r in keep.items():
        fs = [q for q in k.F if q[0] == mat]; key, vs, tri, cs = {}, [], [], []
        for q in fs:
            i = [key.setdefault(tuple(np.round(p, 3)), len(key)) for p in q[1]]
            for t in range(1, len(i) - 1):
                if len({i[0], i[t], i[t + 1]}) == 3: tri.append((i[0], i[t], i[t + 1])); cs.append(np.mean(q[3], 0))
        vs = list(key)
        # joined pieces: the small ones (blocks, cleats) go
        root = list(range(len(vs)))
        def find(a):
            while root[a] != a: root[a] = root[root[a]]; a = root[a]
            return a
        for a, b, c in tri: root[find(a)] = find(b); root[find(b)] = find(c)
        box = {}
        for a, p in enumerate(vs): box.setdefault(find(a), []).append(p)
        big = {g for g, p in box.items() if max(np.ptp(np.array(p), 0)) > (1.6 if mat == 'spar' else .5)}; sel = [i for i, t in enumerate(tri) if find(t[0]) in big]
        used = sorted({a for i in sel for a in tri[i]}); re_ = {a: i for i, a in enumerate(used)}
        me = bpy.data.meshes.new('t'); me.from_pydata([vs[a] for a in used], [], [[re_[a] for a in tri[i]] for i in sel]); me.update(); ob = bpy.data.objects.new('t', me); bpy.context.scene.collection.objects.link(ob)
        d = ob.modifiers.new('d', 'DECIMATE'); d.ratio = r; e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).data; e.calc_loop_triangles()
        P = [V(v.co) for v in e.vertices]; col = {'paint': (1., 1., 1.), 'boards': (.55, .43, .31), 'spar': (.52, .36, .20), 'paint-sail': (1., 1., 1.)}[mat]
        for t in e.polygons: m.piece([P[a] for a in t.vertices], [list(range(len(t.vertices)))], mat, col, flip=False)
    # one smooth shading a material
    acc = {}
    for q in m.F:
        n = np.cross(q[1][1] - q[1][0], q[1][2] - q[1][0])
        for p in q[1]: acc.setdefault((q[0], tuple(np.round(p, 3))), []).append(n)
    for q in m.F:
        n = unit(np.cross(q[1][1] - q[1][0], q[1][2] - q[1][0])); q[2] = [tuple(unit(sum((a for a in acc[(q[0], tuple(np.round(p, 3)))] if unit(a) @ n > .5), n * 1e-6))) for p in q[1]]
    m.tube([(-.05, .9, -.05), (-.05, 9.2, -.05)], .012, 3, 'plain', '#3a352f') if False else None
    # The deck and rails drawn in a little, so they don't show through the thinned hull, and a second skin behind its seams.
    for q in m.F:
        if q[0] == 'boards': q[1] = [V(p[0] * .93, p[1], p[2] * .975) for p in q[1]]
    hull = [q for q in m.F if q[0] == 'paint']; pt = [Vector(p) for q in hull for p in q[1][:3]]; tree = BVHTree.FromPolygons(pt, [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(hull))])
    def proud(q): c = np.mean([V(p) for p in q[1]], axis=0); h = tree.find_nearest(Vector(c)); return q[0] == 'boards' and h[0] is not None and h[3] < .25 and abs(h[0][0]) < abs(c[0]) and c[1] < (1.45 if c[2] > -2 else 9)
    m.F = [q for q in m.F if not proud(q)]
    for q in hull:
        a, b, c = [V(p) for p in q[1][:3]]; n = np.cross(b - a, c - a); L_ = np.linalg.norm(n)
        if L_ > .02 and abs(n[1]) < .75 * L_ and min(p[1] for p in q[1]) > .6: m.F.append([q[0], [V(p[0] * .975, p[1] - .07, p[2] * .99) for p in q[1]], *q[2:]])

def upturned(m):
    """A clean rubbing strake along the rim, over the planks' ragged edges."""
    pts = [p for f in m.F if f[0] == 'paint' for p in f[1]]; z = np.linspace(-1.98, 2.06, m.n(9, 19, 25)); L_, R_ = [], []
    if any(f[0] == 'timber' and np.allclose(f[3][0], (.291, .272, .253), atol=1e-3) for f in m.F): return
    for s, o in ((-1, L_), (1, R_)):
        for q in z:
            near = [p for p in pts if abs(p[2] - q) < .13 and p[0] * s > 0]; b = max(near, key=lambda p: p[0] * s - .6 * p[1]); o.append(V(b[0], b[1], q))
        for _ in range(2): o[1:-1] = [(o[i - 1] + 2 * o[i] + o[i + 1]) / 4 for i in range(1, len(o) - 1)]
        m.tube([p + V(s * .006, max(0, .03 - p[1]), 0) for p in o], .026, m.n(4, 7, 9), 'timber', (.291, .272, .253))


def split(m, fs, y):
    """The faces fs cut where they cross the height y."""
    out = []
    for f in fs:
        side = [p[1] - y for p in f[1]]
        if min(side) > -1e-4 or max(side) < 1e-4: out.append(f); continue
        for sg in (1, -1):
            g = [], [], []
            for i in range(len(side)):
                j = (i + 1) % len(side); a, b = side[i] * sg, side[j] * sg
                if a >= 0: [g[k].append(np.asarray(f[1 + k][i], float)) for k in range(3)]
                if a * b < 0: u = a / (a - b); [g[k].append(lerp(np.asarray(f[1 + k][i], float), np.asarray(f[1 + k][j], float), u)) for k in range(3)]
            if len(g[0]) > 2: out.append([f[0], g[0], [tuple(unit(n)) for n in g[1]], [tuple(c) for c in g[2]], *f[4:]])
    return out
def plainhull(m, full, y1):
    """The hull for far off: its sections measured on the full one, so the sides run fair and the waterline straight."""
    tree = BVHTree.FromPolygons([Vector(p) for f in full for p in f[1]], (lambda o: o)([tuple(range(a, a + n)) for a, n in full.at]))
    rows = []
    for z in (-4.12, -3.7, -3.0, -2.0, -.7, .8, 2.2, 3.4, 4.36):
        s = []
        near = [p for f in full for p in f[1] if abs(p[2] - z) < .35 and abs(p[0]) > .25]; top = max(p[1] for p in near) - .02
        for a in np.linspace(1, 90, 60):
            t = math.radians(a); h = tree.ray_cast(Vector((0, top, z)), Vector((math.cos(t), -math.sin(t), 0)))
            if h[0]: s.append(V(h[0]))
        if len(s) < 6: continue
        ys = [p[1] for p in s]; k = next((i for i, y in enumerate(ys) if y < y1), None); w = s[-1] if k is None or k == 0 else lerp(s[k - 1], s[k], (ys[k - 1] - y1) / (ys[k - 1] - ys[k]))
        s = [p + V(.045 if p[0] > .1 else 0, 0, 0) for p in s]; w = w + V(.045, 0, 0); rows.append([s[0], lerp(s[0], w, .5) if k is None else s[max(1, k // 2)], w, s[-1] * V(0, 1, 1)])
    for _ in m.sides(): m.grid([list(c) for c in zip(*rows)], 'paint', lambda i, j: ('#f8f6ee', '#e9e7da', '#66221a')[i], crease=50, flip=True)
    e = rows[-1]; P = e + [p * V(-1, 1, 1) for p in e[-2::-1]]; n = len(P); m.piece(P, [[0, 1, n - 2, n - 1], [1, 2, n - 3, n - 2], [2, 3, 4]], 'paint', lambda i: ('#f1efe6', '#e4e2d5', '#66221a')[i], crease=20, flip=False)
def hullfaces(m):
    """The outside of the fishing boat's hull: its largest painted piece, and its keel."""
    root = {}
    def find(a):
        root.setdefault(a, a)
        while root[a] != a: root[a] = root[root[a]]; a = root[a]
        return a
    key = lambda p: tuple(np.round(p, 3)); pf = [f for f in m.F if f[0] == 'paint']
    for f in pf:
        for p in f[1][1:]: root[find(key(p))] = find(key(f[1][0]))
    size = {}
    for f in pf: k = find(key(f[1][0])); size[k] = size.get(k, 0) + 1
    big = max(size, key=size.get); return [f for f in pf if find(key(f[1][0])) == big or max(p[1] for p in f[1]) < (.7)]
class Faces(list): pass
def fishing(m):
    """Its hull in clean white paint over the planks, weathered: a waterline, rust below the fittings, chips along the rubbing strake;
    the cabin's roof, floats and lifebuoys red, the drums a workaday blue."""
    for f in m.F:
        reds = [smooth((c[0] - c[1]) / .26) * (1 - smooth((c[1] - c[2] - .06) / .08)) for c in f[3]]; a = float(np.mean(reds)); roof = min(p[1] for p in f[1]) > 3.55 and max(p[1] for p in f[1]) < 4.15 and f[1][0][2] < .3 and max(abs(p[0]) for p in f[1]) > .3; snap = a > (.12 if roof else .5)
        for i, c in enumerate(f[3]):
            if 0 < a and f[0] != 'boards' and (c[1] - c[2]) < .1 and c[0] >= c[1]: c = lerp(V(c), V(c[0]) * V(1, .99, .97), 1) if not snap else V(max(c[0], .7), .45, .40)
            c = V(c); r, g, b = c; w = smooth((r - g) / .26) * (1 - smooth((g - b - .06) / .08)); f[3][i] = tuple(np.clip(lerp(c, V(.70, .20, .13) * (r / .78) ** 1.2, w), 0, 1))
            if b - r > .06: f[3][i] = tuple(np.clip(lerp(c, V(.10, .27, .47) * (b / .66), smooth((b - r) / .16)), 0, 1))
    hull = hullfaces(m); ids = {id(f) for f in hull}
    rest = [f for f in m.F if id(f) not in ids]; Y0, Y1, Y2 = 1.02, 1.10, 1.32
    for y in (Y0, Y1) + (() if m.far else (Y2,)): hull = split(m, hull, y)
    tree = BVHTree.FromPolygons(*(lambda P: (P, [tuple(range(a, a + n)) for a, n in OFF]))([Vector(p) for f in hull for p in f[1]])) if not (OFF := []) and [OFF.append((sum(len(q[1]) for q in hull[:i]), len(f[1]))) for i, f in enumerate(hull)] else None
    for f in hull:
        mid = np.mean([p[1] for p in f[1]]); new = []
        for p, c in zip(f[1], f[3]):
            k = .62 + .38 * min(1, sum(c) / 3 / .94)
            if mid < Y0: q = V(.40, .13, .10) * (.9 + .1 * math.sin(p[2] * 2.3 + p[1] * 5))
            elif mid < Y1: q = V(.13, .17, .23)
            else: q = lerp(V(.70, .69, .58), V(.975, .965, .935), smooth((p[1] - Y1 + .03) / .30)) * (1 - .02 * (1 + math.sin(p[2] * 3.1 + p[1] * 4)))
            new.append(tuple(np.clip(q * k, 0, 1)))
        f[3] = new
    if m.far:
        ref = M(1); ref.load(os.path.join(BOATS, 'fishing-boat.obj')); full = Faces(hullfaces(ref)); full.at = []; a = 0
        for f in full: full.at.append((a, len(f[1]))); a += len(f[1])
        tree = BVHTree.FromPolygons([Vector(p) for f in full for p in f[1]], [tuple(range(a, a + n)) for a, n in full.at])
        for f in m.F:
            if f[0] == 'paint' and max(p[1] for p in f[1]) < .95: f[3] = [V(.40, .13, .10)] * len(f[1])
        m.F = [f for f in m.F if f[0] != 'paint' or max(p[1] for p in f[1]) < .95 and abs(np.mean([p[0] for p in f[1]])) < .14 or tree.find_nearest(Vector(np.mean([V(p) for p in f[1]], axis=0)))[3] > .10]; plainhull(m, full, Y1); return
    m.F = rest + hull
    def on(s, y, z, off):
        h = tree.ray_cast(Vector((s * 4, y, z)), Vector((-s, 0, 0)))
        if h[0] is None: return None, None
        n = V(h[1]); n = n if n[0] * s > 0 else -n; return V(h[0]) + n * off, n
    rng = random.Random(4); paint = V(.965, .955, .92)
    for s in (-1, 1):
        for z, top, ln, w in ((-3.05, 2.38, .85, .10), (-1.9, 2.18, .55, .07), (-.75, 2.04, .72, .09), (.35, 1.98, .5, .07), (1.35, 1.98, .66, .09), (3.0, 2.06, .5, .08), (3.95, 2.1, .7, .11)):    # rust running down from the fittings
            G, C = [], []
            for i in range(6):
                t = i / 5; y = top - ln * t; row = []
                for x in (-1, -.3, .3, 1):
                    p, n = on(s, y, z + x * w * (.5 - .32 * t) + .012 * math.sin(i * 1.9 + z), .004)
                    if p is not None: row.append(p)
                if len(row) == 4: G.append(row); C.append(t)
            if len(G) > 2: m.grid(G, 'paint', lambda i, j: [tuple(lerp(paint, V(.52, .29, .15), (.0 if q in (0, 3) else 1) * (1 - C[r]) ** 1.1 * .85)) for r, q in ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))], flip=s > 0, crease=80, ao=0, cast=False)
        for _ in range(26):    # paint chipped to the grey wood, most of it up by the strake and round the stem
            z = rng.uniform(-3.9, 4.0); y = (1.98 + .045 * max(0, -z) ** 1.6) - rng.random() ** 2 * .7; r = rng.uniform(.018, .05); P = []
            for i in range(6): a = i * math.pi / 3; q = r * rng.uniform(.5, 1.15); p, n = on(s, y + q * .5 * math.sin(a), z + q * 1.7 * math.cos(a), .0045); P.append(p)
            if all(p is not None for p in P) and np.ptp([p[0] for p in P]) < .08: m.piece(P, [list(range(6))], 'paint', rng.choice(('#a8a092', '#b5ad9e', '#978b7a')), flip=s < 0, ao=0, cast=False)


MODELS = {
    'pickup-rusty': (LAND, truck, ["A pickup of the 1940s, rusted through. Front to the north (-z), wheels on the ground at y 0."], {}),
    'pickup': mend(LAND, 'pickup', pickup), 'yacht-sailing': mend(BOATS, 'yacht-sailing', ketch, ketch_far), 'fishing-boat': mend(BOATS, 'fishing-boat', fishing),
}
