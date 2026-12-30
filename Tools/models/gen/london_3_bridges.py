"""London's bridges, dressed: reads each baked bridge and adds what the bake leaves out.

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/models/gen/london_3_bridges.py [name...]

(any python3 with numpy). The bake (BikarTests/BridgeBake.swift, BridgeTool.swift) fits each bridge to its road and its
water; this script keeps every deck, clearance, parapet line, pier and lamp where the bake put it, and works on its faces:
handrails, balusters, copings, cornice mouldings, arch flanges, lamp standards and lanterns, coursed piers with a tide
line, cables that are round, and materials by what each face is made of (the bake's `plain` split into tarmac, paving,
iron...). It reads the bake from source/london unless the file in the folder is a
newer bake (one without this script's mark), so it can be run again. After a new bake, put it in source/london too.
It writes <name>.obj, <name>.far.obj, and the bridges' materials into the file named by --materials.
Give --far too, or the far versions go. Then Tools/models/split_faces.py --write on what it wrote: Bikar takes no face of more than 8 corners.
"""
import json, re, sys, hashlib
import sources
from london_3_mesh import *

MARK = 'Dressed by Tools/models/gen/london_3_bridges.py'
UP = V(0, 1, 0)

LOOKS = {   # the materials the bridges share: the same picture and contrast wherever two can (tile is free)
    'tarmac': {'texture': 'base:gravel.png', 'normal': 'base:gravel-n.png', 'project': 'box', 'tile': 1.1, 'contrast': 1, 'roughness': .95},
    'paving': {'texture': 'base:concrete.png', 'normal': 'base:concrete-n.png', 'project': 'box', 'tile': 2.4, 'contrast': .8, 'roughness': .9},
    'granite': {'texture': 'base:granite.png', 'normal': 'base:granite-n.png', 'project': 'box', 'tile': 1.2, 'contrast': .6, 'roughness': .8},
    'ashlar': {'texture': 'base:stone-blocks.png', 'normal': 'base:stone-blocks-n.png', 'project': 'box', 'tile': 2.4, 'contrast': .6, 'roughness': .9},
    'portland': {'texture': 'base:stone-rustic.png', 'normal': 'base:stone-rustic-n.png', 'project': 'box', 'tile': 3, 'contrast': .6, 'roughness': .9},
    'painted-iron': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .4, 'roughness': .5},
    'cable': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .25, 'roughness': .3},
    'ribbed': {'texture': 'base:corrugated.png', 'normal': 'base:corrugated-n.png', 'project': 'box', 'grain': 'x', 'tile': 2.6, 'contrast': 1.2, 'roughness': .45},      # the Millennium's deck, ribbed across
    'sleepers': {'texture': 'track.png', 'normal': 'track-n.png', 'project': 'box', 'tile': 2.6, 'roughness': 1, 'own': True},      # london_3_textures.py: four sleepers a copy, in ballast; `looks` turns it across the track
    'bars': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .4, 'roughness': .5, 'doubleSided': True},      # cut flat and seen from both sides
    'stone-bars': {'texture': 'base:stone-rustic.png', 'normal': 'base:stone-rustic-n.png', 'project': 'box', 'tile': 3, 'contrast': .6, 'roughness': .9, 'doubleSided': True},
    'steelwork': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .25, 'roughness': .4},
    'soffit': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': 1.6, 'contrast': .4, 'roughness': .8},
    'cement': {'texture': 'base:concrete.png', 'normal': 'base:concrete-n.png', 'project': 'box', 'tile': 3.6, 'contrast': .8, 'roughness': .9},
    'gravel': {'texture': 'base:gravel.png', 'normal': 'base:gravel-n.png', 'project': 'box', 'tile': 1.6, 'contrast': 1, 'roughness': 1},
    'rail': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .4, 'roughness': .35},
    'brickwork': {'texture': 'base:brick-yellow.png', 'normal': 'base:brick-yellow-n.png', 'project': 'box', 'tile': 2, 'contrast': .8},
    'gilt': {'roughness': .35}, 'glass': {'roughness': .15},
}


TURNS = {k: 'sleepers' if not k else 'sleepers_%s%d' % ('l' if k < 0 else 'r', abs(k)) for k in range(-16, 17, 4)}          # a track that bends takes the picture turned with it, four degrees at a time
LOOKS.update({v: LOOKS['sleepers'] for v in TURNS.values()})


def hx(c): return '%02x%02x%02x' % tuple(int(round(x * 255)) for x in c)
def noise(p, s=.23):
    a = math.sin(p[0] * s * 1.7 + p[2] * s * 2.9 + p[1] * .7) + math.sin(p[0] * s * .61 - p[2] * s * 1.13 + 1.3) + math.sin(p[1] * 2.1 + p[0] * .11)
    return a / 3
def weather(c, p, k=.05): return shade(c, 1 + k * noise(p))


class Box:
    """A baked box or beam: its middle and three half extents, `v` the most upright of them."""
    def __init__(b, P):
        o = P[0]; d = sorted((q - o for q in P[1:]), key=np.linalg.norm); e = [d[0]]
        for q in d[1:]:
            if len(e) < 3 and all(abs(np.dot(q, x)) < .02 * np.linalg.norm(q) * np.linalg.norm(x) + 1e-5 for x in e): e.append(q)
        b.ok = len(e) == 3 and np.linalg.norm(o + sum(e) - P[1:], axis=1).min() < .02
        if not b.ok: return
        b.c = P.mean(0); e = [x / 2 for x in e]; b.e = e
        i = max(range(3), key=lambda k: abs(unit(e[k])[1])); b.v = e[i] * (1 if e[i][1] >= 0 else -1); h = [e[k] for k in range(3) if k != i]
        b.a, b.b = h; b.h = 2 * np.linalg.norm(b.v); b.w = [2 * np.linalg.norm(x) for x in h]; b.up = abs(unit(b.v)[1]) > .995
        k = max(range(3), key=lambda k: np.linalg.norm(e[k])); b.long = e[k]; b.L = 2 * np.linalg.norm(e[k])
        s = [e[j] for j in range(3) if j != k]; b.s = s; b.t = [2 * np.linalg.norm(x) for x in s]
        b.foot = b.c - b.v


class Prism:
    """A baked prism: two rings about an upright axis, or a cone."""
    def __init__(p, P):
        ys = sorted({round(y, 2) for y in P[:, 1]}); p.ok = False
        lo = P[np.abs(P[:, 1] - P[:, 1].min()) < .02]; hi = P[np.abs(P[:, 1] - P[:, 1].max()) < .02]
        if len(lo) + len(hi) != len(P) or len(lo) < 3: return
        c = lambda R: (R.min(0) + R.max(0)) / 2 if len(R) < 4 else R.mean(0)
        def mid(R):
            for q in R:   # a ring with its middle point
                r = np.linalg.norm(R - q, axis=1); r = r[r > 1e-6]
                if len(r) and r.max() - r.min() < .02: return q, np.array([x for x in R if np.linalg.norm(x - q) > 1e-6])
            return R.mean(0), R
        a, A = mid(lo); b, B = mid(hi) if len(hi) > 1 else (hi[0], hi)
        if np.hypot(*(a - b)[[0, 2]]) > .03: return
        p.foot = a; p.h = b[1] - a[1]; p.n = max(len(A), len(B)); p.r0 = np.linalg.norm(A - a, axis=1).mean() if len(A) > 1 else 0; p.r1 = np.linalg.norm(B - b, axis=1).mean() if len(B) > 1 else 0
        p.ref = unit(A[0] - a) if len(A) > 1 else V(1, 0, 0); p.ok = p.h > 1e-3 and p.n >= 3 and p.h > .03 * max(p.r0, p.r1)


class Comp:
    def __init__(s, faces):
        s.f = faces; s.mat = faces[0][0]; s.col = faces[0][1][0]; s.hex = hx(s.col); s.P = corners(faces); s.tris = sum(len(f[2]) - 2 for f in faces)
        s.box = Box(s.P) if len(s.P) == 8 and s.tris >= 8 else None
        if s.box is not None and not s.box.ok: s.box = None
        s.prism = Prism(s.P) if s.box is None and 7 <= len(s.P) <= 26 and len(s.f) >= 2 else None
        if s.prism is not None and not s.prism.ok: s.prism = None


def panels(faces):
    """The bake's `panel(a, b, c, d)`s, each two triangles one after the other: (material, colour, a, b, c, d); and the faces left."""
    out, rest, i = [], [], 0
    while i < len(faces):
        f = faces[i]
        if i + 1 < len(faces):
            g = faces[i + 1]
            if len(f[2]) == len(g[2]) == 3 and f[0] == g[0] and f[1][0] == g[1][0]:
                k = lambda p: tuple(np.round(p, 4))
                A, B = [k(p) for p in f[2]], [k(p) for p in g[2]]; sh = set(A) & set(B)
                if len(sh) == 2 and A[0] not in sh:
                    d = next(p for p, q in zip(g[2], B) if q not in sh); out.append((f[0], f[1][0], f[2][0], f[2][1], f[2][2], d)); i += 2; continue
                if len(sh) == 2 and A[1] not in sh and A[2] in sh:   # wound the other way: (a, c, b)
                    pass
        rest.append(f); i += 1
    return out, rest


