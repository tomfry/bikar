"""Draws the sponsors' boards and the neon shop signs (Content/Base/textures/sponsor-boards.png and neon-signs.png): eight of
each, one above another, each a made-up name in Bikar's own lettering with the menus' colours in flat bands, stripes and suns.

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/textures/make_boards.py [folder]

Only numpy (Blender's Python has it). The letters are street_race_kit's strokes and a few more, drawn as distances so every
edge is smooth. The ride picks a row by its number (RetroTextures.sponsorRows, neonRows): keep eight rows in each.
"""
import math, os, struct, sys, zlib
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, '..', 'models', 'gen'))
from street_race_kit import GLYPHS as KIT

O8 = [(.28, .52), (0, .68), (0, .84), (.28, 1), (.72, 1), (1, .84), (1, .68), (.72, .52), (.28, .52)]
GLYPHS = dict(KIT, **{
    'X': (1.05, [[(0, 0), (1, 1)], [(0, 1), (1, 0)]]), 'W': (1.4, [[(0, 1), (.24, 0), (.5, .68), (.76, 0), (1, 1)]]),
    'Z': (1, [[(0, 1), (1, 1), (0, 0), (1, 0)]]), '2': (.95, [[(0, .8), (.28, 1), (.72, 1), (1, .8), (1, .6), (0, 0), (1, 0)]]),
    '4': (1, [[(.72, 0), (.72, 1), (0, .3), (1, .3)]]), '8': (.95, [O8, [(.28, .52), (0, .34), (0, .18), (.28, 0), (.72, 0), (1, .18), (1, .34), (.72, .52)]]),
    '.': (.02, [[(.5, 0), (.5, .02)]])})
INDIGO, NIGHT, MAGENTA, PINK, CORAL, AMBER, CYAN, CREAM = '#1d1147', '#120a2c', '#b3218c', '#ff2e88', '#ff6b5a', '#ffb52e', '#22d4f0', '#fff3dc'
VIOLET, TEAL = '#5a2bb0', '#0f7f9c'


def rgb(h): return np.array([int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)], np.float32)


class Sheet:
    """A picture w by h, painted in flat colours: every shape is a distance (pixels, less than 0 inside)."""
    def __init__(s, w, h, back):
        s.w, s.h = w, h; s.x, s.y = np.meshgrid(np.arange(w, dtype=np.float32) + .5, np.arange(h, dtype=np.float32) + .5)
        s.p = np.ones((h, w, 3), np.float32) * rgb(back)
    def put(s, d, col, k=1.):
        a = np.clip(.5 - d, 0, 1)[..., None] * k; s.p = s.p * (1 - a) + (rgb(col) if isinstance(col, str) else col) * a
    def fade(s, stops, across=False):
        """Bands from one colour to the next down the picture (or across it), as a colour for `put`."""
        t = (s.x / s.w if across else s.y / s.h); c = np.zeros_like(s.p)
        for k in range(3): c[..., k] = np.interp(t, [a for a, _ in stops], [rgb(b)[k] for _, b in stops])
        return c
    def line(s, a, b, bias=0):
        """Distance from the stroke a to b."""
        ax, ay = a; dx, dy = b[0] - ax, b[1] - ay; L = dx * dx + dy * dy or 1; t = np.clip(((s.x - ax) * dx + (s.y - ay) * dy) / L, 0, 1)
        return np.hypot(s.x - ax - t * dx, s.y - ay - t * dy)
    def slant(s, x0, x1, lean=.5): m = s.x + (s.y - s.h / 2) * lean; return np.maximum(x0 - m, m - x1) / math.hypot(1, lean)
    def disc(s, cx, cy, r, sy=1): return np.hypot(s.x - cx, (s.y - cy) * sy) - r
    def box(s, x0, y0, x1, y1, r=0):
        qx, qy = np.abs(s.x - (x0 + x1) / 2) - (x1 - x0) / 2 + r, np.abs(s.y - (y0 + y1) / 2) - (y1 - y0) / 2 + r
        return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r
    def words(s, text, cx, cy, high, wide, lean=.2, broad=1.25, gap=.66):
        """Distance from the middle of the letters' strokes: capitals `high` tall, at most `wide` across."""
        W = lambda c: (.42 if c == ' ' else max(GLYPHS[c][0], .12) * .72 * broad) * high; g = gap * high * .72
        total = sum(map(W, text)) + g * (len(text) - 1); k = min(1, wide / total); x = cx - total * k / 2; d = np.full((s.h, s.w), 1e3, np.float32)
        for ch in text:
            if ch != ' ':
                for run in GLYPHS[ch][1]:
                    q = [(x + a * W(ch) * k + (b - .5) * high * lean, cy - (b - .5) * high) for a, b in run]
                    for a, b in zip(q, q[1:]): d = np.minimum(d, s.line(a, b))
            x += (W(ch) + g) * k
        return d


