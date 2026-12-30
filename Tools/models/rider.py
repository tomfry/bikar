"""The rider and the bike: the model you look at for the whole ride. Run through Tools/models/build.sh
(writes rider and rider-far).

Unlike the scenery this is shaded smooth, and it is written as separate parts, because the app moves it piece
by piece every frame (Packages/BikarEngine/Sources/BikarEngine/Ride3D/RiderNode.swift, whose joints and lengths these are):

  body                 torso, arms, hands, neck, head, helmet and glasses, as they sit on the bike
  bike                 frame, fork, bars, saddle, the chain and the things that don't turn
  wheel                one wheel about its axle (the app draws it twice)
  crank                chainrings and both crank arms about the bottom bracket
  thigh_L, thigh_R     hip joint at the origin, the knee 0.45 m along
  shin_L, shin_R       knee joint at the origin, the ankle 0.44 m along
  shoe_L, shoe_R       the shoe and its pedal, the pedal's spindle at the origin

The app's frame is y up, forward -z. This file is in Blender's (z up, forward +y); a point (x, y, z) here is the
app's (x, z, -y), for every part alike. So a leg bone, which the app runs along its +y with the back of the limb
on +z, is modelled here along +z with its FRONT towards +y; a shoe has its toe towards +y and its sole down.

The legs are what you watch, from behind, so they are built muscle by muscle: a smooth limb (`limb`) through a
table of cross-sections, with each muscle, tendon and bone added as a bump of its own (`Bump`): where it is
along the limb, where round it, how long, how wide, how proud.
"""
# Models folder: riders (Content/Base/models/riders, where build.sh writes it)
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bmesh
import numpy as np
from mathutils import Matrix, Vector
from mathutils.geometry import delaunay_2d_cdt

import heads
import kit

PAINTS = {
    "skin": (0xE8B996, 0),
    "jersey": (0x22C3E6, 0),
    "jersey_trim": (0xF4F4F6, 0),
    "shorts": (0x16161C, 0), "shorts_side": (0x22C3E6, 0), "hem": (0x3A3D4A, 0),
    "gripper": (0x24242C, 0),
    "socks": (0xF4F4F6, 0),
    "sock_stripe": (0x22C3E6, 0),
    "shoes": (0xF2F2F2, 0),
    "sole": (0x1A1A1E, 0),
    "strap": (0x2A2A30, 0),
    "glove": (0x16161C, 0),
    "helmet": (0x7FDDF2, 0),
    "helmet_stripe": (0xF4F4F6, 0),
    "vent": (0x0B0B12, 0),
    "eps": (0x26282E, 0),
    "glasses": (0x0B0B12, 0),
    "hair": (0x3A2A22, 0),
    "mouth": (0x5E2B2B, 0),
    "lip": (0xD9A08D, 0),
    "frame": (0x2A2D38, 0),
    "accent": (0x22C3E6, 0),
    # The bike's paint, by zones (`frame`): the top tube, head tube, fork, stays and lugs, the down tube, whose colour can change along it, the seat tube's band, and chrome.
    "paint_top": (0x22C3E6, 0), "paint_head": (0x2A2D38, 0), "paint_fork": (0x22C3E6, 0), "paint_stay": (0x2A2D38, 0), "paint_lug": (0xF4F4F6, 0),
    "paint_down": (0x2A2D38, 0), "paint_band": (0x2A2D38, 0), "chrome": (0xD3D7DE, 0),
    "carbon": (0x1C1E26, 0),
    "rubber": (0x111114, 0),
    "metal": (0x9BA0A8, 0),
    "saddle": (0x141418, 0),
    "bottle": (0xF2F2F2, 0),
    "rim_light": (0x22C3E6, 1.0),
    "rim_stripe": (0x22C3E6, 0),
    "rim": (0x1C1E26, 0), "rim_wall": (0x1C1E26, 0), "rim_text": (0x1C1E26, 0), "lens_frame": (0xF4F4F6, 0),
    "space_shell": (0xF2F2F0, 0),
    "space_visor": (0x14161C, 0),
    "space_ring": (0xB9BEC6, 0),
}

# MARK: The app's rider (RiderNode.swift), in its own coordinates: y up, forward -z, metres.

WHEEL_R = 0.34
REAR_AXLE, FRONT_AXLE = Vector((0, WHEEL_R, 0.5)), Vector((0, WHEEL_R, -0.52))
BB = Vector((0, 0.29, 0.06))
CRANK = 0.17
HIP = Vector((0.088, 1.10, 0.245))
THIGH, SHIN = 0.45, 0.44
FOOT_X, ANKLE_UP, ANKLE_BACK = 0.12, 0.10, 0.135
TOE_MEAN, TOE_SWING, TOE_PHASE = math.radians(12), math.radians(10), math.radians(285)
SHOULDER = Vector((0, 1.37, -0.27))
SPINE = Vector((0, -math.sin(math.radians(28)), math.cos(math.radians(28))))     # down the back from the shoulders
BACKWARD = Vector((0, SPINE.z, -SPINE.y))                                         # the way the back faces
SHOULDER_X, UPPER_ARM, FOREARM = 0.171, 0.30, 0.27
# The head, as riders hold it on the hoods: low and forward, near enough in line with the back, the back of the
# helmet just clear of the shoulders, and tipped a little chin-down (HEAD_TILT is face-up, in radians).
HEAD, HEAD_TILT = Vector((0, 1.505, -0.425)), -0.22
# The neck runs on out of the top of the trunk, forward and a little up, mostly hidden by the jersey behind.
NECK_BASE = SHOULDER - SPINE * 0.02
NECK_OUT = Vector((0, math.sin(math.radians(30)), -math.cos(math.radians(30))))
SEAT_TOP, HEAD_TOP, HEAD_BOTTOM = Vector((0, 0.9, 0.22)), Vector((0, 0.86, -0.42)), Vector((0, 0.750, -0.445))
# Join partway up the head tube, clear of the tyre even at the lower edge of the aero section.
DOWN_TOP = HEAD_BOTTOM.lerp(HEAD_TOP, 0.58)
axis = (DOWN_TOP - BB).normalized()
assert (FRONT_AXLE - BB).cross(axis).length > WHEEL_R + 0.033 + 0.012
# (The post stops under the saddle's rails; `saddle_clamp` carries it on to them.)
SEATPOST_TOP, STEM_END = Vector((0, 0.9665, 0.2374)), Vector((0, 0.9, -0.54))

# This file's coordinates to the app's, and back.
TO_APP = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
FROM_APP = TO_APP.inverted()


def here(p):
    """A point in the app's coordinates, in this file's."""
    return Vector((p[0], -p[2], p[1]))


def bone(a, b, hinge):
    """The app's frame for a limb from joint `a` to joint `b`: +y along it, +z to the back of the limb."""
    y = (b - a).normalized()
    z = y.cross(hinge).normalized()
    x = y.cross(z)
    return Matrix(((x.x, y.x, z.x, a.x), (x.y, y.y, z.y, a.y), (x.z, y.z, z.z, a.z), (0, 0, 0, 1)))


def placed(app_matrix):
    """Where a part modelled in this file's coordinates stands, given the app's transform for it."""
    return FROM_APP @ app_matrix @ TO_APP


STOOD, STOOD_TOES = Vector((0, 0.045, -0.18)), 0.27                 # out of the saddle (RiderPose.hips and .toes)


def leg(side, crank_angle, hips=Vector((0, 0, 0)), toes=0):
    """The app's transforms for a leg's thigh, shin and shoe (RiderNode.updateLegs, riding)."""
    hip = Vector((HIP.x * side, HIP.y, HIP.z)) + hips
    a = crank_angle + (0 if side > 0 else math.pi)
    ca, sa = math.cos(a), math.sin(a)
    origin = BB + Vector((FOOT_X * side, CRANK * ca, CRANK * sa))
    toe = toes + TOE_MEAN + TOE_SWING * (ca * math.cos(TOE_PHASE) - sa * math.sin(TOE_PHASE))
    up, back = Vector((0, 1, 0)), Vector((0, 0, 1))
    foot_up = up * math.cos(toe) - back * math.sin(toe)
    foot_back = up * math.sin(toe) + back * math.cos(toe)
    shoe = Matrix(((1, foot_up.x, foot_back.x, origin.x), (0, foot_up.y, foot_back.y, origin.y),
                   (0, foot_up.z, foot_back.z, origin.z), (0, 0, 0, 1)))
    ankle = origin + foot_up * ANKLE_UP + foot_back * ANKLE_BACK
    knee, end, hinge = two_bone(hip, ankle, THIGH, SHIN, lambda d: Vector((0, -d.z, d.y)))
    return bone(hip, knee, hinge), bone(knee, end, hinge), shoe


def two_bone(a, target, upper, lower, bend_of):
    """The middle joint of two bones from `a` reaching for `target`, bent towards `bend_of(direction)`."""
    to = target - a
    reach = max(to.length, 0.001)
    d = to / reach
    dist = min(max(reach, abs(upper - lower) + 0.01), upper + lower - 0.002)
    along = (upper * upper - lower * lower + dist * dist) / (2 * dist)
    lift = math.sqrt(max(upper * upper - along * along, 0))
    bend = bend_of(d)
    bend = (bend - d * bend.dot(d)).normalized()
    return a + d * along + bend * lift, a + d * dist, d.cross(bend)


# MARK: Limbs


class Bump:
    """A muscle, tendon or bone showing through: `at` metres along the limb, `around` degrees round it (0 the
    front, 90 the inside of the leg, 180 the back, 270 the outside), `long` and `wide` (degrees) its reach each
    way, `proud` how far it stands out (negative for a hollow)."""

    def __init__(self, at, around, long, wide, proud):
        self.at, self.around, self.long, self.wide, self.proud = at, around, long, wide, proud

    def height(self, s, degrees):
        d = (degrees - self.around + 180) % 360 - 180
        return self.proud * math.exp(-((s - self.at) / self.long) ** 2) * math.exp(-(d / self.wide) ** 2)


class Fold:
    """A fold in the cloth (or a crease, `proud` negative) from one (metres along, degrees round) to another, `wide`
    metres across and fading out at both ends. `girth`: metres to a degree round, on whatever it lies on."""

    def __init__(self, a, b, wide, proud, girth=0.0026):
        self.a, self.b, self.wide, self.proud, self.girth = a, b, wide, proud, girth

    def height(self, s, degrees):
        ax, bx = 0.0, (self.b[1] - self.a[1]) * self.girth
        x, y = ((degrees - self.a[1] + 180) % 360 - 180) * self.girth, s - self.a[0]
        dx, dy = bx - ax, self.b[0] - self.a[0]
        long = dx * dx + dy * dy
        k = (x * dx + y * dy) / long
        if not -0.4 < k < 1.4:
            return 0.0
        off = abs(x * dy - y * dx) / math.sqrt(long)
        ends = max(1 - ((k - 0.5) / 0.9) ** 2, 0) ** 2
        return self.proud * ends * math.exp(-(off / self.wide) ** 2)


def smooth(table, s):
    """The row of `table` at `s` (its first column), eased through the rows either side."""
    if s <= table[0][0]:
        return table[0]
    if s >= table[-1][0]:
        return table[-1]
    k = next(i for i in range(1, len(table)) if s <= table[i][0])
    a, b = table[k - 1], table[k]
    t = (s - a[0]) / (b[0] - a[0])
    t = t * t * (3 - 2 * t)
    return tuple(x + (y - x) * t for x, y in zip(a, b))


CLOTH_MAP = "st_cloth"


def loft(m, rings, paint_of, uv=None, caps=(True, True), closed=False, cloth=None):
    """A skin through `rings` straight into the model: no rounding, no merging, so every ring stays where it's put. `uv`: where
    corner (i, j) is on the jersey's pattern; `cloth`: where it is on the cloth's picture (make_jersey_cloth.py), its top 0."""
    bm = m.bm
    vs = [[bm.verts.new(p) for p in ring] for ring in rings]
    n, faces = len(rings[0]), []
    layer = bm.loops.layers.uv.verify() if uv else None
    sewn = (bm.loops.layers.uv.get(CLOTH_MAP) or bm.loops.layers.uv.new(CLOTH_MAP)) if cloth else None
    layer = bm.loops.layers.uv.verify() if uv else None              # (a new layer moves the others)
    for i in range(len(rings) if closed else len(rings) - 1):
        k = (i + 1) % len(rings)
        for j in range(n):
            f = bm.faces.new([vs[i][j], vs[i][(j + 1) % n], vs[k][(j + 1) % n], vs[k][j]])
            f.material_index = m.index[paint_of(i, j)]
            if uv:
                for corner, (a, b) in zip(f.loops, ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))):
                    corner[layer].uv = uv(a, b)
                    if cloth:
                        corner[sewn].uv = cloth(a, b)
            faces.append(f)
    if not closed:
        for on, ring, i in ((caps[0], vs[0], 0), (caps[1], vs[-1][::-1], len(rings) - 2)):
            if on:
                f = bm.faces.new(ring)
                f.material_index = m.index[paint_of(i, 0)]
                faces.append(f)
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def limb_radius(table, bumps, s, degrees):
    """How far a limb's surface is from its middle, `s` along it and `degrees` round it."""
    _, half, front, back, _, inner = smooth(table, s)
    c, sn = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    wide = half * (1 + inner) if sn > 0 else half
    deep = front if c > 0 else back
    return 1 / math.sqrt((sn / wide) ** 2 + (c / deep) ** 2) + sum(b.height(s, degrees) for b in bumps)


def limb_point(table, bumps, thickness, s, degrees, medial, out=0.0):
    """The point on a limb's surface `s` along it and `degrees` round it (see `limb`), `out` proud of it."""
    c, sn = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    r = limb_radius(table, bumps, s, degrees) + thickness + out
    return Vector((medial * r * sn, smooth(table, s)[4] + r * c, s))


def simpler(table, detail):
    """A thigh's `table` for the pack and the distance: with few corners to a ring, its top is drawn in so it stays inside
    the seat of the shorts at every angle of the stroke, and the crossing stays down in the fold of the hip."""
    if detail["extras"]:
        return table
    top, over = (0.68, 0.17) if detail["face"] else (0.42, 0.20)
    return [(s, *(r * (top + (1 - top) * min(s / over, 1)) for r in (a, b, c)), *rest) for s, a, b, c, *rest in table]


def thigh_poses(side):
    """Every way the app holds a thigh (RiderNode.updateLegs): round the stroke, in the saddle and out of it, and stopped
    with the left foot on the road."""
    turn = [2 * math.pi * k / 24 for k in range(24)]
    poses = [leg(side, a)[0] for a in turn] + [leg(side, a, STOOD, STOOD_TOES)[0] for a in turn]
    if side < 0:
        lean, down = math.radians(14), math.radians(28)
        hip, up, back = Vector((-HIP.x, HIP.y, HIP.z)), Vector((math.sin(lean), math.cos(lean), 0)), Vector((0, 0, 1))
        under = hip.x * math.cos(lean) - hip.y * math.sin(lean) - 0.03
        foot = Vector((under * math.cos(lean), -under * math.sin(lean), hip.z - 0.1)) + up * 0.036
        ankle = foot + (up * math.cos(down) - back * math.sin(down)) * ANKLE_UP + (up * math.sin(down) + back * math.cos(down)) * ANKLE_BACK
        knee, _, hinge = two_bone(hip, ankle, THIGH, SHIN, lambda d: Vector((0, -d.z, d.y)))
        poses.append(bone(hip, knee, hinge))
    return poses


def clear_of_saddle(p, side, poses):
    """A corner of the thigh pressed out to the saddle's side wherever it would be inside it at any of `poses`. (The legs
    move in upright planes, so the thigh's own x is the bike's, the other way round.)"""
    x = HIP.x - p.x * side
    want = x
    for pose in poses:
        q = pose @ TO_APP @ p
        if not SADDLE[0][0] < q.z < SADDLE[-1][0]:
            continue
        a, b = next((a, b) for a, b in zip(SADDLE, SADDLE[1:]) if a[0] <= q.z <= b[0])
        w, top, deep = (u + (v - u) * (q.z - a[0]) / (b[0] - a[0]) for u, v in zip(a[1:], b[1:]))
        # Its edge at this height, rolling in over the top, and easing off under the shell.
        edge = w * min(max((top + 0.002 - q.y) / (deep * 0.55), 0), 1) ** (1 / 3)
        edge *= min(max((q.y - (top - deep - 0.010)) / 0.010, 0), 1)
        if edge > 0:
            want = max(want, edge + 0.0010)
    # No further than flesh gives.
    return Vector((p.x - min(want - x, 0.031) * side, p.y, p.z))


def limb(m, length, table, bumps, bands, detail, medial=1, caps=(0.03, 0.03), matrix=None, sleeve=False, pattern=None, seated_side=0, end=None):
    """A limb along +z from a joint at the origin to the next, `length` on, rounded off beyond both.

    `table` rows: (distance along, half-width, depth in front, depth behind, how far forward the section sits,
    extra width on the inside). `bands`: (from, paint, thickness) down the limb: the cloth, then skin.
    `medial`: +1 if the inside of the limb is +x (a right leg), -1 for the other. `pattern(s, degrees, paint)`,
    if given, repaints the face there (a panel on a suit) from the band's paint. `seated_side`: a thigh on the saddle, -1 the
    left and 1 the right. `end`: the rings of the far dome, if not the near one's."""
    poses = thigh_poses(seated_side) if seated_side and detail["face"] else None
    sides, step = detail["sides"], detail["step"]
    if detail["face"] is None:
        # In the distance a limb is cloth and skin: no gripper band, no stripe on the sock.
        plain = [b for b in bands if b[1] not in ("hem", "sock_stripe", "jersey_trim")]
        bands = [b for k, b in enumerate(plain) if k == 0 or b[1] != plain[k - 1][1]]
    marks = sorted({round(k * length / max(round(length / step), 1), 4) for k in range(max(round(length / step), 1) + 1)})
    # (Each band keeps both its edges, however close: a cuff is narrower than a step.)
    marks = [s for s in marks if all(abs(s - start) > step * 0.4 for start, _, _ in bands[1:])]
    marks += [start + d for start, _, _ in bands[1:] for d in (-0.0006, 0.0006)]
    tailored = sleeve and pattern is None and detail["face"] is not None
    if tailored and detail["extras"]:
        # (Closer rings where the sleeve runs into the shoulder.)
        marks = [s for s in marks if not 0 < s < 0.165] + [0.018, 0.036, 0.056, 0.078, 0.104, 0.128, 0.150][:: 1 if sides > 10 else 2]
        bumps = bumps + SLEEVE_FOLDS
    domes = detail["cap"]
    marks = [-caps[0] * k for k in domes[::-1]] + sorted(marks) + [length + caps[1] * k for k in end or domes]

    def band(s):
        return [b for b in bands if b[0] <= s][-1]

    rings = []
    for s in marks:
        inside = min(max(s, 0), length)
        # Past a joint the limb closes in a dome.
        k = 1.0
        if s < 0:
            k = math.sqrt(max(1 - (s / caps[0]) ** 2, 0.0004))
        elif s > length:
            k = math.sqrt(max(1 - ((s - length) / caps[1]) ** 2, 0.0004))
        ring = []
        for j in range(sides):
            p = limb_point(table, bumps, band(inside)[2], inside, 360 * j / sides, medial)
            p = Vector((p.x * k, p.y * k, s))
            p = matrix @ p if matrix else p
            p = clear_of_saddle(p, seated_side, poses) if poses else p
            ring.append(joined(p, 1 if medial > 0 else 2) if tailored and s < 0.16 else p)
        rings.append(ring)
    # A sleeve takes the jersey's pattern as the app's sleeves do: round the arm, and down it from 0.12.
    uv = (lambda i, j: (j / sides, 0.12 + min(max(marks[i], 0), length) * 0.9)) if sleeve else None

    def paint(i, j):
        s = (marks[i] + marks[i + 1]) / 2
        name = band(min(max(s, 0), length))[1]
        return pattern(s, 360 * (j + 0.5) / sides, name) if pattern else name

    loft(m, rings, paint, uv=uv)


def shorts_panel(s, degrees, paint):
    """The shorts' side panel, in the kit's colour down the outside of the thigh."""
    return "shorts_side" if paint == "shorts" and s > 0.085 and 238 < degrees < 302 else paint


# Hip to knee. A rounded cap fills the seat of the shorts through the pedal stroke. The thigh runs
# forward, tapering to the knee. Shorts to 11 cm above the knee, ending in a gripper band.
THIGH_TABLE = [
    (0.000, 0.071, 0.076, 0.078, 0.000, 0.00), (0.030, 0.074, 0.079, 0.081, 0.002, 0.00),
    (0.060, 0.074, 0.083, 0.080, 0.005, 0.02), (0.130, 0.076, 0.091, 0.079, 0.010, 0.03),
    (0.220, 0.070, 0.086, 0.071, 0.012, 0.03), (0.300, 0.062, 0.076, 0.059, 0.011, 0.03),
    (0.340, 0.055, 0.067, 0.051, 0.010, 0.03), (0.375, 0.050, 0.060, 0.045, 0.008, 0.03),
    (0.410, 0.046, 0.053, 0.043, 0.005, 0.02), (0.440, 0.045, 0.050, 0.044, 0.002, 0.01),
    (0.450, 0.045, 0.049, 0.045, 0.000, 0.00),
]
THIGH_BANDS = [(-1, "shorts", 0.0018), (0.302, "hem", 0.0024), (0.336, "skin", 0.0)]
SADDLE_GIVE = Bump(0.125, 138, 0.055, 34, -0.026)      # where the inside of the thigh gives, pressed on the saddle's side
THIGH_BUMPS = [
    Bump(0.20, 0, 0.11, 26, 0.008),      # rectus femoris, down the front
    Bump(0.25, 300, 0.10, 30, 0.018),    # vastus lateralis, the sweep of the outer quad
    Bump(0.375, 55, 0.042, 28, 0.020),   # vastus medialis, the teardrop inside the knee
    Bump(0.24, 210, 0.10, 26, 0.017),    # biceps femoris, the outer hamstring
    Bump(0.24, 150, 0.10, 26, 0.017),    # semitendinosus, the inner one
    Bump(0.28, 180, 0.10, 16, -0.008),    # the groove between them
    Bump(0.395, 218, 0.036, 20, 0.012),  # their tendons either side of the back of the knee
    Bump(0.395, 144, 0.036, 20, 0.012),
    Bump(0.405, 181, 0.036, 26, -0.013), # and the hollow between
    Bump(0.30, 270, 0.10, 14, -0.003),   # the flat of the iliotibial band down the outside
    Bump(0.10, 70, 0.07, 34, 0.007),     # adductors, high on the inside
    SADDLE_GIVE,
    Bump(0.425, 0, 0.025, 26, 0.006),    # the quads' tendon above the kneecap
]

# The shorts' folds: across the front of the hip where it bends, and up from behind the knee.
SHORTS_FOLDS = [Fold((0.075, 330), (0.055, 400), 0.013, 0.0038, 0.0015), Fold((0.112, 340), (0.095, 410), 0.013, 0.0032, 0.0015),
                Fold((0.285, 150), (0.262, 215), 0.012, 0.0030, 0.0012), Fold((0.240, 170), (0.225, 235), 0.013, 0.0026, 0.0012)]

# Knee to ankle. Flat at the shin bone, the calf out behind in the upper third, down to a slim ankle; socks to
# 15 cm above it.
SHIN_TABLE = [
    (0.000, 0.045, 0.049, 0.045, 0, 0.00), (0.025, 0.0455, 0.048, 0.047, 0, 0.02),
    (0.070, 0.0550, 0.043, 0.067, 0, 0.05), (0.125, 0.0585, 0.039, 0.079, 0, 0.07),
    (0.175, 0.0525, 0.035, 0.071, 0, 0.08), (0.230, 0.0375, 0.032, 0.047, 0, 0.05),
    (0.275, 0.0295, 0.028, 0.035, 0, 0.02), (0.340, 0.0255, 0.025, 0.029, 0, 0.00),
    (0.380, 0.0262, 0.025, 0.0270, 0, 0.00), (0.412, 0.0305, 0.0265, 0.0275, 0, 0.00),
    (0.434, 0.0333, 0.0270, 0.0275, 0, 0.00), (0.440, 0.0328, 0.0270, 0.0275, 0, 0.00),
]
SHIN_BANDS = [(-1, "skin", 0.0), (0.289, "socks", 0.0016), (0.298, "sock_stripe", 0.0018), (0.311, "socks", 0.0016)]
SHIN_BUMPS = [
    Bump(0.140, 132, 0.054, 34, 0.021),   # gastrocnemius, inner head: lower and fuller
    Bump(0.110, 230, 0.052, 34, 0.018),   # outer head: higher and smaller
    Bump(0.150, 182, 0.060, 20, -0.011),  # the cleft between the heads
    Bump(0.205, 130, 0.050, 25, 0.004),   # soleus, showing either side below them
    Bump(0.205, 232, 0.050, 25, 0.004),
    Bump(0.335, 180, 0.055, 32, 0.0035),   # the Achilles tendon
    Bump(0.360, 125, 0.050, 20, -0.005),  # and the hollows either side of it
    Bump(0.360, 235, 0.050, 20, -0.005),
    Bump(0.100, 330, 0.070, 22, 0.005),   # tibialis anterior, outside the shin bone
    Bump(0.200, 8, 0.140, 12, 0.003),     # the crest of the shin bone
    Bump(0.428, 90, 0.016, 26, 0.0015),   # ankle bones: inner, and the outer a little lower
    Bump(0.435, 270, 0.016, 26, 0.0015),
    Bump(0.004, 0, 0.030, 32, 0.010),     # the kneecap, which goes with the shin as the knee bends
    Bump(0.045, 0, 0.020, 16, 0.004),     # the tendon below it
]

# Shoulder to elbow and elbow to wrist. For an arm the "front" (0 degrees) is the side the elbow points, so the
# triceps is at 0 and the biceps at 180; 270 is the outside of the arm.
UPPER_ARM_TABLE = [(0.000, 0.063, 0.067, 0.061, 0, 0), (0.040, 0.059, 0.064, 0.057, 0, 0), (0.120, 0.045, 0.050, 0.047, 0, 0),
                   (0.200, 0.038, 0.043, 0.041, 0, 0), (0.270, 0.031, 0.034, 0.031, 0, 0), (0.300, 0.031, 0.034, 0.032, 0, 0)]
UPPER_ARM_BANDS = [(-1, "jersey", 0.0022), (0.170, "jersey_trim", 0.0028), (0.190, "skin", 0.0)]
UPPER_ARM_BUMPS = [Bump(0.05, 270, 0.06, 40, 0.014), Bump(0.16, 180, 0.06, 32, 0.010), Bump(0.15, 0, 0.07, 34, 0.012),
                   Bump(0.298, 0, 0.022, 28, 0.013)]
# The sleeve's folds, from the armpit round to the outside and across the bend of the arm.
SLEEVE_FOLDS = [Fold((0.050, 120), (0.105, 205), 0.014, 0.0040, 0.0009), Fold((0.095, 95), (0.140, 190), 0.013, 0.0036, 0.0009),
                Fold((0.120, 170), (0.105, 285), 0.013, 0.0028, 0.0009), Fold((0.085, 330), (0.135, 420), 0.013, 0.0030, 0.0009)]
FOREARM_TABLE = [(0.000, 0.031, 0.034, 0.032, 0, 0), (0.060, 0.0485, 0.044, 0.048, 0, 0), (0.120, 0.041, 0.037, 0.040, 0, 0),
                 (0.200, 0.0275, 0.025, 0.027, 0, 0), (0.255, 0.024, 0.020, 0.0215, 0, 0), (0.270, 0.025, 0.020, 0.0215, 0, 0)]
FOREARM_BUMPS = [Bump(0.065, 250, 0.05, 34, 0.010), Bump(0.075, 170, 0.055, 35, 0.007), Bump(0.255, 290, 0.012, 25, 0.004)]


# MARK: The shoe