class Dresser:
    def __init__(self, name, m, water):
        self.name, self.m, self.wl = name, m, water
        self.out = Mesh(); self.far = Mesh(); self.lampcount = 0

    # MARK: small things

    def rod(self, mat, col, b, n=4, r=None, far=False):
        """A beam as a round bar (shaded round by its normals), or a square one in shade."""
        r = r or (b.t[0] + b.t[1]) / 4; a = b.c - b.long; self.out.tube(mat, col, a, b.c + b.long, r * (1.12 if n < 6 else 1), n)
        if far: self.far.f += plank(mat, col, b)

    def baluster(self, mat, col, b):
        a = b.c - b.long; L = b.L; r = .5 * (b.t[0] + b.t[1]) / 2
        if self.lite:      # cut flat, its waist and all, seen from both faces
            o = self.road.at(b.c)[2]; u = unit(np.cross(o, UP)); p = lambda w, h: a + u * w + UP * L * h
            mat = flatbar(mat); self.out.look(mat, shade(col, .9), [p(-r * 1.15, 0), p(r * 1.15, 0), p(r * .5, .24), p(-r * .5, .24)], o); self.out.look(mat, col, [p(-r * .5, .24), p(r * .5, .24), p(r, 1), p(-r, 1)], o)
            return
        self.out.lathe(mat, col, a, [(r * 1.25, 0), (r * .62, L * .22), (r * 1.15, L)], 3 if self.tight else 4, axis=b.long, ref=unit(b.s[0] + b.s[1]), smooth=False)

    def plinth(self, mat, col, b, top=True):
        """A lamp's pedestal: a stepped foot, a die, and a moulded cap."""
        r = lambda k: (b.w[0] / 2 + k) * math.sqrt(2); h = b.h; ref = unit(b.a) + unit(b.b)
        self.out.lathe(mat, col, b.foot, [(r(.05), 0), (r(.05), h * .26), (r(-.03), h * .33), (r(-.03), h * .88), (r(.03), h)], 4, ref=ref, smooth=False, cols=[shade(col, k) for k in (.75, 1, 1, 1, 1)])
        self.far.f += crate(mat, col, b)

    def column(self, mat, col, p, trim=None):
        r0, r1, h = p.r0, p.r1, p.h; n = 8 if p.r0 > .17 else 8
        if h > 5.6:   # a plain modern column: a door in a stout foot, then a taper
            prof = [(r0 * 1.35, 0), (r0 * 1.35, 1.1), (r0 * .95, 1.25), (r1, h)]; cs = [shade(col, .8), col, col, shade(col, 1.05)]
        else:
            prof = [(r0 * 1.55, 0), (r0 * 1.55, .1), (r0 * 1.1, .2), (r0 * 1.0, .62), (r0 * 1.3, .7), (r0 * .92, .8), (r1 * 1.02, h - .3), (r1 * 1.7, h - .2), (r1 * 1.1, h - .08), (r1, h)]
            cs = [shade(col, k) for k in (.75, .9, .95, 1, 1.12, .95, 1.02, 1.12, 1, .9)]
        if self.tight and h <= 5.6: k = (0, 2, 5, 7, 9) if self.name.startswith('westminster') else (0, 2, 5, 6, 7, 9); prof, cs = [prof[i] for i in k], [cs[i] for i in k]
        self.out.lathe(mat, col, p.foot, prof, 5 if self.name.startswith('westminster') else 6 if self.tight else n, ref=p.ref, cols=cs)
        self.far.lathe(mat, col, p.foot, [(r0, 0), (r1, h)], 3, smooth=False)

    def collar(self, mat, col, p):
        r = max(p.r0, p.r1); h = p.h
        self.out.lathe(mat, col, p.foot, [(r * .9, 0), (r * 1.14, h * .5), (r * .9, h)] if self.tight else [(r * .9, 0), (r * 1.12, h * .25), (r * 1.12, h * .75), (r * .9, h)], 6 if self.tight else 8, ref=p.ref)

    def lantern_cap(self, mat, col, p):
        r, h = max(p.r0, p.r1), p.h
        prof = [(r * .8, -.0), (r * 1.08, .01), (r * 1.08, .05), (r * .62, h * .42), (r * .3, h * .78), (r * .22, h * .9), (r * .32, h * 1.08), (0, h * 1.35)]; cs = [shade(col, k) for k in (.8, 1.1, 1.1, 1, .95, .9, 1.1, 1.1)]
        if self.tight: k = (1, 3, 5, 7); prof, cs = [prof[i] for i in k], [cs[i] for i in k]
        self.out.lathe(mat, col, p.foot, prof, 4, ref=p.ref, smooth=False, cols=cs)
        self.far.lathe(mat, col, p.foot, [(r, 0), (0, h)], 3, ref=p.ref, smooth=False)

    def lantern_frame(self, mat, col, b):
        """Bars at the corners of a lantern's glass (the glass itself stays the bake's)."""
        t = .03 * max(1, b.w[0] / .36)
        for i in (-1, 1):
            for j in (-1, 1):
                x, z = unit(b.a) * i, unit(b.b) * j; c = b.c + b.a * i + b.b * j + (x + z) * .004; v = unit(x - z) * t; w = b.v * 1.02
                self.out.look(mat, col, [c - w - v, c - w + v, c + w + v, c + w - v], x + z)

    def stone(self, comp, mat='portland', lip=True):
        """A pier's stone: cut at the tide's lines, weed and wet below, a paler dry course above, and its courses' shades."""
        wl = self.wl; cuts = [wl + .15, wl + 1.0, wl + 2.0]
        def tide(c, p):
            y = p[1] - wl; c = weather(c, p, .06)
            if y < .2: return mix(shade(c, .42), (.16, .2, .12), .45)
            if y < 1.05: return mix(shade(c, .62), (.3, .32, .2), .3)
            if y < 2.05: return shade(c, .9)
            return c
        for f in comp.f:
            for g in cut_y(f[2], cuts): self.out.face(mat, [tide(comp.col, p) for p in g], g)
        self.far.f += [(mat, [tide(comp.col, p) for p in f[2]], f[2], None, None) for f in comp.f]

    def strip(self, mat, col, S, sec, sd, far=False, cols=None):
        """A moulding along the bridge: `sec` its section [(out from the middle, up from the road)...] on side `sd`."""
        rows = [[p + r * sd * o + UP * y for o, y in sec] for p, r in S]
        for (r0, r1, (p0, rr, ), ) in zip(rows, rows[1:], S):
            for i in range(len(sec) - 1):
                (o0, y0), (o1, y1) = sec[i], sec[i + 1]
                d = rr * sd * (y1 - y0) - UP * (o1 - o0)       # sections run upwards on the outside, so out is to their right
                c = cols[i] if cols else col
                self.out.look(mat, [weather(c, q, .04) for q in (r0[i], r1[i], r1[i + 1], r0[i + 1])], [r0[i], r1[i], r1[i + 1], r0[i + 1]], d)


def flatbar(mat): return {'portland': 'stone-bars', 'stone': 'stone-bars'}.get(mat, 'bars')


def plank(mat, col, b):
    """A beam's two broad faces and none of its ends, for far versions."""
    M = Mesh(); s0, s1 = b.s
    for d, w in ((s0, s1), (-s0, s1), (s1, s0), (-s1, s0)): M.look(mat, col, [b.c - b.long + d - w, b.c - b.long + d + w, b.c + b.long + d + w, b.c + b.long + d - w], d)
    return M.f


def crate(mat, col, b, skip='y'):
    M = Mesh(); M.box(mat, col, b.c, b.a, b.v, b.b, skip=skip); return M.f


def cut_y(pts, levels):
    """A flat polygon cut into pieces at each height."""
    pieces = [list(pts)]
    for L in levels:
        nxt = []
        for q in pieces:
            lo, hi = [], []
            for a, b in zip(q, q[1:] + q[:1]):
                da, db = a[1] - L, b[1] - L
                (hi if da >= 0 else lo).append(a)
                if da * db < 0 and min(abs(da), abs(db)) > 1e-4:
                    x = a + (b - a) * (da / (da - db)); lo.append(x); hi.append(x)
            nxt += [r for r in (lo, hi) if len(r) >= 3]
        pieces = nxt
    return pieces


# MARK: what each family is

def source(name, latest=False):
    path = os.path.join(MODELS, name + '.obj'); t = open(path).read()
    if MARK not in t[:600]: return t
    return sources.text('london', name)


TRACKS = ('6e665c', '585249', '635c53', '5a4e44', '9c9a96', '5e5c5a', '7b7a77')


def ROAD(D, fam):
    game = [f for f in D.m.f if f[0].split('-')[0] in ('halo', 'light', 'lamplight', 'glow', 'windows', 'water')]
    solid = [f for f in D.m.f if f[0].split('-')[0] not in ('halo', 'light', 'lamplight', 'glow', 'windows', 'water')]
    D.out.f += game; D.far.f += [g for g in game if not g[0].startswith('glow')]
    lit = list(components([g for g in game if g[0].startswith('glow')]))      # far off a lantern is its four sides, a bulb one face
    for c in lit:
        q = [f for f in c if abs(unit(newell(f[2]))[1]) < .5]; e = np.ptp(corners(c), axis=0).max(); D.far.f += (q if e > .3 and len(lit) < 45 else q[:1] + q[-1:]) or c[:2]
    comps = [Comp(c) for c in components(solid)]
    glows = [Comp(c) for c in components([f for f in game if f[0].startswith('glow')])]
    strips = []
    for c in comps:
        if fam == 'railway-bridge' and c.hex in TRACKS: strips.append(c); continue
        if fam == 'railway-bridge' and c.box is None and c.prism is None and c.hex in ('5c6166',):
            bs, left = beams(D, c)
            for q in bs: girder(D, q.box, q.col)
            if left: strips.append(Comp(left))
            continue
        if fam == 'millennium-bridge' and c.box is None and c.prism is None and c.hex == '8a8f96':        # its cables, a beam a bay: round, and let into one another
            bs, left = beams(D, c)
            for q in bs: D.rod('cable', q.col, q.box, 6)
            if left: strips.append(Comp(left))
            continue
        if c.box is None and c.prism is None: strips.append(c); continue
        PART(D, fam, c)
    for g in glows:
        if g.box is not None and g.box.h > .3 and g.box.w[0] < .9: D.lantern_frame('painted-iron', D.lampcol if hasattr(D, 'lampcol') else rgb(0x2A2E30), g.box)
    order = {id(f): i for i, f in enumerate(D.m.f)}
    rest = sorted((f for c in strips for f in c.f), key=lambda f: order[id(f)])
    STRIPS(D, fam, rest)
    if fam in ('london-bridge', 'waterloo-bridge'): civic(D, fam)
    if fam == 'millennium-bridge': D.out.f = [('ribbed',) + f[1:] if f[0] == 'steelwork' and hx(f[1][0]) in ('9fa3a7',) or f[0] == 'steelwork' and np.allclose(f[1][0], rgb(0x9FA3A7), atol=.05) and abs(unit(newell(f[2]))[1]) > .9 else f for f in D.out.f]