def sun(s, cx, cy, r, back, top=AMBER, foot=PINK):
    """A low sun, cut by bars that widen to its foot."""
    c = np.zeros_like(s.p); t = np.clip((s.y - cy + r) / (2 * r), 0, 1)
    for k in range(3): c[..., k] = np.interp(t, [0, .5, 1], [rgb(top)[k], rgb(CORAL)[k], rgb(foot)[k]])
    s.put(s.disc(cx, cy, r), c)
    for i in range(5): y = cy + r * (.05 + .19 * i); h = r * (.03 + .018 * i); s.put(np.maximum(s.disc(cx, cy, r + 1), np.abs(s.y - y) - h), back)


def stripes(s, x, cols, w=15, lean=.6, gap=5):
    for i, c in enumerate(cols): s.put(s.slant(x + i * (w + gap), x + i * (w + gap) + w, lean), c)


def boards(w=1024, h=128):
    out = []
    def name(s, text, ink, shadow, cx=w / 2, wide=700, stroke=8, high=56, inline=None, drop=5):
        d = s.words(text, cx, h / 2, high, wide)
        if shadow:
            for k in range(1, drop + 1): s.put(np.roll(np.roll(d, k, 0), k, 1) - stroke, shadow)
        s.put(d - stroke, ink)
        if inline: s.put(d - 1.3, inline)

    s = Sheet(w, h, INDIGO); s.p = s.fade([(0, NIGHT), (1, '#3a1470')])
    for e in (0, 1): stripes(s, 26 if e == 0 else w - 104, [PINK, CORAL, AMBER, CYAN] if e == 0 else [CYAN, AMBER, CORAL, PINK])
    name(s, 'NEONADE', PINK, CYAN, wide=640, inline=CREAM); out.append(s)

    s = Sheet(w, h, CORAL); s.p = s.fade([(0, '#ff5548'), (1, '#e02a5c')])
    for e in (0, w):
        for r, c in ((118, INDIGO), (98, AMBER), (74, CREAM), (50, PINK), (26, INDIGO)): s.put(s.disc(e, h, r), c)
    name(s, 'TURBO COLA', CREAM, INDIGO, wide=680); out.append(s)

    s = Sheet(w, h, NIGHT)
    for e in (0, 1):
        for i, n in enumerate((3, 5, 8, 6, 9, 4, 7)):
            x = 22 + i * 18 if e == 0 else w - 36 - i * 18
            for j in range(n): s.put(s.box(x, h - 16 - j * 11, x + 13, h - 8 - j * 11), [CYAN, CYAN, CYAN, PINK, PINK, CORAL, CORAL, AMBER, AMBER][j])
    name(s, 'SYNTH FM 88.8', CYAN, VIOLET, wide=660, inline=CREAM); out.append(s)

    s = Sheet(w, h, AMBER)
    for e in (0, 1):
        for i in range(7):
            for j in range(8):
                if (i + j) % 2 == 0: x = i * 16 if e == 0 else w - 16 - i * 16; s.put(s.box(x, j * 16, x + 16, j * 16 + 16), INDIGO if i < 4 else MAGENTA if i < 6 else CORAL, 1)
    name(s, 'PIXEL TYRES', INDIGO, None, wide=680); out.append(s)

    s = Sheet(w, h, MAGENTA); s.p = s.fade([(0, INDIGO), (.5, MAGENTA), (1, INDIGO)], True)
    for e in (0, 1):
        for k, c in ((0, AMBER), (22, CYAN), (44, PINK)):
            q = [(-10 + i * 21 if e == 0 else w + 10 - i * 21, 92 - k if i % 2 else 128 - k) for i in range(9)]
            for a, b in zip(q, q[1:]): s.put(s.line(a, b) - 4, c)
    name(s, 'VAPOR ENERGY', CREAM, NIGHT, wide=640); out.append(s)

    s = Sheet(w, h, CYAN); s.p = s.fade([(0, '#2be0f5'), (1, '#1797cf')])
    for e in (0, 1):
        for k, c in ((0, INDIGO), (30, PINK), (60, AMBER)):
            x = 34 + k if e == 0 else w - 94 + k
            q = [(x + 14, -6), (x - 2, 70), (x + 16, 58), (x, 134)]
            for a, b in zip(q, q[1:]): s.put(s.line(a, b) - 6, c)
    name(s, 'MEGAWATT', CREAM, INDIGO, wide=640); out.append(s)

    s = Sheet(w, h, NIGHT); s.p = s.fade([(0, NIGHT), (.62, '#4a1467'), (.63, NIGHT), (1, NIGHT)])
    for e in (0, 1): sun(s, 84 if e == 0 else w - 84, 80, 56, '#2a0f49')
    s.put(np.abs(s.y - 81) - 1, PINK)
    for i in range(1, 5): s.put(np.abs(s.y - 81 - i * i * 2.9) - .9, PINK, .8)
    for i in range(-22, 23): s.put(np.maximum(s.line((w / 2 + i * 26, 81), (w / 2 + i * 78, 130)) - .9, 81 - s.y), PINK, .8)
    d = s.words('LASER LUBE', w / 2, h / 2 - 3, 56, 660); s.put(d - 13, NIGHT); s.put(d - 8, s.fade([(0, AMBER), (.35, AMBER), (.7, CORAL), (1, PINK)])); out.append(s)

    s = Sheet(w, h, CREAM)
    for i, c in enumerate((MAGENTA, CORAL, AMBER)):
        s.put(s.box(0, h - 10 - i * 9, w, h - 3 - i * 9), c); s.put(s.box(0, 3 + i * 9, w, 10 + i * 9), c)
    name(s, 'ARCADE COFFEE', INDIGO, None, wide=860, high=44, stroke=7); out.append(s)
    for s in out[:6] + out[7:]: s.put(-s.box(3, 3, w - 3, h - 3), NIGHT, .55)       # the hem
    return np.concatenate([s.p for s in out])


