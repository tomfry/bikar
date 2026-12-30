"""The parked cars' .mid.obj: what's drawn of them at a village kerb, 3 to 40 m off, thinned from the finished full versions.
What can't be seen from the road goes, the rest is thinned as one (so the body's outline goes last), and each corner takes the
full version's own normal and colour under it, so a change of level doesn't show. The wheels are made afresh, round.

  Blender -b --factory-startup -noaudio --python Tools/models/gen/vehicles_mid.py -- [name...]      (after vehicles.py)"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
from mathutils.bvhtree import BVHTree
from mathutils import Vector
from vehicles_lib import *
from vehicles_land import LAND, VELORA
from vehicles_eighties import KINDS, WHAT
from collections import defaultdict


def small_wheel(m, c, r, w, rim, side, look, n=16, far=False):
    """A round tyre and a dished rim: look says its materials and colours."""
    h = w / 2; g = r - rim; T, H, rubber, face, cap = look['tyre'], look['hub'], look['rubber'], look['face'], look['cap']
    with m.at(c, np.diag([side, 1., 1.])):
        m.lathe([(-h * .7, r * .985), (h * .66, r), (h * .98, rim + g * .62), (h * .84, rim * .99)], n, T, lambda i, j: tuple(V(hexc(rubber)) * (.8 if i == 0 else 1)), axis=X, crease=40, ao=0)
        if look.get('wall'): m.lathe([(h * .955 + .004, rim + g * .20), (h * .985 + .004, rim + g * .60)], n, T, look['wall'], axis=X, crease=60, flip=True, ao=0)
        q = 8 if far else 14; L_ = h * .84
        m.lathe([(L_, rim), (L_ * .56, rim * .78), (L_ * .68, rim * .54)], q, H, lambda i, j: tuple(V(hexc(face)) * (.93, .80)[i]), axis=X, crease=50, flip=False, ao=0)
        m.lathe([(L_ * .90, rim * .54), (L_ * 1.16, rim * .24), (L_ * 1.2, 0)], q, H, cap, axis=X, crease=60, flip=False, ao=0)
        k_ = 0 if far else look.get('slots', 8)
        for i in range(k_): a = 360 * i / k_; R = rot(X, a); m.piece([V(L_ * .66, 0, 0) + R @ V(0, rim * y, z * rim) for y, z in ((.66, -.13), (.66, .13), (.80, .13), (.80, -.13))], [[0, 1, 2, 3]], look['dark'], '#101012', flip=False, ao=0, cast=False)


def keep_(keep, fs): return fs if any(f is fs[0] for f in keep) else []


def thin(m, full, target, wheels, tyres, drop=(), sym=False, low=.30, line=('dark', 'rust'), skip=None):
    """full's faces (materials, corners, normals, colours) thinned to about `target` triangles, but for its wheels."""
    def wheely(f):
        return any(all(math.hypot(p[1] - y, p[2] - z) < r + .035 and abs(p[0]) > x - w / 2 - .06 for p in f[1]) for x, y, z, r, w in wheels) and (f[0] in tyres or all(math.hypot(p[1] - y0, p[2] - z0) < r0 * .82 for p in f[1] for x0, y0, z0, r0, w0 in [min(wheels, key=lambda q: abs(q[2] - f[1][0][2]))]))
    F = [f for f in full if not wheely(f)]; tris = []
    for f in full:
        for i in range(1, len(f[1]) - 1): tris.append((f, (0, i, i + 1)))
    pts = [Vector(tuple(t[0][1][k])) for t in tris for k in t[1]]; tree = BVHTree.FromPolygons(pts, [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(tris))])
    # Seen from the road: a face some ray leaves, level or upwards, without meeting another.
    dirs = [Vector((math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e))) for e, k in ((-.02, 16), (.22, 16), (.55, 12), (1.0, 8)) for a in (2 * math.pi * (i + .5) / k for i in range(k))] + [Vector((0, 1, 0))]
    root = {}
    def find(a):
        root.setdefault(a, a)
        while root[a] != a: root[a] = root[root[a]]; a = root[a]
        return a
    key = lambda f, p: (f[0], tuple(np.round(p, 3)))
    for f in F:
        for p in f[1][1:]: root[find(key(f, p))] = find(key(f, f[1][0]))
    comp = defaultdict(list)
    def seen(f):
        P = [V(p) for p in f[1]]; n = unit(np.cross(P[1] - P[0], P[2] - P[0])); c = sum(P) / len(P); k = 0
        for q in [c] + [c * .3 + p * .7 for p in P[:3]]:
            for s in (1, -1):
                o = Vector(tuple(q + n * s * .003))
                for d in dirs:
                    if d.dot(Vector(tuple(n * s))) > .05 and tree.ray_cast(o, d)[0] is None:
                        k += 1
                        if k > 1: return True
        return False
    for f in F:
        if f[0] in drop or skip and skip(f): continue
        if seen(f): comp[find(key(f, f[1][0]))].append(f)
    shown = {id(f) for fs in comp.values() for f in fs}; m.hidden = [f for f in F if id(f) not in shown and (f[0] == 'interior' or find(key(f, f[1][0])) not in comp) and max(p[1] for p in f[1]) > .3]    # whole pieces no one sees: an engine, seats behind dark glass
    keep = []
    for fs in comp.values():
        P = np.array([p for f in fs for p in f[1]]); ext = np.sort(np.ptp(P, 0))
        if ext[2] > .055 and not (P[:, 1].max() < low): keep += fs
    # The shut lines are kept as they are, and laid on the thinned body afterwards.
    lines, body = [], []
    for fs in comp.values():
        A = sum(np.linalg.norm(np.cross(V(f[1][1]) - V(f[1][0]), V(f[1][2]) - V(f[1][0]))) for f in fs); e2 = max(np.linalg.norm(V(f[1][0]) - V(p)) for f in fs[:1] for p in f[1]); P = np.array([p for f in fs for p in f[1]]); L_ = np.ptp(P, 0).max()
        if fs[0] in keep_(keep, fs) and fs[0][0] in line and L_ > .3 and A / L_ < .03 and P[:, 1].min() > .3: lines += fs
    ids = {id(f) for f in lines}; keep = [f for f in keep if id(f) not in ids]
    vs, faces, mats, mi = {}, [], [], []
    for f in keep:
        i = [vs.setdefault(key(f, p), len(vs)) for p in f[1]]
        for t in range(1, len(i) - 1):
            if len({i[0], i[t], i[t + 1]}) == 3: faces.append((i[0], i[t], i[t + 1])); mats.append(f[0])
    names = sorted(set(mats)); me = bpy.data.meshes.new('t'); me.from_pydata([k[1] for k in vs], [], faces); [me.materials.append(bpy.data.materials.new(n)) for n in names]
    for p, a in zip(me.polygons, mats): p.material_index = names.index(a)
    me.update(); ob = bpy.data.objects.new('t', me); bpy.context.scene.collection.objects.link(ob); d = ob.modifiers.new('d', 'DECIMATE'); d.ratio = min(1, target / len(faces)); d.use_symmetry = sym; d.symmetry_axis = 'X'
    e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).data; print('   seen', len(faces), 'of', len(tris), '->', len(e.polygons))
    # The full version's normals and colours.
    by = {}
    for n in names:
        T = [t for t in tris if t[0][0] == n and id(t[0]) not in ids]; by[n] = T, BVHTree.FromPolygons([Vector(tuple(t[0][1][k])) for t in T for k in t[1]], [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(T))])
    for p in e.polygons:
        mat = names[p.material_index]; T, tr = by[mat]; P = [V(e.vertices[i].co) for i in p.vertices]; n = unit(np.cross(P[1] - P[0], P[2] - P[0]))
        if np.linalg.norm(np.cross(P[1] - P[0], P[2] - P[0])) < 2e-7: continue
        c = sum(P) / 3; N, C = [], []; ref = None
        for q in P:
            best = None; q_ = q * .94 + c * .06
            for _, _, i, dist in tr.find_nearest_range(Vector(tuple(q_)), .05) or [tr.find_nearest(Vector(tuple(q_)))]:
                f, k = T[i]; A = [V(f[1][x]) for x in k]; g = unit(np.cross(A[1] - A[0], A[2] - A[0])); s = g @ n; score = dist + (.06 * (1 - s))
                if best is None or score < best[0]: best = score, f, k, A
            _, f, k, A = best; u, v, w0 = A[1] - A[0], A[2] - A[0], q - A[0]; a, b, d_ = u @ u, u @ v, v @ v; den = max(a * d_ - b * b, 1e-14); s1 = (d_ * (w0 @ u) - b * (w0 @ v)) / den; s2 = (a * (w0 @ v) - b * (w0 @ u)) / den
            w = np.clip([1 - s1 - s2, s1, s2], 0, 1); w /= w.sum(); nn = unit(sum(V(f[2][x]) * y for x, y in zip(k, w))); C.append(tuple(sum(V(f[3][x]) * y for x, y in zip(k, w)))); N.append(nn)
        N = [tuple(nn if nn @ n > .55 else n) for nn in N]; m.F.append([mat, P, N, C, None, 1., True])

    if lines:
        skin = [f for f in m.F if f[0] in ('paint', 'rust')]; tr = BVHTree.FromPolygons([Vector(tuple(p)) for f in skin for p in f[1]], [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(skin))])
        for f in lines:
            P = []
            for p, n in zip(f[1], f[2]): h = tr.find_nearest(Vector(tuple(p))); P.append(V(h[0]) + V(n) * .0045 if h[3] < .03 else V(p))
            m.F.append([f[0], P, *f[2:]])
        print('   lines', sum(len(f[1]) - 2 for f in lines))


