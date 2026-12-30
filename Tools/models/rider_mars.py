"""The rider on Mars: rider.py's rider and bike, in a pressure suit. Run through Tools/models/build.sh (writes
rider-mars, rider-mars-far and rider-mars-distant).

The parts, their names and frames are the rider's own (rider.py), so the app could pedal it as it does the
rider. What changes is the kit: a white one-piece suit with dark panels down the flanks, dark shoulder patches,
white gauntlet cuffs over black gloves, knee pads and tall black boots, and a closed helmet in place of the head:
a white shell, a big dark visor set into its front, a seam round the back and a grey knit neck seal down into
the suit's collar. There's no face inside: the visor shows none.

`closed_helmet` is shared with the neon rider (rider_neon.py), which wears a black one.
"""
# Models folder: riders (Content/Base/models/riders, where build.sh writes it)
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mathutils import Matrix, Vector

import kit
import rider as R
from rider import Bump, here

PAINTS = dict(R.PAINTS, space_shell=(0xDEE7F6, 0), suit=(0xDCE6F5, 0), suit_dark=(0x26272C, 0), suit_pad=(0xC4C7CC, 0), seam=(0x4A4D54, 0),
              knit=(0x77797F, 0), boot=(0x121216, 0))


def dress(m, **names):
    """The rider's own code paints by its own names (jersey, shorts, skin...): in this model they take these."""
    for old, new in names.items():
        m.index[old] = m.index[new]


def soft(bumps, k):
    """Muscles under a looser layer: the same bumps, `k` as proud."""
    return [Bump(b.at, b.around, b.long, b.wide, b.proud * k) for b in bumps]


def round_off(d):
    """An angle in degrees, between -180 and 180."""
    return (d + 180) % 360 - 180


def eased(table, x):
    """Straight-line between the (x, value) rows of `table`, level beyond its ends."""
    if x <= table[0][0]:
        return table[0][1]
    for (a, u), (b, v) in zip(table, table[1:]):
        if x <= b:
            return u + (v - u) * (x - a) / (b - a)
    return table[-1][1]


# MARK: The helmet

# The head's frame, as rider.py tips it: upright, chin at the origin, +y the front; turned about the middle of the
# skull (`HEAD_MIDDLE`) onto the rider's neck.
HEAD_MIDDLE = Vector((0, 0.0101, 0.125))

# The visor's half-width (degrees round the helmet from straight ahead) up the helmet, from its lower edge (0) to
# the crown (1): narrow at the chin, widest above the eyes, wrapping well round the sides at the brow.
VISOR = [(0.10, 26), (0.18, 42), (0.27, 55), (0.36, 62), (0.47, 66), (0.56, 70), (0.64, 72), (0.70, 62), (0.78, 50), (0.95, 36)]
VISOR_ROWS = (0.10, 0.70)
SEAM_ROWS = (0.36, 0.374)

MARS_HELMET = dict(centre=(0, 0.012, 0.125), side=0.122, front=0.152, back=0.132, up=0.172, down=0.17, power=2.5,
                   chin=-0.030, nape=0.062, shell="space_shell", visor="space_visor", gasket="seam", seam="seam",
                   rim="seam", dam="knit", collar="suit_dark", recess=0.006, crest=None, stripe="suit_dark")


