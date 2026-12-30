"""Real heads for Bikar's people and its rider: Blender Studio's CC0 Human Base Meshes (see heads/README.md),
cut down to each model's triangle budget and painted by where the features are.

A head is in metres, face towards +y, z up: the underside of the chin at z = 0, the ears on y = 0.
"""
import json
import math
import os

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "heads")
MARKS = json.load(open(os.path.join(HERE, "marks.json")))


class Marks:
    """Where the features are on a head: `eye` and `ear` are the right-hand ones (+x)."""

    def __init__(self, raw, warp=None, scale=1.0):
        def point(p):
            return (warp(Vector(p)) if warp else Vector(p)) * scale

        self.eye, self.nose, self.chin, self.menton = point(raw["eye"]), point(raw["nose"]), point(raw["chin"]), point(raw["menton"])
        self.ear, self.neck = point(raw["ear"]), point(raw["neck"])
        self.mouth = point((0, raw["chin"][1], raw["mouth"])).z
        self.crown = point((0, 0, raw["crown"])).z
        self.ear_z = [point((raw["ear"][0], 0, z)).z for z in raw["ear_z"]]
        self.half_width = point((raw["half_width"], 0, raw["eye"][2] + 0.05)).x
        self.front, self.back = point((0, raw["front"], raw["eye"][2] + 0.04)).y, point((0, raw["back"], raw["eye"][2])).y
        self.scale = scale


def child(p):
    """Reshapes an adult's head (the generic one) into a child's: a bigger skull over a shorter, narrower face,
    a smaller nose and chin, the eyes lower on the head and wider set for its size."""
    eye_z = 0.115
    x, y, z = p
    if z > eye_z:
        z = eye_z + (z - eye_z) * 1.16               # more forehead and crown
        x *= 1.01
        y = y * 1.03 if y < 0 else y
    else:
        t = (eye_z - z) / eye_z                      # 0 at the eyes, 1 at the chin
        z = eye_z - (eye_z - z) * 0.80               # a shorter lower face
        x *= 1 - 0.03 * t + 0.07 * math.exp(-((t - 0.55) / 0.28) ** 2)   # a narrower jaw under round cheeks
        if y > 0.06:
            y = 0.06 + (y - 0.06) * (1 - 0.14 * t)   # a softer, flatter muzzle and chin
    # The nose stands out less.
    if abs(x) < 0.02 and y > 0.108:
        y = 0.108 + (y - 0.108) * 0.38
    return Vector((x, y, z))


def man(p):
    """Gives the generic head a man's: a broader jaw and chin, a heavier brow, a fuller nose."""
    x, y, z = p
    eye_z = 0.115
    if z < eye_z and y > -0.02:
        t = (eye_z - z) / eye_z
        x *= 1 + 0.09 * min(t * 1.6, 1)
        if z < 0.03:
            y += 0.003 * (1 - z / 0.03)              # the chin
    if 0.124 < z < 0.142 and y > 0.08:
        y += 0.003                                   # the brow
    if abs(x) < 0.02 and y > 0.108 and z > 0.06:
        x *= 1.08
    return Vector((x, y, z))


def woman(p):
    """Softens the generic head into a woman's: a narrower jaw and chin, a lighter brow and nose, fuller lips."""
    x, y, z = p
    eye_z = 0.115
    if z < eye_z:
        t = (eye_z - z) / eye_z
        x *= 1 - 0.09 * t
    if abs(x) < 0.02 and y > 0.110 and z > 0.06:
        y = 0.110 + (y - 0.110) * 0.8                # the nose
    if 0.12 < z < 0.14 and y > 0.09:
        y -= 0.002                                   # the brow
    if abs(x) < 0.024 and 0.034 < z < 0.056 and y > 0.095:
        y += 0.0015                                  # the lips
    return Vector((x, y, z))


def athlete(p):
    """The realistic male head as a rider's, lean from training: a brow, cheekbones over hollow cheeks, a straight nose, a firm chin,
    and a jaw with an edge to it, the neck set in under it. Small moves on the full head, so what's cut down from it keeps them."""
    x, y, z = p
    s, x = (1 if x >= 0 else -1), abs(x)

    def bell(a, at, wide):
        return math.exp(-((a - at) / wide) ** 2)
    ahead = min(max((y - 0.01) / 0.04, 0), 1)
    x += 0.0030 * bell(x, 0.055, 0.018) * bell(z, 0.090, 0.012) * bell(y, 0.055, 0.035)        # the cheekbone
    x -= 0.0058 * bell(x, 0.052, 0.018) * bell(z, 0.060, 0.013) * bell(y, 0.045, 0.026)        # the hollow under it
    x += 0.0040 * bell(x, 0.056, 0.016) * bell(z, 0.044, 0.013) * bell(y, 0.008, 0.022)        # the jaw's corner
    y += 0.0030 * bell(x, 0, 0.012) * bell(z, 0.094, 0.018) * (y > 0.08)                       # the nose, down its bridge
    y += 0.0050 * bell(x, 0, 0.020) * bell(z, 0.015, 0.012) * ahead                            # the chin
    y += 0.0022 * bell(x, 0.022, 0.022) * bell(z, 0.137, 0.007) * (y > 0.06)                   # the brow
    z += 0.0018 * bell(z, 0.0450, 0.0025) * (x < 0.027 and y > 0.09)                           # the lips, closed
    # Under the jaw's edge, which runs up from the chin to below the ear, the neck is set in.
    edge = 0.011 + 0.40 * (0.100 - y)
    under = min(max((edge - z) / 0.020, 0), 1) * min(max((y + 0.030) / 0.03, 0), 1)
    under *= under * (3 - 2 * under)
    x *= 1 - 0.16 * under
    z += 0.0045 * under * ahead
    return Vector((s * x, y, z))


