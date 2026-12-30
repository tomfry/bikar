"""The roadside's buildings: the forester's cabin, the watchtower, the harbour's light and crane, the roadhouse, Mars's
habitat and dish, a picnic spot and a viewpoint."""
from landmarks_velora_kit import *
IRON = 0x2a2a2e

def log(m, a, b, r, col, end=0xb08a5c, n=None, mat='logs'):
    """A barked or peeled log, its sawn ends paler, with their rings."""
    k = n or m.n(5, 8, 14); r0, r1 = r*m.r.uniform(.94, 1.04), r*m.r.uniform(.94, 1.04); c = C(col, m.r.uniform(.86, 1.12)); a, b = V(*a), V(*b)
    if m.q == 2:
        d = unit(b-a); L = np.linalg.norm(b-a); x = unit(np.cross(d, (0, 1, .1))); mid = [a+(b-a)*t+x*m.r.uniform(-.008, .008)+V(0, m.r.uniform(-.006, .006), 0) for t in (.33, .66)]
        for p, q in zip([a, *mid], [*mid, b]): m.rod(mat, p, q, r0, r0 if q is not b else r1, k, c, caps=(0, 0))
    else: m.rod(mat, a, b, r0, r1, k, c, caps=(0, 0))
    if m.q:
        d = unit(b-a); e = C(end, m.r.uniform(.85, 1.08))
        for p, s_, rr in ((a, -1, r0), (b, 1, r1)): m.rod(mat, p, p+d*s_*.004, rr, rr*.92, k, e, caps=(0, 1) if s_ > 0 else (0, 1))
    else:
        d = unit(b-a); m.rod(mat, a-d*.001, a, r0, r0, k, end, caps=(1, 0)); m.rod(mat, b, b+d*.001, r1, r1, k, end, caps=(0, 1))

def cabin(m, right=False):
    L, E, B = 0x74502f, 0xb9925f, 0x7c5f40; moss = 0x55613c; SH = 0x5d5245
    with m.at(mirror=right):
        # Walls of round logs, notched over each other at the corners; the front's cut for its door and window.
        gaps = [(.68, 1.72, -1, 2.08), (-1.72, -.68, .84, 1.78)]
        for i in range(m.n(7, 7, 7)):
            y = -.1+.4*i; o = lambda: m.r.uniform(.0, .12)
            log(m, (-3.25, y, -3.0-o()), (-3.25, y, 3.0+o()), .205, L); segs = [(-3.0-o(), 3.0+o())]
            for g0, g1, h0, h1 in gaps:
                if h0 < y+.06 and y-.06 < h1: segs = [s_ for a, b in segs for s_ in ((a, min(b, g0)), (max(a, g1), b)) if s_[1]-s_[0] > .05]
            for a, b in segs: log(m, (3.25, y, a), (3.25, y, b), .205, L)
            for z in (-2.75, 2.75): log(m, (-3.5-o(), y+.2, z), (3.5+o(), y+.2, z), .205, L)
        m.box('logs', -3.17, 3.17, -.3, 2.75, -2.68, 2.68, 0x57462f, skip='y-y+')     # the moss and clay between them
        if m.q:
            for x in (-3.25, 3.25):
                for z in (-2.75, 2.75): m.rock('stone', (x, -.32, z), (.42, .3, .42), 1, 0x8a8078, seed=int(x*3+z), jit=.1)
        with m.at(): m.footing('stone', m.rect(-3.36, 3.36, -2.86, 2.86), 0x867e75, -.27, vents=[(2, -1.5), (2, 1.5), (0, 0), (1, 0)], proud=.12, top=False)
        m.footing('stone', m.rect(3.42, 5.24, -2.72, 2.72), 0x867e75, -.3, proud=.0, top=False, steps=[(3, 1.2, 1.2, 1, .06)])
        # The gables, boarded, and a shingled roof carried out over the porch.
        slope = 2.05/2.75; ye = 2.72
        for x, n_ in ((3.22, 0), (-3.22, 1)):
            nb = m.n(1, 14, 22); W = 5.6/nb
            for j in range(nb):
                a, b = -2.8+W*j, -2.8+W*(j+1); h = lambda z: ye+(2.8-abs(z))*slope; pts = [(a, 2.5), (b, 2.5), (b, h(b))]+([(0, h(0))] if a < 0 < b else [])+[(a, h(a))]; d = .02*(j % 2)*(m.q > 0)
                q = [(x+(d if not n_ else -d), v, u) for u, v in pts]; m.poly('boards', q if n_ else q[::-1], C(B, m.r.uniform(.8, 1.02)))
        fn = lambda p: C(mix(SH, moss, min(.8, max(.05, .3+.55*nz(p, 1.4)-(p[1]-3.4)*.15))), .95+.2*nz(p, .5, 1))
        m.gable(-3.25, 4.9, -2.75, 2.75, 2.62, 2.05, .7, .7, .1, 'shingles', SH, 'boards', 0x6a5238, tile=0, tr=.08, seg=m.n(1, 12, 20), rcol=0x54513c) if False else roof(m, -3.95, 5.5, 2.75, 2.62, 2.05, .72, fn, SH)
        if m.q:
            for x in (-3.9, 5.42):       # bargeboards
                for s_ in (-1, 1): m.beam('boards', (x, 2.62-.72*slope+.06, s_*3.47), (x, 4.74, 0), .05, .2, 0x5d4630)
            for z in (-2.75, 2.75, 0): log(m, (-4.0, 2.55 if z else 4.52, z), (5.45, 2.55 if z else 4.52, z), .12, 0x6c4c30, n=m.n(4, 7, 10))
            log(m, (5.12, 2.42, -2.85), (5.12, 2.42, 2.85), .12, 0x6c4c30, n=m.n(4, 7, 10)); log(m, (5.12, 2.5, 0), (5.12, 4.5, 0), .09, 0x6c4c30, n=m.n(4, 6, 10))
            for s_ in (-1, 1): log(m, (5.12, 2.5, s_*1.5), (5.12, 3.7, s_*.12), .075, 0x6c4c30, n=m.n(4, 6, 10)); log(m, (5.12, 1.85, s_*2.62), (5.12, 2.38, s_*2.05), .06, 0x6c4c30, n=m.n(4, 6, 10))
        for z in (-2.62, 2.62): log(m, (5.12, -.02, z), (5.12, 2.36, z), .1, 0x74502f, n=m.n(4, 8, 12))
        # The porch: boards on bearers, a step, a rail.
        nb = m.n(1, 10, 14)
        for i in range(nb): w = 2.0/nb; m.box('boards', 3.27+w*i+.006, 3.27+w*(i+1)-.006, -.06, 0, -2.75, 2.75, C(B, m.r.uniform(.85, 1.1)), skip='y-')
        m.box('boards', 3.3, 5.2, -.3, -.06, -2.68, 2.68, 0x4e3c2a, skip='y-y+')
        if m.q:
            m.box('boards', 5.24, 5.62, -.3, -.16, .6, 1.8, C(B, .92), bv=.012); 
            for z0, z1 in ((-2.6, .4), (2.0, 2.6)): 
                for y in (.45, .85): log(m, (5.12, y, z0), (5.12, y, z1), .045, 0x7a5636, n=m.n(4, 6, 10))
            m.box('boards', 3.5, 3.86, .4, .46, -.55, .45, B, bv=.01) if False else None
            for z in (-.42, .32): m.box('logs', 3.52, 3.82, 0, .4, z-.06, z+.06, 0x6c4c30)
            m.box('boards', 3.48, 3.86, .4, .455, -.6, .5, C(B, 1.05), bv=.012)
        # Door and window.
        P = flat(3.42, 0, 0, 90); d = Op(-1.65, -.75, 0, 2.0, 0, .1); w = Op(.75, 1.65, .9, 1.7, 0, .12)
        m.ubox('boards', P, -1.76, -.64, -.05, 2.12, .0, .24, 0x5e4630) if m.q == 0 else None
        for o in (d, w):
            m.ring('boards', P, o, -.1, 0, -.05, .2, 0x64492f) if m.q else None
        m.door(P, d, 'door', 0x55402c, leaves=1); m.window(P, w, 'boards', 0x64492f, 2, 2, lit=True, gl='glow-1.2', glass=0x9a6c34, sill='boards', scol=0x64492f)
        # A field-stone chimney.
        fs = lambda p, nn=None: C(0x8d857c, .85+.3*nz(p, .35))
        if m.q:
            m.quad('stone', *[(x, 3.2, z) for x, z in ((0, 0),)]*0 or [(1.62, 3.2, -1.7)]*4, 0) if 0 else None
            m.box('stone', 1.6, 2.3, 3.2, 4.85, -1.72, -1.03, 0x8d857c, bv=.05); m.box('stone', 1.53, 2.37, 4.72, 4.88, -1.79, -.96, 0x7e776e, bv=.04)
            m.rod('plain', (1.95, 4.88, -1.375), (1.95, 5.12, -1.375), .14, .13, m.n(5, 8, 14), 0x3a3634)
        else: m.box('stone', 1.6, 2.3, 3.2, 5.0, -1.72, -1.03, 0x8d857c)
        # The lantern, hung from the porch's tie beam.
        with m.at(5.1, 1.78, 2.35):
            m.lathe('glow-1.8', [(.065, .02), (.075, .3)], m.n(4, 6, 6), 0xffd49a)
            if m.q:
                m.lathe('plain', [(0, 0), (.1, 0), (.1, .025), (.06, .03)], 6, IRON); m.lathe('plain', [(.12, .3), (.05, .38), (.02, .4), (0, .4)], 6, IRON); m.rod('plain', (0, .4, 0), (0, .56, 0), .008, None, 4, IRON)
                for i in range(6): a = tau*i/6; m.beam('plain', (.085*math.cos(a), .02, .085*math.sin(a)), (.095*math.cos(a), .3, .095*math.sin(a)), .012, .012, IRON, skip='z-z+')
        m.halo('halo', (5.1, 1.8, 2.45), .005, 0xbc9b70); m.lamp((5.1, 1.8, 2.45))
        with m.named('stand', (4.25 if right else -4.25, 0, 4.25)), m.at(mirror=right), m.at(4.25, 0, -4.25):
            # The woodpile, split and round, between stakes.
            if m.q:
                z0, y, row = 3.55, -.2, 0
                for row in range(m.n(0, 5, 7)):
                    r = .115 if m.q == 1 else .085; n = int(1.4/(2*r))-(row % 2)
                    for j in range(n):
                        z = z0+r+(row % 2)*r+2*r*j; yy = -.27+r+row*r*1.75; x = -4.25+m.r.uniform(-.05, .05); log(m, (x-.5, yy, z), (x+.5, yy, z), r*m.r.uniform(.85, 1.02), 0x6a4c33, 0xc7a06c, n=m.n(4, 6, 9))
                for z in (3.52, 4.98):
                    for x in (-4.6, -3.9): m.rod('logs', (x, -.32, z), (x, .95, z), .035, .03, 5, 0x5d4530)
            else: m.box('logs', -4.75, -3.75, -.3, .85, 3.6, 4.9, 0x9a7850)
        with m.named('stand', (-.5 if right else .5, 0, 6.2)), m.at(mirror=right), m.at(-.5, 0, -6.2):
            # A sawhorse with a trunk on it, a chopping block with its axe.
            for z in (5.65, 6.85):
                for s_ in (-1, 1): m.beam('logs', (s_*.42, -.32, z), (-s_*.14, .56, z), .07, .07, 0x7a5a3a)
            if m.q: m.beam('logs', (0, .1, 5.65), (0, .1, 6.85), .05, .06, 0x7a5a3a)
            log(m, (.0, .62, 4.95), (.03, .66, 7.55), .16, 0x5d4630, n=m.n(5, 10, 16))
            with m.at(1.485, 0, 5.95):
                k = m.n(6, 12, 20); m.lathe('logs', [(.31, -.3), (.27, -.18), (.26, .19)], k, 0x5d4630); m.lathe('logs', [(.26, .19), (.25, .2), (0, .2)], k, 0xb99263)
                m.beam('boards', (.03, .27, .02), (.28, .88, .1), .028, .045, 0xa07a4c)
                if m.q: m.extrude('plain', [(-.1, .17), (.02, .2), (.06, .22), (.06, .3), (.02, .32), (-.1, .36)], -.01, .03, 0x8a8e96)
                for i in range(m.n(0, 5, 12)): a = m.r.uniform(0, tau); d_ = m.r.uniform(.35, .7); m.box('logs', d_*math.cos(a)-.05, d_*math.cos(a)+.05, -.29, -.25, d_*math.sin(a)-.02, d_*math.sin(a)+.02, 0xc7a06c)
