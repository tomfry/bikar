"""Tower Bridge and the Serpentine Bridge, dressed: their own look, over london_3_bridges.py's tools (same rules, same bake).

    /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 Tools/models/gen/london_3_tower.py [--materials=<json>]

Tower Bridge: stone surrounds, sills, mullions and transoms to its windows, moulded string courses and copings, the walls shaded under
each course and stained by the tide, round hangers, gusset plates on the chains, its far version's windows. The Serpentine Bridge:
turned balusters for the bake's crossed flats, weathered copings, a tide line. Nothing the bake placed is moved.
"""
import london_3_bridges as B
from london_3_bridges import *

FAR = {'tower-bridge': 'tower-bridge-far', 'serpentine-bridge': 'serpentine-bridge-far'}
LOOK2 = {'tower-bridge/gilt': {'color': '#d9b24a', 'roughness': .35}, 'tower-bridge/glass': {'color': '#2f3d4c', 'roughness': .15},
         'tower-bridge/iron': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .4, 'color': '#6fb2e2', 'roughness': .5},
         'tower-bridge/iron-white': {'texture': 'base:painted-metal.png', 'normal': 'base:painted-metal-n.png', 'project': 'box', 'tile': .7, 'contrast': .4, 'color': '#f1f4f7', 'roughness': .5}}


STOREY = [(.86, .82, .76), (1, .95, .87), (.91, .87, .80), (1, .96, .90), (.95, .91, .84)]        # each storey's stone, from the arch up: no two of one quarrying


def lit(col, P, lo=.78):
    y = [p[1] for p in P]; a, b = min(y), max(y); return lambda p: shade(col, lo + (1 - lo) * ((p[1] - a) / (b - a) if b - a > .02 else 1))


def window(m, f, centre):
    """A stone surround standing proud of the wall round a window's outline; a mullion and a transom in the big ones."""
    P = f[2]; n = unit(newell(P)); c = sum(P) / len(P)
    if np.dot(n, (c - centre) * V(1, 0, 1)) < 0: n = -n
    r = unit(np.cross(UP, n)); w = [np.dot(p - c, r) for p in P]; h = [p[1] for p in P]; w0, w1, y0 = min(w), max(w), min(h)
    big = w1 - w0 > .7; spring = min(p[1] for p in P if p[1] > y0 + .3); g = (.86, .84, .79); at = lambda x, y, o: c * V(1, 0, 1) + r * x + UP * y + n * o
    e, t, m_ = (.17, .22, 'stone') if big else (.10, .13, 'stone')
    for s, x in ((-1, w0), (1, w1)):
        m.look(m_, [shade(g, .82)] * 2 + [g] * 2, [at(x, y0, e), at(x + s * t, y0, e), at(x + s * t, spring, e), at(x, spring, e)], n)
        m.look(m_, shade(g, .4), [at(x, y0, 0), at(x, y0, e), at(x, spring, e), at(x, spring, 0)], -r * s)
    a, b, q = w0 - t * 1.4, w1 + t * 1.4, e * 1.5
    if y0 < 12: m.look(m_, shade(g, 1.02), [at(a, y0 + .03, -.02), at(b, y0 + .03, -.02), at(b, y0 - .02, q), at(a, y0 - .02, q)], UP)
    m.look(m_, shade(g, .92), [at(a, y0 - .02, q), at(b, y0 - .02, q), at(b, y0 - .22, q), at(a, y0 - .22, q)], n)
    if not big:
        m.look(m_, g, [at(a, spring, e), at(b, spring, e), at(b, spring + t, e), at(a, spring + t, e)], n); m.look(m_, shade(g, .32), [at(w0, spring, 0), at(w1, spring, 0), at(w1, spring, e), at(w0, spring, e)], -UP); return
    x, k, o = (w0 + w1) / 2, .055, .09; top = max(h) - .06
    m.look(m_, g, [at(x - k, y0, o), at(x + k, y0, o), at(x + k, top, o), at(x - k, top, o)], n)
    for s in (-1, 1)[:2 if y0 < 8 else 0]: m.look(m_, shade(g, .6), [at(x + s * k, y0, 0), at(x + s * k, y0, o), at(x + s * k, top, o), at(x + s * k, top, 0)], r * s)
    for y in ((spring, y0 + (spring - y0) * .5) if spring - y0 > 2.5 and y0 < 22 else (spring,)):
        m.look(m_, g, [at(w0, y - k, o - .01), at(w1, y - k, o - .01), at(w1, y + k, o - .01), at(w0, y + k, o - .01)], n)


