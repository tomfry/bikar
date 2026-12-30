"""The villages' landmarks: the churches, the town hall, the boathouse, the kiosk."""
from landmarks_velora_kit import *
GOLD, IRON = 0xc9a23c, 0x2a2a2e

def cross(m, x, y, z, h, w, col=GOLD, t=.07, mat='plain', yaw=0, ball=.16):
    """A finial: a ball, a cross with flared ends."""
    with m.at(x, y, z, yaw=yaw):
        if m.q: m.lathe(mat, [(0, 0), (.05, .02), (.06, .1), (ball*.75, .16), (ball, .16+ball*.7), (ball*.75, .16+ball*1.4), (.05, .2+ball*1.5), (.045, .4+ball*1.5)], m.n(5, 8, 14), col)
        y0 = .3 if m.q else 0
        m.box(mat, -t/2, t/2, y0, h, -t/2, t/2, col, bv=.012 if m.q > 1 else 0); a = h*.68
        m.box(mat, -t/2, t/2, a-t/2, a+t/2, -w/2, w/2, col, bv=.012 if m.q > 1 else 0)
        if m.q:
            for p, q in (((0, a, -w/2), (0, 0, -1)), ((0, a, w/2), (0, 0, 1)), ((0, h, 0), (0, 1, 0))): m.rod(mat, V(*p)-V(*q)*.02, V(*p)+V(*q)*.07, t*.5, t*.95, 6, col)
def bell(m, x, y, z, r, h, col=0x8a6a34, mat='plain'):
    k = m.n(8, 12, 24)
    m.lathe(mat, [(0, h*.12), (r*.86, h*.1), (r, 0), (r*.98, .04), (r*.78, h*.25), (r*.62, h*.55), (r*.56, h*.8), (r*.36, h*.95), (0, h)], k, col, crease=60) if m.at is None else None
    with m.at(x, y, z):
        m.lathe(mat, [(r*.8, h*.1), (r, 0), (r*.98, .04), (r*.78, h*.25), (r*.62, h*.55), (r*.56, h*.8), (r*.36, h*.95), (0, h)], k, col, crease=60)
        if m.q: m.box('plain', -r*1.2, r*1.2, h, h+.12, -.08, .08, 0x4a3a28); m.rod(mat, (0, h*.4, 0), (0, -.06, 0), .03, .07, 6, 0x3a3230)
