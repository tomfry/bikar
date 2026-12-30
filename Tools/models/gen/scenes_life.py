"""The roadside's life: the 80s coast's holiday things (beach huts, deckchairs, surfboards, an ice-cream van, scooters,
windsurfers) and the country's colour (sunflowers, lavender, flowers over a wall), light enough to set down often.
Run `python3 scenes_life.py [names...]`: it writes each model and its .far version into Content/Base/models/scenes.
They're drawn in the shared `plain`, `drape`, `flutter`, `leaves` and tint materials, so they add no material of their own.
Fronts face -z; things along a road face -x (the road), as the roadside's scenes do."""
import os, sys, math, random
from math import sin, cos, pi
from scene_parts import _F
OUT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../Content/Base/models/scenes'))
BIRDS = ('swallow', 'pigeon-flying', 'parakeet-flying')     # these go with the animals
def rgb(c): return c if isinstance(c, tuple) else tuple(int(c[i:i+2], 16)/255 for i in (1, 3, 5))
def shade(c, k): return tuple(min(1, max(0, v*k)) for v in rgb(c))
def lerp(a, b, t): return a+(b-a)*t
def mix(a, b, t): return tuple(lerp(x, y, t) for x, y in zip(rgb(a), rgb(b)))
def sub(a, b): return tuple(x-y for x, y in zip(a, b))
def add(a, b): return tuple(x+y for x, y in zip(a, b))
def mul(a, k): return tuple(x*k for x in a)
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def unit(a): l = math.sqrt(sum(x*x for x in a)) or 1; return mul(a, 1/l)

CREAM, CORAL, TURQ, YELL, PINK, NAVY, WHITE = '#f3ead6', '#ee5a45', '#1fb0b4', '#f6bd2c', '#ef6f9f', '#23407a', '#f6f4ee'
CHROME, DARK, WOOD = '#b9bfc4', '#26272c', '#a87a4c'

