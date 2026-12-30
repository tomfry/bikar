"""Scenes of the Neon Quarter and of Mars (scenes-2.py)."""
from scenes2_props import *

WH, GY, FOIL, SOOT = 0xDEDBD3, 0x8E8A84, 0xC6A045, 0x2C2D32

def pipe(s, path, r, col, mat='painted-metal', n=12, flanges=(), caps=(False, False)):
    """A run of pipe, `flanges` the shares along a straight run where bolted joints stand."""
    s.tube(path, r, n, mat, col, caps=caps)
    if s.q:
        a, b = path[0], path[-1]; d = norm(sub(b, a))
        for f in flanges:
            p = lerp(a, b, f)
            for e in (-1, 1) if s.q == 2 else (0,): w = .04 if e else .1; s.lathe(*add(p, mul(d, e*.03-w/2)), [(r, 0), (r*1.28, 0), (r*1.28, w), (r, w)], n, 'steel', k(col, .8), axis=d, cap=False)
            u = norm(cross(d, (0, 1, 0))); v = cross(d, u)
            for i in range(6 if s.q == 2 else 0): t = 2*PI*i/6+.3; o = add(mul(u, math.cos(t)*r*1.17), mul(v, math.sin(t)*r*1.17)); s.tube([add(add(p, o), mul(d, -.07)), add(add(p, o), mul(d, .07))], .014, 5, 'steel', 0x6E7276, exact=True)

def bends(pts, r, m=4):
    """A path with its corners rounded to radius r."""
    out = [pts[0]]
    for a, b, d in zip(pts, pts[1:], pts[2:]):
        u, v = norm(sub(a, b)), norm(sub(d, b)); A, B = add(b, mul(u, r)), add(b, mul(v, r))
        for i in range(m+1): t = i/m; out.append(add(add(mul(A, (1-t)**2), mul(b, 2*t*(1-t))), mul(B, t*t)))
    return out+[pts[-1]]

def handwheel(s, p, axis, r, mat, col, spoke='steel', sc=0x8E9296):
    s.ring(p, axis, r-.03, .03, 16, 6, mat, col); ax = norm(axis); u = norm(cross((0, 1, 0) if abs(ax[1]) < .9 else (0, 0, 1), ax)); v = cross(ax, u)
    for i in range(4 if s.q else 2): t = PI/4+PI/2*i; s.tube([p, add(p, mul(add(mul(u, math.cos(t)), mul(v, math.sin(t))), r-.03))], .016, 5, spoke, sc)
    s.lathe(*add(p, mul(ax, -.035)), [(.05, 0), (.05, .07)], 8, spoke, sc, axis=ax)

def pipe_rack(s):
    ST, DK = 0x4A4B58, 0x24252F; Z = (-18, -9, 0, 9, 18); P = ((-.5, 3.0, .24, 0x3E6570), (.15, 3.0, .17, 0x66506E), (.7, 3.25, .3, 0x585964)); N = (0xFF2E88, 0xFFE45E, 0x22E4FF)
    for z in Z:
        for x in (-.95, 1.15):
            s.stand(x, z)
            if s.q == 0: s.box(x, -.3, z, .19, 3.1, .19, 'steel', ST); continue
            for e in (-1, 1): s.box(x+e*.09, -.3, z, .02, 3.1, .2, 'steel', ST, ch=.004)          # an H column on its base plate
            s.box(x, -.3, z, .16, 3.1, .02, 'steel', k(ST, .85)); s.box(x, -.02, z, .34, .045, .34, 'steel', k(ST, .8), ch=.01)
            for ex in (-1, 1):
                for ez in (-1, 1) if s.q == 2 else (): s.lathe(x+ex*.13, .02, z+ez*.13, [(.022, 0), (.022, .035)], 6, 'steel', 0x8A8D94)
            s.box(x, 2.45, z, .22, .16, .26, 'steel', k(ST, .8), bottom=True)
        s.stand(0, z)
        if s.q: s.box(.1, 2.65, z, 2.4, .025, .22, 'steel', ST, bottom=True); s.box(.1, 2.675, z, 2.4, .15, .03, 'steel', k(ST, .85)); s.box(.1, 2.82, z, 2.4, .03, .22, 'steel', ST, bottom=True)
        else: s.box(.1, 2.65, z, 2.4, .2, .2, 'steel', ST, bottom=True)
        for x, y, r, cc in P:       # saddles and straps
            if s.q: s.box(x, 2.85, z, r*1.3, max(.02, y-r-2.85+.05), .16, 'steel', k(ST, .9)); s.lathe(x, y, z-.04, [(r+.012, 0), (r+.012, .08)], 14, 'steel', 0x7A7D86, axis=(0, 0, 1), cap=False)
        s.box(-.955, 1.2, z, .03, .5, .12, 'glow-1.3', 0xFFE45E, bottom=True)
        if s.q: s.box(-.945, 1.17, z, .03, .56, .17, 'plain', 0x15161C, bottom=True); s.tube([(-.93, 1.7, z+.11), (-.93, 2.5, z+.11), (-.5, 2.62, z+.11)], .014, 5, 'rubber', 0x17181C)
    s.base()
    for a, b in zip(Z, Z[1:]):
        for i, (x, y, r, cc) in enumerate(P): pipe(s, [(x, y, a), (x, y, b)], r, cc, n=14, flanges=(.5+(-.12, .14, .11)[i],))
        if s.q:         # a cable tray under them, its cables
            s.box(.1, 2.52, (a+b)/2, .3, .02, b-a, 'drape-steel', 0x6A6C76, bottom=True); [s.box(.1+e*.15, 2.52, (a+b)/2, .012, .07, b-a, 'drape-steel', 0x6A6C76, bottom=True) for e in (-1, 1)]; [s.tube([(.02+.07*j, 2.56, a), (.03+.06*j, 2.565, (a+b)/2), (.02+.07*j, 2.56, b)], .02, 5, 'drape', cc, caps=(False, False)) for j, cc in enumerate((0x1C1D22, 0x7A2E3A, 0x1C1D22))]
    for j, z in enumerate((-13.5, -4.5, 4.5, 13.5)):
        s.stand(0, z)
        for i, (x, y, r, cc) in enumerate(P):
            zz = z+(i-1)*1.4; hue = N[(i+j) % 3]; s.lathe(x, y, zz-.12, [(r, 0), (r+.03, .015), (r+.03, .225), (r, .24)] if s.q else [(r+.03, 0), (r+.03, .24)], 14, 'glow-1.7', hue, axis=(0, 0, 1), cap=False)
            if s.q: [s.lathe(x, y, zz+e*.14-.015, [(r, 0), (r+.045, 0), (r+.045, .03), (r, .03)] if s.q == 2 else [(r+.03, 0), (r+.045, 0), (r+.045, .03)] if e < 0 else [(r+.045, 0), (r+.045, .03), (r+.03, .03)], 14, 'steel', 0x5A5C66, axis=(0, 0, 1), cap=False) for e in (-1, 1)]
    s.stand(.2, -19.2)      # the tank: dished ends, weld bands, a ladder, its gauge
    s.lathe(.2, -.3, -19.2, [(1.2, 0), (1.2, .42), (1.13, .45), (1.13, 2.92), (1.02, 3.1), (.7, 3.24), (.3, 3.3), (0, 3.3)] if s.q else [(1.15, 0), (1.15, 2.95), (.6, 3.25), (0, 3.3)], 22, 'hull', 0x3A3C48, cap=False)
    if s.q:
        for y in (.75, 1.6, 2.4): s.lathe(.2, y, -19.2, [(1.13, 0), (1.15, .01), (1.15, .05), (1.13, .06)], 22, 'steel', 0x5A5C66, cap=False)
        for z in (-18.55, -18.2): s.tube([(-.62, .05, z-.0), (-.62, 3.05, z), (-.2, 3.2, z-.1)], .02, 6, 'steel', 0x8A8D94) if False else None
        a0 = 2.35; C, S = math.cos(a0), math.sin(a0); t = (-S, 0, C); q = lambda e, y, r: add((.2+C*r, y, -19.2+S*r), mul(t, e*.19))
        for e in (-1, 1): s.tube([q(e, .1, 1.27), q(e, 2.95, 1.27), q(e, 3.12, 1.05)], .018, 6, 'steel', 0x8A8D94)
        for i in range(10): s.tube([q(-1, .3+i*.28, 1.27), q(1, .3+i*.28, 1.27)], .012, 5, 'steel', 0x8A8D94)
        s.lathe(.2, 2.95, -19.2, [(.2, 0), (.2, .14), (.24, .15), (.24, .19), (0, .2)], 14, 'steel', 0x5A5C66); [pipe(s, bends([(x, y, -18.0), (x, y, -18.45), (x*.4+.1, y, -18.8), (x*.4+.1, 2.7, -18.95)], .12, 2 if s.q == 1 else 4), r*.9, cc, n=12) for x, y, r, cc in P[:2]]
        for z in (-19.32, -19.08): s.box(-.95, .46, z, .05, 1.88, .035, 'steel', 0x7A7D86, bottom=True)
    s.box(-.96, .5, -19.2, .04, 1.8, .16, 'glow-1.6', 0x3DFF9A, bottom=True)
    s.stand(-.5, 4); s.tube([(-.5, 2.8, 4), (-.56, 2.45, 4), (-.7, 2.1, 4)], .05, 8, 'steel', 0x7A7D86); s.lathe(-.7, 2.1, 4, [(.09, -.08), (.09, .04), (.05, .05)], 10, 'steel', 0x5A5C66, axis=(-1, 0, 0)); handwheel(s, (-.79, 2.1, 4), (1, 0, 0), .3, 'glow-1.5', 0xFF2E88)

