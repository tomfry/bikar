#!/usr/bin/env python3
"""Draws Content/Base/textures/checker.png, the debug picture for a projected texture's scale and direction.

512 x 512 px, an 8 x 8 checkerboard of two mid greys (so it reads as detail over any colour), and in each square an
arrow pointing up the picture (the "along" direction a texture's grain runs), its left half light and its right half
dark, so a mirrored projection shows at once (the dark half on the left). Plain Python, nothing to install:

    python3 -I Tools/textures/make_checker.py [out.png]
"""
import os
import struct
import sys
import zlib

SIZE = 512
SQUARES = 8
CELL = SIZE // SQUARES          # 64 px a square
GREYS = (110, 160)              # the checkerboard's two greys
LEFT, RIGHT = 235, 45           # the arrow's left (light) and right (dark) halves
SUB = 4                         # 4 x 4 samples a pixel, for smooth edges

# The arrow in a square's own pixels (y down): its head's tip, its head's base, and its shaft.
TIP = (CELL / 2, CELL * 0.12)
HEAD_Y, HEAD_HALF = CELL * 0.47, CELL * 0.29
SHAFT_HALF, SHAFT_END = CELL * 0.095, CELL * 0.88


def in_arrow(x, y):
    """Whether (x, y) is inside the arrow."""
    cx, ty = TIP
    if ty <= y <= HEAD_Y:
        half = HEAD_HALF * (y - ty) / (HEAD_Y - ty)
        return abs(x - cx) <= half
    return HEAD_Y < y <= SHAFT_END and abs(x - cx) <= SHAFT_HALF


def arrow_tile():
    """Each pixel of one square: (coverage of the arrow's left half, of its right half), 0 to 1."""
    tile = []
    for py in range(CELL):
        row = []
        for px in range(CELL):
            left = right = 0
            for sy in range(SUB):
                for sx in range(SUB):
                    x = px + (sx + 0.5) / SUB
                    y = py + (sy + 0.5) / SUB
                    if in_arrow(x, y):
                        if x < CELL / 2:
                            left += 1
                        else:
                            right += 1
            row.append((left / SUB ** 2, right / SUB ** 2))
        tile.append(row)
    return tile


def png(width, height, rows):
    """An 8-bit RGB PNG (non-interlaced, marked sRGB) of rows of bytes."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"sRGB", b"\x00")
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "..", "Content", "Base",
                                                              "textures", "checker.png")
    tile = arrow_tile()
    rows = []
    for y in range(SIZE):
        row = bytearray()
        for x in range(SIZE):
            grey = GREYS[(x // CELL + y // CELL) % 2]
            left, right = tile[y % CELL][x % CELL]
            v = round(grey * (1 - left - right) + LEFT * left + RIGHT * right)
            row += bytes((v, v, v))
        rows.append(row)
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "wb") as f:
        f.write(png(SIZE, SIZE, rows))
    print("wrote", os.path.normpath(out))


if __name__ == "__main__":
    main()
