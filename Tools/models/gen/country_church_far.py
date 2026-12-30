#!/usr/bin/env python3
"""The country church's far version: its scan cut down to a few triangles would be all holes, so its walls, roof, bell-cote and cross are built
plainly here, to the scan's own measurements and in its colours, taken from the full version corner by corner. What landmarks_velora_adapted.py adds (footing, steps) is kept.

    python3 Tools/models/gen/country_church_far.py        run after landmarks_velora_adapted.py; it can be run again"""
import math, os
P = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../Content/Base/models/buildings/country-church.far.obj')
ADDED = '# Added by landmarks_velora_adapted.py'
old = open(P).read().rstrip('\n').split('\n'); cut = old.index(next(l for l in old if l.startswith(ADDED))); kept = []; mat = ''; U = {'v': [], 'vn': []}; SKEW = True
def big(w):
    """One of the footing's four walls, from its foot to the floor: drawn in squares below."""
    q = [[float(k) for k in U['v'][int(x.split('/')[0])-1].split()] for x in w[1:]]; d = [max(p[i] for p in q)-min(p[i] for p in q) for i in range(3)]
    return max(d[0], d[2]) > 7 and d[1] > 4
for i, l in enumerate(old):
    w = l.split()
    if w[:1] == ['usemtl']: mat = w[1]
    elif w and w[0] in U: U[w[0]].append(' '.join(w[1:]))
    elif w[:1] == ['f'] and i > cut and not big(w): kept.append((mat, [((x.split('/')+['', ''])[0], (x.split('/')+['', ''])[2]) for x in w[1:]]))
F = {'stone': [], 'slate': [], 'plain': []}
# The full version's faces: middle, colour, normal, area. A corner takes the colour of those near it that look its way.
FULL, V_ = [], []
for l in open(P.replace('.far.obj', '.obj')):
    w = l.split()
    if w[:1] == ['v']: V_.append([float(x) for x in w[1:]])
    elif w[:1] == ['usemtl']: mat = w[1]
    elif w[:1] == ['f'] and mat != 'plain':
        q = [V_[int(x.split('/')[0])-1] for x in w[1:]]; n = [0, 0, 0]
        for a, b in zip(q, q[1:]+q[:1]): n[0] += (a[1]-b[1])*(a[2]+b[2]); n[1] += (a[2]-b[2])*(a[0]+b[0]); n[2] += (a[0]-b[0])*(a[1]+b[1])
        s = math.sqrt(sum(x*x for x in n)); s > 1e-6 and FULL.append(([sum(p[i] for p in q)/len(q) for i in range(3)], [sum(p[i] for p in q)/len(q) for i in range(3, 6)], [x/s for x in n], s))
def bake(p, look, r=.65):
    t = [0, 0, 0, 1e-9]; L = math.sqrt(sum(x*x for x in look))
    for c, k, n, s in FULL:
        d = sum((a-b)**2 for a, b in zip(c, p))
        if d < 9*r*r and sum(a*b for a, b in zip(n, look))/L > .5:
            g = s*math.exp(-d/r/r)
            for i in range(3): t[i] += k[i]*g
            t[3] += g
    return tuple(x/t[3] for x in t[:3])
def grid(m, at, us, vs, look):
    """A wall in squares: `at(u, v)` a point, v a share of the way up."""
    for a, b in zip(us, us[1:]):
        for c, d in zip(vs, vs[1:]): q = [at(a, c), at(b, c), at(b, d), at(a, d)]; f(m, q, look, *[bake(p, look) for p in q])
span = lambda a, b, n: [a+(b-a)*i/n for i in range(n+1)]
def f(m, pts, look, *cols):
    """A face looking `look`; one colour, or one a corner."""
    if SKEW: pts = [(x+.028-.0282*z, y, z) for x, y, z in pts]        # the chapel isn't square: its walls run a little askew, as its footing does
    n = [0, 0, 0]
    for a, b in zip(pts, pts[1:]+pts[:1]): n[0] += (a[1]-b[1])*(a[2]+b[2]); n[1] += (a[2]-b[2])*(a[0]+b[0]); n[2] += (a[0]-b[0])*(a[1]+b[1])
    s = math.sqrt(sum(x*x for x in n)); n = [x/s for x in n]; cols = list(cols)*len(pts) if len(cols) == 1 else list(cols)
    if sum(a*b for a, b in zip(n, look)) < 0: pts, cols, n = pts[::-1], cols[::-1], [-x for x in n]
    F[m].append((pts, cols, n))
