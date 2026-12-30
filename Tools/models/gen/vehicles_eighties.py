"""Three parked cars of the 1980s, of Bikar's own drawing and no maker's: a wedge of a coupe, a square four-door saloon and an open
two-door with its hood folded. Flat panels, straight lines, rubber and chrome. `paint` is each one's body. Written by vehicles.py."""
import math
from vehicles_lib import *

LAND = os.path.join(BASE, 'vehicles')
CHROME, BLACK, RUBBER, GLASS, LAMP, RED, ORANGE = '#cfd4da', '#17181b', '#1c1c1e', '#25323d', '#e9eef0', '#c21c24', '#ef8a1f'

# What each is: its length and half width, the wheels' places and size, its top line (z, y), and its cabin (the glass's foot in
# front, the roof's front and back, the glass's foot behind; the roof's height), its half width at the roof.
KINDS = {
    'coupe-80s': dict(L=4.36, W=.85, wf=-1.30, wr=1.20, r=.305, top=[(-2.18, .60), (-1.9, .64), (-.72, .80), (.9, .845), (2.0, .87), (2.18, .865)], cab=(-.74, .02, .72, 1.62), roof=1.235, tw=.60, doors=[(-.62, .72)], pop=True),
    'saloon-80s': dict(L=4.52, W=.845, wf=-1.40, wr=1.24, r=.31, top=[(-2.26, .75), (-1.9, .775), (-.85, .845), (.9, .87), (1.6, .88), (2.26, .855)], cab=(-.88, -.32, .92, 1.36), roof=1.385, tw=.63, doors=[(-.76, .20), (.20, 1.02)], pop=False),
    'convertible-80s': dict(L=4.44, W=.855, wf=-1.38, wr=1.22, r=.31, top=[(-2.22, .72), (-1.9, .75), (-.72, .83), (.9, .85), (1.7, .86), (2.22, .83)], cab=(-.74, -.24, .85, 1.0), roof=1.27, tw=.62, doors=[(-.62, .62)], pop=False, open=(-.52, 1.02)),
}


