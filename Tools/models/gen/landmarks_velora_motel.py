"""The roadside motel: two storeys of rooms off a balcony, a glazed lobby under its own canopy, a stair at each end, and a
sign on its own ground (`stand`)."""
from landmarks_velora_kit import *
BUFF, TEAL, MINT, ALU, CON, CORAL = 0xcfc7a4, 0x2f8f90, 0xbfe3d6, 0xc6cacb, 0xaaa69e, 0xd0694c
FONT = {'M': [((0, 0), (0, 5)), ((0, 5), (1.5, 2)), ((1.5, 2), (3, 5)), ((3, 5), (3, 0))], 'O': [((0, 0), (0, 5)), ((0, 5), (3, 5)), ((3, 5), (3, 0)), ((3, 0), (0, 0))], 'T': [((0, 5), (3, 5)), ((1.5, 5), (1.5, 0))],
        'E': [((0, 0), (0, 5)), ((0, 5), (3, 5)), ((0, 2.5), (2.4, 2.5)), ((0, 0), (3, 0))], 'L': [((0, 5), (0, 0)), ((0, 0), (3, 0))], 'R': [((0, 0), (0, 5)), ((0, 5), (3, 5)), ((3, 5), (3, 2.6)), ((3, 2.6), (0, 2.6)), ((1.2, 2.6), (3, 0))],
        'A': [((0, 0), (0, 5)), ((0, 5), (3, 5)), ((3, 5), (3, 0)), ((0, 2.2), (3, 2.2))], 'I': [((1.5, 0), (1.5, 5))], 'D': [((0, 0), (0, 5)), ((0, 5), (2.2, 5)), ((2.2, 5), (3, 4)), ((3, 4), (3, 1)), ((3, 1), (2.2, 0)), ((2.2, 0), (0, 0))],
        'V': [((0, 5), (1.5, 0)), ((1.5, 0), (3, 5))], 'C': [((3, 5), (0, 5)), ((0, 5), (0, 0)), ((0, 0), (3, 0))], 'N': [((0, 0), (0, 5)), ((0, 5), (3, 0)), ((3, 0), (3, 5))], 'Y': [((0, 5), (1.5, 2.5)), ((3, 5), (1.5, 2.5)), ((1.5, 2.5), (1.5, 0))]}

def text(m, mat, P, s_, u, v, h, col, w=.16, gap=.3, d=.05):
    """Letters of straight strokes, centred on u, their feet at v, h tall."""
    k = h/5; adv = lambda c: (3*k if c != 'I' else 1.2*k)+gap*h; u -= (sum(adv(c) for c in s_)-gap*h)/2; n = unit(P(0, 0, -1)-P(0, 0, 0))
    for c in s_:
        for (a, b), (e, f) in FONT[c]:
            o = -.9*k if c == 'I' else 0; p, q = P(u+a*k+o, v+b*k, -d/2), P(u+e*k+o, v+f*k, -d/2); t = unit(q-p)*w*h*.42; m.beam(mat, p-t, q+t, w*h, d, col, up=n, skip='z-z+y-' if h < .5 else 'y-')
        u += adv(c)

def rail(m, a, b, balus=.7, last=True):
    """A steel balustrade from a to b (their feet), level or up a stair."""
    a, b = V(*a), V(*b); up = V(0, 1, 0)
    m.beam('steel', a+up*1.0, b+up*1.0, .07, .05, TEAL)
    if not m.q: m.beam('steel', a+up*.5, b+up*.5, .03, .16, mix(TEAL, BUFF, .35)); return
    m.beam('steel', a+up*.12, b+up*.12, .04, .04, TEAL); k = max(1, round(np.linalg.norm(b-a)/balus))
    for i in range(k+last): p = a+(b-a)*i/k; m.beam('steel', p+up*.12, p+up*.98, .022, .022, TEAL, up=(1, 0, 0), skip='z-z+')