def civic(D, fam):
    """The two concrete bridges' own finish: a steel rail along each parapet, the joints of its stone facing, and the deck's cross beams underneath."""
    R, o = D.road, D.out; top = 1.16; wl = fam == 'waterloo-bridge'; inner = 8.4 if wl else 9.2; steel = rgb(0xC9CDD0); mid = R.pin + .17; conc = rgb(0x8E8B84); dark = rgb(0x5E5B55)
    for i, ((m0, r0), (m1, r1)) in enumerate(zip(R.S, R.S[1:])):
        u = unit(m1 - m0)
        for s in (1, -1):
            p, q = m0 + r0 * s * mid + UP * (top + .30), m1 + r1 * s * mid + UP * (top + .30); e = r0 * s
            sec = [(-.05, 0), (0, .05), (.05, 0), (0, -.05)]
            for (x0, y0), (x1, y1) in zip(sec, sec[1:] + sec[:1]): o.look('rail', steel, [p + e * x0 + UP * y0, q + r1 * s * x0 + UP * y0, q + r1 * s * x1 + UP * y1, p + e * x1 + UP * y1], e * (x0 + x1) + UP * (y0 + y1))
            for t in (.25, .75):
                b = p + (q - p) * t; o.look('bars', steel, [b - u * .035 - UP * .32, b + u * .035 - UP * .32, b + u * .035, b - u * .035], e)
            f = m0 + e * (D.hwd + .02); o.look('plain', dark, [f - u * .02 - UP * 1.25, f + u * .02 - UP * 1.25, f + u * .02 - UP * .38, f - u * .02 - UP * .38], e)
            f = m0 + e * (D.hwd - .02 + .05); o.look('plain', dark, [f - u * .02 + UP * .22, f + u * .02 + UP * .22, f + u * .02 + UP * 1.08, f - u * .02 + UP * 1.08], e)
        if i % 2: continue
        a, b = m0 - r0 * inner - UP * 1., m0 + r0 * inner - UP * 1.; h = UP * .34; w = u * .22
        for k in (1, -1): o.look('cement', [shade(conc, .8)] * 2 + [shade(conc, .55)] * 2, [a + w * k - h, b + w * k - h, b + w * k, a + w * k], u * k)
        o.look('cement', shade(conc, .75), [a - w - h, b - w - h, b + w - h, a + w - h], -UP)


def coping(D, mat, col, b, ch=.09):
    """A course of stone with its top edges weathered off (a pier's cap, a pylon's)."""
    a, c, v = b.a, b.b, b.v; ua, uc = unit(a), unit(c); r = lambda s, t, y, k: b.c + ua * s * (np.linalg.norm(a) - k) + uc * t * (np.linalg.norm(c) - k) + v * y
    q = [(1, 1), (1, -1), (-1, -1), (-1, 1)]; ch = min(ch, .3 * b.w[0], .3 * b.w[1])
    y1 = 1 - ch / np.linalg.norm(v)
    for (s, t), (s2, t2) in zip(q, q[1:] + q[:1]):
        out = ua * (s + s2) + uc * (t + t2)
        D.out.look(mat, [shade(col, .82)] * 2 + [col] * 2, [r(s, t, -1, 0), r(s2, t2, -1, 0), r(s2, t2, y1, 0), r(s, t, y1, 0)], out)
        D.out.look(mat, shade(col, 1.08), [r(s, t, y1, 0), r(s2, t2, y1, 0), r(s2, t2, 1, ch), r(s, t, 1, ch)], out + UP)
        D.out.look(mat, shade(col, .6), [r(s, t, -1, 0), r(s2, t2, -1, 0), r(s2, t2, -1, .3), r(s, t, -1, .3)], -UP)
    D.out.look(mat, col, [r(s, t, 1, ch) for s, t in q], UP)
    D.far.f += crate(mat, col, b)


def keep_flat(D, c, mat=None, far=True, k=.03):
    for f in c.f: D.out.face(mat or c.mat, [weather(q, p, k) for q, p in zip(f[1], f[2])], f[2])
    if far: D.far.f += [(mat or c.mat, f[1], f[2], None, None) for f in c.f]


def PART(D, fam, c):
    b, p, col = c.box, c.prism, c.col
    stony = c.mat in ('portland', 'granite', 'stone', 'brickwork') or c.mat.startswith('build')
    iron = 'painted-iron' if c.mat in ('plain', 'painted-iron') else c.mat
    if b is not None:
        w0, w1 = sorted(b.w); t = sorted(b.t)
        if fam == 'railway-bridge' and stony and b.up and D.road and w1 > 2 * D.road.pin + 3 and D.road.at(b.c + b.v)[1] > .5: return notch(D, c)
        if b.up and (.7 < w0 < .8 and w1 < .8 and 1.2 < b.h < 1.4 or fam == 'tower-bridge' and w1 < .6 and 1.4 < b.h < 1.6): return D.plinth(iron, col, b)
        if b.up and .8 < w0 < .9 and w1 < .9 and b.h < .2:
            r = lambda k: (w0 / 2 + k) * math.sqrt(2)
            return D.out.lathe(iron, col, b.foot, [(r(-.05), 0), (r(.02), .05), (r(.02), .12), (r(-.12), .17)], 4, ref=unit(b.a) + unit(b.b), smooth=False, cap=True)
        if b.up and .23 < w0 < .25 and .09 < b.h < .11:
            return D.out.lathe(iron, col, b.foot - UP * .06, [(.06, 0), (.25, .16)] if fam == 'westminster-bridge' else [(.06, 0), (.13, .06), (.25, .16)], 4, ref=unit(b.a) + unit(b.b), smooth=False)
        if .105 < t[0] < .115 and .5 < b.L < .65 and abs(unit(b.long)[1]) > .98: D.balusters.append((iron, col, b)); return
        if t[1] < .13 and b.L > .3:      # thin bars: rails, stays, hangers, a lamp's arms
            stay = b.L > 1.6
            if D.lite and D.road and .3 < b.L < 1.3 and abs(D.road.at(b.c)[0]) > D.hwd - .4 and D.road.at(b.c)[1] < 1.3:      # a parapet's lattice: flat bars
                o = D.road.at(b.c)[2]; u = unit(np.cross(o, b.long)) * t[1] * .55
                D.out.look(flatbar(iron), col, [b.c - b.long - u, b.c + b.long - u, b.c + b.long + u, b.c - b.long + u], o)
                return
            D.rod(iron, col, b, 4 if (t[1] < .1 and fam != 'lamp') else 5)
            if stay and (t[1] > .06 and b.L > 6): D.far.f += plank(iron, col, b)[:4]
            return
        if .15 < t[0] and t[1] < .5 and b.L > 1.2 and (fam in ('chelsea-bridge', 'albert-bridge') and abs(t[0] - t[1]) < .02) and hx(col) in ('b8322e', '9ec3e6'):
            D.rod('rail', col, b, 8); D.far.f += sorted(plank('rail', col, b), key=lambda f: abs(unit(newell(f[2]))[1]))[:2]; return D.cables.append(b)
        if c.mat == 'steelwork' and t[1] < .6:
            D.rod('steelwork', col, b, 8 if t[1] > .3 else 6); D.far.f += plank('steelwork', col, b); return
        if stony and b.h > 3 and b.up and c.mat == 'portland': return D.stone(c)
        if stony and b.h < .7 and min(b.w) > 1: return coping(D, c.mat, col, b)
        if .14 < b.h < .31 and .45 < w0 < 1 and w1 < 1.1 and c.mat == 'plain' and b.up and fam in ('waterloo-bridge', 'london-bridge', 'blackfriars-bridge') and b.h < .2:
            # A plain lamp's head: a shallow housing, rounded to its ends.
            a, e = (b.a, b.b) if np.linalg.norm(b.a) > np.linalg.norm(b.b) else (b.b, b.a)
            D.out.box('painted-iron', col, b.c - b.v * .5, a, b.v * .5, e, skip='Y')
            top = [b.c + a * s * 1 + e * q for s, q in ((1, 1), (1, -1), (-1, -1), (-1, 1))]; up = [b.c + UP * b.h * .55 + a * s * .8 + e * q * .55 for s, q in ((1, 1), (1, -1), (-1, -1), (-1, 1))]
            for i in range(4):
                j = (i + 1) % 4; D.out.look('painted-iron', shade(col, 1.12), [top[i], top[j], up[j], up[i]], top[i] + top[j] - 2 * b.c + UP * .1)
            D.out.look('painted-iron', shade(col, 1.12), up, UP); D.far.f += crate('painted-iron', col, b); return
        if hx(col) in ('4a4a52',) and fam == 'chelsea-bridge' and b.h > 1.5: return D.lattice(c)
        if hx(col) == 'd9b24c' and .9 < b.h < 1.1: return D.shield(c)
        if hx(col) == 'b0283a' and b.h < .35: return
        m = iron if not (hx(col) in ('3a2a22', '24221e')) else 'plain'
        if D.arch and iron == 'painted-iron' and .45 < t[0] and t[1] < .55 and b.L > 2:      # an inner arch rib: its sides and its underside
            D.ribs.append((col, b)); return
        if D.lite and iron == 'painted-iron' and b.up and b.h > .5 and w1 < 1:
            for x, y in ((b.a, b.b), (b.b, b.a)):
                for k in (1, -1): D.out.look(m, [shade(col, .85)] * 2 + [col] * 2, [b.c + x * k - y - b.v, b.c + x * k + y - b.v, b.c + x * k + y + b.v, b.c + x * k - y + b.v], x * k)
            return
        keep_flat(D, c, m, far=max(b.L, b.h) > .9)
        return
    if p is not None:
        if p.n == 4 and p.h < .5 and p.r1 < .06 and p.r0 < .5: D.lampcol = getattr(D, 'lampcol', None) or (shade(col, .9) if sum(col) < 1.5 else rgb(0x4A4A50)); return D.lantern_cap(iron, col, p)
        if p.h > 3 and p.r0 < .32 and not stony: return D.column(iron, col, p)
        if .15 < p.h < .35 and p.r0 < .4 and p.n >= 8: return D.collar('gilt' if hx(col) == 'd8b04a' else iron, col, p)
        if c.mat == 'portland' and p.h > 1.2 and p.n in (4, 12) and p.r0 > 1.2 and fam != 'albert-bridge': return D.stone(c)
        gilt = hx(col) in ('d8b04a', 'e2bc50', 'eac353', 'e8c860', 'd9b24c')
        mat = 'gilt' if gilt else iron
        if p.r1 < .15 and p.r0 < .25 and p.h > .4:       # a finial: a knop and a spike
            r = max(p.r0, .07); D.out.lathe(mat, col, p.foot, [(r * .5, 0), (r * 1.25, p.h * .18), (r * .5, p.h * .36), (r * .75, p.h * .5), (0, p.h)], 6, ref=p.ref); return
        if p.n >= 8 and p.h > 5 and p.r0 > 1:             # iron cylinders, tide-stained, their plates' joints bolted round
            n = (12 if D.lite else 16) if not stony else p.n; r = p.r0; prof = [(r, 0)]; cs = [None]; y = 0
            joints = [y for y in np.arange(3.0, p.h - .6, 6.0)]
            base = p.foot[1]
            dirty = lambda y: (mix(shade(col, .45), (.16, .2, .12), .4) if base + y < D.wl + .3 else shade(col, .68) if base + y < D.wl + 1.4 else shade(col, .9) if base + y < D.wl + 2.5 else col)
            ys = sorted(set([0] + [x for x in (D.wl + .25 - base, D.wl + 1.35 - base, D.wl + 2.4 - base) if .1 < x < p.h - .1] + [p.h])); r_at = lambda y: p.r0 + (p.r1 - p.r0) * y / p.h
            bands = fam == 'albert-bridge' and hx(col) == 'e6a9b9'
            D.out.lathe(iron, col, p.foot, [(r_at(y), y) for y in ys], n if not bands else 8, ref=p.ref, cols=[dirty(y) for y in ys], smooth=not bands)
            for y in joints:
                if bands or D.lite: break
                D.out.lathe(iron, dirty(y), p.foot + UP * y, [(r_at(y), -.12), (r_at(y) + .07, -.08), (r_at(y) + .07, .08), (r_at(y), .12)], n, ref=p.ref)
            D.far.lathe(iron, col, p.foot, [(p.r0, 0), (p.r1, p.h)], 6, ref=p.ref, smooth=False); return
        if p.n >= 6 and not stony or c.mat == 'portland' and p.n >= 8:
            m = 'granite' if c.mat == 'portland' and not gilt else mat
            prof = [(p.r0, 0), (p.r1, p.h)]
            if p.h < 2.2 and p.r0 > .8 and p.r1 > .5 * p.r0: prof = [(p.r0 * .96, 0), (p.r0, .06), (p.r0 * .9 + p.r1 * .1, p.h * .5), (p.r1, p.h - .05), (p.r1 * .96, p.h)]
            D.out.lathe(m, col, p.foot, prof, p.n if p.n > 8 else (8 if p.r0 > 1 else 8), ref=p.ref, smooth=not (fam == 'albert-bridge' and p.r0 > 1), cap=p.r1 > .05)
            D.far.lathe(m, col, p.foot, [(p.r0, 0), (p.r1, p.h)], 6, ref=p.ref, smooth=False, cap=p.r1 > .5); return
    keep_flat(D, c, iron, far=(c.P.max(0) - c.P.min(0)).max() > 1.2)


