"""The rider on the neon course: a black wedge of a pedal bike with its tail striped like a setting sun, and its rider low over
it in a black suit traced with lit lines.
Run through Tools/models/build.sh (writes rider-neon, rider-neon-far and rider-neon-distant).

The parts, their names and frames are the rider's own (rider.py), and the bike keeps the rider's wheelbase, bottom bracket and
saddle. The bars move forward and down for the tuck. Everything lit is in the kit's colour, with a brighter core close to.
"""
# Models folder: riders (Content/Base/models/riders, where build.sh writes it)
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import kit
import rider as R
from rider import here, tube
from rider_mars import closed_helmet, dress, limb_line, round_off, soft, trunk_line

PAINTS = dict(R.PAINTS, neon_suit=(0x2A3650, 0), neon_panel=(0x0B0E18, 0), neon_ring=(0x12141B, 0),
              neon_core=(0xA2F9FF, 1), neon_glass=(0x0C203D, 0), neon_mirror=(0x386886, 0))

# Pivot about the hip joints, leaving the crank and the animated legs unchanged.
# The head counter-rotates so the visor still faces down the course.
TUCK = math.radians(22)
PIVOT = Vector((0, R.HIP.y, R.HIP.z))
SPRINT = Matrix.Translation(PIVOT) @ Matrix.Rotation(-TUCK, 4, 'X') @ Matrix.Translation(-PIVOT)
SHOULDERS = SPRINT @ R.SHOULDER
STEM = Vector((0, .787, -.725))
HEAD = SPRINT @ R.HEAD
HELMET = dict(centre=(0, 0.012, 0.125), side=0.108, front=0.146, back=0.215, up=0.150, down=0.16, power=2.15,
              chin=-0.022, nape=0.070, tilt=R.HEAD_TILT + TUCK, shell="neon_panel", visor="neon_mirror", gasket="rim_light",
              seam="neon_panel", rim="neon_ring", dam="neon_suit", collar="neon_suit", recess=0.004, crest="rim_light")

# MARK: Body. Measurements in metres, y up and forward -z, as in rider.py.

# One wedge, straight between its stations and hard along its edges, from a sharp nose to a tall tail cut off square. It comes down
# round the bottom bracket, clears the back wheel, and straddles the front one: `roof` is how high it's hollow under there.
#     z       top    low   half width at the top, the crease, the belly   roof
STATIONS = [
    (-1.120, .456, .438,  .002, .007, .002,  None),
    (-.900,  .574, .478,  .016, .044, .026,  None),
    (-.840,  .604, .490,  .023, .050, .047,  .515),
    (-.720,  .664, .512,  .038, .056, .049,  .640),
    (-.520,  .722, .545,  .040, .058, .050,  .694),
    (-.380,  .752, .556,  .030, .052, .049,  .672),
    (-.285,  .774, .566,  .020, .043, .044,  .614),
    (-.240,  .784, .558,  .015, .028, .034,  None),
    (-.200,  .790, .494,  .014, .023, .034,  None),
    (-.170,  .795, .378,  .013, .021, .036,  None),
    (-.100,  .806, .248,  .012, .019, .038,  None),
    ( .080,  .828, .205,  .012, .019, .042,  None),
    ( .144,  .836, .262,  .013, .020, .040,  None),
    ( .170,  .839, .466,  .013, .020, .034,  None),
    ( .200,  .842, .528,  .013, .021, .032,  None),
    ( .250,  .848, .590,  .016, .028, .032,  None),
    ( .320,  .858, .645,  .020, .036, .032,  None),
    ( .400,  .872, .680,  .034, .062, .036,  None),
    ( .500,  .888, .694,  .052, .092, .042,  None),
    ( .760,  .918, .730,  .084, .130, .054,  None),
    (1.020,  .944, .766,  .108, .172, .074,  None),
]
TAIL = 1.020


def crease(z):
    """The height of the line of light down each flank: dead straight, from the nose to the tail."""
    return .452 + (z + 1.080) * .190


def tail_half(y):
    """Half the tail's width at a height on its cut-off face."""
    _, top, low, deck, wide, belly, _ = STATIONS[-1]
    at = crease(TAIL)
    return deck + (top - y) / (top - at) * (wide - deck) if y > at else belly + (y - low) / (at - low) * (wide - belly)