def box(m, x0, x1, y0, y1, z0, z1, c, skip=''):
    X, Y, Z = (x0, x1), (y0, y1), (z0, z1)
    for k, ax, i in (('w', 0, 0), ('e', 0, 1), ('b', 1, 0), ('t', 1, 1), ('n', 2, 0), ('s', 2, 1)):
        if k in skip: continue
        q = [((X[i], Y[a], Z[b]) if ax == 0 else (X[a], Y[i], Z[b]) if ax == 1 else (X[a], Y[b], Z[i])) for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))]; f(m, q, [(-1, 1)[i] if j == ax else 0 for j in range(3)], c)
LOW, E, W, S, N = (.40, .41, .38), (.48, .48, .46), (.54, .51, .46), (.43, .43, .41), (.47, .46, .42)
EAVE, RIDGE, HW, Z0, Z1 = 2.95, 6.3, 3.52, -9.2, 9.2; top = lambda x, o=0: RIDGE+o-(RIDGE-EAVE)*abs(x)/HW
for x, s in ((HW, 1), (-HW, -1)): grid('stone', lambda u, v: (x, .4+(EAVE-.4)*v, u), span(Z0, Z1, 8), [0, .42, .8, 1], (s, 0, 0))      # the side walls
for z, t, c, s in ((Z1, .42, S, 1), (Z0, .42, N, -1)):                       # the gables stand a little above the slates
    a, b = z-s*t, z+s*.16; X = HW+.12; R = [(-X, 0), (X, 0), (X, top(X, .22)), (0, RIDGE+.22), (-X, top(X, .22))]
    grid('stone', lambda u, v: (u, .4+(top(u, .22)-.4)*v, b), span(-X, 0, 3)+span(0, X, 3)[1:], [0, .3, .62, 1], (0, 0, s)); f('stone', [(x, y, a) for x, y in R[2:]], (0, 0, -s), c)
    for g in (-1, 1):
        f('stone', [(g*X, top(X, .22), a), (g*X, top(X, .22), b), (0, RIDGE+.22, b), (0, RIDGE+.22, a)], (g, 1, 0), c); f('stone', [(g*X, 0, a), (g*X, 0, b), (g*X, top(X, .22), b), (g*X, top(X, .22), a)], (g, 0, 0), LOW, LOW, c, c)
for g, c in ((1, (.42, .425, .435)), (-1, (.40, .405, .42))):                    # the slates, over the walls' heads, and the eaves' undersides
    x = 3.95; y = top(x); f('slate', [(g*x, y, Z0), (g*x, y, Z1), (0, RIDGE, Z1), (0, RIDGE, Z0)], (g, 1, 0), c); f('stone', [(g*x, y, Z0), (g*x, y, Z1), (g*HW, y-.1, Z1), (g*HW, y-.1, Z0)], (0, -1, 0), (.25, .24, .22))
