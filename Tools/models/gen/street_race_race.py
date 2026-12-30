"""The race's furniture (Content/Base/models/race): the inflatable arches, the boost gate, the sprint line, the fork's
gantry and the bunting. Written by street_race.py; their measures over the road are the ride's own (the engine's
RouteDressing.arch, gate, gantry and finishLine): the clear opening of each is never less than theirs."""
from street_race_kit import *

BLACK, WHITE = '#17181c', '#f1f0ec'


def strip(m, mat, pts, w, z, col, front=True, closed=False):
    import street_race
    street_race.strip(m, mat, pts, w, z, col, front, closed)


# ---------------------------------------------------------------- the arches

RX, RY, TUBE, BASE = 6.4, 6.72, .55, -.3


def tube_at(t, b, r):
    """A point of the arch's tube: t round the arch (0 its foot at -x, pi at +x), b round the tube (0 outward, 90 degrees +z)."""
    o = norm((-cos(t), sin(t), 0)); n = (o[0] * cos(b), o[1] * cos(b), sin(b))
    return add((-cos(t) * RX, sin(t) * RY + BASE, 0), mulv(n, r)), n


def arch(m, colour, main, sub, style, glow, pattern):
    """An inflated arch 13.9 m across: fifteen chambers pinched at their seams, black boots strapped to plates, a line of
    light round its face, and a printed banner laced into its crown."""
    S = m.n(11, 15, 15); k = m.n(2, 4, 8 if style != 'polka' else 7); n = m.n(8, 16, 32); c = rgb(colour); red = '#d01f38'
    belly = lambda t: TUBE * (1 - (.05 * abs(cos(t / pi * S * pi)) ** 5 if m.q else 0))
    N = S * k; boot = .115
    m.shade(foot(.5, .72, -.1)); m.shade(under(.72))
    leg = lambda t: min(t, pi - t)
    for i in range(N):
        t0, t1 = pi * i / N, pi * (i + 1) / N; tm = (t0 + t1) / 2; ch = i // k
        for j in range(n):
            b0, b1 = 2 * pi * j / n, 2 * pi * (j + 1) / n
            q = [tube_at(t0, b0, belly(t0)), tube_at(t1, b0, belly(t1)), tube_at(t1, b1, belly(t1)), tube_at(t0, b1, belly(t0))]
            edge = style == 'polka' and abs(cos((b0 + b1) / 2)) > .71       # a red band along the outer and inner edges, 45 degrees either side
            col = mul(red if edge else c, 1 if ch % 2 else .9); row, cell = (i if i < N / 2 else N - 1 - i), j * 8 // n
            u = leg(tm)
            if m.q == 0: col = pattern(row / N * 60, cell, col) if u > boot else mul(BLACK, 1.2)
            elif u < boot: col = BLACK
            else: col = pattern(row / N * 60, cell, col)
            if m.q: col = [mul(col, 1 - .2 * abs(cos(t * S)) ** 9) for t in (t0, t1, t1, t0)]
            m.poly('frame', [x[0] for x in q], col, [x[1] for x in q])
    if style == 'polka':                # red spots, laid on the white cloth between the bands, front and back
        e = m.n(4, 9, 14); R = .2
        spots = [(pi * a / 24., b + (pi / 8 if a % 2 else -pi / 8)) for a in range(3, 22) for b in (pi / 2, 3 * pi / 2)]
        for t, b in spots:
            f = lambda a, s: tube_at(t + cos(a) * R * s / 6.55, b + sin(a) * R * s / TUBE, belly(t + cos(a) * R * s / 6.55) + .012)
            if m.q == 0: q = [f(2 * pi * i / 4, 1.1) for i in range(4)]; m.poly('frame', [x[0] for x in q], red, [x[1] for x in q]); continue
            for i in range(e):
                a0, a1 = 2 * pi * i / e, 2 * pi * (i + 1) / e
                for s0, s1 in ((0, .5), (.5, 1)):
                    q = [f(a0, s0), f(a0, s1), f(a1, s1), f(a1, s0)]; q = q[:3] if s0 == 0 else q; m.poly('frame', [x[0] for x in q], red, [x[1] for x in q])
    # The line of light round the face the riders come to.
    G = m.n(14, 48, 90); pts = []
    for i in range(G + 1):
        t = pi * i / G; p = tube_at(t, 0, 0)[0]; pts.append((p[0], p[1], -(belly(t) + .025)))
    m.tube(glow, pts, .052, m.n(3, 6, 10), mix(colour, '#ffffff', .12), up=(1, 0, 0))
    if m.q:
        for s in (-1, 1):               # plates, straps and rings at each foot
            x = s * RX
            m.box('straps', (x, .016, 0), (1.08, .032, 1.16), '#3b3e43', b=.008, skip='-y')
            for z in (-.5, .5):
                t = .3; p, _ = tube_at(t, math.copysign(pi / 2, z), belly(t) + .012); p = (p[0] * (1 if s < 0 else -1), p[1], p[2])
                m.beam('straps', p, (x, .05, z * 1.1), .006, .055, '#c9a13c' if style != 'polka' else '#2a2c30', up=(1, 0, 0))
                with m.at(p): m.tube('straps', [(0, .045 * cos(a), .045 * sin(a)) for a in [2 * pi * i / 10 for i in range(10)]], .009, m.n(3, 5, 8), '#9ba0a6', closed=True)
                for dx in (-.4, .4):
                    with m.at((x + dx, .03, z)): m.lathe('straps', [(.028, 0), (.026, .014), (0, .018)], 6, '#9ba0a6')
            for t in (boot, .3):         # webbing sewn round the leg
                k2 = m.n(8, 16, 32); T = t if s < 0 else pi - t
                for j in range(k2):
                    b0, b1 = 2 * pi * j / k2, 2 * pi * (j + 1) / k2; w = .006
                    q = [tube_at(T - w, b0, belly(T) + .008), tube_at(T + w, b0, belly(T) + .008), tube_at(T + w, b1, belly(T) + .008), tube_at(T - w, b1, belly(T) + .008)]
                    m.poly('straps', [v[0] for v in q], '#24262a', [v[1] for v in q])
    # The banner: filled to the curve of the arch, a pole in its hem.
    y0 = 3.725; ins = .5
    inner = lambda t, d=ins: tube_at(t, 0, -d)[0]
    ta = next(i / 2000 * pi for i in range(1000) if inner(i / 2000 * pi)[1] >= y0); st = m.n(8, 28, 56)
    top = [inner(ta + (pi - 2 * ta) * i / st)[:2] for i in range(st + 1)]          # from -x over to +x
    lit = style == 'neon'; fill = '#15131d' if lit else ('#f3f1ec' if style == 'polka' else mul(colour, .82))
    m.plate('frame', top[::-1], -.02, .02, fill, side=mul(fill, .8))
    ink = {'neon': colour, 'polka': '#c81e35'}.get(style, '#f6f5f1'); tm = glow if lit else 'plain'
    if m.q: m.tube('straps', [(top[0][0] - .05, y0 - .003, 0), (top[-1][0] + .05, y0 - .003, 0)], .03, m.n(4, 8, 12), '#8f949a')
    for front in (False, True):
        z = (.034 if front else -.034)
        edge = [inner(ta + .035 + (pi - 2 * ta - .07) * i / st, ins + .17)[:2] for i in range(st + 1)]; edge = [(x, max(y, y0 + .13)) for x, y in edge]
        if m.q: strip(m, tm, edge[::-1], .05, z, mix(ink, fill, 0 if lit else .15), front, True)
        cy = 4.8 if sub else 4.8; h, wide = (.72, 3.9) if len(main) < 9 else (.6, 4.7) if len(main) < 12 else (.5, 5.3)
        if len(main) >= 9: cy -= .06
        if style == 'neon' and not sub: cy, h, wide = 4.84, .8, 3.9
        if m.q == 0:                    # from four hundred metres a line of letters is a band of its colour, a word at a time
            tot = min(wide, len(main) * h * .92); x = -tot / 2
            for word in main.split(' '):
                q = tot * (len(word) + .0) / len(main); a, b = (x, x + q) if front else (-x - q, -x); m.poly(tm, [(a, cy - h * .42, z), (b, cy - h * .42, z), (b, cy + h * .42, z), (a, cy + h * .42, z)], mix(ink, fill, .42), (0, 0, 1 if front else -1)); x += tot * (len(word) + 1) / len(main)
        else: m.text(tm, main, h, h * .2, (0, cy), z, ink, front=front, widest=wide)
        if sub and m.q: m.text('glow' if lit else 'plain', sub, .36 if main == '1 KM' else .3, .066 if main == '1 KM' else .055, (0, 4.17), z, '#f4f4f0' if lit else ink, front=front, widest=5.5)
        if not sub:                       # a chequered band under FINISH
            cols, w = 26, .29
            for r in range(2 if m.q else 0):
                for i in range(cols):
                    if (i + r) % 2: continue
                    x = (i - cols / 2) * w; y = 3.93 + r * .19; q = [(x, y, z), (x + w, y, z), (x + w, y + .19, z), (x, y + .19, z)]; m.poly('glow', q, '#eeeeea', (0, 0, 1 if front else -1))


