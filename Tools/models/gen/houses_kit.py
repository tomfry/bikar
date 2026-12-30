"""The parts Bikar's village houses are built of (houses.py lays them out): walls with real openings, windows with
reveals, sills, architraves and shutters, doors, tiled roofs with thickness, ridge tiles, gutters, chimneys, balconies,
awnings, plants and trees, each at three levels of detail (L: 0 far, 1 full, 2 hi). Plain python3, no dependencies.

Metres, +y up, the front towards -z. Colours are sRGB; a `paint-...` face's colour is only its shade (AGENTS.md,
"villages.json": the house's look gives the colour)."""
import contextlib, math, os, random, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import split_faces

FLAT = (0.97, 0.97, 0)          # the engine lays a whole drawn window over a pane whose corners all carry this
WOOD = 'build-battens-battens'  # boards whichever way a face lies, in the vertex colour
IRON, ZINC, POT = '#2b2c30', '#7b7870', '#b0623f'
GLASS = '#2a3743'

def hexc(h): return tuple(int(h[i:i+2], 16)/255 for i in (1, 3, 5))
def sub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def add(a, b): return (a[0]+b[0], a[1]+b[1], a[2]+b[2])
def mul(a, k): return (a[0]*k, a[1]*k, a[2]*k)
def dot(a, b): return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def unit(a): l = math.sqrt(dot(a, a)) or 1; return mul(a, 1/l)
def lerp(a, b, t): return tuple(x+(y-x)*t for x, y in zip(a, b))

MODE = 'back'   # which walls are drawn flat, their windows and doors laid on: 'none' (hi), 'back' (full), 'sides', 'all' (lite)
LOW = -4.5      # how far down a house's footing goes
STEP = -.17     # the landing before a door: just under the ground on a level plot

def plain(f):
    """A part the lite houses take from the far ones."""
    def g(m, *a, **k):
        if not m.lite: return f(m, *a, **k)
        m.L = 0
        try: return f(m, *a, **k)
        finally: m.L = 1
    return g

class Mesh:
    def __init__(s, name, L, lite=False):
        s.L, s.lite, s.faces, s.order = L, lite, {}, []; s.stands = []; s.seat = None
        s.base = {WOOD: '#6b4c33', 'build-rubble-screed': '#9a9186'}  # what a bare shade multiplies on these
        s.rng = random.Random(name)
    @contextlib.contextmanager
    def stand(s, x, z):
        """What's built inside stands on its own ground, under (x, z): a `stand` part."""
        keep = s.faces, s.order; s.faces, s.order = {}, []
        yield
        if s.faces: s.stands.append((x, z, s.faces, s.order))
        s.faces, s.order = keep
    def face(s, mat, pts, col, out=None, vt=None, vn=None):
        """One polygon. col: '#hex', a shade, or one of either per corner. out: which way it faces (to wind it)."""
        n = len(pts)
        cs = col if isinstance(col, list) else [col]*n
        b = hexc(s.base[mat]) if mat in s.base else (1, 1, 1)
        cs = [c if isinstance(c, tuple) else hexc(c) if isinstance(c, str) else mul(b, c) for c in cs]
        vt = vt if isinstance(vt, list) else [vt]*n; vn = vn or [None]*n
        keep = [i for i in range(n) if max(abs(a-b) for a, b in zip(pts[i], pts[i-1])) > 1e-5]
        if len(keep) < 3: return
        q = [pts[i] for i in keep]
        if out is not None:
            m = (0, 0, 0)
            for i in range(1, len(q)-1): m = add(m, cross(sub(q[i], q[0]), sub(q[i+1], q[0])))
            if dot(m, out) < 0: keep.reverse()
        if mat not in s.faces: s.faces[mat] = []; s.order.append(mat)
        s.faces[mat].append([(pts[i], tuple(min(1, max(0, x)) for x in cs[i]), vt[i], vn[i]) for i in keep])
    def tris(s): return sum(len(f)-2 for d in [s.faces]+[q[2] for q in s.stands] for fs in d.values() for f in fs)
    def write(s, path, head):
        V, T, N, out = {}, {}, {}, []
        def idx(d, k): return d.setdefault(k, len(d)+1)
        def part(faces, order, x, z):
            for m in order:
                out.append('usemtl '+m)
                for f in faces[m]:
                    w = []
                    for p, c, t, n in f:
                        a = idx(V, tuple(round(v, 3)+0.0 for v in (p[0]-x, p[1], p[2]-z))+tuple(round(v, 2) for v in c))
                        b = idx(T, tuple(round(v, 3) for v in t)) if t else ''
                        e = idx(N, tuple(round(v, 2)+0.0 for v in n)) if n else ''
                        w.append(f'{a}/{b}/{e}' if e else f'{a}/{b}' if b else str(a))
                    if len({q.split('/')[0] for q in w}) > 2: out.append('f '+' '.join(w))
        part(s.faces, s.order, 0, 0)
        for x, z, faces, order in s.stands: out.extend(['o stand', '# pivot %g 0 %g' % (x, z)]); part(faces, order, x, z)
        rows = ['# '+h for h in head]
        for tag, d in (('v', V), ('vt', T), ('vn', N)): rows += [tag+' '+' '.join('%g' % x for x in k) for k in d]
        with open(path, 'w') as o: o.write('\n'.join(rows+out)+'\n')
        split_faces.fix(path, True, None)

class Wall:
    """A frame on a wall: u along it, y up, d out of it."""
    def __init__(s, o, u, n, flat=None): s.o, s.u, s.n = o, u, n; s.flat = MODE == 'all' if flat is None else flat
    def out(s, d): return Wall(s.p(0, 0, d), s.u, s.n, True)
    def p(s, u, y, d=0): return (s.o[0]+s.u[0]*u+s.n[0]*d, s.o[1]+y, s.o[2]+s.u[2]*u+s.n[2]*d)

def sides(cx, cz, W, D):
    """The four walls of a W (x) by D (z) block: front (-z), back, left (-x), right."""
    x, z = (1, 0, 0), (0, 0, 1)
    b, e = MODE in ('back', 'sides', 'all'), MODE in ('sides', 'all')
    return (Wall((cx, 0, cz-D/2), x, (0, 0, -1)), Wall((cx, 0, cz+D/2), x, z, b),
            Wall((cx-W/2, 0, cz), z, (-1, 0, 0), e), Wall((cx+W/2, 0, cz), z, x, e))

def fbox(m, F, mat, u0, u1, y0, y1, d0, d1, k=1, skip='b', taper=0):
    """A box on a wall; skip: b its back, f front, t top, o bottom, l, r its ends. taper draws its front in at the top."""
    P = F.p; up = (0, 1, 0); q = lambda a: tuple(-x for x in a)
    def f(c, pts, out):
        if c not in skip: m.face(mat, pts, k, out)
    e = d1-taper
    f('f', [P(u0, y0, d1), P(u1, y0, d1), P(u1, y1, e), P(u0, y1, e)], F.n)
    f('b', [P(u0, y0, d0), P(u1, y0, d0), P(u1, y1, d0), P(u0, y1, d0)], q(F.n))
    f('t', [P(u0, y1, d0), P(u1, y1, d0), P(u1, y1, e), P(u0, y1, e)], up)
    f('o', [P(u0, y0, d0), P(u1, y0, d0), P(u1, y0, d1), P(u0, y0, d1)], q(up))
    f('l', [P(u0, y0, d0), P(u0, y0, d1), P(u0, y1, e), P(u0, y1, d0)], q(F.u))
    f('r', [P(u1, y0, d0), P(u1, y0, d1), P(u1, y1, e), P(u1, y1, d0)], F.u)

def box(m, mat, c, size, k=1, yaw=0, skip='o'):
    """A box standing on c (its bottom's middle)."""
    a, b = math.cos(yaw), math.sin(yaw)
    F = Wall(c, (a, 0, -b), (-b, 0, -a))
    fbox(m, F, mat, -size[0]/2, size[0]/2, 0, size[1], -size[2]/2, size[2]/2, k, skip)

def tube(m, mat, pts, r, n, col, caps=True, r1=None, turn=0):
    """A pipe, pole or beam through pts; n sides."""
    rings = []; r1 = r if r1 is None else r1
    for i, p in enumerate(pts):
        a = unit(sub(pts[min(i+1, len(pts)-1)], pts[max(i-1, 0)]))
        x = unit(cross(a, (0, 1, 0) if abs(a[1]) < .9 else (0, 0, 1))); y = cross(x, a)
        R = r+(r1-r)*i/(len(pts)-1)
        rings.append((p, [add(p, add(mul(x, R*math.cos(t)), mul(y, R*math.sin(t)))) for t in ((j+.5)/n*2*math.pi+turn for j in range(n))]))
    for (c0, a), (c1, b) in zip(rings, rings[1:]):
        for j in range(n):
            j2 = (j+1) % n; mid = mul(add(add(a[j], a[j2]), add(b[j], b[j2])), .25)
            m.face(mat, [a[j], a[j2], b[j2], b[j]], col, sub(mid, mul(add(c0, c1), .5)))
    if caps:
        m.face(mat, rings[0][1], col, sub(pts[0], pts[1])); m.face(mat, rings[-1][1], col, sub(pts[-1], pts[-2]))

def lathe(m, mat, c, prof, n, col, turn=0):
    """prof: (radius, y) from the bottom up."""
    for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
        for j in range(n):
            a, b = (j/n*2*math.pi+turn, (j+1)/n*2*math.pi+turn)
            P = lambda r, y, t: (c[0]+r*math.cos(t), c[1]+y, c[2]+r*math.sin(t))
            h = (a+b)/2; out = (math.cos(h)*(y1-y0), r0-r1, math.sin(h)*(y1-y0))
            if abs(y1-y0) < 1e-6: out = (0, 1 if r1 < r0 else -1, 0)
            m.face(mat, [P(r0, y0, a), P(r0, y0, b), P(r1, y1, b), P(r1, y1, a)], col, out)

# ---------------------------------------------------------------- walls

def grime(H, lo=0.0, eave=.68):
    """A wall's shade up it: dirt splashed at its foot, the eaves' shadow at its head, a little variation between."""
    def f(u, y):
        k = 1-.28*max(0, 1-max(0, y-lo)/.6)-(1-eave)*max(0, 1-(H-y)/.5)
        return k+.022*math.sin(u*2.7+y*1.9+H)+.015*math.sin(u*5.3-y*3.1)
    return f

def wall(m, F, mat, u0, u1, y0, H, holes=(), shade=None, top=None):
    """A wall from u0 to u1, y0 up to H (or to top(u), a gable's line, above it), with openings (u0, u1, y0, y1)."""
    if m.L == 0:
        k = .94
        pts = [F.p(u0, y0), F.p(u1, y0), F.p(u1, top(u1) if top else H)]
        if top and u0 < 0 < u1: pts.append(F.p(0, top(0)))
        m.face(mat, pts+[F.p(u0, top(u0) if top else H)], k, F.n); return
    shade = shade or grime(H)
    if F.flat: holes = ()
    us = sorted({round(x, 4) for x in [u0, u1]+[a for h in holes for a in h[:2]]})
    ys = {round(a, 4) for h in holes for a in h[2:]}
    foot = max(y0, 0)
    if m.L > 1 and u1-u0 > 4: us = sorted(set(us)|{round((a+b)/2, 4) for a, b in zip(us, us[1:]) if b-a > 1.6})
    for y in ([foot, foot+.55] if y0 <= 0 else [])+[H-.42]:
        if y0+.05 < y < H-.05 and all(abs(y-z) > .14 for z in ys): ys.add(round(y, 4))
    ys = [y0]+sorted(y for y in ys if y0 < y < H)+[H]
    def solid(u, y): return not any(h[0] < u < h[1] and h[2] < y < h[3] for h in holes)
    for yi, (a, b) in enumerate(zip(ys, ys[1:])):
        spans = [(p, q) for p, q in zip(us, us[1:]) if solid((p+q)/2, (a+b)/2)]
        if b <= foot+1e-6 and len(spans) == len(us)-1: spans = [(u0, u1)]
        for p, q in spans:
            m.face(mat, [F.p(p, a), F.p(q, a), F.p(q, b), F.p(p, b)], [shade(p, a), shade(q, a), shade(q, b), shade(p, b)], F.n)

def gable(m, F, mat, hw, y0, top, holes=(), eave=.72):
    """The triangle of wall over a gable's eaves: top(u) its line under the roof."""
    if m.L == 0: return
    if F.flat: holes = ()
    us = sorted({-hw, 0, hw}|{x for h in holes for x in h[:2]})
    sh = lambda u, y: 1-(1-eave)*max(0, 1-(top(u)-y)/.5)+.02*math.sin(u*2.7+y*1.9)
    for a, b in zip(us, us[1:]):
        h = [h for h in holes if h[0] < (a+b)/2 < h[1]]
        spans = [((y0, y0), (h[0][2],)*2), ((h[0][3],)*2, (top(a), top(b)))] if h else [((y0, y0), (top(a), top(b)))]
        for (p, q), (r, s) in spans:
            m.face(mat, [F.p(a, p), F.p(b, q), F.p(b, s), F.p(a, r)], [sh(a, p), sh(b, q), sh(b, s), sh(a, r)], F.n)

