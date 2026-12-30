"""Statues for London's landmarks: figures, wings, horses and lions built of limbs and folds, melted together
(Blender's voxel remesh) and thinned to the triangles asked for. A figure is 1 high, standing at the origin, facing -z."""
import bpy, bmesh, math, random
from mathutils import Vector, Matrix
_cache = {}


def limb(bm, a, b, ra, rb, n=10):
    a, b = Vector(a), Vector(b); ax = b-a; L = ax.length
    if L < 1e-5: L = 1e-5; ax = Vector((0, 1e-5, 0))
    q = Vector((0, 0, 1)).rotation_difference(ax.normalized()).to_matrix(); R = []
    pr = [(-ra*math.cos(t)*1., ra*math.sin(t)) for t in (.35, .8, 1.25)]+[(0, ra), (L*.5, (ra+rb)/2), (L, rb)]+[(L+rb*math.cos(t), rb*math.sin(t)) for t in (1.25, .8, .35)]
    for z, r in pr: R.append([bm.verts.new(a+q @ Vector((r*math.cos(math.tau*i/n), r*math.sin(math.tau*i/n), z))) for i in range(n)])
    for p, s in zip(R, R[1:]):
        for i in range(n): bm.faces.new((p[i], p[(i+1) % n], s[(i+1) % n], s[i]))
    bm.faces.new(R[0][::-1]); bm.faces.new(R[-1])


