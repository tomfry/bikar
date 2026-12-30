"""Velora's set pieces that are buildings: Capo Bianco's light, the hill chapel, the windmill, the observatory, the castle and
the cable car. The engine draws them at the ride's own level however far off they are, so the full model carries the view."""
from landmarks_velora_kit import *
from landmarks_velora_data import BEAM
from landmarks_velora_villages import cross, surround, lantern, flag, bell, clock
IRON, K = 0x2a2a2e, 0x24262b
GRASS, EARTH = 0x7b8350, 0x716a48

def tower_wall(m, mat, R, rf, bands, cols, ops, n, rev, nv=2, cx=0, cz=0, nor=True, ao_rows=()):
    """A round tower's wall in bands of colour, each opening cut in the band it stands in."""
    P, N = mdrum(R, rf, cx, cz); lo, hi = -pi*R, pi*R; us = [lo+(hi-lo)*k/n for k in range(n+1)]
    for i, c in enumerate(cols):
        y0, y1 = bands[i], bands[i+1]; L = [o for o in ops if y0-.01 <= o.v0 and o.v1 <= y1+.01]; k = nv if m.q else 1
        m.wall(mat, P, lo, hi, y0, y1, L, c, us=us, vs=[y0+(y1-y0)*j/k for j in range(k)]+[v for v in ao_rows if y0 < v < y1], rev=rev, nor=N if nor else None)
    return P, N
def railing(m, mat, r, y, h, n, col, rails=(.33, .66, 1), t=.03, cx=0, cz=0, skip=None):
    for i in range(n):
        a, b = tau*i/n, tau*(i+1)/n; p, q = (V(cx+math.cos(x)*r, y, cz+math.sin(x)*r) for x in (a, b)); m.rod(mat, p, p+V(0, h, 0), t, None, m.n(3, 5, 8), col, caps=(0, 0))
        for e in (rails if m.q else (1,)): m.rod(mat, p+V(0, h*e, 0), q+V(0, h*e, 0), t*(1.15 if e == 1 else .6), None, m.n(3, 5, 7), col, caps=(0, 0))
def cottage(m, x0, x1, z0, z1, y0, y1, h, wall, col, roof, rcol, fr, fcol, doors=(), wins=(), chim=None, over=.45, rev=None, sur=None, scol=None):
    """A small building with gables at its x ends: wins and doors are (side, at, width, from, to, lit)."""
    H = Hall(m, x0, x1, z0, z1, y0, y1, h); D = [(k, H.op(k, a, w, b, t, 0, .2)) for k, a, w, b, t in doors]; W = [(k, H.op(k, a, w, b, t, 0, .2), l) for k, a, w, b, t, l in wins]
    H.build(wall, col, rev=rev or col)
    for k, o in D: m.door(H.P[k], o, 'door', fcol); surround(m, sur or wall, H.P[k], o, scol or col, .14, .04, False)
    for k, o, l in W: m.window(H.P[k], o, 'plain', fr, 2, 2, lit=l, sill=sur or wall, scol=scol or col); surround(m, sur or wall, H.P[k], o, scol or col, .12, .04, False)
    m.gable(x0, x1, z0, z1, y1, h, over, over, .13, roof, rcol, 'plain', 0x5a4a3a, tile=.26 if m.q else 0, tr=.09)
    if chim: x, z, y = chim; m.box(wall, x-.4, x+.4, y1+.2, y, z-.4, z+.4, C(col, .96)); m.box(sur or wall, x-.5, x+.5, y, y+.18, z-.5, z+.5, scol or col, bv=.03) if m.q else None; [m.rod('pot', (x+d, y+.15, z), (x+d, y+.6, z), .13, .11, m.n(5, 8, 12), 0xb0633f) for d in ((-.2, .2) if m.q else ())]
    return H
def crag(m, mat, r0, r1, y0, y1, n, k, col, wob, seed=1, jag=1.0, dark=None, sq=0, wave=9, top=None, tcol=None):
    """Rock, from r0 at y0 up to a flat top of r1 at y1: ledges and buttresses."""
    A = [tau*i/n for i in range(n)]; rows = []
    for j in range(k+1):
        t = j/k; s_ = t**1.15; row = []
        for a in A:
            c = V(math.cos(a), 0, math.sin(a)); y = y0+(y1-y0)*t; f = min(1, (1-t)*3.2); st = .5+.5*math.sin(t*k*1.9+2*nz(c*2+V(0, seed, 0), 1)); d = nz(c*r1+V(seed*7, y*.8, 0), wave, 3)*jag*(.25+f)+st*jag*.35*f
            r = r0+(r1-r0)*s_+d*(0 if j == k else 1)+(0 if j else 0); row.append((r*c[0], y+(.35*jag*nz(c*r1+V(0, y, 9), wave*.4) if 0 < j < k else 0), r*c[2]))
        rows.append(row)
    W = [p for r in rows for p in r]; F = [(j*n+i, (j+1)*n+i, (j+1)*n+(i+1) % n, j*n+(i+1) % n) for j in range(k) for i in range(n)]
    m.mesh(mat, W, F, lambda p, e: mix(dark or C(col, .7), col, min(1, max(0, .45+.6*nz(p, 3)+.5*max(0, e[1])))), .35)
    T = rows[-1]; c = (0, y1, 0); rr = [.66, .33] if m.q else []; R = [T]+[[(p[0]*q, y1+.03, p[2]*q) for p in T] for q in rr]
    for a, b in zip(R, R[1:]): [m.f(top or mat, [a[i], b[i], b[(i+1) % n], a[(i+1) % n]], [C(tcol or col, .9+.25*nz(p, 4)) for p in (a[i], b[i], b[(i+1) % n], a[(i+1) % n])]) for i in range(n)]
    for i in range(n): m.f(top or mat, [R[-1][i], (0, y1+(.03 if m.q else 0), 0), R[-1][(i+1) % n]], tcol or col)

def capo(m):
    W, NV, S = 0xf1ede3, 0x27405f, 0x9d978c; n = m.n(12, 36, 60)
    crag(m, 'rock', 19, 17.0, -12, 0, m.n(12, 36, 64), m.n(3, 9, 16), 0x857f75, 0, 2, 1.0, 0x5c5750, tcol=0x8b8672, top='ground')
    # The base: great courses, a plinth and a coping, a flight of steps to the door.
    if m.q:
        pr = [(9.5, -.2)]
        for i in range(5): y = .04+.74*i; pr += [(9.45-.13*i, y), (9.45-.13*i, y+.68), (9.37-.13*i, y+.71)]
        pr += [(9.1, 3.74), (9.1, 3.95), (8.95, 4.0), (6.9, 4.05)]
    else: pr = [(9.5, -.2), (8.9, 4), (6.9, 4.05)]
    m.lathe('stonework', pr, n, S)
    rf = lambda y: 7.2-2.3*((y-4)/40)**.8 if y > 4 else 7.2
    B = [4, 11, 18, 25, 32, 38, 44]; cols = [W, NV, W, NV, W, W]; ops = []; ws = []
    for i, (a, y) in enumerate(((0, 8), (-1.85, 15), (-2.55, 22), (2.4, 29), (1.95, 34), (.2, 40.2), (pi*.97, 13), (-.55, 19.5), (.9, 27))):
        ws.append(rop(6, a, 1.0, y, y+1.9, 1, .45))
    dr = rop(6, 0, 1.6, 4.05, 6.9, 1, .5); ops = [dr]+ws
    P, N = tower_wall(m, 'render-wall', 6, rf, B, cols, ops if m.q else [], n, C(W, .9), 3)
    if m.q:
        for o in ws: m.window(P, o, 'plain', K, 2, 3, lit=False); m.ring('stonework', P, o, -.2, 0, -.09, 0, S, open_=True); m.ubox('stonework', P, o.u0-.28, o.u1+.28, o.v0-.2, o.v0, -.18, .1, S)
        m.poly('door', [P(u, v, .45) for u, v in m.outline(dr)], 0x2f4a68); m.ring('stonework', P, dr, -.35, 0, -.2, 0, S, open_=True)
        for v in (4.6, 5.5, 6.3): m.ubox('plain', P, dr.u0+.06, dr.u1-.2, v, v+.12, .4, .45, IRON)
        for i in range(8): m.box('stonework', -1.6, 1.6, max(-.1, 3.5-.5*i-.6), 3.5-.5*i, -9.35-.42*i, -8.3-.42*i, C(S, 1.03), bv=.03)
        for s_ in (-1, 1): m.beam('plain', (1.5*s_, 4.95, -8.6), (1.5*s_, 1.0, -12.4), .07, .07, K); [m.rod('plain', (1.5*s_, y, z), (1.5*s_, y+1.0, z), .035, None, 5, K) for y, z in ((4.0, -8.6), (2.0, -10.55), (.0, -12.4))]
    # The gallery on its brackets.
    m.lathe('render-wall', [(4.9, 43.2), (5.0, 43.5), (5.1, 43.7), (5.6, 44.0)], n, W, crease=20)
    for i in range(m.n(0, 20, 28)): a = tau*i/m.n(1, 20, 28); d = V(math.cos(a), 0, math.sin(a)); m.beam('plain', d*4.9+V(0, 43.0, 0), d*6.1+V(0, 44.05, 0), .16, .26, K, up=d); 
    m.lathe('plain', [(5.0, 44.0), (6.32, 44.02), (6.4, 44.1), (6.4, 44.34), (6.3, 44.42), (3.4, 44.46)], n, K); railing(m, 'plain', 6.12, 44.42, 1.78, m.n(12, 28, 40), K, t=.05)
    m.lathe('render-wall', [(3.55, 44.42), (3.55, 45.7), (3.7, 45.78), (3.7, 45.92), (3.1, 45.95)], n, W)
    # The lantern: a great lens of rings inside a latticed glazing.
    lens = [(0, 46.0), (1.0, 46.05)]+[(1.5+.45*math.sin(pi*i/14)+(.1 if i % 2 else 0), 46.3+3.3*i/14) for i in range(15)]+[(.9, 49.85), (0, 49.9)]
    m.lathe('glow-1.5', lens if m.q else [(0, 46), (3.1, 46.05), (3.1, 50.05), (0, 50.1)], m.n(10, 20, 36), 0xfff2b8, crease=5); k = m.n(10, 16, 16)
    for i in range(k):
        a, b, c = tau*i/k, tau*(i+1)/k, tau*(i-1)/k; q = lambda t, y: V(3.25*math.cos(t), y, 3.25*math.sin(t)); m.rod('plain', q(a, 45.9), q(a, 50.15), .06, None, m.n(3, 5, 8), K, caps=(0, 0))
        if m.q: [m.rod('plain', q(a, y), q(b, y), .04, None, 5, K, caps=(0, 0)) for y in (47.3, 48.75)]; m.rod('plain', q(a, 45.9), q(b, 47.3), .03, None, 4, K, caps=(0, 0)); m.rod('plain', q(a, 48.75), q(b, 50.1), .03, None, 4, K, caps=(0, 0))
    k = m.n(3, 8, 14); m.lathe('metalwork', [(3.0, 50.05), (3.95, 50.0), (4.05, 50.15), (4.0, 50.3)]+[(3.85*math.cos(pi/2*i/k)**.85 if i < k else .35, 50.32+2.7*math.sin(pi/2*i/k)) for i in range(k+1)]+[(.35, 53.1), (.55, 53.2), (.55, 53.5), (.3, 53.75), (.1, 53.85)], n, NV)
    if m.q:
        for i in range(16):
            a = tau*(i+.5)/16; d = V(math.cos(a), 0, math.sin(a)); pts = [d*(3.87*math.cos(pi/2*j/k)**.85)+V(0, 50.34+2.7*math.sin(pi/2*j/k), 0) for j in range(k)]; [m.beam('metalwork', p, q, .07, .08, C(NV, .85), up=d, skip='z-z+y-') for p, q in zip(pts, pts[1:])]
    m.rod('plain', (0, 53.6, 0), (0, 56.5, 0), .07, .02, m.n(4, 6, 10), K)
    if m.q: m.lathe('plain', [(0, 54.3), (.2, 54.5), (0, 54.7)], 10, K)
    with m.named('beam', (0, 48.0, 0)):
        for p, c, uv in BEAM: m.f('light', p, c, uv=uv)
    m.halo('halo-1.2', (0, 48, 0), .16, 0xfff2b8)
    # The keeper's house, a store, the walls against the wind and the flagpole.
    cottage(m, 9.5, 22.5, -2, 6, -2, 4.4, 2.67, 'render-wall', W, 'roof-tile', 0xb0563e, 0xe8e4da, NV, doors=[('N', 14, 1.1, 0, 2.2)], wins=[('N', 18.5, 1.2, 1.2, 2.6, True), ('N', 11.2, 1.0, 1.2, 2.6, False), ('N', 21, 1.0, 1.2, 2.6, False), ('S', 12, 1.1, 1.2, 2.6, False), ('S', 16, 1.1, 1.2, 2.6, False), ('S', 20, 1.1, 1.2, 2.6, False), ('E', 2, 1.0, 1.2, 2.6, False)], chim=(20, 2, 8.6), sur='stonework', scol=S)
    cottage(m, -16, -10, 1.5, 6.5, -2, 2.5, 1.5, 'render-wall', C(W, .97), 'roof-tile', 0xa8553f, 0xe8e4da, NV, doors=[('N', -14.4, 1.3, 0, 2.0)], wins=[('N', -11.8, .8, 1.0, 1.8, False), ('W', 4, .8, 1.0, 1.8, False)], over=.3, sur='stonework', scol=S)
    for x0, x1, z0, z1 in ((-18, 24.35, -10.35, -9.65), (23.65, 24.35, -9.65, 9)):
        if not m.q: m.box('stonework', x0, x1, -3, 1.1, z0, z1, S); continue
        for a, b in (((x0, -2.4), (2.4, x1)) if x0 < 0 else ((0, 1),)): c = (a, b, z0, z1) if x0 < 0 else (x0, x1, z0, z1); m.box('stonework', c[0], c[1], -3, .98, c[2], c[3], S); m.box('stonework', c[0]-.08, c[1]+.08, .98, 1.14, c[2]-.08, c[3]+.08, C(S, 1.05), bv=.03)
    for x in (-2.7, 2.7) if m.q else (): m.box('stonework', x-.5, x+.5, -3, 1.6, -10.5, -9.5, S, bv=.05); m.box('stonework', x-.6, x+.6, 1.6, 1.8, -10.6, -9.4, C(S, 1.05), bv=.04)
    m.rod('plain', (-9, -.1, -8), (-9, 13.1, -8), .11, .06, m.n(4, 8, 12), W); m.rod('plain', (-9, 13.1, -8), (-9, 13.25, -8), .12, .12, 8, 0xc9a23c)
    flag(m, -9, 10.2, -8, 4.6, 2.8, [(.5, NV), (.5, 0xf4f1ea)], (1, 0, 0))