def hole(uc, y0, w, h): return (uc-w/2, uc+w/2, y0, y0+h)

def window(m, F, uc, y0, w, h, wallm, trim='paint-trim', shut=None, sur=False, sill=True, bars=(1, 1), depth=.2, lintel=None, french=False, laid=False):
    """A window in its opening: reveals, frame, a sill that sheds water, an architrave (sur) or a lintel, shutters."""
    a, b, t = uc-w/2, uc+w/2, y0+h; L = m.L; P = F.p
    pane = GLASS
    if laid and L == 1:  # a plain one the full house pays 4 triangles for: the shadow of its opening, and the glass
        m.face(wallm, [P(a-.05, y0-.04, .012), P(b+.05, y0-.04, .012), P(b+.05, t+.1, .012), P(a-.05, t+.1, .012)], [.62, .62, .42, .42], F.n)
        m.face('windows', [P(a, y0, .024), P(b, y0, .024), P(b, t, .024), P(a, t, .024)], pane, F.n, FLAT)
        if sill: m.face(trim, [P(a-.14, y0-.1, .03), P(b+.14, y0-.1, .03), P(b+.14, y0-.01, .1), P(a-.14, y0-.01, .1)], .9, add(F.n, (0, .5, 0)))
        if shut:
            for s in (-1, 1):
                x0, x1 = sorted((uc+s*(w/2+.02), uc+s*(w+.02))); m.face(shut, [P(x0, y0, .05), P(x1, y0, .05), P(x1, t, .05), P(x0, t, .05)], [.74, .74, .95, .95], F.n)
        return
    if F.flat and L and not m.lite: laidwindow(m, F, a, b, y0, t, wallm, trim, shut, sur, sill and not french, lintel, bars); return
    if L == 0 or F.flat:
        d = .03
        if L:
            if sill and not french and not (m.lite and F.n[2] > -.5): fbox(m, F, trim, a-.14, b+.14, y0-.1, y0-.01, 0, .1, [.86, .86, 1, 1], 'bo')
            if lintel: m.face(lintel[0], [P(a-.14, t, .02), P(b+.14, t, .02), P(b+.14, t+.17, .02), P(a-.14, t+.17, .02)], lintel[1], F.n)
        if trim == 'plain': m.face(trim, [P(a-.09, y0-.09, .02), P(b+.09, y0-.09, .02), P(b+.09, t+.13, .02), P(a-.09, t+.13, .02)], .95, F.n)
        if L == 0:  # its shutters in one piece behind the pane
            if shut: m.face(shut, [P(a-w/2-.02, y0, .012), P(b+w/2+.02, y0, .012), P(b+w/2+.02, t, .012), P(a-w/2-.02, t, .012)], .92, F.n)
            if sur and w > .6 and not (shut and abs(F.n[0]) > .5): m.face(trim, [P(a-.13, y0-.12, .021), P(b+.13, y0-.12, .021), P(b+.13, t+.13, .021), P(a-.13, t+.13, .021)], .95, F.n)
            m.face('windows', [P(a, y0, d), P(b, y0, d), P(b, t, d), P(a, t, d)], pane, F.n, FLAT); return
        if sur: m.face(trim, [P(a-.13, y0-.12, .015), P(b+.13, y0-.12, .015), P(b+.13, t+.13, .015), P(a-.13, t+.13, .015)], .95, F.n)
        m.face('windows', [P(a, y0, d), P(b, y0, d), P(b, t, d), P(a, t, d)], pane, F.n, FLAT)
        if shut:
            for s in (-1, 1):
                x0, x1 = sorted((uc+s*(w/2+.02), uc+s*(w+.02))); m.face(shut, [P(x0, y0, d), P(x1, y0, d), P(x1, t, d), P(x0, t, d)], .92, F.n)
        return
    e = .05 if sur else 0; rm = trim if sur else wallm; q = -depth
    # Reveals: darker at the glass, darkest under the head.
    for pts, k, o in (([P(a, y0, e), P(a, t, e), P(a, t, q), P(a, y0, q)], [.84, .74, .46, .52], F.u),
                      ([P(b, y0, e), P(b, t, e), P(b, t, q), P(b, y0, q)], [.84, .74, .46, .52], mul(F.u, -1)),
                      ([P(a, t, e), P(b, t, e), P(b, t, q), P(a, t, q)], [.62, .62, .36, .36], (0, -1, 0)),
                      ([P(a, y0, e), P(b, y0, e), P(b, y0, q), P(a, y0, q)], [.95, .95, .74, .74], (0, 1, 0))):
        if L == 1 and o == (0, 1, 0) and y0 > 2.4: continue   # from the road only the hi one shows it
        m.face(rm, pts, k, o)
    m.face('windows', [P(a, y0, q), P(b, y0, q), P(b, t, q), P(a, t, q)], pane, F.n, FLAT)
    if L > 1:  # the sash: a frame, its glazing bars standing off the glass
        r = .055
        for x0, x1, z0, z1, k in ((a, a+r, y0, t, 'btol'), (b-r, b, y0, t, 'btor'), (a+r, b-r, t-r, t, 'blrt'), (a+r, b-r, y0, y0+r+.02, 'blro')): fbox(m, F, trim, x0, x1, z0, z1, q, q+.05, .93, k)
        for i in range(1, bars[0]+1): x = a+w*i/(bars[0]+1); fbox(m, F, trim, x-.02, x+.02, y0+r, t-r, q, q+.035, .93, 'bto')
        for i in range(1, bars[1]+1): y = y0+h*i/(bars[1]+1); fbox(m, F, trim, a+r, b-r, y-.017, y+.017, q, q+.035, .9, 'blr')
    if sur:
        o = .13; f = [P(a-o, y0-.02, e), P(a, y0-.02, e), P(a, t, e), P(a-o, t, e)]
        for x0, x1 in ((a-o, a), (b, b+o)):
            m.face(trim, [P(x0, y0-.02, e), P(x1, y0-.02, e), P(x1, t, e), P(x0, t, e)], [.9, .9, 1, 1], F.n)
            x, s = (x0, -1) if x1 == a else (x1, 1)
            m.face(trim, [P(x, y0-.02, 0), P(x, y0-.02, e), P(x, t, e), P(x, t, 0)], .8, mul(F.u, s))
        fbox(m, F, trim, a-o-.02, b+o+.02, t, t+.15, 0, e+.025, 1, 'b')
        if L > 1: fbox(m, F, trim, a-o-.07, b+o+.07, t+.15, t+.2, 0, e+.07, 1)
    elif lintel: fbox(m, F, lintel[0], a-.16, b+.16, t, t+.17, 0, .025, lintel[1], 'b')
    if sill and not french: fbox(m, F, trim, a-.16, b+.16, y0-.09, y0-.01, 0, .13, [.86, .86, 1, 1], 'b')
    if shut:
        sw = w/2-.01
        for s in (-1, 1):
            x0, x1 = sorted((uc+s*(w/2+(.13 if sur else .02)+.01), uc+s*(w/2+(.13 if sur else .02)+.01+sw)))
            z0, z1 = y0+.01, t+.01; d = .035
            if L == 1 or y0 > 6:
                fbox(m, F, shut, x0, x1, z0, z1, d-.02, d+.02, [.9, .9, 1, 1], 'btolr' if L == 1 and y0 > 2.4 else 'bto')
                for r0, r1 in ((.09, .46), (.54, .92)) if y0 < 2.4 or L > 1 else ((.09, .92),):  # its two louvred panels, in shadow
                    m.face(shut, [P(x0+.07, z0+h*r0, d+.024), P(x1-.07, z0+h*r0, d+.024), P(x1-.07, z0+h*r1, d+.024), P(x0+.07, z0+h*r1, d+.024)], [.66, .66, .82, .82], F.n)
            else:
                fbox(m, F, shut, x0, x0+.06, z0, z1, d-.02, d+.025, .96, 'b'); fbox(m, F, shut, x1-.06, x1, z0, z1, d-.02, d+.025, .96, 'b')
                rails = [(z0, z0+.1), ((z0+z1)/2-.04, (z0+z1)/2+.04), (z1-.08, z1)]
                for r0, r1 in rails: fbox(m, F, shut, x0+.06, x1-.06, r0, r1, d-.02, d+.022, .98, 'blr')
                m.face(shut, [P(x0+.05, z0, d-.015), P(x1-.05, z0, d-.015), P(x1-.05, z1, d-.015), P(x0+.05, z1, d-.015)], .5, F.n)
                for (_, r0), (r1, _) in zip(rails, rails[1:]):
                    n = max(3, int((r1-r0)/.21))
                    for i in range(n):
                        y = r0+(r1-r0)*i/n; m.face(shut, [P(x0+.06, y, d+.02), P(x1-.06, y, d+.02), P(x1-.06, y+(r1-r0)/n, d-.012), P(x0+.06, y+(r1-r0)/n, d-.012)], [1, 1, .72, .72], F.n)
                for y in (z0+.2, z1-.2): fbox(m, F, 'plain', *(sorted((uc+s*(w/2), uc+s*(w/2+.22)))), y-.015, y+.015, d+.02, d+.034, IRON)

def sunsetsign(m, F, uc, y0, w, h):
    """A painted wall, sun-faded: a barred sun going down into the sea behind a palm. Its bands lie side by side, never one on
    another, so they don't flicker far off."""
    P = lambda u, y, d=.02: F.p(uc+u*w/2, y0+y*h, d); L = m.L
    def q(ya, yb, a0, a1, b0, b1, c, d): m.face('plain', [P(a0, ya), P(a1, ya), P(b1, yb), P(b0, yb)], [c, c, d, d], F.n)
    sky = [(.34, '#eec08a'), (.62, '#e2a08c'), (1, '#8f86a8')]; r = .3*h; cy = .56
    def at(y):
        for (a, c), (b, d) in zip(sky, sky[1:]):
            if y <= b+1e-6: t = max(0, (y-a)/(b-a)); return tuple(p+(s-p)*t for p, s in zip(hexc(c), hexc(d)))
    half = lambda y: math.sqrt(max(0, r*r-((y-cy)*h)**2))/(w/2)
    top = cy+r/h
    q(top, 1, -1, 1, -1, 1, at(top), at(1))
    rows = [(.34, .40, 1), (.40, .425, 0), (.425, .50, 1), (.50, .52, 0), (.52, .63, 1), (.63, .76, 1), (.76, top, 1)] if L else [(.34, .56, 1), (.56, top, 1)]
    for a, b, sun in rows:
        if not sun: q(a, b, -1, 1, -1, 1, at(a), at(b)); continue
        ha, hb = half(a), half(b); ca, cb = at(a), at(b); g = lambda y: tuple(p+(s-p)*(y-.3)/.56 for p, s in zip(hexc('#e2705c'), hexc('#f2cf7c')))
        q(a, b, -1, -ha, -1, -hb, ca, cb); q(a, b, -ha, ha, -hb, hb, g(a), g(b)); q(a, b, ha, 1, hb, 1, ca, cb)
    q(0, .2, -1, 1, -1, 1, '#3f7d86', '#4f969a'); q(.2, .34, -1, 1, -1, 1, '#6bb0ac', '#b8c4a8')
    if L:
        k = '#3b4a58'; x, y = .5, .8; m.face('plain', [P(.72, 0, .028), P(.8, 0, .028), P(x+.03, y, .028), P(x-.02, y, .028)], k, F.n)
        for a in (-.5, .15, .8, 1.5, 2.2, 2.9, 3.5):
            u, v = .42*math.cos(a), .17*math.sin(a)-.03; m.face('plain', [P(x, y+.012, .028), P(x+u*.55-v*.3, y+v*.6+.05, .028), P(x+u, y+v-.03, .028), P(x+u*.5, y+v*.5+.005, .028)], k, F.n)

def ring(m, F, u, y, r, t, n, col, d=.028, turn=0):
    c = [(math.cos(2*math.pi*i/n+turn), math.sin(2*math.pi*i/n+turn)) for i in range(n+1)]
    for (a, b), (e, f) in zip(c, c[1:]): m.face('plain', [F.p(u+a*(r-t), y+b*(r-t), d), F.p(u+a*r, y+b*r, d), F.p(u+e*r, y+f*r, d), F.p(u+e*(r-t), y+f*(r-t), d)], col, F.n)