def bands(rows, col=WHITE):
    return lambda r, cell, c: col if any(a <= r < b for a, b in rows) else c


def chequers(r, cell, c):
    """Two rows of black and white squares round each leg, edged in white."""
    if 6 <= r < 9: return (BLACK if (int(r) + cell) % 2 else WHITE)
    return c


def holiday(*cols):
    """Chequers round each leg and the menus' colours in bands above them."""
    return lambda r, cell, c: cols[int(r) - 10] if 10 <= r < 10 + len(cols) else chequers(r, cell, c)


ARCHES = {
    'arch-finish': ('Arch, finish', '#ff2e88', 'FINISH', None, 'neon', 'glow-1.5', holiday('#241556', '#22d4f0', '#ffb52e', '#ff6b5a')),
    'arch-race-start': ('Arch, race start', '#ffb52e', 'RACE START', 'KM 0', 'neon', 'glow-1.5', holiday('#241556', '#ff2e88', '#ff6b5a', '#fff3dc')),
    'arch-roll-out': ('Arch, roll out', '#22d4f0', 'ROLL OUT', 'TOUR OF VELORA', 'neon', 'glow-1.5', holiday('#241556', '#ff2e88', '#ff6b5a', '#ffb52e')),
    'arch-flamme-rouge': ('Arch, flamme rouge', '#d81e38', '1 KM', 'FLAMME ROUGE', 'flat', 'glow-1.2', bands(((5.4, 8),))),
    'arch-sprint': ('Arch, sprint', '#1fb56c', 'SPRINT', '1:00', 'flat', 'glow-1.5', bands(((6, 7), (8, 9), (10, 11)))),
    'arch-king-of-the-hill': ('Arch, king of the hill', '#efedea', 'KING OF THE HILL', 'SUMMIT', 'polka', 'glow-1.2', lambda r, cell, c: c),
}


