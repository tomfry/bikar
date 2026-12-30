"""The geometry kit for the london-1 landmarks (Tools/models/gen/london-1.py): plain Python, no Blender.

A builder `B(name, lod)` collects faces by material in the model's metres (+x east, +y up, +z south, front to -z) with
sRGB vertex colours and a normal at every corner (flat faces flat, curved ones smooth). `lod` is 0 for the far version,
1 for the full one, 2 for `.hi`; every shape below spends its triangles by it. Walls are built facing -z (walking +x, the
outside is on the left) and turned into place with `with b.at(x, y, z, yaw)`: yaw is degrees clockwise from above.
"""
import contextlib, gzip, math, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
MODELS = os.path.join(REPO, "Content", "Maps", "london", "models")
PI = math.pi
sys.path.insert(0, HERE)
import trees_kit as tk                            # leaf cards and crowns
WORN = {"portland", "moulded", "brickwork", "concrete", "granite", "render", "rubble", "thatch", "limewash", "paving", "plain"}


def rgb(c):
    if isinstance(c, str): c = int(c.lstrip("#"), 16)
    if isinstance(c, int): return ((c >> 16 & 255) / 255, (c >> 8 & 255) / 255, (c & 255) / 255)
    return c
def dim(c, k): return tuple(min(1.0, max(0.0, x * k)) for x in rgb(c))
def mix(a, b, t): return tuple(x + (y - x) * t for x, y in zip(rgb(a), rgb(b)))
def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def unit(a):
    n = math.sqrt(dot(a, a)); return (a[0] / n, a[1] / n, a[2] / n) if n > 1e-12 else (0.0, 0.0, 0.0)
def lerp(a, b, t): return tuple(x + (y - x) * t for x, y in zip(a, b))
def cen(ps): return tuple(sum(p[k] for p in ps) / len(ps) for k in range(len(ps[0])))
def newell(p):
    n = [0.0, 0.0, 0.0]
    for i, a in enumerate(p):
        b = p[(i + 1) % len(p)]
        n[0] += (a[1] - b[1]) * (a[2] + b[2]); n[1] += (a[2] - b[2]) * (a[0] + b[0]); n[2] += (a[0] - b[0]) * (a[1] + b[1])
    return tuple(n)
def area2(p): return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1]))
def offset(path, d, closed=True):
    """A plan (x, z), clockwise from above, moved out by d with mitred corners; an open path too."""
    out, n = [], len(path)
    for i, p in enumerate(path):
        es = []
        for a, b in ((path[i - 1], p), (p, path[(i + 1) % n])):
            es.append(None if math.dist(a, b) < 1e-9 else ((b[1] - a[1]) / math.dist(a, b), -(b[0] - a[0]) / math.dist(a, b)))
        if not closed and i == 0: es[0] = es[1]
        if not closed and i == n - 1: es[1] = es[0]
        a, b = es[0] or es[1], es[1] or es[0]
        k = max(0.25, 1 + a[0] * b[0] + a[1] * b[1])
        out.append((p[0] + (a[0] + b[0]) * d / k, p[1] + (a[1] + b[1]) * d / k))
    return out
def rect(x0, x1, z0, z1): return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
def circle(cx, cz, r, n, a0=0.0): return [(cx + r * math.cos(a0 + 2 * PI * k / n), cz + r * math.sin(a0 + 2 * PI * k / n)) for k in range(n)]
def hashf(*v):
    x = math.sin(sum(a * k for a, k in zip(v, (12.9898, 78.233, 37.719, 9.17)))) * 43758.5453
    return x - math.floor(x)
def vnoise(x, y, z):
    i = [math.floor(v) for v in (x, y, z)]; f = [v - k for v, k in zip((x, y, z), i)]; f = [t * t * (3 - 2 * t) for t in f]; r = 0
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                r += hashf(i[0] + a, i[1] + b, i[2] + c) * (f[0] if a else 1 - f[0]) * (f[1] if b else 1 - f[1]) * (f[2] if c else 1 - f[2])
    return r


class O:
    """An opening in a wall: its middle x, its foot y, width, whole height; `arch` None, 'round', 'seg' or 'gothic';
    `d` how deep the glass sits; `fill` 'glass', 'void' (nothing: you see through), or a colour (a door, a niche)."""
    def __init__(s, x, y, w, h, arch=None, d=0.3, fill="glass", trim=0.0, proud=0.08, sill=False, hood=None, key=False, frame=True,
                 bars=(0, 0), cells=(1, 1), tint=0xDDE3E6, tcol=None, fmat="plain", soff=None):
        s.__dict__.update({k: v for k, v in locals().items() if k != "s"})
    @property
    def rise(s): return {None: 0, "round": s.w / 2, "seg": s.w * 0.16, "gothic": s.w * 0.9}[s.arch]
    @property
    def spring(s): return s.y + s.h - s.rise


class Crown(tk.Crown):
    """London's crowns, lit in their own way rather than by trees_kit's light."""
    def light(self, clump, rng):
        k = 1 + rng.uniform(-self.vary, self.vary) * 1.6; hue = clump.hue * self.vary * 0.6 + rng.uniform(-self.vary, self.vary) * 0.5
        def f(p):
            up = tk.clamp((p[1] - clump.c[1]) / (clump.r * clump.k) * 0.5 + 0.5); hi = tk.clamp((p[1] - self.lo) / (self.hi - self.lo))
            t = 0.52 * self.depth(p) ** 1.5 + 0.18 * up + 0.30 * hi; c = tk.mix(self.shadow, self.base, t * 2) if t < 0.5 else tk.mix(self.base, self.sun, t * 2 - 1)
            return tk.shade((c[0] * (1 + hue), c[1], c[2] * (1 - hue)), k)
        return f


class Cards:
    """What trees_kit draws into: a builder's current part."""
    def __init__(o, s): o.s, o.v = s, []
    def vertex(o, p, col, n, w=0.0, uv=(0.0, 0.0)): o.v.append((o.s.tf(p), tuple(col), (uv[0], uv[1], tk.clamp(w)), unit(o.s.tn(tk.norm(n))))); return len(o.v)
    def tri(o, mat, *ids):
        c = [o.v[i - 1] for i in ids]; n = newell([q[0] for q in c])
        if dot(n, n) > 1e-12: o.s.cur["groups"].setdefault("leaves" if mat == "leaves" else "sway", []).append(c)


