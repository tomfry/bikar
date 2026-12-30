"""Life in the quiet country, and what stands on Mars's skylines. Small things set down by the road where there's nothing else to
see: a camper with its awning out, a bicycle turned over to mend a wheel, a picnic, a harrow behind a tractor; and the three
landmarks of Jezero's ridges. Run `python3 scenes_quiet.py [names...]`: it writes each model and its .far version.
Drawn with scenes_life.py's kit and in the shared materials, as its models are. Fronts face -z; things along a road face -x."""
import os, sys, random
from math import sin, cos, pi
sys.dont_write_bytecode = True
from scenes_life import M, OUT, add, mul, mix, shade, lerp, CREAM, CORAL, TURQ, YELL, PINK, NAVY, WHITE, CHROME, DARK, WOOD
VELORA = os.path.abspath(os.path.join(OUT, '../../../Maps/velora/models'))
ALL = {}
def model(name, note, folder=OUT):
    def d(fn): ALL[name] = (fn, note, folder); return fn
    return d


# ---- by the road
@model('camper-80s', 'A square camper van of the 80s, its awning out to the road (paint)')
def camper(m):
    W, z0, z1, H = .92, -2.25, 2.25, 2.12; one = (1, 1, 1)
    m.box(DARK, -W+.06, W-.06, .28, .5, z0+.1, z1-.1, 'u')
    m.box(None or '#ffffff', -W, W, .42, 1.12, z0, z1, 'ud', mat='paint')
    # Its side in stripes, then cream up to the roof; the nose raked back from the lamps.
    for i, c in enumerate((CORAL, YELL, TURQ)): m.box(c, -W-.006, W+.006, 1.12+i*.07, 1.185+i*.07, z0+.02, z1+.006, 'ud')
    P = [(z0, 1.12), (z1, 1.12), (z1-.06, H), (z0+.62, H)]
    for s in (-1, 1): q = [(s*W, y, z) for z, y in P]; m.face(q[::-1] if s > 0 else q, CREAM)
    m.face([(W, 1.12, z1), (W, H, z1-.06), (-W, H, z1-.06), (-W, 1.12, z1)][::-1], shade(CREAM, .94)); m.face([(-W, 1.12, z0), (W, 1.12, z0), (W, H, z0+.62), (-W, H, z0+.62)][::-1], CREAM)
    m.face([(-W, H, z0+.62), (W, H, z0+.62), (W, H, z1-.06), (-W, H, z1-.06)][::-1], WHITE)
    m.box(WHITE, -W+.12, W-.12, H, H+.3, -.9, 1.7, 'd', taper=.06); m.box(CORAL, -W+.10, W-.10, H+.05, H+.10, -.92, 1.72, 'ud')
    glass = '#4c6876'
    f = lambda x, t: (x, lerp(1.12, H, t), z0+.62*t-.012); m.face([f(-W+.1, .12), f(W-.1, .12), f(W-.14, .88), f(-W+.14, .88)][::-1], glass)
    for s in (-1, 1):
        x = s*(W+.012)
        for a, b, a1 in ((-1.72, -1.02, -1.46), (-.72, .72, -.72), (.92, 1.98, .92)):
            q = [(x, 1.38, a), (x, 1.38, b), (x, 1.96, b), (x, 1.96, a1)]; m.face(q[::-1] if s > 0 else q, glass)
            if m.near and a > -1:            # curtains drawn half back
                for z in (a+.02, b-.24): k = [(x+s*.004, 1.40, z), (x+s*.004, 1.40, z+.22), (x+s*.004, 1.94, z+.22), (x+s*.004, 1.94, z)]; m.face(k[::-1] if s > 0 else k, '#e79a5c')
        for z in (-1.42, 1.36):
            c = (s*(W-.12), .32, z); m.tube(DARK, c, add(c, (s*.13, 0, 0)), .32, n=12, caps=True); m.tube(CHROME, add(c, (s*.131, 0, 0)), add(c, (s*.145, 0, 0)), .19, n=10, caps=True)
        m.box('#fff3cf', *sorted((s*.80, s*.46)), .74, .92, z0-.03, z0); m.box('#f08a2a', *sorted((s*.88, s*.82)), .74, .92, z0-.028, z0); m.box('#c8202a', *sorted((s*.88, s*.72)), .66, .98, z1, z1+.02)
    m.box(DARK, -.44, .44, .72, .94, z0-.02, z0); m.box(DARK, -W-.02, W+.02, .38, .54, z0-.1, z0+.05); m.box(DARK, -W-.02, W+.02, .38, .54, z1-.05, z1+.1)
    # The awning on the road's side, striped, on two poles.
    k = m.n(4, 10); A = lambda t, z: (-W-1.75*t, 2.06-.26*t-.10*sin(pi*t), z)
    for i in range(k):
        a, b = lerp(-1.0, 1.7, i/k), lerp(-1.0, 1.7, (i+1)/k); c = (CORAL, CREAM)[i % 2]; q = [A(1, a), A(1, b), A(0, b), A(0, a)]; m.face(q, c); m.face(q[::-1], shade(c, .72))
        q = [add(A(1, a), (0, -.17, 0)), add(A(1, b), (0, -.17, 0)), A(1, b), A(1, a)]; m.face(q, shade(c, .95)); m.face(q[::-1], shade(c, .75))
    for z in (-.98, 1.68): m.tube(CHROME, (-W-1.73, -.1, z), (-W-1.73, 1.8, z), .02, n=4)


