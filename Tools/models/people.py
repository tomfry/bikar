"""People for Bikar's pavements: a man, a woman and a child, standing. Run through Tools/models/build.sh (writes man,
woman and child, each with its .mid and .far, as OBJ and USDZ, and its .hi, Ultra's, as OBJ; and the same three in other
builds, coats, hats and hair (`WARDROBE`), as OBJ alone).

Each is modelled in Blender's frame (z up, facing +y; their right hand on +x) and written as OBJ in the app's (y up,
facing -z), in parts the crowd moves (RouteDressing.PersonRig, WorldShaders.animate): the body, `head` (turning about
the top of the neck), `arm-left` and `arm-right` (the upper arms and sleeves, about the shoulders) and `forearm-left`
and `forearm-right` (forearms and hands, about the elbows, which hang straight under the shoulders). Smooth normals
(`vn`) round the head, body and limbs, and the face's texture coordinates (`vt`) into Base's faces.png
(Tools/textures/make_faces.py: every head is mapped so its eyes and mouth land where the picture has them).

The paints are the parts the app recolours from person to person: "skin" and "face" (the front of the head, in the
skin's colour with the face picture over it), "hair", "shirt" and "shirt_b" (alternate hoops of the top, for stripes),
"trousers" and "trousers_b" (below the knee: skin-coloured makes shorts), "shoes", "arm_shirt" (the sleeves),
"arm_skin" (the forearms: a long sleeve colours them) and "arm_hand". Written as the crowd's tints (kit.PEOPLE_TINTS).
"""
# Models folder: people
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "textures"))

import bmesh
import bpy
from mathutils import Vector

import heads
import kit
from make_faces import LAYOUT

PAINTS = {
    "skin": (0xE0AC80, 0),
    "face": (0xE0AC80, 0),
    "hair": (0x3A2A1E, 0),
    "shirt": (0x2B6CB0, 0),
    "shirt_b": (0x2B6CB0, 0),
    "trousers": (0x2A2F3A, 0),
    "trousers_b": (0x2A2F3A, 0),
    "shoes": (0x18181B, 0),
    "arm_shirt": (0x2B6CB0, 0),
    "arm_skin": (0xE0AC80, 0),
    "arm_hand": (0xE0AC80, 0),
    "hat": (0x8C3A1E, 0),           # a cap, a woolly hat, a sun hat
    "glass": (0xFFFFFF, 0),         # sunglasses
    "sole": (0xFFFFFF, 0),          # the trainers' soles and laces: rubber, pale whatever the shoes' colour
}
SOLE = 0.84
PLAIN = ("sole", "glass")          # drawn in the corners' own colours, whoever wears them
TINTS = dict(kit.PEOPLE_TINTS, face="skin-face", sole="plain", glass="plain", hat="clothes-hat")
FACES = "base:faces.png"

# Heads are an artist's (heads.py: Blender Studio's CC0 base meshes): the generic head, given a man's jaw and brow, softened for the
# woman and reshaped for the child. Each person's: which head in the full and in the detailed version (the same one, so
# the change isn't seen), whose chin the joints are measured from if another's, how it's reshaped, how big, and the triangles it's cut down to before what the hair covers
# is taken away.
HEADS = {
    "man": dict(source="generic", hi="generic", chin="planar", warp=heads.man, scale=1.00, near=138, mid=39, full=700),
    "woman": dict(source="generic", hi="generic", warp=heads.woman, scale=0.96, near=114, mid=36, full=600),
    "child": dict(source="generic", hi="generic", warp=heads.child, scale=0.95, joint=0.88, near=140, mid=37, full=700),
}

# Hair, a shell stood off the skull along rays from its middle. `line`: the hairline, by degrees round the head from
# the middle of the brow (90 the ear, 180 the nape): how far over the eyes it runs, in metres at a grown-up's size.
# `body`: how thick it is over the brow, at the sides, at the back and on the crown. `drop`: how far under the eyes
# it hangs behind (a bob over the ears), if it hangs. `wave`: how deep its locks are.
HAIR = {
    "man": dict(line=[(0, .064), (24, .066), (42, .056), (54, .030), (62, -.012), (69, -.008), (76, .022), (104, .022), (114, -.012),
                      (130, -.050), (180, -.058)], body=(.013, .006, .009, .013), drop=None, wave=.0070, part=.6),
    "woman": dict(line=[(0, .060), (22, .054), (40, .036), (54, .012), (66, -.010), (90, -.02), (120, -.05), (180, -.06)],
                  body=(.011, .014, .016, .013), drop=.150, wave=.0050, part=-.45),
    "child": dict(line=[(0, .040), (22, .036), (42, .032), (55, .016), (63, -.010), (70, -.006), (78, .016), (102, .016), (114, -.016),
                        (130, -.036), (180, -.040)], body=(.014, .010, .013, .015), drop=None, wave=.0060, part=.35, crown=.138),
}

# Other heads of hair, and a hood, for the wardrobe's people. (`hang`: how far round from the brow it starts to hang, and over
# how many degrees; `paint`: a hood is the coat's; `curl`: how far its curls stand in and out, as a share of the whole.)
HAIR.update({
    "tail": dict(line=[(0, .062), (22, .056), (40, .038), (54, .012), (64, -.006), (74, .014), (104, .014), (114, -.020), (130, -.052), (180, -.062)],
                 body=(.012, .010, .012, .014), drop=None, wave=.0040, part=-.3),
    "thin": dict(line=[(0, .086), (24, .085), (40, .074), (52, .046), (60, -.004), (69, -.006), (76, .022), (104, .022), (114, -.012), (130, -.050), (180, -.058)],
                 body=(.003, .008, .011, .004), drop=None, wave=.0030, part=.2),
    "hood": dict(line=[(0, .070), (30, .066), (50, .040), (90, -.02), (180, -.06)], body=(.030, .026, .034, .024), drop=.158, wave=.0016, part=0,
                 hang=(34, 22), paint="shirt"),
    # The eighties': blown out and full to the shoulders; short in front and long behind; a perm, a mop of curls, a cloud of them;
    # flicked back off the face in wings; a set and rinse.
    "big": dict(line=[(0, .066), (22, .058), (40, .036), (54, .010), (66, -.010), (90, -.02), (120, -.05), (180, -.06)],
                body=(.034, .050, .046, .042), drop=.150, wave=.0100, part=-.5, crown=.142, flare=-.022, curl=.04),
    "mullet": dict(line=[(0, .070), (24, .068), (42, .056), (54, .030), (62, -.004), (69, -.006), (76, .020), (100, .020), (114, -.020), (130, -.052), (180, -.060)],
                   body=(.022, .010, .017, .026), drop=.160, wave=.0075, part=.4, hang=(100, 16), flare=.010, crown=.132, curl=.04),
    "perm": dict(line=[(0, .058), (22, .052), (40, .036), (54, .012), (66, -.006), (90, -.02), (120, -.05), (180, -.06)],
                 body=(.040, .058, .056, .050), drop=.090, wave=.0120, part=0, crown=.148, flare=-.030, curl=.07),
    "curly": dict(line=[(0, .060), (24, .060), (42, .050), (54, .026), (62, -.004), (76, .006), (100, .006), (114, -.018), (130, -.046), (180, -.054)],
                  body=(.034, .026, .030, .036), drop=None, wave=.0110, part=.2, crown=.142, curl=.07),
    "cloud": dict(line=[(0, .066), (24, .066), (42, .056), (54, .034), (62, .010), (76, .004), (100, .002), (114, -.020), (130, -.046), (180, -.052)],
                  body=(.052, .056, .056, .056), drop=None, wave=.0100, part=0, crown=.158, curl=.05),
    "wings": dict(line=[(0, .074), (18, .070), (34, .050), (48, .022), (60, -.004), (90, -.02), (120, -.05), (180, -.06)],
                  body=(.026, .036, .024, .030), drop=.128, wave=.0080, part=-.2, crown=.136, flare=.016, curl=.03),
    "set": dict(line=[(0, .064), (24, .060), (42, .044), (54, .020), (62, -.004), (76, .008), (100, .006), (114, -.018), (130, -.046), (180, -.052)],
                body=(.028, .030, .032, .034), drop=None, wave=.0090, part=0, crown=.140, curl=.09),
})

# Hats, by how far over the eyes their edge runs at the brow, at the ears and behind (metres at a grown-up's size), how far
# they stand off the head and over its crown, and what else they have: a peak, a brim, a bobble.
HATS = {
    "cap": dict(edge=(.062, .034, .016), off=.011, over=.010, square=1.25, peak=.084),
    "woolly": dict(edge=(.050, .006, -.024), off=.013, over=.026, square=1.0, cuff=True),
    "bobble": dict(edge=(.050, .006, -.024), off=.017, over=.022, square=1.0, cuff=True, bobble=.030),
    "sun": dict(edge=(.056, .040, .030), off=.016, over=.014, square=1.5, brim=.082),
    "band": dict(edge=(.064, .050, .034), off=.003, over=0, square=1.0, band=.026),
    "visor": dict(edge=(.058, .046, .034), off=.003, over=0, square=1.0, band=.024, peak=.084),
    # A racing cyclist's cotton cap, its little peak turned up; a cotton sun hat, its brim turned down.
    "racing": dict(edge=(.066, .044, .026), off=.006, over=.004, square=1.15, peak=.050, up=.034),
    "bucket": dict(edge=(.060, .044, .034), off=.012, over=.008, square=1.9, brim=.046, down=.030),
}

# The body, modelled at a grown man's size (its neck's base 1.47 m up) and scaled to fit under each head: half-widths
# and half-depths of the chest, waist and hips, the shoulders' half-width (where the arms turn), the neck's radius at
# the head's size, how full the chest is in front, and the colours the file keeps (the crowd's outfits replace them).
PEOPLE = {
    "man": dict(height=1.78, shoulder=0.196, chest=(0.154, 0.101), waist=(0.129, 0.090), hip=(0.148, 0.102), neck=0.057, stub=0.049, lift=.010, throat=0.033,
                bust=1.0, long_hair=False, shirt=0x2B6CB0, trousers=0x2A2F3A, hair=0x3A2A1E),
    "woman": dict(height=1.66, shoulder=0.180, chest=(0.133, 0.095), waist=(0.108, 0.079), hip=(0.158, 0.106), neck=0.046, stub=0.040, lift=.004, throat=0.033,
                  bust=1.22, long_hair=True, shirt=0xC2410C, trousers=0x1F2937, hair=0x5A3A22),
    "child": dict(height=1.22, shoulder=0.206, chest=(0.152, 0.110), waist=(0.140, 0.112), hip=(0.154, 0.115), neck=0.048, stub=0.042, lift=.022, throat=0.029,
                  bust=1.0, long_hair=False, shirt=0xF2B90F, trousers=0x3B5B92, hair=0x2A1E16),
}

# The same three in other builds and clothes, so a crowd isn't one figure over and over: whose head and size (`of`), what differs
# of their build (`belly`: how far it stands out in front), and what they wear. `coat`: its hem's height, how far it stands off the
# body and how wide it flares there; `collar`, how high; `hood`, thrown back over the shoulders. `dress`: its hem, and its flare.
# Which of them come out when is outfits.json's `crowd`.
WARDROBE = {
    "man-cap": dict(of="man", height=1.74, shoulder=.198, chest=(.166, .128), waist=(.162, .118), hip=(.160, .114), neck=.064, belly=.050, arms=1.10, legs=1.06,
                    stoop=.15, tilt=.05, hat="cap", shorts=.53, shirt=0x1F3A5F, trousers=0xB8A37A),
    "man-older": dict(of="man", height=1.71, shoulder=.186, chest=(.150, .116), waist=(.146, .106), hip=(.150, .108), belly=.030, style="thin", stoop=1.0, rest=1,
                      coat=dict(hem=.850, off=.010, flare=.006), open=True, collar=.022, shirt=0x5A6A3A, second=0xEDE6D6, trousers=0x4A4A40, hair=0x9A9A98),
    "man-tall": dict(of="man", height=1.88, shoulder=.186, chest=(.140, .096), waist=(.118, .084), hip=(.136, .096), neck=.053, style="curly", stoop=.7, sway=.036, tilt=.12,
                     arms=.90, legs=.90, rest=1, shirt=0xF6C21C, trousers=0x2F4F8A),
    "man-jacket": dict(of="man", height=1.80, shoulder=.198, coat=dict(hem=.845, off=.017, flare=.004), open=True, collar=.046, hood=True,
                       shirt=0xB8322A, second=0xF4F1EA, trousers=0x2A2F3A),
    "man-parka": dict(of="man", height=1.79, shoulder=.203, coat=dict(hem=.660, off=.028, flare=.020), collar=.055, hat="woolly",
                      shirt=0x2F4A3C, trousers=0x16161A),
    "man-hood": dict(of="man", height=1.78, shoulder=.200, coat=dict(hem=.740, off=.020, flare=.020), style="hood", shirt=0xF2B90F, trousers=0x4A5568),
    "woman-dress": dict(of="woman", height=1.68, style="tail", tail=.20, dress=dict(hem=.500, flare=.066), sway=.036, shirt=0xC2410C),
    "woman-sunhat": dict(of="woman", height=1.62, shoulder=.182, chest=(.150, .122), waist=(.142, .108), hip=(.174, .126), neck=.052, belly=.020, arms=1.18, legs=1.08,
                         tilt=.05, hat="sun", shorts=.50, shirt=0x2F855A, trousers=0xC8B898),
    "woman-older": dict(of="woman", height=1.58, shoulder=.170, chest=(.142, .116), waist=(.136, .104), hip=(.164, .118), neck=.048, belly=.018, stoop=1.0, rest=-1, style="set",
                        coat=dict(hem=.850, off=.010, flare=.010), open=True, collar=.012, shirt=0xD6247E, second=0xF7F7F5, trousers=0xC9BFA8, hair=0xC8C8C4),
    "woman-jacket": dict(of="woman", height=1.69, shoulder=.180, style="tail", tail=.17, coat=dict(hem=.850, off=.014, flare=.004), open=True, collar=.042, hood=True,
                         shirt=0x0F9D94, second=0xF4F1EA, trousers=0x141418),
    "woman-parka": dict(of="woman", height=1.66, shoulder=.186, coat=dict(hem=.560, off=.019, flare=.030), collar=.050, hat="bobble",
                        shirt=0x7A1F2E, trousers=0x2A2F3A),
    "woman-hood": dict(of="woman", height=1.65, shoulder=.183, coat=dict(hem=.735, off=.016, flare=.016), style="hood", shirt=0x2B6CB0, trousers=0x1F2A44),
    "child-cap": dict(of="child", height=1.16, hat="cap", shorts=.52, sway=.034, shirt=0x2F855A, trousers=0x1F2A44),
    "child-coat": dict(of="child", height=1.22, shoulder=.214, coat=dict(hem=.760, off=.026, flare=.012), collar=.045, hat="bobble",
                       shirt=0xC8102E, trousers=0x2A2F3A),
    # Two together: a child up on someone's shoulders (its top in the hats' colours); and people who've brought a folding chair.
    "man-child": dict(of="man", height=1.77, sway=.012, tilt=.0, cock=0, nod=.05, stoop=.5, shirt=0x2B6CB0, trousers=0xB8A37A,
                      carries=dict(of="child", height=1.02, seated=True, sway=0, tilt=0, cock=0)),
    "man-chair": dict(of="man", height=1.75, shoulder=.198, chest=(.162, .122), waist=(.158, .114), hip=(.158, .112), belly=.045, stoop=.6, sway=.008, tilt=.03, hat="cap",
                      seated="chair", shirt=0xD21F2B, trousers=0xB8A37A),
    "woman-chair": dict(of="woman", height=1.63, stoop=.5, sway=.008, tilt=.03, hat="sun", seated="chair", shirt=0x17A9BE, trousers=0xF4F1EA),
    # The eighties, for Bikar's own island. (`block`: the yoke and the upper sleeves in the second colour, `stripe`: a third between it
    # and the rest; `shades`: sunglasses; `tucked`: into jeans up to the waist; `shorts`: how high their hem is; `tights` and `warmers`:
    # leggings, and legwarmers in the shins' colour.)
    "man-windbreaker": dict(of="man", height=1.79, shoulder=.198, coat=dict(hem=.850, off=.018, flare=-.010), collar=.034, block=True, stripe=True, shades=True,
                            shirt=0xE8E4DA, second=0x0E8FA8, trousers=0x6C88AC),
    "man-headband": dict(of="man", height=1.77, shoulder=.194, style="mullet", hat="band", shorts=.60, sway=.034, tilt=.11, shirt=0xE8407A, second=0xF4F4F4, trousers=0x3B5B92),
    "man-bucket": dict(of="man", height=1.73, shoulder=.196, chest=(.158, .112), waist=(.146, .104), belly=.024, hat="bucket", shorts=.50, shades=True, rest=1, sway=.034,
                       shirt=0x17A9BE, trousers=0xF4F1EA),
    "man-racing": dict(of="man", height=1.76, shoulder=.196, hat="racing", coat=dict(hem=.850, off=.018, flare=-.010), collar=.030, block=True, stripe=True, rest=1, tilt=.12,
                       shirt=0x1FA7A8, second=0xE8407A, trousers=0x1FA7A8),
    "woman-bighair": dict(of="woman", height=1.67, style="big", shades=True, tucked=True, sway=.040, shirt=0xE8407A, trousers=0x6C88AC),
    "woman-perm": dict(of="woman", height=1.64, shoulder=.178, chest=(.140, .104), waist=(.118, .088), hip=(.164, .114), style="perm", tucked=True, rest=-1, sway=.036,
                       shirt=0x2AA9C9, trousers=0x7F9FC4),
    "woman-windbreaker": dict(of="woman", height=1.66, shoulder=.182, style="wings", coat=dict(hem=.860, off=.016, flare=-.008), collar=.032, block=True, stripe=True,
                              shirt=0x6B46C1, second=0xF2A03C, trousers=0x2A2F3A),
    "woman-visor": dict(of="woman", height=1.68, style="wings", hat="visor", tucked=True, shorts=.62, shirt=0x0F9D94, trousers=0xEDEBE6),
    "woman-aerobics": dict(of="woman", height=1.67, style="wings", hat="band", tucked=True, tights=True, warmers=True, sway=.042, tilt=.12,
                           shirt=0xFF2E88, trousers=0x2A2F3A, legs=1.0),
}
EVERYONE = {**PEOPLE, **{name: {**PEOPLE[who["of"]], **who} for name, who in WARDROBE.items()}}

