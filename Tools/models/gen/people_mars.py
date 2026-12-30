"""The spacesuit crowd (Content/Base/models/people/spectator-mars-1 to -6, each with its .mid, .far and .hi): six people in
pressure suits, watching. Run through Blender, as people.py is (it shares its shapes, hands and folds):

    blender --background --factory-startup --python Tools/models/gen/people_mars.py

A hard shell of a torso with a bearing at each joint, bellows at the elbows and knees, a life-support pack on the back, a
control box on the chest, a helmet with a gold visor. Each stands as tall, and turns its arms about the same shoulders,
as the figure it takes the place of (`SUITS`), with elbows that bend and a head that turns as well, so the crowd's
shader (CrowdRig) can clap, fold its arms and follow the riders with them. The tints: `clothes` the suit, `clothes-legs`
its trousers, `skin` the visor's gold and, darker, the gloves; the rest is `plain` in its corners' colours, the bands
that tell one crew member from another among them. The livery is invented.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import people
from people import Fold, Geo, Vector, along, creased, number, pipe, ring, to_app

PEOPLE = os.path.join(HERE, "..", "..", "..", "Content", "Base", "models", "people")
# Crown, right and left shoulders (the app's x, y, z), the crew's band, and how broad each is.
SUITS = [(1.5400, (.2031, 1.1687, .0163), (-.21, 1.1594, 0), 0xC8452E, 1.00), (1.4660, (.2031, 1.1071, .0163), (-.21, 1.0977, 0), 0x2E6FB0, .97),
         (1.6550, (.2031, 1.2644, .0163), (-.21, 1.2551, 0), 0xE08A1E, 1.02), (1.5930, (.2031, 1.2128, .0163), (-.21, 1.2035, 0), 0x3E8A55, .98),
         (1.5070, (.2031, 1.1411, .0163), (-.21, 1.1318, 0), 0x6A4FA0, 1.03), (1.5560, (.2031, 1.1820, .0163), (-.21, 1.1726, 0), 0x3A424E, 1.00)]
# A paint's material and its corners' colour over it (None: the crew's band).
PAINT = {"suit": ("clothes", (1, 1, 1)), "legs": ("clothes-legs", (1, 1, 1)), "visor": ("skin", (1, 1, 1)), "arm_hand": ("skin", (.60, .56, .54)),
         "shell": ("plain", (.93, .925, .91)), "metal": ("plain", (.62, .63, .65)), "dark": ("plain", (.24, .25, .27)), "sole": ("plain", (.40, .39, .38)),
         "pack": ("plain", (.86, .855, .84)), "band": None}
DETAIL = {"near": dict(body=8, leg=6, arm=6, fore=5, head=12), "mid": dict(body=6, leg=4, arm=4, fore=4, head=6),
          "hi": dict(body=20, leg=12, arm=12, fore=10, head=28)}


def slab(g, y0, y1, w, z0, z1, n, paint, power, shrink=.90):
    """A rounded box standing out along y from `y0` to `y1`, its face `shrink` of its size, the edge bevelled."""
    d = 1 if y1 > y0 else -1
    mid, half = (z0 + z1) / 2, (z1 - z0) / 2
    big = 1.414 if n == 4 else 1.0
    rings = []
    for y, k in ((y0, 1), (y1 - d * .016, 1), (y1, shrink)):
        loop = ring((0, 0, 0), w * k * big, half * k * big, half * k * big, n, 2 if n == 4 else power, start=45 if n == 4 else 90 + 180 / n)
        rings.append([Vector((-d * p.x, y, mid + p.y)) for p in loop])
    g.loft(rings, lambda i: paint, None, cap_hi=True)


def suit(level, crown, right, left, b):
    """One suit in Blender's frame (z up, facing +y)."""
    g, lv, fine, near = Geo(), DETAIL[level], level == "hi", level == "near"
    t = crown / 1.54
    n = lv["body"]
    fat = {20: 1.0, 8: 1.04, 6: 1.08}[n]

    # The torso: the trousers' waist, a bearing, the hard shell.
    body = [(.640, .150, .118, .118, 2.4), (.700, .164, .126, .126, 2.4), (.760, .166, .126, .124, 2.4), (.800, .168, .130, .126, 2.4), (.880, .172, .138, .128, 2.6),
            (.980, .182, .146, .132, 2.8), (1.080, .188, .142, .132, 2.8), (1.150, .168, .128, .124, 2.5), (1.200, .122, .118, .118, 2.0)]
    zs = {"near": [.655, .766, .795, .96, 1.090, 1.200], "mid": [.655, .78, 1.05, 1.200],
          "hi": [.640, .670, .700, .730, .760, .766, .790, .795, .84, .89, .94, .99, 1.04, 1.085, 1.12, 1.15, 1.175, 1.200]}[level]
    folds = [Fold(.69, 90, .0004, .018, 90, .007), Fold(.735, 260, -.0003, .018, 90, .007), Fold(.71, 10, .0004, .018, 60, .006),
             Fold(.87, 60, -.0012, .022, 40, .006), Fold(.90, 130, .0011, .022, 40, .006), Fold(1.02, 40, -.0016, .022, 30, .005),
             Fold(1.0, 145, .0016, .022, 30, .005)] if fine else []
    rings = []
    for z in zs:
        rx, fr, bk, power = along(body, z)
        belt = .006 if .7655 < z < .791 else 0
        rings.append(creased(ring((0, 0, z * t), (rx + belt) * b * fat, (fr + belt) * fat, (bk + belt) * fat, n, power), (0, 0), folds, z))
    g.loft(rings, lambda i: "legs" if zs[i + 1] < .785 else "metal" if zs[i + 1] < .796 else "suit", None)

    # The neck ring, and the helmet that turns on it.
    g.pivots["head"] = Vector((0, 0, 1.205 * t))
    if level != "mid":
        rim = [(1.180, .118), (1.186, .131), (1.206, .131), (1.212, .118)] if fine else [(1.180, .134), (1.212, .126)]
        g.loft([ring((0, 0, z * t), r, r, r, 24 if fine else 8) for z, r in rim], lambda i: "metal", None)
    c, rx, ry, rz = Vector((0, .006, 1.372 * t)), .150, .158, crown - 1.372 * t
    drop = (c.z - 1.200 * t) / math.sin(math.radians(56))

    def bubble(az, el, out=0.0):
        """A point of the helmet: round, a little longer to the front, drawn in to the ring under it."""
        ca, sa, ce, se = math.cos(az), math.sin(az), math.cos(el), math.sin(el)
        return c + Vector((-sa * ce * (rx + out), ca * ce * (ry + out), se * ((rz if se > 0 else drop) + out)))

    around = lv["head"]
    els = {"near": [-56, -26, 6, 36, 62], "mid": [-56, -20, 36], "hi": [-56, -46, -36, -26, -16, -6, 4, 14, 24, 34, 44, 54, 64, 74, 83]}[level]
    size = {28: 1.0, 12: 1.02, 6: 1.10}[around]
    ids = [[g.v(c + (bubble(2 * math.pi * j / around, math.radians(e)) - c) * size) for j in range(around)] for e in els]
    for i in range(len(els) - 1):
        for j in range(around):
            k = (j + 1) % around
            az = min(360 * (j + .5) / around, 360 - 360 * (j + .5) / around)
            if fine and az < 46 and els[i] > -20 and els[i + 1] < 36:
                continue                                          # behind the visor
            seen = not fine and az < 62 and els[i] > -40 and els[i + 1] < 50
            g.face([ids[i][j], ids[i][k], ids[i + 1][k], ids[i + 1][j]], "visor" if seen else "shell", "head")
    top = g.v(Vector((0, c.y, crown)))
    for j in range(around):
        g.face([ids[-1][j], ids[-1][(j + 1) % around], top], "shell", "head")
    if fine:
        # The visor: a gold bubble standing off the shell in a dark frame, and a lamp each side.
        steps = 22

        def pane(i, q, out):
            a = -2 * math.pi * i / steps
            ca, sa = math.cos(a), math.sin(a)
            az = math.radians(61) * math.copysign(abs(ca) ** .6, ca) * q
            return bubble(az, math.radians(5) + math.radians(32) * math.copysign(abs(sa) ** .6, sa) * q, out)

        g.loft([[pane(i, q, out) for i in range(steps)] for q, out in ((1.0, .004), (.86, .011), (.60, .015), (.30, .017))], lambda i: "visor", "head",
               apex_hi=bubble(0, math.radians(5), .018))
        g.loft([[pane(i, q, out) for i in range(steps)] for q, out in ((1.09, -.003), (1.06, .009), (1.01, .011), (.98, .003))], lambda i: "dark", "head")
        for s in (-1, 1):
            q, f = bubble(s * math.radians(84), math.radians(30), .010), Vector((0, 1, 0))
            pipe(g, [q - f * .034, q - f * .026, q + f * .024, q + f * .028], [(.010, .010), (.016, .016), (.016, .016), (.013, .013)], 8, "dark", "head",
                 across=Vector((0, 0, 1)), base=True)
    if level != "mid":
        # A band over the crown in the crew's colour.
        k, lo, hi = (8, 50, 130) if fine else (2, 62, 118)
        strip = [[g.v(bubble(0, math.radians(lo + (hi - lo) * i / k), .003 if fine else .014) + Vector((x, 0, 0))) for x in (.022, -.022)] for i in range(k + 1)]
        for i in range(k):
            g.face([strip[i][0], strip[i + 1][0], strip[i + 1][1], strip[i][1]], "band", "head")

    # The pack on the back, and the box on the chest.
    slab(g, -.10, -.238, .150 * b, .800 * t, 1.190 * t, 16 if fine else 8 if near else 4, "pack", 5)
    if level != "mid":
        slab(g, .110, .178, .078, .925 * t, 1.045 * t, 12 if fine else 4, "metal", 5)
    if near:
        slab(g, -.236, -.246, .100 * b, 1.03 * t, 1.13 * t, 4, "band", 2)
    if fine:
        slab(g, -.232, -.246, .108 * b, 1.03 * t, 1.13 * t, 12, "band", 6, shrink=.95)
        slab(g, -.232, -.244, .105 * b, .85 * t, .97 * t, 12, "shell", 6, shrink=.93)
        for x, z, paint in ((-.042, 1.012, "band"), (0, 1.012, "dark"), (.042, 1.012, "shell"), (-.03, .955, "dark"), (.03, .955, "dark")):
            r, at = (.012 if z > 1 else .016), Vector((x, .172, z * t))
            pipe(g, [at, at + Vector((0, .012, 0))], [(r, r), (r * .9, r * .9)], 8, paint, None, across=Vector((1, 0, 0)))
        for s in (-1, 1):
            # Hoses from the pack, under the arms, to the chest.
            path = [Vector((s * x * b, y, z * t)) for x, y, z in ((.120, -.150, .84), (.178, -.105, .845), (.196, -.02, .875), (.176, .085, .92),
                                                                 (.112, .152, .955), (.062, .160, .965))]
            pipe(g, path, [(.0105, .0105)] * 6, 6, "dark", None, across=Vector((0, 0, 1)))

    # Legs and boots.
    leg = [(.075, .062, .066), (.110, .064, .070), (.200, .068, .078), (.300, .071, .080), (.345, .069, .076), (.400, .074, .080), (.500, .080, .088),
           (.600, .084, .096), (.700, .080, .100)]
    creases = [Fold(.18, 100, .0006, .018, 60, .006), Fold(.23, 250, -.0006, .018, 60, .006), Fold(.50, 80, .0009, .02, 50, .006),
               Fold(.58, 200, -.0009, .02, 60, .007), Fold(.64, 100, .0010, .02, 50, .007)] if fine else []
    lz = {"near": [.080, .235, .345, .52, .700], "mid": [.09, .36, .70],
          "hi": [.075, .10, .13, .17, .21, .255, .29, .315, .34, .365, .39, .42, .47, .52, .57, .62, .67, .70]}[level]
    cut = {12: 1.0, 6: 1.07, 4: 1.14}[lv["leg"]]
    ys = {"near": [-.088, -.03, .07, .184], "mid": [-.085, .02, .182], "hi": [-.092, -.080, -.055, -.02, .02, .055, .09, .125, .155, .176, .186]}[level]
    foot = [(-.092, .036, .080), (-.075, .054, .118), (-.02, .060, .126), (.045, .060, .118), (.095, .062, .088), (.150, .058, .070), (.187, .040, .052)]
    for side in (-1, 1):
        step = -.030 if side > 0 else .040
        loops = []
        for z in lz:
            w, d = along(leg, z)
            if fine and .28 < z < .40:                            # the knee's bellows
                bump = .005 if round((z - .29) / .025) % 2 == 0 else -.004
                w, d = w + bump, d + bump
            low = max(1 - z / .66, 0)
            at = (side * (.080 + .012 * low) * b, step * low + (.012 if .3 < z < .4 else 0), z * t)
            loop = creased(ring(at, w * cut * b, d * cut, d * cut, lv["leg"], 2.1), at, creases, z)
            for v in loop:
                if v.x * side < 0:
                    v.x = 0.0
            loops.append(loop)
        g.loft(loops, lambda i: "legs", None, skip=lambda pts: all(abs(p.x) < 1e-6 for p in pts))
        x, turn = side * .092 * b, .16 * side
        ca, sa = math.cos(turn), math.sin(turn)

        def put(px, py, pz):
            return Vector((x + ca * px + sa * py, step + ca * py - sa * px, pz * t))

        cols, lo = (9, .026) if fine else (5, 0.0)
        rows = []
        for y in ys:
            w, h = along(foot, y)
            row = []
            for j in range(cols):
                a = math.pi * j / (cols - 1)
                row.append(g.v(put(-math.copysign(abs(math.cos(a)) ** .6, math.cos(a)) * w, y, lo + (h - lo) * max(math.sin(a), 0) ** .6)))
            rows.append(row)
        for i in range(len(ys) - 1):
            for j in range(cols - 1):
                g.face([rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]], "metal", None)
        g.face(rows[0][::-1], "metal", None)
        g.face(rows[-1], "metal", None)
        if fine:
            sole = [[g.v(put(sx * along(foot, y)[0] * 1.04, y * 1.03, z)) for sx, z in ((-.97, 0), (-1, .012), (-1, .030), (-.80, .032), (.80, .032), (1, .030), (1, .012), (.97, 0))]
                    for y in ys]
            for i in range(len(ys) - 1):
                for j in (0, 1, 2, 4, 5, 6):
                    g.face([sole[i][j], sole[i][j + 1], sole[i + 1][j + 1], sole[i + 1][j]], "sole", None)
            g.face(sole[0][::-1], "sole", None)
            g.face(sole[-1], "sole", None)
            g.loft([ring((x, step, .125 * t + dz), .072 + k, .078 + k, .078 + k, 12) for dz, k in ((-.018, -.005), (-.014, .004), (.014, .004), (.018, -.005))],
                   lambda i: "dark", None)

    # The arms, from the shoulders' bearings: the sleeve and the crew's band, the elbow's bellows, a gauntlet and glove.
    upper, lower, hand_k = .235 * t, .180 * t, .83 * t ** .5
    sleeve = [(-.050, .052, .056), (-.015, .074, .080), (.030, .079, .086), (.075, .074, .080), (.120, .070, .075), (.190, .066, .070), (.245, .063, .067)]
    fore = [(-.045, .040, .042), (-.010, .060, .063), (.040, .063, .067), (.100, .057, .061), (.140, .050, .055), (.180, .044, .050)]
    for side, tag, at in ((-1, "left", left), (1, "right", right)):
        a, f = "arm-" + tag, "forearm-" + tag
        px, py, pz = at[0], -at[2], at[1]
        g.pivots[a], g.pivots[f] = Vector((px, py, pz)), Vector((px, py, pz - upper))
        ds = {"near": [.243, .125, .080, .0], "mid": [.235, .03],
              "hi": [.245, .232, .219, .206, .193, .175, .150, .126, .124, .081, .079, .050, .020, -.015, -.040]}[level]
        cut = {12: 1.0, 6: 1.07, 4: 1.14}[lv["arm"]]
        loops = []
        for d in ds:
            w, dp = along(sleeve, d)
            bump = (.004 if round((d - .193) / .013) % 2 == 0 else -.004) if fine and d > .19 else .0025 if fine and .08 < d < .125 else 0
            loop = ring((px - side * .35 * max(.02 - d, 0), py, pz - d * t), (w + bump) * cut, (dp + bump) * cut, (dp + bump) * cut, lv["arm"])
            loops.append(creased(loop, (px, py), [Fold(-.155, 200, .0006, .016, 60, .005), Fold(-.03, 160, -.0006, .02, 50, .005)] if fine else [], -d))
        g.loft(loops, lambda i: "band" if level != "mid" and ds[i] < .1265 and ds[i + 1] > .078 else "suit", a, apex_hi=Vector((px - side * .030, py, pz + (.066 if fine else .054 if near else .042) * t)))
        ds = {"near": [.180, .135, .04, -.02], "mid": [.180, -.02], "hi": [.184, .180, .148, .144, .115, .08, .045, .015, -.015, -.040]}[level]
        cut = {10: 1.0, 5: 1.08, 4: 1.14}[lv["fore"]]
        loops = []
        for d in ds:
            w, dp = along(fore, d)
            cuff = .005 if .1435 < d < .182 and level != "mid" else 0
            loops.append(ring((px, py, pz - upper - d * t), (w + cuff) * cut, (dp + cuff) * cut, (dp + cuff) * cut, lv["fore"]))
        g.loft(loops, lambda i: "metal" if level != "mid" and ds[i + 1] > .133 else "suit", f, apex_hi=Vector((px, py, pz - upper + .058 * t)), cap_lo=fine)
        # The glove: a hand, half as thick again, moved to its arm.
        first = len(g.verts)
        people.hand(g, px, side, pz - upper - lower, hand_k, f, level)
        for v in g.verts[first:]:
            v.x, v.y = px + (v.x - px) * 1.45, py + v.y * 1.10
    return g


