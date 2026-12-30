"""What Bikar's animals are sculpted with (animals.py runs it, in Blender: numpy, openvdb, its decimater and BVH).

An animal is a solid field (rounded tubes and blobs run together smoothly, `Sculpt`) or an adapted model's own mesh
(`source`, its OBJ in source/animals), plus pieces laid on it (eyes, ears, horns, feathers, toes: `lathe`,
`tube`, `sheet`, `ball`). `write` makes a level of it: the body decimated to what the pieces leave of its triangles, cut
along the edges of its markings so they stay sharp, coloured by the animal's own function of place, shaded in its
hollows, with smooth normals. App axes throughout: x east, y up, the front at -z; metres; colours sRGB 0-1."""
import bpy, bmesh, os, math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import sources
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.abspath(HERE + '/../../..')
OUT = os.environ.get('ANIMALS_OUT', ROOT + '/Content/Base/models/animals')
A = lambda *v: np.array(v, float)
def rgb(h): return np.array([int(h[i:i+2], 16)/255 for i in (1, 3, 5)])
def smooth(a, b, x): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
def mix(a, b, t): t = np.asarray(t)[..., None]; return a*(1-t) + b*t
def unit(v): return v/np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)
def _h(i, s): n = np.sin(i @ np.array([127.1, 311.7, 74.7]) + s*19.19)*43758.5453; return n - np.floor(n)
def noise(P, f, s=0):
    """Value noise, -1 to 1, `f` cells a metre."""
    q = P*f; i = np.floor(q); u = q-i; u = u*u*(3-2*u); r = 0
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                w = (u[:, 0] if a else 1-u[:, 0])*(u[:, 1] if b else 1-u[:, 1])*(u[:, 2] if c else 1-u[:, 2]); r = r + w*_h(i + np.array([a, b, c]), s)
    return r*2-1
def fbm(P, f, s=0, o=3): return sum(noise(P, f*2**i, s+i)/2**i for i in range(o))/1.75
def spline(K, n):
    """Catmull-Rom through the rows of K, n steps a span."""
    K = np.asarray(K, float); P = np.vstack([2*K[0]-K[1], K, 2*K[-1]-K[-2]]); r = []
    for i in range(1, len(P)-2):
        for j in range(n):
            t = j/n; a, b, c, d = P[i-1:i+3]; r.append(.5*(2*b+(c-a)*t+(2*a-5*b+4*c-d)*t*t+(3*b-a-3*c+d)*t**3))
    return np.array(r+[K[-1]])
def rot(ax, deg):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    return np.array({'x': [[1, 0, 0], [0, c, -s], [0, s, c]], 'y': [[c, 0, s], [0, 1, 0], [-s, 0, c]], 'z': [[c, -s, 0], [s, c, 0], [0, 0, 1]]}[ax], float)

