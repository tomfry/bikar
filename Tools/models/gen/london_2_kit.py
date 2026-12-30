"""The building kit behind London's landmarks in Tools/models/gen/london_2.py (St Paul's, the Tower, the Shard...).

A building is written once, against `lod`: 0 its `.far.obj`, 1 the full version, 2 its `.hi.obj`. Metres, +x east, +y up,
+z south, the front to the north (-z). A plan runs clockwise seen from above (north side west to east first), so walls
face outwards on the left of their direction of travel as the map is seen. The app shades landmarks facet by facet, so
no normals are written: round things are given enough sides instead. Corners carry baked ambient occlusion (`bake`,
which needs Blender's mathutils; without it the model is written unshaded).
"""
import math, os, random, sys
from contextlib import contextmanager
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
LONDON = os.path.join(REPO, 'Content/Maps/london/models')
RICHMOND = os.path.join(REPO, 'Content/Maps/richmond/models')
PI, TAU = math.pi, 2*math.pi
V0 = (0., 0., 0.)


def rgb(h): return h if not isinstance(h, int) else ((h >> 16 & 255)/255, (h >> 8 & 255)/255, (h & 255)/255)
def sh(c, k): return tuple(min(1., max(0., x*k)) for x in rgb(c))
def mix(a, b, t): return tuple(x+(y-x)*t for x, y in zip(rgb(a), rgb(b)))
def sub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def add(a, b): return (a[0]+b[0], a[1]+b[1], a[2]+b[2])
def mul(a, s): return (a[0]*s, a[1]*s, a[2]*s)
def dot(a, b): return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def ln(a): return math.sqrt(dot(a, a))
def unit(a): n = ln(a); return mul(a, 1/n) if n > 1e-12 else V0
def lerp(a, b, t): return tuple(x+(y-x)*t for x, y in zip(a, b))
def cen(ps): return tuple(sum(p[i] for p in ps)/len(ps) for i in range(len(ps[0])))
def newell(p):
    n = [0., 0., 0.]
    for a, b in zip(p, p[1:]+p[:1]): n[0] += (a[1]-b[1])*(a[2]+b[2]); n[1] += (a[2]-b[2])*(a[0]+b[0]); n[2] += (a[0]-b[0])*(a[1]+b[1])
    return tuple(n)


# Plans
def rect(x0, x1, z0, z1): return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
def ring(cx, cz, rx, rz, n, a0=0.): return [(cx+rx*math.cos(a0+TAU*i/n), cz+rz*math.sin(a0+TAU*i/n)) for i in range(n)]
def arc(cx, cz, r, d0, d1, n): return [(cx+r*math.cos(math.radians(d0+(d1-d0)*i/n)), cz+r*math.sin(math.radians(d0+(d1-d0)*i/n))) for i in range(n+1)]
def nrm(a, b):
    dx, dz = b[0]-a[0], b[1]-a[1]; l = math.hypot(dx, dz) or 1
    return (dz/l, -dx/l)
def offset(path, d, closed=True):
    """A plan moved outwards by d, its corners mitred."""
    out = []; n = len(path)
    for i, p in enumerate(path):
        a = path[i-1] if (closed or i) else None; b = path[(i+1) % n] if (closed or i < n-1) else None
        n0 = nrm(a, p) if a and math.dist(a, p) > 1e-6 else None; n1 = nrm(p, b) if b and math.dist(p, b) > 1e-6 else None
        n0 = n0 or n1; n1 = n1 or n0
        k = max(.3, 1+n0[0]*n1[0]+n0[1]*n1[1]); out.append((p[0]+(n0[0]+n1[0])*d/k, p[1]+(n0[1]+n1[1])*d/k))
    return out