def an_arch(key):
    _, colour, main, sub, style, glow, pattern = ARCHES[key]
    def build(m):
        if style == 'polka':
            arch(m, colour, main, sub, style, glow, pattern)
        else: arch(m, colour, main, sub, style, glow, pattern)
    return build


# ---------------------------------------------------------------- the boost gate

def boost_gate(m):
    """A ring of light to ride through: tubes of cyan and magenta clamped round both faces of a dark hoop, its sign above."""
    cyan, pink, dark = '#22e4ff', '#ff2e88', '#1b1d2b'; cy, R = 5.4, 5.6; parts = 28; k = m.n(1, 3, 5); N = parts * k
    at = lambda a, r, z: (r * cos(a), cy + r * sin(a), z)
    prof = [(5.43, -.05), (5.43, .05), (5.48, .1), (5.74, .1), (5.8, .05), (5.8, -.05), (5.74, -.1), (5.48, -.1)] if m.q else [(5.44, 0), (5.6, .1), (5.8, 0), (5.6, -.1)]
    for i in range(N):
        a, b = 2 * pi * i / N, 2 * pi * (i + 1) / N
        for j in range(len(prof)):
            (r0, z0), (r1, z1) = prof[j], prof[(j + 1) % len(prof)]; l = math.hypot(r1 - r0, z1 - z0); nr, nz = -(z1 - z0) / l, (r1 - r0) / l
            nn = lambda t: (nr * cos(t), nr * sin(t), nz)
            m.poly('housing', [at(a, r0, z0), at(a, r1, z1), at(b, r1, z1), at(b, r0, z0)], dark, [nn(a), nn(a), nn(b), nn(b)])
    n = m.n(4, 7, 12); g = .018
    for face in (-1, 1):
        for p in range(parts):
            c = cyan if p % 2 == 0 else pink; a0, a1 = 2 * pi * p / parts + g, 2 * pi * (p + 1) / parts - g
            pts = [at(a0 + (a1 - a0) * i / k, 5.6, face * .115) for i in range(k + 1)]
            cols = [mix(c, '#ffffff', .22 * sin(pi * i / k)) for i in range(k + 1)] if m.q else c
            if m.q == 0: m.poly('glow-1.7', [at(a0, 5.5, face * .13), at(a1, 5.5, face * .13), at(a1, 5.7, face * .13), at(a0, 5.7, face * .13)], c, (0, 0, face)); continue
            m.tube('glow-1.7', pts, .085 if m.q else .1, n, cols, caps=m.q == 2, up=(0, 0, 1))
    if m.q:
        G = m.n(28, 84, 168)            # a thin white line round the inside of the hoop
        for i in range(G):
            a, b = 2 * pi * i / G, 2 * pi * (i + 1) / G; nn = lambda t: (-cos(t), -sin(t), 0)
            m.poly('glow-1.7', [at(a, 5.424, -.022), at(a, 5.424, .022), at(b, 5.424, .022), at(b, 5.424, -.022)], '#d8f8ff', [nn(a), nn(a), nn(b), nn(b)])
        for p in range(parts):
            a = 2 * pi * p / parts
            with m.at(at(a, 5.605, 0), roll=math.degrees(a)): m.box('housing', (0, 0, 0), (.27, .15, .37), mul(dark, 1.5), b=.02, skip='')
    # The sign on two struts.
    y0, y1 = 11.46, 12.54; W = 2.6
    for x in (-.8, .8): m.beam('housing', (x, 10.93, 0), (x, 11.5, 0), .08, .08, dark, up=(0, 0, 1), ends=False)
    with m.at((0, (y0 + y1) / 2, 0)):
        o = rounded(W, y1 - y0, .16, m.n(1, 4, 8)); m.plate('housing', o, -.07, .07, dark, b=.02)
        for front in (False, True):
            z = .085 * (1 if front else -1)
            i = rounded(W - .16, y1 - y0 - .16, .11, m.n(1, 4, 8))
            if m.q: m.tube('glow-1.7', [(x, y, z * .95) for x, y in i], .022, m.n(3, 6, 10), pink, closed=True, up=(0, 0, 1))
            m.text('glow-1.7', 'BOOST', .5, .095, (0, 0), z, cyan, front=front, widest=1.55)
            for s in (-1, 1):
                for j in range(m.n(0, 2, 2)): x, y = s * .98, -.2 + .2 * j; strip(m, 'glow', [(x - .1, y), (x, y + .13), (x + .1, y)], .05, z, '#ffffff', front)


