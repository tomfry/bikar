"""London's palaces and halls: the Royal Albert Hall, the Royal Courts of Justice, the Royal Exchange, Somerset House, the Tower."""
from london_2_kit import *
from london_2_churches import pil, col_, buttress, rose, YAW, LEAD, SLATE, GOLD
import london_2_statues as st
Z2 = ({}, dict(yaw=180, mx=True)); X2 = ({}, dict(mx=True))


def albert(k):
    """A great oval of red brick and buff terracotta under a shallow dome of glass and iron, a porch on each side."""
    T = k.col = (.80, .70, .52); BR = (.62, .33, .25); hi = k.lod; n = 28 if hi == 0 else 56; E = lambda rx, rz, m=n: ring(0, 0, rx, rz, m, PI/m); bm = 'brickwork'
    base = E(36.4, 42.4)
    k.run(base, [(.6, -.5), (.6, .8), (.25, 1.0), (.1, 1.0)], sh(T, .85), 'portland')
    def bays(p, y0, y1, op, col, mat, f=None):
        for i, (a, b) in enumerate(zip(p, p[1:]+p[:1])):
            L = math.dist(a, b); k.wall(a, b, y0, y1, [dict(o, c=L/2) for o in op(i)], col, mat, rcol=sh(T, .8))
            if f: f(a, b, L, i)
    win = lambda w, y, h, hd='round', **q: dict(dict(w=w, y=y, h=h, head=hd, fill='win', rows=2, cols=1, trim=.3, proud=.14, reveal=.45, tcol=T, rmat='carved'), **q)
    bays(offset(base, .1), .9, 5.0, lambda i: [win(1.7, 1.3, 2.0, 'round', rows=1, trim=.35)], T, 'portland')
    k.run(base, [(.1, 4.8), (.5, 5.1), (.5, 5.5), (0, 5.7)], T, 'carved')
    pl = lambda y, h, w, d: (lambda a, b, L, i: pil(k, a, b, 0, y, h, w, d, T if i % 2 else BR) if hi else None)
    bays(base, 5.4, 12.2, lambda i: [win(1.8, 6.4, 3.4, sill=.25, key=.35)], BR, bm)
    k.run(base, [(0, 12.0), (.35, 12.2), (.35, 12.7), (0, 12.8)], T, 'carved')
    bays(base, 12.6, 19.4, lambda i: [win(1.8, 13.7, 3.2, sill=.25, hood='tri' if i % 2 else 'arc', hoodh=.35, hoodd=.25, consoles=False, frieze=.1)], BR, bm)
    if hi:
        for i, (a, b) in enumerate(zip(base, base[1:]+base[:1])):    # terracotta strips between the bays, one order over the other
            o = nrm(base[i-1], b); s_ = (-o[1], o[0])
            for y0, y1, e in ((5.6, 12.0, .3), (12.7, 19.3, .3)):
                P = [(a[0]-s_[0]*.42, a[1]-s_[1]*.42), (a[0]-s_[0]*.42+o[0]*e, a[1]-s_[1]*.42+o[1]*e), (a[0]+s_[0]*.42+o[0]*e, a[1]+s_[1]*.42+o[1]*e), (a[0]+s_[0]*.42, a[1]+s_[1]*.42)]
                for j in range(3): p, q = P[j], P[j+1]; k.f([(p[0], y0, p[1]), (p[0], y1, p[1]), (q[0], y1, q[1]), (q[0], y0, q[1])], T, 'carved', (o[0], 0, o[1]) if j == 1 else (s_[0]*(j-1), 0, s_[1]*(j-1)))
    # The great cornice and the balcony over it, on its brackets.
    k.run(base, [(0, 19.2), (.3, 19.3), (.3, 20.2), (.5, 20.4), (.5, 20.8), (1.5, 21.5), (1.5, 22.0), (1.7, 22.1), (1.7, 22.5), (-1.6, 22.6)], T, 'carved')
    if hi:
        r = offset(base, .5)
        for i in range(n):
            for t in (.25, .75): p = lerp(r[i], r[(i+1) % n], t); o = nrm(r[i], r[(i+1) % n]); k.beam((p[0]-o[0]*.1, 20.95, p[1]-o[1]*.1), (p[0]+o[0]*.95, 21.35, p[1]+o[1]*.95), .28, .5, T, 'carved', False)
    k.balustrade(offset(base, 1.45), 22.5, 1.1, T, gap=.8, pier=9, t=.28, plain=True)
    # The frieze: a mosaic of the arts and sciences, buff figures on chocolate, right round the drum.
    dr = E(34.0, 40.0); k.run(dr, [(0, 22.4), (0, 23.4), (.25, 23.5), (.25, 23.8), (0, 23.9)], BR, bm); k.run(dr, [(.02, 23.9), (.02, 26.0)], (.36, .20, .155), 'carved'); k.run(dr, [(0, 26.0), (.3, 26.1), (.3, 26.5), (0, 26.6)], T, 'carved')
    if hi:
        rn = k.rnd
        for i in range(n):
            a, b = dr[i], dr[(i+1) % n]; o = nrm(a, b); m = 3 if k.q < 2 else 5
            for j in range(m):
                t = (j+.5+rn.uniform(-.2, .2))/m; p = lerp(a, b, t); c = mix((.84, .74, .56), (.66, .50, .36), rn.random()*.6); h = rn.uniform(1.45, 1.8)
                with k.at(p[0]+o[0]*.05, 24.0, p[1]+o[1]*.05, YAW(*o), h): g = rn.choice((-1, 1)); lean = rn.uniform(-.05, .05); k.f([(-.2, 0, 0), (-.13+lean, .55, 0), (-.17+lean, .8, 0), (.17+lean, .8, 0), (.13+lean, .55, 0), (.22, 0, 0)], c, 'carved', (0, 0, -1), ao=False); k.f([(lean+.075*math.cos(TAU*q/6), .91+.095*math.sin(TAU*q/6), 0) for q in range(6)], c, 'carved', (0, 0, -1), ao=False); k.f([(g*.14+lean, .78, 0), (g*.38, .62+.3*rn.random(), 0), (g*.36, .52, 0), (g*.13+lean, .62, 0)], c, 'carved', (0, 0, -1), ao=False)
    k.run(dr, [(0, 26.5), (0, 28.6)], BR, bm)
    k.run(dr, [(0, 28.5), (.3, 28.7), (.8, 29.2), (.8, 29.8), (-.5, 29.9)], T, 'carved'); k.balustrade(offset(dr, .4), 29.8, 1.1, T, gap=.85, pier=9, t=.28, plain=True)
    if hi:
        for i in range(0, n, 2): x, z = offset(dr, .4)[i]; k.lathe(x, z, [(.2, 30.9), (.32, 31.3), (.12, 31.7), (0, 32)], 6, T, 'carved')
    # The dome: glazed between iron ribs, rising from a gutter to its lantern.
    N = 28 if hi == 0 else 56 if k.lod == 1 else 72; V = 3 if hi == 0 else 7 if k.lod == 1 else 9; IR = (.62, .67, .69)
    k.run(dr, [(-.5, 29.9), (-1.6, 29.95), (-1.6, 31.0), (-2.0, 31.1)], LEAD, 'lead-roof')
    pt = lambda i, j, e=0.: (lambda a, t: ((32.0*(1-t)+3.0*t)*math.cos(a), 31.0+10.2*math.sin(PI/2*t**.86)*1.0+e, (38.0*(1-t)+3.4*t)*math.sin(a)))(TAU*(i+.5)/N, j/V)
    for j in range(V):
        for i in range(N):
            q = [pt(i, j), pt(i, j+1), pt(i+1, j+1), pt(i+1, j)]; lk = (cen(q)[0], 30, cen(q)[2]); solid = j in (0, V-1); c = sh((.60, .655, .68), k.rnd.uniform(.95, 1.04))
            if solid or hi == 0: k.f(q, c, 'lead-roof', lk)
            else: k.pane(q, [(0, 1), (0, 0), (1, 0), (1, 1)], (1, 1, 1), 'CLEAR', lk)
            if hi: k.beam(pt(i, j, .1), pt(i, j+1, .1), .34 if i % 2 == 0 else .18, .3, IR, 'lead-roof', False); 
            if hi and j: k.beam(pt(i, j, .08), pt(i+1, j, .08), .16, .2, IR, 'lead-roof', False)
    k.run(ring(0, 0, 3.0, 3.4, 16), [(.5, 40.9), (.5, 41.4), (.1, 41.5), (.1, 42.3), (.35, 42.4), (.35, 42.6), (-1.2, 43.2)], IR, 'lead-roof'); k.flat(ring(0, 0, 1.8, 2.2, 16), 43.2, IR, 'lead-roof')
    k.lathe(0, 0, [(.5, 43.2), (.3, 43.5), (0, 43.7)], 8, IR, 'lead-roof')
    # The porches on the four sides: carriage arches, a balcony over them.
    for yaw, r0, d, w in ((0, 42.4, 8.0, 17), (180, 42.4, 8.0, 17), (90, 36.4, 8.4, 17), (270, 36.4, 8.4, 17)):
        with k.at(0, 0, 0, yaw):
            zf = -(r0+d); zb = -(r0-3.4); h = w/2
            arch = lambda c, ww=3.6: dict(c=c, w=ww, y=0, h=4.2, head='round', fill='glass' if yaw == 180 else 'dark', dark=0x2a211b, trim=.45, proud=.2, key=.5, reveal=1.1, tcol=T, rmat='carved')
            k.wall((-h, zf), (h, zf), -.5, 8.6, [arch(2.9), arch(8.5), arch(14.1)], BR, bm, rcol=sh(T, .8)); D = zb-zf
            k.wall((h, zf), (h, zb), -.5, 8.6, [arch(3.2, 3.4)], BR, bm, rcol=sh(T, .8)); k.wall((-h, zb), (-h, zf), -.5, 8.6, [arch(D-3.2, 3.4)], BR, bm, rcol=sh(T, .8))
            p = rect(-h, h, zf, zb); U = [(-h, zb), (-h, zf), (h, zf), (h, zb)]
            for u in (.55, 5.7, 11.3, 16.45): pil(k, (-h, zf), (h, zf), u, 0, 7.4, .75, .3, T)
            k.run(U, [(0, 7.3), (.25, 7.4), (.25, 8.0), (.7, 8.4), (.7, 8.8), (-.3, 8.85)], T, 'carved', closed=False); k.flat(offset(p, -.2), 8.7, (.5, .48, .45), 'lead-roof'); k.balustrade(offset(U, .3, False), 8.8, 1.1, T, False, .6, 5.6, .28)
            if yaw == 180 and hi: [k.box(-h, h, -.5, .15*(4-i)-.0, zf-.35*(i+1), zf-.35*i, sh(T, .85), 'carved', 'bs') for i in range(3)]