def pipe_run(s):
    H = 0x7E7A74
    for i in range(9):
        z = -20+5*i; s.stand(.3, z)
        if s.q == 0: s.box(.3, -.2, z, 1.5, .6, .4, 'concrete', H)
        else:
            s.box(.3, -.2, z, 1.5, .42, .42, 'concrete', k(H, 1.05), ch=.035, taper=.97); s.box(.3, .2, z, 1.36, .16, .2, 'steel', 0x6A6C6E, ch=.012)
            for x, r in ((-.05, .24), (.65, .17)):
                for e in (-1, 1): s.beam((x+e*r*.95, .36, z), (x+e*r*.72, .4+r*.55, z), .1, .025, 'steel', 0x7A7C7E, up=(e, .2, 0))
                s.lathe(x, .4+r, z-.03, [(r+.012, 0), (r+.012, .06)], 14, 'steel', 0x8E9092, axis=(0, 0, 1), cap=False)
        if i % 2 == 0: s.box(-.46, .4, z, .04, .12, .2, 'glow-1.6', 0xFF8A3D, bottom=True); s.box(-.44, .37, z, .06, .18, .26, 'steel', 0x3A3B3E, bottom=True, ch=.01) if s.q else None
    s.base()
    for i in range(8):
        a, b = -20+5*i, -15+5*i; w = 'drape-steel'
        if a == 5: pipe(s, [(-.05, .64, 5), (-.05, .64, 5.8 if s.q else 6.25)], .24, WH, w, 14); pipe(s, [(-.05, .64, 9.2 if s.q else 8.75), (-.05, .64, 10)], .24, WH, w, 14)
        else: pipe(s, [(-.05, .64, a), (-.05, .64, b)], .24, WH, w, 14, flanges=(.5,) if i % 2 == 0 else ())
        n = (1, 3, 5)[s.q]       # the cold line in crinkled foil, banded
        for j in range(n): l = 5/n; s.tube([(.65, .57, a+l*j), (.65, .57, a+l*j+.02), (.65, .57, a+l*(j+.5)), (.65, .57, a+l*(j+1)-.02), (.65, .57, a+l*(j+1))] if s.q else [(.65, .57, a), (.65, .57, b)], [.155, .172, .165, .172, .155] if s.q else .17, 12, 'drape-foil', k(FOIL, 1-.06*(j % 2)), caps=(False, False), wob=.035, key=(i, j))
    # The loop that takes up the cold.
    for z0, zz in ((6.25, 5.8), (8.75, 9.2)) if s.q else (): pass
    s.stand(.3, 7.5); s.tube(bends([(-.05, .64, 5.8), (-.05, .64, 6.25), (-.05, 2.14, 6.25), (-.05, 2.14, 8.75), (-.05, .64, 8.75), (-.05, .64, 9.2)], .34, 4 if s.q == 1 else 7) if s.q else [(-.05, .64, 6.25), (-.05, 2.14, 6.25), (-.05, 2.14, 8.75), (-.05, .64, 8.75)], .24, 14, 'steel', WH, caps=(False, False))
    if s.q:
        for z in (6.25, 8.75): s.lathe(-.05, 1.3, z, [(.24, 0), (.31, 0), (.31, .05), (.31, .05), (.31, .1), (.24, .1)], 14, 'steel', 0xB4B1AA, cap=False)
        for z in (6.9, 8.1): s.beam((-.05, .0, z), (-.05, 1.92, z), .08, .08, 'steel', 0x6A6C6E); s.box(-.05, 1.86, z, .3, .05, .16, 'steel', 0x6A6C6E, bottom=True); s.box(-.05, -.1, z, .3, .14, .3, 'concrete', H, ch=.02)
    s.stand(-.05, 7)
    if s.q: s.lathe(-.05, .0, 7.0, [(.2, 0), (.2, .05), (.09, .07), (.09, .5), (.14, .56), (.14, .72), (.08, .78), (.04, .8), (.04, 1.36)], 12, 'steel', 0x8A8C8E); s.tube([(-.05, .64, 6.55), (-.05, .64, 7.45)], .1, 10, 'steel', WH)
    else: s.beam((-.05, 0, 7), (-.05, 1.39, 7), .08, .08, 'steel', GY)
    handwheel(s, (-.05, 1.4, 7), (0, 1, 0), .3, 'painted-metal', 0xB04434)
    s.stand(.4, -21.5)      # the pump house: a hull of panels on a plinth, its lit door, a unit on the roof, the mast
    s.box(.4, -.2, -21.5, 2.2, .36, 2.4, 'concrete', H, ch=.03)
    if s.q:
        for i in range(4): s.box(-.85-.3*i, -.9, -21.5, .3, .88-.175*i, 1.0, 'concrete', k(H, (1.05, .97, 1.02, .95)[i]), ch=.014)        # steps, where the ground falls from the door
        s.box(1.45, .8, -21.5, .05, .6, .8, 'steel', 0x5A5C60, ch=.01, bottom=True); [s.beam((1.475, .87+.095*i, -21.84), (1.475, .87+.095*i, -21.16), .03, .05, 'steel', 0xB4B1AA, up=(.6, .8, 0)) for i in range(6)]      # the plant's grille, in its back
    if s.q == 0: s.box(-1.3, -.9, -21.5, 1.2, .7, 1.0, 'concrete', H)
    s.box(.4, .16, -21.5, 2.08, 2.14, 2.28, 'hull', WH, ch=.05); s.box(.4, 2.3, -21.5, 2.2, .1, 2.4, 'steel', GY, ch=.03, bottom=True)
    if s.q:
        for z in (-22.6, -20.4):
            for x in (-.6, 1.4): s.box(x, .1, z, .12, 2.24, .12, 'steel', GY, ch=.02)
        s.box(-.665, .14, -21.5, .06, 1.74, .88, 'steel', 0x5A5C60, ch=.02); s.box(.75, 2.4, -22.1, .8, .34, .7, 'steel', 0xB4B1AA, ch=.03); [s.box(.345, 2.46+.06*i, -22.1, .012, .03, .56, 'plain', 0x2A2B30, bottom=True) for i in range(4)]
        s.box(-.66, 1.35, -22.35, .05, .3, .26, 'steel', 0x5A5C60, ch=.012); s.box(-.69, 1.42, -22.35, .012, .1, .14, 'plain', 0x1A2A34, bottom=True); s.tube([(.1, .64, -20.4), (.1, .64, -20.0)], .001, 3, 'plain', 0) if False else None
        pipe(s, [(-.05, .64, -20.38), (-.05, .64, -20.0)], .24, WH, 'steel', 14); pipe(s, [(.65, .57, -20.38), (.65, .57, -20.0)], .17, FOIL, 'steel', 12)
        for i in range(3): s.box(-.72+.0*i, .02+.0*i, -21.5, .1, .1, .9, 'steel', GY, ch=.01) if i == 0 else None
    s.box(-.715, .2, -21.5, .05, 1.6, .7, 'glow-1.2', 0x4AB8FF, bottom=True)
    if s.q: s.box(-.725, 1.0, -21.5, .045, .03, .7, 'steel', 0x5A5C60, bottom=True)
    s.lathe(.9, 2.4, -21.1, [(.09, 0), (.09, .1), (.05, .14), (.03, 3.2)], 9, 'steel', GY); [s.tube([(.9, 4.4, -21.1), (.9+.62*math.cos(a), 2.4, -21.1+.62*math.sin(a))], .006, 3, 'steel', 0x5A5C60, caps=(False, False)) for a in (2.6, 4.2, 5.6)] if s.q else None
    s.lathe(.9, 5.6, -21.1, [(.06, 0), (.08, .03), (.08, .11), (.05, .16)], 9, 'glow-1.8', 0xFF2030)

