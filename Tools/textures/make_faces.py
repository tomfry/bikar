#!/usr/bin/env python3
"""Draws Content/Base/textures/faces.png: the faces of the crowd's people (base:man, base:woman, base:child), drawn
here, nothing taken from anywhere else. Plain Python, nothing to install:

    python3 -I Tools/textures/make_faces.py [out.png]

512 x 512 px: four faces of 256 px, two across and two down. Every face is laid out the same way, so one picture fits
every head: Tools/models/people.py maps each head's eyes, nose, mouth and chin onto these places (`LAYOUT`), whatever
its shape. In a face's own square, u across (0 at its left, as you look at it) and v up (0 at its bottom):

    eyes 0.5 ± 0.135 across, 0.585 up      brows 0.66 to 0.69 up      nostrils 0.403 up
    mouth 0.273 up, 0.105 either side       chin 0.16 up               hairline about 0.86 up

About 4.4 of a face's units to the metre both ways (a face's square is 23 cm of a grown-up's head), so the features are
drawn at their true size.

The faces: 0 at rest, 1 smiling, 2 heavier brows and a shaved beard's shadow (the men's), 3 shouting, mouth open
(those cheering).

What a pixel says. Its colour multiplies the face's own (the copy's complexion), so one picture suits every skin: white
is the skin as it is, and the brows, lashes, lips and shading are darker shades laid over it. Where a pixel's alpha is
under 1 it is also a colour of its own (the whites of the eyes, the irises, teeth, an open mouth): the crowd's shader
(WorldShaders, `bkFace`) shows `2 * (1 - alpha)` of the pixel's own colour there, whatever the skin, so the whites of
an eye are white on every face. Alpha never goes under 0.5, so a textured material that cuts out under half (a map's
own use of the model) draws the whole face. Colours are worked in linear light and written as sRGB.
"""
import math
import os
import struct
import sys
import zlib

SIZE = 512
CELL = 256

# The layout every face keeps (and people.py maps each head onto), in a face's own u (across) and v (up).
LAYOUT = {"eye_u": 0.135, "eye_v": 0.585, "brow_v": 0.67, "nose_v": 0.403, "mouth_v": 0.273, "mouth_half": 0.105,
          "chin_v": 0.16, "hair_v": 0.86}


def smooth(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3 - 2 * t)


class Face:
    """One face's pixels: a multiplier for the skin (linear) and how much of its own colour each shows."""

    def __init__(self):
        self.rgb = [[1.0, 1.0, 1.0] for _ in range(CELL * CELL)]
        self.own = [0.0] * (CELL * CELL)
        self.px = 1.0 / CELL

    def _pixels(self, u0, u1, v0, v1):
        """The pixels whose centres are in a box of u and v, with their u and v."""
        x0, x1 = max(int(u0 * CELL) - 1, 0), min(int(u1 * CELL) + 2, CELL)
        y0, y1 = max(int((1 - v1) * CELL) - 1, 0), min(int((1 - v0) * CELL) + 2, CELL)
        for py in range(y0, y1):
            v = 1 - (py + 0.5) / CELL
            for px in range(x0, x1):
                yield py * CELL + px, (px + 0.5) / CELL, v

    def multiply(self, i, colour, k):
        """Darkens pixel i by `colour`, `k` of the way (0 to 1)."""
        if k <= 0:
            return
        c = self.rgb[i]
        for j in range(3):
            c[j] *= 1 - k + k * colour[j]

    def paint(self, i, colour, own, k):
        """Pixel i becomes `colour` of its own, `own` of it shown whatever the skin, `k` of the way."""
        if k <= 0:
            return
        c = self.rgb[i]
        for j in range(3):
            c[j] = c[j] * (1 - k) + colour[j] * k
        self.own[i] = self.own[i] * (1 - k) + own * k

    # Shapes, each with a soft edge `soft` wide (in the face's units; a pixel at least).

    def ellipse(self, cu, cv, ru, rv, colour, k=1.0, soft=None, own=None, angle=0.0):
        soft = max(soft or self.px, self.px)
        ca, sa = math.cos(angle), math.sin(angle)
        reach = max(ru, rv) + soft
        for i, u, v in self._pixels(cu - reach, cu + reach, cv - reach, cv + reach):
            du, dv = u - cu, v - cv
            x, y = du * ca + dv * sa, -du * sa + dv * ca
            d = math.sqrt((x / ru) ** 2 + (y / rv) ** 2)
            # Distance outside the edge, roughly in the face's units.
            out = (d - 1) * min(ru, rv)
            cover = 1 - smooth(-soft / 2, soft / 2, out)
            if own is None:
                self.multiply(i, colour, k * cover)
            else:
                self.paint(i, colour, own, k * cover)

    def stroke(self, points, widths, colour, k=1.0, soft=None, own=None):
        """A line through `points` (u, v), `widths` thick at each (tapering between them)."""
        soft = max(soft or self.px, self.px)
        segs = list(zip(points, points[1:], widths, widths[1:]))
        lo_u = min(p[0] for p in points) - max(widths) - soft
        hi_u = max(p[0] for p in points) + max(widths) + soft
        lo_v = min(p[1] for p in points) - max(widths) - soft
        hi_v = max(p[1] for p in points) + max(widths) + soft
        for i, u, v in self._pixels(lo_u, hi_u, lo_v, hi_v):
            best = 1e9
            for (a, b, wa, wb) in segs:
                ax, ay, bx, by = a[0], a[1], b[0], b[1]
                dx, dy = bx - ax, by - ay
                t = max(0.0, min(1.0, ((u - ax) * dx + (v - ay) * dy) / max(dx * dx + dy * dy, 1e-12)))
                ex, ey = ax + dx * t - u, ay + dy * t - v
                d = math.sqrt(ex * ex + ey * ey) - (wa + (wb - wa) * t) / 2
                best = min(best, d)
            cover = 1 - smooth(-soft / 2, soft / 2, best)
            if own is None:
                self.multiply(i, colour, k * cover)
            else:
                self.paint(i, colour, own, k * cover)

    def region(self, u0, u1, v0, v1, inside, colour, k=1.0, own=None, ss=3):
        """Fills where `inside(u, v)` holds, `ss` x `ss` samples a pixel for its edge."""
        for i, u, v in self._pixels(u0, u1, v0, v1):
            hits = 0
            for a in range(ss):
                for b in range(ss):
                    if inside(u + ((a + 0.5) / ss - 0.5) * self.px, v + ((b + 0.5) / ss - 0.5) * self.px):
                        hits += 1
            cover = hits / (ss * ss)
            if own is None:
                self.multiply(i, colour, k * cover)
            else:
                self.paint(i, colour, own, k * cover)