def courts(k):
    """Street's Gothic front on the Strand: a gabled great hall with a fleche, stair turrets, long pointed windows, a clock tower."""
    C = k.col = (.835, .80, .715); hi = k.lod; RED = (.60, .36, .27); G = (.66, .68, .72); n1 = 2
    win = lambda c, w, y, h, n=2, **q: dict(dict(c=c, w=w, y=y, h=h, head='point', fill='glass', lights=n, mullion=.14, trim=.26, proud=.12, reveal=.55, tint=G, sill=.18), **q)
    sq = lambda c, w, y, h, n=2, **q: dict(dict(c=c, w=w, y=y, h=h, head='seg', rise=.25, fill='win', rows=2, cols=n, trim=.24, proud=.1, reveal=.5, sill=.18), **q)
    def front(a, b, y1, floors, bay, but=True, skip=()):
        L = math.dist(a, b); n = max(1, round(L/bay)); w = L/n; y = -1.; o = nrm(a, b)
        for i, (yt, f) in enumerate(floors): k.wall(a, b, y, yt, [f(w*(j+.5)) for j in range(n)], C, rcol=sh(C, .8)); y = yt; (k.run([a, b], [(0, yt-.35), (.28, yt-.15), (.28, yt+.12), (0, yt+.3)], sh(C, 1.03), 'carved', closed=False, cap=False) if i < len(floors)-1 else None)
        k.run([a, b], [(.3, -1), (.3, .9), (0, 1.2)], sh(C, .9), closed=False, cap=False); k.run([a, b], [(0, y1-.9), (.35, y1-.6), (.35, y1-.1), (0, y1)], C, 'carved', closed=False, cap=False)
        k.balustrade([a, b], y1, 1.2, C, False, .55, w, .3)
        if but:
            for j in range(n+1): p = lerp(a, b, min(max(j/n, .5/L), 1-.5/L)); buttress(k, p[0], p[1], o[0], o[1], .9, [(8, 1.3), (15, .9)], C); k.pinnacle(p[0]+o[0]*.2, p[1]+o[1]*.2, y1, 4.4, .85, C, k.lod > 1)
    def turret(x, z, r, y1, cone, col=SLATE, slits=True):
        k.lathe(x, z, [(r*1.12, -1), (r*1.12, 1.6), (r, 2), (r, y1-1.0), (r*1.16, y1-.4), (r*1.16, y1)], 8, C, 'portland'); k.lathe(x, z, [(r*1.22, y1), (r*.92, y1+cone*.18), (.12, y1+cone)], 8, col, 'slate-roof'); k.lathe(x, z, [(.1, y1+cone-.3), (.3, y1+cone+.2), (.05, y1+cone+.7), (0, y1+cone+1.6)], 6, GOLD, 'plain')
        if hi:
            ap = r*math.cos(PI/8)+.02
            for i in range(8):
                with k.at(x, 0, z, 45*i): [k.f([(-.3, y, -ap), (-.3, y+2.6, -ap), (0, y+3.2, -ap), (.3, y+2.6, -ap), (.3, y, -ap)], 0x2c3036, 'plain', (0, 0, -1)) for y in ([y1-5.6]+([8+6*((i*3) % 3)] if i % 2 else []))]
    def gable(a, b, y, rise, back, wi=None):
        k.pediment(a, b, y, rise, .35, back, C, rake=.4, roof='slate-roof', rcol=SLATE); m = lerp(a, b, .5); o = nrm(a, b)
        k.pinnacle(m[0], m[1], y+rise, 2.6, .6, C, False) if hi else None
        if wi and hi:
            with k.at(m[0]+o[0]*.02, y+rise*.36, m[1]+o[1]*.02, YAW(*o)): rose(k, wi, 8, C, (.26, .30, .38))
    F3 = [(8, lambda c: win(c, 2.7, 2.4, 3.2, 2)), (14.6, lambda c: win(c, 2.9, 9.4, 2.6, 3)), (21, lambda c: sq(c, 2.4, 15.8, 2.9))]
    # The Strand range, either side of the hall.
    with k.at(0): pass
    for x0, x1 in ((-52, -12), (12, 52)): front((x0, -30), (x1, -30), 21, F3, 5.0)
    front((70, -30), (70, -10), 21, F3, 5.0); front((-70, -10), (-70, -30), 21, F3, 5.0); front((-70, -30), (-68, -30), 21, F3, 2, False); front((68, -30), (70, -30), 21, F3, 2, False); k.wall((70, -10), (-70, -10), -1, 21, [], C)
    k.hip(-69.6, 69.6, -29.6, -10, 21, 8.6, 5, 'x', SLATE, 'slate-roof', C)
    if hi:                                                   # dormers along the roof, stacks behind them
        for g in (-1, 1):
            for i in range(5):
                x = g*(16.5+7.2*i); 
                with k.at(x, 21, -28.3): k.box(-1.1, 1.1, 0, 3.0, 0, 3.4, C, 'portland', 'bs'); k.pane([(-.75, .7, -.02), (-.75, 2.6, -.02), (.75, 2.6, -.02), (.75, .7, -.02)], [(0, 1), (0, 0), (1, 0), (1, 1)], look=(0, 0, -1)); k.pediment((-1.1, 0), (1.1, 0), 3.0, 1.7, .2, 4.4, C, rake=.22, roof='slate-roof', rcol=SLATE)
            for x in (20, 34, 47): k.box(g*x-1.3, g*x+1.3, 24, 32.2, -19.2, -17.8, RED, 'brickwork', 'b'); k.box(g*x-1.45, g*x+1.45, 32.2, 32.7, -19.35, -17.65, C, 'carved', ''); [k.lathe(g*x+q, -18.5, [(.28, 32.7), (.2, 33.7)], 6, 0xa8694a, 'plain', cap=True) for q in (-.8, 0, .8)]
    # The middle: the great arched door under its gable, the hall's high roof behind.
    k.wall((-8, -31.4), (8, -31.4), -1, 25.5, [dict(c=8, w=6.2, y=0, h=7.4, head='point', fill='dark', dark=0x2c221a, trim=1.1, proud=.6, reveal=2.6, rcol=sh(C, .8)), ], C)
    with k.at(0, 0, -31.44): 
        if hi: [k.bar((g*x, 0, -.6), (g*x, 7.4, -.6), .16, 6, C, 'carved') for x in (3.5, 4.0) for g in (-1, 1)]
        for i in range(5): x = -5.6+2.8*i; k.f([(x-.8, 15.4, -.03), (x-.8, 20.4, -.03), (x, 21.8, -.03), (x+.8, 20.4, -.03), (x+.8, 15.4, -.03)], (.13, .15, .19), 'plain', (0, 0, -1)); [k.bar((x+g*.95, 15.1, -.12), (x+g*.95, 20.6, -.12), .13, 5, C, 'carved') for g in ((-1, 1) if hi else ())]; ([k.bar((x+g*.95, 20.6, -.12), (x, 22.2, -.12), .15, 5, C, 'carved') for g in (-1, 1)], k.box(x-.06, x+.06, 15.4, 21.4, -.14, 0, C, 'carved')) if hi else None
        for i in range(11 if hi else 0): x = -6.5+1.3*i; k.box(x-.5, x+.5, 13.4, 14.5, -.06, 0, sh(C, .75), 'carved')
        for y in (13.1, 14.7, 23.0): k.box(-8, 8, y, y+.3, -.35, 0, C, 'carved', '')
    for g in (-1, 1): a, b = ((8, -31.4), (8, -29)) if g > 0 else ((-8, -29), (-8, -31.4)); k.wall(a, b, -1, 25.5, [], C)
    gable((-8, -31.4), (8, -31.4), 25.5, 8.2, 4, 1.6)
    for g in (-1, 1): turret(g*9.4, -30.2, 3.0, 35, 9.4)
    k.box(-13, 13, 18, 29, -10.2, 30, C, 'portland', 'bt'); k.wall((13, 30), (-13, 30), -1, 29, [win(13, 9, 8, 10, 5)], C); k.hip(-13.2, 13.2, -29.8, 30, 29, 12.2, 0, 'z', SLATE, 'slate-roof', C)
    k.wall((-13, -10.3), (-13, -29.8), 20, 29, [], C); k.wall((13, -29.8), (13, -10.3), 20, 29, [], C); k.f([(-13, 20, -29.8), (-13, 29, -29.8), (13, 29, -29.8), (13, 20, -29.8)], C, 'portland', (0, 0, -1)); gable((-13, -29.8), (13, -29.8), 29, 12, 1.5, 0)
    for g in (-1, 1):
        a, b = ((13, -10), (13, 30)) if g > 0 else ((-13, 30), (-13, -10)); k.wall(a, b, 18, 28.9, [win(5*(i+.5), 2.4, 21.5, 3.6, 2) for i in range(8)], C); k.balustrade([a, b], 28.9, 1.1, C, False, .7, 5, .3)
        for i in range(9 if hi else 0): p = lerp(a, b, i/8); k.pinnacle(p[0], p[1], 28.9, 4.6, .9, C, False)
    # The fleche.
    with k.at(0, 0, 10):
        k.lathe(0, 0, [(2.2, 38), (2.2, 42.4), (2.5, 42.6), (2.5, 43)], 8, SLATE, 'slate-roof')
        for i in range(8):
            with k.at(0, 43, 0, 45*i+22.5): k.bar((0, 0, -2.0), (0, 5.4, -1.9), .16, 6, LEAD, 'lead-roof'); k.f([(-.8, 5.0, -1.85), (0, 7.4, -1.85), (.8, 5.0, -1.85)], LEAD, 'lead-roof', (0, 0, -1)) if hi else None
        k.lathe(0, 0, [(1.2, 43), (1.2, 48.4)], 8, 0x2c3036, 'plain'); k.lathe(0, 0, [(2.2, 48.2), (2.1, 48.8), (1.2, 53.5), (.12, 69)], 8, SLATE, 'slate-roof'); k.lathe(0, 0, [(.1, 68.6), (.35, 69.2), (.08, 69.6), (.05, 71)], 6, GOLD, 'plain')
    # The clock tower at the east end (the viewer's right), its great clock hung out over the street.
    p = rect(-68, -56, -31, -18.8)
    for i, (a, b) in enumerate(zip(p, p[1:]+p[:1])):
        k.wall(a, b, -1, 30, [win(math.dist(a, b)/2, 3.4, y, 3.6, 3) for y in ((2.5, 11.5, 21))[:3]][:1] if i == 0 else [], C); 
        if i == 0 and hi:
            for y in (10.4, 19.6): k.pane([(-63.7, y, -31.03), (-63.7, y+5, -31.03), (-60.3, y+5, -31.03), (-60.3, y, -31.03)], [(0, 1), (0, 0), (1, 0), (1, 1)], G, 'CLEAR', (0, 0, -1)); [k.box(x-.1, x+.1, y, y+5, -31.2, -31, C, 'carved') for x in (-63.8, -62.6, -61.4, -60.2)]; k.pediment((-64.1, -31.05), (-59.9, -31.05), y+5, 1.7, .25, .2, C, rake=.3)
        k.wall(a, b, 30, 46, [win(math.dist(a, b)/2+d, 1.9, 32.6, 8.2, 2, fill='dark', dark=0x2a2824) for d in (-2.6, 0, 2.6)], C)
        with k.at(*[(lambda m: (m[0], 0, m[1]))(lerp(a, b, .5))][0], YAW(*nrm(a, b))): [k.box(-6, 6, y, y+.5, -.4, 0, C, 'carved', 'ew') for y in (9, 18.6, 29.6, 45.6)]
    for x in (-68, -56):
        for z in (-31, -18.8): k.lathe(x, z, [(1.5, -1), (1.4, 2), (1.35, 46), (1.6, 46.5), (1.6, 47)], 8, C, 'portland'); k.pinnacle(x, z, 47, 8.4, 1.9, C)
    k.crenels(offset(p, .2), 46.1, 1.2, 1, .7, .4, C); k.hip(-67.4, -56.6, -30.4, -19.4, 46.2, 9.6, 3.6, 'x', SLATE, 'slate-roof')
    for yaw, x, z in ((90, 0, 0), (270, 0, 0)):
        with k.at(-62, 37.2, -33.6, yaw): k.clock(0, 0, -1.95, 1.9, 0, face=(.95, .93, .86), hand=0x15161a, rim=GOLD, glow='glow')
    k.box(-63.9, -60.1, 35.0, 39.4, -35.5, -31.7, C, 'carved', ''); k.hip(-64.1, -59.9, -35.7, -31.4, 39.4, 2.6, 1.9, 'z', SLATE, 'slate-roof'); [k.beam((x, 35, -35.2), (x, 31.6, -31), .3, .4, C, 'carved') for x in (-63.4, -60.6)]
    with k.at(-62, 37.2, -35.5, 0): k.clock(0, 0, 0, 1.75, 0, face=(.95, .93, .86), hand=0x15161a, rim=GOLD, glow='glow')
    # The west pavilion, a steep slated roof between turrets.
    p = rect(52, 68, -31, -17)
    for i, (a, b) in enumerate(zip(p, p[1:]+p[:1])): L = math.dist(a, b); k.wall(a, b, -1, 27, [win(L/2+d, 2.6, 23-4.6, 4.2, 2) for d in (-3.6, 0, 3.6)] if i != 2 else [], C)
    if hi: [k.pane([(x-1.2, y, -31.03), (x-1.2, y+4, -31.03), (x+1.2, y+4, -31.03), (x+1.2, y, -31.03)], [(0, 1), (0, 0), (1, 0), (1, 1)], G, look=(0, 0, -1)) or [k.box(q-.12, q+.12, y-.2, y+4.3, -31.2, -31, C, 'carved') for q in (x-1.3, x+1.3)] or k.box(x-1.5, x+1.5, y+4.1, y+4.5, -31.3, -31, C, 'carved') for x in (56.4, 60, 63.6) for y in (3, 10.6)]
    k.cornice(p, 26.4, .9, .5, C, 'carved'); k.balustrade(p, 27.2, 1.1, C, True, .6, 4, .3); k.hip(52.4, 67.6, -30.6, -17.4, 27.2, 9.4, 5, 'x', SLATE, 'slate-roof'); turret(52.4, -31, 1.5, 28, 7); turret(67.6, -31, 1.5, 28, 7)
    # The courts behind, two blocks either side of the hall.
    B2 = [(9.4, lambda c: win(c, 2.6, 3, 3.6, 2)), (19, lambda c: win(c, 2.6, 11.6, 4, 2))]
    for x0, x1 in ((-69, -20.6), (20.6, 69)): front((x1, 0), (x1, 30), 19, B2, 6, False); front((x1, 30), (x0, 30), 19, B2, 6, False); front((x0, 30), (x0, 0), 19, B2, 6, False); k.wall((x0, 0), (x1, 0), -1, 19, [], C); k.hip(x0+.3, x1-.3, .3, 29.7, 19, 7, 8, 'x', SLATE, 'slate-roof')