def rover_tracks(s, left=False):
    """Two ruts pressed into the dust by cleated wheels: a sunk floor crossed by the cleats' chevrons, each a ridge with
    its own slopes, edges heaped up either side, clods and dust thrown out behind. All of it lies to the ground (drape),
    its feet under it."""
    e = -1 if left else 1; RUT, BERM, GR, PALE = 0x774530, 0xA0603F, 0x532C1D, 0xB87450; N = (18, 66, 66)[s.q]; X0, X1 = -2.45, 32.2; g = s.rng('rt'); M = 'drape-dust'
    def fr(x): d = norm((1, 0, e*2*x/70)); return (x, 0, e*x*x/70), (-d[2], 0, d[0]), d
    def at(x, o, y): p, n, d = fr(x); return add(add(p, mul(n, o)), (0, y, 0))
    def fade(x): return min(1, .12+(x-X0)*.7, .12+(X1-x)*.7)       # pressed in and run out at the ends
    s.base()
    for sd in (-1, 1):
        ph = [g.uniform(0, 6) for _ in range(6)]; hb = [[g.uniform(.7, 1.3) for _ in range(N+1)] for _ in 'ab']; wb = [[g.uniform(-.045, .085) for _ in range(N+1)] for _ in 'ab']
        def row(q):
            x = X0+(X1-X0)*q/N; f = fade(x); w = .012*math.sin(x*1.7+ph[0]); a, b = (.8+.3*math.sin(x*2.3+ph[1]))*hb[0][q]*f, (.8+.3*math.sin(x*2.9+ph[2]))*hb[1][q]*f
            if s.q == 0: P = [(-.25, -.02), (-.14, .06*f), (-.1, .012), (.1, .012), (.14, .06*f), (.25, -.02)]
            else: P = [(-.29-wb[0][q], -.035), (-.2-wb[0][q]*.5, .045*a), (-.145, .078*a), (-.104, .012), (.104, .012), (.145, .078*b), (.2+wb[1][q]*.5, .045*b), (.29+wb[1][q], -.035)]
            if q in (0, N): P = [(o*.7, -.02) for o, y in P]       # and sink into it
            return [at(x, sd*.3+o+w, y) for o, y in P]
        C = [BERM, RUT, k(RUT, .9), RUT, BERM] if s.q == 0 else [PALE, k(BERM, 1.08), k(RUT, .92), k(RUT, .86), k(RUT, .92), k(BERM, 1.08), PALE]; C1 = [0x9A5C3E]+C[1:]
        R = [row(q) for q in range(N+1)]
        for q in range(N):
            sh = g.uniform(.95, 1.05)
            for j in range(len(C)): s.face(M, [R[q][j], R[q][j+1], R[q+1][j+1], R[q+1][j]], k(C[j], sh*g.uniform(.97, 1.03)))
        if not s.q: continue
        K = round((X1-X0-.5)/.22)         # the cleats: a ridge in two arms, a dark press behind each
        for q in range(K):
            x = X0+.3+.22*q; w = .012*math.sin(x*1.7+ph[0]); h = .012+.024*min(1, fade(x))*g.uniform(.75, 1.1); cc = k(0x8E5438, g.uniform(.92, 1.08))
            if g.random() < .06: continue        # slipped
            def V(o, u, y): return at(x+u-.09*abs(o)/.1, sd*.3+o+w, y)
            for a, b in ((-.1, 0), (0, .1)):
                s.face(M, [V(a, -.075, .0135), V(b, -.075, .0135), V(b, -.03, .0135), V(a, -.03, .0135)], GR)
                s.face(M, [V(a, -.03, .0135), V(b, -.03, .0135), V(b, -.005, h), V(a, -.005, h)], k(cc, .8)); s.face(M, [V(a, -.005, h), V(b, -.005, h), V(b, .035, h), V(a, .035, h)], cc); s.face(M, [V(a, .035, h), V(b, .035, h), V(b, .06, .012), V(a, .06, .012)], k(cc, .95))
        for q in range(40):         # clods along the edges, dust thrown out behind in low tongues
            x = g.uniform(X0+.4, X1-.4); si = g.choice((-1, 1)); far = g.random()**2; o = sd*.3+si*(.2+.24*far); r = g.uniform(.024, .055)*(1.25-far*.6); a0 = g.uniform(0, 6); cc = k(BERM, g.uniform(.82, 1.12)); m = 5
            B = [at(x+r*1.1*math.cos(a0+2*PI*i/m)*g.uniform(.8, 1.2), o+r*math.sin(a0+2*PI*i/m)*g.uniform(.8, 1.2), -.012) for i in range(m)]; T = at(x+r*.2, o, r*g.uniform(.9, 1.3))
            for i in range(m): s.face(M, [B[i], T, B[(i+1) % m]], cc)
        for q in range(40):         # drifts of it lying out from the heaped edges, feathered into the ground
            x = X0+.7+(X1-X0-1.4)*(q+g.random())/40; si = 1 if q % 2 else -1; L, W = g.uniform(.22, .5), g.uniform(.09, .17); o = sd*.3+si*(.2+W*.45); a0 = g.uniform(0, 1); cc = mix(PALE, BERM, .2+g.random()*.6); m = 7
            B = [at(x+L*math.cos(a)*u, o+W*math.sin(a)*u, -.012) for a, u in ((a0+2*PI*i/m, g.uniform(.65, 1.25)) for i in range(m))]; T = at(x+L*.25, o-si*W*.45, .034)
            for i in range(m): s.face(M, [B[i], T, B[(i+1) % m]], [k(cc, .97), cc, k(cc, .97)])
    s.stand(-1.5, 1.4); s.lathe(-1.5, -.2, 1.4, [(.03, 0), (.026, 1.5)], 8, 'steel', WH); flag(s, -1.5, 1.3, 1.4, .5, .3, 0xD08A38); s.lathe(-1.5, .75, 1.4, [(.031, 0), (.031, .1)], 8, 'plain', 0xB8472E, cap=False)
    if s.q: s.lathe(-1.5, 1.28, 1.4, [(.036, 0), (.036, .03), (0, .045)], 8, 'steel', 0x5A5C60); s.rock(-1.42, .02, 1.33, .1, .08, .12, 'rock-red', 0x8E5238, key='f1', sub_=1, cuts=5); s.rock(-1.6, .02, 1.45, .12, .09, .1, 'rock-red', 0x985A3E, key='f2', sub_=1, cuts=5); s.rock(-1.47, .02, 1.52, .09, .07, .09, 'rock-red', 0x8A4E36, key='f3', sub_=1, cuts=5)

