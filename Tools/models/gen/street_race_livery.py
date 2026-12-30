"""The race's own livery, one family along every course (Content/Base/models/race, furniture.json's `livery`): five sun-faded
stripes, a cut-off sun and squared numerals on indigo. The pylon at each kilometre or mile, the chevrons round a sharp bend,
the banners on a city's lamp posts, and the paint on the road. Written by street_race.py.

What's painted on the road is drawn as a plan: x across it (the road's right is -x, as a model facing the riders has it) and
z the way they ride, flat at y 0; the ride bends it along the road (RouteDressing.roadPaint). The figures stand 1 m high in
the xy plane, read from -z: the ride puts them on the pylon, or lays them on the road drawn out to be read from a saddle."""
from street_race_kit import *
from street_race_kit import GLYPHS
from street_race_course import feet, STEEL

# As they'd be after a summer outdoors. INDIGO is the ground they're on.
ROSE, CORAL, AMBER, CREAM, TEAL, INDIGO = '#c4366f', '#e0694c', '#eaa93f', '#f3e9d2', '#2f939c', '#231a4f'
CHALK = '#fffaf0'                                                        # a figure's paint: it must read on a road the sun has bleached
FIVE = (ROSE, CORAL, AMBER, CREAM, TEAL)
LIT = ('#ff5a9c', '#ff8a5c', '#ffc25a', '#fff0cf', '#4fc3c8')            # the same as tubes: a bend's boards
GLYPHS.update({
    '2': (.95, [[(0, .8), (.28, 1), (.72, 1), (1, .8), (1, .6), (0, 0), (1, 0)]]),
    '3': (.95, [[(0, .84), (.28, 1), (.72, 1), (1, .84), (1, .68), (.72, .52), (1, .34), (1, .18), (.72, 0), (.28, 0), (0, .16)]]),
    '4': (1, [[(.72, 0), (.72, 1), (0, .3), (1, .3)]]),
    '5': (.95, [[(1, 1), (.06, 1), (0, .56), (.72, .6), (1, .44), (1, .18), (.72, 0), (.28, 0), (0, .14)]]),
    '6': (.95, [[(.9, .92), (.72, 1), (.28, 1), (0, .8), (0, .2), (.28, 0), (.72, 0), (1, .18), (1, .38), (.72, .56), (0, .5)]]),
    '7': (.95, [[(0, 1), (1, 1), (.36, 0)]]),
    '8': (.95, [[(.28, .52), (0, .68), (0, .84), (.28, 1), (.72, 1), (1, .84), (1, .68), (.72, .52), (.28, .52)],
                [(.28, .52), (0, .34), (0, .18), (.28, 0), (.72, 0), (1, .18), (1, .34), (.72, .52)]]),
    '9': (.95, [[(.1, .08), (.28, 0), (.72, 0), (1, .2), (1, .8), (.72, 1), (.28, 1), (0, .82), (0, .62), (.28, .44), (1, .5)]]),
    '%': (1.35, [[(.14, 0), (.86, 1)], [(0, .68), (0, 1), (.3, 1), (.3, .68), (0, .68)], [(.7, 0), (.7, .32), (1, .32), (1, 0), (.7, 0)]]),
})


# ---------------------------------------------------------------- figures

def _round(line, r=.16, n=3):
    """A squared figure's stroke with its corners turned on an arc (`r` of the figure's width), not cut across."""
    shut = line[0] == line[-1] and len(line) > 2
    pts, out = line[:-1] if shut else line, []
    for i, p in enumerate(pts):
        if not shut and i in (0, len(pts) - 1): out.append(p); continue
        a, b = pts[i - 1], pts[(i + 1) % len(pts)]
        def way(q): d = (q[0] - p[0], (q[1] - p[1]) * TALL); l = math.hypot(*d); return (d[0] / l, d[1] / l), l
        (u, lu), (v, lv) = way(a), way(b); k = min(r, lu / 2, lv / 2)
        e, f = (p[0] + u[0] * k, p[1] + u[1] * k / TALL), (p[0] + v[0] * k, p[1] + v[1] * k / TALL)
        for t in range(n + 1): t /= n; out.append(tuple((1 - t) ** 2 * e[c] + 2 * t * (1 - t) * p[c] + t * t * f[c] for c in (0, 1)))
    return out + [out[0]] if shut else out


