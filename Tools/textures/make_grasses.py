"""Draws Content/Base/textures/grasses.png: the four pictures of grass every meadow, verge and dune drawn in cards shows
(material `leaves-grass`: AGENTS.md, "Materials the game draws its own way").

    python3 Tools/textures/make_grasses.py Content/Base/textures/grasses.png        (Pillow and numpy)

Everything is drawn here, nothing downloaded: blades that taper, arch and fold along their midrib, laid from the back of the
tuft (dark, in the others' shade) to its front. As leaves.png, it holds only a lightness (red) and the cut-out (alpha): the
app colours each card itself. A card stands on the quarter's bottom edge, so roots run off it; the sides and top keep
clear. The quarters, in the picture's own order (v runs down it):

    0 top left      sward: low, dense turf, filling the card's foot       1 top right      hay: long stems in seed over their own blades
    2 bottom left   bunch: a fountain of narrow blades from one crown     3 bottom right   herbs: dock, plantain and clover leaves
"""
import math, random, struct, sys, zlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HALF, SUPER = 512, 4
N = HALF * SUPER
MARGIN = 0.018          # clear at the sides and top of each quarter, as a share of it


class Sheet:
    """A quarter: `light` and `alpha`, in units of its width, y up from its foot."""
    def __init__(self, seed):
        self.light, self.alpha = Image.new('L', (N, N), 0), Image.new('L', (N, N), 0)
        self.l, self.a = ImageDraw.Draw(self.light), ImageDraw.Draw(self.alpha)
        self.r = random.Random(seed)

    def shape(self, ps, tone):
        q = [(x * N, (1 - y) * N) for x, y in ps]
        self.l.polygon(q, fill=int(max(0.02, min(1, tone)) * 255)); self.a.polygon(q, fill=255)

    def blade(self, x, y, h, lean, bend, width, root, tip, fold=0.12, blunt=0.0, steps=18):
        """Up from (x, y): `h` tall, leaning by `lean` and arching over by `bend` (shares of its height), lit from `root` to `tip`."""
        def at(t): return (x + h * (lean * t + bend * t ** 2.2), y + h * (t - abs(bend) * 0.55 * t ** 2.6))
        left, mid, right = [], [], []
        for i in range(steps + 1):
            t = i / steps; p, q = at(max(0, t - 0.02)), at(min(1, t + 0.02)); d = math.hypot(q[0] - p[0], q[1] - p[1]) or 1
            n = ((p[1] - q[1]) / d, (q[0] - p[0]) / d); c = at(t)
            w = width / 2 * ((0.72 + 0.7 * t if t < 0.4 else 1.0) * max(0.0, 1 - max(0, (t - 0.35) / 0.65) ** (1.7 + 3 * blunt)))
            left.append((c[0] + n[0] * w, c[1] + n[1] * w)); right.append((c[0] - n[0] * w, c[1] - n[1] * w)); mid.append(c)
        for i in range(steps):
            t = (i + 0.5) / steps; tone = root + (tip - root) * t ** 0.8
            self.shape([left[i], mid[i], mid[i + 1], left[i + 1]], tone + fold * 0.5); self.shape([mid[i], right[i], right[i + 1], mid[i + 1]], tone - fold * 0.5)

    def ear(self, x, y, ang, size, tone, kind):
        """A grass's flower head at the end of its stem, growing on along `ang` (0 up, to the right)."""
        r = self.r; d = (math.sin(ang), math.cos(ang)); s = (d[1], -d[0])
        n = 11 if kind == 'loose' else 15
        for i in range(n):
            t = i / (n - 1); c = (x + d[0] * size * t, y + d[1] * size * t); side = 1 if i % 2 else -1
            out = size * ((0.30 if kind == 'loose' else 0.085) * math.sin(math.pi * (0.12 + 0.80 * t)) * r.uniform(0.7, 1.15)); ln = size * (0.12 if kind == 'loose' else 0.15)
            tip = (c[0] + s[0] * side * out + d[0] * ln * 0.7, c[1] + s[1] * side * out + d[1] * ln * 0.7)
            if kind == 'loose':
                k = size * 0.008; self.shape([(c[0] - s[0] * k, c[1] - s[1] * k), (c[0] + s[0] * k, c[1] + s[1] * k), tip], tone * 0.85)
            a2 = ang + side * (0.75 if kind == 'loose' else 0.28); e = (math.sin(a2), math.cos(a2)); f = (e[1], -e[0]); w = size * (0.032 if kind == 'loose' else 0.05)
            g = tip if kind == 'loose' else c
            self.shape([g, (g[0] + e[0] * ln * 0.45 + f[0] * w, g[1] + e[1] * ln * 0.45 + f[1] * w), (g[0] + e[0] * ln * 1.25, g[1] + e[1] * ln * 1.25), (g[0] + e[0] * ln * 0.45 - f[0] * w, g[1] + e[1] * ln * 0.45 - f[1] * w)],
                       tone * r.uniform(0.86, 1.12))

    def oval(self, x, y, ang, ln, wide, tone, rib=0.10, point=1.0, steps=14):
        """A broad leaf from its stalk's end, its midrib light, veins a little darker."""
        d = (math.sin(ang), math.cos(ang)); s = (d[1], -d[0]); L, M, R = [], [], []
        for i in range(steps + 1):
            t = i / steps; w = wide * ln / 2 * math.sin(math.pi * min(1, t ** (0.72 / point))) ** 0.8; bend = 0.10 * ln * t * t * (1 if ang > 0 else -1)
            c = (x + d[0] * ln * t + s[0] * bend, y + d[1] * ln * t + s[1] * bend)
            L.append((c[0] + s[0] * w, c[1] + s[1] * w)); R.append((c[0] - s[0] * w, c[1] - s[1] * w)); M.append(c)
        for i in range(steps):
            v = -0.05 if i % 3 == 0 else 0.0; t = i / steps; z = tone * (0.80 + 0.28 * t)
            self.shape([L[i], M[i], M[i + 1], L[i + 1]], z + 0.07 + v); self.shape([M[i], R[i], R[i + 1], M[i + 1]], z - 0.06 + v)
        k = 0.012 * ln
        for i in range(steps - 2): self.shape([(M[i][0] - s[0] * k, M[i][1] - s[1] * k), (M[i][0] + s[0] * k, M[i][1] + s[1] * k), (M[i + 1][0] + s[0] * k * .8, M[i + 1][1] + s[1] * k * .8), (M[i + 1][0] - s[0] * k * .8, M[i + 1][1] - s[1] * k * .8)], tone + rib)

    def done(self):
        """Down to the quarter's size: the light averaged over what's drawn, and run on under what's clear."""
        a = np.asarray(self.alpha, 'f') / 255; l = np.asarray(self.light, 'f') / 255 * a
        small = lambda m: m.reshape(HALF, SUPER, HALF, SUPER).mean((1, 3))
        a, l = small(a), small(l); l = np.where(a > 0.02, l / np.maximum(a, 0.02), 0)
        fill, have = l * (a > 0.02), (a > 0.02).astype('f')
        blur = lambda m, r: np.asarray(Image.fromarray(np.round(m * 255).astype('u1')).filter(ImageFilter.GaussianBlur(r)), 'f') / 255
        out = l.copy(); known = a > 0.02
        for r in (2, 6, 18, 60):
            h = blur(have, r); v = blur(fill, r) / np.maximum(h, 1e-4); take = ~known & (h > 0.02); out[take] = v[take]; known |= take
        out[~known] = l[a > 0.5].mean()
        m = int(MARGIN * HALF); a[:m] = 0; a[:, :m] = 0; a[:, -m:] = 0
        return out, a