class B:
    def __init__(s, name, lod=1, seed=7):
        s.name, s.lod, s.rng = name, lod, random.Random(seed)
        s.parts = [dict(name=None, pivot=(0, 0, 0), groups={})]; s.cur = s.parts[0]
        s.stack = [((1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0))]
        s.thrift = False                          # cheaper openings, for a front with hundreds
        s.detail = False                          # a full version so rich it's written as the .hi; the full one leaves more out
        s.soot, s.reveal = (), 0.8                # heights of the ledges whose undersides are sooty; how dark a reveal is
        s.foot, s.worn, s.dirt, s.fine = 0.0, set(WORN), 1.0, None     # `fine`: the sides of a figure's limbs, for a model with a crowd of them
    # ---- frames and parts
    @contextlib.contextmanager
    def at(s, x=0.0, y=0.0, z=0.0, yaw=0.0, sc=1.0, pitch=0.0, roll=0.0):
        if not isinstance(sc, tuple): sc = (sc, sc, sc)
        a, p, r = (math.radians(v) for v in (yaw, pitch, roll))
        def rot(v):
            v = (v[0] * math.cos(r) - v[1] * math.sin(r), v[0] * math.sin(r) + v[1] * math.cos(r), v[2])
            v = (v[0], v[1] * math.cos(p) - v[2] * math.sin(p), v[1] * math.sin(p) + v[2] * math.cos(p))
            return (v[0] * math.cos(a) - v[2] * math.sin(a), v[1], v[0] * math.sin(a) + v[2] * math.cos(a))
        X, Y, Z = rot((sc[0], 0, 0)), rot((0, sc[1], 0)), rot((0, 0, sc[2])); P = s.stack[-1]
        L = lambda v: add(add(mul(P[0], v[0]), mul(P[1], v[1])), mul(P[2], v[2]))
        s.stack.append((L(X), L(Y), L(Z), add(L((x, y, z)), P[3])))
        yield s
        s.stack.pop()
    def tf(s, p): M = s.stack[-1]; return add(add(add(mul(M[0], p[0]), mul(M[1], p[1])), mul(M[2], p[2])), M[3])
    def tn(s, n):
        X, Y, Z, _ = s.stack[-1]
        return unit(add(add(mul(cross(Y, Z), n[0]), mul(cross(Z, X), n[1])), mul(cross(X, Y), n[2])))
    def part(s, name, pivot=(0, 0, 0)):
        s.cur = dict(name=name, pivot=pivot, groups={}); s.parts.append(s.cur)
    def body(s): s.cur = s.parts[0]
    # ---- faces
    def tone(s, c, p, n, mat):
        c = rgb(c)
        if mat not in s.worn: return c
        k, y = 1.0, p[1] - s.foot
        if abs(n[1]) < 0.5:
            t = min(1, max(0, y / 2.4)); k *= 1 - 0.2 * (1 - t * t * (3 - 2 * t)) * s.dirt
            k *= 0.955 + 0.09 * vnoise(p[0] / 7, p[1] / 11, p[2] / 7)
        elif n[1] < -0.35: k *= 0.7
        else: k *= 0.95
        return dim(c, round(k / 0.03) * 0.03)       # (in steps, so neighbours share their vertices in the file)
    def f(s, pts, col, mat="plain", look=None, uv=None, nrm=None):
        """A flat polygon, `look` a direction (in the current frame) it faces; `nrm` smooth normals a corner."""
        n = newell(pts)
        if dot(n, n) < 1e-14: return
        if look is not None and dot(n, look) < 0:
            pts = pts[::-1]; n = mul(n, -1); uv = uv[::-1] if uv else None; nrm = nrm[::-1] if nrm else None
            if isinstance(col, list): col = col[::-1]
        P = [s.tf(p) for p in pts]; N = s.tn(n) if nrm is None else None
        M = s.stack[-1]
        if dot(cross(M[0], M[1]), M[2]) < 0: P = P[::-1]; uv = uv[::-1] if uv else None; nrm = nrm[::-1] if nrm else None; col = col[::-1] if isinstance(col, list) else col
        NN = [N] * len(P) if nrm is None else [s.tn(q) for q in nrm]
        if N is not None and dot(cross(M[0], M[1]), M[2]) < 0: NN = [unit(newell(P))] * len(P)
        C = col if isinstance(col, list) else [col] * len(P)
        cor = [(P[i], s.tone(C[i], P[i], NN[i], mat), uv[i] if uv else None, NN[i]) for i in range(len(P))]
        clean = [c for i, c in enumerate(cor) if math.dist(c[0], cor[i - 1][0]) > 2e-3]
        if len(clean) < 3: return
        g = s.cur["groups"].setdefault(mat, [])
        for t in s._split(clean, unit(newell([c[0] for c in clean]))): g.append(t)
    @staticmethod
    def _split(c, n):
        if len(c) == 3: return [c]
        m = len(c); conv = all(dot(cross(sub(c[(i + 1) % m][0], c[i][0]), sub(c[(i + 2) % m][0], c[(i + 1) % m][0])), n) > -1e-7 for i in range(m))
        if conv and m == 4: return [c]
        ax = max(range(3), key=lambda k: abs(n[k])); u, v = [(1, 2), (2, 0), (0, 1)][ax]; sg = 1 if n[ax] > 0 else -1
        P = [(q[0][u], q[0][v]) for q in c]; cr = lambda a, b, d: ((b[0] - a[0]) * (d[1] - a[1]) - (b[1] - a[1]) * (d[0] - a[0])) * sg
        idx, out = list(range(m)), []
        while len(idx) > 3:
            best = None
            for k in range(len(idx)):
                i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]; a, b, d = P[i0], P[i1], P[i2]; A = cr(a, b, d)
                if A <= 1e-9: continue
                if any(cr(a, b, P[j]) >= -1e-9 and cr(b, d, P[j]) >= -1e-9 and cr(d, a, P[j]) >= -1e-9 for j in idx if j not in (i0, i1, i2)): continue
                q = A / (max(math.dist(a, b), math.dist(b, d), math.dist(a, d)) ** 2)
                if best is None or q > best[0]: best = (q, k, i0, i1, i2)
            if best is None: break
            out.append([c[best[2]], c[best[3]], c[best[4]]]); idx.pop(best[1])
        if len(idx) == 3 and cr(P[idx[0]], P[idx[1]], P[idx[2]]) > 1e-9: out.append([c[i] for i in idx])
        return out
    def q(s, a, b, c, d, col, mat="plain", look=None, **k): s.f([a, b, c, d], col, mat, look, **k)
    # ---- solids
    def box(s, x0, x1, y0, y1, z0, z1, col, mat="plain", skip="b", top=None, tmat=None):
        x0, x1, z0, z1 = min(x0, x1), max(x0, x1), min(z0, z1), max(z0, z1)
        if "n" not in skip: s.f([(x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)], col, mat, (0, 0, -1))
        if "s" not in skip: s.f([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], col, mat, (0, 0, 1))
        if "w" not in skip: s.f([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], col, mat, (-1, 0, 0))
        if "e" not in skip: s.f([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], col, mat, (1, 0, 0))
        if "t" not in skip: s.f([(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)], col if top is None else top, tmat or mat, (0, 1, 0))
        if "b" not in skip: s.f([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], col, mat, (0, -1, 0))
    def cbox(s, x, z, w, d, y0, y1, col, mat="plain", **k): s.box(x - w / 2, x + w / 2, y0, y1, z - d / 2, z + d / 2, col, mat, **k)
    def prism(s, poly, y0, y1, col, mat="plain", top=None, tmat=None, cap=True, bot=False, skip=()):
        if area2(poly) < 0: poly = poly[::-1]
        n = len(poly)
        for i in range(n):
            a, b = poly[i], poly[(i + 1) % n]
            if i in skip or math.dist(a, b) < 1e-6: continue
            s.f([(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])], col, mat, (b[1] - a[1], 0, a[0] - b[0]))
        if cap: s.f([(x, y1, z) for x, z in poly], col if top is None else top, tmat or mat, (0, 1, 0))
        if bot: s.f([(x, y0, z) for x, z in poly], col, mat, (0, -1, 0))
    def run(s, path, prof, col, mat="moulded", closed=False, caps=True):
        """A moulding: `prof` (out, y) from its foot up, carried along `path` (x, z) with mitred corners."""
        L = [offset(path, o, closed) for o, _ in prof]; n = len(path)
        for i in range(n if closed else n - 1):
            j = (i + 1) % n; d = (path[j][0] - path[i][0], path[j][1] - path[i][1]); l = math.hypot(*d)
            if l < 1e-6: continue
            for k in range(len(prof) - 1):
                (o0, y0), (o1, y1) = prof[k], prof[k + 1]; a, b, c, e = L[k][i], L[k][j], L[k + 1][j], L[k + 1][i]
                look = (d[1] / l * (y1 - y0), o0 - o1, -d[0] / l * (y1 - y0))
                s.f([(a[0], y0, a[1]), (b[0], y0, b[1]), (c[0], y1, c[1]), (e[0], y1, e[1])], col, mat, look)
        if caps and not closed:
            for i, sg in ((0, -1), (n - 1, 1)):
                j = i + 1 if i == 0 else i - 1; d = (path[i][0] - path[j][0], path[i][1] - path[j][1])
                s.f([(L[k][i][0], prof[k][1], L[k][i][1]) for k in range(len(prof))], col, mat, (d[0], 0, d[1]))
    def lathe(s, prof, col, mat="moulded", x=0.0, z=0.0, sides=None, a0=0.0, a1=2 * PI, crease=38, flat=False, cols=None):
        """`prof` (radius, y) from the foot up, turned about the upright at (x, z); edges sharper than `crease` stay hard."""
        if s.lod == 0 and not cols: prof = s.simple(prof)
        n = sides or (7, 14, 20)[s.lod]; full = a1 - a0 > 2 * PI - 1e-6
        if not full: n = max(2, round(n * (a1 - a0) / (2 * PI)))
        A = [a0 + (a1 - a0) * k / n for k in range(n + 1)]; seg = []
        for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
            l = math.hypot(r1 - r0, y1 - y0); seg.append(((y1 - y0) / l, (r0 - r1) / l) if l > 1e-9 else None)
        def vn(i, k):
            m = seg[i]; o = seg[i - 1 if k == i else i + 1] if 0 <= (i - 1 if k == i else i + 1) < len(seg) else None
            if o and m[0] * o[0] + m[1] * o[1] > math.cos(math.radians(crease)): m = (m[0] + o[0], m[1] + o[1])
            return m
        for i, m in enumerate(seg):
            if m is None: continue
            (r0, y0), (r1, y1) = prof[i], prof[i + 1]; na, nb = vn(i, i), vn(i, i + 1); c = cols[i] if cols else col
            for k in range(n):
                p, q = A[k], A[k + 1]; cp, sp, cq, sq = math.cos(p), math.sin(p), math.cos(q), math.sin(q); mid = (p + q) / 2
                pts = [(x + r0 * cp, y0, z + r0 * sp), (x + r0 * cq, y0, z + r0 * sq), (x + r1 * cq, y1, z + r1 * sq), (x + r1 * cp, y1, z + r1 * sp)]
                nr = [(na[0] * cp, na[1], na[0] * sp), (na[0] * cq, na[1], na[0] * sq), (nb[0] * cq, nb[1], nb[0] * sq), (nb[0] * cp, nb[1], nb[0] * sp)]
                if r0 < 1e-6: pts, nr = pts[1:], nr[1:]
                elif r1 < 1e-6: pts, nr = pts[:3], nr[:3]
                s.f(pts, c, mat, (m[0] * math.cos(mid), m[1], m[0] * math.sin(mid)), nrm=None if flat else nr)
    @staticmethod
    def simple(p, k=0.09):
        """A profile without the points that hardly change its outline (Douglas-Peucker)."""
        tol = k * max(q[0] for q in p); keep = {0, len(p) - 1}
        def go(a, c):
            if c - a < 2: return
            (x0, y0), (x1, y1) = p[a], p[c]; l = math.hypot(x1 - x0, y1 - y0) or 1; d = [abs((x1 - x0) * (y0 - q[1]) - (x0 - q[0]) * (y1 - y0)) / l for q in p[a + 1:c]]; m = max(d)
            if m > tol: i = a + 1 + d.index(m); keep.add(i); go(a, i); go(i, c)
        go(0, len(p) - 1); return [p[i] for i in sorted(keep)]
    def tube(s, pts, rs, col, mat="plain", sides=None, caps=True, up=(0, 1, 0), flat=False):
        """A round limb through `pts`; `rs` a radius (or (across, up) pair) at each."""
        n = sides or (4, 7, 12)[s.lod]
        if not isinstance(rs, (list,)): rs = [rs] * len(pts)
        R, NR = [], []
        for i, p in enumerate(pts):
            d = unit(sub(pts[min(i + 1, len(pts) - 1)], pts[max(i - 1, 0)])); u = up if abs(dot(d, up)) < 0.95 else (0, 0, 1)
            a = unit(cross(d, u)); b = cross(a, d); rx, ry = rs[i] if isinstance(rs[i], tuple) else (rs[i], rs[i])
            R.append([add(p, add(mul(a, rx * math.cos(2 * PI * k / n)), mul(b, ry * math.sin(2 * PI * k / n)))) for k in range(n)])
            NR.append([unit(add(mul(a, math.cos(2 * PI * k / n) / max(rx, 1e-3)), mul(b, math.sin(2 * PI * k / n) / max(ry, 1e-3)))) for k in range(n)])
        for i in range(len(pts) - 1):
            for k in range(n):
                j = (k + 1) % n; look = add(NR[i][k], NR[i][j])
                s.f([R[i][k], R[i][j], R[i + 1][j], R[i + 1][k]], col, mat, look, nrm=None if flat else [NR[i][k], NR[i][j], NR[i + 1][j], NR[i + 1][k]])
        if caps:
            s.f(R[0], col, mat, sub(pts[0], pts[1])); s.f(R[-1], col, mat, sub(pts[-1], pts[-2]))
    def lathe_z(s, r, z, w, t, col, mat="plain", n=12):
        """A flat ring about the frame's z axis: `w` along z, standing `t` out from r."""
        for k in range(n):
            a, c = 2 * PI * k / n, 2 * PI * (k + 1) / n; m = (a + c) / 2; P = lambda q, u, v: (q * math.cos(u), q * math.sin(u), v); o = (math.cos(m), math.sin(m), 0)
            s.f([P(r + t, a, z - w / 2), P(r + t, c, z - w / 2), P(r + t, c, z + w / 2), P(r + t, a, z + w / 2)], col, mat, o)
            for sg in (-1, 1): s.f([P(r, a, z + sg * w / 2), P(r, c, z + sg * w / 2), P(r + t, c, z + sg * w / 2), P(r + t, a, z + sg * w / 2)], col, mat, (0, 0, sg))
    def beam(s, a, b, w, h, col, mat="plain", up=(0, 1, 0), caps=True, skip=()):
        d = unit(sub(b, a)); up = up if abs(dot(d, up)) < 0.98 else (0, 0, 1); x = unit(cross(d, up)); y = cross(x, d)
        r = [[add(p, add(mul(x, i * w / 2), mul(y, j * h / 2))) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for p in (a, b)]
        for k, lk in enumerate((mul(y, -1), x, y, mul(x, -1))):
            if k not in skip: s.f([r[0][k], r[0][(k + 1) % 4], r[1][(k + 1) % 4], r[1][k]], col, mat, lk)
        if caps: s.f(r[0], col, mat, mul(d, -1)); s.f(r[1], col, mat, d)
    def ball(s, c, r, col, mat="plain", sides=None, rings=None, a0=-PI / 2, a1=PI / 2):
        n = sides or (5, 8, 14)[s.lod]; m = rings or (3, 5, 9)[s.lod]; r = r if isinstance(r, tuple) else (r, r, r)
        P = lambda i, k: (math.cos(a0 + (a1 - a0) * i / m) * math.cos(2 * PI * k / n), math.sin(a0 + (a1 - a0) * i / m), math.cos(a0 + (a1 - a0) * i / m) * math.sin(2 * PI * k / n))
        for i in range(m):
            for k in range(n):
                u = [P(i, k), P(i, k + 1), P(i + 1, k + 1), P(i + 1, k)]
                if i == 0 and a0 < -1.57: u = u[1:]
                elif i == m - 1 and a1 > 1.57: u = u[:3]
                s.f([(c[0] + v[0] * r[0], c[1] + v[1] * r[1], c[2] + v[2] * r[2]) for v in u], col, mat, cen(u), nrm=[(v[0] / r[0], v[1] / r[1], v[2] / r[2]) for v in u])
    # ---- windows and walls
    def glass(s, pts, x0, x1, y0, y1, z, tint, cells=(1, 1), clear=False):
        """A pane polygon (x, y) at depth z: one of the world's 256 windows (a sash and its bars; `clear` a pane without)."""
        i, j = s.rng.randrange(16), s.rng.randrange(16)
        if cells != (1, 1) and s.lod:
            nx, ny = cells
            for a in range(nx):
                for b in range(ny):
                    u0, u1, v0, v1 = x0 + (x1 - x0) * a / nx, x0 + (x1 - x0) * (a + 1) / nx, y0 + (y1 - y0) * b / ny, y0 + (y1 - y0) * (b + 1) / ny
                    s.glass([(u0, v0), (u1, v0), (u1, v1), (u0, v1)], u0, u1, v0, v1, z, tint, clear=clear)
            return
        ua, ub, va, vb = (i + (5.6 if clear or s.lod > 1 else 4.2) / 32) / 16, (i + (15.2 if clear else 26.4 if s.lod > 1 else 27.8) / 32) / 16, (j + (17.6 if clear else 6.6 if s.lod > 1 else 5.0) / 32) / 16, (j + (26.4 if clear or s.lod > 1 else 27.8) / 32) / 16
        s.f([(x, y, z) for x, y in pts], tint, "windows", (0, 0, -1), uv=[(ua + (ub - ua) * (x - x0) / (x1 - x0), vb - (vb - va) * (y - y0) / (y1 - y0)) for x, y in pts])
    def pane(s, P, tint, clear=True, mat="windows"):
        """A pane of curtain wall, its corners from bottom left as seen from outside: three or four of them."""
        i, j = s.rng.randrange(16), s.rng.randrange(16); a, c, e, f = (5.6, 15.2, 17.6, 26.0) if clear else (2.6, 29.4, 3.4, 28.6)
        u0, u1, v0, v1 = (i + a / 32) / 16, (i + c / 32) / 16, (j + e / 32) / 16, (j + f / 32) / 16; U = [(u0, v1), (u1, v1), (u1, v0), (u0, v0)]
        if len(P) == 3: um, vm = u0 + (u1 - u0) * 0.6, v1 - (v1 - v0) * 0.2; U = [(um, vm), (um + 0.004, vm), (um, vm - 0.004)]      # one tone
        s.f(P, tint, mat, newell(P), uv=U)
    def curve(s, o, g=0.0):
        """The arch's line, left springing to right, `g` metres outside it."""
        n = (4, 14 if o.w > 8 else 8 if o.w > 3 else 6, 20 if o.w > 8 else 12 if o.w > 3 else 10)[s.lod]; x0, x1, y = o.x - o.w / 2, o.x + o.w / 2, o.spring
        if o.arch == "round": return [(o.x - (o.w / 2 + g) * math.cos(PI * k / n), y + (o.w / 2 + g) * math.sin(PI * k / n)) for k in range(n + 1)]
        if o.arch == "seg":
            h = o.rise; r = (o.w * o.w / 4 + h * h) / (2 * h); t = math.asin(o.w / 2 / r); n = 2 if s.thrift else max(3, n // 2 if o.w < 8 else n)
            return [(o.x + (r + g) * math.sin(-t + 2 * t * k / n), y + h - r + (r + g) * math.cos(-t + 2 * t * k / n)) for k in range(n + 1)]
        if o.arch == "gothic":
            n = max(2, n // 2); h = o.rise; r = (o.w * o.w / 4 + h * h) / o.w; t = math.asin(min(1, h / r)); L = []
            for k in range(n + 1): a = t * k / n; L.append((x0 + r - (r + g) * math.cos(a), y + (r + g) * math.sin(a)))
            T = (o.x, y + math.sqrt(max(0, (r + g) ** 2 - (r - o.w / 2) ** 2))); L[-1] = T
            return L + [(2 * o.x - x, v) for x, v in L[-2::-1]]
        return [(x0 - g, y + g), (x1 + g, y + g)]
    def wall(s, x0, x1, y0, y1, ops, col, mat="portland", z=0.0, breaks=(), tcol=None):
        """A wall facing -z with its openings cut out, their reveals, glass, frames and dressings."""
        ops = [o for o in ops if o]; tc = tcol or dim(col, 1.03)
        ys = sorted({y0, y1, *[v for o in ops for v in (o.y, o.y + o.h) if y0 < v < y1], *[b for b in breaks if y0 < b < y1], *([y0 + 2.4] if s.lod and y0 - s.foot < 1 and y1 > y0 + 4 else []), *[v for l in s.soot for v in (l - 1.5, l) if s.lod and y0 < v < y1]})
        for a, b in zip(ys, ys[1:]):
            if b - a < 1e-6: continue
            l = min([v for v in s.soot if v >= b - 1e-6] or [1e9]); d = lambda y: dim(col, 1 - 0.3 * max(0, 1 - (l - y) / 1.5)); shade = [d(a), d(a), d(b), d(b)] if s.lod and l - b < 1.5 else col
            x = x0
            for o in sorted((o for o in ops if o.y < b - 1e-6 and o.y + o.h > a + 1e-6), key=lambda o: o.x) + [None]:
                e = o.x - o.w / 2 if o else x1
                if e - x > 1e-4: s.f([(x, a, z), (e, a, z), (e, b, z), (x, b, z)], shade, mat, (0, 0, -1))
                if o: x = o.x + o.w / 2
        for o in ops: s.opening(o, col, mat, z, tc)
    def opening(s, o, col, mat, z, tc):
        xl, xr, top = o.x - o.w / 2, o.x + o.w / 2, o.y + o.h; C = s.curve(o); tc = o.tcol or tc; d = o.d
        if o.arch:
            for a, b in zip(C, C[1:]): s.f([(a[0], a[1], z), (b[0], b[1], z), (b[0], top, z), (a[0], top, z)], col, mat, (0, 0, -1))
        out = [(xl, o.y)] + C + [(xr, o.y)]; out = [p for i, p in enumerate(out) if i == 0 or math.dist(p, out[i - 1]) > 1e-6]
        if s.lod == 0 and d < 1.0 and o.fill != "void": zi = z
        else:
            zi = z + d; rc = dim(col, s.reveal)
            for a, b in zip(out, out[1:]): s.f([(a[0], a[1], z), (b[0], b[1], z), (b[0], b[1], zi), (a[0], a[1], zi)], rc if a[1] != b[1] or not o.soff else o.soff, mat, (o.x - (a[0] + b[0]) / 2, (o.y + min(o.h * 0.4, o.w)) - (a[1] + b[1]) / 2 if abs(a[0] - b[0]) > 1e-6 else 0, 0))
            if o.y > 0.3 and o.fill != "void": s.f([(xl, o.y, z), (xr, o.y, z), (xr, o.y, zi), (xl, o.y, zi)], rc, mat, (0, 1, 0))
        if o.fill == "glass":
            s.glass(out, xl, xr, o.y, top, zi, o.tint, o.cells if o.arch is None else (1, 1), clear=o.bars != (0, 0))
        elif o.fill != "void": s.f([(x, y, zi) for x, y in out], o.fill, o.fmat, (0, 0, -1))
        if s.lod == 0: return
        zf = zi - 0.05
        if o.frame and o.fill == "glass" and (s.lod > 1 or o.bars != (0, 0) or o.w > 2.6) and not (s.thrift and o.bars == (0, 0)):
            w = min(0.09, o.w * 0.06); I = s.inset(out, w); fc = o.frame if o.frame is not True else 0xD9D6CC
            for (a, b), (c, e) in () if s.thrift else zip(zip(out, out[1:] + out[:1]), zip(I, I[1:] + I[:1])):
                s.f([(a[0], a[1], zf), (b[0], b[1], zf), (e[0], e[1], zf), (c[0], c[1], zf)], fc, "plain", (0, 0, -1))
            nx, ny = o.bars
            for k in range(1, nx + 1):
                x = xl + o.w * k / (nx + 1); t = max([a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0]) for a, b in zip(C, C[1:]) if a[0] <= x <= b[0] and b[0] > a[0]] or [top])
                s.bar2(x - 0.025, x + 0.025, o.y, t, zf, fc)
            for k in range(1, ny + 1):
                y = o.y + (o.spring - o.y) * k / (ny + (0 if o.arch else 1)); s.bar2(xl, xr, y - 0.03, y + 0.03, zf - 0.01, fc)
        if o.trim:
            g, p = o.trim, o.proud; G = [(xl - g, o.y)] + (s.curve(o, g) if o.arch else [(xl - g, top + g), (xr + g, top + g)]) + [(xr + g, o.y)]
            G = [q for i, q in enumerate(G) if i == 0 or math.dist(q, G[i - 1]) > 1e-6]; In = out
            if len(G) == len(In):
                for a, b, c, e in zip(In, In[1:], G, G[1:]):
                    s.f([(a[0], a[1], z - p), (b[0], b[1], z - p), (e[0], e[1], z - p), (c[0], c[1], z - p)], tc, "moulded", (0, 0, -1))
                    m = (c[0] + e[0] - a[0] - b[0], c[1] + e[1] - a[1] - b[1], 0)
                    s.f([(c[0], c[1], z - p), (e[0], e[1], z - p), (e[0], e[1], z), (c[0], c[1], z)], tc, "moulded", m)
                    s.f([(a[0], a[1], z - p), (b[0], b[1], z - p), (b[0], b[1], z), (a[0], a[1], z)], dim(tc, 0.85), "moulded", mul(m, -1))
        if o.sill: s.box(xl - o.trim - 0.1, xr + o.trim + 0.1, o.y - 0.18, o.y, z - 0.22, z, tc, "moulded", skip="s" if s.lod > 1 else "sew")
        if o.key:
            y = top - 0.02; h = o.trim + 0.32; w = 0.16 + 0.03 * o.w
            s.prism_z([(o.x - w * 0.75, y - 0.12), (o.x + w * 0.75, y - 0.12), (o.x + w * 1.15, y + h), (o.x - w * 1.15, y + h)], z - o.proud - 0.14, z, tc)
        if o.hood: s.hood(o.x, o.w / 2 + o.trim + 0.22, top + o.trim + 0.12, z, o.hood, tc)
    def bar2(s, x0, x1, y0, y1, z, col):
        if s.lod > 1: s.box(x0, x1, y0, y1, z, z + 0.05, col, "plain", skip="stb" if y1 - y0 > x1 - x0 else "sew")
        else: s.f([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], col, "plain", (0, 0, -1))
    @staticmethod
    def inset(poly, w):
        n, c = len(poly), cen(poly); out = []
        for i in range(n):
            a, b, e = poly[i - 1], poly[i], poly[(i + 1) % n]; r = [0, 0]; ns = []
            for p, q in ((a, b), (b, e)):
                d = (q[0] - p[0], q[1] - p[1]); l = math.hypot(*d) or 1; m = (d[1] / l, -d[0] / l)
                if m[0] * (c[0] - (p[0] + q[0]) / 2) + m[1] * (c[1] - (p[1] + q[1]) / 2) < 0: m = (-m[0], -m[1])
                ns.append(m)
            k = max(0.4, 1 + ns[0][0] * ns[1][0] + ns[0][1] * ns[1][1]); out.append((b[0] + (ns[0][0] + ns[1][0]) * w / k, b[1] + (ns[0][1] + ns[1][1]) * w / k))
        return out
    def prism_z(s, poly, z0, z1, col, mat="moulded", back=False, front=True):
        """An (x, y) outline carried from z0 (its front, facing -z) to z1."""
        c = cen(poly)
        if front: s.f([(x, y, z0) for x, y in poly], col, mat, (0, 0, -1))
        if back: s.f([(x, y, z1) for x, y in poly], col, mat, (0, 0, 1))
        A = area2(poly)
        for a, b in zip(poly, poly[1:] + poly[:1]):
            s.f([(a[0], a[1], z0), (b[0], b[1], z0), (b[0], b[1], z1), (a[0], a[1], z1)], col, mat, ((b[1] - a[1]) * (1 if A > 0 else -1), (a[0] - b[0]) * (1 if A > 0 else -1), 0))
    def hood(s, x, hw, y, z, kind, col, d=0.34):
        s.run([(x - hw, z), (x + hw, z)], [(0, y), (d * 0.55, y + 0.05), (d, y + 0.14), (d, y + 0.24), (0, y + 0.27)], col)
        if kind == "tri":
            h = hw * 0.42; t = 0.17
            s.f([(x - hw, y + 0.25, z - 0.08), (x + hw, y + 0.25, z - 0.08), (x, y + 0.25 + h, z - 0.08)], dim(col, 0.88), "moulded", (0, 0, -1))
            for sg in (-1, 1):
                a, b = (x + sg * hw * 1.03, y + 0.24), (x, y + 0.24 + h)
                s.prism_z([a, b, (b[0], b[1] + t), (a[0], a[1] + t * 0.9)] if sg < 0 else [b, a, (a[0], a[1] + t * 0.9), (b[0], b[1] + t)], z - d, z, col)
        elif kind == "seg":
            n = (2, 5, 9)[s.lod]; h = hw * 0.34; L = [(x - hw * 1.03 + 2.06 * hw * k / n, y + 0.24 + h * math.sin(PI * k / n) ** 0.8) for k in range(n + 1)]
            s.f([(p, q, z - 0.08) for p, q in L], dim(col, 0.88), "moulded", (0, 0, -1))
            s.prism_z(L + [(p, q + 0.17) for p, q in L[::-1]], z - d, z, col)
    @contextlib.contextmanager
    def seg(s, a, c, y=0.0):
        """The frame of a wall from plan point a to c (its outside on the left of the way): x along it, -z out of it."""
        with s.at(a[0], y, a[1], math.degrees(math.atan2(c[1] - a[1], c[0] - a[0]))): yield math.dist(a, c)
    def facade(s, L, y0, y1, bay, rows, col, z=0.0, mat="portland", margin=0.0, skip=(), n=None):
        """One wall L long with its windows in even bays: `rows` of (foot, height, width, O's other arguments; `alt` a second
        set for every other bay). Gives back the bays' middles."""
        n = n or max(1, round((L - 2 * margin) / bay)); xs = [margin + (L - 2 * margin) * (k + 0.5) / n for k in range(n)]; ops = []
        for y, h, w, kw in rows:
            alt = kw.get("alt"); kw = {k: v for k, v in kw.items() if k != "alt"}
            ops += [O(x, y, w, h, **{**kw, **(alt if alt and i % 2 else {})}) for i, x in enumerate(xs) if i not in skip]
        s.wall(0, L, y0, y1, ops, col, mat, z); return xs
    def flat(s, poly, y, col, mat="lead-roof"): s.f([(x, y, z) for x, z in poly], col, mat, (0, 1, 0))
    def chimney(s, x, z, w, d, y0, y1, col, mat="brickwork", pots=3, cap=None, along="x"):
        """A chimney stack: its corbelled head and a row of clay pots."""
        s.cbox(x, z, w, d, y0, y1 - (0.45 if s.lod else 0), col, mat, skip="bt"); cap = cap or dim(col, 1.08)
        if not s.lod: s.f([(x - w / 2, y1, z - d / 2), (x + w / 2, y1, z - d / 2), (x + w / 2, y1, z + d / 2), (x - w / 2, y1, z + d / 2)], cap, mat, (0, 1, 0)); return
        s.cbox(x, z, w + 0.24, d + 0.24, y1 - 0.45, y1 - 0.2, cap, mat, skip=""); s.cbox(x, z, w + 0.1, d + 0.1, y1 - 0.2, y1, dim(cap, 0.85), "moulded")
        for k in range(pots):
            t = (k - (pots - 1) / 2) * (max(w, d) - 0.4) / pots; s.lathe([(0.17, y1), (0.13, y1 + 0.6), (0.16, y1 + 0.66), (0.16, y1 + 0.75)], 0xA8654A, "plain", x + (t if w >= d else 0), z + (0 if w >= d else t), 6 if s.lod == 1 else 10)
    def dormer(s, x, y, z, w, h, d, wall, roof, rmat="slate-roof", ped=True, mat="moulded"):
        """A dormer facing -z, its foot at y and front at z, running `d` back into the roof."""
        s.wall(x - w / 2, x + w / 2, y, y + h, [O(x, y + 0.25, w * 0.66, h - 0.45, d=0.12)], wall, mat, z)
        for sx in (-1, 1): s.f([(x + sx * w / 2, y, z), (x + sx * w / 2, y + h, z), (x + sx * w / 2, y + h, z + d)], dim(wall, 0.85), mat, (sx, 0, 0))
        r = w * 0.36 if ped else 0.12; o = 0.14
        if ped: s.f([(x - w / 2, y + h, z), (x + w / 2, y + h, z), (x, y + h + r, z)], wall, mat, (0, 0, -1))
        for sx in (-1, 1): s.f([(x + sx * (w / 2 + o), y + h - o * 0.4, z - o), (x, y + h + r, z - o), (x, y + h + r, z + d * 1.35), (x + sx * (w / 2 + o), y + h - o * 0.4, z + d)], roof, rmat, (sx, 2, 0))
        if s.lod and ped:
            for sx in (-1, 1): s.beam((x + sx * (w / 2 + o), y + h - 0.06, z - o), (x, y + h + r - 0.02, z - o), 0.1, 0.14, dim(wall, 1.05), mat, caps=False)
    def flag(s, x, y0, y1, z, w, h, cols=None, pole=0xE8E6E0):
        """A flagstaff with the Union Flag flying from it towards +x, in the wind."""
        s.lathe([(0.13, y0), (0.08, y1 - 0.2), (0.0, y1)], pole, "plain", x, z, 5 if s.lod < 2 else 8)
        t = y1 - 0.4; BL, RD, WH = 0x1E2C66, 0xC1122F, 0xF1F1EE
        nx = (4, 8, 12)[s.lod]; ny = (3, 6, 10)[s.lod]
        # The flag's own drawing, cut along each strip of cloth between two uprights: stripes as polygons laid 1 cm out.
        def pt(u, v, e): return (x + 0.1 + u * w, t - h + v * h, z + 0.09 * w * math.sin(u * 5.2) * u ** 0.6 + e)
        def quad(us, col, e):
            for sg in (-1, 1): s.f([pt(u, v, sg * e) for u, v in us], col, "flutter", (0, 0, sg), uv=[(u, v, round(min(0.98, u), 3)) for u, v in us])
        for i in range(nx):
            a, c = i / nx, (i + 1) / nx; quad([(a, 0), (c, 0), (c, 1), (a, 1)], BL, 0.004)
            for col, hw, e in ((WH, 0.13, 0.012), (RD, 0.045, 0.02)):
                for sg in (0, 1):
                    f = (lambda u: u) if sg == 0 else (lambda u: 1 - u); lo = [(q, max(0, min(1, f(q) - hw))) for q in (a, c)]; hi = [(q, max(0, min(1, f(q) + hw))) for q in (a, c)]
                    quad([lo[0], lo[1], hi[1], hi[0]], col, e)
            for col, hv, hu, e in ((WH, 1 / 6, 1 / 12, 0.028), (RD, 0.1, 0.05, 0.036)):
                quad([(a, 0.5 - hv), (c, 0.5 - hv), (c, 0.5 + hv), (a, 0.5 + hv)], col, e); m0, m1 = max(a, 0.5 - hu), min(c, 0.5 + hu)
                if m1 > m0: quad([(m0, 0), (m1, 0), (m1, 1), (m0, 1)], col, e)
    # ---- classical things
    def cornice(s, path, y, h, out, col, closed=False, mat="moulded", dent=0.0, caps=True):
        """An entablature's cornice from y up h, standing `out` from the wall, with dentils every `dent` metres."""
        if s.lod == 0: P = [(0, y), (out, y + h * 0.6), (out, y + h), (-0.05, y + h)]
        elif s.lod == 1: P = [(0, y), (out * 0.28, y + h * 0.12), (out * 0.36, y + h * 0.34), (out * 0.86, y + h * 0.42), (out * 0.86, y + h * 0.68), (out, y + h * 0.92), (out, y + h), (-0.05, y + h * 1.04)]
        else: P = [(0, y), (out * 0.12, y + h * 0.04), (out * 0.26, y + h * 0.14), (out * 0.3, y + h * 0.3), (out * 0.38, y + h * 0.38), (out * 0.84, y + h * 0.42), (out * 0.84, y + h * 0.66), (out * 0.88, y + h * 0.7), (out * 0.93, y + h * 0.84), (out, y + h * 0.92), (out, y + h), (-0.05, y + h * 1.04)]
        s.run(path, P, col, mat, closed, caps)
        if dent and s.lod:
            step = dent if s.lod > 1 else dent * 1.6; n = len(path)
            for i in range(n if closed else n - 1):
                a, b = path[i], path[(i + 1) % n]; l = math.dist(a, b); m = int(l / step)
                if m < 1: continue
                with s.at(a[0], 0, a[1], math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))):
                    for k in range(m):
                        x = (k + 0.5) * l / m; w = step * 0.27
                        s.box(x - w, x + w, y + h * 0.24, y + h * 0.42, -out * 0.62, -out * 0.3, dim(col, 0.97), mat, skip="st")
    def balustrade(s, path, y, h, col, closed=False, bay=3.2, mat="moulded", step=None, solid=False):
        """Plinth, rail, dies and balusters along a path; the rail 0.3 m wide, centred on it."""
        n = len(path); w = 0.17
        for i in range(n if closed else n - 1):
            a, b = path[i], path[(i + 1) % n]; l = math.dist(a, b)
            if l < 0.3: continue
            with s.at(a[0], 0, a[1], math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))):
                if s.lod == 0 or solid: s.box(0, l, y, y + h, -w, w, col, mat, skip="bew"); continue
                s.box(0, l, y, y + h * 0.2, -w * 1.15, w * 1.15, col, mat, skip="bew"); s.box(0, l, y + h * 0.83, y + h, -w * 1.15, w * 1.15, col, mat, skip="ew")
                m = max(1, round(l / bay)); st = step or (0.42 if s.lod == 1 else 0.36)
                for k in range(m + 1):
                    x = l * k / m; s.box(x - 0.27, x + 0.27, y, y + h * 1.03, -w * 1.35, w * 1.35, col, mat)
                    if k == m: break
                    c = max(1, int((l / m - 0.54) / st))
                    for j in range(c):
                        u = x + 0.27 + (l / m - 0.54) * (j + 0.5) / c
                        if s.lod > 1 and st < 0.6: s.lathe([(0.05, y + h * 0.2), (0.1, y + h * 0.38), (0.045, y + h * 0.7), (0.08, y + h * 0.83)], dim(col, 0.95), mat, u, 0, 5)
                        else:
                            for zz, lk in ((-0.07, -1), (0.07, 1)): s.f([(u - 0.09, y + h * 0.2, zz), (u + 0.09, y + h * 0.2, zz), (u + 0.09, y + h * 0.83, zz), (u - 0.09, y + h * 0.83, zz)], dim(col, 0.92), mat, (0, 0, lk))
                            s.f([(u - 0.09, y + h * 0.2, -0.07), (u - 0.09, y + h * 0.2, 0.07), (u - 0.09, y + h * 0.83, 0.07), (u - 0.09, y + h * 0.83, -0.07)], dim(col, 0.8), mat, (-1, 0, 0))
                            s.f([(u + 0.09, y + h * 0.2, -0.07), (u + 0.09, y + h * 0.2, 0.07), (u + 0.09, y + h * 0.83, 0.07), (u + 0.09, y + h * 0.83, -0.07)], dim(col, 0.8), mat, (1, 0, 0))
    @contextlib.contextmanager
    def level(s, l):
        """Draws what's inside at level l at most: a big model's many repeated or distant pieces, in its .hi."""
        k = s.lod; s.lod = min(k, l); yield s
        s.lod = k
    def small_column(s, x, z, y0, h, r, col, n=8):
        """One of many: a Corinthian column with a single row of leaves."""
        H = r * 2.2; t = y0 + h - H; s.cbox(x, z, r * 2.6, r * 2.6, y0, y0 + r * 0.45, col, "moulded")
        s.lathe([(r * 1.3, y0 + r * 0.45), (r * 1.2, y0 + r * 0.8), (r, y0 + r * 1.15), (r * 0.86, t)], col, "moulded", x, z, n)
        s.lathe([(r * 0.86, t), (r * 0.9, t + H * 0.5), (r * 1.2, t + H * 0.84)], dim(col, 0.8), "moulded", x, z, n)
        for k in range(8):
            a = 2 * PI * k / 8; c, d = math.cos(a), math.sin(a); w = r * 0.3; q = [(r * 0.92, 0.08, 1.0), (r * 1.28, 0.62, 0.7)]
            R = [[(x + c * o - d * e * w * v, t + H * u, z + d * o + c * e * w * v) for e in (-1, 1)] for o, u, v in q]; s.f([R[0][0], R[0][1], R[1][1], R[1][0]], col, "moulded", (c, 0.15, d))
        s.cbox(x, z, r * 2.4, r * 2.4, t + H * 0.84, y0 + h, col, "moulded", skip="")
    def column(s, x, z, y0, h, r, order, col, sides=None, flutes=0, smat="moulded", scol=None, half=False):
        """A whole column of height h on the ground y0: plinth, base, swelling shaft, and a tuscan, ionic or corinthian
        capital under its abacus. `half` one that stands in the wall behind it (+z)."""
        n = sides or (6, 14, 20)[s.lod]; sc = scol or col; ch = {"tuscan": 1.0, "ionic": 1.1, "corinthian": 2.3}[order] * r
        A = dict(a0=PI, a1=2 * PI) if half else {}
        if s.lod == 0:
            s.lathe([(r, y0), (r * 0.86, y0 + h)], sc, smat, x, z, n, **A); s.cbox(x, z, r * 2.6, r * 2.6, y0 + h - ch, y0 + h, dim(col, 0.94), "moulded"); return
        s.cbox(x, z, r * 2.7, r * 2.7, y0, y0 + r * 0.45, col, "moulded"); b = y0 + r * 0.45
        s.lathe([(r * 1.32, b), (r * 1.34, b + r * 0.18), (r * 1.2, b + r * 0.32), (r * 1.08, b + r * 0.42), (r * 1.18, b + r * 0.55), (r * 1.14, b + r * 0.66), (r, b + r * 0.72)] if s.lod > 1 else [(r * 1.32, b), (r * 1.28, b + r * 0.3), (r * 1.1, b + r * 0.45), (r, b + r * 0.72)], col, "moulded", x, z, n, **A)
        a, t = b + r * 0.72, y0 + h - ch; sh = [(r, a), (r * 0.99, a + (t - a) * 0.33), (r * 0.94, a + (t - a) * 0.68), (r * 0.86, t)]
        if flutes:
            m = flutes; prof = [(q[0], q[1]) for q in (sh if s.lod > 1 else [sh[0], sh[2], sh[3]])]
            for (r0, y_0), (r1, y_1) in zip(prof, prof[1:]):
                for k in range(m):
                    if half and not (m // 2 <= k < m): continue
                    q = [2 * PI * (k + v) / m for v in (0, 0.2, 0.6, 1.0)]; dd = [1, 1, 0.9, 1]
                    for i in range(3):
                        p0, p1 = q[i], q[i + 1]; e0, e1 = dd[i], dd[i + 1]
                        s.f([(x + r0 * e0 * math.cos(p0), y_0, z + r0 * e0 * math.sin(p0)), (x + r0 * e1 * math.cos(p1), y_0, z + r0 * e1 * math.sin(p1)), (x + r1 * e1 * math.cos(p1), y_1, z + r1 * e1 * math.sin(p1)), (x + r1 * e0 * math.cos(p0), y_1, z + r1 * e0 * math.sin(p0))], dim(sc, 0.86 if i else 1.0), smat, (math.cos((p0 + p1) / 2), 0, math.sin((p0 + p1) / 2)))
        else: s.lathe(sh, sc, smat, x, z, n, **A)
        T = y0 + h; rt = r * 0.86
        if order == "tuscan":
            s.lathe([(rt, t), (rt * 1.1, t + r * 0.06), (rt * 1.02, t + r * 0.14), (rt * 1.02, t + r * 0.4), (rt * 1.35, t + r * 0.66)], col, "moulded", x, z, n, **A); s.cbox(x, z, r * 2.5, r * 2.5, t + r * 0.66, T, col, "moulded", skip="")
        elif order == "ionic":
            s.lathe([(rt, t), (rt * 1.12, t + r * 0.1), (rt * 1.05, t + r * 0.2), (rt * 1.3, t + r * 0.5)], col, "moulded", x, z, n, **A)
            m = 6 if s.lod == 1 else 12
            for sx in (-1, 1):
                c = (x + sx * r * 1.12, t + r * 0.42)
                P = [(c[0] + r * 0.4 * math.cos(2 * PI * k / m), c[1] + r * 0.4 * math.sin(2 * PI * k / m)) for k in range(m)]
                s.prism_z(P, z - r * 1.12, z + r * 1.12, col, back=True)
                if s.lod > 1: s.prism_z([(c[0] + r * 0.16 * math.cos(2 * PI * k / 8), c[1] + r * 0.16 * math.sin(2 * PI * k / 8)) for k in range(8)], z - r * 1.2, z + r * 1.12, dim(col, 1.03))
            s.box(x - r * 1.12, x + r * 1.12, t + r * 0.5, t + r * 0.82, z - r * 1.04, z + r * 1.04, col, "moulded", skip="t"); s.cbox(x, z, r * 2.55, r * 2.35, t + r * 0.82, T, col, "moulded", skip="")
        else:
            H = T - t; s.lathe([(rt, t), (rt * 1.1, t + H * 0.04), (rt * 1.0, t + H * 0.08), (rt * 1.02, t + H * 0.55), (rt * 1.32, t + H * 0.86)], dim(col, 0.82), "moulded", x, z, n, **A)
            m = 8
            for tier, (ya, hh, ro) in enumerate(((0.07, 0.36, 1.32), (0.3, 0.4, 1.42))):
                for k in range(m):
                    a_ = 2 * PI * (k + tier * 0.5) / m
                    if half and math.sin(a_) > 0.25: continue
                    ca, sa = math.cos(a_), math.sin(a_); w = rt * (0.36 if s.lod == 1 else 0.3); L = [(1.05, ya, w), (1.12, ya + hh * 0.7, w * 1.1), (ro, ya + hh, w * 0.7), (ro * 1.04, ya + hh * 0.8, w * 0.35)]
                    L = L if s.lod > 1 else [L[0], (ro, ya + hh * 0.95, w * 0.6)]
                    R = [[(x + ca * rt * o_ - sa * e * w_, t + H * y_, z + sa * rt * o_ + ca * e * w_) for e in (-1, 1)] for o_, y_, w_ in L]
                    for u, v in zip(R, R[1:]): s.f([u[0], u[1], v[1], v[0]], col, "moulded", (ca, 0.15, sa))
                    if s.lod > 1: s.f([R[-2][0], R[-2][1], (x + ca * rt * 1.02, t + H * (ya + hh * 0.8), z + sa * rt * 1.02)], dim(col, 0.9), "moulded", (-ca * 0.2, 1, -sa * 0.2))
            for k in range(4):
                a_ = PI / 4 + PI / 2 * k
                if half and math.sin(a_) > 0: continue
                ca, sa = math.cos(a_), math.sin(a_); s.tube([(x + ca * rt * 1.05, t + H * 0.6, z + sa * rt * 1.05), (x + ca * rt * 1.5, t + H * 0.84, z + sa * rt * 1.5)], [rt * 0.1, rt * 0.2], col, "moulded", 4 if s.lod == 1 else 7)
            s.cbox(x, z, rt * 2.75, rt * 2.75, t + H * 0.87, T, col, "moulded", skip="")
    def pilaster(s, x, z, y0, h, w, col, order="tuscan", p=0.18, mat="moulded"):
        """A flat pilaster on a wall facing -z."""
        if s.lod == 0: s.box(x - w / 2, x + w / 2, y0, y0 + h, z - p, z, col, mat, skip="sb"); return
        c = w * {"tuscan": 0.55, "ionic": 0.6, "corinthian": 1.2}[order]
        s.box(x - w * 0.62, x + w * 0.62, y0, y0 + w * 0.5, z - p * 1.6, z, col, mat, skip="sb"); s.box(x - w / 2, x + w / 2, y0 + w * 0.5, y0 + h - c, z - p, z, col, mat, skip="stb")
        if order == "corinthian":
            s.prism_z([(x - w / 2, y0 + h - c), (x + w / 2, y0 + h - c), (x + w * 0.64, y0 + h - c * 0.16), (x - w * 0.64, y0 + h - c * 0.16)], z - p * 1.4, z, dim(col, 0.88), mat)
            for k in range(3): s.f([(x + (k - 1.4) * w * 0.33, y0 + h - c * 0.95, z - p * 1.45), (x + (k - 0.6) * w * 0.33, y0 + h - c * 0.95, z - p * 1.45), (x + (k - 0.75) * w * 0.33, y0 + h - c * 0.4, z - p * 2.3), (x + (k - 1.25) * w * 0.33, y0 + h - c * 0.4, z - p * 2.3)], col, mat, (0, 0, -1))
        else: s.box(x - w * 0.5, x + w * 0.5, y0 + h - c, y0 + h - c * 0.4, z - p * 1.25, z, col, mat, skip="st")
        s.box(x - w * 0.66, x + w * 0.66, y0 + h - c * (0.16 if order == "corinthian" else 0.4), y0 + h, z - p * 1.9, z, col, mat, skip="s")
    def pediment(s, x0, x1, y, rise, z, depth, col, roof=None, rmat="slate-roof", out=0.5, tymp=None):
        """A pediment facing -z over an entablature topping out at y; its roof runs back `depth`."""
        xm = (x0 + x1) / 2; t = 0.16 + (x1 - x0) * 0.022; sl = rise / (xm - x0); zt = z + 0.28 if s.lod else z
        s.f([(x0, y, zt), (x1, y, zt), (xm, y + rise, zt)], tymp or dim(col, 0.9), "portland", (0, 0, -1))
        for sg in (-1, 1):
            e = x0 if sg < 0 else x1; a, b = (e + sg * out, y - out * sl + 0.02), (xm, y + rise)
            if s.lod: P = [a, b, (b[0], b[1] + t), (a[0], a[1] + t)]; s.prism_z(P, z - out, zt, col); Q = [(a[0], a[1] + t), (b[0], b[1] + t), (b[0], b[1] + t * 1.7), (a[0], a[1] + t * 1.7)]; s.prism_z(Q, z - out * 1.35, zt, col)
            else: s.prism_z([a, b, (b[0], b[1] + t * 1.6), (a[0], a[1] + t * 1.6)], z - out, zt, col)
            k = 1.7 if s.lod else 1.6
            if depth: s.f([(a[0], a[1] + t * k, zt), (b[0], b[1] + t * k, zt), (b[0], b[1] + t * k, z + depth), (a[0], a[1] + t * k, z + depth)], roof or col, rmat, (sg, 2, 0))
    def hip(s, x0, x1, z0, z1, y, rise, inset, col, mat="slate-roof", roll=None):
        """A hipped roof; `inset` how far each end's slope runs in (0: gables). The ridge runs the longer way."""
        if x1 - x0 >= z1 - z0: a, b = (x0 + inset, y + rise, (z0 + z1) / 2), (x1 - inset, y + rise, (z0 + z1) / 2)
        else: a, b = ((x0 + x1) / 2, y + rise, z0 + inset), ((x0 + x1) / 2, y + rise, z1 - inset)
        c = [(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)]; X = x1 - x0 >= z1 - z0
        F = [([c[0], c[1], b, a], (0, 1, -1)), ([c[2], c[3], a, b], (0, 1, 1)), ([c[3], c[0], a], (-1, .3, 0)), ([c[1], c[2], b], (1, .3, 0))] if X else [([c[1], c[2], b, a], (1, 1, 0)), ([c[3], c[0], a, b], (-1, 1, 0)), ([c[0], c[1], a], (0, .3, -1)), ([c[2], c[3], b], (0, .3, 1))]
        for p, l in F: s.f(p, col, mat, l)
        if roll and s.lod:
            s.tube([a, b], 0.14, roll, "lead-roof", 5)
            if inset:
                for p, q in ((c[0], a), (c[3], a if X else b), (c[1], b if X else a), (c[2], b)): s.tube([p, q], 0.11, roll, "lead-roof", 4)
    def mansard(s, x0, x1, z0, z1, y, h, inset, col, mat="slate-roof", top=None):
        p, q = rect(x0, x1, z0, z1), rect(x0 + inset, x1 - inset, z0 + inset, z1 - inset)
        for i, l in enumerate(((0, .3, -1), (1, .3, 0), (0, .3, 1), (-1, .3, 0))):
            j = (i + 1) % 4; s.f([(p[i][0], y, p[i][1]), (p[j][0], y, p[j][1]), (q[j][0], y + h, q[j][1]), (q[i][0], y + h, q[i][1])], col, mat, l)
        s.f([(a, y + h, b) for a, b in q], top or dim(col, 0.95), "lead-roof", (0, 1, 0))
    def urn(s, x, y, z, h, col, mat="moulded"):
        s.lathe([(0.2 * h, y), (0.2 * h, y + 0.08 * h), (0.07 * h, y + 0.16 * h), (0.08 * h, y + 0.28 * h), (0.27 * h, y + 0.55 * h), (0.25 * h, y + 0.68 * h), (0.14 * h, y + 0.76 * h), (0.16 * h, y + 0.82 * h), (0.04 * h, y + 0.94 * h), (0, y + h)] if s.lod else [(0.18 * h, y), (0.26 * h, y + 0.55 * h), (0, y + h)], col, mat, x, z, (5, 9, 14)[s.lod])
    # ---- sculpture
    def figure(s, x, y, z, yaw, h, col, mat="moulded", robe=True, arms=((0.3, -0.2, 0.0), (0.3, -0.2, 0.0)), wings=False, seated=False, hat=None, coat=False):
        """A standing (or seated) figure h tall, facing -z before `yaw`: draped or in breeches; `arms` where each hand is
        from its shoulder (out, up, forward) in shares of the height."""
        k = h / 1.8 if not seated else h / 1.38
        with s.at(x, y, z, yaw, k):
            n = s.fine or (4, 9, 14)[s.lod]; up = 0.0; small = n < 8
            if seated:
                up = -0.42
                s.tube([(0, 0.52, 0.12), (0, 0.55, -0.42)], [(0.27, 0.16), (0.25, 0.13)], col, mat, n); s.tube([(0, 0.6, -0.4), (0, 0.0, -0.5)], [(0.25, 0.15), (0.3, 0.2)], col, mat, n)
            elif robe:
                R = [(0.31, 0.27, 0.0), (0.27, 0.23, 0.35), (0.22, 0.19, 0.75), (0.2, 0.15, 1.0)]; s.tube([(0.03 * math.sin(v[2] * 5), v[2], 0) for v in R], [(v[0], v[1]) for v in R], col, mat, n, up=(0, 0, 1))
                if s.lod and not small:
                    for j in range(5 if s.lod == 1 else 9):
                        a = 2 * PI * j / (5 if s.lod == 1 else 9); s.tube([(0.29 * math.cos(a), 0.0, 0.25 * math.sin(a)), (0.17 * math.cos(a + 0.25), 0.95, 0.13 * math.sin(a + 0.25))], [0.055, 0.03], dim(col, 1.04), mat, 4 if s.lod == 1 else 6)
            else:
                for sx in (-1, 1):
                    s.tube([(sx * 0.1, 0.05, 0.02 - 0.06 * sx), (sx * 0.1, 0.5, -0.03 * sx), (sx * 0.09, 0.95, 0)], [0.055, 0.075, 0.1], col, mat, max(3, n - 2)); s.tube([(sx * 0.1, 0.04, 0.07 - 0.06 * sx), (sx * 0.12, 0.04, -0.17 - 0.06 * sx)], [0.055, 0.045], col, mat, max(3, n - 3))
                if coat: s.tube([(0, 0.62, 0.05), (0, 0.95, 0.03), (0, 1.1, 0.0)], [(0.2, 0.15), (0.18, 0.14), (0.18, 0.12)], col, mat, n, up=(0, 0, 1))
            with s.at(0, up, 0.06 if seated else 0):
                s.tube([(0, 0.93, 0), (0, 1.1, -0.01), (0, 1.32, -0.01), (0, 1.44, 0.0), (0, 1.5, 0.0)], [(0.18, 0.13), (0.155, 0.115), (0.2, 0.13), (0.17, 0.1), (0.06, 0.06)], col, mat, n, up=(0, 0, 1))
                s.tube([(0, 1.46, 0), (0, 1.58, -0.01)], 0.055, col, mat, max(3, n - 3), caps=False); s.ball((0, 1.68, -0.015), (0.1, 0.13, 0.115) if small else (0.085, 0.115, 0.1), col, mat, max(4, n - 1), 3 if small else (2, 5, 8)[s.lod])
                if hat == "bicorne": s.prism_z([(-0.24, 1.72), (0.24, 1.72), (0.12, 1.88), (0, 1.93), (-0.12, 1.88)], -0.1, 0.09, col, mat, back=True)
                elif s.lod and not small: s.ball((0, 1.71, 0.02), (0.095, 0.1, 0.1), dim(col, 0.92), mat, max(3, n - 2), 4)
                for sx, (o, u, w) in zip((-1, 1), arms):
                    a = (sx * 0.19, 1.4, 0); c = (sx * (0.19 + o), 1.4 + u * 1.8, -w * 1.8); m = lerp(a, c, 0.5); m = (m[0] + sx * 0.05, m[1] - 0.06, m[2] + 0.03)
                    s.tube([a, m, c], [0.065, 0.055, 0.04], col, mat, max(3, n - 3))
                    if s.lod and not small: s.ball(c, 0.05, col, mat, 5, 3)
                if wings:
                    for sx in (-1, 1): s.wing(sx, col, mat)
    def wing(s, sx, col, mat):
        P = [(0.06, 1.38), (0.35, 1.75), (0.75, 1.95), (0.95, 1.78), (0.85, 1.45), (0.6, 1.2), (0.35, 1.02), (0.12, 1.05)]
        n = len(P)
        for zf, lk in ((0.16, -1), (0.21, 1)):
            for i in range(1, n - 1): s.f([(sx * P[0][0], P[0][1], zf), (sx * P[i][0], P[i][1], zf + 0.12 * P[i][0]), (sx * P[i + 1][0], P[i + 1][1], zf + 0.12 * P[i + 1][0])], dim(col, 0.94 if i % 2 else 1.02), mat, (0, 0, lk))
        for a, b in zip(P, P[1:] + P[:1]): s.f([(sx * a[0], a[1], 0.16 + 0.12 * a[0]), (sx * b[0], b[1], 0.16 + 0.12 * b[0]), (sx * b[0], b[1], 0.21 + 0.12 * b[0]), (sx * a[0], a[1], 0.21 + 0.12 * a[0])], col, mat, (sx * (b[1] - a[1]), a[0] - b[0], 0) if False else None)
    def lion(s, x, y, z, yaw, l, col, mat="bronze"):
        """A couchant lion l long from nose to rump, looking -z: Landseer's."""
        with s.at(x, y, z, yaw, l / 3.0):
            n = (4, 11, 14)[s.lod]; dk = dim(col, 0.88)
            s.tube([(0, 0.42, 1.35), (0, 0.5, 1.15), (0, 0.56, 0.7), (0, 0.6, 0.1), (0, 0.74, -0.4), (0, 0.9, -0.72)], [(0.2, 0.22), (0.38, 0.4), (0.4, 0.44), (0.36, 0.44), (0.4, 0.5), (0.3, 0.4)], col, mat, n)
            # The mane: a deep ruff from the crown down the chest, in rolling locks; then the long square muzzle.
            r = (2, 7, 10)[s.lod]; s.ball((0, 1.08, -0.74), (0.5, 0.56, 0.42), dk, mat, n + 1, r)
            if s.lod: s.ball((0, 0.72, -0.86), (0.38, 0.5, 0.3), dk, mat, n, r - 1); s.ball((0, 1.42, -0.88), (0.24, 0.2, 0.22), dk, mat, n - 2, r - 2)
            s.ball((0, 1.22, -1.06), (0.25, 0.28, 0.26), col, mat, n, r); s.tube([(0, 1.13, -1.1), (0, 1.1, -1.38), (0, 1.09, -1.47)], [(0.2, 0.15), (0.165, 0.13), (0.12, 0.09)], col, mat, max(4, n - 1))
            if s.lod:
                s.tube([(0, 0.99, -1.1), (0, 0.965, -1.38)], [(0.14, 0.07), (0.1, 0.055)], dk, mat, 7); s.ball((0, 1.17, -1.46), (0.08, 0.05, 0.05), dim(col, 0.7), mat, 6, 3)
                for sx in (-1, 1):
                    s.ball((sx * 0.3, 1.45, -0.98), (0.07, 0.08, 0.05), col, mat, 6, 4); s.ball((sx * 0.12, 1.3, -1.25), (0.08, 0.035, 0.06), dk, mat, 6, 3)
            for sx in (-1, 1):
                s.tube([(sx * 0.3, 0.5, -0.45), (sx * 0.32, 0.16, -0.7), (sx * 0.31, 0.13, -1.5)], [0.2, 0.15, 0.13], col, mat, max(3, n - 3))
                if s.lod == 0: s.ball((sx * 0.36, 0.42, 0.85), (0.24, 0.4, 0.46), col, mat, 4, 2); continue
                s.ball((sx * 0.31, 0.12, -1.55), (0.16, 0.12, 0.2), col, mat, max(3, n - 3), 4)
                s.ball((sx * 0.36, 0.42, 0.85), (0.24, 0.4, 0.46), col, mat, max(4, n - 1), (2, 5, 8)[s.lod]); s.tube([(sx * 0.46, 0.13, 1.05), (sx * 0.48, 0.12, 0.35)], [0.14, 0.12], col, mat, max(3, n - 4))
            if s.lod: s.tube([(0, 0.4, 1.4), (0.35, 0.14, 1.55), (0.62, 0.1, 1.2), (0.66, 0.1, 0.8)], [0.06, 0.05, 0.05, 0.09], col, mat, 6)
    def horse(s, x, y, z, yaw, h, col, mat="bronze", rider=None, rear=False):
        """A horse h tall at the ears, walking (or rearing), looking -z, with a rider on it."""
        with s.at(x, y, z, yaw, h / 2.35):
            n = (3, 9, 12)[s.lod]
            with s.at(0, 0, 0, 0, 1, 0):
                s.tube([(0, 1.35, 1.0), (0, 1.38, 0.75), (0, 1.28, 0.2), (0, 1.3, -0.4), (0, 1.42, -0.72)], [(0.16, 0.2), (0.31, 0.35), (0.31, 0.36), (0.3, 0.37), (0.2, 0.26)], col, mat, n)
                s.tube([(0, 1.45, -0.6), (0, 1.85, -0.88), (0, 2.12, -1.05)], [(0.18, 0.3), (0.13, 0.22), (0.1, 0.15)], col, mat, n, up=(0, 0, 1)); s.tube([(0, 2.18, -0.98), (0, 2.08, -1.25), (0, 1.88, -1.5)], [(0.11, 0.15), (0.1, 0.13), (0.07, 0.08)], col, mat, max(4, n - 1))
                L = [(-0.17, -0.55, [(1.25, 0), (0.72, -0.28), (0.4, -0.1), (0.08, -0.12)]), (0.17, -0.55, [(1.25, 0), (0.7, 0.02), (0.38, 0.0), (0.05, 0.02)]), (-0.18, 0.75, [(1.25, 0), (0.75, 0.05), (0.42, 0.2), (0.05, 0.12)]), (0.18, 0.75, [(1.25, 0), (0.75, -0.12), (0.42, 0.02), (0.05, -0.1)])]
                for lx, lz, J in L: s.tube([(lx, a, lz + b) for a, b in J], [0.16, 0.09, 0.06, 0.075], col, mat, max(3, n - 3))
                s.tube([(0, 1.5, 1.02), (0, 1.3, 1.25), (0, 0.75, 1.22)], [0.07, 0.1, 0.04], col, mat, max(3, n - 3))
            if rider:
                with s.at(0, 1.15, 0.12):
                    s.figure(0, 0, 0, 0, 1.65, rider, mat, seated=False, robe=False, arms=((0.05, -0.2, 0.17), (0.12, 0.02, 0.2)), hat=None, coat=True)
    # ---- out
    def bring(s, name, keep):
        """Faces of the source model (london-1-src/<name>.obj.gz) that `keep(mat, points, colour)` wants."""
        V, C, T, N, mat = [], [], [], [], "plain"; piv = (0, 0, 0)
        for ln in gzip.open(os.path.join(HERE, "london-1-src", name + ".obj.gz"), "rt"):
            k = ln.split()
            if not k: continue
            if k[0] == "v": V.append(add(tuple(map(float, k[1:4])), piv)); C.append(tuple(map(float, k[4:7])) if len(k) > 4 else (1, 1, 1))
            elif k[0] == "vt": T.append(tuple(map(float, k[1:])))
            elif k[0] == "vn": N.append(tuple(map(float, k[1:])))
            elif k[0] == "o": piv = (0, 0, 0)
            elif k[0] == "#" and len(k) > 4 and k[1] == "pivot": piv = tuple(map(float, k[2:5]))
            elif k[0] == "usemtl": mat = k[1]
            elif k[0] == "f":
                I = [(w.split("/") + ["", ""])[:3] for w in k[1:]]; P = [V[int(i[0]) - 1] for i in I]; c = [C[int(i[0]) - 1] for i in I]
                if dot(newell(P), newell(P)) < 1e-12 and not mat.startswith(("halo", "lamplight")): continue
                m = keep(mat, P, c[0])
                if not m: continue
                if isinstance(m, tuple): c = [tuple(v * t for v, t in zip(q, m[1])) for q in c]; m = m[0]      # (material, a tint)
                fn = unit(newell(P)); nn = [N[int(i[2]) - 1] if i[2] else fn for i in I]
                if all(i[2] for i in I) and dot(fn, cen(nn)) < 0: P, c, nn, I = P[::-1], c[::-1], nn[::-1], I[::-1]
                s.cur["groups"].setdefault(m if isinstance(m, str) else mat, []).append([(P[a], c[a], T[int(I[a][1]) - 1] if I[a][1] else None, nn[a]) for a in range(len(I))])
    def tree(s, x, y, z, h, r, seed=1, cards=None):
        """A broadleaf tree of leaf cards (trees_kit) h tall, its crown r round. `cards`: how many, for a small one of many."""
        g = random.Random(seed); w = lambda p: tk.clamp((p[1] - y) / h) ** 1.5 * 0.8; o = Cards(s); t = h * 0.44; bark = lambda p, a: tk.shade((0.36, 0.31, 0.25), 0.75 + 0.35 * tk.clamp((p[1] - y) / h))
        n = {0: 5, 1: 9, 2: 11}[s.lod] if cards is None else 3; a0 = g.uniform(0, 6)
        L = [tk.Clump((x + r * 0.55 * math.cos(a0 + 2 * PI * k / n), y + h * g.uniform(0.5, 0.72), z + r * 0.55 * math.sin(a0 + 2 * PI * k / n)), r * g.uniform(0.42, 0.52), 0.85, k) for k in range(n)] + [tk.Clump((x, y + h * 0.82, z), r * 0.5, 0.85, n)]
        tw = L if cards or not s.lod else [q for c in L for q in tk.sprigs(c, 5, g)]; crown = Crown(tw, (0.24, 0.35, 0.13), (0.40, 0.49, 0.20), (0.08, 0.14, 0.06), vary=0.06)
        if cards or not s.lod: tk.tube(o, [(x, y - 0.2, z), (x, y + h * 0.7, z)], [h * 0.03, h * 0.012], 3, bark, w)
        else:
            tk.tube(o, [(x, y - 0.2, z), (x + 0.04 * h * 0.2, y + t * 0.5, z), (x, y + t, z)], [h * 0.034, h * 0.024, h * 0.02], 7, bark, w, shape=tk.roots(0.35, 0.5, 5, seed))
            for c in L[:n:2] + L[-1:]: m = tk.lerp((x, y + t * 0.9, z), c.c, 0.5); tk.tube(o, [(x, y + t * 0.85, z), tk.add(m, (0, -0.2, 0)), c.c], [h * 0.015, h * 0.01, h * 0.004], 3, bark, w)
        per = cards / len(tw) if cards else (3.0 if s.lod else 2.4)
        tk.leaves(o, crown, tw, per, 2.0 if cards or not s.lod else 1.75, lambda q: q.choices((tk.DENSE, tk.OPEN, tk.BUSH), (4, 1, 2))[0], w, g, tilt=0.5, up=lambda d, q: tk.norm(tuple(q.uniform(-1, 1) for _ in range(3))))
    def places(s, name, mat="sway", near=3.0):
        """Where the source model's trees stand: [x, foot, z, top] of each."""
        T = []
        def look(m, P, c):
            if m == mat:
                for p in P:
                    for t in T:
                        if math.hypot(t[0] - p[0], t[2] - p[2]) < near: t[1] = min(t[1], p[1]); t[3] = max(t[3], p[1]); break
                    else: T.append([p[0], p[1], p[2], p[1]])
        s.bring(name, look); return T
    def halo(s, p, size, col, mat="halo-1.2"):
        """A light's glow (all corners at p; its size in metres)."""
        P = s.tf(p); w = size / 100
        s.cur["groups"].setdefault(mat, []).append([(P, rgb(col), (u, v, w), (0, 0, -1)) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))])
    def tris(s): return sum(len(f) - 2 for p in s.parts for g in p["groups"].values() for f in g)
    def dedupe(s):
        """Leaves out a face laid exactly on another of its part."""
        for p in s.parts:
            seen = set()
            for m, g in p["groups"].items():
                if m.startswith("halo"): continue
                keep = []
                for f in g:
                    k = tuple(sorted(tuple(round(v, 2) for v in c[0]) for c in f))
                    if k in seen: continue
                    seen.add(k); keep.append(f)
                p["groups"][m] = keep
    def write(s, title, fname=None, note="gen/london-1.py"):
        s.dedupe(); suffix = {0: ".far", 1: ".hi" if s.detail else "", 2: ".hi"}[s.lod]; path = os.path.join(MODELS, (fname or s.name) + suffix + ".obj")
        num = lambda x, d: (lambda t: "0" if t in ("-0", "") else t)(f"{x:.{d}f}".rstrip("0").rstrip("."))
        vi, ti, ni, V, T, N, body = {}, {}, {}, [], [], [], []
        def ix(tab, L, tag, key):
            if key not in tab: tab[key] = len(tab) + 1; L.append(tag + " " + " ".join(key))
            return tab[key]
        for p in s.parts:
            if not any(p["groups"].values()): continue
            if p["name"]: body += [f"o {p['name']}", "# pivot " + " ".join(num(v, 4) for v in p["pivot"])]
            for m, g in p["groups"].items():
                if not g: continue
                body.append(f"usemtl {m}")
                for f in g:
                    ids = []
                    for P, c, uv, n in f:
                        P = sub(P, p["pivot"]); a = ix(vi, V, "v", tuple(num(v, 3) for v in P) + tuple(num(v, 2) for v in c)); b = ix(ti, T, "vt", tuple(num(v, 3) for v in uv)) if uv else ""
                        ids.append(f"{a}/{b}/{ix(ni, N, 'vn', tuple(num(v, 2) for v in n))}")
                    if m.split("-")[0] in ("halo", "lamplight") or len({i.split("/")[0] for i in ids}) > 2: body.append("f " + " ".join(ids))
        head = [f"# {title}: {s.tris()} triangles.", f"# Written by Tools/models/{note}: sRGB vertex colours; materials from the folder's materials.json."]
        with open(path + ".tmp", "w") as fh: fh.write("\n".join(head + V + T + N + body) + "\n")
        os.replace(path + ".tmp", path)
        P = [c[0] for p in s.parts for g in p["groups"].values() for f in g for c in f]
        print(f"{os.path.basename(path)}: {s.tris()} tris, {os.path.getsize(path) // 1024} KB  " + "  ".join(f"{'xyz'[k]} {min(q[k] for q in P):.2f}..{max(q[k] for q in P):.2f}" for k in range(3)))
