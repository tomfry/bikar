"""The mesh kit behind Bikar's own vehicles, boats and aircraft (vehicles.py runs them; needs Blender's Python for numpy
and its ray caster). Everything is in the app's frame: metres, +x east, +y up, +z south, a model's front to the north (-z).

A model is a list of pieces (a tube, a turned shape, a loft...). Each corner's normal is worked out within its piece: smooth
where faces meet at less than the piece's `crease`, hard where they don't. At the end every corner is shaded by how much of
the sky it sees (ambient occlusion, by casting rays at the whole model) and by the dirt it has picked up, both written into
the vertex colours. `level` is 0 for the far version, 1 for the full one, 2 for the .hi: `m.n(8, 20, 40)` picks by it.
"""
import math, os, random
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import tessellate_polygon

HERE = os.path.dirname(os.path.abspath(__file__))
CONTENT = os.path.join(HERE, '..', '..', '..', 'Content')
BASE, VELORA = os.path.join(CONTENT, 'Base', 'models'), os.path.join(CONTENT, 'Maps', 'velora', 'models')
X, Y, Z = np.eye(3)
WHITE = '#ffffff'


def V(*a): return np.array(a[0] if len(a) == 1 else a, float)
def unit(v): v = np.asarray(v, float); n = np.linalg.norm(v); return v / n if n > 1e-12 else v
def lerp(a, b, t): return a + (b - a) * t
def smooth(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
def hexc(h): return h if not isinstance(h, str) else tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
def lin(c): c = np.asarray(c, float); return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
def srgb(c): c = np.clip(np.asarray(c, float), 0, 1); return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)
def curve(pts, t):
    """Piecewise value of y at t through [(t, y)...], eased by a monotone cubic."""
    if t <= pts[0][0]: return pts[0][1]
    for k in range(len(pts) - 1):
        (a, ya), (b, yb) = pts[k], pts[k + 1]
        if t <= b:
            s = lambda i: 0 if i <= 0 or i >= len(pts) - 1 else ((pts[i + 1][1] - pts[i][1]) / (pts[i + 1][0] - pts[i][0]), (pts[i][1] - pts[i - 1][1]) / (pts[i][0] - pts[i - 1][0]))
            def m(i):
                if i == 0: return (pts[1][1] - pts[0][1]) / (pts[1][0] - pts[0][0])
                if i == len(pts) - 1: return (pts[-1][1] - pts[-2][1]) / (pts[-1][0] - pts[-2][0])
                p, q = s(i); return 0 if p * q <= 0 else 2 * p * q / (p + q)
            h = b - a; u = (t - a) / h; ma, mb = m(k), m(k + 1)
            return (2*u**3 - 3*u**2 + 1) * ya + (u**3 - 2*u**2 + u) * h * ma + (-2*u**3 + 3*u**2) * yb + (u**3 - u**2) * h * mb
    return pts[-1][1]
def bez(p, n):
    """A smooth line of n+1 points through the points p (Catmull-Rom)."""
    p = [V(q) for q in p]; q = [2*p[0] - p[1]] + p + [2*p[-1] - p[-2]]; out = []
    for i in range(n + 1):
        t = i / n * (len(p) - 1); k = min(int(t), len(p) - 2); u = t - k; a, b, c, d = q[k:k + 4]
        out.append(.5 * (2*b + (c - a)*u + (2*a - 5*b + 4*c - d)*u*u + (3*b - a - 3*c + d)*u**3))
    return out
def rrect(w, h, r, seg=3, cx=0, cy=0):
    """A rounded rectangle, counter-clockwise."""
    o = []
    for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for i in range(seg + 1):
            a = math.pi / 2 * (k + i / seg); o.append((cx + sx * (w / 2 - r) + r * math.cos(a), cy + sy * (h / 2 - r) + r * math.sin(a)))
    return o
def ngon(r, n, cx=0, cy=0, a0=0): return [(cx + r * math.cos(a0 + 2 * math.pi * k / n), cy + r * math.sin(a0 + 2 * math.pi * k / n)) for k in range(n)]
def rounded(pts, r, seg=3):
    """The polygon `pts` with its corners rounded to radius r (a number, or one a corner)."""
    o = []; n = len(pts)
    for i in range(n):
        rr = r[i] if isinstance(r, (list, tuple)) else r
        p, a, b = V(pts[i]), V(pts[i - 1]), V(pts[(i + 1) % n]); u, v = unit(a - p), unit(b - p); c = np.clip(u @ v, -1, 1); half = math.acos(c) / 2
        if rr <= 0 or abs(math.tan(half)) < 1e-6 or half > 1.55: o.append(tuple(p)); continue
        d = min(rr / math.tan(half), .49 * np.linalg.norm(a - p), .49 * np.linalg.norm(b - p))
        for k in range(seg + 1):
            t = k / seg; o.append(tuple((1 - t)**2 * (p + u * d) + 2 * t * (1 - t) * p + t * t * (p + v * d)))
    return o
def frame(d, up=Y):
    """A rotation whose third column is d."""
    d = unit(d); s = np.cross(up, d)
    if np.linalg.norm(s) < 1e-3: s = np.cross(X if abs(d[0]) < .9 else Z, d)
    s = unit(s); return np.column_stack([s, np.cross(d, s), d])
def rot(axis, deg): return np.array(Matrix.Rotation(math.radians(deg), 3, Vector(axis)))


