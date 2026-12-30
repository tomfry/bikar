"""Scenes of the lakes, the forest, the mountains and the desert (scenes-2.py)."""
from scenes2_props import *
from scenes2_farm import coil, lamp, hurdle, SCENES as _FARM

def jetty(s):
    W, P = 0x928672, 0x6A5C4A; g = s.rng('jetty')
    # The deck: planks across it, on two bearers, a head across its end.
    n = 20 if s.q == 0 else 78; dx = 11.4/n
    for i in range(n if s.q else 0):
        x = -3+dx*(i+.5)
        if x < 7.0 or x > 9.8: s.box(x, .5+g.uniform(-.004, .004), g.uniform(-.015, .015), dx-.014, .05, 1.5, 'timber', k(W, g.uniform(.86, 1.14)), bottom=True, grain='z', ch=.006 if s.q == 2 else 0)
    m = 19
    for i in range(m if s.q else 0): s.box(7.0+2.8*(i+.5)/m, .5+g.uniform(-.004, .004), g.uniform(-.02, .02), 2.8/m-.014, .05, 4.2, 'timber', k(W, g.uniform(.86, 1.14)), bottom=True, grain='z')
    if s.q == 0: s.box(2.0, .43, 0, 10.0, .12, 1.5, 'timber', W, bottom=True, grain='z'); s.box(8.4, .43, 0, 2.8, .12, 4.2, 'timber', W, bottom=True, grain='z')
    for z in (-.6, .6): s.beam((-3, .43, z), (9.7, .43, z), .1, .14, 'timber', k(P, 1.05))
    for z in (-1.95, 1.95) if s.q else (): s.beam((7.05, .43, z), (9.75, .43, z), .1, .14, 'timber', k(P, 1.05))
    def pile(x, z, top, foot, r=.095):
        if s.q == 0: s.cyl(x, foot, z, r, top-foot, 11, 'timber', P); return
        s.lathe(x, foot, z, [(r*1.05, 0), (r*1.05, -foot-.12), (r*1.06, -foot+.1), (r, -foot+.22), (r*.97, top-foot-.03), (r*.8, top-foot)], 9, 'timber', P, cols=[0x37402F, 0x3C4634, 0x4C5640, P, k(P, 1.12), k(P, 1.25)])
    for x in (-2.4, .5, 3.4, 6.3, 9.2):
        for z in (-.86, .86): pile(x, z, .9, -1.0)
        if s.q: s.beam((x, .38, -.95), (x, .38, .95), .09, .12, 'timber', k(P, .95))
    for z in (-2.0, 2.0): pile(9.7, z, 1.25, -.9, .1); pile(7.1, z*1.02, .85, -.9, .09) if s.q else None
    if s.q:         # a mooring cleat, a line round the post, the ladder down into the water
        s.ring((6.3, .72, .86), (.1, 1, 0), .115, .016, 12, 4, 'canvas', 0xB9A982); s.ring((6.3, .76, .86), (0, 1, .1), .115, .016, 12, 4, 'canvas', 0xAA9A74)
        for z in (-1.35, -1.0): s.tube([(9.78, 1.15, z), (9.86, 1.18, z), (9.92, .9, z), (9.92, -.8, z)], .02, 6, 'steel', GALV)
        for i in range(5): s.tube([(9.92, .35-i*.27, -1.35), (9.92, .35-i*.27, -1.0)], .016, 5, 'steel', GALV)
    with s.at(5.6, -.28, 1.95, PI/2+.08): boat(s, 3.55, 1.28, .5, 0x3A6E96, key='jetty'); (s.beam((-.2, .4, .95), (.1, .47, -1.05), .035, .02, 'sawn', 0xB99A6C), s.beam((.1, .47, -1.05), (.14, .5, -1.5), .13, .016, 'sawn', 0xB99A6C)) if s.q else None
    s.rope((6.3, .74, .95), (7.25, .22, 1.85), .012, 0xB9A982, sag=.05)
    # The angler's rod (he stands at 8.8, -1.2) and his box and bucket.
    s.tube([(9.2, 1.55, -1.2), (10.0, 2.05, -1.33), (10.9, 2.5, -1.46), (11.8, 2.85, -1.6)], [.014, .01, .007, .004], 5, 'plain', 0x2A2A2C)
    if s.q: s.tube([(8.98, 1.42, -1.16), (9.24, 1.575, -1.2)], .02, 6, 'plain', 0xA88A60); s.lathe(9.2, 1.49, -1.24, [(.03, 0), (.045, .01), (.045, .05), (.03, .06)], 10, 'steel', 0x3A3E44, axis=(0, 0, 1)); s.tube([(11.8, 2.85, -1.6), (11.81, 1.2, -1.63), (11.8, .02, -1.65)], .002, 3, 'plain', 0xD8DCDC, caps=(False, False), exact=True)
    s.box(8.0, .555, -1.7, .42, .22, .28, 'steel', 0x3E647E, ch=.015); s.box(8.0, .775, -1.7, .44, .05, .3, 'steel', k(0x3E647E, .8), ch=.012, bottom=True)
    if s.q: s.tube([(7.92, .82, -1.7), (7.92, .87, -1.7), (8.08, .87, -1.7), (8.08, .82, -1.7)], .01, 5, 'steel', 0x26282A); s.lathe(7.5, .552, -1.62, [(.1, 0), (.125, .24), (.13, .25), (.118, .25), (.1, .15)], 12, 'steel', 0x8E9698, cap=False); s.disc((7.5, .7, -1.62), (0, 1, 0), .105, 10, 0x2A3E48, mat='plain')
    bench(s, -4.2, 1.6, 0, W, 0x4A4640, L=1.6, slat='timber'); lifebuoy(s, -3.6, -1.4)

def marmots(s, snow=False):
    s.stand(.4, 0); g = s.rng('mar'); E = 0x75604A
    s.mound(.4, .02, 1.02, 1.12, .3, 'soil', E, key='m', n=16, rings=4, edge=.06, rough=.1, topcol=0x84705A)
    with s.at(-.42, 0, 0): # the burrow: a dark mouth in the heap's near side, spoil at its lip, a stone over it
        n = 8 if s.q else 5; A = [(.0+.05*math.sin(PI*i/n), .03+.2*math.sin(PI*i/n), -.19*math.cos(PI*i/n)) for i in range(n+1)]; B = [(.2, v[1]*.8, v[2]*.8) for v in A]
        if s.q:
            for i in range(n): s.face('drape-soil', [(A[i][0]-.03, A[i][1]*1.3-.05, A[i][2]*1.6), A[i], A[i+1], (A[i+1][0]-.03, A[i+1][1]*1.3-.05, A[i+1][2]*1.6)], k(E, 1.12)); q = [(A[i][0]-.03, A[i][1]*1.3-.05, A[i][2]*1.6), (A[i+1][0]-.03, A[i+1][1]*1.3-.05, A[i+1][2]*1.6), (.5, A[i+1][1]*1.05-.05, A[i+1][2]*3.4), (.5, A[i][1]*1.05-.05, A[i][2]*3.4)]; s.face('drape-soil', q, k(E, 1.02))
        s.face('drape', A[::-1], 0x120D0A)
        if s.q: s.mound(-.16, .02, .2, .24, .055, 'soil', k(E, 1.2), key='spoil', n=9, rings=2, edge=.03)
    if s.q and not snow:
        for i in range(9): a = g.uniform(-1.2, 4.2); s.grass(.36+math.cos(a)*g.uniform(.6, .82), math.sin(a)*1.0, .08, 9, .2, key=i, col=0x6E8244)
    if snow:
        n = 16 if s.q == 1 else 8 if s.q == 0 else 26       # snow over the back of the heap, the burrow kept clear
        def P(t0, a): t = t0*(1-.62*max(0, -math.cos(a))**2); t1 = t0; return (.42+.8*t*math.cos(a)*(1+.06*math.sin(3*a)), .3*(1-t*t)**1.5+.05*(1-t1**6)+(.0 if t1 < 1 else -.02), .02+.9*t*math.sin(a)*(1+.05*math.sin(2*a)))
        for r0, r1 in ((0, .35), (.35, .7), (.7, 1)):
            for i in range(n):
                a, b = 2*PI*i/n, 2*PI*(i+1)/n
                q = [P(r0, a), P(r0, b), P(r1, b), P(r1, a)]; s.face('drape-snow', q if r0 else [q[0], q[2], q[3]], 0xEEF3F9)
    s.stand(-.8, 1.2); top = .4289 if snow else .5187
    with s.at(-.8, 0, 1.2):     # the sentinel's rock, its top worn level under his feet
        s.rock(0, .07 if snow else .16, 0, .42 if snow else .47, .29 if snow else .42, .43 if snow else .5, 'rock', 0x928C82, key='sentinel', cuts=10, rough=.05, sink=-.13, topfrom=.6, topcol=0x8E8E6A if not snow else None, topmat=None, snow=.03 if snow else None)
        s.box(0, top-.2, 0, .34, .2, .32, 'rock', 0x9A948A, ch=.05, jit=.012, key='seat', taper=.86)
    if not snow:
        for i, (x, z, cc) in enumerate(((-1.17, -1.76, 0x4A5CB8), (-.4, -1.35, 0xD8B83A), (-.62, -.48, 0xC86A92), (.9, -1.55, 0xEDEAE0), (-.09, .97, 0x4A5CB8), (-.74, 1.65, 0xD8B83A), (0, -.7, 0xC86A92))):
            s.stand(x, z)
            for j in range(4): a = j*1.7+i; s.flower(x+.035*j*math.cos(a), z+.035*j*math.sin(a), .13+.02*(j % 3), k(cc, 1-.05*j), key=(i, j), size=.032)
            s.grass(x, z, .09, 8, .13, key=('f', i), col=0x6E8244)
            if s.q == 0: s.cone(x, 0, z, .05, .18, 4, 'plain', cc)

def mile_marker(s):
    s.stand(-.4, -1.2); s.box(-.4, -.2, -1.2, .18, 1.12, .18, 'concrete', 0xDEDBD2, ch=.015, taper=.94); s.lathe(-.4, .92, -1.2, [(.12, 0), (.0, .08)], 4, 'concrete', 0x2A2B2E, twist=PI/4, exact=True); s.box(-.4, .8, -1.2, .178, .1, .178, 'plain', 0x2A2B2E, bottom=True)
    s.box(-.498, .58, -1.2, .02, .16, .09, 'plain', 0xB8302A, bottom=True)
    if s.q: s.box(-.505, .592, -1.2, .012, .136, .066, 'plain', 0xD8483A, bottom=True); s.text('42', (-.492, .4, -1.2), (0, 0, 1), (0, 1, 0), .11, 'plain', 0x26282A, w=.13); s.mound(-.4, -1.2, .22, .22, .05, 'gravel', 0x9A8A70, key='mm', n=9, rings=2)
    def post(x, z, h):
        s.stand(x, z)
        if s.q == 0: s.box(x, -.2, z, .08, h+.2, .06, 'steel', GALV); return
        s.box(x-.032, -.2, z, .012, h+.2, .075, 'steel', GALV); s.box(x, -.2, z, .052, h+.2, .012, 'steel', k(GALV, .92)); s.box(x+.032, -.2, z, .012, h+.2, .075, 'steel', GALV)
        for i in range(8 if s.q == 1 else 16): s.box(x, .3+i*(h-.5)/(7 if s.q == 1 else 15), z-.0065, .018, .018, .002, 'plain', 0x3A3C3E, skip='')
    post(.2, .4, 2.3); F, B = 0xE9E6DC, 0x2C6146
    def plate(x, y, z, pts, t, cf, cb, inner=None, ci=None):
        for sd in (-1, 1): q = [(x+u, y+v, z+sd*t/2) for u, v in pts]; s.face('steel', q if sd > 0 else q[::-1], cf if sd < 0 else cb)
        for i in range(len(pts)): p, q = pts[i], pts[(i+1) % len(pts)]; s.face('steel', [(x+p[0], y+p[1], z+t/2), (x+p[0], y+p[1], z-t/2), (x+q[0], y+q[1], z-t/2), (x+q[0], y+q[1], z+t/2)], k(cb, .8))
        if inner:
            for sd, cc in ((-1, ci),): s.face('steel', [(x+u, y+v, z+sd*(t/2+.002)) for u, v in inner][::-1], cc)
    def rr(w, h, r): return [(sx*(w-r)+r*math.cos(a), sy*(h-r)+r*math.sin(a)) for sx, sy, a0 in ((1, -1, -PI/2), (1, 1, 0), (-1, 1, PI/2), (-1, -1, PI)) for a in ([a0+PI/2*i/3 for i in range(4)] if s.q else [a0+PI/4])]
    # the riders come from -z: the faces that read look that way
    plate(.2, 1.9, .355, rr(.35, .4, .06), .012, F, 0x9A9EA0, rr(.325, .375, .045), B)
    def tx(w, x, y, z, h, cc, W): s.text(w, (x, y, z), (-1, 0, 0), (0, 1, 0), h, 'plain', cc, w=W, off=.003)
    tx('ROUTE', .2, 2.13, .346, .1, F, .4); tx('27', .2, 1.895, .346, .22, F, .32); tx('NORTH', .2, 1.65, .346, .08, F, .36)
    post(.3, 1.9, 2.3); r = .55
    plate(.3, 2.3, 1.862, [(0, -r), (r, 0), (0, r), (-r, 0)], .012, 0xD9AE2C, 0x9A9EA0)
    if s.q:
        for a, b in (((0, -r*.93), (r*.93, 0)), ((r*.93, 0), (0, r*.93)), ((0, r*.93), (-r*.93, 0)), ((-r*.93, 0), (0, -r*.93))): s.beam((.3+a[0], 2.3+a[1], 1.8535), (.3+b[0], 2.3+b[1], 1.8535), .022, .003, 'plain', 0x1E1E20, up=(0, 0, 1))
    cow = [(-.27, .1), (-.24, .13), (-.16, .13), (-.12, .11), (.16, .12), (.2, .09), (.21, -.03), (.2, -.18), (.165, -.18), (.16, -.05), (.1, -.03), (-.08, -.04), (-.085, -.18), (-.12, -.18), (-.13, -.02), (-.17, .03), (-.27, .055)]
    z = 1.853; pts = [(.3-u, 2.3+v*1.05, z) for u, v in cow]        # a cow, in black
    for t in ((0, 1, 16), (1, 2, 16), (2, 15, 16), (2, 3, 15), (3, 14, 15), (3, 11, 14), (11, 12, 14), (12, 13, 14), (3, 4, 11), (4, 10, 11), (4, 5, 10), (5, 6, 10), (6, 9, 10), (6, 7, 9), (7, 8, 9)):
        f = [pts[i] for i in t]; s.face('plain', f if cross(sub(f[1], f[0]), sub(f[2], f[0]))[2] < 0 else f[::-1], 0x1E1E20)
    if s.q:         # its far legs, horns and tail
        for q in ([(-.05-.0, -.02), (-.075, -.17), (-.05, -.17), (-.02, -.02)], [(.1, -.02), (.105, -.17), (.13, -.17), (.15, -.02)], [(-.24, .12), (-.27, .175), (-.215, .13)], [(.2, .11), (.235, .08), (.225, -.06), (.215, -.06), (.215, .07), (.19, .09)]): f = [(.3-u, 2.3+v*1.05, z) for u, v in q]; s.face('plain', f if cross(sub(f[1], f[0]), sub(f[2], f[0]))[2] < 0 else f[::-1], 0x1E1E20)
        s.grass(.2, .4, .16, 16, .24, col=0xA89A60, dry=.8); s.grass(.3, 1.9, .16, 16, .26, col=0xA89A60, dry=.8)

