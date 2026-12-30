"""The roadside scenes scene-a* to scene-i* (Content/Base/models/scenes): run `python3 scenes_1.py [names...]`.
Every part keeps its name and pivot (docs: AGENTS.md, "Named parts"). The road is on the -x side."""
import sys
from scene_parts import *
SC, EXTRA, SEED = {}, {}, {}
def scene(name, mats=None, seed=None, **k):
    def d(fn): SC[name] = (fn, k); EXTRA[name] = mats or {}; SEED[name] = seed or name; return fn
    return d

# ======================================================================= farmsteads
def laundry(s, x0, x1, z, h, cloths):
    """A washing line (drape: at its height over the ground): `cloths` [(kind, middle, colour)], pegged and creased."""
    k = dict(ao=False); L = x1-x0; sag = lambda x: h-.10*4*((x-x0)/L)*(1-(x-x0)/L)
    if s.lod: s.tube('drape-rope', '#d9d6cc', [(lerp(x0, x1, i/8), sag(lerp(x0, x1, i/8)), z) for i in range(9)], .006, 3, caps=False, **k)
    for i, (kind, xm, col) in enumerate(cloths):
        def pan(a, b, y0, y1, p=0, taper=0):     # a hanging panel, creased from the pegs down
            def f(u, v):
                y = lerp(y0, y1, v); w = 1-taper*(1-v); x = xm+lerp(a, b, u)*w; return (x, sag(x)-.012+y, z+(.05*sin(u*7+i*2+p)*(1-v)+.03*sin(u*13+i)*(1-v*.7)+.04*(1-v)**2) if s.lod else z)
            s.sheet('drape-cloth', col, f, s.n(1, 5, 12), s.n(1, 3, 8), crease=60, vary=.03, **k)
        if kind == 'sheet': pan(-.62, .62, -.98, 0)
        elif kind == 'towel': pan(-.30, .30, -.68, 0)
        elif kind == 'shirt': pan(-.27, .27, -.70, 0); pan(-.44, -.27, -.46, -.02, 1); pan(.27, .44, -.46, -.02, 2)
        elif kind == 'trousers': pan(-.21, -.012, -.95, 0, 0, .1); pan(.012, .21, -.95, 0, 1, .1)
        if s.lod:
            for e in (-.24, .24) if kind != 'sheet' else (-.58, 0, .58): s.box('drape-timber', '#c9a873', xm+e*.8-.008, xm+e*.8+.008, sag(xm+e*.8)-.05, sag(xm+e*.8)+.03, z-.012, z+.012, skip='d', **k)

def churn(s):
    """A milk churn: a shouldered can, two handles and a mushroom lid."""
    n = s.n(6, 10, 24); s.lathe('steel', '#a2a7ab', [(.172, 0), (.172, .41), (.13, .50), (.108, .54), (.108, .575)] if s.lod == 1 else [(.165, 0), (.18, .012), (.18, .035), (.172, .05), (.172, .40), (.165, .44), (.13, .50), (.108, .54), (.108, .575)] if s.lod else [(.175, 0), (.172, .42), (.11, .55)], n, crease=35, top=False)
    s.lathe('steel', '#8d9296', [(.128, .565), (.135, .58), (.135, .615), (.115, .635), (.06, .648), (.05, .665), (.05, .685), (.001, .69)] if s.lod == 2 else [(.135, .575), (.135, .615), (.05, .65), (.05, .69)] if s.lod else [(.13, .57), (.12, .64), (.001, .68)], n, crease=35, top=False)
    if s.lod:
        for g in (-1, 1): s.tube('steel', '#8d9296', [(g*.155, .44, 0), (g*.20, .47, 0), (g*.20, .54, 0), (g*.106, .555, 0)], .009, s.n(3, 4, 7), caps=False)

def stone_trough(s, col='#a09683', L=.95, w=.35, h=.50, y0=-.1, mat='granite'):
    s.box(mat, col, -w, w, y0, h, -L, L, b=.03, skip='du')
    i = .075; P = lambda a, y: [(-w+a, y, -L+a), (w-a, y, -L+a), (w-a, y, L-a), (-w+a, y, L-a)]
    A, B, C = P(.03 if s.lod else 0, h), P(i, h-.01 if s.lod else h), P(i+.02, h-.09)
    s.add([[A[j], B[j], B[(j+1) % 4], A[(j+1) % 4]] for j in range(4)] + [[B[j], C[j], C[(j+1) % 4], B[(j+1) % 4]] for j in range(4)], mat, col, ao=False, tone=lambda q, n, c: tuple(x*(.8 if q[1] < h-.05 else 1) for x in c))
    s.add([[C[3], C[2], C[1], C[0]]], 'water', '#4e6b73', ao=False)

def chimney(s, x0, x1, z0, z1, y0, y1, mat, col, pots=1, pot='#b0623f', capmat='granite', capcol='#a9a294'):
    s.box(mat, col, x0, x1, y0, y1, z0, z1, skip='du', ao=False); s.box(capmat, capcol, x0-.05, x1+.05, y1, y1+.08, z0-.05, z1+.05, b=.012, ao=False)
    for i in range(pots):
        with s.push(((x0+x1)/2, y1+.08, lerp(z0, z1, (i+1)/(pots+1)))): s.lathe('terracotta', pot, [(.13, 0), (.115, .03), (.10, .24), (.125, .26), (.125, .31)] if s.lod else [(.12, 0), (.11, .3)], s.n(5, 10, 18), top=False, ao=False); s.lathe('terracotta', '#2a211c', [(.125, .31), (.09, .31), (.08, .1), (.001, .1)] if s.lod else [(.11, .3), (.001, .29)], s.n(5, 10, 18), top=False, ao=False)

def ridge_tiles(s, mat, col, p0, p1, r=.11, n=9):
    """Half-round tiles lapped along a ridge."""
    L = length(sub(p1, p0)); m = 1 if s.lod == 0 else round(L/(.45 if s.lod == 2 else .9)); k = s.n(2, 4, 8); a = unit(sub(p1, p0)); e = cross((0, 1, 0), a); F = []
    for i in range(m):
        q0, q1 = add(p0, mul(a, L*i/m-.02*(i > 0))), add(p0, mul(a, L*(i+1)/m)); C = lambda q, rr: [add(q, add(mul(e, rr*cos(pi*j/k)), (0, rr*.8*sin(pi*j/k), 0))) for j in range(k+1)]; A, B = C(q0, r*1.06), C(q1, r*.96)
        F += [[A[j], B[j], B[j+1], A[j+1]] for j in range(k)] + [[*A], [*reversed(B)]]
    s.add(F, mat, col, crease=50, ao=False)

def gutter(s, x, y, z0, z1, down=None, col='#4a4d50', out=-1, y0=.1):
    """A half-round gutter along z on the eaves at x, and a downpipe to the ground at z = `down`."""
    if s.lod == 0: return
    k = s.n(2, 5, 8); r = .06; F = [[(x+out*r*cos(pi*j/k), y-r*sin(pi*j/k), a) for a, j in ((z0, i), (z1, i), (z1, i+1), (z0, i+1))] for i in range(k)]
    F = [f if out > 0 else list(reversed(f)) for f in F]; s.add(F, 'iron', col, crease=50, ao=False); s.add([list(reversed([add(p, (0, .004, 0)) for p in f])) for f in F], 'iron', col, ao=False, crease=50)
    if down is not None: w = x-out*(abs(x)-.05 if x < 0 else 0); s.tube('iron', col, [(x, y-r, down), (x, y-.14, down), (w, y-.42, down), (w, y0, down), (w+out*.10, y0-.06, down)], .038, s.n(3, 6, 10), caps=False)

def painted(col, wall, roof, white='#f6f6f6'):
    """A house's paint (AGENTS.md, villages.json, "Paints"): `col` and a building material, until a place's style gives its own."""
    lin = lambda h: [(c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4) for c in (int(h[i:i+2], 16)/255 for i in (1, 3, 5))]
    enc = lambda c: round(255*min(1, c*12.92 if c <= .0031308 else 1.055*c**(1/2.4)-.055))
    return {'color': '#%02x%02x%02x' % tuple(enc(a/b) for a, b in zip(lin(col), lin(white))), 'build': {'wall': wall, 'roof': roof}}
PAINT = '#f6f6f6'     # the painted faces' own colour: the paint times their shading
FARM = {**WEATHERED, 'steel': WORN['steel'], 'drape-steel': WORN['drape-steel']}
def farm_mats(stone, plaster, tile, barn, **x):
    """The house's walls (`plaster`), roof and stack and the barn's roof (`barn`: colour, building material) are a house model's paints, so
    a yard takes its country's; the barn's boards, the stone, doors and gates keep their own."""
    return {**FARM, 'stone': stone, 'paint-wall': painted(plaster, 'render', 'pantile'), 'paint-chimney': painted(plaster, 'render', 'screed'), 'paint-roof': painted(tile, 'pantile', 'pantile'),
            'paint-roof-none': {'color': painted(tile, 'pantile', 'pantile')['color']}, 'paint-roof-rr': painted(barn[0], barn[1], barn[1]), **x}
