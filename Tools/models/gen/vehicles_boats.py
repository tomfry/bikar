"""Boats: the Thames lighter, the two yachts, the paddle steamer, and a boat on its road trailer. y 0 is the water."""
import math
from vehicles_lib import *

BOATS = os.path.join(BASE, 'boats')
STEEL, GALV, DARK = '#c3c7cc', '#a7acb2', '#26282c'


class Hull:
    """A round-bilged hull: z0 its stem, z1 its transom; half beam, sheer (deck's edge height) and keel at a place along it t (0-1)."""
    def __init__(h, z0, z1, beam, sheer, keel, rake=0., counter=0., bilge=2.4): h.z0, h.z1, h.beam, h.sheer, h.keel, h.rake, h.counter, h.bilge = z0, z1, beam, sheer, keel, rake, counter, bilge
    def b(h, t): return curve(h.beam, t)
    def s(h, t): return curve(h.sheer, t)
    def at(h, t, y):
        """The skin's point at height y (starboard)."""
        S, K = h.s(t), h.keel and curve(h.keel, t); B = h.b(t); u = min(max((y - K) / (S - K), 0), 1); full = lerp(h.bilge, 1.25, max(0, 1 - t / .32) ** 1.5) if t < .32 else h.bilge
        x = B * (1 - (1 - u) ** full) ** (1 / 1.35) * (1 + .0 * u); z = lerp(h.z0, h.z1, t) + h.rake * (S - y) / S * (1 - t) ** 4 * 1. - h.counter * (S - y) / S * max(0, (t - .8) / .2) ** 2
        return V(x, max(y, K), z)
    def skin(h, m, ts, ys, mat, col, **k):
        """ys: heights, or shares of the sheer (as strings) from the keel up; the keel's row is added."""
        G = []
        for t in ts:
            K, S = curve(h.keel, t), h.s(t); r = [h.at(t, K + 1e-4) * V(0, 1, 1)]
            for y in ys: r.append(h.at(t, min(max(lerp(ys[-2] if False else 0, S, float(y)) if isinstance(y, str) else y, K), S)))
            G.append(r)
        for _ in m.sides(): m.grid(G, mat, col, flip=False, **k)
        return G
    def edge(h, t, inset=0., dy=0.): p = h.at(t, h.s(t)); return p + V(-min(inset, p[0]), dy, 0)


def bollard(m, p, mat, col, r=.11, h=.45, gap=.5, R=None, name=None):
    with m.at(p, R):
        m.box((0, .03, 0), (.38, .06, gap + .34), mat, col, bevel=.012)
        for s in (-1, 1): m.lathe([(.05, r * 1.15), (.10, r), (h * .82, r), (h * .88, r * 1.35), (h, r * 1.3), (h * 1.04, r * .9), (h * 1.05, 0)] if not m.far else [(.05, r), (h, r * 1.2), (h, 0)], m.n(5, 12, 18), mat, col, at=(0, 0, s * gap / 2), flip=False, crease=40)


# --- The Thames lighter: a 30 m steel barge with swim ends, eight containers in its hold ---
def container(m, c, L_, W, H, mat, col, doors=1):
    """Its long side along z, on the ground at c."""
    dk = tuple(srgb(lin(hexc(col)) * .55)); lt = hexc(col)
    with m.at(c):
        if m.far: m.box((0, H / 2, 0), (W, H, L_), 'cargo', col); return
        w, l = W / 2 - .045, L_ / 2 - .05
        if m.hi:   # the walls' pressed ribs
            k = int(L_ / .28)
            for s in (-1, 1):
                G = []
                for i in range(k):
                    z = -l + .06 + (2 * l - .12) * i / k; d = (2 * l - .12) / k
                    for a, x in ((0, 0), (.32, 0), (.5, -.036), (.82, -.036)): G.append([V(s * (w + x), .14, z + a * d), V(s * (w + x), H - .1, z + a * d)])
                m.grid(G, mat, col, flip=s > 0, crease=20)
            G = [[V(x * (w), H - .012 - (.02 if i % 4 in (2, 3) else 0), -l + 2 * l * i / 71) for x in (-1, 1)] for i in range(72)]; m.grid(G, mat, col, flip=False, crease=20)
            m.box((0, .1, 0), (2 * w, .1, 2 * l), mat, dk, ao=.5)
        else:
            F = 'cargo'
            m.piece([V(sx * w, y, z) for sx in (-1, 1) for y in (.10, H - .018) for z in (-l, 0, l)], [[0, 1, 4, 3], [1, 2, 5, 4], [6, 9, 10, 7], [7, 10, 11, 8], [3, 4, 10, 9], [4, 5, 11, 10]], F, col, flip=False, ao=.45)
        for sx in (-1, 1):
            m.box((sx * (W / 2 - .03), .08, 0), (.06, .16, L_ - .2), mat, dk, bevel=.01 if m.hi else 0); m.box((sx * (W / 2 - .035), H - .05, 0), (.07, .08, L_ - .2), mat, lt, bevel=.01 if m.hi else 0)
            for sz in (-1, 1):
                m.box((sx * (W / 2 - .055), H / 2, sz * (L_ / 2 - .055)), (.11, H - .24, .11), mat, lt, bevel=.01 if m.hi else 0)
                for y in (.06, H - .06): m.box((sx * (W / 2 - .08), y, sz * (L_ / 2 - .08)), (.165, .12, .165), mat, '#5a5a58', bevel=.012)
            for z in (-.95, .95): m.box((sx * (W / 2 + .002), .085, z), (.01, .09, .30), mat, '#17171a')
        for sz in (-1, 1): m.box((0, .08, sz * (L_ / 2 - .045)), (W - .3, .15, .09), mat, dk); m.box((0, H - .06, sz * (L_ / 2 - .045)), (W - .3, .12, .09), mat, lt)
        if not doors: [m.box((0, H / 2, q * (L_ / 2 - .08)), (W - .2, H - .28, .06), mat, lt) for q in (-1, 1)]; return
        z = doors * (L_ / 2 - .07); m.box((0, H / 2, -doors * (L_ / 2 - .08)), (W - .2, H - .28, .06), mat, lt)
        m.box((0, H / 2, z), (W - .2, H - .28, .05), mat, tuple(srgb(lin(lt) * .92))); f = z + doors * .032
        m.box((0, H / 2, f), (.022, H - .3, .012), 'post', '#1c1c1e')
        for x in (-.86, -.36, .36, .86) if doors else ():
            if abs(x) < W / 2: m.tube([(x, .12, f + doors * .022), (x, H - .12, f + doors * .022)], .017, m.n(3, 5, 8), 'post', '#b4b2aa'); [m.box((x, y, f + doors * .012), (.10, .05, .035), 'post', '#8f8d86') for y in (.30, 1.0, 1.65, H - .32)] if m.hi or abs(x) < .5 else None
            m.tube([(x, .98, f + doors * .04), (x + (.30 if x < 0 else -.30), .95, f + doors * .045)], .013, 4, 'post', '#b4b2aa') if abs(x) > .5 else None
        for y in (.45, 1.0, 1.55, 2.1) if doors else ():
            for x in (-1, 1): m.box((x * (W / 2 - .11), y, f), (.07, .11, .03), mat, dk)