def closed_helmet(m, detail, look):
    """A closed helmet over the head, and the neck seal from it down into the suit's collar.

    The shell is a rounded box about the head (`look`: its reach to each side from `centre`, and how square,
    `power`), cut off underneath by a plane sloping from under the chin (`chin`) up to the nape (`nape`). Its
    faces run in rows from that edge up to the crown and in columns round it, and each row's columns are spaced
    so the visor's edges fall on them: the visor is the faces between two rows and its own columns, sunk a few
    millimetres into the shell with a gasket round it."""
    start = set(m.bm.verts)
    c = Vector(look["centre"])
    p = look["power"]

    def shell_at(theta, phi):
        u, v, w = math.cos(theta) * math.cos(phi), math.cos(theta) * math.sin(phi), math.sin(theta)
        k = (abs(u) ** p + abs(v) ** p + abs(w) ** p) ** (-1 / p)
        return c + Vector((u * look["side"], v * (look["front"] if v > 0 else look["back"]),
                           w * (look["up"] if w > 0 else look["down"]))) * k

    def edge(y):
        return look["chin"] + (0.15 - y) / 0.27 * (look["nape"] - look["chin"])

    def lowest(phi):
        lo, hi = -1.55, 0.6
        for _ in range(36):
            mid = (lo + hi) / 2
            q = shell_at(mid, phi)
            lo, hi = (mid, hi) if q.z < edge(q.y) else (lo, mid)
        return hi

    fine, distant = detail["extras"], detail["face"] is None
    if fine:
        ts, nv, ns = [0, 0.10, 0.18, 0.27, 0.36, 0.374, 0.47, 0.56, 0.64, 0.70, 0.78, 0.87, 0.95], 12, 11
    elif distant:
        ts, nv, ns = [0, 0.10, 0.40, 0.70, 0.90], 2, 2
    else:
        ts, nv, ns = [0, 0.10, 0.36, 0.56, 0.70, 0.85, 0.95], 4, 4

    def columns(t):
        w = eased(VISOR, t)
        a, b = 90 - w, 90 + w
        out = [a + (b - a) * k / nv for k in range(nv)]
        out += [b + (270 - b) * k / ns for k in range(ns)]
        out += [270 + (450 - w - 270) * k / ns for k in range(ns)]
        return [math.radians(d) for d in out]

    rows = []
    for t in ts:
        ring = []
        for phi in columns(t):
            low = lowest(phi)
            ring.append(m.bm.verts.new(shell_at(low + t * (math.pi / 2 - low), phi)))
        rows.append(ring)
    n = len(rows[0])

    def is_visor(i, j):
        return 0 <= i < len(rows) - 1 and j % n < nv and ts[i] >= VISOR_ROWS[0] - 1e-6 and ts[i + 1] <= VISOR_ROWS[1] + 1e-6

    def paint(i, j):
        if fine and (ts[i], ts[i + 1]) == SEAM_ROWS and j >= nv:
            return look["seam"]
        # A broad stripe in the rider's colour over the crown, from the visor to the nape.
        if look.get("stripe") and not distant and ((j >= nv and abs(j - nv - ns + 0.5) < 1) or (ts[i] >= VISOR_ROWS[1] and abs(j - nv / 2 + 0.5) < 1)):
            return look["stripe"]
        return look["shell"]

    def face(vs, name, way):
        f = m.bm.faces.new(vs)
        f.material_index = m.index[name]
        f.normal_update()
        if f.normal.dot(way) < 0:
            f.normal_flip()
        return f

    sunk = {}

    def floor_of(v):
        if v not in sunk:
            sunk[v] = m.bm.verts.new(v.co - (v.co - c).normalized() * look["recess"])
        return sunk[v]

    for i in range(len(rows) - 1):
        for j in range(n):
            k = (j + 1) % n
            quad = [rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]]
            mid = sum((v.co for v in quad), Vector()) / 4
            out = (mid - c).normalized()
            if not is_visor(i, j) or distant:
                face(quad, look["visor"] if is_visor(i, j) else paint(i, j), out)
                continue
            # The visor: sunk into the shell, with the gasket wherever it ends.
            face([floor_of(v) for v in quad], look["visor"], out)
            for (a, b), (di, dj) in zip(zip(quad, quad[1:] + quad[:1]), ((-1, 0), (0, 1), (1, 0), (0, -1))):
                if not is_visor(i + di, j + dj):
                    wall = [a, b, floor_of(b), floor_of(a)]
                    face(wall, look["gasket"], mid - out * 0.005 - sum((v.co for v in wall), Vector()) / 4)
    face(rows[-1][::-1], look.get("stripe") or look["shell"], Vector((0, 0, 1)))

    # Under the lower edge the shell's thickness turns in towards the neck.
    bottom = rows[0]
    middle = sum((v.co for v in bottom), Vector()) / n
    lip = [m.bm.verts.new(v.co + (middle - v.co) * 0.22 + Vector((0, 0, 0.012))) for v in bottom]
    for j in range(n):
        k = (j + 1) % n
        face([bottom[j], bottom[k], lip[k], lip[j]], look["rim"], Vector((0, 0, -1)))

    # A lit line over the crown from the visor to the nape, for the neon rider.
    if look["crest"] and not distant:
        path = [shell_at(math.radians(a), math.radians(90)) for a in range(40, 90, 6)]
        path += [shell_at(math.radians(a), math.radians(270)) for a in range(90, 5, -6)]
        R.ribbon(m, [q + (q - c).normalized() * 0.0015 for q in path], [(q - c).normalized() for q in path],
                 0.007, look["crest"])

    # Onto the rider's neck, as the rider's head sits.
    tipped = Matrix.Translation(here(R.HEAD)) @ Matrix.Rotation(look.get("tilt", R.HEAD_TILT), 4, 'X') @ Matrix.Translation(-HEAD_MIDDLE)
    R.move(m, start, tipped)
    if not distant:
        neck_seal(m, detail, lip, look)