@scene('scene-farmstead', farm_mats(look('stone-coursed', 1.7, .6), '#e0cda8', '#a8593c', ('#6c7177', 'slate')), seed='farm', kind='temperate')
@scene('scene-farmstead-warm', farm_mats(look('stone-wall', 2, .7), '#ddb98a', '#a8593c', ('#a8624a', 'pantile')), seed='farm', kind='warm')
@scene('scene-farmstead-alpine', farm_mats(look('stone-mossy', 2, .75), '#e9e4d6', '#8b5a45', ('#5a4a3d', 'shingle'), **DARK_PLANKS), seed='farm', kind='alpine')
def farmstead(s, kind):
    alp, warm = kind == 'alpine', kind == 'warm'
    wall = {'temperate': '#a59b88', 'warm': '#c0ae90', 'alpine': '#98968a'}[kind]; moss = ('#6f7d4c', .55) if alp else ('#8a8a62', .25) if not warm else None
    trim = '#8a6a48' if alp else '#e4dfd0'; shut = {'temperate': '#4f6b5a', 'warm': '#5d7f93', 'alpine': '#7a3527'}[kind]
    # -- the washing line and the gate (drape: on the ground under each corner)
    s.main(); field_gate(s, (-15.0, -2.05), (-11.08, -.90))
    W = {'temperate': [('towel', 1.0, '#3a6ea5'), ('shirt', 2.0, '#efece4'), ('trousers', 2.95, '#47566e'), ('sheet', 4.25, '#f2efe7')], 'warm': [('sheet', 1.45, '#f2efe7'), ('shirt', 2.75, '#c9584a'), ('towel', 3.65, '#d9b45a'), ('towel', 4.55, '#5f8fae')],
         'alpine': [('shirt', 1.0, '#a5483e'), ('trousers', 1.85, '#5a4a3a'), ('towel', 2.7, '#e8ddb8'), ('sheet', 4.15, '#efece4')]}[kind]
    laundry(s, .5, 5.5, -12.4, 1.95, W)
    # -- the house: two storeys, its long front to the road, tiled, a stack at one end
    s.part('footing-1', (3.75, 0, -7)); H = 4.4; Rg = 5.72
    s.box('paint-wall', PAINT, 0, 6.5, .3, H, -4.75, 4.75, skip='ud')
    s.add([[(6.5, H, -4.75), (0, H, -4.75), (3.25, Rg-.09, -4.75)], [(0, H, 4.75), (6.5, H, 4.75), (3.25, Rg-.09, 4.75)]], 'paint-wall', PAINT, ao=False)
    footing(s, 'stone', wall, 0, 6.5, -4.75, 4.75, .45, -3.2, cope=('granite', '#b3a88f'))
    steps(s, -.04, .45, .42, 1.86, 1, -3.0, n=11, mat='stone', col=wall)
    with s.push((3.25, 0, 0), yaw=180): cellar_door(s, -3.31, -1.2); [cellar_window(s, -3.31, z) for z in (-3.4, .9, 3.2)]
    for yw in (90, -90):
        with s.push((3.25, 0, 0), yaw=yw): [cellar_window(s, -4.81, z) for z in (-1.7, 1.7)]
    for f in slopes('z', -.35, 6.85, -5.1, 5.1, H-.09, Rg, sag=.03): roof(s, 'paint-roof', PAINT, f, s.n(1, 4, 8), s.n(1, 2, 4), .09, under='timber', ucol='#6b553e', edge=trim)
    ridge_tiles(s, 'paint-roof-none', PAINT, (3.25, Rg-.01, -5.1), (3.25, Rg-.01, 5.1), .12)
    chimney(s, 4.38, 4.98, 2.36, 2.96, 4.7, 6.35, 'paint-chimney', PAINT, 1)
    gutter(s, -.40, H-.09, -5.05, 5.05, down=-4.5, y0=-1.8)
    if s.lod:
        for z in (x*.6 for x in range(-7, 8)): s.box('timber-x', '#6b553e', -.32, .02, H-.20, H-.10, z-.04, z+.04, skip='ru', ao=False)
    lit = ('glow', '#8a6a38'); lin, sil = (('timber-z', '#7a5c3e'), ('timber-z', '#7a5c3e')) if alp else (('granite', '#b3a88f'), ('granite', '#b3a88f'))
    for z0, z1 in ((-3.27, -2.42), (3.0, 3.85)):
        casement(s, 0, 1.32, 2.20, z0, z1, glow=lit, frame_='#e9e5da', lintel=lin, sill=sil); shutter(s, 0, 1.29, 2.23, z0-.46, z0-.03, shut); shutter(s, 0, 1.29, 2.23, z1+.03, z1+.46, shut)
        casement(s, 0, 3.05, 3.85, z0+.04, z1-.04, frame_='#e9e5da', lintel=lin, sill=sil)
        shutter(s, 0, 3.02, 3.88, z0-.40, z0, shut); shutter(s, 0, 3.02, 3.88, z1, z1+.40, shut)
    casement(s, 0, 3.17, 3.85, .80, 1.48, frame_='#e9e5da', lintel=lin, sill=sil)
    plank_door(s, 0, .46, 2.40, .69, 1.59, '#4f6244', mat='painted-planks', frame_='#e4dfd0', step=None)
    # a slated hood on brackets over the door, a bench by it
    s.sheet('paint-roof', PAINT, lambda u, v: (lerp(-.75, 0, v), lerp(2.62, 2.96, v), lerp(.42, 1.86, u)), 1, 1, ao=False, thick=0); s.add([[(-.75, 2.58, 1.86), (-.75, 2.58, .42), (0, 2.92, .42), (0, 2.92, 1.86)][::1]], 'timber-x', '#5a4732', ao=False)
    s.add([[(-.75, 2.58, .42), (-.75, 2.58, 1.86), (-.75, 2.62, 1.86), (-.75, 2.62, .42)]], 'timber-z', trim, ao=False)
    if s.lod:
        for z in (.50, 1.78): s.beam('timber', trim, (-.03, 2.20, z), (-.66, 2.62, z), .06, ends='du', ao=False); s.box('timber-post', trim, -.07, 0, 2.09, 2.84, z-.035, z+.035, skip='r', ao=False)
    for yaw, wins in ((90, ((-1.6, 1.35), (-4.7, 1.35), (-3.1, 3.05))), (-90, ((1.6, 1.35), (3.1, 3.05))), (180, ((-2.8, 1.35), (.2, 1.35), (2.9, 1.35), (-2.8, 3.05), (2.9, 3.05)))):
        with s.push((3.25, 0, 0), yaw=yaw):
            for c, y in wins:
                c = c if yaw == 180 else c+3.25*(1 if yaw == 90 else -1); casement(s, -(3.25 if yaw == 180 else 4.75), y, y+.80, c-.38, c+.38, frame_='#e9e5da', lintel=lin if s.lod == 2 else None, sill=sil)
    # -- the barn: gable to the road, great doors, a loft hatch under its hoist
    s.part('footing-2', (2, 0, 7.5)); E, T = 4.32, 7.10
    clad, cc, rc = {'temperate': ('painted-planks', '#8a4433', '#6c7177'), 'warm': ('stone', '#c4b290', '#a8624a'), 'alpine': ('planks', '#7a5233', '#5a4a3d')}[kind]
    footing(s, 'stone', wall, 0, 8, -5, 5, .95, -3.2, .06)
    s.prism('stone', wall, [(-2.5, -3), (-.05, -3), (-.05, .30), (-2.5, -.52)], -2.05, 2.05)      # a cobbled ramp up to the doors, most of it under level ground
    with s.push((4, 0, 0), yaw=180): cellar_door(s, -4.07, 0, w=1.6, h=1.9); [cellar_window(s, -4.07, z) for z in (-3.2, 3.2)]
    for yw in (90, -90):
        with s.push((4, 0, 0), yaw=yw): [cellar_window(s, -5.07, z) for z in (-2, 2)]
    s.box(clad, cc, 0, 8, .9, E+.12, -5, 5, skip='ud', ao=False, tone=lambda q, n, c: tuple(x*lerp(.8, 1, clamp((q[1]-.9)/2)) for x in c))
    G = [(-5, E+.12), (0, T-.12), (5, E+.12)]; s.add([[(0, y, z) for z, y in (G[0], G[2], G[1])], [(8, y, z) for z, y in (G[2], G[0], G[1])]], clad, cc, ao=False)
    for f in slopes('x', -.75, 8.75, -5.75, 5.75, 4.20, T, sag=.05): roof(s, 'paint-roof-rr', PAINT, f, s.n(1, 4, 8), s.n(1, 2, 4), .10, under='timber', ucol='#5d4a38', edge=trim)
    ridge_tiles(s, 'terracotta' if warm else 'iron', rc, (-.75, T-.01, 0), (8.75, T-.01, 0), .11)
    if s.lod:       # rafter feet, verge boards and corner posts
        for g in (-1, 1):
            for x in (.2+i*.95 for i in range(9)): s.box('timber-z', '#5d4a38', x-.05, x+.05, 4.14, 4.26, g*5.35-.33, g*5.35+.33, skip='u', ao=False)
            if not warm: s.box(grain(clad, (0, 1, 0)), trim if not alp else '#5f3f28', -.05, .10, .95, 4.45, g*5-.09, g*5+.09, skip='d', ao=False, b=-.01)
    door = {'temperate': '#6e3528', 'warm': '#5a4632', 'alpine': '#4f3826'}[kind]; dm = 'painted-planks' if kind == 'temperate' else 'planks' if alp else 'timber-post'; fr = trim if not warm else '#7a5f43'
    fm = 'painted-planks' if kind == 'temperate' else 'timber'
    for g in (-1, 1):       # two leaves, framed and braced
        a, b = sorted((g*.03, g*1.74)); s.box(dm, door, -.17, -.02, .32, 3.22, a, b, skip='r', ao=False, b=.008); q = dict(skip='r', ao=False, b=-.006)
        if s.lod:
            for y in (.34, 1.70, 3.04): s.box(grain(fm, (0, 0, 1)), fr, -.205, -.17, y, y+.16, a+.16, b-.16, **q)
            for z in (a, b-.16): s.box(grain(fm, (0, 1, 0)), fr, -.205, -.17, .34, 3.20, z, z+.16, **q)
            z0, z1 = (b-.16, a+.16) if g > 0 else (a+.16, b-.16)
            for y in (.50, 1.86): s.beam(fm, fr, (-.186, y, z0), (-.186, y+1.18, z1), .032, .13, side=(1, 0, 0), ends='du', ao=False)
            s.tube('iron', '#2a2b2d', [(-.205, 1.35, g*.11), (-.26, 1.35, g*.11), (-.26, 1.6, g*.11), (-.205, 1.6, g*.11)], .012, 4, caps=False)
            for y in (.74, 2.9): s.box('iron', '#2a2b2d', -.222, -.206, y-.03, y+.03, *sorted((g*.75, g*1.80)), skip='r', ao=False)
        else:
            for y in (.34, 1.70, 3.04): s.add([[(-.176, y, a), (-.176, y, b), (-.176, y+.16, b), (-.176, y+.16, a)]], 'painted-planks' if kind == 'temperate' else 'timber-z', fr, ao=False)
            z0, z1 = (b-.1, a+.1) if g > 0 else (a+.1, b-.1)
            for y in (.46, 1.80): d = (z1-z0)*.06; s.add([[(-.177, y, z0), (-.177, y, z0+abs(d)*3), (-.177, y+1.28, z1), (-.177, y+1.28, z1-abs(d)*3)]], 'painted-planks' if kind == 'temperate' else 'timber-z', fr, ao=False)
    s.box('timber-z', fr, -.14, .0, 3.24, 3.46, -2.0, 2.0, skip='r', b=.012, ao=False)
    for z in (-1.88, 1.88): s.box('timber-post', fr, -.12, .0, .2, 3.24, z-.10, z+.10, skip='rd', ao=False)
    s.box(dm, door, -.09, -.01, 4.28, 5.22, -.52, .52, skip='r', ao=False)
    if s.lod == 0: s.box('timber-z', fr, -.05, 0, 4.20, 5.33, -.61, .61, skip='r', ao=False)
    if s.lod:
        for z in (-.58, .52): s.box('timber-post', fr, -.12, 0, 4.22, 5.28, z, z+.09, skip='r', ao=False)
        for y in (4.20, 5.24): s.box('timber-z', fr, -.12, 0, y, y+.09, -.58, .61, skip='r', ao=False)
        s.box('timber-x', '#6b553e', -.70, 0, 5.75, 5.90, -.07, .07, b=.01, skip='r', ao=False); s.tube('rope', '#a08a62', [(-.60, 5.76, 0), (-.60, 5.15, 0)], .012, 4); s.tube('iron', '#3a3b3d', [(-.60, 5.16, 0), (-.60, 5.06, 0), (-.55, 5.01, 0), (-.51, 5.07, 0)], .011, 4)
        with s.push((4, 0, 0), yaw=180):       # the back gable: two windows and a loft light
            for y, c in ((1.7, -2.6), (1.7, 2.6), (4.35, 0)): casement(s, -4, y, y+.70, c-.42, c+.42, frame_=fr, bars=(1, 1), mat='painted-planks')
        with s.push((4, 0, 0), yaw=-90):
            for c in (-2, 2): casement(s, -5, 1.7, 2.35, c-.4, c+.4, frame_=fr, bars=(1, 1), mat='painted-planks')
        with s.push((4, 0, 0), yaw=90):
            for c in (-2, 2): casement(s, -5, 1.7, 2.35, c-.4, c+.4, frame_=fr, bars=(1, 1), mat='painted-planks')
        for z in (-3.6, 3.6): casement(s, 0, 1.7, 2.35, z-.4, z+.4, frame_=fr, bars=(1, 1))
    # -- the yard's walls
    W = [((-15, -12.524), 'z'), ((-15, -9.574), 'z'), ((-15, -6.624), 'z'), ((-15, -3.674), 'z'), ((-15, 3.674), 'z'), ((-15, 6.624), 'z'), ((-15, 9.574), 'z'), ((-15, 12.524), 'z')] + [((-13.5+3*i, -14), 'x') for i in range(4)] + [((-13.7+2.6*i, 14), 'x') for i in range(5)]
    for i, ((x, z), a) in enumerate(W):
        s.part(f'stand-{i+3}', (x, 0, z)); e = {3: 'b', 4: 'a'}.get(i, '') if a == 'z' else {8: 'a', 11: 'b', 12: 'a', 16: 'b'}.get(i, '')
        if s.lod == 0: e = 'ab' if e else ''
        L = 3.02 if i < 12 else 2.62; wall_stones(s, L, 1.02, .56, a, col=wall, seed=i, moss=moss, ends=e)
    for n, z in ((20, -2.2), (21, 2.2)):
        s.part(f'stand-{n}', (-15, 0, z)); s.box('granite', wall, -.15, .15, -.2, 1.35, -.15, .15, b=.02, skip='d'); s.box('granite', wall, -.18, .18, 1.35, 1.43, -.18, .18, b=.02) if s.lod else None
        if s.lod and n == 20:
            for y in (.35, 1.05): s.box('steel', '#6f7478', .10, .19, y-.02, y+.02, .13, .17)
    s.part('stand-22', (-15, 0, 1.936)); s.cyl('steel', '#8f9498', (3.93, .10, -2.835), (3.93, 1.27, -2.835), .027, n=s.n(3, 6, 10)); s.box('steel', '#6f7478', 3.90, 3.99, .72, .76, -2.86, -2.76) if s.lod else None
    for n, z in ((23, -3.2), (24, -3.75)): s.part(f'stand-{n}', (-15.9, 0, z)); churn(s)
    s.part('stand-25', (-8, 0, 9.5)); haystack(s, 1.82, 3.05, 1)
    s.part('stand-26', (-12.5, 0, 6)); stone_trough(s, wall)
    for n, x in ((27, .5), (28, 5.5)):
        s.part(f'stand-{n}', (x, 0, -12.4)); round_post(s, 'timber', '#796148', 0, 0, .042, -.2, 2.03); s.box('timber-z', '#796148', -.03, .03, 1.86, 1.92, -.22, .22, b=-.006) if s.lod else None