def wheel(m, c, r, lean=0):
    """A bicycle's wheel standing in the zy plane at c, or laid flat."""
    n = m.n(8, 16); R = lambda i, k: (0, r*k*sin(2*pi*i/n), r*k*cos(2*pi*i/n))
    turn = (lambda p: (p[1], 0, p[2])) if lean else (lambda p: p)
    for i in range(n):
        for g in (-1, 1):
            o = (0, g*.014, 0) if lean else (g*.014, 0, 0)
            for a, b, col in ((.93, 1.0, '#1b1b1d'), (.88, .93, '#c9cdd1')) if m.near else ((.88, 1.0, '#2a2a2d'),):
                q = [add(c, add(o, turn(R(*x)))) for x in ((i, a), (i+1, a), (i+1, b), (i, b))]; m.face(q if g > 0 else q[::-1], col)
    if m.near:
        for i in range(8): p = add(c, turn((0, r*.9*sin(pi*i/4+.2), r*.9*cos(pi*i/4+.2)))); m.tube('#a4a9ae', c, p, .004, n=3)
        e = (0, .04, 0) if lean else (.04, 0, 0); m.tube(CHROME, add(c, mul(e, -1)), add(c, e), .022, n=5, caps=True)

def bicycle(m, front=True):
    """A racing bicycle, its nose to -z, wheels on the ground (paint)."""
    r = .335; wheel(m, (0, r, .50), r)
    if front: wheel(m, (0, r, -.50), r)
    T = lambda a, b, w=.017: m.tube('#ffffff', a, b, w, n=5, mat='paint')
    bb, seat, head, crown = (0, .28, .09), (0, .80, .24), (0, .80, -.30), (0, .68, -.345)
    T(bb, seat); T(seat, head); T(bb, crown); T(head, crown, .02)
    for g in (-1, 1): T((g*.035, .33, .48), (g*.02, .29, .10), .010); T((g*.035, .34, .49), (g*.015, .77, .235), .008); T((g*.03, .66, -.35), (g*.045, .335, -.50), .011)
    m.tube(CHROME, seat, (0, .93, .275), .013, n=4); m.box(DARK, -.06, .06, .92, .965, .17, .43, taper=.02)
    m.tube(CHROME, head, (0, .88, -.33), .013, n=4); m.tube(DARK, (-.2, .89, -.41), (.2, .89, -.41), .014, n=4)
    for g in (-1, 1): m.tube(DARK, (g*.2, .89, -.41), (g*.2, .86, -.52), .014, n=4); m.tube(DARK, (g*.2, .86, -.52), (g*.2, .74, -.47), .014, n=4)
    m.tube('#5a5e64', (.03, .28, .09), (.045, .28, .09), .09, n=10, caps=True); m.tube(DARK, (.055, .28, .09), (.055, .13, .02), .012, n=4); m.tube(DARK, (-.055, .28, .09), (-.055, .43, .16), .012, n=4)