class K:
    def __init__(s, name, lod, title, col=0xbdb6a6):
        s.lite = False; s.name, s.lod, s.title, s.col, s.faces, s.xf, s.rnd = name, lod, title, rgb(col), [], [], random.Random(name)
        s.ao = .62; s.q = 2; s.tier = lod; s.notes = []

    @contextmanager
    def at(s, x=0, y=0, z=0, yaw=0, k=1, mx=False, m=None):
        """What's inside stands at x, y, z, turned `yaw` degrees clockwise seen from above, scaled k (mx: mirrored in x)."""
        c, n = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        s.xf.append((x, y, z, c, n, k, mx)); yield s; s.xf.pop()

    def put(s, p):
        for x, y, z, c, n, k, mx in reversed(s.xf):
            a, b, d = p[0]*k*(-1 if mx else 1), p[1]*k, p[2]*k
            p = (x+a*c-d*n, y+b, z+a*n+d*c)
        return p

    def f(s, pts, col=None, mat='portland', look=None, uv=None, ao=True):
        """One flat face, anticlockwise from outside; `look` turns it to face that way."""
        P = []; U = []
        for i, p in enumerate(pts):
            if P and ln(sub(p, P[-1])) < 1e-4: continue
            P.append(tuple(map(float, p))); U.append(uv[i] if uv else None)
        while len(P) > 1 and ln(sub(P[0], P[-1])) < 1e-4: P.pop(); U.pop()
        if len(P) < 3: return
        n = newell(P)
        if ln(n) < 1e-7: return
        if look and dot(n, look) < 0: P.reverse(); U.reverse()
        c = col if col is not None else s.col
        if isinstance(c, list): c = [rgb(q) for q in c]
        else: c = [rgb(c)]*len(P)
        P = [s.put(p) for p in P]
        if sum(1 for x in s.xf if x[6]) % 2: P.reverse(); U.reverse(); c = c[::-1]
        for i in range(0, max(1, len(P)-2), 6):          # faces of at most 8 corners
            idx = [0]+list(range(i+1, min(i+8, len(P))))
            if len(idx) >= 3: s.faces.append((mat, [P[j] for j in idx], [c[j] if j < len(c) else c[0] for j in idx], [U[j] for j in idx] if uv else None, ao))

    def smooth(s, V, F, col=None, mat='carved', crease=68):
        """A sculpted mesh with its normals: each corner's the mean of the faces round it, by angle, leaving out those over
        `crease` degrees from its own, so a fold stays sharp."""
        N = [unit(newell([V[i] for i in f])) for f in F]; by = {}; lim = math.cos(math.radians(crease)); c = rgb(col if col is not None else s.col)
        for j, f in enumerate(F):
            for q, i in enumerate(f):
                a, b = sub(V[f[q-1]], V[i]), sub(V[f[(q+1) % len(f)]], V[i]); d = ln(a)*ln(b); by.setdefault(i, []).append((N[j], math.acos(max(-1, min(1, dot(a, b)/d))) if d > 1e-12 else 0))
        o = s.put((0, 0, 0)); odd = sum(1 for x in s.xf if x[6]) % 2
        for j, f in enumerate(F):
            if ln(newell([V[i] for i in f])) < 1e-9: continue
            P = []
            for i in f:
                m = (0, 0, 0)
                for g, w in by[i]:
                    if dot(g, N[j]) > lim: m = add(m, mul(g, w))
                m = unit(m) if ln(m) > 1e-6 else N[j]
                if dot(m, N[j]) < .51: m = N[j]
                P.append(NP(s.put(V[i]), unit(sub(s.put(m), o))))
            if odd: P.reverse()
            s.faces.append((mat, P, [c]*len(P), None, True))

    # Solids
    def box(s, x0, x1, y0, y1, z0, z1, col=None, mat='portland', skip='b', top=None):
        x0, x1 = min(x0, x1), max(x0, x1); y0, y1 = min(y0, y1), max(y0, y1); z0, z1 = min(z0, z1), max(z0, z1)
        if 't' not in skip: s.f([(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)], top or col, mat)
        if 'b' not in skip: s.f([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], col, mat)
        if 'n' not in skip: s.f([(x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)], col, mat)
        if 's' not in skip: s.f([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], col, mat)
        if 'w' not in skip: s.f([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], col, mat)
        if 'e' not in skip: s.f([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], col, mat)

    def flat(s, plan, y, col=None, mat='portland', down=False):
        """A level face over a plan (ears clipped if it isn't convex)."""
        P = list(plan); look = (0, -1 if down else 1, 0)
        if len(P) <= 8 and convex(P): return s.f([(x, y, z) for x, z in P], col, mat, look)
        for t in ears(P): s.f([(x, y, z) for x, z in t], col, mat, look)

    def prism(s, plan, y0, y1, col=None, mat='portland', top=True, bottom=False, tcol=None, tmat=None):
        for a, b in zip(plan, plan[1:]+plan[:1]): s.f([(a[0], y0, a[1]), (a[0], y1, a[1]), (b[0], y1, b[1]), (b[0], y0, b[1])], col, mat)
        if top: s.flat(plan, y1, tcol or col, tmat or mat)
        if bottom: s.flat(plan, y0, col, mat, True)

    def run(s, path, prof, col=None, mat='portland', closed=True, cap=True, back=0.):
        """A moulding: `prof` [(out, y), ...] from bottom to top swept along a plan, its corners mitred."""
        rs = [(offset(path, d, closed), y) for d, y in prof]; n = len(path)
        for (r0, y0), (r1, y1) in zip(rs, rs[1:]):
            for i in range(n if closed else n-1):
                j = (i+1) % n; s.f([(r0[i][0], y0, r0[i][1]), (r1[i][0], y1, r1[i][1]), (r1[j][0], y1, r1[j][1]), (r0[j][0], y0, r0[j][1])], col, mat)
        if not closed and cap:
            for i, g in ((0, 1), (-1, -1)):
                a, b = (path[0], path[1]) if g > 0 else (path[-1], path[-2]); lk = (a[0]-b[0], 0, a[1]-b[1])
                bk = offset(path, back, closed)[i]; P = [(r[i][0], y, r[i][1]) for r, y in rs]
                for p, q in zip(P, P[1:]): s.f([(bk[0], p[1], bk[1]), p, q, (bk[0], q[1], bk[1])], col, mat, lk)

    def cornice(s, path, y, h, d, col=None, mat='portland', closed=True, dentil=0., brackets=False, top=True, back=-.05):
        """A classical cornice h high, d out, from y up; `dentil` metres between dentils (0 none)."""
        if s.q < 2: dentil *= 1.7
        if s.lod == 0: return s.run(path, [(back, y), (d, y+h*.55), (d, y+h)]+([(back, y+h)] if top else []), col, mat, closed)
        p = [(back, y), (d*.18, y), (d*.18, y+h*.2), (d*.34, y+h*.34), (d*.34, y+h*.5), (d*.86, y+h*.54), (d*.86, y+h*.74), (d, y+h*.94), (d, y+h)]
        s.run(path, p+([(back, y+h*1.02)] if top else []), col, mat, closed)
        if dentil:
            w = dentil*.55; n = len(path); r = offset(path, d*.34, closed)
            for i in range(n if closed else n-1):
                a, b = r[i], r[(i+1) % n]; L = math.dist(a, b); m = int(L/dentil)
                if m < 1: continue
                nx, nz = nrm(a, b); ux, uz = (b[0]-a[0])/L, (b[1]-a[1])/L; e = d*(.42 if brackets else .22)
                for q in range(m):
                    t = (q+.5)*L/m; x, z = a[0]+ux*t, a[1]+uz*t; ya, yb = y+h*(.3 if brackets else .36), y+h*.53
                    A, B = (x-ux*w/2, z-uz*w/2), (x+ux*w/2, z+uz*w/2); C, D = (B[0]+nx*e, B[1]+nz*e), (A[0]+nx*e, A[1]+nz*e)
                    s.f([(D[0], ya, D[1]), (D[0], yb, D[1]), (C[0], yb, C[1]), (C[0], ya, C[1])], col, mat)
                    s.f([(A[0], ya, A[1]), (A[0], yb, A[1]), (D[0], yb, D[1]), (D[0], ya, D[1])], col, mat)
                    s.f([(C[0], ya, C[1]), (C[0], yb, C[1]), (B[0], yb, B[1]), (B[0], ya, B[1])], col, mat)
                    s.f([(A[0], ya, A[1]), (D[0], ya, D[1]), (C[0], ya, C[1]), (B[0], ya, B[1])], col, mat, (0, -1, 0))

    def lathe(s, x, z, prof, n, col=None, mat='portland', a0=None, d0=0, d1=360, cap=False, cols=None, bend=.1):
        """A turned shape: [(radius, y), ...] from the bottom up. `cols`: a colour per ring's band."""
        if s.lod == 0 and len(prof) > 2 and (not cols or bend < .1):        # far off, only the bends that show in the outline
            tol = bend*max(r for r, _ in prof); n = min(n, 5) if tol < .2 else n
            def thin(P):
                if len(P) < 3: return P
                (r0, y0), (r1, y1) = P[0], P[-1]; L = math.hypot(r1-r0, y1-y0) or 1e-9; D = [abs((r-r0)*(y1-y0)-(y-y0)*(r1-r0))/L for r, y in P]; m = max(range(len(P)), key=lambda i: D[i])
                return [P[0], P[-1]] if D[m] < tol else thin(P[:m+1])[:-1]+thin(P[m:])
            prof = thin(list(prof))
        full = d1-d0 >= 360; a0 = (PI/n if a0 is None else a0) if full else 0; m = n if full else n
        A = [math.radians(d0)+a0+math.radians(d1-d0)*i/n for i in range(n+(0 if full else 1))]
        for q, ((r0, y0), (r1, y1)) in enumerate(zip(prof, prof[1:])):
            c = cols[q % len(cols)] if cols else col
            for i in range(m):
                a, b = A[i], A[(i+1) % len(A)]
                s.f([(x+r0*math.cos(a), y0, z+r0*math.sin(a)), (x+r1*math.cos(a), y1, z+r1*math.sin(a)), (x+r1*math.cos(b), y1, z+r1*math.sin(b)), (x+r0*math.cos(b), y0, z+r0*math.sin(b))],
                    c[i % len(c)] if isinstance(c, list) else c, mat)
        if cap and prof[-1][0] > 1e-3: s.flat([(x+prof[-1][0]*math.cos(a), z+prof[-1][0]*math.sin(a)) for a in A], prof[-1][1], col, mat)

    def loft(s, rings, col=None, mat='portland', cap0=False, cap1=False, closed=True):
        """A skin through rings of 3D points."""
        n = len(rings[0]); c0, c1 = cen(rings[0]), cen(rings[-1])
        for g, (a, b) in enumerate(zip(rings, rings[1:])):
            ca = cen(a+b)
            for i in range(n if closed else n-1):
                j = (i+1) % n; q = [a[i], b[i], b[j], a[j]]; s.f(q, col(g, i) if callable(col) else col, mat, sub(cen(q), ca) if closed else None)
        cc = col(0, 0) if callable(col) else col
        if cap0: s.f(rings[0], cc, mat, sub(c0, c1))
        if cap1: s.f(rings[-1], cc, mat, sub(c1, c0))

    def bar(s, a, b, r, n=6, col=None, mat='portland', r1=None, caps=True):
        ax = unit(sub(b, a)); rf = (0, 1, 0) if abs(ax[1]) < .9 else (1, 0, 0); u = unit(cross(ax, rf)); v = cross(ax, u); R = []
        for p, q in ((a, r), (b, r if r1 is None else r1)): R.append([add(p, add(mul(u, q*math.cos(TAU*(i+.5)/n)), mul(v, q*math.sin(TAU*(i+.5)/n)))) for i in range(n)])
        for i in range(n):
            j = (i+1) % n; q = [R[0][i], R[1][i], R[1][j], R[0][j]]; m = add(mul(u, math.cos(TAU*(i+1)/n)), mul(v, math.sin(TAU*(i+1)/n))); s.f(q, col, mat, m)
        if caps:
            s.f(R[0], col, mat, mul(ax, -1))
            if r1 is None or r1 > 1e-3: s.f(R[1], col, mat, ax)

    def beam(s, a, b, w, h, col=None, mat='portland', caps=True, up=(0, 1, 0)):
        ax = unit(sub(b, a)); up = up if abs(dot(ax, up)) < .98 else (1, 0, 0); u = unit(cross(ax, up)); v = cross(u, ax)
        R = [[add(p, add(mul(u, i*w/2), mul(v, j*h/2))) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for p in (a, b)]
        s.loft(R, col, mat, caps, caps)

    def sphere(s, x, y, z, r, n=10, col=None, mat='portland', ry=None):
        m = max(3, n//2); ry = ry or r; s.lathe(x, z, [(r*math.sin(PI*i/m), y-ry*math.cos(PI*i/m)) for i in range(m+1)], n, col, mat)

    # Roofs
    def hip(s, x0, x1, z0, z1, y, rise, hip=0., along='x', col=None, mat='slate-roof', gable=None, gmat='portland', over=0.):
        """A pitched roof (hip: how far in the ridge's ends are drawn; 0 gables)."""
        with s.at(0, 0, 0, 0):
            if along == 'z': T = lambda a, h, b: (b, h, a); X0, X1, Z0, Z1 = z0, z1, x0, x1
            else: T = lambda a, h, b: (a, h, b); X0, X1, Z0, Z1 = x0, x1, z0, z1
            zm = (Z0+Z1)/2; k = rise/((Z1-Z0)/2); yo = y-over*k; r0, r1 = T(X0+hip-(0 if hip else over*0), y+rise, zm), T(X1-hip, y+rise, zm)
            A, B, C, D = T(X0, yo, Z0-over), T(X1, yo, Z0-over), T(X1, yo, Z1+over), T(X0, yo, Z1+over)
            up = lambda q: add(newell_unit(q), (0, 0, 0))
            for q in ([A, r0, r1, B], [D, C, r1, r0]): s.f(q, col, mat, (0, 1, 0))
            for q, lk in (([A, D, r0], T(-1, .2, 0)), ([B, r1, C], T(1, .2, 0))):
                if hip: s.f(q, col, mat, lk)
                else: s.f(q, gable or s.col, gmat, lk)

    # Windows and walls
    PANE = (3.5, 4.5, 28.5, 28.5); GLASS = (5.2, 6.8, 26.8, 26.8); CLEAR = (12.0, 7.4, 15.2, 15.2)
    def cell(s, plain=False):
        while True:
            i, j = s.rnd.randrange(16), s.rnd.randrange(16)
            if not plain or (i*13+j*7+i*j*3) % 31 >= 6: return i, j

    def pane(s, pts, uvs, tint=(.96, .96, .96), part='PANE', look=None, mat='windows', cell=None):
        """A window: `uvs` 0-1 across and down it, laid on one window of the world's window picture (its frame and
        bars, its glass, or a clear bit of glass), so it reflects the sky and may be lit at night."""
        x0, y0, x1, y1 = getattr(s, part); i, j = cell or s.cell(part in ('CLEAR', 'SKY'))
        s.f(pts, tint, mat, look, [((i+(x0+(x1-x0)*u)/32)/16, (j+(y0+(y1-y0)*v)/32)/16) for u, v in uvs])

    def head(s, o, n):
        """An opening's outline from its left spring over its head to the right: [(u, y), ...]."""
        w, y = o['w'], o['y']+o['h']; k = o.get('head', 'flat'); c = o['c']
        if k == 'round': return [(c-w/2*math.cos(PI*i/n), y+w/2*math.sin(PI*i/n)) for i in range(n+1)]
        if k == 'seg':
            r = o.get('rise', w*.18); return [(c-w/2+w*i/n, y+r*(1-(2*i/n-1)**2)) for i in range(n+1)]
        if k == 'point':
            e = o.get('acute', 1.); R = w*e; th = math.acos((R-w/2)/R); m = max(1, n//2); L = [(c-w/2+R-R*math.cos(th*i/m), y+R*math.sin(th*i/m)) for i in range(m+1)]
            return L+[(2*c-u, v) for u, v in reversed(L[:-1])]
        return [(c-w/2, y), (c+w/2, y)]

    def wall(s, a, b, y0, y1, ops=(), col=None, mat='portland', reveal=.35, tint=(.96, .96, .96), seg=None, rcol=None, bays=0.):
        """A wall from plan point a to b (outside on the left hand as you look down the map's -z side), y0 to y1, with a
        row of openings: dicts of c (metres from a), w, y (sill), h (to the spring of its head), head flat/round/point/seg,
        and fill: 'win' (a drawn sash), 'glass', 'dark', 'open' or 'blind'; trim, sill, hood, key, lights, transom."""
        L = math.dist(a, b); ux, uz = (b[0]-a[0])/L, (b[1]-a[1])/L; nx, nz = nrm(a, b); col = col if col is not None else s.col; rcol = rcol or sh(col, .9)
        P = lambda u, y, d=0.: (a[0]+ux*u+nx*d, y, a[1]+uz*u+nz*d); N = (nx, 0, nz); seg = seg or (3 if s.lod == 0 else 4 if s.q < 2 else (6 if s.tier == 2 else 8) if s.lod == 1 else 14)
        def W(u0, u1, ya, yb):
            if u1-u0 < 1e-4 or yb-ya < 1e-4: return
            m = max(1, int((u1-u0)/bays+.5)) if bays and s.lod else 1
            for i in range(m): p, q = u0+(u1-u0)*i/m, u0+(u1-u0)*(i+1)/m; s.f([P(p, ya), P(p, yb), P(q, yb), P(q, ya)], col, mat, N)
        if s.lod == 0:
            W(0, L, y0, y1)
            for o in ops:
                H = s.head(o, 3 if o.get('head', 'flat') != 'flat' else 1); O = [(o['c']-o['w']/2, o['y'])]+H+[(o['c']+o['w']/2, o['y'])]; O = [(u, max(y0, v)) for u, v in O]
                if o.get('fill') == 'blind':
                    if o.get('hood'): s.f([P(u, v, .3) for u, v in O], o.get('dark', s.col), 'carved', N)
                    continue
                gl = o.get('fill', 'win') in ('win', 'glass'); s.fill(o, O, P, .3, N, tint, gl)      # well clear of the wall: a far depth buffer is coarse
            return
        u = 0.
        for o in sorted(ops, key=lambda o: o['c']):
            c, w = o['c'], o['w']; l, r = c-w/2, c+w/2; H = s.head(o, 1 if o.get('head', 'flat') == 'flat' else seg if w < 2.4 or not s.lod else max(seg, min(14, round(w*2.4)))); top = max(v for _, v in H)
            W(u, l, y0, y1); W(l, r, y0, o['y']); u = r
            for (u0, v0), (u1, v1) in zip(H, H[1:]):
                if y1-min(v0, v1) > 1e-4: s.f([P(u0, v0), P(u0, y1), P(u1, y1), P(u1, v1)], col, mat, N)
            O = [(l, o['y'])]+H+[(r, o['y'])]; d = o.get('reveal', reveal); steps = o.get('order', 0) if s.lod else 0
            for (u0, v0), (u1, v1) in zip(O, O[1:]+O[:1]):
                if math.hypot(u1-u0, v1-v0) < 1e-4: continue
                if v0 == v1 == o['y'] and (o.get('sillflush') or o['y'] <= y0+.02): continue
                s.f([P(u0, v0), P(u1, v1), P(u1, v1, -d), P(u0, v0, -d)], rcol, o.get('rmat', mat), (-(v1-v0)*0+(P(c, 0)[0]-P((u0+u1)/2, 0)[0]), (o['y']+top)/2-(v0+v1)/2, P(c, 0)[2]-P((u0+u1)/2, 0)[2]))
            if o.get('fill') != 'open': s.fill(o, O, P, -d, N, tint, o.get('fill', 'win') in ('win', 'glass'))
            s.dress(o, O, H, P, N, col, mat, d)
        W(u, L, y0, y1)

    def fill(s, o, O, P, d, N, tint, glass):
        us = [q[0] for q in O]; vs = [q[1] for q in O]; u0, u1, v0, v1 = min(us), max(us), min(vs), max(vs); H = O[1:-1]
        t = o.get('tint', tint); k = o.get('fill', 'win'); cell = s.cell(k == 'glass'); part = 'PANE' if k == 'win' and s.lod else 'GLASS' if k == 'win' else 'CLEAR'
        nr = o.get('rows', 1) if k == 'win' else 1; nc = o.get('cols', 1) if k == 'win' else 1
        quads = [[O[0], H[0], H[-1], O[-1]]]+[[H[i], H[i+1], H[-1]] for i in range(0, len(H)-2)] if len(H) > 2 else [O]
        if nr*nc > 1 and s.lod and glass:
            quads = quads[1:]; b, tp = O[0][1], H[0][1]
            for i in range(nc):
                for j in range(nr):
                    x0, x1 = u0+(u1-u0)*i/nc, u0+(u1-u0)*(i+1)/nc; y0, y1 = b+(tp-b)*j/nr, b+(tp-b)*(j+1)/nr
                    s.pane([P(x0, y0, d), P(x0, y1, d), P(x1, y1, d), P(x1, y0, d)], [(0, 1), (0, 0), (1, 0), (1, 1)], t, part, N)
        for q in quads:
            pts = [P(u, v, d) for u, v in q]
            if glass: s.pane(pts, [((u-u0)/(u1-u0), (v1-v)/(v1-v0)) for u, v in q], t, part, N, cell=cell)
            else: s.f(pts, o.get('dark', 0x1c1b1a) if k != 'blind' else o.get('dark', s.col), o.get('fmat', 'plain' if k != 'blind' else 'portland'), N)

    def dress(s, o, O, H, P, N, col, mat, d):
        """An opening's dressings: a surround (`trim` metres wide, `proud` out), a sill, a hood, a keystone, mullions."""
        c, w = o['c'], o['w']; l, r = c-w/2, c+w/2; tc = o.get('tcol', sh(col, 1.05)); tm = o.get('tmat', 'carved'); t = o.get('trim', 0); e = o.get('proud', .1); yb = o['y']
        if t:
            I = O; C = (c, (min(v for _, v in H)+yb)/2); Q = []
            for i, (u, v) in enumerate(I):
                if v <= yb+1e-6 or i in (0, len(I)-1): Q.append((l-t if u < c else r+t, v)); continue
                if len(H) == 2: Q.append((l-t if u < c else r+t, v+t)); continue
                a, b = I[max(i-1, 0)], I[min(i+1, len(I)-1)]; tx, ty = b[0]-a[0], b[1]-a[1]; q = math.hypot(tx, ty) or 1; nx, ny = -ty/q, tx/q
                if i == 1: nx, ny = -1, 0
                if i == len(I)-2: nx, ny = 1, 0
                if o.get('head') == 'point' and i == len(I)//2: nx, ny = 0, 1.3
                Q.append((u+nx*t, v+ny*t))
            for i in range(len(I)-1):
                a, b, A, B = I[i], I[i+1], Q[i], Q[i+1]
                s.f([P(*a, e), P(*A, e), P(*B, e), P(*b, e)], tc, tm, N)
                if s.q > 1 and not (o.get('lite') or s.lite): s.f([P(*A, 0), P(*A, e), P(*B, e), P(*B, 0)], tc, tm, sub(P(*lerp(A, B, .5)), P(*C)))
                if s.lod > 1: s.f([P(*a, 0), P(*a, e), P(*b, e), P(*b, 0)], tc, tm, sub(P(*C), P(*lerp(a, b, .5))))
        def bx(u0, u1, v0, v1, d0, d1, c_=None, m_=None, sk=()):
            q = lambda u, v, d: P(u, v, d); c_ = c_ or tc; m_ = m_ or tm; ux = sub(P(1, 0), P(0, 0))
            lite = s.q < 2 or (o.get('lite') or s.lite); s.f([q(u0, v0, d1), q(u0, v1, d1), q(u1, v1, d1), q(u1, v0, d1)], c_, m_, N); s.f([q(u0, v1, d0), q(u1, v1, d0), q(u1, v1, d1), q(u0, v1, d1)], c_, m_, (0, 1, 0))
            if 'b' not in sk: s.f([q(u0, v0, d0), q(u1, v0, d0), q(u1, v0, d1), q(u0, v0, d1)], c_, m_, (0, -1, 0))
            if 's' not in sk and not (lite and d1 < .22): s.f([q(u0, v0, d0), q(u0, v1, d0), q(u0, v1, d1), q(u0, v0, d1)], c_, m_, mul(ux, -1)); s.f([q(u1, v0, d0), q(u1, v1, d0), q(u1, v1, d1), q(u1, v0, d1)], c_, m_, ux)
        g = o.get('sill', 0)
        if g: bx(l-t-g*.3, r+t+g*.3, yb-g, yb, 0, e+g*.6)
        top = max(v for _, v in H)+t; hd = o.get('hood')
        if hd:
            hh, hp = o.get('hoodh', w*.16), e+o.get('hoodd', .28); x0, x1 = l-t-.12*w, r+t+.12*w; yf = top+o.get('frieze', w*.1)
            if yf-top > .02 and s.q > 1 and not (o.get('lite') or s.lite): bx(l-t, r+t, top, yf, 0, e*.8, sk=('b',))
            bx(x0, x1, yf, yf+hh*.45, 0, hp)
            if hd in ('tri', 'arc'):
                A = [(x0, yf+hh*.45)]+([(c, yf+hh*.45+w*.3)] if hd == 'tri' else [(x0+(x1-x0)*i/6, yf+hh*.45+w*.24*(1-(i/3-1)**2)) for i in range(1, 6)])+[(x1, yf+hh*.45)]
                for p, q in zip(A, A[1:]):
                    s.f([P(*p, 0), P(*p, hp), P(*q, hp), P(*q, 0)], tc, tm, (0, 1, 0)); p2, q2 = (p[0], p[1]-hh*.4), (q[0], q[1]-hh*.4)
                    s.f([P(*p2, hp), P(*p, hp), P(*q, hp), P(*q2, hp)], tc, tm, N); s.f([P(*p2, hp), P(*q2, hp), P(*q2, e*.5), P(*p2, e*.5)], sh(tc, .8), tm, (0, -1, 0))
                s.f([P(p[0], p[1]-hh*.2, e*.5) for p in A], sh(tc, .9), tm, N)
            if s.lod and s.q > 1 and o.get('consoles', True):
                for u in (l-t*.6, r+t*.6): bx(u-w*.05, u+w*.05, top-w*.12, yf, 0, hp*.75)
        if o.get('key') and s.lod and (s.q > 1 or o['key'] >= .45): q = o['key']; m = max(v for _, v in H); bx(c-q*.5, c+q*.5, m-.02, m+q*1.7, 0, e+q*.35)
        n = o.get('lights', 1)
        if n > 1 and s.lod:                                 # stone tracery: mullions, and an arched head to each light
            mw = o.get('mullion', .14); sp = H[0][1]; g = -d+.02; f_ = -d+mw*1.4
            def yat(u):
                for p, q in zip(H, H[1:]):
                    if p[0] <= u <= q[0]+1e-6: return p[1]+(q[1]-p[1])*(u-p[0])/max(q[0]-p[0], 1e-6)
                return sp
            for i in range(1, n): u = l+w*i/n; bx(u-mw/2, u+mw/2, yb, yat(u), g, f_, sk=('b', 't'))
            lw = w/n; m = 1 if s.q < 2 else 2 if s.lod == 1 else 4
            for i in range(n):                              # each light's own pointed head: a plate cut to an arch
                x0, x1 = l+lw*i+mw/2, l+lw*(i+1)-mw/2; q = (x1-x0); ys = sp-q*.55; A = [(x0+q*.5*j/m, ys+q*.95*math.sin(PI/2*(j/m)**.8)) for j in range(m+1)]; tp = ys+q*.95+mw
                for p_, q_ in zip(A, A[1:]):
                    for F in (lambda u: u, lambda u: x0+x1-u):
                        hi0, hi1 = min(tp, yat(F(p_[0]))), min(tp, yat(F(q_[0])))
                        s.f([P(F(p_[0]), p_[1], f_), P(F(p_[0]), max(hi0, p_[1]), f_), P(F(q_[0]), max(hi1, q_[1]), f_), P(F(q_[0]), q_[1], f_)], tc, tm, N)
            for yy in o.get('transoms', ()): bx(l, r, yb+(sp-yb)*yy-mw/2, yb+(sp-yb)*yy+mw/2, g, f_, sk=('s',))

    # Classical parts
    def column(s, x, z, y0, h, r, order='corinthian', col=None, mat='carved', n=None, half=None, flutes=None, square=False):
        """A column r in radius at its foot, h high with its base and capital."""
        col = col or s.col; n = n or (6 if s.lod == 0 else 9 if s.q < 2 else 12 if s.lod == 1 else 20); D = r*2; base = D*.5; cap = D*(1.12 if order == 'corinthian' else .5 if order == 'ionic' else .5)
        if s.lod == 0:
            s.lathe(x, z, [(r*1.15, y0), (r, y0+base), (r*.86, y0+h-cap), (r*1.25, y0+h)], n, col, mat); return
        ya, yb = y0+base, y0+h-cap; rt = r*.85
        s.box(x-r*1.38, x+r*1.38, y0, y0+base*.32, z-r*1.38, z+r*1.38, col, mat)
        s.lathe(x, z, [(r*1.32, y0+base*.32), (r*1.36, y0+base*.5), (r*1.16, y0+base*.66), (r*1.2, y0+base*.86), (r, ya)], n, col, mat)
        fl = flutes if flutes is not None else s.lod > 1
        if fl:
            m = 20; A = [TAU*i/(m*2) for i in range(m*2)]
            R = [[(x+q*(1 if i % 2 else .92)*math.cos(a), y, z+q*(1 if i % 2 else .92)*math.sin(a)) for i, a in enumerate(A)] for q, y in ((r, ya), (r*.97, ya+(yb-ya)*.4), (rt, yb))]; s.loft(R, col, mat)
        else: s.lathe(x, z, [(r, ya), (r*.97, ya+(yb-ya)*.4), (rt, yb)], n, col, mat)
        ab = r*1.36
        if order == 'corinthian':
            s.lathe(x, z, [(rt*1.1, yb), (rt*1.1, yb+cap*.05), (rt, yb+cap*.06)], n, col, mat)
            m = 6 if s.q < 2 else 8 if s.lod == 1 else 16
            for y1, y2, q0, q1, a0 in ((.05, .42, 1.02, 1.42, 0), (.34, .74, 1.05, 1.62, .5)):   # two rows of leaves, curling out
                for i in range(m):
                    a = TAU*(i+a0)/m; g = PI/m*.86; e = lambda q, t, y: (x+q*math.cos(t), yb+cap*y, z+q*math.sin(t)); O = (math.cos(a), .2, math.sin(a))
                    s.f([e(rt*q0, a-g, y1), e(rt*(q0+.1), a-g*.9, y2*.86), e(rt*(q0+.1), a+g*.9, y2*.86), e(rt*q0, a+g, y1)], col, mat, O)
                    s.f([e(rt*(q0+.1), a-g*.9, y2*.86), e(rt*q1, a-g*.35, y2), e(rt*q1, a+g*.35, y2), e(rt*(q0+.1), a+g*.9, y2*.86)], sh(col, .92), mat, (math.cos(a)*.3, -1, math.sin(a)*.3))
                    s.f([e(rt*(q0+.1), a-g*.9, y2*.86), e(rt*q1, a-g*.35, y2), e(rt*q1, a+g*.35, y2), e(rt*(q0+.1), a+g*.9, y2*.86)], col, mat, (0, 1, 0))
            s.lathe(x, z, [(rt, yb+cap*.06), (rt*1.04, yb+cap*.6), (rt*1.4, yb+cap*.87)], n, sh(col, .93), mat)
            for i in range(4): a = PI/4+PI/2*i; s.bar((x+math.cos(a)*rt*1.25, yb+cap*.78, z+math.sin(a)*rt*1.25), (x+math.cos(a)*ab*1.22, yb+cap*.84, z+math.sin(a)*ab*1.22), rt*.13, 5, col, mat)
            s.box(x-ab, x+ab, yb+cap*.87, yb+cap, z-ab, z+ab, col, mat, skip='')
        elif order == 'ionic':
            s.lathe(x, z, [(rt, yb), (rt*1.08, yb+cap*.2), (rt*1.2, yb+cap*.62)], n, col, mat); vr = r*.42
            for sx in (-1, 1): s.bar((x+sx*r*1.02, yb+cap*.42, z-r*1.04), (x+sx*r*1.02, yb+cap*.42, z+r*1.04), vr, 10 if s.lod > 1 else 8, col, mat)
            s.box(x-r*1.2, x+r*1.2, yb+cap*.62, yb+cap*.8, z-r*1.0, z+r*1.0, col, mat, skip=''); s.box(x-ab*.95, x+ab*.95, yb+cap*.8, yb+cap, z-ab*.9, z+ab*.9, col, mat, skip='')
        else:
            s.lathe(x, z, [(rt, yb), (rt*1.06, yb+cap*.08), (rt, yb+cap*.12), (rt, yb+cap*.36), (rt*1.12, yb+cap*.4), (rt*1.36, yb+cap*.66)], n, col, mat); s.box(x-ab, x+ab, yb+cap*.66, yb+cap, z-ab, z+ab, col, mat, skip='')

    def pilaster(s, a, b, u, y0, h, w, d=.25, order='corinthian', col=None, mat='carved'):
        """A flat column on the wall a-b, its middle u metres along it."""
        L = math.dist(a, b); ux, uz = (b[0]-a[0])/L, (b[1]-a[1])/L; nx, nz = nrm(a, b); col = col or s.col; N = (nx, 0, nz)
        P = lambda t, e: (a[0]+ux*(u+t)+nx*e, a[1]+uz*(u+t)+nz*e); pl = lambda w_, d_: [P(-w_/2, 0), P(-w_/2, d_), P(w_/2, d_), P(w_/2, 0)]
        def st(w_, d_, ya, yb, top=False, bot=False, w2=None, d2=None):
            p, q = pl(w_, d_), pl(w2 or w_, d2 or d_)
            for i in range(3): s.f([(p[i][0], ya, p[i][1]), (q[i][0], yb, q[i][1]), (q[i+1][0], yb, q[i+1][1]), (p[i+1][0], ya, p[i+1][1])], col, mat, (N if i == 1 else mul((ux, 0, uz), -1 if i == 0 else 1)))
            if top: s.flat(q, yb, col, mat)
            if bot: s.flat(p, ya, col, mat, True)
        cap = w*(1.1 if order == 'corinthian' else .5)
        if s.lod == 0: st(w, d, y0, y0+h); return
        st(w*1.3, d*1.4, y0, y0+w*.18, True); st(w*1.16, d*1.2, y0+w*.18, y0+w*.42, True); st(w, d, y0+w*.42, y0+h-cap)
        if order == 'corinthian':
            st(w*1.04, d*1.1, y0+h-cap, y0+h-cap*.93, True, True); yc = y0+h-cap
            st(w, d, yc+cap*.07, yc+cap*.45, True, False, w*1.18, d*1.5); st(w*1.02, d*1.1, yc+cap*.45, yc+cap*.86, False, False, w*1.32, d*1.9); st(w*1.4, d*2, yc+cap*.86, y0+h, True, True)
        else: st(w*1.05, d*1.15, y0+h-cap, y0+h-cap*.6, False, True, w*1.25, d*1.6); st(w*1.32, d*1.8, y0+h-cap*.6, y0+h, True, True)

    def pediment(s, a, b, y, rise, d, back, col=None, mat='carved', rake=.55, tym=None, dentil=0, tmat='portland', roof='lead-roof', rcol=0x7d858b):
        """A pediment standing on the entablature a-b: raking cornices d out from it, the tympanum set back, and its roof
        running `back` metres behind."""
        L = math.dist(a, b); ux, uz = (b[0]-a[0])/L, (b[1]-a[1])/L; nx, nz = nrm(a, b); col = col or s.col; N = (nx, 0, nz); P = lambda u, v, e=0.: (a[0]+ux*u+nx*e, v, a[1]+uz*u+nz*e)
        s.f([P(0, y), P(L/2, y+rise), P(L, y)], tym or sh(col, .93), tmat, N); k = rise/(L/2); q = math.hypot(1, k)
        for g in (0, 1):
            F = (lambda u: u) if not g else (lambda u: L-u); out = mul((ux, 0, uz), -1 if not g else 1); A0, A1 = -d, L/2; H = lambda u: y+k*max(u, -d)
            pr = [(0, -.02), (d*.35, .1*rake), (d*.35, .4*rake), (d*.85, .5*rake), (d, .85*rake), (d, rake*q)] if s.lod else [(0, 0), (d, rake*.5), (d, rake*q)]
            for (e0, h0), (e1, h1) in zip(pr, pr[1:]): s.f([P(F(A0), H(A0)+h0, e0), P(F(A0), H(A0)+h1, e1), P(F(A1), H(A1)+h1, e1), P(F(A1), H(A1)+h0, e0)], col, mat, (N[0], -.2 if h1 < rake*.6 else .1, N[2]))
            s.f([P(F(A0), H(A0)+rake*q, d), P(F(A0), H(A0)+rake*q, -back), P(F(A1), H(A1)+rake*q, -back), P(F(A1), H(A1)+rake*q, d)], rcol, roof, (0, 1, 0))
            s.f([P(F(A0), H(A0), 0), P(F(A0), H(A0)+rake*q, d), P(F(A0), H(A0)+rake*q, -back), P(F(A0), H(A0), -back)], col, mat, out)
        if dentil and s.lod: pass

    def balustrade(s, path, y, h=1.1, col=None, closed=True, gap=.42, pier=3.2, t=.34, mat='carved', plain=False):
        col = col or s.col; n = len(path)
        for i in range(n if closed else n-1):
            a, b = path[i], path[(i+1) % n]; L = math.dist(a, b)
            if L < .5: continue
            ux, uz = (b[0]-a[0])/L, (b[1]-a[1])/L; yaw = math.degrees(math.atan2(uz, ux)); m = max(1, round(L/pier)); gap = gap*(1 if s.q > 1 or i < 0 else 1.0)
            with s.at(a[0], y, a[1], yaw):
                if s.lod == 0: s.box(0, L, 0, h, -t/2, t/2, col, mat, 'bew'); continue
                s.box(0, L, 0, h*.16, -t/2, t/2, col, mat, 'bew'); s.box(0, L, h*.82, h, -t/2, t/2, col, mat, 'ew')
                for j in range(m+1):
                    if j == m and (closed or i < n-2): continue
                    x = L*j/m; s.box(x-t*.6, x+t*.6, 0, h*1.05, -t*.6, t*.6, col, mat)
                for j in range(m):
                    x0, x1 = L*j/m+t*.6, L*(j+1)/m-t*.6; g = max(1, round((x1-x0)/(gap if s.lod > 1 else gap*(1.35 if s.q > 1 else 1.8))))
                    for q in range(g):
                        x = x0+(x1-x0)*(q+.5)/g; r = gap*.3
                        if s.lod > 1: s.lathe(x, 0, [(r*.75, h*.16), (r, h*.36), (r*.5, h*.62), (r*.8, h*.82)], 6, col, mat)
                        elif plain or s.q < 2: s.lathe(x, 0, [(r*1.2, h*.16), (r*.75, h*.82)], 4, col, mat)
                        else: s.lathe(x, 0, [(r, h*.16), (r*1.05, h*.4), (r*.6, h*.82)], 4, col, mat)

    def crenels(s, path, y, h=1., w=1.2, gap=.8, t=.5, col=None, mat='portland', closed=True, cope=True, walk=None):
        """Battlements round a plan: the wall's outer face is the plan."""
        col = col or s.col; n = len(path)
        for i in range(n if closed else n-1):
            a, b = path[i], path[(i+1) % n]; L = math.dist(a, b)
            if L < .3: continue
            yaw = math.degrees(math.atan2(b[1]-a[1], b[0]-a[0])); m = max(1, round(L/(w+gap)/(1 if s.lod else 2.6))); p = L/m; mw = p*w/(w+gap)
            with s.at(a[0], y, a[1], yaw):
                if s.lod == 0 and L > 12: s.box(0, L, 0, h*.55, 0, t, col, mat); continue     # far off, a parapet
                for j in range(m):
                    x = p*(j+.5); s.box(x-mw/2, x+mw/2, 0, h, 0, t, col, mat)
                    if cope and s.lod > 1: s.box(x-mw/2-.05, x+mw/2+.05, h, h+.1, -.06, t+.06, sh(col, 1.05), 'carved', '')

    def pinnacle(s, x, z, y, h, w, col=None, crockets=True, mat='carved', gilt=None):
        """A Gothic pinnacle: a square shaft with gablets under a spirelet, w wide and h high over y."""
        col = col or s.col; r = w/2; b = h*.36
        if s.lod == 0: s.lathe(x, z, [(r*1.5, y), (0, y+h)], 4, col, mat); return
        s.box(x-r, x+r, y, y+b, z-r, z+r, col, mat, 'bt')
        for i in range(4):
            with s.at(x, y+b, z, 90*i): s.f([(-r*1.12, -r*.2, -r*1.12), (0, r*1.7, -r*1.12), (r*1.12, -r*.2, -r*1.12)], col, mat, (0, 0, -1)); s.f([(-r*1.12, -r*.2, -r*1.12), (0, r*1.7, -r*1.12), (0, r*1.2, 0)], sh(col, .92), mat, (-1, 1, 0)); s.f([(r*1.12, -r*.2, -r*1.12), (0, r*1.7, -r*1.12), (0, r*1.2, 0)], sh(col, .92), mat, (1, 1, 0))
        n = 4 if s.lod == 1 else 8; s.lathe(x, z, [(r*.98*(1.35 if n == 4 else 1), y+b), (r*.16, y+h*.94)], n, col, mat)
        s.lathe(x, z, [(r*.1, y+h*.9), (r*.42, y+h*.945), (0, y+h)], 4 if s.lod == 1 else 6, gilt or col, mat if not gilt else 'plain')
        if crockets and s.lod > 1:
            for j in range(1, 6):
                t = j/6; q = r*(1-t)+r*.16*t; yy = y+b+(h*.58)*t
                for i in range(4): a = PI/4+PI/2*i; s.lathe(x+math.cos(a)*q*1.1, z+math.sin(a)*q*1.1, [(0, yy-r*.12), (r*.17, yy+.0), (0, yy+r*.2)], 4, col, mat)

    def clock(s, x, y, z, r, yaw, t=(10, 9), face=(.95, .93, .86), hand=0x1a1a1c, rim=0xc9a24a, mat='plain', glow=None):
        """A clock's face looking north, turned yaw."""
        n = 12 if s.lod == 0 else 24 if s.lod == 1 else 36
        with s.at(x, y, z, yaw):
            C = lambda q, a, e: (-q*math.sin(a), q*math.cos(a), -e)      # from outside, the viewer's right is -x
            P = [C(r, TAU*i/n, .06) for i in range(n)]
            for i in range(n): s.f([(0, 0, -.06), P[i], P[(i+1) % n]], face, glow or mat, (0, 0, -1), ao=False)
            for i in range(n):
                a, b = TAU*i/n, TAU*(i+1)/n; s.f([C(r, a, .06), C(r, a, .16), C(r, b, .16), C(r, b, .06)], rim, 'plain', (math.sin(a), -math.cos(a), 0)); s.f([C(r, a, .16), C(r*1.09, a, .16), C(r*1.09, b, .16), C(r, b, .16)], rim, 'plain', (0, 0, -1)); s.f([C(r*1.09, a, 0), C(r*1.09, a, .16), C(r*1.09, b, .16), C(r*1.09, b, 0)], rim, 'plain', (-math.sin(a), math.cos(a), 0))
            if s.lod:
                for i in range(12):
                    a = TAU*i/12; g = .035 if i % 3 else .055; s.f([C(r*.74, a-g*.8, .08), C(r*.93, a-g*.8, .08), C(r*.93, a+g*.8, .08), C(r*.74, a+g*.8, .08)], hand, 'plain', (0, 0, -1), ao=False)
            for a, q, w in ((TAU*(t[0] % 12+t[1]/60)/12, .5, .075), (TAU*t[1]/60, .82, .05)):
                d = (-math.sin(a), math.cos(a)); u = (d[1], -d[0]); s.f([(-d[0]*r*.15-u[0]*r*w, -d[1]*r*.15-u[1]*r*w, -.1), (d[0]*r*q-u[0]*r*w*.4, d[1]*r*q-u[1]*r*w*.4, -.1), (d[0]*r*q+u[0]*r*w*.4, d[1]*r*q+u[1]*r*w*.4, -.1), (-d[0]*r*.15+u[0]*r*w, -d[1]*r*.15+u[1]*r*w, -.1)], hand, 'plain', (0, 0, -1), ao=False)

    def steps(s, plan, y0, rise, n, tread, col=None, mat='portland'):
        """Steps down all round a plan, whose top step is the plan itself at y0 + rise."""
        n = n if s.lod else min(n, 2)
        for i in range(n):
            p = offset(plan, tread*(n-1-i)*(1 if s.lod else 1)); ya, yb = y0+rise*i/n, y0+rise*(i+1)/n
            s.run(p, [(0, ya), (0, yb)]+([(-tread, yb)] if i < n-1 else []), col, mat)
        s.flat(plan, y0+rise, col, mat)

    def keep(s, src, mats, dy=None):
        """Faces of a source OBJ (halos, flags, a video screen), kept corner for corner."""
        V, T, m = [], [], ''
        for l in src.splitlines():
            q = l.split()
            if not q: continue
            if q[0] == 'v': V.append(tuple(map(float, q[1:7])))
            elif q[0] == 'vt': T.append(tuple(map(float, q[1:])))
            elif q[0] == 'usemtl': m = q[1]
            elif q[0] == 'f' and (m in mats or m.split('-')[0] in mats):
                ix = [w.split('/') for w in q[1:]]; P = [V[int(w[0])-1] for w in ix]
                s.faces.append((m, [p[:3] for p in P], [p[3:6] or (1, 1, 1) for p in P], [T[int(w[1])-1] for w in ix] if len(ix[0]) > 1 and ix[0][1] else None, False))

    FONT = {'A': 'l r t m', 'B': 'l r t m b', 'C': 'l t b', 'D': 'l td bd rd d1 d2', 'E': 'l t m b', 'F': 'l t m', 'G': 'l t b q', 'H': 'l r m', 'I': 'c', 'L': 'l b', 'M': 'l r m1 m2', 'N': 'l r n', 'O': 'l r t b', 'P': 'l t m p', 'R': 'l t m p y', 'S': 't m b k q', 'T': 't c', 'U': 'l r b', 'V': 'v', 'W': 'w1 w2 w3 w4', 'Y': 'k p m h', 'X': 'x z', 'K': 'l y h2', 'Z': 't b z'}
    def strokes(s, text, h, w=None, bold=.17):
        """Capitals h high, centred, as four-cornered strokes [(x, y) * 4] that read towards +x."""
        w0 = w or h*.62; g = h*bold; gap = w0*.34; WD = [w0*{'W': 1.5, 'M': 1.35, 'I': .5, ' ': .8}.get(c, 1) for c in text]; o = -(sum(WD)+gap*(len(text)-1))/2; out = []
        for ch, w in zip(text, WD):
            T = {'l': (0, 0, g, h), 'r': (w-g, 0, w, h), 't': (0, h-g, w, h), 'b': (0, 0, w, g), 'm': (g, h*.5-g/2, w-g, h*.5+g/2), 'c': (w/2-g/2, 0, w/2+g/2, h), 'p': (w-g, h*.5-g/2, w, h), 'q': (w-g, 0, w, h*.5+g/2), 'k': (0, h*.5-g/2, g, h), 'h': (w/2-g/2, 0, w/2+g/2, h*.5),
                 'td': (g, h-g, w-g, h), 'bd': (g, 0, w-g, g), 'rd': (w-g, g, w, h-g)}
            e_ = g*.5; L = {'x': [((0, h), (w, 0))], 'z': [((w, h), (0, 0))], 'y': [((w*.35, h*.5), (w, 0))], 'h2': [((g, h*.5), (w, h))], 'v': [((e_, h), (w/2, 0)), ((w-e_, h), (w/2, 0))], 'n': [((e_, h), (w-e_, 0))], 'm1': [((e_, h), (w/2, h*.3))], 'm2': [((w-e_, h), (w/2, h*.3))],
                 'w1': [((e_, h), (w*.27, 0))], 'w2': [((w/2, h*.8), (w*.27, 0))], 'w3': [((w/2, h*.8), (w*.73, 0))], 'w4': [((w-e_, h), (w*.73, 0))]}
            for e in s.FONT.get(ch, '').split():
                if e in T: a, b, c, d = T[e]; out.append([(o+a, b), (o+a, d), (o+c, d), (o+c, b)])
                elif e in 'd1d2': f = (lambda y: h-y) if e == 'd1' else (lambda y: y); out.append([(o+w-g, f(0)), (o+w, f(g)), (o+w-g, f(g))])
                else: out += [[(o+a+g*.5, b), (o+a-g*.5, b), (o+c-g*.5, d), (o+c+g*.5, d)] for (a, b), (c, d) in L[e]]
            o += w+gap
        return out
    def words(s, text, x, y, z, h, col, mat='plain', w=None, bold=.17):
        """Capitals h high centred on x, read from the north, in strokes flat on a wall at z."""
        for q in s.strokes(text, h, w, bold): s.f([(x-a, y+b, z) for a, b in q], col, mat, (0, 0, -1), ao=False)

    def courses(s, mat, h=.6, w=1.3, amount=.06, box=None):
        """Cuts a material's upright four-sided faces into courses of stones, each its own shade (before the baking)."""
        if s.lod == 0: return
        out = []
        for F in s.faces:
            m, P, C, U, ao = F
            if m != mat or len(P) != 4 or U or abs(unit(newell(P))[1]) > .3 or max(p[1] for p in P)-min(p[1] for p in P) < h*1.3: out.append(F); continue
            i = min(range(4), key=lambda i: P[i][1]+P[(i+1) % 4][1]); A, B, D, E = P[i], P[(i+1) % 4], P[(i+2) % 4], P[(i+3) % 4]; n = max(1, round(ln(sub(E, A))/h)); q = lambda u, v: lerp(lerp(A, B, u), lerp(E, D, u), v); L = ln(sub(B, A)); m_ = max(1, round(L/w))
            for r in range(n):
                cuts = [0]+[(c+(.5 if r % 2 else 0))/m_ for c in range(0 if r % 2 else 1, m_)]+[1]
                for a, b in zip(cuts, cuts[1:]): t = s.rnd.uniform(1-amount, 1+amount*.6); out.append((m, [q(a, r/n), q(b, r/n), q(b, (r+1)/n), q(a, (r+1)/n)], [sh(C[0], t)]*4, None, ao))
        s.faces = out

    # Ambient occlusion and output
    def bake(s, rays=None, reach=3.2, strength=None, ground=0.):
        try: from mathutils.bvhtree import BVHTree; from mathutils import Vector
        except ImportError: return
        strength = s.ao if strength is None else strength; rays = rays or (10 if s.lod < 2 else 14); skip = {'halo', 'light', 'lamplight', 'flutter', 'water', 'leaves', 'sway', 'screen'}
        V, F = [], []
        for m, P, *_ in s.faces:
            if m.split('-')[0] in skip: continue
            F.append(tuple(range(len(V), len(V)+len(P)))); V += P
        G = 400; k = len(V); V += [(-G, ground, -G), (-G, ground, G), (G, ground, G), (G, ground, -G)]; F.append((k, k+1, k+2, k+3))
        T = BVHTree.FromPolygons(V, F); D = []
        for i in range(rays): t = (i+.5)/rays; a = i*2.399963; q = math.sqrt(t); D.append((q*math.cos(a), q*math.sin(a), math.sqrt(1-t)))
        memo = {}; out = []
        for m, P, C, U, ao in s.faces:
            if not ao or m.split('-')[0] in skip: out.append((m, P, C, U, ao)); continue
            n = unit(newell(P)); c = cen(P); u = unit(cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0))); v = cross(n, u); B = [Vector(add(add(mul(u, d[0]), mul(v, d[1])), mul(n, d[2]))) for d in D]; nc = []
            for p, col in zip(P, C):
                e = sub(c, p); l = ln(e); q = add(add(p, mul(e, min(.7, .22*l)/max(l, 1e-6))), mul(n, .02)); key = tuple(round(x, 2) for x in q+n)
                if key not in memo:
                    o = 0.; Q = Vector(q)
                    for d in B:
                        h = T.ray_cast(Q, d, reach)
                        if h[0] is not None: o += 1-h[3]/reach
                    memo[key] = max(.5, 1-strength*(o/rays)**1.25)
                nc.append(tuple(x*memo[key] for x in col))
            out.append((m, P, nc, U, ao))
        s.faces = out

    def tris(s): return sum(len(f[1])-2 for f in s.faces)

    def write(s, path=None, dy=None, script='london_2.py'):
        path = path or os.path.join(LONDON, s.name+('.far' if s.tier == 0 else '.hi' if s.tier == 2 else '')+'.obj')
        num = lambda x, d: (lambda t: '0' if t in ('-0', '') else t)(f'{x:.{d}f}'.rstrip('0').rstrip('.'))
        vi, ti, ni, vl, tl, nl, by, seen, n = {}, {}, {}, [], [], [], {}, set(), 0
        # A map is 128 MB at most: a building over 30 m is written to the centimetre, and colours in steps of a fiftieth.
        Q = [p for f in s.faces for p in f[1]]; big = min(max(p[a] for p in Q)-min(p[a] for p in Q) for a in (0, 2)) > 30; dp = 2 if big else 3
        for m, P, C, U, _ in s.faces:
            H = [p.n for p in P] if all(isinstance(p, NP) for p in P) else None
            if dy: P = [(p[0], p[1]+dy(p[0], p[2]), p[2]) for p in P]
            for t in range(1, len(P)-1) if len(P) > 4 or not planar(P) else (None,):
                ix = range(len(P)) if t is None else (0, t, t+1); ids = []; ps = []
                if H:                                         # as rounded: a sliver may have turned from its normals
                    fn = unit(newell([[round(x, dp) for x in P[i]] for i in ix])) if ln(newell([[round(x, dp) for x in P[i]] for i in ix])) > 1e-7 else None; G = [h if not fn or m.split('-')[0] in ('sway', 'leaves') or dot(h, fn) > .52 else fn for h in H]
                for i in ix:
                    p, c = P[i], C[i]; k = (*(num(x, dp) for x in p), *(num(round(x*50)/50, 2) for x in c)); ps.append(k[:3])
                    if k not in vi: vi[k] = len(vi)+1; vl.append('v '+' '.join(k))
                    if U and U[i]:
                        q = tuple(num(x, 4) for x in U[i])
                        if q not in ti: ti[q] = len(ti)+1; tl.append('vt '+' '.join(q))
                        w = f'{vi[k]}/{ti[q]}'
                    else: w = str(vi[k])+('/' if H else '')
                    if H:
                        la = round(math.asin(max(-1, min(1, G[i][1])))/.05)*.05; w_ = .05/max(.05, math.cos(la)); lo = round(math.atan2(G[i][2], G[i][0])/w_)*w_   # to 3 degrees, so many share a line
                        q = tuple(num(x, 2) for x in (math.cos(la)*math.cos(lo), math.sin(la), math.cos(la)*math.sin(lo)))
                        if q not in ni: ni[q] = len(ni)+1; nl.append('vn '+' '.join(q))
                        w += f'/{ni[q]}'
                    ids.append(w)
                W = [tuple(map(float, k)) for k in ps]
                if m.split('-')[0] != 'halo':
                    if len(set(ps)) < len(ps):
                        keepi = [i for i, k in enumerate(ps) if k not in ps[:i]]; ps, ids, W = [ps[i] for i in keepi], [ids[i] for i in keepi], [W[i] for i in keepi]
                    if len(ps) < 3 or ln(newell(W)) < 2e-5 or any(ln(cross(sub(W[i], W[0]), sub(W[i+1], W[0]))) < 1e-5 for i in range(1, len(W)-1)):
                        if len(ps) == 4 and ln(newell(W)) > 2e-5:       # a quad with a flat corner: start it elsewhere
                            ps, ids, W = ps[1:]+ps[:1], ids[1:]+ids[:1], W[1:]+W[:1]
                            if any(ln(cross(sub(W[i], W[0]), sub(W[i+1], W[0]))) < 1e-5 for i in (1, 2)): continue
                        else: continue
                key = frozenset(ps)
                if key in seen and m.split('-')[0] not in ('halo', 'flutter'): continue
                seen.add(key); by.setdefault(m, []).append('f '+' '.join(ids)); n += len(ids)-2
        head = [f'# {s.title}: {n} triangles.', f'# Written by Tools/models/gen/{script}: sRGB vertex colours; its materials are in the folder\'s materials.json.']+['# '+x for x in s.notes]
        with open(path+'.tmp', 'w') as fh: fh.write('\n'.join(head+vl+tl+nl+[x for m, L in by.items() for x in ['usemtl '+m]+L])+'\n')
        os.replace(path+'.tmp', path); ys = [p for f in s.faces for p in f[1]]
        print(f'{os.path.basename(path)}: {n} tris, {os.path.getsize(path)//1024} KB', *(f'{a} {min(p[i] for p in ys):.1f}..{max(p[i] for p in ys):.1f}' for i, a in enumerate('xyz')))
        return n


class NP(tuple):
    """A corner that has a normal, `n`: written as the OBJ's `vn`."""
    def __new__(c, p, n): o = tuple.__new__(c, p); o.n = n; return o


def newell_unit(q): return unit(newell(q))
def planar(P):
    if len(P) < 4: return True
    n = unit(newell(P)); d = dot(n, P[0])
    if any(abs(dot(n, p)-d) > .02 for p in P): return False
    m = len(P)
    return all(dot(cross(sub(P[(i+1) % m], P[i]), sub(P[(i+2) % m], P[(i+1) % m])), n) > -1e-6 for i in range(m))
def convex(P):
    s = [(b[0]-a[0])*(c[1]-b[1])-(b[1]-a[1])*(c[0]-b[0]) for a, b, c in zip(P, P[1:]+P[:1], P[2:]+P[:2])]
    return all(x >= -1e-9 for x in s) or all(x <= 1e-9 for x in s)
def ears(P):
    if sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(P, P[1:]+P[:1])) < 0: P = P[::-1]
    P = [p for i, p in enumerate(P) if math.dist(p, P[i-1]) > 1e-6]; out = []; cr = lambda a, b, c: (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    while len(P) > 3:
        for i in range(len(P)):
            a, b, c = P[i-1], P[i], P[(i+1) % len(P)]
            if cr(a, b, c) > 1e-9 and not any(cr(a, b, q) >= -1e-9 and cr(b, c, q) >= -1e-9 and cr(c, a, q) >= -1e-9 for q in P if q not in (a, b, c)): out.append([a, b, c]); P.pop(i); break
        else: break
    out.append(P[:3]); return out


def original(name):
    """The source model this script starts from (source/london), for the faces kept from it."""
    import sources
    return sources.text('london', name)
