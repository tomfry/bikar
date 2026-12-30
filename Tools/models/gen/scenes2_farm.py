"""Scenes of the coast and the farmland (scenes-2.py)."""
from scenes2_props import *

def coil(s, x, z, r, col=0xB59A6C, turns=3, tube=.026):
    """A coil of rope laid down flat, its end trailing off."""
    if s.q == 0: s.cyl(x, 0, z, r, .13, 9, 'plain', k(col, .85)); return
    for i in range(turns):
        rr = r-.012*i; s.ring((x+.012*math.sin(i*2), tube*.9+i*tube*1.65, z+.012*math.cos(i*3)), (0, 1, 0), rr-tube, tube, 14, 5, 'canvas', k(col, (.9, 1.05, .97)[i % 3]))
    s.ring((x, tube*.9, z), (0, 1, 0), r*.6, tube, 12, 5, 'canvas', k(col, .8))
    s.tube([(x+r*.9, tube, z), (x+r*.95, tube, z+r*.45), (x+r*.6, tube, z+r*.85), (x+r*.75, tube, z+r*1.0)], tube*.9, 5, 'canvas', col)

def buoy(s, x, y, z, r, h, col, band=0xEDEAE0, key='', axis=(0, 1, 0)):
    """A moulded pot buoy: a round-shouldered float, a painted band, its spindle through it."""
    pr = [(r*.35, 0), (r*.8, h*.12), (r, h*.34), (r, h*.44), (r, h*.6), (r*.82, h*.8), (r*.3, h*.94)]; cc = [k(col, .8), col, col, band, band, k(col, 1.05), k(col, 1.05)]
    if s.q == 0: pr, cc = [(r*.5, 0), (r, h*.4), (r*.4, h*.94)], [col]*3
    s.lathe(x, y, z, pr, 10, 'steel', col, axis=axis, cols=cc)
    if s.q: a = norm(axis); s.tube([add((x, y, z), mul(a, -h*.1)), add((x, y, z), mul(a, h*1.16))], r*.14, 5, 'timber', 0x6A5840)

def lobsterpot(s, x, y, z, yaw, key, col=0x93795A):
    """A creel: a slatted base, three bent hoops, laths along it, tarred netting, its mouth."""
    W, H, L = .55, .42, .74
    with s.at(x, y, z, yaw):
        g = s.rng(('pot', key)); w = W/2
        def hoop(t): a = PI*t; return (-w*math.cos(a)*(1 if abs(math.cos(a)) > .7 else .98), .06+(H-.07)*math.sin(a)**.62)
        if s.q == 0:
            P = [hoop(i/4) for i in range(5)]
            for i in range(4): a, b = P[i], P[i+1]; s.face('planks-z', [(a[0], a[1], -L/2), (a[0], a[1], L/2), (b[0], b[1], L/2), (b[0], b[1], -L/2)], k(col, .62))
            for e in (-1, 1): q = [(p[0], p[1], e*L/2) for p in P]; s.face('plain', q if e < 0 else q[::-1], 0x33403A)
            return
        for sx in (-1, 1): s.beam((sx*(w-.02), .025, -L/2), (sx*(w-.02), .025, L/2), .04, .05, 'timber', k(col, .8))
        for i in range(5): z0 = -L/2+.04+i*(L-.08)/4; s.beam((-w, .055, z0), (w, .055, z0), .06, .015, 'timber', k(col, g.uniform(.75, .95)))
        N = 8 if s.q == 1 else 14; P = [hoop(i/N) for i in range(N+1)]
        for z0 in (-L/2+.03, 0, L/2-.03): s.tube([(p[0], p[1], z0) for p in P], .013, 5, 'timber', k(col, .9))
        m = 7 if s.q == 1 else 9
        for i in range(m):
            p = hoop((i+.5)/m); a = PI*(i+.5)/m; s.beam((p[0]*1.03, p[1]+.008, -L/2), (p[0]*1.03, p[1]+.008, L/2), .038, .01, 'timber', k(col, g.uniform(.85, 1.2)), up=(-math.cos(a), math.sin(a)+.2, 0))
        P = [hoop(i/8) for i in range(9)]
        for i in range(8): a, b = P[i], P[i+1]; s.face('plain', [(a[0]*.93, a[1]*.95, -L/2+.03), (a[0]*.93, a[1]*.95, L/2-.03), (b[0]*.93, b[1]*.95, L/2-.03), (b[0]*.93, b[1]*.95, -L/2+.03)], 0x1E2B2A)
        for e in (-1, 1):       # net over the ends, drawn in to the mouth
            c0 = (0, .2, e*(L/2-.16)); q = [(p[0]*.96, p[1]*.98, e*(L/2-.03)) for p in P]; r = [(.07*math.cos(PI-PI*2*i/9), .2+.07*math.sin(PI-PI*2*i/9), e*(L/2-.13)) for i in range(10)]
            for i in range(8): f = [q[i], q[i+1], r[min(i+1, 9)], r[i]]; s.face('canvas', f if e < 0 else f[::-1], k(0x3E5A50, g.uniform(.7, 1.15)))
            f = [q[8], q[0], r[0], r[9], r[8]]; s.face('canvas', f if e < 0 else f[::-1], 0x33483F)
            s.face('plain', [(v[0], v[1], v[2]+e*.002) for v in (r[:9] if e < 0 else r[:9][::-1])], 0x0E1414)
            for a, b in ((-.6, .3), (0, .55), (.6, .3)): s.tube([(a*w, .06, e*(L/2-.02)), (b*w*.3, H*.86, e*(L/2-.02))], .005, 3, 'plain', 0x5E7A66, caps=(False, False))
            for y0 in (.14, .24, .33): s.tube([(-w*.93*math.sqrt(1-(y0/H)**3), y0, e*(L/2-.02)), (w*.93*math.sqrt(1-(y0/H)**3), y0, e*(L/2-.02))], .005, 3, 'plain', 0x5E7A66, caps=(False, False))

def fishbox(s, x, z, yaw, key, col=0x3E7391, y=0):
    """A moulded fish box, ribbed, a little ice and a few fish in it."""
    with s.at(x, y, z, yaw):
        w, h, l = .62, .36, .8; g = s.rng(('fb', key))
        if s.q == 0: s.box(0, 0, 0, w, h, l, 'steel', col, top=0xB4C2CA, topmat='plain'); return
        for sx in (-1, 1): s.box(sx*(w/2-.012), 0, 0, .024, h, l, 'steel', col, ch=.008); s.box(sx*(w/2+.008), h-.05, 0, .03, .05, l+.05, 'steel', k(col, 1.12), ch=.01, bottom=True)
        for sz in (-1, 1): s.box(0, 0, sz*(l/2-.012), w, h, .024, 'steel', k(col, .95), ch=.008); s.box(0, h-.05, sz*(l/2+.008), w+.05, .05, .03, 'steel', k(col, 1.12), ch=.01, bottom=True); s.box(0, h*.5, sz*(l/2+.004), .2, .07, .012, 'plain', 0x16242C)
        for sx in (-1, 1):
            for i in range(4): s.box(sx*(w/2+.006), .02, -l/2+.13+i*(l-.26)/3, .014, h-.08, .035, 'steel', k(col, .92))
        n = 6; 
        for i in range(n):
            for j in range(4):
                a = [(-w/2+.024+(w-.048)*(j+u)/4, h*.62+.03*math.sin((i+v)*2.3+(j+u)*3.7), -l/2+.024+(l-.048)*(i+v)/n) for u, v in ((0, 0), (0, 1), (1, 1), (1, 0))]; s.face('plain', a, k(0xC6D3DA, g.uniform(.88, 1.08)))
        for i in range(7 if s.q == 1 else 10):
            px, pz, a = g.uniform(-.15, .15), g.uniform(-.24, .24), g.uniform(-.5, .5)+PI/2*(g.random() < .7); L = g.uniform(.24, .32); y0 = h*.66+i*.007
            with s.at(px, y0+.02, pz, a):
                pts = [(-L/2, .004), (-L*.36, .026), (-L*.05, .036), (L*.25, .02), (L*.36, .008)]
                for sd in (1, -1):
                    for (u0, r0), (u1, r1) in zip(pts, pts[1:]): f = [(u0, .018, 0), (u0, 0, sd*r0), (u1, 0, sd*r1), (u1, .018, 0)]; s.face('steel', f if sd > 0 else f[::-1], [0x4E6470, 0xB9C3C6, 0xC2CACC, 0x55707C])
                s.face('steel', [(L*.34, .01, 0), (L*.5, .004, .04), (L*.46, .008, 0), (L*.5, .004, -.04)], 0x6E808A)