def lattice(D, c):
    """A tower leg's panel: a dark recess with riveted lacing over it (in place of a flat dark plate)."""
    b = c.box; a, n = (b.a, b.b) if np.linalg.norm(b.a) > np.linalg.norm(b.b) else (b.b, b.a)
    mid = D.mid; n = n if np.dot(n, b.c - D.near_leg(b.c)) > 0 else -n
    un, ua = unit(n), unit(a); w, h = np.linalg.norm(a), b.h / 2; f = b.c + n; cream = rgb(0xE9E4DA)
    D.out.look('plain', shade(c.col, .55), [f - a - b.v, f + a - b.v, f + a + b.v, f - a + b.v], n)
    # the lacing: two crossed flats and a frame, standing on the plate
    def flat(p, q, t, up=.03):
        d = unit(q - p); s = np.cross(un, d) * t; D.out.look('painted-iron', cream, [p - s + un * up, q - s + un * up, q + s + un * up, p + s + un * up], n)
    lo = -b.v; mids = [(-1, 0), (0, 1)]
    for y0, y1 in mids:
        flat(f - a + b.v * y0, f + a + b.v * y1, .055, .03); flat(f + a + b.v * y0, f - a + b.v * y1, .055, .045)
    flat(f - a * .97 - b.v, f - a * .97 + b.v, .06, .06); flat(f + a * .97 - b.v, f + a * .97 + b.v, .06, .06)
    D.far.f += [('plain', [c.col] * 4, [f - a - b.v, f + a - b.v, f + a + b.v, f - a + b.v][::1 if np.dot(newell([f - a - b.v, f + a - b.v, f + a + b.v]), n) > 0 else -1], None, None)]


def shield(D, c):
    """A pier's coat of arms: a heater shield standing off its pilaster, quartered in red and gilt under a small crown."""
    b = c.box; a, n = (b.a, b.b) if np.linalg.norm(b.a) > np.linalg.norm(b.b) else (b.b, b.a); n = unit(n)
    n = n if np.dot(n, b.c - D.mid_at(b.c)) > 0 else -n; f = b.c + n * .02; h = b.v; g = c.col
    pts = [(-1, 1), (1, 1), (1, 0), (.8, -.45), (.45, -.8), (0, -1.05), (-.45, -.8), (-.8, -.45), (-1, 0)]
    rim = [f + a * x * 1.05 + h * y * 1.05 for x, y in pts]; face = [f + a * x * .9 + h * y * .9 + n * .09 for x, y in pts]; back = [q - n * .14 for q in rim]
    for i in range(len(pts)):
        j = (i + 1) % len(pts); d = (rim[i] + rim[j]) / 2 - f
        D.out.look('gilt', shade(g, .7), [back[i], back[j], rim[j], rim[i]], d); D.out.look('gilt', shade(g, 1.1), [rim[i], rim[j], face[j], face[i]], n + unit(d) * .4)
    red = rgb(0xA02A36)
    for i in range(len(pts)):
        j = (i + 1) % len(pts); m = (face[i] + face[j]) / 2 - f; q = (np.dot(m, a) > 0) != (np.dot(m, h) > 0)
        D.out.look('gilt', red if q else shade(g, .95), [f + n * .09, face[i], face[j]], n)
    D.far.f += crate('plain', g, b)


Dresser.lattice, Dresser.shield = lattice, shield


# MARK: the long faces

ROLE = {'45474d': 'tarmac', 'a9a59e': 'paving', 'c8c4ba': 'granite', '383e3c': 'under', '404745': 'under', '3e4442': 'under', '3e4a44': 'under', '5c5a58': 'gravel', '4a4a50': 'under', '8e8c86': 'tarmac',
        '6e665c': 'gravel', '585249': 'gravel', '5a4e44': 'sleepers', '9c9a96': 'steel', '635c53': 'gravel', '7b7a77': 'steel'}


class Road:
    """The bake's own stations along the road, from its footways (or its track bed): the middle, right and height at each."""
    def __init__(R, pans, ax):
        R.S = []; pts = []
        pv = [p for p in pans if hx(p[1]) in ('a9a59e',)]; bed = [p for p in pans if hx(p[1]) in ('5c5a58', '8e8c86')]
        if pv:
            sides = {}
            for _, _, a, b, c, d in pv:
                if abs(np.dot(unit(b - a), ax)) < .7: continue
                r = unit((c - a) * V(1, 0, 1)); s = 1 if np.dot(r, np.cross(ax, UP)) > 0 else -1
                if np.linalg.norm((c - a)[[0, 2]]) < 1: continue
                for i, o in ((a, c), (b, d)): sides.setdefault(s, {})[tuple(np.round(i, 2))] = (i, o)
            L = sorted(sides.get(1, {}).values(), key=lambda q: np.dot(q[0], ax)); K = sorted(sides.get(-1, {}).values(), key=lambda q: np.dot(q[0], ax))
            R.dy = None
            for (i, o) in L:
                j = min(K, key=lambda q: np.linalg.norm(q[0] - i - (i - o) * 0)) if K else None
                if j is None: continue
                mid = (i + j[0]) / 2; r = unit((i - j[0]) * V(1, 0, 1)); pts.append((mid, r))
            R.kerb = np.median([np.linalg.norm((q[0] - min(K, key=lambda k: np.linalg.norm(k[0] - q[0]))[0])[[0, 2]]) / 2 for q in L]); R.pin = np.median([np.linalg.norm((q[0] - q[1])[[0, 2]]) for q in L]) + R.kerb
            R.lift = .15
        elif bed:
            seen = {}
            for _, _, a, b, c, d in bed:
                if abs(np.dot(unit(b - a), ax)) > .7: a, b, c, d = a, c, b, d
                for u, w in ((a, b), (c, d)): seen[tuple(np.round((u + w) / 2, 2))] = ((u + w) / 2, unit((w - u) * V(1, 0, 1)) * (1 if np.dot(w - u, np.cross(ax, UP)) > 0 else -1), np.linalg.norm(w - u) / 2)
            pts = [(m, r) for m, r, h in seen.values()]; R.kerb = R.pin = np.median([h for m, r, h in seen.values()]); R.lift = .05
        pts.sort(key=lambda q: np.dot(q[0], ax)); out = []
        for q in pts:
            if not out or np.linalg.norm(q[0] - out[-1][0]) > .3: out.append(q)
        R.S = [(m - UP * R.lift, r) for m, r in out]; R.A = np.array([m for m, r in R.S]) if R.S else None

    def at(R, p):
        """(out from the middle, up from the road) of a point, and the station's right."""
        i = int(np.argmin(((R.A - p)[:, [0, 2]] ** 2).sum(1))); best = None
        for j in (i - 1, i):
            if j < 0 or j + 1 >= len(R.S): continue
            (m0, r0), (m1, r1) = R.S[j], R.S[j + 1]; d = (m1 - m0) * V(1, 0, 1); t = np.dot((p - m0) * V(1, 0, 1), d) / np.dot(d, d)
            m = m0 + (m1 - m0) * t; r = unit(r0 + (r1 - r0) * min(max(t, 0), 1)); e = max(0, -t, t - 1)
            if best is None or e < best[0]: best = (e, np.dot((p - m), r), p[1] - m[1], r)
        return best[1:]


SAG = .3          # how far a far version's edge may cut a curve's corner, in metres


def merge_far(D, items, every):
    """The bake's strips again for the far version, `every` panels in one."""
    runs = {}
    for mat, col, a, b, c, d in items:
        if np.linalg.norm(newell([a, b, d, c])) / max(np.linalg.norm(b - a), np.linalg.norm(c - a), 1e-6) < .62: continue       # narrower than a hand's span: a moulding
        k = lambda p: tuple(np.round(p, 2)); runs.setdefault((mat, hx(col)), {})[(k(a), k(c))] = (mat, col, a, b, c, d)
    for g in runs.values():
        k = lambda p: tuple(np.round(p, 2)); ends = {(k(q[3]), k(q[5])) for q in g.values()}
        starts = [q for s, q in g.items() if s not in ends]; used = set()
        for q in starts + list(g.values()):
            while q is not None and id(q) not in used:
                first = q; n = 0; last = q; mid = []
                off = lambda p, a, b: np.linalg.norm(np.cross(p - a, b - a)) / max(np.linalg.norm(b - a), 1e-9)
                while q is not None and id(q) not in used and n < every:
                    if any(off(u, first[2], q[3]) > SAG or off(v, first[4], q[5]) > SAG for u, v in mid): break         # an arch keeps its curve
                    if n and np.dot(unit(newell([first[2], first[3], first[5], first[4]])), unit(newell([q[2], q[3], q[5], q[4]]))) < .97 - .02 * (every < 5): break
                    used.add(id(q)); last = q; n += 1; mid.append((q[3], q[5])); q = g.get((k(q[3]), k(q[5])))
                D.far.face(first[0], first[1], [first[2], last[3], last[5], first[4]])


