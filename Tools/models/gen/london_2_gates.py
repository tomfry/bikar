"""Richmond Park's gates: brick or stone piers, wrought-iron leaves standing open, a brick wall running off either side.

Written plain into London's models, and once more for each spot in Richmond Park, every corner raised or lowered with
the ground there (OFFSETS: how far the ground lies above the plain model's at each x)."""
from london_2_kit import *
BR, ST, IR, GOLD = (.56, .335, .25), (.85, .82, .755), (.115, .125, .13), (.79, .63, .25)


def spear(k, x, z, y0, y1, r=.017, col=IR):
    n = 4 if k.lod < 2 else 6; k.lathe(x, z, [(r, y0), (r, y1-.13)], n, col, 'iron')
    if k.lod: k.lathe(x, z, [(r, y1-.13), (r*2.3, y1-.1), (r*1.1, y1-.075), (r*2.1, y1-.045), (0, y1)] if k.lod > 1 else [(r*.9, y1-.13), (r*2.3, y1-.075), (0, y1)], n, col, 'iron')


def scroll(k, x, y, z, r, g=1, up=1, w=.028, turns=1.35, n=0):
    """A C-scroll of flat bar in the plane of the leaf (local x, y)."""
    n = n or (7 if k.lod == 1 else 12); P = [(x+g*r*(1-.72*t)*math.cos(TAU*turns*t), y+up*r*(1-.72*t)*math.sin(TAU*turns*t), z) for t in [i/n for i in range(n+1)]]
    for a, b in zip(P, P[1:]): k.beam(a, b, .03, w, IR, 'iron', False, (0, 0, 1))


def leaf(k, L, h0, h1, bars, scrolls=True):
    """A gate leaf from its hinge at the origin along +x, L long, its top rising from h1 at the hinge down to h0."""
    T = lambda x: h0+(h1-h0)*(1-x/L)**1.6; hv = .028
    for x in (.03, L-.03): k.box(x-hv, x+hv, .06, T(x)+(.02), -hv, hv, IR, 'iron', '')
    for y in (.16, .30, 1.05, 1.20): k.box(0, L, y, y+.045, -.02, .02, IR, 'iron', 'ew')
    m = 1 if k.lod == 0 else 8 if k.lod == 1 else 16
    for i in range(m): a, b = L*i/m, L*(i+1)/m; k.beam((a, T(a)-.12, 0), (b, T(b)-.12, 0), .04, .05, IR, 'iron', False)
    for i in range(1, bars): x = L*i/bars; spear(k, x, 0, .18, T(x)+.1)
    if k.lod:
        for i in range(bars): x = L*(i+.5)/bars; spear(k, x, 0, .18, .82, .011)           # the dog bars between them
        if scrolls:
            q = max(2, round(L/.55))
            for i in range(q): x = L*(i+.5)/q; scroll(k, x-.07, 1.125, 0, .062, -1); scroll(k, x+.07, 1.125, 0, .062, 1)
        for i in (0, 1): k.lathe(-.02, 0, [(.045, .35+1.2*i), (.045, .47+1.2*i)], 8, IR, 'iron', cap=True); 
        k.box(L-.14, L-.02, 1.02, 1.24, -.045, .045, IR, 'iron', '')