def toadstool(s, x, z, h, r, col, key):
    """A toadstool: a stem swelling at its foot, a ring, a domed cap over pale gills, flecked if it's red."""
    g = s.rng(('toad', key)); lx, lz = g.uniform(-.12, .12)*h, g.uniform(-.12, .12)*h; ST = 0xDDD3BC; ax = norm((lx, h, lz))
    s.lathe(x, -.03, z, [(r*.34, 0), (r*.3, .05), (r*.2, h*.45), (r*.17, h*.8)] if s.q else [(r*.3, 0), (r*.18, h*.8)], 7, 'plain', ST, axis=ax, cols=[k(ST, .6), k(ST, .85), ST, k(ST, .75)] if s.q else None, cap=False)
    c0 = add((x, -.03, z), mul(ax, h*.72)); P = [(0, h*.05), (r*.93, 0), (r, h*.035), (r*.93, h*.13), (r*.68, h*.22), (r*.36, h*.275), (0, h*.295)]
    if s.q: s.lathe(*c0, P, 11, 'plain', col, axis=ax, cols=[k(0xC9BEA2, .7), 0xCFC4A8, k(col, .7), k(col, .9), col, k(col, 1.12), k(col, 1.2)]); s.lathe(*add((x, -.03, z), mul(ax, h*.55)), [(r*.36, 0), (r*.19, .02)], 8, 'plain', k(ST, .95), axis=ax, cap=False)
    else: s.lathe(*c0, [(r, 0), (r*.7, h*.22), (0, h*.29)], 11, 'plain', col, axis=ax)
    if s.q and col[0] > .6 and col[1] < .3:
        u = norm(cross(ax, (1, 0, 0))); v = cross(ax, u); C = [(0, .295), (.36, .275), (.68, .22), (.93, .13), (1, .035)]
        for i in range(8):          # warts, what's left of its veil
            a = i*2.4; f = math.sqrt((i+.35)/8)*.9; y = next(y0+(y1-y0)*(f-f0)/(f1-f0) for (f0, y0), (f1, y1) in zip(C, C[1:]) if f <= f1)*h; e = add(mul(u, math.cos(a)), mul(v, math.sin(a))); d = r*g.uniform(.07, .12)
            s.lathe(*add(c0, add(mul(ax, y), mul(e, r*f*.97))), [(d, -d*.5), (d*.8, d*.22), (0, d*.4)], 5, 'plain', 0xE2DAC4, axis=add(mul(ax, 1.2), mul(e, f*f)), cap=False, exact=True)

def mushroom_bank(s):
    g = s.rng('mb'); s.stand(.6, -.02); s.rock(.6, .27, -.02, .85, .62, 1.0, 'rock', 0x827D74, key='bank', topmat='moss', topcol=0x6A7A48, topfrom=.42, sink=-.25, rough=.06)
    if s.q: s.rock(1.15, .1, -.75, .26, .22, .3, 'rock', 0x7A766C, key='b2', topmat='moss', topcol=0x6A7A48, sink=-.1, sub_=s.q)
    s.base(); a, b = (-.9, .17, -1.6), (-.3, .2, .9); s.log(a, b, .2, .165, 11, 0x66543F, 0x8A6E4C, wob=.13, key='rot') ; d = norm(sub(b, a)); L = length(sub(b, a))
    if s.q:             # moss in patches over the log, a broken limb, bracket fungus on its side
        for i in range(8):
            t = .06+.11*i; p = lerp(a, b, t); r = .2-.035*t; n = 5
            for j in range(n):
                a0, a1 = [.55+(PI-1.1)*(j+q)/n+.3*math.sin(i*2.1) for q in (0, 1)]; u = norm((d[2], 0, -d[0])); w0, w1 = [L*.11*(.35+.75*math.sin(PI*(j+q)/n)) for q in (0, 1)]
                def Q(an, off): return add(add(p, mul(d, off)), add(mul(u, math.cos(an)*r*1.09), (0, math.sin(an)*r*1.09, 0)))
                s.out('moss', [Q(a0, -w0*.5), Q(a0, w0*.55), Q(a1, w1*.55), Q(a1, -w1*.5)], k(0x6C7E42, g.uniform(.85, 1.15)), p)
        s.tube([lerp(a, b, .7), add(lerp(a, b, .76), (-.12, .16, .02)), add(lerp(a, b, .78), (-.2, .24, .05))], [.055, .045, .035], 6, 'logs', 0x5E4C3A)
        for i in range(6):
            p = add(lerp(a, b, .18+.05*i), (-.17-.01*(i % 2), .03*((i*2) % 3)-.02, 0)); R = .055+.02*(i % 3); m = 6; arc = [(p[0]-R*math.sin(PI*j/m), p[1], p[2]-R*math.cos(PI*j/m)*1.25) for j in range(m+1)]
            s.face('plain', [add(v, (0, .008, 0)) for v in arc][::-1] if False else [add((p[0]+.03, p[1]+.03, p[2]), (0, 0, 0))]+[v for v in arc], 0xB98A54); s.face('plain', [(p[0]+.03, p[1]-.02, p[2])]+arc[::-1], 0xD9C9A4)
    R, D = c(0xB8332A), c(0xA8602E)         # true to size: caps 10 to 22 cm up, 5 to 10 cm in radius, in three clusters at the log's foot
    for i, (x, z, h, r, cc) in enumerate(((-.93, -.36, .235, .098, R), (-.80, -.17, .185, .082, D), (-1.03, -.15, .145, .064, D), (-.63, .74, .205, .088, R), (-.72, .93, .16, .07, D), (-1.14, -1.27, .2, .09, D), (-1.03, -1.06, .15, .066, D))):
        s.stand(x, z); toadstool(s, x, z, h, r, k(cc, g.uniform(.92, 1.05) if cc == R else g.uniform(.6, .8)), i)
        if s.q and cc == D:
            for j, (dx, dz) in enumerate(((-.11, .08), (.03, .13))[:1+i % 2]): toadstool(s, x+dx, z+dz, .132-.006*j, .054-.003*j, k(D, g.uniform(.6, .82)), (i, 'b', j))
        if s.q: s.grass(x-.04, z, .16, 7, .13, key=('t', i))
    s.base()
    # Cushions of moss along the log's foot, fallen leaves, grass and two small ferns: the scene without its toadstools.
    for i, (x, z, r) in enumerate(((-.98, .22, .17), (-1.12, -.72, .2), (-.62, 1.16, .16), (-1.22, -1.62, .19), (-.1, .42, .2), (-.38, -.62, .18))): s.rock(x, 0, z, r, .1, r*1.4, 'moss', 0x6A7A44, key=('cushion', i), cuts=3, rough=.12, sub_=s.q, sink=-.09)
    if s.q:
        for i in range((0, 170, 330)[s.q]):
            t = g.uniform(-.12, 1.12); q = lerp(a, b, t); o = g.choice((-1, -1, 1))*(.2+min(.62, abs(g.gauss(0, .32)))); x, z = q[0]+o, q[2]+g.uniform(-.1, .1); L = g.uniform(.035, .06); an = g.uniform(0, 6.28); d = (math.cos(an)*L, 0, math.sin(an)*L); u = (-d[2]*.42, 0, d[0]*.42); y = g.uniform(.008, .02); cc = k(g.choice((0x8A5A30, 0x74492A, 0x9A7038, 0x5E4128)), g.uniform(.8, 1.1))
            s.out('drape', [(x-d[0], y, z-d[2]), (x+u[0], y+.012, z+u[2]), (x+d[0], y+g.uniform(0, .018), z+d[2]), (x-u[0], y+.004, z-u[2])], [k(cc, .8), cc, k(cc, 1.1), cc], (x, -1, z))
        for i, (x, z) in enumerate(((-1.0, .5), (-1.32, -.5), (-.55, 1.3), (-.95, -1.9), (.0, .75), (-.35, -1.25))): s.grass(x, z, .2, 12, .2, key=('g', i))
        for i, (x, z, h) in enumerate(((-.2, 1.42, .4), (-.22, -1.15, .42))): s.fern(x, z, h, key=('small', i), fronds=8)
    for i, (x, z, h) in enumerate(((.62, -2.4, .66), (1.62, .62, .64), (1.7, 2.1, .68))): s.stand(x, z); s.fern(x, z, h*.88, key=i, fronds=10)
    for x, z, n in ((-1.5, .75, 18), (-1.55, -1.2, 14)):
        s.stand(x, z); s.grass(x, z, .2, n, .23)
        if s.q == 0:        # far off, three blades for the tuft
            for q in range(3): u = (.03*math.cos(q*2.1), 0, .03*math.sin(q*2.1)); e = (x+.16*math.cos(q*2.1+2.6), .2, z+.16*math.sin(q*2.1+2.6)); s.face('drape', [(x-u[0], -.02, z-u[2]), (x+u[0], -.02, z+u[2]), e], [0x3A4524, 0x3A4524, 0x7C8A48])

STRATA = (0xB0684A, 0xC08C62, 0xA25A44, 0xB87A54)
def rock_stacks(s):
    """Hoodoos: banded sandstone worn in and out by its beds, each under a harder cap."""
    for i, (x, z, r, h, cr) in enumerate(((-5.26, -2.5, 1.42, 5.15, 1.58), (.56, -1.79, 1.32, 5.83, 1.42), (3.99, -2.95, 1.6, 6.8, 1.6))):
        s.stand(x, z); g = s.rng(('hoodoo', i)); n = (8, 16, 24)[s.q]; ph = [g.uniform(0, 6) for _ in range(6)]; cap = h*.8; beds = []; y = -.4
        while y < cap-.05:
            t = g.uniform(.28, .75); beds.append((y, min(cap, y+t), g.uniform(.86, 1.12), k(STRATA[g.randrange(4)], g.uniform(.88, 1.1)))); y += t
        if s.q == 0: beds = [(-.4+(cap+.4)*j/3, -.4+(cap+.4)*(j+1)/3, 1, STRATA[(i+j) % 4]) for j in range(3)]
        def rad(yy, a, f): t = max(0, yy/cap); w = r*(1.02-.62*t**.8+.10*math.sin(t*9+ph[0]))*f; return w*(1+.09*math.sin(2*a+ph[1]+t*2)+.06*math.sin(3*a+ph[2])+.035*math.sin(7*a+ph[3]+yy*2)+.02*math.sin(13*a+ph[4]))
        def ax(yy): t = max(0, yy/cap); return (x+.16*math.sin(t*3+ph[5])*t, z+.12*math.sin(t*2.4+ph[4])*t)
        def P(yy, q, f): a = 2*PI*q/n; X, Z = ax(yy); R = rad(yy, a, f); return (X+R*math.cos(a), yy, Z+R*math.sin(a))
        prev = None
        for y0, y1, f, cc in beds:
            lv = [(y0, f*.9), (y0+(y1-y0)*.25, f), (y0+(y1-y0)*.8, f*.985), (y1, f*.88)] if s.q else [(y0, 1), (y1, 1)]
            if prev and s.q:
                for q in range(n): s.face('rock-red', [P(y0, q+1, prev), P(y0, q, prev), P(y0, q, f*.9), P(y0, q+1, f*.9)] if prev < f*.9 else [P(y0, q, f*.9), P(y0, q+1, f*.9), P(y0, q+1, prev), P(y0, q, prev)][::1], k(cc, .75))
            for (ya, fa), (yb, fb) in zip(lv, lv[1:]):
                for q in range(n): s.face('rock-red', [P(ya, q+1, fa), P(ya, q, fa), P(yb, q, fb), P(yb, q+1, fb)], [k(cc, .9), k(cc, .9), cc, cc])
            prev = lv[-1][1]
        X, Z = ax(cap); s.rock(X, cap+(h-cap)*.46, Z, cr*.96, (h-cap)*.74, cr*.98, 'rock-red', 0x8A6350, key=('cap', i), cuts=12, rough=.05, sub_=(1, 2, 3)[s.q])
        s.mound(x, z, r*1.55, r*1.6, .24, 'gravel', 0xB07A54, key=('scree', i), n=16, rings=3, edge=.08)
    for i, (x, z, r, cc) in enumerate(((-1.28, -5.09, .46, 0xB4633E), (-1.10, 4.16, .62, 0xC98B58), (-.82, -.71, .48, 0x9A4C36), (-6.02, -.19, .33, 0xB06E46), (-6.32, -4.67, .73, 0xA8523A), (-3.08, 4.9, .53, 0xC98B58))):
        s.stand(x, z); s.rock(x, r*.3, z, r*1.12, r*.86, r*1.15, 'rock-red', cc, key=('scr', i), sink=-.15, sub_=(0, 2, 2)[s.q])
        if s.q:
            for j in range(2 if s.q == 1 else 4): a = j*1.7+i; s.rock(x+r*1.15*math.cos(a), .03, z+r*1.15*math.sin(a), r*.2, r*.16, r*.24, 'rock-red', k(cc, .95), key=('sm', i, j), cuts=5, sub_=1, sink=-.05)

