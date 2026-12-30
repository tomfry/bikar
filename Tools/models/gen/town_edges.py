"""What stands at a town's edges, in Content/Base/models/buildings: a supermarket with its car park and its tall sign by the
road, and a garage with a tyre rack and its sign. Plain Python, nothing to install.

    python3 Tools/models/gen/town_edges.py             # the models
    python3 Tools/models/gen/town_edges.py --place     # and where they stand: Velora's props.json

Every name is made up. Each faces north (-z): its front edge, by the road, is at z = -(depth); its yard lies on the ground
(`drape`), its sign and its lamps each stand on their own (`stand`), and its walls run down into falling ground."""
import json, os, sys
from math import atan2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import street_race_kit as kit
import velora_nightlife as night
from street_race_kit import mul, mix, arc, sin, cos, pi

BASE = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'Content', 'Base', 'models', 'buildings'))
SCRIPT = 'Tools/models/gen/town_edges.py'
PINK, CYAN, AMBER, CREAM, INK, CHROME = night.PINK, night.CYAN, night.AMBER, night.CREAM, night.INK, night.CHROME
TAR, PAINT, KERB = '#54565a', '#e9e6dc', '#b9b3a8'


class Edge(night.Front):
    """Drawn facing south, then turned: +z is the road here, as a front's is."""
    def path(m): return os.path.join(BASE, m.name + ('.far', '')[m.q] + '.obj')
    def yard(m, x0, x1, z0, z1, col=TAR, y=.05, every=4.0):
        """Tarmac over the ground as it lies."""
        nx, nz = max(1, round((x1 - x0) / every)), max(1, round((z1 - z0) / every))
        for i in range(nx):
            for j in range(nz):
                a, b = x0 + (x1 - x0) * i / nx, x0 + (x1 - x0) * (i + 1) / nx; c, d = z0 + (z1 - z0) * j / nz, z0 + (z1 - z0) * (j + 1) / nz
                m.poly('drape', [(a, y, c), (a, y, d), (b, y, d), (b, y, c)], mul(col, 1 + m.rng.uniform(-.03, .03)), (0, 1, 0))
    def mark(m, x0, x1, z0, z1, col=PAINT):
        if not m.q: return
        n = max(1, round(max(x1 - x0, z1 - z0) / 4))
        for i in range(n):
            if x1 - x0 > z1 - z0: a, b, c, d = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n, z0, z1
            else: a, b, c, d = x0, x1, z0 + (z1 - z0) * i / n, z0 + (z1 - z0) * (i + 1) / n
            m.poly('drape', [(a, .1, c), (a, .1, d), (b, .1, d), (b, .1, c)], col, (0, 1, 0))
    def letters(m, s, h, x, y, z, col, back, stroke=.2, light=.5, widest=None):
        """A sign's word: solid letters that light up at night."""
        w = min(night.width(s, h), widest or 99)
        m.text('plain', s, h * 1.03, h * (stroke + .1), (x, y), z, back, widest=w)
        m.text('glow-1.8', s, h, h * stroke, (x, y), z + .05, mul(col, .72), widest=w)
        m.wash(x - w / 2 - h, x + w / 2 + h, y - h * 1.2, y + h * 1.2, z + .1, col, light)
    def lamp(m, x, z, h=6.5):
        m.part('stand-lamp', turned(x, z)); m.box('metalwork', (0, h / 2, 0), (.14, h, .14), '#6d747c', skip='-y')
        for s in (-1, 1): m.box('metalwork', (s * .8, h, 0), (1.5, .12, .3), '#6d747c'); m.box('glow-1.8', (s * 1.1, h - .09, 0), (.7, .07, .24), mul('#fff0cc', .8), skip='+y')
        m.floor(-7, 7, -7, 7, .14, '#ffe2b0', .5, (0, 1, 0, 1)); m.part('')
    def trolley(m, x, z):
        if not m.q: return
        for a in (-.28, .28): m.box('metalwork', (x + a, .75, z), (.03, .5, .8), CHROME)
        for k in (.5, 1.0): m.box('metalwork', (x, k, z), (.56, .04, .82), CHROME)
        m.box('plain', (x, 1.08, z + .46), (.6, .05, .06), '#d8342e'); m.box('metalwork', (x, .28, z), (.5, .05, .8), CHROME)


