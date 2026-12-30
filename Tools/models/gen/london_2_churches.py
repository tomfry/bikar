"""London's churches: St Paul's, Westminster Abbey (with St Margaret's and Parliament Square), Southwark Cathedral."""
from contextlib import nullcontext
from london_2_kit import *
import london_2_statues as st
LEAD, SLATE, GOLD = (.55, .58, .62), (.42, .45, .49), 0xd9a93c
YAW = lambda nx, nz: math.degrees(math.atan2(nx, -nz))


def pil(k, a, b, u, y0, h, w, d=.32, col=None, plain=False):
    """A light Corinthian pilaster for a front with hundreds of them."""
    if k.lod > 1: return k.pilaster(a, b, u, y0, h, w, d, 'corinthian', col)
    L = math.dist(a, b); ux, uz = (b[0]-a[0])/L, (b[1]-a[1])/L; nx, nz = nrm(a, b); col = col or k.col
    P = lambda t, e: (a[0]+ux*(u+t)+nx*e, a[1]+uz*(u+t)+nz*e)
    def st_(w0, d0, y, w1, d1, y1):
        p, q = [[P(-w_/2, 0), P(-w_/2, d_), P(w_/2, d_), P(w_/2, 0)] for w_, d_ in ((w0, d0), (w1, d1))]
        for i in range(3) if k.lod else (1,): k.f([(p[i][0], y, p[i][1]), (q[i][0], y1, q[i][1]), (q[i+1][0], y1, q[i+1][1]), (p[i+1][0], y, p[i+1][1])], col, 'carved', ((nx, 0, nz) if i == 1 else mul((ux, 0, uz), -1 if i == 0 else 1)))
    if k.lod == 0: return st_(w, d, y0, w, d, y0+h)
    if k.q < 2 or plain or k.tier == 2: st_(w, d, y0, w, d, y0+h-w*1.05); st_(w*1.04, d*1.1, y0+h-w*1.05, w*1.4, d*2, y0+h); return
    st_(w*1.25, d*1.4, y0, w*1.08, d*1.15, y0+w*.4); st_(w, d, y0+w*.4, w, d, y0+h-w*1.05); st_(w*1.04, d*1.1, y0+h-w*1.05, w*1.42, d*2, y0+h)


def col_(k, x, z, y, h, r, n=None):
    """A light column: base, shaft with its swell, a flaring capital, an abacus."""
    if k.lod > 1: return k.column(x, z, y, h, r, 'corinthian', n=14, flutes=False)
    n = 4 if k.lod == 0 else n or 8
    if k.lod == 0: k.lathe(x, z, [(r*1.1, y), (r*.9, y+h)], n, None, 'carved'); return
    k.box(x-r*1.35, x+r*1.35, y, y+r*.35, z-r*1.35, z+r*1.35, None, 'carved'); k.lathe(x, z, [(r*1.3, y+r*.35), (r, y+r*.95), (r*.86, y+h-r*2.1), (r*1.0, y+h-r*1.1), (r*1.42, y+h-r*.3)] if k.q > 1 and k.tier < 2 else [(r*1.3, y+r*.35), (r, y+r*.8), (r*.86, y+h-r*1.9), (r*1.42, y+h-r*.3)], n, None, 'carved'); k.box(x-r*1.4, x+r*1.4, y+h-r*.3, y+h, z-r*1.4, z+r*1.4, None, 'carved', '')


def sides(k, plan, f, skip=()):
    for i, (a, b) in enumerate(zip(plan, plan[1:]+plan[:1])):
        if i not in skip: f(a, b, math.dist(a, b), i)


def buttress(k, x, z, nx, nz, w, steps, col=None, mat='portland'):
    """A stepped buttress against a wall at x, z: `steps` [(top, depth), ...] from the ground, each with a sloping weathering."""
    if k.lod == 0: steps = [(steps[0][0], steps[0][1]), (steps[-1][0], steps[-1][1])]
    with k.at(x, 0, z, YAW(nx, nz)):
        y = -1.
        for i, (t, d) in enumerate(steps):
            d2 = steps[i+1][1] if i+1 < len(steps) else 0; s = (d-d2)*1.2
            k.box(-w/2, w/2, y, t, -d, 0, col, mat, 'bst' if d2 or s else 'bs'); k.f([(-w/2, t, -d), (-w/2, t+s, -d2), (w/2, t+s, -d2), (w/2, t, -d)], sh(col or k.col, 1.05), 'carved', (0, 1, -1))
            for g in (-1, 1): k.f([(g*w/2, t, -d), (g*w/2, t+s, -d2), (g*w/2, t, -d2)], col, mat, (g, 0, 0))
            y = t


def flyer(k, p, q, w=.5, dp=.55, sag=1.6, col=None):
    """A flying buttress from p (on the clerestory) down to q (on its pier): a sloping top over an arch."""
    n = 1 if k.lod == 0 else k.q*2+(k.q < 2); sag = sag if k.lod else 0; U = [lerp(p, q, i/n) for i in range(n+1)]; D = [(x, y-dp-sag*(1-math.sqrt(max(0, 1-(i/n)**2)))*1.0, z) for i, (x, y, z) in enumerate(U)]
    d = unit((q[0]-p[0], 0, q[2]-p[2])); s = (-d[2]*w/2, 0, d[0]*w/2); c = col or k.col
    for i in range(n):
        for g in (-1, 1): e = mul(s, g); k.f([add(U[i], e), add(U[i+1], e), add(D[i+1], e), add(D[i], e)], c, 'carved', e)
        k.f([add(U[i], s), add(U[i+1], s), sub(U[i+1], s), sub(U[i], s)], sh(c, 1.05), 'carved', (0, 1, 0)); k.f([add(D[i], s), add(D[i+1], s), sub(D[i+1], s), sub(D[i], s)], sh(c, .85), 'carved', (0, -1, 0))


