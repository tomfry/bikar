#!/usr/bin/env python3
"""Bikar's village houses: Content/Base/models/houses/<house>-<form>-<roof>.obj, with their .hi and .far versions.

  python3 Tools/models/gen/houses.py [name-part ...]   (no names: all 92; full, .hi and .far of each; --seats: build/houses/seating.json too)
  python3 Tools/models/gen/houses.py --lite            (600-800 triangle fallbacks, into build/houses)

Each house is laid out once, from its size, and built for each family of roofs (FAM) in each form of roof, in a fixed
plot (the walls' extent, `paint-wall...`, is the plot: checked against PLOT below), its front to -z,
its footings 4.5 m below its floor where it stands on a slope. Shops keep the places of their signs
(villages.json's `shops`) clear: SIGN. The parts are houses_kit.py's."""
import json, os, sys, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import houses_kit as kit
from houses_kit import *
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../Content/Base/models/houses')
DARK = '#423429'
TIMBER, DECK, RAIL = '#6a4e36', '#8a6a48', '#7a4e2c'

class Fam:
    def __init__(s, name, sh, sur, soc, pitch, o): s.name, s.sh, s.sur, s.soc, s.pitch, s.o = name, sh, sur, soc, pitch, o; s.low = name.startswith('low')
FAM = {f.name: f for f in (Fam('low', 1, 1, 1, .35, .4), Fam('low-plain', 1, 0, 0, .33, .3), Fam('steep', 0, 1, 0, .85, .35),
                           Fam('steep-plain', 0, 0, 1, .9, .4), Fam('mid', 1, 0, 0, .575, .2), Fam('wide', 1, 0, 1, .525, 1.2))}
RED, PINK, MIX, WARM = ['#c22a2e', '#d8443c'], ['#d95a8a', '#e88aa8'], ['#d8506a', '#f0a03c', '#f2ead8'], ['#f08a3a', '#e8c040']

def shut(f): return 'paint-shutter' if f.sh else None
def leaf(f): return ('paint-shutter', .85) if f.sh else ('plain', DARK)

def roof(m, cx, cz, W, D, y, f, form, axis='x', wallm='paint-wall', ends=None, holes=(), gut=True, both=False):
    """The family's roof over a block, its walls carried up to it, gables and all. axis: which way a gable's ridge runs.
    Returns the height of its surface over a point (for a chimney's lead)."""
    F = sides(cx, cz, W, D)
    if form == 'flat':
        parapet(m, cx, cz, W, D, y, 'paint-wall-wf'); return lambda x, z: y+.08
    al, span = (W, D) if axis == 'x' else (D, W)
    if form == 'hip':
        rise = f.pitch*D/2
        r = hiproof(m, cx, cz, W, D, y, rise, f.o, tiles=f.low); m.eave = r.eave
        if m.L > 1:
            for w, h in zip(F, (W/2, W/2, D/2, D/2)): rafters(m, w, h, r.soff, f.o-.06)
        hw, hd = W/2+f.o, D/2+f.o; top = y+.04+rise; e = r.eave; k = min(hw, hd)
        return lambda x, z: min(top, e+(top-e)*min(hw-abs(x-cx), hd-abs(z-cz))/k)
    rise = f.pitch*span/2
    r = gableroof(m, cx, cz, al, span, y, rise, f.o, axis, edge='paint-trim' if f.name.startswith('steep') else 'paint-roof-rr', edgecol=.97 if f.name.startswith('steep') else .78,
                  tiles=f.low, ends=ends, gut=gut)
    ln = r.under; m.eave = r.eave
    for i in ((2, 3) if axis == 'x' else (0, 1)): gable(m, F[i], wallm, span/2, y, ln, holes if both or i in (0, 2) else ())
    # The side walls' last hand's breadth, up to the roof's underside.
    if ln(span/2) > y+.01 and m.L:
        for i in ((0, 1) if axis == 'x' else (2, 3)): m.face(wallm, [F[i].p(-al/2, y), F[i].p(al/2, y), F[i].p(al/2, ln(span/2)), F[i].p(-al/2, ln(span/2))], .8, F[i].n)
    if m.L > 1:
        for i in ((0, 1) if axis == 'x' else (2, 3)): rafters(m, F[i], al/2, r.eave-.1, f.o-.05)
    return (lambda x, z: r.top(z-cz)) if axis == 'x' else (lambda x, z: r.top(x-cx))

def base(f): return 'paint-socle' if f.soc else 'paint-socle-stone'

def block(m, F, hw, hd, y, holes, f, wallm='paint-wall-wf', top=None, gaps=None, soch=.95, door=None, vents=None):
    """A block's four walls with their openings, standing on a stone footing: the plinth of the families that have one, else a
    course at the floor. door: where its back has a cellar door; vents: the cellar windows of its back and sides."""
    gaps = gaps or [[], [], [], []]; bm = base(f)
    for i, w in enumerate(F):
        h = hw if i < 2 else hd
        t = top if top and ((i < 2) == (top[1] == 'z')) else None
        if m.L == 0 and t: wall(m, w, wallm, -h, h, 0, y, top=t[0])
        else: wall(m, w, wallm, -h, h, 0, y, holes[i], grime(y, eave=1 if t else .84))
        plinth(m, w, bm, -h-.06, h+.06, soch if f.soc else .1, LOW, gaps[i])
    vents = vents or ([hw*.62], [0], [0])
    cellar(m, F[1], -hw*.35 if door is None else door or None, vents[0]); cellar(m, F[2], None, vents[1]); cellar(m, F[3], None, vents[2])

def gline(W, D, y, f, axis):
    """The far version's gable line (its walls run up to the roof in one face)."""
    span = D if axis == 'x' else W; rise = f.pitch*span/2; hs = span/2+f.o
    return (lambda u: y+rise-(rise+.05)*abs(u)/hs-.12, axis)

def pipes(m, F, h, r, o, us=((0, 1), (1, -1))):
    for i, s in us: downpipe(m, F[i], s*(h-.28), m.eave-.08, o+.07)

# ---------------------------------------------------------------- the town's terraces

T = {  # frontage, depth, storeys, a storey's height
    'townhouse-2': (7.2, 8, 2, 3.0915), 'townhouse-3': (7.8, 9, 3, 3.1463), 'townhouse-3w': (10, 10.5, 3, 3.1933), 'townhouse-4w': (10, 10.5, 4, 3.21475),
    'townhouse-2-shop': (7.2, 8, 2, 3.174), 'townhouse-3-shop': (7.8, 9, 3, 3.284), 'townhouse-3w-shop': (10, 10.5, 3, 3.1825)}
SIGN = {'deco-2-shop': (0, 3.45, -4.58, 6.6, .62), 'townhouse-2-shop': (0, 3.45, -4.08, 5.76, .6), 'townhouse-3-shop': (0, 3.45, -4.58, 6, .6), 'townhouse-3w-shop': (0, 3.45, -5.33, 6, .6),
        'alpine-house-shop': (0, 2.05, -5.1, 5, .55), 'timber-house-shop': (0, 3.0, -6.3, 5, .55)}
AWN = {'deco-2-shop': '#e8667a', 'townhouse-2-shop': '#2e6fb8', 'townhouse-3-shop': '#c8643a', 'townhouse-3w-shop': '#3a8a5a'}

def townhouse(m, name, f, form):
    W, D, S, fl = T[name]; shop = name.endswith('shop'); L = m.L; F = sides(0, 0, W, D); hw, hd = W/2, D/2
    y = S*fl+.3 if not shop else (S-1)*fl+4.25; cols = 2 if W < 7.5 else 3; pitch = W/cols; sh, sur = shut(f), f.sur
    us = [(i-(cols-1)/2)*pitch for i in range(cols)]
    lev = (lambda s: 1.0 if s == 0 else s*fl+.9) if not shop else (lambda s: 3.95+(s-1)*fl+.9)
    # Where the balcony is: over the door or along the front, never on the plain low-roofed three-storey house (its plot has none).
    bal = not (name == 'townhouse-3' and not sur); wide = {'townhouse-2': 1, 'townhouse-3': 1, 'townhouse-3w': 0, 'townhouse-4w': 0}.get(name, 0)
    if name == 'townhouse-2-shop': bal = False
    if name == 'townhouse-3-shop' and not sur: bal = False
    by = (3.95 if shop else fl)+.1; bu, bw = {'townhouse-2': (0, 5.2), 'townhouse-3': (0, 2.4), 'townhouse-3w': (-pitch/2, pitch+1.9), 'townhouse-4w': (0, 2.6),
                                            'townhouse-3-shop': (-pitch/2, pitch+1.9), 'townhouse-3w-shop': (0, 2.6)}.get(name, (0, 2.4))
    doorcol = 0 if cols == 2 else us[1] if W < 8 else us[2]
    front, back, left, right = [], [], [], []; W1 = []
    for s in range(S):
        for u in us:
            if s == 0 and (shop or (cols == 3 and u == doorcol)): continue
            french = bal and s == 1 and abs(u-bu) < bw/2-.3
            y0, h = (by+.2, lev(s)+1.35-by-.2) if french else (lev(s), 1.45 if s == 0 else 1.35 if s < S-1 or S < 3 else 1.15)
            W1.append((F[0], u, y0, .92, h, dict(shut=sh, sur=sur, french=french, bars=(1, 2 if french else 1)))); front.append(hole(u, y0, .92, h))
    fan = .42; dw = 1.1
    if not shop: front.append(hole(doorcol, 0, dw, 2.2+fan))
    # The back: a kitchen door, plain windows, a small one on the stairs.
    bus = [-W*.27, W*.27]
    for s in range(S):
        yy = lev(s) if s or not shop else 1.0
        for i, u in enumerate(bus):
            W1.append((F[1], u, yy, .9, 1.25, dict(shut=sh, sur=sur, lintel=None if sur else ('paint-trim', .85)))); back.append(hole(u, yy, .9, 1.25))
        if s: q = yy-fl*.42; W1.append((F[1], .1, q, .5, .75, dict(bars=(0, 1), sur=sur, lintel=None if sur else ('paint-trim', .85), laid=True))) if L else None; back += [hole(.1, q, .5, .75)] if L != 1 else []
    # A side wall's own: a shop's old painted sign on one, a creeper up one house in three, a pipe down the other.
    n = sum(map(ord, name+f.name+form)); ghost = 2+n % 2 if shop and f.name in ('low', 'low-plain') else None; green = 3-n % 2 if n % 3 == 0 else None
    for i, hs in ((2, left), (3, right)):
        for s in range(1, S):
            u = hd*(.35 if i == 2 else -.3); W1.append((F[i], u, lev(s), .75, 1.15, dict(shut=sh, sur=sur, lintel=None if sur else ('paint-trim', .85)))); hs.append(hole(u, lev(s), .75, 1.15))
        # The other end of it, and downstairs: what's seen coming up the street. Openings in the hi one, laid on in the full.
        for s in range(S if L else 0):
            o = 1 if i == 2 else -1
            for u in (-hd*.42*o, hd*.5*o) if s == 0 else (-hd*.42*o,):
                if s and i == ghost or u*o < 0 and i == green: continue
                z = lev(s) if s or not shop else 1.0; W1.append((F[i], u, z, .75, 1.15, dict(shut=sh if s else None, laid=True))); hs += [hole(u, z, .75, 1.15)] if L > 1 else []
    end = None if form != 'gable' else gline(W, D, y, f, 'x')
    if shop:
        a = .43*W; dc = .3*W; gl = (-.4*W, .3*W-.85); front += [(gl[0], gl[1], .62, 2.62), (dc-.5, dc+.5, 0, 2.62)]
    gaps = [[(h[0], h[1]) for h in front if h[2] == 0]+([(-a-.02, a+.02)] if shop else []), [(h[0], h[1]) for h in back if h[2] == 0], [], []]
    if shop: gaps[0] = [(-a-.02, a+.02)]
    block(m, F, hw, hd, y, [front, back, left, right], f, top=end, gaps=gaps)
    for w, u, y0, ww, h, k in W1: window(m, w, u, y0, ww, h, 'paint-wall-wf', **k)
    lf = leaf(f)
    if shop: steps(m, F[0], .3*W, -1, base(f))
    else: steps(m, F[0], doorcol, 1 if doorcol < 1 else -1, base(f))
    if not shop:
        door(m, F[0], doorcol, dw, 2.2, 'paint-wall-wf', *lf, sur=sur, fan=fan)
        lantern(m, F[0], doorcol+.82, 2.05)
    if (sur or shop) and L: band(m, [(F[i], (hw, hw, hd, hd)[i]) for i in (0, 2, 3)], 'paint-trim', *((4.05, 4.25) if shop else (fl+.06, fl+.24)), .07)
    if L and sur: band(m, [(F[i], (hw, hw, hd, hd)[i]) for i in ((0, 2, 3) if L == 1 else range(4))], 'paint-trim', y-.32, y-.14, .1, .97)
    if sur:
        for i, h in ((0, hw), (1, hw), (2, hd), (3, hd)):
            for s in (-1, 1): quoins(m, F[i], s*h, s, 1.0 if f.soc and not (shop and i == 0) else 4.3 if shop and i == 0 else .1, y-.34)
    if bal: balcony(m, F[0], bu, bw, by, 'paint-socle-none' if f.soc else 'paint-wall-none', blooms=[RED, PINK, WARM, MIX][len(name+f.name) % 4], knee=.24 if shop else .45)
    top = roof(m, 0, 0, W, D, y, f, form)
    for i, F2 in ((2, F[2]), (3, F[3])):
        o = 1 if i == 2 else -1
        if i == ghost: bikesign(m, F2, -1.25*o, 4.45, 2.6, 2.2)
        if i != green: wallside(m, F2, i, (n+i) % 3, n)
        else: creeper(m, F2, *sorted((-hd*.85*o, -hd*.1*o)), y-.6, n)
    if form != 'flat': pipes(m, F, hw, y, f.o)
    elif L: downpipe(m, F[1], hw-.3, y+.2, .1)
    rise = .55 if form == 'flat' else f.pitch*D/2; cx = -W*.27 if len(f.name) % 2 else W*.24; cz = D*.2
    chimney(m, cx, cz, y+(rise*.4 if form != 'flat' else 0), y+rise+1.1, .7, flash=top(cx, cz))
    if L > 1: c2 = -cx*1.05; chimney(m, c2, D*.12, y+(rise*.4 if form != 'flat' else 0), y+rise+.75, .55, pots=1, flash=top(c2, D*.12))
    if shop: shopfront(m, F[0], W, a, gl, dc, f, name);
    if shop:
        with m.stand(-.3*W, -hd-2.6): cafeset(m, (-.3*W, 0, -hd-2.6))
    # The back's own things: a soil pipe between the stairs' windows and the bedrooms', washing under a window upstairs.
    soilpipe(m, F[1], -W*.27*.33-.05, lev(S-1)+1.5, [lev(s)+.3 for s in range(1, S)])
    n = sum(map(ord, name+f.name+form)); washing(m, F[1], bus[n % 2], lev(1 if S < 3 or n % 3 else 2)-.2, 1.5, n)
    if L > 1:  # the kitchen's vent and the meter box, on the back
        fbox(m, F[1], 'plain', W*.045, W*.045+.42, 1.1, 1.7, 0, .14, '#a7a49a')