def turned(x, z): return (-x, 0, -z)        # A part's pivot, in the model's own frame.


def tall_sign(m, x, z, draw):
    """On two posts, facing both ways along the road."""
    m.part('stand-sign', turned(x, z))
    with m.at(yaw=90): draw(m)
    m.part('')


def supermarket(m):
    """44 m by 22 of shop behind 24 m of car park: the road's side is z = 24, the shop's back z = -22."""
    w, d, h = 44, 22, 6.2; WALL, BAND = '#f1ead8', '#e8503f'
    m.yard(-26, 26, .6, 24); m.yard(-26, 26, -24, .6, '#8f8d86', every=8)
    # The shop: white walls with brick below, a deep band of stripes over a front all glass.
    m.box('render-wall', (0, h / 2 - .75, -d / 2), (w, h + 1.5, d), WALL, skip='-y +y +z')
    m.box('brickwork', (0, -.2, -d / 2), (w + .16, 2.6, d + .12), '#b06a50', skip='-y +y +z')
    m.poly('concrete', [(-w / 2, h, -d), (-w / 2, h, 0), (w / 2, h, 0), (w / 2, h, -d)], '#a7a39a', (0, 1, 0))
    for s in (-1, 1): m.box('render-wall', (s * (w / 2 - .15), h + .4, -d / 2), (.3, .8, d), WALL, skip='-y')
    m.box('render-wall', (0, h + .4, -d + .15), (w, .8, .3), WALL, skip='-y')
    if m.q:
        for x in (-12, 3, 14): m.box('metalwork', (x, h + .7, -14), (2.6, 1.4, 1.9), '#9aa0a4', skip='-y'); m.box('plain', (x, h + 1.42, -14), (1.9, .06, 1.2), '#4a4e54')
    g = 3.5
    for x0, x1 in ((-w / 2, -w / 2 + 1.2), (w / 2 - 1.2, w / 2), (-14.6, -13.8), (13.8, 14.6)): m.box('brickwork', ((x0 + x1) / 2, g / 2 - .4, -.15), (x1 - x0, g + .8, .3), '#b06a50', skip='-z')
    # Inside, seen through the glass: a lit back wall of shelves, and tills.
    m.poly('glow-0.8', [(-w / 2, .1, -4), (w / 2, .1, -4), (w / 2, g + .1, -4), (-w / 2, g + .1, -4)], '#cfc9b4', (0, 0, 1)); m.poly('plain', [(-w / 2, .08, -4), (-w / 2, .08, 0), (w / 2, .08, 0), (w / 2, .08, -4)], '#d9d4c8', (0, 1, 0))
    gay = ['#d8342e', '#f2b134', '#2f8f5a', '#1f6fa8', '#e86f9a', '#f08a3c', '#6a4aa8', '#f4ead2']
    for i in range(20 if m.q else 0):
        x = -w / 2 + 2.4 + i * 2.06
        for k in range(4): m.poly('glow-0.8', [(x - .9, .35 + k * .72, -3.95), (x + .9, .35 + k * .72, -3.95), (x + .9, .82 + k * .72, -3.95), (x - .9, .82 + k * .72, -3.95)], gay[(i * 3 + k * 5) % 8], (0, 0, 1))
    for i in range(6 if m.q else 0): x = -11 + i * 4.4; m.box('plain', (x, .55, -2.2), (.9, 1, 1.6), '#e4e0d4', skip='-y'); m.box('glow-0.8', (x, 2.4, -2.2), (.5, .34, .12), '#f2b134')
    n = 18
    for i in range(n + 1):
        x = -w / 2 + 1.2 + (w - 2.4) * i / n
        if m.q: m.box('metalwork', (x, g / 2, -.12), (.08, g, .1), CHROME, skip='-y +y')
    for y in (.32, 2.6): m.box('metalwork', (0, y, -.12), (w - 2.4, .1 if y > 1 else .6, .1), CHROME if y > 1 else '#8a3a30', skip='-z')
    # The band: orange, red and pink stripes round the corner, and the name in the middle.
    for k, c in enumerate(('#f2b134', '#f08a3c', BAND)): y = g + .1 + k * .3; m.box('plain', (0, y, -d / 2 + .1), (w + .3 + k * .06, .28, d + .3), c, skip='-z')
    m.box('render-wall', (0, h - .55, .12), (w, 2.0, .3), WALL, skip='-z')
    with m.at((0, 0, 0)):
        m.box('plain', (0, h + .5, .3), (24, 3.1, .5), '#d8342e', b=.12); m.letters('SUPER TANDEM', 1.75, 0, h + .5, .58, '#fff1d8', '#8a1a20', .24, .6, widest=21)
        m.tube_([(-11.8, h - .85, .6), (11.8, h - .85, .6), (11.8, h + 1.85, .6), (-11.8, h + 1.85, .6)], AMBER, .05, closed=True)
    # The entrance: a glass porch under a rounded canopy, trolleys beside it.
    m.box('plain', (0, 3.0, 1.7), (9, .34, 3.4), '#f2b134', b=.12); m.box('plain', (0, 3.2, 1.7), (8.6, .1, 3.0), '#d8342e')
    for x in (-4.1, 4.1): m.box('metalwork', (x, 1.45, 3.0), (.16, 3.1, .16), CHROME, skip='-y')
    for s in (-1, 1):
        for k in range(5): m.trolley(s * 5.6, 1.0 + k * .36)
    m.flood(-w / 2 + 1, w / 2 - 1, .2, g, .02, '#ffeec4', .5)
    # The car park: two rows of bays facing each other across the lane, an edging, lamps, and the way in from the road.
    for row, (z0, z1) in enumerate(((5.6, 10.4), (17.0, 21.8))):
        for i in range(17): x = -21.6 + i * 2.7; m.mark(x - .06, x + .06, z0, z1)
        m.mark(-21.6, 21.6, (z0 if row == 0 else z1) - .06, (z0 if row == 0 else z1) + .06)
    for x, a in ((-24, 1), (24, -1)): m.mark(x - .09, x + .09, 8, 11); m.mark(x - .09, x + .09, 13, 16)
    if m.q:
        for x0, x1 in ((-25.6, -8), (8, 25.6)):
            k = 6
            for i in range(k): a, b = x0 + (x1 - x0) * i / k, x0 + (x1 - x0) * (i + 1) / k; m.poly('drape', [(a, .16, 22.6), (a, .16, 23.8), (b, .16, 23.8), (b, .16, 22.6)], '#6f9a4c', (0, 1, 0)); m.poly('drape', [(a, .04, 22.55), (b, .04, 22.55), (b, .2, 22.55), (a, .2, 22.55)], KERB, (0, 0, -1)); m.poly('drape', [(a, .04, 23.85), (b, .04, 23.85), (b, .2, 23.85), (a, .2, 23.85)], KERB, (0, 0, 1))
    for x in (-14, 14): m.lamp(x, 13.7)
    def sign(m):
        for x in (-1.5, 1.5): m.box('metalwork', (x, 4.6, 0), (.28, 9.2, .28), '#e9e2cf', skip='-y')
        m.box('concrete', (0, .1, 0), (4.4, .8, 1.3), '#b0aaa0', skip='-y')
        sun = arc(0, 9.3, 1.9, 0, 360 - 360 / m.n(12, 24, 24), m.n(12, 24, 24)); m.plate('plain', sun, -.3, .3, '#f2b134', b=.06)
        m.box('plain', (0, 7.7, 0), (6.8, 2.5, .7), '#d8342e', b=.14); m.box('plain', (0, 5.55, 0), (5.2, 1.3, .56), CREAM, b=.1)
        for turn in (0, 180):
            with m.at(yaw=turn):
                m.letters('SUPER', .98, 0, 8.22, .38, '#fff1d8', '#8a1a20', .22, .5); m.letters('TANDEM', .84, 0, 7.12, .38, '#ffd060', '#8a1a20', .22, .5, widest=5.8); m.letters('PARK', .74, 0, 5.55, .31, CYAN, '#1f5f94', .2, .4)
                m.tube_([(-3.3, 6.55, .4), (3.3, 6.55, .4), (3.3, 8.85, .4), (-3.3, 8.85, .4)], CYAN, .045, closed=True); m.tube_([(x, y, .36) for x, y in arc(0, 9.3, 1.75, 0, 180, m.n(5, 12, 12))], PINK, .05)
    tall_sign(m, 22.6, 21.2, sign)


