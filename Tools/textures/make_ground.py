#!/usr/bin/env python3
"""Makes the ground's pictures that aren't photographs as they come, in Content/Base/textures:

- `ground-paving.png` and `ground-paving-n.png`: a city's paving slabs, laid in courses 0.6 m deep over a copy 2.4 m
  across, their joints broken from one course to the next. Each slab is a piece of `concrete.png`'s own grain, a shade
  lighter or darker than its neighbours, with a dark joint and a worn edge.
- `ground-dirt.png`, evened out: its broad light and dark bands (which would draw stripes across a field's edge, copy
  after copy) divided out, its stones and grain kept. Running it again changes next to nothing.

Plain Python, nothing to install. `fetch_base_textures.sh` runs it after it has fetched the photographs:

    python3 -I Tools/textures/make_ground.py [Content/Base/textures]
"""
import os
import random
import struct
import sys
import zlib

SIZE = 512
COPY = 2.4                                      # metres a copy covers (Base/theme.json's `tile`)
COURSE = 0.6                                    # metres, front to back
LENGTHS = ((0.9, 0.6, 0.9), (0.6, 0.6, 0.6, 0.6), (0.6, 0.9, 0.9), (0.9, 0.9, 0.6))
SHIFTS = (0.0, 0.35, 0.15, 0.5)                 # each course's start, so no joint runs through
JOINT = 1.6                                     # pixels either side of a joint's middle
WORN = 5.0                                      # pixels over which a slab's edge is worn


def read(path):
    """An 8-bit RGB PNG's rows (non-interlaced)."""
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", path
    at, idat, width, height = 8, b"", 0, 0
    while at < len(data):
        n, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + n]
        if kind == b"IHDR":
            width, height, depth, colour, _, _, interlace = struct.unpack(">IIBBBBB", body)
            assert (depth, colour, interlace) == (8, 2, 0), path
        elif kind == b"IDAT":
            idat += body
        at += 12 + n
    raw, stride, rows, prev = zlib.decompress(idat), width * 3, [], bytearray(width * 3)
    for y in range(height):
        f, row = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = row[i - 3] if i >= 3 else 0
            b = prev[i]
            if f == 1:
                row[i] = (row[i] + a) & 255
            elif f == 2:
                row[i] = (row[i] + b) & 255
            elif f == 3:
                row[i] = (row[i] + (a + b) // 2) & 255
            elif f == 4:
                c = prev[i - 3] if i >= 3 else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(row)
        prev = row
    return rows


def write(path, rows):
    """An 8-bit RGB PNG (non-interlaced, marked sRGB), its rows filtered by the row above."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    raw, prev = bytearray(), bytes(len(rows[0]))
    for r in rows:
        raw += b"\x02" + bytes((v - p) & 255 for v, p in zip(r, prev))
        prev = r
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", len(rows[0]) // 3, len(rows), 8, 2, 0, 0, 0))
                + chunk(b"sRGB", b"\x00") + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))
    print("wrote", os.path.normpath(path))


def byte(v):
    return max(0, min(255, round(v)))


def blurred(g, radius):
    """A grid blurred over `radius` cells, three box passes each way, wrapping round."""
    n, w = len(g), 2 * radius + 1
    for _ in range(3):
        for _ in range(2):
            out = []
            for row in g:
                s, line = sum(row[i % n] for i in range(-radius, radius + 1)), []
                for i in range(n):
                    line.append(s / w)
                    s += row[(i + radius + 1) % n] - row[(i - radius) % n]
                out.append(line)
            g = [list(c) for c in zip(*out)]
    return g


def even(rows, radius):
    """A picture with each channel's broad light and dark divided out."""
    out = [bytearray(len(r)) for r in rows]
    for c in range(3):
        g = [[float(v) for v in r[c::3]] for r in rows]
        broad = blurred(g, radius)
        mean = sum(map(sum, g)) / (SIZE * SIZE)
        for y in range(SIZE):
            out[y][c::3] = bytes(byte(g[y][x] * mean / max(broad[y][x], 1)) for x in range(SIZE))
    return out


def paving(colour, normal):
    """The slabs' picture and normal map, from the concrete's (evened out)."""
    px, rng = SIZE / COPY, random.Random(24)
    slabs = []                                  # (top, bottom, left, right, shade, where its grain is from)
    for k, lengths in enumerate(LENGTHS):
        x = SHIFTS[k]
        for length in lengths:
            slabs.append((k * COURSE * px, (k + 1) * COURSE * px, x * px, (x + length) * px, rng.uniform(0.9, 1.09),
                          (rng.randrange(SIZE), rng.randrange(SIZE)), (rng.uniform(-3, 3), rng.uniform(-3, 3))))
            x += length
    out, bumps = [], []
    for y in range(SIZE):
        row, bump, course = bytearray(), bytearray(), [s for s in slabs if s[0] <= y + 0.5 < s[1]]
        for x in range(SIZE):
            for top, bottom, left, right, shade, (ox, oy), tilt in course:
                u = (x + 0.5 - left) % SIZE
                if u < right - left:
                    break
            sides = (u, right - left - u, y + 0.5 - top, bottom - y - 0.5)
            edge = min(sides)
            gx, gy = (x + ox) % SIZE, (y + oy) % SIZE
            v = shade * (0.42 if edge < JOINT else 0.86 + 0.14 * min((edge - JOINT) / WORN, 1))
            row += bytes(byte(colour[gy][gx * 3 + c] * v) for c in range(3))
            # Its normal: the grain's, softened, tipped down into the joint at each edge (green down the picture).
            slope = max(0.0, 1 - max(edge - JOINT * 0.4, 0) / WORN) * 60
            nx, ny = (normal[gy][gx * 3] - 128) * 0.6 + tilt[0], (normal[gy][gx * 3 + 1] - 128) * 0.6 + tilt[1]
            side = sides.index(edge)
            nx += (-slope, slope, 0, 0)[side]
            ny += (0, 0, -slope, slope)[side]
            nz = max(1 - (nx * nx + ny * ny) / 16129, 0.05) ** 0.5
            bump += bytes((byte(128 + nx), byte(128 + ny), byte(128 + 127 * nz)))
        out.append(row)
        bumps.append(bump)
    return out, bumps


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "Content", "Base", "textures")
    write(os.path.join(folder, "ground-dirt.png"), even(read(os.path.join(folder, "ground-dirt.png")), 36))
    concrete = even(read(os.path.join(folder, "concrete.png")), 24)
    colour, normal = paving(concrete, read(os.path.join(folder, "concrete-n.png")))
    write(os.path.join(folder, "ground-paving.png"), colour)
    write(os.path.join(folder, "ground-paving-n.png"), normal)


if __name__ == "__main__":
    main()
