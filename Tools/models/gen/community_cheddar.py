#!/usr/bin/env python3
"""Cheddar Gorge's buildings and side roads, built up from what `bikar map from-gpx` made of OpenStreetMap: every
footprint, height, roof shape and colour is the generator's, and stays; what's drawn on them is this script's.

    python3 Tools/models/gen/community_cheddar.py SOURCE [OUT] [--only osm-4995-5003]

SOURCE is a folder of the generator's own osm-*.obj: source/cheddar-gorge, unzipped (`gunzip -k`), or a fresh run of
`bikar map from-gpx`. This script's own output can't be read back in. It writes each model
and its far version, and (--materials FILE) what their materials are, keyed `<model>/<material>`.

Every building is seated by the map's own ground (heights.png, drawn twice as tall as it is): its pivot is moved to the
ground in front of its door, so its floor is a step above the street there whatever the ground does; its walls stand on a
stone base that goes down past the lowest ground, with a cellar's door and windows where that shows; its back is cut into
the bank no higher than the sills, or its floor is raised (up to 1.8 m, up a flight of steps) until it is.

Buildings: walls of brick, limestone rubble, render, boards or cladding by their colour and size, on a plinth, under
a roof with a thickness, eaves, bargeboards, a ridge and a chimney (or a parapet, if it's flat); windows storey by storey
with sills, set back in the walls the ride can see within 120 m, never underground or against the next house; a door towards the nearest road, some with a porch.
Roads: tarmac worn pale at its edges, tracks in two ruts, gravel paths, paving; centre lines on the wider ones."""

import glob
import json
import math
import os
import random
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
MAP = os.path.normpath(os.path.join(HERE, "..", "..", "..", "Content", "community", "maps", "cheddar-gorge"))


def hexc(h):
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))


def lit(c, k):
    return tuple(max(0.0, min(1.0, v * k)) for v in c)


def mix(a, b, t):
    return tuple(p + (q - p) * t for p, q in zip(a, b))


# MARK: Reading the generator's models

def read(path):
    """An OBJ's parts: (name, pivot, {material: [[(x, y, z, r, g, b), ...] a face]})."""
    parts, verts, mat = [], [], None
    for line in open(path):
        q = line.split()
        if not q:
            continue
        if q[0] == "o":
            parts.append([q[1], (0.0, 0.0, 0.0), {}])
        elif q[0] == "#" and len(q) == 5 and q[1] == "pivot":
            parts[-1][1] = tuple(map(float, q[2:]))
        elif q[0] == "v":
            verts.append(tuple(map(float, q[1:])))
        elif q[0] == "usemtl":
            mat = q[1]
        elif q[0] == "f":
            parts[-1][2].setdefault(mat, []).append([verts[int(w.split("/")[0]) - 1] for w in q[1:]])
    return parts


# MARK: Writing

class Obj:
    def __init__(self, about):
        self.lines = [f"# {about}", "# Made by Tools/models/gen/community_cheddar.py from Bikar Maps' OpenStreetMap models (ODbL)."]
        self.v, self.vt, self.count = {}, {}, 0
        self.faces = {}

    def part(self, name, pivot=None, shift=(0.0, 0.0, 0.0)):
        """Starts a part; what's drawn in it is moved by `shift` (from where it's laid out to the part's own frame)."""
        self.flush()
        self.shift = shift
        self.lines.append(f"o {name}")
        if pivot:
            self.lines.append("# pivot %g %g %g" % tuple(pivot))

    def index(self, table, key, text):
        if key not in table:
            table[key] = len(table) + 1
            self.new.append(text % key)
        return table[key]

    def flush(self):
        self.new = []
        out = []
        for mat in sorted(self.faces):
            out.append(f"usemtl {mat}")
            for pts, uvs, cols in self.faces[mat]:
                words = []
                for i, (p, c) in enumerate(zip(pts, cols)):
                    a = self.index(self.v, tuple(round(x, 3) + 0.0 for x in p) + tuple(round(x, 3) for x in c), "v %g %g %g %g %g %g")
                    words.append(f"{a}/{self.index(self.vt, tuple(round(x, 4) for x in uvs[i]), 'vt %g %g')}" if uvs else str(a))
                out.append("f " + " ".join(words))
        self.lines += self.new + out
        self.faces = {}

    def face(self, mat, pts, col, out=None, uvs=None, cols=None):
        """A face in `mat`, turned to look along `out`; `cols` a colour a corner."""
        pts, cols = [tuple(a + b for a, b in zip(p, self.shift)) for p in pts], list(cols or [col] * len(pts))
        uvs = list(uvs) if uvs else None
        if out:
            n = [0.0, 0.0, 0.0]
            for a, b in zip(pts, pts[1:] + pts[:1]):
                n[0] += (a[1] - b[1]) * (a[2] + b[2])
                n[1] += (a[2] - b[2]) * (a[0] + b[0])
                n[2] += (a[0] - b[0]) * (a[1] + b[1])
            if sum(p * q for p, q in zip(n, out)) < 0:
                pts.reverse()
                cols.reverse()
                if uvs:
                    uvs.reverse()
        self.faces.setdefault(mat, []).append((pts, uvs, cols))
        self.count += len(pts) - 2

    def text(self):
        self.flush()
        return "\n".join(self.lines) + "\n"


# MARK: Plan geometry (x east, z south; a ring's edges run so that out is (-dz, dx))

def edge(a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    n = math.hypot(dx, dz)
    return n, (dx / n, dz / n), (-dz / n, dx / n)


def grown(ring, d):
    """The ring moved out by d (in, if negative), its corners mitred."""
    out = []
    for i, p in enumerate(ring):
        _, _, n0 = edge(ring[i - 1], p)
        _, _, n1 = edge(p, ring[(i + 1) % len(ring)])
        k = d / max(0.35, 1 + n0[0] * n1[0] + n0[1] * n1[1])
        out.append((p[0] + (n0[0] + n1[0]) * k, p[1] + (n0[1] + n1[1]) * k))
    return out


def inside(p, ring):
    hit = False
    for a, b in zip(ring, ring[1:] + ring[:1]):
        if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1]):
            hit = not hit
    return hit


def area(ring):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1]))) / 2


# MARK: Buildings

BRICK = {"#a65a46", "#9a5444", "#b06a52", "#a8664e", "#c09a80"}
STONE = {"#c4a882", "#d8cbb0", "#b89070", "#b0a898", "#b8b0a4"}
BOARD = {"#9a7a58", "#a89880", "#8a6a50", "#7e6a5a"}
METAL = {"#9aa0a6", "#a49c90", "#8a9096", "#a8acb0", "#b8b4a8"}
TRIMS = ["#eceae2", "#eceae2", "#e4dfd0", "#d9d6cc", "#4a4c50"]
DOORS = ["#2e4a3c", "#5a2a26", "#26364e", "#6a4a32", "#3a3c40", "#e4e0d4", "#7a8a86"]


class Building:
    def __init__(self, name, pivot, mats):
        self.name, self.pivot = name, pivot
        self.walls = "osm-glass" if "windows" not in mats else "windows"
        quads = mats[self.walls]
        ys = [p[1] for f in quads for p in f]
        self.y0 = min(ys)
        # Each wall is two triangles, a b b' and a b' a'; a gable end a triangle of its own over it.
        self.ring, tops, self.gables = [], [], []
        for f in quads:
            low = [p for p in f if abs(p[1] - self.y0) < 1e-6]
            if len(low) == 2:
                self.ring.append((f[0][0], f[0][2]))
                self.top = f[2][1]
            elif not low:
                self.gables.append(f)
        self.colour = quads[0][0][3:6]
        self.roof = next((m for m in mats if m.startswith("osm-roof")), "osm-glass")
        faces = mats.get(self.roof, [])
        if self.roof == self.walls:
            faces = [f for f in quads if all(abs(p[1] - self.top) < 1e-6 for p in f)]
            self.gables = []
        self.faces = faces
        self.peak = max((p[1] for f in faces for p in f), default=self.top)
        self.tile = faces[0][0][3:6] if faces else self.colour
        self.rise = self.peak - self.top
        self.flat = self.rise < 0.05
        self.area = area(self.ring)
        self.world = [(p[0] + pivot[0], p[1] + pivot[2]) for p in self.ring]
        self.seed = round(pivot[0] * 100) * 7919 + round(pivot[2] * 100)
        self.rnd = random.Random(self.seed)
        h = "#%02x%02x%02x" % tuple(round(c * 255) for c in self.colour)
        self.church = not self.flat and self.top >= 7.5 and self.rise > 3 and round((self.top - 0.2) % 3, 2) == 0 and self.area > 120 and self.top >= 9
        self.barn = h in BOARD or (self.top > 5.9 and self.top < 6.9 and self.area > 300)
        self.shed = not self.barn and ((self.area < 42 and self.top < 4.5) or self.area < 14 or self.top < 2.75)
        self.works = h in METAL
        self.wall = ("osm-wall-brick" if h in BRICK else "osm-wall-stone" if h in STONE or self.church else "osm-wall-board" if h in BOARD
                     else "osm-wall-clad" if h in METAL else "osm-wall-render")
        if self.shed and self.area < 22 and self.rnd.random() < 0.6:
            self.wall, self.colour = "osm-wall-board", mix(hexc("#8a6a50"), hexc("#6e6a62"), self.rnd.random())