def rusty_truck(s):
    s.stand(-3.2, -2.2); T = 0x2A2A2C       # the tyre, off its rim, half full of sand
    s.lathe(-3.2, 0, -2.2, [(.25, .05), (.33, 0), (.4, .04), (.42, .1), (.42, .16), (.4, .22), (.33, .26), (.25, .21), (.25, .05)] if s.q else [(.33, 0), (.42, .13), (.33, .26), (.24, .22), (.24, .06)], 20, 'rubber', T, cap=False); s.mound(-3.2, -2.2, .27, .27, .1, 'gravel', 0xB08A62, key='sand', n=10, rings=2)
    if s.q:
        for i in range(20): a = 2*PI*i/20; s.beam((-3.2+.422*math.cos(a), .05, -2.2+.422*math.sin(a)), (-3.2+.422*math.cos(a+.1), .21, -2.2+.422*math.sin(a+.1)), .03, .012, 'rubber', k(T, .8), up=(math.cos(a), 0, math.sin(a)))
    s.stand(-2.6, 2.8); tumble(s, -2.6, .45, 2.8, .44)
    W = 0x7E7264; X = 3.4; g = s.rng('bill')
    for z in (-3.2, 0, 3.2):
        s.stand(X, z); s.beam((X, -.3, z), (X+g.uniform(-.02, .02), 6.5, z), .19, .19, 'timber', k(W, g.uniform(.9, 1.05)), up=(0, 0, 1), ch=.02)
        if s.q: s.box(X+.1, 3.42, z, .06, .22, .26, 'rust', 0x6A4A38, bottom=True)
    s.stand(X, 0)
    for y in (3.3, 4.8, 6.25) if s.q else (3.3, 6.25): s.beam((X-.13, y, -3.7), (X-.13, y, 3.7), .08, .15, 'timber', W, up=(0, 1, 0), ch=.012)
    # What's left of the board: sheets of a painted advertisement, each faded, rusting from its edges, one hung by a corner.
    SKY, RED, CREAM = 0x93A6A4, 0x9A5A48, 0xCDBE9E
    for i, h in ((0, 2.75), (2, 2.3), (3, 2.78), (5, 1.6), (6, 2.5)):
        z = (i-3)*1.0
        with s.at(X-.19, 3.5 if i != 5 else 3.42, z, tilt=0 if i != 5 else .09):
            w = .95; rust = 0x7A5644; q3 = s.rng(('rust', i)); n = (1, 4, 8)[s.q]
            Y = [0, .75/h, 1] if s.q == 0 else sorted({v/h for v in (0, .2, .45, .75, .751, .95, .951, 1.3, 1.7, 2.1, 2.45, 2.8) if v < h-.12} | {1}); m = len(Y)-1
            if s.q == 2: Y = sorted(set(Y) | {(p+q)/2 for p, q in zip(Y, Y[1:]) if q-p > .05}); m = len(Y)-1
            jag = [q3.uniform(-.16, .02) for _ in range(n+1)]; hole = [[q3.random() for _ in range(m+1)] for _ in range(n+1)]
            def P(a, b): return (.014*math.sin(a*2.1+i)+.012*math.sin(b*1.3+i*2), h*Y[b]+(jag[a] if b == m and s.q else 0), -w/2+w*a/n)
            def C(a, b, up):        # the paint there, rusting in from the edges and the nails
                yy = Y[b]*h; cc = RED if yy < .7505 and not (up and yy > .75-1e-6) else CREAM if yy < .9505 and not (up and yy > .95-1e-6) else SKY
                e = max(0, 1-min(a, n-a)/n*5)*.35+max(0, 1-min(yy, h-yy)*2.2)*.6; return mix(cc, rust, min(1, max(0, e+hole[a][b]*.75-.38)) if s.q else .15)
            for a in range(n):
                for b in range(m):
                    if h*(Y[b+1]-Y[b]) < .01: continue
                    q = [P(a, b), P(a+1, b), P(a+1, b+1), P(a, b+1)]; s.face('worn', q, [C(a, b, True), C(a+1, b, True), C(a+1, b+1, False), C(a, b+1, False)]); s.face('worn', [add(v, (.018, 0, 0)) for v in q][::-1], rust)
            if s.q: s.text('XODESU'[i] if i < 6 else 'E', (-.02, 1.75 if h > 2 else 1.2, 0), (0, 0, 1), (0, 1, 0), .8, 'plain', 0x86483A, w=.6, off=.012)
    s.base()
    for z in (-3.2, 0, 3.2): s.beam((X, 3.6, z), (5.8, 0, z), .1, .1, 'drape-timber', k(W, .92), ch=.01)

def tumble(s, x, y, z, r, col=0x9C8456):
    """A tumbleweed: a ball of bent dry stems."""
    g = s.rng(('tw', x)); 
    if s.q == 0: s.ball(x, y, z, r*.95, col, sub_=1, mat='straw'); return
    s.ball(x, y, z, r*.62, k(col, .5), sub_=1, mat='straw')
    for i in range(46 if s.q == 1 else 110):
        d = norm((g.gauss(0, 1), g.gauss(0, 1), g.gauss(0, 1))); t = norm(cross(d, (g.gauss(0, 1), g.gauss(0, 1), g.gauss(0, 1)))); R = r*g.uniform(.82, 1.05); m = 5; P = []
        for j in range(m): a = -.9+1.8*j/(m-1); P.append(add((x, y, z), mul(add(mul(d, math.cos(a)), mul(t, math.sin(a))), R*(1-.12*abs(a)))))
        w = r*.022; cc = k(col, g.uniform(.65, 1.25))
        for p, q in zip(P, P[1:]): u = mul(norm(cross(sub(q, p), d)), w); s.face('plain', [sub(p, u), add(p, u), add(q, u), sub(q, u)], cc)
        if i % 2 == 0: p = P[2]; s.face('plain', [p, add(p, add(mul(d, r*.2), mul(t, r*.05))), add(p, mul(t, r*.05))], k(cc, 1.1))

def sawmill(s):
    T, PL = 0x82705A, 0xCBAB7C; g = s.rng('mill'); s.stand(4, 0)       # on the ground at its middle; its floor's walls go down past the steepest fall
    with s.at(4, -.2, 0):
        s.box(0, -1.8, 0, 8.16, 1.97, 12.3, 'rubble', 0x8E8676, top=0x8C7A5E, topmat='soil')     # its floor, walled up where the ground falls away: just under level ground
        for x in (-4, 4):
            for z in (-6, 0, 6): s.beam((x, 0, z), (x, 3.42, z), .25, .25, 'timber', T, up=(0, 0, 1), ch=.025); s.box(x, 0, z, .44, .22, .44, 'concrete', 0xA09C92, ch=.03) if s.q else None
            s.beam((x, 3.4, -6.4), (x, 3.4, 6.4), .2, .22, 'timber', k(T, 1.05), ch=.02)
            if s.q:
                for z in (-6, 0, 6):
                    for e in (-1, 1):
                        if abs(z+e*.9) < 6.3: s.beam((x, 2.55, z), (x, 3.32, z+e*.8), .12, .12, 'timber', T)
        for z in (-6, 0, 6):
            s.beam((-4.1, 3.42, z), (4.1, 3.42, z), .18, .22, 'timber', T)
            if s.q: s.beam((0, 3.5, z), (0, 4.95, z), .15, .15, 'timber', T, up=(0, 0, 1)); s.beam((0, 3.6, z), (-2, 4.25, z), .12, .12, 'timber', T); s.beam((0, 3.6, z), (2, 4.25, z), .12, .12, 'timber', T)
        roof(s, 3.42, 4.78, 1.6, 14.1, 'rusty-roof', 0x96867A, courses=2, th=.03, wood=T, rafters=10, key='mill', ridge=0x7E7068, ridgeat=1.8)
        with s.at(4.02, .2, 0):        # the back, boarded
            for i in range(1 if s.q == 0 else 24): w = 12.2/(1 if s.q == 0 else 24); s.box(.02*(i % 2), g.uniform(0, .06) if s.q else 0, -6.1+w*(i+.5), .04, 3.12, w-.01, 'planks', k(T, g.uniform(.85, 1.15) if s.q else 1), grain='y')
        # The bench: a steel frame, its table and rollers, the blade under a guard, a log half through.
        ST, GR = 0x5E666A, 0x40604C
        for z in (-2.3, -.8, .8, 2.3):
            for x in (-.45, .45) if s.q else (): s.box(x, .2, z, .1, .74, .1, 'steel', GR)
        for x in (-.5, .5): s.box(x, .9, 0, .1, .12, 5, 'steel', GR, ch=.012, bottom=True)
        if s.q:
            for i in range(9): zz = -2.3+i*.575; s.lathe(-.46, .98, zz, [(.05, 0), (.05, .92)], 9, 'steel', 0x9AA0A2, axis=(1, 0, 0)) if abs(zz-.4) > .7 else None
            s.box(0, .3, 1.55, .7, .52, .7, 'steel', 0x8A3A2E, ch=.03); s.lathe(.36, .62, 1.55, [(.16, 0), (.16, .07)], 14, 'steel', 0x3E4042, axis=(1, 0, 0)); s.lathe(.36, .98, .42, [(.09, 0), (.09, .07)], 12, 'steel', 0x3E4042, axis=(1, 0, 0)); s.beam((.4, .78, 1.55), (.4, 1.07, .42), .06, .008, 'rubber', 0x202022); s.beam((.4, .46, 1.55), (.4, .89, .42), .06, .008, 'rubber', 0x202022)
        else: s.box(0, .9, 0, 1.0, .1, 5, 'steel', ST)
        nb = 28 if s.q == 1 else 10 if s.q == 0 else 56       # the blade, toothed
        for sd in (-1, 1): q = [(sd*.006, 1.0+(.56 if j % 2 else .6)*math.sin(2*PI*j/nb), .4+(.56 if j % 2 else .6)*math.cos(2*PI*j/nb)) for j in range(nb)]; [s.face('steel', [(sd*.006, 1.0, .4), q[(j+1) % nb], q[j]] if sd > 0 else [(sd*.006, 1.0, .4), q[j], q[(j+1) % nb]], [0x8E9698, 0xB4BABC, 0xB4BABC]) for j in range(nb)]
        if s.q: s.lathe(-.03, 1.0, .4, [(.09, 0), (.09, .06)], 10, 'steel', 0x505456, axis=(1, 0, 0)); [s.box(x, 1.42, .4, .012, .26, 1.0, 'steel', 0xB08A2E, bottom=True) for x in (-.07, .07)]; s.box(0, 1.68, .4, .152, .012, 1.0, 'steel', 0xB08A2E, bottom=True); s.beam((-.5, .95, 1.1), (-.05, 1.6, .85), .05, .05, 'steel', GR)
        s.log((.35, 1.29, -2.5), (.35, 1.29, 1.15), .27, .25, 14, BARK, CUT, key='onbench')
    for z in (-9.5, -6.5):
        s.stand(-7, z); s.log((-9.75, .2, z), (-4.25, .2, z), .2, .19, 12, 0x6A5A48, 0xA8896A, key=z)
        for x in (-9.55, -4.45): s.beam((x, -.1, z), (x, .8, z), .09, .09, 'timber', T, up=(0, 0, 1))
    for i, (x, r0, r1) in enumerate(((-9.0, .33, .28), (-8.05, .34, .3), (-7.1, .34, .28), (-6.15, .38, .33), (-5.2, .35, .31))): s.stand(x, -8); s.log((x, .4+r0, -10.55), (x+g.uniform(-.05, .05), .4+r1, -5.45), r0, r1, 14, 0x6C5A48, CUT, key=i)
    def planks(x, z, yaw, key):
        s.stand(x, z)
        with s.at(x, 0, z, yaw):
            if s.q == 0: s.box(0, .05, 0, 1.3, 1.1, 3.8, 'sawn', k(PL, .96), grain='z', top=0x9AA0A2, topmat='corrugated'); return
            for zz in (-1.4, 0, 1.4): s.box(0, -.05, zz, 1.3, .17, .14, 'timber', 0x7A6A54, grain='x')
            for cz in range(3 if s.q == 0 else 6):
                hh = .36 if s.q == 0 else .16; y = .12+cz*hh*1.0; cc = k(PL, 1.04-.05*(cz % 3)+(-.12 if cz % 2 and s.q else 0))
                if s.q == 0: s.box(0, y, 0, 1.3, .3, 3.8, 'sawn', cc, bottom=True); continue
                m = 6
                for j in range(m): L = 3.8-g.uniform(0, .22); s.box(-.65+1.3*(j+.5)/m, y, g.uniform(-.06, .06), 1.3/m-.014, .1, L, 'sawn', k(cc, g.uniform(.9, 1.1)), bottom=cz == 0)
                if cz < 5:
                    for zz in (-1.5, 0, 1.5): s.box(0, y+.1, zz, 1.3, .06, .05, 'sawn', k(PL, .8), grain='x')
            if s.q:
                with s.at(0, 1.1, 0, roll=.07): 
                    for j in range(2): s.box(-.36+.72*j, 0, 0, .74, .025, 3.95, 'corrugated', 0x9AA0A2, bottom=True)
                for zz in (-1.1, 1.2): s.rock(.1, 1.2, zz, .13, .1, .14, 'rock', 0x8A867E, key=(key, zz), sub_=1, cuts=5)
    planks(-5, 3.5, 0, 'a'); planks(-8.2, 6.5, 0, 'b'); planks(-3.5, 9, PI/2, 'c')
    s.stand(.5, 9.5); s.mound(.5, 9.5, 1.6, 1.6, 1.15, 'straw', 0xD2B282, key='dust', n=18, rings=5 if s.q else 4, edge=.1, rough=.07, topcol=0xDDC092)
    if s.q:
        with s.at(1.05, .55, 8.75, .5, tilt=-.5): s.tube([(0, 0, 0), (0, .9, 0)], .018, 6, 'sawn', 0xA8855A); s.tube([(-.07, .92, 0), (.07, .92, 0)], .016, 6, 'sawn', 0xA8855A)
    s.stand(-10.5, .5)
    with s.at(-10.5, 0, .5, .12):          # the timber trailer
        GN = 0x3E6A48
        for x in (-.55, .55): s.beam((x, .76, -2.3), (x, .76, 2.3), .1, .14, 'painted-metal', GN, ch=.012)
        for z in (-2.1, -.7, .7, 2.1) if s.q else (): s.beam((-.92, .84, z), (.92, .84, z), .1, .08, 'painted-metal', k(GN, .95))
        for x in (-.55, .55): s.beam((x, .74, -2.25), (0, .55, -3.7), .08, .1, 'painted-metal', GN)
        s.tube([(0, .55, -3.68), (0, .5, -3.85)], .05, 8, 'steel', 0x4A4A48); s.tube([(.0, .55, -3.2), (0, .04, -3.2)], .035, 7, 'steel', 0x6E7072); s.lathe(0, .0, -3.2, [(.09, 0), (.09, .05)], 8, 'steel', 0x6E7072)
        s.tube([(-.95, .5, 1.0), (.95, .5, 1.0)], .045, 8, 'steel', 0x3A3A38)
        for x in (-.95, .95):
            s.lathe(x-.15, .5, 1.0, [(.29, .03), (.42, 0), (.48, .05), (.5, .1), (.5, .2), (.48, .25), (.42, .3), (.29, .27)] if s.q else [(.5, 0), (.5, .3)], 18, 'rubber', 0x2A2A2C, axis=(1, 0, 0), cap=False); s.lathe(x-.1, .5, 1.0, [(0, 0), (.1, .0), (.14, .04), (.29, .03), (.29, .17), (.14, .16), (.1, .2), (0, .2)] if s.q else [(0, -.055), (.5, -.055)], 14, 'steel', 0xB8A040, axis=(1, 0, 0), cap=False)
            if s.q: a = [(x, .5+.62*math.sin(t), 1+.62*math.cos(t)) for t in [PI*(.06+.88*i/7) for i in range(8)]]; [s.face('painted-metal', [(x-.17, p[1], p[2]), (x+.17, p[1], p[2]), (x+.17, q[1], q[2]), (x-.17, q[1], q[2])], k(GN, .92)) for p, q in zip(a, a[1:])]; [s.face('painted-metal', [(x-.17, p[1]-.01, p[2]), (x-.17, q[1]-.01, q[2]), (x+.17, q[1]-.01, q[2]), (x+.17, p[1]-.01, p[2])], k(GN, .5)) for p, q in zip(a, a[1:])]
        for i in range(5): x = -.52+(i % 3)*.52+(.26 if i > 2 else 0); y = 1.15+(.45 if i > 2 else 0); s.log((x, y, -2.25+g.uniform(-.1, .1)), (x, y, 2.2), .27, .24, 13, 0x6C5A48, CUT, key=('t', i))
        for x in (-.87, .87):
            for z in (-1.8, 1.8) if s.q else (): s.beam((x, .82, z), (x*1.02, 2.08, z), .07, .07, 'painted-metal', GN, up=(0, 0, 1))
        if s.q:
            for z in (-1.1, 1.3): s.tube([(-.86, 1.0, z), (-.62, 1.42, z), (-.3, 1.86, z), (.3, 1.86, z), (.62, 1.42, z), (.86, 1.0, z)], .014, 4, 'steel', 0x5E6062)
    s.stand(-12.5, -5); board(s, -12.5, -5, .8, 1.9, .75, 1.1, 'BECK SAWMILL', 0x35553C, T)