# ---------------------------------------------------------------- the line, the gantry, the bunting

def sprint_line(m):
    """The sprint's line across the road: a black mat laid over the tarmac, ramped at both edges, with a strip of green light in a
    metal channel along each and three rows of squares, green light and white, let into it; the cable's box at each end."""
    X = 4.9; w, rows = 2 * X / 28, 3; edge = .085; h = (1 - 2 * edge - .06) / rows; y = .045; mat, metal = '#1b1c20', '#8b9096'
    green, white = '#3dff9a', '#f3f3f3'; R = m.rng
    def q(mt, x0, x1, z0, z1, c, yy=y): m.poly(mt, [(x0, yy, z0), (x0, yy, z1), (x1, yy, z1), (x1, yy, z0)], c, (0, 1, 0))
    q('plain', -X, X, -.5, .5, mat, y - .003)
    for s in (-1, 1):
        n = norm((0, 1, .5 * s)); a, b = .5 * s, .575 * s
        m.poly('plain', [(-X, y - .003, a), (X, y - .003, a), (X, .004, b), (-X, .004, b)], [mul(mat, 1.5), mul(mat, 1.5), mat, mat], n)
        zc = s * (.5 - edge / 2)                                    # the light in its channel, in lengths, a joint between each two
        q('plain', -X, X, *sorted((zc - .0425, zc + .0425)), metal, y - .0015)
        for i in range(7):
            x0, x1 = -X + 2 * X * i / 7 + .012, -X + 2 * X * (i + 1) / 7 - .012
            q('glow-1.6', x0, x1, zc - .029, zc + .029, green); q('glow-1.6', x0 + .01, x1 - .01, zc - .009, zc + .009, mix(green, '#ffffff', .6), y + .0015)
        m.poly('plain', [(s * X, y - .003, -.5), (s * X, y - .003, .5), (s * (X + .06), .004, .5), (s * (X + .06), .004, -.5)], mat, norm((.5 * s, 1, 0)))
        m.box('plain', (s * (X + .02), .045, .0), (.16, .075, .34), '#2a2c31', b=.012, skip='-y'); m.box('glow', (s * (X + .02), .0835, .1), (.03, .004, .03), green, skip='-y')
    for i in range(28):
        for r in range(rows):
            z = -.5 + edge + .03 + r * h; g = (i + r) % 2 == 0; e = .009; x0, x1 = -X + i * w + e, -X + (i + 1) * w - e
            worn = 1 - .16 * noise((i * .7, r * 1.3, 0), 1.) - .1 * math.exp(-((abs(x0 + w / 2) - 1.6) / .9) ** 2)      # duller where the wheels run
            q('glow-1.6' if g else 'glow', x0, x1, z + e, z + h - e, mul(green if g else white, worn * R.uniform(.96, 1)))


