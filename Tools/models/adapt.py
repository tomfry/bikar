"""Adapt openly licensed models (glTF/GLB or .blend) into Bikar's OBJ models, each with its credit.

    /Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python Tools/models/adapt.py -- \\
        --sources <folder of the downloads> [--only marmot,cow-friesian] [--into <folder>]

Each recipe in Tools/models/adapted.json names its source (in `sources`: the file under `--sources`, where it came
from, its author and licence, the work it was itself made from if any (`after`, credited too), and the objects to
`skip`) and how the model is made from it:

- posed: its `rest` pose, or its animation's `frame` (of the animation `action`, where it has several: a donkey's
  `Eating`, taken once it's sized as it stands), then `pose`'s turns of its bones (each `[bone, x, y, z]`, degrees
  about the world's axes at the bone's head, its children with it: an upright marmot tipped onto all fours, a cow's
  neck lowered to graze); a source with no bones, or none that bend it well, can be given some (`rig`: each `[name,
  parent, head, tail]`, its joints as shares of the source's extent in Blender's axes, as `box`), each corner weighted
  to the bones nearest it, for `pose` to turn (a horse's or a goat's neck lowered to graze);
- coloured: its meshes joined (`weld` joins a mesh the source stores in pieces again), their photo textures baked into
  the corners' colours (Bikar draws its models in vertex colours: AGENTS.md "Models"); `texture` lays on a picture its
  materials don't use, `colours` gives a material or object a colour where the source's flat ones don't suit, and
  `recolour` (`"dark:light"`) maps the greys between two colours, so one Friesian makes a black cow and a Jersey;
- named: `surfaces`, rules each face is named by (its `usemtl`), the first that matches: by its source material or
  object, its colour, the way it faces or how high it is (`when`, below); the names are the surfaces Base/materials.json
  textures (`<model>/<name>`: docs/textures.md) or the tints a copy is coloured by (`paint`), and `grey` lists the names
  whose colours become greys round `greyLevel` (a tint multiplies them, so a red pickup's paint keeps its dirt and
  shading in any colour), `flat` those that become one even grey (a balloon's gores, all pattern);
- placed: `turn`ed (`[x, y, z]` degrees, a scan that isn't upright), turned `yaw` degrees if its front isn't Blender's
  (−y, the app's −z), sized to `height` metres tall (or `width` across, or `length` front to back) as the source stands
  before `pose` (so a model's posed versions are the same animal's size), stood with its lowest point at the origin's
  height and centred over it;
- parted: `parts` names the objects that make a moving part (a windmill's `sails`), written as `o <name>` (or the part's
  `name`, when two share one: an airship's propellers) turning about its `pivot` (`"centre"`, its middle, or `[x, y, z]`
  in the app's metres);
- written once per level in `levels`, decimated to its triangles: `<name>.obj` (near), `.far.obj`, `.distant.obj` and
  `.hi.obj` (Ultra's), each opening with its credit; shaded round (an animal's coat) or, with `smooth` (degrees),
  sharp where faces meet at more than that (a pickup's panels); a bird's wings `flutter` (`from` and `to` metres out).

`when` (all it gives must hold): `source`, the source's material or object names (`*` a wildcard); `colour`
(`{"hex", "tolerance"}`, the face's mean colour within that distance); `hue` (degrees, `[from, to]`, round the
circle), `sat` and `val` (`[from, to]`, 0–1); `up` (`[from, to]`, the face's normal's upward part, −1 to 1); `height`
(`[from, to]`, a share of the model's height); `box` (`[[x from, to], [y from, to], [z from, to]]`, where the
face's middle lies as shares of the model's extent in Blender's axes, once turned: x across, y front to back, z up).
`keep` names the source's objects a model is made of (`*` a wildcard), the rest left out. `subdivide` (metres) cuts a low-poly source's long edges down to that before its colours are baked, and `texels`
(pixels, 256 by default) is how finely its pictures are read, so its corners carry their detail (a windmill's patched
plaster, a tractor's wear). `remesh` (metres) rebuilds a raw scan that won't simplify (a ragged shell of fragments) as one closed surface of
cells that size, its colours carried over. `presimplify` (a share) thins a dense scan before its colours are baked. `centre`: `"base"` stands the model over the middle of its foot (its lowest twentieth: a windmill's tower, not its
sails and tail pole) rather than of everything.

`--into` writes them all to one folder instead of their recipes' (to look at them first).

The downloads aren't kept in the repo (adapted.json says where each came from); the models are.
"""
import argparse
import colorsys
import fnmatch
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
SUFFIX = {"near": "", "far": ".far", "distant": ".distant", "hi": ".hi"}