def tower(D):
    m, o = D.m, D.out; game = ('light', 'windows', 'halo', 'lamplight'); solid = [f for f in m.f if f[0] not in game]; o.f += [f for f in m.f if f[0] in game]
    cs = [Comp(c) for c in components(solid)]
    big = sorted((c for c in cs if c.prism and c.mat == 'granite' and c.prism.r0 > 20), key=lambda c: c.P[:, 1].min()); T = []
    for c in big:
        q = (c.P.max(0) + c.P.min(0)) / 2
        if all(np.linalg.norm((q - t)[[0, 2]]) > 8 for t in T): T.append(q)
    near = lambda p: min(T, key=lambda t: np.linalg.norm((t - p)[[0, 2]])); ax = unit((T[1] - T[0]) * V(1, 0, 1)); across = np.cross(ax, UP)
    for f in m.f:
        if f[0] == 'windows': window(o, f, near(sum(f[2]) / len(f[2])))
    grp = lambda p: id(near(p)) if np.linalg.norm((near(p) - p)[[0, 2]]) < 24 else (id(near(p)), 'shore')
    courses = {}         # the heights of each tower's string courses, for the shade under them
    for c in cs:
        if c.mat == 'granite' and c.prism and c.prism.n == 8 and c.prism.h < 1.3: courses.setdefault(grp(c.prism.foot), set()).add(round(c.prism.foot[1], 1))
    foot = {id(t): max(p[1] for c in big for p in c.P if near(p) is t) for t in T}
    def wall(c, k0=1.):
        t = near(c.P.mean(0)); H = sorted(courses.get(grp(c.P.mean(0)), ())); b = foot[id(t)]; levels = sorted({y - d for y in H for d in (.02, 2.2)} | {b + 2.6})
        def tone(p):
            k = 1.; y = p[1]
            for h in H:
                if 0 <= h - y < 2.3: k = min(k, .66 + .34 * (h - y) / 2.2)             # soot and run-off under each course
            if y < b + 2.7: k *= .74 + .26 * max(0, y - b) / 2.7
            return tuple(x * z for x, z in zip(shade(weather(c.col, p, .1), k * k0), STOREY[storey]))
        for f in c.f:
            tall = max(p[1] for p in f[2]) - min(p[1] for p in f[2]) > 2.5
            for g in (cut_y(f[2], levels) if tall else [f[2]]):
                gy = sum(q[1] for q in g) / len(g); storey = sum(gy > h for h in H) % len(STOREY)
                o.face(c.mat, [tone(p) for p in g], g)
    for c in cs:
        b, p = c.box, c.prism
        if c in big: D.stone(c, 'granite'); D.far.f = []; continue
        if c.mat == 'stone': wall(c, .86 if c.hex == 'eaeaea' else 1.); continue
        if c.mat == 'granite' and p and p.n == 8 and p.h < 1.3:
            r0, r1, h = p.r0, p.r1, p.h; g = c.col
            o.lathe('granite', g, p.foot, [(r0 * .95, 0), (max(r0, r1), h * .5), (r1 * .955, h)], 8, ref=p.ref, smooth=False, cols=[shade(g, k) for k in (.62, 1., 1.05)]); continue
        if c.mat == 'granite' and b and b.up and b.h < 1.3 and min(b.w) > .4: coping(D, 'granite', c.col, b, .12); continue
        if c.mat == 'iron' and b and b.up and max(b.w) < .3 and b.h > 1.6: o.tube('iron', c.col, b.c - b.v, b.c + b.v, .5 * sum(b.w) / 2 * 1.05, 4); continue
        if c.mat == 'iron-white' and b and b.up and .3 < max(b.w) < .5 and b.h < 7:
            for s in (1, -1):       # a gusset where the post meets each chord, bolted on both faces
                for e in (across, -across):
                    q = b.c + b.v * s + e * .33; R = .62; pts = [q + (ax * math.cos(a) + UP * math.sin(a)) * R for a in [math.pi / 6 + math.pi / 3 * i for i in range(6)]]; o.look('iron', (.97,) * 3, pts, e)
        if c.mat in ('iron', 'iron-white'):
            tone = lit(c.col, c.P) if (c.P.max(0) - c.P.min(0))[1] < 6 or b is None else (lambda p: c.col); pans, rest = panels(c.f) if b is None and len(c.f) > 30 else ([], c.f)
            for f in [f for f in c.f if b is None or b.L < .5 or abs(np.dot(unit(newell(f[2])), unit(b.long))) < .9]: t2 = lit(c.col, f[2]) if len(pans) else tone; o.face(c.mat, [t2(p) for p in f[2]], f[2])
            for _, _, a, d, e, g in pans:         # the approach girders' stiffeners
                if abs(e[1] - a[1]) < 1.2: continue
                n = unit(newell([a, d, g, e])); u = unit(d - a) * .07
                for s in (1, -1):
                    for t in (.0, .5): x, y = a + (d - a) * t + n * s * .05, e + (g - e) * t + n * s * .05; o.look(c.mat, [shade(c.col, .85)] * 2 + [c.col] * 2, [x - u, x + u, y + u, y - u], n * s)
            continue
        for f in c.f: o.face(c.mat, [weather(q, p, .04) for q, p in zip(f[1], f[2])], f[2])
    # Far off: the bake's own far version, with the windows it leaves out.
    F, _ = read(source('tower-bridge-far')); clean(F); D.far.f = [(f[0], [tuple(np.array(c) * (.79, .77, .73)) for c in f[1]], *f[2:]) if f[0] == 'stone' else f for f in F.f]         # the full version's storeys and soot, averaged
    for f in m.f:
        if f[0] == 'windows' and len(f[2]) >= 3:
            c = sum(f[2]) / len(f[2]); n = unit(newell(f[2])); n = n if np.dot(n, (c - near(c)) * V(1, 0, 1)) > 0 else -n
            if max(np.linalg.norm(p - q) for p in f[2] for q in f[2]) > 2.4: D.far.look('plain', rgb(0x3E4852), [p + n * .06 for p in f[2]], n)


