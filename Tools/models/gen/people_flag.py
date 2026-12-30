#!/usr/bin/env python3
"""The flag a spectator holds up (Content/Base/models/people/crowd-flag.obj): a round pole with a knob on top and a
cloth in enough strips to ripple (the crowd's shader waves it by how far each corner is from the pole). The origin is the
pole's top but for its last 20 cm, as the crowd holds it. Plain Python: python3 Tools/models/gen/people_flag.py
"""
import math
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "Content", "Base", "models", "people", "crowd-flag.obj")
SIDES, ACROSS, UP = 6, 8, 2
WIDE, HALF = .9, .275


def n(x):
    s = format(round(x, 5), "f").rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


v, vn, pole = [], [], []
# Bottom to top: height, radius, the wood's shade, and which way it faces up or down.
rows = [(-1.1, .0125, .50, 0), (.168, .0125, .62, 0), (.172, .021, .80, .3), (.190, .021, .84, .5)]
for y, r, c, up in rows:
    for j in range(SIDES):
        a = 2 * math.pi * j / SIDES
        k = 1 / math.hypot(1, up)
        v.append((r * math.sin(a), y, r * math.cos(a), c, c * .86, c * .68))
        vn.append((math.sin(a) * k, up * k, math.cos(a) * k))
v.append((0, .2, 0, .86, .74, .58))
vn.append((0, 1, 0))
for i in range(len(rows) - 1):
    for j in range(SIDES):
        a, b = i * SIDES + j + 1, i * SIDES + (j + 1) % SIDES + 1
        pole += [(a, b, b + SIDES), (a, b + SIDES, a + SIDES)]
top = (len(rows) - 1) * SIDES
pole += [(top + j + 1, top + (j + 1) % SIDES + 1, top + SIDES + 1) for j in range(SIDES)]
cloth_v, cloth = [], []
xs = [0, .035] + [.035 + (WIDE - .035) * i / (ACROSS - 1) for i in range(1, ACROSS)]
for j in range(UP + 1):
    for i, x in enumerate(xs):
        c = .80 if i == 0 else .93 if i == len(xs) - 1 else 1          # the sleeve on the pole, the hem at the fly
        cloth_v.append((x, -HALF + 2 * HALF * j / UP, 0, c, c, c))
base, w = len(v), len(xs)
for j in range(UP):
    for i in range(w - 1):
        a = base + j * w + i + 1
        cloth += [(a, a + 1, a + w), (a + 1, a + w + 1, a + w)]
lines = [f"# Spectator's flag (base:crowd-flag): {len(pole) + len(cloth)} triangles.",
         "# Written by Tools/models/gen/people_flag.py; its materials are in the folder's materials.json."]
lines += ["v " + " ".join(map(n, p)) for p in v] + ["vn " + " ".join(map(n, p)) for p in vn] + ["usemtl plain"]
lines += ["f " + " ".join(f"{k}//{k}" for k in f) for f in pole]
lines += ["o flag", "# pivot 0 -0.275 0"] + ["v " + " ".join(map(n, p)) for p in cloth_v] + [f"vn 0 0 1", "usemtl paint"]
lines += ["f " + " ".join(f"{k}//{len(vn) + 1}" for k in f) for f in cloth]
open(OUT, "w").write("\n".join(lines) + "\n")
print(lines[0][2:])