class Heights:
    """The map's ground: heights.png by map.json's world.terrain.base, as the world draws it (`RELIEF` times as tall)."""
    RELIEF = 2.0

    def __init__(self, folder, base):
        data = open(os.path.join(folder, "heights.png"), "rb").read()
        at, packed = 8, b""
        while at < len(data):
            n, kind = struct.unpack(">I4s", data[at:at + 8])
            if kind == b"IHDR":
                self.w, self.h, bits = struct.unpack(">IIB", data[at + 8:at + 17])
            elif kind == b"IDAT":
                packed += data[at + 8:at + 8 + n]
            at += n + 12
        raw, step = zlib.decompress(packed), bits // 8
        stride, last, self.rows = self.w * step, bytearray(self.w * step), []
        for j in range(self.h):
            kind, row = raw[j * (stride + 1)], bytearray(raw[j * (stride + 1) + 1:(j + 1) * (stride + 1)])
            if kind == 1:
                for i in range(step, stride):
                    row[i] = (row[i] + row[i - step]) & 255
            elif kind == 2:
                row = bytearray((a + b) & 255 for a, b in zip(row, last))
            elif kind == 3:
                for i in range(stride):
                    row[i] = (row[i] + ((row[i - step] if i >= step else 0) + last[i]) // 2) & 255
            elif kind == 4:
                for i in range(stride):
                    a, b, c = (row[i - step], last[i], last[i - step]) if i >= step else (0, last[i], 0)
                    pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                    row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
            self.rows.append(struct.unpack(">%d%s" % (self.w, "H" if step == 2 else "B"), bytes(row)))
            last = row
        self.origin, self.cell, self.low = base["origin"], base["cell"], base["low"]
        self.unit = (base["high"] - base["low"]) / (2 ** bits - 1)

    def at(self, x, y):
        u = min(max((x - self.origin[0]) / self.cell, 0), self.w - 1.001)
        v = min(max((y - self.origin[1]) / self.cell, 0), self.h - 1.001)
        i, j = int(u), int(v)
        u, v = u - i, v - j
        a, b = self.rows[j], self.rows[j + 1]
        return self.RELIEF * (self.low + self.unit * ((a[i] * (1 - u) + a[i + 1] * u) * (1 - v) + (b[i] * (1 - u) + b[i + 1] * u) * v))


def reshape(b, ring):
    """The pitched building b on a smaller box: its gables and roof made again as the generator makes them."""
    gabled, hipped = bool(b.gables), len({(round(p[0], 2), round(p[2], 2)) for f in b.faces for p in f if p[1] > b.peak - 0.02}) > 1
    b.ring, b.area = ring, area(ring)
    c = [(p[0], b.top, p[1]) for p in ring]
    half = [((ring[i][0] + ring[(i + 1) % 4][0]) / 2, (ring[i][1] + ring[(i + 1) % 4][1]) / 2) for i in range(4)]
    mid = (sum(p[0] for p in ring) / 4, sum(p[1] for p in ring) / 4)
    if gabled:
        r1, r3 = (half[1][0], b.peak, half[1][1]), (half[3][0], b.peak, half[3][1])
        b.faces = [[c[0], c[1], r1], [c[0], r1, r3], [c[2], c[3], r3], [c[2], r3, r1]]
        b.gables = [[c[1], c[2], r1], [c[3], c[0], r3]]
        return
    L, W = math.dist(ring[0], ring[1]), math.dist(ring[1], ring[2])
    along = ((half[1][0] - half[3][0]) / L, (half[1][1] - half[3][1]) / L) if L >= W else ((half[2][0] - half[0][0]) / W, (half[2][1] - half[0][1]) / W)
    k = abs(L - W) / 2 if hipped else 0
    lo, hi = [(mid[0] + along[0] * k * s, b.peak, mid[1] + along[1] * k * s) for s in (-1, 1)]
    b.faces = [[c[0], c[1], lo], [c[2], c[3], hi]]


def cut_back(b, other):
    """Moves one side of the box b in until it's clear of `other`: the side that has to move least."""
    best = None
    for i in range(4):
        depth = math.dist(b.ring[i - 1], b.ring[i])
        n = edge(b.ring[i], b.ring[(i + 1) % 4])[2]
        for k in range(1, 41):
            d = depth * 0.4 * k / 40
            if best and d >= best[0]:
                break
            ring = list(b.ring)
            for q in (i, (i + 1) % 4):
                ring[q] = (ring[q][0] - n[0] * d, ring[q][1] - n[1] * d)
            if shared([(x + b.at[0], z + b.at[1]) for x, z in ring], other.map) < 0.02:
                best = (d, ring)
                break
    if best:
        reshape(b, best[1])
        b.world = [(p[0] + b.pivot[0], p[1] + b.pivot[2]) for p in b.ring]
        b.map = [(x + b.at[0], z + b.at[1]) for x, z in b.ring]
    return best[0] if best else None


def shared(a, b):
    """How much ground two footprints share (square metres)."""
    if (max(p[0] for p in a) < min(p[0] for p in b) or max(p[0] for p in b) < min(p[0] for p in a)
            or max(p[1] for p in a) < min(p[1] for p in b) or max(p[1] for p in b) < min(p[1] for p in a)):
        return 0.0
    total = 0.0
    for t in ears(b):
        s = 1 if (t[1][0] - t[0][0]) * (t[2][1] - t[0][1]) - (t[1][1] - t[0][1]) * (t[2][0] - t[0][0]) > 0 else -1
        for u in ears(a):
            poly = list(u)
            for p, q in zip(t, t[1:] + t[:1]):
                side = [((q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])) * s for r in poly]
                new = []
                for k, r in enumerate(poly):
                    m = (k + 1) % len(poly)
                    if side[k] >= 0:
                        new.append(r)
                    if side[k] * side[m] < 0:
                        f = side[k] / (side[k] - side[m])
                        new.append((r[0] + (poly[m][0] - r[0]) * f, r[1] + (poly[m][1] - r[1]) * f))
                poly = new
                if len(poly) < 3:
                    break
            if len(poly) > 2:
                total += area(poly)
    return total


def seat(b, blocked, road, ground):
    """Finds b's front, its door, and its floor's height over the ground there (`b.rise_`), and then `b.g(x, z)`: the
    ground's height over its floor at a spot of its own frame."""
    n = len(b.ring)
    b.edges = [(p, b.ring[(i + 1) % n], *edge(p, b.ring[(i + 1) % n])) for i, p in enumerate(b.ring)]
    long_ = max(e[2] for e in b.edges)
    b.free = lambda p, q, m, t: not blocked(p[0] + (q[0] - p[0]) * t + m[0] * 0.5 + b.at[0], p[1] + (q[1] - p[1]) * t + m[1] * 0.5 + b.at[1], b)
    to = road(*b.at)
    ways = [(m[0] * to[0] + m[1] * to[1] + (0.45 if length > 0.8 * long_ else 0) + (0 if b.free(p, q, m, 0.5) else -9), i)
            for i, (p, q, length, d, m) in enumerate(b.edges) if length > 1.6]
    b.front = max(ways)[1] if ways else max(range(n), key=lambda i: b.edges[i][2])
    p, q, length, d, m = b.edges[b.front]
    b.bays = max(1, min(12, int((length - 0.7) / (2.5 if not b.shed else 2.0))))
    b.bay = b.rnd.randrange(b.bays) if b.bays != 3 else 1
    if b.barn or b.works:
        b.bays, b.bay = 1, 0
    b.door = length * (b.bay + 0.5) / b.bays
    b.spot = (p[0] + d[0] * b.door + m[0] * 1.2, p[1] + d[1] * b.door + m[1] * 1.2)
    raw = lambda x, z: ground(x + b.at[0], z + b.at[1])
    here = raw(*b.spot)
    round_ = [raw(p[0] + d[0] * length * k / c, p[1] + d[1] * length * k / c) - here for p, q, length, d, m in b.edges
              for c in [max(1, round(length / 3))] for k in range(c)]
    # The floor: a step over the ground at the door, up to 1.8 m where the hill would bury the back over 0.8 m; and never
    # under the ground along the door's own width (a barn's is wide).
    wide = min(length * 0.5, 4.2) / 2 if b.barn or b.works else 0.6
    sill = max(raw(p[0] + d[0] * t + m[0] * o, p[1] + d[1] * t + m[1] * o) - here
               for t in (max(0, b.door - wide), b.door, min(length, b.door + wide)) for o in (0.05, 0.6))
    step = 0.05 if b.barn or b.works else 0.1 if b.shed else 0.15
    b.step = max(step, min(max(round_) - 0.8, 1.8), sill + 0.06)
    b.low = min(round_) - b.step
    b.foot = min(b.low - 1.0, -0.8)
    b.g = lambda x, z: raw(x, z) - here - b.step
    # How high over its floor the hill stands against each wall, every metre or less; and whether the house is cut into it.
    b.hill = [max(b.g(p[0] + d[0] * length * k / c + m[0] * 0.05, p[1] + d[1] * length * k / c + m[1] * 0.05) for k in range(c + 1))
              for p, q, length, d, m in b.edges for c in [max(1, math.ceil(length))]]
    b.low = min(b.g(p[0] + d[0] * k + m[0] * 0.1, p[1] + d[1] * k + m[1] * 0.1) for p, q, length, d, m in b.edges for k in [*range(int(length) + 1), length])
    b.foot = min(b.low - 1.0, -0.8)
    b.most = max(b.hill)
    b.cut = b.most > 0.805
    b.shift = (-b.spot[0], b.step, -b.spot[1])
    b.stand = (b.pivot[0] + b.spot[0], b.pivot[1], b.pivot[2] + b.spot[1])


