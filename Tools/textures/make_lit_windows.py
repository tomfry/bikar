#!/usr/bin/env python3
"""Draws the light of the world's windows at night: Content/Base/textures/window-wall-lit.png, in plain Python, nothing to install.

    python3 Tools/textures/make_lit_windows.py [--out FILE]

16 × 16 windows of 32 pixels, over window-wall.png's. Which are lit, and which of them in a cool colour, stays as it is: the
engine's `windowLitCells` and the buildings' far versions (Tools/models/lit_panes.py) know them by place.
Each lit window is a room: a ceiling lamp's glow falling off to the floor, curtains or a blind lit from behind, a lampshade."""
import os, struct, sys, zlib

FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'Content', 'Base', 'textures', 'window-wall-lit.png')
SIDE, CELL = 512, 32
# The lit windows, row by row, and those in a cool colour.
LIT = [[0, 2, 3, 10, 12, 15], [2, 5, 6, 8, 15], [0, 14], [1, 4, 5, 6, 8, 11, 14], [6, 12, 13, 14], [3, 4, 6, 7, 8, 11, 15],
       [1, 2, 6, 7, 10], [4, 7, 9, 10, 13, 14, 15], [5, 6, 12, 13], [1, 2, 5, 6, 8, 9, 12, 15], [3, 4, 8, 13], [3, 5, 6, 8, 15],
       [3, 4, 5, 8, 15], [4, 5, 7, 8, 9, 10, 12, 13, 14, 15], [0, 2, 3, 9], [5, 6, 7, 9, 13, 15]]
BLUE = [[10], [6], [14], [4], [6, 12, 13], [3, 7, 11], [7], [4, 7, 9, 14], [], [5, 15], [4, 13], [8], [3, 4, 5, 8, 15], [4, 7, 12], [2], [6, 9]]
# A room's light and its curtains, most of them lamplight; the cool ones a television, a fish tank, a bar's neon.
WARM = [('#ffb648', '#e0542e'), ('#ffc869', '#c93a4e'), ('#ffa24a', '#a8382c'), ('#ffd98c', '#e08a3a'), ('#ffae5c', '#d8457a'),
        ('#ff9a62', '#c22f5a'), ('#ffc04e', '#2f9a8c'), ('#ff8f7a', '#e0407a'), ('#ffd070', '#8a4ab8'), ('#ffb23c', '#e86a2a')]
COOL = [('#5cb4ff', '#3a5ad0'), ('#74e4d8', '#1f8a9a'), ('#c48cff', '#d040a0'), ('#8fd0ff', '#4a6ad8'), ('#ff7ac0', '#8a3ac8')]


def rgb(h): return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))
def mix(a, b, t): return tuple(x + (y - x) * t for x, y in zip(a, b))


def write(path, px):
    raw = b''.join(b'\0' + b''.join(bytes(max(0, min(255, round(v))) for v in p) + b'\xff' for p in row) for row in px)
    def chunk(k, b): return struct.pack('>I', len(b)) + k + b + struct.pack('>I', zlib.crc32(k + b))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', SIDE, SIDE, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def dice(i, j, k):
    h = (i * 374761393 + j * 668265263 + k * 1274126177) & 0xffffffff
    h = ((h ^ (h >> 13)) * 1103515245) & 0xffffffff
    return (h ^ (h >> 16)) & 0xffff


def room(i, j, cool):
    """One window's 32 × 32 pixels of light."""
    light, cloth = (rgb(c) for c in (COOL if cool else WARM)[dice(i, j, 1) % (len(COOL) if cool else len(WARM))])
    kind = dice(i, j, 2) % 6                    # 0, 1 curtains drawn back; 2 a blind half down; 3 curtains closed; 4, 5 the room
    lamp = 8 + dice(i, j, 3) % 16; strength = .82 + .18 * dice(i, j, 4) / 65535
    shade = dice(i, j, 6) % 3 == 0; out = []
    for y in range(CELL):
        row = []
        for x in range(CELL):
            if not (5 <= x <= 26 and 6 <= y <= 26): row.append((0, 0, 0)); continue
            far = ((x - lamp) ** 2 * .7 + (y - 7) ** 2) ** .5
            c = mix(mix(light, (255, 255, 255), max(0, .5 - far * .07)), tuple(v * .66 for v in light), min(1, max(0, far - 4) / 21))
            edge = min(x - 5, 26 - x)
            if kind in (0, 1) and edge < 4 + (y - 6) * .06 or kind == 3:
                c = mix(cloth, light, .28 + .2 * (x % 3 == 0) - .1 * (x % 3 == 1))
                if kind == 3: c = mix(c, light, max(0, .5 - far * .045))
            elif kind == 2 and y < 17: c = mix(light, cloth, .18 + .22 * (y % 2))
            elif shade and 17 <= y <= 21 and abs(x - 10) <= 1 + (y - 17) * .6: c = mix(light, (255, 255, 255), .55)
            if x in (15, 16): c = tuple(v * .3 for v in c)          # the sash's bars
            if y in (16, 17): c = tuple(v * (.12 if y == 16 else .45) for v in c)
            if y == 6: c = tuple(v * .5 for v in c)
            row.append(tuple(v * strength for v in c))
        out.append(row)
    return out


def main():
    px = [[(0, 0, 0)] * SIDE for _ in range(SIDE)]
    for j, row in enumerate(LIT):
        for i in row:
            for y, line in enumerate(room(i, j, i in BLUE[j])): px[j * CELL + y][i * CELL:(i + 1) * CELL] = line
    write(sys.argv[sys.argv.index('--out') + 1] if '--out' in sys.argv else FILE, px)


if __name__ == '__main__': main()