def wall(k, x0, x1, g):
    """The park wall from x0 out to x1: red brick on an offset plinth, a pier every nine metres, a tile creasing and a brick-on-edge coping."""
    n = 1 if k.lod == 0 else round((x1-x0)/1.5); r = k.rnd
    for i in range(n):
        a, b = [g*(x0+(x1-x0)*q/n) for q in (i, i+1)]; a, b = min(a, b), max(a, b); s = r.uniform(.9, 1.06)
        for (h0, y0), (h1, y1), c in (((.29, -.3), (.29, .24), .86), ((.29, .24), (.23, .30), 1.05), ((.23, .30), (.23, 1.15), .98), ((.23, 1.15), (.23, 1.86), 1.02), ((.23, 1.86), (.29, 1.88), .7), ((.29, 1.88), (.29, 1.93), .72), ((.29, 1.93), (.25, 1.94), .8), ((.25, 1.94), (.25, 2.09), .88), ((.25, 2.09), (.17, 2.14), .95)):
            for f in (-1, 1): k.f([(a, y0, f*h0), (a, y1, f*h1), (b, y1, f*h1), (b, y0, f*h0)], sh(BR, c*s), 'brickwork', (0, .2 if h1 < h0 else -.2 if h1 > h0 else 0, f))
        k.f([(a, 2.14, -.17), (a, 2.14, .17), (b, 2.14, .17), (b, 2.14, -.17)], sh(BR, .97*s), 'brickwork', (0, 1, 0))
        if k.lod > 1:                                        # the coping's bricks on edge, and the odd burnt header
            m = round((b-a)/.115)
            for j in range(0, m, 2): x = a+(b-a)*j/m; k.box(x+.006, x+(b-a)/m-.006, 1.95, 2.155, -.255, .255, sh(BR, r.uniform(.78, 1.02)), 'brickwork', 'b')
    e = g*x1; k.f([(e, -.3, -.29), (e, 2.09, -.25), (e, 2.14, 0), (e, 2.09, .25), (e, -.3, .29)], sh(BR, .95), 'brickwork', (g, 0, 0))
    for i in range(1, 4 if k.lod else 1):
        x = g*(x0+9*i-.4)
        if abs(x) > x1-.5: continue
        for y0, y1, h, c in ((-.3, .3, .43, .88), (.3, 2.12, .36, 1.0)): k.box(x-h, x+h, y0, y1, -h, h, sh(BR, c), 'brickwork', 'b')
        k.box(x-.43, x+.43, 2.12, 2.2, -.43, .43, sh(ST, .92), 'carved', ''); k.loft([[(a, y, b) for a, b in rect(x-q, x+q, -q, q)] for y, q in ((2.2, .4), (2.36, .05))], sh(ST, .95), 'carved', cap1=True)


def pier(k, x, w, h, col, mat, ball=0.):
    """A square pier w wide and h high: plinth, a sunk panel to each face, a moulded cap, a ball or a pyramid."""
    r = w/2; k.run(rect(x-r, x+r, -r, r), [(.09, -.4), (.09, .28), (.05, .34), (0, .38)], sh(ST, .9), 'carved')
    for i in range(4):
        with k.at(x, 0, 0, 90*i):
            if k.lod and w > .85: a = r-.17; k.wall((-r, -r), (r, -r), .3, h, [dict(c=r, w=2*a, y=.62, h=h-1.05, fill='blind', dark=sh(col, .93), fmat=mat, reveal=.045, trim=0, sill=0, sillflush=0)], col, mat, rcol=sh(col, .75))
            else: k.f([(-r, .3, -r), (-r, h, -r), (r, h, -r), (r, .3, -r)], col, mat, (0, 0, -1))
    c = min(.13, w*.13); k.run(rect(x-r, x+r, -r, r), [(0, h-.10), (.03, h-.08), (.03, h-.02), (0, h)], ST, 'carved', cap=False); k.run(rect(x-r, x+r, -r, r), [(0, h-.005), (.04, h+.01), (c*.55, h+.06), (c, h+.12), (c, h+.20), (c*.6, h+.23)], ST, 'carved'); t = r+c*.6
    if ball:
        n = 8 if k.lod == 0 else 16 if k.lod == 1 else 24; k.loft([[(a, y, b) for a, b in rect(x-q, x+q, -q, q)] for y, q in ((h+.23, t), (h+.28, t*.55), (h+.36, t*.42))], ST, 'carved', cap1=True); k.lathe(x, 0, [(ball*.5, h+.36), (ball*.42, h+.41), (ball*.55, h+.44)], n, ST, 'carved'); k.sphere(x, h+.42+ball, 0, ball, n, ST, 'carved')
    else: k.loft([[(a, y, b) for a, b in rect(x-q, x+q, -q, q)] for y, q in ((h+.23, t), (h+.28, t*.9), (h+.28+t*.45, .03))], ST, 'carved', cap1=True)


def ped(k, x0, x1, h):
    """A shut gate for people on foot, between two piers."""
    with k.at(x0, 0, 0): leaf(k, x1-x0, h, h, 8 if k.lod else 3, False)