def draw(o, b, seen=None, plain=False):
    """A building. `seen`: which of its walls the ride sees past the other houses (the rest are drawn in the world's window
    texture); `plain`: from 120 m off, its windows flat and without its smaller parts."""
    r, n, edges = random.Random(b.seed), len(b.ring), b.edges
    b.stands = []                                    # what stands out of its walls and roof, for its far version: (material, corners, colour, out)
    seen = seen or [True] * n
    house = not (b.barn or b.works or b.shed or b.church)
    trim = hexc(r.choice(TRIMS))
    if b.wall in ("osm-wall-stone", "osm-wall-board"):
        trim = r.choice([hexc("#d8d2c4"), hexc("#eceae2"), hexc("#5c4c3e")])
    b.plain = plain
    o.part(b.name, b.stand, b.shift)
    pitched, walls, front, free = not b.flat, b.wall, b.front, b.free
    head = b.top - (0.14 if pitched else 0.0)       # the walls stop just under the roof's own thickness
    p, q, length, d, m = edges[front]

    def on(i, t, y, off=0.0):
        """A spot on wall i: t metres along it, y up, off metres out."""
        p, q, length, d, m = edges[i]
        return (p[0] + d[0] * t + m[0] * off, y, p[1] + d[1] * t + m[1] * off)

    def panel(i, t0, t1, ya, yb, off, mat, col, uvs=None, cols=None):
        m = edges[i][4]
        o.face(mat, [on(i, t0, ya, off), on(i, t1, ya, off), on(i, t1, yb, off), on(i, t0, yb, off)], col, (m[0], 0, m[1]), uvs, cols)

    def block(i, t0, t1, ya, yb, o0, o1, mat, col, sides="ftu", dark=0.7):
        """A block on wall i from o0 to o1 metres out: its front, top, under(side) and ends (`e`; `a` and `z` for one)."""
        d, m = edges[i][3], edges[i][4]
        if "f" in sides:
            panel(i, t0, t1, ya, yb, o1, mat, col)
        if "t" in sides:
            o.face(mat, [on(i, t0, yb, o0), on(i, t1, yb, o0), on(i, t1, yb, o1), on(i, t0, yb, o1)], lit(col, 1.03), (0, 1, 0))
        if "u" in sides:
            o.face(mat, [on(i, t0, ya, o0), on(i, t1, ya, o0), on(i, t1, ya, o1), on(i, t0, ya, o1)], lit(col, dark), (0, -1, 0))
        for t, s, w in ((t0, -1, "a"), (t1, 1, "z")):
            if "e" in sides or w in sides:
                o.face(mat, [on(i, t, ya, o0), on(i, t, ya, o1), on(i, t, yb, o1), on(i, t, yb, o0)], lit(col, 0.9), (d[0] * s, 0, d[1] * s))

    def deep(i, t):
        """How far the ground is under the floor at the foot of wall i, t along it (negative: above it)."""
        x, _, z = on(i, t, 0, 0.1)
        return -b.g(x, z)

    def out_(i, t, off):
        """How far the ground is under the floor `off` metres out from wall i."""
        x, _, z = on(i, t, 0, off)
        return -b.g(x, z)

    def bank(i, t0, t1):
        """The top of the stone the hill stands against on wall i between two places along it: over the ground there."""
        if not b.cut or b.hill[i] < 0.05:
            return 0.0
        c = max(1, math.ceil((t1 - t0) / 0.5))
        top_ = max(-deep(i, t0 + (t1 - t0) * k / c) for k in range(c + 1))
        return 0.0 if top_ < 0.02 else min(math.ceil((top_ + 0.2) / 0.3) * 0.3, head)

    def bays(i):
        """Wall i in lengths of about 1.5 m, each with the height its stone stands to."""
        c = max(1, round(edges[i][2] / (1.5 if not plain else 2.5)))
        out = []
        for k in range(c):
            t0, t1 = edges[i][2] * k / c, edges[i][2] * (k + 1) / c
            y = bank(i, t0, t1)
            if out and abs(out[-1][2] - y) < 0.01:
                out[-1][1] = t1
            else:
                out.append([t0, t1, y])
        return out
    stones = [bays(i) if b.cut and b.hill[i] > 0.05 else [] for i in range(n)]

    # Its base: stone, a little proud of the walls, down past the lowest ground.
    stone = hexc("#a39c8c") if walls != "osm-wall-stone" else lit(b.colour, 0.78)
    out = grown(b.ring, 0.06)
    top = 0.0 if not b.shed else 0.06
    for i, (p_, q_, *_, m_) in enumerate(edges):
        u, v = out[i], out[(i + 1) % n]
        o.face("osm-wall-stone", [(u[0], b.foot, u[1]), (v[0], b.foot, v[1]), (v[0], top, v[1]), (u[0], top, u[1])], None, (m_[0], 0, m_[1]),
               cols=[lit(stone, 0.72)] * 2 + [stone] * 2)
        if not plain:
            o.face("osm-wall-stone", [(u[0], top, u[1]), (v[0], top, v[1]), (q_[0], top + 0.04, q_[1]), (p_[0], top + 0.04, p_[1])], lit(stone, 1.08), (0, 1, 0))
    if b.walls == "osm-glass":                       # a greenhouse: its glass, on the low wall
        for p, q, *_, m in edges:
            o.face("osm-glass", [(p[0], 0, p[1]), (q[0], 0, q[1]), (q[0], b.top, q[1]), (p[0], b.top, p[1])], b.colour, (m[0], 0, m[1]))
        for f in b.faces:
            o.face("osm-glass", [p[:3] for p in f], b.tile, (0, 1, 0))
        frame(o, b, edges, trim)
        return
    wide_ = min(length * 0.5, 4.2) + 0.3 if b.barn or b.works else 1.25 if not b.church else 2.0
    holes = [[] for _ in edges]                      # (from, to, foot, head) of the openings cut in each wall
    long_ = max(e[2] for e in edges)

    def glass(i, t0, t1, y0, y1, off):
        """One of the world's drawn windows (its frame, bars and dark glass; about a third lit at night)."""
        cu, cv = r.randrange(16), r.randrange(16)
        u0, u1 = (cu + 3.5 / 32) / 16, (cu + 28.5 / 32) / 16
        v0, v1 = (cv + 28.5 / 32) / 16, (cv + 4.5 / 32) / 16    # (the picture's v runs down from its top)
        panel(i, t0, t1, y0, y1, off, "windows", (1, 1, 1), [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])

    def window(i, t, y, w, h):
        a, z = t - w / 2, t + w / 2
        # (Never under the bank, nor under the stone that holds it: its sill stands clear of both.)
        ground_ = max(-deep(i, max(0, min(edges[i][2], t_))) for t_ in (a - 0.1, t, z + 0.1))
        stone_ = max((q[2] for q in stones[i] if q[0] < z + 0.1 and q[1] > a - 0.1), default=0)
        if not seen[i] or max(ground_, stone_) > y - 0.1 or y + h > head - 0.05:
            return
        if plain:
            glass(i, a, z, y, y + h, 0.05)
            return
        holes[i].append((a, z, y, y + h))
        back, side = -0.13, lit(b.colour, 0.66)
        glass(i, a, z, y, y + h, back)
        d, m = edges[i][3], edges[i][4]
        for t_, s in ((a, 1), (z, -1)):
            o.face(walls, [on(i, t_, y, back), on(i, t_, y, 0), on(i, t_, y + h, 0), on(i, t_, y + h, back)], side, (d[0] * s, 0, d[1] * s))
        o.face(walls, [on(i, a, y + h, back), on(i, z, y + h, back), on(i, z, y + h, 0), on(i, a, y + h, 0)], lit(side, 0.75), (0, -1, 0))
        ledge = trim if sum(trim) > 1.5 else hexc("#b8b0a2")
        panel(i, a - 0.07, z + 0.07, y - 0.09, y, 0.07, "osm-trim", ledge)
        o.face("osm-trim", [on(i, a, y, back), on(i, z, y, back), on(i, z + 0.07, y, 0.07), on(i, a - 0.07, y, 0.07)], ledge, (0, 1, 0))
        if walls != "osm-wall-render" and b.away < 70:
            panel(i, a - 0.1, z + 0.1, y + h, y + h + 0.16, 0.02, "osm-trim", mix(b.colour, hexc("#cfc6b4"), 0.6))

    if b.barn or b.works:
        w, h = min(length * 0.5, 4.2), min(head - 0.5, 4.0)
        if w > 1.4:
            c = b.door
            leaf = lit(b.colour, 0.62) if b.barn else hexc(r.choice(["#5a6a78", "#6a7a6c", "#7a7c80"]))
            panel(front, c - w / 2, c + w / 2, 0.02, h, 0.06, "osm-wall-board" if b.barn else "osm-trim", leaf)
            if not plain:
                for a, z in ((c - w / 2 - 0.12, c - w / 2), (c + w / 2, c + w / 2 + 0.12)):
                    panel(front, a, z, 0.02, h + 0.14, 0.09, "osm-trim", lit(trim, 0.8))
                panel(front, c - w / 2, c + w / 2, h, h + 0.14, 0.09, "osm-trim", lit(trim, 0.8))
                if b.barn:
                    panel(front, c - 0.03, c + 0.03, 0.05, h, 0.09, "osm-trim", lit(b.colour, 0.35))
            if b.step > 0.12:                        # a stone ramp up to it, to where it meets the ground
                a, z = c - w / 2 - 0.2, c + w / 2 + 0.2
                for fall in (5.0, 4.0, 3.0, 2.2):
                    far = 0.5
                    while far < 12 and -(far - 0.3) / fall > min(-out_(front, t, far) for t in (a, c, z)):
                        far += 0.25
                    if all(b.clear(*on(front, t, 0, far)[::2], 0.3) for t in (a, c, z)):
                        break
                foot = -(far - 0.3) / fall
                under_ = min(-out_(front, t, k) for t in (a, c, z) for k in (0.1, far / 2, far)) - 0.6
                ramp = lit(stone, 0.95)
                o.face("osm-wall-stone", [on(front, a, 0, 0.05), on(front, z, 0, 0.05), on(front, z, foot, far), on(front, a, foot, far)], ramp, (m[0] * 0.2, 1, m[1] * 0.2))
                for t, s in ((a, -1), (z, 1)):
                    o.face("osm-wall-stone", [on(front, t, 0, 0.05), on(front, t, foot, far), on(front, t, under_, far), on(front, t, under_, 0.05)], lit(ramp, 0.8), (d[0] * s, 0, d[1] * s))
                o.face("osm-wall-stone", [on(front, a, foot, far), on(front, z, foot, far), on(front, z, under_, far), on(front, a, under_, far)], lit(ramp, 0.85), (m[0], 0, m[1]))
                b.stands.append([("osm-wall-stone", [on(front, a, 0, 0), on(front, z, 0, 0), on(front, z, foot, far), on(front, a, foot, far)], ramp, (m[0] * 0.2, 1, m[1] * 0.2))]
                                + [("osm-wall-stone", [on(front, t, 0, 0), on(front, t, foot, far), on(front, t, under_, far), on(front, t, under_, 0)], lit(ramp, 0.8), (d[0] * s, 0, d[1] * s)) for t, s in ((a, -1), (z, 1))]
                                + [("osm-wall-stone", [on(front, a, foot, far), on(front, z, foot, far), on(front, z, under_, far), on(front, a, under_, far)], lit(ramp, 0.85), (m[0], 0, m[1]))])
        if b.works and head > 3.2:
            for i, (p_, q_, len_, _, m_) in enumerate(edges):
                count = min(8, int((len_ - 2) / 4)) if len_ > 6 else 0
                for k in range(count):
                    t = len_ * (k + 0.5) / count
                    if (i != front or abs(t - length / 2) > w / 2 + 1) and free(p_, q_, m_, t / len_):
                        window(i, t, head - 1.5, 1.8, 0.8)
    else:
        # A door in the front: its surround and step, a flight of steps along the wall when the floor is raised, a hood on some.
        storeys = max(1, round((b.top - 0.3) / 2.85)) if not b.church else 1
        each, at = b.top / storeys, b.door
        door = (0.95, 2.05) if not b.church else (1.7, 3.1)
        if length > 1.5 and head > 2.1:
            leaf = hexc(r.choice(DOORS)) if not b.shed else lit(b.colour, 0.6)
            w, h = min(door[0], length * 0.6), min(door[1], head - 0.15)
            panel(front, at - w / 2 - 0.1, at + w / 2 + 0.1, 0.0, h + 0.1, 0.05, "osm-trim", trim if not b.shed else lit(b.colour, 0.8))
            panel(front, at - w / 2, at + w / 2, 0.03, h, 0.09, "osm-trim", leaf)
            if not b.church and not plain and not b.shed:
                panel(front, at - w * 0.3, at + w * 0.3, h * 0.66, h * 0.88, 0.12, "osm-trim", hexc("#59686f"))
            if b.step > 0.3:
                steps(b, block, front, at, w, lambda i, t: max(out_(i, t, 0.1), out_(i, t, 1.1)), plain, stone)
            elif not b.shed:
                block(front, at - w / 2 - 0.2, at + w / 2 + 0.2, -max(out_(front, at + k * (w / 2 + 0.2), v) for k in (-1, 1) for v in (0.05, 0.5)) - 0.4, -0.02, 0.05, 0.5, "osm-wall-stone", lit(stone, 1.05), "fte" if not plain else "ft")
            if not b.shed and r.random() < 0.45 and each > 2.5 and not b.church and not plain:
                block(front, at - w / 2 - 0.3, at + w / 2 + 0.3, h + 0.18, h + 0.3, 0.0, 0.7, "osm-trim", lit(b.tile, 0.95) if pitched else lit(trim, 0.9), "ftue")
        if b.shed:
            i = (front + 1) % n
            if edges[i][2] > 2.4 and head > 2.2 and b.area > 9 and free(*edges[i][:2], edges[i][4], 0.5):
                window(i, edges[i][2] / 2, 1.05, 0.8, 0.7)
        # The windows, storey by storey: along the front and the back in bays, one or two in an end.
        for i, (p_, q_, len_, _, m_) in enumerate(edges):
            if len_ < 1.9 or b.shed:
                continue
            end = pitched and n == 4 and len_ < long_ * 0.93
            bays_ = max(1, min(12, int((len_ - 0.7) / 2.5)))
            if end:
                bays_ = 1 if len_ < 8 else 2
            if b.church:
                bays_ = max(1, int((len_ - 1) / 3.4))
            if i == front:
                bays_ = b.bays
            if end and i != front and r.random() < 0.3:
                continue
            for k in range(bays_):
                t = len_ * (k + 0.5) / bays_
                if not free(p_, q_, m_, t / len_):
                    continue
                wide = 1.15 if (i * 7 + k * 3) % 4 else 1.6
                w = min(wide, len_ / bays_ - 0.5, 1.7 if len_ > 3 else 0.9)
                for s in range(min(storeys, 12)):
                    if i == front and k == b.bay and s == 0:
                        continue
                    if b.church:
                        window(i, t, 1.9, 1.1, min(head - 3.0, 4.4))
                        continue
                    y = s * each + (0.92 if each > 2.5 else 0.8)
                    h = min(1.25, head - y - 0.25, each - 1.1)
                    if h > 0.45:
                        window(i, t, y, w, h)
        cellar(b, edges, front, free, deep, panel, glass, block, stone, trim, plain, seen)
    # Cut into the hill: the walls it stands against are in the base's stone to a little over the ground, in steps.
    for i, run in enumerate(stones):
        for k, (t0, t1, y) in enumerate(run):
            if y > 0:
                if i == front and not b.shed and abs((t0 + t1) / 2 - b.door) < (t1 - t0) / 2 + 0.6:
                    for a, z in ((t0, b.door - wide_ / 2), (b.door + wide_ / 2, t1)):   # (either side of the door)
                        if z - a > 0.1:
                            block(i, a, z, 0, y, 0.0, 0.07, "osm-wall-stone", stone, "ft" if plain else "fte")
                else:
                    block(i, t0, t1, 0, y, 0.0, 0.07, "osm-wall-stone", stone, "ft" if plain else "fte")
    if b.cut and not plain and b.away <= 120:
        retaining(o, b, stone)
    # The walls, round the openings.
    a, c = 0.82, 0.94 if pitched else 1.0

    def sheet(i, t0, t1, ya, yb):
        if t1 - t0 > 0.01 and yb - ya > 0.01:
            k0, k1 = [lit(b.colour, a + (c - a) * y / head) for y in (ya, yb)]
            panel(i, t0, t1, ya, yb, 0.0, walls, None, cols=[k0, k0, k1, k1])
    for i, e in enumerate(edges):
        if house and not seen[i] and i != front and e[2] > 2 and free(*e[:2], e[4], 0.5):
            clear = under(b, i, storeys, head)       # (whole storeys the hill covers have no windows)
            sheet(i, 0, e[2], 0, clear * head / storeys)
            if clear >= storeys:
                continue
            w, rows = max(1, round(e[2] / 2.4)) / 16, (storeys - clear) / 16
            u, v = r.randrange(16) / 16, r.randrange(16) / 16
            panel(i, 0, e[2], clear * head / storeys, head, 0.0, "windows", lit(b.colour, 0.94), [(u, v + rows), (u + w, v + rows), (u + w, v), (u, v)])
            continue
        t = 0.0
        for span in sorted({h[:2] for h in holes[i]}):
            sheet(i, t, span[0], 0, head)
            y = 0.0
            for h in sorted(h for h in holes[i] if h[:2] == span):
                sheet(i, *span, y, h[2])
                y = h[3]
            sheet(i, *span, y, head)
            t = span[1]
        sheet(i, t, e[2], 0, head)
    for f in b.gables:
        apex = max(f, key=lambda p: p[1])
        base = [(p[0], p[2]) for p in f if p is not apex]
        m = edge(*base)[2]
        s = 1 if (apex[0] - sum(p[0] for p in b.ring) / n) * m[0] + (apex[2] - sum(p[1] for p in b.ring) / n) * m[1] > 0 else -1
        o.face(walls, [(p[0], p[1] - 0.14, p[2]) for p in f], lit(b.colour, 0.92), (m[0] * s, 0, m[1] * s))
    if b.flat:
        flat_roof(o, b, edges, trim)
    else:
        pitched_roof(o, b, edges, trim)
        if n == 4 and 42 <= b.area < 420 and not (b.church or b.barn or b.works or b.shed) and r.random() < 0.9:
            chimney(o, b, edges, r)