def flag(s, x, y, z, L, h, col):
    """A pennant on a stake, out along +z, ribbed stiff (there's little air to fly it), rippled."""
    n = (1, 6, 12)[s.q]
    def P(t, v): return (x+.035*math.sin(t*7)*t, y-h*(.5*t+(1-t)*v), z+.02+L*t)
    for i in range(n):
        a, b = i/n, (i+1)/n; q = [P(a, 0), P(a, 1), P(b, 1), P(b, 0)] if b < 1 else [P(a, 0), P(a, 1), P(b, .5)]; s.face('canvas', q[::-1], k(col, 1-.07*(i % 2))); s.face('canvas', [add(v, (.006, 0, 0)) for v in q], k(col, .85))
    if s.q: s.tube([(x, y, z), P(1, .5)], .005, 4, 'steel', 0x8E9092)

def sample_cache(s):
    for i in range(5):
        x = -.4+.28*i; s.stand(x, .2); cc = k(WH, (1, .96, 1.02, .98, 1)[i])
        if s.q:         # a cradle of two clips under each tube
            for z in (.05, .35): s.box(x, -.02, z, .1, .045, .035, 'steel', 0x5A5C60, ch=.006)
        pr = [(.034, 0), (.043, .012), (.043, .06), (.036, .065), (.036, .072), (.041, .08), (.041, .33), (.045, .335), (.045, .36), (.04, .365), (.04, .4), (.02, .425), (.02, .44)] if s.q else [(.042, 0), (.042, .44)]
        s.lathe(x, .055, -.02, pr, 12, 'steel', cc, axis=(0, 0, 1), cols=[0x5A5C60, 0x7A7C80, 0x7A7C80, 0x4A4B50, 0x4A4B50]+[cc]*2+[0xC0803A]*2+[0x8E9092]*4 if s.q else None)
        if s.q: s.text('A7K2X9R4T1'[i*2:i*2+2], (x, .0965, .2), (0, 0, 1), (1, 0, 0) if False else (-1, 0, 0), .035, 'plain', 0x2A2B30, w=.05, off=.001)
    s.stand(.9, -.8); s.lathe(.9, -.2, -.8, [(.028, 0), (.024, 1.7)], 8, 'steel', WH); flag(s, .9, 1.5, -.8, .55, .36, 0xD08A38); s.lathe(.9, 0, -.8, [(.09, -.02), (.09, .02), (.03, .04)], 10, 'steel', 0x5A5C60) if s.q else None
    s.stand(-.9, -1.2); g = s.rng('cairn')
    for i, (r, y, h) in enumerate(((.36, -.02, .26), (.29, .2, .22), (.22, .4, .19), (.165, .57, .15), (.1, .7, .11))):
        s.rock(-.93+g.uniform(-.04, .04), y+h*.45, -1.18+g.uniform(-.04, .04), r*1.02, h*.72, r*g.uniform(.95, 1.08), 'rock-red', k(0x9A5C42, g.uniform(.85, 1.12)), key=i, cuts=9, rough=.05, sub_=(0, 2, 3)[s.q] if i < 3 else (0, 1, 2)[s.q])
    if s.q: [s.rock(-.93+.4*math.cos(a), .02, -1.18+.38*math.sin(a), .08, .06, .09, 'rock-red', 0x8E5238, key=('f', a), sub_=1, cuts=5) for a in (.4, 1.9, 3.0, 4.6)]
    s.stand(.5, 1.2); s.lathe(.5, -.1, 1.2, [(.035, 0), (.035, .5)], 8, 'steel', 0x7A7C80)
    if s.q:
        for i in range(3): a = i*2.094+.5; s.tube([(.5, .2, 1.2), (.5+.17*math.cos(a), -.02, 1.2+.17*math.sin(a))], .012, 5, 'steel', 0x7A7C80); s.lathe(.5+.16*math.cos(a), -.01, 1.2+.16*math.sin(a), [(.035, 0), (.035, .012)], 8, 'steel', 0x5A5C60)
        s.lathe(.5, .37, 1.2, [(.05, 0), (.11, .02), (.11, .04)], 8, 'steel', 0x5A5C60); s.lathe(.5, .535, 1.2, [(.1, 0), (.1, .015), (.02, .03)], 8, 'steel', 0x5A5C60)
    s.lathe(.5, .4, 1.2, [(.085, 0), (.1, .03), (.1, .11), (.085, .14)], 8, 'glow-1.6', 0x4AB8FF)