for z, w, y, h in ((-2.8, 1.1, 0, 2.25), (3.75, .9, 0, 2.1), (1.02, .7, 1.1, 2.1)): f('plain', [(-HW-.03, y, z-w/2), (-HW-.03, y, z+w/2), (-HW-.03, h, z+w/2), (-HW-.03, h, z-w/2)], (-1, 0, 0), (.30, .16, .16))      # its red doors and window
f('plain', [(-.38, 1.75, Z1+.19), (.02, 1.75, Z1+.19), (.02, 2.5, Z1+.19), (-.38, 2.5, Z1+.19)], (0, 0, 1), (.27, .18, .18))
SKEW = False
WALLS = [((4.0, -9.42), (-3.42, -9.54), (0, 0, -1)), ((-3.42, -9.54), (-4.04, 9.44), (-1, 0, 0)), ((-4.04, 9.44), (3.57, 9.42), (0, 0, 1)), ((3.57, 9.42), (4.0, -9.42), (1, 0, 0))]      # the footing's
for (a, b), (c, d), look in WALLS: grid('stone', lambda u, v: (a+(c-a)*u, -4.5+4.5*v, b+(d-b)*u), span(0, 1, 3 if look[2] else 6), [0, .55, .85, 1], look)
def opening(m, w, y0, y1, i, at, o, c):
    """A flat shape on footing wall i, its middle at `at` along the wall's x or z, `o` metres out."""
    (a, b), (c_, d), look = WALLS[i]; k = 0 if look[2] else 1; p, q = (a, b), (c_, d); e = (lambda v: (v-p[k])/(q[k]-p[k]))
    P_ = lambda v, y: (a+(c_-a)*e(v)+look[0]*o, y, b+(d-b)*e(v)+look[2]*o); f(m, [P_(at-w/2, y0), P_(at+w/2, y0), P_(at+w/2, y1), P_(at-w/2, y1)], look, c)
for i, at in ((3, -5), (3, 5), (0, .3), (2, 0)): opening('stone', 1.1, -1.5, -.68, i, at, .03, (.55, .52, .46)); opening('plain', .8, -1.35, -.82, i, at, .06, (.12, .12, .13))
opening('stone', 1.34, -4.5, -.75, 3, 0, .03, (.53, .50, .44)); opening('plain', 1.0, -4.5, -.95, 3, 0, .06, (.19, .16, .13))
c = (.46, .46, .44); x0, x1, z0, z1 = -.92, .06, 8.42, 9.16                   # the bell-cote: two piers, a lintel, a pointed cap
box('stone', x0, x1, 5.5, 6.75, z0, z1, c, 'b')
for a, b in ((x0, x0+.27), (x1-.27, x1)): box('stone', a, b, 6.75, 7.5, z0, z1, c, 'tb')
box('stone', x0, x1, 7.5, 8.05, z0, z1, c, 't'); m = (x0+x1)/2; o = [(x0-.06, z0-.04), (x1+.06, z0-.04), (x1+.06, z1+.04), (x0-.06, z1+.04)]
for (a, b), (d, e) in zip(o, o[1:]+o[:1]): f('stone', [(a, 8.05, b), (d, 8.05, e), (m, 8.71, (z0+z1)/2)], ((a+d)/2-m, .4, (b+e)/2-(z0+z1)/2), c)
box('stone', .22, .42, 6.2, 7.09, -9.15, -8.95, N, 'b'); box('stone', .06, .58, 6.66, 6.84, -9.13, -8.97, N, '')      # the cross
vs, ns, fs = [], [], []
for m, L in F.items():
    fs.append('usemtl '+m)
    for pts, cols, n in L:
        ns.append('vn %.3f %.3f %.3f' % tuple(n)); t = []
        for p, c in zip(pts, cols): vs.append('v %.3f %.3f %.3f %.3f %.3f %.3f' % (*p, *c)); t.append(f'{len(vs)}//{len(ns)}')
        fs.append('f '+' '.join(t))
fs += [old[cut]]; last = ''; at = {}
for m, c in kept:
    if m != last: fs.append('usemtl '+m); last = m
    t = []
    for a, b in c:
        for k, x, L in (('v', a, vs), ('vn', b, ns)):
            if (k, U[k][int(x)-1]) not in at: L.append(k+' '+U[k][int(x)-1]); at[k, U[k][int(x)-1]] = len(L)
        t.append('%d//%d' % (at['v', U['v'][int(a)-1]], at['vn', U['vn'][int(b)-1]]))
    fs.append('f '+' '.join(t))
body = vs+ns+fs; n = sum(len(l.split())-3 for l in body if l.startswith('f '))
head = [old[0].rsplit(':', 1)[0]+f': {n} triangles.']+[l for l in old[1:cut] if l.startswith('#')]
open(P, 'w').write('\n'.join(head+body)+'\n'); print('country-church.far', n, 'triangles')