def roof(m, x0, x1, half, y, rise, over, fn, col, mat='shingles'):
    """A shingled roof: its courses real steps when it's drawn in full."""
    g = rise/half; e = half+over; n = m.n(1, 8, 16); th = .05
    for s_ in (-1, 1):
        for i in range(n):
            t0, t1 = i/n, (i+1)/n; z0, z1 = e*(1-t0), e*(1-t1); up = .13; a, b = y+rise-z0*g+up+(.035 if m.q else 0), y+rise-z1*g+up
            nx = m.n(1, 8, 14)
            for j in range(nx):
                xa, xb = x0+(x1-x0)*j/nx, x0+(x1-x0)*(j+1)/nx; q = [(xa, a, s_*z0), (xb, a, s_*z0), (xb, b, s_*z1), (xa, b, s_*z1)]; m.f(mat, q if s_ > 0 else q[::-1], [fn(p) for p in (q if s_ > 0 else q[::-1])])
                if m.q: q = [(xa, a-th, s_*z0), (xb, a-th, s_*z0), (xb, a, s_*z0), (xa, a, s_*z0)]; m.f(mat, q if s_ > 0 else q[::-1], C(col, .6))
        q = [(x0, y-over*g+.02, s_*e), (x1, y-over*g+.02, s_*e), (x1, y+rise+.02, 0), (x0, y+rise+.02, 0)]; m.f('boards', q[::-1] if s_ > 0 else q, 0x5d4831)
    if m.q: 
        for s_ in (-1, 1): m.beam(mat, (x0, y+rise+.13, s_*.09), (x1, y+rise+.13, s_*.09), .24, .03, C(col, .9), up=(0, 1, s_*g))

def watchtower(m, right=False):
    T, B, SH = 0x6e5138, 0x8a6c49, 0x565340
    with m.at(mirror=right):
        n = m.n(4, 8, 14); at = lambda y, sx, sz: (sx*(1.38-.5*(y+.2)/6), y, sz*(1.38-.5*(y+.2)/6))
        for sx in (-1, 1):
            for sz in (-1, 1): 
                log(m, at(-3.2, sx, sz), at(5.85, sx, sz), .105, T, mat='timber-post', n=n)
                if m.q: m.rock('stone', at(-.18, sx, sz), (.26, .16, .26), 1, 0x8a8078, seed=sx*2+sz)
        # Rails and crossed braces, bolted.
        for k in range(4):
            c = [(-1, -1), (1, -1), (1, 1), (-1, 1)]; a, b = c[k], c[(k+1) % 4]
            for y in (1.0, 3.35): log(m, at(y, *a), at(y, *b), .055, T, mat='timber-post', n=m.n(3, 6, 10))
            for y0, y1 in ((1.0, 3.35), (3.35, 5.7)):
                if k in (1,) and y0 < 2: pass
                log(m, at(y0, *a), at(y1, *b), .042, T, mat='timber-post', n=m.n(3, 6, 8))
                if m.q: log(m, at(y0, *b), at(y1, *a), .042, T, mat='timber-post', n=m.n(3, 6, 8))
        # The deck on its joists, boarded sides with a rail and a slot to look through.
        for z in (-.95, 0, .95) if m.q else (): m.beam('timber-post', (-1.3, 5.77, z), (1.3, 5.77, z), .09, .14, C(T, .9))
        nb = m.n(1, 11, 17)
        for i in range(nb): w = 2.6/nb; m.box('boards', -1.3, 1.3, 5.85, 5.95, -1.3+w*i+.005, -1.3+w*(i+1)-.005, C(B, m.r.uniform(.82, 1.05)))
        for k in range(4):
            with m.at(yaw=90*k):
                door = k == 1     # the ladder's side has its way in
                nb = m.n(1, 11, 16); w = 2.4/nb
                for i in range(nb):
                    x = -1.2+w*(i+.5)
                    if door and abs(x) < .34 and m.q: continue
                    m.box('boards', x-w/2+.006*(m.q > 0), x+w/2-.006*(m.q > 0), 5.9+(m.r.uniform(-.03, .02) if m.q else 0), 7.03+(m.r.uniform(-.02, .02) if m.q else 0), -1.2, -1.165, C(B, m.r.uniform(.78, 1.08)))
                if m.q:
                    for y in (6.15, 6.85):
                        for a, b in (((-1.15, -.36), (.36, 1.15)) if door else ((-1.15, 1.15),)): m.box('timber-post', a, b, y-.045, y+.045, -1.165, -1.12, T)
                    for a, b in (((-1.26, -.34), (.34, 1.26)) if door else ((-1.26, 1.26),)): m.box('timber-post', a, b, 7.04, 7.09, -1.27, -1.1, T, bv=.01)
        for sx in (-1, 1):
            for sz in (-1, 1): m.box('timber-post', sx*1.1-.06, sx*1.1+.06, 5.95, 8.1, sz*1.1-.06, sz*1.1+.06, T, bv=.012)
        for s_ in (-1, 1):
            m.box('timber-post', -1.5, 1.5, 8.06, 8.18, s_*1.1-.05, s_*1.1+.05, T)
            for x in (-1.1, 1.1) if m.q else (): m.beam('timber-post', (x, 7.62, s_*1.1), (x-math.copysign(.42, x), 8.08, s_*1.1), .06, .06, T); m.beam('timber-post', (x, 7.62, s_*1.1), (x, 8.08, s_*.7), .06, .06, T)
            m.box('timber-post', s_*1.1-.05, s_*1.1+.05, 8.06, 8.18, -1.1, 1.1, T) if m.q else None
        fn = lambda p: C(mix(0x5d5245, 0x55613c, min(.85, max(.1, .4+.5*nz(p, 1)))), .95+.2*nz(p, .4, 1)); roof(m, -1.7, 1.7, 1.1, 8.16, .52, .6, fn, SH)
        g = .52/1.1
        for x, f_ in ((-1.38, 1), (1.38, 0)):
            nb = m.n(1, 8, 12)
            for j in range(nb):
                a, b = -1.1+2.2*j/nb, -1.1+2.2*(j+1)/nb; h = lambda z: 8.18+(1.1-abs(z))*g+.06; pts = [(x, 8.18, a), (x, 8.18, b), (x, h(b), b)]+([(x, h(0), 0)] if a < 0 < b else [])+[(x, h(a), a)]; c = C(B, m.r.uniform(.8, 1)); m.poly('boards', pts if f_ else pts[::-1], c); m.poly('boards', pts[::-1] if f_ else pts, C(c, .6)) if m.q else None
        if m.q:
            for x in (-1.68, 1.66):
                for s_ in (-1, 1): m.beam('boards', (x, 8.16-.6*g+.06, s_*1.7), (x, 8.74, 0), .04, .15, C(T, 1.05))
        # The ladder.
        for z in (-.31, .31): m.beam('timber-post', (1.72, -2.68, z), (1.34, 6.75, z), .05, .08, C(T, 1.1), up=(1, 0, 0), bv=.008)
        for i in range(m.n(8, 28, 28)): y = -2.36+(.31 if m.q else 1.15)*i; x = 1.62-.28*(y+.2)/6.95; m.rod('timber-post', (x, y, -.31), (x, y, .31), .022, None, m.n(3, 6, 10), C(T, 1.2))