def tail_bar(m, y, tall, core, ends=4):
    """One bar of light across the tail, `tall` its half height."""
    for grow, paint, out in ((1, "rim_light", 0), (.5, "neon_core", .003))[:2 if core else 1]:
        half, rings = tail_half(y) * .94, []
        for x in (-1, -.85, .85, 1) if ends == 4 else (-1, 1):
            rings.append([here(Vector((x * half, y + a * tall * grow, TAIL + .004 + b * .008 + (out if b > 0 else 0))))
                          for a, b in ((-1, -1), (-1, 1), (1, 1), (1, -1))])
        R.loft(m, rings, lambda i, j: paint)


# The setting sun: each bar's height and half its thickness, thin at the top and thicker down. Further off there are fewer and
# thicker, so they run together into a glow instead of shimmering.
SUN = [(.934, .0036), (.917, .0043), (.896, .0053), (.870, .0068), (.8385, .0086), (.800, .0106)]
SUN_FAR = [(.914, .0140), (.834, .0390)]
SUN_DISTANT = [(.845, .0400)]


def body(m, detail):
    """The wedge with its line of light, the tail's bars, and the slats stepped down its deck."""
    fine, distant = detail["extras"], detail["face"] is None
    rings = []
    for z, top, low, deck, wide, belly, roof in [STATIONS[k] for k in (0, 3, 5, 9, 11, 16, 20)] if distant else STATIONS if fine else \
            [STATIONS[k] for k in (0, 1, 3, 5, 7, 9, 11, 12, 14, 16, 18, 20)]:
        at = min(max(crease(z), low + .028), top - .028) if top - low > .062 else (top + low) / 2
        half = min(.0085 if fine else .013, (top - low) / 5)                          # half the light's, running out at the nose
        if fine:
            inner = .0385 if roof else belly * .5
            right = [(deck, top), (wide, at + 1.6 * half), (wide + .002, at + .55 * half), (wide + .002, at - .55 * half), (wide, at - 1.6 * half),
                     (belly, low), (inner, low), (inner, roof or low + .001)]
        else:
            right = [(deck, top), (wide, at + half), (wide, at - half), (belly, low)]
        rings.append([here(Vector((s * x, y, z))) for s, side in ((1, right), (-1, right[::-1])) for x, y in side])
    lit = ["rim_light", "neon_core", "rim_light"] if fine else ["rim_light"]
    flank = ["neon_panel"] + lit + ["neon_panel"] * (3 if fine else 1)
    n = len(flank)

    def paint(i, j):
        return flank[j] if j < n else "neon_panel" if j == n else "neon_glass" if j == 2 * n + 1 else flank[2 * n - j]

    R.loft(m, rings, paint)
    for k, (y, tall) in enumerate(SUN if fine else SUN_DISTANT if distant else SUN_FAR):
        tail_bar(m, y, tall, core=fine and k > 1, ends=4 if fine else 2)
    if not fine:
        return
    for k in range(5):
        z, y, half = .52 + k * .10, .8915 + k * .0112, .052 + k * .013
        R.prism(m, [Vector((-half, y + .006, z)), Vector((half, y + .006, z))], [(.010, .006)] * 2, "neon_ring", 6, across=Vector((0, 0, 1)))
        # Lit along its back edge, facing the riders behind.
        edge = [Vector((x * (half - .002), y + .008, z + .0115)) for x in (-1, 1)]
        R.ribbon(m, [here(p) for p in edge], [here(Vector((0, .35, 1)))] * 2, .009, "rim_light")


def fork(m, detail):
    """What holds the front wheel: a slim gloss blade each side from the wedge down to the far side of its hoop, a hairline of
    light along each."""
    if detail["face"] is None:
        return
    fine = detail["extras"]
    path = [(-.400, .600, .032), (-.480, .400, .020), (-.628, .092, .010)]
    for x in (-1, 1):
        points = [Vector((x * .0425, y, z)) for z, y, _ in path]
        R.prism(m, points, [(.0052, deep) for _, _, deep in path], "neon_panel", 8 if fine else 4)
        if fine:
            R.ribbon(m, [here(p + Vector((x * .0058, 0, 0))) for p in points], [here(Vector((x, 0, 0)))] * 3, .005, "rim_light")


def bars(m, detail):
    """A stem rising out of the body's nose to a straight bar, and a grip forward from each end where the hands
    are, each tipped with a light."""
    sides = detail["tube"]
    # (Its foot is inside the wedge, clear of the tyre turning just under it.)
    R.prism(m, [Vector((0, .716, -.560)), STEM], [(.022, .034), (.018, .020)], "neon_panel", sides)
    tube(m, STEM + Vector((-0.21, 0, 0)), STEM + Vector((0.21, 0, 0)), 0.0125, "carbon", sides)
    if detail["face"] is None:
        return
    for x in (-0.21, 0.21):
        top = STEM + Vector((x, 0, 0))
        root, end = top + Vector((0, 0.005, -0.060)), top + Vector((0, 0.050, -0.118))
        tube(m, top, root, 0.0125, "carbon", sides)
        tube(m, root, end, 0.019, "rubber", sides, r_b=0.014)
        if detail["extras"]:
            tube(m, end, end + (end - root).normalized() * 0.010, 0.0135, "rim_light", sides)