def curve(f, u0, u1, n=12):
    return [(u0 + (u1 - u0) * j / n, f(u0 + (u1 - u0) * j / n)) for j in range(n + 1)]


# Drawn a tone bolder than life, as stage make-up is: from the road a face is forty pixels, where a fine line is gone and the
# whites of the eyes are all that's left of them.
SOCKET = (0.66, 0.55, 0.52)
LASH = (0.035, 0.026, 0.026)
SCLERA = (0.42, 0.40, 0.37)
IRIS = (0.050, 0.030, 0.020)
PUPIL = (0.015, 0.012, 0.012)
BROW = (0.055, 0.035, 0.03)
LIP = (0.56, 0.27, 0.26)
LIP_LOW = (0.70, 0.37, 0.35)
MOUTH = (0.10, 0.035, 0.035)
CHEEK = (1.0, 0.80, 0.76)
SHADE = (0.60, 0.48, 0.45)


def eyes(f, narrow=1.0, heavy=1.0):
    for s in (-1, 1):
        cu, cv = 0.5 + s * LAYOUT["eye_u"], LAYOUT["eye_v"]
        # The socket: a soft shade round the eye, deepest at the inner corner.
        f.ellipse(cu, cv + 0.008, 0.105, 0.058, SOCKET, k=0.55, soft=0.07)
        f.ellipse(cu - s * 0.05, cv + 0.004, 0.03, 0.03, SHADE, k=0.35, soft=0.035)
        w, top, bot = 0.072, 0.036 * narrow, 0.022 * narrow

        def upper(u, cu=cu, s=s):
            x = (u - cu) / w
            # Fuller towards the inner corner, the outer corner a little lifted.
            return cv + top * max(1 - x * x, 0) ** 0.75 + 0.004 * s * x

        def lower(u, cu=cu, s=s):
            x = (u - cu) / w
            return cv - bot * max(1 - x * x, 0) ** 0.9 + 0.002 * s * x

        def inside(u, v, cu=cu):
            return abs(u - cu) < w and lower(u) < v < upper(u)

        f.region(cu - w, cu + w, cv - bot - 0.01, cv + top + 0.01, inside, SCLERA, own=0.85)
        # The iris and pupil, inside the opening.
        ic, iv = cu - s * 0.003, cv + 0.001

        def iris(u, v):
            return inside(u, v) and (u - ic) ** 2 + (v - iv) ** 2 < 0.040 ** 2

        def pupil(u, v):
            return inside(u, v) and (u - ic) ** 2 + (v - iv) ** 2 < 0.015 ** 2

        f.region(ic - 0.04, ic + 0.04, iv - 0.04, iv + 0.04, iris, IRIS, own=0.95)
        f.region(ic - 0.018, ic + 0.018, iv - 0.018, iv + 0.018, pupil, PUPIL, own=1.0)
        # The sky in it.
        f.ellipse(ic - 0.008, iv + 0.009, 0.0055, 0.0055, (0.75, 0.76, 0.78), k=0.9, own=0.9)
        # The upper lid's line and lashes, thicker at the outer corner and flicking past it; the crease above; the
        # lower lid.
        lid = curve(upper, cu - w * 0.95, cu + w * 0.95)
        widths = [(0.0140 + 0.0090 * max(0.0, s * (p[0] - cu) / w + 0.2)) * heavy for p in lid]
        if s < 0:
            lid, widths = lid[::-1], widths[::-1]
        f.stroke(lid, widths, LASH, k=0.95)
        outer = (cu + s * w * 0.95, upper(cu + s * w * 0.95))
        f.stroke([outer, (outer[0] + s * 0.014, outer[1] + 0.006)], [0.010 * heavy, 0.003], LASH, k=0.8)
        crease = [(u, v + 0.022 + 0.004 * (1 - ((u - cu) / w) ** 2)) for u, v in curve(upper, cu - w * 0.85, cu + w * 0.9)]
        f.stroke(crease, [0.005] * len(crease), SHADE, k=0.6, soft=0.01)
        f.stroke(curve(lower, cu - w * 0.85, cu + w * 0.9), [0.0045] * 13, SOCKET, k=0.55)