def bikesign(m, F, uc, y0, w, h, ground=('#d8c39a', '#e6d8b8'), ink='#566878', stripes=()):
    """An old painted sign for a bicycle shop, faded: a bicycle on a pale ground, stripes trailing behind it."""
    P = lambda u, y, d=.02: F.p(uc+u, y0+y, d); m.face('plain', [P(-w/2, 0), P(w/2, 0), P(w/2, h), P(-w/2, h)], [ground[0], ground[0], ground[1], ground[1]], F.n)
    for i, c in enumerate(stripes):
        y = .1*h+i*.085*h; m.face('plain', [P(-w/2, y, .024), P(w/2, y+.42*h, .024), P(w/2, y+.5*h, .024), P(-w/2, y+.08*h, .024)], c, F.n)
    if m.L == 0: return
    s = w/3.0; r = .5*s; ax, bx, ay = -.72*s, .74*s, .36*h; n = 10 if m.L == 1 else 24
    for x in (ax, bx): ring(m, F, uc+x, y0+ay, r, .07*s, n, ink, turn=.3)
    def bar(a, b, t=.032*s):
        e = unit(sub((b[0], b[1], 0), (a[0], a[1], 0))); q = (-e[1]*t, e[0]*t)
        m.face('plain', [P(a[0]-q[0], a[1]-q[1], .03), P(b[0]-q[0], b[1]-q[1], .03), P(b[0]+q[0], b[1]+q[1], .03), P(a[0]+q[0], a[1]+q[1], .03)], ink, F.n)
    bb, st, hd = (-.08*s, ay-.03*s), (-.27*s, ay+.68*s), (.5*s, ay+.66*s)
    for a, b in (((ax, ay), bb), (bb, st), ((ax, ay), (-.23*s, ay+.52*s)), ((-.23*s, ay+.56*s), hd), (bb, (.53*s, ay+.52*s)), (hd, (bx, ay)), ((-.42*s, ay+.7*s), (-.13*s, ay+.7*s)), ((.49*s, ay+.72*s), (.72*s, ay+.74*s))): bar(a, b)

def bicycle(m, F, uc, d, col):
    """A bicycle leaning on the wall, seen side on."""
    n = 9 if m.L == 1 else 24; T = '#26282c'; s = .98; r, ay = .34, .34; ax, bx = -.5, .52
    for x in (ax, bx): ring(m, F, uc+x, ay, r, .035, n, T, d, .3)
    bb, st, hd = (-.05, ay-.06), (-.2, ay+.5), (.36, ay+.48)
    def bar(a, b, c=col, t=.018):
        e = unit((b[0]-a[0], b[1]-a[1], 0)); q = (-e[1]*t, e[0]*t)
        m.face('plain', [F.p(uc+a[0]-q[0], a[1]-q[1], d+.01), F.p(uc+b[0]-q[0], b[1]-q[1], d+.01), F.p(uc+b[0]+q[0], b[1]+q[1], d+.01), F.p(uc+a[0]+q[0], a[1]+q[1], d+.01)], c, F.n)
    for a, b in (((ax, ay), bb), (bb, st), ((ax, ay), (-.17, ay+.38)), ((-.17, ay+.42), hd), (bb, (.38, ay+.38)), (hd, (bx, ay))): bar(a, b)
    bar((-.32, ay+.56), (-.1, ay+.56), T, .028); bar((.34, ay+.6), (.52, ay+.62), T); bar(hd, (.35, ay+.6), T)

def flowerpot(m, F, uc, d, h, bloom, r=.17):
    """A clay pot with a plant in it."""
    k = 5 if m.L == 1 else 12; c = F.p(uc, 0, d); lathe(m, 'plain', c, [(r*.68, 0), (r, h)], k, '#b0623f')
    for i in range(2 if m.L == 1 else 6): card(m, add(c, (0, h+.2, 0)), (math.cos(i*1.6+.4), .15, math.sin(i*1.6+.4)), .62, .6, bloom if i % 2 else '#5f8a42', .1, (0, 1), .3*i)

def seat_(m, F, uc):
    """A bench with its back to the wall."""
    if m.L > 1: bench(m, F.p(uc, 0, .27), 1.5, F.n, '#8a5a38'); return
    c = '#8a5a38'
    for y0, y1, d0, d1 in ((.43, .48, .06, .46), (.62, .92, .06, .1)): fbox(m, F, 'plain', uc-.75, uc+.75, y0, y1, d0, d1, c, 'bolr')
    for u in (-.6, .6): fbox(m, F, 'plain', uc+u-.03, uc+u+.03, 0, .43, .1, .42, '#5d4229', 'bot')

def wallside(m, F, i, kind, n):
    """What stands against a side wall, on its own ground: a bicycle, a bench with a pot by it, or a row of pots."""
    if not m.L: return
    o = 1 if i == 2 else -1; c = F.p(.1*o, 0, .2)
    with m.stand(c[0], c[2]):
        if kind == 0:
            bicycle(m, F, .1*o, .16, ('#d8483a', '#2f8f9a', '#e8b23a')[n % 3])
            if m.L > 1: flowerpot(m, F, 1.15*o, .24, .34, '#e86a8a')
        elif kind == 1: seat_(m, F, .1*o); flowerpot(m, F, 1.15*o, .24, .36, '#f0a03a')
        else:
            for u, h, b in ((-.62, .3, '#e8566a'), (.05, .42, '#f0a03a'), (.75, .34, '#d86ab0')): flowerpot(m, F, u*o, .24, h, b)

def creeper(m, F, u0, u1, h, n):
    """A creeper up a side wall: thick at the foot, thinning out as it climbs."""
    L = m.L; k = {0: 1, 1: 13}.get(L, 60); g = hexc('#5a7a3a')
    if L == 0: m.face('plain', [F.p(u0+.2, 0, .03), F.p(u1-.2, 0, .03), F.p((u0+u1)/2+.3, h*.85, .03), F.p(u0+.3, h*.8, .03)], '#4f6b38', F.n); return
    for i in range(k):
        t = ((i+.5)/k)**1.15; s = (u1-u0)*(1-.55*t); u = (u0+u1)/2+(((i*.618+n*.13) % 1)-.5)*s; w = (1.35 if L == 1 else .72)*(1.1-.4*t)
        a = m.rng.uniform(.72, 1.15); card(m, F.p(u, .35+t*(h-.6), .05+.02*(i % 4)), add(F.n, (0, m.rng.uniform(-.1, .2), 0)), w, w, tuple(a*c for c in g), .04, (0, i % 2), m.rng.uniform(-.7, .7))

def laidwindow(m, F, a, b, y0, t, wallm, trim, shut, sur, sill, lintel, bars):
    """window on a wall without its opening, for the backs and sides of the biggest houses: everything stands off the wall
    as the front's does, and the pane is darker under its head."""
    P = F.p; w = b-a; g = tuple(.62*c for c in hexc(GLASS)); q = .012
    m.face('windows', [P(a, y0, q), P(b, y0, q), P(b, t, q), P(a, t, q)], [GLASS, GLASS, g, g], F.n, FLAT)
    if sur:
        e = .05
        for x0, x1, s, x in ((a-.13, a, 1, a), (b, b+.13, -1, b)):
            m.face(trim, [P(x0, y0-.02, e), P(x1, y0-.02, e), P(x1, t, e), P(x0, t, e)], [.9, .9, 1, 1], F.n)
            if w > .8: m.face(trim, [P(x, y0, 0), P(x, y0, e), P(x, t, e), P(x, t, 0)], .55, mul(F.u, s))
        fbox(m, F, trim, a-.15, b+.15, t, t+.15, 0, e+.025, [.75, .75, 1, 1], 'btlr')
    else:
        m.face(trim, [P(a-.06, y0-.02, .005), P(b+.06, y0-.02, .005), P(b+.06, t+.06, .005), P(a-.06, t+.06, .005)], .8, F.n)
        if lintel: fbox(m, F, lintel[0], a-.16, b+.16, t, t+.17, 0, .045, lintel[1], 'btlr')
    if sill: fbox(m, F, trim, a-.16, b+.16, y0-.09, y0-.01, 0, .13, [.86, .86, 1, 1], 'bolr')
    if shut:
        for s in (-1, 1):
            o = .14 if sur else .03; x0, x1 = (b+o, b+o+w/2-.01) if s > 0 else (a-o-w/2+.01, a-o); z0, z1, h = y0+.01, t+.01, t-y0
            m.face(shut, [P(x0, z0, .055), P(x1, z0, .055), P(x1, z1, .055), P(x0, z1, .055)], [.9, .9, 1, 1], F.n)
            m.face(shut, [P(x0+.07, z0+h*.09, .062), P(x1-.07, z0+h*.09, .062), P(x1-.07, z0+h*.92, .062), P(x0+.07, z0+h*.92, .062)], [.66, .66, .82, .82], F.n)

def soilpipe(m, F, u, y1, joins=(), col='#4c4a47'):
    """A cast-iron soil pipe down a back, its branch from each bathroom; it goes on down past the ground."""
    if m.L == 0 or m.lite: return
    P = F.p; n = 6 if m.L > 1 else 3; tube(m, 'plain', [P(u, y1, .02), P(u, y1-.1, .1), P(u, LOW+.1, .1)], .058, n, col, False, turn=0 if m.L > 1 else math.pi/6)
    if m.L > 1:
        for y in joins: tube(m, 'plain', [P(u+.42, y+.16, .02), P(u+.42, y+.16, .09), P(u, y, .1)], .04, 5, col, False)
        y = 1.2
        while y < y1-.4: fbox(m, F, 'plain', u-.08, u+.08, y, y+.09, 0, .17, '#3f3d3a', 'b'); y += 1.55

def washing(m, F, u, y, w, k=0):
    """Two iron arms under a window with lines between them, and the day's washing; nothing over 23 cm out."""
    P = F.p; L = m.L; cl = [('#ece8dc', .34, .62), ('#7f9cb8', .3, .5), ('#d9b9a4', .26, .42), ('#f1efe8', .36, .66), ('#a9554c', .24, .4)]; cl = cl[k % 5:]+cl[:k % 5]
    if L == 0: fbox(m, F, 'plain', u-w/2+.1, u+w/2-.1, y-.5, y, 0, .15, '#c3c6c2', 'btolr'); return
    if m.lite: return
    for x in (u-w/2, u+w/2): fbox(m, F, 'plain', x-.012, x+.012, y-.01, y+.02, 0, .23, IRON, 'bf' if L < 2 else 'b')
    for d in ((.21,) if L < 2 else (.09, .15, .21)): fbox(m, F, 'plain', u-w/2, u+w/2, y, y+.012, d-.004, d+.004, '#d8d4c8', 'btolr')
    x = u-w/2+.06; i = 0
    while x < u+w/2-.2 and i < 5:
        c, cw, ch = cl[i]; cw = min(cw, u+w/2-.03-x); d = .205-.005*(i % 2); c = hexc(c); f = .02 if i % 2 else -.02
        cols = 1 if L < 2 else 3
        for j in range(cols):
            x0, x1 = x+cw*j/cols, x+cw*(j+1)/cols; z = lambda q: d+(0 if L < 2 else .012*math.sin(q*31))
            for o in (1, -1): m.face('plain', [P(x0, y-ch, z(x0)+f*.5), P(x1, y-ch+.02, z(x1)-f*.5), P(x1, y+.01, d), P(x0, y+.01, d)], [mul(c, .82), mul(c, .9), c, c], mul(F.n, o)) if o > 0 or L > 1 else None
        x += cw+.07; i += 1

def hatch(m, F, u, y0, w, h, col='#6b4632'):
    """A boarded hay hatch high in a wall, framed, on two strap hinges."""
    P = F.p; c = hexc(col); a, b, t = u-w/2, u+w/2, y0+h
    m.face(WOOD, [P(a, y0, .03), P(b, y0, .03), P(b, t, .03), P(a, t, .03)], [mul(c, .8), mul(c, .8), mul(c, 1.15), mul(c, 1.15)], F.n)
    if m.L == 0 or m.lite: return
    for x0, x1, z0, z1 in ((a-.12, a, y0, t), (b, b+.12, y0, t), (a-.18, b+.18, t, t+.16), (a-.18, b+.18, y0-.1, y0)): fbox(m, F, WOOD, x0, x1, z0, z1, 0, .08, '#54392a', 'btolr' if m.L < 2 and z1-z0 > .3 else 'blr' if m.L < 2 else 'b')
    for y in (y0+h*.2, y0+h*.74): fbox(m, F, 'plain', a+.03, b-.25, y, y+.06, .03, .045, IRON, 'btolr' if m.L < 2 else 'b')
    if m.L > 1:
        for i in range(1, 7): x = a+w*i/7; m.face('plain', [P(x-.006, y0, .033), P(x+.006, y0, .033), P(x+.006, t, .033), P(x-.006, t, .033)], '#1d1510', F.n)

