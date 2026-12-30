"""Geometry in plain Python for the Mars and Neon Quarter generators (mars-neon.py and mars_neon_*.py): an OBJ being written, with
vertex colours, normals, named parts and Bikar's materials, at three levels of detail (far, full, hi).

Metres, +x east, +y up, front to the north (-z). A face's corners go counter-clockwise seen from outside; one given normals is
turned to agree with them. Colours are sRGB 0-1. `Mesh.weather` colours every corner by where it is: Mars's dust, a city's grime."""
import math, os

TAU = 2 * math.pi


def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def mul(a, s): return (a[0] * s, a[1] * s, a[2] * s)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def length(a): return math.sqrt(dot(a, a))
def norm(a):
    l = length(a)
    return (a[0] / l, a[1] / l, a[2] / l) if l > 1e-12 else (0.0, 1.0, 0.0)
def lerp(a, b, t): return tuple(x + (y - x) * t for x, y in zip(a, b))
def clamp(x, lo=0.0, hi=1.0): return min(max(x, lo), hi)
def hexc(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
def dim(c, s): return tuple(clamp(x * s) for x in c)
def steps(a, b, n): return [a + (b - a) * i / n for i in range(n + 1)]


def rnd(*k):
    """A number 0-1 worked out from whole numbers, the same every time."""
    h = 2166136261
    for x in k:
        h = ((h ^ (int(x) & 0xffffffff)) * 16777619) & 0xffffffff
        h ^= h >> 13
    h = (h * 0x5bd1e995) & 0xffffffff
    return ((h ^ (h >> 15)) & 0xffffff) / 0xffffff


def noise(p, s=1.0):
    """Smooth noise 0-1 at a point, its lumps `s` metres across."""
    x, y, z = p[0] / s, p[1] / s, p[2] / s
    i, j, k = math.floor(x), math.floor(y), math.floor(z)
    fx, fy, fz = x - i, y - j, z - k
    fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
    v = 0.0
    for a, wa in ((0, 1 - fx), (1, fx)):
        for b, wb in ((0, 1 - fy), (1, fy)):
            for c, wc in ((0, 1 - fz), (1, fz)):
                v += wa * wb * wc * rnd(i + a, j + b, k + c, 7)
    return v


def newell(ps):
    x = y = z = 0.0
    for i, p in enumerate(ps):
        q = ps[(i + 1) % len(ps)]
        x += (p[1] - q[1]) * (p[2] + q[2]); y += (p[2] - q[2]) * (p[0] + q[0]); z += (p[0] - q[0]) * (p[1] + q[1])
    return (x, y, z)


def frame(d, up=(0, 1, 0)):
    """Two directions square to `d` (its side and its up)."""
    d = norm(d)
    s = cross(d, up)
    if length(s) < 1e-4: s = cross(d, (0, 0, 1))
    s = norm(s)
    return s, cross(s, d)


CLEAN = ("glow", "halo", "light", "lamplight", "windows", "water", "screen")
def is_clean(mat): return mat is not None and mat.split("-")[0] in CLEAN


class Mesh:
    trim = False        # the full version of something no road comes near (it has a .hi for Ultra): what's under a pixel there is left out

    def __init__(self, level="full"):
        self.level = level
        self.parts = [(None, (0.0, 0.0, 0.0), {})]
        self.stack = [((1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0))]     # the columns x, y, z and the origin
        self.weather = None
        self.count = 0

    def q(self, far, full, hi):
        """The value for this level of detail."""
        return {"far": far, "full": full, "hi": hi}[self.level]

    @property
    def far(self): return self.level == "far"
    @property
    def hi(self): return self.level == "hi"

    # Where things go ------------------------------------------------------------------------------------------------
    def part(self, name, pivot=(0.0, 0.0, 0.0)):
        for i, p in enumerate(self.parts):
            if p[0] == name:
                self.parts.append(self.parts.pop(i)); return
        self.parts.append((name, tuple(map(float, pivot)), {}))

    def push(self, at=(0, 0, 0), yaw=0.0, pitch=0.0, roll=0.0, scale=1.0, basis=None):
        """A frame inside the current one: `yaw` degrees anticlockwise from above, `pitch` about x, `roll` about z; or a `basis`."""
        if basis is None:
            y, p, r = math.radians(yaw), math.radians(pitch), math.radians(roll)
            def turn(v):
                x, yy, z = v
                x, yy = x * math.cos(r) - yy * math.sin(r), x * math.sin(r) + yy * math.cos(r)
                yy, z = yy * math.cos(p) - z * math.sin(p), yy * math.sin(p) + z * math.cos(p)
                return (x * math.cos(y) + z * math.sin(y), yy, -x * math.sin(y) + z * math.cos(y))
            basis = [turn(v) for v in ((1, 0, 0), (0, 1, 0), (0, 0, 1))]
        sc = scale if isinstance(scale, tuple) else (scale,) * 3
        o = self.pt(at)
        self.stack.append(tuple(mul(self.dr(b), s) for b, s in zip(basis, sc)) + (o,))
        return self

    def __enter__(self): return self
    def __exit__(self, *a): self.stack.pop()

    def dr(self, v):
        X, Y, Z, _ = self.stack[-1]
        return tuple(X[i] * v[0] + Y[i] * v[1] + Z[i] * v[2] for i in range(3))

    def pt(self, v): return add(self.dr(v), self.stack[-1][3])

    # Faces ----------------------------------------------------------------------------------------------------------
    def face(self, ps, col, mat, nrm=None, uv=None, raw=False):
        """`col`: one colour, or one a corner. `nrm`: a normal a corner (or one for all); flat without. `raw`: unweathered."""
        ps = [self.pt(p) for p in ps]
        n = len(ps)
        cols = list(col) if isinstance(col[0], (tuple, list)) else [col] * n
        fn = newell(ps)
        if length(fn) < 1e-7: return
        fn = norm(fn)
        if nrm is not None:
            ns = [nrm] * n if not isinstance(nrm[0], (tuple, list)) else list(nrm)
            ns = [norm(self.dr(x)) for x in ns]
            s = (sum(x[0] for x in ns), sum(x[1] for x in ns), sum(x[2] for x in ns))
            if dot(fn, s) < 0:
                ps.reverse(); cols.reverse(); ns.reverse(); fn = mul(fn, -1)
                if uv: uv = uv[::-1]
        else: ns = [fn] * n
        name, piv, mats = self.parts[-1]
        if self.weather and not raw and not is_clean(mat):
            cols = [self.weather(add(p, piv), x, c, mat) for p, x, c in zip(ps, ns, cols)]
        self.count += n - 2
        mats.setdefault(mat, []).append((ps, cols, ns, uv))

    def quad(self, a, b, c, d, col, mat, nrm=None, uv=None): self.face([a, b, c, d], col, mat, nrm, uv)

    # Solids ---------------------------------------------------------------------------------------------------------
    def box(self, lo, hi, col, mat, bevel=0.0, skip="", top=None):
        """A box, its edges chamfered by `bevel`; `skip` leaves out faces (x X y Y z Z: the low and high ends); `top` colours the top."""
        lo, hi = tuple(map(min, lo, hi)), tuple(map(max, lo, hi))
        b = min(bevel, *(0.49 * (hi[i] - lo[i]) for i in range(3)))
        def P(sx, sy, sz, ax=None):
            q = []
            for i, s in enumerate((sx, sy, sz)):
                e = hi[i] if s > 0 else lo[i]
                q.append(e if ax == i or not b else e - s * b)
            return tuple(q)
        names = "xXyYzZ"
        for ax in range(3):
            u, v = (ax + 1) % 3, (ax + 2) % 3
            for s in (-1, 1):
                if names[2 * ax + (s > 0)] in skip: continue
                c = []
                for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    k = [0, 0, 0]; k[ax], k[u], k[v] = s, su, sv
                    c.append(P(*k, ax=ax))
                if s < 0: c.reverse()
                self.face(c, top if top and ax == 1 and s > 0 else col, mat)
        if not b: return
        gone = lambda ax, s: names[2 * ax + (s > 0)] in skip
        for ax in range(3):                                            # the twelve edges, along each axis
            u, v = (ax + 1) % 3, (ax + 2) % 3
            for su in (-1, 1):
                for sv in (-1, 1):
                    if gone(u, su) or gone(v, sv): continue
                    k0, k1 = [0] * 3, [0] * 3
                    k0[ax], k0[u], k0[v] = -1, su, sv; k1[ax], k1[u], k1[v] = 1, su, sv
                    n = [0, 0, 0]; n[u], n[v] = su, sv
                    self.face([P(*k0, ax=u), P(*k1, ax=u), P(*k1, ax=v), P(*k0, ax=v)], col, mat, norm(n))
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    if gone(0, sx) or gone(1, sy) or gone(2, sz): continue
                    self.face([P(sx, sy, sz, 0), P(sx, sy, sz, 1), P(sx, sy, sz, 2)], col, mat, norm((sx, sy, sz)))

    def cyl(self, a, b, r0, r1=None, n=12, col=(1, 1, 1), mat="plain", caps=(True, True), bevel=0.0, turn=0.0):
        """A round bar or cone from `a` to `b`, smooth round its side."""
        r1 = r0 if r1 is None else r1
        d = sub(b, a); L = length(d)
        if L < 1e-6: return
        d = norm(d); s, u = frame(d)
        prof = [(0.0, r0), (L, r1)]
        if bevel: prof = ([(0.0, r0 - bevel), (bevel, r0)] if caps[0] else [(0.0, r0)]) + ([(L - bevel, r1), (L, r1 - bevel)] if caps[1] else [(L, r1)])
        self._round(a, d, s, u, prof, n, col, mat, caps, turn)

    def _round(self, a, d, s, u, prof, n, col, mat, caps=(False, False), turn=0.0, arc=(0.0, 1.0), crease=0.80):
        """Rings (distance along d, radius) skinned; a corner between two segments is smooth unless it turns more than `crease`."""
        segs = []
        for (t0, r0), (t1, r1) in zip(prof, prof[1:]):
            l = math.hypot(t1 - t0, r1 - r0) or 1e-9
            segs.append(((r0 - r1) / l, (t1 - t0) / l))                 # (along d, outward)
        k = len(segs)
        ends = []
        for i in range(k):
            p, q = segs[i], segs[i]
            if i > 0 and dot((*segs[i - 1], 0), (*segs[i], 0)) > crease: p = (segs[i - 1][0] + segs[i][0], segs[i - 1][1] + segs[i][1])
            if i < k - 1 and dot((*segs[i + 1], 0), (*segs[i], 0)) > crease: q = (segs[i + 1][0] + segs[i][0], segs[i + 1][1] + segs[i][1])
            ends.append((p, q))
        full = arc == (0.0, 1.0)
        dirs = []
        for i in range(n + 1):
            t = TAU * (arc[0] + (arc[1] - arc[0]) * i / n) + turn
            dirs.append(add(mul(s, math.cos(t)), mul(u, math.sin(t))))
        if full: dirs[n] = dirs[0]
        P = lambda t, r, e: add(add(a, mul(d, t)), mul(e, r))
        N = lambda pr, e: norm(add(mul(d, pr[0]), mul(e, pr[1])))
        for i, ((t0, r0), (t1, r1)) in enumerate(zip(prof, prof[1:])):
            c = col[i] if isinstance(col, list) else col
            m = mat[i] if isinstance(mat, list) else mat
            if m is None: continue
            for j in range(n):
                e0, e1 = dirs[j], dirs[j + 1]
                if r1 < 1e-6: self.face([P(t0, r0, e0), P(t0, r0, e1), P(t1, 0, e0)], c, m, [N(ends[i][0], e0), N(ends[i][0], e1), N(ends[i][1], norm(add(e0, e1)))])
                elif r0 < 1e-6: self.face([P(t0, 0, e0), P(t1, r1, e1), P(t1, r1, e0)], c, m, [N(ends[i][0], norm(add(e0, e1))), N(ends[i][1], e1), N(ends[i][1], e0)])
                else: self.face([P(t0, r0, e0), P(t0, r0, e1), P(t1, r1, e1), P(t1, r1, e0)], c, m,
                                [N(ends[i][0], e0), N(ends[i][0], e1), N(ends[i][1], e1), N(ends[i][1], e0)])
        for w, (t, r), sg in ((0, prof[0], -1), (1, prof[-1], 1)):
            if caps[w] and r > 1e-6:
                c = (col[-w] if isinstance(col, list) else col); m = (mat[-w] if isinstance(mat, list) else mat)
                self.fan([P(t, r, e) for e in (dirs[:-1] if full else dirs)], c, m, mul(d, sg))

    def fan(self, ring, col, mat, nrm):
        """A flat many-sided face, in pieces of up to 8 corners."""
        while len(ring) > 8:
            self.face(ring[:8], col, mat, nrm); ring = [ring[0]] + ring[7:]
        if len(ring) > 2: self.face(ring, col, mat, nrm)

    def lathe(self, prof, n, col, mat, at=(0, 0, 0), axis=(0, 1, 0), caps=(False, False), arc=(0.0, 1.0), turn=0.0, crease=0.80):
        """A profile of (radius, height) turned about `axis` through `at`, bottom to top; a colour and material each segment if lists."""
        d = norm(axis); s, u = frame(d, (0, 0, 1) if abs(d[1]) > .9 else (0, 1, 0))
        self._round(at, d, s, u, [(y, r) for r, y in prof], n, col, mat, caps, turn, arc, crease)

    def bar(self, a, b, w, h=None, col=(1, 1, 1), mat="plain", up=(0, 1, 0), caps=True, sides=(0, 1, 2, 3)):
        """A square bar from `a` to `b`: `w` across, `h` deep (along `up`). `sides`: which to draw (2 the one facing `up`)."""
        h = w if h is None else h
        d = norm(sub(b, a)); s, u = frame(d, up)
        s, u = mul(s, w / 2), mul(u, h / 2)
        c = [add(add(mul(s, x), mul(u, y)), (0, 0, 0)) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        A, B = [add(a, x) for x in c], [add(b, x) for x in c]
        for i in sides:
            j = (i + 1) % 4
            self.face([A[i], A[j], B[j], B[i]], col, mat, norm(add(c[i], c[j])))
        if caps: self.face(A, col, mat, mul(d, -1)); self.face(B, col, mat, d)

    def ibeam(self, a, b, w, h, t, col, mat, up=(0, 1, 0)):
        """A rolled steel joist: two flanges and a web."""
        d = norm(sub(b, a)); _, u = frame(d, up); o = mul(u, h / 2 - t / 2)
        self.bar(add(a, o), add(b, o), w, t, col, mat, up); self.bar(sub(a, o), sub(b, o), w, t, col, mat, up)
        self.bar(a, b, t, h - 2 * t, col, mat, up, caps=False)

    def tube(self, ps, r, n, col, mat, caps=True, closed=False):
        """A pipe along points, its joints mitred."""
        k = len(ps)
        dirs = [norm(sub(ps[(i + 1) % k], ps[i])) for i in range(k if closed else k - 1)]
        rings = []
        s, u = frame(dirs[0])
        for i in range(k):
            a = dirs[(i - 1) % k] if closed or i > 0 else dirs[0]
            b = dirs[i % k] if closed or i < k - 1 else dirs[-1]
            t = norm(add(a, b)); c = max(dot(t, a), .35)
            s = norm(sub(s, mul(a, dot(s, a)))); u = cross(s, a)
            ring = []
            for j in range(n):
                q = TAU * j / n
                o = add(mul(s, r * math.cos(q)), mul(u, r * math.sin(q)))
                ring.append((add(ps[i], sub(o, mul(t, 0) if c > .999 else mul(a, dot(o, t) / c))), norm(o)))
            rings.append(ring)
            s = norm(sub(s, mul(b, dot(s, b)))); u = cross(s, b)
        for i in range(k if closed else k - 1):
            A, B = rings[i], rings[(i + 1) % k]
            for j in range(n):
                m = (j + 1) % n
                self.face([A[j][0], A[m][0], B[m][0], B[j][0]], col, mat, [A[j][1], A[m][1], B[m][1], B[j][1]])
        if caps and not closed:
            self.fan([x[0] for x in rings[0]], col, mat, mul(dirs[0], -1)); self.fan([x[0] for x in rings[-1]], col, mat, dirs[-1])

    def ring(self, at, axis, R, r, n, m, col, mat, arc=(0.0, 1.0)):
        """A torus (or an arc of one)."""
        d = norm(axis); s, u = frame(d, (0, 0, 1) if abs(d[1]) > .9 else (0, 1, 0))
        full = arc == (0.0, 1.0)
        def P(i, j):
            a = TAU * (arc[0] + (arc[1] - arc[0]) * (i % n if full else i) / n); b = TAU * j / m
            e = add(mul(s, math.cos(a)), mul(u, math.sin(a)))
            nn = add(mul(e, math.cos(b)), mul(d, math.sin(b)))
            return add(add(at, mul(e, R)), mul(nn, r)), nn
        for i in range(n):
            for j in range(m):
                c = [P(i, j), P(i + 1, j), P(i + 1, j + 1), P(i, j + 1)]
                self.face([x[0] for x in c], col, mat, [x[1] for x in c])

    def prism(self, poly, z0, z1, col, mat, caps=(True, True), smooth=False):
        """An outline (x, y), anticlockwise seen from +z, carried from z0 to z1."""
        k = len(poly)
        area = sum(poly[i][0] * poly[(i + 1) % k][1] - poly[(i + 1) % k][0] * poly[i][1] for i in range(k))
        if area < 0: poly = poly[::-1]
        en = []
        for i in range(k):
            (x0, y0), (x1, y1) = poly[i], poly[(i + 1) % k]
            en.append(norm((y1 - y0, x0 - x1, 0)))
        for i in range(k):
            j = (i + 1) % k; (x0, y0), (x1, y1) = poly[i], poly[j]
            n0 = n1 = en[i]
            if smooth:
                if dot(en[i - 1], en[i]) > .8: n0 = norm(add(en[i - 1], en[i]))
                if dot(en[j], en[i]) > .8: n1 = norm(add(en[j], en[i]))
            self.face([(x0, y0, z0), (x1, y1, z0), (x1, y1, z1), (x0, y0, z1)], col, mat, [n0, n1, n1, n0])
        for w, z, s in ((0, z0, -1), (1, z1, 1)):
            if caps[w]:
                for t in ears(poly): self.face([(*poly[i], z) for i in t], col, mat, (0, 0, s))

    def patch(self, f, us, vs, col, mat, gap=(0.02, 0.02), lift=0.05, seam=None, sub_=(1, 1), sides=False):
        """Panels over a surface. `f(u, v, h)` gives a point `h` off the surface and its normal there; `us`, `vs` are the joints.
        Each panel stands `lift` off the surface with `gap` (in u and v) round it, over a skin of `seam` (colour, material).
        `col`, `mat` may be functions of the panel (i, j); a mat of None leaves the panel out."""
        for i in range(len(us) - 1):
            for j in range(len(vs) - 1):
                c = col(i, j) if callable(col) else col
                m = mat(i, j) if callable(mat) else mat
                U, V = steps(us[i], us[i + 1], sub_[0]), steps(vs[j], vs[j + 1], sub_[1])
                if seam:
                    for a in range(sub_[0]):
                        for b in range(sub_[1]):
                            q = [f(U[a], V[b], 0), f(U[a + 1], V[b], 0), f(U[a + 1], V[b + 1], 0), f(U[a], V[b + 1], 0)]
                            self.face([x[0] for x in q], seam[0], seam[1], [x[1] for x in q])
                if m is None: continue
                gu, gv = gap[0] / 2 * (1 if us[i + 1] > us[i] else -1), gap[1] / 2 * (1 if vs[j + 1] > vs[j] else -1)
                U, V = steps(us[i] + gu, us[i + 1] - gu, sub_[0]), steps(vs[j] + gv, vs[j + 1] - gv, sub_[1])
                for a in range(sub_[0]):
                    for b in range(sub_[1]):
                        q = [f(U[a], V[b], lift), f(U[a + 1], V[b], lift), f(U[a + 1], V[b + 1], lift), f(U[a], V[b + 1], lift)]
                        self.face([x[0] for x in q], c, m, [x[1] for x in q])
                if sides and lift > 0:
                    rim = [(u, V[0]) for u in U] + [(U[-1], v) for v in V[1:]] + [(u, V[-1]) for u in U[-2::-1]] + [(U[0], v) for v in V[-2:0:-1]]
                    mid = f((U[0] + U[-1]) / 2, (V[0] + V[-1]) / 2, lift)[0]
                    for a, b in zip(rim, rim[1:] + rim[:1]):
                        A, B, C, D = f(*a, 0)[0], f(*b, 0)[0], f(*b, lift)[0], f(*a, lift)[0]
                        nn = norm(newell([A, B, C, D]))
                        if dot(nn, sub(mul(add(C, D), .5), mid)) < 0: nn = mul(nn, -1)
                        self.face([A, B, C, D], dim(c, .85), m, nn)

    # Fittings -------------------------------------------------------------------------------------------------------
    def rail(self, ps, h, col, mat, r=0.022, every=1.5, closed=False, n=None, toe=True):
        """A guard rail along points: posts, a top rail, a middle rail and a toe board."""
        n = 3 if self.trim else n or self.q(3, 4, 6); toe = toe and not self.trim
        up = lambda p, y: (p[0], p[1] + y, p[2])
        for y in ((h,) if self.far else (h, h * .52)): self.tube([up(p, y) for p in ps], r if y == h else r * .8, n, col, mat, closed=closed)
        for a, b in zip(ps, ps[1:] + (ps[:1] if closed else [])):
            k = max(1, round(length(sub(b, a)) / every))
            for i in range(k): p = lerp(a, b, i / k); self.cyl(p, up(p, h), r, n=n, col=col, mat=mat, caps=(False, False))
            if toe and not self.far:
                d = norm(sub(b, a)); s = norm(cross(d, (0, 1, 0)))
                self.bar(up(a, .06), up(b, .06), .012, .12, col, mat)
        if not closed: self.cyl(ps[-1], up(ps[-1], h), r, n=n, col=col, mat=mat, caps=(False, False))

    def ladder(self, a, b, out, col, mat, w=0.45, hoops=False, rung=0.3):
        """A ladder from `a` up to `b`, standing off the way `out`; with safety hoops above 2.4 m."""
        d = norm(sub(b, a)); s = norm(cross(d, out)); o = norm(out); L = length(sub(b, a))
        n = self.q(3, 4, 6)
        for k in (-1, 1): self.bar(add(a, mul(s, k * w / 2)), add(b, mul(s, k * w / 2)), .05, .02, col, mat, up=s)
        for i in range(1, int(L / rung)):
            p = add(a, mul(d, i * rung))
            if self.trim: self.bar(sub(p, mul(s, w / 2)), add(p, mul(s, w / 2)), .03, col=col, mat=mat, up=o, caps=False, sides=(2,)); continue
            self.cyl(sub(p, mul(s, w / 2)), add(p, mul(s, w / 2)), .012, n=max(3, n - 1), col=col, mat=mat, caps=(False, False))
        if hoops:
            t = 2.4; pts = [(math.cos(q), math.sin(q)) for q in steps(math.pi, 0, self.q(3, 5, 8))]; prev = None
            while t < L + .01:
                p = add(a, mul(d, t)); ring = [add(p, add(mul(s, .36 * x), mul(o, .72 * y))) for x, y in pts]
                self.tube(ring, .014, n if self.hi else 3, col, mat, caps=False)
                if prev:
                    for i in ((1, 2, 3, 4) if not self.hi else (1, 3, 4, 5, 7)): self.bar(prev[i], ring[i], .035, .006, col, mat, up=o, caps=False)
                prev = ring; t += self.q(3, 1.8, 1.2)

    def bolts(self, at, axis, R, k, r, h, col, mat, n=6):
        """A ring of bolt heads."""
        d = norm(axis); s, u = frame(d, (0, 0, 1) if abs(d[1]) > .9 else (0, 1, 0))
        for i in range(k):
            a = TAU * (i + .5) / k; p = add(at, add(mul(s, R * math.cos(a)), mul(u, R * math.sin(a))))
            self.cyl(p, add(p, mul(d, h)), r, n=n, col=col, mat=mat, caps=(False, True))

    def flange(self, at, axis, R, t, col, mat, bolts=0, n=None):
        d = norm(axis); n = n or self.q(6, 12, 20)
        self.cyl(sub(at, mul(d, t / 2)), add(at, mul(d, t / 2)), R, n=n, col=col, mat=mat, bevel=t * .2 if self.hi else 0)
        if bolts and self.hi: self.bolts(add(at, mul(d, t / 2)), d, R * .84, bolts, R * .07, t * .35, dim(col, .8), mat)

    def stairs(self, a, b, w, col, mat, rail=True):
        """An open steel flight from `a` (its foot) up to `b`: strings, treads and a rail each side."""
        rise = b[1] - a[1]; k = max(1, round(rise / .19)); flat = (b[0] - a[0], 0, b[2] - a[2])
        s = norm(cross(norm(flat), (0, 1, 0)))
        for e in (-1, 1): self.bar(add(a, mul(s, e * w / 2)), add(b, mul(s, e * w / 2)), .05, .22, col, mat)
        d = norm(flat); t = length(flat) / k
        for i in range(k):
            p = lerp(a, b, (i + .5) / k); q = (p[0], a[1] + rise * (i + 1) / k - .02, p[2])
            self.bar(sub(q, mul(s, w / 2)), add(q, mul(s, w / 2)), t * .95, .035, dim(col, .92), mat, caps=False)
        if rail:
            for e in (-1, 1): self.rail([add(a, mul(s, e * w / 2)), add(b, mul(s, e * w / 2))], 1.0, col, mat, toe=False)

    def halo(self, at, size, col, mat):
        """A glow that faces the rider: one quad, all its corners at the glow's middle."""
        p = self.pt(at); mats = self.parts[-1][2]; self.count += 2
        mats.setdefault(mat, []).append(([p] * 4, [col] * 4, None, [(0, 0, size / 100), (1, 0, size / 100), (1, 1, size / 100), (0, 1, size / 100)]))

    def pane(self, a, b, c, d, seed, col=(1, 1, 1)):
        """A window (corners: bottom left, bottom right, top right, top left, seen from outside), one of the world's 256 drawn
        windows chosen by `seed`; v runs down in the engine's window picture."""
        i, j = int(rnd(seed, 3) * 16) % 16, int(rnd(seed, 11) * 16) % 16
        u0, u1, v0, v1 = (i + 3.5 / 32) / 16, (i + 28.5 / 32) / 16, (j + 4.5 / 32) / 16, (j + 28.5 / 32) / 16
        self.face([a, b, c, d], col, "windows", None, [(u0, v1), (u1, v1), (u1, v0), (u0, v0)])

    # The file ---------------------------------------------------------------------------------------------------------
    def write(self, path, head):
        out = ["# " + h for h in head.format(n=self.count).split("\n")]
        V, T, N = {}, {}, {}
        f3 = lambda x: ("%.3f" % x).rstrip("0").rstrip(".").replace("-0", "-0") or "0"
        def key(tab, tag, s):
            if s not in tab: tab[s] = len(tab) + 1; out.append(tag + " " + s)
            return tab[s]
        def z(s): return "0" if s in ("-0", "") else s
        for name, piv, mats in self.parts:
            if not mats: continue
            if name:
                out.append("o " + name)
                if any(piv): out.append("# pivot %g %g %g" % piv)
            for mat in sorted(mats):
                faces = []
                out.append("usemtl " + mat)
                for ps, cs, ns, uv in mats[mat]:
                    w = []
                    for i, p in enumerate(ps):
                        v = key(V, "v", " ".join(z(f3(x)) for x in p) + " " + " ".join(z(("%.2f" % clamp(x)).rstrip("0").rstrip(".")) for x in cs[i]))
                        t = str(key(T, "vt", " ".join(z(("%.3f" % x).rstrip("0").rstrip(".")) for x in uv[i]))) if uv else ""
                        n = str(key(N, "vn", " ".join(z(("%.2f" % x).rstrip("0").rstrip(".")) for x in ns[i]))) if ns else ""
                        w.append("%d/%s/%s" % (v, t, n) if n else ("%d/%s" % (v, t) if t else str(v)))
                    if ns and len({x.split("/")[0] for x in w}) < len(w):      # corners that met once rounded
                        keep = [x for i, x in enumerate(w) if x.split("/")[0] != w[i - 1].split("/")[0]]
                        if len({x.split("/")[0] for x in keep}) < 3: continue
                        w = keep
                    out.append("f " + " ".join(w))
        tmp = path + ".tmp"
        with open(tmp, "w") as fh: fh.write("\n".join(out) + "\n")
        os.replace(tmp, path)
        return self.count


def ears(poly):
    """An outline (anticlockwise, any shape without holes) cut into triangles of its corners."""
    idx = list(range(len(poly))); out = []
    def turn(a, b, c): return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    guard = 0
    while len(idx) > 3 and guard < 5000:
        guard += 1
        for k in range(len(idx)):
            i, j, l = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            a, b, c = poly[i], poly[j], poly[l]
            if turn(a, b, c) <= 1e-10: continue
            if any(turn(a, b, poly[m]) >= -1e-12 and turn(b, c, poly[m]) >= -1e-12 and turn(c, a, poly[m]) >= -1e-12 for m in idx if m not in (i, j, l)): continue
            out.append((i, j, l)); idx.pop(k); break
        else: break
    if len(idx) >= 3: out.append(tuple(idx[:3]))
    return out


# Surfaces for `patch` ---------------------------------------------------------------------------------------------------
def on_cylinder(at, axis, R):
    """u: turns round `axis` (0 at its side, a quarter at its up), v: metres along it."""
    d = norm(axis); s, up = frame(d, (0, 0, 1) if abs(d[1]) > .9 else (0, 1, 0))
    def f(u, v, h):
        e = add(mul(s, math.cos(TAU * u)), mul(up, math.sin(TAU * u)))
        return add(add(at, mul(d, v)), mul(e, R + h)), e
    return f


def on_dome(at, R, H):
    """An ellipsoid's upper half: u turns round (0 to the east), v from 0 at its foot to 1 at its top."""
    def f(u, v, h):
        a, b = TAU * u, math.pi / 2 * v
        n = norm((math.cos(b) * math.cos(a) / R, math.sin(b) / H, math.cos(b) * math.sin(a) / R))
        return add(add(at, (R * math.cos(b) * math.cos(a), H * math.sin(b), R * math.cos(b) * math.sin(a))), mul(n, h)), n
    return f


def on_lathe(at, prof):
    """A profile of (radius, height) about the upright: u turns round, v runs 0-1 up each segment, whole numbers at its points."""
    segs = []
    for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
        l = math.hypot(r1 - r0, y1 - y0) or 1e-9; segs.append(((y1 - y0) / l, (r0 - r1) / l))
    def nv(v):
        i = min(int(v), len(segs) - 1); t = v - i
        a = segs[i]
        if t < .5 and i > 0: b = segs[i - 1]; w = .5 - t
        elif t > .5 and i < len(segs) - 1: b = segs[i + 1]; w = t - .5
        else: return a
        if a[0] * b[0] + a[1] * b[1] < .8: return a
        return (a[0] * (1 - w) + b[0] * w, a[1] * (1 - w) + b[1] * w)
    def f(u, v, h):
        i = min(int(v), len(segs) - 1); t = v - i
        r, y = prof[i][0] + (prof[i + 1][0] - prof[i][0]) * t, prof[i][1] + (prof[i + 1][1] - prof[i][1]) * t
        e = (math.cos(TAU * u), 0, math.sin(TAU * u)); o, w = nv(v)
        n = norm((e[0] * o, w, e[2] * o))
        return add(add(at, (e[0] * r, y, e[2] * r)), mul(n, h)), n
    return f


def on_plane(o, U, V):
    """A flat face from `o`, u and v in metres along U and V (U x V looks out)."""
    U, V = norm(U), norm(V); n = norm(cross(U, V))
    return lambda u, v, h: (add(add(o, add(mul(U, u), mul(V, v))), mul(n, h)), n)


# Weather ----------------------------------------------------------------------------------------------------------------
DUST, DEEP = (0.74, 0.47, 0.31), (0.60, 0.35, 0.22)
def mars(foot=0.4, tops=0.42, rise=1.3, base=0.55):
    """Mars's fine orange dust: lying on what faces up, thick at the foot of things (`foot`: the height they stand at)."""
    def w(p, n, c, mat):
        k = noise(p, 1.7)
        t = clamp((n[1] - .18) / .82) ** 1.6 * tops * (.65 + .7 * k)
        f = clamp(1 - (p[1] - foot) / rise) ** 1.6 * base * (.6 + .6 * noise(p, .9)) if p[1] > foot - .02 else base
        c = lerp(c, DUST, clamp(t)); c = lerp(c, DEEP, clamp(f))
        s = (.97 + .06 * noise(p, 2.6)) * (1 if n[1] > -.25 else 1 + .32 * n[1])
        return dim(c, s)
    return w


def town(foot=0.0, grime=(0.25, 0.24, 0.22), base=0.30, rise=2.0):
    """A town's: darker at the foot and under what overhangs."""
    def w(p, n, c, mat):
        f = clamp(1 - (p[1] - foot) / rise) ** 2 * base * (.6 + .7 * noise(p, 1.3))
        c = lerp(c, grime, clamp(f))
        s = (.965 + .07 * noise(p, 3.1)) * (1 if n[1] > -.25 else 1 + .35 * n[1])
        return dim(c, s)
    return w