class M:
    def __init__(s, level): s.level = level; s.F = []; s.T = [(np.eye(3), np.zeros(3))]; s.part = None; s.parts = []; s.rng = random.Random(7); s.thin = .015
    def n(s, far, full, hi=None): return (far, full, full if hi is None else hi)[s.level]
    @property
    def far(s): return s.level == 0
    @property
    def hi(s): return s.level == 2

    # Where the next pieces go: `with m.at((x, y, z), rot(Y, 30)):`, `with m.mirror():` (x turned to -x), `with m.named('door', pivot):`
    def at(s, p=(0, 0, 0), R=None, scale=1):
        R = np.eye(3) if R is None else np.asarray(R, float); return _With(s.T, (s.T[-1][0] @ (R * scale), s.T[-1][0] @ V(p) + s.T[-1][1]))
    def mirror(s, axis=0): D = np.eye(3); D[axis, axis] = -1; return s.at(R=D)
    def sides(s):
        """Runs the body twice: as it is, and mirrored in x."""
        for k in (1, -1):
            with s.at(R=np.diag([k, 1, 1])): yield k
    def named(s, name, pivot): return _Part(s, (name, tuple(pivot), len(s.parts)))

    def piece(s, P, faces, mat, col=WHITE, crease=38, ao=1., flip=None, noise=0., cast=True):
        """P: points; faces: lists of indices; mat, col: one, or a function of the face's number (col may give one a corner).
        flip None: turned outwards by itself (a closed shape); False or True: as given, or the other way."""
        A, t = s.T[-1]; P = np.asarray(P, float).reshape(-1, 3); Q = P @ A.T + t
        key = {}; idx = np.array([key.setdefault(tuple(np.round(p, 5)), len(key)) for p in Q]); W = np.zeros((len(key), 3)); W[idx] = Q
        out = []
        for fi, f in enumerate(faces):
            g = [int(idx[i]) for i in f]; keep = [k for k in range(len(g)) if g[k] != g[k - 1]]
            if len({g[k] for k in keep}) < 3 or len(keep) < 3: continue
            out.append((fi, [g[k] for k in keep], [f[k] for k in keep]))
        def nrm(g): a = W[g[0]]; return sum((np.cross(W[g[k]] - a, W[g[k + 1]] - a) for k in range(1, len(g) - 1)), np.zeros(3))
        N = [nrm(g) for _, g, _ in out]
        out, N = [o for o, n in zip(out, N) if n @ n > 1e-16], [n for n in N if n @ n > 1e-16]
        if flip is None:
            c = W.mean(0); vol = sum(float((W[g].mean(0) - c) @ n) for (_, g, _), n in zip(out, N)); turn = vol < 0
        else: turn = flip != (np.linalg.det(A) < 0)
        if turn: out = [(a, g[::-1], f[::-1]) for a, g, f in out]; N = [-n for n in N]
        U = [unit(n) for n in N]; adj = {}
        for k, (_, g, _) in enumerate(out):
            for v in g: adj.setdefault(v, []).append(k)
        cc = math.cos(math.radians(crease)); base = None if callable(col) else hexc(col)
        for k, (fi, g, f) in enumerate(out):
            ns = [tuple(unit(sum((N[j] for j in adj[v] if U[j] @ U[k] > cc), np.zeros(3)) + N[k] * 1e-6)) for v in g]
            c = base if base is not None else col(fi)
            c = [hexc(x) for x in c] if isinstance(c, list) else [hexc(c)] * len(g)
            if isinstance(c, list) and len(c) != len(g): c = [c[0]] * len(g)
            if noise: q = 1 + s.rng.uniform(-noise, noise); c = [tuple(min(1, x * q) for x in y) for y in c]
            s.F.append([mat(fi) if callable(mat) else mat, [W[v] for v in g], ns, c, s.part, ao, cast])

    # --- shapes ---
    def grid(s, G, mat, col=WHITE, closed_u=False, closed_v=False, cap=(False, False), **k):
        """A sheet through rows of points G[i][j]; closed_v joins each row's ends, closed_u the last row to the first; cap: fans over the
        first and last row. mat and col may be functions of (i, j)."""
        nu, nv = len(G), len(G[0]); P = [p for r in G for p in r]; F, where = [], []
        for i in range(nu if closed_u else nu - 1):
            for j in range(nv if closed_v else nv - 1):
                a, b, c, d = i * nv + j, i * nv + (j + 1) % nv, (i + 1) % nu * nv + (j + 1) % nv, (i + 1) % nu * nv + j
                F.append([a, b, c, d]); where.append((i, j))
        for e, i in ((0, 0), (1, nu - 1)):
            if cap[e]:
                P.append(np.mean([V(q) for q in G[i]], 0)); c = len(P) - 1; r = i * nv
                for j in range(nv if closed_v else nv - 1): F.append(([c, r + (j + 1) % nv, r + j] if e == 0 else [c, r + j, r + (j + 1) % nv])); where.append((-1 if e == 0 else nu, j))
        f = lambda q: (lambda n: q(*where[n])) if callable(q) else q
        s.piece(P, F, f(mat), f(col), **k)

    def tube(s, pts, r, n, mat, col=WHITE, closed=False, caps=True, flat=1., up=Y, **k):
        """A pipe along pts; r: its radius, or one a point; flat: its height over its width."""
        p = [V(q) for q in pts]; m = len(p); rs = r if isinstance(r, (list, tuple)) else [r] * m; G = []; R = None
        if s.level == 1 and max(rs) <= .02 and n > 4: n = 4; k.setdefault('crease', 95)    # a thin pipe: four sides, shaded round
        for i in range(m):
            d = unit((p[(i + 1) % m] - p[i - 1]) if closed or 0 < i < m - 1 else (p[1] - p[0] if i == 0 else p[-1] - p[-2]))
            if R is None: R = frame(d, up)
            else:
                a = R[:, 2]; ax = np.cross(a, d); sn = np.linalg.norm(ax)
                if sn > 1e-9: R = np.array(Matrix.Rotation(math.atan2(sn, a @ d), 3, Vector(ax / sn))) @ R
            G.append([p[i] + R @ V(rs[i] * math.cos(t), rs[i] * flat * math.sin(t), 0) for t in (2 * math.pi * (q + .5) / n for q in range(n))])
        k.setdefault('crease', 62 if n < 8 else 50); k.setdefault('cast', max(rs) > s.thin); s.grid(G, mat, col, closed_u=closed, closed_v=True, cap=(caps and not closed,) * 2, **k)

    def lathe(s, prof, n, mat, col=WHITE, at=(0, 0, 0), axis=Y, sweep=360, **k):
        """Turned about `axis` through `at`: prof is [(along, radius)...]. mat and col may be functions of (profile step, side)."""
        R = frame(axis); c = V(at); full = sweep == 360; m = n if full else n + 1
        G = [[c + R @ V(r * math.cos(a), r * math.sin(a), t) for a in (math.radians(sweep) * q / n for q in range(m))] for t, r in prof]
        s.grid(G, mat, col, closed_v=full, **k)

    def ball(s, c, r, n, mat, col=WHITE, squash=(1, 1, 1), **k):
        q = max(3, n // 2)
        with s.at(c, np.diag([float(x) for x in squash])): s.lathe([(-r * math.cos(math.pi * i / q), r * math.sin(math.pi * i / q) if 0 < i < q else 0) for i in range(q + 1)], n, mat, col, crease=80, **k)

    def prism(s, poly, lo, hi, mat, col=WHITE, axis=Z, bevel=0., up=Y, at=(0, 0, 0), steps=1, **k):
        """The outline poly [(x, y)...] pushed from lo to hi along axis (its x and y: the frame's with `up`), its two rims bevelled."""
        R = frame(axis, up); c = V(at); n = len(poly); p = [V(q) for q in poly]
        area = sum(p[i][0] * p[(i + 1) % n][1] - p[(i + 1) % n][0] * p[i][1] for i in range(n))
        if area < 0: p = p[::-1]
        def inset(d):
            o = []
            for i in range(n):
                u, v = unit(p[i] - p[i - 1]), unit(p[(i + 1) % n] - p[i]); a, b = V(-u[1], u[0]), V(-v[1], v[0]); m = a + b; q = m @ a
                o.append(p[i] + m * (d / q if q > .25 else d))
            return o
        if not bevel: rings = [(p, lo), (p, hi)]
        else:
            q = [(inset(bevel * (1 - math.sin(math.pi / 2 * i / steps))) if i < steps else p, bevel * (1 - math.cos(math.pi / 2 * i / steps))) for i in range(steps + 1)]
            rings = [(a, lo + b) for a, b in q] + [(a, hi - b) for a, b in q[::-1]]
        P = [c + R @ V(q[0], q[1], t) for ring, t in rings for q in ring]; F = []
        for r in range(len(rings) - 1):
            for i in range(n): j = (i + 1) % n; F.append([r * n + i, r * n + j, (r + 1) * n + j, (r + 1) * n + i])
        ring = [Vector((q[0], q[1], 0)) for q in rings[0][0]]; tri = tessellate_polygon([ring]); e = (len(rings) - 1) * n
        for a, b, d in tri:
            z = (ring[b] - ring[a]).cross(ring[d] - ring[a]).z
            if z < 0: b, d = d, b
            F += [[a, d, b], [e + a, e + b, e + d]]
        k.setdefault('crease', 50); s.piece(P, F, mat, col, flip=False, **k) if np.linalg.det(R) > 0 else s.piece(P, F, mat, col, flip=True, **k)

    def box(s, c, size, mat, col=WHITE, bevel=0., R=None, **k):
        """A box centred on c."""
        w, h, d = size
        with s.at(c, R):
            if bevel and not s.far and (s.hi or max(size) > .055): b = bevel; s.piece(*_bevelbox(w / 2, h / 2, d / 2, b), mat, col, crease=50, **k)
            else: s.prism([(-w/2, -h/2), (w/2, -h/2), (w/2, h/2), (-w/2, h/2)], -d / 2, d / 2, mat, col, crease=30, **k)

    def plate(s, G, thick, mat, col=WHITE, back=None, **k):
        """A thin curved sheet with two faces and rims (a sail, a mudguard): G[i][j] its middle, `thick` metres through."""
        G = [[V(p) for p in r] for r in G]; nu, nv = len(G), len(G[0]); A, B = [], []
        for i in range(nu):
            a, b = [], []
            for j in range(nv):
                q = np.zeros(3); r = max(nu, nv)
                for di, dj in ((1, 1),):
                    u = G[min(i + 1, nu - 1)][j] - G[max(i - 1, 0)][j]; v = G[i][min(j + 1, nv - 1)] - G[i][max(j - 1, 0)]
                    if np.linalg.norm(u) < 1e-7: u = G[min(i + 1, nu - 1)][nv // 2] - G[max(i - 1, 0)][nv // 2]
                    if np.linalg.norm(v) < 1e-7: q0 = min(max(i, 1), nu - 2) if nu > 2 else i; v = G[q0 if q0 != i else (i + 1) % nu][-1] - G[q0 if q0 != i else (i + 1) % nu][0]
                    q = unit(np.cross(u, v))
                a.append(G[i][j] + q * thick / 2); b.append(G[i][j] - q * thick / 2)
            A.append(a); B.append(b)
        P = [p for r in A for p in r] + [p for r in B for p in r]; o = nu * nv; F = []; side = []; where = []
        for i in range(nu - 1):
            for j in range(nv - 1):
                q = [i * nv + j, i * nv + j + 1, (i + 1) * nv + j + 1, (i + 1) * nv + j]; F.append(q); side.append(0); F.append([o + x for x in q[:1] + q[:0:-1]]); side.append(1); where += [(i, j)] * 2
        rim = [j for j in range(nv)] + [i * nv + nv - 1 for i in range(1, nu)] + [(nu - 1) * nv + j for j in range(nv - 2, -1, -1)] + [i * nv for i in range(nu - 2, 0, -1)]
        for a, b in zip(rim, rim[1:] + rim[:1]): F.append([a, o + a, o + b, b]); side.append(2); where.append((0, 0))
        c = (lambda n: back if side[n] == 1 and back else (col(*where[n]) if callable(col) else col)); mm = (lambda n: mat(*where[n]) if callable(mat) else mat)
        k.setdefault('crease', 60); s.piece(P, F, mm, c, flip=True, **k)

    def ribbon(s, pts, normals, w, mat, col=WHITE, off=.003, closed=False, **k):
        """A flat strip w wide along pts, lying `off` above a surface with those normals (a panel gap, a painted line)."""
        p = [V(q) for q in pts]; q = [unit(x) for x in normals]; m = len(p); G = []
        for i in range(m):
            d = p[(i + 1) % m] - p[i - 1] if closed or 0 < i < m - 1 else (p[1] - p[0] if i == 0 else p[-1] - p[-2]); a = unit(np.cross(q[i], d)) * w / 2; c = p[i] + q[i] * off
            G.append([c - a, c + a])
        k.setdefault('ao', .5); k.setdefault('cast', False); s.grid(G, mat, col, closed_u=closed, flip=True, crease=80, **k)

    def halo(s, c, size, col, mat='halo'):
        """A glow round a light that always faces the camera, `size` metres across."""
        A, t = s.T[-1]; s.F.append([mat, [A @ V(c) + t] * 4, [tuple(Y)] * 4, [hexc(col)] * 4, s.part, 0, False]); s.F[-1].append(size)

    def text(s, t, at, R, h, mat, col, w=None, weight=.16, off=.0, **k):
        """Letters h metres tall drawn in strokes, in the plane of R's first two columns, from `at` (their middle)."""
        gw = .62 * h; total = gw * len(t) * 1.3 - gw * .3; sc = 1 if not w else min(1, w / total); x = -total * sc / 2; R = np.asarray(R); at = V(at)
        for ch in t:
            for st in FONT.get(ch, ()):
                pts = [at + R @ V(x + st[i] / 2 * gw * sc, (st[i + 1] / 4 - .5) * h, off) for i in range(0, len(st), 2)]
                p = [];  # each stroke a mitred strip
                s.ribbon(pts, [R[:, 2]] * len(pts), weight * h, mat, col, off=0, **k)
            x += gw * 1.3 * sc

    def load(s, path, mats=None, keep=None):
        """Another model's faces, as they are (one adapted by adapt.py, set into this one); mats renames its materials,
        keep(points, material, part's name) says which faces to take. Its named parts stay parts."""
        A, t = s.T[-1]; N3 = np.linalg.inv(A).T; P, C, N, mat, part, piv = [], [], [], '', s.part, V(0, 0, 0); last = None
        for l in list(open(path)):
            k = l.split()
            if not k: continue
            if k[0] == 'v': P.append(V([float(x) for x in k[1:4]])); C.append(tuple(map(float, k[4:7])) or (1., 1., 1.))
            elif k[0] == 'vn': N.append(unit(N3 @ V([float(x) for x in k[1:4]])))
            elif k[0] == 'usemtl': mat = k[1]
            elif k[0] == 'o': last = k[1]; part = None
            elif k[0] == '#' and len(k) > 4 and k[1] == 'pivot': piv = V([float(x) for x in k[2:5]])
            elif k[0] == 'f':
                if last and part is None: part = (last, tuple(piv), len(s.parts)); s.parts.append(part)
                q = [[int(x) if x else 0 for x in (w + '//').split('/')[:3]] for w in k[1:]]; g = lambda i, L_: L_[i - 1 if i > 0 else i]
                pts = [g(x[0], P) + piv for x in q]
                if keep and not keep(pts, mat, last): continue
                s.F.append([(mats or {}).get(mat, mat), [A @ p + t for p in pts], [tuple(g(x[2], N)) for x in q], [g(x[0], C) for x in q], part, 1., True])

    def lay(s, first, mat, n, off, cut=.35):
        """The faces from number `first` on (a name just written) laid on the surface of `mat` they stand before, along n."""
        from mathutils.bvhtree import BVHTree; from mathutils import Vector
        vs, fs = [], []
        for f in s.F[:first]:
            if f[0] == mat: fs.append(list(range(len(vs), len(vs) + len(f[1])))); vs += [Vector(tuple(p)) for p in f[1]]
        tree = BVHTree.FromPolygons(vs, fs); n = unit(n); new = []
        for f in s.F[first:]:
            p = [V(q) for q in f[1]]; rows = [(p, f[2], f[3])]
            if len(p) == 4:
                e = 0 if np.linalg.norm(p[1] - p[0]) >= np.linalg.norm(p[2] - p[1]) else 1; a, b, c, d = [p[(i + e) % 4] for i in range(4)]; k = max(1, math.ceil(np.linalg.norm(b - a) / cut))
                rows = [([lerp(a, b, i / k), lerp(a, b, (i + 1) / k), lerp(d, c, (i + 1) / k), lerp(d, c, i / k)], f[2], f[3]) for i in range(k)]
            for q, nn, c in rows:
                out, on = [], []
                for x in q:
                    h = tree.ray_cast(Vector(tuple(x + n * 3)), Vector(tuple(-n))); hit = h[0] is not None; m_ = V(h[1]) if hit else n; m_ = m_ if m_ @ n > 0 else -m_
                    out.append((V(h[0]) if hit else x) + m_ * off); on.append(tuple(m_))
                new.append([f[0], out, on, c] + list(f[4:]))
        s.F[first:] = new

    def rail(s, pts, h, mat, col=WHITE, every=1.2, bars=3, r=.018, closed=False, post=None):
        """A ship's rail along the deck's edge pts: posts, a top rail and thinner bars."""
        p = [V(q) for q in pts]; n = s.n(3, 4, 6); up = V(0, h, 0)
        s.tube([q + up for q in p], r * 1.3, s.n(3, 5, 7), mat, col, closed=closed, cast=False)
        for b in range(1, bars): s.tube([q + up * b / bars for q in p], r * .6, n - (n > 3), mat, col, closed=closed, cast=False)
        q = p + [p[0]] if closed else p; d = [0]
        for a, b in zip(q, q[1:]): d.append(d[-1] + np.linalg.norm(b - a))
        k = max(1, round(d[-1] / every))
        for i in range(k + (0 if closed else 1)):
            t = d[-1] * i / k; j = min(int(np.searchsorted(d, t, 'right')) - 1, len(q) - 2); c = lerp(q[j], q[j + 1], (t - d[j]) / max(d[j + 1] - d[j], 1e-9)); s.tube([c, c + up], r, n, mat, col, cast=False, caps=False)

    # --- finishing ---
    def shade(s, reach, strength=.75, rays=40, ground=None):
        """Darkens each corner by how much of what's within `reach` metres hides the sky from it."""
        tri = [(f[1][0], f[1][i], f[1][i + 1]) for f in s.F for i in range(1, len(f[1]) - 1) if f[6] and f[0] not in ('halo', 'light', 'lamplight') and not f[0].startswith('glow')]
        P = [Vector(p) for t in tri for p in t]; I = [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(tri))]
        if ground is not None: n = len(P); P += [Vector((x, ground, z)) for x, z in ((-900, -900), (900, -900), (900, 900), (-900, 900))]; I += [(n, n + 1, n + 2), (n, n + 2, n + 3)]
        T = BVHTree.FromPolygons(P, I); rng = random.Random(3); D = []
        for i in range(rays): r = math.sqrt((i + .5) / rays); a = i * 2.399963; D.append((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r)))
        seen = {}; eps = min(.004, reach * .004)
        for f in s.F:
            if f[0].startswith('glow') or f[0] in ('halo', 'light', 'lamplight') or not f[5]: continue
            mid = np.mean(f[1], 0); new = []
            for p, n, c in zip(f[1], f[2], f[3]):
                p2 = p + (mid - p) * .06; key = (tuple(np.round(p2, 3)), tuple(np.round(n, 2)))
                if key not in seen:
                    R = frame(n, Y); o = Vector(p2 + np.asarray(n) * eps); hid = 0
                    for d in D:
                        h = T.ray_cast(o, Vector(R @ np.array(d)), reach)
                        if h[0] is not None: hid += 1 - (h[3] / reach) ** 1.5
                    seen[key] = hid / rays
                k = 1 - min(1, strength * f[5]) * seen[key]; new.append(tuple(srgb(lin(c) * k)))
            f[3] = new

    def backs(s, low=-.1, least=5e-5):
        """A second face behind every face whose back can be seen from outside (a hull's inside, a bulwark, a hole a light version's
        thinning left): the app draws only the fronts."""
        skip = lambda f: f[0] in ('halo', 'light', 'lamplight') or f[0].startswith(('drape', 'glow'))
        fs = [f for f in s.F if not skip(f)]; P, I = [], []
        for f in fs:
            n = len(P); P += [Vector(p) for p in f[1]]; I += [(n, n + i, n + i + 1) for i in range(1, len(f[1]) - 1)]
        T = BVHTree.FromPolygons(P, I); D = []; new = []
        for i in range(48): z = 1 - (2 * i + 1) / 48; a = i * 2.399963; r = math.sqrt(1 - z * z); D.append(V(r * math.cos(a), z, r * math.sin(a)))
        for f in fs:
            c = [V(p) for p in f[1]]; n = sum((np.cross(c[i] - c[0], c[i + 1] - c[0]) for i in range(1, len(c) - 1)), np.zeros(3)); a = np.linalg.norm(n)
            if a / 2 < least: continue
            n = n / a; mid = np.mean(c, 0); hit = 0
            O = [Vector(q - n * .0012) for q in [mid] + ([mid + (p - mid) * .8 for p in c] if a > .004 else [])]
            for d in D:
                if d @ n > -.12 or d[1] < low: continue
                if any(T.ray_cast(o, Vector(d))[0] is None for o in O):
                    hit += 1
                    if hit > 1: break
            if hit > 1:
                k = [c[0] - n * .003] + [p - n * .003 for p in c[:0:-1]]; q = [f[2][0]] + list(f[2][:0:-1])
                new.append([f[0], k, [tuple(-np.asarray(x)) for x in q], [f[3][0]] + list(f[3][:0:-1]), *f[4:]])
        s.F += new; print('   ', len(new), 'backs')

    def tone(s, fn, mats=None):
        """fn(point, normal, sRGB colour, material) -> the corner's new colour (dirt, wear, fading)."""
        for f in s.F:
            if mats is None or f[0] in mats: f[3] = [tuple(np.clip(fn(p, n, c, f[0]), 0, 1)) for p, n, c in zip(f[1], f[2], f[3])]

    def dirt(s, y0, y1, col='#6b5b48', amount=.5, mats=None):
        d = V(hexc(col))
        def fn(p, n, c, m): t = amount * (1 - smooth((p[1] - y0) / (y1 - y0))) * (.75 + .25 * math.sin(p[0] * 7.1 + p[2] * 5.3)); return V(c) * (1 - t) + d * V(c).max() ** .3 * t
        s.tone(fn, mats)

    def tris(s): return sum(len(f[1]) - 2 for f in s.F)
    def write(s, name, folder, head):
        """The model as <folder>/<name>[.far|.hi].obj."""
        full = name + ('.far', '', '.hi')[s.level]; seen, F = set(), []
        for f in s.F:
            c, (_, piv, k) = f[1], f[4] or ('', (0, 0, 0), -1); q = [V(p) - V(piv) for p in c]; r = [tuple(np.round(p, 4) + 0.) for p in q]
            keep = [i for i in range(len(r)) if r[i] != r[i - 1]]
            if f[0] != 'halo' and len({r[i] for i in keep}) < 3: continue
            if f[0] not in ('halo', 'lamplight'):
                kk = (k, tuple(sorted(r)));
                if kk in seen: continue
                seen.add(kk)
                t = [np.linalg.norm(np.cross(V(r[keep[i]]) - V(r[keep[0]]), V(r[keep[i + 1]]) - V(r[keep[0]]))) / 2 for i in range(1, len(keep) - 1)]
                if min(t) < 1.2e-9:
                    if max(t) < 1.2e-9: continue
                    for i, a in enumerate(t):   # the slivers of a folded quad left out, the rest as triangles
                        if a >= 1.2e-9: F.append((k, f[0], [(r[keep[z]], f[2][keep[z]], f[3][keep[z]]) for z in (0, i + 1, i + 2)]))
                    continue
            F.append((k, f[0], [(r[i], f[2][i], f[3][i]) for i in keep]) if f[0] not in ('halo',) else (k, f[0], [(r[i], f[2][i], f[3][i]) for i in range(4)], f[7]))
        n = sum(len(f[2]) - 2 for f in F); v, vn, L, nt = {}, {}, [], 0; fv = lambda x: ('%.4f' % x).rstrip('0').rstrip('.') if abs(x) > 5e-5 else '0'
        for part in [-1] + [p[2] for p in s.parts]:
            sub = [f for f in F if f[0] == part]
            if not sub: continue
            if part >= 0: p = s.parts[part]; L += [f'o {p[0]}', '# pivot ' + ' '.join(fv(x) for x in p[1])]
            for mat in dict.fromkeys(f[1] for f in sub):
                fs = [f for f in sub if f[1] == mat]; body = []
                for f in fs:
                    c = []
                    if mat == 'halo':
                        p, q, k = f[2][0]; b = ' '.join('%.3f' % x for x in q)
                        if b not in vn: vn[b] = len(vn) + 1; L.append('vn ' + b)
                        for z, uv in enumerate(('0 0', '1 0', '1 1', '0 1')): v[object()] = len(v) + 1; nt += 1; L += ['v ' + ' '.join(fv(x) for x in p) + ' ' + ' '.join('%.4f' % x for x in k), f'vt {uv} {f[3] / 100:.4f}']; c.append(f'{len(v)}/{nt}/{vn[b]}')
                        body.append('f ' + ' '.join(c)); continue
                    for p, q, k in f[2]:
                        a = ' '.join(fv(x) for x in p) + ' ' + ' '.join('%.3f' % x for x in k); b = ' '.join('%.3f' % (x + 0.) for x in q)
                        if a not in v: v[a] = len(v) + 1; L.append('v ' + a)
                        if b not in vn: vn[b] = len(vn) + 1; L.append('vn ' + b)
                        c.append(f'{v[a]}//{vn[b]}')
                    body.append('f ' + ' '.join(c))
                L += [f'usemtl {mat}'] + body
        L = [l for l in L if l[0] == 'v'] + [l for l in L if l[0] != 'v']    # every corner before the first face, as tools that mend normals want
        path = os.path.join(folder, full + '.obj'); top = [f'# {full}: {n} triangles.'] + ['# ' + h for h in head]
        with open(path + '.tmp', 'w') as o: o.write('\n'.join(top + L) + '\n')
        os.replace(path + '.tmp', path); p = np.array([q for f in s.F for q in f[1]]); print(f'{full}: {n} triangles, {np.round(p.min(0), 2)} to {np.round(p.max(0), 2)}', flush=True)