# ---- the field
class Sculpt:
    def __init__(s, flat=False): s.ops = []; s.flat = flat; s.rough = None   # flat: nothing below y 0
    def tube(s, K, k=.02, pair=False, n=4, side=(1, 0, 0), op='add'):
        """K rows: x y z w [h]: half its width (along `side`) and half its depth. pair: the other side's too."""
        K = [list(r) + ([r[3]] if len(r) == 4 else []) for r in K]; Q = spline(K, n) if len(K) > 2 else np.array(K, float); Q[:, 3:] = np.maximum(Q[:, 3:], .0008)
        r = Q[:, 3:].max(); lo, hi = Q[:, :3].min(0)-r, Q[:, :3].max(0)+r; s.ops.append((op, k, pair, lo, hi, ('t', Q, np.array(side, float)))); return s
    def trunk(s, K, k=.02, n=4):
        """K rows: z, top, bottom, half width: a body or head seen from the side."""
        return s.tube([(0, (t+b)/2, z, w, (t-b)/2) for z, t, b, w in K], k, n=n)
    def blob(s, c, r, k=.02, pair=False, R=None, op='add'):
        c = np.array(c, float); r = np.array(r if np.ndim(r) else [r]*3, float); m = r.max(); s.ops.append((op, k, pair, c-m, c+m, ('b', c, r, R))); return s
    def cut(s, *a, **k): return s.blob(*a, op='cut', **k)
    @staticmethod
    def _d(g, P):
        if g[0] == 'b':
            q = P-g[1]; q = q @ g[3] if g[3] is not None else q; k0 = np.linalg.norm(q/g[2], axis=1); k1 = np.linalg.norm(q/g[2]**2, axis=1)
            return np.where(k0 < 1e-6, -g[2].min(), k0*(k0-1)/np.maximum(k1, 1e-9))
        Q, S0 = g[1], g[2]; best = np.full(len(P), 9.)
        for a, b in zip(Q[:-1], Q[1:]):
            T = b[:3]-a[:3]; L = np.linalg.norm(T)
            if L < 1e-9: continue
            T = T/L; S = S0-(S0@T)*T; S = S/np.linalg.norm(S); U = np.cross(T, S); v = P-a[:3]; t = v@T; u = np.clip(t/L, 0, 1); e = t-u*L
            w = a[3]+(b[3]-a[3])*u; h = a[4]+(b[4]-a[4])*u; m = np.minimum(w, h); x, y = v@S, v@U
            k0 = np.sqrt((x/w)**2+(y/h)**2+(e/m)**2); k1 = np.sqrt((x/w**2)**2+(y/h**2)**2+(e/m**2)**2)
            best = np.minimum(best, np.where(k0 < 1e-6, -m, k0*(k0-1)/np.maximum(k1, 1e-9)))
        return best
    def __call__(s, P):
        P = np.asarray(P, float); d = np.full(len(P), 9.); F = P.copy(); F[:, 0] = np.abs(F[:, 0])
        for op, k, pair, lo, hi, g in s.ops:
            X = F if pair else P; pad = 2.2*k+.3*(g[1][:, 3:].max() if g[0] == 't' else g[2].max())+.004; i = np.nonzero(np.all((X > lo-pad) & (X < hi+pad), axis=1))[0]
            if not len(i): continue
            e = s._d(g, X[i]); o = d[i]
            if op == 'add': h = np.maximum(k-np.abs(o-e), 0)/k; d[i] = np.minimum(o, e)-h*h*k/4
            else: h = np.maximum(k-np.abs(o+e), 0)/k; d[i] = np.maximum(o, -e)+h*h*k/4
        if s.rough: i = np.nonzero(d < .06)[0]; d[i] -= s.rough(P[i])          # wool, tufts
        return np.maximum(d, -P[:, 1]) if s.flat else d
    def turned(s, f, R):
        """All of it moved: f its points' new places, R the turn."""
        o = []
        for op, k, pair, lo, hi, g in s.ops:
            if g[0] == 'b': c = f(g[1][None])[0]; m = g[2].max(); o.append((op, k, pair, c-m, c+m, ('b', c, g[2], R if g[3] is None else R@g[3])))
            else: Q = g[1].copy(); Q[:, :3] = f(Q[:, :3]); m = Q[:, 3:].max(); o.append((op, k, pair, Q[:, :3].min(0)-m, Q[:, :3].max(0)+m, ('t', Q, R@g[2])))
        s.ops = o; return s
    def grad(s, P, e=.0015):
        return unit(np.stack([s(P+np.eye(3)[i]*e)-s(P-np.eye(3)[i]*e) for i in range(3)], 1))
    def mesh(s, cell):
        import openvdb as vdb
        lo = np.min([np.minimum(o[3], o[3]*[-1, 1, 1] if o[2] else o[3]) for o in s.ops if o[0] == 'add'], 0); hi = np.max([o[4] for o in s.ops if o[0] == 'add'], 0)
        if any(o[2] for o in s.ops): m = max(abs(lo[0]), abs(hi[0])); m = max(m, max(o[4][0] for o in s.ops if o[2])); lo[0], hi[0] = -m, m
        lo, hi = lo-4*cell, hi+4*cell; B = 4; N = np.ceil((hi-lo)/cell/B).astype(int)
        G = np.stack(np.meshgrid(*[np.arange(n) for n in N], indexing='ij'), -1).reshape(-1, 3); D = s(lo+(G*B+(B-1)/2)*cell)
        V = np.repeat(np.repeat(np.repeat(D.reshape(N), B, 0), B, 1), B, 2).astype('f4'); near = G[np.abs(D) < cell*B*1.6]
        O = np.stack(np.meshgrid(*[np.arange(B)]*3, indexing='ij'), -1).reshape(-1, 3); I = (near[:, None]*B+O).reshape(-1, 3)
        V[I[:, 0], I[:, 1], I[:, 2]] = s(lo+I*cell); V = np.clip(V, -3*cell, 3*cell)
        g = vdb.FloatGrid(3*cell); g.copyFromArray(V); p, q = g.convertToQuads(0.); p = lo+np.asarray(p, float)*cell; q = np.asarray(q, int)
        for _ in range(2): n = s.grad(p); p = p-n*np.clip(s(p), -cell, cell)[:, None]
        t = np.vstack([q[:, [0, 1, 2]], q[:, [0, 2, 3]]]); f = np.cross(p[t[:, 1]]-p[t[:, 0]], p[t[:, 2]]-p[t[:, 0]]); 
        if (f*n[t[:, 0]]).sum() < 0: t = t[:, ::-1]
        return biggest(p, t)