def sign_cluster(s):
    BK, PO = 0x20212A, 0x4A4B58; s.base(); GL = [(-.9, .9), (-.9, 0), (-.9, -.9), (0, .9), (0, 0), (0, -.9), (.9, .9), (.9, 0), (.9, -.9)]
    if s.q == 0: s.box(0, -.3, 0, .22, 7.72, .22, 'steel', PO)
    else:
        s.lathe(0, -.3, 0, [(.13, 0), (.13, 2.9), (.11, 2.95), (.1, 7.72)], 14, 'steel', PO); s.box(0, -.04, 0, .42, .07, .42, 'steel', k(PO, .8), ch=.015); [s.lathe(e*.16, .03, f*.16, [(.024, 0), (.024, .05)], 6, 'steel', 0x8A8D94) for e in (-1, 1) for f in (-1, 1)]
        s.box(0, .7, -.0, .3, .5, .3, 'steel', k(PO, .85), ch=.03, bottom=True); s.box(-.155, .78, 0, .014, .34, .2, 'steel', k(PO, 1.1), bottom=True); s.tube([(.1, 1.2, .1), (.13, 2.0, .1), (.12, 4.0, .1), (.12, 7.3, .06)], .016, 5, 'rubber', 0x17181C)
    def glyph(cx, cy, w, h, z, sd, key):        # the Quarter's own script: a few strokes joined on a grid of nine
        g = s.rng(('gl', key)); pt = lambda i: (cx+sd*GL[i][0]*w/2, cy+GL[i][1]*h/2, z+sd*.012); t = min(w, h)*.09; used = g.choice(((0, 2, 8), (0, 6, 7, 1), (3, 5, 8), (6, 0, 1, 7, 8, 2), (0, 1, 4, 5), (2, 0, 6, 8), (3, 4, 7, 8), (0, 6, 5), (1, 7), (0, 2, 8, 6))); L = [used]+([(4, 5)] if g.random() < .35 else [])+([(1, 7)] if g.random() < .4 else [])
        for ch in L:
            for a, b in zip(ch, ch[1:]):
                p, q = pt(a), pt(b); d = norm(sub(q, p)); u = mul(cross(d, (0, 0, 1)), t); p, q = sub(p, mul(d, t*.8)), add(q, mul(d, t*.8)); f = [sub(p, u), add(p, u), add(q, u), sub(q, u)]; s.face('plain', f if cross(sub(f[1], f[0]), sub(f[2], f[0]))[2]*sd > 0 else f[::-1], 0x14151C)
    for i, (x0, x1, y0, y1, hue, cols, rows) in enumerate(((-.92, -.16, 2.6, 4.72, 0x8B5CFF, 1, 4), (.16, 2.09, 5.06, 5.82, 0xFF8A3D, 5, 1), (-2.16, -.16, 6.12, 6.77, 0x22E4FF, 6, 1))):
        cx, cy, w, h = (x0+x1)/2, (y0+y1)/2, x1-x0, y1-y0; s.box(cx, y0, 0, w, h, .16, 'steel', BK, ch=.02, bottom=True)
        for sd in (-1, 1):
            q = [(cx-w/2+.05, y0+.05, sd*.1), (cx+w/2-.05, y0+.05, sd*.1), (cx+w/2-.05, y1-.05, sd*.1), (cx-w/2+.05, y1-.05, sd*.1)]; s.face('glow-1.5', q if sd > 0 else q[::-1], hue)
            if s.q:
                for yy in (y0+.012, y1-.012): s.box(cx, yy-.02, sd*.095, w, .05, .05, 'steel', k(BK, 1.4), bottom=True)
                for xx in (x0+.02, x1-.02): s.box(xx, y0, sd*.095, .05, h, .05, 'steel', k(BK, 1.4), bottom=True)
                for r in range(rows):
                    for q_ in range(cols): cw, ch = (w-.22)/cols, (h-.2)/rows; glyph(x0+.11+cw*(q_+.5), y0+.1+ch*(r+.5), cw*.62, ch*.66, sd*.1, sd, (i, r, q_))
            else:
                for r in range(rows):
                    for q_ in range(cols): cw, ch = (w-.22)/cols, (h-.2)/rows; X, YY = x0+.11+cw*(q_+.5), y0+.1+ch*(r+.5); f = [(X-cw*.25, YY-ch*.18, sd*.104), (X+cw*.25, YY-ch*.18, sd*.104), (X+cw*.25, YY+ch*.18, sd*.104), (X-cw*.25, YY+ch*.18, sd*.104)]; s.face('plain', f if sd > 0 else f[::-1], 0x14151C)
        if s.q:         # its arms, collars and stay
            sg = 1 if cx > 0 else -1
            for yy in (y0+.16*h, y1-.16*h): s.tube([(0, yy, 0), (sg*.2, yy, 0)], .035, 8, 'steel', PO); s.lathe(0, yy-.05, 0, [(.115, 0), (.15, 0), (.15, .1), (.115, .1)], 14, 'steel', k(PO, .8), cap=False)
            if w > 1: s.tube([(0, min(7.35, y1+.42), 0), (sg*w*.72, y1, 0)], .012, 5, 'steel', 0x8A8D94)
            s.tube([(sg*.11, y0+.3, .06), (sg*.2, y0+.2, .08), (sg*.26, y0+.02, .05), (sg*.34, y0-.05, .0), (sg*.4, y0, 0)], .013, 5, 'rubber', 0x17181C)
    s.lathe(0, 7.42, 0, [(.15, 0), (.15, .1)], 14, 'glow-1.4', 0xFFFFFF)
    if s.q: s.lathe(0, 7.39, 0, [(.12, 0), (.165, .01), (.165, .035)], 14, 'steel', PO)

def vent_stack(s):
    DK, ST = 0x363846, 0x5A5C68; X = .3; n = 22; s.stand(X, 0); H = 3.0
    s.lathe(X, -.3, 0, [(.72, 0), (.72, .36), (.66, .4), (.61, .44), (.6, 1.2), (.575, 2.4), (.56, 3.32)] if s.q else [(.62, 0), (.56, 3.4)], n, 'hull', DK, cap=False)
    for y, r in ((.96, .6), (1.99, .583), (2.89, .568)):
        s.lathe(X, y, 0, [(r, 0), (.638, .012), (.638, .078), (r, .09)], n, 'glow-1.6', 0xFF8A3D, cap=False)
        if s.q: [s.lathe(X, y+d, 0, [(r-.01, 0), (.66, 0), (.66, .035), (r-.01, .035)], n, 'steel', ST, cap=False) for d in (-.036, .091)]
    if s.q:
        for i in range(16): t = 2*PI*i/16; s.lathe(X+.69*math.cos(t), .05, .69*math.sin(t), [(.02, 0), (.02, .05)], 5, 'steel', 0x8A8D94, exact=True)
        # The cowl: louvres round its throat, the hat on its struts.
        s.lathe(X, 3.02, 0, [(.56, 0), (.68, .04), (.68, .09), (.5, .12)], n, 'steel', ST, cap=False)
        for i in range(3): s.lathe(X, 3.14+i*.1, 0, [(.42, .07), (.66, 0), (.66, .012), (.42, .085)], n, 'steel', k(ST, .92+.06*i), cap=False)
        for i in range(6): t = 2*PI*i/6; s.beam((X+.6*math.cos(t), 3.08, .6*math.sin(t)), (X+.6*math.cos(t), 3.5, .6*math.sin(t)), .05, .03, 'steel', k(ST, .8))
        s.lathe(X, 3.1, 0, [(.4, 0), (.4, .4)], n, 'plain', 0x101116, cap=False); s.lathe(X, 3.45, 0, [(.0, .02), (.84, 0), (.85, .02), (.85, .06), (.7, .14), (.4, .3), (.24, .36), (.24, .44), (0, .46)], n, 'steel', ST, cap=False)
        s.box(X-.6, 1.25, .0, .06, .55, .5, 'steel', ST, ch=.02, bottom=True); s.box(X-.632, 1.62, 0, .012, .1, .34, 'plain', 0xC09A3A, bottom=True); [s.box(X-.634, 1.32+.07*i, 0, .01, .025, .34, 'plain', 0x15161C, bottom=True) for i in range(3)]; s.tube([(X-.63, 1.5, .18), (X-.66, 1.5, .2), (X-.66, 1.42, .2)], .01, 5, 'steel', 0x8A8D94)
    else: s.lathe(X, 3.12, 0, [(.56, 0), (.5, .3), (.85, .34), (.85, .42), (.3, .75), (0, .78)], n, 'steel', ST)
    for x, z, r in ((-.7, .9, .16), (-.5, -1.0, .165)):
        s.stand(x, z); d = norm((X-x, 0, -z)); end = add((x, 1.05, z), mul(d, length((X-x, 0, -z))-.5)); s.tube(bends([(x, -.2, z), (x, 1.05, z), end], .26, 4 if s.q == 1 else 7) if s.q else [(x, -.2, z), (x, 1.05, z), end], r, 12, 'steel', 0x6A6474 if z > 0 else 0x46666E)
        if s.q: s.lathe(x, 0, z, [(r, -.03), (r*1.45, -.03), (r*1.45, .03), (r, .03)], 12, 'steel', ST, cap=False); s.lathe(x, .52, z, [(r, 0), (r*1.3, 0), (r*1.3, .035), (r, .035)], 12, 'steel', ST, cap=False); s.lathe(x, .56, z, [(r, 0), (r*1.3, 0), (r*1.3, .035), (r, .035)], 12, 'steel', ST, cap=False); s.lathe(*sub(end, mul(d, .04)), [(r, 0), (r*1.4, 0), (r*1.4, .05), (r, .05)], 12, 'steel', ST, axis=d, cap=False)
    if s.q: handwheel(s, (-.92, .72, .9), (1, 0, 0), .14, 'painted-metal', 0xB04434); s.tube([(-.92, .72, .9), (-.7, .72, .9)], .018, 6, 'steel', 0x8A8D94)
    s.stand(-.9, 0)         # a grating in the ground, light under it
    s.box(-.9, .02, 0, .5, .03, 1.6, 'glow', 0xE7CF54)
    if s.q:
        for e in (-1, 1): s.box(-.9+e*.235, -.05, 0, .05, .115, 1.62, 'steel', ST, ch=.008); s.box(-.9, -.05, e*.79, .5, .115, .05, 'steel', ST, ch=.008)
        for i in range(17): s.box(-.9, .045, -.72+.09*i, .44, .015, .026, 'steel', 0x2A2B34)