def neon(w=512, h=128):
    """Glass tubes on black (the ride adds them as light): a bright core in a soft glow, two tubes round each word."""
    out = []
    for word, a, b in (('ARCADE', PINK, CYAN), ('DINER', CYAN, PINK), ('MOTEL', CORAL, AMBER), ('OPEN 24H', AMBER, PINK),
                       ('RAMEN', AMBER, CORAL), ('VIDEO', '#a86bff', CYAN), ('DISCO', '#ff4fd8', AMBER), ('PIZZA', '#3dffb0', CORAL)):
        s = Sheet(w, h, '#000000'); p = s.p
        def tube(d, col, r=2.6, glow=11, k=.5):
            nonlocal p
            c = rgb(col); p = p + c * (np.exp(-np.maximum(d - r, 0) / glow) * k)[..., None]; core = np.clip(r + .5 - d, 0, 1)[..., None]
            p = p * (1 - core) + (c * .45 + .55) * core
        tube(np.abs(s.box(16, 14, w - 16, h - 14, 20)), b, 2.2, 7, .32)
        if len(word) < 7:
            for x, m in ((0, 1), (w, -1)):              # three chevrons at each end, pointing in
                for i in range(2): q = [(x + m * (34 + i * 16), 44), (x + m * (48 + i * 16), 64), (x + m * (34 + i * 16), 84)]; tube(np.minimum(s.line(q[0], q[1]), s.line(q[1], q[2])), b, 2, 6, .3)
        tube(s.words(word, w / 2, h / 2, 56, 300 if len(word) < 7 else 420, .12, 1.0, .5), a, 3.6)
        out.append(p * np.clip(np.minimum(np.minimum(s.y, h - s.y) / 5, np.minimum(s.x, w - s.x) / 6), 0, 1)[..., None])   # dark at its edge, so rows don't run together
    return np.concatenate(out)


def write(path, p):
    p = np.round(np.clip(p, 0, 1) * 255).astype(np.uint8); h, w, _ = p.shape
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    raw = b''.join(b'\0' + p[j].tobytes() for j in range(h))
    with open(path, 'wb') as f: f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))
    print(path, w, h)


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '..', '..', 'Content', 'Base', 'textures')
    write(os.path.join(out, 'sponsor-boards.png'), boards()); write(os.path.join(out, 'neon-signs.png'), neon())