def board(s, x, z, hz, w, h, y, words, col, wood, roofed=False):
    """A painted board on two posts, its frame, its lettering to the road (and the back)."""
    for e in (-1, 1): s.post(x, z+e*hz, y+h+(.0 if not roofed else .1), .11, 'timber', wood, bury=.2, ch=.014, top='slope')
    n = 1 if s.q == 0 else 4
    for i in range(n): s.box(x-.075, y+h*i/n, z, .035, h/n-.006, w, 'painted-planks', k(col, (1, .95, 1.05, .98)[i]), bottom=True)
    if s.q:
        for yy in (y-.02, y+h-.03): s.box(x-.08, yy, z, .06, .05, w+.06, 'painted-planks', 0xDDD2B8, bottom=True)
        for e in (-1, 1): s.box(x-.08, y+.03, z+e*(w/2+.005), .06, h-.06, .05, 'painted-planks', 0xDDD2B8)
    ws = words.split('/') if '/' in words else [words]
    for i, t in enumerate(ws): s.text(t, (x-.0935, y+h*(.62 if len(ws) == 1 else .7-.36*i), z), (0, 0, 1), (0, 1, 0), h*(.2 if len(ws) == 1 else (.2, .13)[min(i, 1)]), 'plain', 0xE2D8BE, w=w*.84)

def timber_landing(s):
    W = 0x82705A
    for x, L, y1, st in ((-2.2, 5.6, 1.7, ((-1.35, -2.0), (-1.35, 2.0), (1.35, -2.0), (1.35, 2.0))), (1.6, 4.6, 1.7, ((-1.35, -1.5), (-1.35, 1.5), (1.35, -1.5), (1.35, 1.5)))):
        for row, cnt in enumerate((4, 3, 2)):
            for i in range(cnt):
                px = x+(i-(cnt-1)/2)*.62; g = s.rng(('tl', x, row, i)); r = g.uniform(.285, .325); s.stand(px, 0); y = .3+row*.52
                z0 = -L/2+g.uniform(-.2, .2); s.log((px, y, z0), (px+g.uniform(-.03, .03), y, L/2+g.uniform(-.12, .02)), r, r*.93, 15, 0x6C5A48, CUT, key=(x, row, i), wob=.035)
                if s.q and (row+i) % 3 == 0: d = s.rng(('mk', x, row, i)); s.disc((px+.09, y+.08, z0-.006), (0, 0, -1), .045, 7, 0xC8402E if row else 0x3A6E9E, mat='plain')
        for sx, z in st: s.stand(x+sx, z); s.post(x+sx, z, y1, .1, 'timber', W, bury=.2, lean=.03, ch=.012, top='point')
    for i, (x, z, r, h) in enumerate(((5.57, .25, .47, .49), (5.37, 1.64, .44, .42), (4.49, -2.89, .35, .29))): s.stand(x, z); stump(s, x, z, r*.88, h, key=i); s.grass(x-.3, z+.2, .25, 12, .24, key=i)
    s.stand(-4.8, 4.4)
    for e in (-1, 1): s.beam((-4.78, 1.98, 4.4+e*.75), (-4.99, 1.98, 4.4+e*.75), .06, .06, 'timber', W) if s.q else None
    board(s, -4.8, 4.4, .75, 1.7, .8, 1.05, 'FORESTRY/TIMBER STACK', 0x35553C, W); s.box(-4.905, 1.13, 4.95, .012, .17, .17, 'plain', 0xD0B03A, bottom=True)
    for e, a in ((-1, .3), (1, -.3)):
        with s.at(-4.8, 1.96, 4.4, roll=0): pass
    s.box(-4.8, 1.965, 4.4, .5, .04, 2.0, 'planks', k(W, .85), bottom=True, ch=.008)
    s.stand(-4.6, -3.5); s.fern(-4.6, -3.5, .55, key=1, fronds=11); s.stand(4.4, 5.2); s.fern(4.4, 5.2, .48, key=2, fronds=10)
    if s.q:
        for i, (x, z) in enumerate(((-4.0, -1.0), (-4.05, 1.3), (3.4, .3), (.0, -2.9), (-.3, 2.9))): s.stand(x, z); s.grass(x, z, .3, 16, .26, key=('g', i))

def stumps(s):
    P = ((-1.18, -2.38, .37, .45), (.9, -.89, .33, .5), (.35, .83, .47, .57)); g = s.rng('st')
    for i, (x, z, r, h) in enumerate(P):
        s.stand(x, z); stump(s, x, z, r*.88, h, key=i); s.grass(x-r*.8, z+r*.5, .16, 9, .2, key=i)
        if i == 1: axe(s, (x, h, z), (.35, .72, .2))
        if i == 1 and s.q: 
            for j in range(12): a = j*2.1; d = .4+.3*g.random(); s.box(x+d*math.cos(a), .005, z+d*math.sin(a), .07, .012, .035, 'sawn', k(CUT, g.uniform(.85, 1.1)), key=j, jit=.006)
    for i, (x, z, a) in enumerate(((.05, -1.92, .3), (-.9, -.86, -.4), (-.68, 1.44, 1.3), (-.3, -1.69, 1.0), (.18-.45, .1, 1.1))): s.stand(x, z); splitlog(s, x, .055, z, .42, .11, yaw=a, key=i, roll=g.uniform(-.4, .4))
    s.stand(2.2, 1.5); woodstack(s, 2.2, 1.5, .95, 2.0, .55, key='st', r=.1); [s.post(2.2, 1.5+e*1.03, 1.05, .07, 'timber', 0x7A6A54, lean=.02) for e in (-1, 1)] if s.q else None
    s.stand(-2.2, 2.9); s.fern(-2.2, 2.9, .6, key='f', fronds=11)

def chair(s, x, y, z, side, yaw=0):
    """A two-seat chair on its hanger, hung from the rope at y: the grip, a bent hanger, a padded seat and back, the bar."""
    RD, ST = 0xA8382E, 0x8E969A; s.stand(x, z); d = side
    if s.q == 0: s.beam((x, y, z), (x, y-1.8, z), .05, .05, 'steel', ST); s.box(x, y-2.4, z, .5, .08, 1.7, 'painted-metal', RD, bottom=True); s.box(x+d*.24, y-2.3, z, .06, .5, 1.7, 'painted-metal', RD); return
    def rod(p, r, n, col, caps=(False, False)): s.tube(p, r, n if s.q == 1 else n+2, 'steel', col, caps=caps, exact=True)
    s.box(x, y-.07, z, .26, .11, .09, 'steel', 0x5A6064, ch=.02*(s.q-1), bottom=True); rod([(x, y-.05, z), (x, y-.5, z), (x+d*.16, y-1.05, z), (x+d*.2, y-1.75, z)], .026, 6, ST)
    rod([(x+d*.2, y-1.75, z-.82), (x+d*.2, y-1.75, z+.82)], .022, 5, ST, (True, True))
    for e in (-1, 1): rod([(x+d*.2, y-1.75, z+e*.82), (x+d*.27, y-2.0, z+e*.83), (x+d*.25, y-2.34, z+e*.83), (x+d*.16, y-2.41, z+e*.83), (x-d*.24, y-2.38, z+e*.83)], .02, 4, ST); rod([(x+d*.26, y-2.08, z+e*.84), (x-d*.18, y-2.12, z+e*.84)], .018, 4, 0x3A3C3E, (False, True))
    s.box(x-d*.02, y-2.37, z, .44, .06, 1.62, 'painted-metal', RD, ch=.02*(s.q-1), bottom=True)
    with s.at(x+d*.235, y-2.28, z, roll=-d*.12): s.box(0, 0, 0, .05, .46, 1.62, 'painted-metal', RD, ch=.018*(s.q-1), bottom=True)
    rod([(x-d*.2, y-2.12, z-.84), (x-d*.24, y-2.1, z-.5), (x-d*.24, y-2.1, z+.5), (x-d*.2, y-2.12, z+.84)], .018, 4, 0xC8B040)

def sheave(s, x, y, z, r, h, col, tread=0x2C2E30, spokes=8):
    """A bullwheel lying flat: a grooved rim lined with rubber, spokes, its hub."""
    if s.q == 0: s.lathe(x, y, z, [(r, 0), (r, h)], 20, 'steel', col); return
    s.lathe(x, y, z, [(r-.16, 0), (r, 0), (r+.02, .02), (r-.06, h*.4), (r-.06, h*.6), (r+.02, h-.02), (r, h), (r-.16, h), (r-.16, 0)] if s.q == 2 else [(r-.16, 0), (r+.01, 0), (r-.06, h*.5), (r+.01, h), (r-.16, h), (r-.16, 0)], 22, 'painted-metal', col, cap=False); s.lathe(x, y+h*.4-.002, z, [(r-.045, 0), (r-.045, h*.2+.004)], 22, 'rubber', tread, cap=False)
    s.lathe(x, y-.05, z, [(0, 0), (.26, 0), (.26, h+.1), (.14, h+.14), (0, h+.14)], 14, 'steel', 0x5A6064, cap=False)
    spokes = 6 if s.q == 1 else spokes
    for i in range(spokes): a = 2*PI*i/spokes; s.beam((x+.2*math.cos(a), y+h/2, z+.2*math.sin(a)), (x+(r-.12)*math.cos(a), y+h/2, z+(r-.12)*math.sin(a)), .1, h*.62, 'painted-metal', k(col, .92))