def door(m, F, uc, w, h, wallm, leaf, col, trim='paint-trim', sur=False, fan=0, step=True, planks=False, glass=False, y0=.02, depth=.16):
    """A door in its opening, over a stone step: panelled (or of planks), its handle, a fanlight above it."""
    a, b, t = uc-w/2, uc+w/2, h; P = F.p; L = m.L
    def sh(k): return tuple(c*k for c in hexc(col)) if isinstance(col, str) else col*k
    if L == 0 or F.flat:
        if L and step: fbox(m, F, 'plain', a-.12, b+.12, -.3, .02, 0, .34, '#8b857a', 'bo')
        if sur: m.face(trim, [P(a-.14, 0, .015), P(b+.14, 0, .015), P(b+.14, t+fan+.14, .015), P(a-.14, t+fan+.14, .015)], .95, F.n)
        m.face(leaf, [P(a, 0, .03), P(b, 0, .03), P(b, t+fan, .03), P(a, t+fan, .03)], sh(.85), F.n); return
    T = t+fan; e = .05 if sur else 0; q = -depth; rm = trim if sur else wallm
    m.face(rm, [P(a, 0, e), P(a, T, e), P(a, T, q), P(a, 0, q)], [.8, .8, .6, .6], F.u)
    m.face(rm, [P(b, 0, e), P(b, T, e), P(b, T, q), P(b, 0, q)], [.8, .8, .6, .6], mul(F.u, -1))
    m.face(rm, [P(a, T, e), P(b, T, e), P(b, T, q), P(a, T, q)], [.7, .7, .5, .5], (0, -1, 0))
    m.face(leaf, [P(a, 0, q), P(b, 0, q), P(b, t, q), P(a, t, q)], [sh(.72), sh(.72), sh(1), sh(1)], F.n)
    if fan:
        fbox(m, F, trim, a, b, t, t+.07, q, q+.05, .9, 'blr')
        m.face('windows', [P(a, t+.07, q+.005), P(b, t+.07, q+.005), P(b, T, q+.005), P(a, T, q+.005)], GLASS, F.n, FLAT)
    if planks:
        n = 5
        if L > 1:
            for i in range(1, n): x = a+w*i/n; m.face(leaf, [P(x-.008, y0, q+.003), P(x+.008, y0, q+.003), P(x+.008, t, q+.003), P(x-.008, t, q+.003)], sh(.42), F.n)
        for y in (y0+.25, t-.45): fbox(m, F, 'plain', a+.03, b-.18, y, y+.06, q, q+.02, IRON, 'bo' if L > 1 else 'blro')
    else:
        g = [(.09, .46), (.54, .91)]; rows = [(y0+.12, .85), (.98, t-.12)]
        for i, (r0, r1) in enumerate(rows):
            for c0, c1 in g:
                x0, x1 = a+w*c0, a+w*c1
                if glass and i == 1: m.face('windows', [P(x0, r0, q+.006), P(x1, r0, q+.006), P(x1, r1, q+.006), P(x0, r1, q+.006)], GLASS, F.n, FLAT); continue
                n, d0, d1 = .035, q+.004, q+.02
                if L == 1: m.face(leaf, [P(x0, r0, d0), P(x1, r0, d0), P(x1, r1, d0), P(x0, r1, d0)], sh(.62), F.n)
                I = [P(x0+n, r0+n, d1), P(x1-n, r0+n, d1), P(x1-n, r1-n, d1), P(x0+n, r1-n, d1)]
                O = [P(x0, r0, d0), P(x1, r0, d0), P(x1, r1, d0), P(x0, r1, d0)]
                m.face(leaf, I, sh(.94), F.n)
                if L > 1:
                    for j, k in enumerate((1.0, .8, .55, .8)): m.face(leaf, [O[j], O[(j+1) % 4], I[(j+1) % 4], I[j]], sh(k), F.n)
    fbox(m, F, 'plain', b-.15, b-.11, 1.02, 1.16, q, q+.05, '#8d7a4c')
    if sur:
        for x0, x1, s in ((a-.14, a, -1), (b, b+.14, 1)):
            m.face(trim, [P(x0, 0, e), P(x1, 0, e), P(x1, T, e), P(x0, T, e)], [.8, .8, 1, 1], F.n)
            x = x0 if s < 0 else x1; m.face(trim, [P(x, 0, 0), P(x, 0, e), P(x, T, e), P(x, T, 0)], .8, mul(F.u, s))
        fbox(m, F, trim, a-.17, b+.17, T, T+.2, 0, .09)
        fbox(m, F, trim, a-.25, b+.25, T+.2, T+.27, 0, .2)
    if step: fbox(m, F, 'plain', a-.12, b+.12, -.3, y0, q, .34, ['#6f6a60', '#6f6a60', '#a39c8e', '#a39c8e'], 'bo')

@plain
def lantern(m, F, u, y, s=1):
    """A lamp on a bracket by the door: what glows on a house."""
    if m.L == 0:
        m.face('glow', [F.p(u-.07, y-.12, .16), F.p(u+.07, y-.12, .16), F.p(u+.07, y+.1, .16), F.p(u-.07, y+.1, .16)], '#daaa5f', F.n); return
    P = F.p
    fbox(m, F, 'plain', u-.035, u+.035, y+.02, y+.2, 0, .02, IRON)
    tube(m, 'plain', [P(u, y+.13, 0), P(u, y+.2, .1), P(u, y+.17, .17)], .012, 4 if m.L > 1 else 3, IRON, False)
    c = P(u, y-.14, .17); n = 6 if m.L > 1 else 4
    lathe(m, 'glow', c, [(.045, 0), (.07, .2)], n, '#daaa5f'); lathe(m, 'plain', c, [(.1, .2), (.03, .29), (0, .31)], n, IRON)
    lathe(m, 'plain', c, [(0, -.03), (.055, 0)], n, IRON)

def plinth(m, F, mat, u0, u1, top, y0, gaps=(), d=.06, back=False):
    """A plinth's face along a wall, broken at its doors, with a weathered top."""
    x = u0; run = []
    for a, b in sorted(gaps): run.append((x, a)); x = b
    run.append((x, u1))
    c = d
    if y0 < -1:  # under a door the plinth runs on, below the ground
        for a, b in gaps:
            m.face(mat, [F.p(a, y0, c), F.p(b, y0, c), F.p(b, -.02, c), F.p(a, -.02, c)], .8, F.n); m.face(mat, [F.p(a, -.02, 0), F.p(b, -.02, 0), F.p(b, -.02, c), F.p(a, -.02, c)], .8, (0, 1, 0)) if m.L else None
    for a, b in run:
        if b-a < .02: continue
        m.face(mat, [F.p(a, y0, c), F.p(b, y0, c), F.p(b, top, c), F.p(a, top, c)], [.74, .74, 1, 1] if m.L else .9, F.n)
        if m.L: m.face(mat, [F.p(a, top, c), F.p(b, top, c), F.p(b, top+.03, 0), F.p(a, top+.03, 0)], 1, (0, 1, 0))
        if m.L:
            for q, s in ((a, -1), (b, 1)):
                if abs(q-u0) > .01 and abs(q-u1) > .01: m.face(mat, [F.p(q, y0 if y0 > -1 else -.4, 0), F.p(q, y0 if y0 > -1 else -.4, c), F.p(q, top, c), F.p(q, top, 0)], .75, mul(F.u, s))

def cellar(m, F, u=None, vents=(), d=.06, top=-.7):
    """What a downhill side shows of the storey under the floor, in the footing's face: a cellar door at u, barred
    windows at vents. On a level plot they're under the ground."""
    G = F.out(d); P = G.p; L = m.L; S = '#b3aa99'; full = L and not m.lite
    if u is not None:
        a, b, y0, t = u-.55, u+.55, top-1.95, top
        if full and L == 1: m.face('plain', [P(a-.2, y0, .008), P(b+.2, y0, .008), P(b+.2, t+.26, .008), P(a-.2, t+.26, .008)], S, G.n)
        if L > 1:
            for x0, x1, z0, z1 in ((a-.2, a, y0, t), (b, b+.2, y0, t), (a-.28, b+.28, t, t+.26)): fbox(m, G, 'plain', x0, x1, z0, z1, 0, .07, S, 'b' if z1 > t else 'bto')
        m.face(WOOD, [P(a, y0, .015), P(b, y0, .015), P(b, t, .015), P(a, t, .015)], ['#4a3626', '#4a3626', '#6e523a', '#6e523a'], G.n)
        if L > 1:
            for y in (y0+.3, t-.5): fbox(m, G, 'plain', a+.04, b-.15, y, y+.06, 0, .035, IRON, 'blro')
            for i in range(1, 6): x = a+1.1*i/6; m.face('plain', [P(x-.007, y0, .018), P(x+.007, y0, .018), P(x+.007, t, .018), P(x-.007, t, .018)], '#1d1510', G.n)
            fbox(m, G, 'plain', a-.25, b+.25, y0-.15, y0, 0, .3, S, 'b'); fbox(m, G, 'plain', b-.2, b-.15, (y0+t)/2-.1, (y0+t)/2+.06, .015, .07, IRON, 'b')
    for v in vents:
        a, b, y0, t = v-.32, v+.32, top-.45, top
        m.face('windows', [P(a, y0, .015), P(b, y0, .015), P(b, t, .015), P(a, t, .015)], GLASS, G.n, FLAT)
        if full and L == 1: m.face('plain', [P(a-.08, y0-.09, .008), P(b+.08, y0-.09, .008), P(b+.08, t+.2, .008), P(a-.08, t+.2, .008)], S, G.n)
        if L > 1:
            m.face('plain', [P(a-.12, t, .02), P(b+.12, t, .02), P(b+.12, t+.2, .02), P(a-.12, t+.2, .02)], S, G.n); m.face('plain', [P(a-.08, y0-.09, .02), P(b+.08, y0-.09, .02), P(b+.08, y0, .02), P(a-.08, y0, .02)], S, G.n)
        if L > 1:
            for i in range(4): x = a+.64*(i+.5)/4; fbox(m, G, 'plain', x-.012, x+.012, y0, t, .03, .055, IRON, 'bto')
            fbox(m, G, 'plain', a, b, (y0+t)/2-.015, (y0+t)/2+.015, .025, .045, IRON, 'blr')

def steps(m, F, uc, way, mat='paint-socle-stone', w=1.3, d0=0, dep=1.0, n=9, lo=-2.4, tread=.27, door=None):
    """A stone landing before a door and a flight down along the wall (way: 1 towards +u, -1 towards -u), under the
    ground on a level plot. A kerb with a coping keeps its open side, never above the landing. n: its risers (0: only
    the landing); nine go down to 1.8 m under the floor."""
    D = Wall(F.p(uc, 0, 0), mul(F.u, way), F.n, F.flat); P = D.p; h = w/2; d1 = d0+dep; L = m.L; S = '#9c9486'; rise = .181; top = STEP
    end = h+(n-1)*tread if n else h; low = top-n*rise; k = [.72, .72, 1, 1]; first = {q: len(v) for q, v in m.faces.items()}
    m.face('plain', [P(-h, top, d0), P(h, top, d0), P(h, top, d1), P(-h, top, d1)], S, (0, 1, 0))
    side = [P(-h, lo, d1), P(end, lo, d1)]+([P(end, low, d1)] if n else [])+[P(h, top, d1), P(-h, top, d1)]
    m.face(mat, side, [.72, .72]+[.95]*(len(side)-2), F.n); m.face(mat, [P(-h, lo, d0), P(-h, lo, d1), P(-h, top, d1), P(-h, top, d0)], k, mul(D.u, -1))
    e = low if n else top; m.face(mat, [P(end, lo, d0), P(end, lo, d1), P(end, e, d1), P(end, e, d0)], k, D.u)
    if n and (L == 0 or m.lite): m.face('plain', [P(h, top, d0), P(end, low, d0), P(end, low, d1), P(h, top, d1)], '#857e72', (0, 1, 0))
    elif n:
        kd = d1-.16
        for i in range(1, n+1):
            x0, x1, y = h+(i-1)*tread, h+i*tread, top-i*rise
            m.face('plain', [P(x0, y+rise, d0), P(x0, y+rise, kd), P(x0, y, kd), P(x0, y, d0)], ['#7e776b', '#7e776b', '#6a645a', '#6a645a'], D.u)
            if i < n: m.face('plain', [P(x0, y, d0), P(x1, y, d0), P(x1, y, kd), P(x0, y, kd)], ['#8c8578', S, S, '#8c8578'], (0, 1, 0))
            if L > 1: fbox(m, D, 'plain', x0-.02, x0+.03, y+rise-.05, y+rise+.006, d0+.03, kd, '#aaa294', 'blro')
        ln = lambda x: top-(x-h)/(end-h)*(top-low); q = [(h, top), (h+.45, top), (end, low+.3)]   # the kerb's top: level by the landing, then down with the flight
        for (x0, y0), (x1, y1) in zip(q, q[1:]):
            m.face('plain', [P(x0, y0, kd), P(x1, y1, kd), P(x1, y1, d1+.03), P(x0, y0, d1+.03)], '#aaa294', (0, 1, 0))
            m.face('plain', [P(x0, y0-.07, d1+.03), P(x1, y1-.07, d1+.03), P(x1, y1, d1+.03), P(x0, y0, d1+.03)], '#928a7d', F.n)
            m.face(mat, [P(x0, ln(x0), d1), P(x1, ln(x1), d1), P(x1, y1, d1), P(x0, y0, d1)], .95, F.n); m.face(mat, [P(x0, ln(x0)-.2, kd), P(x1, ln(x1)-.2, kd), P(x1, y1, kd), P(x0, y0, kd)], .8, mul(F.n, -1))
        m.face('plain', [P(end, low, kd), P(end, low, d1+.03), P(end, low+.3, d1+.03), P(end, low+.3, kd)], '#928a7d', D.u)
    if door is not False:
        pts = [c[0] for q, v in m.faces.items() for f in v[first.get(q, 0):] for c in f]; c = F.p(uc if door is None else door, 0, 0)
        m.seat = dict(door=[round(c[0], 3), round(c[2], 3)], steps=dict(x0=min(p[0] for p in pts), x1=max(p[0] for p in pts), z0=min(p[2] for p in pts), z1=max(p[2] for p in pts), side='right' if way > 0 else 'left'))

