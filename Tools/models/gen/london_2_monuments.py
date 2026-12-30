"""London's monuments: the Cenotaph, the Monument, Wellington Arch, the Victoria Memorial, the Peace Pagoda."""
from london_2_kit import *
import london_2_statues as st
BRONZE, GILT = 0x2f3a33, 0xd9a93c
WATER = (1, 1, 1)


def cloth(k, x, y, z, w, h, col, side, seed):
    """A flag hanging limp from a leaning pole's head: pleats from the pole outwards along z, `side` which way is out."""
    r = random.Random(seed); n = 5 if k.lod < 2 else 9; m = 3 if k.lod < 2 else 6; top = lambda t: y-.10-t*.55*h*.45; bot = lambda t: y-h*(1-.18*t)-.06*math.sin(t*9+seed)
    pt = lambda i, j: (x+side*(-.055*(y-(top(i/n)+(bot(i/n)-top(i/n))*j/m))+(.07*math.cos(i*PI)*(.4+.6*j/m)+.02*r.random() if i else 0)), top(i/n)+(bot(i/n)-top(i/n))*j/m, z+w*(i/n)*(.9-.25*j/m))
    G = [[pt(i, j) for j in range(m+1)] for i in range(n+1)]
    for i in range(n):
        for j in range(m):
            q = [G[i][j], G[i][j+1], G[i+1][j+1], G[i+1][j]]; c = col((i+.5)/n, (j+.5)/m); ws = [(i+a)/n*(j+b)/m*.22 for a, b in ((0, 0), (0, 1), (1, 1), (1, 0))]
            k.f(q, sh(c, .82+.18*(i % 2)), 'flutter', uv=[(.3+seed*.13, 0, a) for a in ws], ao=False)


def cenotaph(k):
    C = k.col = rgb(0xc8c2b4); k.notes = ['Lutyens\'s empty tomb: its faces battered, the flags of the services hung on its long sides.']
    # Three steps, the base's mouldings, the pylon set back in stages, the tomb chest and its wreath.
    for i, (hx, hz, y0, y1) in enumerate(((2.6, 5.3, -.2, .2), (2.3, 4.95, .2, .5), (2.02, 4.6, .5, .85))): k.prism(rect(-hx, hx, -hz, hz), y0, y1, sh(C, .9+.03*i), 'carved')
    stages = [(1.72, 4.0, .85, 1.95, 'b'), (1.55, 3.45, 2.2, 5.0, ''), (1.47, 3.12, 5.0, 7.7, ''), (1.36, 2.72, 7.85, 9.35, '')]
    def block(hx, hz, y0, y1, bat=.03, col=None): k.loft([[(x, y0, z) for x, z in rect(-hx, hx, -hz, hz)], [(x, y1, z) for x, z in rect(-hx+bat, hx-bat, -hz+bat*1.6, hz-bat*1.6)]], col or C, 'portland')
    block(1.72, 3.86, .85, 1.75); k.run(rect(-1.72, 1.72, -3.86, 3.86), [(0, .85), (.08, .85), (.08, 1.05), (0, 1.12)], C, 'carved')
    k.run(rect(-1.69, 1.69, -3.81, 3.81), [(0, 1.72), (.06, 1.78), (.06, 1.9), (-.02, 1.96), (-.1, 2.08), (-.16, 2.15), (-.2, 2.2)], sh(C, 1.03), 'carved')
    block(1.5, 3.62, 2.15, 5.0); k.run(rect(-1.47, 1.47, -3.57, 3.57), [(0, 4.98), (-.09, 5.06), (-.1, 5.1)], C, 'carved')
    block(1.38, 3.3, 5.05, 7.75); k.run(rect(-1.35, 1.35, -3.25, 3.25), [(0, 7.72), (-.07, 7.82), (-.08, 7.86)], C, 'carved')
    block(1.28, 2.95, 7.8, 9.3, .02); k.cornice(rect(-1.26, 1.26, -2.92, 2.92), 9.25, .42, .24, sh(C, 1.04), 'carved')
    k.prism(rect(-1.16, 1.16, -2.72, 2.72), 9.66, 9.92, C, 'carved')                                    # the tomb chest
    k.loft([[(x, y, z) for x, z in rect(-hx, hx, -hz, hz)] for y, hx, hz in ((9.92, .98, 2.42), (10.04, .92, 2.34), (10.62, .9, 2.32), (10.7, .98, 2.4), (10.82, .98, 2.4), (10.95, .82, 2.22), (11.0, .6, 1.9))], C, 'carved', cap1=True)
    k.courses('portland', .55, 1.25, .05)
    def wreath(x, y, z, r, yaw, tilt=0):
        n = 10 if k.lod == 0 else 24 if k.lod == 1 else 36
        with k.at(x, y, z, yaw):
            A = [(r*math.cos(TAU*i/n), r*math.sin(TAU*i/n)) for i in range(n)]
            for i in range(n):
                a, b = A[i], A[(i+1) % n]; e = .05+.05*(i % 2)
                for q0, q1, d0, d1 in ((1.22, 1.0, 0, 1), (1.0, .78, 1, 0)):
                    k.f([(a[0]*q0, a[1]*q0, -d0*(.09+e*.4)), (a[0]*q1, a[1]*q1, -d1*(.09+e*.4)), (b[0]*q1, b[1]*q1, -d1*(.13-e*.4)), (b[0]*q0, b[1]*q0, -d0*(.13-e*.4))] if not tilt else [(a[0]*q0, d0*.12, a[1]*q0), (a[0]*q1, d1*.12, a[1]*q1), (b[0]*q1, d1*.12, b[1]*q1), (b[0]*q0, d0*.12, b[1]*q0)], sh(C, .93+.1*(i % 2)), 'carved', (0, 1, 0) if tilt else (0, 0, -1))
            if not tilt:
                for g in (-1, 1): k.f([(g*.05, -r*1.0, -.1), (g*.3, -r*1.75, -.05), (g*.12, -r*1.7, -.05)], C, 'carved', (0, 0, -1))
    for yaw, z in ((0, -3.265), (180, 3.265)): wreath(0, 6.75, z, .62, yaw)
    wreath(0, 11.0, 0, .62, 0, 1)
    if k.lod:                                                # the words, as cut lines, and the dates over the wreaths
        for sx in (-1, 1):
            with k.at(sx*1.374, 0, 0, 90*sx): k.words('THE GLORIOUS DEAD', 0, 6.95, 0, .26, sh(C, .42))
    jack = lambda u, v: (.70, .10, .16) if abs(u-.42) < .13 or abs(v-.45) < .09 else (.88, .87, .84) if abs(u-.42) < .24 or abs(v-.45) < .2 or abs((u-.42)-(v-.45)) < .14 else (.05, .12, .32)
    ens = lambda f: lambda u, v: jack(u*2, v*2) if u < .42 and v < .4 else f
    for sx in (-1, 1):
        for i, (z, f) in enumerate(((-2.0, ens((.90, .89, .86)) if sx > 0 else ens((.68, .09, .13))), (-.2, jack), (1.6, ens((.68, .09, .13)) if sx > 0 else ens((.36, .55, .74))))):
            k.bar((sx*1.62, 2.12, z), (sx*1.86, 7.15, z), .035, 5 if k.lod < 2 else 8, 0x8a7a55, 'plain'); k.lathe(sx*1.865, z, [(0, 7.13), (.06, 7.2), (.05, 7.3), (0, 7.42)], 6, GILT, 'plain'); k.box(sx*1.5, sx*1.68, 2.15, 2.4, z-.07, z+.07, 0x6b5f45, 'plain')
            cloth(k, sx*1.855, 7.05, z, .8, 2.6, f, sx, i+3*(sx > 0))
    if k.lod:                                                # poppy wreaths laid on the steps
        for i, (x, z, yaw) in enumerate(((-1.1, -4.25, 0), (0, -4.3, 0), (1.05, -4.22, 0), (-.5, 4.25, 180), (.6, 4.28, 180), (2.05, -.8, 90), (2.05, .7, 90))):
            with k.at(x, .86, z, yaw):
                n = 8 if k.lod == 1 else 14
                for j in range(n):
                    a, b = TAU*j/n, TAU*(j+1)/n; e = lambda q, t, d: (q*math.cos(t), .27+q*math.sin(t)*.93, -d+.13*math.sin(t))
                    k.f([e(.25, a, .03), e(.18, a, .09), e(.18, b, .09), e(.25, b, .03)], sh((.62, .05, .07), .8+.25*(j % 2)), 'plain', (0, .3, -1)); k.f([e(.18, a, .09), e(.10, a, .03), e(.10, b, .03), e(.18, b, .09)], sh((.55, .04, .06), .8+.25*(j % 2)), 'plain', (0, .3, -1))