class Smooth:
    """A finely modelled surface for a coarser copy of it to take its shading from: the way it faces at the nearest point."""

    def __init__(self, bm, matrix=None):
        bm.normal_update()
        turn = matrix.to_3x3() if matrix else None
        self.points = [matrix @ v.co if matrix else v.co.copy() for v in bm.verts]
        self.ways = [(turn @ v.normal).normalized() if matrix else v.normal.copy() for v in bm.verts]
        bm.verts.index_update()
        self.faces = [tuple(v.index for v in f.verts) for f in bm.faces]
        self.tree = BVHTree.FromPolygons(self.points, self.faces)

    def way(self, p):
        """How it faces nearest `p`, and how far off that is."""
        at, _, k, far = self.tree.find_nearest(p)
        if k is None:
            return None, 1.0
        face = self.faces[k]
        share = poly_3d_calc([self.points[i] for i in face], at)
        return sum((self.ways[i] * w for i, w in zip(face, share)), Vector()).normalized(), far


def low(name, warp=None, scale=1.0):
    """One of the low-poly heads ("planar", "generic"), as its own few hundred four-sided faces, with its marks."""
    bm, vs = bmesh.new(), []
    for line in open(os.path.join(HERE, name + ".obj")):
        p = line.split()
        if p and p[0] == "v":
            co = Vector((float(p[1]), float(p[2]), float(p[3])))
            vs.append(bm.verts.new((warp(co) if warp else co) * scale))
        elif p and p[0] == "f":
            bm.faces.new([vs[int(i) - 1] for i in p[1:]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm, Marks(MARKS[name], warp, scale)


def flattened(bm, degrees, loose=None, loose_degrees=40):
    """Merges neighbouring faces of one paint that lie within `degrees` of flat (the skull and cheeks give up
    most), and those of the paint numbered `loose` (hair, which needs no modelling) within `loose_degrees`;
    then turns everything into triangles."""
    if degrees:
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(degrees), verts=bm.verts[:], edges=bm.edges[:], delimit={'MATERIAL'})
    if loose is not None:
        edges = [e for e in bm.edges if len(e.link_faces) == 2 and all(f.material_index == loose for f in e.link_faces)]
        verts = [v for v in bm.verts if all(f.material_index == loose for f in v.link_faces)]
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(loose_degrees), verts=verts, edges=edges, delimit={'MATERIAL'})
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    return bm


def read(name, warp=None, scale=1.0):
    """The head `name` as a new bmesh of triangles."""
    bm, vs = bmesh.new(), []
    for line in open(os.path.join(HERE, name + ".obj")):
        p = line.split()
        if p and p[0] == "v":
            co = Vector((float(p[1]), float(p[2]), float(p[3])))
            vs.append(bm.verts.new((warp(co) if warp else co) * scale))
        elif p and p[0] == "f":
            try:
                bm.faces.new([vs[int(i) - 1] for i in p[1:]])
            except ValueError:
                pass
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def reduced(name, triangles, warp=None, scale=1.0, face_first=4.0, spare_of=None, whole=None):
    """The head cut down to about `triangles`, evenly left and right. The back of the skull, the scalp and the
    neck give up their triangles `face_first` times as readily as the face, where the shape matters; or, with `spare_of`,
    each point as readily as that says (0 to 1). `whole`: the head to cut down, if it's been read already."""
    marks = Marks(MARKS[name], warp, scale)
    bm = whole or read(name, warp, scale)
    mesh = bpy.data.meshes.new("head")
    bm.to_mesh(mesh)
    count = len(bm.faces)
    bm.free()
    obj = bpy.data.objects.new("head", mesh)
    bpy.context.scene.collection.objects.link(obj)
    spare = obj.vertex_groups.new(name="spare")
    for v in mesh.vertices:
        x, y, z = v.co / scale
        behind = y < 0.035 or z > marks.eye.z / scale + 0.055 or z < 0.004
        ear = abs(x) > 0.066 and -0.03 < y < 0.04 and marks.ear_z[0] / scale - 0.01 < z < marks.ear_z[1] / scale + 0.01
        # Blender collapses the heavier-weighted points first, and never a point of weight 0.
        spare.add([v.index], max(spare_of(v.co / scale), 0.02) if spare_of else 1.2 / face_first if ear else 1.0 if behind else 1 / face_first, 'REPLACE')
    mod = obj.modifiers.new("reduce", 'DECIMATE')
    mod.decimate_type, mod.ratio = 'COLLAPSE', min(triangles / count, 1.0)
    mod.use_symmetry, mod.symmetry_axis = True, 'X'
    mod.vertex_group, mod.vertex_group_factor = "spare", 1.0
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    done = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    out = bmesh.new()
    out.from_mesh(done)
    bpy.data.meshes.remove(done)
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(mesh)
    bmesh.ops.triangulate(out, faces=out.faces[:])
    return out, marks