def exchange(k):
    """Tite's Royal Exchange: a temple front on Bank junction, an arcade of shops round it, a campanile behind."""
    C = k.col = (.855, .83, .765); hi = k.lod; CY = 17.35; AT = 21.6
    plan = [(-18.4, -35), (18, -35), (26.4, 29.5), (26.2, 32), (24.9, 34.6), (22.6, 36.6), (19.6, 37.6), (-20.2, 37.2), (-23, 36.2), (-25.2, 34.2), (-26.3, 31.5), (-26.3, 28.5)]
    for i, (a, b) in enumerate(zip(plan, plan[1:]+plan[:1])):
        L = math.dist(a, b); n = max(1, round(L/4.7)); w = L/n
        if i == 0: continue
        k.wall(a, b, -.6, 6.2, [dict(c=w*(j+.5), w=min(3.0, w*.66), y=.35, h=3.5, head='round', fill='glass', trim=.4, proud=.15, key=.45, reveal=.6, lights=1) for j in range(n)] if L > 2 else [], sh(C, .95), rcol=sh(C, .8))
        k.wall(a, b, 6.2, CY, [dict(c=w*(j+.5), w=min(1.9, w*.45), y=7.5, h=3.6, head='flat' if j % 2 else 'round', fill='win', rows=2, cols=1, trim=.3, proud=.14, hood='tri' if j % 2 else None, hoodh=.4, sill=.22, reveal=.4) for j in range(n)], C, rcol=sh(C, .8))
        if hi:
            o = nrm(a, b)
            for j in range(n):
                c = lerp(a, b, (j+.5)/n)
                with k.at(c[0]+o[0]*.02, 0, c[1]+o[1]*.02, YAW(*o)): k.pane([(-.7, 14.3, 0), (-.7, 16.0, 0), (.7, 16.0, 0), (.7, 14.3, 0)], [(0, 1), (0, 0), (1, 0), (1, 1)], look=(0, 0, -1)); [k.box(g*.85-.14, g*.85+.14, 14.0, 16.3, -.12, .1, C, 'carved') for g in (-1, 1)]; k.box(-1, 1, 16.05, 16.3, -.14, .1, C, 'carved', ''); (k.box(-1.5, 1.5, 3.75, 3.95, .35, .5, 0x2b2620, 'plain', ''), [k.box(q-.05, q+.05, .3, 5.2, .42, .55, 0x2b2620, 'plain') for q in (-.75, 0, .75)]) if L > 2 else None
        for j in range(n+(1 if L > 10 else 0)): pil(k, a, b, min(max(w*j, .55), L-.55), 6.4, CY-6.4, .95, .3, C)
    k.wall((-18.4, -35), (18, -35), -.6, CY, [dict(c=18.4, w=3.6, y=2.5, h=6.2, head='round', fill='dark', dark=0x35271c, trim=.5, proud=.25, key=.6)]+[dict(c=18.4+g*q, w=2.4, y=3.2, h=4.6, head='round', fill='win', rows=2, cols=2, trim=.35, proud=.15, key=.4) for g in (-1, 1) for q in (6.4, 12.4)], C)
    k.run(plan, [(.3, -.6), (.3, .3), (0, .4)], sh(C, .85)); k.run(plan, [(0, 5.9), (.35, 6.05), (.35, 6.35), (0, 6.45)], C, 'carved'); k.run(plan, [(.3, CY-.02), (.3, CY+.9), (0, CY+.9)], C, 'carved'); k.cornice(plan, CY+.8, 1.3, .95, sh(C, 1.03), dentil=1.2)
    k.run(plan, [(-.4, CY+2), (-.4, AT-1.2)], C); k.balustrade(offset(plan, -.6), CY+2.1, AT-CY-2.1, C, gap=.9, pier=4.7, t=.4); k.flat(offset(plan, -.7), 20.6, LEAD, 'lead-roof')
    # The court's glazed barrel.
    k.box(-13, 13, 20.6, 22.2, -24, 22, C, 'portland', 'bt'); m = 4 if hi == 0 else 8; L = 1 if hi == 0 else 20
    P = lambda j: (12.4*math.cos(PI-PI*j/m), 22.2+4.9*math.sin(PI*j/m))
    for i in range(L):
        z0, z1 = -23.4+45*i/L, -23.4+45*(i+1)/L
        for j in range(m):
            (x0, y0), (x1, y1) = P(j), P(j+1); k.pane([(x0, y0, z1), (x1, y1, z1), (x1, y1, z0), (x0, y0, z0)], [(0, 1), (0, 0), (1, 0), (1, 1)], (.98, .98, .98), 'CLEAR', (x0+x1, 6, 0))
            if hi: k.beam((x0, y0+.06, z0), (x1, y1+.06, z0), .16, .18, 0xe4e6e4, 'lead-roof', False); 
            if hi and i == 0 and j: k.beam((x0, y0+.06, -23.4), (x0, y0+.06, 21.6), .14, .16, 0xe4e6e4, 'lead-roof', False)
    for z, g in ((-23.4, -1), (21.6, 1)): k.f([(P(j)[0], P(j)[1], z) for j in range(m+1)], C, 'carved', (0, 0, g))
    # The portico: eight great columns on the steps, Commerce and her merchants in the pediment.
    zc = -42.2; cs = [-15.05+4.3*i for i in range(8)]; ns = 12 if hi else 4
    for i in range(ns): e = 1.5-1.5*i/ns; k.box(-17.4-e, 17.4+e, 2.3*i/ns-(.6 if i == 0 else 0), 2.3*(i+1)/ns, -43.6-e, -35, sh(C, .88), 'carved', 'bs')
    for x in cs: k.column(x, zc, 2.3, CY-2.3, .74, 'corinthian', C, flutes=k.q > 1 and hi > 0)
    for x in (cs[0], cs[-1]): k.column(x, zc+4.0, 2.3, CY-2.3, .74, 'corinthian', C, flutes=False)
    e = rect(-16.3, 16.3, zc-1.0, -34.9); k.box(-16.3, 16.3, CY, CY+1.0, zc-1.0, -34.9, C, 'carved', 'ts'); k.cornice([(-16.3, -34.9), (-16.3, zc-1), (16.3, zc-1), (16.3, -34.9)], CY+.95, 1.15, .9, sh(C, 1.03), closed=False, dentil=.9); k.f([(-16.3, CY+2.1, -34.9), (16.3, CY+2.1, -34.9), (16.3, CY+2.1, zc-1), (-16.3, CY+2.1, zc-1)], LEAD, 'lead-roof', (0, 1, 0))
    k.pediment((-16.3, zc-1.0), (16.3, zc-1.0), CY+2.1, 5.4, .95, 12, C, rcol=LEAD, rake=.75, tym=sh(C, .78))
    if hi:
        r = k.rnd
        for i, x in enumerate((-10.6, -8.6, -6.7, -4.9, -3.2, -1.7, 0, 1.7, 3.2, 4.9, 6.7, 8.6, 10.6)):
            h = min(4.0, 5.4*(1-abs(x)/16.3)-.55)*.98
            with k.at(x, CY+2.15, zc-1.3, 0, h): st.stand(k, 170 if k.lod == 1 else 420, C, robe=i % 2 == 0, seed=i+3)
        k.words('ANNO REGNI VICTORIAE', 0, CY+.28, zc-1.02, .52, sh(C, .45))
        with k.at(0, CY+7.6, zc-1.2): k.pinnacle(0, 0, 0, 1.6, .5, C, False)
    # The campanile.
    zm = 34.2; h = 4.6; p = rect(-h, h, zm-h-.6, zm+h+.6); k.wall(p[2], p[3], -.6, 24.6, [dict(c=h, w=3.4, y=0, h=5.4, head='round', fill='dark', dark=0x2f241c, trim=.5, proud=.25, key=.5, reveal=1.2), dict(c=h, w=2.2, y=10, h=4, head='round', fill='win', rows=2, cols=2, trim=.35)][:1], C)
    with k.at(0, 0, 0): k.box(-h, h, 20, 24.6, zm-h-.6, zm+h+.6, C, 'portland', 'bt'); [k.wall(a, b, 0, 21, [], C) for a, b in ((p[1], p[2]), (p[3], p[0]))]
    k.cornice(p, 24.4, .9, .5, C); q = offset(p, -.4)
    for a, b in zip(q, q[1:]+q[:1]):
        L = math.dist(a, b); k.wall(a, b, 25.3, 32.4, [dict(c=L/2, w=2.4, y=26.2, h=3.6, head='round', fill='dark', dark=0x2a2824, trim=.35, proud=.15, key=.4, reveal=.8)], C); [pil(k, a, b, u, 25.5, 6.9, .8, .28, C) for u in (.6, 1.9, L-1.9, L-.6)]
        q2 = offset([a, b], -.35, False); L2 = math.dist(*q2); k.wall(q2[0], q2[1], 33.2, 39.4, [], C); m_ = lerp(q2[0], q2[1], .5); o = nrm(a, b); k.clock(m_[0]+o[0]*.05, 36.2, m_[1]+o[1]*.05, 1.75, YAW(*o), face=(.95, .93, .87), hand=0x15161a, rim=GOLD); [pil(k, q2[0], q2[1], u, 33.3, 6.0, .7, .22, C) for u in (.9, L2-.9)]
    k.cornice(q, 32.3, 1.0, .6, C, dentil=.9); k.cornice(offset(q, -.35), 39.2, 1.0, .65, C, dentil=.9); k.flat(offset(q, -.3), 40.2, C, 'carved'); n = 8 if hi == 0 else 16
    k.lathe(0, zm, [(2.5, 40.2), (2.5, 45.4)], n, sh(C, .9)); [col_(k, 3.35*math.cos(PI*(i+.5)/4), zm+3.35*math.sin(PI*(i+.5)/4), 40.4, 4.6, .3) for i in range(8)]
    if hi: [k.f([(2.53*math.cos(a+d), y, zm+2.53*math.sin(a+d)) for d, y in ((-.2, 41.2), (-.2, 43.8), (0, 44.5), (.2, 43.8), (.2, 41.2))], 0x2a2824, 'plain', (math.cos(a), 0, math.sin(a))) for a in [PI*i/4 for i in range(8)]]; [k.lathe(g*3.6, zm+j*3.9, [(.3, 40.2), (.42, 41), (.2, 41.5), (.3, 41.8), (0, 42.3)], 8, C, 'carved') for g in (-1, 1) for j in (-1, 1)]
    k.lathe(0, zm, [(2.5, 45.0), (3.7, 45.0), (3.7, 45.5), (4.0, 45.9), (4.0, 46.1), (3.2, 46.2)], n, C, 'carved'); k.lathe(0, zm, [(3.2, 46.2), (3.15, 47.2), (2.7, 48.3), (1.7, 49.4), (.7, 49.9)], n, LEAD, 'lead-roof'); k.lathe(0, zm, [(.62, 49.8), (.62, 50.9), (.8, 51.0), (.5, 51.3), (.1, 51.6)], 8, C, 'carved')
    k.bar((0, 51.4, zm), (0, 52.5, zm), .06, 6, GOLD, 'plain')
    with k.at(0, 52.55, zm, 25):                              # Gresham's gilded grasshopper
        k.loft([[(q_*x, .2+y, z) for x, y in ((-.12, -.12), (.12, -.12), (.14, .08), (0, .16), (-.14, .08))] for z, q_ in ((-1.0, .6), (-.7, 1.1), (0, 1.0), (.9, .35))], GOLD, 'plain', True, True)
        for g in (-1, 1): k.bar((g*.1, .15, .1), (g*.28, .62, .55), .05, 5, GOLD, 'plain'); k.bar((g*.28, .62, .55), (g*.3, -.02, .8), .035, 5, GOLD, 'plain'); k.bar((g*.05, .3, -.95), (g*.3, .55, -1.5), .015, 4, GOLD, 'plain'); k.bar((g*.1, .1, -.5), (g*.25, -.02, -.6), .03, 4, GOLD, 'plain')


