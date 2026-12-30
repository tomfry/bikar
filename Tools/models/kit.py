"""Shared helpers for Bikar's authored models (run inside Blender; see Tools/models/build.sh).

A model is flat-coloured faces in metres, in Blender's frame: z up, the front towards +y, the vehicle's right on
+x. Export turns that into the app's frame (y up, front towards -z, kerbside on -x). Each paint becomes one USD
material and one mesh; the app reads a material's colour as the vertex colour of its faces, and anything with an
emissive colour goes to the glow mesh (Packages/BikarEngine/Sources/BikarModelKit/ModelAsset.swift).
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree


def lin(hex_, k=1.0):
    """An sRGB hex colour as linear RGB, times `k` (as Atmosphere.lin in the app)."""
    out = []
    for shift in (16, 8, 0):
        c = ((hex_ >> shift) & 255) / 255
        out.append((c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) * k)
    return out


class Model:
    """Collects a model's faces in one bmesh. `paints` maps a name to (sRGB hex, glow): glow 0 is a painted
    surface, anything more is a light of that strength."""

    def __init__(self, name, paints):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.name = name
        self.paints = dict(paints)
        self.scene = bpy.context.scene
        self.bm = bmesh.new()
        self.index = {}
        self.materials = []
        self.parts = {}
        for key, (hex_, glow) in paints.items():
            m = bpy.data.materials.new(key)
            try:
                m.use_nodes = True
            except Exception:
                pass
            bsdf = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
            if glow:
                bsdf.inputs["Base Color"].default_value = (0, 0, 0, 1)
                bsdf.inputs["Emission Color"].default_value = (*lin(hex_, glow), 1)
                bsdf.inputs["Emission Strength"].default_value = 1.0
            else:
                bsdf.inputs["Base Color"].default_value = (*lin(hex_), 1)
            bsdf.inputs["Roughness"].default_value = 0.6
            m.diffuse_color = (*lin(hex_), 1)
            self.index[key] = len(self.materials)
            self.materials.append(m)

    # MARK: Blender plumbing

    def _object(self, name, bm):
        """A scene object holding `bm`'s geometry, with every paint in its slots (so indices agree everywhere)."""
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        for m in self.materials:
            mesh.materials.append(m)
        obj = bpy.data.objects.new(name, mesh)
        self.scene.collection.objects.link(obj)
        return obj

    def _evaluated(self, obj):
        """`obj` with its modifiers applied, as a new bmesh. Removes the object."""
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
        out = bmesh.new()
        out.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
        bpy.data.objects.remove(obj)
        return out

    def merge(self, bm):
        """Adds another bmesh's faces to the model."""
        mesh = bpy.data.meshes.new("merge")
        bm.to_mesh(mesh)
        self.bm.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)

    # MARK: Shapes

    def _paint_new(self, verts, paint):
        faces = {f for v in verts for f in v.link_faces}
        for f in faces:
            f.material_index = self.index[paint]
        return faces

    def box(self, lo, hi, paint, bevel=0.0, bm=None):
        bm = bm or self.bm
        lo, hi = Vector(lo), Vector(hi)
        size = hi - lo
        m = Matrix.Translation((lo + hi) / 2) @ Matrix.Diagonal((abs(size.x), abs(size.y), abs(size.z), 1))
        verts = bmesh.ops.create_cube(bm, size=1, matrix=m)['verts']
        faces = self._paint_new(verts, paint)
        if bevel:
            edges = {e for f in faces for e in f.edges}
            made = bmesh.ops.bevel(bm, geom=list(edges), offset=bevel, segments=1, affect='EDGES', profile=0.5)
            for f in made['faces']:
                f.material_index = self.index[paint]

    def plate(self, centre, normal, width, height, paint):
        """A flat upright panel facing along `normal` (level): two triangles."""
        c, n, up = Vector(centre), Vector(normal).normalized(), Vector((0, 0, 1))
        r = up.cross(n).normalized()
        u = n.cross(r) * (height / 2)
        r = r * (width / 2)
        f = self.bm.faces.new([self.bm.verts.new(c + k) for k in (-r - u, r - u, r + u, -r + u)])
        f.material_index = self.index[paint]

    def sphere(self, centre, radius, paint, around=6, up=4, scale=(1, 1, 1)):
        """A ball of `around` by `up` faces, stretched by `scale`."""
        m = Matrix.Translation(Vector(centre)) @ Matrix.Diagonal((*scale, 1))
        verts = bmesh.ops.create_uvsphere(self.bm, u_segments=around, v_segments=up, radius=radius, matrix=m)['verts']
        self._paint_new(verts, paint)

    def face(self, points, paint, both=False):
        """One flat face through `points` (anticlockwise seen from its front); `both` adds its back."""
        vs = [self.bm.verts.new(p) for p in points]
        self.bm.faces.new(vs).material_index = self.index[paint]
        if both:
            self.bm.faces.new([self.bm.verts.new(p) for p in reversed(points)]).material_index = self.index[paint]

    def skin(self, rings, paint_of, subdivide=0, flatten=0.0, cutters=None, floor=None, ratio=1.0):
        """`lofted`, merged straight into the model. `floor` drops the faces looking down from below that height.
        Returns a tree for `hit`."""
        body = self.lofted(rings, paint_of, subdivide=subdivide, cutters=cutters, flatten=flatten, ratio=ratio)
        if floor is not None:
            under = [f for f in body.faces if f.normal.z < -0.9 and f.calc_center_median().z < floor]
            bmesh.ops.delete(body, geom=under, context='FACES')
        tree = BVHTree.FromBMesh(body)
        self.merge(body)
        return tree

    def rounded_plate(self, centre, normal, width, height, radius, paint, steps=2):
        """`plate` with its corners rounded."""
        c, n, up = Vector(centre), Vector(normal).normalized(), Vector((0, 0, 1))
        r = up.cross(n)
        pts = []
        for sx, sz, a0 in ((1, -1, -90), (1, 1, 0), (-1, 1, 90), (-1, -1, 180)):
            for k in range(steps + 1):
                a = math.radians(a0 + 90 * k / steps)
                pts.append(c + r * (sx * (width / 2 - radius) + radius * math.cos(a)) + up * (sz * (height / 2 - radius) + radius * math.sin(a)))
        self.bm.faces.new([self.bm.verts.new(q) for q in pts]).material_index = self.index[paint]

    def cylinder(self, a, b, r, sides, paint, cap=None, open_a=False, r_b=None, bm=None):
        """A round bar from `a` to `b` (radius `r_b` at `b` if it tapers). `cap` paints the ends differently;
        `open_a` leaves off the end at `a` (one that's buried)."""
        bm = bm or self.bm
        a, b = Vector(a), Vector(b)
        axis = b - a
        m = Matrix.Translation((a + b) / 2) @ Vector((0, 0, 1)).rotation_difference(axis.normalized()).to_matrix().to_4x4()
        verts = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=sides, radius1=r,
                                      radius2=r if r_b is None else r_b, depth=axis.length, matrix=m)['verts']
        faces = self._paint_new(verts, paint)
        ends = [f for f in faces if abs(f.normal.dot(axis.normalized())) > 0.99]
        for f in ends:
            if cap:
                f.material_index = self.index[cap]
        if open_a:
            bmesh.ops.delete(bm, geom=[min(ends, key=lambda f: (f.calc_center_median() - a).length)], context='FACES')

    def bar(self, path, z0, z1, depth, paint):
        """A bar following `path` (x, y points in plan), `depth` thick to the right of its direction, between heights z0 and z1. Closed at both ends."""
        rings = []
        for i, p in enumerate(path):
            p = Vector(p)
            d = (Vector(path[min(i + 1, len(path) - 1)]) - Vector(path[max(i - 1, 0)])).normalized()
            q = p + Vector((d.y, -d.x)) * depth
            rings.append([self.bm.verts.new((p.x, p.y, z0)), self.bm.verts.new((p.x, p.y, z1)),
                          self.bm.verts.new((q.x, q.y, z1)), self.bm.verts.new((q.x, q.y, z0))])
        faces = [self.bm.faces.new(rings[0]), self.bm.faces.new(rings[-1][::-1])]
        for u, v in zip(rings, rings[1:]):
            for k in range(4):
                faces.append(self.bm.faces.new([u[k], v[k], v[(k + 1) % 4], u[(k + 1) % 4]]))
        for f in faces:
            f.material_index = self.index[paint]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)

    def text(self, body, size, matrix, paint, font=None):
        """Flat lettering, centred on `matrix`'s origin in its xy plane."""
        curve = bpy.data.curves.new("text", 'FONT')
        curve.body, curve.size, curve.align_x, curve.align_y, curve.resolution_u = body, size, 'CENTER', 'CENTER', 1
        if font and os.path.exists(font):
            curve.font = bpy.data.fonts.load(font)
        obj = bpy.data.objects.new("text", curve)
        self.scene.collection.objects.link(obj)
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
        mesh.transform(matrix)
        mesh.materials.clear()
        for m in self.materials:
            mesh.materials.append(m)
        for p in mesh.polygons:
            p.material_index = self.index[paint]
        self.bm.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
        bpy.data.objects.remove(obj)

    def lofted(self, rings, paint_of, subdivide=1, cutters=None, flatten=0.0, ratio=1.0):
        """A closed skin through `rings` (each a loop of points, all the same length), capped at both ends.
        `paint_of(i, j)` names the paint of the face between rings i, i+1 and points j, j+1. Rounded by
        `subdivide` levels of subdivision, then `cutters` (a bmesh of closed shapes) is cut out of it, their
        faces lining the holes. `flatten` (degrees) then merges neighbouring faces of one paint that lie within that
        angle of flat, which is where most of a rounded skin's triangles can be saved. Returns its own bmesh."""
        bm = bmesh.new()
        vs = [[bm.verts.new(p) for p in ring] for ring in rings]
        n = len(rings[0])
        for i in range(len(rings) - 1):
            for j in range(n):
                f = bm.faces.new([vs[i][j], vs[i][(j + 1) % n], vs[i + 1][(j + 1) % n], vs[i + 1][j]])
                f.material_index = self.index[paint_of(i, j)]
        first, last = bm.faces.new(vs[0]), bm.faces.new(vs[-1][::-1])
        first.material_index = self.index[paint_of(0, 0)]
        last.material_index = self.index[paint_of(len(rings) - 2, 0)]
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        obj = self._object("skin", bm)
        if subdivide:
            mod = obj.modifiers.new("round", 'SUBSURF')
            mod.levels = mod.render_levels = subdivide
        cutter = None
        if cutters:
            bmesh.ops.recalc_face_normals(cutters, faces=cutters.faces[:])
            cutter = self._object("cutter", cutters)
            mod = obj.modifiers.new("cut", 'BOOLEAN')
            mod.operation, mod.solver, mod.object = 'DIFFERENCE', 'EXACT', cutter
        if flatten:
            mod = obj.modifiers.new("flatten", 'DECIMATE')
            mod.decimate_type, mod.angle_limit, mod.delimit = 'DISSOLVE', math.radians(flatten), {'MATERIAL'}
        if ratio < 1:
            # Then thin what's left evenly, to this share of its triangles.
            mod = obj.modifiers.new("thin", 'DECIMATE')
            mod.decimate_type, mod.ratio = 'COLLAPSE', ratio
        out = self._evaluated(obj)
        if cutter:
            bpy.data.objects.remove(cutter)
        return out

    # MARK: Output

    def part(self, name, smooth=True, crease=40):
        """Everything modelled so far becomes the part `name`, an object of its own in the file, and the model
        starts again empty. For things the app moves piece by piece (a rider's thigh, a wheel). `smooth` shades
        it rounded, keeping an edge wherever faces meet more sharply than `crease` degrees."""
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces[:])
        obj = self._object(name, self.bm)
        # Keep only the paints this part uses: a part left with spare slots and a single paint is written out
        # bound to the first slot, whatever its faces say.
        mesh = obj.data
        painted = [p.material_index for p in mesh.polygons]
        used = sorted(set(painted))
        slot = {old: new for new, old in enumerate(used)}
        mesh.materials.clear()          # (this also resets every face to the first slot)
        for old in used:
            mesh.materials.append(self.materials[old])
        for p, old in zip(mesh.polygons, painted):
            p.material_index = slot[old]
        for p in obj.data.polygons:
            p.use_smooth = smooth
        if smooth:
            obj.data.set_sharp_from_angle(angle=math.radians(crease))
        self.bm.free()
        self.bm = bmesh.new()
        self.parts[name] = obj
        return obj

    def finish_parts(self, out, previews=None, views=None, pose=None):
        """Writes the parts to `out` (.usdz), each where it was modelled, with normals and texture coordinates.
        `pose(parts)` then stands them where they belong for the previews."""
        total = sum(len(o.data.polygons) for o in self.parts.values())
        print(f"{self.name}: {total} triangles in {len(self.parts)} parts")
        for name, obj in self.parts.items():
            print(f"  {name}: {len(obj.data.polygons)}")
        os.makedirs(os.path.dirname(out), exist_ok=True)
        _export(out, export_uvmaps=True, export_normals=True)
        if os.environ.get("BIKAR_OBJ"):
            _export_obj(out, self, parts=True)
        if previews and views:
            if pose:
                pose(self.parts)
            bpy.context.view_layer.update()
            corners = [o.matrix_world @ Vector(c) for o in self.scene.objects if o.type == 'MESH' for c in o.bound_box]
            lo = Vector([min(c[k] for c in corners) for k in range(3)])
            hi = Vector([max(c[k] for c in corners) for k in range(3)])
            self._render(previews, views, (lo + hi) / 2, (hi - lo).length)

    def finish(self, out, previews=None, views=None):
        """Writes the model to `out` (.usdz), one mesh per paint, and renders `views` (name: camera position)
        into the `previews` folder."""
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces[:])
        self.bm.verts.ensure_lookup_table()
        lo = Vector([min(v.co[k] for v in self.bm.verts) for k in range(3)])
        hi = Vector([max(v.co[k] for v in self.bm.verts) for k in range(3)])
        print(f"{self.name}: {len(self.bm.faces)} triangles, x {lo.x:.2f}..{hi.x:.2f}  y {lo.y:.2f}..{hi.y:.2f}  z {lo.z:.2f}..{hi.z:.2f}")
        for idx, mat in enumerate(self.materials):
            faces = [f for f in self.bm.faces if f.material_index == idx]
            if not faces:
                continue
            part, copies = bmesh.new(), {}
            for f in faces:
                corners = []
                for v in f.verts:
                    if v not in copies:
                        copies[v] = part.verts.new(v.co)
                    corners.append(copies[v])
                try:
                    part.faces.new(corners)
                except ValueError:
                    pass
            mesh = bpy.data.meshes.new(mat.name)
            part.to_mesh(mesh)
            mesh.materials.append(mat)
            self.scene.collection.objects.link(bpy.data.objects.new(mat.name, mesh))
            print(f"  {mat.name}: {len(faces)}")
        os.makedirs(os.path.dirname(out), exist_ok=True)
        _export(out, export_uvmaps=False, export_normals=False)
        if os.environ.get("BIKAR_OBJ"):
            _export_obj(out, self, parts=False)
        if previews and views:
            self._render(previews, views, (lo + hi) / 2, (hi - lo).length)

    def _render(self, folder, views, centre, size):
        os.makedirs(folder, exist_ok=True)
        scene = self.scene
        scene.render.engine = 'BLENDER_WORKBENCH'
        scene.render.resolution_x, scene.render.resolution_y = 1400, 900
        scene.display.shading.light = 'STUDIO'
        scene.display.shading.color_type = 'MATERIAL'
        scene.display.shading.show_shadows = True
        scene.display.shading.show_cavity = True
        scene.view_settings.view_transform = 'Standard'
        world = bpy.data.worlds.new("sky")
        world.color = (0.45, 0.52, 0.6)
        scene.world = world
        ground = bpy.data.materials.new("ground")
        ground.diffuse_color = (0.25, 0.25, 0.27, 1)
        mesh = bpy.data.meshes.new("ground")
        g = bmesh.new()
        bmesh.ops.create_grid(g, x_segments=1, y_segments=1, size=40)
        g.to_mesh(mesh)
        mesh.materials.append(ground)
        scene.collection.objects.link(bpy.data.objects.new("ground", mesh))
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        cam.data.lens = 60
        scene.collection.objects.link(cam)
        scene.camera = cam
        for name, pos in views.items():
            # "profile" views are drawn flat (no perspective), for checking a silhouette against the real thing.
            # An "icon" view is square, with nothing behind the model (for an app icon).
            icon = name.startswith("icon")
            scene.render.film_transparent = icon
            scene.render.resolution_x, scene.render.resolution_y = (1024, 1024) if icon else (1400, 900)
            bpy.data.objects["ground"].hide_render = icon
            cam.data.type = 'ORTHO' if name.startswith("profile") else 'PERSP'
            cam.data.ortho_scale = size * 1.05
            # A view is where the camera stands, or (where it stands, what it looks at) for a close-up.
            aim = centre
            if len(pos) == 2:
                pos, aim = pos[0], Vector(pos[1])
            cam.location = Vector(pos)
            cam.rotation_euler = (aim - cam.location).to_track_quat('-Z', 'Y').to_euler()
            scene.render.filepath = os.path.join(folder, f"{self.name}-{name}.png")
            bpy.ops.render.render(write_still=True)