class Surface:
    """The outside of a head, for standing things on it: glasses, straps, eyes."""

    def __init__(self, bm):
        self.tree = BVHTree.FromBMesh(bm)

    def around(self, z, degrees, out=0.0):
        """The point `degrees` round the head at height `z` (90 the middle of the face, 0 the right ear),
        `out` off the surface."""
        d = Vector((math.cos(math.radians(degrees)), math.sin(math.radians(degrees)), 0))
        hit = self.tree.ray_cast(Vector((0, 0, z)) + d * 0.6, -d)[0]
        return (hit if hit else Vector((0, 0, z))) + d * out

    def front(self, x, z, out=0.0):
        """The point on the face in front of (x, z), `out` proud of it, and the way the face looks there."""
        hit, normal, _, _ = self.tree.ray_cast(Vector((x, 0.6, z)), Vector((0, -1, 0)))
        if not hit:
            return Vector((x, 0.1 + out, z)), Vector((0, 1, 0))
        return hit + Vector((0, out, 0)), normal

    def extent(self, z, band=0.012):
        """How far the head reaches at height `z`: half-width (ears aside), front and back."""
        d = [self.around(z + k * band, a) for k in (-1, 0, 1) for a in range(0, 360, 15)]
        side = [p for p in d if abs(p.y) < 0.03]
        return max(abs(p.x) for p in side), max(p.y for p in d), min(p.y for p in d)


def scalp(marks, fringe=0.062, nape=0.0):
    """A test for whether a point of the head is under the hair: above a hairline `fringe` over the eyes,
    behind the temples and the ears, and down the back as far as `nape` below the bottom of the ear."""
    s = marks.scale

    def under(p):
        x, y, z = p / s
        eye, ear_low, ear_top = marks.eye.z / s, marks.ear_z[0] / s, marks.ear_z[1] / s
        if abs(x) > marks.ear.x / s - 0.012 and ear_low - 0.004 < z < ear_top + 0.004 and -0.03 < y < 0.03:
            return False                                  # the ear itself
        if z > eye + fringe + 0.012 * (abs(x) / 0.06) ** 2:
            return y < 0.115 - 0.3 * max(z - eye - fringe, 0) or z > eye + fringe + 0.02
        if y < -0.012 and z > ear_low + 0.02 - nape:
            return True                                   # behind the ear, down to the nape
        if abs(x) > 0.055 and y < 0.045 and z > ear_top - 0.028:
            return True                                   # the temple and sideburn
        return False
    return under


def paint(bm, index, marks, lip="lip", brow="hair", hair="hair", white=None, under=None, lift=0.0, lips=(0.0095, 0.0095, 0.023)):
    """Paints a head's faces by where they are: lips (`lips`: how far below and above the line between them,
    and how far to each side), eyebrows, the whites of the eyes (`white`, for heads with modelled eyes), and
    the scalp (`under`, from `scalp`), which is also raised by `lift` so hair has some body."""
    s = marks.scale
    bm.normal_update()
    for f in bm.faces:
        c = f.calc_center_median()
        x, y, z = c / s
        dz, eye = z - marks.mouth / s, marks.eye.z / s
        wide = lips[2] * math.sqrt(max(1 - (dz / (lips[1] if dz > 0 else lips[0])) ** 2, 0))
        if lip and abs(x) < wide and y > marks.chin.y / s - 0.03 and f.normal.y > 0.2:
            f.material_index = index[lip]
        elif white and abs(abs(x) - marks.eye.x / s) < 0.0125 and abs(z - eye) < 0.0062 and f.normal.y > 0.3:
            f.material_index = index[white]
        elif brow and 0.010 < abs(x) < 0.054 and eye + 0.013 < z + 0.004 * (abs(x) - 0.03) / 0.03 < eye + 0.026 and y > 0.05:
            f.material_index = index[brow]
        elif under and under(c):
            f.material_index = index[hair]
    if under and lift:
        for v in bm.verts:
            if all(f.material_index == index[hair] for f in v.link_faces):
                v.co += v.normal * lift