BODY_TOP = 1.47        # the neck's base, on the grown man the body is modelled as
JOINT = 1.388          # the shoulders' joints
UPPER_ARM = 0.30       # shoulder to elbow
FOREARM = 0.255        # elbow to wrist
HAND = 0.17


def paints(who):
    p = dict(PAINTS)
    for part in ("shirt", "trousers", "hair"):
        p[part] = (who[part], 0)
    p["arm_shirt"] = p["shirt_b"] = p["shirt"]
    p["trousers_b"] = p["trousers"]
    if who.get("second"):
        p["shirt_b"] = (who["second"], 0)
    if who.get("block"):
        p["arm_shirt"] = p["shirt_b"]
    if who.get("coat"):
        p["arm_skin"] = p["shirt"]
    return p


class Geo:
    """A model's faces in Blender's frame, by part: corners, each face's paint, and the face's texture coordinates
    where it has them."""

    def __init__(self):
        self.verts = []
        self.faces = []          # (corner indices, paint, part, uvs or None)
        self.pivots = {}         # part: pivot
        self.brow = None         # the middle of the head, level with the eyes
        self.fixed = {}          # corner: the normal it has whatever its faces say (a joint's two sides)

    def v(self, p):
        self.verts.append(Vector(p))
        return len(self.verts) - 1

    def face(self, idx, paint, part, uvs=None):
        self.faces.append((list(idx), paint, part, uvs))

    def loft(self, rings, paint_of, part, cap_lo=False, cap_hi=False, cap_lo_paint=None, cap_hi_paint=None, apex_hi=None, skip=None, paint_at=None):
        """A skin through `rings` (each a loop of points anticlockwise seen from its top end), faces outwards.
        `paint_of(i)` is band i's paint; the ends capped flat, or the top drawn to a point (`apex_hi`); faces whose
        corners `skip` says are out of sight are left out. `paint_at(i, j)`: the paint of band i's side j, where it isn't the band's."""
        ids = [[self.v(p) for p in ring] for ring in rings]
        n = len(rings[0])
        for i in range(len(rings) - 1):
            for j in range(n):
                k = (j + 1) % n
                if skip and skip([rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]]):
                    continue
                self.face([ids[i][j], ids[i][k], ids[i + 1][k], ids[i + 1][j]], (paint_at and paint_at(i, j)) or paint_of(i), part)
        if cap_lo:
            self.face(list(reversed(ids[0])), cap_lo_paint or paint_of(0), part)
        if apex_hi is not None:
            a = self.v(apex_hi)
            for j in range(n):
                self.face([ids[-1][j], ids[-1][(j + 1) % n], a], cap_hi_paint or paint_of(len(rings) - 2), part)
        elif cap_hi:
            self.face(ids[-1], cap_hi_paint or paint_of(len(rings) - 2), part)
        return ids

    def solid(self, points, faces, paint, part):
        """A small closed shape (a thumb): its faces turned to face out from its middle."""
        mid = sum((Vector(p) for p in points), Vector((0, 0, 0))) / len(points)
        ids = [self.v(p) for p in points]
        for f in faces:
            a, b, c = (Vector(points[i]) for i in f[:3])
            n = (b - a).cross(c - a)
            out = n.dot((a + b + c) / 3 - mid) >= 0
            self.face([ids[i] for i in (f if out else tuple(reversed(f)))], paint, part)

    def merge_bm(self, bm, paint_of, part, uv_of=None, offset=Vector((0, 0, 0))):
        """A bmesh's faces (a head), each painted by `paint_of(face)`, with `uv_of(point)` at a face's corners where
        the paint takes the face picture."""
        index = {}
        for vert in bm.verts:
            index[vert] = self.v(vert.co + offset)
        for f in bm.faces:
            paint = paint_of(f)
            uvs = [uv_of(vt.co) for vt in f.verts] if uv_of and paint == "face" else None
            self.face([index[vt] for vt in f.verts], paint, part, uvs)

    # The finished model: triangles, smooth normals, and its writers.

    def triangles(self):
        out = []
        for idx, paint, part, uvs in self.faces:
            for j in range(1, len(idx) - 1):
                a, b, c = (self.verts[i] for i in (idx[0], idx[j], idx[j + 1]))
                if (b - a).cross(c - a).length < 1e-9:
                    continue
                out.append(([idx[0], idx[j], idx[j + 1]], paint, part, [uvs[0], uvs[j], uvs[j + 1]] if uvs else None))
        return out

    def normals(self, tris, crease=80.0, hand=115.0):
        """Each triangle's corners' normals: the area-weighted normals of the triangles round the corner in its own
        part that face within `crease` degrees of its own (`hand`: on a hand, whose few faces turn sharply)."""
        fn = []
        around = {}
        for t, (idx, paint, part, uvs) in enumerate(tris):
            a, b, c = (self.verts[i] for i in idx)
            n = (b - a).cross(c - a)
            fn.append(n)
            for i in idx:
                around.setdefault((part, i), []).append(t)
        out = []
        for t, (idx, paint, part, uvs) in enumerate(tris):
            mine = fn[t].normalized() if fn[t].length > 0 else Vector((0, 0, 1))
            corners = []
            cos = math.cos(math.radians(hand if paint == "arm_hand" else crease))
            for i in idx:
                if i in self.fixed:
                    corners.append(self.fixed[i])
                    continue
                s = Vector((0, 0, 0))
                for u in around[(part, i)]:
                    if fn[u].length > 0 and fn[u].normalized().dot(mine) >= cos:
                        s += fn[u]
                # (Never one that looks away from its own face.)
                corners.append(s.normalized() if s.length > 0 and s.normalized().dot(mine) > .08 else mine)
            out.append(corners)
        return out


# MARK: Shapes

# How finely each level is cut: sides round the body, legs, arms, forearms and neck; the hair's locks round and rows up;
# the heights of the body's hoops and the legs' rings (on the grown man; None: every `step` metres).
LEVELS = {
    "near": dict(torso=8, leg=6, arm=6, fore=6, neck=8, hair=(12, 4),
                 body=[.892, 1.01, 1.12, 1.24, 1.345, 1.408, 1.468], legs=[.026, .29, .48, .760, .930],
                 sleeve=[.200, .062, .000], bare=[UPPER_ARM, .185], forearm=[.255, .085, 0]),
    "mid": dict(torso=6, leg=4, arm=4, fore=4, neck=4, hair=(8, 2), body=[.892, 1.11, 1.30, 1.405, 1.466], legs=[.030, .48, .924],
                sleeve=[.200, .025], bare=[UPPER_ARM, .198], forearm=[.255, 0]),
    "hi": dict(torso=22, leg=12, arm=11, fore=9, neck=12, hair=(31, 7), step=0.0360, body=None, legs=None, sleeve=None, bare=[UPPER_ARM, .25, .185], forearm=None),
}


def along(table, t):
    """A table of rows (its first column the place) read at `t`, smoothly and without overshooting."""
    xs = [row[0] for row in table]
    if t <= xs[0]:
        return table[0][1:]
    if t >= xs[-1]:
        return table[-1][1:]
    i = max(k for k in range(len(xs) - 1) if xs[k] <= t)
    h = xs[i + 1] - xs[i]
    u = (t - xs[i]) / h
    out = []
    for c in range(1, len(table[0])):
        def slope(k):
            if k == 0 or k == len(xs) - 1:
                return 0.0 if k else (table[1][c] - table[0][c]) / (xs[1] - xs[0])
            a = (table[k][c] - table[k - 1][c]) / (xs[k] - xs[k - 1])
            b = (table[k + 1][c] - table[k][c]) / (xs[k + 1] - xs[k])
            return 0.0 if a * b <= 0 else 2 * a * b / (a + b)
        a, b = table[i][c], table[i + 1][c]
        out.append((2 * u**3 - 3 * u**2 + 1) * a + (u**3 - 2 * u**2 + u) * h * slope(i) + (3 * u**2 - 2 * u**3) * b + (u**3 - u**2) * h * slope(i + 1))
    return out


def ring(c, rx, front, back, n, power=2.0, start=90.0):
    """A level loop round `c`, anticlockwise from above, `rx` half across, `front` and `back` deep, squarer than an
    ellipse as `power` goes over 2. Its first corner is at `start` degrees (90 the front)."""
    out = []
    for k in range(n):
        a = math.radians(start + 360 * k / n)
        x, y = math.cos(a), math.sin(a)
        x, y = math.copysign(abs(x) ** (2 / power), x), math.copysign(abs(y) ** (2 / power), y)
        out.append(Vector((c[0] + x * rx, c[1] + y * (front if y > 0 else back), c[2])))
    return out


class Fold:
    """A crease in cloth: a ridge with a valley either side, `z` its height at `deg` round the body (90 the front, 0
    their right), climbing `run` metres a degree, `wide` metres across, `reach` degrees to its ends, `proud` metres."""

    def __init__(self, z, deg, run, wide, reach, proud):
        self.z, self.deg, self.run, self.wide, self.reach, self.proud = z, deg, run, wide, reach, proud

    def at(self, z, deg):
        d = (deg - self.deg + 180) % 360 - 180
        u = (z - self.z - self.run * d) / self.wide
        if abs(u) > 3 or abs(d) > 2.5 * self.reach:
            return 0.0
        return self.proud * (1 - 1.4 * u * u) * math.exp(-u * u) * math.exp(-(d / self.reach) ** 2)


def creased(loop, centre, folds, z, scale=1.0):
    """A ring pushed out and in by the folds that cross it."""
    if not folds:
        return loop
    out = []
    for p in loop:
        d = Vector((p.x - centre[0], p.y - centre[1], 0))
        deg = math.degrees(math.atan2(d.y, d.x))
        out.append(p + d.normalized() * sum(f.at(z, deg) for f in folds) * scale)
    return out


# A top's folds: pulled from the armpits across the chest and back, slack over the belt, and hanging from the shoulders.
SHIRT_FOLDS = [Fold(1.315, 40, -.0016, 0.026, 26, 0.0147), Fold(1.275, 142, .0018, 0.024, 24, 0.0136), Fold(1.225, 28, -.0022, 0.027, 30, 0.0127),
               Fold(1.180, 155, .0021, 0.029, 30, 0.0117), Fold(1.335, -36, .0018, 0.027, 26, 0.0147), Fold(1.290, 214, -.0017, 0.026, 28, 0.0136),
               Fold(1.200, -60, .0012, 0.032, 34, 0.0127), Fold(.962, 62, .0007, 0.022, 38, 0.0208), Fold(1.004, 118, -.0008, 0.024, 34, 0.0196),
               Fold(.985, 0, .0005, 0.021, 40, 0.0196), Fold(1.050, 20, .0010, 0.026, 32, 0.0159), Fold(1.032, 176, -.0008, 0.022, 36, 0.0196),
               Fold(.975, 232, .0006, 0.024, 40, 0.0208), Fold(1.020, 292, -.0006, 0.024, 42, 0.0196), Fold(1.078, 250, .0009, 0.026, 36, 0.0147),
               Fold(1.092, 88, -.0004, 0.029, 40, 0.0109), Fold(1.405, 62, .0012, 0.022, 20, 0.0078), Fold(1.400, 121, -.0012, 0.022, 20, 0.0078)]
# Trousers': fanned from the crotch, slack behind and over the knee, and stacked on the shoe. (Sides as the right leg's.)
LEG_FOLDS = [Fold(.800, 120, .0010, 0.019, 46, 0.0147), Fold(.758, 105, .0014, 0.021, 48, 0.0126), Fold(.716, 125, .0013, 0.024, 40, 0.0095),
             Fold(.792, 262, -.0010, 0.021, 50, 0.0136), Fold(.742, 250, -.0011, 0.022, 46, 0.0105), Fold(.560, 275, .0005, 0.021, 56, 0.0182),
             Fold(.522, 255, -.0006, 0.019, 54, 0.0197), Fold(.560, 70, -.0008, 0.024, 40, 0.0121), Fold(.450, 80, .0007, 0.021, 44, 0.0116),
             Fold(.440, 262, .0006, 0.022, 48, 0.0136), Fold(.112, 95, .0005, 0.016, 60, 0.0084), Fold(.082, 230, -.0004, 0.014, 64, 0.0088),
             Fold(.066, 60, .0004, 0.013, 60, 0.0076)]