@model('bike-upturned', 'A bicycle stood on its saddle and bars, its front wheel off, a pump and a roll of tools by it (paint)')
def upturned(m):
    U = M(m.near); bicycle(U, front=False)          # turned over about its length: up is down and across is back
    for mat, faces in U.F.items():
        for Q, C, vt, N in faces: m.F.setdefault(mat, []).append(([(-x, .965-y, z) for x, y, z in Q], C, vt, [(-a, -b, c) for a, b, c in N] if N else None))
    wheel(m, (-.62, .03, -.55), .335, lean=1)
    m.box('#8a3a2c', -.75, -.45, .0, .02, .22, .56, 'd'); m.box('#e9c04a', -.72, -.66, .02, .05, .26, .52); m.box(CHROME, -.60, -.57, .02, .04, .26, .50); m.tube(CORAL, (-.35, .03, .72), (-.72, .03, .92), .02, n=5, caps=True)

@model('bike-parked', 'A racing bicycle on its stand (paint)')
def parked(m):
    bicycle(m); m.tube(CHROME, (.03, .30, .30), (.20, .0, .36), .01, n=4)

@model('picnic-rug', 'A checked rug, a hamper open on it, plates, a flask and a loaf')
def rug(m):
    n = m.n(4, 8); X, Z = 1.0, 1.25
    for i in range(n):
        for j in range(n):
            a, b, c, d = lerp(-X, X, i/n), lerp(-X, X, (i+1)/n), lerp(-Z, Z, j/n), lerp(-Z, Z, (j+1)/n); k = (i % 2)+(j % 2)
            m.face([(a, .04, d), (b, .04, d), (b, .04, c), (a, .04, c)], (CREAM, '#dd7a68', '#b93a36')[k] if m.near else '#d98a78', 'drape')
    m.box('#b98a4c', .18, .72, .05, .36, -.95, -.55, 'd', top='#6a4a28'); m.box('#a9793e', .70, .76, .30, .70, -.95, -.55)
    if not m.near: return
    for x, z in ((-.35, -.35), (-.15, .45), (.45, .3)): m.lathe(WHITE, [(.10, .05), (.13, .07), (.0, .062)], 8)if 0 else m.tube(WHITE, (x, .045, z), (x, .06, z), .12, n=8, caps=True)
    m.tube(TURQ, (.5, .05, -.2), (.5, .33, -.2), .05, n=7, caps=True); m.tube(CREAM, (.5, .33, -.2), (.5, .39, -.2), .04, n=7, caps=True); m.tube('#c98a45', (-.1, .09, -.05), (.25, .09, .08), .045, n=6, caps=True); m.ball('#c8352e', (-.35, .10, -.35), .045, n=5)

@model('stereo-80s', 'A big cassette player on the grass, its two speakers to the road')
def stereo(m):
    m.box('#c4c8cd', -.09, .09, .02, .36, -.36, .36, 'd', top='#8d9299'); m.box('#24262b', -.094, -.09, .05, .33, -.34, .34, 'r')
    for z in (-.22, .22): m.tube('#6e737a', (-.09, .16, z), (-.105, .16, z), .10, n=10, caps=True); m.tube('#2f3238', (-.105, .16, z), (-.108, .16, z), .075, n=10, caps=True)
    m.box('#e0e3e6', -.10, -.094, .08, .20, -.09, .09, 'r'); m.box(CORAL, -.10, -.094, .28, .31, -.32, .32, 'r')
    if m.near:
        for z in (-.30, .30): m.tube(CHROME, (0, .34, z), (0, .47, z), .012, n=4)
        m.tube(CHROME, (0, .47, -.30), (0, .47, .30), .014, n=4); m.tube(CHROME, (.03, .36, .3), (.05, .95, .46), .005, n=3)

