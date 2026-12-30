"""Shared builders for the roadside scenes (Content/Base/models/scenes): a small mesh kit in plain Python, and the
things many scenes have (dry-stone walls, fences, gates, wood stacks, fingerposts, rocks, snow, hay).

    from scene_parts import *
    def farm(s):                            # called once a level; s.lod is 0 (far), 1 (full), 2 (hi)
        s.part('stand-1', (-15, 0, 2))      # an `o` part and its pivot; everything after it is in the part's own frame
        s.box('stone', '#a09683', -.2, .2, -.3, 1, -.2, .2, b=.02)
    build('scene-x', farm)                  # writes scene-x.obj, .hi.obj and .far.obj

Frame: metres, +x east (away from the road), +y up, +z south. Faces run counter-clockwise from outside. A material name
is `timber`, `planks`... with its grain picked by beam() (`-x`, `-z`, `-post`), or any name written as it is.
LOOKS holds the pictures; materials(BUILT) gives the `<model>/<material>` entries they need."""
import math, os, random, re, json
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
OUT = os.path.join(ROOT, 'Content/Base/models/scenes')
pi, sin, cos = math.pi, math.sin, math.cos

# ---- vectors
def add(a, b): return (a[0]+b[0], a[1]+b[1], a[2]+b[2])
def sub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def mul(a, k): return (a[0]*k, a[1]*k, a[2]*k)
def dot(a, b): return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def length(a): return math.sqrt(dot(a, a))
def unit(a):
    l = length(a); return mul(a, 1/l) if l > 1e-12 else (0., 1., 0.)
def lerp(a, b, t): return a+(b-a)*t
def mix(a, b, t): return tuple(x+(y-x)*t for x, y in zip(a, b))
def clamp(x, a=0., b=1.): return a if x < a else b if x > b else x
def rgb(h): return tuple(int(h[i:i+2], 16)/255 for i in (1, 3, 5)) if isinstance(h, str) else h
def newell(P):
    n = [0., 0., 0.]
    for i in range(len(P)):
        a, b = P[i], P[(i+1) % len(P)]
        n[0] += (a[1]-b[1])*(a[2]+b[2]); n[1] += (a[2]-b[2])*(a[0]+b[0]); n[2] += (a[0]-b[0])*(a[1]+b[1])
    return tuple(n)
def _h(x, y, z, s):
    n = (x*374761393 + y*668265263 + z*2147483647 + s*974634777) & 0xffffffff
    n = ((n ^ (n >> 13))*1274126177) & 0xffffffff; return ((n ^ (n >> 16)) & 0xffff)/65535
def noise(p, f=1., s=0):
    """Value noise, -1..1, `f` lumps a metre."""
    x, y, z = p[0]*f, p[1]*f, p[2]*f; i, j, k = math.floor(x), math.floor(y), math.floor(z); u, v, w = x-i, y-j, z-k
    u, v, w = u*u*(3-2*u), v*v*(3-2*v), w*w*(3-2*w); g = lambda a, b, c: _h(i+a, j+b, k+c, s)
    return 2*lerp(lerp(lerp(g(0,0,0), g(1,0,0), u), lerp(g(0,1,0), g(1,1,0), u), v), lerp(lerp(g(0,0,1), g(1,0,1), u), lerp(g(0,1,1), g(1,1,1), u), v), w)-1

# ---- 3 x 4 frames
ID = ((1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0))   # columns, then the origin
def ap(m, p): return tuple(m[0][i]*p[0]+m[1][i]*p[1]+m[2][i]*p[2]+m[3][i] for i in range(3))
def av(m, p): return tuple(m[0][i]*p[0]+m[1][i]*p[1]+m[2][i]*p[2] for i in range(3))
def compose(a, b): return (av(a, b[0]), av(a, b[1]), av(a, b[2]), ap(a, b[3]))
def frame(at=(0, 0, 0), yaw=0, pitch=0, roll=0, scale=1):
    """yaw: degrees clockwise from north, as props.json's. pitch: nose (-z) up. roll: about z."""
    y, p, r = (math.radians(-yaw), math.radians(pitch), math.radians(roll)); cy, sy, cp, sp, cr, sr = cos(y), sin(y), cos(p), sin(p), cos(r), sin(r)
    Y = ((cy, 0, -sy), (0, 1, 0), (sy, 0, cy), (0, 0, 0)); X = ((1, 0, 0), (0, cp, sp), (0, -sp, cp), (0, 0, 0)); Z = ((cr, sr, 0), (-sr, cr, 0), (0, 0, 1), (0, 0, 0))
    m = compose(compose(Y, X), Z); return (mul(m[0], scale), mul(m[1], scale), mul(m[2], scale), tuple(at))
def along(p0, p1, side=None):
    """A frame at p0 with +y towards p1; +x near `side`."""
    y = unit(sub(p1, p0)); s = side or ((1, 0, 0) if abs(y[0]) < .9 else (0, 0, 1)); z = unit(cross(s, y)); x = cross(y, z); return (x, y, z, tuple(p0))

SNOW = '#eef3f8'
LEVEL = ('.far', '', '.hi')
GRAINED = {'timber', 'planks', 'painted-planks', 'logs', 'drape-timber'}
def grain(mat, axis):
    if mat not in GRAINED: return mat
    a = [abs(c) for c in axis]; g = a.index(max(a))
    if mat == 'timber': return ('timber-x', 'timber-post', 'timber-z')[g]
    if mat == 'drape-timber': return ('drape-timber-x', 'drape-timber', 'drape-timber-z')[g]
    return mat + ('-x', '', '-z')[g]

def short(x, d):
    t = ('%.*f' % (d, x)).rstrip('0').rstrip('.'); return '0' if t in ('-0', '') else t