def light(m, kind='harbour'):
    """A harbour's lighthouse, 22 m: a battered tower in bands on a stone base, its gallery and lantern."""
    W, R, S, K = 0xf1efe8, 0xb93a32, 0xa09b92, 0x33353b
    rm, sm, st = ('render', 'steel', 'stone') if kind == 'harbour' else ('render-wall', 'metalwork', 'stonework')
    n = m.n(10, 32, 56); rf = lambda y: 2.5-.68*((y-2)/16)**.85 if y > 2 else 2.5
    # The base: rusticated courses with a coping.
    m.lathe(st, [(3.78, -4.5), (3.62, -.04), (3.6, 0), (3.52, .35), (3.46, .36), (3.4, 1.62), (3.56, 1.7), (3.58, 1.95), (3.5, 2.0), (2.4, 2.03)] if m.q else [(3.78, -4.5), (3.6, 0), (3.45, 1.95), (2.4, 2.03)], n, S)
    P, N = drum(lambda v: rf(v)); bands = [2, 5.2, 9.4, 13.6, 17.2] if kind == 'harbour' else [2, 4.6, 8.8, 13.0, 17.2]; ops = []
    dr = Op(-.24, .24, 2.03, 4.2, 1, .32); ang = [(.0, 7.2), (pi, 5.8), (pi, 11.4), (pi/2, 9.0), (3*pi/2, 12.8), (.0, 15.0)] if m.q else []
    wn = [Op((a if a <= pi else a-tau)-.15, (a if a <= pi else a-tau)+.15, y, y+1.0, 1, .3) for a, y in ang]
    for o in [dr]+wn:       # round-headed in metres, though across it's measured in turns
        r = rf(o.v1); o.arch = (o.u1-o.u0)/2 and r*1.0
    for i in range(4):
        y0, y1 = bands[i], bands[i+1]; c = (W, R)[i % 2] if kind == 'harbour' else (R, W)[i % 2]; L = [o for o in [dr]+wn if o.v0 >= y0-.05 and o.v1 <= y1]
        us = [-pi+tau*k/n for k in range(n+1)]; vs = [y0+(y1-y0)*k/m.n(1, 3, 5) for k in range(m.n(1, 3, 5))]
        L = [o for o in L if m.q]; m.wall(rm, lambda u, v, d: P(u, v, d), -pi, pi, y0, y1, L, c, us=us, vs=vs, rev=C(c, .85), nor=N)
    for o in wn:
        if any(bands[i] <= o.v0 and o.v1 <= bands[i+1] for i in range(4)): m.window(P, o, 'plain', K, 2, 3, fw=.025, bar=.014); m.ubox(st, P, o.u0-.05, o.u1+.05, o.v0-.1, o.v0, -.1, .1, S)
    if m.q:
        m.poly('plain', [P(u, v, .3) for u, v in m.outline(dr)], 0x2f4a5c); m.ring(st, P, dr, -.09, 0, -.1, 0, S, open_=True)
        for y in (2.35, 3.2, 3.75): m.ubox('plain', P, -.2, .2, y, y+.12, .24, .3, 0x274050)
        for i in range(4): h = 2.0-.5*i; m.box(st, -.8, .8, max(0, h-.55), h, -3.72-.3*i, -3.3-.3*i+.02, S, bv=.02 if m.q > 1 else 0) if i else None
    # The gallery on its corbels.
    m.lathe(rm, [(rf(17.2), 17.2), (1.9, 17.35), (1.95, 17.5), (2.2, 17.95)], n, C(W, .97), crease=20)
    if m.q:
        for i in range(m.n(0, 14, 20)):
            a = tau*i/m.n(1, 14, 20); d = V(math.cos(a), 0, math.sin(a)); m.beam(sm, d*1.86+V(0, 17.3, 0), d*2.3+V(0, 17.96, 0), .09, .12, K, up=d)
    m.lathe(sm, [(1.6, 17.98), (2.38, 17.98), (2.42, 18.02), (2.42, 18.22), (2.36, 18.28), (1.3, 18.3)], n, K)
    kp = m.n(10, 20, 28)
    for i in range(kp):
        a, b = tau*i/kp, tau*(i+1)/kp; p, q = V(math.cos(a)*2.32, 0, math.sin(a)*2.32), V(math.cos(b)*2.32, 0, math.sin(b)*2.32); m.rod(sm, p+V(0, 18.28, 0), p+V(0, 19.32, 0), .025 if m.q else .04, None, m.n(3, 5, 8), K, caps=(0, 0))
        for y in ((18.62, 18.97, 19.32) if m.q else (19.32,)): m.rod(sm, p+V(0, y, 0), q+V(0, y, 0), .028 if y > 19.2 else .015, None, m.n(3, 5, 6), K, caps=(0, 0))
        if m.q: m.lathe(sm, [(0, 0)]*2, 3) if 0 else None
    # The lantern: a low wall, the glazing's diagonal bars, the lens inside, a domed roof and its ventilator.
    k = m.n(10, 20, 32); m.lathe(rm, [(1.58, 18.28), (1.58, 18.72), (1.62, 18.76), (1.62, 18.82), (1.4, 18.84)], k, W)
    m.lathe('glow-1.5', [(.0, 18.86), (.52, 18.9)]+([(.62+.12*math.sin(pi*i/10)+(.03 if i % 2 else 0), 18.95+1.5*i/10) for i in range(11)] if m.q else [(1.0, 19), (1.0, 20.5)])+[(.4, 20.55), (0, 20.6)], m.n(8, 16, 28), 0xfff0b8, crease=5)
    for i in range(10):
        a, b = tau*i/10, tau*(i+1)/10; p, q = (V(math.cos(t)*1.52, 0, math.sin(t)*1.52) for t in (a, b)); m.rod(sm, p+V(0, 18.8, 0), p+V(0, 20.72, 0), .035, None, m.n(3, 5, 8), K, caps=(0, 0))
        if m.q:
            m.rod(sm, p+V(0, 19.76, 0), q+V(0, 19.76, 0), .02, None, 4, K, caps=(0, 0))
            for y in (18.8, 19.76): m.rod(sm, p+V(0, y, 0), q+V(0, y+.96, 0), .014, None, 4, K, caps=(0, 0)) if i % 1 == 0 else None
    c = R if kind == 'harbour' else 0x7e2c28
    m.lathe(sm, [(1.45, 20.68), (1.78, 20.66), (1.82, 20.74)]+[(1.72*math.cos(pi/2*i/6)**.8 if i < 6 else .2, 20.8+.98*math.sin(pi/2*i/6)) for i in range(m.n(0, 0, 0), 7, m.n(3, 1, 1))]+[(.2, 21.95), (.27, 22.0), (.27, 22.12), (.12, 22.2), (0, 22.22)], k, c)
    if m.q: m.rod(sm, (0, 22.2, 0), (0, 22.75, 0), .025, .012, 5, K); m.extrude(sm, [(-.36, 22.5), (.22, 22.5), (.22, 22.44), (.4, 22.53), (.22, 22.62), (.22, 22.56), (-.36, 22.56)], -.012, .012, K)
    if not m.q: m.rod(sm, (0, 22.2, 0), (0, 22.75, 0), .1, .05, 4, K); m.extrude(st, [(-.8, -4.5), (.8, -4.5), (.8, 0), (.8, 1.5), (-.8, 1.5), (-.8, 0)], -4.0, -3.4, S) ; m.box(st, -.8, .8, -4.5, .5, -4.62, -4.0, S, skip='y-')
    m.halo('halo-1.2', (0, 19.5, 0), .04, 0xfff4c0); m.lamp((0, 19.5, 0))