def lateral(D, mat, a, b, c, d, cuts, cols):
    """A flat strip a-b (one edge) to c-d split across at the shares `cuts`, each line its own colour."""
    L = lambda t: (a + (c - a) * t, b + (d - b) * t)
    want = UP
    for t0, t1, c0, c1 in zip(cuts, cuts[1:], cols, cols[1:]):
        (p, q), (r, s) = L(t0), L(t1)
        D.out.look(mat, [c0, c0, c1, c1], [p, q, s, r], want)


def disc(D, c):
    """A roundel cast on the ironwork: a rim, a dished field and a boss."""
    P = c.P; m = (P.max(0) + P.min(0)) / 2; r = np.linalg.norm(P - m, axis=1).max(); n = unit(newell(c.f[0][2]))
    if D.road and np.dot(n, D.road.at(m)[2]) * D.road.at(m)[0] < 0: n = -n
    big = r > .5; k = c.col; prof = [(r, -.02), (r, .05), (r * .8, .05), (r * .7, .012)] + ([(r * .34, .012), (r * .26, .05)] if big else []) + [(0, .012 if not big else .07)]
    cs = [shade(k, x) for x in (.7, 1.05, 1.0, .62)] + ([shade(k, .7), k] if big else []) + [shade(k, .85 if not big else 1.08)]
    if D.lite: i = (1, 3, len(prof) - 1); prof, cs = [prof[q] for q in i], [cs[q] for q in i]
    D.out.lathe('gilt' if k[0] > k[2] * 1.5 else 'painted-iron', k, m, prof, 8 if D.lite else 14 if big else 10, axis=n, ref=UP, cols=cs)
    D.far.f += [(c.mat, f[1], f[2], None, None) for f in c.f[::1]] if len(c.f) < 5 else []


def track(D, items):
    """The railway, bedded: ballast from parapet to parapet and each track's sleepers and rails on it. The bake lays every track at its own
    surveyed height over a deck at the mean of them, metres over it or under it; here each keeps its line and takes the deck's height, and within
    `EASE` of the bridge's ends climbs by up to two metres to meet the viaduct that carries it on."""
    R, o = D.road, D.out; stone = rgb(0x7A7268); EASE, TOP = 26., .32; pin = R.pin; ends = [np.dot(q, D.ax) for q in (R.A[0], R.A[-1])]
    sec = [(-pin, .05), (-pin + .7, TOP), (0, TOP + .03), (pin - .7, TOP), (pin, .05)]; tone = (.72, .95, 1, .95, .72)
    for (m0, r0), (m1, r1) in zip(R.S, R.S[1:]):
        for (x0, y0), (x1, y1), k0, k1 in zip(sec, sec[1:], tone, tone[1:]):
            P = [m0 + r0 * x0 + UP * y0, m1 + r1 * x0 + UP * y0, m1 + r1 * x1 + UP * y1, m0 + r0 * x1 + UP * y1]
            o.look('gravel', [shade(stone, k) for k in (k0, k0, k1, k1)], P, UP)
    plain = [f for f in o.f if f[0] == 'gravel']          # from afar the ballast alone, in the colour it has with its tracks
    runs = []
    for _, col, a, b, c, d in items:
        if hx(col) != '6e665c': continue
        a, b = (a + c) / 2, (b + d) / 2
        run = next((r for r in runs if np.linalg.norm(r[-1] - a) < .5), None)
        if run is None: runs.append([a, b])
        else: run.append(b)
    runs.sort(key=lambda r: -np.linalg.norm(r[-1] - r[0])); laid = []
    def bed(p):
        """The point on the deck's ballast, how far the track has climbed over it there, and across."""
        w, y, r = R.at(p); t = np.dot(p, D.ax); g = min(t - ends[0], ends[1] - t); w = max(-pin + 2, min(pin - 2, w))
        base = p[1] - y; q = V(p[0], base + TOP + .03, p[2]); up = y - .35; return q, (up * (1 - max(0, g) / EASE) if g < EASE and .05 < up < 2.3 else 0.)
    for run in runs:
        L = [np.linalg.norm(b - a) for a, b in zip(run, run[1:])]; pts = [run[0]]          # stations no further apart than the deck's own
        for a, b, l in zip(run, run[1:], L):
            n = max(1, int(math.ceil(l / 8))); pts += [a + (b - a) * (i + 1) / n for i in range(n)]
        B = [bed(p) for p in pts]; Q = [q + UP * u for q, u in B]; n = len(Q)
        W = [unit(np.cross(unit((Q[min(i + 1, n - 1)] - Q[max(i - 1, 0)]) * V(1, 0, 1)), UP)) for i in range(n)]
        laid.append(run)
        for i in range(n - 1):
            a, b, wa, wb = Q[i], Q[i + 1], W[i], W[i + 1]
            if wa @ wb < 0: continue          # a stub doubling back on itself, over a track that's there already
            if B[i][1] + B[i + 1][1] > .02:        # its own bank of ballast up to the viaduct
                o.look('gravel', stone, [a - wa * 1.55, b - wb * 1.55, b + wb * 1.55, a + wa * 1.55], UP)
                for s in (1, -1): o.look('gravel', shade(stone, .8), [a + wa * 1.55 * s, b + wb * 1.55 * s, b + wb * (1.55 + B[i + 1][1]) * s - UP * B[i + 1][1], a + wa * (1.55 + B[i][1]) * s - UP * B[i][1]], wa * s + UP)
            up = UP * (.15 + .035 * (len(laid) % 4)); u, v = unit((b - a) * V(1, 0, 1)), unit(D.ax * V(1, 0, 1)); t = math.degrees(math.atan2(u[2] * v[0] - u[0] * v[2], u @ v)); t = (t + 90) % 180 - 90
            turn = TURNS[max(-16, min(16, 4 * round(t / 4)))]
            o.look(turn, (1, 1, 1), [a - wa * 1.3 + up, b - wb * 1.3 + up, b + wb * 1.3 + up, a + wa * 1.3 + up], UP)          # the sleepers in their own bed, standing out of the ballast
            for s in (1, -1): o.look('gravel', [shade(stone, .7)] * 2 + [shade(stone, 1.02)] * 2, [a + wa * 1.72 * s - UP * .03, b + wb * 1.72 * s - UP * .03, b + wb * 1.3 * s + up, a + wa * 1.3 * s + up], wa * s + UP)
            for s in (.7175, -.7175):
                x0, x1 = a + wa * s + up, b + wb * s + up; rust = rgb(0x5E4636)          # rusty sides on a foot, and the worn top
                o.look('bars', rust, [x0, x1, x1 + UP * .15, x0 + UP * .15], wa); o.look('bars', shade(rust, .85), [x0 - wa * .075 + UP * .015, x1 - wb * .075 + UP * .015, x1 + wb * .075 + UP * .015, x0 + wa * .075 + UP * .015], UP)
                o.look('rail', rgb(0x9C9B97), [x0 - wa * .034 + UP * .152, x1 - wb * .034 + UP * .152, x1 + wb * .034 + UP * .152, x0 + wa * .034 + UP * .152], UP)
    D.far.f += plain


def notch(D, c):
    """A railway pier's tower, whose head the bake carries clean across the tracks: under the deck as it was, over it only a turret each side."""
    b = c.box; a, e = (b.a, b.b) if np.linalg.norm(b.a) > np.linalg.norm(b.b) else (b.b, b.a); wide = np.linalg.norm(a); u = unit(a); w, y, r = D.road.at(b.c); deck = b.c[1] - y
    lo, hi = b.c[1] - b.h / 2, b.c[1] + b.h / 2; inner = D.road.pin + .4; M = b.c - UP * b.c[1]
    if lo < deck - 1:
        d = Comp.__new__(Comp); d.col = c.col; m = Mesh(); m.box(c.mat, c.col, M + UP * (lo + deck) / 2, a, UP * (deck - lo) / 2, e); d.f = m.f; D.stone(d, c.mat); lo = deck
    for s in (1, -1):
        x = Mesh(); q = M + u * s * (inner + wide) / 2 + UP * (lo + hi) / 2; x.box(c.mat, c.col, q, u * (wide - inner) / 2, UP * (hi - lo) / 2, e); t = Comp(x.f)
        if c.mat == 'brickwork': keep_flat(D, t, c.mat)
        else: coping(D, c.mat, c.col, t.box, .14)


def ribs(D, pans):
    """The arch's inner ribs, run unbroken along its soffit: the bake's are straight boxes that sink into it and come out again."""
    if not D.ribs or not D.road: return
    at = sorted(x for x in (D.road.at(b.c)[0] for _, b in D.ribs) if abs(x) < D.hwd - .3); rows = []
    for x in at:
        if rows and x - rows[-1][-1] < .6: rows[-1].append(x)
        else: rows.append([x])
    rows = [sum(r) / len(r) for r in rows if len(r) > 5]; col = D.ribs[0][0]; n = 0
    if len(rows) > 6: rows = [rows[round(i * (len(rows) - 1) / 5)] for i in range(6)]
    S = []
    for _, c0, a, b, c, d in pans:
        if hx(c0) not in ('3e4442', '383e3c', '404745', '3e4a44'): continue
        (oa, ya, _), (oc, yc, _) = D.road.at(a), D.road.at(c)
        if abs(oa - oc) < 2: b, c = c, b; (oc, yc, _) = D.road.at(c)
        if abs(oa - oc) < D.hwd or ya > -1.45 and D.road.at(b)[1] > -1.45: continue
        if np.dot(b - a, D.ax) < 0: a, b, c, d = b, a, d, c
        S.append((oa, oc, a, b, c, d))
    S.sort(key=lambda q: np.dot(q[2], D.ax)); n = len(S); i = 0
    while i < n:            # two of the soffit's steps at a time, where it runs on
        oa, oc, a, b, c, d = S[i]; i += 1
        if i < n and np.linalg.norm(S[i][2] - b) < .05 and np.dot(unit(b - a), unit(S[i][3] - S[i][2])) > .96: _, _, _, b, _, d = S[i]; i += 1
        r = unit((c - a) * V(1, 0, 1)); u = unit(b - a); dn = np.cross(u, r); dn = dn if dn[1] < 0 else -dn
        for x in rows:
            t = (x - oa) / (oc - oa); p, q = a + (c - a) * t, b + (d - b) * t; w = r * .17; h = dn * .42; k = dn * -.25
            D.out.look('bars', shade(col, .85), [p + h, q + h, q + k, p + k], r); D.out.look('painted-iron', shade(col, .75), [p - w + h, q - w + h, q + w + h, p + w + h], dn)
    if not n:
        for col, b in D.ribs: D.out.box('painted-iron', col, b.c, b.long, b.v, b.a if abs(np.dot(b.a, b.long)) < 1e-3 * b.L else b.b, skip='xXY', foot=.75)