class Scene:
    def __init__(self, name, lod, seed=None):
        self.name, self.lod, self.seed = name, lod, seed or name; self.parts = [['', (0, 0, 0), []]]; self.m = ID; self.stack = []
        self.slim = False       # True: the full version leaves out bevels and roundness too fine to see from the road
        self.mid = self.fine = self.cull = 1.      # a scene's own detail: the full version's and .hi's counts (0-1), and how much its .far leaves out
        self.dust = None; self.foot = .30; self.used = set()
    # -- structure
    def part(self, name, pivot=(0, 0, 0)):
        q = next((q for q in self.parts if q[0] == name), None) or [name, pivot, []]
        if q in self.parts: self.parts.remove(q)
        self.parts.append(q); self.m = ID; self.stack = []
    def main(self): self.part('')
    def push(self, *a, **k):
        """`with s.push((x, y, z), yaw=..)`: a frame inside the current one."""
        self.stack.append(self.m); self.m = compose(self.m, a[0] if a and len(a[0]) == 4 else frame(*a, **k)); return self
    def __enter__(self): return self
    def __exit__(self, *_): self.m = self.stack.pop()
    def R(self, *key): return random.Random(f'{self.seed}|{self.parts[-1][0]}|{key}')
    def n(self, far, full, hi=None):
        hi = full if hi is None else hi
        if self.lod == 0: return far
        a, b, f = (far, full, self.mid) if self.lod == 1 else (full, hi, self.fine); q = a+(b-a)*f if f != 1 else b
        return round(q) if isinstance(a, int) and isinstance(b, int) else q
    # -- faces
    def add(self, polys, mat, col, crease=0, vary=.05, ao=True, tone=None):
        """Faces (lists of points in the current frame). `crease`: smooth across edges under this many degrees.
        `ao`: darker towards the ground and underneath. `tone(p, n, rgb)` recolours a corner."""
        m = self.m; piv = self.parts[-1][1]; col = rgb(col); F = []
        if self.lod == 0 and self.parts[-1][2] and not getattr(self, 'whole', False) and not mat.startswith('glow'):       # far off, nobody misses what's this small, or an underside
            W = [ap(m, p) for P in polys for p in P]
            if not W: return
            E = sorted(max(q[i] for q in W)-min(q[i] for q in W) for i in range(3))
            if E[2] < .24*self.cull or (E[1] < .05*self.cull and E[2] < 1.2*self.cull) or (E[1] < .03 and 'rope' in mat and E[2] < 6): return
            polys = [P for P in polys if not (max(ap(m, p)[1] for p in P) < 1.6 and newell([ap(m, p) for p in P])[1]*(-1 if dot(cross(m[0], m[1]), m[2]) < 0 else 1) < -.95*length(newell([ap(m, p) for p in P])))]
        flip = dot(cross(m[0], m[1]), m[2]) < 0
        for P in polys:
            Q = []
            for p in P:
                q = tuple(round(c, 4)+0. for c in ap(m, p))
                if not Q or q != Q[-1]: Q.append(q)
            if len(Q) > 1 and Q[0] == Q[-1]: Q.pop()
            if len(Q) < 3: continue
            if flip: Q.reverse()
            n = newell(Q); l = length(n)
            if l < 2e-7: continue
            if len(Q) == 4:      # a bent quad: two triangles
                a, b = cross(sub(Q[1], Q[0]), sub(Q[2], Q[0])), cross(sub(Q[2], Q[0]), sub(Q[3], Q[0]))
                if length(a) < 1e-7 or length(b) < 1e-7 or dot(unit(a), unit(b)) < .99999:
                    for T in ((Q[0], Q[1], Q[2]), (Q[0], Q[2], Q[3])):
                        k = newell(T)
                        if length(k) > 1e-7: F.append((T, unit(k), length(k)))
                    continue
            F.append((tuple(Q), unit(n), l))
        if not F: return
        by = {}
        if crease:
            for i, (Q, n, l) in enumerate(F):
                for q in Q: by.setdefault(q, []).append(i)
        cc = cos(math.radians(crease)); out = self.parts[-1][2]; self.used.add(mat); k0 = random.Random(f'{F[0][0]}').uniform(-vary, vary)
        for Q, n, l in F:
            N, C = [], []
            for q in Q:
                nn = n
                if crease:
                    t = (0, 0, 0)
                    for j in by[q]:
                        if dot(F[j][1], n) >= cc: t = add(t, mul(F[j][1], F[j][2]))
                    nn = unit(t)
                k = 1 + k0 + noise(add(q, piv), 1.7, 3)*vary
                if ao:
                    if q[1] < self.foot: k *= lerp(.66, 1, clamp((q[1]+.05)/self.foot))
                    if nn[1] < -.4: k *= .74
                c = tuple(x*k for x in col)
                if self.dust and nn[1] > .35 and ao: c = mix(c, rgb(self.dust[0]), self.dust[1]*clamp((nn[1]-.35)/.5))
                if tone: c = tone(q, nn, c)
                N.append(nn); C.append(tuple(clamp(x) for x in c))
            out.append((mat, Q, N, C))
    # -- shapes
    def box(self, mat, col, x0, x1, y0, y1, z0, z1, b=0, skip='', mats=None, cols=None, taper=0, **k):
        """`b`: a bevel (negative: only in the hi version). `skip`: sides left out (l r d u n s = -x +x -y +y -z +z).
        `mats`, `cols`: other materials by side. `taper`: the top this much narrower each way."""
        if self.lod == 0 or (b < 0 and self.lod < 2) or (self.slim and self.lod == 1 and b < .025): b = 0
        if self.lod == 2 and self.fine <= .2 and abs(b) < .0145: b = 0
        if self.lod == 0 and self.cull > 1:      # far off, the ends of a thin length don't show
            E = sorted([(x1-x0, 'lr'), (y1-y0, 'du'), (z1-z0, 'ns')])
            if E[2][0] > 6*E[1][0] and E[1][0] < .2: skip += E[2][1]
        b = min(abs(b), (x1-x0)/2.05, (y1-y0)/2.05, (z1-z0)/2.05); X, Y, Z = (x0, x1), (y0, y1), (z0, z1)
        I = {'l': (0, 0), 'r': (0, 1), 'd': (1, 0), 'u': (1, 1), 'n': (2, 0), 's': (2, 1)}; off = [[b, b], [b, b], [b, b]]
        for c in skip: a, e = I[c]; off[a][e] = 0
        def P(i, j, l, ax):      # corner (i, j, l) as the face across axis ax has it: set in by the bevel along the others
            r = [X[i], Y[j], Z[l]]
            for a, e in enumerate((i, j, l)):
                if a != ax: r[a] += off[a][e]*(1 if e == 0 else -1)
            if taper and j == 1: cx, cz = (x0+x1)/2, (z0+z1)/2; r[0] = cx+(r[0]-cx)*(1-taper*2/(x1-x0)); r[2] = cz+(r[2]-cz)*(1-taper*2/(z1-z0))
            return tuple(r)
        faces = {'l': [P(0,0,0,0), P(0,0,1,0), P(0,1,1,0), P(0,1,0,0)], 'r': [P(1,0,1,0), P(1,0,0,0), P(1,1,0,0), P(1,1,1,0)],
                 'd': [P(0,0,0,1), P(1,0,0,1), P(1,0,1,1), P(0,0,1,1)], 'u': [P(0,1,1,1), P(1,1,1,1), P(1,1,0,1), P(0,1,0,1)],
                 'n': [P(1,0,0,2), P(0,0,0,2), P(0,1,0,2), P(1,1,0,2)], 's': [P(0,0,1,2), P(1,0,1,2), P(1,1,1,2), P(0,1,1,2)]}
        E = []
        if b:
            cen = ((x0+x1)/2, (y0+y1)/2, (z0+z1)/2)
            def put(F):
                if dot(newell(F), sub(mul(tuple(map(sum, zip(*F))), 1/len(F)), cen)) < 0: F.reverse()
                E.append(F)
            for i in (0, 1):
                for j in (0, 1):
                    if not ('lr'[i] in skip or 'du'[j] in skip): put([P(i,j,0,0), P(i,j,1,0), P(i,j,1,1), P(i,j,0,1)])
                    if not ('lr'[i] in skip or 'ns'[j] in skip): put([P(i,0,j,0), P(i,1,j,0), P(i,1,j,2), P(i,0,j,2)])
                    if not ('du'[i] in skip or 'ns'[j] in skip): put([P(0,i,j,1), P(1,i,j,1), P(1,i,j,2), P(0,i,j,2)])
                    for l in (0, 1):
                        if not ('lr'[i] in skip or 'du'[j] in skip or 'ns'[l] in skip): put([P(i,j,l,0), P(i,j,l,1), P(i,j,l,2)])
        k.setdefault('crease', 50 if b else 0); groups = {}
        for c, f in faces.items():
            if c not in skip: groups.setdefault(((mats or {}).get(c, mat), (cols or {}).get(c, col)), []).append(f)
        groups.setdefault((mat, col), []).extend(E)
        if len(groups) > 1: k['crease'] = 0
        for (mt, cl), f in groups.items(): self.add(f, mt, cl, **k)
    def beam(self, mat, col, p0, p1, w, d=None, b=0, side=None, ends='', **k):
        """A squared length from p0 to p1, `w` across and `d` deep; the grain along it. `ends`: 'd' or 'u' left off."""
        d = d or w; a = sub(p1, p0); g = grain(mat, av(self.m, a))
        with self.push(along(p0, p1, side)): self.box(g, col, -w/2, w/2, 0, length(a), -d/2, d/2, b=b, skip=ends, **k)
    def lathe(self, mat, col, prof, n, crease=40, top=True, bottom=False, wob=None, capcol=None, capmat=None, **k):
        """Round +y: `prof` [(radius, height)...] from the bottom up, seen from outside (downwards: seen from inside).
        `wob(angle, y, r)` moves the radius."""
        A = [2*pi*i/n for i in range(n)]; rings = [[(q*cos(a), y, -q*sin(a)) for a in A for q in [wob(a, y, r) if wob and r > .002 else r]] for r, y in prof]
        F = [[rings[j][i], rings[j][(i+1) % n], rings[j+1][(i+1) % n], rings[j+1][i]] for j in range(len(prof)-1) for i in range(n)]
        self.add(F, mat, col, crease=crease, **k); k.pop('tone', None)
        if top and prof[-1][0] > .002: self.add([rings[-1]], capmat or mat, capcol or col, **k)
        if bottom and prof[0][0] > .002: self.add([list(reversed(rings[0]))], capmat or mat, capcol or col, **k)
    def cyl(self, mat, col, p0, p1, r, r1=None, n=10, caps='du', crease=50, rings=1, wob=None, **k):
        """A round length from p0 to p1 (a log, a pole, a pipe)."""
        a = sub(p1, p0); L = length(a); r1 = r if r1 is None else r1; g = grain(mat, av(self.m, a))
        with self.push(along(p0, p1)): self.lathe(g, col, [(lerp(r, r1, i/rings), L*i/rings) for i in range(rings+1)], n, crease=crease, top='u' in caps, bottom='d' in caps, wob=wob, **k)
    def tube(self, mat, col, pts, r, n=6, caps=True, crease=60, closed=False, **k):
        """A round length bent through points."""
        if self.slim and self.lod == 1 and not isinstance(r, (list, tuple)) and r < .021: n = min(n, 3 if r < .014 else 4)
        N = len(pts); rings = []; side = None
        for i, p in enumerate(pts):
            a = pts[(i-1) % N] if closed or i else p; b = pts[(i+1) % N] if closed or i < N-1 else p; t = unit(sub(b, a))
            if side is None: side = unit(cross(t, (0, 1, 0) if abs(t[1]) < .9 else (1, 0, 0)))
            side = unit(sub(side, mul(t, dot(side, t)))); o = cross(t, side); q = r[i] if isinstance(r, (list, tuple)) else r
            rings.append([add(p, add(mul(side, q*cos(2*pi*j/n)), mul(o, q*sin(2*pi*j/n)))) for j in range(n)])
        F = [[rings[i][j], rings[i][(j+1) % n], rings[(i+1) % N][(j+1) % n], rings[(i+1) % N][j]] for i in range(N if closed else N-1) for j in range(n)]
        if caps and not closed: F += [list(reversed(rings[0])), rings[-1]]
        self.add(F, grain(mat, av(self.m, sub(pts[-1], pts[0]))), col, crease=crease, **k)
    def ring(self, mat, col, R, r, n=20, m=6, **k): self.tube(mat, col, [(R*cos(2*pi*i/n), 0, -R*sin(2*pi*i/n)) for i in range(n)], r, m, closed=True, **k)
    def sheet(self, mat, col, f, nu, nv, thick=0, crease=40, edge=None, **k):
        """A surface f(u, v), 0-1 each way (u x v outward); `thick`: closed behind, along its normals."""
        P = [[f(i/nu, j/nv) for j in range(nv+1)] for i in range(nu+1)]
        self.add([[P[i][j], P[i+1][j], P[i+1][j+1], P[i][j+1]] for i in range(nu) for j in range(nv)], mat, col, crease=crease, **k)
        if thick:
            nr = lambda i, j: unit(cross(sub(P[min(i+1, nu)][j], P[max(i-1, 0)][j]), sub(P[i][min(j+1, nv)], P[i][max(j-1, 0)])))
            Q = [[sub(P[i][j], mul(nr(i, j), thick)) for j in range(nv+1)] for i in range(nu+1)]
            self.add([[Q[i][j], Q[i][j+1], Q[i+1][j+1], Q[i+1][j]] for i in range(nu) for j in range(nv)], mat, col, crease=crease, **k)
            self.add([[P[i][0], Q[i][0], Q[i+1][0], P[i+1][0]] for i in range(nu)] + [[P[i][nv], P[i+1][nv], Q[i+1][nv], Q[i][nv]] for i in range(nu)]
              + [[P[0][j], P[0][j+1], Q[0][j+1], Q[0][j]] for j in range(nv)] + [[P[nu][j], Q[nu][j], Q[nu][j+1], P[nu][j+1]] for j in range(nv)], mat, edge or col, **k)
    def prism(self, mat, col, poly, z0, z1, side=None, scol=None, screase=0, **k):
        """A polygon in x, y (counter-clockwise seen from +z) carried from z0 to z1."""
        n = len(poly); self.add([[(x, y, z1) for x, y in poly], [(x, y, z0) for x, y in reversed(poly)]], mat, col, **k)
        self.add([[(*poly[i], z0), (*poly[(i+1) % n], z0), (*poly[(i+1) % n], z1), (*poly[i], z1)] for i in range(n)], side or mat, scol or col, crease=screase, **k)
    # -- natural things
    def rock(self, mat, col, at, size, seed, sub_=None, cuts=9, flat=None, moss=None, crease=32):
        """A weathered boulder: a ball cut by planes. `size` half-extents; `flat`: its top cut level at this height;
        `moss` (colour, amount) on what faces up."""
        R = random.Random(f'rock{seed}'); V, F = ico(self.n(1, 2, 3) if sub_ is None else min(sub_[self.lod], 2 if self.lod == 2 and self.fine < .7 else 9)); C = []
        for _ in range(cuts): a = R.uniform(0, 2*pi); u = R.uniform(-.35, .95); h = math.sqrt(1-u*u); C.append(((h*cos(a), u, h*sin(a)), R.uniform(.62, .92)))
        P = []
        for v in V:
            v = mul(v, 1+.10*noise(v, 1.6, seed)+(.05*noise(v, 4, seed+1) if self.lod else 0))
            for c, d in C:
                e = dot(v, c)-d
                if e > 0: v = sub(v, mul(c, e*.93))
            p = add(at, (v[0]*size[0], v[1]*size[1], v[2]*size[2]))
            if self.lod == 2: p = add(p, mul(v, .03*noise(p, 6, seed)*min(1, max(size))))
            if flat is not None and p[1] > flat: p = (p[0], flat+(p[1]-flat)*.04, p[2])
            P.append(p)
        def tone(q, n, c):
            w = noise(q, 2.3, seed); c = tuple(x*(1+.12*w) for x in c)
            return mix(c, rgb(moss[0]), clamp((n[1]-.45)*2.2+w*.8)*moss[1]) if moss else c
        self.add([[P[a], P[b], P[c]] for a, b, c in F], mat, col, crease=crease if self.lod else 50, tone=tone)
    def tuft(self, at, h=.25, n=7, seed=0, col='#6f8a3f', mat='grass', spread=.6, w=.012, tip='#a9a860'):
        """Blades of grass (its material is double-sided)."""
        if self.lod == 0: return
        R = random.Random(f'tuft{seed}'); F = []
        for i in range(n*self.lod):
            a = R.uniform(0, 2*pi); l = h*R.uniform(.55, 1.15); o = R.uniform(.15, 1)*spread*l; d = (cos(a), 0, sin(a)); e = (-d[2]*w, 0, d[0]*w)
            b = add(at, mul(d, R.uniform(0, h*.25))); mid = add(b, (d[0]*o*.35, l*.6, d[2]*o*.35)); t = add(b, (d[0]*o, l, d[2]*o))
            F.append([sub(b, e), add(b, e), add(mid, mul(e, .7)), t, sub(mid, mul(e, .7))] if self.lod == 2 else [sub(b, e), add(b, e), t])
        c1 = rgb(tip); y0 = ap(self.m, at)[1]; self.add(F, mat, col, ao=False, tone=lambda q, n, c: mix(tuple(x*.6 for x in c), c1, clamp((q[1]-y0)/h)))
    # -- writing
    def write(self, path, note):
        V, VN, L = {}, {}, []; tris = 0; num = lambda q: (q[0] != '', int((re.findall(r'\d+$', q[0]) or ['0'])[0]), q[0])
        for name, piv, F in sorted(self.parts, key=num):
            if not F: continue
            if name: L += [f'o {name}', '# pivot %g %g %g' % piv]
            by = {}
            for f in F: by.setdefault(f[0], []).append(f)
            for mat, G in by.items():
                L.append('usemtl ' + mat)
                for _, Q, N, C in G:
                    w = []; Q = [tuple(round(x, 3) for x in q) for q in Q]; K = [i for i in range(len(Q)) if Q[i] != Q[i-1]]      # what the rounding shrinks away
                    Q, N, C = [Q[i] for i in K], [N[i] for i in K], [C[i] for i in K]
                    if len(Q) < 3 or length(newell(Q)) < 4e-6: continue
                    m = unit(newell(Q)); N = [n if dot(n, m) > .5 else m for n in N]
                    for q, n, c in zip(Q, N, C):
                        v = ' '.join([short(x, 3) for x in q]+[short(x, 2) for x in c]); a = ' '.join(short(x, 2) for x in n)
                        w.append((v, a))
                    w = [f'{V.setdefault(v, len(V)+1)}//{VN.setdefault(a, len(VN)+1)}' for v, a in w]; tris += len(Q)-2
                    for i in range(1, len(w)-1, 6): L.append('f ' + ' '.join(w[:1]+w[i:i+7]))      # a map's models have faces of 8 corners at most
        head = [f'# {note}: {tris} triangles.', '# Written by Tools/models/gen: change it there.']
        t = path + '.tmp'; open(t, 'w').write('\n'.join(head + ['v '+v for v in V] + ['vn '+v for v in VN] + L) + '\n'); os.replace(t, path); return tris