@plain
def shopfront(m, F, W, a, gl, dc, f, name):
    """A painted timber shopfront: pilasters, a panelled riser, tall lights with a transom, a glazed door, the fascia the
    name goes on (kept flat and clear), a cornice, a striped awning."""
    J, k = ('paint-shutter', .8) if f.sh else ('plain', '#2f4238'); P = F.p; L = m.L
    s = (lambda q: k*q) if not isinstance(k, str) else (lambda q: tuple(x*q for x in hexc(k)))
    d0, d1 = dc-.5, dc+.5
    if L == 0:
        m.face(J, [P(-a, 0, .03), P(a, 0, .03), P(a, 3.8, .03), P(-a, 3.8, .03)], s(.9), F.n)
        for x0, x1 in (gl, (d0+.1, d1-.1)): m.face('windows', [P(x0, .62, .05), P(x1, .62, .05), P(x1, 2.62, .05), P(x0, 2.62, .05)], GLASS, F.n, FLAT)
    else:
        q = -.12
        for u0, u1 in ((-a, gl[0]), (gl[1], d0), (d1, a)):
            fbox(m, F, J, u0, u1, 0, 3.05, 0, .06, [s(.8), s(.8), s(1), s(1)], 'bo')
            fbox(m, F, J, u0-.02, u1+.02, 0, .22, 0, .09, s(.85), 'bo'); fbox(m, F, J, u0-.02, u1+.02, 2.86, 3.02, 0, .1, s(1), 'b')
        fbox(m, F, J, gl[0], gl[1], 0, .6, 0, .04, s(.85), 'bolr'); fbox(m, F, J, gl[0], gl[1], .58, .66, q, .11, s(1), 'blr')
        for u0, u1 in (gl, (d0, d1)): fbox(m, F, J, u0, u1, 2.62, 3.05, 0, .05, s(.95), 'blr'); m.face(J, [P(u0, 2.62, .05), P(u1, 2.62, .05), P(u1, 2.62, q), P(u0, 2.62, q)], s(.5), (0, -1, 0))
        n = max(2, round((gl[1]-gl[0])/1.15)); pw = (gl[1]-gl[0])/n
        for i in range(n):  # the riser's panels, the lights over them
            x0, x1 = gl[0]+pw*i, gl[0]+pw*(i+1)
            m.face(J, [P(x0+.12, .12, .045), P(x1-.12, .12, .045), P(x1-.12, .5, .045), P(x0+.12, .5, .045)], s(.62), F.n)
            m.face('windows', [P(x0, .66, q), P(x1, .66, q), P(x1, 2.62, q), P(x0, 2.62, q)], GLASS, F.n, FLAT)
            if i: fbox(m, F, J, x0-.03, x0+.03, .66, 2.62, q, .02, s(.95), 'bto')
        fbox(m, F, J, gl[0], gl[1], 2.16, 2.22, q, .01, s(.95), 'blr')
        for x, o in ((gl[0], F.u), (gl[1], mul(F.u, -1)), (d0, F.u), (d1, mul(F.u, -1))): m.face(J, [P(x, 0 if x in (d0, d1) else .62, 0), P(x, 2.62, 0), P(x, 2.62, q), P(x, 0 if x in (d0, d1) else .62, q)], s(.6), o)
        if L > 1:
            for i in range(n):
                x0, x1 = gl[0]+pw*i, gl[0]+pw*(i+1)
                for x, w, e in ((x0, .05, 'l'), (x1-.05, .05, 'r')): fbox(m, F, J, x, x+w, .66, 2.62, q, q+.04, s(.9), 'bto'+e)
                fbox(m, F, J, x0+.09, x1-.09, .09, .12, .04, .055, s(1.05), 'b'); fbox(m, F, J, x0+.09, x1-.09, .5, .53, .04, .055, s(1.05), 'b')
        door(m, F, dc, 1.0, 2.2, J, J, k, glass=True, depth=.12); fbox(m, F, J, d0, d1, 2.2, 2.27, q, 0, s(.95), 'blro')
        m.face('windows', [P(d0, 2.27, q+.01), P(d1, 2.27, q+.01), P(d1, 2.62, q+.01), P(d0, 2.62, q+.01)], GLASS, F.n, FLAT)
        fbox(m, F, J, -a, a, 3.05, 3.82, 0, .05, s(.6), 'b')            # the fascia: SIGN lies 3 cm in front of it
        fbox(m, F, J, -a-.06, a+.06, 3.82, 3.9, 0, .2, s(1), 'b'); fbox(m, F, J, -a-.02, a+.02, 3.77, 3.82, 0, .13, s(.9), 'bt')
        for u in (-a, a-.16): fbox(m, F, J, u, u+.16, 3.03, 3.77, 0, .16, s(.95), 'b')
    lantern(m, F, d1+.12, 2.3); n = max(8, round(.86*W/.55)); awning(m, F, -.43*W, .43*W, 2.9, 1.65, .7, (AWN[name], '#f1efe8'), n-(n+1) % 2)

def deco(m, name, f, form):
    """A seaside front of the 1930s, as a coast road kept them into the 1980s: a stepped parapet with three fins up its
    middle, ledges shading its windows and speed lines round the corner."""
    W, D, y = 9, 9, 6.9; hw, hd = W/2, D/2; F = sides(0, 0, W, D); L = m.L; shop = name.endswith('shop'); sh, mat = shut(f), 'paint-wall-wf'
    a = .43*W; dc = .3*W if shop else 0; gl = (-.4*W, .3*W-.85); up = 4.75
    ws = [(0, u, up, 1.7, 1.3) for u in (-2.85, 2.85)]+[(0, s*.62, up, .7, 1.3) for s in (-1, 1)]
    if not shop: ws += [(0, u, 1.05, 1.7, 1.35) for u in (-2.85, 2.85)]
    ws += [(1, u, yy, .95, 1.25) for u in (-2.5, 2.5) for yy in (1.05, up)]+[(1, 0, 2.9, .5, .8), (2, 3.2, up, .95, 1.2), (3, -3.2, up, .95, 1.2)]+[(i, u, z, .95, 1.2) for i in (2, 3) for u, z in ((-3.2 if i == 2 else 3.2, up), (-3.2, 1.05), (3.2, 1.05))]
    H = [[hole(u, z, w, h) for i, u, z, w, h in ws if i == k] for k in range(4)]
    H[0] += [(gl[0], gl[1], .62, 2.62), (dc-.5, dc+.5, 0, 2.62)] if shop else [hole(0, 0, 1.15, 2.6)]
    block(m, F, hw, hd, y, H, f, gaps=[[(-a-.02, a+.02)] if shop else [(-.575, .575)], [], [], []])
    for i, u, z, w, h in ws:
        window(m, F[i], u, z, w, h, mat, bars=(2 if w > 1 else 0, 1), shut=None)
        if i == 0 and w > 1: fbox(m, F[0], 'paint-trim', u-w/2-.25, u+w/2+.25, z+h+.12, z+h+.24, 0, .5, .97, 'b')
    steps(m, F[0], dc, -1 if shop else 1, base(f))
    if shop: shopfront(m, F[0], W, a, gl, dc, f, name)
    else:
        door(m, F[0], 0, 1.15, 2.2, mat, *leaf(f), fan=.4, glass=True); fbox(m, F[0], 'paint-trim', -1.1, 1.1, 2.85, 3.0, 0, .95, .97, 'b')
        lantern(m, F[0], .95, 2.05)
    sunsetsign(m, F[3], 0, 1.15, 4.2, 4.8); bikesign(m, F[2], 0, 1.6, 4.2, 3.6, ('#e9b48c', '#f0d3a8'), '#3f5566', ('#d9785e', '#e8c27a', '#5fa6a2'))
    parapet(m, 0, 0, W, D, y, mat, top=.5, out=.04)
    if L:  # speed lines round the corners
        for z in (6.38, 6.56, 6.74): band(m, [(F[i], h) for i, h in ((0, hw), (2, hd), (3, hd))], 'paint-trim', z, z+.08, .07)
    A = F[0]
    for w, t in ((2.6, .95), (1.75, 1.45)): fbox(m, A, mat, -w, w, y+(.6 if L else .5), y+t, -.3, .1, [.92, .92, 1, 1], 'o')
    fbox(m, A, 'paint-trim', -1.8, 1.8, y+1.45, y+1.53, -.34, .15, .97, '')
    for u in ((-.26, 0, .26) if L else (0,)): fbox(m, A, 'paint-trim', u-.07, u+.07, 4.3 if shop else 3.05, y+(1.95 if u == 0 else 1.75), 0, .3, [.88, .88, 1, 1], 'b')
    downpipe(m, F[1], hw-.3, y+.2, .1); soilpipe(m, F[1], -.9, up+1.5, [up+.3])

# ---------------------------------------------------------------- villa, cottages, farm

