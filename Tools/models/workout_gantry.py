#!/usr/bin/env python3
"""The gantry across the road where a workout's next stage begins: `workout-gantry-<kind>.obj` in
Content/Base/models/race, one for each kind of stage the gantry marks (the engine's WorkoutGantryRig shows the one the
ride's next stage calls for, BikarCore's WorkoutGantry says which).

    python3 Tools/models/workout_gantry.py

Plain Python, nothing to install. Each is the whole gantry, in metres, its origin on the road's centre under the beam,
the road (10 m wide) running along z:

  workout-gantry-tough       red: chevrons up on its signs, into a tough stretch
  workout-gantry-easy        amber: level bars, into an easy one
  workout-gantry-cool-down   green: chevrons down, into the cool-down

Two graphite posts just beyond the kerbs, their edges rounded off and a channel of light let into three sides of each,
and a graphite beam over the road (`graphite`), lit in the kind's colour: each face of the beam a row of eight lit panes
behind a graphite bezel, each with a dark sign on it (`glow`, in ink) that says the same as the colour for anyone who
can't tell red from green; a strip under the beam, and a domed lamp on each post's top. Its parts, by name, as the rig draws them:

  beam       the beam's housing
  post       each post (two), its pivot at its foot, so the rig can stretch it down to the ground under it
  lights     what shines in the colour (`glow-1.6` the beam's faces, `glow-2` the strips, `glow-3` the lamps) and the signs
  glow       a soft glow round the beam and a faint veil of light under it fading towards the road (`light`: the rig
             adds it onto what's behind, stronger at night)
  line       a dashed line of light across the road where the stage changes (`glow-1.7`)
  pool       a pool of the colour on the road round the line, seen at night (`light`)

Every face that shines carries its colour in its vertex colours (sRGB) times its material's strength, as the race's
arches do; the posts and the beam are `graphite`, their file's shades only its worn edges and its seams. The mesh kit is
gen/street_race_kit.py. Their materials are in Content/Base/materials.json. There is one level of each (the rig draws no
other); its triangle count, in Content/Base/models/catalog.json, is brought up to date with --catalogue.
"""
import json, math, os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gen'))
import street_race_kit as kit

HERE = os.path.dirname(os.path.abspath(__file__))
RACE = os.path.normpath(os.path.join(HERE, '..', '..', 'Content', 'Base', 'models', 'race'))

# The kinds, their colours and their signs' strokes (about 0.9 m across and 0.4 m high round each sign's middle).
KINDS = {
    'tough': ('Workout gantry, tough', 0xFF2E2E, [((-0.4, -0.18), (0, 0.18)), ((0, 0.18), (0.4, -0.18))]),
    'easy': ('Workout gantry, easy', 0xFFC21A, [((-0.4, 0.1), (0.4, 0.1)), ((-0.4, -0.12), (0.4, -0.12))]),
    'cool-down': ('Workout gantry, cool-down', 0x2EE86A, [((-0.4, 0.18), (0, -0.18)), ((0, -0.18), (0.4, 0.18))]),
}
INK = 0x14161B

# Measures (metres): the road's half width, the posts, the beam.
ROAD = 5.0
POST_X = ROAD + 1.2
POST = 0.42
BEAM_BOTTOM, BEAM_TOP = 4.7, 5.6
BEAM_HALF = POST_X + 0.4
BEAM_DEPTH = 0.44


def lin(hex_):
    """`#rrggbb` as linear RGB."""
    def f(v):
        x = (v & 0xFF) / 255
        return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
    return (f(hex_ >> 16), f(hex_ >> 8), f(hex_))


def srgb(c):
    """Linear RGB as the sRGB a file's vertex colours hold."""
    def f(x):
        x = max(0.0, min(1.0, x))
        return x * 12.92 if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055
    return tuple(f(x) for x in c)


def scale(c, k): return tuple(x * k for x in c)
def mix(a, b, t): return tuple(x + (y - x) * t for x, y in zip(a, b))