def lattice(m, mat, A, B, sa, sb, n, r, r2, col, tri=False, up=(0, 1, 0)):
    """A lattice boom from A to B: its chords sa apart at A and sb at B, laced in n bays. Square, or three-chorded."""
    A, B = V(*A), V(*B); z = unit(B-A); x = unit(np.cross(up, z)); y = np.cross(z, x); cs = [(-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5)] if not tri else [(-.5, -.4), (.5, -.4), (0, .5)]
    at = lambda t, c: A+(B-A)*t+(x*c[0]+y*c[1])*(sa+(sb-sa)*t); k = m.n(3, 6, 8)
    for c in cs: m.rod(mat, at(0, c), at(1, c), r, r, k, col)
    for i in range(n):
        t0, t1 = i/n, (i+1)/n
        for j in range(len(cs)):
            c, d = cs[j], cs[(j+1) % len(cs)]; m.rod(mat, at(t0, c if i % 2 else d), at(t1, d if i % 2 else c), r2, r2, m.n(3, 4, 6), col, caps=(0, 0))
            if m.q: m.rod(mat, at(t1, c), at(t1, d), r2, r2, m.n(3, 4, 6), col, caps=(0, 0))

def crane(m):
    O, D = 0xbf5038, 0x3b3e45; n = m.n(4, 7, 9)
    lattice(m, 'steel', (0, -.01, 0), (0, 13.7, 0), 2.6, 1.45, n, .11, .045, O, up=(0, 0, 1))
    for sx in (-1, 1):
        for sz in (-1, 1): m.box('steel', sx*1.3-.24, sx*1.3+.24, 0, .1, sz*1.3-.24, sz*1.3+.24, D, bv=.02) if m.q else None
    # A caged ladder up inside.
    if m.q:
        for x in (-.2, .2): m.rod('plain', (x, 0, .72), (x, 13.7, .62), .02, None, 4, 0x8c9198, caps=(0, 0))
        for i in range(m.n(0, 34, 45)): y = .3+13.2*i/m.n(1, 34, 45); m.rod('plain', (-.2, y, .72-.1*y/13.7), (.2, y, .72-.1*y/13.7), .012, None, 3 if m.q == 1 else 5, 0x8c9198, caps=(0, 0))
    k = m.n(8, 18, 32); m.lathe('steel', [(1.0, 13.55), (1.15, 13.6), (1.15, 13.72)], k, D); m.lathe('steel', [(1.02, 13.72), (1.02, 13.86), (1.3, 13.88), (1.3, 14.04), (0, 14.06)], k, 0x6a6f76)
    # The machine house and the driver's cab.
    m.box('plating', -1.3, .55, 14.05, 16.3, -1.3, 1.3, D, bv=.05); m.box('plating', -1.38, .63, 16.3, 16.42, -1.38, 1.38, 0x4a4e56, bv=.03)
    with m.at(0, 0, 0):
        m.box('plating', .55, 1.3, 14.05, 14.95, -1.25, 1.25, D, bv=.03); m.box('plating', .5, 1.42, 16.1, 16.24, -1.32, 1.32, O, bv=.03)
        for z in (-1.23, -.42, .42, 1.23): m.beam('steel', (1.28, 14.95, z), (1.28, 16.1, z), .06, .06, O)
        m.f('glow', [(1.27, 14.95, -1.22), (1.27, 14.95, 1.22), (1.27, 16.1, 1.22), (1.27, 16.1, -1.22)][::-1], 0x22384a)
        for s_ in (-1, 1): m.f('glow', [(.55, 14.95, s_*1.22), (1.27, 14.95, s_*1.22), (1.27, 16.1, s_*1.22), (.55, 16.1, s_*1.22)][::s_], 0x22384a); m.beam('steel', (.58, 14.95, s_*1.23), (.58, 16.1, s_*1.23), .06, .06, O)
        if m.q: m.box('plain', 1.0, 1.08, 14.96, 15.5, -.2, .2, 0x15161a); m.beam('steel', (1.28, 15.35, -1.23), (1.28, 15.35, 1.23), .03, .03, O)
        if m.q:        # louvres, a door, a railed step round the house
            for i in range(6): m.box('plain', -1.335, -1.3, 14.7+.16*i, 14.8+.16*i, -.7, .7, 0x24262b)
            for s_ in (-1, 1): m.box('plating', -.9, -.2, 14.15, 15.95, s_*1.3-(.03 if s_ < 0 else 0), s_*1.3+(.03 if s_ > 0 else 0), 0x565b64)
            m.box('steel', -1.3, .6, 14.0, 14.06, -2.0, -1.3, 0x6a6f76); pr = [(-1.3, 14.06, -1.95), (.55, 14.06, -1.95)]
            for h in (.5, 1.0): m.rod('steel', (-1.3, 14.06+h, -1.95), (.55, 14.06+h, -1.95), .022, None, 5, 0xd8b030)
            for x in (-1.3, -.4, .55): m.rod('steel', (x, 14.06, -1.95), (x, 15.06, -1.95), .022, None, 5, 0xd8b030)
    # The A-frame, the jib and its tail, the ropes over the masthead.
    top = (-.35, 20.2 if 0 else 19.0, 0)
    for z in (-.55, .55): m.beam('steel', (.45, 16.4, z), (top[0], top[1], z*.35), .16, .2, O); m.beam('steel', (-1.15, 16.4, z), (top[0], top[1], z*.35), .13, .16, O)
    m.rod('steel', (top[0], top[1], -.35), (top[0], top[1], .35), .2, None, m.n(6, 12, 18), 0x6a6f76)
    lattice(m, 'steel', (.6, 16.6, 0), (15.7, 19.0, 0), .95, .4, m.n(6, 14, 18), .06, .028, O, tri=True)
    for z in (-.3, .3): m.beam('steel', (0, 16.62, z), (-5.0, 16.55, z), .14, .26, O)
    for i in range(m.n(0, 5, 7)): x = -.6-4.2*i/m.n(1, 4, 6); m.beam('steel', (x, 16.58, -.3), (x, 16.58, .3), .08, .12, O)
    m.box('plating', -5.8, -4.2, 15.25, 16.5, -.8, .8, 0x50545c, bv=.06)
    if m.q: [m.box('plain', x-.02, x+.02, 15.24, 16.51, -.81, .81, 0x2a2c31) for x in (-5.27, -4.73)]
    c = 0x2b2d31; rr = .016 if m.q else .03
    for z in (-.18, .18): m.rod('plain', (top[0], top[1]+.2, z), (15.3, 19.15, z*.8), rr, None, m.n(3, 4, 6), c, caps=(0, 0)); m.rod('plain', (top[0], top[1]+.2, z), (-4.9, 16.6, z), rr, None, m.n(3, 4, 6), c, caps=(0, 0)); m.rod('plain', (top[0], top[1]+.15, z*.6), (8.4, 18.15, z*.6), rr, None, m.n(3, 4, 6), c, caps=(0, 0))
    m.rod('steel', (15.75, 19.0, -.16), (15.75, 19.0, .16), .26, None, m.n(8, 16, 24), 0x6a6f76)
    for z in (-.07, .07): m.rod('plain', (16.0, 19.0, z), (16.0, 8.1, z), rr, None, m.n(3, 4, 6), c, caps=(0, 0))
    m.box('plating', 15.8, 16.2, 7.7, 8.2, -.17, .17, 0xd8b030, bv=.03)
    if m.q: m.rod('plain', (16, 7.7, 0), (16, 7.52, 0), .05, None, 8, c); m.tube('plain', [(16+.14*math.sin(a), 7.38+.14*math.cos(a), 0) for a in [.0, .8, 1.6, 2.4, 3.2, 4.0, 4.6]], .035, 6, c)
    m.rod('plain', (16, 19.2, 0), (16, 19.34, 0), .06, .05, 6, 0x9a2a2a)
    m.halo('halo-1.6', (16, 19.3, 0), .008, 0xff2030)