def serpentine(D):
    m, o = D.m, D.out; wl = D.wl; seen = set(); cs = [Comp(c) for c in components(m.f)]; ys = lambda c: np.ptp(c.P[:, 1])
    def tone(c, p, low=.8):
        y = p[1] - wl; k = weather(c, p, .06)
        return mix(shade(k, .45), (.16, .2, .12), .4) if y < .15 else mix(shade(k, .7), (.3, .32, .2), .25) if y < .8 else shade(k, .9) if y < 1.6 else k
    for c in cs:
        b, p = c.box, c.prism; mat = c.mat
        if mat == 'plain' and c.hex == 'd6c59e':          # a baluster: the bake crosses two flat ones
            q = (c.P.max(0) + c.P.min(0)) / 2; k = tuple(np.round(q, 1)); lo, h = c.P[:, 1].min(), ys(c)
            if k in seen: continue
            seen.add(k); g = c.col; r = .5 * np.hypot(np.ptp(c.P[:, 0]), np.ptp(c.P[:, 2])); r = min(r, .11)
            o.lathe('portland', g, V(q[0], lo, q[2]), [(r * .95, 0), (r * .5, h * .12), (r, h * .36), (r * .42, h * .78), (r * .85, h)], 4, smooth=True, cols=[shade(g, x) for x in (.68, .8, .97, .95, .8)]); continue
        if b and b.up and b.h < .6 and min(b.w) > .6 and mat == 'portland': coping(D, 'portland', c.col, b, .07); continue
        if mat == 'plain': mat = 'portland'
        if c.hex == 'a9a59e': mat = 'paving'
        col = rgb(0x5E5644) if c.hex == '24221e' else c.col
        if p and p.n == 12 and p.h < .4: o.lathe(mat, col, p.foot, [(p.r0 * .94, 0), (p.r0, p.h * .4), (p.r0, p.h * .8), (p.r1 * .95, p.h)], 12, ref=p.ref, smooth=False, cols=[shade(col, k) for k in (.6, .9, 1.02, 1.05)]); continue
        for f in c.f:
            for g in cut_y(f[2], [wl + .1, wl + .85, wl + 1.7]): o.face(mat, [tone(col, q) for q in g], g)
    F, _ = read(source('serpentine-bridge-far')); clean(F); D.far.f = [(f[0], [tone(f[1][0], p) for p in f[2]] if max(p[1] for p in f[2]) < wl + 4.2 else f[1], f[2], None, None) for f in F.f]