def under(b, i, storeys, head):
    """How many of wall i's storeys the hill reaches the windows of (their glass starts 0.3 m up a storey)."""
    if b.hill[i] < 0.25:
        return 0
    return min(storeys, max(1, math.ceil((b.hill[i] - 0.25) * storeys / head)))


def retaining(o, b, stone):
    """A low wall either side of the cut, in line with the wall the hill stands highest against: 0.4 m thick, in two steps
    down the ground, a little above it. Left out where a road or a neighbour is in its way."""
    n = len(b.edges)
    i = max((i for i in range(n) if b.edges[i][2] > 1.5), key=lambda i: b.g(*[(b.edges[i][0][k] + b.edges[i][1][k]) / 2 for k in (0, 1)]), default=None)
    if i is None:
        return
    p, q, length, d, m = b.edges[i]
    e = (-m[0] * 0.2, -m[1] * 0.2)                   # (its outer face in line with the house's)
    for corner, s in ((p, -1), (q, 1)):
        spots = [(corner[0] + d[0] * s * t + e[0], corner[1] + d[1] * s * t + e[1]) for t in (0.45, 0.85, 1.25, 1.65)]
        if b.g(*spots[0]) < 0.3 or any(inside(w, b.ring) or not b.clear(*w, 0.4) for w in spots):
            continue
        for k in (0, 1):
            x, z = [(spots[2 * k][a] + spots[2 * k + 1][a]) / 2 for a in (0, 1)]
            x, z = x - d[0] * s * 0.2, z - d[1] * s * 0.2
            round_ = [b.g(x + d[0] * a + m[0] * c, z + d[1] * a + m[1] * c) for a in (-0.4, 0, 0.4) for c in (-0.2, 0.2)]
            box(o, "osm-wall-stone", x, z, d, 0.4, 0.2, min(round_) - 0.6, max(round_) + 0.4 - 0.12 * k, stone, lit(stone, 1.1))


def steps(b, block, front, at, w, deep, plain, stone):
    """A landing at a raised door and its steps down along the wall to the ground, a low wall on its outer side."""
    length, reach = b.edges[front][2], w / 2 + 0.3
    way = 1 if (deep(front, min(length, at + 2.5)) + (0 if length - at > 2.2 else 9)) <= (deep(front, max(0, at - 2.5)) + (0 if at > 2.2 else 9)) else -1
    pale = lit(stone, 1.06)
    foot = lambda t: -max([b.step] + [deep(front, t + k) for k in (-0.9, 0, 0.9)]) - 0.6
    block(front, at - reach, at + reach, foot(at), -0.03, 0.05, 1.1, "osm-wall-stone", pale, "fte")
    rise = 0.36 if plain else 0.19
    room = (length - at if way > 0 else at) - reach + 0.6
    tread = 0.56 if plain else 0.28
    down = max(deep(front, max(0, min(length, at + (reach + k) * way))) for k in (0.5, 1.5, 2.5))
    tread = max(0.17, min(tread, room / max(1, math.ceil(down / rise)))) if not plain else tread    # (steeper, on a narrow front)
    y, t = -0.03 - rise, at + reach * way
    while y > -deep(front, max(0, min(length, t))) + 0.03 and room > 0:
        a, z = sorted((t, t + tread * way))
        block(front, a, z, foot(t), y, 0.05, 1.1, "osm-wall-stone", pale, "ft" + ("z" if way > 0 else "a"))
        y, t, room = y - rise, t + tread * way, room - tread
    # (From far off: the landing and the flight's slope, in one piece.)
    p, _, _, d, m = b.edges[front]
    on = lambda t_, y_, off: (p[0] + d[0] * t_ + m[0] * off, y_, p[1] + d[1] * t_ + m[1] * off)
    a, c, low = at - reach * way, at + reach * way, foot(at)
    if abs(t - c) < 0.01:                            # (no step below the landing: its end goes straight down)
        y = low
    b.stands.append([("osm-wall-stone", [on(a, low, 1.1), on(a, 0, 1.1), on(c, 0, 1.1), on(t, y, 1.1)] + ([on(t, low, 1.1)] if y - low > 0.02 else []), pale, (m[0], 0, m[1])),
                     ("osm-wall-stone", [on(a, 0, 0), on(c, 0, 0), on(c, 0, 1.1), on(a, 0, 1.1)], pale, (0, 1, 0)),
                     ("osm-wall-stone", [on(c, 0, 0), on(t, y, 0), on(t, y, 1.1), on(c, 0, 1.1)], pale, (d[0] * way * 0.5, 1, d[1] * way * 0.5)),
                     ("osm-wall-stone", [on(a, low, 0), on(a, 0, 0), on(a, 0, 1.1), on(a, low, 1.1)], lit(pale, 0.9), (-d[0] * way, 0, -d[1] * way))])
    if not plain:
        block(front, at - reach, at + reach, -0.03, 0.8, 0.98, 1.1, "osm-wall-stone", stone, "fte")
        o0 = at - reach * way
        a, z = sorted((o0, o0 + 0.12 * way))
        block(front, a, z, -0.03, 0.8, 0.05, 0.98, "osm-wall-stone", stone, "te")