# The race's own numerals, as a road's stencils are: straight, square strokes with their corners just turned, every one as wide
# as the next; the 4 open at the top, or drawn out along a road it reads as an arrow. Each its width (of 1) and its strokes, in a box 1 by 1.
TALL = 1.45                                       # a figure's height against its width
_O = [(0, .5), (0, 0), (1, 0), (1, 1), (0, 1), (0, .5)]
FIGURES = {
    '0': (1, [_round(_O)]),
    '1': (.36, [[(0, .84), (1, 1), (1, 0)]]),
    '2': (1, [_round([(0, 1), (1, 1), (1, .5), (0, .5), (0, 0), (1, 0)])]),
    '3': (1, [_round([(0, 1), (1, 1), (1, 0), (0, 0)]), [(.2, .5), (1, .5)]]),
    '4': (1, [[(0, 1), (0, .42), (1, .42)], [(.72, .8), (.72, 0)]]),
    '5': (1, [_round([(1, 1), (0, 1), (0, .54), (1, .54), (1, 0), (0, 0)])]),
    '6': (1, [_round([(1, 1), (0, 1), (0, .27)]), _round([(0, .27), (0, 0), (1, 0), (1, .54), (0, .54), (0, .27)])]),
    '7': (1, [[(0, 1), (1, 1), (.45, 0)]]),
    '8': (1, [_round(_O), [(0, .5), (1, .5)]]),
    '9': (1, [_round([(0, 0), (1, 0), (1, .73)]), _round([(1, .73), (1, 1), (0, 1), (0, .46), (1, .46), (1, .73)])]),
    'K': (1, [[(0, 0), (0, 1)], [(1, 1), (0, .45)], [(.22, .57), (1, 0)]]),
    'M': (1.25, [[(0, 0), (0, 1)], [(0, 1), (.5, .35), (1, 1)], [(1, 1), (1, 0)]]),
    'I': (.02, [[(.5, 0), (.5, 1)]]),
    '%': (1.5, [[(.16, 0), (.84, 1)], _round([(0, .82), (0, .62), (.34, .62), (.34, 1), (0, 1), (0, .82)]), _round([(.66, .2), (.66, 0), (1, 0), (1, .38), (.66, .38), (.66, .2)])]),
}


def figure(text):
    """1 m high, its foot at 0. Each stroke is two halves meeting down its middle, its uv's y 1 along its edges and 0 down its
    middle, so the road's shader can scuff the paint from its edges in (`WorldShaders.paint`)."""
    def build(m):
        stroke, gap = (.13 if text == '%' else .17), .13
        high, wide = 1 - stroke, .5
        x = 0
        for ch in text:
            w, lines = FIGURES[ch][0] * wide, FIGURES[ch][1]
            for line in lines:
                shut = line[0] == line[-1] and len(line) > 2
                pts = [(x + p[0] * w, stroke / 2 + p[1] * high) for p in line]
                pts = [p for i, p in enumerate(pts) if i == 0 or math.dist(p, pts[i - 1]) > 1e-4]
                if shut: pts = pts[:-1]
                n = len(pts)
                def way(a, b): l = math.dist(a, b) or 1; return ((b[0] - a[0]) / l, (b[1] - a[1]) / l)
                rows = []
                for i, p in enumerate(pts):
                    a, b = (pts[i - 1] if shut or i else None), (pts[(i + 1) % n] if shut or i + 1 < n else None)
                    e, f = way(a, p) if a else way(p, b), way(p, b) if b else way(a, p)
                    mx, my = -e[1] - f[1], e[0] + f[0]; t = min(stroke / (mx * mx + my * my or 1), stroke * .9)
                    # (An end that's cut off level runs past the figure's edge first.)
                    past = 0 if a and b else stroke * (.5 if min(abs(e[0]), abs(e[1])) < .05 else .9) * (1 if a else -1)
                    q = (p[0] + e[0] * past, p[1] + e[1] * past)
                    rows.append(((q[0] + mx * t, q[1] + my * t), q, (q[0] - mx * t, q[1] - my * t)))
                lim = (x - stroke / 2, x + w + stroke / 2, 0, 1)
                for i in range(n if shut else n - 1):
                    r, s = rows[i], rows[(i + 1) % n]; d = way(r[1], s[1])
                    for c, o in ((r[0], s[0]), (r[2], s[2])):
                        P = clip([r[1], s[1], o, c], lim)
                        for k in range(8):               # cut across every eighth, so it lies along a road that rises or bends
                            q = clip(P, (-9, 9, k / 8, (k + 1) / 8)) if len(P) > 2 else []
                            if len(q) < 3: continue
                            out = [min(1, abs((v[0] - r[1][0]) * d[1] - (v[1] - r[1][1]) * d[0]) / (stroke / 2)) for v in q]
                            m.poly('mark', [(-v[0], v[1], 0) for v in q], CHALK, (0, 0, -1), [(0, u) for u in out])
            x += w + stroke + gap
        half = (x - gap - stroke) / 2                    # its middle at x 0
        for name, _, faces in m.parts:
            for f in faces: f[1][:] = [(p[0] + half, p[1], p[2]) for p in f[1]]
    return build