def villa(m, name, f, form):
    """An L of two wings round a terrace under a vine, a garden wall to the road with a gate between cypresses."""
    L = m.L; W, z0, z1 = 10.5, -.92, 4.6; D = z1-z0; cz = (z0+z1)/2; F = sides(0, cz, W, D); hw, hd = W/2, D/2; y = 3.4
    w0, w1, wz0 = .472, 5.197, -4.14; wc = (w0+w1)/2; ww = w1-w0; wd = .46-wz0; G = sides(wc, (wz0+.46)/2, ww, wd); wy = 2.75
    sh, sur = shut(f), f.sur; k = dict(shut=sh, sur=sur)
    front = [(-4.2, 1.0), (-.75, .8)]; du = -2.45
    H = [[hole(u, .95, w, 1.4) for u, w in front]+[hole(du, 0, 1.3, 2.3)], [hole(-3.5, 1, 1, 1.35), hole(0, 1.3, .6, .9), hole(3.4, 1, 1, 1.35)], [hole(.6, 1, 1, 1.35)], [hole(1, 1, 1, 1.35)]]
    end = None if form != 'gable' else gline(W, D, y, f, 'x')
    block(m, F, hw, hd, y, H, f, top=end, gaps=[[(du-.65, du+.65), (w0, w1)], [], [], []], soch=.7, vents=([3.4], [.6], [1]))
    GH = [[hole(0, .95, 1.5, 1.35)], [], [hole(-.7, 1, .7, 1.2)], [hole(-.4, 1, .9, 1.25)]]
    for i in (0, 2, 3):
        t = gline(ww, wd, wy, f, 'z')[0] if i == 0 and form == 'gable' and L == 0 else None
        h = ww/2 if i == 0 else wd/2; a, b = (-h, h) if i == 0 else (-h, h-.5); wall(m, G[i], 'paint-wall-wf', a, b if L else h, 0, wy, GH[i], grime(wy, eave=1 if i == 0 and form == 'gable' else .84), top=t)
        plinth(m, G[i], base(f), a-(.06 if i == 0 else 0), (b if i == 0 else h-1.4)+.06, .7 if f.soc else .1, LOW)
    for u, w in front: window(m, F[0], u, .95, w, 1.4, 'paint-wall-wf', **k)
    window(m, F[1], -3.5, 1, 1, 1.35, 'paint-wall-wf', **k); window(m, F[1], 3.4, 1, 1, 1.35, 'paint-wall-wf', **k); window(m, F[1], 0, 1.3, .6, .9, 'paint-wall-wf', sur=sur); window(m, F[2], .6, 1, 1, 1.35, 'paint-wall-wf', **k); window(m, F[3], 1, 1, 1, 1.35, 'paint-wall-wf', **k)
    window(m, G[0], 0, .95, 1.5, 1.35, 'paint-wall-wf', bars=(2, 1), **k); window(m, G[2], -.7, 1, .7, 1.2, 'paint-wall-wf', sur=sur); window(m, G[3], -.4, 1, .9, 1.25, 'paint-wall-wf', **k)
    door(m, F[0], du, 1.3, 2.3, 'paint-wall-wf', *leaf(f), sur=sur, glass=True); lantern(m, F[0], du+.85, 2.05)
    top = roof(m, 0, cz, W, D, y, f, form)
    if form != 'flat': pipes(m, F, hw, y, f.o, ((0, -1), (1, 1)))
    if form == 'flat': parapet(m, wc, (wz0+.46)/2, ww, wd, wy, 'paint-wall-wf')
    else:
        # The wing's roof runs back into the main wall, its front as the house's.
        z2 = -.92+(1.1 if L else 0)
        roof(m, wc, (wz0+z2)/2, ww, z2-wz0, wy, f, form, axis='z', ends=(f.o, 0))
        if form == 'hip': downpipe(m, G[0], ww/2-.25, m.eave-.08, f.o+.07)
    cx = 2.7; rise = .55 if form == 'flat' else f.pitch*D/2; chimney(m, cx, cz+.9, y+(rise*.3 if form != 'flat' else 0), y+rise+1.0, .7, flash=top(cx, cz+.9))
    soilpipe(m, F[1], .95, 3.0, [2.5])
    # The terrace: paving, a pergola off the house's front, the vine over it, a bench and a pot.
    px0, px1, pz = -4.4, -.85, -3.64
    TF = Wall((0, 0, z0), (1, 0, 0), (0, 0, -1), F[0].flat); T1 = 2.95
    fbox(m, TF, base(f), -5.0, w0, -2.4, -.1, 0, T1, [.74, .74, .95, .95], 'bto'); fbox(m, TF, 'plain', -5.05, w0, -.1, .02, 0, T1+.05, '#aaa294', 'bo')   # the terrace, on its own stone wall
    steps(m, TF, -.9, -1, base(f), d0=T1, w=1.5, dep=.95, door=du)
    if L:
        for x in (px0+.1, px1-.1): box(m, WOOD, (x, 0, pz), (.18, 2.5, .18), DECK, skip='ot'); box(m, 'plain', (x, .02, pz), (.3, .2, .3), '#aaa294')
        for z in (pz, z0-.07): box(m, WOOD, ((px0+px1)/2, 2.5, z), (px1-px0+.3, .16, .12), DECK, skip='')
        n = 9 if L > 1 else 6
        for i in range(n): x = px0+.1+(px1-px0-.2)*i/(n-1); box(m, WOOD, (x, 2.66, (pz+z0)/2-.15), (.08, .1, z0-pz+.3), '#7d5f40', skip='')
        bench(m, (-3.55, .02, -1.35), 1.4)
        for x, z in ((-4.75, -3.6),)+(((.1, -3.6),) if L > 1 else ()):
            lathe(m, 'plain', (x, .02, z), [(.16, 0), (.24, .3), (.27, .34), (.24, .36), (0, .32)], 10 if L > 1 else 7, POT); plants(m, (x-.2, .36, z), (x+.2, .36, z), .42, .42, PINK, .14)
    else:
        for x in (px0+.1, px1-.1): box(m, 'plain', (x, 0, pz), (.18, 2.6, .18), DECK, skip='ot')
    vine(m, px0-.1, px1+.1, pz-.2, z0-.15, 2.8, [(px0+.1, pz), (px1-.1, pz)])
    st = 'paint-socle-stone' if f.soc else 'paint-wall-ws'; g = {'low': .85, 'low-plain': -2.6 if form != 'gable' else 1.2, 'mid': .85}[f.name]
    if form == 'flat': g = 1.6
    GW = Wall((0, 0, -6.6), (1, 0, 0), (0, 0, -1))
    for a, b in ((-6.75, g-.85), (g+.85, 6.75)):   # the garden wall in lengths, each on its own ground
        n = max(1, round((b-a)/(2.4 if L and not m.lite else 6)))
        for i in range(n):
            p, q = a+(b-a)*i/n, a+(b-a)*(i+1)/n
            with m.stand((p+q)/2, -6.8):
                fbox(m, GW, st, p, q, -1.4, .84, 0, .4, [.74, .74, 1, 1], 'o' if L else 'ob')
                if L: fbox(m, GW, st, p, q, .84, .92, -.04, .44, 1.0, 'o')
    for u in (g-1.1, g+1.1):
        with m.stand(u, -6.8):
            fbox(m, GW, st, u-.27, u+.27, -1.4, 1.32, -.05, .45, [.74, .74, .95, .95], 'o')
            if L: fbox(m, GW, 'plain', u-.32, u+.32, 1.32, 1.4, -.1, .5, '#b5ab98', ''); lathe(m, 'plain', GW.p(u, 1.4, .2), [(.1, 0), (.17, .13), (.13, .25), (0, .31)], 10 if L > 1 else 5, '#b5ab98')
            if L and not m.lite:  # its leaf of the iron gate, ajar
                q = -1 if u < g else 1; B = Wall(GW.p(g+q*.83, 0, .2), unit((-q*.55, 0, .83)), unit((.83, 0, q*.55))); railing(m, B, 0, .78, 0, .12, .95, ret=False, gap=.16 if L == 1 else .1)
    for u, h, w in ((g-2.4, 10.7, .78), (g+2.4, 11.9, .86)):
        with m.stand(u, -5.7): cypress(m, (u, -.1, -5.7), h, w)

def cottagewalls(m, cx, cz, W, D, y, f, form, axis, back=True, small=False, sideL=True, sideR=True, ends=None):
    """A stone cottage's body: a plank door between two small deep windows, one each side, two behind."""
    F = sides(cx, cz, W, D); hw, hd = W/2, D/2; sh, sur = shut(f), f.sur; ua = 2.35 if W > 8 else 2.05
    H = [[hole(-ua, 1, .8, 1.05), hole(ua, 1, .8, 1.05), hole(0, 0, 1.05, 2.1)], [hole(-ua, 1, .8, 1.05), hole(ua*.6, 1, .8, 1.05)], [hole(-.9, 1.05, .7, .95)] if sideL else [], [hole(.7, 1.05, .7, .95)] if sideR else []]
    gh = [hole(0, y+.12, .6, .62)] if axis == 'z' and form == 'gable' else []
    end = None if form != 'gable' else gline(W, D, y, f, axis)
    block(m, F, hw, hd, y, H, f, top=end, gaps=[[(-.525, .525)], [], [], []], door=None if W > 8 else False); steps(m, F[0], 0, 1, base(f))
    k = dict(shut=sh, sur=sur, depth=.22, lintel=None if sur else (WOOD, '#6a5038'))
    for u in (-ua, ua): window(m, F[0], u, 1, .8, 1.05, 'paint-wall-wf', **k)
    for u in (-ua, ua*.6): window(m, F[1], u, 1, .8, 1.05, 'paint-wall-wf', **k)
    if sideL: window(m, F[2], -.9, 1.05, .7, .95, 'paint-wall-wf', **k)
    if sideR: window(m, F[3], .7, 1.05, .7, .95, 'paint-wall-wf', **k)
    soilpipe(m, F[1], -.15 if W > 8 else -.4, 2.6)
    if gh and m.L: window(m, F[0], 0, y+.12, .6, .62, 'paint-wall-wf', sur=False, depth=.2, bars=(1, 0))
    door(m, F[0], 0, 1.05, 2.1, 'paint-wall-wf', *leaf(f), sur=sur, planks=True, depth=.24); lantern(m, F[0], .85, 1.95)
    top = roof(m, cx, cz, W, D, y, f, form, axis, holes=gh if m.L else (), ends=ends)
    if form != 'flat': pipes(m, F, hw, y, f.o, ((0, 1), (1, -1))) if not (form == 'gable' and axis == 'z') else pipes(m, F, hd, y, f.o, ((2, 1), (3, 1)))
    if sur:
        for i, h in ((0, hw), (1, hw), (2, hd), (3, hd)):
            for s in (-1, 1): quoins(m, F[i], s*h, s, 1.0 if f.soc else .1, y-.05)
    return F, top

def stonecottage(m, name, f, form):
    W, D, y = 8.388, 6.82, 3.921; F, top = cottagewalls(m, 0, 0, W, D, y, f, form, 'z')
    rise = .55 if form == 'flat' else f.pitch*(W if form == 'gable' else D)/2; chimney(m, 2.936, 2.046, y+(rise*.3 if form != 'flat' else 0), y+rise+1.2, .9, flash=top(2.936, 2.046))
    L = m.L
    with m.stand(-4.995, 0): logs(m, (-4.995, 0, 0), 'x', 5, 4, .95, .115)
    with m.stand(1.55, 5.6): olive(m, (1.55, -.1, 5.6))
    if L and not m.lite:
        for u in (-1.05, -1.55):
            with m.stand(u, -3.75): lathe(m, 'plain', (u, 0, -3.75), [(.13, -.1), (.2, .26), (.225, .3), (.19, .31), (0, .28)], 10 if L > 1 else 6, POT); plants(m, (u-.16, .3, -3.75), (u+.16, .3, -3.75), .34, .34, RED, .12)

def farmhouse(m, name, f, form):
    """The cottage with its barn against its side, hay and logs in the yard before it."""
    W, D, y, cx = 7.546, 6.848, 3.302, 3.5; L = m.L
    F, top = cottagewalls(m, cx, 0, W, D, y, f, form, 'x', sideL=False, ends=(0, f.o))
    rise = .55 if form == 'flat' else f.pitch*D/2; chimney(m, 6.141, 2.055, y+(rise*.3 if form != 'flat' else 0), y+rise+1.2, .9, flash=top(6.141, 2.055))
    bw = 'paint-socle-wrb' if f.soc else 'paint-wall-wrb'; bx, bz, BW, BD, by = (-5.5, 1.0, 9.844, 8.58, 4.2) if form == 'flat' else (-5.5, 1.0, 11.382, 7.564, 4.2); st = 'paint-socle-stone' if f.soc else 'build-rubble-screed'; B = sides(bx, bz, BW, BD); hw, hd = BW/2, BD/2
    rise = 2.6; o = .6; line = lambda u: by+rise-(rise+.05)*abs(u)/(hd+o)-.12
    du = -1.2; dw = 3.2; H = [[(du-dw/2, du+dw/2, 0, 3.2), hole(3.0, 1.5, .55, .9), hole(-4.6, 1.5, .55, .9)], [hole(-3, 1.6, .55, .9), hole(0, 1.6, .55, .9), hole(3, 1.6, .55, .9)], [], []]
    for i in range(4):
        h = hw if i < 2 else hd
        if L == 0 and i > 1: wall(m, B[i], bw, -h, h, 0, by, top=line)
        else: wall(m, B[i], bw, -h, h, 0, by, H[i], grime(by, eave=1 if i > 1 else .84))
    # A stone footing round its walls, drawn in behind their face at the plot's edge.
    for i in range(4):
        h = hw if i < 2 else hd; g = [(du-dw/2, du+dw/2)] if i == 0 else []
        plinth(m, B[i], st, -h-.09, h+.09, .75, LOW, g, d=.09)
    steps(m, B[0], du, 1, st, w=dw+.2, dep=.9, n=0, door=False); cellar(m, B[1], -2, (2.5,), d=.09); cellar(m, B[2], None, (0,), d=.09)
    for i in (2, 3): gable(m, B[i], bw, hd, by, line)
    for h in H[0][1:]+H[1]:  # the barn's slits: boarded shutters set deep
        w = B[0] if h in H[0] else B[1]; u = (h[0]+h[1])/2; window(m, w, u, h[2], .55, .9, bw, trim=WOOD, bars=(0, 0), depth=.25, sill=False)
    hatch(m, B[1], 1.5, 2.85, 1.1, 1.1); hatch(m, B[1], -1.5, 2.85, 1.1, 1.1)
    barndoor(m, B[0], du, dw, 3.2, bw, '#6b4632', depth=.2)
    if L: barndoor(m, B[2], 0, 1.5, 1.9, bw, '#6b4632', y0=2.9, depth=0, single=True)
    else: m.face(WOOD, [B[2].p(-.75, 2.9, .03), B[2].p(.75, 2.9, .03), B[2].p(.75, 4.8, .03), B[2].p(-.75, 4.8, .03)], '#5d3d2b', B[2].n)
    gableroof(m, bx, bz, BW, BD, by, rise, o, 'x', edge='paint-roof-rr', tiles=True, mat='paint-roof-wrb')
    if L > 1:
        for i in (0, 1): rafters(m, B[i], hw, by-.18, o-.05)
    for x, z, a, s in ((-8.9, -3.6, .3, 1), (-9.95, -3.75, 1.3, 1.02)):
        with m.stand(x, z): haybale(m, (x, 0, z), a, .62*s)
    lx, lz = -1.75, bz-hd-.5
    with m.stand(lx, lz): logs(m, (lx, 0, lz), 'x', 4, 4, 1.5, .11)
    with m.stand(4.8, 5.6): olive(m, (4.8, -.1, 5.6))

@plain
def haybale(m, c, a, r):
    """A round bale lying on its side, its layers wound."""
    n = {0: 5, 1: 10, 2: 18}[m.L]; ax = (math.cos(a), 0, math.sin(a)); b = add(c, (0, r*.98, 0)); w = 1.15
    p, q = add(b, mul(ax, -w/2)), add(b, mul(ax, w/2)); tube(m, 'plain', [p, lerp(p, q, .5), q] if m.L else [p, q], r, n, '#c9a554', m.L == 0)
    if not m.L: return
    sd = (-ax[2], 0, ax[0])
    for e, d in ((p, -1), (q, 1)):
        R = [(1, 0, '#c9a554'), (.8, .02, '#b08c40'), (.62, .012, '#cfad60'), (.42, .03, '#a98539'), (.2, .02, '#c4a052'), (0, .03, '#a98539')]
        P = lambda k, o, j: add(add(e, mul(ax, d*o)), add(mul(sd, r*k*math.cos((j+.5)/n*2*math.pi)), (0, r*k*math.sin((j+.5)/n*2*math.pi), 0)))
        R = R if m.L > 1 else R[::2]+[R[-1]]
        for (k0, o0, c0), (k1, o1, c1) in zip(R, R[1:]):
            for j in range(n): m.face('plain', [P(k0, o0, j), P(k0, o0, j+1), P(k1, o1, j+1), P(k1, o1, j)], [c0, c0, c1, c1], mul(ax, d))

