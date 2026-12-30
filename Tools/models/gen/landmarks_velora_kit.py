"""The geometry kit the landmarks-velora generators share (Tools/models/gen/landmarks-velora.py). Runs in Blender's
Python, for numpy and its ray casts (the ambient occlusion baked into the vertex colours); renders nothing.

A model is built three times, at q 0 (.far), 1 (full) and 2 (.hi). Its frame is the OBJ's: metres, +x east, +y up,
+z south, the front to -z. Faces are counter-clockwise from outside and every one is written with normals."""
import math, os, random
import numpy as np
from contextlib import contextmanager
from mathutils import Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.geometry import tessellate_polygon

pi, tau = math.pi, 2 * math.pi
# How much darker or lighter each far version's colours are drawn, so that it averages what the full one does (measured from renders).
try: from landmarks_velora_far import FARK
except ImportError: FARK = {}
SETS = {'capo-bianco-light', 'cappella-del-colle', 'cascata-del-lago', 'funivia-del-geant', 'mulino-otto', 'osservatorio-geant'}
GAME = ('glow', 'halo', 'light', 'lamplight', 'windows', 'flutter', 'falls', 'water')
V = lambda *a: np.array(a, float)

def C(h, k=1.0):
    """A hex colour as sRGB 0-1, `k` times as bright."""
    if not isinstance(h, int): return tuple(min(1, max(0, c * k)) for c in h)
    return tuple(min(1, ((h >> s) & 255) / 255 * k) for s in (16, 8, 0))
def mix(a, b, t): a, b = C(a), C(b); return tuple(x + (y - x) * t for x, y in zip(a, b))
def nz(p, s=1.0, o=2):
    """Smooth noise, about -1 to 1, at a point; `s` its wavelength in metres."""
    return noise.fractal(Vector(p) / s, 1.0, 2.0, o) if o > 1 else noise.noise(Vector(p) / s)
def unit(v): v = np.asarray(v, float); n = np.linalg.norm(v); return v / n if n > 1e-12 else v

# The world's window texture (RetroAtlases): which of its 16 x 16 windows are lit at night.
def _lit():
    M = (1 << 64) - 1; st = [(7 + 0x9E3779B97F4A7C15) & M]
    def nx():
        st[0] = (st[0] + 0x9E3779B97F4A7C15) & M; z = st[0]
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M; z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M; return z ^ (z >> 31)
    warm, dark = [], []
    for j in range(16):
        for i in range(16):
            if (nx() >> 11) / (1 << 53) >= .34: dark.append((i, j)); continue
            tone = (nx() * 6) >> 64; nx()
            if (i * 13 + j * 7 + i * j * 3) % 31 >= 6 and tone not in (3, 4): warm.append((i, j))
    return warm, [(i, j) for i, j in dark if (i * 13 + j * 7 + i * j * 3) % 31 >= 6]
LIT, DARK = _lit()
GLASS = 0x8fa0ae      # a pane, times the window texture's sky
LAMP = 0x6e5230       # a lit room behind glass, by day (night is 2.4 times as bright)

class Op:
    """An opening in a wall: u0..u1 across, v0..v1 up. arch: 0 square-headed, 1 a round arch, between: a flatter one, 'o' round,
    'p' pointed. dep: how deep its frame sits."""
    def __init__(s, u0, u1, v0, v1, arch=0, dep=.22, sill=None, n=None): s.u0, s.u1, s.v0, s.v1, s.arch, s.dep, s.sill, s.n = u0, u1, v0, v1, arch, dep, sill, n

