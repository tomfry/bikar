#!/usr/bin/env python3
"""Draws Bikar's jersey designs: the pictures in ../jerseys/ and jerseys.json, the kit's catalogue.

    cd Bikar/Resources/Kit && python3 tools/make_jerseys.py

Plain Python 3, no packages to install, so anyone can add a kit: write a function that draws it (see the designs
below), add it to DESIGNS with its name and what unlocks it, and run this. The app reads only the files it writes
(AGENTS.md, "Jerseys", is their specification; maps' skins use the same pictures).

A design is up to two pictures, 512 px square, wrapped round the rider's jersey:

- `<id>-tint.png`, the cloth. Its red is the rider's jersey colour, its green their trim colour, its blue white, and
  whatever's left is black. They mix: (255, 0, 0) is the jersey colour, (0, 255, 0) the trim, (0, 0, 255) white,
  (0, 0, 0) black, (150, 0, 0) a darker shade of the jersey colour, (128, 127, 0) half and half.
- `<id>.png`, the art drawn over the cloth: logos, numbers and panels in colours of their own. Where it's opaque it
  shows as drawn, where it's clear the cloth shows, and edges blend.

A design with no tint is all jersey colour under its art; one with neither is the plain jersey.

Across the picture is round the body: x = 0 is the middle of the chest, 128 the rider's left side, 256 the middle of
the back, 384 the right side, and 512 the chest again (whatever runs off one edge comes back on the other). Down the
picture is down the jersey: the collar at the top, the hem at y = 353, and nothing below it is seen. Each sleeve takes
the rows from y = 61 to 140 all the way round the arm: the same rows as the shoulders, so a band there is on both.
The rider leans over the bike, so the back (x = 256) is what riders behind see most.

Every name and logo here is made up for Bikar: no real brand's name, logo or look.
"""

import json
import math
import os
import random
import struct
import zlib

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(KIT, "jerseys")

N = 512          # the pictures' size
S = 2            # drawn at twice the size, then halved: smooth edges
W = N * S

CHEST, LEFT, BACK, RIGHT = 0, 128, 256, 384
HEM = 353
SLEEVE = (61, 140)

# Inks for the cloth (the tint's channels).
JERSEY = (255, 0, 0)
TRIM = (0, 255, 0)
WHITE = (0, 0, 255)
BLACK = (0, 0, 0)


def ink(jersey=0.0, trim=0.0, white=0.0):
    """A mix of the inks (each 0-1, together at most 1; the rest is black)."""
    return (round(255 * jersey), round(255 * trim), round(255 * white))


def hexc(h):
    """An art colour, opaque."""
    return ((h >> 16) & 255, (h >> 8) & 255, h & 255, 255)


# MARK: Drawing