@plain
def barndoor(m, F, uc, w, h, wallm, col, y0=0, depth=.0, single=False):
    """Ledged and braced doors of boards, in pairs, hung on strap hinges; set back `depth` in an opening, or on the wall."""
    P = F.p; a, b, t = uc-w/2, uc+w/2, y0+h; c = lambda k: tuple(x*k for x in hexc(col)); q = -depth if depth else .03
    if m.L == 0 or F.flat: m.face(WOOD, [P(a, y0, .03), P(b, y0, .03), P(b, t, .03), P(a, t, .03)], c(1.3), F.n); return
    if depth:
        for x, o in ((a, F.u), (b, mul(F.u, -1))): m.face(wallm, [P(x, y0, 0), P(x, t, 0), P(x, t, q), P(x, y0, q)], [.8, .8, .55, .55], o)
        m.face(wallm, [P(a, t, 0), P(b, t, 0), P(b, t, q), P(a, t, q)], [.7, .7, .45, .45], (0, -1, 0)); fbox(m, F, WOOD, a-.25, b+.25, t, t+.24, 0, .04, '#5d4634', 'b')
    else: fbox(m, F, WOOD, a-.1, b+.1, t, t+.12, 0, .1, '#5d4634', 'b'); fbox(m, F, WOOD, a-.1, a, y0-.05, t, 0, .08, '#5d4634', 'b'); fbox(m, F, WOOD, b, b+.1, y0-.05, t, 0, .08, '#5d4634', 'b')
    lv = [(a, b)] if single else [(a, uc-.012), (uc+.012, b)]
    if not single: m.face('plain', [P(uc-.02, y0, q), P(uc+.02, y0, q), P(uc+.02, t, q), P(uc-.02, t, q)], '#171310', F.n)
    for i, (x0, x1) in enumerate(lv):
        g = y0+.04; fbox(m, F, WOOD, x0+.01, x1-.01, g, t-.02, q, q+.04, [c(.7), c(.7), c(1), c(1)], 'bt')
        z = q+.04; r = [g+.12, (g+t)/2-.08, t-.32]
        for y in r: fbox(m, F, WOOD, x0+.03, x1-.03, y, y+.17, z, z+.035, c(1.18), 'bo' if m.L == 1 else 'b')
        for p, s in zip(r, r[1:]):  # the braces, up from the hinge side
            u0, u1 = (x0+.06, x1-.06) if i == 0 else (x1-.06, x0+.06); e = .16*(1 if u1 > u0 else -1)
            m.face(WOOD, [P(u0, p+.17, z+.02), P(u0+e, p+.17, z+.02), P(u1, s, z+.02), P(u1-e, s, z+.02)], c(1.05), F.n)
        hx = (x0, x0+min(.7, (x1-x0)*.6)) if i == 0 else (x1-min(.7, (x1-x0)*.6), x1)
        for y in (r[0]+.06, r[2]+.06): fbox(m, F, 'plain', hx[0], hx[1], y, y+.05, z+.03, z+.05, IRON, 'b')
    fbox(m, F, 'plain', uc+.08, uc+.12, y0+h*.42, y0+h*.42+.28, q+.04, q+.12, IRON, 'b') if not single else None

def barntimber(m, name, f, form):
    """A tarred timber barn on a stone footing, its big doors in the gable to the road, a loft door over them."""
    W, D, y = 7.748, 11.158, 4.2; F = sides(0, 0, W, D); hw, hd = W/2, D/2; L = m.L; rise, o = 2.847, .96; col = '#6a4430'; foot = .55
    line = lambda u: y+rise-(rise+.05)*abs(u)/(hw+o)-.12; dw = 3.3
    H = [[(-dw/2, dw/2, 0, 3.4)], [hole(-1.9, 1.7, .9, .8), hole(1.9, 1.7, .9, .8)], [hole(u, 1.9, .9, .7) for u in (-3.4, 0, 3.4)], [hole(u, 1.9, .9, .7) for u in (-3.4, 0, 3.4)]]
    g = grime(y, foot); shade = lambda u, yy: tuple(c*g(u, yy) for c in hexc(col))
    for i in range(4):
        h = hw if i < 2 else hd; hs = [(a, b, max(c, foot), d) for a, b, c, d in H[i]]
        if L == 0: k = [shade(0, 2)]*5; pts = [F[i].p(-h, foot), F[i].p(h, foot), F[i].p(h, y)]+([F[i].p(0, line(0))] if i < 2 else [])+[F[i].p(-h, y)]; m.face('build-boards', pts, k[0], F[i].n)
        else: ge = grime(y, foot, 1); wall(m, F[i], 'build-boards', -h, h, foot, y, hs, shade if i > 1 else lambda u, yy: tuple(c*ge(u, yy) for c in hexc(col)))
        fh = [(a, b) for a, b, c, d in H[i] if c == 0]
        plinth(m, F[i], 'paint-socle-stone', -h-.1, h+.1, foot, LOW, fh, d=.1); cellar(m, F[i], -1.2 if i == 1 else None, (1.8,) if i == 1 else (-2.6, 2.6) if i > 1 else (), d=.1)
        if i < 2 and L:
            us = sorted({-hw, 0, hw}); lf = [hole(0, y+.0, 1.2, 1.35)] if i == 0 else []
            for a, b in zip(us, us[1:]): m.face('build-boards', [F[i].p(a, y), F[i].p(b, y), F[i].p(b, line(b)), F[i].p(a, line(a))], [shade(a, y-1)]*2+[shade(b, y-.35), shade(a, y-.35)], F[i].n)
        for a, b, c, d in H[i]:
            if c: window(m, F[i], (a+b)/2, c, b-a, d-c, WOOD, trim=WOOD, bars=(1, 0), depth=.1, lintel=(WOOD, '#54392a'))
        if L:
            for s in (-1, 1): fbox(m, F[i], WOOD, *sorted((s*h, s*(h-.2))), foot, y+.05, 0, .035, '#543626', 'bo')
    steps(m, F[0], 0, 1, 'paint-socle-stone', w=dw+.2, dep=.9, tread=.25)
    barndoor(m, F[0], 0, dw, 3.4, WOOD, '#7a5038', depth=.12); barndoor(m, F[0], 0, 1.2, 1.4, WOOD, '#7a5038', y0=4.35, single=True)
    hatch(m, F[1], 0, 4.35, 1.2, 1.4, '#7a5038')
    if L:
        box(m, WOOD, (0, 6.05, -hd-.45), (.16, .16, .9), '#543626', skip=''); fbox(m, F[0], 'plain', -dw/2-.1, dw/2+.1, -.4, .04, 0, .3, '#9c9486', 'bo')
        P = F[0].p; tube(m, 'plain', [P(0, 6.05, .8), P(0, 5.55, .8)], .012, 3, '#b59a6a', False)
    gableroof(m, 0, 0, D, W, y, rise, o, 'z', edge='paint-roof-boards', mat='paint-roof', soffit=(WOOD, '#6e513a'), gutcol='#6d6a63')
    if L > 1:
        for i in (2, 3): rafters(m, F[i], hd, y-.18, o-.05)

def cottage(m, name, f, form):
    """A cottage of a storey and a half, standing end-on: its door in the side (+x), its steps along that side, inside its plot."""
    b = name.endswith('-b'); W, D, y = (7.812, 5.132, 4.769) if b else (6.794, 5.29, 4.314); L = m.L; F = sides(0, 0, W, D); hw, hd = W/2, D/2; sh, sur = shut(f), f.sur
    ua = 2.2 if b else 1.95; up = y-1.42; H = [[], [], [], []]; Ws = []; mat = 'paint-wall-wf'
    def win(i, u, y0, w, h, **k): H[i].append(hole(u, y0, w, h)); Ws.append((i, u, y0, w, h, k))
    s = dict(shut=sh, sur=sur)
    du = -hd+.72
    for u in (-ua, 0, ua): win(0, u, 1.0, .95 if u else .8, 1.15, **(s if u else dict(sur=sur)))
    for u in (-ua, ua): win(0, u*.82, up, .8, .95, **s); win(1, u, 1.0, .95, 1.15, **s)
    win(1, 0, up, .8, .95, **s)
    for u in (-1.25, 1.25): win(2, u, 1.0, .9, 1.15, **s)
    win(3, 1.35, 1.0, .9, 1.15, **s); win(2, 0 if not b else -.6, up+.1, .7, .8, **s); win(3, 1.35 if not b else .2, up+.1, .7, .8, **s)
    doors = [(3, du, 1.0)]; H[3].append(hole(du, 0, 1.0, 2.15))
    end = None if form != 'gable' else gline(W, D, y, f, 'z')
    block(m, F, hw, hd, y, H, f, top=end, gaps=[[], [], [], [(du-.5, du+.5)]], soch=.9); steps(m, F[3], du, 1, base(f), dep=.95)
    for i, u, y0, w, h, k in Ws: window(m, F[i], u, y0, w, h, mat, lintel=None if sur else ('paint-trim', .9), **k)
    for i, u, w in doors: door(m, F[i], u, w, 2.15, mat, *leaf(f), sur=sur)
    lantern(m, F[3], du+.78, 1.95)
    washing(m, F[1], 0, up-.2, 1.5, 2+sum(map(ord, name+f.name+form)))
    if not L or m.lite:
        P = F[3].p; a, bb = du-.68, du+.75; yh = 2.62 if sur else 2.45
        for mt, z, o, k_ in (('paint-roof', 0, 1, .9), (WOOD, -.07, -1, '#6e563e')): m.face(mt, [P(a, yh+.34+z, 0), P(bb, yh+.34+z, 0), P(bb, yh+z, .82), P(a, yh+z, .82)], k_, (0, o, 0))
    else:  # a tiled hood over the door on two brackets
        hd_ = F[3]; P = hd_.p; a, bb = du-.68, du+.75; yh = 2.62 if sur else 2.45
        for s_ in (-1, 1): tube(m, WOOD, [P(du+s_*.55, yh-.55, .03), P(du+s_*.55, yh-.05, .62)], .045, 4, TIMBER, False); fbox(m, hd_, WOOD, du+s_*.55-.045, du+s_*.55+.045, yh-.08, yh, 0, .72, TIMBER, 'b')
        m.face('paint-roof', [P(a, yh+.34, 0), P(bb, yh+.34, 0), P(bb, yh, .82), P(a, yh, .82)], [.95, .95, .85, .85], (0, 1, 0)); m.face(WOOD, [P(a, yh+.27, 0), P(bb, yh+.27, 0), P(bb, yh-.07, .82), P(a, yh-.07, .82)], '#6e563e', (0, -1, 0))
        m.face('paint-roof-rr', [P(a, yh, .82), P(bb, yh, .82), P(bb, yh-.07, .82), P(a, yh-.07, .82)], .75, hd_.n)
        for x, d in ((a, -1), (bb, 1)): m.face('paint-roof-rr', [P(x, yh+.34, 0), P(x, yh, .82), P(x, yh-.07, .82), P(x, yh+.27, 0)], .8, (0, 0, d))
        if f.low: tileends(m, P(a+.03, yh, .82), P(bb-.03, yh, .82), hd_.n, .4)
    top = roof(m, 0, 0, W, D, y, f, form, 'z')
    if form != 'flat': pipes(m, F, hw if form == 'hip' else hd, y, f.o, ((0, 1), (1, -1)) if form == 'hip' else ((2, 1), (3, 1)))
    if sur:
        for i, h in ((0, hw), (1, hw), (2, hd), (3, hd)):
            for s_ in (-1, 1): quoins(m, F[i], s_*h, s_, .95 if f.soc else .1, y-.2)
    cx = 2.187 if b else 1.902; rise = .55 if form == 'flat' else f.pitch*(W if form == 'gable' else D)/2; chimney(m, cx, .8, y+(rise*.25 if form != 'flat' else 0), y+rise+1.0, .7, flash=top(cx, .8))

# ---------------------------------------------------------------- the mountains

@plain
def boardrail(m, F, u0, u1, d, y, h=.9, col='#7d502d', ends=0, cut=True, mat='build-boards'):
    """A mountain balcony's front: boards with a cut pattern of slots, between a rail and a sole."""
    P = F.p; c = lambda k: tuple(x*k for x in hexc(col))
    if m.L == 0: fbox(m, F, mat, u0, u1, y, y+h, d-.04, d+.04, c(1), 'bo'); return
    n = max(4, int((u1-u0)/.7)) if m.L == 1 else int((u1-u0)/.19)
    fbox(m, F, WOOD, u0, u1, y+h-.07, y+h+.02, d-.07, d+.07, c(1.2), ''); fbox(m, F, WOOD, u0, u1, y+.04, y+.13, d-.04, d+.035, c(.95), '')
    for i in range(n):
        a, b = u0+(u1-u0)*i/n, u0+(u1-u0)*(i+1)/n; g = .035 if m.L == 1 else .012; k = .9+.18*((i*7) % 5)/5
        if m.L == 1: fbox(m, F, mat, a+g, b-g, y+.13, y+h-.07, d-.014, d+.014, c(k), 'to')
        else:
            w = b-a-2*g; x0, x1 = a+g, b-g; mid = y+h*.52
            z, q = d+.012, w*.3  # each board waisted, so that a pair leaves a diamond of light
            m.face(mat, [P(x0, y+.13, z), P(x1, y+.13, z), P(x1, mid-.12, z), P(x1-q, mid, z), P(x0+q, mid, z), P(x0, mid-.12, z)], c(k), F.n)
            m.face(mat, [P(x0+q, mid, z), P(x1-q, mid, z), P(x1, mid+.12, z), P(x1, y+h-.07, z), P(x0, y+h-.07, z), P(x0, mid+.12, z)], c(k), F.n)
    for u in {u0+.05, (u0+u1)/2, u1-.05}: fbox(m, F, WOOD, u-.055, u+.055, y, y+h+.06, d-.06, d+.05, c(1.05), 'o')
    if ends:
        for u, s in ((u0, 1), (u1, -1)):
            E = Wall(P(u, 0, 0), F.n, mul(F.u, -s)); fbox(m, E, WOOD, 0, d, y+h-.07, y+h+.02, -.05, .05, c(1.2), 'lr'); fbox(m, E, mat, 0, d-.06, y+.1, y+h-.07, -.014, .014, c(.95), 'tlr')