def far(crown, right, left, b):
    """The suit far off, 67 triangles: legs, the shell with its pack, the helmet's white and gold, and an arm each side in
    one piece, its glove a point."""
    g, t = Geo(), crown / 1.54
    for side in (-1, 1):
        step = -.030 if side > 0 else .040
        g.loft([ring((side * .098 * b, step + .02, 0), .070 * b, .125, .125, 3), ring((side * .076 * b, 0, .74 * t), .100 * b, .115, .115, 3)], lambda i: "legs", None)
    g.loft([ring((0, 0, .70 * t), .222 * b, .165, .165, 4, start=45), ring((0, 0, 1.10 * t), .246 * b, .180, .180, 4, start=45)], lambda i: "suit", None,
           apex_hi=Vector((0, 0, 1.30 * t)))
    lo, hi = [[Vector((x * b, y, z * t)) for x, y in ((-.150, -.09), (-.140, -.238), (.140, -.238), (.150, -.09))] for z in (.80, 1.19)]
    ids = [[g.v(p) for p in row] for row in (lo, hi)]
    for j in range(3):
        g.face([ids[0][j], ids[0][j + 1], ids[1][j + 1], ids[1][j]], "pack", None)
    g.face(ids[1], "pack", None)
    # (A flat side of the helmet to the front: the visor.)
    c, turn = Vector((0, .006, 0)), 90 + 36
    rows = [ring((0, .006, z * t), rx, ry, ry, 5, start=turn) for z, rx, ry in ((1.215, .125, .130), (1.415, .186, .196))]
    ids = [[g.v(p) for p in row] for row in rows]
    top = g.v(Vector((0, -.004, crown)))
    for j in range(5):
        k = (j + 1) % 5
        g.face([ids[0][j], ids[0][k], ids[1][k], ids[1][j]], "visor" if j == 4 else "shell", None)
        g.face([ids[1][j], ids[1][k], top], "shell", None)
    for side, tag, at in ((-1, "left", left), (1, "right", right)):
        part, (px, py, pz) = "arm-" + tag, (at[0], -at[2], at[1])
        g.pivots[part] = Vector((px, py, pz))
        out = 90 - side * 90                                  # a corner to the outside, a flat side to the body
        wrist = pz - .400 * t
        rows = [ring((px, py, wrist), .058, .062, .062, 3, start=out), ring((px - side * .012, py, pz + .038 * t), .082, .092, .092, 3, start=out)]
        g.loft(rows, lambda i: "suit", part, cap_hi=True)
        g.loft([[p for p in reversed(rows[0])]], lambda i: "arm_hand", part, cap_hi_paint="arm_hand", apex_hi=Vector((px, py + .012, wrist - .155 * t)))
    return g


