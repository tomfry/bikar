"""Porto Velora's nightlife: the fronts of the Quayside, in Content/Maps/velora/models. Plain Python, nothing to install.

    python3 Tools/models/gen/velora_nightlife.py             # the models
    python3 Tools/models/gen/velora_nightlife.py --place     # and where they stand: props.json and scenes/

A club, a picture house, an arcade, a roller rink, a juice bar, a hotel, a record shop, a diner and the plain fronts between them,
every name made up. By day they're painted Art Deco with unlit tubes; at night the tubes glow and each front lays its colours on
the pavement and the road. Nothing blinks. Each model's middle is its origin, its street front 7 m north of it, on level ground."""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import street_race_kit as kit
from street_race_kit import Model, mul, mix, arc, rgb, sin, cos, pi

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'Content', 'Maps', 'velora'))
SCRIPT = 'Tools/models/gen/velora_nightlife.py'
F = 7.0                                    # the front, out from the middle
PINK, CYAN, AMBER, CORAL, VIOLET, GREEN, WHITE = '#ff3d94', '#27dcf2', '#ffb02e', '#ff6a4d', '#a866ff', '#35e08e', '#fff1d8'
CREAM, INK, CHROME = '#f6ead2', '#1b1c26', '#c4ccd4'
kit.GLYPHS.update({
    'W': (1.3, [[(0, 1), (.25, 0), (.5, .65), (.75, 0), (1, 1)]]), 'X': (1, [[(0, 0), (1, 1)], [(0, 1), (1, 0)]]),
    'J': (.8, [[(1, 1), (1, .2), (.72, 0), (.28, 0), (0, .2)]]), 'Z': (1, [[(0, 1), (1, 1), (0, 0), (1, 0)]]), '-': (.6, [[(0, .5), (1, .5)]]),
    '7': (.95, [[(0, 1), (1, 1), (.35, 0)]]), '9': (.95, [[(1, .5), (.28, .5), (0, .7), (0, .85), (.28, 1), (.72, 1), (1, .8), (1, .2), (.72, 0), (.1, 0)]]),
    '3': (.95, [[(0, 1), (.72, 1), (1, .85), (1, .65), (.72, .5), (1, .35), (1, .15), (.72, 0), (0, 0)], [(.3, .5), (.72, .5)]]),
})
# The window picture's lit windows in warm colours, some in cool ones, and dark ones (column, row from the top).
LIT = [(0, 0), (2, 0), (3, 0), (2, 1), (1, 3), (5, 3), (6, 3), (8, 3), (4, 5), (1, 6), (10, 6), (13, 7), (5, 8), (1, 9), (8, 9), (6, 11), (9, 13), (0, 14), (13, 15), (4, 5)]
COOL = [(10, 0), (6, 4), (13, 4), (7, 5), (9, 7), (14, 7), (5, 9), (4, 13), (2, 14)]
DARK = [(1, 0), (4, 0), (7, 1), (3, 2), (9, 2), (2, 3), (0, 4), (9, 5), (12, 6), (0, 8), (10, 10), (1, 12)]


def width(s, h, gap=.38, squeeze=1.0): return (sum(.32 if c == ' ' else kit.GLYPHS[c][0] * .72 * squeeze for c in s) + gap * .72 * squeeze * (len(s) - 1)) * h