def anchor(s, x, z, yaw=0):
    """A fisherman's anchor lying over on one arm: shank, ring, stock, arms and their palms."""
    with s.at(x, .06, z, yaw):
        I = 0x4A3B33; s.tube([(0, .0, 0), (0, .12, .6), (0, .25, 1.22)], [.045, .036, .03], 7, 'rust', I)
        s.ring((0, .3, 1.31), (1, .2, 0), .065, .013, 12, 5, 'rust', I)
        A = [(-.42*math.sin(t), .32*abs(math.sin(t))*(1 if t > 0 else -.02)+.02, .28*(1-math.cos(t))) for t in [(-1.25+2.5*i/8) for i in range(9)]]; s.tube(A, [.02, .028, .034, .04, .046, .04, .034, .028, .02], 6, 'rust', I)
        for e in (0, -1):
            p, q = A[e], A[1 if e == 0 else -2]; d = norm(sub(p, q)); u = (0, d[0]*(1 if e else -1)*0+.94, -.34); w = norm(cross(d, u)); T = [add(p, mul(d, .07)), add(sub(p, mul(d, .02)), mul(w, .075)), sub(p, mul(d, .11)), add(sub(p, mul(d, .02)), mul(w, -.075))]
            nn = cross(sub(T[1], T[0]), sub(T[2], T[0])); s.face('rust', T, k(I, 1.15)); s.face('rust', [add(v, mul(norm(nn), -.014)) for v in T][::-1], k(I, .8))
        s.tube([(-.36, .19, 1.08), (.36, .25, 1.08)], .026, 6, 'rust', I)
        for e in (-1, 1): s.ball(e*.37, .22+e*.03, 1.08, .042, I, mat='rust')

def lobster_pots(s):
    for i, (x, y, z, a) in enumerate(((0, 0, -.82, .05), (0, 0, 0, -.08), (0, 0, .82, .03), (.05, .44, -.41, .1), (.05, .44, .41, -.06))): s.stand(x, z); lobsterpot(s, x, y, z, a, i)
    for i, (x, z, cc) in enumerate(((.75, -.8, 0xC23A30), (.85, -.35, 0xD8B03A), (.95, .1, 0xE4E0D4))): s.stand(x, z); buoy(s, x, .02, z, .145, .32, cc, band=0xEDEAE0 if i < 2 else 0xC23A30, axis=((.25, 1, .1), (.1, 1, -.3), (-.2, 1, .2))[i])
    s.stand(-.2, 1.5); coil(s, -.2, 1.5, .34)
    s.stand(1.3, -1.4); s.post(1.3, -1.4, 2.3, .08, 'timber', 0x857866, top='point')
    for i, cc in enumerate((0xC23A30, 0xE4E0D4, 0xD8B03A, 0x33669E)):
        d = 1 if i % 2 == 0 else -1; y = .9+i*.33; buoy(s, 1.3+.125*d, y, -1.4, .115, .27, cc, band=(0xEDEAE0, 0x33669E, 0x26282B, 0xEDEAE0)[i]); s.rope((1.3+.125*d, y+.31, -1.4), (1.3+.03*d, y+.42, -1.4), .008, 0xC8B890)
    s.stand(-1.3, 1.3); anchor(s, -1.3, 1.3)
    s.stand(1.2, .8); fishbox(s, 1.2, .8, .12, 1)
    s.stand(1.2, 1.75); fishbox(s, 1.2, 1.75, -.15, 2, 0xC9782F); fishbox(s, 1.22, 1.73, -.02, 3, 0x3E7391, y=.36) if False else None

def net_rack(s):
    W = 0x857866; zs = (-3, 0, 3); X = .8
    for z in zs: s.stand(X, z); s.post(X, z, 2.2, .11, 'timber', W, top='slope'); s.beam((X, 1.75, z+(.05 if z < 3 else -.05)), (X, 2.1, z+(.42 if z < 3 else -.42)), .05, .06, 'timber', k(W, .9)) if s.q else None
    s.base(); g = s.rng('net')
    for a, b in ((-3, 0), (0, 3)):
        s.tube([(X, 2.1, a), (X, 2.075, (a+b)/2), (X, 2.1, b)], .036, 7, 'drape-timber', k(W, 1.06)); f = a < 0; NET = 0x35676D if f else 0x3E7A62
        n, m = ((4, 2), (14, 8), (26, 14))[s.q]
        def P(u, v):    # gathered over the rail, bellied and swagged toward its foot
            sw = math.sin(u*PI*5+(0 if f else 1))*(.03+.05*v); edge = .16*math.sin(PI*u*3)*v**2; return (X-.05-.10*math.sin(PI*v)*(.6+.4*math.sin(u*9))+sw, 2.09-1.55*v*(1-.1*math.sin(PI*u*2+.5))+edge*.6, a+.06+(b-a-.12)*u)
        if s.q == 0:
            for i in range(n):
                for j in range(m): s.face('drape', [P(i/n, j/m), P(i/n, (j+1)/m), P((i+1)/n, (j+1)/m), P((i+1)/n, j/m)], mix(NET, 0x7A8A80, .3))
        else:
            for i in range(n+1):        # the meshes, knotted slantwise: strands both ways
                for d in (-1, 1):
                    for j in range(m):
                        u0 = (i+(d*j))/n; u1 = u0+d/n
                        if not (0 <= u0 <= 1 and 0 <= u1 <= 1):
                            u0, u1 = u0 % 1, (u0 % 1)+d/n
                            if not 0 <= u1 <= 1: continue
                        p, q = P(u0, j/m), P(u1, (j+1)/m); w = .009; dz = norm(cross(sub(q, p), (1, 0, 0))); e = mul(dz, w); s.face('drape', [add(p, e), add(q, e), sub(q, e), sub(p, e)], k(NET, g.uniform(.8, 1.25)))
            for i in range(n):          # the bunched part over the rail, and the head and foot ropes
                p, q = P(i/n, .02), P((i+1)/n, .02); s.face('drape-canvas', [(X-.05, 2.12, p[2]), (X-.07, 1.93-.05*math.sin(i*1.9), p[2]), (X-.07, 1.93-.05*math.sin(i*1.9+1.9), q[2]), (X-.05, 2.12, q[2])], k(NET, g.uniform(.6, .95)))
            s.tube([P(i/n, 1) for i in range(n+1)], .014, 4, 'drape', 0xB8A27A, caps=(False, False))
        for i in range(6):
            p = P((i+.5)/6, 1); s.lathe(p[0], p[1]-.075, p[2]-.05, [(.02, 0), (.055, .025), (.055, .085), (.02, .11)], 8, 'drape', 0xCE6A2C, axis=(0, 0, 1))
    s.stand(-1.3, .43)
    with s.at(-1.3, .0, .43, .16): 
        with s.at(0, .62, 0, roll=PI): boat(s, 3.6, 1.32, .52, 0xB8402F, key='net', inner=0x8A7658)
        for z in (-.9, .9): s.log((-.62, .06, z), (.62, .06, z), .07, .065, 8, BARK, CUT, key=z)
    s.stand(-.4, 2.6); coil(s, -.4, 2.6, .35)

def lamp(s, x, z, h=3.5, iron=0x24463C):
    """A cast seafront lamp: a stepped base, a fluted shaft, a ladder bar, a lantern with its panes and cap."""
    if s.q == 0:
        s.lathe(x, -.2, z, [(.17, 0), (.12, .8), (.05, .9), (.04, h+.2)], 7, 'iron', iron); s.lathe(x, h+.02, z, [(.1, 0), (.17, .36)], 6, 'glow-1.4', 0xFFE2B0); s.lathe(x, h+.38, z, [(.22, 0), (.03, .2)], 6, 'iron', iron); return
    s.lathe(x, -.2, z, [(.21, 0), (.21, .32), (.17, .36), (.155, .72), (.17, .76), (.115, .84), (.075, .98), (.06, 1.05)], 10, 'iron', iron)
    s.lathe(x, .84, z, [(.058, 0), (.042, h-1.0)], 10, 'iron', k(iron, 1.05)); 
    for y in (1.6, h-.45): s.lathe(x, y, z, [(.05, 0), (.075, .025), (.075, .05), (.05, .075)], 10, 'iron', iron, cap=False)
    s.tube([(x, h-.5, z-.3), (x, h-.5, z+.3)], .013, 5, 'iron', iron); s.ball(x, h-.5, z-.31, .025, iron, mat='iron'); s.ball(x, h-.5, z+.31, .025, iron, mat='iron')
    s.lathe(x, h-.16, z, [(.045, 0), (.09, .1), (.115, .16), (.115, .185)], 8, 'iron', iron)
    s.lathe(x, h+.03, z, [(.1, 0), (.165, .35)], 6, 'glow-1.4', 0xFFE2B0, exact=True, cap=False)
    for i in range(6): a = 2*PI*i/6; s.beam((x+.103*math.cos(a), h+.02, z+.103*math.sin(a)), (x+.17*math.cos(a), h+.385, z+.17*math.sin(a)), .016, .016, 'iron', iron)
    s.lathe(x, h+.38, z, [(.21, 0), (.215, .02), (.12, .1), (.07, .17), (.08, .19), (.03, .22), (.02, .27)], 12, 'iron', iron); s.ball(x, h+.665, z, .028, iron, mat='iron')