def garage(m):
    """A workshop of two bays and an office behind its yard: the road's side is z = 11, its back z = -9."""
    w, d, h = 17, 9, 4.8; WALL, TRIM = '#f0e6cc', '#1f8f95'
    m.yard(-12, 12, .2, 11, '#6a6a68'); m.yard(-10, 10, -10.5, .2, '#8f8d86', every=5)
    m.box('render-wall', (0, h / 2 - .75, -d / 2), (w, h + 1.5, d), WALL, skip='-y +y +z'); m.box('plain', (0, .05, -d / 2), (w + .12, 1.5, d + .1), TRIM, skip='-y +y +z')
    m.poly('concrete', [(-w / 2, h, -d), (-w / 2, h, 0), (w / 2, h, 0), (w / 2, h, -d)], '#9a958c', (0, 1, 0))
    # Its front: the piers, two bays (one open on a car's lift, one shut), the office's window and door.
    top = 3.6; piers = [(-8.5, -8.0), (-4.3, -3.8), (-.1, .4), (8.0, 8.5)]
    for a, b in piers: m.box('render-wall', ((a + b) / 2, top / 2 - .4, -.2), (b - a, top + .8, .4), WALL, skip='-z'); m.box('plain', ((a + b) / 2, .3, .02), (b - a + .04, 1.0, .06), TRIM, skip='-z -y')
    m.box('render-wall', (0, (top + h) / 2, -.2), (w, h - top, .4), WALL, skip='-z')
    m.poly('plain', [(-8, .06, -d + .3), (-8, .06, 0), (0, .06, 0), (0, .06, -d + .3)], '#8a8a86', (0, 1, 0)); m.poly('glow-0.8', [(-8, .06, -d + .3), (-.1, .06, -d + .3), (-.1, top, -d + .3), (-8, top, -d + .3)], '#a9a89c', (0, 0, 1))
    if m.q:
        m.poly('plain', [(-3.8, 0, -.32), (-.1, 0, -.32), (-.1, top, -.32), (-3.8, top, -.32)], '#8a9094', (0, 0, 1))
        for k in range(9): m.box('metalwork', (-1.95, .28 + k * .4, -.3), (3.7, .37, .06), mul('#d5dadb', .94 + .06 * (k % 2)), skip='-z')         # the shutter
        m.box('metalwork', (-6.15, top - .22, -.35), (3.7, .44, .4), '#c4ccd0')
        for s in (-1, 1): m.box('metalwork', (-6.15 + s * 1.5, 1.5, -4), (.26, 3, .3), '#f2b134', skip='-y'); m.box('metalwork', (-6.15 + s * .8, 1.62, -4), (1.2, .1, 2.4), '#5a6068')
        m.box('paint', (-6.15, 2.15, -4.1), (1.65, .55, 3.9), '#ffffff', b=.14); m.box('paint', (-6.15, 2.62, -4.4), (1.4, .5, 2.0), '#ffffff', b=.2); m.box('plain', (-6.15, 2.64, -3.42), (1.2, .34, .04), '#33424e')
        for sx in (-1, 1):
            for z in (-2.8, -5.4): m.tube('plain', [(-6.15 + sx * .86, 1.86, z), (-6.15 + sx * .66, 1.86, z)], .32, 10, '#1f2024')
        for i in range(7): m.box('metalwork', (-7.6 + i * .5, 2.7, -d + .36), (.08, .5 + .12 * (i % 3), .05), '#5a6068', skip='-z')
        m.box('plain', (-7.5, .55, -8.2), (.8, 1.0, .5), '#c8322e', skip='-y -z')
    else: m.poly('metalwork', [(-3.8, 0, -.25), (-.1, 0, -.25), (-.1, top, -.25), (-3.8, top, -.25)], '#cdd2d3', (0, 0, 1))
    m.box('plain', (5.7, .45, -.16), (4.6, 1.0, .3), TRIM, skip='-z'); m.poly('plain', [(3.4, .95, -.2), (8, .95, -.2), (8, 2.9, -.2), (3.4, 2.9, -.2)], '#3a4a52', (0, 0, 1)); m.poly('plain', [(.4, 2.9, -.15), (8, 2.9, -.15), (8, top, -.15), (.4, top, -.15)], WALL, (0, 0, 1))
    m.flood(3.4, 8, .95, 2.9, -.1, '#ffdf9a', .8)
    for x in (3.4, 4.95, 6.5, 8.0) if m.q else (): m.box('metalwork', (x, 1.92, -.12), (.08, 1.95, .1), CHROME, skip='-y +y')
    m.poly('plain', [(.4, 0, -.18), (3.4, 0, -.18), (3.4, 2.9, -.18), (.4, 2.9, -.18)], WALL, (0, 0, 1)); m.doors(1.9, 0, 1.2, 2.3, -.16, '#c8322e', light=AMBER) if m.q else None
    # Three stripes and the name over the bays.
    for k, c in enumerate(('#1f8f95', '#f2b134', '#e8503f')): m.box('plain', (0, h + .1 - k * .2, .03), (w + .1, .19, .1), c, skip='-z')
    m.box('plain', (-4.0, h + .95, .1), (7.6, 1.4, .3), '#1f4f6a', b=.08); m.letters('AUTO', .98, -5.4, h + .95, .27, '#fff1d8', '#0f2f42', .22, .5); m.letters('SERVICE', .56, -2.0, h + .95, .27, AMBER, '#0f2f42', .22, .4, widest=2.9)
    # Out in the yard: tyres in a rack and in stacks, oil drums, a pump for the air.
    if m.q:
        for i, n in enumerate((6, 4, 5)):
            for k in range(n): m.lathe_tyre(9.4 + (i % 2) * .15, .06 + k * .21, .9 + i * .78, .34, .2)
        for i in range(3): m.tube('metalwork', [(-9.3, .05, .8 + i * .66), (-9.3, .92, .8 + i * .66)], .28, 10, ('#1f6fa8', '#c8322e', '#1f6fa8')[i])
        m.box('plain', (3.3, .75, 7.6), (.5, 1.4, .4), '#c8322e', b=.06, skip='-y'); m.box('plain', (3.3, 1.2, 7.82), (.32, .3, .04), CREAM); m.tube('plain', [(3.56, 1.0, 7.6), (3.8, .5, 7.6), (3.6, .25, 7.7), (3.56, .7, 7.75)], .025, 5, '#1f2024')
    m.pool(-6, 3, 4, 4, '#ffe2b0', .6, kerb=99)
    def sign(m):
        m.box('metalwork', (0, 2.9, 0), (.24, 5.8, .24), '#e9e2cf', skip='-y'); m.box('concrete', (0, .06, 0), (1.2, .6, 1.2), '#b0aaa0', skip='-y')
        wheel = arc(0, 6.3, 1.25, 0, 360 - 360 / m.n(12, 24, 24), m.n(12, 24, 24)); m.plate('plain', wheel, -.24, .24, '#24252a', b=.1)
        m.plate('metalwork', arc(0, 6.3, .8, 0, 345, m.n(10, 24, 24)), -.27, .27, '#e9e2cf', b=.04); m.box('plain', (0, 4.3, 0), (3.2, 1.15, .4), '#e8503f', b=.1)
        for turn in (0, 180):
            with m.at(yaw=turn):
                m.letters('AUTO', .72, 0, 4.3, .23, '#fff1d8', '#8a1a20', .22, .5)
                for a in range(5): m.box('plain', (.48 * cos(a * 2 * pi / 5 + pi / 2), 6.3 + .48 * sin(a * 2 * pi / 5 + pi / 2), .28), (.2, .2, .03), '#4a4e58', skip='-z')
                m.tube_([(x, y, .3) for x, y in arc(0, 6.3, 1.02, 0, 360 - 360 / m.n(8, 20, 20), m.n(8, 20, 20))], CYAN, .045, closed=True); m.tube_([(-1.5, 3.8, .24), (1.5, 3.8, .24), (1.5, 4.8, .24), (-1.5, 4.8, .24)], AMBER, .04, closed=True)
    tall_sign(m, 10.2, 9.2, sign)