def _export(out, **options):
    """Writes the scene to `out`, whole or not at all: to a file beside it first, then swapped in, so an app build
    copying the models at that moment never picks up half a file."""
    partial = os.path.join(os.path.dirname(out), ".writing-" + os.path.basename(out))
    bpy.ops.wm.usd_export(filepath=partial, export_materials=True, export_animation=False, **options)
    os.replace(partial, out)


# MARK: OBJ (AGENTS.md "Models"), as BikarTests/ModelExport.swift writes the same models from their USDZ

# The people's paints as the crowd's tints (RouteDressing.outfitSlots), the rider's as the kit's (USDZToOBJ.riderSlots).
PEOPLE_TINTS = {"shirt": "clothes", "shirt_b": "clothes-stripe", "arm_shirt": "clothes-sleeve", "trousers": "clothes-legs",
                "trousers_b": "clothes-shins", "shoes": "clothes-shoes", "skin": "skin", "arm_skin": "skin-forearm",
                "arm_hand": "skin-hand", "hair": "hair"}
RIDER_TINTS = {"jersey": "kit", "jersey_trim": "accent", "sock_stripe": "kit-stripe", "accent": "kit-bike", "helmet": "kit-helmet", "helmet_stripe": "accent",
               "shorts": "kit-shorts", "shorts_side": "kit-side", "hem": "kit-hem", "glove": "kit-gloves", "socks": "kit-socks", "shoes": "kit-shoes", "frame": "paint",
               "paint_top": "kit-bike", "paint_fork": "kit-bike", "paint_lug": "accent",
               **{"paint_" + zone: "paint" for zone in ("head", "stay", "down", "band")}}