def beams(D, c):
    """A run of the bake's beams that touch (a lattice girder), taken apart into the beams."""
    F = sorted(c.f, key=lambda f: D.order[id(f)]); out, rest, i = [], [], 0
    while i < len(F):
        for n in (12, 11, 10, 9, 8, 6):
            g = F[i:i + n]
            if len(g) < n or len({f[1][0] for f in g}) > 1: continue
            P = corners(g)
            if len(P) != 8: continue
            q = Comp(g)
            if q.box is not None: out.append(q); i += n; break
        else: rest.append(F[i]); i += 1
    return out, rest


def girder(D, b, col):
    """One beam of a lattice girder: a flat bar for its lacing, a tee for its posts, four plates for its chords."""
    o = D.road.at(b.c)[2]; w = max(b.t) / 2; u = unit(np.cross(o, b.long)) * w; e = b.long; f = lambda p, q: D.out.look('bars', col, [b.c - e - p, b.c + e - p, b.c + e + p, b.c - e + p], q)
    if w < .08: return f(u, o)
    if w < .12: f(u, o); return f(o * w, u)
    s = [x for x in b.s]
    for x, y in ((s[0], s[1]), (s[1], s[0])):
        for k in (1, -1): D.out.look('painted-iron', col if (x * k)[1] > -.05 else shade(col, .6), [b.c - e - y + x * k, b.c + e - y + x * k, b.c + e + y + x * k, b.c - e + y + x * k], x * k)


def STRIPS(D, fam, faces):
    road = D.road; discs = [c for c in map(Comp, components(faces)) if len(c.f) >= 5 and is_disc(c)]; skip = set()
    for c in discs: disc(D, c); skip |= {id(f) for f in c.f}
    pans, rest = panels([f for f in faces if id(f) not in skip])
    if re.match('london-bridge|waterloo|chelsea-bridge-deck|tower-bridge-deck', D.name):      # the slab under the road, which the bake drew from above alone: its soffit
        for _, col, a, b, c, d in pans:
            if hx(col) == '383e3c' and abs(unit(newell([a, b, d, c]))[1]) > .9: D.out.look('cement', rgb(0x77746E), [a - UP * .01, b - UP * .01, d - UP * .01, c - UP * .01], -UP)
    if re.match('blackfriars|battersea|westminster|southwark|lambeth|vauxhall', D.name):          # the bake's piers stand proud of the plates behind the spandrels with nothing between: a return at each side
        for _, col, a, b, c, d in pans:
            Y = [q[1] for q in (a, b, c, d)]
            if role(D, col, _, [a, b, d, c]) not in ('painted-iron', 'iron') or np.ptp(Y) < 3 or not 2 < np.ptp([np.dot(q, D.ax) for q in (a, b, c, d)]) < 9 or abs(abs(D.road.at(a)[0]) - D.hwd) > .12 or abs(unit(newell([a, b, d, c]))[1]) > .2: continue
            t = sorted((a, b, c, d), key=lambda q: np.dot(q, D.ax)); s = np.sign(D.road.at(a)[0]); f = V(1, 0, 1); inn = unit(np.cross(D.ax, UP)); inn = inn if (D.road.at(a + inn)[0] - D.road.at(a)[0]) * s < 0 else -inn
            if abs(min(t[0][1], t[1][1]) - min(t[2][1], t[3][1])) > .3: continue          # a plate over the arch, not a pier
            for q, e in ((t[0], -1), (t[3], 1)): D.out.look('painted-iron', shade(col, .7), [q * f + UP * min(Y), q * f + inn * .7 + UP * min(Y), q * f + inn * .7 + UP * max(Y), q * f + UP * max(Y)], D.ax * e)
    if fam == 'railway-bridge':
        tr = [p for p in pans if hx(p[1]) in ('6e665c', '585249', '635c53', '5a4e44', '9c9a96', '5e5c5a', '7b7a77', '5c5a58')]; ids = set(map(id, tr)); track(D, [p for p in tr if hx(p[1]) != '5c5a58']); pans = [p for p in pans if id(p) not in ids]
    ribs(D, pans)
    for f in rest:
        c = Comp([f]); m = role(D, c.col, f[0], f[2]); D.out.face(m, [weather(q, p, .03) for q, p in zip(f[1], f[2])], f[2])
        if np.linalg.norm(newell(f[2])) > .8: D.far.f.append((m, f[1], f[2], None, None))
    if not road:
        for mat, col, a, b, c, d in pans: D.out.face(role(D, col, mat, [a, b, d, c]), [weather(col, p, .03) for p in (a, b, d, c)], [a, b, d, c])
        return merge_far(D, [(role(D, p[1], p[0], [p[2], p[3], p[5], p[4]]),) + p[1:] for p in pans], 3)
    far = []; low = {}; D.railtops = sorted({round(float(road.at(p[2])[1]), 1) for p in pans if .5 < road.at(p[2])[1] < 1.4 and abs(p[2][1] - p[4][1]) < .02})
    key = lambda p: tuple(np.round(p, 2)); tops = {(key(p[4]), key(p[5])) for p in pans}
    for q in pans:
        mat, col, a, b, c, d = q; h = hx(col); (oa, ya, r), (oc, yc, _) = road.at(a), road.at(c); s = 1 if oa + oc > 0 else -1; oa, oc = oa * s, oc * s; o = r * s
        L = np.linalg.norm(b - a); flat = abs(ya - yc) < .1; edge = abs(oa - oc) < .02 and abs(oa - D.hwd) < .02
        m = role(D, col, mat, [a, b, d, c])
        if h == '45474d' and flat:
            ob = road.at(b)[0] * s
            if abs(oa - oc) < .3 and abs(oa - ob) > 1: a, b, c, d = a, c, b, d; oc = ob      # the bake laid this one across
            if abs(oa + oc) < .3 and road.kerb:   # the whole road, kerb to kerb
                dk, wear, mid = shade(col, .8), shade(col, 1.1), shade(col, .97)
                if abs(np.dot(unit(c - a), r)) < .7: a, b, c, d = a, c, b, d
                lateral(D, 'tarmac', a, b, c, d, (0, .08, .28, .5, .72, .92, 1), [dk, mid, wear, shade(col, .85), wear, mid, dk])
                w = .06 / road.kerb / 2; t0, t1 = .2, .7; p = lambda t, u: (a + (c - a) * u) + ((b + (d - b) * u) - (a + (c - a) * u)) * t + UP * .02
                D.out.look('plain', rgb(0xD5D3CB), [p(t0, .5 - w), p(t1, .5 - w), p(t1, .5 + w), p(t0, .5 + w)], UP)
            else: lateral(D, 'tarmac', a, b, c, d, (0, .5, 1), [shade(col, .95), shade(col, 1.05), shade(col, .82)])
            far.append(('tarmac', col, a, b, c, d)); continue
        if h == 'a9a59e' and flat:
            w = abs(oc - oa); k = min(.32, w * .3) / w
            if oa > oc: a, b, c, d = c, d, a, b
            g = rgb(0xBDB9AF); lateral(D, 'granite', a, b, c, d, (0, k), [shade(g, 1.05), shade(g, .92)])
            lateral(D, 'paving', a, b, c, d, (k, (1 + k) / 2, 1), [shade(col, .95), shade(col, 1.06), shade(col, .8)]); far.append(('paving', col, a, b, c, d)); continue
        if edge and abs(yc + .3) < .06 and yc - ya > .4 and D.arch:      # the fascia: a web between flanges, stiffened
            lo = a, b; D.out.look(m, [shade(col, .72)] * 2 + [shade(col, .96)] * 2, [a, b, d, c], o)
            if col_is_iron(mat):
                flange(D, col, a, b, o, .16, .07)
                n = 2 if L > 3 else 1
                for i in range(n):
                    p, q2 = a + (b - a) * i / n + UP * .14, c + (d - c) * i / n; u = unit(b - a) * .06
                    D.out.look('painted-iron', [shade(col, .8)] * 2 + [col] * 2, [p - u + o * .05, p + u + o * .05, q2 + u + o * .05, q2 - u + o * .05], o)
                    if D.lite: continue
                    D.out.look('painted-iron', shade(col, .75), [p - u, p - u + o * .05, q2 - u + o * .05, q2 - u], -u); D.out.look('painted-iron', shade(col, .75), [p + u, p + u + o * .05, q2 + u + o * .05, q2 + u], u)
            far.append((m, col, a, b, c, d)); continue
        if D.arch and abs(oa - D.hwd - .14) < .03 and abs(oc - oa) < .02 and yc - ya > .4:   # the cornice: a bed mould, a corona and a nosing
            S = [(a - o * .14 - UP * ya, o), (b - o * .14 - UP * ya, o)]; T = shade(col, 1.0)
            sec = [(0, -.36), (.06, -.2), (.14, -.13), (.14, .16), (0, .2)]
            for (x0, y0), (x1, y1), k in zip(sec, sec[1:], (.7, .6, 1, 1.05)):
                P = [a + o * (x0 - .14) + UP * (y0 - ya), b + o * (x0 - .14) + UP * (y0 - ya), b + o * (x1 - .14) + UP * (y1 - ya), a + o * (x1 - .14) + UP * (y1 - ya)]
                D.out.look(m, shade(T, k), P, o * (y1 - y0) - UP * (x1 - x0))
            far.append((m, col, a, b, c, d)); continue
        if D.arch and abs(max(oa, oc) - D.hwd - .14) < .03 and flat and abs(oa - oc) > .1: continue      # its top and its underside, drawn with it
        if D.arch and abs(yc - 1.16) < .03 and abs(ya - 1.1) < .03:       # the solid parapet's coping, given its thickness
            if oa > oc: a, b, c, d = c, d, a, b
            u = UP * (.1); i0, i1, e0, e1 = a, b, c, d; lp = o * .04
            D.out.look(m, shade(col, 1.05), [i0 + lp, i1 + lp, e1 - lp, e0 - lp], UP); D.out.look(m, shade(col, .85), [i0 - u, i1 - u, i1 - UP * .03, i0 - UP * .03], -o); D.out.look(m, shade(col, .9), [e0 - u, e1 - u, e1 - UP * .03, e0 - UP * .03], o)
            D.out.look(m, col, [i0 - UP * .03, i1 - UP * .03, i1 + lp, i0 + lp], UP - o); D.out.look(m, col, [e0 - UP * .03, e1 - UP * .03, e1 - lp, e0 - lp], UP + o)
            far.append((m, col, a, b, c, d)); continue
        if D.arch and abs(yc - 1.1) < .03 and yc - ya > .8 and abs(oa - oc) < .02:       # a solid parapet's faces: a skirting, and a pilaster strip every other metre
            out = o if oa > D.hwd - .1 else -o; k = [shade(col, .72)] * 2 + [shade(col, .98)] * 2
            D.out.look(m, k, [a, b, d, c], out); n = max(1, int(round(L / (4 if D.lite else 2))))
            for i in range(n):
                p, q2 = a + (b - a) * i / n, c + (d - c) * i / n; u = unit(b - a) * .13; e = out * .035
                D.out.look(m, k, [p - u + e, p + u + e, q2 + u + e, q2 - u + e], out)
                if D.lite: continue
                D.out.look(m, shade(col, .8), [p - u, p - u + e, q2 - u + e, q2 - u], -u); D.out.look(m, shade(col, .8), [p + u, p + u + e, q2 + u + e, q2 + u], u)
            far.append((m, col, a, b, c, d)); continue
        if edge and D.arch and col_is_iron(mat) and (key(a), key(b)) not in tops and ya < -.5:        # an arch rib: its lower flange, and an upper one
            D.out.look(m, [shade(col, .8)] * 2 + [shade(col, .98)] * 2, [a, b, d, c], o); flange(D, col, a, b, o, .16, .09); flange(D, shade(col, .95), c - UP * .1, d - UP * .1, o, .1, .05)
            far.append((m, col, a, b, c, d)); continue
        if flat and .5 < ya < 1.3 and abs(oa - oc) < .3 and abs(oa) > D.hwd - .8 and abs(np.dot(unit(newell([a, b, d, c])), UP)) > .9 and any(abs(y - ya - .15) < .14 for y in D.railtops): continue        # a rail's underside
        P = [a, b, d, c]; k = [col] * 4
        if not D.arch and col_is_iron(mat) and yc - ya > .9 and sum(col) > .9:       # a stiffening girder: seen from both sides, flanged, a stiffener every metre
            for e in (o, -o):
                D.out.look('painted-iron', [shade(col, .78)] * 2 + [shade(col, .98)] * 2, [q3 + e * .01 for q3 in P], e); flange(D, col, a + e * .01, b + e * .01, e, .16, .1)
                n = max(1, int(round(L / (1.35 if yc - ya > 1.5 else 2.2))))
                for i in range(n):
                    p, q2 = a + (b - a) * (i + .5) / n + UP * .16, c + (d - c) * (i + .5) / n; u = unit(b - a) * .05
                    D.out.look('painted-iron', shade(col, .96), [p - u + e * .09, p + u + e * .09, q2 + u + e * .09, q2 - u + e * .09], e)
                    D.out.look('painted-iron', shade(col, .74), [p - u, p - u + e * .09, q2 - u + e * .09, q2 - u], -u); D.out.look('painted-iron', shade(col, .74), [p + u, p + u + e * .09, q2 + u + e * .09, q2 + u], u)
            far.append((m, col, a, b, c, d)); continue
        if not flat and yc < 0 and ya < yc: k = [shade(col, .82)] * 2 + [col] * 2
        D.out.face(m, [weather(x, p, .05) for x, p in zip(k, P)], P); far.append((m, col, a, b, c, d))
    # The balusters: turned, and a slim one between each two.
    B = D.balusters
    for mat, col, b in B: D.baluster(mat, col, b)
    grid = {}
    for mat, col, b in B: grid.setdefault(1 if road.at(b.c)[0] > 0 else -1, []).append((mat, col, b))
    for side in grid.values():
        side.sort(key=lambda q: np.dot(q[2].c, D.ax))
        for (mat, col, b), (_, _, e) in zip(side, side[1:]):
            g = np.linalg.norm(e.c - b.c)
            if g > 1.6: continue
            stone = mat == 'portland'; n = 1 if D.tight else 2
            for i in range(1, n + 1):
                t = i / (n + 1); p = b.c + (e.c - b.c) * t - b.long
                if D.lite:
                    q, v = road.at(p)[2], unit(e.c - b.c) * .035
                    D.out.look(flatbar(mat), shade(col, .95), [p - v, p + v, p + v + 2 * b.long, p - v + 2 * b.long], q)
                    continue
                D.out.lathe(mat, shade(col, .97), p, [(.035, 0), (.035, b.L)], 4 if not D.tight else 3, axis=b.long, ref=unit(b.s[0] + b.s[1]), smooth=False)
    merge_far(D, far, 9)