# The upper of a right shoe's outer half, as a net: down it, rings from the edge of the sole up to the opening; along each, places
# from the tip of the toe (0) by the little toe (2), the waist (3) and under the ankle bone (4) round to the back of the heel (6).
# (half-width, how far ahead of the pedal's spindle, height). A foot 27 cm long: a round toe box sprung off the ground, the instep
# rising to the tongue, the opening low under the ankle bones and high at the heel, and a cup round the heel.
UPPER = [
    [(0, .100, .0250), (.0330, .0835, .0205), (.0470, .0300, .0165), (.0375, -.0550, .0170), (.0335, -.1200, .0165), (.0285, -.1820, .0165), (0, -.1990, .0180)],
    [(0, .105, .0370), (.0365, .0850, .0345), (.0500, .0260, .0315), (.0400, -.0580, .0340), (.0365, -.1220, .0350), (.0308, -.1855, .0350), (0, -.2045, .0370)],
    [(0, .097, .0515), (.0350, .0745, .0485), (.0465, .0120, .0470), (.0395, -.0600, .0520), (.0362, -.1240, .0490), (.0300, -.1845, .0530), (0, -.2035, .0560)],
    [(0, .062, .0625), (.0265, .0450, .0610), (.0365, -.0120, .0630), (.0350, -.0640, .0690), (.0352, -.1260, .0590), (.0280, -.1805, .0660), (0, -.1985, .0710)],
    [(0, -.020, .0810), (.0170, -.0255, .0795), (.0280, -.0460, .0810), (.0315, -.0780, .0815), (.0350, -.1280, .0660), (.0262, -.1765, .0750), (0, -.1955, .0810)],
    [(0, -.0790, .1170), (.0130, -.0810, .1155), (.0235, -.0880, .1070), (.0305, -.1020, .0885), (.0342, -.1320, .0715), (.0250, -.1740, .0835), (0, -.1915, .0880)],
]
# The foot in its sock, which comes up out of that: (height, half-width, how far it reaches ahead of the ankle joint and behind
# it), rounding off in a ball about the joint behind and running up into the front of the shin, as an instep does. The shin ends
# inside it and turns there, so nothing opens or pokes through between the two however the foot is held.
FOOT = [(.050, .0285, .060, .048), (.080, .0315, .056, .0495), (.0985, .0340, .0540, .0385), (.1165, .0280, .0445, .0290), (.1315, .0205, .0340, .0110),
        (.1415, .0110, .0215, -.0030)]
SHIN_END, SHIN_ROUND = 0.016, (0.8,)                                # how far a shin goes on past the ankle, inside that ball


def shoe(m, side, detail, wear=0.0, flash="accent", heel="accent"):
    """A road shoe, the ankle in it and its pedal, the pedal's spindle at the origin, toe towards +y. `side`: +1 the right foot.
    `wear`: how much thicker than a sock what's on the ankle is (a boot). `flash` and `heel`: the paints of the stripes on the outside and of the heel."""
    from mathutils.bvhtree import BVHTree
    n = detail["shoe"]
    if n < 6:
        # In the distance: a wedge, from the toe up to the instep and back to the heel.
        loft(m, [[Vector((x * w, y, z)) for x, z in ((1, 0.012), (1, top * 0.7), (-1, top * 0.7), (-1, 0.012))] if k == 0 else
                 [Vector((x * w, y, z)) for x, z in ((1, 0.012), (0.75, top), (-0.75, top), (-1, 0.012))]
                 for k, (y, w, top) in enumerate(((0.094, 0.030, 0.050), (-0.078, 0.041, 0.095), (-0.198, 0.029, 0.082)))], lambda i, j: "shoes")
        return
    fine, best = detail["extras"], n > 10

    def eased(row, t):
        """`row`'s place `t` along it, on a smooth curve through them all (the far half of the shoe beyond the heel)."""
        def at(k):
            k %= 12
            x, y, z = row[k] if k <= 6 else row[12 - k]
            return Vector((x if k <= 6 else -x, y, z))
        k = math.floor(t)
        return spline([at(k + d) for d in (-1, 0, 1, 2)], t - k)

    def spline(p, t):
        return 0.5 * (2 * p[1] + (p[2] - p[0]) * t + (2 * p[0] - 5 * p[1] + 4 * p[2] - p[3]) * t * t + (3 * p[1] - p[0] - 3 * p[2] + p[3]) * t ** 3)

    def foot_shaped(p):
        """The outer half's shape made a foot's: the big toe's side runs further forward, and the arch cuts in under it."""
        inner = 1 if p.x < 0 else 0
        x = p.x + 0.0050 * max(p.y, 0) / 0.09 * -1 + inner * 0.0045 * math.exp(-((p.y + 0.055) / 0.040) ** 2) * max(1 - p.z / 0.07, 0)
        return Vector((x * side, p.y + (0.006 if inner and p.y > 0.05 else 0), p.z))

    half = [0, .5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5, 5.5] if best else [0, .75, 1.5, 2.5, 3.6, 4.7, 5.4] if fine else [0, 1.4, 2.8, 4.4]
    places = half + [6] + [12 - t for t in half[:0:-1]]
    up = [0, .5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5] if best else [0, 1, 2, 3, 4, 5] if fine else [0, 0.4, 2, 5]

    def net(v, t):
        k = min(int(v), 4)
        return foot_shaped(spline([eased(UPPER[min(max(k + d, 0), 5)], t) for d in (-1, 0, 1, 2)], v - k))

    rings = [[net(v, t) for t in places] for v in up]
    middle = Vector((0, -ANKLE_BACK - 0.002, 0))

    def rolled(across, rise):
        """The opening's edge, rolled over towards the ankle: the collar's padding."""
        out = []
        for p in rings[len(up) - 1]:
            way = Vector((middle.x - p.x, middle.y - p.y, 0)).normalized()
            out.append(p + way * across + Vector((0, 0, rise)))
        return out
    rolls = [(0.0022, 0.0022), (0.0052, 0.0026), (0.0085, -0.0010), (0.0115, -0.0100)] if best else [(0.0042, 0.0026), (0.0110, -0.0090)] if fine else []
    rings += [rolled(*r) for r in rolls]
    lined = len(rings) - 2

    def paint(i, j):
        t = (places[j] + (places[j + 1] if j + 1 < len(places) else 12)) / 2
        if fine and i >= lined:
            return "strap"
        # A heel in the kit's colour.
        return heel if 4.65 < t < 7.35 and i < len(up) - 1 else "shoes"

    def skinned(rings, paint, caps):
        """`loft`, open at an end or both, its faces turned to look outwards."""
        before = set(m.bm.faces)
        loft(m, rings, paint, caps=caps)
        faces = [f for f in m.bm.faces if f not in before]
        centre = sum((f.calc_center_median() for f in faces), Vector()) / len(faces)
        if sum(f.normal.dot(f.calc_center_median() - centre) * f.calc_area() for f in faces) < 0:
            bmesh.ops.reverse_faces(m.bm, faces=faces)
    if not fine:
        # The pack's in one skin, from the sole up over the ankle, a corner of one to a corner of the other.
        for p in rings[0]:
            p.z -= 0.006
        for z, w, reach in ((0.099, 0.0340, 0.0530), (0.1185, 0.0285, 0.0330)):
            ring = []
            for p in rings[3]:
                way = Vector((p.x / 0.0342, (p.y + ANKLE_BACK) / (0.055 if p.y > -ANKLE_BACK else 0.0565))).normalized()
                ring.append(Vector((way.x * (w + wear), -ANKLE_BACK + way.y * (reach if way.y > 0 else min(reach, 0.0415) + wear),
                                    z + wear + (0.017 - wear) * max(way.y, 0))))       # (higher in front: the instep)
            rings.append(ring)
        skinned(rings, lambda i, j: "sole" if i == 0 else "socks" if i > 2 else paint(i, j), (True, True))
        m.box((-0.042, -0.040, -0.010), (0.042, 0.040, 0.0095), "carbon")
        return
    skinned(rings, paint, (False, False))
    skin = BVHTree.FromBMesh(m.bm)

    # The foot, in the sock.
    foot = FOOT
    if best:
        foot = [tuple(p + (q - p) * k for p, q in zip(a, b)) if k < 1 else b for a, b in zip(FOOT, FOOT[1:]) for k in (0, 0.5)] + [FOOT[-1]]
    round_ = 20 if best else 10
    ball = []
    for z, w, ahead, behind in foot:
        z += wear * max((z - 0.10) / 0.03, 0)
        ball.append([Vector(((w + wear) * math.sin(a), -ANKLE_BACK + ((ahead if math.cos(a) > 0 else behind) + wear) * math.cos(a), z))
                     for a in (2 * math.pi * k / round_ for k in range(round_))])
    skinned(ball, lambda i, j: "socks", (False, True))

    # The sole: a thin stiff plate, a little proud of the upper all round.
    def edge(out, drop):
        ring = []
        for t in places:
            p = net(0, t)
            way = Vector((p.x, p.y + 0.05 if p.y > 0 else p.y + 0.13 if p.y < -0.13 else 0, 0)).normalized()
            ring.append(p + way * out + Vector((0, 0, drop)))
        return ring
    skinned([edge(-0.001, 0.0040), edge(0.0024, 0.0022), edge(0.0020, -0.0030), edge(-0.0030, -0.0058)] if best else [edge(0.0010, 0.0036), edge(0.0012, -0.0052)],
            lambda i, j: "sole", (False, True))

    def on(y, a, lift):
        """The place on the upper `a` degrees round from its outer side, over the top, at `y`."""
        way = Vector((side * math.cos(math.radians(a)), 0, math.sin(math.radians(a))))
        hit, face, _, _ = skin.ray_cast(Vector((0, y, 0.034)), way)
        return hit + face * (lift if face.dot(way) > 0 else -lift)
    # Two straps, drawn over the instep from the outside down to the sole on the inside.
    turns = [-14, 0, 12, 24, 36, 50, 65, 80, 100, 115, 130, 144, 156, 168, 180, 194] if best else [-12, 14, 36, 66, 114, 144, 166, 192]
    for y, lean, wide in ((0.028, 0.010, 0.0150), (-0.028, 0.014, 0.0180)):
        lift, rows = 0.0020, []
        for a in turns:
            c = y + lean * math.cos(math.radians(a))
            w = wide / 2
            rows.append([on(c + w, a, -0.0006), on(c + w * 0.92, a, lift), on(c - w * 0.92, a, lift), on(c - w, a, -0.0006)])
        # (Raised wherever the upper's own corners would come through between one place and the next.)
        for _ in range(4):
            for a, b in zip(rows, rows[1:]):
                for k in (0.25, 0.5, 0.75):
                    for across in (0, 0.33, 0.67, 1):
                        p = a[1].lerp(a[2], across).lerp(b[1].lerp(b[2], across), k)
                        way = (p - Vector((0, p.y, 0.034))).normalized()
                        short = (skin.ray_cast(Vector((0, p.y, 0.034)), way)[0] - p).dot(way) + 0.0009
                        if short > 0:
                            for q in (a[1], a[2], b[1], b[2]):
                                q += way * short * 0.7
        for a, b in zip(rows, rows[1:]):
            for p, q in ((0, 1), (1, 2), (2, 3)):
                face = [a[p], a[q], b[q], b[p]]
                m.face(face if side < 0 else face[::-1], "strap")
    # The closure's dial, small and round, at the outer end of the upper strap.
    at, out = on(-0.017, 24, 0.0020), (on(-0.017, 24, 0.01) - on(-0.017, 24, 0)).normalized()
    m.cylinder(at - out * 0.002, at + out * 0.0050, 0.0080, 16 if best else 8, "metal", r_b=0.0068, open_a=True)
    # The flash: two slanting stripes along the outside of the heel.
    for y in (-0.074, -0.092):
        line = [(y - 0.020 * k, 0.023 + 0.038 * k) for k in ((0, .33, .67, 1) if best else (0, .5, 1))]
        pts = []
        for a, z in line:
            pair = []
            for d in (0.0052, -0.0052):
                hit, face, _, _ = skin.ray_cast(Vector((0, a + d, z)), Vector((side, 0, 0)))
                pair.append(hit + Vector((side * 0.0011, 0, 0)))
            pts.append(pair)
        for a, b in zip(pts, pts[1:]):
            face = [a[0], b[0], b[1], a[1]]
            m.face(face if side > 0 else face[::-1], flash)
    # The cleat, holding the sole to the pedal under the ball of the foot.
    if best:
        m.box((-0.020, -0.028, 0.006), (0.020, 0.030, 0.0125), "strap")
    # The pedal: a slim body under the ball of the foot, on its axle.
    loft(m, [[Vector((x, y * k, z)) for y, z in ((-0.040, -0.002), (-0.030, -0.010), (0.030, -0.010), (0.040, -0.002), (0.034, 0.0095), (-0.034, 0.0095))]
             for x, k in ((-0.040, 0.62), (-0.030, 1), (0.030, 1), (0.040, 0.62))], lambda i, j: "carbon")
    m.cylinder((-side * 0.045, 0, 0), (side * 0.03, 0, 0), 0.008, 6, "metal")


# MARK: The body


# Down the trunk: (distance down the spine, half-width, depth in front, depth behind, how far behind the spine it
# sits). (The last column bows the back: riders' backs are a long gentle arch, highest over the shoulder blades.)
TRUNK_TABLE = [(0.00, 0.184, 0.106, 0.098, 0.004), (0.10, 0.184, 0.118, 0.107, 0.020), (0.22, 0.164, 0.114, 0.113, 0.034),
               (0.33, 0.147, 0.108, 0.108, 0.037), (0.40, 0.145, 0.107, 0.108, 0.034), (0.48, 0.154, 0.106, 0.111, 0.025),
               (0.52, 0.159, 0.104, 0.112, 0.017), (0.585, 0.156, 0.094, 0.106, 0.002)]
TRUNK_LONG, TRUNK_TOP, TRUNK_SEAT = 0.585, 0.095, 0.115      # its length, and how far its ends round off beyond
HEM, POCKET = 0.498, 0.360                                   # the jersey's hem, and its pockets' openings
# Round the trunk the back's middle is 90 degrees, the rider's right 0, the chest 270.
TRUNK_BUMPS = [
    Bump(0.22, 90, 0.21, 12, -0.017),                                   # the groove of the spine
    Bump(0.32, 66, 0.16, 15, 0.009), Bump(0.32, 114, 0.16, 15, 0.009),  # the muscles either side of it
    Bump(0.10, 52, 0.062, 22, 0.024), Bump(0.10, 128, 0.062, 22, 0.024),  # shoulder blades
    Bump(0.18, 18, 0.08, 28, 0.013), Bump(0.18, 162, 0.08, 28, 0.013),  # lats
    Bump(0.605, 54, 0.060, 27, 0.015), Bump(0.605, 126, 0.060, 27, 0.015),  # glutes
    Bump(0.65, 90, 0.07, 13, -0.010),                                    # and the cleft between them, bridged by the shorts
    Bump(0.635, 240, 0.045, 26, 0.013), Bump(0.635, 300, 0.045, 26, 0.013),  # what's sat on, either side of the saddle's middle
    Bump(0.10, 240, 0.05, 28, 0.005), Bump(0.10, 300, 0.05, 28, 0.005), # chest
]
# The jersey's folds, where a rider's bend and reach pull it (the right side's; the left's mirror them): over the hip and
# into the waist, and from the armpit down the flank and up the chest.
_FOLDS = [((0.292, 4), (0.340, 60), 0.016, 0.0072), ((0.322, -22), (0.350, 24), 0.015, 0.0084), ((0.392, -34), (0.384, 8), 0.016, 0.0084),
          ((0.442, -52), (0.424, 2), 0.015, 0.0072), ((0.070, 10), (0.190, 46), 0.016, 0.0072), ((0.115, -8), (0.250, 14), 0.016, 0.0078),
          ((0.085, -36), (0.205, -50), 0.016, 0.0065), ((0.262, -50), (0.285, -88), 0.017, 0.0072), ((0.335, -46), (0.345, -88), 0.016, 0.0072),
          ((0.402, -56), (0.408, -90), 0.015, 0.0065)]
TRUNK_FOLDS = [Fold(a, b, w, h) for a, b, w, h in _FOLDS] + [Fold((a[0], 180 - a[1]), (b[0], 180 - b[1]), w, h) for a, b, w, h in _FOLDS]


TRUNK_CLOTH = TRUNK_BUMPS + TRUNK_FOLDS


def trunk_radius(t, degrees, bumps=TRUNK_BUMPS):
    """How far the trunk's surface is from its middle line, `t` down the spine and `degrees` round it."""
    _, half, front, back, _ = smooth(TRUNK_TABLE, min(max(t, 0), TRUNK_LONG))
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    deep = back if s > 0 else front
    # Squarer than an oval: a trunk is flat across the back and the chest.
    return (abs(c / half) ** 2.4 + abs(s / deep) ** 2.4) ** (-1 / 2.4) + sum(b.height(t, degrees) for b in bumps)


def trunk_point(t, degrees, out=0.0):
    """The point on the trunk's surface (this file's coordinates) `t` down the spine, `degrees` round it, `out` proud."""
    shift = smooth(TRUNK_TABLE, min(max(t, 0), TRUNK_LONG))[4]
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    centre = SHOULDER + SPINE * t + BACKWARD * shift
    return here(centre + (Vector((1, 0, 0)) * c + BACKWARD * s) * (trunk_radius(t, degrees) + out))


# MARK: Where the trunk, the sleeves, the neck and the hips run into each other
#
# Each is a skin of its own. Left as they are they meet in a notch, so each is described as a field too (metres outside
# it, roughly), and near a join both skins move out onto one surface rounded into the two, in the same places with the
# same shading: the cloth runs on from the back into the sleeve, up round the neck, and down over the hip.

HIP_BALL = 0.0815            # the thigh's round top, about the joint: the shorts run onto it whichever way the leg points
HIP_AHEAD = Vector((0, -math.sin(math.radians(32)), -math.cos(math.radians(32))))   # the middle of the way it swings
SHOULDER_BLEND, NECK_BLEND, HIP_BLEND = 0.075, 0.032, 0.055


def _outside(r, reach, past, cap):
    """How far outside a rounded-off tube: `r` from its middle where its surface is at `reach`, `past` its end by that
    much, where it closes in a dome `cap` long."""
    if past <= 0:
        return r - reach
    f = math.sqrt((r / reach) ** 2 + (past / cap) ** 2)
    # (Over the field's own slope, to be in metres.)
    slope = math.sqrt((r / reach ** 2) ** 2 + (past / cap ** 2) ** 2) / max(f, 1e-6)
    return (f - 1) / max(slope, 1e-6)


def trunk_field(p, bumps=TRUNK_BUMPS):
    d = TO_APP @ p - SHOULDER
    t = d.dot(SPINE)
    inside = min(max(t, 0), TRUNK_LONG)
    back = d.dot(BACKWARD) - smooth(TRUNK_TABLE, inside)[4]
    reach = trunk_radius(t if t > TRUNK_LONG else inside, math.degrees(math.atan2(back, d.x)), bumps)
    return _outside(math.hypot(d.x, back), reach, max(-t, t - TRUNK_LONG), TRUNK_TOP if t < 0 else TRUNK_SEAT)


_ARMS = {}


def arm_field(side):
    def field(p):
        if side not in _ARMS:
            _ARMS[side] = arm_frames(side)[0].inverted()
        q = _ARMS[side] @ p
        s = min(max(q.z, 0), UPPER_ARM)
        reach = limb_radius(UPPER_ARM_TABLE, UPPER_ARM_BUMPS, s, math.degrees(math.atan2(q.x * side, q.y))) + UPPER_ARM_BANDS[0][2]
        return _outside(math.hypot(q.x, q.y), reach, max(-q.z, q.z - UPPER_ARM), 0.05)
    return field


NECK_WIDE, NECK_UP = 0.052, 0.03                                     # the neck as the jersey's cloth meets it, and how far up it climbs it


def neck_field(p):
    d = TO_APP @ p - NECK_BASE
    along = min(max(d.dot(NECK_OUT), -0.03), NECK_UP)
    return (d - NECK_OUT * along).length - NECK_WIDE


def hip_field(p):
    q = TO_APP @ p
    d = Vector((abs(q.x), q.y, q.z)) - HIP
    along = min(max(d.dot(HIP_AHEAD), 0), 0.05)
    return (d - HIP_AHEAD * along).length - HIP_BALL - 0.06 * along


def rounded(a, b, k):
    """Two fields' union, the corner between them filled over `k` metres."""
    h = max(k - abs(a - b), 0) / k
    return min(a, b) - h * h * k / 4


def cloth(p):
    """The jersey's whole surface as one field: trunk, sleeves and up to the neck."""
    arm = arm_field(1 if p.x > 0 else -1)(p)
    return rounded(rounded(trunk_field(p, TRUNK_CLOTH), arm, SHOULDER_BLEND), neck_field(p), NECK_BLEND)


def slope(field, p, e=0.002):
    return Vector([field(p + v) - field(p - v) for v in (Vector((e, 0, 0)), Vector((0, e, 0)), Vector((0, 0, e)))]).normalized()


def raised(p, own, other, whole):
    """`p`, on the skin of `own`, moved out onto `whole` where `other` is near; under it past the seam between the two."""
    near = other(p)
    if near > 0.09:
        return p
    out = slope(own, p)
    lo, hi = 0.0, 0.05
    if whole(p) >= 0:
        return p
    for _ in range(9):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if whole(p + out * mid) < 0 else (lo, mid)
    q = p + out * lo
    # Past the seam the other skin is the one that shows: this one dives under it.
    past = own(q) - other(q)
    return q - out * min(max(past - 0.002, 0) * 0.45, lo + 0.012)


def joined(p, which):
    """A corner of the jersey moved onto the joined-up cloth: `which` 0 the trunk's, 1 the right sleeve's, 2 the left's."""
    side = {0: 1 if p.x > 0 else -1, 1: 1, 2: -1}[which]
    arm = arm_field(side)
    if which:
        return raised(p, arm, trunk_field, cloth)
    if neck_field(p) < 0:
        return p                        # inside the neck: never seen
    return raised(p, trunk_field, lambda q: min(arm(q), neck_field(q)), cloth)


def seated(p, joined_to_thigh=1.0):
    """A corner of the seat of the shorts: run onto the round top of the thigh, and pressed flat on the saddle."""
    whole = lambda q: rounded(trunk_field(q), hip_field(q), HIP_BLEND)
    p = p.lerp(raised(p, trunk_field, hip_field, whole), joined_to_thigh)
    # Soft enough to give over the saddle and round its edges, SEAT_FLAT (app's y) its lowest.
    edge = max(abs(p.x) - 0.055, 0)
    floor, k = SEAT_FLAT - 0.35 * edge, 0.012
    h = max(k - abs(p.z - floor), 0) / k
    return Vector((p.x, p.y, max(p.z, floor) + h * h * k / 4))


SEAT_FLAT = 1.0050


def settle(m, detail):
    """Shades the jersey as the one surface it is: near a join each corner looks the way the joined cloth does there, so
    the sleeve and the back show no edge between them."""
    body = m.parts["body"]
    m.face_way = getattr(m, "face_way", None)
    if detail["face"] is None:
        return

    def way(p, own):
        arm = arm_field(1 if p.x > 0 else -1)(p)
        if min(arm, neck_field(p)) < 0.05 and trunk_field(p) < 0.05 and abs(cloth(p)) < 0.012:
            return slope(cloth, p, 0.004)
    shade(body, "jersey", way)
    # The face, as finely shaped as the head it's cut down from; and the neck, up into the jaw and the nape: one skin, no crease.
    if m.face_way:
        skin, back, turn = m.face_way

        def face(p, own):
            q = back @ p
            if q.z < 0.004 or q.z > 0.21 or math.hypot(q.x, q.y) > 0.14:
                return None
            way, far = skin.way(q)
            k = min(max((0.0045 - far) / 0.003, 0), 1)
            return (own * (1 - k) + turn @ way * k).normalized() if k > 0 else None
        shade(body, ("skin", "lip", "hair"), face)
    shade(body, "skin", lambda p, own: own if abs(neck_field(p)) < 0.016 else None)
    for side in (-1, 1):
        shade(body, ("shorts", "shorts_side"), about_joint(here(Vector((HIP.x * side, HIP.y, HIP.z))), 0.086, 0.118))
        shade(body, "skin", about_joint(here(arm_joints(side, SHOULDER, STEM_END)[1]), 0.046, 0.066))


def settle_hips(m, paint, detail, thigh=None):
    """The crossing of thigh and seat in a suit's own `paint`, shaded as one: the body's part of it, or a `thigh`'s."""
    if detail["face"] is None:
        return
    if thigh:
        shade(m.parts[thigh], paint, about_joint(Vector((0, 0, 0)), 0.086, 0.118))
    else:
        for side in (-1, 1):
            shade(m.parts["body"], paint, about_joint(here(Vector((HIP.x * side, HIP.y, HIP.z))), 0.086, 0.118))


def settle_ankle(m, paint, detail, tag, wear=0.0):
    """The crossing of shin and foot at the ankle, shaded as one. `wear` as `shoe` has it."""
    if detail["face"] is None:
        return
    shade(m.parts["shin_" + tag], paint, about_joint(Vector((0, 0, SHIN)), 0.036 + wear, 0.066 + wear))
    shade(m.parts["shoe_" + tag], paint, about_joint(Vector((0, -ANKLE_BACK, ANKLE_UP)), 0.036 + wear, 0.066 + wear))


def about_joint(centre, near, far, ahead=0.0):
    """Two parts that turn on each other at a joint cross somewhere round it, in a different place at each angle. Shaded
    there straight out from the joint, both are lit alike wherever that is, and the crossing doesn't show as an edge.
    `near` and `far`: all of it within one, none of it past the other. `ahead` counts the front (+y) as further off, where
    a joint has a shape of its own."""
    def way(p, own):
        d = p - centre
        k = min(max((far - d.length - ahead * max(d.y, 0)) / (far - near), 0), 1)
        k = k * k * (3 - 2 * k)
        return (own * (1 - k) + d.normalized() * k).normalized() if k > 0 and own.dot(d) > 0 else None
    return way


def shade(obj, paint, way):
    """Turns the shading of the corners in `paint` (one name, or several) to `way(point, as it is)`, where that gives one. The points round an
    edge of the paint, and every other corner, keep what they have, sharp edges and all."""
    mesh = obj.data
    slots = {k for k, mat in enumerate(mesh.materials) if mat.name.split(".")[0] in ((paint,) if isinstance(paint, str) else paint)}
    ways = [corner.vector.copy() for corner in mesh.corner_normals]
    on, off, faces = {}, set(), {}
    for poly in mesh.polygons:
        faces.update((k, poly.normal.copy()) for k in poly.loop_indices)
        for i, k in zip(poly.vertices, poly.loop_indices):
            if poly.material_index in slots:
                on.setdefault(i, []).append(k)
            else:
                off.add(i)
    for i, corners in on.items():
        if i in off:
            continue
        own = sum((ways[k] for k in corners), Vector()).normalized()
        turned = way(mesh.vertices[i].co, own)
        if turned:
            for k in corners:
                if faces[k].dot(turned) > 0.05:                     # (never away from its own face)
                    ways[k] = turned
    mesh.normals_split_custom_set(ways)