def neck_seal(m, detail, lip, look):
    """The knit seal from the helmet's opening down into the trunk, and the suit's collar round its foot."""
    top = sum((v.co for v in lip), Vector()) / len(lip)
    foot = here(R.NECK_BASE)
    axis = (top - foot).normalized()
    side = Vector((1, 0, 0))
    side = (side - axis * side.dot(axis)).normalized()
    nape = axis.cross(side)
    if nape.z < 0:
        nape = -nape
    angle = [math.atan2((v.co - top).dot(nape), (v.co - top).dot(side)) for v in lip]

    def ring(at, wide, front, back):
        return [at + side * wide * math.cos(a) + nape * (back if math.sin(a) > 0 else front) * math.sin(a) for a in angle]

    def skin(rows, paint):
        made = []
        for a, b in zip(rows, rows[1:]):
            for k in range(len(a)):
                j = (k + 1) % len(a)
                f = m.bm.faces.new([a[k], a[j], b[j], b[k]])
                f.material_index = m.index[paint]
                made.append(f)
        m.bm.normal_update()
        for f in made:
            centre = f.calc_center_median()
            along = (centre - foot).dot(axis)
            if f.normal.dot(centre - (foot + axis * along)) < 0:
                f.normal_flip()

    low = [m.bm.verts.new(q) for q in ring(foot, 0.068, 0.060, 0.066)]
    buried = [m.bm.verts.new(q) for q in ring(foot - axis * 0.04, 0.068, 0.060, 0.066)]
    mid = [m.bm.verts.new((a.co + b.co) / 2 + ((a.co + b.co) / 2 - (top + foot) / 2).normalized() * 0.006) for a, b in zip(lip, low)]
    skin([lip, mid, low, buried], look["dam"])
    # The collar: a band standing round the seal's foot.
    collar = [[m.bm.verts.new(q) for q in ring(foot + axis * at, 0.068 + wider, 0.060 + wider, 0.066 + wider)]
              for at, wider in ((0.022, 0.002), (0.020, 0.012), (0.0, 0.016), (-0.035, 0.020))]
    skin(collar, look["collar"])


# MARK: The suit


def suit(detail):
    """The suit's panels, as `torso` and `limb` take them. They lie along the model's own columns of faces, so
    their edges run straight; the pack's coarser rider has the flanks', a column of its own wide."""
    fine = detail["extras"]

    def trunk(t, d, name):
        """Dark panels down both flanks, the knit seal showing in a notch at the front of the neck, and a seam
        round the waist where the top meets the trousers."""
        if name == "jersey_trim":
            return "seam"
        # A yoke across the shoulder blades and a broad band round the small of the back: who's who, from behind.
        if 0.02 < t < 0.13 and abs(round_off(d - 90)) < 66 or 0.33 < t < 0.41:
            return "suit_dark"
        if fine and 0.03 < t < 0.50 and min(abs(round_off(d)), abs(round_off(d - 180))) < 12:
            return "suit_dark"
        if not fine and 0.03 < t < 0.50 and min(abs(round_off(d + 25)), abs(round_off(d - 205))) < 10:
            return "suit_dark"
        if fine and t < 0.07 and abs(round_off(d - 270)) < 12:
            return "knit"
        return "suit"

    def shoulder(s, d, name):
        """Dark patches over the shoulders, outside the top of each arm."""
        return "suit_dark" if fine and s < 0.10 and abs(round_off(d - 270)) < 75 else name

    def thigh(s, d, name):
        """The flank's dark panel runs on down the outside of the thigh; a pad over the knee."""
        if detail["face"] and 0.05 < s < 0.26 and abs(round_off(d - 270)) < 16:
            return "suit_dark"
        if s > 0.365 and abs(round_off(d)) < 55:
            return "suit_pad"
        return name

    return trunk, shoulder, thigh


def shin(s, d, name):
    return "suit_pad" if s < 0.07 and abs(round_off(d)) < 55 and name == "suit" else name


UPPER_BANDS = [(-1, "suit", 0.005), (0.150, "suit_dark", 0.006), (0.195, "suit", 0.005)]
FORE_BANDS = [(-1, "suit", 0.004), (0.165, "suit", 0.011), (0.190, "suit_dark", 0.012), (0.207, "suit", 0.011),
              (0.245, "glove", 0.003)]
THIGH_BANDS = [(-1, "suit", 0.007), (0.275, "suit_dark", 0.008), (0.325, "suit", 0.007)]
SHIN_BANDS = [(-1, "suit", 0.007), (0.165, "boot", 0.014), (0.180, "boot", 0.011)]
THIGH_BUMPS, SHIN_BUMPS = soft([b for b in R.THIGH_BUMPS if b is not R.SADDLE_GIVE], 0.35) + [R.SADDLE_GIVE], soft(R.SHIN_BUMPS, 0.35)