def quoins(m, F, u, s, y0, y1, mat='paint-trim', k=.97):
    """Corner stones, long and short, up one side of a corner (hi, the corners by the front)."""
    if m.L < 2 or F.n[2] > .5 or (abs(F.n[0]) > .5 and u > 0): return
    n = int((y1-y0)/.5); h = (y1-y0)/n
    for i in range(n):
        w = .42 if i % 2 else .26; a, b = sorted((u, u-s*w)); fbox(m, F, mat, a, b, y0+i*h+.008, y0+(i+1)*h-.008, 0, .025, k-.03*(i % 3), 'bto')

def band(m, faces, mat, y0, y1, d, k=1, ext=None):
    """A moulding right round a block (string course, cornice): faces are (Wall, half length)."""
    for F, h in faces:
        P = F.p; e = h+d
        m.face(mat, [P(-e, y0, d), P(e, y0, d), P(e, y1, d), P(-e, y1, d)], k, F.n)
        m.face(mat, [P(-e, y0, d), P(e, y0, d), P(h, y0, 0), P(-h, y0, 0)], .7*k, (0, -1, 0))
        m.face(mat, [P(-e, y1, d), P(e, y1, d), P(h, y1, 0), P(-h, y1, 0)], k, (0, 1, 0))

# ---------------------------------------------------------------- roofs

