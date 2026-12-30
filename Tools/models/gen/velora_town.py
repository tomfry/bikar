"""What stands out from Velora's town over its shops (city-kit.json's `fronts` and its parts `town.*`): writes their OBJs.

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/models/gen/velora_town.py [name...]      (any python3 with numpy)

A front faces north (-z) with the wall at z 0; the town stretches each along x to its block or bay. What goes on a roof stands on
its middle. `paint` is the wall's colour, `accent` its trim's. The names on the roofs are made up.
"""
from london_4_fronts import *
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'Content', 'Maps', 'velora', 'models')
WHITE, IRON, WOOD = rgb(0xEFEAE0), rgb(0x55585E), rgb(0x9A7148)


def cornice(m):
    """A plaster cornice with the parapet over it."""
    run(m, 'accent', [(0, -.55), (.16, -.42), (.16, -.22), (.42, -.04), (.42, .16), (.06, .20)], [.5, .88, .55, 1, 1.04])
    run(m, 'paint', [(.06, .20), (.06, .98), (-.26, .98)], [.96, 1.05])
def course(m): run(m, 'accent', [(0, -.14), (.14, -.06), (.14, .10), (0, .16)], [.5, 1, 1.04])
def balcony(m):
    """A bay's balcony: a rounded slab, its white rail and a solid panel or two of the sea's colour."""
    P = [V(x, 0, z) for x, z in ((-.47, 0), (-.47, -.62), (-.36, -.88), (.36, -.88), (.47, -.62), (.47, 0))]
    for a, b in zip(P, P[1:]):
        n = V(-(b - a)[2], 0, (b - a)[0]); n = n if n @ ((a + b) / 2 + V(0, 0, .4)) > 0 else -n
        m.look('accent', [g(.7)] * 2 + [g(1)] * 2, [a - UP * .16, b - UP * .16, b, a], n)
        for y, h in ((.92, .05),): m.look('plain', WHITE, [a + UP * y, b + UP * y, b + UP * (y + h), a + UP * (y + h)], n)
    m.look('accent', g(1), P, UP); m.look('accent', g(.72), [p - UP * .16 for p in P], -UP)
    for x in np.linspace(-.36, .36, 5): m.look('plain', WHITE, [V(x - .008, 0, -.88), V(x + .008, 0, -.88), V(x + .008, .94, -.88), V(x - .008, .94, -.88)], -Z)
def balcony_far(m):
    for y0, y1, z, k in ((-.16, 0, -.86, 1), (.9, .98, -.86, 1)): m.look('accent', g(k), [V(-.45, y0, z), V(.45, y0, z), V(.45, y1, z), V(-.45, y1, z)], -Z)
    m.look('accent', g(.72), [V(-.45, -.16, 0), V(.45, -.16, 0), V(.45, -.16, -.86), V(-.45, -.16, -.86)], -UP)
def deco(m):
    """A stepped parapet with a fin up its middle, as a picture house has."""
    for x, h, z in ((.5, 1.5, .0), (.30, 2.4, -.06), (.16, 3.2, -.12)): bx(m, 'paint', g(1), -x, x, .1, h, z - .06, .34, foot=.88); bx(m, 'accent', g(1), -x - .01, x + .01, h, h + .16, z - .16, .40, skip='', foot=.7)
    bx(m, 'accent', g(1.02), -.03, .03, .2, 3.9, -.42, .1, foot=.85)
def curved(m): gable(m, [(-.5, 0), (-.5, 1.0), (-.36, 1.1), (-.28, 1.8), (-.14, 2.4), (0, 2.6), (.14, 2.4), (.28, 1.8), (.36, 1.1), (.5, 1.0), (.5, 0)])
def tank(m):
    k, t = shade(IRON, .9), rgb(0xD9CDB4)
    for sx in (1, -1):
        for sz in (1, -1): bx(m, 'plain', k, sx * .9 - .07, sx * .9 + .07, 0, 1.7, sz * .9 - .07, sz * .9 + .07, foot=.7)
    bx(m, 'plain', shade(k, .8), -1.2, 1.2, 1.7, 1.84, -1.2, 1.2, skip='')
    m.lathe('plain', t, V(0, 1.84, 0), [(1.1, 0), (1.1, 1.9), (1.18, 1.94), (1.18, 2.04), (0, 2.6)], 12, smooth=False, cols=[shade(t, x) for x in (.72, 1, 1.05, .9, 1.05)])