def rose(m, P, u, v, r, frame, fcol, dep=.25, petals=8, panes=(0x8540ae, 0x5a3a9a, 0xa8483a, 0x3a6aa8), mat='glow'):
    """A round window: a moulded ring, stone petals and stained glass."""
    o = Op(u-r, u+r, v-r, v+r, 'o', dep)
    if m.q: m.ring(frame, P, o, -.16, 0, -.06, .0, fcol); m.ring(frame, P, o, 0, .07, dep-.1, dep, fcol)
    else: m.ring(frame, P, o, -.16, 0, -.03, -.03, fcol)
    k = m.n(8, petals*2, petals*4); q = lambda i, e: P(u+e*math.cos(tau*i/k), v+e*math.sin(tau*i/k), dep-.004)
    for i in range(k):
        c = C(panes[(i*petals//k) % len(panes)], .62); d = C(panes[(i*petals//k+1) % len(panes)], .8)
        m.f(mat, [P(u, v, dep-.004), q(i, r*.38), q(i+1, r*.38)], C(panes[2], .8)); m.f(mat, [q(i, r*.38), q(i, r), q(i+1, r), q(i+1, r*.38)], c if m.q else mix(c, d, .5))
    if m.q:
        for i in range(petals):
            a = tau*i/petals; e = lambda t: P(u+t*math.cos(a), v+t*math.sin(a), dep-.05); m.beam(frame, e(r*.36), e(r-.03), .05, .07, fcol)
        c = Op(u-r*.4, u+r*.4, v-r*.4, v+r*.4, 'o', dep); m.ring(frame, P, c, 0, .06, dep-.1, dep, fcol); 
        for i in range(petals): a = tau*(i+.5)/petals; m.ring(frame, P, Op(u+r*.7*math.cos(a)-r*.2, u+r*.7*math.cos(a)+r*.2, v+r*.7*math.sin(a)-r*.2, v+r*.7*math.sin(a)+r*.2, 'o', dep, n=m.n(4, 8, 14)), 0, .04, dep-.07, dep, fcol)
def surround(m, mat, P, o, col, w=.18, out=.05, key=True):
    """A dressed surround standing proud of the wall, with a keystone and a sill."""
    if not m.q: return
    m.ring(mat, P, o, -w, 0, -out, 0, col, open_=True)
    c = (o.u0+o.u1)/2
    if key: m.ubox(mat, P, c-.12, c+.12, o.v1-.02, o.v1+w+.1, -out-.05, 0, C(col, 1.03))
def lantern(m, x, y, z, yaw=0, mat='metal'):
    """A small wall lantern on a bracket, out from a wall facing yaw."""
    if not m.q: return
    with m.at(x, y, z, yaw=yaw):
        m.tube('plain', [(0, .25, 0), (0, .3, -.25), (0, .22, -.34)], .018, 5, IRON); m.lathe('plain', [(.0, -.02), (.1, 0), (.1, .02)], 4, IRON)
        with m.at(0, -.16, -.34): m.lathe('glow', [(.06, 0), (.09, .24)], 4, 0xffd890); m.lathe('plain', [(.12, .24), (.03, .34), (0, .37)], 4, IRON); m.lathe('plain', [(0, -.04), (.08, -.02), (.08, .02)], 4, IRON)

def campanile(m):
    S, D = 0xd8c39c, 0xe6d6b8; R = 0xad5c3a
    h = Hall(m, -9, 9, -5, 5, -.4, 6.6, 3.27)
    N, So, W = h.P['N'], h.P['S'], h.P['W']
    dr = h.op('N', 2, 1.8, -.1, 3.05, 1, .4); ws = [(k, h.op(k, x, .8, 2.7, 5.1, 1, .34)) for k in 'NS' for x in (-6, -2, 6)]; ws.append(('S', h.op('S', 2, .8, 2.7, 5.1, 1, .34)))
    ro = Op(-2.75, -1.25, 3.95, 5.45, 'o', .3); h.ops['N'].append(ro)
    h.build('stonework', S, rev=D); h.quoins('stonework', D)
    m.footing('stonework', m.rect(-9, 9, -5, 5), C(S, .9), -.02, cellar=[(2, -2)], vents=[(2, x) for x in (-6.5, 2.5, 6)]+[(0, -5)], steps=[(0, 2, 1.9, -1, .3)], door='door')
    m.poly('glow', [N(u, v, .3) for u, v in m.outline(ro)], 0x3a2050) if m.q == 0 else None
    if m.q: rose(m, N, -2, 4.7, .75, 'stonework', D, .3)
    for i, (k, o) in enumerate(ws): surround(m, 'stonework', h.P[k], o, D); m.window(h.P[k], o, 'plain', 0x4a4038, 2, 4, bar=.03, lit=i in (0, 1, 3), sill='stonework', scol=D)
    surround(m, 'stonework', N, dr, D, .3, .1); m.door(N, dr, 'door', 0x5a4030, leaves=2)
    if m.q:
        for i in range(2): m.box('stonework', .75-i*.25, 3.25+i*.25, -.4, .1-.16*i-.05, -5.6-i*.35, -5, C(D, .96), bv=.02)
        for x in (.35, 3.65): lantern(m, x, 2.5, -5, 0)
        h.band('stonework', -.4, .35, .12, C(S, .93), .03 if m.q > 1 else 0, 'y-')
        for s_ in (-1, 1):
            z = 5*s_
            m.box('stonework', -9.1, 9.1, 6.28, 6.5, min(z, z+.2*s_), max(z, z+.2*s_), D)
            for i in range(m.n(0, 18, 36)): x = -8.8+17.6*(i+.5)/m.n(1, 18, 36); m.box('stonework', x-.09, x+.09, 6.1, 6.29, min(z, z+.16*s_), max(z, z+.16*s_), D, skip='y+')
        for x in (-4, 0, 4, 8):       # buttresses
            for s_ in (-1, 1):
                if x == 0 and s_ < 0: continue
                a, b = sorted((5*s_, 5.55*s_)); m.box('stonework', x-.32, x+.32, -.4, 4.4, a, b, C(S, .97), skip='y-'); 
                m.f('stonework', [(x-.32, 4.4, 5.55*s_), (x+.32, 4.4, 5.55*s_), (x+.32, 5.1, 5*s_), (x-.32, 5.1, 5*s_)][::s_], D)
                for e, g in ((-.32, -1), (.32, 1)): m.f('stonework', [(x+e, 4.4, 5*s_), (x+e, 4.4, 5.55*s_), (x+e, 5.1, 5*s_)][::-g*s_], S)
    m.gable(-9, 9, -5, 5, 6.6, 3.27, .5, .35, tile=.26, tr=.1, col=R)
    # The apse
    P, Nn = drum(lambda v: 4.2, -9, 0); n = m.n(5, 16, 30); u0, u1 = pi/2-.0, 3*pi/2
    ao = [Op(pi*(.5+f)-.1, pi*(.5+f)+.1, 2.6, 4.6, 1, .3) for f in (.25, .5, .75)]
    m.wall('stonework', P, u0, u1, -.4, 5.8, ao if m.q else [], S, us=[u0+(u1-u0)*i/n for i in range(n+1)], vs=[.6, 5.3], rev=D, nor=Nn)
    if m.q:
        for o in ao: m.window(P, o, 'plain', 0x4a4038, 1, 3, fw=.015, bar=.006, lit=False)
        with m.at(-9, 0, 0): m.lathe('stonework', [(4.42, -4.5), (4.3, -.4), (4.32, .3), (4.2, .4)], n, C(S, .93), pi/2, 3*pi/2); m.lathe('stonework', [(4.2, 5.5), (4.38, 5.62), (4.42, 5.85)], n, D, pi/2, 3*pi/2)
    with m.at(-9, 0, 0):
        m.lathe('roof-tile', [(4.4, 5.72, C(R, .85)), (4.62, 5.76), (0, 8.35)], n, R, pi/2, 3*pi/2, crease=20)
        if m.q:
            for i in range(m.n(0, 22, 44)): a = pi/2+pi*(i+.5)/m.n(1, 22, 44); d = V(math.cos(a), 0, math.sin(a)); q = V(4.62*d[0], 5.8, 4.62*d[2]); t = V(-d[2], 0, d[0]); m.eaves('roof-tile', q-t*.13, q+t*.13, d+V(0, -.55, 0), .1, .26, R)
    # The tower
    t = Hall(m, 9.3, 13.7, -.2, 4.2, -.4, 19.6); bo = {}; m.footing('stonework', m.rect(9.3, 13.7, -.2, 4.2), C(S, .9), -.02, vents=[(2, 11.5), (3, 2)], proud=.16)
    for k in 'NESW':
        c = 11.5 if k in 'NS' else 2; bo[k] = [t.op(k, c+x, 1.0, 15.0, 17.9, 1, .6) for x in (-.72, .72)]
        if k != 'W': t.op(k, c, .3, 5.6, 6.9, 1, .35); t.op(k, c, .3, 9.6, 10.9, 1, .35)
    t.build('stonework', S, rev=D, lines=(14.4,)); t.quoins('stonework', D, .7, .45)
    for k in 'NESW':
        c = t.SG[k]*(11.5 if k in 'NS' else 2)
        for o in bo[k]: surround(m, 'stonework', t.P[k], o, D, .14, .05); m.louvres(t.P[k], o, 'louvre', 0x5a4c3e, step=.26)
        if m.q: m.rod('stonework', t.P[k](c, 15, .1), t.P[k](c, 17.4, .1), .12, .11, m.n(4, 8, 14), D); m.ubox('stonework', t.P[k], c-1.35, c+1.35, 14.85, 15.0, -.12, .3, D)
        for o in t.ops[k][2:]: m.poly('plain', [t.P[k](*p, .35) for p in m.outline(o)], 0x15151a)
    if m.q:
        t.band('stonework', -.4, .5, .14, C(S, .93), .03 if m.q > 1 else 0, 'y-')
        for y, o, h_ in ((4.6, .1, .22), (8.6, .1, .22), (14.2, .14, .28), (18.7, .1, .2)): t.band('stonework', y, y+h_, o, D, .04)
    t.band('stonework', 19.35, 19.62, .16, D); t.band('stonework', 19.62, 20.0, .3, D, .05)
    with m.at(11.5, 0, 2):
        s_ = 2.62*2**.5; m.lathe('roof-tile', [(s_, 19.98, C(R, .8)), (s_, 20.06), (0, 23)], 4, R, turn=pi/4)
        for a in range(4):
            c, s1 = math.cos(pi/4+a*pi/2), math.sin(pi/4+a*pi/2)
            if m.q: m.ridge('roof-tile', (s_*c, 20.08, s_*s1), (.05*c, 23.02, .05*s1), .12, C(R, .92)); q = [(s_*math.cos(pi/4+(a+i)*pi/2), 20.06, s_*math.sin(pi/4+(a+i)*pi/2)) for i in (0, 1)]; d = V(q[0][0]+q[1][0], 0, q[0][2]+q[1][2]); m.eaves('roof-tile', *q, unit(d)+V(0, -1.12, 0), .1, .26, R, L=.24)
    cross(m, 11.5, 22.9, 2, 1.3, .8, yaw=0)

def onion_profile(r, y, h):
    """A baroque onion: a skirt, a waist, the bulb, a neck and a spire."""
    P = [(1.27, 0), (1.25, .03), (1.0, .055), (.93, .09), (.86, .15), (.84, .19), (.92, .23), (1.03, .285), (1.07, .34), (1.04, .40), (.93, .465), (.74, .53), (.53, .59), (.37, .64), (.27, .69), (.2, .75), (.14, .83), (.08, .92), (.03, 1.0)]
    return [(r*a, y+h*b) for a, b in P]
def onion(m):
    W, D = 0xf0e8d8, 0xe2d3b2; T = 0x6a4a3a; CU = 0x5f9382
    h = Hall(m, -8, 8, -4.5, 4.5, -.4, 6.1, 3.82)
    dr = h.op('N', 6.5, 1.5, -.1, 2.75, 1, .3); ws = [(k, x, h.op(k, x, .95, 2.1, 4.9, 1, .28)) for k in 'NS' for x in (-5.2, -1.2, 2.8)]
    e = h.op('W', 0, 1.1, 2.4, 5.2, 1, .28); oc = h.op('W', 0, .9, 7.0, 7.9, 'o', .25)
    h.build('render-wall', W, rev=D)
    m.footing('trim', m.rect(-8, 8, -4.5, 4.5), 0xa89a82, -.02, cellar=[(2, -3)], vents=[(2, x) for x in (-6, 1, 5)]+[(1, 0), (0, -5)], steps=[(0, 6.5, 1.6, 1, .24)], door='door', proud=.08); m.footing('trim', m.rect(8.1, 11.9, -1.9, 1.9), 0xa89a82, -.02, vents=[(3, 0)], proud=.09)
    h.quoins('trim', D, .5, .42, .035)
    for i, (k, x, o) in enumerate(ws): surround(m, 'trim', h.P[k], o, D, .17, .04); m.window(h.P[k], o, 'plain', 0x7a6a58, 2, 5, bar=.03, lit=i in (0, 1, 2, 4), sill='trim', scol=D)
    surround(m, 'trim', h.P['W'], e, D); m.window(h.P['W'], e, 'plain', 0x7a6a58, 2, 5); surround(m, 'trim', h.P['W'], oc, D, .14, .04, False) if False else None; m.window(h.P['W'], oc, 'plain', 0x7a6a58, 2, 2)
    surround(m, 'trim', h.P['N'], dr, D, .26, .08); m.door(h.P['N'], dr, 'door', 0x5e4230, leaves=1); lantern(m, 5.3, 2.2, -4.5)
    if m.q:
        m.box('trim', 5.5, 7.5, -.4, -.05, -5.3, -4.5, C(D, .9), bv=.02); h.band('trim', -.4, .45, .06, 0xb9ab92, .02 if m.q > 1 else 0, 'y-')
        for s_ in (-1, 1): a, b = sorted((4.5*s_, 4.68*s_)); m.box('trim', -8, 8, 5.72, 5.95, a, b, D)
    # Shingled roof with snow guards.
    m.gable(-8, 8.1, -4.5, 4.5, 6.1, 3.82, .8, .8, .2, 'shingles', T, 'plain', 0x6a5644, tile=0, tr=.09, rcol=0x54392c)
    if m.q:
        for s_ in (-1, 1):
            for i in range(9): x = -8+2*i; m.beam('plain', (x, 6.1+.02, s_*4.45), (x, 6.1-.8*.849+.05, s_*5.25), .12, .16, 0x4e3a2a)
            z = s_*4.75; y = 6.1-.25*.849+.36; m.tube('plain', [(-8.5, y, z), (8, y, z)], .03, 5, IRON)
            m.beam('plain', (-8.8, 6.1-.8*.849+.17, s_*5.36), (8.9, 6.1-.8*.849+.17, s_*5.36), .13, .1, 0x3c6156)
    # The tower.
    t = Hall(m, 8.1, 11.9, -1.9, 1.9, -.4, 15.6); B, K = {}, {}
    for k in 'NESW': c = 10 if k in 'NS' else 0; B[k] = t.op(k, c, 1.05, 11.9, 14.1, 1, .45); K[k] = c
    sl = [(k, t.op(k, K[k], .34, y, y+1.1, 1, .3)) for k in 'NES' for y in (3.2, 6.4)]
    t.build('render-wall', W, rev=D, lines=(8.6, 11.2)); t.quoins('trim', D, .55, .42, .04)
    for k in 'NESW':
        P = t.P[k]; c = t.SG[k]*K[k]; surround(m, 'trim', P, B[k], D, .16, .05); m.louvres(P, B[k], 'shingles', 0x5a4636, step=.22)
        clock(m, P, c, 9.75, .72, 'glow-1.2', D)
    for k, o in sl: m.poly('plain', [t.P[k](*p, .3) for p in m.outline(o)], 0x1a1c22); surround(m, 'trim', t.P[k], o, D, .1, .03, False)
    if m.q:
        t.band('trim', -.4, .5, .07, 0xb9ab92, .02 if m.q > 1 else 0, 'y-')
        for y, o, k in ((8.35, .1, .22), (11.1, .1, .22), (14.75, .1, .2)): t.band('trim', y, y+k, o, D, .04)
    t.band('trim', 15.25, 15.5, .16, D); t.band('trim', 15.5, 15.68, .3, D, .03)
    n = m.n(8, 16, 32); pr = onion_profile(1.86, 15.66, 7.0); pr = [(r*(1.0), y) for r, y in pr]
    with m.at(10, 0, 0):
        m.lathe('copper', [(2.28, 15.62)]+pr[1:], n, CU, turn=pi/n, crease=50)
        m.box('copper', -2.2, 2.2, 15.6, 15.74, -2.2, 2.2, C(CU, .85))
        if m.q:     # standing seams
            for i in range(n):
                a = tau*i/n+pi/n
                for (r0, y0), (r1, y1) in zip(pr[2:-2], pr[3:-1]): 
                    d = V(math.cos(a), 0, math.sin(a)); m.beam('copper', d*(r0+.01)+V(0, y0, 0), d*(r1+.01)+V(0, y1, 0), .035, .05, C(CU, .88), up=d, skip='z-z+y-')
    cross(m, 10, 22.55, 0, 1.45, .8)
def clock(m, P, u, v, r, mat, rim, out=.06, hour=10, mn=9):
    """A clock face on a wall: a lit dial in a ring, its marks and hands."""
    k = m.n(10, 20, 40); q = lambda e, a, d: P(u+e*math.sin(a), v+e*math.cos(a), d)
    if m.q: m.ring('trim' if m.name != 'town-hall' else 'stonework', P, Op(u-r, u+r, v-r, v+r, 'o'), -.12, 0, -out-.05, 0, rim)
    m.poly(mat, [q(r, -tau*i/k, -out) for i in range(k)], 0xf0e6c8)
    for i in range(12 if m.q else 0): a = tau*i/12; w = .035 if i % 3 else .06; m.beam('plain', q(r*.76, a, -out-.012), q(r*.93, a, -out-.012), w, .02, 0x1c1a18, up=P(0, 0, -1)-P(0, 0, 0))
    for a, l, w in ((tau*(hour+mn/60)/12, .5, .07), (tau*mn/60*5 if mn < 12 else tau*mn/60, .8, .05)): m.beam('plain', q(-r*.14, a, -out-.03), q(r*l, a, -out-.03), w, .02, 0x15140f, up=P(0, 0, -1)-P(0, 0, 0))

def chapel(m):
    W, B = 0xefeadf, 0x2c619f; h = Hall(m, -6.5, 6.5, -4, 4, -.4, 5.1)
    dr = h.op('N', 2.5, 1.6, -.1, 2.75, 1, .35); ws = [(k, h.op(k, x, .6, 1.8, 3.7, 1, .32)) for k in 'NS' for x in (-3.5, -.5)]+[('N', h.op('N', 5.1, .6, 1.8, 3.7, 1, .32)), ('S', h.op('S', 4.2, .6, 1.8, 3.7, 1, .32))]
    ro = h.op('E', 0, 1.0, 3.2, 4.2, 'o', .3)
    h.build('render-wall', W, rev=C(W, .97)); m.footing('stone', m.rect(-6.5, 6.5, -4, 4), 0xb5aa96, -.02, -3.5, cellar=[(2, 2)], vents=[(2, -4), (2, -1), (3, 0), (1, 0)], steps=[(0, 2.5, 1.7, 1, .24)], door='copper', dcol=B)
    for i, (k, o) in enumerate(ws): m.window(h.P[k], o, 'copper', B, 2, 3, bar=.03, lit=i in (0, 1), sill='render-wall', scol=W)
    m.window(h.P['E'], ro, 'copper', B, 2, 2)
    if m.q: m.ring('render-wall', h.P['N'], dr, -.24, 0, -.07, 0, W, open_=True); m.box('stone', 1.3, 3.7, -.4, -.04, -4.9, -4, 0xc9c0ae, bv=.03); lantern(m, 1.15, 2.3, -4)
    m.door(h.P['N'], dr, 'copper', B, leaves=2)
    # Parapet, soft-edged, and a flat roof behind it; spouts.
    if m.q:
        for x0, x1, z0, z1 in ((-6.7, 6.7, -4.2, -3.8), (-6.7, 6.7, 3.8, 4.2), (-6.7, -6.3, -3.8, 3.8), (6.3, 6.7, -3.8, 3.8)): m.box('render-wall', x0, x1, 5.08, 5.52, z0, z1, W, bv=.07)
        m.f('render-wall', [(-6.4, 5.2, -3.9), (-6.4, 5.2, 3.9), (6.4, 5.2, 3.9), (6.4, 5.2, -3.9)], C(W, .92))
        for x in (-5.6, 0.6, 5.6):
            for s_ in (-1, 1): m.rod('stone', (x, 5.16, 4.0*s_), (x, 5.1, 4.62*s_), .07, .06, 6, 0xc9b08a)
    else: m.box('render-wall', -6.7, 6.7, 5.1, 5.5, -4.2, 4.2, W)
    # The dome on its drum, little arched windows round it.
    n = m.n(10, 24, 48); P, N = drum(lambda v: 2.95, -2, 0); do = [Op(tau*(i+.5)/8-.09, tau*(i+.5)/8+.09, 5.65, 6.35, 1, .22) for i in range(8)] if m.q else []
    m.wall('render-wall', P, 0, tau, 5.2, 6.6, do, W, us=[tau*i/n for i in range(n+1)], nor=N)
    for o in do: m.window(P, o, 'copper', B, 1, 1, fw=.015)
    with m.at(-2, 0, 0):
        m.lathe('render-wall', [(2.95, 6.4), (3.16, 6.5), (3.2, 6.6), (3.12, 6.7), (2.85, 6.72)], n, W, crease=60)
        k = m.n(4, 9, 18); m.lathe('copper', [(2.86*math.cos(pi/2*i/k), 6.66+2.25*math.sin(pi/2*i/k)) for i in range(k+1)], n, B, crease=60)
        m.lathe('render-wall', [(.34, 8.8), (.3, 9.0), (.12, 9.08), (0, 9.1)], m.n(6, 10, 18), W)
    cross(m, -2, 8.98, 0, 1.0, .5, t=.055, ball=.1)
    # The bell wall: a stepped gable with two arches and their bells.
    P = flat(0, 0, -.4, 0); S = flat(0, 0, .4, 180); poly = [(-7.5, 5.2), (-3.5, 5.2), (-3.5, 8.35), (-4.3, 8.6), (-4.75, 9.25), (-5.5, 9.5), (-6.25, 9.25), (-6.7, 8.6), (-7.5, 8.35)]
    ops = [Op(-6.98, -6.02, 6.4, 8.15, 1, 0), Op(-4.98, -4.02, 6.4, 8.15, 1, 0)]
    cl = [(-.32, 1, 6.75+.0), ]
    def face(Q, sg):
        O = [Op(*(sorted((sg*o.u0, sg*o.u1))), o.v0, o.v1, 1, 0) for o in ops]
        m.wall('render-wall', Q, *sorted((sg*-7.5, sg*-3.5)), 5.2, 8.35, O, W)
        m.poly('render-wall', [Q(sg*u, v, 0) for u, v in ((poly[2:]) if sg > 0 else poly[2:][::-1])], W)
    face(P, 1); face(S, -1)
    for a, b in zip(poly[1:], poly[2:]+poly[:1]):
        if a[1] == b[1] == 5.2: continue
        m.f('render-wall', [P(*a, 0), P(*b, 0), P(*b, .8), P(*a, .8)][::-1], C(W, .98))
    for o in ops:
        L = m.outline(o); c = -(o.u0+o.u1)/2
        for a, b in zip(L, L[1:]+L[:1]): m.f('render-wall', [P(*a, 0), P(*a, .8), P(*b, .8), P(*b, 0)][::-1], C(W, .95))
        if m.q: bell(m, c, 6.95, 0, .34, .62, 0x9a7a3c); m.box('glow', c-.44, c+.44, 7.7, 7.76, -.03, .03, 0x0f1b2c)
        else: m.box('glow', c-.3, c+.3, 6.9, 7.5, -.05, .05, 0x5a4a2a)
    if m.q: m.box('render-wall', 3.4, 7.6, 6.22, 6.4, -.47, .47, W, bv=.03)
    cross(m, 5.5, 9.42, 0, .55, .3, t=.05, ball=.07)

def townhall(m):
    B, S, SL = 0xb0664a, 0xe2d8c4, 0x5c616c
    if not m.q: B = mix(B, S, .17)       # far off, the dressings are in the brick's colour
    h = Hall(m, -12, 12, -6, 6, -.4, 9.1)
    m.footing('stonework', m.rect(-12, 12, -6, 6), C(S, .8), -.02, cellar=[(2, -4), (2, 4)], vents=[(2, x) for x in (-9.5, -7, 0, 7, 9.5)]+[(1, -2.5), (1, 2.5), (3, -2.5), (3, 2.5)], door='door', proud=.09)
    m.footing('stonework', m.rect(-11, 11, -8.5, -6.05), C(S, .85), -.05, steps=[(1, -7.3, 1.6, -1, .15), (3, -7.3, 1.6, 1, .15)] if 0 else (), vents=[(0, x) for x in (-8.75, -5.25, 5.25, 8.75)], proud=.0)
    for j in range(m.n(1, 12, 12)): m.box('stonework', -4.2, 4.2, -4.5, -.35-(.17*j if m.q else .9), -9.3-.32*(j+1 if m.q else 8), -9.3-.32*(j if m.q else 0), C(S, .84+.04*(j % 2)), skip='y-z+')
    up = [(k, x, h.op(k, x, 1.3, 5.3, 7.5, 0, .24)) for k in 'NS' for x in (-8.75, -5.25, -1.75, 1.75, 5.25, 8.75)]+[(k, z, h.op(k, z, 1.3, 5.3, 7.5, 0, .24)) for k in 'EW' for z in (-3, 0, 3)]
    dn = [(k, x, h.op(k, x, 1.4, 1.0, 3.5, 1, .24)) for k in 'NS' for x in (-8.75, -5.25, 5.25, 8.75)]+[(k, z, h.op(k, z, 1.4, 1.0, 3.5, 1, .24)) for k in 'EW' for z in (-3, 0, 3)]
    ds = [h.op('N', x, 1.5, -.1, 3.4, 1, .3) for x in (-1.75, 1.75)]; dn.append(('S', 0, h.op('S', 0, 1.6, -.1, 3.4, 1, .3)))
    h.build('brickwork', B, rev=S, rmat='stonework', lines=(4.6,)); h.quoins('stonework', S, .7, .38, .05)
    for i, (k, x, o) in enumerate(up):
        lit = k == 'N' and x in (-8.75, -1.75, 8.75)
        m.window(h.P[k], o, 'plain', 0xf0ece0, 2, 4, lit=lit, sill='stonework', scol=S)
        if m.q:     # a surround, and pediments by turns
            P = h.P[k]; m.ring('stonework', P, o, -.17, 0, -.05, 0, S); c = (o.u0+o.u1)/2; m.ubox('stonework', P, o.u0-.3, o.u1+.3, 7.72, 7.86, -.2, 0, S)
            if m.q: m.f('stonework', [P(c-.95, 7.86, -.14), P(c+.95, 7.86, -.14), P(c, 8.32, -.14)], S); m.f('stonework', [P(c+.95, 7.86, -.14), P(c+.95, 7.86, 0), P(c, 8.32, 0), P(c, 8.32, -.14)], S); m.f('stonework', [P(c, 8.32, -.14), P(c, 8.32, 0), P(c-.95, 7.86, 0), P(c-.95, 7.86, -.14)], S)
    for i, (k, x, o) in enumerate(dn):
        surround(m, 'stonework', h.P[k], o, S, .2, .06)
        if o.v0 < 0: m.door(h.P[k], o, 'door', 0x3b2a20, leaves=2)
        else: m.window(h.P[k], o, 'plain', 0xf0ece0, 2, 4, lit=k == 'N' and x == 5.25, sill='stonework', scol=S)
    for o in ds: surround(m, 'stonework', h.P['N'], o, S, .2, .06); m.door(h.P['N'], o, 'door', 0x3b2a20, leaves=2)
    if m.q:
        h.band('stonework', -.4, .6, .1, C(S, .85), .03 if m.q > 1 else 0, 'y-')
        for k, y, d in (('ESW', 4.35, .1),):
            for q in k: u0, u1 = h.span(q); m.ubox('stonework', h.P[q], u0-.1, u1+.1, y, y+.28, -d, 0, S)
        for q in 'NESW':
            u0, u1 = h.span(q); m.ubox('stonework', h.P[q], u0-.12, u1+.12, 8.5, 8.68, -.12, 0, S); m.ubox('stonework', h.P[q], u0-.3, u1+.3, 8.88, 9.1, -.36, 0, S)
            for i in range(int((u1-u0)/(.45 if m.q > 1 else .8))): u = u0+(i+.5)*(u1-u0)/int((u1-u0)/(.45 if m.q > 1 else .8)); m.ubox('stonework', h.P[q], u-.1, u+.1, 8.68, 8.88, -.24, 0, S)
    # The hipped roof.
    X, Z, y0, y1 = 12.5, 6.5, 9.06, 12.1; r = X-Z; e = 5.5
    for a in ([(-X, y0, Z), (X, y0, Z), (r, y1, 0), (-r, y1, 0)], [(X, y0, -Z), (-X, y0, -Z), (-r, y1, 0), (r, y1, 0)]): m.slab('roof-slate', a, .14, SL, 'stonework', ucol=S, nu=m.n(1, 5, 8), nv=m.n(1, 2, 3), fn=lambda p: C(SL, 1+.1*nz(p, 2)))
    for a in ([(X, y0, Z), (X, y0, -Z), (r, y1, 0)], [(-X, y0, -Z), (-X, y0, Z), (-r, y1, 0)]): m.slab('roof-slate', a, .14, SL, 'stonework', ucol=S)
    for a, b in (((X, y0, Z), (r, y1, 0)), ((X, y0, -Z), (r, y1, 0)), ((-X, y0, Z), (-r, y1, 0)), ((-X, y0, -Z), (-r, y1, 0)), ((-r, y1, 0), (r, y1, 0))): m.ridge('plain', a, b, .13, 0x8a8f98, seg=1.2, var=.06)
    if m.q:
        for x, z in ((-9.2, 3.0), (9.2, 3.0)):
            m.box('brickwork', x-.5, x+.5, 10, 13.1, z-.4, z+.4, C(B, .95)); m.box('stonework', x-.6, x+.6, 13.1, 13.28, z-.5, z+.5, S, bv=.03)
            for d in (-.24, .24): m.lathe_at = None; m.rod('pot', (x+d, 13.28, z), (x+d, 13.75, z), .13, .11, m.n(5, 8, 14), 0xb0633f)
    # The portico: columns with bases and capitals, an entablature, a balustrade.
    k = m.n(6, 12, 24)
    for i in range(7):
        x = -10.5+3.5*i
        with m.at(x, 0, -7.6):
            m.box('stonework', -.36, .36, -.4, .12, -.36, .36, S, bv=.02 if m.q > 1 else 0)
            m.lathe('stonework', [(.34, .12), (.36, .18), (.34, .24), (.29, .28), (.28, .36), (.275, 1.4), (.24, 3.34), (.27, 3.38), (.27, 3.42), (.25, 3.46), (.3, 3.56), (.34, 3.62)] if m.q else [(.32, .12), (.28, .4), (.26, 3.6)], k, S, crease=50); m.box('stonework', -.37, .37, 3.62, 3.8, -.37, .37, S)
        if m.q: P = h.P['N']; m.ubox('stonework', P, -x-.25, -x+.25, .6, 3.8, -.1, 0, S) if abs(x) > 3 or x in (-3.5, 0, 3.5) else None
    m.box('stonework', -11, 11, 3.8, 4.12, -8.05, -6, S, bv=.02 if m.q > 1 else 0); m.box('stonework', -11.15, 11.15, 4.12, 4.32, -8.2, -6, S, bv=.03)
    if m.q:
        for x0, x1, z0, z1 in ((-11, 11, -8.05, -7.85), (-11, -10.8, -7.85, -6), (10.8, 11, -7.85, -6)): m.box('stonework', x0, x1, 4.95, 5.07, z0, z1, S)
        for i in range(7): x = -10.85+21.7*i/6; m.box('stonework', x-.17, x+.17, 4.32, 5.16, -8.1, -7.76, S, bv=.02)
        nb = m.n(0, 42, 84)
        for i in range(nb): x = -10.7+21.4*(i+.5)/nb; m.lathe if 0 else None; m.rod('stonework', (x, 4.32, -7.95), (x, 4.95, -7.95), .065, .05, m.n(3, 4, 8), S, caps=(0, 0))
        m.box('stonework', -4.2, 4.2, -.4, .0, -8.5, -6, C(S, .88), bv=.02)
        for i in range(2): m.box('stonework', -4.2-.35*i, 4.2+.35*i, -.64, -.14-.16*i, -8.9-.42*i, -8, C(S, .86), bv=.02)
        for x in (-3.0, 3.0): lantern(m, x, 2.6, -6)
    else: m.box('stonework', -11, 11, 4.32, 5.05, -8.05, -7.85, S); m.box('stonework', -4.2, 4.2, -.64, -.1, -9.3, -7, C(S, .88))
    # The pediment, a real gable over the middle bays.
    m.extrude('stonework', [(-4.6, 9.1), (4.6, 9.1), (0, 11.55)], -6.32, -6.0, S) if not m.q else None
    if m.q:
        m.poly('stonework', [(4.3, 9.15, -6.2), (-4.3, 9.15, -6.2), (0, 11.4, -6.2)], C(S, .93)); 
        for s_ in (-1, 1): m.beam('stonework', (4.75*s_, 9.12, -6.28), (0, 11.62, -6.28), .42, .22, S)
        m.box('stonework', -4.8, 4.8, 9.02, 9.2, -6.52, -6, S, bv=.02)
        rose_ = Op(-.5, .5, 9.6, 10.6, 'o'); m.ring('stonework', flat(0, 0, -6.2), rose_, -.08, .08, -.08, 0, S); m.poly('plain', [flat(0, 0, -6.2)(u, v, -.03) for u, v in m.outline(rose_, .08)], 0x2f5a8a); m.beam('plain', (0, 9.75, -6.26), (0, 10.45, -6.26), .1, .06, GOLD); m.beam('plain', (-.3, 10.15, -6.26), (.3, 10.15, -6.26), .1, .06, GOLD, up=(0, 1, 0))
    for a in ([(4.85, 9.06, -6.5), (0, 11.72, -6.5), (0, 11.72, -1.0), (4.85, 9.06, -6.4)], [(-4.85, 9.06, -6.4), (0, 11.72, -1.0), (0, 11.72, -6.5), (-4.85, 9.06, -6.5)]): m.poly('roof-slate', a, SL, flip=False)
    # The clock tower and its lantern of bells.
    t = Hall(m, -2, 2, -2, 2, 9.1, 16.1); be = {k: t.op(k, 0, 1.3, 14.3, 15.7, 1, .4) for k in 'NESW'}
    t.build('brickwork', B, rev=S, rmat='stonework', foot=11); t.quoins('stonework', S, .55, .38, .05)
    for k in 'NESW': surround(m, 'stonework', t.P[k], be[k], S, .14, .05); m.louvres(t.P[k], be[k], 'plain', 0xcfc6b4, 'plain', 0x15161a, step=.2)
    for k in 'NS': clock(m, t.P[k], 0, 13.1, .92, 'glow-1.4', S, hour=2, mn=20)
    if m.q:
        for y, o in ((11.75, .1), (14.05, .1)): t.band('stonework', y, y+.2, o, S)
    t.band('stonework', 15.95, 16.18, .22, S, .03)
    s_ = 2.3*2**.5; m.lathe('roof-slate', [(s_, 16.14, C(SL, .8)), (s_, 16.2), (s_*.55, 17.5), (0, 19.6)], 4, SL, turn=pi/4, crease=1)
    for a in range(4 if m.q else 0): c, s1 = math.cos(pi/4+a*pi/2), math.sin(pi/4+a*pi/2); m.ridge('plain', (s_*c, 16.22, s_*s1), (s_*.55*c, 17.52, s_*.55*s1), .08, 0x8a8f98, seg=.8); m.ridge('plain', (s_*.55*c, 17.52, s_*.55*s1), (.03*c, 19.62, .03*s1), .08, 0x8a8f98, seg=.8)
    m.rod('plain', (0, 19.4, 0), (0, 22.45, 0), .05, .035, m.n(4, 8, 12), 0xe8e4da); m.rod('plain', (0, 22.4, 0), (0, 22.52, 0), .07, .07, m.n(4, 8, 12), GOLD)
    flag(m, 0, 20.4, 0, 2.2, 1.3, [(1, 0xc02038)])
def flag(m, x, y, z, w, h, bands, d=(-1, 0, 0), g=.95, mat='flutter'):
    """A flag's cloth from its hoist at (x, y..y+h, z), flying along d, its corners weighted to flutter."""
    k = m.n(2, 8, 14); d = V(*d); s_ = V(-d[2], 0, d[0]); y0 = y+h
    for f_, col in bands:
        a, b = y0-f_*h, y0
        for i in range(k):
            p = [(i/k, a), ((i+1)/k, a), ((i+1)/k, b), (i/k, b)]; fold = lambda t: s_*(.1*w*t*math.sin(t*7)); pt = lambda t, v: V(x, 0, z)+d*w*t+fold(t)+V(0, v, 0)
            m.f(mat, [pt(*q) for q in p], [C(col, .9+.16*math.cos(q[0]*7)) for q in p], uv=[(q[0], (q[1]-y)/h, round(q[0]*g, 3)) for q in p])
        y0 = a

def boathouse(m):
    G_, R, W_ = 0x75886a, 0x5a5552, 0xe9e4d8
    h = Hall(m, -7, 7, -5, 5, -.4, 4.1, 2.91, ends='NS')      # the ridge runs along z, gables to N and S? no: along x, as the roof does
    h.ends = 'EW'
    big = h.op('N', 0, 3.8, -.4, 3.1, 0, .16); sm = [(k, x, h.op(k, x, 1.0, 1.0, 2.1, 0, .12)) for k, x in (('N', 5), ('N', -5), ('S', 5), ('S', -5), ('E', 0), ('W', 0))]
    b2 = h.op('S', 0, 3.4, -.4, 2.9, 0, .16); lo = [h.op(k, 0, .9, 4.6, 5.7, 0, .12) for k in 'EW']
    h.build('boards', G_, rev=W_, rmat='trim'); m.footing('stone', m.rect(-7, 7, -5, 5), 0x8f877b, -.02, vents=[(2, -4.5), (2, 4.5), (1, 0), (3, 0)], proud=.08)
    if m.q: m.box('stone', -2.2, 2.2, -4.5, -.06, -5.9, -5, 0x9a9285, skip='y-'); m.box('stone', -2.0, 2.0, -4.5, -.06, 5, 5.9, 0x9a9285, skip='y-')
    for i, (k, x, o) in enumerate(sm):
        if m.q: m.ring('trim', h.P[k], o, -.12, 0, -.04, 0, W_)
        m.window(h.P[k], o, 'trim', W_, 2, 2, lit=k == 'N' and x == 5, sill='trim', scol=W_)
        if m.q and k == 'N': 
            for s_ in (-1, 1): c = (o.u0+o.u1)/2+s_*.88; m.ubox('trim', h.P[k], c-.24, c+.24, .95, 2.15, -.05, 0, 0x3f5a78); [m.ubox('trim', h.P[k], c-.24, c+.24, v, v+.09, -.075, -.05, C(0x3f5a78, .9)) for v in (1.1, 1.92)]
    for o, k in zip(lo, 'EW'): m.louvres(h.P[k], o, 'trim', W_, 'plain', 0x17181a, step=.15); m.ring('trim', h.P[k], o, -.1, 0, -.04, 0, W_) if m.q else None
    for o, k in ((big, 'N'), (b2, 'S')):    # ledged and braced doors
        P = h.P[k]; w = (o.u1-o.u0)/2; m.poly('trim', [P(u, v, .14) for u, v in m.outline(o)], 0xe3ddcf)
        if m.q:
            m.ring('trim', P, o, -.16, 0, -.05, 0, W_, open_=True)
            for i in (0, 1):
                a, b = o.u0+w*i+.03, o.u0+w*(i+1)-.03
                for v in (o.v0+.12, (o.v0+o.v1)/2-.08, o.v1-.28): m.ubox('trim', P, a, b, v, v+.17, .08, .14, W_)
                for u in (a, b-.15): m.ubox('trim', P, u, u+.15, o.v0+.06, o.v1-.06, .085, .14, W_)
                vm = (o.v0+o.v1)/2
                for v0, v1 in ((o.v0+.3, vm-.1), (vm+.1, o.v1-.3)): q = [(a+.15, v0), (b-.15, v1)] if i else [(b-.15, v0), (a+.15, v1)]; m.beam('trim', P(*q[0], .115), P(*q[1], .115), .15, .05, W_, up=P(0, 0, -1)-P(0, 0, 0))
                x = b-.3 if i == 0 else a+.24; m.ubox('plain', P, x, x+.06, vm-.45, vm-.15, .0, .1, IRON)
                for v in (o.v0+.2, o.v1-.2): q = o.u0-.1 if i == 0 else o.u1-.5; m.ubox('plain', P, q, q+.6, v-.03, v+.03, .06, .1, IRON)
    if m.q:
        for x, z in ((-7, -5), (-7, 5), (7, -5), (7, 5)): m.box('trim', x-(.04 if x < 0 else .14), x+(.14 if x < 0 else .04), -.4, 4.15, z-(.04 if z < 0 else .14), z+(.14 if z < 0 else .04), W_)
        h.band('stone', -.4, .12, .06, 0x8f877b, .02 if m.q > 1 else 0, 'y-') if False else None
        for k in 'ESW': u0, u1 = h.span(k); c = [(u0, u1)] if k in 'EW' else [(u0, -1.9), (1.9, u1)]; [m.ubox('stone', h.P[k], a-.05, b+.05, -.4, .1, -.06, 0, 0x8f877b) for a, b in c]
        for a, b in ((-7.05, -2.1), (2.1, 7.05)): m.ubox('stone', h.P['N'], a, b, -.4, .1, -.06, 0, 0x8f877b)
    fn = lambda p: C(R, 1+.12*nz(p, 2))
    m.gable(-7, 7, -5, 5, 4.1, 2.91, .7, .7, .07, 'roof-metal', R, 'plain', 0x5c4a38, tile=0, tr=.12, rcol=0x55504c)
    if m.q:
        for s_ in (-1, 1):
            for x in (-7.68, 7.6): m.beam('trim', (x+.04, 4.1-.7*.582+.02, s_*5.7), (x+.04, 7.06, 0), .05, .24, W_)
            for i in range(9): x = -7+14*i/8; m.beam('plain', (x, 4.12, s_*4.9), (x, 4.1-.7*.582, s_*5.62), .09, .14, 0x5c4a38)
            z = 5.78*s_; y = 4.1-.7*.582-.04; m.beam('plain', (-7.7, y, z), (7.7, y, z), .13, .1, 0x3c3e42); m.rod('plain', (6.9, y, z), (6.9, 3.35, 5.08*s_), .04, None, 6, 0x3c3e42); m.rod('plain', (6.9, 3.35, 5.08*s_), (6.9, -.3, 5.08*s_), .04, None, 6, 0x3c3e42)
        lantern(m, 2.35, 2.6, -5, 0); lantern(m, -2.35, 2.6, -5, 0)
        # Oars racked under the window, a lifebelt.
        for i in range(3): y = .35+.2*i; m.rod('oar', (-6.7, y, -5.1), (-4.1, y+.02, -5.1), .024, None, m.n(3, 5, 8), 0xc79a62); m.box('trim', -4.12, -3.55, y-.07, y+.09, -5.12, -5.09, (0xd94a3a, 0x2e6fb8, 0xe8c040)[i])
        with m.at(3.0, 1.75, -5.09, pitch=90):
            k = m.n(6, 12, 20); m.tube('plain', [(.3*math.cos(tau*i/k), 0, .3*math.sin(tau*i/k)) for i in range(k)], .07, m.n(3, 6, 8), 0xe8602c, closed=True)
    # Three rowing boats keel up on trestles behind.
    for i, (x, c) in enumerate(((3, 0xc24a3a), (0, 0x2e6fb8), (-3, 0xe4dcc6))):
        with m.named('stand', (x, 0, 7.5)): boat(m, c, 90+(i-1)*1.5)
        if 0:
            for d in (-1.3, 1.3):
                m.box('boards', x+d-.05, x+d+.05, .02, .12, 6.75, 8.25, 0x8a6a48)
                for z in (6.95, 8.05): m.beam('boards', (x+d-.2, -.4, z), (x+d, .08, z), .07, .07, 0x7a5c3e); m.beam('boards', (x+d+.2, -.4, z), (x+d, .08, z), .07, .07, 0x7a5c3e)
def boat(m, c, yaw):
    """A rowing boat keel up on its trestles, in its own frame."""
    with m.at(0, 0, 0, yaw=yaw): hull(m, c)
    if m.q:
        for d in (-1.3, 1.3):
            m.box('boards', d-.05, d+.05, .02, .12, -.75, .75, 0x8a6a48)
            for z in (-.55, .55): m.beam('boards', (d-.2, -.4, z), (d, .08, z), .07, .07, 0x7a5c3e); m.beam('boards', (d+.2, -.4, z), (d, .08, z), .07, .07, 0x7a5c3e)
    else: m.box('boards', -1.4, 1.4, -.4, .1, -.3, .3, 0x6a5038)
def hull(m, col, L=3.7, B=.62, H=.5, mat='trim'):
    """A clinker rowing boat, upside down, along z, its gunwale at y .12."""
    n, k = m.n(6, 14, 24), m.n(3, 6, 12); rows = []
    for i in range(n+1):
        t = i/n; z = -L/2+L*t; b = B*max(.0, 1-(max(0, .55-t)/.55)**2.4)**.6*(1-.28*max(0, t-.55)/.45); d = H*(.82+.18*abs(2*t-1)); sh = .1*(2*t-1)**2
        row = []
        for j in range(2*k+1):
            a = -1+2*j/(2*k); e = abs(a); x = b*math.copysign(1-(1-e)**1.7, a); y = .12-sh+d*(1-e**2.6); row.append((x, y, z))
        rows.append(row)
    F, W = [], [p for r in rows for p in r]; w = 2*k+1
    for i in range(n):
        for j in range(2*k): F.append((i*w+j, (i+1)*w+j, (i+1)*w+j+1, i*w+j+1))
    m.mesh(mat, W, F, lambda p, q: C(col, .92+.1*nz(p, .7)), 1)
    if m.q:
        for j in range(1, 2*k):      # the laps of the planks
            if j == k: continue
            a = [V(*rows[i][j])+V(math.copysign(.004, j-k), .006, 0) for i in range(1, n+1)]
            for p, q in zip(a, a[1:]): m.beam(mat, p, q, .014, .014, C(col, .8), skip='z-z+y-')
        m.tube(mat, [V(*rows[i][k])+V(0, .025, 0) for i in range(n+1)], .025, 4, C(col, .75))
        for j in (0, 2*k): m.tube('boards', [V(*rows[i][j]) for i in range(1, n+1)], .03, m.n(3, 5, 6), 0x8a6a48)
    m.poly(mat, [rows[n][j] for j in range(w)], C(col, .8), flip=True)

def kiosk(m):
    W_, PK, CR = 0xf1ebdc, 0xd9607c, 0xf2ead8; h = Hall(m, -1.3, 1.3, -1.3, 1.3, 0, 2.3)
    hatch = h.op('W', 0, 1.7, 1.0, 1.95, 0, .3); d = h.op('E', .35, .8, .12, 2.05, 0, .06); w = [h.op(k, 0, 1.1, 1.05, 1.95, 0, .1) for k in 'NS']
    h.build('boards', W_, rev=PK, rmat='trim', foot=.5); m.footing('stone', m.rect(-1.3, 1.3, -1.3, 1.3), 0xa39c90, 0, y0=-3, proud=.07, steps=[(3, .35, .8, 1, .16)] if False else ())
    P = h.P['W']; m.poly('glow', [P(u, v, .3) for u, v in m.outline(hatch)], 0x7d5c36)
    for o, k in zip(w, 'NS'): m.ring('trim', h.P[k], o, -.08, 0, -.03, 0, PK) if m.q else None; m.window(h.P[k], o, 'trim', CR, 3, 1, sill='trim', scol=PK)
    m.ring('trim', h.P['E'], d, -.08, 0, -.03, 0, PK, open_=True) if m.q else None; m.poly('trim', [h.P['E'](u, v, .05) for u, v in m.outline(d)], PK)
    if m.q:
        Q = h.P['E']; m.ubox('trim', Q, d.u0+.1, d.u1-.1, 1.15, 1.9, .03, .05, CR); m.ubox('trim', Q, d.u0+.1, d.u1-.1, .3, .95, .03, .05, C(PK, .9)); m.ubox('plain', Q, d.u0+.06, d.u0+.1, 1.0, 1.15, 0, .05, 0xb8bcc2)
        m.ring('trim', P, hatch, -.08, 0, -.03, 0, PK); m.ubox('trim', P, -1.0, 1.0, .93, .99, -.32, .06, CR); [m.beam('trim', P(u, .7, 0), P(u, .93, -.26), .04, .05, PK) for u in (-.8, .8)]
        # Behind the hatch: tubs, a cone stand, a coffee machine.
        for i in range(5): u = -.7+.3*i; m.rod('plain', P(u, 1.0, .2), P(u, 1.09, .2), .1, None, m.n(4, 8, 12), (0xf0d8a8, 0xe08898, 0x9a6a4a, 0xb8d8a0, 0xf4eede)[i])
        for i in range(3): m.rod('plain', P(-.62+.09*i, 1.09, .13), P(-.62+.09*i, 1.26, .13), .015, .04, 6, 0xd8a860)
        for i in range(4): m.ubox('plain', P, .74+.0, .8, 1.0+.0, 1.0, 0, 0, 0) if 0 else None
        m.ubox('plain', P, .5, .78, 1.0, 1.32, .12, .29, 0x9aa0a8)
        for x, z in ((-1, -1), (-1, 1), (1, -1), (1, 1)): a, b = x*1.3, z*1.3; m.box('trim', a-.05, a+.05, 0, 2.3, b-.05, b+.05, PK, skip='y-')
        h.band('trim', 0, .16, .035, C(PK, .85), 0, 'y-')
        # A menu board and pennants of flavours beside the hatch.
        m.ubox('plain', P, 1.02, 1.22, 1.05, 1.85, -.025, 0, 0x23282a)
        for i in range(6): m.ubox('plain', P, 1.045, 1.195-.03*(i % 3), 1.73-.11*i, 1.755-.11*i, -.03, -.025, 0xe6e2d4)
    # A striped tented roof with a scalloped valance.
    n, k = m.n(8, 24, 24), m.n(1, 5, 9); R0 = 2.1
    def rim(a, y):  # a rounded square plan
        c, s_ = math.cos(a), math.sin(a); r = 1/(abs(c)**5+abs(s_)**5)**.2; return r
    pr = [(R0*.93*(1-t)+.05*t, 2.42+1.0*(t*.72+.28*t**2.4)) for t in [i/k for i in range(k+1)]]
    for i in range(n):
        a0, a1 = tau*(i-.0)/n, tau*(i+1)/n; col = PK if i % 2 else CR; sub = [(a0+(a1-a0)*j/2) for j in range(3)] if m.q else [a0, a1]
        for b0, b1 in zip(sub, sub[1:]):
            for (r0, y0), (r1, y1) in zip(pr, pr[1:]):
                q = [(r*rim(a, y)*math.cos(a), y, r*rim(a, y)*math.sin(a)) for r, y, a in ((r0, y0, b0), (r1, y1, b0), (r1, y1, b1), (r0, y0, b1))]; m.f('roof-boards', q, C(col, .97) if m.q else mix(PK, CR, .5))
            if m.q:
                e = [(r0*0+pr[0][0]*rim(a, 0)*math.cos(a), pr[0][0]*rim(a, 0)*math.sin(a)) for a in (b0, b1)]; dp = [.2+(.09 if a in sub[1:2] else 0) for a in (b0, b1)]
                m.f('roof-boards', [(e[0][0], 2.42-dp[0], e[0][1]), (e[0][0], 2.42, e[0][1]), (e[1][0], 2.42, e[1][1]), (e[1][0], 2.42-dp[1], e[1][1])], C(col, .95)); m.f('roof-boards', [(e[0][0]*.99, 2.42-dp[0], e[0][1]*.99), (e[1][0]*.99, 2.42-dp[1], e[1][1]*.99), (e[1][0]*.99, 2.42, e[1][1]*.99), (e[0][0]*.99, 2.42, e[0][1]*.99)], C(col, .7))
    m.poly('boards', [(pr[0][0]*rim(tau*i/n, 0)*math.cos(tau*i/n), 2.34, pr[0][0]*rim(tau*i/n, 0)*math.sin(tau*i/n)) for i in range(n)], C(W_, .8), flip=False)
    if m.q:    # an ice cream cone for a finial
        with m.at(0, 3.3, 0): m.lathe('plain', [(0, 0), (.1, .1)], 8, 0xd8a860); m.lathe('plain', [(.09, .06), (.11, .1), (.1, .16), (.05, .2), (0, .21)], m.n(5, 10, 16), CR, crease=70)
ALL = {'campanile': campanile, 'onion-dome-church': onion, 'village-chapel': chapel, 'town-hall': townhall, 'boathouse': boathouse, 'kiosk': kiosk}