def ski_lift(s, snow=False):
    ST, YE, T, DK = 0x8E969A, 0xD6AC30, 0x7A5C40, 0x2C2E32; s.stand(-2.5, -4.2)
    with s.at(-2.5, -.3, -4.2):
        footing(s, 3.1, 3.1, .5, -1.7, 'rubble', 0x98928A, door=(0, -2.0, .46, 1.1), vents=(('x', -.8), ('x', .8), ('z', 0), ('-z', 0)))
        if s.q:         # a window in its back
            s.box(1.515, 1.45, 0, .03, .66, .8, 'plain', 0x1C2630, bottom=True)
            for y in (1.39, 2.1): s.box(1.54, y, 0, .08, .07, .98, 'timber', k(T, .75), bottom=True)
            for z in (-.44, 0, .44): s.box(1.54, 1.45, z, .06, .66, .08 if z else .035, 'timber', k(T, .75), bottom=True)
        n = (1, 7, 11)[s.q]
        for i in range(n):
            h = 2.3/n
            if s.q == 0: s.box(0, .5, 0, 3, 2.3, 3, 'dark', T); break
            y = .5+h*i; cc = k(T, s.rng(('lb', i)).uniform(.88, 1.12))
            for z in (-1.5, 1.5): s.box(0, y, z*.99, 3, h-.004, .05, 'dark', cc, grain='x', bottom=True)
            s.box(1.485, y, 0, .05, h-.004, 3, 'dark', cc, grain='z', bottom=True)
            for a, b in ((-1.5, -.47), (.47, .68 if 1.35 < y < 2.15 else 1.5), (1.32, 1.5) if 1.35 < y < 2.15 else (0, 0)):
                if b > a and not (a == -1.5 and False): s.box(-1.485, y, (a+b)/2, .05, h-.004, b-a, 'dark', cc, grain='z', bottom=True)
            if y > 2.25: s.box(-1.485, y, 0, .05, h-.004, .94, 'dark', cc, grain='z', bottom=True)
        if s.q:
            for x in (-1.5, 1.5):
                for z in (-1.5, 1.5): s.box(x, .5, z, .14, 2.32, .14, 'timber', k(T, .85), ch=.015)
            for i in range(5): s.box(-1.5, .5, -.36+.18*i, .05, 1.9-.12, .172, 'painted-planks', k(0xA8382E, (1, .94, 1.04, .97, 1)[i]), grain='y')
            for z in (-.49, .49): s.box(-1.53, .5, z, .08, 1.9, .09, 'timber', k(T, .8))
            s.box(-1.53, 2.28, 0, .08, .1, 1.1, 'timber', k(T, .8), bottom=True); s.box(-1.75, .3, 0, .5, .16, 1.1, 'stone', 0x98928A); s.box(-1.56, 1.35, .36, .06, .03, .03, 'steel', GALV)
            s.box(-1.535, 1.42, 1.0, .07, .06, .8, 'timber', k(T, .75), bottom=True); s.box(-1.525, 2.2, 1.0, .06, .06, .8, 'timber', k(T, .75), bottom=True)
            for z in (.63, 1.0, 1.37): s.box(-1.56, 1.48, z, .03, .74, .04 if z != 1.0 else .025, 'timber', k(T, .75))
        else: s.box(-1.51, .5, 0, .05, 1.8, .9, 'painted-planks', 0xA8382E)
        s.box(-1.52, 1.5, 1.0, .06, .7, .6, 'glow', 0xBC8C44)
        with s.at(0, 0, 0, PI/2): roof(s, 2.8, 1.9, .9, 3.8, 'shingles', 0x6A5A4E, courses=6, ridgeat=.55 if s.q == 1 else .3, th=.025, wood=T, rafters=5 if s.q == 1 else 8, gable=T, gablemat='dark-z' if False else 'dark', gw=1.5, gz=1.48, key='hut', snow=.2 if snow else 0)
    for z in (-2.3, 2.3):
        s.stand(0, z); s.lathe(0, -.3, z, [(.15, 0), (.13, 4.75)], 12, 'steel', ST)
        if s.q: s.lathe(0, 0, z, [(.26, -.1), (.26, .03), (.15, .03)], 12, 'steel', k(ST, .9), cap=False); [s.lathe(.21*math.cos(a), .03, z+.21*math.sin(a), [(.025, 0), (.025, .04)], 6, 'steel', 0x6E7478) for a in (.4, 1.97, 3.54, 5.1)]; s.beam((0, 3.7, z), (0, 4.5, z*.68), .1, .1, 'steel', ST)
    s.base(); s.box(0, 4.5, 0, .34, .34, 5, 'steel', ST, ch=.02, bottom=True); sheave(s, 0, 4.15, 0, 1.9, .22, YE)
    if s.q: s.lathe(0, 4.84, 0, [(.34, 0), (.34, .3), (.26, .36), (.26, .52), (0, .54)], 14, 'steel', 0x4A7286); s.box(.42, 4.84, .5, .5, .3, .7, 'steel', 0x6E7478, ch=.03); s.box(-.18, 4.58, -1.4, .02, .18, .9, 'steel', 0xE4E0D4, bottom=True); s.text('LIFT', (-.191, 4.67, -1.4), (0, 0, 1), (0, 1, 0), .11, 'plain', 0xA8382E)
    PX = (22, 46, 70, 94); RP = [(0, 4.26)]+[(x, 8.2) for x in PX]; CH = ((7.7, 1, 5.64), (15.4, -1, 7.02), (37.6, 1, 8.2), (31.6, -1, 8.2), (54.4, 1, 8.2), (62.8, -1, 8.2), (85.6, 1, 8.2), (79.6, -1, 8.2))
    for sd in (-1, 1):
        pts = sorted(RP+[(x, y) for x, e, y in CH if e == sd]); s.tube([(x, y, sd*1.9) for x, y in pts], .022 if s.q else .03, (3, 4, 6)[s.q], 'drape', DK, exact=True, caps=(False, False))
    for x in PX:
        s.stand(x, 0); s.lathe(x, -.4, 0, [(.5, 0), (.5, .5), (.46, .55)], 12, 'concrete', 0xA09C94) if s.q else None; s.lathe(x, -.4, 0, [(.34, 0), (.2, 8.95)], 12, 'steel', ST)
        s.box(x, 8.36, 0, .22, .26, 4.4, 'steel', ST, ch=.02, bottom=True)
        if s.q:
            for i in range(14 if s.q == 1 else 22): s.tube([(x-.3+.008*i, 1.6+i*(.46 if s.q == 1 else .29), -.16)]+([(x-.38+.008*i, 1.6+i*.29, 0)] if s.q == 2 else [])+[(x-.3+.008*i, 1.6+i*(.46 if s.q == 1 else .29), .16)], .012, 3 if s.q == 1 else 4, 'steel', 0x7A8286, exact=True, caps=(False, False))
            s.box(x, 8.62, 0, .9, .03, .5, 'steel', 0x7A8286, bottom=True) if x != 94 else None; s.box(x-.33, 2.6, 0, .02, .3, .24, 'steel', 0xE4E0D4, bottom=True); s.text(str(PX.index(x)+1), (-.342+x, 2.75, 0), (0, 0, 1), (0, 1, 0), .18, 'plain', 0x26282A)
        for sd in (-1, 1):
            z = sd*1.9; s.beam((x-.5, 8.13, z), (x+.5, 8.13, z), .05, .1, 'steel', 0x4A5054) if s.q else None
            if s.q: s.beam((x, 8.14, z), (x, 8.4, z), .09, .05, 'steel', 0x4A5054); [s.lathe(x+u, 8.085, z-.05, [(0, 0), (.1, 0), (.1, .1)], 8, 'rubber', DK, axis=(0, 0, 1)) for u in ((-.4, 0, .4) if s.q == 1 else (-.42, -.14, .14, .42))]
        if x == 94: sheave(s, x, 8.62, 0, 1.9, .2, YE)
    for x, sd, y in CH: chair(s, x, y, sd*1.9, sd)
    RD = 0xB8382C
    for x in (-4.5, -1.2):
        for z in (1.5, 3.2): s.stand(x, z); s.lathe(x, -.2, z, [(.032, 0), (.032, 1.3)], 8, 'painted-metal', RD); s.ball(x, 1.13, z, .045, RD, mat='painted-metal', sub_=1 if s.q == 2 else 0); s.lathe(x, 0, z, [(.09, 0), (.09, .015)], 8, 'steel', GALV)
    s.base()
    for z in (1.5, 3.2):
        for y in (.5, .92) if s.q else (.92,): s.tube([(-4.5, y, z), (-1.2, y, z)], .026, 7, 'drape-steel', RD)
    for i in range(3):
        x, z = 6+i*7, 4.5+i; s.stand(x, z); s.lathe(x, -.2, z, [(.035, 0), (.035, 1.55), (.035, 1.55), (.035, 1.75), (.03, 1.9)], 8, 'plain', 0xD8702C, cols=[0xD8702C, 0xD8702C, DK, DK, DK]); s.lathe(x-.045, 1.38, z, [(.16, 0), (.16, .015)], 14, 'steel', 0x2E6A9A, axis=(-1, 0, 0)) if s.q else None
    if snow:
        s.stand(-5.2, -1.2)
        for z in (-2.2, -.2): s.tube([(-5.2, -.1, z), (-5.2, .97, z)], .032, 8, 'steel', ST); s.beam((-5.32, .02, z), (-5.0, .02, z), .06, .05, 'steel', ST)
        s.tube([(-5.2, .94, -2.3), (-5.2, .94, -.1)], .032, 8, 'steel', ST); s.tube([(-5.2, .35, -2.25), (-5.2, .35, -.15)], .022, 6, 'steel', ST)
        for i, cc in enumerate((0xB8382C, 0x3A7EA8, 0xD0B040, 0x3E8A68)):
            for e in (-.045, .045):
                z = -1.2+i*.45-.7+e; pts = [(-5.31, 0), (-5.285, .3), (-5.255, 1.0), (-5.24, 1.5), (-5.255, 1.62), (-5.3, 1.69)]
                if s.q < 2: pts = [pts[0], pts[3], pts[-1]] if s.q else [pts[0], pts[-1]]
                for p, q in zip(pts, pts[1:]): [s.face('steel', [(p[0]+a, p[1], z+b), (p[0]+c_, p[1], z+d), (q[0]+c_, q[1], z+d), (q[0]+a, q[1], z+b)], k(cc, sh)) for a, b, c_, d, sh in ((-.007, -.0375, -.007, .0375, 1), (.007, .0375, .007, -.0375, .8), (.007, -.0375, -.007, -.0375, .7), (-.007, .0375, .007, .0375, .7))[:4 if s.q else 1]]
                if s.q: s.box(-5.285, .52, z, .045, .3, .05, 'plain', DK, bottom=True)
            if s.q: s.tube([(-5.3, .02, -1.2+i*.45-.56), (-5.25, 1.2, -1.2+i*.45-.56)], .008, 5, 'steel', GALV)
        s.stand(0, 0); s.snowbox(0, 4.84 if s.q == 0 else 4.835, 1.55, .32, 1.7, .1, key='g1'); [(s.stand(x, 0), s.snowbox(x, 8.62, e*1.5, .22, 1.3, .07, key=(x, e))) for x in PX[:3] for e in (-1, 1)]
        if s.q: s.stand(-2.5, -5.85); s.mound(-2.5, -5.75, 1.5, .5, .4, 'snow', 0xEEF3F9, key='dr', rings=3)

