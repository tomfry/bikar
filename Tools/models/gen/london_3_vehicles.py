"""London's black cab, New Routemaster and river boats, made in code: writes their OBJs (far, full and .hi).

  Blender -b --factory-startup -noaudio --python Tools/models/gen/london_3_vehicles.py -- [name...]      (all when none is named)

vehicles_lib.py is the mesh kit (its frame is the app's: +x east, +y up, +z south, the front to -z; metres). The cab's
body is drawn from the sections in ../black_cab.py's side view, the bus's from ../routemaster.py's levels: their sizes are
those of the models they were first drawn from.
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import vehicles_lib as L
from london_3_tidy import tidy
from vehicles_lib import V, X, Y, Z, WHITE, unit, lerp, smooth, curve, bez, rrect, ngon, rot, frame, wheel
FOLDER = os.path.join(L.CONTENT, 'Maps', 'london', 'models')
BLACK = '#17181a'
L.FONT.setdefault('X', [(0, 0, 2, 4), (0, 4, 2, 0)]); L.FONT.setdefault('J', [(0, .6, .5, 0, 1.5, 0, 2, .6, 2, 4)]); L.FONT.setdefault('Z', [(0, 4, 2, 4, 0, 0, 2, 0)])


def skin(m, mats):
    """A ray caster over the pieces made so far in `mats`."""
    P, F = [], []
    for f in m.F:
        if f[0] in mats: F.append(range(len(P), len(P) + len(f[1]))); P += [Vector(p) for p in f[1]]
    T = BVHTree.FromPolygons(P, [list(f) for f in F])
    def hit(o, d):
        h = T.ray_cast(Vector(o), Vector(d)); return (V(h[0]), V(h[1])) if h[0] is not None else None
    return hit


# MARK: What's inside, seen through the open windows of the full versions

WALL, FLOOR, CEIL, CLOTH, TRIM, POLE = '#6c6a68', '#4a4b4e', '#aeaaa2', '#33425f', '#24262b', '#c8a040'
def opened(m): return m.level > 0
def facing(m, pts, to, col, mat='plain', **k):
    """One flat face, turned towards `to`."""
    P = [V(p) for p in pts]; n = sum((np.cross(P[i] - P[0], P[i + 1] - P[0]) for i in range(1, len(P) - 1)), np.zeros(3))
    m.piece(P if n @ V(to) > 0 else P[::-1], [list(range(len(P)))], mat, col, flip=False, **k)
def bends(P):
    """Which points of a closed loop it turns at: the others lie on straight runs and can go."""
    keep = []
    for i in range(len(P)):
        a = P[keep[-1]] if keep else P[-1]; b = P[(i + 1) % len(P)]
        if unit(P[i] - a) @ unit(b - P[i]) < .99995: keep.append(i)
    return keep
def frit(m, pane, out, w=.045):
    """The glass left out but for a dark band `w` wide round its edge. `out`: the way it faces."""
    g = np.array([[V(p) for p in r] for r in pane]); nu, nv = g.shape[:2]
    cu = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(g[:, nv // 2], axis=0), axis=1))]); cv = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(g[nu // 2], axis=0), axis=1))])
    def at(u, v):
        i = min(max(int(np.searchsorted(cu, u, 'right')) - 1, 0), nu - 2); j = min(max(int(np.searchsorted(cv, v, 'right')) - 1, 0), nv - 2)
        a, b = (u - cu[i]) / (cu[i + 1] - cu[i]), (v - cv[j]) / (cv[j + 1] - cv[j]); return lerp(lerp(g[i, j], g[i, j + 1], b), lerp(g[i + 1, j], g[i + 1, j + 1], b), a)
    edge = [(0, j) for j in range(nv)] + [(i, nv - 1) for i in range(1, nu)] + [(nu - 1, j) for j in range(nv - 2, -1, -1)] + [(i, 0) for i in range(nu - 2, 0, -1)]
    edge = [edge[k] for k in bends([g[i, j] for i, j in edge])]; A = [g[i, j] for i, j in edge]; B = [at(min(max(cu[i], w), cu[-1] - w), min(max(cv[j], w), cv[-1] - w)) for i, j in edge]
    n = sum(np.cross(A[k] - A[k - 1], B[k] - A[k]) for k in range(len(A))); m.grid([A, B], 'glass', '#80868c', closed_v=True, ao=.3, crease=80, flip=bool(n @ V(out) < 0))
def seat(m, x, z, y0, y1, w, col, head=(0,), cushion=None, depth=.44, t=.09, lean=.16, posts=False):
    """A seat facing the front: its leaning back (w: half its width) and its headrests; `cushion`: that one's top."""
    h = y1 - y0; back = [(-w, 0), (w, 0), (w, h * .86), (w - .07, h), (-w + .07, h), (-w, h * .86)]; n = len(back)
    P = [V(x + a, y0 + b, z + b * lean + d) for d in (0, t) for a, b in back]
    m.piece(P, [list(range(n)), list(range(2 * n - 1, n - 1, -1))] + [[i, i + n, (i + 1) % n + n, (i + 1) % n] for i in range(1, n)], 'plain', col, crease=30, flip=False if np.cross(P[1] - P[0], P[2] - P[0])[2] < 0 else True)
    for q in head:
        a, up = .115, .035 if posts else -.004; c = V(x + q, y1 + up, z + (h + up) * lean + .012); H = [c + V(sx * a * (.8 if k else 1), k * .17, k * .17 * lean + d) for d in (0, .065) for sx, k in ((-1, 0), (1, 0), (1, 1), (-1, 1))]
        m.piece(H, [[0, 1, 2, 3], [7, 6, 5, 4], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]] + ([[0, 4, 5, 1]] if posts else []), 'plain', col, crease=30, flip=False if np.cross(H[1] - H[0], H[2] - H[0])[2] < 0 else True)
        if posts: m.box(c + V(0, -.03, .03), (.09, .09, .016), 'chrome', '#909090')
    if cushion:
        c = V(x, cushion, z); a, b = c + V(-w, 0, .05), c + V(w, 0, .05); d, e = c + V(w, .01, -depth), c + V(-w, .01, -depth); k = V(0, -.13, 0)
        facing(m, [a, b, d, e], (0, 1, 0), col); facing(m, [d, e, e + k, d + k], (0, 0, -1), col)
        for q, r, s_ in ((b, d, 1), (a, e, -1)): facing(m, [q, r, r + k, q + k], (s_, 0, 0), col)
def steering(m, c, r, tilt, foot):
    d = V(0, math.sin(math.radians(tilt)), math.cos(math.radians(tilt))); R = frame(d); c = V(c); n = 12
    m.tube([c + R @ V(r * math.cos(a), r * math.sin(a), 0) for a in (2 * math.pi * k / n for k in range(n))], .017, 4, 'plain', TRIM, closed=True, crease=95)
    m.box(c - d * .02, (2 * r - .02, .045, .02), 'plain', TRIM, R=np.column_stack([X, np.cross(d, X), d])); m.tube([c - d * .02, V(foot)], .025, 4, 'plain', TRIM, caps=False)


# MARK: The cab

def cabin(top, glass, w=0.875, floor=0.27, belt=1.17, roof=0.72, bulge=0.012):
    return [(0, floor), (w - .10, floor), (w, floor + .09), (w + bulge, .66), (w, belt), (w - .035, belt + .04), (roof + .04, glass), (roof + .005, glass + .045), (roof - .11, top - .04), (roof * .5, top - .004), (0, top)]
def bonnet(w, floor, wing, top, half):
    return [(0, floor), (w - .10, floor), (w, floor + .09), (w + .012, (floor + wing) / 2 + .05), (w - .02, wing - .07), (w - .13, wing), (half + .12, wing - .03), (half + .04, wing + .01), (half, top - .03), (half * .5, top), (0, top + .01)]
def squashed(p, kx, kz, about): return [(x * kx, about + (z - about) * kz) for x, z in p]
def between(a, b, t): return [(xa + (xb - xa) * t, za + (zb - za) * t) for (xa, za), (xb, zb) in zip(a, b)]
SCUTTLE = [(0, .27), (.775, .27), (.875, .36), (.887, .66), (.875, 1.14), (.835, 1.18), (.79, 1.20), (.755, 1.215), (.67, 1.225), (.36, 1.235), (0, 1.24)]
REAR_FOOT = [(0, .31), (.74, .31), (.84, .40), (.852, .66), (.84, 1.14), (.80, 1.17), (.76, 1.185), (.73, 1.19), (.65, 1.20), (.35, 1.21), (0, 1.215)]
HEADER = cabin(1.79, 1.68, belt=1.16, roof=.69)
SCREEN_MID = between(SCUTTLE, HEADER, .58); SCREEN_MID[:7] = cabin(0, 0, belt=1.15)[:6] + [(.83, 1.21)]
NOSE = bonnet(.82, .36, .88, 1.03, .31)
SECTIONS = [(-2.27, squashed(NOSE, .88, .90, .70)), (-2.23, NOSE), (-2.02, bonnet(.875, .30, .92, 1.07, .37)), (-1.58, bonnet(.89, .27, .99, 1.115, .46)), (-1.25, bonnet(.885, .27, 1.08, 1.165, .56)),
            (-1.11, SCUTTLE), (-.79, SCREEN_MID), (-.56, HEADER), (-.04, cabin(1.84, 1.69)), (.10, cabin(1.84, 1.69)), (.95, cabin(1.84, 1.69)), (1.04, cabin(1.835, 1.69)), (1.56, cabin(1.78, 1.65, w=.87, roof=.70)),
            (1.70, cabin(1.70, 1.58, w=.86, floor=.29, roof=.66)), (2.02, REAR_FOOT), (2.17, squashed(REAR_FOOT, .985, .95, .66)), (2.24, squashed(REAR_FOOT, .95, .84, .66)), (2.27, squashed(REAR_FOOT, .88, .74, .66))]