@model('harrow', 'A harrow at work behind a tractor, the earth it has turned')
def harrow(m):
    red, z0 = '#b9402f', 1.75
    m.tube(DARK, (0, .5, z0-.2), (0, .42, z0+.5), .05, n=4)
    for z in (z0+.45, z0+1.25): m.box(red, -1.45, 1.45, .38, .48, z, z+.1)
    for x in (-1.4, -.5, .5, 1.4): m.box(red, x-.04, x+.04, .39, .47, z0+.5, z0+1.3)
    for i in range(m.n(5, 11)):
        x = lerp(-1.38, 1.38, i/(m.n(5, 11)-1))
        for z in (z0+.5, z0+1.3): m.box('#5b5e62', x-.02, x+.02, -.02, .4, z-.02, z+.03, 'ud')
    k, L = m.n(5, 12), m.n(3, 6); e = [(.03, .13)[i % 2] for i in range(k+1)]; c = ('#6b4a30', '#7d5a3b')
    for i in range(k):
        a, b = lerp(-1.55, 1.55, i/k), lerp(-1.55, 1.55, (i+1)/k)
        for j in range(L): p, q = lerp(z0+.7, 11.5, j/L), lerp(z0+.7, 11.5, (j+1)/L); m.face([(a, e[i], q), (b, e[i+1], q), (b, e[i+1], p), (a, e[i], p)], c[i % 2], 'drape')


# ---- Mars's skylines
def needle(m, x, z, h, r, seed, lean=(0, 0)):
    """A pillar of dark basalt, broken off on the slant, its strata in bands."""
    R = random.Random(seed); n, k = m.n(5, 7), m.n(3, 7); t = [i/k for i in range(k+1)]
    P = [[(0, 0, 0)]*n for _ in t]; rr = [R.uniform(.78, 1.2) for _ in range(n)]; cut = R.uniform(0, 6.28)
    for j, v in enumerate(t):
        w = r*(1.45*(1-v)**2.2+.80-.38*v)*(R.uniform(.88, 1.12) if 0 < j < k else 1)
        for i in range(n):
            a = 2*pi*i/n+.25*sin(seed+j); y = h*v*(1-.16*v*(1+cos(a-cut)))
            P[j][i] = (x+lean[0]*h*v*v+w*rr[i]*cos(a), y-(14 if j == 0 else 0), z+lean[1]*h*v*v+w*rr[i]*sin(a))
    for j in range(k):
        for i in range(n):
            q = [P[j][(i+1) % n], P[j][i], P[j+1][i], P[j+1][(i+1) % n]]; c = mix('#3a2224', '#6d3f34', ((j*5+i) % 4)/4*.5+.35*(j/k)); m.face(q[:3], c); m.face([q[0], q[2], q[3]], shade(c, .93))
    top = P[-1]; c = mul([sum(v) for v in zip(*top)], 1/n)
    for i in range(n): m.face([top[(i+1) % n], top[i], c], '#8a5340')

@model('jezero-needles', 'A stand of dark basalt needles on a ridge, sixty metres tall', VELORA)
def needles(m):
    for i, (x, z, h, r, l) in enumerate([(0, 0, 62, 6.5, (.05, 0)), (15, 5, 44, 5.5, (.10, .03)), (-13, 4, 36, 5.2, (-.09, 0)), (27, -3, 27, 5, (.12, 0)), (-25, -4, 21, 5, (-.10, .04)), (6, -12, 24, 4.5, (0, -.1))]):
        if m.near or i < 5: needle(m, x, z, h, r, i*7+3, l)

def ring(m, col, c, r, w, n, mat='plain', d=.8):
    """A flat hoop round the z axis at c."""
    for i in range(n):
        a, b = 2*pi*i/n, 2*pi*(i+1)/n; P = lambda t, k, z: add(c, (k*cos(t), k*sin(t), z))
        m.face([P(a, r-w, -d), P(b, r-w, -d), P(b, r, -d), P(a, r, -d)][::-1], col, mat); m.face([P(a, r-w, d), P(b, r-w, d), P(b, r, d), P(a, r, d)], col, mat)
        m.face([P(a, r, d), P(a, r, -d), P(b, r, -d), P(b, r, d)][::1], shade(col, .85), mat); m.face([P(a, r-w, -d), P(a, r-w, d), P(b, r-w, d), P(b, r-w, -d)], shade(col, .7), mat)