BASE = json.load(open(os.path.join(CONTENT, 'Maps', 'london', 'materials.json')))['materials']
DONE = ('tower-bridge', 'serpentine-bridge', 'tower-bridge-deck')


def ax_of(m):
    X = np.array([p for f in m.f for p in f[2]])[:, [0, 2]]; X = X - X.mean(0); w, v = np.linalg.eigh(X.T @ X); return V(v[0, 1], 0, v[1, 1])


if __name__ == '__main__':
    mats = {}
    for n in ('tower-bridge', 'serpentine-bridge', 'tower-bridge-deck'):
        m, head = read(source(n)); clean(m); lo = min(p[1] for f in m.f for p in f[2]); D = Dresser(n, m, lo + (6 if n[0] == 't' else 1.5)); path = os.path.join(MODELS, n); keep = [h for h in head if h and not h.endswith('triangles.')]
        if n in FAR:
            D.lite = D.tight = False; D.road = None; (tower if n[0] == 't' else serpentine)(D); X, Y = (np.array([p for f in M.f for p in f[2]]) for M in (m, D.out))
            gl = lambda M: sorted((f[0], tuple(np.round(np.mean(f[2], 0), 2))) for f in M.f if f[0].split('-')[0] in ('halo', 'light', 'lamplight', 'glow', 'windows'))
            print('%-22s %6d -> %6d  far %5d  box moved %s  lights %s' % (n, m.tris(), D.out.tris(), D.far.tris(), np.round(np.r_[Y.min(0) - X.min(0), Y.max(0) - X.max(0)], 2), gl(m) == gl(D.out)))
            weld(D.out, V(0, 1, 0) if n[0] == 't' else ax_of(m)); LOOK[n] = economy(D.out)
            D.out.write(path + '.obj', keep + ['Dressed by Tools/models/gen/london_3_bridges.py (london_3_tower.py, from the bake).'], ndp=2, cdp=2)
            D.far.write(path + '-far.obj', [FAR[n] + ', far off. Dressed by Tools/models/gen/london_3_bridges.py (london_3_tower.py, from the bake).'], ndp=2, faceted=True, cdp=2)
        else:
            begin(D, 'tower-bridge'); ROAD(D, 'tower-bridge')
            for c in components([f for f in m.f if f[0].startswith('glow')]):         # a cup under each lantern and a cap over it: the bake's floated
                b = Comp(c).box
                if b is None: continue
                r = max(b.w) / 2 * math.sqrt(2); k = rgb(0x1E2228); q = b.foot; top = b.c + b.v; ref = unit(b.a) + unit(b.b)
                D.out.lathe('painted-iron', k, q - UP * .22, [(.07, 0), (.10, .10), (r * 1.08, .20), (r * 1.08, .225)], 4, ref=ref, smooth=False, cap=True); D.out.lathe('painted-iron', shade(k, 1.3), top, [(r * 1.15, -.015), (r * 1.15, .03), (r * .5, .17), (r * .2, .22), (0, .34)], 4, ref=ref, smooth=False)
            report(D, n, m.tris()); finish(n, D, head)
        mats = {k: v for k, v in mats.items() if k.split('/')[0] != n}; mats.update(looks(n, dict({k: v for k, v in BASE.items() if k.startswith(n + '/')}, **{k: v for k, v in LOOK2.items() if k.startswith(n + '/')}, **({n + '/' + q: BASE[q] for q in ('stone', 'granite') if q in BASE and n + '/' + q not in BASE} if n == 'tower-bridge' else {}))))
    out = next((a[12:] for a in sys.argv if a.startswith('--materials=')), None)
    if out:
        d = json.load(open(out)) if os.path.exists(out) else {'london': {}}; d['london'] = {k: v for k, v in d['london'].items() if k.split('/')[0] not in DONE}; d['london'].update(mats); json.dump(d, open(out + '.tmp', 'w'), indent=1, sort_keys=True); os.replace(out + '.tmp', out)