_ICO = {}
def ico(n):
    if n not in _ICO:
        if n == 0:
            t = (1+5**.5)/2; V = [unit(v) for v in ((-1,t,0),(1,t,0),(-1,-t,0),(1,-t,0),(0,-1,t),(0,1,t),(0,-1,-t),(0,1,-t),(t,0,-1),(t,0,1),(-t,0,-1),(-t,0,1))]
            F = [(0,11,5),(0,5,1),(0,1,7),(0,7,10),(0,10,11),(1,5,9),(5,11,4),(11,10,2),(10,7,6),(7,1,8),(3,9,4),(3,4,2),(3,2,6),(3,6,8),(3,8,9),(4,9,5),(2,4,11),(6,2,10),(8,6,7),(9,8,1)]
        else:
            V, F0 = ico(n-1); V = list(V); M = {}; F = []
            def mid(a, b):
                k = (min(a, b), max(a, b))
                if k not in M: M[k] = len(V); V.append(unit(add(V[a], V[b])))
                return M[k]
            for a, b, c in F0: x, y, z = mid(a, b), mid(b, c), mid(c, a); F += [(a, x, z), (b, y, x), (c, z, y), (x, y, z)]
        _ICO[n] = (V, F)
    return _ICO[n]

# ---- the pictures. (Shared names in materials.json are used as they are when a scene doesn't say otherwise.)
def look(pic, tile, contrast=None, grain=None, bump=None, **k):
    d = {'texture': f'base:{pic}.png', 'project': 'box', 'normal': f'base:{pic}-n.png', 'tile': tile}
    if grain: d['grain'] = grain
    if contrast is not None: d['contrast'] = contrast
    if bump is not None: d['bump'] = bump
    return {**d, **k}