def cellar(b, edges, front, free, deep, panel, glass, block, stone, trim, plain, seen):
    """The lower storey a downhill side shows: small windows high in the base, and a door at the ground."""
    if b.shed or b.church:
        return
    tallest = max(((deep(i, e[2] / 2), i) for i, e in enumerate(edges) if i != front and e[2] > 2.4 and free(*e[:2], e[4], 0.5)), default=(0, 0))
    for i, (p, q, length, d, m) in enumerate(edges):
        if length < 2.4 or not seen[i] or (i == front and b.step > 0.3):
            continue
        count = min(5, max(1, int(length / 3.4)))
        for k in range(count):
            t = length * (k + 0.5) / count
            e = min(deep(i, t - 0.6), deep(i, t + 0.6))
            if not free(p, q, m, t / length):
                continue
            if i == tallest[1] and k == count // 2 and e > 2.5:
                panel(i, t - 0.62, t + 0.62, -e - 0.3, -e + 2.1, 0.09, "osm-trim", lit(stone, 0.75))
                panel(i, t - 0.5, t + 0.5, -e - 0.3, -e + 2.0, 0.12, "osm-trim", hexc(DOORS[(i + count) % 5]))
            else:                                    # (and a storey under that, where the hill falls that far)
                y, h = -1.15, 0.6
                while e > 0.4 - y:
                    glass(i, t - 0.45, t + 0.45, y, y + h, 0.1)
                    if not plain:
                        panel(i, t - 0.6, t + 0.6, y + h, y + h + 0.17, 0.09, "osm-trim", lit(stone, 1.15))
                    y, h = y - 2.8, 1.0


def frame(o, b, edges, trim):
    done = set()                                     # (two walls in one line share the post between them)
    for p, q, length, d, m in edges:
        if length < 0.5:
            continue
        for k in range(max(1, round(length / 1.5)) + 1):
            t = length * k / max(1, round(length / 1.5))
            x, z = p[0] + d[0] * t + m[0] * 0.02, p[1] + d[1] * t + m[1] * 0.02
            if (round(x, 2), round(z, 2)) in done:
                continue
            done.add((round(x, 2), round(z, 2)))
            o.face("osm-trim", [(x - d[0] * 0.04, 0, z - d[1] * 0.04), (x + d[0] * 0.04, 0, z + d[1] * 0.04),
                                (x + d[0] * 0.04, b.top, z + d[1] * 0.04), (x - d[0] * 0.04, b.top, z - d[1] * 0.04)], trim, (m[0], 0, m[1]))


def flat_roof(o, b, edges, trim):
    """A flat roof: behind a parapet with a coping on a big building, a thin slab standing out over a small one."""
    n = len(b.ring)
    inner = grown(b.ring, -0.3)
    ok = b.area > 70 and min(e[2] for e in edges) > 0.9 and all(inside(p, b.ring) for p in inner)
    index = {(round(p[0], 2), round(p[1], 2)): i for i, p in enumerate(b.ring)}

    def lid(ring, y, col):
        for f in b.faces:
            at = [index.get((round(p[0], 2), round(p[2], 2))) for p in f]
            o.face(b.roof, [(*((ring[i][0], y, ring[i][1]) if i is not None else (p[0], y, p[2])),) for i, p in zip(at, f)], col, (0, 1, 0))
    coping = mix(b.colour, hexc("#c4beb0"), 0.7)
    if ok:
        deep = b.top - 0.4
        lid(inner, deep, b.tile)
        rim = grown(b.ring, 0.05)
        for i, (p, q, length, d, m) in enumerate(edges):
            j = (i + 1) % n
            a, c, u, v = rim[i], rim[j], inner[i], inner[j]
            o.face("osm-trim", [(a[0], b.top, a[1]), (c[0], b.top, c[1]), (v[0], b.top, v[1]), (u[0], b.top, u[1])], coping, (0, 1, 0))
            o.face("osm-trim", [(a[0], b.top - 0.14, a[1]), (c[0], b.top - 0.14, c[1]), (c[0], b.top, c[1]), (a[0], b.top, a[1])], lit(coping, 0.92), (m[0], 0, m[1]))
            o.face(b.wall, [(u[0], deep, u[1]), (v[0], deep, v[1]), (v[0], b.top, v[1]), (u[0], b.top, u[1])], lit(b.colour, 0.8), (-m[0], 0, -m[1]))
        if b.area > 260:  # a plant box on a big one, below its parapet's sight line
            x, z = sum(p[0] for p in b.ring) / n, sum(p[1] for p in b.ring) / n
            if inside((x, z), b.ring):
                box(o, "osm-trim", x, z, edges[0][3], 1.2, 0.8, deep, deep + 1.1, hexc("#8e9296"))
        return
    rim = grown(b.ring, 0.14)
    lid(rim, b.top, b.tile)
    for i, (p, q, length, d, m) in enumerate(edges):
        a, c = rim[i], rim[(i + 1) % n]
        o.face("osm-trim", [(a[0], b.top - 0.18, a[1]), (c[0], b.top - 0.18, c[1]), (c[0], b.top, c[1]), (a[0], b.top, a[1])], lit(trim, 0.92), (m[0], 0, m[1]))
        o.face("osm-trim", [(a[0], b.top - 0.18, a[1]), (c[0], b.top - 0.18, c[1]), (q[0], b.top - 0.18, q[1]), (p[0], b.top - 0.18, p[1])], lit(trim, 0.6), (0, -1, 0))


def box(o, mat, x, z, d, hx, hz, y0, y1, col, top=None):
    """A block standing square to the direction d: hx either side along it, hz across."""
    e = (-d[1], d[0])
    ring = [(x + d[0] * a + e[0] * c, z + d[1] * a + e[1] * c) for a, c in ((-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz))]
    for a, c in zip(ring, ring[1:] + ring[:1]):
        o.face(mat, [(a[0], y0, a[1]), (c[0], y0, c[1]), (c[0], y1, c[1]), (a[0], y1, a[1])], None,
               ((a[0] + c[0]) / 2 - x, 0, (a[1] + c[1]) / 2 - z), cols=[lit(col, 0.85)] * 2 + [col] * 2)
    o.face(mat, [(p[0], y1, p[1]) for p in ring], top or col, (0, 1, 0))


def ridge_of(b):
    """The roof's highest line's ends (one spot twice, for a pyramid)."""
    tops = sorted({(round(p[0], 2), round(p[2], 2)) for f in b.faces for p in f if p[1] > b.peak - 0.02})
    return tops[0], tops[-1]