def park(k):
    k.ao = .45
    for g in (-1, 1):
        pier(k, g*3.7, 1.0, 3.0, BR, 'brickwork'); pier(k, g*5.95, .7, 2.2, BR, 'brickwork'); wall(k, 6.28, 33.3, g); ped(k, *sorted((g*4.25, g*5.55)), 1.62)
        with k.at(g*3.15, 0, .22, 90, 1, g > 0) if g < 0 else k.at(g*3.15, 0, .22, 90): leaf(k, 3.05, 1.75, 2.35, 13 if k.lod else 5)


def richmond(k):
    k.ao = .45; P = (.85, .82, .755); hi = k.lod
    for g in (-1, 1):
        pier(k, g*6.65, 1.3, 4.2, P, 'portland', .37); pier(k, g*9.05, .7, 2.2, P, 'portland'); wall(k, 9.38, 36.4, g); ped(k, *sorted((g*7.36, g*8.68)), 1.75)
        with k.at(g*5.95, 0, .3, 90): leaf(k, 5.9, 2.35, 3.2, 24 if hi else 7)
    # The overthrow: two rails with scrolls between them, arching to a gilt crown and the lantern.
    top = lambda x: 4.35+1.05*(1-(x/6.0)**2); n = 6 if hi == 0 else 24 if hi == 1 else 40
    for i in range(n):
        a, b = -6.0+12*i/n, -6.0+12*(i+1)/n; k.beam((a, top(a), 0), (b, top(b), 0), .05, .06, IR, 'iron', False); k.beam((a, 4.0, 0), (b, 4.0, 0), .05, .06, IR, 'iron', False)
        if hi and i: k.beam((a, 4.0, 0), (a, top(a), 0), .022, .022, IR, 'iron', False)
        if i % 2 == 0 and hi: spear(k, a+.25, 0, top(a+.25), top(a+.25)+.22, .013, GOLD if i % 4 == 0 else IR)
    if hi:
        for g in (-1, 1):
            for x, r_ in ((5.2, .22), (4.2, .32), (3.0, .42), (1.75, .48)): y = (4.0+top(x))/2; scroll(k, g*x, y, 0, r_, g, 1, .035, 1.6, 20 if hi == 1 else 36); k.sphere(g*x, y, 0, .035, 8, IR, 'iron')
        k.lathe(0, 0, [(.30, 5.42), (.30, 5.47), (.27, 5.49)], 12, GOLD, 'gilt'); [k.bar((.29*math.cos(TAU*i/8), 5.47, .29*math.sin(TAU*i/8)), (.36*math.cos(TAU*i/8), 5.72, .36*math.sin(TAU*i/8)), .03, 4, GOLD, 'gilt', .012) for i in range(8)]
    # The lantern hung in the arch, six panes in a black frame.
    k.lathe(0, 0, [(.16, 4.42), (.25, 4.98), (.27, 5.0)], 6, (.80, .78, .66), 'plain'); k.lathe(0, 0, [(.31, 4.98), (.28, 5.06), (.1, 5.2), (.05, 5.38)], 6, IR, 'iron'); k.lathe(0, 0, [(0, 4.3), (.07, 4.36), (.18, 4.42)], 6, IR, 'iron')
    if hi: [k.beam((.165*math.cos(a), 4.42, .165*math.sin(a)), (.258*math.cos(a), 4.98, .258*math.sin(a)), .025, .025, IR, 'iron', False) for a in [PI/6+TAU*i/6 for i in range(6)]]
    k.lathe(0, 0, [(.03, 5.7), (.09, 5.76), (.09, 5.82), (0, 5.93)], 8, GOLD, 'gilt')


def fitted(name, bakes):
    """Writes the plain model, then one for each spot, its corners moved with the ground there."""
    def w(k):
        if k.tier < 2: k.write()                             # the fitted ones are what a ride draws: only they have a .hi
        for b in bakes:
            T = OFFSETS[b]
            def dy(x, z):
                for (x0, y0), (x1, y1) in zip(T, T[1:]):
                    if x <= x1: return y0+(y1-y0)*min(1, max(0, (x-x0)/(x1-x0)))
                return T[-1][1]
            k.write(os.path.join(RICHMOND, b+{0: '.far', 1: '', 2: '.hi'}[k.tier]+'.obj'), dy)
    return {'write': w}