def snow_cat(s):
    RD, DK, ST = 0xA8342C, 0x2A2C30, 0x9CA2A6; s.base()
    with s.at(0, 0, 0, -.14):
        for e in (-1, 1):       # the tracks: a belt round its wheels, aluminium cleats across it
            X = e*1.3; prof = []; n = (4, 8, 14)[s.q]
            for i in range(n+1): a = -PI/2-PI*i/n; prof.append((1.72+.36*math.cos(a)*-1*-1, .42+.42*math.sin(a))) if False else None
            pts = []
            for zc, yc, r, a0 in ((1.72, .44, .4, -PI/2), (-1.85, .5, .38, PI/2)):
                for i in range(n+1): a = a0+PI*i/n; pts.append((zc+r*math.cos(a), yc+r*math.sin(a)))
            # ground run is from the rear sprocket forward: flatten it to y .02
            pts = [(z, max(.03, y)) for z, y in pts]; m = len(pts); w = .74
            for i in range(m):
                (z0, y0), (z1, y1) = pts[i], pts[(i+1) % m]; q = [(X-w/2, y0, z0), (X+w/2, y0, z0), (X+w/2, y1, z1), (X-w/2, y1, z1)]; s.face('rubber', q[::-1], DK)
                if s.q: s.face('rubber', [(v[0], v[1]*.94+.03, v[2]*.985) for v in q], k(DK, .6))
            L = 0; seg = []
            for i in range(m): p, q = pts[i], pts[(i+1) % m]; l = math.hypot(q[0]-p[0], q[1]-p[1]); seg.append((L, l, p, q)); L += l
            K = 0 if s.q == 0 else 46 if s.q == 1 else 70
            for i in range(K):
                t = (i+.5)/K*L; l0, l, p, q = next(x for x in seg if x[0] <= t <= x[0]+x[1]+1e-9); f = (t-l0)/l; z, y = p[0]+(q[0]-p[0])*f, p[1]+(q[1]-p[1])*f; nz, ny = (q[1]-p[1])/l, -(q[0]-p[0])/l
                if y < .06: ny, nz = 0, 0
                s.beam((X-w/2-.02, max(.02, y+ny*.02), z+nz*.02), (X+w/2+.02, max(.02, y+ny*.02), z+nz*.02), .045, .045, 'steel', 0xA4AAAC, up=(0, ny or 1, nz))
            if s.q:
                for z, r in ((-1.85, .3), (-1.0, .27), (-.3, .27), (.4, .27), (1.1, .27), (1.72, .32)): s.lathe(X-.1*1-.2, max(.36, r+.09), z, [(0, 0), (r*.4, 0), (r*.5, .04), (r*.78, .04), (r*.8, 0), (r, 0), (r, .4), (r*.8, .4), (r*.78, .36), (r*.5, .36), (r*.4, .4), (0, .4)], 14, 'steel', 0x3E4246 if r < .3 else ST, axis=(1, 0, 0), cap=False)
            else: s.face('rubber', [(X+e*w/2, y, z) for z, y in (pts if e < 0 else pts[::-1])], 0x35383C)
            s.box(X, .88, .1, .8, .06, 3.5, 'steel', 0x3A3E42, ch=.02, bottom=True)
        # The hull, sloping up at the nose, its engine deck and grilles, the bed.
        s.box(0, .42, .1, 1.7, .5, 3.7, 'steel', DK); s.box(0, .9, .95, 1.96, .42, 2.0, 'painted-metal', RD, ch=.05); s.box(0, .9, -1.5, 1.9, .34, .9, 'painted-metal', RD, ch=.08, taper=.94)
        s.box(0, 1.32, 1.05, 1.7, .34, 1.5, 'painted-metal', k(RD, .96), ch=.06)
        if s.q:
            for e in (-1, 1):
                for i in range(5): s.box(e*.857, 1.37+i*.05, 1.1, .012, .022, .8, 'plain', 0x17181A, bottom=True)
            s.lathe(.62, 1.6, 1.5, [(.06, 0), (.06, .6), (.075, .62), (.075, .75), (.05, .75)], 10, 'steel', 0x6E7276); s.lathe(-.6, 1.6, 1.4, [(.11, 0), (.11, .22), (.13, .24), (.13, .32), (0, .36)], 12, 'steel', DK)
        # The cab: a glasshouse on pillars, leaning screen, a pale roof with its lamps.
        zf, zb, y0, ys, yt = -1.52, .12, 1.22, 1.62, 2.44; hw, tw = 1.0, .9; F = [(-hw, y0, zf-.05), (hw, y0, zf-.05), (hw, y0, zb), (-hw, y0, zb)]; S = [(-hw, ys, zf), (hw, ys, zf), (hw, ys, zb), (-hw, ys, zb)]; R = [(-tw, yt, zf+.3), (tw, yt, zf+.3), (tw, yt, zb-.04), (-tw, yt, zb-.04)]
        for i in range(4):
            j = (i+1) % 4; s.face('painted-metal', [F[j], F[i], S[i], S[j]], RD); s.face('glass', [S[j], S[i], R[i], R[j]], [0x2A3A44, 0x2A3A44, 0x4A606C, 0x4A606C])
        s.face('painted-metal', F, DK)
        P = lambda a, b, r=.045: s.tube([a, b], r, 6, 'painted-metal', RD)
        if s.q:
            for i in range(4): P(S[i], R[i]); P(S[i], S[(i+1) % 4], .035)
            for e in (-1, 1): P((e*hw, y0, -.62), (e*hw, ys, -.62), .02); P((e*hw, ys, -.62), (e*tw, yt, -.62), .035); s.box(e*1.01, 1.42, -.45, .03, .03, .14, 'plain', DK, bottom=True); s.box(e*1.2, 1.7, -1.45, .06, .3, .16, 'plain', DK, ch=.02, bottom=True); s.tube([(e*.98, 1.65, -1.45), (e*1.2, 1.72, -1.45)], .014, 5, 'steel', DK)
            for x in (-.35, .4): s.beam((x, ys+.03, zf-.02), (x+.25, 2.15, zf+.17), .015, .02, 'plain', 0x141516)
        s.box(0, yt, -.57, 2.02, .1, 1.62, 'painted-metal', 0xE4E1D8, ch=.045, bottom=True)
        if s.q:
            for x in (-.72, -.42, .02, .3): s.lathe(x, yt+.1, -1.3, [(.03, 0), (.03, .03)], 6, 'steel', DK); s.lathe(x, yt+.17, -1.28, [(.05, 0), (.075, .05), (.08, .09)], 10, 'steel', DK, axis=(0, 0, -1)); s.disc((x, yt+.17, -1.372), (0, 0, -1), .072, 10, 0xE8E6DA, mat='glass')
            s.tube([(-.85, yt+.1, -.1), (-.85, yt+.28, -.05)], .008, 4, 'plain', DK)
        s.lathe(.6, 2.545, -.7, [(.08, 0), (.08, .02), (.07, .1), (.045, .135), (0, .145)], 10, 'glow-1.6', 0xFF8A20); s.lathe(.6, yt+.09, -.7, [(.09, 0), (.09, .03)], 10, 'plain', DK)
        # The blade, curved, wings at its ends, on its arms and rams; the tiller and its comb behind.
        n = (2, 6, 10)[s.q]; pr = [(-2.62-.16*math.cos(t), .5+.47*math.sin(t)) for t in [(-1.3+2.5*i/n) for i in range(n+1)]]; pr = [(-2.98+(-2.62-z)*-1.0+.0-.0, y) for z, y in pr] if False else [(-2.78+.17*math.cos(-1.3+2.5*i/n), .52+.47*math.sin(-1.3+2.5*i/n)) for i in range(n+1)]
        def bl(x0, x1, dz0, dz1, cc):
            for (za, ya), (zb_, yb) in zip(pr, pr[1:]):
                q = [(x0, ya, za+dz0), (x1, ya, za+dz1), (x1, yb, zb_+dz1), (x0, yb, zb_+dz0)]; s.face('steel', q[::-1], cc); s.face('steel', [add(v, (0, 0, .03)) for v in q], k(cc, .7))
        bl(-1.35, 1.35, 0, 0, 0xB07A2C if False else ST); bl(-1.95, -1.35, -.22, 0, ST); bl(1.35, 1.95, 0, -.22, ST)
        for x0, x1 in ((-1.95, 1.95),): s.beam((x0+.55, .07, pr[0][0]+.01), (x1-.55, .07, pr[0][0]+.01), .03, .1, 'steel', 0x6A6E72); s.tube([(x0, pr[-1][1], pr[-1][0]-.21), (-1.35, pr[-1][1], pr[-1][0]+.01), (1.35, pr[-1][1], pr[-1][0]+.01), (x1, pr[-1][1], pr[-1][0]-.21)], .03, 6, 'steel', RD)
        for x in (-.62, .62):
            s.beam((x, .55, -1.7), (x, .5, -2.6), .12, .16, 'steel', DK)
            if s.q: s.tube([(x*.7, .95, -1.85), (x*.75, .78, -2.25)], .045, 8, 'steel', RD); s.tube([(x*.75, .78, -2.25), (x*.8, .68, -2.6)], .025, 6, 'steel', 0xC8CCCE)
        for x in (-.5, .5): s.beam((x, .62, 1.9), (x, .5, 2.45), .1, .12, 'steel', DK)
        s.lathe(-1.8, .42, 2.62, [(.26, 0), (.26, 3.6)], 10, 'painted-metal', 0xC79A34, axis=(1, 0, 0)); s.beam((-1.8, .66, 2.5), (1.8, .66, 2.5), .14, .12, 'painted-metal', DK)
        m = 1 if s.q == 0 else 9
        for i in range(m): w = 3.6/m; x = -1.8+w*(i+.5); a, b = (x-w/2+.01, .36, 2.84), (x+w/2-.01, .36, 2.84); q = [a, (a[0], .04, 3.2), (b[0], .04, 3.2), b]; s.face('rubber', q, 0x35383C); s.face('rubber', [add(v, (0, -.02, 0)) for v in q][::-1], 0x26282A)
        if s.q: [s.box(e*1.0, .98, 1.98, .12, .08, .03, 'plain', 0xA82A22, bottom=True) for e in (-.8, .8)]; [s.disc((e*.72, 1.08, -1.955), (0, 0, -1), .08, 10, 0xE8E6DA, mat='glass') for e in (-1, 1)]
    for i in range(5):
        z = -1.4+i*.13; s.stand(2.9, z); y = .055+(i % 2)*.075; cc = 0xCE6A2C if i % 2 == 0 else 0x3A7EA8
        s.lathe(1.72, y, z, [(.034, 0), (.034, 1.9), (.034, 1.9), (.034, 2.1), (.034, 2.1), (.03, 2.36)], 8, 'plain', cc, axis=(1, 0, 0), cols=[cc, cc, 0xE4E0D4, 0xE4E0D4, cc, cc])
    s.stand(2.8, 1.2); drum(s, 2.8, 1.2, 0x33607E)
    if s.q: s.snowcap(2.8, .88, 1.2, .275, .06)

def drum(s, x, z, col, r=.285, h=.88):
    """A steel drum: rolled hoops, chimes, a bung in its lid."""
    s.lathe(x, 0, z, [(r*.97, 0), (r, .015), (r*.98, .04), (r*.98, h*.31), (r*1.03, h*.335), (r*.98, h*.36), (r*.98, h*.64), (r*1.03, h*.665), (r*.98, h*.69), (r*.98, h-.035), (r, h-.012), (r*.96, h), (r*.94, h-.02), (0, h-.02)] if s.q else [(r, 0), (r, h)], 16, 'worn', col, cap=s.q == 0)
    if s.q: s.lathe(x+.13, h-.02, z, [(.03, 0), (.03, .018)], 8, 'steel', GALV)

def snowman(s):
    g = s.rng('sm'); s.base(); SN = 0xF0F4F9
    def lump(x, y, z, r, ry, key, sb=None):
        V, F = ico(sb if sb is not None else (1, 3, 3)[s.q]); p = [s.rng((key, i)).uniform(0, 6) for i in range(6)]
        W = [(x+v[0]*r*(1+.03*math.sin(4*v[1]+3*v[0]+p[0])+.008*math.sin(7*v[2]+p[1])), y+v[1]*ry*(1+.025*math.sin(5*v[0]+p[2])), z+v[2]*r*(1+.03*math.sin(3*v[1]+4*v[2]+p[3]))) for v in V]
        for f in F: s.face('snow', [W[i] for i in f], [k(SN, .92+.07*V[i][1]) for i in f])
    lump(0, .45, 0, .56, .5, 'a'); lump(0, 1.13, 0, .41, .38, 'b'); lump(0, 1.7, 0, .275, .265, 'c')
    if s.q: s.mound(0, 0, .66, .66, .16, 'snow', SN, key='foot', n=16, rings=3, edge=.05)
    s.lathe(-.25, 1.71, 0, [(.045, 0), (.042, .03), (.036, .1), (.026, .19), (.012, .28), (0, .3)], 9, 'plain', 0xD0702E, axis=(-1, -.06, .04), cols=[k(0xD0702E, f) for f in (.8, .95, 1.05, .95, 1.05, 1)])
    CO = 0x222225
    if s.q:
        for z in (-.095, .095): s.rock(-.252, 1.785, z, .032, .034, .034, 'plain', CO, key=z, sub_=1, cuts=5)
        for i in range(6): a = -.75+1.5*i/5; s.rock(-.255+.03*abs(a), 1.575+.055*abs(a)**1.4, .13*a/.75, .018, .018, .02, 'plain', CO, key=('m', i), sub_=0, cuts=4)
        for i, (y, x) in enumerate(((1.28, -.385), (1.12, -.41), (.96, -.385))): s.rock(x, y, 0, .028, .036, .036, 'plain', CO, key=('b', i), sub_=1, cuts=5)
    with s.at(0, 1.915, 0, .3, tilt=.0, roll=.06):       # a battered top hat, a band round it
        s.lathe(0, 0, 0, [(.0, -.01), (.3, -.005), (.315, .012), (.3, .024), (.175, .024), (.165, .1), (.17, .21), (.178, .25), (.165, .262), (0, .255)] if s.q else [(.3, 0), (.3, .03), (.17, .03), (.17, .26)], 16, 'canvas', 0x2E2E33, cap=s.q == 0); s.lathe(0, .026, 0, [(.178, 0), (.171, .065)], 16, 'cloth', 0x9A332C, cap=False) if s.q else None
        if s.q: s.snowcap(0, .262, 0, .16, .035)
    RD = 0xA8362E       # the scarf, wound once, its ends hanging
    n = (8, 16, 26)[s.q]
    for i in range(n):
        a, b = 2*PI*i/n, 2*PI*(i+1)/n
        def Q(t, r, y): return (r*math.cos(t), y+.02*math.sin(2*t), r*math.sin(t))
        cc = RD if i % 4 < 2 or s.q == 0 else 0xD9CDB8
        for (r0, y0), (r1, y1) in zip(((.27, 1.4), (.345, 1.42), (.345, 1.49)), ((.345, 1.42), (.345, 1.49), (.26, 1.53))): s.face('cloth', [Q(b, r0, y0), Q(a, r0, y0), Q(a, r1, y1), Q(b, r1, y1)], cc)
    for j, (z, L, dz) in enumerate(((.1, .46, .05), (.02, .34, -.03))):
        m = (1, 5, 9)[s.q]; p = [(-.36-.05*math.sin(t*2)*0-.035*t-(.03 if j else .0), 1.47-L*t, z+dz*t) for t in [i/m for i in range(m+1)]]
        for i in range(m): cc = RD if (i+j) % 2 == 0 else 0xD9CDB8; a, b = p[i], p[i+1]; q = [(a[0], a[1], a[2]-.06), (b[0], b[1], b[2]-.06), (b[0], b[1], b[2]+.06), (a[0], a[1], a[2]+.06)]; s.face('cloth', q, cc); s.face('cloth', [add(v, (.022, 0, 0)) for v in q][::-1], k(cc, .8))
        if s.q:
            for i in range(6): e = p[-1]; zz = e[2]-.055+.022*i; s.face('cloth', [(e[0], e[1], zz-.008), (e[0], e[1]-.06, zz), (e[0], e[1], zz+.008)], RD)
    for e in (-1, 1):       # twig arms
        W = 0x5E4C3A; s.tube([(0, 1.2, e*.33), (-.02, 1.32, e*.62), (-.01, 1.5, e*.83), (.0, 1.6, e*1.0)], [.018, .016, .012, .006], 6, 'logs', W, wob=.1, key=e)
        for p, q in (((-.012, 1.45, e*.78), (-.06, 1.64, e*.86)), ((-.01, 1.5, e*.83), (.05, 1.52, e*.99)), ((-.018, 1.34, e*.65), (-.07, 1.34, e*.78))): s.tube([p, q], [.01, .004], 4, 'logs', W)
    for i, (x, z, r) in enumerate(((.9, -1.1, .5), (1.3, .9, .46))): s.stand(x, z); s.mound(x, z, r*.98, r*1.15, .32, 'snow', SN, key=i, n=16, rings=5, edge=.1); lump(x-r*.55, .1, z-r*.6, .13, .12, ('sb', i), 1) if s.q else None

def cross_(s, snow):
    I = 0x7A6A58; s.beam((0, .5, 0), (0, 5.2, 0), .21, .21, 'timber', I, up=(0, 0, 1), ch=.03, ends=k(I, 1.1)); s.beam((-.0, 4.0, -1.15), (0, 4.0, 1.15), .2, .2, 'timber', k(I, 1.04), ch=.03)
    if s.q:
        for e in (-1, 1): s.beam((-.11, 3.62, e*.0), (-.11, 3.98, e*.36), .012, .06, 'iron', IRON) if False else None
        s.box(0, 3.86, 0, .23, .28, .28, 'iron', 0x4A4640, bottom=True, ch=.015); s.box(0, 5.2, 0, .25, .03, .25, 'steel', 0x6A6E70, bottom=True)
        for e in (-1, 1): s.box(0, 3.89, e*1.13, .22, .22, .05, 'iron', 0x4A4640, bottom=True)
        for a in range(4): t = a*PI/2; s.beam((.115*math.cos(t), .7, .115*math.sin(t)), (.115*math.cos(t), 1.5, .115*math.sin(t)), .02, .08, 'iron', 0x4A4640, up=(math.sin(t), 0, math.cos(t)))
    s.box(-.2, 1.6, 0, .18, .3, .36, 'steel', 0x9AA0A2, ch=.02, bottom=True); s.box(-.2, 1.9, 0, .22, .025, .4, 'steel', 0x868C8E, bottom=True)       # the summit book's box
    if s.q: s.box(-.296, 1.76, 0, .012, .03, .07, 'steel', 0x4A4640, bottom=True)
    if snow: s.snowbox(0, 4.1, -.62, .18, 1.0, .09, key='x1'); s.snowbox(0, 4.1, .62, .18, 1.0, .09, key='x2'); s.snowbox(0, 5.23, 0, .2, .2, .09, key='x3'); s.snowbox(-.2, 1.92, 0, .2, .36, .06, key='x4')