def gantry(kind):
    title, hex_, glyph = KINDS[kind]
    c = lin(hex_); C = srgb(c)
    m = kit.Model('workout-gantry-' + kind, 1, 'race', title)
    grey = (.92, .92, .92); worn = (1, 1, 1); seam = (.45, .45, .45)
    bz, ps = BEAM_DEPTH / 2, POST / 2

    # The beam: a housing with its lit faces set back behind a bezel, end caps, cooling fins and lifting eyes on top.
    m.part('beam')
    y0, y1, X = BEAM_BOTTOM, BEAM_TOP, BEAM_HALF
    rim, back = 0.085, 0.03
    m.box('graphite', (0, (y0 + y1) / 2, 0), (2 * X - .02, y1 - y0 - 2 * rim + .01, BEAM_DEPTH - 2 * back - .01), grey, skip='-y +y')
    for y in (y0 + rim / 2, y1 - rim / 2):
        if y > 5: m.box('graphite', (0, y, 0), (2 * X, rim, BEAM_DEPTH), worn, b=.022)
        else:
            for z in (-1, 1): m.box('graphite', (0, y, z * (bz - .065)), (2 * X, rim, .13), worn, b=.022)
            m.box('graphite', (0, y + .02, 0), (2 * X - .1, rim - .04, .2), seam, skip='+y -z +z')
    for s in (-1, 1): m.box('graphite', (s * (X - .05), (y0 + y1) / 2, 0), (.1, y1 - y0 - .01, BEAM_DEPTH + .012), worn, b=.024)
    for i in range(7): m.box('graphite', (-4.5 + i * 1.5, y1 + .012, 0), (.9, .03, .2), grey, b=.008, skip='-y')
    for x in (-3, 3):
        m.tube('graphite', [(x + .05 * math.cos(a), y1 + .05 + .05 * math.sin(a), .16) for a in [math.pi * 2 * i / 10 for i in range(10)]], .011, 6, worn, closed=True)

    # Each post: its shaft's corners rounded, a channel down three sides for the light, a collar at its foot and its head.
    for s in (-1, 1):
        m.part('post', (s * POST_X, 0, 0))
        w, ch, d = POST, .13, .03               # the shaft, half a channel's width, its depth
        out = []                                # the shaft's outline, seen from above, the channels cut in
        for k in range(4):
            a = math.pi / 2 * k; t = lambda x, z: (x * math.cos(a) - z * math.sin(a), x * math.sin(a) + z * math.cos(a))
            lit = not (k == (0 if s > 0 else 2))
            q = [(ps, -ps + .05)] + ([(ps, -ch), (ps - d, -ch), (ps - d, ch), (ps, ch)] if lit else []) + [(ps, ps - .05), (ps - .015, ps - .015), (ps - .05, ps)]
            out += [t(*p) for p in q]
        n = len(out)
        for i in range(n):
            p, q = out[i], out[(i + 1) % n]; l = math.hypot(q[0] - p[0], q[1] - p[1])
            if l < 1e-6: continue
            nn = ((q[1] - p[1]) / l, 0, -(q[0] - p[0]) / l); inn = max(abs(p[0]), abs(p[1]), abs(q[0]), abs(q[1])) < ps - .02
            m.poly('graphite', [(p[0], .22, p[1]), (q[0], .22, q[1]), (q[0], BEAM_BOTTOM, q[1]), (p[0], BEAM_BOTTOM, p[1])], seam if inn else grey, nn)
        m.box('graphite', (0, .11, 0), (POST, .26, POST), worn, b=.03, skip='-y')
        m.lathe('graphite', [(.19, BEAM_TOP - .002), (.19, BEAM_TOP + .035), (.17, BEAM_TOP + .05), (.15, BEAM_TOP + .05)], 16, worn)

    # What shines: a strip in each channel, the beam's panes and their signs, the strip under the beam, the domed lamps.
    m.part('lights')
    ink = '#%06x' % INK; hot = srgb(mix(c, (1, 1, 1), .06)); lamp = srgb(mix(c, (1, 1, 1), 0.35))
    top = BEAM_BOTTOM - 0.05
    def strip(at, n):
        """A strip up a post, brightest down its middle: at(across, up)."""
        for a, b, ca, cb in ((-.1, 0, C, hot), (0, .1, hot, C)):
            m.poly('glow-2', [at(a, .3), at(b, .3), at(b, top), at(a, top)], [ca, cb, cb, ca], n)
    for s in (-1, 1):
        x = s * POST_X; e = ps - .018
        for z in (1, -1): strip(lambda a, y: (x + a, y, z * e), (0, 0, z))
        strip(lambda a, y: (x - s * e, y, a), (-s, 0, 0))
        with m.at((x, BEAM_TOP, 0)):
            m.lathe('glow-3', [(.16, .045), (.168, .1), (.168, .2), (.14, .265), (.08, .295), (0, .3)], 14, [C, lamp, lamp, lamp, hot, hot])
    y0, y1 = BEAM_BOTTOM + rim - .004, BEAM_TOP - rim + .004; X = BEAM_HALF - .09; zf = bz - back; cells = 8; w = 1.5
    for face in (1, -1):
        z = face * zf; edges = [-X] + [-6 + w * i for i in range(cells + 1)] + [X]
        for i in range(len(edges) - 1):
            a, b = edges[i], edges[i + 1]; cx, cy = (a + b) / 2, (y0 + y1) / 2
            o = [(a, y0), (b, y0), (b, y1), (a, y1)]
            if i in (0, len(edges) - 2): m.poly('glow-1.6', [(*p, z) for p in o], C, (0, 0, face)); continue
            # a pane: its light falls off a little towards its edges
            q = [(cx + (p[0] - cx) * .72, cy + (p[1] - cy) * .6) for p in o]; m.poly('glow-1.6', [(*p, z) for p in q], C, (0, 0, face))
            for k in range(4): m.poly('glow-1.6', [(*o[k], z), (*o[(k + 1) % 4], z), (*q[(k + 1) % 4], z), (*q[k], z)], [srgb(scale(c, .66))] * 2 + [C] * 2, (0, 0, face))
        for i in range(cells + 1):          # the seams between panes
            x = -6 + w * i; m.poly('glow', [(x - .014, y0, z + face * .003), (x + .014, y0, z + face * .003), (x + .014, y1, z + face * .003), (x - .014, y1, z + face * .003)], ink, (0, 0, face))
        for i in range(cells):              # the signs, mitred strokes with square ends
            cx, cy, zs = -5.25 + i * w, (BEAM_BOTTOM + BEAM_TOP) / 2, z + face * .005
            lines = [glyph[0]] + [glyph[1]] if kind == 'easy' else [(glyph[0][0], glyph[0][1], glyph[1][1])]
            for l in lines:
                P = [(cx + p[0], cy + p[1]) for p in l]; t = .066
                if len(P) == 2: q = [[(P[0][0], P[0][1] - t), (P[1][0], P[1][1] - t), (P[1][0], P[1][1] + t), (P[0][0], P[0][1] + t)]]
                else:
                    sg = 1 if P[1][1] > P[0][1] else -1; v = .085; q = [[(P[a][0], P[a][1] - v), (P[a + 1][0], P[a + 1][1] - v), (P[a + 1][0], P[a + 1][1] + v), (P[a][0], P[a][1] + v)] for a in (0, 1)]
                for r in q: m.poly('glow', [(*p, zs) for p in r], ink, (0, 0, face))
    y = BEAM_BOTTOM + .012
    for a, b, ca, cb in ((-.085, 0, C, hot), (0, .085, hot, C)):
        m.poly('glow-2', [(-BEAM_HALF + .15, y, a), (BEAM_HALF - .15, y, a), (BEAM_HALF - .15, y, b), (-BEAM_HALF + .15, y, b)], [ca, ca, cb, cb], (0, -1, 0))

    # The soft glow: a frame round each face of the beam, in the colour at the beam's edge and dark 0.9 m out; and the
    # veil from the beam's foot most of the way to the road, between the posts. Every corner at the light's brightest
    # (its vertex colours fade it).
    m.part('glow')
    mid, black = (0.5, 0.5, 0), (0, 0, 0)
    inner, far = srgb(scale(c, 0.32)), 0.9
    x0, y0, y1 = BEAM_HALF, BEAM_BOTTOM, BEAM_TOP
    for z in (BEAM_DEPTH / 2 + 0.08, -(BEAM_DEPTH / 2 + 0.08)):
        ring = [((-x0, y0), (-x0 - far, y0 - far)), ((x0, y0), (x0 + far, y0 - far)), ((x0, y1), (x0 + far, y1 + far)), ((-x0, y1), (-x0 - far, y1 + far))]
        for i in range(4):
            (a, ao), (b, bo) = ring[i], ring[(i + 1) % 4]
            m.poly('light', [(*a, z), (*b, z), (*bo, z), (*ao, z)], [inner, inner, black, black], (0, 0, 1 if z > 0 else -1), [mid] * 4)
    top, bottom, half = BEAM_BOTTOM - 0.02, 2.0, POST_X - 0.3; veil = srgb(scale(c, 0.16))
    m.poly('light', [(-half, bottom, 0), (half, bottom, 0), (half, top, 0), (-half, top, 0)], [black, black, veil, veil], (0, 0, 1), [mid] * 4)

    # The line across the road: dashes of light from kerb to kerb, 5 cm up.
    m.part('line')
    x = -ROAD + 0.35
    while x + 0.55 <= ROAD - 0.3 + 1e-6:
        m.poly('glow-1.7', [(x, .05, -.28), (x, .05, .28), (x + .55, .05, .28), (x + .55, .05, -.28)], C, (0, 1, 0))
        x += 0.85

    # The pool of the gantry's light on the road round the line, 4 cm up, its middle the brightest.
    m.part('pool')
    rx, rz = ROAD + 1.5, 7
    m.poly('light', [(-rx, .04, -rz), (-rx, .04, rz), (rx, .04, rz), (rx, .04, -rz)], srgb(scale(c, 0.9)), (0, 1, 0), [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)])
    return m


def catalogue(counts):
    """Keeps the models' triangle counts in Base/models/catalog.json (Bikar Models' list) in step, line by line."""
    path = os.path.join(RACE, '..', 'catalog.json')
    lines = open(path).read().split('\n')
    for i, line in enumerate(lines):
        body = line.strip().rstrip(',')
        if not body.startswith('{'):
            continue
        entry = json.loads(body)
        if entry.get('id') in counts:
            entry['triangles'] = [counts[entry['id']]]
            lines[i] = line[:len(line) - len(line.lstrip())] + json.dumps(entry, ensure_ascii=False) + (',' if line.rstrip().endswith(',') else '')
    open(path, 'w').write('\n'.join(lines))


def main():
    counts = {}
    for kind in KINDS:
        m = gantry(kind)
        counts[m.name] = m.write('Tools/models/workout_gantry.py')
        print(f'{m.name + ".obj":32s} {counts[m.name]:4d} triangles')
    if '--catalogue' in sys.argv: catalogue(counts)


if __name__ == '__main__':
    main()
