"""Neon roadside signs of the 1980s coast road (Content/Base/models/street): a motel's, a diner's and a lido's, each a painted
case on steel posts with glass tubes on both faces, read by riders coming either way (they face along z, the road beside them at
-x). Written by street_race.py. Every name and shape is Bikar's own."""
from street_race_kit import *

INDIGO, NIGHT, MAGENTA, PINK, CORAL, AMBER, CYAN, MINT = '#241556', '#140b30', '#b3218c', '#ff2e88', '#ff6b5a', '#ffb52e', '#22d4f0', '#3dffb0'
CHROME, STEEL = '#c9ced6', '#8d939c'
LIT = 'glow-1.6'


def glass(m, pts, col, r=.026, closed=False, z=0, both=True):
    """A neon tube through pts (x, y), a hand's breadth off the face at z, on both faces."""
    for f in (-1, 1) if both else (1,):
        q = [(x, y, f * (z + .05)) for x, y in pts]
        if m.q == 0:                            # far off: a flat strip
            for a, b in list(zip(q, q[1:])) + ([(q[-1], q[0])] if closed else []):
                d = norm(sub(b, a)); n = (-d[1] * r * 1.5, d[0] * r * 1.5, 0); p = [sub(a, n), sub(b, n), add(b, n), add(a, n)]; m.poly(LIT, p if f > 0 else p[::-1], col, (0, 0, f))
        else: m.tube(LIT, q, r, m.n(3, 4, 7), col, caps=False, closed=closed, up=(0, 0, 1))


def word(m, text, h, at, z, col, wide):
    """A word in tubes on both faces, over its own dark outline."""
    for front in (True, False):
        f = 1 if front else -1
        if m.q: m.text('panel', text, h * 1.06, h * .26, at, f * (z + .006), NIGHT, front=front, widest=wide * 1.04)
        m.text(LIT, text, h, h * .1, at, f * (z + .05), col, front=front, widest=wide)


def case(m, outline, y, d, face, edge=CHROME):
    """A sign's case: its outline (x, y) about (0, y), d thick, its rim chromed."""
    with m.at((0, y, 0)):
        m.plate('panel', outline, -d / 2, d / 2, face, side=edge)


def halo(m, c, size, col): m.poly('halo', [c] * 4, col, (0, 1, 0), [(0, 0, size), (1, 0, size), (1, 1, size), (0, 1, size)])


def post(m, x, top, w=.16, z=0):
    if m.q == 0: m.box('steel', (x, (top - .8) / 2, z), (w, top + .8, w), STEEL, skip='-y +y'); return
    m.box('steel', (x, (top - .8) / 2, z), (w, top + .8, w), STEEL, b=.015, skip='-y'); m.box('steel', (x, .015, z), (.42, .03, .42), mul(STEEL, .8), b=.006, skip='-y')


def lamp(m, y, col):
    """What lights the road from the sign at night."""
    m.poly('lamplight', [(-.6, y, 0), (-.6, y, .017), (-.6, y + .017, 0)], col, (0, 1, 0))


def sun(m, c, r, z, n):
    """A setting sun of flat bars, amber at its top to pink at its foot, on both faces."""
    for f in (-1, 1):
        for i in range(n):
            y0 = r * i / n; y1 = r * (i + (.62 if i < n - 1 else 1)) / n; k = m.n(1, 1, 3) if i < n - 1 else m.n(2, 5, 9); col = mix(PINK, AMBER, i / (n - 1))
            half = lambda y: math.sqrt(max(0, r * r - y * y)); Y = [y0 + (y1 - y0) * j / k for j in range(k + 1)]
            for a, b in zip(Y, Y[1:]): m.poly(LIT, [(c[0] - half(a), c[1] + a, f * z), (c[0] + half(a), c[1] + a, f * z), (c[0] + half(b), c[1] + b, f * z), (c[0] - half(b), c[1] + b, f * z)], col, (0, 0, f))


def motel(m):
    """MOTEL under a setting sun, VACANCY on a board below, 5.9 m tall."""
    m.shade(foot(.6, .7, -.1)); w = 1.5
    for x in (-1.05, 1.05): post(m, x, 3.2)
    case(m, [(-w, -.62), (w, -.62), (w, .55), (w * .8, .75), (-w * .8, .75), (-w, .55)], 3.75, .3, INDIGO)
    k = m.n(6, 14, 26); arch = [(1.12 * cos(pi * i / k), 1.12 * sin(pi * i / k)) for i in range(k + 1)]
    case(m, arch, 4.48, .22, NIGHT)
    sun(m, (0, 4.56), .92, .125, 5); word(m, 'MOTEL', .78, (0, 3.72), .15, PINK, 2.45)
    glass(m, [(-w + .1, 3.24), (w - .1, 3.24), (w - .1, 4.26), (-w + .1, 4.26)], CYAN, .022, True, .15)
    glass(m, [(1.02 * cos(pi * i / k), 4.56 + 1.02 * sin(pi * i / k)) for i in range(k + 1)], AMBER, .02, z=.11)
    case(m, [(-1.0, -.2), (1.0, -.2), (1.0, .2), (-1.0, .2)], 2.72, .18, NIGHT)
    if m.q: word(m, 'VACANCY', .24, (0, 2.72), .09, MINT, 1.6)
    halo(m, (0, 3.75, 0), .03, mul(PINK, .5)); halo(m, (0, 4.9, 0), .024, mul(AMBER, .45)); lamp(m, 3.6, PINK)