# ---------------------------------------------------------------- on the road

def path(z, z0, z1, a, b):
    """Across the road at z: a before z0, b past z1, straight between: a hard turn each way, as a stripe down a car's side has."""
    return a + (b - a) * max(0, min(1, (z - z0) / (z1 - z0)))


# The same five in road paint, duller than a sign's enamel.
PAINT = ('#94445e', '#b0644a', '#bd9552', '#d3c8b0', '#487b80')


def road_stripes(m):
    """Five stripes up the left of the road that cut across to the right past the number and run out one by one: 19 m."""
    w, gap = .30, .09
    for i, c in enumerate(PAINT):
        a, b = 4.1 - w / 2 - i * (w + gap), -1.75 - i * (w + gap)          # model x: + is the riders' left
        start, end = .7 * i, 19 - i
        k0, k1 = 11 + i * .2, 16 + i * .2
        k1 = min(k1, end - .6)
        zs = sorted({start, k0, k1, end} | {z for z in range(0, 20, 2) if start < z < end})
        for z, y in zip(zs, zs[1:]):
            # (Its ends cut on the slant.)
            s0, s1 = (.6 if z == start else 0), (.6 if y == end else 0)
            p, q = path(z, k0, k1, a, b), path(y, k0, k1, a, b)
            m.poly('mark', [(p - w / 2, 0, z + s0), (p + w / 2, 0, z), (q + w / 2, 0, y - 0), (q - w / 2, 0, y + s1)], c, (0, 1, 0))


def road_flash(m):
    """The five in a short flash beside a kilometre's number, stepped and cut on the slant: 5 m."""
    w, gap = .13, .05
    for i, c in enumerate(PAINT):
        x, z0, z1 = -.62 - i * (w + gap), 2 + .5 * i, 5 + .5 * i
        m.poly('mark', [(x - w / 2, 0, z0 + .3), (x + w / 2, 0, z0), (x + w / 2, 0, z1), (x - w / 2, 0, z1 + .3)], c, (0, 1, 0))


# ---------------------------------------------------------------- boards

