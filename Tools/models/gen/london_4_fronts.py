"""What stands out from London's long fronts (city-kit.json's `fronts` and its parts `front.*`): writes their OBJs.

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/models/gen/london_4_fronts.py [name...]      (any python3 with numpy)

A front faces north (-z) with the wall at z 0. The city stretches each part along x to its front, bay or window, so all but the
water tank are a metre wide; a `pier` is a metre high too, and a bay window's `foot` and `cap` a metre deep. `paint` is the wall's
colour, `accent` its dressings', `paint-top` the slates'. They're placed by the thousand: a dozen or two triangles each.
"""
from london_3_kit import *
HEAD = "Made by Tools/models/gen/london_4_fronts.py: change it there."


def run(m, mat, prof, tones, ends=True):
    """A moulding a metre long: its profile [(out, up)...] from the wall at its foot to the wall at its top."""
    for (o0, y0), (o1, y1), k in zip(prof, prof[1:], tones):
        m.look(mat, g(k), [V(-.5, y0, -o0), V(.5, y0, -o0), V(.5, y1, -o1), V(-.5, y1, -o1)], V(0, o0 - o1, 0) - Z * (y1 - y0) + V(0, 1e-4, 0))
    if ends:
        for s in (1, -1): m.look(mat, g(.8), [V(s * .5, y, -o) for o, y in prof], X * s)


def course(m): run(m, 'accent', [(0, -.16), (.10, -.10), (.10, .02), (.20, .08), (.20, .16), (0, .20)], [.5, .92, .6, 1, 1.04])
def cornice(m): run(m, 'accent', [(0, -.62), (.12, -.55), (.12, -.30), (.46, -.12), (.46, .10), (0, .16)], [.5, .86, .5, 1, 1.05]); run(m, 'paint', [(.06, .1), (.06, .62), (-.24, .62), (-.24, 0)], [.94, 1.05, .8])
def pier(m): bx(m, 'paint', g(1.03), -.25, .25, 0, 1, -.10, .02, skip='yYZ', foot=.94)
def sill(m): bx(m, 'accent', g(1), -.5, .5, -.10, 0, -.17, 0, skip='Z', foot=.62)
def hood(m):
    run(m, 'accent', [(0, .10), (.20, .17), (.20, .25), (0, .28)], [.5, 1, 1.05])
    m.look('accent', g(.98), [V(-.5, .25, -.14), V(.5, .25, -.14), V(0, .56, -.14)], -Z)
    for s in (1, -1): m.look('accent', g(1.04), [V(s * .5, .25, -.14), V(0, .56, -.14), V(0, .56, 0), V(s * .5, .25, 0)], UP + X * s)


def balcony(m):
    """A bay of an iron balcony on its stone slab."""
    bx(m, 'accent', g(1), -.5, .5, -.16, .02, -.78, 0, skip='Z', foot=.55); k = rgb(0x26282C); z = -.72
    # One bracket a bay, between the windows: a wedge from the wall out under the slab.
    a, b, y0, y1, z1 = -.46, -.36, -.62, -.16, -.6
    for x, n in ((a, -X), (b, X)): m.look('accent', [g(.6), g(.78), g(.7)], [V(x, y0, 0), V(x, y1, 0), V(x, y1, z1)], n)
    m.look('accent', [g(.66), g(.66), g(.82), g(.82)], [V(a, y0, 0), V(b, y0, 0), V(b, y1, z1), V(a, y1, z1)], -Z - UP)
    for y in (.14, .98): bx(m, 'plain', k, -.5, .5, y, y + .05, z - .02, z + .02, skip='Xx', foot=1)
    for i in range(9): x = -.5 + (i + .5) / 9; m.look('plain', k, [V(x - .008, .16, z), V(x + .008, .16, z), V(x + .008, .99, z), V(x - .008, .99, z)], -Z)


CANT = .27          # city-kit.json's front.oriel.cant
def plan(k=0., y=0.): return [V(-.5 - k, y, 0), V(-.5 + CANT - k * .6, y, -1 - k * 1.4), V(.5 - CANT + k * .6, y, -1 - k * 1.4), V(.5 + k, y, 0)]
def bay(m, rows, mats, cols):
    """A bay window's plan drawn up through [(out, height)...]."""
    for (k0, y0), (k1, y1), mat, c in zip(rows, rows[1:], mats, cols):
        A, B = plan(k0, y0), plan(k1, y1)
        for i in range(3): m.look(mat, g(c), [A[i], A[i + 1], B[i + 1], B[i]], np.cross(UP, A[i + 1] - A[i]) * (y1 - y0) + UP * (k0 - k1) * .8)