def seawall(s, a, b, key):
    """A length of dressed sea wall along z, a rounded coping in slabs over it."""
    n = max(1, round((b-a)/2.9)); l = (b-a)/n
    for i in range(n):
        z = a+l*(i+.5); s.stand(0, z); g = s.rng((key, i))
        s.box(0, -.3, z, .44, 1.02, l+(.06 if 0 < i < n-1 else .03), 'stone', 0xBFB6A2, taper=.96, skip='')
        m = 1 if s.q == 0 else 3
        for j in range(m):
            w = l/m; s.box(0, .71, z-l/2+w*(j+.5), .5, .14, w-(.012 if s.q else -.06), 'granite', k(0xD3CBB9, g.uniform(.93, 1.05)), ch=.03, bottom=True, jit=.004, key=j)

def promenade(s):
    seawall(s, -20, -3.2, 'a'); seawall(s, -.8, 20, 'b')
    for z in (-3.2, -.8):
        s.stand(0, z); s.box(0, -.3, z, .62, 1.32, .62, 'stone', 0xBFB6A2, ch=.015); s.box(0, 1.02, z, .7, .1, .7, 'granite', 0xD6CEBC, ch=.025, bottom=True)
        if s.q: s.lathe(0, 1.12, z, [(.28, 0), (.2, .05), (.05, .08)], 4, 'granite', 0xD6CEBC, twist=PI/4, exact=True)
        else: s.box(0, 1.12, z, .4, .07, .4, 'granite', 0xD6CEBC)
    s.stand(0, -2, 'footing')
    for i in range(3): s.box(.6+i*.5, -.25-i*.14, -2, .54, .3, 2.2, 'granite', k(0xC9C1AE, 1-.05*i), ch=.02, jit=.004, key=i)
    for z in (-13.8, .2, 14.2): s.stand(-.75, z); lamp(s, -.75, z)
    for z in (-9, 7): s.stand(-1, z); bench(s, -1, z, PI, 0x3A6E9E, 0x24363A) if False else bench(s, -1, z, 0, 0x3A6E9E, 0x2A3A3C)
    s.stand(-.9, 3)     # the coin telescope
    if s.q == 0: s.lathe(-.9, -.2, 3, [(.11, 0), (.05, 1.5)], 6, 'iron', 0x3E5A66, exact=True); s.lathe(-1.14, 1.42, 3, [(.08, 0), (.12, .64)], 7, 'steel', 0xA9B2B6, axis=(1, 0, 0), exact=True)
    else: s.lathe(-.9, -.2, 3, [(.13, 0), (.13, .23), (.1, .26), (.062, .32), (.05, 1.36), (.08, 1.4), (.08, 1.47)], 12, 'iron', 0x3E5A66)
    with s.at(-.9, 1.42, 3, roll=.12):
      if s.q:
        if s.q:
            for sz in (-1, 1): s.box(0, -.14, sz*.12, .07, .22, .02, 'iron', 0x3E5A66, bottom=True)
        s.lathe(-.24, 0, 0, [(.05, 0), (.052, .03), (.09, .07), (.1, .3), (.1, .5), (.125, .54), (.125, .64), (.105, .64), (.105, .6)], 14, 'steel', 0xA9B2B6, axis=(1, 0, 0)); s.disc((.355, 0, 0), (1, 0, 0), .1, 12, 0x1A2B3A, mat='plain')
        s.box(0, -.16, 0, .13, .1, .16, 'steel', 0xC9A23A, ch=.01, bottom=True) if s.q else None
    s.stand(-.7, -17.5); lifebuoy(s, -.7, -17.5)
    s.stand(-.9, 18.5); fingerpost(s, -.9, 18.5, 2.4, [(PI/2, 'HARBOUR'), (-PI/2, 'LIGHTHOUSE')], 0x2E6494)

def fingerpost(s, x, z, h, arms, tip, post=0xE9E7DF, arm=0xEFEDE5, key=''):
    """A painted fingerpost: a chamfered post and its cap, pointed boards with their names cut and painted. Each arm is
    (the way it points, turned from +x about y; its word)."""
    s.post(x, z, h, .105, 'painted-planks', post, bury=.2, ch=.018); s.box(x, h, z, .15, .035, .15, 'painted-planks', k(post, .96), ch=.012, bottom=True); s.lathe(x, h+.035, z, [(.09, 0), (0, .09)], 4, 'painted-planks', post, twist=PI/4, exact=True)
    s.box(x, -.02, z, .115, .28, .115, 'painted-planks', 0x35403E)
    for i, (a, w) in enumerate(arms):
        L = 1.1; y = h-.3-i*.26
        with s.at(x, y, z, a):
            pr = [(.03, -.09), (L-.14, -.09), (L, 0), (L-.14, .09), (.03, .09)]; t = .016
            for sd in (1, -1): q = [(u, v, sd*t) for u, v in pr]; s.face('painted-planks-x', q if sd > 0 else q[::-1], arm)
            for j in range(5): p, q = pr[j], pr[(j+1) % 5]; s.face('painted-planks-x', [(p[0], p[1], t), (p[0], p[1], -t), (q[0], q[1], -t), (q[0], q[1], t)], k(arm, .85))
            for sd in (1, -1):
                q = [(L-.17, -.09, sd*(t+.002)), (L-.14, -.09, sd*(t+.002)), (L, 0, sd*(t+.002)), (L-.14, .09, sd*(t+.002)), (L-.17, .09, sd*(t+.002))]; s.face('plain', q if sd > 0 else q[::-1], tip)
                if w: s.text(w, (L/2-.05, 0, sd*t), (sd, 0, 0), (0, 1, 0), .095, 'plain', 0x23272A, w=.74, off=.003)

def sheep_fold(s, warm=False):
    st = 0xB0A48C if warm else 0x9A968C; m = 'stone'; mo = .1 if warm else .3
    for i, (a, b) in enumerate((((-9, -8.5), (-9, -1.6)), ((-9, 1.6), (-9, 8.5)), ((-9, -8.5), (9, -8.5)), ((-9, 8.5), (9, 8.5)), ((9, -8.5), (9, 8.5)))):
        wallrun(s, a, b, ('fold', i), 1.0, .5, m, st, moss=mo)
    s.stand(-7.8, 5.5); trough(s, -7.8, 5.5, .6, .4, 1.7, 'granite', k(st, .9), key='fold')
    for i in range(3):
        x = -9.52-i*.12; s.stand(x, -4.6)
        with s.at(x, .06, -4.6, .12, roll=-.1): hurdle(s, 1.8, 1.0, 0x8A765A, i)
    s.base(); bargate(s, (-9, -1.6), (-9, 1.6), 0x8D7A5E, k(st, .9), key='fold')

def hurdle(s, L, h, col, key):
    """A cleft hurdle: two heads, its rails and a brace."""
    g = s.rng(('hurdle', key))
    for z in (-L/2+.03, L/2-.03): s.beam((0, 0, z), (0, h+.06, z), .045, .06, 'timber', k(col, g.uniform(.9, 1.05)))
    if s.q == 0: s.beam((0, .1, -L/2), (0, h, L/2), .02, .06, 'timber', col); s.beam((0, .25, -L/2), (0, .25, L/2), .02, .12, 'timber', col); s.beam((0, h*.85, -L/2), (0, h*.85, L/2), .02, .12, 'timber', col); return
    for i in range(6): y = .12+(h-.16)*i/5; s.beam((0, y, -L/2), (0, y+g.uniform(-.02, .02), L/2), .02, .06, 'timber', k(col, g.uniform(.8, 1.15)), key=i)
    s.beam((.015, .08, -L/2+.1), (.015, h, 0), .018, .05, 'timber', col); s.beam((.015, h, 0), (.015, .08, L/2-.1), .018, .05, 'timber', col); s.beam((.02, .02, 0), (.02, h, 0), .018, .05, 'timber', k(col, .9), up=(1, 0, 0))

def tree(s, x, z, h, r, leaf, key, near=False, fruit=None):
    """An orchard tree: a short leaning trunk forking into boughs, a round crown of leaf cards, its fruit in it."""
    g = s.rng(('tree', key)); a = g.uniform(0, 6); top = (x+.1*math.cos(a), h*.42, z+.1*math.sin(a)); cy = h-r*.78
    if s.q == 0: s.tube([(x, -.2, z), top], [.17, .11], 3, 'logs', BARK, caps=(False, False), exact=True)
    else:
        s.tube([(x, -.2, z), (x, .06, z), (x+.03*math.cos(a), .5, z+.03*math.sin(a)), top], [.2, .14, .115, .11], 6, 'logs', [k(BARK, .8), k(BARK, 1.0), k(BARK, 1.1), BARK], caps=(False, False), wob=.08, key=key)
        for i in range(3): b = a+i*2.09+g.uniform(-.3, .3); q = (top[0]+r*.55*math.cos(b), h*.42+r*g.uniform(.5, .8), top[2]+r*.55*math.sin(b)); s.tube([add(top, (0, -.06, 0)), q], [.075, .03], 3 if s.q == 1 else 4, 'logs', k(BARK, .95), caps=(False, False), exact=True)
    cr = s.crown(x, cy, z, r*.98, r*.84, key=key, col=leaf)
    low = [v for v in cr.twigs if v.c[1] < cy+r*.35 and length(sub(v.c, cr.c)) > r*.6]; g.shuffle(low)
    for v in low[:0 if s.q == 0 else (9 if near else 5)]:       # hanging from the outer twigs
        e = norm(sub(v.c, cr.c)); s.ball(*add(v.c, (e[0]*r*.13, -.04, e[2]*r*.13)), .062*g.uniform(.85, 1.15), k(fruit, g.uniform(.85, 1.1)), sub_=0)