SLEEVE_FOLDS = [Fold(-.070, 180, .0006, 0.021, 60, 0.0082), Fold(-.115, 200, -.0008, 0.021, 56, 0.0147), Fold(-.165, 160, .0007, 0.021, 60, 0.0132),
                Fold(-.215, 30, -.0006, 0.022, 50, 0.0105), Fold(-.250, 215, .0005, 0.019, 60, 0.0132)]


# The folds as light and dark, painted into every version's corners alike (so a coarse shirt still creases, and the change
# from one version to the next doesn't show): broad ones, `proud` how much lighter the ridge (its valleys as much darker).
SHIRT_TONES = [Fold(1.20, 60, -.0022, .050, 46, .26), Fold(1.21, 128, .0022, .050, 44, .19), Fold(1.06, 20, .0014, .040, 40, .23), Fold(1.03, 110, -.0008, .036, 52, .22),
               Fold(1.05, 172, -.0014, .040, 40, .23), Fold(1.24, 236, .0018, .050, 44, .20), Fold(1.22, 304, -.0018, .050, 44, .20), Fold(1.04, 262, .0008, .038, 60, .23)]
LEG_TONES = [Fold(.79, 90, .0012, .045, 70, .24), Fold(.80, 265, -.0008, .042, 70, .23), Fold(.52, 270, .0004, .036, 80, .34), Fold(.485, 85, -.0004, .046, 60, .26),
             Fold(.30, 200, .0006, .070, 60, .13), Fold(.105, 90, .0003, .030, 90, .21)]
SLEEVE_TONES = [Fold(-.075, 200, .0008, .034, 70, .19), Fold(-.135, 20, -.0008, .032, 80, .19), Fold(-.150, 270, .0006, .030, 60, .16)]


def pipe(g, path, radii, n, paint, part, across=Vector((0, 1, 0)), tip=None, start=0.0, base=False):
    """A skin round a path (a finger, a thumb, a lace): a ring at each point, `radii` its half-widths along `across`
    and square to it, drawn to a point at `tip` or capped flat."""
    rings = []
    for i, p in enumerate(path):
        t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        u = (across - t * across.dot(t)).normalized()
        v = t.cross(u)
        a, b = radii[i]
        rings.append([p + u * (math.cos(w) * a) + v * (math.sin(w) * b) for w in (start + 2 * math.pi * k / n for k in range(n))])
    return g.loft(rings, lambda _: paint, part, cap_lo=base, apex_hi=tip, cap_hi=tip is None)


# MARK: Feet and hands

def shoe(g, x, k, level, stride, angle):
    """A trainer, heel to toe along +y, turned out `angle` about the ankle, its sole flat on the ground: the upper in the
    shoes' colour and, in detail, a sole and laces a tone darker."""
    # Along the foot: half-width of the sole, half-width and height of the upper, how far it leans in (its spine).
    table = [(-.072, .022, .017, .046), (-.062, .032, .028, .070), (-.040, .037, .034, .088), (.000, .037, .034, .090), (.040, .040, .035, .080),
             (.085, .046, .039, .063), (.125, .049, .042, .054), (.155, .046, .040, .049), (.176, .036, .031, .042), (.189, .020, .017, .031)]
    c, sn = math.cos(angle), math.sin(angle)

    def put(p):
        px, py = p.x * k, p.y * k
        return Vector((x + c * px + sn * py, stride + c * py - sn * px, p.z * k))

    if level == "hi":
        ys = [-.072, -.066, -.048, -.015, .030, .070, .110, .145, .167, .181, .189]
        rows, soles = [], []
        for y in ys:
            w, uw, h = along(table, y)
            sole = .012
            toe = .006 * max((y - .150) / .039, 0) ** 2
            soles.append([put(Vector((sx * w * m, y, z))) for sx, m, z in ((-1, .96, toe), (-1, 1.0, sole), (0, .9, sole), (1, 1.0, sole), (1, .96, toe))])
            row = []
            for j in range(8):
                a = math.pi * j / 7
                ca, sa = math.cos(a), math.sin(a)
                row.append(put(Vector((-math.copysign(abs(ca) ** .75, ca) * uw, y, sole - .002 + (h - sole + .002) * max(sa, 0) ** .72))))
            rows.append(row)
        for strips, paint in ((soles, "sole"), (rows, "shoes")):
            ids = [[g.v(p) for p in r] for r in strips]
            for i in range(len(ids) - 1):
                for j in range(len(ids[0]) - 1):
                    g.face([ids[i][j], ids[i][j + 1], ids[i + 1][j + 1], ids[i + 1][j]], paint, None)
            g.face(ids[0][::-1], paint, None)
            g.face(ids[-1], paint, None)
        for y, w in ((.046, .016), (.064, .018), (.082, .020)):
            h = along(table, y)[2]
            path = [put(Vector((-w, y, h - .0075))), put(Vector((0, y + .002, h + .0015))),
                    put(Vector((w, y, h - .0075)))]
            pipe(g, path, [(.0040 * k, .0026 * k)] * 3, 3, "sole", None, across=Vector((0, 1, 0)))
        return
    ys = [-.070, .085, .190] if level == "near" else [-.060, .184]
    ids = []
    for y in ys:
        w, uw, h = along(table, y)
        w, h = (w * (1.12 if y < .18 else 1.35), h * (1.02 if y < .18 else .95)) if level == "near" else (max(w, .030), h if y < 0 else .016)     # (few faces: a wedge, closed at the toe)
        pts = [(-w, 0), (-w * 1.02, .024 if y < .18 else .020), (-uw * .55, h), (uw * .55, h), (w * 1.02, .024 if y < .18 else .020), (w, 0)] if level == "near" else [(-w, 0), (0, h), (w, 0)]
        ids.append([g.v(put(Vector((px, y, z)))) for px, z in pts])
    for i in range(len(ids) - 1):
        for j in range(len(ids[0]) - 1):
            edge = level == "near" and j in (0, len(ids[0]) - 2)
            g.face([ids[i][j], ids[i][j + 1], ids[i + 1][j + 1], ids[i + 1][j]], "sole" if edge else "shoes", None)
    if level == "near":
        g.face(ids[0][::-1], "shoes", None)
        # The sole runs on round the toe.
        g.face([ids[-1][j] for j in (0, 1, 4, 5)], "sole", None)
        g.face(ids[-1][1:5], "shoes", None)


# The fingers, index to little: where each leaves the palm (forward of its middle), how long, how thick, how curled (hardly:
# a palm has to meet the other one flat when they clap, `CrowdRig.clap`).
FINGERS = [(.0290, .075, .0086, 4), (.0098, .083, .0089, 6), (-.0098, .078, .0086, 8), (-.0284, .061, .0076, 11)]


def hand(g, x, side, wrist, k, part, level):
    """A hand hanging loose from the wrist, palm in towards the body: a palm, fingers a little curled and apart, and a
    thumb. Fingers each in detail; the together close to; one tapering shape in the crowd's back rows."""
    into = -side

    def p(inward, forward, down):
        return Vector((x + into * inward * k, forward * k, wrist - down * k))

    if level == "mid":
        pipe(g, [p(0, 0, -.020), p(.009, .004, .172)], [(.030 * k, .021 * k), (.028 * k, .005 * k)], 3, "arm_hand", part, start=math.pi / 2)
        return
    hi = level == "hi"
    if not hi:
        # Close to: the palm and the fingers together, all but flat, and the thumb apart.
        # (Rounded off across the finger ends, not drawn to a point.)
        secs = [(-.014, .0225, .0190, 0, 0), (.066, .0500, .0190, .003, .001), (.128, .0470, .0150, .007, -.001), (.166, .0310, .0105, .011, -.003)]
        pipe(g, [p(i, f, d) for d, _, _, i, f in secs], [(b * k, t * k) for _, b, t, _, _ in secs], 4, "arm_hand", part, start=math.pi / 4)
        # The thumb, off the wrist's front, along the palm and as blunt.
        thumb = [((.012, .016, .008), (-.010, .017, .014), (.001, .012, .068)), ((.014, .049, .062), (.000, .050, .064), (.006, .034, .086))]
        g.loft([[p(*q) for q in row][::side] for row in thumb], lambda i: "arm_hand", part, apex_hi=p(.010, .050, .098))
        return
    secs = [(0, .0270, .0205, 0, 0), (.022, .0315, .0180, .001, .001), (.046, .0405, .0172, .003, .003), (.070, .0425, .0150, .004, .0015),
            (.092, .0405, .0125, .005, 0), (.104, .0360, .0080, .006, 0)]
    pipe(g, [p(i, f, d) for d, _, _, i, f in secs], [(b * k, t * k) for _, b, t, _, _ in secs], 10, "arm_hand", part)
    for y, long, r, curl in FINGERS:
        here, turn, path, radii = Vector((.005, y, .086)), math.radians(2.5), [], []
        fan = y * .10
        # Knuckle, the three joints and the pad: each length turned a little further in.
        for share, bend, thick in ((0, 0, 1.0), (.30, .20, .98), (.22, .30, 1.04), (.22, .28, .92), (.18, .22, .94)):
            turn += math.radians(curl) * bend
            here = here + Vector((math.sin(turn), fan, math.cos(turn))) * (share * (long + .014))
            path.append(p(*here))
            radii.append((r * thick * k, r * thick * .96 * k))
        tip = here + Vector((math.sin(turn), fan, math.cos(turn))) * .0055
        pipe(g, path, radii, 5, "arm_hand", part, tip=p(*tip))
    thumb, radii = [(.004, .018, .014), (.007, .034, .040), (.008, .045, .060), (.009, .050, .080), (.010, .051, .093)], (.0135, .0128, .0098, .0099, .0082)
    pipe(g, [p(*t) for t in thumb], [(r * k, r * 1.05 * k) for r in radii], 6, "arm_hand", part, across=Vector((0, .8, .6)), tip=p(.0105, .050, .100))


# MARK: The head