def pass_stone(s, x, z, h, r0, r1, words, col=0xB4B0A6, plate=True, mat='granite'):
    """A dressed stone obelisk, its plate to the road."""
    s.lathe(x, -.2, z, [(r0*1.18, 0), (r0*1.18, .28), (r0*1.08, .32)] if s.q else [(r0, 0), (r0, .3)], 4, mat, k(col, .95), twist=PI/4, exact=True); s.lathe(x, .1, z, [(r0, 0), (r1, h-.1-r1)], 4, mat, col, twist=PI/4, exact=True, cap=False); s.lathe(x, h-r1, z, [(r1, 0), (r1*.94, .02), (0, r1)], 4, mat, k(col, 1.06), twist=PI/4, exact=True)

def summit_alpine(s, snow=False):
    s.base(); g = s.rng('sa'); R = 0x8C877E; sn = .1 if snow else None
    s.rock(0, .3, 0, 1.28, 1.08, 1.22, 'rock', R, key='A', sink=-.45, snow=sn, rough=.06, cuts=11); s.rock(-.35, .85, -.25, .5, .38, .55, 'rock', k(R, 1.06), key='A2', snow=sn, sub_=(0, 2, 3)[s.q], cuts=8)
    for i in range(5 if s.q else 0): a = i*1.26+.4; s.rock(.42*math.cos(a), 1.02, .42*math.sin(a), .24, .2, .26, 'rock', k(R, g.uniform(.9, 1.1)), key=('ft', i), sub_=1, cuts=6, snow=.03 if snow else None)
    cross_(s, snow)
    for e in (-1, 1): s.tube([(.02, 3.6, e*.1), (1.8, 0, e*2.2)], .012, 5, 'drape-steel', 0x7E868A, caps=(False, False)); s.tube([(1.8, -.02, e*2.2), (1.72, .14, e*2.1)], .022, 5, 'drape-steel', 0x4A4640)
    s.stand(-1.1, .8); s.rock(-1.1, .2, .8, .74, .62, .8, 'rock', k(R, 1.02), key='B', sink=-.3, snow=sn); s.stand(.9, -.9); s.rock(.9, .25, -.9, .88, .7, .88, 'rock', k(R, .94), key='C', sink=-.35, snow=sn)
    s.stand(-2.6, 1.8); pass_stone(s, -2.6, 1.8, 1.6, .36, .27, '')
    s.box(-2.845, .55, 1.8, .03, .42, .34, 'steel', 0x2C2E30, ch=.008, bottom=True)
    s.text('2140', (-2.861, .8, 1.8), (0, 0, 1), (0, 1, 0), .12, 'plain', 0xDDD6C4, w=.27); s.text('PASS', (-2.861, .64, 1.8), (0, 0, 1), (0, 1, 0), .07, 'plain', 0xDDD6C4, w=.2)
    if snow: s.snowbox(-2.6, 1.42, 1.8, .24, .24, .08, key='ps') if s.q else None; s.mound(-2.6, 1.8, .55, .55, .16, 'snow', 0xEEF3F9, key='psd', rings=3)
    elif s.q: [s.grass(-2.6+dx, 1.8+dz, .14, 10, .2, key=dx) for dx, dz in ((-.35, .2), (.3, -.3))]

def summit_desert(s):
    s.base(); g = s.rng('sd'); y = -.12; r = .86; CC = (0xA0664C, 0xAC8262, 0xA8704E, 0xA07658, 0xA86A4C, 0xB08A68, 0x9A6048)
    for i in range(7):       # a cairn of flat desert stones
        h = (.36, .33, .3, .28, .26, .24, .3)[i]
        s.rock(g.uniform(-.05, .05), y+h*.52, g.uniform(-.05, .05), r*1.02, h*.72, r*g.uniform(.9, 1.02), 'rock-red', CC[i], key=('c', i), cuts=10, rough=.05, sub_=(1, 2, 3)[s.q] if i < 4 else (0, 2, 3)[s.q]); y += h*.98; r *= .83
        if s.q and i < 5:
            for j in range(3): a = g.uniform(0, 6.3); s.rock(math.cos(a)*r*.95, y-.04, math.sin(a)*r*.95, .1, .07, .12, 'rock-red', k(CC[(i+j) % 7], .95), key=('ch', i, j), cuts=5, sub_=1)
    # The surveyors' level on its tripod.
    for i in range(3):
        a = i/3*2*PI; f = (2+.7*math.cos(a), 0, 1.5+.7*math.sin(a)); t = (2+.05*math.cos(a), 1.56, 1.5+.05*math.sin(a)); m = lerp(f, t, .42); u = (-math.sin(a)*.035, 0, math.cos(a)*.035)
        for e in (-1, 1) if s.q else (0,): s.beam(add(m, mul(u, e)), add(t, mul(u, e)), .02, .028, 'drape-timber', 0xC09A5A)
        s.beam(f, lerp(f, t, .6), .028, .028, 'drape-timber', 0xB08A4E)
        if s.q: s.tube([add(f, (0, -.03, 0)), lerp(f, t, .08)], [.006, .022], 6, 'drape-steel', 0x6E7276); s.beam(add(m, mul(u, -1.5)), add(m, mul(u, 1.5)), .03, .05, 'drape-steel', 0xC8A030)
    s.stand(2, 1.5); s.lathe(2, 1.55, 1.5, [(.085, 0), (.085, .025), (.055, .03), (.055, .06), (.075, .065), (.075, .085)], 12, 'steel', 0x3A3E42)
    with s.at(2, 1.64, 1.5, .5):
        Y = 0xC79A2C; s.box(0, 0, 0, .1, .13, .12, 'steel', Y, ch=.02)
        for e in (-1, 1): s.box(0, .02, e*.075, .08, .18, .035, 'steel', Y, ch=.012, bottom=True)
        s.lathe(-.13, .115, 0, [(.028, 0), (.034, .02), (.034, .1), (.042, .12), (.042, .27)], 12, 'steel', 0x33373A, axis=(1, 0, 0)); s.disc((.142, .115, 0), (1, 0, 0), .036, 10, 0x4A6472, mat='glass'); s.tube([(0, .2, -.075), (0, .225, -.05), (0, .225, .05), (0, .2, .075)], .008, 5, 'steel', 0x33373A) if s.q else None

def summit(s):
    st = 0xCFC8B8; s.base(); s.box(0, -.2, 0, .78, .3, .78, 'granite', k(st, .95), ch=.03) if s.q else None; pass_stone(s, 0, 0, 2.4, .47, .33, '', st)
    s.box(-.315, .9, 0, .03, .5, .38, 'steel', 0x2C2E30, ch=.01, bottom=True); s.text('SUMMIT', (-.331, 1.28, 0), (0, 0, 1), (0, 1, 0), .065, 'plain', 0xDDD6C4, w=.3); s.text('486', (-.331, 1.1, 0), (0, 0, 1), (0, 1, 0), .16, 'plain', 0xDDD6C4, w=.28)
    s.stand(-1.6, -2.2); n = 16 if s.q else 8         # the toposcope: a drum of stone, a bronze dial on it
    s.lathe(-1.6, -.2, -2.2, [(.6, 0), (.57, .94)], n, 'stone', k(st, .95), exact=True, cap=False); s.lathe(-1.6, .74, -2.2, [(.57, 0), (.62, .03), (.62, .12), (.6, .15), (.55, .15)], n, 'granite', st, exact=True, cap=False); s.lathe(-1.6, .86, -2.2, [(.555, 0), (.5, .035)], n, 'steel', 0x8E7A48, exact=True)
    if s.q:
        for i in range(16): a = 2*PI*i/16; r0 = .24 if i % 4 else .1; c0, s0 = math.cos(a), math.sin(a); u = (-s0*.008, 0, c0*.008); A, B = (-1.6+r0*c0, .898, -2.2+r0*s0), (-1.6+.46*c0, .898, -2.2+.46*s0); s.face('plain', [sub(A, u), add(A, u), add(B, mul(u, .3)), sub(B, mul(u, .3))], 0x4A3E26)
        s.lathe(-1.6, .895, -2.2, [(.05, 0), (.04, .03), (0, .04)], 10, 'steel', 0xA08A52); s.ring((-1.6, .896, -2.2), (0, 1, 0), .47, .006, 24, 4, 'plain', 0x4A3E26)
    s.stand(-1.2, 2.2); bench(s, -1.2, 2.2, 0, 0x957C5A, 0x33373A, slat='timber')
    if s.q: [s.grass(x, z, .16, 11, .22, key=x) for x, z in ((-.42, .3), (.35, -.45), (-1.1, -1.72), (-.95, 1.35))]

def tumbleweeds(s):
    W = 0x857866; g = s.rng('fence'); T = []
    for i, (z, dx, dz) in enumerate(((-2, -.14, -.05), (0, -.1, .06), (2, -.05, -.06))): s.stand(.4, z); s.beam((.4, -.2, z), (.4+dx, 1.2, z+dz), .1, .1, 'timber', k(W, g.uniform(.9, 1.1)), up=(0, 0, 1), ch=.015, jit=.006); T.append((dx, dz)); s.grass(.42, z, .14, 14, .24, key=i, col=0xA89A60, dry=.9)
    s.base()
    for y in (.35, .62, .9) if s.q else (.9,):
        for i, a in enumerate((-2, 0)):
            t = (y+.2)/1.4; A = (.4+T[i][0]*t-.055, y, a+T[i][1]*t); B = (.4+T[i+1][0]*t-.055, y+.01, a+2+T[i+1][1]*t); m = 6; sag = .05 if y < .9 else .03; P = [add(lerp(A, B, j/m), (0, -4*sag*(j/m)*(1-j/m), 0)) for j in range(m+1)]
            s.tube(P if s.q else [A, B], .0055, 3, 'drape', 0x6A5444, caps=(False, False), exact=True)
            if s.q:
                for j in range(9 if s.q == 1 else 14):
                    u = (j+.5)/(9 if s.q == 1 else 14); p = add(lerp(A, B, u), (0, -4*sag*u*(1-u), 0))
                    for q in range(2): b = g.uniform(0, 3.1); d = (.028*math.cos(b), .028*math.sin(b), .008*(1 if q else -1)); s.tube([sub(p, d), add(p, d)], .0035, 3, 'drape', 0x7A6250, caps=(False, False), exact=True)
    for i, (dx, dz) in enumerate(T):
        s.stand(.4, -2+2*i)
        for y in (.35, .62, .9) if s.q else (): t = (y+.2)/1.4; s.beam((.4+dx*t-.062, y-.012, -2+2*i+dz*t), (.4+dx*t-.045, y+.012, -2+2*i+dz*t), .03, .008, 'steel', 0x6A6460)

def way_sign(s, snow=False):
    s.base(); Y = 0xD6B032; H = 2.6; P = .035
    s.lathe(0, -.2, 0, [(P, 0), (P, H+.2)], 10, 'steel', GALV); s.lathe(0, H, 0, [(P+.006, 0), (P+.006, .03), (.02, .055), (0, .06)], 10, 'steel', 0x4A4E50)
    for i, (a, w, L) in enumerate(((-.0, 'HOCHALP', .98), (PI/2+.0, 'SEELI', .98), (-PI/2, 'PASSHUT', .98))):
        y = 2.42-i*.21
        with s.at(0, y, 0, a):
            t = .011; pr = [(.045, -.085), (L-.11, -.085), (L, 0), (L-.11, .085), (.045, .085)]
            for sd in (1, -1): q = [(u, v, sd*t+.0) for u, v in pr]; s.face('painted-planks-x', q if sd > 0 else q[::-1], Y); q = [(L-.18, -.085, sd*(t+.001)), (L-.11, -.085, sd*(t+.001)), (L, 0, sd*(t+.001)), (L-.11, .085, sd*(t+.001)), (L-.18, .085, sd*(t+.001))]; s.face('plain', q if sd > 0 else q[::-1], 0xE4E0D4); r = [(L-.155, -.085, sd*(t+.002)), (L-.135, -.085, sd*(t+.002)), (L-.025, 0, sd*(t+.002)), (L-.135, .085, sd*(t+.002)), (L-.155, .085, sd*(t+.002)), (L-.05, 0, sd*(t+.002))]; [s.face('plain', f if sd > 0 else f[::-1], 0xB8382C) for f in ([r[0], r[1], r[2], r[5]], [r[5], r[2], r[3], r[4]])]; s.text(w, (.4, 0, sd*t), (sd, 0, 0), (0, 1, 0), .085, 'plain', 0x232526, w=.58, off=.003)
            for j in range(5): p, q = pr[j], pr[(j+1) % 5]; s.face('painted-planks-x', [(p[0], p[1], t), (p[0], p[1], -t), (q[0], q[1], -t), (q[0], q[1], t)], k(Y, .8))
            if s.q: [s.lathe(0, v, 0, [(P+.008, 0), (P+.008, .025)], 10, 'steel', 0x6E7478, cap=False) for v in (-.06, .035)]; s.box(.05, -.05, 0, .05, .1, .03, 'steel', 0x6E7478)
            if snow: s.snowbox(.5, .083, 0, .82, .022, .035, key=i)
    if s.q:
        s.box(-.045, 1.45, 0, .012, .2, .15, 'steel', 0xE4E0D4, bottom=True); s.text('1865', (-.052, 1.55, 0), (0, 0, 1), (0, 1, 0), .05, 'plain', 0x232526); [s.rock(.13*math.cos(a), .0, .13*math.sin(a), .1, .08, .11, 'rock', 0x8C877E, key=a, sub_=1, cuts=5) for a in (0, 1.2, 2.4, 3.6, 4.9)]
    s.stand(.5, 1.2); s.rock(.5, .16, 1.2, .5, .42, .5, 'rock', 0x8C877E, key='blaze', cuts=8, rough=.045, sink=-.12, snow=.08 if snow else None)
    # The blaze: painted on the stone's own face to the road, white, red, white.
    s.box(.21, .04, 1.2, .3, .34, .42, 'rock', 0x8E8980, ch=.03, jit=.008, key='bf'); s.rock(.33, .28, 1.2, .3, .2, .34, 'rock', 0x8C877E, key='bt', cuts=7, sub_=(0, 2, 3)[s.q], snow=.06 if snow else None) if s.q else None
    for i, cc in enumerate((0xE4E0D4, 0xB8382C, 0xE4E0D4)): s.box(.057, .09+i*.085, 1.2+.004*i, .012, .086, .3, 'granite', cc, jit=.003, key=i, bottom=True)
    if s.q and not snow: s.grass(.12, .82, .12, 10, .2); s.grass(.85, 1.55, .14, 12, .22); s.grass(-.1, .14, .1, 8, .18)
    if snow:
        s.mound(.5, 1.2, .62, .6, .09, 'snow', 0xEEF3F9, key='bd', rings=3) if s.q else None
        s.stand(-.4, -1.3); s.lathe(-.4, -.2, -1.3, [(.036, 0), (.036, 2.1), (.036, 2.1), (.036, 2.4), (.03, 2.6)], 8, 'plain', 0xCE6A2C, cols=[0xCE6A2C, 0xCE6A2C, 0x26282B, 0x26282B, 0x26282B]); s.lathe(-.4, 1.5, -1.3, [(.038, 0), (.038, .1)], 8, 'plain', 0xE4E0D4, cap=False)
        s.mound(-.4, -1.3, .2, .2, .1, 'snow', 0xEEF3F9, key='pd', rings=2) if s.q else None