def col_is_iron(mat): return mat in ('plain', 'painted-iron')


def flange(D, col, a, b, o, h, e):
    """An angle along a girder's edge a-b, `h` high and standing `e` out."""
    D.out.look('painted-iron', shade(col, 1.04), [a + o * e, b + o * e, b + o * e + UP * h, a + o * e + UP * h], o)
    D.out.look('painted-iron', shade(col, 1.08), [a + UP * h, b + UP * h, b + o * e + UP * h, a + o * e + UP * h], UP)
    if not D.lite: D.out.look('painted-iron', shade(col, .55), [a, b, b + o * e, a + o * e], -UP)


def is_disc(c):
    n = unit(newell(c.f[0][2]))
    if abs(n[1]) > .1: return False
    m = (c.P.max(0) + c.P.min(0)) / 2; r = np.linalg.norm(c.P - m, axis=1); r = r[r > 1e-3]
    return len(r) >= 8 and np.ptp(r) < .12 * r.max()


def role(D, col, mat, P):
    h = hx(col)
    if mat not in ('plain', 'painted-iron'): return mat
    if h in ROLE:
        r = ROLE[h]; return {'under': 'soffit', 'steel': 'plain', 'sleepers': 'plain'}.get(r, r)
    if sum(col) < .5: return 'plain'
    return 'painted-iron'


def clean(m):
    m.f = [f for f in m.f if f[0].split('-')[0] in ('halo', 'light', 'lamplight') or np.linalg.norm(newell(f[2])) > 2e-5]


def begin(D, fam):
    m = D.m; solid = [f for f in m.f if f[0].split('-')[0] not in ('halo', 'light', 'lamplight', 'glow')]
    X = np.array([p for f in solid for p in f[2]]); q = X[:, [0, 2]] - X[:, [0, 2]].mean(0); w, v = np.linalg.eigh(q.T @ q); D.ax = V(v[0, 1], 0, v[1, 1])
    pans, _ = panels(solid); D.balusters = []; D.cables = []; D.ribs = []; D.order = {id(f): i for i, f in enumerate(m.f)}; D.road = None
    try:
        R = Road(pans, D.ax)
        if len(R.S) > 3: D.road = R
    except Exception as e: print('   no road:', repr(e))
    D.hwd = D.road.pin + .35 if D.road else 0
    D.arch = fam in ('battersea-bridge', 'blackfriars-bridge', 'lambeth-bridge', 'southwark-bridge', 'vauxhall-bridge', 'westminster-bridge', 'railway-bridge', 'waterloo-bridge', 'london-bridge') and D.road is not None
    D.legs = [c.box.c for c in map(Comp, components(solid)) if c.box is not None and c.box.up and c.box.h > 15 and max(c.box.w) < 3]
    D.near_leg = lambda p: min(D.legs, key=lambda l: np.linalg.norm((l - p)[[0, 2]])) * V(1, 0, 1) + p * UP
    D.mid_at = lambda p: p - D.road.at(p)[2] * D.road.at(p)[0]
    D.lite = not re.match('chelsea|waterloo|london-bridge|albert', D.name); D.tight = True; D.mid = None


def report(D, name, bak):
    D.far.f = thin(D.far.f)
    X = np.array([p for f in D.m.f for p in f[2]]); Y = np.array([p for f in D.out.f for p in f[2]])
    gl = lambda M: sorted((f[0], tuple(np.round(np.mean(f[2], 0), 2))) for f in M.f if f[0].split('-')[0] in ('halo', 'light', 'lamplight', 'glow'))
    print('%-26s %6d -> %6d  far %5d  arch %s hwd %.2f  box moved %s  lights %s' % (name, bak, D.out.tris(), D.far.tris(), D.arch, D.hwd, np.round(np.r_[Y.min(0) - X.min(0), Y.max(0) - X.max(0)], 2), gl(D.m) == gl(D.out)))


def thin(faces):
    """The far version's fine ironwork thinned out: a sliver goes; of the short bars every third stays, three times as wide."""
    out, seen = [], {}
    for f in faces:
        if f[0].split('-')[0] in ('halo', 'light', 'lamplight', 'glow', 'rail'): out.append(f); continue
        P = f[2]; e = [np.linalg.norm(q - p) for p, q in zip(P, P[1:] + P[:1])]; A = np.linalg.norm(newell(P)) / 2; w = A / max(max(e), 1e-6)
        if w < .1 and max(e) < 12: continue
        if w < .56 and len(P) == 4 and max(e) < 6 and len(faces) > 1500:
            k = (f[0], hx(f[1][0])); seen[k] = seen.get(k, -1) + 1
            if seen[k] % 3: continue
            i = min(range(4), key=lambda j: e[j] + e[(j + 2) % 4]); a, b, c, d = i, (i + 1) % 4, (i + 2) % 4, (i + 3) % 4; q = list(P)
            for u, v in ((a, b), (c, d)): m = (P[u] + P[v]) / 2; q[u], q[v] = m + (P[u] - m) * 3, m + (P[v] - m) * 3
            f = (f[0], f[1], q, None, None)
        out.append(f)
    return out


FARS = '--far' in sys.argv       # the far versions: only the two landmarks.json names are drawn, so the rest are written on request