@model('jezero-relay', 'A relay tower on three legs, two great dishes on it and a lamp at its top', VELORA)
def relay(m):
    pale, dark, H = '#d9d2c6', '#4a4650', 58; leg = [(cos(a)*11, sin(a)*11) for a in (pi/2, pi/2+2*pi/3, pi/2-2*pi/3)]
    for x, z in leg:
        m.tube(pale, (x*1.25, -14, z*1.25), (x*.16, H*.72, z*.16), 1.1, .7, n=6)
        for y in (.18, .40): k = 1-.84*y/.72; m.box(dark, x*k-1.1, x*k+1.1, H*y-.6, H*y+.6, z*k-1.1, z*k+1.1)
    for y in (.18, .40):
        k = 1-.84*y/.72; Q = [(x*k, H*y, z*k) for x, z in leg]
        for a, b in zip(Q, Q[1:]+Q[:1]): m.tube(pale, a, b, .45, n=4)
    m.lathe(pale, [(3.2, H*.66), (4.6, H*.70), (4.6, H*.76), (2.0, H*.80), (1.2, H*.80), (.7, H*.97), (.05, H)], 10); m.lathe('#ee6a45', [(4.68, H*.715), (4.68, H*.745)], 10)
    for g, y, r in ((-1, .56, 7.5), (1, .42, 6.0)):          # a dish each way along the ridge, tipped up
        c = (g*4.2, H*y, -1.5); n = m.n(8, 14); d = (g*.62, .42, -.66); u = (0, 0, 0)
        ux = (-d[2], 0, d[0]); l = (ux[0]**2+ux[2]**2)**.5; ux = mul(ux, 1/l); uy = (d[1]*ux[2]-0, d[2]*ux[0]-d[0]*ux[2], -d[1]*ux[0]); uy = uy if uy[1] > 0 else mul(uy, -1)
        E = lambda i, k: add(c, add(mul(d, 3.0+r*.42*k*k), add(mul(ux, r*k*cos(2*pi*i/n)), mul(uy, r*k*sin(2*pi*i/n)))))
        for i in range(n):
            for a, b in ((0, .55), (.55, 1)):
                q = [E(i, a), E(i+1, a), E(i+1, b), E(i, b)] if a else [E(i, 0), E(i+1, b), E(i, b)]; m.face(q, WHITE); m.face(q[::-1], '#b8b0a6')
        m.tube(dark, c, add(c, mul(d, 3.0)), .8, n=5); m.tube(dark, E(0, 0), add(c, mul(d, 3.0+r*.8)), .22, n=4)
    m.ball('#ffd08a', (0, H+.6, 0), .9, n=6, mat='glow-1.4')

@model('jezero-launcher', 'A launching rail climbing out of the ground through nine hoops', VELORA)
def launcher(m):
    L, pale, dark = 150, '#d6cdc0', '#4b4048'; y = lambda t: 3+50*t**1.9; z = lambda t: lerp(L/2, -L/2, t); k = m.n(6, 12)
    for i in range(k):
        a, b = i/k, (i+1)/k
        for g in (-1, 1):
            q = [(g*1.9-.5, y(a), z(a)), (g*1.9+.5, y(a), z(a)), (g*1.9+.5, y(b), z(b)), (g*1.9-.5, y(b), z(b))]; m.face(q, pale); lo = [add(p, (0, -1.6, 0)) for p in q]; m.face(lo[::-1], shade(dark, .8))
            for e in ((0, 3), (2, 1)): m.face([lo[e[0]], lo[e[1]], q[e[1]], q[e[0]]], shade(pale, .82)); m.face([lo[e[0]], lo[e[1]], q[e[1]], q[e[0]]][::-1], shade(pale, .82))
    for i in range(9):
        t = (i+.6)/9; c = (0, y(t)+3.2, z(t)); r = 6.4; ring(m, (CORAL if i % 3 == 2 else pale), c, r, 1.7, m.n(6, 10))
        if m.near: ring(m, '#ffb26a', add(c, (0, 0, -.1)), r-1.0, .22, 10, 'glow-0.9', d=.75)
        for g in (-1, 1): m.tube(dark, (g*r*.82, c[1]-r*.5, c[2]), (g*(r*.9+c[1]*.12+2), -22, c[2]), 1.0, 1.3, n=4)
    m.box(dark, -7, 7, -14, 5.5, L/2-4, L/2+12); m.box(pale, -7.4, 7.4, 5.5, 6.4, L/2-4.4, L/2+12.4)