def wind_pump(s):
    ST, GV = 0x8E969A, 0xA2AAAC; Y = 1.15; H = 9.5; s.base()
    with s.at(0, 0, 0, Y):
        def leg(i, t): sx = -1 if i in (0, 3) else 1; sz = -1 if i < 2 else 1; r = 1.35*(1-t)+.22*t; return (sx*r, H*t, sz*r)
        for i in range(4):
            a, b = leg(i, -.03), leg(i, 1)         # angle iron legs
            if s.q == 0: s.beam(a, b, .08, .08, 'steel', ST)
            else: sx, sz = (1 if a[0] > 0 else -1), (1 if a[2] > 0 else -1); s.beam(a, b, .1, .014, 'steel', ST, up=(sx, 0, 0)); s.beam(add(a, (-sx*.045, 0, -sz*.045)), add(b, (-sx*.045, 0, -sz*.045)), .1, .014, 'steel', k(ST, .9), up=(0, 0, sz)); s.box(a[0], -.12, a[2], .3, .2, .3, 'concrete', 0xA09C92, ch=.03)
        N = 6 if s.q else 3
        for l in range(1, N+1):
            t = l/(N+.15); t0 = (l-1)/(N+.15)
            for i in range(4):
                s.beam(leg(i, t), leg((i+1) % 4, t), .045, .045 if s.q == 0 else .012, 'steel', ST)
                if s.q: s.tube([leg(i, max(t0, .012)), leg((i+1) % 4, t)], .011, 4, 'steel', k(ST, .9), caps=(False, False)); s.tube([leg((i+1) % 4, max(t0, .012)), leg(i, t)], .011, 4, 'steel', k(ST, .9), caps=(False, False))
        if s.q:         # the ladder up one leg, the platform under the head
            for i in range(26 if s.q == 1 else 34): t = .05+.86*i/(26 if s.q == 1 else 34); a, b = leg(0, t), leg(1, t); s.tube([lerp(a, b, .5-.17/max(.35, length(sub(b, a)))), lerp(a, b, .5+.17/max(.35, length(sub(b, a))))], .009, 4, 'steel', 0x7A8286)
            for e in (-1, 1): a, b, c0, d = leg(0, .03), leg(1, .03), leg(0, .93), leg(1, .93); s.tube([lerp(a, b, .5+e*.17/length(sub(b, a))), lerp(c0, d, .5+e*.17/length(sub(c0, d)))], .012, 4, 'steel', 0x7A8286)
            for i in range(6): s.box(-.6+.24*i, 8.55, 0, .22, .035, 1.4, 'timber', k(0x857866, 1+.06*(i % 3)), bottom=True) if abs(-.6+.24*i) > .3 else [s.box(-.6+.24*i, 8.55, e*.5, .22, .035, .4, 'timber', 0x857866, bottom=True) for e in (-1, 1)]
        s.tube([(0, 0, 0), (0, H, 0)], .022, 6, 'steel', 0x5E6668); s.lathe(0, -.1, 0, [(.12, 0), (.12, .5), (.07, .54), (.07, .9), (.1, .92), (.1, 1.0)], 12, 'steel', 0x4E6A62)
        ax = norm((math.cos(.6), 0, -math.sin(.6))); hub = add((0, H+.35, 0), mul(ax, .5)); u = norm(cross(ax, (0, 1, 0))); up = (0, 1, 0); n = 18 if s.q else 12
        def D(a): return add(mul(u, math.cos(a)), mul(up, math.sin(a)))
        for i in range(n):      # curved sails between two hoops
            a0 = 2*PI*i/n; w = 2*PI/n*.82; m = 2 if s.q else 1; cc = k(GV, .92+.08*(i % 3)) if i % 6 else 0xA8584A; R0, R1 = .42, 1.55
            for j in range(m):
                p, q = j/m, (j+1)/m
                def Q(t, r): return add(hub, add(mul(D(a0+w*t), r), mul(ax, (.17*t+.03*math.sin(PI*t))*(.6+.4*r/R1)-.05)))
                f = [Q(p, R0), Q(q, R0), Q(q, R1), Q(p, R1)]; s.face('worn', f, cc); s.face('worn', [add(v, mul(ax, -.006)) for v in f][::-1], k(cc, .8))
        if s.q:
            for r in (.62, 1.3): s.ring(add(hub, mul(ax, -.05)), ax, r, .012, 24, 4, 'steel', ST)
            for i in range(6): s.tube([add(hub, mul(ax, .08)), add(hub, add(mul(D(i*PI/3), 1.3), mul(ax, -.05)))], .012, 4, 'steel', ST); s.tube([add(hub, mul(ax, -.18)), add(hub, add(mul(D(i*PI/3+.2), 1.3), mul(ax, -.05)))], .01, 4, 'steel', ST)
        s.lathe(*add(hub, mul(ax, -.24)), [(.05, 0), (.13, .02), (.13, .3), (.08, .36), (0, .38)], 12, 'steel', 0x6E7678, axis=ax); s.lathe(0, H, 0, [(.16, 0), (.14, .1), (.17, .14), (.17, .42), (.1, .52), (0, .54)], 12, 'steel', 0x6E7678)
        s.tube([add(hub, mul(ax, -.45)), add(hub, mul(ax, -2.85))], .028, 6, 'steel', ST)
        T = [add(hub, add(mul(ax, -a), mul(up, b))) for a, b in ((1.7, -.32), (1.7, .32), (2.55, .62), (2.9, .66), (2.78, 0), (2.9, -.66), (2.55, -.62))]; nn = cross(sub(T[1], T[0]), sub(T[2], T[0])); s.face('worn', T, 0xA84A3A); s.face('worn', [add(v, mul(norm(nn), -.012)) for v in T][::-1], 0x9A4234)
    s.stand(3.4, 1.2); n = 24 if s.q == 1 else 14 if s.q == 0 else 40           # the tank
    s.lathe(3.4, -.2, 1.2, [(2.0, 0), (2.0, .75), (2.0, .75), (2.0, 1.55), (1.95, 1.58), (1.93, 1.54), (1.93, 1.3)] if s.q else [(2, 0), (2, 1.58)], n, 'corrugated', GV, exact=True, cap=False); s.lathe(3.4, 1.18, 1.2, [(1.94, 0), (0, .001)], n, 'plain', 0x2C4650, exact=True, cap=False)
    if s.q: [s.lathe(3.4, y, 1.2, [(2.005, -.03), (2.03, -.015), (2.03, .015), (2.005, .03)], n, 'steel', ST, exact=True, cap=False) for y in (.05, .65, 1.36)]; s.tube([(.25, .78, .1), (.9, .8, .4), (1.3, .82, .55), (1.38, 1.0, .58), (1.36, 1.46, .57), (1.55, 1.5, .63), (1.66, 1.4, .66)], .035, 8, 'steel', 0x7A8286)
    else: s.tube([(.25, .78, .1), (1.4, 1.4, .6)], .04, 5, 'steel', 0x7A8286)
    s.stand(-3.4, -1.6); trough(s, -3.4, -1.6, .7, .45, 3.2, 'steel', GV, key='wp', wall=.05)
    if s.q:
        for z in (-3.0, -1.6, -.2): s.box(-3.4, .3, z, .76, .05, .05, 'steel', k(GV, .85), bottom=True)
        for i, (x, z) in enumerate(((-3.6, -3.0), (-2.85, -.4), (1.35, 2.6), (5.0, -.5), (-1.7, .6))): s.stand(x, z); s.grass(x, z, .2, 16, .26, key=i, col=0xA89A60, dry=.8)

def wood_store(s, snow=False):
    W = 0x7E6A54; g = s.rng('ws'); s.stand(.6, 0); s.box(.62, -.4, 0, .5, .39, 3.3, 'rubble', 0x8E887C); woodstack(s, .62, 0, 1.6, 3.42, .62, key='ws', r=.088)
    for z in (-1.8, 1.8):
        for x, h in ((.2, 1.86), (1.0, 1.74)): s.post(x, z, h, .1, 'timber', W, bury=.2, ch=.012)
        s.beam((.12, 1.85, z), (1.08, 1.75, z), .08, .09, 'timber', W, ch=.01)
        if s.q: s.beam((.2, .5, z*1.0), (1.0, 1.4, z*1.0), .03, .07, 'timber', k(W, .92)); s.beam((.98, .4, z), (.98, 1.3, z*.45), .05, .05, 'timber', W)
    for z in (-1.0, 1.0): s.beam((.05, .05, z), (1.1, .05, z), .1, .08, 'timber', k(W, .85)) if s.q else None
    with s.at(.6, 1.86, 0, roll=-.1):       # a lean-to roof of boards and shakes
        n = 1 if s.q == 0 else 5
        for i in range(n):
            w = 1.1/n; x = -.55+w*(i+.5); m = 1 if s.q == 0 else 14
            for j in range(m): s.box(x, .03+(.012*(j % 2) if m > 1 else 0)+.0, -2.05+4.1/m*(j+.5), w*1.12, .03, 4.1/m-.008, 'shingles', k(0x6E6054, g.uniform(.84, 1.14)), bottom=i in (0, n-1), grain='x')
        s.box(0, 0, 0, 1.04, .03, 4.0, 'planks', k(W, .9), bottom=True)
        if snow: s.snowbox(0, .07, 0, 1.08, 4.05, .15, key='wr')
    s.stand(-1.2, 1.6); stump(s, -1.2, 1.6, .29, .45, key='block'); axe(s, (-1.2, .45, 1.6), (.3, .7, .2))
    if s.q:
        for i, (dx, dz, a) in enumerate(((.42, -.32, .5), (.3, .33, 1.9), (-.2, -.45, 2.6))): splitlog(s, -1.2+dx*.8, .055, 1.6+dz*.85, .33, .095, yaw=a, key=i)
        for j in range(14): a = j*2.4; d = .36+.22*g.random(); s.box(-1.2+min(.33, d*math.cos(a)), .004, 1.6+max(-.5, min(.32, d*math.sin(a))), .06, .01, .03, 'sawn', k(CUT, g.uniform(.85, 1.1)), key=j, jit=.005)
    if snow:
        s.snowcap(-1.2, .455, 1.6, .22, .04) if s.q else None; s.stand(-.3, -2.3); LW = 0xB9965E         # the sledge, stood against the stack
        with s.at(.06, 0, -2.28, tilt=.38):
            for x in (-.21, .21): s.tube([(x, 0, .0), (x, .9, .0), (x, 1.08, -.02), (x, 1.2, -.09), (x, 1.24, -.18)], .021, 6, 'sawn', LW); s.beam((x, .12, .13), (x, 1.05, .13), .035, .025, 'sawn', LW); [s.beam((x, y, 0), (x, y, .13), .03, .03, 'sawn', LW) for y in (.25, .85)]; s.beam((x, 0, -.022), (x, 1.0, -.022), .02, .006, 'steel', GALV)
            for i in range(5): s.box(-.16+.08*i, .1, .145, .066, .98, .016, 'sawn', k(LW, (1, .94, 1.05, .97, 1)[i]), bottom=True)
            for y in (.22, .9): s.beam((-.24, y, .125), (.24, y, .125), .04, .02, 'sawn', k(LW, .9))
            s.tube([(-.21, 1.22, -.14), (0, .98, -.08), (.21, 1.22, -.14)], .009, 5, 'canvas', 0xA8382E)
        s.stand(-.0, .0); [s.mound(x, z, a, b, h, 'snow', 0xEEF3F9, key=(x, z), rings=3) for x, z, a, b, h in ((.35, -1.4, .42, .8, .14), (.95, 1.0, .3, .9, .18))]

SCENES = {'jetty': (jetty, {}), 'marmots': (marmots, {}), 'marmots-snow': (marmots, {'snow': True}), 'mile-marker': (mile_marker, {}), 'mushroom-bank': (mushroom_bank, {}), 'rock-stacks': (rock_stacks, {}), 'rusty-truck': (rusty_truck, {}), 'sawmill': (sawmill, {}),
    'timber-landing': (timber_landing, {}), 'stumps': (stumps, {}), 'ski-lift': (ski_lift, {}), 'ski-lift-snow': (ski_lift, {'snow': True}), 'snow-cat': (snow_cat, {}), 'snowman': (snowman, {}), 'summit': (summit, {}), 'summit-alpine': (summit_alpine, {}), 'summit-snow': (summit_alpine, {'snow': True}), 'summit-desert': (summit_desert, {}),
    'tumbleweeds': (tumbleweeds, {}), 'way-sign': (way_sign, {}), 'way-sign-snow': (way_sign, {'snow': True}), 'wind-pump': (wind_pump, {}), 'wood-store': (wood_store, {}), 'wood-store-snow': (wood_store, {'snow': True})}