def bend_board(way):
    """A chevron board on two posts, 1.7 m by 1.25: four chevrons one after another from rose to cream, the way the road turns
    (way 1: the riders' right, -x)."""
    def build(m):
        W, H, y, d = 1.7, 1.25, 1.55, .05
        m.shade(foot(.5, .7, -.1))
        o = rounded(W, H, .09, m.n(0, 3, 6))
        with m.at((0, y, 0)):
            if m.q: m.plate('case', o, -d, 0, '#b9bdc2', b=.008)
            else: m.poly('case', [(x, yy, 0) for x, yy in o], '#8d9197', (0, 0, 1))
            f = -d - m.n(.012, .001, .001)
            ins = rounded(W - .05, H - .05, .07, m.n(0, 3, 6))
            m.poly2('face', [(x, yy, f) for x, yy in ins[::-1]], INDIGO, (0, 0, -1))
            # A lit edge and lit chevrons: they read in a wood's shade at noon as they do after dark.
            for x0, y0, x1, y1 in ((-.79, .555, .79, .58), (-.79, -.58, .79, -.555), (-.81, -.555, -.785, .555), (.785, -.555, .81, .555)):
                m.poly('glow-0.8', [(x, yy, f - .002) for x, yy in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))], LIT[4], (0, 0, -1))
            w, step, h, tip = .22, .315, H / 2 - .12, .34
            for i, c in enumerate(LIT[:4]):
                x = -.76 + i * step                                          # its inner corner, in the way it points
                for s in (1, -1):
                    q = [(x, s * h), (x + w, s * h), (x + w + tip, 0), (x + tip, 0)]
                    q = [(-way * u, v, f - m.n(.012, .002, .002)) for u, v in q]; m.poly('glow-0.8', q, c, (0, 0, -1))
        for s in (-1, 1):
            x = s * .56
            if m.q == 0: m.box('steel', (x, .85, .045), (.07, 2.5, .05), STEEL, skip='-y +y -z'); continue
            m.tube('steel', [(x, -.5, .04), (x, y + H / 2 - .06, .04)], .034, 8, STEEL); feet(m, x, .04, .2)
            for yy in (y - .36, y + .36): m.box('steel', (x, yy, .022), (.12, .05, .06), mul(STEEL, .85))
    return build


def pylon(m):
    """The pylon at each kilometre: 3.7 m tall on a concrete foot, its top cut on the slant, the stripes up its left side turning
    out across its head. The number goes in the middle of its face and the unit under it."""
    W, D, Y0, H0, H1 = 1.45, .3, .16, 3.35, 3.85
    m.shade(foot(.7, .72, 0))
    m.box('concrete', (0, -.2, 0), (W + .34, .76, D + .34), '#a8a297', b=.03, skip='-y')
    top = lambda x: H0 + (H1 - H0) * (x + W / 2) / W
    body = [(-W / 2, Y0), (W / 2, Y0), (W / 2, top(W / 2)), (-W / 2, top(-W / 2))]
    m.plate('case', body, -D / 2, D / 2, INDIGO, b=.012, side='#d9d6cf')
    w, g = .085, .035
    for face in (-1, 1):                          # the front (-z), and the back seen from the other way
        z = face * (D / 2 + m.n(.012, .004, .004))
        for i, c in enumerate(FIVE):
            x = W / 2 - .09 - i * (w + g); k = 2.72 - i * (w + g) * 1.0          # up to the turn, then away to the right edge on the slant
            lim = (-W / 2 + .012, W / 2 - .012, Y0, 9)
            run = [[(x - w, Y0 + .02), (x, Y0 + .02), (x, k + w * .4), (x - w, k + w * .4 - w * .45)]]
            hyp = [(x, k + w * .4), (x - w, k + w * .4 - w * .45), (-W / 2, k + (W / 2 + x - w) * .45 + w * .4 - w * .45), (-W / 2, k + (W / 2 + x) * .45 + w * .4)]
            for q in run + [hyp]:
                q = clip(q if area2(q) > 0 else q[::-1], lim)
                if len(q) > 2: m.poly('case', [(-u * face, v, z) for u, v in q], c, (0, 0, face))
    # A thin tube up its road edge, lit after dark.
    m.box('glow-0.9', (W / 2 + .012, 1.75, -D / 2 + .02), (.03, 2.9, .03), '#ffd9a0', skip='-x')
    if m.q:
        for s in (-1, 1): m.box('steel', (s * (W / 2 - .12), Y0 + .05, 0), (.1, .06, D + .06), mul(STEEL, .8), b=.006)