@model('jezero-bluff', 'A cliff by the road in five beds, basalt, rust, dust, coral and violet', VELORA)
def bluff(m):
    """Seventy metres long, its face to -z: each bed set back from the one under it, broken forward and back along its length, running
    down into the ground at both ends."""
    R = random.Random(41); L, n = 70, m.n(9, 26)
    X = [lerp(-L/2, L/2, i/n)+(R.uniform(-.8, .8) if 0 < i < n else 0) for i in range(n+1)]
    high = lambda x: max(0, 1-abs(2*x/L)**3.2)*(1+.10*sin(x*.31)+.06*sin(x*.83+1))
    lie = lambda x: 6*(1-(2*x/L)**2)+1.6*sin(x*.23+2)+.9*sin(x*.61)          # how far forward it comes
    # Each bed: its foot and top (of 1), how far back its face stands, how far that leans, its two colours.
    beds = [(-.45, .20, 0, .5, '#382c38', '#463440'), (.20, .40, 1.5, .3, '#8e4128', '#a34d30'), (.40, .52, 1.0, .9, '#d8a47c', '#e2b48c'),
            (.52, .80, 2.3, .5, '#b85a38', '#a24c34'), (.80, 1.0, 3.6, .9, '#5a3c56', '#6c4a60')]
    H = 15.5
    for b, (y0, y1, back, lean, c0, c1) in enumerate(beds):
        rows = [y0, y1] if not m.near or y1-y0 < .15 else [y0, (y0+y1)/2, y1]
        jag = [R.uniform(-.55, .55) for _ in X]
        def P(i, y, j=0): h = high(X[i])*H; return (X[i], (y*h if y > 0 else y*H), -lie(X[i])+back+lean*(y-y0)/(y1-y0)+(jag[i]+(R2[j][i] if j else 0)))
        R2 = [[R.uniform(-.35, .35) for _ in X] for _ in range(3)]
        for i in range(n):
            for j, (a, c) in enumerate(zip(rows, rows[1:])):
                q = [P(i+1, a, j), P(i, a, j), P(i, c, j+1), P(i+1, c, j+1)]; col = shade(mix(c0, c1, R.random()), R.uniform(.92, 1.06))
                m.face([q[0], q[1], q[2]], col, 'strata'); m.face([q[0], q[2], q[3]], shade(col, .95), 'strata')
            # The ledge on top of it, dust lying on it, back under the next.
            q = [P(i+1, y1, len(rows)-1), P(i, y1, len(rows)-1)]; z = 5.5 if b < 4 else 24
            if b < 4: k = [add(p, (0, .25, z)) for p in q]
            else: k = [(p[0]*1.05, -5, p[2]+z) for p in q]                     # the last runs down the far side
            m.face([q[0], q[1], k[1], k[0]], mix('#d8a47c', '#b5663f', R.random()*.6), 'strata')
    # What has come down from it, along its foot.
    for i in range(m.n(5, 15)):
        x = R.uniform(-L*.42, L*.42); r = R.uniform(.35, 1.5); z = -lie(x)-R.uniform(.6, 4.5)
        with m.at(x, 0, z, R.uniform(0, 360)): m.box(('#463440', '#a34d30', '#8a4632')[i % 3], -r, r, -.8, r*R.uniform(.7, 1.1), -r*.8, r*.8, 'd', mat='strata', taper=r*.28)

def tube_line(m, col, P, r, glow='glow-1.4'):
    for a, b in zip(P, P[1:]): m.tube(col, a, b, r, n=6, mat=glow)

@model('neon-half-sun', 'A low half sun of five neon slats on a dark plinth', VELORA)
def half_sun(m):
    m.box('#120c24', -2.2, 2.2, -.5, .22, -.35, .35, 'd', top='#241a40')
    for i, c in enumerate(('#ff2e88', '#ff4a78', '#ff7058', '#ff9a44', '#ffc24a')):
        y = .42+i*.36; w = (max(0, 1-((y-.22)/2.0)**2))**.5*1.95
        m.box(c, -w, w, y, y+.24-.03*i, -.07, .07, mat='glow-1.2')
    k = m.n(8, 18); tube_line(m, '#ff5aa0', [(2.1*cos(pi*i/k), .22+2.1*sin(pi*i/k), 0) for i in range(k+1)], .035)