def blob(bm, c, r, rot=(0, 0, 0), n=12):
    m = Matrix.Translation(c) @ Matrix.Rotation(rot[1], 4, 'Y') @ Matrix.Rotation(rot[0], 4, 'X') @ Matrix.Rotation(rot[2], 4, 'Z') @ Matrix.Diagonal((*r, 1))
    bmesh.ops.create_uvsphere(bm, u_segments=n, v_segments=max(6, n//2), radius=1, matrix=m)


def slab(bm, pts, t):
    """A thin plate through a loop of points, t thick."""
    P = [Vector(p) for p in pts]; n = Vector((0, 0, 0))
    for a, b in zip(P, P[1:]+P[:1]): n += (a-P[0]).cross(b-P[0])
    n.normalize(); A = [bm.verts.new(p+n*t/2) for p in P]; B = [bm.verts.new(p-n*t/2) for p in P]; c = sum(P, Vector())/len(P); ca, cb = bm.verts.new(c+n*t*.8), bm.verts.new(c-n*t*.8)
    for i in range(len(P)):
        j = (i+1) % len(P); bm.faces.new((A[i], A[j], ca)); bm.faces.new((B[j], B[i], cb)); bm.faces.new((A[j], A[i], B[i], B[j]))


def melt(key, build, tris, voxel):
    """(verts, faces) of what `build(bm)` puts together, melted at `voxel` and thinned to about `tris` triangles."""
    k = (key, tris)
    if k in _cache: return _cache[k]
    bm = bmesh.new(); build(bm); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); me = bpy.data.meshes.new('s'); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new('s', me); bpy.context.scene.collection.objects.link(o)
    for t, a in (('REMESH', dict(mode='VOXEL', voxel_size=voxel)), ('SMOOTH', dict(factor=.5, iterations=2))):
        m = o.modifiers.new(t, t); [setattr(m, x, y) for x, y in a.items()]
    dg = bpy.context.evaluated_depsgraph_get(); e = o.evaluated_get(dg); n = sum(len(p.vertices)-2 for p in e.data.polygons); m = o.modifiers.new('d', 'DECIMATE'); m.ratio = min(1, tris/max(n, 1))
    dg = bpy.context.evaluated_depsgraph_get(); e = o.evaluated_get(dg); d = e.data; out = ([tuple(v.co) for v in d.vertices], [tuple(p.vertices) for p in d.polygons])
    bpy.data.objects.remove(o); _cache[k] = out; return out


def place(k, mesh, col, mat):
    V, F = mesh
    if k.lod: k.smooth(V, F, col, mat)
    else: [k.f([V[i] for i in f], col, mat) for f in F]


def many(k, tris, least):
    """How many triangles a figure gets: 1,300 at most, 5,000 in a .hi."""
    return max(least, min(int(tris*k.q/2), 5000 if k.tier == 2 else 1300))


def figure(bm, r=(-.24, .78, -.12), l=(.24, .78, -.12), robe=True, wings=0, lean=0., head=True, seed=1, crown=False, elbow=.05, stride=.03, wingpose='up'):
    """A robed figure; r and l: where its right and left hands are (the right hand is at -x... seen from behind +x)."""
    rn = random.Random(seed); sh_ = .80; hip = .52
    limb(bm, (0, hip, 0), (0, sh_-.05, -.0), .092, .098); blob(bm, (0, .72, -.02), (.115, .10, .078)); limb(bm, (-.10, sh_-.01, 0), (.10, sh_-.01, 0), .047, .047)
    limb(bm, (0, sh_, 0), (0, .875, -.005), .038, .034)
    if head:
        blob(bm, (0, .925, -.012), (.05, .066, .06)); blob(bm, (0, .945, .018), (.056, .056, .056)); blob(bm, (0, .915, -.071), (.012, .018, .016)); blob(bm, (0, .884, -.045), (.027, .022, .03)); blob(bm, (0, .944, -.052), (.042, .012, .02)); blob(bm, (0, .945, .068), (.032, .032, .028))
    if crown: limb(bm, (0, .975, .0), (0, .995, .0), .045, .055)
    for h, g in ((r, -1), (l, 1)):
        s = Vector((g*.125, sh_-.01, 0)); h = Vector(h); m = (s+h)/2; ds = (h-s).length; b = math.sqrt(max(0, .19**2-(ds/2)**2)); ax = (h-s).normalized(); dn = Vector((g*.35, -1, .45)); dn = (dn-ax*dn.dot(ax)).normalized(); e = m+dn*b
        limb(bm, s, e, .043, .035); limb(bm, e, h, .035, .025); blob(bm, h, (.028, .032, .028))
        if robe: limb(bm, s, s.lerp(e, .8), .058, .06)
    if robe:
        limb(bm, (0, hip+.06, 0), (0, .06, 0), .098, .125)
        for i in range(15):
            a = math.tau*i/15+rn.uniform(-.1, .1); q = rn.uniform(.85, 1.1); limb(bm, (.085*math.cos(a), .60, .070*math.sin(a)), (.155*q*math.cos(a), .015, .145*q*math.sin(a)+.02), .017, .027, 6)
        limb(bm, (-.11, .80, -.05), (.10, .52, -.075), .028, .034, 6); limb(bm, (.10, .52, -.07), (.14, .25, -.06), .03, .02, 6)
        blob(bm, (stride+.04, .018, -.15), (.03, .022, .055)); blob(bm, (-.06, .018, -.13), (.03, .022, .055))
    else:
        for g in (-1, 1): z = -stride*g*3; limb(bm, (g*.05, hip, 0), (g*.06, .28, z*.5-.03), .062, .045); limb(bm, (g*.06, .28, z*.5-.03), (g*.065, .04, z), .043, .026); blob(bm, (g*.065, .018, z-.035), (.028, .022, .06))
        limb(bm, (0, .56, 0), (0, .42, 0), .10, .125)
    if wings:
        for g in (-1, 1):
            w = wings
            if wingpose == 'up': P = [(g*.05, .74, .07), (g*.20, .92, .14), (g*.34, 1.06, .17), (g*.42, 1.28, .18), (g*.40, 1.02, .2), (g*.36, .82, .2), (g*.27, .62, .19), (g*.16, .52, .16), (g*.06, .56, .1)]
            else: P = [(g*.05, .76, .07), (g*.26, .93, .12), (g*.52, 1.02, .13), (g*.80, 1.0, .12), (g*.66, .84, .15), (g*.52, .70, .16), (g*.36, .58, .16), (g*.18, .52, .14), (g*.06, .60, .1)]
            P = [(x*w, .74+(y-.74)*w, z) for x, y, z in P]; slab(bm, P, .035); limb(bm, P[0], P[1], .03, .028); limb(bm, P[1], P[2], .028, .024); limb(bm, P[2], P[3], .024, .012)
            tip = [Vector(p) for p in P[3:9]]; root = [Vector(P[3]).lerp(Vector(P[2]), .5), Vector(P[2]), Vector(P[1])]
            for i in range(11):                             # the long feathers, side by side
                t = i/10*4.0; q = tip[int(min(t, 3.99))].lerp(tip[int(min(t, 3.99))+1], t-int(min(t, 3.99))); u = i/10*1.99; o = root[int(u)].lerp(root[int(u)+1], u-int(u)); limb(bm, o, q+(q-o)*.07*(i % 2+.4), .021, .017, 6)


def stand(k, tris=700, col=None, mat='carved', key='f', **a):
    place(k, melt(key+repr(sorted(a.items())), lambda b: figure(b, **a), many(k, tris, 24), .0135), col, mat)


def _bust(bm):
    limb(bm, (0, 0, .01), (0, .10, .01), .07, .10); limb(bm, (-.13, .17, .02), (.13, .17, .02), .075, .075); blob(bm, (0, .13, -.01), (.15, .11, .095)); limb(bm, (0, .2, .01), (0, .30, -.005), .05, .043)
    blob(bm, (0, .375, -.012), (.062, .083, .076)); blob(bm, (0, .40, .02), (.068, .066, .068)); blob(bm, (0, .365, -.085), (.014, .021, .018)); blob(bm, (0, .325, -.055), (.032, .026, .03))
def bust(k, tris=300, col=None, mat='bronze'): place(k, melt('bust', _bust, many(k, tris, 40), .012), col, mat)


def _seated(bm):
    limb(bm, (0, .42, .05), (0, .70, .06), .12, .115); limb(bm, (-.12, .72, .05), (.12, .72, .05), .05, .05); limb(bm, (0, .74, .04), (0, .83, .03), .04, .036); blob(bm, (0, .885, .02), (.05, .066, .06)); blob(bm, (0, .905, .05), (.056, .055, .055)); blob(bm, (0, .876, -.041), (.012, .018, .016)); blob(bm, (0, .846, -.016), (.028, .022, .03)); blob(bm, (0, .905, -.022), (.042, .012, .02)); limb(bm, (0, .945, .03), (0, .975, .03), .03, .042)
    for g in (-1, 1):
        limb(bm, (g*.07, .42, .04), (g*.09, .43, -.20), .085, .07); limb(bm, (g*.09, .43, -.20), (g*.09, .06, -.22), .068, .07); limb(bm, (g*.15, .70, .04), (g*.20, .54, .0), .05, .045); limb(bm, (g*.20, .54, 0), (g*.17, .52, -.17), .042, .03); blob(bm, (g*.17, .53, -.19), (.03, .03, .03))
        blob(bm, (g*.06, .02, -.31), (.035, .025, .05))
    rn = random.Random(4)
    for i in range(13): x = -.19+.38*i/12; limb(bm, (x*.8, .46, -.18), (x*1.15, .02, -.24-.05*math.cos(x*7)+rn.uniform(-.01, .01)), .03, .035, 6)
    for i in range(9): x = -.17+.34*i/8; limb(bm, (x, .72, .10), (x*1.7, .05, .18), .04, .05, 6)
    limb(bm, (.17, .53, -.19), (.20, .95, -.16), .018, .018, 6); blob(bm, (.2, .96, -.16), (.024, .03, .024)); blob(bm, (-.17, .585, -.19), (.04, .04, .04))
def seated(k, tris=1200, col=None, mat='carved'): place(k, melt('seated', _seated, many(k, tris, 40), .013), col, mat)


def _buddha(bm):
    """Seated cross-legged on a lotus, hands together at the chest as the pagoda's teaching Buddha's are."""
    for i in range(16): a = math.tau*i/16; limb(bm, (.20*math.cos(a), .10, .17*math.sin(a)), (.33*math.cos(a), .16, .29*math.sin(a)), .06, .035, 6)
    limb(bm, (0, .02, 0), (0, .12, 0), .27, .24); limb(bm, (0, .20, .03), (0, .58, .03), .145, .135); limb(bm, (-.13, .59, .03), (.13, .59, .03), .058, .058); limb(bm, (0, .62, .02), (0, .73, .01), .046, .042)
    blob(bm, (0, .80, 0), (.062, .082, .072)); blob(bm, (0, .83, .015), (.068, .068, .068)); blob(bm, (0, .905, .02), (.032, .03, .032)); blob(bm, (0, .79, -.076), (.013, .02, .016)); blob(bm, (0, .752, -.05), (.03, .022, .03))
    for g in (-1, 1):
        blob(bm, (g*.067, .785, .01), (.012, .04, .016)); limb(bm, (g*.09, .21, 0), (g*.27, .20, -.13), .085, .07); limb(bm, (g*.27, .20, -.13), (g*-.05, .19, -.24), .07, .045)
        limb(bm, (g*.16, .57, .02), (g*.22, .38, -.02), .055, .05); limb(bm, (g*.22, .38, -.02), (g*.035, .46, -.19), .045, .03); blob(bm, (g*.03, .48, -.20), (.026, .045, .026))
    for i in range(6): t = i/5; limb(bm, (-.13+.05*t, .60-.02*t, -.06), (.10-.14*t, .27, -.115), .016, .016, 6)
def buddha(k, tris=900, col=None, mat='gilt'): place(k, melt('buddha', _buddha, many(k, tris, 40), .013), col, mat)


def _horse(bm, pose):
    """A horse 1 long in the body (withers about 1 high), facing -z: 'gallop' (forelegs up), 'stand'."""
    up = pose != 'stand'; T = (lambda p: p) if not up else (lambda p: (p[0], .62+(p[1]-.62)*math.cos(.24)-(p[2]-.35)*math.sin(.24)*1.0, .35+(p[1]-.62)*math.sin(.24)+(p[2]-.35)*math.cos(.24)))
    L = lambda a, b, r, s, n=10: limb(bm, T(a), T(b), r, s, n); B = lambda c, r: blob(bm, T(c), r, (-.24 if up else 0, 0, 0))
    L((0, .82, -.33), (0, .80, .30), .165, .17); B((0, .83, -.36), (.16, .21, .17)); B((0, .84, .33), (.175, .20, .20)); B((0, .74, 0), (.165, .15, .30))
    L((0, .84, -.38), (0, 1.05, -.56), .175, .135); L((0, 1.05, -.56), (0, 1.16, -.69), .135, .095); L((0, .97, -.30), (0, 1.21, -.61), .095, .065)
    L((0, 1.17, -.69), (0, .97, -.92), .092, .056); B((0, 1.15, -.71), (.070, .09, .095)); B((0, .97, -.93), (.050, .055, .06)); B((0, 1.09, -.76), (.06, .09, .075))
    for g in (-1, 1): L((g*.045, 1.21, -.64), (g*.055, 1.31, -.655), .026, .012, 6)
    for i in range(9): t = i/8; L((0, 1.02+.21*t, -.28-.36*t), (.035*(-1)**i, .93+.18*t, -.18-.34*t), .036, .024, 6)
    for i in range(5): L((0, .92, .50), ((i-2)*.035, .45+.05*abs(i-2), .74+.03*(i % 2)), .035, .025, 6)
    for g in (-1, 1):
        q = .06*g
        if up:
            L((g*.10, .72, -.40), (g*.10, .60, -.70+q), .075, .05); L((g*.10, .60, -.70+q), (g*.10, .36, -.62+q*2), .043, .03); L((g*.10, .36, -.62+q*2), (g*.10, .27, -.53+q*2), .032, .042)
            a, b, c, d = T((g*.11, .74, .36)), (g*.12, .40, .28+q), (g*.12, .22, .56+q), (g*.12, .03, .50+q)
            limb(bm, a, b, .11, .065); limb(bm, b, c, .058, .036); limb(bm, c, d, .034, .032); limb(bm, d, (d[0], .015, d[2]-.05), .04, .035)
        else:
            L((g*.10, .72, -.36), (g*.10, .42, -.38+q), .075, .045); L((g*.10, .42, -.38+q), (g*.10, .10, -.38+q), .036, .03); L((g*.10, .10, -.38+q), (g*.10, .025, -.41+q), .036, .045)
            L((g*.11, .74, .36), (g*.12, .48, .34+q), .11, .06); L((g*.12, .48, .34+q), (g*.12, .36, .46+q), .055, .04); L((g*.12, .36, .46+q), (g*.12, .10, .44+q), .034, .03); L((g*.12, .10, .44+q), (g*.12, .025, .41+q), .036, .045)
def horse(k, pose='gallop', tris=900, col=None, mat='plain'): place(k, melt('horse'+pose, lambda b: _horse(b, pose), many(k, tris, 40), .018), col, mat)


def _lion(bm):
    limb(bm, (0, .62, -.38), (0, .60, .40), .17, .15); blob(bm, (0, .64, -.42), (.19, .22, .20)); blob(bm, (0, .60, .42), (.16, .18, .17)); limb(bm, (0, .72, -.52), (0, .88, -.66), .17, .15); blob(bm, (0, .92, -.74), (.12, .13, .13)); blob(bm, (0, .86, -.87), (.07, .065, .07))
    for i in range(16): a = math.tau*i/16; limb(bm, (.10*math.cos(a), .90+.11*math.sin(a), -.70), (.19*math.cos(a), .84+.22*math.sin(a), -.54), .05, .045, 6)
    for g in (-1, 1):
        limb(bm, (g*.12, .55, -.42), (g*.12, .07, -.46+.12*g), .085, .055); blob(bm, (g*.12, .05, -.52+.12*g), (.06, .05, .09)); limb(bm, (g*.11, .55, .42), (g*.12, .30, .36-.1*g), .11, .06); limb(bm, (g*.12, .30, .36-.1*g), (g*.12, .07, .45-.1*g), .055, .045); blob(bm, (g*.12, .05, .39-.1*g), (.055, .05, .085))
    limb(bm, (0, .66, .55), (.05, .35, .72), .03, .025, 6); limb(bm, (.05, .35, .72), (.10, .18, .66), .025, .045, 6)
def lion(k, tris=900, col=None, mat='carved'): place(k, melt('lion', _lion, many(k, tris, 40), .02), col, mat)


def _dragon(bm):
    """One of the City's dragons, crouched with its wings up and its tail round, facing -z."""
    limb(bm, (0, .42, .34), (0, .52, -.10), .17, .155); blob(bm, (0, .40, .36), (.19, .20, .19)); blob(bm, (0, .56, -.16), (.165, .20, .17))
    N = [(0, .62, -.20, .125), (0, .82, -.34, .10), (0, 1.00, -.36, .085), (0, 1.12, -.44, .075)]
    for a, b in zip(N, N[1:]): limb(bm, a[:3], b[:3], a[3], b[3])
    blob(bm, (0, 1.14, -.48), (.085, .08, .11)); limb(bm, (0, 1.13, -.54), (0, 1.07, -.74), .065, .036); limb(bm, (0, 1.06, -.55), (0, .985, -.68), .036, .022, 6); blob(bm, (0, 1.10, -.75), (.034, .024, .03))
    for i in range(9): t = i/8; y = .66+.55*t; z = -.10-.30*t; limb(bm, (0, y-.02, z-.03), (0, y+.05, z+.07), .026, .008, 6)            # the crest
    for g in (-1, 1):
        limb(bm, (g*.05, 1.18, -.44), (g*.10, 1.32, -.34), .028, .008, 6); blob(bm, (g*.05, 1.165, -.55), (.022, .02, .026))
        limb(bm, (g*.12, .50, -.16), (g*.15, .26, -.26), .075, .05); limb(bm, (g*.15, .26, -.26), (g*.14, .05, -.30), .046, .036); blob(bm, (g*.14, .035, -.37), (.055, .04, .085))
        limb(bm, (g*.14, .40, .32), (g*.21, .26, .10), .13, .075); limb(bm, (g*.21, .26, .10), (g*.20, .06, .26), .055, .038); blob(bm, (g*.20, .035, .17), (.055, .04, .10))
        W = [(g*.10, .62, .02), (g*.26, .98, .10), (g*.34, 1.30, .20), (g*.44, 1.05, .36), (g*.40, .90, .40), (g*.42, .72, .46), (g*.32, .62, .42), (g*.30, .46, .42), (g*.14, .44, .24)]
        slab(bm, W, .035); limb(bm, W[0], W[1], .042, .032); limb(bm, W[1], W[2], .032, .012)
        for p in (W[3], W[5], W[7]): limb(bm, W[1], p, .024, .012, 6)                                                          # the wing's ribs
    A = [(0, .30, .50, .10), (.10, .13, .62, .08), (.30, .07, .54, .06), (.38, .06, .30, .048), (.33, .07, .06, .035)]
    for a, b in zip(A, A[1:]): limb(bm, a[:3], b[:3], a[3], b[3])
    limb(bm, (.33, .07, .06), (.30, .12, -.08), .05, .008, 6)
def dragon(k, tris=900, col=None, mat='carved'): place(k, melt('dragon', _dragon, many(k, tris, 40), .013 if k.tier == 2 else .018), col, mat)


def _group(bm, seed):
    """A sculpture group: a mother and children, a figure beside, melted into a rocky seat."""
    rn = random.Random(seed); blob(bm, (0, .16, .06), (.30, .2, .22))
    for x, z, s, y in ((0, .02, .92, .06), (-.2, -.05, .55, .02), (.21, -.04, .62, .02)):
        b2 = bmesh.new(); figure(b2, r=(-.2, .55, -.2), l=(.22, .62, -.16), seed=seed+int(x*100)); 
        for v in b2.verts: v.co = Vector((x+v.co.x*s, y+v.co.y*s, z+v.co.z*s))
        me = bpy.data.meshes.new('g'); b2.to_mesh(me); bm.from_mesh(me); b2.free()
    for i in range(6): blob(bm, (rn.uniform(-.28, .28), rn.uniform(.03, .16), rn.uniform(-.2, .16)), (.08, .07, .08))
def group(k, seed=1, tris=1400, col=None, mat='carved'): place(k, melt(f'group{seed}', lambda b: _group(b, seed), many(k, tris, 40), .015), col, mat)