# ======================================================================= log buildings: the alp hut and the hay barn
def log_walls(s, x0, x1, z0, z1, y0, y1, yR, col, h=.20, t=.15, over=.16, seed=0, mat='planks', gap=None):
    """Walls of squared logs laid course on course, crossed and notched at the corners, the gables (x = x0, x1) going
    on up to yR. `gap` (z0, z1, y0, y1): an opening in the front (x0)."""
    R = random.Random(f'logs{seed}'); n = round((y1-y0)/h); h = (y1-y0)/n; m = max(1, round((yR-y1)/h)); zm = (z0+z1)/2; X, Z = grain(mat, (1, 0, 0)), grain(mat, (0, 0, 1))
    if s.lod == 0:
        s.box(mat+'-x', col, x0, x1, y0, y1, z0, z1, skip='ud', ao=False); s.add([[(x0, y1, z0), (x0, y1, z1), (x0, yR, zm)], [(x1, y1, z1), (x1, y1, z0), (x1, yR, zm)]], Z, col, ao=False); return
    sh = lambda y: lerp(.80, 1.04, clamp((y-y0)/1.2))
    def C(y): k = sh(y)*R.uniform(.88, 1.12); return tuple(clamp(v*k) for v in rgb(col))
    b = dict(b=.022 if s.lod == 2 else 0, ao=False)
    for i in range(n+m):
        y = y0+i*h; j = R.uniform(0, .012)
        for g, x in ((-1, x0), (1, x1)):      # the gable walls' logs, along z
            a, e = (z0-over*R.uniform(.7, 1.1), z1+over*R.uniform(.7, 1.1)) if i < n else (lerp(z0, zm, (i-n+.0)/m)+.02, lerp(z1, zm, (i-n+.0)/m)-.02)
            sp = [(a, e)]
            if g < 0 and gap and y+h/2 > gap[2] and y+h/2 < gap[3]: sp = [(a, gap[0]), (gap[1], e)]
            for a, e in sp:
                if e-a > .08: s.box(Z, C(y), min(x, x-g*t)-(j if g < 0 else 0), max(x, x-g*t)+(j if g > 0 else 0), y+.006, y+h-.006, a, e, skip='l' if g > 0 else 'r', **b)
        if i < n:
            for g, z in ((-1, z0), (1, z1)): s.box(X, C(y), x0-over*R.uniform(.7, 1.1), x1+over*R.uniform(.7, 1.1), y+.006+h*.0, y+h-.006, min(z, z-g*t)-(j if g < 0 else 0), max(z, z-g*t)+(j if g > 0 else 0), skip='n' if g > 0 else 's', **b)
    # the dark behind the joints
    s.box(mat, tuple(v*.35 for v in rgb(col)), x0+.03, x1-.03, y0, y1, z0+.03, z1-.03, skip='ud', ao=False); s.add([[(x0+.03, y1, z0), (x0+.03, y1, z1), (x0+.03, yR, zm)], [(x1-.03, y1, z1), (x1-.03, y1, z0), (x1-.03, yR, zm)]], mat, tuple(v*.35 for v in rgb(col)), ao=False)