def diner(m):
    """DINER on a chromed lozenge, a cup steaming over it, an arrow bending down to the door, 5.6 m tall."""
    m.shade(foot(.6, .7, -.1))
    post(m, .9, 4.4, .18); post(m, .55, 4.2, .1)
    case(m, [(-1.5, -.1), (-1.2, -.52), (1.3, -.52), (1.5, -.3), (1.5, .3), (1.2, .52), (-1.3, .52), (-1.5, .3)], 3.5, .32, '#0f7f9c')
    case(m, [(-1.32, -.09), (-1.08, -.42), (1.18, -.42), (1.34, -.24), (1.34, .24), (1.08, .42), (-1.18, .42), (-1.34, .24)], 3.5, .34, INDIGO)
    word(m, 'DINER', .6, (0, 3.5), .17, CYAN, 2.1)
    glass(m, [(-1.4, 3.41), (-1.13, 3.04), (1.23, 3.04), (1.41, 3.23), (1.41, 3.77), (1.13, 3.96), (-1.23, 3.96), (-1.41, 3.77)], PINK, .022, True, .16)
    n = m.n(6, 12, 22); case(m, [(.78 * cos(2 * pi * i / n) - .1, .78 * sin(2 * pi * i / n)) for i in range(n)], 4.78, .2, NIGHT); c = (-.1, 4.72)
    cup = [(-.36, .16), (-.32, -.16), (-.18, -.3), (.18, -.3), (.32, -.16), (.36, .16)]
    glass(m, [(c[0] + x, c[1] + y) for x, y in cup], AMBER, .024, True, .1); glass(m, [(c[0] + x, c[1] + y) for x, y in ((.34, .08), (.52, .06), (.5, -.12), (.32, -.14))], AMBER, .02, z=.1)
    glass(m, [(c[0] - .48, c[1] - .38), (c[0] + .48, c[1] - .38)], CORAL, .02, z=.1)
    k = m.n(2, 6, 10)
    for x in (-.16, .16): glass(m, [(c[0] + x + .06 * sin(6.28 * i / k), c[1] + .26 + .36 * i / k) for i in range(k + 1)], CYAN, .016, z=.1)
    a = [(-1.72, 3.95), (-1.86, 3.6), (-1.86, 2.75)]; glass(m, a, AMBER, .024); glass(m, [(-2.04, 2.96), (-1.86, 2.7), (-1.68, 2.96)], AMBER, .024)
    m.beam('steel', (-1.45, 3.75, 0), (-1.86, 3.6, 0), .05, .05, STEEL); m.beam('steel', (-1.86, 3.65, 0), (-1.86, 2.72, 0), .05, .05, STEEL)
    halo(m, (0, 3.5, 0), .03, mul(CYAN, .45)); halo(m, (-.1, 4.8, 0), .02, mul(AMBER, .45)); lamp(m, 3.4, CYAN)


def lido(m):
    """LIDO under a palm leaning over the waves: the beach is this way, 5.8 m tall."""
    m.shade(foot(.6, .7, -.1))
    for x in (-.95, .95): post(m, x, 3.0, .14)
    case(m, rounded(2.7, 1.0, .3, m.n(1, 4, 8)), 3.3, .28, '#fff3dc'); case(m, rounded(2.46, .78, .22, m.n(1, 4, 8)), 3.3, .3, MAGENTA)
    word(m, 'LIDO', .58, (0, 3.38), .15, AMBER, 1.9)
    k = m.n(6, 14, 28); glass(m, [(-1.05 + 2.1 * i / k, 2.99 + .04 * sin(i / k * 6.28 * 3)) for i in range(k + 1)], CYAN, .018, z=.15)
    n = m.n(7, 16, 30); case(m, [(.95 * cos(2 * pi * i / n), .95 * sin(2 * pi * i / n)) for i in range(n)], 4.72, .2, NIGHT)
    glass(m, [(.88 * cos(2 * pi * i / n), 4.72 + .88 * sin(2 * pi * i / n)) for i in range(n)], CORAL, .02, True, .1)
    top = (.12, 5.12); t = m.n(2, 5, 9); glass(m, [(-.2 + .32 * (i / t) ** 1.7, 4.12 + 1.0 * i / t) for i in range(t + 1)], AMBER, .026, z=.1)
    for dx, up, dn in ((-.62, .22, -.2), (-.42, .3, .16), (.05, .3, .42) if m.q else (.3, .3, .3), (.5, .28, .1), (.62, .2, -.24)):
        glass(m, [(top[0] + dx * s, top[1] + up * 4 * s * (1 - s) * .8 + dn * s * s) for s in [i / t for i in range(t + 1)]], MINT, .02, z=.1)
    for j, y in enumerate((4.14, 4.0) if m.q else (4.08,)):
        w = .62 - .16 * j; glass(m, [(-w + 2 * w * i / k, y + .035 * sin(i / k * 6.28 * 2 + j)) for i in range(k + 1)], CYAN, .016, z=.1)
    halo(m, (0, 3.35, 0), .028, mul(CORAL, .45)); halo(m, (0, 4.75, 0), .022, mul(MINT, .35)); lamp(m, 3.2, CORAL)


SIGNS = {'sign-motel': ('street', 'Neon sign, a motel', motel, (0, 1, 2)), 'sign-diner': ('street', 'Neon sign, a diner', diner, (0, 1, 2)),
         'sign-lido': ('street', 'Neon sign, a lido', lido, (0, 1, 2))}


def looks(look):
    for a in SIGNS:
        look(a, 'steel', 'painted-metal', .7, .4, roughness=.4); look(a, 'panel', 'painted-metal', .7, .4, roughness=.4)