def somerset(k):
    """Chambers' Somerset House: the Strand front, the great court, and the river wing on its arcaded terrace."""
    C = k.col = (.845, .82, .755); hi = k.lod; F = original('somerset-house')
    R1 = lambda c, **q: dict(dict(c=c, w=1.9, y=1.0, h=2.9, head='round', fill='win', rows=2, cols=1, trim=.35, proud=.18, key=.5, reveal=.4), **q)
    W1 = lambda c, i, **q: dict(dict(c=c, w=1.6, y=8.1, h=3.2, fill='win', rows=2, cols=1, trim=.28, proud=.14, hood='tri' if i % 2 else 'flat', hoodh=.42, sill=.2, reveal=.35), **q)
    W2 = lambda c, **q: dict(dict(c=c, w=1.5, y=13.9, h=2.0, fill='win', rows=1, cols=1, trim=.24, proud=.1, reveal=.35), **q)
    def front(a, b, y1, bay=4.2, order=True, arches=(), base=-1., lite=1):
        """Rusticated ground floor, an order through two storeys, cornice and balustrade."""
        if k.q <= lite:                                      # the court's and the flanks' walls, lighter in the full version
            L = math.dist(a, b); n = max(1, round(L/bay)); w = L/n; k.wall(a, b, base, 6.4, [dict(c=w*(j+.5), w=1.9 if j not in arches else 3, y=1. if j not in arches else 0, h=2.9 if j not in arches else 4.1, head='round', fill='win' if j not in arches else 'dark', dark=0x2f2a25, rows=2, reveal=.45) for j in range(n)], sh(C, .96)); k.wall(a, b, 6.4, 13, [dict(c=w*(j+.5), w=1.6, y=8.1, h=3.2, rows=2, reveal=.4, fill='win', sill=.2) for j in range(n)], C); k.wall(a, b, 13, y1-1.9, [dict(c=w*(j+.5), w=1.5, y=14, h=2., reveal=.35, fill='win') for j in range(n)], C)
            k.run([a, b], [(0, 6.1), (.25, 6.25), (.25, 6.7), (0, 6.8)], C, 'carved', closed=False, cap=False); k.cornice([a, b], y1-1.6, 1.6, .85, sh(C, 1.03), closed=False); k.run([a, b], [(0, y1), (0, y1+1.3), (-.35, y1+1.3), (-.35, y1)], C, closed=False)
            if order: [pil(k, a, b, min(max(w*j, .5), L-.5), 6.8, y1-1.6-6.8, .85, .28, C) for j in range(n+1)]
            return
        L = math.dist(a, b); n = max(1, round(L/bay)); w = L/n; k.wall(a, b, base, 6.4, [R1(w*(j+.5)) if j not in arches else R1(w*(j+.5), w=3.0, y=0, h=4.1, fill='dark', dark=0x2f2a25, reveal=1.6) for j in range(n)], sh(C, .96), rcol=sh(C, .78))
        k.wall(a, b, 6.4, y1-1.9, [W1(w*(j+.5), j) for j in range(n)], C, rcol=sh(C, .8))
        o = nrm(a, b)
        if hi:
            for j in range(n):
                c = lerp(a, b, (j+.5)/n)
                with k.at(c[0]+o[0]*.02, 0, c[1]+o[1]*.02, YAW(*o)): k.pane([(-.72, 14.2, 0), (-.72, 16.2, 0), (.72, 16.2, 0), (.72, 14.2, 0)], [(0, 1), (0, 0), (1, 0), (1, 1)], look=(0, 0, -1)); [k.box(g*.85-.13, g*.85+.13, 13.9, 16.5, -.12, .1, C, 'carved') for g in (-1, 1)]; k.box(-.98, .98, 16.2, 16.5, -.13, .1, C, 'carved', '')
        k.run([a, b], [(0, 6.1), (.25, 6.25), (.25, 6.7), (0, 6.8)], C, 'carved', closed=False, cap=False)
        if order: [pil(k, a, b, min(max(w*j, .5), L-.5), 6.8, y1-1.9-6.8, .85, .28, C) for j in range(n+1)]
        k.run([a, b], [(.28, y1-1.92), (.28, y1-1.1), (0, y1-1.1)], C, 'carved', closed=False, cap=False); k.cornice([a, b], y1-1.15, 1.15, .85, sh(C, 1.03), closed=False, dentil=1.1); k.balustrade([a, b], y1, 1.3, C, False, .75, w*2, .32, plain=True)
    def slate(x0, x1, z0, z1, y, rise, hp, along): k.hip(x0, x1, z0, z1, y, rise, hp, along, SLATE, 'slate-roof', C)
    def stacks(L):
        for x, z in (L if hi else L[::2]): k.box(x-1.0, x+1.0, 21, 27.2, z-.55, z+.55, C, 'portland', 'b'); k.box(x-1.12, x+1.12, 27.2, 27.6, z-.67, z+.67, C, 'carved', ''); [k.lathe(x+q, z, [(.2, 27.6), (.15, 28.4)], 6, 0xa8694a, 'plain', cap=True) for q in ((-.6, 0, .6) if hi else ())]
    # The Strand block (north), nine bays with three arches in the middle, and the court's sides.
    front((-56, -58), (-20.8, -58), 20.2, lite=0); front((20.8, -58), (56, -58), 20.2, lite=0); k.wall((-20.8, -57.98), (-20.8, -58.6), -1, 20, [], C); k.wall((20.8, -58.6), (20.8, -57.98), -1, 20, [], C)
    a, b = (-20.8, -58.6), (20.8, -58.6); n = 9; w = 41.6/n
    k.wall(a, b, -1, 6.4, [R1(w*(j+.5)) if j not in (3, 4, 5) else R1(w*(j+.5), w=3.1, y=0, h=4.0, fill='dark', dark=0x2f2a25, reveal=2.0) for j in range(n)], sh(C, .96)); k.wall(a, b, 6.4, 18.3, [W1(w*(j+.5), j, w=1.8) for j in range(n)], C); k.run([a, b], [(0, 6.1), (.3, 6.25), (.3, 6.7), (0, 6.8)], C, 'carved', closed=False, cap=False)
    for j in range(n+1): (k.column(-20.8+min(max(w*j, .7), 40.9), -58.75, 6.8, 11.5, .5, 'corinthian', C, n=9, flutes=False) if hi else pil(k, a, b, min(max(w*j, .7), 40.9), 6.8, 11.5, 1.0, .5, C))
    if hi: [k.pane([(x-.75, 14.3, -58.62), (x-.75, 16.3, -58.62), (x+.75, 16.3, -58.62), (x+.75, 14.3, -58.62)], [(0, 1), (0, 0), (1, 0), (1, 1)], look=(0, 0, -1)) for x in [-20.8+w*(j+.5) for j in range(n)]]
    k.run([a, b], [(.75, 18.3), (.75, 19.1), (0, 19.1)], C, 'carved', closed=False); k.cornice([a, b], 19.0, 1.2, 1.35, sh(C, 1.03), closed=False, dentil=1.0)
    k.box(-9, 9, 20.2, 24.4, -58.9, -52, C, 'portland', 'b'); k.cornice(rect(-9, 9, -58.9, -52), 24.0, .7, .45, C)
    for g in (-1, 1): x0, x1 = sorted((g*9, g*20.8)); k.balustrade([(x0, -58.6), (x1, -58.6)], 20.2, 1.3, C, False, .75, 6, .32)
    if hi:
        for i in range(4):
            with k.at(-6.9+4.6*i, 20.3, -59.1, 0, 3.5): st.stand(k, 220 if k.lod == 1 else 600, C, seed=i+60)
        with k.at(0, 24.7, -57.6, 0, 3.0): st.group(k, 5, 320 if k.lod == 1 else 900, C)
    front((56, -58), (56, 34), 20.2, 4.6, False, lite=2); front((-56, 34), (-56, -58), 20.2, 4.6, False, lite=2)
    q_, k.lod = k.lod, 0                                     # the court, which no road sees: flat windows on flat walls
    front((40, -42), (-40, -42), 20.2, 4.45, True, (8, 9)); front((40, 34), (40, -42), 20.2, 4.45, lite=2); front((-40, -42), (-40, 34), 20.2, 4.45, lite=2); front((-40, 34), (-9, 34), 24.4, 4.43, lite=2); front((9, 34), (40, 34), 24.4, 4.43, lite=2); k.lod = q_
    slate(-56, -40.2, -57.6, 34, 20.6, 4.6, 6, 'z'); slate(40.2, 56, -57.6, 34, 20.6, 4.6, 6, 'z'); slate(-42, 42, -57.8, -42.2, 20.6, 4.6, 0, 'x'); [k.flat(rect(*r_), 20.55, LEAD, 'lead-roof') for r_ in ((-55.6, -40.4, -57.6, 34), (40.4, 55.6, -57.6, 34), (-40.4, 40.4, -57.6, -42.4))]
    stacks([(g*48, z) for g in (-1, 1) for z in (-46, -30, -14, 2, 18)]+[(g*x, -50) for g in (-1, 1) for x in (26, 38)])
    # The court: setts, a drip of fountains, lamps.
    k.flat(rect(-40, 40, -42, 34), .06, (.66, .64, .60), 'paving'); [k.flat(rect(x-.35, x+.35, -20+0, 12), .09, (.52, .51, .49), 'paving') for x in (-14, 14)] if hi else None
    if hi:
        for i in range(5 if k.q > 1 else 0):
            for j in range(11): x, z = -10+5*i, -21+3.4*j; k.lathe(x, z, [(.2, .06), (.2, .1), (.02, .1)], 6, 0x4b4d50, 'plain')
        for x, z in [(g*32, z) for g in (-1, 1) for z in (-34, -12, 10, 27)]: k.lathe(x, z, [(.3, .06), (.24, .5), (.09, .7), (.07, 3.6), (.2, 3.75)], 8, 0x1d2226, 'plain'); k.lathe(x, z, [(.16, 3.75), (.27, 4.3), (.2, 4.4)], 6, (.95, .92, .80), 'plain', cap=True); k.lathe(x, z, [(.3, 4.4), (.08, 4.7), (0, 4.9)], 6, 0x1d2226, 'plain')
    # The river wing: a hundred and forty-four metres (east of it is King's College, the city's own building), porticoes at its ends and middle, a dome over the court's portico.
    front((-72, 34), (-56, 34), 24.4, 4.4, False, lite=2); front((56, 34), (72, 34), 24.4, 4.4, False, lite=2); front((72, 34), (72, 51.4), 24.4, 4.4); front((-72, 51.4), (-72, 34), 24.4, 4.4)
    k.wall((-9, 33.0), (9, 33.0), -1, 22.4, [R1(9+q, w=2.2) for q in (-5.6, 0, 5.6)], C); [k.wall(*(((g*9, 33), (g*9, 34)) if g > 0 else ((-9, 34), (-9, 33))), -1, 24.4, [], C) for g in (-1, 1)]
    for x in (-6.6, -2.4, 2.4, 6.6): col_(k, x, 32.2, 6.6, 10.6, .55); k.box(x-.85, x+.85, -1, 6.6, 31.4, 33, C, 'portland', 'bs')
    k.box(-7.6, 7.6, 17.2, 18.6, 31.4, 33, C, 'carved', 's'); k.cornice([(-7.6, 33), (-7.6, 31.4), (7.6, 31.4), (7.6, 33)], 18.5, 1.0, .7, C, closed=False, dentil=.9); k.pediment((-7.6, 31.4), (7.6, 31.4), 19.5, 2.9, .7, 6, C, rcol=LEAD, rake=.55); k.wall((-9, 33), (9, 33), 22.4, 24.4, [], C)
    L = 144; n = 33; w = L/n; a, b = (72, 51.4), (-72, 51.4); por = {0, 1, 2, 3, 4, 15, 16, 17, 28, 29, 30, 31, 32}
    k.wall(a, b, 7, 13.0, [R1(w*(j+.5), y=8.6, h=2.2, lite=True) for j in range(n)], sh(C, .96)); k.wall(a, b, 13.0, 22.4, [W1(w*(j+.5), j, y=14.2, h=3.0, lite=True) for j in range(n)], C); k.run([a, b], [(0, 12.8), (.25, 12.95), (.25, 13.3), (0, 13.4)], C, 'carved', closed=False, cap=False)
    for j in range(n+1):
        if j in por or j-1 in por: pil(k, a, b, min(max(w*j, .6), L-.6), 13.5, 8.9, .95, .5, C)
    k.run([a, b], [(.3, 22.4), (.3, 23.3), (0, 23.3)], C, 'carved', closed=False); k.cornice([a, b], 23.2, 1.2, .95, sh(C, 1.03), closed=False, dentil=1.3); k.balustrade([a, b], 24.4, 1.3, C, False, .95, w*2, .32, plain=True)
    for x in (0,): k.pediment((8.8, 51.8), (-8.8, 51.8), 24.4, 3.6, .7, 6, C, rcol=LEAD, rake=.55)
    slate(-71.6, 71.6, 34.6, 51, 24.8, 4.4, 7, 'x'); k.flat(rect(-71.8, 71.8, 34.2, 51.2), 24.6, LEAD, 'lead-roof'); stacks([]); [k.box(g*x-1.1, g*x+1.1, 25, 31.4, 42.2, 43.4, C, 'portland', 'b') or k.box(g*x-1.22, g*x+1.22, 31.4, 31.8, 42.1, 43.5, C, 'carved', '') for g in (-1, 1) for x in (22, 40, 58, 62)]
    # Its dome, on a drum.
    n = 8 if hi == 0 else 24; k.lathe(0, 42.6, [(6.2, 24.4), (6.2, 26.2), (5.4, 26.4), (5.4, 30.2)], n, C); [col_(k, 5.75*math.cos(PI*(i+.5)/6), 42.6+5.75*math.sin(PI*(i+.5)/6), 26.4, 3.6, .24) for i in range(12 if hi else 0)]; k.lathe(0, 42.6, [(5.4, 30.0), (6.2, 30.1), (6.2, 30.5), (5.6, 30.7)], n, C, 'carved')
    m = 4 if hi == 0 else 8; k.lathe(0, 42.6, [(max(.9, 5.5*math.cos(PI/2*i/m*.95)), 30.7+4.4*math.sin(PI/2*i/m*.95)) for i in range(m+1)], n, (.52, .56, .60), 'lead-roof'); k.lathe(0, 42.6, [(.9, 35), (.9, 36.8), (1.15, 36.9), (1.1, 37.2), (.6, 38), (0, 39.4)], 8, C, 'carved')
    # The terrace over the river: its arcade of rusticated arches, the great watergate in the middle.
    n = 21; w = 145/n; a, b = (72.5, 58), (-72.5, 58); k.wall(a, b, -1, 6.9, [dict(c=w*(j+.5), w=4.2 if j != 10 else 5.8, y=-.9, h=3.6 if j != 10 else 3.4, head='round', fill='dark', dark=0x26282b, trim=.6, proud=.22, key=.8, reveal=1.4) for j in range(n)], sh(C, .9)); [k.wall(*q, -1, 6.9, [], sh(C, .9)) for q in (((72.5, 51.3), (72.5, 58)), ((-72.5, 58), (-72.5, 51.3)))]
    if hi:
        for j in range(n+1): x = min(max(-72.5+w*j, -71.9), 71.9); [k.box(x-.75, x+.75, -1+1.1*i, -1+1.1*i+.9, 58, 58.28 if i % 2 else 58.4, sh(C, .92), 'portland', 'bn') for i in range(7)]
    T = [(72.5, 51.3), (72.5, 58), (-72.5, 58), (-72.5, 51.3)]; k.run(T, [(0, 6.8), (.4, 7.0), (.4, 7.4), (-.4, 7.5)], C, 'carved', closed=False); k.balustrade(offset(T, .05, False), 7.45, 1.2, C, False, 1.05, w, .32, plain=True); k.flat(rect(-72.5, 72.5, 51.3, 57.8), 7.3, (.66, .64, .60), 'paving'); [k.wall(*q, 7, 7.3, [], C) for q in ()]
    [k.wall((g*72, 51.3) if g > 0 else (-72.5, 51.3), (72.5, 51.3) if g > 0 else (-72, 51.3), -1, 7.3, [], C) for g in (-1, 1)]
    k.keep(F, {'flutter'}); k.lathe(0, 48, [(.12, 24), (.05, 36.2)], 6, 0xe6e6e2, 'plain')