@model('neon-wedges', 'Three low dark wedges in a row, their edges drawn in cyan light', VELORA)
def wedges(m):
    for x, h, c in ((-2.6, 1.0, '#22e4ff'), (0, 1.55, '#8b5cff'), (2.6, .8, '#22e4ff')):
        w, d = 1.05, .8; T, B = [(x-w*.1, h, 0)], [(x-w, 0, -d), (x+w, 0, -d), (x+w, 0, d), (x-w, 0, d)]
        F = [add(b, (0, -.5, 0)) for b in B]
        for i in range(4):
            a, b = B[i], B[(i+1) % 4]; m.face([b, a, T[0]], ('#1c1436', '#150f2a')[i % 2]); m.face([F[(i+1) % 4], F[i], a, b], '#0e0a1c')
            tube_line(m, c, [a, T[0]], .028); tube_line(m, c, [a, b], .028)

@model('neon-chevrons', 'Four low chevrons of light along the ground, one after another', VELORA)
def neon_chevrons(m):
    for i in range(4):
        z, c = -i*1.7, ('#ff2e88', '#d93cc0', '#8b5cff', '#22e4ff')[i]
        for g in (-1, 1): m.box('#120c24', *sorted((g*.05, g*1.15)), -.4, .08, z-.5, z+.5, 'd')
        tube_line(m, c, [(-1.1, .16, z+.42), (0, .16, z-.42), (1.1, .16, z+.42)], .05)


# ---- on the road: what friends paint on a climb the night before
# Each letter's strokes in a box 1 by 1, x across and y the way you ride.
HAND = {'A': (.9, [[(0, 0), (.45, 1), (.9, 0)], [(.18, .36), (.74, .36)]]), 'C': (.8, [[(.8, .84), (.5, 1), (.12, .86), (0, .5), (.12, .14), (.5, 0), (.8, .16)]]),
        'E': (.72, [[(.72, 1), (0, 1), (0, 0), (.72, 0)], [(0, .52), (.6, .52)]]), 'F': (.72, [[(.72, 1), (0, 1), (0, 0)], [(0, .54), (.6, .54)]]),
        'G': (.86, [[(.82, .84), (.5, 1), (.12, .86), (0, .5), (.12, .14), (.5, 0), (.84, .14), (.84, .46), (.5, .46)]]), 'I': (0, [[(0, 0), (0, 1)]]),
        'L': (.7, [[(0, 1), (0, 0), (.7, 0)]]), 'M': (1.05, [[(0, 0), (.06, 1), (.52, .36), (1, 1), (1.05, 0)]]), 'N': (.85, [[(0, 0), (0, 1), (.85, 0), (.85, 1)]]),
        'O': (.9, [[(.45, 1), (.12, .86), (0, .5), (.12, .14), (.45, 0), (.78, .14), (.9, .5), (.78, .86), (.45, 1)]]),
        'R': (.8, [[(0, 0), (0, 1), (.6, 1), (.78, .78), (.6, .52), (0, .5)], [(.4, .5), (.8, 0)]]), 'S': (.8, [[(.78, .86), (.4, 1), (.04, .8), (.2, .56), (.6, .46), (.78, .2), (.4, 0), (0, .14)]]),
        'T': (.85, [[(0, 1), (.85, 1)], [(.43, 1), (.43, 0)]]), 'U': (.85, [[(0, 1), (0, .2), (.2, 0), (.65, 0), (.85, .2), (.85, 1)]]), 'V': (.9, [[(0, 1), (.45, 0), (.9, 1)]]),
        'Z': (.85, [[(0, 1), (.85, 1), (0, 0), (.85, 0)]]), '*': (1.1, [[(.55, 0), (.05, .55), (.05, .85), (.3, 1), (.55, .76), (.8, 1), (1.05, .85), (1.05, .55), (.55, 0)]])}

