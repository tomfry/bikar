"""Bikar's animals (Content/Base/models/animals), every level of each. The how is in animals_lib.py; here is each animal.

  nice /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -noaudio --python Tools/models/gen/animals.py -- [donkey fox ...] [--levels ,far]

With no names, all of them. Writes into the checkout (or $ANIMALS_OUT). Those sculpted here are Bikar's own; those that start
from an adapted model (`source`) read it from source/animals and keep its credit. Their coats' pictures are materials.json's
(`horse/coat`...); every level carries its colours in its corners."""
import sys, os, math; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.dont_write_bytecode = True
from animals_lib import *
MAKE = {}
def animal(*names):
    def d(f):
        for n in names: MAKE[n] = f
        return f
    return d
DARK = rgb('#120d0b')
def side(s, y, z, out=.6):
    """The half width of a sculpt at a height and a place along it."""
    x = np.linspace(0, out, 1200); d = s(np.stack([x, x*0+y, x*0+z], 1)); i = np.nonzero(d < 0)[0]; return float(x[i[-1]]) if len(i) else 0.
def eye(x, y, z, r, L, iris='#2a1a10', aim=(1, .1, -.45), sink=.55, squash=.8, pupil=None, glint=False):
    """A glossy eye sunk in the head, one each side; at the hi level a pupil and the light caught in it."""
    a = unit(A(*aim)); iris = rgb(iris)*(.55 if pupil and L != 'hi' and not glint else 1); n, m = {'hi': (16, 10), '': (12, 8) if glint else (10, 6)}.get(L, (6, 4)); f = unit(np.cross([0, 1, 0], a)); u = np.cross(a, f); R = np.stack([f, u, a], 1); c = A(x, y, z)-a*r*sink
    V, T, N, C, mt = ball(c, (r, r*squash, r), iris, 'eye', n, m, R); q = (V-c)@R/r; e = np.hypot(q[:, 0]/1, q[:, 1]/squash*.8)
    if pupil is not None: C = np.where((np.hypot(q[:, 0]/pupil[0], q[:, 1]/pupil[1]) < 1)[:, None], DARK*.6, C)
    p = [(V, T, N, C, mt)]
    if glint: p.append(ball(c+r*(.86*a+A(0, .42, -.1)), r*.17, A(1, 1, 1), 'eye', 5, 4))      # the light caught in it
    return p+[mirror(x) for x in p]
def ear(base, tip, w, face, inner, outer, L, cup=.5, prof=None, bow=0., thick=.006, tipc=None, pair=True):
    """A cupped ear from base to tip, w its half width, open towards `face`."""
    base, tip = A(*base), A(*tip); ax = tip-base; ln = np.linalg.norm(ax); ax = ax/ln; F = A(*face); F = unit(F-(F@ax)*ax); X = np.cross(ax, F); m, n = {'hi': (12, 9), '': (7, 5), 'far': (4, 3)}.get(L, (3, 3))
    pr = prof or [(0, .45), (.15, .8), (.4, 1), (.7, .78), (.9, .38), (1, .06)]; t = np.linspace(0, 1, m); W = np.interp(t, *zip(*pr))*w; u = np.linspace(-1, 1, n)
    G = np.array([[base+ax*ln*a+F*(bow*math.sin(a*math.pi)*ln)+X*b*ww*(1-.25*cup*abs(b))+F*(cup*ww*(b*b)*1.1) for b in u] for a, ww in zip(t, W)])
    ci = np.array([[mix(rgb(inner), rgb(outer), .15+.75*abs(b)**3) for b in u] for a in t]); co = np.array([[rgb(outer) for b in u] for a in t])
    if tipc: k = smooth(.6, .95, t)[:, None, None]; ci, co = ci*(1-k)+rgb(tipc)*k, co*(1-k)+rgb(tipc)*k
    f = np.cross(G[1, 1]-G[0, 1], G[1, 2]-G[1, 1])@F
    if f > 0: G, ci, co = G[:, ::-1], ci[:, ::-1], co[:, ::-1]
    p = sheet(G, ci, 'coat', thick, co); return both(p) if pair else [p]
def hoof(x, z, r, h, col, L, long=1.25, toe=.012, cloven=False, y0=0., turn=0.):
    """A hoof, or a cloven one's two halves: a hard rim, a sloping wall, a flat sole."""
    n = {'hi': 16, '': 10, 'far': 6}.get(L, 4); a = np.arange(n)*2*math.pi/n; col = rgb(col); out = []
    def half(cx, w, sgn):
        R = [np.stack([cx+np.cos(a)*w*k, a*0+y, z-toe*(1-y/h)*1.6+np.sin(a)*r*long*k*(1 if not cloven else 1.05)], 1) for y, k in ((h, .84), (h*.72, .93), (0, 1.08))]
        if cloven: 
            for q in R: q[:, 0] = np.where((q[:, 0]-cx)*sgn < 0, cx+(q[:, 0]-cx)*.7, q[:, 0]); 
            R = [q-[sgn*.0, 0, 0] for q in R]
        out.append(ring(np.array(R), True, np.array([col*1.15, col, col*.75]), 'horn', (True, True), flip=False))
    if cloven and L != 'distant': half(x-r*.5, r*.47, -1); half(x+r*.5, r*.47, 1)
    else: half(x, r, 0)
    res = []
    for V, T, N, C, m in out:
        f = np.cross(V[T[:, 1]]-V[T[:, 0]], V[T[:, 2]]-V[T[:, 0]]); 
        if (f*(V[T].mean(1)-V.mean(0))).sum() < 0: T, N = T[:, ::-1], -N
        N = unit(N*[1, .35, 1]); res.append((V+[0, y0, 0], T, N, C, m))
    return res
def pairs(ps): return [q for p in ps for q in both(p)]
def mane(top, h0, h1, w0, col, L, taper=.5, rough=1., over=False):
    """Hair standing in a ridge along the points `top`."""
    rows = {'hi': 34}.get(L, 14); Q = spline(top, 12); Q = Q[np.linspace(0, len(Q)-1, rows).astype(int)]; T = unit(np.gradient(Q, axis=0)); G, K = [], []
    for i, (q, t) in enumerate(zip(Q, T)):
        up = np.cross(t, [1, 0, 0]); up = -up if over else up if up[1] > 0 or up[2] > 0 else -up; e = math.sin(math.pi*min(1, .08+.92*i/(rows-1)))**taper; h = (h0+h1*e)*(1+rough*(.13*math.sin(i*2.4)+.1*math.sin(i*5.1))); w = w0*e+w0*.2
        G.append([q+A(sx*w*wx, 0, 0)+up*(h*uy-h0*.55) for sx, wx, uy in ((-1, 1, 0), (-1, .75, .6), (-1, .15, 1), (1, .15, 1), (1, .75, .6), (1, 1, 0))]); K.append(col*(1+.25*math.sin(i*3.7)))
    return [outward(ring(np.array(G), True, np.array(K), 'coat'))]
def centre_(D):
    """How far write moves a sculpt along z to centre it."""
    return (D.P[:, 2].min()+D.P[:, 2].max())/2
def outward(p):
    V, F, N, C, m = p; f = np.cross(V[F[:, 1]]-V[F[:, 0]], V[F[:, 2]]-V[F[:, 0]]); return p if f[:, 0]@V[F].mean(1)[:, 0] > 0 else (V, F[:, ::-1], -N, C, m)
class Dense:
    """A sculpt meshed once, for all its levels."""
    def __init__(s, k, cell): s.k = k; s.P, s.T = k.mesh(cell); print('  sculpted', len(s.T), flush=True)
    def body(s): return s.P, s.T, lambda P, N: s.k.grad(P)
def headmore(z, y=-9, k=1., soft=.1):
    """A weight that keeps more triangles in front of z and above y (the head)."""
    return lambda P: k*(smooth(z+soft, z-soft, P[:, 2]) if z < 9 else 1)*smooth(y-soft, y+soft, P[:, 1])

# ---- the donkey
@animal('donkey', 'donkey-grazing')
def donkey(names, levels):
    for gz in (False, True):
        k = [n for n in names if ('graz' in n) == gz]
        if k: ass(k, levels, gz)
def ass(names, levels, gz):
    R = rot('x', -36); H = lambda P: (np.asarray(P, float)-[0, 1.385, -.675])@R.T+[0, .5, -.67]; back = lambda P: (P-[0, .5, -.67])@R+[0, 1.385, -.675]      # the head as it hangs, and back again
    s = Sculpt()
    s.trunk([(.68, 1.0, .88, .05), (.62, 1.07, .78, .13), (.5, 1.125, .68, .195), (.33, 1.13, .635, .222), (.1, 1.09, .585, .238), (-.1, 1.085, .565, .235), (-.27, 1.12, .575, .2), (-.4, 1.12, .65, .155), (-.49, 1.03, .76, .1)], .05)
    s.tube([(0, .91, -.33, .115, .2), (0, .83, -.49, .09, .165), (0, .69, -.605, .072, .13), (0, .55, -.665, .066, .1)] if gz else [(0, .95, -.33, .115, .2), (0, 1.08, -.47, .09, .165), (0, 1.22, -.59, .072, .13), (0, 1.335, -.69, .066, .1)], .07)
    neck, s.ops = s.ops, []
    s.tube([(0, 1.385, -.675, .05, .06), (0, 1.345, -.745, .076, .1), (0, 1.285, -.81, .07, .098), (0, 1.215, -.875, .053, .074), (0, 1.15, -.93, .05, .064), (0, 1.12, -.957, .052, .06), (0, 1.105, -.97, .046, .052)], .03)
    s.blob((.045, 1.325, -.775), (.032, .055, .05), .03, True).blob((.052, 1.372, -.79), (.024, .012, .03), .02, True)                 # jaw, brow
    s.blob((.03, 1.14, -.992), (.021, .024, .018), .02, True).cut((.036, 1.145, -1.01), (.011, .017, .016), k=.006, pair=True)               # nostril
    s.tube([(.05, 1.108, -.93, .003, .004), (.036, 1.098, -.975, .003, .004), (0, 1.095, -1.01, .003, .004)], .006, True, op='cut')               # mouth
    ex = side(s, 1.338, -.795)
    if gz: s.turned(H, R)
    s.ops = neck+s.ops
    s.blob((.12, .9, -.33), (.07, .2, .1), .06, True, rot('x', 20)); s.blob((.13, .92, .45), (.085, .2, .17), .08, True)
    s.tube([(.125, .78, -.35, .068, .095), (.12, .64, -.335, .052, .066), (.112, .5, -.345, .036, .044), (.108, .4, -.355, .034, .038), (.108, .365, -.352, .031, .035), (.107, .3, -.345, .022, .028), (.107, .2, -.345, .021, .027), (.108, .125, -.347, .028, .032), (.108, .085, -.36, .022, .025), (.108, .045, -.375, .027, .03)], .045, True)
    s.tube([(.135, .82, .42, .09, .15), (.14, .67, .39, .072, .1), (.128, .55, .455, .047, .064), (.116, .46, .53, .032, .044), (.112, .41, .553, .03, .042), (.11, .34, .545, .026, .033), (.108, .23, .528, .022, .028), (.108, .13, .518, .029, .033), (.108, .085, .503, .023, .026), (.108, .045, .49, .027, .03)], .05, True)
    s.tube([(0, 1.0, .66, .026), (0, .93, .725, .024), (0, .8, .745, .019), (0, .62, .74, .015)], .03)
    D = Dense(s, .0075); ez, ey = -.795, 1.338; C = [rgb(x) for x in ('#6b6057', '#e4dccf', '#3a312b', '#241d1a', '#82766b')]
    def over(P): return P[:, 2]+.28+(1.1-P[:, 1])*-.18+.004*fbm(P, 9, 1)
    cross = [lambda P: .011-over(P)+np.where(P[:, 1] < .7, -1, 0), lambda P: over(P)+.011+np.where(P[:, 1] < .7, -1, 0)]
    def colour(P, N, on):
        if gz: hd = ((P[:, 1] < .62) & (P[:, 2] < -.53))[:, None]; P, N = np.where(hd, back(P), P), np.where(hd, N@R, N)
        x, y, z = P.T; n = fbm(P, 9, 1); c = mix(C[0], C[4], .5+.5*n); c = mix(c, C[0]*.82, smooth(.2, .9, fbm(P, 3.5, 5)))
        leg = smooth(.55, .1, y); c = mix(c, C[4]*.95, leg*.4); belly = smooth(-.25, -.75, N[:, 1])*smooth(.45, .6, y)*smooth(-.75, -.4, z); c = mix(c, C[1], belly*.9)
        c = mix(c, C[1]*.95, smooth(.09, .04, np.abs(x))*0+smooth(.0, -.35, N[:, 1])*smooth(-.35, -.45, z)*smooth(-.8, -.65, z)*smooth(1.0, 1.15, y)*.4)       # throat
        inner = smooth(-.3, -.8, N[:, 0]*np.sign(x))*smooth(.75, .6, y)*smooth(.2, .35, y); c = mix(c, C[1], inner*.55)
        d = smooth(.02, .009, np.abs(x)+.003*n)*smooth(.3, .7, N[:, 1])*smooth(-.45, -.38, z); c = mix(c, C[2], d*.85)       # the stripe down the back
        c = mix(c, C[2], np.where(on[0] & on[1], .8, 0)*smooth(.7, .84, y))                         # and over the shoulders
        u = (P-A(0, 1.345, -.745))@unit(A(0, -.245, -.23)); h = smooth(1.05, 1.1, y)*smooth(-.6, -.66, z)
        c = mix(c, C[1]*1.03, smooth(.185, .225, u+.006*n)*h); c = mix(c, rgb('#8b8079'), smooth(.262, .29, u)*h*.75); q = np.linalg.norm((P*[0, 1, 1]-A(0, ey, ez))/[1, 1, 1.25], axis=1); c = mix(c, C[1], smooth(.046, .028, q)*h*.95); c = mix(c, C[3], smooth(.021, .016, q)*h)
        c = mix(c, C[3], smooth(.022, .012, np.linalg.norm((P*[0, 1, 1])-A(0, 1.145, -1.008), axis=1))*h); return mix(c, C[2], smooth(.85, .6, y)*smooth(.7, .72, z)*.7)
    top = [(0, 1.105, -.29), (0, 1.17, -.41), (0, 1.295, -.525), (0, 1.41, -.625), (0, 1.455, -.7), (0, 1.425, -.768)]
    def pieces(L):
        n = {'hi': 14}.get(L, 8); p = mane([(0, 1.1, -.36), (0, .965, -.6), (0, .75, -.71), (0, .63, -.768), (0, .54, -.792), (0, .475, -.79)] if gz else top, .034, .02, .017, C[3], L, over=gz); hd = []
        hd += ear((.042, 1.40, -.705), (.108, 1.645, -.635), .038, (.35, 0, -1), '#b9ab9c', '#7f756b', L, .75, tipc='#2f2723', bow=-.02)
        p += [tube([(0, .66, .741, .014), (0, .57, .74, .026), (0, .46, .735, .031), (0, .36, .73, .022), (0, .3, .728, .004)], [C[2], C[3], C[3], C[3]*.9, C[3]*.8], 'coat', n, {'hi': 3, '': 2}.get(L, 1))]
        for z in (-.39, .478): p += pairs(hoof(.108, z, .034, .052, '#3b342e', L))
        hd += eye(ex, ey, ez, .0215, L, '#22150d'); return p+([moved(x, H) for x in hd] if gz else hd)
    for n in names: make(n, levels, {'hi': 6500, '': 3000, 'far': 400, 'distant': 150}, D.body(), pieces, colour, marks=cross, weight=headmore(-.6, -9 if gz else .9))