def biggest(P, T):
    """The mesh without loose crumbs (bits under 1% of its triangles)."""
    par = np.arange(len(P))
    while True:
        m = par[T].min(1); q = par.copy(); np.minimum.at(q, T.ravel(), np.repeat(m, 3)); q = q[q]
        if (q == par).all(): break
        par = q
    r = par[T[:, 0]]; u, c = np.unique(r, return_counts=True); T = T[np.isin(r, u[c > .01*len(T)])]; k = np.unique(T); m = np.zeros(len(P), int); m[k] = np.arange(len(k)); return P[k], m[T]

# ---- meshes
def source(name):
    """An adapted model (source/animals): points, triangles, colours, its corners welded where they meet."""
    t = sources.text('animals', name)
    V, F = [], []
    for l in t.split('\n'):
        if l.startswith('v '): V.append([float(x) for x in l.split()[1:7]])
        elif l.startswith('f '): i = [int(w.split('/')[0])-1 for w in l.split()[1:]]; F += [(i[0], i[j-1], i[j]) for j in range(2, len(i))]
    V, F = np.array(V), np.array(F); _, a, b = np.unique(np.round(V[:, :3], 4), axis=0, return_index=True, return_inverse=True); b = b.ravel(); C = np.zeros((len(a), 3)); n = np.zeros(len(a))
    np.add.at(C, b, V[:, 3:]); np.add.at(n, b, 1); T = b[F]; T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]; T = T[np.unique(np.sort(T, 1), axis=0, return_index=True)[1]]
    return V[a, :3], T, C/n[:, None], [l for l in t.split('\n')[:6] if l.startswith('# Adapted')]
def mesh(P, T): m = bpy.data.meshes.new('m'); m.from_pydata(P.tolist(), [], T.tolist()); m.update(); return m
def read(m):
    m.calc_loop_triangles(); P = np.empty(len(m.vertices)*3); m.vertices.foreach_get('co', P); T = np.empty(len(m.loop_triangles)*3, int); m.loop_triangles.foreach_get('vertices', T); return P.reshape(-1, 3), T.reshape(-1, 3)
def modified(P, T, kind, **k):
    m = mesh(P, T); o = bpy.data.objects.new('o', m); bpy.context.scene.collection.objects.link(o); d = o.modifiers.new('d', kind)
    for a, b in k.items(): setattr(d, a, b)
    e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); r = read(e.to_mesh()); r = (r[0].copy(), r[1].copy()); e.to_mesh_clear(); bpy.data.objects.remove(o); bpy.data.meshes.remove(m); return r
def decimate(P, T, n, w=None, s=2.):
    """To n triangles. w (0-1 a point) keeps more where it's higher: those parts are swollen s times while the triangles are chosen."""
    if len(T) <= n: return P, T
    Q = P
    if w is not None: c = P[w > .9*w.max()].mean(0); Q = c+(P-c)*(1+(s-1)*w)[:, None]
    q, t = Q, T
    for _ in range(3):
        if len(t) > n: q, t = modified(q, t, 'DECIMATE', ratio=n/len(t), use_collapse_triangulate=True)
    return (q if w is None else unfold(Skin(Q, T).at(q)(P), q, t, P, T)), t
def unfold(p, q, t, P, T):
    """Corners the swelling sent to the wrong place (a chin's to the chest it swelled into) are put back among their neighbours:
    they stand further from them than they do swollen (q), where all the others come closer."""
    S = Skin(P, T); p = p.copy(); n = np.zeros(len(p))
    for i in range(3): np.add.at(n, t[:, i], 2)
    n = np.maximum(n, 1)[:, None]
    def mean(v):
        a = np.zeros_like(v)
        for i in range(3): np.add.at(a, t[:, i], v[t[:, (i+1) % 3]]+v[t[:, (i+2) % 3]])
        return a/n
    d = np.linalg.norm(q-mean(q), axis=1)
    for _ in range(20):
        a = mean(p); bad = np.linalg.norm(p-a, axis=1) > 1.35*d+.004*np.ptp(P[:, 2])
        if not bad.any(): break
        p[bad] = S.at(a[bad]).c
    return p
def subdivide(P, T, n=1): return modified(P, T, 'SUBSURF', levels=n)
def relax(P, T, n=5, f=.5): return modified(P, T, 'SMOOTH', factor=f, iterations=n)
def normals(P, T):
    f = np.cross(P[T[:, 1]]-P[T[:, 0]], P[T[:, 2]]-P[T[:, 0]]); N = np.zeros_like(P)
    for i in range(3):
        a, b = P[T[:, (i+1) % 3]]-P[T[:, i]], P[T[:, (i+2) % 3]]-P[T[:, i]]; g = np.arccos(np.clip((unit(a)*unit(b)).sum(1), -1, 1)); np.add.at(N, T[:, i], unit(f)*g[:, None])
    return unit(N)