class Model:
    def __init__(s, name, q, ao=1.6, aok=.6, ground=0.0, dirt=(0x5a5040, .35, .9), seed=1, note='', hold=()):
        s.name, s.q, s.ao, s.aok, s.ground, s.dirt, s.note, s.hold = name, q, ao, aok, ground, dirt, note, hold
        s.F = []; s.R = np.eye(3); s.t = np.zeros(3); s.part = None; s.parts = [None]; s.piv = {}; s.r = random.Random(seed); s.extra = {}
    def n(s, far, full, hi): return (far, full, hi)[s.q]
    @contextmanager
    def at(s, x=0, y=0, z=0, yaw=0, pitch=0, roll=0, R=None, k=1, mirror=False):
        """A frame: at a point, turned yaw degrees clockwise from above, then pitched about x and rolled about z."""
        o = s.R, s.t; a, b, c = (math.radians(v) for v in (-yaw, pitch, roll))
        Y = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
        X = np.array([[1, 0, 0], [0, math.cos(b), -math.sin(b)], [0, math.sin(b), math.cos(b)]])
        Z = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
        m = (Y @ X @ Z if R is None else np.asarray(R, float)) * k
        if mirror: m = m @ np.diag([-1., 1, 1])
        s.t = s.R @ V(x, y, z) + s.t; s.R = s.R @ m
        yield s
        s.R, s.t = o
    @contextmanager
    def named(s, part, pivot, comment=None):
        """A named part, built in its own frame about its pivot."""
        o = s.part, s.R, s.t; key = (part, len(s.parts)); s.parts.append(key); s.piv[key] = (pivot, comment); s.part = key; s.R, s.t = np.eye(3), np.zeros(3)
        yield s
        s.part, s.R, s.t = o
    def f(s, mat, pts, col, nor=None, uv=None):
        p = np.asarray(pts, float) @ s.R.T + s.t; k = len(p)
        if nor is not None: nor = np.asarray(nor, float) @ s.R.T; nor = nor / np.maximum(np.linalg.norm(nor, axis=1, keepdims=True), 1e-9)
        c = list(col) if isinstance(col, (list, np.ndarray)) and hasattr(col[0], '__len__') else [C(col)] * k
        if np.linalg.det(s.R) < 0:
            p = p[::-1]; c = c[::-1]; nor = None if nor is None else nor[::-1]; uv = None if uv is None else uv[::-1]
        s.F.append((s.part, mat, p, c, nor, uv))
    def quad(s, mat, a, b, c, d, col, nu=1, nv=1, fn=None):
        """A quad (a, b along the bottom, c, d back along the top), cut nu by nv; fn(point) gives a corner's colour."""
        a, b, c, d = (np.asarray(x, float) for x in (a, b, c, d))
        g = [[(a + (b - a) * i / nu) * (1 - j / nv) + (d + (c - d) * i / nu) * j / nv for i in range(nu + 1)] for j in range(nv + 1)]
        for j in range(nv):
            for i in range(nu):
                p = [g[j][i], g[j][i+1], g[j+1][i+1], g[j+1][i]]; s.f(mat, p, [fn(x) for x in p] if fn else col)
    def poly(s, mat, pts, col, flip=False, uv=None):
        """A flat polygon of any shape."""
        P = [Vector(p) for p in pts]
        if len(P) < 3: return
        n = np.zeros(3)
        for i in range(len(P)): n += np.cross(pts[i], pts[(i+1) % len(P)])
        for t in tessellate_polygon([P]):
            t = list(t); e = np.cross(np.subtract(pts[t[1]], pts[t[0]]), np.subtract(pts[t[2]], pts[t[0]]))
            if np.linalg.norm(e) < 1e-9: continue
            if np.dot(e, n) < 0: t = t[::-1]
            if flip: t = t[::-1]
            s.f(mat, [pts[i] for i in t], col, uv=None if uv is None else [uv[i] for i in t])
    def box(s, mat, x0, x1, y0, y1, z0, z1, col, bv=0, skip='', top=None):
        """A box; bv chamfers its edges; skip leaves out faces ('x-', 'y+'...); top another colour for its top."""
        if bv and s.q and min(x1-x0, y1-y0, z1-z0) > 2.2 * bv: return s._cham(mat, (x0, y0, z0), (x1, y1, z1), col, bv, skip, top)
        a = [(x0,y0,z0),(x1,y0,z0),(x1,y1,z0),(x0,y1,z0),(x0,y0,z1),(x1,y0,z1),(x1,y1,z1),(x0,y1,z1)]
        for k, i in (('z-',(1,0,3,2)),('z+',(4,5,6,7)),('x-',(0,4,7,3)),('x+',(5,1,2,6)),('y+',(3,7,6,2)),('y-',(0,1,5,4))):
            if k not in skip: s.f(mat, [a[j] for j in i], top if top is not None and k == 'y+' else col)
    def _cham(s, mat, lo, hi, col, b, skip, top):
        def P(sx, sy, sz, ax):
            v = [0]*3
            for k, g in enumerate((sx, sy, sz)): v[k] = (hi[k] if g > 0 else lo[k]) - (0 if k == ax else g * b)
            return v
        N = lambda a: (1 if a > 0 else -1)
        for ax in range(3):
            for g in (-1, 1):
                if 'xyz'[ax] + '-+'[g > 0] in skip: continue
                o = [(-1,-1),(1,-1),(1,1),(-1,1)]; q = []
                for u, w in o:
                    sg = [0]*3; sg[ax] = g; sg[(ax+1) % 3] = u; sg[(ax+2) % 3] = w; q.append(P(*sg, ax))
                if g < 0: q = q[::-1]
                s.f(mat, q, top if top is not None and ax == 1 and g > 0 else col)
        for ax in range(3):
            for u in (-1, 1):
                for w in (-1, 1):
                    A, B = (ax+1) % 3, (ax+2) % 3
                    if 'xyz'[A] + '-+'[u > 0] in skip or 'xyz'[B] + '-+'[w > 0] in skip: continue
                    def e(g, k): sg = [0]*3; sg[ax] = g; sg[A] = u; sg[B] = w; return P(*sg, k)
                    q = [e(-1, A), e(1, A), e(1, B), e(-1, B)]
                    if u * w > 0: q = q[::-1]
                    m = np.cross(np.subtract(q[1], q[0]), np.subtract(q[2], q[0])); out = np.zeros(3); out[A] = u; out[B] = w
                    s.f(mat, q if np.dot(m, out) > 0 else q[::-1], col)
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    if any(k in skip for k in ('x'+'-+'[sx > 0], 'y'+'-+'[sy > 0], 'z'+'-+'[sz > 0])): continue
                    q = [P(sx, sy, sz, k) for k in range(3)]
                    s.f(mat, q if sx*sy*sz > 0 else q[::-1], col)
    def beam(s, mat, a, b, w, h, col, up=(0, 1, 0), bv=0, skip=''):
        """A square-cut beam from a to b, w wide and h deep (h along `up`)."""
        a, b = V(*a), V(*b); z = unit(b - a); L = np.linalg.norm(b - a)
        x = np.cross(up, z); x = unit(np.cross((0, 0, 1) if abs(z[2]) < .9 else (1, 0, 0), z)) if np.linalg.norm(x) < 1e-4 else unit(x)
        with s.at(*a, R=np.stack([x, np.cross(z, x), z], 1)): s.box(mat, -w/2, w/2, -h/2, h/2, 0, L, col, bv, skip)
    def rod(s, mat, a, b, r0, r1=None, n=8, col=0xffffff, caps=(1, 1)):
        a, b = V(*a), V(*b); r1 = r0 if r1 is None else r1; y = unit(b - a); L = np.linalg.norm(b - a)
        x = unit(np.cross(y, (0, 0, 1) if abs(y[2]) < .9 else (1, 0, 0)))
        with s.at(*a, R=np.stack([x, y, np.cross(x, y)], 1)): s.lathe(mat, ([(0, 0)] if caps[0] else []) + [(r0, 0), (r1, L)] + ([(0, L)] if caps[1] else []), n, col)
    def lathe(s, mat, prof, n, col=0xffffff, a0=0, a1=tau, crease=38, turn=0):
        """A profile of (radius, height[, colour]), bottom to top with its outside to the right, turned about y. Smooth where it bends less than `crease` degrees."""
        P = [(p[0], p[1]) for p in prof]; K = [C(p[2]) if len(p) > 2 else C(col) for p in prof]; S = []
        for i in range(len(P)-1): d = (P[i+1][0]-P[i][0], P[i+1][1]-P[i][1]); l = math.hypot(*d) or 1; S.append((d[1]/l, -d[0]/l))
        full = abs(a1 - a0 - tau) < 1e-6; A = [turn + a0 + (a1-a0) * k / n for k in range(n+1)]; cs = [(math.cos(a), math.sin(a)) for a in A]
        if full: cs[-1] = cs[0]
        cc = math.cos(math.radians(crease))
        for i in range(len(P)-1):
            if P[i] == P[i+1]: continue
            m0 = m1 = S[i]
            if i and S[i-1][0]*S[i][0]+S[i-1][1]*S[i][1] > cc: m0 = (S[i-1][0]+S[i][0], S[i-1][1]+S[i][1])
            if i < len(S)-1 and S[i+1][0]*S[i][0]+S[i+1][1]*S[i][1] > cc: m1 = (S[i+1][0]+S[i][0], S[i+1][1]+S[i][1])
            (r0, y0), (r1, y1) = P[i], P[i+1]
            for k in range(n):
                (c0, s0), (c1, s1) = cs[k], cs[k+1]; q = []
                for r, y, c, z, m, kk in ((r0,y0,c0,s0,m0,i),(r1,y1,c0,s0,m1,i+1),(r1,y1,c1,s1,m1,i+1),(r0,y0,c1,s1,m0,i)):
                    if q and r == 0 and q[-1][3] == 0: continue
                    if n <= 4 : am = (A[k]+A[k+1])/2; nn = (math.cos(am)*m[0], m[1], math.sin(am)*m[0])
                    else: nn = (c*m[0], m[1], z*m[0])
                    q.append(((r*c, y, r*z), nn, K[kk], r))
                if len(q) == 4 and q[0][3] == 0 and q[-1][3] == 0: q = q[:3]
                if len(q) > 2: s.f(mat, [x[0] for x in q], [x[2] for x in q], [x[1] for x in q])
    def tube(s, mat, pts, r, n, col, caps=True, closed=False):
        """A round tube along points, its joints mitred."""
        P = [V(*p) for p in pts]; m = len(P); T = []
        for i in range(m):
            a = P[i-1] if i or closed else P[i]; b = P[(i+1) % m] if i < m-1 or closed else P[i]; T.append(unit(b - a))
        x = unit(np.cross(T[0], (0, 1, 0) if abs(T[0][1]) < .9 else (1, 0, 0))); R = []
        for i in range(m):
            x = unit(x - T[i] * np.dot(x, T[i])); y = np.cross(T[i], x); R.append([(math.cos(k*tau/n) * x + math.sin(k*tau/n) * y) for k in range(n)])
        for i in range(m if closed else m-1):
            j = (i+1) % m
            for k in range(n):
                l = (k+1) % n; s.f(mat, [P[i]+R[i][k]*r, P[i]+R[i][l]*r, P[j]+R[j][l]*r, P[j]+R[j][k]*r], col, [R[i][k], R[i][l], R[j][l], R[j][k]])
        if caps and not closed: s.f(mat, [P[0]+v*r for v in R[0]][::-1], col); s.f(mat, [P[-1]+v*r for v in R[-1]], col)
    def extrude(s, mat, poly, d0, d1, col, side=None, caps=(1, 1)):
        """A polygon in x and y (counter-clockwise seen from +z), from z d0 to d1."""
        if sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(poly, poly[1:]+poly[:1])) < 0: poly = poly[::-1]
        if caps[1]: s.poly(mat, [(x, y, d1) for x, y in poly], col)
        if caps[0]: s.poly(mat, [(x, y, d0) for x, y in poly], col, flip=True)
        for (a, b), (c, d) in zip(poly, poly[1:]+poly[:1]): s.f(mat, [(a, b, d0), (c, d, d0), (c, d, d1), (a, b, d1)], side if side is not None else col)
    def slab(s, mat, pts, th, col, under=None, edge=None, ucol=None, ecol=None, nu=1, nv=1, fn=None):
        """A sheet of a thickness hung below pts (counter-clockwise from above): a roof slope."""
        P = [V(*p) for p in pts]; n = np.zeros(3)
        for i in range(len(P)): n += np.cross(P[i], P[(i+1) % len(P)])
        n = unit(n); Q = [p - n*th for p in P]
        if len(P) == 4 and (nu > 1 or nv > 1): s.quad(mat, *P, col, nu, nv, fn)
        else: s.poly(mat, P, [fn(p) for p in P] if fn and len(P) < 5 else col)
        if under: s.poly(under, Q, ucol if ucol is not None else col, flip=True)
        e = edge or under or mat; k = ecol if ecol is not None else ucol if ucol is not None else col
        for i in range(len(P)): j = (i+1) % len(P); s.f(e, [Q[i], Q[j], P[j], P[i]], k)
    # Icospheres
    _ICO = {}
    @classmethod
    def ico(cls, n):
        if n not in cls._ICO:
            g = (1 + 5**.5)/2; v = [unit(x) for x in ((-1,g,0),(1,g,0),(-1,-g,0),(1,-g,0),(0,-1,g),(0,1,g),(0,-1,-g),(0,1,-g),(g,0,-1),(g,0,1),(-g,0,-1),(-g,0,1))]
            f = [(0,11,5),(0,5,1),(0,1,7),(0,7,10),(0,10,11),(1,5,9),(5,11,4),(11,10,2),(10,7,6),(7,1,8),(3,9,4),(3,4,2),(3,2,6),(3,6,8),(3,8,9),(4,9,5),(2,4,11),(6,2,10),(8,6,7),(9,8,1)]
            for _ in range(n):
                m = {}; g2 = []
                def mid(a, b):
                    k = (min(a, b), max(a, b))
                    if k not in m: v.append(unit(v[a]+v[b])); m[k] = len(v)-1
                    return m[k]
                for a, b, c in f: x, y, z = mid(a,b), mid(b,c), mid(c,a); g2 += [(a,x,z),(b,y,x),(c,z,y),(x,y,z)]
                f = g2
            cls._ICO[n] = (np.array(v), f)
        return cls._ICO[n]
    def rock(s, mat, c, r, n, col, seed=0, cuts=9, jit=.12, smooth=0, wave=.8, under=-1e9):
        """A boulder: a ball with flat faces struck off it and roughened. col a colour, or fn(point, normal). `smooth` 0 facets, 1 smooth."""
        v, f = s.ico(n); R = random.Random(seed); w = v.copy()
        for _ in range(cuts):
            d = unit([R.gauss(0, 1), R.gauss(0, .8), R.gauss(0, 1)]); h = R.uniform(.62, .9); e = w @ d; w = w - np.outer(np.maximum(e - h, 0), d)
        o = V(R.random(), R.random(), R.random()) * 50
        w = np.array([p * (1 + jit * nz(p + o, wave, 3)) for p in w]) * np.asarray(r if hasattr(r, '__len__') else (r,)*3, float) + np.asarray(c, float)
        s.mesh(mat, w, f, col, smooth, under)
    def mesh(s, mat, w, f, col, smooth=0, under=-1e9):
        w = np.asarray(w, float)
        N = np.zeros((len(w), 3)); fl = []
        for t in f:
            e = np.cross(w[t[1]]-w[t[0]], w[t[2]]-w[t[0]])
            if len(t) == 4: e = e + np.cross(w[t[2]]-w[t[0]], w[t[3]]-w[t[0]])
            fl.append(e)
            for i in t: N[i] += e
        N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
        for t, e in zip(f, fl):
            if np.linalg.norm(e) < 1e-7 or max(w[i][1] for i in t) < under: continue
            e = unit(e); nn = [unit(N[i]*smooth + e*(1-smooth)) for i in t] if smooth else [e]*len(t)
            s.f(mat, [w[i] for i in t], [C(col(w[i], nn[k])) for k, i in enumerate(t)] if callable(col) else col, nn)
    # Walls with openings. P(u, v, d): the point u across (to the right, seen from outside), v up, d in from the face.
    def wall(s, mat, P, u0, u1, v0, v1, ops=(), col=0xffffff, us=(), vs=(), clip=(), rev=None, rmat=None, nor=None, fn=None):
        """The face, cut by its openings and by the lines us and vs; clip keeps where a*u + b*v <= c. Reveals go in to each opening's dep."""
        O = [o for o in ops]; e = 1e-6
        U = sorted({round(x, 5) for x in [u0, u1, *us, *(o.u0 for o in O), *(o.u1 for o in O)] if u0-e <= x <= u1+e})
        W = sorted({round(x, 5) for x in [v0, v1, *vs, *(o.v0 for o in O), *(o.v1 for o in O)] if v0-e <= x <= v1+e})
        def emit(pts):
            for a, b, c in clip:
                q = []
                for i in range(len(pts)):
                    p, r = pts[i], pts[(i+1) % len(pts)]; dp, dr = a*p[0]+b*p[1]-c, a*r[0]+b*r[1]-c
                    if dp <= e: q.append(p)
                    if (dp < -e and dr > e) or (dp > e and dr < -e): t = dp/(dp-dr); q.append((p[0]+(r[0]-p[0])*t, p[1]+(r[1]-p[1])*t))
                pts = q
            if len(pts) > 2:
                X = [P(u, v, 0) for u, v in pts]; s.f(mat, X, [C(fn(u, v)) for u, v in pts] if fn else col, None if nor is None else [nor(u, v) for u, v in pts])
        for i in range(len(U)-1):
            for j in range(len(W)-1):
                m, k = (U[i]+U[i+1])/2, (W[j]+W[j+1])/2
                if any(o.u0 < m < o.u1 and o.v0 < k < o.v1 for o in O): continue
                emit([(U[i], W[j]), (U[i+1], W[j]), (U[i+1], W[j+1]), (U[i], W[j+1])])
        for o in O:
            L = s.outline(o); rc = rev if rev is not None else col
            if o.arch == 'o':
                cu, cv, r = (o.u0+o.u1)/2, (o.v0+o.v1)/2, (o.u1-o.u0)/2; k = len(L)
                for i in range(k):
                    a, b = L[i], L[(i+1) % k]; ex = lambda p: tuple(c + (x-c)/max(abs(p[0]-cu), abs(p[1]-cv))*r for x, c in zip(p, (cu, cv)))
                    pts = [a, ex(a), ex(b), b]; pts = [p for q, p in enumerate(pts) if math.dist(p, pts[q-1]) > 1e-4]
                    if len(pts) > 2: emit(pts)
            elif o.arch:
                H = L[2:]
                for a, b in zip(H, H[1:]):
                    pts = [b, a, (a[0], o.v1), (b[0], o.v1)]; pts = [p for q, p in enumerate(pts) if math.dist(p, pts[q-1]) > 1e-4]
                    if len(pts) > 2: emit(pts)
            k = len(L)
            if o.dep:
                for i in range(k):
                    a, b = L[i], L[(i+1) % k]; s.f(rmat or mat, [P(*a, 0), P(*a, o.dep), P(*b, o.dep), P(*b, 0)][::-1], rc)
    def outline(s, o, g=0):
        """An opening's edge, counter-clockwise from its bottom left, g in from it."""
        u0, u1, v0, v1 = o.u0+g, o.u1-g, o.v0+g, o.v1-g; r = (u1-u0)/2; c = (u0+u1)/2
        if o.arch == 'o': k = o.n or s.n(8, 16, 32); return [(c+r*math.cos(tau*i/k), (v0+v1)/2+r*math.sin(tau*i/k)) for i in range(k)]
        if not o.arch: return [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
        k = o.n or s.n(4, 8, 16)
        if o.arch == 'p':
            R = 2*r; h = r*3**.5; sp = v1-h; k = max(2, k//2)
            H = [(u0+R*math.cos(i*pi/3/k), sp+R*math.sin(i*pi/3/k)) for i in range(k+1)]; H += [(2*c-u, v) for u, v in H[-2::-1]]
        else: h = r*o.arch; sp = v1-h; H = [(c+r*math.cos(pi*i/k), sp+h*math.sin(pi*i/k)) for i in range(k+1)]
        return [(u0, v0), (u1, v0)] + H
    def ring(s, mat, P, o, g0, g1, d0, d1, col, open_=False):
        """A frame round an opening, from g0 to g1 in from its edge, its face at depth d0 and its inner side in to d1 (and its outer side)."""
        A, B = s.outline(o, g0), s.outline(o, g1); k = len(A)
        for i in range(k):
            if open_ and i == 0: continue
            j = (i+1) % k
            s.f(mat, [P(*A[i], d0), P(*A[j], d0), P(*B[j], d0), P(*B[i], d0)], col)
            if d1 != d0:
                s.f(mat, [P(*B[i], d0), P(*B[j], d0), P(*B[j], d1), P(*B[i], d1)], col)
                if g0 < 0: s.f(mat, [P(*A[j], d0), P(*A[i], d0), P(*A[i], d1), P(*A[j], d1)], col)
        if open_ and g0 < 0:
            for a, b in ((A[0], B[0]), (B[1], A[1])): s.f(mat, [P(*a, d1), P(*b, d1), P(*b, d0), P(*a, d0)], col)
    def ubox(s, mat, P, u0, u1, v0, v1, d0, d1, col, tilt=0, back=False):
        """A box on a wall, from depth d0 (nearer) to d1; tilt drops its outer edge."""
        a = [P(u0, v0-tilt, d0), P(u1, v0-tilt, d0), P(u1, v1-tilt, d0), P(u0, v1-tilt, d0), P(u0, v0, d1), P(u1, v0, d1), P(u1, v1, d1), P(u0, v1, d1)]
        for i in ((0,1,2,3),(4,0,3,7),(1,5,6,2),(3,2,6,7),(4,5,1,0)) + (((5,4,7,6),) if back else ()): s.f(mat, [a[j] for j in i], col)
    def window(s, P, o, frame, fcol, nu=2, nv=3, fw=.07, bar=.035, lit=False, sill=None, glass=None, d=None, pane=None, scol=None, gl='glow'):
        """An opening's frame, bars and glass. sill: a material for a projecting sill."""
        d = o.dep if d is None else d; g = fw if s.q else 0
        if s.q: s.ring(frame, P, o, 0, fw, d-.05, d, fcol)
        L = s.outline(o, g); u0, u1, v0, v1 = o.u0+g, o.u1-g, o.v0+g, o.v1-g
        s.r.random(); cell = s.r.choice(LIT if lit else DARK)
        uv = [((cell[0]*32+6.4+(u-u0)/(u1-u0)*8.6)/512, (cell[1]*32+7.6+(v1-v)/(v1-v0)*8)/512) for u, v in L]
        s.poly(gl if lit else 'windows', [P(u, v, d-.004) for u, v in L], C(glass or (LAMP if lit else GLASS)), uv=uv)
        if s.q:
            r = (u1-u0)/2; c = (u0+u1)/2
            def top(u):
                if not o.arch or o.arch == 'o': return v1
                x = min(1, abs(u-c)/r)
                if o.arch == 'p': return v1-r*3**.5+(2*r)*math.sin(math.acos(min(1, (x*r+r)/(2*r))))
                return v1-r*o.arch+r*o.arch*math.sqrt(1-x*x)
            for i in range(1, nu):
                u = u0+(u1-u0)*i/nu; s.ubox(frame, P, u-bar/2, u+bar/2, v0, top(u), d-.035, d, fcol)
            for j in range(1, nv):
                v = v0+(v1-v0)*j/nv; w = 0
                for k in range(40):
                    if top(u0+r*k/40) >= v: w = r*k/40; break
                s.ubox(frame, P, u0+w, u1-w, v-bar/2, v+bar/2, d-.03, d, fcol)
        if sill: s.ubox(sill, P, o.u0-.08, o.u1+.08, o.v0-.09, o.v0, -.07, d-.05, scol if scol is not None else fcol, tilt=.012)
    def door(s, P, o, mat, col, frame=None, fcol=None, leaves=1, planks=True, metal='plain'):
        """Plank doors in an opening, with a frame, battens, hinges and a handle."""
        d = o.dep; L = s.outline(o, 0); s.poly(mat, [P(u, v, d) for u, v in L], col)
        if not s.q: return
        if frame: s.ring(frame, P, o, 0, .09, d-.07, d, fcol)
        w = (o.u1-o.u0)/leaves; spr = o.v1-(0 if not o.arch else (o.u1-o.u0)/2*(1 if o.arch == 1 else 1.5 if o.arch == 'p' else o.arch))
        for k in range(leaves):
            a, b = o.u0+k*w+.1, o.u0+(k+1)*w-(.1 if k == leaves-1 else .012)
            if k: a -= .088
            for v in (o.v0+.28, (o.v0+spr)/2+.1, spr-.22): s.ubox(mat, P, a, b, v-.07, v+.07, d-.035, d, C(col, .9))
            for v in (o.v0+.28, spr-.22):
                h0, h1 = (a, a+(b-a)*.7) if k == 0 else (b-(b-a)*.7, b); s.ubox(metal, P, h0, h1, v-.025, v+.025, d-.047, d, 0x26262a)
            x = b-.14 if k == 0 else a+.14; s.ubox(metal, P, x-.03, x+.03, o.v0+.95, o.v0+1.15, d-.08, d, 0x2a2826)
    def louvres(s, P, o, mat, col, back='glow', bcol=0x0d0d14, step=.24, d=None):
        """Sloping louvre boards in an opening, over a dark backing."""
        d = d or o.dep; s.poly(back, [P(u, v, d) for u, v in s.outline(o)], C(bcol))
        if not s.q: return
        r = (o.u1-o.u0)/2; sp = o.v1 if not o.arch else o.v1-r*(1 if o.arch == 1 else o.arch if o.arch != 'p' else 3**.5); v = o.v0+.08; st = step*(1 if s.q > 1 else 1.4)
        while v < o.v1-.1:
            w = 0 if v+.05 < sp or not o.arch else r*(1-math.sqrt(max(0, 1-((v+.05-sp)/max(.01, o.v1-sp))**2))); 
            if r-w > .08: s.ubox(mat, P, o.u0+w, o.u1-w, v, v+.03, d*.35, d-.01, C(col, .93+.12*s.r.random()), tilt=.1)
            v += st
    # Roofs
    def ridge(s, mat, a, b, r, col, seg=.42, n=None, var=.14):
        """Half-round ridge tiles, lapped, from a to b."""
        a, b = V(*a), V(*b); L = np.linalg.norm(b-a); k = max(1, round(L/seg)) if s.q == 2 else max(1, round(L/seg/2)) if s.q else 1; n = n or s.n(3, 5, 8); z = (b-a)/L
        x = unit(np.cross((0, 1, 0), z)); y = np.cross(z, x)
        for i in range(k):
            p, q = a+z*L*i/k, a+z*(L*(i+1)/k+(.04 if i < k-1 else 0)); c = C(col, 1-var/2+var*s.r.random()); r0, r1 = r, r*(.88 if s.q else 1)
            R = [(math.cos(pi*j/n), math.sin(pi*j/n)) for j in range(n+1)]; A = [p+(x*u+y*w)*r0 for u, w in R]; B = [q+(x*u+y*w)*r1 for u, w in R]; N = [x*u+y*w for u, w in R]
            for j in range(n): s.f(mat, [A[j], A[j+1], B[j+1], B[j]], c, [N[j], N[j+1], N[j+1], N[j]])
            s.f(mat, A[::-1] if np.dot(np.cross(A[1]-A[0], A[2]-A[0]), z) > 0 else A, C(c, .6)); 
            if i == k-1: s.f(mat, B if np.dot(np.cross(B[1]-B[0], B[2]-B[0]), z) > 0 else B[::-1], C(c, .6))
    def eaves(s, mat, a, b, down, r, sp, col, L=.3, var=.2):
        """The ends of a row of half-round roof tiles along an eave from a to b, each lying along `down`."""
        if s.q == 0: return
        if s.q == 1: sp *= 1.5; r *= 1.35
        a, b = V(*a), V(*b); d = unit(down); x = unit(b-a); y = unit(np.cross(d, x)); y = y if y[1] > 0 else -y; k = max(1, int(np.linalg.norm(b-a)/sp)); n = s.n(2, 4, 6); st = (b-a)/k
        for i in range(k):
            c = a+st*(i+.5); K = C(col, 1-var/2+var*s.r.random()); R = [x*math.cos(pi*j/n)+y*math.sin(pi*j/n) for j in range(n+1)]
            for j in range(n):
                q = [c-d*L*.8+R[j]*r*.8-y*r*.35, c+d*L*.2+R[j]*r, c+d*L*.2+R[j+1]*r, c-d*L*.8+R[j+1]*r*.8-y*r*.35]; nn = [R[j], R[j], R[j+1], R[j+1]]
                if np.dot(np.cross(q[1]-q[0], q[2]-q[0]), R[j]+R[j+1]) < 0: q, nn = q[::-1], nn[::-1]
                s.f(mat, q, K, nn)
            q = [c+d*L*.2+v*r for v in R]; s.f(mat, q if np.dot(np.cross(q[1]-q[0], q[2]-q[0]), d) > 0 else q[::-1], C(K, .5))
    def gable(s, x0, x1, z0, z1, y, h, over=.5, end=.5, th=.16, roof='roof-tile', col=0xb0603c, under='plain', ucol=0x5a4636, tile=.24, tr=.1, rid=True, seg=None, rcol=None, fascia=None, eave=True):
        """A pitched roof, its ridge along x, over walls x0..x1, z0..z1 at height y, rising h. Overhangs `over` at the eaves and `end` at the gables."""
        w = (z1-z0)/2; zc = (z0+z1)/2; g = h/w; a, b = x0-end, x1+end; ye = y-over*g; nn = s.n(1, 4, 8) if seg is None else seg
        fn = lambda p: C(col, 1+.1*nz(p, 2.2)-.1*max(0, 1-(p[1]-ye)/.5))
        for k in (-1, 1):
            e = zc+k*(w+over); up = math.hypot(1, g)*th
            E0, E1, R1, R0 = (a, ye+up, e), (b, ye+up, e), (b, y+h+up, zc), (a, y+h+up, zc)
            s.slab(roof, [E0, E1, R1, R0] if k > 0 else [E1, E0, R0, R1], th, col, under, fascia or under, ucol, nu=nn, nv=s.n(1, 2, 4), fn=fn)
            if tile and eave: s.eaves(roof, V(*E0)+V(0, .01, 0), V(*E1)+V(0, .01, 0), (0, -g, k), tr, tile, col)
        if rid: s.ridge(roof, (a, y+h+up-.03, zc), (b, y+h+up-.03, zc), tr*1.5, rcol or C(col, .92))
    # Game faces
    def halo(s, mat, p, size, col): s.f(mat, [p]*4, C(col), uv=[(0, 0, size), (1, 0, size), (1, 1, size), (0, 1, size)])
    def lamp(s, p): x, y, z = p; s.f('lamplight', [(x+.02, y, z), (x-.01, y, z+.017), (x-.01, y, z-.017)], C(0xffffff))
    def mound(s, mat, r, y0, y1, r2, col, dark, n, wob=.06, seed=3, sq=None):
        """A rise of ground: from radius r2 at y0 to a soft edge at r, flat inside at y1."""
        A = [tau*i/n for i in range(n)]; w = lambda a: 1+wob*nz((math.cos(a)*2, seed, math.sin(a)*2), 1)
        rows = [(1.0, y0, r2), (1.0, y1-6.5, r2), (1, y1-3.4, r*.995), (1, y1-1.3, r*.972), (1, y1-.3, r*.948), (1, y1, r*.925)] + [(1, y1+.02*k, r*.93*(1-k/3)) for k in (1, 2)]
        rough = lambda a, y: 1+(.022*nz((math.cos(a)*r/4, y*.45, math.sin(a)*r/4), 1) if y < y1-.6 else 0); G = [[(R*w(a)*rough(a, y)*math.cos(a), y+(.05*nz((R*math.cos(a), 0, R*math.sin(a)), 3) if R < r and s.q else 0), R*w(a)*rough(a, y)*math.sin(a)) for a in A] for _, y, R in rows]
        W = [p for g in G for p in g]+[(0, y1+.05, 0)]; F = []
        for j in range(len(G)-1):
            for i in range(n): k = (i+1) % n; F.append((j*n+i, (j+1)*n+i, (j+1)*n+k, j*n+k))
        j = (len(G)-1)*n; F += [(j+i, len(W)-1, j+(i+1) % n) for i in range(n)]
        s.mesh(mat, W, F, lambda p, m: mix(dark, col, min(1, max(0, .72+.7*nz(p, 6)+(.15 if p[1] > y1-.5 else 0)-.12*max(0, (y1-3-p[1])/4)))), 1)
    # Standing on a slope
    def footing(s, mat, poly, col, y1=0, y0=-4.5, cellar=(), vents=(), steps=(), door='plain', dcol=0x4f4335, proud=.06, top=True):
        """Stone under a building, down to y0, so it stands on a slope: `poly` its plan (x, z), going round so that each edge
        runs to the right as you face it from outside; a weathered course at its top; cellar doors and barred vents
        (edge, where along x or z) low enough that level ground hides them; steps (edge, where, width, which way they run
        along the wall as you face it, how far below y1 the landing is): a landing at a door with a flight down beside it."""
        k = len(poly); L = []
        for i in range(k):
            a, b = poly[i], poly[(i+1) % k]; a, b = V(a[0], 0, a[1]), V(b[0], 0, b[1]); l = np.linalg.norm(b-a); t = (b-a)/l; n = np.cross(t, (0, 1, 0)); L.append((a, l, t, n))
        def P(i): a, l, t, n = L[i]; return lambda u, v, d: a+t*u+V(0, v, 0)-n*(d-proud)
        def at(i, c): a, l, t, n = L[i]; j = 0 if abs(t[0]) > abs(t[2]) else 2; return (c-a[j])/t[j]
        dk = C(mix(col, 0x4d4a40, .35), .9)
        for i, (a, l, t, n) in enumerate(L):
            p = P(i); e0, e1 = proud, proud; m0, m1 = L[i-1], L[(i+1) % k]
            if np.dot(np.cross(m0[2], t), (0, 1, 0)) < -.3: e0 = -proud       # a corner that turns in
            if np.dot(np.cross(t, m1[2]), (0, 1, 0)) < -.3: e1 = -proud
            nu = max(1, round(l/2.2)) if s.q else 1; us = [-e0+(l+e0+e1)*j/nu for j in range(nu+1)]; vs = [y0, -2.4, -1.0, -.3, y1] if s.q else [y0, y1]; vs = [v for v in vs if y0 <= v < y1]+[y1]
            for u, u_ in zip(us, us[1:]):
                for v, v_ in zip(vs, vs[1:]): c = lambda h: C(mix(col, dk, min(1, max(0, .9+.5*h))), .95+.1*nz((u, h, i), 2)); s.f(mat, [p(u, v, 0), p(u_, v, 0), p(u_, v_, 0), p(u, v_, 0)], [c(v), c(v), c(v_), c(v_)])
            s.f(mat, [p(-e0, y1, 0), p(l+e1, y1, 0), p(l, y1+.05, proud+.05), p(0, y1+.05, proud+.05)], C(col, 1.05))
            if top and s.q: s.ubox(mat, p, -e0-.03, l+e1+.03, y1-.17, y1-.02, -.035, .02, C(col, 1.08))
        if s.q:
            for i, c in cellar:
                p = P(i); u = at(i, c); o = Op(u-.55, u+.55, y1-2.75, y1-.72, .3, 0); s.poly(door, [p(x, y, -.015) for x, y in s.outline(o)], dcol); s.ring(mat, p, o, -.2, .03, -.09, -.01, C(col, 1.1))
                for v in (y1-2.4, y1-1.4): s.ubox(door, p, u-.5, u+.5, v, v+.13, -.04, -.01, C(dcol, .85)); s.ubox('plain', p, u-.5, u+.2, v+.04, v+.09, -.052, -.03, 0x26262a)
                for x in (-.28, 0, .28): s.ubox('plain', p, u+x-.008, u+x+.008, y1-2.7, y1-.95, -.018, -.01, C(dcol, .5))
                s.ubox(mat, p, u-.85, u+.85, y0, y1-2.75, -.5, 0, C(col, .98))
            for i, c in vents:
                p = P(i); u = at(i, c); o = Op(u-.36, u+.36, y1-1.35, y1-.82, 0, 0); s.poly('plain', [p(x, y, -.012) for x, y in s.outline(o)], 0x17181a); s.ring(mat, p, o, -.13, .02, -.07, -.01, C(col, 1.1))
                for x in (-.2, 0, .2): s.ubox('plain', p, u+x-.014, u+x+.014, o.v0, o.v1, -.05, -.02, 0x303236)
        for i, c, w, way, drop in steps:
            p = P(i); u = at(i, c); y = y1-drop; w2 = w/2+.25; s.ubox(mat, p, u-w2, u+w2, y0, y, -1.05, 0, C(col, 1.02)); n = max(1, round((y1+1.9-drop-y1+0)/.2)) if s.q else 1; n = 9 if s.q else 1
            for j in range(n):
                a, b = u+way*(w2+.29*j), u+way*(w2+.29*(j+1)); h = y-.19*(j+1)
                if not s.q: b = a+way*2.6; h = y-.95
                s.ubox(mat, p, min(a, b), max(a, b), y0, h, -1.0, 0, C(col, .97+.07*(j % 2)))
                if s.q: s.ubox(mat, p, min(a, b), max(a, b), y0, min(y, h+.34), -1.2, -1.0, C(col, 1.04))
    @staticmethod
    def rect(x0, x1, z0, z1): return [(x1, z0), (x0, z0), (x0, z1), (x1, z1)]        # its edges: 0 north, 1 west, 2 south, 3 east
    # Baking and writing
    def bake(s):
        out = []; by = {}
        for i, (part, mat, p, c, nor, uv) in enumerate(s.F): by.setdefault(part, []).append(i)
        K = s.n(10, 14, 24); g = 2.399963
        D = [(math.sqrt(k_)*math.cos(i*g), math.sqrt(k_)*math.sin(i*g), math.sqrt(1-k_)) for i in range(K) for k_ in [(i+.5)/K]]
        span = {}       # the size of the faces round each corner: shade fades where they're too big to carry it
        for part, mat, p, *_ in s.F:
            n_ = len(p); e = [float(np.linalg.norm(p[i]-p[(i+1) % n_])) for i in range(n_)]
            for i in range(n_): k_ = (round(p[i][0], 2), round(p[i][1], 2), round(p[i][2], 2)); span[k_] = max(span.get(k_, 0), min(e[i], e[i-1]))
        for part, ids in by.items():
            vs, fs = [], []
            for i in ids:
                mat = s.F[i][1]
                if mat.split('-')[0] in ('halo', 'light', 'lamplight', 'flutter'): continue
                b = len(vs); vs += [Vector(x) for x in s.F[i][2]]; fs.append(tuple(range(b, len(vs))))
            if part is None and s.ground is not None: b = len(vs); g_ = s.ground-.02; vs += [Vector(x) for x in ((-900, g_, -900), (-900, g_, 900), (900, g_, 900), (900, g_, -900))]; fs.append((b, b+1, b+2, b+3))
            T2 = BVHTree.FromPolygons(vs[:-4], fs[:-1]) if part is None and s.ground is not None and len(fs) > 1 else None       # for what's under the ground, which shows on a slope
            T = BVHTree.FromPolygons(vs, fs) if fs else None; memo = {}
            for i in ids:
                part_, mat, p, c, nor, uv = s.F[i]; e = np.zeros(3)
                for k in range(1, len(p)-1): e += np.cross(p[k]-p[0], p[k+1]-p[0])
                l = np.linalg.norm(e); kind = mat.split('-')[0]
                if l < 1e-9 and kind != 'halo': continue
                e = e/l if l > 1e-9 else V(0, 1, 0)
                if nor is None: nor = np.repeat(e[None], len(p), 0)
                if kind not in GAME and mat not in s.hold and T is not None:
                    mid = p.mean(0); q = []
                    for x, col, m in zip(p, c, nor):
                        key = (round(x[0], 2), round(x[1], 2), round(x[2], 2), round(m[0], 1), round(m[1], 1), round(m[2], 1), round(e[0], 1), round(e[1], 1), round(e[2], 1))
                        if key not in memo:
                            o = Vector(x+(mid-x)*min(.25, .04/max(.04, np.linalg.norm(mid-x)))+e*.012); n = Vector(m); a = n.orthogonal().normalized(); b = n.cross(a); hit = 0
                            for d in D:
                                h = (T2 if T2 and x[1] < s.ground-.1 else T).ray_cast(o, a*d[0]+b*d[1]+n*d[2], s.ao)
                                if h[3] is not None: hit += 1-(h[3]/s.ao)*.7
                            sp = span.get(key[:3], .3); o_ = hit/K; o_ = .35 if o_ > .86 else o_; memo[key] = 1-s.aok*o_*min(1, max(.3, .55*s.ao/1.6/max(sp, .01)))
                        k = memo[key]; col = C(col, k*(1+.035*nz(x, 1.7)))
                        if s.dirt and part is None:
                            d = s.dirt; h = x[1]-(s.ground or 0)
                            if h < d[2] and not callable(d): col = mix(col, C(d[0], .55+.45*k), d[1]*(1-min(1, max(h, -h*1.2)/d[2])*(1 if h > 0 else .7))*(.75+.5*nz(x, .9)))
                        q.append(col)
                    c = q
                out.append((part_, mat, p, c, nor, uv))
        s.F = out
    def tris(s): return sum(len(f[2])-2 for f in s.F)
    def write(s, folder, lib):
        if s.name in SETS:      # drawn by SetPieces, which leaves `windows` and `water` out: panes and pools of their own
            s.F = [(f[0], 'glass', f[2], [C(0x62788c, .9+.25*(p[1] % 1)) for p in f[2]], f[4], None) if f[1] == 'windows' else (f[0], 'pool', *f[2:]) if f[1] == 'water' else f for f in s.F]
        if s.q == 0 and s.name in FARK: g = FARK[s.name]; s.F = [(*f[:3], [tuple(min(1, c_[i]*g[i]) for i in range(3)) for c_ in f[3]], *f[4:]) if f[1].split('-')[0] not in GAME else f for f in s.F]
        lv = ('.far', '', '.hi')[s.q]; path = f'{folder}/{s.name}{lv}.obj'; vi, ni, ti = {}, {}, {}; vl, nl, tl, body = [], [], [], []
        def idx(d, l, t):
            if t not in d: l.append(t); d[t] = len(l)
            return d[t]
        for part in s.parts:
            fs = [f for f in s.F if f[0] == part]
            if not fs: continue
            if part: body.append(f'o {part[0]}'); body.append('# pivot %g %g %g' % s.piv[part][0]); body += [s.piv[part][1]] if s.piv[part][1] else []
            mats = []
            for f in fs:
                if f[1] not in mats: mats.append(f[1])
            for m in mats:
                body.append('usemtl '+m)
                for _, mm, p, c, nor, uv in fs:
                    if mm != m: continue
                    w = []
                    for k in range(len(p)):
                        a = idx(vi, vl, '%.3f %.3f %.3f %.2f %.2f %.2f' % (*p[k], *c[k])); b = idx(ni, nl, '%.2f %.2f %.2f' % tuple(nor[k]))
                        t = idx(ti, tl, ' '.join('%.5g' % x for x in uv[k])) if uv is not None else ''
                        w.append((a, f'{a}/{t}/{b}', '%.3f %.3f %.3f' % tuple(p[k])))
                    if m.split('-')[0] in ('halo',): body.append('f '+' '.join(x[1] for x in w)); continue
                    # Fan it into triangles, leaving out any with no area.
                    for k in range(1, len(w)-1):
                        A, B, D_ = p[0], p[k], p[k+1]
                        if len({w[0][2], w[k][2], w[k+1][2]}) == 3 and np.linalg.norm(np.cross(B-A, D_-A)) > 1e-6: body.append(f'f {w[0][1]} {w[k][1]} {w[k+1][1]}')
        n = sum(len(b.split())-3 for b in body if b.startswith('f '))
        head = [f'# {lib}:{s.name}{lv}: {n} triangles.', '# Made by Tools/models/gen/landmarks-velora.py: change it there.'+(' '+s.note if s.note else '')]
        tmp = path+'.tmp'; open(tmp, 'w').write('\n'.join(head+['v '+x for x in vl]+['vt '+x for x in tl]+['vn '+x for x in nl]+body)+'\n'); os.replace(tmp, path)
        return n
def flat(x0, y0, z0, yaw=0):
    """A flat wall's P: its u=0, v=0 at a point; at yaw 0 it faces north (-z), u running west to east seen from inside (right to left is +x)."""
    a = math.radians(yaw); n = V(math.sin(a), 0, -math.cos(a)); r = V(-math.cos(a), 0, -math.sin(a)); o = V(x0, y0, z0)
    return lambda u, v, d: o+r*u+V(0, 1, 0)*v-n*d
def drum(rf, cx=0, cz=0, y0=0):
    """A round (or tapering) wall's P and its normal: u in radians (0 faces north, running to the right seen from outside), rf(v) its radius."""
    def P(u, v, d): r = rf(v)-d; return V(cx-math.sin(u)*r, y0+v, cz-math.cos(u)*r)
    def N(u, v): k = (rf(v+.1)-rf(v-.1))/.2; return V(-math.sin(u), -k, -math.cos(u))
    return P, N

class Hall:
    """Four walls round a floor, x0..x1 and z0..z1, up to y1, with gables rising h at the x ends (h 0: none). Openings go by the
    side they're on ('N' faces -z, 'E' +x, 'S' +z, 'W' -x) and where they are along it in the model's x or z."""
    SG = {'N': -1, 'E': -1, 'S': 1, 'W': 1}
    def __init__(s, m, x0, x1, z0, z1, y0, y1, h=0, ends='EW'):
        s.m, s.b, s.y0, s.y1, s.h, s.ops, s.ends = m, (x0, x1, z0, z1), y0, y1, h, {k: [] for k in 'NESW'}, ends
        s.P = {'N': flat(0, 0, z0, 0), 'E': flat(x1, 0, 0, 90), 'S': flat(0, 0, z1, 180), 'W': flat(x0, 0, 0, 270)}
    def op(s, k, at, w, v0, v1, arch=0, dep=.22): o = Op(s.SG[k]*at-w/2, s.SG[k]*at+w/2, v0, v1, arch, dep); s.ops[k].append(o); return o
    def span(s, k): a, b = s.b[:2] if k in 'NS' else s.b[2:]; return (a, b) if s.SG[k] > 0 else (-b, -a)
    def build(s, mat, col, lines=(), rev=None, sides='NESW', foot=.6, rmat=None):
        m = s.m
        for k in sides:
            u0, u1 = s.span(k); g = s.h if k in s.ends else 0; c = (u0+u1)/2; t = s.y1+g; sl = g/((u1-u0)/2)
            cl = [(sl, 1, s.y1+sl*(u1-c)+0), (-sl, 1, s.y1-sl*(u0-c))] if g else []
            cl = [(sl, 1, s.y1+sl*u1), (-sl, 1, s.y1-sl*u0)] if g else []
            m.wall(mat, s.P[k], u0, u1, s.y0, t, s.ops[k], col, us=[u0+.5, u1-.5, *(c+(i-.5)*0 for i in ())] if m.q else [], vs=[foot, s.y1-.5, s.y1, *lines] if m.q else [], clip=cl, rev=rev, rmat=rmat)
    def quoins(s, mat, col, w=.55, h=.4, d=.05, top=None):
        """Dressed corner stones, long and short in turn."""
        m = s.m; x0, x1, z0, z1 = s.b
        if not m.q: return
        for cx, sx in ((x0, -1), (x1, 1)):
            for cz, sz in ((z0, -1), (z1, 1)):
                y, i = max(0, s.y0), 0
                while y < (top or s.y1)-.1:
                    a, b = (w, w*.6) if i % 2 else (w*.6, w); t = min(y+h, top or s.y1); xs = sorted((cx+sx*d, cx-sx*a)); zs = sorted((cz+sz*d, cz-sz*b))
                    m.box(mat, xs[0], xs[1], y+.012, t-.012, zs[0], zs[1], C(col, .93+.13*m.r.random()), bv=.015 if m.q > 1 else 0, skip='x-' if sx > 0 else 'x+'); y += h; i += 1
    def band(s, mat, y0, y1, out, col, bv=0, skip=''):
        x0, x1, z0, z1 = s.b; s.m.box(mat, x0-out, x1+out, y0, y1, z0-out, z1+out, col, bv, skip)

def mdrum(R, rf, cx=0, cz=0):
    """A round wall whose u is metres along it at radius R, 0 at the north, running west."""
    P, N = drum(rf, cx, cz); return (lambda u, v, d: P(u/R, v, d)), (lambda u, v: N(u/R, v))
def rop(R, a, w, v0, v1, arch=1, dep=.4): return Op(a*R-w/2, a*R+w/2, v0, v1, arch, dep)