def cab(m):
    WZ, WR, AR = (-1.58, 1.33), .34, .42
    # The skin: stations nose to tail, at each a section from the floor's edge up to the roof's middle.
    arch = m.n((0, 60, 120, 180), (0, 18, 38, 60, 80, 100, 120, 142, 162, 180), (0, 11, 23, 35, 47, 59, 71, 83, 97, 109, 121, 133, 145, 157, 169, 180))
    zs = {round(w - AR * math.cos(math.radians(a)), 4) for w in WZ for a in arch}
    keys = [-2.02, -1.11, -.56, .10, .95, 1.56, 2.02] if m.far else [s[0] for s in SECTIONS]
    for z in keys:
        if all(abs(z - q) > .03 for q in zs) or z in (-1.11, -.79, -.56, -.04, .10, .95, 1.04, 1.56, 1.70, 2.02): zs = {q for q in zs if abs(q - z) > .028 or min(abs(abs(q - w) - AR) for w in WZ) < 1e-3} | {z}
    zs |= {-2.27, 2.27}
    if not m.far: zs |= {-2.255, -2.13, -1.02, -.90, -.68, -.45, .5, 1.3 if False else 1.17, 1.80, 1.91, 2.10, 2.258}
    if m.hi: zs |= {-2.18, -1.07, -.95, -.84, -.73, -.62, -.5, -.3, .3, .72, 1.63, 1.86, 1.96, 2.06, 2.21}
    zs = sorted(zs); zs = [z for i, z in enumerate(zs) if i == 0 or z - zs[i - 1] > .008]
    rows = m.n([1, 2, 4, 5, 6, 8, 10], [1, 1.55, 2, 2.5, 3, 3.5, 4, 4.5, 5, 5.5, 6, 6.5, 7, 7.5, 8, 9, 10], [1, 1.35, 1.7, 2, 2.35, 2.7, 3, 3.33, 3.66, 4, 4.25, 4.5, 4.75, 5, 5.33, 5.66, 6, 6.25, 6.5, 6.75, 7, 7.33, 7.66, 8, 8.5, 9, 9.5, 10])
    col = [[(s[0], s[1][k][0]) for s in SECTIONS] for k in range(11)], [[(s[0], s[1][k][1]) for s in SECTIONS] for k in range(11)]
    def section(z):
        px = [curve(c, z) for c in col[0]]; py = [curve(c, z) for c in col[1]]
        def at(r):
            k = min(int(r), 9); t = r - k
            if t < 1e-6: return px[k], py[k]
            if k == 5: return lerp(px[5], px[6], t), lerp(py[5], py[6], t)
            a, b, c, d = max(k - 1, 0), k, k + 1, min(k + 2, 10)
            f = lambda q: .5 * (2 * q[b] + (q[c] - q[a]) * t + (2 * q[a] - 5 * q[b] + 4 * q[c] - q[d]) * t * t + (3 * q[b] - q[a] - 3 * q[c] + q[d]) * t ** 3) * .6 + .4 * lerp(q[b], q[c], t)
            return f(px), f(py)
        return at
    G = [[None] * len(zs) for _ in rows]; inarch = []
    for j, z in enumerate(zs):
        at = section(z); w = min(WZ, key=lambda q: abs(q - z)); d = AR * AR - (z - w) ** 2; a = d > -1e-6; inarch.append(a and d > 1e-4)
        lo = at(2)[1]; hi = at(4)[1]; floor = max(lo, WR + math.sqrt(max(d, 0))) if a else lo
        for i, r in enumerate(rows):
            x, y = at(r)
            if a and floor > lo:
                if r < 2: x, y = (at(2)[0] - .035, floor) if r > 1 else (at(2)[0] - .30, floor + .02)
                elif r <= 4:
                    t = (y - lo) / (hi - lo); y = lerp(floor, hi, t)
                    x += .022 * (1 - smooth(t * 2.6))        # the arch's lip stands out a little
            G[i][j] = V(max(x, 0) if r < 10 else 0, y, z)
    nu, nv = len(rows), len(zs)
    jz = lambda z: min(range(nv), key=lambda j: abs(zs[j] - z)); ir = lambda r: min(range(nu), key=lambda i: abs(rows[i] - r))
    side = [(-.56 if m.far else -.79, -.04 if not m.far else .10), (.10, .95), (1.04 if not m.far else .95, 1.56)]; ends = [(-1.11, -.56), (1.70 if not m.far else 1.56, 2.02)]
    cells = {}
    for k, (a, b) in enumerate(side):
        for j in range(jz(a), jz(b)):
            for i in range(ir(5), ir(6)): cells[(i, j)] = ('s', k)
    top0 = 7 if not m.far else 6
    for k, (a, b) in enumerate(ends):
        for j in range(jz(a), jz(b)):
            for i in range(ir(top0), nu - 1): cells[(i, j)] = ('e', k)
    P = [p for r in G for p in r]; idx = lambda i, j: i * nv + j; F, mt = [], []
    for i in range(nu - 1):
        for j in range(nv - 1):
            if (i, j) in cells: continue
            F.append([idx(i, j), idx(i, j + 1), idx(i + 1, j + 1), idx(i + 1, j)]); mt.append('dark' if rows[i] < 2 and (inarch[j] or inarch[j + 1]) and not (rows[i] > 1.3 and False) else 'body')
    for j, dz in ((0, -.03), (nv - 1, .03)):                     # the nose and the tail closed, a little domed
        ring = [idx(i, j) for i in range(nu)]; prev = ring
        for t in m.n((0,), (.55, 0), (.75, .5, .25, 0)):
            new = []
            for i in range(nu): p = G[i][j]; P.append(V(p[0] * t, p[1], p[2] + dz * (1 - t * t))); new.append(len(P) - 1)
            for i in range(nu - 1):
                q = [prev[i], prev[i + 1], new[i + 1], new[i]]; F.append(q if j else q[::-1]); mt.append('body')
            prev = new
    if True:
        o = len(P); Q = P + [p * V(-1, 1, 1) for p in P]; m.piece(Q, [f for f in F] + [[o + x for x in f[::-1]] for f in F], lambda n: mt[n % len(mt)], WHITE, crease=42, flip=False)
    gn = lambda i, j: unit(np.cross(G[min(i + 1, nu - 1)][j] - G[max(i - 1, 0)][j], G[i][min(j + 1, nv - 1)] - G[i][max(j - 1, 0)]) * -1)
    if gn(ir(4) - 1, jz(.5))[0] < 0: g0 = gn; gn = lambda i, j: -g0(i, j)
    dn = 0 if m.far else .014; panes = []
    for k, (a, b) in enumerate(side):
        j0, j1, i0, i1 = jz(a), jz(b), ir(5), ir(6); pane = [[G[i][j] - gn(i, j) * dn for j in range(j0, j1 + 1)] for i in range(i0, i1 + 1)]
        for _ in m.sides():
            k0 = len(m.F); m.grid(pane, 'glass', lambda i, j: '#ffffff', ao=.3, flip=True, crease=80); panes += m.F[k0:]
            if m.far: continue
            if opened(m): frit(m, pane, (1, 0, 0), .035)
            edge = [G[i0][j] for j in range(j0, j1 + 1)] + [G[i][j1] for i in range(i0 + 1, i1 + 1)] + [G[i1][j] for j in range(j1 - 1, j0 - 1, -1)] + [G[i][j0] for i in range(i1 - 1, i0, -1)]
            m.tube(edge, .012, m.n(3, 5, 6), 'dark', WHITE, closed=True)
    for k, (a, b) in enumerate(ends):
        j0, j1, i0 = jz(a), jz(b), ir(top0); half = [[G[i][j] - gn(i, j) * dn for j in range(j0, j1 + 1)] for i in range(i0, nu)]; full = half + [[p * V(-1, 1, 1) for p in r] for r in half[-2::-1]]
        k0 = len(m.F); m.grid(full, 'glass', WHITE, ao=.3, flip=True, crease=80); panes += m.F[k0:]
        if m.far: continue
        if opened(m): frit(m, full, (0, .5, 1 if k else -1), .04)
        e = [G[i][j0] for i in range(nu - 1, i0 - 1, -1)] + [G[i0][j] for j in range(j0 + 1, j1 + 1)] + [G[i][j1] for i in range(i0 + 1, nu)]
        m.tube(e + [p * V(-1, 1, 1) for p in e[-2:0:-1]], .013, m.n(3, 5, 6), 'dark', WHITE, closed=True)
    m.box((0, .40, 0), (1.30, .26, 3.9), 'dark', '#808080', ao=0)
    for z in WZ:
        for _ in m.sides(): wheel(m, (.775, WR, z), WR, .20, .215, side=1, face='#ffffff', cap='#e8ebef', rubber=WHITE, style='cap')
    hit = skin(m, ('body',)); nose = lambda x, y: hit((x, y, -4), (0, 0, 1)); tail = lambda x, y: hit((x, y, 4), (0, 0, -1)); flank = lambda y, z: hit((3, y, z), (-1, 0, 0))
    fz = nose(0, .72)[0][2]
    # The face: a tall chrome-framed grille of upright bars, round lamps in dark housings, the bumper and its plate.
    if m.far:
        m.box((0, .72, fz - .005), (.52, .42, .02), 'chrome'); m.box((0, .72, fz - .018), (.42, .32, .012), 'dark')
    else:
        m.prism(rrect(.58, .46, .09, m.n(1, 4, 6)), -.05, .035, 'chrome', WHITE, axis=-Z, up=Y, bevel=.014, at=(0, .72, fz)); m.prism(rrect(.50, .38, .07, 4), 0, .038, 'dark', WHITE, axis=-Z, up=Y, at=(0, .72, fz))
        n = m.n(0, 9, 13)
        for i in range(n): x = lerp(-.215, .215, i / (n - 1)); m.box((x, .72, fz - .043), (.012, .33 if abs(x) < .2 else .29, .014), 'chrome', WHITE, ao=.5)
        m.box((0, .72, fz - .049), (.46, .016, .012), 'chrome'); m.lathe([(0, .045), (.014, .042), (.018, .03), (.018, 0)], 20, 'chrome', at=(0, .985, nose(0, .985)[0][2]), axis=-Z, flip=False)
    for _ in m.sides():
        p, n = nose(.575, .75); c = V(.575, .75, p[2] - .012)
        if m.far: m.lathe([(-.05, .13), (.03, .12), (.035, 0)], 8, 'headlamp', at=c, axis=-Z, flip=False)
        else:
            q = m.n(8, 20, 32); m.lathe([(-.14, .140), (.012, .140), (.030, .134), (.034, .122), (.020, .112)], q, 'chrome', at=c, axis=-Z, flip=False)
            m.lathe([(-.02, .124), (.016, .112), (.018, .100)], q, 'dark', at=c, axis=-Z, flip=False)
            m.lathe([(.014, .108), (.030, .085), (.040, .050), (.043, 0)], q, 'headlamp', lambda i, j: ('#b8b8b0', '#dededa', '#ffffff')[min(i, 2)], at=c, axis=-Z, flip=False, crease=80)
            x = .60; r, nn = nose(x, .565); m.prism(rrect(.17, .055, .024, 3), -.03, .012, 'plate_rear', '#f0a030', axis=-Z, up=Y, bevel=.006, at=(x, .565, r[2]))
    def bumper(sgn, y0, y1, z0, back, plate):
        h = y1 - y0; r = h / 2; xs = [0, .36, .62, .78, .86]; pts = bez([V(x, (y0 + y1) / 2, sgn * (z0 - back * (x / .86) ** 2.5)) for x in xs], m.n(3, 8, 14)); line = [p * V(-1, 1, 1) for p in pts[:0:-1]] + pts
        if m.far: m.tube(line, r, 4, 'bumper', up=Y, flat=1); return
        prof = [(-.10, -r * .9), (-.02, -r), (.0, -r * .72), (.006, -r * .2), (.006, r * .2), (.0, r * .72), (-.02, r), (-.10, r * .9)]; G2 = []
        for i, p in enumerate(line):
            d = unit((line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)])); o = unit(np.cross(d, Y)); o = o if o[2] * sgn > 0 else -o; G2.append([p + o * a + Y * b for a, b in prof])
        m.grid(G2, 'bumper', WHITE, cap=(True, True), flip=None, crease=50); s2 = [p + V(0, r * .30, sgn * .008) for p in line]; m.tube(s2, .008, 5, 'chrome', WHITE)
    bumper(-1, .28, .48, -fz + .08 if True else 0, .30, None); rz = tail(0, .70)[0][2]; bumper(1, .32, .48, rz + .07, .26, None)
    pz = fz - .092
    m.box((0, .405, pz), (.52, .11, .012), 'plate_front', bevel=.003); m.box((0, .625, rz + .012), (.52, .11, .014), 'plate_rear', bevel=.003)
    if not m.far:
        for x, t in ((0, 'LTX 47'),):
            m.text(t, (0, .405, pz - .0075), np.column_stack([-X, Y, -Z]), .072, 'dark', WHITE, w=.42); m.text(t, (0, .625, rz + .0205), np.column_stack([X, Y, Z]), .072, 'dark', WHITE, w=.42)
        m.box((0, .335, pz + .012), (.62, .05, .02), 'dark'); m.box((0, .70, rz + .02), (.30, .025, .035), 'chrome', bevel=.006)
    # Tail lamps, handles, mirrors, wipers, shut lines, the sills' strips.
    for _ in m.sides():
        p = tail(.625, .92)[0]
        if m.far: m.box((.625, .92, p[2]), (.15, .28, .03), 'tail')
        else:
            m.prism(rrect(.175, .305, .03, 3), -.05, .012, 'chrome', axis=Z, up=Y, bevel=.005, at=(.625, .92, p[2])); m.prism(rrect(.15, .28, .024, 3), 0, .024, 'tail', lambda f: WHITE, axis=Z, up=Y, bevel=.008, at=(.625, .92, p[2]))
            m.box((.625, .87, p[2] + .025), (.13, .05, .004), 'plate_front', '#f4f4f0', ao=0)
    if m.far:
        m.box((0, 1.855, -.44), (.58, .15, .12), 'sign'); return dict(reach=.8, strength=.6, ground=0, dirt=(.1, .5, '#6b5b48', .2))
    gap = lambda ij, w=.010: m.ribbon([G[i][j] for i, j in ij], [gn(i, j) for i, j in ij], w, 'dark', '#606060', off=.0025, ao=0)
    r2, r5 = ir(2), ir(5); rh = ir(6)
    for _ in m.sides():
        j0, j1, j2, j3 = jz(-.90 if not m.far else 0), jz(.03 if False else -.04), jz(.10), jz(1.00 if False else .95)
        for j in (j0, j1, j3): gap([(i, j) for i in range(r2 + 1, r5 + 1) if zs[j] < .9 or G[i][j][1] > .80])
        gap([(r2 + 1, j) for j in range(j0, j2 + 1)]); gap([(r2 + 1, j) for j in range(j2, j3 + 1) if not inarch[j]])
        jb = [j for j in range(jz(-2.13), jz(-1.11) + 1)]; gap([(ir(7.5), j) for j in jb])
        for y, z in ((.98, -.17), (.98, .82)):
            p = flank(y, z)[0]; m.box(p + X * .002, (.012, .055, .19), 'dark', '#808080', bevel=.003, ao=0); m.tube([p + V(-.006, 0, -.085), p + V(.024, 0, -.07), p + V(.027, 0, 0), p + V(.024, 0, .07), p + V(-.006, 0, .085)], .011, 6, 'chrome', WHITE, flat=1.3)
        p = flank(1.19, -.80)[0]; q = p + V(.02, .10, -.02); m.tube([p + V(-.03, -.02, .02), p + V(.012, .05, 0), q], .012, 6, 'dark'); m.box(q + V(-.005, .045, .0), (.075, .15, .085), 'body', bevel=.024); m.box(q + V(-.005, .045, .0435), (.055, .12, .004), 'glass', '#ffffff', bevel=0)
        sill = [G[r2][j] + gn(r2, j) * .010 for j in range(nv) if WZ[0] + AR < zs[j] < WZ[1] - AR]; m.tube(sill, .016, 6, 'dark', '#b0b0b0')
    glaze = skin(m, ('glass',)); on = lambda x, z, up: (lambda h: h[0] + V(0, up, -up * .7) if h else None)(glaze((x, 4, z), (0, -1, 0)))
    for x0, x1 in ((.50, .06), (-.10, -.52)):      # the wipers, parked across the foot of the screen
        a = G[ir(9)][jz(-1.11)] * V(0, 1, 1) + V(x0, .012, .0); q = [on(lerp(x0, x1, t), lerp(-1.05, -.93, t), .016) for t in (.12, .4, .7, 1)]
        if any(w is None for w in q): continue
        m.tube([a] + q[1:3], .008, 5, 'dark'); m.tube(q, .009, 4, 'dark')
    # the light for hire, on the roof
    ry = hit((0, 4, -.44), (0, -1, 0))[0][1]
    m.prism([(-.29, 0), (.29, 0), (.275, .105), (.255, .125), (-.255, .125), (-.275, .105)], -.06, .06, 'sign', WHITE, axis=Z, up=Y, bevel=.014, steps=2, at=(0, ry - .012, -.44)); m.box((0, ry, -.44), (.62, .024, .15), 'dark', bevel=.006)
    for s in (1, -1): m.text('TAXI', (0, ry + .056, -.44 + s * .0615), np.column_stack([X * s, Y, Z * s]), .078, 'dark', WHITE, weight=.2)
    m.tube([(.45, ry - .03, 1.2), (.45, ry + .01, 1.2), (.45, ry + .20, 1.42)], .005, 4, 'dark')
    m.tube([(-.42, .27, 1.9), (-.42, .26, 2.34)], .024, m.n(4, 8, 12), 'chrome', '#909090')
    if opened(m):
        gone = {id(f) for f in panes}; m.F = [f for f in m.F if id(f) not in gone]
        # The lining, 3 cm inside the skin, open where the windows are; the floor, the dash and the shelf under the back window.
        rr, zz = [3, 4, 5, 6, 7, 8.5, 10], [-1.11, -.79, -.56, -.04, .10, .95, 1.04, 1.56, 1.70, 2.02]
        q = lambda r, z: (lambda p: V(max(p[0], 0) if r < 10 else 0, p[1], p[2]))(G[ir(r)][jz(z)] - gn(ir(r), jz(z)) * .03)
        for _ in m.sides():
            for a, b in zip(rr, rr[1:]):
                for c, d in zip(zz, zz[1:]):
                    mid = (c + d) / 2
                    if a == 5 and any(u <= mid <= v for u, v in side) or a >= 7 and any(u <= mid <= v for u, v in ends): continue
                    P = [q(a, c), q(a, d), q(b, d), q(b, c)]; facing(m, P, V(0, 1.2, mid) - sum(P) / 4, CEIL if a >= 6 else WALL)
            facing(m, [(0, .56, -1.3), (.84, .56, -1.3), (.84, .56, 1.2), (0, .56, 1.2)], Y, FLOOR); facing(m, [(0, 1.13, 1.5), (.83, 1.13, 1.5), (.79, 1.13, 2.1), (0, 1.13, 2.1)], Y, TRIM)
            facing(m, [(0, 1.20, -1.10), (.80, 1.17, -1.10), (.83, 1.13, -.86), (0, 1.17, -.86)], Y, TRIM); facing(m, [(0, 1.17, -.86), (.83, 1.13, -.86), (.83, .56, -.92), (0, .56, -.92)], Z, TRIM)
        for x in (.36, -.36): seat(m, x, -.12, .84, 1.36, .23, '#4a4d55', cushion=.86, posts=True)
        m.prism(rrect(.34, .10, .04, 2), -.06, .05, 'plain', TRIM, axis=Z, up=Y, at=(.36, 1.18, -.88)); steering(m, (.36, 1.17, -.66), .18, 24, (.36, 1.08, -.90))
        m.box((0, .86, .16), (1.62, .62, .03), 'plain', TRIM); m.box((0, 1.655, .16), (1.40, .025, .025), 'plain', TRIM)          # the partition behind the driver: solid below, a rail at its head
        for x in (-.52, 0, .52): m.box((x, 1.41, .16), (.02, .49, .02), 'plain', TRIM)
        seat(m, 0, 1.24, .86, 1.36, .54, '#4a4d55', head=(-.34, .34), cushion=.88, depth=.42, posts=True)
    return dict(reach=.9, strength=.75, ground=0, dirt=(.1, .6, '#6b5b48', .3))


