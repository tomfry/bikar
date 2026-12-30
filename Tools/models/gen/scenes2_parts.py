#!/usr/bin/env python3
"""Builders for Bikar's roadside scenes, scene-j* to scene-w* (scenes-2.py lays the scenes out with them).

Plain Python, nothing to install. A `Scene` collects faces in the app's frame (metres, +y up, the road on the -x side)
into parts (`stand`, `footing`, or the unnamed one), at one of three levels: q 0 the far version, 1 the full one, 2 the
detailed one (Ultra). Each builder takes its number of sides and its small detail from the level, and its random numbers from the scene's
name and a key, so every level of a scene is the same thing in the same place.

Trees and vines are leaf cards (`leaves`), made with trees_kit; small plants are modelled leaves."""
import json, math, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..', '..'))
OUT = os.path.join(ROOT, 'Content', 'Base', 'models', 'scenes')
PI = math.pi
sys.path.insert(0, HERE)
import trees_kit as tk          # its leaf cards and crowns

# --- Vectors and colours -------------------------------------------------------------------------------------------
def add(a, b): return (a[0]+b[0], a[1]+b[1], a[2]+b[2])
def sub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def mul(a, k): return (a[0]*k, a[1]*k, a[2]*k)
def dot(a, b): return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def length(a): return math.sqrt(dot(a, a))
def norm(a):
    l = length(a); return (a[0]/l, a[1]/l, a[2]/l) if l > 1e-12 else (0., 1., 0.)
def lerp(a, b, t): return tuple(x+(y-x)*t for x, y in zip(a, b))
def c(x):
    if isinstance(x, str): x = int(x.lstrip('#'), 16)
    return x if isinstance(x, tuple) else ((x >> 16 & 255)/255, (x >> 8 & 255)/255, (x & 255)/255)
def k(x, f): return tuple(min(1., v*f) for v in c(x))
def mix(a, b, t): return lerp(c(a), c(b), t)

# --- Materials -----------------------------------------------------------------------------------------------------
def pic(t, tile, contrast=1, **o):
    d = {'texture': f'base:{t}.png', 'project': 'box', 'normal': f'base:{t}-n.png', 'tile': tile}
    if contrast != 1: d['contrast'] = contrast
    d.update(o); return d
def fam(name, t, tile, contrast=1, **o):
    return {name: pic(t, tile, contrast, **o), name+'-x': pic(t, tile, contrast, grain='x', **o), name+'-z': pic(t, tile, contrast, grain='z', **o)}
MAT = {'plain': {}, 'glass': {'color': '#ffffff', 'roughness': .15}, 'drape': {}}
for d in (fam('timber', 'timber-weathered', .8), fam('sawn', 'timber', .8), fam('planks', 'planks-weathered', 1.2), fam('dark', 'planks-dark', 1.6, .8),
          fam('painted-planks', 'painted-planks', 1.6, .55), fam('logs', 'bark', 1.2), fam('drape-timber', 'timber-weathered', .8), fam('tiles', 'roof-tiles-old', 1.5, .7), fam('slate', 'slates', 1.5, .8), fam('shingles', 'roof-shingles', 1.4, 1.1),
          fam('corrugated', 'corrugated', 1.8), fam('rusty-roof', 'corrugated-rusty', 1.8), fam('straw', 'thatch', .6, .8)): MAT.update(d)
MAT.update({'stone': pic('stone-coursed', 1.7, .6), 'rubble': pic('stone-wall', 2, .7), 'mossy': pic('stone-mossy', 2, .75), 'rustic': pic('stone-rustic', 3, .8),
    'stone-dressed': pic('stone-blocks', 2.4, .7), 'granite': pic('granite', 1, .7), 'rock': pic('rock', 2), 'rock-red': pic('rock-cracked', 1.4, 1.3, bump=1.2),
    'gravel': pic('gravel', 1.9), 'drape-gravel': pic('gravel', 1.9), 'concrete': pic('concrete', 2.7), 'drape-concrete': pic('concrete', 2.7), 'drape-canvas': pic('canvas', .6, .8), 'drape-steel': pic('painted-metal', 1.5, .6), 'drape-rust': pic('rust-metal', 1, own=True),
    'soil': pic('ground-soil', 1.5), 'drape-soil': pic('ground-soil', 1.5), 'snow': pic('ground-snow', 2), 'drape-foliage': pic('ground-grass-lush', .9), 'drape-snow': pic('ground-snow', 2), 'drape-straw': pic('thatch', .6, .8), 'drape-moss': pic('ground-moss', 1.2, own=True), 'moss': pic('ground-moss', 1.2, own=True), 'foliage': pic('ground-grass-lush', .9),
    'steel': pic('painted-metal', 1.5, .6), 'iron': pic('painted-metal', 1.5, .6), 'worn': pic('painted-metal-worn', 1.5, .4), 'plates': pic('metal-plates', 1.5, .5),
    'rust': pic('rust-metal', 1, own=True), 'hull': pic('metal-plates', 2, .5), 'foil': pic('canvas', .6, .7), 'drape-foil': pic('canvas', .6, .7), 'drape-dust': pic('ground-soil', 1.5), 'rust-paint': pic('rust-metal', 1, .6), 'painted-metal': pic('painted-metal', 2, .6), 'rubber': pic('rubber', .75),
    'render': pic('render-rough', 1, .9),
    'canvas': pic('canvas', .6, .8), 'cloth': pic('knit', .25, .8, bump=.4), 'terracotta': pic('render', .8)})
for g in '1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 2'.split(): MAT['glow' if g == '1' else 'glow-'+g] = {'glow': float(g) if '.' in g else int(g)}
FAMILY = {'timber', 'sawn', 'planks', 'dark', 'painted-planks', 'logs', 'drape-timber', 'tiles', 'slate', 'shingles', 'corrugated', 'rusty-roof', 'straw'}
UNTEXTURED_UNDER = {}