def brows(f, heavy=1.0, lift=0.0):
    for s in (-1, 1):
        e = LAYOUT["eye_u"]
        pts = [(0.5 + s * e * 0.50, 0.672 + lift), (0.5 + s * e * 0.80, 0.688 + lift), (0.5 + s * e * 1.15, 0.696 + lift * 1.3),
               (0.5 + s * e * 1.5, 0.682 + lift), (0.5 + s * e * 1.72, 0.664 + lift * 0.6)]
        widths = [0.024 * heavy, 0.029 * heavy, 0.023 * heavy, 0.015 * heavy, 0.006]
        f.stroke(pts, widths, BROW, k=0.90, soft=0.012)


def nose(f):
    nv = LAYOUT["nose_v"]
    f.ellipse(0.5, nv - 0.008, 0.070, 0.024, SHADE, k=0.9, soft=0.025)
    for s in (-1, 1):
        f.ellipse(0.5 + s * 0.03, nv, 0.016, 0.0085, (0.35, 0.24, 0.22), k=0.85, soft=0.006, angle=s * 0.35)
        # The sides of the nose, faintly.
        f.stroke([(0.5 + s * 0.04, nv + 0.15), (0.5 + s * 0.047, nv + 0.06), (0.5 + s * 0.055, nv + 0.02)], [0.012, 0.016, 0.012],
                 SHADE, k=0.75, soft=0.02)


def cheeks(f, smile=False):
    m = LAYOUT["mouth_half"]
    for s in (-1, 1):
        f.ellipse(0.5 + s * 0.2, 0.43 + (0.015 if smile else 0), 0.085, 0.065, CHEEK, k=0.8, soft=0.06)
        if smile:
            # The lines from the nose to the corners of the mouth.
            f.stroke([(0.5 + s * 0.06, 0.41), (0.5 + s * (m + 0.01), 0.34), (0.5 + s * (m + 0.03), LAYOUT["mouth_v"] - 0.01)],
                     [0.006, 0.009, 0.005], SHADE, k=0.75, soft=0.012)


def mouth(f, kind):
    mv, half = LAYOUT["mouth_v"], LAYOUT["mouth_half"]
    # A soft shade under the lower lip, and over the chin.
    f.ellipse(0.5, mv - 0.062, 0.06, 0.020, SHADE, k=0.85, soft=0.02)
    if kind == "open":
        ru, rv = 0.075, 0.058
        cv = mv - 0.012

        def inner(u, v):
            return ((u - 0.5) / ru) ** 2 + ((v - cv) / rv) ** 2 < 1

        def teeth(u, v):
            return inner(u, v) and v > cv + rv * 0.45

        def tongue(u, v):
            return inner(u, v) and ((u - 0.5) / (ru * 0.7)) ** 2 + ((v - (cv - rv * 0.75)) / (rv * 0.5)) ** 2 < 1

        f.ellipse(0.5, cv, ru + 0.016, rv + 0.014, LIP, k=0.9, soft=0.008)
        f.region(0.5 - ru, 0.5 + ru, cv - rv, cv + rv, inner, (0.08, 0.025, 0.025), own=0.9)
        f.region(0.5 - ru, 0.5 + ru, cv, cv + rv, teeth, (0.78, 0.76, 0.70), own=0.75)
        f.region(0.5 - ru, 0.5 + ru, cv - rv, cv, tongue, (0.45, 0.12, 0.12), own=0.8)
        return
    curl = 0.028 if kind == "smile" else 0.009
    width = half * (1.1 if kind == "smile" else 1.0)

    def line(u):
        x = (u - 0.5) / width
        return mv + curl * x * x

    def top(u):
        x = (u - 0.5) / width
        # The upper lip, with its bow.
        return line(u) + 0.022 * max(1 - x * x, 0) ** 0.7 - 0.006 * math.exp(-(x / 0.18) ** 2) + 0.004 * math.exp(-((abs(x) - 0.3) / 0.15) ** 2)

    def bottom(u):
        x = (u - 0.5) / (width * 0.92)
        return line(u) - 0.03 * max(1 - x * x, 0) ** 0.8

    f.region(0.5 - width, 0.5 + width, mv - 0.04, mv + 0.04, lambda u, v: line(u) <= v <= top(u), LIP, k=0.95)
    f.region(0.5 - width, 0.5 + width, mv - 0.05, mv + 0.01, lambda u, v: bottom(u) <= v < line(u), LIP_LOW, k=0.9)
    pts = curve(line, 0.5 - width * 1.02, 0.5 + width * 1.02, 16)
    f.stroke(pts, [0.007] + [0.0130] * 15 + [0.007], MOUTH, k=0.9)
    for s in (-1, 1):
        f.ellipse(0.5 + s * width * 1.03, line(0.5 + s * width) + 0.002, 0.008, 0.006, SHADE, k=0.7, soft=0.006)