def inside(x, reach, lean, bend, h):
    """The lean that keeps a blade's tip within the quarter."""
    end = x + h * (lean + bend); lo, hi = MARGIN + 0.02, 1 - MARGIN - 0.02
    return lean + (max(lo - end, 0) - max(end - hi, 0)) / h


def sward():
    s = Sheet(11); r = s.r; n = 250
    for i in range(n):
        f = i / n; x = 0.5 + max(-0.44, min(0.44, r.gauss(0, 0.21))); edge = min(x, 1 - x) / 0.5; tall = 0.24 + 0.76 * min(1, edge * 1.35)
        clump = 0.72 + 0.28 * math.sin(x * 17 + 0.8) * math.sin(x * 7.3 + 2)
        h = r.uniform(0.40, 1.0) * tall * clump * (1.0 - 0.40 * f); out = (x - 0.5) * 1.1; lean, bend = out + r.uniform(-0.2, 0.2), out + r.uniform(-0.35, 0.35)
        root, tip = 0.03 + 0.12 * f, 0.40 + 0.46 * f + r.uniform(-0.18, 0.14)
        s.blade(x, -0.02, h, inside(x, 0, lean, bend, h), bend, r.uniform(0.013, 0.023), root, tip)
    return s.done()


def hay():
    s = Sheet(23); r = s.r
    for i in range(120):   # the blades at its foot
        f = i / 120; x = 0.5 + max(-0.43, min(0.43, r.gauss(0, 0.20))); h = r.uniform(0.28, 0.62) * (1 - 0.3 * f) * (0.35 + 0.65 * min(1, min(x, 1 - x) * 3)); out = x - 0.5; lean, bend = out + r.uniform(-0.25, 0.25), out + r.uniform(-0.45, 0.45)
        s.blade(x, -0.02, h, inside(x, 0, lean, bend, h), bend, r.uniform(0.012, 0.021), 0.03 + 0.12 * f, 0.38 + 0.38 * f + r.uniform(-0.14, 0.12))
    for i in range(26):    # and its stems, the tallest in the middle
        x = 0.16 + 0.68 * (i * 0.618 % 1); h = r.uniform(0.60, 0.80) * (0.80 + 0.20 * min(1, min(x, 1 - x) * 4)); lean = r.uniform(-0.13, 0.13); bend = r.uniform(-0.09, 0.09); lean = inside(x, 0, lean, bend, h + 0.12)
        s.blade(x, -0.02, h, lean, bend, 0.0085, 0.26, 0.74, fold=0.04, blunt=1.0)
        ang = math.atan2(lean + 2.2 * bend, 1); s.ear(x + h * (lean + bend), -0.02 + h * (1 - abs(bend) * 0.55), ang + r.uniform(-0.1, 0.1), r.uniform(0.13, 0.19), r.uniform(0.56, 0.82), 'loose' if i % 3 else 'tight')
    for i in range(46):    # a few blades in front of them
        x = r.uniform(0.18, 0.82); h = r.uniform(0.16, 0.40); lean, bend = r.uniform(-0.3, 0.3), r.uniform(-0.5, 0.5)
        s.blade(x, -0.02, h, inside(x, 0, lean, bend, h), bend, r.uniform(0.013, 0.022), 0.14, 0.80 + r.uniform(-0.18, 0.06))
    return s.done()