def purlins(m, F, span, top, o, ys=(0, .5, 1), col=TIMBER):
    """The purlins' ends carrying a deep verge, each on a knee."""
    if not m.L or m.lite: return
    for t in sorted({s*v for s in (-1, 1) for v in ys}):
        u = t*(span/2-.14); y = top(u)-.24; fbox(m, F, WOOD, u-.1, u+.1, y, y+.22, 0, o-.1, col, 'b')
        P = F.p
        if m.L > 1 or abs(t) == 1: tube(m, WOOD, [P(u, y-.75, .05), P(u, y-.02, o*.62)], .055, 4, col, False)

def chalet(m, name, f, form):
    """A chalet standing end-on: a stone ground floor cut into the hill, timber over it, a carved balcony across the gable,
    doors on the balcony, the way in up steps at the side."""
    snow = name.endswith('snow'); W, D = (9.764, 8.378) if snow else (10.914, 8.476); L = m.L; F = sides(0, 0, W, D); hw, hd = W/2, D/2; s0, y, o = 1.6, 5.2, 1.08; rise = 2.563 if snow else 2.865
    line = lambda u: y+rise-(rise+.05)*abs(u)/(hw+o)-(.42 if snow else .12); sh = shut(f); wm = 'paint-wall'; ua = 2.93 if snow else 3.27
    up = [[hole(-ua, 2.5, 1.2, 1.25), hole(ua, 2.5, 1.2, 1.25), hole(0, s0+.12, 1.3, 2.15)], [hole(-ua, 2.5, 1, 1.15), hole(0, 2.5, 1, 1.15), hole(ua, 2.5, 1, 1.15)],
          [hole(-2.3, 2.5, 1, 1.15), hole(2.3, 2.5, 1, 1.15), hole(0, 2.5, 1, 1.15)], [hole(2.5, 2.5, 1, 1.15), hole(-.4, 2.5, 1, 1.15), hole(-2.7, s0, 1.05, 2.1)]]
    lowh = [[hole(-ua, 1, .75, .46), hole(ua, 1, .75, .46)], [hole(0, 1, .75, .46)], [hole(-2.3, 1, .75, .46)], [hole(2.5, 1, .75, .46)]]
    for i in range(4):
        h = hw if i < 2 else hd
        wall(m, F[i], 'paint-socle', -h, h, 0, s0, lowh[i], lambda u, yy: .86+.14*min(1, yy/.6)+.03*math.sin(u*3+yy))
        if L == 0: wall(m, F[i], wm, -h, h, s0, y, top=line if i < 2 and not snow else None)
        else: wall(m, F[i], wm, -h, h, s0, y, up[i], grime(y, s0-.6, 1 if i < 2 else .84))
        gh = [hole(0, y+.35, .8, .85)] if i == 0 and L else []
        if i < 2:
            gm = 'paint-wall-ws' if snow else wm
            if L == 0 and snow: m.face(gm, [F[i].p(-hw, y), F[i].p(hw, y), F[i].p(hw, line(hw)), F[i].p(0, line(0)), F[i].p(-hw, line(hw))], .97, F[i].n)
            gable(m, F[i], gm, hw, y, line, gh)
            for g in gh: window(m, F[i], 0, y+.35, .8, .85, gm, shut=sh, lintel=('paint-trim', .95))
            purlins(m, F[i], W, line, o)
        elif L: m.face(wm, [F[i].p(-h, y), F[i].p(h, y), F[i].p(h, line(hw)), F[i].p(-h, line(hw))], .75, F[i].n) if line(hw) > y else None
        if L: fbox(m, F[i], WOOD, -h-.06, h+.06, s0-.1, s0+.1, 0, .06, TIMBER, 'b')
        for g in lowh[i]: window(m, F[i], (g[0]+g[1])/2, g[2], .75, g[3]-g[2], 'paint-socle', bars=(1, 0), depth=.25, sill=False, lintel=None)
        plinth(m, F[i], 'paint-socle', -h-.07, h+.07, .12, LOW, d=.07); cellar(m, F[i], -1.6 if i == 1 else None, (1.8,) if i == 1 else (0,) if i == 2 else (), d=.07)
    for i in range(4):
        for g in up[i]:
            u, w, h = (g[0]+g[1])/2, g[1]-g[0], g[3]-g[2]
            if i == 3 and g[2] == s0: continue
            window(m, F[i], u, g[2], w, h, wm, shut=sh, french=i == 0 and u == 0, bars=(1, 1), lintel=('paint-trim', .95), depth=.12)
            if i != 1 and not (i == 0 and u == 0): windowbox(m, F[i], u, g[2]-.1, w+.1, RED if not snow else ['#4d6b45', '#3e5a3a'], d=.02)
    E = F[3]; P = E.p  # the way in: a door up steps along the wall, under the eaves
    SD = Wall(P(-2.7, s0, 0), E.u, E.n)
    if L:
        door(m, SD, 0, 1.05, 2.1, wm, 'plain', '#5a3a26', planks=True, step=False, y0=.04); lantern(m, SD, .85, 1.9)
        fbox(m, E, 'paint-socle', -3.4, -2.0, -2.4, s0, 0, .95, [.8, .8, 1, 1], 'bo'); n = 19; rs = (s0+1.8)/n; tr = (hd+2.0-.1)/(n-1)
        lo_ = lambda u: s0-(u+2.0)/tr*rs-rs   # one flight, from the door down past the ground
        m.face('paint-socle', [P(-2, -2.4, .95), P(hd-.1, -2.4, .95), P(hd-.1, -1.8, .95), P(-2, s0-rs, .95)], [.74, .74, .9, 1], E.n); m.face('paint-socle', [P(hd-.1, -2.4, 0), P(hd-.1, -2.4, .95), P(hd-.1, -1.8, .95), P(hd-.1, -1.8, 0)], .8, E.u)
        if m.lite: m.face('plain', [P(-2, s0-rs, 0), P(-2, s0-rs, .95), P(hd-.1, -1.8, .95), P(hd-.1, -1.8, 0)], '#857e72', (0, 1, 0))
        else:
            for i in range(n):
                u, yy = -2.0+i*tr, s0-i*rs
                m.face('plain', [P(u, yy, 0), P(u, yy, .93), P(u, yy-rs, .93), P(u, yy-rs, 0)], ['#7e776b', '#7e776b', '#6a645a', '#6a645a'], E.u)
                if i < n-1: m.face('plain', [P(u, yy-rs, 0), P(u+tr, yy-rs, 0), P(u+tr, yy-rs, .95), P(u, yy-rs, .95)], ['#8c8578', '#9c9486', '#9c9486', '#8c8578'], (0, 1, 0)); m.face('paint-socle', [P(u, yy-rs, .95), P(u+tr, yy-rs, .95), P(u+tr, yy-2*rs, .95)], .95, E.n)
            q = .05; tube(m, 'plain', [P(-3.35, s0, .9), P(-3.35, s0+.95, .9), P(-2.0, s0+.95, .9), P(hd-.2, -1.8+.95+rs, .9)], .025, 5 if L > 1 else 3, IRON, False)
            for i in range(1, n, 4 if L == 1 else 1): u = -2.0+(i+.5)*tr; tube(m, 'plain', [P(u, s0-(i+1)*rs, .9), P(u, s0+.95-(u+2)/tr*rs, .9)], .012, 3, IRON, False)
    x = E.p(0, 0, 0)[0]; m.seat = dict(door=[round(x, 3), -2.7], steps=dict(x0=x, x1=x+.95, z0=-3.4, z1=hd-.1, side='right'))
    if not L: fbox(m, E, 'paint-socle', -3.4, -2.0, -2.4, s0, 0, .95, .93, 'bol'); m.face('paint-socle', [P(-2, -2.4, .95), P(hd-.1, -2.4, .95), P(hd-.1, -1.8, .95), P(-2, s0, .95)], .92, E.n); m.face('plain', [P(-2, s0, 0), P(-2, s0, .95), P(hd-.1, -1.8, .95), P(hd-.1, -1.8, 0)], '#857e72', (0, 1, 0)); m.face('plain', [P(-3.2, s0, .03), P(-2.2, s0, .03), P(-2.2, s0+2.1, .03), P(-3.2, s0+2.1, .03)], '#5a3a26', E.n); lantern(m, SD, .85, 1.9)
    bw = W*.8/2; fbox(m, F[0], WOOD, -bw, bw, 1.65, 1.79, 0, 1.2, RAIL, 'b'); boardrail(m, F[0], -bw, bw, 1.15, 1.8, .85, RAIL, ends=1)
    if not L: plants(m, F[0].p(-bw+.3, 2.62, 1.24), F[0].p(bw-.3, 2.62, 1.24), .26, .24, RED if not snow else ['#4d6b45'])
    if L:
        for u in (-bw+.3, -bw/3, bw/3, bw-.3): fbox(m, F[0], WOOD, u-.08, u+.08, 1.45, 1.65, 0, 1.15, TIMBER, 'bt'); tube(m, WOOD, [F[0].p(u, .85, .04), F[0].p(u, 1.5, .8)], .055, 4, TIMBER, False)
        plants(m, F[0].p(-bw+.3, 2.62, 1.24), F[0].p(bw-.3, 2.62, 1.24), .26, .24, RED if not snow else ['#4d6b45'], dens=.8)
    if snow:
        gableroof(m, 0, 0, D, W, y-.26, rise, o, 'z', mat=WOOD, edge=WOOD, edgecol='#6b4c33', soffit=(WOOD, '#6e513a'), t=.16, gut=False, cap=False, bare=True)
        snowroof(m, D, W, y, rise, o, 'build-ws')
        if L > 1:
            r = m.rng
            for s in (-1, 1):
                for i in range(15): z = -hd-o+.2+(D+2*o-.4)*r.random(); h = r.uniform(.12, .5); c = (s*(hw+o-.05), y-.3, z); lathe(m, 'plain', (c[0], c[1]-h, c[2]), [(0, 0), (.022, h)], 4, '#dbe8f0')
    else: gableroof(m, 0, 0, D, W, y, rise, o, 'z', soffit=(WOOD, '#6e513a'), edge='paint-roof-rr', edgecol=.72)
    if L > 1:
        for i in (2, 3): rafters(m, F[i], hd, y-(.42 if snow else .2), o-.05, every=.8)
    if L:
        def stack(x, z): c = y+rise+.55; b = y+rise*.35; box(m, 'paint-socle', (x, b, z), (.8, c-b, .8), [.85, .85, 1, 1]); box(m, 'plain', (x, c, z), (1.0, .1, 1.0), '#8f8a80', skip=''); [box(m, 'plain', (x+a, c+.1, z+e), (.12, .22, .12), '#7d786e') for a in (-.35, .35) for e in (-.35, .35)]; box(m, 'plain', (x, c+.32, z), (1.05, .09, 1.05), '#8f8a80' if not snow else '#e8eef2', skip='')
        stack(1.5, 1.2)
        with m.stand(-hw-.42, 1.3): logs(m, (-hw-.42, 0, 1.3), 'z', 3, 5, 1.6, .1)
    else: box(m, 'paint-socle', (1.5, y+rise*.35, 1.2), (.8, rise*.65+.9, .8), .95)