def monument(k):
    C = k.col = rgb(0xbfb8a6); n = {0: 10, 1: 24, 2: 24}[k.lod]
    k.prism(rect(-4.2, 4.2, -4.2, 4.2), -1, .25, sh(C, .85)); k.prism(rect(-3.95, 3.95, -3.95, 3.95), .25, .6, sh(C, .9))
    b = rect(-3.35, 3.35, -3.35, 3.35); k.run(b, [(.45, .6), (.45, 1.1), (.32, 1.2), (.34, 1.4), (.12, 1.62), (0, 1.7)], C, 'carved')
    for i in range(4):
        with k.at(0, 0, 0, 90*i):                            # each face of the pedestal: a sunk panel, its relief or its inscription
            k.wall((-3.35, -3.35), (3.35, -3.35), 1.7, 9.3, [dict(c=3.35, w=5.0, y=2.7, h=5.6, fill='blind', reveal=.18, trim=.16, proud=.07, dark=sh(C, .97))], C)
            if k.lod:
                if i == 0:
                    for q, (x, y, s, sd) in enumerate(((-1.7, 3.2, 2.5, 1), (-.75, 3.0, 2.9, 2), (.35, 3.1, 3.2, 3), (1.35, 3.0, 2.7, 4), (1.95, 4.4, 1.9, 5), (-1.2, 5.6, 1.9, 6), (.6, 6.0, 1.7, 7))):
                        with k.at(x, y, -3.24, 12*math.sin(q*3), s): st.stand(k, 260 if k.tier == 1 else 1000, sh(C, 1.02), 'carved', r=(-.2, .6+.1*(q % 3), -.12), l=(.22, .9-.12*(q % 4), -.1), seed=q)
                    k.box(-2.4, 2.4, 2.75, 3.05, -3.36, -3.15, C, 'carved'); k.box(-2.4, -1.6, 5.2, 5.5, -3.34, -3.15, C, 'carved')
                else:
                    r = random.Random(i)
                    for y in range(17):
                        x = -2.1; yy = 7.75-y*.28
                        while x < 2.0: w = r.uniform(.2, .62); k.f([(x, yy, -3.175), (x, yy+.13, -3.175), (min(x+w, 2.15), yy+.13, -3.175), (min(x+w, 2.15), yy, -3.175)], sh(C, .66), 'plain', (0, 0, -1), ao=False); x += w+.12
    k.cornice(b, 9.3, 1.25, .72, C, 'carved', dentil=.34); k.prism(rect(-3.05, 3.05, -3.05, 3.05), 10.5, 11.5, C)
    if k.lod:
        for i in range(4):                                   # the City's dragons at the corners, and swags between them
            with k.at(0, 0, 0, 45+90*i):
                with k.at(0, 10.5, -3.75, 0, 2.3): st.dragon(k, 440 if k.tier == 1 else 2000, sh(C, .97))
            with k.at(0, 0, 0, 90*i):
                P = [(-1.6+3.2*j/8, 11.35-.55*(1-(j/4-1)**2), -3.12) for j in range(9)]
                for a, c in zip(P, P[1:]): k.bar(a, c, .16, 6, C, 'carved', caps=False)
    k.lathe(0, 0, [(2.95, 11.5), (2.98, 11.8), (2.6, 12.1), (2.62, 12.45), (2.32, 12.6)], n if k.lod == 0 else 32, C, 'carved')
    m = 24; R = lambda q, y: [(q*(1 if j % 4 in (0, 1) else .93)*math.cos(TAU*j/(m*4)*1), y, q*(1 if j % 4 in (0, 1) else .93)*math.sin(TAU*j/(m*4))) for j in range(m*4)]
    if k.lod == 0: k.lathe(0, 0, [(2.3, 12.6), (1.98, 51.4)], 12, C)
    elif k.lod == 1:
        A = [(TAU*j/(m*2), 1 if j % 2 else .925) for j in range(m*2)]; k.loft([[(q*g*math.cos(a), y, q*g*math.sin(a)) for a, g in A] for q, y in ((2.3, 12.6), (2.25, 25), (2.14, 38), (1.98, 51.4))], C)
    else: k.loft([R(q, y) for q, y in ((2.3, 12.6), (2.27, 20), (2.24, 28), (2.17, 36), (2.08, 44), (1.98, 51.4))], C)
    if k.lod:                                                # the stair's slits, up the shaft
        for i in range(11): a = 2.1*i; y = 15.5+3.25*i; q = 2.3-.32*(y-12.6)/38.8+.012; u = (-math.sin(a), math.cos(a)); k.f([(q*math.cos(a)-u[0]*g*.12, yy, q*math.sin(a)-u[1]*g*.12) for g, yy in ((1, y), (1, y+.9), (-1, y+.9), (-1, y))], 0x17171a, 'plain', (math.cos(a), 0, math.sin(a)), ao=False)
    k.lathe(0, 0, [(1.98, 51.4), (2.1, 51.5), (2.1, 51.65), (1.98, 51.7), (1.98, 52.0), (2.2, 52.15), (2.55, 52.6)], n if k.lod == 0 else 32, C, 'carved')
    k.run(rect(-2.5, 2.5, -2.5, 2.5), [(-1.2, 52.45), (0, 52.6), (.18, 52.75), (.3, 53.05), (.3, 53.2), (-1.5, 53.2)], C, 'carved')
    g = 24 if k.lod == 1 else 40; q = 2.62                    # the viewing gallery's rail and its safety cage
    if k.lod:
        for i in range(4):
            with k.at(0, 0, 0, 90*i):
                for y, t in ((53.35, .04), (54.35, .06), (55.6, .04)): k.beam((-q, y, -q), (q, y, -q), t, t, 0x202224, 'plain', False)
                for j in range(g//2): x = -q+2*q*j/(g//2); k.beam((x, 53.2, -q), (x, 55.6, -q), .035, .035, 0x202224, 'plain', False, (1, 0, 0)); k.beam((x, 55.6, -q), (x*.62, 56.55, -q*.62), .03, .03, 0x202224, 'plain', False, (1, 0, 0))
                k.beam((-q*.62, 56.55, -q*.62), (q*.62, 56.55, -q*.62), .04, .04, 0x202224, 'plain', False)
    k.lathe(0, 0, [(1.35, 53.2), (1.35, 55.9), (1.5, 56.0), (1.52, 56.2), (1.3, 56.35), (1.1, 56.95), (.62, 57.35), (.5, 57.45)], n if k.lod == 0 else 20, C, 'carved')
    k.f([(-.42, 53.2, -1.36), (-.42, 55.2, -1.36), (.42, 55.2, -1.36), (.42, 53.2, -1.36)], 0x201c18, 'plain', (0, 0, -1), ao=False)
    cu = 0xb5862f; k.lathe(0, 0, [(.5, 57.4), (.34, 57.6), (.42, 57.8), (.95, 58.25), (1.05, 58.6), (.9, 58.9), (.98, 59.05)], n if k.lod == 0 else 16, cu, 'gilt')
    r = random.Random(5)                                     # the flaming urn, every tongue gilt
    for i in range(6 if k.lod == 0 else 22 if k.lod == 1 else 60):
        a = i*2.4; q = .92*math.sqrt((i+.5)/(6 if k.lod == 0 else 22 if k.lod == 1 else 60)); h = (2.05-1.35*q)*r.uniform(.8, 1.05); x, z = q*math.cos(a), q*math.sin(a); w = .28 if k.lod < 2 else .2; tw = r.uniform(-.25, .25)
        k.lathe(x, z, [(w*.8, 58.95), (w*1.15, 58.95+h*.3)], 5, (.95, .68, .22), 'glow'); R0 = [(x+w*1.15*math.cos(TAU*j/5+PI/5), 58.95+h*.3, z+w*1.15*math.sin(TAU*j/5+PI/5)) for j in range(5)]; T = (x*1.15+tw, 58.95+h, z*1.15-tw)
        for j in range(5): k.f([R0[j], T, R0[(j+1) % 5]], (.97, .70, .24), 'glow', sub(lerp(R0[j], R0[(j+1) % 5], .5), (x, 58.95+h*.3, z)))
    k.keep(original('the-monument'), {'halo-1.2'})


def wellington(k):
    C = k.col = rgb(0xc3bba9); X, Z = 9.7, 7.0; xs = (4.75, 8.35); zc = Z+1.05
    pl = rect(-X, X, -Z, Z); S = (.96, .96, .96)
    # The body: a great arch right through, piers with pedestalled giant columns before them, an attic over all.
    aw, sp = 6.3, 6.4
    for i in (0, 1):
        with k.at(0, 0, 0, 180*i):
            k.wall((-X, -Z), (X, -Z), 0, 11.0, [dict(c=X, w=aw, y=0, h=sp, head='round', fill='open', reveal=Z, trim=.62, proud=.16, key=.8, sillflush=1)], C, bays=3)
            k.f([(-aw/2, .02, -Z), (-aw/2, .02, 0), (aw/2, .02, 0), (aw/2, .02, -Z)], 0x8d887c, 'portland', (0, 1, 0))
            for g in (-1, 1):                                # imposts, and the winged Victories' spandrels as sunk triangles
                k.box(g*aw/2, g*(aw/2+.8), sp-.4, sp, -Z-.22, -Z, C, 'carved', ''); k.box(g*(aw/2-.12), g*(aw/2+.05), sp-.4, sp, -Z, 0, C, 'carved', '')
                for x in xs: k.column(g*x, -zc, 2.45, 8.55, .56, 'corinthian', flutes=k.lod > 0)
                x0, x1 = xs[0]-1.0, X+.38
                p = [(g*x0, -Z), (g*x0, -zc-.95), (g*x1, -zc-.95), (g*x1, -Z)]; p = p if g > 0 else p[::-1]
                k.run(p, [(.16, 0), (.16, .45), (.04, .62), (0, .65), (0, 2.0), (.1, 2.1), (.16, 2.3), (.16, 2.45), (-.9, 2.45)], C, 'carved', closed=False)
                k.wall((g*6.55-.8*1, -Z-.02), (g*6.55+.8, -Z-.02), 3.6, 8.6, [dict(c=.8, w=1.05, y=4.2, h=2.6, head='round', fill='blind', reveal=.4, trim=.16, proud=.08, sill=.16, dark=sh(C, .86))], C) if k.lod else None
                for x in xs: k.pilaster((-X, -Z), (X, -Z), X+g*x, 2.45, 8.55, 1.0, .2)
                # Its entablature breaks out over each pair.
                e = [(g*x0+g*.05, -Z), (g*x0+g*.05, -zc-.72), (g*x1-g*.05, -zc-.72), (g*x1-g*.05, -Z)]; e = e if g > 0 else e[::-1]
                k.run(e, [(0, 11.0), (0, 11.3), (.06, 11.34), (.06, 11.65), (.14, 11.75), (.02, 11.8), (.02, 12.5)], C, 'carved', closed=False); k.cornice(e, 12.5, .8, .55, C, 'carved', False, dentil=.42, brackets=True)
                k.flat([(g*x0, -Z), (g*x0, -zc-.7), (g*x1, -zc-.7), (g*x1, -Z)], 13.28, sh(C, .9), 'carved'); k.flat([(g*x0, -Z), (g*x0, -zc-.7), (g*x1, -zc-.7), (g*x1, -Z)], 11.0, sh(C, .85), 'carved', True)
            a, b = (-xs[0]+1.0, -Z-.12), (xs[0]-1.0, -Z-.12)
            k.run([a, b], [(-.12, 11.0), (0, 11.0), (0, 11.3), (.06, 11.34), (.06, 11.65), (.14, 11.75), (.02, 11.8), (.02, 12.5)], C, 'carved', closed=False); k.cornice([a, b], 12.5, .8, .5, C, 'carved', False, dentil=.42, brackets=True)
            if k.lod:                                        # the bronze gates, folded back in the arch, and the coffered vault
                for g in (-1, 1):
                    for j in range(9 if k.lod == 1 else 15): z = -Z+.8+2.5*j/(8 if k.lod == 1 else 14); k.beam((g*(aw/2-.32), .1, z), (g*(aw/2-.32), 5.4+(.3 if j % 2 else 0), z), .07, .07, BRONZE, 'bronze', True, (1, 0, 0))
                    for y in (.35, 1.5, 3.4, 5.1): k.beam((g*(aw/2-.32), y, -Z+.7), (g*(aw/2-.32), y, -Z+3.4), .1, .12, BRONZE, 'bronze')
                    for y in (1.0, 4.25):
                        for z in (-Z+1.4, -Z+2.7): k.sphere(g*(aw/2-.32), y, z, .26, 8, BRONZE, 'bronze')
                n = 10 if k.lod == 1 else 16
                for z in [-Z+.35+j*1.33 for j in range(5)]:
                    for j in range(n):
                        t0, t1 = PI*j/n, PI*(j+1)/n; e = lambda q, t, zz: (q*math.cos(t), sp+q*math.sin(t), zz); r0, r1 = aw/2, aw/2-.16
                        k.f([e(r1, t0, z), e(r1, t1, z), e(r1, t1, z+.42), e(r1, t0, z+.42)], C, 'carved', (0, -1, 0) if 0 < j < n-1 else (-math.cos(t0), 0, 0)); k.f([e(r0, t0, z), e(r1, t0, z), e(r1, t1, z), e(r0, t1, z)], C, 'carved', (0, 0, -1)); k.f([e(r0, t0, z+.42), e(r1, t0, z+.42), e(r1, t1, z+.42), e(r0, t1, z+.42)], C, 'carved', (0, 0, 1))
        with k.at(0, 0, 0, 90+180*i):                        # the ends: pilasters, a door and three windows
            k.wall((-Z, -X), (Z, -X), 0, 2.45, [dict(c=Z, w=1.3, y=0, h=2.2, fill='dark', dark=0x20342b, trim=.2, reveal=.3)], C); k.wall((-Z, -X), (Z, -X), 2.45, 11.0, [dict(c=Z+q, w=1.15, y=y, h=h, trim=.2, proud=.1, sill=.16, hood='flat' if h > 2 else None) for q in (-3.1, 0, 3.1) for y, h in ((3.6, 2.5),)], C, bays=3)
            if k.lod: k.wall((-1.2, -X-.01), (1.2, -X-.01), 7.4, 9.8, [dict(c=1.2, w=1.5, y=7.9, h=1.3, trim=.15)], C)
            k.run([(-Z, -X), (Z, -X)], [(.2, 0), (.2, .5), (.06, .65), (.06, 2.2), (.18, 2.3), (.18, 2.45), (0, 2.45)], C, 'carved', closed=False)
            for u in (1.0, 5.4, 8.6, 13.0): k.pilaster((-Z, -X), (Z, -X), u, 2.45, 8.55, 1.0, .3)
            a, b = (-Z, -X), (Z, -X); k.run([a, b], [(0, 11.0), (.34, 11.0), (.34, 11.3), (.4, 11.34), (.4, 11.65), (.46, 11.75), (.36, 11.8), (.36, 12.5)], C, 'carved', closed=False); k.cornice([(-Z-.3, -X-.3), (Z+.3, -X-.3)], 12.5, .8, .62, C, 'carved', False, dentil=.42, brackets=True)
    k.flat(rect(-X, X, -Z, Z), 13.2, sh(C, .85))
    att = rect(-X+.3, X-.3, -Z+.2, Z-.2); k.run(att, [(.18, 13.2), (.18, 13.55), (0, 13.7), (0, 15.6)], C); k.cornice(att, 15.6, .55, .34, C, 'carved'); k.run(att, [(-.2, 16.1), (-.2, 16.5), (-1, 16.5)], C, 'carved'); k.flat(offset(att, -.9), 16.45, 0x8b8a84, 'lead-roof')
    # Peace descending on the chariot of war.
    B = 0x303a35; k.prism(rect(-3.6, 3.6, -4.6, 2.4), 16.4, 17.25, sh(C, .95)); k.cornice(rect(-3.6, 3.6, -4.6, 2.4), 17.15, .22, .12, C, 'carved')
    k.box(-3.3, 3.3, 17.3, 17.55, -4.3, 2.1, B, 'bronze')
    T = {0: 90, 1: 1100, 2: 2600}[k.lod]
    for i, x in enumerate((-2.55, -.88, .88, 2.55)):
        with k.at(x, 17.5, -2.2+.25*(i in (0, 3)), (-9, -3, 4, 10)[i], 2.75): st.horse(k, 'gallop', T, B, 'bronze')
    for g in (-1, 1):                                        # the chariot's wheels and body
        for a in range(8): k.beam((g*1.28, 18.55, 1.0), (g*1.28, 18.55+.88*math.sin(TAU*a/8), 1.0+.88*math.cos(TAU*a/8)), .09, .09, B, 'bronze') if k.lod else None
        n = 12 if k.lod < 2 else 20
        for a in range(n): t0, t1 = TAU*a/n, TAU*(a+1)/n; k.beam((g*1.28, 18.55+.95*math.sin(t0), 1.0+.95*math.cos(t0)), (g*1.28, 18.55+.95*math.sin(t1), 1.0+.95*math.cos(t1)), .16, .16, B, 'bronze', False, (1, 0, 0))
    k.loft([[(x*1.0, y, z) for x, z in arc(0, .75, 1.12*q, 180, 360, 8)+[(1.12*q, 1.9), (-1.12*q, 1.9)]] for y, q in ((18.2, .92), (19.0, 1.0), (19.75, 1.1))], B, 'bronze', cap0=True); k.beam((0, 18.6, -.4), (0, 18.9, -3.0), .16, .16, B, 'bronze')
    if k.lod:
        for i, (x, z, s, a) in enumerate(((.35, .55, 1.7, -8),)):
            with k.at(x, 18.7, z, a, s): st.stand(k, T//2, B, 'bronze', r=(-.24, .66, -.26), l=(.22, .62, -.28), robe=False)
    with k.at(-.1, 19.6, 1.05, 0, 3.9): st.stand(k, int(T*1.3), B, 'bronze', r=(-.30, 1.12, -.10), l=(.34, .74, -.14), wings=1.15, wingpose='out', seed=2)
    n = 12
    for a in range(n if k.lod else 0): t0, t1 = TAU*a/n, TAU*(a+1)/n; k.beam((-1.27+.32*math.cos(t0), 24.25+.32*math.sin(t0), .62), (-1.27+.32*math.cos(t1), 24.25+.32*math.sin(t1), .62), .11, .11, B, 'bronze', False)


def victoria(k):
    M = k.col = rgb(0xd3cec2); G = GILT; n = {0: 24, 1: 48, 2: 72}[k.lod]; T = {0: 60, 1: 620, 2: 440}[k.tier]; r = random.Random(1)
    big = lambda full, fine: fine if k.tier == 2 else int(full)   # .hi: the great figures in detail, the small ones by their normals
    k.lathe(0, 0, [(16, -1), (16, .42), (15.9, .5), (15.55, .5), (15.5, .42)], n, sh(M, .9), 'carved')
    # The beds: a ring of clipped green edging and scarlet flowers, planted in humps.
    R = [15.5, 15.1, 14.6, 14.0, 13.4, 12.8, 12.35, 12.0] if k.lod else [15.5, 15.0, 12.5, 12.0]; H = [[(q*math.cos(TAU*i/(n*2)), (.42 if a in (0, len(R)-1) else .62+(.16 if 1 < a < len(R)-2 or k.lod == 0 else 0)+r.uniform(-.09, .09)*(k.lod > 0)), q*math.sin(TAU*i/(n*2))) for i in range(n*2)] for a, q in enumerate(R)]
    for a in range(len(R)-1):
        for i in range(n*2):
            red = 0 < a < len(R)-2 and (k.lod == 0 or a not in (1,) or r.random() < .4); c = sh((.60, .07, .08), r.uniform(.82, 1.1)) if red and r.random() > .05 else sh((.20, .33, .12), r.uniform(.7, 1.2)); j = (i+1) % (n*2)
            for t in ([H[a][i], H[a][j], H[a+1][j]], [H[a][i], H[a+1][j], H[a+1][i]]): k.f(t, c, 'beds', (0, 1, 0))
    k.lathe(0, 0, [(12.05, 0), (12.05, .8), (11.95, .9), (11.7, .95), (11.6, .9)], n, M, 'carved')
    # The podium: curved walls with bronze-green reliefs, steps to the Mall and the Palace, a basin on either hand.
    k.flat(ring(0, 0, 11.7, 11.7, n), .9, sh(M, .93)); 
    for g in (0, 1):
        with k.at(0, 0, 0, 180*g):
            for i in range(8 if k.lod else 3):
                m = 8 if k.lod else 3; y0, y1 = .9+2.1*i/m, .9+2.1*(i+1)/m; z = -11.2+3.2*i/m; k.f([(-4.4, y0, z), (-4.4, y1, z), (4.4, y1, z), (4.4, y0, z)], M, 'carved'); k.f([(-4.4, y1, z), (-4.4, y1, z+3.2/m), (4.4, y1, z+3.2/m), (4.4, y1, z)], M, 'carved', (0, 1, 0))
            for s_ in (-1, 1):
                k.prism(rect(min(s_*4.4, s_*5.6), max(s_*4.4, s_*5.6), -10.9, -7.2), .9, 3.0, M, 'carved'); k.run(rect(min(s_*4.4, s_*5.6), max(s_*4.4, s_*5.6), -10.9, -7.2), [(0, 2.9), (.14, 3.0), (.14, 3.2), (-.6, 3.2)], M, 'carved')
                if k.lod:                                    # the bronze groups with their lions
                    with k.at(s_*5.0, 3.2, -9.3, 0, 2.3): st.lion(k, T, 0x3a4a40, 'bronze')
                    with k.at(s_*5.95, 3.0, -8.6, s_*20, 3.0): st.stand(k, T, 0x3a4a40, 'bronze', r=(-.26, .7, -.2), l=(.25, .95, -.1), seed=int(5+s_))
        with k.at(0, 0, 0, 90+180*g):                        # the basin: a curved wall, water, the ship's prow over it
            A = arc(0, -7.0, 4.6, 200, 340, n//3); A = [(x, z) for x, z in A]; k.run(A, [(0, .9), (.12, 1.0), (0, 1.15), (0, 2.25), (.16, 2.35), (.22, 2.55), (.18, 2.7), (-.25, 2.7), (-.25, 2.2)], M, 'carved', closed=False)
            c = (0, 2.45, -7.0)
            W = offset(A, -.2, False)
            for a, b in zip(W, W[1:]): k.f([(0, 2.45, -7.3), (a[0], 2.45, a[1]), (b[0], 2.45, b[1])], WATER, 'water', (0, 1, 0), ao=False)
            if k.lod:
                with k.at(0, 2.5, -7.6, 0): k.loft([[(0, 1.4, -2.4), (.1, 1.4, -2.3), (.1, .2, -1.6), (-.1, .2, -1.6), (-.1, 1.4, -2.3)], [(0, 1.3, -1.2), (.75, 1.3, -.9), (.45, .0, -.5), (-.45, .0, -.5), (-.75, 1.3, -.9)], [(0, 1.5, .6), (1.1, 1.5, .6), (.8, 0, .6), (-.8, 0, .6), (-1.1, 1.5, .6)]], M, 'carved', cap0=True); 
                with k.at(0, 3.6, -9.3, 0, 2.3): st.stand(k, T, M, r=(-.3, .95, -.1), l=(.3, .95, -.1), wings=.9, wingpose='out', seed=8)
                for x in (-2.6, 2.6):
                    with k.at(x, 2.5, -9.6, x*8, 1.9): st.group(k, 2 if x > 0 else 3, T, M)
    up = ring(0, 0, 8.1, 8.1, n); k.run(up, [(0, .9), (0, 2.7), (.18, 2.8), (.18, 3.0), (-1, 3.0)], M); k.flat(offset(up, -.9), 3.0, sh(M, .95))
    k.lathe(0, 0, [(6.6, 3.0), (6.6, 3.25), (6.2, 3.25), (6.2, 3.5), (5.8, 3.5), (5.8, 3.75)], n, M, 'carved', cap=True)
    # The pylon, its four faces with their statues.
    q = 2.35; P = [(-q, -q-.9), (q, -q-.9), (q, -q), (q+.9, -q), (q+.9, q), (q, q), (q, q+.9), (-q, q+.9), (-q, q), (-q-.9, q), (-q-.9, -q), (-q, -q)]
    k.run(P, [(.55, 3.75), (.55, 4.4), (.35, 4.6), (.4, 4.9), (.1, 5.2), (0, 5.25), (0, 12.4)], M); k.cornice(P, 12.4, 1.0, .5, M, 'carved', dentil=.36); k.flat(P, 13.35, M)
    P2 = rect(-2.5, 2.5, -2.5, 2.5); k.loft([[(x*s, y, z*s) for x, z in rect(-1, 1, -1, 1)] for y, s in ((13.35, 2.6), (13.7, 2.55), (13.9, 2.2), (14.9, 1.95), (15.05, 2.1), (15.25, 2.1))], M, 'carved', cap1=True)
    k.lathe(0, 0, [(1.5, 15.2), (1.5, 15.45), (1.25, 15.6), (1.2, 16.6), (1.4, 16.7), (1.4, 16.9), (0, 16.95)], 8 if k.lod == 0 else 20, M, 'carved')
    for i in range(4):
        with k.at(0, 0, 0, 90*i):
            with k.at(0, 0, 0, 0):
                k.wall((-q, -q-.91), (q, -q-.91), 5.3, 12.3, [dict(c=q, w=3.1, y=5.9, h=3.9, head='round', fill='blind', reveal=1.0, trim=.3, proud=.14, key=.42, dark=sh(M, .9))], M, 'carved')
            k.box(-1.5, 1.5, 3.75, 5.9, -q-2.5, -q-.9, M, 'carved'); k.run(rect(-1.5, 1.5, -q-2.5, -q-.9), [(.12, 5.65), (.2, 5.75), (.2, 5.95), (-.5, 5.95)], M, 'carved'); k.run(rect(-1.5, 1.5, -q-2.5, -q-.9), [(.3, 3.75), (.3, 4.1), (0, 4.3)], M, 'carved')
            if i == 0:                                       # the Queen on her throne, facing the Mall
                k.box(-1.35, 1.35, 5.95, 7.9, -q-1.0, -q-.5, M, 'carved')
                with k.at(0, 5.95, -q-1.35, 0, 4.7): st.seated(k, big(T*1.8, 2150), sh(M, 1.05))
                k.box(-1.15, -.9, 5.95, 8.3, -q-2.0, -q-.8, M, 'carved'); k.box(.9, 1.15, 5.95, 8.3, -q-2.0, -q-.8, M, 'carved')
            elif i == 2:
                with k.at(0, 5.95, -q-1.6, 0, 3.6): st.group(k, 5, big(T*1.6, 1850), M)
            else:
                with k.at(0, 5.95, -q-1.6, 0, 4.0): st.stand(k, big(T*1.4, 1300), M, r=(-.3, .85, -.12), l=(.2, .62, -.2), wings=1.1, seed=i)
            if k.lod:
                for g in (-1, 1): k.column(g*(q+.0), -q-.95, 5.25, 7.1, .3, 'ionic', flutes=False)
            with k.at(0, 0, 0, 45):
                if k.lod: k.lathe(0, -3.35, [(.45, 13.35), (.45, 13.5), (.2, 13.65), (.5, 14.1), (.42, 14.4), (.5, 14.5), (.1, 14.9), (0, 15.0)], 10, M, 'carved')
    for x, s_ in ((-1.25, 1), (1.25, 2)):                    # Courage and Constancy, and Victory on her globe, all gilt
        with k.at(x, 15.25, -.6, -x*18, 2.1): st.seated(k, T, G, 'gilt')
    k.sphere(0, 17.35, 0, .72, 8 if k.lod == 0 else 16, G, 'gilt')
    with k.at(0, 17.95, 0, 0, 4.25): st.stand(k, big(T*1.8, 2350), G, 'gilt', r=(-.12, 1.16, -.08), l=(.34, .70, -.10), wings=1.12, seed=3)
    k.keep(original('victoria-memorial'), {'halo'})


def pagoda(k):
    S = k.col = rgb(0xb9b2a2); W = 0x4a3021; CR = 0xd8cfb8; RF = 0x56625a; n = {0: 1, 1: 6, 2: 10}[k.lod]
    k.prism(rect(-19.15, 19.15, -19.15, 19.15), -.4, .25, sh(S, .92))
    def terrace(h, y0, y1, st_):                             # a square terrace, a broad stair up the middle of each side
        k.run(rect(-h, h, -h, h), [(.12, y0), (.12, y0+.25), (0, y0+.35), (0, y1-.3), (.14, y1-.2), (.14, y1), (-1, y1)], S); k.flat(rect(-h+.9, h-.9, -h+.9, h-.9), y1, sh(S, .97))
        for i in range(4):
            with k.at(0, 0, 0, 90*i):
                m = max(1, round((y1-y0)/.17)) if k.lod else 2; d = .32*round((y1-y0)/.17)
                for j in range(m): a, b = y0+(y1-y0)*j/m, y0+(y1-y0)*(j+1)/m; z = -h-.14-d+d*j/m; k.f([(-3, a, z), (-3, b, z), (3, b, z), (3, a, z)], S, 'carved'); k.f([(-3, b, z), (-3, b, z+d/m), (3, b, z+d/m), (3, b, z)], S, 'carved', (0, 1, 0))
                for g in (-1, 1): k.f([(g*3, y0, -h-.14-d), (g*3, y1, -h-.14), (g*3, y0, -h-.14)], S, 'portland', (g, 0, 0)); k.box(g*3, g*3.35, y0, y1+.25, -h-.14-d-.1, -h, S, 'carved') if k.lod == 0 else k.loft([[(g*3, y0, z0), (g*3.35, y0, z0), (g*3.35, y0+a, z0), (g*3, y0+a, z0)] for z0, a in ((-h-.24-d, .35), (-h-.14, y1-y0+.35))], S, 'carved', True, True)
    terrace(14.6, .25, 1.5, 0); terrace(11.6, 1.5, 2.9, 0)
    for i in range(4):                                       # a white rail round the upper terrace, open at the stairs
        with k.at(0, 0, 0, 90*i):
            for g in (-1, 1):
                a, b = (3.4*g, -11.45), (11.45*g, -11.45); m = 6 if k.lod else 1
                for j in range(m+1): x = a[0]+(b[0]-a[0])*j/m; k.box(x-.11, x+.11, 2.9, 4.05, -11.56, -11.34, CR, 'carved')
                for y, t in ((3.85, .12), (3.35, .07)): k.box(min(a[0], b[0]), max(a[0], b[0]), y, y+t, -11.51, -11.39, CR, 'carved', '')
    def roof(y, half, rise, top, ov, tier):                  # an eaves-turned roof: tiles, a fascia, rafters under, hip ridges
        m = max(2, n*2); g = max(2, n); 
        def pt(u, v):                                        # u -1..1 along, v 0 eave .. 1 top
            q = half+(top-half)*v; lift = ov*abs(u)**3*(1-v)**2; yy = y+rise*(v**1.55)+lift; return (u*q*(1+.035*abs(u)**4*(1-v)), yy, -q*(1+.035*abs(u)**4*(1-v)))
        for i in range(4):
            with k.at(0, 0, 0, 90*i):
                for a in range(m):
                    for b in range(g):
                        u0, u1, v0, v1 = -1+2*a/m, -1+2*(a+1)/m, b/g, (b+1)/g; k.f([pt(u0, v0), pt(u1, v0), pt(u1, v1)], RF, 'tiles', (0, 1, 0)); k.f([pt(u0, v0), pt(u1, v1), pt(u0, v1)], RF, 'tiles', (0, 1, 0))
                    e0, e1 = pt(-1+2*a/m, 0), pt(-1+2*(a+1)/m, 0); d = lambda p, h, t=0: (p[0]*(1-t), p[1]-h, p[2]*(1-t))
                    k.f([d(e0, .16), e0, e1, d(e1, .16)], sh(RF, .8), 'tiles', (0, 0, -1)); k.f([d(e0, .42, .02), d(e0, .16, .02), d(e1, .16, .02), d(e1, .42, .02)], W, 'timber', (0, 0, -1)); k.f([d(e0, .16), d(e0, .16, .02), d(e1, .16, .02), d(e1, .16)], W, 'timber', (0, -1, 0))
                    k.f([d(e0, .42, .02), d(e1, .42, .02), (e1[0]*top/half, y+.05, -top), (e0[0]*top/half, y+.05, -top)], CR, 'plaster', (0, -1, 0))
                if k.lod:
                    N = int(half*2/(.62 if k.lod == 1 else .45))
                    for j in range(N):                       # rafters, their ends painted white
                        u = -1+2*(j+.5)/N; e = pt(u, 0); a, b = (e[0]*.975, e[1]-.52, e[2]*.975), (e[0]*top*1.05/half, y-.12, -top*1.05); k.beam(b, a, .13, .17, W, 'timber', False); q = sub(a, b); q = unit(q); k.f([add(a, (sx*.065, sy*.085, -.005)) for sx, sy in ((-1, -1), (-1, 1), (1, 1), (1, -1))], CR, 'plain', (0, 0, -1), ao=False)
                    for j in range(int(half*2/(1.0 if k.lod == 1 else .5))):    # rolls of tile down the slope
                        c = int(half*2/(1.0 if k.lod == 1 else .5)); u = -1+2*(j+.5)/c; P = [add(pt(u, v/3), (0, .05, 0)) for v in range(4)]
                        for p, q in zip(P, P[1:]): k.f([add(p, (-.09, 0, 0)), add(p, (0, .08, 0)), add(q, (0, .08, 0)), add(q, (-.09, 0, 0))], RF, 'tiles', (-1, 1, 0)); k.f([add(p, (.09, 0, 0)), add(p, (0, .08, 0)), add(q, (0, .08, 0)), add(q, (.09, 0, 0))], RF, 'tiles', (1, 1, 0))
                P = [pt(1, v/g) for v in range(g+1)]
                for p, q in zip(P, P[1:]): k.beam(add(p, (0, .1, 0)), add(q, (0, .1, 0)), .34, .34, sh(RF, .85), 'tiles')
                e = P[0]; k.bar(add(e, (0, .1, 0)), add(e, (.32, .75, -.32)), .17, 5, sh(RF, .8), 'tiles', .05)
                b = (e[0]*.97, e[1]-.25, e[2]*.97); k.bar(b, add(b, (0, -.4, 0)), .025, 4, GILT, 'gilt'); k.lathe(b[0], b[2], [(.3, b[1]-1.05), (.24, b[1]-.75), (.2, b[1]-.48), (.06, b[1]-.38)], 5 if k.lod == 0 else 10, GILT, 'gilt')
    # The lower storey: a cream core with a gilded Buddha in a niche on each side, timber posts round it.
    hc = 6.1
    for i in range(4):
        with k.at(0, 0, 0, 90*i):
            k.wall((-hc, -hc), (hc, -hc), 2.9, 10.2, [dict(c=hc, w=3.5, y=4.0, h=2.7, head='round', fill='blind', fmat='plain', dark=0x8c2f22, reveal=1.1, trim=.34, proud=.14, tcol=rgb(GILT), tmat='gilt')], CR, 'plaster', rcol=rgb(0xc9b98f))
            k.box(-2.3, 2.3, 2.9, 4.0, -hc-.6, -hc, S, 'carved'); k.run([(-hc, -hc), (hc, -hc)], [(.16, 2.9), (.16, 3.35), (0, 3.45)], S, 'carved', closed=False)
            if i % 2 == 0 or True:
                with k.at(0, 4.0, -hc+.35, 0, 3.05 if i % 2 == 0 else 3.7): (st.buddha if i % 2 == 0 else st.stand)(k, {0: 60, 1: 900, 2: 2600}[k.lod], GILT, 'gilt')
            if k.lod:                                        # its halo
                hy = 7.35 if i % 2 else 6.45
                for j in range(16): a, b = TAU*j/16, TAU*(j+1)/16; k.f([(0, hy, -hc+1.02), (.8*math.cos(a), hy+.8*math.sin(a), -hc+1.02), (.8*math.cos(b), hy+.8*math.sin(b), -hc+1.02)], sh(GILT, .85+.15*(j % 2)), 'gilt', (0, 0, -1), ao=False)
            for x in (-5.0, 5.0): k.box(x-.14, x+.14, 3.45, 10.0, -hc-.1, -hc, W, 'timber')
            for y in (8.9, 9.8): k.box(-hc, hc, y, y+.3, -hc-.12, -hc, W, 'timber', '')
            for j in range(8): x = -9.45+18.9*j/8; k.lathe(x, -9.45, [(.42, 2.9), (.42, 3.12), (.3, 3.2), (.29, 9.7)], 6 if k.lod == 0 else 10 if k.lod == 1 else 16, W, 'timber'); k.box(x-.42, x+.42, 9.7, 9.95, -9.87, -9.03, W, 'timber', 't'); k.box(x-.75, x+.75, 9.95, 10.2, -9.6, -9.3, W, 'timber', 't')
            k.box(-9.8, 9.8, 10.2, 10.6, -9.63, -9.27, W, 'timber', ''); k.box(-9.6, 9.6, 8.8, 9.05, -9.53, -9.37, W, 'timber', '')
    roof(10.9, 11.7, 3.2, 4.9, .95, 0)
    # The upper storey, its gallery and the second roof, then the gilt finial with its nine rings.
    k.box(-5.3, 5.3, 13.6, 14.3, -5.3, 5.3, CR, 'plaster'); k.run(rect(-5.3, 5.3, -5.3, 5.3), [(0, 14.2), (.2, 14.3), (.2, 14.5), (-1.5, 14.5)], W, 'timber')
    for i in range(4):
        with k.at(0, 0, 0, 90*i):
            for j in range(6): x = -5.3+10.6*j/6; k.box(x-.08, x+.08, 14.5, 15.45, -5.38, -5.22, W, 'timber')
            for y in (14.9, 15.35): k.box(-5.4, 5.4, y, y+.1, -5.35, -5.25, W, 'timber', '')
            k.wall((-4.1, -4.1), (4.1, -4.1), 14.4, 18.6, [dict(c=x, w=1.25, y=15.3, h=1.75, fill='blind', fmat='gilt', dark=rgb(GILT), reveal=.15, trim=.14, tcol=rgb(W), tmat='timber') for x in (1.6, 4.1, 6.6)], CR, 'plaster')
            for x in (-4.1, -1.35, 1.35): k.box(x-.17, x+.17, 14.4, 18.4, -4.27, -3.93, W, 'timber')
            k.box(-4.3, 4.3, 17.7, 18.0, -4.25, -4.05, W, 'timber', ''); k.box(-4.6, 4.6, 18.4, 18.7, -4.5, -4.2, W, 'timber', '')
    roof(18.8, 7.6, 3.0, 1.35, .75, 1)
    m = 8 if k.lod == 0 else 16 if k.lod == 1 else 24; k.box(-1.45, 1.45, 21.5, 22.2, -1.45, 1.45, S, 'carved')
    k.lathe(0, 0, [(1.3, 22.2), (1.35, 22.5), (.95, 22.75), (.98, 23.1), (.62, 23.5), (.3, 23.7), (.2, 24.0)], m, GILT, 'gilt'); k.lathe(0, 0, [(.13, 23.9), (.1, 32.2)], 6, GILT, 'gilt')
    for i in range(9):
        q, y = 1.0-.075*i, 24.3+.68*i; k.lathe(0, 0, [(.12, y), (q*.93, y+.06), (q, y+.14), (q*.93, y+.22), (.12, y+.28)] if k.lod else [(.1, y), (q, y+.14), (.1, y+.28)], m, GILT, 'gilt')
    k.lathe(0, 0, [(.1, 30.6), (.42, 31.2), (.1, 31.9), (.3, 32.25), (.34, 32.6), (.0, 33.4)], m, GILT, 'gilt')
    k.keep(original('peace-pagoda'), {'halo'})


GR, PL, BZ = (.60, .585, .555), (.80, .775, .72), 0x3a463f


def pedestal(k, w, h, col, sides=4):
    """A street statue's pedestal: two steps, a moulded foot, a tapering die and its cornice, `h` high."""
    k.prism(rect(-w*.95, w*.95, -w*.95, w*.95), -.4, .16, GR, 'carved'); k.prism(rect(-w*.75, w*.75, -w*.75, w*.75), .16, .34, GR, 'carved')
    k.loft([[(a, y, b) for a, b in rect(-q, q, -q, q)] for y, q in ((.34, w*.62), (.5, w*.6), (.62, w*.5), (h-.34, w*.46), (h-.24, w*.56), (h-.08, w*.58), (h, w*.54))], col, 'carved', cap1=True)
    k.f([(-w*.26, .95, -w*.495), (-w*.26, h-.6, -w*.485), (w*.26, h-.6, -w*.485), (w*.26, .95, -w*.495)], sh(col, .72), 'carved', (0, 0, -1))


def statue(k):
    """A bronze of a statesman on a stone pedestal: one hand on his lapel, a paper in the other."""
    pedestal(k, 1.25, 2.5, PL)
    with k.at(0, 2.5, 0, 0, 2.5): st.stand(k, (24, 900)[min(k.lod, 1)], BZ, 'bronze', r=(-.06, .72, -.13), l=(.21, .50, -.08), robe=False, seed=7)


def statue2(k):
    """A bronze in a long gown on a granite pedestal, an arm out to the street."""
    pedestal(k, 1.3, 2.1, sh(GR, .95))
    with k.at(0, 2.1, 0, 0, 2.6): st.stand(k, (24, 900)[min(k.lod, 1)], BZ, 'bronze', r=(-.27, .70, -.22), l=(.17, .56, -.12), seed=12)


def obelisk(k):
    """A memorial: a stone obelisk on a stepped base."""
    k.prism(rect(-1.45, 1.45, -1.45, 1.45), -.4, .18, GR, 'carved'); k.prism(rect(-1.1, 1.1, -1.1, 1.1), .18, .4, GR, 'carved')
    k.loft([[(a, y, b) for a, b in rect(-q, q, -q, q)] for y, q in ((.4, .82), (.6, .8), (.72, .68), (1.5, .66), (1.62, .8), (1.78, .8), (1.84, .52), (6.0, .33), (6.6, .01))], PL, 'carved')
    k.f([(-.45, .85, -.7), (-.45, 1.4, -.7), (.45, 1.4, -.7), (.45, .85, -.7)], BZ, 'carved', (0, 0, -1))


def bust(k):
    """A bronze bust on a tapering granite post."""
    k.prism(rect(-.42, .42, -.42, .42), -.4, .12, GR, 'carved')
    k.loft([[(a, y, b) for a, b in rect(-q, q, -q*.8, q*.8)] for y, q in ((.12, .3), (.2, .26), (1.38, .23), (1.44, .29), (1.52, .29))], sh(GR, .9), 'carved', cap1=True)
    with k.at(0, 1.52, 0, 0, 1.6): st.bust(k, (24, 420)[min(k.lod, 1)], BZ)


def sculpture(k):
    """A sculpture at the pavement's edge: a seated bronze on a low granite block."""
    k.prism(rect(-.8, .8, -.75, .75), -.4, .42, GR, 'carved')
    k.box(-.36, .36, .42, 1.05, -.2, .42, sh(GR, .85), 'carved')
    with k.at(0, .42, .0, 0, 1.75): st.seated(k, (24, 900)[min(k.lod, 1)], BZ, 'bronze')


NEAR = {'lods': (1,)}                                        # drawn beside the road only
ALL = {'street-statue': (statue, 'A street statue', NEAR), 'street-statue-2': (statue2, 'A street statue', NEAR), 'street-obelisk': (obelisk, 'A street memorial', NEAR), 'street-bust': (bust, 'A street bust', NEAR), 'street-sculpture': (sculpture, 'A street sculpture', NEAR), 'the-cenotaph': (cenotaph, 'The Cenotaph'), 'the-monument': (monument, 'The Monument'), 'wellington-arch': (wellington, 'Wellington Arch'), 'victoria-memorial': (victoria, 'Victoria Memorial', {'fine': True}), 'peace-pagoda': (pagoda, 'Peace Pagoda')}