def skull(name, triangles, detailed):
    """The head cut down to `triangles` (the finer source for the detailed version, an artist's quads rounded off
    first), its crown brought down to leave room for the hair. Returns it with its marks."""
    h = HEADS[name]
    source = h["hi"] if detailed else h["source"]
    if detailed and source != "male":
        bm, marks = heads.low(source, h["warp"], h["scale"])
        mesh = bpy.data.meshes.new("head")
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new("head", mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.modifiers.new("round", 'SUBSURF').levels = 1
        mod = obj.modifiers.new("reduce", 'DECIMATE')
        mod.ratio, mod.use_symmetry, mod.symmetry_axis = min(triangles / 2528, 1), True, 'X'
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        done = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
        bm = bmesh.new()
        bm.from_mesh(done)
        for thing in (done, mesh):
            if thing is mesh:
                bpy.data.objects.remove(obj)
            bpy.data.meshes.remove(thing)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
    else:
        warp = h["warp"]
        if name == "child":
            # Few faces draw an ear as a spike: it lies closer.
            warp = lambda p: heads.child(Vector((math.copysign(min(abs(p.x), .071) + max(abs(p.x) - .071, 0) * .45, p.x), p.y, p.z)))
        bm, marks = heads.reduced(source, triangles, warp, h["scale"], face_first=1.6 if detailed else 1.05)
    s, brow = marks.scale, marks.eye.z + 0.045 * marks.scale
    crown = max(v.co.z for v in bm.verts)
    room = marks.eye.z + (HAIR[name].get("crown", .126) - HAIR[name]["body"][3]) * s
    if crown > room:
        for v in bm.verts:
            if v.co.z > brow:
                v.co.z = brow + (v.co.z - brow) * (room - brow) / (crown - brow)
    bm.normal_update()
    return bm, marks


def hair_shell(g, name, bm, marks, chin, level, under=None):
    """The hair: a shell stood off the skull, its edge tucked in at the hairline, in locks swept from a parting; a bob's
    hangs on down over the ears and turns in under itself. `under`: a hat's test for what it covers, left out. Returns a test
    for whether the hair hides a point."""
    style, s = HAIR[name], marks.scale
    n, m = LEVELS[level]["hair"]
    fine = level == "hi"
    tree = heads.BVHTree.FromBMesh(bm)
    centre = Vector((0, 0.002 * s, marks.eye.z + 0.022 * s))
    crown = marks.eye.z + style.get("crown", .126) * s
    front, side, back, top = (b * s for b in style["body"])

    def radius(d):
        hit = tree.ray_cast(centre + d * 0.6, -d)[0]
        # An ear isn't skull: no further out than the head's own round.
        w = marks.half_width * 1.03
        deep = (marks.front if d.y > 0 else -marks.back) * 1.06
        egg = 1 / math.sqrt((d.x / w) ** 2 + (d.y / deep) ** 2 + (d.z / (0.115 * s)) ** 2)
        return min((hit - centre).length if hit else egg, egg * 1.03)

    def dome(a, el, r):
        """No boxier than a dome from the head's sides to its crown."""
        if el < .35:
            return r
        flat = way(a, .35)
        wide = (radius(flat) + lift(a, .35)) * math.cos(.35) * 1.04
        return min(r, 1 / math.sqrt((math.cos(el) / wide) ** 2 + (math.sin(el) / (crown - centre.z)) ** 2))

    def way(a, el):
        return Vector((-math.sin(a) * math.cos(el), math.cos(a) * math.cos(el), math.sin(el)))

    def lift(a, el):
        c = math.cos(a)
        flat = front * max(c, 0) ** 2 + back * max(-c, 0) ** 2 + side * math.sin(a) ** 2
        up = max(math.sin(el), 0) ** 3
        t = flat * (1 - up) + top * up
        # Swept over from the parting: fuller on its far side.
        t *= 1 + 0.35 * style["part"] * math.sin(a + 0.5) * math.cos(el)
        if fine:
            t += style["wave"] * s * math.cos(el) ** .6 * (.40 * math.sin(9 * a + 2.6 * el + 1) + .75 * math.sin(16 * a - 3.4 * el) + .30 * math.sin(5 * a + 4 * el))
            # The parting: a furrow from the brow back over the crown.
            t -= .0075 * s * math.exp(-((a - (2 * math.pi - .55 if style["part"] > 0 else .55)) / .10) ** 2) * min(max((el - .35) / .4, 0), 1)
        return t

    edge = []
    columns = []
    for j in range(n):
        a = 2 * math.pi * j / n
        deg = min(math.degrees(a), 360 - math.degrees(a))
        # (Few corners: those behind the ear reach on towards the nape, or the edge between them cuts off the back.)
        z = along(style["line"], deg + (14 if deg > 90 and not fine else 0))[0] * s + marks.eye.z
        if deg < 60:
            z += s * (.006 * math.sin(a * 3 + 2 * style["part"]) + (.0055 * math.sin(a * 17) if fine else 0))
        el = math.asin(max(min((z - centre.z) / (0.094 * s), 0.95), -0.95))
        for _ in range(4):
            r = radius(way(a, el))
            el = math.asin(max(min((z - centre.z) / r, 0.95), -0.95))
        edge.append(el)
        path = []
        hang = 0.0
        if style["drop"]:
            t = min(max((deg - style.get("hang", (46, 20))[0]) / style.get("hang", (46, 20))[1], 0), 1)
            hang = t * t * (3 - 2 * t)
        fall = marks.eye.z - (style["drop"] or 0) * s * (0.90 + 0.10 * math.sin(math.radians(deg)))
        lo = el * (1 - hang) + math.radians(4) * hang
        if hang > .02:
            # Over the ears and down: out to the widest, straight down, and a little in at the ends.
            d = way(a, math.radians(4))
            out = radius(d) + lift(a, 0.07) + .004 * s
            top_z = (centre + d * out).z
            low = fall * hang + (z - .002) * (1 - hang)
            flat = Vector((d.x, d.y, 0)).normalized()
            wide = Vector((d.x * out, d.y * out + centre.y, 0))
            rows = 5 if fine else 1
            for i in range(rows):
                u = i / rows
                tuck = style.get("flare", -.012) * s * (1 - u) ** 2 + .005 * s * math.sin(math.pi * u)
                if fine:
                    tuck += .0022 * s * (math.sin(9 * a + 1 + 3 * u) + .7 * math.sin(16 * a - 2 * u))
                path.append(Vector((wide.x, wide.y, low + (top_z - low) * u)) + flat * tuck)
        elif style["drop"]:
            rows = 5 if fine else 1
            d = way(a, el)
            path += [centre + d * (radius(d) - .003 * s + .0006 * i * s) for i in range(rows)]
        # Locks of different lengths and fullness, for an outline that isn't a helmet's.
        lock = (.0085 * math.sin(5 * a + 1.3) + .0065 * math.sin(3 * a - .7)) * s if level == "near" and not style.get("paint") else 0

        def curled(p, i):
            """A curl standing out from the head here, or the dip between two."""
            if not style.get("curl"):
                return p
            q = (math.sin(11 * a + 2.4 * i) * math.sin(5.3 * i + 7 * a + .8) * 1.1 if fine else (1 if (j + i) % 2 else -1) * (.7 + .3 * math.sin(j * 2.1 + i)) * (.6 if level == "mid" else 1))
            return centre + (p - centre) * (1 + style["curl"] * q)
        if lock and hang > .02:
            path[0] = path[0] + Vector((0, 0, 1.2 * lock))
        for i in range(m):
            t = i / m
            e = lo + (math.pi / 2 - lo) * t
            d = way(a, e)
            if i == 0 and hang <= .02:
                path.append(centre + d * (radius(d) + (-.0035 if fine else (.004 if deg > 90 else .001) if level == "near" else .020 if deg > 90 else .012) * s))
            else:
                full = min(1, .45 + t * 3.4) if hang <= .02 else 1
                path.append(centre + d * dome(a, e, (radius(d) + lift(a, e) * full + lock * (1 - t) * min(1, 3 * t)) * {"hi": 1, "near": 1.05, "mid": 1.13}[level]))
        if fine and hang <= .02:
            # The second row close behind the first, so the edge stands up like hair rather than fading out.
            d = way(a, lo + math.radians(5))
            path[-m + 1] = centre + d * (radius(d) + lift(a, lo) * .72)
        columns.append([p if i == 0 and hang <= .02 else curled(p, i) for i, p in enumerate(path)])
    up = Vector((0, 0, chin))
    loops = [[c[i] + up for c in columns] for i in range(len(columns[0]))]
    if style["drop"] and level != "mid":
        # The underside, seen under the jaw: back up inside, close to the neck.
        inner = []
        for j, c in enumerate(columns):
            p, q = c[0], c[1] if fine else c[0]
            deg = min(360 * j / n, 360 - 360 * j / n)
            t = .62 if deg > max(50, style.get("hang", (0,))[0]) else .97
            inner.append(Vector((p.x * t, p.y * t, p.z + (.055 * s if deg > 50 else .004))) + up)
        loops.insert(0, inner)
    apex = Vector((0.006 * s, centre.y - .004 * s, chin + crown))
    # (But in detail, no underside across the brow, where nothing hangs.)
    bare = {id(p) for j, p in enumerate(loops[0]) if min(360 * j / n, 360 - 360 * j / n) < max(50, style.get("hang", (0,))[0])} if style["drop"] and not fine else ()
    g.loft(loops, lambda _: style.get("paint", "hair"), "head", apex_hi=None if under else apex,
           skip=lambda pts: id(pts[0]) in bare and id(pts[1]) in bare or (under and all(under(p - up) for p in pts)))

    def hidden(p, past=None):
        d = p - centre
        a = math.atan2(-d.x, d.y) % (2 * math.pi)
        el = math.asin(max(min(d.z / max(d.length, 1e-6), 1), -1))
        j = int(a / (2 * math.pi) * n)
        line = max(edge[j % n], edge[(j + 1) % n])
        deg = min(math.degrees(a), 360 - math.degrees(a))
        if style["drop"] and deg > 100 and p.z > marks.eye.z - .06 * s:
            return True
        return el > line + math.radians(past if past is not None else 9 if fine else 14)
    return hidden


def hat(g, name, kind, marks, chin, level, hair, bm=None):
    """A hat on the head: a dome from its edge (lower at the ears and behind), with its peak, its brim or its bobble. `hair`: whether
    there's a head of it underneath to clear. A band fits what `g` has so far, hair and all, over the skull (`bm`). Returns a test for whether it covers a point (from the chin), a little inside its
    edge."""
    h, s = HATS[kind], marks.scale
    n, m = {"near": (10, 3), "mid": (6, 2), "hi": (28, 8)}[level]
    grow = {"near": 1.03, "mid": 1.09, "hi": 1.0}[level]
    front, side, back = h["edge"]
    off = (h["off"] + (.008 if hair else 0)) * s
    crown = marks.eye.z + (HAIR[name].get("crown", .126) + h["over"]) * s

    def edge(x, y):
        c = y / max(math.hypot(x, y), 1e-6)
        return marks.eye.z + (side + ((front if c > 0 else back) - side) * c * c) * s

    def spot(a, up):
        """Round from the brow, `up` the dome from its edge (0) to its crown (1)."""
        x, y = -math.sin(a), math.cos(a)
        z0 = edge(x, y)
        if h.get("band"):
            out = Vector((x, y, 0))
            z0 += up * h["band"] * s
            r = max(((hit - Vector((0, 0, hit.z))).length for tree, base in snug
                     for hit in [tree.ray_cast(out * .5 + Vector((0, 0, z0 + base)), -out)[0]] if hit), default=marks.half_width) + off
            return Vector((x * r, y * r, z0 + chin))
        r = max(1 - up ** (2 * h["square"]), 0) ** (.5 / h["square"] if h["square"] > 1 else .5) * grow
        deep = (marks.front if y > 0 else -marks.back) * .97 + off
        return Vector((x * (marks.half_width * .97 + off) * r, y * deep * r, z0 + (crown - z0) * up + chin))

    if h.get("band"):
        n = LEVELS[level]["hair"][0]              # (corner for corner with the hair's)
        snug = [(heads.BVHTree.FromPolygons(g.verts, [f[0] for f in g.faces if f[2] == "head"]), chin), (heads.BVHTree.FromBMesh(bm), 0)]
    turn = [2 * math.pi * k / n for k in range(n)]
    if h.get("band"):
        # A strip round the hair, open on top.
        g.loft([[spot(a, up) for a in turn] for up in (0, 1)], lambda _: "hat", "head")
    else:
        rings = [[spot(a, i / m if level != "near" else (0, .42, .78)[i]) for a in turn] for i in range(m)]
        if h.get("cuff") and level != "mid":
            # Turned up at the edge, a little proud of the rest.
            rings.insert(1, [spot(a, .26) for a in turn])
            rings[0], rings[1] = [[Vector((p.x * 1.05, p.y * 1.05, p.z)) for p in row] for row in rings[:2]]
        top = Vector((0, -.006 * s, crown + chin))
        g.loft(rings, lambda i: "hat|.84" if h.get("cuff") and i == 0 and level != "mid" else "hat", "head", apex_hi=top)
    if h.get("peak"):
        k = {"near": 5, "mid": 3, "hi": 11}[level]
        inner, outer = [], []
        for i in range(k):
            t = 2 * i / (k - 1) - 1
            p = spot(-t * math.radians(58), 0)
            inner.append(p)
            outer.append(Vector((p.x * (1.0 + .05 * (1 - t * t)), p.y + h["peak"] * s * (1 - t * t) ** .5, p.z + (h.get("up", 0) - .016 + .010 * t * t) * s * (1 - t * t) ** .5)))
        for paint, lift, way in (("hat|.9", .002, 1), ("hat|.55", -.002, -1)):
            a, b = [[g.v(p + Vector((0, 0, lift * s))) for p in row] for row in (inner, outer)]
            for i in range(k - 1):
                quad = [q for j, q in enumerate((a[i], b[i], b[i + 1], a[i + 1])) if not (i == 0 and j == 1 or i == k - 2 and j == 2)]
                g.face(quad[::-way], paint, "head")
    if h.get("brim"):
        inner = [spot(a, 0) for a in turn]
        outer = [Vector((p.x * (1 + h["brim"] * s / math.hypot(p.x, p.y)), p.y * (1 + h["brim"] * s / math.hypot(p.x, p.y)),
                         p.z - h.get("down", .022) * s + .006 * s * math.cos(3 * a))) for a, p in zip(turn, inner)]
        g.loft([outer, inner], lambda _: "hat|.94", "head")
        if level != "mid":
            g.loft([[p - Vector((0, 0, .003 * s)) for p in row] for row in (inner, outer)], lambda _: "hat|.6", "head")
    if h.get("bobble") and level != "mid":
        r, c = h["bobble"] * s, top + Vector((0, 0, h["bobble"] * .35 * s))
        k = 5 if level == "near" else 12
        rows = [[c + Vector((math.cos(a) * math.cos(e) * r, math.sin(a) * math.cos(e) * r, math.sin(e) * r)) for a in (2 * math.pi * j / k for j in range(k))]
                for e in ((-.5, .5) if level == "near" else (-1.1, -.5, 0, .5, 1.1))]
        g.loft(rows, lambda _: "hat|1.0", "head", apex_hi=c + Vector((0, 0, r)))
    if h.get("band"):
        return None
    return lambda p, past=.010: p.z > edge(p.x, p.y) + past * s


def head(g, name, top, level, who):
    """The head, its crown (hair and all) at `top`: skin, its front the face (the picture's texture coordinates mapped
    from its eyes and mouth), and the hair; what the hair covers is left out. Returns the chin's height and the head's
    marks."""
    h = HEADS[name]
    bm, marks = skull(name, h["full"] if level == "hi" else h[level], level == "hi")
    s = marks.scale
    # Every version hangs from the same chin (the joints are measured from it), whichever head it's cut from.
    # (`joint`: the size the joints are set out for, where the head is bigger than that; its crown then rises past
    # `top`.)
    j = h.get("joint", h["scale"])
    chin = top - (heads.Marks(heads.MARKS[h.get("chin", h["source"])], None if "chin" in h else h["warp"], j).eye.z + 0.126 * j)
    style, worn = who.get("style", name), who.get("hat")
    bob = HAIR[style]["drop"]
    band = worn if worn and HATS[worn].get("band") else None
    worn = None if band else worn                # (a headband or a visor leaves the hair as it is)
    covers = hat(g, name, worn, marks, chin, level, bob) if worn else None
    if worn and not bob:
        # (Short hair under a hat is only seen below its edge: the head's own skin, painted.)
        hidden = lambda p, past=None: covers(p)
    else:
        shell = hair_shell(g, style, bm, marks, chin, level, covers)
        hidden = shell if not worn else lambda p, past=None: covers(p) or shell(p, past)
    if who.get("tail"):
        # Tied back: from the back of the crown down between the shoulders, turning with the head.
        k, long = {"hi": 9, "near": 4, "mid": 3}[level], who["tail"] * s
        root = Vector((0, marks.back * 1.0 - .004 * s, chin + marks.eye.z + .050 * s))
        path = [root, root + Vector((0, -.040 * s, -.012 * s)), root + Vector((0, -.050 * s, -.45 * long)), root + Vector((0, -.036 * s, -.80 * long))]
        wide = [.012, .023, .024, .016]
        if level == "mid":
            path, wide = path[1:3], wide[1:3]
        pipe(g, path, [(w * .8 * s, w * s) for w in wide], k, "hair", "head", across=Vector((1, 0, 0)), tip=root + Vector((0, -.026 * s, -long)))
    if band:
        hat(g, name, band, marks, chin, level, bob, bm)
    if who.get("shades"):
        # Big square sunglasses, their arms back over the ears.
        z, wide = marks.eye.z + chin, marks.half_width
        for q in (-1, 1):
            inner, outer = [Vector((q * x * s, y, z)) for x, y in ((.007, marks.front + .010 * s), (.066, marks.front - .013 * s))]
            up, down = Vector((0, 0, .019 * s)), Vector((0, 0, -.024 * s))
            lens = [inner + down * .55, inner * .55 + outer * .45 + down * 1.15, outer + down * .62, outer + up, inner + up * .9]
            g.face([g.v(p) for p in (lens if q < 0 else lens[::-1])][::1], "glass|.07", "head")
            if level != "mid":
                back = [Vector((q * (wide + .010 * s), -.005 * s, z + dz * s)) for dz in (.004, .015)]
                arm = [outer + Vector((0, 0, .004 * s)), back[0], back[1], outer + Vector((0, 0, .015 * s))]
                g.face([g.v(p) for p in (arm if q < 0 else arm[::-1])], "glass|.07", "head")
    middle = Vector((0, 0, marks.eye.z + .022 * s))
    g.brow, g.head = Vector((0, 0, chin + marks.eye.z)), s
    under = [v for v in bm.verts if hidden(v.co, 0 if level != "hi" else 4)]
    tucked = {v: middle + (v.co - middle) * {"hi": .95, "near": .76, "mid": .72}[level] for v in under}
    gone = [f for f in bm.faces if all(hidden(v.co) for v in f.verts)]
    bmesh.ops.delete(bm, geom=gone, context='FACES')
    for v, co in tucked.items():
        if v.is_valid:
            v.co = co
    bm.normal_update()

    def paint_of(f):
        c = f.calc_center_median()
        if worn and not bob and c.z > marks.eye.z + .004 * s + along(HAIR[style]["line"], math.degrees(math.atan2(abs(c.x), c.y)))[0] * s:
            return "hair"
        front = f.normal.y > 0.28 and c.y > 0.02 * s and abs(c.x) < marks.eye.x * 2.3 and c.z < marks.eye.z + 0.08 * s
        return "face" if front else "skin"

    # The face picture: its eyes on the head's, its mouth on the head's mouth, the same scale up the face below and
    # above them; across, the eyes' spacing.
    ev, mv = LAYOUT["eye_v"], LAYOUT["mouth_v"]
    up = (ev - mv) / (marks.eye.z - marks.mouth)

    def uv_of(p):
        u = 0.5 + LAYOUT["eye_u"] * p.x / marks.eye.x
        v = ev + (p.z - marks.eye.z) * up
        u, v = min(max(u, 0.004), 0.996), min(max(v, 0.004), 0.996)
        # Face 0 of the picture: its top-left quarter (in OBJ's v, up from the bottom).
        return (u * 0.5, 0.5 + v * 0.5)

    g.merge_bm(bm, paint_of, "head", uv_of, Vector((0, 0, chin)))
    bm.free()
    return chin, marks


# MARK: People

def heights(given, lo, hi, step):
    """A level's heights: those given, or every `step` from `lo` to `hi`."""
    if given:
        return given
    n = round((hi - lo) / step)
    return [lo + (hi - lo) * i / n for i in range(n + 1)]


def turned(points, about, yaw=0.0, roll=0.0, nod=0.0):
    """Points turned about `about`: `nod` (chin down), then `roll` (an ear to the right shoulder), then `yaw` (to their left)."""
    cy, sy, cr, sr, cn, sn = (f(a) for a in (yaw, roll, nod) for f in (math.cos, math.sin))
    out = []
    for p in points:
        x, y, z = p - about
        y, z = y * cn + z * sn, z * cn - y * sn
        x, z = x * cr + z * sr, z * cr - x * sr
        out.append(about + Vector((x * cy - y * sy, x * sy + y * cy, z)))
    return out


# How someone holds the ankles of the child on their shoulders (CrowdRig's four turns of an arm).
HOLDING = (.28, -.16, .50, 2.46)


def armed(g, tag, pose):
    """An arm set in `pose` for good (out, forward, in, the elbow's bend: CrowdRig's), and made part of the body: someone holding
    something the crowd's shader doesn't know of."""
    side = 1 if tag == "right" else -1
    out, forward, inward, bend = pose
    sh, el = g.pivots.pop("arm-" + tag), g.pivots.pop("forearm-" + tag)

    def about_x(v, a):
        return Vector((v.x, v.y * math.cos(a) - v.z * math.sin(a), v.y * math.sin(a) + v.z * math.cos(a)))

    def upright(v, a):
        return Vector((v.x * math.cos(a) - v.y * math.sin(a), v.x * math.sin(a) + v.y * math.cos(a), v.z))

    def outward(v, a):
        return Vector((v.x * math.cos(a) - v.z * math.sin(a), v.y, v.x * math.sin(a) + v.z * math.cos(a)))

    def shoulder(v):
        return outward(about_x(upright(v, side * inward), forward), side * out)

    done = {}
    for n, (idx, paint, part, uvs) in enumerate(g.faces):
        if part not in ("arm-" + tag, "forearm-" + tag):
            continue
        fore = part.startswith("fore")
        for i in idx:
            if i in done:
                continue
            done[i] = True
            v = g.verts[i] - sh
            if fore:
                v = (el - sh) + about_x(v - (el - sh), bend)
            g.verts[i] = sh + shoulder(v)
            if i in g.fixed:
                q = g.fixed[i]
                g.fixed[i] = shoulder(about_x(q, bend) if fore else q)
        g.faces[n] = (idx, paint, None, uvs)
    return sh, el, shoulder, about_x


def build_person(name, who, level):
    """The person in full (`near`), in detail (`hi`) or their middle version (`mid`). Returns the Geo."""
    if who.get("carries"):
        return carried(name, who, level)
    name = who.get("of", name)
    fine, lv, h = level == "hi", LEVELS[level], HEADS[name]
    coat, dress = who.get("coat"), who.get("dress")
    g = Geo()
    chin, marks = head(g, name, who["height"], level, who)
    hs = h.get("joint", h["scale"])
    k = (chin - who["throat"] * hs) / BODY_TOP
    sh, (cx, cy), (wx, wy), (hx, hy) = who["shoulder"], who["chest"], who["waist"], who["hip"]
    nr, bust = who["neck"] * hs / k, who["bust"]
    # Coarse rings cut inside the curve they stand for: a little bigger, they fill the same outline.
    full = {22: 1.0, 8: 1.03, 6: 1.05}[lv["torso"]]

    # Standing easy, as people do: the weight on one leg, the hips out over it and tipped up on that side, the shoulders tipped the
    # other way over them, the other foot forward and turned out; the chest a little back, the neck leaning forward from it and the
    # head on one side.
    rest = who.get("rest", 1 if name == "woman" else -1)   # the side of the leg at ease
    sway, tilt, stoop = -rest * who.get("sway", .036), rest * who.get("tilt", .10), who.get("stoop", .3)
    ahead = (.010 + .034 * stoop) * k                      # how far the head stands forward of the shoulders
    aside = -sway * .25 * k

    def ease(z, a, b):
        t = min(max((z - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)

    def hips(z):
        """How far to a side the body is at a height."""
        return sway * (1 - 1.25 * ease(z, .95, 1.36))

    def tipped(x, z):
        """How much higher the body is at `x` from its middle: the hips' slope below, the shoulders' above."""
        return x * (tilt * ease(z, 1.12, 1.38) * (1 - ease(z, 1.42, 1.50)) - rest * .06 * (1 - ease(z, .97, 1.12)))

    neck_pivot = Vector((0, 0, chin + 0.01 * hs))
    moved = sorted({i for idx, _, part, _ in g.faces if part == "head" for i in idx})
    for i, p in zip(moved, turned([g.verts[i] for i in moved], neck_pivot, who.get("yaw", 0), who.get("cock", -rest * .055), who.get("nod", .02))):
        g.verts[i] = p + Vector((aside, ahead, 0))

    # The top: (height, half-width, depth in front, depth behind, how square, how far forward).
    back = -.004 - .016 * stoop
    # (It hangs from the shoulder blades and the chest, in to the small of the back and the waist, and out again over the seat.)
    body = [(.892, hx * 1.07, hy * 1.09, hy * 1.23, 2.35, .010), (.955, hx * 1.05, hy * 1.04, hy * 1.13, 2.35, .011),
            (1.02, hx * .50 + wx * .47, hy * .48 + wy * .50, hy * .40 + wy * .54, 2.2, .016), (1.10, wx * .97, wy * 1.02, wy * .82, 2.1, .018),
            (1.18, wx * .50 + cx * .46, (wy + cy * bust) * .49, (wy + cy) * .44, 2.2, .010), (1.27, cx * .97, cy * (.97 * bust), cy * .96, 2.25, back * .3),
            (1.335, cx * 1.03, cy * (.86 + (bust - 1) * .45), cy * 1.00, 2.5, back * .8), (1.375, sh * .82, cy * .76, cy * .95, 2.5, back),
            (1.405, sh * .68, max(cy * .68, nr * 1.22), cy * .88, 2.2, back), (1.432, sh * .56, max(cy * .58, nr * 1.20), max(cy * .76, nr * 1.4), 2.0, back * .7),
            (1.452, sh * .40, nr * 1.24, nr * 1.45, 2.0, back * .35), (1.468, nr * 1.30, nr * 1.24, nr * 1.30, 2.0, back * .1 + .004)]
    if who.get("tucked"):
        # (Nothing hangs over the hips: the waistband runs into the legs.)
        body[0:2] = [(.850, hx * 1.02, hy * .97, hy * 1.03, 2.3, .003), (.955, hx * 1.01, hy * 1.00, hy * 1.10, 2.35, .011)]
    belly = who.get("belly", 0)
    body = [(z, a, b + belly * math.exp(-((z - 1.07) / .13) ** 2), *row) for z, a, b, *row in body]
    low = .850 if who.get("tucked") else .892
    if coat:
        # Standing off the body, most over the hips, straight down to its hem; no waist to speak of.
        off, wide = coat["off"], body[1][1] + coat["off"]
        body = [(z, max(a + off * .8, wide * .92) if z < 1.2 else a + off * (.8 if z < 1.36 else .35), b + off, c + off, *row) if z < 1.42 else
                (z, a * 1.05, b * 1.08, c * 1.08, *row) for z, a, b, c, *row in body]
        low = coat["hem"]
    if dress:
        low = dress["hem"]
    if coat or dress and low < .892:
        z, a, b, c, *row = body[0]
        out = coat["flare"] if coat else dress["flare"]
        body = [(low, a + out, b + out * 1.1, c + out * 1.1, 2.2, .006), *([(.70, a + out * .45, b + out * .45, c + out * .45, 2.3, .006)] if low < .62 else []), *body]
        if out < 0:
            # Elastic at the hem, and the cloth blousing over it.
            body.insert(1, (low + .045, a + .012, b + .014, c + .014, 2.3, .006))
    if name == "child":
        body = [(z, a, b, c, d, e + (.006 if 0.95 < z < 1.2 else 0)) for z, a, b, c, d, e in body]
    # The shoulders' slope climbs to the collar (more on a child, whose head sits low on them).
    body = [(z + who["lift"] * min(max((z - 1.36) / .12, 0), 1) ** 1.5, *row) for z, *row in body]
    given = lv["body"]
    if given and low < .892:
        first = [] if level == "mid" else [low + .045] if coat and coat["flare"] < 0 else [.930] if low < .80 else []
        given = [low] + ([.70] if low < .62 and level == "near" else []) + first + given[(2 if first and level == "near" and not dress else 1):]
    if given and who.get("stripe") and level == "near":
        given = [z for z in given if z != 1.24] + [1.215, 1.268]
        given.sort()
    zs = heights(given, low, 1.468 + who["lift"], lv.get("step"))
    zs = zs[:-1] + [1.468 + who["lift"]]
    folds = SHIRT_FOLDS if fine else []
    # An open jacket's or a yoke's lines need a side square to the front.
    opened = who.get("open")
    start = {22: 90, 8: 22.5 if opened or who.get("block") else 0, 6: 60 if opened else 90}[lv["torso"]]
    rings = []
    for z in zs:
        rx, fr, bk, power, y0 = along(body, z)
        loop = ring((hips(z) * k, y0 * k, z * k), rx * k * full, fr * k * full, bk * k * full, lv["torso"], power, start=start)
        loop = creased(loop, (hips(z) * k, y0 * k), folds, z, k * .78)
        # The neck of the top scooped at the front and high at the back; the hem a little lower behind.
        t = max((z - who["lift"] - 1.42) / .045, 0)
        for v in loop:
            v.z += tipped(v.x, z)
            v.z -= max(v.y, 0) * .36 * t
            if who.get("block") and 1.20 < z < 1.30:
                v.z += (abs(v.x) / (rx * k) - .55) * .085 * k      # (the yoke comes to a point at the breastbone)
            if level == "near" and z < 1.30:
                # Cloth hangs unevenly: caught on one hip, blousing over the other, each hoop's own way.
                a = math.atan2(v.y, v.x)
                give = (.0065 * math.sin(2 * a + 31 * z + sh * 90) + .0055 * math.sin(3 * a - 47 * z)) * k
                v.x, v.y = v.x + math.cos(a) * give, v.y + math.sin(a) * give
                if z < low + .038 and not who.get("tucked"):
                    v.z += .008 * k * math.sin(3 * a + sh * 70)
            if z < low + .038 and not who.get("tucked"):
                v.z += (-.012 * k if v.y < 0 else .006 * k) + (.005 * k * math.sin(3 * math.atan2(v.y, v.x)) if fine else 0)
        rings.append(loop)
    n = lv["torso"]
    if fine:
        # Turned hem, and a ribbed collar standing off the neck.
        hem = [Vector((v.x * .975, v.y * .965, v.z + .004 * k)) for v in rings[0]]
        inner = [Vector((v.x * .93, v.y * .92, v.z + .030 * k)) for v in rings[0]]
        top = rings[-1]
        seam = [Vector((v.x * .975, v.y * .975, v.z + .002 * k)) for v in top]
        rib = [Vector((v.x * 1.005, v.y * 1.005, v.z + .005 * k)) for v in top]
        lip = [Vector((v.x * .935, v.y * .935, v.z + .014 * k)) for v in top]
        inside = [Vector((v.x * .87, v.y * .87, v.z - .006 * k)) for v in top]
        if who.get("collar"):
            up = who["collar"]
            rib = [Vector((v.x * 1.03, v.y * 1.03, v.z + up * .5 * k)) for v in top]
            lip = [Vector((v.x * 1.0, v.y * 1.0 + ahead * .5, v.z + (up + max(-v.y, 0) * .15) * k)) for v in top]
            inside = [Vector((v.x * .86, v.y * .86, v.z + .2 * up * k)) for v in top]
        rings = [inner, hem] + rings + [seam, rib, lip, inside]
        zs = [zs[0]] * 2 + zs + [9] * 4
    elif level == "near":
        if who.get("collar"):
            rings.append([Vector((v.x * 1.06, v.y * 1.06 + ahead * .5, v.z + (who["collar"] - (.022 if opened and v.y > 0 else 0)) * k)) for v in rings[-1]])
            zs = zs + [9]
        # A crew neck's low rib, closing on the base of the neck.
        rings.append([Vector((v.x * .84, v.y * .86 + ahead * .25, v.z + (-.016 if who.get("collar") else .010) * k)) for v in rings[-1]])
        zs = zs + [9]
    else:
        rings[-1] = [Vector((v.x * .88, v.y * .88, v.z)) for v in rings[-1]]     # (closed on the neck: no rib)
    if coat or dress:
        def hoop(i):
            z = zs[i]
            cloth = "shirt_b" if who.get("block") and z > (1.255 if who.get("stripe") else 1.27 if fine else 1.23) else "shirt"
            if who.get("stripe") and 1.20 < z < 1.255:
                cloth = "hat"
            return cloth + "|.82" if z == 9 or (fine and i < 3) else cloth
    elif fine:
        def hoop(i):
            z = (zs[i] + zs[min(i + 1, len(zs) - 1)]) / 2
            return "shirt_b|.84" if z > 5 or i == len(zs) - 5 else "shirt|.86" if i < 3 else "shirt_b" if .98 < z < 1.40 and int((z - .902) / .045) % 2 else "shirt"
    elif level == "near":
        def hoop(i):
            return "shirt_b|.82" if i == len(zs) - 2 else "shirt_b" if i in (1, 3) else "shirt"
    else:
        def hoop(i):
            return "shirt_b" if i == 1 else "shirt"
    top_paint = hoop
    if who.get("tucked"):
        # The top tucked into jeans that come up to the waist.
        def hoop(i):
            return "trousers" if zs[min(i + 1, len(zs) - 1)] < 1.125 else top_paint(i)

    def front(i, j):
        """What shows between the two sides of an open jacket: the top under it."""
        if not opened:
            return None
        a = start + 360 * (j + .5) / n
        a = (a - 90 + 180) % 360 - 180
        return "shirt_b" if abs(a) < 26 and zs[i] < 1.46 and (not fine or i > 2) else None
    g.loft(rings, hoop, None, paint_at=front)

    if who.get("hood") and level != "mid":
        # Thrown back: a roll of cloth round behind the neck, from shoulder to shoulder.
        turns = {"hi": 13, "near": 5}[level]
        arc = [math.radians(200 + 140 * i / (turns - 1)) for i in range(turns)]
        fat = [.012 + .026 * math.sin(math.pi * i / (turns - 1)) for i in range(turns)]
        path = [Vector((math.cos(a) * .098 * k, (math.sin(a) * .092 + .004) * k, (1.462 + who["lift"] - .036 * abs(math.cos(a)) + .010) * k)) for a in arc]
        pipe(g, path, [(1.35 * f * k, .85 * f * k) for f in fat], {"hi": 9, "near": 4}[level], "shirt|.92", None, across=Vector((0, 0, 1)), base=True)

    # The trousers: two legs that meet down the middle from the waist to the crotch. (Height, half-width, depth in front,
    # depth behind, how far the foot's step has carried it, how far forward of that.) From the knee down it's the shins'
    # paint, bare under shorts, so it's a calf as well as a trouser leg.
    slim = {"man": 1.0, "woman": .95, "child": 1.02}[name]
    leg = [(.020, .046, .055, .054, 1.0, .002), (.055, .046, .057, .053, .99, .004), (.095, .0405, .044, .050, .95, -.004), (.16, .043, .045, .056, .87, -.010), (.27, .053, .048, .073, .74, -.014),
           (.35, .056, .050, .076, .63, -.010), (.43, .051, .055, .060, .53, .004), (.49, .053, .064, .055, .46, .012), (.56, .061, .071, .062, .37, .014),
           (.66, .077, .083, .080, .23, .012), (.74, .088, .093, .095, .12, .007), (.80, hx * .56, .096, .110, .04, .001), (.86, hx * .535, hy * .93, hy * 1.00, 0, 0),
           (.915, hx * .46, hy * .80, hy * .78, 0, 0), (.945, hx * .36, hy * .60, hy * .56, 0, 0)]
    cut_off, tights, warmers = who.get("shorts"), who.get("tights"), who.get("warmers")
    if tights:
        leg = [(z, w * (.72 if z < .5 else .86 if z < .70 else 1), a * (.76 if z < .5 else .88 if z < .70 else 1), b * (.82 if z < .5 else .90 if z < .70 else 1), *row) for z, w, a, b, *row in leg]
    if warmers:
        # Slouched round the ankle and up the shin, wider than the leg they're on.
        leg = [(z, w * 1.85, a * 1.72, b * 1.55, *row) if z < .35 else (z, w, a, b, *row) for z, w, a, b, *row in leg]
    lzs = heights(lv["legs"], .020, .930, .0250)
    if cut_off:
        lzs = lzs if fine else [.030, .31, .60] if level == "near" else [.030, .60]
        lzs = [z for z in lzs if z < max(.61, cut_off + .06)] if fine else [*lzs[:-1], max(.60, cut_off + .05)]   # (up inside the shorts, however short)
    elif warmers and not fine:
        lzs = [.026, .13, .335, .36, .56, .930] if level == "near" else [.030, .31, .924]
    if low < .84 and not cut_off:
        # (Only as far up as shows under the hem.)
        lzs = [z for z in lzs if z < low + .03] + [low + .08]
    if fine:
        lzs = [z for i, z in enumerate(lzs) if z < .13 or .43 < z < .60 or .72 < z < .85 or i % 2 == 0]
    cut = {12: 1.01, 6: 1.06, 4: 1.12}[lv["leg"]]
    girth = who.get("legs", 1)
    seated = who.get("seated")

    def limb(z, side, wider=1.0, bare=False):
        """One ring of a leg."""
        free = side == rest
        ankle = (0.150 if free else 0.082) * (0.90 if name == "woman" else 1)
        stride = 0.100 if free else -0.034
        w, fr, bk, step, forward = along(leg, z)
        thigh = min(max((z - .55) / .2, 0), 1)
        # (A bare leg is slighter than a trouser's, and drawn in to the ankle.)
        slight = (.66 + .20 * ease(z, .05, .32)) if dress or bare else 1
        w, fr, bk = (q * (slim * girth if z < .78 else 1) * cut * slight * wider for q in (w, fr, bk))
        if free and .36 < z < .66:
            forward += .046 * math.cos((z - .51) / .15 * math.pi / 2)
        centre = side * (hx * .50 * (1 - step) + ankle * step)
        c = (centre * k, (stride * step + forward) * k, z * k)
        loop = ring(c, w * k, fr * k, bk * k, lv["leg"], 2.0 + .25 * thigh * min(max((.86 - z) / .06, 0), 1))
        if fine and not (bare or dress or tights):
            loop = creased(loop, c, [Fold(f.z + (.006 if free else 0), f.deg if side > 0 else 180 - f.deg, f.run * side, f.wide, f.reach, f.proud) for f in LEG_FOLDS], z, k)
        flat = []
        for v in loop:
            if v.x * side < (.030 * k if z > .74 else 0):
                v.x = 0.0
            if v.x == 0:
                flat.append(v)
            v.x += sway * (1 - step) * k
            if level == "near" and not bare and v.x != 0 and .2 < z < .8:
                # (Cloth that has been sat in: no two of its rings alike.)
                give = .0045 * math.sin(3 * math.atan2(v.y - c[1], (v.x - c[0]) * side) + 41 * z + side) * k
                v.x, v.y = v.x + math.copysign(give, v.x - c[0]) * .6, v.y + give
            # The cuff is cut to the shoe: up over the laces, down at the heel.
            if z < .06:
                v.z += max(v.y - c[1], -.02 * k) * .42 * (1 - z / .06)
        if level == "mid" and z > .9:
            for v in loop:
                v.x, v.y = v.x * .90, v.y * .85       # (its waist kept inside the shirt's few sides)
        return loop, flat

    for side in (() if seated else (-1, 1)):
        free = side == rest
        ankle = (0.150 if free else 0.082) * (0.90 if name == "woman" else 1)
        stride = 0.100 if free else -0.034
        flat = []

        def ringed(zs, **how):
            loops = []
            for z in zs:
                loop, edge = limb(z, side, **how)
                loops.append(loop)
                flat.extend(edge)
            return loops

        def inner(pts):
            return all(any(p is q for q in flat) for p in pts)

        def cloth(zs):
            def paint(i):
                z = (zs[i] + zs[i + 1]) / 2
                if dress and not who.get("leggings"):
                    return "skin"
                if warmers:
                    return "trousers_b" if z < .35 else "trousers"
                return "trousers_b" if z < .49 else "trousers"
            return paint
        g.loft(ringed(lzs, bare=bool(cut_off)), (lambda i: "skin") if cut_off else cloth(lzs), None, skip=inner)
        if cut_off:
            # Shorts, standing off the thigh at their hem.
            szs = [cut_off, cut_off + .03, .70, .77, .84, .93] if fine else [cut_off, .76, .930] if level == "near" else [cut_off, .924]
            loops = [limb(z, side, wider=1.10 if z < .75 else 1.03 if z < .85 else 1)[0:2] for z in szs]
            for _, edge in loops:
                flat.extend(edge)
            g.loft([loop for loop, _ in loops], lambda i: "trousers", None, skip=inner)
        turn = side * (.52 if free else .20)
        shoe(g, side * ankle * k, k, level, stride * k, turn)

    # The neck, from inside the collar up into the head, leaning forward as it rises.
    neck_top = chin + marks.neck.z + .010 * h["scale"]
    r = who["neck"] * hs * (.95 if fine else 1.0)
    thin = who["stub"] * hs                               # inside the cut under the head
    z0 = ((1.463 if fine else 1.448) + who["lift"]) * k
    table = [(0, r * 1.26, r * 1.22, r * 1.26, 0), (.35, r * 1.13, r * 1.08, r * 1.12, .30), (.65, r, r * .93, r, .65), (1, thin, thin * .95, thin * .98, 1)]
    ts = [0, .25, .45, .65, .85, 1] if fine else [0, 1]
    loops = [ring((aside * t, along(table, t)[3] * (ahead + .006 * k) - .003 * k * (1 - t), z0 + (neck_top - z0) * t), *along(table, t)[:3], lv["neck"], start=start if level == "near" else 90) for t in ts]
    for v in loops[0]:
        v.z -= max(v.y, 0) * .36                          # (its foot slants as the collar does, and closes it from inside)
    if level == "near":
        loops[0] = [v.copy() for v in rings[-1]]           # (or grows straight out of the rib)
        for v in loops[-1]:
            v.z += .012 * hs                              # (and runs out of sight under the hair, however the head turns)
            v.y = ahead + (v.y - ahead) * (.88 if v.y < ahead else 1)
    g.loft(loops, lambda i: "skin", None)

    # The arms, hanging straight down from the shoulders: the sleeve (upper arm) about the shoulder, the forearm and
    # hand about the elbow, each rounded over its pivot so it stays whole as it turns. (The joint is inside the shoulder, a hand's
    # breadth in from its edge and under it, so that a raised arm lifts out of the slope of the shoulder rather than standing on it.)
    el = UPPER_ARM * k
    girth = {"man": 1.0, "woman": .80, "child": .98}[name] * who.get("arms", 1) * (1 + 7 * coat["off"] if coat else 1 + 1.5 * belly)
    sleeve = [(-.030, .012, .012), (-.016, .027, .032), (.004, .0370, .0450), (.050, .0425, .0520), (.100, .0430, .0510), (.150, .0455, .0525), (.205, .0490, .0560)]
    bare = [(.14, .0410, .0470), (.20, .0405, .0460), (.26, .0380, .0425), (UPPER_ARM, .0362, .0400)]
    if coat:
        # A sleeve all the way down, narrowing to its cuff: the upper arm's runs in under the rest of it, so no edge shows.
        sleeve = sleeve[:-2] + ([(.150, .0480, .0540), (.205, .0470, .0525)] if who.get("block") else [(.150, .0435, .0495), (.205, .0415, .0465)])
        bare = [(.14, .0400, .0450), (.20, .0430, .0480), (.26, .0435, .0475), (UPPER_ARM, .0425, .0465)]
    fore = [(0, .0362, .0400), (.045, .0372, .0408), (.100, .0350, .0385), (.170, .0290, .0325), (.225, .0225, .0275), (.255, .0200, .0255)]
    if coat:
        fore = [(0, .0425, .0465), (.045, .0415, .0455), (.100, .0395, .0435), (.170, .0365, .0400), (.225, .0335, .0370), (.255, .0290, .0335)]
    arms_from = len(g.verts)
    for side, tag in ((-1, "left"), (1, "right")):
        out = side * sh * .87
        x, sz = (out + hips(JOINT)) * k, (JOINT + tipped(out, JOINT)) * k
        upper, lower = "arm-" + tag, "forearm-" + tag
        g.pivots[upper] = Vector((x, 0, sz))
        g.pivots[lower] = Vector((x, 0, sz - el))
        ds = lv["sleeve"] or [.205, .194, .168, .140, .110, .080, .050, .022, .006, -.010, -.022]
        wide = girth * {11: 1.0, 6: 1.10, 4: 1.12}[lv["arm"]] * k
        # The arm hangs a little out from under its joint, and comes back in to the hand.
        bow = lambda d: side * (.003 + .007 * min(max(d / UPPER_ARM, 0), 1)) * k
        loops = []
        for d in ds:
            rx, ry = along(sleeve, d)
            mid = x + bow(d) - side * max(.045 - d, 0) * .62 * k          # (its top leaning in to the shoulder)
            loop = ring((mid, 0, sz - d * k), rx * wide, ry * wide, ry * wide, lv["arm"], start=135 if level == "mid" else 90)
            if fine and d < .19:
                loop = creased(loop, (mid, 0), [Fold(f.z, f.deg if side > 0 else 180 - f.deg, f.run * side, f.wide, f.reach, f.proud * .8) for f in SLEEVE_FOLDS], -d, k)
            for v in loop:
                # The shoulder rounds off outwards; the opening hangs lower outside.
                v.z -= side * (v.x - mid) * (.50 * min(max((.07 - d) / .06, 0), 1) + (.10 if d > .18 else 0))
            loops.append(loop)
        if fine:
            # The cuff's turned edge, and the inside of the sleeve.
            for t, up in ((.93, .001), (.86, .030)):
                loops.insert(0, [Vector((x + bow(.2) + (v.x - x - bow(.2)) * t, v.y * t, v.z + up * k)) for v in (loops[0] if t == .93 else loops[1])])
        g.loft(loops, lambda i: "arm_shirt|.95" if fine and i < 3 else "arm_shirt", upper, apex_hi=Vector((x - side * .062 * k, 0, sz + .043 * k)))
        # Below the sleeve, the arm itself (the forearms' paint: a long sleeve colours both).
        # The elbow is one ring, the same corners, shading and normals on the upper arm and the forearm, so it shows no joint; the upper
        # arm ends in a ball inside the forearm, the elbow's point when it bends.
        n = lv["fore"]
        turn = 135 if level == "mid" else 90
        fat = {9: 1.0, 6: 1.05, 4: 1.12}[n] * girth * k
        wide = (girth * .8 + .2) * {9: 1.0, 6: 1.05, 4: 1.12}[n] * k
        ex, (ew, ed) = x + bow(UPPER_ARM), [q * fat for q in along(bare, UPPER_ARM)]
        loops = [ring((x + bow(d), 0, sz - d * k), *[along(bare, d)[q] * fat for q in (0, 1, 1)], n, start=turn) for d in ([UPPER_ARM, .14] if coat and not fine else lv["bare"])]
        balls = [(.82, .57), (.45, .89)] if fine else []
        loops = [ring((ex, 0, sz - el - ed * down), ew * out, ed * out, ed * out, n, start=turn) for out, down in reversed(balls)] + loops
        ids = g.loft(loops, lambda i: "arm_skin", upper)
        tip = g.v((ex, 0, sz - el - ed * (1.0 if fine else .85)))
        for j in range(n):
            g.face([ids[0][(j + 1) % n], ids[0][j], tip], "arm_skin", upper)
        joint = [ids[len(balls)]]
        wrist = sz - el - FOREARM * k
        # The forearm hangs a little outwards, to stand the hand off a hip or a coat, and the hand straight down from it, so that
        # its palm is square to the other one's.
        stand = (.006 if name != "woman" else .038 if level == "mid" else .024) + (coat["off"] * .8 if coat else 0)
        loops = []
        for d in lv["forearm"] and ([.255, 0] if coat else lv["forearm"]) or [.255, .225, .180, .135, .090, .045, 0]:
            t = min(d / .06, 1)
            loops.append(ring((x + side * (.010 + (stand - .007) * min(max(d / FOREARM, 0), 1)) * k, 0, sz - el - d * k),
                              *[along(fore, d)[q] * (fat * (1 - t) + wide * t) for q in (0, 1, 1)], n, start=turn))
        joint.append(g.loft(loops, lambda i: "arm_skin", lower)[-1])
        for ids in joint:
            for i in ids:
                p = g.verts[i]
                g.fixed[i] = Vector(((p.x - ex) / ew ** 2, p.y / ed ** 2, 0)).normalized()
        hand(g, x + side * (.003 + stand) * k, side, wrist, k * (.95 if name == "woman" else 1), lower, level)
    for v in g.verts[arms_from:]:
        v.y += (back + .002) * k
    for part, p in g.pivots.items():
        p.y = (back + .002) * k
    g.pivots["head"] = neck_pivot + Vector((aside, ahead, 0))
    g.k, g.drop = k, 0
    if seated == "chair":
        sit(g, who, level, .935 * k - .46)
    return g


def lap(g, hips, knees, ankles, k, level, shin="trousers_b", girth=1.0):
    """The legs of someone sitting: thighs out to the knees, shins down (or hanging) to the ankles, shoes on the ends."""
    n = {"hi": 10, "near": 6, "mid": 3}[level]
    for side, hip, knee, ankle in zip((-1, 1), hips, knees, ankles):
        a, b = [q * girth * k for q in (.078, .072)], [q * girth * k for q in (.058, .058)]
        down = (ankle - knee).normalized()
        cap = knee + (knee - hip).normalized() * .046 * k + down * .012 * k
        g.loft(pipe_rings([hip, hip.lerp(knee, .72), cap], [a, b, (b[0] * .78, b[1] * .74)], n), lambda i: "trousers", None, cap_hi=True)
        g.loft(pipe_rings([knee + down * .012 * k, knee.lerp(ankle, .35), ankle], [(b[0] * .80, b[1] * .74), (.054 * k * girth, .056 * k * girth), (.038 * k, .042 * k)], n), lambda i: shin, None)


def pipe_rings(path, radii, n):
    """`pipe`'s rings alone, each square to the path, their first corner to the side."""
    out = []
    for i, p in enumerate(path):
        t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        u = (Vector((1, 0, 0)) - t * t.x).normalized()
        v = t.cross(u)
        a, b = radii[i]
        out.append([p + u * (math.cos(w) * a) + v * (math.sin(w) * b) for w in (2 * math.pi * j / n for j in range(n))])
    return out


def box(g, lo, hi, paint, part=None, lid=None):
    """A box from corner to corner, but for its underside; its top in `lid`'s paint."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    p = [g.v(q) for q in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
    for f in ((0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
        g.face([p[i] for i in f], paint, part)
    g.face([p[i] for i in (4, 5, 6, 7)], lid or paint, part)


def sit(g, who, level, dz):
    """Someone built without legs sat down in a folding chair (a canvas seat and back on crossed tubes), `dz` lower than they stood, their
    feet out in front, a picnic cooler beside them."""
    k = g.k
    down = Vector((0, 0, dz))
    g.verts = [p - down for p in g.verts]
    g.pivots = {part: p - down for part, p in g.pivots.items()}
    g.drop = dz
    hx = who["hip"][0] * k
    knees = [Vector((-.115 * k, .43 * k, .475)), Vector((.150 * k, .41 * k, .485))]
    ankles = [Vector((-.120 * k, .55 * k, .062 * k)), Vector((.170 * k, .36 * k, .062 * k))]
    lap(g, [Vector((side * hx * .52, .01, .485)) for side in (-1, 1)], knees, ankles, k, level, girth=who.get("legs", 1))
    for side, a in zip((-1, 1), ankles):
        shoe(g, a.x, k, level, a.y, side * .25)
    # The chair: seat, back, and a cross of tubes each side.
    seat, half = .435, max(.25, hx + .06)
    box(g, (-half, -.20, seat - .025), (half, .25, seat), "hat|.92")
    b = [g.v(q) for q in ((-half, -.185, .60), (half, -.185, .60), (half, -.245, .90), (-half, -.245, .90))]
    f = [g.v(q) for q in ((-half, -.215, .60), (half, -.215, .60), (half, -.275, .90), (-half, -.275, .90))]
    g.face([b[i] for i in (3, 2, 1, 0)], "hat|.92", None)
    g.face(f, "hat|.8", None)
    g.face([f[3], f[2], b[2], b[3]], "hat", None)
    if level != "mid":
        tube = {"hi": 6, "near": 3}[level]
        for x in (-half, half):
            for path in ([(x, .24, seat - .01), (x, -.23, 0)], [(x, -.265, .90), (x, -.19, seat), (x, .22, 0)]):
                g.loft(pipe_rings([Vector(p) for p in reversed(path)], [(.011, .011)] * len(path), tube), lambda i: "sole|.8", None)
    # The cooler, its lid in the chair's colour, a drink on top.
    x = half + .09
    box(g, (x, -.12, 0), (x + .24, .26, .27), "sole", lid="hat")
    box(g, (x - .01, -.13, .27), (x + .25, .27, .32), "hat")


def carried(name, who, level):
    """Someone with a child on their shoulders, whom the crowd's shader moves as it does anyone: the child's head and arms are the parts it
    turns, waves and cheers with; the one carrying them holds on to their ankles, and their own head (`bearer`) goes with their body."""
    little, tag = dict(PEOPLE["child"], **who["carries"]), dict(near="near", mid="mid", hi="hi")[level]
    man = build_person(name, {k: v for k, v in who.items() if k != "carries"}, tag)
    sky = tones(man, man.triangles())
    top = man.pivots["arm-right"].z + .055 * man.k
    kid = build_person("child", little, tag)
    lift = Vector((0, -.120, top - .905 * kid.k))
    kid.verts = [p + lift for p in kid.verts]
    kid.pivots = {part: p + lift for part, p in kid.pivots.items()}
    kid.drop = -lift.z
    seat = top + .045
    ankles = [Vector((side * .110, .165, top - .165)) for side in (-1, 1)]
    lap(kid, [Vector((side * .045, -.10, seat)) for side in (-1, 1)], [Vector((side * .125, .105, seat + .008)) for side in (-1, 1)], ankles, .62, level, shin="skin")
    for a in ankles:
        pipe(kid, [a + Vector((0, -.018, -.004)), a + Vector((0, .080, -.030))], [(.024, .030), (.022, .017)], 4, "shoes", None, across=Vector((1, 0, 0)), start=math.pi / 4, base=True)
    kid.faces = [(idx, "hat" + paint[5:] if paint.partition("|")[0] in ("shirt",) else "hat" + paint[7:] if paint.partition("|")[0] == "shirt_b" else
                  "hat" + paint[9:] if paint.partition("|")[0] == "arm_shirt" else paint, part, uvs) for idx, paint, part, uvs in kid.faces]
    skies = tones(kid, kid.triangles())
    for tag in ("left", "right"):
        armed(man, tag, HOLDING)
    man.pivots["bearer"] = man.pivots.pop("head")
    man.faces = [(idx, paint, "bearer" if part == "head" else part, uvs) for idx, paint, part, uvs in man.faces]
    g, n = man, len(man.verts)
    g.sky = {(None if part and part.startswith(("arm", "forearm")) else "bearer" if part == "head" else part, i): t for (part, i), t in sky.items()}
    g.sky.update({(part, i + n): t for (part, i), t in skies.items()})
    g.verts += kid.verts
    g.faces += [([i + n for i in idx], paint, part, uvs) for idx, paint, part, uvs in kid.faces]
    g.fixed.update({i + n: q for i, q in kid.fixed.items()})
    g.pivots.update(kid.pivots)
    return g


def build_far(name, who):
    """The person far off, 60 triangles (whole crowds of them are drawn): tapering legs, a body with shoulders, a head and its hair, and the two
    arms, their sleeves and hands."""
    g = Geo()
    name = who.get("of", name)
    k, sh = who["height"] / 1.78, who["shoulder"]
    (cx, cy), (hx, hy) = who["chest"], who["hip"]
    coat, dress, worn, hood = who.get("coat"), who.get("dress"), who.get("hat") if who.get("hat") not in ("band", "visor") else None, who.get("style") == "hood"
    off, low = coat["off"] if coat else 0, min((coat or dress or {}).get("hem", .885), .885)
    s = HEADS[name]["scale"]
    chin = who["height"] - .24 * s

    def prism(rows, n, paint_of, part, start, **ends):
        return g.loft([ring((x, y, z), rx, ry, ry, n, start=start) for x, y, z, rx, ry in rows], paint_of, part, **ends)

    for side in (() if who.get("seated") else (-1, 1)):
        prism([(side * .125 * k, .03 * k, 0, .058 * k, .11 * k), (side * hx * .48 * k, 0, .92 * k, hx * .54 * k, hy * .96 * k)], 3, lambda i: "skin" if dress else "trousers", None, 90)
    flare = (coat or dress or {}).get("flare", 0) + off
    prism([(0, 0, low * k, (hx + flare) * 1.56 * k, (hy + flare) * 1.52 * k), (0, who.get("belly", 0) * .5 * k, 1.39 * k, (cx + off) * 1.48 * k, (cy + off) * 1.36 * k)], 4,
          lambda i: "shirt", None, 45, apex_hi=Vector((0, 0, 1.500 * k)))
    # The face picture on the one flat face there is, from the neck to the brow: its eyes at the head's own height, its foot
    # at the picture's.
    foot, eye = 1.418 * k, chin + .112 * s

    def uv_of(p):
        u = .5 + LAYOUT["eye_u"] * p.x / (.031 * s)
        v = LAYOUT["eye_v"] * (p.z - foot) / (eye - foot)
        return min(max(u, .004), .996) * .5, .5 + min(max(v, .004), .996) * .5
    # The head: a face in front, hair behind (and at the sides, a bob's) and over the top.
    rows = [ring((0, .014 * s, 1.418 * k), .076 * s, .084 * s, .084 * s, 4, start=45), ring((0, .002, chin + .165 * s), .110 * s, .130 * s, .130 * s, 4, start=45)]
    lo, hi = [[g.v(p) for p in row] for row in rows]
    wide = 1.5 if worn == "sun" else 1.12 if worn or hood else 1.2 if who.get("style") in ("big", "perm", "cloud") else 1
    if wide > 1:
        for q in hi:
            g.verts[q].x, g.verts[q].y = g.verts[q].x * wide, g.verts[q].y * wide
    ridge = [g.v((x * s, -.008 * s, who["height"] + (.03 * s if worn or hood else 0))) for x in (.045, -.045)]
    for j in range(4):
        i = (j + 1) % 4
        behind = j == 2 or (j != 0 and who["long_hair"])
        front = [lo[j], lo[i], hi[i], hi[j]]
        g.face(front, "shirt" if hood and j != 0 else "hair" if behind else "face" if j == 0 else "skin", None, [uv_of(g.verts[q]) for q in front] if j == 0 else None)
        near = [ridge[0] if g.verts[q].x > 0 else ridge[1] for q in (hi[j], hi[i])]
        g.face([hi[j], hi[i]] + ([near[1], near[0]] if near[0] != near[1] else near[:1]), "shirt" if hood else "hat" if worn else "hair", None)
    for side, tag in ((-1, "left"), (1, "right")):
        x, part = side * sh * .93 * k, "arm-" + tag
        g.pivots[part] = Vector((x, 0, 1.42 * k))
        out = 90 - side * 90                                  # a corner to the outside, a flat side to the body
        prism([(x + side * .004 * k, 0, 1.10 * k, .062 * k, .066 * k), (x - side * .012 * k, 0, 1.405 * k, .060 * k, .072 * k)], 3, lambda i: "arm_shirt", part, out, cap_hi=True,
              skip=lambda pts: all(abs(p.x) < x * side - .015 * k for p in pts))      # (the side against the body: never seen)
        prism([(x, .012 * k, .73 * k, .026 * k, .038 * k), (x + side * .002 * k, 0, 1.12 * k, .046 * k, .048 * k)], 3, lambda i: "arm_skin" if coat else "skin", part, out)
    if who.get("seated") == "chair":
        dz = .935 * k - .46
        g.verts = [Vector((p.x, p.y, p.z - dz)) for p in g.verts]
        g.pivots = {part: p - Vector((0, 0, dz)) for part, p in g.pivots.items()}
        for side in (-1, 1):
            g.loft(pipe_rings([Vector((side * .08, 0, .48)), Vector((side * .14, .45, .47)), Vector((side * .14, .47, .02))], [(.07, .07), (.06, .06), (.05, .05)], 3), lambda i: "trousers", None)
        box(g, (-.27, -.24, .20), (.27, -.20, .90), "hat")
        box(g, (.36, -.12, 0), (.60, .26, .30), "sole", lid="hat")
    if who.get("carries"):
        kid, n = build_far("child", dict(PEOPLE["child"], **who["carries"])), len(g.verts)
        lift = Vector((0, -.10, 1.44 * k - .905 * kid.scale))
        g.pivots.clear()
        g.faces = [(idx, paint, None, uvs) for idx, paint, _, uvs in g.faces]
        g.verts += [p + lift for p in kid.verts]
        g.faces += [([i + n for i in idx], "hat" if paint in ("shirt", "arm_shirt") else paint, part, uvs) for idx, paint, part, uvs in kid.faces]
        g.pivots.update({part: p + lift for part, p in kid.pivots.items()})
    g.scale = k
    return g


# MARK: Writing

def to_app(p):
    """Blender's frame (z up, facing +y) to the app's (y up, facing -z)."""
    return (p.x, p.z, -p.y)


def number(x):
    s = format(x, ".5f").rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


PART_ORDER = [None, "bearer", "head", "arm-left", "forearm-left", "arm-right", "forearm-right"]


def shade(g, tris):
    """Each part's corners' share of open sky, for the detailed version's vertex colours: under the chin, inside the
    sleeves and hems, between the fingers and the legs. A part that moves shades only itself."""
    group = {None: 0, "head": 0, "arm-left": 1, "forearm-left": 2, "arm-right": 3, "forearm-right": 4}
    trees, normal = {}, {}
    for idx, _, part, _ in tris:
        trees.setdefault(group[part], []).append(tuple(idx))
        a, b, c = (g.verts[i] for i in idx)
        for i in idx:
            normal[(part, i)] = normal.get((part, i), Vector((0, 0, 0))) + (b - a).cross(c - a)
    trees = {q: heads.BVHTree.FromPolygons(g.verts, faces) for q, faces in trees.items()}
    # Even directions over a ball; each corner takes those on its own side.
    rays = []
    for i in range(72):
        z = 1 - (2 * i + 1) / 72
        a = i * 2.399963
        rays.append(Vector((math.cos(a) * math.sqrt(1 - z * z), math.sin(a) * math.sqrt(1 - z * z), z)))
    out = {}
    for (part, i), n in normal.items():
        n = n.normalized() if n.length else Vector((0, 0, 1))
        clear = total = 0.0
        for d in rays:
            w = d.dot(n)
            if w > .05:
                w *= 1.15 + .85 * d.z                       # the sky's light more than the ground's
                total += w
                if trees[group[part]].ray_cast(g.verts[i] + n * .0015, d, .22)[0] is None:
                    clear += w
        out[(part, i)] = .70 + .30 * (clear / max(total, 1e-6)) ** .8
    return out


def armhole(g, p, part, paint):
    """How near a corner of the top is to the seam between the sleeve and the body, from the shoulder down to the
    armpit (0 to 1): both sides are shaded alike there, so the sleeve grows out of the shoulder."""
    if paint not in ("shirt", "shirt_b", "arm_shirt"):
        return 0.0
    at = g.pivots["arm-right"]
    ease = lambda t: (lambda u: u * u * (3 - 2 * u))(min(max(t, 0), 1))
    across = (at.x + .006 * g.k - abs(p.x)) / (.030 * g.k) if paint == "arm_shirt" else (abs(p.x) / g.k - .085) / .040
    return ease(across) * ease((p.z - at.z) / g.k / .075 + 1.55)


def sewn(g, tris, normals):
    """The normals with the seam's two sides turned the same way: neither towards the arm nor towards the body."""
    out = []
    for (idx, paint, part, _), corners in zip(tris, normals):
        a, b, c = (g.verts[i] for i in idx)
        face, row = (b - a).cross(c - a).normalized(), []
        if part == "head" and paint == "hair" and g.brow:
            # Hair is lit as the round it lies on, not by its few faces.
            for i, n in zip(idx, corners):
                d = g.verts[i] - g.brow
                m = (n * .3 + Vector((d.x, d.y, max(d.z, 0))).normalized() * .7).normalized()
                row.append(m if m.dot(face) > .08 else n)
            out.append(row)
            continue
        for i, n in zip(idx, corners):
            w = armhole(g, g.verts[i], part, paint.partition("|")[0])
            m = Vector((n.x * (1 - w), n.y, n.z))
            row.append(m.normalized() if w and m.length > .15 and m.normalized().dot(face) > .08 else n)
        out.append(row)
    return out


def tones(g, tris):
    """The people's light and dark, for their corners' colours: soft shade where cloth and limbs lie close (under the arms, inside
    the sleeves, between the legs), and the folds' (`SHIRT_TONES`…), on whichever version. The parts shade each other
    half as much as themselves, since the arms move."""
    group = {None: 0, "bearer": 0, "head": 0, "arm-left": 1, "forearm-left": 1, "arm-right": 2, "forearm-right": 2}
    faces, normal, cloth, k = {}, {}, {}, g.k
    for idx, paint, part, _ in tris:
        faces.setdefault(group[part], []).append(tuple(idx))
        a, b, c = (g.verts[i] for i in idx)
        for i in idx:
            normal[(part, i)] = normal.get((part, i), Vector((0, 0, 0))) + (b - a).cross(c - a)
            cloth[(part, i)] = paint.partition("|")[0]
    trees = {q: heads.BVHTree.FromPolygons(g.verts, f) for q, f in faces.items()}
    rays = []
    for i in range(96):
        z = 1 - (2 * i + 1) / 96
        a = i * 2.399963
        rays.append(Vector((math.cos(a) * math.sqrt(1 - z * z), math.sin(a) * math.sqrt(1 - z * z), z)))
    out = {}
    for (part, i), n in normal.items():
        p, n = g.verts[i], g.fixed.get(i) or (n.normalized() if n.length else Vector((0, 0, 1)))
        clear = total = 0.0
        for d in rays:
            w = d.dot(n)
            if w <= .05:
                continue
            w *= 1.15 + .85 * d.z
            total += w
            for q, tree in trees.items():
                if q == group[part] and cloth[(part, i)] == "arm_skin":
                    continue                            # (the elbow's two halves lie in each other)
                hit = tree.ray_cast(p + n * .003, d, .30 * k)
                if hit[0] is not None and (q == group[part] or hit[3] > .012):
                    w *= 0 if q == group[part] else .45
            clear += w
        tone = .56 + .44 * (clear / max(total, 1e-6)) ** .8
        paint, z = cloth[(part, i)], (p.z + g.drop) / k
        if paint in ("shirt", "shirt_b"):
            table, deg = SHIRT_TONES, math.degrees(math.atan2(p.y, p.x))
        elif paint in ("trousers", "trousers_b"):
            side = 1 if p.x > 0 else -1
            table, deg = LEG_TONES, math.degrees(math.atan2(n.y, n.x * side))
        elif paint == "arm_shirt":
            side = 1 if group[part] == 2 else -1
            q = g.pivots[part]
            table, z, deg = SLEEVE_TONES, (p.z - q.z) / k, math.degrees(math.atan2(p.y, (p.x - q.x) * side))
        else:
            table, deg = [], 0
        if table:
            # Cloth a tone down, to leave its ridges room to catch the light; and the flanks under the arms.
            tone *= .93 * (1 + 1.25 * sum(f.at(z, deg) for f in table))
            if table is SHIRT_TONES:
                tone *= 1 - .24 * abs(n.x) ** 3 * math.exp(-((z - 1.24) / .13) ** 2) - .12 * math.exp(-((z - .905) / .03) ** 2)
        if paint == "arm_skin":
            # At the sleeve's own tone where it leaves the cuff, up to the hand's at the wrist: a long sleeve colours both,
            # and shouldn't look like a short one over another.
            tone *= 1 - .10 * min(max((UPPER_ARM + FOREARM - (JOINT - z)) / (UPPER_ARM + FOREARM - .21), 0), 1)
        # Skin keeps close to one tone from its light side to its shade: the light does the rest.
        if paint in ("skin", "face", "arm_hand"):
            tone = 1 - .42 * (1 - tone)
        elif paint == "arm_skin":
            tone = .9 + .42 * (tone - .9)
        if paint in ("face", "skin") and part == "head" and g.brow:
            # The forehead goes into the hair's own shade at the hairline, so there's no hard edge to it.
            tone *= 1 - .34 * min(max(((p - g.brow).z / g.head - .036) / .034, 0), 1)
        w = armhole(g, p, part, paint)
        out[(part, i)] = min(max(tone * (1 - w) + .85 * w, .46), 1.0)
    return out


def write_obj(g, name, level, folder, materials_path, pal):
    """The model as OBJ: its parts in turn (the body first, unnamed), each about its pivot, its paints as the crowd's
    tints, normals everywhere and the face's texture coordinates; its paints' colours in the folder's materials.json."""
    tris = g.triangles()
    normals = g.normals(tris)
    if level != "far" and "bearer" not in g.pivots:
        normals = sewn(g, tris, normals)
    suffix = {"near": "", "mid": ".mid", "far": ".far", "hi": ".hi"}[level]
    # (Far off, each part's average, so nobody brightens as they go.)
    plain = {"shirt": .85, "arm_shirt": .82, "trousers": .82, "skin": .93, "face": .93, "hair": .98, "hat": .9, "arm_skin": .82, "sole": .84}
    sky = getattr(g, "sky", None) or tones(g, tris) if level != "far" else {(part, i): plain[paint] for idx, paint, part, _ in tris for i in idx}
    lines = [f"# {name}{suffix}: {len(tris)} triangles. Written by Tools/models/people.py; its materials are in the folder's materials.json.",
             "# Parts the crowd moves: head (about the top of the neck; bearer, the head of someone carrying them), arm-* (shoulders) and forearm-* (elbows, under the shoulders)."]
    nv = nt = nn = 0
    colours = {}
    for part in PART_ORDER:
        mine = [(t, tri) for t, tri in enumerate(tris) if tri[2] == part]
        if not mine:
            continue
        pivot = g.pivots.get(part, Vector((0, 0, 0))) if part else Vector((0, 0, 0))
        if part:
            lines.append(f"o {part}")
            lines.append("# pivot " + " ".join(number(c) for c in to_app(pivot)))
        # Each corner, normal and texture coordinate once (the app shares a vertex wherever all three are the same).
        vs, ns, ts = {}, {}, {}
        for t, (idx, _, _, uvs) in mine:
            for j, i in enumerate(idx):
                trim = tris[t][1].partition("|")[2]
                if (i, trim, tris[t][1].startswith("sole")) not in vs:
                    nv += 1
                    vs[(i, trim, tris[t][1].startswith("sole"))] = nv
                    tone = f" {number(round(sky[(part, i)] * float(trim or (SOLE if tris[t][1].startswith('sole') else 1)), 3))}" * 3 if sky else ""
                    lines.append("v " + " ".join(number(c) for c in to_app(g.verts[i] - pivot)) + tone)
                nk = tuple(number(c) for c in to_app(normals[t][j]))
                if nk not in ns:
                    nn += 1
                    ns[nk] = nn
                    lines.append("vn " + " ".join(nk))
                if uvs:
                    tk = (number(uvs[j][0]), number(uvs[j][1]))
                    if tk not in ts:
                        nt += 1
                        ts[tk] = nt
                        lines.append(f"vt {tk[0]} {tk[1]}")
        for paint in list(dict.fromkeys(tri[1].partition("|")[0] for _, tri in mine)):
            mat = TINTS.get(paint, paint)
            if paint not in PLAIN:
                colours[mat] = {"color": kit._hex(kit.lin(pal[paint][0]))}
            lines.append(f"usemtl {mat}")
            for t, (idx, p, _, uvs) in mine:
                p, _, trim = p.partition("|")
                if p != paint:
                    continue
                corners = []
                for j, i in enumerate(idx):
                    n = ns[tuple(number(c) for c in to_app(normals[t][j]))]
                    if uvs:
                        corners.append(f"{vs[(i, trim, p == 'sole')]}/{ts[(number(uvs[j][0]), number(uvs[j][1]))]}/{n}")
                    else:
                        corners.append(f"{vs[(i, trim, p == 'sole')]}//{n}")
                lines.append("f " + " ".join(corners))
    path = os.path.join(folder, name + suffix + ".obj")
    with open(path, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    # Its paints into the folder's materials.json (the model's own as `model/name` where another model's differ); the
    # face takes the face picture. Only the colours (and the face's picture) are written: what else an entry says (a
    # knit or denim laid in the world, docs/textures.md) is kept, and a model's own entry starts as the shared one.
    table, before = {}, ""
    if os.path.exists(materials_path):
        with open(materials_path) as fh:
            table = json.load(fh).get("materials", {})
    before = json.dumps(table, sort_keys=True)
    for mat, entry in colours.items():
        if mat == "skin-face":
            entry = dict(entry, texture=FACES)
        own = name + "/" + mat
        if own in table:
            table[own] = dict(table[own], **entry)
        elif mat not in table:
            table[mat] = entry
        elif any(table[mat].get(k) != v for k, v in entry.items()):
            table[own] = dict(table[mat], **entry)
    if json.dumps(table, sort_keys=True) != before:
        fh = open(materials_path, "w")
        rows = [f'    "{k}": ' + json.dumps(table[k]).replace("{", "{ ").replace("}", " }").replace("{  }", "{ }") for k in sorted(table)]
        fh.write('{\n  "materials": {\n' + ",\n".join(rows) + "\n  }\n}\n")
        fh.close()
    print(f"  wrote {path}: {len(tris)} triangles")
    return tris, normals


def to_blender(g, model, tris, normals):
    """The model as Blender objects, one a part (for the USDZ and the previews)."""
    for part in PART_ORDER:
        mine = [(t, tri) for t, tri in enumerate(tris) if tri[2] == part]
        if not mine:
            continue
        verts, faces, mats, uvs, nrms = [], [], [], [], []
        for t, (idx, paint, _, uv) in mine:
            base = len(verts)
            for j, i in enumerate(idx):
                verts.append(tuple(g.verts[i]))
                uvs.append(uv[j] if uv else (0.0, 0.0))
                nrms.append(tuple(normals[t][j]))
            faces.append((base, base + 1, base + 2))
            mats.append(model.index[paint.partition("|")[0]])
        mesh = bpy.data.meshes.new(part or "body")
        mesh.from_pydata(verts, [], faces)
        mesh.update()
        # Only the paints this part uses: a part with spare slots and a single paint is written out bound to the first
        # slot, whatever its faces say (as kit.Model.part keeps them).
        used = sorted(set(mats))
        for mi in used:
            mesh.materials.append(model.materials[mi])
        for poly, mi in zip(mesh.polygons, mats):
            poly.material_index = used.index(mi)
            poly.use_smooth = True
        layer = mesh.uv_layers.new(name="UVMap")
        for poly in mesh.polygons:
            for li in poly.loop_indices:
                layer.data[li].uv = uvs[mesh.loops[li].vertex_index]
        mesh.normals_split_custom_set([nrms[mesh.loops[li].vertex_index] for li in range(len(mesh.loops))])
        obj = bpy.data.objects.new((part or "body").replace("-left", "_L").replace("-right", "_R"), mesh)
        model.scene.collection.objects.link(obj)


def preview_textures(model, skin):
    """For the previews only: every paint a picture of its own colour, and the face's the face picture over the skin."""
    import numpy as np
    path = os.path.join(HERE, "..", "..", "Content", "Base", "textures", "faces.png")
    face = None
    if os.path.exists(path):
        img = bpy.data.images.load(path)
        px = np.array(img.pixels[:]).reshape(-1, 4)
        own = np.clip(2 * (1 - px[:, 3:4]), 0, 1)
        s = np.array(kit.lin(skin))
        rgb = px[:, :3] * s * (1 - own) + px[:, :3] * own
        face = bpy.data.images.new("face-preview", img.size[0], img.size[1])
        face.pixels = np.concatenate([rgb, np.ones((len(rgb), 1))], axis=1).ravel().tolist()
    for mat in model.materials:
        nodes = mat.node_tree.nodes
        tex = nodes.new("ShaderNodeTexImage")
        if mat.name == "face" and face is not None:
            tex.image = face
        else:
            c = bpy.data.images.new(mat.name + "-colour", 1, 1)
            c.pixels = list(mat.diffuse_color)
            tex.image = c
        nodes.active = tex


def render_textured(model, folder, views):
    """Previews in the paints' pictures (`preview_textures`: the face over the skin), with the camera `_render` set up."""
    scene = model.scene
    scene.display.shading.color_type = 'TEXTURE'
    cam = scene.camera
    for name, (pos, aim) in views.items():
        cam.data.type = 'PERSP'
        cam.location = Vector(pos)
        cam.rotation_euler = (Vector(aim) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(folder, f"{model.name}-{name}.png")
        bpy.ops.render.render(write_still=True)


def build(out, previews):
    folder = os.path.dirname(out)
    models = folder if os.path.basename(folder) == "models" else os.path.dirname(folder)
    materials_path = os.path.join(os.path.dirname(models), "materials.json")
    for name, who in EVERYONE.items():
        for level in ("near", "mid", "far", "hi"):
            pal = paints(who)
            stem = name + {"near": "", "mid": "-mid", "far": "-far", "hi": "-hi"}[level]
            model = kit.Model(stem, pal)
            g = build_person(name, who, level) if level != "far" else build_far(name, who)
            tris, normals = write_obj(g, name, level, folder, materials_path, pal)
            if level == "hi" or (name in WARDROBE and not previews):
                continue                                    # Ultra's: an OBJ only (the app reads people as OBJ)
            to_blender(g, model, tris, normals)
            print(f"{stem}: {len(tris)} triangles")
            if name not in WARDROBE:
                kit._export(os.path.join(folder, stem + ".usdz"), export_uvmaps=True, export_normals=True)
            if previews and level != "far":
                preview_textures(model, pal["skin"][0])
                h = who["height"]
                eye = h - 0.12 * HEADS[who.get("of", name)]["scale"]
                views = {"front": ((0.9, h * 2.85, h * 0.62), (0, 0, h * 0.52)), "quarter": ((h * 1.95, h * 2.1, h * 0.7), (0, 0, h * 0.5)),
                         "face": ((0.21, 0.87, eye + 0.02), (0, 0, eye - 0.02)), "side": ((h * 2.85, 0.0, h * 0.55), (0, 0, h * 0.5))}
                model._render(previews, views, Vector((0, 0, h / 2)), h)
                render_textured(model, previews, {"face-tex": views["face"], "front-tex": views["front"]})


if __name__ == "__main__":
    kit.run(build)