def foot(m):
    A = plan(.04, .12)
    for i in range(3): m.look('accent', g(.62), [A[i], A[i + 1], V(0, -.75, 0)], np.cross(UP, A[i + 1] - A[i]) - UP * .5)
    bay(m, [(.04, .0), (.04, .16), (0, .18)], ['accent'] * 2, [.95, 1.04])
def cap(m):
    bay(m, [(0, -.12), (.07, -.04), (.07, .12)], ['accent'] * 2, [.6, 1]); A = plan(.07, .12)
    for i in range(3): m.look('paint-top', g(1), [A[i], A[i + 1], V(0, .62, 0)], np.cross(UP, A[i + 1] - A[i]) + UP)


def parapet(m):
    bx(m, 'paint', g(.98), -.5, .5, 0, 1.15, -.02, .28, foot=.9); bx(m, 'accent', g(1), -.5, .5, 1.15, 1.30, -.10, .36, skip='', foot=.7)
def gable(m, prof, coping=.14):
    """A gable wall a metre wide: its outline [(x, y)...] from its left foot to its right."""
    P = [V(x, y, -.03) for x, y in prof]; m.look('paint', g(1), P, -Z); m.look('paint', g(.7), [p + Z * .33 for p in P], Z)
    for a, b in zip(P, P[1:]):
        n = V(-(b - a)[1], (b - a)[0], 0); n = n if n[1] > 0 or n[0] * (a + b)[0] > 0 else -n; u = unit(n) * V(.02, coping, 0)
        a0, b0, a1, b1 = a - Z * .08, b - Z * .08, a + Z * .4, b + Z * .4
        m.look('accent', g(1.04), [a0 + u, b0 + u, b1 + u, a1 + u], n); m.look('accent', g(.94), [a0, b0, b0 + u, a0 + u], -Z)
def dutch(m): gable(m, [(-.5, 0), (-.5, .85), (-.38, 1.0), (-.32, 1.8), (-.21, 2.0), (0, 3.0), (.21, 2.0), (.32, 1.8), (.38, 1.0), (.5, .85), (.5, 0)])
def mansard(m):
    """A slate attic storey with party walls at its ends, 5 m deep."""
    m.look('paint-top', [g(.86)] * 2 + [g(1.06)] * 2, [V(-.5, .2, .15), V(.5, .2, .15), V(.5, 2.9, 1.0), V(-.5, 2.9, 1.0)], -Z + UP * .3)
    m.look('paint-top', g(.8), [V(-.5, 2.9, 1.0), V(.5, 2.9, 1.0), V(.5, 3.0, 5), V(-.5, 3.0, 5)], UP); m.look('paint', g(.8), [V(-.5, 0, 5), V(.5, 0, 5), V(.5, 3.0, 5), V(-.5, 3.0, 5)], Z)
    m.look('accent', g(1), [V(-.5, .2, -.05), V(.5, .2, -.05), V(.5, .2, .2), V(-.5, .2, .2)], UP); m.look('accent', g(.95), [V(-.5, 0, -.05), V(.5, 0, -.05), V(.5, .2, -.05), V(-.5, .2, -.05)], -Z)
    for s in (1, -1): m.look('paint', g(.92), [V(s * .5, 0, 0), V(s * .5, 0, 5), V(s * .5, 3.2, 5), V(s * .5, 3.2, .9), V(s * .5, .4, 0)], X * s)
def tank(m):
    """A water tank on its iron legs."""
    k, t = rgb(0x4A4E54), rgb(0x9A8E78)
    for sx in (1, -1):
        for sz in (1, -1): bx(m, 'plain', k, sx * .9 - .06, sx * .9 + .06, 0, 1.5, sz * .9 - .06, sz * .9 + .06, skip='yY', foot=.7)
    bx(m, 'plain', shade(k, .8), -1.15, 1.15, 1.5, 1.62, -1.15, 1.15, skip='')
    m.lathe('plain', t, V(0, 1.62, 0), [(1.1, 0), (1.1, 1.75), (1.16, 1.78), (1.16, 1.88), (0, 2.5)], 12, smooth=False, cols=[shade(t, x) for x in (.7, 1, 1.05, .9, 1.05)])


PARTS = {'front-course': course, 'front-cornice': cornice, 'front-pier': pier, 'front-sill': sill, 'front-hood': hood, 'front-balcony': balcony, 'front-bay-foot': foot, 'front-bay-cap': cap,
         'front-parapet': parapet, 'front-gable': dutch, 'front-mansard': mansard, 'front-tank': tank}

if __name__ == '__main__':
    for n in sys.argv[1:] or PARTS:
        m = Mesh(); PARTS[n](m); t = m.write(os.path.join(MODELS, n + '.obj'), [n + ' (London).', HEAD], ndp=4); print('%-18s %4d' % (n, t))