# --- The scene -----------------------------------------------------------------------------------------------------
class Scene:
    def __init__(s, name, q, title='', cell=.06, ao=.62, ground=True, seed=None):
        s.farmin = .012; s.fine, s.fruitsub = 1.7, 1        # how much rounder the detailed version is than the full one; its fruit
        s.slope = 0         # the steepest ground it's set on (scenes-2.py)
        s.name, s.q, s.title, s.cell, s.ao, s.ground = name, q, title or name, cell, ao, ground
        s.parts, s.mats, s.seed = [['', (0, 0, 0), []]], dict(MAT), seed or name
        s.cur = s.parts[0]; s.M = ((1, 0, 0), (0, 1, 0), (0, 0, 1)); s.T = (0., 0., 0.); s.n = 0
    def rng(s, key): return random.Random(f'{s.seed}/{key}')
    # Parts
    def base(s): s.cur = s.parts[0]; return s
    def stand(s, x, z, kind='stand'):
        s.n += 1; s.cur = [f'{kind}-{s.n}', (x, 0, z), []]; s.parts.append(s.cur); return s
    # Frames: `with s.at(x, y, z, yaw=, tilt=, roll=)`: yaw turns about y, tilt about x, roll about z.
    def at(s, x=0, y=0, z=0, yaw=0, tilt=0, roll=0, scale=1):
        cy, sy, cx, sx, cz, sz = math.cos(yaw), math.sin(yaw), math.cos(tilt), math.sin(tilt), math.cos(roll), math.sin(roll)
        def mm(a, b): return tuple(tuple(sum(a[i][q]*b[q][j] for q in range(3)) for j in range(3)) for i in range(3))
        R = mm(mm(((cy, 0, sy), (0, 1, 0), (-sy, 0, cy)), ((1, 0, 0), (0, cx, -sx), (0, sx, cx))), ((cz, -sz, 0), (sz, cz, 0), (0, 0, 1)))
        R = tuple(tuple(v*scale for v in r) for r in R); return _Frame(s, mm(s.M, R), s.p((x, y, z)))
    def p(s, v): return tuple(dot(r, v)+t for r, t in zip(s.M, s.T))
    def d(s, v): return tuple(dot(r, v) for r in s.M)
    def grain(s, mat, d):
        """The family's material whose grain runs nearest `d` (in the current frame)."""
        if mat not in FAMILY: return mat
        w = [abs(x) for x in s.d(d)]; i = w.index(max(w)); return mat + ('-x', '', '-z')[i]
    # Faces: corners counter-clockwise from outside. `col` one colour or one a corner; `nrm` the corners' normals.
    def face(s, mat, pts, col, nrm=None):
        P = [s.p(v) for v in pts]; e = (0, 0, 0)
        for i in range(2, len(P)): e = add(e, cross(sub(P[i-1], P[0]), sub(P[i], P[0])))
        if length(e) < 2e-7: return
        cs = [c(x) for x in col] if isinstance(col, list) else [c(col)]*len(P)
        n = norm(e); N = [norm(s.d(v)) for v in nrm] if nrm else [n]*len(P)
        s.cur[2].append((mat, P, cs, N, n))
    def quad(s, mat, a, b, cc, d, col): s.face(mat, [a, b, cc, d], col)
    def tris(s): return sum(len(f[1])-2 for p in s.parts for f in p[2])

    # --- Boxes and beams
    def box(s, x, y, z, sx, sy, sz, mat, col, top=None, topmat=None, ch=0, bottom=False, grain=None, jit=0, key='', taper=1, skip=''):
        """A box standing on (x, y, z), its bevelled edges `ch` wide (the full and detailed versions'), its corners out of
        true by `jit`, its top `taper` times its foot. `skip`: sides left out, of 'xXzZ' (-x, +x, -z, +z)."""
        d = {'x': (1, 0, 0), 'y': (0, 1, 0), 'z': (0, 0, 1)}[grain or 'xyz'[max(range(3), key=lambda i: (sx, sy, sz)[i])]]
        m = s.grain(mat, d); tm = topmat or m; tc = top if top is not None else col
        hx, hz = sx/2, sz/2; r = s.rng(('box', key, round(x, 3), round(y, 3), round(z, 3))) if jit else None
        C = {}
        for i in (0, 1):
            for j in (0, 1):
                for l in (0, 1):
                    f = taper if j else 1; v = [x+(2*i-1)*hx*f, y+j*sy, z+(2*l-1)*hz*f]
                    if jit: v = [q+r.uniform(-jit, jit) for q in v]
                    C[i, j, l] = tuple(v)
        if ch and s.q == 0: ch = 0
        ch = min(ch, sx*.3, sy*.3, sz*.3)
        def V(i, j, l, a):      # the corner pulled in along the two axes that aren't the face's own
            v = C[i, j, l]
            if not ch: return v
            o = [0, 0, 0]
            for ax, bit in ((0, i), (1, j), (2, l)):
                if ax != a and not (ax == 1 and j == 0 and not bottom): o[ax] = -ch*(2*bit-1)
            return add(v, o)
        def F(a, side, mt, cl):
            o = [(0, 0), (1, 0), (1, 1), (0, 1)]
            if a == 0: idx = [(side, u, w) for w, u in o]
            elif a == 1: idx = [(u, side, w) for w, u in o]
            else: idx = [(u, w, side) for u, w in o]
            if a in (0,) and side == 1: idx = idx[::-1]
            if a == 1 and side == 0: idx = idx[::-1]
            if a == 2 and side == 0: idx = idx[::-1]
            s.face(mt, [V(*q, a) for q in idx], cl)
        if 'x' not in skip: F(0, 0, m, col)
        if 'X' not in skip: F(0, 1, m, col)
        if 'z' not in skip: F(2, 0, m, col)
        if 'Z' not in skip: F(2, 1, m, col)
        F(1, 1, tm, tc)
        if bottom: F(1, 0, m, k(col, .8))
        if ch:
            E = k(col, 1.06); mid = mul(tuple(sum(v[q] for v in C.values()) for q in range(3)), 1/8)
            def out(q): s.face(m, q if dot(cross(sub(q[1], q[0]), sub(q[2], q[0])), sub(q[0], mid)) > 0 else q[::-1], E)
            for i in (0, 1):
                for l in (0, 1): out([V(i, 0, l, 0), V(i, 0, l, 2), V(i, 1, l, 2), V(i, 1, l, 0)])
            for j in ((0, 1) if bottom else (1,)):
                for i in (0, 1):
                    out([V(i, j, 0, 0), V(i, j, 1, 0), V(i, j, 1, 1), V(i, j, 0, 1)])
                for l in (0, 1):
                    out([V(0, j, l, 2), V(1, j, l, 2), V(1, j, l, 1), V(0, j, l, 1)])
            for i in (0, 1):
                for l in (0, 1):
                    for j in ((0, 1) if bottom else (1,)):
                        out([V(i, j, l, 0), V(i, j, l, 1), V(i, j, l, 2)])
    def beam(s, a, b, w, h, mat, col, up=(0, 1, 0), ch=0, jit=0, ends=None, key=''):
        """A timber from a to b, `w` across and `h` deep, centred on the line; `ends` its end grain's colour."""
        L = length(sub(b, a)); d = norm(sub(b, a))
        if L < 1e-6: return
        if abs(dot(d, up)) > .98: up = (1, 0, 0)
        x = norm(cross(up, d)); y = cross(d, x)
        n = 8 if ch and s.q else 4; ch = min(ch, w*.3, h*.3) if n == 8 else 0
        hw, hh = w/2, h/2
        ring = [(-hw+ch, -hh), (hw-ch, -hh), (hw, -hh+ch), (hw, hh-ch), (hw-ch, hh), (-hw+ch, hh), (-hw, hh-ch), (-hw, -hh+ch)] if n == 8 else [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)]
        r = s.rng(('beam', key) + tuple(round(v, 3) for v in a+b)); A, B = [], []
        for u, v in ring:
            o = add(mul(x, u), mul(y, v)); j = lambda: tuple(r.uniform(-jit, jit) for _ in range(3))
            A.append(add(add(a, o), j() if jit else (0, 0, 0))); B.append(add(add(b, o), j() if jit else (0, 0, 0)))
        m = s.grain(mat, d)
        for i in range(n):
            i2 = (i+1) % n; s.face(m, [A[i], A[i2], B[i2], B[i]], k(col, 1.06) if n == 8 and i % 2 else col)
        ec = ends if ends is not None else k(col, 1.05)
        s.face(m, A[::-1], ec); s.face(m, B, ec)
    def post(s, x, z, h, w, mat, col, bury=.2, lean=0, ch=.012, top='flat', key=''):
        """An upright timber post out of the ground, a little out of plumb by `lean`, its top `flat`, `point` or `slope`."""
        r = s.rng(('post', key, round(x, 3), round(z, 3))); a = (x, -bury, z); lx, lz = r.uniform(-lean, lean), r.uniform(-lean, lean)
        b = (x+lx, h, z+lz)
        if top == 'point': s.beam(a, (x+lx, h-w*.6, z+lz), w, w, mat, col, (0, 0, 1), ch); s.cone(b[0], h-w*.6, b[2], w*.7, w*.6, 4, s.grain(mat, (0, 1, 0)), k(col, 1.1), twist=PI/4)
        else: s.beam(a, b, w, w, mat, col, (0, 0, 1), ch, ends=k(col, 1.12))
        return b
    # --- Round things
    def sides(s, n): return max(3, round(n*(.45 if s.q == 0 else 1 if s.q == 1 else s.fine)))
    def tube(s, path, rad, n, mat, col, caps=(True, True), capcol=None, capmat=None, wob=0, key='', closed=False, exact=False):
        """A tube along `path`, `rad` one radius or one a point; `wob` how far (a share of the radius) its rings are out of round."""
        n = n if exact else s.sides(n); m = len(path); R = rad if isinstance(rad, (list, tuple)) else [rad]*m
        r = s.rng(('tube', key) + tuple(round(v, 3) for v in path[0])); rings, prev = [], None
        cols = col if isinstance(col, list) else [col]*m
        ph = [r.uniform(0, 6.3) for _ in range(3)]
        for i, p in enumerate(path):
            a, b = (path[i-1], path[(i+1) % m]) if closed else (path[max(i-1, 0)], path[min(i+1, m-1)]); d = norm(sub(b, a))
            if prev is None: u = norm(cross((0, 1, 0) if abs(d[1]) < .9 else (0, 0, 1), d))
            else: u = norm(sub(prev, mul(d, dot(prev, d))))
            prev = u; v = cross(d, u); ring = []
            for q in range(n):
                t = 2*PI*q/n; f = 1+wob*(math.sin(2*t+ph[0]+i*.7)*.6+math.sin(3*t+ph[1])*.4+math.sin(5*t+ph[2]+i)*.3) if wob else 1
                o = add(mul(u, math.cos(t)), mul(v, math.sin(t))); ring.append((add(p, mul(o, R[i]*f)), o))
            rings.append(ring)
        dirn = norm(sub(path[-1], path[0])) if not closed else (0, 1, 0)
        for i in range(m if closed else m-1):
            j = (i+1) % m; mt = s.grain(mat, norm(sub(path[j], path[i]))); off = 0
            for q in range(n):
                q2 = (q+1) % n; A, B, C_, D = rings[i][q], rings[i][q2], rings[j][q2], rings[j][q]
                s.face(mt, [A[0], B[0], C_[0], D[0]], [cols[i], cols[i], cols[j], cols[j]], [A[1], B[1], C_[1], D[1]])
        if not closed:
            for e, ring, cc in ((0, rings[0][::-1], cols[0]), (1, rings[-1], cols[-1])):
                if caps[e] and R[0 if e == 0 else -1] > .004: s.face(s.grain(capmat, dirn) if capmat else s.grain(mat, dirn), [x[0] for x in ring], capcol if capcol is not None else cc)
    def log(s, a, b, r0, r1, n, bark, cut, wob=.05, key='', ends=(True, True)):
        """A log: bark round it, its sawn ends pale with a darker heart and a ring of bark."""
        bk = s.rng(('log', key, a)).uniform(.88, 1.1); d = norm(sub(b, a)); L = length(sub(b, a))
        pts = [a, b] if s.q < 2 else [add(a, mul(d, L*t)) for t in (0, .33, .67, 1)]
        rr = [r0, r1] if s.q < 2 else [r0, r0*.7+r1*.3, r0*.3+r1*.7, r1]
        s.tube(pts, rr, n, 'logs', k(bark, bk), caps=(False, False), wob=wob, key=key)
        N = s.sides(n)
        for e, (p, r, dd) in enumerate(((a, r0, mul(d, -1)), (b, r1, d))):
            if ends[e]: s.disc(add(p, mul(dd, .002)), dd, r*.99, n, cut, key=(key, e))
    def disc(s, p, d, r, n, cut, key='', mat='sawn-post'):
        """Sawn end grain facing `d`: heart, sapwood, bark."""
        n = s.sides(n); u = norm(cross((0, 1, 0) if abs(d[1]) < .9 else (0, 0, 1), d)); v = cross(d, u); mat = 'sawn' if mat == 'sawn-post' else mat
        def ring(f): return [add(p, add(mul(u, math.cos(2*PI*q/n)*r*f), mul(v, math.sin(2*PI*q/n)*r*f))) for q in range(n)]
        if s.q == 0: s.face(mat, ring(1), cut); return
        rs = [(1, k(cut, .62)), (.88, cut), (.4, k(cut, .86))] if s.q == 1 else [(1, k(cut, .55)), (.93, k(cut, 1.04)), (.68, k(cut, .97)), (.62, k(cut, .84)), (.35, k(cut, .9)), (.3, k(cut, .74))]
        if s.q == 1 and n < 8: rs = [(1, k(cut, .7)), (.8, cut)]
        for (f0, c0), (f1, c1) in zip(rs, rs[1:]):
            A, B = ring(f0), ring(f1)
            for q in range(n): s.face(mat, [A[q], A[(q+1) % n], B[(q+1) % n], B[q]], [c0, c0, c1, c1])
        s.face(mat, ring(rs[-1][0]), rs[-1][1])
    def lathe(s, x, y, z, prof, n, mat, col, axis=None, twist=0, cols=None, cap=True, arc=1, exact=False):
        """A turned shape: `prof` (radius, height) from its foot up, about y (or `axis`) through (x, y, z)."""
        n = n if exact else s.sides(n); ax = norm(axis) if axis else (0, 1, 0)
        u = norm(cross((0, 1, 0) if abs(ax[1]) < .9 else (0, 0, 1), ax)); v = cross(ax, u); o = (x, y, z)
        def P(r, h, q): t = twist+2*PI*arc*q/n; return add(o, add(mul(ax, h), add(mul(u, r*math.cos(t)), mul(v, r*math.sin(t)))))
        for i in range(len(prof)-1):
            (r0, h0), (r1, h1) = prof[i], prof[i+1]; c0, c1 = (cols[i], cols[i+1]) if cols else (col, col)
            sl = norm((h1-h0, r0-r1, 0)); mt = s.grain(mat, ax)
            for q in range(n):
                t0, t1 = twist+2*PI*arc*q/n, twist+2*PI*arc*(q+1)/n
                N = [add(mul(ax, sl[1]), mul(add(mul(u, math.cos(t)), mul(v, math.sin(t))), sl[0])) for t in (t0, t1)]
                if r0 < 1e-6: s.face(mt, [P(r0, h0, q), P(r1, h1, q+1), P(r1, h1, q)], [c0, c1, c1], [N[0], N[1], N[0]])
                elif r1 < 1e-6: s.face(mt, [P(r0, h0, q), P(r0, h0, q+1), P(r1, h1, q)], [c0, c0, c1], [N[0], N[1], N[0]])
                else: s.face(mt, [P(r0, h0, q), P(r0, h0, q+1), P(r1, h1, q+1), P(r1, h1, q)], [c0, c0, c1, c1], [N[0], N[1], N[1], N[0]])
        if cap and prof[-1][0] > 1e-6: s.face(s.grain(mat, ax), [P(*prof[-1], q) for q in range(n)], cols[-1] if cols else col)
    def cyl(s, x, y, z, r, h, n, mat, col, r1=None, **o): s.lathe(x, y, z, [(r, 0), (r if r1 is None else r1, h)], n, mat, col, **o)
    def cone(s, x, y, z, r, h, n, mat, col, twist=0): s.lathe(x, y, z, [(r, 0), (0, h)], n, mat, col, twist=twist, exact=True)
    def ring(s, p, axis, R, r, n, m, mat, col, cols=None):
        """A torus about `axis`; `cols(share of the way round)` its colour."""
        n = max(6, s.sides(n)); m = s.sides(m); ax = norm(axis); u = norm(cross((0, 1, 0) if abs(ax[1]) < .9 else (0, 0, 1), ax)); v = cross(ax, u)
        def P(i, j):
            a, b = 2*PI*i/n, 2*PI*j/m; d = add(mul(u, math.cos(a)), mul(v, math.sin(a))); o = add(mul(d, math.cos(b)), mul(ax, math.sin(b)))
            return add(p, add(mul(d, R), mul(o, r))), o
        for i in range(n):
            cc = cols((i+.5)/n) if cols else col
            for j in range(m):
                q = [P(i, j), P(i+1, j), P(i+1, j+1), P(i, j+1)]; s.face(mat, [x[0] for x in q], cc, [x[1] for x in q])
    def rope(s, a, b, r, col, sag=0, n=4, seg=6, mat='plain'):
        seg = max(1, seg*(1+s.q)//2) if sag else 1
        s.tube([add(lerp(a, b, i/seg), (0, -4*sag*(i/seg)*(1-i/seg), 0)) for i in range(seg+1)], r, n, mat, col, caps=(False, False))
    # --- Rocks, snow and earth
    def rock(s, x, y, z, rx, ry, rz, mat, col, key='', cuts=9, rough=.1, sub_=None, topcol=None, topmat=None, topfrom=.5, sink=None, snow=None):
        """A boulder: a ball cut flat by planes at random and roughened, so it has faces and edges as split rock has.
        `topmat`/`topcol`: what its upper faces wear (moss); `snow`: metres of snow lying on it; `sink`: its lowest y."""
        r = s.rng(('rock', key)); V, F = ico(sub_ if sub_ is not None else (1, 2, 3)[s.q])
        planes = [(norm((r.gauss(0, 1), r.gauss(0, .8), r.gauss(0, 1))), r.uniform(.62, .9)) for _ in range(cuts)]
        ph = [(norm((r.gauss(0, 1), r.gauss(0, 1), r.gauss(0, 1))), r.uniform(2, 7), r.uniform(0, 6)) for _ in range(5)]
        W = []
        for v in V:
            f = 1.
            for n, d in planes:
                q = dot(v, n)
                if q > 1e-6: f = min(f, d/q)
            f *= 1+rough*sum(math.sin(dot(v, n)*w+p) for n, w, p in ph)/2.2
            p = (x+v[0]*f*rx, y+v[1]*f*ry, z+v[2]*f*rz)
            if sink is not None: p = (p[0], max(p[1], sink), p[2])
            W.append(p)
        def fn(f): return norm(cross(sub(W[f[1]], W[f[0]]), sub(W[f[2]], W[f[0]])))
        shade = [r.uniform(.9, 1.1) for _ in F]
        for f, sh in zip(F, shade):
            n = fn(f)
            if sink is not None and max(W[i][1] for i in f) <= sink+1e-4: continue
            up = n[1] > topfrom
            if topmat and up: s.face(topmat, [W[i] for i in f], k(topcol, sh))
            else: s.face(mat, [W[i] for i in f], mix(k(col, sh), topcol, .35) if topmat and n[1] > topfrom-.25 else k(col, sh))
        if snow: s.snowshell(W, F, snow, topfrom=topfrom)
    def snowshell(s, W, F, t, topfrom=.45):
        """Snow lying on the upward faces of a mesh: raised by up to `t`, thinning to nothing at its rim."""
        nv = {}; up = []
        for f in F:
            n = cross(sub(W[f[1]], W[f[0]]), sub(W[f[2]], W[f[0]]))
            for i in f: nv[i] = add(nv.get(i, (0, 0, 0)), n)
        ok = {i for i, n in nv.items() if norm(n)[1] > topfrom-.12}; fs = [f for f in F if all(i in ok for i in f)]
        e = {}
        for f in fs:
            for a, b in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])): e[a, b] = 1
        rim = {i for (a, b) in e if (b, a) not in e for i in (a, b)}
        def P(i): return add(W[i], (0, t*(.22 if i in rim else 1), 0)) if i not in rim else add(add(W[i], mul(norm(nv[i]), t*.3)), (0, 0, 0))
        for f in fs: s.face('snow', [P(i) for i in f], 0xEEF3F9)
        for (a, b) in e:
            if (b, a) not in e: s.face('snow', [W[a], W[b], P(b), P(a)], 0xD5E0EC)
    def snowbox(s, x, y, z, sx, sz, h, over=.02, key='', pitch=0):
        """Snow lying on a flat top `sx` by `sz` at y: a rounded, uneven slab a little over its edges."""
        r = s.rng(('snow', key, round(x, 2), round(z, 2)))
        if s.q == 0: s.box(x, y, z, sx+over, h*.8, sz+over, 'snow', 0xEEF3F9, taper=.93); return
        st = .3 if s.q == 1 else .14; nx, nz = max(3, min(24, round(sx/st)+1)), max(3, min(40, round(sz/st)+1)); G = {}
        ph = [r.uniform(0, 6) for _ in range(4)]
        def ax(i, n, L): t = i/n; t = .5-.5*math.cos(PI*t) if n < 5 else (0 if i == 0 else 1 if i == n else (.035+.93*(i-1)/(n-2))); return (t-.5)*(L+2*over), min(t, 1-t)*L
        for i in range(nx+1):
            for l in range(nz+1):
                (u, eu), (w, ew) = ax(i, nx, sx), ax(l, nz, sz); e = min(eu, ew); t = min(1, e/(h*.9)) if h else 1
                wv = 1+.22*math.sin(u*3.1+ph[0])*math.sin(w*2.3+ph[1])+.1*math.sin(w*7+ph[2])
                edge = e < 1e-6; G[i, l] = (x+u, y+(h*(.25+.75*math.sqrt(1-(1-t)**2))*wv if not edge else -.012+.006*math.sin(w*9+u*7+ph[3])), z+w)
        for i in range(nx):
            for l in range(nz): s.face('snow', [G[i, l], G[i, l+1], G[i+1, l+1], G[i+1, l]], 0xEEF3F9)
    def snowcap(s, x, y, z, r, h, key=''):
        """Snow on a round top."""
        q = s.rng(('cap', key)).uniform(.9, 1.1); s.lathe(x, y, z, [(r*.99, -.012), (r*1.05, h*.3), (r*.98, h*.72*q), (r*.72, h*.96), (r*.35, h*1.06*q), (0, h)] if s.q else [(r, 0), (r*.8, h), (0, h)], 12, 'snow', 0xEEF3F9, cap=False)
    def out(s, mat, pts, col, mid):
        """A face turned to look away from `mid`."""
        s.face(mat, pts if dot(cross(sub(pts[1], pts[0]), sub(pts[2], pts[0])), sub(pts[0], mid)) > 0 else pts[::-1], col)
    def mound(s, x, z, rx, rz, h, mat, col, key='', y=0, n=14, rings=4, edge=.03, rough=.12, topcol=None):
        """A low heap lying on the ground (earth, sawdust, drifted snow), feathered out at its foot."""
        n = s.sides(n); rings = max(2, rings+s.q-1); r = s.rng(('mound', key)); mat = 'drape-'+mat if abs(y) < .021 and mat in ('soil', 'snow', 'straw', 'moss', 'gravel') else mat; ph = [r.uniform(0, 6) for _ in range(4)]
        def P(i, q):
            t = i/rings; a = 2*PI*q/n; f = 1+rough*(math.sin(2*a+ph[0])+.6*math.sin(3*a+ph[1])); hh = h*(1-t*t)**1.5*(1+rough*.6*math.sin(a*2+i*1.7+ph[2]))-edge*t
            return (x+rx*t*f*math.cos(a), y+hh, z+rz*t*f*math.sin(a))
        for i in range(rings):
            c0, c1 = (mix(topcol or col, col, i/rings), mix(topcol or col, col, (i+1)/rings))
            for q in range(n):
                if i == 0: s.face(mat, [P(0, 0), P(1, q+1), P(1, q)], [c0, c1, c1])
                else: s.face(mat, [P(i, q), P(i, q+1), P(i+1, q+1), P(i+1, q)], [c0, c0, c1, c1])
    # --- Growing things
    def grass(s, x, z, r, n, h, col=0x6E8040, key='', dry=.3, y=0):
        """A tuft: bent tapering blades, darker at the root."""
        g = s.rng(('grass', key, round(x, 2), round(z, 2)))
        if s.q == 0: return
        for _ in range(n*(2 if s.q == 2 else 1)):
            a, t = g.uniform(0, 6.283), g.uniform(0, 1)**.5*r; b = g.uniform(0, 6.283); hh = h*g.uniform(.55, 1.1); w = h*g.uniform(.03, .05)
            px, pz = x+t*math.cos(a), z+t*math.sin(a); l = hh*g.uniform(.2, .6); u = (math.cos(b)*w, 0, math.sin(b)*w); d = (-math.sin(b)*l, 0, math.cos(b)*l)
            cc = mix(k(col, g.uniform(.8, 1.15)), 0xB6A66A, g.uniform(0, dry)); P0 = (px, y-.02, pz); P1 = add(P0, add(mul(d, .3), (0, hh*.6, 0))); P2 = add(P0, add(d, (0, hh, 0)))
            s.face(('drape' if y == 0 else 'plain'), [sub(P0, u), add(P0, u), add(P1, mul(u, .7)), sub(P1, mul(u, .7))], [k(cc, .5), k(cc, .5), cc, cc]); s.face(('drape' if y == 0 else 'plain'), [sub(P1, mul(u, .7)), add(P1, mul(u, .7)), P2], [cc, cc, k(cc, 1.2)])
    def flower(s, x, z, h, col, key='', y=0, stem=0x5A7A38, petals=5, size=.035):
        g = s.rng(('flower', key, round(x, 2), round(z, 2)));
        if s.q == 0: return
        a = g.uniform(0, 6.3); top = (x+math.cos(a)*h*.18, y+h, z+math.sin(a)*h*.18); b = (x, y-.02, z)
        s.tube([b, top], [.004, .003], 3, ('drape' if y == 0 else 'plain'), stem, caps=(False, False), exact=True)
        for i in range(petals):
            t = a+2*PI*i/petals; d = (math.cos(t), .35, math.sin(t)); u = mul((-math.sin(t), 0, math.cos(t)), size*.45)
            s.face(('drape' if y == 0 else 'plain'), [top, add(top, add(mul(d, size*.7), mul(u, -1))), add(top, mul(d, size*1.15)), add(top, add(mul(d, size*.7), u))][::-1], [k(col, .75), c(col), k(col, 1.1), c(col)])
        s.face(('drape' if y == 0 else 'plain'), [add(top, (size*.3*math.cos(2*PI*i/4), size*.22, size*.3*math.sin(2*PI*i/4))) for i in range(4)][::-1], 0xD8A830)
        for i in (0, 1): t = a+i*3; s.leaf((x, y+h*(.15+.25*i), z), (math.cos(t), .7, math.sin(t)), h*.4, h*.09, stem)
    def leaf(s, p, d, L, w, col, droop=.25, mat='plain'):
        """One leaf: folded along its rib and arching over."""
        d = norm(d); u = norm(cross(d, (0, 1, 0))) if abs(d[1]) < .98 else (1, 0, 0); n = cross(u, d); m = add(p, add(mul(d, L*.5), mul(n, L*.06))); e = add(add(p, mul(d, L)), (0, -droop*L, 0))
        s.face(mat, [p, add(m, mul(u, w)), e], [k(col, .8), c(col), k(col, 1.12)]); s.face(mat, [p, e, add(m, mul(u, -w))], [k(col, .74), k(col, 1.02), k(col, .92)])
    def fern(s, x, z, h, key='', col=0x5E7E34, fronds=9, y=0):
        """Fronds arching out of a crown, their leaflets cut along both edges."""
        g = s.rng(('fern', key)); fronds = max(5, fronds*(1+s.q)//2)
        for i in range(fronds):
            a = 2*PI*i/fronds+g.uniform(-.25, .25); L = h*g.uniform(1., 1.35); d, u = (math.cos(a), 0, math.sin(a)), (-math.sin(a), 0, math.cos(a)); cc = k(col, g.uniform(.82, 1.14)); el = g.uniform(.85, 1.1)
            def rib(t): return (x+d[0]*L*.95*t**1.15, y+h*el*(1.9*t-1.35*t*t), z+d[2]*L*.95*t**1.15)
            n = (3, 7, 14)[s.q]
            if s.q == 0:
                s.face(('drape' if y == 0 else 'plain'), [rib(0), add(rib(.5), mul(u, .15*L)), rib(1), add(rib(.5), mul(u, -.15*L))], cc); continue
            for j in range(n):
                t0, t1 = .12+.88*j/n, .12+.88*(j+1)/n; w = L*.24*math.sin(PI*min(1, .22+.78*t0))*(1-t0*.25); p, q = rib(t0), rib(t1); b = lerp(p, q, .75)
                for sd in (1, -1):
                    tip = add(add(rib(min(1, t0+.09)), mul(u, sd*w)), (0, -w*.35, 0)); f = [p, tip, b] if sd < 0 else [p, b, tip]
                    s.face(('drape' if y == 0 else 'plain'), f, [k(cc, .62+.3*t0), k(cc, 1.18), k(cc, .75)] if sd < 0 else [k(cc, .62+.3*t0), k(cc, .75), k(cc, 1.18)])
            s.tube([rib(0), rib(.12)], [.007, .005], 3, ('drape' if y == 0 else 'plain'), 0x6A5A30, caps=(False, False), exact=True)
    def crown(s, x, y, z, rx, ry, key='', col=0x6A8A44, per=3., size=2.05, core=.42, warm=0xB8B050):
        """A leafy crown in the trees' own way (trees_kit): clumps of leaf cards lit as one round mass, a dark uneven heart
        inside them. The far version is a few big cards. Gives back the crown, for what hangs in it."""
        g = s.rng(('crown', key)); a = g.uniform(0, 6); cl = [tk.Clump((x+rx*.5*math.cos(a+i*2*PI/5)*g.uniform(.85, 1.1), y+ry*g.uniform(-.38, .02), z+rx*.5*math.sin(a+i*2*PI/5)*g.uniform(.85, 1.1)), rx*g.uniform(.5, .6), ry/rx*.95, i, g.uniform(-1, 1)) for i in range(5)]
        cl += [tk.Clump((x+rx*.12*math.cos(a), y+ry*.42, z+rx*.12*math.sin(a)), rx*.56, ry/rx*.95, 5, 0), tk.Clump((x, y-ry*.1, z), rx*.6, ry/rx, 6, 0)]
        tw = [q for v in cl[:6] for q in tk.sprigs(v, 5, g, low=-.8)]; cr = tk.Crown(tw, c(col), mix(k(col, 1.22), warm, .2), k(col, .52), vary=.06); cr.twigs = tw; o = Cards(s); w = lambda p: 0.
        V, F = ico(0 if s.q < 2 else 1); core *= .8 if s.q == 0 else 1; W = [(x+v[0]*rx*core, y+v[1]*ry*core, z+v[2]*rx*core) for v in V]
        for f in F: s.face('foliage', [W[i] for i in f], [k(col, (.85 if s.q == 0 else .6)+.1*V[i][1]) for i in f], [V[i] for i in f])
        if s.q == 0:
            mid = tk.Clump(cr.c, cr.ry, 1, 0, 0)
            for i in range(3): tk.card(o, (x, y, z), tk.flat(.4+i*1.047), (0, 1, 0), rx*2.25, ry*2.25, (tk.DENSE, tk.BUSH)[i % 2], cr.light(mid, g), w, cr.out(mid), g)
            for v in (cl[0], cl[2]): tk.card(o, v.c, (g.uniform(-1, 1), .5, g.uniform(-1, 1)), (0, 1, 0), v.r*2.5, v.r*2.2, tk.DENSE, cr.light(v, g), w, cr.out(v), g)
            tk.card(o, (x, y+ry*.15, z), (.12, 1, .08), (1, 0, .3), rx*2., rx*2., tk.DENSE, cr.light(mid, g), w, cr.out(mid), g); return cr
        q = lambda r: r.choices((tk.DENSE, tk.BUSH), (3, 1))[0]
        for i in range(3): tk.card(o, (x, y, z), add(tk.flat(.4+i*1.047), (0, .15, 0)), (0, 1, 0), rx*1.5, ry*1.55, tk.DENSE, cr.light(cl[6], g), w, cr.out(cl[6]), g)
        if s.q == 1: tk.leaves(o, cr, tw, per, size, q, w, g, tilt=.5)
        else: tk.leaves(o, cr, tw, per*3.4, size*.6, q, w, g, spread=.8, tilt=1.1)
        return cr
    def ball(s, x, y, z, r, col, sub_=None, mat='plain', ry=None, top=False):
        V, F = ico(sub_ if sub_ is not None else (0, 0, 1)[s.q]); ry = ry or r
        for f in F:
            if top and sum(V[i][1] for i in f) < -.7: continue
            s.face(mat, [(x+V[i][0]*r, y+V[i][1]*ry, z+V[i][2]*r) for i in f], [k(col, .92+.12*V[i][1]) for i in f], [V[i] for i in f])
    # --- Lettering: strokes of a plain sign-writer's face
    def text(s, word, o, right, up, h, mat, col, center=True, w=None, off=.006, stroke=.135):
        """`word` in capitals on the plane through `o` (its middle), `h` high, reading along `right`, squeezed to `w` metres."""
        if s.q == 0: return
        right, up = norm(right), norm(up); n = cross(right, up); adv = h*.8; W = adv*len(word)-h*.2; f = min(1, w/W) if w else 1; x0 = -W*f/2 if center else 0; t = h*stroke/2*(.4+.6*f)
        def P(u, v): return add(add(o, mul(n, off)), add(mul(right, u), mul(up, v)))
        for i, ch in enumerate(word):
            for a, b in GLYPH.get(ch, ()):
                A = (x0+(i*adv+a[0]*h*.6)*f, (a[1]-.5)*h); B = (x0+(i*adv+b[0]*h*.6)*f, (b[1]-.5)*h); L = math.hypot(B[0]-A[0], B[1]-A[1]) or 1
                du, dv = (B[0]-A[0])/L*t, (B[1]-A[1])/L*t; A = (A[0]-du*.9, A[1]-dv*.9); B = (B[0]+du*.9, B[1]+dv*.9)
                s.face(mat, [P(A[0]+dv, A[1]-du), P(B[0]+dv, B[1]-du), P(B[0]-dv, B[1]+du), P(A[0]-dv, A[1]+du)], col)

    # --- Writing
    def shade(s):
        """Darkens each corner by how shut in it is: the ground, and what stands close by (a march through a grid)."""
        cell = s.cell; occ = set()
        for p in s.parts:
            for mat, P, cs, N, n in p[2]:
                if mat.startswith(('glow', 'leaves')) or mat == 'plain' and len(P) == 3 and length(cross(sub(P[1], P[0]), sub(P[2], P[0]))) < .004: continue
                for i in range(2, len(P)):
                    a, u, v = P[0], sub(P[i-1], P[0]), sub(P[i], P[0]); m = min(400, int(max(length(u), length(v), length(sub(u, v)))/(cell*.8))+1)
                    for x in range(m+1):
                        fx = x/m
                        for y in range(m+1-x):
                            fy = y/m; occ.add((int((a[0]+u[0]*fx+v[0]*fy)//cell), int((a[1]+u[1]*fx+v[1]*fy)//cell), int((a[2]+u[2]*fx+v[2]*fy)//cell)))
        V, _ = ico(0); V = V + [norm(add(V[a], V[b])) for a, b in ((0, 1), (2, 3), (4, 5), (6, 7), (8, 9), (10, 11), (0, 5), (1, 8), (3, 6), (2, 11))]; steps = 9; memo = {}
        def light(p, n):
            key = (round(p[0], 2), round(p[1], 2), round(p[2], 2), round(n[0], 1), round(n[1], 1), round(n[2], 1))
            if key in memo: return memo[key]
            tot = w = 0
            for d in V:
                dn = dot(d, n)
                if dn < .2: continue
                w += dn; o = add(p, mul(n, cell*1.3))
                for i in range(1, steps+1):
                    q = add(o, mul(d, cell*1.15*i))
                    if s.ground and q[1] < 0 and p[1] > -.03: tot += dn*.75*(1-(i-1)/steps); break
                    if (int(q[0]//cell), int(q[1]//cell), int(q[2]//cell)) in occ: tot += dn*(1-(i-1)/steps); break
            memo[key] = 1-s.ao*(tot/w if w else 0); return memo[key]
        for p in s.parts:
            for j, (mat, P, cs, N, n) in enumerate(p[2]):
                if mat.startswith(('glow', 'leaves')): continue
                m = mul((sum(v[0] for v in P), sum(v[1] for v in P), sum(v[2] for v in P)), 1/len(P)); out = []
                for v, cc in zip(P, cs):
                    u = sub(m, v); L = length(u); q = add(v, mul(u, min(.45, cell*1.3/L))) if L > 1e-6 else v
                    out.append(k(cc, light(q, n)))
                p[2][j] = (mat, P, out, N, n)
    def lay(s):
        """The current part's faces laid on the ground under each corner (a row of plants on its ridge)."""
        f = s.cur[2]; f[:] = [('drape' if m == 'plain' else m if m.startswith('drape') else 'drape-'+m, *r) for m, *r in f]
    def bury(s):
        """Walls, posts and rocks that go into the ground go in deep enough for the steepest slope the scene is set on
        (`slope`, metres a metre), the further from their part's pivot the deeper, so nothing hangs in the air downhill."""
        for name, piv, faces in s.parts:
            def deep(v): return -(s.slope*math.hypot(v[0]-piv[0], v[2]-piv[2])+.06)
            low = {tuple(round(x, 3) for x in v) for mat, P, cs, N, n in faces if not mat.startswith(('drape', 'glow', 'rubber', 'foliage', 'leaves')) and abs(n[1]) < .5 for v in P if v[1] < -.018}
            for j, (mat, P, cs, N, n) in enumerate(faces):
                if any(tuple(round(x, 3) for x in v) in low for v in P): faces[j] = (mat, [(v[0], min(v[1], deep(v)), v[2]) if tuple(round(x, 3) for x in v) in low else v for v in P], cs, N, n)
    def write(s, folder=OUT, only=None, normals=True, suffix=None):
        s.shade()
        if s.slope: s.bury()
        suffix = ('.far', '', '.hi')[s.q] if suffix is None else suffix; V, NN, VT = {}, {}, {}; num = lambda x, n: '%g' % (round(x, n)+0.); tri = 0; body = []; done = set()
        for name, piv, faces in s.parts:
            if not faces: continue
            if name: body.append(f'o {name}'); body.append('# pivot %g %g %g' % piv)
            elif body: raise ValueError('the unnamed part goes first')
            by = {}
            for f in faces: by.setdefault(f[0], []).append(f)
            for mat in sorted(by):
                body.append('usemtl '+mat)
                for _, P, cs, N, n in by[mat]:
                    pts = []; R = [tuple(round(x, 3) for x in sub(v, piv)) for v in P]; e = (0, 0, 0)
                    for q in range(1, len(R)-1): e = add(e, cross(sub(R[q], R[0]), sub(R[q+1], R[0])))
                    e = norm(e) if length(e) > 1e-9 else None; own = mat.split('-')[0] in ('leaves', 'drape', 'halo', 'light', 'lamplight', 'sway')
                    for v, cc, nn in zip(P, cs, N):
                        if e and not own and sum(x*y for x, y in zip(norm(nn[:3]), e)) < .52: nn = (*e, *nn[3:])       # a hard edge: the face's own
                        a = 'v '+' '.join([num(x, 3) for x in sub(v, piv)]+[num(x, 2) for x in cc]); i = V.setdefault(a, len(V)+1)
                        b = 'vn '+' '.join(num(x, 2) for x in nn[:3]); u = str(VT.setdefault('vt '+' '.join(num(x, 3) for x in nn[3:]), len(VT)+1)) if len(nn) > 3 else ''
                        pts.append((i, f'{i}/{u}/{NN.setdefault(b, len(NN)+1)}'))
                    keep = [x for q, x in enumerate(pts) if x[0] != pts[q-1][0]]
                    if len(keep) < 3: continue
                    at = [tuple(round(x, 3) for x in v) for v in P]; m = at.index(min(at)); at = tuple(at[m:]+at[:m])
                    if max(length(cross(sub(at[q], at[0]), sub(at[q+1], at[0]))) for q in range(1, len(at)-1)) < 2e-6: continue
                    if at in done: continue         # the same face twice
                    if s.q == 0 and not mat.startswith(('glow', 'leaves')) and sum(length(cross(sub(at[q], at[0]), sub(at[q+1], at[0]))) for q in range(1, len(at)-1))/2 < s.farmin: continue        # too small to see from where it's drawn
                    done.add(at)
                    for q in range(1, len(keep)-1) if len(keep) > 4 else [None]:
                        g = keep if q is None else [keep[0], keep[q], keep[q+1]]; tri += len(g)-2
                        body.append('f '+' '.join(x[1] if normals else str(x[0]) for x in g))
        head = [f'# {s.title} (base:{s.name}){("", ", the far version", ", in detail (Ultra)")[(1, 0, 2)[s.q]]}: {tri} triangles.', '# Generated by Tools/models/gen/scenes-2.py (run it again to change it); its materials are in the folder\'s materials.json.']
        path = os.path.join(folder, s.name+suffix+'.obj'); tmp = path+'.tmp'
        with open(tmp, 'w') as f: f.write('\n'.join(head+list(V)+list(VT)+(list(NN) if normals else [])+body)+'\n')
        os.replace(tmp, path); return tri
    def materials(s):
        """What the shared materials.json doesn't already say of the materials this scene uses."""
        used = {f[0] for p in s.parts for f in p[2]}; return {m: s.mats[m] for m in used if m in s.mats}

class Cards:
    """What trees_kit draws into: its vertices in the scene's current frame, its cards into the scene's current part."""
    def __init__(o, s): o.s, o.v = s, []
    def vertex(o, p, col, n, w=0., uv=(0., 0.)):
        o.v.append((o.s.p(p), tuple(col), (*norm(o.s.d(norm(n))), uv[0], uv[1], w))); return len(o.v)
    def tri(o, mat, *ids):
        P, cs, N = zip(*(o.v[i-1] for i in ids)); e = cross(sub(P[1], P[0]), sub(P[2], P[0]))
        if length(e) > 1e-7: o.s.cur[2].append((mat, list(P), list(cs), list(N), norm(e)))

class _Frame:
    def __init__(f, s, M, T): f.s, f.M, f.T = s, M, T
    def __enter__(f): f.old = f.s.M, f.s.T; f.s.M, f.s.T = f.M, f.T; return f.s
    def __exit__(f, *a): f.s.M, f.s.T = f.old

_ICO = {}
def ico(n):
    if n in _ICO: return _ICO[n]
    if n == 0:
        t = (1+5**.5)/2; V = [norm(v) for v in ((-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1))]
        F = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    else:
        V, F0 = ico(n-1); V = list(V); mid = {}; F = []
        def m(a, b):
            q = (min(a, b), max(a, b))
            if q not in mid: mid[q] = len(V); V.append(norm(add(V[a], V[b])))
            return mid[q]
        for a, b, cc in F0: x, y, z = m(a, b), m(b, cc), m(cc, a); F += [(a, x, z), (b, y, x), (cc, z, y), (x, y, z)]
    _ICO[n] = (V, F); return _ICO[n]

def _g(t): return [tuple((float(p[0])/2, float(p[1])/2) for p in seg.split('-')) for seg in t.split()]
GLYPH = {a: _g(t) for a, t in {'A': '00-02 20-22 02-22 01-21', 'B': '00-02 02-12 12-21 01-21 21-10 00-10', 'C': '02-22 00-02 00-20', 'D': '00-02 02-12 12-21 21-10 10-00', 'E': '00-02 02-22 01-11 00-20',
    'F': '00-02 02-22 01-11', 'G': '02-22 00-02 00-20 20-21 11-21', 'H': '00-02 20-22 01-21', 'I': '10-12', 'K': '00-02 01-22 01-20', 'L': '00-02 00-20', 'M': '00-02 20-22 02-11 11-22', 'N': '00-02 20-22 02-20',
    'O': '00-02 20-22 02-22 00-20', 'P': '00-02 02-22 21-22 01-21', 'R': '00-02 02-22 21-22 01-21 11-20', 'S': '02-22 01-02 01-21 20-21 00-20', 'T': '10-12 02-22', 'U': '00-02 20-22 00-20', 'V': '02-10 10-22',
    'W': '02-00 00-11 11-20 20-22', 'X': '00-22 02-20', 'Y': '02-11 11-22 11-10', 'Z': '02-22 22-00 00-20', '0': '00-02 20-22 02-22 00-20', '1': '10-12', '2': '02-22 21-22 01-21 00-01 00-20', '3': '02-22 01-21 00-20 20-22',
    '4': '02-01 01-21 20-22', '5': '02-22 01-02 01-21 20-21 00-20', '6': '02-22 00-02 01-21 20-21 00-20', '7': '02-22 10-22', '8': '00-02 20-22 02-22 01-21 00-20', '9': '00-20 20-22 02-22 01-02 01-21', '-': '01-21', '>': '02-21 21-00', '<': '22-01 01-20'}.items()}
def _poly(*runs): return [seg for r in runs for seg in zip(r, r[1:])]
_O = [(0, .2), (0, .8), (.25, 1), (.75, 1), (1, .8), (1, .2), (.75, 0), (.25, 0), (0, .2)]
GLYPH.update({      # round letters cut with eight corners, pointed ones with their points
    'A': _poly([(0, 0), (.5, 1), (1, 0)], [(.2, .36), (.8, .36)]), 'B': _poly([(0, .5), (.75, .5), (1, .68), (1, .84), (.75, 1), (0, 1), (0, 0), (.75, 0), (1, .18), (1, .34), (.75, .5)]),
    'C': _poly([(1, .8), (.75, 1), (.25, 1), (0, .8), (0, .2), (.25, 0), (.75, 0), (1, .2)]), 'D': _poly([(0, 0), (0, 1), (.65, 1), (1, .75), (1, .25), (.65, 0), (0, 0)]),
    'G': _poly([(1, .8), (.75, 1), (.25, 1), (0, .8), (0, .2), (.25, 0), (.75, 0), (1, .2), (1, .47), (.55, .47)]), 'O': _poly(_O), '0': _poly(_O), 'J': _poly([(1, 1), (1, .2), (.75, 0), (.25, 0), (0, .2)]),
    'P': _poly([(0, 0), (0, 1), (.75, 1), (1, .84), (1, .62), (.75, .46), (0, .46)]), 'R': _poly([(0, 0), (0, 1), (.75, 1), (1, .84), (1, .62), (.75, .46), (0, .46)], [(.5, .46), (1, 0)]),
    'S': _poly([(1, .84), (.75, 1), (.25, 1), (0, .84), (0, .66), (.25, .52), (.75, .48), (1, .34), (1, .16), (.75, 0), (.25, 0), (0, .16)]), 'U': _poly([(0, 1), (0, .2), (.25, 0), (.75, 0), (1, .2), (1, 1)]),
    '2': _poly([(0, .8), (.25, 1), (.75, 1), (1, .8), (1, .62), (0, 0), (1, 0)]), '3': _poly([(0, .84), (.25, 1), (.75, 1), (1, .84), (1, .66), (.7, .52), (1, .36), (1, .16), (.75, 0), (.25, 0), (0, .16)]),
    '4': _poly([(.75, 0), (.75, 1), (0, .3), (1, .3)]), '5': _poly([(1, 1), (.05, 1), (0, .55), (.7, .6), (1, .42), (1, .18), (.75, 0), (.25, 0), (0, .14)]), '7': _poly([(0, 1), (1, 1), (.35, 0)]), '1': _poly([(.2, .8), (.55, 1), (.55, 0)]),
    '6': _poly([(.9, .95), (.55, 1), (.2, .85), (0, .5), (0, .18), (.25, 0), (.75, 0), (1, .18), (1, .38), (.75, .55), (.25, .55), (0, .4)]), '9': _poly([(.1, .05), (.45, 0), (.8, .15), (1, .5), (1, .82), (.75, 1), (.25, 1), (0, .82), (0, .62), (.25, .45), (.75, .45), (1, .6)]),
    '8': _poly([(.25, .52), (0, .68), (0, .84), (.25, 1), (.75, 1), (1, .84), (1, .68), (.75, .52), (.25, .52), (0, .34), (0, .16), (.25, 0), (.75, 0), (1, .16), (1, .34), (.75, .52)])})