def pitched_roof(o, b, edges, trim, far=False):
    """The roof's own planes, carried out past the walls: eaves and bargeboards with a gutter's shadow under them, and a
    ridge. The planes are where the generator's are, so its height is the same."""
    r0, r1 = ridge_of(b)
    mat, tile = b.roof, b.tile
    eave, thick = (0.32 if not b.shed else 0.16), 0.14
    gabled = bool(b.gables)
    n = len(edges)
    if gabled:
        verge = 0.2 if not b.shed else 0.1
        ends = [e for e in edges if any(math.dist(((e[0][0] + e[1][0]) / 2, (e[0][1] + e[1][1]) / 2), w) < 0.05 for w in (r0, r1))]
        sides = [e for e in edges if e not in ends]
        axis = sides[0][3]
        if (r1[0] - r0[0]) * axis[0] + (r1[1] - r0[1]) * axis[1] < 0:
            r0, r1 = r1, r0
        a0, a1 = [(w[0] + axis[0] * s * verge, w[1] + axis[1] * s * verge) for w, s in ((r0, -1), (r1, 1))]
        half = ends[0][2] / 2
        drop = b.rise * eave / half
        ye = b.top - drop
        for p, q, length, d, m in sides:
            s = 1 if d[0] * axis[0] + d[1] * axis[1] > 0 else -1
            e0 = (p[0] - d[0] * verge + m[0] * eave, p[1] - d[1] * verge + m[1] * eave)
            e1 = (q[0] + d[0] * verge + m[0] * eave, q[1] + d[1] * verge + m[1] * eave)
            t0, t1 = (a0, a1) if s > 0 else (a1, a0)
            up = (m[0] * b.rise, half, m[1] * b.rise)
            c0, c1 = lit(tile, 0.92), lit(tile, 1.05)
            o.face(mat, [(e0[0], ye, e0[1]), (e1[0], ye, e1[1]), (t1[0], b.peak, t1[1]), (t0[0], b.peak, t0[1])], None, up, cols=[c0, c0, c1, c1])
            if far:
                continue
            o.face("osm-trim", [(e0[0], ye - thick, e0[1]), (e1[0], ye - thick, e1[1]), (e1[0], ye, e1[1]), (e0[0], ye, e0[1])], lit(trim, 0.95), (m[0], 0, m[1]))
            if b.plain:
                continue
            # Under the eaves, back to the wall.
            w0, w1 = (e0[0] - m[0] * eave, e0[1] - m[1] * eave), (e1[0] - m[0] * eave, e1[1] - m[1] * eave)
            o.face("osm-trim", [(e0[0], ye - thick, e0[1]), (e1[0], ye - thick, e1[1]), (w1[0], b.top - thick, w1[1]), (w0[0], b.top - thick, w0[1])],
                   lit(trim, 0.55), (0, -1, 0))
            for e_, t_, k in ((e0, t0, -1), (e1, t1, 1)):
                # A bargeboard up the verge, and the roof's underside behind it to the gable.
                o.face("osm-trim", [(e_[0], ye - thick, e_[1]), (e_[0], ye, e_[1]), (t_[0], b.peak, t_[1]), (t_[0], b.peak - thick * 1.2, t_[1])],
                       trim, (d[0] * k, 0, d[1] * k))
                i_, j_ = [(w[0] - d[0] * k * verge, w[1] - d[1] * k * verge) for w in (e_, t_)]
                o.face("osm-trim", [(e_[0], ye - thick, e_[1]), (t_[0], b.peak - thick, t_[1]), (j_[0], b.peak - thick, j_[1]), (i_[0], ye - thick, i_[1])],
                       lit(trim, 0.5), (-m[0], -half, -m[1]))
    else:
        ring = [e[0] for e in edges]
        half = min(math.dist(p, min((r0, r1), key=lambda w: math.dist(p, w))) for p in ring)
        # How far in from its eaves each side's plane climbs to the ridge.
        rim = grown(ring, eave)
        for i, (p, q, length, d, m) in enumerate(edges):
            u, v = rim[i], rim[(i + 1) % n]
            tp, tq = [min((r0, r1), key=lambda w: math.dist(w, c)) for c in (p, q)]
            deep = (p[0] - tp[0]) * m[0] + (p[1] - tp[1]) * m[1]
            ye = b.top - b.rise * eave / max(deep, 0.5)
            ye = max(ye, b.top - 0.4)
            top = [(tq[0], b.peak, tq[1])] + ([(tp[0], b.peak, tp[1])] if tp != tq else [])
            c0, c1 = lit(tile, 0.92), lit(tile, 1.05)
            # (All four eaves are level, at the shallowest side's: a pyramid's sides differ by a few centimetres.)
            ye = b.top - b.rise * eave / max(edges_deep(edges, r0, r1), 0.5)
            ye = max(ye, b.top - 0.4)
            o.face(mat, [(u[0], ye, u[1]), (v[0], ye, v[1])] + top, None, (m[0] * b.rise, max(deep, 0.5), m[1] * b.rise), cols=[c0, c0] + [c1] * len(top))
            if not far:
                o.face("osm-trim", [(u[0], ye - thick, u[1]), (v[0], ye - thick, v[1]), (v[0], ye, v[1]), (u[0], ye, u[1])], lit(trim, 0.95), (m[0], 0, m[1]))
                if not b.plain:
                    o.face("osm-trim", [(u[0], ye - thick, u[1]), (v[0], ye - thick, v[1]), (q[0], b.top - thick, q[1]), (p[0], b.top - thick, p[1])],
                           lit(trim, 0.55), (0, -1, 0))
        a0, a1 = r0, r1
    if far or math.dist(a0, a1) < 0.4:
        return
    # The ridge's own tiles.
    L, d, m = edge(a0, a1)
    slope = b.rise / max(min(e[2] for e in edges) / 2, 0.5)
    for s in (-1, 1):
        w = 0.17
        o.face(mat, [(a0[0], b.peak + 0.05, a0[1]), (a1[0], b.peak + 0.05, a1[1]),
                     (a1[0] + m[0] * w * s, b.peak + 0.045 - w * slope, a1[1] + m[1] * w * s), (a0[0] + m[0] * w * s, b.peak + 0.045 - w * slope, a0[1] + m[1] * w * s)],
               lit(tile, 0.82), (m[0] * s * slope, 1, m[1] * s * slope))


def edges_deep(edges, r0, r1):
    return min((p[0] - w[0]) * m[0] + (p[1] - w[1]) * m[1] for p, q, _, _, m in edges
               for w in [min((r0, r1), key=lambda c: math.dist(c, ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)))])


def chimney(o, b, edges, r):
    """A stack at an end of the ridge, of brick (or the house's stone), a course proud at its head, and its pots."""
    r0, r1 = ridge_of(b)
    if r.random() < 0.5:
        r0, r1 = r1, r0
    long_ = max(edges, key=lambda e: e[2])[3]
    L = math.dist(r0, r1)
    mid = ((r0[0] + r1[0]) / 2, (r0[1] + r1[1]) / 2)
    ends = [(r0, r1)] + ([(r1, r0)] if L > 9 and b.gables and r.random() < 0.5 else [])
    mat, col = ("osm-wall-stone", lit(b.colour, 0.92)) if b.wall == "osm-wall-stone" and r.random() < 0.6 else ("osm-wall-brick", hexc(r.choice(["#9a5444", "#a65a46", "#8a4c3e"])))
    for a, z in ends:
        k = 0.42 / L if b.gables and L > 1 else 0.0
        x, zed = a[0] + (z[0] - a[0]) * k, a[1] + (z[1] - a[1]) * k
        half = min(e[2] for e in edges) / 2
        low = b.peak - b.rise * min(1, 0.7 / max(half, 0.7)) - 0.1
        box(o, mat, x, zed, long_, 0.3, 0.46, low, b.peak + 0.75, col)
        cap = lit(mix(col, hexc("#b0a898"), 0.35), 1.0)
        far = Obj("")
        far.part("stack")
        box(far, mat, x, zed, long_, 0.33, 0.48, low, b.peak + 1.17 if not b.plain else b.peak + 0.87, col, cap)
        b.stands.append([(mat, pts, cols[0], None) for mat, fs in far.faces.items() for pts, _, cols in fs])
        box(o, "osm-trim", x, zed, long_, 0.36, 0.52, b.peak + 0.75, b.peak + 0.87, cap, hexc("#6a625a"))
        for s in (-1, 1) if not b.plain else ():
            e = (-long_[1], long_[0])
            box(o, "osm-trim", x + e[0] * 0.22 * s, zed + e[1] * 0.22 * s, long_, 0.1, 0.1, b.peak + 0.87, b.peak + 1.17, hexc("#b06a4c"), hexc("#3a2a24"))


def draw_far(o, b):
    """From far off: its walls (a house's in the world's window texture, whole windows from its floor up), its base where
    that shows, its roof in its own shape."""
    o.part(b.name, b.stand, b.shift)
    n = len(b.ring)
    ring = b.ring
    if b.flat and n > 5:
        ring = fewer(b.ring, 1.6)
    house = not (b.barn or b.works or b.shed or b.church) and b.walls == "windows"
    mat = "osm-glass" if b.walls == "osm-glass" else "windows" if house else b.wall
    u, storeys = 0.0, max(1, round((b.top - 0.3) / 2.85))
    tuck = 0.0 if b.flat else 0.08   # (the walls stop just under the roof's planes, clear of them)
    stone = hexc("#a39c8c") if b.wall != "osm-wall-stone" else lit(b.colour, 0.78)
    for p, q in zip(ring, ring[1:] + ring[:1]):
        L, d, m = edge(p, q)
        low = min(b.g(p[0] + (q[0] - p[0]) * k / 4, p[1] + (q[1] - p[1]) * k / 4) for k in range(5))
        # (Down to 0.4 m under its floor the wall runs on: the window picture is plain there. Lower ground shows its base.)
        base = low < -0.36
        y0, uvs = 0.0 if base else min(low - 0.04, 0.0), None
        if mat == "windows":
            hill = max(b.g(p[0] + (q[0] - p[0]) * k / 8 + m[0] * 0.05, p[1] + (q[1] - p[1]) * k / 8 + m[1] * 0.05) for k in range(9))
            clear = 0 if hill < 0.25 else min(storeys, max(1, math.ceil((hill - 0.25) * storeys / (b.top - tuck))))
            if clear:                                # (the storeys the hill covers have no windows)
                over = clear * (b.top - tuck) / storeys
                o.face("osm-wall-stone" if b.cut else b.wall, [(p[0], y0, p[1]), (q[0], y0, q[1]), (q[0], over, q[1]), (p[0], over, p[1])],
                       lit(stone if b.cut else b.colour, 0.9), (m[0], 0, m[1]))
                y0 = over
            w = max(1, round(L / 2.4)) / 16          # (v runs down from the texture's top)
            down = (storeys - clear + max(0.0, -y0) * storeys / (b.top - tuck)) / 16
            uvs = [(u, down), (u + w, down), (u + w, 0), (u, 0)]
            u += w
        if y0 < b.top - tuck - 0.01:
            o.face(mat, [(p[0], y0, p[1]), (q[0], y0, q[1]), (q[0], b.top - tuck, q[1]), (p[0], b.top - tuck, p[1])], lit(b.colour, 0.94), (m[0], 0, m[1]), uvs)
        if base:
            o.face("osm-wall-stone", [(p[0], low - 0.8, p[1]), (q[0], low - 0.8, q[1]), (q[0], 0, q[1]), (p[0], 0, p[1])], lit(stone, 0.9), (m[0], 0, m[1]))
    if b.flat:
        if ring is b.ring:
            for f in b.faces:
                o.face(b.roof, [p[:3] for p in f], b.tile, (0, 1, 0))
        else:
            for t in ears(ring):
                o.face(b.roof, [(p[0], b.top, p[1]) for p in t], b.tile, (0, 1, 0))
        return
    mid = [sum(p[k] for p in b.ring) / n for k in (0, 1)]
    for f in b.gables:
        apex = max(f, key=lambda p: p[1])
        o.face(b.wall, [(p[0], p[1] - tuck, p[2]) for p in f], lit(b.colour, 0.94), (apex[0] - mid[0], 0, apex[2] - mid[1]))
    pitched_roof(o, b, b.edges, b.colour, far=True)


def fewer(ring, tolerance):
    """The ring with the corners that change it least taken out, down to `tolerance` metres or 4 corners."""
    ring = list(ring)
    while len(ring) > 4:
        def off(i):
            a, p, c = ring[i - 1], ring[i], ring[(i + 1) % len(ring)]
            L = math.dist(a, c)
            return abs((c[0] - a[0]) * (a[1] - p[1]) - (a[0] - p[0]) * (c[1] - a[1])) / L if L > 1e-6 else 0
        i = min(range(len(ring)), key=off)
        if off(i) > tolerance:
            break
        del ring[i]
    return ring