def lathe_tyre(m, x, y, z, r, t):
    with m.at((x, y, z)): m.lathe('plain', [(r * .55, 0), (r * .92, 0), (r, t * .25), (r, t * .75), (r * .92, t), (r * .55, t), (r * .52, t * .6), (.01, t * .55)], 9, ['#1c1d21', '#24252a', '#2b2c31', '#2b2c31', '#303137', '#24252a', '#141518', '#141518'])
Edge.lathe_tyre = lathe_tyre

MODELS = {'supermarket': (supermarket, 'A supermarket, its car park and its sign'), 'garage': (garage, 'A garage: two bays, an office, tyres and its sign')}

PROPS = os.path.normpath(os.path.join(BASE, '..', '..', '..', 'Maps', 'velora', 'props.json'))
# Where they stand: the middle of the ground each takes (level, off every road), and the way it faces, to its road.
SUPERMARKETS = [((374, 1451.5), 90), ((2164.2, 75.6), 210.8)]      # Porto Velora's on Harbour Lane, among the fields before the town, Otto's on the Eight.
GARAGES = [((-970, 3993.7), 82.6), ((1646.3, 315), 0), ((-1613.4, 3546.5), 26.7), ((4682.4, 3343.4), 319.7), ((-2557.1, 3986.7), 26.7), ((-2498.4, 1122.3), 116.4)]
FUEL = ((1720.4, 1420.4), 98.7)
# The market on Porto Velora's Harbour Lane, by the square, along the kerb: stall by stall.
MARKET = ['market-stall', 'market-stall', 'fish-stall', 'market-stall', 'market-stall']
# The cars in a supermarket's bays (17 a row), row by row, each in its model's own paint.
PARKED = [(0, 2, 'saloon-80s'), (0, 6, 'coupe-80s'), (0, 7, 'pickup'), (0, 11, 'saloon-80s'), (0, 13, 'convertible-80s'), (1, 1, 'pickup'), (1, 4, 'saloon-80s'), (1, 10, 'coupe-80s')]