def shingled(s, x0, x1, z0, z1, yE, yR, mat, col, trim, snow=False, sag=.04, seed=0, thick=.09, courses=None):
    """A wide-eaved roof with its ridge along x: lapped courses (their butts stand proud), purlins under the verges, barge boards."""
    nc = courses or s.n(1, 7, 14)
    for f in slopes('x', x0, x1, z0, z1, yE, yR, sag=sag):
        if snow and s.lod == 0: roof(s, mat, col, f, 1, 1, thick, under='timber', ucol='#4f3d2c', edge=trim)
        elif s.lod == 0 or nc == 1 or snow: roof(s, mat, col, f, s.n(1, 4, 8), 1, thick, under='timber', ucol='#4f3d2c', edge=trim)
        else:
            nu = s.n(1, 4, 10); F, G = [], []
            for j in range(nc):
                R = random.Random(f'{seed}{j}'); d = [R.uniform(-.012, .012) for _ in range(nu+1)]; up = .024
                lo = [add(f(i/nu, clamp(j/nc+d[i]*.15)), (0, up, 0)) for i in range(nu+1)]; hi = [f(i/nu, min(1, (j+1.12)/nc)) for i in range(nu+1)]
                F += [[lo[i], lo[i+1], hi[i+1], hi[i]] for i in range(nu)]; G += [[sub(lo[i], (0, up+.012, 0)), sub(lo[i+1], (0, up+.012, 0)), lo[i+1], lo[i]] for i in range(nu)]
            s.add(F, mat, col, ao=False, vary=.06, tone=lambda q, n, c: tuple(x*(1+.16*noise(q, 2.4, 7)) for x in c)); s.add(G, mat, tuple(v*.55 for v in rgb(col)), ao=False)
            a, b, c, e = f(0, 0), f(1, 0), f(1, 1), f(0, 1); t = lambda p: (p[0], p[1]-thick, p[2]); s.add([[t(b), t(a), t(e), t(c)]], 'timber-z', '#4a3929', ao=False); s.add([[a, t(a), t(b), b], [b, t(b), t(c), c], [e, t(e), t(a), a]], 'timber-z', trim, ao=False)
    zm = (z0+z1)/2
    if s.lod:
        for x, g in ((x0, -1), (x1, 1)):
            for z in (z0, z1): s.beam('timber', trim, (x+g*.02, yE-.09, z), (x+g*.02, yR-.05, zm), .05, .20, side=(1, 0, 0), ao=False, b=-.008)
        for k in (.12, .56, 1): 
            for g in ((-1, 1) if k < 1 else (1,)): z = zm+(z1-zm)*(1-k)*g; s.box('timber-x', '#5a432d', x0+.10, x1-.10, lerp(yE, yR, k)-.27, lerp(yE, yR, k)-.10, z-.08, z+.08, skip='', ao=False)
    if snow:
        for i, f in enumerate(slopes('x', x0-.02, x1+.02, z0-.02, z1+.02, yE, yR, sag=sag)): snow_cap(s, f, s.n(2, 10, 20), s.n(1, 5, 9), .22 if s.lod else .2, seed+i, lip=.05)
    elif s.lod: s.beam('timber', trim, (x0-.02, yR+.03, zm-.09), (x1+.02, yR+.03, zm-.09), .03, .20, side=(0, 1, 0), ao=False); s.beam('timber', trim, (x0-.02, yR+.03, zm+.09), (x1+.02, yR+.03, zm+.09), .03, .20, side=(0, 1, 0), ao=False)

def icicles(s, a, b, n, seed=0):
    R = random.Random(f'ice{seed}')
    if s.lod == 0: return
    for i in range(n*s.lod): u = R.random(); l = R.uniform(.08, .34); p = mix(a, b, u); s.cyl('glazing', '#cfe0ea', p, (p[0], p[1]-l, p[2]), .016, .002, n=4, caps='', ao=False)

HUT = {**DARK_PLANKS, 'steel': WORN['steel'], 'glazing': {'roughness': .12}}
@scene('scene-alp-hut', HUT, seed='hut')
@scene('scene-alp-hut-snow', {**HUT, 'glazing': {'roughness': .1}}, seed='hut', snow=True)
def alp_hut(s, snow=False):
    s.part('footing-1', (-.5, 0, 0)); wood = '#7f5433'; stone = '#a7a399'
    footing(s, 'stone', stone, .20, 5.80, -3.60, 3.60, 1.30, -3.2, .04)
    steps(s, .17, .40, .22, 1.58, 1, -3.0, n=8, mat='stone', col=stone)
    with s.push((3, 0, 0), yaw=180): cellar_door(s, -2.85, -.9, col='#5a3b26'); [cellar_window(s, -2.85, z) for z in (-2.7, 1.6)]
    with s.push((3, 0, 0), yaw=-90): [cellar_window(s, -3.65, z) for z in (-1.4, 1.4)]
    if s.lod:       # dressed quoins
        for x in (.16, 5.84):
            for z in (-3.64, 3.64):
                for i in range(-6, 4): L = .46 if i % 2 else .30; q = .76-L; s.box('granite', '#aaa598', x-(L if x > 3 else .025), x+(.025 if x > 3 else L), i*.325-.02, i*.325+.29, z-(q if z > 0 else .025), z+(.025 if z > 0 else q), b=-.01)
    log_walls(s, .20, 5.80, -3.60, 3.60, 1.30, 3.72, 5.02, wood, seed=1)
    shingled(s, -.75, 6.75, -4.55, 4.55, 3.45, 5.20, 'shingles', '#6a5a4c', '#5f452e', snow, seed=2)
    chimney(s, 4.10, 4.70, 1.30, 1.90, 3.9, 5.62, 'stone', '#9c988f', 0)
    if s.lod:       # its stone cover on four feet
        for x in (4.16, 4.58):
            for z in (1.36, 1.78): s.box('granite', '#9c988f', x, x+.07, 5.70, 5.84, z, z+.07, skip='ud', ao=False)
        s.box('granite', '#8f8b82', 4.02, 4.78, 5.84, 5.90, 1.22, 1.98, b=.012, ao=False)
    if snow: snow_top(s, 4.02, 4.78, 5.90 if s.lod else 5.70, 1.22, 1.98, .14, 3)
    else:
        for i, (x, y, z) in enumerate(((1.40, 4.36, -2.20), (3.90, 4.28, 2.40), (2.60, 5.12, .30), (4.90, 4.86, -1.0), (2.2, 4.16, 2.9), (5.3, 4.2, -3.0))): s.rock('rock', '#97948b', (x, y+.04, z), (.24, .11, .21), 40+i, sub_=(0, 1, 2), cuts=6)
    plank_door(s, .16, .41, 2.30, .42, 1.38, '#5a3b26', frame_='#6b4a30', step=None); lit = ('glow', '#a87c40')
    for z0, z1 in ((-2.0, -1.2), (2.2, 3.0)):
        casement(s, .185, 1.80, 2.65, z0, z1, glow=lit, frame_='#e6dfcc', sill=('timber-z', '#6b4a30'), lintel=('timber-z', '#6b4a30'), bars=(1, 1)); shutter(s, .19, 1.76, 2.69, z0-.33, z0-.01, '#a33a30'); shutter(s, .19, 1.76, 2.69, z1+.01, z1+.33, '#a33a30')
        # a window box of geraniums (under snow in winter)
        s.box('timber-z', '#6b4a30', -.12, .06, 1.52, 1.70, z0-.02, z1+.02, b=.008, skip='', ao=False)
        if snow: snow_top(s, -.13, .06, 1.70, z0-.03, z1+.03, .07, 5)
        elif s.lod:
            R = random.Random(f'ger{z0}'); F, G = [], []
            for i in range(s.n(0, 34, 90)):
                p = (R.uniform(-.16, .02), R.uniform(1.68, 1.86), R.uniform(z0, z1)); q = .035; e = unit((R.uniform(-1, .2), R.uniform(0, 1), R.uniform(-1, 1))); u = unit(cross(e, (0, 1, .1))); v = cross(e, u); T = [add(p, add(mul(u, q*cos(t)), mul(v, q*sin(t)))) for t in (0, 1.6, 3.1, 4.7)]; (G if i % 3 else F).append(T)
            s.add(G, 'fern', '#4f7a3a', ao=False, vary=.1); s.add(F, 'fern', '#c93a34', ao=False, vary=.08)
    # a small window in the gable
    casement(s, .185, 3.55, 4.10, -.32, .32, frame_='#e6dfcc', bars=(1, 0))
    # the bench by the door
    s.box('timber-z', '#845530', -.42, -.04, .40, .46, -2.6, -.6, b=.012); s.box('timber-z', '#845530', .06, .11, .62, .92, -2.6, -.6, b=.01, ao=False)
    for z in (-2.35, -.85):       # it hangs on brackets, so the ground may do as it likes
        s.box('timber-x', '#6f4728', -.38, .16, .33, .40, z-.04, z+.04, b=-.01, ao=False); s.beam('timber', '#6f4728', (.14, .06, z), (-.30, .34, z), .06, ends='du', ao=False); s.box('timber-post', '#6f4728', .08, .16, .0, .92, z-.04, z+.04, skip='r', ao=False)
    # the winter's wood under the eaves
    s.box('stone', stone, .40, 4.80, -3, .02, 3.60, 4.46, skip='d')
    log_pile(s, .55, 4.65, .02, 1.42, 3.86, 4.36, .105, '#6f5638', '#c9a16c', 3)
    for x in (.46, 4.74): s.box('timber-post', '#6f4728', x-.04, x+.04, -.2, 1.62, 3.90, 3.98, skip='d'); s.box('timber-post', '#6f4728', x-.04, x+.04, -.2, 1.62, 4.26, 4.34, skip='d')
    if snow:
        s.main()        # the drifts lie on the ground, wherever it goes
        snow_bank(s, (.9, -.05, -3.75), (1.7, .55, .65), 4, 'drape-snow'); snow_bank(s, (5.4, -.05, .8), (.7, .6, 2.3), 5, 'drape-snow'); snow_bank(s, (2.2, -.05, 4.50), (2.4, .32, .42), 6, 'drape-snow'); s.part('footing-1')
        icicles(s, (-.7, 3.36, -4.58), (6.7, 3.36, -4.58), 14, 1); icicles(s, (-.7, 3.36, 4.58), (6.7, 3.36, 4.58), 14, 2)
        snow_top(s, -.42, -.05, .46, -2.6, -.6, .09, 8)
        for i, (z, c) in enumerate(((-3.42, '#c8463c'), (-3.30, '#c8463c'), (-3.12, '#3f7fb0'), (-3.00, '#3f7fb0'), (-2.82, '#d8b03a'), (-2.70, '#d8b03a'))):      # skis against the wall
            P = [(-.22, -.45, z), (.05, 1.45, z), (.07, 1.60, z), (.02, 1.68, z)]; s.sheet('enamel', c, lambda u, v: add(mix(P[int(min(v*3, 2.999))], P[int(min(v*3, 2.999))+1], v*3-int(min(v*3, 2.999))), (0, 0, lerp(-.045, .045, u))), 1, s.n(1, 3, 3), thick=.016, ao=False)
    elif s.lod:
        for i, (x, z) in enumerate(((.1, 3.4), (.05, -3.5), (3, -3.7), (6, -2), (6, 1.5), (5, 4.5), (-.45, -2.7), (.05, 1.9))): s.tuft((x, -.02, z), .26, 9, i, col='#64803a', tip='#9aa857')
    s.part('stand-2', (-5.5, 0, -4.5)); s.cyl('steel', '#e4e4e0', (0, -.2, 0), (0, 5.40, 0), .055, .035, n=s.n(4, 10, 16)); s.lathe('enamel', '#d9b13c', [(.03, 5.38), (.065, 5.41), (.075, 5.45), (.065, 5.49), (.001, 5.52)], s.n(4, 10, 16), top=False)
    if s.lod: s.tube('rope', '#d9d6cc', [(-.05, 5.33, 0), (-.06, 1.2, 0)], .005, 3, caps=False); s.box('steel', '#8d9296', -.09, -.03, 1.12, 1.16, -.06, .06)
    wave = lambda u, a: a*.13*sin(u*8.5)*clamp(u*2) if s.lod else 0
    for y0, y1, c in ((4.85, 5.30, '#c23a34'), (4.40, 4.85, '#efece4')): s.sheet('cloth', c, lambda u, v: (wave(u, 1)+.0, lerp(y0, y1, v)-.10*u*u, .035+1.45*u), s.n(2, 10, 22), s.n(1, 2, 4), crease=60, ao=False)
    # the trough: a hollowed log under a spout
    s.part('stand-3', (-5, 0, 3.8)); w, L, h = .30, 1.2, .46; c = '#7a5a3e'; k = s.n(3, 6, 10)
    if s.lod == 0: s.box('timber-z', c, -w, w, -.05, h, -L, L, skip='du')
    else:
        prof = [(w*1.04*cos(t), h-.04-w*1.25*sin(t)*1.0) for t in [pi*i/k for i in range(k+1)]]; O = [(w, h)]+prof+[(-w, h)]
        s.add([[(O[i][0], O[i][1], -L), (O[i][0], O[i][1], L), (O[i+1][0], O[i+1][1], L), (O[i+1][0], O[i+1][1], -L)] for i in range(len(O)-1)], 'timber-z', c, crease=40); s.add([[(x, y, L) for x, y in reversed(O)], [(x, y, -L) for x, y in O]], 'timber-x', '#8d6c4a')
        for z in (-.8, .8): s.box('timber-x', '#5f452e', -.32, .32, -.15, .13, z-.10, z+.10, skip='d', b=.015)
    i = .07; A = [(-w, h, -L), (w, h, -L), (w, h, L), (-w, h, L)]; B = [(-w+i, h, -L+.12), (w-i, h, -L+.12), (w-i, h, L-.12), (-w+i, h, L-.12)]; D = [(x*.95, h-.07, z) for x, _, z in B]; s.add([[A[j], B[j], B[(j+1) % 4], A[(j+1) % 4]] for j in range(4)]+[[B[j], D[j], D[(j+1) % 4], B[(j+1) % 4]] for j in range(4)], 'timber-z', c, ao=False)
    s.add([[D[3], D[2], D[1], D[0]]], 'water', '#4e6b73', ao=False)
    round_post(s, 'timber', c, 0, 1.36, .075, -.2, 1.22); s.beam('timber', c, (0, .98, 1.45), (0, .84, .74), .09, b=.012)
    if s.lod and not snow: s.cyl('water', '#a9c6cf', (0, .80, .80), (0, .40, .74), .012, .016, n=5, caps='', ao=False)
    if snow: icicles(s, (0, .80, .78), (0, .82, .95), 4, 9); snow_top(s, -.08, .08, .905, .80, 1.30, .05, 7)
    # the footpath's signpost: yellow arrows
    s.part('stand-4', (-7.5, 0, .5)); s.cyl('steel', '#8a8e91', (0, -.2, 0), (0, 2.5, 0), .032, n=s.n(4, 10, 16), crease=60)
    s.lathe('steel', '#7b8083', [(.04, 2.48), (.04, 2.52), (.001, 2.55)], s.n(4, 10, 16), top=False)
    for a, b, y, t in (((-.02, -.07), (-.30, -.95), 2.10, 'HUT'), ((.0, .07), (.21, .98), 1.87, 'COL')):
        d = unit((b[0]-a[0], 0, b[1]-a[1])); L = math.dist(a, b); m = (cross((0, 1, 0), d), (0, 1, 0), d, (a[0], y, a[1]))
        with s.push(m):
            P = [(0, 0), (L*.86, 0), (L, .085), (L*.86, .17), (0, .17)]
            for X, sg in ((.012, 1), (-.012, -1)): s.add([[(X, q, p) for p, q in (reversed(P) if sg > 0 else P)]], 'enamel', '#e3bd34', ao=False)
            s.add([[(-.012, P[i][1], P[i][0]), (.012, P[i][1], P[i][0]), (.012, P[(i+1) % 5][1], P[(i+1) % 5][0]), (-.012, P[(i+1) % 5][1], P[(i+1) % 5][0])][::-1] for i in range(5)], 'enamel', '#b9992c', ao=False)
            if s.lod:
                text(s, 'plain', '#1d1d1d', t, -.0135, .05, .30, .07, w=.2)
                with s.push((0, 0, .6), yaw=180): text(s, 'plain', '#1d1d1d', t, -.0135, .05, .30, .07, w=.2)
                s.box('steel', '#7b8083', -.02, .02, .03, .14, -.05, .03)