def dishmast(m):
    W, G_ = 0xe4e0d8, 0xb2aea6; n = m.n(8, 20, 36)
    with m.at(.3035, 0, 0):
        m.lathe('steel', [(1.5, -3.5), (1.4, -.4), (1.38, .05), (1.32, .1)], n, G_); m.lathe('steel', [(1.12, .1), (1.12, .24), (1.0, .28), (.98, .3), (.66, 6.25), (.84, 6.38), (.84, 6.62)], n, W)
        if m.q:
            for i in range(12): a = tau*i/12; m.rod('plain', (1.24*math.cos(a), .1, 1.24*math.sin(a)), (1.24*math.cos(a), .19, 1.24*math.sin(a)), .04, None, 6, 0x6a6e74)
            m.lathe('steel', [(.86, 3.2), (.88, 3.23), (.88, 3.33), (.85, 3.36)], n, G_)
            P, N = drum(lambda v: 1.0-.33*v/6.3); d = Op(-.36, .36, .45, 2.2, .4, .0); m.ring('steel', P, d, -.05, .03, -.05, 0, G_); m.ubox('plain', P, .16, .22, 1.2, 1.45, -.08, 0, 0x3a3c40)
            P = lambda a, y: V(-math.sin(a)*(1.0-.33*y/6.3+.05), y, -math.cos(a)*(1.0-.33*y/6.3+.05))
            for a in (1.45, 1.69): m.rod('plain', P(a, .4)*V(1.06, 1, 1.06), P(a, 6.2)*V(1.06, 1, 1.06), .018, None, 5, 0x8c9198)
            for i in range(m.n(0, 19, 24)): y = .5+5.6*i/m.n(1, 18, 23); m.rod('plain', P(1.45, y)*V(1.06, 1, 1.06), P(1.69, y)*V(1.06, 1, 1.06), .012, None, 4, 0x8c9198)
        # The turning head: a drum, two arms to the dish's bearings.
        m.lathe('steel', [(.78, 6.62), (.78, 6.8), (.7, 6.84), (.7, 7.05), (0, 7.1)], n, G_)
        m.box('steel', -.55, .7, 7.05, 7.55, -.6, .6, G_, bv=.06)
        for z in (-.72, .6): m.extrude('steel', [(-.3, 7.0), (.35, 7.0), (.2, 8.15), (.0, 8.25), (-.2, 8.1)], z, z+.12, W)
        m.rod('steel', (0, 8, -.8), (0, 8, .8), .12, None, m.n(6, 12, 20), G_)
    with m.named('rotor', (.3035, 8.0, 0.0)):
        # The dish looks up and to +x; a parabola with a rim, ribs behind, and a feed on three legs.
        ax = unit((.6, .8, 0)); x = unit(np.cross(ax, (0, 0, 1))); R = np.stack([x, ax, np.cross(x, ax)], 1)
        with m.at(0, 0, 0, R=R):
            k, j = m.n(12, 28, 56), m.n(2, 6, 12); D = .72; r = 2.6; f_ = lambda q: .32+D*(q/r)**2
            m.lathe('steel', [(r*(1-i/j), f_(r*(1-i/j))) for i in range(j+1)][::1], k, 0xf0efea, crease=60); m.lathe('steel', [(r*i/j, f_(r*i/j)-.06) for i in range(j+1)], k, 0xd8d5cd, crease=60)
            m.tube('steel', [(r*math.cos(tau*i/k), f_(r)-.03, r*math.sin(tau*i/k)) for i in range(k)], .05, m.n(3, 6, 8), G_, closed=True)
            m.lathe('steel', [(.42, .0), (.42, .3)], m.n(6, 14, 24), G_); m.rod('steel', (0, -.28, 0), (0, .06, 0), .3, .42, m.n(6, 14, 24), G_)
            if m.q:
                for i in range(12):
                    a = tau*i/12; c = V(math.cos(a), 0, math.sin(a))
                    for q0, q1 in ((.4, 1.0), (1.0, 1.7), (1.7, 2.5)): m.beam('steel', c*q0+V(0, f_(q0)-.11, 0), c*q1+V(0, f_(q1)-.11, 0), .035, .12, 0xc2beb6, skip='z-z+')
                m.tube('steel', [(1.5*math.cos(tau*i/k), f_(1.5)-.12, 1.5*math.sin(tau*i/k)) for i in range(k)], .03, 5, 0xc2beb6, closed=True)
            for i in range(3): a = tau*i/3+.3; m.rod('steel', (1.7*math.cos(a), f_(1.7), 1.7*math.sin(a)), (.1*math.cos(a), 1.95, .1*math.sin(a)), .03, None, m.n(3, 6, 8), G_)
            m.lathe('steel', [(0, 1.62), (.1, 1.62), (.17, 1.75), (.17, 2.0), (.08, 2.08), (0, 2.08)], m.n(6, 12, 20), W)