def ladder(s, a, b, w=.44, col=0xB59A6C):
    z = (0, 0, w/2); n = 8
    for e in (-1, 1): s.beam(add(a, mul(z, e)), add(b, mul(z, e*.75)), .045, .055, 'sawn', col)
    for i in range(1, n+1 if s.q else 1): t = i/(n+.8); p = lerp(a, b, t); ww = 1-.25*t; s.tube([add(p, mul(z, -ww*1.02)), add(p, mul(z, ww*1.02))], .016, 5, 'sawn', k(col, .92))

def cartwheel(s, x, y, z, r, w, col, spokes=10):
    """A wooden wheel, axle along x: an iron tyre, felloes, spokes, a turned nave."""
    s.lathe(x-w/2, y, z, [(r*.86, 0), (r*.86, 0), (r, 0), (r, w), (r*.86, w), (r*.86, 0)], 16, 'sawn', col, axis=(1, 0, 0), cap=False)
    if s.q: s.lathe(x-w/2-.004, y, z, [(r, 0), (r+.014, 0), (r+.014, w+.008), (r, w+.008)], 16, 'iron', 0x4A4440, axis=(1, 0, 0), cap=False)
    s.lathe(x-w*.9, y, z, [(.03, 0), (r*.16, .02), (r*.2, w*.9), (r*.16, w*1.8-.02), (.03, w*1.8)], 10, 'sawn', k(col, .9), axis=(1, 0, 0))
    for i in range(spokes if s.q else 5): a = 2*PI*i/(spokes if s.q else 5); s.beam((x, y+r*.15*math.sin(a), z+r*.15*math.cos(a)), (x, y+r*.9*math.sin(a), z+r*.9*math.cos(a)), .028, .04, 'sawn', k(col, 1.05), up=(1, 0, 0))

def orchard(s, warm=False):
    T = [(-8.06, -6.32, 3.75, 1.6), (-3, -6.66, 3.7, 1.52), (2.52, -6.56, 4.1, 1.65), (7.75, -6.74, 4.0, 1.38), (-8.15, -.03, 3.8, 1.55), (-2.77, -.16, 3.65, 1.32), (2.57, .15, 3.85, 1.35), (7.43, .27, 3.9, 1.68), (-8.15, 6.62, 3.4, 1.52), (-2.65, 6.45, 3.4, 1.62), (2.29, 6.33, 3.75, 1.75), (7.87, 6.31, 3.6, 1.38)] if warm else \
        [(-8.14, -6.65, 3.85, 1.58), (-2.78, -6.73, 4.3, 1.66), (2.37, -6.58, 4.2, 1.55), (7.47, -6.71, 3.8, 1.42), (-8.23, -.2, 3.65, 1.5), (-2.92, -.28, 4.0, 1.42), (2.36, .11, 3.55, 1.32), (7.81, .23, 3.95, 1.68), (-7.82, 6.27, 4.05, 1.6), (-2.81, 6.6, 3.4, 1.38), (2.48, 6.54, 4.15, 1.52), (7.59, 6.21, 4.1, 1.55)]
    fr = 0xE09A2E if warm else 0xB83A2C; lf = 0x587E3C if warm else 0x6A8A44; g = s.rng('leaf')
    for i, (x, z, h, r) in enumerate(T):
        s.stand(x, z); tree(s, x, z, h, r, k(lf, g.uniform(.9, 1.1)), (warm, i), near=i % 4 == 0, fruit=fr)
        if i == 4: ladder(s, (x-1.9, 0, z), (x-.9, 2.95, z))
    for i, (x, z) in enumerate(((-10.2, 1.4), (-10.2, 2.5), (-9.3, 1.4), (-9.3, 2.5))): s.stand(x, z); crate(s, x, 0, z, .7, .36, .82, (.1, -.12, .06, -.04)[i], fill=fr, key=i, size=.095, col=0xB59A70)
    s.stand(-10, -3.2)
    with s.at(-10, 0, -3.2, .4):
        W = 0x8A7252
        if s.q == 0:
            s.box(0, .5, 0, 1.0, .26, 1.6, 'planks', W, bottom=True); s.box(0, .7, .1, .7, .2, .82, 'plain', k(fr, .85))
            for x in (-.59, .59): s.lathe(x-.03, .42, .1, [(.41, 0), (.41, .06)], 8, 'sawn', 0x7A6248, axis=(1, 0, 0), exact=True)
            for x in (-.4, .4): s.beam((x, .5, -.7), (x*.95, .24, -1.9), .05, .06, 'timber', W)
            return
        for i in range(5): s.box(-.4+i*.2, .5, 0, .19, .035, 1.6, 'planks', k(W, (1, .9, 1.06, .95, 1.02)[i]), bottom=True)
        for x in (-.49, .49): s.box(x, .5, 0, .03, .28, 1.6, 'planks', W, bottom=True, ch=.008); s.box(x*.8, .42, 0, .06, .08, 1.62, 'timber', k(W, .85), bottom=True)
        for z in (-.785, .785): s.box(0, .5, z, .96, .24, .03, 'planks', k(W, .94), bottom=True, ch=.008)
        for x in (-.59, .59): cartwheel(s, x, .42, .1, .41, .06, 0x7A6248)
        s.tube([(-.66, .42, .1), (.66, .42, .1)], .022, 6, 'iron', 0x4A4440)
        for x in (-.4, .4): s.beam((x, .5, -.7), (x*.95, .24, -1.9), .05, .06, 'timber', W, ch=.01)
        s.tube([(-.4, .26, -1.82), (.4, .26, -1.82)], .02, 6, 'timber', k(W, 1.1))
        crate(s, 0, .535, .1, .7, .36, .82, 0, fill=fr, key='cart', size=.095, col=0xB59A70)

def vine_hut(s):
    st = 0xC2B294; g = s.rng('hut')
    s.stand(1.5, -1.5)
    with s.at(1.5, -.3, -1.5):
        s.box(0, 0, 0, 3.0, 2.72, 3.6, 'rubble', st, skip=''); footing(s, 3.1, 3.7, .31, -1.2, 'rubble', k(st, .94), door=(.4, -1.79, .32, 1.1), vents=(('x', -.9), ('x', .9), ('z', 0), ('-z', 0)))
        if s.q:         # the back's little window, its shutter to
            s.box(1.49, 1.45, 0, .05, .62, .56, 'painted-planks', 0x5A7352, bottom=True, grain='y'); s.box(1.5, 2.07, 0, .1, .12, .84, 'timber', 0x6B5540, bottom=True); s.box(1.53, 1.38, 0, .16, .07, .8, 'granite', 0xCFC2A8, ch=.012, bottom=True); s.beam((1.525, 1.6, -.26), (1.525, 1.6, .2), .012, .04, 'iron', 0x33302E); s.beam((1.525, 1.92, -.26), (1.525, 1.92, .2), .012, .04, 'iron', 0x33302E)
        if s.q:         # quoins at its corners, and a plinth
            for x in (-1.5, 1.5):
                for z in (-1.8, 1.8):
                    for i in range(8): a = i % 2 == 0; s.box(x-math.copysign(.12 if a else .06, x), .3+i*.3, z-math.copysign(.06 if a else .12, z), .28 if a else .16, .285, .16 if a else .28, 'granite', k(0xD0C3A8, g.uniform(.9, 1.06)), ch=.012 if s.q == 2 else 0, key=i)
        roof(s, 2.7, 1.86, 1.12, 4.3, 'tiles', 0xB0664A, courses=6, wood=0x6B5540, rafters=8, gable=st, gablemat='rubble', gw=1.5, gz=1.8, key='hut')
        def door(z, w, h, y):
            for i in range(5): s.box(-1.475, y, z-w/2+w*(i+.5)/5, .06, h, w/5-.012, 'painted-planks', k(0x5A7352, (1, .92, 1.05, .96, 1.02)[i]), grain='y')
        door(.4, .9, 1.9, .3)
        for z in (-.11, .91): s.box(-1.5, .3, z, .1, 1.95, .13, 'granite', 0xCFC2A8, ch=.015)
        s.box(-1.5, 2.22, .4, .12, .2, 1.34, 'timber', 0x6B5540, ch=.015, bottom=True); s.box(-1.62, .2, .4, .34, .12, 1.0, 'granite', 0xC4B79C, ch=.02)
        if s.q:
            for y in (.65, 1.75): s.beam((-1.515, y, 0), (-1.515, y, .62), .012, .045, 'iron', 0x33302E)
            s.ring((-1.53, 1.2, .74), (1, 0, 0), .05, .009, 10, 4, 'iron', 0x33302E)
        s.box(-1.49, 1.42, -.9, .04, .6, .6, 'plain', 0x17212A)
        for z in (-1.23, -.57): s.box(-1.51, 1.38, z, .09, .68, .07, 'timber', 0x6B5540, bottom=True)
        s.box(-1.51, 2.02, -.9, .1, .12, .86, 'timber', 0x6B5540, bottom=True); s.box(-1.55, 1.34, -.9, .18, .06, .84, 'granite', 0xCFC2A8, ch=.012, bottom=True)
        if s.q:
            s.box(-1.52, 1.42, -.9, .035, .6, .035, 'timber', 0x6B5540); s.box(-1.52, 1.71, -.9, .035, .035, .6, 'timber', 0x6B5540)
            for z, a in ((-1.5, .3), (-.3, -.3)):
                with s.at(-1.54, 1.38, z, a*.4): 
                    for i in (-1, 0, 1): s.box(0, 0, i*.1, .03, .66, .095, 'painted-planks', k(0x5A7352, 1+.05*i), bottom=True, grain='y')
    for i in range(2): z = 1.5+i*.9; s.stand(-1.2, z); barrel(s, -1.2, z, .39, .95, i)
    P = [(-2.6, -3.4), (-1.75, -3.4), (-.9, -3.4), (-2.6, -4.4), (-1.75, -4.4)]
    for i, (x, z) in enumerate(P): s.stand(x, z); crate(s, x, 0, z, .62, .32, .8, (.1, -.12, .05, -.08, .12)[i], fill=0x55325F if i % 2 == 0 else 0x93A24A, key=('g', i), size=.1, kind='grape')
    for row in range(3):
        z = 3.4+row*1.6
        for i in range(4):
            x = -3.5+i*2.6; s.stand(x, z); s.post(x, z, 1.62, .075, 'timber', 0x7A6A54, lean=.03, ch=.01)
            if i < 3:
                s.stand(x+1.3, z)       # each vine on its own ground, halfway between its posts
                for u in (.8, 1.8):     # the stocks, gnarled, and the leaves they carry
                    if s.q == 0: s.tube([(x+u, -.1, z), (x+u, .72, z)], .045, 3, 'logs', 0x5A4A3A, caps=(False, False), exact=True)
                    else: s.tube([(x+u, -.1, z), (x+u+.03, .2, z+.03), (x+u-.04, .45, z-.02), (x+u+.05, .72, z+.02)], [.05, .04, .034, .03], 5, 'logs', 0x5A4A3A, wob=.15, key=(row, i, u), caps=(False, False))
                hedge(s, (x+.04, z), (x+2.56, z), .52, 1.58, .56, 0x5F7F36 if (row+i) % 2 else 0x6C8A3C, (row, i), fruit=0x4A2C55, nfruit=4)
    s.base()
    for row in range(3):
        for i in range(3):
            for y in (.75, 1.45) if s.q else (1.45,): s.tube([(-3.5+i*2.6, y, 3.4+row*1.6), (-.9+i*2.6, y, 3.4+row*1.6)], .006, 3, 'drape', 0x8E8F8E, caps=(False, False), exact=True)