class Layer:
    """One picture being drawn, at twice its size. Coordinates are the picture's (0-512); x wraps round the body."""

    def __init__(self, channels, fill):
        self.ch = channels
        self.buf = bytearray(bytes(fill) * (W * W))

    def span(self, y, x0, x1, c):
        """Pixels x0 to x1 (exclusive) of row y, at the drawing's size, wrapping."""
        if y < 0 or y >= W or x1 <= x0:
            return
        c = bytes(c[: self.ch])
        n = min(x1 - x0, W)
        x0 %= W
        row = y * W * self.ch
        first = min(n, W - x0)
        self.buf[row + x0 * self.ch: row + (x0 + first) * self.ch] = c * first
        if n > first:
            self.buf[row: row + (n - first) * self.ch] = c * (n - first)

    def rect(self, x, y, w, h, c):
        y0, y1 = round(y * S), round((y + h) * S)
        x0, x1 = round(x * S), round((x + w) * S)
        for yy in range(max(y0, 0), min(y1, W)):
            self.span(yy, x0, x1, c)

    def band(self, y0, y1, c):
        """All the way round, from y0 to y1."""
        self.rect(0, y0, N, y1 - y0, c)

    def poly(self, pts, c):
        """A filled polygon (even-odd)."""
        p = [(x * S, y * S) for x, y in pts]
        ys = [q[1] for q in p]
        edges = list(zip(p, p[1:] + p[:1]))
        for yy in range(max(0, math.floor(min(ys))), min(W, math.ceil(max(ys)))):
            yc = yy + 0.5
            xs = sorted(ax + (yc - ay) * (bx - ax) / (by - ay) for (ax, ay), (bx, by) in edges
                        if (ay <= yc < by) or (by <= yc < ay))
            for i in range(0, len(xs) - 1, 2):
                self.span(yy, math.ceil(xs[i] - 0.5), math.ceil(xs[i + 1] - 0.5), c)

    def ellipse(self, cx, cy, rx, ry, c):
        cx, cy, rx, ry = cx * S, cy * S, rx * S, ry * S
        for yy in range(max(0, int(cy - ry)), min(W, int(cy + ry) + 2)):
            dy = (yy + 0.5 - cy) / ry
            if abs(dy) >= 1:
                continue
            dx = rx * math.sqrt(1 - dy * dy)
            self.span(yy, math.ceil(cx - dx - 0.5), math.ceil(cx + dx - 0.5), c)

    def circle(self, cx, cy, r, c):
        self.ellipse(cx, cy, r, r, c)

    def ring(self, cx, cy, r0, r1, c, top_only=False):
        """An annulus between radii r0 and r1 (its top half only, if asked)."""
        a, b = cx * S, cy * S
        for yy in range(max(0, int(b - r1 * S)), min(W, int(b + r1 * S) + 2)):
            dy = yy + 0.5 - b
            if top_only and dy > 0:
                continue
            if abs(dy) >= r1 * S:
                continue
            o = math.sqrt((r1 * S) ** 2 - dy * dy)
            if abs(dy) < r0 * S:
                i = math.sqrt((r0 * S) ** 2 - dy * dy)
                self.span(yy, math.ceil(a - o - 0.5), math.ceil(a - i - 0.5), c)
                self.span(yy, math.ceil(a + i - 0.5), math.ceil(a + o - 0.5), c)
            else:
                self.span(yy, math.ceil(a - o - 0.5), math.ceil(a + o - 0.5), c)

    def line(self, x0, y0, x1, y1, w, c):
        dx, dy = x1 - x0, y1 - y0
        n = math.hypot(dx, dy) or 1
        ox, oy = -dy / n * w / 2, dx / n * w / 2
        self.poly([(x0 + ox, y0 + oy), (x1 + ox, y1 + oy), (x1 - ox, y1 - oy), (x0 - ox, y0 - oy)], c)

    def polyline(self, pts, w, c, round_joins=True):
        for a, b in zip(pts, pts[1:]):
            self.line(a[0], a[1], b[0], b[1], w, c)
        if round_joins:
            for p in pts:
                self.circle(p[0], p[1], w / 2, c)

    def rounded(self, cx, cy, w, h, r, c):
        """A rectangle with rounded corners, centred."""
        x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
        pts = []
        for (ax, ay, start) in ((x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)):
            for k in range(7):
                t = math.radians(start + k * 15)
                pts.append((ax + r * math.cos(t), ay + r * math.sin(t)))
        self.poly(pts, c)

    def star(self, cx, cy, r_out, r_in, c, points=5, turn=-90):
        pts = []
        for k in range(points * 2):
            r = r_out if k % 2 == 0 else r_in
            t = math.radians(turn + k * 180 / points)
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
        self.poly(pts, c)

    def gear(self, cx, cy, r, teeth, c, depth=None, hole=None, hole_c=None):
        """A chainring: `teeth` square teeth round a disc, and a hole in its middle (in `hole_c`)."""
        depth = depth or r * 0.22
        pts = []
        for k in range(teeth * 4):
            t = math.radians(k * 90 / teeth)
            rr = r if (k % 4) in (1, 2) else r - depth
            pts.append((cx + rr * math.cos(t), cy + rr * math.sin(t)))
        self.poly(pts, c)
        if hole:
            self.circle(cx, cy, hole, hole_c)

    def text(self, s, cx, cy, size, c, gap=1):
        """Block capitals `size` tall (the font's 7 rows), centred on (cx, cy)."""
        px = size / 7
        x = cx - text_width(s, size, gap) / 2
        y = cy - size / 2
        for ch in s:
            for r, row in enumerate(FONT[ch]):
                for col, bit in enumerate(row):
                    if bit == "#":
                        self.rect(x + col * px, y + r * px, px, px, c)
            x += (5 + gap) * px

    def shadowed(self, s, cx, cy, size, c, shadow=(16, 16, 20, 255), off=None):
        off = off if off is not None else max(1.0, size / 14)
        self.text(s, cx + off, cy + off, size, shadow)
        self.text(s, cx, cy, size, c)

    def halved(self):
        """The picture at its own size: each pixel the mean of four (art: over its opaque ones)."""
        out = bytearray(N * N * self.ch)
        ch, stride = self.ch, W * self.ch
        for y in range(N):
            r0 = self.buf[(2 * y) * stride: (2 * y + 1) * stride]
            r1 = self.buf[(2 * y + 1) * stride: (2 * y + 2) * stride]
            row = bytearray(N * ch)
            if ch == 3:
                for k in range(3):
                    row[k::3] = bytes((a + b + c + d + 2) >> 2 for a, b, c, d in
                                      zip(r0[k::6], r0[k + 3::6], r1[k::6], r1[k + 3::6]))
            else:
                alphas = [a + b + c + d for a, b, c, d in zip(r0[3::8], r0[7::8], r1[3::8], r1[7::8])]
                row[3::4] = bytes((s + 2) >> 2 for s in alphas)
                # The art is opaque or clear at the drawing's size: colour is the mean of the opaque pixels.
                for k in range(3):
                    row[k::4] = bytes(
                        0 if s == 0 else min(255, (a * aa + b * ab + c * ac + d * ad + s // 2) // s)
                        for a, b, c, d, aa, ab, ac, ad, s in
                        zip(r0[k::8], r0[k + 4::8], r1[k::8], r1[k + 4::8], r0[3::8], r0[7::8], r1[3::8], r1[7::8], alphas))
            out[y * N * ch: (y + 1) * N * ch] = row
        return out

    def is_blank(self, fill):
        return self.buf == bytearray(bytes(fill) * (W * W))


def text_width(s, size, gap=1):
    return (len(s) * (5 + gap) - gap) * size / 7


def write_png(path, data, channels):
    raw = b"".join(b"\x00" + bytes(data[y * N * channels: (y + 1) * N * channels]) for y in range(N))

    def chunk(kind, body):
        c = kind + body
        return struct.pack(">I", len(body)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2 if channels == 3 else 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


# MARK: The font (5 x 7 block capitals, drawn for Bikar)

FONT = {
    "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
    "C": [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."],
    "D": ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."],
    "E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
    "F": ["#####", "#....", "#....", "####.", "#....", "#....", "#...."],
    "G": [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####"],
    "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "I": [".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "J": ["..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."],
    "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
    "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
    "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"],
    "N": ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"],
    "O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
    "Q": [".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"],
    "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
    "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
    "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
    "U": ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "V": ["#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."],
    "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "#.#.#", ".#.#."],
    "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
    "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
    "Z": ["#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
    "0": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
    "3": ["####.", "....#", "....#", ".###.", "....#", "....#", "####."],
    "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
    "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
    "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."],
    "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
    "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
    "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."],
    "&": [".##..", "#..#.", "#.#..", ".#...", "#.#.#", "#..#.", ".##.#"],
    "-": [".....", ".....", ".....", "#####", ".....", ".....", "....."],
    ".": [".....", ".....", ".....", ".....", ".....", ".##..", ".##.."],
    " ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
}


# MARK: Shapes the designs share

def helix(t, y, amp, half, c, phase=0.0):
    """A band that goes once round the body, rising and falling `amp` either side of y: a sash."""
    pts_top, pts_bot = [], []
    for k in range(65):
        x = k * N / 64
        yc = y + amp * math.sin(2 * math.pi * x / N + phase)
        pts_top.append((x, yc - half))
        pts_bot.append((x, yc + half))
    t.poly(pts_top + pts_bot[::-1], c)


def both_sides(f):
    """Draws `f(x)` on the chest and on the back."""
    f(CHEST)
    f(BACK)


def quad(p0, p1, p2, steps=10):
    return [((1 - s) ** 2 * p0[0] + 2 * (1 - s) * s * p1[0] + s * s * p2[0],
             (1 - s) ** 2 * p0[1] + 2 * (1 - s) * s * p1[1] + s * s * p2[1]) for s in (k / steps for k in range(1, steps + 1))]


def leaf(layer, cx, cy, length, width, angle, c):
    """A pointed leaf (a laurel's), along `angle` degrees."""
    a = math.radians(angle)
    ux, uy, vx, vy = math.cos(a), math.sin(a), -math.sin(a), math.cos(a)
    pts = []
    for k in range(13):
        s = k / 12
        w = width / 2 * math.sin(math.pi * s)
        pts.append((cx + ux * (s - 0.5) * length + vx * w, cy + uy * (s - 0.5) * length + vy * w))
    for k in range(11, 0, -1):
        s = k / 12
        w = width / 2 * math.sin(math.pi * s)
        pts.append((cx + ux * (s - 0.5) * length - vx * w, cy + uy * (s - 0.5) * length - vy * w))
    layer.poly(pts, c)


def laurel(a, cx, cy, r, c, edge):
    """A laurel wreath: two branches of leaves, open at the top."""
    for side in (-1, 1):
        for k in range(8):
            t = math.radians(90 + side * (25 + k * 17))
            x, y = cx + r * math.cos(t), cy + r * math.sin(t)
            ang = math.degrees(t) + side * 90 + side * 25
            leaf(a, x + 0.8, y + 0.8, r * 0.42, r * 0.17, ang, edge)
            leaf(a, x, y, r * 0.4, r * 0.15, ang, c)


def badge_text(a, lines, cx, cy, panel, colors, w, pad=6, r=8):
    """A panel in its own colour with lines of text on it: [(text, size)], each in its colour."""
    h = sum(s for _, s in lines) + pad * (len(lines) + 1)
    a.rounded(cx, cy, w, h, r, panel)
    y = cy - h / 2 + pad
    for (s, size), c in zip(lines, colors):
        a.text(s, cx, y + size / 2, size, c)
        y += size + pad


# MARK: The classic patterns (drawn at twice the size)

def d_stripes(t, a):
    for k in range(3):
        t.rect(0, 192 + k * 48, N, 20, ink(0.1, 0.9))


def d_chevrons(t, a):
    for k in range(3):
        y = 140 + k * 80
        t.polyline([(0, y + 60), (128, y), (256, y + 60), (384, y), (512, y + 60)], 24, TRIM, round_joins=False)


def d_checker(t, a):
    for row in range(8):
        for col in range(8):
            if (row + col) % 2 == 0:
                t.rect(col * 64, row * 64, 64, 64, ink(0.15, 0.85))


def d_flames(t, a):
    for colour, base, lift, div, shift in ((0xFFE45E, 120, 100, 74, 0), (0xFF8A3D, 60, 60, 46, 1)):
        pts = [(0, 512)]
        x = 0
        while x <= 512:
            pts += quad((x, 512), (x + 32, 512 - base - lift * abs(math.sin(x / div + shift))), (x + 64, 512), 8)
            x += 64
        a.poly(pts, hexc(colour))


def d_lightning(t, a):
    for k in range(2):
        x0 = (40 + k * 128) * 2
        bolt = [(30, 40), (0, 130), (28, 125), (8, 220), (60, 110), (32, 115)]
        t.poly([(x0 + bx * 2, by * 2) for bx, by in bolt], TRIM)


# MARK: The jerseys won on the road (worn over your kit while you hold them)

# Bikar's own neon (the app's Theme): the world champion's jersey and the champions' cuffs are drawn in these, never in
# the UCI's rainbow bands.
NEON_NIGHT, NEON_MAGENTA, NEON_VIOLET, NEON_CYAN, NEON_YELLOW = 0x160B33, 0xFF2E88, 0x8B5CFF, 0x22E4FF, 0xFFE45E


def mix_hex(p, q, f):
    """Two colours (0xRRGGBB) mixed, f of the way from p to q, as an opaque art colour."""
    return tuple(round(((p >> s) & 255) + (((q >> s) & 255) - ((p >> s) & 255)) * f) for s in (16, 8, 0)) + (255,)


def neon_gradient(f):
    """The Theme's neon gradient, magenta to violet to cyan, f from 0 to 1."""
    return mix_hex(NEON_MAGENTA, NEON_VIOLET, f * 2) if f < 0.5 else mix_hex(NEON_VIOLET, NEON_CYAN, f * 2 - 1)


def d_neon(t, a):
    """The world champion's: a night-violet jersey with a big chevron down the back and the chest in a glowing band of
    the Theme's neon gradient (magenta outside, violet, cyan inside), yellow piping inside it and a cyan line at the
    hem. A dark ground and one diagonal band, so it reads at a glance in a bunch, and is nothing like five horizontal
    bands on white."""
    a.rect(0, 0, N, N, hexc(NEON_NIGHT))
    band, glow = 46, 12

    def vee(x, top, apex, half):
        def stroke(d, c, w=3):
            a.polyline([(x - half, top + d), (x, apex + d), (x + half, top + d)], w, c, round_joins=False)
        # A soft glow either side, fading into the night.
        for k in range(glow, 0, -2):
            stroke(-k, mix_hex(NEON_NIGHT, NEON_MAGENTA, 0.55 * (1 - k / glow)))
            stroke(band + k, mix_hex(NEON_NIGHT, NEON_CYAN, 0.55 * (1 - k / glow)))
        for d in range(0, band + 1, 2):
            stroke(d, neon_gradient(d / band))
        stroke(band + 9, hexc(NEON_YELLOW), 4)

    vee(BACK, 34, 238, 128)
    vee(CHEST, 34, 238, 128)
    a.rect(0, 338, N, 6, hexc(NEON_CYAN))


def d_polka(t, a):
    t.band(0, N, WHITE)
    for row in range(6):
        for col in range(6):
            a.circle(col * 84 + (16 if row % 2 == 0 else 58) + 24, row * 84 + 16 + 24, 24, hexc(0xE0203A))


def d_green(t, a):
    a.rect(0, 0, N, N, hexc(0x1DB954))


# MARK: Designs by level

def d_sash(t, a):
    """A broad sash with stripes running off under it like the slats of a setting sun, over deeper panels at the sides, a dark
    yoke and a hem of dots. All of it passes under the arms: a sleeve goes round its own arm, so what crossed onto one there
    smeared."""
    deep, deeper = ink(jersey=0.76), ink(jersey=0.50)
    t.rect(0, 0, N, N, JERSEY)
    for x in (LEFT, RIGHT):
        t.poly([(x - 20, 140), (x + 20, 140), (x + 46, N), (x - 46, N)], deep)
    # The dots, larger towards the hem.
    for row in range(4):
        for col in range(16):
            t.circle(col * 32 + 16 * (row % 2), 280 + row * 21, 3 + row * 2.4, deep)
    helix(t, 246, 66, 38, WHITE)
    helix(t, 246, 66, 32, TRIM)
    for down, half in ((56, 9), (80, 6.5), (100, 4)):
        helix(t, 246 + down, 66, half, TRIM)
    # The yoke over the shoulders, a line under it, and the sleeves' two hoops.
    t.band(0, 24, deeper)
    t.band(24, 29, TRIM)


def d_halves(t, a):
    t.rect(BACK, 0, 256, N, TRIM)
    for x in (CHEST, BACK):
        t.rect(x - 4, 0, 8, N, WHITE)
    t.band(0, 26, TRIM)


def d_cadence_cola(t, a):
    t.band(0, 100, TRIM)
    t.band(100, 106, WHITE)
    # The pulse: a cadence trace round the body.
    pts = []
    for k in range(4):
        x = k * 128
        pts += [(x, 262), (x + 44, 262), (x + 52, 238), (x + 62, 290), (x + 70, 262)]
    pts.append((512, 262))
    t.polyline(pts, 7, WHITE)
    teal, gold = hexc(0x14837B), hexc(0xFFD23F)
    badge_text(a, [("CADENCE", 20), ("COLA", 14)], BACK, 180, teal, [hexc(0xFFFFFF), gold], 160)
    for x in (BACK - 96, BACK + 96):
        for dx, dy, r in ((0, 0, 6), (7, -9, 4), (-5, -15, 3)):
            a.circle(x + dx, 178 + dy, r, gold)
    badge_text(a, [("CADENCE", 10)], CHEST, 170, teal, [hexc(0xFFFFFF)], 76, pad=5, r=6)
    for x in (LEFT, RIGHT):
        a.text("CC", x, 212, 14, gold)


def d_harlequin(t, a):
    # Diamonds in the trim colour on every other place of a diamond tiling: the jersey colour fills the rest.
    w, h = 64, 96
    for row in range(-1, 5):
        for col in range(9):
            cx, cy = col * w, 30 + row * h
            t.poly([(cx, cy - h / 2), (cx + w / 2, cy), (cx, cy + h / 2), (cx - w / 2, cy)], TRIM)
            t.circle(cx + w / 2, cy, 3, WHITE)


def d_spokesmith_coffee(t, a):
    t.band(150, 215, TRIM)
    t.band(144, 150, WHITE)
    t.band(215, 221, WHITE)
    cream, brown = hexc(0xF3E6C8), hexc(0x5B3A22)

    def cup(x, y, s):
        a.circle(x, y, 44 * s, cream)
        a.gear(x, y, 32 * s, 12, brown, hole=24 * s, hole_c=cream)
        a.rounded(x - 2 * s, y + 3 * s, 22 * s, 18 * s, 4 * s, brown)
        a.ring(x + 10 * s, y + 3 * s, 3 * s, 6.5 * s, brown)
        for k in (-6, 0, 6):
            a.polyline([(x + k * s - 2 * s, y - 8 * s), (x + k * s + 2 * s, y - 12 * s), (x + k * s - 2 * s, y - 16 * s)],
                       2 * s, brown)

    cup(BACK, 182, 1)
    badge_text(a, [("SPOKESMITH", 17), ("COFFEE", 11)], BACK, 262, cream, [brown, brown], 176)
    cup(CHEST, 182, 0.6)


def d_granny_gear_ales(t, a):
    for x0 in (88, 344):
        t.rect(x0, 0, 80, HEM, TRIM)
        t.rect(x0 - 4, 0, 4, HEM, BLACK)
        t.rect(x0 + 80, 0, 4, HEM, BLACK)
    amber, dark = hexc(0xE8A33D), hexc(0x2B1B0E)
    a.ellipse(BACK, 205, 86, 56, dark)
    a.ellipse(BACK, 205, 81, 51, amber)
    a.gear(BACK, 182, 20, 14, dark, hole=11, hole_c=amber)
    a.text("GRANNY GEAR", BACK, 216, 13, dark)
    a.text("ALES", BACK, 235, 11, dark)
    a.text("GG", CHEST + 1.5, 181.5, 18, dark)
    a.text("GG", CHEST, 180, 18, amber)


def d_pixel(t, a):
    rng = random.Random(22)
    block = 16
    for row in range(int(HEM / block) + 1):
        y = row * block
        density = max(0.0, (y - 120) / (HEM - 120))
        for col in range(N // block):
            r = rng.random()
            if r < density * 0.85:
                t.rect(col * block, y, block, block, TRIM if rng.random() < 0.8 else WHITE)
    t.band(0, 16, TRIM)


def d_thunderhead_bikes(t, a):
    t.band(0, 96, TRIM)
    for k in range(13):
        t.circle(k * 42 + (12 if k % 2 else 0), 96, 24 if k % 2 else 18, TRIM)
    navy, yellow = hexc(0x1E2433), hexc(0xFFD23F)
    a.rect(0, 274, N, 32, navy)
    bolt = [(14, 0), (-12, 52), (2, 50), (-10, 100), (20, 36), (5, 38), (16, 0)]

    def draw_bolt(x, y, s, c):
        a.poly([(x + bx * s, y + by * s) for bx, by in bolt], c)

    draw_bolt(BACK + 2, 152, 1.0, navy)
    draw_bolt(BACK, 150, 1.0, yellow)
    a.text("THUNDERHEAD", BACK, 290, 18, hexc(0xFFFFFF))
    for x in (CHEST, LEFT - 16, RIGHT + 16):
        a.text("BIKES", x, 290, 12, yellow)
    draw_bolt(CHEST, 168, 0.5, yellow)


def d_puncture_pies(t, a):
    t.band(300, HEM, TRIM)
    for k in range(-4, 40):
        x = k * 28
        t.poly([(x, 300), (x + 8, 300), (x + 61, HEM), (x + 53, HEM)], JERSEY)
        t.poly([(x + 53, 300), (x + 61, 300), (x + 8, HEM), (x, HEM)], JERSEY)
    t.band(296, 300, WHITE)
    cream, red, gold, crust, steel = hexc(0xFFF3DC), hexc(0x8E2B2B), hexc(0xE0A040), hexc(0xB57A2A), hexc(0x9AA3AD)

    def pie(x, y, s):
        a.ellipse(x, y, 30 * s, 26 * s, gold)
        a.rect(x - 34 * s, y, 68 * s, 30 * s, cream)
        a.rounded(x, y + 4 * s, 66 * s, 10 * s, 4 * s, crust)
        for k in (-14, 0, 14):
            a.line(x + k * s - 3 * s, y - 16 * s, x + k * s + 3 * s, y - 8 * s, 3 * s, crust)
        a.line(x + 10 * s, y - 34 * s, x + 4 * s, y - 14 * s, 3 * s, steel)
        a.rounded(x + 10.5 * s, y - 35 * s, 12 * s, 4 * s, 2 * s, steel)

    a.rounded(BACK, 208, 184, 92, 10, cream)
    pie(BACK, 200, 1)
    a.text("PUNCTURE PIES", BACK, 236, 13, red)
    a.rounded(CHEST, 182, 70, 52, 8, cream)
    pie(CHEST, 188, 0.6)


def d_velora_tyres(t, a):
    t.band(225, 285, BLACK)
    for k in range(22):
        x = k * 24
        t.poly([(x, 225), (x + 10, 225), (x + 16, 237), (x + 6, 237)], TRIM)
        t.poly([(x + 6, 273), (x + 16, 273), (x + 10, 285), (x, 285)], TRIM)
    t.band(118, 128, BLACK)
    white, gold = hexc(0xFFFFFF), hexc(0xFFC93C)
    a.text("VELORA", BACK, 255, 24, white)
    a.text("TYRES", CHEST, 255, 14, white)
    for x in (LEFT, RIGHT):
        a.text("VELORA", x, 255, 12, gold)


def d_ridgeline(t, a):
    rng = random.Random(32)

    def peaks_(low, high, step, c, snow=None):
        pts = [(0, HEM + 10)]
        x = 0
        peaks = []
        while x <= N:
            y = rng.uniform(low, high)
            pts.append((x, y))
            peaks.append((x, y))
            x += step
            pts.append((x - step / 2, y + rng.uniform(25, 45)))
        pts.append((N, peaks[0][1]))
        pts.append((N, HEM + 10))
        t.poly(pts, c)
        if snow:
            for (px, py) in peaks:
                if py < snow:
                    t.poly([(px, py), (px + 10, py + 14), (px + 4, py + 11), (px, py + 17), (px - 4, py + 11), (px - 10, py + 14)], WHITE)

    peaks_(165, 215, 64, ink(0, 0.55), snow=190)
    peaks_(230, 270, 48, TRIM)
    t.band(0, 18, TRIM)


def d_derailleur_dairy(t, a):
    t.band(0, N, WHITE)
    rng = random.Random(35)
    for k in range(14):
        cx, cy = rng.uniform(0, N), rng.uniform(70, HEM - 10)
        r = rng.uniform(18, 34)
        pts = []
        for j in range(16):
            ang = 2 * math.pi * j / 16
            rr = r * rng.uniform(0.7, 1.15)
            pts.append((cx + rr * math.cos(ang) * 1.3, cy + rr * math.sin(ang)))
        t.poly(pts, JERSEY)
    t.band(0, 60, TRIM)
    navy, light = hexc(0x1D3557), hexc(0xA8DADC)
    badge_text(a, [("DERAILLEUR", 15), ("DAIRY", 12)], BACK, 256, navy, [hexc(0xFFFFFF), light], 168)
    a.rounded(BACK, 192, 22, 36, 6, navy)
    a.rounded(BACK, 192, 16, 30, 5, light)
    a.rect(BACK - 6, 172, 12, 6, navy)
    a.text("DD", CHEST, 180, 16, navy)


def d_synthwave(t, a):
    for y in range(0, HEM + 2, 2):
        f = min(1.0, max(0.0, (y - 40) / (HEM - 80)))
        t.rect(0, y, N, 2, ink(1 - f, f))
    for k, y in enumerate((282, 292, 305, 322, 344)):
        t.band(y, y + 2 + k * 0.5, WHITE)
    for k in range(33):
        x0 = k * 16
        t.line(x0, 282, BACK + (x0 - BACK) * 1.8 if abs(x0 - BACK) < 200 else x0, HEM, 2, WHITE)

    def sun(x, y, r):
        for row in range(int(-r), int(r)):
            yy = y + row
            if yy > y + r * 0.55:
                break
            f = (row + r) / (2 * r)
            gapped = row > r * 0.05 and (row // 6) % 2 == 1
            if gapped:
                continue
            dx = math.sqrt(max(0.0, r * r - row * row))
            c = tuple(round(p + (q - p) * f) for p, q in zip((0xFF, 0xD2, 0x3F), (0xFF, 0x2E, 0x88))) + (255,)
            a.rect(x - dx, yy, 2 * dx, 1, c)

    sun(BACK, 232, 46)
    sun(CHEST, 220, 24)


def d_top_tube_telecom(t, a):
    for x0 in (80, 336):
        for k in range(-2, 16):
            y = k * 28
            t.poly([(x0, y), (x0 + 96, y - 40), (x0 + 96, y - 28), (x0, y + 12)], TRIM)
    navy, yellow, white = hexc(0x14213D), hexc(0xFCA311), hexc(0xFFFFFF)

    def mast(x, y, s):
        for r in (8, 15, 22):
            a.ring(x, y, (r - 2.5) * s, r * s, white, top_only=True)
        a.circle(x, y, 3.5 * s, white)

    a.rounded(BACK, 210, 160, 90, 10, navy)
    mast(BACK, 196, 1)
    a.text("TOP TUBE", BACK, 221, 15, white)
    a.text("TELECOM", BACK, 241, 10, yellow)
    a.rounded(CHEST, 186, 60, 42, 8, navy)
    mast(CHEST, 194, 0.8)


def d_chamois_creamery(t, a):
    t.band(0, 120, TRIM)
    rng = random.Random(42)
    for k in range(17):
        x = k * 32 + rng.uniform(-4, 4)
        ry = rng.uniform(14, 40)
        t.ellipse(x, 120, 12, ry, TRIM)
        t.circle(x, 120 + ry - 8, 9, TRIM)
    tan, waffle, pink, cream, brown = (hexc(0xD9A066), hexc(0xB07A40), hexc(0xF4A6C0), hexc(0xFFF3DC), hexc(0x6B3E26))

    def cone(x, y, s):
        a.poly([(x - 18 * s, y), (x + 18 * s, y), (x, y + 52 * s)], tan)
        for k in (-1, 0, 1):
            a.line(x - 14 * s + k * 9 * s, y + 2 * s, x + 2 * s + k * 9 * s, y + 30 * s, 1.6 * s, waffle)
            a.line(x + 14 * s + k * 9 * s, y + 2 * s, x - 2 * s + k * 9 * s, y + 30 * s, 1.6 * s, waffle)
        a.circle(x, y - 10 * s, 21 * s, pink)
        a.circle(x - 7 * s, y - 17 * s, 5 * s, hexc(0xFDD5E3))

    cone(BACK, 196, 1)
    badge_text(a, [("CHAMOIS", 16), ("CREAMERY", 10)], BACK, 292, cream, [brown, brown], 140)
    cone(CHEST, 190, 0.6)


def d_wheelsucker_waffles(t, a):
    for y in range(262, HEM + 1, 24):
        t.band(y, y + 6, TRIM)
    for x in range(0, N, 24):
        t.rect(x, 262, 6, HEM - 262, TRIM)
    brown, gold, dark, syrup = hexc(0x6B3E1F), hexc(0xE8B04A), hexc(0xB9822E), hexc(0x7A3B10)
    a.rect(0, 204, N, 32, brown)
    a.text("WHEELSUCKER", BACK, 220, 17, hexc(0xFFFFFF))
    a.text("WAFFLES", CHEST, 220, 11, gold)
    for x in (LEFT - 20, RIGHT + 20):
        a.text("WAFFLES", x, 220, 9, gold)

    def waffle(x, y, s):
        a.poly([(x, y - 26 * s), (x + 26 * s, y), (x, y + 26 * s), (x - 26 * s, y)], gold)
        for k in (-2, -1, 0, 1, 2):
            a.line(x + k * 8 * s - 13 * s, y - k * 8 * s - 13 * s, x + k * 8 * s + 13 * s, y - k * 8 * s + 13 * s, 2.2 * s, dark)
            a.line(x + k * 8 * s + 13 * s, y + k * 8 * s - 13 * s, x + k * 8 * s - 13 * s, y + k * 8 * s + 13 * s, 2.2 * s, dark)
        a.ellipse(x, y - 14 * s, 10 * s, 6 * s, syrup)
        a.rect(x - 2 * s, y - 14 * s, 4 * s, 14 * s, syrup)
        a.circle(x, y, 2.5 * s, syrup)

    waffle(BACK, 168, 1)


def d_night_ride(t, a):
    for y in range(0, HEM + 2, 2):
        f = min(1.0, max(0.0, (y - 150) / (HEM - 150)))
        t.rect(0, y, N, 2, ink(1 - 0.6 * f))
    rng = random.Random(47)
    for k in range(90):
        x, y = rng.uniform(0, N), rng.uniform(10, HEM - 10)
        t.circle(x, y, rng.choice((1.2, 1.6, 2.2)), WHITE)
    for k in range(8):
        x, y = rng.uniform(0, N), rng.uniform(40, 300)
        t.rect(x - 0.8, y - 6, 1.6, 12, WHITE)
        t.rect(x - 6, y - 0.8, 12, 1.6, WHITE)
    # A constellation: a bicycle in the stars on the back.
    rear, front, seat, bars, crank = (BACK - 34, 262), (BACK + 34, 262), (BACK - 14, 222), (BACK + 22, 220), (BACK - 2, 262)
    for p, q in ((rear, crank), (crank, seat), (seat, rear), (seat, (BACK + 18, 228)), ((BACK + 18, 228), crank),
                 ((BACK + 18, 228), front), (bars, (BACK + 18, 228))):
        t.line(p[0], p[1], q[0], q[1], 1.6, WHITE)
    for c in (rear, front):
        for k in range(10):
            ang = 2 * math.pi * k / 10
            t.circle(c[0] + 20 * math.cos(ang), c[1] + 20 * math.sin(ang), 2.0, WHITE)
    for p in (rear, front, seat, bars, crank):
        t.circle(p[0], p[1], 3.2, WHITE)
    moon = hexc(0xF6E7A1)
    pts = [(BACK + 52 + 20 * math.cos(math.radians(d)), 150 + 20 * math.sin(math.radians(d))) for d in range(-110, 111, 10)]
    pts += [(BACK + 44 + 16 * math.cos(math.radians(d)), 150 + 18 * math.sin(math.radians(d))) for d in range(100, -101, -10)]
    a.poly(pts, moon)


def d_immortal(t, a):
    t.band(0, 40, TRIM)
    gold, dark = hexc(0xD4AF37), hexc(0x7A5C10)
    laurel(a, BACK, 205, 62, gold, dark)
    a.shadowed("50", BACK, 205, 34, gold, shadow=dark)
    for y, h in ((322, 8), (334, 3)):
        a.rect(0, y, N, h, gold)
    a.rect(0, 128, N, 4, gold)
    a.star(CHEST, 190, 14, 6, gold)


# MARK: Designs earned by feats

def d_centurion(t, a):
    helix(t, 210, 70, 14, TRIM, phase=0.6)
    helix(t, 250, 70, 14, TRIM, phase=0.6)
    white, black = hexc(0xFFFFFF), hexc(0x101014)
    a.shadowed("100", BACK, 228, 64, white, shadow=black, off=3)
    a.shadowed("RIDES", BACK, 286, 12, white, shadow=black)
    a.shadowed("100", CHEST, 190, 22, white, shadow=black)


def d_everester(t, a):
    t.poly([(60, HEM), (128, 225), (196, HEM)], ink(0, 0.6))
    t.poly([(316, HEM), (384, 225), (452, HEM)], ink(0, 0.6))
    t.poly([(150, HEM), (BACK, 150), (362, HEM)], TRIM)
    t.poly([(BACK, 150), (226, 206), (240, 199), (BACK, 214), (272, 197), (287, 206)], WHITE)
    a.rect(BACK - 1, 118, 2.5, 34, hexc(0x222222))
    a.poly([(BACK + 1.5, 118), (BACK + 24, 125), (BACK + 1.5, 132)], hexc(0xE0203A))
    white, black = hexc(0xFFFFFF), hexc(0x101014)
    a.shadowed("8848", BACK, 305, 24, white, shadow=black)
    a.shadowed("8848 M", CHEST, 190, 12, white, shadow=black)


def d_victory(t, a):
    def vee(x):
        t.poly([(x - 84, 50), (x - 44, 50), (x, 238), (x + 44, 50), (x + 84, 50), (x, 330)], WHITE)
        t.poly([(x - 74, 56), (x - 50, 56), (x, 262), (x + 50, 56), (x + 74, 56), (x, 312)], TRIM)

    both_sides(vee)
    gold, dark = hexc(0xFFD23F), hexc(0x8C6B12)
    a.star(BACK + 1.5, 113.5, 26, 11, dark)
    a.star(BACK, 112, 26, 11, gold)
    a.star(CHEST, 112, 16, 7, gold)


def d_series_champion(t, a):
    t.band(150, 200, TRIM)
    t.band(140, 146, WHITE)
    t.band(204, 210, WHITE)
    gold, dark, white, black = hexc(0xFFD23F), hexc(0x8C6B12), hexc(0xFFFFFF), hexc(0x101014)
    for i in range(7):
        x = BACK + (i - 3) * 24
        a.star(x + 1, 176, 11, 4.6, dark)
        a.star(x, 175, 11, 4.6, gold)
    a.shadowed("SERIES", BACK, 238, 18, white, shadow=black)
    a.shadowed("CHAMPION", BACK, 260, 11, white, shadow=black)
    for i in range(7):
        a.star(CHEST + (i - 3) * 13, 175, 5.5, 2.3, gold)


# MARK: The eighties: bands, bars, blocks and cut paper

def d_coast_road(t, a):
    """Diagonal bands climbing from the left hip to the right shoulder, front and back: white cloth, the kit's colours."""
    t.rect(0, 0, N, N, WHITE)
    for x0 in (LEFT, RIGHT):
        def slant(y, w, c):
            t.poly([(x0, y + 150), (x0 + 256, y - 90), (x0 + 256, y - 90 + w), (x0, y + 150 + w)], c)
        slant(20, 78, JERSEY)
        slant(104, 12, BLACK)
        slant(122, 34, ink(0.55, 0.0, 0.45))
        slant(162, 12, JERSEY)
        slant(182, 300, JERSEY)
        slant(182, 9, BLACK)
    t.band(0, 24, JERSEY)


def d_sunset_stripes(t, a):
    """A low sun in bars, from amber at the chest to indigo at the hem, each bar a little deeper than the last."""
    t.rect(0, 0, N, N, JERSEY)
    y = 128.0
    for k, c in enumerate((0xFFC247, 0xFF8A3D, 0xFF5A5F, 0xFF2E88, 0xA531B8, 0x4B2A9B)):
        h = 13 + k * 4.5
        a.band(y, y + h, hexc(c))
        y += h + 9 - k * 1.1
    a.band(y, N, hexc(0x241A5E))
    t.band(0, 20, WHITE)


def d_colour_block(t, a):
    """Big angular panels: a white yoke, the kit's colour across the back, a trim wedge up each side, hot pink piping."""
    pink = hexc(0xFF2E88)
    t.rect(0, 0, N, N, JERSEY)
    t.poly([(0, 0), (512, 0), (512, 120), (384, 196), (256, 120), (128, 196), (0, 120)], WHITE)
    for x in (LEFT, RIGHT):
        t.poly([(x, 214), (x + 74, N), (x - 74, N)], BLACK)
        t.poly([(x, 262), (x + 40, N), (x - 40, N)], WHITE)
    zig = [(0, 122), (128, 198), (256, 122), (384, 198), (512, 122)]
    a.polyline(zig, 9, pink, round_joins=False)
    a.polyline([(x, y + 13) for x, y in zig], 5, hexc(0xFFC247), round_joins=False)


def d_arcade_party(t, a):
    """Shapes cut from bright paper and scattered: triangles, rings, bars and squiggles on the kit's colour."""
    t.rect(0, 0, N, N, JERSEY)
    r = random.Random(1986)
    inks = [hexc(c) for c in (0xFF2E88, 0x22E4FF, 0xFFC247, 0xFFFFFF, 0x1B1640)]
    k = 0
    for row in range(8):
        for col in range(9):
            cx = (col + 0.5 * (row % 2) + 0.5) * N / 9 + r.uniform(-7, 7)
            cy = 22 + row * 46 + r.uniform(-7, 7)
            c, turn = inks[(k * 3 + row) % 5], r.uniform(0, 2 * math.pi)
            if k % 4 == 0:
                a.poly([(cx + 17 * math.cos(turn + j * 2.0944), cy + 17 * math.sin(turn + j * 2.0944)) for j in range(3)], c)
            elif k % 4 == 1:
                a.ring(cx, cy, 7, 12.5, c)
            elif k % 4 == 2:
                a.line(cx - 15 * math.cos(turn), cy - 15 * math.sin(turn), cx + 15 * math.cos(turn), cy + 15 * math.sin(turn), 7, c)
            else:
                ux, uy = math.cos(turn), math.sin(turn)
                a.polyline([(cx + ux * s * 8 - uy * 6 * (-1) ** s, cy + uy * s * 8 + ux * 6 * (-1) ** s) for s in range(-2, 3)], 5, c)
            k += 1
    t.band(0, 20, BLACK)


# MARK: The catalogue

DESIGNS = [
    # (id, name, unlock, draw): the order the app lists them in, by level, then the feats, then the worn jerseys.
    ("solid", "Solid", {"level": 1}, None),
    ("sash", "Sash", {"level": 1}, d_sash),
    ("stripes", "Stripes", {"level": 2}, d_stripes),
    ("chevrons", "Chevrons", {"level": 4}, d_chevrons),
    ("coast-road", "Coast Road", {"level": 5}, d_coast_road),
    ("checker", "Checker", {"level": 6}, d_checker),
    ("flames", "Flames", {"level": 8}, d_flames),
    ("sunset-stripes", "Sunset Stripes", {"level": 9}, d_sunset_stripes),
    ("halves", "Halves", {"level": 10}, d_halves),
    ("lightning", "Lightning", {"level": 11}, d_lightning),
    ("cadence-cola", "Cadence Cola", {"level": 13}, d_cadence_cola),
    ("colour-block", "Colour Block", {"level": 14}, d_colour_block),
    ("harlequin", "Harlequin", {"level": 15}, d_harlequin),
    ("spokesmith-coffee", "Spokesmith Coffee", {"level": 17}, d_spokesmith_coffee),
    ("arcade-party", "Arcade Party", {"level": 19}, d_arcade_party),
    ("granny-gear-ales", "Granny Gear Ales", {"level": 20}, d_granny_gear_ales),
    ("pixel", "Pixel", {"level": 22}, d_pixel),
    ("thunderhead-bikes", "Thunderhead Bikes", {"level": 25}, d_thunderhead_bikes),
    ("puncture-pies", "Puncture Pies", {"level": 27}, d_puncture_pies),
    ("velora-tyres", "Velora Tyres", {"level": 30}, d_velora_tyres),
    ("ridgeline", "Ridgeline", {"level": 32}, d_ridgeline),
    ("derailleur-dairy", "Derailleur Dairy", {"level": 35}, d_derailleur_dairy),
    ("synthwave", "Synthwave", {"level": 37}, d_synthwave),
    ("top-tube-telecom", "Top Tube Telecom", {"level": 40}, d_top_tube_telecom),
    ("chamois-creamery", "Chamois Creamery", {"level": 42}, d_chamois_creamery),
    ("wheelsucker-waffles", "Wheelsucker Waffles", {"level": 45}, d_wheelsucker_waffles),
    ("night-ride", "Night Ride", {"level": 47}, d_night_ride),
    ("immortal", "Immortal", {"level": 50}, d_immortal),
    ("centurion", "Centurion", {"feat": "rides-100"}, d_centurion),
    ("everester", "Everester", {"feat": "everest"}, d_everester),
    ("victory", "Victory", {"feat": "first-win"}, d_victory),
    ("series-champion", "Series Champion", {"feat": "series-win"}, d_series_champion),
    ("neon", "Neon", {"worn": "worlds"}, d_neon),
    ("polka", "Polka Dot", {"worn": "kom"}, d_polka),
    ("green", "Green", {"worn": "sprint"}, d_green),
]


def main():
    os.makedirs(OUT, exist_ok=True)
    keep = {"jerseys.json"}
    entries = []
    for jid, name, unlock, draw in DESIGNS:
        entry = {"id": jid, "name": name}
        if draw:
            tint, art = Layer(3, JERSEY), Layer(4, (0, 0, 0, 0))
            draw(tint, art)
            if not art.is_blank((0, 0, 0, 0)):
                write_png(os.path.join(OUT, jid + ".png"), art.halved(), 4)
                entry["art"] = jid + ".png"
            if not tint.is_blank(JERSEY):
                write_png(os.path.join(OUT, jid + "-tint.png"), tint.halved(), 3)
                entry["tint"] = jid + "-tint.png"
        entry["unlock"] = unlock
        keep.update(v for k, v in entry.items() if k in ("art", "tint"))
        entries.append(entry)
        print(f"{jid}: {', '.join(v for k, v in entry.items() if k in ('art', 'tint')) or 'plain'}")
    # Pictures of designs that are gone.
    for f in os.listdir(OUT):
        if f.endswith(".png") and f not in keep:
            os.remove(os.path.join(OUT, f))
    lines = ",\n".join("    " + json.dumps(e, ensure_ascii=False) for e in entries)
    with open(os.path.join(OUT, "jerseys.json"), "w") as f:
        f.write('{\n  "format": "bikar-jerseys",\n  "version": 1,\n  "jerseys": [\n' + lines + "\n  ]\n}\n")


if __name__ == "__main__":
    main()