def stair(m, p, d, n, rise, go, w, side):
    """Open concrete treads between steel strings, from p (the middle of its foot) along d; a rail on `side` (-1, 1 or both)."""
    p, d = V(*p), V(*d); s_ = unit(np.cross(d, (0, 1, 0))); top = p+d*(n*go)+V(0, n*rise, 0)
    for g in (-1, 1): m.beam('steel', p+s_*g*w/2-V(0, .05, 0), top+s_*g*w/2-V(0, .05, 0), .06, .3, TEAL)
    if m.q:
        for i in range(n): q = p+d*(go*(i+.5))+V(0, rise*(i+1)-.03, 0); m.beam('concrete', q-s_*(w/2-.03), q+s_*(w/2-.03), go+.03, .07, CON, skip='z-z+')
    else: m.beam('concrete', p, top, w, .08, CON)
    for g in side: rail(m, p+s_*g*(w/2)+V(0, .1, 0), top+s_*g*(w/2)+V(0, .1, 0), .42)

def motel(m):
    # The slab it stands on, its walls down into falling ground.
    pl = [(17.5, .1), (-4.4, .1), (-4.4, -1.54), (-17.5, -1.54), (-17.5, 13.5), (17.5, 13.5)]
    m.footing('skirt', pl, CON, .3, vents=((4, -8), (4, 8), (0, 8)) if m.q else (), cellar=((4, -.2),), door='trim', dcol=0x5a6660, proud=0)
    for a in ((-17.5, -4.4, -1.54, 13.5), (-4.4, 17.5, .1, 13.5)): m.quad('concrete', (a[0], .35, a[3]), (a[1], .35, a[3]), (a[1], .35, a[2]), (a[0], .35, a[2]), CON, m.n(1, 6, 10), m.n(1, 5, 8), lambda p: C(CON, 1+.09*nz(p, 2.5)))
    if m.q: m.box('concrete', -3.4, 0, -.4, .18, -.35, .1, C(CON, .95), bv=.02); m.box('concrete', -13.6, -11.4, -.4, .18, -1.95, -1.5, C(CON, .95), bv=.02)
    # Ground floor: rooms either side of a passage, the office wing at the left, stores behind.
    G0, G1, U1 = .35, 2.95, 5.72; F = 2.73; B = 9.65; rooms = []; wn = lambda h, k, x, w, a, b, lit=False, nu=2, nv=1: rooms.append((h, k, h.op(k, x, w, a, b, 0, .12), lit, nu, nv))
    A = Hall(m, .1, 15.15, F, B, G0, G1); L = Hall(m, -10.2, -3.55, F, B, G0, G1); W = Hall(m, -16.6, -10.2, 5.2, 13.4, G0, G1); U = Hall(m, -15.17, 15.15, F, B, G1, U1); X = Hall(m, -16.6, -10.2, B-.02, 13.4, G1, 5.5); S = Hall(m, 1.95, 7.5, B-.02, 13.1, G0, 2.72)
    doors = []; bay = 25.35/6
    def room(h, x0, y, i, flip):
        a, b = (.62, 2.45) if not flip else (bay-.62, bay-2.45); doors.append((h, h.op('N', x0+a, .92, y, y+2.1, 0, .12), i)); wn(h, 'N', x0+b, 2.05, y+.62, y+2.12, i in (1, 4, 7))
    for i in range(6): room(U, -10.2+bay*i, 3.09, i, i % 2 == 0)
    for i in range(3): room(A, .35+(15.05/3.6)*i*1.17, G0+.02, 6+i, i % 2 == 0)
    room(L, -8.6, G0+.02, 9, False); wn(U, 'N', -12.0, 1.4, 3.7, 5.2); wn(U, 'N', -14.0, 1.4, 3.7, 5.2, True)
    if m.q:
        for x in (-8, -3.8, .4, 4.6, 8.8, 13): wn(U, 'S', x, .75, 4.3, 5.15, x == 4.6, 1)
        for h, xs in ((A, (.95, 9.6, 12.6)), (L, (-8.6, -5.4))):
            for x in xs: wn(h, 'S', x, .75, 1.6, 2.45, False, 1)
        wn(S, 'S', 4.8, 1.8, 1.7, 2.4); wn(X, 'S', -13.4, 1.8, 3.75, 5.1, True); wn(W, 'S', -13.4, 1.8, 1.0, 2.4); wn(X, 'W', 11.6, 2.2, 3.75, 5.1); wn(W, 'W', 11.6, 2.2, 1.0, 2.4, True); wn(W, 'W', 8.3, 1.0, 1.2, 2.4); wn(U, 'W', 6.2, 1.4, 3.75, 5.1); wn(U, 'E', 6.2, 1.4, 3.75, 5.1, True)
    sd = S.op('W', 11.4, .95, .37, 2.35, 0, .1) if m.q else None
    for h in (A, L, W): h.build('render', BUFF, foot=.8)
    S.build('render', BUFF, sides='ESW', foot=.8); U.build('boards', TEAL, sides='ESW'); X.build('boards', TEAL, sides='ESW'); U.build('render', BUFF, sides='N')
    if sd: m.door(S.P['W'], sd, 'trim', TEAL, 'trim', MINT)
    for h, k, o, lit, nu, nv in rooms:
        m.window(h.P[k], o, 'steel', ALU, nu, nv, fw=.055, bar=.05, lit=lit, sill='concrete' if m.q else None, scol=CON)
        if m.q and k == 'N' and o.u1-o.u0 > 1.9: c = (o.u0+o.u1)/2; P = h.P[k]; m.ubox('steel', P, c-.42, c+.42, o.v0-.5, o.v0-.12, -.16, .02, 0x9aa09f); m.ubox('plain', P, c-.36, c+.36, o.v0-.45, o.v0-.17, -.168, -.15, 0x3a4042)
    for h, o, i in doors:
        P = h.P['N']; c = TEAL if i % 3 else CORAL; m.poly('trim', [P(u, v, o.dep) for u, v in m.outline(o)], C(c, .95+.1*m.r.random()))
        if m.q:
            m.ring('steel', P, o, -.05, .05, -.02, o.dep, 0xeae7da); m.ubox('steel', P, o.u1-.17, o.u1-.11, o.v0+.95, o.v0+1.1, o.dep-.05, o.dep, 0x8a8478); m.ubox('trim', P, o.u0+.16, o.u1-.16, o.v0+1.25, o.v1-.18, o.dep-.012, o.dep, C(c, 1.12))
            m.ubox('glow', P, o.u1+.14, o.u1+.24, o.v0+1.75, o.v0+1.95, -.1, 0, 0xf0d9a0)
    if m.q:   # a skirting course in brick red, and the boards' corner strips
        for h, ks in ((A, 'NES'), (L, 'NSW'), (W, 'ESW'), (S, 'ESW')):
            for k in ks:
                u0, u1 = h.span(k); cuts = sorted((o.u0-.06, o.u1+.06) for o in h.ops[k] if o.v0 < .6); a = u0
                for c0, c1 in cuts+[(u1, u1)]: m.ubox('render', h.P[k], a, c0, .35, .52, -.03, 0, 0x8a5040) if c0-a > .05 else None; a = c1
        for x in (-15.17, 15.15): m.box('trim', x-.07, x+.07, G1, 5.7, B-.07, B+.07, MINT); m.box('trim', x-.07, x+.07, G1, 6.5, F-.07, F+.07, MINT)
        for k in 'ESW': u0, u1 = U.span(k); m.ubox('trim', U.P[k], u0, u1, G1-.06, G1+.1, -.05, .02, MINT)
    # The passage: its ceiling, a lamp, a drinks machine with its light on, and the way through.
    m.f('render', [(-3.55, 2.93, F), (.1, 2.93, F), (.1, 2.93, B), (-3.55, 2.93, B)], 0xb8b294)
    if m.q: m.box('trim', -.72, .08, .36, 2.15, 4.2, 5.2, CORAL, bv=.03); m.box('glow', -.735, -.71, 1.0, 1.98, 4.3, 5.1, 0xf4ead0, skip='x+'); m.box('steel', -.75, -.72, .55, .8, 4.45, 4.95, 0x33383a); m.box('glow', -1.95, -1.5, 2.88, 2.93, 5.6, 6.6, 0xfff0cc); m.lamp((-1.7, 2.6, 6))
    # The roof: one low slope, highest over the balcony; the office wing's behind it.
    ry = lambda z: 5.76+.118*(B-z); m.mesh('boards', [(-15.17, U1, F), (-15.17, ry(F)-.04, F), (-15.17, U1, B)], [(0, 1, 2)], TEAL); m.mesh('boards', [(15.15, U1, F), (15.15, ry(F)-.04, F), (15.15, U1, B)], [(0, 2, 1)], TEAL)
    m.quad('render', (15.15, U1, F), (-15.17, U1, F), (-15.17, ry(F)-.04, F), (15.15, ry(F)-.04, F), BUFF)
    rc = lambda p: C(0x777672, 1+.12*nz(p, 3)+.05*nz(p, .6))
    m.slab('roof', [(-16.4, ry(10.2)+.12, 10.2), (16.4, ry(10.2)+.12, 10.2), (16.4, ry(1.0)+.12, 1.0), (-16.4, ry(1.0)+.12, 1.0)], .14, 0x777672, under='render', edge='trim', ucol=0xd8d2b8, ecol=MINT, nu=m.n(1, 10, 16), nv=m.n(1, 4, 6), fn=rc)
    m.slab('roof', [(-17.0, 5.52, 13.9), (-9.8, 5.52, 13.9), (-9.8, 5.72, 9.9), (-17.0, 5.72, 9.9)], .14, 0x777672, under='render', edge='trim', ucol=0xd8d2b8, ecol=MINT, nu=m.n(1, 3, 4), nv=m.n(1, 2, 3), fn=rc)
    m.slab('roof', [(1.7, 2.8, 13.4), (7.75, 2.8, 13.4), (7.75, 2.98, 9.66), (1.7, 2.98, 9.66)], .1, 0x777672, under='render', edge='trim', ucol=0xd8d2b8, ecol=MINT, nu=m.n(1, 3, 4), nv=m.n(1, 2, 3), fn=rc)
    y = ry(1.0); m.box('trim', -16.45, 16.45, y-.3, y+.16, .92, 1.02, MINT, bv=.02 if m.q else 0); m.box('trim', -16.46, 16.46, y-.1, y-.02, .9, .94, TEAL) if m.q else None
    if m.q:
        m.box('trim', -16.4, 16.4, ry(10.2)-.06, ry(10.2)+.05, 10.2, 10.32, MINT, skip='z-')
        for x in (-9.4, 8.2, 14.9): m.rod('trim', (x, .4, B+.1), (x, ry(10.2)-.05, B+.1), .05, None, 6, MINT, caps=(0, 0))
        for x, z in ((-6, 7), (2.5, 7.6), (11, 7)): m.rod('steel', (x, ry(z), z), (x, ry(z)+.55, z), .09, None, 8, 0x8a8e90); m.rod('steel', (x, ry(z)+.55, z), (x, ry(z)+.62, z), .14, .1, 8, 0x8a8e90)
    # The chimney, in stone, at the wing's corner.
    m.box('stone', -10.25, -9.45, .35, 7.7, 11.8, 13.2, 0xb9b094, bv=.03 if m.q else 0); m.box('concrete', -10.35, -9.35, 7.7, 7.86, 11.7, 13.3, CON, bv=.03 if m.q else 0)
    if m.q: m.rod('render', (-9.85, 7.86, 12.2), (-9.85, 8.2, 12.2), .15, .13, 10, 0xa05a42); m.rod('render', (-9.85, 7.86, 12.8), (-9.85, 8.2, 12.8), .15, .13, 10, 0xa05a42)
    # The balcony on its posts, its rail, the stairs.
    m.box('concrete', -15.3, 16.2, 2.86, 3.08, 1.5, F, CON, bv=.02 if m.q else 0); m.box('trim', -15.32, 16.22, 2.9, 3.02, 1.46, 1.5, TEAL)
    px = [-9.0, -4.3, .5, 5.3, 10.1, 14.9]
    for x in px:
        m.box('steel', x-.055, x+.055, .35, ry(1.6)-.0, 1.55, 1.66, MINT, skip='y-y+')
        if m.q: m.box('steel', x-.11, x+.11, .35, .38, 1.5, 1.71, ALU, skip='y-')
    if m.q: m.box('steel', -15.2, -15.09, 3.08, ry(1.6), 1.55, 1.66, MINT, skip='y-y+')
    for a, b in ((-15.15, -5.2), (-4.15, 16.15)):
        cuts = [a]+[x for x in px if a < x < b]+[b] if m.q else [a, b]
        for p, q in zip(cuts, cuts[1:]): rail(m, (p, 3.08, 1.6), (q, 3.08, 1.6), last=q == -5.2)
    rail(m, (-15.15, 3.08, F), (-15.15, 3.08, 1.6), last=False); rail(m, (16.15, 3.08, 1.6), (16.15, 3.08, F-.05))
    stair(m, (-8.65, .35, .95), (1, 0, 0), 15, .182, .23, 1.0, (1,) if m.q else ()); m.box('concrete', -5.2, -4.15, 2.9, 3.08, .43, 1.5, CON)
    if m.q: rail(m, (-5.2, 3.08, .46), (-4.15, 3.08, .46), last=False); rail(m, (-4.15, 3.08, .46), (-4.15, 3.08, 1.5), last=False); m.box('steel', -4.24, -4.14, .1, 2.9, .45, .55, MINT, skip='y-y+')
    stair(m, (15.7, .35, 6.2), (0, 0, -1), 15, .182, .232, .95, (1,) if m.q else ())
    # The lobby: glass between posts, its desk lit behind, its canopy with a stripe.
    x0, x1, z0, z1 = -14.9, -10.3, .6, 5.2; O = Hall(m, x0, x1, z0, z1, .35, 2.9); k = m.n(1, 4, 4); ops = [O.op('N', x0+.1+(x1-x0-.2)*(i+.5)/k, (x1-x0-.2)/k-.08, .55, 2.75, 0, .08) for i in range(k)]; ow = [O.op('W', z0+.15+4.3*(i+.5)/k, 4.3/k-.08, .55, 2.75, 0, .08) for i in range(k)]; od = O.op('E', 1.35, 1.0, .37, 2.5, 0, .08)
    O.build('trim', 0xeae7da, sides='NEW', foot=.5)
    for i, o in enumerate(ops): m.window(O.P['N'], o, 'steel', ALU, 1, 1, fw=.05, lit=True)
    for i, o in enumerate(ow): m.window(O.P['W'], o, 'steel', ALU, 1, 1, fw=.05, lit=i > 1)
    m.window(O.P['E'], od, 'steel', TEAL, 1, 1, fw=.09, lit=True)
    if m.q: m.ubox('steel', O.P['E'], od.u0+.14, od.u0+.18, 1.1, 1.8, .0, .07, ALU)
    m.box('trim', -15.7, -9.6, 2.62, 2.86, -.5, 1.5, MINT, bv=.05 if m.q else 0, top=0x9a9890); m.box('trim', -15.7, -15.2, 2.62, 2.86, 1.5, 5.2, MINT); m.box('trim', -15.73, -9.57, 2.7, 2.77, -.53, -.49, CORAL)
    if m.q:
        for x in (-14.2, -12.6, -11.0): m.box('glow', x-.25, x+.25, 2.6, 2.625, .0, .3, 0xfff0cc, skip='y+')
        for x in (-15.4, -9.9): m.rod('steel', (x, .35, -.25), (x, 2.64, -.25), .05, None, 8, MINT, caps=(0, 0))
        text(m, 'glow', flat(0, 0, -.5), 'MOTEL', 12.65, 2.96, .5, 0xffd9a0, .15); m.beam('steel', (-14.6, 2.9, -.44), (-10.7, 2.9, -.44), .05, .07, TEAL)
    m.lamp((-12.6, 2.4, -.2))
    # The car park, laid on the ground: tarmac and its bays.
    lx = lambda a, b, c, d, y, col, nu, nv, mt: m.quad(mt, (a, y, d), (b, y, d), (b, y, c), (a, y, c), col, nu, nv, lambda p: C(col, 1+.14*nz((p[0], 0, p[2]), 2.6)-.16*max(0, nz((p[0]+9, 0, p[2]), 1.4))))
    lx(-5.4, 17.2, -14.2, -1.6, .035, 0x54534f, m.n(3, 10, 20), m.n(2, 6, 12), 'drape-tarmac')
    if m.q:
        for x in (1.14, 4.05, 7.28, 10.35, 13.33, 16.05): lx(x-.06, x+.06, -6.4, -1.75, .06, 0xd6d4c7, 1, 3, 'drape')
        for x in (1.14, 3.78, 6.5, 9.48, 12.55, 15.79): lx(x-.06, x+.06, -13.96, -9.3, .06, 0xd6d4c7, 1, 3, 'drape')