def landing_pad(s):
    s.base(); g = s.rng('pad'); C8 = lambda r, i: (r*math.cos(PI/8+PI/4*i), r*math.sin(PI/8+PI/4*i)); PAD = 0x6E665C
    # Sintered slabs: an apron, a bevelled edge, eight wedges in two rings with joints between them.
    for i in range(8):
        a, b = C8(9.6, i), C8(9.6, i+1); c0, d = C8(9.42, i), C8(9.42, i+1); s.face('concrete', [(b[0], -.5, b[1]), (a[0], -.5, a[1]), (a[0], .16, a[1]), (b[0], .16, b[1])], 0x5E5850); s.face('concrete', [(b[0], .16, b[1]), (a[0], .16, a[1]), (c0[0], .25, c0[1]), (d[0], .25, d[1])], 0x8A8276)
        for r0, r1 in (((9.42, 6.6), (6.57, 3.4), (3.37, 0)) if s.q else ((9.42, 0),)):
            m = 2 if s.q and r1 > 3 else 1; A, B = C8(r0, i), C8(r0, i+1); D, E = C8(r1, i), C8(r1, i+1)
            for j in range(m):
                p0, p1 = lerp(A, B, j/m+.004), lerp(A, B, (j+1)/m-.004); q0, q1 = lerp(D, E, j/m+.004), lerp(D, E, (j+1)/m-.004); sc = 0 if r0 > 7 or s.q == 0 else .22 if r0 > 4 else .5; cc = k(PAD, g.uniform(.9, 1.08))
                P = [(p1[0], .25, p1[1]), (p0[0], .25, p0[1]), (q0[0], .25, q0[1]), (q1[0], .25, q1[1])] if r1 else [(p1[0], .25, p1[1]), (p0[0], .25, p0[1]), (0, .25, 0)]
                s.face('concrete', P, [mix(cc, 0x2A2624, sc*.7)]*2+[mix(cc, 0x2A2624, sc if r1 else .75)]*(2 if r1 else 1))
        if s.q: s.face('plain', [(lerp((0, 0), v, f)[0], .243, lerp((0, 0), v, f)[1]) for v, f in ((C8(9.4, i+1), 1), (C8(9.4, i), 1))]+[(0, .243, 0)], 0x3A342E)
    def ringpaint(r0, r1, n, cc, dash=1):
        for i in range(n):
            if i % 2 and dash == 2: continue
            a, b = 2*PI*i/n, 2*PI*(i+1)/n; s.face('concrete', [(r0*math.cos(b), .256, r0*math.sin(b)), (r0*math.cos(a), .256, r0*math.sin(a)), (r1*math.cos(a), .256, r1*math.sin(a)), (r1*math.cos(b), .256, r1*math.sin(b))][::-1], cc)
    ringpaint(7.0, 7.35, 16 if s.q == 0 else 40 if s.q == 1 else 72, 0xC8C0B2); 
    for a in (PI/4, -PI/4):         # the cross, broken over the middle
        for e in (-1, 1):
            u, v = (math.cos(a)*e, math.sin(a)*e), (-math.sin(a)*.35, math.cos(a)*.35); q = [(u[0]*r+v[0]*w, .257, u[1]*r+v[1]*w) for r, w in ((3.6, -1), (3.6, 1), (6.6, 1), (6.6, -1))]; s.face('concrete', q if cross(sub(q[1], q[0]), sub(q[2], q[0]))[1] > 0 else q[::-1], 0xC0B8AA)
    for i in range(8):
        a = PI/4*i; x, z = 9.9*math.cos(a), 9.9*math.sin(a); hue = 0x4AB8FF if i % 2 == 0 else 0xFF8A3D
        s.box(x, -.12, z, .3, .4, .3, 'concrete', 0xA8A094, ch=.03); s.lathe(x, .28, z, [(.13, 0), (.13, .12)], 10, 'steel', SOOT) if s.q else s.box(x, .28, z, .22, .12, .22, 'steel', SOOT); s.lathe(x, .4, z, [(.12, 0), (.14, .03), (.13, .11), (.08, .16)] if s.q else [(.14, 0), (.1, .15)], 10, 'glow-1.8', hue)
        if s.q: [s.tube([(x+.15*math.cos(t), .28, z+.15*math.sin(t)), (x+.15*math.cos(t), .52, z+.15*math.sin(t)), (x-.15*math.cos(t), .52, z-.15*math.sin(t))], .009, 4, 'steel', 0x8E9092) for t in (.7, 2.27)]
    # The hopper.
    with s.at(0, .25, 0):
        n = 16 if s.q else 8
        for i in range(4):
            a = PI/4+PI/2*i; C, S = math.cos(a), math.sin(a); f = (C*2.9, .12, S*2.9)
            s.tube([(C*1.35, 2.15, S*1.35), (C*2.15, 1.1, S*2.15)], .1, 9, 'steel', WH); s.tube([(C*2.1, 1.16, S*2.1), (C*2.86, .16, S*2.86)], .065, 8, 'steel', 0xB8BABC)
            for e in (-1, 1) if s.q else (): b = a+e*.42; s.tube([(1.55*math.cos(b), 1.25, 1.55*math.sin(b)), (C*2.6, .5, S*2.6)], .04, 7, 'steel', WH)
            if s.q or i < 0: s.lathe(C*2.9, 0, S*2.9, [(.34, 0), (.4, .03), (.38, .07), (.12, .1), (.1, .17)] if s.q else [(.4, 0), (.38, .07)], 14, 'steel', 0x6E7072)
            if s.q: s.box(C*1.5, 2.05, S*1.5, .3, .22, .3, 'steel', 0x8E9092, ch=.03, bottom=True)
        # The foil-wrapped tanks' bay: eight crinkled panels between ribs, tank domes bulging.
        g2 = s.rng('foil'); m = (8, 32, 56)[s.q]; L = 2 if s.q == 0 else 5
        W = [[(1.66+(.05*g2.uniform(-1, 1) if 0 < l < L-1 or s.q == 2 else 0)) for _ in range(m)] for l in range(L)]
        def Q(l, i): i %= m; a = 2*PI*i/m; ch = 1/max(abs(math.cos(((a+PI/8) % (PI/4))-PI/8)), .9)*.985; return (W[l][i]*ch*math.cos(a), 1.2+1.0*l/(L-1), W[l][i]*ch*math.sin(a))
        for l in range(L-1):
            for i in range(m): cc = k(FOIL, g2.uniform(.9, 1.08)); q = [Q(l, i+1), Q(l, i), Q(l+1, i), Q(l+1, i+1)]; s.face('foil', q[:3], cc); s.face('foil', [q[0], q[2], q[3]], k(cc, g2.uniform(.94, 1.05)))
        s.lathe(0, 1.14, 0, [(1.0, 0), (1.68, 0), (1.72, .03), (1.72, .1), (1.66, .12)], n, 'steel', 0x8E9092, twist=PI/n, cap=False) if s.q else None; s.lathe(0, 2.15, 0, [(1.66, 0), (1.74, .02), (1.74, .09), (1.6, .12)] if s.q else [(1.74, 0), (1.6, .12)], n, 'steel', 0x8E9092, twist=PI/n, cap=False)
        if s.q: s.lathe(0, 1.12, 0, [(0, 0), (1.05, .02)], n, 'steel', 0x5A5C60, cap=False) if False else s.disc((0, 1.15, 0), (0, -1, 0), 1.7, 16, 0x5A5C60, mat='steel')
        s.lathe(0, 2.24, 0, [(1.62, 0), (1.6, .3), (1.52, .75), (1.36, 1.15), (1.1, 1.46), (.8, 1.6), (.56, 1.62), (.56, 1.7), (.6, 1.72), (.6, 1.78), (0, 1.8)] if s.q else [(1.62, 0), (1.5, .8), (1.1, 1.46), (0, 1.75)], 20 if s.q else 10, 'hull', WH, twist=PI/20 if s.q else 0, cap=False)
        # The engine: its bell, the ribs round it, its gimbal.
        s.lathe(0, .36, 0, [(.72, 0), (.74, .02), (.62, .24), (.46, .5), (.28, .7), (.2, .8), (.24, .9)] if s.q else [(.73, 0), (.46, .5), (.2, .9)], 18, 'steel', 0x5A4E48, cols=[0x3A3430, 0x4A403A, 0x5E5048, 0x74665C, 0x8A8078, 0x8E8A86, 0x8E9092][::1 if s.q else 3], cap=False); s.lathe(0, .37, 0, [(.7, 0), (.58, .24), (.42, .5), (.2, .74)], 18, 'plain', 0x17130F, cap=False) if s.q else None
        if s.q:
            for y, r in ((.62, .6), (.86, .46)): s.ring((0, y, 0), (0, 1, 0), r+.01, .016, 20, 4, 'steel', 0x7A7066)
            for i in range(4):       # thruster quads, on their brackets
                a = PI/2*i+PI/4; C, S = math.cos(a), math.sin(a); p = (C*1.62, 2.75, S*1.62); s.box(*p, .2, .22, .2, 'steel', 0x8E9092, ch=.03, bottom=True); [s.lathe(*add(p, (0, .11, 0)), [(.03, .1), (.07, .2)], 8, 'steel', SOOT, axis=ax, cap=False) for ax in ((-S, 0, C), (S, 0, -C), (0, 1, 0), (0, -1, 0))]
            for i in range(9): y = .1+i*.27; r0 = 1.75; s.tube([(-1.78+(-.55 if y < 1 else -.0)*(1-y), y, -1.05-.17), (-1.78+(-.55 if y < 1 else 0)*(1-y), y, -1.05+.17)], .018, 5, 'steel', 0x8E9092) if False else None
        # The window on its road side, in its frame; the hatch; the whip and the dish.
        s.box(-1.5, 2.7, 0, .06, .5, .7, 'glow', 0x93CEF3, bottom=True)
        if s.q:
            for z in (-.385, .385): s.box(-1.48, 2.62, z, .16, .66, .07, 'steel', 0x6E7072, ch=.02, bottom=True)
            for y in (2.62, 3.21): s.box(-1.48, y, 0, .16, .07, .84, 'steel', 0x6E7072, ch=.02, bottom=True)
            s.box(-1.52, 2.7, 0, .05, .5, .025, 'steel', 0x6E7072, bottom=True)
            with s.at(0, 0, 0, -1.2): s.lathe(-1.5, 2.72, 0, [(.36, 0), (.36, .06), (.3, .09), (0, .1)], 16, 'steel', 0xC8C4BC, axis=(-1, .12, 0)); handwheel(s, (-1.63, 2.735, 0), (1, 0, 0), .14, 'steel', 0xC08A38)
            s.lathe(-.35, 4.02, -.3, [(.03, 0), (.03, .3)], 7, 'steel', 0x8E9092); s.lathe(-.35, 4.3, -.3, [(.02, 0), (.16, .03), (.28, .1), (.36, .2), (.345, .2), (.26, .115), (0, .045)], 14, 'steel', WH, axis=(-.7, .7, -.3), cap=False); s.tube([(-.35, 4.3, -.3), (-.53, 4.49, -.37)], .012, 5, 'steel', 0x8E9092)
        s.lathe(.5, 3.6, .4, [(.05, 0), (.05, .3), (.022, .34), (.012, 1.8)], 7, 'steel', WH)
    s.stand(-11, 7); s.lathe(-11, -.2, 7, [(.11, 0), (.11, .3), (.09, .34), (.055, 5.18)], 10, 'steel', 0xC8C4BC)
    if s.q: s.lathe(-11, -.02, 7, [(.2, 0), (.2, .04), (.12, .05)], 12, 'steel', 0x6E7072); s.box(-10.9, 1.1, 7, .14, .34, .22, 'steel', 0x6E7072, ch=.02, bottom=True); s.lathe(-11, 4.96, 7, [(.05, 0), (.11, .02), (.11, .04)], 10, 'steel', SOOT)
    s.lathe(-11, 5.0, 7, [(.09, 0), (.12, .04), (.12, .15), (.08, .22), (0, .24)], 10, 'glow-2', 0xFF2030)
    s.stand(-7.5, -7.5)
    with s.at(-7.5, 0, -7.5, .7):          # the propellant cart
        for x in (-.55, .55): s.beam((x, .5, -1.3), (x, .5, 1.3), .09, .13, 'steel', 0x7A7C80, ch=.012)
        for z in (-1.25, -.6, 0, .6, 1.25) if s.q else (): s.beam((-.6, .5, z), (.6, .5, z), .08, .1, 'steel', 0x7A7C80)
        s.lathe(0, 1.05, -1.32, [(0, 0), (.22, .03), (.4, .12), (.49, .24), (.515, .36), (.515, 2.28), (.49, 2.4), (.4, 2.52), (.22, 2.61), (0, 2.64)] if s.q else [(0, 0), (.5, .25), (.5, 2.39), (0, 2.64)], 20, 'hull', WH, axis=(0, 0, 1))
        for z in (-.75, .75): s.lathe(0, 1.05, z-.035, [(.52, 0), (.53, .005), (.53, .065), (.52, .07)], 20, 'steel', 0xB07A38, axis=(0, 0, 1), cap=False); s.box(0, .5, z, .8, .3, .09, 'steel', 0x7A7C80) if s.q else None
        for x in (-.7, .7):
            for z in (-.9, .9):
                s.lathe(x-.11, .32, z, [(.18, .02), (.29, 0), (.32, .04), (.32, .18), (.29, .22), (.18, .2)] if s.q else [(.32, 0), (.32, .22)], 16, 'steel', 0x4A4B4F, axis=(1, 0, 0), cap=s.q == 0)
                if s.q: s.lathe(x-.06, .32, z, [(0, 0), (.06, 0), (.19, .05), (.19, .07), (.06, .12), (0, .12)], 12, 'steel', 0x8E9092, axis=(1, 0, 0), cap=False); [s.beam((x-.115, .32+.325*math.sin(t), z+.325*math.cos(t)), (x+.115, .32+.325*math.sin(t), z+.325*math.cos(t)), .02, .02, 'steel', 0x5E6064, up=(0, math.sin(t), math.cos(t))) for t in [2*PI*i/(6 if s.q == 1 else 12) for i in range(6 if s.q == 1 else 12)]]
        if s.q: s.box(0, .82, -1.42, .5, .4, .12, 'steel', 0x6E7072, ch=.02, bottom=True); [s.lathe(e*.14, 1.08, -1.48, [(.055, 0), (.055, .02)], 10, 'plain', 0xE4E0D4, axis=(0, 0, -1)) for e in (-1, 1)]; s.ring((.0, .92, -1.52), (0, 0, 1), .1, .02, 12, 5, 'rubber', 0x26272B); s.tube([(0, .5, 1.3), (0, .3, 1.42)], .03, 6, 'steel', 0x7A7C80)