# ---- the fox
@animal('fox')
def fox(names, levels):
    s = Sculpt(True)
    s.trunk([(.235, .372, .31, .03), (.2, .388, .275, .056), (.1, .386, .245, .068), (-.04, .376, .2, .073), (-.15, .388, .185, .069), (-.225, .375, .215, .052)], .03)
    s.tube([(0, .31, -.19, .055, .085), (0, .355, -.25, .05, .072), (0, .398, -.3, .046, .056)], .04)
    s.tube([(0, .425, -.297, .036, .038), (0, .425, -.335, .049, .044), (0, .413, -.375, .034, .034), (0, .396, -.415, .0195, .021), (0, .386, -.455, .0145, .0155), (0, .384, -.474, .011, .011)], .018)
    s.blob((.034, .405, -.335), (.024, .024, .026), .02, True).blob((.02, .437, -.37), (.012, .007, .016), .012, True).tube([(.03, .398, -.385, .002, .002), (.017, .381, -.43, .002, .002), (0, .377, -.47, .002, .002)], .004, True, op='cut')
    s.blob((.045, .3, -.17), (.03, .07, .05), .03, True); s.tube([(.045, .27, -.18, .024, .036), (.043, .2, -.165, .0175, .022), (.041, .12, -.182, .0135, .0155), (.041, .05, -.177, .0115, .0125), (.041, .018, -.188, .0155, .018), (.041, .01, -.208, .0145, .012)], .02, True)
    s.blob((.045, .3, .15), (.035, .075, .065), .03, True); s.tube([(.049, .26, .14, .034, .05), (.05, .2, .118, .023, .032), (.045, .15, .175, .014, .02), (.043, .118, .207, .0115, .017), (.042, .06, .193, .011, .013), (.042, .018, .185, .015, .018), (.042, .01, .165, .0145, .012)], .022, True)
    s.tube([(0, .352, .2, .02), (0, .335, .28, .032), (0, .295, .37, .047), (0, .25, .46, .05), (0, .212, .54, .036), (0, .19, .6, .008)], .03)
    D = Dense(s, .0036); ez, ey = -.372, .4275; ex = side(s, ey, ez, .1); O, R, W, B, G = (rgb(x) for x in ('#b0602a', '#7e3f1c', '#e9e2d6', '#1d1816', '#8b7a6a'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 26, 2); m = fbm(P, 11, 7); c = mix(O, rgb('#c2743a'), .5+.5*n); c = mix(c, R, smooth(.35, .95, N[:, 1]+.25*m)*smooth(-.3, -.2, z)*.7); c = mix(c, G, smooth(.1, .22, z)*smooth(.25, .1, z)*smooth(.4, -.2, N[:, 1])*.25)
        body = smooth(-.3, -.75, N[:, 1]+.15*n)*smooth(.17, .2, y)*smooth(.26, .2, z); c = mix(c, W, body*.85)
        chest = smooth(.047, .03, np.abs(x)+.008*n)*smooth(-.17, -.215, z)*smooth(.24, .27, y)*smooth(.2, -.2, N[:, 1]); c = mix(c, W, chest)
        cheek = smooth(.417, .407, y+.004*n-.33*np.maximum(-z-.39, 0)*0-.25*(np.abs(x)-.03))*smooth(-.285, -.31, z); c = mix(c, W, cheek)
        c = mix(c, B, smooth(.012, .005, np.hypot(y-(.41-.5*(-z-.4)), (z+.4)*.4))*smooth(-.375, -.385, z)*.4)
        leg = smooth(.16, .11, y+.012*n)*smooth(.27, .24, z); c = mix(c, B, leg*.95)
        t = smooth(.27, .33, z); c = mix(c, mix(O*.85, R, smooth(-.2, .6, m)), t*.6); c = mix(c, G*.7, t*smooth(0, .8, n)*.35); c = mix(c, W, smooth(.5, .525, z+.02*n)); q = np.linalg.norm((P-A(0, ey, ez))*[0, 1.2, 1], axis=1); return mix(c, B, smooth(.0135, .0095, q)*smooth(-.35, -.36, z)*.95)
    def pieces(L):
        n = 10 if L == 'hi' else 6; p = ear((.0265, .452, -.318), (.044, .524, -.32), .0235, (.45, 0, -1), '#cfc3b4', '#6d3a1d', L, .7, [(0, .9), (.3, 1), (.7, .6), (.92, .22), (1, .05)], thick=.003, tipc='#1d1816')
        p += [ball((0, .391, -.483), (.0085, .0075, .0065), B*.8, 'eye', n, 6 if L == 'hi' else 4)]
        if L == 'hi': p += pairs([tube([(.041+dx, .008, zz, .0022), (.041+dx, .003, zz-.009, .0007)], B, 'horn', 5) for zz in (-.219, .1545) for dx in (-.0085, -.003, .003, .0085)])
        return p+eye(ex, ey, ez, .0082, L, '#a8691f', (1, .25, -.95), pupil=(.3, .85), sink=.5)
    make('fox', levels, {'hi': 6500, '': 2800, 'far': 400}, D.body(), pieces, colour, weight=headmore(-.28))

# ---- the wild boar
@animal('boar')
def boar(names, levels):
    s = Sculpt(True)
    s.trunk([(.62, .62, .5, .04), (.57, .68, .43, .11), (.43, .74, .345, .17), (.22, .785, .3, .198), (0, .83, .28, .212), (-.18, .865, .285, .2), (-.32, .85, .325, .17), (-.42, .79, .39, .135)], .06)
    s.tube([(0, .62, -.36, .13, .21), (0, .595, -.48, .108, .162), (0, .55, -.585, .08, .118), (0, .5, -.68, .054, .079), (0, .458, -.77, .042, .053), (0, .437, -.835, .039, .043)], .05)
    s.blob((0, .432, -.858), (.044, .04, .014), .012).cut((.0145, .434, -.876), (.008, .011, .012), k=.004, pair=True)
    s.blob((.055, .632, -.575), (.02, .014, .035), .025, True).tube([(.06, .47, -.66, .004), (.045, .425, -.76, .004), (0, .405, -.835, .004)], .008, True, op='cut')
    s.blob((.13, .55, -.23), (.075, .2, .12), .06, True); s.tube([(.13, .5, -.24, .07, .11), (.125, .36, -.215, .048, .064), (.112, .23, -.23, .032, .039), (.11, .13, -.222, .024, .028), (.11, .07, -.225, .028, .031), (.11, .035, -.24, .026, .03)], .045, True)
    s.blob((.12, .52, .42), (.085, .18, .16), .06, True); s.tube([(.135, .45, .4, .075, .12), (.135, .33, .365, .054, .075), (.118, .24, .445, .031, .045), (.113, .2, .473, .027, .039), (.11, .12, .456, .023, .028), (.11, .065, .446, .027, .031), (.11, .035, .43, .025, .029)], .045, True)
    D = Dense(s, .0058); ez, ey = -.575, .606; ex = side(s, ey, ez, .3); B, K, G, S = (rgb(x) for x in ('#4b3a2d', '#1f1813', '#85735e', '#3b302b'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 20, 3); m = fbm(P*[1, 1, .45], 9, 4); c = mix(B, G, smooth(-.1, 1, m)*.6); c = mix(c, K, smooth(-.1, .9, n)*.45); c = mix(c, K, smooth(.55, .95, N[:, 1])*.75); c = mix(c, K, smooth(.36, .2, y+.03*n)*.95); c = mix(c, K, smooth(-.4, -.9, N[:, 1])*.5)
        h = smooth(-.42, -.5, z); c = mix(c, G*1.12, h*smooth(.5, .1, np.abs(N[:, 1]))*smooth(-.55, -.62, z)*smooth(-.76, -.68, z)*.6); c = mix(c, S, smooth(-.74, -.8, z)); c = mix(c, rgb('#6a5148'), smooth(-.855, -.862, z)*.8); return mix(c, K, smooth(.026, .015, np.linalg.norm((P-A(0, ey, ez))*[0, 1.2, .9], axis=1)))
    def pieces(L):
        p = mane([(0, .765, -.4), (0, .855, -.29), (0, .875, -.17), (0, .845, 0), (0, .8, .2), (0, .765, .34)], .028, .03, .014, K*1.2, L, rough=1.5); p += ear((.07, .725, -.475), (.118, .845, -.452), .043, (.5, -.1, -1), '#5d4a3d', '#2a201a', L, .6, thick=.007, tipc='#17110e')
        T = [rgb('#b9a887'), rgb('#e6dcc4'), rgb('#f0e9d8'), rgb('#d9cfb8')]; p += pairs([tube([(.03, .432, -.765, .009), (.05, .442, -.782, .008), (.06, .47, -.79, .006), (.058, .497, -.782, .0015)], T, 'horn', 8 if L == 'hi' else 5, 3 if L == 'hi' else 1)])
        p += [tube([(0, .6, .61, .013), (0, .54, .64, .011), (0, .43, .645, .009), (0, .37, .643, .017), (0, .3, .638, .003)], [B, B, K, K, K*.8], 'coat', 10 if L == 'hi' else 6, 2)]
        for z in (-.252, .418): p += pairs(hoof(.11, z, .031, .046, '#1c1714', L, cloven=True))
        for z in (-.19, .478): p += pairs([ball((.11+d, .055, z), (.008, .013, .008), K, 'horn', 6, 4) for d in (-.014, .014)])
        return p+eye(ex, ey, ez, .0125, L, '#2b1509', (1, .2, -.6))
    make('boar', levels, {'hi': 6500, '': 3000, 'far': 450}, D.body(), pieces, colour, weight=headmore(-.4))

# ---- the hare
@animal('hare')
def hare(names, levels):
    s = Sculpt(True)
    s.trunk([(.18, .15, .06, .04), (.14, .205, .035, .07), (.06, .238, .03, .08), (-.03, .228, .06, .068), (-.09, .215, .085, .052)], .03)
    s.blob((.058, .1, .085), (.034, .075, .085), .025, True); s.tube([(0, .165, -.075, .046, .06), (0, .215, -.105, .036, .045), (0, .245, -.115, .032, .036)], .025)
    s.tube([(0, .258, -.098, .027, .028), (0, .262, -.125, .032, .034), (0, .252, -.16, .0265, .028), (0, .242, -.187, .019, .02)], .014); s.blob((.013, .235, -.187), (.011, .01, .012), .008, True).blob((.024, .272, -.137), (.009, .006, .013), .008, True)
    s.tube([(.032, .15, -.08, .02, .03), (.028, .08, -.105, .0125, .015), (.026, .025, -.108, .0095, .011), (.026, .01, -.128, .0115, .009), (.026, .008, -.14, .009, .007)], .014, True)
    s.tube([(.066, .05, .1, .017, .022), (.068, .017, .1, .015, .014), (.068, .013, .03, .0155, .012), (.068, .011, -.03, .015, .01)], .016, True); s.blob((0, .1, .19), (.018, .028, .022), .012)
    D = Dense(s, .0024); ez, ey = -.14, .259; ex = side(s, ey, ez, .1); F, T, W, K = (rgb(x) for x in ('#8a6a47', '#b08454', '#e8dfd0', '#1c1613'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 60, 2); m = fbm(P, 22, 9); c = mix(F, T, smooth(-.5, .7, n)); c = mix(c, K*1.6, smooth(.0, 1, m+.4*N[:, 1])*.5); c = mix(c, T*1.05, smooth(-.02, -.08, z)*smooth(.24, .2, y)*.6); c = mix(c, T, smooth(.06, .02, y)*.6)
        c = mix(c, W, smooth(-.3, -.8, N[:, 1])*smooth(.0, .03, y)*smooth(-.15, -.05, z+.1*(y > .2))); c = mix(c, W, smooth(.236, .228, y)*smooth(-.15, -.17, z)*.9); q = np.linalg.norm((P-A(0, ey, ez))*[0, 1, 1], axis=1); c = mix(c, W, smooth(.022, .015, q)*.75); c = mix(c, K, smooth(.012, .0095, q))
        t = smooth(.187, .195, z)*(y > .06); c = mix(c, np.where((x**2 < .0002)[:, None], K, W), t); return mix(c, rgb('#6a4a42'), smooth(.009, .004, np.linalg.norm((P-A(0, .25, -.206))*[1, 1, .7], axis=1)))
    def pieces(L):
        p = ear((.0135, .285, -.092), (.042, .425, -.045), .0195, (1, 0, -.5), '#c9a88f', '#8d6b48', L, .75, [(0, .4), (.15, .75), (.45, 1), (.75, .8), (.92, .4), (1, .05)], bow=-.03, thick=.0025, tipc='#1a1411')
        if L == 'hi': p += pairs([tube([(.017, .24, -.197, .0004), (.045+.01*i, .238+.008*i, -.2+.012*i, .0003), (.065+.012*i, .23+.012*i, -.19+.02*i, .0001)], W, 'horn', 3) for i in range(3)])
        return p+eye(ex, ey, ez, .0098, L, '#a3661f', (1, .15, -.35), pupil=(.5, .55), sink=.5)
    make('hare', levels, {'hi': 5000, '': 2000, 'far': 300}, D.body(), pieces, colour, weight=headmore(-.08, .15, soft=.03))

# ---- the marmots
def marmotcoat(ey, ez, up=False):
    F, T, W, K, R = (rgb(x) for x in ('#7d6446', '#a98552', '#c9b592', '#241c17', '#8f5e33'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 45, 2); m = fbm(P, 18, 9); c = mix(F, T, smooth(-.6, .8, n)); c = mix(c, K*1.7, smooth(.1, 1, m)*.45)
        front = -N[:, 2] if up else -N[:, 1]; c = mix(c, mix(T, R, .45), smooth(.2, .8, front)*.7)
        hz = z-ez; c = mix(c, K*1.9, smooth(ey-.012, ey+.012, y+.3*(-hz))*smooth(.06, .02, np.abs(hz-.01))*smooth(ey-.06, ey-.03, y)*.55) if up else mix(c, K*1.8, smooth(.2, .8, N[:, 1])*smooth(.05, .0, hz)*.55)
        c = mix(c, W, smooth(-.022, -.036, hz)*smooth(ey-.05, ey-.035, y)*(1 if not up else smooth(ey+.03, ey, y)*1.)*.75); c = mix(c, K, smooth(.012, .006, np.linalg.norm((P-A(0, ey-.013, ez-.06))*[1, 1, .8], axis=1)))
        c = mix(c, T, smooth(.05, .02, y)*.3); return mix(c, K, smooth(.0105, .0075, np.linalg.norm((P-A(0, ey, ez))*[0, 1, 1], axis=1))*(np.abs(x) > .02))
    return colour
def claws(at, col, r=.0016, l=.011): return [tube([(x+d, y, z, r), (x+d, y-.001, z-l*.6, r*.8), (x+d, max(y-.005, .001), z-l, r*.2)], col, 'horn', 5) for x, y, z, w in at for d in (-w, -w/3, w/3, w)]
@animal('marmot')
def marmot(names, levels):
    s = Sculpt(True)
    s.trunk([(.215, .13, .05, .045), (.17, .19, .028, .092), (.07, .222, .02, .116), (-.03, .212, .026, .108), (-.12, .198, .05, .082)], .04); s.tube([(0, .13, -.1, .078, .072), (0, .15, -.165, .06, .056)], .035)
    s.tube([(0, .17, -.165, .044, .044), (0, .172, -.198, .046, .042), (0, .162, -.235, .034, .034), (0, .153, -.262, .025, .026)], .018); s.blob((.03, .15, -.215), (.018, .018, .024), .015, True).tube([(.022, .142, -.25, .0015), (0, .137, -.29, .0015)], .003, True, op='cut')
    s.blob((.08, .1, .11), (.035, .07, .075), .035, True); s.tube([(.068, .11, -.115, .03, .035), (.075, .055, -.12, .0185, .022), (.072, .018, -.13, .0165, .013), (.071, .01, -.155, .0175, .009)], .02, True)
    s.tube([(.085, .07, .11, .035, .05), (.09, .025, .115, .022, .022), (.088, .012, .085, .02, .012), (.087, .01, .05, .0185, .009)], .02, True); s.tube([(0, .1, .2, .022), (0, .075, .25, .029), (0, .05, .3, .027), (0, .035, .345, .008)], .03)
    D = Dense(s, .003); ez, ey = -.216, .1785; ex = side(s, ey, ez, .1); K = rgb('#1d1613')
    def pieces(L):
        p = ear((.035, .195, -.172), (.049, .214, -.168), .012, (.6, 0, -1), '#8d7355', '#5e4a35', L, .6, [(0, .9), (.4, 1), (.8, .75), (1, .35)], thick=.003)+[ball((0, .1625, -.2885), (.009, .007, .006), K, 'eye', 8, 5)]
        if L == 'hi': p += pairs(claws([(.071, .01, -.17, .012), (.087, .01, .035, .012)], K))
        return p+eye(ex, ey, ez, .0072, L, '#1a100b', (1, .3, -.4), sink=.4)
    make('marmot', levels, {'hi': 5000, '': 2000, 'far': 400}, D.body(), pieces, marmotcoat(ey, ez), weight=headmore(-.15, soft=.04))
@animal('marmot-upright')
def upright(names, levels):
    s = Sculpt(True)
    s.tube([(0, .05, .04, .085, .075), (0, .11, .025, .108, .098), (0, .2, .008, .103, .092), (0, .28, -.004, .086, .076), (0, .345, -.012, .066, .058), (0, .4, -.014, .049, .046)], .03)
    s.tube([(0, .438, .0, .04, .04), (0, .45, -.03, .046, .042), (0, .443, -.068, .034, .033), (0, .435, -.095, .025, .025)], .018); s.blob((.03, .43, -.05), (.018, .018, .024), .015, True).tube([(.022, .423, -.085, .0015), (0, .419, -.125, .0015)], .003, True, op='cut')
    s.blob((.078, .085, -.015), (.04, .072, .07), .03, True); s.tube([(.075, .03, .01, .026, .022), (.08, .013, -.03, .02, .012), (.08, .01, -.085, .018, .009)], .02, True)
    s.tube([(.062, .325, -.018, .026, .03), (.09, .262, -.035, .02, .023), (.078, .24, -.075, .0145, .015), (.048, .252, -.103, .0115, .011), (.03, .258, -.113, .012, .009)], .014, True); s.tube([(0, .06, .1, .024), (0, .035, .15, .029), (0, .028, .205, .026), (0, .022, .255, .008)], .03)
    D = Dense(s, .003); ez, ey = -.049, .4585; ex = side(s, ey, ez, .1); K = rgb('#1d1613')
    def pieces(L):
        p = ear((.035, .474, -.006), (.049, .493, -.002), .012, (.6, 0, -1), '#8d7355', '#5e4a35', L, .6, [(0, .9), (.4, 1), (.8, .75), (1, .35)], thick=.003)+[ball((0, .4445, -.1215), (.009, .007, .006), K, 'eye', 8, 5)]
        if L == 'hi': p += pairs(claws([(.08, .01, -.1, .012)], K)+[tube([(.03+d, .256, -.12, .0016), (.024+d, .248, -.129, .0004)], K, 'horn', 5) for d in (-.008, -.002, .004, .009)])
        return p+eye(ex, ey, ez, .0072, L, '#1a100b', (1, .3, -.4), sink=.4)
    make('marmot-upright', levels, {'hi': 5000, '': 2000, 'far': 400}, D.body(), pieces, marmotcoat(ey, ez, True), weight=headmore(9, .38, soft=.04))


# ---- birds
def feather(a, b, w, up, col, L, tip=None, droop=0., root=.55, curl=.12):
    """A long feather from a to b, w its half width, its face towards `up`."""
    a, b = A(*a), A(*b); ax = b-a; ln = np.linalg.norm(ax); ax = ax/ln; U = A(*up); U = unit(U-(U@ax)*ax); X = np.cross(ax, U); m = 6 if L == 'hi' else 4; t = np.linspace(0, 1, m); W = np.interp(t, [0, .25, .7, .9, 1], [root, .9, 1, .75, .15])*w
    G = np.array([[a+ax*ln*k+X*u*q-U*(q*curl*u*u+droop*ln*k*k) for u in (-1, 0, 1)] for k, q in zip(t, W)]); K = np.array([[mix(np.asarray(col, float), np.asarray(col if tip is None else tip, float), smooth(.45, .9, k))*(1 if u == 0 else .86) for u in (-1, 0, 1)] for k in t])
    if np.cross(G[1, 1]-G[0, 1], G[1, 2]-G[1, 1])@U > 0: G, K = G[:, ::-1], K[:, ::-1]
    return sheet(G, K, 'coat', .0016, K*.8)
def scallop(u, v, size):
    """0-1, 1 along the edges of feathers that lie in rows `size` apart: u back along the bird, v across."""
    r = np.floor(u/size); f = u/size-r; q = v/size*1.15+.5*(r % 2); q = q-np.floor(q)-.5; return smooth(.12, .0, np.abs(f-(1-2.2*q*q)*.95))
def toes(x, z, y, ln, r, col, L, back=.35, web=None, spread=32, turn=0.):
    """A bird's foot: three toes forward and one behind, webbed if `web` (a colour)."""
    n = 6 if L == 'hi' else 4; p = []; tip = []
    for g, l in ((-spread, .9), (0, 1), (spread, .9)):
        d = A(math.sin(math.radians(g+turn)), 0, -math.cos(math.radians(g+turn))); e = A(x, 0, z)+d*ln*l; tip.append(e); mid = (A(x, y, z)+e)/2; p.append(tube([(x, y, z, r*1.1), (*(mid*[1, 0, 1]+[0, r*1.25, 0]), r*.95), (*(e*[1, 0, 1]+[0, r*.6, 0]), r*.5)], col, 'horn', n, 2 if L == 'hi' else 1))
    if back: p.append(tube([(x, y, z, r), (x, r, z+ln*back*.6, r*.8), (x, r*.5, z+ln*back, r*.35)], col, 'horn', n))
    if web is not None:
        for a, b in ((0, 1), (1, 2)):
            o = A(x, r*1.3, z); G = np.array([[o, o, o], *[[o+(tip[a]*[1, 0, 1]+[0, r*.5, 0]-o)*k, (o+(tip[a]*[1, 0, 1]+[0, r*.4, 0]-o)*k*.93+o+(tip[b]*[1, 0, 1]+[0, r*.4, 0]-o)*k*.93)/2, o+(tip[b]*[1, 0, 1]+[0, r*.5, 0]-o)*k] for k in (.5, .97)]]); p.append(sheet(G, web, 'horn', .0015))
    return p
def leg(K, cols, L, steps=2): return tube(K, cols, 'horn', 10 if L == 'hi' else 6, steps if L == 'hi' else 1)

@animal('swan')
def swan(names, levels):
    s = Sculpt()
    s.trunk([(.33, .44, .39, .035), (.25, .475, .33, .085), (.11, .512, .25, .135), (-.04, .512, .225, .148), (-.18, .465, .235, .128), (-.265, .42, .27, .085)], .05)
    s.tube([(0, .365, -.23, .065, .085), (0, .435, -.305, .044, .05), (0, .53, -.32, .034, .037), (0, .64, -.28, .0295, .031), (0, .745, -.235, .028, .029), (0, .82, -.238, .0275, .029)], .05)
    s.tube([(0, .85, -.255, .027, .029), (0, .858, -.285, .032, .0315), (0, .846, -.32, .0245, .0245), (0, .836, -.338, .019, .0195)], .02)
    s.tube([(.088, .385, -.2, .035, .06), (.122, .392, -.09, .037, .1), (.123, .405, .06, .035, .105), (.095, .42, .2, .03, .08), (.058, .435, .31, .02, .042)], .022, True, 5)
    D = Dense(s, .0058); ez, ey = -.297, .8575; ex = side(s, ey, ez, .1); W, Y, K, O, S = (rgb(x) for x in ('#ece9e2', '#d9ccb0', '#17130f', '#d9631f', '#c3c4c6'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 14, 2); c = mix(W, W*.93, .5+.5*n); c = mix(c, Y, smooth(.62, .85, y)*.35); c = mix(c, S, smooth(-.2, -.85, N[:, 1])*smooth(.55, .5, y)*.45)
        wing = smooth(.1, .13, np.abs(x))*smooth(-.2, -.12, z)+smooth(.12, .2, z); c = mix(c, S*.93, scallop(z+.45*(y-.4), y-.15*z, .052)*np.clip(wing, 0, 1)*smooth(.52, .49, y)*.55)
        lore = smooth(0, .0035, -(z+.318)-.95*(y-.8475)*0)*smooth(-.29, -.3, z)*smooth(.81, .82, y); q = (P-A(0, .845, -.318)); d = np.hypot(q[:, 1]*1.1-(-q[:, 2])*.0, np.maximum(q[:, 2], 0)*1.0); c = mix(c, K, smooth(.024, .018, np.hypot((q[:, 1]+.35*q[:, 2])*1.15, q[:, 2]*.9))*(y > .81)); return mix(c, K, smooth(.0115, .008, np.linalg.norm((P-A(0, ey, ez))*[0, 1, 1], axis=1))*(y > .8))
    def pieces(L):
        n = 14 if L == 'hi' else 8; p = [tube([(0, .8445, -.322, .0185, .021), (0, .835, -.35, .0165, .0145), (0, .822, -.383, .0155, .0088), (0, .812, -.405, .0155, .006), (0, .8065, -.416, .009, .0035)], [O, O, O*1.05, O*1.05, O*.95], 'horn', n, 3 if L == 'hi' else 1), ball((0, .863, -.33), (.0105, .012, .013), K, 'horn', n, 6), ball((0, .8105, -.414), (.0055, .0045, .0065), K, 'horn', 6, 4)]
        p += pairs([tube([(.004, .826, -.35, .0016), (.0125, .82, -.38, .0014), (.013, .812, -.4, .001)], K, 'horn', 4)])
        for i in range(5 if L == 'hi' else 3): k = i/(4 if L == 'hi' else 2); p += pairs([feather((.105-.03*k, .425+.022*k, .13+.03*k), (.06-.045*k, .435+.018*k, .335+.035*k), .021, (.7, .8, 0), W*(.96-.05*k), L, S*1.12)])
        p += [feather((g*.02, .415, .26), (g*.042, .405-abs(g)*.004, .372-abs(g)*.012), .021, (0, 1, 0), W*.95, L, S*1.05) for g in ((-2, -1, 0, 1, 2) if L == 'hi' else (-1.3, 0, 1.3))]
        B = rgb('#26231f')
        for q in [(.062, .03)]: p += pairs([leg([(.062, .27, .03, .022), (.062, .2, .035, .013), (.062, .16, .042, .0115), (.062, .09, .036, .0088), (.062, .014, .03, .0095)], [W*.9, B*1.2, B, B, B], L)]+toes(.062, .03, .014, .115, .0062, B, L, .3, B*1.25))
        return p+eye(ex, ey, ez, .0072, L, '#15100c', (1, .1, -.4), sink=.4)
    make('swan', levels, {'hi': 6500, '': 2800, 'far': 400}, D.body(), pieces, colour, weight=headmore(9, .72, soft=.06))

@animal('mallard')
def mallard(names, levels):
    s = Sculpt()
    s.tube([(0, .142, .158, .016, .009), (0, .148, .125, .036, .022), (0, .158, .075, .059, .046), (0, .172, .01, .073, .063), (0, .19, -.045, .067, .062), (0, .21, -.08, .047, .05)], .03, n=5)
    s.tube([(0, .222, -.078, .038, .043), (0, .265, -.094, .0265, .029), (0, .3, -.094, .0245, .0265), (0, .325, -.09, .0235, .0255)], .025); s.tube([(0, .342, -.088, .0225, .0225), (0, .348, -.11, .0265, .0265), (0, .34, -.135, .0195, .0195), (0, .335, -.146, .015, .015)], .012)
    s.tube([(.05, .195, -.05, .018, .032), (.071, .186, 0, .015, .046), (.064, .17, .06, .012, .038), (.036, .158, .115, .008, .018)], .006, True, 5)
    D = Dense(s, .0028); ez, ey = -.12, .3535; ex = side(s, ey, ez, .06); H, HB, CH, FL, BK, K, W, Y, OR, SP = (rgb(x) for x in ('#0f4a36', '#16495c', '#4e2c1e', '#b3b0a8', '#6d6155', '#171412', '#ece8df', '#c9b13a', '#d9702a', '#2c4585'))
    ringY = lambda P: P[:, 1]-.4*(P[:, 2]+.09); marks = [lambda P: ringY(P)-.262, lambda P: .254-ringY(P), lambda P: -(P[:, 2]+.052+.35*(P[:, 1]-.19)+.004*fbm(P, 60, 3))]
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 90, 2); wing = smooth(.046, .056, np.abs(x)+.25*np.maximum(z-.02, 0)); a = z+.6*(y-.17); c = mix(FL, FL*.8, .5+.5*n); c = mix(c, W, smooth(0, -.7, N[:, 1])*.35); up = smooth(.3, .75, N[:, 1]); c = mix(c, BK, up*.85); c = mix(c, BK*1.08, scallop(a, y*1.4-x*0, .021)*up*.0)
        c = mix(c, mix(BK, FL, .3), wing*.85*(1-up)*smooth(-.052, -.03, z)); 
        c = mix(c, K, smooth(.105, .12, z)*smooth(-.8, .4, N[:, 1])*.9); c = mix(c, W, smooth(.138, .147, z)); c = np.where(on[2][:, None], mix(CH, CH*.75, .5+.5*n), c); h = mix(H, HB, smooth(-.2, .9, n+N[:, 1]*.4)*.6); h = mix(h, K, smooth(.75, 1, N[:, 1])*.3)
        c = np.where((~on[1])[:, None], W, c); c = np.where(on[0][:, None], h, c); return mix(c, K, smooth(.0072, .005, np.linalg.norm((P-A(0, ey, ez))*[0, 1, 1], axis=1))*(y > .32))
    def pieces(L):
        n = 12 if L == 'hi' else 8; p = [tube([(0, .3365, -.139, .0145, .0125), (0, .331, -.155, .0115, .0075), (0, .3245, -.172, .0125, .0042), (0, .3205, -.186, .0128, .003), (0, .3195, -.1935, .007, .002)], [Y*.9, Y, Y, Y, Y*.8], 'horn', n, 2 if L == 'hi' else 1), ball((0, .3205, -.192), (.003, .0022, .0035), K, 'horn', 6, 4)]
        zs = np.linspace(.046, .08, 6 if L == 'hi' else 4); hs = (-.0068, -.0052, 0, .0052, .0068); g = np.array([[(side(s, .168-.42*(z+h*1.4-.06)+h, z+h*1.4, .1)+.0005, .168-.42*(z+h*1.4-.06)+h, z+h*1.4) for h in hs] for z in zs])      # the blue in the wing, a thin pale edge above and below
        p += both(sheet(g[:, ::-1], np.array([[mix(FL, W, .5), SP*.8, SP*1.05, SP*.8, mix(FL, W, .5)]]*len(zs)), 'coat', .0008))
        p += [feather((g*.008, .148, .11), (g*.018, .1435-abs(g)*.003, .172-abs(g)*.008), .0085, (0, 1, 0), W*.95, L, W*.85) for g in ((-2, -1, 0, 1, 2) if L == 'hi' else (-1.4, 0, 1.4))]+[tube([(0, .156, .115, .004), (0, .164, .135, .0045), (0, .175, .138, .003), (0, .177, .128, .001)], K, 'coat', 6)]
        for i in range(3 if L == 'hi' else 2): p += pairs([feather((.05-.006*i, .167+.007*i, .05), (.016+.004*i, .152+.006*i, .147-.008*i), .0095, (.75, .7, 0), BK*(.8+.12*i), L, BK*.55)])
        p += pairs([leg([(.03, .13, .005, .013), (.031, .1, .01, .0065), (.031, .06, .016, .0052), (.031, .01, .01, .0055)], [FL, OR, OR, OR], L)]+toes(.031, .01, .01, .058, .0034, OR, L, .3, OR*.9))
        return p+eye(ex, ey, ez, .0045, L, '#120d0a', (1, .15, -.3), sink=.4)
    make('mallard', levels, {'hi': 5000, '': 2400, 'far': 300}, D.body(), pieces, colour, marks=marks, weight=headmore(9, .25, soft=.02))

@animal('heron')
def heron(names, levels):
    s = Sculpt()
    s.tube([(0, .52, .3, .014, .01), (0, .545, .24, .038, .03), (0, .585, .15, .07, .062), (0, .625, .05, .083, .082), (0, .665, -.04, .07, .078), (0, .7, -.09, .046, .055)], .04, n=5)
    s.tube([(0, .7, -.085, .042, .055), (0, .755, -.145, .027, .034), (0, .825, -.165, .02, .024), (0, .895, -.13, .0175, .0195), (0, .955, -.095, .0165, .0185), (0, 1.01, -.095, .018, .02)], .035, n=5); s.tube([(0, 1.045, -.09, .019, .019), (0, 1.05, -.125, .0235, .024), (0, 1.043, -.165, .017, .0175), (0, 1.037, -.19, .012, .013)], .014)
    s.tube([(.055, .685, -.05, .018, .042), (.082, .645, .02, .016, .06), (.076, .6, .12, .013, .052), (.045, .55, .22, .01, .028)], .02, True, 5)
    s.tube([(.045, .56, .06, .03), (.045, .49, .068, .0175), (.045, .43, .073, .0105)], .03, True)
    D = Dense(s, .005); ez, ey = -.143, 1.0525; ex = side(s, ey, ez, .06); G, D_, W, K, Y, LG = (rgb(x) for x in ('#8b9199', '#5e666f', '#e6e4de', '#1d1f22', '#c99a3c', '#7d7358'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 30, 2); c = mix(G, G*.85, .5+.5*n); a = z*.85-(y-.62)*.45; wing = smooth(.05, .065, np.abs(x))*smooth(-.1, -.05, z); c = mix(c, D_, scallop(a, y+.45*z, .036)*wing*.6); c = mix(c, D_*.8, smooth(.12, .2, z)*wing*.7); c = mix(c, K, smooth(.028, .016, np.hypot((y-.683)*1.5-(z+.05)*.4, (z+.05)*.55))*(np.abs(x) > .03)*(.75 if len(P) > 2500 else .3))
        c = mix(c, W, smooth(-.35, -.8, N[:, 1]+.5*N[:, 2])*smooth(.1, 0, z)*.8); neck = smooth(.72, .765, y); c = mix(c, W*.95, neck*smooth(.6, -.4, N[:, 2])); c = mix(c, mix(G, W, .35), neck*smooth(-.2, .7, N[:, 2])*.8); st = smooth(.35, .8, noise(P*[1, .35, 1], 75, 4))*smooth(.012, .005, np.abs(x))*smooth(-.4, -.8, N[:, 2])*neck*smooth(1.0, .95, y); c = mix(c, K, st*.9)
        h = smooth(1.02, 1.032, y); c = mix(c, W, h); c = mix(c, K, h*smooth(.004, 0, np.abs(y-(1.061+.12*(z+.12)))-.006)*smooth(-.158, -.15, z)*(np.abs(x) > .008)); c = mix(c, Y, h*smooth(-.152, -.158, z)*smooth(1.056, 1.05, y)*.8); return mix(c, G*.9, smooth(.52, .47, y)*(z < .13)*.7)
    def pieces(L):
        n = 10 if L == 'hi' else 6; p = [tube([(0, 1.0385, -.178, .0115, .0125), (0, 1.0335, -.215, .0085, .0095), (0, 1.0275, -.27, .005, .0062), (0, 1.0225, -.328, .0012, .0016)], [Y*.8, Y, Y*1.02, Y*.75], 'horn', n, 2 if L == 'hi' else 1)]
        p += pairs([tube([(.01, 1.062, -.105, .003), (.013, 1.05, -.055, .0028), (.012, 1.02, -.005, .0018), (.013, .995, .02, .0005)], K, 'coat', 5, 2 if L == 'hi' else 1)])
        for i in range(5 if L == 'hi' else 3): p += pairs([feather((.068-.012*i, .6+.016*i, .13), (.026-.006*i, .522+.012*i, .335-.02*i), .0175, (.8, .6, 0), D_*(.62+.13*i), L, D_*(.45+.1*i))])
        for i in range(4 if L == 'hi' else 0): p += pairs([feather((.05, .69-.01*i, .0+.03*i), (.058-.012*i, .6-.012*i, .2+.03*i), .0065, (.5, .8, 0), mix(G, W, .35), L, mix(G, W, .6))])
        p += pairs([leg([(.045, .45, .072, .0095), (.045, .36, .078, .0068), (.045, .285, .083, .0072), (.045, .272, .083, .0095), (.045, .255, .08, .0072), (.045, .14, .062, .0056), (.045, .03, .045, .006), (.045, .01, .043, .0075)], [LG*1.1, LG*1.1, LG, LG*.85, LG, LG, LG*.9, LG*.85], L)]+toes(.045, .043, .01, .085, .0044, LG*.85, L, .55))
        return p+eye(ex, ey, ez, .0062, L, '#d9a72a', (1, .1, -.35), pupil=(.5, .55), sink=.45)
    make('heron', levels, {'hi': 5000, '': 2300, 'far': 300}, D.body(), pieces, colour, weight=headmore(9, .72, soft=.06))

@animal('stork')
def stork(names, levels):
    s = Sculpt()
    s.tube([(0, .545, .28, .02, .012), (0, .57, .22, .05, .034), (0, .605, .13, .088, .076), (0, .64, .02, .1, .1), (0, .68, -.075, .083, .092), (0, .72, -.13, .053, .064)], .05, n=5)
    s.tube([(0, .73, -.12, .05, .066), (0, .79, -.17, .035, .044), (0, .855, -.18, .0275, .032), (0, .92, -.155, .026, .029), (0, .975, -.14, .0275, .029)], .045, n=5); s.tube([(0, 1.01, -.135, .028, .028), (0, 1.017, -.165, .033, .033), (0, 1.005, -.205, .0255, .0255), (0, .996, -.228, .0185, .0195)], .016)
    s.tube([(.07, .7, -.08, .022, .05), (.1, .665, .0, .02, .075), (.095, .62, .12, .016, .066), (.055, .575, .23, .012, .034)], .022, True, 5); s.tube([(.05, .58, .05, .036), (.05, .505, .055, .021), (.05, .45, .058, .012)], .035, True)
    D = Dense(s, .0055); ez, ey = -.183, 1.0175; ex = side(s, ey, ez, .06); W, K, R, KG = (rgb(x) for x in ('#ebe7dd', '#1b1a1c', '#b8341f', '#33343a'))
    marks = [lambda P: np.minimum(np.minimum(.612+.02*P[:, 2]-P[:, 1], np.abs(P[:, 0])-.05+.1*np.maximum(P[:, 2]-.1, 0)), P[:, 2]+.03)]
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 24, 2); c = mix(W, W*.92, .5+.5*n); bl = mix(K, KG, .4+.5*n); a = z*.85-(y-.62)*.45; wing = smooth(.06, .075, np.abs(x))*smooth(-.12, -.08, z); c = mix(c, W*.78, scallop(a, y+.45*z, .04)*wing*.55); bl = mix(bl, KG*1.35, scallop(a, y+.45*z, .046)*.6)
        w = on[0] & (y > .53); c = np.where(w[:, None], bl, c); c = mix(c, W*.84, smooth(-.3, -.8, N[:, 1])*.35*(~w)); return mix(c, K, smooth(.014, .0105, np.linalg.norm((P-A(0, ey, ez-.002))*[0, 1.15, .9], axis=1))*(y > .97))
    def pieces(L):
        n = 10 if L == 'hi' else 7; p = [tube([(0, .9985, -.215, .0165, .0175), (0, .988, -.265, .0125, .014), (0, .972, -.34, .0075, .0092), (0, .955, -.418, .0014, .0018)], [R*.9, R, R*1.05, R*.9], 'horn', n, 2 if L == 'hi' else 1)]
        for i in range(6 if L == 'hi' else 4): p += pairs([feather((.085-.012*i, .62+.014*i, .12), (.03-.005*i, .535+.012*i, .36-.02*i), .021, (.8, .6, 0), K*(1+.12*i), L, KG*(.8+.1*i))])
        p += [feather((g*.014, .58, .2), (g*.03, .548-abs(g)*.004, .325-abs(g)*.008), .0165, (0, 1, 0), W*.95, L, W*.85) for g in ((-2, -1, 0, 1, 2) if L == 'hi' else (-1.3, 0, 1.3))]
        for i in range(5 if L == 'hi' else 3): d = (i-(2 if L == 'hi' else 1))*(.012 if L == 'hi' else .02); p.append(feather((d, .765, -.19), (d*1.4, .65+.012*(i % 2), -.165), .0085, (0, .1, -1), W, L, W*.9, droop=-.05))
        p += pairs([leg([(.05, .47, .057, .0115), (.05, .39, .064, .0085), (.05, .305, .07, .0088), (.05, .29, .07, .0115), (.05, .27, .067, .0088), (.05, .15, .05, .0068), (.05, .03, .034, .0072), (.05, .011, .032, .0088)], [R, R, R*.95, R*.85, R, R, R*.9, R*.85], L)]+toes(.05, .032, .011, .078, .0052, R*.9, L, .4))
        return p+eye(ex, ey, ez, .0072, L, '#14100d', (1, .1, -.35), sink=.4)
    make('stork', levels, {'hi': 5000, '': 2400, 'far': 400}, D.body(), pieces, colour, marks=marks, weight=headmore(9, .75, soft=.06))


@animal('hen')
def hen(names, levels):
    s = Sculpt()
    s.trunk([(.085, .225, .165, .022), (.06, .212, .118, .046), (.02, .198, .088, .066), (-.025, .2, .082, .066), (-.058, .205, .1, .048)], .02)
    s.tube([(0, .17, -.045, .048, .05), (0, .212, -.056, .033, .037), (0, .248, -.062, .0215, .025)], .02); s.tube([(0, .272, -.062, .0155, .017), (0, .277, -.074, .0148, .0155), (0, .275, -.083, .0095, .0105)], .008)
    s.tube([(.048, .172, -.045, .016, .026), (.067, .163, -.005, .014, .037), (.058, .158, .04, .012, .03), (.034, .162, .078, .008, .014)], .005, True, 5); s.tube([(.03, .11, .012, .026), (.031, .078, .016, .0135), (.031, .064, .017, .008)], .015, True)
    D = Dense(s, .0025); ez, ey = -.0755, .2785; ex = side(s, ey, ez, .04); R, G, K, B, RED, SK = (rgb(x) for x in ('#8a3a1b', '#b5652a', '#1f1a1a', '#5a2413', '#b02420', '#c79a48'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 70, 2); c = mix(R, B, .35+.5*n); hack = smooth(.17, .215, y)*smooth(.0, -.02, z); c = mix(c, G, hack*(.65+.35*n)); wing = smooth(.05, .058, np.abs(x))*smooth(-.05, -.035, z); a = z+.3*(y-.16); c = mix(c, B*.55, scallop(a, y-.2*z, .019)*wing*.4); c = mix(c, K, smooth(.055, .08, z)*smooth(-.4, .5, N[:, 1])*.7); c = mix(c, G*.9, smooth(-.3, -.9, N[:, 1])*.5)
        h = smooth(.262, .27, y+.5*(-z-.06)); q = np.hypot(y-.273, (z+.079)*.85); c = mix(c, RED, smooth(.0165, .0125, q)*(y > .255)); return c
    def pieces(L):
        n = 10 if L == 'hi' else 6; hi = L == 'hi'; p = [tube([(0, .2755, -.082, .0058, .0062), (0, .2735, -.093, .0042, .0046), (0, .269, -.103, .0012, .0014)], [SK*.8, SK, SK*1.1], 'horn', n)]
        m = 15 if hi else 9; t = np.linspace(0, 1, m); q = np.array([[0, .2895+.004*math.sin(k*3), -.092+.044*k] for k in t]); h = np.array([.004+.0125*math.sin(math.pi*min(1, k*1.02))*(.72+.45*abs(math.sin(k*math.pi*(4.5 if hi else 4)))) for k in t])
        p.append(outward(ring(np.array([[(-.0022, a[1]-.006, a[2]), (-.0013, a[1]+b, a[2]), (.0013, a[1]+b, a[2]), (.0022, a[1]-.006, a[2])] for a, b in zip(q, h)]), True, RED, 'coat')))
        p += pairs([ball((.0065, .2585, -.083), (.0028, .0095, .006), RED, 'coat', 8, 5), ball((.0145, .2665, -.069), (.0014, .005, .004), RED*1.15, 'coat', 6, 4)])
        for i in range(5 if hi else 4): k = i/(4 if hi else 3); p += pairs([feather((.012+.012*k, .19-.01*k, .06), (.007+.03*k, .315-.055*k, .128+.012*k), .0155 if hi else .019, (1, .1, .15), K*(1+.35*k), L, K*1.5, droop=.05)])
        for i in range(4 if hi else 2): p += pairs([feather((.055-.004*i, .15+.011*i, .015), (.03-.003*i, .158+.012*i, .105-.004*i), .0095, (1, .35, 0), R*(.62+.1*i), L, B*.6)])
        p += pairs([leg([(.031, .075, .017, .0072), (.031, .05, .02, .0044), (.031, .009, .012, .0048)], [B, SK, SK*.95], L)]+toes(.031, .012, .009, .042, .0036, SK, L, .45, turn=6))
        return p+eye(ex, ey, ez, .0036, L, '#c46a1c', (1, .1, -.35), pupil=(.55, .6), sink=.4)
    make('hen', levels, {'hi': 5000, '': 1900, 'far': 300}, D.body(), pieces, colour, weight=headmore(9, .235, soft=.02))

# ---- the red deer stag
@animal('deer')
def deer(names, levels):
    s = Sculpt()
    s.trunk([(.67, 1.05, .93, .04), (.61, 1.12, .82, .12), (.44, 1.165, .72, .185), (.18, 1.14, .665, .2), (-.08, 1.15, .635, .2), (-.28, 1.18, .66, .17), (-.4, 1.13, .75, .125)], .06)
    s.tube([(0, .96, -.34, .155, .25), (0, 1.11, -.5, .132, .222), (0, 1.265, -.625, .108, .172), (0, 1.4, -.7, .08, .112)], .07).blob((0, .84, -.42), (.125, .17, .12), .08); s.tube([(0, 1.475, -.705, .052, .056), (0, 1.475, -.775, .068, .075), (0, 1.43, -.86, .05, .06), (0, 1.385, -.935, .036, .043), (0, 1.365, -.975, .034, .037), (0, 1.36, -.99, .028, .03)], .025)
    s.blob((.048, 1.487, -.795), (.022, .013, .03), .02, True).blob((.02, 1.385, -.995), (.014, .015, .013), .015, True).cut((.024, 1.39, -1.007), (.007, .009, .009), k=.004, pair=True).tube([(.036, 1.37, -.92, .003), (.025, 1.345, -.98, .003), (0, 1.342, -1.02, .003)], .006, True, op='cut')
    s.blob((.12, .93, -.31), (.065, .2, .11), .06, True); s.tube([(.125, .78, -.31, .06, .09), (.118, .62, -.285, .04, .053), (.107, .46, -.295, .0265, .032), (.105, .41, -.292, .0245, .028), (.103, .26, -.282, .016, .0205), (.103, .125, -.282, .0215, .024), (.103, .085, -.294, .0175, .0195), (.103, .045, -.308, .02, .023)], .045, True)
    s.blob((.125, .95, .43), (.08, .2, .17), .07, True); s.tube([(.135, .86, .42, .078, .14), (.135, .71, .37, .054, .085), (.118, .54, .485, .029, .042), (.108, .47, .525, .023, .036), (.104, .31, .508, .0165, .0225), (.103, .125, .484, .0215, .024), (.103, .085, .471, .0175, .0195), (.103, .045, .458, .02, .023)], .05, True)
    s.tube([(0, 1.07, .66, .03, .02), (0, .97, .705, .026, .018), (0, .9, .705, .01)], .02); s.rough = lambda P: .006*smooth(.8, 1.0, P[:, 1])*smooth(-.36, -.46, P[:, 2])*smooth(-.78, -.7, P[:, 2])*noise(P*[1.6, .5, 1], 42, 3)
    D = Dense(s, .0072); ez, ey = -.808, 1.47; ex = side(s, ey, ez, .2); C, M, U, K, BU, AN, AT = (rgb(x) for x in ('#7f4d2b', '#4f3423', '#c9b08a', '#1d1612', '#d8bb8a', '#5d4631', '#d9ccb0'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 11, 2); c = mix(C, C*1.18, .5+.5*n); c = mix(c, C*.72, smooth(.4, .9, N[:, 1])*.6); c = mix(c, M, smooth(-.36, -.5, z)*smooth(1.42, 1.33, y)*smooth(.72, .9, y)*(.8+.25*n)); c = mix(c, U, smooth(-.4, -.85, N[:, 1])*smooth(.6, .7, y)*smooth(-.35, -.25, z)*.8)
        c = mix(c, M*1.1, smooth(.6, .42, y)*.6); c = mix(c, U, smooth(-.3, -.8, N[:, 0]*np.sign(x))*smooth(.75, .6, y)*smooth(.15, .3, y)*.35); ru = smooth(.1, .5, N[:, 2])*smooth(.55, .62, z+.12*np.abs(y-.95))*smooth(.78, .84, y); c = mix(c, BU, ru*.9)
        h = smooth(1.33, 1.36, y)*smooth(-.7, -.74, z); u = -z-.775; c = mix(c, C*.62, h*smooth(.3, .8, N[:, 1])*.6); c = mix(c, U, h*(smooth(-.2, -.7, N[:, 1])*.7+smooth(.034, .02, np.linalg.norm((P-A(0, ey, ez))*[0, 1, .8], axis=1))*.55)); c = mix(c, K, smooth(.024, .015, np.linalg.norm((P-A(0, 1.386, -1.01)), axis=1))); c = mix(c, U, h*smooth(.0, -.6, N[:, 1])*smooth(-.93, -.96, z)*.7); return mix(c, K, smooth(.021, .016, np.linalg.norm((P-A(0, ey, ez))*[0, 1.15, .9], axis=1))*(y > 1.4))
    def pieces(L):
        n = 9 if L == 'hi' else 5; st = 4 if L == 'hi' else 2; p = ear((.045, 1.515, -.71), (.165, 1.605, -.665), .042, (.1, -.25, -1), '#c4ab8c', '#6b452c', L, .8, tipc='#33241a')
        def tine(*K): m = len(K); return tube(K, [mix(AN, AT, (i/(m-1))**2.2) for i in range(m)], 'horn', n, st)
        a = [tine((.034, 1.52, -.74, .021), (.062, 1.6, -.705, .021), (.15, 1.69, -.605, .0185), (.27, 1.755, -.53, .017), (.36, 1.84, -.545, .0155), (.385, 1.92, -.6, .012), (.395, 1.99, -.655, .003)),
             tine((.05, 1.565, -.72, .015), (.062, 1.575, -.81, .0125), (.085, 1.625, -.89, .0095), (.095, 1.695, -.92, .002)), tine((.1, 1.64, -.66, .013), (.135, 1.65, -.75, .011), (.17, 1.71, -.82, .008), (.18, 1.77, -.835, .002)), tine((.22, 1.732, -.557, .013), (.265, 1.75, -.65, .011), (.3, 1.81, -.725, .008), (.31, 1.875, -.74, .002)),
             tine((.34, 1.815, -.54, .0135), (.41, 1.86, -.47, .0105), (.455, 1.94, -.45, .002)), tine((.362, 1.85, -.548, .0125), (.36, 1.92, -.49, .0095), (.335, 1.985, -.47, .002))]
        p += pairs(a+[ball((.036, 1.538, -.735), (.027, .01, .027), AN*.9, 'horn', 10 if L == 'hi' else 6, 4)])
        for z in (-.322, .444): p += pairs(hoof(.103, z, .028, .052, '#241d19', L, cloven=True))
        return p+eye(ex, ey, ez, .0175, L, '#1c110b', (1, .1, -.45), sink=.5)
    def spike(a, b, r):      # three triangles to a point
        a, b = A(*a), A(*b); t = unit(b-a); u = unit(np.cross(t, [0, 0, 1])); w = np.cross(t, u); V = np.array([a+r*(u*math.cos(k)+w*math.sin(k)) for k in (0, 2.094, 4.189)]+[b]); T = np.array([(0, 1, 3), (1, 2, 3), (2, 0, 3)]); return V, T, normals(V, T), np.array([AN]*3+[AT*.9]), 'coat'
    antlers = [(p[0]-[0, 0, centre_(D)], *p[1:]) for p in pairs([spike((.04, 1.5, -.73), (.385, 1.97, -.6), .036), spike((.15, 1.65, -.64), (.18, 1.77, -.86), .026)])]
    make('deer', levels, {'hi': 6500, '': 3000, 'far': 600, 'distant': 150}, D.body(), pieces, colour, weight=headmore(-.66, 1.25, soft=.06), extra={'distant': antlers})

# ---- sheep
@animal('sheep', 'sheep-grazing', 'sheep-black', 'sheep-black-grazing')
def sheep(names, levels):
    for gz in (False, True):
        k = [n for n in names if ('graz' in n) == gz]
        if k: flock(k, levels, gz)
def flock(names, levels, gz):
    R = rot('x', -54); H = lambda P: (np.asarray(P, float)-[0, .76, -.455])@R.T+[0, .345, -.545]; back = lambda P: (P-[0, .345, -.545])@R+[0, .76, -.455]      # the head as it hangs, and back again
    s = Sculpt(); h = Sculpt()
    s.trunk([(.45, .61, .52, .045), (.41, .69, .415, .112), (.29, .735, .335, .16), (.06, .725, .305, .172), (-.16, .73, .315, .164), (-.3, .71, .365, .13)], .05); s.tube([(0, .57, -.27, .125, .165), (0, .5, -.415, .1, .125), (0, .385, -.515, .072, .085)] if gz else [(0, .57, -.27, .125, .165), (0, .655, -.38, .092, .125), (0, .725, -.455, .072, .085)], .06); s.tube([(0, .52, .46, .034, .03), (0, .42, .49, .03, .024), (0, .34, .49, .012)], .03)
    h.blob((0, .8, -.455), (.055, .045, .06), .03)
    h.tube([(0, .76, -.455, .05, .052), (0, .762, -.51, .055, .06), (0, .73, -.565, .0445, .051), (0, .7, -.607, .036, .041), (0, .683, -.632, .034, .035), (0, .678, -.643, .027, .028)], .02)
    h.blob((.036, .772, -.53), (.02, .011, .026), .018, True).blob((.016, .7, -.648), (.012, .013, .01), .01, True).cut((.018, .704, -.658), (.005, .009, .007), k=.004, pair=True).tube([(.032, .68, -.6, .0025), (.022, .665, -.633, .0025), (0, .662, -.668, .0025)], .005, True, op='cut')
    s.ops += h.ops; stand = s.ops[:]; s.ops = stand[:-len(h.ops)]
    if gz: h.turned(H, R)
    s.ops += h.ops
    s.tube([(.11, .47, -.2, .06, .08), (.102, .33, -.19, .036, .044), (.098, .24, -.2, .0235, .027), (.097, .205, -.198, .021, .024), (.096, .13, -.194, .0155, .019), (.096, .07, -.194, .02, .022), (.096, .04, -.206, .018, .021)], .04, True)
    s.tube([(.115, .48, .29, .07, .11), (.112, .36, .25, .042, .056), (.102, .26, .315, .022, .033), (.098, .22, .335, .0185, .028), (.096, .13, .322, .0155, .019), (.096, .07, .316, .02, .022), (.096, .04, .304, .018, .02)], .04, True)
    std = (lambda P: np.where((P[:, 2] < -.46)[:, None], back(P), P*[1, 1, 1]+[0, 0, 0])) if gz else (lambda P: P)
    face = lambda P: np.minimum(-(P[:, 2]+.505+.9*np.maximum(.76-P[:, 1], 0)*0+.35*(P[:, 1]-.76)+.01*np.abs(P[:, 0])/.05), P[:, 1]-.6)      # bare of wool: the face
    bare = lambda P: np.maximum(np.where(P[:, 2] < (-.46 if gz else 9), face(std(P)), -.05), .275-P[:, 1]+.012*np.sin(P[:, 2]*70))                                                                       # and the legs
    s.rough = lambda P: smooth(.003, -.009, bare(P))*(.0125*noise(P, 13, 1)+.0095*noise(P, 27, 2)+.004*noise(P, 55, 3)+.013)
    D = Dense(s, .0058); ez, ey = -.538, .757; t_ = Sculpt(); t_.ops = stand; ex = side(t_, ey, ez, .1)
    def go(n):
        bk = 'black' in n; W, W2, F, F2, K = (rgb(x) for x in (('#3b2f28', '#231c18', '#1f1916', '#332a25', '#0e0b0a') if bk else ('#d3c7ae', '#a89a7f', '#d9d0c0', '#b8a893', '#2a2320')))
        def colour(P, N, on):
            G = P; P = std(P); x, y, z = P.T; m = fbm(G, 22, 4); c = mix(W, W2, smooth(0, .9, -noise(G, 27, 2))*.22+.06*m); c = mix(c, W2*.8, smooth(.45, .3, y)*.45); c = mix(c, W*1.07, smooth(.3, .9, N[:, 1])*.5)
            f = mix(F, F2, .3+.3*m+.3*smooth(-.55, -.6, z)*0); f = mix(f, F2*.85, smooth(.2, .05, y)*.6); f = mix(f, K, smooth(.022, .013, np.linalg.norm((P-A(0, .698, -.656))*[.8, 1, 1], axis=1))*.75); f = mix(f, K, smooth(.0155, .012, np.linalg.norm((P-A(0, ey, ez))*[0, 1.15, .85], axis=1))*(y > .7)); return np.where(on[0][:, None], f, c)
        def pieces(L):
            p = ear((.044, .785, -.462), (.165, .755, -.435), .031, (0, -.35, -1), '#c79f90' if not bk else '#3b2c28', '#cfc4b2' if not bk else '#1f1916', L, .8, thick=.004)
            ne = len(p)//2
            for z in (-.22, .29): p += pairs(hoof(.096, z, .0245, .042, '#2d2622', L, toe=.005, cloven=True))
            e = eye(ex, ey, ez, .0118, L, '#7a5a22' if not bk else '#4a3515', (1, .1, -.4), pupil=(.8, .35), sink=.5)
            return p[2*ne:]+[moved(x, H) for x in p[:2*ne]+e] if gz else p+e
        make(n, levels, {'hi': 6500, '': 2800, 'far': 450}, D.body(), pieces, colour, marks=[bare], surfaces=lambda P, N, on: np.where(on[0], 'coat', 'wool'), weight=headmore(-.44))
    for n in names: go(n)

# ---- the sheepdog
@animal('dog')
def dog(names, levels):
    s = Sculpt(True)
    s.trunk([(.27, .465, .375, .04), (.215, .505, .315, .082), (.07, .505, .26, .098), (-.09, .515, .215, .106), (-.19, .51, .225, .094), (-.255, .47, .28, .068)], .04)
    s.tube([(0, .39, -.19, .08, .115), (0, .455, -.262, .07, .095), (0, .52, -.312, .064, .076)], .045); s.blob((0, .37, -.24), (.078, .115, .066), .045).blob((0, .47, -.285), (.082, .075, .07), .04)
    s.tube([(0, .568, -.31, .046, .046), (0, .572, -.352, .056, .053), (0, .558, -.395, .039, .042), (0, .538, -.435, .0265, .03), (0, .53, -.47, .0225, .0255), (0, .529, -.48, .018, .02)], .02); s.blob((.036, .545, -.36), (.026, .026, .03), .02, True).blob((.025, .59, -.386), (.014, .008, .016), .014, True).tube([(.032, .525, -.415, .0025), (.02, .51, -.452, .0025), (0, .506, -.49, .0025)], .005, True, op='cut')
    s.blob((.065, .39, -.15), (.04, .1, .065), .035, True); s.tube([(.07, .32, -.165, .034, .05), (.067, .22, -.145, .0225, .03), (.065, .12, -.162, .017, .02), (.064, .055, -.156, .0155, .0175), (.064, .02, -.172, .0225, .0205), (.064, .012, -.198, .0205, .014)], .03, True)
    s.blob((.068, .39, .175), (.045, .095, .08), .04, True); s.tube([(.073, .34, .16, .045, .07), (.074, .25, .125, .03, .044), (.067, .165, .205, .0175, .027), (.065, .13, .232, .0155, .0235), (.064, .065, .218, .0145, .0175), (.064, .02, .208, .0215, .02), (.064, .012, .182, .0195, .014)], .032, True)
    s.tube([(0, .46, .25, .026), (0, .395, .325, .042, .05), (0, .305, .4, .05, .068), (0, .245, .47, .047, .064), (0, .24, .535, .03, .036), (0, .255, .575, .006)], .03); fur = lambda P: smooth(.1, .22, P[:, 1])*smooth(-.36, -.3, P[:, 2]); tuft = lambda P: np.maximum(smooth(-.17, -.23, P[:, 2])*smooth(.27, .33, P[:, 1]), np.maximum(smooth(.29, .36, P[:, 2]), smooth(.17, .22, P[:, 2])*smooth(.2, .25, P[:, 1])*smooth(.44, .38, P[:, 1]))); s.rough = lambda P: fur(P)*(.0045*noise(P*[1.5, 1, .45], 48, 3)+tuft(P)*(.0085*noise(P*[1.4, .55, 1], 34, 8)+.002))
    D = Dense(s, .0038); ez, ey = -.392, .5745; ex = side(s, ey, ez, .1); B, B2, W, W2, TN, PK = (rgb(x) for x in ('#1a1819', '#37302d', '#e6e1d8', '#bdb4a7', '#8a5a34', '#6a4a48'))
    LOCKS = [((.0, .335, -.262), (0, .275, -.232), .03), ((.03, .345, -.262), (.03, .282, -.24), .026),
             ((0, .275, .4), (0, .2, .45), .034), ((0, .23, .45), (0, .172, .515), .032)]      # a, b, half-width: broad, lying along the coat
    def white(P):
        x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]; k = smooth(-.33, -.27, z); j = k*(.017*noise(P, 14, 4)+.013*noise(P*[1, .6, 1], 38, 5)+.007*noise(P, 90, 6))+(1-k)*.0035*noise(P, 60, 9); f = [np.minimum(.036-np.abs(z+.245+.6*(y-.42)), .535-y), np.minimum(np.minimum(-.2-z, .395-y+1.15*np.maximum(-z-.235, 0)), .53-y), np.minimum(.013+.1*np.maximum(-z-.4, 0)-x, np.minimum(-.33-z, y-.5)), np.minimum(-.432-z-.35*np.maximum(y-.54, 0), y-.4), np.minimum(.235-y, -.02-z), np.minimum(.12-y, z), z-.475, np.minimum(.29-y, np.minimum(.055-x, .2-z))]
        return np.max(f, 0)+j
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 30, 2); w = mix(W, W2, .3+.35*n); w = mix(w, W2*.85, smooth(.1, .0, y)*.6); b = mix(B, B2, smooth(-.2, .9, n)*.75); q = white(P); ax = np.abs(x); cheek = smooth(.034, .02, np.linalg.norm((P-A(0, .528, -.385))*[0, 1, .7], axis=1))*(ax > .018); brow = smooth(.011, .006, np.hypot(ax-.021, z+.4))*(y > .575); lg = smooth(.03, .008, np.abs(q+.012))*smooth(.29, .24, y)*smooth(.06, .1, y)
        b = mix(b, TN*1.05, np.clip(cheek*.95+brow*.9+lg*.8, 0, 1)); wd = np.where(z < -.33, .005, .014); c = mix(b, w, smooth(-1, 1, q/wd)); return mix(c, B*.7, smooth(.0125, .0095, np.linalg.norm((P-A(0, ey, ez))*[0, 1.1, .9], axis=1))*(y > .5))
    def pieces(L):
        n = 10 if L == 'hi' else 6; p = [ball((0, .5385, -.4925), (.0125, .0105, .0095), B*.8, 'eye', n, 6 if L == 'hi' else 4)]
        q = ear((.034, .606, -.318), (.092, .652, -.338), .031, (.35, -.1, -1), '#4a3a36', '#1f1b1b', L, .55, [(0, .95), (.3, 1), (.7, .62), (.92, .3), (1, .1)], thick=.004); t = lambda V: V-np.stack([V[:, 0]*0, 1.1*np.maximum(V[:, 1]-.632, 0)*2, .8*np.maximum(V[:, 1]-.632, 0)*1.6], 1); p += [moved(k, t) for k in q]       # the tips fold over
        for a, b, w in LOCKS:
            a, b = A(*a), A(*b); m = (a+b)/2+A(0, .006, 0); col = np.array([W, W*.97, W*.93] if white(a[None])[0] > 0 else [B, B2, B2*1.1]); t = tube([(*a, w*.8, w*.6), (*m, w*.8, w*.5), (*b, w*.14, w*.1)], col, 'coat', 6 if L == 'hi' else 4); p += [t]+([mirror(t)] if a[0] > .001 else [])      # feathering
        return p+eye(ex, ey, ez, .0112, L, '#8a4a1e', (1, .2, -.95), pupil=(.5, .55), sink=.42, glint=True)
    make('dog', levels, {'hi': 7000, '': 3000, 'far': 500}, D.body(), pieces, colour, marks=[white], fine=(.01, {'hi': .024, '': .042}), weight=headmore(-.29, soft=.05))


# the gull, on the wing: all in `flutter`, 1,500 and 300 triangles exactly (MapLifeTests holds what moves to its count)
@animal('gull')
def gull(names, levels):
    s = Sculpt()
    s.tube([(0, .112, .44, .035, .018), (0, .113, .34, .085, .05), (0, .108, .17, .128, .088), (0, .106, -.03, .137, .1), (0, .114, -.2, .112, .092), (0, .13, -.33, .075, .073), (0, .143, -.41, .064, .064), (0, .148, -.46, .066, .064), (0, .142, -.515, .046, .046), (0, .137, -.545, .03, .032)], .04, n=5)
    D = Dense(s, .009); G, G2, W, K, Y = (rgb(x) for x in ('#8f979f', '#7d858d', '#e8e6e1', '#1a1a1c', '#dba32a'))
    def colour(P, N, on):
        x, y, z = P.T; n = fbm(P, 9, 2); c = mix(W, W*.86, smooth(0, -.8, N[:, 1])*.7); return mix(c, G*(1+.06*n)[:, None], smooth(.45, .75, N[:, 1])*smooth(-.25, -.17, z)*smooth(.34, .27, z))
    X = [.05, .22, .42, .6, .78, .96, 1.12, 1.25]; LE = [-.22, -.24, -.3, -.345, -.29, -.2, -.1, -.0]; TE = [.17, .165, .14, .11, .1, .11, .135, .16]; YY = [.165, .195, .215, .222, .218, .208, .196, .186]
    def pieces(L):
        R, C = [], []
        for i, (x, a, b, y) in enumerate(zip(X, LE, TE, YY)):
            t = .034-.0032*i; ch = b-a; R.append([(x, y+h*t-.03*u*u+(.0 if i else -.02), a+ch*u) for u, h in ((0, 0), (.09, .75), (.32, 1), (.7, .55), (1, .02), (.62, -.12), (.3, -.3), (.08, -.5))]); tp = smooth(1.02, 1.22, x); g = mix(G, G2, i/7); C.append([W, mix(g, W, .25), g, g*.97, W, W*.88, W*.9, W*.95] if tp < .5 else [K, K, K*1.3, K*1.2, K*1.5, W*.55, W*.6, K*1.5])
        p = both(outward2(ring(np.array(R), True, np.array(C).reshape(-1, 3), 'flutter')))
        for i in range(7): k = i/6; a = A(.74+.5*k, .212-.026*k, .03+.03*k); b = A(.8+.65*k, .196-.032*k, .2+.13*math.sin(k*2.6)-.02*k); tip = K if k > .3 else W; p += [(*q[:4], 'flutter') for q in both(feather(a, b, .052, (0, 1, 0), mix(G2, K, smooth(.3, .75, k)), '', W*.95 if i == 5 else tip))]
        for g in (-1, -.5, 0, .5, 1): p.append((*feather((g*.045, .108, .3), (g*.2, .098, .655-.05*g*g), .062, (0, 1, 0), W*.97, '', W*.9)[:4], 'flutter'))
        p.append(tube([(0, .138, -.53, .024, .025), (0, .132, -.575, .0175, .021), (0, .127, -.615, .0145, .021), (0, .112, -.655, .004, .006)], [Y, Y, mix(Y, rgb('#b8341f'), .25), Y*.95], 'flutter', 6)); e = side(s, .158, -.475, .15); p += both(ball((e-.003, .158, -.475), .0095, rgb('#1c1712'), 'flutter', 5, 4)); return p
    o = None
    for b in range(1500, 1530):
        o = write('gull', '', b, D.body(), pieces(''), colour, mat='flutter', weight=headmore(-.35, k=.6))
        if sum(1 for l in open(OUT+'/gull.obj') if l[0] == 'f') == 1500: break
    lighter('gull', 'far', 300, o, mat='flutter', exact=True)
def outward2(p):
    V, F, N, C, m = p; f = np.cross(V[F[:, 1]]-V[F[:, 0]], V[F[:, 2]]-V[F[:, 0]]); u = V[F].mean(1)[:, 1]-np.interp(V[F].mean(1)[:, 0], [0, 1.3], [.19, .19]); return p if (f[:, 1]*u).sum() > 0 else (V, F[:, ::-1], -N, C, m)

# ---- adapted models: the source's own shape, coloured, eyed and levelled as the sculpts are
def islands(P, T):
    par = np.arange(len(P))
    while True:
        m = par[T].min(1); q = par.copy(); np.minimum.at(q, T.ravel(), np.repeat(m, 3)); q = q[q]
        if (q == par).all(): break
        par = q
    r = par[T[:, 0]]; out = []
    for u in np.unique(r): t = T[r == u]; k = np.unique(t); m = np.zeros(len(P), int); m[k] = np.arange(len(k)); out.append((k, m[t]))
    return sorted(out, key=lambda x: -len(x[1]))
class Adapted:
    def __init__(s, name, blur=0):
        P, T, C, s.credit = source(name); isl = islands(P, T); s.parts = [(P[k], t, C[k]) for k, t in isl if len(t) > 20]; s.P, s.T, s.C = s.parts[0]; s.N = normals(s.P, s.T); s.skin = Skin(s.P, s.T); s.credit = [c+' Recoloured, its eyes and levels made, by Tools/models/gen/animals.py.' for c in s.credit]
        B = s.C.copy()
        for _ in range(blur): A_ = np.zeros_like(B); n = np.zeros(len(B)); [(np.add.at(A_, s.T[:, i], B[s.T[:, j]]), np.add.at(n, s.T[:, i], 1)) for i in range(3) for j in range(3) if i != j]; B = .5*B+.5*A_/np.maximum(n, 1)[:, None]
        s.B = B; s._k = {}
    def base(s, P): return s.skin.at(P)(s.C)
    def soft(s, P): return s.skin.at(P)(s.B)
    def body(s): return s.P, s.T, lambda P, N: N if len(P) > 3500 else unit(s.skin.at(P)(s.N)+.35*N)
    def hit(s, o, d): r = s.skin.b.ray_cast(Vector(o), Vector(d)); return np.array(r[0]) if r[0] is not None else None
    def side(s, y, z, x=1): h = s.hit((x, y, z), (-x, 0, 0)); return abs(h[0])
    def piece(s, i, n, col, mat='horn'):
        P, T, C = s.parts[i]; Q, F = decimate(P, T, n); k = Skin(P, T).at(Q); N = unit(k(normals(P, T))+.3*normals(Q, F)); return Q, F, N, col(Q, k(C)), mat
class Bent:
    """An adapted animal's own grazing mesh, each point matched to its place on the standing one (`joints`, from the body out: pivot
    and degrees), so the standing animal's colours, markings and pieces are laid on it."""
    def __init__(s, h, name, joints, hang=None):
        g = Adapted(name); s.h = h; s.J = [(np.array(p, float), d) for p, d in joints]; tail = lambda P: P[P[:, 2] > P[:, 2].max()-.03].mean(0)
        P = g.P+[0, 0, h.P[:, 2].max()-g.P[:, 2].max()]; best = np.full(len(P), 9.); t = np.zeros(len(P))
        for k in np.linspace(0, len(s.J), 10*len(s.J)+1):
            q = s.turn(P, np.full(len(P), k), True); d = np.linalg.norm(q-h.skin.at(q).c, axis=1)+.002*k; b = d < best; best[b] = d[b]; t[b] = k
        n = np.zeros(len(P)); [np.add.at(n, g.T[:, i], 2) for i in range(3)]
        for _ in range(12):
            a = np.zeros(len(P))
            for i in range(3): np.add.at(a, g.T[:, i], t[g.T[:, (i+1) % 3]]+t[g.T[:, (i+2) % 3]])
            t = a/np.maximum(n, 1)
        Q = h.skin.at(s.turn(P, t, True)).c
        if hang: k, q = hang(P); Q[k] = q      # a beard hangs its own way: all one place of the standing one's
        print('  matched', name, 'mean miss %.3f' % best.mean(), flush=True); s.P, s.T, s.t, s.Q, s.N, s.g = P, g.T, t, Q, g.N, g; s.skin = Skin(P, g.T); s.place = Skin(Q, g.T); s.SN = h.skin.at(Q)(h.N)
    def turn(s, P, t, inv=False):
        Q = P; J = list(enumerate(s.J)); J = J if inv else J[::-1]
        for i, (p, d) in J:
            g = np.radians(d)*np.clip(t-i, 0, 1)*(-1 if inv else 1); c, n = np.cos(g), np.sin(g); q = Q-p; y, z = q[:, 1], q[:, 2]; Q = np.stack([q[:, 0], y*c-z*n, y*n+z*c], 1)+p
        return Q
    def stand(s, P): return s.skin.at(P)(s.Q)
    def laid(s, V):
        k = s.place.at(V); c, t, G = k.c, k(s.t[:, None])[:, 0], k(s.P); return G+s.turn(V, t)-s.turn(c, t)
    def make(s, n, levels, budgets, pieces, colour, marks=(), weight=None, credit=None):
        k = {}
        def st(P):
            if k.get('p') is not P: k['p'], k['q'] = P, s.stand(P)
            return k['q']
        make(n, levels, budgets, (s.P, s.T, lambda P, N: N if len(P) > 3500 else unit(s.skin.at(P)(s.N)+.35*N)), lambda L: [moved(p, s.laid) for p in pieces(L)], lambda P, N, on: colour(st(P), s.skin.at(P)(s.SN), on), marks=[lambda P, f=f: f(st(P)) for f in marks], weight=lambda P: weight(st(P)), credit=credit)
def lum(C): return C @ np.array([.3, .59, .11])

# the horse: a chestnut-bay with a blaze and four white socks
@animal('horse', 'horse-grazing')
def horse(names, levels):
    h = Adapted('horse.hi', 2); ez, ey = -.945, 1.905; K, W, H = (rgb(x) for x in ('#1b1412', '#e9e3d8', '#8a6a4a')); dz = 0
    pale = lambda P: np.where((P[:, 1] < .5) | (P[:, 2] < -.8), np.min(h.soft(P), 1)-.43, -.3)
    def colour(P, N, on):
        x, y, z = P.T; c = h.base(P); b = np.stack([np.clip(c[:, 0], .2, .52), np.clip(c[:, 1], .09, .27), np.clip(c[:, 2], .05, .17)], 1); n = fbm(P, 7, 2); b = b*(1+.1*n)[:, None]; muz = smooth(1.76, 1.68, y)*smooth(-.95, -1.0, z); b = mix(b, rgb('#4a3630'), muz*.75)
        dark = smooth(.75, .5, y)*.55*smooth(.12, .2, y); b = mix(b, K*1.4, dark); w = mix(W, W*[1, .9, .84], muz); c = np.where(on[0][:, None], w, b); c = mix(c, H*(1+.15*n)[:, None], smooth(.085, .06, y)); tail = smooth(1.03, 1.07, z)*smooth(1.4, 1.35, y)*(y > .4); c = mix(c, K, tail)
        cr = smooth(.03, .015, np.abs(x))*smooth(.2, .6, N[:, 1])*smooth(-.35, -.42, z)*smooth(-.93, -.88, z)*(y > 1.4); c = mix(c, K, cr); return mix(c, K, smooth(.03, .018, np.linalg.norm((P-A(0, ey, ez))*[0, 1.2, .9], axis=1))*(y > 1.8)*.9)
    top = [h.hit((0, 3, z), (0, -1, 0)) for z in np.linspace(-.24, -.86, 25)]
    def pieces(L):
        hi = L == 'hi'; m, k = (42, 8) if hi else (22, 7); Q = spline(np.array(top), 6); Q = Q[np.linspace(0, len(Q)-1, m).astype(int)]; G, D = [], []
        for i, q in enumerate(Q):
            t = i/(m-1); ln = (.17+.05*math.sin(t*9)+(.025*math.sin(i*2.6)+.02*math.sin(i*4.3)))*min(1, .35+3*t, .6+3*(1-t)); row = []
            for j in range(k):
                u = j/(k-1); y = q[1]+.012-ln*u*.9; z = q[2]-ln*u*.18; e = h.hit((.6, min(y, q[1]-.015), z), (-1, 0, 0)); xs = abs(e[0]) if e is not None else 0; row.append((-.012 if j == 0 else xs+.017+.005*math.sin(i*1.9+u*2), y if j else q[1]+.004, z))
            G.append(row); D.append([K*(1+.5*abs(math.sin(i*1.7))*u) for u in np.linspace(0, 1, k)])
        G = np.array(G); f = np.cross(G[1, 1]-G[0, 1], G[1, 2]-G[1, 1]); D = np.array(D)
        if f[0] > 0: G, D = G[:, ::-1], D[:, ::-1]
        p = [sheet(G, D, 'coat', .008)]
        p += [tube([(dx, h.hit((0, 3, z), (0, -1, 0))[1]+.004, z, w, d) for dx, z, w, d in ((0, -.845, .018, .009), (.004, -.885, .026, .011), (.008, -.93, .021, .009), (.004, -.975, .004, .003))], K*1.2, 'coat', 8 if hi else 5, 2)]                      # the forelock
        z0 = 1.12; p += [tube([(0, 1.37, z0-.03, .022), (0, 1.24, z0+.025, .038), (0, 1.02, z0+.045, .05), (0, .82, z0+.04, .054), (.004, .66, z0+.03, .042), (.008, .55, z0+.02, .018), (.01, .5, z0+.015, .004)], [K, K*1.2, K*1.3, K*1.1, K*1.2, K, K], 'coat', 14 if hi else 7, 3 if hi else 1)]
        return p+eye(h.side(ey, ez), ey, ez, .0215, L, '#1d110b', (1, .1, -.35), sink=.62)
    B = {'hi': 6500, '': 3000, 'far': 450, 'distant': 150}; k = dict(marks=[pale], weight=headmore(-.75, 1.5, .8), credit=h.credit)
    for n in names:
        if 'graz' in n: Bent(h, 'horse-grazing.hi', [((0, 1.226, -.34), -100), ((0, 1.708, -.604), -22), ((0, 1.97, -.797), 62)]).make(n, levels, B, pieces, colour, **k)
        else: make(n, levels, B, h.body(), pieces, colour, **k)

# the cows: one shape, four coats
@animal('cow-friesian', 'cow-friesian-grazing', 'cow-chestnut-and-white', 'cow-chestnut-and-white-grazing', 'cow-black', 'cow-black-grazing', 'cow-jersey', 'cow-jersey-grazing')
def cow(names, levels):
    h = Adapted('cow-friesian.hi', 3); E = [p for p in h.parts[1:] if len(p[1]) < 100]; hn = [i for i, p in enumerate(h.parts) if 100 < len(p[1]) < 400]; g = pose(((0, 1.02, -.48), -76, (0, .9, -.36), (0, 1.1, -.72)), ((.06, 1.1, -.72), -22, (0, 1.0, -.6), (.06, 1.1, -.86)), ((.1, 1.1, -.86), 46, (.05, 1.1, -.78), (.12, 1.05, -.95)))
    v = lum(h.B)-.42; e = np.vstack([h.T[:, [0, 1]], h.T[:, [1, 2]], h.T[:, [2, 0]]]); a, b = v[e[:, 0]], v[e[:, 1]]; k = a*b < 0; t = (a/np.where(k, a-b, 1))[k][:, None]; edge = h.P[e[k, 0]]*(1-t)+h.P[e[k, 1]]*t      # the patches' borders, and how far each point is from them (metres, the white positive)
    far = np.concatenate([np.linalg.norm(q[:, None]-edge[None], axis=2).min(1) for q in np.array_split(h.P, 40)])*np.sign(v)
    for _ in range(4): m_ = np.zeros(len(v)); c_ = m_.copy(); [(np.add.at(m_, e[:, i], far[e[:, 1-i]]), np.add.at(c_, e[:, i], 1)) for i in (0, 1)]; far = .4*far+.6*m_/np.maximum(c_, 1)
    patch = lambda P: h.skin.at(P)(far[:, None])[:, 0]+.024*noise(P, 6, 5)+.017*noise(P, 15, 6)+.007*noise(P, 42, 7)
    def go(n):
        kind = n.replace('-grazing', ''); pied = kind in ('cow-friesian', 'cow-chestnut-and-white'); D, D2, W, M = (rgb(x) for x in {'cow-friesian': ('#1c1918', '#2b2421', '#ddd6c8', '#c79a8c'), 'cow-chestnut-and-white': ('#6b3019', '#8a4524', '#e2d8c6', '#cfa38f'), 'cow-black': ('#1b1716', '#33251d', '#33251d', '#2a2525'), 'cow-jersey': ('#8f5f36', '#b3834f', '#d8bd95', '#26201f')}[kind]); HO = rgb('#3a322c')
        def colour(P, N, on):
            x, y, z = P.T; b = h.base(P); m = fbm(P, 9, 2); d = mix(D, D2, .4+.5*m); pink = smooth(.05, .12, b[:, 0]-b[:, 2])*smooth(.35, .5, lum(b))
            if pied: c = mix(d, mix(W, W*[.93, .88, .8], .4+.4*m), smooth(-.012, .012, patch(P)))
            elif kind == 'cow-jersey': c = mix(d, D*.55, smooth(-.35, -.75, z)*.6); c = mix(c, D*.6, smooth(.5, .25, y)*.5); c = mix(c, W, smooth(-.3, -.85, N[:, 1])*smooth(.45, .6, y)*.7); c = mix(c, W*1.05, smooth(-1.05, -1.12, z)*smooth(.86, .8, y)*.9)
            else: c = d
            nose = smooth(-1.12, -1.17, z)*smooth(.84, .78, y) if not pied else pink*smooth(-1.05, -1.12, z); c = mix(c, M, nose); ud = smooth(.62, .57, y)*smooth(.4, .43, y)*smooth(.27, .33, z)*smooth(.68, .62, z)*smooth(.17, .14, np.abs(x)); c = mix(c, rgb('#c9a08e') if kind != 'cow-black' else rgb('#6a514a'), ud*.9)
            lum0 = np.clip(lum(b)/np.where(lum(b) > .42, .72, .2), .7, 1.15); c = c*(.75+.25*lum0)[:, None]; c = mix(c, c*[.75, .66, .55], smooth(.35, .08, y)*.5); c = mix(c, HO, smooth(.085, .065, y))
            for q in E: e = q[0].mean(0); c = mix(c, D*.45, smooth(.05, .03, np.linalg.norm((P-e)*[1, 1.25, 1], axis=1))*.9)
            return c
        def horn(Q, C):
            r = np.linalg.norm(Q-A(.12, 1.18, -.9), axis=1); return mix(rgb('#cfc3a8'), rgb('#3a332c'), smooth(.24, .33, r)) if kind != 'cow-jersey' else mix(rgb('#c9b793'), rgb('#2c2622'), smooth(.2, .32, r))
        def pieces(L):
            p = [h.piece(i, 190 if L == 'hi' else 60, horn) for i in hn]
            for q in E: e = q[0].mean(0); r = .021; nr = h.skin.b.find_nearest(Vector(e)); a = unit(np.array(nr[1])); s0 = 1 if a@(e-A(.17, 1.0, -.9)) > 0 else -1; V, T, N, C, m = ball(e, (np.ptp(q[0], 0)/2+.0015), rgb('#1a100c'), 'eye', 14 if L == 'hi' else 8, 8 if L == 'hi' else 5); p.append((V, T, N, C, m))
            return p
        make(n, levels, {'hi': 7500, '': 3000, 'far': 600}, h.body(), pieces, colour, marks=[patch] if pied else [], fine=(.015, {'hi': .035, '': .075}) if pied else None, weight=headmore(-.68, .5, .6), pose=G if 'graz' in n else None, credit=h.credit)
    G = eased(g, h.P, h.T, lambda P: smooth(-.2, -.4, P[:, 2])*smooth(-.95, -.8, P[:, 2])*smooth(1.12, .95, P[:, 1])*smooth(.5, .62, P[:, 1])) if any('graz' in n for n in names) else None
    for n in names: go(n)

@animal('goat', 'goat-grazing')
def goat(names, levels):
    h = Adapted('goat.hi', 1); ez, ey = -.512, .787
    def colour(P, N, on):
        x, y, z = P.T; b = h.base(P); m = fbm(P, 14, 2); c = b*[.96, .925, .86]*(1+.05*m)[:, None]; c = mix(c, rgb('#b39f80'), smooth(.35, .8, m)*.3); c = mix(c, rgb('#9d8a6e'), smooth(.25, .06, y)*.45); c = mix(c, rgb('#3a322b'), smooth(.05, .035, y)); return mix(c, rgb('#4a3830'), smooth(.0225, .0135, np.linalg.norm((P-A(0, ey, ez))*[0, 1.35, .9], axis=1))*(y > .7))
    def horn(Q, C): return C*(.85+.25*np.sin(np.linalg.norm(Q-A(0, .83, -.49), axis=1)*330))[:, None]
    def pieces(L): return [h.piece(i, 404 if L == 'hi' else 110, horn) for i in (1, 2)]+eye(h.side(ey, ez), ey, ez, .0135, L, '#a87a2e', (1, .1, -.35), pupil=(.8, .33), sink=.55)
    B = {'hi': 6500, '': 2800, 'far': 450, 'distant': 150}; k = dict(weight=headmore(-.3, .55, .8, .05), credit=h.credit)
    for n in names:
        if 'graz' in n: Bent(h, 'goat-grazing.hi', [((0, .46, -.175), -74), ((0, .626, -.288), -20), ((0, .754, -.376), 40)], lambda P: ((P[:, 1] < .27) & (P[:, 2] < -.3) & (P[:, 2] > -.52), (0, .62, -.47))).make(n, levels, B, pieces, colour, **k)
        else: make(n, levels, B, h.body(), pieces, colour, **k)

@animal('pig')
def pig(names, levels):
    h = Adapted('pig.hi'); ez, ey = -.664, .61; S, S2, P_, M = (rgb(x) for x in ('#443a37', '#2c2625', '#7a5f58', '#7a6650'))
    def colour(P, N, on):
        x, y, z = P.T; m = fbm(P, 12, 2); c = mix(S, S2, .4+.55*m); c = mix(c, S2, smooth(.4, .9, N[:, 1])*.5); c = mix(c, P_, smooth(-.3, -.9, N[:, 1])*.45); c = mix(c, P_, smooth(-.78, -.86, z)*.8); c = mix(c, M, smooth(.3, .05, y+.08*m)*.55); c = mix(c, rgb('#2a2320'), smooth(.055, .035, y)); return mix(c, S2*.6, smooth(.022, .013, np.linalg.norm((P-A(0, ey, ez))*[0, 1.2, .9], axis=1))*(y > .5))
    make('pig', levels, {'hi': 6500, '': 2800, 'far': 450, 'distant': 150}, h.body(), lambda L: eye(h.side(ey, ez), ey, ez, .0125, L, '#24140c', (1, .15, -.5), sink=.5), colour, weight=headmore(-.5, k=.8), credit=h.credit)
@animal('piglet')
def piglet(names, levels):
    h = Adapted('piglet.hi'); ez, ey = -.196, .2755
    def colour(P, N, on):
        x, y, z = P.T; m = fbm(P, 24, 2); c = h.base(P)*[.93, .9, .87]*(1+.05*m)[:, None]; c = mix(c, rgb('#8d7459'), smooth(.1, .01, y+.03*m)*.5); c = mix(c, rgb('#b08d6d'), smooth(.45, .9, m)*.3); return mix(c, rgb('#5a3b34'), smooth(.0105, .0065, np.linalg.norm((P-A(0, ey, ez))*[0, 1.2, .9], axis=1))*(y > .2))
    make('piglet', levels, {'hi': 5000, '': 2200, 'far': 400}, h.body(), lambda L: eye(h.side(ey, ez), ey, ez, .0062, L, '#2a1a14', (1, .1, -.5), sink=.45), colour, weight=headmore(-.12, k=.8, soft=.04), credit=h.credit)
@animal('ibex')
def ibex(names, levels):
    h = Adapted('ibex.hi'); ez, ey = -.66, 1.183; C, D, W, K = (rgb(x) for x in ('#7d684f', '#4a3828', '#c2ae90', '#1f1814'))
    def colour(P, N, on):
        x, y, z = P.T; m = fbm(P, 12, 2); c = mix(C, C*.8, .4+.5*m); c = mix(c, D, smooth(.5, .95, N[:, 1])*smooth(-.4, -.25, z)*.55); c = mix(c, D, smooth(-.05, -.35, N[:, 1])*smooth(-.75, -.45, N[:, 1])*smooth(.5, .6, y)*smooth(-.35, -.25, z)*.8); c = mix(c, W, smooth(-.6, -.92, N[:, 1])*smooth(.45, .55, y)*smooth(-.35, -.25, z)*.9)
        c = mix(c, D*.8, smooth(.5, .35, y)*.8); c = mix(c, W*.9, smooth(.05, .5, N[:, 2])*smooth(.42, .3, y)*smooth(.06, .1, y)*.5); c = mix(c, K, smooth(.055, .04, y)); c = mix(c, W*.85, smooth(-.76, -.8, z)*smooth(1.14, 1.09, y)*(y > .95)*.6); c = mix(c, K, smooth(.022, .012, np.linalg.norm(P-A(0, 1.075, -.835), axis=1))*.8)
        return mix(c, K, smooth(.026, .017, np.linalg.norm((P-A(0, ey, ez))*[0, 1.25, .9], axis=1))*(y > 1))
    def horn(Q, C): m = fbm(Q, 30, 3); return mix(rgb('#5a4b3c'), rgb('#8b7860'), .4+.6*m)
    p = lambda L: [h.piece(i, 1500 if L == 'hi' else 480, horn) for i in (1, 2)]+eye(h.side(ey, ez), ey, ez, .0165, L, '#a8752c', (1, .1, -.35), pupil=(.8, .35), sink=.55)+[outward(tube([(0, 1.045, -.735, .018, .02), (0, 1.0, -.73, .016, .018), (0, .95, -.715, .009, .01), (0, .925, -.705, .002)], [D, K, K, K], 'coat', 10 if L == 'hi' else 6, 2))]
    make('ibex', levels, {'hi': 7000, '': 3000, 'far': 600}, h.body(), p, colour, weight=headmore(-.5, .85, .8), credit=h.credit)
@animal('flamingo')
def flamingo(names, levels):
    h = Adapted('flamingo.hi', 1); E = h.parts[1:3]; black = lambda P: np.where(P[:, 2] < -.35, .3-lum(h.soft(P)), -.3)
    def colour(P, N, on):
        x, y, z = P.T; b = h.base(P); m = fbm(P, 22, 2); g = lum(b)[:, None]; c = (g+(b-g)*.82)*(1+.06*m)[:, None]; bod = smooth(.62, .68, y)*smooth(-.2, -.12, z); c = mix(c, c*[1, .8, .75], scallop(z+.3*y, y-.2*z, .04)*bod*.5); return np.where(on[0][:, None], rgb('#1a1615'), np.where((P[:, 2] < -.35)[:, None], np.maximum(c, .3), c))
    def pieces(L): return [ball(e[0].mean(0), .0095, rgb('#d9c98a'), 'eye', 12 if L == 'hi' else 7, 6 if L == 'hi' else 4) for e in E]+[ball(e[0].mean(0)+A(np.sign(e[0].mean(0)[0]-.001)*.0065, .001, -.0025), .0052, DARK, 'eye', 8 if L == 'hi' else 6, 4) for e in E]
    make('flamingo', levels, {'hi': 5000, '': 2200, 'far': 400}, h.body(), pieces, colour, marks=[black], weight=headmore(9, 1.1, .7), surfaces=lambda P, N, on: np.where((P[:, 1] < .6) | on[0], 'horn', 'coat'), credit=h.credit)

if __name__ == '__main__':
    a = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []; levels = ('hi', '', 'far', 'distant', 'mid')
    if '--levels' in a: i = a.index('--levels'); levels = tuple(a[i+1].split(',')); del a[i:i+2]
    todo = {}
    for n in a or MAKE: todo.setdefault(MAKE[n], []).append(n)
    for f, n in todo.items(): f(n, levels)