def habitat(m):
    W, G_, DU = 0xe6e2da, 0xc6c2ba, 0x9a5a3c; n = m.n(12, 36, 72)
    lights = {0: [], 1: []}
    for di, (cx, cz, R, yr, r, top) in enumerate(((8.91, .01, 9.0, 2.55, 7.75, 8.44), (-13.09, 6.01, 6.0, 1.5, 5.15, 5.4))):
        with m.at(cx, 0, cz):
            # The pressure ring: a skirt, panelled walls with hoops, a walkway round its top.
            m.lathe('panels', [(R+.1, -4.5), (R+.02, -.62), (R, -.6), (R, .3), (R-.12, .42), (R-.18, yr-.28), (R-.05, yr-.2), (R-.05, yr), (r, yr+.04)], n, W, crease=30)
            if m.q:
                ns = m.n(0, 18, 24)
                for i in range(ns): a = tau*(i+.5)/ns; c = V(math.cos(a), 0, math.sin(a)); m.beam('steel', c*(R-.06)+V(0, .3, 0), c*(R-.12)+V(0, yr-.25, 0), .16, .14, G_, up=c); m.rod('steel', c*(R-.2)+V(0, yr, 0), c*(R-.2)+V(0, yr+.9, 0), .025, None, 5, 0x8c9198, caps=(0, 0))
                for y in (.45, .9): m.tube('steel', [((R-.2)*math.cos(tau*i/n), yr+y, (R-.2)*math.sin(tau*i/n)) for i in range(n)], .025, m.n(3, 4, 6), 0x8c9198, closed=True)
            # The dome: a smooth shell in gores, ribbed, on its collar.
            h = top-yr; k = m.n(4, 9, 18); pf = lambda t: (r*math.cos(t*pi/2)**.92, yr+h*math.sin(t*pi/2))
            m.lathe('shell', [pf(i/k) for i in range(k)]+[(0, top)], n, 0xcfdae2, crease=60)
            m.lathe('panels', [(r+.18, yr), (r+.2, yr+.32), (r+.02, yr+.4)], n, G_)
            ng = 12
            for i in range(ng if m.q else 0):
                a = tau*i/ng; c = V(math.cos(a), 0, math.sin(a)); pts = [c*(pf(t/ (k-1)*.93)[0]+.03)+V(0, pf(t/(k-1)*.93)[1]+.02, 0) for t in range(k)]
                for p, q in zip(pts, pts[1:]): m.beam('panels', p, q, .16, .09, W, up=unit(p-V(0, yr, 0)), skip='z-z+y-')
            for t in ((.42, .72) if m.q else ()): q = pf(t); m.lathe('panels', [(q[0]+.05, q[1]-.07), (q[0]+.09, q[1]), (q[0]+.0, q[1]+.09)], n, W)
            q = pf(.9); m.lathe('panels', [(q[0]+.1, q[1]-.05), (q[0]+.1, q[1]+.22), (q[0]-.1, q[1]+.3), (0, top+.12)], m.n(8, 24, 36), W)
            if m.q: m.rod('steel', (0, top, 0), (0, top+1.6, 0), .05, .02, 6, G_); m.box('plain', -.45, -.1, top+.1, top+.5, -.2, .2, 0xb8bcc2, bv=.03)
            # Portholes: lit glass in deep round frames.
            y = 4.3 if di == 0 else 2.8; t = math.asin((y-yr)/h)/(pi/2); rr = pf(t)[0]; el = math.atan2(h*math.cos(t*pi/2), r*math.sin(t*pi/2)); 
            for i in range(6):
                a = tau*(i+(.6 if di == 0 else .1)+.15)/6; a = tau*i/6+(-.65+pi/12 if di == 0 else pi/12*.2); out = unit((math.cos(a)*.93, .37, math.sin(a)*.93)); c = V(math.cos(a)*rr, y, math.sin(a)*rr); u = unit(np.cross((0, 1, 0), out)); 
                with m.at(*c, R=np.stack([u, out, np.cross(u, out)], 1)): kk = m.n(6, 16, 28); m.lathe('panels', [(.86, -.5), (.86, .12), (.8, .2), (.66, .2), (.6, .06)], kk, G_); m.lathe('glow', [(.62, .07), (0, .1)], kk, 0x94734a)
    # The tunnel between them: a ribbed tube on cradles.
    A, B = V(2.0, 1.05, 2.35), V(-9.0, 1.05, 4.75); d = unit(B-A); L = np.linalg.norm(B-A); k = m.n(6, 14, 28)
    m.rod('panels', A, B, 1.32, None, k, W, caps=(0, 0))
    for i in range(m.n(0, 9, 9)): p = A+d*(L*(i+.5)/9); m.rod('steel', p-d*.09, p+d*.09, 1.42, None, k, G_)
    if m.q:
        for t in (.25, .6): 
            p = A+d*L*t; s_ = unit(np.cross(d, (0, 1, 0)))
            for g in (-1, 1): m.beam('steel', p+s_*g*1.1-V(0, .75, 0), p+s_*g*1.35-V(0, 1.4, 0), .2, .2, G_)
    # The airlock: a box with a rolled roof, its hatch north, a ramp, a lit sign.
    with m.at(8.91, 0, 0):
        pf_ = [(-1.5, -.3), (1.5, -.3), (1.5, 2.3), (1.2, 2.75), (.8, 2.9), (-.8, 2.9), (-1.2, 2.75), (-1.5, 2.3)]; m.extrude('panels', pf_, -12.9, -8.6, W)
        pf2 = [(x*1.07, y*1.03+.02) for x, y in pf_]
        for z in (-12.99, -11.0, -9.3) if m.q else (-12.99,): m.extrude('panels', pf2, z, z+.22, G_)
        # On falling ground: the airlock's own plinth, a solid ramp, and steps down along its front from the ramp's side.
        m.box('panels', -1.42, 1.42, -6.5, -.28, -12.85, -8.6, W, skip='y-y+z+'); m.extrude('panels', [(-1, -1)]*0 or [(-1.15, -6.5), (1.15, -6.5), (1.15, -.36), (-1.15, -.36)], -14.6, -12.85, G_)
        if m.q:
            for y in (-1.6, -3.0, -4.4): m.box('steel', -1.46, 1.46, y-.05, y+.05, -12.89, -8.6, G_, skip='z+'); m.box('steel', -1.19, 1.19, y-.05, y+.05, -14.64, -12.9, G_, skip='z+')
            for i in range(24): m.box('panels', 1.15+.27*i, 1.42+.27*i, -6.5, -.42-.2*i, -14.5, -13.35, C(G_, .97+.06*(i % 2)), skip='y-x-')
            m.rod('steel', (1.2, .5, -14.45), (7.5, -4.25, -14.45), .025, None, 5, 0xd8903a)
            for i in range(0, 24, 4): x = 1.28+.27*i; m.rod('steel', (x, -.5-.2*i, -14.45), (x, .44-.754*.27*i, -14.45), .022, None, 5, 0xd8903a, caps=(0, 0))
        else: m.extrude('panels', [(1.15, -6.5), (7.6, -6.5), (7.6, -5.2), (1.15, -.4)], -14.5, -13.35, G_)
        o = Op(-.8, .8, .12, 2.2, .35, .1); P = flat(0, 0, -13.0); m.poly('plain', [P(u, v, -.01) for u, v in m.outline(o)], 0x4a5058); m.ring('steel', P, o, -.12, .06, -.14, 0, 0xd8903a)
        if m.q:
            m.ring('steel', P, Op(-.3, .3, 1.25, 1.85, 'o'), -.02, .07, -.08, 0, 0x8c9198); m.poly('glow-1.2', [P(u, v, -.03) for u, v in m.outline(Op(-.24, .24, 1.31, 1.79, 'o'))], 0x4ab8ff); m.ubox('steel', P, .42, .5, .95, 1.5, -.1, 0, 0x2c2e33)
            m.ubox('glow-1.2', P, -.35, .35, 2.42, 2.55, -.06, 0, 0x4ab8ff); m.quad('steel', (1.1, -.3, -14.6), (-1.1, -.3, -14.6), (-1.1, .1, -13.0), (1.1, .1, -13.0), 0x8c9198)
            for g in (-1, 1): m.rod('steel', (g*1.1, .8, -13.1), (g*1.1, .55, -14.5), .025, None, 5, 0xd8903a); m.rod('steel', (g*1.1, .55, -14.5), (g*1.1, -.28, -14.5), .025, None, 5, 0xd8903a); m.rod('steel', (g*1.1, .8, -13.1), (g*1.1, 0, -13.1), .025, None, 5, 0xd8903a)
        else: m.ubox('glow-1.2', P, -.35, .35, 2.3, 2.55, -.03, 0, 0x4ab8ff)
    # Crates and bottles by the wall.
    for i, (x, z, a, c) in enumerate(((12.9, 12.0, 0, 0xc98a3c), (10.5, 12.0, 5, W), (8.1, 12.0, 12, 0xc98a3c), (5.7, 12.0, 22, W))):
        with m.named('stand', (x, 0, z)), m.at(0, 0, 0, yaw=a):
            m.box('panels', -.8, .8, -.1, 1.1, -.8, .8, c, bv=.06)
            if m.q:
                for g in (-1, 1): m.box('steel', g*.5-.05, g*.5+.05, -.11, 1.13, -.83, .83, 0x5a5e64); m.box('plain', -.25, .25, .7, .78, g*.82-.03, g*.82+.03, 0x3a3c40)
    # The flagpole and its flag.
    m.rod('steel', (18.92, -3.5, 0), (18.92, 11.6, 0), .09 if m.q else .12, .045, m.n(4, 8, 12), 0xc8c0b8); m.lathe_ = 0
    with m.at(18.92, 11.6, 0): m.lathe('steel', [(0, 0), (.09, .06), (.09, .12), (0, .2)], m.n(4, 8, 12), 0xc8c0b8)
    with m.named('flag', (18.9144, 10.85, .0135)):
        k = m.n(2, 8, 16); w = lambda t: .13*t*math.sin(t*6.5)
        for i in range(k):
            a, b = i/k, (i+1)/k
            for v0, v1, c in ((-.65, -.2, 0xc46a3a), (-.2, .2, 0xf2efe8), (.2, .65, 0x4a78a8)):
                q = [(-2.2*a, v0, w(a)), (-2.2*a, v1, w(a)), (-2.2*b, v1, w(b)), (-2.2*b, v0, w(b))]; m.f('plain', q[::-1], c); m.f('plain', [(x, y, z+.012) for x, y, z in q], C(c, .95))