class Front(Model):
    def path(m): return os.path.join(ROOT, 'models', m.name + ('.far', '')[m.q] + '.obj')

    # --- light, there only at night
    def floor(m, x0, x1, z0, z1, y, col, k, uv=(.3, .7, .3, .7)):
        """Light on a floor or a pavement above the ground. Five corners: the ride lays a plain square of light on the ground itself."""
        a, b, c, d = uv; xm, um = (x0 + x1) / 2, (a + b) / 2
        m.poly('light', [(x0, y, z0), (x0, y, z1), (xm, y, z1), (x1, y, z1), (x1, y, z0)], mul(col, k), (0, 1, 0), [(a, c), (a, d), (um, d), (b, d), (b, c)])
    def pool(m, x, z, rx, rz, col, k=.6, kerb=F + 4.55):
        """A pool of light in front: on the pavement as far as its kerb, on the road beyond."""
        k = min(1, k * 1.5); z0, z1 = max(z - rz, F + .42), z + rz; v = lambda q: (q - z + rz) / (2 * rz)
        if z0 < kerb: m.floor(x - rx, x + rx, z0, min(z1, kerb), .2, col, k, (0, 1, v(z0), v(min(z1, kerb))))
        z0 = max(z0, kerb)
        if z1 > z0 + .1: m.poly('light', [(x - rx, .06, z0), (x - rx, .06, z1), (x + rx, .06, z1), (x + rx, .06, z0)], mul(col, k), (0, 1, 0), [(0, v(z0)), (0, v(z1)), (1, v(z1)), (1, v(z0))])
    def wash(m, x0, x1, y0, y1, z, col, k=.6, uv=(0, 1, 0, 1)):
        a, b, c, d = uv
        m.poly('light', [(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], mul(col, k), (0, 0, 1), [(a, c), (b, c), (b, d), (a, d)])
    def flood(m, x0, x1, y0, y1, z, col, k=.6): m.wash(x0, x1, y0, y1, z, col, k, (.3, .7, .3, .7))
    def up(m, x0, x1, y0, y1, z, col, k=.7): m.wash(x0, x1, y0, y1, z, col, k * .55, (.4, .6, .5, 1))         # bright at its foot, fading up
    def down(m, x0, x1, y0, y1, z, col, k=.7): m.wash(x0, x1, y0, y1, z, col, k, (.4, .6, 0, .5))       # bright at its head, fading down

    # --- tubes: muted glass by day, bright at night
    def tube_(m, pts, col, r=.045, closed=False):
        m.tube('glow-1.8', pts, r, 3, mul(col, .66), caps=False, closed=closed)
    def line(m, x0, x1, y, z, col, r=.045, spread=.7, k=.55):
        m.tube_([(x0, y, z), (x1, y, z)], col, r)
        m.wash(x0, x1, y - spread, y + spread, z - .03, col, k, (.45, .55, 0, 1))
    def neon(m, s, h, x, y, z, col, board=CREAM, thick=.085, glow=.6, widest=None):
        w = min(width(s, h), widest or 99)
        if board and m.q:
            m.text('plain', s, h, h * .21, (x, y), z, board, widest=widest)
        m.text('glow-1.8', s, h, h * (thick if m.q else thick * 1.5), (x, y), z + .06, mul(col, .66), widest=widest)
        m.wash(x - w / 2 - h * .8, x + w / 2 + h * .8, y - h * 1.25, y + h * 1.25, z + .09, col, glow)
    def bulbs(m, x0, x1, y, z, every=.4, col='#ffe2a0', r=.05):
        n = max(1, round((x1 - x0) / every))
        if not m.q: m.poly('glow-1.8', [(x0, y - r * .6, z), (x1, y - r * .6, z), (x1, y + r * .6, z), (x0, y + r * .6, z)], mul(col, .5)); return
        for i in range(n + 1):
            x = x0 + (x1 - x0) * i / n
            m.poly('glow-1.8', [(x - r, y, z), (x, y - r, z), (x + r, y, z), (x, y + r, z)], mul(col, .7), (0, 0, 1))
    def blade(m, x, y0, y1, out, s, col, board, z=F, h=None, back=None):
        """A tall sign standing out from the wall over the pavement, read from both ways along the street."""
        t, mid = .3, z + .35 + out / 2
        m.box('metalwork', (x, (y0 + y1) / 2, mid), (t, y1 - y0, out), board, b=.05)
        for y in (y0 + .6, y1 - .6): m.box('metalwork', (x, y, z + .2), (.12, .12, .5), INK)
        n = len(s); h = h or (y1 - y0 - .7) / n * .74; step = (y1 - y0 - .7) / n
        for sg in (90, -90):
            with m.at((x, 0, mid), yaw=-sg):
                for i, c in enumerate(s):
                    if c == ' ': continue
                    y = y1 - .35 - step * (i + .5)
                    if m.q: m.text('plain', c, h, h * .24, (0, y), t / 2 + .02, CREAM)
                    m.text('glow-1.8', c, h, h * .1, (0, y), t / 2 + .06, mul(col, .66))
                o = out / 2 - .07; r = [(-o, y0 + .07, t / 2 + .05), (o, y0 + .07, t / 2 + .05), (o, y1 - .07, t / 2 + .05), (-o, y1 - .07, t / 2 + .05)]
                m.tube_(r, back or col, .03, closed=True)
                m.wash(-out * .9, out * .9, y0 - .8, y1 + .8, t / 2 + .1, col, .5)

    # --- walls
    def window(m, x, y, w, h, z, cell):
        i, j = cell; u0, u1, v0, v1 = (i + 3.5 / 32) / 16, (i + 28.5 / 32) / 16, 1 - (j + 28.5 / 32) / 16, 1 - (j + 4.5 / 32) / 16
        m.poly('windows', [(x - w / 2, y - h / 2, z), (x + w / 2, y - h / 2, z), (x + w / 2, y + h / 2, z), (x - w / 2, y + h / 2, z)], '#ffffff', (0, 0, 1), [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
        if m.q: m.box('plain', (x, y - h / 2 - .06, z + .07), (w + .2, .1, .16), CREAM, skip='-z')
    def cell(m, share=.62):
        r = m.rng.random(); return m.rng.choice(LIT if r < share * .8 else COOL if r < share else DARK)
    def shell(m, w, h, wall, g=4.2, depth=3.0, open=True, mat='render-wall', roof='#a29c92', back=5.0, inside='#5a4a48'):
        """The block: its upper walls on the front plane, its ground floor open behind it by `depth`."""
        m.box(mat, (0, (g + h) / 2, (F - back) / 2), (w, h - g, F + back), wall, skip='+y')
        z = F - depth
        if open: m.box('plain', (0, g / 2, (z - back) / 2), (w, g, z + back), inside, skip='-y +y')
        else: m.box(mat, (0, g / 2, (F - back) / 2), (w, g, F + back), wall, skip='-y +y')
        m.poly('plain', [(-w / 2, h, -back), (-w / 2, h, F), (w / 2, h, F), (w / 2, h, -back)], roof, (0, 1, 0))
        for z_ in (F - .15, -back + .15): m.box(mat, (0, h + .35, z_), (w, .7, .3), wall, skip='-y')
        for s in (-1, 1): m.box(mat, (s * (w / 2 - .15), h + .35, (F - back) / 2), (.3, .7, F + back - .6), wall, skip='-y')
        if m.q: m.box('plain', (w * .2, h + .5, -back * .3), (2.4, 1.0, 1.8), '#8b8f94', skip='-y')
        m.poly('concrete', [(-w / 2, .16, z), (-w / 2, .16, F + .4), (w / 2, .16, F + .4), (w / 2, .16, z)], '#b9b0a4', (0, 1, 0))
        m.box('concrete', (0, 0, F + .4), (w, .32, .02), '#a69e92', skip='-y +y')
    def pier(m, x, w, g, col, mat='render-wall', foot=INK, depth=3.0):
        m.box(mat, (x, g / 2, F - depth / 2), (w, g, depth), col, skip='-y +y -z')
        m.box('plain', (x, .35, F + .02), (w + .06, .5, .1), foot, skip='-z -y')
    def glazing(m, x0, x1, y0, y1, col=CHROME, n=3):
        if not m.q: return
        for i in range(n + 1): m.box('metalwork', (x0 + (x1 - x0) * i / n, (y0 + y1) / 2, F - .1), (.07, y1 - y0, .08), col, skip='-y +y')
        m.box('metalwork', ((x0 + x1) / 2, y1 - .7, F - .1), (x1 - x0, .06, .08), col); m.box('metalwork', ((x0 + x1) / 2, y0 + .25, F - .1), (x1 - x0, .5, .1), mul(col, .55), skip='-y')
    def doors(m, x, y0, w, h, z, col, glass='#33424e', light=AMBER):
        for s in (-1, 1):
            c = x + s * w / 4
            m.box('plain', (c, y0 + h / 2, z + .05), (w / 2 - .04, h, .1), col, skip='-z -y')
            if m.q:
                m.poly2('plain', [(px, py, z + .11) for px, py in arc(c, y0 + h * .66, .32, 0, 330, 11)], glass, (0, 0, 1))
                m.flood(c - .25, c + .25, y0 + h * .66 - .25, y0 + h * .66 + .25, z + .13, light, 1)
                m.box('metalwork', (x + s * .12, y0 + h * .45, z + .14), (.05, .7, .06), CHROME)
    def poster(m, x, y, z, col, col2, w=1.1, h=1.6):
        m.box('metalwork', (x, y, z + .03), (w + .16, h + .16, .06), CHROME, skip='-z')
        m.poly('plain', [(x - w / 2, y - h / 2, z + .07), (x + w / 2, y - h / 2, z + .07), (x + w / 2, y + h / 2, z + .07), (x - w / 2, y + h / 2, z + .07)], [mul(col, .7), mul(col, .7), col2, col2], (0, 0, 1))
        if m.q:
            m.poly2('plain', [(px, py, z + .08) for px, py in arc(x, y + h * .12, w * .3, 0, 330, 11)], mix(col2, '#fff6c0', .7), (0, 0, 1))
            for k in range(3): m.box('plain', (x, y - h * (.2 + .09 * k), z + .08), (w * (.8 - .15 * k), .05, .02), CREAM, skip='-z')
        m.flood(x - w / 2, x + w / 2, y - h / 2, y + h / 2, z + .1, WHITE, .8)
    def canopy(m, x, w, y, out, col, edge):
        m.box('plain', (x, y, F + out / 2), (w, .3, out), col, b=.04)
        if m.q: m.box('metalwork', (x, y, F + out), (w + .04, .1, .04), edge)
    def awning(m, x0, x1, y, out, a, b, n=8):
        w = (x1 - x0) / n
        for i in range(n if m.q else 1):
            u0, u1 = (x0 + i * w, x0 + (i + 1) * w) if m.q else (x0, x1); c = (a, b)[i % 2] if m.q else mix(a, b, .5)
            m.poly('plain', [(u0, y - .8, F + out), (u1, y - .8, F + out), (u1, y, F + .02), (u0, y, F + .02)], c, (0, .8, .6))
            m.poly('plain', [(u0, y - 1.05, F + out), (u1, y - 1.05, F + out), (u1, y - .8, F + out), (u0, y - .8, F + out)], c, (0, 0, 1))
    def crest(m, x, h, steps, col, trim, d=.5):
        """A stepped Art Deco gable: (half width, rise) from the outside in."""
        y = h + .7
        for w, r in steps:
            m.box('render-wall', (x, y + r / 2, F - d / 2 + .06), (w * 2, r, d + .1), col, skip='-y')
            if m.q: m.box('plain', (x, y + r, F - d / 2 + .1), (w * 2 + .12, .12, d + .2), trim)
            y += r
        return y
    def fins(m, xs, y0, y1, col, w=.28, d=.3):
        for x in xs: m.box('plain', (x, (y0 + y1) / 2, F + d / 2), (w, y1 - y0, d), col, b=.04, skip='-z')
    def sides(m, w, h, floors, g=4.2, back=5.0):
        """A few windows in the side walls, for whoever rides in from either end."""
        for s in (-1, 1):
            with m.at(yaw=-90 * s):
                for f in range(floors):
                    y = g + (h - g) * (f + .5) / floors
                    for z in (-3.6, .2, 3.8): m.window(-s * z, y, 1.3, 1.5, w / 2 + .02, m.cell())


def base(m, w, h, wall, floors, bays, trim=CREAM, tube=CYAN, g=4.2, x0=None, x1=None, share=.62):
    """The upper floors: rows of windows under eyebrows, a tube along each."""
    x0, x1 = -w / 2 + .9 if x0 is None else x0, w / 2 - .9 if x1 is None else x1; step = (h - g) / floors
    for f in range(floors):
        y = g + step * (f + .48)
        for i in range(bays): m.window(x0 + (x1 - x0) * (i + .5) / bays, y, min(1.9, (x1 - x0) / bays * .72), min(1.75, step * .56), F + .02, m.cell(share))
        m.box('plain', ((x0 + x1) / 2, y + step * .34, F + .22), (x1 - x0 + .5, .14, .46), trim, skip='-z')
        if tube: m.line(x0, x1, y + step * .34 - .12, F + .4, tube, .035, .8, .5)
    m.sides(w, h, floors, g)


# --- the houses of the night

def club(m):
    w, h, wall = 26, 10.5, '#1f7f8c'
    m.shell(w, h, wall, open=False); z = F
    m.box('plain', (0, 2.1, F + .05), (8.4, 4.2, .12), '#3a1c4a', skip='-z -y')
    for x in (-2.2, 2.2): m.doors(x, .16, 2.6, 2.9, F + .1, '#d8456f', light=PINK)
    m.canopy(0, 9.4, 4.35, 2.5, CREAM, PINK); m.bulbs(-4.5, 4.5, 4.35, F + 2.55, .34)
    for x in (-4.55, 4.55): m.tube('metalwork', [(x, .16, F + 2.3), (x, 4.2, F + 2.3)], .07, m.n(4, 8, 8), '#d9b25a')
    m.down(-4.2, 4.2, .2, 4.2, F + .2, PINK, .9)
    # The name, and a sun going down over the tide.
    m.neon('CLUB MAREA', 1.55, 0, 5.75, F + .08, PINK, glow=.85)
    top = m.crest(0, h, [(7, 1.1), (5.2, 1.0), (3.6, .8)], wall, CREAM); cy = 7.9
    for i in range(6 if m.q else 3):
        k = i / (6 if m.q else 3); y = cy + .15 + 2.7 * k; r = (2.95 ** 2 - (y - cy) ** 2) ** .5
        m.poly('glow-1.8', [(-r, y, F + .14), (r, y, F + .14), (r * .97, y + .26 + .02 * i, F + .14), (-r * .97, y + .26 + .02 * i, F + .14)], mul(mix(PINK, AMBER, k), .62), (0, 0, 1))
    m.wash(-5, 5, cy - 2, cy + 5, F + .2, CORAL, .75)
    for k in range(2):
        n = m.n(8, 24, 24); m.tube_([(-4.6 + 9.2 * i / n, cy - .25 - .42 * k + .13 * sin(i / n * 5 * pi + k * 1.6), F + .16) for i in range(n + 1)], CYAN, .05)
    # Ribbed wings: glass blocks lit from inside, fins, a line of cyan along the top.
    for s in (-1, 1):
        x = s * 8.9
        m.box('plain', (x, 5.1, F + .06), (3.6, 7.6, .14), '#a9d6d4', skip='-z')
        if m.q:
            for i in range(1, 6): m.box('plain', (x - 1.8 + 3.6 * i / 6, 5.1, F + .14), (.05, 7.6, .04), '#dff2ee', skip='-z')
            for i in range(1, 11): m.box('plain', (x, 1.3 + 7.6 * i / 11, F + .14), (3.6, .05, .04), '#dff2ee', skip='-z')
        m.flood(x - 1.8, x + 1.8, 1.3, 8.9, F + .18, CYAN, .75)
        m.fins([x - 2.1, x + 2.1, s * 12.4], .2, h + .5, CREAM)
        for q in (x - 2.1, x + 2.1): m.tube_([(q, .6, F + .34), (q, h + .3, F + .34)], VIOLET, .04)
        m.up(min(x - 3.6, x + 3.6), max(x - 3.6, x + 3.6), .2, 7, F + .05, VIOLET, .7)
        m.line(min(s * 6.6, s * 12.8), max(s * 6.6, s * 12.8), h + .3, F + .1, CYAN)
        m.poster(s * 5.6, 2.2, F, '#2a3f9a' if s < 0 else '#b8285e', '#ff8a5a' if s < 0 else '#ffcf5a')
    m.blade(12.6, 3.9, 11.6, 1.5, 'MAREA', PINK, '#3a1c4a', back=CYAN)
    m.sides(w, h, 2)
    m.pool(0, F + 2.6, 7, 4.6, PINK, .95); m.pool(-9, F + 3, 5.5, 5, CYAN, .7); m.pool(9.5, F + 3, 5.5, 5, VIOLET, .8); m.pool(2, F + 8, 9, 7, PINK, .7)


def cinema(m):
    w, h, wall, red = 24, 12.5, '#f3e3c3', '#c93a32'
    m.shell(w, h, wall, inside='#7a2c30', depth=3.4)
    for x, pw in ((-11.2, 1.6), (11.2, 1.6), (-6.2, .7), (6.2, .7)): m.pier(x, pw, 4.2, red, depth=3.4)
    z = F - 3.4
    for x in (-3.4, 0, 3.4): m.doors(x, .16, 2.6, 2.8, z, '#e8c46a', light=WHITE)
    m.flood(-10.4, 10.4, .2, 4.2, z + .2, AMBER, .75)
    for x in (-8.7, 8.7): m.poster(x - .8, 2.1, z, '#7a2a8a', '#ff9a6a'); m.poster(x + .8, 2.1, z, '#1f5a8a', '#9be8d8')
    m.box('plain', (-4.9, 1.0, F - .9), (1.5, 1.7, 1.2), red, b=.1, skip='-y'); m.box('metalwork', (-4.9, 2.9, F - .9), (1.6, .2, 1.3), '#d9b25a', b=.04)      # the ticket booth
    for x in (-5.6, -4.2): m.box('metalwork', (x, 2.3, F - .4), (.07, 1.0, .07), '#d9b25a')
    m.flood(-5.6, -4.2, 1.85, 2.8, F - .5, WHITE, .8)
    # The marquee over the pavement: a slab with a slant to each side, its films in black letters on lit panels.
    y0, y1, out = 4.25, 6.35, 2.9; a, b = 8.2, 6.6
    P = [(-a, F), (-b, F + out), (b, F + out), (a, F)]
    for (p, q) in zip(P, P[1:]):
        l = math.dist(p, q); n = (-(q[1] - p[1]) / l, 0, (q[0] - p[0]) / l)
        m.poly('plain', [(p[0], y0, p[1]), (q[0], y0, q[1]), (q[0], y1, q[1]), (p[0], y1, p[1])], '#fbf4e2', n)
        for y in (y0, y1): m.beam('metalwork', (p[0] + n[0] * .04, y, p[1] + n[2] * .04), (q[0] + n[0] * .04, y, q[1] + n[2] * .04), .2, .26, red)
        k = max(2, round(l / .36)) if m.q else 0
        for y in (y0, y1):
            for i in range(k):
                t = (i + .5) / k; c = (p[0] + (q[0] - p[0]) * t + n[0] * .16, y, p[1] + (q[1] - p[1]) * t + n[2] * .16); s = (n[2] * .055, 0, -n[0] * .055)
                m.poly('glow-1.8', [(c[0] - s[0], c[1], c[2] - s[2]), (c[0], c[1] - .055, c[2]), (c[0] + s[0], c[1], c[2] + s[2]), (c[0], c[1] + .055, c[2])], mul('#ffdf98', .7), n)
        e = .05; m.poly('light', [(p[0] + n[0] * e, y0 + .15, p[1] + n[2] * e), (q[0] + n[0] * e, y0 + .15, q[1] + n[2] * e), (q[0] + n[0] * e, y1 - .15, q[1] + n[2] * e), (p[0] + n[0] * e, y1 - .15, p[1] + n[2] * e)], mul('#ffe9bd', 1), n, [(.38, .4), (.62, .4), (.62, .6), (.38, .6)])
    m.poly('plain', [(x, y0, z_) for x, z_ in P], '#e9d9b0', (0, -1, 0)); m.poly('plain', [(x, y1, z_) for x, z_ in P], '#8f8a80', (0, 1, 0))
    m.poly('light', [(x * .97, y0 - .03, z_) for x, z_ in P], mul(AMBER, .8), (0, -1, 0), [(.3, .5), (.4, .6), (.6, .6), (.7, .5)])
    m.text('plain', 'THE LONG CLIMB', .72, .13, (0, 5.75), F + out + .07, INK); m.text('plain', '7 30   LAST WHEEL HOME   9 30', .4, .075, (0, 4.85), F + out + .07, '#a3262a')
    # The tower: fins, its name down it, both ways along the street.
    m.crest(0, h, [(4.6, 1.2), (3.2, 1.3), (1.9, 1.5)], wall, red)
    m.fins([-4.4, -3.4, 3.4, 4.4], 6.4, h + 1.6, red)
    for x in (-3.9, 3.9): m.tube_([(x, 6.6, F + .12), (x, h + 1.5, F + .12)], CORAL, .06)
    m.up(-4.8, 4.8, 6.4, h + 3, F + .1, CORAL, .85)
    m.neon('CINEMA', 1.35, 0, h - 1.4, F + .1, AMBER, '#8f2430', glow=.8, widest=6.2)
    m.box('plain', (0, h - 3.6, F + .06), (6, 1.7, .1), '#8f2430', skip='-z')
    if m.q:                                            # a film's reel, and the light from it
        for r in (.7, .16): m.tube_([(x, y, F + .16) for x, y in arc(-1.9, h - 3.6, r, 0, 330, 11)], WHITE, .035, closed=True)
        for i in range(3): m.tube_([(-1.0, h - 3.6 + .1 * (i - 1), F + .16), (2.6, h - 3.6 + .6 * (i - 1), F + .16)], (CYAN, WHITE, PINK)[i], .035)
    for s in (-1, 1):
        for i in range(2): m.window(s * (6.6 + 3 * i), 8.1, 1.7, 2.0, F + .02, m.cell()); m.window(s * (6.6 + 3 * i), 10.9, 1.7, 1.5, F + .02, m.cell())
        m.line(min(s * 5.2, s * 11.8), max(s * 5.2, s * 11.8), h + .2, F + .1, CORAL); m.up(min(s * 5, s * 12), max(s * 5, s * 12), 6.3, 11, F + .05, CORAL, .5)
    m.blade(-11.4, 4.6, 13.8, 1.6, 'CINEMA', AMBER, red, back=WHITE)
    m.sides(w, h, 2)
    m.pool(0, F + 2.2, 9.5, 4.5, AMBER, .95); m.pool(0, F + 8, 9, 7, CORAL, .7); m.pool(-11, F + 3.5, 4.5, 4.5, AMBER, .5)


def heart(m, x, y, z, p, col):
    rows = ['.XX.XX.', 'XXXXXXX', 'XXXXXXX', '.XXXXX.', '..XXX..', '...X...']
    for j, r in enumerate(rows):
        i = 0
        while i < 7:
            if r[i] == '.': i += 1; continue
            k = i
            while k < 7 and r[k] == 'X' and (j != 1 or (k != 1) or k == i): k += 1
            a, b, y0 = x + (i - 3.5) * p, x + (k - 3.5) * p, y + (3 - j - 1) * p
            m.poly('glow-1.8', [(a, y0 + .02, z), (b, y0 + .02, z), (b, y0 + p - .02, z), (a, y0 + p - .02, z)], mul(col, .62), (0, 0, 1)); i = k
    m.wash(x - p * 6, x + p * 6, y - p * 5, y + p * 5, z + .03, col, .55)


def arcade(m):
    w, h, wall = 18, 8.4, '#7458c4'
    m.shell(w, h, wall, depth=4, inside='#2c2358')
    for x, pw in ((-8.5, 1), (8.5, 1), (0, .5)): m.pier(x, pw, 4.2, '#f2c33c', depth=.6)
    m.box('render-wall', (-8.86, 2.1, F - 2), (.2, 4.2, 4), wall, skip='-y +y'); m.box('render-wall', (8.86, 2.1, F - 2), (.2, 4.2, 4), wall, skip='-y +y')
    m.flood(-8, 8, .2, 4.2, F - 3.95, VIOLET, .8); m.floor(-8, 8, F - 4, F + .4, .2, PINK, .7)
    # The machines, each its own colour, their screens lit all day.
    cols = ['#e23b4e', '#2aa7d8', '#f2b12c', '#38b070', '#d8489a', '#4a5ad0', '#ef7a2e', '#22b8a8']
    for i in range(8):
        x = -6.9 + 13.8 * i / 7; c = cols[i]; z = F - 2.9
        m.box('plain', (x, 1.05, z), (1.0, 1.8, .9), c, skip='-y -z'); m.box('plain', (x, 2.25, z - .05), (1.0, .36, .8), mul(c, .6), skip='-z')
        if m.q: m.box('plain', (x, 1.12, z + .55), (.96, .12, .36), INK)
        s = (CYAN, GREEN, AMBER, PINK)[i % 4]
        m.poly('glow-1.2', [(x - .36, 1.32, z + .47), (x + .36, 1.32, z + .47), (x + .36, 1.95, z + .46), (x - .36, 1.95, z + .46)], [mul(s, .3), mul(s, .3), mul(s, .75), mul(s, .75)], (0, 0, 1))
        m.wash(x - 1, x + 1, .5, 2.9, z + .5, s, .6)
    m.glazing(-8, -.3, .16, 4.2, CHROME, 3); m.glazing(.3, 8, .16, 4.2, CHROME, 3)
    m.box('plain', (0, 4.35, F + .5), (w, .5, 1.1), '#f2c33c', b=.05); m.bulbs(-8.8, 8.8, 4.35, F + 1.08, .4, CYAN)
    m.neon('ARCADE', 1.75, -1.6, 6.15, F + .1, CYAN, '#2c2358', glow=.85); heart(m, 6.7, 6.2, F + .1, .28, PINK)
    # A staircase of colour along the parapet.
    for i, c in enumerate((PINK, CORAL, AMBER, GREEN, CYAN, VIOLET)): m.line(-8.8 + i * .9, 8.8 - i * .9, h + .9 + i * .24, F + .06, c, .04, .4, .35)
    m.box('render-wall', (0, h + 1.3, F - .15), (w, 1.4, .3), '#2c2358', skip='-y'); m.sides(w, h, 1)
    m.pool(-4, F + 2.6, 6, 4.6, VIOLET, .95); m.pool(5, F + 2.6, 5.5, 4.6, PINK, .85); m.pool(0, F + 8, 8, 7, CYAN, .7)


def roller(m):
    w, h = 26, 7.2; wall = '#f5c64a'
    m.shell(w, h, wall, open=False)
    # A bowed gable, banded like a sunset.
    bands = ['#d8456f', '#ef6a4a', '#f59a3c', '#f5c64a', '#fbe6b0']; n = m.n(10, 22, 22); H = 5.2
    for i, c in enumerate(bands):
        s0, s1 = 1 - i * .16, 1 - (i + 1) * .16 if i < 4 else 0; R = lambda s: [(-(w / 2) * s * cos(pi * k / n), h + .3 + H * s * sin(pi * k / n)) for k in range(n + 1)]
        A, B = R(s0), R(s1)
        for k in range(n):
            q = [(*A[k], F + .02), (*A[k + 1], F + .02), (*B[k + 1], F + .02), (*B[k], F + .02)]
            m.poly('plain', q if s1 else q[:3], c, (0, 0, 1))
            if i == 0: m.poly('roof-metal', [(*A[k], F + .3), (*A[k + 1], F + .3), (A[k + 1][0], A[k + 1][1], -5), (A[k][0], A[k][1], -5)], '#b9c0c4', (A[k][0], (A[k][1] - h) * 2 + .1, 0))
            if i == 0: m.poly('render-wall', [(*A[k], -5), (*A[k + 1], -5), (0, h, -5)], wall, (0, 0, -1))
        if i in (0, 2, 4) or m.q: m.tube_([(x, y, F + .1) for x, y in A[1:-1]], (PINK, CORAL, AMBER, WHITE, WHITE)[i], .05)
    m.wash(-13, 13, h - 4, h + 9, F + .14, CORAL, .8)
    m.box('plain', (0, h + .1, F + .2), (w, .5, .5), CREAM, b=.04)
    m.neon('ROLLER DISCO', 1.6, 0, 5.75, F + .1, CYAN, '#8a2a5a', glow=.8)
    if m.q:                                             # a skate in tubes
        k, bx, by = 1.05, 0, h + 1.35
        m.tube_([(bx + x * k, by + y * k, F + .16) for x, y in ((-.9, 2.3), (-.95, .5), (1.2, .5), (1.25, .95), (.75, 1.25), (.05, 1.45), (0, 2.3))], WHITE, .05, closed=True)
        for x in (-.6, .8): m.tube_([(bx + px * k, by + py * k, F + .16) for px, py in arc(x, .1, .3, 0, 330, 11)], PINK, .05, closed=True)
        m.tube_([(bx - .95 * k, by + 1.9 * k, F + .16), (bx + .02 * k, by + 1.9 * k, F + .16)], CYAN, .04)
    m.box('plain', (0, 2.05, F + .05), (9, 4.1, .1), '#8a2a5a', skip='-z -y')
    for x in (-2.9, 0, 2.9): m.doors(x, .16, 2.4, 2.8, F + .08, '#22a8b8', light=CYAN)
    m.canopy(0, 10, 4.2, 1.9, '#22a8b8', AMBER); m.bulbs(-4.9, 4.9, 4.2, F + 1.94, .38, PINK); m.down(-4.6, 4.6, .2, 4.1, F + .2, CYAN, .85)
    for s in (-1, 1):
        for i, c in enumerate(('#d8456f', '#ef6a4a', '#22a8b8')): m.box('plain', (s * 9.2, 1.5 + i * .5, F + .03), (7.4, .34, .08), c, skip='-z')
        m.poster(s * 7.4, 3.6 - 1.2, F + .06, '#22307a', '#ff7ab0'); m.poster(s * 9.4, 2.4, F + .06, '#0f6a6a', '#ffd05a')
        m.up(min(s * 5, s * 12.9), max(s * 5, s * 12.9), .2, 6, F + .04, PINK, .75)
        m.fins([s * 12.75], .2, h + .4, CREAM)
    m.sides(w, h, 1)
    m.pool(0, F + 2.4, 7, 4.6, CYAN, .9); m.pool(-9, F + 3, 5, 5, PINK, .8); m.pool(9, F + 3, 5, 5, CORAL, .85); m.pool(0, F + 8, 9, 7, CORAL, .7)


def bar(m):
    w, h, wall = 18, 7.6, '#f2866a'
    m.shell(w, h, wall, depth=3.6, inside='#205e62')
    for x, pw in ((-8.6, .8), (8.6, .8), (-3, .5), (3, .5)): m.pier(x, pw, 4.2, CREAM, depth=.7)
    for s in (-1, 1): m.box('render-wall', (s * 8.86, 2.1, F - 1.8), (.2, 4.2, 3.6), wall, skip='-y +y')
    z = F - 3.6
    m.flood(-8.2, 8.2, .2, 4.2, z + .05, '#ff9a5a', .85); m.floor(-8, 8, z, F + .4, .2, AMBER, .7)
    m.box('boards', (0, .75, z + 1.3), (11, 1.15, .7), '#8a4a30', skip='-y'); m.box('plain', (0, 1.38, z + 1.3), (11.3, .1, .9), CREAM); m.line(-5.5, 5.5, 1.2, z + 1.72, CYAN, .03, .6, .7)
    if m.q:
        for y in (1.9, 2.5):                            # bottles of squash and fruit along the back
            m.box('plain', (0, y, z + .16), (9.6, .05, .3), CREAM, skip='-z')
            for i in range(20): c = ('#ff8a3a', '#ff4f6a', '#ffd23a', '#6ad06a', '#4ac8d8')[(i * 3 + int(y * 7)) % 5]; m.box('plain', (-4.6 + i * .485, y + .2, z + .16), (.16, .36, .12), c, skip='-z -y')
        for i in range(6):
            x = -4.6 + 1.84 * i; m.tube('metalwork', [(x, .16, z + 2.15), (x, .85, z + 2.15)], .03, 4, CHROME, caps=False); m.box('plain', (x, .9, z + 2.15), (.36, .1, .36), '#e04f6a', b=.04)
    m.awning(-8.8, 8.8, 4.15, 1.7, '#22a39c', CREAM, 16)
    base(m, w, h, wall, 1, 5, tube=None, x0=-8.2, x1=1.2)
    m.neon('BAR PALMA', 1.15, 0, h + 1.65, F, AMBER, glow=.8)
    m.box('plain', (0, h + .8, F - .05), (9.6, .12, .3), CREAM)
    for x in (-4.6, 0, 4.6): m.box('metalwork', (x, h + 1.4, F - .16), (.08, 1.6, .08), INK, skip='-y')
    # A palm in tubes: its trunk leans, its fronds fall to either side.
    bx, by = 5.2, 4.5
    m.tube_([(bx + .5 * sin(t * 1.6), by + 3.2 * t, F + .14) for t in [i / m.n(3, 7, 7) for i in range(m.n(3, 7, 7) + 1)]], AMBER, .07)
    tx, ty = bx + .5 * sin(1.6), by + 3.2
    for a, l in ((-160, 1.7), (-200, 1.9), (160, 1.6), (-20, 1.7), (20, 1.9), (55, 1.7), (115, 1.6)):
        u, v = cos(math.radians(a)), sin(math.radians(a)); k = m.n(2, 5, 5)
        m.tube_([(tx + u * l * t, ty + v * l * t - .9 * t * t * l * .55, F + .14) for t in [i / k for i in range(k + 1)]], GREEN, .05)
    m.wash(bx - 3, bx + 4, by - 1, by + 6, F + .2, GREEN, .6)
    m.pool(-4, F + 2.4, 6, 4.4, AMBER, .9); m.pool(5, F + 2.6, 5, 4.6, GREEN, .7); m.pool(0, F + 8, 8, 7, CORAL, .7)


def hotel(m):
    w, h, wall = 20, 17.4, '#9fdcc8'
    m.shell(w, h, wall, inside='#c98a5a', depth=2.6)
    for x, pw in ((-9.4, 1.2), (9.4, 1.2), (-3.2, .6), (3.2, .6)): m.pier(x, pw, 4.2, CREAM, depth=2.6, foot='#d8567a')
    z = F - 2.6; m.doors(0, .16, 3, 2.9, z, '#d8567a', light=WHITE); m.flood(-8.8, 8.8, .2, 4.2, z + .15, '#ffb060', .85)
    if m.q:
        for s in (-1, 1):
            m.glazing(s * 6 - 2.7, s * 6 + 2.7, .16, 4.2, CREAM, 3); m.box('plain', (s * 6, .5, z + .7), (3.2, .5, .9), '#d8567a', b=.1, skip='-y'); m.box('plain', (s * 6, .95, z + .35), (3.2, .7, .25), '#d8567a', b=.08)
    base(m, w, h, wall, 4, 6, tube=None, x0=-9.2, x1=9.2, share=.7)
    for f in range(4): m.line(-9.4, 9.4, 4.2 + 3.3 * (f + .82) - .1, F + .44, (PINK, CORAL, PINK, CYAN)[f], .035, .9, .5)
    m.canopy(0, 8, 4.2, 2.6, CREAM, PINK); m.bulbs(-3.9, 3.9, 4.2, F + 2.64, .4); m.poly('light', [(-3.8, 4.02, F), (-3.8, 4.02, F + 2.5), (3.8, 4.02, F + 2.5), (3.8, 4.02, F)], mul(AMBER, .9), (0, -1, 0), [(.3, .3), (.3, .7), (.7, .7), (.7, .3)])
    m.box('plain', (0, 10.9, F + .3), (1.7, 13.2, .6), CREAM, b=.08, skip='-z')
    for x in (-.5, 0, .5): m.tube_([(x, 5, F + .66), (x, 17.8 + .6 * (x == 0), F + .66)], (PINK, WHITE, PINK)[round(x * 2) + 1], .05)
    m.wash(-3, 3, 4, 20, F + .7, PINK, .55); m.crest(0, h, [(3.4, .9), (2.2, .9)], wall, CREAM)
    m.neon('HOTEL BAHIA', 1.7, 0, h + 3.8, F - .3, PINK, glow=.85)
    for x in (-6, -2, 2, 6): m.box('metalwork', (x, h + 2.4, F - .5), (.1, 3.6, .1), INK, skip='-y')
    m.box('metalwork', (0, h + 2.8, F - .45), (15, .1, .1), INK)
    m.pool(0, F + 2.4, 6, 4.4, AMBER, .85); m.pool(-7.5, F + 3, 4.5, 5, PINK, .75); m.pool(7.5, F + 3, 4.5, 5, PINK, .75)


def records(m):
    w, h, wall = 16, 8.0, '#7fc4ea'
    m.shell(w, h, wall, depth=3, inside='#4a3a5a')
    for x, pw in ((-7.6, .8), (7.6, .8), (0, 1)): m.pier(x, pw, 4.2, '#f7dc6a', depth=.6)
    for s in (-1, 1): m.box('render-wall', (s * 7.86, 2.1, F - 1.5), (.2, 4.2, 3), wall, skip='-y +y')
    z = F - 3; m.flood(-7, -.5, .2, 4.2, z + .1, AMBER, .85); m.flood(.5, 7, .2, 4.2, z + .1, CYAN, .7)
    if m.q:
        cols = ['#e2483e', '#f2b12c', '#2aa7d8', '#38b070', '#d8489a', '#f4efe2', '#4a5ad0', '#ef7a2e']
        for j in range(3):
            for i in range(6):                         # sleeves on the wall, tapes on the shelves
                c = cols[(i * 3 + j * 5) % 8]; x = -6.4 + i * .98; y = 1.7 + j * .82
                m.poly('plain', [(x - .36, y - .36, z + .06), (x + .36, y - .36, z + .06), (x + .36, y + .36, z + .06), (x - .36, y + .36, z + .06)], c, (0, 0, 1))
                m.box('plain', (1.6 + i * .98, y - .15, z + .12), (.86, .5, .16), cols[(i * 5 + j * 3) % 8], skip='-z')
        for x in (-5, -2.6): m.box('boards', (x, .65, z + 1.7), (1.8, .95, .9), '#a8683a', skip='-y')
        m.glazing(-7.1, -.6, .16, 4.2, CREAM, 3); m.glazing(.6, 7.1, .16, 4.2, CREAM, 3)
    m.canopy(0, w, 4.35, .9, '#f7dc6a', PINK)
    m.neon('RECORDS', .95, -3.9, 5.25, F + .1, PINK, glow=.75, widest=5.4); m.neon('VIDEO', .95, 4.0, 5.25, F + .1, CYAN, glow=.75)
    base(m, w, h, wall, 1, 5, tube=None, g=5.6, x0=-7.4, x1=2.4)
    for r, c in ((1.35, PINK), (1.0, CORAL), (.35, AMBER)): m.tube_([(x, y, F + .14) for x, y in arc(5.2, 7.7, r, 0, 345 if m.q else 324, m.n(9, 23, 23))], c, .05, closed=True)
    m.poly2('plain', [(x, y, F + .06) for x, y in arc(5.2, 7.7, 1.6, 0, 342, 19)], INK, (0, 0, 1)); m.wash(2.4, 8, 4.9, 10.5, F + .2, PINK, .6)
    m.pool(-4, F + 2.4, 5, 4.4, PINK, .8); m.pool(4, F + 2.4, 5, 4.4, CYAN, .8)


def diner(m):
    """A railway-car diner on its own lot: steel ribs, a red band, a long lit window."""
    w, d, y0, h = 19, 6.4, .5, 4.3; zc = 2.6; f = zc + d / 2
    m.box('concrete', (0, .08, 1), (30, .16, 12.6), '#a9a39a', skip='-y'); m.box('brickwork', (0, .3, zc), (w - .3, .5, d - .3), '#a85a44', skip='-y')
    prof = [(0, .55), (.12, .5), (.12, 3.2), (0, 3.45), (-.5, 3.9), (-1.4, 4.2)]                   # out from the wall, height
    n = m.n(4, 7, 9); r = 1.5; ring = []
    for cx, cz, a in ((w / 2 - r, d / 2 - r, 0), (-w / 2 + r, d / 2 - r, 90), (-w / 2 + r, -d / 2 + r, 180), (w / 2 - r, -d / 2 + r, 270)): ring += [(cx, cz, math.radians(a + 90 * i / n)) for i in range(n + 1)]
    def at(k, o, y): cx, cz, a = ring[k % len(ring)]; return (cx + (r + o) * cos(a), y, zc + cz + (r + o) * sin(a))
    def belt(mat, a, b, col, o=(0, 0)):
        for k in range(len(ring)):
            p = [at(k, a[0] + o[0], a[1]), at(k + 1, a[0] + o[0], a[1]), at(k + 1, b[0] + o[1], b[1]), at(k, b[0] + o[1], b[1])]
            A, B = ring[k][2], ring[(k + 1) % len(ring)][2]; t = b[1] - a[1]; s = a[0] - b[0]
            nn = [(cos(v) * t, s, sin(v) * t) for v in (A, B, B, A)]; m.poly(mat, p, col, [kit.norm(v) for v in nn])
    belt('metalwork', (.1, .55), (.1, 1.0), CHROME); belt('plain', (.13, 1.0), (.13, 1.45), '#d23a3e'); belt('metalwork', (.1, 1.45), (.1, 1.7), CHROME)
    belt('plain', (0, 1.7), (0, 2.95), '#3a4650'); belt('metalwork', (.12, 2.95), (.12, 3.35), CHROME); belt('metalwork', (.12, 3.35), (-.5, 3.9), '#aeb7bf'); belt('metalwork', (-.5, 3.9), (-1.4, 4.15), '#99a2aa')
    m.poly2('metalwork', [at(k, -1.4, 4.15) for k in range(len(ring))], '#99a2aa', (0, 1, 0))
    # People at the tables: shades against the lamplight.
    x0, x1 = -w / 2 + 1.6, w / 2 - 1.6
    m.poly('light', [(x0, 1.7, f + .03), (x1, 1.7, f + .03), (x1, 2.95, f + .03), (x0, 2.95, f + .03)], mul('#ffcf8a', 1), (0, 0, 1), [(.4, .4), (.6, .4), (.6, .6), (.4, .6)])
    for i in range(11 if m.q else 0):
        x = x0 + (x1 - x0) * i / 10; m.box('metalwork', (x, 2.32, f + .05), (.09, 1.25, .08), CHROME, skip='-y +y -z')
        if i < 10 and i not in (4, 5):
            c = x + (x1 - x0) / 20; m.poly('plain', [(c - .5, 1.7, f + .04), (c + .5, 1.7, f + .04), (c + .5, 1.95, f + .04), (c - .5, 1.95, f + .04)], '#b8323a', (0, 0, 1))
            if i % 3 != 1: m.poly2('plain', [(px, py, f + .045) for px, py in arc(c - .2, 2.25, .15, 0, 324, 9)], '#4a2c26', (0, 0, 1)); m.poly('plain', [(c - .42, 1.95, f + .045), (c + .02, 1.95, f + .045), (c - .06, 2.14, f + .045), (c - .34, 2.14, f + .045)], '#3a5a7a', (0, 0, 1))
    m.box('plain', (0, 1.6, f + .75), (3, 2.7, 1.6), '#d23a3e', b=.12, skip='-y -z'); m.doors(0, .5, 1.7, 2.2, f + 1.52, CHROME, light=WHITE); m.box('concrete', (0, .25, f + 2), (3, .3, 1.1), '#b9b2a8', skip='-y')
    for y, c in ((3.5, PINK), (1.72, CYAN)):
        for s in (-1, 1): m.line(min(s * 1.6, s * 8), max(s * 1.6, s * 8), y, f + .2, c, .045, .7, .6)
    # Its name on the roof, and a moon.
    m.neon('DINER', 1.7, 1.2, 5.7, f - 1.4, CYAN, '#d23a3e', glow=.85); m.neon('OPEN LATE', .6, 0, 3.95, f + 1.6, AMBER, None, glow=.6)
    for x in (-2.2, .2, 2.4, 4.6): m.box('metalwork', (x, 4.7, f - 1.5), (.08, 1.4, .08), INK, skip='-y')
    A = arc(-4.3, 5.8, 1.05, 60, 300, m.n(5, 12, 12)); B = arc(-3.85, 5.8, .92, 292, 68, m.n(5, 12, 12)); m.tube_([(x, y, f - 1.32) for x, y in A + B], AMBER, .055, closed=True); m.wash(-7.4, -1.4, 3, 8.6, f - 1.25, AMBER, .5)
    m.box('metalwork', (-4.6, 4.6, f - 1.5), (.08, 1, .08), INK, skip='-y')
    # Its sign on a pole by the kerb, for both ways along the road.
    px = 12.6; m.box('metalwork', (px, 3.4, F - .8), (.22, 6.8, .22), CHROME, skip='-y')
    m.blade(px, 4.4, 9.4, 1.7, 'DINER', PINK, '#2a4a8a', z=F - 2.0, back=AMBER)
    m.pool(0, f + 3.2, 8, 4.4, AMBER, .9); m.pool(-7, F + 2, 5.5, 4.5, CYAN, .7); m.pool(9, F + 3, 5.5, 5, PINK, .75); m.pool(0, F + 8, 8, 7, PINK, .7)


def deco(m, tube, tube2, crest):
    """A plain Art Deco front between the others, its walls in the copy's colour, a shop under an awning."""
    w, h = 15, 11.4; wall = '#ffffff'; m.shades.clear()
    m.shell(w, h, wall, inside='#8a6a54', depth=.8, mat='paint-front', roof='#a29c92')
    for x, pw in ((-7, 1), (7, 1), (0, .7)): m.pier(x, pw, 4.2, wall, mat='paint-front', depth=.8)
    z = F - .8                                         # two shop windows, lit from inside at night
    for x0, x1, top, low in ((-6.4, -.4, '#f0b878', '#b8703c'), (.4, 6.4, mix('#e8b088', tube, .45), mix('#a86a4a', tube, .4))):
        m.poly('glow-1.1', [(x0, .3, z + .03), (x1, .3, z + .03), (x1, 3.6, z + .03), (x0, 3.6, z + .03)], [mul(low, .62)] * 2 + [mul(top, .62)] * 2, (0, 0, 1))
    m.glazing(-6.4, -.4, .16, 4.2, CREAM, 3); m.glazing(.4, 6.4, .16, 4.2, CREAM, 3)
    if m.q:
        for i in range(7): m.box('plain', (-5.6 + i * 1.85, .95 + .15 * (i % 3), z + .32), (.9, 1.1 + .3 * (i % 3), .34), ('#d8567a', '#2aa7a0', '#f2b12c', '#e8e2d2', '#4a6ad0', '#ef7a4a', '#7a4a9a')[i], skip='-y -z')
    m.awning(-6.9, 6.9, 4.1, 1.5, '#e0567a' if tube == PINK else '#2a9aa8', CREAM, 12)
    base(m, w, h, wall, 2, 4, tube=tube, x0=-6.6, x1=6.6)
    y = m.crest(0, h, crest, '#fbf4e6', CREAM); m.fins([-1.2, 0, 1.2], 9.9, h + 1.6, CREAM, .2, .25)
    for x in (-.6, .6): m.tube_([(x, 10, F + .16), (x, h + 1.9, F + .16)], tube2, .045)
    m.wash(-3.5, 3.5, 8.6, h + 5, F + .2, tube2, .6); m.up(-7.5, 7.5, 4.3, 10.5, F + .04, tube, .75)
    m.pool(-3.4, F + 2.4, 4.6, 4.2, AMBER, .65); m.pool(2, F + 5.6, 7, 6.6, tube, .65)


def gate(m):
    """The way in to the nightlife: a tube arch over the road between two Deco pylons on the pavements, its name on both faces.
    Its origin is the middle of the road; its posts stand 8.3 m out, and nothing of it hangs lower than 6.4 m."""
    W_, g = 8.3, 6.4
    for s in (-1, 1):
        m.box('concrete', (s * W_, .1, 0), (1.1, .9, 1.1), '#a69e92', skip='-y')
        m.box('render-wall', (s * W_, 3.6, 0), (.62, 7.2, .62), '#f7a8ba' if s < 0 else '#8fd8d2', b=.06, skip='-y')
        for k, (w, h) in enumerate(((.8, .3), (.56, .7), (.34, 1.0))): m.box('plain', (s * W_, 7.35 + (.0, .45, 1.2)[k], 0), (w, h, w), CREAM)
        for z in (-.34, .34):
            for x, c in ((-.18, PINK), (.18, CYAN)): m.tube_([(s * W_ + x, 1.2, z), (s * W_ + x, 7.0, z)], c, .04)
        m.pool(s * W_, .1, 3.2, 3.2, PINK if s < 0 else CYAN, .5, kerb=99)
    n = m.n(6, 16, 16); rise = 1.9
    def bow(y, w=W_ - .1): return [(w * (2 * i / n - 1), y + rise * (1 - (2 * i / n - 1) ** 2), 0) for i in range(n + 1)]
    for a, b in ((bow(6.6), bow(7.5)),):
        for p in (a, b): m.tube('metalwork', p, .09, m.n(3, 6, 6), INK)
        for i in range(0, n + 1): m.box('metalwork', (a[i][0], (a[i][1] + b[i][1]) / 2, 0), (.06, .9, .06), INK, skip='-y +y') if m.q else None
    # The word stands clear in front of the arch and its tubes: solid cream letters on a plain dark board, lit steadily.
    for z in (-.14, .14):
        for y, c in ((6.72, CYAN), (7.05, AMBER), (7.38, PINK)): m.tube_([(x, q, z) for x, q, _ in bow(y)], c, .045)
    m.box('plain', (0, 8.75, 0), (10.4, 2.4, .8), '#1c1038', b=.1)
    s, h, wide = 'LA NOTTE', 1.45, 9.4
    for turn in (0, 180):
        with m.at(yaw=turn):
            m.text('glow-1.8', s, h, h * .19, (0, 8.75), .43, mul('#fff1d8', .8), gap=.5, widest=wide)
            for y in (7.7, 9.8): m.tube_([(-4.95, y, .45), (4.95, y, .45)], CYAN if y > 9 else PINK, .05)

def queue(m):
    """A rope along the wall and a mat at the door, for the club's queue."""
    for i in range(6 if m.q else 0):
        x = i * 1.7
        m.lathe_('metalwork', (x, 0, 0), [(.17, .0), (.17, .03), (.03, .06), (.028, .92), (.05, .95), (.05, 1.0), (0, 1.03)], 8, '#d9b25a')
        if i < 5: m.tube('plain', [(x + 1.7 * k / 6, .88 - .22 * sin(pi * k / 6), 0) for k in range(7)], .022, 4, '#b0283e', caps=False)
    m.poly('plain', [(-3.2, .02, -.9), (-3.2, .02, 1.1), (-.6, .02, 1.1), (-.6, .02, -.9)], '#a8283c', (0, 1, 0))


def lathe_(m, mat, p, prof, n, col):
    with m.at(p): m.lathe(mat, prof, n, col)
Front.lathe_ = lathe_


def mirrorball(m):
    """The roller rink's mirror ball, on its roof."""
    m.tube('metalwork', [(0, -.4, 0), (0, 1.5, 0)], .12, m.n(4, 8, 8), INK); m.lathe('metalwork', [(.5, -.1), (.5, .1), (.12, .3)], m.n(6, 12, 12), CHROME)
    m.part('ball', (0, 3.2, 0)); nu, nv, R = m.n(10, 20, 20), m.n(6, 11, 11), 1.75
    cols = ['#dfe8f0', '#c9d6e2', '#f2c4da', '#bfe8f0', '#e6d8f6', '#aab8c6']
    for j in range(nv):
        a0, a1 = -pi / 2 + pi * j / nv, -pi / 2 + pi * (j + 1) / nv
        for i in range(nu):
            b0, b1 = 2 * pi * i / nu, 2 * pi * (i + 1) / nu; am, bm = (a0 + a1) / 2, (b0 + b1) / 2; c = cols[(i * 7 + j * 5 + i * j) % 6]
            P = [(R * cos(a) * cos(b), R * sin(a), R * cos(a) * sin(b)) for a, b in ((a0, b0), (a1, b0), (a1, b1), (a0, b1))]
            if j == 0: P.pop(0)
            elif j == nv - 1: P.pop(2)
            lit = (i * 5 + j * 3) % 7 < 3
            m.poly('glow-1.1' if lit else 'metalwork', P, mul((PINK, CYAN, WHITE)[(i + j) % 3], .5) if lit else c, (cos(am) * cos(bm), sin(am), cos(am) * sin(bm)))


A_, B_ = [(3.4, .8), (2.2, .8), (1.1, .8)], [(5, .5), (2.6, 1.2)]
MODELS = {'club-marea': club, 'night-cinema': cinema, 'night-arcade': arcade, 'roller-disco': roller, 'bar-palma': bar, 'hotel-bahia': hotel, 'record-shop': records, 'night-diner': diner,
          'deco-front-pink': lambda m: deco(m, PINK, CYAN, A_), 'deco-front-cyan': lambda m: deco(m, CYAN, CORAL, B_), 'club-rope': queue, 'mirror-ball': mirrorball, 'night-gate': gate}
NOTES = {'mirror-ball': 'The roller rink\'s mirror ball', 'club-rope': 'The club\'s rope and mat', 'night-gate': 'The way in to the nightlife, over the road'}


def build():
    real = os.replace; total = {}
    for name, f in MODELS.items():
        for q in (1, 0):
            if name == 'club-rope' and not q: continue
            m = Front(name, q, folder='../../Maps/velora/models', note=NOTES.get(name, 'Porto Velora\'s nightlife: ' + name.replace('-', ' ')))
            if name in ('mirror-ball', 'club-rope', 'night-gate'): f(m)
            else:
                with m.at(yaw=180): f(m)
            total[name, q] = m.write(SCRIPT)
            p = m.path(); s = open(p).read().replace('(base:%s' % name, '(%s' % name, 1); open(p, 'w').write(s)
    for n in MODELS: print('%-18s %6d %6s' % (n, total[n, 1], total.get((n, 0), '')))
    return total


# --- where they stand

def place():
    """Along `harbour` from 2,705 m to 2,985 m, both sides of the road: a level, almost straight stretch that three courses ride."""
    here = json.load(open(os.path.join(ROOT, 'map.json'))); r = next(r for r in here['routes'] if r['id'] == 'harbour'); pts = r['points']; line = []
    for i in range(len(pts)):
        a, b, c, d = pts[i - 1], pts[i], pts[(i + 1) % len(pts)], pts[(i + 2) % len(pts)]
        for q in range(24):
            t = q / 24; line.append(tuple(.5 * (2 * b[j] + (c[j] - a[j]) * t + (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * t * t + (3 * b[j] - a[j] - 3 * c[j] + d[j]) * t ** 3) for j in (0, 1)))
    def at(s, side, out):
        """`out` metres from the road's middle at `s`, and the yaw that faces the road from there."""
        u = 0
        for p, q in zip(line, line[1:]):
            l = math.dist(p, q)
            if u + l >= s:
                t = (s - u) / l; dx, dy = (q[0] - p[0]) / l, (q[1] - p[1]) / l; rx, ry = -dy * side, dx * side
                x, y = p[0] + (q[0] - p[0]) * t + rx * out, p[1] + (q[1] - p[1]) * t + ry * out
                return round(x, 2), round(y, 2), round(math.degrees(math.atan2(-rx, ry)) % 360, 1)
            u += l
    L, R = -1, 1; props, pieces = [], []; O = 9.6 + F
    def piece(model, s, side, out, turn=0, tint=None, scale=None, lift=None):
        x, y, yaw = at(s, side, out); p = {'model': model, 'at': [round(x - MID[0], 2), round(y - MID[1], 2)], 'yaw': round((yaw + turn) % 360, 1)}
        if scale: p['scale'] = scale
        if lift: p['lift'] = lift
        if tint: p['tint'] = tint
        pieces.append(p)
    MID = at(2845, R, 0)[:2]
    left = [('deco-rose', 2713), ('night-arcade', 2731.5), ('deco-lemon', 2749.5), ('club-marea', 2773), ('deco-lilac', 2795.5), ('night-cinema', 2818), ('record-shop', 2840), ('deco-aqua', 2857.5),
            ('night-diner', 2884), ('deco-peach', 2911), ('deco-rose', 2927.5), ('deco-sky', 2944), ('deco-lemon', 2960.5)]
    right = [('deco-aqua', 2713), ('bar-palma', 2731.5), ('deco-lilac', 2749.5), ('hotel-bahia', 2769), ('deco-peach', 2788), ('roller-disco', 2810.5), ('deco-sky', 2833), ('deco-lemon', 2849.5),
             ('deco-rose', 2875), ('deco-aqua', 2891.5), ('deco-lemon', 2917), ('deco-lilac', 2933.5), ('deco-peach', 2950)]
    for side, row in ((L, left), (R, right)):
        for f in row:
            x, y, yaw = at(f[1], side, O); props.append({'scene' if f[0] in WASHES else 'model': f[0], 'at': [x, y], 'yaw': yaw, 'clear': 9.1})
    # Its arch over the road at each end.
    for s, turn in ((2691, 90), (2977, 270)):
        x, y, yaw = at(s, R, 0); props.append({'model': 'night-gate', 'at': [x, y], 'yaw': round((yaw + turn) % 360, 1), 'clear': 9.1})
    # The queue along the club's wall (on the pavement, clear of the road), and people by the picture house and the bar.
    piece('club-rope', 2771.2, L, 8.0, lift=.16)
    cloth = ['#e84a6a', '#2ac0c8', '#f5c23a', '#6a4ac0', '#f4f0e6', '#ef7a3a', '#3a6ad8', '#e06ab8', '#48b878']; legs = ['#3a5a8a', '#2a2c38', '#e8e0d0', '#6a4a7a', '#8fb0d0']
    def person(s, side, out, turn, k): piece('base:spectator', s, side, out, turn, {'clothes': cloth[k % 9], 'clothes-legs': legs[(k * 3) % 5]}, lift=.16)
    for k in range(5): person(2770.4 - k * 1.1, L, 8.75 + .12 * (k % 3 - 1), (270, 262, 85, 275, 288, 265, 100, 272, 280)[k], k)
    for k, (s, side, out, t) in enumerate([(2776.4, L, 8.8, 0), (2812, L, 8.5, 150), (2813, L, 8.9, 230), (2726.8, R, 8.3, 100), (2727.9, R, 8.4, 260), (2736, L, 8.6, 170)]): person(s, side, out, t, k + 4)
    # Tables outside the bar and the diner. (The palms are the coast road's own rows, structures.json; the cars the town's own.)
    for s, c in ((2725.5, '#f4d03a'), (2738.5, '#e05a4a')): piece('base:cafe-table', s, R, 8.5, 0, {'paint': c}, lift=.16)
    props.append({'scene': 'nightlife', 'at': list(MID), 'yaw': 0})
    piece('mirror-ball', 2810.5, R, O - 3, lift=12.4)      # On the rink's roof.
    write(props, pieces)


# The plain fronts' washes, each a scene of its own: its walls and its tubes.
WASHES = {'deco-rose': ('#f7a8ba', 'cyan'), 'deco-lemon': ('#ffdc8a', 'pink'), 'deco-lilac': ('#c6b2ec', 'pink'), 'deco-aqua': ('#8fd8d2', 'pink'), 'deco-peach': ('#ffb992', 'cyan'), 'deco-sky': ('#9ecbf0', 'pink')}


def write(props, pieces):
    p = os.path.join(ROOT, 'props.json'); ours = set(MODELS) | set(WASHES) | {'nightlife'}
    text = open(p).read(); d = json.loads(text)
    keep = [x for x in d['props'] if x.get('model', x.get('scene')) not in ours]
    new = json.dumps({'props': keep + props}, indent=2, ensure_ascii=False)
    open(p, 'w').write(new + ('\n' if text.endswith('\n') else ''))
    with open(os.path.join(ROOT, 'scenes', 'nightlife.json'), 'w') as f:
        f.write('{ "pieces": [\n' + ',\n'.join('  ' + json.dumps(x) for x in pieces) + '\n] }\n')
    for name, (wall, tube) in WASHES.items():
        with open(os.path.join(ROOT, 'scenes', name + '.json'), 'w') as f: f.write('{ "pieces": [' + json.dumps({'model': 'deco-front-' + tube, 'at': [0, 0], 'tint': {'paint-front': wall}}) + '] }\n')
    print(len(props), 'placements,', len(pieces), 'pieces')


if __name__ == '__main__':
    build()
    if '--place' in sys.argv: place()