def leafy(m, x, z, y0, h, r, seed, col=0x45653c):
    """A cypress: a dense flame of upswept sprays round a dark core."""
    R = random.Random(seed); prof = lambda t: r*(min(1, t*7+.3)*(1-t)**.62*1.12+.02); k = m.n(5, 9, 12); rows = m.n(3, 7, 10)
    m.rod('bark', (x, y0-.4, z), (x, y0+.7, z), .2, .17, m.n(4, 7, 10), 0x5b4a3a)
    with m.at(x, y0+.35, z): m.lathe('foliage', [(prof(j/rows)*(1 if m.q == 0 else .84), h*.97*j/rows) for j in range(rows)]+[(0, h*.97)], k, C(col, .95 if not m.q else .62), crease=80)
    for i in range(m.n(0, 190, 460)):
        t = ((i+.5)/m.n(1, 190, 460))**1.12*.97; a = i*2.399963+R.uniform(-.3, .3); rr = prof(t); d = V(math.cos(a), 0, math.sin(a)); s_ = V(-d[2], 0, d[0]); L = h*.11*(1.1-.5*t)*R.uniform(.75, 1.25); w = rr*.33*R.uniform(.8, 1.2)+.03
        b = V(x, y0+.35+h*t, z)+d*rr*.74; tip = b+d*rr*.34*R.uniform(.7, 1.2)+V(0, L, 0)*1.0; mid = b+(tip-b)*.42+d*rr*.12; c0, c1 = C(col, R.uniform(.6, .85)), C(mix(col, 0x6d7d44, R.random()*.5), R.uniform(1.05, 1.4)); e = unit(d+V(0, .35, 0))
        for g in (1, -1): p = [b-V(0, L*.1, 0), tip, mid+s_*w*g]; m.f('foliage', p if g < 0 else p[::-1], [c0, c1, mix(c0, c1, .4)] if g < 0 else [mix(c0, c1, .4), c1, c0], [unit(e+s_*g*.6), e, unit(e+s_*g*.5)])

def cappella(m):
    W, S, R = 0xf0ebdf, 0xa8a090, 0xb05a3e; k = 1.35
    m.mound('ground', 35, -12, .2, 41 if 0 else 35.6, GRASS, EARTH, m.n(14, 40, 64))
    x0, x1, z0, z1 = -8.6, 11.4, -5.06, 5.06; H = Hall(m, x0, x1, z0, z1, -1.35, 8.95, 3.45)
    ws = [(q, H.op(q, x, 1.2, 3.24, 6.2, 1, .5)) for q in 'NS' for x in (-4.05, 1.35, 6.75)]
    H.build('render-wall', W, rev=S, rmat='stonework')
    for i, (q, o) in enumerate(ws): surround(m, 'stonework', H.P[q], o, S, .2, .06); m.window(H.P[q], o, 'plain', 0x4a4038, 2, 4, lit=i == 1, sill='stonework', scol=S)
    if m.q:
        H.quoins('stonework', S, .6, .45); H.band('stonework', -1.35, .55, .1, C(S, .92), .03 if m.q > 1 else 0, 'y-')
        for s_ in (-1, 1): a, b = sorted((5.06*s_, 5.32*s_)); m.box('stonework', x0, x1, 8.5, 8.78, a, b, S)
        for x in (-1.35, 4.05, 10.9):
            for s_ in (-1, 1): a, b = sorted((5.0*s_, 5.75*s_)); m.box('render-wall', x-.38, x+.38, -1.35, 5.6, a, b, C(W, .97)); m.beam('stonework', (x, 5.5, 5.82*s_), (x, 6.45, 5.02*s_), .84, .16, S)
    m.gable(x0-.05, x1, z0, z1, 8.95, 3.45, .7, .5, .18, 'roof-tile', R, tile=.36 if m.q else 0, tr=.14)
    # The apse.
    n = m.n(6, 16, 28); P, N = mdrum(4.25, lambda v: 4.25, 11.3, 0); L = [rop(4.25, -pi/2+e, 1.1, 2.9, 5.0, 1, .4) for e in (-.8, 0, .8)]
    m.wall('render-wall', P, -pi*4.25, 0, -1.35, 6.75, L if m.q else [], W, us=[4.25*(-pi+pi*i/n) for i in range(n+1)], vs=[.55], rev=S, rmat='stonework', nor=N)
    with m.at(11.3, 0, 0):
        if m.q: m.lathe('stonework', [(4.36, -1.35), (4.36, .5), (4.24, .58)], n, C(S, .92), -pi/2, pi/2); m.lathe('stonework', [(4.24, 6.3), (4.46, 6.45), (4.5, 6.75)], n, S, -pi/2, pi/2)
        m.lathe('roof-tile', [(4.4, 6.62, C(R, .8)), (4.78, 6.72), (0, 9.95)], n, R, -pi/2, pi/2, crease=20)
        for i in range(m.n(0, 20, 40)): a = -pi/2+pi*(i+.5)/m.n(1, 20, 40); d = V(math.cos(a), 0, math.sin(a)); q = d*4.78+V(0, 6.74, 0); t = V(-d[2], 0, d[0]); m.eaves('roof-tile', q-t*.18, q+t*.18, d+V(0, -.68, 0), .13, .36, R)
    if m.q:
        for o in L: m.window(P, o, 'plain', 0x4a4038, 1, 3); m.ring('stonework', P, o, -.2, 0, -.06, 0, S, open_=True)
    # The bell tower.
    T = Hall(m, -14.58, -8.37, -3.1, 3.1, -1.35, 18.9); B = {}
    for q in 'NESW': c = -11.475 if q in 'NS' else 0; B[q] = T.op(q, c, 2.0, 13.4, 16.9, 1, .7)
    dr = T.op('N', -11.475, 2.0, -.1, 3.2, 1, .45); sl = [(q, T.op(q, -11.475 if q in 'NS' else 0, .5, y, y+1.5, 1, .4)) for q, y in (('N', 7.2), ('S', 7.2), ('W', 7.2), ('W', 3.0))]
    T.build('render-wall', W, rev=S, rmat='stonework', lines=(12.0,))
    for q in 'NESW':
        surround(m, 'stonework', T.P[q], B[q], S, .24, .08); PP = T.P[q]
        if m.q: o = B[q]; m.ubox('stonework', PP, o.u0-.2, o.u1+.2, 13.18, 13.4, -.15, .6, S); [m.ubox('stonework', PP, o.u0+(i+.5)*.25-.05, o.u0+(i+.5)*.25+.05, 13.4, 14.15, .1, .2, S) for i in range(8)]; m.ubox('stonework', PP, o.u0, o.u1, 14.15, 14.27, .05, .25, S)
    m.box('plain', -13.6, -9.35, 13.2, 13.3, -2.3, 2.3, 0x4a4038, skip='y-')
    if m.q: bell(m, -11.5, 14.35, 0, .85, 1.35); m.box('plain', -14.2, -8.8, 15.8, 16.05, -.12, .12, 0x4a3a2c); m.f('plain', [(-14, 18.2, -2.6), (-9, 18.2, -2.6), (-9, 18.2, 2.6), (-14, 18.2, 2.6)], 0x3a3028)
    else: [m.poly('plain', [T.P[q](u, v, .5) for u, v in m.outline(B[q])], 0x2a221c) for q in 'NESW']
    for q, o in sl: m.poly('plain', [T.P[q](u, v, .38) for u, v in m.outline(o)], 0x1c1a18); surround(m, 'stonework', T.P[q], o, S, .12, .04, False)
    surround(m, 'stonework', T.P['N'], dr, S, .32, .12); m.door(T.P['N'], dr, 'door', 0x5e4330, leaves=2)
    if m.q:
        T.quoins('stonework', S, .75, .48); T.band('stonework', -1.35, .55, .12, C(S, .92), .03 if m.q > 1 else 0, 'y-'); T.band('stonework', 12.3, 12.6, .16, S, .04); T.band('stonework', 5.6, 5.85, .1, S, .03)
        for i in range(2): m.box('stonework', -13.2-.3*i, -9.75+.3*i, -.5, .12-.18*i, -4.1-.45*i, -3.1, C(S, .95), bv=.03)
        lantern(m, -13.3, 3.1, -3.1)
    T.band('stonework', 18.5, 18.75, .2, S); T.band('stonework', 18.75, 19.0, .38, S, .05); s_ = 3.6*2**.5
    with m.at(-11.475, 0, 0):
        m.lathe('roof-tile', [(s_, 18.96, C(R, .8)), (s_, 19.05), (0, 25.1)], 4, R, turn=pi/4)
        for a in range(4 if m.q else 0): c, s1 = math.cos(pi/4+a*pi/2), math.sin(pi/4+a*pi/2); m.ridge('roof-tile', (s_*c, 19.08, s_*s1), (.05*c, 25.13, .05*s1), .16, C(R, .92)); q = [(s_*math.cos(pi/4+(a+i)*pi/2), 19.05, s_*math.sin(pi/4+(a+i)*pi/2)) for i in (0, 1)]; d = V(q[0][0]+q[1][0], 0, q[0][2]+q[1][2]); m.eaves('roof-tile', *q, unit(d)+V(0, -1.7, 0), .13, .36, R)
    cross(m, -11.475, 24.95, 0, 3.6, 2.2, IRON if 0 else 0x3a3a3e, t=.14, ball=.28, yaw=90)
    m.halo('halo', (-11.5, 15, 0), .05, 0xbca67a)
    # The churchyard: its wall with a coping, a gate, cypresses.
    for a, b, c, d in ((-18.9, -13.6, -11.2, -10.4), (-9.35, 20.66, -11.2, -10.4), (19.86, 20.66, -10.4, 10.4), (-18.9, 20.66, 10.4, 11.2), (-19.3, -18.5, -4, 11.2)): m.box('rubble-wall', a, b, -4, 1.2, c, d, C(S, .98)); m.box('rubble-wall', a-.06, b+.06, 1.2, 1.38, c-.06, d+.06, C(S, 1.08), bv=.04 if m.q else 0)
    for x in (-13.6, -9.35) if m.q else (): m.box('stonework', x-.45, x+.45, -1.35, 2.1, -11.3, -10.3, S, bv=.05); m.box('stonework', x-.55, x+.55, 2.1, 2.3, -11.4, -10.2, S, bv=.04); m.lathe
    if m.q:
        for i in range(18): x = -13.05+.19*i; m.rod('plain', (x, .25, -10.8), (x, 1.75+.35*math.sin(pi*i/17), -10.8), .02, None, 4, IRON); 
        for y in (.45, 1.55): m.box('plain', -13.15, -9.8, y, y+.05, -10.83, -10.77, IRON)
        for i in range(9): m.box('stonework', -12.6+m.r.uniform(-.2, .2), -10.35+m.r.uniform(-.2, .2), .1, .27, -10.1+.72*i+.03, -9.45+.72*i, C(S, m.r.uniform(.85, 1.05)), bv=.03) if -10.1+.72*i < -4.4 else None
    for i, (x, z, h) in enumerate(((-16.2, 6.75, 11.8), (-16.9, -8.1, 14), (17.5, 8.1, 16.2), (17.5, -8.1, 11.8), (5.4, 8.8, 14), (-4, 8.8, 16.2))): leafy(m, x, z, .25, h-1.4, 1.5, i+1)