def roadhouse(m):
    CR, RD, WH, ST = 0xe8d2ac, 0xb93c38, 0xeeeae0, 0xb4b8c0
    # The forecourt: concrete in bays, oil and tyre marks, a kerb.
    x0, x1, z0, z1 = -17, 17, -20, 20; nx, nz_ = m.n(1, 14, 24), m.n(1, 16, 28)
    def fc(p): k = 1+.12*nz(p, 6)+.05*nz(p, 1.1); k -= .28*max(0, .8-min(math.hypot((p[0]+6)/3.2, (p[2]-z)/2.4) for z in (3.8, 8.2))); return C(0x67615a, k)
    m.quad('forecourt', (x0, .1, z1), (x1, .1, z1), (x1, .1, z0), (x0, .1, z0), 0x67615a, nx, nz_, fc); m.footing('forecourt', m.rect(x0, x1, z0, z1), 0x6b655d, .08, proud=0); m.box('forecourt', x0-.0, x1, .02, .1, z0, z1, 0x5c564f, skip='y+y-')
    if m.q:
        # Below it, on falling ground: the retaining wall's piers, and a drain between each two.
        for i in range(7):
            for s_ in (x0, x1): u = z0+.3+i*(z1-z0-.6)/6; m.box('forecourt', s_-.22, s_+.22, -4.5, -.12, u-.3, u+.3, 0x7a746b, skip='y-')
        for i in range(1, 6):
            for s_ in (z0, z1): u = x0+i*(x1-x0)/6; m.box('forecourt', u-.3, u+.3, -4.5, -.12, s_-.22, s_+.22, 0x7a746b, skip='y-')
        for i in range(6):
            u = z0+.3+(i+.5)*(z1-z0-.6)/6; w = x0+(i+.5)*(x1-x0)/6
            for s_ in (x0, x1): m.box('plain', s_-.03, s_+.03, -.95, -.8, u-.08, u+.08, 0x1c1a18)
            for s_ in (z0, z1): m.box('plain', w-.08, w+.08, -.95, -.8, s_-.03, s_+.03, 0x1c1a18)
        for x in (-10.2, -3.4, 3.4, 10.2): m.box('plain', x-.02, x+.02, .09, .106, z0, z1, 0x3a3733, skip='y-x-x+z-z+')
        for z in (-13, -6.5, 0, 6.5, 13): m.box('plain', x0, x1, .09, .106, z-.02, z+.02, 0x3a3733, skip='y-x-x+z-z+')
        for i in range(5): z = -15+2.9*i; m.box('render', .2, 4.1, .1, .112, z-.05, z+.05, 0xd8d2c0, skip='y-'); m.box('concrete', 3.75, 3.95, .1, .24, z+.5, z+2.3, 0x9a968c, bv=.03) if i < 4 else None
    # The diner: its long window with a counter's glow, a stainless band, a parapet and a flat roof.
    h = Hall(m, 5.5, 14.5, -16, 0, .1, 3.7); wins = [h.op('W', -14+1.5*i+.75, 1.38, 1.1, 2.85, 0, .14) for i in range(8)]
    dr = h.op('W', -1.1, 1.0, .1, 2.4, 0, .12); sd = [h.op(k, x, 1.5, 1.4, 2.6, 0, .14) for k, x in (('S', 8), ('S', 11.5), ('N', 8), ('N', 11.5), ('E', -4), ('E', -12))]; bd = h.op('E', -8, 1.0, .1, 2.3, 0, .1)
    h.build('render', CR, rev=ST, rmat='steel', foot=.9)
    for i, o in enumerate(wins): m.window(h.P['W'], o, 'steel', ST, 1, 1, fw=.06, lit=i not in (2, 6), glass=0x7a5c38 if i not in (2, 6) else None)
    for o, k in zip(sd, 'SSNNEE'): m.window(h.P[k], o, 'steel', ST, 2, 1, fw=.06, sill='steel', scol=ST)
    P = h.P['W']; m.poly('glow', [P(u, v, .1) for u, v in m.outline(dr)], 0x6a5236); m.poly('steel', [h.P['E'](u, v, .08) for u, v in m.outline(bd)], 0x7a8088)
    if m.q:
        m.ring('steel', P, dr, 0, .1, -.01, .1, RD); m.ubox('steel', P, dr.u0+.1, dr.u1-.1, 1.05, 1.15, .02, .1, ST); m.ubox('steel', P, dr.u0+.16, dr.u0+.2, .9, 1.5, -.05, .06, ST)
        for k in 'NESW':
            u0, u1 = h.span(k); segs = [(u0, u1)] if k in 'NS' else [(u0, dr.u0), (dr.u1, u1)] if k == 'W' else [(u0, bd.u0), (bd.u1, u1)]
            for a, b in segs: m.ubox('steel', h.P[k], a-.04, b+.04, .1, .26, -.04, 0, 0x5a5e66); m.ubox('steel', h.P[k], a, b, .82, .9, -.025, 0, RD); m.ubox('steel', h.P[k], a, b, .66, .7, -.02, 0, ST)
        # Booths and lamps inside the glass.
        for i in range(8): u = -14+1.5*i+.75; m.ubox('plain', P, u-.62, u+.62, 1.1, 1.62, .1, .13, 0x8a2e2c) if i not in (2, 6) else None
    m.box('steel', 5.0, 15.0, 3.62, 3.78, -16.5, .5, ST, bv=.04); m.box('steel', 5.2, 14.8, 3.78, 4.12, -16.3, .3, RD, bv=.05); m.f('concrete', [(5.4, 4.0, .1), (14.6, 4.0, .1), (14.6, 4.0, -16.1), (5.4, 4.0, -16.1)], 0x7c786f) if 0 else None
    if m.q:
        m.box('steel', 5.17, 5.2, 3.9, 3.97, -16.3, .3, WH); m.box('concrete', 5.6, 14.4, 4.1, 4.135, -15.9, -.1, 0x86827a, skip='y-')
        for x, z in ((11.5, -12), (10.5, -4.5)): m.box('cladding', x-.7, x+.7, 4.13, 5.0, z-.55, z+.55, 0xa8acb2, bv=.04); m.rod('plain', (x, 5.0, z), (x, 5.06, z), .42, None, m.n(6, 14, 20), 0x2e3034)
        m.rod('steel', (13.4, 4.1, -8), (13.4, 5.5, -8), .16, None, m.n(5, 10, 14), 0x8a8e95); m.lathe_ = 0
        with m.at(13.4, 5.5, -8): m.lathe('steel', [(.28, .1), (.05, .32), (0, .33)], m.n(5, 10, 14), 0x8a8e95)
    # The frame the neon sign hangs on (villages.json puts it up): posts and rails behind it.
    for z in (-10.8, -8, -5.2): m.beam('steel', (5.62, 4.0, z), (5.62, 5.95, z), .09, .09, 0x4a4e55); m.beam('steel', (5.62, 5.7, z), (6.9, 4.1, z), .06, .06, 0x4a4e55) if m.q else None
    for y in (4.35, 5.65): m.beam('steel', (5.62, y, -11.4), (5.62, y, -4.6), .07, .07, 0x4a4e55)
    m.lamp((5.4, 4.7, -8)); 
    # The canopy and its columns, lights under it, two islands with pumps.
    for x in (-9.5, -2.5):
        for z in (2, 10):
            m.box('cladding', x-.17, x+.17, .1, 5.12, z-.17, z+.17, ST, bv=.04)
            if m.q: m.box('concrete', x-.38, x+.38, .1, .5, z-.38, z+.38, 0xd8b840, bv=.05); m.box('steel', x-.3, x+.3, 4.92, 5.1, z-.3, z+.3, ST)
    m.box('render', -10.96, -1.04, 5.1, 5.8, .04, 11.96, WH, bv=.05, top=0x9a968c); m.box('steel', -11, -1, 5.36, 5.62, 0, 12, RD, skip='y-y+') if 0 else [m.box('steel', *b, RD) for b in ((-11, -1, 5.32, 5.62, -.02, .04), (-11, -1, 5.32, 5.62, 11.96, 12.02), (-11.02, -10.96, 5.32, 5.62, 0, 12), (-1.04, -.98, 5.32, 5.62, 0, 12))]
    if m.q:
        for x in (-8.6, -6, -3.4):
            for z in (3, 9): m.box('glow-1.2', x-.55, x+.55, 5.06, 5.1, z-.3, z+.3, 0xfff4d0, skip='y+'); m.box('steel', x-.62, x+.62, 5.08, 5.11, z-.37, z+.37, ST, skip='y+')
    else: m.f('glow-1.2', [(-9, 5.09, 2), (-3, 5.09, 2), (-3, 5.09, 10), (-9, 5.09, 10)], 0xfff4d0)
    m.lamp((-6, 4.7, 6)); m.box('concrete', -6.75, -5.25, .1, .26, 2.6, 9.4, 0x9c988e, bv=.05)
    for z in (3.8, 8.2):
        with m.at(-6, .26, z):
            m.box('steel', -.4, .4, 0, 1.12, -.3, .3, RD, bv=.06); m.box('render', -.37, .37, 1.12, 1.5, -.27, .27, WH, bv=.03)
            m.box('render', -.42, .42, 1.5, 1.72, -.32, .32, RD if 0 else WH, bv=.07)
            for s_ in (-1, 1): a, b = sorted((s_*.37, s_*.385)); m.box('glow', a, b, 1.18, 1.44, -.2, .2, 0x2a9ab0, skip='x+' if s_ < 0 else 'x-')
            if m.q:
                for s_ in (-1, 1):
                    m.box('plain', s_*.42-.02, s_*.42+.02, .72, .98, .08, .2, 0x202226); m.tube('plain', [(s_*.4, .62, .1), (s_*.55, .3, .12), (s_*.56, .14, .16), (s_*.52, .2, .26), (s_*.44, .8, .16)], .022, m.n(3, 5, 8), 0x1c1c20); m.box('steel', s_*.41-.012, s_*.41+.012, .2, .6, -.2, .2, C(RD, .8))
        if m.q:
            for g in (-1, 1): m.rod('concrete', (-6, .1, z+(-1.0 if z < 6 else 1.0)), (-6, .95, z+(-1.0 if z < 6 else 1.0)), .09, None, m.n(5, 10, 16), 0xd8b840) if g > 0 else None
    # The water tower: a riveted tank under a conical roof on four braced legs.
    n = m.n(10, 24, 44)
    legs = [(sx, sz) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]; at = lambda y, c: (12+c[0]*(1.84-.48*(y-.1)/9), y, 12+c[1]*(1.84-.48*(y-.1)/9))
    for c in legs: m.beam('cladding', at(.1, c), at(9.15, c), .2, .2, ST, up=(1, 0, 0), bv=.02); m.box('concrete', at(.1, c)[0]-.35, at(.1, c)[0]+.35, .1, .32, at(.1, c)[2]-.35, at(.1, c)[2]+.35, 0x9c988e, bv=.04) if m.q else None
    for i in range(4):
        a, b = legs[i], legs[(i+1) % 4]
        for y in (3.1, 6.1): m.beam('cladding', at(y, a), at(y, b), .1, .12, ST)
        for y0, y1 in ((.4, 3.1), (3.1, 6.1), (6.1, 9.0)): m.rod('cladding', at(y0, a), at(y1, b), .025 if m.q else .05, None, m.n(3, 4, 6), ST, caps=(0, 0)); m.rod('cladding', at(y0, b), at(y1, a), .025, None, m.n(3, 4, 6), ST, caps=(0, 0)) if m.q else None
    with m.at(12, 0, 12):
        m.lathe('concrete', [(0, 8.75), (.9, 8.8), (1.8, 9.1), (2.32, 9.45), (2.32, 12.35)], n, 0x989a9a, crease=30); m.lathe('steel', [(2.5, 12.25), (2.52, 12.33), (.5, 13.55), (.42, 13.75), (0, 13.85)], n, RD)
        if m.q:
            for y in (9.5, 10.45, 11.4, 12.2): m.lathe('steel', [(2.33, y), (2.36, y+.03), (2.33, y+.06)], n, 0x7c8084)
            m.lathe('steel', [(2.32, 9.36), (2.86, 9.38), (2.86, 9.44), (2.3, 9.46)], n, 0x7c8084); k = 16
            for i in range(k): a, b = tau*i/k, tau*(i+1)/k; p, q = (V(2.82*math.cos(t), 0, 2.82*math.sin(t)) for t in (a, b)); m.rod('steel', p+V(0, 9.44, 0), p+V(0, 10.35, 0), .02, None, 4, 0x7c8084, caps=(0, 0)); [m.rod('steel', p+V(0, y, 0), q+V(0, y, 0), .018, None, 4, 0x7c8084, caps=(0, 0)) for y in (9.9, 10.35)]
            m.rod('steel', (0, .1, 0), (0, 8.8, 0), .13, None, m.n(5, 10, 16), 0x7c8084)
            for x in (-.2, .2): m.rod('steel', (x, .3, 1.95), (x, 12.3, 2.42) if 0 else (x, 9.4, 2.9), .02, None, 4, 0x7c8084, caps=(0, 0))
            for i in range(26): t = i/26; m.rod('steel', (-.2, .4+9*t, 1.95+.95*t), (.2, .4+9*t, 1.95+.95*t), .014, None, 4, 0x7c8084, caps=(0, 0))
    # Tyres, stacked and leaning.
    for i, (x, y, z, p) in enumerate(((-13, .1, -11.6, 0), (-13.02, .36, -11.58, 0), (-12.96, .62, -11.62, 0), (-12.98, .1, -10.75, 0), (-13.1, .36, -10.72, 0), (-13.0, .62, -9.95, 74))):
        with m.at(x, y+.13 if not p else .45, z, pitch=p): tyre(m, .42, .24)