def barge(m):
    HULL, W, L_ = '#24262b', 3.75, 15.0; top = 1.75
    ends = m.n(4, 7, 12); P = []
    # Swim ends: the bottom rises to the deck in a long rake.
    def low(z): return curve([(0, -.35), (11.6, -.35), (12.6, -.22), (13.8, .42), (15.0, 1.15)], abs(z))
    def half(z): return curve([(0, W), (12.0, W), (13.6, 3.62), (15.0, 3.30)], abs(z))
    zs = sorted({s * z for s in (-1, 1) for z in ([15, 13.8, 12.6, 0] if m.far else [15, 14.4, 13.8, 13.2, 12.6, 12.1, 11.6, 8, 4, 0] if not m.hi else [15, 14.7, 14.4, 14.1, 13.8, 13.5, 13.2, 12.9, 12.6, 12.35, 12.1, 11.85, 11.6, 9, 6, 3, 0])})
    G = []
    for z in zs:
        y0, w = low(z), half(z); b = .16 if not m.far else .001
        ys = [max(y, y0 + b) for y in (.06, .25, .9, 1.45)]
        G.append([V(0, y0, z), V(w - b, y0, z), V(w - b * .3, y0 + b * .3, z), V(w, y0 + b, z)] + [V(w, y, z) for y in ys] + [V(w, top, z)])
    for _ in m.sides(): m.grid(G, lambda i, j: 'boot' if j < 5 else 'hull', lambda i, j: '#7a2e22' if j < 4 else '#6b2a20' if j < 5 else HULL, flip=False, crease=30)
    for s in (-1, 1):   # the flat ends
        e = G[-1 if s > 0 else 0]; m.piece([p for p in e] + [p * V(-1, 1, 1) for p in e], [[i, i + 1, len(e) + i + 1, len(e) + i] for i in range(len(e) - 1)], lambda i: 'hull', HULL, flip=s < 0, crease=30)
    dk = [[V(-half(z), top, z), V(half(z), top, z)] for z in zs]; m.grid(dk, 'deck', '#50535a', flip=True)
    # Rubbing strakes, the deck's upstand, hung tyres and ladders of draught marks.
    for _ in m.sides():
        for y, r in ((1.62, .075), (1.02, .06)):
            if m.far and y < 1.5: continue
            m.tube([(half(z), y, z) for z in zs if low(z) < y - .1], r, m.n(3, 6, 10), 'hull', '#33363c')
        if m.far: continue
        m.tube([(half(z) - .05, top + .09, z) for z in zs], .035, 6, 'post', '#8d8f94'); [m.box((half(z) - .05, top + .04, z), (.05, .10, .12), 'hull', HULL) for z in np.linspace(-14, 14, 15)]
        for z in (-10.4, -5.2, 0, 5.2, 10.4):
            c = V(W + .10, .98, z); m.lathe([(-.10, .19), (-.12, .26), (-.09, .36), (-.05, .395), (.05, .395), (.09, .36), (.12, .26), (.10, .19), (-.10, .19)], m.n(8, 16, 26), 'hull', '#17171a', at=c, axis=X, crease=50)
            for dz in (-.12, .12): m.tube([(W - .02, top + .10, z + dz), (W + .07, top - .05, z + dz * .8), (W + .13, 1.36, z + dz * .3)], .016, 4, 'post', '#5b4a3e')
        for z in (-11.9, 11.9):
            for i in range(5): m.box((W + .004, .10 + .22 * i, z), (.004, .05, .16 if i % 2 else .10), 'post', '#dedcd4')
        for z in (-14.2, 14.2): bollard(m, (2.55, top, z), 'post', '#3b3d42', r=.12, h=.46, gap=.52, R=rot(Y, 90))
        bollard(m, (3.28, top, -11.6), 'post', '#3b3d42', r=.09, h=.34, gap=.4); bollard(m, (3.28, top, 11.6), 'post', '#3b3d42', r=.09, h=.34, gap=.4)
    if not m.far: [m.text('BRIAR 17', (s * (W + .004), 1.32, -8.0), np.column_stack([-Z * s, Y, X * s]), .34, 'post', '#dedcd4') for s in (1, -1)]
    if m.far: [m.box((x, 2.0, z), (.3, .5, .3), 'post', '#4b4d52') for x in (-2.6, 2.6) for z in (-13.6, 13.6)]
    else:
        # hatches, a coiled rope and a towing bridle on the end decks
        for z in (-13.3, 13.3): m.lathe([(0, .36), (.09, .36), (.12, .32), (.13, 0)], m.n(8, 20, 28), 'deck', '#64676e', at=(0, top, z), flip=False, crease=40); m.tube([(-.12, top + .13, z), (-.12, top + .19, z), (.12, top + .19, z), (.12, top + .13, z)], .014, 5, 'post', '#8d8f94')
        for k in range(4): m.tube([(-1.5 + (.42 - .012 * k) * math.cos(a), top + .035 + .062 * k, -13.4 + (.42 - .012 * k) * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 19)[:-1]], .036, 5, 'post', '#a08e6a', closed=True)
        m.tube(bez([(-2.5, top + .22, -14.0), (-1.4, top + .05, -14.5), (0, top + .04, -14.75), (1.4, top + .05, -14.5), (2.5, top + .22, -14.0)], 16), .035, 6, 'post', '#a08e6a')
    # The hold's coaming, stiffened, and its load.
    c = [(-3.0, -12.55), (3.0, -12.55), (3.0, 12.55), (-3.0, 12.55)]; h = 2.25
    for (x0, z0), (x1, z1) in zip(c, c[1:] + c[:1]):
        a, b = V(x0, 0, z0), V(x1, 0, z1); mid = (a + b) / 2; m.box(mid + V(0, (top + h) / 2, 0), (abs(x1 - x0) + .10, h - top, .10) if x0 != x1 else (.10, h - top, abs(z1 - z0) + .1), 'deck', '#5a4a40', bevel=0)
        if not m.far: m.box(mid + V(0, h, 0), (abs(x1 - x0) + .24, .07, .22) if x0 != x1 else (.22, .07, abs(z1 - z0) + .24), 'deck', '#64676e', bevel=.012)
    if not m.far:
        for _ in m.sides(): [m.prism([(0, 0), (.24, 0), (0, .44)], -.02, .02, 'deck', '#54575e', axis=Z, at=(3.05, top, z)) for z in np.linspace(-12, 12, 13)]
    m.box((0, 1.80, 0), (5.9, .02, 25.0), 'deck', '#3a3532')
    ys = ['#f2b90f', '#d99a0b', '#e8ad14', '#c98f16', '#eab526', '#d6a019', '#f0b414', '#cf960f']
    for i, z in enumerate((-9.3, -3.1, 3.1, 9.3)):
        for j, s in enumerate((-1, 1)): k = i * 2 + j; container(m, (s * 1.29 + [0, .012, -.01, .008][k % 4], 1.92, z + [.0, .03, -.02, .02, -.03][k % 5]), 5.90, 2.44, 2.58, 'cargo_b', ys[k], doors=1 if i == 3 else -1 if i == 0 else 0)
    rng = random.Random(4)
    def wear(p, n, c, mt):
        c = V(c); q = .5 + .5 * math.sin(p[2] * 3.7 + 1.3 * math.sin(p[2] * 9.1)) * math.sin(p[1] * 5 + p[2])
        if mt == 'hull': return lerp(c, V(.30, .19, .13), .30 * q)
        if mt == 'boot': return lerp(c, V(.20, .22, .14), .55 * q)       # weed at the waterline
        if mt.startswith('cargo'): return lerp(c, V(.36, .22, .12), .16 * q)
        return c
    m.after = lambda: m.tone(wear)
    return dict(reach=2.2, strength=.75)