def tower(k):
    """The White Tower. The walls and towers round it, the Waterloo Block and the rest stand where they are from the city's data."""
    W = (.79, .765, .695); GR = k.col = (.70, .655, .565); OUT = (.62, .575, .49); DR = (.80, .77, .69); hi = k.lod; S = 'rubble'; r = k.rnd; BR = (.60, .35, .265); TL = (.40, .43, .46)
    def drum(x, z, rr, y1, c, n=None, win_=True, half=False):
        n = n or (8 if hi == 0 else 16); k.lathe(x, z, [(rr*1.12, -1), (rr*1.05, 1.2), (rr, 2.4), (rr, y1-1.0), (rr*1.05, y1-.8), (rr*1.05, y1-.5), (rr, y1-.4), (rr, y1)], n, c, S); k.crenels(ring(x, z, rr, rr, n, PI/n), y1, 1.1, 1.0, .7, .45, c, S); k.flat(ring(x, z, rr*.95, rr*.95, n, PI/n), y1-.3, TL, 'lead-roof')
        if hi and win_:
            for i in range(0, n, 2):
                with k.at(x, 0, z, 360*i/n): ap = rr*math.cos(PI/n)+.025; [(k.f([(-w/2, y, -ap), (-w/2, y+h, -ap), (w/2, y+h, -ap), (w/2, y, -ap)], 0x1d1b18, 'plain', (0, 0, -1)), k.f([(-w/2-.16, y-.16, -ap+.012), (-w/2-.16, y+h+.18, -ap+.012), (w/2+.16, y+h+.18, -ap+.012), (w/2+.16, y-.16, -ap+.012)], DR, 'carved', (0, 0, -1))) for y, h, w in ((3.6, 1.6, .16), (y1-4.2, 1.5, .5))]
    # The White Tower.
    H = 27; p = rect(-18, 18, -16, 16)
    w3 = lambda c, y, h=2.0, w=1.35: dict(c=c, w=w, y=y, h=h, head='round', fill='win', rows=2, cols=2, trim=.38, proud=.12, reveal=.6, tcol=DR, key=.3, sill=.18, tmat='carved')
    for i, (a, b) in enumerate(zip(p, p[1:]+p[:1])):
        L = math.dist(a, b); n = 5 if L > 34 else 4; w = (L-7)/n
        for y0, y1, wy, wh in ((-1, 9.4, 5.2, 1.5), (9.4, 17.6, 11.6, 2.4), (17.6, H, 20.2, 2.4)): k.wall(a, b, y0, y1, [w3(3.5+w*(j+.5), wy, wh, 1.0 if wy < 6 else 1.35) for j in range(n)], W, S, rcol=DR)
        o = nrm(a, b)
        for j in range(n+1):                                 # the flat Norman buttresses between the bays
            c = lerp(a, b, (3.5+w*j)/L)
            with k.at(c[0], 0, c[1], YAW(*o)): k.box(-.75, .75, -1, 24.0, -.42, 0, W, S, 'bst'); k.f([(-.75, 24, -.42), (-.75, 24.6, 0), (.75, 24.6, 0), (.75, 24, -.42)], DR, 'carved', (0, 1, -1)); 
            if hi:
                with k.at(c[0], 0, c[1], YAW(*o)): [k.box(-.8, .8, y, y+.35, -.47, 0, DR, 'carved', 's') for y in (.9, 9.3, 17.5)]
    k.run(p, [(.8, -1), (.6, .8), (0, 2.2)], W, S, cap=False); k.run(p, [(0, 9.2), (.12, 9.3), (.12, 9.6), (0, 9.7)], DR, 'carved', cap=False); k.run(p, [(0, 25.6), (.2, 25.7), (.2, 26.0), (0, 26.1)], DR, 'carved', cap=False); k.crenels(p, H, 1.4, 1.7, 1.0, .6, W, S)
    k.flat(p, H-.6, TL, 'lead-roof'); k.hip(-15, -.4, -13, 13, H-.6, 2.2, 0, 'z', TL, 'lead-roof', W, S); k.hip(.4, 15, -13, 13, H-.6, 2.2, 0, 'z', TL, 'lead-roof', W, S)
    def cap(x, z, y, rr, n=None):                            # the lead ogee caps, their gilded vanes
        n = n or (8 if hi == 0 else 16); k.lathe(x, z, [(rr*.98, y), (rr*1.02, y+.5), (rr*.86, y+1.9), (rr*.5, y+3.0), (rr*.2, y+3.8), (.12, y+4.8)], n, (.36, .40, .44), 'lead-roof'); k.sphere(x, y+4.9, z, .24, 8, GOLD, 'plain'); k.bar((x, y+4.9, z), (x, y+7.2, z), .045, 5, GOLD, 'plain')
        if hi: k.f([(x, y+6.2, z), (x, y+6.9, z), (x+1.1, y+6.75, z), (x+.8, y+6.5, z), (x+1.1, y+6.3, z)], GOLD, 'plain', (0, 0, -1)); k.f([(x, y+6.2, z), (x, y+6.9, z), (x+1.1, y+6.75, z), (x+.8, y+6.5, z), (x+1.1, y+6.3, z)], sh(GOLD, .97), 'plain', (0, 0, 1)); k.lathe(x, z, [(.16, y+7.1), (.3, y+7.4), (.1, y+7.7)], 6, GOLD, 'plain')
    for x, z in ((-17, -15), (-17, 15), (17, 15)):
        q = rect(x-3, x+3, z-3, z+3)
        for a, b in zip(q, q[1:]+q[:1]):
            k.wall(a, b, 0, 33.4, [w3(3, y, 1.7, 1.0) for y in ([29.4] if hi == 0 else [29.4])], W, S, rcol=DR)
        for y in (9.3, 17.5, 26.6): k.run(q, [(0, y), (.12, y+.05), (.12, y+.35), (0, y+.45)], DR, 'carved', cap=False)
        k.run(q, [(0, 32.6), (.2, 32.7), (.2, 33.0), (0, 33.1)], DR, 'carved', cap=False); k.crenels(q, 33.4, 1.1, .9, .6, .4, W, S); k.flat(q, 33.2, TL, 'lead-roof'); cap(x, z, 33.3, 2.5)
        if hi:
            for a, b in zip(q, q[1:]+q[:1]):
                o = nrm(a, b); c = lerp(a, b, .5)
                with k.at(c[0]+o[0]*.03, 0, c[1]+o[1]*.03, YAW(*o)): [k.f([(-w/2, y, 0), (-w/2, y+h, 0), (w/2, y+h, 0), (w/2, y, 0)], 0x1d1b18, 'plain', (0, 0, -1)) for y, h, w in ((5, 1.5, .2), (13, 1.8, .35), (21.6, 1.8, .35))]
    drum(17, -15, 3.7, 33.4, W); cap(17, -15, 33.3, 3.1)
    # The forebuilding's timber stair up to the first floor.
    if hi:
        TM = (.42, .31, .21)
        for i in range(16): k.box(-14+.55*i, -13.4+.55*i, 5.4*(i+1)/16-.12, 5.4*(i+1)/16, 16.6, 18.2, TM, 'timber', '')
        k.box(-5.2, -2.6, 5.28, 5.4, 16, 18.4, TM, 'timber', ''); [k.box(x-.1, x+.1, 0, y, 18.0, 18.2, TM, 'timber', 't') for x, y in ((-11, 1.7), (-8, 3.5), (-5.1, 6.4), (-2.7, 6.4))]; k.beam((-14, 1.1, 18.15), (-5.1, 6.4, 18.15), .08, .12, TM, 'timber'); k.beam((-5.1, 6.4, 18.15), (-2.6, 6.4, 18.15), .08, .12, TM, 'timber')
    k.keep(original('tower-of-london'), {'flutter'}); k.lathe(0, -1, [(.1, 27), (.05, 38.2)], 6, 0xe6e6e2, 'plain')


BIG = {'big': True}
ALL = {'royal-albert-hall': (albert, 'Royal Albert Hall', BIG), 'royal-courts-of-justice': (courts, 'Royal Courts of Justice', BIG), 'royal-exchange': (exchange, 'The Royal Exchange', BIG), 'somerset-house': (somerset, 'Somerset House', BIG), 'tower-of-london': (tower, 'The Tower of London', BIG)}