def tyre(m, R, w, mat='tyre'):
    k = m.n(8, 20, 36); m.lathe(mat, [(R*.58, -w*.3), (R*.7, -w*.46), (R*.92, -w*.48), (R, -w*.32), (R, w*.32), (R*.92, w*.48), (R*.7, w*.46), (R*.58, w*.3), (R*.6, 0), (R*.58, -w*.3)] if m.q else [(R*.6, -w*.4), (R, -w*.4), (R, w*.4), (R*.6, w*.4)], k, 0x26262a, crease=45)

def picnic(m):
    T, D = 0x8c6c48, 0x6d5238; b = .012
    def plank(x0, x1, y0, y1, z0, z1, c): m.box('timber', x0, x1, y0, y1, z0, z1, C(c, m.r.uniform(.88, 1.08)), bv=.008)
    n = m.n(1, 5, 5); w = .8/n
    for i in range(n): plank(-.4+w*i+.006, -.4+w*(i+1)-.006, .735, .78, -.9+m.r.uniform(-.01, .01)*(m.q > 0), .9+m.r.uniform(-.01, .01)*(m.q > 0), T)
    for s_ in (-1, 1):
        for i in range(m.n(1, 2, 2)): k = .3/m.n(1, 2, 2); a = .6+k*i; x0, x1 = sorted((s_*(a+.005), s_*(a+k-.005))); plank(x0, x1, .445, .49, -.9, .9, T)
    for z in (-.66, .66):
        for s_ in (-1, 1): m.beam('timber', (s_*.8, -.03, z+.03*s_), (-s_*.0+s_*.22, .73, z+.03*s_), .04, .1, D, up=(1, 0, 0), bv=.006)
        m.box('timber', -.88, .88, .36, .445, z-.09, z-.05, D, bv=.006); m.box('timber', -.38, .38, .65, .735, z-.09, z-.05, D, bv=.006)
        if m.q:
            for x in (-.62, .62): m.rod('plain', (x, .4, z-.105), (x, .4, z-.09), .018, None, 6, 0x6e7278)
            m.beam('timber', (0, .7, z*.2), (0, .4, z*.93), .035, .08, D)
    with m.named('stand-1', (-1.8, 0, -1.5)):
        m.box('timber', -.05, .05, -.05 if 0 else 0, 2.24, -.05, .05, T, bv=.012); m.lathe('timber', [(.0707, 2.24), (0, 2.31)], 4, C(T, .92), turn=pi/4)
        if m.q:
            for y in (1.7, 2.0): m.box('plain', -.056, .056, y-.012, y+.012, -.056, .056, 0x4a4e54, skip='y-y+')
            for a in range(7): t = tau*a/7; m.rock('rubble-wall', (.13*math.cos(t), .01, .13*math.sin(t)), (.07, .06, .07), 0 if m.q == 1 else 1, 0x7e7a74, seed=a)
    with m.named('stand-2', (0, 0, 3)):
        for i in range(11 if m.q else 8):
            a = tau*i/(11 if m.q else 8)+m.r.uniform(-.08, .08); s_ = m.r.uniform(.85, 1.15); m.rock('rubble-wall', (.6*math.cos(a), .05, .6*math.sin(a)), (.165*s_, .125*m.r.uniform(.8, 1.3), .15*s_), m.n(0, 1, 2), lambda p, q: C(0x827d76 if p[0]**2+p[2]**2 > .3 else 0x5c5650, .9+.25*nz(p, .15)), seed=i+3, jit=.14)
        m.lathe('plain', [(.5, .0), (.35, .035), (0, .06)], m.n(6, 14, 22), 0x35302c)
        for i in range(m.n(2, 5, 5)): a = tau*i/5+.3; c, s1 = math.cos(a), math.sin(a); m.rod('timber', (.36*c, .04, .36*s1), (-.03*c, .27, -.03*s1), .05, .04, m.n(4, 7, 12), 0x33261c)
        for i in range(m.n(3, 8, 12)):     # embers and flames
            a = tau*i/m.n(3, 8, 12)*1.7; r = .05+.12*(i % 3)/2; h = m.r.uniform(.12, .3)*(1.3-r*3); x, z = r*math.cos(a), r*math.sin(a); k = m.n(3, 5, 7)
            with m.at(x, .06, z, pitch=m.r.uniform(-8, 8), roll=m.r.uniform(-8, 8)): m.lathe('glow-1.6', [(.03, 0, 0xffb040), (.045, h*.25, 0xff8a28), (.03, h*.6, 0xff6a20), (0, h, 0xe84a14)] if m.q else [(.09, 0), (0, h)], k, 0xff6a20, crease=60)
        m.halo('halo', (0, .3, 0), .009, 0xbc6420)
def viewpoint(m):
    T, K = 0x80603f, 0x2b2c2e
    # A slatted bench on cast ends.
    for x in (-.66, .66):
        if m.q:
            m.tube('metalwork', [(x, 0, -.2), (x, .03, -.17), (x, .3, -.14), (x, .42, -.2), (x, .7, -.245), (x, .98, -.285)] if 0 else [(x, .0, .19), (x, .22, .15), (x, .41, .19)], .022, m.n(4, 6, 10), K); m.tube('metalwork', [(x, 0, -.22), (x, .22, -.15), (x, .42, -.165), (x, .72, -.2), (x, .99, -.245)], .022, m.n(4, 6, 10), K); m.tube('metalwork', [(x, .41, .19), (x, .415, .0), (x, .42, -.165)], .02, m.n(4, 6, 10), K); m.tube('metalwork', [(x, .22, .15), (x, .16, .0), (x, .22, -.15)], .014, m.n(4, 5, 8), K)
            m.tube('metalwork', [(x, .41, .18), (x, .58, .2), (x, .65, .12), (x, .655, -.05), (x, .64, -.185)], .018, m.n(4, 6, 10), K)
            for z in (.19, -.22): m.box('metalwork', x-.045, x+.045, 0, .012, z-.04, z+.04, K)
        else: m.box('metalwork', x-.03, x+.03, 0, .45, -.2, .2, K); m.box('metalwork', x-.03, x+.03, .45, .95, -.24, -.18, K)
    n = m.n(1, 5, 5)
    for i in range(n): w = .4/n; z = -.17+w*(i+.5); m.box('timber', -.8, .8, .435, .468, z-w/2+.008, z+w/2-.008, C(T, m.r.uniform(.9, 1.1)), bv=.007)
    k = m.n(1, 4, 4)
    for i in range(k):
        y = .56+(.42/k)*(i+.5); z = -.165-.075*(y-.42)/.57*1.0; 
        with m.at(0, y, z, pitch=-7): m.box('timber', -.8, .8, -.42/k/2+.008, .42/k/2-.008, -.0, .03, C(T, m.r.uniform(.9, 1.1)), bv=.007)
    # The fingerpost: a painted post with a collar, a cap and a ball, on a stone set in the grass.
    P = 0xece7da
    with m.at(2.2, 0, 0):
        m.lathe('plain', [(.075, 0), (.075, .5), (.06, .54), (.05, .56), (.046, 2.26), (.062, 2.28), (.062, 2.32), (.03, 2.345), (.05, 2.38), (.05, 2.41), (.03, 2.44), (0, 2.45)] if m.q else [(.06, 0), (.05, 2.35), (0, 2.42)], m.n(5, 12, 20), P, crease=50)
        if m.q:
            m.lathe('plain', [(.076, .0), (.077, .3)], m.n(5, 12, 20), 0x2c2c2e)
            for y in (1.75, 2.1): m.lathe('metalwork', [(.047, y-.05), (.06, y-.045), (.06, y+.045), (.047, y+.05)], m.n(5, 12, 20), K)
ALL = {'forest-cabin': cabin, 'forest-cabin-right': lambda m: cabin(m, True), 'watchtower': watchtower, 'watchtower-right': lambda m: watchtower(m, True),
       'harbour-light': light, 'faro-lighthouse': lambda m: light(m, 'faro'), 'harbour-crane': crane, 'dish-mast': dishmast, 'mars-habitat': habitat,
       'roadhouse': roadhouse, 'picnic-spot': picnic, 'viewpoint': viewpoint}