def alpine(m, name, f, form):
    """A mountain village house: stone below, timber over it, a balcony right along the front under deep eaves."""
    shop = name.endswith('shop'); two = name.endswith('-2'); W, D, g, y, rise, o = 10.5, 10, 2.6, 5.6, 2.625, 1.2; L = m.L; F = sides(0, 0, W, D); hw, hd = W/2, D/2; wm = 'paint-wall'; sh = shut(f)
    line = lambda u: y+rise-(rise+.05)*abs(u)/(hd+o)-.12; us = (-3.5, 0, 3.5); fr = 0 if not two else 3.5; du = -3.15 if not two else 0
    up = [[hole(u, 3.55, .95, 1.2) if u != fr else hole(u, g+.12, 1.2, 2.13) for u in us], [hole(u, 3.5, .9, 1.1) for u in us], [hole(-2.4, 3.5, .9, 1.1), hole(1.6, 3.5, .9, 1.1)], [hole(-1.6, 3.5, .9, 1.1), hole(2.4, 3.5, .9, 1.1)]]
    gw = [u for u in ((.35, 3.4) if not two else (-3.4, 3.4))]
    lo = [[hole(du, 0, 1.15, 2.1)]+([(-.55, 3.7, .5, 1.72)] if shop else [hole(u, .85, .85, 1.05) for u in gw]), [hole(-3, 1, .8, .9), hole(.6, 1, .8, .9), hole(3.4, 1, .8, .9)], [hole(1.8, 1, .8, .9)], [hole(-1.8, 1, .8, .9)]]
    for i in range(4):
        h = hw if i < 2 else hd
        wall(m, F[i], 'paint-socle', -h, h, 0, g, lo[i], grime(g, 0, .7)); plinth(m, F[i], 'paint-socle', -h-.07, h+.07, .12, LOW, [(du-.575, du+.575)] if i == 0 else [], d=.07); cellar(m, F[i], -1.4 if i == 1 else None, ((3,), (-2,), (2,))[i-1] if i else (), d=.07)
        if L == 0: wall(m, F[i], wm, -h, h, g, y, top=line if i > 1 else None)
        else: wall(m, F[i], wm, -h, h, g, y, up[i], grime(y, g-.6, 1 if i > 1 else .84)); fbox(m, F[i], WOOD, -h-.07, h+.07, g-.1, g+.08, 0, .07, TIMBER, 'b')
        if i > 1:
            gable(m, F[i], wm, hd, y, line, [hole(0, y+.3, .8, .9)] if L else [])
            if L: window(m, F[i], 0, y+.3, .8, .9, wm, shut=sh, lintel=('paint-trim', .95))
            purlins(m, F[i], D, line, o)
        elif L: m.face(wm, [F[i].p(-h, y), F[i].p(h, y), F[i].p(h, line(hd)), F[i].p(-h, line(hd))], .7, F[i].n)
        for q in up[i]:
            u, w, h_ = (q[0]+q[1])/2, q[1]-q[0], q[3]-q[2]; fd = i == 0 and u == fr
            window(m, F[i], u, q[2], w, h_, wm, shut=sh, french=fd, lintel=('paint-trim', .95), depth=.12, bars=(1, 2 if fd else 1))
            if i > 1: windowbox(m, F[i], u, q[2]-.1, w+.1, RED, d=.02)
        for q in lo[i]:
            if q[2] == 0 or q[1]-q[0] > 2: continue
            window(m, F[i], (q[0]+q[1])/2, q[2], q[1]-q[0], q[3]-q[2], 'paint-socle', depth=.25, lintel=(WOOD, '#5d452f'))
    door(m, F[0], du, 1.15, 2.1, 'paint-socle', 'plain', '#5a3a26', depth=.25, glass=shop); lantern(m, F[0], du+.85, 1.85) if not shop else lantern(m, F[0], du-.85, 1.85)
    steps(m, F[0], du, 1, 'paint-socle')
    if shop:
        A = F[0]; P = A.p
        if L == 0 or A.flat: m.face('windows', [P(-.55, .5, .03), P(3.7, .5, .03), P(3.7, 1.72, .03), P(-.55, 1.72, .03)], GLASS, A.n, FLAT)
        else:
            q = -.2; n = 4; pw = 4.25/n
            for x, e in ((-.55, A.u), (3.7, mul(A.u, -1))): m.face('paint-socle', [P(x, .5, 0), P(x, 1.72, 0), P(x, 1.72, q), P(x, .5, q)], [.8, .8, .6, .6], e)
            m.face('paint-socle', [P(-.55, 1.72, 0), P(3.7, 1.72, 0), P(3.7, 1.72, q), P(-.55, 1.72, q)], .5, (0, -1, 0)); fbox(m, A, WOOD, -.7, 3.85, .42, .5, q, .14, '#6b4a30', 'b')
            for i in range(n):
                x = -.55+pw*i; m.face('windows', [P(x, .5, q), P(x+pw, .5, q), P(x+pw, 1.72, q), P(x, 1.72, q)], GLASS, A.n, FLAT); fbox(m, A, WOOD, x-.03, x+.05, .5, 1.72, q, -.08, '#6b4a30', 'bto')
        if L: fbox(m, A, WOOD, -2.56, 2.56, 1.74, 2.36, 0, .07, '#5a3d28', 'b')   # the board the name goes on
        with m.stand(0, -7.8): cafeset(m, (0, 0, -7.8), '#c8483c')
    b = hw+.3; fbox(m, F[0], WOOD, -b, b, 2.65, 2.81, 0, 1.4, RAIL, 'b'); boardrail(m, F[0], -b, b, 1.35, 2.81, .9, ends=1)
    if L:
        for u in (-b+.3, -b/2+.1, 0, b/2-.1, b-.3): fbox(m, F[0], WOOD, u-.09, u+.09, 2.47, 2.65, 0, 1.3, TIMBER, 'bt')
        for u in (-b+.12, b-.12): fbox(m, F[0], WOOD, u-.07, u+.07, 2.8, line(hd+1.27)+.02, 1.2, 1.34, TIMBER, '')
        for a, c in ((-b+.5, -.35), (.35, b-.5)):
            fbox(m, F[0], WOOD, a, c, 3.62, 3.82, 1.39, 1.6, '#6b4a30', 'bt'); plants(m, F[0].p(a+.05, 3.78, 1.5), F[0].p(c-.05, 3.78, 1.5), .28, .27, RED, dens=.9)
    else: fbox(m, F[0], 'plain', -4.7, 4.7, 3.65, 3.95, 1.3, 1.45, '#5f6a3c', 'bo')
    gableroof(m, 0, 0, W, D, y, rise, o, 'x', soffit=(WOOD, '#6e513a'), edge='paint-roof-rr', edgecol=.72)
    if L > 1:
        for i in (0, 1): rafters(m, F[i], hw, y-.2, o-.05, every=.8)
    if L: downpipe(m, F[1], -hw+.3, y-.15, o+.07); downpipe(m, F[1], hw-.3, y-.15, o+.07)
    x, z, c = -2.625, 2.0, 9.625
    if L == 0: box(m, 'paint-socle', (x, 6.2, z), (.8, 3.425, .8), .95)
    else:
        c -= .5; box(m, 'paint-socle', (x, 6.2, z), (.8, c-6.2, .8), [.85, .85, 1, 1]); box(m, 'plain', (x, c, z), (1.0, .1, 1.0), '#8f8a80', skip=''); box(m, 'plain', (x, c+.36, z), (1.1, .1, 1.1), '#8f8a80', skip='')
        for a in (-.35, .35):
            for e in (-.35, .35): box(m, 'plain', (x+a, c+.1, z+e), (.13, .26, .13), '#7d786e')
        if two:
            with m.stand(-hw+1.2, -hd-.45): logs(m, (-hw+1.2, 0, -hd-.45), 'x', 3, 6, 1.5, .1)

# ---------------------------------------------------------------- the lake

def timberhouse(m, name, f, form):
    """A boarded house by the lake: a porch along its front on turned posts, a steep roof, white trim."""
    shop = name.endswith('shop'); big = name != 'timber-house'; W = D = 8 if big else 7; y = 3.6 if shop else 3.2; endon = not name.endswith('-l'); axis = 'z' if endon else 'x'; L = m.L
    F = sides(0, 0, W, D); hw = hd = W/2; wm = 'paint-wall'; T_ = 'paint-trim'; P_ = 'paint-trim-battens-battens'; py = .3; ua = W*.3; k = dict(sur=True, lintel=None)
    H = [[hole(-ua, 1.05, 1, 1.3), hole(ua, 1.05, 1, 1.3), hole(0, 0, 1.05, 2.42)], [hole(-ua, 1.05, 1, 1.2), hole(.2, 1.35, .6, .9), hole(ua, 1.05, 1, 1.2)], [hole(-ua*.8, 1.05, .95, 1.3), hole(ua*.8, 1.05, .95, 1.3)], [hole(-ua*.8, 1.05, .95, 1.3), hole(ua*.8, 1.05, .95, 1.3)]]
    end = gline(W, D, y, f, axis); wy = y+.72; gh = [hole(0, wy, .9, 1.15)]
    for i in range(4):
        t = end[0] if L == 0 and ((i < 2) == (axis == 'z')) else None; wall(m, F[i], wm, -hw, hw, 0, y, H[i], grime(y, eave=1 if (i < 2) == endon else .84), top=t)
        plinth(m, F[i], base(f), -hw-.05, hw+.05, .6 if f.soc else .1, LOW, [(h[0], h[1]) for h in H[i] if h[2] == 0], d=.05); cellar(m, F[i], -1.3 if i == 1 else None, (1.8,) if i == 1 else (0,) if i else (), d=.05)
        if L and not f.soc: fbox(m, F[i], T_, -hw-.03, hw+.03, .12, .3, 0, .03, .9, 'b') if i else None
        for h in H[i]:
            if h[2]: window(m, F[i], (h[0]+h[1])/2, h[2], h[1]-h[0], h[3]-h[2], wm, **k)
        if L or i != 1:
            for s in (-1, 1): fbox(m, F[i], T_, *sorted((s*(hw+.03), s*(hw-.13))), .6 if f.soc else .1, y-.02, 0, .03, .97, 'bto' if L else 'btolr')
    B = Wall(F[0].p(0, py-.12, 0), F[0].u, F[0].n)
    if L: door(m, B, 0, 1.05, 2.24, wm, 'plain', '#33454a', sur=True, step=False, glass=True); lantern(m, F[0], .85, 2.25)
    else: m.face('plain', [F[0].p(-.52, py, .03), F[0].p(.52, py, .03), F[0].p(.52, 2.4, .03), F[0].p(-.52, 2.4, .03)], '#33454a', F[0].n); lantern(m, F[0], .85, 2.25)
    top = roof(m, 0, 0, W, D, y, f, 'gable', axis, wallm=wm, holes=gh, both=True)
    gab = (0, 1) if endon else (2, 3)
    for i in gab:
        window(m, F[i], 0, wy, .9, 1.15, wm, **k)
    soilpipe(m, F[1], -W*.115, 2.75)
    # The porch: a deck on brick piers, posts on feet carrying a beam, brackets, a roof with a boarded ceiling, a balustrade.
    A = F[0]; P = A.p; d = 2.2
    fbox(m, A, base(f), -hw+.04, hw-.04, -2.4, .2 if L else .1, 0, d-.04, [.74, .74, .95, .95], 'bto')   # the porch stands on stone
    steps(m, A, 0, 1, base(f), d0=d+(.35 if L else 0), w=1.9, dep=.95 if L else 1.3, n=9)
    if L == 0: fbox(m, A, WOOD, -hw, hw, .1, py, 0, d, DECK, 'bo')
    else:
        fbox(m, A, WOOD, -hw, hw, .2, py, 0, d+.04, DECK, 'b'); fbox(m, A, 'plain', -.95, .95, -2.4, .07, d-.04, d+.35, ['#6a645a', '#6a645a', '#9c9486', '#9c9486'], 'bo')
    posts = [-hw+.39, -1.15, 1.15, hw-.39]
    for u in posts:
        if L == 0: fbox(m, A, P_, u-.09, u+.09, py, 2.5, d-.19, d-.01, .95, 'bto'); continue
        fbox(m, A, P_, u-.08, u+.08, py, 2.5, d-.18, d-.02, [.85, .85, 1, 1], 'ot'); fbox(m, A, P_, u-.12, u+.12, py, py+.14, d-.22, d+.02, .9, 'o'); fbox(m, A, P_, u-.12, u+.12, 2.38, 2.5, d-.22, d+.02, .95, 't')
        for s in (-1, 1):
            if abs(u+s*.6) > hw: continue
            pr = [(u+s*.08, 2.38), (u+s*.08, 1.98), (u+s*.2, 2.22), (u+s*.48, 2.38)]
            for dd, o in ((d-.075, 1), (d-.125, -1)): m.face(P_, [P(x, yy, dd) for x, yy in pr], .95, mul(A.n, o))
            for a, b in zip(pr[1:], pr[2:]): m.face(P_, [P(*a, d-.075), P(*b, d-.075), P(*b, d-.125), P(*a, d-.125)], .7, (0, -1, 0))
    fbox(m, A, P_, -hw-.05, hw+.05, 2.5, 2.7, d-.2, d, .96, 'b' if L else 'bot')
    ya, yb, dd, e = y-.2, 2.82, 2.18 if shop else 2.5, hw+.2  # a shop's stops behind the board its name goes on
    slope(m, 'paint-roof-rr', P(-e, yb, dd), P(e, yb, dd), P(-e, ya, 0), P(e, ya, 0), (0, 1, 0), 5, 2)
    m.face(P_, [P(-e, yb-.14, dd), P(e, yb-.14, dd), P(e, ya-.14, 0), P(-e, ya-.14, 0)], .72, (0, -1, 0)); m.face(P_, [P(-e, yb, dd), P(e, yb, dd), P(e, yb-.22, dd), P(-e, yb-.22, dd)], .97, A.n)
    for u, s in ((-e, -1), (e, 1)): m.face(P_, [P(u, yb, dd), P(u, ya, 0), P(u, ya-.2, 0), P(u, yb-.22, dd)], .9, mul(A.u, s))
    if L and shop: pipes(m, F, hd, y, f.o, ((2, 1), (3, 1)))
    elif L: gutter(m, P(-e+.02, yb-.03, dd+.005), P(e-.02, yb-.03, dd+.005), A.n); downpipe(m, F[1], hw-.35, y-.1, f.o+.07) if not endon else pipes(m, F, hd, y, f.o, ((2, 1), (3, 1)))
    if not L:
        for a, b in ((posts[0]+.09, posts[1]-.09), (posts[2]+.09, posts[3]-.09)): fbox(m, A, P_, a, b, .45, 1.18, d-.12, d-.08, .8, 'btolr')
    if L:
        for a, b in ((posts[0]+.09, posts[1]-.09), (posts[2]+.09, posts[3]-.09)):
            for yy in (.45, 1.12): fbox(m, A, P_, a, b, yy, yy+.06, d-.13, d-.07, .97, 'blr' if L == 1 else 'lr')
            n = round((b-a)/(.2 if L == 1 else .12))
            for i in range(n): u = a+(b-a)*(i+.5)/n; w = .022; fbox(m, A, P_, u-w, u+w, .51, 1.12, d-.12, d-.08, .95, 'bto' if L == 1 else 'to')
        bench(m, (-ua, py, -hd-.42), 1.5); lathe(m, 'plain', P(ua+.35, py, .4), [(.15, 0), (.22, .3), (.25, .34), (.21, .35), (0, .31)], 10 if L > 1 else 7, POT); c = P(ua+.35, py+.34, .4); plants(m, add(c, (-.2, 0, 0)), add(c, (.2, 0, 0)), .4, .4, PINK, .13)
    if shop:
        if L:  # the board behind the name, on the porch's roof
            fbox(m, A, P_, -2.62, 2.62, 2.66, 3.34, 2.2, 2.26, .9, ''); [tube(m, 'plain', [P(u, 3.2, 2.2), P(u, 3.05, 1.2)], .02, 4, IRON, False) for u in (-1.8, 1.8)]
    c = {7: 1.4, 8: 1.6}[W]; rise = f.pitch*W/2; chimney(m, c, c, y+rise*.3, y+rise+1.0, .6, flash=top(c, c), axis='x')