def car(m, kind):
    K = KINDS[kind]; L, W, r = K['L'] / 2, K['W'], K['r']; AR = r + .055; sill = .235; axles = (K['wf'], K['wr'])
    top = lambda z: curve(K['top'], z)
    half = lambda z: W * (1 - .075 * max(0, (abs(z) - 1.35) / (L - 1.35)) ** 2)
    def low(z):
        y = sill + (.06 * smooth((abs(z) - 1.75) / .35))
        for a in axles:
            if abs(z - a) < AR - 1e-6: y = max(y, r + math.sqrt(AR * AR - (z - a) ** 2))
        return y
    arch = [math.cos(math.radians(a)) for a in m.n((180, 125, 55, 0), (180, 150, 115, 90, 65, 30, 0), (180, 165, 145, 125, 105, 90, 75, 55, 35, 15, 0))]
    zs = [-L, -L + .12] + [a + AR * c for a in axles for c in arch] + [-.75, 0, .75] + [L - .10, L]
    for a in axles: zs += [a - AR - .001, a + AR + .001]
    tub = K.get('open')
    if tub: zs += [tub[0], tub[0] + .002, tub[1], tub[1] + .002]
    zs = sorted(z for z in zs if -L <= z <= L)
    def ring(z):
        h, yt, yb = half(z), top(z), low(z); e = .02 if abs(abs(z) - L) < 1e-6 else 0      # the corners of nose and tail are eased
        yd = .47 if tub and tub[0] < z < tub[1] else yt
        P = [(0, yb), (h - .10, yb), (h - .018, max(yb, sill) + .012), (h, max(.46, yb + .024)), (h - .010, max(.52, yb + .036)), (h - .034, max(yt - .045, yb + .048)), (h - .075, yt), (h - .15, yt), (h - .16, yd), (0, yd + (.012 if yd == yt else 0))]
        P = [(x - (e if x > .1 else 0), y) for x, y in P]; full = P + [(-x, y) for x, y in P[-2:0:-1]]
        rake = lambda y: (.10 * (y - .3) if z < -L + 1e-6 else -.05 * (y - .3) if z > L - 1e-6 else 0)
        return [V(x, y, z + rake(y)) for x, y in full]
    G = [ring(z) for z in zs]; seats = {(i, j) for i in range(len(zs) - 1) for j in (7, 8, 9, 10) if tub and tub[0] - .001 <= zs[i] <= tub[1]}
    m.grid(G, lambda i, j: 'dark' if (i, j) in seats or j in (0, 17) else 'paint', lambda i, j: '#2a2422' if (i, j) in seats else BLACK if j in (0, 17) else WHITE, closed_v=True, cap=(True, True), crease=24)
    for a in axles:                                        # the wells
        m.box((0, .45, a), (2 * W - .42, .40, AR * 1.9), 'dark', '#0c0c0e')
        for s in (-1, 1): wheel(m, (s * (W - .115), r, a), r, .2, r * .66, side=s, style='cap' if m.far else 'disc' if kind == 'saloon-80s' else 'spokes', lugs=5, n=m.n(8, 20, 40), face='#d4d8dd', cap='#eceff2')
    side = lambda z, y, o=.0: V(half(z) - .01 * smooth((y - .5) / .1) - .024 * smooth((y - .52) / .3) + o, y, z)

    # The cabin.
    f0, f1, r0, r1 = K['cab']; H, tw = K['roof'], K['tw']; bw = W - .075; yb0, yb1 = top(f0) - .004, top(r1) - .004
    def pane(P, col, mat='glass', o=0.):
        P = [V(p) for p in P]; n = unit(np.cross(P[1] - P[0], P[2] - P[0])); c = V(0, 1., (f1 + r0) / 2)
        if n @ (np.mean(P, 0) - c) < 0: P = P[::-1]; n = -n
        m.piece([p + n * o for p in P], [list(range(len(P)))], mat, col, flip=False, cast=mat != 'dark')
    tint = [GLASS, GLASS, '#4d6475', '#4d6475']
    if not tub:
        A = lambda s: (V(s * bw, yb0, f0), V(s * bw, yb1, r1), V(s * tw, H - .03, r0), V(s * tw, H - .03, f1))        # a side's corners
        on = lambda s, u, v: lerp(lerp(A(s)[0], A(s)[1], u), lerp(A(s)[3], A(s)[2], u), v)
        a, b = A(-1), A(1)
        def framed(P, w):
            """A pane in a rubber edge, set in the painted cabin."""
            c = np.mean([V(p) for p in P], 0); P = [V(p) for p in P]; q = [p + (c - p) * (w * 1.4) for p in P]
            for i in range(4): j = (i + 1) % 4; pane([P[i], P[j], q[j], q[i]], WHITE, 'paint')
            if not m.far: k = [p + (c - p) * w for p in P]; [pane([k[i], k[(i + 1) % 4], q[(i + 1) % 4], q[i]], BLACK, 'dark', .004) for i in range(4)]
            pane([V(p) + (c - V(p)) * (w * 1.35) for p in P], tint, 'glass', .008)
        framed([a[0], b[0], b[3], a[3]], .075); framed([a[1], b[1], b[2], a[2]], .11)
        for s in (-1, 1):
            pane([on(s, 0, 0), on(s, 1, 0), on(s, 1, 1), on(s, 0, 1)], WHITE, 'paint')
            cuts = [(.035, .60, .10, .97)] if kind == 'coupe-80s' else [(.03, .435, .09, .965), (.475, .80, .035, .80)]
            for u0, u1, t0, t1 in cuts:                   # each pane: from u0 to u1 at its foot, from t0 to t1 at its head
                Q = [on(s, u0, .05), on(s, u1, .05), on(s, t1, .93), on(s, t0, .93)]
                if not m.far: c = np.mean(Q, 0); pane([p + (p - c) * .045 for p in Q], '#c3c8ce', 'trim', .004)
                pane(Q, tint, 'glass', .008)
        m.prism(rounded([(-tw, f1 - .015), (tw, f1 - .015), (tw - .012, r0 + .015), (-tw + .012, r0 + .015)], .05, m.n(0, 2, 4)) if not m.far else [(-tw, f1), (tw, f1), (tw, r0), (-tw, r0)], H - .035, H, 'paint', WHITE, axis=Y, up=Z, bevel=0 if m.far else .012)
        if kind == 'coupe-80s' and not m.far:             # louvres down the back window, and a lip on the tail
            for i in range(6):
                t = .14 + .145 * i; p = lerp((a[1] + b[1]) / 2, (a[2] + b[2]) / 2, t); w = lerp(bw, tw, t) * 1.62; m.box(p + V(0, .035, .015), (w, .012, .105), 'dark', '#202226', R=rot(X, 8))
        if kind == 'coupe-80s':
            y = top(L - .1); m.box((0, y + .085, L - .15), (2 * W - .24, .026, .2), 'dark', '#202226', bevel=.008)
            for s in (-1, 1): m.box((s * .58, y + .04, L - .15), (.05, .08, .13), 'dark', '#202226')
    else:
        n = m.n(3, 5, 8)
        a = [V(-bw + .02, yb0, f0), V(bw - .02, yb0, f0), V(tw, H, f1), V(-tw, H, f1)]; pane(a, tint, 'glass')
        m.piece([p - V(0, .004, -.008) for p in a[::-1]], [[0, 1, 2, 3]], 'glass', tint[::-1], flip=False)
        m.tube([a[0], a[3], a[2], a[1]], .024, n, 'trim', CHROME, crease=95)
        for s in (-1, 1): m.tube([lerp(a[1 if s > 0 else 0], a[2 if s > 0 else 3], .02) + V(0, 0, .24), lerp(a[1 if s > 0 else 0], a[2 if s > 0 else 3], .72)], .012, n, 'trim', CHROME)
        hide, dark = '#ead9bd', '#d2bd9a'
        for s in (-1, 1):                                  # two seats, the bench behind, all in cream
            m.box((s * .33, .55, .12), (.50, .16, .52), 'trim', hide, bevel=.05); m.box((s * .33, .80, .42), (.48, .56, .13), 'trim', hide, bevel=.05, R=rot(X, 14))
            if not m.far: m.box((s * .33, 1.10, .50), (.26, .14, .08), 'trim', dark, bevel=.03, R=rot(X, 14))
        m.box((0, .66, .92), (1.24, .36, .16), 'trim', dark, bevel=.05)
        m.box((0, .78, -.42), (1.38, .16, .24), 'dark', '#2a2422', bevel=.04)
        if not m.far: q = [V(-.33 + .17 * math.cos(t), .90 + .155 * math.sin(t), -.18 + .07 * math.sin(t)) for t in [2 * math.pi * i / 14 for i in range(14)]]; m.tube(q, .014, 5, 'dark', '#1b1b1d', closed=True)
        m.box((0, top(1.1) + .035, 1.14), (1.34, .11, .28), 'trim', '#efe6d6', bevel=.045)     # the hood, folded
    # Bumpers: rubber faced, a line of chrome.
    for e in (-1, 1):
        z = e * (L + .035); w = 2 * W - .06
        m.box((0, .43, z), (w, .135, .13), 'dark', '#26272b', bevel=.025); m.box((0, .455, z + e * .062), (w - .04, .026, .016), 'hub', CHROME)
        for s in (-1, 1): m.box((s * (w / 2 - .03), .43, z - e * .17), (.07, .13, .30), 'dark', '#26272b', bevel=.02)
        if not m.far: m.box((0, .43 if e < 0 else .60, z + e * (.075 if e < 0 else -.022)), (.52, .11, .014), 'trim', '#eceadf' if e < 0 else '#e7c24a')
    # Its face.
    yf = top(-L); nose = -L + .10 * (yf - .42)
    if K['pop']:                                          # lamps folded away under their lids; a slot, amber at its ends
        m.box((0, .535, -L - .002), (1.0, .05, .05), 'dark', '#101113')
        for s in (-1, 1):
            m.box((s * .66, .535, -L + .004), (.22, .06, .05), 'tail' if m.far else 'trim', ORANGE)
            if not m.far: P = [V(s * x, top(z) + .0145, z) for x, z in ((.36, -L + .22), (.70, -L + .22), (.70, -L + .50), (.36, -L + .50))]; m.ribbon(P, [Y] * 4, .009, 'dark', '#1b1b1d', off=.002, closed=True)
    else:
        m.box((0, .615, nose + .015), (1.42, .165, .05), 'dark', '#101113')
        m.tube([V(x, y, nose - .012) for x, y in ((-.71, .54), (.71, .54), (.71, .69), (-.71, .69))], .011, 4, 'hub', CHROME, closed=True) if not m.far else None
        for y in ([] if m.far else [.575, .615, .655]): m.box((0, y, nose - .012), (.80, .012, .012), 'hub', CHROME)
        for s in (-1, 1):
            for x in (.505, .635) if kind == 'saloon-80s' else (.56,): m.box((s * x, .615, nose - .008), (.118 if kind == 'saloon-80s' else .25, .118, .03), 'trim', LAMP, bevel=.012)
            m.box((s * (half(-L) - .035), .60, nose + .09), (.05, .12, .13), 'trim', ORANGE)
    # Its tail: a band of lamps the whole width.
    yt = top(L); zt = L - .05 * (yt - .42)
    m.box((0, .665, zt - .008), (2 * W - .26, .125, .03), 'dark', '#101113')
    for s in (-1, 1):
        for x0, x1, c in ((.31, .56, RED), (.575, .69, ORANGE)): m.box((s * (x0 + x1) / 2, .665, zt + .008), (x1 - x0, .10, .02), 'tail', c)
        if not m.far: m.box((s * .27, .665, zt + .008), (.06, .10, .02), 'trim', LAMP)
    if m.far: return dict(reach=.8, strength=.7, ground=0, dirt=(.1, .5, '#6b5b48', .25))
    # Its sides: shut lines, the rubbing strip, handles, mirrors, a stripe.
    for _ in m.sides():
        def seam(P, w=.009): m.ribbon([side(z, y) for z, y in P], [X] * len(P), w, 'dark', '#1f1f22', off=.0035, ao=0)
        for z0, z1 in K['doors']:
            for z in {z0, z1}: seam([(z, y) for y in (.27, .40, .46, .52, .64, top(z) - .05)])
            m.box(side(z1 - .13, .735, .012), (.022, .028, .13), 'hub', CHROME, bevel=.006)
        z0, z1 = K['doors'][0][0], K['doors'][-1][1]; seam([(z0 + (z1 - z0) * i / 6, .275) for i in range(7)])
        a0, a1 = K['wf'] + AR + .03, K['wr'] - AR - .03
        m.tube([side(a0 + (a1 - a0) * i / 6, .475, .008) for i in range(7)], .021, 5, 'dark', '#26272b', flat=1.0); m.tube([side(a0 + (a1 - a0) * i / 6, .475, .028) for i in range(7)], .006, 4, 'hub', CHROME)
        for a in axles: m.tube([V(half(a) + .001, r + (AR + .006) * math.sin(t), a + (AR + .006) * math.cos(t)) for t in [math.pi * i / m.n(4, 10, 18) for i in range(m.n(4, 10, 18) + 1)]], .013, 4, 'dark' if K['pop'] else 'hub', '#202226' if K['pop'] else CHROME)
        p = V(bw + .10, yb0 + .085, f0 + .22); m.box(p, (.17, .105, .075), 'dark' if K['pop'] else 'paint', '#202226' if K['pop'] else WHITE, bevel=.02); m.box(p + V(-.005, 0, .04), (.14, .08, .006), 'glass', '#8fa3b0'); m.beam_ = None
        m.tube([p + V(-.08, -.03, 0), V(bw - .03, yb0 + .02, f0 + .20)], .014, 5, 'dark', '#202226')
    m.ribbon([V(x, top(f0 - .1) + .0145, f0 - .10) for x in np.linspace(-W + .13, W - .13, 5)], [Y] * 5, .009, 'dark', '#1f1f22', off=.002, ao=0)
    for s in (-1, 1): m.ribbon([V(s * (W - .13), top(z) + .013, z) for z in np.linspace(-L + .16, f0 - .1, 5)], [Y] * 5, .008, 'dark', '#1f1f22', off=.002, ao=0)
    for x in (-.30, .22): m.tube([V(x, yb0 + .02, f0 - .02), lerp(V(x, yb0, f0), V(x + .10, H, f1), .55) + V(0, .022, -.012)], .008, 4, 'dark', '#17181b')
    m.tube([V(-.5, .24, L - .2), V(-.5, .245, L + .07)], .026, 8, 'hub', '#9a9fa6')
    if kind == 'saloon-80s': m.tube([V(.62, top(-1.2), -1.0), V(.64, 1.72, -.82)], .004, 4, 'hub', CHROME)
    return dict(reach=.8, strength=.75, ground=0, dirt=(.1, .5, '#6b5b48', .22))


WHAT = {'coupe-80s': 'A wedge of a coupe of the 1980s, its lamps folded away', 'saloon-80s': 'A square four-door saloon of the 1980s', 'convertible-80s': 'An open two-door of the 1980s, its hood folded'}
MODELS = {n: (LAND, car, [WHAT[n] + ": Bikar's own drawing, no maker's. Its body is `paint`. Front to the north (-z), wheels on the ground at y 0."], {'kind': n}) for n in KINDS}