OFFSETS = {
    'a-richmond-park-gate--richmond-1': [(-33.3, -0.147), (-30.3, -0.142), (-27.3, -0.132), (-24.3, -0.122), (-21.3, -0.113), (-18.3, -0.102), (-15.3, -0.076), (-12.3, -0.041), (-9.3, -0.02), (-6.4, -0.008), (-5.6, -0.009), (-4.3, -0.005), (-3.2, -0.003), (3.1, 0.004), (4.2, 0.004), (5.5, 0.008), (6.3, 0.017), (9.3, 0.035), (12.3, 0.054), (15.3, 0.058), (18.3, 0.072), (21.3, 0.095), (24.3, 0.115), (27.3, 0.135), (30.3, 0.151), (33.3, 0.156)],
    'a-richmond-park-gate--richmond-2': [(-33.3, 0.07), (-30.3, 0.066), (-27.3, 0.059), (-24.3, 0.051), (-21.3, 0.043), (-18.3, 0.034), (-15.3, 0.029), (-12.3, 0.031), (-9.3, 0.029), (-6.4, 0.022), (-5.6, 0.022), (-4.3, 0.015), (-3.2, 0.01), (3.1, -0.015), (4.2, -0.01), (5.5, -0.008), (6.3, -0.006), (9.3, -0.009), (12.3, -0.017), (15.3, -0.022), (18.3, -0.022), (21.3, -0.017), (24.3, -0.017), (27.3, -0.025), (30.3, -0.032), (33.3, -0.036)],
    'a-richmond-park-gate--richmond-3': [(-33.3, -0.409), (-30.3, -0.396), (-27.3, -0.37), (-24.3, -0.343), (-21.3, -0.314), (-18.3, -0.279), (-15.3, -0.24), (-12.3, -0.2), (-9.3, -0.158), (-6.4, -0.084), (-5.6, -0.084), (-4.3, -0.055), (-3.2, -0.063), (3.1, 0.034), (4.2, 0.064), (5.5, 0.079), (6.3, 0.091), (9.3, 0.117), (12.3, 0.163), (15.3, 0.21), (18.3, 0.258), (21.3, 0.308), (24.3, 0.362), (27.3, 0.418), (30.3, 0.476), (33.3, 0.505)],
    'a-richmond-park-gate--richmond-4': [(-33.3, -0.149), (-30.3, -0.149), (-27.3, -0.149), (-24.3, -0.145), (-21.3, -0.137), (-18.3, -0.126), (-15.3, -0.112), (-12.3, -0.096), (-9.3, -0.078), (-6.4, -0.043), (-5.6, -0.043), (-4.3, -0.029), (-3.2, -0.028), (3.1, 0.023), (4.2, 0.035), (5.5, 0.043), (6.3, 0.05), (9.3, 0.065), (12.3, 0.091), (15.3, 0.117), (18.3, 0.147), (21.3, 0.178), (24.3, 0.21), (27.3, 0.243), (30.3, 0.276), (33.3, 0.292)],
    'richmond-gate--richmond': [(-36.4, 0.129), (-33.4, 0.123), (-30.4, 0.112), (-27.4, 0.103), (-24.4, 0.095), (-21.4, 0.09), (-18.4, 0.086), (-15.4, 0.072), (-12.4, 0.035), (-9.5, 0.001), (-8.7, 0.001), (-7.4, 0.0), (-6.8, 0.0), (-6.2, 0.0), (-5.0, 0.0), (-4.0, 0.0), (-3.0, 0.0), (-2.0, 0.0), (-1.0, 0.0), (-0.4, 0.0), (0.4, 0.0), (1.0, 0.0), (2.0, 0.0), (3.0, 0.0), (4.0, 0.0), (5.0, 0.0), (5.9, 0.002), (6.5, 0.003), (7.1, 0.003), (8.6, 0.004), (9.4, 0.005), (12.4, 0.006), (15.4, 0.01), (18.4, 0.013), (21.4, 0.018), (24.4, 0.023), (27.4, 0.019), (30.4, -0.004), (33.4, -0.02), (36.4, -0.02)],
}
ALL = {'a-richmond-park-gate': (park, 'A Richmond Park gate', fitted('a-richmond-park-gate', ['a-richmond-park-gate--richmond-%d' % i for i in range(1, 5)])), 'richmond-gate': (richmond, 'Richmond Gate', fitted('richmond-gate', ['richmond-gate--richmond']))}