def torso(m, detail, pattern=None):
    """Shoulders to the seat of the shorts, down the rider's back as it lies on the bike. `pattern(t, degrees,
    paint)`, if given, repaints the face there from the jersey's own paint."""
    top, seat, hem, sides = TRUNK_TOP, TRUNK_SEAT, HEM, detail["torso"]
    sides = min(sides, 16) if pattern else sides                    # (a suit's panels are drawn for its sixteen)
    fine = sides > 30
    step = 0.0195 if fine else detail["step"] * (1.12 if detail["extras"] else 1.25)
    count = max(round(TRUNK_LONG / step), 2)
    marks = [round(k * TRUNK_LONG / count, 4) for k in range(count + 1)]
    marks = [t for t in marks if abs(t - hem) > step * 0.4 and abs(t - (hem - 0.016)) > step * 0.4]
    marks = sorted(marks + [hem - 0.0166, hem - 0.0154, hem - 0.0006, hem + 0.0006])
    tailored = detail["extras"] and pattern is None
    if tailored:
        # The pockets' openings: a lip in the same skin, so the pattern runs on over it.
        marks = sorted([t for t in marks if abs(t - POCKET) > 0.018] + [POCKET - 0.012] * fine + [POCKET - 0.0010, POCKET, POCKET + 0.0055, POCKET + 0.012])
    domes = detail["cap"]
    marks = [-top * k for k in domes[::-1]] + marks + [TRUNK_LONG + seat * k for k in (domes if len(domes) > 1 or detail["face"] is None else (0.5, 0.9))]
    across = Vector((1, 0, 0))
    turn = 360 / sides
    seam_at = round(23 / turn) * turn                               # the pockets' seams, on a line of corners
    bumps = TRUNK_CLOTH if tailored else TRUNK_BUMPS

    def hung(t, s):
        """Where the ring at `t` runs: the jersey's hem is level behind and rides up a little in front."""
        if not tailored:
            return t
        near = (t - POCKET) / (hem - POCKET) if t < hem else (TRUNK_LONG - t) / (TRUNK_LONG - hem)
        return t - 0.024 * (1 - s) / 2 * min(max(near, 0), 1)

    rings, places = [], []
    for t0 in marks:
        ring, place = [], []
        for j in range(sides):
            degrees = 360 * j / sides
            c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
            t = hung(t0, s)
            inside = min(max(t, 0), TRUNK_LONG)
            shift = smooth(TRUNK_TABLE, inside)[4]
            k = 1.0
            if t < 0:
                k = math.sqrt(max(1 - (t / top) ** 2, 0.0004))
            elif t > TRUNK_LONG:
                k = math.sqrt(max(1 - ((t - TRUNK_LONG) / seat) ** 2, 0.0004))
            r = trunk_radius(t if t > TRUNK_LONG else inside, degrees, bumps)
            if tailored and t0 < hem:
                r += 0.0022                                         # cloth over the shorts
                if s > 0 and t0 >= POCKET:
                    # Three pockets across the back: each stands off it at the opening, a little full, and lies flat again
                    # at the seams between them, at the sides and at the hem.
                    down, over = (t0 - POCKET) / (hem - POCKET), abs(degrees - 90)
                    sides_in = min(max((74 - over) / 12, 0), 1)
                    seam = math.exp(-((over - seam_at) / max(4.5, turn * 0.45)) ** 2)
                    rolled = -0.0014 if abs(t0 - POCKET - 0.0055) < 1e-6 else 0       # the opening's turned edge
                    r += sides_in * (rolled + 0.0052 * (1 - down) * (1 - 0.35 * seam) + 0.0060 * math.sin(math.pi * min(down * 1.1, 1)) * (1 - 0.95 * seam))
            p = here(SHOULDER + SPINE * t + BACKWARD * shift + (across * c + BACKWARD * s) * r * k)
            if t > 0.42:
                p = seated(p)
                if t > TRUNK_LONG:
                    # (In the distance there are so few corners that it would float over the saddle; and a suit's back may
                    # lie lower than this, which lifts its seat.)
                    p.z -= (0.006 if detail["face"] is None else 0) + (0 if not pattern else 0.004 if detail["face"] else 0.0083)
            elif pattern is None and detail["face"] is not None:
                p = joined(p, 0)
            ring.append(p)
            place.append(t)
        rings.append(ring)
        places.append(place)

    def paint(i, j):
        t = (marks[i] + marks[i + 1]) / 2
        name = "shorts" if t > hem else "jersey_trim" if t > hem - 0.016 else "jersey"
        if pattern:
            return pattern(t, 360 * (j + 0.5) / sides, name)
        return name                                                 # (the shorts' side panels start on the thigh, which turns under the hip)

    # The jersey's pattern is laid round the trunk and down it (over the 0.874 m the app's patterns are drawn for).
    loft(m, rings, paint, uv=lambda i, j: (j / sides, min(max((places[i][j % sides] + top) / 0.874, 0), 1)),
         cloth=lambda i, j: (0.75 - j / sides, min(max((places[i][j % sides] + top) / 0.874, 0), 0.70)))
    if tailored:
        # The top of the trunk is closed inside the neck, where it's never seen.
        inside = [f for f in m.bm.faces if f.material_index == m.index["jersey"] and all(neck_field(v.co) < -0.006 for v in f.verts)]
        bmesh.ops.delete(m.bm, geom=inside, context='FACES')
        # The zip, along the chest's own corners, so it stays on the cloth at both near resolutions.
        front = here(-BACKWARD)
        zip_line = [r[3 * sides // 4] + front * 0.0012 for t, r in zip(marks, rings) if 0 <= t < hem - 0.017]
        ribbon(m, zip_line, [front] * len(zip_line), 0.006, "jersey_trim")


FOREARM_BANDS = [(-1, "skin", 0.0), (0.245, "glove", 0.002)]


def arm_joints(side, shoulders, stem):
    """Solve the same reach for the sleeve, its light piping and the hand on the hood."""
    shoulder = shoulders + Vector((SHOULDER_X * side, -0.018, 0.008))
    hood = stem + Vector((BAR_X * side, 0.036, -0.075))
    wrist = stem + Vector(((BAR_X + WRIST.x) * side, WRIST.y, WRIST.z))
    elbow, end, hinge = two_bone(shoulder, wrist, UPPER_ARM, FOREARM, lambda d: Vector((0.3 * side, -0.55, 0.75)))
    return shoulder, elbow, end, hinge, hood, wrist


def arm_frames(side, shoulders=SHOULDER, stem=STEM_END):
    """Where an arm's two bones lie (this file's coordinates, as `limb` builds them): upper arm, forearm."""
    shoulder, elbow, end, hinge, _, _ = arm_joints(side, shoulders, stem)
    return placed(bone(shoulder, elbow, hinge)), placed(bone(elbow, end, hinge))


def arms(m, detail, upper=(UPPER_ARM_BUMPS, UPPER_ARM_BANDS, None), fore=(FOREARM_BUMPS, FOREARM_BANDS, None),
         shoulders=SHOULDER, stem=STEM_END, grip=None):
    """Both arms, elbows bent and dropped as they are on the hoods, and the gloved hands over them. `upper` and
    `fore`: each bone's (bumps, bands, pattern) as `limb` takes them, for a sleeve other than the jersey's. `grip`: what the
    hands hold and how, HOODS if not given."""
    detail = dict(detail, sides=detail["arm"], step=detail["step"] * 1.6)
    for side in (-1, 1):
        shoulder, elbow, end, hinge, hood, wrist = arm_joints(side, shoulders, stem)
        if detail["face"] is None:
            if upper[1] is UPPER_ARM_BANDS:
                hem = shoulder.lerp(elbow, 0.62)                    # a short sleeve, as close to
                tube(m, shoulder, hem, 0.056, "jersey", 3, r_b=0.050)
                tube(m, hem, elbow, 0.044, "skin", 3, r_b=0.040)
            else:
                tube(m, shoulder, elbow, 0.050, "jersey", 3, r_b=0.040)
            # (On the hood, or on the bar's end where that's all there is this far off.)
            tube(m, elbow, stem + Vector((BAR_X * side, 0.020, -0.010)) if grip else hood, 0.040, "skin", 3, r_b=0.030)
            continue
        # (It ends inside the glove's cuff, which turns on from there to the hand.)
        sleeve_to_wrist(m, side, upper, (fore[0], [b for b in fore[1] if b[1] != "glove"], fore[2]),
                        FOREARM - 0.018, placed(bone(shoulder, elbow, hinge)), placed(bone(elbow, end, hinge)), detail)
        # The hand, its cuff over the end of the forearm. (Built for the right arm; the left is its mirror.)
        _, elbow, end, hinge, _, _ = arm_joints(1, shoulders, stem)
        back = (elbow - end).normalized()
        hand(m, side, stem, back, (hinge - back * hinge.dot(back)).normalized(), detail, grip or HOODS)


ELBOW = 0.036                                                       # where the arm starts to turn, each side of the elbow


def sleeve_to_wrist(m, side, upper, fore, reach, upper_at, fore_at, detail):
    """An arm from the shoulder to `reach` along the forearm, in one skin round the elbow. `upper` and `fore`: each bone's
    (bumps, bands, pattern) as `limb` takes them, on UPPER_ARM_TABLE and FOREARM_TABLE; `upper_at`, `fore_at`: where each
    lies. The upper arm carries the jersey's pattern, as `limb`'s sleeves do."""
    sides, step = detail["sides"], detail["step"]

    def along(a, b, bands):
        """Where the rings go from `a` to `b`: evenly, but each band keeps both its edges."""
        n = max(round((b - a) / step), 1)
        marks = [a + (b - a) * k / n for k in range(n + 1)]
        edges = [start for start, _, _ in bands[1:] if a < start < b]
        marks = [s for s in marks if s in (marks[0], marks[-1]) or all(abs(s - e) > step * 0.4 for e in edges)]
        return sorted(marks + [e + d for e in edges for d in (-0.0006, 0.0006)])

    def band(bands, s):
        return [b for b in bands if b[0] <= s][-1]

    def ring(table, limb, s, at, z=None, k=1.0):
        out = []
        for j in range(sides):
            p = limb_point(table, limb[0], band(limb[1], s)[2], s, 360 * j / sides, side)
            out.append(at @ Vector((p.x * k, p.y * k, s if z is None else z)))
        return out

    rings, faces = [], []                                           # each ring, and (bone, how far along it) for the paint
    for k in detail["cap"][::-1]:
        rings.append(ring(UPPER_ARM_TABLE, upper, 0, upper_at, -0.05 * k, math.sqrt(max(1 - k * k, 0.0004))))
        faces.append((upper, -0.05 * k))
    for s in along(0, UPPER_ARM - ELBOW, upper[1]):
        rings.append(ring(UPPER_ARM_TABLE, upper, s, upper_at))
        faces.append((upper, s))
    # Round the elbow: each line down the arm turns where the two bones' lines meet, tight on the point of the elbow.
    lower = ring(FOREARM_TABLE, fore, ELBOW, fore_at)
    down, on = ((at.to_3x3() @ Vector((0, 0, 1))).normalized() for at in (upper_at, fore_at))
    elbow = fore_at.translation
    slope = math.tan(down.angle(on) / 2)
    start, turns = rings[-1], (0.25, 0.5, 0.75) if detail["extras"] else (0.5,)
    for t in turns:
        turned = []
        for j, (a, b) in enumerate(zip(start, lower)):
            out = (a - elbow - down * (a - elbow).dot(down)).dot((upper_at.to_3x3() @ Vector((0, 1, 0))).normalized())
            corner = (a + down * (ELBOW + out * slope) + b - on * (ELBOW + out * slope)) / 2
            w = 1.5 if out > 0 else 0.8
            u, v, x = (1 - t) ** 2, 2 * t * (1 - t) * w, t * t
            turned.append((a * u + corner * v + b * x) / (u + v + x))
        rings.append(turned)
        faces.append((upper, UPPER_ARM) if t < 0.5 else (fore, 0))
    for s in along(ELBOW, reach, fore[1]):
        rings.append(ring(FOREARM_TABLE, fore, s, fore_at))
        faces.append((fore, s))
    if detail["extras"]:                                            # (the pack's ends flat, inside the cuff)
        rings.append(ring(FOREARM_TABLE, fore, reach, fore_at, reach + 0.004, 0.6))
        faces.append((fore, reach))

    def paint(i, j):
        limb, s = faces[i]
        if limb is faces[i + 1][0]:
            s = (s + faces[i + 1][1]) / 2
        name = band(limb[1], max(s, 0))[1]
        return limb[2](s, 360 * (j + 0.5) / sides, name) if limb[2] else name

    # A sleeve takes the jersey's pattern as the app's sleeves do: round the arm, and down it from 0.12.
    def uv(i, j):
        limb, s = faces[i]
        return (j / sides, 0.12 + min(max(s if limb is upper else UPPER_ARM, 0), UPPER_ARM) * 0.9)

    def cloth(i, j):
        limb, s = faces[i]
        down = min(max((s if limb is upper else UPPER_ARM) / 0.190, 0), 1)
        return ((j / sides + (side > 0)) / 2, (364 + 146 * down) / 512)

    loft(m, rings, paint, uv=uv, cloth=cloth)


# MARK: The hands
#
# In metres from the end of the bar's top (a stem's end, BAR_X to the side): x away from the stem, y up, z back, the
# right hand's; the left is its mirror. The hand rides on the hood: the web between thumb and finger over the hood's top
# behind its horn, the palm down its outside, the thumb down its inside, two fingers over the lever and two under the bar.

BAR_X = 0.21
WRIST = Vector((0.0167, 0.0531, -0.0104))
# What the hand holds, as `bike` builds it: (from, to, half across and half deep at each end).
HOLD = [((0, 0.000, -0.040), (0, 0.004, -0.050), (0.0128, 0.0130), (0.0160, 0.0165)),               # the hood
        ((0, 0.004, -0.050), (0, 0.020, -0.082), (0.0160, 0.0165), (0.0160, 0.0175)),
        ((0, 0.020, -0.082), (0, 0.040, -0.108), (0.0160, 0.0175), (0.0170, 0.0210)),
        ((0, 0.040, -0.108), (0, 0.052, -0.122), (0.0170, 0.0210), (0.0155, 0.0190)),
        ((-0.050, 0, 0), (-0.015, 0, -0.006), (0.0125, 0.0125), (0.0125, 0.0125)),                  # the bar
        ((-0.015, 0, -0.006), (0, 0, -0.030), (0.0125, 0.0125), (0.0125, 0.0125)),
        ((0, 0, -0.030), (0, -0.010, -0.075), (0.0125, 0.0125), (0.0125, 0.0125)),
        ((0, -0.010, -0.075), (0, -0.0305, -0.0895), (0.0125, 0.0125), (0.0125, 0.0125)),
        ((0, -0.0305, -0.0895), (0, -0.055, -0.097), (0.0125, 0.0125), (0.0125, 0.0125)),
        ((0, 0.030, -0.110), (0, 0, -0.1255), (0.0050, 0.0065), (0.0058, 0.0062)),                  # the lever
        ((0, 0, -0.1255), (0.0015, -0.038, -0.129), (0.0058, 0.0062), (0.0066, 0.0048))]
# Each finger's joints (knuckle, middle joint, last joint, the middle of its tip) and its half-thickness at each.
FINGERS = [
    (((0.0277, 0.0445, -0.0990), (0.0213, 0.0171, -0.1329), (-0.0003, 0.0040, -0.1389), (-0.0160, 0.0000, -0.1356)),
     (0.0098, 0.0091, 0.0082, 0.0070)),
    (((0.0330, 0.0250, -0.0930), (0.0270, -0.0048, -0.1302), (0.0036, -0.0203, -0.1408), (-0.0132, -0.0251, -0.1399)),
     (0.0100, 0.0093, 0.0084, 0.0072)),
    (((0.0350, 0.0070, -0.0830), (0.0250, -0.0251, -0.1114), (-0.0012, -0.0317, -0.1113), (-0.0163, -0.0280, -0.1040)),
     (0.0096, 0.0089, 0.0080, 0.0069)),
    (((0.0325, -0.0080, -0.0690), (0.0250, -0.0319, -0.0934), (0.0138, -0.0425, -0.1070), (0.0025, -0.0479, -0.1160)),
     (0.0086, 0.0078, 0.0070, 0.0060)),
]
# The thumb: its root at the wrist, its knuckle, its joint and its tip.
THUMB = (((0.0070, 0.0460, -0.0360), (-0.0252, 0.0307, -0.0677), (-0.0268, 0.0364, -0.0956), (-0.0240, 0.0318, -0.1144)),
         (0.0135, 0.0118, 0.0106, 0.0086))
HOODS = (HOLD, FINGERS, THUMB)
# A plain grip in place of the hood (the Neon Quarter's light-cycle): all four fingers closed round it, the palm as above.
BAR_GRIP = (
    [((-0.200, 0, 0), (0, 0, 0), (0.0125, 0.0125), (0.0125, 0.0125)), ((0, 0, 0), (0, 0.005, -0.060), (0.0125, 0.0125), (0.0125, 0.0125)),
     ((0, 0.005, -0.060), (0, 0.050, -0.118), (0.0190, 0.0190), (0.0140, 0.0140))],
    [(((0.0305, 0.0425, -0.0980), (0.0164, 0.0326, -0.1385), (-0.0089, 0.0359, -0.1334), (-0.0197, 0.0399, -0.1216)), FINGERS[0][1]),
     (((0.0355, 0.0220, -0.0900), (0.0157, 0.0173, -0.1301), (-0.0090, 0.0221, -0.1178), (-0.0210, 0.0251, -0.1055)), FINGERS[1][1]),
     (((0.0375, 0.0040, -0.0790), (0.0145, -0.0121, -0.1055), (-0.0090, -0.0030, -0.0985), (-0.0215, 0.0040, -0.0870)), FINGERS[2][1]),
     (((0.0350, -0.0110, -0.0650), (0.0145, -0.0215, -0.0870), (-0.0040, -0.0165, -0.0840), (-0.0165, -0.0110, -0.0765)), FINGERS[3][1])],
    (((0.0070, 0.0460, -0.0360), (-0.0270, 0.0330, -0.0660), (-0.0295, 0.0220, -0.0940), (-0.0205, 0.0130, -0.1110)), THUMB[1]))
FINGER_HEM, THUMB_HEM = 0.58, 0.42                                  # where the glove ends along the bone past the knuckle
CLOTH, SINK = 0.0013, 0.0010                                        # the glove's thickness; how far flesh gives round the hood
CUFF = 0.027                                                        # how far up the forearm the glove's cuff reaches


def rod(p, a, b, ra, rb):
    """How far the points `p` are outside a rod from `a` to `b`, its half-thickness (across x, square to it) `ra` to `rb`."""
    a, b, ra, rb = (np.array(v, float) for v in (a, b, ra, rb))
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)[..., None]
    q, r = p - a - t * ab, ra + (rb - ra) * t
    if r.shape[-1] == 1:
        return np.linalg.norm(q, axis=-1) - r[..., 0]
    x, y = np.abs(q[..., 0]), np.hypot(q[..., 1], q[..., 2])
    k = np.hypot(x / r[..., 0], y / r[..., 1]) + 1e-9
    return k * (k - 1) / (np.hypot(x / r[..., 0] ** 2, y / r[..., 1] ** 2) + 1e-9)


def melt(a, b, k):
    """Two shapes' distances as one shape's, the crease between them filled over about `k`."""
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k / 4


def held(p, grip):
    """How far points are outside what the hand holds."""
    return np.min([rod(p, *part) for part in grip[0]], axis=0)


class Palm:
    """The hand without its fingers, as distances from its surface: `back` from the wrist up the forearm, `wide` across it."""

    def __init__(self, back, wide, grip):
        self.grip, self.back, self.wide = grip, np.array(back), np.array(wide)
        _, fingers, thumb = grip
        self.wrist, self.knuckles = np.array(WRIST), [np.array(joints[0]) for joints, _ in fingers]
        self.along = np.cross(self.back, self.wide)
        ahead = (self.knuckles[1] + self.knuckles[2]) / 2 - self.wrist
        self.ahead = ahead / np.linalg.norm(ahead)
        up = self.knuckles[0] - self.knuckles[3]                    # towards the thumb's side of the hand
        up = up - self.ahead * (up @ self.ahead)
        self.up = up / np.linalg.norm(up)
        self.under = np.cross(self.up, self.ahead)                  # out of the palm
        self.ways = [(np.array(j[1]) - np.array(j[0])) / np.linalg.norm(np.array(j[1]) - np.array(j[0])) for j, _ in fingers]

    def at(self, along, side, out):
        return self.wrist + self.ahead * along + self.up * side + self.under * out

    def field(self, p):
        _, fingers, thumb = self.grip
        under, ahead, up = self.under, self.ahead, self.up
        # The wrist: an oval, narrowest just short of the hand.
        q = p - self.wrist
        s = q @ self.back
        t = np.clip((CUFF - s) / (CUFF + 0.010), 0, 1)
        half, deep = 0.0285 - 0.0025 * t, 0.0240 - 0.0045 * t
        a, b = q @ self.wide, q @ self.along
        k = np.hypot(a / half, b / deep) + 1e-9
        d = np.maximum(k * (k - 1) / (np.hypot(a / half ** 2, b / deep ** 2) + 1e-9), -0.016 - s)
        # A bone to each knuckle, thin over the back of the hand with a hollow between them, and the knuckle's own round head.
        hand = None
        for (joints, r), way, side in zip(fingers, self.ways, (0.013, 0.005, -0.004, -0.012)):
            joint = np.array(joints[0])
            bone = melt(rod(p, self.at(0.004, side, 0.002), joint + under * 0.002, [0.0120], [r[0] - 0.0002]),
                        rod(p, joint - under * 0.0022 - ahead * 0.002, joint - under * 0.0012 + way * 0.004, [r[0] + 0.0010], [r[0] + 0.0006]), 0.005)
            bone = np.minimum(bone, rod(p, joint, joint + way * 0.020, [r[0]], [r[0] - 0.0006]))
            hand = bone if hand is None else melt(hand, bone, 0.009)
        # The palm: padded under the knuckles, below the little finger and at the thumb's root; and the web to the first finger.
        root, knuckle = np.array(thumb[0][0]), np.array(thumb[0][1])
        first, last = self.knuckles[0], self.knuckles[3]
        hand = melt(hand, rod(p, first + under * 0.006 - ahead * 0.008, last + under * 0.006 - ahead * 0.004, [0.0100], [0.0095]), 0.010)
        hand = melt(hand, rod(p, self.at(0.014, -0.012, 0.008), last + under * 0.005 - ahead * 0.010, [0.0135], [0.0105]), 0.012)
        hand = melt(hand, rod(p, self.at(0.010, 0.012, 0.006), root + (knuckle - root) * 0.55, [0.0135], [thumb[1][0]]), 0.014)
        hand = melt(hand, rod(p, root + (knuckle - root) * 0.50, first - ahead * 0.024 + under * 0.004, [0.0095], [0.0085]), 0.012)
        d = melt(d, hand, 0.022)
        return -melt(-d, held(p, self.grip) + SINK, 0.002)          # flesh flattens on what it holds

    def rings(self, marks, fine=False, only=None):
        """The hand's skin, ring by ring from the cuff to the roots of the fingers: a line of corners over each knuckle and one
        between, one down each edge, four along the palm (`fine`: another between each; `only`: these of them). `marks`: how
        far along each ring goes."""
        k, up, under, ahead = self.knuckles, self.up, self.under, self.ahead
        out = [k[0] - under * 0.013, (k[0] + k[1]) / 2 - under * 0.011, k[1] - under * 0.013, (k[1] + k[2]) / 2 - under * 0.011, k[2] - under * 0.013,
               (k[2] + k[3]) / 2 - under * 0.011, k[3] - under * 0.012, k[3] - up * 0.013 + under * 0.002,
               k[3] + under * 0.014, k[2] + under * 0.014, k[1] + under * 0.014, k[0] + under * 0.014, k[0] + up * 0.013]
        turns = [22, 48, 70, 90, 112, 135, 158, 185, 215, 250, 285, 318, 352]
        ways = np.array([min(range(4), key=lambda i: np.linalg.norm(o - k[i])) for o in out])
        ways = np.array([self.ways[i] for i in ways])
        out = np.array(out)
        if fine:
            out = np.stack([out, (out + np.roll(out, -1, 0)) / 2], 1).reshape(-1, 3)
            ways = np.stack([ways, (ways + np.roll(ways, -1, 0)) / 2], 1).reshape(-1, 3)
            turns = [t for a, b in zip(turns, turns[1:] + [turns[0] + 360]) for t in (a, (a + b) / 2)]
        if only:
            out, ways, turns = out[list(only)], ways[list(only)], [turns[j] for j in only]
        square = lambda v: (lambda w: w / np.linalg.norm(w))(v - self.back * (v @ self.back))
        across = square(up)
        over = np.cross(self.back, across)
        over = over if over @ under < 0 else -over
        round_ = np.array([across * math.cos(math.radians(t)) + over * math.sin(math.radians(t)) for t in turns])
        middle = sum(k) / 4
        rings = []
        for t in marks:
            if t < 0:                                               # on the forearm: -1 at the cuff's end
                centre, aim = self.wrist - self.back * CUFF * t, self.wrist - self.back * CUFF * t + round_ * 0.03
            elif t <= 1:
                centre, aim = self.wrist + (middle - self.wrist) * t, (self.wrist + round_ * 0.03) * (1 - t) + out * t
            else:                                                   # past the knuckles, on the way the fingers go
                on = (t - 1) * 0.090
                centre, aim = middle + sum(self.ways) / 4 * on, out + ways * on
            way = aim - centre
            way /= np.linalg.norm(way, axis=1)[:, None]
            p = centre + way * 0.075
            for _ in range(60):
                p = p - way * np.minimum(self.field(p) * 0.7, ((p - centre) * way).sum(1) - 0.004)[:, None]
            if not rings and not only:                              # (the cuff's edge, turned in to the arm)
                rings.append(centre + (p - centre) * 0.80 - self.back * 0.002)
            rings.append(p)
        return rings


# Where the rings of the hand's skin go: -1 the cuff's end, 0 the wrist, 1 the knuckles, over 1 the fingers' roots.
HAND_RINGS = [-1.0, -0.45, 0.02, 0.30, 0.50, 0.66, 0.74, 0.90, 1.02, 1.11]
HAND_RINGS_FINE = [-1.0, -0.72, -0.45, -0.20, 0.02, 0.16, 0.30, 0.40, 0.50, 0.58, 0.66, 0.74, 0.82, 0.90, 0.96, 1.02, 1.07, 1.12]
HAND_RINGS_PACK = [-1.0, -0.20, 0.55, 1.06]
STRIPES = [(-1.1, -0.45, "sock_stripe"), (0.50, 0.66, "sock_stripe"), (0.66, 0.74, "socks")]


def hand(m, side, stem, back, wide, detail, grip):
    """A gloved hand holding `grip` (`side` +1 the right): a cycling mitt, its fingers cut off short of the middle joint and
    the rest of each bare. `back`: from the wrist up the forearm, `wide` across it (the right hand's)."""
    def on(p):
        return here(stem + Vector(((BAR_X + p[0]) * side, p[1], p[2])))

    if not detail["extras"]:
        return mitt(m, on, back, wide, detail, grip)
    _, fingers, thumb = grip
    key = (*(round(c, 5) for c in (*back, *wide)), str(grip))
    fine = detail["arm"] > 8
    if (key, fine) not in GLOVES:
        GLOVES[key, fine] = Palm(back, wide, grip).rings(HAND_RINGS_FINE if fine else HAND_RINGS, fine)
    rings = GLOVES[key, fine]
    marks = [-1.01] + (HAND_RINGS_FINE if fine else HAND_RINGS)
    backs = range(0, 14 if fine else 7)                             # the corners over the back of the hand

    def paint(i, j):
        at = (marks[i] + marks[i + 1]) / 2
        if at < -0.45 and j in (range(5, 9) if fine else (3,)):
            return "socks"                                          # the tab that pulls it on
        return next((p for a, b, p in STRIPES if a < at < b and (at < 0 or j in backs or j == len(rings[0]) - 1)), "glove")

    loft(m, [[on(p) for p in ring] for ring in rings], paint, caps=(False, True))
    # The fingers: gloved to the hem, then bare, a little slimmer: narrower between the joints, a pad at the tip, a nail close to.
    sides = detail["finger"]
    for (joints, r), hem, first in [(f, FINGER_HEM, 0) for f in fingers] + [(thumb, THUMB_HEM, 1)]:
        joints = [Vector(j) for j in joints]
        fuller = 1 + 2 / sides ** 2                                 # (flats lie inside the circle)
        thick = [t * fuller for t in r]
        path, half, paints = [], [], []

        def ring(p, h, name):
            path.append(p)
            half.append(h)
            paints.append(name)

        if first:                                                   # the thumb's own root, out of the palm
            ring(joints[0].lerp(joints[1], 0.35), thick[0] + CLOTH, "glove")
            ring(joints[1], thick[1] + CLOTH, "glove")
        else:
            ring(joints[0], thick[0] - 0.0004, "glove")
        a, b = joints[first], joints[first + 1]
        cut = a.lerp(b, hem)
        slim = thick[first] + (thick[first + 1] - thick[first]) * hem
        if fine:
            ring(a.lerp(b, hem * 0.5), thick[first] * 0.4 + slim * 0.6 + CLOTH, "glove")
        if not detail["hem"]:                                       # (a whole glove has no hem)
            thick = [t + CLOTH for t in thick]
        else:
            ring(cut, slim + CLOTH + 0.0004, "glove")
            ring(cut + (b - a).normalized() * 0.0006, slim * 0.97, "skin")
        for k in range(first + 1, 3):
            a, b, c = joints[k - 1:k + 2]
            before, after = b + (a - b).normalized() * 0.0055, b + (c - b).normalized() * 0.0055
            bend = b * 0.5 + (before + after) * 0.25
            if fine:
                ring(before, thick[k], "skin")
                ring(bend, thick[k] * 1.04, "skin")
                ring(after, thick[k] * 0.98, "skin")
                ring(b.lerp(c, 0.55), (thick[k] + thick[k + 1]) * 0.475, "skin")
            elif k == 1 or first:
                ring(before, thick[k] * 1.01, "skin")
                ring(after, thick[k], "skin")
            else:
                ring(bend, thick[k] * 1.01, "skin")
        end = (joints[3] - joints[2]).normalized()
        nail = len(path)
        for out, k in (((-0.3, 1.0), (0.40, 0.90), (0.75, 0.66), (0.97, 0.30)) if fine else ((0, 0.98), (0.62, 0.74), (0.96, 0.30))):
            ring(joints[3] + end * thick[3] * out, thick[3] * k, "skin")
        hinge = (joints[2] - joints[1]).cross(joints[3] - joints[2])
        hinge = (hinge if hinge.length > 1e-6 else (joints[1] - joints[0]).cross(joints[2] - joints[1])).normalized()
        loops = []
        for k, p in enumerate(path):
            way = (path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]).normalized()
            over = (hinge - way * hinge.dot(way)).normalized()
            pad = over.cross(way)
            loop = [p + over * half[k] * math.cos(a) + pad * half[k] * (0.98 if math.sin(a) > 0 else 0.92) * math.sin(a)
                    for a in (2 * math.pi * (j + 0.5) / sides for j in range(sides))]
            loops.append([on(q) for q in (pressed(loop, grip) if k > 0 else loop)])
        loft(m, loops, lambda i, j: "lip" if fine and i in (nail, nail + 1) and 225 < 360 * (j + 1) / sides < 315 else paints[i], caps=(False, True))