def sun(m, mat, cx, cy, r, z, face, n):
    """A low sun cut by bars that widen to its foot, amber to rose."""
    cuts, y = [], cy + r
    for k in range(5): lo = cy + r * (.30 - .30 * k); cuts.append((y, lo)); y = lo - r * (.05 + .035 * k)
    for (a, b), c in zip(cuts, (AMBER, mix(AMBER, CORAL, .5), CORAL, mix(CORAL, ROSE, .5), ROSE)):
        b = max(b, cy - r)
        if a <= b: continue
        ys = [a + (b - a) * i / n for i in range(n + 1)]; h = lambda v: math.sqrt(max(0, r * r - (v - cy) ** 2))
        for p, q in zip(ys, ys[1:]):
            m.poly(mat, [(cx - h(p), p, z), (cx + h(p), p, z), (cx + h(q), q, z), (cx - h(q), q, z)], c, (0, 0, face))


def lamp_banner(m):
    """A banner on a street lamp's post (its foot at z 1.12 behind the model's origin, as the city's lamp has it): 0.94 by 3 on two
    arms, over the pavement, seen from both ways along the street."""
    W, H, y0, z0 = .94, 3.0, 3.65, 1.12
    # In its own frame: x out from the post away from the road, y up, facing along the street.
    with m.at((0, 0, z0), yaw=90):
        x0 = .13
        for face in (-1, 1):
            z = face * m.n(.02, .006, .006)
            def R(a, b, c, d, col, up=0): m.poly('cloth', [(a, b, z + up * face), (c, b, z + up * face), (c, d, z + up * face), (a, d, z + up * face)], col, (0, 0, face))
            R(x0, y0, x0 + W, y0 + H, INDIGO)
            cx = x0 + W / 2
            sun(m, 'cloth', cx, y0 + H - .58, .37, z + .002 * face, face, m.n(1, 4, 6))
            for i, c in enumerate(FIVE[:4]): R(x0, y0 + H - 1.16 - i * .1, x0 + W, y0 + H - 1.16 - i * .1 + .07, c, .002)
            if m.q:
                with m.at((cx, y0 + .75, 0), roll=90 * face): m.text('cloth', 'BIKAR', .42, .08, (0, 0), z + .003 * face, CREAM, gap=.62, front=face > 0, widest=1.3)
            else: R(cx - .13, y0 + .14, cx + .15, y0 + 1.4, mix(INDIGO, CREAM, .55), .002)
        for y in (y0 + .02, y0 + H - .02) if m.q else ():
            m.tube('steel', [(.02, y, 0), (x0 + W + .06, y, 0)], .018, m.n(3, 5, 8), '#8f959b')
            m.box('steel', (0, y, 0), (.17, .09, .17), '#6d7278', b=.01)


PLAN, BOTH = (1,), (0, 1, 2)
LIVERY = {
    'road-stripes': ('race', 'Livery: the stripes on the road', road_stripes, PLAN), 'road-flash': ('race', 'Livery: the flash by a kilometre\'s number', road_flash, PLAN),
    'bend-board-left': ('race', 'Livery: a bend to the left', bend_board(-1), BOTH), 'bend-board-right': ('race', 'Livery: a bend to the right', bend_board(1), BOTH),
    'distance-pylon': ('race', 'Livery: the pylon at each kilometre or mile', pylon, BOTH), 'lamp-banner': ('race', 'Livery: a lamp post\'s banner', lamp_banner, BOTH),
}
for _k, _t in [(str(i), str(i)) for i in range(10)] + [('km', 'KM'), ('mi', 'MI'), ('percent', '%')]: LIVERY['figure-' + _k] = ('race', 'Livery: the figure ' + _t, figure(_t), PLAN)


def looks(look):
    for a in ('bend-board-left', 'bend-board-right', 'distance-pylon', 'lamp-banner'): look(a, 'steel', 'painted-metal', .7, .4, roughness=.4)
    for a in ('bend-board-left', 'bend-board-right', 'distance-pylon'): look(a, 'case', 'painted-metal', .7, .4, roughness=.4)
    for a in ('bend-board-left', 'bend-board-right'): look(a, 'face', 'painted-metal', .7, .4, roughness=.4)
    look('distance-pylon', 'concrete', 'concrete', 1, .7); look('lamp-banner', 'cloth', 'canvas', .6, .5)