def mulino(m):
    W, S, T, R = 0xebe3d0, 0x9b9488, 0x5a4430, 0xa85a40; n = m.n(12, 32, 56)
    m.mound('ground', 22, -10, .15, 22.6, GRASS, EARTH, m.n(14, 36, 60))
    rs = lambda y: 7.0-.05*y; rf = lambda y: 6.6-1.7*((y-4)/20)**.9 if y > 4 else 6.6
    dr = rop(7, 0, 1.8, 0, 3.0, 1, .5); P, N = tower_wall(m, 'rubble-wall', 7, rs, [-.5, 4.0], [S], [dr] if m.q else [], n, C(S, 1.1), 3)
    m.door(P, dr, 'boards', 0x6a4c34, leaves=1) if 0 else m.poly('boards', [P(u, v, .45 if m.q else -.02) for u, v in m.outline(dr)], 0x6d4e36)
    if m.q:
        m.ring('stonework', P, dr, -.32, 0, -.12, 0, C(S, 1.12), open_=True); [m.ubox('plain', P, dr.u0+.08, dr.u1-.2, v, v+.1, .4, .45, IRON) for v in (.5, 1.5, 2.4)]
        m.lathe('stonework', [(6.75, 3.92), (6.98, 3.98), (6.98, 4.18), (6.6, 4.3)], n, C(S, 1.1))
        for i in range(2): m.box('stonework', -1.5-.3*i, 1.5+.3*i, -.5, .05-.0-.15*i, -7.6-.4*i, -6.6, S, bv=.03)
    ops = [rop(5.8, a, 1.05, y, y+1.7, .35, .4) for a, y in ((-.5, 11.2), (-2.4, 14.5), (1.95, 18.5), (.55, 17.4), (2.6, 10.2), (-.35, 20.6), (0, 8.2))]; ops[-1] = rop(5.8, 0, 1.5, 8.05, 10.3, 1, .4)
    P, N = tower_wall(m, 'render-wall', 5.8, rf, [4, 14, 24], [W, W], ops if m.q else [], n, C(W, .9), 4)
    for i, o in enumerate(ops if m.q else []):
        if i == 6: m.poly('boards', [P(u, v, .38) for u, v in m.outline(o)], 0x6d4e36)
        else: m.window(P, o, 'plain', 0xe8e0cc, 2, 3, lit=i in (0, 3))
        m.ring('stonework', P, o, -.17, 0, -.06, 0, C(S, 1.1), open_=True); m.ubox('stonework', P, o.u0-.24, o.u1+.24, o.v0-.16, o.v0, -.14, .1, C(S, 1.1))
    if not m.q: [m.poly('windows', [P(u, v, -.03) for u, v in m.outline(o)], 0x6a7884) for o in ops[:3]]
    # The stage: planks on joists, struts from the stonework, a crossed rail.
    np_ = m.n(12, 56, 96)
    for i in range(np_):
        a, b = tau*i/np_, tau*(i+1)/np_; g = .004 if m.q else 0; q = lambda t, r, y: (r*math.cos(t), y, r*math.sin(t)); a += g; b -= g; c = C(0x7a6248, m.r.uniform(.8, 1.12)); r1 = 8.6
        m.f('boards', [q(a, 6.0, 7.95), q(b, 6.0, 7.95), q(b, r1, 7.95), q(a, r1, 7.95)], c); m.f('boards', [q(a, 6.0, 7.84), q(a, r1, 7.84), q(b, r1, 7.84), q(b, 6.0, 7.84)], C(c, .6)); m.f('boards', [q(a, r1, 7.84), q(a, r1, 7.95), q(b, r1, 7.95), q(b, r1, 7.84)], C(c, .8))
    ns = m.n(8, 16, 16)
    for i in range(ns):
        a = tau*(i+.5)/ns; d = V(math.cos(a), 0, math.sin(a)); m.beam('boards', d*6.55+V(0, 4.15, 0), d*8.2+V(0, 7.7, 0), .2, .24, T, bv=.02 if m.q > 1 else 0); m.beam('boards', d*6.2+V(0, 7.72, 0), d*8.55+V(0, 7.72, 0), .18, .22, T) if m.q else None
        b = tau*(i+1.5)/ns; e = V(math.cos(b), 0, math.sin(b)); m.beam('boards', d*8.45+V(0, 7.95, 0), d*8.45+V(0, 9.18, 0), .13, .13, T, bv=.02 if m.q > 1 else 0); m.beam('boards', d*8.45+V(0, 9.15, 0), e*8.45+V(0, 9.15, 0), .1, .12, T)
        if m.q: m.beam('boards', d*8.45+V(0, 8.05, 0), e*8.45+V(0, 9.1, 0), .05, .09, T); m.beam('boards', d*8.47+V(0, 9.1, 0), e*8.47+V(0, 8.05, 0), .05, .09, T)
    # The cap: an ogee of shingles on its curb, its ribs, a dormer behind the shaft.
    k = m.n(4, 9, 16); prof = [(5.05*(math.cos(pi/2*t)**.72 if t < 1 else 0)*(1-.06*math.sin(pi*t)), 24.35+6.2*(t**.92)) for t in [i/k for i in range(k+1)]]
    m.lathe('boards', [(4.9, 23.85), (5.25, 23.95), (5.3, 24.3), (5.05, 24.38)], n, T); m.lathe('shingles', prof, n, 0x6a5038, crease=60); m.lathe('boards', [(.3, 30.4), (.32, 30.65), (0, 30.95)], m.n(5, 10, 16), T)
    m.box('boards', -.85, .85, 25.1, 27.2, -5.4, -2.5, 0x6a5038, bv=.05); m.f('boards', [(-1.1, 27.15, -5.7), (1.1, 27.15, -5.7), (1.1, 27.5, -2.2), (-1.1, 27.5, -2.2)][::-1], C(T, .9)) if m.q else None
    m.rod('plain', (0, 26.2, -6.65), (0, 26.2, -4.0), .42, .5, m.n(6, 12, 18), 0x3a2e24)
    # The fantail on its stage.
    for x in (-.75, .75): m.beam('boards', (x, 25.4, 4.3), (x*.35, 30.0, 8.35), .2, .24, T); m.beam('boards', (x, 28.1, 3.4), (x*.35, 30.0, 8.2), .14, .16, T) if m.q else None
    m.rod('boards', (0, 30, 8.1), (0, 30, 8.75), .16, None, m.n(5, 10, 14), T)
    for i in range(6):
        with m.at(0, 30, 8.5, R=np.array([[math.cos(tau*i/6), -math.sin(tau*i/6), 0], [math.sin(tau*i/6), math.cos(tau*i/6), 0], [0, 0, 1]])):
            m.beam('boards', (0, .1, 0), (0, .8, 0), .08, .08, T) if m.q else None; a = .16; q = [(-.3, .55, -a), (.3, .55, a), (.42, 2.2, a), (-.42, 2.2, -a)]; m.slab('render-wall', q, .05, 0xf0e8d6) if m.q else [m.f('render-wall', q, 0xf0e8d6), m.f('render-wall', q[::-1], 0xf0e8d6)]
    # The sails: tapered stocks, hemlaths and bars, white cloth spread on the leading side, part reefed.
    with m.named('sails', (0, 26.2, -6.9998)):
        m.lathe_ = 0
        m.rod('plain', (0, 0, -.72), (0, 0, .78), .62, .7, m.n(6, 12, 18), 0x3a2e26); m.box('plain', -.72, .72, -.72, .72, -.42, .42, 0x4a3828, bv=.06)
        if m.q: m.lathe
        for i in range(4):
            c, s_ = math.cos(i*pi/2), math.sin(i*pi/2)
            with m.at(R=np.array([[c, -s_, 0], [s_, c, 0], [0, 0, 1.0]])):
                for (y0, w0), (y1, w1) in (((0, .42), (8, .34)), ((8, .34), (16.5, .2))): m.rod('plain', (0, y0, 0), (0, y1, 0), w0*.7, w1*.7, 4, 0x55402e, caps=(0, 1))
                tw = lambda y: .28-.16*(y/16.5); nb = m.n(4, 17, 22)
                m.beam('plain', (2.9, 3.2, -tw(3.2)), (2.9, 16.5, -tw(16.5)), .08, .1, 0x5e4934); m.beam('plain', (-.75, 3.2, .06), (-.75, 16.5, .03), .06, .12, 0x5e4934) if m.q else None
                for j in range(nb): y = 3.2+13.3*j/(nb-1); m.beam('plain', (-.75 if m.q else 0, y, .06), (2.9, y, -tw(y)), .05, .07, 0x5e4934)
                if m.q: [m.beam('plain', (x, 3.2, -tw(9)*x/2.9), (x, 16.5, -tw(12)*x/2.9), .045, .05, 0x5e4934) for x in (.95, 1.95)]
                y1 = 14.2 if i % 2 else 16.35; ny, nx = m.n(1, 10, 16), m.n(1, 4, 6)
                for a in range(ny):
                    for b in range(nx):
                        q = []
                        for u, v in ((b, a), (b+1, a), (b+1, a+1), (b, a+1)): x = .28+2.55*u/nx; y = 3.35+(y1-3.35)*v/ny; q.append((x, y, -tw(y)*x/2.9-.07-.1*math.sin(pi*u/nx)*(1+.3*math.sin(v*2.1))))
                        co = [C(0xeee6d4, .95+.07*math.sin(p[1]*2.4)) for p in q]; m.f('plain', q[::-1], co[::-1]); m.f('plain', [(p[0], p[1], p[2]+.02) for p in q], [C(k_, .85) for k_ in co])
                if y1 < 16: m.rod('plain', (.3, y1+.1, -tw(y1)*.1-.1), (2.8, y1+.1, -tw(y1)-.12), .13, .11, m.n(4, 7, 10), 0xe4dcc8)
    cottage(m, 9.5, 20.5, 1.5, 8.5, -2, 4.3, 2.15, 'render-wall', 0xdccfb5, 'roof-tile', R, 0xe8e0cc, 0x6d4e36, doors=[('N', 15, 2.2, -.1, 2.7), ('S', 12, 1.0, -.1, 2.1)], wins=[('N', 11.4, 1.0, 1.2, 2.3, True), ('N', 18.7, 1.0, 1.2, 2.3, False), ('S', 17, 1.0, 1.2, 2.3, False), ('E', 5, 1.0, 1.2, 2.3, False)], sur='stonework', scol=C(S, 1.1))
    if m.q:      # sacks by the door, a cart wheel, a millstone leaning on the wall
        for i, (x, z, a) in enumerate(((2.3, -7.2, 10), (3.0, -7.0, 40), (2.6, -7.75, 80))): m.rock('sack', (x, .42, z), (.33, .48, .28), m.n(0, 1, 2), 0xcdbb94, seed=i, cuts=3, jit=.05, smooth=1)
        with m.at(-3.2, .75, -6.75, yaw=25, pitch=78): m.lathe('stonework', [(.12, -.13), (.75, -.13), (.78, -.08), (.78, .08), (.75, .13), (.12, .13), (.12, -.13)], m.n(8, 20, 32), C(S, 1.05))