def stair(m):
    """The stairs' head onto the roof: its door, a water butt, and the washing out in the sun."""
    bx(m, 'paint', g(.98), -1.5, 1.5, 0, 2.5, -1.2, 1.4, foot=.85); bx(m, 'accent', g(1), -1.65, 1.65, 2.5, 2.68, -1.4, 1.55, skip='', foot=.7)
    m.look('plain', rgb(0x4B8A86), [V(-.45, .05, -1.22), V(.45, .05, -1.22), V(.45, 2.05, -1.22), V(-.45, 2.05, -1.22)], -Z)
    for x in (1.9, 5.6): bx(m, 'plain', WHITE, x - .04, x + .04, 0, 2.1, -.04, .04, skip='yY'); bx(m, 'plain', WHITE, x - .04, x + .04, 2.0, 2.08, -.7, .7, skip='')
    for x, w, h, c in ((2.2, .9, 1.2, 0xFBF7EE), (3.3, .6, .8, 0xE8836A), (4.1, .9, 1.3, 0xF4E6C0), (5.1, .4, .7, 0x7DB7C4)):
        for z in (-.6, .6):
            a = [V(x, 2.04 - h, z), V(x + w, 2.04 - h, z), V(x + w, 2.04, z), V(x, 2.04, z)]
            m.look('plain', rgb(c), a, -Z); m.look('plain', shade(rgb(c), .8), a, Z)
STROKES = {'H': [(0, 0, 0, 6), (4, 0, 4, 6), (0, 3, 4, 3)], 'O': [(0, 0, 0, 6), (4, 0, 4, 6), (0, 0, 4, 0), (0, 6, 4, 6)], 'T': [(2, 0, 2, 6), (0, 6, 4, 6)],
           'E': [(0, 0, 0, 6), (0, 0, 4, 0), (0, 3, 3, 3), (0, 6, 4, 6)], 'L': [(0, 0, 0, 6), (0, 0, 4, 0)], 'I': [(2, 0, 2, 6)],
           'D': [(0, 0, 0, 6), (0, 0, 3, 0), (0, 6, 3, 6), (4, 1, 4, 5)]}
def sign(m, word, colour, s=.36):
    """Letters of light on a frame along the roof's edge, 2.2 m tall."""
    wide = len(word) * 5.6 * s; x0 = wide / 2 - .4 * s; t = .42 * s; y0 = 1.5; k = IRON
    for q in range(len(word) + 1): x = -wide / 2 + wide * q / len(word); bx(m, 'plain', k, x - .05, x + .05, 0, y0 + 6.6 * s, .16, .26, skip='yY'); m.look('plain', shade(k, .8), [V(x - .04, y0 + 3 * s, .26), V(x + .04, y0 + 3 * s, .26), V(x + .04, 0, 1.8), V(x - .04, 0, 1.8)], UP)
    for y in (y0 - .5 * s, y0 + 6.4 * s): bx(m, 'plain', k, -wide / 2, wide / 2, y - .05, y + .05, .10, .20, skip='')
    for n, ch in enumerate(word):                  # (seen from the street, a front's left is +x)
        for a, b, c, d in STROKES[ch]:
            u0, u1 = x0 - (n * 5.6 + min(a, c)) * s, x0 - (n * 5.6 + max(a, c)) * s; v0, v1 = y0 + min(b, d) * s, y0 + max(b, d) * s
            for mat, z0, z1, o in (('plain', -.02, .10, .05), ('glow', -.05, -.02, 0)): bx(m, mat, colour if mat == 'glow' else shade(WHITE, .9), u1 - t - o, u0 + t + o, v0 - t - o, v1 + t + o, z0, z1, skip='yYZxX' if mat == 'glow' else 'Z')
def hotel(m): sign(m, 'HOTEL', rgb(0xFF6A78))
def tank_far(m):
    t = rgb(0xD9CDB4); bx(m, 'plain', shade(IRON, .8), -.8, .8, 0, 1.84, -.8, .8, skip='yY'); bx(m, 'plain', t, -.95, .95, 1.84, 4.1, -.95, .95, foot=.75)
def far_sign(m, wide, tall, colour): m.look('glow', shade(colour, .55), [V(-wide / 2, 1.5, 0), V(wide / 2, 1.5, 0), V(wide / 2, 1.5 + tall, 0), V(-wide / 2, 1.5 + tall, 0)], -Z)
def hotel_far(m): far_sign(m, 9.6, 2.2, rgb(0xFF6A78))
def lido_far(m): far_sign(m, 8.9, 2.5, rgb(0x5FE0E6))
def lido(m): sign(m, 'LIDO', rgb(0x5FE0E6), .42)


PARTS = {'town-course': course, 'town-cornice': cornice, 'town-balcony': balcony, 'town-deco': deco, 'town-gable': curved, 'town-tank': tank, 'town-stair': stair, 'town-hotel': hotel, 'town-lido': lido, 'town-balcony.far': balcony_far, 'town-tank.far': tank_far, 'town-hotel.far': hotel_far, 'town-lido.far': lido_far}

if __name__ == '__main__':
    for n in sys.argv[1:] or PARTS:
        m = Mesh(); PARTS[n](m); t = m.write(os.path.join(OUT, n + '.obj'), [n + ' (Velora).', 'Made by Tools/models/gen/velora_town.py: change it there.'], ndp=4); print('%-18s %4d' % (n, t))