def bike(m, detail):
    """Everything on the bike that doesn't turn: the body, the bars, and the saddle on a short post."""
    body(m, detail)
    fork(m, detail)
    bars(m, detail)
    # A fin off the wedge's deck up into the saddle's hollow underside, ending inside its pad.
    fin = [(Vector((0, .800, .330)), .016, .170), (Vector((0, .880, .295)), .017, .095), (Vector((0, .965, .255)), .019, .058),
           (Vector((0, 1.003, .238)), .021, .052)]
    R.sweep(m, fin if detail["face"] else fin[::3], "neon_panel", detail["tube"])
    R.saddle(m, detail, rails=False)


def wheel(m, detail):
    """A slim tyre on a deep black hoop with nothing in the middle: an even bright line round each side near the tyre and a finer
    one inside it, so nothing flickers as it turns."""
    fine = detail["extras"]
    # From tread centre to centre of the opening. Mirror for the other cheek.
    profile = [
        (.340, .000, "rubber"), (.3375, .019, "rim_light"), (.330, .028, "rim_light"),
        (.321, .032, "neon_core"), (.315, .033, "rim_light"), (.306, .034, "neon_panel"),
        (.270, .030, "rim_light"), (.262, .026, "neon_panel"), (.262, .000, "neon_panel")
    ]
    cheek = profile if fine else [profile[k] for k in (0, 2, 5, 8)]
    if not fine:                                                    # one band of light right over the tread: two lines break into dots
        cheek[0], cheek[1] = (.340, .000, "rim_light"), (.3345, .020, "rim_light")
    section = [(r, x) for r, x, _ in cheek] + [(r, -x) for r, x, _ in cheek[-2:0:-1]]
    rings = []
    for k in range(detail["wheel"]):
        a = 2 * math.pi * k / detail["wheel"]
        rings.append([Vector((x, r * math.cos(a), r * math.sin(a))) for r, x in section])

    def paint(i, j):
        edge = min(j, len(section) - 1 - j)
        return cheek[edge][2]

    R.loft(m, rings, paint, closed=True)


def crank(m, detail):
    """Both arms about the bottom bracket's axle (x), the right one pointing up: the drive is inside the body,
    and the axle comes out of it through a lit ring each side."""
    fine = detail["extras"]
    m.cylinder((-0.092, 0, 0), (0.092, 0, 0), 0.014, 8 if fine else 4, "metal")
    for way in (1, -1):
        def on(x, y):
            return Vector((x * way, y * way, 0))
        if fine:
            R.prism(m, [on(.079, -.024), on(.079, 0), on(.080, .060), on(.0815, R.CRANK + .012), on(.0815, R.CRANK + .020)],
                    [(.004, .008), (.0115, .022), (.0095, .0155), (.0080, .0135), (.004, .006)], "carbon", 8)
        else:
            low, high = sorted((-.022 * way, (R.CRANK + .022) * way))
            m.box((min(.071 * way, .090 * way), -.016, low), (max(.071 * way, .090 * way), .016, high), "carbon")
    R.spindles(m, 5 if fine else 4 if detail["face"] else 3)
    if detail["face"] is not None:
        sides = 16 if fine else 8
        for x in (1, -1):
            m.cylinder((x * 0.046, 0, 0), (x * 0.050, 0, 0), 0.040, sides, "rim_light")
            m.cylinder((x * 0.046, 0, 0), (x * 0.052, 0, 0), 0.031, sides, "carbon")


# MARK: The rider


def suit(fine):
    def trunk(t, d, name):
        """Black, a lit belt, and slightly lighter panels down the flanks."""
        if name == "jersey_trim":
            return "rim_light"
        if fine and 0.03 < t < 0.50 and min(abs(round_off(d)), abs(round_off(d - 180))) < 12:
            return "neon_panel"
        return "neon_suit"

    def shoulder(s, d, name):
        return "neon_panel" if fine and s < 0.09 and abs(round_off(d - 270)) < 75 else name

    return trunk, shoulder