def countrymill(m):
    """A small tower mill in open country: a field-stone base, a rendered tower, a thatched cap turned by its tailpole, and
    its sails (`sails`), which the ride turns about their hub."""
    W, S, T, TH = 0xe6e0d0, 0x958d80, 0x57432f, 0x94805a; n = m.n(12, 32, 56); cz = -1.0
    with m.at(0, 0, cz):
        rs = lambda y: 4.98-.06*y; rf = lambda y: 5.2-.95*min(1, max(0, (y-2.25)/1.6))**.7-.9*max(0, y-3.8)/7.2 if y > 2.25 else 5.2
        # The stone base, down into the slope it stands on; its door to the east, with steps along the wall.
        a = -1.0; dr = rop(5, a, 1.25, .3, 2.15, .3, .4); P, N = tower_wall(m, 'stone', 5, rs, [-4.5, -.3, 2.25], [C(S, .9), S], [dr] if m.q else [], n, C(S, 1.12), 2)
        m.poly('timber', [P(u, v, .32 if m.q else -.02) for u, v in m.outline(dr)], 0x5d4630)
        if m.q:
            m.ring('stone', P, dr, -.24, 0, -.08, 0, C(S, 1.15), open_=True); [m.ubox('plain', P, dr.u0+.08, dr.u1-.25, v, v+.08, .27, .32, IRON) for v in (.75, 1.6)]; m.ubox('timber', P, dr.u0, dr.u1, .3, .42, .26, .34, 0x4c3826)
            c = (dr.u0+dr.u1)/2; m.ubox('stone', P, c-1.0, c+1.0, -4.5, .28, -1.0, .2, C(S, 1.05))
            for i in range(10): m.ubox('stone', P, c+1.0+.29*i, c+1.29+.29*i, -4.5, .08-.2*i, -.95-.055*i, .3, C(S, .98+.07*(i % 2)))
            m.lathe('stone', [(5.0, -.14), (5.08, -.1), (5.08, .02), (4.98, .08)], n, C(S, 1.08)) if 0 else None
            for q in (1.2, 2.4, 3.3): o = Op(5*q-.35, 5*q+.35, -1.35, -.8); P2 = P; m.poly('plain', [P(u, v, -.02) for u, v in m.outline(o)], 0x17181a); m.ring('stone', P, o, -.14, .02, -.09, 0, C(S, 1.1)); [m.ubox('plain', P, 5*q+x-.014, 5*q+x+.014, -1.35, -.8, -.06, -.02, 0x303236) for x in (-.2, 0, .2)]
        else: P0 = P; m.ubox('stone', P, 5*a-1.0, 5*a+1.0, -4.5, .28, -1.0, .2, S); m.ubox('stone', P, 5*a+1.0, 5*a+3.6, -4.5, -.7, -1.0, .2, S)
        m.lathe('stone', [(rs(2.2), 2.18), (5.24, 2.22), (5.24, 2.34), (5.18, 2.38)] if m.q else [(4.9, 2.2), (5.2, 2.3)], n, C(S, 1.1))
        # The tower: rendered, flared over its base, with small deep windows.
        R = 4.2; ops = [rop(R, a_, .7, y, y+1.05, .3, .32) for a_, y in ((-.75, 4.9), (-.35, 7.9), (1.7, 5.2), (2.9, 7.0), (-2.2, 5.6), (.45, 8.3))]
        P, N = tower_wall(m, 'render', R, rf, [2.34, 4.2, 10.75], [W, W], ops if m.q else [], n, C(W, .9), 3)
        for i, o in enumerate(ops if m.q else ops[:3]):
            if not m.q: m.poly('plain', [P(u, v, -.03) for u, v in m.outline(o)], 0x39424c); continue
            m.poly('plain', [P(u, v, .28) for u, v in m.outline(o)], 0x39424c); m.ring('timber', P, o, 0, .06, .2, .28, 0x6e563c); c = (o.u0+o.u1)/2
            m.ubox('timber', P, c-.02, c+.02, o.v0, o.v1-.05, .23, .28, 0x6e563c); m.ubox('timber', P, o.u0, o.u1, o.v0+.48, o.v0+.52, .23, .28, 0x6e563c); m.ubox('stone', P, o.u0-.1, o.u1+.1, o.v0-.1, o.v0, -.08, .1, C(S, 1.15))
        # The curb and the cap: thatch over a boat of rafters, longer to the front, its ridge bound and pegged.
        m.lathe('timber', [(3.35, 10.7), (3.62, 10.76), (3.62, 11.0), (3.4, 11.05)], n, T)
        k, nc = m.n(12, 56, 72), m.n(3, 9, 12)
        def cap(t, q, out=0, dy=0):
            """The cap's skin at a height (0 eaves, 1 ridge) and round it, `out` metres proud."""
            a_ = tau*q/k; x, z = math.cos(a_), math.sin(a_); lx, lz = 3.86, 4.35 if z < 0 else 4.1; e = max(0, 1-t**2.3)**.5; ridge = .75*t**3
            p = V(x*lx*e, 10.92+3.55*(t**.94)-.22*(1-t)*abs(x), z*(lz*e+ridge)); d = unit((x, .35+1.4*t, z*.9)); return p+d*out+V(0, dy, 0)
        th = lambda p, f, q: C(mix(TH, 0x6c6a48, min(.5, max(0, .15+.6*nz(p, 1.5)))), (.62+.5*(1-f)+.1*nz((q*1.9, f, p[1]*.3), 1)+.12*((q*7) % 3-1)*.5))
        ts = [(i/nc)**.92*.965 for i in range(nc+1)]
        for i in range(nc):      # each course lies over the one below, its butt ends proud and ragged
            t0, t1 = ts[i], ts[i+1]+.012; th0 = (.26 if i == 0 else .1) if m.q else .12
            rag = [(-.05-.07*abs(nz((q*2.3, i*5, 1), 1))-.05*((q*13+i*7) % 5)/4 if m.q else 0) for q in range(k)]
            lo = [cap(t0, q, th0, rag[q]) for q in range(k)]; md = [cap((t0+t1)/2, q, th0*.7) for q in range(k)]; hi = [cap(t1, q, .0) for q in range(k)]; un = [cap(t0, q, -.02, rag[q]*.4+.03) for q in range(k)]
            for q in range(k):
                q2 = (q+1) % k
                for A_, B_, f0, f1 in ((lo, md, 0, .5), (md, hi, .5, 1)): 
                    n0, n1 = unit((lo[q][0], 2.0+4*t0, lo[q][2]*.9)), unit((lo[q2][0], 2.0+4*t0, lo[q2][2]*.9)); m.f('straw', [A_[q2], A_[q], B_[q], B_[q2]], [th(A_[q2], f0, q2), th(A_[q], f0, q), th(B_[q], f1, q), th(B_[q2], f1, q2)], [n1, n0, n0, n1])
                if m.q: m.f('straw', [un[q2], un[q], lo[q], lo[q2]], [C(TH, .42), C(TH, .42), C(TH, .85), C(TH, .85)])
        if m.q: m.poly('timber', [cap(0, q, -.02, .03) for q in range(k)], 0x4a3a2a)
        # The ridge: a saddle of straw with a cut lower edge, held by hazel rods and crossed spars.
        zz = [-1.25+2.5*i/m.n(2, 12, 16) for i in range(m.n(2, 12, 16)+1)]; sec = lambda z, s_, i: [(0, 14.62-.05*abs(z)**2, z), (s_*.42, 14.5-.07*abs(z)**2, z), (s_*(1.02+(.14 if i % 2 else 0)), 14.1-.12*abs(z)**2-(.12 if i % 2 else 0), z)]
        for s_ in (-1, 1):
            for i, (a_, b_) in enumerate(zip(zz, zz[1:])):
                A_, B_ = sec(a_, s_, i), sec(b_, s_, i+1)
                for j_ in (0, 1): q = [A_[j_], A_[j_+1], B_[j_+1], B_[j_]]; m.f('straw', q if s_ < 0 else q[::-1], C(TH, 1.08-.12*j_+.08*nz((a_*4, j_, s_), 1)), [unit((s_*(.3+.5*j_), 1, 0))]*4)
                q = [A_[2], (A_[2][0]*.96, A_[2][1]-.1, A_[2][2]), (B_[2][0]*.96, B_[2][1]-.1, B_[2][2]), B_[2]]; m.f('straw', q if s_ < 0 else q[::-1], C(TH, .6))
            if m.q:
                for u_ in (.5, .82): m.beam('timber', (s_*u_, 14.62-.42*u_-.02, -1.1), (s_*u_, 14.62-.42*u_-.02, 1.1), .04, .04, 0x7c6242)
                for i in range(7): z_ = -1.05+.3*i; m.beam('timber', (s_*.5, 14.42, z_), (s_*.82, 14.29, z_+.28), .03, .03, 0x7c6242); m.beam('timber', (s_*.5, 14.42, z_+.28), (s_*.82, 14.29, z_), .03, .03, 0x7c6242)
        for g in (-1, 1): e = [(-1.02, 14.1-.19, g*1.25), (-.42, 14.39, g*1.25), (0, 14.54, g*1.25), (.42, 14.39, g*1.25), (1.02, 14.1-.19, g*1.25)]; m.f('straw', e if g < 0 else e[::-1], C(TH, .7)) if m.q else None
        # The weatherboarded breast the shaft comes through.
        m.box('timber', -1.15, 1.15, 11.0, 13.3, -4.52, -3.2, 0x5f4a34); 
        if m.q:
            for i in range(9): m.box('timber', -1.2, 1.2, 11.02+.255*i, 11.02+.255*i+.24, -4.56-.012*(i % 2), -4.5, C(0x66503a, .9+.2*m.r.random())); 
            m.beam('straw', (0, 13.42, -4.7), (0, 13.75, -3.0), 2.7, .2, C(TH, .85))
        m.rod('plain', (0, 12.7987, -4.95), (0, 12.75, -3.6), .24, .3, m.n(6, 12, 18), 0x3a2e24)
        # The tailpole, its braces to the cap and the winch at its foot: how the miller turns the sails to the wind.
        A, B = V(0, 11.35, 3.4), V(0, .95, 6.15); m.beam('timber', A, B, .26, .3, T, bv=.02 if m.q > 1 else 0)
        for s_ in (-1, 1): m.beam('timber', (s_*3.3, 11.2, 1.3), (s_*.16, 2.7, 5.75), .16, .2, C(T, 1.1)); m.beam('timber', (s_*3.7, 11.12, 1.3), (0, 11.12, 1.3), .2, .22, T)
        if m.q:
            m.beam('timber', (-1.8, 6.4, 4.75), (1.8, 6.4, 4.75), .12, .16, T); m.rod('timber', (-.62, 1.3, 6.1), (.62, 1.3, 6.1), .1, None, m.n(5, 10, 14), 0x6a5238)
            for i in range(4): c, s_ = math.cos(tau*i/4+.3), math.sin(tau*i/4+.3); m.beam('timber', (.62, 1.3, 6.1), (.62, 1.3+.55*s_, 6.1+.55*c), .05, .05, 0x7a6246)
    with m.named('sails', (-.0271, 12.7987, -6.3175)):
        m.rod('plain', (0, 0, -.3), (0, 0, .42), .3, .34, m.n(6, 12, 18), 0x3a2e26); m.box('timber', -.34, .34, -.34, .34, -.2, .2, T, bv=.03 if m.q else 0)
        for i in range(4):
            c, s_ = math.cos(i*pi/2), math.sin(i*pi/2)
            with m.at(R=np.array([[c, -s_, 0], [s_, c, 0], [0, 0, 1.0]])):
                m.beam('timber', (0, 0, 0), (0, 9.18, 0), .2, .24 if i % 2 else .22, 0x5a4530); tw = lambda y: .17-.09*(y/9.2); nb = m.n(4, 16, 22)
                m.beam('timber', (1.45, 1.9, -tw(1.9)), (1.45, 9.18, -tw(9.18)), .05, .06, 0x6a543a)
                if m.q: m.beam('timber', (-.4, 1.9, .03), (-.4, 9.18, .02), .04, .06, 0x6a543a); m.beam('timber', (.75, 1.9, -tw(4)*.5), (.75, 9.18, -tw(8)*.5), .03, .04, 0x6a543a)
                for j in range(nb): y = 1.9+7.25*j/(nb-1); m.beam('timber', (-.4 if m.q else 0, y, .03), (1.45, y, -tw(y)), .035, .045, 0x6a543a)
                y1 = 7.0 if i % 2 else 9.05; ny, nx = m.n(1, 10, 16), m.n(1, 4, 6); G = []
                for a in range(ny):
                    for b in range(nx):
                        q = []
                        for u, v in ((b, a), (b+1, a), (b+1, a+1), (b, a+1)): x = .14+1.27*u/nx; y = 2.0+(y1-2.0)*v/ny; q.append((x, y, -tw(y)*x/1.45-.05-.07*math.sin(pi*u/nx)*(1+.35*math.sin(v*2.1))))
                        co = [C(0xe4d9c2, .92+.08*math.sin(p[1]*3.1)-.06*nz(p, .7)) for p in q]; m.f('sailcloth', q[::-1], co[::-1]); m.f('sailcloth', [(p[0], p[1], p[2]+.015) for p in q], [C(k_, .85) for k_ in co])
                if y1 < 9: m.rod('sailcloth', (.15, y1+.07, -tw(y1)*.1-.07), (1.4, y1+.07, -tw(y1)-.08), .085, .07, m.n(4, 7, 10), 0xd9cdb4)

