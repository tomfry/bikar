"""London's towers and the modern: the Shard, the Gherkin, the Walkie-Talkie, Tate Modern, the US Embassy, Piccadilly Lights."""
from london_2_kit import *
STEEL, WHITE = 0xaeb4b8, 0xd9dbd9
SKY = (12.0, 6.9, 15.2, 9.6); K.SKY = SKY


def glass(k, q, uv=None, t=1., part='SKY', look=None): k.pane(q, uv or [(0, 1), (0, 0), (1, 0), (1, 1)][:len(q)], sh((1., 1., 1.), t), part, look)


def shard(k):
    """Eight leaning sheets of glass that never quite meet, their tops broken off at different heights."""
    k.ao = .4; r = k.rnd; TOP = 309.; FL = {0: 12, 1: 72, 2: 72}[k.lod]; dirs = [2, 47, 93, 131, 181, 226, 272, 317]; wide = [16.5, 10.0, 15.0, 11.5, 16.8, 10.5, 15.4, 10.2]; dist = [27.8, 28.4, 27.2, 28.6, 27.9, 28.3, 27.0, 28.8]; tops = [302, 287, 306, 281, 299, 290, 304, 284]
    k.box(-37, 37, -1, .15, -37, 37, 0x8f9290, 'paving'); k.run(rect(-37, 37, -37, 37), [(0, -.2), (.0, .2), (-.35, .2), (-.35, .1)], 0x7d8080, 'carved')
    for (d, w, ds, tp) in zip(dirs, wide, dist, tops):
        a = math.radians(d); n = (math.sin(a), -math.cos(a)); t = (math.cos(a), math.sin(a))     # out, and to the right seen from above
        def P(u, y, e=0.):                                   # u -1..1 across the sheet, y up it, e out from it
            s = 1-y/(TOP+17); q = ds*s+e+.45; g = w*s*u+(.9 if y < tp else .9)*u; return (n[0]*q+t[0]*g, y, n[1]*q+t[1]*g)
        N = (n[0], .09, n[1]); y0 = 12.; h = (tp-y0)/FL; m = {0: 1, 1: 4, 2: 8}[k.lod]
        for f in range(FL):
            ya, yb = y0+h*f, y0+h*(f+1); m1 = m if ya < 200 else max(1, m//2); spire = ya > 246
            plant = f in (1, 27, 28, 51)                      # the plant floors, a shade darker
            for i in range(m1):
                u0, u1 = -1+2*i/m1, -1+2*(i+1)/m1; lt = r.uniform(.84, 1.) * (.72 if plant else 1.)
                c = lt if not spire else min(1, lt*1.05)
                if (ya+yb)/2 > 268: k.f([P(u0, ya+h*.13), P(u0, yb), P(u1, yb), P(u1, ya+h*.13)], sh((.74, .82, .90), lt), 'glow', N, ao=False); continue    # the spire, lit from within at night
                glass(k, [P(u0, ya+h*.13), P(u0, yb), P(u1, yb), P(u1, ya+h*.13)], t=c, look=N)
            if k.lod: k.f([P(-1, ya), P(-1, ya+h*.13), P(1, ya+h*.13), P(1, ya)], sh(0x7d8f9b, 1.12 if not plant else .7), 'steel', N)
        if k.lod:                                            # the fins between the panes, and the sheet's own bright edges
            for i in range(m*2+1):
                u = -1+2*i/(m*2); w_ = .05 if 0 < i < m*2 else .14; hi_ = tp+(r.uniform(-4, 1) if 0 < i < m*2 else 0); L = [P(u-w_/(w*(1-y/(TOP+17))), y, .09) for y in (y0, hi_)]; R = [P(u+w_/(w*(1-y/(TOP+17))), y, .09) for y in (y0, hi_)]
                k.f([L[0], L[1], R[1], R[0]], 0xc3ccd1, 'steel', N)
        for u, g in ((-1, -1), (1, 1)): k.f([P(u, y0, -.9), P(u, tp, -.9), P(u, tp), P(u, y0)], 0x93a5b0, 'steel', (g*t[0], 0, g*t[1]))
        k.f([P(-1, y0, -.9), P(-1, y0), P(1, y0), P(1, y0, -.9)], 0x6f7a80, 'steel', (0, -1, 0))
        k.f([P(-1, y0, -.4), P(-1, tp, -.4), P(1, tp, -.4), P(1, y0, -.4)], 0x5d7484, 'steel', mul(N, -1))
        # The ground floors: a tall lobby behind white raking columns, a canopy over the pavement.
        for i in range(5 if k.lod else 0):
            u = -.9+1.8*i/4; k.bar(P(u, .15, -.3), P(u*.98, 12.1, -.5), .32, 8, WHITE, 'steel', caps=False)
        lob = [P(-1.02, .15, -2.6), P(-1.02, 12, -2.6), P(1.02, 12, -2.6), P(1.02, .15, -2.6)]; mm = 1 if k.lod == 0 else 6
        for i in range(mm):
            for j in range(1 if k.lod == 0 else 3):
                u0, u1 = -1.02+2.04*i/mm, -1.02+2.04*(i+1)/mm; ya, yb = .15+11.85*j/3 if k.lod else .15, .15+11.85*(j+1)/3 if k.lod else 12; glass(k, [P(u0+.02, ya+.1, -2.6), P(u0+.02, yb, -2.6), P(u1-.02, yb, -2.6), P(u1-.02, ya+.1, -2.6)], t=.9, part='CLEAR', look=N)
        if k.lod: q = [P(-.92, 5.0, -2.5), P(.92, 5.0, -2.5), P(.92, 5.3, 2.6), P(-.92, 5.3, 2.6)]; k.f(q, 0xb9c4ca, 'steel', (0, -1, 0)); k.f([add(p, (0, .22, 0)) for p in q], 0xc6d0d5, 'steel', (0, 1, 0)); k.f([q[3], add(q[3], (0, .22, 0)), add(q[2], (0, .22, 0)), q[2]], 0xd0d6d8, 'steel', N)
    # The dark core seen in the clefts between the sheets, and the open spire's floors and lit heart.
    n = 8 if k.lod == 0 else 16; S = lambda y: 1-y/(TOP+17)
    for y0, y1 in ([(0, 246)] if k.lod == 0 else [(12+3.9*i*3, 12+3.9*(i+1)*3) for i in range(20)]):
        A = [[(28.4*S(y)*math.sin(TAU*(i+.5)/n)*.965, y, -28.4*S(y)*math.cos(TAU*(i+.5)/n)*.965) for i in range(n)] for y in (y0, min(y1, 246))]
        for i in range(n): j = (i+1) % n; k.f([A[0][i], A[1][i], A[1][j], A[0][j]], sh(0x3c4a55, r.uniform(.8, 1.15)), 'steel', (A[0][i][0], 0, A[0][i][2]))
    k.flat([(28*S(246)*math.sin(TAU*i/n), 28*S(246)*math.cos(TAU*i/n)) for i in range(n)], 246, 0x59656d, 'steel')
    for i in range(1 if k.lod == 0 else 14): y = 249+4.2*i; q = 27.2*S(y)*.93; k.prism(ring(0, 0, q, q, 8, PI/8), y, y+.3, STEEL, 'steel', bottom=True)
    if k.lod:
        for i in range(8): a = TAU*(i+.5)/8; k.bar((math.sin(a)*27*S(246)*.8, 246, -math.cos(a)*27*S(246)*.8), (math.sin(a)*1.0, 306, -math.cos(a)*1.0), .16, 5, STEEL, 'steel', .09)
    k.loft([[(q*x, y, q*z) for x, z in rect(-1, 1, -1, 1)] for y, q in ((250, 1.7), (300, .55))], (.86, .90, .95), 'glow', cap1=True)
    k.bar((0, 300, 0), (0, 308.4, 0), .16, 5, STEEL, 'steel', .05)
    # The low "backpack" on the station side.
    if k.lod: k.box(-13, 13, .15, 12, 27, 33, 0x68757e, 'steel'); [glass(k, [(x+1.9, 1, 33.02), (x+1.9, 11.3, 33.02), (x, 11.3, 33.02), (x, 1, 33.02)], part='CLEAR', look=(0, 0, 1)) for x in [-12.8+2.14*i for i in range(12)]]
    k.keep(original('the-shard'), {'halo-1.3', 'halo-2'})


def gherkin(k):
    """A diamond lattice, each row turned five degrees on the last, so its light wells climb it as six dark spirals."""
    k.ao = .35; r = k.rnd; prof = [(0, 24.6), (9, 25.4), (30, 27.0), (62, 28.0), (85, 27.5), (105, 26.0), (122, 23.6), (138, 20.2), (150, 16.6), (160, 12.7), (168, 8.6), (174, 4.9), (178, 2.2)]
    def R(y):
        for (a, p), (b, q) in zip(prof, prof[1:]):
            if y <= b: t = (y-a)/(b-a); return p+(q-p)*t
        return prof[-1][1]
    def Rs(y): return (R(max(0, y-5))+R(y)*2+R(min(178, y+5)))/4      # rounded off between the profile's points
    N, M = {0: (12, 14), 1: (36, 38), 2: (36, 38)}[k.lod]; H = [8.6+(172.5-8.6)*j/M for j in range(M+1)]
    pt = lambda i, j, e=0.: (lambda a, q: (q*math.cos(a), H[j], q*math.sin(a)))(TAU*(i+j*.5)/N, Rs(H[j])+e)
    top = lambda q: q
    for j in range(M):
        for i in range(N):
            for tri, own in (([pt(i, j), pt(i+1, j), pt(i, j+1)], (i, j)), ([pt(i+1, j), pt(i+1, j+1), pt(i, j+1)], (i, j+1))):
                rw = own[1]; s = (own[0]) % (N//6); dark = s in ((0, 1) if N > 12 else (0,)); lit = H[min(rw, M)] > 164; random.seed(own[0]*97+rw*13); v = random.uniform(.86, 1.)
                c = sh((.50, .55, .60), v) if dark else sh((1., 1., 1.), v); random.seed(own[0]*31+rw*17); cell = (random.randrange(16), random.randrange(16))
                while (cell[0]*13+cell[1]*7+cell[0]*cell[1]*3) % 31 < 6: cell = (random.randrange(16), random.randrange(16))
                up = tri[0][1] == tri[1][1]; uv = [(.1, .5), (.9, .5), (.5, .0)] if up else [(.5, 1.), (.9, .5), (.1, .5)]
                if lit and not dark and j == M-1 and False: k.f(tri, (.43, .59, .70), 'glow', (tri[0][0], 0, tri[0][2])); continue
                k.pane(tri, uv, c, 'SKY', (cen(tri)[0], 0, cen(tri)[2]), cell=cell)
    if True:                                                 # the white lattice, laid over the glass's edges (a third of the ribs far off, as wide together)
        def rib(a, b, w, e=.1):
            m = lerp(a, b, .5); o = unit((m[0], 0, m[2])); d = unit(sub(b, a)); s = mul(unit(cross(d, o)), w); A = [add(a, mul(o, e)), add(b, mul(o, e))]; k.f([add(A[0], s), add(A[1], s), sub(A[1], s), sub(A[0], s)], 0xc9ced0, 'steel', o)
            if k.lod > 1: k.f([add(A[0], s), add(A[1], s), add(b, s), add(a, s)], 0xa9afb2, 'steel', s); k.f([sub(A[0], s), sub(A[1], s), sub(b, s), sub(a, s)], 0xa9afb2, 'steel', mul(s, -1))
        for j in range(M):
            for i in range(N):
                if not k.lod: rib(pt(i, j), pt(i, j+1), .33, .3); rib(pt(i+1, j), pt(i, j+1), .33, .3); continue
                big = i % 2 == 0; rib(pt(i, j), pt(i, j+1), .15 if big else .075); rib(pt(i+1, j), pt(i, j+1), .15 if (i+1+j) % 2 == 0 else .075)
    # The foot: the lattice comes down to the plaza as tall white A-frames, the lobby's glass behind them.
    n = N//2; q0, q1 = Rs(0)+.25, Rs(8.6)
    for i in range(n):
        a0, am, a1 = [TAU*(i*2+g)/N for g in (0, 1, 2)]; F = lambda a, q, y: (q*math.cos(a), y, q*math.sin(a))
        if k.lod:
            k.beam(F(a0, q1, 8.6), F(am, q0, -1), .75, .5, WHITE, 'steel', False, F(am, 1, 0)); k.beam(F(a1, q1, 8.6), F(am, q0, -1), .75, .5, WHITE, 'steel', False, F(am, 1, 0))
            for g in (0, 1): b0, b1 = a0+(a1-a0)*g/2, a0+(a1-a0)*(g+1)/2; glass(k, [F(b0, q0-2.2, 0), F(b0, q0-2.0, 8.2), F(b1, q0-2.0, 8.2), F(b1, q0-2.2, 0)], t=.8, part='CLEAR', look=F(am, 1, 0)); k.beam(F(b0, q0-2.15, 0), F(b0, q0-1.95, 8.2), .16, .2, STEEL, 'steel', False, F(b0, 1, 0))
            k.beam(F(a0, q0-2.1, 4.1), F(a1, q0-2.1, 4.1), .3, .25, STEEL, 'steel', False)
            k.f([F(a0, q0-2.4, 8.2), F(a0, q1, 8.6), F(a1, q1, 8.6), F(a1, q0-2.4, 8.2)], 0x9aa1a5, 'steel', (0, -1, 0))
        else: glass(k, [F(a0, q0, -1), F(a0, q1, 8.6), F(a1, q1, 8.6), F(a1, q0, -1)], t=.7, look=F(am, 1, 0))
    k.lathe(0, 0, [(q0-2.3, -1), (q0-2.3, .25)], 18 if k.lod == 0 else 36, 0x77797a, 'carved')
    # The top: a ring of lit glass, the lens, and its dark cap.
    n = 18 if k.lod == 0 else 36; a0 = 0 if M % 2 == 0 else PI/N; P = [(Rs(172.5), 172.5), (4.6, 174.6), (3.0, 176.6)]
    k.lathe(0, 0, [(Rs(172.5)-.02, 172.5), (4.9, 174.5)], n, (.43, .59, .70), 'glow', a0=a0)
    k.lathe(0, 0, [(4.95, 174.45), (4.95, 174.75), (3.9, 176.2), (2.5, 177.6), (1.2, 178.6), (0, 179.2)], n, 0x20272c, 'steel', a0=a0); k.lathe(0, 0, [(.12, 179), (.05, 180.6)], 5, 0x20272c, 'steel')
    k.keep(original('the-gherkin-30-st-mary-axe'), {'halo-2'})


def walkie(k):
    """Narrow at the foot and swelling as it climbs; white fins run up its sides and right over its rounded crown."""
    k.ao = .4; r = k.rnd; F0 = 34
    e = lambda t: t*t*(1.55-.55*t)
    def hx(y): return 17.4+7.8*e(min(1, max(0, y)/150))
    def zn(y): return -(21.5+10.5*e(min(1, max(0, y)/150)))   # the north face
    def zs(y): return 21.5+13.5*e(min(1, max(0, y)/150))       # the south face, which leans out furthest
    def roof(u): return 160.5-9.5*abs(u)**2.6                   # the crown's arch, across the building
    c = 3.6
    def plan(y): X, A, B = hx(y), zn(y), zs(y); return X, A, B
    fl = F0//2 if k.lod == 0 else F0; y0 = 9.                      # far off, every second floor's edge, twice as deep
    # The glass faces, north and south: floor by floor, panes between slim mullions, a white slab's edge at each floor.
    m = {0: 3, 1: 9, 2: 18}[k.lod]; cut = (-1, -.74, .74, 1)
    for sd in (0, 1):
        zf = zn if not sd else zs; g = -1 if not sd else 1; N = (0, 0, g)
        for f in range(fl):
            ya, yb = y0+(151-y0)*f/fl, y0+(151-y0)*(f+1)/fl
            for i in range(m):
                u0, u1 = (-1+2*i/m, -1+2*(i+1)/m) if k.lod else cut[i:i+2]; p = lambda u, y: (u*(hx(y)-c*.55), y, zf(y)-g*2.2*abs(u)**5)
                d = (yb-ya)*.16; glass(k, [p(u0, ya+d), p(u0, yb), p(u1, yb), p(u1, ya+d)], t=r.uniform(.84, 1), look=N)
                q = lambda u, y: add(p(u, y), (0, 0, g*(.22 if k.lod else .3))); k.f([q(u0, ya), q(u0, ya+d), q(u1, ya+d), q(u1, ya)], 0xb9bfc1, 'steel', N)
                if k.lod: k.f([q(u0, ya+d), p(u0, ya+d), p(u1, ya+d), q(u1, ya+d)], 0xb9bfc1, 'steel', (0, 1, 0))
        if k.lod:
            for i in range(m*2+1):
                u = -1+i/m; S = [(u*(hx(y)-c*.55), y, zf(y)-g*2.2*abs(u)**5+g*.2) for y in [y0+(151-y0)*j/6 for j in range(7)]]
                for a, b in zip(S, S[1:]): k.f([add(a, (-.07, 0, 0)), add(b, (-.07, 0, 0)), add(b, (.07, 0, 0)), add(a, (.07, 0, 0))], 0x9ba4a8, 'steel', N)
        # The sky garden's great window under the arch.
        mm = {0: 12, 1: 12, 2: 24}[k.lod]; rows = 2
        for i in range(mm):
            u0, u1 = -1+2*i/mm, -1+2*(i+1)/mm; X = hx(151)-c*.55; z = lambda u: zf(151)-g*2.2*abs(u)**5
            for j in range(rows):
                y = lambda u, j: 151+(roof(u)-1.0-151)*j/rows; q = [(u0*X, y(u0, j), z(u0)), (u0*X, y(u0, j+1), z(u0)), (u1*X, y(u1, j+1), z(u1)), (u1*X, y(u1, j), z(u1))]
                if j == rows-1 and not sd and i % 2: k.f(q, (.57, .70, .65) if k.lod else (.3, .4, .38), 'glow', N)
                else: glass(k, q, t=.95, look=N)
            if k.lod: k.beam((u0*X, 151, z(u0)+g*.1), (u0*X, roof(u0)-1, z(u0)+g*.1), .16, .2, WHITE, 'steel', False, N); k.beam((u0*X, roof(u0)-.9, z(u0)+g*.15), (u1*X, roof(u1)-.9, z(u1)+g*.15), .5, .9, WHITE, 'steel', False, N)
    # The sides: dark glass behind fins that carry on over the roof.
    ns = {0: 13, 1: 26, 2: 40}[k.lod]; Y = [y0+(151-y0)*j/(4 if k.lod == 0 else 9) for j in range(5 if k.lod == 0 else 10)]; over = [1, .93, .84, .7, .5, .25, 0] if k.lod else [1, 5/6, 2/3, 1/3, 0]
    zz = lambda t, y: zn(y)+(zs(y)-zn(y))*t+(0 if .02 < t < .98 else (1.4 if t <= .02 else -1.4))
    for g in (-1, 1):
        line = lambda t, e_=0.: [(g*(hx(y)-2.6*abs(2*t-1)**7+e_), y, zz(t, y)) for y in Y]+[(g*hx(151)*u*(1 if u < 1 else 1), roof(u)+(e_ if u < 1 else 0), zz(t, 151)) for u in over[1:]]
        for i in range(ns):
            a, b = line(i/ns), line((i+1)/ns)
            for j in range(len(a)-1):
                q = [a[j], a[j+1], b[j+1], b[j]]; lk = (g, 0, 0) if j < len(Y)-1 else (g*.3, 1, 0)
                if j < len(Y)-1: glass(k, q, t=.62*r.uniform(.9, 1.1), part='CLEAR', look=lk)
                elif i % 3: glass(k, q, t=.95, look=lk)
                else: k.f(q, 0xc4c9ca, 'steel', lk)
        if 1:                                               # far off, every second fin, twice as thick and deeper
            for i in range(ns+1):
                a, o = line(i/ns), line(i/ns, .85 if k.lod else 1.5)
                for j in range(len(a)-1):
                    w = .11 if k.lod else .22; k.f([add(o[j], (0, 0, -w)), add(o[j+1], (0, 0, -w)), add(o[j+1], (0, 0, w)), add(o[j], (0, 0, w))], WHITE, 'steel', (g, .3, 0))
                    for h in (-1, 1): k.f([add(a[j], (0, 0, h*w)), add(a[j+1], (0, 0, h*w)), add(o[j+1], (0, 0, h*w)), add(o[j], (0, 0, h*w))], sh(WHITE, .9), 'steel', (0, 0, h))
    # The foot: a taller glazed hall set back under the tower on raking columns.
    X, A, B = hx(0), zn(0), zs(0); p = rect(-X+1.6, X-1.6, A+1.6, B-1.6)
    k.prism(rect(-X-.4, X+.4, A-.4, B+.4), -1, .12, 0x85878a, 'carved')
    for a, b in zip(p, p[1:]+p[:1]):
        n = 2 if k.lod == 0 else round(math.dist(a, b)/3.2)
        for i in range(n):
            q0, q1 = lerp(a, b, i/n), lerp(a, b, (i+1)/n); o = nrm(a, b); glass(k, [(q0[0], .12, q0[1]), (q0[0], 9, q0[1]), (q1[0], 9, q1[1]), (q1[0], .12, q1[1])], t=.85, part='CLEAR', look=(o[0], 0, o[1]))
            if k.lod: k.beam((q0[0]+o[0]*.1, .12, q0[1]+o[1]*.1), (q0[0]+o[0]*.1, 9, q0[1]+o[1]*.1), .14, .22, STEEL, 'steel', False, (o[0], 0, o[1])); k.beam((q0[0]+o[0]*.1, 4.4, q0[1]+o[1]*.1), (q1[0]+o[0]*.1, 4.4, q1[1]+o[1]*.1), .2, .2, STEEL, 'steel', False)
    k.box(-hx(9)+.4, hx(9)-.4, 8.8, 9.05, zn(9)+.2, zs(9)-.2, 0xaab0b2, 'steel', '')
    if k.lod:
        for i in range(7):
            for z, zo in ((A+.7, zn(9)+.6), (B-.7, zs(9)-.6)): x = -X+1.5+(2*X-3)*i/6; k.bar((x, .1, z), (x, 8.9, zo), .38, 10, WHITE, 'steel', caps=False)
    k.box(-3, 3, 159.5, 161.3, -8, 8, 0xb7bdbf, 'steel'); k.notes = ['Its proportions put right in 2026: it swells both ways from about 35 x 43 m at the foot to 50 x 67 m at the 34th floor.']


def embassy(k):
    """A glass cube on a colonnade, three sides behind sails of white film, in a garden with a crescent pond."""
    k.ao = .5; r = k.rnd; n = {0: 18, 1: 40, 2: 64}[k.lod]; PV = 0xaaa79c
    k.prism(rect(-48, 48, -36, 48), -.4, .3, PV, 'paving'); terr = [(-46, -33), (46, -33), (46, 45), (-46, 45)]
    for i, (d, y) in enumerate(((0, 1.2), (3, 2.1), (6, 3.0), (9, 4.0))):   # planted terraces stepping up to the cube
        p = offset(terr, -d); k.run(p, [(0, y-.95), (0, y), (-.35, y), (-.35, y-.12)], 0xb9b5a8, 'carved'); q = offset(p, -.35)
        k.run(q, [(0, y-.12), (-2.7, y-.1)], 0x5f7a3c, 'lawn') if d < 9 else k.flat(q, y-.02, PV, 'paving')
    if k.lod:                                                # grasses and shrubs in the terraces
        for i in range(70 if k.lod == 1 else 150):
            a = r.randrange(4); d = 3*r.randrange(3)+r.uniform(.9, 2.3); p = offset(terr, -d); q = lerp(p[a], p[(a+1) % 4], r.uniform(.03, .97)); s = r.uniform(.5, 1.1); y = {0: 1.1, 1: 2.0, 2: 2.9}[int(d//3)]
            if a == 0 and abs(q[0]) < 9: continue
            m = 6; R = [[(q[0]+s*w*r.uniform(.8, 1.2)*math.cos(TAU*j/m), y+s*h, q[1]+s*w*r.uniform(.8, 1.2)*math.sin(TAU*j/m)) for j in range(m)] for h, w in ((0, .55), (.45, .8), (.95, .45))]; c = r.choice((0x5d7038, 0x4b6330, 0x7c8450, 0x6b7f45)); k.loft(R, c, 'lawn', cap1=True)
    m = 12 if k.lod else 4
    for i in range(m): z = -37.2+12.2*i/m; k.f([(-8, .3+3.7*i/m, z), (-8, .3+3.7*(i+1)/m, z), (8, .3+3.7*(i+1)/m, z), (8, .3+3.7*i/m, z)], PV, 'carved', (0, 0, -1)); k.f([(-8, .3+3.7*(i+1)/m, z), (-8, .3+3.7*(i+1)/m, z+12.2/m), (8, .3+3.7*(i+1)/m, z+12.2/m), (8, .3+3.7*(i+1)/m, z)], PV, 'carved', (0, 1, 0))
    for g in (-1, 1): k.loft([[(g*8, .3, z), (g*8.8, .3, z), (g*8.8, y, z), (g*8, y, z)] for z, y in ((-37.3, 1.2), (-25, 4.9))], PV, 'carved', True, True)
    # The cube: a recessed lobby behind columns, then eleven glass floors.
    H = 31.; k.box(-25.5, 25.5, 4, 11.2, -25.5, 25.5, 0x3a4248, 'steel', 'bt'); k.flat(rect(-H, H, -H, H), 11.2, 0xc9ccca, 'steel', True)
    for s_ in range(4):
        with k.at(0, 0, 0, 90*s_):
            for i in range(12 if k.lod else 3): w = 51/(12 if k.lod else 3); x = -25.5+w*i; glass(k, [(x+.06, 4.05, -25.55), (x+.06, 11.1, -25.55), (x+w-.06, 11.1, -25.55), (x+w-.06, 4.05, -25.55)], t=.9, part='CLEAR', look=(0, 0, -1))
            for i in range(9 if k.lod else 5): x = -28.8+57.6*i/(8 if k.lod else 4); k.lathe(x, -28.8, [(.62, 4), (.55, 11.2)], 6 if k.lod == 0 else 14, WHITE, 'steel')
            fl = 11; m = {0: 1, 1: 8, 2: 16}[k.lod]; hh = (64-11.2)/fl
            for f in range(fl):
                ya = 11.2+hh*f
                for i in range(m): w = 2*H/m; x = -H+w*i; yb = ya+hh*.18; glass(k, [(x, yb, -H), (x, ya+hh, -H), (x+w, ya+hh, -H), (x+w, yb, -H)], t=r.uniform(.8, .95), part='CLEAR' if s_ != 2 else 'SKY', look=(0, 0, -1))
                k.f([(-H, ya, -H-.03), (-H, ya+hh*.18, -H-.03), (H, ya+hh*.18, -H-.03), (H, ya, -H-.03)], 0xa9b2b6, 'steel', (0, 0, -1))
            if k.lod:
                for i in range(m*2+1): x = -H+2*H*i/(m*2); k.beam((x, 11.2, -H-.08), (x, 64, -H-.08), .12, .22, 0xb8bfc2, 'steel', False, (0, 0, -1))
            if s_ == 2: continue                             # the north-lit side goes without its sails, as the real one's does
            cols = 16; w = (2*H-1.6)/cols; W_ = (.84, .86, .87)
            for f in range(fl):                              # each sail: a kite of film pulled out on a strut, leaning turn about
                for i in range(cols):
                    x, y = -H+.8+w*i, 11.6+hh*f; g = 1 if (i+f) % 2 else -1; o = -H-.35; y1 = y+hh*.96; xm = x+w/2+g*w*.24; X = lambda t: x+w*t
                    A, B, C, D, T, U = (X(.06), y, o), (X(.94), y, o), (X(.94), y1, o), (X(.06), y1, o), (xm, y+hh*.72, o-1.45), (xm-g*w*.3, y+hh*.2, o-.5)
                    for j, q in enumerate(([D, C, T], [C, B, T] if g > 0 else [A, D, T], [A, D, T, U] if g > 0 else [B, C, T, U][::-1])):
                        if j == 1 and (i*7+f*3) % 5 == 0: continue
                        k.f(q if k.lod else q[:3], sh(W_, (.94, 1.04, .98)[j]), 'film', (0, .1, -1))
                    if k.lod > 1: k.bar((xm, y+hh*.72, o+.3), T, .05, 5, STEEL, 'steel'); k.beam(A, D, .09, .09, STEEL, 'steel', False); k.beam(A, B, .07, .07, STEEL, 'steel', False)
            if k.lod == 1:
                for i in range(cols+1): x = -H+.8+w*i; k.beam((x, 11.4, -H-.42), (x, 64, -H-.42), .1, .1, 0xc9cdcd, 'steel', False, (0, 0, -1))
    rf = rect(-H-.3, H+.3, -H-.3, H+.3); k.run(rf, [(-.3, 63.8), (0, 63.8), (0, 64.9), (-.5, 64.9), (-.5, 64.1)], WHITE, 'steel'); k.flat(rect(-H-.1, H+.1, -H-.1, H+.1), 64.1, 0xb5b8b4, 'paving')
    if k.lod:
        for x, z, w, d, h in ((-9, 2, 14, 18, 3.2), (12, -6, 11, 12, 2.6), (13, 12, 9, 7, 2.0)): k.box(x-w/2, x+w/2, 64.1, 64.1+h*.75, z-d/2, z+d/2, 0xa7adaf, 'steel')
        for i in range(6):
            for j in range(3): x, z = -25+4.2*i, -26+3.0*j; k.f([(x, 64.35, z), (x, 65.0, z+2.2), (x+3.8, 65.0, z+2.2), (x+3.8, 64.35, z)], 0x232c3a, 'steel', (0, 1, -1))
    # The pond before it, its stone rim and its reeds, and the flag.
    E = lambda a, b, m_: [(a*math.cos(TAU*i/m_), -52+b*math.sin(TAU*i/m_)) for i in range(m_)]
    p = E(38.4, 14.4, n); k.run(p, [(.9, -.4), (.9, .45), (-.0, .5), (-.05, .1)], PV, 'carved'); W_ = p
    for a, b in zip(W_, W_[1:]+W_[:1]): k.f([(0, .22, -52), (a[0], .22, a[1]), (b[0], .22, b[1])], (1, 1, 1), 'water', (0, 1, 0), ao=False)
    if k.lod:
        for i in range(90 if k.lod == 1 else 260):
            a = r.uniform(.15, .85)*PI+(PI if r.random() < .25 else 0); q = r.uniform(.86, .985); x, z = 38.4*q*math.cos(a), -52+14.4*q*math.sin(a); h = r.uniform(.7, 1.5)
            for j in range(3): t = r.uniform(0, PI); d = (math.cos(t)*.09, math.sin(t)*.09); o = (r.uniform(-.25, .25), r.uniform(-.25, .25)); k.f([(x+o[0]-d[0], .2, z+o[1]-d[1]), (x+o[0]*1.6, .2+h, z+o[1]*1.6), (x+o[0]+d[0], .2, z+o[1]+d[1])], r.choice((0x5f7238, 0x74803f, 0x4e6330)), 'lawn', (0, 0, -1)); k.f([(x+o[0]-d[0], .2, z+o[1]-d[1]), (x+o[0]*1.6, .2+h, z+o[1]*1.6), (x+o[0]+d[0], .2, z+o[1]+d[1])], 0x5f7238, 'lawn', (0, 0, 1))
        for x in (-20, -7, 7, 20): k.box(x-1.6, x+1.6, .3, .78, -36.0, -35.4, 0x8e8a80, 'carved') if abs(x) > 9 else None
    k.lathe(-40, -31.7, [(.45, 1.0), (.45, 1.5), (.13, 1.6), (.075, 26.0), (.16, 26.1), (.16, 26.3), (0, 26.45)], 6 if k.lod == 0 else 10, WHITE, 'steel'); k.keep(original('us-embassy'), {'flutter'})


def tate(k):
    B, D = (.50, .335, .27), (.44, .29, .235); k.col = B; mt = 'brick'; X0, X1, F, BB = -72.6, 91.6, -42.4, -1.; GL = (.62, .68, .70)
    # The river front: brick piers, tall window slots a cathedral's height, a stepped parapet.
    def slotted(a, b, y1, every, sill=4.6, top=29., w=2.0, avoid=(), split=True):
        L = math.dist(a, b); n = max(1, int(L//every)); st_ = (L-(n-1)*every)/2; o = nrm(a, b); d = ((b[0]-a[0])/L, (b[1]-a[1])/L); ops = [dict(c=st_+every*i, w=w, y=sill, h=top-sill, fill='win', rows=max(1, round((top-sill)/3.4)), cols=1, reveal=.8) for i in range(n) if not any(p <= a[0]+d[0]*(st_+every*i) <= q for p, q in avoid)]
        k.wall(a, b, .9, y1, ops, B, mt, tint=(.62, .60, .58), rcol=sh(B, .7)); k.run([a, b], [(.25, 0), (.25, .8), (0, 1.0)], sh(D, .8), mt, closed=False, cap=False)
        for p in ops:
            for g in (-1, 1):                                # the brick rolls that frame each slot
                for e, wd, pr in ((.18, .3, .16), (.62, .35, .34)):
                    u = p['c']+g*(w/2+e+wd/2); q = lambda t, z: (a[0]+d[0]*(u+t)+o[0]*z, a[1]+d[1]*(u+t)+o[1]*z); pl = [q(-wd/2, 0), q(-wd/2, pr), q(wd/2, pr), q(wd/2, 0)]
                    for i in range(3):
                        s0, s1 = pl[i], pl[i+1]; k.f([(s0[0], 1.0, s0[1]), (s0[0], top+1.6-e*.8, s0[1]), (s1[0], top+1.6-e*.8, s1[1]), (s1[0], 1.0, s1[1])], sh(B, 1.0-.05*(e > .3)), mt, ((o[0], 0, o[1]) if i == 1 else mul((d[0], 0, d[1]), -1 if i == 0 else 1)))
                    k.f([(x, top+1.6-e*.8, z) for x, z in pl], B, mt, (0, 1, 0))
                if k.lod == 0: break
        if k.lod:
            for i in range(n+1):
                u = min(L-.5, max(.5, st_+every*(i-.5))); q = lambda t, z: (a[0]+d[0]*(u+t)+o[0]*z, a[1]+d[1]*(u+t)+o[1]*z); m = lerp(a, b, u/L)
                if any(p-1 <= m[0] <= z+1 for p, z in avoid): continue
                pl = [q(-.65, 0), q(-.65, .5), q(.65, .5), q(.65, 0)]
                for j in range(3): s0, s1 = pl[j], pl[j+1]; k.f([(s0[0], 0, s0[1]), (s0[0], y1-1.4, s0[1]), (s1[0], y1-1.4, s1[1]), (s1[0], 0, s1[1])], B, mt, ((o[0], 0, o[1]) if j == 1 else mul((d[0], 0, d[1]), -1 if j == 0 else 1)))
                k.f([(x, y1-1.4, z) for x, z in pl], sh(B, 1.05), mt, (0, 1, 0))
        k.run([a, b], [(0, y1-1.0), (.22, y1-.9), (.22, y1-.45), (.1, y1-.4), (.1, y1), (-.6, y1), (-.6, y1-.9)], sh(B, .95), mt, closed=False)
    slotted((X0, F), (X1, F), 33.9, 7.2, avoid=((.5, 18.),)); slotted((X1, F), (X1, BB), 33.9, 7.0); slotted((X0, BB), (X0, F), 33.9, 7.0); slotted((X1, BB), (X1, 13), 26.8, 6.0, top=21.)
    slotted((60, 30.7), (-13.5, 30.7), 24.8, 7.0, 4.0, 19.0); k.wall((X1, 13), (60, 13), 0, 26.8, [], D, mt); k.wall((60, 13), (60, 30.7), 0, 24.8, [], D, mt); k.wall((X1, BB), (X0, BB), 26, 33.9, [], D, mt); k.wall((X0, 22), (X0, BB), 0, 30, [dict(c=11.5, w=11, y=.0, h=8.6, fill='glass')], B, mt, reveal=1.2); k.wall((60, 22), (X0, 22), 20, 30, [], D, mt); k.wall((60, BB), (60, 22), 20, 30, [], D, mt)
    k.flat(rect(X0, X1, F, BB), 33.1, 0x5c5953, 'roof'); k.flat(rect(60, X1, BB, 13), 26, 0x5c5953, 'roof'); k.flat(rect(-13.5, 60, 22, 30.7), 24, 0x5c5953, 'roof')
    for y0, d in ((33.1, 1.0),): k.box(-8, 26.4, 33.9, 36.2, F-.2, F+7, B, mt); k.run(rect(-8, 26.4, F-.2, F+7), [(0, 35.8), (.2, 35.9), (.2, 36.4), (-.5, 36.4)], sh(B, .95), mt)
    # The light beam: two storeys of pale glass the length of the roof.
    bx = rect(-60, 80, -36, -16)
    for a, b in zip(bx, bx[1:]+bx[:1]):
        L = math.dist(a, b); n = max(1, round(L/(20 if k.lod == 0 else 5 if k.lod == 1 else 2.5))); o = nrm(a, b)
        for i in range(n):
            p, q = lerp(a, b, i/n), lerp(a, b, (i+1)/n)
            for y0, y1 in ((33.6, 36.9), (37.3, 40.6)): glass(k, [(p[0], y0, p[1]), (p[0], y1, p[1]), (q[0], y1, q[1]), (q[0], y0, q[1])], t=k.rnd.uniform(.94, 1), look=(o[0], 0, o[1]))
            if k.lod: k.beam((p[0]+o[0]*.06, 33.1, p[1]+o[1]*.06), (p[0]+o[0]*.06, 41, p[1]+o[1]*.06), .12, .16, 0xd6dcda, 'glass', False, (o[0], 0, o[1]))
    for y0, y1, e in ((33.1, 33.6, .1), (36.9, 37.3, .2), (40.6, 41.05, .35)): k.run(bx, [(0, y0), (e, y0), (e, y1), (-1, y1)], 0xaab3b0, 'glass')
    k.flat(offset(bx, -.9), 41.0, 0xc3cbc8, 'glass')
    # The Turbine Hall's long roof light.
    k.flat(rect(X0, 60, BB, 22), 30, 0x5c5953, 'roof'); n = 1 if k.lod == 0 else 32
    for i in range(n):
        x0, x1 = -68.6+124.6*i/n, -68.6+124.6*(i+1)/n
        for g in (-1, 1): zc = 10.5; glass(k, [(x0+.1, 30.7, zc+g*8), (x0+.1, 34.2, zc), (x1-.1, 34.2, zc), (x1-.1, 30.7, zc+g*8)], t=.95, look=(0, 1, g)); 
        if k.lod: [k.beam((x0, 30.75, 10.5+g*8.05), (x0, 34.3, 10.5), .2, .2, 0x8b9190, 'glass', False) for g in (-1, 1)]
    k.run(rect(-68.8, 56.2, 2.3, 18.7), [(0, 30), (0, 30.75), (-.3, 30.75)], 0x787c7a, 'glass')
    for x, g in ((-68.6, -1), (56, 1)): k.f([(x, 30.7, 2.5), (x, 34.2, 10.5), (x, 30.7, 18.5)], 0x9aa09e, 'glass', (g, 0, 0))
    # The chimney, ninety-nine metres of brick.
    x0, x1, z0, z1 = 3.4, 15., -46.2, -34.6; c = 1.0; P = [(x0+c, z0), (x1-c, z0), (x1, z0+c), (x1, z1-c), (x1-c, z1), (x0+c, z1), (x0, z1-c), (x0, z0+c)]
    k.prism(P, 0, 90, B, mt, top=False); k.run(P, [(.5, 0), (.5, 5.6), (.25, 6.2), (0, 6.2)], sh(B, .95), mt)
    for i in range(4):
        with k.at((x0+x1)/2, 0, (z0+z1)/2, 90*i):
            h = (x1-x0)/2; ops = [dict(c=1.25+q*2.36, w=1.05, y=90.6, h=5.0, fill='dark', reveal=.9) for q in range(4)]
            k.wall((-h+c, -h), (h-c, -h), 90, 96.4, ops, B, mt); k.f([(h-c, 90, -h), (h-c, 96.4, -h), (h, 96.4, -h+c), (h, 90, -h+c)], B, mt)
            if k.lod:
                for x in (-3.55, -1.18, 1.18, 3.55): k.box(x-.42, x+.42, 6.2, 89.2, -h-.36, -h, sh(B, .97), mt); 
                for x in (-4.4, 4.4): k.box(x-.25, x+.25, 6.2, 90.2, -h-.2, -h, B, mt)
    k.run(P, [(0, 89.2), (.2, 89.3), (.2, 90.0), (0, 90.1)], sh(B, .95), mt); k.run(P, [(0, 96.3), (.3, 96.5), (.3, 97.1), (.5, 97.3), (.5, 98.7), (.4, 99), (-1, 99), (-1, 96)], sh(B, .97), mt); k.flat(offset(P, -.9), 96.2, 0x24211f, 'plain')
    for g, x in ((-1, .4), (1, 18.0)): k.box(x-1.6, x+1.6, 0, 3.6, F-.9, F, 0x2b2927, 'plain'); glass(k, [(x-1.35, .15, F-.92), (x-1.35, 3.2, F-.92), (x+1.35, 3.2, F-.92), (x+1.35, .15, F-.92)], t=.8, part='CLEAR', look=(0, 0, -1))
    # The Blavatnik Building: a folded, twisting pyramid of brick lattice, slashed by ribbons of glass.
    FT = [(-72.6, 22.0), (-13.5, 22.0), (-21.9, 47.5), (-34.0, 74.5), (-55.0, 66.0), (-71.0, 58.4)]; cx, cz = cen(FT); R = []
    for y, q, dg, lx, lz in ((0, 1, 0, 0, 0), (22, .86, 5, 1, -2.5), (44, .68, 10, 2, -5.5), (64.5, .5, 15, 3, -8)):
        c0, s0 = math.cos(math.radians(dg)), math.sin(math.radians(dg)); R.append([(cx+((x-cx)*c0-(z-cz)*s0)*q+lx, y, cz+((x-cx)*s0+(z-cz)*c0)*q+lz) for x, z in FT])
    at = lambda y: next([lerp(a[j], b[j], (y-a[0][1])/(b[0][1]-a[0][1])) for j in range(len(a))] for a, b in zip(R, R[1:]) if y <= b[0][1]+1e-6)
    bands = [(0, 4.6, 0), (4.6, 8.2, 1), (8.2, 21.0, 0), (21.0, 23.0, 1), (23.0, 39.6, 0), (39.6, 42.2, 1), (42.2, 56.6, 0), (56.6, 59.8, 1), (59.8, 64.5, 0)]
    for y0, y1, gl in bands:
        a, b = at(y0), at(y1); C = cen(a+b); n = len(a); A, Q = [], []
        for i in range(n):
            j = (i+1) % n; lk = sub(cen([a[i], a[j], b[i], b[j]]), C); lk = (lk[0], 0, lk[2]); L = math.dist(a[i], a[j]); q = lambda s, t, e=0.: add(lerp(lerp(a[i], a[j], s), lerp(b[i], b[j], s), t), mul(unit(lk), e))
            if gl:
                m = max(1, round(L/(12 if k.lod == 0 else 2.6)))
                for s in range(m): glass(k, [q(s/m, 0, -.5), q(s/m, 1, -.5), q((s+1)/m, 1, -.5), q((s+1)/m, 0, -.5)], t=k.rnd.uniform(.8, .95), part='CLEAR', look=lk)
                k.f([q(0, 0, -.5), q(1, 0, -.5), q(1, 0), q(0, 0)], D, mt, (0, 1, 0)); k.f([q(0, 1, -.5), q(1, 1, -.5), q(1, 1), q(0, 1)], D, mt, (0, -1, 0))
                if k.lod: [k.beam(q(s/m, 0, -.42), q(s/m, 1, -.42), .12, .16, 0x3a3634, 'plain', False, lk) for s in range(m+1)]
            else:
                k.f([q(0, 0), q(0, 1), q(1, 1), q(1, 0)], sh(B, .97), mt, lk)
                if k.lod:                                    # the lattice: courses of brick standing out in a diagonal weave
                    rows = max(1, round((y1-y0)/(1.6 if k.lod == 1 else .8))); m = max(2, round(L/(2.4 if k.lod == 1 else 1.6)))
                    for t in range(rows):
                        for s in range(m):
                            s0 = (s+.5*(t % 2)+.12)/m; s1 = min(s0+.62/m, .995)
                            if s0 > .98 or (s*5+t*3) % 7 == 0: continue
                            t0, t1 = (t+.16)/rows, (t+.72)/rows; p = [q(s0, t0, .13), q(s0, t1, .13), q(s1, t1, .13), q(s1, t0, .13)]; g = [q(s0, t0), q(s0, t1), q(s1, t1), q(s1, t0)]
                            k.f(p, B, mt, lk); k.f([g[0], g[3], p[3], p[0]], sh(D, .7), mt, (0, -1, 0)); k.f([g[0], p[0], p[1], g[1]], D, mt, sub(p[0], p[3])) if k.lod > 1 else None
    tp = at(64.5); k.f(tp, 0x5c5953, 'roof', (0, 1, 0)); C = cen(tp); I = [lerp(p, C, .05) for p in tp]
    for i in range(len(tp)):
        j = (i+1) % len(tp); U = (0, 1.3, 0); a, b, c_, d = tp[i], tp[j], I[j], I[i]; k.f([a, add(a, U), add(b, U), b], B, mt, sub(cen([a, b]), C)); k.f([add(a, U), add(d, U), add(c_, U), add(b, U)], sh(B, 1.05), mt, (0, 1, 0)); k.f([d, add(d, U), add(c_, U), c_], D, mt, sub(C, cen([a, b])))


def lights(board):
    def f(k):
        """The Circus's curved screen in its frame of dark metal: `board` the one the ride's pictures are shown on, else with adverts."""
        k.ao = .3; DK = 0x23262b; pl = [(5.9429, -1.2954), (3.1709, .0392), (.0386, .5613), (-3.6906, .4577), (-7.0921, -.5731), (-12.7206, -2.9853), (-18.318, -5.3842), (-23.1173, -7.3839), (-27.8193, -9.3847)]
        back = offset(pl, -.08, False); q = offset(pl, -.95, False)
        # A frame that stands proud of the screen all round, with a lip, a hood and a gantry under it.
        k.run(back, [(-.9, 7.5), (.42, 7.5), (.5, 7.58), (.5, 7.86), (.42, 7.94), (.02, 7.97), (.0, 8.02)], DK, 'casing', closed=False, back=-.95); k.run(back, [(0, 24.98), (.02, 25.03), (.55, 25.06), (.66, 25.16), (.66, 25.42), (.5, 25.5), (-.9, 25.5)], DK, 'casing', closed=False, back=-.95)
        k.run(q[::-1], [(0, 7.5), (0, 25.5)], 0x5b6067, 'plates', closed=False, cap=False)
        for i in range(len(back)-1):                         # dark behind the screen's own faces, so its joins stay shut
            a, b = back[i], back[i+1]; k.f([(a[0], 7.97, a[1]), (a[0], 25.03, a[1]), (b[0], 25.03, b[1]), (b[0], 7.97, b[1])], 0x0e0f11, 'plain', None, ao=False) if True else None
        for g, p, o in ((1, 0, 1), (-1, -1, -2)):
            a, b = pl[p], pl[o]; d = unit((a[0]-b[0], 0, a[1]-b[1])); n = nrm(pl[0], pl[1]) if g > 0 else nrm(pl[-2], pl[-1]); e = lambda u, v: (a[0]+d[0]*u+n[0]*v, a[1]+d[2]*u+n[1]*v)
            P = [e(.02, -.95), e(.02, .42), e(.4, .5), e(.5, .42), e(.5, -.95)]
            C = (cen(P)[0], 0, cen(P)[1])
            for s, t in zip(P, P[1:]+P[:1]): k.f([(s[0], 7.5, s[1]), (s[0], 25.5, s[1]), (t[0], 25.5, t[1]), (t[0], 7.5, t[1])], DK, 'casing', sub(((s[0]+t[0])/2, 0, (s[1]+t[1])/2), C))
            k.f([(x, 25.5, z) for x, z in P], DK, 'casing', (0, 1, 0)); k.f([(x, 7.5, z) for x, z in P], DK, 'casing', (0, -1, 0))
        if k.lod:
            for i in range(len(pl)-1):                       # brackets to the building, floodlight pods along the hood, a handrail
                a, b = q[i], q[i+1]; L = math.dist(a, b); n = nrm(pl[i], pl[i+1])
                for t in (.25, .75):
                    m = lerp(a, b, t)
                    for y in (9.5, 16.5, 23.5): k.beam((m[0], y, m[1]), (m[0]-n[0]*.55, y, m[1]-n[1]*.55), .22, .22, 0x4a4e54, 'casing')
                m = lerp(back[i], back[i+1], .5); c = (m[0]+n[0]*.62, m[1]+n[1]*.62); u = ((b[0]-a[0])/L, (b[1]-a[1])/L)
                for t in range(max(1, int(L/(1.4 if k.lod == 1 else .8)))): w = max(1, int(L/(1.4 if k.lod == 1 else .8))); m = lerp(back[i], back[i+1], (t+.5)/w); k.beam((m[0]+n[0]*.5-u[0]*.18, 7.44, m[1]+n[1]*.36-u[1]*.18), (m[0]+n[0]*.5+u[0]*.18, 7.44, m[1]+n[1]*.36+u[1]*.18), .16, .12, 0xb7bcc0, 'casing')
        if board: k.keep(original('piccadilly-lights-board'), {'screen', 'halo'}); return
        k.keep(original('piccadilly-lights'), {'halo'})
        # The table's version: adverts drawn on the curve, every one invented.
        s = [0]; [s.append(s[-1]+math.dist(a, b)) for a, b in zip(pl, pl[1:])]; W = s[-1]
        def at(u, y, e=.02):
            u = min(max(u, 0), W-1e-6); i = next(i for i in range(len(s)-1) if u <= s[i+1]); t = (u-s[i])/(s[i+1]-s[i]); n = nrm(pl[i], pl[i+1]); p = lerp(pl[i], pl[i+1], t); return (p[0]+n[0]*e, y, p[1]+n[1]*e)
        # The five panels' adverts are billboards/'s own brands (tools/billboard_art.swift), every one invented. x runs from the
        # viewer's left, so the lettering reads; e is how far a shape stands off the screen, a layer each.
        off = lambda e: offset(pl, .02+.05*e, False)
        def poly(P, col, e=1, mat='glow'):
            """A convex shape on the curve, cut where the screen bends so none of it sinks in."""
            lo, hi = min(p[0] for p in P), max(p[0] for p in P); C = [lo, *sorted(W-v for v in s if lo+1e-3 < W-v < hi-1e-3), hi]
            for c0, c1 in zip(C, C[1:]):
                Q = P
                for lim, g in ((c0, 1), (c1, -1)):
                    R = []
                    for p, q in zip(Q, Q[1:]+Q[:1]):
                        a, b = (p[0]-lim)*g, (q[0]-lim)*g
                        if a >= -1e-9: R.append(p)
                        if (a > 1e-9 and b < -1e-9) or (a < -1e-9 and b > 1e-9): t = a/(a-b); R.append((lim, p[1]+(q[1]-p[1])*t))
                    Q = R
                if len(Q) < 3: continue
                m = min(max(W-(c0+c1)/2, 0), W-1e-3); i = next(i for i in range(len(s)-1) if m <= s[i+1]); n = nrm(pl[i], pl[i+1]); a, b = off(e)[i:i+2]; L = s[i+1]-s[i]
                k.f([(a[0]+(b[0]-a[0])*t, y, a[1]+(b[1]-a[1])*t) for t, y in (((W-x-s[i])/L, y) for x, y in Q)], col, mat, (n[0], 0, n[1]), ao=False)
        rec = lambda x0, x1, y0, y1, col, e=1: poly([(x0, y0), (x0, y1), (x1, y1), (x1, y0)], col, e)
        disc = lambda x, y, r_, col, e=1, n=20: poly([(x+r_*math.cos(TAU*i/n), y+r_*math.sin(TAU*i/n)) for i in range(n)], col, e)
        def arc_(x, y, r_, t, a0, a1, col, e=1, n=14):
            for i in range(n):
                a, b = (math.radians(a0+(a1-a0)*(i+j)/n) for j in (0, 1)); poly([(x+q*math.cos(c), y+q*math.sin(c)) for q, c in ((r_, a), (r_, b), (r_-t, b), (r_-t, a))], col, e)
        say = lambda text, x, y, h, col, e=3, **q: [poly([(x+a, y+b) for a, b in p], col, e) for p in k.strokes(text, h, **q)]
        def ground(x0, x1, y0, y1, a, b, n=8, mat='glow'):
            n = n if k.lod else 4
            for i in range(n): q = lambda j: y0+(y1-y0)*j/n; poly([(x0, q(i)), (x0, q(i+1)), (x1, q(i+1)), (x1, q(i))], mix(a, b, (i+.5)/n), 0, mat)
        X1, X2, X3, X4 = W*.293, W*.298, W*.725, W*.73; WH = (.98, .97, .93); far = not k.lod
        # Pizza Velo: a slice on orange.
        ground(0, X1, 14.1, 25, 0xe8401c, 0xffae22); x, y = X1/2, 17.1
        poly([(x, y)]+[(x+6.6*math.cos(math.radians(a)), y+6.6*math.sin(math.radians(a))) for a in ((66, 78, 90, 102, 114) if k.lod else (66, 90, 114))], 0xffd982, 1); arc_(x, y, 7.1, .75, 65, 115, 0xc9772c, 2, 6 if k.lod else 2)
        for a, b in ((-.9, 4.9), (1.1, 5.2), (.2, 3.4), (-.05, 1.9)): disc(x+a, y+b, .52, 0xc4231c, 2, 14 if k.lod else 5)
        # Spokesmith Coffee: a steaming cup on brown.
        ground(0, X1, 8, 13.9, 0x35241c, 0x4a3226, 3); x = 2.0
        poly([(x-1.0, 11.5), (x+1.0, 11.5), (x+.72, 9.1), (x-.72, 9.1)], 0xf3e4c6, 1); arc_(x+.95, 10.6, .62, .22, -80, 80, 0xf3e4c6, 1, 8 if k.lod else 2)
        # Tailwind Travel: a white plane before the sun, over the hills.
        ground(X2, X3, 8, 25, 0x9ad6ff, 0x2f86e0, 12, 'glow-1.3'); D = X3-X2; x = X2+D*.70; y = 20.3; disc(x+1.5, y+1.2, 2.5, 0xffe07a, 1, 28 if k.lod else 8)
        for c, e, H in ((0x5f93b8, 1, (9.6, 11.4, 10.2, 12.2, 10.4, 11.6, 9.8)), (0x2f6a5a, 2, (9.4, 9.0, 10.3, 9.2, 9.9, 9.0, 10.4))):
            for i in range(6): poly([(X2+D*i/6, 8), (X2+D*i/6, H[i]), (X2+D*(i+1)/6, H[i+1]), (X2+D*(i+1)/6, 8)], c, e)
        R = math.radians(12); P = lambda *q: [(x+a*math.cos(R)-b*math.sin(R), y+a*math.sin(R)+b*math.cos(R)) for a, b in q]
        for q in ([(-2.9, .1), (-2.7, .3), (2.5, .33), (3.2, .05), (2.5, -.26), (-2.6, -.12)], [(.9, .2), (-.8, 2.7), (-1.35, 2.7), (-.45, .2)], [(.9, -.1), (-.8, -2.6), (-1.35, -2.6), (-.45, -.1)], [(-2.0, .2), (-2.9, 1.25), (-3.25, 1.25), (-2.75, .2)]): poly(P(*q), WH, 3)
        # Hotspot Mobile: a phone and its waves on violet.
        ground(X4, W, 16.6, 25, 0x1b0a3a, 0x2c1160, 4); x, y = W-2.1, 20.4
        for r_, c in ((2.35, 0xff3ea5), (1.95, 0x7a5cff)) if k.lod else (): arc_(x, y, r_, .2, 125, 235, c, 1)
        rec(x-1.15, x+1.15, 17.7, 23.4, 0x0b0b10, 2); rec(x-.98, x+.98, 18.1, 23.0, 0x8f7bff, 3)
        # Fizzwheel Cola: two cans on red.
        ground(X4, W, 8, 16.4, 0xb8101f, 0xe21e30, 4)
        for x in (W-3.35, W-1.35):
            poly([(x-.82, 9.5), (x-.82, 14.3), (x-.6, 14.6), (x+.6, 14.6), (x+.82, 14.3), (x+.82, 9.5), (x+.6, 9.2), (x-.6, 9.2)], WH, 1); rec(x-.82, x+.82, 11.2, 12.7, 0xd0182a, 2)
            if k.lod: arc_(x, 11.95, .5, .13, 0, 360, WH, 3, 16); rec(x-.6, x+.6, 14.6, 14.72, 0xb9bcc0, 2)
        if k.lod:
            say('PIZZA VELO', X1/2, 15.0, 1.15, WH); say('SPOKESMITH', 7.0, 10.9, .72, 0xf3e4c6); say('COFFEE', 7.0, 9.35, 1.0, 0xf0a64a)
            for i in range(3):                               # steam
                for j in range(5): a, b = ((q, .13*math.sin(q*1.5+.6)) for q in (j, j+1)); u = 1.45+.5*i; poly([(u+a[1]-.07, 11.75+a[0]*.27), (u+b[1]-.07, 11.75+b[0]*.27), (u+b[1]+.07, 11.75+b[0]*.27), (u+a[1]+.07, 11.75+a[0]*.27)], 0xe8c08a, 1)
            say('TAILWIND', X2+D*.5, 14.1, 1.85, WH, bold=.2); say('TRAVEL', X2+D*.5, 12.35, 1.2, 0x123a78, w=1.0)
            say('HOTSPOT', X4+2.62, 20.6, .84, WH, bold=.21); say('MOBILE', X4+2.62, 19.35, .7, 0xff7cc4)
            for i in range(3):
                for j in range(4): rec(W-2.9+.57*i, W-2.9+.57*i+.42, 18.9+.75*j, 18.9+.75*j+.42, (0xffffff, 0xffd23a, 0x35d0a0, 0xff6aa8)[(i+j*2) % 4], 4)
            say('FIZZWHEEL', X4+2.7, 12.3, .62, WH, bold=.2); say('COLA', X4+2.75, 10.5, 1.35, WH, bold=.22)
    return f


ALL = {'the-shard': (shard, 'The Shard'), 'the-gherkin-30-st-mary-axe': (gherkin, 'The Gherkin (30 St Mary Axe)'), 'the-walkie-talkie-20-fenchurch-street': (walkie, 'The Walkie-Talkie (20 Fenchurch Street)'),
       'us-embassy': (embassy, 'US Embassy'), 'tate-modern': (tate, 'Tate Modern'), 'piccadilly-lights-board': (lights(True), 'Piccadilly Circus\'s screens, with the screen (material `screen`) the map\'s pictures are shown on', {'lods': (0, 1)}), 'piccadilly-lights': (lights(False), 'Piccadilly Lights, for the map\'s table', {'lods': (0, 1)})}