def args():
    p = argparse.ArgumentParser()
    p.add_argument("--sources", required=True)
    p.add_argument("--recipes", default=os.path.join(HERE, "adapted.json"))
    p.add_argument("--only", default="")
    p.add_argument("--into", default="")
    p.add_argument("--root", default=os.path.dirname(os.path.dirname(HERE)))
    return p.parse_args(sys.argv[sys.argv.index("--") + 1:])


def load(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _texels.clear()
    if path.endswith(".blend"):
        with bpy.data.libraries.load(path) as (src, dst):
            dst.objects = src.objects
        for o in dst.objects:
            if o:
                bpy.context.scene.collection.objects.link(o)
    else:
        bpy.ops.import_scene.gltf(filepath=path)


def turned(r):
    """A source that doesn't stand upright in Blender's axes (a scan) turned so it does: `turn`, degrees about x, y, z."""
    if "turn" not in r:
        return
    t = Euler([math.radians(a) for a in r["turn"]], "XYZ").to_matrix().to_4x4()
    for o in bpy.context.scene.objects:
        if o.parent is None:
            o.matrix_world = t @ o.matrix_world
    bpy.context.view_layer.update()


def base_image(material):
    """The image feeding a material's base colour, if any, else None."""
    if not material or not material.use_nodes:
        return None
    for node in material.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            seen = list(node.inputs["Base Color"].links)
            while seen:
                n = seen.pop().from_node
                if n.type == "TEX_IMAGE" and n.image:
                    return n.image
                for i in n.inputs:
                    seen += list(i.links)
    for node in material.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image:
            return node.image
    return None


def base_colour(material):
    if material and material.use_nodes:
        for node in material.node_tree.nodes:
            if node.type == "BSDF_PRINCIPLED":
                c = node.inputs["Base Color"].default_value
                return [c[0] ** (1 / 2.2), c[1] ** (1 / 2.2), c[2] ** (1 / 2.2)]
    return [0.6, 0.6, 0.6]


_texels = {}


def texels(image, size=256):
    """The image as an array (rows from the bottom, as Blender's uv), its stored (sRGB) values, `size` square: the
    broad colouring, which is all a corner's colour can carry."""
    key = (image.name, size)
    if key not in _texels:
        copy = image.copy()
        copy.scale(size, size)
        _texels[key] = np.array(copy.pixels[:], dtype=np.float32).reshape(size, size, 4)
        bpy.data.images.remove(copy)
    return _texels[key]


def sample(a, u, v):
    h, w = a.shape[:2]
    x, y = (u % 1.0) * (w - 1), (v % 1.0) * (h - 1)
    x0, y0 = int(x), int(y)
    x1, y1 = min(x0 + 1, w - 1), min(y0 + 1, h - 1)
    fx, fy = x - x0, y - y0
    c = a[y0, x0] * (1 - fx) * (1 - fy) + a[y0, x1] * fx * (1 - fy) + a[y1, x0] * (1 - fx) * fy + a[y1, x1] * fx * fy
    return [float(c[0]), float(c[1]), float(c[2])]


def hexrgb(h):
    return [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]


def recoloured(rgb, spec):
    """Greys (a Friesian's black and white, a sheep's creamy wool) mapped from `dark` to `light`; coloured parts (a
    pink muzzle) kept."""
    if not spec:
        return rgb
    dark, light = (hexrgb(h) for h in spec.split(":"))
    if max(rgb) - min(rgb) > 0.24:
        return rgb
    t = min(max((sum(rgb) / 3 - 0.08) / 0.8, 0), 1)
    return [d + (l - d) * t for d, l in zip(dark, light)]


def rest():
    for arm in (o for o in bpy.context.scene.objects if o.type == "ARMATURE"):
        arm.animation_data_clear()
        for pb in arm.pose.bones:
            pb.matrix_basis = Matrix()
    bpy.context.view_layer.update()


def animate(name):
    """The source's animation `name` on its armatures (a glTF of several), for `frame` to take its moment from."""
    action = bpy.data.actions[name]
    for arm in (o for o in bpy.context.scene.objects if o.type == "ARMATURE"):
        arm.animation_data_create()
        arm.animation_data.action = action
    bpy.context.view_layer.update()


def rigged(bones, skip):
    """A source given `bones` (each `[name, parent or null, head, tail]`, the joints as shares of the extent of its
    meshes but `skip`, in Blender's axes once turned: x across, y front to back, z up), so `pose` can turn them: a
    horse's neck lowered. Each corner follows the bones nearest it, blended by how near (a sculpt's basemesh is pieces
    that overlap, which Blender's automatic weights can't make out). A source with bones of its own that don't bend it
    well (a goat's) keeps them, at `rest`: these bend what they leave."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH" and o.name not in skip]
    every = [o.matrix_world @ v.co for o in meshes for v in o.evaluated_get(depsgraph).data.vertices]
    lo = Vector([min(c[i] for c in every) for i in range(3)])
    hi = Vector([max(c[i] for c in every) for i in range(3)])
    at = lambda share: Vector([lo[i] + (hi[i] - lo[i]) * share[i] for i in range(3)])
    arm = bpy.data.objects.new("rig", bpy.data.armatures.new("rig"))
    bpy.context.scene.collection.objects.link(arm)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for name, parent, head, tail in bones:
        eb = arm.data.edit_bones.new(name)
        eb.head, eb.tail = at(head), at(tail)
        if parent:
            eb.parent = arm.data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    joints = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in arm.data.bones}
    soft = max(hi - lo) * 0.02

    def near(p, a, b):
        ab = b - a
        t = min(max((p - a).dot(ab) / max(ab.length_squared, 1e-12), 0.0), 1.0)
        return 1.0 / ((p - (a + ab * t)).length + soft) ** 6

    for o in meshes:
        groups = {name: o.vertex_groups.new(name=name) for name in joints}
        for v in o.data.vertices:
            p = o.matrix_world @ v.co
            ws = {name: near(p, a, b) for name, (a, b) in joints.items()}
            total = sum(ws.values())
            for name, w in ws.items():
                if w > total * 0.01:
                    groups[name].add([v.index], w / total, "REPLACE")
        o.modifiers.new("rig", "ARMATURE").object = arm
    bpy.context.view_layer.update()


def pose(turns):
    """Each bone turned about the world's axes (x, then y, then z, in degrees) at where its head is now."""
    arms = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    for name, rx, ry, rz in turns:
        arm = next(o for o in arms if name in o.pose.bones)
        pb = arm.pose.bones[name]
        world = Matrix.Rotation(math.radians(rz), 4, "Z") @ Matrix.Rotation(math.radians(ry), 4, "Y") @ Matrix.Rotation(math.radians(rx), 4, "X")
        rot = arm.matrix_world.to_quaternion().to_matrix().to_4x4()
        turn = rot.inverted() @ world @ rot
        pivot = pb.head.copy()
        pb.matrix = Matrix.Translation(pivot) @ turn @ Matrix.Translation(-pivot) @ pb.matrix
        bpy.context.view_layer.update()


def subdivided(me, longest):
    """The mesh's edges cut until none is longer than `longest` (in its own units), its texture coordinates carried
    with them, so a low-poly source's corners are close enough to carry its pictures' detail as colours."""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(me)
    for _ in range(8):
        long_edges = [e for e in bm.edges if e.calc_length() > longest]
        if not long_edges:
            break
        bmesh.ops.subdivide_edges(bm, edges=long_edges, cuts=1, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()


def joined(skip, r, sources, only=None, k=1.0):
    """One mesh object of every mesh in the scene but `skip` (or of just `only`'s), as posed, its textures baked into a
    corner colour: a material's own picture, or the recipe's `texture` (`{"image": <file under --sources>, "uv":
    <layer>}`) where the source's materials don't use the picture it comes with, or a colour from `colours`
    (`"#rrggbb"` by the material's name, or the object's, which wins) where the source has only flat colours that don't
    suit. Each face remembers its source object (the `src` attribute, into `names`) and material, for `surfaces`."""
    recolour, colours = r.get("recolour", ""), r.get("colours", {})
    given = r.get("texture")
    given_image = bpy.data.images.load(os.path.join(sources, given["image"])) if given else None
    depsgraph = bpy.context.evaluated_depsgraph_get()
    parts, names = [], []
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH" or o.name in skip or (only is not None and o.name not in only):
            continue
        me = bpy.data.meshes.new_from_object(o.evaluated_get(depsgraph), preserve_all_data_layers=True, depsgraph=depsgraph)
        me.transform(o.matrix_world)
        if r.get("subdivide"):
            subdivided(me, r["subdivide"] / k)
        src = me.attributes.new("src", "INT", "FACE")
        for i in range(len(me.polygons)):
            src.data[i].value = len(names)
        names.append(o.name)
        col = me.color_attributes.new("bk", "FLOAT_COLOR", "CORNER")
        uv = me.uv_layers.get(given["uv"]) if given and given.get("uv") in me.uv_layers else me.uv_layers.active
        for poly in me.polygons:
            mat = o.material_slots[poly.material_index].material if poly.material_index < len(o.material_slots) else None
            name = o.name if o.name in colours else (mat.name if mat else "")
            image = None if name in colours else (given_image or base_image(mat))
            arr = texels(image, r.get("texels", 256)) if image else None
            for li in poly.loop_indices:
                if name in colours:
                    rgb = hexrgb(colours[name])
                else:
                    rgb = sample(arr, *uv.data[li].uv) if arr is not None and uv else base_colour(mat)
                rgb = recoloured(rgb, recolour)
                col.data[li].color = (rgb[0], rgb[1], rgb[2], 1.0)
        obj = bpy.data.objects.new(o.name + "-baked", me)
        bpy.context.scene.collection.objects.link(obj)
        parts.append(obj)
    if not parts:
        raise SystemExit(f"[adapt] no meshes to join (only {sorted(only or [])})")
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    if r.get("weld"):
        # A mesh the source stores in pieces (cut at 65,535 corners, as glTF's exporters do) joined again along its cuts,
        # so decimating it doesn't pull them apart.
        import bmesh
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        size = max((max(v.co[i] for v in bm.verts) - min(v.co[i] for v in bm.verts)) for i in range(3))
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=size * 1e-4)
        bm.to_mesh(obj.data)
        bm.free()
    obj["names"] = names
    return obj


def remeshed(obj, voxel):
    """A raw scan (a ragged shell of fragments that won't simplify) rebuilt as one closed surface of `voxel`-sized
    cells, its corners' colours carried over from the nearest of the scan's faces."""
    copy = obj.copy()
    copy.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(copy)
    for name in [a.name for a in copy.data.attributes if not a.name.startswith(".")]:
        if name not in ("position",):
            try:
                copy.data.attributes.remove(copy.data.attributes[name])
            except (KeyError, RuntimeError):
                pass
    bpy.context.view_layer.objects.active = copy
    # A scan's panels are open sheets with no inside to fill: given a little thickness first.
    mod = copy.modifiers.new("thick", "SOLIDIFY")
    mod.thickness, mod.offset = voxel * 1.6, 0.0
    bpy.ops.object.modifier_apply(modifier=mod.name)
    mod = copy.modifiers.new("remesh", "REMESH")
    mod.mode, mod.voxel_size, mod.adaptivity = "VOXEL", voxel, 0.0
    bpy.ops.object.modifier_apply(modifier=mod.name)
    copy.data.color_attributes.new("bk", "FLOAT_COLOR", "CORNER")
    mod = copy.modifiers.new("colours", "DATA_TRANSFER")
    mod.object = obj
    mod.use_loop_data = True
    mod.data_types_loops = {"COLOR_CORNER"}
    mod.loop_mapping = "POLYINTERP_NEAREST"
    mod.layers_vcol_loop_select_src = "ALL"
    mod.layers_vcol_loop_select_dst = "NAME"
    bpy.ops.object.modifier_apply(modifier=mod.name)
    print(f"[adapt]   remeshed: {len(obj.data.polygons)} faces -> {len(copy.data.polygons)}")
    copy["names"] = obj.get("names", [])
    bpy.data.objects.remove(obj, do_unlink=True)
    return copy


def matches(when, rgb, normal, height, names, at=None):
    """Whether a face (its mean colour, its normal, its height as a share of the model's, its source material and
    object names, and `at`, where its middle is as shares of the model's extent) is what a `surfaces` rule's `when`
    describes."""
    if "box" in when and not all(lo <= c <= hi for (lo, hi), c in zip(when["box"], at)):
        return False
    if "source" in when and not any(fnmatch.fnmatchcase(n, pat) for n in names for pat in when["source"]):
        return False
    if "colour" in when:
        want = hexrgb(when["colour"]["hex"])
        if math.dist(rgb, want) > when["colour"].get("tolerance", 0.08):
            return False
    h, s, v = colorsys.rgb_to_hsv(*rgb)
    if "hue" in when:
        lo, hi = when["hue"]
        deg = h * 360
        if not (lo <= deg <= hi if lo <= hi else deg >= lo or deg <= hi):
            return False
    for key, value in (("sat", s), ("val", v), ("up", normal.z), ("height", height)):
        if key in when and not when[key][0] <= value <= when[key][1]:
            return False
    return True


def named(obj, r):
    """Each face named by `surfaces` (the first rule that matches, else `default`, `plain` without one), as the
    object's materials; then the faces named in `grey` turned to greys round `greyLevel`."""
    me = obj.data
    col = me.color_attributes["bk"]
    src, names = me.attributes.get("src"), list(obj.get("names", []))
    lo = [min(v.co[i] for v in me.vertices) for i in range(3)]
    hi = [max(v.co[i] for v in me.vertices) for i in range(3)]
    z0, z1 = lo[2], hi[2]
    sources = [s.material.name if s.material else "" for s in obj.material_slots]
    rules, default = r.get("surfaces", []), r.get("default", "plain")
    chosen = []
    for p in me.polygons:
        rgb = [sum(col.data[li].color[i] for li in p.loop_indices) / len(p.loop_indices) for i in range(3)]
        face = [sources[p.material_index] if p.material_index < len(sources) else "", names[src.data[p.index].value] if src else ""]
        height = (p.center.z - z0) / max(z1 - z0, 1e-6)
        at = [(p.center[i] - lo[i]) / max(hi[i] - lo[i], 1e-6) for i in range(3)]
        chosen.append(next((rule["material"] for rule in rules if matches(rule.get("when", {}), rgb, p.normal, height, face, at)), default))
    order = list(dict.fromkeys(chosen))
    me.materials.clear()
    for m in order:
        me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    for p, m in zip(me.polygons, chosen):
        p.material_index = order.index(m)
    grey = set(r.get("grey", []))
    if grey:
        loops = [li for p, m in zip(me.polygons, chosen) if m in grey for li in p.loop_indices]
        lum = lambda c: 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        mean = sum(lum(col.data[li].color) for li in loops) / max(len(loops), 1)
        level = r.get("greyLevel", 0.85)
        for li in loops:
            g = min(lum(col.data[li].color) / max(mean, 1e-4) * level, 1.0)
            col.data[li].color = (g, g, g, 1.0)
    flat = set(r.get("flat", []))
    if flat:
        # Faces whose picture is only their pattern (a balloon's gores): one even grey, so the tint is the colour.
        g = r.get("greyLevel", 0.85)
        for p, m in zip(me.polygons, chosen):
            if m in flat:
                for li in p.loop_indices:
                    col.data[li].color = (g, g, g, 1.0)
    counts = {m: chosen.count(m) for m in order}
    print(f"[adapt]   surfaces: {counts}")


def standing(skip, r):
    """How much the source is scaled by: to `height` metres tall (or `width` across, or `length` front to back) as it
    stands, before `pose`, so a model and its posed versions (a marmot on all fours, a cow grazing) are the same
    animal's size."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in bpy.context.scene.objects:
        if o.type == "MESH" and o.name not in skip:
            me = o.evaluated_get(depsgraph).to_mesh()
            for v in me.vertices:
                w = o.matrix_world @ v.co
                lo, hi = Vector(map(min, lo, w)), Vector(map(max, hi, w))
            o.evaluated_get(depsgraph).to_mesh_clear()
    yaw = Matrix.Rotation(math.radians(r.get("yaw", 0)), 3, "Z")
    span = [yaw @ Vector((hi.x - lo.x, 0, 0)), yaw @ Vector((0, hi.y - lo.y, 0))]
    if "height" in r:
        return r["height"] / (hi.z - lo.z)
    if "length" in r:
        return r["length"] / max(abs(span[0].y), abs(span[1].y))
    return r["width"] / max(abs(span[0].x), abs(span[1].x))


def place(objs, r, k):
    """Turned `yaw` degrees, scaled by `k`, their lowest point at the origin's height, centred over it: the model and
    its parts together."""
    turn = Matrix.Rotation(math.radians(r.get("yaw", 0)), 4, "Z")
    for o in objs:
        o.data.transform(turn)
    every = [v.co for o in objs for v in o.data.vertices]
    lo = Vector([min(c[i] for c in every) for i in range(3)])
    hi = Vector([max(c[i] for c in every) for i in range(3)])
    foot = [c for c in every if c.z <= lo.z + (hi.z - lo.z) / 20] if r.get("centre") == "base" else every
    centre = Vector(((min(c.x for c in foot) + max(c.x for c in foot)) / 2, (min(c.y for c in foot) + max(c.y for c in foot)) / 2, lo.z))
    for o in objs:
        o.data.transform(Matrix.Scale(k, 4) @ Matrix.Translation(-centre))
        o.data.update()
    return [round(c * k, 2) for c in hi - lo]


def app(co):
    """A point in Blender's axes in the app's: Blender's front (−y, as its front view sees it) to the app's −z, its up
    (+z) to +y, so the app's x is Blender's −x."""
    return (-co[0], co[2], co[1])


def write(pieces, path, title, credit, flutter=None, smooth=180):
    """The model as Bikar's OBJ in the app's axes: `pieces`, its body first and then its parts (`(object, part name,
    pivot)`, the pivot in the app's metres), each part's corners in its own frame. A vertex is shared by the corners
    that have its colour (and its normal), each face under its name's `usemtl`. Shaded round where `smooth` is 180
    (an animal's coat), else sharp where faces meet at more than `smooth` degrees (a pickup's panels)."""
    lines = [f"# {title}: {{triangles}} triangles.", f"# Adapted for Bikar by Tools/models/adapt.py from {credit}."]
    count, base = 0, 0
    for obj, part, pivot in pieces:
        me = obj.data
        if smooth < 180:
            me.set_sharp_from_angle(angle=math.radians(smooth))
        me.calc_loop_triangles()
        col = me.color_attributes["bk"]
        corner = me.corner_normals if smooth < 180 else None
        mats = [m.name if m else "plain" for m in me.materials] or ["plain"]
        ids, verts, groups = {}, [], {}
        for tri in me.loop_triangles:
            f = []
            for li in tri.loops:
                vi = me.loops[li].vertex_index
                n = corner[li].vector if corner else me.vertices[vi].normal
                key = (vi, tuple(round(min(max(x, 0), 1), 3) for x in col.data[li].color[:3]), tuple(round(x, 2) for x in n))
                if key not in ids:
                    ids[key] = base + len(verts) + 1
                    verts.append((key, n))
                f.append(ids[key])
            groups.setdefault(mats[tri.material_index] if tri.material_index < len(mats) else "plain", []).append(f)
        if part:
            lines += [f"o {part}", "# pivot %.4f %.4f %.4f" % tuple(pivot)]
        at = pivot or (0, 0, 0)
        for (vi, c, _), _n in verts:
            p = app(me.vertices[vi].co)
            lines.append("v %.4f %.4f %.4f %.3f %.3f %.3f" % (p[0] - at[0], p[1] - at[1], p[2] - at[2], *c))
        for _k, n in verts:
            lines.append("vn %.3f %.3f %.3f" % app(n))
        if flutter:
            # A bird's wings beating (`flutter`: AGENTS.md, "Materials the game draws its own way"): each corner by how
            # far it is out along the wing, still within `from` metres of the middle, 0.97 at `to`; all beat together.
            lo, hi = flutter["from"], flutter["to"]
            for (vi, _c, _n), _ in verts:
                w = min(max((abs(me.vertices[vi].co.x) - lo) / (hi - lo), 0.0), 1.0) * 0.97
                lines.append("vt 0 0 %.3f" % w)
            lines.append("usemtl flutter")
            lines += ["f %d/%d/%d %d/%d/%d %d/%d/%d" % (f[0], f[0], f[0], f[1], f[1], f[1], f[2], f[2], f[2])
                      for g in groups.values() for f in g]
        else:
            for m, faces in groups.items():
                lines.append(f"usemtl {m}")
                lines += ["f %d//%d %d//%d %d//%d" % (f[0], f[0], f[1], f[1], f[2], f[2]) for f in faces]
        count += sum(len(g) for g in groups.values())
        base += len(verts)
    lines[0] = lines[0].replace("{triangles}", str(count))
    open(path, "w").write("\n".join(lines) + "\n")
    return count


def credit(s):
    """The credit CC BY asks for; `after`, the work a source was itself made from (a flamingo rebuilt from another)."""
    c = f"'{s['title']}' by {s['author']} ({s['url']}), {s['licence']}"
    return f"{c}, after {s['after']}" if s.get("after") else c


def decimated(obj, ratio):
    copy = obj.copy()
    copy.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(copy)
    if ratio < 1:
        mod = copy.modifiers.new("decimate", "DECIMATE")
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = copy
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return copy


def build(name, r, src, a):
    load(os.path.join(a.sources, src["file"]))
    turned(r)
    if r.get("rest"):
        rest()
    if "frame" in r and "action" not in r:
        bpy.context.scene.frame_set(int(r["frame"]))
    skip = set(src.get("skip", [])) | set(r.get("skip", []))
    if "keep" in r:
        # Just the objects `keep` names (`*` a wildcard): one balloon of a file of three.
        skip |= {o.name for o in bpy.context.scene.objects if o.type == "MESH" and not any(fnmatch.fnmatchcase(o.name, k) for k in r["keep"])}
    if r.get("presimplify"):
        # A dense scan (millions of triangles) thinned before its colours are baked, so the baking takes minutes, not
        # hours; its levels are a fraction of what's left anyway. A scan comes split at every seam of its picture
        # (glTF keeps a corner's texture coordinates on its vertex), which leaves nothing for the thinning to collapse:
        # each piece is joined up along them first, its texture coordinates kept on the corners.
        import bmesh
        for o in bpy.context.scene.objects:
            if o.type == "MESH" and o.name not in skip:
                bm = bmesh.new()
                bm.from_mesh(o.data)
                size = max((max(v.co[i] for v in bm.verts) - min(v.co[i] for v in bm.verts)) for i in range(3))
                bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=size * 1e-5)
                bm.to_mesh(o.data)
                bm.free()
                mod = o.modifiers.new("presimplify", "DECIMATE")
                mod.ratio = r["presimplify"]
    if "rig" in r:
        rigged(r["rig"], skip)
    k = standing(skip, r)
    if "action" in r:
        # A moment of one of its animations (a donkey's head down to graze), once it's sized as it stands.
        animate(r["action"])
        bpy.context.scene.frame_set(int(r.get("frame", 0)))
    pose(r.get("pose", []))
    parts = r.get("parts", {})
    moving = {o for p in parts.values() for o in p["objects"]}
    sources = [o for o in bpy.context.scene.objects]
    body = joined(skip | moving, r, a.sources, k=k)
    if r.get("remesh"):
        body = remeshed(body, r["remesh"] / k)
    named(body, r)
    pieces = [(body, None, None)]
    for part, spec in parts.items():
        obj = joined(skip, r, a.sources, only=set(spec["objects"]), k=k)
        named(obj, r)
        pieces.append((obj, spec.get("name", part), spec.get("pivot", "centre")))
    for o in sources:
        bpy.data.objects.remove(o, do_unlink=True)
    size = place([p[0] for p in pieces], r, k)
    for i, (obj, part, pivot) in enumerate(pieces):
        if pivot == "centre":
            cs = [app(v.co) for v in obj.data.vertices]
            pieces[i] = (obj, part, [(min(c[j] for c in cs) + max(c[j] for c in cs)) / 2 for j in range(3)])
    full = sum(len(p.vertices) - 2 for o, _, _ in pieces for p in o.data.polygons)
    folder = a.into or os.path.join(a.root, r["folder"])
    print(f"[adapt] {name}: {full} triangles in the source, {size[0]} x {size[1]} x {size[2]} m (across, long, high)")
    for level, target in r["levels"].items():
        copies = [(decimated(o, target / full), part, pivot) for o, part, pivot in pieces]
        path = os.path.join(folder, name + SUFFIX[level] + ".obj")
        tris = write(copies, path, f"base:{name}{SUFFIX[level]}", credit(src), r.get("flutter"), r.get("smooth", 180))
        print(f"[adapt]   {level}: {tris} triangles -> {path}")
        for o, _, _ in copies:
            bpy.data.objects.remove(o, do_unlink=True)


def main():
    a = args()
    book = json.load(open(a.recipes))
    only = set(a.only.split(",")) if a.only else None
    for name, r in book["models"].items():
        if only is None or name in only:
            build(name, r, book["sources"][r["source"]], a)


main()