ARMS = ("clothes-sleeve", "skin-forearm", "skin-hand")
# Where each model's files go: the base, or a map's folder.
HOMES = {"rider-mars": "velora", "rider-neon": "velora", "starship": "velora", "black-cab": "london", "routemaster": "london",
         "river-bus": "london"}


def _split(stem):
    """A USDZ's name as the model and its level: man-mid → (man, .mid)."""
    for suffix, level in (("-distant", ".distant"), ("-far", ".far"), ("-mid", ".mid"), ("-hi", ".hi")):
        if stem.endswith(suffix):
            return stem[:-len(suffix)], level
    return stem, ""


def _number(x):
    s = format(x, ".6f").rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def _hex(c):
    def enc(x):
        v = min(max(x, 0.0), 1.0)
        return v * 12.92 if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055
    return "#%02x%02x%02x" % tuple(int(round(enc(x) * 255)) for x in c)


def _export_obj(out, model, parts):
    """Writes the model as OBJ (with BIKAR_OBJ set, beside the USDZ): metres, y up, front towards -z; one mesh per
    paint, a rider's parts as `o <part>`, a person's arms as `arm-left` and `arm-right` about their shoulders; the
    paints the game sets per copy named as its tints; the paints' colours in its folder's materials.json (a model's
    own as `model/name` where another model in the folder has that name in another colour). The app's models live in
    Content/Base/models (the base, in folders by kind: the OBJ beside its USDZ, its materials.json at the top of
    Base) and
    Content/Maps/<map>/models; written anywhere else, the OBJ and a materials.json go beside the USDZ."""
    import json
    stem = os.path.basename(out)[:-5]
    name, level = _split(stem)
    here = os.path.dirname(out)
    models = here if os.path.basename(here) == "models" else os.path.dirname(here)
    base = os.path.dirname(models)
    resources = os.path.dirname(base)
    # Base's models in the content (Bikar's Content/, or a clone of bikar-content): Base with Maps beside it.
    if os.path.basename(models) == "models" and os.path.basename(base) == "Base" and os.path.isdir(os.path.join(resources, "Maps")):
        home = HOMES.get(name, "base")
        folder = here if home == "base" else os.path.join(resources, "Maps", home, "models")
        materials_path = os.path.join(base, "materials.json") if home == "base" else os.path.join(resources, "Maps", home, "materials.json")
    else:
        folder = os.path.dirname(out)
        materials_path = os.path.join(folder, "materials.json")
    os.makedirs(folder, exist_ok=True)
    person = name in ("man", "woman", "child")
    rider = name.startswith("rider")
    rename = PEOPLE_TINTS if person else RIDER_TINTS if rider else {}
    groups, order, colours = {}, [], {}
    for obj in model.scene.objects:
        if obj.type != 'MESH' or obj.name == "ground":
            continue
        mw, mesh = obj.matrix_world, obj.data
        part = obj.name.replace("_L", "-left").replace("_R", "-right").replace("_", "-").lower() if parts else None
        points = [mw @ v.co for v in mesh.vertices]
        points = [(p.x, p.z, -p.y) for p in points]
        for poly in mesh.polygons:
            paint = mesh.materials[poly.material_index].name if len(mesh.materials) else ""
            if rider and part and part.startswith("shoe") and paint == "skin":
                paint = "shoes"
            mat = rename.get(paint, paint)
            hex_, glow = model.paints.get(paint, (0x808080, 0))
            c = lin(hex_, glow if glow else 1.0)
            k = max(max(c), 1.0) if glow else 0.0
            colours[mat] = {"color": _hex([x / (k or 1.0) for x in c])} | ({"glow": round(k, 3)} if glow else {})
            key = (part, mat)
            if key not in groups:
                groups[key] = ([], {}, [])
                order.append(key)
            verts, index, faces = groups[key]
            corners = []
            for vi in poly.vertices:
                if vi not in index:
                    index[vi] = len(verts)
                    verts.append(points[vi])
                corners.append(index[vi])
            for j in range(1, len(corners) - 1):
                faces.append((corners[0], corners[j], corners[j + 1]))
    # A person's arms: each side its own part, turning at the top of that side's arm.
    pivots = {}
    if person:
        top = {0: -1e9, 1: -1e9}
        for (part, mat), (verts, _, _) in groups.items():
            if mat in ARMS:
                for p in verts:
                    s = 0 if p[0] < 0 else 1
                    top[s] = max(top[s], p[1])
        sums = {0: [0.0, 0.0, 0.0, 0], 1: [0.0, 0.0, 0.0, 0]}
        for (part, mat), (verts, _, _) in groups.items():
            if mat in ARMS:
                for p in verts:
                    s = 0 if p[0] < 0 else 1
                    if p[1] > top[s] - 0.05:
                        sums[s] = [sums[s][0] + p[0], sums[s][1] + p[1], sums[s][2] + p[2], sums[s][3] + 1]
        for s, name_ in ((0, "arm-left"), (1, "arm-right")):
            n = max(sums[s][3], 1)
            pivots[name_] = (sums[s][0] / n, sums[s][1] / n, sums[s][2] / n)
        split = {}
        for (part, mat) in list(order):
            verts, _, faces = groups[(part, mat)]
            if mat not in ARMS:
                continue
            for f in faces:
                s = "arm-left" if verts[f[0]][0] < 0 else "arm-right"
                nv, ni, nf = split.setdefault((s, mat), ([], {}, []))
                tri = []
                for i in f:
                    if i not in ni:
                        ni[i] = len(nv)
                        pv = pivots[s]
                        nv.append((verts[i][0] - pv[0], verts[i][1] - pv[1], verts[i][2] - pv[2]))
                    tri.append(ni[i])
                nf.append(tuple(tri))
            del groups[(part, mat)]
            order.remove((part, mat))
        for key in sorted(split):
            groups[key] = split[key]
            order.append(key)
    total = sum(len(g[2]) for g in groups.values())
    lines = [f"# {name}{level}: {total} triangles. Written by Tools/models/{model.name.split('-')[0]}.py (kit.py); its materials are in the folder's materials.json."]
    base, last_part = 1, None
    for part, mat in sorted(order, key=lambda k: (k[0] is not None, order.index(k))):
        verts, _, faces = groups[(part, mat)]
        if not faces:
            continue
        if part != last_part and part is not None:
            lines.append(f"o {part}")
            if part in pivots:
                lines.append("# pivot " + " ".join(_number(x) for x in pivots[part]))
            last_part = part
        for p in verts:
            lines.append("v " + " ".join(_number(x) for x in p))
        lines.append(f"usemtl {mat}")
        for f in faces:
            lines.append("f " + " ".join(str(base + i) for i in f))
        base += len(verts)
    path = os.path.join(folder, name + level + ".obj")
    with open(path, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    # Its paints into the folder's materials.json.
    table = {}
    if os.path.exists(materials_path):
        with open(materials_path) as fh:
            table = json.load(fh).get("materials", {})
    for mat, entry in colours.items():
        if mat not in table:
            table[mat] = entry
        elif table[mat] != entry:
            table[name + "/" + mat] = entry
    with open(materials_path, "w") as fh:
        rows = [f'    "{k}": ' + json.dumps(table[k]).replace("{", "{ ").replace("}", " }").replace("{  }", "{}") for k in sorted(table)]
        fh.write('{\n  "materials": {\n' + ",\n".join(rows) + "\n  }\n}\n")
    print(f"  wrote {path}: {total} triangles")


def bvh(bm):
    return BVHTree.FromBMesh(bm)


def hit(tree, origin, direction):
    """Where a ray from `origin` first meets the surface, or None."""
    p, _, _, _ = tree.ray_cast(Vector(origin), Vector(direction))
    return p


def args():
    """The arguments after `--` on Blender's command line."""
    import sys
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def mirrored(sections):
    """A ring per (name, y, points) section, whose points run up the right side from the floor's centre to the
    roof's: up the right, back down the left."""
    return [[Vector((x, y, z)) for x, z in pts] + [Vector((-x, y, z)) for x, z in pts[-2:0:-1]] for _, y, pts in sections]


def span(j, n):
    """Which stretch of a mirrored section's `n` points ring-face `j` lies on (0 is the floor)."""
    return j if j < n - 1 else 2 * n - 3 - j


def rounded_rect(half_width, front, rear, radius, z, steps=3):
    """A level outline in plan: a rectangle from y = `rear` to `front`, its corners rounded in `steps` faces.
    Starts at the front-right corner and runs right side, rear, left side, front."""
    # `radius` may be (front corners, rear corners).
    rf, rr = (radius if isinstance(radius, tuple) else (radius, radius))
    rf, rr = min(rf, half_width), min(rr, half_width)
    out = []
    for cx, cy, a0, r in ((half_width - rf, front - rf, 90, rf), (half_width - rr, rear + rr, 0, rr),
                          (-half_width + rr, rear + rr, -90, rr), (-half_width + rf, front - rf, 180, rf)):
        for k in range(steps + 1):
            a = math.radians(a0 - 90 * k / steps)
            out.append(Vector((cx + r * math.cos(a), cy + r * math.sin(a), z)))
    return out


def circle(centre, radius, sides, axis='z', squash=1.0):
    """A ring of points round `centre`, in the plane across `axis`."""
    c, out = Vector(centre), []
    for k in range(sides):
        a = 2 * math.pi * k / sides
        u, v = radius * math.cos(a), radius * math.sin(a) * squash
        out.append(c + (Vector((u, v, 0)) if axis == 'z' else Vector((u, 0, v)) if axis == 'y' else Vector((0, u, v))))
    return out


def run(*builders):
    """Each builder(out, previews) in turn: the first writes the path given on the command line, the rest that
    path with -far (and so on) as they name it themselves."""
    a = args()
    for b in builders:
        b(a[0], a[1] if len(a) > 1 else None)


def views(length, height):
    """The usual previews for something `length` long and `height` high: flat side-on, then from its front
    and rear quarters."""
    d = max(length, height)
    return {"profile": (d * 3 + 10, 0, height / 2), "front": (d * 1.15 + 1, d * 1.6 + 2, height * 0.7 + 0.8),
            "rear": (d * 1.15 + 1, -d * 1.6 - 2, height * 0.7 + 0.8)}


def sibling(out, name):
    """The path of another model written beside `out`."""
    return os.path.join(os.path.dirname(out), name + ".usdz")
