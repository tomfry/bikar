"""The strings of lights over Velora's streets and squares at night, in Content/Base/models/street: plain Python, nothing to install.

    python3 Tools/models/gen/night_lights.py

`festoon-<look>` spans a road (villages.json's `lights`): a pole 6.5 m out either side, a wire that sags between them, a bulb every
0.8 m. `festoon-square-<look>` runs round a square between its four corner lamps (scenes/square-*.json). By day the bulbs are
coloured glass; at night each glows and lays its colour on the road."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from street_race_kit import Model, mul, sin, pi

LOOKS = {     # its bulbs' colours, in turn, and what they lay on the ground
    'mixed': ['#ff4a5c', '#ffc040', '#3fd89a', '#4aa8ff', '#ff6ac0'],
    'warm': ['#ffb450', '#ffcf80', '#ff9a4a'],
    'neon': ['#ff4aa8', '#3fdcf0', '#ffa03c'],
}


def pool(m, x, z, r, col, k, y=.06):
    """Laid on the ground by the ride; one above it (a square's paving) has a fifth corner, which keeps it where it is."""
    if y > .1: m.poly('light', [(x - r, y, z - r), (x - r, y, z + r), (x, y, z + r), (x + r, y, z + r), (x + r, y, z - r)], mul(col, k), (0, 1, 0), [(0, 0), (0, 1), (.5, 1), (1, 1), (1, 0)]); return
    m.poly('light', [(x - r, y, z - r), (x - r, y, z + r), (x + r, y, z + r), (x + r, y, z - r)], mul(col, k), (0, 1, 0), [(0, 0), (0, 1), (1, 1), (1, 0)])


def string(m, a, b, sag, cols, first=0, every=.8):
    """A wire from a to b with a bulb every `every` metres."""
    n = max(2, round(((b[0] - a[0]) ** 2 + (b[2] - a[2]) ** 2) ** .5 / every))
    def at(t): return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t - sag * sin(pi * t), a[2] + (b[2] - a[2]) * t)
    k = m.n(4, 8, 16)
    m.tube('plain', [at(i / k) for i in range(k + 1)], .016, 3, '#24262b', caps=False)
    for i in range(1, n):
        x, y, z = at(i / n); c = cols[(i + first) % len(cols)]
        if m.q: m.lathe_at((x, y, z), c)
        m.poly('halo', [(x, y - .1, z)] * 4, c, (0, 1, 0), [(0, 0, .007), (1, 0, .007), (1, 1, .007), (0, 1, .007)])


class Lights(Model):
    def lathe_at(m, p, c):
        with m.at(p):
            m.tube('plain', [(0, 0, 0), (0, -.05, 0)], .022, 3, '#24262b', caps=False)
            r = .062; pts = [(0, -.05, 0), (r, -.12, 0), (0, -.12, r), (-r, -.12, 0), (0, -.12, -r), (0, -.2, 0)]
            for i in range(4):
                u, v = pts[1 + i], pts[1 + (i + 1) % 4]
                m.poly('glow-1.8', [pts[0], u, v], mul(c, .72)); m.poly('glow-1.8', [pts[5], v, u], mul(c, .72))


def street(m, look):
    cols = LOOKS[look]
    for x in (-6.5, 6.5):
        m.tube('plain', [(x, -.7, 0), (x, 5.75, 0)], .05, m.n(3, 6, 10), '#2c2f36')
        if m.q: m.ball('plain', (x, 5.8, 0), .08, m.n(4, 6, 10), m.n(2, 3, 6), '#c9a14a')
    string(m, (-6.5, 5.65, 0), (6.5, 5.65, 0), .75, cols)
    for i, x in enumerate((-4.2, 0, 4.2)): pool(m, x, 0, 4.6, cols[(i * 2) % len(cols)], .5)


def square(m, look, w, d):
    cols = LOOKS[look]; y = 4.25; c = [(-w, y, -d), (w, y, -d), (w, y, d), (-w, y, d)]
    for i in range(4): string(m, c[i], c[(i + 1) % 4], .8, cols, i)
    for i, (x, z) in enumerate(((-w * .55, -d * .6), (w * .55, -d * .6), (w * .55, d * .6), (-w * .55, d * .6))): pool(m, x, z, 4.6, cols[i % len(cols)], .5, .14)


def main():
    for look in LOOKS:
        for q in (0, 1):
            m = Lights('festoon-' + look, q, note='String of lights, ' + look); street(m, look); print(m.name, q, m.write('Tools/models/gen/night_lights.py'))
    for name, look, w, d in (('festoon-square-mixed', 'mixed', 8.36, 10.08), ('festoon-square-warm', 'warm', 8.36, 10.08), ('festoon-square-market', 'mixed', 10.64, 12.24)):
        for q in (0, 1):
            m = Lights(name, q, note='Strings of lights round a square'); square(m, look, w, d); print(name, q, m.write('Tools/models/gen/night_lights.py'))


if __name__ == '__main__': main()