BARN = {**DARK_PLANKS, **WEATHERED, 'corrugated': look('corrugated-rusty', 1.8), 'corrugated-z': look('corrugated-rusty', 1.8), 'drape-granite': look('granite', 1, .7)}
@scene('scene-hay-barn', BARN, seed='barn')
@scene('scene-hay-barn-snow', BARN, seed='barn', snow=True)
def hay_barn(s, snow=False):
    s.main()
    for z in (-1.6, 1.6): s.box('drape-granite', '#8f8b84', -.86, .06, -.06, .05, z-.42, z+.42, b=.02, skip='d', ao=False)
    s.part('stand-1', (1.2, 0, 0)); st = '#99958f'; n = s.n(6, 12, 20)
    def staddle(x, z, foot, cap=True):      # a tapered stone under a round mushroom cap: no mouse climbs past it
        w = lambda a, y, r: r*(1+.05*noise((cos(a)*2+x, y*3, sin(a)*2+z), 1.3, 2))
        with s.push((x, 0, z)):
            if foot: s.lathe('granite', st, [(.30, -1.8), (.30, 0), (.27, .12), (.20, .55), (.19, .58 if cap else 1.7)] if s.lod else [(.30, -1.8), (.30, 0), (.2, .58 if cap else 1.7)], n, wob=w, top=False, crease=50)
            if cap: s.lathe('granite', '#a09c95', [(.20, .56), (.44, .565), (.48, .60), (.46, .64), (.34, .685), (.22, .70)] if s.lod else [(.2, .56), (.47, .6), (.3, .7)], n, wob=w, crease=50)
    for x in (-1.6, 1.6):
        for z in (-1.6, 1.6): staddle(x, z, x < 0)
    s.part('footing-2', (1.2, 0, 0))
    for z in (-1.6, 1.6): staddle(1.6, z, True, False)
    s.part('stand-1'); wood = '#7a5031'
    for z in (-1.75, 1.75): s.box('timber-x', '#5f452e', -2.15, 2.15, .70, .90, z-.11, z+.11, b=.012, ao=False)
    s.box('planks-x', '#5f3f28', -2, 2, .86, .90, -2, 2, ao=False)
    log_walls(s, -2, 2, -2, 2, .90, 3.16, 4.06, wood, h=.205, seed=4, gap=(-.70, .70, 1.50, 2.80))
    shingled(s, -2.8, 2.8, -2.8, 2.8, 3.05, 4.40, 'corrugated', '#8f7f72', '#5f452e', snow, sag=.03, seed=6, courses=1)
    if not snow and s.lod: s.box('corrugated', '#7a6b60', -2.82, 2.82, 4.36, 4.43, -.17, .17, ao=False, skip='d')
    if snow: icicles(s, (-2.7, 2.96, -2.83), (2.7, 2.96, -2.83), 9, 3); icicles(s, (-2.7, 2.96, 2.83), (2.7, 2.96, 2.83), 9, 4)
    # the hatch: framed, packed with hay that spills over its sill
    a, b, c, d = -.70, .70, 1.50, 2.80
    for z0, z1, y0, y1 in ((a-.10, a, c-.1, d+.1), (b, b+.10, c-.1, d+.1)): s.box('timber-post', '#5a3f29', -2.07, -1.9, y0, y1, z0, z1, ao=False, b=-.008)
    for y in (c-.10, d): s.box('timber-z', '#5a3f29', -2.08, -1.9, y, y+.10, a, b, ao=False, b=-.008)
    s.sheet('hay', '#cdb06a', lambda u, v: (-2.03-(.16*sin(pi*u)*sin(pi*clamp(v*.8+.1))+.06*noise((u*5, v*5, 0), 1, 3) if s.lod else .02), lerp(c, d, v), lerp(a, b, u)), s.n(1, 8, 18), s.n(1, 7, 16), crease=60, ao=False, tone=lambda q, n, k: tuple(x*(1+.14*noise(q, 5, 2))*lerp(1.05, .7, clamp((q[1]-c)/(d-c))) for x in k))
    if s.lod:
        R = random.Random('spill'); F = []
        for i in range(s.n(0, 36, 110)): z = R.uniform(a+.05, b-.05); l = R.uniform(.12, .42); w = R.uniform(.005, .014); x = -2.09-R.uniform(0, .06); F.append([(x+.03, c+.04, z-w), (x-.03, c-l, z+R.uniform(-.05, .05)), (x+.03, c+.04, z+w)])
        s.add(F, 'hay', '#c5a660', ao=False, vary=.12)
    for z in (-.27, .27): s.beam('timber', '#7d5a3b', (-3.20, -.12, z), (-2.10, 1.62, z), .055, .06, b=.008)
    for i in range(s.n(3, 7, 7)): t = (i+.8)/s.n(3.4, 7.4, 7.4); p = mix((-3.20, -.10, 0), (-2.10, 1.62, 0), t); s.cyl('timber', '#8d6847', (p[0], p[1], -.31), (p[0], p[1], .31), .020, n=s.n(3, 6, 10))
    if snow:
        s.part('stand-3', (-2.2, 0, 3)); s.stack.append(s.m); s.m = compose(s.m, frame((0, 0, 0), yaw=90)); log_pile(s, -1.0, 1.0, -.05, .92, -.28, .28, .10, '#6f5638', '#c9a16c', 6)
        for x in (-1.06, 1.06): s.box('timber-post', '#6f4728', x-.04, x+.04, -.2, 1.05, -.05, .05, skip='d')
        snow_top(s, -1.05, 1.05, .90, -.30, .30, .15, 7, lip=.04); s.m = s.stack.pop()
        return
    for k, (nm, p) in enumerate((('stand-3', (-2.4, 0, 3.2)), ('stand-4', (-3.4, 0, -2.8)), ('stand-5', (.4, 0, -3.9)))): s.part(nm, p); haycock(s, k)