def bands(detail):
    """Each limb's cloth: black, with a lit ring at the wrist, above the knee and round the top of the boot."""
    if detail["face"] is None:
        plain = [(-1, "neon_suit", 0.004)]
        return plain, plain + [(0.245, "glove", 0.003)], plain, plain
    return ([(-1, "neon_suit", 0.004)],
            [(-1, "neon_suit", 0.003), (0.224, "rim_light", 0.0045), (0.234, "neon_suit", 0.003), (0.245, "glove", 0.003)],
            [(-1, "neon_suit", 0.004), (0.352, "rim_light", 0.0048), (0.362, "neon_suit", 0.004)],
            [(-1, "neon_suit", 0.004), (0.300, "rim_light", 0.0065), (0.309, "neon_suit", 0.0065)])


UPPER_BUMPS, FORE_BUMPS = soft(R.UPPER_ARM_BUMPS, 0.5), soft(R.FOREARM_BUMPS, 0.5)
THIGH_BUMPS, SHIN_BUMPS = soft([b for b in R.THIGH_BUMPS if b is not R.SADDLE_GIVE], 0.5) + [R.SADDLE_GIVE], soft(R.SHIN_BUMPS, 0.5)
LINE = 0.017
PROUD = 0.0030


# Where the seam runs down a leg, round it from the front: on the outside of the back, one line from the hip to the boot.
SEAM = 232
# And which way out from the middle of the seat the body's line runs to meet it.
HIP_LINE = (.96, -.22, -.28)


def lines(m, detail):
    """The lit lines over the trunk: one down the back, from two that meet between the shoulders."""
    def path(a, b, steps=12):
        return [(a[0] + (b[0] - a[0]) * k / steps, a[1] + (b[1] - a[1]) * k / steps) for k in range(steps + 1)]
    if not detail["extras"]:
        return trunk_line(m, path((0.03, 90), (0.50, 90), 4 if detail["face"] else 2), .046, "rim_light")
    # Laid on the suit as it's built, flat faces and all, and stood off it a little, so that none of it comes up through them
    # and breaks them into dashes.
    m.bm.faces.ensure_lookup_table()
    cloth = BVHTree.FromBMesh(m.bm)

    seat = (R.trunk_point(R.TRUNK_LONG, 90) + R.trunk_point(R.TRUNK_LONG, 270)) / 2

    def on(t, d):
        far = R.trunk_point(t, d, 0.09)
        way = (far - R.trunk_point(t, d)).normalized()
        return cloth.ray_cast(far, -way, 0.16)[0] or R.trunk_point(t, d), way

    def over(way):
        """Where the seat is, that way out from its middle."""
        return (cloth.ray_cast(seat + way * 0.4, -way, 0.4)[0] or seat + way * 0.13) + way * 0.003, way

    def laid(points, width, paint, proud):
        R.ribbon(m, [p + way * proud for p, way in points], [way for _, way in points], width, paint)

    def trunk(points):
        return [on(t, d) for t, d in points]

    laid(trunk(path((0.03, 90), (0.52, 90))), .028, "rim_light", PROUD)
    laid(trunk(path((0.03, 90), (0.52, 90))), .011, "neon_core", PROUD + .0014)
    for way in (-1, 1):
        def across(d):
            return 90 + way * d
        laid(trunk(path((0.035, across(68)), (0.18, 90), 7)), LINE, "rim_light", PROUD)
        # Down each side from under the arm to the belt, and on round the hip to where the leg's begins.
        flank = trunk(path((0.12, across(64)), (0.50, across(60)), 7))
        out = (flank[-1][0] - seat).normalized()
        down = Vector((-HIP_LINE[0] * way, *HIP_LINE[1:])).normalized()
        laid(flank + [over(out.slerp(down, k / 8)) for k in range(1, 9)], LINE, "rim_light", PROUD)


def arm_lights(m):
    """A line down each arm from the shoulder to the wrist, on the side of it that the riders behind see."""
    for side in (-1, 1):
        behind = Vector((.62 * side, -.58, .53))
        for table, bumps, thick, long, steps, frame in zip((R.UPPER_ARM_TABLE, R.FOREARM_TABLE), (UPPER_BUMPS, FORE_BUMPS), (0.004, 0.003),
                                                           (R.UPPER_ARM, 0.226), (7, 6), R.arm_frames(side, SHOULDERS, STEM)):
            turn = frame.to_3x3()
            at = max(range(0, 360, 5), key=lambda d: (turn @ Vector((side * math.sin(math.radians(d)), math.cos(math.radians(d)), 0))).dot(behind))
            limb_line(m, table, bumps, thick, [(long * k / steps, at) for k in range(steps + 1)], side, LINE, "rim_light", frame, PROUD)