def osserv(m):
    R, S, DO, TE, W = 0x94473a, 0xa9a398, 0xdfe3e6, 0x3a7078, 0xcbc1b0; n = m.n(12, 40, 72)
    crag(m, 'rock', 41, 38, -54, 0, m.n(14, 44, 72), m.n(5, 16, 28), 0x7d7871, 0, 5, 3.4, 0x5c5852, wave=17, tcol=0x827d72)
    def dome(cx, cz, r, y, wn, dcol, rib, slit, h=1.0):
        P, N = mdrum(r, lambda v: r, cx, cz); a = [tau*(i+.5)/wn-pi for i in range(wn)]; w = 1.55 if r > 8 else 1.1; ys = 2.0 if r < 8 else 3.6; ht = 1.8 if r < 8 else 2.8
        L = [rop(r, q, w, ys, ys+ht, 1, .4) for q in a]; m.wall('render-wall', P, -pi*r, pi*r, -.6, y, L if m.q else [], R, us=[r*(-pi+tau*i/n) for i in range(n+1)], vs=[.9, y-1], rev=S, rmat='stonework', nor=N)
        for i, o in enumerate(L):
            if m.q: m.ring('stonework', P, o, -.24, 0, -.09, 0, S, open_=True); m.ubox('stonework', P, o.u0-.35, o.u1+.35, o.v0-.2, o.v0, -.2, .1, S); m.window(P, o, 'plain', 0xe6e0d2, 2, 3, lit=i % 4 == 1)
            else: m.poly('windows', [P(u, v, -.02) for u, v in m.outline(o)], 0x5a6a78)
        with m.at(cx, 0, cz):
            m.lathe('stonework', [(r+.18, -.7), (r+.18, .6), (r+.05, .75)] if m.q else [(r+.1, -.7), (r+.1, .6)], n, C(S, .9))
            if m.q:
                np_ = wn*2
                for i in range(np_): t = tau*i/np_; d = V(-math.sin(t), 0, -math.cos(t)); m.beam('render-wall', d*(r+.06)+V(0, .7, 0), d*(r+.06)+V(0, y-.9, 0), .55, .26, C(R, 1.04), up=d); m.beam('stonework', d*(r+.1)+V(0, y-.95, 0), d*(r+.1)+V(0, y-.55, 0), .72, .4, S, up=d)
            m.lathe('stonework', [(r, y-.55), (r+.22, y-.45), (r+.25, y-.15), (r+.6, y), (r+.62, y+.35), (r+.5, y+.45), (r+.2, y+.5), (r-.3, y+.52)] if m.q else [(r, y-.4), (r+.6, y), (r+.6, y+.5), (r-.3, y+.52)], n, S)
            for i in range(m.n(0, wn*6, wn*10)): t = tau*i/m.n(1, wn*6, wn*10); d = V(math.cos(t), 0, math.sin(t)); m.beam('stonework', d*(r+.28)+V(0, y-.3, 0), d*(r+.28)+V(0, y+.02, 0), .22, .3, S, up=d, skip='z-z+')
            # The dome turns on a rail: a skirt, its shell in gores of plate, a slit with its shutter run back.
            rr = r+.02; k = m.n(5, 12, 22); f_ = lambda t: (rr*math.cos(pi/2*t), y+.95+rr*h*math.sin(pi/2*t)); m.lathe('metalwork', [(rr-.05, y+.5), (rr+.12, y+.55), (rr+.12, y+.9), (rr, y+.95)], n, 0x9aa2a8); sw = .13 if r > 8 else .14
            hw = r*.165; kn = n
            for j in range(k):
                for i in range(kn):
                    a0, a1 = tau*i/kn, tau*(i+1)/kn; t0, t1 = j/k, (j+1)/k; q = []
                    for t, aa in ((t0, a0), (t1, a0), (t1, a1), (t0, a1)): rx, yy = f_(t); q.append(V(rx*math.cos(aa), yy, rx*math.sin(aa)))
                    N_ = [unit(p-V(0, y+.95, 0)) for p in q]; m.f('plating', q[:2]+q[3:] if j == k-1 else q, C(dcol, .97+.05*((i*7+j*3) % 5)/5), (N_[:2]+N_[3:]) if j == k-1 else N_)
            for i in range(rib if m.q else 0):
                t = tau*(i+.5)/rib; d = V(math.cos(t), 0, math.sin(t)); p_ = [d*(f_(j/k*.97)[0]+.02)+V(0, f_(j/k*.97)[1]+.02, 0) for j in range(k+1)]; [m.beam('plating', p, q, .1, .1, C(dcol, .9), up=d+V(0, .3, 0), skip='z-z+y-') for p, q in zip(p_, p_[1:])]
            # the slit, facing north, from the skirt to just past the top
            ns = m.n(6, 14, 24); T_ = [(.03+1.12*i/ns) for i in range(ns+1)]; ring_ = lambda t, x, o: V(x, y+.95+(math.sqrt(max(0, (rr+o)**2-x*x)))*h*math.sin(pi/2*t), -math.sqrt(max(0, (rr+o)**2-x*x))*math.cos(pi/2*t))
            for t0, t1 in zip(T_, T_[1:]):
                op_ = t0 < .72; e_ = .17 if op_ else .28; xs = [hw*(1-2*q_/m.n(2, 4, 6)) for q_ in range(m.n(2, 4, 6)+1)]
                for xa, xb in zip(xs, xs[1:]): m.f('plain' if op_ else 'metalwork', [ring_(t0, xa, e_), ring_(t0, xb, e_), ring_(t1, xb, e_), ring_(t1, xa, e_)], 0x1b2126 if op_ else TE)
                for s_ in (-1, 1): m.beam('metalwork', ring_(t0, s_*(hw+.12), .16), ring_(t1, s_*(hw+.12), .16), .26, .4, TE, up=ring_(t0, 0, 0)-V(0, y+.95, 0), skip='z-z+' if 0 < t0 and t1 < T_[-1] else '')
            for t in (T_[-1], .72): m.beam('metalwork', ring_(t, -hw-.2, .2), ring_(t, hw+.2, .2), .3, .3, TE, up=ring_(t, 0, 0)-V(0, y+.95, 0))
            if m.q:     # a rib or two in the open slit and the telescope's end looking out of it
                m.beam('plain', ring_(.3, 0, -.9), ring_(.5, 0, -.9), 1.0, 1.0, 0xb8bec4) if 0 else None; e = unit((0, math.sin(.7), -math.cos(.7))); o = V(0, y+.95, 0); m.rod('plain', o+e*(rr-3.2 if r > 8 else rr-1.6), o+e*(rr+.02), hw*.62, None, m.n(8, 18, 28), 0xb8bec4); m.rod('plain', o+e*(rr+.03), o+e*(rr+.05), hw*.52, None, m.n(8, 18, 28), 0x20303c)
    dome(0, 0, 13.6, 9.0, 12, DO, 20, True, 13.75/13.62*.94); dome(-22, 7, 6.0, 6.0, 8, DO, 12, True, .93)
    # The door under a portico, facing north.
    P, N = drum(lambda v: 13.6); 
    if m.q:
        m.box('stonework', -2.4, 2.4, -.5, .15, -16.2, -13.0, S, bv=.05); [m.box('stonework', -2.7-.3*i, 2.7+.3*i, -.6, .0-.16*i, -16.6-.4*i, -13, C(S, .95), bv=.03) for i in (0, 1)]
        for x in (-1.9, 1.9): m.lathe; m.rod('stonework', (x, .15, -15.7), (x, 3.5, -15.7), .27, .22, m.n(6, 14, 24), S); m.box('stonework', x-.36, x+.36, .15, .35, -16.06, -15.34, S, bv=.03); m.box('stonework', x-.36, x+.36, 3.5, 3.72, -16.06, -15.34, S, bv=.03)
        m.box('stonework', -2.5, 2.5, 3.72, 4.2, -16.2, -13.0, S, bv=.04); m.extrude('stonework', [(-2.65, 4.2), (2.65, 4.2), (0, 5.25)], -16.3, -13.2, S)
        m.box('door', -1.15, 1.15, .15, 3.1, -13.75, -13.4, 0x5b4634, bv=.03); m.box('stonework', -1.45, -1.15, .15, 3.3, -13.9, -13.3, S); m.box('stonework', 1.15, 1.45, .15, 3.3, -13.9, -13.3, S); m.box('stonework', -1.45, 1.45, 3.1, 3.4, -13.9, -13.3, S); m.box('plain', -.025, .025, .2, 3.05, -13.78, -13.74, 0x2a211a)
    # The office wing.
    cottage(m, 13.0, 35, -2.5, 8.5, -3, 6.95, 3.9, 'render-wall', W, 'roof-slate', 0x565b63, 0xe6e0d2, 0x7a3a30, doors=[('N', 33, 1.5, 0, 2.5)], wins=[('N', x, 1.6, 2.3, 4.0, x in (20.5, 29.5)) for x in (16, 20.5, 25, 29.5)]+[('S', x, 1.6, 2.3, 4.0, x == 25) for x in (18, 22, 25, 29.5, 33)]+[('E', 1, 1.4, 2.3, 4.0, False), ('E', 5, 1.4, 2.3, 4.0, False)], chim=(30, 5, 11.2), over=.7, sur='stonework', scol=S)
    L = Hall(m, -17.2, -12.8, 3.3, 6.7, -2, 3.2); wo = [L.op(q, -15, 1.4, 1.1, 2.4, 0, .15) for q in 'NS']; L.build('stonework', S)
    for q, o in zip('NS', wo): m.window(L.P[q], o, 'plain', 0xe6e0d2, 2, 1)
    m.box('metalwork', -17.0, -13.0, 3.2, 3.42, 3.0, 7.0, 0x565b63, bv=.04)
    # The guyed mast, laced.
    from landmarks_velora_country import lattice
    lattice(m, 'metalwork', (-8, -.02, 18), (-8, 29.9, 18), .55, .55, m.n(6, 26, 34), .035 if m.q else .05, .018 if m.q else .03, 0x8d3530, tri=True, up=(0, 0, 1))
    for y in (10, 20):
        for a, b in (((-14, 0, 22), 0), ((-2, 0, 24), 0), ((-8, 0, 9.5+3), 0)) if m.q else (((-14, 0, 22), 0), ((-2, 0, 24), 0)): m.rod('plain', a, (-8, y, 18), .02 if m.q else .05, None, m.n(3, 4, 5), 0x3a3e44, caps=(0, 0))
    for y in (27, 24.5) if m.q else (27,): m.rod('plain', (-9.2, y+.1, 18), (-6.8, y+.1, 18), .035, None, 5, 0x3a3e44); [m.rod('plain', (-9.1+.3*i, y+.1, 17.6), (-9.1+.3*i, y+.1, 18.4), .012, None, 4, 0x9aa0a6) for i in range(9)] if m.q else None
    m.lathe_ = 0
    with m.at(-8, 30, 18): m.lathe('glow-1.4', [(.24, 0), (.3, .12), (.26, .42), (0, .58)], m.n(5, 12, 18), 0xff3030)
    m.halo('halo-1.4', (-8, 30.3, 18), .025, 0xff2030)

