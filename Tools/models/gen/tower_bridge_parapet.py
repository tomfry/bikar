#!/usr/bin/env python3
"""Tower Bridge's parapets: the bake leaves them plain blue walls beside the riders. Draws cast-iron tracery (quatrefoils in
rings, each touching the next, white on the bridge's blue) and puts the walls' faces in a material of their own:

    python3 Tools/models/gen/tower_bridge_parapet.py

writes Content/Maps/london/textures/parapet.png and names the walls' faces of tower-bridge-deck.obj `parapet` (materials.json lays
the picture on them by projection, the only way a landmark takes one). It repeats every way, so the approaches' slope cuts it
anywhere without a seam. No corner moves and no face is added. Run it after london_3_tower.py; a second run finds nothing left to
do. Plain Python."""
import math, os, struct, zlib

LONDON = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'Content', 'Maps', 'london')
SIZE = 512
BLUE, WHITE = (.447, .718, .914), (.93, .945, .955)


def smooth(a, b, x):
    t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t)


def quatrefoil(x, y, r=.135, o=.125):
    """How far outside four circles set in a cross (metres of a panel one across)."""
    return min(math.hypot(x - a, y - b) - r for a, b in ((o, 0), (-o, 0), (0, o), (0, -o)))


def raised(x, y):
    """The casting's height at a point (-.5 to .5), 0 its field, and how white it's painted."""
    c = math.hypot(x, y); corner = math.hypot(.5 - abs(x), .5 - abs(y))
    ring = 1 - smooth(.020, .032, abs(quatrefoil(x, y) - .012)); hoop = 1 - smooth(.028, .042, abs(c - .46))
    boss = 1 - smooth(.045, .065, c); stud = 1 - smooth(.06, .08, corner)
    white = max(ring, hoop, boss, stud)
    return white, white


def picture(path):
    n = SIZE; H = [[raised((i + .5) / n - .5, .5 - (j + .5) / n) for i in range(n)] for j in range(n)]; rows = []
    for j in range(n):
        row = bytearray([0])
        for i in range(n):
            h, w = H[j][i]
            up, down, left, right = H[(j - 2) % n][i][0], H[(j + 2) % n][i][0], H[j][(i - 2) % n][0], H[j][(i + 2) % n][0]
            light = 1 + .30 * (down - up) * -1 + .10 * (right - left)               # lit from above: a moulding's top edge light, its foot dark
            shade = 1 - .16 * max(0, H[(j - 9) % n][i][0] - h) - .10 * max(0, H[(j - 18) % n][i][0] - h)
            k = light * shade * (.86 + .14 * h)
            row += bytes(max(0, min(255, round(255 * k * (b + (v - b) * w)))) for b, v in zip(BLUE, WHITE))
        rows.append(bytes(row))
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    with open(path, 'wb') as f: f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', n, n, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(b''.join(rows), 9)) + chunk(b'IEND', b''))


def wall(P):
    """Whether a face is a parapet's: an upright quad about 1.05 m high at both its ends."""
    if len(P) != 4: return False
    a = max(range(4), key=lambda i: max(math.hypot(P[i][0] - q[0], P[i][2] - q[2]) for q in P)); far = max(P, key=lambda q: math.hypot(q[0] - P[a][0], q[2] - P[a][2]))
    dx, dz = far[0] - P[a][0], far[2] - P[a][2]; L = math.hypot(dx, dz)
    if L < .5: return False
    s = [((p[0] - P[a][0]) * dx + (p[2] - P[a][2]) * dz) / L for p in P]; off = [abs((p[0] - P[a][0]) * dz - (p[2] - P[a][2]) * dx) / L for p in P]
    ends = [[i for i in range(4) if abs(s[i] - e) < .1] for e in (0, L)]
    if max(off) > .05 or any(len(e) != 2 or not .95 < abs(P[e[0]][1] - P[e[1]][1]) < 1.15 for e in ends): return False
    return True


def lay(path):
    L = open(path).read().rstrip('\n').split('\n'); V = [tuple(map(float, l.split()[1:4])) for l in L if l.startswith('v ')]
    if 'usemtl parapet' in L: print('the parapets have their tracery already'); return
    keep, faces, m = [], [], ''
    for l in L:
        if l.startswith('usemtl '): m = l[7:]
        if l.startswith('f ') and m == 'painted-iron-a' and wall([V[int(x.split('/')[0]) - 1] for x in l.split()[1:]]): faces.append(l); continue
        keep.append(l)
    if any(l.startswith('o ') for l in keep): raise SystemExit('it has parts: put the walls in theirs')
    open(path, 'w').write('\n'.join(keep + ['usemtl parapet'] + faces) + '\n'); print(len(faces), 'faces of parapet')


if __name__ == '__main__':
    picture(os.path.join(LONDON, 'textures', 'parapet.png')); lay(os.path.join(LONDON, 'models', 'tower-bridge-deck.obj'))