def family(name, pic, tile, contrast=None):
    a, b, c = {'timber': ('-post', '-x', '-z')}.get(name, ('', '-x', '-z'))
    return {name+a: look(pic, tile, contrast), name+b: look(pic, tile, contrast, 'x'), name+c: look(pic, tile, contrast, 'z')}
WEATHERED = {**family('timber', 'timber-weathered', .8), **family('drape-timber', 'timber-weathered', .8)}
DARK_PLANKS = family('planks', 'planks-dark', 2, .8)
WORN = {k: look('painted-metal-worn', 1.5, .4) for k in ('steel', 'iron', 'drape-steel', 'drape-iron', 'painted-metal')}
LOOKS = {   # names that aren't in materials.json: every scene that uses one gets its own entry
    'snow': look('ground-snow', 2, .6), 'grass': {'doubleSided': True}, 'fern': {'doubleSided': True}, 'cloth': look('canvas', .5, .6, doubleSided=True),
    'drape-cloth': look('canvas', .5, .6, doubleSided=True), 'glazing': {'roughness': .12}, 'tyre-rubber': look('rubber', .5), 'hay': look('thatch', .9, .8),
    'soil': look('ground-soil', 2), 'drape-soil': look('ground-soil', 2), 'plate': look('metal-plates', 1.2, .6), 'rope': {'roughness': .95}, 'drape-rope': {'roughness': .95},
    'enamel': {'roughness': .35}, 'chrome': {'roughness': .25}, 'gunite': look('render-rough', 1, .9), 'drape-iron': look('painted-metal', 1.5, .6)}
def materials(built, extra=None):
    """{'<model>/<material>': look} for the models built: `extra` {model: {material: look}} over LOOKS over the shared names."""
    shared = json.load(open(os.path.join(ROOT, 'Content/Base/materials.json')))['materials']; out = {}
    for name, used in sorted(built.items()):
        e = (extra or {}).get(name, {})
        for m in sorted(used):
            l = e.get(m) or LOOKS.get(m)
            if l and shared.get(m) != l: out[f'{name}/{m}'] = l
            elif not l and m not in shared and not re.match(r'glow|water|windows|plain|drape$', m): print('!! no look for', name, m)
        for k in shared:      # an entry for a material the model doesn't have, or that keeps the shared look
            if k.startswith(name+'/') and k not in out: out[k] = None
    return out
BUILT = {}
def build(name, fn, seed=None, note=None, slim=False, tune=None, hi=True, **k):
    r = []
    for l in (0, 1, 2):
        if l == 2 and not hi:      # a version whose detail doesn't show isn't kept
            p = f'{OUT}/{name}{LEVEL[l]}.obj'; os.path.exists(p) and os.remove(p); r.append(0); continue
        s = Scene(name, l, seed); s.slim = slim; vars(s).update(tune or {}); fn(s, **k); r.append(s.write(f'{OUT}/{name}{LEVEL[l]}.obj', note or f'{name} (base:{name})')); BUILT.setdefault(name, set()).update(s.used)
    print(f'{name:28s} far {r[0]:5d}  full {r[1]:6d}  hi {r[2]:6d}'); return r

# ---- things many scenes have. Each is built in the current part's frame.
def wall_stones(s, L, h, t, axis='z', mat='stone', col='#a59b88', cope='granite', seed=0, moss=None, foot=-.3, ends='ab'):
    """A length L of dry-stone wall centred on the pivot, along `axis`: battered sides that bulge, and a row of
    upright cope stones. `t` its thickness at the foot. Ends 'a' (-) and 'b' (+) are closed."""
    R = s.R('wall', seed); ph = R.uniform(0, 99); body = h-.17; nu, nv = s.n(1, 5, 11), s.n(1, 2, 4)
    if s.lod == 0 and s.cull > 1: body = h-.03       # far off, the cope is part of the wall
    def side(sg):       # the side facing sg along the wall's own z
        def f(u, v):
            a = lerp(-L/2, L/2, u); y = lerp(foot, body, v); k = 0 if u in (0, 1) else 1
            o = t/2*(1-.32*clamp(y/body)) + (k*(.022*noise((a+ph, y*1.6, sg*3), 2.2, seed)+(.018*noise((a+ph, y*1.7, sg*5), 6, seed) if s.lod == 2 else 0)) if s.lod else 0)
            return (a, y, sg*o)
        return f
    def tone(q, n, c):
        w = noise(add(q, s.parts[-1][1]), 1.1, 5); c = tuple(x*(1+.10*w) for x in c)
        return mix(c, rgb(moss[0]), clamp(n[1]*1.2+.25+w*.7)*moss[1]) if moss else c
    with s.push((0, 0, 0), yaw=90 if axis == 'z' else 0):
        A, B = side(1), side(-1)
        s.sheet(mat, col, A, nu, nv, crease=50, tone=tone); s.sheet(mat, col, lambda u, v: B(1-u, v), nu, nv, crease=50, tone=tone)
        s.add([[A(0, 1), A(1, 1), B(1, 1), B(0, 1)]], mat, col, tone=tone)
        for e, u in (('a', 0), ('b', 1)):
            if e in ends:
                E = [[B(u, v/nv), A(u, v/nv), A(u, (v+1)/nv), B(u, (v+1)/nv)] for v in range(nv)]
                s.add(E if u == 0 else [list(reversed(q)) for q in E], mat, col, tone=tone)
        w0 = t*.40; x = -L/2      # the cope: stones on edge, leaning a little, each its own height and thickness
        if s.lod == 0:
            if s.cull <= 1: s.box(mat, col, -L/2, L/2, body-.02, h-.02, -w0, w0, skip='d', tone=tone)
            return
        while x < L/2-.02:
            w = min(R.uniform(.17, .38), L/2-x); hh = R.uniform(.12, .21); d = w0*R.uniform(.88, 1.12); c = R.uniform(.86, 1.12)
            if L/2-x-w < .09: w = L/2-x
            with s.push((x+w/2, body-.03, R.uniform(-.015, .015)), roll=R.uniform(-6, 6), yaw=R.uniform(-5, 5)):
                s.box(cope, tuple(clamp(q*c) for q in rgb(col)), -w/2+.004, w/2-.004, 0, hh+.03, -d, d, b=-.022, skip='d', taper=.012, tone=tone)
            x += w

def post(s, mat, col, x, z, w, y0, y1, b=.010, **k):
    """A squared post."""
    s.box(grain(mat, (0, 1, 0)), col, x-w/2, x+w/2, y0, y1, z-w/2, z+w/2, b=b, skip='d', **k)
def round_post(s, mat, col, x, z, r, y0, y1, n=None, capcol='#a08a68', lean=(0, 0), **k):
    """A cleft or peeled round post, a little off round, its sawn top paler."""
    seed = int((x+z)*977) & 1023; w = lambda a, y, q: q*(1+.10*noise((cos(a), y*.7, sin(a)), 1.4, seed))
    s.cyl(mat, col, (x, y0, z), (x+lean[0], y1, z+lean[1]), r*1.06, r*.94, n=n or s.n(4, 8, 14), caps='u', capcol=capcol, wob=w if s.lod else None, rings=s.n(1, 1, 4), **k)
def rail(s, mat, col, p0, p1, w, d, sag=.0, segs=1, b=-.008, **k):
    """A rail between posts, laid at its height over the ground (`drape-<mat>`), in `segs` lengths."""
    P = [mix(p0, p1, i/segs) for i in range(segs+1)]; P = [(p[0], p[1]-sag*4*(i/segs)*(1-i/segs), p[2]) for i, p in enumerate(P)]
    for i in range(segs): s.beam('drape-'+mat, col, P[i], P[i+1], w, d, b=b if segs == 1 else 0, side=(0, 1, 0), ends=('d' if i else '')+('u' if i < segs-1 else ''), ao=False, **k)