def cabin(m, name, f, form):
    """A log cabin: round logs notched over each other at the corners, a shingle roof gone green, a stone stack."""
    W, D, y = 5.2, 6.0, 2.9; rise, o = 2.0, .6; m.base['plain'] = '#5d4029'; F = sides(0, 0, W, D); hw, hd = W/2, D/2; L = m.L; M = 'build-logs-shingle'; log = '#7a5232'; col = hexc(log); green = f.name == 'steep'
    line = lambda u: y+rise-(rise+.05)*abs(u)/(hw+o)-.12; g = grime(y); sh = lambda u, yy: tuple(c*g(u, yy) for c in col)
    ST = 'build-rubble-screed'; H = [[hole(-1.2, 1.0, .85, .9), hole(1.0, 0, .95, 2.05)], [hole(0, 1.0, .85, .9)], [hole(-1.2, 1, .85, .9), hole(1.4, 1, .85, .9)], [hole(.2, 1, .85, .9)]]; Hr = .3
    for i in range(4):
        h = hw if i < 2 else hd; w = F[i]
        plinth(m, w, ST, -h-.1, h+.1, .12, LOW, [(.525, 1.475)] if i == 0 else [], d=.12 if L > 1 else .08); cellar(m, w, -1 if i == 1 else None, (1.2,) if i == 1 else (0,) if i else (), d=.12 if L > 1 else .08)
        if L < 2:
            if L == 0: m.face(M, [w.p(-h, 0), w.p(h, 0), w.p(h, y)]+([w.p(0, line(0))] if i < 2 else [])+[w.p(-h, y)], sh(0, 1.5), w.n)
            else: ge = grime(y, eave=1); wall(m, w, M, -h, h, 0, y, H[i], sh if i > 1 else lambda u, yy: tuple(c*ge(u, yy) for c in col))
        else:  # each log its own half round, stopping at the openings
            wall(m, Wall(w.p(0, 0, -.06), w.u, w.n), M, -h, h, 0, y, H[i], lambda u, yy: tuple(c*.45 for c in col))
            for j in range(10):
                yy = j*Hr-(0 if i < 2 else .15); q = yy+Hr/2
                if yy+Hr > y+.15: continue
                cuts = sorted((a, b) for a, b, c, d in H[i] if c-.02 < q < d+.02); x = -h; runs = []
                for a, b in cuts: runs.append((x, a)); x = b
                runs.append((x, h)); k = m.rng.uniform(.85, 1.12)
                for a, b in runs:
                    arc = [(max(0, q-Hr/2), -.04), (q-Hr*.33, .06), (q, .1), (q+Hr*.33, .06), (q+Hr/2, -.04)]
                    for (y0, d0), (y1, d1), s in zip(arc, arc[1:], (.55, .85, 1.0, .9)): m.face(M, [w.p(a, y0, d0), w.p(b, y0, d0), w.p(b, y1, d1), w.p(a, y1, d1)], tuple(c*k*s for c in col), add(w.n, (0, (d0-d1)*6, 0)))
        if i < 2 and L:
            for a, b in ((-hw, 0), (0, hw)): m.face(M, [w.p(a, y), w.p(b, y), w.p(b, line(b)), w.p(a, line(a))], [sh(a, 1.5), sh(b, 1.5), sh(b, y-.2), sh(a, y-.2)], w.n)
            purlins(m, w, W, line, o, (0, 1), log)
            if i: window(m, w.out(0 if L < 2 else .06), 0, 3.3, .6, .6, WOOD, trim='plain', lintel=(WOOD, '#5d3e27'))
        for h_ in H[i]:
            if h_[2]: window(m, w, (h_[0]+h_[1])/2, h_[2], .85, .9, WOOD, trim='plain', depth=.12, lintel=(WOOD, '#5d3e27'))
    # The logs' ends, crossing at each corner.
    n = {0: 0, 1: 4, 2: 8}[L]
    for sx in (-1, 1):
        for sz in (-1, 1):
            if L == 0 or m.lite: box(m, M, (sx*(hw+.1), 0, sz*(hd+.1)), (.42, 2.8, .42), '#a07a50'); continue
            for j in range(10):
                q = j*Hr+.15
                for ax, yy in (((sx, 0, 0), q), ((0, 0, sz), q-.15)):
                    if yy > 2.85 or yy < .05: continue
                    c = (sx*(hw-.05), yy, sz*(hd-.05)); a, b = add(c, mul(ax, -.05)), add(c, mul(ax, .36+m.rng.uniform(-.03, .03)))
                    s = m.rng.uniform(.85, 1.1); tube(m, 'plain', [a, b], .145, n, tuple(v*s for v in col), False)
                    x = unit(cross(ax, (0, 1, 0))); m.face('plain', [add(b, add(mul(x, .144*math.cos((t+.5)/n*2*math.pi)), (0, .144*math.sin((t+.5)/n*2*math.pi), 0))) for t in range(n)], tuple(v*s for v in hexc('#b98f60')), ax)
    steps(m, F[0], 1.0, -1, ST, dep=.95)
    door(m, F[0], 1.0, .95, 2.05, WOOD, 'plain', '#4a3320', planks=True, depth=.12, trim='plain');
    if L: lantern(m, F[0], .3, 1.8)
    else: lantern(m, F[0], .3, 1.8)
    cabinroof(m, D, W, y, rise, o, M, '#5c6448' if green else '#6b5c4d')
    x, z = 1.56, 1.8
    box(m, 'build-rubble-screed', (x, 3.7, z), (.62, 1.4 if not L else 1.3, .62), '#8a8078')
    if L: box(m, 'plain', (x, 5.0, z), (.78, .1, .78), '#7d766c', skip=''); lathe(m, 'plain', (x, 5.1, z), [(.12, 0), (.1, .22), (.13, .24), (0, .24)], 10 if L > 1 else 6, POT); box(m, 'plain', (x, line(x)+.0, z), (.68, .28, .68), '#5f6266', skip='o')

def cabinroof(m, al, span, y, rise, o, M, col):
    """gableroof in a colour of its own, not the look's."""
    c = hexc(col); before = {k: len(v) for k, v in m.faces.items()}
    gableroof(m, 0, 0, al, span, y, rise, o, 'z', edge=WOOD, edgecol='#4d3a28', mat=M, soffit=(WOOD, '#5f4630'), gut=False, cap=False)
    fs = m.faces[M]; s = before.get(M, 0); fs[s:] = [[(p, tuple(a*b for a, b in zip(k, c)), t, n) for p, k, t, n in f] for f in fs[s:]]
    if m.L:
        for sx in (-1, 1): m.face(M, [(sx*.24, y+rise-.14, -al/2-o-.03), (sx*.24, y+rise-.14, al/2+o+.03), (0, y+rise+.05, al/2+o+.03), (0, y+rise+.05, -al/2-o-.03)], tuple(v*.8 for v in c), (sx, 1, 0))

# ---------------------------------------------------------------- the desert, the shore

def adobe(m, name, f, form):
    """An adobe house: battered corners and a soft parapet, roof beams through the front, a shade of poles before it."""
    small = name.endswith('-s'); two = name.endswith('-2'); W, D = (8, 8) if small else (10, 9); hw, hd = W/2, D/2; y = 3.2; F = sides(0, 0, W, D); L = m.L; mat = 'paint-wall-wf'; sh = 'paint-shutter'
    ua = W*.3; du = 0 if not two else -ua; wu = (-ua, ua) if not two else (0, ua)
    H = [[hole(u, 1.05, .85, 1.0) for u in wu]+[hole(du, 0, 1.05, 2.15)], [hole(-ua, 1.05, .8, 1.0), hole(0, 1.35, .55, .65), hole(ua, 1.05, .8, 1.0)], [hole(-1.6, 1.05, .7, 1.0), hole(1.4, 1.05, .7, 1.0)], [hole(-1.4, 1.05, .7, 1.0), hole(1.6, 1.05, .7, 1.0)]]
    if L: mudshell(m, W, D, y, H, mat)
    else:
        for i in range(4): wall(m, F[i], mat, -(hw if i < 2 else hd), hw if i < 2 else hd, 0, y, H[i])
        parapet(m, 0, 0, W, D, y, mat, top=.5, out=.1, cope=False, d=.34)
    for i in range(4):
        h = hw if i < 2 else hd; plinth(m, F[i], 'paint-socle-stone', -h-.09, h+.09, .14, LOW, [(du-.525, du+.525)] if i == 0 else [], d=.09); cellar(m, F[i], -1.5 if i == 1 else None, (2,) if i == 1 else (0,) if i else (), d=.09)
    steps(m, F[0], du, 1)
    if L and not m.lite:
        for F_, u in ((F[1], -hw*.5), (F[1], hw*.5), (F[2], 0)):  # canales: timber spouts through the parapet
            fbox(m, F_, WOOD, u-.12, u+.12, 3.3, 3.36, .1, .32, '#6a4e36', 'b'); fbox(m, F_, WOOD, u-.14, u-.1, 3.3, 3.46, .1, .32, '#6a4e36', 'b'); fbox(m, F_, WOOD, u+.1, u+.14, 3.3, 3.46, .1, .32, '#6a4e36', 'b')
    for u in wu: window(m, F[0], u, 1.05, .85, 1.0, mat, shut=sh, lintel=(WOOD, '#6a4e36'), depth=.26)
    for i in (1, 2, 3):
        for h in H[i]:
            if h[2]: window(m, F[i], (h[0]+h[1])/2, h[2], h[1]-h[0], h[3]-h[2], mat, lintel=(WOOD, '#6a4e36'), depth=.26, shut=sh if h[1]-h[0] > .6 else None)
    door(m, F[0], du, 1.05, 2.15, mat, sh, 1, planks=True, depth=.28); fbox(m, F[0], WOOD, du-.75, du+.75, 2.15, 2.36, 0, .04, '#6a4e36', 'b') if L else None
    lantern(m, F[0], du+.85, 1.95)
    nv = max(3, int(W/1.8))
    for k in range(nv):  # the vigas
        u = (k+.5)/nv*W-hw; P = F[0].p; n = {0: 3, 1: 7, 2: 11}[L]; tube(m, 'plain', [P(u, 2.98, -.05), P(u, 2.98, .55)], .095, n, '#6a4e36', False)
        if L: x = F[0].u; m.face('plain', [add(P(u, 2.98, .55), (x[0]*.094*math.cos((t+.5)/n*2*math.pi), .094*math.sin((t+.5)/n*2*math.pi), 0)) for t in range(n)], '#a07c56', F[0].n)
        if not m.lite: Q = F[1].p; tube(m, 'plain', [Q(u, 2.98, -.05), Q(u, 2.98, .24)], .09, (3, 6, 9)[L], '#6a4e36', False); m.face('plain', [add(Q(u, 2.98, .24), (.089*math.cos((t+.5)/n*2*math.pi), .089*math.sin((t+.5)/n*2*math.pi), 0)) for t in range(n)], '#a07c56', F[1].n) if L else None
    # The shade: crooked posts, a beam, a ledger on the wall, poles laid across.
    A = F[0]; P = A.p; s = W*.45; pu = W*.4; n = {0: 3, 1: 6, 2: 9}[L]
    for u in ((-pu, pu) if L == 0 or small else (-pu, 0 if not two else pu*.1, pu)): tube(m, 'plain', [P(u, -2.0, 2.4), P(u+.04, 1.2, 2.42), P(u, 2.5, 2.4)] if L else [P(u, -2.0, 2.4), P(u, 2.5, 2.4)], .1, n, TIMBER, False, .08)
    if L == 0 or m.lite: fbox(m, A, 'plain', -s, s, 2.6, 2.72, 0, 2.6, '#a08458', 'b')
    else:
        tube(m, 'plain', [P(-s, 2.55, 2.4), P(s, 2.55, 2.4)], .085, n, TIMBER); fbox(m, A, WOOD, -s, s, 2.46, 2.6, 0, .1, '#6a4e36', 'b')
        k = 9 if m.lite else 20 if L == 1 else 62
        for i in range(k):
            u = -s+.06+(2*s-.12)*i/(k-1); g = m.rng.uniform(.8, 1.12); e = m.rng.uniform(-.08, .06); w = (2*s/k)*(.36 if L == 1 else .4); tube(m, 'plain', [P(u, 2.66, .02), P(u+m.rng.uniform(-.03, .03), 2.66, 2.56+e)], w, 3 if L == 1 else 5, tuple(c*g for c in hexc('#b08e5e')), False)
        m.face('plain', [P(-s+.05, 2.7, .02), P(s-.05, 2.7, .02), P(s-.05, 2.7, 2.45), P(-s+.05, 2.7, 2.45)], '#947646', (0, 1, 0))
        # Ristras of chillies hung from the beam, a pot, a bench by the wall.
        for i, u in enumerate((pu-.55, pu-.9, pu-1.25)):
            ln = (.95, .75, .6)[i]; r = .075
            for j in range(0 if m.lite else int(ln/.09) if L == 1 else int(ln/.06)):
                yy = 2.4-j*(.09 if L == 1 else .06); a = j*2.4; g = m.rng.uniform(.75, 1.15); q = 3 if L == 1 else 4
                for t in range(q): b = a+t*2*math.pi/q; c = P(u, yy, 2.4); tip = add(c, (math.cos(b)*r*1.4, -.12, math.sin(b)*r*1.4)); m.face('plain', [add(c, (math.cos(b-.5)*r*.4, .02, math.sin(b-.5)*r*.4)), add(c, (math.cos(b+.5)*r*.4, .02, math.sin(b+.5)*r*.4)), tip], tuple(v*g for v in hexc('#a8261c')), (math.cos(b), .2, math.sin(b)))
        bu = wu[0] if not two else 1.5
        with m.stand(*P(bu, 0, .45)[::2]): bench(m, P(bu, 0, .45), 1.5)
        q = P(du-.95, 0, .5)
        if not m.lite:
            with m.stand(q[0], q[2]): lathe(m, 'plain', q, [(.13, -.06), (.27, .25), (.26, .42), (.15, .55), (.18, .62), (.13, .6)], 14 if L > 1 else 7, '#a8603c')
    if two:
        with m.stand(3.3, -hd-1.25): oven(m, (3.3, 0, -hd-1.25))

@plain
def oven(m, c):
    """An horno: a beehive oven of mud."""
    lathe(m, 'plain', c, [(.62, -.2), (.6, .3), (.52, .62), (.33, .9), (.08, 1.02), (0, 1.02)], 16 if m.L > 1 else 9, '#b98a62'); F = Wall(add(c, (0, 0, -.6)), (1, 0, 0), (0, 0, -1)); P = F.p
    m.face('plain', [P(-.16, .12, .03), P(.16, .12, .03), P(.16, .36, .0), P(0, .48, -.04), P(-.16, .36, 0)], '#1c1512', F.n)