def distant(D, most=1500):
    """The far version: the outline alone, straight runs in one piece, in vertex colours that average what the full version's surfaces do."""
    dot = lambda c, k: tuple(a * b for a, b in zip(c, k)); hexed = lambda h: tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
    kin = {'soffit': 'under', 'handrail': 'rail'}; key = lambda m: 'sleepers' if m.startswith('sleepers') else kin.get(m, m)
    def area(P): return np.linalg.norm(newell(P)) / 2 if len(P) > 2 else 0.
    def means(M):
        S = {}
        for m, c, P, *_ in M.f:
            w = area(P); e = np.mean(np.array([c] * len(P) if np.ndim(c) == 1 else c, float), 0); k = LOOKS.get(m, {}).get('color'); e = e * hexed(k) if k else e
            a = S.setdefault(key(m), [0., np.zeros(3)]); a[0] += w; a[1] += e * w
        return {k: (a, c / max(a, 1e-9)) for k, (a, c) in S.items()}
    if D.name.startswith('millennium'):         # its four cables a side, one clean ribbon: through their middles at each clamp
        foot = min(p[1] for f in D.far.f for p in f[2]) + .5; D.far.f = [f for f in D.far.f if hx(f[1][0]) != '8a8f96']; arms = {id(f) for c in components(D.far.f) if hx(c[0][1][0]) == 'b9bdc2' and np.ptp(corners(c), 0).max() < 6 and corners(c)[:, 1].min() > foot + 3 and np.ptp(corners(c)[:, 1]) < 1 for f in c}
        D.far.f = [(f[0], [shade(c, .38) for c in f[1]]) + f[2:] if min(p[1] for p in f[2]) < foot and f[0] not in ('light', 'halo') else f for f in D.far.f if id(f) not in arms]; C = np.array([p for f in D.out.f if f[0] == 'cable' for p in f[2]]); t = C @ D.ax; o = np.argsort(t); r = np.cross(UP, D.ax)
        J = [C[g] for g in np.split(o, np.where(np.diff(t[o]) > .8)[0] + 1)]
        for s in (1, -1):
            L = []
            for g in J:
                x = g @ r; mid = (x.min() + x.max()) / 2; q = g[(x - mid) * s > 0]
                if np.ptp(x) > 3 and len(q) > 5: lo, hi = q[q[:, 1].argmin()], q[q[:, 1].argmax()]; c = q.mean(0); w = (hi - lo) * .3; L.append((c - w, c + w))
            for (a, b), (c, d) in zip(L, L[1:]):
                for k in (1, -1): D.far.look('cable', rgb(0x8A8F96), [a, c, d, b], r * s * k + UP * .2 * k)
    wet = [[], []]
    for f in D.out.f:         # how much darker the full version's piers are under the tide's mark
        if f[0] not in ('plain', 'brickwork') and f[0].split('-')[0] not in ('halo', 'light', 'lamplight', 'glow') and abs(unit(newell(f[2]))[1]) < .4:
            y = np.mean([p[1] for p in f[2]]); w = area(f[2])
            if w > .5 and np.ptp(np.mean(f[1], 0)) < .1 and f[0].split('-')[0] in ('granite', 'portland', 'stone', 'ashlar', 'concrete', 'painted') and (y < D.wl or D.wl + 2.5 < y < D.wl + 6): wet[int(y > D.wl)].append((w, w * float(np.mean(f[1]))))
    tone = lambda L: sum(b for _, b in L) / max(sum(a for a, _ in L), 1e-9); damp = min(1., max(.3, tone(wet[0]) / max(tone(wet[1]), .05))) if all(wet) else 1.
    H = np.array([p for f in D.far.f if f[0].split('-')[0] not in ('halo', 'light', 'lamplight', 'glow') for p in f[2]])
    for c in components([f for f in D.m.f if f[0].split('-')[0] not in ('halo', 'light', 'lamplight', 'glow')]):         # masts and towers it lacks: the bake's own
        Q = np.array([p for f in c for p in f[2]]); t = Q[Q[:, 1].argmax()]
        if c[0][0] == 'painted-iron' and np.ptp(Q[:, 1]) > 8 and np.linalg.norm(H - t, axis=1).min() > 1.5 and max(area(f[2]) for f in c) > 1: D.far.f += c
    full, far = means(D.out), means(D.far)
    if 'sleepers' in full and 'gravel' in full:         # the ballast seen with its sleepers on it
        (g, cg), (t, _) = full['gravel'], full['sleepers']; t = min(t, g * .8); full['gravel'] = g, (cg * (g - t) + np.array(SLEEPER) * t) / g
    shine = ('halo', 'light', 'lamplight', 'glow', 'windows'); out = Mesh()
    for m, c, P, *_ in D.far.f:
        c = [c] * len(P) if np.ndim(c) == 1 else list(c)
        if m.split('-')[0] in shine: out.f.append((m, c, P, None, None)); continue
        base = LOOKS.get(m, {}).get('color'); k = np.ones(3) * 1.
        if key(m) in full: k = np.ones(3) * np.clip(full[key(m)][1].sum() / max(far[key(m)][1].sum(), .06), .5, 1.6)
        e = np.array([dot(x, hexed(base)) if base else x for x in c], float) * k; e = np.repeat(e.mean(0)[None], len(P), 0) if np.ptp(e.sum(1)) < .3 else np.round(e * 20) / 20; e = [tuple(x) for x in np.round(np.clip(e, 0, 1) * 50) / 50]         # a tide's gradient stays
        name = 'line' if m in ('rail', 'cable') else 'plain'
        if m != 'brickwork' and min(p[1] for p in P) < D.wl - 1 and np.ptp([p[1] for p in P]) > 2:         # a pier: dark to the tide's mark
            mid = tuple(np.mean(e, 0))
            for q in cut_y(P, [D.wl + .8]): out.f.append((name, [shade(mid, damp if np.mean([p[1] for p in q]) < D.wl + .8 else 1)] * len(q), q, None, None))
        else: out.f.append((name, e, P, None, None))
    weld(out, D.ax, .25)
    if out.tris() > most:         # the smallest pieces go first, never the outline's
        peak = max(p[1] for f in out.f for p in f[2]) - (9 if D.name.startswith('albert') else -1)         # and the skyline
        def post(c): e = np.ptp(np.array([p for f in c for p in f[2]]), 0); ys = [p[1] for f in c for p in f[2]]; return e[1] > 3 and max(e[0], e[2]) < 1 or max(e) > 40 or max(ys) > peak and max(e[0], e[2]) < 4 or min(ys) < D.wl + 1.5 and max(e[0], e[2]) > .8
        C = [(0, sum(area(f[2]) for f in c) * (200 if any(f[0] != 'plain' for f in c) else 60 if post(c) else 1), c) for c in components(out.f)]; n = out.tris()
        top, box = {}, np.array([p for f in out.f for p in f[2]]); lo, hi = box.min(0), box.max(0); drop = set()
        for _, _, c in sorted(C, key=lambda q: q[1]):
            Q = np.array([p for f in c for p in f[2]])
            if n <= most: break
            if (Q.min(0) < lo + .05).any() or (Q.max(0) > hi - .05).any(): continue
            drop |= {id(f) for f in c}; n -= sum(len(f[2]) - 2 for f in c)
        out.f = [f for f in out.f if id(f) not in drop]
    out.f = [('plain',) + f[1:] if f[0] == 'line' else f for f in out.f]
    return out


SPIN = -1
SLEEPER = (.56, .538, .506)         # what track.png averages


def finish(name, D, head):
    path = os.path.join(MODELS, name)
    keep = [h for h in head if h and not h.endswith('triangles.')]
    if FARS: D.far = distant(D)
    weld(D.out, D.ax); LOOK[name] = economy(D.out)
    D.out.write(path + '.obj', keep + [MARK + ' (from the bake).'], ndp=2, cdp=2)
    if FARS: D.far.write(path + '.far.obj', ['%s, far off. %s.' % (name, MARK)], ndp=1, faceted=True, cdp=2)
    elif os.path.exists(path + '.far.obj') and MARK in open(path + '.far.obj').read(400): os.remove(path + '.far.obj')


LOOK = {}


AXIS = {}


def looks(name, extra={}):
    """The materials a written bridge uses: its paints (`economy`) over the look each came from."""
    out = {}
    for u in used(name):
        a, c = LOOK.get(name, {}).get(u, (u, None)); w = extra.get('%s/%s' % (name, a)) or LOOKS.get(a) or {}
        if c: w = dict(w, color=c if 'color' not in w else '#%02x%02x%02x' % tuple(round(int(c[i:i + 2], 16) * int(w['color'][i:i + 2], 16) / 255) for i in (1, 3, 5)))
        if a.startswith('sleepers'):         # laid across the track: the picture's height along the model's axis nearest to it, turned the rest of the way
            w = {k: v for k, v in w.items() if k != 'color'}; x, z = -AXIS[name][2], AXIS[name][0]        # across, east and south
            g = 'x' if abs(x) > abs(z) else 'z'; w['grain'] = g; w['rotate'] = round(math.degrees(math.atan2(-z, x) if g == 'x' else math.atan2(-x, -z)) % 180, 1); w['rotate'] -= 180 if w['rotate'] > 90 else 0; bend = {v: k for k, v in TURNS.items()}[a]; w['rotate'] = round(w['rotate'] + SPIN * bend, 1)
        if w and (c or a in LOOKS or '%s/%s' % (name, a) in extra): out['%s/%s' % (name, u)] = w
    return out


def used(name):
    t = open(os.path.join(MODELS, name + '.obj')).read(); return set(re.findall(r'^usemtl (\S+)', t, re.M))


ALL = [f[:-4] for f in sorted(os.listdir(MODELS)) if re.match(r'(albert-bridge|battersea-bridge|blackfriars-bridge|chelsea-bridge|lambeth-bridge|london-bridge-deck|millennium-bridge|railway-bridge|southwark-bridge|vauxhall-bridge|waterloo-bridge|westminster-bridge)[-a-z0-9]*\.obj$', f)]

if __name__ == '__main__':
    names = [a for a in sys.argv[1:] if not a.startswith('-')] or ALL
    if set(names) - set(ALL): sys.exit('not bridges of this script: %s' % sorted(set(names) - set(ALL)))         # it writes over what it's given
    mats = {}
    for n in names:
        text = source(n); m, head = read(text); clean(m); fam = re.sub(r'(-deck)?(-\d)?$', '', n); D = Dresser(n, m, min(p[1] for f in m.f for p in f[2]) + 7.5)
        begin(D, fam); AXIS[n] = D.ax; ROAD(D, fam); report(D, n, m.tris()); finish(n, D, head)
        mats.update(looks(n))
    out = next((a[12:] for a in sys.argv if a.startswith('--materials=')), None)
    if out:
        d = json.load(open(out)) if os.path.exists(out) else {'london': {}}; d['london'] = {k: v for k, v in d['london'].items() if k.split('/')[0] not in names}; d['london'].update(mats)
        json.dump(d, open(out + '.tmp', 'w'), indent=1, sort_keys=True); os.replace(out + '.tmp', out)