def fork_gantry(m):
    """The gantry before a fork: a green board hung on a lattice beam between two box posts."""
    m.shade(foot(.8, .7, -.1)); m.shade(under(.75)); steel, green, H = '#8e9399', '#0f5f3d', 8.3
    for s in (-1, 1):
        m.box('steel', (s * 6.6, 4.0, 0), (.4, 8.6, .4), steel, b=.025, skip='-y')
        m.box('steel', (s * 6.6, 8.29, 0), (.43, .03, .43), mul(steel, .8), b=.008) if m.q else None
        if not m.q: continue
        m.box('steel', (s * 6.62, .03, 0), (.44, .06, .74), mul(steel, .9), b=.01, skip='-y')
        for z in (-.29, .29):
            for x in (6.5, 6.74):
                with m.at((s * x, .06, z)): m.lathe('steel', [(.032, 0), (.032, .025), (.015, .03), (.015, .06), (0, .062)], 6, '#6e7379')
            with m.at((s * 6.6, .06, math.copysign(.2, z)), yaw=-90 if z > 0 else 90): m.plate('steel', [(0, 0), (.14, 0), (.02, .34), (0, .34)], -.012, .012, mul(steel, .95))
        m.box('steel', (s * 6.6, 1.25, -.206), (.2, .5, .016), mul(steel, .88), b=.005, skip='+z'); m.box('steel', (s * 6.6 + .07, 1.25, -.217), (.02, .05, .01), '#3c4046')
        for y in (4.72, 7.83, 8.17): m.box('steel', (s * 6.39, y, .145), (.035, .2, .2), mul(steel, .9), b=.006)
    zs, bays = (.1, .19), m.n(8, 14, 14)
    if m.q:
        for y in (7.84, 8.16):
            for z in zs: m.beam('steel', (-6.4, y, z), (6.4, y, z), .055, .055, steel, ends=False)
        for z in zs: m.beam('steel', (-6.4, 4.72, z), (6.4, 4.72, z), .05, .05, steel, ends=False)
        for i in range(bays):
            a, b = -6.4 + 12.8 * i / bays, -6.4 + 12.8 * (i + 1) / bays; f = i % 2
            for z in zs: m.beam('steel', (a, 7.86 if f else 8.14, z), (b, 8.14 if f else 7.86, z), .03, .03, mul(steel, .94), ends=False, up=(0, 0, 1))
            m.beam('steel', (a, 8.16, zs[f]), (b, 8.16, zs[1 - f]), .026, .026, mul(steel, .94), ends=False); m.beam('steel', (a, 4.72, zs[f]), (b, 4.72, zs[1 - f]), .026, .026, mul(steel, .94), ends=False)
        for x in (-5.2, -2.6, 0, 2.6, 5.2): m.beam('steel', (x, 4.5, .085), (x, 8.1, .085), .06, .045, steel, up=(0, 0, 1))
    else:
        m.box('steel', (0, 8.0, .145), (12.8, .36, .12), mul(steel, .7)); m.box('steel', (0, 4.72, .145), (12.8, .06, .12), steel)
    y0, y1, X = 4.394, 8.206, 6.1; yc = (y0 + y1) / 2
    with m.at((0, yc, .04)):
        m.plate('panel', rounded(2 * X, y1 - y0, .12, m.n(0, 3, 6)), -.02, .02, green, b=0, side='#a9adb1')
        z = -.032
        if m.q:                         # the back, bare metal, ribbed where its planks meet
            for i in range(9): m.box('panel', (0, -1.6 + i * .4, .026), (2 * X - .3, .03, .014), '#9a9ea3', skip='-z')
            m.poly('panel', [(-X + .06, -1.85, .0215), (X - .06, -1.85, .0215), (X - .06, 1.85, .0215), (-X + .06, 1.85, .0215)], '#a4a8ad', (0, 0, 1))
        strip(m, 'plain', rounded(2 * X - .24, y1 - y0 - .24, .1, m.n(0, 3, 6)), .07, z, WHITE, False, True)
        # Where the road parts: one stem, two arrows.
        w = .34; k = m.n(2, 6, 12)
        for s in (-1, 1):
            bend = [(0, -.55)] + [(s * (1.0 - 1.0 * cos(a)), -.55 + 1.0 * sin(a) * .8) for a in [math.radians(75) * i / k for i in range(1, k + 1)]]
            e = bend[-1]; d = norm((s * 1.0, .42, 0)); tip = (e[0] + d[0] * .55, e[1] + d[1] * .55); bend.append(tip)
            strip(m, 'plain', bend, w, z - (.004 if s > 0 else 0), WHITE, False)
            nx, ny = -d[1], d[0]; b = .42
            m.poly('plain', [(tip[0] + nx * b, tip[1] + ny * b, z), (tip[0] - nx * b, tip[1] - ny * b, z), (tip[0] + d[0] * .72, tip[1] + d[1] * .72, z)], WHITE, (0, 0, -1))
        m.poly('plain', [(-w / 2, -1.45, z), (w / 2, -1.45, z), (w / 2, -.5, z), (-w / 2, -.5, z)], WHITE, (0, 0, -1))
        m.text('plain', 'CHOOSE', .62, .115, (3.95, -.45), z, WHITE, front=False, widest=2.9); m.text('plain', 'YOUR ROAD', .62, .115, (-3.95, -.45), z, WHITE, front=False, widest=3.4)