def haycock(s, seed):
    """Hay drying on a tripod of poles."""
    for a in (0, 2.1, 4.2): s.cyl('timber', '#6a4e34', (.62*cos(a), -.08, -.62*sin(a)), (-.10*cos(a), 1.92, .10*sin(a)), .032, .026, n=s.n(3, 6, 10), caps='u', capcol='#b09468')
    n = s.n(8, 18, 34); ph = seed*7.3; w = lambda a, y, r: r*(1+.10*noise((cos(a)*1.4+ph, y*1.2, sin(a)*1.4), 1.2, seed)+(.05*noise((cos(a)*5+ph, y*1.0, sin(a)*5), 1, seed) if s.lod else 0)+(.025*noise((cos(a)*14, y*3, sin(a)*14), 1, seed) if s.lod == 2 else 0))
    P = [(.50, .30), (.66, .26), (.69, .42), (.66, .70), (.55, 1.05), (.38, 1.38), (.20, 1.60), (.04, 1.72)]; P = P if s.lod else [P[1], P[3], P[5], P[7]]
    if s.lod == 2: P = [mix(P[i//2], P[min(i//2+1, 7)], i % 2/2) for i in range(15)]
    s.lathe('hay', '#cbb070', P, n, wob=w, top=False, bottom=True, crease=60, ao=False, tone=lambda q, m, c: tuple(x*(1+.15*noise((q[0]*4, q[1]*1.5, q[2]*4), 1, 3))*lerp(.72, 1.02, clamp((q[1]-.2)/.7)) for x in c))
    if s.lod:
        R = random.Random(f'cock{seed}'); F = []
        for i in range(s.n(0, 40, 120)):
            a = R.uniform(0, 2*pi); y = R.choice((.30, .34, .7, 1.0)); r = w(a, y, .67 if y < .5 else .66 if y < .8 else .57)+.012; l = R.uniform(.10, .24); t = R.uniform(.005, .012); p = lambda da, y_, q: (q*cos(a+da), y_, -q*sin(a+da)); F.append([p(-t/r, y, r), p(R.uniform(-t, t), y-l, r*R.uniform(1.0, 1.05)), p(t/r, y, r)])
        s.add(F, 'hay', '#bfa05e', ao=False, vary=.12)

@scene('scene-hay-cart', {**WEATHERED, 'steel': WORN['steel']})
def hay_cart(s):
    s.part('stand-1', (-2, 0, 0)); w = '#836344'; dk = '#5f4a34'
    with s.push((0, 0, 0), yaw=19.4):
        if s.lod == 0:
            s.box('planks-z', w, -.85, .85, .80, 1.02, -1.68, 1.68)
            for g in (-1, 1): s.box('timber-z', w, g*.88-.035, g*.88+.035, 1.40, 1.50, -1.72, 1.72, skip='dns', ao=False); s.box('timber-x', w, -.78, .78, 1.55, 1.75, g*1.80-.03, g*1.80+.03, skip='dlr', ao=False)
        else:
            for i in range(7): x = -.79+i*.2633; s.box('planks-z', tuple(v*(.92+.05*((i*3) % 4)) for v in rgb(w)), x-.128, x+.128, .97, 1.02, -1.66, 1.66, b=-.006, ao=False)
            for x in (-.62, .62): s.box('timber-z', dk, x-.05, x+.05, .82, .97, -1.68, 1.68, b=.01, ao=False)
            for z in (-1.60, -.55, .42, 1.60): s.box('timber-x', dk, -.86, .86, .84, .965, z-.05, z+.05, b=.01, ao=False)
            for g in (-1, 1):       # raves: a rail on stakes each side
                s.box('timber-z', w, g*.88-.035, g*.88+.035, 1.42, 1.49, -1.72, 1.72, b=.008, ao=False)
                for z in (-1.6, -.8, 0, .8, 1.6): s.box('timber-post', w, g*.865-.025, g*.865+.025, .90, 1.44, z-.03, z+.03, ao=False)
            for z in (-1.74, 1.74):     # the hay ladders at each end
                g = 1 if z > 0 else -1
                for x in (-.6, 0, .6): s.beam('timber', w, (x, .95, z-g*.06), (x, 2.02, z+g*.16), .05, ao=False)
                for y in (1.35, 1.72): s.box('timber-x', w, -.78, .78, y-.025, y+.025, z+g*(.02+(y-1.35)*.2)-.02, z+g*(.02+(y-1.35)*.2)+.02, ao=False)
        s.beam('timber', dk, (-1.0, .62, .42), (1.0, .62, .42), .10, b=.012); 
        for x in (-.62, .62): s.box('timber-post', dk, x-.05, x+.05, .60, .84, .32, .52, skip='u')
        for g in (-1, 1): wheel(s, (g*.95, .615, .42), .605, .085, 12, mat='timber-post', col='#77593a', yaw=0)
        for g in (-1, 1): s.tube('timber', w, [(g*.55, .90, -1.55), (g*.53, .72, -2.3), (g*.48, .40, -3.1), (g*.46, .05, -3.88)], [.05, .048, .042, .034], s.n(4, 7, 12))
        # the load: loose hay, heaped and combed down over the raves
        nu, nv = s.n(6, 16, 34), s.n(4, 9, 18)
        def f(u, v):
            a = 2*pi*u; c, d = cos(a), sin(a); q = (abs(c)**4+abs(d)**4)**-.25; e = sin(v*pi/2); r = cos(v*pi/2)**.55; y = 1.03+1.18*e; g = clamp((y-1.36)/.22); p = (c*q*r*lerp(.80, 1.02, g), y, -d*q*r*lerp(1.62, 1.72, g))
            k = 1+(.07*noise((p[0]*2, p[1]*2, p[2]*2), 1, 4)+(.03*noise(p, 6, 5) if s.lod else 0))*(1 if v > 0 else .4); return (p[0]*k, 1.03+(p[1]-1.03)*k, p[2]*k)
        s.sheet('hay', '#ceb26e', f, nu, nv, crease=70, ao=False, tone=lambda q, n, c: tuple(x*(1+.15*noise(q, 3.1, 3))*lerp(.72, 1.03, clamp((q[1]-1)/.6)) for x in c))
        if s.lod:
            R = random.Random('load'); F = []
            for i in range(s.n(0, 60, 190)):
                u, v = R.random(), R.uniform(.05, .55); p = f(u, v); o = unit((p[0], 0, p[2]*.4)); t = R.uniform(.005, .013); e = cross((0, 1, 0), o); l = R.uniform(.12, .32); p = add(p, mul(o, .012)); F.append([add(p, mul(e, -t)), add(p, (o[0]*R.uniform(.01, .07), -l, o[2]*.05)), add(p, mul(e, t))]); F[-1] = F[-1] if dot(newell(F[-1]), o) > 0 else F[-1][::-1]
            s.add(F, 'hay', '#c2a35f', ao=False, vary=.12)
            s.tube('rope', '#a08a62', [add(f(u, v), (0, .02, 0)) for u, v in [(.0, .15+.85*i/6) for i in range(7)]+[(.5, 1-.85*i/6) for i in range(1, 7)]], .014, 4, caps=False, ao=False)
    s.part('stand-2', (2.8, 0, -3)); haystack(s, 1.62, 2.74, 2)
    s.part('stand-3', (3.4, 0, 2.6)); haystack(s, 1.38, 2.32, 3)
    s.part('stand-4', (-.2, 0, 3)); a = unit((.10, 1.6, 0)); s.cyl('timber', '#8d6d4b', (0, -.05, 0), (.10, 1.58, 0), .017, .015, n=s.n(3, 7, 12))
    if s.lod:
        s.cyl('steel', '#6e7275', (.093, 1.50, 0), (.104, 1.68, 0), .021, .014, n=8)
        for g in (-1, 0, 1): s.tube('steel', '#7d8285', [(.103, 1.66, 0), (.103+g*.075, 1.70, .0), (.105+g*.10, 1.78, .012), (.115+g*.095, 1.96, .035)], [.009, .009, .008, .003], 5)
    else: s.box('steel', '#7d8285', 0, .21, 1.66, 1.95, -.01, .01)

@scene('scene-cow-pasture', {**WEATHERED, 'steel': WORN['steel'], 'drape-steel': WORN['drape-steel']})
def cow_pasture(s):
    c = '#8f7a60'; s.main(); Z = [-9.5, -6.934, -4.366, -1.8, 1.8, 4.366, 6.934, 9.5]; X = [-10, -6.8, -3.6, -.4, 2.8, 6]; R = random.Random('rails')
    def bay(a, b):      # three split rails nailed to the posts, each its own colour, a little out of true
        for y in (.32, .70, 1.06): k = R.uniform(.88, 1.10); j = R.uniform(-.02, .02), R.uniform(-.02, .02); rail(s, 'timber', tuple(v*k for v in rgb(c)), (a[0], y+j[0], a[1]), (b[0], y+j[1], b[1]), .095, .038, segs=s.n(1, 2, 2))
    for i in range(7):
        if i != 3: bay((-9.915, Z[i]-.06), (-9.915, Z[i+1]+.06))
    for z, o in ((-9.5, .085), (9.5, -.085)):
        for i in range(5): bay((X[i]-.06, z+o), (X[i+1]+.06, z+o))
    field_gate(s, (-10, -1.62), (-10, 1.55))
    P = [('stand-%d' % (i+1), -10, z) for i, z in enumerate(Z)] + [('stand-%d' % (i+8), x, -9.5) for i, x in enumerate(X) if i] + [('stand-%d' % (i+13), x, 9.5) for i, x in enumerate(X) if i]
    for k, (nm, x, z) in enumerate(P):
        s.part(nm, (x, 0, z)); big = nm in ('stand-4', 'stand-5'); r = random.Random(nm)
        if big: s.box('timber-post', c, -.12, .12, -.3, 1.42, -.12, .12, b=.018, skip='d'); s.lathe('timber-post', c, [(.10, 1.42), (.001, 1.47)], 4, top=False) if s.lod == 2 else None
        else: round_post(s, 'timber', c, 0, 0, .068, -.3, 1.22+r.uniform(-.03, .03), lean=(r.uniform(-.02, .02), r.uniform(-.02, .02)))
        if s.lod: s.tuft((.03, -.02, .02), .24, 7, k, col='#64803a', tip='#9aa857')
    s.part('stand-19', (-10, 0, 1.584)); s.cyl('steel', '#8f9498', (0, .10, 0), (0, 1.27, 0), .027, n=s.n(3, 6, 10)); s.box('steel', '#6f7478', -.02, .02, .80, .84, -.04, .16) if s.lod else None
    s.part('stand-20', (-8.4, 0, -5.5)); n = s.n(10, 24, 40); r, h = .92, .56        # a round galvanised tank
    s.lathe('steel', '#9aa3a8', [(r*.985, -.1), (r*.985, .10), (r, .115), (r, .135), (r*.985, .15), (r*.985, .30), (r, .315), (r, .335), (r*.985, .35), (r*.985, h-.03), (r*1.015, h-.02), (r*1.015, h)] if s.lod else [(r, -.1), (r, h)], n, crease=30, top=False)
    s.lathe('steel', '#8b9499', [(r*1.015, h), (r*.965, h), (r*.965, h-.09)] if s.lod else [(r, h), (r*.95, h-.07)], n, top=False, ao=False); s.lathe('water', '#4e6b73', [(r*.965 if s.lod else r*.95, h-.08), (.001, h-.08)], n, top=False, ao=False)
    if s.lod: s.box('steel', '#8b9499', .55, .95, h-.02, h+.05, -.14, .14, b=.01, ao=False); s.tube('steel', '#7a7f82', [(1.02, -.1, 0), (1.02, h-.02, 0), (.93, h+.02, 0)], .016, 6)
    s.part('stand-21', (-3, 0, 6)); round_post(s, 'timber', c, 0, 0, .055, -.2, .80); s.box('timber-x', c, -.15, .15, .79, .83, -.15, .15, b=.006)
    s.box('granite', '#e6d3c8', -.10, .10, .83, 1.01, -.10, .10, b=.035, ao=False, taper=.015)

@scene('scene-feeding-rack', {**DARK_PLANKS, 'shingles': look('roof-shingles', 1.4, 1.1)})
def feeding_rack(s):
    s.part('stand-1', (1, 0, 0)); c = '#735a3e'
    for x in (-.70, .70):
        for z in (-1.3, 1.3):
            round_post(s, 'timber', c, x, z, .065, -.3, 2.14)
            if s.lod:
                g = 1 if z < 0 else -1; s.beam('timber', c, (x, 1.62, z), (x, 2.06, z+g*.42), .055, ends='du', ao=False)
        s.box('timber-z', c, x-.055, x+.055, 2.08, 2.18, -1.82, 1.82, b=.01, ao=False)
    for z in (-1.3, 1.3): s.box('timber-x', c, -.92, .92, 2.02, 2.12, z-.05, z+.05, b=.01, ao=False); s.box('timber-post', c, -.05, .05, 2.12, 2.76, z-.05, z+.05, skip='ud', ao=False)
    nc = s.n(1, 5, 8)
    for f in slopes('z', -1.25, 1.25, -1.9, 1.9, 2.02, 2.80, sag=.02):      # shakes, mossy towards the eaves
        t = lambda q, n, k: mix(tuple(v*(1+.18*noise(q, 2.6, 7)) for v in k), rgb('#5f7440'), clamp(.15+.9*noise(q, 1.3, 4))*.75)
        if s.lod == 0: roof(s, 'shingles', '#625c45', f, 1, 1, .05, under='timber', ucol='#4a3b2b', edge='#5a4732'); continue
        nu = s.n(1, 6, 14); F, G = [], []
        for j in range(nc):
            lo = [add(f(i/nu, clamp(j/nc+.02*noise((i, j, 0), 1.7, 5)*(j > 0))), (0, .03, 0)) for i in range(nu+1)]; hi = [f(i/nu, min(1, (j+1.1)/nc)) for i in range(nu+1)]
            F += [[lo[i], lo[i+1], hi[i+1], hi[i]] for i in range(nu)]; G += [[sub(lo[i], (0, .045, 0)), sub(lo[i+1], (0, .045, 0)), lo[i+1], lo[i]] for i in range(nu)]
        s.add(F, 'shingles', '#6f6450', ao=False, tone=t); s.add(G, 'shingles', '#3d3429', ao=False); a, b, d, e = f(0, 0), f(1, 0), f(1, 1), f(0, 1); q = lambda p: (p[0], p[1]-.04, p[2]); s.add([[q(b), q(a), q(e), q(d)]], 'timber-x', '#4a3b2b', ao=False)
        s.add([[a, q(a), q(b), b], [b, q(b), q(d), d], [e, q(e), q(a), a]], 'timber-x', '#5a4732', ao=False)
    s.box('timber-z', '#5f4a34', -.05, .05, 2.78, 2.85, -1.92, 1.92, b=.012, ao=False)
    for g in (-1, 1):       # the rack: sloping bars between a top rail and a trough board
        s.beam('timber', c, (g*.70, 1.56, -1.32), (g*.70, 1.56, 1.32), .07, b=.01, ao=False); s.beam('timber', c, (g*.20, .72, -1.32), (g*.20, .72, 1.32), .07, b=.01, ao=False)
        for i in range(s.n(5, 11, 15)): m = s.n(5, 11, 15)-1; z = -1.2+2.4*i/m; s.cyl('timber', '#7d6346', (g*.21, .70, z), (g*.71, 1.60, z), .017, n=s.n(3, 5, 9), caps='')
    for z in (-1.3, 1.3): s.beam('timber', c, (-.70, .70, z), (.70, .70, z), .08, b=.01, ao=False)
    nu, nv = s.n(6, 18, 34), s.n(3, 6, 12)
    def f(u, v):        # the hay between the bars: a wedge, heaped over the top
        a = 2*pi*u; d, e = cos(a), sin(a); q = (abs(d)**5+abs(e)**5)**-.2; y = lerp(.74, 1.78, v); w = lerp(.15, .60, clamp((y-.72)/.82))*(1 if v < .75 else cos((v-.75)*4*pi/2)**.6); L = 1.20*(1 if v < .75 else lerp(1, .55, (v-.75)*4)*(1 if v < 1 else 0)); k = 1+(.10*noise((d*2, y*4, e*4), 1, 6) if s.lod else 0); return (d*q*w*k, y+(.05*noise((d*3, 1, e*3), 1, 2) if v > .5 else 0), -e*q*L*lerp(1, k, .3))
    s.sheet('hay', '#c4aa68', f, nu, nv, crease=70, ao=False, tone=lambda q, n, k: tuple(v*(1+.15*noise(q, 5, 3))*lerp(.7, 1, clamp((q[1]-.7)/.8)) for v in k))
    if s.lod:
        R = random.Random('rack'); F = []
        for i in range(s.n(0, 40, 120)): g = R.choice((-1, 1)); z = R.uniform(-1.15, 1.15); y = R.uniform(.85, 1.6); x = g*(.21+(y-.70)*.555+.02); l = R.uniform(.10, .28); t = R.uniform(.004, .011); T = [(x, y, z-t), (x+g*.02, y-l, z+R.uniform(-.04, .04)), (x, y, z+t)]; F.append(T if g < 0 else T[::-1])
        s.add(F, 'hay', '#b99b58', ao=False, vary=.12)
    s.part('stand-2', (-2.2, 0, 2.6)); round_post(s, 'timber', c, 0, 0, .058, -.2, .90); s.box('timber-x', c, -.13, .13, .89, .93, -.13, .13, b=.006); s.box('granite', '#e6d3c8', -.095, .095, .93, 1.10, -.095, .095, b=.035, ao=False, taper=.012)

def shingle_hood(s, x0, x1, z0, z1, yE, yR, col='#6f6450'):
    for f in slopes('z', x0, x1, z0, z1, yE, yR): roof(s, 'shingles', col, f, s.n(1, 3, 6), s.n(1, 2, 4), .035, under='timber', ucol='#4a3b2b', edge='#5f4931')
    s.box('timber-z', '#5f4931', (x0+x1)/2-.03, (x0+x1)/2+.03, yR-.02, yR+.02, z0-.01, z1+.01, b=.006, ao=False)
@scene('scene-forestry-sign', {})
def forestry_sign(s):
    s.whole = True
    s.part('stand-1', (.4, 0, 0)); c = '#745a3d'
    for z in (-.88, .88): s.box('timber-post', c, -.065, .065, -.3, 2.0, z-.065, z+.065, b=.012, skip='d')
    s.box('timber-z', c, -.05, .05, .96, 1.05, -.82, .82, b=.008, ao=False); s.box('timber-z', c, -.05, .05, 1.86, 1.95, -.82, .82, b=.008, ao=False)
    s.box('painted-planks-z', '#2f5638', -.022, .022, 1.05, 1.86, -.82, .82, skip='ud', ao=False)
    shingle_hood(s, -.27, .27, -1.05, 1.05, 1.97, 2.13)
    if s.lod:
        for z in (-.88, .88):
            for g in (-1, 1): s.beam('timber', c, (0, 1.72, z), (g*.22, 1.97, z), .04, ends='du', ao=False)
        text(s, 'plain', '#e7dbbf', 'HOLM WOOD', -.0235, 1.63, 0, .13); text(s, 'plain', '#e7dbbf', 'FOREST TRAILS', -.0235, 1.47, 0, .07)
        for i, (k, w, p) in enumerate((('#d9b13c', 'BEECH LOOP', .62), ('#cc4a3e', 'HIGH RIDE', .54), ('#4f8fc0', 'POND PATH', .56))):
            y = 1.33-i*.09; s.add([[(-.024, y, -.70), (-.024, y, -.58), (-.024, y+.055, -.58), (-.024, y+.055, -.70)]], 'plain', k, ao=False); text(s, 'plain', '#e7dbbf', w, -.0235, y+.006, -.22, .042)
        # the map under its perspex: woods, a pond, the three trails
        Q = lambda z0, z1, y0, y1, X, m, k: s.add([[(X, y0, z0), (X, y0, z1), (X, y1, z1), (X, y1, z0)]], m, k, ao=False)
        Q(.26, .76, 1.09, 1.42, -.0245, 'plain', '#dcd9b8'); Q(.29, .50, 1.12, 1.24, -.0252, 'plain', '#7fa35c'); Q(.46, .73, 1.23, 1.39, -.0256, 'plain', '#6b9450'); Q(.55, .66, 1.13, 1.19, -.0256, 'plain', '#6fa3c4')
        for k, P in (('#cc4a3e', ((.30, 1.14), (.40, 1.22), (.42, 1.35), (.60, 1.37), (.70, 1.27))), ('#d9b13c', ((.30, 1.14), (.45, 1.13), (.53, 1.21), (.70, 1.27)))):
            for a, b in zip(P, P[1:]): d = math.dist(a, b); n = ((a[1]-b[1])/d*.006, (b[0]-a[0])/d*.006); s.add([[(-.0262, a[1]-n[1], a[0]-n[0]), (-.0262, b[1]-n[1], b[0]-n[0]), (-.0262, b[1]+n[1], b[0]+n[0]), (-.0262, a[1]+n[1], a[0]+n[0])]], 'plain', k, ao=False)
    else: s.add([[(-.03, 1.60, -.6), (-.03, 1.60, .6), (-.03, 1.74, .6), (-.03, 1.74, -.6)], [(-.03, 1.09, .26), (-.03, 1.09, .76), (-.03, 1.42, .76), (-.03, 1.42, .26)]], 'plain', '#d3cbae', ao=False)
    for nm, z, k in (('stand-2', -1.7, '#c9443a'), ('stand-3', 1.7, '#d9b13c')):     # waymarks: a colour ringed round a slant-cut post
        s.part(nm, (-.5, 0, z)); s.box('timber-post', c, -.065, .065, -.2, .82, -.065, .065, b=.012, skip='du'); s.box('painted-post', k, -.067, .067, .82, .93, -.067, .067, b=.012, skip='du', ao=False); h = .067
        s.add([[(-h, .93, -h), (h, .93, -h), (h, 1.02, -h)], [(h, .93, h), (-h, .93, h), (h, 1.02, h)], [(h, .93, -h), (h, .93, h), (h, 1.02, h), (h, 1.02, -h)][::-1], [(-h, .93, h), (h, 1.02, h), (h, 1.02, -h), (-h, .93, -h)]], 'timber-post', '#94785a', ao=False)
    s.part('stand-4', (-.8, 0, 0)); log_seat(s, 2.0, .23, .30, 7)
    s.part('stand-5', (1.2, 0, 1.4)); fern(s, (0, -.02, 0), .98, .60, 10, 1)
    if s.lod: s.rock('rock', '#8a8780', (.62, .02, -.70), (.26, .16, .2), 71, sub_=(0, 1, 2), cuts=6, moss=('#66803f', .8))
def log_seat(s, L, r, y, seed=0, z=0):
    """A trunk to sit on, chocked at each end: bark along it, sawn ends with their rings, a flat adzed along the top."""
    n = s.n(6, 14, 24); m = s.n(1, 4, 10); cut = r*.72
    def P(a, t):
        q = r*(1+(.07*noise((cos(a)*1.5, t*1.3, sin(a)*1.5), 1.2, seed)+(.03*noise((cos(a)*6, t*2, sin(a)*6), 1, seed) if s.lod == 2 else 0) if s.lod else 0)); x, w = q*cos(a), q*sin(a); return (x, y+min(w, cut), z+t)
    A = [2*pi*i/n for i in range(n)]; T = [lerp(-L/2, L/2, i/m) for i in range(m+1)]; bark, top = [], []
    for j in range(m):
        for i in range(n):
            f = [P(A[i], T[j]), P(A[i], T[j+1]), P(A[(i+1) % n], T[j+1]), P(A[(i+1) % n], T[j])][::-1]; (top if min(p[1] for p in f) > y+cut-.004 else bark).append(f)
    s.add(bark, 'logs-z', '#8f7252', crease=50); s.add(top, 'timber-z', '#b2946c', crease=30, ao=False)
    for g, t in ((-1, -L/2), (1, L/2)):
        for q, col in (((1, .80), '#6f553b'), ((.80, .0), '#c2a175')):
            R0 = [mix((0, y+.0, z+t), P(a, t), q[0]) for a in A]; R1 = [mix((0, y, z+t+(g*.0)), P(a, t), q[1]) for a in A]; F = [[R0[i], R0[(i+1) % n], R1[(i+1) % n], R1[i]] for i in range(n)]; s.add(F if g > 0 else [f[::-1] for f in F], 'timber-x', col, ao=False)
    for c in (-L*.36, L*.36): s.box('timber-x', '#5f4a34', -r*1.05, r*1.05, -.12, y-r*.80, z+c-.07, z+c+.07, b=.012, skip='d')
exec(open(os.path.join(HERE, 'scenes_1b.py')).read()) if os.path.exists(os.path.join(HERE, 'scenes_1b.py')) else None

# Detail where a scene would be over its share: `mid` and `fine` scale the full version's and .hi's counts, `cull` what .far leaves out.
# Scenes whose .hi looks the same as the full version at 480 px (under 1% of pixels differ): none is written.
NO_HI = {'fingerpost-neon', 'fingerpost-mars', 'fingerpost-snow', 'fingerpost-desert', 'antenna-mast', 'fishers-beach', 'groynes', 'beach-day', 'charge-dock',
         'farmstead', 'farmstead-warm', 'farmstead-alpine', 'fuel-stop', 'holo-board', 'holo-board-right', 'bridgehead'}
TUNE = {
    **{k: dict(mid=.5, fine=.1, cull=2.4) for k in ('farmstead', 'farmstead-warm', 'farmstead-alpine')},
    'cargo-yard': dict(mid=.75, fine=.5, cull=2.5), 'fishers-beach': dict(mid=.9, fine=.25, cull=4.5), 'fuel-stop': dict(fine=.6, cull=3), 'greenhouse': dict(fine=.6, cull=2),
    'alp-hut': dict(fine=.6), 'alp-hut-snow': dict(fine=.6, cull=2.5), 'beach-day': dict(fine=.6, cull=2.2), 'dry-wash': dict(fine=.6), 'footbridge': dict(fine=.2, cull=1.6),
    'groynes': dict(fine=.55, cull=2), 'avalanche-fences': dict(cull=1.5), 'cow-pasture': dict(cull=1.5), 'dish-cluster': dict(cull=1.8), 'ibex-rocks-snow': dict(cull=1.5)}

if __name__ == '__main__':
    want = sys.argv[1:] or sorted(SC)
    for n in sorted(SC):
        if any(w in n for w in want): f, k = SC[n]; build(n, f, SEED[n], slim=True, tune=TUNE.get(n[6:]), hi=n[6:] not in NO_HI, **k)
    p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'build', 'scenes-1.json'); out = json.load(open(p))['base'] if os.path.exists(p) else {}
    out = {k: v for k, v in out.items() if k.split('/')[0] not in BUILT}; out.update(materials(BUILT, EXTRA)); os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p+'.tmp', 'w').write(json.dumps({'base': dict(sorted(out.items()))}, indent=1)); os.replace(p+'.tmp', p)