def shape(f):
    """The face's own shape: a little darker under the cheekbones and down the temples."""
    for s in (-1, 1):
        f.ellipse(0.5 + s * 0.265, 0.36, 0.055, 0.11, SHADE, k=0.55, soft=0.09, angle=-s * 0.45)
        f.ellipse(0.5 + s * 0.30, 0.66, 0.05, 0.12, SHADE, k=0.40, soft=0.09)


def stubble(f):
    """A shaved beard's shadow: the upper lip, chin and jaw, faint and speckled, clear of the lips."""
    rnd = 12345

    def speck():
        nonlocal rnd
        rnd = (rnd * 1103515245 + 12345) & 0x7FFFFFFF
        return rnd / 0x7FFFFFFF

    mv, chin = LAYOUT["mouth_v"], LAYOUT["chin_v"]
    for i, u, v in f._pixels(0.22, 0.78, chin - 0.02, 0.39):
        x = (u - 0.5) / 0.26
        # The jaw's edge, the cheeks' line, and clear of the lips.
        jaw = x * x + ((v - 0.27) / 0.17) ** 2
        if jaw > 1.0:
            continue
        upper = 0.38 - 0.08 * abs(x) ** 1.5
        k = smooth(upper + 0.01, upper - 0.03, v) * (1 - smooth(0.7, 1.0, jaw)) * smooth(chin - 0.01, chin + 0.03, v)
        lips = ((u - 0.5) / 0.1) ** 2 + ((v - mv + 0.004) / 0.042) ** 2
        k *= smooth(0.9, 1.3, lips)
        k *= 0.6 + 0.4 * speck()
        f.multiply(i, (0.52, 0.50, 0.51), 0.80 * k)


def face(kind):
    f = Face()
    shape(f)
    eyes(f, narrow=0.92 if kind == "heavy" else 1.0, heavy=1.15 if kind == "heavy" else 1.0)
    brows(f, heavy=1.35 if kind == "heavy" else 1.0, lift=0.01 if kind == "open" else 0.0)
    nose(f)
    cheeks(f, smile=kind in ("smile", "open"))
    if kind == "heavy":
        stubble(f)
    mouth(f, "open" if kind == "open" else "smile" if kind == "smile" else "rest")
    return f


def srgb(x):
    x = min(max(x, 0.0), 1.0)
    return 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055


def write_png(path, rows):
    """`rows`: SIZE rows of SIZE RGBA pixels, each 0 to 255."""
    raw = b"".join(b"\x00" + bytes(r) for r in rows)

    def chunk(kind, body):
        c = kind + body
        return struct.pack(">I", len(body)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as fh:
        fh.write(png)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "Content", "Base", "textures", "faces.png")
    faces = [face(k) for k in ("rest", "smile", "heavy", "open")]
    rows = [bytearray(SIZE * 4) for _ in range(SIZE)]
    for n, f in enumerate(faces):
        ox, oy = (n % 2) * CELL, (n // 2) * CELL
        for py in range(CELL):
            row = rows[oy + py]
            for px in range(CELL):
                i = py * CELL + px
                c, own = f.rgb[i], min(max(f.own[i], 0.0), 1.0)
                at = (ox + px) * 4
                row[at:at + 4] = bytes((round(srgb(c[0]) * 255), round(srgb(c[1]) * 255), round(srgb(c[2]) * 255),
                                        round((1 - own / 2) * 255)))
    write_png(out, rows)
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