def rose(k, r, petals=16, col=None, glow=(.33, .38, .52)):
    """A rose window at the origin facing north: glass behind rings and spokes of stone."""
    n = petals*2 if k.lod else petals; c = col or k.col; e = lambda q, a, d: (q*math.sin(a), q*math.cos(a), -d); G = [glow, (.42, .22, .26), (.46, .42, .30)]
    for i in range(n):
        a, b = TAU*i/n, TAU*(i+1)/n
        for j, (q0, q1) in enumerate(((0, .3), (.3, .66), (.66, 1))): k.f([e(r*q0, a, .04), e(r*q1, a, .04), e(r*q1, b, .04), e(r*q0, b, .04)], sh(G[(i//2+j) % 3], .8+.3*((i+j) % 2)), 'glow', (0, 0, -1), ao=False)
        k.f([e(r*.97, a, .3), e(r*1.12, a, .42), e(r*1.12, b, .42), e(r*.97, b, .3)], c, 'carved', (0, 0, -1)); k.f([e(r*1.12, a, .42), e(r*1.12, a, 0), e(r*1.12, b, 0), e(r*1.12, b, .42)], c, 'carved', e(1, (a+b)/2, 0))
        if k.lod:
            for q in (.30, .66): k.f([e(r*(q-.022), a, .2), e(r*(q+.022), a, .2), e(r*(q+.022), b, .2), e(r*(q-.022), b, .2)], c, 'carved', (0, 0, -1))
            w = .09 if i % 2 == 0 else .055; q0 = .3 if i % 2 == 0 else .66; s = (math.cos(a)*w, -math.sin(a)*w, 0); p, q = e(r*(q0 if q0 > .3 else .06), a, .19), e(r, a, .19); k.f([sub(p, s), sub(q, s), add(q, s), add(p, s)], c, 'carved', (0, 0, -1))
            if i % 2 == 0:                                   # the cusped heads of the petals, under the rim
                m = (a+b)/2+PI/n; k.f([e(r*.98, a, .18), e(r*.98, a+TAU/petals*.34, .18), e(r*.80, a, .18)], c, 'carved', (0, 0, -1)); k.f([e(r*.98, a+TAU/petals, .18), e(r*.98, a+TAU/petals*.66, .18), e(r*.80, a+TAU/petals, .18)], c, 'carved', (0, 0, -1))


def plinth(k, C):
    """The podium the church stands on, down to the lowest ground round it: courses of big dressed stones with a dark joint
    under each, a moulded coping, rain stains below it; plain far off, and where the ground hides it."""
    P = [(-104, -28), (-22, -28), (-22, -49), (22, -49), (22, -28), (76, -28)]; plan = P+[(x, -z) for x, z in reversed(P)]; W = (.93, .82, .64); H, N = 1.05, 5; foot = -12.0; mat = 'plinth'
    k.run(plan, [(.1, -.75), (.35, -.55), (.35, -.12), (.12, .0), (-1.5, .02)], sh(W, 1.04), 'carved')
    for a, b in zip(plan, plan[1:]+plan[:1]):
        o = nrm(a, b); L = math.dist(a, b); q = lambda t, y, e: (a[0]+(b[0]-a[0])*t/L+o[0]*e, y, a[1]+(b[1]-a[1])*t/L+o[1]*e); n3 = (o[0], 0, o[1])
        face = lambda t0, t1, y0, y1, e, c: k.f([q(t0, y0, e), q(t0, y1, e), q(t1, y1, e), q(t1, y0, e)], c, mat, n3)
        if not k.lod: face(0, L, foot, -.7, 0, sh(W, .9)); continue
        top = -.75; face(0, L, foot, top-N*H, 0, sh(W, .82)); face(0, L, top-N*H, top, -.1, sh(W, .34))
        for r in range(N):
            y1 = top-r*H; m = max(2, round(L/3.6)); s_ = .5 if r % 2 else 0; cuts = [0]+[L*(i+s_)/m for i in range(0 if s_ else 1, m)]+[L]
            for t0, t1 in zip(cuts, cuts[1:]):
                v = .90+.16*k.rnd.random()-(.16 if r == 0 else .06 if r == 1 else 0)-(.10 if k.rnd.random() < .12 else 0)
                face(t0+(.035 if t0 else 0), t1-(.035 if t1 < L else 0), y1-H+.07, y1, 0, sh(W, v))


def stpauls(k):
    C = k.col = (.84, .81, .745); hi = k.lod; r = k.rnd; MZ = dict(yaw=180, mx=True)
    N = [(-83, -27), (-64, -27), (-64, -18.5), (-24, -18.5), (-24, -25), (-13, -25), (-13, -38), (13, -38), (13, -25), (24, -25), (24, -18.5), (61, -18.5), (61, -10.5)]; ap = [(61+10.5*math.sin(PI*i/6), -10.5*math.cos(PI*i/6)) for i in range(1, 6)]
    plan = N+ap+[(x, -z) for x, z in reversed(N)]; Y1, Y2, Y3, Y4 = 15.0, 17.6, 27.6, 30.6
    west = len(plan)-1
    def wall(a, b, L, i):
        n = max(1, round(L/7.4)); w = L/n; apse = L < 7; big = L > 5
        lo = [dict(c=w*(j+.5), w=2.5, y=5.4, h=5.4, head='round', fill='win', rows=2, cols=2, trim=.42, proud=.16, key=.6, sill=.3, reveal=.7, lite=True) for j in range(n)] if big else []
        up = [dict(c=w*(j+.5), w=1.9, y=20.4, h=2.9, head='round', consoles=False, fill='blind', dark=sh(C, .62), trim=0, proud=.14, reveal=.65, sill=.25, hood='tri', hoodh=.55, hoodd=.42, frieze=.25, lite=True) for j in range(n)] if big else []
        k.wall(a, b, 1.6, Y1, lo, C, rcol=sh(C, .8), seg=4); k.wall(a, b, Y2, Y3, up, C, rcol=sh(C, .8), seg=4)
        for j in range(n+1):
            e = 1.05 if L > 5 else .8; us = [e if j == 0 else L-e if j == n else w*j]
            if hi and 0 < j < n and k.q > 1: us = [us[0]-.78, us[0]+.78]
            elif hi and k.q > 1 and big and L > 9: us += [us[0]+(1.5 if j == 0 else -1.5)]
            for u in us: pil(k, a, b, u, 2.5, Y1-2.5, 1.15)
            for u in (us[:1] if j < n or not big else us[:1]): pil(k, a, b, u, Y2+.6, Y3-Y2-.6, 1.0, plain=True)
        if hi and big and k.q > 1:                            # swags of fruit under the lower order's capitals, small panes in the upper pedestals
            for j in range(n):
                p = lerp(a, b, (j+.5)/n); o = nrm(a, b)
                with k.at(p[0]+o[0]*.05, 0, p[1]+o[1]*.05, YAW(*o)):
                    m = 4 if k.lod == 1 else 10; g = [(-1.35+2.7*q/m, 13.75-.75*math.sin(PI*q/m)) for q in range(m+1)]
                    for (x0, y0), (x1, y1) in zip(g, g[1:]): t = .16+.12*math.sin(PI*(x0+1.35)/2.7); k.f([(x0, y0-t, -.05), (x0, y0+t, -.05), (x1, y1+t, -.05), (x1, y1-t, -.05)], sh(C, .97), 'carved', (0, 0, -1)); k.f([(x0, y0-t, -.05), (x1, y1-t, -.05), (x1, y1-t, .05), (x0, y0-t, .05)], sh(C, .7), 'carved', (0, -1, 0))
    sides(k, plan, wall, (west,))
    k.run(plan, [(.7, -1), (.7, 1.0), (.45, 1.25), (.45, 1.6), (.05, 1.9)], sh(C, .9), 'portland'); k.run(plan, [(.4, 2.0), (.4, 2.5), (0, 2.5)], C, 'carved')
    for y, h, d in ((Y1, 2.6, 1.0), (Y3, 3.0, 1.35)): k.run(plan, [(.34, y), (.34, y+h*.55), (0, y+h*.55)], C, 'carved'); k.cornice(plan, y+h*.5, h*.5, d, sh(C, 1.03), dentil=3.6 if k.q > 1 else 0)
    k.balustrade(offset(plan, -.3), Y4, 2.0, C, gap=1.5, pier=7.4, t=.5, plain=True)
    k.flat(offset(plan, -.4), 28.2, (.47, .50, .54), 'lead-roof')
    for x0, x1 in ((-82, -18), (18, 60)): k.box(x0, x1, 28.2, 31.6, -8.4, 8.4, C, 'portland', 'bt'); k.hip(x0-.3, x1+.3, -8.9, 8.9, 31.6, 3.6, 0 if x0 < 0 else 6, 'x', LEAD, 'lead-roof', C)
    for g in (-1, 1):
        k.box(-7.6, 7.6, 28.2, 31.6, g*17, g*36.6, C, 'portland', 'bt'); k.hip(-8, 8, min(g*17, g*37), max(g*17, g*37), 31.6, 3.4, 0, 'z', LEAD, 'lead-roof', C)
    # Each transept's front: a pediment with its figures over a half-round porch of columns.
    for q in ({}, MZ):
        with k.at(**q):
            k.pediment((-9, -38.15), (9, -38.15), Y4, 4.4, .9, 5, C, rcol=LEAD, rake=.7)
            if hi:
                with k.at(0, Y4+.5, -38.7, 0, 1.9): st.group(k, 3, 160, C)
                for x, y in ((0, 35.8), (-9, 31.6), (9, 31.6)):
                    with k.at(x, y, -37.9, 0, 3.3): st.stand(k, 120, C, seed=int(x)+5)
            m = 12 if hi else 6; hc = lambda q_: [(q_*math.cos(PI+PI*i/m), -38+q_*math.sin(PI+PI*i/m)) for i in range(m+1)]
            for i in range(6): a = PI+PI*(i+.5)/6; col_(k, 6.6*math.cos(a), -38+6.6*math.sin(a), 2.5, 10.2, .62)
            k.run(hc(7.4), [(-2.2, 12.7), (0, 12.7), (0, 13.9), (.55, 14.3), (.75, 14.75), (.75, 15.0), (-.5, 15.1)], C, 'carved', closed=False, cap=False); k.flat(hc(6.9), 12.7, sh(C, .8), 'carved', True)
            R = [[(q_*x/7.4, y, -38+(z+38)*q_/7.4) for x, z in hc(7.4)] for q_, y in ((6.9, 15.1), (6.2, 16.6), (4.6, 17.9), (2.4, 18.6), (.01, 18.8))]; k.loft(R, LEAD, 'lead-roof', closed=False)
            for i in range(6 if hi else 2): s_ = 10.7-(10.7-7.9)*i/(6 if hi else 2); h0 = 2.5/(6 if hi else 2); k.run(hc(s_), [(0, -1 if i == 0 else h0*i), (0, h0*(i+1)), (-(2.8/(6 if hi else 2)+.02), h0*(i+1))], sh((.92, .83, .69), .98 if i % 2 else .92), 'carved', closed=False, cap=False)
            k.flat(hc(7.95), 2.5, sh(C, .88), 'carved'); k.box(-1.5, 1.5, 2.5, 8.6, -38.12, -38, 0x3d2c1e, 'plain'); k.pediment((-2.1, -38.3), (2.1, -38.3), 9, .9, .3, .3, C, rake=.25) if hi else None
    # The west front: two storeys of paired columns between the towers, the Conversion of St Paul in the gable.
    A, B = (-83, 27), (-83, -27); X = -91.2; gate = (.13, .11, .10)
    k.wall((-83, 16), (-83, -16), 0, Y1+2.6, [dict(c=16+q, w=w, y=2.5, h=h, head='flat', fill='dark', dark=0x33251a, trim=.4, proud=.2, hood='arc' if q else 'tri', hoodh=.7) for q, w, h in ((-9.6, 2.4, 5.4), (0, 3.6, 8.2), (9.6, 2.4, 5.4))], C)
    k.wall((-84.6, 15.7), (-84.6, -15.7), Y2, Y3+1, [dict(c=15.7+q, w=2.2, y=19.6, h=4.2, head='round', fill='win', rows=2, cols=2, trim=.35, proud=.15) for q in (-7.4, 0, 7.4)], C); k.box(-84.6, -83, Y2, Y4, -15.7, 15.7, C, 'portland', 'bw')
    for q in ({}, MZ):
        with k.at(**q):
            a, b = (-83, -15.6), (-83, -27)
            k.wall(a, b, 1.6, Y1, [dict(c=5.7, w=2.5, y=5.4, h=5.4, head='round', fill='win', rows=2, cols=2, trim=.42, proud=.16, key=.6, reveal=.7)], C); k.wall(a, b, Y2, Y3, [dict(c=5.7, w=2.3, y=20, h=3.6, head='round', fill='win', rows=2, cols=2, trim=.35, proud=.15, hood='tri', hoodh=.5)], C)
            for u in (1.0, 2.6, 8.8, 10.4): pil(k, a, b, u, 2.5, Y1-2.5, 1.15); pil(k, a, b, u, Y2+.6, Y3-Y2-.6, 1.0)
            tower(k, C, clock=bool(q))
    if True:
        # the ends of the entablature across the towers' fronts belong to the plan's own cornice
        for y0, y1, hw, cs in ((2.5, Y1, 15.2, (1.75, 4.1, 6.55, 8.35, 11.6, 13.4)), (Y2+.4, Y3, 10.2, (1.75, 4.1, 6.55, 8.35))):
            for g in (-1, 1):
                for z in cs: (k.column(X, g*z, y0, y1-y0, .74, 'corinthian', C, n=10, flutes=False) if hi and y0 < 5 and k.q > 1 else col_(k, X, g*z, y0, y1-y0, .72))
        k.box(X-.95, -83, Y1, Y1+1.4, -15.2, 15.2, C, 'carved', 't'); p = rect(X-.95, -83.2, -15.2, 15.2); k.cornice(p, Y1+1.3, 1.3, 1.0, sh(C, 1.03), dentil=1.1, brackets=k.lod > 1); k.flat(p, Y2+.02, sh(C, .9), 'carved')
        for g in (-1, 1): k.balustrade([(X-.5, g*10.6), (X-.5, g*15)], Y2, 1.5, C, False, .8, 6)
        k.box(X-.95, -83, Y3, Y3+1.7, -9.9, 9.9, C, 'carved', 't'); k.cornice(rect(X-.95, -83.2, -9.9, 9.9), Y3+1.6, 1.4, 1.2, sh(C, 1.03), dentil=1.2, brackets=k.lod > 1)
        k.pediment((X-.95, 9.9), (X-.95, -9.9), Y4, 5.6, 1.2, 12, C, rcol=LEAD, rake=.8)
        if hi:
            for i, z in enumerate((-6, -3.3, 0, 3.3, 6)):
                with k.at(X-.55, Y4+.15, z, 270+180, (3.5-.42*abs(z))*1.0): (st.horse(k, 'gallop', 190, C, 'carved') if i in (1, 3) else st.stand(k, 110, C, seed=i))
            for y, z in ((37.0, 0), (31.8, 10.4), (31.8, -10.4)):
                with k.at(X-.2, y, z, 270, 3.7): st.stand(k, 200 if k.lod == 1 else 600, C, robe=True, seed=int(z)+20)
        ns = 14 if hi else 4
        for i in range(ns): x0 = -104+9.6*i/ns; k.box(x0, -84, 2.5*i/ns-(1 if i == 0 else 0), 2.5*(i+1)/ns, -19+i*.12, 19-i*.12, sh((.92, .83, .69), .98 if i % 2 else .92), 'carved', 'be')
    plinth(k, C); dome(k, C); k.keep(original('st-paul-s-cathedral'), {'halo-1.2'})


def tower(k, C, clock):
    """A west tower over the body's cornice, its middle at -77.4, -21.4."""
    hi = k.lod; x0, z0, h = -77.4, -21.4, 5.3; p = rect(x0-h, x0+h, z0-h, z0+h); k.box(x0-h, x0+h, 28.2, 32.6, z0-h, z0+h, C, 'portland', 'b')
    for a, b in zip(p, p[1:]+p[:1]):
        k.wall(a, b, 32.6, 42.6, [dict(c=5.3, w=2.8, y=34.2, h=4.6, head='round', fill='dark', dark=0x2b2925, trim=.4, proud=.2, key=.6, reveal=1.0)], C)
        for u in (.75, 2.2, 8.4, 9.85): pil(k, a, b, u, 33.2, 9.4, .95)
        if hi:
            o = nrm(a, b); m = lerp(a, b, .5)
            with k.at(m[0]-o[0]*.7, 34.2, m[1]-o[1]*.7, YAW(*o)): [k.f([(-1.4, .5*j, 0), (-1.4, .5*j+.42, .25), (1.4, .5*j+.42, .25), (1.4, .5*j, 0)], 0x8d8a80, 'carved', (0, .5, -1)) for j in range(9)]
    if clock:
        for yaw, dx, dz in ((270, -h-.62, 0), (0, 0, -h-.62)): k.clock(x0+dx, 39.4, z0+dz, 1.95, yaw, face=(.95, .93, .86), hand=0x15161a, rim=GOLD, glow='glow')
    k.run(p, [(.3, 42.6), (.3, 43.6), (0, 43.6)], C, 'carved'); k.cornice(p, 43.4, 1.4, 1.0, sh(C, 1.03), dentil=1.0); k.flat(p, 44.8, LEAD, 'lead-roof')
    n = 8 if hi == 0 else 24
    k.lathe(x0, z0, [(3.0, 44.8), (3.0, 53.2)], n, C, 'portland')
    for i in range(8):                                       # the round stage: pairs of columns standing out on the diagonals, openings between
        a = TAU*(i+.5)/8; d = i % 2
        for t in ((-.16, .16) if hi else (0,)): col_(k, x0+4.3*math.cos(a+t), z0+4.3*math.sin(a+t), 45.6, 7.4, .36, 6 if k.lod == 0 else 8)
        if hi:
            b = TAU*i/8
            with k.at(x0+3.02*math.cos(b), 46.2, z0+3.02*math.sin(b), math.degrees(b)+90): k.f([(-.75, 0, 0), (-.75, 4.3, 0), (-.4, 4.95, 0), (.4, 4.95, 0), (.75, 4.3, 0), (.75, 0, 0)], 0x2b2925, 'plain', (0, 0, -1)); [k.box(g*.75, g*1.0, 0, 5.1, -.2, .1, C, 'carved') for g in (-1, 1)]; k.box(-1, 1, 5.0, 5.35, -.28, .1, C, 'carved', '')
        with k.at(x0+4.3*math.cos(a), 44.8, z0+4.3*math.sin(a), math.degrees(a)+90): k.box(-1.1, 1.1, 0, .8, -.6, 1.2, C, 'carved')
    k.lathe(x0, z0, [(3.0, 53.0), (4.8, 53.0), (4.8, 53.8), (5.3, 54.3), (5.3, 54.7), (3.6, 54.8), (3.4, 56.2), (3.7, 56.4), (3.7, 56.8), (2.9, 56.9)], n, C, 'carved')
    if hi:
        for i in range(8): a = TAU*(i+.5)/8; k.lathe(x0+4.5*math.cos(a), z0+4.5*math.sin(a), [(.32, 54.7), (.2, 55.2), (.42, 55.7), (.3, 56.1), (.12, 56.4), (.18, 56.7), (0, 57)], 6, C, 'carved')
    k.lathe(x0, z0, [(2.9, 56.9), (3.0, 57.8), (2.7, 59.2), (1.7, 60.8), (1.05, 62.0), (.85, 63.2), (1.0, 63.4), (.7, 63.7)], n if hi else 8, LEAD, 'lead-roof')
    k.lathe(x0, z0, [(.3, 63.7), (.75, 64.2), (.8, 64.9), (.55, 65.6), (.2, 66.1), (.35, 66.4), (0, 66.9)], 6 if hi == 0 else 12, GOLD, 'plain')


def dome(k, C):
    hi = k.lod; n = 16 if hi == 0 else 32 if hi == 1 else 64; a0 = PI/32
    k.lathe(0, 0, [(23.0, 28.2), (23.0, 32.4), (22.4, 33.0), (22.2, 36.6), (22.5, 36.8), (22.5, 37.4), (21.8, 37.8)], n, C, 'portland'); k.lathe(0, 0, [(21.8, 37.8), (16.6, 37.8)], n, sh(C, .9), 'carved')
    k.lathe(0, 0, [(16.6, 37.8), (16.6, 51.6)], n, sh(C, .93), 'portland', a0=a0)
    for i in range(32 if hi else 16):                        # the peristyle: thirty-two columns, every fourth bay walled with a niche
        a = TAU*i/(32 if hi else 16); col_(k, 20.6*math.cos(a), 20.6*math.sin(a), 38.6, 12.0, .72)
        if not hi: continue
        b = a+PI/32
        with k.at(0, 0, 0, math.degrees(b)+90):
            if i % 4 == 1:
                k.box(-1.45, 1.45, 37.8, 51.0, -20.75, -16, C, 'portland', 'bst'); O = [(-.8, 41), (-.8, 46), (-.55, 46.6), (0, 46.9), (.55, 46.6), (.8, 46), (.8, 41)]; k.f([(x, y, -20.78) for x, y in O], sh(C, .5), 'carved', (0, 0, -1)); k.box(-1.1, 1.1, 40.5, 40.95, -21.05, -20.7, C, 'carved', '')
            else:
                k.pane([(-.95, 41, -16.68), (-.95, 47.4, -16.68), (.95, 47.4, -16.68), (.95, 41, -16.68)], [(0, 1), (0, 0), (1, 0), (1, 1)], look=(0, 0, -1)); [k.box(g*.95, g*1.25, 40.6, 47.8, -16.95, -16.4, C, 'carved') for g in (-1, 1)]; k.box(-1.25, 1.25, 47.4, 47.9, -17.0, -16.4, C, 'carved', '')
    k.lathe(0, 0, [(16.4, 50.6), (21.4, 50.6), (21.4, 51.8), (21.9, 52.0), (21.9, 52.3), (22.6, 52.7), (22.6, 53.1), (21.7, 53.2), (16.2, 53.3)], n, C, 'carved'); k.lathe(0, 0, [(21.4, 37.8), (21.4, 38.6), (19.8, 38.6)], n, C, 'carved')
    k.balustrade(ring(0, 0, 21.4, 21.4, n, 0), 53.2, 1.7, C, gap=1.1, pier=4.2, t=.4, plain=True)
    k.lathe(0, 0, [(16.4, 53.2), (16.4, 60.6), (16.9, 60.8), (17.3, 61.4), (17.3, 61.8), (16.6, 62.2)], n, C, 'portland')
    if hi:
        for i in range(32):
            with k.at(0, 0, 0, 360*(i+.5)/32): k.box(-1.22+.0, -.82, 55, 60.2, -16.75, -16, C, 'carved', 's'); k.box(.82, 1.22, 55, 60.2, -16.75, -16, C, 'carved', 's'); k.pane([(-.6, 56.8, -16.5), (-.6, 58.8, -16.5), (.6, 58.8, -16.5), (.6, 56.8, -16.5)], [(0, 1), (0, 0), (1, 0), (1, 1)], look=(0, 0, -1)); k.f([(-.72, 56.65, -16.45), (-.72, 58.95, -16.45), (.72, 58.95, -16.45), (.72, 56.65, -16.45)], sh(C, .9), 'carved', (0, 0, -1))
    m = 5 if hi == 0 else 10 if hi == 1 else 16; prof = [(max(3.6, 16.7*math.cos(PI/2*t)**.92), 62.2+22.0*math.sin(PI/2*t)) for t in [i/m*.87 for i in range(m+1)]]; prof[-1] = (3.7, 84.0)
    N = 16 if hi == 0 else 64
    c = [sh(LEAD, 1.0+.05*math.sin(i*1.7)) for i in range(N)]; k.lathe(0, 0, prof, N, c, 'lead-roof', a0=0, bend=.02)
    if hi:                                                   # its thirty-two ribs, rolled in lead, and the lights between their feet
        for i in range(0, 32, 1 if k.q > 1 else 2):
            a = TAU*i/32; u = (-math.sin(a), 0, math.cos(a)); w = .30
            for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
                P = lambda q, y, s, e: (q*math.cos(a)*(1+e/max(q, 1))+u[0]*s*w*(.45+.55*q/16.7), y+e*.4, q*math.sin(a)*(1+e/max(q, 1))+u[2]*s*w*(.45+.55*q/16.7)); L = (math.cos(a), .4, math.sin(a))
                k.f([P(r0, y0, -1, .28), P(r1, y1, -1, .28), P(r1, y1, 1, .28), P(r0, y0, 1, .28)], sh(LEAD, 1.08), 'lead-roof', L)
                for s in (-1, 1): k.f([P(r0, y0, s, -.1), P(r1, y1, s, -.1), P(r1, y1, s, .28), P(r0, y0, s, .28)], sh(LEAD, .82), 'lead-roof', mul(u, s))
    k.lathe(0, 0, [(3.7, 84.0), (4.7, 84.1), (4.9, 84.5), (4.9, 84.9), (3, 84.9)], 8 if hi == 0 else 24, C, 'carved'); k.balustrade(ring(0, 0, 4.6, 4.6, 8 if hi == 0 else 16, 0), 84.9, 1.1, C, gap=.5, pier=2, t=.18) if hi else None
    k.lathe(0, 0, [(2.7, 84.9), (2.7, 94.0)], 8 if hi == 0 else 16, sh(C, .95), 'portland')
    for i in range(4):
        with k.at(0, 0, 0, 90*i):
            if hi:
                k.f([(-.7, 86.4, -2.74), (-.7, 91, -2.74), (-.35, 91.6, -2.74), (.35, 91.6, -2.74), (.7, 91, -2.74), (.7, 86.4, -2.74)], 0x2b2925, 'plain', (0, 0, -1))
                k.box(-1.6, 1.6, 84.9, 86.2, -3.9, -2, C, 'carved'); [col_(k, g*1.2, -3.4, 86.2, 6.0, .3, 8) for g in (-1, 1)]; k.box(-1.65, 1.65, 92.2, 93.2, -3.9, -2, C, 'carved', ''); k.f([(-1.75, 93.2, -4.0), (0, 94.1, -4.0), (1.75, 93.2, -4.0)], C, 'carved', (0, 0, -1)); [k.f([(g*1.75, 93.2, -4), (0, 94.1, -4), (0, 94.1, -2), (g*1.75, 93.2, -2)], C, 'carved', (g, 2, 0)) for g in (-1, 1)]
    k.lathe(0, 0, [(3.0, 94.0), (3.1, 94.6), (2.6, 94.8), (2.4, 96.6), (2.7, 96.8), (2.6, 97.4)], 8 if hi == 0 else 16, C, 'carved'); k.lathe(0, 0, [(2.6, 97.4), (2.4, 98.8), (1.7, 100.2), (.8, 101.0), (.5, 102.2)], 8 if hi == 0 else 16, LEAD, 'lead-roof')
    k.sphere(0, 103.4, 0, 1.15, 8 if hi == 0 else 16, GOLD, 'plain'); k.box(-.18, .18, 104.4, 111, -.18, .18, GOLD, 'plain', ''); k.box(-.18, .18, 107.6, 108.0, -1.7, 1.7, GOLD, 'plain', '')


TREES = [(x, z) for x in (9.9, 21.36, 33.17, 44.65, 56.0, 67.42) for z in (-151.0, -92.95)]   # where Parliament Square's stand


def planes(k):
    """The square's London planes, 11 m high: trees.py's own, half the size, in three shapes, each turned its own way."""
    import random, trees as t
    s = dict(t.BROAD['plane-tree'], cards=(2.2, 25), size=(1.95, .69)); M = []   # 500 triangles at most
    for i in range(3 if k.lod else 2):
        rng = random.Random(f'parliament-square-{i}'); o = t.broad(t.broad_plan(rng, s), s, t.FULL if k.lod else t.FAR, rng); t.fit(o, 'plane-tree', t.FULL if k.lod else t.FAR); M.append(o)
    for i, (x, z) in enumerate(TREES):
        o = M[(i*2+i//3) % len(M)]
        with k.at(x, 0, z, (i*137.5) % 360, .5):
            z0 = k.put((0, 0, 0)); v = [NP(k.put(p), unit(sub(k.put(n), z0))) for (p, c), n in zip(o.v, o.vn)]
            for m in ('sway', 'leaves'): k.faces += [(m, [v[j-1] for j in f], [o.v[j-1][1] for j in f], [o.vt[j-1] for j in f], False) for f in o.faces[m]]


def abbey(k):
    C = k.col = (.79, .755, .66); hi = k.lod; r = k.rnd; Z = [dict(), dict(yaw=180, mx=True)]; w = 7.2; ZA = 17.2; YA, YC = 15.2, 30.6; T = .16 if hi else 0; G = (.62, .64, .68)
    k.lite = k.tier == 2
    win = lambda c, wd, y, h, n=2, **q: dict(dict(c=c, w=wd, y=y, h=h, head='point', fill='glass', lights=n, mullion=.13, trim=.22, proud=.12, reveal=.6, tint=G), **q)
    def body(x0, x1, bays):
        """One side of a run of the church: aisle, buttresses with their pinnacles, flyers and the clerestory."""
        L = x1-x0; b = L/bays; ops = [win(b*(i+.5), 2.7, 5.6, 4.6) for i in range(bays)]
        k.wall((x0, -ZA), (x1, -ZA), -1, YA, ops, C, rcol=sh(C, .8)); k.run([(x0, -ZA), (x1, -ZA)], [(.3, -1), (.3, 1.6), (0, 1.9)], sh(C, .85), closed=False, cap=False); k.run([(x0, -ZA), (x1, -ZA)], [(0, 13.4), (.25, 13.6), (.25, 13.9), (0, 14.0)], C, 'carved', closed=False, cap=False)
        k.crenels([(x0, -ZA), (x1, -ZA)], YA, 1.0, 1.1, .8, .4, C, closed=False)
        k.f([(x0, YA-.6, -ZA), (x0, YA+3.0, -w), (x1, YA+3.0, -w), (x1, YA-.6, -ZA)], (.47, .50, .54), 'lead-roof', (0, 1, -.3))
        k.wall((x0, -w), (x1, -w), YA+2, YC, [win(b*(i+.5), 2.9, 20.2, 6.0) for i in range(bays)], C, rcol=sh(C, .8)); k.run([(x0, -w), (x1, -w)], [(0, YC-.7), (.3, YC-.4), (.3, YC), (0, YC)], C, 'carved', closed=False, cap=False); k.crenels([(x0, -w), (x1, -w)], YC, 1.0, 1.1, .8, .4, C, closed=False)
        for i in range(bays+1):
            x = x0+b*i
            if i in (0, bays) and (x in (4.5, 33.5, -64)): continue
            buttress(k, x, -ZA, 0, -1, 1.35, [(6.5, 2.7), (13.5, 2.0), (17.6, 1.5)], C); k.box(x-.65, x+.65, 17.0, 18.6, -ZA-1.5, -ZA+.3, C, 'portland') if hi else None; k.pinnacle(x, -ZA-.6, 18.4 if hi else 17, 6.2 if hi else 7.6, 1.15, C)
            flyer(k, (x, 27.6, -w), (x, 19.0, -ZA+.2), .6, .6, 2.6); flyer(k, (x, 21.8, -w), (x, 15.6, -ZA+.4), .5, .5, 1.6) if hi else None
            k.box(x-.45, x+.45, YA+2, YC, -w-.55, -w, C, 'portland', 'bs'); k.pinnacle(x, -w-.25, YC, 3.4, .8, C, False) if k.q > 1 else None
    for q in Z:
        with k.at(**q): body(-64, 4.5, 11); body(33.5, 58, 4)
    for x0, x1, hp in ((-66, 12, 0), (26, 61, 4)): k.hip(x0, x1, -w-.1, w+.1, YC-.2, 7.6, hp, 'x', SLATE, 'slate-roof', C)
    # The transepts: rose windows between tall turrets, a row of deep porches on the north.
    xa, xb, xc = 4.5, 33.5, 19.
    for s_, q in enumerate(Z):
        with k.at(**q):
            zf = -33.5
            for g in (-1, 1):
                xs = xc+g*7.3; e = xc+g*14.5
                a, b = ((e, -ZA), (e, zf)) if g < 0 else ((e, zf), (e, -ZA)); k.wall(a, b, -1, YA, [win((3.4 if True else 0)+6.2*i+(.6), 2.6, 5.6, 4.6) for i in range(2)], C)
                a, b = ((e, zf), (xs, zf)) if g < 0 else ((xs, zf), (e, zf)); k.wall(a, b, -1, YA+1, [win(3.6, 2.6, 8.8, 3.0), dict(c=3.6, w=2.6, y=.2, h=3.4, head='point', fill='dark', dark=0x33251a, trim=.6, proud=.35, reveal=1.4)], C) if s_ == 0 else k.wall(a, b, -1, YA+1, [win(3.6, 2.6, 6.8, 4.4)], C)
                a, b = ((xs, -w-.3), (xs, zf)) if g < 0 else ((xs, zf), (xs, -w-.3)); k.wall(a, b, YA, YC, [win((3.6 if g > 0 else 4.2)+6.6*i, 2.9, 20.2, 6.0) for i in range(4)][:4], C)
                q0 = (min(e, xs), max(e, xs)); k.f([(e, YA-.4, -ZA), (xs, YA+3, -ZA), (xs, YA+3, zf), (e, YA-.4, zf)], (.47, .50, .54), 'lead-roof', (g*.3, 1, 0)); k.crenels(([(e, -ZA), (e, zf)] if g < 0 else [(e, zf), (e, -ZA)]), YA, 1, 1.1, .8, .4, C, closed=False)
                for z in ((zf+.6, zf+7.4) if hi else (zf+.6,)): flyer(k, (xs, 27.2, z), (e, 18.6, z), .6, .6, 2.4); buttress(k, e, z, g, 0, 1.3, [(6.5, 2.0), (13.5, 1.5), (17.6, 1.1)], C); k.pinnacle(e+g*.3, z, 17.6, 6.2, 1.15, C)
                # the turret beside the gable
                tx = xc+g*7.9; n = 8; k.lathe(tx, zf-.2, [(1.75, -1), (1.75, 2), (1.55, 2.4), (1.55, 16), (1.7, 16.2), (1.5, 16.6), (1.5, 30.6), (1.75, 30.9), (1.75, 31.4), (1.4, 31.5), (1.4, 36.2), (1.65, 36.5), (1.65, 37), (1.3, 37.1), (.12, 44.2)], n if hi else 5, C, 'portland', bend=.25)
                if hi:
                    for i in range(8):
                        for y, hh in ((18.5, 4.5), (25, 4), (32.3, 3)):
                            with k.at(tx, 0, zf-.2, 45*i): ap = 1.5*math.cos(PI/8)*(1 if y < 32 else .935); k.f([(-.28, y, -ap-.02), (-.28, y+hh-.5, -ap-.02), (0, y+hh, -ap-.02), (.28, y+hh-.5, -ap-.02), (.28, y, -ap-.02)], sh(C, .5), 'carved', (0, 0, -1))
                    k.lathe(tx, zf-.2, [(.1, 43.6), (.35, 44.2), (0, 45)], 6, C, 'carved')
            a, b = (xc-7.3, zf), (xc+7.3, zf)
            k.wall(a, b, -1, 16.4, [dict(c=7.3, w=4.0, y=0, h=4.6, head='point', fill='dark', dark=0x33251a, trim=.9, proud=.5, reveal=2.0, lights=2, mullion=.35)] if s_ == 0 else [win(7.3, 5, 6, 4.5, 4)], C)
            k.wall(a, b, 16.4, YC, [], C); k.run([a, b], [(0, 11.6), (.35, 11.9), (.35, 12.2), (0, 12.3)], C, 'carved', closed=False, cap=False); k.run([a, b], [(0, 16.2), (.3, 16.4), (.3, 16.8), (0, 16.9)], C, 'carved', closed=False, cap=False)
            if hi:                                           # an arcade of little arches between door and rose
                for i in range(8): x = xc-6.1+12.2*i/7; k.f([(x-.6, 12.7, zf-.05), (x-.6, 14.9, zf-.05), (x, 15.8, zf-.05), (x+.6, 14.9, zf-.05), (x+.6, 12.7, zf-.05)], sh(C, .5), 'carved', (0, 0, -1)); k.bar((x-.87, 12.4, zf-.15), (x-.87, 15.2, zf-.15), .1, 5, C, 'carved')
            with k.at(xc, 23.4, zf, 0): rose(k, 5.1, 16, C, (.30, .36, .52))
            k.pediment(a, b, YC, 8.2, .5, 3, C, rake=.45, tmat='portland', roof='slate-roof', rcol=SLATE)
            if hi:
                with k.at(xc, 33.6, zf-.1, 0): rose(k, 1.3, 8, C, (.12, .13, .16))
                for g in (-1, 1): [k.f([(xc+g*x-.4, 31.2, zf-.05), (xc+g*x-.4, 32.6-.25*x+1, zf-.05), (xc+g*x, 33.3-.25*x+1, zf-.05), (xc+g*x+.4, 32.6-.25*x+1, zf-.05), (xc+g*x+.4, 31.2, zf-.05)], sh(C, .5), 'carved', (0, 0, -1)) for x in (2.4, 3.6)]
                k.pinnacle(xc, zf+.2, 38.6, 3.4, .7, C, False)
            k.hip(xc-w-.1, xc+w+.1, zf+.6, -5, YC-.2, 7.6, 0, 'z', SLATE, 'slate-roof', C)
            if s_ == 0:                                      # the gabled porches
                for x, ww, hh in ((xc, 6.2, 9.4), (xc-10.9, 4.6, 7.4), (xc+10.9, 4.6, 7.4)):
                    k.pediment((x-ww/2, zf-.9), (x+ww/2, zf-.9), hh-2.2 if ww < 6 else hh-2.0, ww*.62, .3, .9, C, rake=.3, roof='carved', rcol=C) if hi else None
                    for g in (-1, 1): k.box(x+g*ww/2-.45, x+g*ww/2+.45, -1, hh-1.6, zf-1.1, zf, C, 'portland', 'bs'); k.pinnacle(x+g*ww/2, zf-.6, hh-1.6, 3.6, .8, C, False)
    # The low lantern over the crossing.
    p = rect(xc-7, xc+7, -7, 7)
    for a, b in zip(p, p[1:]+p[:1]): k.wall(a, b, 29, 39.4, [win(3.8, 2.2, 34.6, 2.4), win(10.2, 2.2, 34.6, 2.4)], C)
    k.run(p, [(0, 38.6), (.3, 38.8), (.3, 39.4), (0, 39.4)], C, 'carved'); k.crenels(p, 39.4, 1, 1.1, .8, .4, C); k.hip(xc-6.8, xc+6.8, -6.8, 6.8, 39.3, 2.2, 6.7, 'x', LEAD, 'lead-roof'); [k.pinnacle(xc+g*6.8, h*6.8, 39.4, 4, .9, C, False) for g in (-1, 1) for h in (-1, 1)]
    # Hawksmoor's west towers and the great window between them.
    for q in Z:
        with k.at(**q):
            x0, x1, z0, z1 = -74, -64, -14.2, -4.4; p = rect(x0, x1, z0, z1); xm, zm = (x0+x1)/2, (z0+z1)/2; S = [(-1, 18), (18, 31), (31, 45), (45, 60.5)]
            for i, (y0, y1) in enumerate(S):
                for j, (a, b) in enumerate(zip(p, p[1:]+p[:1])):
                    if j in (1, 2) and i == 0: k.wall(a, b, y0, y1, [], C); continue
                    m = math.dist(a, b)/2; op = [win(m, 3.0, y0+(6 if i == 0 else 3), (6.5, 5.6, 0, 8.2)[i], 2)] if i != 2 else [dict(c=m, w=2.6, y=35.6, h=2.4, head='round', fill='dark', dark=sh(C, .32), trim=.5, proud=.25, reveal=.5, hood='tri', hoodh=.6, hoodd=.3)]
                    if i == 3: op = [win(m-1.45, 2.0, 48, 7.4, 2, fill='dark', dark=0x2a2824), win(m+1.45, 2.0, 48, 7.4, 2, fill='dark', dark=0x2a2824)]
                    k.wall(a, b, y0, y1, op, C, rcol=sh(C, .8))
                    if hi:
                        for u in (1.95, 2*m-1.95):               # sunk panels up either side
                            for y in ([y0+1.6, y0+(y1-y0)*.55] if i else [3, 10]):
                                o = nrm(a, b); t = lerp(a, b, u/(2*m)); 
                                with k.at(t[0]+o[0]*.03, y, t[1]+o[1]*.03, YAW(*o)): hh = (y1-y0)*.36; k.f([(-.42, 0, 0), (-.42, hh-.6, 0), (0, hh, 0), (.42, hh-.6, 0), (.42, 0, 0)], sh(C, .68), 'carved', (0, 0, -1))
                k.run(p, [(0, y1-.7), (.55, y1-.35), (.55, y1), (.2, y1+.15), (0, y1+.15)], C, 'carved')
            for cx in (x0, x1):
                for cz in (z0, z1):                          # the clasping buttresses, drawn in as they climb, to the pinnacles
                    gx, gz = (1 if cx == x1 else -1), (1 if cz == z1 else -1)
                    for y0, y1, e in ((-1, 18, .95), (18, 31, .8), (31, 45, .65), (45, 61, .5)):
                        k.box(cx-gx*1.2, cx+gx*e, y0, y1, cz-gz*1.2, cz+gz*e, C, 'portland', 'bt'); k.f([(cx-gx*1.2, y1, cz-gz*1.2), (cx+gx*e, y1, cz-gz*1.2), (cx+gx*e, y1, cz+gz*e), (cx-gx*1.2, y1, cz+gz*e)], sh(C, 1.03), 'carved', (0, 1, 0)); k.run(rect(min(cx-gx*1.2, cx+gx*e), max(cx-gx*1.2, cx+gx*e), min(cz-gz*1.2, cz+gz*e), max(cz-gz*1.2, cz+gz*e)), [(0, y1-.6), (.2, y1-.3), (.2, y1), (0, y1)], C, 'carved') if hi else None
                    k.pinnacle(cx-gx*.3, cz-gz*.3, 61, 8.4, 1.7, C)
            k.crenels(p, 60.6, 1.5, 1.0, .75, .4, C) if hi else None; k.flat(p, 60.6, LEAD, 'lead-roof')
            for a, b in zip(p, p[1:]+p[:1]): m = lerp(a, b, .5); k.pinnacle(m[0], m[1], 61.4, 3.6, .7, C, False) if hi else None
    a, b = (-72.6, 4.6), (-72.6, -4.6); L = 9.2
    k.wall(a, b, -1, 31, [dict(c=4.6, w=4.0, y=0, h=4.4, head='point', fill='dark', dark=0x33251a, trim=.8, proud=.4, reveal=1.8), dict(c=4.6, w=6.6, y=13, h=10.2, head='point', fill='glass', lights=7, transoms=(.36, .7), trim=.45, proud=.2, reveal=.8, mullion=.16, tint=G)][1:], C); k.box(-73.6, -72.6, -1, 9.6, -4.6, 4.6, C, 'portland', 'be')
    with k.at(-73.62, 0, 0, 270):
        O = [(-1.8, 0), (-1.8, 4), (-1.3, 5.7), (0, 7), (1.3, 5.7), (1.8, 4), (1.8, 0)]; k.f([(x, y, -.03) for x, y in O], 0x33251a, 'plain', (0, 0, -1))
        for (u0, v0), (u1, v1) in zip(O, O[1:] if hi else []): k.bar((u0, v0, -.12), (u1, v1, -.12), .28, 6, C, 'carved')
        if hi: [k.box(x-.03, x+.03, 0, 4.2, -.09, 0, 0x1c140e, 'plain') for x in (-1.2, -.6, 0, .6, 1.2)]; [k.f([(x-.42, 7.6, -.03), (x-.42, 8.6, -.03), (x, 9.1, -.03), (x+.42, 8.6, -.03), (x+.42, 7.6, -.03)], sh(C, .5), 'carved', (0, 0, -1)) for x in [-3.8+1.27*i for i in range(7)]]
    k.crenels([(-73.6, 4.6), (-73.6, -4.6)], 9.6, .9, .8, .6, .35, C, closed=False); k.pediment((-72.6, 4.6), (-72.6, -4.6), 31, 6.4, .4, 8, C, rake=.4, roof='slate-roof', rcol=SLATE); k.run([a, b], [(0, 30.4), (.3, 30.6), (.3, 31), (0, 31)], C, 'carved', closed=False, cap=False)
    lady(k, C, win); margaret(k, C, win); square(k, C)


def lady(k, C, win):
    """Henry VII's chapel: all window between octagonal turrets with ribbed domes, under a lace of battlements."""
    hi = k.lod; D = sh(C, 1.04); ap = [(76.5+8.6*math.cos(a), 8.6*math.sin(a)) for a in [math.radians(t) for t in (-67.5, -22.5, 22.5, 67.5)]]; pl = [(58, -8.6), (64.2, -8.6), (70.4, -8.6)]+ap+[(70.4, 8.6), (64.2, 8.6), (58, 8.6)]; outer = offset(pl, 0, False)
    G = (.62, .64, .68)
    for a, b in zip(pl, pl[1:]):
        L = math.dist(a, b); w = L-2.1; k.wall(a, b, -1, 11, [win(L/2, w, 3.2, 5.2, 4, transoms=(.5,))], D, mat='carved', rcol=sh(D, .8)); q = offset([a, b], -2.6, False); L2 = math.dist(*q); k.wall(q[0], q[1], 11, 23, [win(L2/2, max(1.8, L2-1.9), 14.2, 5.0, 4, transoms=(.5,))], D, mat='carved', rcol=sh(D, .8))
        if hi:
            for y, h, e in ((1.2, 1.4, 0), (9.6, 1.2, 0), (21.3, 1.3, -2.6)):   # bands of tracery panels
                m = max(2, round(L/.9)); q_ = offset([a, b], e+.04, False); o = nrm(a, b)
                for i in range(m): t0, t1 = lerp(q_[0], q_[1], (i+.14)/m), lerp(q_[0], q_[1], (i+.86)/m); tm = lerp(t0, t1, .5); k.f([(t0[0], y, t0[1]), (t0[0], y+h*.6, t0[1]), (tm[0], y+h, tm[1]), (t1[0], y+h*.6, t1[1]), (t1[0], y, t1[1])], sh(D, .62), 'carved', (o[0], 0, o[1]))
    k.run(pl, [(.3, -1), (.3, .8), (0, 1)], C, 'portland', closed=False, cap=False); q = offset(pl, -2.6, False)
    for y, p in ((11, pl), (23, q)): k.run(p, [(0, y-.4), (.3, y-.2), (.3, y+.2), (-.4, y+.2)], D, 'carved', closed=False, cap=False); k.crenels(p, y+.2, 1.2, .7, .5, .3, D, 'carved', closed=False) if hi else None
    for i in range(len(pl)-1): k.f([(pl[i][0], 10.8, pl[i][1]), (q[i][0], 11.6, q[i][1]), (q[i+1][0], 11.6, q[i+1][1]), (pl[i+1][0], 10.8, pl[i+1][1])], LEAD, 'lead-roof', (0, 1, 0))
    k.flat(q+[], 22.9, LEAD, 'lead-roof'); k.hip(57, 74, -5.4, 5.4, 22.9, 3.0, 2, 'x', LEAD, 'lead-roof', D)
    for i, (x, z) in enumerate(pl):
        if i in (0, len(pl)-1): continue
        if not hi: k.lathe(x, z, [(1.15, -1), (1.1, 16), (0, 20.4)], 5, D, 'carved')
        else: k.lathe(x, z, [(1.25, -1), (1.25, 1.5), (1.05, 1.8), (1.05, 6.5), (1.2, 6.7), (1.05, 7), (1.05, 14.6), (1.3, 14.9), (1.3, 15.4), (1.0, 15.5)], 8, D, 'carved'); k.lathe(x, z, [(1.0, 15.5), (1.12, 16.4), (.85, 17.5), (.35, 18.5), (.16, 19.6), (.34, 19.9), (0, 20.4)], 8, sh(D, .95), 'carved')
        if hi:
            for j in range(8):
                with k.at(x, 0, z, 45*j): p_ = 1.05*math.cos(PI/8)+.015; [k.f([(-.26, y, -p_), (-.26, y+h-.4, -p_), (0, y+h, -p_), (.26, y+h-.4, -p_), (.26, y, -p_)], sh(D, .58), 'carved', (0, 0, -1)) for y, h in ((2.3, 3.6), (7.6, 2.8), (11.2, 2.8))]
        flyer(k, (q[i][0], 19.6, q[i][1]), (x, 14.6, z), .35, .4, 1.2, D)


def margaret(k, C, win):
    """St Margaret's, beside it: a low white Perpendicular church and its square tower."""
    D = (.84, .82, .76); hi = k.lod; x0, x1, z0, z1 = 2, 42, -65, -51.4; B = 7; b = (x1-x0)/B
    p = rect(x0, x1, z0, z1)
    for i, (a, q) in enumerate(zip(p, p[1:]+p[:1])):
        L = math.dist(a, q); long_ = L > 20; k.wall(a, q, -1, 9.2, [win(b*(j+.5), 3.1, 2.8, 3.2, 3) for j in range(B)] if long_ else [win(L/2, 4.6, 3, 4.0, 5, transoms=(.5,))], D, rcol=sh(D, .8)); o = nrm(a, q)
        if long_: [buttress(k, *lerp(a, q, j/B), o[0], o[1], .8, [(4, 1.2), (8, .8)], D) for j in range(B+1)]
    k.run(p, [(.2, -1), (.2, .9), (0, 1.1)], sh(D, .9)); k.run(p, [(0, 8.8), (.25, 9), (.25, 9.3), (0, 9.4)], D, 'carved'); k.crenels(p, 9.2, .9, .9, .65, .35, D)
    zc, h = (z0+z1)/2, 3.9; k.flat(p, 9.3, LEAD, 'lead-roof')
    for g in (0, 1): a, q = ((x0+1, zc-h), (x1-1, zc-h)) if not g else ((x1-1, zc+h), (x0+1, zc+h)); k.wall(a, q, 9.3, 14.6, [win((j+.5)*38/B, 2.7, 10.6, 1.8, 3) for j in range(B)], D); k.crenels([a, q], 14.6, .8, .9, .65, .35, D, closed=False)
    k.wall((x1-1, zc-h), (x1-1, zc+h), 9.3, 15.4, [], D); k.wall((x0+1, zc+h), (x0+1, zc-h), 9.3, 15.4, [], D); k.hip(x0+1, x1-1, zc-h+.3, zc+h-.3, 14.6, 1.7, 0, 'x', LEAD, 'lead-roof', D)
    t = rect(-4, 2.6, -62, -55.2)
    for a, q in zip(t, t[1:]+t[:1]): L = math.dist(a, q); k.wall(a, q, -1, 25, [win(L/2, 2.4, 17.5, 3.6, 2, fill='dark', dark=0x2a2824), win(L/2, 2.2, 6, 3.5, 2)], D)
    for y in (12, 25): k.run(t, [(0, y-.5), (.3, y-.2), (.3, y+.1), (0, y+.2)], D, 'carved')
    k.crenels(t, 25.1, 1.0, .8, .6, .35, D); k.flat(t, 25.1, LEAD, 'lead-roof'); [k.pinnacle(x, z, 25, 4.4, 1.0, D) for x in (-3.6, 2.2) for z in (-61.6, -55.6)]; k.clock(-.7, 15, -62.12, 1.15, 0, face=(.12, .2, .4), hand=GOLD, rim=GOLD)


def square(k, C):
    """Parliament Square: its lawn and paving, the statues round it, and its trees at their mapped places."""
    PV, hi = (.70, .68, .64), k.lod; k.box(2, 82, -.4, .05, -154, -90, PV, 'paving'); L = rect(7, 77, -149, -95); k.run(L, [(.25, .05), (.25, .17), (-.05, .17), (-.05, .1)], sh(PV, 1.1), 'carved')
    nx, nz = (7, 5) if hi else (2, 2)
    for i in range(nx):
        for j in range(nz): x0, x1, z0, z1 = 7+70*i/nx, 7+70*(i+1)/nx, -149+54*j/nz, -149+54*(j+1)/nz; k.f([(x0, .13, z0), (x0, .13, z1), (x1, .13, z1), (x1, .13, z0)], sh((.34, .47, .20), 1.05 if (i+j) % 2 else .97), 'lawn', (0, 1, 0))
    for i, (x, z, yaw, h) in enumerate(STATUES):
        with k.at(x, 0, z, yaw):
            k.prism(rect(-1.5, 1.5, -1.5, 1.5), .05, .3, sh(C, .9), 'carved'); k.prism(rect(-.95, .95, -.95, .95), .3, .7, C, 'carved'); k.loft([[(a, y, b) for a, b in rect(-q, q, -q, q)] for y, q in ((.7, .82), (.9, .72), (h-.35, .68), (h-.2, .85), (h, .85))], C, 'carved', cap1=True)
            with k.at(0, h, 0, 0, 3.4 if h > 3 else 2.6): st.stand(k, (24, 420, 1300)[k.lod], 0x3a3d36, 'bronze', robe=i % 3 == 1, seed=i+40)
    if hi and k.q > 1:
        for i in range(8):                                   # benches, facing the lawn
            x = 14+8*i; 
            with k.at(x, .05, -152, 180): [k.box(-.9, .9, .42+.0*j, .46, -.25+.17*j, -.11+.17*j, 0x6b4a2f, 'timber', '') for j in range(3)]; [k.box(-.9, .9, .6+.17*j, .73+.17*j, .27+.03*j, .31+.03*j, 0x6b4a2f, 'timber', '') for j in range(2)]; [k.box(g*.8-.05, g*.8+.05, 0, .42, -.22, .28, 0x22262a, 'plain') for g in (-1, 1)]
    planes(k)


STATUES = [(4, -110, 90, 2.7), (4, -134, 90, 2.7), (79, -122, 270, 3.7), (79, -105, 270, 2.7), (79, -139, 270, 2.7)]


def southwark(k):
    """A cross-shaped church of flint and pale stone, its west front to the north (-z) and its altar to the south."""
    k.col = C = (.71, .68, .60); F = (.52, .505, .47); FL = 'flint'; hi = k.lod; X = dict(mx=True); Wv, Xa = 4.7, 10.6; G = (.6, .62, .66)
    win = lambda c, wd, y, h, n=2, **q: dict(dict(c=c, w=wd, y=y, h=h, head='point', fill='glass', lights=n, mullion=.12, trim=.24, proud=.1, reveal=.5, tint=G, sill=.15, rmat='carved'), **q)
    def side(z0, z1, bays, m):
        """The east-facing side (+x) of a run: aisle, buttresses, flyers, clerestory."""
        L = z1-z0; b = L/bays; k.wall((Xa, z0), (Xa, z1), -1, 9, [win(b*(i+.5), 2.0, 3.2, 2.8, 3 if m else 2) for i in range(bays)], F, FL, rcol=C); k.run([(Xa, z0), (Xa, z1)], [(.22, -1), (.22, .9), (0, 1.15)], C, closed=False, cap=False); k.run([(Xa, z0), (Xa, z1)], [(0, 8.5), (.22, 8.7), (.22, 9.0), (0, 9.05)], C, 'carved', closed=False, cap=False)
        k.crenels([(Xa, z0), (Xa, z1)], 9, .8, .9, .6, .35, C, closed=False); k.f([(Xa, 8.7, z0), (Wv, 11.6, z0), (Wv, 11.6, z1), (Xa, 8.7, z1)], LEAD, 'lead-roof', (.4, 1, 0))
        k.wall((Wv, z0), (Wv, z1), 11, 17, [win(b*(i+.5), 1.9, 12.6, 1.8, 3 if m else 2) for i in range(bays)], F, FL, rcol=C); k.run([(Wv, z0), (Wv, z1)], [(0, 16.6), (.22, 16.8), (.22, 17.1), (0, 17.1)], C, 'carved', closed=False, cap=False); k.crenels([(Wv, z0), (Wv, z1)], 17, .8, .9, .6, .35, C, closed=False)
        for i in range(bays+1):
            z = z0+b*i
            if abs(z) < 8: continue
            z = min(max(z, z0+.5), z1-.5) if i in (0, bays) else z; buttress(k, Xa, z, 1, 0, .85, [(4.2, 1.5), (8.4, 1.0)], C); k.pinnacle(Xa+.3, z, 9.0, 2.9, .75, C, k.lod > 1); flyer(k, (Wv, 15.6, z), (Xa, 10.4, z), .4, .45, 1.3); k.box(Wv, Wv+.3, 11, 17, z-.3, z+.3, C, 'portland', 'bw'); 
    for q in ({}, X):
        with k.at(**q):
            side(-39.6, -6.2, 6, 0); side(6.2, 27, 4, 1)
            # transept: its gable to the side, a great window in it
            p = [(-6.2, 6.2)]; zf = 6.; xe = 18.4
            k.wall((xe, -zf), (xe, zf), -1, 17, [win(6, 5.4, 5.0, 5.2, 5, transoms=(.45,))], F, FL, rcol=C); k.pediment((xe, -zf), (xe, zf), 17, 6.4, .3, 1.0, C, rake=.35, tym=F, tmat=FL, roof='slate-roof', rcol=SLATE)
            for g in (-1, 1): a, b = ((5.4, -zf), (xe, -zf)) if g < 0 else ((xe, zf), (5.4, zf)); k.wall(a, b, -1, 17, [win(9.0 if g < 0 else 4.0, 2.2, 11.5, 2.2, 2)], F, FL, rcol=C); k.crenels([a, b], 17, .8, .9, .6, .35, C, closed=False); buttress(k, xe, g*5.6, 1, 0, .9, [(6, 1.4), (12, 1.0), (16, .6)], C); k.pinnacle(xe-.2, g*5.7, 17, 4.4, .9, C)
            k.run([(5.4, -zf), (xe, -zf), (xe, zf), (5.4, zf)], [(.22, -1), (.22, .9), (0, 1.15)], C, closed=False, cap=False); k.hip(5, xe-.6, -5.7, 5.7, 17, 6.3, 0, 'x', SLATE, 'slate-roof', F, FL)
            if hi:
                with k.at(xe, 19.4, 0, 90): rose(k, .85, 6, C, (.3, .34, .42))
    k.hip(-4.7, 4.7, -39.4, -5, 17, 6.4, 0, 'z', SLATE, 'slate-roof', F, FL); k.hip(-4.7, 4.7, 5, 26.8, 17, 6.4, 0, 'z', SLATE, 'slate-roof', F, FL)
    # The west front, to the north: a five-light window over a moulded door, turrets either side.
    zf = -39.6; k.wall((-Wv, zf), (Wv, zf), -1, 17, [win(Wv, 5.2, 7.2, 5.0, 5, transoms=(.42,))], F, FL, rcol=C)
    for g in (-1, 1): a, b = ((-Xa, zf), (-Wv, zf)) if g < 0 else ((Wv, zf), (Xa, zf)); k.wall(a, b, -1, 9, [win(2.95, 2.0, 3.6, 2.4, 3)], F, FL, rcol=C); k.f([(g*Wv, 9, zf), (g*Wv, 11.6, zf), (g*Xa, 9, zf)], F, FL, (0, 0, -1)); k.lathe(g*5.1, zf-.1, [(1.0, -1), (1.0, 1.2), (.85, 1.5), (.85, 17), (1.05, 17.2), (1.05, 17.6), (.8, 17.7), (.8, 20.4), (1.0, 20.6), (1.0, 21), (.75, 21), (.08, 24.8)], 8, C, 'portland')
    with k.at(0, 0, zf-.02, 0):
        k.box(-2.4, 2.4, -1, 5.8, -.7, 0, C, 'portland', 'bs'); O = [(-1.4, 0), (-1.4, 2.6), (-1.0, 3.9), (0, 4.8), (1.0, 3.9), (1.4, 2.6), (1.4, 0)]; k.f([(x, y, -.72) for x, y in O], 0x3a2a1d, 'plain', (0, 0, -1)); [k.bar((*a, -.8), (*b, -.8), .16, 6, C, 'carved') for a, b in zip(O, O[1:])]; k.crenels([(-2.4, -.7), (2.4, -.7)], 5.8, .5, .5, .35, .3, C, closed=False)
    k.pediment((-Wv, zf), (Wv, zf), 17, 6.4, .3, 1, C, rake=.35, tym=F, tmat=FL, roof='slate-roof', rcol=SLATE); k.pinnacle(0, zf, 23.4, 2.0, .5, C, False)
    # The tower.
    p = rect(-5.7, 5.7, -5.9, 5.5)
    for a, b in zip(p, p[1:]+p[:1]):
        k.wall(a, b, 16.5, 24.6, [], F, FL); k.wall(a, b, 24.6, 32.4, [win(c, 2.1, 26.2, 3.0, 2) for c in (3.4, 8.0)], F, FL, rcol=C); k.wall(a, b, 32.4, 41.6, [win(c, 2.3, 34.0, 4.4, 2, fill='dark', dark=0x2b2925) for c in (3.4, 8.0)], F, FL, rcol=C)
        if hi:
            o = nrm(a, b)
            for c in (3.4, 8.0):
                m = lerp(a, b, c/11.4)
                with k.at(m[0]-o[0]*.35, 34, m[1]-o[1]*.35, YAW(*o)): [k.f([(-1.1, .55*j, 0), (-1.1, .55*j+.42, .22), (1.1, .55*j+.42, .22), (1.1, .55*j, 0)], 0x77736a, 'carved', (0, .5, -1)) for j in range(8)]
            m = lerp(a, b, .5); 
    for y in (24.6, 32.4, 41.6): k.run(p, [(0, y-.35), (.35, y-.1), (.35, y+.15), (0, y+.35)], C, 'carved')
    if hi:                                                   # the parapet's chequer of flint and stone
        for a, b in zip(p, p[1:]+p[:1]):
            o = nrm(a, b)
            for j in range(18):
                for i in range(2):
                    if (i+j) % 2: t0, t1 = lerp(a, b, j/18), lerp(a, b, (j+1)/18); k.f([(t0[0]+o[0]*.02, 42.0+.6*i, t0[1]+o[1]*.02), (t0[0]+o[0]*.02, 42.6+.6*i, t0[1]+o[1]*.02), (t1[0]+o[0]*.02, 42.6+.6*i, t1[1]+o[1]*.02), (t1[0]+o[0]*.02, 42.0+.6*i, t1[1]+o[1]*.02)], C, 'carved', (o[0], 0, o[1]))
    k.prism(p, 41.6, 43.2, F, FL, top=False); k.crenels(p, 43.2, 1.0, .9, .65, .4, C); k.flat(p, 42, LEAD, 'lead-roof')
    for x, z in p: g, h = (1 if x > 0 else -1), (1 if z > 0 else -1); [k.box(x-g*1.0, x+g*.45, y0, y1, z-h*1.0, z+h*.45, C, 'portland', 'b') for y0, y1 in ((16.5, 43.4),)]; k.pinnacle(x-g*.25, z-h*.25, 43.4, 7.4, 1.5, C)
    k.bar((0, 42, 0), (0, 50.4, 0), .07, 6, 0xd9d9d4, 'plain')
    # The retrochoir at the south end: low, under four little gables.
    k.wall((Xa, 27), (Xa, 39.2), -1, 9.4, [win(3+3.1*i+.2, 1.0, 3, 3.6, 1) for i in range(3)], F, FL, rcol=C); k.wall((-Xa, 39.2), (-Xa, 27), -1, 9.4, [win(3+3.1*i, 1.0, 3, 3.6, 1) for i in range(3)], F, FL, rcol=C); w4 = Xa*2/4
    k.wall((Xa, 39.2), (-Xa, 39.2), -1, 9.4, [win(w4*(i+.5)+e, .85, 3+(.0 if e else 0), 3.6+(.5 if e == 0 else 0), 1) for i in range(4) for e in (-1.15, 0, 1.15)], F, FL, rcol=C); k.f([(-Wv, 9, 27), (-Wv, 17, 27), (Wv, 17, 27), (Wv, 9, 27)], F, FL, (0, 0, 1)); k.pediment((Wv, 27), (-Wv, 27), 17, 6.4, .3, 1, C, rake=.35, tym=F, tmat=FL, roof='slate-roof', rcol=SLATE)
    for i in range(4): x0 = -Xa+w4*i; k.hip(x0, x0+w4, 27, 39, 9.4, 3.4, 0, 'z', SLATE, 'slate-roof', F, FL); k.pediment((x0+w4, 39.2), (x0, 39.2), 9.4, 3.4, .25, .6, C, rake=.3, tym=F, tmat=FL, roof='slate-roof', rcol=SLATE)
    for i in range(5): buttress(k, min(max(-Xa+w4*i, -Xa+.4), Xa-.4), 39.2, 0, 1, .8, [(4, 1.3), (8.2, .8)], C); k.pinnacle(min(max(-Xa+w4*i, -Xa+.4), Xa-.4), 39.0, 9.4, 3.2, .75, C, k.lod > 1)
    k.run([(Xa, 27), (Xa, 39.2), (-Xa, 39.2), (-Xa, 27)], [(.22, -1), (.22, .9), (0, 1.15)], C, closed=False, cap=False)
    k.box(10.6, 14.6, 0, 6.6, 14, 22, F, FL, 'bw'); k.hip(10.2, 14.8, 13.8, 22.2, 6.6, 3.6, 0, 'z', SLATE, 'slate-roof', F, FL)
    with k.at(-Xa, 0, -26.2, 270): k.box(-2.2, 2.2, -1, 5, -3.2, 0, F, FL, 'bs'); k.pediment((-2.2, -3.2), (2.2, -3.2), 5, 2.6, .25, 3.2, C, rake=.3, tym=F, tmat=FL, roof='slate-roof', rcol=SLATE); k.f([(-1.2, 0, -3.23), (-1.2, 2.4, -3.23), (0, 3.9, -3.23), (1.2, 2.4, -3.23), (1.2, 0, -3.23)], 0x3a2a1d, 'plain', (0, 0, -1)); [k.bar(a, b, .16, 6, C, 'carved') for a, b in (((-1.3, 0, -3.3), (-1.3, 2.4, -3.3)), ((-1.3, 2.4, -3.3), (0, 4.05, -3.3)), ((0, 4.05, -3.3), (1.3, 2.4, -3.3)), ((1.3, 2.4, -3.3), (1.3, 0, -3.3)))]


def stmartin(k):
    """Gibbs's St Martin-in-the-Fields: a temple front on Trafalgar Square (-z) with its steeple rising behind the pediment."""
    k.col = C = (.83, .81, .75); hi = k.lod; D = sh(C, .93); X, F, B, P = 12.2, -17.6, 24.6, -25.0; H = 11.6; Y0 = 1.9; E = 16.2
    low = lambda c: dict(c=c, w=1.7, y=3.6, h=1.9, head='seg', rise=.25, fill='win', rows=2, cols=2, trim=.36, proud=.2, key=.4, reveal=.4, sill=.18)
    top = lambda c: dict(c=c, w=1.9, y=8.0, h=3.9, head='round', fill='win', rows=3, cols=2, trim=.42, proud=.24, key=.5, reveal=.45, sill=.2)
    # The body: two tiers of windows between tall pilasters, an entablature and a balustrade all the way round.
    p = [(X, F), (X, B), (-X, B), (-X, F)]
    for a, b in zip(p, p[1:]):
        L = math.dist(a, b); n = 7 if L > 30 else 4; w = L/n
        k.wall(a, b, -1, 13.5, [f(w*(i+.5)) for i in range(n) for f in (low, top)], C, rcol=sh(C, .8))
        [k.pilaster(a, b, min(max(w*i, .6), L-.6), Y0, H, .95, .22, 'corinthian' if L < 30 or k.q > 1 else 'tuscan', C) for i in range(n+1)]
    for g in (-1, 1): a, b = ((-X, F), (-9.6, F)) if g < 0 else ((9.6, F), (X, F)); k.wall(a, b, -1, 13.5, [], C)
    k.wall((-9.6, F), (9.6, F), -1, 13.5, [dict(c=c, w=2.2 if c == 9.6 else 1.7, y=Y0, h=4.6 if c == 9.6 else 3.6, fill='dark', dark=0x33251a, trim=.4, proud=.22, reveal=.5, hood='tri' if c == 9.6 else 'flat', hoodh=.6) for c in (3.6, 9.6, 15.6)], C)
    q = [(9.7, F), (X, F), (X, B), (-X, B), (-X, F), (-9.7, F)]
    k.run(q, [(.35, -1), (.35, Y0-.3), (.15, Y0), (0, Y0)], D, closed=False, cap=False); k.run(q, [(.24, 13.5), (.24, 14.9), (0, 14.9)], C, closed=False, cap=False)
    k.cornice(q, 14.9, 1.3, 1.0, C, closed=False, dentil=.9); k.balustrade(q, E, 1.35, C, False, .6, 5.6, .32, plain=True)
    k.flat(rect(-X, X, F, B), E-.05, LEAD, 'lead-roof'); k.hip(-9.4, 9.4, F+.2, B-1.2, E, 4.4, 0, 'z', SLATE, 'slate-roof', C)
    # The portico: six Corinthian columns across, two deep, up a flight of steps.
    k.steps([(-10.2, P-.4), (10.2, P-.4), (10.2, F), (-10.2, F)], 0, Y0, 9 if hi else 3, .32, D)
    for i in range(6): k.column(-8.5+3.4*i, P+.9, Y0, H, .55, 'corinthian', C, n=16 if hi else 7, flutes=False)
    for g in (-1, 1): k.column(g*8.5, P+4.2, Y0, H, .55, 'corinthian', C, n=16 if hi else 7, flutes=False); k.box(min(g*8.0, g*9.2), max(g*8.0, g*9.2), Y0, 13.5, F-.5, F, C, 'portland', 'b')
    k.box(-9.3, 9.3, 13.5, 14.9, P+.2, F, C, 'portland', ''); q = [(-9.3, F), (-9.3, P+.2), (9.3, P+.2), (9.3, F)]; k.cornice(q, 14.9, 1.3, 1.0, C, closed=False, dentil=.8 if hi else 0)
    k.pediment((-9.3, P+.2), (9.3, P+.2), E, 4.5, .8, F-P+9, C, rake=.6, dentil=.8 if hi else 0, roof='lead-roof', rcol=LEAD)
    # The steeple: a square clock stage and belfry, then an octagon of columns under a stone spire.
    def stage(r, y0, y1, zc, op, order=None):
        p = rect(-r, r, zc-r, zc+r)
        for a, b in zip(p, p[1:]+p[:1]):
            k.wall(a, b, y0, y1, [op(r)] if op else [], C, rcol=sh(C, .8))
            if order: [k.pilaster(a, b, u, y0+.5, y1-y0-1.3, .6, .18, order, C) for u in (.5, 1.5, 2*r-1.5, 2*r-.5)]
        k.cornice(p, y1-.8, .8, .6, C); return p
    Z = F+4.6
    stage(3.9, 14, 25.4, Z, lambda r: dict(c=r, w=1.6, y=21.0, h=2.0, head='round', fill='dark', dark=0x2a2824, trim=.35, proud=.2, reveal=.5))
    p = stage(3.5, 25.4, 34.6, Z, lambda r: dict(c=r, w=2.0, y=27.2, h=4.4, head='round', fill='dark', dark=0x2a2824, trim=.4, proud=.22, key=.5, reveal=.6), 'ionic')
    for x, z in rect(-3.3, 3.3, Z-3.3, Z+3.3): k.lathe(x, z, [(.35, 34.6), (.2, 35.0), (.42, 35.6), (.1, 36.6)], 8 if hi else 4, C, 'carved')
    k.prism(rect(-3.0, 3.0, Z-3.0, Z+3.0), 34.6, 38.0, C)
    for y in (0, 90, 180, 270):
        with k.at(0, 0, Z, y): k.clock(0, 36.4, -3.06, 1.15, 0, face=(.12, .2, .42), hand=0xd8b24a)
    k.cornice(rect(-3.0, 3.0, Z-3.0, Z+3.0), 37.6, .6, .4, C)
    n = 8; a0 = PI/8; k.lathe(0, Z, [(1.75, 38.2), (1.75, 43.6)], n, sh(C, .62), 'portland', a0)
    for i in range(n): a = a0+TAU*i/n; k.column(2.35*math.cos(a), Z+2.35*math.sin(a), 38.2, 5.0, .27, 'corinthian' if hi else 'tuscan', C, n=9 if hi else 5, flutes=False)
    k.lathe(0, Z, [(2.7, 43.2), (2.7, 43.8), (3.05, 44.0), (3.05, 44.3), (2.3, 44.35)], n, C, 'carved', a0)
    k.lathe(0, Z, [(2.35, 44.3), (2.2, 45.6), (1.75, 46.1), (1.6, 46.4), (.34, 54.4), (.5, 54.6), (.2, 54.9)], n, C, 'portland', a0)
    if hi:
        for i in range(n):                                   # the spire's little round lights
            for y, r in ((47.6, 1.32), (50.0, .96)):
                with k.at(0, y, Z, 45*i): k.f([(.17*math.cos(TAU*j/8), .24*math.sin(TAU*j/8), -r) for j in range(8)], 0x2a2824, 'plain', (0, 0, -1))
    k.sphere(0, 55.2, Z, .42, 10 if hi else 5, 0xd8b24a, 'gilt'); k.bar((0, 55.5, Z), (0, 57.6, Z), .07, 5, 0xd8b24a, 'gilt'); k.beam((-.7, 57, Z), (.9, 57, Z), .12, .3, 0xd8b24a, 'gilt')


BIG = {'big': True}
ALL = {'st-paul-s-cathedral': (stpauls, "St Paul's Cathedral", dict(BIG, cap=38600)), 'st-martin-in-the-fields': (stmartin, 'St Martin-in-the-Fields'), 'westminster-abbey': (abbey, "Westminster Abbey, St Margaret's and Parliament Square", BIG), 'southwark-cathedral': (southwark, 'Southwark Cathedral')}