def roller(m, word, x, z, wide, long, col, R, brush=.2):
    """A word in emulsion off a roller, `wide` metres across from its middle at x, its foot at z and its letters `long` metres up the
    road: its strokes all one width as seen from a saddle, no two letters quite level, the paint thinner where the roller ran dry."""
    gap = .46; k = (wide-brush-gap*(len(word)-1))/max(.01, sum(HAND[c][0] for c in word)); u = x-wide/2+brush/2
    for c in word:
        w, strokes = HAND[c]; up, tip = R.uniform(-.12, .12), R.uniform(-.05, .05)
        for st in strokes:
            P = [(u+a*k+tip*b+R.uniform(-.02, .02), z-up-b*long+R.uniform(-.05, .05)) for a, b in st]
            for i, (a, b) in enumerate(zip(P, P[1:])):
                dx, dz = b[0]-a[0], b[1]-a[1]; l = max(1e-3, (dx*dx+dz*dz)**.5); dx, dz = dx/l, dz/l
                # (A stroke across the road is drawn deeper, or from a saddle it's a hair beside one up it.)
                h = brush/2*(1+1.1*abs(dx)); e = h*.35; n = max(1, round(l/1.1)) if m.near else 1
                p, q = (a[0]-dx*e, a[1]-dz*e), (b[0]+dx*e, b[1]+dz*e)
                for j in range(n):
                    s, t = [(p[0]+(q[0]-p[0])*f/n, p[1]+(q[1]-p[1])*f/n) for f in (j, j+1)]
                    m.face([(s[0]-dz*h, 0, s[1]+dx*h), (t[0]-dz*h, 0, t[1]+dx*h), (t[0]+dz*h, 0, t[1]-dx*h), (s[0]+dz*h, 0, s[1]-dx*h)], shade(col, R.uniform(.9, 1)), 'roller')
        u += w*k+gap

CHALK, SUNNY, ROSY, SKY = '#d9d5c8', '#d8b04a', '#c8648a', '#6aa6b4'
def names(seed, *words):
    def build(m):
        R = random.Random(seed)
        for word in words: roller(m, *word, R)
    return build
model('climb-names-1', 'Painted on a climb: FORZA NINA, and a heart', VELORA)(names(3, ('FORZA', -.2, 0, 4.6, 2.6, CHALK), ('NINA', -.5, -3.6, 3.6, 2.6, CHALK), ('*', 2.6, -3.9, 1.2, 1.9, ROSY)))
model('climb-names-2', 'Painted on a climb: ALLEZ OTTO', VELORA)(names(5, ('ALLEZ', 1.0, 0, 4.4, 2.6, SUNNY), ('OTTO', 1.3, -3.7, 3.8, 2.8, CHALK)))
model('climb-names-3', 'Painted on a climb: VAI LUCE, and GO MILA in the other lane', VELORA)(names(9, ('VAI', -1.9, 0, 2.6, 2.5, CHALK), ('LUCE', -1.8, -3.5, 3.4, 2.7, SKY), ('GO', 2.3, -6.8, 1.9, 2.3, ROSY), ('MILA', 2.3, -10, 3.3, 2.6, CHALK)))


# ---- by the harbour
@model('wall-advert-fizzwheel', "A cola's advert painted up the end of a house, two storeys high", VELORA)
def advert(m):
    w, h, d = 1.41, 6.1, .05
    m.face([(w, 0, -d), (-w, 0, -d), (-w, h, -d), (w, h, -d)], '#ffffff', 'advert', vt=[(0, 0), (1, 0), (1, 1), (0, 1)])
    for s in (-1, 1): q = [(s*w, 0, -d), (s*w, h, -d), (s*w, h, .1), (s*w, 0, .1)]; m.face(q[::-1] if s > 0 else q, '#b9ad92', 'plain')
    m.face([(-w, h, -d), (w, h, -d), (w, h, .1), (-w, h, .1)][::-1], '#b9ad92', 'plain')


if __name__ == '__main__':
    want = sys.argv[1:]
    for name, (fn, note, folder) in ALL.items():
        if want and name not in want: continue
        r = []
        for near in (True, False): m = M(near); fn(m); r.append(m.write(name+('' if near else '.far'), f"{note} ({'velora' if folder == VELORA else 'base'}:{name})", folder, 'scenes_quiet.py'))
        print(f'{name:18s} full {r[0]:5d}  far {r[1]:5d}')