def place():
    out = []
    for i, (c, yaw) in enumerate(SUPERMARKETS):
        out.append({'model': 'base:supermarket', 'at': list(c), 'yaw': yaw, 'clear': 36})
        a = yaw * pi / 180
        for k, (row, bay, car) in enumerate(PARKED):
            bay = 15 - bay if i else bay; x, z = -21.6 + 2.7 * (bay + .5), (-8, -19.4)[row]
            at = [round(c[0] + x * cos(a) - z * sin(a), 2), round(c[1] + x * sin(a) + z * cos(a), 2)]
            out.append({'model': 'base:' + car, 'at': at, 'yaw': round((yaw + (180 if (row + k) % 2 else 0)) % 360, 1)})
    for c, yaw in GARAGES: out.append({'model': 'base:garage', 'at': list(c), 'yaw': yaw, 'clear': 17})
    # (A roadside scene's road is on its left.)
    out.append({'scene': 'fuel-stop', 'at': list(FUEL[0]), 'yaw': (FUEL[1] + 90) % 360, 'clear': 14})
    world = json.load(open(os.path.join(os.path.dirname(PROPS), 'map.json')))['world']
    lane = next([p[:2] for p in r['points']] for r in world['network']['roads'] if r['name'] == 'Harbour Lane' and r['points'][-1][:2] == [450, 3000])[::-1]
    run = 86
    for stall in MARKET:
        # (Along the road's own line, its open side to the shops.)
        s, k = run, 0
        while True:
            a, b = lane[k], lane[k + 1]; l = ((b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2) ** .5
            if s <= l: break
            s -= l; k += 1
        d = ((b[0] - a[0]) / l, (b[1] - a[1]) / l); r = (-d[1], d[0])      # The east side.
        out.append({'model': 'base:' + stall, 'at': [round(a[0] + d[0] * s + r[0] * 6.9, 2), round(a[1] + d[1] * s + r[1] * 6.9, 2)], 'yaw': round(atan2(r[1], r[0]) * 180 / pi % 360, 1), 'clear': 2.4})
        run += 7
    text = open(PROPS).read(); have = json.loads(text)['props']; new = [x for x in out if x not in have]
    if not new: return
    end = text.rindex(']'); head = text[:end].rstrip()
    open(PROPS, 'w').write(head + ''.join(',\n    ' + json.dumps(x) for x in new) + '\n  ' + text[end:])
    print(len(new), 'placements')


if __name__ == '__main__':
    for name, (f, note) in MODELS.items():
        t = []
        for q in (1, 0):
            m = Edge(name, q, folder='buildings', note=note)
            # Turned to face north: a `stand` part's own faces are drawn about its pivot, so they're turned too.
            with m.at(yaw=180): f(m)
            t.append(m.write(SCRIPT))
        print('%-14s %6d %6d' % (name, *t))
    if '--place' in sys.argv: place()