def field_gate(s, a, b, h=1.19, y=.18, mat='drape-steel', col='#8f9498', bars=5):
    """A tubular steel field gate between two points (x, z): its frame with rounded corners, bars set closer at the
    foot, uprights and a brace. All drape, so it hangs level with the ground under it."""
    at = lambda u, v: (lerp(a[0], b[0], u), v, lerp(a[1], b[1], u)); n = s.n(3, 6, 10); r = .021; c = .10; e = c/math.dist(a, b); k = dict(ao=False)
    Y = [lerp(y, h, (i/(bars-1))**.86) for i in range(bars)]; T = lambda P, q: s.tube(mat, col, P, r*q, n, caps=False, **k)
    if s.lod == 0:
        for v in Y: T([at(0, v), at(1, v)], 1)
        T([at(0, y), at(0, h)], 1); T([at(1, y), at(1, h)], 1); return
    s.tube(mat, col, [at(e, y), at(1-e, y), at(1-e*.3, y+c*.3), at(1, y+c), at(1, h-c), at(1-e*.3, h-c*.3), at(1-e, h), at(e, h), at(e*.3, h-c*.3), at(0, h-c), at(0, y+c), at(e*.3, y+c*.3)], r*1.15, n, closed=True, **k)
    for v in Y[1:-1]: T([at(.004, v), at(.996, v)], .85)
    for u in (.36, .68): T([at(u, y), at(u, h)], .8)
    T([at(.01, y+.03), at(.36, h-.02)], .8)

def log_pile(s, x0, x1, y0, h, z0, z1, r=.085, col='#80613f', cut='#caa878', seed=0, wood='logs', far='#8a6c48'):
    """Firewood stacked between x0 and x1 up to h, its cut ends facing -z and +z (turn the frame for the other way):
    round and split billets, each its own size."""
    R = random.Random(f'pile{seed}')
    if s.lod == 0: s.box('timber-z', far, x0, x1, y0, y0+h*.98, z0, z1, skip='d'); return
    ax = av(s.m, (0, 0, 1)); y, k = y0+r, 0
    while y < y0+h-r*.4:
        x = x0+r*(1 if k % 2 == 0 else 1.9)
        while x < x1-r*.6:
            q = r*R.uniform(.82, 1.14); c = R.uniform(.82, 1.12); e = R.uniform(-.03, .03); f = R.uniform(.86, 1.1); a0 = R.uniform(0, 2*pi); split = R.random() < .5; j = (R.uniform(-.012, .012), R.uniform(-.01, .01))
            T = ((0, 1.1, 2.3, 4.2) if s.lod == 1 else (0, .5, 1.1, 1.7, 2.3, 4.2)) if split else [2*pi*i/s.n(4, 6, 10) for i in range(s.n(4, 6, 10))]; g = q*1.12 if split else q
            with s.push((x+j[0], y+j[1], 0)):
                s.prism('timber-post', tuple(clamp(v*f) for v in rgb(cut)), [(g*cos(a0+t), g*sin(a0+t)) for t in T], z0+e, z1+e, side=grain(wood, ax), scol=tuple(v*c for v in rgb(col)), vary=.03, screase=35 if split else 65)
            x += q*1.9
        y += r*1.72; k += 1

def signpost(s, mat, col, h, w=.12, y0=-.2, plinth=None, cap='#e8e8e2', capmat=None, finial='pyramid'):
    """A squared fingerpost with chamfered corners and a cap (`finial` 'pyramid' or 'ball'). Its arms are set by the
    ride, so the post stays clear under its cap. `plinth` (material, colour, height, width) boxes its foot."""
    g = grain(mat, (0, 1, 0)); cm = capmat or g; s.box(g, col, -w/2, w/2, y0, h, -w/2, w/2, b=w*.13, skip='du')
    if finial == 'pyramid':
        s.box(cm, cap, -w*.68, w*.68, h, h+.035, -w*.68, w*.68, b=.008); e = w*.6
        a, b, c, d, t = (-e, h+.034, -e), (e, h+.034, -e), (e, h+.034, e), (-e, h+.034, e), (0, h+.16, 0); s.add([[b, a, t], [c, b, t], [d, c, t], [a, d, t]], cm, cap)
    else: s.lathe(cm, cap, [(w*.72, h-.012), (w*.76, h+.015), (w*.66, h+.035), (w*.28, h+.05), (w*.24, h+.065), (w*.40, h+.08), (w*.50, h+.105), (w*.42, h+.135), (w*.2, h+.155), (.001, h+.16)] if s.lod else [(w*.6, h), (w*.5, h+.1), (.001, h+.16)], s.n(5, 12, 20), top=False, bottom=True)
    if plinth: pm, pc, ph, pw = plinth; s.box(pm, pc, -pw/2, pw/2, y0, ph-.05, -pw/2, pw/2, b=.012, skip='d'); s.box(pm, pc, -pw*.6, pw*.6, ph-.05, ph, -pw*.6, pw*.6, b=.012)

def bench(s, back=1, iron='#33363a', wood='#8f6c48', mat='iron'):
    """A park bench 1.6 m along z, its back towards `back` along x: slats on two cast ends with arms."""
    with s.push((0, 0, 0), yaw=0 if back > 0 else 180):
        if s.lod == 0:
            for z in (-.65, .65): s.box(mat, iron, -.2, .2, 0, .44, z-.03, z+.03, skip='du')
            s.box('timber-z', wood, -.22, .2, .43, .47, -.8, .8); s.box('timber-z', wood, .20, .24, .55, .96, -.8, .8); return
        for z in (-.65, .65):
            T = lambda P, r: s.tube(mat, iron, [(x, y, z) for x, y in P], r, s.n(4, 5, 10))
            T([(-.23, 0), (-.20, .03), (-.17, .20), (-.19, .43), (-.20, .62), (-.15, .665), (.10, .665), (.21, .645)], .017)
            T([(.24, 0), (.20, .04), (.145, .22), (.17, .42), (.215, .66), (.265, .97)], .019); T([(-.19, .425), (0, .405), (.175, .425)], .016); T([(-.165, .16), (0, .27), (.15, .16)], .012)
        for i in range(5):
            with s.push((-.185+i*.088, .435+.010*abs(i-2), 0), roll=(2-i)*2.5): s.box('timber-z', wood, -.036, .036, 0, .026, -.8, .8, b=.005)
        for i in range(4):
            with s.push((.162+i*.0225, .53+i*.115, 0), roll=-10): s.box('timber-z', wood, -.013, .013, 0, .078, -.8, .8, b=.005)

def bucket(s, mat, col, h=.34, r=.15, inside='#22241f', wire='#8a8e91'):
    n = s.n(5, 12, 20); s.lathe(mat, col, [(r*.74, 0), (r*.80, h*.05), (r*.97, h*.94), (r*1.05, h*.95), (r*1.05, h)] if s.lod else [(r*.74, 0), (r*1.03, h)], n, top=False)
    s.lathe(mat, inside, [(r*1.05, h), (r*.93, h), (r*.72, h*.12), (.001, h*.12)] if s.lod else [(r*1.03, h), (.001, h-.01)], n, top=False)
    if s.lod: s.tube(mat, wire, [(r*1.06*cos(a), h*.93-.09*sin(a), r*1.02*sin(a)) for a in [pi*i/8 for i in range(9)]], .005, 4, caps=False)

def snow_cap(s, f, nu, nv, thick=.16, seed=0, lip=.05, mat='snow'):
    """Snow lying on a surface f(u, v) (its top, u x v outward): a thick smooth quilt with rounded, uneven edges."""
    def g(u, v):
        p = f(u, v); k = clamp(min(u*nu, (1-u)*nu, v*nv, (1-v)*nv)/1.2)**.5; t = thick*(1+.45*noise(p, .8, seed))*lerp(.72, 1, k); e = .01
        du, dv = sub(f(min(u+e, 1), v), f(max(u-e, 0), v)), sub(f(u, min(v+e, 1)), f(u, max(v-e, 0))); q = unit(cross(du, dv)); w = lip*(1+.7*noise(p, 1.3, seed+4))
        return add(add(p, add(mul(q, t*.5), (0, t*.5, 0))), add(mul(unit(du), w*((u > .999)-(u < .001))), mul(unit(dv), w*((v > .999)-(v < .001)))))
    P = [[g(i/nu, j/nv) for j in range(nv+1)] for i in range(nu+1)]; B = [[f(i/nu, j/nv) for j in range(nv+1)] for i in range(nu+1)]
    F = [[P[i][j], P[i+1][j], P[i+1][j+1], P[i][j+1]] for i in range(nu) for j in range(nv)]
    F += [[P[i][0], B[i][0], B[i+1][0], P[i+1][0]] for i in range(nu)] + [[P[i][nv], P[i+1][nv], B[i+1][nv], B[i][nv]] for i in range(nu)]
    F += [[P[0][j], P[0][j+1], B[0][j+1], B[0][j]] for j in range(nv)] + [[P[nu][j], B[nu][j], B[nu][j+1], P[nu][j+1]] for j in range(nv)]
    s.add(F, mat, SNOW, crease=75, vary=.015, ao=False, tone=lambda q, n, c: mix(c, rgb('#b9cbe0'), .55*clamp(.25-n[1])))