class _With:
    def __init__(s, st, v): s.st, s.v = st, v
    def __enter__(s): s.st.append(s.v)
    def __exit__(s, *a): s.st.pop()
class _Part:
    def __init__(s, m, p): s.m, s.p = m, p; m.parts.append(p)
    def __enter__(s): s.old = s.m.part; s.m.part = s.p
    def __exit__(s, *a): s.m.part = s.old
def _bevelbox(a, b, c, r):
    P, F, ix = [], [], {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                for k in range(3): q = [sx * (a - r), sy * (b - r), sz * (c - r)]; q[k] += (sx, sy, sz)[k] * r; ix[sx, sy, sz, k] = len(P); P.append(q)
    for k in range(3):
        u, w = (k + 1) % 3, (k + 2) % 3
        def g(e, x, y, j=k): t = [0, 0, 0]; t[k], t[u], t[w] = e, x, y; return ix[(*t, j)]
        for e in (-1, 1): q = [g(e, -1, -1), g(e, 1, -1), g(e, 1, 1), g(e, -1, 1)]; F.append(q if e > 0 else q[::-1])
        for x in (-1, 1):
            for y in (-1, 1): q = [g(-1, x, y, u), g(1, x, y, u), g(1, x, y, w), g(-1, x, y, w)]; F.append(q if x * y > 0 else q[::-1])
    for key in {k[:3] for k in ix}: q = [ix[(*key, k)] for k in range(3)]; F.append(q)
    A = np.array(P); return P, [q if np.cross(A[q[1]] - A[q[0]], A[q[2]] - A[q[0]]) @ A[q].mean(0) > 0 else q[::-1] for q in F]

# Letters as strokes on a grid 2 wide and 4 high: x, y, x, y...
FONT = {'A': [(0,0,0,3,1,4,2,3,2,0),(0,2,2,2)], 'B': [(0,0,0,4,1.6,4,2,3.5,2,2.5,1.6,2,0,2),(1.6,2,2,1.5,2,.5,1.6,0,0,0)], 'C': [(2,3.4,1.5,4,.5,4,0,3.4,0,.6,.5,0,1.5,0,2,.6)],
 'D': [(0,0,0,4,1.4,4,2,3.2,2,.8,1.4,0,0,0)], 'E': [(2,4,0,4,0,0,2,0),(0,2,1.6,2)], 'F': [(2,4,0,4,0,0),(0,2,1.6,2)], 'G': [(2,3.4,1.5,4,.5,4,0,3.4,0,.6,.5,0,1.5,0,2,.6,2,1.8,1.1,1.8)],
 'H': [(0,0,0,4),(2,0,2,4),(0,2,2,2)], 'I': [(1,0,1,4)], 'K': [(0,0,0,4),(2,4,0,1.8),(.7,2.4,2,0)], 'L': [(0,4,0,0,2,0)], 'M': [(0,0,0,4,1,2,2,4,2,0)], 'N': [(0,0,0,4,2,0,2,4)],
 'O': [(.5,0,0,.6,0,3.4,.5,4,1.5,4,2,3.4,2,.6,1.5,0,.5,0)], 'P': [(0,0,0,4,1.5,4,2,3.5,2,2.4,1.5,1.9,0,1.9)], 'Q': [(.5,0,0,.6,0,3.4,.5,4,1.5,4,2,3.4,2,.6,1.5,0,.5,0),(1.2,1,2,0)],
 'R': [(0,0,0,4,1.5,4,2,3.5,2,2.4,1.5,1.9,0,1.9),(1.1,1.9,2,0)], 'S': [(2,3.4,1.5,4,.5,4,0,3.4,0,2.6,.5,2,1.5,2,2,1.4,2,.6,1.5,0,.5,0,0,.6)], 'T': [(0,4,2,4),(1,4,1,0)],
 'U': [(0,4,0,.6,.5,0,1.5,0,2,.6,2,4)], 'V': [(0,4,1,0,2,4)], 'W': [(0,4,.4,0,1,2.4,1.6,0,2,4)], 'Y': [(0,4,1,2,2,4),(1,2,1,0)], '0': [(.5,0,0,.6,0,3.4,.5,4,1.5,4,2,3.4,2,.6,1.5,0,.5,0)],
 '1': [(.4,3.2,1.1,4,1.1,0)], '2': [(0,3.4,.5,4,1.5,4,2,3.4,2,2.6,0,0,2,0)], '3': [(0,4,2,4,1,2.4,2,1.5,2,.6,1.5,0,.5,0,0,.6)], '4': [(1.5,0,1.5,4,0,1.2,2,1.2)], '5': [(2,4,0,4,0,2.3,1.5,2.3,2,1.8,2,.6,1.5,0,0,0)],
 '6': [(2,3.6,1.5,4,.5,4,0,3.4,0,.6,.5,0,1.5,0,2,.6,2,1.7,1.5,2.2,0,2.2)], '7': [(0,4,2,4,.6,0)], '8': [(.5,2,0,2.6,0,3.4,.5,4,1.5,4,2,3.4,2,2.6,1.5,2,.5,2,0,1.4,0,.6,.5,0,1.5,0,2,.6,2,1.4,1.5,2)], '9': [(0,.4,.5,0,1.5,0,2,.6,2,3.4,1.5,4,.5,4,0,3.4,0,2.3,.5,1.8,2,1.8)]}


def wheel(m, c, r, w, rim, tyre='tyre', metal='hub', side=1, n=None, tread=0, lugs=5, style='cap', rubber='#1b1b1d', face='#c9cdd4', cap=None, wall=None, name=None):
    """A wheel turning about x at c, its outer face to +x (side 1) or -x. rim: the rim's radius. tread: how deep its blocks are cut
    (0 for a road tyre's grooves). style: 'cap' (a pressed steel wheel under a domed cap), 'spokes' (cast, `lugs` of them) or 'disc'."""
    n = n or m.n(12, 24, 44); h = w / 2; g = r - rim
    with m.at(c, np.diag([1., 1., 1.]) if side > 0 else np.diag([-1., 1., 1.])):
        prof = [(-h * .62, rim * .96), (-h * .86, rim + g * .10), (-h, rim + g * .42), (-h * .97, rim + g * .72), (-h * .80, r - g * .07), (-h * .62, r)]
        if m.far: prof = [(-h, rim), (-h * .8, r)]
        if tread or m.far: t = prof + [(-a, b) for a, b in prof[::-1]]
        else: gr = .008 + .012 * r; t = prof + [q for x in ((-.3, .3) if not m.hi else (-.42, -.14, .14, .42)) for q in ((x * h - .012 * h - .004, r), (x * h, r - gr), (x * h + .012 * h + .004, r))] + [(-a, b) for a, b in prof[::-1]]
        wl = hexc(wall) if wall else None
        m.lathe(t, n, tyre, (lambda i, j: wall if wl and i == 2 + (len(t) - 6 if False else 0) else rubber), axis=X, crease=32)
        if wl: m.lathe([(h * .93 + .004, rim + g * .20), (h + .004, rim + g * .42), (h * .985 + .004, rim + g * .60)], n, tyre, wall, axis=X, crease=60, flip=True)
        if tread and not m.far:    # chevrons of blocks standing on the carcass
            k = n * 2 // 3
            for i in range(k):
                for s_ in (-1, 1):
                    a = 2 * math.pi * (i + (.5 if s_ > 0 else 0)) / k; R = rot(X, -math.degrees(a)) @ rot(Y, 24 * s_)
                    p = V(s_ * h * .46, r * math.cos(a), -r * math.sin(a)) * V(1, 1, 1); q = R @ Y
                    m.box(V(s_ * h * .46, math.cos(a) * (r + tread / 2 - .01), -math.sin(a) * (r + tread / 2 - .01)), (h * .98, tread + .02, 2 * math.pi * r / k * .46), tyre, rubber, bevel=tread * .22 if m.hi else 0, R=rot(X, -math.degrees(a)) @ rot(Y, 20 * s_))
        q = m.n(8, 20, 40); lip = h * .84
        if style == 'cap':
            cap = cap or face
            m.lathe([(-lip, rim * .97), (lip * .98, rim * 1.0), (lip * 1.02, rim * .95), (lip * .80, rim * .90), (lip * .52, rim * .80), (lip * .62, rim * .60), (lip * .70, rim * .52)] if not m.far else [(h, rim), (lip * .6, rim * .7)], q, metal, face, axis=X, crease=40, flip=False)
            m.lathe([(lip * .66, rim * .56), (lip * .92, rim * .54), (lip * 1.1, rim * .40), (lip * 1.18, rim * .18), (lip * 1.2, 0)] if not m.far else [(lip * .6, rim * .7), (lip * 1.2, 0)], q, metal, cap, axis=X, crease=50, flip=False)
            if not m.far:
                for i in range(8): a = 2 * math.pi * i / 8; R = rot(X, math.degrees(a)); m.ribbon([V(lip * .57, 0, 0) + R @ V(0, rim * .70, -rim * .16 * k) for k in (-1, 1)], [X, X], rim * .13, 'dark', '#101012', off=.004)
        else:
            m.lathe([(-lip, rim * .97), (lip * .98, rim * 1.0), (lip * 1.02, rim * .94), (lip * .86, rim * .88), (-lip * .2, rim * .84)] if not m.far else [(lip, rim), (lip * .3, rim * .84)], q, metal, face, axis=X, crease=40, flip=False)
            m.lathe([(-lip * .2, rim * .86), (-lip * .16, 0)], q, metal, '#3a3c42' if style == 'spokes' else face, axis=X, flip=False)
            m.lathe([(-lip * .2, rim * .30), (lip * .72, rim * .27), (lip * .84, rim * .20), (lip * .84, 0)], q, metal, cap or face, axis=X, crease=40, flip=False)
            if style == 'spokes':
                for i in range(lugs):
                    a = 2 * math.pi * i / lugs
                    with m.at(R=rot(X, math.degrees(a))): m.prism([(-.13 * rim, rim * .1), (.13 * rim, rim * .1), (.17 * rim, rim * .93), (-.17 * rim, rim * .93)][::1], lip * .12, lip * .74, metal, face, axis=X, up=Y, bevel=0 if m.far else .02 * rim)
            if not m.far:
                for i in range(lugs): a = 2 * math.pi * (i + .5) / lugs; m.lathe([(lip * .5, .055 * rim), (lip * .92, .055 * rim), (lip * .94, 0)], 6, metal, '#8b9098', at=(0, rim * .19 * math.cos(a), rim * .19 * math.sin(a)), axis=X, crease=30, flip=False)