def model(name, detail):
    m = kit.Model(name, PAINTS)
    # A closed helmet, all visor in front, looking up the road out of the tuck.
    dress(m, skin="neon_suit")
    closed_helmet(m, detail, HELMET)
    dress(m, jersey="neon_suit", jersey_trim="neon_suit", shorts="neon_suit", gripper="neon_suit", shorts_side="neon_suit", hem="neon_suit", skin="neon_suit",
          socks="neon_suit", sock_stripe="neon_suit", shoes="neon_suit", strap="neon_suit", sole="rim_light")
    near = detail["extras"]
    trunk, shoulder = suit(detail["extras"])
    R.torso(m, detail, pattern=trunk)
    upper, fore, thigh, shin = bands(detail)
    lines(m, detail)
    R.move(m, set(), R.placed(SPRINT))
    dress(m, skin="glove", socks="rim_light")                       # whole gloves, a lit line across the back of each hand
    R.arms(m, detail, upper=(UPPER_BUMPS, upper, shoulder), fore=(FORE_BUMPS, fore, None),
           shoulders=SHOULDERS, stem=STEM, grip=R.BAR_GRIP)
    dress(m, skin="neon_suit", socks="neon_suit")
    if near:
        arm_lights(m)
    m.part("body", crease=R.crease(detail, 60))
    R.settle_hips(m, "neon_suit", detail)
    bike(m, detail)
    m.part("bike", crease=24)
    wheel(m, detail)
    m.part("wheel", crease=50)
    crank(m, detail)
    m.part("crank", crease=50)
    for side, tag in ((-1, "L"), (1, "R")):
        R.limb(m, R.THIGH, R.simpler(R.THIGH_TABLE, detail), THIGH_BUMPS, thigh, detail, medial=side, caps=(0.083 if detail["face"] else 0.030, 0.055), seated_side=side)
        if near:
            limb_line(m, R.THIGH_TABLE, THIGH_BUMPS, 0.004, [(R.THIGH * k / 9, SEAM) for k in range(10)], side, LINE, "rim_light", proud=PROUD)
        m.part("thigh_" + tag, crease=R.crease(detail, 60))
        R.settle_hips(m, "neon_suit", detail, "thigh_" + tag)
        R.limb(m, R.SHIN, R.SHIN_TABLE, SHIN_BUMPS, shin, detail, medial=side, caps=(0.056, R.SHIN_END), end=R.SHIN_ROUND)
        if near:
            limb_line(m, R.SHIN_TABLE, SHIN_BUMPS, 0.004, [(0.302 * k / 7, SEAM) for k in range(8)], side, LINE, "rim_light", proud=PROUD)
        m.part("shin_" + tag, crease=R.crease(detail, 60))
        R.shoe(m, side, detail, wear=0.002, flash="rim_light", heel="neon_suit")
        m.part("shoe_" + tag, crease=R.crease(detail, 75))
        R.settle_ankle(m, "neon_suit", detail, tag, wear=0.002)
    return m


FULL = dict(R.FULL, wheel=54)
PACK = dict(R.PACK, wheel=24, ring=8)
DISTANT = dict(R.DISTANT, wheel=12)
FULL.update(hem=False)                                              # whole gloves
PACK.update(hem=False)

VIEWS = dict(R.VIEWS, **{
    "helmet": ((.62, 1.10, 1.41), here(HEAD)),
    "helmet-side": ((.90, .51, 1.30), here(HEAD)),
    "bike-side": ((3.2, 0.0, 0.55), (0, 0.0, 0.55)),
    "rear": ((2.5, -4.3, 1.95), (0, 0, .84)),
    "front": ((2.7, 4.2, 1.35), (0, 0, .84)),
    "helmet-rear": ((.55, -.21, 1.56), here(HEAD)),
})


def build(out, previews):
    R.write(model("rider-neon", FULL), out, previews, VIEWS, R.pose(-1.1))


def build_far(out, previews):
    R.write(model("rider-neon-far", PACK), kit.sibling(out, "rider-neon-far"), previews, {"rear": VIEWS["rear"], "profile": VIEWS["profile"]}, R.pose(-1.1))
    R.write(model("rider-neon-distant", DISTANT), kit.sibling(out, "rider-neon-distant"), previews, {"rear": VIEWS["rear"], "profile": VIEWS["profile"]}, R.pose(-1.1))


if __name__ == "__main__":
    kit.run(build, build_far)