def ears(ring):
    """A simple polygon in triangles (ears cut one at a time)."""
    ring, out = list(ring), []
    sign = 1 if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1])) > 0 else -1

    def turn(a, b, c):
        return ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])) * sign
    while len(ring) > 3:
        for i in range(len(ring)):
            a, p, c = ring[i - 1], ring[i], ring[(i + 1) % len(ring)]
            if turn(a, p, c) > 0 and not any(q not in (a, p, c) and turn(a, p, q) >= 0 and turn(p, c, q) >= 0 and turn(c, a, q) >= 0 for q in ring):
                out.append((a, p, c))
                del ring[i]
                break
        else:
            break
    return out + ([tuple(ring)] if len(ring) == 3 else [])


# MARK: Roads

ROADS = {  # what each is drawn in (its colour is materials.json's), and its cross-section: (across, shade, colour mixed in, how much)
    "drape-osm-road": [(-1, 0.86, "#8a8272", 0.55), (-0.8, 0.92, "#7a746a", 0.12), (0, 1.04, "#6a6a6c", 0.0), (0.8, 0.92, "#7a746a", 0.12), (1, 0.86, "#8a8272", 0.55)],
    "drape-osm-track": [(-1, 0.7, "#6a7040", 0.6), (-0.55, 1.02, "#9a8a6a", 0), (0, 0.8, "#66743c", 0.65), (0.55, 1.0, "#9a8a6a", 0), (1, 0.7, "#6a7040", 0.6)],
    "drape-osm-path": [(-1, 0.74, "#6e7444", 0.55), (0, 1.03, "#b0a286", 0), (1, 0.74, "#6e7444", 0.55)],
    "drape-osm-paving": [(-1, 0.8, "#8a867c", 0.3), (0, 1.0, "#a8a49c", 0), (1, 0.8, "#8a867c", 0.3)],
}
BASE = {"drape-osm-road": "#4e4e52", "drape-osm-track": "#9a8a6a", "drape-osm-path": "#b0a286", "drape-osm-paving": "#a8a49c"}


def ribbons(parts):
    """The generator's strips again: (material, [(right, left, lift)]) a road, from its pairs of triangles."""
    out = []
    for _, _, mats in parts:
        for mat, faces in mats.items():
            quads = [(a[0], a[1], b[1], b[2]) for a, b in zip(faces[::2], faces[1::2])]  # r0 r1 l1 l0
            line = []
            for r0, r1, l1, l0 in quads:
                if line and (line[-1][0] != r0[:3] or line[-1][1] != l0[:3]):
                    out.append((mat, line))
                    line = []
                if not line:
                    line.append((r0[:3], l0[:3]))
                line.append((r1[:3], l1[:3]))
            if line:
                out.append((mat, line))
    return out


def road_model(parts, about, away, ground):
    o, far = Obj(about), Obj(about + " From far off.")
    o.part("roads")
    far.part("roads")
    r = random.Random(7)
    lines = ribbons(parts)
    # The far version: fewer points along, the same width and colours, within 5,000 triangles.
    tolerance = 0.8
    while True:
        thin = [(mat, thinned(line, tolerance, ground, tolerance * 0.4)) for mat, line in lines]
        if sum(2 * (len(line) - 1) for _, line in thin) <= 4600:
            break
        tolerance *= 1.3
    for mat, line in thin:
        c = lit(mix((1, 1, 1), tuple(p / q for p, q in zip(hexc("#8a8272"), hexc(BASE[mat]))), 0.12 if mat == "drape-osm-road" else 0.0), 0.93)
        for (r0, l0), (r1, l1) in zip(line, line[1:]):
            far.face(mat, [r0, r1, l1, l0], c, (0, 1, 0))
    for mat, line in lines:
        section = ROADS[mat]
        mid = [((p[0] + q[0]) / 2, (p[2] + q[2]) / 2) for p, q in line]
        near = min(away(*p) for p in mid[::3])
        # Its points along: those where it or the ground bends.
        line = thinned(line, 0.08 if near < 40 else 0.15, ground, 0.05 if near < 150 else 0.08, 24 if near < 40 else 60)
        if near > 70:                                # (and past 70 m its middle and its edges only)
            section = section[::2]
        width = math.dist(*line[0])
        base = hexc(BASE[mat])
        cols, tone = [], 1.0
        rows = []
        for k, (right, left) in enumerate(line):
            tone = max(0.9, min(1.06, tone + r.uniform(-0.05, 0.05)))
            row = []
            for x, shade, other, much in section:
                # Its edges wander by up to a tenth of a metre a side, as a lane's do.
                x = x * (1 + (r.uniform(-0.12, 0.12) / width if abs(x) == 1 and 0 < k < len(line) - 1 else 0))
                t = (x + 1) / 2
                p = tuple(a + (b - a) * t for a, b in zip(right, left))
                want = mix(base, hexc(other), much * r.uniform(0.75, 1.15) if much else 0)
                row.append((p, tuple(min(1.0, w / b * shade * tone * 0.94) for w, b in zip(want, base))))
            rows.append(row)
        for a, b in zip(rows, rows[1:]):
            for i in range(len(section) - 1):
                o.face(mat, [a[i][0], b[i][0], b[i + 1][0], a[i + 1][0]], None, (0, 1, 0), cols=[a[i][1], b[i][1], b[i + 1][1], a[i + 1][1]])
        if mat == "drape-osm-road" and width > 6:
            dashes(o, line)
    return o, far


def dashes(o, line):
    """A road's centre line: 2 m of paint every 8 m, a little worn."""
    mid = [tuple((a + b) / 2 for a, b in zip(p, q)) for p, q in line]
    at, next_ = 0.0, 3.0
    for a, b in zip(mid, mid[1:]):
        L = math.hypot(b[0] - a[0], b[2] - a[2])
        while next_ + 2 < at + L:
            t0, t1 = (next_ - at) / L, (next_ + 2 - at) / L
            if t0 >= 0:
                n = ((b[2] - a[2]) / L * 0.06, -(b[0] - a[0]) / L * 0.06)
                p, q = [tuple(u + (v - u) * t for u, v in zip(a, b)) for t in (t0, t1)]
                y = p[1] + 0.02
                o.face("drape-osm-line", [(p[0] - n[0], y, p[2] - n[1]), (q[0] - n[0], y, q[2] - n[1]), (q[0] + n[0], y, q[2] + n[1]), (p[0] + n[0], y, p[2] + n[1])],
                       (0.9, 0.9, 0.88), (0, 1, 0))
            next_ += 8
        at += L


def thinned(line, tolerance, ground, dip, longest=60):
    """A strip with the points along it left out where its middle bends less than `tolerance` metres and the ground under
    both its edges is within `dip` metres of a straight line, so it isn't lost under a hump (Douglas and Peucker's way)."""
    mid = [((p[0] + q[0]) / 2, (p[2] + q[2]) / 2) for p, q in line]
    high = [(ground(p[0], p[2]), ground(q[0], q[2])) for p, q in line]
    keep = {0, len(line) - 1}

    def cut(i, j):
        if j - i < 2:
            return
        a, b = mid[i], mid[j]
        L = math.dist(a, b)
        best, at = -1, (i + j) // 2
        for k in range(i + 1, j):
            p = mid[k]
            d = abs((b[0] - a[0]) * (a[1] - p[1]) - (a[0] - p[0]) * (b[1] - a[1])) / L if L > 1e-6 else math.dist(a, p)
            t = (k - i) / (j - i)
            d = max([d / tolerance] + [abs(high[i][s] + (high[j][s] - high[i][s]) * t - high[k][s]) / dip for s in (0, 1)])
            if d > best:
                best, at = d, k
        if best > 1 or L > longest:
            if best <= 1:
                at = (i + j) // 2
            keep.add(at)
            cut(i, at)
            cut(at, j)
    cut(0, len(line) - 1)
    return [line[k] for k in sorted(keep)]


# MARK: Materials

WALLS = {
    "osm-wall-brick": {"build": {"wall": "brick", "roof": "slate", "seed": 0.11}},
    "osm-wall-stone": {"build": {"wall": "rubble", "roof": "stone-slab", "seed": 0.29}},
    "osm-wall-render": {"roughness": 0.95, "texture": "base:render-rough.png", "normal": "base:render-rough-n.png", "project": "box", "tile": 2, "contrast": 0.4},
    "osm-wall-board": {"build": {"wall": "weatherboard", "roof": "screed", "seed": 0.67}},
    "osm-wall-clad": {"build": {"wall": "battens", "roof": "screed", "seed": 0.83}},
}
LAID = {
    "drape-osm-road": {"color": BASE["drape-osm-road"], "roughness": 0.95, "texture": "base:gravel.png", "normal": "base:gravel-n.png", "project": "box", "tile": 1.4, "contrast": 0.8},
    "drape-osm-track": {"color": BASE["drape-osm-track"], "roughness": 0.95, "texture": "base:gravel.png", "normal": "base:gravel-n.png", "project": "box", "tile": 2.2},
    "drape-osm-path": {"color": BASE["drape-osm-path"], "roughness": 0.95, "texture": "base:gravel.png", "normal": "base:gravel-n.png", "project": "box", "tile": 1.6},
    "drape-osm-paving": {"color": BASE["drape-osm-paving"], "roughness": 0.9, "texture": "base:concrete.png", "normal": "base:concrete-n.png", "project": "box", "tile": 2, "contrast": 0.8},
}


LIMIT = 13200


def draw_level(o, b, level, looks):
    if level == 2:
        b.stands = []
        draw_far(o, b)
    else:
        draw(o, b, looks, plain=level == 1)