def boatshed(m, name, f, form):
    """A boat shed: painted boards, wide doors and a slip to the water behind, a door and windows to the road, fish boxes."""
    W, D, y, rise, o = 8, 6, 3.0, 1.8, .4; F = sides(0, 0, W, D); F[1].flat = m.lite; ST = 'build-rubble-screed'; hw, hd = W/2, D/2; L = m.L; col = '#5a7a9a'; T_ = '#e6e2d6'; m.base.update({WOOD: T_, 'plain': T_}); M = 'build-boards'
    line = lambda u: y+rise-(rise+.05)*abs(u)/(hd+o)-.12; g = grime(y); sh = lambda u, yy: tuple(c*g(u, yy) for c in hexc(col))
    H = [[hole(-2.5, 1.0, 1.1, .95), hole(2.5, 1.0, 1.1, .95), hole(0, 0, 1.1, 2.15)], [(-1.9, 1.9, 0, 2.6)], [hole(0, 1.0, 1.1, .95)], [hole(0, 1.0, 1.1, .95)]]
    for i in range(4):
        h = hw if i < 2 else hd; w = F[i]; dr = [(-.55, .55)] if i == 0 else [(-1.9, 1.9)] if i == 1 else []
        plinth(m, w, ST, -h-.06, h+.06, .14, LOW, dr, d=.06); cellar(m, w, None, (-2.9, 2.9) if i == 1 else (0,) if i else ())
        if L == 0:
            for s in (-1, 1): fbox(m, w, WOOD, *sorted((s*(h+.03), s*(h-.14))), .14, y-.02, 0, .03, T_, 'btolr')
        if L == 0: m.face(M, [w.p(-h, 0), w.p(h, 0), w.p(h, y)]+([w.p(0, line(0))] if i > 1 else [])+[w.p(-h, y)], sh(0, 1.5), w.n)
        else:
            ge = grime(y, eave=1); wall(m, w, M, -h, h, 0, y, H[i], sh if i < 2 else lambda u, yy: tuple(c*ge(u, yy) for c in hexc(col)))
            for s in (-1, 1): fbox(m, w, WOOD, *sorted((s*(h+.03), s*(h-.14))), .14, y-.02, 0, .03, T_, 'bto')
            if i > 1:
                for a, b in ((-hd, 0), (0, hd)): m.face(M, [w.p(a, y), w.p(b, y), w.p(b, line(b)), w.p(a, line(a))], [sh(a, 1.5)]*2+[sh(b, y-.2), sh(a, y-.2)], w.n)
                window(m, w, 0, 3.35, .55, .5, WOOD, trim=WOOD, bars=(0, 0), depth=.02, sill=False)
        for h_ in H[i]:
            if h_[2]: window(m, w, (h_[0]+h_[1])/2, h_[2], 1.1, .95, WOOD, trim='plain', depth=.1, lintel=(WOOD, T_), bars=(2, 1))
    door(m, F[0], 0, 1.1, 2.15, WOOD, 'plain', '#33566f', trim='plain', planks=True, depth=.1, step=bool(L)); steps(m, F[0], 0, 1, ST, dep=.95); barndoor(m, F[1], 0, 3.8, 2.6, WOOD, '#e0dccf', depth=.1)
    gableroof(m, 0, 0, W, D, y, rise, o, 'x', edge=WOOD, edgecol=T_, mat='paint-roof', soffit=(WOOD, '#7f6a50'), ridge='paint-roof-boards'); lantern(m, F[0], .85, 1.95)
    P = F[1].p
    fbox(m, F[1], ST, -1.75, 1.75, -2.4, 0, .05, 2.0, [.74, .74, .95, .95], 'bo')
    if L:
        fbox(m, F[1], WOOD, -1.7, 1.7, 0, .08, .05, 1.95, '#77654f', 'bo')  # the slip, boarded down to the water
    def fishbox(x, yy, z, a, c):
        F_ = Wall((x, yy, z), (math.cos(a), 0, math.sin(a)), (-math.sin(a), 0, math.cos(a))); w, d, h = .4, .26, .26
        if L == 0: fbox(m, F_, 'plain', -w, w, 0, h, -d, d, c, 'o'); return
        for q in range(2): fbox(m, F_, WOOD, -w, w, q*.13+.005, q*.13+.115, -d, d, c, 'to')
        fbox(m, F_, WOOD, -w, w, 0, .2, -d, d, tuple(v*.45 for v in hexc(c)), 'oflrb');
        for s in (-1, 1): fbox(m, F_, WOOD, s*(w-.03)-.03, s*(w-.03)+.03, 0, h, d, d+.02, tuple(v*.85 for v in hexc(c)), 'bo')
    for x, yy, z, a, c in ((2.6, 0, 3.55, .1, '#4a6a8a'), (2.65, .27, 3.52, -.08, '#a87a4a'), (2.55, .54, 3.56, .2, '#4a6a8a'), (3.45, 0, 3.6, .3, '#a87a4a'), (3.4, .27, 3.62, .12, '#b8b09c'))[:2 if m.lite else 5]:
        with m.stand(2.6 if x < 3 else 3.45, 3.55): fishbox(x, yy, z, a, c)
    def pot(x, z, a, yy=0):  # a lobster pot: a slatted floor, hoops, netting
        if L == 0: box(m, 'plain', (x, yy, z), (.7, .38, .45), '#4e5a4c', a); return
        c, s = math.cos(a), math.sin(a); Q = lambda u, h, d: (x+u*c-d*s, yy+h, z+u*s+d*c); n = 6 if L == 1 else 10
        arc = [(.22*math.cos(math.pi*t/n), .05+.33*math.sin(math.pi*t/n)) for t in range(n+1)]
        for u in (-.34, 0, .34): tube(m, 'plain', [Q(u, h, d) for d, h in arc], .016, 3 if L == 1 else 5, '#7a5a3a', False)
        for (d0, h0), (d1, h1) in zip(arc, arc[1:]): m.face('plain', [Q(-.33, h0*.97, d0*.97), Q(.33, h0*.97, d0*.97), Q(.33, h1*.97, d1*.97), Q(-.33, h1*.97, d1*.97)], '#3f5348' if L == 1 else '#46594e', (0, 1, 0))
        for u in (-.33, .33): m.face('plain', [Q(u, h*.97, d*.97) for d, h in arc], '#33443b', (u, 0, 0))
        fbox(m, Wall((x, yy, z), (c, 0, s), (-s, 0, c)), WOOD, -.37, .37, 0, .05, -.24, .24, '#7a5a3a', 'o')
    for x, z, a, yy in ((-2.6, 3.6, .1, 0), (-3.4, 3.62, -.1, 0), (-3.0, 3.6, .05, .39))[:0 if m.lite else 3]:
        with m.stand(-3.0, 3.6): pot(x, z, a, yy)
    if L and not m.lite:
        for i, (x, z, c) in enumerate(((-2.1, 4.3, '#d0542c'), (-2.35, 4.45, '#e2dccb'), (3.0, 4.45, '#d0542c'), (-3.2, 4.8, '#e0a838'))):
            with m.stand(x, z): lathe(m, 'plain', (x, 0, z), [(0, 0), (.13, .06), (.17, .17), (.13, .28), (.03, .34), (0, .36)], 10 if L > 1 else 7, c)

# ---------------------------------------------------------------- which files

ALL = ('low', 'low-plain', 'steep', 'mid')
HOUSES = [('deco-2-shop', deco, ('low-plain',), 'flat'), ('townhouse-2', townhouse, ALL, 0), ('townhouse-3', townhouse, ('low', 'low-plain', 'mid'), 0), ('townhouse-2-shop', townhouse, ALL, 0), ('townhouse-3-shop', townhouse, ('low', 'low-plain', 'mid'), 0),
          ('townhouse-3w', townhouse, ('low',), 0), ('townhouse-4w', townhouse, ('low',), 0), ('townhouse-3w-shop', townhouse, ('low',), 0), ('villa', villa, ('low', 'low-plain', 'mid'), 0),
          ('stone-cottage', stonecottage, ('low', 'low-plain'), 0), ('farmhouse', farmhouse, ('low', 'low-plain'), 0), ('barn-timber', barntimber, ('wide',), 'gable'), ('boat-shed', boatshed, ('low', 'low-plain', 'mid'), 'gable'),
          ('cottage', cottage, tuple(FAM), 0), ('cottage-b', cottage, tuple(FAM), 0), ('chalet', chalet, ('wide',), 'gable'), ('chalet-snow', chalet, ('wide',), 'gable'), ('alpine-house', alpine, ('wide',), 'gable'),
          ('alpine-house-2', alpine, ('wide',), 'gable'), ('alpine-house-shop', alpine, ('wide',), 'gable'), ('timber-house', timberhouse, ('steep', 'steep-plain'), 'gable'), ('timber-house-l', timberhouse, ('steep', 'steep-plain'), 'gable'),
          ('timber-house-shop', timberhouse, ('steep', 'steep-plain'), 'gable'), ('cabin', cabin, ('steep', 'steep-plain'), 'gable'), ('adobe', adobe, ('low-plain',), 'flat'), ('adobe-2', adobe, ('low-plain',), 'flat'), ('adobe-s', adobe, ('low-plain',), 'flat')]
FORMS = {'low': ('hip', 'gable'), 'low-plain': ('hip', 'gable', 'flat'), 'steep': ('gable', 'hip'), 'steep-plain': ('gable',), 'mid': ('gable',), 'wide': ('gable',)}

def files():
    for name, build, fams, only in HOUSES:
        for fam in fams:
            for form in FORMS[fam]:
                if only and form != only: continue
                yield (f'{name}-flat' if form == 'flat' else f'{name}-{form}-{fam}'), name, build, FAM[fam], form

def build(file, name, make, fam, form, L, ext, mode, lite=False):
    kit.MODE = mode; m = Mesh(file+ext, L, lite); make(m, name, fam, form); return m

def seat(m, name):
    """What the placing code needs of a house (seating.json), measured from its mesh."""
    fs = [(k, f, 0, 0) for k, v in m.faces.items() for f in v]; pts = [c[0] for k, f, _, _ in fs for c in f]; sills = []; d = m.seat; q = d['steps']; end = name in ('cottage', 'cottage-b', 'chalet', 'chalet-snow')
    allf = fs+[(k, f, x, z) for x, z, faces, _ in m.stands for k, v in faces.items() for f in v]
    for k, f, _, _ in fs:
        if k != 'windows': continue
        p = [c[0] for c in f]; n = cross(sub(p[1], p[0]), sub(p[2], p[0])); lo = min(c[1] for c in p)
        if lo > 0 and (abs(n[0]) > abs(n[2]) or n[2] > 0): sills.append(lo)
    w = [c[0] for k, f, _, _ in allf if k.startswith('paint-wall') for c in f] or pts
    wall = d['door'][0] if end else d['door'][1]
    return dict(door=d['door'], steps={k: v if k == 'side' else round(v, 3) for k, v in q.items()}, stepsDepth=round(q['x1']-wall if end else wall-q['z0'], 3), lowestSill=round(min(sills), 3), footing=round(min(p[1] for p in pts), 3), endOn=end)

NOTES = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../build/houses')   # (not tracked by git)

# Triangles a full house may have where it's over 2,000 (150 of them for its back).
OVER = {'townhouse-3-shop-hip-low': 2057, 'townhouse-3w-shop-hip-low': 2061, 'villa-hip-low': 2435, 'villa-gable-low': 2301, 'villa-hip-low-plain': 2275,
        'villa-gable-low-plain': 2141, 'villa-flat': 2053, 'villa-gable-mid': 2141, 'farmhouse-hip-low': 2058, 'farmhouse-gable-low': 2000,
        'chalet-gable-wide': 2087, 'chalet-snow-gable-wide': 2209, 'alpine-house-2-gable-wide': 2160, 'alpine-house-shop-gable-wide': 2249}

def main():
    want = [a for a in sys.argv[1:] if a not in ('--lite', '--seats')]; lite = '--lite' in sys.argv; out, total, seats = OUT if not lite else NOTES+'/lite/Base/models/houses', 0, {}
    os.makedirs(out, exist_ok=True)
    for file, name, make, fam, form in files():
        if want and not any(w in file for w in want): continue
        head = [f'{name}: {form} roof' + ('' if form == 'flat' else f', {fam.name} family') + '. Built by Tools/models/gen/houses.py; change it there.']
        if lite:  # the most of a house that keeps to 800 triangles
            for mode in ('back', 'sides', 'all'):
                m = build(file, name, make, fam, form, 1, '.lite', mode, True)
                if m.tris() <= 800: break
            m.write(os.path.join(out, file+'.obj'), head); print(f'{file:36} lite {m.tris():5} {mode}')
        else:
            n = []
            for L, ext, mode in ((1, '', 'back'), (2, '.hi', 'none'), (0, '.far', 'none')):
                for mode in (('none',) if not L else ('none', 'back', 'sides') if L > 1 or not name.startswith('townhouse') else ('back', 'sides')):  # full: as many real openings at the back as it can pay for
                    m = build(file, name, make, fam, form, L, ext, mode)
                    if m.tris() <= (7000 if L == 2 else OVER[file]+150 if file in OVER else 2000): break
                if L == 1: used = mode
                m.write(os.path.join(out, file+ext+'.obj'), head); n.append(m.tris())
                if L == 1: seats[file] = seat(m, name)
            print(f'{file:36} full {n[0]:5} hi {n[1]:5} far {n[2]:4} {used}')
        total += 1
    if '--seats' in sys.argv and seats and not want:
        os.makedirs(NOTES, exist_ok=True)
        with open(NOTES+'/seating.json.tmp', 'w') as o: json.dump(seats, o, indent=1)
        os.replace(NOTES+'/seating.json.tmp', NOTES+'/seating.json')
    print(total, 'houses')
if __name__ == '__main__': main()