def write(g, i, level, band):
    """The suit as OBJ, its corners in their colours and the shade they stand in."""
    tris = g.triangles()
    normals, sky = g.normals(tris, 62 if level != "far" else 95), people.shade(g, tris)
    crew = tuple(((band >> s) & 255) / 255 for s in (16, 8, 0))
    suffix = {"near": "", "mid": ".mid", "far": ".far", "hi": ".hi"}[level]
    lines = [f"# Spectator in a spacesuit {i} (base:spectator-mars-{i}{suffix}): {len(tris)} triangles.",
             "# Written by Tools/models/gen/people_mars.py; its materials are in the folder's materials.json."]
    nv = nn = 0
    for part in people.PART_ORDER:
        mine = [(k, tri) for k, tri in enumerate(tris) if tri[2] == part]
        if not mine:
            continue
        pivot = g.pivots[part] if part else Vector((0, 0, 0))
        if part:
            lines += [f"o {part}", "# pivot " + " ".join(number(c) for c in to_app(pivot))]
        vs, ns, faces = {}, {}, {}
        for k, (idx, paint, _, _) in mine:
            mat, tone = PAINT[paint] or ("plain", crew)
            corners = []
            for j, v in enumerate(idx):
                if (v, paint) not in vs:
                    nv += 1
                    vs[(v, paint)] = nv
                    lines.append("v " + " ".join(number(c) for c in to_app(g.verts[v] - pivot)) + " " + " ".join(number(round(c * sky[(part, v)], 3)) for c in tone))
                key = tuple(number(round(c, 4)) for c in to_app(normals[k][j]))
                if key not in ns:
                    nn += 1
                    ns[key] = nn
                    lines.append("vn " + " ".join(key))
                corners.append(f"{vs[(v, paint)]}//{ns[key]}")
            faces.setdefault(mat, []).append("f " + " ".join(corners))
        for mat, rows in faces.items():
            lines.append("usemtl " + mat)
            lines += rows
    with open(os.path.join(PEOPLE, f"spectator-mars-{i}{suffix}.obj"), "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print(f"spectator-mars-{i}{suffix}: {len(tris)} triangles")


if __name__ == "__main__":
    for i, (crown, right, left, band, broad) in enumerate(SUITS, 1):
        for level in ("near", "mid", "hi"):
            write(suit(level, crown, right, left, broad), i, level, band)
        write(far(crown, right, left, broad), i, "far", band)