def snow_top(s, x0, x1, y, z0, z1, thick=.08, seed=0, lip=.02):
    """Snow on a level top."""
    a = max(2, min(8, round((x1-x0)/.3))); b = max(2, min(8, round((z1-z0)/.3))); snow_cap(s, lambda u, v: (lerp(x0, x1, u), y, lerp(z1, z0, v)), s.n(2, a, a*2), s.n(2, b, b*2), thick, seed, lip)
LOOKS['drape-snow'] = {'roughness': .95}
def snow_bank(s, at, size, seed=0, mat='snow'):
    """A drift heaped against something: a low smooth mound, its foot under the ground (or, in `drape-snow`, following it)."""
    m = s.n(7, 14, 24); k = s.n(2, 4, 7); R = [(1.12, -.35 if mat != 'snow' else -2.2 if size[1] > .3 else -1)]+[(cos(pi/2*i/k), sin(pi/2*i/k)**1.3) for i in range(k+1)]
    w = lambda a, h: 1+.16*noise((cos(a), h, sin(a)), 1.5, seed); T = [2*pi*i/m for i in range(m)]
    P = [[(at[0]+size[0]*r*cos(a)*w(a, 0), at[1]+size[1]*h*w(a, 3), at[2]-size[2]*r*sin(a)*w(a, 0)) for a in T] for r, h in R]
    s.add([[P[j][i], P[j][(i+1) % m], P[j+1][(i+1) % m], P[j+1][i]] for j in range(k+1) for i in range(m)], mat, SNOW, crease=70, vary=.015, ao=False)