class M:
    """A model being written: `near` says which version, `at` moves and turns what's added."""
    def __init__(s, near): s.near = near; s.F = {}; s.T = [((0, 0, 0), 0, 1)]; s.piv = []
    def n(s, far, near): return near if s.near else far
    def put(s, p):
        for (o, yaw, k) in reversed(s.T):
            c, q = cos(yaw), sin(yaw); x, y, z = mul(p, k); p = (o[0]+x*c-z*q, o[1]+y, o[2]+x*q+z*c)
        return p
    class _At:
        def __init__(a, s, t): a.s, a.t = s, t
        def __enter__(a): a.s.T.append(a.t)
        def __exit__(a, *_): a.s.T.pop()
    def at(s, x=0, y=0, z=0, yaw=0, k=1): return M._At(s, ((x, y, z), math.radians(yaw), k))
    def face(s, P, col, mat='plain', cols=None, vt=None, N=None):
        """One face, counter-clockwise from outside; `N`: its corners' normals (left out: flat)."""
        if len(P) > 8:      # a face has at most eight corners: a wheel's disc goes in two
            for i in ([0, 1, 2, 3, 4, 5, 6, 7], [0, *range(7, len(P))]): s.face([P[k] for k in i], col, mat, cols and [cols[k] for k in i], vt and [vt[k] for k in i], N and [N[k] for k in i])
            return
        Q = [s.put(p) for p in P]; o = s.put((0, 0, 0))
        s.F.setdefault(mat, []).append((Q, [rgb(c) for c in cols] if cols else [rgb(col)]*len(P), vt, [unit(sub(s.put(n), o)) for n in N] if N else None))
    def box(s, col, x0, x1, y0, y1, z0, z1, skip='', mat='plain', top=None, taper=0):
        a = [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)]; b = [(x0+taper, y1, z0+taper), (x1-taper, y1, z0+taper), (x1-taper, y1, z1-taper), (x0+taper, y1, z1-taper)]
        for c, f in (('n', [a[1], a[0], b[0], b[1]]), ('s', [a[3], a[2], b[2], b[3]]), ('l', [a[0], a[3], b[3], b[0]]), ('r', [a[2], a[1], b[1], b[2]]), ('u', [b[3], b[2], b[1], b[0]]), ('d', [a[0], a[1], a[2], a[3]])):
            if c not in skip: s.face(f, top if c == 'u' and top else shade(col, .72) if c == 'd' else col, mat)
    def tube(s, col, a, b, r, r1=None, n=6, caps=False, mat='plain'):
        """A round length from a to b, shaded round."""
        r1 = r if r1 is None else r1; n = s.n(max(3, n//2), n); d = unit(sub(b, a)); u = unit(cross(d, (0, 1, 0) if abs(d[1]) < .9 else (1, 0, 0))); v = cross(d, u)
        R = [add(mul(u, cos(2*pi*i/n)), mul(v, sin(2*pi*i/n))) for i in range(n)]
        for i in range(n):
            p, q = R[i], R[(i+1) % n]; f = [add(a, mul(p, r)), add(a, mul(q, r)), add(b, mul(q, r1)), add(b, mul(p, r1))]
            s.face(f, col, mat, N=[p, q, q, p])
        if caps: s.face([add(b, mul(p, r1)) for p in R], col, mat); s.face([add(a, mul(p, r)) for p in reversed(R)], col, mat)
    def lathe(s, col, prof, n=8, mat='plain', cols=None):
        """Round +y: [(radius, height)...] from the bottom up."""
        n = s.n(max(4, n//2), n)
        for j, ((r0, y0), (r1, y1)) in enumerate(zip(prof, prof[1:])):
            sl = unit((y1-y0, r0-r1, 0))
            for i in range(n):
                a, b = 2*pi*i/n, 2*pi*(i+1)/n; P = [(r0*cos(b), y0, r0*sin(b)), (r0*cos(a), y0, r0*sin(a)), (r1*cos(a), y1, r1*sin(a)), (r1*cos(b), y1, r1*sin(b))]
                N = [(sl[0]*cos(t), sl[1], sl[0]*sin(t)) for t in (b, a, a, b)]
                if r1 < .002: P, N = P[:3], N[:3]
                if r0 < .002: P, N = [P[0], P[2], P[3]], [N[0], N[2], N[3]]
                s.face(P, cols[(j, i)] if isinstance(cols, dict) else cols[j] if cols else col, mat, N=N)
    def sheet(s, col, f, nu, nv, mat='plain', both=True, cols=None, amp=None):
        """A cloth f(u, v); both sides unless `both` is False. `amp(u, v)`: it beats in the wind (`flutter`)."""
        for i in range(nu):
            for j in range(nv):
                K = [(i/nu, j/nv), ((i+1)/nu, j/nv), ((i+1)/nu, (j+1)/nv), (i/nu, (j+1)/nv)]; P = [f(*k) for k in K]; c = cols(i, j) if cols else col
                if amp: s.face(P, c, 'flutter', vt=[(u, v, amp(u, v)) for u, v in K])
                else:
                    s.face(P, c, mat)
                    if both: s.face(P[::-1], shade(c, .9), mat)
    def ball(s, col, c, r, squash=1, lo=.7, rough=0, seed=0, n=None, mat='plain'):
        """A round thing, darker underneath."""
        n = n or s.n(5, 6); R = random.Random(seed); m = s.n(2, 3); K = {}
        def P(i, j):
            i %= n; k = (0 if j in (0, m) else i, j)
            if k not in K: a = 2*pi*i/n+j*.4; t = pi*j/m; q = 1+rough*R.uniform(-1, 1); K[k] = (sin(t)*cos(a)*q, -cos(t)*q, sin(t)*sin(a)*q)
            return K[k]
        for i in range(n):
            for j in range(m):
                q = [P(i+1, j), P(i, j), P(i, j+1), P(i+1, j+1)]; q = q[:1]+q[2:] if j == 0 else q[:3] if j == m-1 else q
                s.face([add(c, (p[0]*r, p[1]*r*squash, p[2]*r)) for p in q], col, mat, cols=[shade(col, lerp(lo, 1.06, (p[1]+1)/2)) for p in q], N=q)
    def leaf(s, c, n, w, h, col, turn=0, spray=0, middle=None):
        """A card of the world's leaves, facing n; lit round `middle` where it's one of a mass."""
        n = unit(n); r = cross((0, 1, 0), n); r = unit(r) if math.hypot(*r) > .05 else (1, 0, 0); u = cross(n, r)
        r, u = add(mul(r, cos(turn)), mul(u, sin(turn))), add(mul(r, -sin(turn)), mul(u, cos(turn))); ou, ov = ((0, 0), (.5, 0), (0, .5))[spray]; P, U = [], []
        for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)): P.append(add(c, add(mul(r, x*w/2), mul(u, y*h/2)))); U.append((ou+.25+x*.235, ov+.25+y*.235, 0))
        s.face(P, col, 'leaves', vt=U, N=[add(unit(sub(p, middle)), (0, .25, 0)) for p in P] if middle else [add(n, (0, .6, 0))]*4)
    def text(s, col, words, h, P, w=.17, mat='plain', amp=None, far=False):
        """Capitals: P(x, y) puts the lettering's plane (x across from the middle, y up from its foot) in the model."""
        if not s.near and not far: return
        u = h/6; W = len(words)*5.6-1.6; t = w*h/2
        for i, c in enumerate(words):
            for S in (_F.get(c) or '').split('|'):
                K = [((i*5.6+int(p[0])-W/2)*u, int(p[1])*u) for p in S.split()]
                for a, b in zip(K, K[1:]):
                    d = math.dist(a, b); e = ((b[0]-a[0])/d*t, (b[1]-a[1])/d*t); m = (-e[1], e[0])
                    Q = [(a[0]-e[0]-m[0], a[1]-e[1]-m[1]), (b[0]+e[0]-m[0], b[1]+e[1]-m[1]), (b[0]+e[0]+m[0], b[1]+e[1]+m[1]), (a[0]-e[0]+m[0], a[1]-e[1]+m[1])]
                    s.face([P(*q) for q in Q], col, mat if not amp else 'flutter', vt=[amp(*q) for q in Q] if amp else None)
    def write(s, name, note, folder=None, script='scenes_life.py'):
        V, T, N, L, tris = {}, {}, {}, [], 0; r = lambda t, d=3: ' '.join(('%.*f' % (d, x)).rstrip('0').rstrip('.') if x else '0' for x in t)
        for mat in sorted(s.F):
            L.append('usemtl '+mat); smooth = any(f[3] for f in s.F[mat])
            for Q, C, U, K in s.F[mat]:
                out = []; tris += len(Q)-2
                if smooth and not K: K = [unit(cross(sub(Q[1], Q[0]), sub(Q[2], Q[0])))]*len(Q)
                for i, (q, c) in enumerate(zip(Q, C)):
                    a = str(V.setdefault(r(q)+' '+r(c), len(V)+1))
                    if U or K: a += '/'+(str(T.setdefault(r(U[i], 4), len(T)+1)) if U else '')
                    if K: a += '/'+str(N.setdefault(r(K[i], 2), len(N)+1))
                    out.append(a)
                L.append('f '+' '.join(out))
        p = f"{folder or (OUT if name.split('.')[0] not in BIRDS else os.path.join(OUT, '../animals'))}/{name}.obj"; open(p, 'w').write('\n'.join([f'# {note}: {tris} triangles.', f'# Written by Tools/models/gen/{script}: change it there.'] + ['v '+k for k in V]+['vt '+k for k in T]+['vn '+k for k in N]+L)+'\n'); return tris
ALL = {}
def model(name, note):
    def d(fn): ALL[name] = (fn, note); return fn
    return d

# ---- the beach
@model('parasol-80s', 'A beach parasol in two colours (paint, accent)')
def parasol(m):
    N, r, top = m.n(6, 8), 1.35, 2.35; m.tube(WHITE, (0, -.2, 0), (0, top+.14, 0), .025, n=6)
    P = lambda i, v: (r*v*cos(2*pi*i/N), top-.55*v**1.4, r*v*sin(2*pi*i/N)); R = [(0, 0)]+([(.55, 1)] if m.near else [])+[(1, 1)]
    for i in range(N):
        mat = 'paint' if i % 2 else 'accent'; w = lambda v: 1.0 if v < .5 else .9
        for (a, _), (b, _) in zip(R, R[1:]):
            f = [P(i+1, a), P(i, a), P(i, b), P(i+1, b)] if a else [P(i, 0), P(i, b), P(i+1, b)]; f = f if a else f[::-1]
            if a: f = [P(i, b), P(i, a), P(i+1, a), P(i+1, b)]
            m.face(f, None, mat, cols=[(w(b),)*3]*len(f)); m.face(f[::-1], None, mat, cols=[(.62,)*3]*len(f))
        if m.near:
            a, b = P(i, 1), P(i+1, 1); f = [b, a, add(a, (0, -.13, 0)), add(mul(add(a, b), .5), (0, -.2, 0)), add(b, (0, -.13, 0))]
            m.face(f[::-1], None, mat, cols=[(.86,)*3]*5); m.face(f, None, mat, cols=[(.6,)*3]*5)

def deckchair(m, a, b=CREAM):
    """Facing -x, its cloth striped from end to end."""
    for z in (-.3, .3):
        m.box(WOOD, -.02, .02, 0, .02, z, z+.001) if 0 else None
        m.tube(WOOD, (-.62, .02, z), (.42, .98, z), .02, n=4); m.tube(WOOD, (.48, .02, z*.92), (-.38, .52, z*.92), .02, n=4)
        if m.near: m.tube(WOOD, (.0, .44, z*1.02), (.42, .04, z*1.02), .016, n=4)
    f = lambda u, v: (lerp(-.36, .42, v)+.05*sin(pi*v), lerp(.50, .97, v)-.30*sin(pi*min(1, v*1.15))*(1-v*.35), lerp(.27, -.27, u))
    m.sheet(None, f, m.n(3, 6), m.n(2, 5), cols=lambda i, j: a if i % 2 == 0 else b)
@model('deckchairs', 'Two striped deckchairs facing the road')
def deckchairs(m):
    with m.at(0, 0, -.62, 8): deckchair(m, CORAL)
    with m.at(.1, 0, .62, -10): deckchair(m, TURQ)

def board(m, col, stripe, h=2.25, w=.27):
    """A surfboard stood on its tail, its deck to -x."""
    n = m.n(4, 9); out = lambda v: w*max(.04, sin(pi*min(1, max(0, v*.93+.05))))**.6; bow = lambda v: .3*(v-.4)**2
    for g in (-1, 1):
        for i in range(n):
            a, b = i/n, (i+1)/n; c = stripe if .56 < (a+b)/2 < .78 else col
            f = [(bow(a)+g*.03, a*h, 0), (bow(b)+g*.03, b*h, 0)]
            for k in (-1, 1):
                q = [f[0], (bow(a), a*h, k*out(a)), (bow(b), b*h, k*out(b)), f[1]]; m.face(q if g*k > 0 else q[::-1], c, N=[(g, 0, 0), (g*.4, 0, k), (g*.4, 0, k), (g, 0, 0)] if g*k > 0 else [(g, 0, 0), (g*.4, 0, k), (g*.4, 0, k), (g, 0, 0)][::-1])
    if m.near: m.box(shade(col, .55), .0, .001, 0, 0, 0, 0) if 0 else m.face([(bow(.1)-.034, .1*h, .008), (bow(.1)-.034, .1*h, -.008), (bow(.9)-.034, .9*h, -.008), (bow(.9)-.034, .9*h, .008)][::-1], shade(col, .6))
@model('surf-rack', 'A rack of surfboards for hire, its sign over it')
def surf_rack(m):
    B = [(CORAL, CREAM), (TURQ, YELL), (WHITE, CORAL), (YELL, PINK), (PINK, WHITE), (NAVY, YELL)]
    for i, (a, b) in enumerate(B):
        with m.at(.05, .08, -1.5+i*.6, (-4, 5, -2, 4, -5, 3)[i]): board(m, a, b, 2.1+.12*(i % 3))
    for z in (-1.85, 1.85): m.box(WOOD, .22, .30, -.4, 2.95, z-.04, z+.04, 'd'); m.tube(WOOD, (.26, 1.3, z), (.95, -.1, z), .035, n=4)
    for y in (.28, 1.35): m.box(WOOD, .20, .27, y, y+.09, -1.85, 1.85)
    m.box(WOOD, -.25, .28, .03, .09, -1.85, 1.85); m.box(TURQ, .19, .25, 2.5, 3.02, -1.75, 1.75); m.box(YELL, .185, .19, 2.5, 2.56, -1.75, 1.75, 'rud')
    m.text(CREAM, 'SURF HIRE', .30, lambda x, y: (.183, 2.62+y, x), w=.2)
    # And across the road's line at the end of it, big enough to read from 40 m: two words on a board, from both ways.
    for z in (-2.05,): m.tube(WOOD, (-1.15, -.4, z), (-1.15, 2.46, z), .06, n=6); m.tube(WOOD, (.9, -.4, z), (.9, 2.46, z), .06, n=6)
    m.box(NAVY, -1.3, 1.05, 2.45, 4.25, -2.09, -2.01); m.box(YELL, -1.3, 1.05, 2.45, 2.53, -2.1, -2.0, 'd')
    for g in (-1, 1):
        for i, word in enumerate(('SURF', 'HIRE')): m.text(CREAM, word, .62, lambda x, y: (-.125+g*x, 3.47-i*.84+y, -2.05+g*.047), w=.165, far=True)

@model('beach-huts-row', 'Five beach huts in pastel boards, their doors to the road')
def huts(m):
    C = [(PINK, WHITE), (TURQ, WHITE), (YELL, WHITE), ('#7fc4ea', WHITE), (CORAL, CREAM)]
    for i, (a, w) in enumerate(C):
        with m.at(0, 0, -5.2+i*2.6):
            W, D, H, R = .98, 1.15, 2.05, .85; b = shade(a, .9); k = m.n(1, 7)
            for z in (-1, 1): m.box('#6e6257', -D, D, -.7, .18, z*W-.05, z*W+.05, 'ud')
            m.box(shade(WOOD, 1.1), -D-.7, D, .14, .2, -W, W)
            for g, x in ((1, -D), (-1, D)):          # the gable ends: boards in two shades, up to the roof
                for j in range(k):
                    z0, z1 = lerp(-W, W, j/k), lerp(-W, W, (j+1)/k); h = lambda z: H+R*(1-abs(z)/W); P = [(x, .2, z0), (x, .2, z1), (x, h(z1), z1)]+([(x, h(0), 0)] if z0 < 0 < z1 else [])+[(x, h(z0), z0)]
                    m.face(P if g > 0 else P[::-1], (a if j % 2 == 0 else w) if m.near else mix(a, w, .4))
            for z in (-W, W): m.face([(-D, .2, z), (D, .2, z), (D, H, z), (-D, H, z)][::1 if z > 0 else -1], b)
            for g in (-1, 1):                        # the roof, its white bargeboards
                e = (0, H+R+.03); f = (g*(W+.16), H-.11); A = [(-D-.35, e[1], 0), (-D-.35, f[1], f[0]), (D+.1, f[1], f[0]), (D+.1, e[1], 0)]
                m.face(A[::-1] if g < 0 else A, shade(a, .62)); m.face([add(p, (0, -.05, 0)) for p in (A if g < 0 else A[::-1])], shade(w, .8))
                q = [A[0], A[1], add(A[1], (0, -.16, 0)), add(A[0], (0, -.18, 0))]; q = [add(p, (-.01, .01, 0)) for p in q]; m.face(q if g < 0 else q[::-1], w)
            m.box(w, -D-.03, -D, .2, 1.95, -.46, .46, 'r'); m.box(shade(a, .72), -D-.045, -D-.03, .26, 1.89, -.40, .40, 'r')
            if m.near:
                m.box(w, -D-.055, -D-.045, .2, 1.95, -.015, .015, 'r'); m.box(w, -D-.055, -D-.045, 1.0, 1.06, -.4, .4, 'r')
                for j in range(2): m.box(shade(WOOD, 1.0+.05*j), -D-1.0-.28*j, -D-.7-.28*j, -.5, .1-.12*j, -.5, .5, 'd')
                for z in (-W+.03, W-.03): m.box(w, -D-.68, -D-.62, .2, 1.0, z-.03, z+.03, 'd')

@model('beach-flag', 'A tall feather flag, beating in the wind (paint, accent)')
def feather(m):
    m.lathe('#3a3c42', [(.28, -.05), (.28, .06), (.04, .1)], 8); H = 4.3; x = lambda y: .22*max(0, (y-2.6)/1.7)**2
    for i in range(m.n(2, 5)): k = m.n(2, 5); a, b = H*i/k, H*(i+1)/k; m.tube(WHITE, (0, a, x(a)), (0, b, x(b)), .022, .016, n=5)
    f = lambda u, v: (0, lerp(.95, H, v), x(lerp(.95, H, v))+u*(.78*(1-.35*max(0, (v-.72)/.28)**2)-x(lerp(.95, H, v))*.0)); nu, nv = m.n(2, 5), m.n(3, 8)
    for i in range(nu):
        for j in range(nv):
            K = [(i/nu, j/nv), ((i+1)/nu, j/nv), ((i+1)/nu, (j+1)/nv), (i/nu, (j+1)/nv)]; mat = 'flutter'; v = (j+.5)/nv
            m.face([f(*q) for q in K], CREAM if .42 < v < .56 else YELL if .3 < v <= .42 else CORAL if v >= .56 else TURQ, mat, vt=[(u*.8, w, u*.42) for u, w in K])

@model('bunting-line', 'Twelve metres of pennants between two poles, fluttering, along the road')
def pennants(m):
    L, H = 12, 3.6; C = [CORAL, YELL, TURQ, WHITE, PINK]; y = lambda z: H-.18-.55*(1-(2*z/L)**2)
    for z in (-L/2, L/2): m.tube(WHITE, (0, -.4, z), (0, H, z), .04, n=6); m.ball(YELL, (0, H+.05, z), .08)
    k = m.n(6, 14)
    for i in range(k): a, b = lerp(-L/2, L/2, i/k), lerp(-L/2, L/2, (i+1)/k); m.face([(0, y(a), a), (0, y(b), b), (0, y(b)-.03, b), (0, y(a)-.03, a)], WHITE, 'flutter', vt=[(0, 0, 0)]*4)
    n = m.n(10, 22)
    for i in range(n):
        a = lerp(-L/2+.15, L/2-.15, i/n); b = a+(L-.3)/n*.8; c = (a+b)/2; u = i*.37 % 1
        m.face([(0, y(a)-.02, a), (0, y(b)-.02, b), (.03, y(c)-.46, c)], C[i % 5], 'flutter', vt=[(u, 0, 0), (u, 0, 0), (u, 1, .5)])

@model('windsurfer', 'A windsurfer leaning on the boom, the sail in panels (paint, accent, paint-stripe)')
def windsurfer(m):
    n = m.n(4, 8); w = lambda v: .34*max(.06, sin(pi*min(1, v*.9+.07)))**.6; z = lambda v: lerp(1.75, -1.75, v); y = lambda v: .12+.25*max(0, v-.75)
    for i in range(n):
        a, b = i/n, (i+1)/n; m.face([(-w(a), y(a), z(a)), (w(a), y(a), z(a)), (w(b), y(b), z(b)), (-w(b), y(b), z(b))], None, 'accent', cols=[(1, 1, 1)]*4)
        for g in (-1, 1): q = [(g*w(a), y(a), z(a)), (g*w(b), y(b), z(b)), (g*w(b)*.8, y(b)-.14, z(b)), (g*w(a)*.8, y(a)-.14, z(a))]; m.face(q if g < 0 else q[::-1], None, 'paint', cols=[(.85,)*3]*4)
    foot, tip = (0, .15, -.35), (-.75, 4.5, .1)     # the mast, raked and leant to windward
    ax = sub(tip, foot); m.tube(WHITE, foot, tip, .03, .015, n=5)
    def S(u, v): p = add(foot, mul(ax, lerp(.06, 1, v))); c = 2.25*(1-v)**.75*(.55+.45*min(1, v*5))+.12; return add(p, (u*c*.12+.22*sin(pi*u)*(1-v*.5), 0, u*c))
    nu, nv = m.n(2, 5), m.n(4, 8)
    for i in range(nu):
        for j in range(nv):
            P = [S(i/nu, j/nv), S((i+1)/nu, j/nv), S((i+1)/nu, (j+1)/nv), S(i/nu, (j+1)/nv)]; mat = ('paint', 'paint-stripe', 'accent', 'paint')[min(3, int((j+.5)/nv*4))]
            m.face(P, None, mat, cols=[(1, 1, 1)]*4); m.face(P[::-1], None, mat, cols=[(.86,)*3]*4)
    a, b = add(foot, mul(ax, .31)), add(foot, mul(ax, .31)); m.tube(DARK, a, add(S(1, .28), (0, 0, .1)), .02, n=4)
    skin = '#b9774f'; hip = (-.95, .98, .62); head = (-1.28, 1.72, .42); hand = (-.32, 1.5, .32)
    for dz in (-.02, .5): knee = (-.52, .55, .22+dz*.8); m.tube(skin, (-.05, .16, .1+dz), knee, .05, .065, n=5); m.tube(skin, knee, add(hip, (0, 0, dz*.2)), .065, .08, n=5)
    m.tube('#ff5f8f', hip, add(head, (.08, -.22, .02)), .13, .17, n=6, caps=True); m.ball(skin, head, .12); m.ball('#5b3a22', add(head, (-.03, .04, .02)), .125)
    for dz in (-.15, .3): m.tube(skin, add(head, (.05, -.28, dz*.6)), add(hand, (0, 0, dz)), .04, n=4)

@model('banner-plane', 'A small high-winged plane towing a banner')
def plane(m):
    R, W = '#e8452f', '#f7f4ec'; n = 8
    P = [(-3.3, .22, .1), (-2.6, .46, .0), (-1.2, .60, .05), (.6, .56, .05), (3.4, .14, .25)]; k = m.n(5, 8)
    ring = lambda z, r, y: [(r*cos(2*pi*i/k)*.85, y+r*sin(2*pi*i/k), z) for i in range(k)]
    for j, (a, b) in enumerate(zip(P, P[1:])):
        A, B = ring(*a), ring(*b)
        for i in range(k): q = [A[i], A[(i+1) % k], B[(i+1) % k], B[i]]; m.face(q, R if j == 0 or sin(2*pi*(i+.5)/k) < -.1 else W)
    m.face(ring(*P[0])[::-1], DARK); m.box('#9fc4d6', -.42, .42, .42, .86, -1.1, .5, 'd', taper=.1)
    m.box(W, -5.2, 5.2, .86, .98, -1.05, .45, top=W)
    for g in (-1, 1): m.box(R, *sorted((g*4.0, g*5.25)), .85, .99, -1.07, .47); m.tube(W, (g*.4, -.2, -.3), (g*2.4, .87, -.3), .035, n=4); m.tube(DARK, (g*.4, -.3, -.5), (g*.85, -.85, -.5), .04, n=4); m.lathe(DARK, [(0, 0), (.0, 0)], 4) if 0 else m.box(DARK, g*.85-.07, g*.85+.07, -1.1, -.65, -.72, -.28)
    m.box(R, -1.5, 1.5, .28, .35, 2.8, 3.5); m.box(R, -.04, .04, .3, 1.35, 2.75, 3.55, taper=.02)
    m.face([(-.95, -.05, -3.36), (.95, -.05, -3.36), (.95, .05, -3.36), (-.95, .05, -3.36)], '#55524c'); m.face([(.95, -.05, -3.36), (-.95, -.05, -3.36), (-.95, .05, -3.36), (.95, .05, -3.36)], '#55524c')
    # The banner on its line, tall enough to read from the road: its letters on both sides.
    z0, L, H = 12, 34, 4.2; m.tube(DARK, (0, .2, 3.5), (0, 0, z0), .02, n=3); nu = m.n(8, 18); A = lambda u: (u*3, 0, .12+.55*u)
    for i in range(nu):
        a, b = i/nu, (i+1)/nu; q = [(0, -H/2, z0+a*L), (0, -H/2, z0+b*L), (0, H/2, z0+b*L), (0, H/2, z0+a*L)]
        m.face(q, CREAM, 'flutter', vt=[A(a), A(b), A(b), A(a)])
        for y in (-H/2, H/2-.35): q = [(g, yy, z) for g, yy, z in ((.03, y, z0+a*L), (.03, y, z0+b*L), (.03, y+.35, z0+b*L), (.03, y+.35, z0+a*L))]; m.face(q, CORAL, 'flutter', vt=[A(a), A(b), A(b), A(a)]); m.face([(-.03, p[1], p[2]) for p in q], CORAL, 'flutter', vt=[A(a), A(b), A(b), A(a)])
    for g in (-1, 1): m.text(NAVY, 'CIAO VELORA', 2.5, lambda x, y: (g*.05, y-1.25, z0+L/2-g*x), w=.2, amp=lambda x, y: A((L/2-g*x)/L))

# ---- by the road
@model('gelato-van', 'An 80s ice-cream van, its hatch open to the road')
def van(m):
    A, B = '#f7b7c9', CREAM; W, z0, z1 = .98, -2.3, 2.2           # its near side (the hatch) at -x, nose at -z
    m.box(DARK, -W+.06, W-.06, .28, .5, z0+.1, z1-.05, 'u'); m.box(A, -W, W, .45, 1.12, z0+.05, z1, 'u'); m.box(CORAL, -W-.012, W+.012, 1.08, 1.16, z0+.03, z1+.012, 'ud')
    m.box(B, -W+.02, W-.02, 1.12, 2.35, -1.05, z1-.02, 'dn', top=WHITE); m.box(WHITE, -W-.05, W+.05, 2.33, 2.42, -1.15, z1+.05)
    P = [(-1.05, 1.12), (-1.75, 1.12), (-1.05, 2.33)]              # the raked windscreen and cab
    f = [(W-.04, 1.12, -1.85), (-W+.04, 1.12, -1.85), (-W+.1, 2.33, -1.1), (W-.1, 2.33, -1.1)]; m.face(f, WHITE); g = [(W-.14, 1.2, -1.835), (-W+.14, 1.2, -1.835), (-W+.18, 2.2, -1.215), (W-.18, 2.2, -1.215)]; m.face([add(p, (0, .01, -.02)) for p in g], '#5c7f8e')
    m.face([(W-.04, 1.12, -1.85), (W, 1.12, z0+.05), (-W, 1.12, z0+.05), (-W+.04, 1.12, -1.85)][::-1], shade(A, 1.03))
    for s in (-1, 1):
        q = [(s*(W-.03), 1.12, -1.85), (s*(W-.03), 1.12, -1.05), (s*(W-.03), 2.33, -1.05)]; m.face(q[::-1] if s < 0 else q, B); m.face([add(p, (s*.012, 0, 0)) for p in (q if s > 0 else q[::-1])], B)
        w = [(s*(W+.0), 1.2, -1.66), (s*W, 1.2, -1.12), (s*W, 2.1, -1.12)]; m.face([add(p, (s*.0, 0, 0)) for p in (w if s < 0 else w[::-1])][::-1], '#5c7f8e')
        for z in (-1.5, 1.35):
            c = (s*(W-.1), .33, z); m.tube(DARK, c, add(c, (s*.13, 0, 0)), .33, n=12, caps=True); m.tube(CHROME, add(c, (s*.131, 0, 0)), add(c, (s*.15, 0, 0)), .18, n=10, caps=True)
        m.tube('#fff6d8', (s*.68, .82, z0+.06), (s*.68, .82, z0-.0), .13, n=10, caps=True); m.box('#f08a2a', *sorted((s*.92, s*.80)), .60, .70, z0+.02, z0+.05)
        m.box('#c8202a', *sorted((s*.92, s*.74)), .62, .9, z1, z1+.02)
    m.box(CHROME, -W-.02, W+.02, .40, .52, z0-.08, z0+.08); m.box(CHROME, -W-.02, W+.02, .40, .52, z1-.05, z1+.09); m.box(DARK, -.42, .42, .70, .92, z0+.03, z0+.048)
    # The hatch: a lit counter inside, a striped awning over it, the menu.
    m.box('#6b5a50', -W-.0, -W+.012, 1.28, 2.1, -.35, 1.5, 'r'); m.box(WHITE, -W-.24, -W+.02, 1.2, 1.27, -.4, 1.55)
    for i in range(3): m.box((YELL, PINK, TURQ)[i], -W-.004, -W-.002, 1.36, 1.6, -.2+i*.5, .16+i*.5, 'r')
    k = m.n(4, 9)
    for i in range(k):
        a, b = lerp(-.45, 1.6, i/k), lerp(-.45, 1.6, (i+1)/k); c = CORAL if i % 2 == 0 else WHITE; q = [(-W-.72, 1.92, a), (-W-.72, 1.92, b), (-W-.0, 2.24, b), (-W-.0, 2.24, a)]
        m.face(q, c); m.face(q[::-1], shade(c, .7)); m.face([(-W-.72, 1.78, a), (-W-.72, 1.78, b), (-W-.72, 1.92, b), (-W-.72, 1.92, a)], shade(c, .95))
    m.text(CORAL, 'GELATO', .30, lambda x, y: (-W-.004, .60+y, .5+x), w=.2); m.text(CORAL, 'GELATO', .30, lambda x, y: (W+.004, 1.5+y, .5-x), w=.2)
    # The big cone on the roof.
    with m.at(0, 2.4, .5): m.lathe('#d99a4e', [(.05, 0), (.26, .72)], 10); m.lathe(None, [(.33, .70), (.36, .86), (.27, 1.05), (.29, 1.1), (.18, 1.28), (.02, 1.5)], 10, cols=[PINK, PINK, WHITE, WHITE, WHITE]); m.ball('#d5202f', (0, 1.52, 0), .09)

@model('scooter', 'A step-through motor scooter on its stand (paint)')
def scooter(m):
    g = (1, 1, 1); d = (.8,)*3
    for z in (-.62, .60): m.tube(DARK, (-.05, .22, z), (.05, .22, z), .22, n=12, caps=True); m.tube(CHROME, (-.055, .22, z), (.055, .22, z), .11, n=8, caps=True)
    def slab(P, w, mat='paint', c=g):         # an outline in (z, y), counter-clockwise seen from +x, w either side
        m.face([(w, y, z) for z, y in P][::-1], None, mat, cols=[c]*len(P)); m.face([(-w, y, z) for z, y in P], None, mat, cols=[c]*len(P))
        for a, b in zip(P, P[1:]+P[:1]): m.face([(w, a[1], a[0]), (w, b[1], b[0]), (-w, b[1], b[0]), (-w, a[1], a[0])], None, mat, cols=[mix(c, (1, 1, 1), .3)]*4)
    slab([(-.50, .26), (-.42, .26), (-.30, .98), (-.40, .98)], .19); slab([(-.44, .20), (.30, .20), (.30, .30), (-.40, .30)], .15, c=d)
    slab([(.16, .24), (.86, .30), (.92, .50), (.72, .72), (.22, .74)], .17); slab([(-.86, .34), (-.60, .47), (-.42, .40), (-.45, .28), (-.80, .28)][::-1], .075)
    m.box(DARK, -.13, .13, .74, .84, .16, .86, taper=.03); m.tube(CHROME, (-.32, 1.05, -.30), (.32, 1.05, -.30), .02, n=5, caps=True); m.box('#f4f1e6', -.085, .085, .93, 1.1, -.46, -.30, taper=.01); m.tube('#fff3c8', (0, 1.02, -.46), (0, 1.02, -.485), .07, n=8, caps=True)
    m.box('#c8202a', -.05, .05, .50, .58, .915, .94); m.tube(CHROME, (.10, .02, .22), (.12, .26, .14), .015, n=4); m.tube(CHROME, (-.10, .02, .22), (-.12, .26, .14), .015, n=4)
    if m.near:
        for s in (-1, 1): m.tube(CHROME, (s*.28, 1.06, -.30), (s*.33, 1.27, -.36), .008, n=3); m.ball(CHROME, (s*.33, 1.28, -.36), .05, n=5)

@model('fruit-stand', 'A roadside fruit stand under a striped awning, open to the road')
def fruit(m):
    W = 1.9
    for z in (-W, W): m.box(WOOD, -.55, -.47, -.3, 2.05, z-.04, z+.04, 'd'); m.box(WOOD, .85, .93, -.3, 2.55, z-.04, z+.04, 'd')
    k = m.n(6, 12)
    for i in range(k):
        a, b = lerp(-W-.2, W+.2, i/k), lerp(-W-.2, W+.2, (i+1)/k); c = CORAL if i % 2 == 0 else CREAM; q = [(-.95, 1.98, a), (-.95, 1.98, b), (1.0, 2.62, b), (1.0, 2.62, a)]
        m.face(q, c); m.face(q[::-1], shade(c, .68)); m.face([(-.95, 1.78, a), (-.95, 1.74, (a+b)/2), (-.95, 1.78, b), (-.95, 1.98, b), (-.95, 1.98, a)], shade(c, .95)); m.face([(-.95, 1.78, a), (-.95, 1.98, a), (-.95, 1.98, b), (-.95, 1.78, b)], shade(c, .6))
    m.box(shade(TURQ, .95), -.45, .85, -.1, .42, -W, W, 'd'); R = random.Random(7)
    F = [('#f58a1f', .075), ('#f7d62f', .065), ('#d8322b', .07), ('#6fae35', .075), ('#f3a33a', .06), ('#8a2f63', .055)]
    for row, (x, y) in enumerate(((-.42, .52), (.2, .86))):          # two steps of crates, tipped to the road
        for i in range(6 if m.near else 3):
            w = 2*W/(6 if m.near else 3); z = -W+w*(i+.5); c, r = F[(i+row*3) % 6]; h = .16
            P = lambda u, v, t: (x+.58*u, y+.24*u+t, z+(v-.5)*w*.92)
            m.face([P(0, 0, -.16), P(0, 1, -.16), P(0, 1, .03), P(0, 0, .03)], '#c79a62'); m.face([P(0, 0, 0), P(0, 1, 0), P(1, 1, 0), P(1, 0, 0)], shade(c, .62) if m.near else c)
            for v in (0, 1): q = [P(0, v, -.16), P(0, v, .03), P(1, v, .03), P(1, v, -.16)]; m.face(q if v else q[::-1], '#b98d58'); m.face(q[::-1] if v else q, '#b98d58')
            if m.near:
                for a in range(3):
                    for b in range(4): m.ball(c, P(.17+a*.31, .14+b*.24, r*.5+R.uniform(-.01, .02)), r*R.uniform(.92, 1.1), n=5)
    m.box('#8a6a45', .2, .85, .42, .72, -W, W, 'd')
    for i, z in enumerate((-1.25, -.7, .9)):                         # melons on the ground, a price board
        if m.near: m.ball(('#3f8a3a', '#d9b84a', '#3f8a3a')[i], (-.75, .14, z), .17, n=7)
    m.box(DARK, -.86, -.82, .02, .72, 1.25, 1.75); m.text(WHITE, 'FRUTTA', .10, lambda x, y: (-.864, .50+y, 1.5+x)); m.text(YELL, 'OGGI', .10, lambda x, y: (-.864, .28+y, 1.5+x))

BLOOM = {'magenta': ('#e0218a', '#f04fa8'), 'coral': ('#ee7a62', '#ffb09a'), 'white': ('#e6d2cc', '#f2e3dc'), 'pink': ('#f27fb2', '#ffb3d0'), 'violet': ('#8b4fd0', '#b07ae8')}
def bush(m, at, size, kind, seed, green='#4c7434', share=.82, n=26):
    """A flowering bush: a rounded mass of sprays standing as shingles do, dark leafy ones close in, right to the ground. A
    spray in a flower's colour is drawn as small blossoms among leaves (WorldShaders.leafCard: redder than it's green)."""
    R = random.Random(seed); X, H, Z = size; mid = add(at, (0, H*.36, 0)); q = n if m.near else max(4, n//3); k = m.n(6, 3) if n > 12 else m.n(3, 2)
    for i in range(k):          # its inside
        a = 2*pi*i/k+.4; m.leaf(add(at, (cos(a)*X*.38, H*(.30+.18*(i % 2)), sin(a)*Z*.38)), (cos(a), .2, sin(a)), max(X, Z)*1.15, H*.72, shade(green, .62), R.uniform(-.4, .4), 2, mid)
    phase = R.uniform(0, 6.3); lump = lambda a: 1+.09*sin(2*a+phase)+.07*sin(3*a+2*phase)
    for i in range(q):
        y = lerp(-.55, .97, ((i+.5)/q)**.92); a = i*2.39996+phase; h = math.sqrt(1-max(0, y)**2)*(1 if y > 0 else lerp(1, .86, -y/.55)); g = lump(a); d = (cos(a)*h, y, sin(a)*h)
        p = add(mid, (d[0]*X*.80*g, y*(H*.56 if y > 0 else H*.42)*(.94+.06*g), d[2]*Z*.80*g)); w = (X+Z)/2*R.uniform(.56, .74)*(1 if m.near else 1.55)
        fl = y > -.42 and R.random() < share; c = mix(*BLOOM[kind], R.random()) if fl else shade(green, R.uniform(.85, 1.15))
        m.leaf(p, (d[0]+R.uniform(-.25, .25), d[1]*.55+.08, d[2]+R.uniform(-.25, .25)), w, w, shade(c, lerp(.80, 1.0, (y+.55)/1.5)), R.uniform(-.7, .7), R.choice((0, 2, 2)), mid)
for k in ('pink', 'coral', 'white'):
    model(f'oleander-{k}', f'An oleander in {k} flower')(lambda m, k=k: bush(m, (0, 0, 0), (1.0, 1.75, 1.0), k, 'o'+k, n=32))
@model('bougainvillea-wall', 'Nine metres of whitewashed wall, magenta flowers falling over it, pots at its foot')
def wall(m):
    L, H, w = 9, 1.75, '#f5efe2'; k = 6
    for i in range(k):
        a, b = lerp(-L/2, L/2, i/k), lerp(-L/2, L/2, (i+1)/k)
        for x, g in ((-.17, 1), (.17, -1)): q = [(x, -.4, a), (x, -.4, b), (x, H, b), (x, H, a)]; m.face(q[::g], None, 'drape', cols=[shade(w, .80), shade(w, .80), rgb(w), rgb(w)][::g])
        q = [(-.23, H, a), (-.23, H, b), (-.23, H+.09, b), (-.23, H+.09, a)]; m.face(q, '#c9714a', 'drape'); m.face([(p[0]+.46, *p[1:]) for p in q][::-1], '#c9714a', 'drape'); m.face([(-.23, H+.09, a), (-.23, H+.09, b), (.23, H+.09, b), (.23, H+.09, a)], '#d98259', 'drape')
    for z in (-L/2, L/2): q = [(-.17, -.4, z), (.17, -.4, z), (.17, H, z), (-.17, H, z)]; m.face(q[::1 if z > 0 else -1], w, 'drape')
    R = random.Random(3)
    for i, (z, r, d) in enumerate(((-3.1, 1.25, 1.15), (-1.3, 1.0, .75), (.9, 1.3, 1.3), (2.9, 1.05, .8))):   # heaped on the coping, falling down the front
        for j in range(26 if m.near else 8):
            t = R.random(); a = R.uniform(-1, 1); zz = z+a*r*(1-.35*t); y = H+.42*(1-a*a)-t*(d+.35)*(1-.4*a*a); x = -.22-.32*sin(pi*min(1, t*1.1+.12))+(R.uniform(0, .35) if t < .2 else 0)
            c = mix(*BLOOM['magenta'], R.random()) if R.random() < .84 else shade('#4c7434', R.uniform(.8, 1.15)); s = R.uniform(.5, .74)*(1 if m.near else 1.7); m.leaf((x, y, zz), (-1, .3-t*.3, R.choice((-1, 1))*R.uniform(.2, 1.3)), s, s, shade(c, lerp(1.0, .82, t)), R.uniform(-.8, .8), R.choice((0, 2, 2)), (.55, y-.35, lerp(zz, z, .5)))
    for z, c in ((-4.0, 'coral'), (-.25, 'white'), (3.95, 'coral')):
        with m.at(-.62, 0, z): m.lathe('#c4643c', [(.17, -.08), (.25, .36), (.28, .36), (.28, .43), (.22, .43)], 9)
        bush(m, (-.62, .38, z), (.34, .55, .34), c, z, n=9)

@model('sea-wall', 'Four metres of low white sea wall: a coping on short pillars, the sea between them, a pier at its start')
def sea_wall(m):
    # Runs down +z from its start, +x to the sea; its foot goes well into the bank.
    L, w, cap, band = 4, '#f4efe4', '#fbf8f0', '#23b3b8'
    def bar(x, y0, y1, c, top, foot=.8):
        m.box(c, -x, x, y0, y1, 0, L, skip='nd' if y0 < 0 else 'n', top=top)
    bar(.17, -.8, .18, w, shade(w, .93))
    if m.near:
        n = 8
        for i in range(n):
            z = .5+(L-.55)*i/(n-1)*.96
            m.box(shade(w, .97), -.075, .075, .18, .46, z-.085, z+.085, skip='ud')
        bar(.20, .46, .58, cap, cap)
        for x, g in ((-.203, 1), (.203, -1)): m.face([(x, .49, 0), (x, .49, L), (x, .53, L), (x, .53, 0)][::g], band)
    else:
        bar(.10, .18, .46, shade(w, .74), w); bar(.20, .46, .58, cap, cap)
    m.box(w, -.25, .25, -.8, .66, -.02, .40, skip='d'); m.box('#ee6a50', -.29, .29, .66, .73, -.06, .44, skip='' if m.near else 'd')
@model('sunflowers', 'Six metres of sunflowers in rows, facing the road')
def sunflowers(m):
    R = random.Random(11)
    for r in range(4 if m.near else 3):
        for i in range(12 if m.near else 8):
            z = lerp(-2.9, 2.9, (i+.5*(r % 2)+.25)/(12 if m.near else 8))+R.uniform(-.1, .1); x = -1.3+r*(.85 if m.near else 1.2)+R.uniform(-.12, .12); h = R.uniform(1.35, 1.75)+r*.08; q = lambda x, y, z: (x, y, z)
            P = [(x, 0, z-.03), (x, 0, z+.03), (x-.05, h, z+.02), (x-.05, h, z-.02)]; m.face(P, '#5d8a35', 'drape'); m.face(P[::-1], '#4d7a2d', 'drape')
            for y, g in ((h*.35, 1), (h*.55, -1), (h*.75, 1)) if m.near else ((h*.5, 1),):
                a = R.uniform(-.5, .5); w = .34 if m.near else .5; L = [(x-.02, y, z), (x-.14-a*.1, y+.10, z+g*w*.5), (x-.05, y-.06, z+g*w), (x+.10, y+.07, z+g*w*.5)]; c = shade('#5f9238', R.uniform(.8, 1.15)); m.face(L, c, 'drape'); m.face(L[::-1], shade(c, .8), 'drape')
            c = (x-.10, h+.05, z); k = 8 if m.near else 5; s = R.uniform(.17, .22)*(1 if m.near else 1.25); n = unit((-1, .28, R.uniform(-.3, .3))); u = unit(cross((0, 1, 0), n)); v = cross(n, u)
            O = lambda q, e: [add(add(c, mul(n, e)), add(mul(u, q*cos(2*pi*j/k)), mul(v, q*sin(2*pi*j/k)))) for j in range(k)]
            m.face(O(s, 0), shade('#ffc814', R.uniform(.92, 1.05)), 'drape'); m.face(O(s, 0)[::-1], '#7c8f2f', 'drape'); m.face(O(s*.48, .02), '#5a3214', 'drape')
@model('lavender-rows', 'Six metres of lavender in five rows')
def lavender(m):
    R = random.Random(5); k = m.n(4, 14)
    for r in range(5):
        x = -2+r*1.0; H = [R.uniform(.42, .62) for _ in range(k+1)]; Wd = [R.uniform(.28, .38) for _ in range(k+1)]
        S = lambda i: [(x-Wd[i], 0, lerp(-3, 3, i/k)), (x-Wd[i]*.85, H[i]*.6, lerp(-3, 3, i/k)), (x, H[i], lerp(-3, 3, i/k)), (x+Wd[i]*.85, H[i]*.6, lerp(-3, 3, i/k)), (x+Wd[i], 0, lerp(-3, 3, i/k))]; C = ['#5c6b45', '#7a55b8', '#a27be0', '#7a55b8', '#5c6b45']
        for i in range(k):
            A, B = S(i), S(i+1); t = R.uniform(.88, 1.1)
            for j in range(4): m.face([A[j], B[j], B[j+1], A[j+1]], None, 'drape', cols=[shade(C[j], t), shade(C[j], t), shade(C[j+1], t), shade(C[j+1], t)])
            if m.near:
                for _ in range(3): z = lerp(-3, 3, (i+R.random())/k); q = x+R.uniform(-.25, .25); h = H[i]+R.uniform(.04, .16); w = .035; P = [(q, h-.3, z-w), (q, h-.3, z+w), (q-.02, h, z)]; m.face(P, '#8f66d6', 'drape'); m.face(P[::-1], '#7a55b8', 'drape')
        for i in (0, k): A = S(i); m.face(A if i else A[::-1], '#66518f', 'drape')

@model('tent-80s', 'A ridge tent, its porch open to the road (paint, accent)')
def tent(m):
    W, L, H = 1.15, 1.35, 1.55; g = lambda k: [(k,)*3]*4
    for s in (-1, 1):
        q = [(-L, 0, s*W), (L, 0, s*W), (L, H, 0), (-L, H, 0)]; q = q if s > 0 else q[::-1]; m.face(q, None, 'paint', cols=g(1)); m.face(q[::-1], None, 'paint', cols=g(.6))
        b = [(-L, .0, s*(W+.02)), (L, .0, s*(W+.02)), (L, .30, s*(W-.20)), (-L, .30, s*(W-.20))]; b = [add(p, (0, .01, s*.012)) for p in b]; m.face(b if s > 0 else b[::-1], None, 'accent', cols=g(.95))
        f = [(-L, 0, s*W), (-L, H, 0), (-L-.35, .0, s*(W+.12))]; m.face(f, None, 'accent', cols=g(1)[:3]); m.face(f[::-1], None, 'accent', cols=g(.75)[:3])
        for x in (-L, L): m.tube(WHITE, (x, H, 0), (x+(-1.3 if x < 0 else 1.3), 0, 0), .008, n=3)
    m.face([(L, 0, W), (L, 0, -W), (L, H, 0)], None, 'accent', cols=g(.95)[:3]); m.face([(-L+.5, 0, -W), (-L+.5, 0, W), (-L+.5, H, 0)], '#3a2a24'); m.tube(CHROME, (-L, 0, 0), (-L, H+.06, 0), .02, n=5)
@model('volley-net', 'A beach volleyball net, its lines, a ball')
def volley(m):
    for z in (-4, 4): m.tube(YELL, (0, -.3, z), (0, 2.5, z), .05, n=6, caps=True)
    n = m.n(4, 16)
    for y0, y1, c in ((2.36, 2.43, WHITE), (1.5, 1.55, WHITE)): q = [(0, y0, -4), (0, y0, 4), (0, y1, 4), (0, y1, -4)]; m.face(q, c); m.face(q[::-1], c)
    for i in range(n+1): z = lerp(-4, 4, i/n); q = [(0, 1.52, z-.012), (0, 1.52, z+.012), (0, 2.4, z+.012), (0, 2.4, z-.012)]; m.face(q, CREAM); m.face(q[::-1], CREAM)
    for y in (1.75, 1.98, 2.2) if m.near else (): q = [(0, y, -4), (0, y, 4), (0, y+.02, 4), (0, y+.02, -4)]; m.face(q, CREAM); m.face(q[::-1], CREAM)
    m.ball(YELL, (-1.6, .14, 1.4), .14)
@model('towels', 'Three beach towels, a cool box and a beach ball')
def towels(m):
    for x, z, yaw, a, b in ((0, -1.3, 12, CORAL, CREAM), (.3, .1, -8, TURQ, YELL), (-.1, 1.5, 6, PINK, WHITE)):
        with m.at(x, 0, z, yaw):
            k = m.n(3, 6)
            for i in range(k): u, v = lerp(-.95, .95, i/k), lerp(-.95, .95, (i+1)/k); m.face([(u, .03, .45), (v, .03, .45), (v, .03, -.45), (u, .03, -.45)], a if i % 2 == 0 else b, 'drape')
    with m.at(-1.3, 0, -.5, 25): m.box('#2e7fd0', -.27, .27, 0, .28, -.18, .18, 'd'); m.box(WHITE, -.29, .29, .28, .35, -.2, .2)
    C = [CORAL, WHITE, YELL, WHITE, TURQ, WHITE]; n = 6
    for i in range(n):
        for j in range(4): T = lambda i, j: (cos(2*pi*i/n)*sin(pi*j/4), -cos(pi*j/4), sin(2*pi*i/n)*sin(pi*j/4)); q = [T(i+1, j), T(i, j), T(i, j+1), T(i+1, j+1)]; q = q[1:] if j == 0 else q[:3] if j == 3 else q; m.face([add((-1.2, .2, 1.0), mul(p, .2)) for p in q], C[i], N=q)

# ---- outside a town's shops (a map's kit, city-kit.json's `shop.*`): backs to the wall at +z, fronts to the street at -z
@model('shop-awning', "A shop's awning in two colours (paint, accent) over a front 5.5 m wide: its wall at z 0, its foot the pavement")
def awning(m):
    W, n, z, y0, y1 = 2.36, 13, -1.15, 2.62, 2.20
    for i in range(n):
        a, b = lerp(-W, W, i/n), lerp(-W, W, (i+1)/n); mat = 'paint' if i % 2 == 0 else 'accent'; c = (a+b)/2
        m.face([(b, y1, z), (a, y1, z), (a, y0, 0), (b, y0, 0)], None, mat, cols=[(.94,)*3]*2+[(1,)*3]*2)
        V = [(a, y1, z), (b, y1, z), (b, y1-.17, z-.015), (c, y1-.24, z-.02), (a, y1-.17, z-.015)]
        m.face(V if m.near else [(a, y1, z), (b, y1, z), (b, y1-.2, z), (a, y1-.2, z)], None, mat, cols=[(.88,)*3]*(5 if m.near else 4))
        if m.near:
            m.face([(a, y1, z), (b, y1, z), (b, y0, 0), (a, y0, 0)], None, mat, cols=[(.55,)*3]*4); m.face(V[::-1], None, mat, cols=[(.55,)*3]*5)
    for g in (-1, 1):
        q = [(g*W, y1, z), (g*W, y0, 0), (g*W, y1, 0)]; m.face(q if g < 0 else q[::-1], None, 'paint', cols=[(.8,)*3]*3)
        if m.near: m.face(q[::-1] if g < 0 else q, None, 'paint', cols=[(.5,)*3]*3); m.tube(CHROME, (g*(W-.06), 1.95, -.02), (g*(W-.06), y1+.02, z+.05), .014, n=3)

def aboard(m, x, z, col, words, yaw=0):
    """A chalkboard on its feet, its words to the street."""
    with m.at(x, 0, z, yaw):
        for g in (1, -1):
            P = lambda u, y: (u*g, y, g*(-.20+.17*y/.95)); m.face([P(.28, 0), P(-.28, 0), P(-.28, .95), P(.28, .95)], col)
            m.face([(p[0], p[1], p[2]-g*.008) for p in (P(.23, .12), P(-.23, .12), P(-.23, .88), P(.23, .88))], '#23302c')
        for i, (w, c) in enumerate(words): m.text(c, w, .088, lambda u, y, i=i: (-u, .68-i*.2+y, -.215+.17*(.68-i*.2+y)/.95), w=.22)

def chair(m, x, z, col, yaw):
    with m.at(x, 0, z, yaw):
        m.box(col, -.19, .19, .43, .47, -.19, .19, top=shade(col, 1.1))
        for a in (-1, 1): m.tube(shade(col, .8), (a*.18, 0, .20), (a*.17, .88, .17), .014, n=4); m.tube(shade(col, .8), (a*.18, 0, -.18), (a*.17, .44, -.16), .013, n=3)
        for y in (.62, .78) if m.near else (.70,): m.box(col, -.18, .18, y, y+.09, .165, .185)
@model('shop-cafe', 'Two cafe tables and their chairs by a window, cups and a carafe on them')
def cafe(m):
    for x, c, d in ((-.80, CORAL, 14), (.80, TURQ, -10)):
        with m.at(x, 0, 0):
            m.lathe(WHITE, [(.32, .715), (.32, .745), (.001, .746)], n=12); m.tube(DARK, (0, .02, 0), (0, .72, 0), .022, n=5); m.lathe(DARK, [(.2, 0), (.17, .03), (.001, .05)], n=8)
            chair(m, -.48, .04, c, 90+d); chair(m, .48, -.02, c, -90+d)
            if m.near:
                for u, v, k in ((-.13, .06, CREAM), (.12, -.08, YELL)): m.tube(k, (u, .748, v), (u, .81, v), .03, .035, n=6, caps=True)
                m.tube('#7fb8a4', (.03, .748, .15), (.03, .93, .15), .04, .022, n=6, caps=True)
@model('shop-flowers', "A florist's stepped stand, buckets of cut flowers on it")
def flowerstand(m):
    m.box('#3f6b52', -1.2, 1.2, 0, .22, -.42, .02, 'd', top='#4d7f63'); m.box('#3f6b52', -1.2, 1.2, 0, .52, .02, .42, 'd', top='#4d7f63'); R = random.Random(5)
    C = ['#e8406a', '#ffd23c', '#ffffff', '#ff8a3c', '#a86bd0', '#f7b7c9', '#d02a3a', '#fff0a8', '#f2738c', '#ffffff']
    for r, (y, z, n) in enumerate(((.22, -.2, 5), (.52, .22, 5))):
        for i in range(n):
            x = -.96+i*.48+R.uniform(-.03, .03); c = C[(i+r*5) % 10]
            with m.at(x, 0, z): m.lathe(('#c2cbd0', '#8fa9a4')[(i+r) % 2], [(.11, y), (.15, y+.27)], n=8)
            for k in range(m.n(1, 2)):
                a = R.uniform(0, 6.3); q = .10 if m.near else 0
                m.ball(shade('#4a8a40', R.uniform(.8, 1.1)), (x+cos(a)*q, y+.36, z+sin(a)*q), .11 if m.near else .17, n=5, seed=k)
            for k in range(m.n(1, 6)):
                a = k*2.4; q = .13*math.sqrt(k/5) if m.near else 0; m.ball(mix(c, WHITE, R.uniform(0, .25)), (x+cos(a)*q, y+.50+.07*(1-k/5), z+sin(a)*q), .065 if m.near else .16, n=5, seed=k+9)
@model('shop-bread', "A baker's table of loaves and a chalkboard")
def breadtable(m):
    m.box(WOOD, -1.15, .35, .70, .76, -.32, .32, top='#c79a62'); m.box(CREAM, -1.13, .33, .34, .70, -.325, -.31, 'd'); R = random.Random(8)
    for x in (-1.08, .28):
        for z in (-.26, .26): m.box(WOOD, x-.03, x+.03, 0, .70, z-.03, z+.03, 'ud')
    for i in range(3):
        x = -.92+i*.50; m.box('#a9743c', x-.20, x+.20, .76, .90, -.24, .24, 'd', top='#7a5028')
        for k in range(m.n(2, 5)):
            c = R.choice(('#d9974a', '#c67f38', '#e8b56a'))
            if i == 1: m.tube(c, (x-.15+k*.075, .88, .2), (x-.15+k*.075, 1.12, -.26), .036, n=5, caps=True)
            else: m.ball(c, (x+R.uniform(-.1, .1), .93, -.16+k*.08), .10, .7, n=6)
    aboard(m, .80, -.12, WOOD, (('PAN', YELL), ('CALDO', WHITE)), 8)
@model('shop-gelato', 'A cone as tall as a child, for a gelato bar, and its chalkboard')
def bigcone(m):
    m.lathe(DARK, [(.24, 0), (.24, .06), (.001, .07)], n=10); m.lathe('#d99a4e', [(.05, .06), (.25, .92)], n=10); m.lathe('#e8b56a', [(.27, .88), (.29, .98), (.25, 1.0)], n=10)
    for y, r, c in ((1.10, .27, PINK), (1.36, .22, '#fff3dc'), (1.58, .16, '#bfe3b4')): m.ball(c, (0, y, 0), r, .85, n=m.n(6, 10))
    m.ball('#d02a3a', (.02, 1.75, 0), .05, n=5); aboard(m, 1.0, -.05, WHITE, (('DUE', PINK), ('GUSTI', WHITE)), -6)
@model('shop-surf', 'Four surfboards stood on a rail outside a shop')
def boards(m):
    m.box(WOOD, -.95, .95, .74, .80, .10, .15); m.box(WOOD, -.95, .95, .05, .11, .00, .30)
    for x in (-.92, .92): m.box(WOOD, x-.03, x+.03, 0, .8, .06, .12)
    for i, (c, d, h) in enumerate(((CORAL, CREAM, 1.95), (CREAM, TURQ, 1.8), (YELL, NAVY, 2.0), (TURQ, WHITE, 1.85))):
        x = -.69+i*.46; n = m.n(4, 8); w = lambda t: .215*math.sin(pi*min(1, .06+t*.92))**.62; Z = lambda t: -.10+.14*t
        for j in range(n):
            a, b = j/n, (j+1)/n; k = d if .42 < (a+b)/2 < .62 else c; q = [(x+w(a), .11+a*h, Z(a)), (x-w(a), .11+a*h, Z(a)), (x-w(b), .11+b*h, Z(b)), (x+w(b), .11+b*h, Z(b))]
            m.face(q, k); m.face([(p[0], p[1], p[2]+.05) for p in q][::-1], shade(k, .8))
            for g in (-1, 1): e = [(x+g*w(a), .11+a*h, Z(a)), (x+g*w(b), .11+b*h, Z(b)), (x+g*w(b), .11+b*h, Z(b)+.05), (x+g*w(a), .11+a*h, Z(a)+.05)]; m.face(e if g > 0 else e[::-1], shade(k, .9))
@model('shop-fish', "A fishmonger's slab of ice tipped to the street, the catch on it")
def slab(m):
    m.box('#2f7fb0', -1.1, 1.1, 0, .62, -.30, .38, 'd'); R = random.Random(4); P = lambda u, v, t=0: (lerp(1.12, -1.12, u), lerp(.66, .98, v)+t, lerp(-.42, .42, v))
    m.face([P(0, 0), P(1, 0), P(1, 1), P(0, 1)], '#e6f1f5'); m.face([P(0, 0, -.09), P(1, 0, -.09), P(1, 0), P(0, 0)], '#c4ccd1')
    for g in (0, 1): q = [P(g, 0), P(g, 1), (P(g, 1)[0], .55, .42), (P(g, 0)[0], .55, -.42)]; m.face(q if g == 0 else q[::-1], '#aab6bc')
    for r in range(3):
        for i in range(m.n(4, 7)):
            u, v = (i+.6+.3*(r % 2))/m.n(4.6, 7.6), .18+r*.30; c = R.choice(('#7f97a6', '#e8876a', '#5f7c8c', '#d9a06a'))
            k = .15; O = [(-1, 0), (-.45, .07), (.2, .065), (.62, .012), (1, .075), (1, -.075), (.62, -.012), (.2, -.065), (-.45, -.07)]
            Q = [P(u+a*k/2.24*.98, v+b/.9, .02) for a, b in O]; m.face([Q[8], Q[7], Q[6], Q[3], Q[2], Q[1], Q[0]], None, cols=[mix(c, WHITE, .6)]*3+[c]*4); m.face([Q[5], Q[4], Q[3], Q[6]], c)
    for u in (.12, .5, .88): m.box(DARK, P(u, 1)[0]-.12, P(u, 1)[0]+.12, 1.0, 1.18, .36, .375); m.text(WHITE, '80', .10, lambda x, y, u=u: (P(u, 1)[0]-x, 1.04+y, .352), w=.2)
@model('shop-books', "A bookseller's two barrows of paperbacks")
def barrows(m):
    R = random.Random(6); C = [CORAL, TURQ, YELL, PINK, NAVY, CREAM, '#3f7f5c', '#7a2430', '#8fb6c8', '#f08a3c']
    for x in (-.68, .68):
        m.box('#234d3c', x-.60, x+.60, .42, .60, -.30, .30, top='#1a3a2e')
        for g in (-.5, .5): m.box('#234d3c', x+g-.03, x+g+.03, 0, .42, -.24, -.18, 'ud'); m.box('#234d3c', x+g-.03, x+g+.03, 0, .42, .18, .24, 'ud')
        for r in range(2):
            u = x-.56; y, z = .60+r*.10, -.16+r*.28
            while u < x+.50:
                w = R.uniform(.035, .07) if m.near else .22; h = R.uniform(.17, .24); m.box(R.choice(C), u, u+w, y-.05, y+h, z-.09, z+.07, 'ds'); u += w+.004

# ---- small birds, seen in the air: a body, a tail and two wings that beat
def bird(m, span, body, back, wing, tip, tail, beak, fork=0):
    k = span/2; P = [(-.42, .035), (-.33, .085), (-.05, .11), (.22, .05)]; n = m.n(3, 5)
    for (za, ra), (zb, rb) in zip(P, P[1:]):
        for i in range(n):
            a, b = 2*pi*i/n, 2*pi*(i+1)/n; q = [(ra*cos(a), ra*sin(a), za), (rb*cos(a), rb*sin(a), zb), (rb*cos(b), rb*sin(b), zb), (ra*cos(b), ra*sin(b), za)]
            m.face([mul(p, k/.5) for p in q[::-1]], body if sin((a+b)/2) < .2 else back)
    c = lambda x, y, z: mul((x, y, z), k/.5); m.face([c(.03, 0, -.41), c(-.03, 0, -.41), c(0, -.01, -.50)], beak)
    for s_ in ((-1, 1) if fork else (0,)): m.face([c(-.03, .03, .2), c(.03, .03, .2), c(.05+s_*fork, .02, .2+tail), c(-.05+s_*fork, .02, .2+tail)], back, 'flutter', vt=[(0, 0, 0)]*4)
    for g in (-1, 1):
        A = [(.06, .05, -.16), (.55, .10, -.24), (1.0, .06, -.02)]; B = [(.06, .05, .12), (.55, .09, .06), (1.0, .06, .02)]; W = [0, .45, .95]
        for i in range(2):
            q = [(A[i], W[i]), (A[i+1], W[i+1]), (B[i+1], W[i+1]), (B[i], W[i])]; m.face([(g*p[0]*k, p[1]*k/.5, p[2]*k/.5) for p, _ in q], None, 'flutter', cols=[wing, tip if i else wing, tip if i else wing, wing], vt=[(0, 0, w) for _, w in q])
@model('swallow', 'A swallow in flight')
def swallow(m): bird(m, .36, '#efe3d2', '#22345c', '#263a66', '#1c2436', .22, '#2a2a2e', .07)
@model('pigeon-flying', 'A pigeon in flight')
def pigeon(m): bird(m, .66, '#8d95a3', '#6f7889', '#a3abb8', '#4a505c', .16, '#5a5a60')
@model('parakeet-flying', 'A ring-necked parakeet in flight')
def parakeet(m): bird(m, .46, '#8fd13f', '#4fae34', '#5fbb3a', '#2c5f34', .55, '#c8202a')

if __name__ == '__main__':
    want = sys.argv[1:]
    for name, (fn, note) in ALL.items():
        if want and name not in want: continue
        r = []
        for near in (True, False): m = M(near); fn(m); r.append(m.write(name+('' if near else '.far'), f'{note} (base:{name})'))
        print(f'{name:22s} full {r[0]:5d}  far {r[1]:5d}')