def sign(m):
    """The sign, facing up and down the road: a name board, five panels stepping up with a letter each, a light box, and a mermaid's tail."""
    m.named('stand', (-6.8, 0, -11.6)); ST = 0x7a3a2c
    m.box('stone', -.9, .9, -2.5, .85, -2.9, 2.05, 0xb9b094, bv=.06 if m.q else 0); m.box('concrete', -.98, .98, .85, 1.0, -2.95, 2.07, CON, bv=.03 if m.q else 0)
    for z in (-1.75, .95): m.box('steel', -.09, .09, 1.0, 9.0, z-.09, z+.09, ST, skip='y-')
    m.box('trim', -.16, .16, 5.6, 7.3, -2.85, 1.95, CORAL if m.q else mix(CORAL, 0xe8fff8, .3), bv=.05 if m.q else 0); m.box('trim', -.13, .13, 3.9, 5.2, -2.3, 1.5, 0xf0ead8, bv=.03 if m.q else 0)
    cs = [TEAL, CORAL, 0xe0b040, CORAL, TEAL]; lift = lambda i: .12 if i % 2 else 0
    for i in range(5): z = -2.45+i; m.box('trim', -.2, .2, 7.45+lift(i), 8.75+lift(i), z-.47, z+.47, cs[i] if m.q else mix(cs[i], 0xffffff, .3), bv=.05 if m.q else 0)
    for yaw, g in ((270, 1), (90, -1)):
        P, Q, R = (flat(-d*g, 0, 0, yaw) for d in (.2, .16, .13)); m.ubox('glow', R, *sorted((g*-2.2, g*1.4)), 3.98, 4.18 if m.q else 5.1, -.02, 0, 0xf4e2b8)
        if not m.q: continue
        for i, c in enumerate('MOTEL'): j = i if g > 0 else 4-i; text(m, 'glow', P, c, g*(-2.45+j), 7.68+lift(j), .85, 0xffe9c0, .15)
        text(m, 'glow', Q, 'MERMAID', g*-.45, 6.08, .74, 0xbfeee6, .13, .24); text(m, 'plain', R, 'VACANCY', g*-.4, 4.4, .5, 0x7a2c2a, .15)
        for v in (5.7, 7.16): m.ubox('glow', Q, *sorted((g*-2.72, g*1.82)), v, v+.04, -.03, 0, 0xffd9a0)
    k = m.n(6, 14, 18); pts = [(1.35-.9*math.sin(t*2.8)+.3*t, 8.6+1.35*t, .36*(1-t)**.8+.08) for t in (i/k for i in range(k+1))]
    m.f('trim', [(0, 8.6, 1.35)]*0+[(-.3, 8.62, 1.05), (.3, 8.62, 1.05), (.3, 8.62, 1.65), (-.3, 8.62, 1.65)], TEAL)
    for i, (a, b) in enumerate(zip(pts, pts[1:])): m.rod('trim', (0, a[1], a[0]), (0, b[1]+.02, b[0]), a[2], b[2], m.n(5, 10, 14), C(0x22b0aa, .92+.14*(i % 2)), caps=(0, 0))
    z, y = pts[-1][0], pts[-1][1]
    for g in (-1, 1):
        e = [(z, y-.12), (z+g*.35, y+.02), (z+g*.85, y+.5), (z+g*.95, y+.78), (z+g*.45, y+.5), (z, y+.2)]; tr = [(0, 1, 5), (1, 4, 5), (1, 2, 4), (2, 3, 4)]
        for s_ in (-1, 1):
            for t in tr: q = [(s_*.05, e[i][1], e[i][0]) for i in t]; nx = np.cross(V(*q[1])-V(*q[0]), V(*q[2])-V(*q[0]))[0]; m.f('trim', q if nx*s_ > 0 else q[::-1], 0x2cc4bc)
        for a, b in zip(e, e[1:]): q = [(-.05, a[1], a[0]), (.05, a[1], a[0]), (.05, b[1], b[0]), (-.05, b[1], b[0])]; m.f('trim', q if g < 0 else q[::-1], 0x1f9a95)
    m.lamp((-.8, 4.6, -.4)); m.lamp((.8, 4.6, -.4))
def full(m): motel(m); sign(m)
ALL = {'motel': full}