def bunting(m):
    """Pennants sewn to a line that sags across the road, 6.5 m either side of its middle."""
    piv = 5.0279; sag = lambda x: 5.6 - .9 * sin(pi * (x + 6.5) / 13)
    k = m.n(10, 32, 64)
    pts = [(-6.5 + 13 * i / k, sag(-6.5 + 13 * i / k), 0) for i in range(k + 1)]
    m.tube('hemp', pts, .013, m.n(3, 5, 8), '#e2dccb')
    if m.q:
        for s in (-1, 1):
            with m.at((s * 6.5, 5.6, 0)): m.tube('steel', [(.032 * cos(a), .032 * sin(a), 0) for a in [2 * pi * i / 10 for i in range(10)]], .007, m.n(3, 5, 8), '#9ba0a6', closed=True)
    m.part('flag', (0, piv, 0))
    cols = ['#d8327c', '#2fb4cc', '#ecc94a', '#38b678', '#e5803c', '#7a5cc8', '#f0eee6']; N = 16; rows, cs = m.n(1, 3, 6), m.n(1, 2, 5)
    for f in range(N):
        a, b = -6.5 + 13 * (f + .09) / N, -6.5 + 13 * (f + .91) / N; c = cols[f % 7]; ph = m.rng.uniform(0, 6); L = .55 * m.rng.uniform(.97, 1.03); am = m.rng.uniform(.02, .045) if m.q else 0
        def P(u, v):                    # u across (0 to 1), v down (0 to 1)
            x = a + (b - a) * (.5 + (u - .5) * (1 - v * .985)); return (x, sag(a + (b - a) * u) * (1 - v) + (sag((a + b) / 2) - L) * v - piv - .012, am * v * sin(ph + u * 3.5 + v * 2.6))
        for r in range(rows):
            for j in range(cs):
                q = [P(j / cs, r / rows), P(j / cs, (r + 1) / rows), P((j + 1) / cs, (r + 1) / rows), P((j + 1) / cs, r / rows)]
                nn = lambda u, v: norm((-am * v * 3.5 * cos(ph + u * 3.5 + v * 2.6) * 2.2, 0, 1)); uv = ((j, r), (j, r + 1), (j + 1, r + 1), (j + 1, r))
                m.poly('cloth', q, [mul(c, .9 + .1 * cos(ph + 3 * u / cs)) for u, v in uv], [nn(u / cs, v / rows) for u, v in uv])
        if m.q:                         # the tape it's sewn into, folded over the line
            for z in (-.016, .016):
                p = [(a - .06, sag(a - .06)), (b + .06, sag(b + .06))]; m.poly('cloth', [(p[0][0], p[0][1] - .035 - piv, z), (p[1][0], p[1][1] - .035 - piv, z), (p[1][0], p[1][1] + .012 - piv, z * .7), (p[0][0], p[0][1] + .012 - piv, z * .7)], '#efece2', (0, 0, math.copysign(1, z)))


ALL = (0, 1, 2)
MODELS_ = {k: (v[0], an_arch(k), ALL) for k, v in ARCHES.items()}
MODELS_.update({'boost-gate': ('Boost gate', boost_gate, ALL), 'sprint-line': ('Sprint line', sprint_line, (1,)), 'fork-gantry': ('Fork gantry', fork_gantry, ALL), 'bunting': ('Bunting across the road', bunting, ALL)})


def looks(look):
    for a in ARCHES: look(a, 'frame', 'canvas', 1.2, .7); look(a, 'straps', 'painted-metal', .7, .4)
    look('boost-gate', 'housing', 'painted-metal', .7, .4, roughness=.4); look('bunting', 'cloth', 'canvas', .3, .8); look('bunting', 'hemp', 'thatch', .16, .8)
    look('bunting', 'steel', 'painted-metal', .7, .4); look('fork-gantry', 'steel', 'painted-metal', 1.5, .4, roughness=.45); look('fork-gantry', 'panel', 'painted-metal', 2, .15, roughness=.4)