def rocca(m):
    S, D = 0xc9b48c, 0x1d1b18; F = -10       # the walls' feet, well under ground that falls away
    def st(p, *a):
        p = (p, a[0], 0) if a else p
        return C(S, 1+.16*nz(p, 5)-.18*max(0, nz((p[0]*2, p[1]*.25, p[2]*2), 3)))
    def slits(o): return [Op(u-.13, u+.13, v, v+1.7, 0, .7) for u, v in o]
    def merlons(P, u0, u1, v, d0, d1, w=1.3, gap=1.3, h=1.3, drop=()):
        n = max(1, round((u1-u0+gap)/(w+gap))); s_ = (u1-u0)/(n-.5+.5) if n else 0
        for i in range(n):
            c = u0+(u1-u0)*(i+.5)/n
            if i in drop: continue
            m.ubox('rubble-wall', P, c-w/2, c+w/2, v, v+h, d0, d1, C(S, m.r.uniform(.95, 1.06)))
            if m.q: m.ubox('rubble-wall', P, c-w/2-.05, c+w/2+.05, v+h, v+h+.14, d0-.05, d1+.05, C(S, 1.08))
    def curtain(k, c, a, b, h, sides=1, top=None, sl=True, crenel=True, ruin=0):
        """A curtain wall along an axis: k the side its outer face looks to, c its middle, from a to b along x or z."""
        yaw = dict(N=0, E=90, S=180, W=270)[k]; sg = {'N': -1, 'E': -1, 'S': 1, 'W': 1}[k]; o = {'N': (0, 0, c-1.2), 'S': (0, 0, c+1.2), 'E': (c+1.2, 0, 0), 'W': (c-1.2, 0, 0)}[k]; P = flat(*o, yaw); u0, u1 = sorted((sg*a, sg*b)); n = max(1, int((u1-u0)/5))
        L = slits([(u0+(u1-u0)*(i+.5)/n, 4.2) for i in range(n)]) if sl and m.q else []
        if ruin:      # a broken top, stepping course by course
            k_ = m.n(4, 11, 20); hs = [h+ruin*(1-abs(2*(i+.5)/k_-1)**.7*0)*nz((i*.9, c, k_), 1.7)-(abs(ruin)*1.4 if i in (0, k_-1) else 0) for i in range(k_)]; w = (u1-u0)/k_
            for i in range(k_): m.ubox('rubble-wall', P, u0+w*i, u0+w*(i+1), F, hs[i], .0, 2.4, C(S, m.r.uniform(.95, 1.04))); 
            return
        m.wall('rubble-wall', P, u0, u1, F, h, L, S, us=[u0+(u1-u0)*i/m.n(1, 6, 12) for i in range(m.n(1, 6, 12))], vs=[-3, .3, 5, h-1] if m.q else [], rev=C(S, .7), fn=st)
        Q = lambda u, v, d: P(-u, v, 2.4-d); m.wall('rubble-wall', Q, -u1, -u0, F, h, [], C(S, .97)); m.f('rubble-wall', [P(u0, h, 0), P(u1, h, 0), P(u1, h, 2.4), P(u0, h, 2.4)], C(S, .85))
        for u, f_ in ((u0, 0), (u1, 1)): q = [P(u, F, 0), P(u, h, 0), P(u, h, 2.4), P(u, F, 2.4)]; m.f('rubble-wall', q[::-1] if f_ else q, S)
        for o_ in L: m.poly('plain', [P(u, v, .68) for u, v in m.outline(o_)], D)
        if m.q: m.ubox('rubble-wall', P, u0, u1, h-.35, h-.1, -.12, 0, C(S, 1.06)); m.ubox('rubble-wall', P, u0, u1, F, .5, -.25, 0, C(S, .9)); m.ubox('rubble-wall', P, u0, u1, h, h+.42, 0, .8, S)
        merlons(P, u0+.3, u1-.3, h+(.42 if m.q else 0), 0, .8, h=.95 if m.q else 1.3)
    curtain('N', -21, -27, -6, 9.5); curtain('N', -21, 6, 27, 9.5); curtain('E', 27, -21, 12, 9.5); curtain('E', 27, 12, 21, 4.0, ruin=1.6); curtain('S', 21, 8, 27, 6.6, ruin=1.5); curtain('S', 21, -27, -2, 9.5); curtain('W', -27, 2, 21, 7.0, ruin=1.2); curtain('W', -27, -21, -4, 9.5)
    def tower(cx, cz, h, r=5.2, ruin=False, seed=1, wins=3, nm=9):
        n = m.n(10, 28, 48); rf = lambda y: r-.0*y+(.35*(1-max(0, min(1, (y+3)/4))))
        P, N = mdrum(r, rf, cx, cz); us = [r*(-pi+tau*i/n) for i in range(n+1)]; L = []; R = random.Random(seed)
        for i in range(wins*(2 if h > 12 else 1)): a = -pi+tau*(i+.3)/(wins*(2 if h > 12 else 1)); y = h*(.36 if i % 2 else .62); L.append(rop(r, a, .28, y, y+2.0, 0, .8))
        if not ruin:
            m.wall('rubble-wall', P, -pi*r, pi*r, F, h, L if m.q else [], S, us=us, vs=[-3, .4, h*.33, h*.6, h-1] if m.q else [], rev=C(S, .7), nor=N, fn=st)
            for o in L: m.poly('plain', [P(u, v, .78 if m.q else -.03) for u, v in m.outline(o)], D)
            with m.at(cx, 0, cz):
                if m.q:       # a machicolated crown: corbels, a parapet out over them
                    nc = m.n(0, 24, 32)
                    for i in range(nc): a = tau*i/nc; d = V(math.cos(a), 0, math.sin(a)); m.beam('rubble-wall', d*(r-.1)+V(0, h-1.15, 0), d*(r+.42)+V(0, h-.35, 0), .42, .5, C(S, 1.04), up=d)
                    m.lathe('rubble-wall', [(r-.05, h-.42), (r+.5, h-.4), (r+.5, h+.5), (r-.25, h+.52), (r-.25, h-.1), (0, h-.08)], n, S); m.lathe('rubble-wall', [(r+.02, h*.55), (r+.12, h*.55+.08), (r+.12, h*.55+.28), (r+.02, h*.55+.34)], n, C(S, 1.05))
                else: m.lathe('rubble-wall', [(r, h-.6), (r+.45, h-.4), (r+.45, h+.3), (0, h+.3)], n, S)
                for i in range(nm):
                    a0 = tau*(i+.2)/nm; a1 = tau*(i+.75)/nm; k = m.n(1, 3, 5); y0, y1 = h+.4, h+1.5
                    m.lathe('rubble-wall', [(r-.25, y0), (r+.5, y0), (r+.5, y1), (r-.25, y1), (r-.25, y0)], k, C(S, R.uniform(.95, 1.06)), a0, a1); 
                    for a, f_ in ((a0, 0), (a1, 1)): q = [((r-.25)*math.cos(a), y0, (r-.25)*math.sin(a)), ((r-.25)*math.cos(a), y1, (r-.25)*math.sin(a)), ((r+.5)*math.cos(a), y1, (r+.5)*math.sin(a)), ((r+.5)*math.cos(a), y0, (r+.5)*math.sin(a))]; m.f('rubble-wall', q[::-1] if f_ else q, C(S, .97))
        else:       # broken: each stave of its wall stands to its own height
            for i in range(n):
                a0, a1 = -pi+tau*i/n, -pi+tau*(i+1)/n; hh = h+3.4*max(-.35, nz((math.cos(a0)*1.7+seed, seed*3, math.sin(a0)*1.7), 1, 3)*1.6); hh = round(hh/.45)*.45; q = lambda a, v, d: P(a*r, v, d)
                m.f('rubble-wall', [q(a0, F, 0), q(a1, F, 0), q(a1, hh, 0), q(a0, hh, 0)], [st(q(a0, F, 0)), st(q(a1, F, 0)), C(S, .9), C(S, .9)], [N(a0*r, 0), N(a1*r, 0), N(a1*r, 0), N(a0*r, 0)]); m.f('rubble-wall', [q(a1, .1, 1.1), q(a0, .1, 1.1), q(a0, hh, 1.1), q(a1, hh, 1.1)], C(S, .8)); m.f('rubble-wall', [q(a0, hh, 0), q(a1, hh, 0), q(a1, hh, 1.1), q(a0, hh, 1.1)], C(S, .82))
                for a, g in ((a0, 1), (a1, 0)): e = [q(a, h-2.6, 0), q(a, h-2.6, 1.1), q(a, hh, 1.1), q(a, hh, 0)]; m.f('rubble-wall', e[::-1] if g else e, C(S, .85))
            with m.at(cx, 0, cz): m.lathe('rubble-wall', [(r-1, .1), (r*.5, .9), (0, 1.3)], m.n(6, 14, 22), 0x9b8969)
    tower(-27, -21, 16, seed=1); tower(27.2, -21, 18.5, seed=2); tower(27.2, 21, 8, ruin=True, seed=3); tower(-26.9, 21, 12, ruin=True, seed=6); tower(-6.4, -22.5, 14.5, 3.75, seed=5, nm=7); tower(6.4, -22.5, 14.5, 3.75, seed=6, nm=7)
    # The gatehouse: a pointed gate with its portcullis, a chamber over it; a threshold and a cobbled apron.
    P = flat(0, 0, -23.7); o = Op(-2.3, 2.3, .0, 5.6, 'p', 1.3) if m.q else Op(-2.3, 2.3, 0, 5.6, .6, 1.3); w = Op(-.45, .45, 8.2, 10.0, 1, .5)
    m.wall('rubble-wall', P, -3.6, 3.6, F, 12, [o, w], S, rev=C(S, .75), vs=[7]); m.box('rubble-wall', -3.6, 3.6, 6.0, 12, -22.2, -20.3, S); m.f('rubble-wall', [(-3.6, 12, -23.7), (-3.6, 12, -20.3), (3.6, 12, -20.3), (3.6, 12, -23.7)], S); m.poly('plain', [P(u, v, .5) for u, v in m.outline(w)], D); m.poly('plain', [P(u, v, 1.3) for u, v in m.outline(o)], D); merlons(P, -3.4, 3.4, 12, -.1, .7)
    if m.q:
        m.ring('stonework', P, o, -.45, 0, -.12, 0, C(S, 1.1), open_=True); m.ring('stonework', P, w, -.18, 0, -.06, 0, C(S, 1.1)); m.ubox('rubble-wall', P, -3.6, 3.6, 11.4, 11.7, -.2, 0, C(S, 1.05))
        for i in range(11): u = -2.1+.42*i; m.ubox('door', P, u-.06, u+.06, 2.2, 5.6-1.15*abs(u)**1.25*.55, 1.0, 1.12, 0x3d3126)
        for v in (2.45, 3.1, 3.75, 4.4): m.ubox('door', P, -2.25+max(0, v-3.2)*.45, 2.25-max(0, v-3.2)*.45, v-.05, v+.05, 1.02, 1.1, 0x3d3126)
        m.ubox('stonework', P, -1.0, 1.0, 6.5, 7.7, -.12, 0, C(S, 1.12)); m.ubox('plain', P, -.7, .7, 6.65, 7.55, -.18, -.12, 0x8e2f2a); m.ubox('plain', P, -.12, .12, 6.7, 7.5, -.21, -.18, 0xd2a83c)
    m.box('stonework', -2.6, 2.6, F if not m.q else -.4, .2, -24.05, -22.3, C(S, .98), bv=.03 if m.q else 0)
    zs = [-24.05, -26.65]; nx, nz_ = m.n(1, 10, 16), m.n(1, 6, 9); hw = lambda t: 2.62+.5*max(0, t-.8)/.2; top = lambda x, t: .16-.05*t-.02*(x/2.6)**2+(.012*nz((x*3, t*8, 0), 1) if m.q and 0 < t < 1 else 0)
    ap = [[(hw(j/nz_)*(2*i/nx-1), top(hw(j/nz_)*(2*i/nx-1), j/nz_), zs[0]+(zs[1]-zs[0])*j/nz_) for i in range(nx+1)] for j in range(nz_+1)]
    for j in range(nz_):
        for i in range(nx): q = [ap[j][i], ap[j][i+1], ap[j+1][i+1], ap[j+1][i]]; m.f('cobbles', q, [C(0x8f8674, 1+.1*nz((x, z, 2), 1)-.12*(abs(x) > 2.2)) for x, y, z in q])
    edge = ap[-1][::-1]+[l[0] for l in ap[::-1][1:]]; edge = [l[-1] for l in ap[:-1]]+edge      # its stone sides, down as far as the walls go
    for a, b in zip(edge, edge[1:]): m.f('rubble-wall', [(b[0], F, b[2]), (a[0], F, a[2]), a, b], C(S, .9))
    # The courtyard: packed earth to the walls' middles, and the footings of what's fallen where the walls are down.
    nx, nz_ = m.n(1, 22, 30), m.n(1, 17, 24)
    if m.q:
        pt = lambda i, j: (-26.2+52.4*i/nx, .15+.02*nz((i*.6, j*.6, 1), 1), -21+41.2*j/nz_)
        for j in range(nz_):
            for i in range(nx): q = [pt(i, j), pt(i, j+1), pt(i+1, j+1), pt(i+1, j)]; m.f('earth', q, [C(0x9a8767, 1+.12*nz((p[0]*.15, p[2]*.15, 3), 1)+.1*math.exp(-(p[0]/2.4)**2)*(p[2] < 0)) for p in q])
    else: m.f('earth', [(-26.2, .15, -21), (-26.2, .15, 20.2), (26.2, .15, 20.2), (26.2, .15, -21)], C(0x9a8767))
    for x0, x1, z0, z1, al in ((-28.1, -25.9, -4, 2, 0), (-2, 8, 19.9, 22.1, 1)):
        k = m.n(1, 6, 9)
        for i in range(k):
            t0, t1 = i/k, (i+1)/k; b = (x0+(x1-x0)*t0, x0+(x1-x0)*t1, z0, z1) if al else (x0, x1, z0+(z1-z0)*t0, z0+(z1-z0)*t1)
            m.box('rubble-wall', b[0], b[1], F, .3 if not m.q else m.r.uniform(.24, .6), b[2], b[3], C(S, m.r.uniform(.9, 1.02)))
    # The keep.
    H = Hall(m, -16, -2, 1.5, 14.5, -3, 28.5); W = [H.op(k, a, 1.0, v, v+2.5, 1, .6) for k, c in (('N', (-12.5, -5.5)), ('E', (5, 11)), ('S', (-12.5, -5.5)), ('W', (5, 11))) for a in c for v in (7, 14, 21)]; WK = [k for k, c in (('N', 2), ('E', 2), ('S', 2), ('W', 2)) for _ in range(6)]; dk = H.op('N', -9, 1.6, .1, 3.0, 1, .7)
    H.build('rubble-wall', S, rev=C(S, .7), lines=(10, 18), foot=.5); H.quoins('stonework', C(S, 1.08), .9, .55, .06)
    for i, (k, o) in enumerate(zip(WK, W)):
        surround(m, 'stonework', H.P[k], o, C(S, 1.1), .2, .06, False); m.poly('plain', [H.P[k](u, v, .58) for u, v in m.outline(o)], D)
        if m.q: m.ubox('stonework', H.P[k], (o.u0+o.u1)/2-.06, (o.u0+o.u1)/2+.06, o.v0, o.v1-.1, .2, .34, C(S, 1.05)); m.ubox('stonework', H.P[k], o.u0-.2, o.u1+.2, o.v0-.18, o.v0, -.12, .2, C(S, 1.1))
    surround(m, 'stonework', H.P['N'], dk, C(S, 1.1), .3, .1); m.door(H.P['N'], dk, 'door', 0x5a4330)
    if m.q:
        H.band('rubble-wall', -3, .6, .4, C(S, .92), 0, 'y-'); H.band('rubble-wall', 19.4, 19.7, .12, C(S, 1.06), .03)
        for k in 'NESW':
            u0, u1 = H.span(k); nc = m.n(0, 13, 17); [m.ubox('rubble-wall', H.P[k], u-.24, u+.24, 27.4, 28.1, -.5, 0, C(S, 1.04)) for u in (u0+(u1-u0)*(i+.5)/nc for i in range(nc))]
    m.box('rubble-wall', -16.5, -1.5, 28.05, 28.6, 1.0, 15.0, S); [merlons(H.P[k], H.span(k)[0]-.4, H.span(k)[1]+.4, 28.6, -.5, .3, 1.5, 1.2, 1.5) for k in 'NESW']
    # Its stair turret.
    m.box('rubble-wall', -15.9, -11.1, 28.6, 31.6, 1.6, 6.4, C(S, .98)) if not m.q else m.box('rubble-wall', -15.6, -11.4, 28.6, 31.4, 1.9, 6.1, C(S, .98)); m.box('rubble-wall', -15.9, -11.1, 31.4, 31.8, 1.6, 6.4, S)
    for k in range(4 if m.q else 0):
        with m.at(-13.5, 0, 4, yaw=90*k): merlons(flat(0, 0, -2.4), -2.3, 2.3, 31.8, 0, .5, 1.0, .9, .9)
    # What's left of the hall: a gable end with a traceried window, and stones where the rest fell.
    k = m.n(4, 14, 26); hs = lambda x: (6.6+6.6*math.exp(-((x-9.2)/2.6)**2)+1.4*nz((x, 3, 0), 1.6)) if x < 12.5 else 7.5-1.0*(x-12.5)+.8*nz((x, 3, 0), 1.2); P = flat(0, 0, 3.2); Q = flat(0, 0, 4.8, 180); w = 11.8/k; oo = Op(-13.4, -11.0, 2.2, 6.2, 1, 0)
    for i in range(k):
        x = 6.1+w*(i+.5); h = round(hs(x)/.4)*.4; c = C(S, m.r.uniform(.94, 1.05)); inn = 11.0 < x < 13.4 and m.q
        for y0, y1 in (((-1, 2.2), (6.2, max(6.6, h))) if inn else ((-1, h),)): m.box('rubble-wall', x-w/2, x+w/2, y0, y1, 3.2, 4.8, c)
    if m.q:
        fr = Op(-13.4, -11.0, 2.2, 6.2, 'p', .8); m.ring('stonework', P, fr, -.3, .12, -.1, .5, C(S, 1.1)); [m.ubox('stonework', P, u-.07, u+.07, 2.2, 5.0, .5, .7, C(S, 1.08)) for u in (-12.2,)]
    for i in range(m.n(7, 34, 70)):
        x, z = (m.r.uniform(-1, 9), m.r.uniform(12, 19.5)) if i < m.n(5, 20, 42) else (m.r.uniform(17, 25), m.r.uniform(9, 19)); s_ = m.r.uniform(.3, 1.4)*(1 if i > 6 else 1.2); m.rock('rubble-wall', (x, .1+s_*.15, z), (s_, s_*.6, s_*.85), m.n(0, 0 if i > 6 else 1, 1), C(0xa3916f, m.r.uniform(.85, 1.1)), seed=i, cuts=7, jit=.1)
    m.rod('plain', (-13.5, 31.4, 4), (-13.5, 36.5, 4), .12, .07, m.n(4, 8, 12), 0x4a3b30); m.rod('plain', (-13.5, 36.5, 4), (-13.5, 36.7, 4), .13, .13, 8, 0xd2a83c); flag(m, -13.5, 32.9, 4, 6.5, 3.6, [(.5, 0xa83030), (.5, 0xd9a93a)], (1, 0, 0))