def cypress(s, x, z, h, r, key, col=0x3F5C38):
    """A pencil cypress: tiers of upright leaf cards (trees_kit's) round a dark heart, a point at its top."""
    s.tube([(x, -.1, z), (x, .3, z)], .045, 6, 'logs', BARK, caps=(False, False)); g = s.rng(('cy', key)); o = Cards(s); foot = .1; lo, sun, dark = c(col), mix(k(col, 1.35), 0x8A9A50, .15), k(col, .5)
    def girth(t): t = max(0, min(1, t)); return 1.12*r*max(.06, min(1, .72+t*1.4)*(1-max(0, t-.2)/.8)**.75)
    s.lathe(x, foot, z, [(girth(t)*(.5 if s.q else .2), (h-foot)*t) for t in (.02, .3, .7)]+[(0, (h-foot)*.9)], (4, 5, 7)[s.q], 'foliage', k(col, .6), exact=True)
    def light(f): return lambda p: k(tk.mix(dark, lo, q*2) if (q := min(1, .6*min(1, math.hypot(p[0]-x, p[2]-z)/max(.08, girth((p[1]-foot)/(h-foot))))**1.5+.3*(p[1]/h))) < .5 else tk.mix(lo, sun, q*2-1), f)
    def out(p): return add(norm((p[0]-x, 0, p[2]-z)), (0, .4, 0))
    n, m = ((3, 3), (9, 5), (16, 8))[s.q]
    for i in range(n):
        t = (i+.45)/n; gi = max(girth(t), .07); hh = (h-foot)/n*(1.5 if s.q == 0 else 2.)
        for q in range(m):
            a = 2*PI*q/m+i*.63+g.uniform(-.15, .15); d = tk.flat(a); y = min(foot+(h-foot)*t+g.uniform(-.1, .1)*hh, h-hh*.45); f = g.uniform(.9, 1.12)
            tk.card(o, (x+d[0]*gi*(.5 if s.q else .1), y, z+d[2]*gi*(.5 if s.q else .1)), add(d, (0, .12, 0)), (0, 1, 0), gi*(2.5 if s.q == 0 else 1.7 if s.q == 1 else 1.15), hh, tk.BUSH if (i+q) % 2 else tk.DENSE, light(f), lambda p: 0., out, g, .05 if s.q else 0)
    for q in range(2): tk.card(o, (x, h-.24, z), tk.flat(.4+q*1.571), (0, 1, 0), r*.7, .5, tk.NEEDLES, light(1.05), lambda p: 0., out, g)