def haystack(s, r, h, seed=0, thatch='#a4884c', hay='#c8ab66', eave=.5, pole=True, mat='hay', y0=-.2):
    """A round haystack: sides that swell to the eaves, raked down in uneven locks, and a weathered domed top."""
    n = s.n(9, 22, 40); ph = random.Random(f'hay{seed}').uniform(0, 50); E = h*eave
    def wob(a, y, q):
        return q*(1+.055*noise((cos(a)*1.3+ph, y*.8, sin(a)*1.3), 1.1, seed)+(.024*noise((cos(a)*5+ph, y*.5, sin(a)*5), 1, seed) if s.lod else 0)+(.014*noise((cos(a)*14, y*2.2, sin(a)*14), 1, seed) if s.lod == 2 else 0))
    side = [(.90, y0), (.94, .12), (1.0, E*.6), (1.02, E*.95)]; roof = [(1.09, E*.93), (1.07, E*1.05), (.95, E+.20*(h-E)), (.74, E+.48*(h-E)), (.46, E+.76*(h-E)), (.20, E+.94*(h-E)), (.05, h)]
    if s.lod == 0: side = [side[0], side[2], side[3]]; roof = [roof[0], roof[2], roof[4], roof[6]]
    if s.lod == 2: fine = lambda P: [mix(P[i//2], P[min(i//2+1, len(P)-1)], i % 2/2) for i in range(2*len(P)-1)]; side, roof = fine(side), fine(roof)
    def tone(q, m, c): w = noise((q[0]*3+ph, q[1]*.8, q[2]*3), 1, 9); return tuple(x*(1+.16*w)*lerp(.8, 1, clamp(q[1]/.6)) for x in c)
    s.lathe(mat, hay, [(a*r, y) for a, y in side], n, top=False, wob=wob, crease=60, tone=tone)
    s.lathe(mat, thatch, [(r*.99, E*.95), (roof[0][0]*r, roof[0][1])], n, top=False, wob=wob, tone=lambda q, m, c: tuple(x*.7 for x in c))
    s.lathe(mat, thatch, [(a*r, y) for a, y in roof], n, top=True, wob=wob, crease=60, tone=tone)
    if s.lod:       # loose locks hanging at the eaves, and wisps at the foot
        R = random.Random(f'locks{seed}'); F, G = [], []
        for i in range(s.n(0, 46, 150)):
            a = R.uniform(0, 2*pi); q = wob(a, E, r*1.09); l = R.uniform(.10, .26); w = R.uniform(.006, .016)/r; y = E*.98+R.uniform(0, .05); p = lambda da, y_, q_: (q_*cos(a+da), y_, -q_*sin(a+da))
            F.append([p(-w, y, q), p(R.uniform(-w, w), y-l, q*R.uniform(.985, 1.03)), p(w, y, q)])
        for i in range(s.n(0, 26, 90)):
            a = R.uniform(0, 2*pi); q = r*.93; l = R.uniform(.1, .34); w = R.uniform(.006, .014)/r; p = lambda da, y_, q_: (q_*cos(a+da), y_, -q_*sin(a+da)); G.append([p(-w, .10, q), p(R.uniform(-.1, .1), .0, q+l), p(w, .10, q)])
        s.add(F, mat, thatch, vary=.12, ao=False); s.add(G, mat, hay, vary=.12, ao=False)
    if pole:
        s.cyl('timber', '#6f5a40', (0, h*.8, 0), (.05, h+.28, .02), .035, .028, n=s.n(3, 6, 10), caps='u')
        if s.lod: s.lathe(mat, thatch, [(.17, h-.10), (.12, h+.03), (.045, h+.13)], 8, top=False, wob=wob)

def bale(s, x, y, z, yaw=0, l=.9, w=.45, h=.36, seed=0, col='#c9ad6c', twine='#c8743a'):
    """A small square bale: soft edges, two strings pulled round it."""
    R = random.Random(f'bale{seed}'); c = tuple(clamp(v*R.uniform(.9, 1.08)) for v in rgb(col))
    with s.push((x, y, z), yaw=yaw+R.uniform(-3, 3)):
        s.box('straw', c, -w/2, w/2, 0, h, -l/2, l/2, b=.035, ao=False)
        if s.lod:
            for t in (-.2, .2): s.tube('rope', twine, [(-w/2-.002, .03, t*l), (-w/2-.002, h-.03, t*l), (-w/2+.03, h+.002, t*l), (w/2-.03, h+.002, t*l), (w/2+.002, h-.03, t*l), (w/2+.002, .03, t*l)], .005, 3, caps=False, ao=False)

AXLE_X = ((0, -1, 0), (1, 0, 0), (0, 0, 1), (0, 0, 0))      # a frame whose +y is +x
def wheel(s, at, r, w, spokes=0, mat='planks', col='#6b5439', hub='#4a3a28', tyre='#232325', yaw=0):
    """A wheel at its hub, its axle along x: spoked timber with an iron tyre, or a rubber tyre on a steel rim (`col`)."""
    n = s.n(7 if s.cull <= 1 else 5, 18 if spokes else 14, 32)
    with s.push(compose(frame(at, yaw=yaw), AXLE_X)):
        if spokes:
            L = lambda m, c, P: s.lathe(m, c, P, n, top=False); h = w/2; i_ = r*.86
            L('iron', '#4f4a45', [(r, -h), (r, h)]); L(mat, col, [(r, h), (i_, h)]); L(mat, col, [(i_, -h), (r, -h)]); L(mat, col, [(i_, h), (i_, -h)])
            k = spokes if s.lod else 6
            for i in range(k): a = 2*pi*i/k; s.beam('timber', col, (.05*cos(a), 0, .05*sin(a)), (r*.88*cos(a), 0, r*.88*sin(a)), .045, .035, side=(0, 1, 0), ends='du')
            s.lathe('timber-x', hub, [(.055, -w*1.5), (.085, -w*.9), (.10, 0), (.085, w*.9), (.055, w*1.5)] if s.lod else [(.09, -w), (.09, w)], s.n(5, 10, 16), bottom=True)
        else:
            t = w/2; P = [(r*.62, -t*.80), (r*.72, -t), (r*.93, -t*.96), (r, -t*.66), (r, t*.66), (r*.93, t*.96), (r*.72, t), (r*.62, t*.80)] if s.lod else [(r*.62, -t), (r, -t*.8), (r, t*.8), (r*.62, t)]
            s.lathe('tyre-rubber', tyre, P, n, top=False); Q = [(r*.62, t*.80), (r*.55, t*.72), (r*.50, t*.30), (r*.2, t*.42), (r*.17, t*.75), (.001, t*.78)] if s.lod == 2 else [(r*.62, t*.80), (r*.52, t*.35), (r*.2, t*.42), (.001, t*.78)] if s.lod else [(r*.62, t*.8), (.001, t*.6)]
            for m in (ID, ((1, 0, 0), (0, -1, 0), (0, 0, -1), (0, 0, 0))):
                with s.push(m): s.lathe('steel', col, Q, n, top=False)

def drum(s, mat, col, r=.29, h=.88, lid=None, cap='#3a3c40'):
    """A 200-litre oil drum: rolled rims, two swages, a dished lid with its bungs."""
    q = r; P = [(q*.96, 0), (q, .012), (q, .03), (q*.965, .045), (q*.965, h*.32), (q*.995, h*.335), (q*.995, h*.355), (q*.965, h*.37), (q*.965, h*.64), (q*.995, h*.655), (q*.995, h*.675), (q*.965, h*.69), (q*.965, h-.045), (q, h-.03), (q, h-.008), (q*.97, h), (q*.93, h-.012)]
    s.lathe(mat, col, P if s.lod == 2 else [P[j] for j in (0, 2, 4, 5, 7, 8, 9, 11, 13, 15, 16)] if s.lod else [(q*.97, 0), (q*.97, h)], s.n(7, 14, 30), crease=30, capcol=lid or col)
    if s.lod:
        for x, k in ((.16, .03), (-.17, .02)): s.cyl(mat, cap, (x*r/.29, h-.013, .05), (x*r/.29, h+.006, .05), k, n=8, caps='u')

def roof(s, mat, col, f, nu, nv, thick=.06, under='planks', ucol='#5b4a38', edge=None, **k):
    """A roof slope f(u, v): its covering, a dark underside `thick` below, and edges."""
    k.setdefault('ao', False); s.sheet(mat, col, f, nu, nv, crease=20, **k); a, b, c, d = f(0, 0), f(1, 0), f(1, 1), f(0, 1); t = lambda p: (p[0], p[1]-thick, p[2]); g = grain(under, av(s.m, sub(d, a)))
    s.add([[t(b), t(a), t(d), t(c)]], g, ucol, ao=False, tone=lambda q, n, c: tuple(x*.7 for x in c)); s.add([[a, t(a), t(b), b], [b, t(b), t(c), c], [c, t(c), t(d), d], [d, t(d), t(a), a]], g, edge or ucol, ao=False)
def slopes(ridge, x0, x1, z0, z1, yE, yR, sag=0, seed=0):
    """The two slopes f(u, v) of a pitched roof whose ridge runs along `ridge` ('x' or 'z'): eaves at v 0."""
    out = []
    for g in (-1, 1):
        def f(u, v, g=g):
            w = u if (g < 0) == (ridge == 'z') else 1-u
            if ridge == 'z': p = (lerp(x0 if g < 0 else x1, (x0+x1)/2, v), lerp(yE, yR, v), lerp(z0, z1, w)); e = w
            else: p = (lerp(x0, x1, w), lerp(yE, yR, v), lerp(z0 if g < 0 else z1, (z0+z1)/2, v)); e = w
            return (p[0], p[1]-sag*4*e*(1-e)*(.4+.6*v), p[2])
        out.append(f)
    return out

def casement(s, x, y0, y1, z0, z1, glass='#2a343c', frame_='#e8e4d8', glow=None, mat='painted-planks', bars=(1, 2), lintel=None, sill=None, w=.055, d=.035):
    """A window on a wall that faces -x at `x`: frame, glazing bars and panes (lit ones: `glow` (material, colour));
    a stone or timber lintel and sill (material, colour). For a wall facing +x, turn the frame."""
    with s.push((x, 0, 0)):
        pm, pc = glow or ('glazing', glass); s.add([[(-.006, y0, z0), (-.006, y0, z1), (-.006, y1, z1), (-.006, y1, z0)]], pm, pc, ao=False, vary=.02, tone=(lambda q, n, c: tuple(v*lerp(.72, 1.05, (q[1]-y0)/(y1-y0)) for v in c)) if glow else None)
        if s.lod == 0: zm = (z0+z1)/2; s.box(mat, frame_, -.02, -.007, y0, y1, zm-.03, zm+.03, skip='rdu', ao=False); return
        k = dict(b=-.006, ao=False); gz = grain(mat, (0, 0, 1))
        s.box(gz, frame_, -d, 0, y1-w, y1, z0, z1, skip='r', **k); s.box(gz, frame_, -d, 0, y0, y0+w, z0, z1, skip='r', **k)
        s.box(mat, frame_, -d, 0, y0+w, y1-w, z0, z0+w, skip='rdu', **k); s.box(mat, frame_, -d, 0, y0+w, y1-w, z1-w, z1, skip='rdu', **k)
        for i in range(bars[0]): c = lerp(z0+w, z1-w, (i+1)/(bars[0]+1)); s.box(mat, frame_, -d*.8, 0, y0+w, y1-w, c-.024, c+.024, skip='rdu', ao=False)
        for i in range(bars[1]): c = lerp(y0+w, y1-w, (i+1)/(bars[1]+1)); s.box(gz, frame_, -d*.66, 0, c-.012, c+.012, z0+w, z1-w, skip='rns', ao=False)
        if lintel: s.box(lintel[0], lintel[1], -.045, 0, y1, y1+.16, z0-.14, z1+.14, b=.01, skip='r', ao=False)
        if sill: s.box(sill[0], sill[1], -.13, 0, y0-.075, y0, z0-.08, z1+.08, b=.01, skip='r', ao=False)
def shutter(s, x, y0, y1, z0, z1, col, mat='painted-planks'):
    """A ledged board shutter folded back against a wall that faces -x."""
    if s.lod == 0: s.add([[(x-.03, y0, z0), (x-.03, y0, z1), (x-.03, y1, z1), (x-.03, y1, z0)]], mat, col, ao=False); return
    w = (z1-z0)/3
    for i in range(3): s.box(mat, tuple(clamp(c*(1+.05*(i-1))) for c in rgb(col)), x-.046, x-.014, y0, y1, z0+i*w+.003, z0+(i+1)*w-.003, b=-.005, skip='r', ao=False)
    for y in (lerp(y0, y1, .16), lerp(y0, y1, .84)):
        s.box(grain(mat, (0, 0, 1)), col, x-.066, x-.044, y-.04, y+.04, z0+.02, z1-.02, skip='r', ao=False)
def plank_door(s, x, y0, y1, z0, z1, col, mat='planks', frame_=None, n=5, step='granite'):
    """A ledged door on a wall that faces -x, in its frame, over a stone step."""
    if s.lod == 0: s.box(mat, col, x-.05, x, y0, y1, z0, z1, skip='rd'); return
    w = (z1-z0)/n; f = .09; fr = frame_ or col; pm = 'timber' if mat == 'planks' else mat
    for i in range(n): s.box(mat, tuple(clamp(c*(1+.09*((i*7) % 3-1))) for c in rgb(col)), x-.035, x, y0+.02, y1, z0+i*w+.003, z0+(i+1)*w-.003, b=-.006, skip='rd')
    for a, b in ((z0-f, z0), (z1, z1+f)): s.box(grain(pm, (0, 1, 0)), fr, x-.07, x, y0-.02, y1, a, b, b=.008, skip='rd')
    s.box(grain(pm, (0, 0, 1)), fr, x-.07, x, y1, y1+.11, z0-f, z1+f, b=.008, skip='r')
    for y in (y0+.3, y1-.32): s.box('iron', '#26282b', x-.044, x-.034, y-.022, y+.022, z0+.02, z1-.18, skip='r')
    s.tube('iron', '#26282b', [(x-.035, y0+1.0, z1-.10), (x-.075, y0+1.0, z1-.10), (x-.075, y0+1.12, z1-.10), (x-.035, y0+1.12, z1-.10)], .009, 4)
    if step: s.box(step, '#a29c90', x-.36, x, y0-.3, y0+.02, z0-.16, z1+.16, b=.014, skip='rd')

def coil(s, at, r, turns=4, thick=.018, col='#b79f6c', seed=0, mat='rope'):
    """A coil of rope lying flat."""
    n = s.n(6, 10, 20); P = []; R = random.Random(f'coil{seed}')
    if s.lod == 0:
        with s.push(at): s.lathe(mat, col, [(r, 0), (r*.9, thick*3), (r*.5, thick*3)], 8, top=False)
        return
    for i in range(turns*n+1): a = 2*pi*i/n; q = r*(.72+.28*abs(((i/n) % 2)-1))+R.uniform(-.006, .006); P.append((at[0]+q*cos(a), at[1]+thick+(i//n % 3)*thick*1.7, at[2]-q*sin(a)))
    s.tube(mat, col, P, thick, s.n(3, 4, 7))

# ---- lettering, in strokes on a 4 x 6 grid
_F = {'A': '00 26 40|12 32', 'B': '00 06 36 45 44 33 03|33 42 41 30 00', 'C': '45 36 16 05 01 10 30 41', 'D': '00 06 26 44 42 20 00', 'E': '40 00 06 46|03 33', 'F': '00 06 46|03 33',
 'G': '45 36 16 05 01 10 30 41 43 23', 'H': '00 06|40 46|03 43', 'I': '20 26', 'J': '46 41 30 10 01', 'K': '00 06|46 02|13 40', 'L': '06 00 40', 'M': '00 06 23 46 40', 'N': '00 06 40 46', 'O': '10 01 05 16 36 45 41 30 10',
 'P': '00 06 36 45 44 33 03', 'Q': '10 01 05 16 36 45 41 30 10|22 40', 'R': '00 06 36 45 44 33 03|23 40', 'S': '45 36 16 05 04 13 33 42 41 30 10 01', 'T': '06 46|26 20', 'U': '06 01 10 30 41 46', 'V': '06 20 46', 'W': '06 10 23 30 46',
 'X': '00 46|06 40', 'Y': '06 23 46|23 20', 'Z': '06 46 00 40', '0': '10 01 05 16 36 45 41 30 10', '1': '15 26 20', '2': '05 16 36 45 44 00 40', '3': '05 16 36 45 44 33 42 41 30 10 01', '4': '30 36 02 42', '5': '46 06 03 33 42 41 30 10 01',
 '6': '45 36 16 05 01 10 30 41 42 33 03', '7': '06 46 10', '8': '13 04 05 16 36 45 44 33 13 02 01 10 30 41 42 33', '9': '41 30 10 01|42 45 36 16 05 04 13 43', '.': '20 21', '-': '13 33', '>': '14 33 12|03 33'}
def text(s, mat, col, words, x, y, z, h, w=.16, gap=1.6, **k):
    """Capitals painted on a face that looks towards -x at `x`: from its foot at y, centred on z. `w`: a stroke's
    width over the height. Flat strokes, a millimetre proud of each other so none share a plane."""
    u = h/6; W = len(words)*(4+gap)-gap; F = []; t = w*h/2; i = 0; k.setdefault('ao', False)
    for c in words:
        for S in (_F.get(c) or '').split('|'):
            P = [(z+(i+int(p[0])-W/2)*u, y+int(p[1])*u) for p in S.split()]
            for a, b in zip(P, P[1:]):
                d = math.dist(a, b); e = ((b[0]-a[0])/d, (b[1]-a[1])/d); a = (a[0]-e[0]*t, a[1]-e[1]*t); b = (b[0]+e[0]*t, b[1]+e[1]*t); n = (-e[1]*t, e[0]*t); X = x-.0004*(len(F) % 5)
                F.append([(X, a[1]-n[1], a[0]-n[0]), (X, b[1]-n[1], b[0]-n[0]), (X, b[1]+n[1], b[0]+n[0]), (X, a[1]+n[1], a[0]+n[0])])
        i += 4+gap
    s.add(F, mat, col, **k)

def fern(s, at, r, h, fronds=9, seed=0, col='#4f7f35', tip='#6c9142'):
    """A shuttlecock of fern fronds, each a drooping midrib with leaflets that shorten to the tip."""
    R = random.Random(f'fern{seed}'); F = []; fronds = s.n(6, fronds, fronds+5); m = s.n(1, 11, 20)
    for i in range(fronds):
        a = 2*pi*(i+R.uniform(-.3, .3))/fronds; l = r*R.uniform(.8, 1.05); H = h*R.uniform(.8, 1.1); d = (cos(a), 0, sin(a)); e = (-d[2], 0, d[0]); tw = R.uniform(-.25, .25)
        P = lambda t: add(at, (d[0]*l*t+e[0]*tw*t*t*l, H*(sin(min(1, t*1.25)*pi/2)-.75*max(0, t-.45)**1.5*1.6), d[2]*l*t+e[2]*tw*t*t*l)); wd = lambda t: l*.27*(sin(pi*clamp(t*.86+.12))**.8)
        if s.lod == 0: F.append([P(.06), sub(P(.55), mul(e, wd(.5))), P(1), add(P(.55), mul(e, wd(.5)))]); continue
        for j in range(m):
            t = .10+.88*j/m; g = .88/m
            for q in (-1, 1): A = P(t); B = P(t+g*.95); T = add(P(min(1, t+g*1.7)), add(mul(e, q*wd(t+g/2)), (0, -.10*wd(t), 0))); F.append([A, T, B] if q < 0 else [A, B, T])
    c1 = rgb(tip); s.add(F, 'fern', col, ao=False, vary=.08, tone=lambda q, n, c: mix(tuple(x*.55 for x in c), c1, clamp(math.hypot(q[0]-at[0], q[2]-at[2])/r)*.9+.05))

# ---- buildings on slopes (walls that face -x, as casement's do; turn the frame for the others)
def footing(s, mat, col, x0, x1, z0, z1, top=.42, base=-3.0, proud=.05, cope=None, bed=0.):
    """The proud stone base of a building whose walls are x0..x1, z0..z1: down to `base`, far under level ground, with a
    weathered course along its top (`cope`: material, colour), and damp, greener stone low down."""
    p = proud; t = lambda q, n, c: tuple(v*k for v, k in zip(c, mix((1, 1, 1), (.70, .76, .66), clamp((.25-q[1])/1.6))))
    s.box(mat, col, x0-p, x1+p, base, top, z0-p, z1+p, skip='d', b=.02, tone=t)
    if cope and s.lod: q = p+.025; s.box(cope[0], cope[1], x0-q, x1+q, top-.09, top+.012, z0-q, z1+q, b=.012, skip='', ao=False)
def steps(s, x, y, z0, z1, run=1, base=-3.0, n=10, rise=.18, tread=.25, w=1.0, mat='stone', col='#a59b88', cap=('granite', '#aaa598'), rail='iron'):
    """A landing at a door in a wall facing -x (at `x`), its top at `y` from z0 to z1, and a flight running down along
    the wall towards +z (`run` 1) or -z (-1). On level ground all but the first step or two are under it."""
    a, b = (z1, 1) if run > 0 else (z0, -1); s.box(mat, col, x-w, x, base, y-.07, z0, z1, skip='rd'); s.box(cap[0], cap[1], x-w-.03, x, y-.07, y, z0-.02, z1+.02, b=.014, skip='r')
    if s.lod == 0: s.prism(mat, col, [(x-w, base), (x, base), (x, y-.2), (x-w, y-.2)], *sorted((a, a+b*tread*2))); return
    for i in range(n):
        c, d = sorted((a+b*i*tread, a+b*(i+1)*tread)); h = y-rise*(i+1); s.box(mat, col, x-w, x, max(base, h-rise*1.5), h-.05, c, d, skip='rdu'); s.box(cap[0], cap[1], x-w-.02, x, h-.05, h, c-(.02 if b < 0 else 0), d+(.02 if b > 0 else 0), b=-.012, skip='r')
    if rail:
        e = a+b*tread*n; X = x-w+.07; lo = y-rise*n; far = z0+.06 if b > 0 else z1-.06; r = .016
        s.tube(rail, '#2e3033', [(X, y+.02, far), (X, y+.92, far), (X, y+.92, a), (X, lo+.92, e)], r, s.n(3, 5, 9), ao=False)
        for k in range(1, 8): t = k/7; z, h = (lerp(far, a, t*2), y) if t <= .5 else (lerp(a, e, t*2-1), lerp(y, lo, t*2-1)); s.tube(rail, '#2e3033', [(X, h-.05, z), (X, h+.92, z)], r*.7, s.n(3, 4, 7), caps=False, ao=False)
def cellar_window(s, x, zc, top=-.72, w=.62, h=.42, stone=('granite', '#aaa598')):
    """A small barred window in the base (its face at `x`): under level ground, but light to a lower storey on a slope."""
    if s.lod == 0: return
    y1 = top; y0 = top-h; s.add([[(x-.008, y0, zc-w/2), (x-.008, y0, zc+w/2), (x-.008, y1, zc+w/2), (x-.008, y1, zc-w/2)]], 'glazing', '#1c2226', ao=False)
    for a, b, c, d in ((y1, y1+.13, -w/2-.11, w/2+.11), (y0-.09, y0, -w/2-.08, w/2+.08), (y0, y1, -w/2-.08, -w/2), (y0, y1, w/2, w/2+.08)): s.box(stone[0], stone[1], x-.045, x, a, b, zc+c, zc+d, skip='r', b=-.01, ao=False)
    for i in range(4): z = zc-w/2+w*(i+.5)/4; s.tube('iron', '#2e3033', [(x-.026, y0, z), (x-.026, y1, z)], .010, s.n(3, 3, 6), caps=False, ao=False)
def cellar_door(s, x, zc, top=-.62, w=.95, h=1.85, col='#5a4a38', mat='planks', stone=('granite', '#aaa598')):
    """A plank door to the cellar, in the base."""
    if s.lod == 0: s.box(mat, col, x-.04, x, top-h, top, zc-w/2, zc+w/2, skip='rd', ao=False); return
    plank_door(s, x, top-h, top, zc-w/2, zc+w/2, col, mat=mat, frame_=None, step=None); s.box(stone[0], stone[1], x-.06, x, top+.11, top+.29, zc-w/2-.22, zc+w/2+.22, skip='r', b=.012, ao=False)