def weather_station(s):
    ST = 0x8E8A86; s.base()
    for i in range(3):
        a = 2*PI*i/3; s.tube([(.68*math.cos(a), .02, .68*math.sin(a)), (.03*math.cos(a), 1.1, .03*math.sin(a))], .024, 8, 'steel', ST); s.lathe(.68*math.cos(a), -.01, .68*math.sin(a), [(.075, 0), (.075, .02), (.035, .04)], 10, 'steel', 0x5A5C60)
        if s.q: s.tube([(.36*math.cos(a), .53, .36*math.sin(a)), (0, .42, 0)], .012, 5, 'steel', ST)
    s.lathe(0, .4, 0, [(.028, 0), (.03, .6), (.03, 2.4), (.022, 2.45), (.018, 3.4)], 10, 'steel', WH); s.lathe(0, 1.02, 0, [(.05, 0), (.06, .02), (.06, .12), (.04, .15)], 10, 'steel', 0x5A5C60)
    s.tube([(0, 3.5, -.72), (0, 3.5, .72)], .016, 7, 'steel', ST); s.lathe(0, 3.45, 0, [(.035, 0), (.035, .1)], 8, 'steel', 0x5A5C60)
    s.lathe(0, 3.5, -.7, [(.02, 0), (.02, .12), (.032, .13), (.032, .2), (.012, .22)], 9, 'steel', 0x5A5C60)
    for i in range(3):          # the cups
        a = 2*PI*i/3+.3; C, S = math.cos(a), math.sin(a); s.tube([(0, 3.67, -.7), (C*.2, 3.67, -.7+S*.2)], .007, 5, 'steel', ST); t = (-S, 0, C); pr = [(.0, 0), (.032, .008), (.05, .03), (.056, .06), (.05, .06), (.03, .018), (0, .01)] if s.q else [(0, 0), (.055, .06)]
        s.lathe(*add((C*.22, 3.67, -.7+S*.22), mul(t, -.03)), pr, 10, 'steel', 0xC8C4BC, axis=t, cap=False)
    s.lathe(0, 3.5, .7, [(.02, 0), (.02, .1), (.03, .11), (.03, .16)], 8, 'steel', 0x5A5C60); s.tube([(-.22, 3.7, .7), (.3, 3.7, .7)], .009, 6, 'steel', ST); s.lathe(-.22, 3.7, .7, [(.022, 0), (0, .08)], 8, 'steel', 0x5A5C60, axis=(-1, 0, 0))
    v = [(.2, 3.7), (.5, 3.8), (.47, 3.7), (.5, 3.6)]; s.face('steel', [(x, y, .703) for x, y in v][::-1], 0xD08A38); s.face('steel', [(x, y, .697) for x, y in v], 0xB87A30)
    for i in range(8 if s.q else 1):          # the shelter: a stack of louvres
        if s.q: s.lathe(-.15, 1.7+i*.058, 0, [(.13, .03), (.19, 0), (.19, .008), (.13, .042)], 14, 'steel', k(WH, 1-.02*(i % 2)), cap=False)
        else: s.lathe(-.15, 1.7, 0, [(.18, 0), (.18, .5)], 10, 'steel', WH)
    if s.q: s.lathe(-.15, 1.7, 0, [(.125, 0), (.125, .46)], 12, 'plain', 0x4A4B4F, cap=False); s.lathe(-.15, 2.16, 0, [(.2, 0), (.205, .015), (.12, .05), (0, .065)], 14, 'steel', WH); [s.beam((-.15, y, 0), (0, y, 0), .03, .03, 'steel', 0x5A5C60) for y in (1.72, 2.12)]
    s.box(-.37, 1.95, 0, .035, .06, .06, 'glow-2', 0x3DFF9A, bottom=True); s.box(-.345, 1.92, 0, .04, .12, .11, 'steel', 0x5A5C60, bottom=True, ch=.008) if s.q else None
    A, B = (.1, 2.3), (.7, 2.75); L = math.hypot(.6, .45)       # the panel, its cells and frame, tilted to the sun
    with s.at((A[0]+B[0])/2, (A[1]+B[1])/2, 0, roll=math.atan2(.45, .6)):
        s.box(0, -.02, 0, L, .035, .9, 'steel', 0x9A9C9E, bottom=True)
        for i in range(4 if s.q else 1):
            for j in range(5 if s.q else 1): w, h = (L-.05)/(4 if s.q else 1), .85/(5 if s.q else 1); x, z = -(L-.05)/2+w*(i+.5), -.425+h*(j+.5); e = .006 if s.q else 0; s.quad('glass', (x-w/2+e, .0165, z-h/2+e), (x-w/2+e, .0165, z+h/2-e), (x+w/2-e, .0165, z+h/2-e), (x+w/2-e, .0165, z-h/2+e), [0x1A2A52, 0x223566, 0x2C427A, 0x223566])
    s.tube([(0, 2.35, 0), (.36, 2.462, 0)], .018, 6, 'steel', ST); s.tube([(0, 2.05, 0), (.44, 2.505, 0)], .012, 5, 'steel', ST) if s.q else None
    if s.q: s.box(.12, 1.25, 0, .16, .3, .22, 'steel', 0xC8C4BC, ch=.02, bottom=True); s.box(.206, 1.3, 0, .01, .2, .15, 'steel', 0x8E9092, bottom=True); s.tube([(.12, 1.26, .06), (.1, .9, .09), (.05, .3, .09), (.1, .04, .1)], .012, 5, 'drape' if False else 'rubber', 0x26272B)
    s.base(); s.tube([(.1, .03, .1), (.42, .03, .35), (.78, .03, .88), (1.2, .03, 1.2)] if s.q else [(0, .03, 0), (1.2, .03, 1.2)], .015, 5, 'drape', 0x26272B, caps=(False, False))
    s.stand(1.2, 1.2); s.lathe(1.2, -.05, 1.2, [(.2, 0), (.2, .09), (.18, .11), (.16, .2), (.1, .27), (0, .3)], 16, 'steel', WH); [s.lathe(1.2+.205*math.cos(a)*.86, .02, 1.2+.17*math.sin(a), [(.02, 0), (.02, .035)], 6, 'steel', 0x5A5C60) for a in (.5, 2.1, 3.7, 5.3)] if s.q else None

SCENES = {'landing-pad': (landing_pad, {}), 'pipe-rack': (pipe_rack, {}), 'pipe-run': (pipe_run, {}), 'rover-tracks': (rover_tracks, {}), 'rover-tracks-left': (rover_tracks, {'left': True}), 'sample-cache': (sample_cache, {}), 'sign-cluster': (sign_cluster, {}), 'vent-stack': (vent_stack, {}), 'weather-station': (weather_station, {})}