def lining(f):
    """The truck's cab from inside, below its windows: a second skin close behind the doors, which thinning would push through them."""
    P = [V(p) for p in f[1]]; c = sum(P) / len(P); n = unit(sum(V(q) for q in f[2])); return f[0] == 'rust' and abs(c[0]) < .75 and .40 < c[1] < 1.10 and -.98 < c[2] < .30 and n @ (c - V(0, c[1], -.35)) < -.05


SPEC = {
    'velora-car': (VELORA, 2200, dict(sym=True), [(s * .695, .29, z, .29, .15) for s in (-1, 1) for z in (-1.15, 1.15)], .185, dict(tyre='tyre', hub='hub', dark='dark', rubber='#1b1b1d', face='#d9d3c2', cap='#c9cdd4', wall='#d8d4c8'), "Velora's parked car"),
    **{n: (LAND, 2300, {}, [(s * (K['W'] - .115), K['r'], z, K['r'], .2) for s in (-1, 1) for z in (K['wf'], K['wr'])], K['r'] * .66, dict(tyre='tyre', hub='hub', dark='dark', rubber='#1c1c1e', face='#d4d8dd', cap='#eceff2', slots=5), WHAT[n]) for n, K in KINDS.items()},
    'pickup-rusty': (LAND, 2400, dict(skip=lining), [(s * .83, .327, z, .355, .20) for s in (-1, 1) for z in (-1.62, 1.36)], .215, dict(tyre='tread', hub='rust', dark='dark', rubber='#2a2725', face='#7a5138', cap='#8b6a50'), 'The rusty pickup'),
    'pickup': (LAND, 2350, {}, [(s * .685, .337, z, .335, .25) for s in (-1, 1) for z in (-1.67, 1.218)], .23, dict(tyre='tread', hub='steel', rubber='#222225', face='#8c8f93', cap='#5d6064', dark='steel', slots=5), 'The pickup'),
}
if __name__ == '__main__':
    for name in (sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []) or SPEC:
      for far in (False, True) if name == 'pickup' else (False,):    # the pickup's far version too: adapt.py's comes apart
        folder, target, kw, wheels, rim, look, what = SPEC[name]; src = os.path.join(folder, name + '.obj'); ref = M(1); ref.load(src); m = M(0 if far else 1)
        if far: target = 1150
        thin(m, ref.F, target, wheels, (look['tyre'],), **kw)
        if far and m.hidden:    # and the full version needn't carry them either
            gone = {id(f) for f in m.hidden}; top = [l[2:].strip() for l in open(src) if l.startswith('# ')][1:]; ref.F = [f for f in ref.F if id(f) not in gone]; ref.write(name, folder, top)
        for x, y, z, r, w in wheels:
            k = len(m.F); small_wheel(m, (x, y, z), r, w, rim, 1 if x > 0 else -1, look, *((10, True) if far else ()))
            for f in m.F[k:]:    # shaded under the arch, as the full one is, and never under the road
                f[1] = [V(p[0], max(p[1], 0), p[2]) for p in f[1]]; f[3] = [tuple(V(c) * (.72 + .28 * smooth(1 - (p[1] - y) / r))) for p, c in zip(f[1], f[3])]
        head = [l[2:].strip() for l in open(src) if l.startswith('# ') and ('Adapted' in l)]
        m.write(name + ('' if far else '.mid'), folder, head + [f'{what} ' + ('from far off' if far else 'for a village kerb, 3 to 40 m off') + ': thinned from the full version by Tools/models/gen/vehicles_mid.py.'])