def mitt(m, on, back, wide, detail, grip):
    """The pack's hand, in few triangles: the palm, two fingers together over the lever, two under the hood, and the thumb."""
    _, fingers, thumb = grip
    plain = not detail["hem"]                                       # (nothing of another colour at the wrist: a ring and a side fewer)
    key = (*(round(c, 5) for c in (*back, *wide)), str(grip), "pack", plain)
    if key not in GLOVES:
        GLOVES[key] = Palm(back, wide, grip).rings(HAND_RINGS_PACK[::2] + HAND_RINGS_PACK[3:] if plain else HAND_RINGS_PACK, only=(0, 6, 8, 11) if plain else (0, 3, 6, 8, 11))
    loft(m, [[on(p) for p in ring] for ring in GLOVES[key]], lambda i, j: "glove" if i or plain else "sock_stripe", caps=(False, False))
    bm, faces = m.bm, []
    for (one, r), (two, s) in (fingers[:2], fingers[2:]):           # each pair square to the middle joints, then a wedge
        one, two, rings = [Vector(p) for p in one], [Vector(p) for p in two], []
        for k in (0, 1):
            a, b = (p[0].lerp(p[1], 0.85 * k) for p in (one, two))
            side = (a - b).normalized()
            way = (one[k + 1] - one[max(k - 1, 0)] + two[k + 1] - two[max(k - 1, 0)]).normalized()
            top = side.cross(way).normalized()
            if not k:                                               # (from inside the palm)
                a, b = a - way * 0.012, b - way * 0.012
            u, v = (r[k], s[k]) if k else (r[k] * 0.72, s[k] * 0.72)
            rings.append([bm.verts.new(on(p)) for p in (a + (side + top) * u, a + (side - top) * u, b - (side + top) * v, b - (side - top) * v)])
        root, bend = rings
        ends = [bm.verts.new(on(p[3] + (p[3] - p[2]).normalized() * q[3])) for p, q in ((one, r), (two, s))]
        for ring, paint in [([root[j], root[(j + 1) % 4], bend[(j + 1) % 4], bend[j]], "glove") for j in range(4)] + [
                (q, "skin") for q in ([bend[0], bend[1], ends[0]], [bend[1], bend[2], ends[1], ends[0]], [bend[2], bend[3], ends[1]], [bend[3], bend[0], ends[0], ends[1]])]:
            faces.append(bm.faces.new(ring))
            faces[-1].material_index = m.index[paint]
    # The thumb, a wedge out of the palm along the hood.
    (root, knuckle, joint, tip), r = thumb
    root, tip = Vector(root).lerp(Vector(knuckle), 0.6), Vector(joint).lerp(Vector(tip), 0.5)
    across = (tip - root).orthogonal().normalized()
    over = across.cross((tip - root).normalized())
    foot = [bm.verts.new(on(root + (across * math.cos(a) + over * math.sin(a)) * r[1] * 1.5)) for a in (0, 2 * math.pi / 3, 4 * math.pi / 3)]
    end = bm.verts.new(on(tip + (tip - root).normalized() * r[3]))
    for j in range(3):
        faces.append(bm.faces.new([foot[j], foot[(j + 1) % 3], end]))
        faces[-1].material_index = m.index["glove"]
    bmesh.ops.recalc_face_normals(bm, faces=faces)


def pressed(points, grip):
    """Points of a fingertip that lie in what it holds, moved out to where the flesh gives to."""
    p = np.array([tuple(q) for q in points])
    for _ in range(3):
        deep = np.minimum(held(p, grip) + SINK * 0.5, 0)
        if not deep.any():
            break
        slope = np.stack([(held(p + h, grip) - held(p - h, grip)) / 0.0004 for h in np.eye(3) * 0.0002], axis=-1)
        p = p - deep[:, None] * slope / np.maximum((slope ** 2).sum(-1), 0.25)[:, None]
    return [Vector(q) for q in p]


GLOVES = {}                                                         # the hands made so far, by arm, grip and detail


def open_rim(bm):
    """The points round the lowest open edge of a mesh (a head's cut neck), in order round it."""
    after = {}
    for e in bm.edges:
        if len(e.link_faces) == 1:
            a, b = e.verts
            after.setdefault(a, []).append(b)
            after.setdefault(b, []).append(a)
    loops, seen = [], set()
    for first in after:
        if first in seen:
            continue
        loop, previous, v = [first], None, first
        seen.add(first)
        while True:
            onward = [w for w in after[v] if w is not previous and w not in seen]
            if not onward:
                break
            previous, v = v, onward[0]
            loop.append(v)
            seen.add(v)
        loops.append(loop)
    return min(loops, key=lambda loop: sum(v.co.z for v in loop) / len(loop)) if loops else None


def contour(bm, inside):
    """Cuts a mesh's faces along the edge of the region where `inside(point)` holds, so a paint can end there."""
    was = {v: bool(inside(v.co)) for v in bm.verts}
    new = set()
    for e in [e for e in bm.edges if was[e.verts[0]] != was[e.verts[1]]]:
        a, b = e.verts
        lo, hi = 0.0, 1.0
        for _ in range(12):
            t = (lo + hi) / 2
            lo, hi = (t, hi) if bool(inside(a.co.lerp(b.co, t))) == was[a] else (lo, t)
        # Close to a corner, the corner itself moves onto the line.
        t = (lo + hi) / 2
        if t * e.calc_length() < 0.0012 and a not in new:
            a.co = a.co.lerp(b.co, t)
            new.add(a)
        elif (1 - t) * e.calc_length() < 0.0012 and b not in new:
            b.co = a.co.lerp(b.co, t)
            new.add(b)
        elif a not in new and b not in new:
            new.add(bmesh.utils.edge_split(e, a, t)[1])
    for f in bm.faces[:]:
        on = [v for v in f.verts if v in new]
        if len(on) == 2 and not any(set(e.verts) == set(on) for e in f.edges):
            bmesh.utils.face_split(f, on[0], on[1])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.normal_update()


def ribbon(m, points, outward, width, paint):
    """A narrow strip `width` wide along `points`, lying on a surface whose outward way at each point is
    `outward[k]`: a seam, a piping, a lit line on a suit. Faces look outward."""
    edges = []
    for k, p in enumerate(points):
        along = points[min(k + 1, len(points) - 1)] - points[max(k - 1, 0)]
        across = along.cross(outward[k]).normalized() * (width / 2)
        edges.append((m.bm.verts.new(p - across), m.bm.verts.new(p + across)))
    for (a0, a1), (b0, b1) in zip(edges, edges[1:]):
        m.bm.faces.new([a0, a1, b1, b0]).material_index = m.index[paint]


def move(m, before, matrix):
    """Moves everything modelled since `before` (the set of the model's points at the time)."""
    for v in m.bm.verts:
        if v not in before:
            v.co = matrix @ v.co


MOUTH = dict(mouth=0.0458, chin=[0.0, 0.1115, 0.0191])   # the line between his lips and the middle of his chin, measured on the profile
LIPS = (0.0095, 0.0098, 0.0265)        # how far the lips reach below and above the line between them, and half the mouth's width, on the head as it comes


# MARK: The helmets

class Fit:
    """What a helmet is fitted to: the head's surface (None in the distance), how the head is tipped onto the neck,
    and the point it's tipped about (the middle of the skull)."""

    def __init__(self, surface, tipped, centre):
        self.surface, self.tipped, self.centre = surface, tipped, centre


# The skull the helmets are shaped round: the near rider's (heads.py's male head), upright with its chin at the origin.
# Every level's helmet is this same shape, stood on that level's skull by its middle, so it doesn't change as you near.
SKULL_MIDDLE, SKULL_EYE = 0.0101, 0.118

# The helmets a rider can wear (RiderModel puts on one, by the rider: HelmetShape), each generic. The first is what's
# shown where only one can be. Lengths in metres.
#   wide, front, back, top   from the skull's middle to the shell: to either side, ahead, behind, and its crown's height
#   rim                      the lower edge's height at the forehead, over the ears and at the nape
#   side, tail               how full the shell is: at the sides and front, and behind (smaller: fuller)
#   narrow, peak             how much it draws in towards the back, and where its crown is (ahead of the middle)
#   spread                   how the vents and stripes run: 0.5 as a globe's meridians, drawn together at brow and nape; less, straighter
#   vents                    (meridian, from, to, half width): slots along the airflow. A meridian runs from the brow (1)
#                            over the head to the nape (-1); 0 is the middle one, 1 the rim over an ear
#   far                      the same for the pack's, painted on: fewer and bolder
#   form                     (meridian, from, to, half width, height): long low ridges and (below 0) channels in the shell
#   stripes                  the same as a vent's, painted: the kit's second colour. In the pack, `far_stripes`
HELMETS = {
    # Road: deep intakes over the brow between raised ribs, exhausts behind, and a pair of stripes over the crown.
    "road": dict(wide=0.097, front=0.119, back=0.128, top=0.2435, rim=(0.157, 0.143, 0.114), side=0.60, tail=0.66, narrow=0.10, peak=-0.010, spread=0.36,
                 vents=[(0, 0.30, 0.90, 0.105), (0.32, 0.20, 0.90, 0.100), (0.62, 0.10, 0.80, 0.085), (0.86, -0.30, 0.42, 0.045),
                        (0, -0.90, -0.30, 0.095), (0.30, -0.90, -0.24, 0.100), (0.60, -0.84, -0.26, 0.085)],
                 far=[(0, 0.32, 0.88, 0.085), (0.42, 0.14, 0.86, 0.105), (0.34, -0.88, -0.24, 0.125)],
                 form=[(0.16, -0.9, 0.95, 0.07, 0.0040), (0.47, -0.9, 0.95, 0.07, 0.0040)],
                 stripes=[(0.475, -0.93, 0.955, 0.048)], far_stripes=[]),
    # Aero: closed, short and low, in two tones: a raised upper shell that steps down to a lower half in the kit's second colour,
    # a wide intake across the brow, a slot down each side, and the air let out behind either side of a spine.
    "aero": dict(wide=0.0955, front=0.118, back=0.134, top=0.2385, rim=(0.156, 0.137, 0.112), side=0.58, tail=0.58, narrow=0.17, peak=-0.012, spread=0.40,
                 vents=[(0, 0.790, 0.905, 0.560), (0.50, 0.28, 0.70, 0.070), (0.19, -0.93, -0.50, 0.100), (0.52, -0.90, -0.40, 0.085)],
                 far=[(0, 0.78, 0.92, 0.46), (0.30, -0.90, -0.46, 0.13)],
                 form=[(0, -0.97, 0.60, 0.11, 0.0050), (0.42, -0.92, 0.92, 0.32, 0.0065), (0.27, -0.60, 0.70, 0.07, -0.0050)],
                 stripes=[(0.86, -0.98, 0.98, 0.120)], far_stripes=[(0.86, -0.88, 0.88, 0.12)]),
    # Climbing: light, short and mostly holes between slim ribs, front to back.
    "climb": dict(wide=0.096, front=0.117, back=0.122, top=0.2445, rim=(0.160, 0.149, 0.124), side=0.60, tail=0.68, narrow=0.08, peak=-0.004, spread=0.34,
                  vents=[(0, 0.08, 0.91, 0.080), (0.27, 0.10, 0.91, 0.086), (0.53, 0.08, 0.86, 0.082), (0.79, 0.02, 0.62, 0.058),
                         (0, -0.91, -0.08, 0.080), (0.27, -0.91, -0.06, 0.086), (0.53, -0.88, -0.08, 0.082), (0.79, -0.70, -0.14, 0.056)],
                  far=[(0, 0.12, 0.88, 0.085), (0.38, 0.12, 0.87, 0.10), (0.20, -0.88, -0.14, 0.10)],
                  form=[(0.135, -0.9, 0.95, 0.07, 0.0022), (0.40, -0.9, 0.95, 0.07, 0.0022)],
                  stripes=[(0.905, -0.93, 0.93, 0.030)], far_stripes=[]),
    # Round, and from another decade: a deep plain shell, short slots, two broad stripes over the top, and a cap worn under it.
    "round": dict(wide=0.100, front=0.120, back=0.124, top=0.2440, rim=(0.157, 0.132, 0.096), side=0.50, tail=0.48, narrow=0.02, peak=-0.004, spread=0.42,
                  vents=[(0.52, 0.48, 0.80, 0.075), (0.79, 0.12, 0.50, 0.052), (0.56, -0.20, 0.18, 0.068), (0.80, -0.56, -0.16, 0.052), (0.54, -0.84, -0.50, 0.080)],
                  far=[(0.54, 0.42, 0.76, 0.09), (0.56, -0.82, -0.44, 0.10)],
                  form=[(0.67, -0.9, 0.9, 0.05, 0.0030)],
                  stripes=[(0.27, -0.95, 0.95, 0.105)], far_stripes=[(0, -0.93, 0.93, 0.20)], cap=True),
}


def helmet_shell(k):
    """A helmet's outside: a function of a place in a disc (x to the right, y forward; the rim at 1, the crown at 0)."""
    front, ear, nape = k["rim"]

    def at(x, y):
        rho = math.hypot(x, y)
        c, sn = (x / rho, y / rho) if rho > 1e-9 else (0.0, 1.0)
        r = math.radians(90 * (1 - min(rho, 1) ** 1.5))
        ahead = sn > 0
        out = math.cos(r) ** (k["side"] if ahead else k["side"] + (k["tail"] - k["side"]) * sn * sn)
        # (Fullest a little above the rim, where it turns in under itself.)
        out *= 1 + 0.045 * math.sin(math.pi * min(math.sin(r) / 0.6, 1)) * (1 - 0.6 * max(-sn, 0))
        across = c * (1 - k["narrow"] * max(-sn, 0) ** 1.6)
        rim = ear + ((front - ear) * sn ** 2 if ahead else (nape - ear) * (-sn) ** 1.7)
        up = math.sin(r)
        p = Vector((k["wide"] * out * across, SKULL_MIDDLE + k["peak"] * up + (k["front"] if ahead else k["back"]) * out * sn,
                    rim + (k["top"] - rim) * up))
        lift, wide = 0.0, math.sqrt(max(1 - y * y, 1e-6))
        for mid, lo, hi, half, high in k["form"]:
            ease = max(0.0, min((y - lo) / 0.25, (hi - y) / 0.25, 1.0))
            d = (abs(x) / wide - mid) / half
            lift += high * ease * ease * (3 - 2 * ease) * math.exp(-d * d * d * d)
        return p + (p - Vector((0, SKULL_MIDDLE, 0.15))).normalized() * lift
    return at


def helmet(m, detail, kind, lit=False, place=True):
    """One helmet, on the head `head` modelled last (`m.fit`): a shell cut by vents that run with the airflow, each sunk
    into dark foam, and the foam's rounded lower edge turned in to the head."""
    fit, start = m.fit, set(m.bm.verts)
    fine, distant = detail["extras"], detail["face"] is None
    k = HELMETS[kind] if fine else dict(HELMETS[kind], form=[])      # (too few faces there for ridges)
    best = detail["helmet"] > 40
    shell = helmet_shell(k)
    around = 64 if best else 28 if fine else 8 if distant else 12
    rings = [1, 0.94, 0.87, 0.80, 0.72, 0.64, 0.56, 0.48, 0.40, 0.31, 0.21, 0.11, 0] if best else [1, 0.90, 0.74, 0.56, 0.38, 0.19, 0] if fine else [1, 0.62, 0.25]
    holes = [] if distant else k["vents"] if fine else k["far"]
    bands = [] if distant or lit else k["stripes"] if fine else k["far_stripes"]
    along = 9 if best else (4 if len(holes) > 8 else 5) if fine else 2

    # Half of it, flat in its disc, x to the right: the rim, the vents' outlines, and points between.
    points, edges, outlines, stripes = [], [], [], []
    draw = lambda t: max(1 - t * t, 0) ** k["spread"]               # how far apart the meridians are, `t` along them

    def add(x, y):
        points.append(Vector((x, y)))
        return len(points) - 1

    for mid, lo, hi, half in holes:
        if not fine:
            # Few corners, drawn in a little towards the back.
            at = (lo + hi) / 2
            loop = [(max(x, 0) * draw(t), t) for x, t in ((mid + half, hi), (mid + half, at), (mid + half * 0.6, lo), (mid - half * 0.6, lo), (mid - half, at), (mid - half, hi)) if t != at or hi - lo > 0.6]
            ids = [add(*p) for p in loop]
            edges += list(zip(ids, ids[1:] + ids[:1]))
            outlines.append([points[i].copy() for i in ids])
            continue
        # Rounded ahead, drawn out to a point behind, as the air leaves it.
        ts = [0.5 - 0.5 * math.cos(math.pi * i / along) for i in range(along + 1)]
        sides = []
        for way in (1, -1):
            if mid == 0 and way < 0:
                continue
            side = []
            for u in ts:
                t = lo + (hi - lo) * u
                w = half * min(1.0, (4 * u * (1 - u)) ** 0.42) * (0.80 + 0.30 * u)
                p = mid + way * (w if 0 < u < 1 else 0)
                side.append((p * (draw(t) if mid < 0.7 else math.sqrt(max(1 - t * t, 0))), t))
            sides.append(side)
        if len(sides) == 1:
            # (One down the middle ends blunt: its two halves would pinch each other shut at a point.)
            (_, a), (_, b) = sides[0][0], sides[0][-1]
            sides[0] = [(0, a), (sides[0][1][0] * 0.55, a)] + sides[0][1:-1] + [(sides[0][-2][0] * 0.55, b), (0, b)]
        loop = sides[0] + (sides[1][-2:0:-1] if len(sides) > 1 else [])
        ids = [add(*p) for p in loop]
        edges += [(a, b) for a, b in zip(ids, ids[1:])] + ([(ids[-1], ids[0])] if len(sides) > 1 else [])
        outlines.append([points[i].copy() for i in ids])
    for mid, lo, hi, half in bands:
        count = 14 if best else 6 if fine else 4 if mid == 0 else 2
        ts = [lo + (hi - lo) * i / count for i in range(count + 1)]
        lay = lambda x, t: (max(x, 0) * (draw(t) if mid < 0.7 else math.sqrt(max(1 - t * t, 0))), t)
        loop = [lay(mid + half, t) for t in ts] + [lay(mid - half, t) for t in reversed(ts)]
        ids = [add(*p) for p in loop]
        edges += list(zip(ids, ids[1:] + ids[:1]))
        stripes.append([points[i].copy() for i in ids])

    def clear(p, gap):
        for loop in outlines + stripes:
            for a, b in zip(loop, loop[1:] + loop[:1]):
                d = b - a
                u = max(0.0, min(1.0, (p - a).dot(d) / max(d.length_squared, 1e-12)))
                if (p - a - d * u).length < gap:
                    return False
        return True

    def within(p, loops=outlines):
        for n, loop in enumerate(loops):
            hit = False
            for a, b in zip(loop, loop[1:] + loop[:1]):
                if (a.y > p.y) != (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x:
                    hit = not hit
            if hit:
                return n
        return None

    gap = 0.030 if best else 0.060 if fine else 0.09
    for i, rho in enumerate(rings):
        count = around // 2 if i == 0 else max(2 if fine else 3, round(around / 2 * max(rho, 0.12)))
        if rho == 0:
            add(0, 0) if clear(Vector((0, 0)), gap) and within(Vector((1e-4, 0))) is None else None
            continue
        for j in range(count + 1):
            a = math.pi * (j / count - 0.5)
            p = Vector((0.0 if j in (0, count) else rho * math.cos(a), rho * math.sin(a)))
            if i == 0 or (clear(p, gap) and within(p + Vector((1e-4, 0))) is None):
                add(*p)
    if not distant:
        # The middle line's own points, however near a stripe or a vent runs: without them its two halves meet in a straight cut.
        for t in [i / (12 if best else 6 if fine else 2) for i in range(-11 if best else -5 if fine else -1, 12 if best else 6 if fine else 2)]:
            p = Vector((0, t))
            if clear(p, 0.012) and within(p + Vector((1e-4, 0))) is None and all((p - q).length > 0.03 for q in points):
                add(*p)
    if fine:
        # Points along the sides of the shell's ridges and channels, which the rings alone would blunt.
        for mid, lo, hi, half, _ in k["form"]:
            for at in ({mid + half * 0.7, mid + half * 1.35} | ({mid - half * 0.7, mid - half * 1.35} if mid else set())) if best else {mid}:
                count = 9 if best else 4
                for i in range(count):
                    t = lo + (hi - lo) * i / (count - 1)
                    p = Vector((max(at, 0) * math.sqrt(1 - t * t), t))
                    if clear(p, gap) and within(p + Vector((1e-4, 0))) is None and all((p - q).length > gap * 0.8 for q in points):
                        add(*p)
    flat, _, faces, *_ = delaunay_2d_cdt(points, edges, [], 0, 1e-6)

    # Stand it up, right and left alike.
    def normal(p):
        e = 1e-3
        q = Vector((p.x, p.y)) * min(1.0, 0.995 / max(p.length, 1e-9))
        a, b = shell(q.x + e, q.y) - shell(q.x - e, q.y), shell(q.x, q.y + e) - shell(q.x, q.y - e)
        return a.cross(b).normalized()

    depth = 0.006 if lit else 0.011 if best else 0.010
    made, sunk, middle = {}, {}, Vector((0, SKULL_MIDDLE, 0.15))

    def vert(store, i, side, down):
        p = flat[i]
        key = (i, 1 if p.x < 1e-6 else side)
        if key not in store:
            n = normal(p)
            if down:
                # (The floor's smaller than the opening: its walls lean in, so they show from anywhere.)
                mid = middles[i]
                p = Vector((p.x + (mid.x - p.x) * 0.28 if mid.x > 1e-6 else p.x * 0.76, p.y + (mid.y - p.y) * 0.12))
            q = shell(p.x, p.y) - n * down
            store[key] = m.bm.verts.new((q.x * side if p.x >= 1e-6 else 0.0, q.y, q.z))
        return store[key]

    def face(vs, paint, out):
        if len(set(vs)) < 3:
            return None
        f = m.bm.faces.new(vs)
        f.material_index = m.index[paint]
        f.normal_update()
        if f.normal.dot(out) < 0:
            f.normal_flip()
        return f

    hole = [within(sum((flat[i] for i in f), Vector((0, 0))) / 3) for f in faces]
    striped = [within(sum((flat[i] for i in f), Vector((0, 0))) / 3, stripes) is not None for f in faces]
    middles, ahead = {}, {}
    for n, f in enumerate(faces):
        if hole[n] is not None:
            loop = outlines[hole[n]]
            whole = all(q.x > 1e-6 for q in loop)
            for i in f:
                # (Of the points level with it: a long vent's floor is narrower all along it, not drawn to its middle.)
                level = [q.x for q in loop if abs(q.y - flat[i].y) < 0.10] if whole else [0.0]
                low, high = min(q.y for q in loop), max(q.y for q in loop)
                ahead[i] = (flat[i].y - low) / (high - low)
                middles[i] = Vector((sum(level) / len(level), sum(q.y for q in loop) / len(loop)))
    walls, owners = [], {}
    for n, f in enumerate(faces):
        for a, b in zip(f, list(f[1:]) + [f[0]]):
            owners.setdefault((min(a, b), max(a, b)), []).append(n)
    rolled = 0.0016 if best else 0
    for side in (1, -1):
        for n, f in enumerate(faces):
            centre = sum((flat[i] for i in f), Vector((0, 0))) / 3
            out = normal(centre)
            out.x *= side
            if hole[n] is None or not fine:
                face([vert(made, i, side, 0) for i in f], "vent" if hole[n] is not None else "helmet_stripe" if striped[n] else "helmet", out)
            else:
                face([vert(sunk, i, side, depth) for i in f], "eps", out)
        if not fine:
            continue
        for (a, b), users in owners.items():
            if len(users) != 2 or (hole[users[0]] is None) == (hole[users[1]] is None):
                continue
            # The foam's side where a vent ends, looking into the vent.
            inner = users[0] if hole[users[0]] is not None else users[1]
            c, e = sum((flat[i] for i in faces[inner]), Vector((0, 0))) / 3, (flat[a] + flat[b]) / 2
            look = shell(c.x, c.y) - shell(e.x, e.y)
            look.x *= side
            top, low = [vert(made, i, side, 0) for i in (a, b)], [vert(sunk, i, side, depth) for i in (b, a)]
            walls.append(face(top + low, "helmet", look))
    if rolled:
        # The shell's skin rolls over each vent's edge (but the one down the middle's: its halves, rolled, would cross).
        middle_out = max([0] + [half * 1.12 * k["wide"] for mid, _, _, half in holes if mid == 0])
        skin, inside = m.index["helmet"], {f for f in walls if f}
        rims = [e for e in m.bm.edges if len(e.link_faces) == 2 and e.verts[0] not in start and max(abs(v.co.x) for v in e.verts) > middle_out
                and sum(f in inside for f in e.link_faces) == 1 and all(f.material_index != m.index["eps"] for f in e.link_faces)]
        was = set(m.bm.faces)
        bmesh.ops.bevel(m.bm, geom=rims, offset=rolled, segments=1, affect='EDGES', profile=0.5, material=skin, clamp_overlap=True)

    # The lower edge: the foam below the shell, rounded under and in to the head.
    rim = []
    for j in range(around):
        a = 2 * math.pi * j / around
        rim.append((math.cos(a), math.sin(a)))
    edge = "rim_light" if lit else "eps"
    rows = [[shell(x, y) for x, y in rim]]
    steps = [(0.0010, 0.005), (0.0055, 0.0085), (0.0120, 0.0075)] if best else [(0.0020, 0.0065), (0.0090, 0.0080)] if fine else [(0.004, 0.009 if distant else 0.007)]
    for inward, down in steps:
        row = []
        for (x, y), p in zip(rim, rows[0]):
            toward = Vector((p.x, p.y - SKULL_MIDDLE, 0)).normalized()
            row.append(p - toward * inward - Vector((0, 0, down)))
        rows.append(row)
    if not distant:
        # In to the head itself, so nothing shows between.
        shift = fit.centre - Vector((0, SKULL_MIDDLE, 0.125))
        row = []
        for p in rows[-1]:
            q = p + shift
            head_at = fit.surface.around(q.z + 0.003, math.degrees(math.atan2(q.y, q.x)), out=-0.002) - shift
            row.append(Vector((head_at.x, head_at.y, p.z + 0.003)))
        rows.append(row)
    else:
        rows.append([Vector((p.x * 0.55, SKULL_MIDDLE + (p.y - SKULL_MIDDLE) * 0.55, p.z + 0.01)) for p in rows[0]])
    welded = {tuple(round(c, 6) for c in v.co): v for v in m.bm.verts if v not in start}
    verts = [[welded.get(tuple(round(c, 6) for c in p)) or m.bm.verts.new(p) for p in rows[0]]]
    verts += [[m.bm.verts.new(p) for p in row] for row in rows[1:]]
    for r, (upper, lower) in enumerate(zip(verts, verts[1:])):
        for j in range(around):
            n = (j + 1) % around
            quad = [upper[j], upper[n], lower[n], lower[j]]
            at = sum((v.co for v in quad), Vector()) / 4
            out = Vector((at.x, at.y - SKULL_MIDDLE, 0)).normalized()
            face(quad, edge if r == 0 or not lit else "eps", out - Vector((0, 0, 0.2)) if r == 0 else out * 0.1 - Vector((0, 0, 1)))

    if k.get("cap") and fine and not lit:
        # The cap under it: its peak, out from beneath the brow, turned down at the sides.
        rows, cols = (0.0, 0.45, 1.0) if best else (0.0, 1.0), 14 if best else 8
        made = []
        for i in range(cols + 1):
            a = math.radians(90 + 42 * (1 - 2 * i / cols))
            p, off = shell(math.cos(a), math.sin(a)), (2 * i / cols - 1) ** 2
            reach = 0.034 * math.sqrt(max(1 - off ** 1.6, 0))
            made.append([m.bm.verts.new((p.x * 0.90, p.y - 0.014 + (reach + 0.010) * u, p.z - 0.004 - 0.006 * off - 0.012 * u + 0.006 * u * u)) for u in rows])
        for u, v in zip(made, made[1:]):
            for j in range(len(rows) - 1):
                face([u[j], u[j + 1], v[j + 1], v[j]], "helmet_stripe", Vector((0, 0.3, 1)))

    shift = Matrix.Translation(fit.centre - Vector((0, SKULL_MIDDLE, 0.125)))
    move(m, start, fit.tipped @ shift if place else shift)
    if fine and not lit:
        # Where the vents' floors are, darkest under the edge the air comes in by (`tints`).
        m.sunk = getattr(m, "sunk", {})
        m.sunk["helmet_" + kind] = {tuple(round(c, 4) for c in v.co): ahead[i] for (i, _), v in sunk.items()}
    if not distant and not lit:
        # The shell as finely made as it can be, to shade it by (`polish`).
        whole, sheet = bmesh.new(), []
        ideal = helmet_shell(HELMETS[kind])
        for i in range(27):
            rho = 1 - i / 27
            sheet.append([whole.verts.new(ideal(rho * math.cos(math.pi * j / 48), rho * math.sin(math.pi * j / 48))) for j in range(96)])
        for u, v in zip(sheet, sheet[1:]):
            for j in range(96):
                whole.faces.new([u[j], u[(j + 1) % 96], v[(j + 1) % 96], v[j]])
        whole.faces.new(sheet[-1])
        m.shell = heads.Smooth(whole, fit.tipped @ shift)
        whole.free()


def polish(m, part):
    """Shades a helmet as smoothly as the shell it was cut from (`m.shell`), whatever its few faces make of it."""
    mesh = m.parts[part].data
    if getattr(m, "shell", None) is None:
        return
    slots = {k for k, mat in enumerate(mesh.materials) if mat.name.split(".")[0] in ("helmet", "helmet_stripe")}
    ways = [corner.vector.copy() for corner in mesh.corner_normals]
    for poly in mesh.polygons:
        if poly.material_index in slots:
            for i, k in zip(poly.vertices, poly.loop_indices):
                way, far = m.shell.way(mesh.vertices[i].co)
                if way.dot(poly.normal) < 0:
                    way = -way
                if far < 0.004 and way.dot(poly.normal) > 0.80:
                    ways[k] = way
    mesh.normals_split_custom_set(ways)
    m.shell = None


def straps(m, surface, detail, lit=False):
    """The webbing: from the shell down in front of each ear and behind it to a divider under the lobe, on along the jaw to
    a buckle under the chin, lying on the skin all the way; and the cradle that holds the back of the head, with its dial."""
    best = detail["helmet"] > 40
    lift, half = (0.0016, 0.0026) if best else (0.0026, 0.0032)

    def on_skin(p, out):
        hit, n, _, _ = surface.tree.find_nearest(p)
        return hit + n * out, n

    def web(path, steps, width=half, out=0.0, paint="strap"):
        # Through the path's points in a smooth line, laid on the skin, its edges on the skin too.
        line = curve([Vector(p) for p in path], steps)
        for _ in range(2):
            line = [on_skin(p, lift + out)[0] for p in line]
        rows = []
        for i, p in enumerate(line):
            ahead = (line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]).normalized()
            n = on_skin(p, lift + out)[1]
            across = ahead.cross(n).normalized() * width
            rows.append([on_skin(p - across, lift + out)[0], on_skin(p + across, lift + out)[0], n])
        made = [[m.bm.verts.new(a), m.bm.verts.new(b)] for a, b, _ in rows]
        for (a, b, n), (c, d), (e, f) in zip(rows, made, made[1:]):
            q = m.bm.faces.new([c, d, f, e])
            q.material_index = m.index[paint]
            q.normal_update()
            if q.normal.dot(n) < 0:
                q.normal_flip()

    steps = 4 if best else 2
    for side in (1, -1):
        fork = (0.073 * side, 0.006, 0.054)
        web([(0.078 * side, 0.047, 0.158), (0.0785 * side, 0.044, 0.125), (0.073 * side, 0.034, 0.088), fork], steps)
        web([(0.078 * side, -0.038, 0.150), (0.074 * side, -0.040, 0.115), (0.070 * side, -0.026, 0.078), fork], steps)
        web([fork, (0.066 * side, 0.030, 0.026), (0.046 * side, 0.060, 0.006), (0.020 * side, 0.080, -0.002), (0.0, 0.083, -0.002)], steps)
        # The divider the two straps meet in.
        at, n = on_skin(Vector(fork), lift + 0.0015)
        slab(m, at, n, Vector((0, 0, 1)), 0.0052, 0.0038, 0.0012, "eps")
    at, n = on_skin(Vector((0.012, 0.083, -0.004)), lift + 0.002)
    slab(m, at, n, Vector((1, 0, 0)), 0.0085, 0.0040, 0.0018, "eps")
    # The cradle that holds the back of the head, from the shell behind each ear down to its dial at the nape: in the kit's
    # second colour, for whoever's behind.
    turn = [205 + 130 * i / (14 if best else 8) for i in range(15 if best else 9)]
    web([surface.around(0.112 - 0.022 * math.sin(math.radians((a - 205) / 130 * 180)), a) for a in turn], 1, width=0.0042, out=0.0010 if best else 0.0025, paint="helmet_stripe")
    at, n = on_skin(Vector((0, -0.09, 0.088)), lift + 0.0055)
    slab(m, at, n, Vector((1, 0, 0)), 0.014, 0.0095, 0.0045, "eps")