def tree(P, T): return BVHTree.FromPolygons(P.tolist(), T.tolist())
class Skin:
    """Reads a value a corner holds on one mesh (colours, normals) at the nearest place of another."""
    def __init__(s, P, T): s.P, s.T, s.b = P, T, tree(P, T)
    def at(s, Q):
        r = [s.b.find_nearest(Vector(q)) for q in Q]; s.f = np.array([x[2] for x in r]); c = np.array([x[0] for x in r]); a, b, d = (s.P[s.T[s.f, i]] for i in range(3)); u, v, w = b-a, d-a, c-a
        uu, uv, vv, wu, wv = (u*u).sum(1), (u*v).sum(1), (v*v).sum(1), (w*u).sum(1), (w*v).sum(1); D = np.maximum(uu*vv-uv*uv, 1e-18); y = (vv*wu-uv*wv)/D; z = (uu*wv-uv*wu)/D; s.w = np.stack([1-y-z, y, z], 1); s.c = c; return s
    def __call__(s, C): return np.einsum('ij,ijk->ik', s.w, np.asarray(C)[s.T[s.f]])
def cutat(P, T, R, v, snap=.22):
    """Cuts the triangles along v = 0 (a value a point); R a triangle's region, +1 bit where v > 0."""
    v = v.copy(); E = np.vstack([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
    a, b = v[E[:, 0]], v[E[:, 1]]; c = a*b < 0; t = np.where(c, a/np.where(c, a-b, 1), .5); z = np.concatenate([E[c & (t < snap), 0], E[c & (t > 1-snap), 1]]); v[z] = 0
    P = P.tolist(); v = v.tolist(); mid = {}; To, Ro = [], []
    def m(i, j):
        k = (min(i, j), max(i, j))
        if k not in mid: t = v[i]/(v[i]-v[j]); mid[k] = len(P); P.append([P[i][q]+(P[j][q]-P[i][q])*t for q in range(3)])
        return mid[k]
    for t, r in zip(T.tolist(), R.tolist()):
        s = [(v[i] > 0)-(v[i] < 0) for i in t]
        if not (1 in s and -1 in s): To.append(t); Ro.append((r, 1 in s)); continue
        for sg in (1, -1):
            q = []
            for i in range(3):
                j = (i+1) % 3
                if s[i]*sg >= 0: q.append(t[i])
                if s[i]*s[j] < 0: q.append(m(t[i], t[j]))
            for i in range(2, len(q)): To.append([q[0], q[i-1], q[i]]); Ro.append((r, sg > 0))
    return np.array(P), np.array(To), Ro
def refine(P, T, f, band, e, skin, most):
    """Shorter edges (e at most) in the triangles by f = 0, to within band of it, so a marking's border can wander; new corners lie on `skin`."""
    for _ in range(8):
        v = f(P); t = v[T]; near = (t.min(1) < band) & (t.max(1) > -band); E = np.sort(T[:, [[0, 1], [1, 2], [2, 0]]], 2); L = np.linalg.norm(P[E[..., 0]]-P[E[..., 1]], axis=2); long = near[:, None] & (L > e) & (L > .7*L.max(1, keepdims=True))
        if not long.any() or len(T) > most: break
        u, inv = np.unique(E.reshape(-1, 2), axis=0, return_inverse=True); inv = inv.reshape(-1, 3); cut = np.zeros(len(u), bool); cut[inv[long]] = True; id_ = np.full(len(u), -1); id_[cut] = len(P)+np.arange(cut.sum())
        P = np.vstack([P, skin.at(P[u[cut]].mean(1)).c]); out = []
        for q, k in zip(T.tolist(), id_[inv].tolist()):
            n = sum(x >= 0 for x in k)
            if n == 0: out.append(q); continue
            if n == 3: a, b, c = k; out += [[q[0], a, c], [a, q[1], b], [c, b, q[2]], [a, b, c]]; continue
            i = next(i for i in range(3) if (k[i] >= 0 and (n == 1 or k[(i+1) % 3] >= 0))); a, b, c = q[i], q[(i+1) % 3], q[(i+2) % 3]; x, y = k[i], k[(i+1) % 3]
            out += [[a, x, c], [x, b, c]] if n == 1 else [[x, b, y], [a, x, y], [a, y, c]]
        T = np.array(out)
    return P, T
def shade(P, N, b, reach=.25, n=20, floor=0.):
    """How open each point is to the sky and round about, 0-1 (the ground at y 0 counts)."""
    i = np.arange(n)+.5; z = 1-i/n*.97; r = np.sqrt(1-z*z); a = i*2.39996; D = np.stack([r*np.cos(a), r*np.sin(a), z], 1); out = np.empty(len(P))
    for j, (p, m) in enumerate(zip(P, N)):
        t = unit(np.cross(m, [0, 1, 0] if abs(m[1]) < .9 else [1, 0, 0])); s = np.cross(m, t); W = D[:, :1]*t+D[:, 1:2]*s+D[:, 2:]*m; o = Vector(p+m*.004); h = 0
        for w in W: q = b.ray_cast(o, Vector(w), reach); h += 1 if q[0] is None else (q[3]/reach)**.7
        out[j] = h/n
    return out

# ---- pieces: (points, triangles, normals, colours, material)
def ring(P, closed, cols, mat, cap=(True, True), flip=False):
    """Rows of points (rings x round) skinned into a tube."""
    P = np.asarray(P, float); m, n = P.shape[:2]; V = P.reshape(-1, 3); T = []
    for i in range(m-1):
        for j in range(n if closed else n-1):
            a, b, c, d = i*n+j, i*n+(j+1) % n, (i+1)*n+(j+1) % n, (i+1)*n+j; T += [(a, b, c), (a, c, d)]
    if closed:
        for e, y in ((0, cap[0]), (m-1, cap[1])):
            if y: k = [e*n+j for j in range(n)]; T += [(k[0], k[j], k[j-1]) if e == 0 else (k[0], k[j-1], k[j]) for j in range(2, n)]
    T = np.array(T); T = T[:, ::-1] if flip else T; q = V[T]; ok = np.linalg.norm(np.cross(q[:, 1]-q[:, 0], q[:, 2]-q[:, 0]), axis=1) > 2e-9; T = T[ok]
    C = np.asarray(cols, float); C = np.tile(C, (len(V), 1)) if C.ndim == 1 else np.repeat(C, n, 0) if len(C) == m else C; return clean((V, T, normals(V, T), C, mat))
def clean(p):
    V, T, N, C, mat = p; k = np.unique(T); m = np.zeros(len(V), int); m[k] = np.arange(len(k)); return V[k], m[T], N[k], C[k], mat
def tube(K, cols, mat, n=8, steps=1, side=(1, 0, 0), cap=(True, True), rings=None):
    """K rows x y z w [h]; cols one colour or one a row."""
    K = np.array([list(r)+([r[3]] if len(r) == 4 else []) for r in K], float); C = np.asarray(cols, float); C = np.tile(C, (len(K), 1)) if C.ndim == 1 else C
    if steps > 1 and len(K) > 2: C = np.clip(spline(C, steps), 0, 1); K = spline(K, steps); K[:, 3:] = np.maximum(K[:, 3:], .0002)
    T = unit(np.gradient(K[:, :3], axis=0)); S = np.array(side, float); a = np.arange(n)*2*math.pi/n; R = []
    for k, t in zip(K, T): s = S-(S@t)*t; s = s/np.linalg.norm(s); u = np.cross(t, s); R.append(k[:3]+np.outer(np.cos(a), s)*k[3]+np.outer(np.sin(a), u)*k[4])
    V, F, N, D, m = ring(R, True, C, mat, cap); mid = V.mean(0); f = np.cross(V[F[:, 1]]-V[F[:, 0]], V[F[:, 2]]-V[F[:, 0]])
    if (f*(V[F].mean(1))).sum() < 0: F, N = F[:, ::-1], -N
    return V, F, N, D, m
def ball(c, r, col, mat, n=10, m=6, R=None):
    r = np.array(r if np.ndim(r) else [r]*3, float); t = np.linspace(0, math.pi, m+1)[1:-1]; a = np.arange(n)*2*math.pi/n
    V = np.vstack([[[0, 1, 0]], np.stack([np.outer(np.sin(t), np.cos(a)), np.repeat(np.cos(t)[:, None], n, 1), np.outer(np.sin(t), np.sin(a))], -1).reshape(-1, 3), [[0, -1, 0]]]); T = []; L = len(V)-1; k = len(t)
    for j in range(n):
        q = (j+1) % n; T += [(0, 1+q, 1+j), (L, 1+(k-1)*n+j, 1+(k-1)*n+q)]
        for i in range(k-1): x, y = 1+i*n, 1+(i+1)*n; T += [(x+j, x+q, y+q), (x+j, y+q, y+j)]
    N = unit(V/r); V = V*r
    if R is not None: V, N = V@R.T, N@R.T
    C = np.tile(np.asarray(col, float), (len(V), 1)); return V+np.array(c, float), np.array(T), N, C, mat
def sheet(G, cols, mat, thick=.003, back=None):
    """A thin slab over a grid of points (rows x across): an ear, a feather. cols (rows, across, 3) or one colour; back: its other face's."""
    G = np.asarray(G, float); m, n = G.shape[:2]; V = G.reshape(-1, 3); T = np.array([t for i in range(m-1) for j in range(n-1) for t in ((i*n+j, i*n+j+1, (i+1)*n+j+1), (i*n+j, (i+1)*n+j+1, (i+1)*n+j))]); q = V[T]
    T = T[np.linalg.norm(np.cross(q[:, 1]-q[:, 0], q[:, 2]-q[:, 0]), axis=1) > 2e-9]; N = normals(V, T); C = np.asarray(cols, float); C = np.tile(C, (len(V), 1)) if C.ndim == 1 else C.reshape(-1, 3); B = C if back is None else (np.tile(np.asarray(back, float), (len(V), 1)) if np.ndim(back) == 1 else np.asarray(back).reshape(-1, 3))
    rim = np.zeros((m, n), bool); rim[0] = rim[-1] = True; rim[:, 0] = rim[:, -1] = True; r = rim.ravel(); W = V-N*(thick*np.where(r, .12, 1)+np.where(r, .00025, 0))[:, None]; V = V+N*0
    # front and back share the rim's place, so the slab closes to an edge
    P = np.vstack([V, W]); return clean((P, np.vstack([T, T[:, ::-1]+len(V)]), np.vstack([N, -N]), np.vstack([C, B]), mat))
def mirror(p): V, T, N, C, m = p; s = np.array([-1, 1, 1]); return V*s, T[:, ::-1], N*s, C, m
def both(p): return [p, mirror(p)]
def moved(p, f):
    """A piece with its points put through f (a pose)."""
    V, T, N, C, m = p; W = f(V); return W, T, normals(W, T), C, m
def pose(*joints):
    """A neck lowered: joints from the body outwards, each (pivot, degrees about x, a, b): the turn grows from nothing at point a to
    whole at b, all in the standing animal's place."""
    J = [tuple(np.array(q, float) if np.ndim(q) else q for q in j) for j in joints]
    def f(P):
        P = np.asarray(P, float); W = [smooth(0, 1, ((P-a)@(b-a))/((b-a)@(b-a))) for _, _, a, b in J]; Q = P
        for (piv, deg, _, _), t in list(zip(J, W))[::-1]:
            g = np.radians(deg)*t; c, s = np.cos(g), np.sin(g); q = Q-piv; y, z = q[:, 1], q[:, 2]; Q = np.stack([q[:, 0], y*c-z*s, y*s+z*c], 1)+piv
        return Q
    return f

# ---- a level of a model
def write(name, level, budget, body, pieces, colour, marks=(), mat='coat', surfaces=None, weight=None, pose=None, credit=None, ao=(.55, .25), foot=True, centre=True, cutsnap=.22, fine=None):
    """body: (P, T, normals or None) dense, or a list of them; colour(P, N, on) -> rgb with on[i] whether mark i holds there; marks: functions of
    P (cut where 0). surfaces(P, N, on) -> list of material names a triangle (its middle). pose is laid on after the colours are found."""
    P0, T0, nf = body; np_ = sum(len(p[1]) for p in pieces); want = budget-np_; assert want > 60, f'{name}.{level}: pieces take {np_} of {budget}'
    w = None if weight is None else np.clip(weight(P0), 0, 1); goal = want
    skin = Skin(P0, T0) if fine else None
    e = fine[1][level] if fine else 0
    for _ in range(30):
        P, T = decimate(P0, T0, int(goal), w)
        if fine: P, T = refine(P, T, marks[0], fine[0], e, skin, want*1.6)
        R = np.zeros(len(T), int)
        for i, f in enumerate(marks):
            P, T, o = cutat(P, T, R, f(P), cutsnap); R = np.array([r | (int(b) << i) for r, b in o])
        q = P[T]; ok = np.linalg.norm(np.cross(q[:, 1]-q[:, 0], q[:, 2]-q[:, 0]), axis=1) > 4e-9; T, R = T[ok], R[ok]
        if len(T) <= want: break
        goal = goal*want/len(T)*.985 if not fine else goal-max(20, (len(T)-want)*1.05)
        if fine and goal < want*.5: goal, e = want*.75, e*1.15      # the border would take too much of it: a coarser one
    assert len(T) <= want, (name, level, len(T), want)
    if fine: print('   border edges', round(e, 3))
    N = normals(P, T); N = nf(P, N) if nf else N
    b = tree(np.vstack([P]+[p[0] for p in pieces]), np.vstack([T]+[p[1]+k for p, k in zip(pieces, np.cumsum([len(P)]+[len(p[0]) for p in pieces]))]))
    o = shade(P, N, b, ao[1]*1.); key = T*(1 << len(marks))+R[:, None]; u, inv = np.unique(key, return_inverse=True); inv = inv.reshape(-1, 3); vi, vr = u//(1 << len(marks)), u % (1 << len(marks))
    on = [(vr >> i) & 1 == 1 for i in range(len(marks))]; C = np.clip(colour(P[vi], N[vi], on), 0, 1)*(1-ao[0]*(1-o[vi]))[:, None]; groups = {}
    if surfaces is None: groups[mat] = inv
    else:
        s = np.array(surfaces(P[T].mean(1), N[T].mean(1), [(R >> i) & 1 == 1 for i in range(len(marks))]))
        for x in np.unique(s): groups[str(x)] = inv[s == x]
    out = [(P[vi], N[vi], C, g, m) for m, g in groups.items()]
    for V, F, M, D, m in pieces: h = shade(V, M, b, ao[1]*.5, 12) if not m.startswith('eye') else np.ones(len(V)); out.append((V, M, np.clip(D, 0, 1)*(1-ao[0]*.8*(1-h))[:, None], F, m))
    if pose:
        nb = len(groups); W = [pose(V) for V, *_ in out]; body = np.vstack([out[i][3] for i in range(nb)]); wn = welded(W[0], body) if getattr(pose, 'eased', False) else None
        out = [(w, wn if wn is not None and i < nb else posed(V, M, pose), C, F, m) for i, (w, (V, M, C, F, m)) in enumerate(zip(W, out))]
    if centre:
        X = np.vstack([V[np.unique(F)] for V, M, C, F, m in out]); c = (X[:, 2].min()+X[:, 2].max())/2; out = [(V-[0, 0, c], M, C, F, m) for V, M, C, F, m in out]
    if foot: lo = min(V[np.unique(F), 1].min() for V, M, C, F, m in out); out = [(V-[0, lo, 0], M, C, F, m) for V, M, C, F, m in out]
    save(name, level, out, credit); return out
def eased(g, P, T, where, n=40):
    """The pose g with the folds it makes in the mesh (P, T) smoothed out where `where` (0-1 a point, in the standing place) says."""
    Q = g(P); w = np.clip(where(P), 0, 1)[:, None]*.6; q = Q.copy(); c = np.zeros(len(P)); [np.add.at(c, T[:, i], 2) for i in range(3)]
    for _ in range(n):
        a = np.zeros_like(q)
        for i in range(3): np.add.at(a, T[:, i], q[T[:, (i+1) % 3]]+q[T[:, (i+2) % 3]])
        q = q+(a/np.maximum(c, 1)[:, None]-q)*w
    S = Skin(P, T); d = q-Q
    f = lambda V: g(V)+S.at(V)(d)
    f.eased = True; return f
def welded(V, F):
    _, a, b = np.unique(np.round(V, 5), axis=0, return_index=True, return_inverse=True); b = b.ravel(); return normals(V[a], b[F])[b]
def posed(V, N, f, e=1e-4):
    T = unit(np.cross(N, np.where(np.abs(N[:, 1:2]) < .9, [[0, 1, 0]], [[1, 0, 0]]))); B = np.cross(N, T); o = f(V); return unit(np.cross(f(V+T*e)-o, f(V+B*e)-o))
def lighter(name, level, budget, out, credit=None, mat=None, exact=False, extra=()):
    """A lighter level: the full one's pieces and body decimated together, its colours and normals read from it."""
    out = [o for o in out if o[4] != 'eye' and (o[4] != 'horn' or budget > 200)]; k = np.cumsum([0]+[len(o[0]) for o in out]); P = np.vstack([o[0] for o in out]); T = np.vstack([o[3]+i for o, i in zip(out, k)]); N = np.vstack([o[1] for o in out]); C = np.vstack([o[2] for o in out])
    _, a, b = np.unique(np.round(P, 4), axis=0, return_index=True, return_inverse=True); b = b.ravel(); W = b[T]; W = W[(W[:, 0] != W[:, 1]) & (W[:, 1] != W[:, 2]) & (W[:, 0] != W[:, 2])]; Q, F = decimate(P[a], W, budget-sum(len(x[1]) for x in extra))
    s = Skin(P, T).at(Q); M = unit(s(N)+.6*normals(Q, F)); D = s(C); q = Q[F]; ok = np.linalg.norm(np.cross(q[:, 1]-q[:, 0], q[:, 2]-q[:, 0]), axis=1) > 1e-8; F = F[ok]; F = F[np.unique(np.sort(F, 1), axis=0, return_index=True)[1]]
    if exact:
        while len(F) < budget:      # an edge halved where it's longest, until the count is met
            E = {}
            for i, f in enumerate(F.tolist()):
                for j in range(3): E.setdefault((min(f[j], f[(j+1) % 3]), max(f[j], f[(j+1) % 3])), []).append(i)
            e = max((e for e in E if len(E[e]) <= budget-len(F) and (len(E[e]) == 1 or (budget-len(F)) % 2 == 0)), key=lambda e: np.linalg.norm(Q[e[0]]-Q[e[1]])); k = len(Q); Q, M, D = (np.vstack([X, X[list(e)].mean(0)]) for X in (Q, M, D)); M[k] = unit(M[k]); G = []
            for i, f in enumerate(F.tolist()):
                if i in E[e]: G += [[k if x == e[0] else x for x in f], [k if x == e[1] else x for x in f]]
                else: G.append(f)
            F = np.array(G)
    return save(name, level, [(Q, M, D, F, mat or 'coat')]+[(*x[:1], x[2], x[3], x[1], mat or 'coat') for x in extra], credit)
def make(name, levels, budgets, body, pieces, colour, extra=None, **k):
    """Every level asked for: budgets {'hi': n, '': n, 'far': n...}; the lighter ones are made from the full one."""
    if 'hi' in levels and 'hi' in budgets: write(name, 'hi', budgets['hi'], body, pieces('hi'), colour, **k)
    if set(levels)-{'hi'}:
        o = write(name, '', budgets[''], body, pieces(''), colour, **k)
        for l in ('far', 'mid', 'distant'):
            if l in levels and l in budgets: lighter(name, l, budgets[l], o, k.get('credit'), extra=(extra or {}).get(l, ()))
def save(name, level, out, credit=None):
    n = sum(len(o[3]) for o in out); L = [f'# base:{name}{"." + level if level else ""}: {n} triangles.'] + (credit or ['# Sculpted for Bikar by Tools/models/gen/animals.py.']); v = {}; vn = {}; body = {}; d = 3 if max(np.ptp(o[0], 0).max() for o in out) > 1 and not any(o[4] == 'flutter' for o in out) else 4; seen = {}; g = lambda x, k: ('%.*f' % (k, x)).rstrip('0').rstrip('.') if x else '0'
    for V, M, C, F, m in out:
        a, b = [], []
        for p, c, q in zip(np.round(V, d)+0., np.round(C, 2)+0., np.round(M, 2)+0.):
            k = ' '.join([g(x, d) for x in p]+[g(x, 2) for x in c]); a.append(v.setdefault(k, len(v)+1)); k = ' '.join(g(x, 2) for x in q); b.append(vn.setdefault(k, len(vn)+1))
        G = body.setdefault(m, [])
        for f in F.tolist():
            x, y, z = (np.round(V[i], d) for i in f)
            if np.linalg.norm(np.cross(y-x, z-x)) > 2.2e-9:
                q = [tuple(w+0.) for w in (x, y, z)]; i = q.index(min(q)); q = tuple(q[i:]+q[:i]); o = q[:1]+q[:0:-1]      # a sliver the rounding shut: neither side of it; the same face twice: one of them
                if q in seen: continue
                line = 'f ' + ' '.join(f'{a[i]}//{b[i]}' for i in f)
                if o in seen: H, l = seen.pop(o); H.remove(l); continue
                seen[q] = (G, line); G.append(line)
    L[0] = L[0].replace(f' {n} ', f' {sum(map(len, body.values()))} '); L += ['v '+k for k in v]+['vn '+k for k in vn]
    if 'flutter' in body:      # a bird on the wing: each corner by how far out it is, 0 at the body, 0.97 at the tip
        L += ['vt 0 0 %s' % g( min(max((abs(float(k.split()[0]))-.14)/1.31, 0), 1)*.97, 3) for k in v]; body = {m: ['f '+' '.join('%s/%s/%s' % (a, a, b) for a, b in (w.split('//') for w in g[2:].split())) for g in G] for m, G in body.items()}
    for m, G in body.items(): L += ['usemtl '+m]+G
    os.makedirs(OUT, exist_ok=True); p = f'{OUT}/{name}{"." + level if level else ""}.obj'; open(p, 'w').write('\n'.join(L)+'\n'); print('wrote', os.path.basename(p), sum(map(len, body.values())), flush=True); return sum(map(len, body.values()))