@plain
def slope(m, mat, bl, br, tl, tr, out, nc, nr, lite=1):
    """A roof's slope, weathered: darker at the eaves, each patch a little its own."""
    if m.L == 0: m.face(mat, [bl, br, tr, tl], .94*lite, out); return
    if m.L == 1: nc, nr = max(2, nc//2), max(2, nr-1)
    K = {}
    for j in range(nr+1):
        for i in range(nc+1):
            t = j/nr; K[i, j] = lite*((.86 if j == 0 else .93 if j == nr else .97)+m.rng.uniform(-.055, .04))
    at = lambda i, j: lerp(lerp(bl, br, i/nc), lerp(tl, tr, i/nc), j/nr)
    for j in range(nr):
        if j == nr-1 and dot(sub(tl, tr), sub(tl, tr)) < 1e-6:
            for i in range(nc): m.face(mat, [at(i, j), at(i+1, j), tl], [K[i, j], K[i+1, j], K[0, nr]], out)
            continue
        for i in range(nc): m.face(mat, [at(i, j), at(i+1, j), at(i+1, j+1), at(i, j+1)], [K[i, j], K[i+1, j], K[i+1, j+1], K[i, j+1]], out)

def capline(m, a, b, mat='paint-roof-rr', r=.13, lite=1):
    """Ridge or hip tiles from a to b: one long capping, or (hi) tile by tile, each lapping the last."""
    if m.L == 0 or m.lite: return
    ax = unit(sub(b, a)); side = unit(cross(ax, (0, 1, 0))); up = cross(side, ax)
    if up[1] < 0: up = mul(up, -1)
    ln = math.sqrt(dot(sub(b, a), sub(b, a))); n = max(1, round(ln/.8)) if m.L > 1 else 1
    prof = [(-1, -.62), (-.62, .22), (0, .5), (.62, .22), (1, -.62)] if m.L > 1 else [(-1, -.55), (-.5, .4), (.5, .4), (1, -.55)]
    for i in range(n):
        p, q = lerp(a, b, i/n), lerp(a, b, min(1, (i+1)/n+(.05/ln if n > 1 else 0))); k = lite*(.9+(.07*((i*7) % 3-1) if n > 1 else 0))
        A = [add(p, add(mul(side, x*r*1.08), mul(up, y*r*1.08))) for x, y in prof]; B = [add(q, add(mul(side, x*r*(.93 if n > 1 else 1.08)), mul(up, y*r*(.93 if n > 1 else 1.08)))) for x, y in prof]
        for j in range(len(prof)-1): m.face(mat, [A[j], A[j+1], B[j+1], B[j]], k, add(mul(side, (prof[j][0]+prof[j+1][0])/2), mul(up, .6)))
        m.face(mat, A, k*.7, mul(ax, -1))
        if i == n-1: m.face(mat, B, k*.7, ax)

def tileends(m, a, b, out, rise, lite=1):
    """Pantiles' round ends along an eave (hi): each a half barrel running back under the slope."""
    if m.L < 2 or out[2] > .5: return   # the back's eave does without
    ln = math.sqrt(dot(sub(b, a), sub(b, a))); n = int(ln/.58); ax = unit(sub(b, a)); r = .115
    back = unit(add(mul(out, -1), (0, rise, 0)))
    for i in range(n):
        c = lerp(a, b, (i+.5)/n); k = lite*(.88+.12*((i*13) % 7)/7); c = add(c, mul(out, .03))
        arc = [(-1, 0), (-.6, .75), (.6, .75), (1, 0)]
        A = [add(c, add(mul(ax, x*r), (0, y*r, 0))) for x, y in arc]; B = [add(add(p, mul(back, .3)), (0, -.035, 0)) for p in A]
        for j in range(3): m.face('paint-roof-rr', [A[j], A[j+1], B[j+1], B[j]], k, add((0, 1, 0), mul(ax, arc[j][0]+arc[j+1][0])))
        m.face('paint-roof-rr', A, k*.42, out)

def gutter(m, a, b, out, col=ZINC):
    """A half-round gutter hung along an eave."""
    if m.L == 0 or m.lite: return
    n = 4 if m.L > 1 else 2; r = .07; up = (0, 1, 0)
    c0, c1 = add(a, mul(out, r)), add(b, mul(out, r)); ax = unit(sub(b, a))
    R = [(math.cos(math.pi*(1+j/n)), math.sin(math.pi*(1+j/n))) for j in range(n+1)]
    A, B = [[add(c, add(mul(out, -x*r), mul(up, y*r))) for x, y in R] for c in (c0, c1)]
    for j in range(n): m.face('plain', [A[j], A[j+1], B[j+1], B[j]], col, add(mul(out, -(R[j][0]+R[j+1][0])), mul(up, R[j][1]+R[j+1][1])))
    m.face('plain', A, col, mul(ax, -1)); m.face('plain', B, col, ax)
    if m.L > 1:
        ln = math.sqrt(dot(sub(b, a), sub(b, a))); k = max(2, int(ln/1.5))
        for i in range(k+1):
            c = lerp(c0, c1, (i+.2)/(k+.4))
            for j in range(0, n, 2):
                p, q = [add(add(c, add(mul(out, -R[z][0]*r*1.08), mul(up, R[z][1]*r*1.08))), (0, 0, 0)) for z in (j, j+2)]
                m.face('plain', [p, q, add(q, mul(ax, .03)), add(p, mul(ax, .03))], '#5d5a54', add(mul(out, -(R[j][0]+R[j+2][0])), mul(up, -1)))

def downpipe(m, F, u, y1, d1, y0=LOW+.1, col=ZINC):
    """From the gutter (y1, d1 out from the wall) back to the wall and down it to the ground."""
    if m.L == 0 or m.lite: return
    n = 5 if m.L > 1 else 3; P = F.p
    tube(m, 'plain', [P(u, y1, d1), P(u, y1-.12, d1), P(u, y1-.12-min(.45, d1*.7), .115), P(u, y0, .115)], .042, n, col, False)
    if m.L > 1:
        y = .5
        while y < y1-.8: fbox(m, F, 'plain', u-.06, u+.06, y, y+.04, 0, .165, '#5d5a54', 'bto'); y += 1.7

class Roof:
    """What a roof gives its walls: y(s), the line of its underside at s out from the ridge's line, and its eaves."""

def gableroof(m, cx, cz, along, span, y, rise, o, axis, edge='paint-roof-rr', soffit=(WOOD, '#8a7358'), t=.12, ends=None, mat='paint-roof',
              edgecol=.8, tiles=False, gut=True, oe=None, cap=True, gutcol=ZINC, ridge='paint-roof-rr', bare=False):
    """A pitched roof with thickness: along the ridge (axis 'x' or 'z'), span across it. ends: the overhang at each end."""
    ends = ends or ((o, o) if oe is None else (oe, oe))
    R = (lambda r, yy, s: (cx+r, y+yy, cz+s)) if axis == 'x' else (lambda r, yy, s: (cx+s, y+yy, cz+r))
    ra, sa = ((1, 0, 0), (0, 0, 1)) if axis == 'x' else ((0, 0, 1), (1, 0, 0))
    a, b, hs = -along/2-ends[0], along/2+ends[1], span/2+o; e = -.05
    r = Roof(); r.under = lambda s: y+rise-(rise-e)*abs(s)/hs-t; r.top = lambda s: y+rise-(rise-e)*abs(s)/hs
    for s in (-1, 1):
        out = add(mul(sa, s*rise), (0, hs, 0)); n = mul(sa, s)
        if not bare: slope(m, mat, R(a, e, s*hs), R(b, e, s*hs), R(a, rise, 0), R(b, rise, 0), out, max(3, int((b-a)/1.8)), 4)
        tt = t
        m.face(edge, [R(a, e, s*hs), R(b, e, s*hs), R(b, e-tt, s*hs), R(a, e-tt, s*hs)], edgecol, n)
        m.face(soffit[0], [R(a, e-tt, s*hs), R(b, e-tt, s*hs), R(b, rise-tt, 0), R(a, rise-tt, 0)], soffit[1] if not isinstance(soffit[1], (int, float)) else soffit[1]*.7, (0, -1, 0))
        for q, d in ((a, -1), (b, 1)):
            m.face(edge, [R(q, e, s*hs), R(q, rise, 0), R(q, rise-tt, 0), R(q, e-tt, s*hs)], edgecol, mul(ra, d))
        if tiles: tileends(m, R(a+.05, e, s*hs), R(b-.05, e, s*hs), n, rise/hs)
        if gut: gutter(m, R(a+.04, e-.05, s*(hs+.005)), R(b-.04, e-.05, s*(hs+.005)), n, gutcol)
    if cap: capline(m, R(a-.02, rise, 0), R(b+.02, rise, 0), ridge)
    if m.L and edge == 'paint-trim' or m.L > 1:  # bargeboards proud of the verge
        for q, d in ((a, -1), (b, 1)):
            for s in (-1, 1):
                w = .2; g = .035
                O = [R(q+d*g, e+.01, s*hs), R(q+d*g, rise+.01, 0), R(q+d*g, rise-w, 0), R(q+d*g, e-w, s*hs)]
                k = .97 if edge.startswith('paint-trim') else edgecol
                m.face(edge, O, k, mul(ra, d)); m.face(edge, [O[3], O[2], R(q, rise-w, 0), R(q, e-w, s*hs)], .7 if not isinstance(k, str) else k, (0, -1, 0))
    r.eave, r.edge = y+e, hs-span/2
    return r

def hiproof(m, cx, cz, W, D, y, rise, o, tiles=True, soffit=(WOOD, '#8a7358'), gut=True, t=.15):
    """A hipped roof, its ridge along the longer side."""
    hw, hd = W/2+o, D/2+o; e = y+.04-o*rise/min(hw, hd); top = y+.04+rise
    r = max(hw-hd, 0) if W >= D else max(hd-hw, 0)
    P = lambda x, yy, z: (cx+x, yy, cz+z)
    A, B, C, E = P(-hw, e, -hd), P(hw, e, -hd), P(hw, e, hd), P(-hw, e, hd)
    r0, r1 = (P(-r, top, 0), P(r, top, 0)) if W >= D else (P(0, top, -r), P(0, top, r))
    fr = [(A, B, r0, r1, (0, hd, -rise)), (E, C, r0, r1, (0, hd, rise)), (A, E, r0, r0, (-rise, hw, 0)), (B, C, r1, r1, (rise, hw, 0))] if W >= D else \
         [(A, E, r0, r1, (-rise, hw, 0)), (B, C, r0, r1, (rise, hw, 0)), (A, B, r0, r0, (0, hd, -rise)), (E, C, r1, r1, (0, hd, rise))]
    for a, b, c, d, out in fr:
        slope(m, 'paint-roof', a, b, c, d, out, max(3, int(math.dist(a, b)/1.8)), 4)
        n = unit((out[0], 0, out[2])); lo = lambda p: (p[0], p[1]-t, p[2])
        m.face('paint-roof-rr', [a, b, lo(b), lo(a)], .72, n)
        if tiles: tileends(m, lerp(a, b, .012), lerp(a, b, .988), n, rise/min(hw, hd))
        if gut: gutter(m, add(lerp(a, b, .004), (0, -.05, 0)), add(lerp(a, b, .996), (0, -.05, 0)), n)
    lo = [(p[0], p[1]-t, p[2]) for p in (A, B, C, E)]
    m.face(soffit[0], lo, soffit[1], (0, -1, 0))
    for c, q in ((A, r0), (B, r1 if W >= D else r0), (C, r1), (E, r0 if W >= D else r1)): capline(m, c, q, r=.12)
    if r > .1: capline(m, r0, r1)
    R = Roof(); R.under = lambda s: e-t; R.top = lambda s: top-(top-e)*abs(s)/min(hw, hd); R.eave = e; R.edge = o; R.soff = e-t
    return R

def rafters(m, F, half, y, d, col='#6a4e36', every=1.0, drop=0):
    """Rafters' tails under an eave (hi)."""
    if m.L < 2 or F.n[2] > .5: return
    n = int(2*half/every)
    for i in range(n+1):
        u = -half+.12+(2*half-.24)*i/n; m_ = .045
        fbox(m, F, WOOD, u-m_, u+m_, y-.13, y+.02+drop, 0, d, col, 'bt')

def parapet(m, cx, cz, W, D, h, wallm, top=.45, out=.06, cope=True, coping=.1, copek='paint-trim', d=.22, drains=True):
    """A flat roof behind its parapet: the walls' upstand (standing `out` proud), a coping, the roof sunk behind it."""
    hw, hd = W/2+out, D/2+out; y1 = h+top
    if m.L == 0:
        for F, u in zip(sides(cx, cz, 2*hw, 2*hd), (hw, hw, hd, hd)): m.face(wallm, [F.p(-u, h), F.p(u, h), F.p(u, y1), F.p(-u, y1)], .97, F.n)
        m.face('paint-flat', [(cx-hw, y1, cz-hd), (cx+hw, y1, cz-hd), (cx+hw, y1, cz+hd), (cx-hw, y1, cz+hd)], .95, (0, 1, 0))
        if cope: box(m, 'paint-trim', (cx, y1, cz), (2*hw+.08, coping, 2*hd+.08), .97, skip='ot')
        return
    fl = y1-.38; iw, id_ = hw-d, hd-d
    for F, u, v in zip(sides(cx, cz, 2*hw, 2*hd), (hw, hw, hd, hd), (iw, iw, id_, id_)):
        P = F.p
        m.face(wallm, [P(-u, h), P(u, h), P(u, y1), P(-u, y1)], [.9, .9, 1, 1], F.n)
        m.face(wallm, [P(-u, h), P(u, h), P(u-out, h, -out), P(-u+out, h, -out)], .7, (0, -1, 0))
        m.face(wallm, [P(-v, fl, -d), P(v, fl, -d), P(v, y1, -d), P(-v, y1, -d)], [.75, .75, .95, .95], mul(F.n, -1))
        e = .05 if cope else 0; c = copek if cope else wallm; yc = y1+(coping if cope else 0)
        m.face(c, [P(-u-e, yc, e), P(u+e, yc, e), P(v-e, yc, -d-e), P(-v+e, yc, -d-e)], [1, .96, .98, 1], (0, 1, 0))
        if cope:
            m.face(c, [P(-u-e, y1, e), P(u+e, y1, e), P(u+e, yc, e), P(-u-e, yc, e)], .95, F.n)
            m.face(c, [P(-u-e, y1, e), P(u+e, y1, e), P(u, y1, 0), P(-u, y1, 0)], .65, (0, -1, 0))
            if m.L > 1: m.face(c, [P(-v+e, y1, -d-e), P(v-e, y1, -d-e), P(v-e, yc, -d-e), P(-v+e, yc, -d-e)], .85, mul(F.n, -1))
    q = lambda x, z: (cx+x, fl, cz+z)
    n = 3 if m.L > 1 else 1
    for i in range(n):
        for j in range(n):
            a, b = [-iw+2*iw*(i+k)/n for k in (0, 1)]; c, e = [-id_+2*id_*(j+k)/n for k in (0, 1)]
            k = lambda x, z: .8 if abs(x) > iw-.01 or abs(z) > id_-.01 else .97
            m.face('paint-flat', [q(a, c), q(b, c), q(b, e), q(a, e)], [k(a, c), k(b, c), k(b, e), k(a, e)], (0, 1, 0))

def chimney(m, x, z, y0, y1, s, mat='paint-chimney', pots=2, axis='z', flash=None):
    """A stack with an oversailing cap, pots, and lead where it leaves the roof (flash: the roof's height there)."""
    if m.L == 0 or m.lite:
        box(m, mat, (x, y0, z), (s, y1-.2-y0, s), .95, skip='ot'); box(m, mat, (x, y1-.2, z), (s+.15, .13, s+.15), .97, skip='o')
        for i in range(1): q = 0; box(m, 'plain', (x, y1-.07, z+q) if axis == 'z' else (x+q, y1-.07, z), (.17, .44, .17), POT, skip='ot')
        return
    c = y1-.3
    box(m, mat, (x, y0, z), (s, c-y0, s), [.9, .9, .97, .97], skip='ot')
    box(m, mat, (x, c, z), (s+.09, .1, s+.09), .92, skip='t'); box(m, mat, (x, c+.1, z), (s+.17, .12, s+.17), .98, skip='')
    box(m, 'plain', (x, c+.22, z), (s+.03, .08, s+.03), '#8f897d')
    if flash is not None: box(m, 'plain', (x, flash-.12, z), (s+.05, .3, s+.05), '#5f6266', skip='o')
    n = 10 if m.L > 1 else 5
    for i in range(pots):
        q = (i-(pots-1)/2)*s*.46; p = (x, y1-.01, z+q) if axis == 'z' else (x+q, y1-.01, z); r = .1
        prof = [(r*1.12, 0), (r*.95, .06), (r*.86, .3), (r*1.12, .32), (r*1.1, .38), (r*.75, .38), (r*.7, .3)] if m.L > 1 else [(r*1.1, 0), (r*.88, .28), (r*1.12, .3), (r*1.08, .37), (r*.7, .34)]
        lathe(m, 'plain', p, prof[:-1], n, POT); a, b = prof[-2], prof[-1]
        lathe(m, 'plain', p, [a, (0, b[1])], n, '#241a16')

# ---------------------------------------------------------------- things on houses

def plants(m, a, b, w, h, blooms, every=.3, green='#47703a', dens=1):
    """Flowers along a box or trough from a to b: a dark leafy heap, sprays of leaves breaking its outline, blooms."""
    r = m.rng; ln = math.dist(a, b); ax = unit(sub(b, a)); sd = unit(cross(ax, (0, 1, 0))); G = hexc(green)
    if sd[0]*(a[0]+b[0])+sd[2]*(a[2]+b[2]) < 0: sd = mul(sd, -1)   # its front is away from the house
    if m.L == 0 or m.lite:
        F = Wall(lerp(a, b, .5), ax, sd); c = lerp(G, hexc(blooms[0]), .22); fbox(m, F, 'plain', -ln/2, ln/2, 0, h*.75, -w/2, w/2, tuple(v*.9 for v in c), 'o', taper=w*.3); return
    n = max(1, round(ln/(1.1 if m.L == 1 else .45))); prof = [(-.38, 0), (-.2, .62), (.24, .56), (.4, 0)]; rings = []
    for i in range(n+1):
        c = lerp(a, b, i/n); rings.append([(add(c, add(mul(sd, x*w), (0, y*h*r.uniform(.8, 1.1), 0))), mul(G, (.42+.4*y)*r.uniform(.9, 1.1))) for x, y in prof])
    for A, B in zip(rings, rings[1:]):
        for j in range(3): m.face('plain', [q[0] for q in (A[j], A[j+1], B[j+1], B[j])], [q[1] for q in (A[j], A[j+1], B[j+1], B[j])], add(mul(sd, prof[j][0]+prof[j+1][0]), (0, .3, 0)))
    for e, d in ((rings[0], -1), (rings[-1], 1)): m.face('plain', [q[0] for q in e], [q[1] for q in e], mul(ax, d))
    n = max(3, round(ln/(.5 if m.L == 1 else .22)*max(1, dens)))
    for i in range(n):  # sprays: standing along the back and hanging over the front by turns
        t = (i+.5)/n; k = r.uniform(.85, 1.2); hang = i % 2; c = add(lerp(a, b, t), add(mul(sd, w*(.36 if hang else -.05)), (0, h*(.38 if hang else .72)*k, 0)))
        o = add(add(sd, mul(ax, r.uniform(-.5, .5))), (0, .25 if hang else .5, 0)); z = h*(2.35 if m.L == 1 else 1.7)*k
        card(m, c, o, z*1.35, z*(.95 if hang else 1.05), mul(G, r.uniform(1.0, 1.5)), .05, (0, 1), r.uniform(-.35, .35))
    for i in range(int(ln*(5.5 if m.L == 1 else 11)*dens)+2):
        t = r.random(); y = r.uniform(.3, 1.15); c = add(lerp(a, b, .03+.94*t), add(mul(sd, w*(.62-.35*y*y)+.02), (0, y*h, 0)))
        z = r.uniform(.04, .06)*(1.3 if m.L == 1 else 1); cc = hexc(blooms[r.randrange(len(blooms))]); o = unit(add(sd, (0, .7, 0))); u = unit(cross(o, ax)); v = cross(o, u); g = r.random()*6; N = 3 if m.L == 1 else 5
        ring = [add(c, add(mul(u, z*math.cos(g+q*2*math.pi/N)), mul(v, z*math.sin(g+q*2*math.pi/N)))) for q in range(N)]
        if m.L == 1: m.face('plain', ring, [mul(cc, .8), cc, cc], o); continue
        tip = add(c, mul(o, -z*.35))
        for q in range(N): m.face('plain', [ring[q], ring[(q+1) % N], tip], [cc, cc, mul(cc, .6)], o)

def windowbox(m, F, uc, y, w, blooms, d=.0, col='#8a5a38'):
    if m.L: fbox(m, F, WOOD, uc-w/2, uc+w/2, y-.2, y, d+.02, d+.24, col, 'bt')
    plants(m, F.p(uc-w/2+.02, y-.04, d+.14), F.p(uc+w/2-.02, y-.04, d+.14), .26, .24, blooms, dens=1.1)

def railing(m, F, u0, u1, d, y, h, col=IRON, ret=True, gap=None):
    """An iron railing round a balcony: bars under a handrail, back to the wall at each end."""
    P = F.p; L = m.L
    path = [((u0, 0), (u0, d)), ((u0, d), (u1, d)), ((u1, d), (u1, 0))] if ret else [((u0, d), (u1, d))]
    for side, ((a, p), (b, q)) in enumerate(path):
        A, B = P(a, y, p), P(b, y, q); ax = unit(sub(B, A)); up = (0, 1, 0)
        rail = lambda yy, r, n: tube(m, 'plain', [add(A, (0, yy, 0)), add(B, (0, yy, 0))], r, n, col, False)
        if L == 0: rail(h, .03, 3); continue
        rail(h, .028, 5 if L > 1 else 4); rail(.1, .014, 4 if L > 1 else 3)
        ln = math.dist(A, B); n = max(2, round(ln/(gap or (.14 if L > 1 else .7 if m.lite else .34))))
        for i in range(n+1):
            if ret and (side, i) in ((0, n), (2, 0)): continue   # the corner posts are the front's
            c = lerp(A, B, i/n); fat = i in (0, n); tube(m, 'plain', [add(c, (0, 0, 0)), add(c, (0, h, 0))], .02 if fat else .0095 if L > 1 else .012, 4 if fat or L > 1 else 3, col, False)

def balcony(m, F, uc, w, y, mat, out=1.2, th=.18, blooms=None, knee=.45):
    """A stone balcony on brackets, an iron railing, a trough of flowers on it."""
    a, b = uc-w/2, uc+w/2
    if m.L == 0: fbox(m, F, mat, a, b, y, y+th, 0, out, .9)
    else:
        fbox(m, F, mat, a, b, y+.06, y+th, 0, out, .95); fbox(m, F, mat, a+.05, b-.05, y, y+.06, 0, out-.05, .8, 'bt')
        n = 2 if w < 2.2 else 3 if w < 4 else 4
        for i in range(n):
            u = a+.3+(w-.6)*i/(n-1); P = F.p; k = .07
            for s in (-1, 1): m.face(mat, [P(u+s*k, y, 0), P(u+s*k, y, out*.72), P(u+s*k, y-knee*.27, out*.66), P(u+s*k, y-knee*.45, out*.3), P(u+s*k, y-knee, 0)], .8, mul(F.u, s))
            for p, q in (((y, out*.72), (y-knee*.27, out*.66)), ((y-knee*.27, out*.66), (y-knee*.45, out*.3)), ((y-knee*.45, out*.3), (y-knee, 0))): m.face(mat, [P(u-k, p[0], p[1]), P(u+k, p[0], p[1]), P(u+k, q[0], q[1]), P(u-k, q[0], q[1])], .85, add(F.n, (0, -.6, 0)))
    railing(m, F, a+.05, b-.05, out-.05, y+th, .95)
    if blooms:
        t = w*.78/2; yy = y+th+.68
        if m.L: fbox(m, F, 'plain', uc-t, uc+t, yy, yy+.17, out-.03, out+.15, '#9a5b3c', '')
        plants(m, F.p(uc-t+.03, yy+.14, out+.05), F.p(uc+t-.03, yy+.14, out+.05), .27, .23, blooms)

@plain
def awning(m, F, u0, u1, y, out, drop, cols, n):
    """A striped shop awning on its arms: a valance cut in scallops, its cheeks open."""
    P = F.p
    if m.L == 0: n = max(5, n//2) | 1
    for i in range(n):
        a, b = u0+(u1-u0)*i/n, u0+(u1-u0)*(i+1)/n; c = cols[i % 2]; k = lambda s: tuple(x*s for x in hexc(c))
        m.face('plain', [P(a, y, .05), P(b, y, .05), P(b, y-drop*.44, out*.5), P(a, y-drop*.44, out*.5)], [k(.86), k(.86), k(1), k(1)], (0, 1, 0)) if m.L else None
        m.face('plain', [P(a, y-drop*.44, out*.5), P(b, y-drop*.44, out*.5), P(b, y-drop, out), P(a, y-drop, out)], [k(1), k(1), k(.95), k(.95)], (0, 1, 0)) if m.L else \
            m.face('plain', [P(a, y, .05), P(b, y, .05), P(b, y-drop, out), P(a, y-drop, out)], k(.96), (0, 1, 0))
        z = y-drop; s = [(a, z-.17), ((a*.8+b*.2), z-.215), ((a+b)/2, z-.23), ((a*.2+b*.8), z-.215), (b, z-.17)] if m.L > 1 else [(a, z-.17), ((a+b)/2, z-.23), (b, z-.17)] if m.L else [(a, z-.2), (b, z-.2)]
        m.face('plain', [P(a, z, out)]+[P(x, v, out+.012) for x, v in s]+[P(b, z, out)], k(.86), F.n)
    if m.L:
        tube(m, 'plain', [P(u0, y-drop-.01, out-.02), P(u1, y-drop-.01, out-.02)], .02, 4, '#d8d8d4', False)
        for u in (u0+.12, (u0+u1)/2, u1-.12)[:3 if m.L > 1 else 3:2 if m.L == 1 else 1]: tube(m, 'plain', [P(u, y-drop-.3, .02), P(u, y-drop-.03, out-.05)], .016, 4, '#c8c8c4', False)
        fbox(m, F, 'plain', u0-.04, u1+.04, y-.03, y+.09, 0, .1, '#e4e2da')

@plain
def cafeset(m, c, parasol=None, turn=.4, cloth='#f4efe6'):
    """A bistro table and three chairs, under a parasol or not."""
    x, y, z = c; L = m.L; I = IRON
    if L == 0:
        lathe(m, 'plain', c, [(.45, .74), (0, .76)], 5, cloth); box(m, 'plain', c, (.07, .74, .07), I, skip='ot')
        if parasol: tube(m, 'plain', [(x, y+.7, z), (x, y+2.2, z)], .025, 3, '#d8cfbe', False)
    else:
        n = 18 if L > 1 else 8
        lathe(m, 'plain', c, [(.42, .705), (.45, .72), (.45, .75), (0, .752)], n, cloth)
        lathe(m, 'plain', c, [(.24, 0), (.22, .03), (.05, .06), (.03, .12), (.03, .71)], 8 if L > 1 else 5, I)
    for q in range(3):
        a = turn+q*2.094; d = .82 if q else .86; p = (x+math.cos(a)*d, y, z+math.sin(a)*d); F = Wall(p, (-math.sin(a), 0, math.cos(a)), (math.cos(a), 0, math.sin(a)))
        if L == 0: m.face('plain', [F.p(-.2, .45, -.2), F.p(.2, .45, -.2), F.p(.2, .45, .2), F.p(-.2, .45, .2)], I, (0, 1, 0)); m.face('plain', [F.p(-.19, .46, .2), F.p(.19, .46, .2), F.p(.18, .88, .25), F.p(-.18, .88, .25)], I, F.n); continue
        fbox(m, F, WOOD, -.2, .2, .43, .46, -.2, .2, '#9a7448', '')
        for u in (-.18, .18):
            tube(m, 'plain', [F.p(u, 0, -.2), F.p(u, .44, -.17)], .013, 4 if L > 1 else 3, I, False); tube(m, 'plain', [F.p(u, 0, .22), F.p(u, .45, .18), F.p(u, .88, .26)], .013, 4 if L > 1 else 3, I, False)
        for v in ((.6, .68), (.76, .86)): fbox(m, F, WOOD, -.19, .19, v[0], v[1], .205+(v[0]-.45)*.18, .225+(v[0]-.45)*.18, '#9a7448', '')
    if parasol:
        n = 8; R = 1.3; h0, h1 = 2.12, 2.55
        if L: tube(m, 'plain', [(x, y+.7, z), (x, y+h1+.06, z)], .022, 6 if L > 1 else 4, '#d8cfbe'); lathe(m, 'plain', c, [(.05, h1), (0, h1+.09)], 5, '#d8cfbe')
        for j in range(n):
            a, b = (j/n*2*math.pi, (j+1)/n*2*math.pi); f = lambda r, yy, t: (x+r*math.cos(t), y+yy, z+r*math.sin(t)); k = .92 if j % 2 else 1; col = lambda s: tuple(v*s*k for v in hexc(parasol)); o = (0, 1, 0)
            if L == 0: m.face('plain', [f(R, h0, a), f(R, h0, b), f(0, h1, 0)], col(.95), o); continue
            m.face('plain', [f(R*.55, h1-.16, a), f(R*.55, h1-.16, b), f(0, h1, 0)], [col(1), col(1), col(.92)], o)
            m.face('plain', [f(R, h0+.04, a), f(R, h0+.04, b), f(R*.55, h1-.16, b), f(R*.55, h1-.16, a)], [col(.92), col(.92), col(1), col(1)], o)
            h = (a+b)/2; m.face('plain', [f(R, h0+.04, a), f(R, h0+.04, b), f(R*1.005, h0-.1, b), f(R*.985, h0-.14, h), f(R*1.005, h0-.1, a)], col(.85), (math.cos(h), 0, math.sin(h)))
            if L > 1: tube(m, 'plain', [f(.03, h0-.05, a), f(R*.55, h1-.18, a)], .008, 3, '#d8cfbe', False)

@plain
def bench(m, c, ln, face=(0, 0, -1), col='#7f5c3a'):
    F = Wall(c, (1, 0, 0) if face[0] == 0 else (0, 0, 1), face); h = ln/2
    if m.L == 0: fbox(m, F, WOOD, -h, h, .42, .47, -.2, .2, col, 'blro'); m.face(WOOD, [F.p(-h, .55, -.2), F.p(h, .55, -.2), F.p(h, .95, -.25), F.p(-h, .95, -.25)], col, F.n); return
    for u in (-h+.12, h-.12):
        for d in (-.17, .16): fbox(m, F, WOOD, u-.03, u+.03, 0, .44 if d > 0 else .95, d-.03, d+.03, '#5d4229', 'o')
    for d in (-.15, 0, .15): fbox(m, F, WOOD, -h, h, .44, .475, d-.065, d+.065, col, 'o' if m.L > 1 else 'olr')
    for y in (.62, .8): fbox(m, F, WOOD, -h, h, y, y+.11, -.14, -.11, col, '' if m.L > 1 else 'olr')

@plain
def logs(m, c, axis, n, rows, ln, r=.13, col='#6d4a2e'):
    """A stack of split logs, their ends showing."""
    k = 7 if m.L > 1 else 5; ax = (1, 0, 0) if axis == 'x' else (0, 0, 1); sd = (0, 0, 1) if axis == 'x' else (1, 0, 0)
    if m.L == 0:
        s = (ln, rows*r*1.75, n*r*2) if axis == 'x' else (n*r*2, rows*r*1.75, ln); box(m, 'plain', c, s, '#8a6442'); return
    for j in range(rows):
        for i in range(n-(j % 2)):
            R = r*m.rng.uniform(.82, 1.05); q = add(c, add(mul(sd, (i-(n-1-(j % 2))/2)*r*2), (0, r+j*r*1.72, 0))); o = m.rng.uniform(-.05, .05)
            a, b = add(q, mul(ax, -ln/2+o)), add(q, mul(ax, ln/2+o)); s = m.rng.uniform(.8, 1.1)
            tube(m, 'plain', [a, b], R, k, tuple(x*s for x in hexc(col)), False, turn=m.rng.random())
            for e, d in ((a, -1), (b, 1)): 
                g = m.rng.uniform(.85, 1.05); x = unit(cross(mul(ax, d), (0, 1, 0)))
                m.face('plain', [add(e, add(mul(x, R*.99*math.cos(t)), (0, R*.99*math.sin(t), 0))) for t in (z/k*2*math.pi for z in range(k))], tuple(v*g for v in hexc('#c39a68')), mul(ax, d))

# ---------------------------------------------------------------- trees and vines

def card(m, c, out, w, h, col, wt, quarter=(0, 0), roll=0, mat='leaves'):
    """A spray of leaves: one of the leaf picture's quarters on a flat card (v 0 at its top)."""
    out = unit(out); x = unit(cross((0, 1, 0), out)) if abs(out[1]) < .95 else (1, 0, 0); y = cross(out, x)
    a, b = math.cos(roll), math.sin(roll); X, Y = add(mul(x, a), mul(y, b)), add(mul(y, a), mul(x, -b))
    q = [(-1, -1), (1, -1), (1, 1), (-1, 1)]; u0, v0 = quarter[0]*.5+.015, quarter[1]*.5+.015
    m.face(mat, [add(c, add(mul(X, s*w/2), mul(Y, t*h/2))) for s, t in q], col, None,
           [(u0+.47*(s+1)/2, v0+.47*(1-t)/2, wt) for s, t in q], [out]*4)

def swaylathe(m, c, prof, n, cols, H, jit=0, bend=(0, 0), wt=None):
    """A trunk or a dense crown that moves in the wind, shaded round. prof: (radius, y)."""
    r = m.rng; rows = []
    for i, (R, y) in enumerate(prof):
        t = max(0, y)/H; ox, oz = bend[0]*t*t, bend[1]*t*t; row = []
        for j in range(n):
            a = (j+.5*(i % 2))/n*2*math.pi; k = R*(1+r.uniform(-jit, jit))
            row.append(((c[0]+ox+k*math.cos(a), c[1]+y, c[2]+oz+k*math.sin(a)), unit((math.cos(a), .25, math.sin(a))), min(1, t) if wt is None else wt))
        rows.append(row)
    for i in range(len(rows)-1):
        for j in range(n):
            A, B = rows[i], rows[i+1]; j2 = (j+1) % n
            tr = [(A[j], A[j2], B[j]), (A[j2], B[j2], B[j])] if i % 2 == 0 else [(A[j], A[j2], B[j2]), (A[j], B[j2], B[j])]
            for q in tr:
                if len({tuple(round(v, 4) for v in p[0]) for p in q}) < 3: continue
                cs = []
                for p in q:
                    f = cols(i if p in A else i+1); s = r.uniform(.9, 1.1); cs.append(tuple(v*s for v in f))
                m.face('sway', [p[0] for p in q], cs, q[0][1], [(0, 0, p[2]) for p in q], [p[1] for p in q])

def cypress(m, c, H, R):
    """A Mediterranean cypress: a dense dark flame, feathered with sprays lying close along it."""
    L = m.L; r = m.rng; bark, lo, hi = hexc('#5a4433'), hexc('#24402a'), hexc('#3f6638')
    prof = [(.1, -.3), (.09, .45)]
    body = [(.45, .4), (.86, 1.1), (1, 2.2), (.95, 4), (.74, 6.2), (.47, 8.2), (.2, 9.7), (0, 10.5)]
    if L == 0: body = [(.75, .3), (1.12, 2.6), (1.0, 5.6), (.55, 8.6), (0, 10.5)]; hi = hexc('#4c7f49')
    s = H/10.5
    swaylathe(m, c, [(a*1.3, b) for a, b in prof], 3 + 2*L, lambda i: bark, H)
    full = 1.12 if L == 0 else 1.0 if m.lite else .74; lo = hexc('#2f5f37') if L == 0 or m.lite else hexc('#2f5534'); hi = hexc('#4c7f49') if m.lite else hi; b = [(a*R*full, y*s) for a, y in body]
    swaylathe(m, c, b, 6 if m.lite else {0: 3, 1: 7, 2: 12}[L], lambda i: lerp(lo, hi, i/len(b)), H, 0 if L == 0 else .13)
    n = 0 if L == 0 or m.lite else {1: 46, 2: 64}[L]; k = {0: 1, 1: 1.25, 2: 1.05}[L]
    for i in range(n):
        t = (i+.5)/n; y = (.7+9.2*t**.92)*s
        j = next(q for q in range(len(b)-1) if b[q][1] <= y <= b[q+1][1] or q == len(b)-2)
        f = min(1, max(0, (y-b[j][1])/(b[j+1][1]-b[j][1]))); rad = b[j][0]+(b[j+1][0]-b[j][0])*f
        a = i*2.39996; o = (math.cos(a), .12, math.sin(a)); w = (.8+rad*1.05)*k
        g = tuple(v*r.uniform(1.0, 1.45) for v in lerp(lo, hi, .35+.65*t))
        card(m, (c[0]+math.cos(a)*(rad*1.12+.03), c[1]+y, c[2]+math.sin(a)*(rad*1.12+.03)), add(o, (r.uniform(-.25, .25), 0, r.uniform(-.25, .25))), w, w*1.45, g, y/H, (0, 0), r.uniform(-.2, .2))

@plain
def olive(m, c, H=3.9, R=1.55):
    """An old olive: a twisted trunk that forks, a loose silver-green crown."""
    L = m.L; r = m.rng; bark = hexc('#6b6053'); n = {0: 4, 1: 6, 2: 9}[L]
    swaylathe(m, c, [(.34, -.25), (.24, .25), (.19, .8), (.2, 1.3)] if L else [(.3, -.25), (.17, 2.1)], n, lambda i: tuple(v*(.75+.1*i) for v in bark), H, .12 if L else 0, (.6, .2))
    fork = add(c, (.08, 1.15, .03)); heads = [(.75, 2.75, .2, .95), (-.65, 2.6, .45, .9), (-.1, 2.8, -.75, .95), (.05, 3.25, .1, .85)]
    for hx, hy, hz, hr in (heads if L else []):
        p = fork; q = add(c, (hx*.8, hy-.2, hz*.8)); d = sub(q, p)
        for z in range(4 if L == 1 else 6):
            a, b = (z/(4 if L == 1 else 6)*2*math.pi, (z+1)/(4 if L == 1 else 6)*2*math.pi)
            P = lambda o, t, k: (o[0]+k*math.cos(t), o[1], o[2]+k*math.sin(t)); f = lambda t: (math.cos(t), .2, math.sin(t))
            m.face('sway', [P(p, a, .1), P(p, b, .1), P(q, b, .035), P(q, a, .035)], bark, f((a+b)/2), [(0, 0, .3), (0, 0, .3), (0, 0, .7), (0, 0, .7)], [f(a), f(b), f(b), f(a)])
    lo, hi = hexc('#4c5a3c'), hexc('#8d9c78')
    for hx, hy, hz, hr in heads if L else [(0, 2.8, 0, 1.45)]:
        o = add(c, (hx, hy, hz)); k = hr*(.62 if L else .9)
        prof = [(0, -k*.75), (k*.8, -k*.4), (k, .05), (k*.7, k*.55), (0, k*.8)]
        swaylathe(m, add(o, (0, 0, 0)), prof, {0: 4, 1: 5, 2: 8}[L], lambda i: lerp(lo, hi, i/5), H, .16, wt=.65)
        N = {0: 2, 1: 13, 2: 48}[L]
        for i in range(N):
            y = 1-2*(i+.5)/N; rr = math.sqrt(1-y*y); a = i*2.39996+hx; d = (rr*math.cos(a), y, rr*math.sin(a)); w = hr*(.95 if L == 1 else .62)*r.uniform(.85, 1.15)
            card(m, add(o, (d[0]*hr*.72, d[1]*hr*.6, d[2]*hr*.72)), add(d, (r.uniform(-.4, .4), .3, r.uniform(-.4, .4))), w, w, tuple(v*r.uniform(.95, 1.3) for v in lerp(lo, hi, (y+1)/2)), .7, (1, 0) if i % 2 else (0, 1), r.uniform(0, 6))

@plain
def vine(m, x0, x1, z0, z1, y, posts):
    """A vine over a pergola: leaves lying on the laths and trailing at the edges, its stems up the posts."""
    L = m.L; r = m.rng; W, D = x1-x0, z1-z0
    if L == 0:
        for c in ((x0+x1)/2,): card(m, (c, y+.05, (z0+z1)/2), (0, 1, .01), W, D, '#54803c', .1, (0, 0)); card(m, (c, y+.0, (z0+z1)/2), (.02, 1, 0), W, D, '#466e34', .1, (0, 1), 1.57)
        return
    n = 34 if L == 1 else 120; s = 1.15 if L == 1 else .72
    for i in range(n):
        x, z = x0+W*((i*.61803) % 1), z0+D*((i+.5)/n); g = r.uniform(.8, 1.25); c = tuple(v*g for v in hexc('#527a38')); w = s*r.uniform(.8, 1.2)
        card(m, (x, y+r.uniform(-.02, .16), z), (r.uniform(-.35, .35), 1, r.uniform(-.35, .35)), w, w, c, .12, (0, i % 2), r.uniform(0, 6))
    for i in range(12 if L == 1 else 36):
        t = r.random(); e = i % 3; p = (x0+W*t, y-.12, z0) if e == 0 else (x0, y-.12, z0+D*t) if e == 1 else (x1, y-.12, z0+D*t); o = ((0, .1, -1), (-1, .1, 0), (1, .1, 0))[e]
        w = r.uniform(.35, .6)*(1 if L == 1 else .8); card(m, add(p, (0, r.uniform(-.1, .1), 0)), add(o, (r.uniform(-.4, .4), 0, r.uniform(-.4, .4))), w, w*1.25, tuple(v*r.uniform(.75, 1.15) for v in hexc('#527a38')), .15, (0, 0), r.uniform(-.4, .4))
    for px, pz in posts:
        k = 9 if L > 1 else 5; tube(m, 'plain', [(px+.13*math.cos(i*1.5), y*i/k, pz+.13*math.sin(i*1.5)) for i in range(k+1)], .035, 5 if L > 1 else 3, '#6a5440', False, .018)


# ---------------------------------------------------------------- snow, mud

def snowroof(m, al, span, y, rise, o, mat):
    """Settled snow on a gabled roof, its ridge along z: thick, uneven, rounded over its edges and hanging a little past them."""
    hs, ha = span/2+o, al/2+o; r = m.rng; line = lambda x: y+rise-(rise+.05)*abs(x)/hs-.26
    k, n = {0: (1, 2), 1: (5, 4), 2: (14, 8)}[0 if m.lite else m.L]; soft = m.L and not m.lite; ph = [r.uniform(0, 6) for _ in range(4)]
    wob = lambda x, z: .035*math.sin(x*1.3+ph[0]+z*.7)+.03*math.sin(z*1.9+ph[1])+.02*math.sin(x*2.9-z*2.3+ph[2])
    ins = .28 if soft else .1; X = [-hs+ins+(2*hs-2*ins)*j/n for j in range(n+1)]; Z = [-ha+ins+(2*ha-2*ins)*i/k for i in range(k+1)]
    top = lambda x, z: line(x)+.29+(wob(x, z)-(.07 if abs(x) < .1 else 0) if soft else 0)
    P = [[(x, top(x, z), z) for x in X] for z in Z]; sh = lambda p: .95+.04*math.sin(p[0]*1.7+p[2]*1.1)
    for i in range(k):
        for j in range(n): q = [P[i][j], P[i][j+1], P[i+1][j+1], P[i+1][j]]; m.face(mat, q, [sh(p) for p in q], (0, 1, 0))
    # Round the border: out and down in a lip that swells past the boards and turns back under them.
    B = [(P[0][j], (0, -1)) for j in range(n)]+[(P[i][n], (1, 0)) for i in range(k)]+[(P[k][j], (0, 1)) for j in range(n, 0, -1)]+[(P[i][0], (-1, 0)) for i in range(k, 0, -1)]
    corner = {0: (-1, -1), n: (1, -1), n+k: (1, 1), 2*n+k: (-1, 1)}
    prof = [(.14, -.03), (.12, -.27)] if not soft else [(.2, -.03), (.36, -.13), (.35, -.25), (.24, -.31)] if m.L == 1 else [(.14, -.01), (.27, -.05), (.36, -.12), (.385, -.2), (.35, -.28), (.24, -.32)]
    rings = [[p for p, _ in B]]
    for a, h in prof:
        ring = []
        for i, (p, d) in enumerate(B):
            d = corner.get(i, d); e = a*(1+(.22*math.sin(p[0]*3.1+p[2]*2.3+ph[3]) if soft and a > .3 else 0))*(.86 if i in corner and soft else 1); x, z = p[0]+d[0]*e, p[2]+d[1]*e
            ring.append((x, line(x)+(p[1]-line(p[0]))+h*(1+(.3*math.sin(p[0]*2.2-p[2]*1.7+ph[1]) if soft and h < -.2 else 0)), z))
        rings.append(ring)
    for v, (A, C) in enumerate(zip(rings, rings[1:])):
        t = v/(len(prof)-1 or 1); s0, s1 = 1-.05*v, 1-.05*(v+1)
        for i in range(len(B)):
            j = (i+1) % len(B); d = B[i][1]; m.face(mat, [A[i], A[j], C[j], C[i]], [s0, s0, s1, s1], (d[0]*(.5+math.sin(t*math.pi)), 1.2-2.2*t if soft else .2, d[1]*(.5+math.sin(t*math.pi))))

def mudshell(m, W, D, y, H, mat, rad=.24):
    """An adobe house's walls in one skin: a little uneven, spreading at the foot, their corners and parapet rounded over."""
    F = sides(0, 0, W, D); hw, hd = W/2, D/2; L, lite = m.L, m.lite; ph = [m.rng.uniform(0, 6) for _ in range(3)]
    seg = 1 if lite else 2 if L == 1 else 5; loop = []; holes = [() if F[i].flat else H[i] for i in range(4)]
    def side(i, h, back):
        us = sorted({-h+rad, h-rad}|{u for q in holes[i] for u in q[:2]}); step = 99 if lite else 3 if L == 1 else .8; full = []
        for a, b in zip(us, us[1:]):
            k = max(1, round((b-a)/step)) if not any(q[0] <= a and b <= q[1] for q in holes[i]) else 1; full += [a+(b-a)*z/k for z in range(k)]
        full.append(us[-1]); loop.extend((F[i].p(u, 0), F[i].n, i, u) for u in (reversed(full) if back else full))
    def corner(sx, sz, a0):
        for z in ([.5] if seg < 3 else [q/seg for q in range(1, seg)]):
            a = a0+math.pi/2*z; n = (math.cos(a), 0, math.sin(a)); loop.append(((sx*(hw-rad)+rad*n[0], 0, sz*(hd-rad)+rad*n[2]), n, -1, 0))
    side(0, hw, 0); corner(1, -1, -math.pi/2); side(3, hd, 0); corner(1, 1, 0); side(1, hw, 1); corner(-1, 1, math.pi/2); side(2, hd, 1); corner(-1, -1, math.pi)
    ys = sorted({0.0, y}|{v for hs in holes for q in hs for v in q[2:]}|({.55, 2.65} if L > 1 else set()))
    rows = [(v, .05*max(0, 1-v/.9), 1) for v in ys]
    n0 = len(rows); rows += [(y+.09, .1, 0), (y+.38, .1, 0)]+([(y+.47, .07, 2), (y+.53, -.02, 2), (y+.5, -.15, 2), (y+.4, -.22, 0)] if L > 1 else [(y+.52, .0, 2), (y+.46, -.2, 2)] if not lite else [(y+.5, -.05, 2)])+[(y+.12, -.24, 0)]
    def at(pt, row):
        p, n, i, u = pt; v, off, kind = row
        if kind == 1:
            if i >= 0 and any((abs(u-q[0]) < 1e-4 or abs(u-q[1]) < 1e-4) and q[2]-1e-4 <= v <= q[3]+1e-4 for q in holes[i]): return (p[0], v, p[2])
            if i >= 0 and F[i].flat: off = 0
            else: off += .028*math.sin(p[0]*1.1+p[2]*1.7+v*1.3+ph[0])+.016*math.sin(p[0]*2.7-p[2]*2.1+v*2.9+ph[1])
        if kind == 2: v += .045*math.sin(p[0]*.9+p[2]*1.2+ph[2])+.02*math.sin(p[0]*2.6-p[2]*2.2)
        return (p[0]+n[0]*off, v, p[2]+n[2]*off)
    g = grime(y, 0, .9); N = len(loop)
    for j, (a, b) in enumerate(zip(rows, rows[1:])):
        for i in range(N):
            p, q = loop[i], loop[(i+1) % N]
            if p[2] == q[2] >= 0:
                c, v = (p[3]+q[3])/2, (a[0]+b[0])/2
                if any(h[0] < c < h[1] and h[2] < v < h[3] for h in holes[p[2]]): continue
            Q = [at(p, a), at(q, a), at(q, b), at(p, b)]; n = add(p[1], q[1])
            K = [(g(t[3]+t[0][0], w[0]) if w[0] <= y else (.86 if w[0] < y+.2 and j < n0 else .97)*(1 if w[1] > -.21 else .8))+.03*math.sin(t[0][0]*2.1+t[0][2]*1.6+w[0]*2) for t, w in ((p, a), (q, a), (q, b), (p, b))]
            m.face(mat, Q, K, add(mul(n, b[0]-a[0]), (0, 2*(a[1]-b[1]), 0)))
    e = .24; m.face('paint-flat', [(-hw+e, y+.12, -hd+e), (hw-e, y+.12, -hd+e), (hw-e, y+.12, hd-e), (-hw+e, y+.12, hd-e)], .93, (0, 1, 0))