UP = [(2.7163, 7.5, -2.6573), (-200.9268, 139.7207, -210.826), (-404.5698, 396.1868, -418.9947)]; DOWN = [(-410.0024, 396.1868, -413.6801), (-206.3594, 139.7207, -205.5114), (-2.7163, 7.5, 2.6573)]
def funivia(m):
    t = V(-.6993, 0, -.7148); c = V(.7148, 0, -.6993); CON, B, RF, RN = 0xa39f96, 0x8a4a34, 0x474b52, 0xddd4c3
    def station(o, sg):
        """A valley or mountain station, in its own frame: x across the line, z along it with the ropes leaving to -z."""
        z = -t*sg; x = np.cross(V(0, 1, 0), z); s_ = 1
        with m.at(*o, R=np.stack([x, V(0, 1, 0), z], 1)):
            m.box('concrete', -7.5, 7.5, -9, .85, -8, 14, CON); m.box('concrete', -7.7, 7.7, .85, 1.02, -8.2, 14.2, C(CON, 1.08), bv=.04 if m.q else 0)
            if m.q:       # board-marked concrete: bays and weep streaks
                for z_ in (-4, 0, 4, 8, 12): [m.box('concrete', s*7.5-.12, s*7.5+.12, -9, .85, z_-.3, z_+.3, C(CON, .94)) for s in (-1, 1)]
            # Boarded sides on posts, a glazed gable at the back, the dock open to the ropes.
            H = Hall(m, -7.5, 7.5, -7.4, 14, 1.0, 9.6, 0); ws = [(k, H.op(k, z_, 2.4, 4.2, 6.6, 0, .16)) for k in 'EW' for z_ in ((-3.5, 1, 5.5, 10) if k == 'E' else (-3.5, 1, 5.5, 10))]; bk = H.op('S', 0, 9.0, 3.2, 6.4, 0, .2); dr = [H.op('S', 5.9, 1.2, 1.0, 3.1, 0, .16)]
            H.build('boards', B, rev=0x5a3a2a, sides='EWS', foot=1.8)
            for i, (k, w) in enumerate(ws): m.window(H.P[k], w, 'plain', 0xe2dccf, 3, 2, lit=i % 3 == 0, sill='plain', scol=0xe2dccf); m.ring('plain', H.P[k], w, -.14, 0, -.05, 0, 0xe2dccf) if m.q else None
            m.window(H.P['S'], bk, 'plain', 0xe2dccf, 8, 2, lit=False); m.door(H.P['S'], dr[0], 'boards', 0x4a5a62)
            if m.q:
                for z_ in (-7.4, -3.2, 1.0, 5.2, 9.4, 14): [m.box('plain', s*7.52-.11, s*7.52+.11, 1.0, 9.6, z_-.13, z_+.13, 0x6a4634) for s in (-1, 1)]
                for s in (-1, 1): m.f('boards', [(s*7.22, 1, -7.4), (s*7.22, 9.6, -7.4), (s*7.22, 9.6, 14), (s*7.22, 1, 14)][::-s], C(B, .7)); m.box('plain', s*7.3-.25, s*7.3+.25, 1.0, 9.6, -7.65, -7.25, 0x6a4634, bv=.03)
                m.f('boards', [(-7.2, 1, 13.7), (7.2, 1, 13.7), (7.2, 9.6, 13.7), (-7.2, 9.6, 13.7)][::-1], C(B, .65)); m.f('plain', [(-7.4, 9.55, -7.4), (7.4, 9.55, -7.4), (7.4, 9.55, 14), (-7.4, 9.55, 14)], 0x4a4038)
            m.box('concrete', -6.6, 6.6, 1.02, 1.06, -5.5, 13.5, 0x5e5b56, skip='y-')
            # A shallow gabled roof over the lot, its machine loft and the lit band of its front.
            for s in (-1, 1): q = [(s*8.4, 9.5, 14.8), (s*8.4, 9.5, -8.8), (0, 13.2, -8.8), (0, 13.2, 14.8)]; m.slab('roof-metal', q[::-1] if s < 0 else q, .22, RF, 'plain', ucol=0x5a4634, nu=m.n(1, 2, 4), nv=m.n(1, 5, 8))
            m.box('roof-metal', -.2, .2, 13.18, 13.32, -8.85, 14.85, C(RF, .9)); 
            for z_, f_ in ((-7.45, 1), (14.0, 0)): q = [(-7.5, 9.6, z_), (7.5, 9.6, z_), (7.5, 9.85, z_), (0, 13.0, z_), (-7.5, 9.85, z_)]; m.poly('boards', q[::-1] if f_ else q, B)
            m.poly('boards', [(-7.5, 9.6, -7.3), (7.5, 9.6, -7.3), (7.5, 9.85, -7.3), (0, 13.0, -7.3), (-7.5, 9.85, -7.3)], C(B, .7)) if m.q else None
            m.box('glow', -2.5, 2.5, 10.2, 11.2, -7.62, -7.46, 0xc99a4c); 
            if m.q: [m.box('plain', x_-.04, x_+.04, 10.2, 11.2, -7.66, -7.6, 0x3a3e44) for x_ in (-2.5, -1.5, -.5, .5, 1.5, 2.5)]; m.box('plain', -2.6, 2.6, 11.2, 11.3, -7.7, -7.44, 0x3a3e44); m.box('plain', -2.6, 2.6, 10.1, 10.2, -7.7, -7.44, 0x3a3e44); [m.beam('plain', (s*8.2, 9.45, -8.75), (0, 13.05, -8.75), .08, .34, 0x6a4634) for s in (-1, 1)]
            # The bullwheel over its drive, the ropes' height; saddles, a control desk, rails on the dock.
            k = m.n(10, 28, 48)
            with m.at(0, 7.45, 2.0): m.lathe('metalwork', [(3.5, -.22), (3.86, -.25), (3.9, -.18), (3.78, 0), (3.9, .18), (3.86, .25), (3.5, .22), (3.5, -.22)] if m.q else [(3.4, -.25), (3.9, -.25), (3.9, .25), (3.4, .25), (3.4, -.25)], k, 0xd8a92c); m.lathe('metalwork', [(0, -.4), (.7, -.4), (.75, -.3), (.75, .3), (.7, .4), (0, .4)], m.n(6, 14, 22), 0x8a8f96); [m.beam('metalwork', (.7*math.cos(a), 0, .7*math.sin(a)), (3.55*math.cos(a), 0, 3.55*math.sin(a)), .16, .26, 0xd8a92c) for a in (tau*i/8 for i in range(m.n(4, 8, 8)))]
            m.box('metalwork', -1.1, 1.1, 1.06, 2.6, 1.0, 3.0, 0x5a6670, bv=.08); m.rod('metalwork', (0, 2.6, 2), (0, 9.5, 2), .34, None, m.n(6, 14, 20), 0x8a8f96)
            if m.q:
                m.box('metalwork', -.6, .6, 1.06, 2.2, 3.2, 5.0, 0x3f6a86, bv=.1); m.box('plain', -5.9, -4.6, 1.06, 2.1, -1.5, -.8, 0x6a727a, bv=.05)
                for s in (-1, 1):
                    for z_ in (-7.0, -5.0, -3.0): m.rod('plain', (s*1.6, 1.06, z_), (s*1.6, 2.1, z_), .035, None, 6, 0xd8a92c)
                    for y in (1.6, 2.1): m.rod('plain', (s*1.6, y, -7.0), (s*1.6, y, -3.0), .03, None, 6, 0xd8a92c)
                    m.beam('metalwork', (s*3.8, 7.05, -7.3), (s*3.8, 7.05, 2.0), .22, .3, 0x6a727a); [m.rod('metalwork', (s*3.8-.12, 7.3, z_), (s*3.8+.12, 7.3, z_), .17, None, m.n(6, 12, 16), 0x2e3238) for z_ in (-7.0, -6.4, -5.8, -5.2)]; m.beam('metalwork', (s*3.8, 7.2, -6.0), (s*3.8, 9.6, -6.0), .16, .16, 0x6a727a)
            # The station house beside it, rendered below and boarded above.
            s = 1 if sg > 0 else -1; x0, x1 = sorted((s*-7.5*-1, s*18.5)) if 0 else sorted((side*7.5, side*18.5)); 
            h2 = Hall(m, x0, x1, zz0, zz0+12, -9, 4.5, 3.1, ends='NS'); w2 = [(k, h2.op(k, a, 1.5, 1.4, 3.0, 0, .2)) for k, a in ((sd, zz0+2.5), (sd, zz0+6), (sd, zz0+9.5), ('N', (x0+x1)/2-2.6), ('N', (x0+x1)/2+2.6), ('S', (x0+x1)/2), )]; dd = h2.op('N', (x0+x1)/2, 1.2, 1.0, 3.2, 0, .2) if 0 else None
            h2.build('render-wall', RN, rev=RN, sides='NS'+sd, foot=-6)
            for i, (k, w) in enumerate(w2): m.window(h2.P[k], w, 'plain', 0x6a4634, 2, 2, lit=i in (1, 3), sill='plain', scol=0x8a6a50); [m.ubox('boards', h2.P[k], w.u0-.62 if g < 0 else w.u1+.05, w.u0-.05 if g < 0 else w.u1+.62, 1.35, 3.05, -.06, 0, 0x4c6b52) for g in (-1, 1)] if m.q else None
            xm = (x0+x1)/2
            for z_, f_ in ((zz0-.02, 1), (zz0+12.02, 0)): q = [(x0, 4.4, z_), (x1, 4.4, z_), (x1, 4.55, z_), (xm, 7.62, z_), (x0, 4.55, z_)]; m.poly('boards', q[::-1] if f_ else q, C(B, 1.1))
            for g in (-1, 1): e = g*6.3; q = [(xm+e, 4.05, zz0+12.8), (xm+e, 4.05, zz0-.8), (xm, 7.75, zz0-.8), (xm, 7.75, zz0+12.8)]; m.slab('roof-metal', q[::-1] if g < 0 else q, .2, RF, 'plain', ucol=0x5a4634, nv=m.n(1, 3, 5)); [m.beam('plain', (xm+e, 4.0, zz0-.85), (xm, 7.7, zz0-.85), .07, .28, 0x6a4634)] if m.q else None
            m.box('roof-metal', xm-.2, xm+.2, 7.72, 7.86, zz0-.85, zz0+12.85, C(RF, .9)); m.box('render-wall', xm+1.6, xm+2.4, 5.4, 9.0, zz0+8, zz0+8.8, C(RN, .95)); m.box('concrete', xm+1.5, xm+2.5, 9.0, 9.16, zz0+7.9, zz0+8.9, CON, bv=.03)
    # Which side each station's house stands, in the frame above: x is up × z.
    side, zz0, sd = 1, 0, 'E'
    z = -t; x = np.cross(V(0, 1, 0), z); side = 1 if np.dot(x, c)*-1 > 0 else -1; sd = 'E' if side > 0 else 'W'; zz0 = 0; station((0, 0, 0), 1)
    z = t; x = np.cross(V(0, 1, 0), z); side = 1 if np.dot(x, c) > 0 else -1; sd = 'E' if side > 0 else 'W'; station((-407.286, 388.69, -416.337), -1)
    # The pylon: a four-legged lattice, a cross head with its saddles, a ladder and a landing.
    from landmarks_velora_country import lattice
    o = V(-203.6431, 0, -208.1687); GA = 0x8b939a; nb = m.n(6, 11, 14)
    q = lambda y, a, b: o+c*(a*(10.2-9.2*(y-57.7)/82.05))+t*(b*(10.2-9.2*(y-57.7)/82.05))*1.0
    hh = lambda y: (y-57.7)/82.05; q = lambda y, a, b: o+V(0, y, 0)+(c*a+t*b)*(7.3-6.6*hh(y)); ys = [57.7+82.05*(1-(1-i/nb)**1.35) for i in range(nb+1)]; cs = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    for a in cs:
        for y0, y1 in zip(ys, ys[1:]): m.rod('metalwork', q(y0, *a), q(y1, *a), .3-.12*hh(y0), .3-.12*hh(y1), m.n(4, 8, 12), GA, caps=(0, 0))
        if m.q: p = q(57.7, *a); m.box('concrete', p[0]-.9, p[0]+.9, 55.5, 57.9, p[2]-.9, p[2]+.9, CON, bv=.08)
    for i, (y0, y1) in enumerate(zip(ys, ys[1:])):
        for k in range(4):
            a, b = cs[k], cs[(k+1) % 4]; m.rod('metalwork', q(y0, *a), q(y1, *b), .1, None, m.n(3, 5, 8), GA, caps=(0, 0)); m.rod('metalwork', q(y0, *b), q(y1, *a), .1, None, m.n(3, 5, 8), GA, caps=(0, 0)) if m.q else None; m.rod('metalwork', q(y1, *a), q(y1, *b), .1, None, m.n(3, 5, 8), GA, caps=(0, 0)) if m.q else None
    h = o+V(0, 139.95, 0); m.beam('metalwork', h-c*5.1, h+c*5.1, .9, .55, GA, bv=.05 if m.q else 0); 
    if m.q:
        for s in (-1, 1): m.beam('metalwork', h+c*5*s, h+c*.7*s+V(0, 2.6, 0), .2, .2, GA); m.rod('metalwork', h+c*.6*s-V(0, .2, 0), h+c*.6*s+V(0, 2.7, 0), .12, None, 8, GA)
        m.beam('metalwork', h-c*.8+V(0, 2.65, 0), h+c*.8+V(0, 2.65, 0), .2, .2, GA)
        for s in (-1, 1):
            for e in (-1.1, 1.1): m.rod('metalwork', h+c*s*4.9+t*e+V(0, -.9, 0), h+c*s*4.9+t*e+V(0, .55, 0), .03, None, 5, 0xd8a92c)
            for k_ in (-.9, .55): m.rod('metalwork', h+c*s*4.9-t*1.1+V(0, k_, 0), h+c*s*4.9+t*1.1+V(0, k_, 0), .03, None, 5, 0xd8a92c)
            m.beam('metalwork', h+c*s*4.6-t*1.2-V(0, .95, 0), h+c*s*4.6+t*1.2-V(0, .95, 0), .6, .06, 0x70777e)
        L = lambda y, w: (q(y, -1, 1)+q(y, 1, 1))/2+c*w+t*.25
        for w in (-.25, .25): m.rod('metalwork', L(57.9, w), L(139, w), .035, None, 4, GA, caps=(0, 0))
        for i in range(m.n(0, 90, 160)): y = 58.2+80.5*i/m.n(1, 90, 160); m.rod('metalwork', L(y, -.25), L(y, .25), .022, None, 3, GA, caps=(0, 0))
    for P_ in (UP, DOWN):
        s = V(*P_[1]); ax = unit(np.cross(V(0, 1, 0), t)); 
        for i in range(m.n(1, 6, 8)): e = (i-(m.n(1, 6, 8)-1)/2)*.62; p = s+t*e-V(0, .33+.035*e*e, 0); m.rod('metalwork', p-ax*.13, p+ax*.13, .29, None, m.n(6, 12, 18), 0x2b2f35)
        m.beam('metalwork', s-t*2.0-V(0, .42, 0), s+t*2.0-V(0, .42, 0), .12, .3, 0x5c646c) if m.q else None
    for P_ in (UP, DOWN):
        for a, b in zip(P_, P_[1:]): m.rod('plain', a, b, .06, None, m.n(3, 6, 8), 0x24272b, caps=(0, 0))
ALL = {'country-windmill': countrymill, 'capo-bianco-light': capo, 'cappella-del-colle': cappella, 'mulino-otto': mulino, 'osservatorio-geant': osserv, 'rocca-di-trefoglio': rocca, 'funivia-del-geant': funivia}