# --- The sloops: one under sail (yacht), one at her berth with the sail furled (moored-yacht) ---
def sloop(m, S):
    """S: the boat's measures. Hull, deck, coachroof, cockpit, rig; bow to the north."""
    f = S; H = Hull(f['z0'], f['z1'], [(0, .02), (.06, f['B'] * .20), (.18, f['B'] * .56), (.36, f['B'] * .90), (.56, f['B']), (.80, f['B'] * .93), (1, f['B'] * .76)],
                 [(0, f['bow']), (.5, f['mid']), (.8, f['aft']), (1, f['aft'] + .02)], [(0, .22), (.07, -.02), (.16, f['K'] * .55), (.4, f['K']), (.7, f['K'] * .85), (.92, f['K'] * .15), (1, .02)], rake=f['rake'], counter=f.get('counter', .35))
    ts = m.n([0, .1, .3, .6, .85, 1], [0, .03, .07, .12, .19, .28, .38, .5, .62, .74, .85, .93, 1], [0, .015, .03, .05, .075, .105, .14, .18, .23, .28, .34, .40, .47, .54, .61, .68, .75, .81, .87, .92, .96, 1])
    w = f['wl']; low = m.n([-.10], [-.28, -.16, -.05], [-.30, -.24, -.17, -.10, -.03]); up = m.n(['.82'], ['.4', '.62', '.80', '.88'], ['.32', '.46', '.60', '.72', '.80', '.88', '.95'])
    ys = low + [w, w + .11] + up + ['1.0']; a = len(low); b = len(ys)
    band = (b - m.n(1, 2, 3), b - m.n(0, 1, 1))    # the coloured line under the deck's edge
    hm, bm, sm = f['hull'], f['boot'], f['stripe']
    mt = lambda i, j: bm if j <= a - 0 and j < a + 1 and j != 99 and j <= a else sm if band[0] <= j < band[1] else hm
    G = H.skin(m, ts, ys, lambda i, j: bm if j <= a + 0 else sm if band[0] <= j < band[1] else hm, lambda i, j: f['bootcol'] if j < a else f['bootline'] if j == a else f['stripecol'] if band[0] <= j < band[1] else f['hullcol'], crease=60)
    e = G[-1]; m.piece([p for p in e] + [p * V(-1, 1, 1) for p in e], [[i, i + 1, len(e) + i + 1, len(e) + i] for i in range(len(e) - 1)], lambda i: bm if i <= a else hm, lambda i: f['bootcol'] if i < a else f['bootline'] if i == a else f['hullcol'], flip=False)
    # The deck, cambered, round the cockpit's well; its toe rails, the coachroof and its windows.
    T = lambda z: (z - f['z0']) / (f['z1'] - f['z0']); c0, c1, cw = f['well']; tc = [t for t in ts if t < T(c0) - .02] + [T(c0), T((c0 + c1) / 2), T(c1)] + [t for t in ts if t > T(c1) + .02]
    dp = lambda x, t: V(x * (H.edge(t)[0] - .01), H.s(t) + .045 * (1 - x * x) * min(1, H.b(t)) - .005, H.edge(t)[2])
    for t0, t1 in zip(tc, tc[1:]):
        well = T(c0) - 1e-6 <= t0 < T(c1) - 1e-6
        for s in (-1, 1):
            cols = [0, 1] if m.far and not well else [cw, .85, 1] if well else [0, .5, .85, 1]
            g = [[dp(s * (x if x != cw or not well else cw / max(H.edge(t)[0], .1)), t) for x in cols] for t in (t0, t1)]; m.grid(g, f['deckm'], lambda i, j: f['marg'] if not m.far and j == len(cols) - 2 else f['deckcol'], flip=s > 0, crease=50)
    dy = lambda z: H.s(T(z)) + .03
    d = f['deep']; yb = dy((c0 + c1) / 2); cm = f['cabin']
    m.box((0, yb - d - .02, (c0 + c1) / 2), (2 * cw, .04, c1 - c0), f['deckm'], f['deckcol'])
    inn = [(-cw, c0), (cw, c0), (cw, c1), (-cw, c1)]
    for (x0, z0), (x1, z1) in zip(inn, inn[1:] + inn[:1]): m.piece([V(x0, yb - d, z0), V(x1, yb - d, z1), V(x1, yb + .02, z1), V(x0, yb + .02, z0)], [[0, 1, 2, 3]], cm, f['cabincol'], flip=False)
    if not m.far:
        for s in (-1, 1): m.box((s * (cw - .16), yb - d * .5 - .01, (c0 + c1) / 2 + .02), (.32, .045, c1 - c0 - .06), f['deckm'], f['deckcol'], bevel=.008); m.box((s * (cw - .30), yb - d * .75, (c0 + c1) / 2 + .02), (.03, d * .5, c1 - c0 - .06), cm, f['cabincol'])
        m.tube(rounded3([(-cw - .02, yb + .04, c0), (-cw - .02, yb + .06, c1 + .03), (cw + .02, yb + .06, c1 + .03), (cw + .02, yb + .04, c0)], .12, 3), .045, 8, cm, f['cabincol'], flat=1.5)
        for _ in m.sides():
            m.tube([H.edge(t, .045, .035) for t in ts], .026, m.n(3, 5, 8), f['toe'], f['toecol'])
            z = c0 + .55; p = V(cw + .10, yb + .06, z); m.lathe([(0, .085), (.03, .08), (.05, .06), (.12, .055), (.14, .07), (.15, .07), (.155, 0)], 16, f['spar'], STEEL, at=p, flip=False, crease=40); m.tube([p + V(0, .165, 0), p + V(.02, .17, .20)], .010, 5, f['spar'], '#54575c')
    r0, r1, rw, rh = f['roof']; g = []; n = m.n(3, 9, 15)
    for i in range(n + 1):
        t = i / n; z = lerp(r0, r1, t); hh = rh * smooth(min(1, t / .30)) ** .8 * (1 - .12 * t) + .01; wb = rw * (.58 + .42 * smooth(min(1, t / .5))); wt = wb * .86; y0 = dy(z) - .03
        row = [(-wb, 0), (-wb * .985, hh * .30), (-wt * 1.03, hh * .80), (-wt * .93, hh * .97), (-wt * .5, hh * 1.05), (0, hh * 1.08)] if not m.far else [(-wb, 0), (-wt, hh), (0, hh * 1.06)]; row = row + [(-x, y) for x, y in row[-2::-1]]; g.append([V(x, y0 + y, z) for x, y in row])
    m.grid(g, cm, f['cabincol'], cap=(True, True), crease=48, flip=True)
    k = len(g[0]); rows = (1, 2) if not m.far else (0, 1)
    for s in (0, 1):    # long windows let into its sides
        i0, i1 = m.n((1, 3), (3, 8), (4, 13)); ln = []
        for i in np.linspace(i0, i1, m.n(3, 9, 17)):
            j = min(int(i), n - 1); u = i - j; pick = lambda q: lerp(g[j][q if s == 0 else k - 1 - q], g[j + 1][q if s == 0 else k - 1 - q], u); a_, b_ = pick(rows[0]), pick(rows[1]); e_ = abs(2 * (i - i0) / (i1 - i0) - 1) ** 6 * (.35 if not m.far else 0); lo_, hi_ = (.18, .82) if not m.far else (.45, .8)
            nn = unit(np.cross(b_ - a_, Z)) * (1 if s == 0 else 1); nn = nn if nn[0] * (a_[0]) > 0 else -nn; ln.append([lerp(a_, b_, lo_ + e_ * .6) + nn * .012, lerp(a_, b_, hi_ - e_ * .6) + nn * .012])
        m.grid(ln, f['glassm'], f['glasscol'], flip=s == 0, crease=70, ao=.3)
    ztop = lambda z: float(np.interp(z, [q[0][2] for q in g], [q[k // 2][1] for q in g]))
    if not m.far:
        m.box((0, ztop(r1 - .42) + .025, r1 - .36), (.62, .05, .74), cm, f['cabincol'], bevel=.015)            # the companionway's hatch
        m.box((0, dy(r1) + rh * .35, r1 + .012), (.52, rh * .85, .02), f['glassm'] if False else f['deckm'], '#8a5a34')
        for z, q in ((r0 + (r1 - r0) * .42, .44), (r0 - .75, .46)): y = ztop(z) if z > r0 else dy(z) + .02; m.box((0, y + .02, z), (q + .06, .05, q + .06), f['spar'], STEEL, bevel=.012); m.box((0, y + .046, z), (q, .012, q), f['glassm'] if f['glassm'] != 'glow' else f['line'], '#27313a')
        for s in (-1, 1): z0_, z1_ = r0 + (r1 - r0) * .45, r1 - .2; m.tube([(s * rw * .62, ztop(z) + (.055 if 0 < i < 4 else .0) - .01, z) for i, z in enumerate(np.linspace(z0_, z1_, 5))], .015, 6, f['deckm'], '#8a5a34')
    # Pulpits, stanchions and their wires.
    if not m.far:
        st = [.16, .30, .44, .58, .72, .86]; hgt = .58; q = lambda t, y: H.edge(t, .06, y)
        for _ in m.sides():
            for t in st: m.tube([q(t, .0), q(t, hgt)], .012, 5, f['spar'], STEEL, cast=False)
            for y in (hgt, hgt * .52): m.tube([q(t, y) for t in (.055, *st, .955)], .0055, 3, f['line'], '#9fa4aa', cast=False)
            m.tube([q(.10, 0), q(.055, hgt)], .013, 5, f['spar'], STEEL, cast=False); m.tube([q(.955, 0), q(.955, hgt)], .013, 5, f['spar'], STEEL, cast=False)
        fr = [q(.055, hgt), q(.012, hgt + .03) + V(.10, 0, -.02)]; m.tube(bez(fr + [p * V(-1, 1, 1) for p in fr[::-1]], 8), .013, 5, f['spar'], STEEL, cast=False)
        bk = [q(.955, hgt), q(.995, hgt)]; m.tube(rounded3([bk[0], bk[1], bk[1] * V(-1, 1, 1), bk[0] * V(-1, 1, 1)], .12, 3), .013, 5, f['spar'], STEEL, cast=False)
        # the wheel on its pedestal, an anchor on the bow roller, a horseshoe buoy, fairleads
        z = c1 - .55; m.tube([(0, yb - d, z), (0, yb + .38, z)], .05, 8, cm, f['cabincol']); m.tube([V(.34 * math.cos(a), yb + .30 + .34 * math.sin(a), z + .10) for a in np.linspace(0, 2 * math.pi, m.n(8, 19, 33))[:-1]], .012, 5, f['spar'], STEEL, closed=True)
        for a in (.5, 1.55, 2.6, 3.65, 4.7, 5.75): m.tube([(0, yb + .30, z + .10), (.34 * math.cos(a), yb + .30 + .34 * math.sin(a), z + .10)], .006, 3, f['spar'], STEEL)
        z = f['z0']; m.box((0, H.s(0) + .05, z + .10), (.11, .05, .42), f['spar'], STEEL, bevel=.01); m.tube([(0, H.s(0) + .10, z + .30), (0, H.s(0) + .08, z - .06), (0, H.s(0) - .10, z - .02 + .04)], .018, 6, f['spar'], '#8e9399'); m.prism([(-.12, 0), (.12, 0), (.03, .20), (-.03, .20)], -.01, .01, f['spar'], '#8e9399', axis=unit(V(0, .5, -1)), at=(0, H.s(0) - .19, z + .03))
        m.tube([q(.90, .34) + V(.03, 0, 0) + V(0, .15 * math.cos(a), .15 * math.sin(a)) for a in np.linspace(.5, 5.8, 11)], .045, 6, f['line'], '#d9641e')
    # The rig.
    mz, mt_, bz, by = f['mast'], f['top'], f['boomz'], f['boomy']; foot = ztop(mz) if r0 < mz < r1 else dy(mz)
    m.tube([(0, foot, mz), (0, lerp(foot, mt_, .7), mz + .02), (0, mt_, mz + .06)], [.075, .072, .05], m.n(4, 10, 16), f['spar'], '#c9cdd2'); m.tube([(0, by, mz + .10), (0, by, bz)], .058, m.n(4, 8, 12), f['spar'], '#c9cdd2', flat=1.25)
    wire = lambda a, b, r=.0075: m.tube([a, b], r if not m.far else .014, 3, f['line'], '#4b4f55', cast=False, caps=False)
    head = V(0, mt_ - .08, mz + .05); bow = V(0, H.s(0) + .08, f['z0'] + .12); stern = V(0, H.s(1) + .05, H.edge(1)[2] - .05)
    wire(head, stern); wire(head * V(1, .985, 1), bow)
    for _ in m.sides():
        ch = H.edge(T(mz + .15), .10, .02); s1 = [(V(sw, y, mz + .14)) for sw, y in ((.62, lerp(foot, mt_, .40)), (.46, lerp(foot, mt_, .70)))]
        wire(ch, s1[0]); wire(s1[0], s1[1]); wire(s1[1], head)
        if m.far: continue
        wire(ch + V(0, 0, .35), V(.05, s1[0][1] - .08, mz)); wire(ch + V(0, 0, -.35), V(.05, s1[0][1] - .08, mz)); wire(s1[0], V(.05, s1[1][1] - .05, mz))
        for p in s1: m.tube([(0, p[1] - .03, mz), p], [.028, .016], 6, f['spar'], '#c9cdd2')
    if not m.far:
        m.tube([(0, by - .05, mz + 1.0), (0, foot + .08, mz + .12)], .020, 6, f['spar'], '#54575c'); wire(V(0, by - .06, bz - .25), V(0, yb + .10, min(c1, bz) - .2), .012); wire(V(0, by - .06, bz - .32), V(.05, yb + .10, min(c1, bz) - .3), .012)
        m.tube([(0, mt_, mz + .06), (0, mt_ + .20, mz + .06)], .006, 4, f['line'], '#2b2d31'); m.box((0, mt_ + .02, mz + .02), (.02, .015, .26), f['line'], '#2b2d31'); m.lathe([(0, .03), (.06, .03), (.07, 0)], 8, f['line'], '#e9e6dc', at=(0, mt_, mz + .02), flip=False)
        m.tube([(-.09, lerp(foot, mt_, .55), mz - .06), (-.09, lerp(foot, mt_, .55) + .36, mz - .06)], .0, 3, f['line'], WHITE) if False else None
    if f['sails']: sails(m, f, V(0, by + .10, mz + .10), V(0, by + .10, bz + .02), V(0, mt_ - .25, mz + .12), bow + V(0, .16, .12), V(0, lerp(foot, mt_, .90), mz + .0), H, dy)
    else:   # the mainsail flaked on the boom under its cover; the jib rolled on its stay
        n = m.n(4, 14, 24); g = []
        for i in range(n + 1):
            t = i / n; z = lerp(mz + .08, bz - .06, t); hh = lerp(.40, .17, t ** .7); ww = lerp(.135, .085, t); sag = .02 * math.sin(t * 25) * (0 if m.far else 1)
            g.append([V(x * ww, by + .02 + y * (hh + sag) - (.05 if y == 0 else 0), z) for x, y in ([(0, 0), (.75, .05), (1, .35), (.62, .78), (.12, 1.0), (-.12, 1.0), (-.62, .78), (-1, .35), (-.75, .05)] if not m.far else [(-1, 0), (1, 0), (.5, 1), (-.5, 1)])])
        m.grid(g, f['stripe'], '#f0f0f0', closed_v=True, cap=(True, True), crease=60)
        if not m.far: [m.tube([V(x * .15 * lerp(1, .66, t), by + .02 + y, lerp(mz + .1, bz - .1, t)) for x, y in ((0, -.09), (.98, .14 - .06 * t), (.66, .80 * lerp(.42, .19, t ** .7)), (0, 1.02 * lerp(.42, .19, t ** .7)), (-.66, .80 * lerp(.42, .19, t ** .7)), (-.98, .14 - .06 * t))], .008, 4, f['line'], '#e6e2d6', closed=True) for t in (.1, .3, .5, .7, .9)]
        a_, b_ = bow + V(0, .22, .06), V(0, lerp(foot, mt_, .93), mz + .02) ; m.tube([lerp(a_, b_, t) for t in (0, .06, .3, .6, .9, 1)], [.03, .058, .062, .05, .035, .015], m.n(4, 8, 12), f['line'], '#e9e4d8'); m.tube([lerp(a_, b_, .0), lerp(a_, b_, .012)], .075, m.n(4, 10, 14), f['spar'], '#54575c')
    return dict(reach=1.1, strength=.7)


def rounded3(p, r, seg):
    from vehicles_land import rounded3 as q
    return q(p, r, seg)


def sails(m, f, tack, clew, head, jt, jh, H, dy):
    CLOTH = '#f6f2e6'; nu, nv = m.n((3, 2), (12, 8), (22, 14))
    def sheet(tack, clew, head, belly, roach, foot, side, mat='sail', top=.03):
        G = []
        for i in range(nu + 1):
            t = i / nu; a = lerp(tack, head, t); b = lerp(clew, head, t) + V(0, 0, top * t); b = b + unit(b - a) * roach * math.sin(math.pi * min(1, t * 1.02)) * 1.0; r = []
            for j in range(nv + 1):
                u = j / nv; p = lerp(a, b, u); w = np.linalg.norm(b - a); p = p + X * side * belly * w * (math.sin(math.pi * u ** .72)) * (1 - .25 * t); p = p - Y * foot * math.sin(math.pi * u) * (1 - t) ** 3; p = p + X * side * .10 * w * u * t; r.append(p)
            G.append(r)
        m.plate(G, .014, mat, lambda i, j: CLOTH if m.far or i % 2 else '#efeadb', ao=.6, crease=75)
        return G
    G = sheet(tack, clew, head, .085, .30, .06, 1); J = sheet(jt, jt + V(0, .25, 4.85 - .72 + (jt[2] * 0)) if False else V(.0, jt[1] + .45, jh[2] + .25), jh, .11, -.06, .10, 1)
    if m.far: return
    for g, bat in ((G, True), (J, False)):
        nrm = lambda i, j: unit(np.cross(g[min(i + 1, nu)][j] - g[max(i - 1, 0)][j], g[i][min(j + 1, nv)] - g[i][max(j - 1, 0)]))
        step = 2 if not m.hi else 3
        for i in range(step, nu, step):
            for s in (1, -1): m.ribbon([g[i][j] for j in range(nv + 1)], [nrm(i, j) * s for j in range(nv + 1)], .022, 'sail', '#cfc9b8', off=.0095)
        for s in (1, -1): m.ribbon([g[i][nv] - unit(g[i][nv] - g[i][0]) * .035 for i in range(nu)], [nrm(i, nv - 1) * s for i in range(nu)], .06, 'sail', '#dcd6c4', off=.0095); m.ribbon([g[i][0] + unit(g[i][nv] - g[i][0]) * .03 for i in range(nu)], [nrm(i, 1) * s for i in range(nu)], .06, 'sail', '#dcd6c4', off=.0095)
    i, j = nu * 3 // 5, nv // 2 ; p = G[i][j]; n = unit(np.cross(G[i + 1][j] - G[i - 1][j], G[i][j + 1] - G[i][j - 1])); n = n if n[0] > 0 else -n
    for s in (1, -1): up = unit(Y - n * n[1]); side = np.cross(up, n * s); k = len(m.F); m.text('V 27', p + n * s * .022, np.column_stack([side, up, n * s]), .52, 'boot', '#1f3a5f', weight=.11); m.lay(k, 'sail', n * s, .006)


# --- The paddle steamer that serves the islands ---
def steamer(m):
    WHT, NAVY, RED, TEAK, GLASS = '#f1efe8', '#23272e', '#a02a20', '#c49a63', '#27323b'; HM, SM = 'plating', 'superstructure'
    H = Hull(-24.0, 23.9, [(0, .05), (.06, .75), (.16, 1.95), (.30, 2.95), (.45, 3.3), (.62, 3.3), (.80, 3.0), (.92, 2.35), (1, 1.55)], [(0, 3.95), (.12, 3.30), (.30, 2.80), (.55, 2.62), (.80, 2.72), (1, 3.10)], [(0, .2), (.04, -.45), (.12, -.6), (.85, -.6), (.95, .1), (1, .9)], rake=1.3, counter=.9, bilge=3.4)
    ts = m.n([0, .06, .16, .32, .5, .7, .9, 1], [0, .02, .05, .09, .14, .20, .27, .35, .45, .55, .65, .75, .84, .91, .96, 1], [0, .01, .025, .045, .07, .10, .135, .17, .21, .25, .30, .35, .41, .47, .53, .59, .65, .71, .77, .82, .87, .91, .945, .975, 1])
    ys = m.n([-.2, .95, 1.15], [-.45, -.2, .1, .5, .95, 1.15, '.62', '.86'], [-.5, -.35, -.15, .1, .4, .7, .95, 1.15, '.5', '.62', '.75', '.88']) + ['1.0']; k = [i for i, y in enumerate(ys) if y == 1.15][0]
    G = H.skin(m, ts, ys, lambda i, j: HM if j < k else SM, lambda i, j: ('#5a231c' if not m.far and j < 3 else NAVY) if j < k else RED if j == k and False else WHT, crease=55)
    e = G[-1]; m.piece([p for p in e] + [p * V(-1, 1, 1) for p in e], [[i, i + 1, len(e) + i + 1, len(e) + i] for i in range(len(e) - 1)], lambda i: HM if i < k else SM, lambda i: NAVY if i < k else WHT, flip=False)
    for _ in m.sides():
        nn = [unit(V(1, 0, -.8 if t < .15 else .3 if t > .9 else 0)) for t in ts]
        m.ribbon([H.at(t, 1.06) for t in ts], nn, .20, SM, RED, off=.012)
        if not m.far:
            m.tube([H.at(t, H.s(t) - .28) for t in ts], .055, 6, SM, WHT); m.tube([H.edge(t, .0, .02) for t in ts], .06, 6, 'deck', '#9a7446')
            for t in np.linspace(.20, .90, m.n(0, 15, 15)):   # portholes in the hull
                if .43 < t < .57: continue
                p = H.at(t, 1.72); m.lathe([(-.02, .17), (.025, .17), (.03, .13)], m.n(6, 14, 20), SM, '#b99a4e', at=p, axis=X, flip=False); m.lathe([(.016, .135), (.018, 0)], m.n(6, 14, 20), 'plain', GLASS, at=p, axis=X, flip=False)
            p = H.at(.055, 2.1) + V(.06, 0, 0); m.tube([p + V(0, .5, 0), p + V(.02, -.2, 0)], .035, 6, HM, '#34373d'); m.tube(bez([p + V(.02, .06, -.30), p + V(.05, -.20, -.12), p + V(.05, -.24, .0), p + V(.05, -.20, .12), p + V(.02, .06, .30)], 8), .04, 6, HM, '#34373d')
    if not m.far:
        for s in (1, -1):
            f = V(s, 1, 1); d = unit(H.at(.055, 2.6) - H.at(.095, 2.6)) * f; e = d * s; m.text('LADY OF VELORA', (H.at(.075, 2.62) + V(.045, 0, 0)) * f, np.column_stack([e, unit(np.cross(np.cross(e, Y), e)), unit(np.cross(e, Y))]), .24, 'plain', '#2a2c33', w=2.7)
            m.text('VELORA', (s * 5.205, 1.89, .1), np.column_stack([-Z * s, Y, X * s]), .13, 'plain', '#23272e', w=.52)
    # The main deck, then the saloon with its windows under the promenade deck.
    n = lambda t: H.edge(t, .06, -.75)
    g = [[n(t) * V(-1, 1, 1), n(t)] for t in ts]; m.grid(g, 'deck', TEAK, flip=True)
    for _ in m.sides(): m.grid([[n(t) , H.edge(t, .06, 0)] for t in ts], SM, '#dedcd4', flip=True, crease=70)
    PY, z0, z1 = 4.22, -13.2, 15.4; fl = 1.95
    sal = [(-2.0, z0), (2.0, z0), (2.62, z0 + 1.6), (2.62, z1 - 1.0), (1.9, z1), (-1.9, z1), (-2.62, z1 - 1.0), (-2.62, z0 + 1.6)]
    m.prism([(-x, z) for x, z in sal], fl, PY - .1, SM, WHT, axis=Y, up=-Z, crease=30) if False else m.piece([V(x, y, z) for y in (fl, PY) for x, z in sal], [[i, (i + 1) % 8, 8 + (i + 1) % 8, 8 + i] for i in range(8)], SM, WHT, crease=30)
    def window(c, n_, w, h, arch=False):
        R = np.column_stack([np.cross(Y, n_), Y, n_])
        with m.at(c, R):
            m.piece([V(x * w / 2, y * h / 2, .012) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [[0, 1, 2, 3]], 'plain', [GLASS, GLASS, '#3d4c58', '#3d4c58'] if False else (lambda i: [GLASS, GLASS, '#46565f', '#46565f']), flip=False, ao=.4)
            if not m.far:
                q = [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]
                for a, b in zip(q, q[1:] + q[:1]): d = V(b[0] - a[0], b[1] - a[1], 0); m.box(V((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, .02), (abs(d[0]) + .07, abs(d[1]) + .07, .05) if False else (max(abs(d[0]) + .07, .07), max(abs(d[1]) - .07, .07), .05), SM, '#a87a48', cast=False)
                if m.hi: m.box((0, h * .18, .02), (w - .05, .035, .03), SM, '#a87a48', cast=False)
    ws = [z for z in np.linspace(-10.7, 13.4, m.n(9, 17, 17)) if abs(z - .1) > 3.2]
    for z in ws:
        for s in (-1, 1): window(V(s * 2.62, 3.38, z), X * s, 1.02 if not m.far else 1.9, .82)
    for x in (-1.0, 0, 1.0): window(V(x, 3.38, z0), -Z, .72, .82); window(V(x, 3.38, z1), Z, .72, .82)
    if not m.far:
        for s in (-1, 1): m.box((s * 2.63, fl + 1.0, -3.4 + .0), (.05, 1.95, .85), SM, '#8a5a34', bevel=.01); m.box((s * 2.66, 3.40, -3.4), (.02, .5, .5), 'plain', GLASS); m.ribbon([(s * 2.625, 2.86, z0 + 1.6), (s * 2.625, 2.86, z1 - 1.0)], [X * s] * 2, .05, SM, '#c9a24a', off=.006)
    prom = [(-2.2, z0 - .7), (2.2, z0 - .7), (3.25, z0 + 1.3), (3.25, z1 - .6), (2.3, z1 + .6), (-2.3, z1 + .6), (-3.25, z1 - .6), (-3.25, z0 + 1.3)]
    m.prism([(x, -z) for x, z in prom], PY - .09, PY, SM, WHT, axis=Y, up=-Z) ; m.piece([V(x * .985, PY + .004, z * .995) for x, z in prom], [list(range(8))[::-1]], 'deck', TEAK, flip=False)
    if not m.far:
        for _ in m.sides(): [m.tube([(3.12, fl - .02, z), (3.12, PY - .08, z)], .035, 6, SM, WHT, caps=False) for z in np.linspace(z0 + 1.6, z1 - 1.0, 14) if abs(z) > 2.7]
    hp = [V(x * .97, PY, z * .985 + (0)) for x, z in prom]; q = [hp[i] for i in range(8)]
    m.rail(q, 1.05, SM, WHT, every=m.n(4.5, 1.5, 1.15), bars=m.n(2, 3, 4), r=.022 if not m.far else .04, closed=True)
    for a, b in ((.012, .20), (.86, .995)):    # and round the bow and the stern
        for s in (-1, 1): m.rail([H.edge(t, .06, 0) * V(s, 1, 1) for t in np.linspace(a, b, m.n(3, 6, 10))], .62, SM, WHT, every=m.n(5, 1.4, 1.0), bars=m.n(2, 2, 3), r=.02 if not m.far else .035)
    e0 = H.edge(.995, .06, 0); m.rail([e0 * V(-1, 1, 1), e0], .62, SM, WHT, every=.9, bars=2, r=.02)
    # Paddle boxes, their fans of slats, and the wheels turning under them.
    cy, R0 = 1.55, 2.45; na = m.n(8, 20, 32); A = np.linspace(-8, 188, na + 1); x0, x1 = 3.15, 5.08
    arc = lambda r, x: [V(x, cy + r * math.sin(math.radians(a)), .1 + r * math.cos(math.radians(a))) for a in A]
    for _ in m.sides():
        m.grid([arc(R0, x0), arc(R0, x1)], SM, WHT, flip=True, crease=40)
        m.grid([arc(R0, x1), arc(R0 * .80, x1), arc(R0 * .77, x1 - .04), arc(R0 * .36, x1 - .04)], SM, lambda i, j: WHT if i != 2 else ('#e9e6dc' if j % 2 else '#d5d1c4'), flip=True, crease=20)
        m.grid([arc(R0 * .36, x1 - .04), arc(R0 * .33, x1 + .02), arc(.001, x1 + .02)], SM, NAVY, flip=True, crease=40)
        m.tube(arc(R0 + .02, x1), .075, m.n(3, 6, 10), SM, RED, caps=True)
        m.box(((x0 + x1) / 2, cy - .36, .1), (x1 - x0 + .1, .16, 5.6), SM, WHT, bevel=.03); m.box((4.0, PY - .08, .1), (2.05, .12, 1.7), SM, WHT)
        m.piece([V(3.0, 2.2, z) for z in (-2.9, 2.9)] + [V(5.05, 1.35, z) for z in (-2.3, 2.6)], [[0, 1, 3, 2]], SM, WHT) if False else None
        m.box((x1 - .07, cy - .16, .1), (.05, .42, 4.7), SM, WHT)
        if not m.far:
            for i in range(1, na, 2 if not m.hi else 3): a = math.radians(A[i]); m.tube([V(x1 - .02, cy + r * math.sin(a), .1 + r * math.cos(a)) for r in (R0 * .36, R0 * .78)], .032, 4, SM, NAVY, caps=False)
            m.lathe([(0, .42), (.05, .40), (.09, .30), (.10, 0)], 20, SM, '#c9a24a', at=(x1 + .02, cy + .34, .1), axis=X, flip=False)
            with m.at((x0 + .30, cy + .0, .1)):
                nb = m.n(6, 12, 14)
                for x in (.05, 1.30): m.tube([V(x, 1.95 * math.sin(a), 1.95 * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 2 * nb + 1)[:-1]], .045, 4, SM, RED, closed=True, cast=False); [m.tube([(x, 0, 0), V(x, 2.05 * math.sin(a), 2.05 * math.cos(a))], .04, 4, SM, RED, caps=False, cast=False) for a in np.linspace(0, 2 * math.pi, nb + 1)[:-1]]
                for a in np.linspace(0, 2 * math.pi, nb + 1)[:-1]: m.box((.675, 2.0 * math.sin(a), 2.0 * math.cos(a)), (1.42, .62, .05), SM, '#8f3a2c', R=rot(X, -math.degrees(a) + 90), cast=False)
        else: m.lathe([(0, 0), (0, 2.1), (1.4, 2.1), (1.4, 0)], 8, SM, '#7a2a20', at=(x0 + .25, cy, .1), axis=X)
    # The funnel, its steam pipe and whistle; ventilators; skylights and benches.
    with m.at((0, PY, 1.0), rot(X, 5)):
        fr = m.n(8, 24, 36); m.lathe([(0, .95), (.35, .95), (.40, .80), (3.25, .76), (3.25, .80), (3.38, .80), (3.38, .76)], fr, SM, lambda i, j: WHT if i < 2 else '#d9a441', flip=False, crease=35); m.lathe([(3.38, .765), (4.42, .755), (4.42, .82), (4.52, .82), (4.52, .70), (3.6, .66), (3.6, 0)], fr, HM, '#1d1f23', flip=False, crease=35)
        if not m.far:
            m.tube([(0, .3, .98), (0, 4.35, .92)], .065, 8, SM, '#b08d57'); m.lathe([(0, .10), (.12, .11), (.30, .07), (.34, .0)], 12, SM, '#c9a24a', at=(0, 3.0, -.90), flip=False); m.tube([(0, 2.3, -.80), (0, 3.0, -.90)], .03, 6, SM, '#c9a24a')
            for s in (-1, 1): m.tube([(s * .30, .4, 1.0) if False else (s * .20, .4, -.88), (s * .20, 3.3, -.86)], .018, 4, HM, '#2a2c31')
            for y in np.linspace(.6, 3.2, 10): m.tube([(-.20, y, -.87), (.20, y, -.87)], .012, 3, HM, '#2a2c31', caps=False)
    for a in (40, 140, 220, 320):
        a = math.radians(a); m.tube([(.79 * math.cos(a), PY + 3.3, .72 + .79 * math.sin(a)), (2.9 * math.cos(a), PY + .1, .9 + 4.2 * math.sin(a))], .012 if not m.far else .025, 3, HM, '#3a3d43', cast=False, caps=False)
    if not m.far:
        for x, z in ((-1.7, -2.2), (1.7, -2.2), (-1.7, 4.0), (1.7, 4.0)):
            p = V(x, PY, z); m.tube([p, p + V(0, .95, 0), p + V(0, 1.18, -.07), p + V(0, 1.30, -.28)], [.15, .15, .17, .22], m.n(6, 14, 20), SM, WHT); m.lathe([(0, .22), (.07, .27), (.09, .25), (.0, .19), (-.12, 0)], m.n(6, 14, 20), SM, lambda i, j: WHT if i < 2 else RED, at=p + V(0, 1.30, -.27), axis=unit(V(0, .22, -1)), flip=False)
        for z in (6.6, 10.4): m.prism([(-1.0, 0), (1.0, 0), (1.0, .42), (0, .80), (-1.0, .42)], z - 1.2, z + 1.2, SM, '#a87a48', at=(0, PY, 0), bevel=.02); [m.piece([V(s * (1.0 - .04), .455 + PY, z + d - .42), V(s * .06, .795 + PY, z + d - .42), V(s * .06, .795 + PY, z + d + .42), V(s * .96, .455 + PY, z + d + .42)], [[0, 1, 2, 3]], 'plain', GLASS, flip=s < 0) for s in (-1, 1) for d in (-.55, .55)]
        for z in (4.2, 6.0, 7.8, 9.6, 11.4):
            for s in (-1, 1): m.box((s * 2.25, PY + .44, z), (.42, .05, 1.45), 'deck', '#b98a52', cast=True); m.box((s * 2.03, PY + .70, z), (.05, .34, 1.45), 'deck', '#b98a52', R=rot(Z, s * 10)); [m.box((s * 2.22, PY + .22, z + d), (.36, .42, .05), SM, '#e4e2da') for d in (-.55, .55)]
    # The bridge: a house with a curved front, the wheelhouse on it, wings to the ship's sides.
    bz = -9.2; m.box((0, PY + .62 + .43, bz + .9), (3.3, 2.1, 3.4), SM, WHT, bevel=.05); by = PY + 2.1
    m.box((0, by + .05, bz + .5), (6.6, .10, 2.5), SM, WHT); m.piece([V(x, by + .105, z) for x, z in ((-3.25, bz - .7), (-3.25, bz + 1.7), (3.25, bz + 1.7), (3.25, bz - .7))], [[0, 1, 2, 3]], 'deck', TEAK, flip=False)
    if not m.far:
        for s in (-1, 1): window(V(s * 1.655, PY + 1.2, bz + .9), X * s, .8, .7); m.rail([(s * 1.3, by + .10, bz - .7), (s * 3.2, by + .10, bz - .7), (s * 3.2, by + .10, bz + 1.7), (s * 1.3, by + .10, bz + 1.7)], .95, SM, WHT, every=1.1, bars=3, r=.02); m.tube([(s * 3.05, PY, bz + 1.5), (s * 3.05, by, bz + 1.5)], .04, 6, SM, WHT); m.tube([(s * 3.05, PY, bz - .5), (s * 3.05, by, bz - .5)], .04, 6, SM, WHT); m.lathe([(-.08, 0), (-.08, .10), (.08, .10), (.08, 0)], 10, 'plain', '#2a7a4a' if s > 0 else '#b02a20', at=(s * 3.25, by + .75, bz + .3), crease=40)
    nh = m.n(5, 9, 15); wh = [V(1.25 * math.cos(math.radians(a)), 0, bz + .75 - 1.35 * math.sin(math.radians(a))) for a in np.linspace(0, 180, nh)] + [V(-1.25, 0, bz + 1.7), V(1.25, 0, bz + 1.7)]
    ring = lambda y, k_=1: [V(p[0] * k_, by + .1 + y, (p[2] - bz - .5) * k_ + bz + .5) for p in wh]; nw = len(wh)
    m.grid([ring(0), ring(.86)], SM, '#a87a48', closed_v=True, crease=25); m.grid([ring(.86, .985), ring(1.62, .985)], 'plain', lambda i, j: GLASS if j < nh - 1 or j == nh else GLASS, closed_v=True, crease=25); m.grid([ring(1.62), ring(1.80)], SM, WHT, closed_v=True, crease=25); m.grid([ring(1.78, 1.13), ring(1.84, 1.14), ring(1.93, 1.0), ring(2.0, .55)], SM, WHT, closed_v=True, cap=(True, True), crease=50)
    for p, p2 in zip(ring(.84), ring(1.64)): m.box((p + p2) / 2, (.075, .8, .075), SM, '#a87a48', cast=False) if not m.far else None
    if not m.far: m.lathe([(0, .13), (.10, .15), (.24, .15), (.26, 0)], 14, SM, '#c9a24a', at=(0, by + 2.1, bz - .1), axis=Y, flip=False)
    # Masts and their stays, the ensign (Velora's own), the boats in their davits.
    fm = V(0, 3.0, -15.6); m.tube([fm, fm + V(0, 3.0, .15), fm + V(0, 5.7, .30)], [.12, .10, .055], m.n(4, 10, 14), SM, '#b9905c')
    for a, b in ((fm + V(0, 5.5, .29), V(0, 4.1, -23.2)), (fm + V(0, 5.5, .29), V(0, by + 2.0, bz - .3)), (fm + V(0, 5.0, .28), V(2.1, 3.1, -14.6)), (fm + V(0, 5.0, .28), V(-2.1, 3.1, -14.6))): m.tube([a, b], .012 if not m.far else .025, 3, HM, '#3a3d43', cast=False, caps=False)
    fp = V(0, H.s(1), 23.3); m.tube([fp, fp + V(0, 2.1, .5)], .03, m.n(3, 6, 8), SM, '#b9905c')
    m.plate([[fp + V(.06 * math.sin(u * 7) * u, 2.0 - v * .8 - .06 * u, .46 + u * 1.25 - v * .18 * 0) for u in np.linspace(0, 1, m.n(3, 9, 14))] for v in np.linspace(0, 1, 4)], .012, 'plain', lambda i, j: ('#1f5f86', '#f1efe8', '#1f5f86')[i])
    for s in (-1, 1):
        c = V(s * 2.55, PY + 1.35, 12.9); hb = Hull(-1.9, 1.9, [(0, .03), (.2, .48), (.5, .68), (.8, .55), (1, .10)], [(0, .42), (.5, .26), (1, .38)], [(0, -.2), (.2, -.42), (.8, -.42), (1, -.2)], bilge=2.2)
        with m.at(c):
            tt = m.n([0, .25, .5, .75, 1], [0, .06, .16, .3, .5, .7, .84, .94, 1], [0, .03, .08, .15, .24, .35, .5, .65, .76, .85, .92, .97, 1]); hb.skin(m, tt, m.n([-.2, '1.0'], [-.36, -.24, -.08, .08, '1.0'], [-.38, -.30, -.2, -.08, .03, .13, '1.0']), SM, WHT, crease=60)
            m.grid([[hb.edge(t) * V(-1, 1, 1), V(0, hb.s(t) + .16 * min(1, hb.b(t) / .5), hb.edge(t)[2]), hb.edge(t)] for t in tt], SM, '#8f9a8c', flip=True, crease=60)
            if not m.far: [m.tube([hb.edge(t) for t in tt], .03, 5, 'deck', '#8a5a34') for _ in m.sides()]
        for z in (-1.35, 1.35):
            if not m.far: m.tube(bez([(s * 2.0, PY, 12.9 + z), (s * 2.0, PY + 1.7, 12.9 + z), (s * 2.15, PY + 2.15, 12.9 + z), (s * 2.55, PY + 2.25, 12.9 + z)], 9), .05, 7, SM, WHT); m.tube([(s * 2.55, PY + 2.22, 12.9 + z), (s * 2.55, PY + 1.55, 12.9 + z)], .02, 4, SM, '#c9b98e'); m.box((s * 2.35, PY + .47, 12.9 + z * .6), (.8, .9, .10), SM, WHT)
    if not m.far:
        for s in (-1, 1):
            for z in (-6.2, 3.4, 9.0):   # lifebelts on the rail
                m.tube([V(s * 3.21, PY + .55 + .30 * math.sin(a), z + .30 * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 17)[:-1]], .055, 6, 'plain', '#d8542a', closed=True)
        for t, s in ((.10, 1), (.10, -1), (.93, 1), (.93, -1)): p = H.edge(t, .55, -.75) * V(s, 1, 1); bollard(m, p, HM, '#2b2d32', r=.11, h=.5, gap=.5)
        m.lathe([(-.45, .0), (-.45, .26), (-.36, .26), (-.36, .15), (.36, .15), (.36, .26), (.45, .26), (.45, 0)], 14, HM, '#34373d', at=(0, H.s(.09) - .75 + .42, -19.2), crease=30); m.box((0, H.s(.09) - .65, -19.2), (.6, .35, .5), HM, '#34373d')
        m.box((0, H.s(.16) - .55, -16.9), (1.3, .42, 1.3), SM, '#a87a48', bevel=.03)
    return dict(reach=2.4, strength=.7)


# --- A clinker dinghy on its road trailer ---
def trailer(m):
    from vehicles_land import bolt
    from vehicles_rowing import skiff
    with m.at((0, .50, -.08), np.diag([.93, .93, .915])): skiff(m, inner='#d5d1c6')
    from mathutils.bvhtree import BVHTree; from mathutils import Vector
    vs, fs = [], []
    for f in m.F: fs.append(list(range(len(vs), len(vs) + len(f[1])))); vs += [Vector(tuple(p)) for p in f[1]]
    tree = BVHTree.FromPolygons(vs, fs)
    def under(x, z): h = tree.ray_cast(Vector((x, .2, z)), Vector((0, 1, 0))); return h[0][1] if h[0] else .6
    def rim(z): q = [p for p in vs if abs(p[2] - z) < .16]; x = max(abs(p[0]) for p in q); return x, max(p[1] for p in q if abs(p[0]) > x - .12)
    seg = m.n(4, 7, 10); FR = GALV
    # The frame: a drawbar in a V, three cross-beams with rollers, the axle on its springs.
    for _ in m.sides(): m.tube([(.0, .42, -2.55), (.10, .42, -2.30), (.52, .42, -.9), (.56, .42, 1.55)], .034, m.n(4, 4, 8), 'steel', FR); m.box((.60, .36, .51), (.06, .05, .80), 'steel', '#6d7278', bevel=.008) if not m.far else None
    for z in (-1.05, .35, 1.50): m.tube([(-.56, .42, z), (.56, .42, z)], .030, m.n(4, 4, 8), 'steel', FR)
    m.tube([(0, .43, -2.80), (0, .43, -.9)], .036, m.n(4, 4, 8), 'steel', FR); m.tube([(-.80, .30, .51), (.80, .30, .51)], .030, seg, 'steel', '#6d7278')
    for z in ((-1.05, .35, 1.50) if not m.far else ()):
        m.lathe([(-.09, .03), (-.085, .062), (-.02, .040), (.02, .040), (.085, .062), (.09, .03)], 12, 'tread', '#23262a', at=(0, .487, z), axis=X, cap=(True, True), crease=50); [m.box((s * .105, .475, z), (.012, .12, .06), 'steel', FR) for s in (-1, 1)]
    if not m.far:
        for _ in m.sides():   # the bilge chocks, padded
            for z in (-.35, 1.05): zz = z - .05; y = min(under(.34, zz - .18), under(.34, zz + .18), under(.34, zz)); a = math.degrees(math.atan2(under(.39, zz) - under(.29, zz), .10)); m.tube([(.38, .42, zz), (.34, y - .06, zz)], .020, 6, 'steel', FR); m.box((.34, y - .042, zz), (.12, .045, .42), 'timber', '#7d6040', bevel=.010, R=rot(Z, a)); m.box((.34, y - .012, zz), (.12, .014, .42), 'tread', '#3a3d42', R=rot(Z, a)); m.tube([(.38, .42, zz - .16), (.38, .42, zz + .16)], .018, 5, 'steel', FR)
    for s in (-1, 1): wheel_(m, (s * .855, .30, .51), s)
    for _ in m.sides():
        a = [math.radians(t) for t in np.linspace(12, 168, m.n(5, 10, 16))]; xs = m.n([.765, .945], [.765, .785, .925, .945], [.765, .775, .80, .91, .935, .945]); m.plate([[V(x, .30 + (.355 - .012 * (abs(x - .855) > .075)) * math.sin(t), .51 + .355 * math.cos(t)) for x in xs] for t in a], .008, 'steel', '#5a5d62', back='#b7bcc2')
        if not m.far:
            m.tube([(.58, .42, .15), (.78, .43, .17)], .014, 5, 'steel', FR); m.tube([(.58, .42, .86), (.78, .43, .85)], .014, 5, 'steel', FR)
    # The post with its winch and strap, the jockey wheel, the hitch.
    m.tube([(0, .44, -2.12), (0, 1.02, -2.02)], .030, m.n(4, 4, 8), 'steel', FR)
    if not m.far:
        m.box((0, 1.00, -1.945), (.13, .07, .06), 'tread', '#23262a', bevel=.015); m.lathe([(-.05, .0), (-.05, .06), (-.04, .06), (-.04, .032), (.04, .032), (.04, .06), (.05, .06), (.05, 0)], 14, 'steel', '#6d7278', at=(0, .84, -2.10), axis=X, crease=30); m.tube([(.05, .84, -2.10), (.10, .84, -2.10), (.10, .72, -2.14), (.16, .72, -2.14)], .010, 5, 'steel', '#c9ccd0')
        m.ribbon([(0, .87, -2.09), (0, .845, -1.93)], [Y, Y], .045, 'tread', '#c2611f', off=.0); m.tube([(0, .44, -1.72), (0, .62, -1.72)], .02, 5, 'steel', FR)
        for z in (-.62, .95):   # ratchet straps over the boat
            w, h = rim(z); p = [V(.56, .43, z), V(w + .012, h - .05, z), V(w - .01, h + .012, z), V(0, h + .015, z)]; pts = p + [q * V(-1, 1, 1) for q in p[-2::-1]]; nn = [X, X, unit(X + Y), Y, unit(Y - X), -X, -X]; m.ribbon(pts, nn, .045, 'tread', '#c2611f', off=.004); m.ribbon(pts, [-n for n in nn], .045, 'tread', '#8f4716', off=-.004 + .001)
            m.box(p[0] + (p[1] - p[0]) * .45 + V(.014, 0, 0), (.035, .11, .06), 'steel', '#8e9399', bevel=.006)
    m.box((0, .455, -2.80), (.10, .09, .22), 'steel', '#6d7278', bevel=.015); m.ball((0, .45, -2.90), .045, m.n(4, 10, 14), 'steel', '#54585e')
    m.tube([(.13, .19, -2.30), (.13, .72, -2.30)], .022, seg, 'steel', FR); m.lathe([(-.03, .0), (-.03, .07), (-.02, .085), (.02, .085), (.03, .07), (.03, 0)], m.n(6, 16, 22), 'tread', '#23262a', at=(.13, .085, -2.27), axis=X, crease=40)
    if not m.far: m.tube([(.13, .19, -2.30), (.13, .085, -2.27)], .014, 5, 'steel', '#6d7278'); m.box((.06, .43, -2.30), (.12, .07, .07), 'steel', FR, bevel=.008); m.tube([(.13, .74, -2.30), (.13, .77, -2.30), (.21, .77, -2.30), (.21, .82, -2.30)], .010, 5, 'steel', '#6d7278'); m.tube(bez([(0, .50, -2.62), (.06, .58, -2.66), (.09, .62, -2.58)], 5), .012, 5, 'tread', '#23262a')
    # The lighting board across the back.
    m.box((0, .56, 1.86), (1.62, .15, .035), 'steel', '#e2e0d8', bevel=.006); m.tube([(-.45, .42, 1.55), (-.45, .52, 1.84)], .014, 4, 'steel', FR); m.tube([(.45, .42, 1.55), (.45, .52, 1.84)], .014, 4, 'steel', FR)
    if not m.far:
        for s in (-1, 1): m.box((s * .68, .56, 1.885), (.20, .10, .03), 'steel', '#8f1f18', bevel=.008); m.box((s * .54, .56, 1.885), (.06, .10, .03), 'steel', '#c9721c', bevel=.008); m.prism([(-.06, -.05), (.06, -.05), (0, .055)], 0, .006, 'steel', '#b02a20', at=(s * .40, .56, 1.878), axis=Z)
        m.box((0, .56, 1.88), (.50, .105, .008), 'steel', '#e3c542'); m.text('VEL 60', (0, .56, 1.8855), np.eye(3), .066, 'tread', '#151515', w=.4)
    else: [m.box((s * .66, .56, 1.885), (.24, .11, .03), 'steel', '#8f1f18') for s in (-1, 1)]
    return dict(reach=.8, strength=.6, ground=0, dirt=(.05, .5, '#6b5b48', .35, ('steel', 'tread')))
def wheel_(m, c, s): wheel(m, c, .30, .165, .165, tyre='tread', metal='steel', side=s, face='#d2d4d6', cap='#8e9399', rubber='#1c1d20')


CREDIT = ['The boat on it is vehicles_rowing.py\'s.']
YACHT = dict(z0=-4.98, z1=4.52, B=1.60, bow=1.02, mid=.80, aft=.74, K=-.36, rake=.95, wl=.02, hull='hull', boot='boot', stripe='hull', bootcol='#1f3a5f', bootline='#c8402e', stripecol='#1f3a5f', hullcol='#f4f2ec', deckm='deck', deckcol='#c9a26b', marg='#a47c48',
             cabin='cabin', cabincol='#f4f2ec', toe='deck', toecol='#9a6c3c', spar='spar', line='spar', glassm='glass', glasscol='#232c35', well=(1.35, 3.70, .62), deep=.42, roof=(-2.55, 1.32, .84, .46), mast=-1.15, top=12.55, boomz=3.40, boomy=2.05, sails=True)
MOORED = dict(z0=-4.65, z1=3.60, B=1.33, bow=1.42, mid=1.20, aft=1.16, K=-.70, rake=.85, wl=.04, hull='gelcoat', boot='plain', stripe='paint', bootcol='#6a2a24', bootline='#23303f', stripecol='#ffffff', hullcol='#f3f2ec', deckm='boards', deckcol='#c4a47a', marg='#a8875c',
              cabin='gelcoat', cabincol='#f3f2ec', toe='boards', toecol='#94704a', spar='spar', line='plain', glassm='glow', glasscol=(.1025, .1925, .2825), well=(1.15, 2.95, .55), deep=.45, roof=(-2.25, 1.12, .80, .62), mast=-1.40, top=11.40, boomz=2.55, boomy=2.45, sails=False)
MODELS = {
    'barge': (BOATS, barge, ["A Thames lighter: a 30 m steel barge with swim ends, loaded with containers. y 0 is the water."], {}),
    'yacht': (BOATS, sloop, ["A 9.5 m sloop under main and jib. y 0 is the water; her bow to the north (-z)."], {'S': YACHT}),
    'moored-yacht': (BOATS, sloop, ["A sloop at her berth, the mainsail under its cover on the boom. y 0 is the water; her bow to the north (-z)."], {'S': MOORED}),
    'ferry': (BOATS, steamer, ["The islands' paddle steamer, 48 m long. y 0 is the water; her bow to the north (-z)."], {}),
    'boat-on-trailer': (BOATS, trailer, CREDIT, {}),
}
