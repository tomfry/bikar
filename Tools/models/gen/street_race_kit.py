"""The mesh kit the street and race models are written with (street_race.py, street_race_race.py): plain Python, nothing to install.

A `Model` takes shapes in metres (+x east, +y up, +z south), each corner with its colour (sRGB) and its normal, at one
of three levels: q 0 the far version, 1 the full one, 2 the `.hi`. Faces are counter-clockwise seen from outside."""
import math, os, random

pi, cos, sin = math.pi, math.cos, math.sin
HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.normpath(os.path.join(HERE, '..', '..', '..', 'Content', 'Base', 'models'))
UNLIT = ('glow', 'halo', 'light', 'lamplight')


def rgb(c):
    if isinstance(c, str):
        c = c.lstrip('#')
        return tuple(int(c[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return tuple(c)


def mul(c, k): return tuple(max(0., min(1., x * k)) for x in rgb(c))
def mix(a, b, t): return tuple(x + (y - x) * t for x, y in zip(rgb(a), rgb(b)))
def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def mulv(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def length(a): return math.sqrt(dot(a, a))
def norm(a):
    l = length(a)
    return mulv(a, 1 / l) if l > 1e-12 else (0., 1., 0.)


def lean(m, pts, tol=.012):
    """A profile for the full version: the corners that matter (none moved more than tol); its normals keep it round."""
    if m.q != 1: return pts
    def go(a, b):
        p, q = pts[a], pts[b]; d = math.hypot(q[0] - p[0], q[1] - p[1]) or 1e-9; w, k = 0, 0
        for i in range(a + 1, b):
            e = abs((q[0] - p[0]) * (pts[i][1] - p[1]) - (q[1] - p[1]) * (pts[i][0] - p[0])) / d
            if e > w: w, k = e, i
        return go(a, k)[:-1] + go(k, b) if w > tol else [p, q]
    return go(0, len(pts) - 1)


def noise(p, f=1.0):
    """Smooth value noise, 0 to 1."""
    x, y, z = p[0] * f, p[1] * f, p[2] * f
    i, j, k = math.floor(x), math.floor(y), math.floor(z)
    u, v, w = x - i, y - j, z - k
    u, v, w = (t * t * (3 - 2 * t) for t in (u, v, w))
    def h(a, b, c):
        n = (a * 374761393 + b * 668265263 + c * 2147483647) & 0xffffffff
        n = ((n ^ (n >> 13)) * 1274126177) & 0xffffffff
        return ((n ^ (n >> 16)) & 0xffff) / 65535
    r = 0
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                r += h(i + a, j + b, k + c) * (u if a else 1 - u) * (v if b else 1 - v) * (w if c else 1 - w)
    return r


def arc(cx, cy, r, a0, a1, n, ry=None):
    """n+1 points of an arc in a plane, degrees."""
    return [(cx + r * cos(math.radians(a0 + (a1 - a0) * i / n)), cy + (ry or r) * sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


def curve(pts, n):
    """A smooth curve (Catmull-Rom) through 3D points, n steps a span."""
    out = []
    for i in range(len(pts) - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        for k in range(n):
            t = k / n
            out.append(tuple(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3) for a, b, c, d in zip(p0, p1, p2, p3)))
    return out + [pts[-1]]


def rounded(w, h, r, n):
    """A rounded rectangle's outline about 0, 0, counter-clockwise."""
    if r <= 0 or n < 1: return [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]
    out = []
    for cx, cy, a in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        out += arc(cx, cy, r, a, a + 90, n)
    return out


def clip(p, lim):
    """A convex shape cut to x0, x1, y0, y1."""
    for ax, v, sg in ((0, lim[0], 1), (0, lim[1], -1), (1, lim[2], 1), (1, lim[3], -1)):
        out = []
        for i in range(len(p)):
            a, b = p[i - 1], p[i]; da, db = (a[ax] - v) * sg, (b[ax] - v) * sg
            if (da < 0) != (db < 0): t = da / (da - db); out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            if db >= 0: out.append(b)
        p = out
    return p


def area2(p): return sum(p[i][0] * p[(i + 1) % len(p)][1] - p[(i + 1) % len(p)][0] * p[i][1] for i in range(len(p))) / 2


def ears(p):
    """A simple polygon (counter-clockwise) as triangles of its points' numbers."""
    ix, out = list(range(len(p))), []
    def c(a, b, d): return (p[b][0] - p[a][0]) * (p[d][1] - p[a][1]) - (p[b][1] - p[a][1]) * (p[d][0] - p[a][0])
    while len(ix) > 3:
        for k in range(len(ix)):
            a, b, d = ix[k - 1], ix[k], ix[(k + 1) % len(ix)]
            if c(a, b, d) <= 1e-12: continue
            if any(c(a, b, e) >= -1e-12 and c(b, d, e) >= -1e-12 and c(d, a, e) >= -1e-12 for e in ix if e not in (a, b, d)): continue
            out.append((a, b, d)); ix.pop(k); break
        else: ix.pop(0)
    return out + [tuple(ix)]


class Frame:
    """A turn, then a move: yaw (degrees, clockwise from above), then pitch about x, then roll about z."""
    def __init__(s, o=(0, 0, 0), yaw=0, pitch=0, roll=0, scale=1):
        y, p, r = (math.radians(t) for t in (-yaw, pitch, roll))
        def app(v):
            x, yy, z = v[0], v[1], v[2]
            x, yy = x * cos(r) - yy * sin(r), x * sin(r) + yy * cos(r)
            yy, z = yy * cos(p) - z * sin(p), yy * sin(p) + z * cos(p)
            return (x * cos(y) + z * sin(y), yy, -x * sin(y) + z * cos(y))
        s.turn, s.o, s.k = app, o, scale
    def point(s, v): return add(s.turn(mulv(v, s.k)), s.o)


class Model:
    def __init__(s, name, q, folder='street', note=''):
        s.name, s.q, s.folder, s.note = name, q, folder, note
        s.parts, s.cur, s.stack, s.shades, s.rng = [['', None, []]], 0, [], [], random.Random(sum(ord(c) * (i + 7) for i, c in enumerate(name)))

    # --- levels, parts, frames
    def n(s, far, full, hi): return (far, full, hi)[s.q]
    def part(s, name, pivot=None):
        for i, p in enumerate(s.parts):
            if p[0] == name and p[1] == pivot: s.cur = i; return
        s.parts.append([name, pivot, []]); s.cur = len(s.parts) - 1
    def at(s, o=(0, 0, 0), yaw=0, pitch=0, roll=0, scale=1):
        m = s
        class C:
            def __enter__(c): m.stack.append(Frame(o, yaw, pitch, roll, scale))
            def __exit__(c, *a): m.stack.pop()
        return C()
    def shade(s, f):
        """f(point, normal, material) -> how light (a number, or a colour to mix in: (colour, share)); kept off what glows."""
        s.shades.append(f)

    # --- faces
    def poly(s, mat, pts, col, nrm=None, uv=None):
        if nrm is None or isinstance(nrm[0], (int, float)):
            if nrm is None:
                nrm = (0, 0, 0)
                for i in range(1, len(pts) - 1): nrm = add(nrm, cross(sub(pts[i], pts[0]), sub(pts[i + 1], pts[0])))
                if length(nrm) < 1e-10: return
                nrm = norm(nrm)
            nrm = [nrm] * len(pts)
        cols = [rgb(col)] * len(pts) if isinstance(col, str) or isinstance(col[0], (int, float)) else [rgb(c) for c in col]
        P, N = list(pts), list(nrm)
        g = (0, 0, 0)
        for i in range(1, len(P) - 1): g = add(g, cross(sub(P[i], P[0]), sub(P[i + 1], P[0])))
        a = (0, 0, 0)
        for x in N: a = add(a, x)
        if dot(g, a) < 0:                       # wound to face the way its normals do
            P, N, cols = P[::-1], N[::-1], list(cols)[::-1]; uv = uv[::-1] if uv else None
        for f in reversed(s.stack): P, N = [f.point(p) for p in P], [f.turn(x) for x in N]
        s.parts[s.cur][2].append((mat, P, cols, N, uv))
    def box(s, mat, c, size, col, b=0, skip='', hi=None, vary=0):
        """About its middle c. b: its edges' chamfer (hi: at that level), rounded by its normals. skip: sides left out, e.g. '-y'."""
        if s.q == 2 and hi is not None: b = hi
        if s.q == 0: b = 0
        h = [x / 2 for x in size]; b = min(b, *(x * .9 for x in h)) if b else 0
        if vary: col = mul(col, 1 + s.rng.uniform(-vary, vary))
        out = [t for t in ('-x', '+x', '-y', '+y', '-z', '+z') if t in skip.split()]
        def pt(axis, sg):
            p = [0, 0, 0]
            for i in range(3): p[i] = c[i] + sg[i] * (h[i] - (0 if i == axis else b))
            return tuple(p)
        def nm(axis, sg): return tuple(float(sg[i]) if i == axis else 0. for i in range(3))
        def name(axis, v): return ('-' if v < 0 else '+') + 'xyz'[axis]
        for a in range(3):
            u, v = (a + 1) % 3, (a + 2) % 3
            for sg in (-1, 1):
                if name(a, sg) in out: continue
                q = []
                for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    t = [0, 0, 0]; t[a], t[u], t[v] = sg, i, j; q.append(tuple(t))
                if sg < 0: q.reverse()
                s.poly(mat, [pt(a, t) for t in q], col, nm(a, q[0]))
        if not b: return
        for a in range(3):            # the edges along axis a
            u, v = (a + 1) % 3, (a + 2) % 3
            for i, j in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
                if name(u, i) in out or name(v, j) in out: continue
                t0, t1 = [0, 0, 0], [0, 0, 0]
                t0[a], t0[u], t0[v] = -1, i, j; t1[a], t1[u], t1[v] = 1, i, j
                q = [(pt(u, t0), nm(u, t0)), (pt(v, t0), nm(v, t0)), (pt(v, t1), nm(v, t1)), (pt(u, t1), nm(u, t1))]
                if i * j > 0: q.reverse()
                s.poly(mat, [x[0] for x in q], col, [x[1] for x in q])
        for i in (-1, 1):
            for j in (-1, 1):
                for k in (-1, 1):
                    t = (i, j, k)
                    if any(name(a, t[a]) in out for a in range(3)): continue
                    q = [(pt(a, t), nm(a, t)) for a in range(3)]
                    if i * j * k < 0: q.reverse()
                    s.poly(mat, [x[0] for x in q], col, [x[1] for x in q])

    def beam(s, mat, a, b, w, d, col, up=(0, 1, 0), bev=0, ends=True):
        """A squared length from a to b, w across and d deep (along up)."""
        f = norm(sub(b, a)); r = cross(f, up)
        r = norm(r) if length(r) > 1e-5 else (1., 0., 0.)
        u = cross(r, f)
        prof = [(x * w / 2, y * d / 2) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        if bev and s.q: prof = [p for i, (x, y) in enumerate(prof) for p in ([(x + bev, y), (x, y + bev)][::-1] if i == 0 else [(x - bev, y), (x, y + bev)] if i == 1 else [(x, y - bev), (x - bev, y)] if i == 2 else [(x + bev, y), (x, y - bev)])]
        def P(o, p): return add(o, add(mulv(r, p[0]), mulv(u, p[1])))
        k = len(prof)
        for i in range(k):
            p, q = prof[i], prof[(i + 1) % k]
            s.poly(mat, [P(a, p), P(a, q), P(b, q), P(b, p)][::-1], col)
        if ends:
            s.poly(mat, [P(a, p) for p in prof], col); s.poly(mat, [P(b, p) for p in reversed(prof)], col)

    def lathe(s, mat, prof, n, col, crease=None, warp=None, a0=0, a1=360, axis=None, phase=0):
        """A profile [(radius, height)] from the bottom up (outside to the right) turned round the y axis. col: one, or one a
        point. Corners sharper than `crease` degrees stay sharp. warp(angle, height, radius) -> radius."""
        crease = (50 if s.q == 1 else 35) if crease is None else crease
        cols = [rgb(col)] * len(prof) if isinstance(col, str) or isinstance(col[0], (int, float)) else [rgb(c) for c in col]
        seg = []
        for i in range(len(prof) - 1):
            dr, dy = prof[i + 1][0] - prof[i][0], prof[i + 1][1] - prof[i][1]; l = math.hypot(dr, dy) or 1
            seg.append((dy / l, -dr / l))
        def nrm(i, k):
            """The normal at point i of segment k (its neighbour's blended in if they're nearly in line)."""
            o = k - 1 if i == k else k + 1
            if 0 <= o < len(seg):
                d = seg[k][0] * seg[o][0] + seg[k][1] * seg[o][1]
                if d > cos(math.radians(crease)):
                    x, y = seg[k][0] + seg[o][0], seg[k][1] + seg[o][1]; l = math.hypot(x, y) or 1
                    return (x / l, y / l)
            return seg[k]
        full = abs(a1 - a0) >= 359.9
        A = [math.radians(a0 + (a1 - a0) * (i + phase) / n) for i in range(n + 1)]
        def P(i, a):
            r, y = prof[i]
            if warp: r = warp(a, y, r)
            return (r * cos(a), y, r * sin(a))
        for k in range(len(seg)):
            if math.hypot(prof[k + 1][0] - prof[k][0], prof[k + 1][1] - prof[k][1]) < 1e-7: continue
            n0, n1 = nrm(k, k), nrm(k + 1, k)
            for j in range(n):
                a, b = A[j], A[(j + 1) % n if full else j + 1]
                def N(m, t): return (m[0] * cos(t), m[1], m[0] * sin(t))
                q = [(P(k, a), N(n0, a), cols[k]), (P(k + 1, a), N(n1, a), cols[k + 1]), (P(k + 1, b), N(n1, b), cols[k + 1]), (P(k, b), N(n0, b), cols[k])]
                if prof[k][0] < 1e-6: q.pop(3)
                elif prof[k + 1][0] < 1e-6: q.pop(2)
                s.poly(mat, [x[0] for x in q], [x[2] for x in q], [x[1] for x in q])

    def tube(s, mat, pts, r, n, col, caps=True, closed=False, flat=1.0, up=None):
        """A round bar along points; r one radius or one a point; col one or one a point; flat: its height over its width."""
        m = len(pts); R = r if isinstance(r, (list, tuple)) else [r] * m
        cols = [rgb(col)] * m if isinstance(col, str) or isinstance(col[0], (int, float)) else [rgb(c) for c in col]
        T = [norm(sub(pts[(i + 1) % m] if closed or i + 1 < m else pts[i], pts[i - 1] if closed or i else pts[i])) for i in range(m)]
        u = up or ((0, 1, 0) if abs(T[0][1]) < .9 else (1, 0, 0))
        fr = []
        for i in range(m):
            u = sub(u, mulv(T[i], dot(u, T[i]))); u = norm(u); fr.append((u, cross(T[i], u)))
        def P(i, j):
            a = 2 * pi * (j % n) / n; d = add(mulv(fr[i][0], cos(a) * flat), mulv(fr[i][1], sin(a)))
            return add(pts[i], mulv(d, R[i])), norm(add(mulv(fr[i][0], cos(a)), mulv(fr[i][1], sin(a) * flat)))
        for i in range(m if closed else m - 1):
            k = (i + 1) % m
            for j in range(n):
                q = [P(i, j) + (cols[i],), P(i, j + 1) + (cols[i],), P(k, j + 1) + (cols[k],), P(k, j) + (cols[k],)]
                s.poly(mat, [x[0] for x in q], [x[2] for x in q], [x[1] for x in q])
        if caps and not closed:
            s.poly2(mat, [P(0, j)[0] for j in range(n)][::-1], cols[0], mulv(T[0], -1)); s.poly2(mat, [P(m - 1, j)[0] for j in range(n)], cols[-1], T[-1])

    def poly2(s, mat, pts, col, nrm=None):
        """A convex face of any number of corners, in pieces of eight."""
        while len(pts) > 8:
            s.poly(mat, pts[:8], col, nrm); pts = [pts[0]] + pts[7:]
        s.poly(mat, pts, col, nrm)

    def plate(s, mat, outline, z0, z1, col, b=0, back=True, side=None, inner=None, sides=True):
        """A flat shape in the xy plane (counter-clockwise seen from +z), from z0 (behind) to z1 (its face), its rim
        chamfered by b. `side`: another colour for its edge."""
        if area2(outline) < 0: outline = outline[::-1]
        k = len(outline); b = b if s.q else 0
        def off(d):
            if not d: return outline
            out = []
            for i in range(k):
                p, a, c = outline[i], outline[i - 1], outline[(i + 1) % k]
                e0, e1 = (p[0] - a[0], p[1] - a[1]), (c[0] - p[0], c[1] - p[1])
                l0, l1 = math.hypot(*e0) or 1, math.hypot(*e1) or 1
                n0, n1 = (-e0[1] / l0, e0[0] / l0), (-e1[1] / l1, e1[0] / l1)
                x, y = n0[0] + n1[0], n0[1] + n1[1]; w = x * x + y * y; t = min(2 * d / w, 3 * d) if w > 1e-6 else d
                out.append((p[0] + x * t, p[1] + y * t))
            return out
        face = off(b); tri = ears(outline)
        convex = all((outline[(i + 1) % k][0] - outline[i][0]) * (outline[(i + 2) % k][1] - outline[(i + 1) % k][1]) - (outline[(i + 1) % k][1] - outline[i][1]) * (outline[(i + 2) % k][0] - outline[(i + 1) % k][0]) > -1e-9 for i in range(k))
        for z, sg, ol in ((z1, 1, face), (z0, -1, outline)):
            if sg < 0 and not back: continue
            if convex: s.poly2(mat, [(x, y, z) for x, y in (ol if sg > 0 else ol[::-1])], col, (0, 0, sg))
            else:
                for t in tri: s.poly(mat, [(*ol[i], z) for i in (t if sg > 0 else t[::-1])], col, (0, 0, sg))
        if not sides: return
        for i in range(k):
            p, q = outline[i], outline[(i + 1) % k]; l = math.hypot(q[0] - p[0], q[1] - p[1])
            if l < 1e-7: continue
            nn = ((q[1] - p[1]) / l, -(q[0] - p[0]) / l, 0)
            s.poly(mat, [(*p, z0), (*q, z0), (*q, z1 - b), (*p, z1 - b)], side or col, nn)
            if b: s.poly(mat, [(*p, z1 - b), (*q, z1 - b), (*face[(i + 1) % k], z1), (*face[i], z1)], side or col, [nn, nn, (0, 0, 1), (0, 0, 1)])

    def ball(s, mat, c, r, nu, nv, col, warp=0, top=1.0, bottom=-1.0, seed=0):
        """An egg about c, r its three radii (or one); warp: lumps, a share of its size; top/bottom cut it (-1 to 1)."""
        r = (r, r, r) if isinstance(r, (int, float)) else r
        colf = col if callable(col) else (lambda d: col)
        L = [math.asin(bottom) + (math.asin(top) - math.asin(bottom)) * i / nv for i in range(nv + 1)]
        def P(i, j):
            a = 2 * pi * (j % nu) / nu; d = (cos(L[i]) * cos(a), sin(L[i]), cos(L[i]) * sin(a))
            k = 1 + warp * (noise(add(mulv(d, 1.7), (seed * 3.1, seed * 1.7, c[0])), 1.3) - .5) * 2
            return add(c, (d[0] * r[0] * k, d[1] * r[1] * k, d[2] * r[2] * k)), norm((d[0] / r[0], d[1] / r[1], d[2] / r[2])), rgb(colf(d))
        for i in range(nv):
            for j in range(nu):
                q = [P(i, j), P(i + 1, j), P(i + 1, j + 1), P(i, j + 1)]
                if cos(L[i]) < 1e-6: q.pop(3)
                elif cos(L[i + 1]) < 1e-6: q.pop(2)
                s.poly(mat, [x[0] for x in q], [x[2] for x in q], [x[1] for x in q])

    def leaf_card(s, c, w, h, n, col, spray=2, weight=.3, turn=0):
        """A card of the world's leaves about c, facing n (its shading's normal too). spray: 0 dense, 1 open, 2 a bush's."""
        n = norm(n); r = cross((0, 1, 0), n); r = norm(r) if length(r) > .05 else (1., 0., 0.); u = cross(n, r)
        r, u = add(mulv(r, cos(turn)), mulv(u, sin(turn))), add(mulv(r, -sin(turn)), mulv(u, cos(turn)))
        ou, ov = ((0, 0), (.5, 0), (0, .5))[spray]
        P, U = [], []
        for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            P.append(add(c, add(mulv(r, x * w / 2), mulv(u, y * h / 2)))); U.append((ou + .25 + x * .235, ov + .25 + y * .235, weight * (.4 + .6 * (y + 1) / 2)))
        s.poly('leaves', P, col, norm(add(n, (0, .6, 0))), U)

    # --- letters
    def text(s, mat, string, height, stroke, c, z, col, gap=.38, front=True, squeeze=1.0, widest=None):
        """Capitals in a squared race lettering, the line's middle at c (x, y) on the plane z, read from +z (front) or from -z."""
        h = height - stroke
        def width(ch): return (.32 if ch == ' ' else GLYPHS[ch][0] * .72 * squeeze) * height
        total = sum(width(ch) for ch in string) + gap * height * .72 * squeeze * (len(string) - 1) + stroke * 0
        k = min(1, widest / (total + stroke)) if widest else 1
        x = -total * k / 2
        def put(p): return (c[0] + (p[0] if front else -p[0]), c[1] + p[1], z)
        for ch in string:
            w = width(ch) * k
            for line in ([] if ch == ' ' else GLYPHS[ch][1]):
                closed = line[0] == line[-1] and len(line) > 2
                pts = [(x + p[0] * w, (p[1] - .5) * h) for p in (line[:-1] if closed else line)]
                def d(u, v): l = math.hypot(v[0] - u[0], v[1] - u[1]) or 1; return ((v[0] - u[0]) / l, (v[1] - u[1]) / l)
                # Where a stroke doubles back sharply (an N, a K, an M) it's drawn as two, each cut off square with the letter.
                runs, cut = [pts], False
                if not closed:
                    runs, cur = [], [pts[0]]
                    for i in range(1, len(pts)):
                        cur.append(pts[i])
                        if i < len(pts) - 1:
                            e, f = d(pts[i - 1], pts[i]), d(pts[i], pts[i + 1])
                            if e[0] * f[0] + e[1] * f[1] < .3: runs.append(cur); cur = [pts[i]]; cut = True
                    runs.append(cur)
                for pts in runs:
                    m = len(pts); L, R = [], []
                    for i in range(m):
                        a = pts[i - 1] if closed or i else None; b = pts[(i + 1) % m] if closed or i + 1 < m else None
                        p = pts[i]
                        e0, e1 = d(a, p) if a else d(p, b), d(p, b) if b else d(a, p)
                        n0, n1 = (-e0[1], e0[0]), (-e1[1], e1[0]); mx, my = n0[0] + n1[0], n0[1] + n1[1]; t = stroke / (mx * mx + my * my or 1)
                        slant = min(abs(e1[0]), abs(e1[1])) > .05 and abs(abs(p[1]) - h / 2) < 1e-6        # run past the letter's edge, then cut off by it
                        ex = 0 if a and b else (stroke * (1.6 if slant else .5 if min(abs(e1[0]), abs(e1[1])) <= .05 else .22)) * (-1 if not a else 1)
                        q = (p[0] + (e1[0] if not a else e0[0]) * ex, p[1] + (e1[1] if not a else e0[1]) * ex) if ex else p
                        L.append((q[0] + mx * t, q[1] + my * t)); R.append((q[0] - mx * t, q[1] - my * t))
                    lim = (x - stroke / 2, x + w + stroke / 2, -h / 2 - stroke / 2, h / 2 + stroke / 2)
                    for i in range(m if closed else m - 1):
                        j = (i + 1) % m; q = clip([R[i], R[j], L[j], L[i]], lim)
                        if len(q) > 2: q = [put(v) for v in q]; s.poly(mat, q if front else q[::-1], col, (0, 0, 1 if front else -1))
            x += w + gap * height * .72 * squeeze * k

    # --- writing
    def triangles(s): return sum(len(f[1]) - 2 for p in s.parts for f in p[2])
    def write(s, script='Tools/models/gen/street_race.py'):
        path = os.path.join(MODELS, s.folder, s.name + ('.far', '', '.hi')[s.q] + '.obj')
        V, T, N, out, tris = {}, {}, {}, [], 0
        g = lambda x: '0' if abs(x) < 5e-5 else ('%.4f' % x).rstrip('0').rstrip('.')
        for name, pivot, faces in s.parts:
            if not faces: continue
            if name: out.append('o ' + name)
            if pivot: out.append('# pivot ' + ' '.join(g(x) for x in pivot))
            by = {}
            for f in faces: by.setdefault(f[0], []).append(f)
            for mat in by:
                lines = []; kind = mat.split('-')[0]
                for _, P, C, M, U in by[mat]:
                    row = []; last = None; cs = []
                    for i, p in enumerate(P):
                        c, w = C[i], add(p, pivot or (0, 0, 0))
                        if kind not in UNLIT:
                            for sh in s.shades:
                                k = sh(w, M[i], mat)
                                if k is None: continue
                                c = mix(c, k[0], k[1]) if isinstance(k, tuple) else mul(c, k)
                        ps = ' '.join(g(x) for x in p)
                        if ps in cs and kind not in ('halo', 'lamplight'): continue
                        cs.append(ps); row.append((ps, ' '.join(('%.3f' % max(0, min(1, x))).rstrip('0').rstrip('.') for x in c), ' '.join(g(x) for x in U[i]) if U else None, ' '.join(('%.3f' % x).rstrip('0').rstrip('.').replace('-0', '0') if abs(x) < 5e-4 else ('%.3f' % x).rstrip('0').rstrip('.') for x in M[i])))
                    if len(row) < 3: continue
                    if kind not in ('halo', 'lamplight'):       # leave out slivers of no area
                        q = [tuple(map(float, r[0].split())) for r in row]; ok = []
                        for i in range(1, len(q) - 1): ok.append(length(cross(sub(q[i], q[0]), sub(q[i + 1], q[0]))) > 1e-8)
                        if not any(ok): continue
                        if not all(ok): fans = [[row[0], row[i], row[i + 1]] for i in range(1, len(q) - 1) if ok[i - 1]]
                        else: fans = [row]
                    else: fans = [row]
                    for fan in fans:
                        e = []
                        for ps, cs_, us, ns in fan:
                            vi = V.setdefault(ps + ' ' + cs_, len(V) + 1); ni = N.setdefault(ns, len(N) + 1); ti = T.setdefault(us, len(T) + 1) if us else ''
                            e.append(f'{vi}/{ti}/{ni}')
                        lines.append('f ' + ' '.join(e)); tris += len(e) - 2
                if lines: out += ['usemtl ' + mat] + lines
        head = [f'# {s.note or s.name} (base:{s.name}{("; far version", "", "; Ultra version")[s.q]}): {tris} triangles.',
                f'# Generated by {script} (run it again to change it).']
        body = head + ['v ' + v for v in V] + ['vt ' + v for v in T] + ['vn ' + v for v in N] + out
        tmp = path + '.tmp'
        with open(tmp, 'w') as f: f.write('\n'.join(body) + '\n')
        os.replace(tmp, path); s.count = tris
        return tris


def _g():
    c, d = .28, .2
    O = [(c, 0), (1 - c, 0), (1, d), (1, 1 - d), (1 - c, 1), (c, 1), (0, 1 - d), (0, d), (c, 0)]
    P = [(0, 0), (0, 1), (1 - c, 1), (1, 1 - d * .8), (1, .5 + d * .6), (1 - c, .46), (0, .46)]
    return {
        'A': (1, [[(0, 0), (0, 1 - d), (c, 1), (1 - c, 1), (1, 1 - d), (1, 0)], [(0, .4), (1, .4)]]),
        'B': (1, [[(0, 0), (0, 1), (1 - c, 1), (1, 1 - d * .8), (1, .5 + d * .7), (1 - c * .7, .5), (1, .5 - d * .7), (1, d * .8), (1 - c, 0), (0, 0)], [(0, .5), (1 - c * .7, .5)]]),
        'C': (1, [[(1, 1 - d), (1 - c, 1), (c, 1), (0, 1 - d), (0, d), (c, 0), (1 - c, 0), (1, d)]]),
        'D': (1, [[(0, 0), (0, 1), (1 - c, 1), (1, 1 - d), (1, d), (1 - c, 0), (0, 0)]]),
        'Y': (1.05, [[(0, 1), (.5, .46), (1, 1)], [(.5, .46), (.5, 0)]]),
        'E': (.9, [[(1, 0), (0, 0), (0, 1), (1, 1)], [(0, .5), (.85, .5)]]),
        'F': (.88, [[(0, 0), (0, 1), (1, 1)], [(0, .48), (.85, .48)]]),
        'G': (1, [[(1, 1 - d), (1 - c, 1), (c, 1), (0, 1 - d), (0, d), (c, 0), (1 - c, 0), (1, d), (1, .46), (.55, .46)]]),
        'H': (1, [[(0, 0), (0, 1)], [(1, 0), (1, 1)], [(0, .5), (1, .5)]]),
        'I': (.02, [[(.5, 0), (.5, 1)]]),
        'K': (1, [[(0, 0), (0, 1)], [(1, 1), (.18, .5), (1, 0)]]),
        'L': (.85, [[(0, 1), (0, 0), (1, 0)]]),
        'M': (1.3, [[(0, 0), (0, 1), (.5, .35), (1, 1), (1, 0)]]),
        'N': (1.05, [[(0, 0), (0, 1), (1, 0), (1, 1)]]),
        'O': (1, [O]), '0': (.95, [O]),
        'P': (1, [P]),
        'R': (1, [P, [(.45, .46), (1, 0)]]),
        'S': (.98, [[(1, 1 - d), (1 - c, 1), (c, 1), (0, 1 - d), (0, .5 + d * .55), (c, .5), (1 - c, .5), (1, .5 - d * .55), (1, d), (1 - c, 0), (c, 0), (0, d)]]),
        'T': (1, [[(0, 1), (1, 1)], [(.5, 1), (.5, 0)]]),
        'U': (1, [[(0, 1), (0, d), (c, 0), (1 - c, 0), (1, d), (1, 1)]]),
        'V': (1.1, [[(0, 1), (.5, 0), (1, 1)]]),
        '1': (.4, [[(0, .78), (.8, 1), (.8, 0)]]),
        ':': (.02, [[(.5, .18), (.5, .32)], [(.5, .68), (.5, .82)]]),
    }


GLYPHS = _g()


def foot(height=.35, dark=.62, y0=0.):
    """Grime and shade towards the ground."""
    def f(p, n, m):
        t = max(0, min(1, (p[1] - y0) / height)); return dark + (1 - dark) * t ** .7
    return f


def under(k=.78):
    """Faces looking down are in their own shade."""
    return lambda p, n, m: 1 - (1 - k) * max(0, -n[1])


def mottle(amount=.12, f=2.0):
    return lambda p, n, m: 1 - amount + 2 * amount * noise(p, f)