def bunch():
    s = Sheet(37); r = s.r; n = 190
    for i in range(n):
        f = i / n; a = r.uniform(-1, 1); a = a * abs(a) ** 0.25; x = 0.5 + a * 0.13; h = r.uniform(0.55, 0.96) * (1 - 0.30 * abs(a)) * (1 - 0.32 * f)
        lean, bend = a * 0.34 + r.uniform(-0.08, 0.08), a * r.uniform(0.12, 0.52)
        s.blade(x, -0.02, h, inside(x, 0, lean, bend, h), bend, r.uniform(0.0095, 0.0165), 0.08 + 0.20 * f, 0.50 + 0.42 * f + r.uniform(-0.12, 0.08), fold=0.08)
    return s.done()


def herbs():
    s = Sheet(41); r = s.r
    for i in range(70):    # grass among them, behind
        x = r.uniform(0.06, 0.94); h = r.uniform(0.3, 0.72) * (0.6 + 0.4 * min(1, min(x, 1 - x) * 5)); lean, bend = r.uniform(-0.3, 0.3), r.uniform(-0.4, 0.4)
        s.blade(x, -0.02, h, inside(x, 0, lean, bend, h), bend, r.uniform(0.011, 0.018), 0.10, 0.42 + r.uniform(-0.08, 0.1))
    for i in range(80):    # broad leaves, the back ones tall, the front ones lying out
        f = i / 80; x = r.uniform(0.12, 0.88); y = -0.02 + r.uniform(0.0, 0.22) * (1 - f); ang = (x - 0.5) * 1.1 + r.uniform(-0.75, 0.75) * (0.55 + 0.6 * f); ln = r.uniform(0.16, 0.34) * (1 - 0.35 * f)
        end = x + math.sin(ang) * ln
        if not 0.07 < end < 0.93: ang = -ang * 0.4
        s.blade(x, -0.02, y + 0.03, 0, 0, 0.012, 0.2, 0.35); s.oval(x, y, ang, ln, r.uniform(0.26, 0.46), 0.34 + 0.42 * f + r.uniform(-0.07, 0.07))
    for i in range(34):    # clover, three leaves together
        x, y = r.uniform(0.10, 0.90), r.uniform(0.05, 0.30); k = r.uniform(0.050, 0.075); z = r.uniform(0.52, 0.86); s.blade(x, -0.02, y, 0, 0, 0.007, 0.2, 0.4)
        for j in (-1.9, 0, 1.9): s.oval(x, y, j + r.uniform(-0.2, 0.2), k, 1.0, z, rib=0.04, point=0.62, steps=10)
    return s.done()


def png(path, rgba):
    h, w = rgba.shape[:2]; raw = b''.join(b'\0' + rgba[y].tobytes() for y in range(h))
    part = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, 'wb') as f: f.write(b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) + part(b'IDAT', zlib.compress(raw, 9)) + part(b'IEND', b''))


if __name__ == '__main__':
    out = np.zeros((HALF * 2, HALF * 2, 4), 'u1')
    for k, make in enumerate((sward, hay, bunch, herbs)):
        l, a = make(); y, x = k // 2 * HALF, k % 2 * HALF
        g = np.round(np.clip(l, 0, 1) * 255).astype('u1')
        out[y:y + HALF, x:x + HALF] = np.dstack([g, g, g, np.round(np.clip(a, 0, 1) * 255).astype('u1')])
        print(make.__name__, 'covers %.2f, light %.2f' % ((a >= 0.45).mean(), l[a > 0.5].mean()))
    png(sys.argv[1], out)