def shrine(s):
    st = 0xCFC5B2; W = 0xEDE7DA
    s.box(0, -.2, 0, .82, .32, .82, 'granite', k(st, .92), ch=.02); s.box(0, .12, 0, .7, .92, .7, 'stone', st, ch=.012); s.box(0, 1.03, 0, .8, .08, .8, 'granite', st, ch=.02, bottom=True)
    # The niche: jambs, back and an arched head, so the lamp stands in a hollow.
    for z in (-1, 1): s.box(.02, 1.11, z*.255, .62, .8, .14, 'render', W)
    s.box(.24, 1.11, 0, .18, .8, .38, 'render', k(W, .9)); s.quad('plain', (.145, 1.13, .186), (.145, 1.72, .186), (.145, 1.72, -.186), (.145, 1.13, -.186), 0x36557F)
    s.box(-.06, 1.11, 0, .4, .03, .38, 'granite', st); n = 8 if s.q else 4
    A = [(-.29, 1.66+.17*math.sin(PI*i/n), .186*math.cos(PI*i/n)) for i in range(n+1)]
    s.face('render', [(-.29, 1.91, .186), *A, (-.29, 1.91, -.186)][:n//2+2]+[(-.29, 1.91, 0)], W); s.face('render', [(-.29, 1.91, 0)]+A[n//2:]+[(-.29, 1.91, -.186)], W)
    for i in range(n): a, b = A[i], A[i+1]; s.face('render', [a, (.15, a[1], a[2]), (.15, b[1], b[2]), b][::-1], k(W, .8))
    roof(s, 1.9, .47, .4, .98, 'tiles', 0xB0664A, courses=3, th=.02, wood=0xCFC5B2, gable=W, gablemat='render', gw=.33, gz=.325, key='shrine')
    if s.q: s.beam((0, 2.3, 0), (0, 2.52, 0), .025, .025, 'iron', IRON); s.beam((0, 2.44, -.06), (0, 2.44, .06), .025, .025, 'iron', IRON)
    s.lathe(-.355, 1.11, 0, [(.04, 0), (.044, .02), (.04, .15)], 8, 'plain', 0x9A3328, cap=False) ; s.lathe(-.355, 1.25, 0, [(.03, 0), (.034, .03), (.016, .075), (0, .12)], 8, 'glow-1.5', 0xFFC870)
    if s.q:     # a little statue behind the light
        s.lathe(.05, 1.14, 0, [(.075, 0), (.07, .04), (.055, .16), (.062, .24), (.03, .29), (.034, .33), (.03, .37), (0, .395)], 9, 'plain', 0xD9D4C6)
        with s.at(-.42, 0, 0):
            for i, z in enumerate((-.28, .28)):
                s.lathe(-.08, 0, z, [(.075, 0), (.1, .17), (.108, .17), (.108, .195), (.085, .195), (.082, .17)], 10, 'terracotta', 0xB06A48); s.disc((-.08, .172, z), (0, 1, 0), .085, 8, 0x3A2E24, mat='plain')
                for j in range(7): a = j*.9; s.flower(-.08+.05*math.cos(a), z+.05*math.sin(a), .3+.05*(j % 3), (0xB8323A, 0xD86A8A)[i] if j % 2 else 0xEDE8E0, key=(i, j), size=.042, y=.0)
            for j in range(9): s.flower(.0-.02*(j % 2)-.06, -.16+j*.04, .2+.04*(j % 3), (0xD8B03A, 0xEDE8E0, 0xB8323A)[j % 3], key=j, size=.036)
    else:
        for i, cc in enumerate((0xB8323A, 0xD8B03A, 0xEDE8E0, 0xC0607A)): s.box(-.5, 0, -.3+i*.2, .15, .24, .15, 'plain', 0x567A3A, top=cc)
    for z in (-.95, .95): s.stand(.25, z); cypress(s, .25, z, 2.5, .3, z)

def shrine_alpine(s):
    W = 0x6E5540
    s.box(0, -.2, 0, .5, .34, .5, 'rustic', 0x97928A, ch=.03, jit=.015, key='foot') if s.q else None
    s.post(0, 0, 2.62, .15, 'timber', W, bury=.2, ch=.018); s.beam((-.005, 1.82, -.5), (-.005, 1.82, .5), .13, .12, 'timber', k(W, 1.05), ch=.015)
    if s.q:
        for z in (-.46, .46): s.box(-.04, 1.77, z, .05, .1, .02, 'timber', k(W, .8), bottom=True)
        for z in (-1, 1): s.beam((0, 1.45, z*.05), (0, 1.76, z*.34), .07, .07, 'timber', W, ch=.01)
        for z in (-.045, .045): s.lathe(-.075, 1.815, z, [(.013, 0), (.01, .012)], 6, 'iron', IRON, axis=(-1, 0, 0))
    with s.at(0, 0, 0, PI/2): roof(s, 2.42, .72, .42, .66, 'shingles', 0x6A5C50, courses=4, th=.018, wood=W, rafters=2, key='cross')
    s.beam((0, 2.5, -.34), (0, 2.5, .34), .07, .08, 'timber', k(W, .95))
    for z in (-.3, 0, .3)[::1]: s.box(-.29, -.1, z, .3, .3, .28, 'timber', k(W, .9), grain='z') if s.q == 0 else None
    if s.q:
        for x in (-.43, -.15): s.box(x, -.1, 0, .025, .32, .9, 'planks', k(W, 1.05), ch=.006)
        for z in (-.44, .44): s.box(-.29, -.1, z, .28, .32, .025, 'planks', k(W, .98), ch=.006)
        s.quad('plain', (-.42, .19, -.43), (-.42, .19, .43), (-.16, .19, .43), (-.16, .19, -.43), 0x3A2E24)
        g = s.rng('gera')
        for i in range(26): s.flower(g.uniform(-.4, -.18), g.uniform(-.4, .4), g.uniform(.12, .22), k(0xB8322E, g.uniform(.85, 1.15)) if i % 5 else 0xE8DCD4, key=i, y=.19, size=.05, stem=0x4E7038)
        for i in range(22): a = g.uniform(0, 6.3); s.leaf((g.uniform(-.42, -.16), .2, g.uniform(-.42, .42)), (math.cos(a), .5, math.sin(a)), .13, .04, 0x4E7038)
    else: s.box(-.29, .2, 0, .28, .16, .84, 'plain', 0x8A3A2C)

def trough_gate(s, warm=False):
    st = 0xB0A48C if warm else 0x9A968C; mo = .1 if warm else .3
    wallrun(s, (0, -3.5), (0, -1.6), 'tg1', 1.0, .5, 'stone', st, moss=mo); wallrun(s, (0, 1.6), (0, 3.5), 'tg2', 1.0, .5, 'stone', st, moss=mo)
    s.stand(-1.1, 2.6); trough(s, -1.1, 2.6, .65, .45, 1.6, 'granite', k(st, .88), key='tg')
    s.tube([(-.2, .9, 2.6), (-.55, .92, 2.6), (-.78, .88, 2.6), (-.83, .78, 2.6)], .022, 7, 'steel', 0x7E7A70)
    if s.q:
        s.tube([(-.835, .77, 2.6), (-.86, .55, 2.6), (-.87, .38, 2.6)], [.012, .009, .012], 5, 'glass', 0xA9C0C6, caps=(False, False)); s.ring((-.87, .387, 2.6), (0, 1, 0), .06, .006, 10, 3, 'plain', 0xB9CBD0)
        s.grass(-1.45+.1, 1.75, .12, 14, .26); s.grass(-.6, 3.42, .14, 16, .3); s.grass(-.78, 1.8, .1, 10, .22)
    s.base(); bargate(s, (0, -1.6), (0, 1.6), 0x8D7A5E, k(st, .9), open_=-.9*-1 if warm else 0, key='tg')

def churn(s, x, y, z, r=.19, h=.5, col=0xA7ADB0, key=''):
    """A ten-gallon churn: a rolled foot, sloping shoulders, its mushroom lid and two handles."""
    pr = [(r*.98, 0), (r*1.03, .015), (r*1.03, .035), (r*.97, .045), (r*.97, h*.3), (r*1.01, h*.32), (r*.97, h*.34), (r*.97, h*.72), (r*1.01, h*.74), (r*.95, h*.77), (r*.62, h*1.0), (r*.6, h*1.12)] if s.q else [(r, 0), (r, h*.76), (r*.62, h), (r*.6, h*1.12)]
    s.lathe(x, y, z, pr, 14, 'worn', col, cap=False); s.lathe(x, y+h*1.12, z, [(r*.78, 0), (r*.82, .02), (r*.74, .045), (r*.3, .06), (r*.26, .085), (0, .09)] if s.q else [(r*.8, 0), (r*.7, .06), (0, .09)], 14, 'worn', k(col, .92))
    if s.q:
        for e in (-1, 1): s.tube([(x, y+h*.86, z+e*r*.82), (x, y+h*.97, z+e*r*1.12), (x, y+h*1.08, z+e*r*.95), (x, y+h*1.07, z+e*r*.6)], .012, 5, 'worn', k(col, .85))

def milk_stand(s):
    W = 0x857866
    for x in (-.4, .4):
        for z in (-.7, .7): s.post(x, z, .72, .1, 'timber', k(W, .92), bury=.1, ch=.012)
        s.beam((x, .74, -.82), (x, .74, .82), .07, .09, 'timber', k(W, .95), ch=.01)
    for z in (-.7, .7): s.beam((-.4, .3, z), (.4, .3, z), .05, .08, 'timber', W, ch=.008)
    if s.q: s.beam((-.46, .12, -.7), (-.46, .7, .1), .03, .07, 'timber', k(W, .9)); s.beam((.46, .12, .7), (.46, .7, -.1), .03, .07, 'timber', k(W, .9))
    g = s.rng('ms')
    for i in range(9): s.box(0, .785, -.85+(i+.5)*1.7/9, 1.0+g.uniform(-.02, 0), .045, 1.7/9-.012, 'timber', k(W, g.uniform(.95, 1.2)), ch=.007, bottom=True, jit=.003, key=i, grain='x')
    for i, (x, z) in enumerate(((.08, -.5), (-.12, 0), (.1, .48))): churn(s, x, .83, z, key=i, col=k(0xA7ADB0, (1, .93, 1.04)[i]))
    s.stand(-.2, 1.5); s.post(-.2, 1.5, 1.05, .085, 'timber', W, bury=.1, ch=.012)
    with s.at(-.2, 1.05, 1.5):       # the letter box: a tin barrel roof, its door to the road, its flag up
        n = 8 if s.q else 4; R = .12; P = [(-R, 0), *[(-R*math.cos(PI*i/n), .14+R*math.sin(PI*i/n)) for i in range(n+1)], (R, 0)]; RED = 0xA8322A
        for i in range(len(P)): a, b = P[i], P[(i+1) % len(P)]; s.face('painted-metal', [(-.21, a[1], a[0]), (-.21, b[1], b[0]), (.21, b[1], b[0]), (.21, a[1], a[0])][::-1], k(RED, 1 if 0 < i < len(P)-1 else .8))
        s.face('painted-metal', [(-.21, p[1], p[0]) for p in P], k(RED, .9)); s.face('painted-metal', [(.21, p[1], p[0]) for p in P][::-1], k(RED, .85))
        if s.q:
            s.box(-.217, .06, 0, .012, .1, .16, 'painted-metal', k(RED, 1.15), bottom=True); s.box(-.228, .125, 0, .02, .014, .05, 'steel', GALV); s.beam((-.05, .12, .128), (-.05, .34, .128), .012, .02, 'painted-metal', 0xD8C23A); s.box(-.02, .28, .128, .08, .06, .01, 'painted-metal', 0xD8C23A, bottom=True)
            s.text('4', (0, .1, .121), (1, 0, 0), (0, 1, 0), .09, 'plain', 0xEDE8DC)

def cabbage(s, x, z, r, col, key):
    g = s.rng(('cab', key))
    if s.q == 0: s.cone(x, -.02, z, r, r*1.5, 5, 'plain', col); return
    s.ball(x, r*.55, z, r*.55, k(col, 1.2), sub_=0 if s.q == 1 else 1)
    for ring, (n, el, L) in enumerate(((6, .35, 1.25), (5, 1.0, .95))):
        for i in range(n): a = 2*PI*i/n+ring*.5+g.uniform(-.2, .2); s.leaf((x+.03*math.cos(a), .02+ring*.04, z+.03*math.sin(a)), (math.cos(a), el, math.sin(a)), r*L, r*.48, k(col, g.uniform(.8, 1.1)), droop=.12)

def crow(s, x, y, z, yaw):
    """A crow, hunched, its bill down the way it faces (+x at yaw 0)."""
    with s.at(x, y, z, yaw):
        B = 0x1C1D22; s.lathe(-.13, .05, 0, [(0, 0), (.03, .05), (.055, .11), (.05, .17), (.028, .215), (0, .225)], 8, 'plain', B, axis=(.86, .5, 0)); s.ball(.075, .175, 0, .036, k(B, 1.1), sub_=1 if s.q else 0)
        s.lathe(.1, .175, 0, [(.014, 0), (.011, .03), (0, .065)], 5, 'plain', 0x2C2A2A, axis=(1, -.2, 0)); s.face('plain', [(-.12, .08, -.03), (-.12, .08, .03), (-.23, .02, .025), (-.23, .02, -.025)], k(B, .9))
        for e in (-1, 1):
            q = [(.05, .14, e*.045), (-.02, .165, e*.052), (-.16, .06, e*.03), (-.04, .07, e*.062)]; s.face('plain', q if e > 0 else q[::-1], k(B, 1.35)); s.tube([(-.01, .06, e*.02), (.0, .0, e*.022)], .005, 3, 'plain', 0x2A2826, caps=(False, False), exact=True)

def scarecrow(s):
    W = 0x7A6A54; SH = 0x6E7F42
    s.post(0, 0, 2.1, .08, 'timber', W, lean=.02)
    with s.at(0, 0, 0, PI/2+.12):
        s.tube([(-.98, 1.56, 0), (0, 1.58, 0), (.98, 1.6, 0)], .03, 6, 'timber', W, wob=.1)
        def ring(y, a, b, n, z0=0, w=0, ph=0): return [(a*math.cos(2*PI*i/n), y+w*math.sin(i*2.6+ph), z0+b*math.sin(2*PI*i/n)) for i in range(n)]
        n = (6, 12, 18)[s.q]; L = [(.8, .235, .15), (.92, .25, .165), (1.12, .215, .15), (1.35, .25, .15), (1.52, .27, .13), (1.63, .16, .1)] if s.q else [(.85, .25, .15), (1.55, .26, .13), (1.63, .16, .1)]
        fold = [(1.07, .95)[j % 2]+.03*math.sin(j*2.3) for j in range(n)]; R = [[(v[0]*f, v[1], v[2]*f) for v, f in zip(ring(y, a, b, n, w=.03 if i == 0 else 0), fold)] for i, (y, a, b) in enumerate(L)]
        for i in range(len(R)-1):
            for j in range(n): s.face('cloth', [R[i][(j+1) % n], R[i][j], R[i+1][j], R[i+1][(j+1) % n]], [k(SH, (.8+.06*q)*(1.12, .84)[r % 2]) for q, r in ((i, j+1), (i, j), (i+1, j), (i+1, j+1))])
        s.face('cloth', R[-1][::-1], SH)
        for e in (-1, 1):       # sleeves over the arms, straw at the cuffs
            s.tube([(e*.2, 1.52, 0), (e*.42, 1.53, .01), (e*.62, 1.5, 0), (e*.82, 1.55, 0)], [.115, .1, .095, .105], 8, 'cloth', [SH, k(SH, .92), k(SH, 1.05), k(SH, .9)], wob=.1, key=e)
            g = s.rng(('st', e))
            for i in range(14 if s.q else 0):
                a = g.uniform(0, 6.3); p = (e*.8, 1.55, 0); q = (e*g.uniform(.96, 1.06), 1.53+.13*math.sin(a)-.03, .12*math.cos(a)); u = (0, .012, .012); s.face('straw-x', [sub(p, u), add(p, u), q], k(0xC9AE6A, g.uniform(.75, 1.15)))
            if s.q == 0: s.box(e*.96, 1.46, 0, .14, .16, .1, 'straw', 0xB89E60, bottom=True)
        g = s.rng('hem')
        for i in range(26 if s.q else 0): a = 2*PI*i/26; p = (.21*math.cos(a), .86, .13*math.sin(a)); u = (.012*math.sin(a), 0, -.012*math.cos(a)); q = (.27*math.cos(a), g.uniform(.6, .72), .19*math.sin(a)); s.face('straw', [sub(p, u), add(p, u), q], k(0xC9AE6A, g.uniform(.7, 1.1)))
        s.lathe(0, 1.6, .0, [(.05, 0), (.075, .05), (.135, .13), (.15, .22), (.13, .33), (.08, .4)], 12, 'canvas', 0xC2A878); s.lathe(0, 1.63, 0, [(.085, 0), (.085, .03)], 10, 'plain', 0x8A5A34, cap=False)
        if s.q:
            for e in (-1, 1): s.lathe(e*.055, 1.86, -.135, [(.02, 0), (.018, .014)], 8, 'plain', 0x1E1C1A, axis=(0, 0, -1))
            s.face('plain', [(-.016, 1.79, -.15), (0, 1.83, -.155), (.016, 1.79, -.15)], 0xA85A3A)
            for i in range(5): u = -.05+i*.025; s.beam((u, 1.735+abs(u)*.35-.012, -.137), (u, 1.735+abs(u)*.35+.016, -.139), .006, .006, 'plain', 0x2E2620)
            s.box(.0, 1.12, -.163, .1, .11, .012, 'cloth', 0x9A4A38, bottom=True); s.box(-.11, .98, -.158, .09, .09, .012, 'cloth', 0x4A5F7E, bottom=True)
        s.lathe(0, 1.97, 0, [(.32, -.02), (.34, 0), (.18, .015), (.155, .06), (.145, .2), (.12, .235), (0, .24)], 14, 'canvas', 0x54463A); s.lathe(0, 1.985, 0, [(.168, 0), (.158, .05)], 14, 'plain', 0x8A3A2C, cap=False) if s.q else None
        crow(s, -.62, 1.6, 0, .6); crow(s, .74, 1.62, 0, 2.2)
    for r in range(4):
        x = -1.4+r*.9; s.stand(x, .2); g = s.rng(('row', r)); n = (3, 9, 18)[s.q]
        for i in range(n):          # the ridge the row stands on
            z0, z1 = -1.9+4.2*i/n, -1.9+4.2*(i+1)/n; h0, h1 = [.075+.02*math.sin(j*2.1+r) if 0 < j < n else .0 for j in (i, i+1)]
            for e in (-1, 1): q = [(x+e*.2, -.05, z0), (x+e*.2, -.05, z1), (x+e*.05, h1, z1), (x+e*.05, h0, z0)]; s.face('soil', q[::-1] if e > 0 else q, 0x6A5440)
            s.face('soil', [(x-.05, h0, z0), (x-.05, h1, z1), (x+.05, h1, z1), (x+.05, h0, z0)], 0x745C46)
        kind = r % 2
        for i in range(8 if kind == 0 else 11):
            z = -1.7+i*(3.8/(7 if kind == 0 else 10))
            if kind == 0:
                with s.at(0, .07, 0): cabbage(s, x+g.uniform(-.02, .02), z, .15, 0x7D9A62 if r else 0x7F9686, (r, i))
            elif s.q == 0:
                if i % 2 == 0: s.cone(x, 0, z, .12, .22, 4, 'plain', 0x668A3E)
            else:
                for j in range(7): a = j*.9+i; s.leaf((x, .05, z), (math.cos(a), 1.3, math.sin(a)), g.uniform(.16, .24), .035, k(0x668A3E, g.uniform(.8, 1.15)))
        s.lay()

def well(s, kind='plain'):
    st, m, rf, rc = {'plain': (0xA29A8A, 'rubble', 'slate', 0x667078), 'warm': (0xB6A98F, 'rubble', 'tiles', 0xB0664A), 'alpine': (0x9A9690, 'mossy', 'shingles', 0x6E5F52)}[kind]; W = 0x7A6A54; g = s.rng('well')
    n = (9, 18, 32)[s.q]
    s.lathe(0, -.2, 0, [(.87, 0), (.85, .2), (.82, 1.0)], n, m, st, exact=True, cap=False); s.lathe(0, .3, 0, [(.6, .5), (.6, .15)], n, m, k(st, .5), exact=True, cap=False) if s.q else None
    s.disc((0, .45 if s.q else .8, 0), (0, 1, 0), .62 if s.q else .8, n if s.q else 9, 0x16242A, mat='plain') if s.q else s.lathe(0, .8, 0, [(.8, 0)], n, 'plain', 0x1E2E36, exact=True)
    K = 11 if s.q == 1 else 14
    for i in range(K if s.q else 0):            # the rim, in worn stones
        a0, a1 = 2*PI*(i+.02)/K, 2*PI*(i+.98)/K; h = .115+g.uniform(-.01, .012); cc = k(st, g.uniform(.95, 1.2)); r0, r1 = .58, .93+g.uniform(-.012, .012); am = (a0+a1)/2
        def P(r, a, y): return (r*math.cos(a), y, r*math.sin(a))
        T = [P(r0+.02, a0, .8+h), P(r0+.02, am, .8+h), P(r0+.02, a1, .8+h), P(r1-.03, a1, .8+h), P(r1-.03, am, .8+h), P(r1-.03, a0, .8+h)]; s.face('granite', T, cc)
        for b, e in ((a0, am), (am, a1)):
            s.face('granite', [P(r1, e, .78), P(r1, b, .78), P(r1, b, .77+h), P(r1, e, .77+h)], k(cc, .92)); s.face('granite', [P(r1, e, .77+h), P(r1, b, .77+h), P(r1-.03, b, .8+h), P(r1-.03, e, .8+h)], k(cc, 1.06)); s.face('granite', [P(r0, b, .7), P(r0, e, .7), P(r0+.02, e, .8+h), P(r0+.02, b, .8+h)], k(cc, .75))
        for a, f in ((a0, 1), (a1, 0)): q = [P(r0, a, .78), P(r1, a, .78), P(r1-.02, a, .8+h), P(r0+.02, a, .8+h)]; s.face('granite', q if f else q[::-1], k(cc, .6))
    if s.q == 0: s.lathe(0, .8, 0, [(.93, 0), (.93, .1), (.6, .1)], n, 'granite', st, exact=True, cap=False)
    for z in (-1, 1):
        s.beam((0, -.1, z*.98), (0, 2.2, z*.98), .12, .12, 'timber', W, up=(0, 0, 1), ch=.014)
        if s.q: s.beam((0, 1.86, z*.96), (.0, 2.16, z*.66), .07, .07, 'timber', W, ch=.008); s.beam((-.42, 2.2, z*.98), (.42, 2.2, z*.98), .09, .1, 'timber', W, ch=.01)
    s.tube([(0, 1.72, -1.02), (0, 1.72, 1.02)], .075, 10, 'timber', k(W, 1.05)); 
    if s.q:
        for i in range(7): s.ring((0, 1.72, -.18+i*.045), (0, 0, 1), .085, .017, 10, 4, 'canvas', k(0xB59A6C, (1, .9)[i % 2]))
        s.tube([(0, 1.72, 1.0), (0, 1.72, 1.14), (.0, 1.5, 1.17), (.0, 1.5, 1.34)], .016, 6, 'iron', IRON); s.tube([(0, 1.5, 1.22), (0, 1.5, 1.36)], .024, 7, 'sawn', 0x9A7A50)
    s.tube([(.08, 1.7, .05), (.3, 1.4, .2), (.52, 1.21, .34)], .013, 5, 'canvas', 0xB59A6C, caps=(False, False))
    with s.at(.68, .9 if s.q == 0 else .915, .44):         # the bucket on the rim, wooden, hooped
        s.lathe(0, 0, 0, [(.11, 0), (.14, .24), (.128, .24), (.11, .1)], 12, 'sawn', 0x9A7C56, cap=False)
        if s.q: s.disc((0, .1, 0), (0, 1, 0), .112, 10, 0x22343C, mat='plain'); [s.lathe(0, y, 0, [(r, 0), (r+.004, .025)], 12, 'iron', IRON, cap=False) for y, r in ((.04, .118), (.17, .134))]; s.tube([(0, .22, -.14), (-.03, .32, -.1), (-.05, .355, 0), (-.03, .32, .1), (0, .22, .14)], .006, 4, 'iron', IRON)
    roof(s, 2.12, .84, .56, 2.62, rf, rc, courses=5, th=.022, wood=W, rafters=6, gable=k(W, 1.0), gablemat='planks', gw=.6, gz=1.02, key=kind)
    s.stand(-1.2, 1.1); trough(s, -1.2, 1.1, .5, .35, 1.2, 'granite', k(st, .9), key='well', wall=.07)

def produce_stall(s):
    W = 0x957C5A; g = s.rng('stall')
    for x in (-.4, .4):
        for z in (-.92, .92): s.post(x, z, .7, .075, 'timber', k(W, .9), bury=.1)
        s.beam((x, .68, -1.03), (x, .68, 1.03), .05, .07, 'timber', k(W, .92))
    if s.q: s.beam((-.4, .15, -.92), (-.4, .62, -.35), .03, .05, 'timber', W); s.beam((-.4, .15, .92), (-.4, .62, .35), .03, .05, 'timber', W)
    for i in range(5): s.box(-.4+i*.2, .72, 0, .19, .035, 2.12, 'planks', k(W, g.uniform(.92, 1.18)), ch=.006, bottom=True)
    for i, (z, cc) in enumerate(((-.68, 0xB8402E), (0, 0x7E9A46), (.62, 0x6E3E78))):
        with s.at(.02, .757, z, roll=.0): crate(s, 0, 0, 0, .56, .2, .6, 0, fill=cc, key=i, size=(.07, .085, .06)[i], slats=2, col=0xB59A70)
    for i, (z, cc, a) in enumerate(((-.5, 0xCC7A34, .2), (.5, 0xD4B040, -.12))): s.stand(-.9, z); crate(s, -.9, 0, z, .55, .27, .68, a, fill=cc, key=('f', i), size=.085, slats=2, col=0xB59A70)
    s.base()
    s.lathe(-.38, .757, .98, [(.05, 0), (.05, .12), (.056, .12), (.056, .14), (0, .145)], 10, 'steel', 0x476A84)
    P = (.75, 0, 0); s.tube([(.75, -.1, 0), (.75, 2.36, 0)], .024, 8, 'sawn', 0xD8CDB8); s.lathe(.75, 0, 0, [(.2, 0), (.2, .07), (.05, .1), (.05, .22)], 10, 'concrete', 0x9A9890)
    GR, WH = 0x3F7A58, 0xE6E1D4; n = 8; pr = [(1.33, 1.92), (.9, 2.12), (.45, 2.27), (.04, 2.34)]          # the parasol: panels sagging between its ribs, a valance
    def Q(i, r, y): a = 2*PI*i/n+PI/8; return (.75+r*math.cos(a), y, r*math.sin(a))
    for i in range(n):
        cc = GR if i % 2 else WH
        for (r0, y0), (r1, y1) in zip(pr, pr[1:]):
            m0, m1 = [lerp(Q(i, r, y), Q(i+1, r, y), .5) for r, y in ((r0, y0-.03*r0), (r1, y1-.03*r1))]
            for a, b, d, e in ((Q(i, r0, y0), m0, m1, Q(i, r1, y1)), (m0, Q(i+1, r0, y0), Q(i+1, r1, y1), m1)): s.face('canvas', [a, e, d, b], cc); s.face('canvas', [add(v, (0, -.008, 0)) for v in (a, b, d, e)], k(cc, .72)) if s.q else None
        a, b = Q(i, 1.33, 1.92), Q(i+1, 1.33, 1.92); h = .14; m = 3 if s.q else 1
        for j in range(m): p, q = lerp(a, b, j/m), lerp(a, b, (j+1)/m); e = lerp(p, q, .5); s.face('canvas', [p, q, add(q, (0, -h*.7, 0)), add(e, (0, -h, 0)), add(p, (0, -h*.7, 0))], k(cc, .93))
        if s.q: s.beam((.75, 2.02, 0), add(lerp(Q(i, 1.33, 1.92), (.75, 1.92, 0), .4), (0, .1, 0)), .014, .014, 'sawn', 0xC8B898); s.beam(Q(i, 1.31, 1.905), Q(i, .05, 2.315), .014, .014, 'sawn', 0xC8B898)
    s.ball(.75, 2.36, 0, .03, 0xB89A60) if s.q else None
    s.stand(-1.1, 1.7)
    with s.at(-1.1, 0, 1.7):         # the A-board
        for sd in (-1, 1):
            with s.at(sd*.15, 0, 0, roll=sd*.15):
                for z in (-.29, .29): s.beam((0, -.01, z), (0, .97, z), .03, .045, 'timber', W, up=(1, 0, 0))
                for y in (.24, .9): s.beam((0, y, -.29), (0, y, .29), .03, .05, 'timber', W, up=(1, 0, 0))
                s.box(0, .26, 0, .016, .62, .55, 'plain', 0x27332E, bottom=True)
                if sd < 0:
                    for i, (w, h) in enumerate((('FRESH', .12), ('PLUMS', .085), ('BEANS', .085), ('EGGS', .085))): s.text(w, (-.009, .76-i*.135, 0), (0, 0, 1), (0, 1, 0), h, 'plain', (0xE8E4D4, 0xD8C46A, 0xD8D4C4, 0xD8D4C4)[i], w=.46, off=.003)

SCENES = {'lobster-pots': (lobster_pots, {}), 'net-rack': (net_rack, {}), 'promenade': (promenade, {}), 'sheep-fold': (sheep_fold, {}), 'sheep-fold-warm': (sheep_fold, {'warm': True}), 'orchard': (orchard, {}), 'orchard-warm': (orchard, {'warm': True}),
    'vine-hut': (vine_hut, {}), 'shrine': (shrine, {}), 'shrine-alpine': (shrine_alpine, {}), 'trough-gate': (trough_gate, {}), 'trough-gate-warm': (trough_gate, {'warm': True}), 'milk-stand': (milk_stand, {}), 'scarecrow': (scarecrow, {}),
    'well': (well, {}), 'well-warm': (well, {'kind': 'warm'}), 'well-alpine': (well, {'kind': 'alpine'}), 'produce-stall': (produce_stall, {})}