def main(hook=None):
    args = sys.argv[1:]
    only = materials = None
    if "--only" in args:
        i = args.index("--only")
        only = set(args[i + 1].split(","))
        del args[i:i + 2]
    if "--materials" in args:
        i = args.index("--materials")
        materials = args[i + 1]
        del args[i:i + 2]
    source, out = args[0], args[1] if len(args) > 1 else os.path.join(MAP, "models")
    props = json.load(open(os.path.join(MAP, "props.json")))["props"]
    at = {p["model"]: p["at"] for p in props if "at" in p}
    route = json.load(open(os.path.join(MAP, "map.json")))["routes"][0]["points"]
    names = sorted(os.path.basename(f)[:-4] for f in glob.glob(os.path.join(source, "osm-*.obj")) if ".far" not in f and "clear" not in f)
    parts = {n: read(os.path.join(source, n + ".obj")) for n in names}
    # Every road's middle, in the map's metres, in 60 m squares: a house's front looks to the nearest.
    grid = {}

    def put(x, z):
        grid.setdefault((int(x // 60), int(z // 60)), []).append((x, z))
    for (a, b) in zip(route, route[1:] + route[:1]):
        n = max(1, int(math.dist(a, b) // 6))
        for k in range(n):
            put(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n)
    for n in names:
        if n.startswith("osm-roads"):
            for mat, line in ribbons(parts[n]):
                if mat == "drape-osm-road" or mat == "drape-osm-paving":
                    for p, q in line:
                        put((p[0] + q[0]) / 2 + at[n][0], (p[2] + q[2]) / 2 + at[n][1])
    paved = {}                                       # every road's and path's middle and half its width, in 20 m squares

    def pave(a, b, half):
        n = max(1, int(math.dist(a, b) // 3))
        for k in range(n):
            x, z = a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n
            paved.setdefault((int(x // 20), int(z // 20)), []).append((x, z, half))
    for a, b in zip(route, route[1:] + route[:1]):
        pave(a, b, 5.0)
    for n in names:
        if n.startswith("osm-roads"):
            for mat, line in ribbons(parts[n]):
                mid = [((p[0] + q[0]) / 2 + at[n][0], (p[2] + q[2]) / 2 + at[n][1]) for p, q in line]
                for a, b in zip(mid, mid[1:]):
                    pave(a, b, math.dist(*line[0]) / 2)

    def off_road(x, z, gap):
        i, k = int(x // 20), int(z // 20)
        return not any(math.dist((x, z), w[:2]) < w[2] + gap for a in (-1, 0, 1) for c in (-1, 0, 1) for w in paved.get((i + a, k + c), []))
    buildings = {n: [Building(name, pivot, mats) for name, pivot, mats in parts[n]] for n in names if not n.startswith("osm-roads")}
    base = json.load(open(os.path.join(MAP, "map.json")))["world"]["terrain"]["base"]
    ground = Heights(MAP, base).at
    ride = []
    for a, b in zip(route, route[1:] + route[:1]):
        c = max(1, round(math.dist(a, b) / 8))
        ride += [(a[0] + (b[0] - a[0]) * t / c, a[1] + (b[1] - a[1]) * t / c) for t in range(c)]
    along = {}
    for p in ride:
        along.setdefault((int(p[0] // 300), int(p[1] // 300)), []).append(p)

    def from_ride(x, z, within=300):
        """The ride's spots within so many metres of a place, the nearest first."""
        i, k = int(x // 300), int(z // 300)
        return sorted((math.dist(p, (x, z)), p) for a in (-1, 0, 1) for c in (-1, 0, 1) for p in along.get((i + a, k + c), []) if math.dist(p, (x, z)) < within)
    everything = [b for bs in buildings.values() for b in bs]
    near = {}

    def cells(b):
        xs, zs = [p[0] for p in b.map], [p[1] for p in b.map]
        return [(i, k) for i in range(int(min(xs) // 30), int(max(xs) // 30) + 1) for k in range(int(min(zs) // 30), int(max(zs) // 30) + 1)]
    for n, bs in buildings.items():
        for b in bs:
            b.tag, b.at = f"{n}/{b.name}", (b.pivot[0] + at[n][0], b.pivot[2] + at[n][1])
            b.map = [(x + b.at[0], z + b.at[1]) for x, z in b.ring]
            b.away = min((d for d, _ in from_ride(*b.at)), default=999)
            for c in cells(b):
                near.setdefault(c, []).append(b)
    # Boxes the generator squared up (every pitched one) can reach a little into the next house: cut back to its wall.
    pairs = {(a.tag, b.tag): (a, b) for bs in near.values() for a in bs for b in bs if a.tag < b.tag}
    for key in sorted(pairs):
        a, b = sorted(pairs[key], key=lambda b: (b.flat, b.area))
        if a not in everything or b not in everything:
            continue
        both = shared(a.map, b.map)
        if both < 0.02:
            continue
        cut = cut_back(a, b) if not a.flat and len(a.ring) == 4 else None
        if cut is None and both > 0.15 * a.area:
            print(f"  {a.tag} left out: {both:.1f} m2 of its {a.area:.0f} is inside {b.tag}")
            buildings[a.tag.split("/")[0]].remove(a)
            everything.remove(a)
            for c in cells(a):
                near[c].remove(a)
        elif cut is None:
            print(f"  {a.tag} and {b.tag} share {both:.1f} m2, left")
        elif cut > 0.25:
            print(f"  {a.tag} cut back {cut:.2f} m from {b.tag}")

    def blocked(x, z, me):
        return any(b is not me and inside((x, z), b.map) for b in near.get((int(x // 30), int(z // 30)), []))

    def road(x, z):
        i, k = int(x // 60), int(z // 60)
        spots = [p for a in (-1, 0, 1) for c in (-1, 0, 1) for p in grid.get((i + a, k + c), [])]
        if not spots:
            return (0.0, 1.0)
        p = min(spots, key=lambda p: math.dist(p, (x, z)))
        L = max(math.dist(p, (x, z)), 0.01)
        return ((p[0] - x) / L, (p[1] - z) / L)

    def sees(b, i, within):
        """Whether the ride sees wall i of b from within so many metres, past the other houses."""
        p, q, length, d, m = b.edges[i]
        w = (b.at[0] + (p[0] + q[0]) / 2 + m[0] * 0.6, b.at[1] + (p[1] + q[1]) / 2 + m[1] * 0.6)
        spots = [s for _, s in from_ride(*w, within=within) if (s[0] - w[0]) * m[0] + (s[1] - w[1]) * m[1] > 0.15 * math.dist(s, w)]
        for s in spots[::max(1, len(spots) // 12)]:
            c = max(1, int(math.dist(s, w) / 3))
            if not any(blocked(w[0] + (s[0] - w[0]) * k / c, w[1] + (s[1] - w[1]) * k / c, b) for k in range(c)):
                return True
        return False
    # Seated by the ground; one the hill reaches the eaves of is left out, and what stood by it seated again.
    b_clear = lambda b: lambda x, z, gap: not blocked(x + b.at[0], z + b.at[1], b) and off_road(x + b.at[0], z + b.at[1], gap)
    for b in everything:
        b.clear = b_clear(b)
        seat(b, blocked, road, ground)
    gone = []
    while True:
        lost = [b for b in everything if b.most > b.top - 0.35]
        if not lost:
            break
        for b in lost:
            gone.append(b)
            buildings[b.tag.split("/")[0]].remove(b)
            everything.remove(b)
            for c in cells(b):
                near[c].remove(b)
        for b in everything:
            if any(math.dist(a.at, b.at) < 60 for a in lost):
                seat(b, blocked, road, ground)
    for b in sorted(gone, key=lambda b: b.tag):
        print(f"  {b.tag} at [{b.at[0]:.0f}, {b.at[1]:.0f}] left out: the ground is {b.most:.1f} m over its floor, its eaves {b.top:.1f} ({b.away:.0f} m from the ride)")
    if hook:
        return hook(everything, sees, ground)
    keys = {}
    for n in names:
        if only and n not in only:
            continue
        if n.startswith("osm-roads"):
            o, far = road_model(parts[n], "Roads and paths from OpenStreetMap (ODbL), laid on the ground.",
                                lambda x, z: min((d for d, _ in from_ride(x + at[n][0], z + at[n][1])), default=999),
                                lambda x, z: ground(x + at[n][0], z + at[n][1]))
        else:
            about = "Buildings from OpenStreetMap (ODbL), each a stand part on the ground at its door"
            o, far = Obj(about + "."), Obj(about + ", from far off.")
            # In full within 120 m of the ride, plain to 300 m, then as from far off (as
            # are those behind other houses all along it); the furthest give way to keep a tile
            # within LIMIT triangles.
            told = []
            for b in buildings[n]:
                sizes = []
                looks = [sees(b, i, 130 if b.away <= 120 else 300) for i in range(len(b.edges))] if b.away <= 300 else None
                for level in range(3):
                    t = Obj("")
                    draw_level(t, b, level, looks)
                    sizes.append(t.count)
                told.append([2 if not looks or not any(looks) and b.away > 60 else 0 if b.away <= 120 and any(looks) else 1, b, sizes, looks])
            for level in (1, 0):
                for row in sorted((x for x in told if x[0] == level), key=lambda x: -x[1].away):
                    if sum(x[2][x[0]] for x in told) <= LIMIT:
                        break
                    row[0] += 1
            for level, b, _, looks in told:
                draw_level(o, b, level, looks)
            # What stands out (ramps, steps, chimneys) goes in the far version too, the nearest houses' first, as far as
            # its 5,000 triangles go.
            spare = Obj("")
            for _, b, _, _ in told:
                draw_far(spare, b)
            left, kept = 4950 - spare.count, set()
            for b, k in sorted(((b, k) for _, b, _, _ in told for k in range(len(b.stands))), key=lambda x: (x[0].away, x[1])):
                cost = sum(len(f[1]) - 2 for f in b.stands[k])
                if cost <= left:
                    left -= cost
                    kept.add((b.tag, k))
            for _, b, _, _ in told:
                draw_far(far, b)
                for k, faces in enumerate(b.stands):
                    if (b.tag, k) in kept:
                        for mat, pts, col, way in faces:
                            far.face(mat, pts, col, way)
            tiers = [sum(x[0] == k for x in told) for k in range(3)]
        used = set()
        for tag, obj in (("", o), (".far", far)):
            text = obj.text()
            used |= {l.split()[1] for l in text.splitlines() if l.startswith("usemtl")}
            with open(os.path.join(out, n + tag + ".obj"), "w") as f:
                f.write(text)
        for m in used:
            look = WALLS.get(m) or LAID.get(m)
            if look:
                keys[f"{n}/{m}"] = look
        print(f"{n:24} {o.count:6} {far.count:6}", "" if n.startswith("osm-roads") else tiers)
    if materials:
        json.dump(keys, open(materials, "w"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