# MARK: The bus

HW, FZ, RZ, CF, CR = 1.26, -5.61, 5.61, .60, .92
BUS_AXLES, BUS_R, BUS_AR = (-2.95, 3.05), .50, .565
UPPER = [-4.35, -3.15, -1.95, -.75, .45, 1.65, 2.85, 4.05]
LOWER = {1: [-3.60, -2.35, -1.10, .15, 1.40, 2.65], -1: [-3.30, -2.10, .95, 2.20, 3.30]}


def bus(m):
    # round the bus from the middle of its front: the offside (+x), the back, the nearside
    CUT = [15, 30, 45, 60, 75] if m.lite else [11, 23, 34, 45, 56, 67, 79]; cut = lambda r: [x for x in r if x[0] not in ((.36, .62, 1.56, 2.30, 3.00, 4.35) if m.lite else (.36, .62, 1.56, 2.30, 3.00))]
    cf, cr = m.n([30, 60], CUT, [i * 7.5 for i in range(1, 12)]), m.n([30, 60], CUT, [i * 7.5 for i in range(1, 12)])
    arch = m.n([], [0, 30, 60, 90, 120, 150, 180] if m.lite else [0, 22, 45, 68, 90, 112, 135, 158, 180], [i * 12 for i in range(16)])
    zs = {round(w - BUS_AR * math.cos(math.radians(a)), 4) for w in BUS_AXLES for a in arch}
    pil = [] if m.far else UPPER + LOWER[1] + LOWER[-1]
    def sidez(s):
        q = set(zs)
        for z in ([] if m.far else UPPER + LOWER[s]):
            e = {round(z - .035, 4), round(z + .035, 4)}; q = {k for k in q if all(abs(k - x) > .03 for x in e) or any(abs(abs(k - w) - BUS_AR) < 1e-3 for w in BUS_AXLES)} | e
        q |= {3.75} if s > 0 else set()
        return [z for z in sorted(q) if FZ + CF + .02 < z < RZ - CR - .02]
    C = [('front', x) for x in m.n([], [.33], [.22, .44])] + [('fo', a) for a in [0] + cf] + [('off', FZ + CF)] + [('off', z) for z in sidez(1)] + [('ro', a) for a in [0] + cr] + [('rear', HW - CR)] + ([('rear', 0)] if not m.far else [])
    C += [('rear', -(HW - CR))] + [('rn', a) for a in cr] + [('near', RZ - CR)] + [('near', z) for z in sidez(-1)[::-1]] + [('fn', a) for a in [0] + cf] + [('front', -(HW - CF))] + [('front', -x) for x in m.n([], [.33], [.44, .22])] + [('front', 0)]
    def at(c, d):
        k, v = c; w, f, b = max(HW - d, 0), FZ + d, RZ - d; rf, rr = max(CF - d * .6, 0), max(CR - d * .6, 0); rf, rr = min(rf, w), min(rr, w); s_, c_ = math.sin(math.radians(v)), math.cos(math.radians(v))
        if k == 'front': return V(v / (HW - CF) * (w - rf), 0, f)
        if k == 'fo': return V(w - rf + rf * s_, 0, f + rf - rf * c_)
        if k == 'off': return V(w, 0, min(max(v, f + rf), b - rr))
        if k == 'ro': return V(w - rr + rr * c_, 0, b - rr + rr * s_)
        if k == 'rear': return V(v / (HW - CR) * (w - rr), 0, b)
        if k == 'rn': return V(-(w - rr) - rr * s_, 0, b - rr + rr * c_)
        if k == 'near': return V(-w, 0, min(max(v, f + rf), b - rr))
        return V(-(w - rf) - rf * c_, 0, f + rf - rf * s_)
    rows = m.n([(.34, .06), (1.10, 0), (2.02, 0), (2.58, 0), (3.42, 0), (3.96, .04), (4.27, .26), (4.38, .72), (4.39, 1.255)],
               cut([(.32, .10), (.36, .03), (.44, 0), (.62, 0), (.80, 0), (1.10, 0), (1.56, 0), (2.02, 0), (2.30, 0), (2.58, 0), (3.00, 0), (3.42, 0), (3.70, .006), (3.96, .04), (4.14, .13), (4.27, .26), (4.35, .46), (4.385, .72), (4.395, 1.0), (4.40, 1.255)]),
               [(.32, .10), (.335, .05), (.37, .02), (.44, 0), (.62, 0), (.80, 0), (1.10, 0), (1.40, 0), (1.72, 0), (2.02, 0), (2.30, 0), (2.58, 0), (2.86, 0), (3.14, 0), (3.42, 0), (3.60, .002), (3.78, .012), (3.96, .04), (4.07, .085), (4.17, .15), (4.26, .245), (4.32, .36), (4.36, .50), (4.385, .72), (4.395, 1.0), (4.40, 1.255)])
    n = len(C); G = []; well = []
    for y, d in rows:
        r = []
        for j, c in enumerate(C):
            p = at(c, d); yy = y
            if c[0] in ('off', 'near'):
                w = min(BUS_AXLES, key=lambda q: abs(q - p[2])); e = BUS_AR ** 2 - (p[2] - w) ** 2
                if e > -1e-6 and not m.far:
                    lo = max(.32, BUS_R + math.sqrt(max(e, 0)))
                    if y < 1.10: yy = lerp(lo, 1.10, (y - .32) / .78); p = at(c, d if lo < .4 else 0)
            p[1] = yy; r.append(p)
        G.append(r)
    ys = [y for y, _ in rows]; R = lambda y: min(range(len(ys)), key=lambda i: abs(ys[i] - y)); I = {k: R(k) for k in (.80, 1.10, 2.02, 2.58, 3.42)}
    side = {'front': 0, 'fo': 1, 'off': 1, 'ro': 1, 'rear': 0, 'rn': -1, 'near': -1, 'fn': -1}
    def cell(j):
        a, b = C[j], C[(j + 1) % n]; k = a[0] if a[0] == b[0] else ('fo' if {a[0], b[0]} == {'fo', 'off'} else 'fn' if {a[0], b[0]} == {'near', 'fn'} or (a[0] == 'fn') else 'ro' if 'ro' in (a[0], b[0]) else 'rn' if 'rn' in (a[0], b[0]) else 'front' if 'front' in (a[0], b[0]) else a[0])
        p, q = at(a, 0), at(b, 0); return k, (p + q) / 2, np.linalg.norm(q - p)
    cells = [cell(j) for j in range(n)]
    def paint(i, j):
        k, mid, w = cells[j]; y = (ys[i] + ys[i + 1]) / 2; z = mid[2]
        if 2.58 < y < 3.42:
            if k in ('off', 'near') and any(abs(z - u) < .03 and w < .08 for u in UPPER): return 'body'
            if k == 'near' and z > 4.05: return 'body'
            return 'glass'
        if 1.10 < y < 2.02:
            if k == 'off' and (z > 3.74 or any(abs(z - u) < .03 and w < .08 for u in LOWER[1])) or k == 'near' and any(abs(z - u) < .03 and w < .08 for u in LOWER[-1]): return 'body'
            if k == 'ro': return 'glass' if mid[0] < .75 and m.level else 'body'
            return 'glass'
        if 2.02 < y < 2.58: return 'glass' if k == 'rear' or k == 'rn' and mid[0] > -.80 or k == 'ro' and mid[0] < .60 else 'body'
        if .80 < y < 1.10 and not m.far: return 'glass' if k == 'front' or k in ('fo', 'fn') and abs(mid[0]) < 1.0 else 'dark' if k == 'fn' else 'body'
        if m.far and y < 1.1: return 'body'
        if .44 < y < .80 and k in ('fn',) or .62 < y < .80 and k == 'front' and mid[0] < -.33: return 'dark'
        return 'body'
    P = [p for r in G for p in r]; F, mt, panes = [], [], {}
    for i in range(len(rows) - 1):
        for j in range(n):
            q = paint(i, j); f = [i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j]
            if q == 'glass': panes.setdefault((R(.80) if ys[i] < 1.09 else R(1.10) if ys[i] < 2.0 else R(2.02) if ys[i] < 2.5 else R(2.58)), {}).setdefault(j, 0); continue
            F.append(f); mt.append('roof' if False else q)
    m.piece(P, F, lambda k: mt[k], WHITE, crease=45, flip=None)
    def normal(j):
        a, b = at(C[j - 1], 0), at(C[(j + 1) % n], 0); d = unit(b - a); q = V(-d[2], 0, d[0]); p = at(C[j], 0); return q if q @ (p - V(0, 0, p[2] * .98)) > 0 else -q
    top = {R(.80): R(1.10), R(1.10): R(2.02), R(2.02): R(2.58), R(2.58): R(3.42)}
    for i0, js in panes.items():       # each run of glass between pillars: set back, in black rubber
        js = sorted(js); runs = []; seen = opened(m) and i0 in (R(1.10), R(2.58))
        for j in js:
            if runs and runs[-1][-1] == j - 1: runs[-1].append(j)
            else: runs.append([j])
        if len(runs) > 1 and runs[0][0] == 0 and runs[-1][-1] == n - 1: runs[0] = runs.pop() + runs[0]
        for run in runs:
            cs = run + [(run[-1] + 1) % n]; i1 = top[i0]; dn = 0 if m.far else .016
            pane = [[G[i][j] - normal(j) * dn for j in cs] for i in range(i0, i1 + 1)]; mid = cs[len(cs) // 2]
            if seen: frit(m, pane, normal(mid))
            else: m.grid(pane, 'glass', lambda i, j: ['#c4ccd4', '#c4ccd4', '#ffffff', '#ffffff'], ao=.3, crease=80, flip=None if False else bool(1))
            if m.far or i0 == R(2.02): continue
            edge = [G[i0][j] for j in cs] + [G[i][cs[-1]] for i in range(i0 + 1, i1 + 1)] + [G[i1][j] for j in cs[-2::-1]] + [G[i][cs[0]] for i in range(i1 - 1, i0, -1)]
            edge = [edge[k] for k in bends(edge)]
            m.tube(edge, .014, m.n(3, 3, 4), 'dark', WHITE, closed=True, cast=False)
    if opened(m):          # the two saloons: walls, floors and ceilings 6 cm in, the pillars' insides, the seats, the poles, the driver's place
        straight = {k: [c for c in C if c[0] == k] for k in ('off', 'near')}
        ring = [c for c in C if c[0] not in straight or c in (straight[c[0]][0], straight[c[0]][-1])]; ring = [c for c in ring if c[0] != 'front' or abs(c[1]) in (0, HW - CF)]
        loop = lambda y, d=.06: [at(c, d) + Y * y for c in ring]; o = V(0, 0, 0)
        for y0, y1, col in ((.66, 1.10, WALL), (2.02, 2.21, CEIL), (2.27, 2.58, WALL), (3.42, 3.80, CEIL)):
            a, b = loop(y0), loop(y1); n0 = np.cross(a[1] - a[0], b[0] - a[0]); m.grid([a, b], 'plain', col, closed_v=True, crease=50, flip=bool(n0[2] < 0))
        for y, up, col in ((.66, 1, FLOOR), (2.21, -1, CEIL), (2.27, 1, FLOOR), (3.80, -1, CEIL)):
            a = loop(y)
            for i in range(1, len(a) - 1): facing(m, [a[0], a[i], a[i + 1]], Y * up, col)
        for lo, hi_ in ((1.10, 2.02), (2.58, 3.42)):
            for j in range(n):
                if paint(R(lo), j) == 'body': b = [G[i][k] - normal(k) * .03 for i, k in ((R(lo), j), (R(lo), (j + 1) % n), (R(hi_), (j + 1) % n), (R(hi_), j))]; facing(m, b, -normal(j), WALL)
        m.box((.60, 1.43, 4.25), (1.12, 1.54, .95), 'plain', WALL)          # the engine's housing
        for k in ('fo', 'fn', 'ro', 'rn'):          # with its glass out, the wrapped panes need a post at each corner to carry the roof
            p, d = at((k, 45), .035), unit(at((k, 45), 0) - at((k, 45), .1))
            for lo, hi_ in ((1.10, 2.02), (2.58, 3.42))[k == 'ro':]: m.box(p + Y * (lo + hi_) / 2, (.075, hi_ - lo, .045), 'dark', WHITE, R=np.column_stack([np.cross(Y, d), Y, d]), ao=.5)
        for z in BUS_AXLES:
            for _ in m.sides(): m.box((1.04, .88, z), (.32, .44, 1.12), 'plain', FLOOR)
        for i in range(11):
            for x in (.56, -.56): seat(m, x, -4.45 + .85 * i, 2.64, 3.04, .42, CLOTH, head=(-.21, .21))
        for x, zs_ in ((.56, [-2.95, -2.05, -1.15, -.25, .65, 1.55, 2.45, 3.30]), (-.56, [-2.95, -2.05, -1.25, 1.0, 1.9, 2.8])):
            for z in zs_: seat(m, x, z, 1.02, 1.46, .42, CLOTH, head=(-.21, .21), cushion=1.04)
        for x, z, y0, y1 in [(s_ * .16, z, .66, 2.21) for s_, z in ((1, -3.3), (-1, -1.0), (1, .3), (-1, .6), (1, 1.9), (-1, 3.4))] + [(s_ * .14, z, 2.27, 3.80) for s_, z in ((1, -3.3), (-1, -.8), (1, 1.7))]: m.tube([(x, y0, z), (x, y1, z)], .02, 4, 'plain', POLE, caps=False)
        m.box((0, .92, -5.22), (2.0, .48, .42), 'plain', TRIM); seat(m, .58, -4.42, 1.0, 1.60, .24, TRIM, cushion=1.02); steering(m, (.58, 1.27, -4.88), .22, 55, (.58, 1.10, -5.05))
        m.box((.62, 1.38, -4.02), (1.10, 1.44, .04), 'plain', WALL)          # the wall behind the driver
    # Under the skirts.
    m.box((0, .50, 0), (1.7, .30, 10.2), 'dark', '#606060', ao=0)
    for w in BUS_AXLES:
        if not m.far:
            for s_, k in ((1, 'off'), (-1, 'near')):
                js = [j for j in range(n) if C[j][0] == k and abs(C[j][1] - w) <= BUS_AR + .001]; m.grid([[G[0][j] for j in js], [G[0][j] * V(.62, 1, 1) + V(0, .02, 0) for j in js]], 'dark', '#707070', flip=s_ > 0, ao=0, crease=70)
        was = m.n
        if m.level: m.n = lambda far, full, hi=None: max(far, full * 7 // 10)
        for _ in m.sides():
            wheel(m, (1.13 if m.far else 1.085, BUS_R, w), BUS_R, .29, .29, metal='hub', side=1, face='#ffffff', cap='#c8c8c8', rubber=WHITE, n=14 if m.lite else m.n(10, 18, 18))
        m.n = was
    hit = skin(m, ('body', 'glass', 'dark')); w = HW + .010
    # The destination blind, between the decks.
    f0 = FZ - .006
    if m.far: m.box((0, 2.30, f0), (1.26, .40, .02), 'dark'); m.box((0, 2.30, f0 - .012), (.92, .16, .006), 'blind')
    else:
        m.prism(rrect(1.30, .44, .06, 3), -.02, .016, 'dark', WHITE, axis=-Z, up=Y, bevel=.008, at=(0, 2.30, FZ)); m.text('24 PIMLICO', (0, 2.30, FZ - .0175), np.column_stack([-X, Y, -Z]), .21, 'blind', WHITE, w=1.14, weight=.18)
        m.prism(rrect(.42, .17, .02, 2), -.02, .012, 'dark', WHITE, axis=-Z, up=Y, at=(-.40, 1.92, FZ)); m.text('24', (-.40, 1.92, FZ - .0135), np.column_stack([-X, Y, -Z]), .11, 'blind', WHITE)
    # The front stairs' glass climbing the offside, and the engine's louvres behind it.
    quad = [(w, 1.98, -3.55), (w, 1.98, -2.45), (w, 2.62, -3.75), (w, 2.62, -4.85)]
    m.piece(quad, [[0, 1, 2, 3]], 'glass', WHITE, flip=False if np.cross(V(quad[1]) - V(quad[0]), V(quad[2]) - V(quad[0]))[0] > 0 else True)
    if not m.far: m.tube([V(q) for q in quad], .014, 4, 'dark', WHITE, closed=True, cast=False)
    if m.far: m.box((w, 1.26, 4.2), (.01, 1.28, .9), 'louvre')
    else:
        m.box((w - .004, 1.28, 4.20), (.012, 1.36, .94), 'louvre', '#a0a0a0')
        for k in range(8 if m.lite else m.n(0, 10, 18)): q = 8 if m.lite else m.n(1, 10, 18); y = lerp(.66, 1.90, (k + .5) / q); m.box((w + .008, y, 4.20), (.026, 1.24 / q * .55, .86), 'louvre', WHITE, R=rot(Z, 24), ao=.6)
        for k in range(8): m.box((-w - .004, 2.72 + .075 * k + .03, 4.36), (.02, .042, .56), 'louvre', WHITE, ao=.6)
    # The advert between the decks, raked with the stairs' glass: Granny Gear Ales is made up.
    a = [(w, 2.08, -1.75), (w, 2.08, 3.35), (w, 2.52, 3.05), (w, 2.52, -2.05)]; m.piece(a, [[0, 1, 2, 3]], 'advert', WHITE, flip=False if np.cross(V(a[1]) - V(a[0]), V(a[2]) - V(a[0]))[0] > 0 else True)
    if not m.far:
        m.text('GRANNY GEAR ALES', (w + .004, 2.30, .62), np.column_stack([-Z, Y, X]), .20, 'roof', WHITE, w=3.7, weight=.2); m.tube([V(q) for q in a], .012, 4, 'body', '#b0b0b0', closed=True, cast=False)
        a = [(-w, 2.09, 2.9), (-w, 2.09, -2.2), (-w, 2.51, -2.2), (-w, 2.51, 2.9)]; m.piece(a, [[0, 1, 2, 3]], 'advert', WHITE, flip=False if np.cross(V(a[1]) - V(a[0]), V(a[2]) - V(a[0]))[0] < 0 else True); m.text('GRANNY GEAR ALES', (-w - .004, 2.30, .35), np.column_stack([Z, Y, -X]), .20, 'roof', WHITE, w=3.7, weight=.2)
    for _ in m.sides(): m.lathe([(-.01, .19), (.006, .19), (.008, 0)], m.n(8, 24, 32), 'roof', WHITE, at=(HW, .78, 1.25 - 0), axis=X, flip=False)
    # The doors on the kerb side: two glazed leaves each, in a dark frame.
    for z, wide in ((-4.40, 1.10), (-.30, 1.35), (4.15, 1.05)):
        if m.far: m.box((-w, 1.24, z), (.02, 1.62, wide), 'dark'); m.box((-w - .012, 1.36, z), (.01, 1.22, wide - .16), 'glass'); continue
        m.box((-w + .004, 1.24, z), (.03, 1.66, wide), 'dark', WHITE, bevel=0 if m.lite else .006)
        for s_ in (-1, 1):
            c = z + s_ * wide / 4; q = wide / 2 - .03; m.box((-w - .014, 1.24, c), (.022, 1.58, q), 'body', WHITE, bevel=.006); m.box((-w - .0265, 1.26, c), (.006, 1.40, q - .12), 'glass', WHITE, ao=.3); m.tube([(-w - .045, .95, z + s_ * .07), (-w - .045, 1.45, z + s_ * .07)], .012, 4 if m.lite else 6, 'hub', '#ffd040')
    # Lamps low on every corner; the tail's three round lenses each side.
    for _ in m.sides():
        t = math.radians(48); c = V(HW - CF + CF * math.sin(t), .72, FZ + CF - CF * math.cos(t)); d = V(math.sin(t), 0, -math.cos(t)); q = 10 if m.lite else m.n(8, 14, 22)
        if m.far: m.lathe([(-.02, .125), (.02, .11), (.025, 0)], 8, 'headlamp', at=c, axis=d, flip=False)
        else:
            m.lathe([(-.06, .165), (.008, .165), (.022, .152), (.010, .138)], q, 'dark', at=c, axis=d, flip=False); m.lathe([(.004, .140), (.020, .110), (.030, .06), (.033, 0)], q, 'headlamp', lambda i, j: ('#b8b8b0', '#e4e4de', '#ffffff')[min(i, 2)], at=c, axis=d, flip=False, crease=80)
        t = math.radians(68); d = V(math.cos(t), 0, math.sin(t)); b = V(HW - CR + CR * math.cos(t), 0, RZ - CR + CR * math.sin(t))
        if m.far: m.lathe([(-.02, .11), (.012, .10), (.014, 0)], 6, 'tail', at=b + Y * .98, axis=d, flip=False)
        else:
            m.prism(rrect(.24, .78, .10, 3), -.06, .016, 'body', WHITE, axis=d, up=Y, bevel=.008, at=b + Y * .98)
            for k in range(3): m.lathe([(-.01, .088), (.026, .088), (.030, .078)], q, 'dark', at=b + Y * (.76 + .22 * k), axis=d, flip=False); m.lathe([(.022, .080), (.036, .055), (.040, 0)], q, 'tail', at=b + Y * (.76 + .22 * k), axis=d, flip=False, crease=80)
    for z0, z1 in ((-4.1, -.9), (.6, 4.0)): m.box((0, 4.42, (z0 + z1) / 2), (1.04, .11, z1 - z0), 'roof', WHITE, bevel=.035)
    m.box((0, .74, RZ + .006), (.52, .12, .014), 'plate_rear')
    if m.far: return dict(reach=1.2, strength=.6, ground=0, dirt=(.2, .9, '#6b5b48', .2))
    m.text('LTZ 24', (0, .74, RZ + .0135), np.column_stack([X, Y, Z]), .08, 'dark', WHITE, w=.42)
    m.box((0, .50, FZ - .004), (.56, .13, .014), 'roof', '#ffffff'); m.text('LTZ 24', (0, .50, FZ - .0115), np.column_stack([-X, Y, -Z]), .08, 'dark', WHITE, w=.42)
    # Mirrors on their arms, wipers, the panels' joints, the grab rails of the back platform.
    for _ in m.sides():
        c = V(1.13, 2.36, -5.43); m.tube([c + V(-.02, .06, .02), c + V(.10, .10, -.16), c + V(.13, .02, -.24), c + V(.12, -.10, -.24)], .018, 6, 'dark'); m.box(c + V(.115, -.28, -.235), (.19, .36, .09), 'dark', WHITE, bevel=.035); m.box(c + V(.115, -.28, -.188), (.15, .31, .006), 'glass')
        m.tube([(.62, .98, FZ - .012), (.45, 1.15, FZ - .028), (.12, 1.62, FZ - .026)], .010, 5, 'dark'); m.tube([(.30, 1.10, FZ - .026), (.05, 1.86, FZ - .026)], .012, 4, 'dark')
    line = lambda y, w2=.012: m.ribbon([G[0][j] * V(1, 0, 1) * 0 + at(C[j], 0) + Y * y for j in range(n)], [normal(j) for j in range(n)], w2, 'dark', '#606060', off=.0025, closed=True, ao=0)
    line(2.07); line(3.50)
    for s_, k in ((1, 'off'), (-1, 'near')):
        for z in (-4.7, -1.85, -.75, .8, 2.0, 4.0) if s_ > 0 else (-1.6, .75, 2.0): m.ribbon([V(s_ * HW, .45, z), V(s_ * HW, 1.07, z)], [X * s_] * 2, .010, 'dark', '#606060', off=.0025, ao=0)
    return dict(reach=1.4, strength=.75, ground=0, dirt=(.2, 1.1, '#6b5b48', .3))


# MARK: The boats. The waterline is y = 0, the bow to -z.

def hull(m, st, rows, paint, deck, cx=0., dmat='deck', dcol=WHITE):
    """A hull drawn through its stations [(z, half beam at the deck, half beam at the waterline, keel, sheer)...], bow first;
    rows: [(share of the way up, how far out it has come: 0 the waterline's, 1 the deck's)]; paint(row) -> material, colour."""
    zs = [q[0] for q in st]; c = lambda k, z: curve([(q[0], q[k]) for q in st], z)
    z = [lerp(zs[0], zs[-1], t) for t in m.n([0, .03, .09, .2, .5, .9, 1], [0, .008, .02, .04, .065, .095, .13, .18, .24, .32, .45, .6, .75, .88, .95, .985, 1])]
    G = [[V(cx + s_ * lerp(c(2, q), c(1, q), o), lerp(c(3, q), c(4, q), t), q) for q in z] for s_, t, o in [(1, t, o) for t, o in rows]]
    H = [[p * V(-1, 1, 1) + V(2 * cx, 0, 0) for p in r] for r in G]
    n = len(z); P = [p for r in G for p in r] + [p for r in H for p in r]; o = n * len(rows); F, mt = [], []
    for i in range(len(rows) - 1):
        for j in range(n - 1):
            f = [i * n + j, i * n + j + 1, (i + 1) * n + j + 1, (i + 1) * n + j]; F.append(f); mt.append(paint(i)); F.append([o + x for x in f[::-1]]); mt.append(paint(i))
        for j in (0, n - 1): f = [i * n + j, (i + 1) * n + j, o + (i + 1) * n + j, o + i * n + j]; F.append(f if j == 0 else f[::-1]); mt.append(paint(i))
    m.piece(P, F, lambda k: mt[k][0], lambda k: mt[k][1], crease=38, flip=False if F and np.cross(P[F[0][1]] - P[F[0][0]], P[F[0][2]] - P[F[0][0]])[0] > 0 else True)
    if deck is not None: m.grid([[G[-1][j] * V(1, 1, 1) + V(0, -deck, 0) for j in range(n)], [H[-1][j] + V(0, -deck, 0) for j in range(n)]], dmat, dcol, flip=True)
    return lambda q, t=1., out=1.: V(cx + lerp(c(2, q), c(1, q), out), lerp(c(3, q), c(4, q), t), q)


def rail(m, pts, h, mat, col=WHITE, bars=(1., .55), every=1.5, r=.022, closed=False):
    """Stanchions and rails along pts on a deck."""
    if m.far: return
    p = [V(q) for q in pts] + ([V(pts[0])] if closed else [])
    for b in bars: m.tube([q + Y * h * b for q in p], r if b == 1 else r * .7, m.n(3, 4, 6), mat, col)
    for a, b in zip(p, p[1:]):
        k = max(1, int(round(np.linalg.norm(b - a) / every)))
        for i in range(k): q = lerp(a, b, i / k); m.tube([q, q + Y * h], r * .8, 4, mat, col, caps=False)
    m.tube([p[-1], p[-1] + Y * h], r * .8, 4, mat, col, caps=False)


def tyre(m, c, axis, r=.42, w=.16):
    if m.far: return
    m.lathe([(-w, r * .55), (-w, r * .9), (-w * .5, r), (w * .5, r), (w, r * .9), (w, r * .55), (w * .2, r * .5)], m.n(6, 10, 16), 'tyre', '#ffffff', at=c, axis=axis, flip=False)


def bollard(m, c, mat, col, r=.09, h=.34):
    if m.far: return
    for dz in (-.22, .22): m.lathe([(0, r), (h * .8, r), (h * .85, r * 1.5), (h, r * 1.4), (h, 0)], 10, mat, col, at=V(c) + Z * dz, flip=False)


def cabin_box(m, x, y0, y1, z0, z1, wall, glass, sill, head, pillars, round_=0., taper=0., gmat='glass', wcol=WHITE):
    """A deckhouse: walls with a band of glass between `sill` and `head`, set back behind white pillars."""
    out = rrect(2 * x, z1 - z0, max(round_, .02), m.n(1, 5, 7) if round_ else 1, 0, (z0 + z1) / 2)
    lv = lambda y: [V(a * (1 - taper * (y - y0) / (y1 - y0) / x), y, b) for a, b in out]
    for a, b in ((y0, sill), (head, y1)): m.grid([lv(a), lv(b)], wall, wcol, closed_v=True, flip=None, crease=40)
    m.grid([[p * V(.985, 1, 1) if not m.far else p for p in lv(sill)], [p * V(.985, 1, 1) if not m.far else p for p in lv(head)]], gmat, lambda i, j: [WHITE] * 4, closed_v=True, crease=40, ao=.3)
    if m.far: return lv
    a, b = lv(sill), lv(head); L_ = [0]
    for i in range(len(a)): L_.append(L_[-1] + np.linalg.norm(a[(i + 1) % len(a)] - a[i]))
    k = max(4, int(round(L_[-1] / pillars)))
    for q in range(k):
        t = (q + .5) * L_[-1] / k; i = next(i for i in range(len(a)) if L_[i + 1] >= t - 1e-9); u = (t - L_[i]) / max(L_[i + 1] - L_[i], 1e-9); j = (i + 1) % len(a)
        p, w = lerp(a[i], a[j], u), lerp(b[i], b[j], u); d = unit(a[j] - a[i]); nrm = unit(np.cross(Y, d)); nrm = nrm if nrm @ (p - V(0, p[1], (z0 + z1) / 2)) > 0 else -nrm; c = (p + w) / 2
        m.box(c, (.09, head - sill, .05), wall, wcol, R=np.column_stack([d, Y, np.cross(d, Y)]), ao=.6)
    for y, q in ((sill, a), (head, b)): m.tube([p * V(1.0, 1, 1) for p in q], .022, 4, wall, '#d8d8d8', closed=True)
    return lv


def tour(m):
    white, blue = '#f2f4f6', '#1e4e9a'
    rows = m.n([(0, .3), (.27, 0), (.68, .75), (.92, .95), (1, 1)], [(0, .1), (.14, 0), (.27, .1), (.45, .45), (.68, .78), (.90, .96), (1, 1)])
    st = [(-18.29, .10, .02, .1, 1.95), (-17.4, .95, .25, -.35, 1.90), (-16, 1.95, 1.0, -.6, 1.80), (-13.7, 2.85, 2.3, -.6, 1.68), (-10, 3.2, 3.0, -.6, 1.6), (12, 3.25, 3.05, -.6, 1.6), (16, 3.0, 2.7, -.55, 1.62)]
    names = {0: ('plating', '#6a2a22'), 1: ('plating', '#6a2a22')}; k = len(rows) - 1
    at = hull(m, st, rows, lambda i: ('plating', '#7a3026') if rows[i + 1][0] <= .28 else ('plating', blue) if rows[i][0] >= .67 and rows[i][0] < .9 else ('superstructure', white), .0, dmat='plating', dcol='#5d6a70')
    for _ in m.sides():       # the rubbing strake and the bulwark's cap
        m.tube([at(q, .92) + V(.02, 0, 0) for q in np.linspace(-17.9, 15.9, m.n(5, 16, 24))], .055, m.n(3, 6, 8), 'plain', '#2a2c30'); m.tube([at(q, 1.0) for q in np.linspace(-18.2, 15.95, m.n(5, 18, 26))], .04, m.n(3, 5, 6), 'superstructure', white)
    lv = cabin_box(m, 2.8, 1.6, 4.0, -9, 13, 'superstructure', None, 2.25, 3.62, 1.55, round_=.7, wcol=white)
    m.prism(rrect(5.8, 22.5, .8, m.n(1, 5, 7)), -.125, .125, 'superstructure', white, axis=Y, up=Z, bevel=0 if m.far else .05, at=(0, 4.125, 2))
    for _ in m.sides(): m.box((2.82, 3.80, 2), (.03, .05, 21.0), 'glow', '#a08758', ao=0)
    # the open top deck: its boards, its rows of seats, its rail and the awning's hoops over the helm
    m.box((0, 4.262, 3), (5.2, .02, 19.4), 'hatch-boards', '#8a7a66', ao=.6)
    e = [(-2.75, 4.25, -8.4), (2.75, 4.25, -8.4), (2.75, 4.25, 12.9), (-2.75, 4.25, 12.9)]; rail(m, e, .74, 'superstructure', '#e4e8ea', closed=True, every=1.8)
    if m.far: m.box((0, 4.45, 4), (4.4, .3, 14), 'plain', '#3a5a86')
    else:
        for i in range(13):
            z = -3.2 + i * 1.12
            for x in (-1.55, 1.55): m.box((x, 4.58, z), (1.8, .05, .40), 'plain', '#3a5a86', bevel=.012); m.box((x, 4.80, z + .21), (1.8, .36, .04), 'plain', '#3a5a86', bevel=.012, R=rot(X, 10)); [m.box((x + d, 4.42, z), (.04, .32, .32), 'plain', '#9aa0a6') for d in (-.75, .75)]
    m.box((0, 4.62, -7.0), (1.5, .75, .7), 'superstructure', white, bevel=.06); m.box((0, 5.02, -7.25), (1.4, .10, .03), 'glass', WHITE, R=rot(X, -25)) if not m.far else None
    # the foredeck: the jackstaff with its light, bollards, the hatch, the rail; the ensign's staff aft
    m.tube([(0, 1.6, -10), (0, 4.52, -10)], .05, m.n(3, 8, 10), 'superstructure', white, r2=None) if False else m.tube([(0, 1.6, -10), (0, 4.5, -10)], [.06, .035], m.n(3, 8, 10), 'superstructure', white)
    m.lathe([(0, .07), (.04, .09), (.16, .09), (.20, 0)], m.n(4, 10, 12), 'glow', '#fff0d0', at=(0, 4.5, -10), flip=False); m.halo((0, 4.6, -10), .6, '#ffffff')
    if m.far: return dict(reach=2.5, strength=.5, ground=None)
    m.box((0, 1.78, -12.2), (1.2, .22, 1.2), 'superstructure', '#d8dcde', bevel=.05); m.box((0, 1.90, -12.2), (1.0, .03, 1.0), 'hatch-boards', '#8a7a66')
    for s_ in (1, -1):
        rail(m, [at(q, 1.) * V(s_, 1, 1) for q in (-17.6, -16.6, -15.4, -13.8, -12, -9.2)], .85, 'superstructure', '#e4e8ea', every=1.3); rail(m, [at(q, 1.) * V(s_, 1, 1) for q in (13.2, 15.7)] + [V(0, 1.62, 15.8)], .85, 'superstructure', '#e4e8ea', every=1.2)
        bollard(m, (s_ * 1.5, 1.7, -14.6), 'plain', '#2c2f33'); bollard(m, (s_ * 2.4, 1.62, 14.6), 'plain', '#2c2f33')
        for z in (-11, -6, -1, 4, 9, 13.5): tyre(m, at(z, .62) * V(s_, 1, 1) + X * s_ * .12, X)
        m.lathe([(-.05, .27), (-.05, .40), (.05, .40), (.05, .27), (-.05, .27)], 16, 'plain', '#d8622a', at=(s_ * 2.84, 1.95, 8.4), axis=X, flip=False)
        m.box((s_ * 2.815, 2.75, -5.2 if s_ > 0 else 6.2), (.04, 2.05, .95), 'superstructure', '#dfe3e6', bevel=.012)
    m.tube([(0, 1.6, 15.7), (0, 3.3, 16.0)], .025, 6, 'hatch-boards', '#c8a070'); m.piece([(0, 3.25, 15.98), (0, 2.75, 15.93), (.45, 2.55, 15.9), (.5, 3.05, 15.95)], [[0, 1, 2, 3], [3, 2, 1, 0]], 'plain', '#b02030', flip=False)
    return dict(reach=2.0, strength=.7, ground=None)


def catamaran(m):
    rows = m.n([(0, .3), (.45, 0), (1, 1)], [(0, .25), (.12, .05), (.3, 0), (.55, .5), (.88, .95), (1, 1)])
    for cx in (-3.3, 3.3):
        hull(m, [(-19, .10, .02, .75, 2.0), (-17.8, .55, .22, .1, 1.95), (-16.5, .82, .55, -.2, 1.9), (-12, 1.27, 1.05, -.5, 1.8), (16.5, 1.27, 1.12, -.5, 1.8), (18.5, 1.24, 1.08, -.4, 1.8)], rows, lambda i: ('hull', WHITE), .0, cx=cx)
        if not m.far: [m.tube([(cx + s_ * 1.27, 1.62, z) for z in (-12, 0, 16.5, 18.4)], .06, 6, 'dark') for s_ in ((1,) if cx > 0 else (-1,))]
    m.box((0, 1.515, 2.0), (6.6, .53, 33.0), 'hull', WHITE); m.box((0, 1.79, 3), (8.8, .06, 30.6), 'deck', WHITE, ao=.7)
    m.box((0, 1.46, -14.4), (6.2, .5, .6), 'hull', WHITE, bevel=.12)
    # the saloon: a teal stripe under a long band of glass, its corners rounded; the wheelhouse over it, raked
    lv = cabin_box(m, 4.3, 2.06, 4.05, -13.5, 11, 'white', None, 2.47, 3.55, 1.75, round_=1.8)
    out = rrect(8.6, 24.5, 1.8, m.n(1, 5, 7), 0, -1.25); m.grid([[V(a, y, b) for a, b in out] for y in (1.8, 2.06)], 'stripe', WHITE, closed_v=True, flip=None)
    m.prism(rrect(8.7, 24.6, 1.8, m.n(1, 5, 7)), -.10, .10, 'white', WHITE, axis=Y, up=Z, bevel=0 if m.far else .06, at=(0, 4.12, -1.25))
    for _ in m.sides(): m.box((4.31, 3.70, -1.2), (.02, .05, 19), 'lamp', '#c8d4dc', ao=0)
    with m.at((0, 0, -8.4)): cabin_box(m, 2.5, 4.2, 5.75, -2.6, 2.6, 'white', None, 4.72, 5.45, 1.05, round_=.9, taper=.15)
    m.prism(rrect(5.0, 5.4, 1.0, m.n(1, 5, 7)), -.07, .07, 'white', WHITE, axis=Y, up=Z, bevel=0 if m.far else .04, at=(0, 5.80, -8.4))
    for _ in m.sides(): m.box((3.3, 2.2, -13.45), (.5, .25, .08), 'lamp', WHITE, ao=0, bevel=.02)
    m.tube([(0, 5.85, -7.2), (0, 7.6, -7.2)], [.09, .05], m.n(3, 8, 10), 'white')
    m.box((0, 6.78, -7.2), (1.4, .15, .2), 'white', WHITE, bevel=.05)
    if m.far: return dict(reach=2.5, strength=.5, ground=None)
    m.box((0, 7.15, -7.2), (.9, .05, .05), 'white'); m.lathe([(0, .24), (.18, .26), (.30, .16), (.33, 0)], 14, 'white', at=(.9, 5.86, -6.6), flip=False)
    for x in (-.4, .4): m.tube([(x, 7.15, -7.2), (x, 8.0 - .45, -7.2)], .012, 4, 'dark')
    for z in range(4): m.box((0, 4.26, -3.0 + z * 3.6), (1.6, .10, 1.2), 'white', '#dfe4e6', bevel=.03); m.box((0, 4.32, -3.0 + z * 3.6), (1.3, .03, .9), 'dark')
    # the open deck aft with its seats, its rail and the flag's staff; the bow's rails and the mooring gear
    for _ in m.sides():
        rail(m, [(4.38, 1.82, 11.2), (4.38, 1.82, 18.2), (0, 1.82, 18.3)], 1.0, 'white', every=1.2, bars=(1., .66, .33)); rail(m, [(4.30, 1.88, -12.4), (4.05, 1.92, -14.6), (3.5, 1.96, -17.4)], .95, 'white', every=1.1, bars=(1., .5))
        for z in (12.6, 14.0, 15.4): m.box((2.4, 2.24, z), (2.2, .06, .45), 'stripe', WHITE, bevel=.015); m.box((2.4, 2.50, z + .24), (2.2, .42, .05), 'stripe', WHITE, bevel=.015, R=rot(X, 9)); [m.box((x, 2.02, z), (.05, .42, .36), 'dark') for x in (1.5, 3.3)]
        bollard(m, (3.4, 1.85, -15.6), 'dark', WHITE); bollard(m, (3.9, 1.82, 17.4), 'dark', WHITE)
        for z in (-9, -3, 3, 9, 15): tyre(m, (4.62, 1.0, z), X, r=.36, w=.10)
        m.lathe([(-.05, .27), (-.05, .40), (.05, .40), (.05, .27), (-.05, .27)], 16, 'lamp', '#d8622a', at=(4.33, 2.0 + .25, 9.8), axis=X, flip=False) if False else None
        m.box((4.315, 2.92, 3.0), (.04, 1.75, 1.3), 'white', '#dfe4e6', bevel=.012); m.box((4.335, 3.1, 3.0), (.02, 1.0, .95), 'glass')
    m.tube([(0, 1.82, 18.35), (0, 3.4, 18.48)], .025, 6, 'white')
    return dict(reach=2.2, strength=.7, ground=None)


def tug(m):
    rust, black, cream = '#7a3a2a', '#2a2422', '#e8e2d2'
    # The barge: a swim-ended lighter, its hold under boards.
    rows = m.n([(0, 1), (.4, 1), (1, 1)], [(0, .96), (.06, 1), (.38, 1), (.42, 1), (.90, 1), (1, 1)])
    hull(m, [(-14, 4.3, 4.1, .75, 1.6), (-12.8, 4.5, 4.4, .1, 1.6), (-11, 4.5, 4.45, -.8, 1.6), (23, 4.5, 4.45, -.8, 1.6), (24.8, 4.5, 4.4, .1, 1.6), (26, 4.3, 4.1, .75, 1.6)], rows, lambda i: ('plating', '#4a2018') if rows[i + 1][0] <= .4 else ('plating', rust), 0., dmat='plating', dcol='#4a403a')
    for _ in m.sides():
        for y in (1.48, .95): m.tube([(4.5 + .02, y, z) for z in (-12.6, 6, 24.6)], .07, m.n(3, 6, 6), 'plating', '#5a2c20')
        if not m.far:
            for z in np.arange(-10.5, 24, 3.0): m.box((4.52, 1.2, z), (.07, .55, .10), 'plating', '#6a3224')
            for z in (-12.6, 6, 24.6): bollard(m, (3.95, 1.6, z), 'plating', black, r=.12, h=.45)
            for z in (-8, 2, 12, 21): tyre(m, (4.66, .9, z), X, r=.45, w=.13)
    m.box((0, 2.0, 6), (7.0, .8, 34), 'plating', '#5a463c')                                     # the coaming
    g = m.n([-3.5, 0, 3.5], [-3.55, -2.4, -1.2, 0, 1.2, 2.4, 3.55]); crown = lambda x: 2.98 - .42 * (x / 3.5) ** 2
    n = m.n(1, 17, 17)
    for k in range(n):
        z0, z1 = -11 + 34 * k / n + (.03 if n > 1 else 0), -11 + 34 * (k + 1) / n - (.03 if n > 1 else 0); d = .02 * (k % 2); q = ['#5a5048', '#665a4e', '#4f463f', '#6e6254'][(k * 7) % 4]
        top = [[V(x, crown(x) + d, z) for x in g] for z in (z0, z1)]; m.grid(top, 'hatch-boards', q, flip=None if False else True, crease=20)
        if n > 1: m.box((0, 2.985 + d, (z0 + z1) / 2), (.5, .05, .06), 'plating', black) if k % 2 else None
    for z in (-11, 23): m.piece([V(x, crown(x), z) for x in g] + [V(3.5, 2.3, z), V(-3.5, 2.3, z)], [list(range(len(g) + 2))] if len(g) < 7 else [[0, 1, 2, len(g) + 1], [2, 3, 4, len(g), len(g) + 1], [4, 5, 6, len(g)]], 'hatch-boards', '#544a42', flip=z > 0)
    if not m.far:        # a tarpaulin lashed over the after hold
        P = [[V(x * 1.01, crown(x) + .07 + .02 * math.sin(z * 2.3 + x * 3), z) for x in g] for z in np.linspace(12, 18, 7)]; m.grid(P, 'tarpaulin', '#3c5240', flip=True, crease=60)
        for z in (13, 15, 17): m.tube([(x * 1.015, crown(x) + .11, z) for x in g], .02, 5, 'plain', '#b8a888')
    # The tug: round-sterned, high in the bow, its house forward, a red funnel.
    st = [(-25, .14, .02, .5, 2.35), (-24.4, 1.0, .35, -.2, 2.25), (-23.2, 1.9, 1.2, -.8, 2.05), (-21.5, 2.4, 2.05, -.8, 1.85), (-18, 2.5, 2.3, -.8, 1.70), (-16, 2.25, 1.9, -.7, 1.75), (-15.3, 1.6, 1.1, -.3, 1.80), (-15, .9, .5, .1, 1.82)]
    rows = m.n([(0, .2), (.32, 0), (1, 1)], [(0, .1), (.14, 0), (.32, .12), (.36, .15), (.62, .6), (.88, .95), (1, 1)])
    at = hull(m, st, rows, lambda i: ('plating', '#6a2a20') if rows[i + 1][0] <= .33 else ('plating', '#2a2422'), .38, dmat='plating', dcol='#6a5048')
    for _ in m.sides():
        m.tube([at(q, 1) for q in np.linspace(-24.95, -15.02, m.n(5, 14, 20))], .06, m.n(3, 6, 8), 'plain', '#c8a040'); m.tube([at(q, .80) + X * .05 for q in np.linspace(-24.7, -15.2, m.n(4, 14, 20))], .10, m.n(3, 6, 8), 'plain', '#1c1c1e')
        if not m.far:
            for z in (-24.2, -23.3, -22.2, -20.8, -19.2, -17.6, -16.2): p = at(z, .66); q = at(z + .1, .66) - at(z - .1, .66); tyre(m, p + unit(np.cross(Y, q)) * (1 if np.cross(Y, q)[0] > 0 else -1) * .13, np.cross(Y, q), r=.38, w=.12)
    with m.at((0, 0, -19)):
        m.prism(rrect(3.2, 4.0, .4, m.n(1, 4, 6)), 0, 1.35, 'superstructure', cream, axis=Y, up=Z, at=(0, 1.55, 0), bevel=0)
        for _ in m.sides():
            if not m.far:
                for z in (-.9, .1, 1.1): m.lathe([(0, .19), (.03, .19), (.03, .14), (.0, .14)], 14, 'plain', '#b09040', at=(1.6, 2.35, z), axis=X, flip=False); m.lathe([(.008, .14), (.009, 0)], 14, 'glass', at=(1.6, 2.35, z), axis=X, flip=False)
    cabin_box(m, 1.35, 2.9, 4.45, -21.0, -18.6, 'superstructure', None, 3.42, 4.12, .75, round_=.5, wcol=cream)
    m.prism(rrect(3.0, 2.8, .55, m.n(1, 4, 6)), -.07, .07, 'superstructure', cream, axis=Y, up=Z, at=(0, 4.53, -19.8), bevel=0 if m.far else .03)
    m.lathe([(0, .60), (.25, .56), (1.55, .52), (1.56, .56), (1.72, .56), (1.72, .44), (1.5, .42)], m.n(7, 18, 24), 'plain', lambda i, j: '#c02020' if i in (0, 1) else '#1a1a1c', at=(0, 2.9, -17.5), flip=False) if False else m.lathe([(0, .62), (.15, .57), (2.35, .52), (2.36, .55), (3.10, .55), (3.12, .48), (3.0, .44), (2.8, 0)], m.n(7, 18, 24), 'plain', lambda i, j: '#c02020' if i < 2 else '#1a1a1c', at=(0, 2.9, -17.5), flip=False, crease=40)
    m.tube([(0, 4.6, -21), (0, 5.15, -21)], .04, m.n(3, 6, 8), 'superstructure', cream); m.box((0, 5.2, -21.0), (.14, .14, .14), 'glow', '#fff0d0', ao=0) if not m.far else None; m.halo((0, 5.2, -21), .5, '#ffffff')
    if m.far: return dict(reach=2.5, strength=.5, ground=None)
    for y in (3.65, 4.1): m.lathe([(y - 2.9, .575 - .02), (y - 2.87, .575)], 18, 'plain', '#e8d8a0', at=(0, 2.9, -17.5), flip=False)
    m.tube([(0, 4.6, -18.9), (0, 6.4, -18.9)], [.05, .03], 6, 'plain', '#c8a040'); m.tube([(-.6, 5.8, -18.9), (.6, 5.8, -18.9)], .02, 5, 'plain', '#c8a040')
    m.lathe([(-.45, .0), (-.45, .30), (-.40, .30), (-.40, .16), (.40, .16), (.40, .30), (.45, .30), (.45, 0)], 14, 'plain', '#3a3c40', at=(0, 1.85, -16.1), axis=X, flip=False)          # the winch
    for s_ in (1, -1): m.tube([(s_ * .35, 1.98, -16.1), (s_ * .9, 1.86, -15.2), (s_ * 2.4, 1.72, -14.4), (s_ * 3.8, 1.95, -12.6)], .035, 6, 'hatch-boards', '#c8b488')
    bollard(m, (0, 2.0, -23.6), 'plain', '#2c2c2e', r=.10)
    return dict(reach=1.8, strength=.7, ground=None)


HEAD = ["Made by Tools/models/gen/london_3_vehicles.py: change it there. Its materials are in the folder's materials.json."]
MATS = {}
MODELS = {'black-cab': cab, 'routemaster': bus, 'river-bus': catamaran, 'thames-tour-boat': tour, 'thames-river-bus-coded': catamaran, 'thames-barge-and-tug': tug}
BOATS = {'river-bus', 'thames-tour-boat', 'thames-river-bus-coded', 'thames-barge-and-tug'}


def recast(m):
    """The river bus in the moored one's paints: the same boat, its colours in its corners."""
    to = {'hull': ('plating', '#1a2a44'), 'deck': ('plating', '#6e7378'), 'white': ('superstructure', '#eef0f2'), 'stripe': ('superstructure', '#1bb6b1'), 'dark': ('plain', '#15161a'), 'lamp': ('glow', '#6e8295'), 'glass': ('glass', WHITE), 'tyre': ('tyre', WHITE)}
    for f in m.F: q, c = to[f[0]]; f[0] = q; f[3] = [tuple(V(x) * V(L.hexc(c))) for x in f[3]]


def slim(name):
    """The file again, its points to the millimetre and its colours and normals to two places, each kept once: half the size."""
    path = os.path.join(FOLDER, name + '.obj'); out, maps, n = [], {'v': [0], 'vt': [0], 'vn': [0]}, {'v': {}, 'vt': {}, 'vn': {}}
    r = lambda x, d: ('%.*f' % (d, float(x))).rstrip('0').rstrip('.').replace('-0', '0', 1) if abs(float(x)) < .5 * 10 ** -d else ('%.*f' % (d, float(x))).rstrip('0').rstrip('.')
    for l in open(path).read().split('\n'):
        k = l.split(' ')
        if k[0] in maps:
            if k[0] == 'v' and len(k) > 4:           # shades in twentieths (a deep one in fiftieths), and white left out: the same corner serves more faces
                k[4:] = [str(round(float(x) * (20 if float(x) > .2 else 50)) / (20 if float(x) > .2 else 50)) for x in k[4:7]]
                if min(float(x) for x in k[4:]) > .97: k = k[:4]
            q = [r(x, 3 if k[0] == 'v' and i < 3 else 4 if k[0] == 'vt' else 2) for i, x in enumerate(k[1:])]; t = ' '.join(x or '0' for x in q)
            if t not in n[k[0]]: n[k[0]][t] = len(n[k[0]]) + 1; out.append(k[0] + ' ' + t)
            maps[k[0]].append(n[k[0]][t])
        elif k[0] == 'f': out.append('f ' + ' '.join('/'.join(str(maps[w][int(x)]) if x else '' for w, x in zip(('v', 'vt', 'vn'), c.split('/'))) for c in k[1:]))
        else: out.append('usemtl halo-1.2' if l == 'usemtl halo' else l)        # the boats' lamps, their brightness unchanged
    open(path + '.tmp', 'w').write('\n'.join(out)); os.replace(path + '.tmp', path); tidy(path)


def make(name, levels=(0, 1, 2)):
    for lv in levels:
        if name in BOATS and lv == 2: continue        # moored out on the river: never near enough for a third version
        if name in ONE and lv == 2: continue
        m = L.M(min(lv, 1) if name in ALIKE else lv); m.name = name; m.lite = name in ALIKE and lv == 1        # the bus: its full version is the light one, many can be in view; what that leaves out is in .hi
        with m.at(R=np.diag([.873, .862 if name == 'thames-river-bus-coded' else 1, .957]) if name == 'thames-river-bus-coded' else None): s = MODELS[name](m) or {}
        if name == 'thames-river-bus-coded': recast(m)
        if s.get('reach'): m.shade(s['reach'], s.get('strength', .75), 24 if lv == 0 else 36, s.get('ground'))
        if s.get('dirt'): m.dirt(*s['dirt'])
        m.level = lv; m.write(name, FOLDER, HEAD); slim(name + ('.far', '', '.hi')[lv])


ONE = ('black-cab',)         # no .hi: beside the full cab at 480 px it couldn't be told apart
ALIKE = ('routemaster',)
if __name__ == '__main__':
    a = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []; lv = [q for q in a if q.startswith('--levels=')]
    for n in [q for q in a if q in MODELS] or list(MODELS): make(n, tuple(int(c) for c in lv[0][9:]) if lv else (0, 1, 2))