def trunk_line(m, path, width, paint):
    """A line along the trunk through (t, degrees) points."""
    pts = [R.trunk_point(t, d, 0.0016) for t, d in path]
    out = [(R.trunk_point(t, d, 0.01) - R.trunk_point(t, d, 0.0)).normalized() for t, d in path]
    R.ribbon(m, pts, out, width, paint)


def limb_line(m, table, bumps, thickness, path, medial, width, paint, matrix=None, proud=0.0016):
    """A line along a limb through (s, degrees) points, `proud` of the cloth (`limb`'s frame; `matrix` places it as the limb was)."""
    def at(s, d, out):
        q = R.limb_point(table, bumps, thickness, s, d, medial, out)
        return matrix @ q if matrix else q
    pts = [at(s, d, proud) for s, d in path]
    out = [(at(s, d, 0.01) - at(s, d, 0.0)).normalized() for s, d in path]
    R.ribbon(m, pts, out, width, paint)


def seams(m):
    """The suit's seams: down the chest either side, across the shoulder blades and down the back from there."""
    def down(d, t0, t1):
        return [(t0 + (t1 - t0) * k / 12, d) for k in range(13)]
    for d in (245, 295):
        trunk_line(m, down(d, 0.0, 0.505), 0.004, "seam")
    trunk_line(m, [(0.13, d) for d in range(26, 155, 8)], 0.004, "seam")
    for d in (62, 118):
        trunk_line(m, down(d, 0.13, 0.505), 0.004, "seam")


# MARK: Putting it together


def model(name, detail):
    m = kit.Model(name, PAINTS)
    dress(m, jersey="suit", jersey_trim="suit", shorts="suit", gripper="suit", shorts_side="suit", hem="suit", skin="glove", socks="boot",
          sock_stripe="boot", shoes="boot", strap="boot")
    closed_helmet(m, detail, MARS_HELMET)
    trunk, shoulder, thigh = suit(detail)
    R.torso(m, detail, pattern=trunk)
    if detail["extras"]:
        seams(m)
    R.arms(m, detail, upper=(soft(R.UPPER_ARM_BUMPS, 0.4), UPPER_BANDS, shoulder), fore=(soft(R.FOREARM_BUMPS, 0.4), FORE_BANDS, None))
    m.part("body", crease=R.crease(detail, 60))
    R.settle_hips(m, "suit", detail)
    R.bike(m, detail)
    m.part("bike", crease=62)
    R.wheel(m, detail)
    m.part("wheel", crease=62)
    R.crank(m, detail)
    m.part("crank", crease=50)
    for side, tag in ((-1, "L"), (1, "R")):
        R.limb(m, R.THIGH, R.simpler(R.THIGH_TABLE, detail), THIGH_BUMPS, THIGH_BANDS, detail, medial=side, caps=(0.083 if detail["face"] else 0.030, 0.055), pattern=thigh, seated_side=side)
        m.part("thigh_" + tag, crease=R.crease(detail, 60))
        R.settle_hips(m, "suit", detail, "thigh_" + tag)
        R.limb(m, R.SHIN, R.SHIN_TABLE, SHIN_BUMPS, SHIN_BANDS, detail, medial=side, caps=(0.056, R.SHIN_END + 0.006), end=R.SHIN_ROUND, pattern=shin)
        m.part("shin_" + tag, crease=R.crease(detail, 60))
        R.shoe(m, side, detail, wear=0.0095, flash="suit_dark", heel="suit_dark")
        m.part("shoe_" + tag, crease=R.crease(detail, 75))
        R.settle_ankle(m, "boot", detail, tag, wear=0.0095)
    return m


VIEWS = dict(R.VIEWS, **{
    "helmet": ((0.55, 0.95, 1.62), (0, 0.42, 1.48)),
    "helmet-side": ((0.80, 0.40, 1.50), (0, 0.40, 1.48)),
    "helmet-front": ((0.0, 1.15, 1.55), (0, 0.42, 1.48)),
    "helmet-behind": ((0.45, -0.40, 1.80), (0, 0.38, 1.45)),
})


def build(out, previews):
    R.write(model("rider-mars", R.FULL), out, previews, VIEWS, R.pose(-1.1))


def build_far(out, previews):
    R.write(model("rider-mars-far", R.PACK), kit.sibling(out, "rider-mars-far"), previews, {"rear": VIEWS["rear"], "front": VIEWS["front"]}, R.pose(-1.1))
    R.write(model("rider-mars-distant", R.DISTANT), kit.sibling(out, "rider-mars-distant"), previews, {"rear": VIEWS["rear"]}, R.pose(-1.1))


if __name__ == "__main__":
    kit.run(build, build_far)