def slab(m, at, n, along, half_long, half_wide, half_thick, paint):
    """A small moulding lying on a surface that faces `n` at `at`: a flat box with its outer edges sloped."""
    n = n.normalized()
    u = (along - n * along.dot(n)).normalized()
    v = n.cross(u)
    low = [m.bm.verts.new(at + u * half_long * a + v * half_wide * b - n * half_thick) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    top = [m.bm.verts.new(at + u * half_long * 0.78 * a + v * half_wide * 0.72 * b + n * half_thick) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    faces = [m.bm.faces.new(top)] + [m.bm.faces.new([low[i], low[(i + 1) % 4], top[(i + 1) % 4], top[i]]) for i in range(4)]
    for f in faces:
        f.material_index = m.index[paint]


def glasses(m, surface, eye, detail, lit=False):
    """Sports glasses: one curved shield from the brow to the cheekbones, cut up over the nose, a frame along its top and down
    its ends, pads on the nose, and flat arms straight back to the ears."""
    fine = detail["extras"]
    best = detail["helmet"] > 40
    step = 4.5 if best else 8.6 if fine else 24
    half = 64 if fine else 72
    offs = [-half + 2 * half * i / round(2 * half / step) for i in range(round(2 * half / step) + 1)]
    heights = [eye + 0.021, eye + 0.008, eye - 0.006, eye - 0.022]
    reach = [max((surface.around(z, 90 + a).xy).length for z in heights) for a in offs]
    # A smooth curve just clear of the brow, nose and cheeks, whatever they do under it.
    for _ in range(12 if best else 5):
        reach = [max(r, (reach[max(i - 1, 0)] + reach[min(i + 1, len(reach) - 1)]) / 2) for i, r in enumerate(reach)]
    rows = [0, 0.3, 0.65, 1] if best else [0, 0.45, 1] if fine else [0, 1]
    columns = []
    for a, r in zip(offs, reach):
        off = abs(a)
        side = off / half
        top = eye + 0.023 - 0.004 * side ** 2
        low = eye - 0.031 + 0.006 * side ** 2 + 0.018 * side ** 7 + 0.018 * math.exp(-(off / 8.5) ** 2)
        d = Vector((math.cos(math.radians(90 + a)), math.sin(math.radians(90 + a)), 0))
        columns.append([d * (r + (0.004 if best else 0.0052) + 0.003 * math.sin(math.pi * (0.25 + 0.75 * u)) - 0.002 * u) + Vector((0, 0, top + (low - top) * u)) for u in rows])
    # (One skin: every rider's materials are drawn from both sides.)
    cols = [[m.bm.verts.new(p) for p in col] for col in columns]
    for a, b in zip(cols, cols[1:]):
        for i in range(len(rows) - 1):
            m.bm.faces.new([a[i], a[i + 1], b[i + 1], b[i]]).material_index = m.index["glasses"]
    m.bm.normal_update()
    if not fine:
        for end in (columns[0], columns[-1]):
            z = eye + 0.014
            tip = surface.around(z, 192 if end[0].x < 0 else -12, out=0.006)
            arm = [end[0], end[0] - Vector((0, 0, 0.007)), tip - Vector((0, 0, 0.006)), tip]
            m.face(arm if end[0].x < 0 else arm[::-1], "glasses")
        return
    frame = "lens_frame"

    def strip(rows):
        """A moulding through `rows` of points, each across it from its inside edge over the front to its other edge."""
        made = [[m.bm.verts.new(p) for p in row] for row in rows]
        for u, v in zip(made, made[1:]):
            for i in range(len(u) - 1):
                f = m.bm.faces.new([u[i], v[i], v[i + 1], u[i + 1]])
                f.material_index = m.index[frame]

    # The frame: a band along the top of the lens, deeper over the nose and at the ends, its top edge turned in to the brow.
    band = []
    for a, col in zip(offs, columns):
        side = abs(a) / half
        d = Vector((col[0].x, col[0].y, 0)).normalized()
        tall = 0.0052 + 0.0020 * math.exp(-(a / 10) ** 2) + 0.0050 * side ** 8
        down = (col[1] - col[0]).normalized()
        lip, foot = col[0] + d * 0.0016 + Vector((0, 0, 0.0012)), col[0] + down * tall + d * 0.0014
        band.append([col[0] - d * 0.0035 + Vector((0, 0, 0.0012)), lip] + ([lip.lerp(foot, 0.5) + d * 0.0008] if best else []) + [foot] + ([foot - d * 0.0014 + down * 0.0004] if best else []))
    strip(band)
    if best:
        # (The lens's edge has a thickness of its own.)
        edge = [(m.bm.verts.new(c[-1]), m.bm.verts.new(c[-1] - Vector((c[-1].x, c[-1].y, 0)).normalized() * 0.0016 + Vector((0, 0, 0.0004)))) for c in columns]
        for (a, b), (c, d) in zip(edge, edge[1:]):
            m.bm.faces.new([a, b, d, c]).material_index = m.index["vent"]
    for s in (1, -1):
        end = columns[0] if columns[0][0].x * s > 0 else columns[-1]
        path = [end[0] + Vector((0.0006 * s, 0, 0.0010)), Vector((0.0838 * s, 0.030, eye + 0.0165)), Vector((0.0835 * s, 0.012, eye + 0.0155)), Vector((0.0790 * s, -0.010, eye + 0.0140))]
        if best:
            path = curve(path, 2)
        rows = []
        for i, p in enumerate(path):
            tall = 0.0095 - 0.0050 * min(i / (len(path) - 1) * 1.6, 1)
            inward = Vector((-0.0022 * s, 0, 0))
            rows.append([p + inward, p, p - Vector((0, 0, tall))] + ([p - Vector((0, 0, tall)) + inward] if best else []))
        strip(rows)
        # The pad between the lens and the side of the nose.
        at, n = surface.tree.find_nearest(Vector((0.010 * s, 0.116, eye - 0.001)))[:2]
        slab(m, at + n * 0.002, n, Vector((0, 0.3, 1)), 0.005, 0.0022, 0.0018, frame)


def head(m, detail, tilt=HEAD_TILT, lit=False):
    """Head, helmet and glasses, modelled upright with the chin at the origin, then tipped back and set on the neck.

    The head is a real one (heads.py: Blender Studio's CC0 base meshes): the realistic male head cut down for
    your own rider, the low-poly planar head for the pack. The lips, eyebrows and hair are painted on its faces
    by where they are, and the helmet, glasses and straps are fitted to its own measurements.

    It has to be the first thing modelled in the body: everything there is then gets tipped back together."""
    assert not m.bm.verts, "model the head before the rest of the body"
    start = set()
    if detail["face"] is None:
        # In the distance: a head and a helmet over it.
        centre = Vector((0, -0.010, 0.128))
        m.sphere((0, -0.008, 0.115), 0.090, "skin", around=6, up=4, scale=(0.85, 1.0, 1.25))
        tipped = Matrix.Translation(here(HEAD)) @ Matrix.Rotation(tilt, 4, 'X') @ Matrix.Translation(-centre)
        m.fit = Fit(None, tipped, centre)
        if lit:
            helmet(m, detail, "aero", lit=True, place=False)
        move(m, start, tipped)
        foot, skull = NECK_BASE - NECK_OUT * 0.03, HEAD + Vector((0, -0.072, 0.024))
        m.cylinder(here(foot), here(skull), 0.058, 5, "skin", r_b=0.050)
        return
    source, triangles = detail["face"]
    fine = triangles > 400
    warp = heads.athlete
    bm = heads.read(source, warp)
    marks = heads.Marks(dict(heads.MARKS[source], **MOUTH), warp)
    if detail["torso"] < 30:
        # (Too few faces to come for the folds of an ear and the pinch at the mouth's corners: eased first, or they'd be shards.)
        folds = [v for v in bm.verts if (abs(v.co.x) > 0.070 and abs(v.co.y) < 0.032 and 0.066 < v.co.z < 0.145)
                 or math.hypot(abs(v.co.x) - 0.026, v.co.z - marks.mouth) < 0.012 and v.co.y > 0.05 and abs(v.co.x) > 0.0245]
        for _ in range(4):
            bmesh.ops.smooth_vert(bm, verts=folds, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    if detail["torso"] < 30:
        # (Nor any faces for the inside of the mouth: closed along the line of the lips.)
        face = heads.Surface(bm)
        inside = [v for v in bm.verts if abs(v.co.x) < 0.034 and abs(v.co.z - marks.mouth) < 0.022 and v.co.y > 0.04
                  and face.front(v.co.x, v.co.z)[0].y > v.co.y + (0.0012 if fine else 0.0025)]
        bmesh.ops.delete(bm, geom=inside, context='VERTS')
        gaps = [e for e in bm.edges if e.is_boundary and all(v.co.y > 0.05 and v.co.z > 0.02 for v in e.verts)]
        if fine:
            # (Zipped up along that line, so the fill's few long faces don't show as teeth.)
            for v in {v for e in gaps for v in e.verts}:
                v.co.z = marks.mouth
            bmesh.ops.remove_doubles(bm, verts=list({v for e in gaps for v in e.verts}), dist=0.003)
            gaps = [e for e in bm.edges if e.is_boundary and all(v.co.y > 0.05 and v.co.z > 0.02 for v in e.verts)]
        bmesh.ops.holes_fill(bm, edges=gaps, sides=0)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    surface, soft = heads.Surface(bm), bm.copy()                # (the head as it comes: what's worn on it is laid on that)
    if fine and detail["torso"] < 30:
        # (Shaded by a mouth eased along its line, the corners most, so no pinch of it catches the light.)
        for steps, reach, wide, tall in ((4, 0.010, 0.0, 0.0), (6, 0.014, 0.030, 0.007)):
            for mesh in (bm, soft) if wide == 0 else (soft,):
                near = [v for v in mesh.verts if v.co.y > 0.05 and (abs(v.co.x) < wide and abs(v.co.z - marks.mouth) < tall
                                                                   or math.hypot(abs(v.co.x) - 0.027, v.co.z - marks.mouth) < reach)]
                for _ in range(steps):
                    bmesh.ops.smooth_vert(mesh, verts=near, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    skin = heads.Smooth(soft)
    soft.free()
    # The mesh comes with the top of an upright neck under its jaw, which hangs down like a double chin on a
    # rider's head. Cut it off close under the jaw line, from behind the chin back to the hairline at the nape,
    # and grow the rider's own neck back from the cut.
    throat, nape = Vector((0, 0.035, 0.0)), Vector((0, -0.080, 0.080))
    along = (nape - throat).normalized()
    cut = Vector((0, -along.z, along.y))          # out of the head, down and back towards the shoulders
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=0.0005, plane_co=throat,
                           plane_no=cut, clear_outer=True)
    # The top of the skull is never seen: it's inside the helmet.
    top_of = marks.eye.z + 0.044
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if min(v.co.z for v in f.verts) > top_of], context='FACES')
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    eye_z, nose_y = marks.eye.z, marks.nose.y

    def spare(p):
        # What's seen keeps its shape: the profile, the lips and the ears first; behind the lens and under the helmet goes.
        x, y, z = abs(p.x), p.y, p.z
        if z > eye_z + 0.026 or (z > eye_z - 0.014 and y > 0.055 and x < 0.056):
            return 1.0
        if x > 0.068 and -0.03 < y < 0.03 and z > 0.066:
            return 0.30 if fine else 0.6
        if y > 0.075 and x < 0.030:
            return (0.18 if fine else 0.06) if y > 0.105 else 0.30
        return 0.45 if y > 0.0 else 0.75
    bm, _ = heads.reduced(source, triangles, spare_of=spare, whole=bm)
    # (Its two sides the same, face for face, so the neck grown from the cut is too.)
    bmesh.ops.symmetrize(bm, input=bm.verts[:] + bm.edges[:] + bm.faces[:], direction='X', dist=0.0004)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    for f in bm.faces:
        f.material_index = m.index["skin"]
    under = heads.scalp(marks, 0.078, 0.014)
    if not fine:
        # (The pack's: all the back of the head, and the skull drawn in under the helmet, whose few faces cut across it.)
        under = lambda p: p.y < -0.038 and p.z > 0.045
        for v in bm.verts:
            if v.co.z > eye_z + 0.012:
                v.co.x, v.co.y = v.co.x * 0.86, (v.co.y - 0.01) * 0.84 + 0.01
    if fine:
        # Cut the faces along the hairline and round the lips, so both run in clean lines rather than in teeth.
        s = marks.scale

        def lips(p):
            dz = (p.z - marks.mouth) / s
            return p.y > marks.chin.y - 0.03 * s and abs(p.x / s) < LIPS[2] * math.sqrt(max(1 - (dz / LIPS[dz > 0]) ** 2, 0))
        if not lit:
            # (The mouth's corners are a pinch of tiny faces: eased, they stop catching the light.)
            corners = [v for v in bm.verts if math.hypot(abs(v.co.x) / s - 0.027, (v.co.z - marks.mouth) / s) < 0.008 and v.co.y > 0.05 and abs(v.co.x) / s > 0.0262]
            for _ in range(4):
                bmesh.ops.smooth_vert(bm, verts=corners, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
            contour(bm, lips)
        contour(bm, under)
        # (The cuts leave slivers, which would be lit any way at all: at the corners of the mouth above all.)
        bmesh.ops.dissolve_degenerate(bm, dist=0.0009, edges=bm.edges[:])
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    # (The neon rider's face is an angular one, and the pack's a few faces: too few round the mouth for lips.)
    heads.paint(bm, m.index, marks, lip="lip" if fine and not lit else None, brow=None, under=under, lips=LIPS)
    m.merge(bm)
    eye = marks.eye.z
    # The head ends in an open rim where its neck was cut. Remember that rim: the neck is grown down from it.
    rim = open_rim(m.bm) if fine else None

    glasses(m, surface, eye, detail, lit)
    if detail["extras"]:
        straps(m, surface, detail, lit)
    # Tip the lot back so the rider looks up the road, about the middle of the skull.
    centre = Vector((0, (marks.front + marks.back) / 2, 0.125))
    tipped = Matrix.Translation(here(HEAD)) @ Matrix.Rotation(tilt, 4, 'X') @ Matrix.Translation(-centre)
    m.fit, m.marks, m.face_way = Fit(surface, tipped, centre), marks, (skin, tipped.inverted(), tipped.to_3x3())
    if lit:
        helmet(m, detail, "aero", lit=True, place=False)
    if fine:
        # What's inside the helmet, whichever it is, or right behind the lens is never seen.
        rims = [helmet_shell(k) for k in HELMETS.values()]
        over = Vector((0, SKULL_MIDDLE, 0.125)) - centre

        def covered(p):
            q = p + over
            a = math.atan2(q.y - SKULL_MIDDLE, q.x)
            if abs(p.z - eye + 0.001) < 0.015 and p.y > 0.055 and abs(p.x) < 0.045:
                return True                                         # behind the lens, well inside its edges
            return q.z > max(f(math.cos(a), math.sin(a)).z for f in rims) + 0.002
        hidden = [f for f in m.bm.faces if m.bm.verts and f.material_index in (m.index["skin"], m.index["hair"], m.index["strap"]) and all(covered(v.co) for v in f.verts)]
        bmesh.ops.delete(m.bm, geom=hidden, context='FACES')
    move(m, start, tipped)
    # The neck: one skin with the head. It leaves the top of the trunk forward and up, curves up into the cut under
    # the head and takes on its outline there, so the head sits on it rather than hanging off the end of it.
    base, out = here(NECK_BASE), here(NECK_OUT)
    if rim is None:
        # The pack's: a plain neck up into it.
        under = tipped @ Vector((0, centre.y + 0.012, 0.050))
        low = base - (under - base).normalized() * 0.035
        m.cylinder(low, under, 0.058, detail["neck"], "skin", r_b=0.044)
        m.cylinder(low, low + (under - low).normalized() * 0.050, 0.068, detail["neck"], "jersey_trim", r_b=0.064)
        return
    top = sum((v.co for v in rim), Vector()) / len(rim)
    # It meets the head heading straight for it from the shoulders (not up the cut's own normal, which comes from
    # underneath and would hang the neck under the jaw like a double chin).
    into = (top - base).normalized()
    span = (top - base).length
    side = Vector((1, 0, 0))

    def centre(t):
        if t <= 0:
            return base + out * span * t
        h00, h10, h01, h11 = 2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t, -2 * t**3 + 3 * t**2, t**3 - t**2
        return base * h00 + out * span * h10 + top * h01 + into * span * h11

    def back_of(t):
        """Across the neck towards the nape, at `t` along it."""
        ahead = (centre(min(t, 1) + 0.01) - centre(min(t, 1) - 0.01)).normalized()
        return side.cross(ahead).normalized()

    # Each point of the rim, as (sideways, towards the nape) from the rim's centre, and as an angle round it.
    nape_way = back_of(1)
    local = [((v.co - top).x, (v.co - top).dot(nape_way)) for v in rim]
    angle = [math.atan2(b, a) for a, b in local]

    def ring(t, wide, front, back, swell=0.0):
        """Round the neck at `t`: `wide` to either side, `front` to the throat and `back` to the nape from the
        neck's middle line (and `swell` further out all round)."""
        c, nape_dir = centre(t), back_of(t)
        pts = []
        for phi in angle:
            p = c + side * (wide + swell) * math.cos(phi) + nape_dir * ((back if math.sin(phi) > 0 else front) + swell) * math.sin(phi)
            pts.append(p)
        return pts

    # The head's cut runs low under the chin: lift its front up towards the jaw, so the jaw's underside runs back
    # level into the throat instead of down to a corner behind the chin.
    for v, phi in zip(rim, angle):
        if math.sin(phi) < 0:
            v.co += into * 0.010 * (-math.sin(phi)) ** 1.5
    top = sum((v.co for v in rim), Vector()) / len(rim)
    # How far the cut reaches towards the throat from its middle: the throat starts there, under the jaw, and runs
    # back and down to the collar from it. (Started closer in, the jaw's underside met it at a corner.)
    reach = max(-(v.co - top).dot(nape_way) for v in rim)
    # Under the head the cut turns in a little to meet the neck, more at the back, where the neck runs on up into
    # the skull.
    tuck = [m.bm.verts.new(top + (v.co - top) * (0.935 + 0.035 * math.sin(phi)) - into * 0.004)
            for v, phi in zip(rim, angle)]

    def skin(rows, ts, paint):
        made = []
        for (a, b), t in zip(zip(rows, rows[1:]), [(p + q) / 2 for p, q in zip(ts, ts[1:])]):
            for k in range(len(a)):
                n = (k + 1) % len(a)
                f = m.bm.faces.new([a[k], a[n], b[n], b[k]])
                f.material_index = m.index[paint]
                made.append((f, centre(t)))
        # The rows run the same way round all the way, so the faces all look out or all look in: out.
        m.bm.normal_update()
        if sum(f.calc_area() * f.normal.dot((f.calc_center_median() - axis_at).normalized()) for f, axis_at in made) < 0:
            for f, _ in made:
                f.normal_flip()

    # (t along the neck, half-width, to the throat, to the nape): broad where the trapezius runs into it, slimmer
    # than the head under it, and the throat set well back behind the jaw.
    # The throat runs down from under the jaw to the collar's front on the chest (a rider leans forward, so the
    # collar's front is well below the shoulders), rather than climbing back up to the shoulders' height.
    shape = [(-0.35, 0.068, max(0.076, reach * 1.18), 0.068), (0.0, 0.060, max(0.062, reach * 1.10), 0.064),
             (0.30, 0.050, max(0.046, reach * 1.00), 0.054), (0.55, 0.050, reach * 0.98, 0.063),
             (0.78, 0.053, reach * 0.94, 0.069), (0.91, 0.056, reach * 0.91, 0.072)]
    seen = shape[1:] if detail["torso"] > 30 else shape[2:]         # (the rest is all inside the shoulders)
    rows = [[m.bm.verts.new(p) for p in ring(t, wide, front, back)] for t, wide, front, back in seen] + [tuck, rim]
    skin(rows, [t for t, *_ in seen] + [0.97, 1.0], "skin")
    if detail["extras"]:
        # Ease the join over the jaw's underside and the nape, so it runs from one into the other.
        ends = {v for row in rows[-4:] for v in row}
        ends |= {w for v in rim for e in v.link_edges for w in (e.other_vert(v),)}
        for _ in range(5):
            moved = {v: sum((e.other_vert(v).co for e in v.link_edges), Vector()) / len(v.link_edges) for v in ends}
            for v, to in moved.items():
                # (Hardly at the nape, where the helmet's cradle already stands on it.)
                v.co = v.co.lerp(to, 0.5 if (v.co - top).dot(nape_way) < 0.02 else 0.35)
    # The collar: a low band round the base of the neck, close to the skin, out of the jersey's neckline.
    def about(t):
        k = max(i for i in range(len(shape) - 1) if shape[i][0] <= t)
        (t0, *u), (t1, *v) = shape[k], shape[k + 1]
        return [x + (y - x) * (t - t0) / (t1 - t0) for x, y in zip(u, v)]
    def neckline(phi):
        """How far up the neck the jersey's body reaches: lowest at the nape, highest at the sides."""
        return 0.635 - (0.165 if math.sin(phi) > 0 else -0.010) * math.sin(phi) ** 2
    # (up the neck from there, off the skin)
    stand = [(0.060, 0.0002), (0.068, 0.0016), (0.030, 0.0027), (-0.05, 0.0036), (-0.12, 0.0040)]
    if not detail["extras"]:
        stand = [stand[1], (-0.20, 0.0040)]
    elif detail["torso"] < 30:
        stand = [(0.064, 0.0002), (0.052, 0.0030), (-0.03, 0.0044), (-0.10, 0.0046)]
    rows = []
    for up, swell in stand:
        around = {t: ring(t, *about(t), swell) for t in {round(neckline(phi) + up, 4) for phi in angle}}
        rows.append([m.bm.verts.new(around[round(neckline(phi) + up, 4)][k]) for k, phi in enumerate(angle)])
    skin(rows, [0.55 + up for up, _ in stand], "jersey_trim")


def space_helmet(m, detail):
    """For Mars: a closed helmet over the whole head and its cycling helmet, a white shell with a dark visor and a
    ring at the neck. A part of its own, in the body's place, shown instead of nothing else."""
    start = set(m.bm.verts)
    around, up = detail["space"]
    radius, rings = 0.178, []
    for i in range(up + 1):
        lat = math.pi * (i / up - 0.5) * 0.94 - 0.06          # open at the bottom, where the neck ring is
        ring = []
        for j in range(around):
            a = 2 * math.pi * j / around
            ring.append(Vector((radius * 0.95 * math.cos(lat) * math.cos(a), radius * 1.06 * math.cos(lat) * math.sin(a), radius * math.sin(lat))))
        rings.append(ring)

    def visor(i, j):
        a = math.degrees(2 * math.pi * (j + 0.5) / around)
        lat = (i + 0.5) / up
        return "space_visor" if 0.36 < lat < 0.72 and abs(a - 90) < 62 else "space_shell"

    loft(m, rings, visor, caps=(False, True))
    m.cylinder((0, 0, -radius * 0.99 - 0.03), (0, 0, -radius * 0.93), 0.120, around, "space_ring", r_b=0.135)
    centre = Vector((0, 0.012, -0.035))
    move(m, start, Matrix.Translation(here(HEAD)) @ Matrix.Rotation(HEAD_TILT, 4, 'X') @ Matrix.Translation(-centre))


# MARK: The bike


def tube(m, a, b, r, paint, sides=8, r_b=None):
    m.cylinder(here(a), here(b), r, sides, paint, r_b=r_b)


def curve(points, steps=4):
    """A smooth path through `points` (Catmull-Rom): `steps` points between each pair, the ends kept."""
    out = []
    n = len(points)
    for i in range(n - 1):
        p0, p1, p2, p3 = points[max(i - 1, 0)], points[i], points[i + 1], points[min(i + 2, n - 1)]
        for k in range(steps):
            t = k / steps
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
    out.append(points[-1])
    return out


def round_tube(m, path, r, paint, sides=8, r_end=None):
    """A round tube along a path (the app's points), its radius running from `r` to `r_end`."""
    r_end = r if r_end is None else r_end
    n = len(path)
    prism(m, path, [(r + (r_end - r) * k / max(n - 1, 1),) * 2 for k in range(n)], paint, sides)


def prism(m, path, half, paint, sides=8, across=Vector((1, 0, 0)), caps=(True, True)):
    """A tube along `path` (the app's points) with an elliptical section: `half[k]` is (half its width `across`, half
    its depth square to that) at each point. The frame's aero tubes: narrow from the side, deep in the bike's plane."""
    rings, n = [], len(path)
    for k, p in enumerate(path):
        ahead = (path[min(k + 1, n - 1)] - path[max(k - 1, 0)]).normalized()
        u = (across - ahead * across.dot(ahead)).normalized()
        v = ahead.cross(u).normalized()
        hw, hd = half[k]
        rings.append([here(p + u * hw * math.cos(2 * math.pi * j / sides) + v * hd * math.sin(2 * math.pi * j / sides))
                      for j in range(sides)])
    loft(m, rings, (lambda i, j: paint(i)) if callable(paint) else (lambda i, j: paint), caps=caps)


def sweep(m, keys, paint, sides=8, steps=1, across=Vector((1, 0, 0)), caps=(True, True)):
    """`prism` through `keys` of (point, half-width, half-depth), the path and its section both eased between them in
    `steps`. For everything on the bike that swells, tapers or rounds off at its end."""
    path = curve([Vector(k[0]) for k in keys], steps)
    half = curve([Vector((k[1], k[2], 0)) for k in keys], steps)
    prism(m, path, [(max(h.x, 0.0005), max(h.y, 0.0005)) for h in half], paint, sides, across, caps)


# MARK: The frames
#
# Four designs of frame, each a part of its own (`frame_aero`…) beside the `bike`, which is everything they share: saddle, bars,
# hoods, drivetrain and axles. The app puts one of them on with the body, as it does the helmets (RiderModel.level), so whichever a
# rider has, they're still two draws. None moves a point the rider touches, nor either wheel: the seat tube, the head tube and
# the steering's axis (RiderPose turns the fork about it) lie on the same three lines in all of them.
#
# aero       deep tubes, the seatstays dropped low on the seat tube, the bar and stem in one
# steel      1980s: slim round tubes, a level top tube, pointed lugs, a quill stem, a raked fork with chromed ends
# climb      a top tube sloping down to a short seat tube, pencil stays meeting at its top, a long bare post
# endurance  a tall head tube, a bowed top tube, and stays curving down from just under it; two bottles
FRAMES = ("aero", "steel", "climb", "endurance")
# What's painted what, by zones the app gives each rider's colours to (RiderModel.paint, `RiderBike.livery`). The Mars
# bike, which has one paint job, takes these plain ones in place of the zones.
PLAIN_PAINT = {"paint_top": "accent", "paint_fork": "accent", "chrome": "metal"}
UP_SEAT, UP_HEAD = (SEAT_TOP - BB).normalized(), (HEAD_TOP - HEAD_BOTTOM).normalized()


def on_seat(y, back=0.0):
    """The point of the seat tube's middle line at this height, or `back` metres behind it."""
    return BB + UP_SEAT * ((y - BB.y) / UP_SEAT.y) + Vector((0, 0, back))


def on_head(y):
    """The same of the head tube's (the steering's axis)."""
    return HEAD_BOTTOM + UP_HEAD * ((y - HEAD_BOTTOM.y) / UP_HEAD.y)


def lug(m, a, way, r, long, sides, paint, point=0.016, closed=False):
    """A lug's sleeve over the end of a round tube of radius `r` at `a`, running `long` metres along it to a point on either side."""
    way = way.normalized()
    x = Vector((1, 0, 0))
    v = way.cross(x).normalized()
    turns = [2 * math.pi * j / sides for j in range(sides)]

    def ring(d, out, sharp):
        return [here(a + way * (d + sharp * abs(math.cos(t)) ** 1.5) + (x * math.cos(t) + v * math.sin(t)) * (r + out)) for t in turns]
    # (Close to, its edge is one the light catches; otherwise it thins out to the tube.)
    rings = [ring(0, 0.0032, 0), ring(long, 0.0030, point), ring(long + 0.0015, -0.0010, point)] if sides > 8 else [ring(0, 0.0034, 0), ring(long, 0.0012, point)]
    loft(m, rings, lambda i, j: paint, caps=(closed, False))


def forks(m, blade, paint_of, sides, steps):
    """A fork in one piece, up one blade, over the crown and down the other. `blade`: (x, point, half-depth, half-width) from
    the crown's middle down; `paint_of(k)`: the paint below its key k (0 the crown)."""
    X, n = Vector((1, 0, 0)), len(blade) - 1
    half = lambda x: [(p + X * px * x, w, d) for px, p, w, d in blade]
    keys = half(-1)[::-1] + half(1)[1:]
    path = curve([Vector(k[0]) for k in keys], steps)
    size = curve([Vector((k[1], k[2], 0)) for k in keys], steps)
    # (`prism`, with a paint to each length of it.)
    rings, across = [], Vector((0, 0, 1))
    for k, p in enumerate(path):
        ahead = (path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]).normalized()
        u = (across - ahead * across.dot(ahead)).normalized()
        v = ahead.cross(u).normalized()
        rings.append([here(p + u * max(size[k].x, 0.0005) * math.cos(2 * math.pi * j / sides) + v * max(size[k].y, 0.0005) * math.sin(2 * math.pi * j / sides)) for j in range(sides)])

    def paint(i, j):
        k = i // steps
        return paint_of(n - 1 - k if k < n else k - n)
    loft(m, rings, paint)


def banded(m, a, b, size, marks, paints, sides, caps=(False, False)):
    """A straight tube from `a` to `b` whose paint changes at each of `marks` (0–1 along it): `paints` has one more. `size(t)`
    is (half-width, half-depth) there."""
    stops = [0.0, *marks, 1.0]
    way, X = (b - a), Vector((1, 0, 0))
    v = way.normalized().cross(X).normalized()
    rings = [[here(a + way * t + X * (size(t)[0] * math.cos(2 * math.pi * j / sides)) + v * (size(t)[1] * math.sin(2 * math.pi * j / sides))) for j in range(sides)]
             for t in stops]
    loft(m, rings, lambda i, j: paints[i], caps=caps)


def frame(m, detail, kind, plain=False):
    """One design of frame with its fork, seatpost, stem, bottles and front brake."""
    sides = detail["tube"]
    near = detail["extras"]
    best = near and detail["sides"] > 12
    zone = (lambda name: PLAIN_PAINT.get(name, "frame")) if plain else (lambda name: name)
    top_, head_, fork_, stay_, lug_, chrome = (zone(n) for n in ("paint_top", "paint_head", "paint_fork", "paint_stay", "paint_lug", "chrome"))
    down_, band_ = zone("paint_down"), zone("paint_band")
    X = Vector((1, 0, 0))
    steel = kind == "steel"
    # Where each design's tubes meet, by height: the seat tube's lip, the top tube at either end, the stays on the seat tube,
    # the head tube's top.
    lip, rear, front, stays, crown_top = {"aero": (0.902, 0.876, 0.852, 0.778, 0.868), "steel": (0.884, 0.861, 0.861, 0.861, 0.888),
                                          "climb": (0.800, 0.777, 0.846, 0.778, 0.868), "endurance": (0.862, 0.826, 0.878, 0.798, 0.904)}[kind]
    if sides < 4:
        # Up the road: the same few sticks, each design's own shape and thickness.
        slim = {"aero": 1.0, "steel": 0.72, "climb": 0.80, "endurance": 0.90}[kind]
        crown = HEAD_BOTTOM + Vector((0, -0.024, -0.006))
        offset = Vector((0.045, 0, 0))
        tube(m, crown - offset, crown + offset, 0.016, fork_, 3)
        for side in (-1, 1):
            tube(m, crown + offset * side, FRONT_AXLE + offset * side, 0.012 * slim, fork_, 3)
        for a, b, r, paint in ((BB, on_seat(lip), 0.022 * slim, "frame"), (BB, DOWN_TOP, 0.028 * slim, "frame"),
                               (on_seat(rear), on_head(front), 0.020 * slim, top_), (on_head(crown_top), crown, 0.020, head_),
                               (BB, REAR_AXLE, 0.016 * slim, stay_), (on_seat(stays), REAR_AXLE, 0.014 * slim, stay_),
                               (on_seat(lip), Vector((0, 1.006, 0.247)), 0.014, "metal" if steel else "carbon"),
                               (on_head(crown_top), STEM_END, 0.016, "metal" if steel else "carbon")):
            tube(m, a, b, r, paint, 3)
        return
    sides = max(sides, 8) if near else sides
    steps = 2 if best else 1
    fine = 10 if best else 8 if near else 4                         # round a round tube
    pencil = 8 if best else 6 if near else 4                        # and round a stay
    hidden = (False, False)                                         # (a tube whose two ends are inside others)

    # The down tube, from the shell to the head tube, each corner's `u` how far along it is: the app paints it by that
    # (a panel, a fade or stripes), so its colours need no rings of their own.
    down = (DOWN_TOP - BB).normalized()
    foot_of = {"aero": DOWN_TOP, "steel": on_head(0.790), "climb": on_head(0.794), "endurance": DOWN_TOP}[kind]
    deep = {"aero": lambda t: (0.0190 if t > 0 else 0.0185, (0.0240 + 0.0090 * min(t / 0.09, 1) if best else 0.0320) - 0.0040 * t), "steel": lambda t: (0.0152, 0.0152),
            "climb": lambda t: (0.0185, 0.0185 + 0.0010 * t), "endurance": lambda t: (0.0190, 0.0215 + 0.0025 * t)}[kind]
    marks = [0.09] if best and kind == "aero" else []
    banded(m, BB, foot_of, deep, marks, [down_] * (len(marks) + 1), fine if steel else sides)
    layer = m.bm.loops.layers.uv.verify()
    for f in m.bm.faces:
        if not plain and f.material_index == m.index["paint_down"]:
            for corner in f.loops:
                corner[layer].uv = (min(max((corner.vert.co - here(BB)).dot(here(foot_of) - here(BB)) / (foot_of - BB).length_squared, 0), 1), 0.5)
    # The seat tube, closing on the post, with a band of paint round it.
    wide = {"aero": (0.0165, 0.0255), "steel": (0.0142, 0.0142), "climb": (0.0165, 0.0165), "endurance": (0.0168, 0.0185)}[kind]
    peak, ring = on_seat(lip), (0.538, 0.680) if steel else (0.57, 0.68)
    collar = lambda t: (wide[0] + 0.0010 - 0.0015 * t, wide[1] - 0.0045 * t * (kind == "aero"))
    if near:
        banded(m, BB, peak, collar, ring, ["frame", band_, "frame"], fine if steel else sides, caps=(False, True))
    else:
        banded(m, BB, peak, collar, [], ["frame"], sides)
    # The top tube. Each end swells into the tube it meets, so there's a joint there and not a stick's cut end.
    a, b = on_seat(rear), on_head(front)
    along = b - a
    if kind == "aero":
        keys = [(0, 0.0110, 0.0150), (0.030, 0.0150, 0.0205), (0.085, 0.0142, 0.0160), (0.50, 0.0150, 0.0150), (0.90, 0.0155, 0.0160), (0.965, 0.0175, 0.0215), (1, 0.0165, 0.0215)]
    elif steel:
        keys = [(0, 0.0128, 0.0128), (1, 0.0128, 0.0128)]
    elif kind == "climb":
        keys = [(0, 0.0110, 0.0130), (0.030, 0.0135, 0.0170), (0.085, 0.0125, 0.0130), (0.50, 0.0135, 0.0135), (0.90, 0.0150, 0.0155), (0.965, 0.0165, 0.0200), (1, 0.0160, 0.0200)]
    else:
        keys = [(0, 0.0115, 0.0135), (0.030, 0.0145, 0.0185), (0.085, 0.0140, 0.0140), (0.30, 0.0145, 0.0135), (0.50, 0.0150, 0.0135), (0.70, 0.0155, 0.0142), (0.90, 0.0160, 0.0155), (0.965, 0.0175, 0.0215), (1, 0.0165, 0.0210)]
    bow = 0.012 if kind == "endurance" else 0.0
    keys = keys if best else [keys[k] for k in (0, 1, 3, 5, 8)] if bow and near else [k for k in keys if k[0] != 0.90] if near else [keys[0], keys[-1]]
    sweep(m, [(a + along * t + Vector((0, 4 * bow * t * (1 - t), 0)), w, d) for t, w, d in keys], top_, fine if steel else sides, caps=hidden)
    # The head tube.
    foot = HEAD_BOTTOM - UP_HEAD * 0.028
    peak = on_head(crown_top)
    if steel:
        low = on_head(0.742)
        lathe(m, low, UP_HEAD, [(0, 0.0180), ((peak - low).length, 0.0180)], fine, lambda i: head_)
        if near:                                                    # the headset's cups, bright, and its locknut
            lathe(m, low - UP_HEAD * 0.011, UP_HEAD, [(0, 0.0150), (0.002, 0.0195), (0.011, 0.0208)] if best else [(0, 0.0170), (0.011, 0.0208)], 6 if not best else fine, lambda i: "metal")
            lathe(m, peak, UP_HEAD, [(0, 0.0208), (0.006, 0.0200), (0.008, 0.0165), (0.014, 0.0165), (0.015, 0.0120)] if best else [(0, 0.0208), (0.012, 0.0150)], fine, lambda i: "metal")
    else:
        w, d = {"aero": (0.0245, 0.0310), "climb": (0.0215, 0.0235), "endurance": (0.0230, 0.0265)}[kind]
        sweep(m, [(foot, w - 0.002, d - 0.0045), (foot + UP_HEAD * 0.008, w, d), (peak - UP_HEAD * 0.004, w - 0.004, d - 0.005), (peak, w - 0.0045, d - 0.0058)] if best else
              [(foot, w, d), (peak, w - 0.0035, d - 0.0045)], head_, sides)
    # The chainstays: out of the shell close together, clear of the tyre and inside the chainrings, then out to the dropouts.
    thin = {"aero": (1.0, 1.0), "steel": (0.80, 0.52), "climb": (0.88, 0.72), "endurance": (0.96, 0.86)}[kind]
    bright_from = lambda k: lambda i: chrome if i >= k else stay_    # (steel's stays are chromed a hand's length up from the dropouts)
    for x in (-1, 1):
        stay = [(0.022, 0.290, 0.070, 0.0120, 0.0190), (0.0335, 0.2965, 0.155, 0.0110, 0.0185), (0.0400, 0.3050, 0.235, 0.0100, 0.0165),
                (0.0570, 0.3280, 0.405, 0.0080, 0.0125), (0.0635, 0.3385, 0.488, 0.0055, 0.0085)]
        stay = stay if best else [stay[0], stay[1], stay[3], stay[4]] if near and steel else [stay[0], stay[1], stay[2], stay[4]] if near else [stay[0], stay[2], stay[4]]
        sweep(m, [(Vector((px * x, py, pz)), w * thin[0], d * thin[1]) for px, py, pz, w, d in stay], (lambda i: chrome if i >= len(stay) - 2 else stay_) if steel and near else stay_, pencil, caps=hidden if near else (True, True))
        # The seatstays, round the tyre to the dropouts, stopping just short of the axle.
        top = on_seat(stays)
        end = REAR_AXLE + (top - REAR_AXLE).normalized() * 0.010
        run = end - top
        if kind == "aero":
            keys = [(0.0050, 0.0, 0.0085, 0.0130), (0.0300, 0.065, 0.0095, 0.0130), (0.0400, 0.36, 0.0088, 0.0115), (0.0640, 1.0, 0.0058, 0.0075)]
        elif steel:                                                 # capped against the sides of the seat lug
            top = top + Vector((0, 0.004, 0))
            run = end - top
            keys = [(0.0130, -0.022, 0.0035, 0.0035), (0.0142, -0.012, 0.0068, 0.0068), (0.0162, 0.03, 0.0080, 0.0080), (0.0360, 0.42, 0.0072, 0.0072), (0.0572, 0.80, 0.0062, 0.0062), (0.0640, 1.0, 0.0052, 0.0052)]
        elif kind == "climb":
            keys = [(0.0040, 0.0, 0.0060, 0.0085), (0.0060, 0.19, 0.0062, 0.0080), (0.0245, 0.295, 0.0058, 0.0070), (0.0370, 0.42, 0.0052, 0.0062), (0.0640, 1.0, 0.0046, 0.0052)]
        else:
            keys = [(0.0045, 0.0, 0.0072, 0.0105), (0.0240, 0.07, 0.0082, 0.0100), (0.0460, 0.30, 0.0080, 0.0080), (0.0560, 0.60, 0.0072, 0.0074), (0.0640, 1.0, 0.0054, 0.0068)]
        if near and not best:
            keys = [keys[k] for k in {"aero": (0, 1, 2, 3), "steel": (1, 3, 4, 5), "climb": (0, 1, 2, 4), "endurance": (0, 1, 2, 4)}[kind]]
        keys = keys if near else [keys[k] for k in {"aero": (0, 1, 3), "steel": (0, 3, 5), "climb": (0, 1, 2, 4), "endurance": (0, 2, 4)}[kind]]
        # (From behind: aero's square shoulders, low down; steel's plain V to the top; the climber's wishbone, one stay to just over the
        # tyre and two below; the endurance frame's wide arch, which bows down and forward too.)
        sag = Vector((0, -run.z, run.y)).normalized() * (0.026 if kind == "endurance" else 0.0)
        sag = -sag if sag.z > 0 else sag
        sweep(m, [(top + run * t + sag * math.sin(math.pi * min(max(t, 0), 1)) + X * px * x, w, d) for px, t, w, d in keys], bright_from(4 if best else 2) if steel and near else stay_, pencil, 1 if steel else steps, caps=(steel, False) if near else (False, True))
        if near:                                                    # the dropout the two stays run into, round the axle's end
            lathe(m, REAR_AXLE + X * 0.0585 * x, X * x, [(0, 0.0135), (0.002, 0.0155), (0.0100, 0.0155), (0.0120, 0.0130)] if best else [(0, 0.0152), (0.012, 0.0145)],
                  12 if best else 6, lambda i: chrome if steel else stay_)
    if near and not steel:
        # The yoke: the seat tube drawn out behind into the two stays, so neither ends on it.
        out = {"aero": [(0, 0.0130, 0.0165), (0.040, 0.0310, 0.0165), (0.075, 0.0385, 0.0125), (0.095, 0.0370, 0.0060)],
               "climb": [(0, 0.0105, 0.0110), (0.055, 0.0120, 0.0110), (0.100, 0.0118, 0.0085), (0.118, 0.0105, 0.0040)],
               "endurance": [(0, 0.0115, 0.0135), (0.045, 0.0240, 0.0135), (0.080, 0.0315, 0.0100), (0.098, 0.0300, 0.0050)]}[kind]
        top = on_seat(stays)
        run = REAR_AXLE - top
        sweep(m, [(top + run * t, w, d) for t, w, d in out], stay_, sides, caps=(False, True))
    if kind == "endurance" and near:                                # a flat bridge across the arch, over the tyre
        way = on_seat(stays) - REAR_AXLE
        t = 1 - 0.385 / way.length
        bow = Vector((0, way.z, -way.y)).normalized()
        bridge = REAR_AXLE + way * (1 - t) + (bow if bow.z < 0 else -bow) * (0.026 * math.sin(math.pi * t))
        prism(m, [bridge - X * 0.044, bridge + X * 0.044], [(0.0095, 0.0048)] * 2, band_, 6 if best else 4, across=Vector((0, 1, 0)))
    if steel and near:
        # Lugs, pointed, at every joint, and the bridge between the seatstays over the tyre.
        lug(m, on_head(front), a - b, 0.0128, 0.040, fine, lug_)
        lug(m, foot_of, BB - foot_of, 0.0152, 0.044, fine, lug_)
        lug(m, on_seat(rear), b - a, 0.0128, 0.034, fine, lug_)
        lug(m, on_seat(lip + 0.002), -UP_SEAT, 0.0142, 0.052, fine, lug_, point=0.014)
        if best:                                                    # (behind the chainrings)
            lug(m, BB, down, 0.0152, 0.058, fine, lug_)
            lug(m, BB, UP_SEAT, 0.0147, 0.054, fine, lug_)
        for y, long in ((0.8885, 0.043), (0.8045, 0.032)):          # round the head tube, a band at each joint
            lathe(m, on_head(y), -UP_HEAD, [(0, 0.0180), (0.001, 0.0212), (long - 0.001, 0.0212), (long, 0.0180)] if best else [(0, 0.0212), (long, 0.0212)], fine, lambda i: lug_)
        way = (on_seat(stays) - REAR_AXLE)
        bridge = REAR_AXLE + way * (0.372 / way.length)
        round_tube(m, [bridge - X * 0.034, bridge + X * 0.034], 0.0062, lug_, 6 if best else 4)
    # The fork, following the tyre round just clear of it.
    crown = FRONT_AXLE + (foot - FRONT_AXLE).normalized() * 0.3735
    if kind == "aero":
        blade = [(0.0, crown, 0.0235, 0.0190), (0.0210, crown + Vector((0, -0.0020, 0)), 0.0235, 0.0170), (0.0360, crown + Vector((0, -0.0160, -0.001)), 0.0230, 0.0125),
                 (0.0425, crown + Vector((0, -0.0480, -0.005)), 0.0215, 0.0105), (0.0465, crown.lerp(FRONT_AXLE, 0.50) + Vector((0, 0, -0.010)), 0.0165, 0.0090),
                 (0.0500, FRONT_AXLE + Vector((0, 0.010, 0)), 0.0125, 0.0072), (0.0500, FRONT_AXLE + Vector((0, -0.010, 0)), 0.0105, 0.0065),
                 (0.0500, FRONT_AXLE + Vector((0, -0.015, 0)), 0.0050, 0.0040)]
        far = (0, 2, 4, 6)
    elif steel:
        # A flat crown, two slim blades straight down the steering's line and raked forward at their ends, bright from there down.
        crown = on_head(0.727) + Vector((0, 0, 0.001))
        blade = [(0.0, crown, 0.0135, 0.0095), (0.0330, crown, 0.0135, 0.0095), (0.0435, crown + Vector((0, -0.012, 0.0005)), 0.0140, 0.0085),
                 (0.0445, crown + Vector((0, -0.120, -0.007)), 0.0128, 0.0078), (0.0465, Vector((0, 0.475, -0.4745)), 0.0108, 0.0072),
                 (0.0485, Vector((0, 0.400, -0.4910)), 0.0088, 0.0064), (0.0500, Vector((0, 0.355, -0.5120)), 0.0074, 0.0058), (0.0500, FRONT_AXLE, 0.0070, 0.0056)]
        far = (0, 2, 4, 7)
    else:
        k, flow = (0.72, -0.004) if kind == "climb" else (0.86, 0.010)
        blade = [(0.0, crown, 0.0215 * k + 0.003, 0.0170), (0.0220, crown + Vector((0, -0.0020, 0)), 0.0215 * k + 0.003, 0.0150), (0.0365, crown + Vector((0, -0.0170, 0)), 0.0215 * k, 0.0110),
                 (0.0430, crown + Vector((0, -0.0520, -0.003 + flow * 0.3)), 0.0195 * k, 0.0095), (0.0470, crown.lerp(FRONT_AXLE, 0.50) + Vector((0, 0, flow)), 0.0150 * k, 0.0080),
                 (0.0500, FRONT_AXLE + Vector((0, 0.010, 0)), 0.0115 * k, 0.0068), (0.0500, FRONT_AXLE + Vector((0, -0.009, 0)), 0.0105 * k, 0.0062)]
        far = (0, 2, 4, 6)
    if not best:
        blade = [blade[k] for k in (far if not near else [k for k in range(len(blade)) if k != 7 or steel])]
    shine = (lambda k: chrome if k >= len(blade) - (4 if near else 2) else fork_) if steel else (lambda k: fork_)
    forks(m, blade, shine, 6 if near and not best and kind != "aero" else sides, steps)
    if steel and near:                                              # the dropouts' tips, and the crown's sides in the lugs' paint
        for x in (-1, 1):
            lathe(m, FRONT_AXLE + X * 0.0445 * x, X * x, [(0, 0.0115), (0.011, 0.0115)], 12 if best else 6, lambda i: chrome)
            lug(m, crown + Vector((0.0437 * x, 0.004, 0)), Vector((0, -1, -0.03)), 0.0112, 0.026, fine, lug_, point=0.010, closed=True)
    # The seatpost, spreading at its head to carry the clamp.
    post_top, start = SEATPOST_TOP, on_seat(lip)
    if kind == "aero":
        post, bare = [(start - UP_SEAT * 0.02, 0.0085, 0.0185), (start.lerp(post_top, 0.70), 0.0085, 0.0185), (post_top, 0.0150, 0.0185)], "carbon"
    else:
        r, bare = {"steel": (0.0136, "metal"), "climb": (0.0118, "carbon"), "endurance": (0.0140, "carbon")}[kind]
        post = [(start - UP_SEAT * 0.02, r, r), (start.lerp(post_top, 0.80), r, r), (post_top, 0.0150, 0.0185)]
        if near:                                                    # the clamp that holds it, and its bolt behind
            lathe(m, start - UP_SEAT * 0.010, UP_SEAT, [(0, wide[0] + 0.001), (0.001, wide[0] + 0.0028), (0.0145, wide[0] + 0.0028), (0.0155, r)] if best else [(0, wide[0] + 0.0026), (0.0150, wide[0] + 0.0026)], fine, lambda i: lug_ if steel else "carbon")
        if best:
            bolt = start - UP_SEAT * 0.004 + Vector((0, 0, wide[0] + 0.0045))
            round_tube(m, [bolt - X * 0.009, bolt + X * 0.009], 0.0036, "metal", 6)
    if not best:
        post = [post[0], (post_top, 0.0140, 0.0185)] if kind == "aero" else [post[0], (post_top, post[0][1] + 0.0008, post[0][2] + 0.0012)]
    sweep(m, post if near else [post[0], (Vector((0, 1.004, 0.2465)), post[0][1] + 0.002, post[0][2])], bare, sides if kind == "aero" else fine)
    # The stem, to the bar at the same place in all of them.
    if kind == "aero" and near:
        # One piece with the bar: a rounded cap over the steerer, the stem flattening and spreading into the wing-shaped tops.
        cap = peak
        lid = [(cap, 0.0198, 0.0248), (cap + UP_HEAD * 0.012, 0.0195, 0.0240), (cap + UP_HEAD * 0.018, 0.0165, 0.0200), (cap + UP_HEAD * 0.0205, 0.0080, 0.0100)]
        sweep(m, lid if best else [lid[0], lid[1], (cap + UP_HEAD * 0.0195, 0.0140, 0.0170)], "carbon", sides)
        start = HEAD_TOP + UP_HEAD * 0.009
        run = STEM_END - start
        sweep(m, [(start, 0.0165, 0.0120), (start + run * 0.28, 0.0175, 0.0155), (start + run * 0.72, 0.0195, 0.0125), (start + run * 0.92, 0.0290, 0.0098), (STEM_END, 0.0400, 0.0070)],
              "carbon", sides)
    elif kind == "aero":
        prism(m, [HEAD_TOP, STEM_END], [(0.018, 0.020), (0.022, 0.015)], "carbon", sides)
    else:
        bright = "metal" if steel else "carbon"
        if steel:                                                   # a quill: up out of the headset, and level forward
            knee = on_head(0.9130)
            neck = [(on_head(0.892), 0.0112, 0.0112), (knee - UP_HEAD * 0.008, 0.0112, 0.0112), (knee + Vector((0, -0.0035, -0.0060)), 0.0118, 0.0125), (knee.lerp(STEM_END, 0.30), 0.0120, 0.0130), (STEM_END, 0.0125, 0.0130)]
            neck = neck if best else [neck[0], neck[2], neck[4]] if near else [(on_head(0.8980), 0.0130, 0.0130), neck[-1]]
            sweep(m, neck, bright, fine)
            if near:                                                # its bolt
                lathe(m, knee - UP_HEAD * 0.006, UP_HEAD, [(0, 0.0118), (0.012, 0.0112), (0.014, 0.0085), (0.0185, 0.0060)] if best else [(0, 0.0118), (0.015, 0.0095)], fine, lambda i: "carbon" if i > 1 else bright)
        else:                                                       # clamped round the steerer over a spacer or two, a cap on top
            base = on_head(max(crown_top, 0.868))
            if near:
                lathe(m, base, UP_HEAD, [(0, 0.0185), (0.008, 0.0185), (0.0085, 0.0172), (0.0095, 0.0185), (0.0175, 0.0185), (0.0180, 0.0160)] if kind == "climb" and best else [(0, 0.0185), (0.0180, 0.0175)] if kind == "climb" else [(0, 0.0190), (0.004, 0.0185)], fine, lambda i: "carbon")
            low = on_head(0.8975) if kind == "climb" else on_head(0.9150)
            if near:
                lathe(m, low - UP_HEAD * 0.0165, UP_HEAD, [(0, 0.0170), (0.002, 0.0190), (0.031, 0.0190), (0.033, 0.0170), (0.036, 0.0165), (0.0375, 0.0120)] if best else [(0, 0.0190), (0.031, 0.0190), (0.0370, 0.0130)], fine, lambda i: "carbon")
            sweep(m, [(low, 0.0150, 0.0150), (low.lerp(STEM_END, 0.5), 0.0142, 0.0145), (STEM_END, 0.0150, 0.0150)] if best else [(low, 0.0160, 0.0160), (STEM_END, 0.0160, 0.0160)], bright, fine)
        if near:                                                    # the clamp round the bar, and its face's bolts
            lathe(m, STEM_END - X * 0.024, X, [(0, 0.0195), (0.002, 0.0215), (0.046, 0.0215), (0.048, 0.0195)] if best else [(0, 0.0210), (0.048, 0.0210)], fine, lambda i: bright)
            if best:
                for x in (-0.014, 0.014):
                    lathe(m, STEM_END + Vector((x, 0, -0.018)), Vector((0, 0, -1)), [(0, 0.0036), (0.0055, 0.0036)], 6, lambda i: "metal" if not steel else "carbon")
    # A bottle in its cage on top of the down tube, inside the frame's main triangle, and on two of them one on the seat tube.
    off = Vector((0, -down.z, down.y)) * {"aero": 0.0685, "steel": 0.0560, "climb": 0.0590, "endurance": 0.0625}[kind]
    if not near:
        # The pack's: a plain bottle with a dark lid.
        lathe(m, BB + off, down, [(0.198, 0.034), (0.372, 0.036), (0.392, 0.029), (0.425, 0.012)], 5, lambda i: "carbon" if i else "bottle")
        return
    full = [(0.198, 0.030), (0.205, 0.0355), (0.290, 0.0355), (0.300, 0.0325), (0.322, 0.0325), (0.334, 0.0355),
            (0.372, 0.0350), (0.388, 0.0250), (0.392, 0.0290), (0.408, 0.0280), (0.414, 0.0120), (0.430, 0.0100)]
    if not best:                                                    # (the near bottle's waist is one ring, its foot square)
        full = [(0.198, 0.0340), (0.290, 0.0355), (0.311, 0.0325), (0.334, 0.0355), (0.372, 0.0350), (0.390, 0.0270), (0.408, 0.0280), (0.430, 0.0100)]
    hold = [(BB, down, off)]
    if kind == "endurance":
        hold.append((BB - UP_SEAT * 0.045, UP_SEAT, Vector((0, UP_SEAT.z, -UP_SEAT.y)) * 0.0570))
    for at, way, out in hold:
        lathe(m, at + out, way, full, 16 if best else 8, lambda i: "carbon" if i > len(full) - (5 if best else 4) else "bottle")
        for x in (-1, 1):                                           # the cage's arms, round either side of it
            cage = [at + way * 0.215 + out * 0.32, at + way * 0.235 + out * 0.75 + Vector((x * 0.036, 0, 0)),
                    at + way * 0.300 + out * 1.10 + Vector((x * 0.037, 0, 0)), at + way * 0.318 + out * 1.52 + Vector((x * 0.012, 0, 0))]
            round_tube(m, curve(cage, 3 if best else 1), 0.0032, "metal" if steel else "carbon", 4 if best else 3)
    brakes(m, best, {"steel": 0.0110, "climb": -0.0020, "endurance": 0.0080}.get(kind, 0.0))


def bike(m, detail, kind="aero"):
    """Everything on the bike that doesn't turn: what every design of it shares, and, with a `kind`, that frame in one paint."""
    if kind:
        frame(m, detail, kind, plain=True)
    sides = detail["tube"]
    if sides < 4:
        tube(m, STEM_END + Vector((-0.21, 0, 0)), STEM_END + Vector((0.21, 0, 0)), 0.014, "rubber", 3)
        for x in (-0.21, 0.21):                                     # the hoods, and the drops under them
            end = STEM_END + Vector((x, 0, 0))
            tube(m, end, end + Vector((0, 0.030, -0.105)), 0.017, "rubber", 3)
            tube(m, end + Vector((0, 0.010, -0.095)), end + Vector((0, -0.128, -0.010)), 0.014, "rubber", 3)
        saddle(m, detail)
        return
    near = detail["extras"]
    best = near and detail["sides"] > 12
    sides = max(sides, 8) if near else sides
    X = Vector((1, 0, 0))
    # The bottom bracket's shell with a bearing cup each side, and both wheels' axles, through hub and dropouts.
    if near:
        lathe(m, BB - X * 0.043, X, [(0, 0.028), (0.003, 0.0325), (0.083, 0.0325), (0.086, 0.028)] if best else [(0, 0.032), (0.086, 0.032)], 16 if best else 10, lambda i: "frame")
        lathe(m, BB - X * 0.050, X, [(0, 0.0185), (0.0015, 0.0205), (0.0985, 0.0205), (0.100, 0.0185)] if best else [(0, 0.020), (0.100, 0.020)], 14 if best else 8, lambda i: "carbon")
        for at, w in ((REAR_AXLE, 0.0720), (FRONT_AXLE, 0.0585)):
            lathe(m, at - X * w, X, [(0, 0.0055), (0.0015, 0.0075), (2 * w - 0.0015, 0.0075), (2 * w, 0.0055)] if best else [(0, 0.007), (2 * w, 0.007)], 10 if best else 6, lambda i: "metal")
    else:
        tube(m, BB - X * 0.040, BB + X * 0.040, 0.034, "frame", 3)
        tube(m, REAR_AXLE - X * 0.066, REAR_AXLE + X * 0.066, 0.009, "metal", 3)
    saddle(m, detail)
    # The bar's wing-shaped tops, which round off into the taped bar.
    if near:
        wing = [(0, 0.0190, 0.0100), (0.050, 0.0205, 0.0090), (0.105, 0.0205, 0.0088), (0.141, 0.0118, 0.0118), (0.150, 0.0115, 0.0115)]
        sweep(m, [(STEM_END - X * px, w, d) for px, w, d in wing[::-1]] + [(STEM_END + X * px, w, d) for px, w, d in wing[1:]], "carbon", sides, across=Vector((0, 0, 1)))
    else:
        prism(m, [STEM_END + Vector((-0.17, 0, 0)), STEM_END, STEM_END + Vector((0.17, 0, 0))],
              [(0.024, 0.008), (0.020, 0.010), (0.024, 0.008)], "carbon", sides, across=Vector((0, 0, 1)))
    for x in (-1, 1):
        top = STEM_END + X * 0.21 * x
        if near:
            drop = [STEM_END + X * 0.142 * x, STEM_END + Vector((x * 0.165, 0, 0)), STEM_END + Vector((x * 0.195, 0, -0.006)), top + Vector((0, 0, -0.030)),
                    top + Vector((0, -0.010, -0.075)), top + Vector((0, -0.055, -0.097)), top + Vector((0, -0.105, -0.075)),
                    top + Vector((0, -0.128, -0.020)), top + Vector((0, -0.132, 0.030))]
            path = curve(drop, 3 if best else 2)
            # (The bar's end plug rounds it off.)
            path = path + [path[-1] + Vector((0, -0.0002, 0.0030)), path[-1] + Vector((0, -0.0003, 0.0045))]
            prism(m, path, [(0.0125, 0.0125)] * (len(path) - 2) + [(0.0110, 0.0110), (0.0060, 0.0060)], "rubber", 8 if best else 6, across=Vector((x, 0, 1)))
            # The hood: a shaped rubber body running up off the bar to its rounded horn. The hands are fitted to it.
            sweep(m, [(top + Vector(p), w, d) for p, w, d in HOOD], "rubber", 10 if best else 8, 2 if best else 1)
            # The lever: a slim blade hung from a pivot inside the hood, curving down ahead of the drop.
            sweep(m, [(top + Vector((x * px, py, pz)), w, d) for px, py, pz, w, d in (LEVER if best else LEVER[:-1])], "carbon", 8 if best else 6, 2 if best else 1)
            continue
        tube(m, STEM_END + X * 0.16 * x, top + X * 0.004 * x, 0.0125, "rubber", sides)
        path = [top, top + Vector((0, 0, -0.075)), top + Vector((0, -0.055, -0.095)), top + Vector((0, -0.115, -0.065)),
                top + Vector((0, -0.135, 0.02))]
        prism(m, path, [(0.0125, 0.0125)] * 5, "rubber", sides)
        tube(m, top + Vector((0, 0.005, -0.060)), top + Vector((0, 0.050, -0.118)), 0.019, "rubber", sides, r_b=0.014)   # hood
        tube(m, top + Vector((0, 0.034, -0.110)), top + Vector((0, -0.105, -0.104)), 0.008, "carbon", 3, r_b=0.006)     # lever
    if not near:
        # The pack's: the chain's two runs, the cassette's face and the mech's cage.
        cog, low = REAR_AXLE + X * COG_X, REAR_AXLE + Vector((COG_X, TENSION.y - 0.018, TENSION.z))
        for a, b in ((cog + Vector((0, 0.042, 0)), BB + Vector((RING_X, RING_R, 0))), (low, BB + Vector((RING_X, -RING_R, 0)))):
            tube(m, a, b, 0.0050, "metal", 3)
        m.face([here(REAR_AXLE + Vector((0.046, 0.048 * math.cos(t), 0.048 * math.sin(t)))) for t in (math.pi * k / 3 for k in range(6))], "metal", both=True)
        tube(m, REAR_AXLE + X * 0.060, low + Vector((0.004, -0.006, 0)), 0.011, "carbon", 3)
        return
    drivetrain(m, best)
    back_brake(m, best)


# The hood from the bar to its horn, and the brake lever (x outwards), both from where the bar turns forward (0.21 m out
# from the stem's end): (point, half-width, half-depth). Its middle runs where it always has: the hands are on it.
HOOD = [((0, 0.000, -0.040), 0.0128, 0.0130), ((0, 0.004, -0.050), 0.0160, 0.0165), ((0, 0.020, -0.082), 0.0160, 0.0175), ((0, 0.040, -0.108), 0.0170, 0.0210),
        ((0, 0.052, -0.122), 0.0155, 0.0190), ((0, 0.0570, -0.1285), 0.0115, 0.0140), ((0, 0.0590, -0.1312), 0.0045, 0.0055)]
LEVER = [(0.000, 0.030, -0.110, 0.0050, 0.0065), (0.000, 0.000, -0.1255, 0.0058, 0.0062), (0.0015, -0.038, -0.1290, 0.0066, 0.0048),
         (0.005, -0.076, -0.1190, 0.0064, 0.0042), (0.009, -0.103, -0.1030, 0.0050, 0.0038), (0.010, -0.107, -0.1000, 0.0020, 0.0018)]


def lathe(m, at, axis, profile, sides, paint_of):
    """A turned shape: `profile` is (distance along `axis` from `at`, radius) (the app's coordinates)."""
    axis = axis.normalized()
    u = axis.cross(Vector((1, 0, 0)) if abs(axis.x) < 0.9 else Vector((0, 1, 0))).normalized()
    v = axis.cross(u)
    loft(m, [[here(at + axis * d + (u * math.cos(2 * math.pi * j / sides) + v * math.sin(2 * math.pi * j / sides)) * max(r, 0.0005))
              for j in range(sides)] for d, r in profile], lambda i, j: paint_of(i))


RING_R, RING_X, COG_X = 0.107, 0.059, 0.0437                        # the chainring's pitch and line, and the cog's the chain is on


def cassette(best):
    """The sprockets, largest first: (its inner face from the wheel's middle, its thickness, its radius). They sit between
    the spokes and the dropout, and the last but two (the near rider's third of four) is in the chain's line."""
    cogs = 8 if best else 4
    pitch = 0.027 / cogs
    return [(0.026 + pitch * k, pitch * 0.55, 0.052 - 0.026 * k / (cogs - 1)) for k in range(cogs)]


GUIDE, TENSION = Vector((COG_X, -0.076, 0.004)), Vector((COG_X, -0.139, -0.013))      # the mech's two wheels, from the rear axle


def chain_path(best):
    """Round the front of the chainring, back along the bottom to the mech's wheels, over the cassette and forward along the
    top: the middle of the chain, in the app's coordinates."""
    def arc(centre, r, x, first, last, n):
        return [centre + Vector((x, r * math.sin(math.radians(a)), r * math.cos(math.radians(a))))
                for a in (first + (last - first) * k / n for k in range(n + 1))]
    n = 2 if best else 1
    path = arc(BB, RING_R, RING_X, 92, 268, 9 * n)                                   # (0 degrees the back, 180 the front)
    path += arc(REAR_AXLE + Vector((0, TENSION.y, TENSION.z)), 0.018, COG_X, -92, 28, 3 * n)
    path += arc(REAR_AXLE + Vector((0, GUIDE.y, GUIDE.z)), 0.018, COG_X, 205, 160, n)
    cog = min(cassette(best), key=lambda c: abs(c[0] + c[1] / 2 - COG_X))[2]
    path += arc(REAR_AXLE, cog + 0.0010, COG_X, -98, 88, 6 * n)
    return path


def drivetrain(m, best):
    """The chain, the cassette and the rear mech (the chainrings turn with the crank)."""
    path = chain_path(best)
    path.append(path[0])
    if best:
        # Link by link, the outer plates wider than the inner.
        gone = [0.0]
        for a, b in zip(path, path[1:]):
            gone.append(gone[-1] + (b - a).length)
        links = 2 * round(gone[-1] / 0.0254)
        even, k = [], 0
        for i in range(links):
            d = gone[-1] * i / links
            while gone[k + 1] < d:
                k += 1
            even.append(path[k].lerp(path[k + 1], (d - gone[k]) / (gone[k + 1] - gone[k])))
        path = even
    else:
        path.pop()
    rings, n = [], len(path)
    for k, p in enumerate(path):
        ahead = (path[(k + 1) % n] - path[k - 1]).normalized()
        up = Vector((1, 0, 0)).cross(ahead).normalized()
        wide, deep = ((0.0042, 0.0045) if k % 2 else (0.0026, 0.0036)) if best else (0.0034, 0.0042)
        rings.append([here(p + Vector((x * wide, 0, 0)) + up * y * deep) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    loft(m, rings, lambda i, j: "metal", closed=True)
    # The cassette: sprockets stepping down away from the wheel, and the ring that locks them on.
    profile = []
    for x, wide, r in cassette(best):
        profile += [(x, r), (x + wide, r)] + ([(x + wide * 1.1, r - 0.007)] if best else [])
    lathe(m, REAR_AXLE, Vector((1, 0, 0)), profile + [(0.0545, 0.013), (0.0585, 0.011)], 18 if best else 12, lambda i: "metal")
    # The mech: its body from the dropout, a cage plate each side of two small wheels.
    guide, tension = REAR_AXLE + GUIDE, REAR_AXLE + TENSION
    for at in (guide, tension):
        lathe(m, at - Vector((0.003, 0, 0)), Vector((1, 0, 0)), [(0, 0.0155), (0.006, 0.0155)], 12 if best else 8, lambda i: "rubber")
    for x in ((-0.0065, 0.0065) if best else (0.0065,)):
        e = (tension - guide).normalized() * 0.012
        prism(m, [guide - e + Vector((x, 0, 0)), guide + Vector((x, 0, 0)), tension + Vector((x, 0, 0)), tension + e + Vector((x, 0, 0))],
              [(0.0012, 0.004), (0.0016, 0.013), (0.0016, 0.012), (0.0012, 0.004)], "carbon", 6 if best else 4)
    prism(m, [REAR_AXLE + Vector((0.066, -0.012, 0.004)), REAR_AXLE + Vector((0.074, -0.036, 0.030)), guide + Vector((0.020, 0.010, 0.014)),
              guide + Vector((0.008, 0, 0))], [(0.006, 0.010), (0.009, 0.014), (0.008, 0.013), (0.004, 0.008)], "carbon", 8 if best else 5)


def caliper(m, best, at, way, hose):
    """A disc brake's caliper astride its disc, with the last of its hose coming out of the frame. (The rest runs inside, from the bars down.)"""
    around, steps = (10, 2) if best else (6, 1)
    body = [(-0.025, 0.0080, 0.0065), (-0.021, 0.0125, 0.0115), (0.006, 0.0130, 0.0130), (0.019, 0.0115, 0.0105), (0.024, 0.0070, 0.0060)]
    body = body if best else body[:2] + body[3:]
    sweep(m, [(at + way * d, w, h) for d, w, h in body], "carbon", around)
    round_tube(m, curve(hose, steps), 0.0028, "rubber", 5 if best else 3)


def brakes(m, best, back=0.0):
    """The front one, bolted to the back of the fork's left blade, `back` metres further back than the aero fork's."""
    at = FRONT_AXLE + Vector((0, 0, back))
    caliper(m, best, at + Vector((-0.0440, 0.0660, 0.0260)), Vector((0, 1, 0.16)).normalized(),
            [at + Vector((-0.0475, 0.1780, 0.0280)), at + Vector((-0.0470, 0.1480, 0.0405)), at + Vector((-0.0455, 0.1160, 0.0365)), at + Vector((-0.0450, 0.0820, 0.0300))])


def back_brake(m, best):
    """The rear one, on top of the left chainstay."""
    caliper(m, best, REAR_AXLE + Vector((-0.0460, 0.0170, -0.0680)), Vector((0, -0.09, -1)).normalized(),
            [REAR_AXLE + Vector((-0.0520, -0.0170, -0.1500)), REAR_AXLE + Vector((-0.0505, 0.0060, -0.1280)), REAR_AXLE + Vector((-0.0475, 0.0160, -0.1080)), REAR_AXLE + Vector((-0.0460, 0.0170, -0.0850))])


# The saddle, nose to tail: (z, half-width, top, how deep its sides are). 0.28 m long and 0.144 m across at the sit bones,
# its nose narrow enough for the thighs to pass; the top dips a little before them and kicks up behind.
SADDLE = [(0.0660, 0.0075, 1.0030, 0.0110), (0.0710, 0.0145, 1.0078, 0.0190), (0.0820, 0.0185, 1.0100, 0.0240), (0.1200, 0.0200, 1.0118, 0.0260),
          (0.1650, 0.0235, 1.0126, 0.0255), (0.2050, 0.0325, 1.0135, 0.0245), (0.2450, 0.0500, 1.0148, 0.0245), (0.2800, 0.0660, 1.0160, 0.0240),
          (0.3100, 0.0720, 1.0168, 0.0230), (0.3300, 0.0650, 1.0165, 0.0200), (0.3410, 0.0470, 1.0148, 0.0150), (0.3455, 0.0240, 1.0120, 0.0090)]
RAIL_X, RAIL_Y, RAIL_R = 0.022, 0.9730, 0.0036


def saddle(m, detail, rails=True):
    """The saddle: a padded top rolling over into a shell hollow underneath, on two rails that run from its nose, level
    through the clamp on the seatpost, to its tail. The pack's is a plain pad its post runs up into, and the distance's a wedge."""
    if detail["face"] is None:
        loft(m, [[here(Vector((x * w, y, z))) for x, y in ((-1, 1.000), (1, 1.000), (1, 1.016), (-1, 1.016))] for z, w in ((0.072, 0.022), (0.344, 0.066))],
             lambda i, j: "saddle")
        return
    near = detail["extras"]
    best = near and detail["sides"] > 12
    rows = SADDLE if near else [SADDLE[k] for k in (1, 4, 6, 8, 10)]
    if best:                                                        # twice as many rows, eased between
        rows = [(a.x, a.y, b.x, b.y) for a, b in zip(curve([Vector((r[0], r[1], 0)) for r in SADDLE], 2), curve([Vector((r[2], r[3], 0)) for r in SADDLE], 2))]
    rings = []
    for z, w, top, deep in rows:
        def over(u):                                                # the padded top, rolling over towards the edge
            return top - deep * 0.55 * abs(u) ** 3
        hollow = min(0.0180, deep * 0.75)
        if not near:
            half = [(0.60 * w, over(0.60)), (w, over(1)), (0.92 * w, top - deep)]
        else:
            u = (min(0.0100 / w, 0.38), 0.45, 0.68, 0.87) if best else (0.50, 0.82)
            half = [(k * w, over(k)) for k in u] + [(w, over(1)), (0.94 * w, top - deep), (0.60 * w, top - hollow)]
            if best:                                                # a channel down the middle of the pad, for relief
                sunk = 0.0040 * math.sin(math.pi * min(max((z - 0.115) / 0.205, 0), 1)) ** 0.5
                half = [(min(0.0050, 0.20 * w), top - sunk)] + half
        ring = [Vector((x, y, z)) for x, y in half]
        ring += [Vector((-p.x, p.y, z)) for p in ring[::-1]]
        if near:
            ring.append(Vector((0, top - (sunk if best else 0), z)))
        rings.append([here(p) for p in ring])
    under = len(half) - 2
    loft(m, rings, lambda i, j: "carbon" if near and under <= j <= under + 2 else "saddle")
    if rails and near:
        saddle_clamp(m, best)


def saddle_clamp(m, best):
    """The rails under the saddle, and the clamp on the post's head that grips them: a cradle below and a plate above,
    drawn together by a bolt in front and one behind."""
    for x in (-1, 1):
        rail = [(0.0110, 1.0020, 0.0900), (0.0150, 0.9860, 0.1250), (RAIL_X, RAIL_Y, 0.1750), (RAIL_X, RAIL_Y, 0.2800), (0.0290, 0.9850, 0.3060), (0.0370, 1.0070, 0.3220)]
        sweep(m, [(Vector((px * x, y, z)), RAIL_R, RAIL_R) for px, y, z in rail], "metal", 6 if best else 4, 2 if best else 1)
    middle, wide = SEATPOST_TOP.z, RAIL_X + RAIL_R + 0.0025
    # (The post's head tops out inside the cradle; the cradle's top and the plate's underside meet round the rails.)
    for low, high, long in ((-0.0125, 0.0002, 0.0225), (0.0002, 0.0085, 0.0190)):
        ends = [here(Vector((x * wide, RAIL_Y + y, middle - x * long))) for x, y in ((-1, low), (1, high))]
        m.box(ends[0], ends[1], "carbon", bevel=0.0035 if best else 0)
    for z in (-0.0125, 0.0125):
        lathe(m, Vector((0, RAIL_Y - 0.0090, middle + z)), Vector((0, 1, 0)), [(0, 0.0036), (0.0200, 0.0036)], 6 if best else 4, lambda i: "metal")


def spindles(m, sides):
    """The end of a pedal's spindle standing out of each crank arm, inside the pedal while a foot is on it: what's left
    to see when the foot is down on the road."""
    for way in (1, -1):
        m.cylinder((way * 0.080, 0, way * CRANK), (way * 0.112, 0, way * CRANK), 0.0070, sides, "metal")


def crank(m, detail):
    """Chainrings and both arms, about the bottom bracket's axle (x). The right arm points up."""
    around = detail["ring"]
    if not detail["extras"]:
        m.cylinder((0.056, 0, 0), (0.062, 0, 0), 0.105, around, "carbon")
        m.cylinder((-0.092, 0, 0), (0.092, 0, 0), 0.014, 3 if detail["face"] else 4, "metal")
        m.box((0.071, -0.016, -0.022), (0.090, 0.016, CRANK + 0.022), "carbon")
        m.box((-0.090, -0.016, -CRANK - 0.022), (-0.071, 0.016, 0.022), "carbon")
        spindles(m, 3)
        return
    best = around > 24

    def ring_at(outer, inner, x0, x1, paint, teeth):
        """A chainring: a flat ring, its rim cut into teeth in the detailed version."""
        rings = []
        for k in range(around):
            a = 2 * math.pi * k / around
            r = outer - (0.004 if teeth and k % 2 else 0)
            rings.append([Vector((x, q * math.cos(a), q * math.sin(a))) for q, x in ((r, x0), (r, x1), (inner, x1), (inner, x0))])
        loft(m, rings, lambda i, j: "metal" if j == 0 else paint, closed=True)
    ring_at(0.1055, 0.080, 0.0565, 0.0615, "carbon", best)
    ring_at(0.080, 0.060, 0.0475, 0.0520, "metal", best)
    for k in range(4):                                              # the spider
        a = math.radians(45 + 90 * k)
        way = Vector((0, math.sin(a), math.cos(a)))
        prism(m, [Vector((0.066, 0, 0)) + way * 0.012, Vector((0.058, 0, 0)) + way * 0.068, Vector((0.0600, 0, 0)) + way * 0.090],
              [(0.006, 0.018), (0.0075, 0.010), (0.003, 0.008)], "carbon", 6 if best else 4)
    lathe(m, Vector((-0.092, 0, 0)), Vector((1, 0, 0)), [(0, 0.012), (0.002, 0.014), (0.182, 0.014), (0.184, 0.012)] if best else [(0, 0.013), (0.184, 0.013)], 14 if best else 8, lambda i: "metal")
    for way in (1, -1):
        def on(x, y):
            return Vector((x * way, y * way, 0))
        arm = [(on(0.0790, -0.024), 0.004, 0.008), (on(0.0785, -0.018), 0.010, 0.019), (on(0.0790, 0), 0.0115, 0.022), (on(0.0800, 0.060), 0.0095, 0.0155),
               (on(0.0815, CRANK - 0.012), 0.0085, 0.0145), (on(0.0815, CRANK + 0.012), 0.0080, 0.0135), (on(0.0815, CRANK + 0.020), 0.004, 0.006)]
        sweep(m, arm if best else [arm[k] for k in (0, 2, 3, 5, 6)], "carbon", 12 if best else 8)
    spindles(m, 8 if best else 5)


# The name on the rims (a made-up maker's), in straight strokes across a letter one wide and one high: upright or slanting ones
# from the bottom to the top, and level ones.
RIM_NAME = "VELORA"
STROKES = {"V": [((0.5, 0), (0, 1)), ((0.5, 0), (1, 1))], "E": [((0, 0), (0, 1)), ((0, 0), (1, 0)), ((0, 0.5), (0.8, 0.5)), ((0, 1), (1, 1))],
           "L": [((0, 0), (0, 1)), ((0, 0), (1, 0))], "O": [((0, 0), (0, 1)), ((1, 0), (1, 1)), ((0, 0), (1, 0)), ((0, 1), (1, 1))],
           "R": [((0, 0), (0, 1)), ((1, 0.5), (1, 1)), ((0, 1), (1, 1)), ((0, 0.5), (1, 0.5)), ((1, 0), (0.35, 0.5))],
           "A": [((0, 0), (0.5, 1)), ((1, 0), (0.5, 1)), ((0.25, 0.32), (0.75, 0.32))]}


def lettering(m):
    """The rims' name, twice round each side, a hair off the rim. Each corner's `u` says which edge of its stroke it's on: the app
    smears them round with the spokes as the wheel turns."""
    layer = m.bm.loops.layers.uv.verify()
    wide, gap, thick, low, high = 0.0100, 0.0053, 0.0040, 0.2865, 0.2998
    for side in (-1, 1):
        for turn in (0, math.pi):
            def at(s, h):
                r = low + (high - low) * h
                a = turn + s / 0.288
                return Vector((side * (0.0108 + 0.0024 * (r - 0.281) / 0.023 + 0.0013), side * r * math.sin(a), r * math.cos(a)))
            for k, letter in enumerate(RIM_NAME):
                x = (k - (len(RIM_NAME) - 1) / 2) * (wide + gap) - wide / 2
                for (x0, y0), (x1, y1) in STROKES[letter]:
                    a, b = x + x0 * wide, x + x1 * wide
                    if y0 == y1:
                        t = 0.12
                        y = min(max(y0, t), 1 - t)
                        quad = [(a, y - t), (b, y - t), (b, y + t), (a, y + t)]
                    else:
                        t = thick / 2
                        quad = [(a - t, y0), (a + t, y0), (b + t, y1), (b - t, y1)]
                    # (Read from outside: along the text is ahead on the right, and back on the left.)
                    f = m.bm.faces.new([m.bm.verts.new(at(*c)) for c in quad])
                    f.material_index = m.index["rim_text"]
                    for corner, u in zip(f.loops, (0.25, 0.75, 0.75, 0.25)):
                        corner[layer].uv = (u, 0.5)


def wheel(m, detail):
    """A wheel about its axle (x): tyre, a deep carbon rim with a coloured band round its inner edge, bladed spokes, hub and brake disc."""
    around, fine = detail["wheel"], detail["sides"] > 12

    def ring_of(profile):
        rings = []
        for k in range(around):
            a = 2 * math.pi * k / around
            rings.append([Vector((x, r * math.cos(a), r * math.sin(a))) for r, x in profile])
        return rings

    if detail["face"] is None:
        # In the distance: a tyre and a deep rim in one, open in the middle.
        loft(m, ring_of([(WHEEL_R, 0.0), (0.318, 0.013), (0.268, 0.0), (0.318, -0.013)]), lambda i, j: "rubber" if j in (0, 3) else "rim", closed=True)
        return
    if detail["extras"]:
        # The tyre's round outside, and the 55 mm deep carbon rim it sits on, U-shaped: one skin, and no track worn round it
        # for a rim brake, as the brakes are discs.
        bend = [math.radians(-120 + 240 * j / (detail["tyre"] - 1)) for j in range(detail["tyre"])] if fine else [math.radians(a) for a in (-120, -34, 34, 120)]
        tyre = [(WHEEL_R - 0.0136 + 0.0136 * math.cos(t), 0.0136 * math.sin(t)) for t in bend]
    else:
        # The pack's, one skin too, with fewer turns to it.
        half = [(0.3060, 0.0130), (0.2850, 0.0104)]
        tyre = [(WHEEL_R, 0.0), *half, (0.2620, 0.0), *((r, -x) for r, x in half[::-1])]
    bands = ("rubber", "rim_wall", "rim_stripe", "rim_stripe", "rim_wall", "rubber")
    if detail["extras"]:
        rim = [(0.301, 0.0132), (0.291, 0.0128), (0.281, 0.0108), (0.262, 0.0), (0.281, -0.0108), (0.291, -0.0128), (0.301, -0.0132)]
        if not fine:
            rim = rim[:1] + rim[2:5] + rim[6:]
        first = len(tyre) - 1
        bands = ("rubber",) * first + tuple("rim_stripe" if r + q < 0.550 else "rim_wall" if r + q > 0.610 else "rim" for (r, _), (q, _) in zip([tyre[-1]] + rim, rim + [tyre[0]]))
        tyre += rim
    loft(m, ring_of(tyre), lambda i, j: bands[j], closed=True)
    if detail["extras"]:
        lettering(m)
    # The hub, a flange each side for the spokes. (The right one is further in, to leave room for the cassette behind it.)
    left, right = -0.0310, 0.0215
    if detail["extras"]:
        hub = [(-0.0430, 0.0100), (-0.0400, 0.0155), (left - 0.0025, 0.0200), (left + 0.0015, 0.0200), (left + 0.0060, 0.0125), (right - 0.0050, 0.0125),
               (right - 0.0015, 0.0200), (right + 0.0020, 0.0200), (right + 0.0060, 0.0130), (0.0430, 0.0110)]
        lathe(m, Vector((0, 0, 0)), Vector((1, 0, 0)), [hub[k] for k in (0, 3, 4, 5, 7, 9)], 10 if fine else 6, lambda i: "metal")
    else:
        m.cylinder((-0.050, 0, 0), (0.050, 0, 0), 0.018, 3, "metal")
        # The brake disc on the left: a flat ring in among the spokes that hold it, seen from both sides.
        for way in (1, -1):
            disc = [[m.bm.verts.new((-0.0240, r * math.cos(way * 2 * math.pi * k / 7), r * math.sin(way * 2 * math.pi * k / 7))) for r in (0.080, 0.060)]
                    for k in range(7)]
            for (a, b), (d, c) in zip(disc, disc[1:] + disc[:1]):
                m.bm.faces.new((a, b, c, d)).material_index = m.index["metal"]
    for k in range(detail["spokes"]):
        # Laced crossed: each spoke leaves its flange to one side, pulling the hub round.
        a = 2 * math.pi * k / detail["spokes"]
        side, lean = right if k % 2 else left, 1.05 if k // 2 % 2 else -1.05
        if not detail["extras"]:
            lean = 0
        edge = Vector((0, math.cos(a), math.sin(a))) * 0.268
        hub = Vector((0, math.cos(a + lean), math.sin(a + lean))) * 0.0180 + Vector((side, 0, 0))
        across = Vector((1, 0, 0)).cross(edge - hub).normalized() * (0.0026 if detail["extras"] else 0.003)
        m.face([hub - across, edge - across, edge + across, hub + across], "metal", both=True)
    if fine:                                                        # the valve, between two spokes
        a = math.pi / detail["spokes"]
        out = Vector((0, math.cos(a), math.sin(a)))
        m.cylinder(out * 0.222, out * 0.268, 0.0026, 4, "metal", r_b=0.0032)
    if detail["extras"]:
        # The brake disc on the left: a thin ring on five arms, open between them.
        turn = 28 if fine else 12
        loft(m, [[Vector((x, r * math.cos(2 * math.pi * k / turn), r * math.sin(2 * math.pi * k / turn))) for r, x in ((0.080, -0.0385), (0.064, -0.0370), (0.064, -0.0400))]
                 for k in range(turn)], lambda i, j: "metal", closed=True)
        for k in range(5):
            a = 2 * math.pi * k / 5
            out, across = Vector((0, math.cos(a), math.sin(a))), Vector((0, -math.sin(a), math.cos(a))) * 0.005
            m.face([out * 0.012 + across * 1.6 + Vector((-0.0385, 0, 0)), out * 0.066 + across + Vector((-0.0385, 0, 0)),
                    out * 0.066 - across + Vector((-0.0385, 0, 0)), out * 0.012 - across * 1.6 + Vector((-0.0385, 0, 0))], "metal", both=True)


# MARK: Putting it together

# Three riders (triangles with the bike and both wheels): yours and anyone within about 15 m (14,000), the pack
# beyond that (2,500), and the distance past about 60 m (500). The wheels are the roundest thing on a bike, and the
# first to show their corners.
FULL = dict(face=("male", 720), ear=6, arm=8, hem=True, finger=7, sides=12, step=0.042, cap=(0.38, 0.75, 0.97), torso=20, helmet=28, neck=10, shoe=8,
            tube=8, ring=20, wheel=42, tyre=4, spokes=18, space=(16, 9), extras=True)
PACK = dict(face=("male", 124), ear=4, arm=5, hem=True, sides=6, step=0.110, cap=(0.7,), torso=8, helmet=8, neck=5, shoe=6,
            tube=4, ring=9, wheel=23, tyre=3, spokes=6, space=(8, 5), extras=False)
DISTANT = dict(face=None, ear=3, arm=3, sides=3, step=0.220, cap=(0.8,), torso=6, helmet=6, neck=4, shoe=4,
               tube=3, ring=8, wheel=12, tyre=3, spokes=0, space=(6, 4), extras=False)


def crease(detail, near):
    """The sharpest turn (degrees) shaded round: `near` close to; with fewer sides to a limb, the turn from side to side
    is sharper, and still has to read as round."""
    return near if detail["extras"] else 76 if detail["face"] else 125


def model(name, detail):
    m = kit.Model(name, PAINTS)
    head(m, detail)
    torso(m, detail)
    arms(m, detail)
    m.part("body", crease=crease(detail, 60))
    settle(m, detail)
    space_helmet(m, detail)
    m.part("space_helmet", crease=60)
    # The helmets, a part each: the app puts one of them on with the body (RiderModel.level).
    for kind in HELMETS:
        helmet(m, detail, kind)
        m.part("helmet_" + kind, crease=crease(detail, 42))
        polish(m, "helmet_" + kind)
    bike(m, detail, None)
    m.part("bike", crease=62)
    # The frames, a part each: the app puts one of them on, as it does the helmets.
    for kind in FRAMES:
        frame(m, detail, kind)
        m.part("frame_" + kind, crease=62)
    wheel(m, detail)
    m.part("wheel", crease=62)
    crank(m, detail)
    m.part("crank", crease=50)
    for side, tag in ((-1, "L"), (1, "R")):
        limb(m, THIGH, simpler(THIGH_TABLE, detail), THIGH_BUMPS + (SHORTS_FOLDS if detail["extras"] else []), THIGH_BANDS, detail, medial=side, caps=(0.083 if detail["face"] else 0.030, 0.051),
             pattern=shorts_panel if detail["face"] else None, seated_side=side)
        m.part("thigh_" + tag, crease=crease(detail, 60))
        shade(m.parts["thigh_" + tag], ("shorts", "shorts_side"), about_joint(Vector((0, 0, 0)), 0.086, 0.118))
        shade(m.parts["thigh_" + tag], "skin", about_joint(Vector((0, 0, THIGH)), 0.060, 0.086, 0.25))
        limb(m, SHIN, SHIN_TABLE, SHIN_BUMPS, SHIN_BANDS, detail, medial=side, caps=(0.051, SHIN_END), end=SHIN_ROUND)
        m.part("shin_" + tag, crease=crease(detail, 60))
        shade(m.parts["shin_" + tag], "skin", about_joint(Vector((0, 0, 0)), 0.060, 0.086, 0.25))
        shoe(m, side, detail)
        m.part("shoe_" + tag, crease=crease(detail, 75))
        settle_ankle(m, "socks", detail, tag)
    return m


def pose(crank_angle):
    """Stands the parts where the app would at this crank angle, for the previews."""
    import bpy

    def stand(parts):
        if "space_helmet" in parts:
            parts["space_helmet"].hide_render = True
        for kind in list(HELMETS)[1:]:
            if "helmet_" + kind in parts:
                parts["helmet_" + kind].hide_render = True
        for kind in FRAMES[1:]:
            if "frame_" + kind in parts:
                parts["frame_" + kind].hide_render = True
        parts["wheel"].matrix_world = placed(Matrix.Translation(REAR_AXLE))
        front = parts["wheel"].copy()
        bpy.context.scene.collection.objects.link(front)
        front.matrix_world = placed(Matrix.Translation(FRONT_AXLE))
        parts["crank"].matrix_world = placed(Matrix.Translation(BB) @ Matrix.Rotation(crank_angle, 4, 'X'))
        for side, tag in ((-1, "L"), (1, "R")):
            thigh, shin, foot = leg(side, crank_angle)
            parts["thigh_" + tag].matrix_world = placed(thigh)
            parts["shin_" + tag].matrix_world = placed(shin)
            parts["shoe_" + tag].matrix_world = placed(foot)
    return stand


VIEWS = {
    "profile": (30, 0, 0.9),
    "rear": ((1.5, -3.6, 1.7), (0, 0.05, 0.85)),
    "front": ((2.0, 3.4, 1.5), (0, 0, 0.85)),
    "legs": ((0.55, -1.7, 0.55), (0.02, 0.0, 0.55)),
    "back": ((0.0, -2.2, 1.75), (0, 0.15, 1.15)),
    "side-legs": ((2.0, -0.1, 0.6), (0, -0.1, 0.6)),
    "face": ((0.30, 1.02, 1.55), (0, 0.42, 1.50)),
    "face-side": ((0.75, 0.52, 1.50), (0, 0.42, 1.50)),
    "face-front": ((0.0, 1.1, 1.62), (0, 0.42, 1.50)),
    "neck": ((1.1, 0.25, 1.38), (0, 0.38, 1.45)),
    "neck-under": ((0.45, 0.85, 1.15), (0, 0.40, 1.42)),
    "neck-behind": ((0.5, -0.35, 1.75), (0, 0.38, 1.45)),
}


def counted(m):
    """Prints what one whole rider costs: every part, the wheel twice, the space helmet left out."""
    total = sum(len(o.data.polygons) for name, o in m.parts.items() if name != "space_helmet" and name[7:] not in list(HELMETS)[1:] and name[6:] not in FRAMES[1:]) + len(m.parts["wheel"].data.polygons)
    print(f"{m.name}: {total} triangles as ridden (both wheels, no space helmet)")
    return m


# The light on a leg that its few corners can't carry in their shape, as shares of its colour: under the kneecap and round it,
# the fold behind the knee, the turn under the calf's two heads and the hollow above the heel. Wide enough to have no edge.
LEG_SHADE = {
    False: [Bump(0.008, 0, 0.026, 42, 0.08), Bump(0.056, 0, 0.026, 85, -0.18), Bump(0.016, 180, 0.042, 72, -0.27), Bump(0.105, 180, 0.050, 75, 0.12),
            Bump(0.226, 180, 0.046, 95, -0.26), Bump(0.150, 0, 0.090, 50, 0.04), Bump(0.120, 92, 0.110, 40, -0.12), Bump(0.130, 268, 0.090, 34, -0.07)],
    True: [Bump(0.440, 180, 0.050, 72, -0.27), Bump(0.345, 180, 0.020, 120, -0.14), Bump(0.345, 0, 0.018, 100, -0.12), Bump(0.400, 0, 0.024, 80, -0.13),
           Bump(0.447, 0, 0.026, 42, 0.08)],
}
# The shorts' folds where the hip and the knee bend them, a light one beside a dark one, as shares of their colour.
SHORTS_SHADE = [Fold((0.070, 318), (0.045, 402), 0.017, -0.28, 0.0015), Fold((0.105, 325), (0.082, 410), 0.017, 0.17, 0.0015),
                Fold((0.140, 330), (0.120, 405), 0.017, -0.20, 0.0015), Fold((0.272, 140), (0.250, 225), 0.016, -0.26, 0.0012),
                Fold((0.240, 135), (0.222, 230), 0.016, 0.15, 0.0012), Fold((0.205, 145), (0.186, 235), 0.018, -0.19, 0.0012)]
# And over the seat: how high each starts at the seam (metres), how steeply it rises to the side, and its share.
SEAT_SHADE = [(1.030, 0.42, -0.22), (1.062, 0.50, 0.14), (1.094, 0.55, -0.18), (1.128, 0.50, 0.08), (1.165, 0.30, -0.12)]

HIDDEN, HIDDEN_SKIN = 0.50, {"body": 0.62, "leg": 0.74}             # how dark the deepest fold or crack gets (of its light)
OPEN_AT = 0.30                                                      # how far off (metres) something stops shading what it faces


# The jersey over the back, as shares of its colour: light on the shoulder blades and dark under them, down the spine between
# them, in the small of the back and under the arms, and where the hem pulls in.
BACK_SHADE = [Bump(0.085, 52, 0.050, 24, 0.14), Bump(0.185, 58, 0.034, 28, -0.22), Bump(0.13, 90, 0.10, 12, -0.20), Bump(0.36, 90, 0.10, 14, -0.15),
              Bump(0.17, 8, 0.075, 22, -0.18), Bump(0.29, 34, 0.018, 34, -0.12), Bump(0.322, 28, 0.016, 36, 0.06), Bump(0.352, 38, 0.016, 32, -0.10),
              Bump(0.488, 90, 0.014, 95, -0.12), Bump(0.30, 270, 0.30, 60, -0.10)]


def jersey_shade(p):
    d = TO_APP @ p - SHOULDER
    t = min(max(d.dot(SPINE), 0), TRUNK_LONG)
    round_ = math.degrees(math.atan2(d.dot(BACKWARD) - smooth(TRUNK_TABLE, t)[4], abs(d.x)))
    # (On the sleeves it fades: they're lit by their own shape.)
    on = min(max(1 - (trunk_field(p) - 0.012) / 0.03, 0), 1)
    return min(max(1 + 1.9 * on * sum(b.height(t, round_) for b in BACK_SHADE), 0.54), 1.22)


def tints(m, part):
    """What the light does to each corner of a part besides its paint: (red, green, blue) to multiply it by, by paint and
    place. Skin reads as one colour: a touch redder where the blood is near (knees, elbows, knuckles, cheeks, nose, ears), as
    brown all along a limb, and hardly darker in the hollows between the muscles, or from behind it's streaks. Cloth can take more."""
    WARM, RUDDY, TAN = (1.02, 0.95, 0.93), (1.05, 0.86, 0.82), (0.95, 0.92, 0.89)

    def bell(d, wide):
        return math.exp(-(d / wide) ** 2)

    def by(*steps):
        out = [1.0, 1.0, 1.0]
        for colour, amount in steps:
            amount = min(max(amount, 0), 1)
            out = [c * (1 + (k - 1) * amount) for c, k in zip(out, colour)]
        return out

    def relief(bumps, s, degrees, strong, least, most):
        return min(max(0.98 + strong * sum(b.height(s, degrees) for b in bumps), least), most)

    def around(p, table, medial):
        return math.degrees(math.atan2(p.x * medial, p.y - smooth(table, min(max(p.z, 0), table[-1][0]))[4])) % 360

    if part[:-2] in ("thigh", "shin"):
        medial, thigh = (-1 if part.endswith("_L") else 1), part.startswith("thigh")
        table, bumps = (THIGH_TABLE, THIGH_BUMPS) if thigh else (SHIN_TABLE, SHIN_BUMPS)

        def leg_tint(paint, p):
            d = around(p, table, medial)
            front = max(math.cos(math.radians(d)), 0)
            if paint == "skin":
                # The calf's and the knee's own shape, broad and soft: never a line down the limb.
                k = relief(LEG_SHADE[thigh], p.z, d, 1.3, 0.60, 1.13)
            else:
                k = relief(bumps, p.z, d, 18, 0.62, 1.20)
                if thigh:
                    # Drawn tight round the thigh: light down the back of it, dark round its sides and at the gripper.
                    k *= 1 + 0.16 * math.cos(math.radians(2 * d)) * bell(p.z - 0.19, 0.12) - 0.20 * bell(p.z - 0.297, 0.012)
                if thigh and paint in ("shorts", "shorts_side"):
                    k = min(max(k + sum(f.height(p.z, d) for f in SHORTS_SHADE), 0.55), 1.27)
            if paint in ("shorts", "shorts_side", "hem"):
                return [min(k * 1.02, 1.22)] * 3
            if paint != "skin":
                # (Even at the ankle, as the foot's own sock is: `shoe`.)
                k += (1 - k) * min(max((p.z - 0.375) / 0.035, 0), 1) * (not thigh)
                return [min(k, 1.0)] * 3
            knee = bell(p.z - (THIGH if thigh else 0), 0.045)
            return [c * k for c in by((WARM, 0.6 * knee * front), (TAN, 0.5))]
        return leg_tint
    if part in getattr(m, "sunk", {}):
        sunk = m.sunk[part]

        def helmet_tint(paint, p):
            # A vent: its walls from the shell's own colour at the edge down into shade, and its liner lighter towards the back.
            ahead = sunk.get(tuple(round(c, 4) for c in p))
            return (1, 1, 1) if ahead is None else [0.38] * 3 if paint == "helmet" else [1.25 - 0.95 * ahead] * 3
        return helmet_tint
    if part != "body":
        return lambda paint, p: (1, 1, 1)
    arms_at = [(side, *(at.inverted() for at in arm_frames(side))) for side in (-1, 1)]
    # (Mars and the Neon Quarter have closed helmets: no face to tint.)
    marks = getattr(m, "marks", None)
    head_at = m.fit.tipped.inverted() if marks else Matrix()
    neck = (here(NECK_BASE), here(NECK_OUT))

    def body_tint(paint, p):
        q = head_at @ p
        if marks and math.hypot(q.x, q.y) < 0.13 and q.z > -0.02 and paint in ("skin", "lip"):
            u = marks.scale
            x, y, z = abs(q.x) / u, q.y / u, q.z / u
            eye, mouth, nose = marks.eye.z / u, marks.mouth / u, marks.nose
            tip = math.sqrt((q - nose).length_squared) / u
            ear = min(max((x - 0.070) / 0.010, 0), 1) * bell(y - 0.0, 0.045)
            cheek = bell(x - 0.044, 0.020) * bell(z - (eye - 0.034), 0.017) * (y > 0.03)
            hollow = bell(x - 0.056, 0.022) * bell(z - (mouth + 0.018), 0.022) * (y > 0.01)
            socket = bell(z - (eye + 0.004), 0.016) * bell(x - 0.030, 0.022) * (y > 0.05)
            beard = min(max((mouth + 0.021 - z) / 0.014, 0), 1) * min(max((y - 0.005) / 0.03, 0), 1) * (paint == "skin")
            fold = bell(x - 0.030, 0.007) * bell(z - (mouth + 0.019), 0.014) * (y > 0.05)
            return by((RUDDY, 0.55 * bell(tip, 0.017)), (RUDDY, 0.45 * cheek), (RUDDY, 0.6 * ear), ((0.88, 0.85, 0.84), 0.6 * hollow), ((0.74, 0.68, 0.66), socket),
                      ((0.82, 0.81, 0.83), 0.55 * beard), ((0.82, 0.77, 0.75), 0.45 * fold), (TAN, 0.5))
        if marks and paint == "glasses":
            # A lens: deep at the brow, clearer at the cheek, with the sky's glint slanting across each side.
            up, round_ = (q.z - marks.eye.z) / 0.026, math.degrees(math.atan2(abs(q.x), q.y))
            return [min(max(0.60 - 0.26 * up + 1.0 * bell(round_ - 40 - 9 * up, 9), 0.25), 1.28)] * 3
        if paint in ("skin", "glove"):
            # (Whichever arm it's on: by the forearm's own frame, past the elbow and past the wrist.)
            side, upper, fore = arms_at[0 if p.x < 0 else 1]
            a, b = upper @ p, fore @ p
            if abs(p.x) > 0.10:
                if paint == "glove":
                    ridge = bell((b.z - FOREARM - 0.075), 0.02)
                    return [1 + 0.20 * ridge] * 3
                if b.z > FOREARM + 0.02:                            # fingers
                    return by((WARM, 0.5), (TAN, 0.5))
                elbow = bell(b.z, 0.045) * max(b.y / 0.04, 0)
                k = relief(FOREARM_BUMPS, b.z, around(b, FOREARM_TABLE, side), 11, 0.84, 1.10) if b.z > 0.02 else 1
                # In the bend of the arm, under the elbow and up to the sleeve's edge.
                k *= 1 - 0.24 * bell(b.z - 0.005, 0.035) * min(max(-b.y / 0.035, 0), 1) - 0.18 * bell(a.z - 0.194, 0.016) - 0.10 * bell(b.z - 0.215, 0.04)
                return [c * k for c in by((WARM, 0.6 * elbow), (TAN, 0.5))]
            along = (p - neck[0]).dot(neck[1])
            return by((RUDDY, 0.35), (TAN, 0.5), ((0.92, 0.89, 0.87), 0.7 * bell(abs(p.x) - 0.022, 0.012) * (along > 0.0) * (p.z < neck[0].z + 0.10)))
        if paint == "shorts":
            # The seat's middle panel, and the ones at its sides.
            x, k = abs(p.x), 1.14 if abs(p.x) > 0.088 else 1.0
            # Light on the two cheeks, dark in the fold under them, where the leg begins.
            k += 0.34 * bell(p.z - 1.105, 0.035) * bell(x - 0.066, 0.036) - 0.40 * bell(p.z - 1.035, 0.018) * bell(x - 0.080, 0.06)
            if p.y < -0.19:
                # Its seam, and the cloth drawn up and out from the saddle either side: a light fold beside a dark one.
                k -= 0.24 * bell(x, 0.013)
                for z, up, amount in SEAT_SHADE:
                    k += amount * bell(p.z - z - up * x, 0.017) * bell(x - 0.075, 0.055)
            return [min(k, 1.28)] * 3
        if paint == "jersey":
            return [jersey_shade(p)] * 3
        return (1, 1, 1)
    return body_tint


def shade_in(m, turns=int(os.environ.get("BIKAR_TURNS", 6)), rays=int(os.environ.get("BIKAR_RAYS", 40))):
    """How open each corner of the rider is to the sky and the road, as a number of its own on the mesh (`st_open`, which
    RiderModel.swift reads and lights it by): the small of the back under the shorts, under the chin and the helmet, inside
    the thighs, behind the bars and the bottles; and beside it each corner's tint (`tints`), red with it and green and blue in
    `st_tint`. The legs go round, so it's the middle of `turns` places in the stroke. The
    wheels, the crank and the space helmet are left open."""
    from mathutils.bvhtree import BVHTree
    still = [p for p in m.parts if p in ("body", "bike", "helmet_road", "frame_aero")]
    legs = [p for p in m.parts if p[:-2] in ("thigh", "shin", "shoe")]
    ways = []
    for k in range(rays):                                           # spread over the half-sphere, thickest straight out
        z, a = math.sqrt(1 - (k + 0.5) / rays), k * 2.399963
        ways.append((math.cos(a) * math.sqrt(1 - z * z), math.sin(a) * math.sqrt(1 - z * z), z))
    own = {p: [v.co.copy() for v in m.parts[p].data.vertices] for p in m.parts}
    faces = {p: [tuple(f.vertices) for f in m.parts[p].data.polygons] for p in m.parts}
    dark = {p: [0.0] * len(own[p]) for p in m.parts}
    seen = {p: 0 for p in m.parts}

    def tree(parts, at):
        points, all_faces = [], []
        for p in parts:
            n = len(points)
            points += [at[p] @ v for v in own[p]] if p in at else own[p]
            all_faces += [tuple(i + n for i in f) for f in faces[p]]
        return BVHTree.FromPolygons(points, all_faces)

    def look(part, bvh, matrix=None):
        seen[part] += 1
        turn = matrix.to_3x3() if matrix else None
        for i, v in enumerate(m.parts[part].data.vertices):
            p, n = (matrix @ v.co, (turn @ v.normal).normalized()) if matrix else (v.co, v.normal)
            side = n.orthogonal().normalized()
            other, start, hidden = n.cross(side), p + n * 0.003, 0.0
            for x, y, z in ways:
                d = side * x + other * y + n * z
                _, face, _, far = bvh.ray_cast(start, d, OPEN_AT)
                # (A back seen from behind: this corner is inside something, and never seen.)
                if far is not None and face.dot(d) < 0:
                    hidden += 1 - (far / OPEN_AT) ** 2
            dark[part][i] += hidden / rays

    for k in range(turns):
        angle, at = 2 * math.pi * k / turns, {}
        for side, tag in ((-1, "L"), (1, "R")):
            for part, frame in zip(("thigh_", "shin_", "shoe_"), leg(side, angle)):
                at[part + tag] = placed(frame)
        bvh = tree(still + legs, at)
        for p in still:
            look(p, bvh)
        for p in legs:
            look(p, bvh, at[p])
    for p in m.parts:
        if p.startswith("helmet_") and p != "helmet_road":
            look(p, tree(["body", p], {}))
        if p.startswith("frame_") and p != "frame_aero":
            look(p, tree(["body", "bike", p], {}))
    for p, obj in m.parts.items():
        # (More sets of texture coordinates, not a colour: ModelIO leaves out a colour where there are materials. It reads them
        # in their names' order, after the first, `st`: every part has all four.)
        maps, mesh = obj.data.uv_layers, obj.data
        if not maps:
            maps.new(name="st")
        maps[0].name = "st"
        for name in (CLOTH_MAP, "st_open", "st_tint"):
            if name not in maps:
                maps.new(name=name)
        maps.active = maps["st"]
        way = tints(m, p)
        paint = {}
        for f in mesh.polygons:
            name = mesh.materials[f.material_index].name.split(".")[0]
            for k in f.loop_indices:
                i = mesh.loops[k].vertex_index
                if (name, i) not in paint:
                    paint[name, i] = way(name, mesh.vertices[i].co)
                red, green, blue = paint[name, i]
                open_ = 1 - (1 - (HIDDEN if name != "skin" else HIDDEN_SKIN["body" if p == "body" else "leg"])) * min(1.25 * dark[p][i] / max(seen[p], 1), 1)
                lift = max(0.46 / (open_ * red), 1)                 # (however deep the hollow, never darker than this)
                red, green, blue = red * lift, green * lift, blue * lift
                maps["st_open"].data[k].uv = (open_, red)
                maps["st_tint"].data[k].uv = (green, blue)


def write(m, out, previews, views, stand):
    """Writes the model as USDZ and, with BIKAR_OBJ set, as OBJ (kit.py's file, with the same normals the USDZ has: `vn`).
    The materials.json beside it is left alone: every rider's paint is in it."""
    wanted = os.environ.pop("BIKAR_OBJ", None)
    try:
        if wanted:
            write_obj(counted(m), out)
        shade_in(m)
        if not m.name.startswith("rider-neon"):                     # (always tucked on a light-cycle)
            import rider_sprint
            rider_sprint.stand(m)
        m.finish_parts(out, previews, views, stand)
    finally:
        if wanted:
            os.environ["BIKAR_OBJ"] = wanted


def write_obj(m, out):
    name, level = kit._split(os.path.basename(out)[:-5])
    folder = os.path.dirname(out)
    home = kit.HOMES.get(name)
    if home and os.path.basename(folder) == "riders":
        folder = os.path.join(folder, "..", "..", "..", "Maps", home, "models")
    groups = {}
    for part, obj in m.parts.items():
        if part[6:] in FRAMES[1:] and part.startswith("frame_"):
            continue                                                # (a rider placed as a model has the one frame)
        mesh, tag = obj.data, part.replace("_L", "-left").replace("_R", "-right").replace("_", "-").lower()
        for poly in mesh.polygons:
            paint = mesh.materials[poly.material_index].name
            if tag.startswith("shoe") and paint == "skin":
                paint = "shoes"
            corners = [(mesh.loops[i].vertex_index, mesh.corner_normals[i].vector) for i in poly.loop_indices]
            # (Never one that looks away from its own face, as a sliver's can.)
            corners = [(i, tuple(n if n.dot(poly.normal) > 0 else poly.normal)) for i, n in corners]
            groups.setdefault(tag, {}).setdefault(kit.RIDER_TINTS.get(paint, paint), []).append((mesh, corners))
    total = sum(len(f) for g in groups.values() for f in g.values())
    lines = [f"# {name}{level}: {total} triangles. Written by Tools/models/{(name + level.replace('.hi', '-hi')).replace('-', '_').split('.')[0]}.py (kit.py); its materials are in the folder's materials.json."]
    points = turns = 0
    for part, paints in groups.items():
        lines.append("o " + part)
        for paint, faces in paints.items():
            at, way, rows = {}, {}, []
            for mesh, corners in faces:
                row = []
                for i, n in corners:
                    if i not in at:
                        points += 1
                        at[i] = points
                        p = mesh.vertices[i].co
                        lines.append("v " + " ".join(kit._number(c) for c in (p.x, p.z, -p.y)))
                    key = tuple(kit._number(round(c, 4)) for c in (n[0], n[2], -n[1]))
                    if key not in way:
                        turns += 1
                        way[key] = turns
                        lines.append("vn " + " ".join(key))
                    row.append(f"{at[i]}//{way[key]}")
                rows.append("f " + " ".join(row))
            lines.append("usemtl " + paint)
            lines += rows
    with open(os.path.join(folder, name + level + ".obj"), "w") as fh:
        fh.write("\n".join(lines) + "\n")


def build(out, previews):
    write(model("rider", FULL), out, previews, VIEWS, pose(-1.1))


def build_far(out, previews):
    write(model("rider-far", PACK), kit.sibling(out, "rider-far"), previews, {"rear": VIEWS["rear"]}, pose(-1.1))
    write(model("rider-distant", DISTANT), kit.sibling(out, "rider-distant"), previews, {"rear": VIEWS["rear"]}, pose(-1.1))


if __name__ == "__main__":
    kit.run(build, build_far)
