"""The things Bikar's roadside scenes share (scenes-2.py): crates, barrels, walls, gates, boats, stacks of wood, signs."""
from scenes2_parts import *

WOOD, OLD, CUT, BARK = 0x8C7A62, 0x857E72, 0xC9A274, 0x6E5844
IRON, GALV, DARK = 0x3C3F43, 0x9BA1A5, 0x26282B

def crate(s, x, y, z, w, h, d, yaw=0, col=0xB59467, fill=None, key='', kind='round', size=.075, slats=3):
    """A slatted fruit box, `w` by `d` and `h` high, `fill` the colour of what's heaped in it."""
    with s.at(x, y, z, yaw):
        g = s.rng(('crate', key, x, z)); t = .012
        if s.q == 0: s.box(0, 0, 0, w, h, d, 'sawn', col, top=k(fill, .9) if fill else k(col, .5), topmat='plain'); return
        sh = h/slats
        for i in range(slats):
            y0, hh = i*sh+.004, sh*.8
            for sx in (-1, 1): s.box(sx*(w/2-t/2), y0, 0, t, hh, d, 'sawn', k(col, g.uniform(.86, 1.1)), key=i)
            for sz in (-1, 1): s.box(0, y0, sz*(d/2-t/2), w-2*t, hh, t, 'sawn', k(col, g.uniform(.84, 1.06)), key=i)
        for sx in (-1, 1):
            for sz in (-1, 1): s.box(sx*(w/2-t-.014), -.02, sz*(d/2-t-.014), .028, h+.032, .028, 'sawn', k(col, .92), grain='y')
        s.quad('sawn', (-w/2+t, .02, -d/2+t), (-w/2+t, .02, d/2-t), (w/2-t, .02, d/2-t), (w/2-t, .02, -d/2+t), k(col, .55))
        if fill:
            iw, id_ = w-2*t-.01, d-2*t-.01; n, m = max(2, round(iw/(size*1.75))), max(2, round(id_/(size*1.75)))
            s.quad('plain', (-iw/2, h*.62, -id_/2), (-iw/2, h*.62, id_/2), (iw/2, h*.62, id_/2), (iw/2, h*.62, -id_/2), k(fill, .35))
            for a in range(n):
                for b in range(m):
                    px, pz = (a+.5)/n*iw-iw/2+g.uniform(-.1, .1)*size, (b+.5)/m*id_-id_/2+g.uniform(-.1, .1)*size; py = h*.72+.05*h*g.random()+.16*h*(1-(2*px/iw)**2)*(1-(2*pz/id_)**2)
                    cc = k(fill, g.uniform(.78, 1.14))
                    if kind == 'grape':
                        for _ in range(2): s.ball(px+g.uniform(-.6, .6)*size, py+g.uniform(0, .5)*size, pz+g.uniform(-.6, .6)*size, size*.42, k(cc, g.uniform(.85, 1.15)), top=True, sub_=0)
                    else: s.ball(px, py, pz, size*(.95 if kind == 'round' else .8), cc, top=True, sub_=s.fruitsub if s.q == 2 else 0)

def barrel(s, x, z, r, h, key='', col=0x8E6844, y=0):
    """A cooper's barrel: staves bellied out, iron hoops, its head sunk in."""
    n = s.sides(14); g = s.rng(('barrel', key)); prof = [(.84, 0), (.95, .2), (1, .5), (.95, .8), (.84, 1)] if s.q else [(.86, 0), (1, .5), (.86, 1)]
    st = [k(col, g.uniform(.84, 1.12)) for _ in range(n)]
    def P(i, q): t = 2*PI*q/n; return (x+r*prof[i][0]*math.cos(t), y+h*prof[i][1], z+r*prof[i][0]*math.sin(t))
    for i in range(len(prof)-1):
        for q in range(n): s.face('sawn', [P(i, q+1), P(i, q), P(i+1, q), P(i+1, q+1)], st[q])
    if s.q == 0: s.face('sawn', [P(len(prof)-1, q) for q in range(n)][::-1], k(col, .85)); return
    s.lathe(x, y, z, [(r*.84, h), (r*.77, h), (r*.77, h-.05)], n, 'sawn', k(col, .8), exact=True, cap=False); s.face('planks-x', [(x+r*.77*math.cos(-2*PI*q/n), y+h-.05, z+r*.77*math.sin(-2*PI*q/n)) for q in range(n)], k(col, .78))
    for f, a in ((.05, .87), (.24, .975), (.76, .975), (.95, .87)):
        s.lathe(x, y+h*f-.02, z, [(r*a+.006, 0), (r*(a+(.015 if f < .5 else -.015))+.006, .04)], n, 'iron', 0x4A4641, exact=True, cap=False)

def wallrun(s, a, b, key, h=1.0, thick=.5, mat='stone', col=0x9A948A, cope=True, moss=0, ends=(False, False)):
    """A dry-stone wall from a to b (x, z), battered, its courses uneven, with cope stones on edge along it. In stretches
    of about 2 m that each stand on their own ground, lapped into one another."""
    L = math.hypot(b[0]-a[0], b[1]-a[1]); n = max(1, round(L/2.4)); yaw = math.atan2(b[0]-a[0], b[1]-a[1]); l = L/n; r = s.rng(('wall', key))
    for i in range(n):
        t = (i+.5)/n; s.stand(a[0]+(b[0]-a[0])*t, a[1]+(b[1]-a[1])*t); g = s.rng(('wall', key, i))
        with s.at(a[0]+(b[0]-a[0])*t, 0, a[1]+(b[1]-a[1])*t, yaw):
            H = h-(.17 if cope else 0); e0, e1 = -l/2-(0 if i == 0 else .04), l/2+(0 if i == n-1 else .04); m = max(1, round(l/(1.2 if s.q == 1 else .6))) if s.q else 1
            cuts = [e0+(e1-e0)*j/m for j in range(m+1)]; P = {}
            for j, z in enumerate(cuts):
                for u, (y, w) in enumerate(((-.3, 1.12), (H*.5, .94), (H, .78)) if s.q else ((-.3, 1.1), (H, .8))):
                    for sd in (-1, 1):
                        q = s.rng(('wallp', key, round(a[0]+(b[0]-a[0])*((i+.5)/n+z/L), 1), round(a[1]+(b[1]-a[1])*((i+.5)/n+z/L), 1), u, sd)); P[j, u, sd] = (sd*thick/2*w+q.uniform(-.03, .03)*(u < 3), y+(q.uniform(-.025, .025) if u else 0), z)
            U = 3 if s.q else 2
            for j in range(m):
                sh = g.uniform(.92, 1.08)
                for u in range(U-1):
                    s.face(mat, [P[j, u, -1], P[j+1, u, -1], P[j+1, u+1, -1], P[j, u+1, -1]], [k(col, sh*(.8 if u == 0 else 1)), k(col, sh*(.8 if u == 0 else 1)), k(col, sh), k(col, sh)])
                    s.face(mat, [P[j+1, u, 1], P[j, u, 1], P[j, u+1, 1], P[j+1, u+1, 1]], [k(col, sh*(.8 if u == 0 else 1)), k(col, sh*(.8 if u == 0 else 1)), k(col, sh), k(col, sh)])
                s.face(mat, [P[j, U-1, -1], P[j+1, U-1, -1], P[j+1, U-1, 1], P[j, U-1, 1]], k(col, .8 if cope else 1.05))
            for j, flip in ((0, 1), (m, 0)):
                if (j == 0 and i > 0) or (j == m and i < n-1): continue
                for u in range(U-1): q = [P[j, u, -1], P[j, u, 1], P[j, u+1, 1], P[j, u+1, -1]]; s.face(mat, q[::-1] if flip else q, k(col, .95))
            if cope:
                if s.q == 0: s.box(0, H, 0, thick*.8, .16, e1-e0, 'rubble' if mat == 'rubble' else 'rock', k(col, 1.02)); continue
                z = e0
                while z < e1-.05:
                    w = min(g.uniform(.11, .24) if s.q == 2 else g.uniform(.2, .36), e1-z); hh = g.uniform(.12, .22); cc = k(col, g.uniform(.84, 1.16))
                    if moss and g.random() < moss: cc = mix(cc, 0x6E7A4A, .45)
                    with s.at(g.uniform(-.02, .02), H-.03, z+w/2, g.uniform(-.08, .08), tilt=g.uniform(-.12, .12)): s.box(0, 0, 0, thick*g.uniform(.78, .98), hh, w*1.02, 'rock', cc, jit=.022, key=(i, z), ch=.02 if s.q == 2 else 0, taper=.88)
                    z += w

def stile_post(s, x, z, h, w, col, key=''):
    """A squared stone gatepost, rough, weathered round its head."""
    s.box(x, -.25, z, w, h+.25, w, 'granite', col, ch=.035, jit=.018, key=('sp', key), taper=.92)

def bargate(s, a, b, col=0x8A7A66, posts=0x8A857C, open_=0, h=1.2, key='', steel=False, fam_='timber'):
    """A five-bar gate between two posts (x, z), its bars mortised in the stiles, a brace, strap hinges and a latch; `open_`
    swings it about a. Its leaf's faces between the posts lie to the ground (drape)."""
    s.stand(a[0], a[1]); stile_post(s, a[0], a[1], 1.35, .24, posts, 'a')
    s.stand(b[0], b[1]); stile_post(s, b[0], b[1], 1.35, .24, k(posts, .94), 'b')
    d = (b[0]-a[0], b[1]-a[1]); L = math.hypot(*d); u = (d[0]/L, d[1]/L); u = (u[0]*math.cos(open_)-u[1]*math.sin(open_), u[0]*math.sin(open_)+u[1]*math.cos(open_)); n = (u[1], 0, -u[0])
    s.base(); m = 'drape-'+fam_; e0, e1 = .17, L-.17
    def P(t, y, o=0): return (a[0]+u[0]*t+n[0]*o, y, a[1]+u[1]*t+n[2]*o)
    for t, w, hh in ((e0+.04, .08, h+.12), (e1-.03, .07, h+.02)): s.beam(P(t, .1), P(t, hh), .07, w, m, k(col, .95), up=(u[0], 0, u[1]), ch=.008, key=t)
    for i, y in enumerate((.2, .42, .64, .87, h-.03)): s.beam(P(e0+.06, y), P(e1-.05, y), .028, .085 if i < 4 else .1, m, k(col, (.96, 1.04, .92, 1.06, 1)[i]), key=y, ch=.006 if s.q == 2 else 0)
    s.beam(P(e0+.08, .22, .026), P(e1-.1, h-.06, .026), .024, .08, m, k(col, .9)); 
    if s.q: s.beam(P((e0+e1)/2, .16, -.026), P((e0+e1)/2, h, -.026), .022, .075, m, k(col, .98), up=(u[0], 0, u[1]))
    if s.q:
        for y in (.24, h-.05):
            s.beam(P(.08, y, -.02), P(e0+.6, y, -.02), .012, .045, 'drape-steel', 0x4A4642)
            s.tube([P(.13, y-.05), P(.13, y+.05)], .02, 6, 'drape-steel', 0x4A4642)
        s.beam(P(e1-.16, h-.18, -.03), P(e1+.08, h-.18, -.03), .012, .03, 'drape-steel', 0x55504A)

def trough(s, x, z, w, h, l, mat='granite', col=0x948F86, yaw=0, water=0x2C4650, key='', wall=.08, bed=.1):
    """A trough hollowed out, water standing in it a little below its rim."""
    with s.at(x, 0, z, yaw):
        if s.q == 0: s.box(0, -.1, 0, w, h+.1, l, mat, col, top=water, topmat='plain'); return
        j = .008 if mat != 'steel' else 0
        for sx in (-1, 1): s.box(sx*(w-wall)/2, -.1, 0, wall, h+.1, l, mat, k(col, 1 if sx < 0 else .95), ch=.018, jit=j, key=sx)
        for sz in (-1, 1): s.box(0, -.1, sz*(l-wall)/2, w-2*wall+.01, h+.1, wall, mat, k(col, .97), ch=.018, jit=j, key=sz+5)
        y = h-.07; s.quad('plain', (-w/2+wall*.8, y, -l/2+wall*.8), (-w/2+wall*.8, y, l/2-wall*.8), (w/2-wall*.8, y, l/2-wall*.8), (w/2-wall*.8, y, -l/2+wall*.8), [k(water, .8), k(water, 1.1), k(water, .9), k(water, .75)])

def bench(s, x, z, yaw=0, col=0x97795A, legs=0x33383A, L=1.6, y=0, slat='painted-planks', bury=.05):
    """A slatted park bench on cast ends, its back to +x at yaw 0."""
    with s.at(x, y, z, yaw):
        if s.q == 0:
            s.box(0, .4, 0, .42, .06, L, slat, col, bottom=True); s.box(.2, .52, 0, .04, .4, L, slat, col)
            for sz in (-1, 1): s.box(0, -bury, sz*(L/2-.18), .36, .44, .05, 'iron', legs)
            return
        for i, u in enumerate((-.19, -.09, .01, .11)): s.box(u, .42-.008*i, 0, .085, .035, L, slat, k(col, (1, .93, 1.05, .97)[i]), ch=.007, bottom=True)
        for i, (u, v) in enumerate(((.2, .56), (.225, .68), (.25, .8))):
            with s.at(u, v, 0, roll=-.2): s.box(0, 0, 0, .032, .09, L, slat, k(col, (.96, 1.04, .98)[i]), ch=.007, bottom=True)
        zs = (-L/2+.18, L/2-.18) if L < 1.8 else (-L/2+.18, 0, L/2-.18)
        for sz in zs:
            for p in ([(-.2, -bury, sz), (-.17, .2, sz), (-.21, .41, sz)], [(.26, -bury, sz), (.17, .2, sz), (.19, .42, sz), (.275, .9, sz)]): s.tube(p, .02, 6, 'iron', legs)
            s.beam((-.22, .4, sz), (.2, .39, sz), .035, .03, 'iron', legs); s.tube([(-.2, .42, sz), (-.21, .6, sz), (-.12, .66, sz), (.21, .64, sz)], .016, 5, 'iron', legs)
            for u in (-.2, .26): s.box(u, -bury, sz, .09, bury+.02, .06, 'iron', legs)

def boat(s, L, B, D, col, inner=0xB9A27E, trim=0x7A5A3C, key='', thwarts=(.3, .55, .8), bottom=0x7E2F2A, own=None):
    """A clinker dinghy, her bow to -z, her keel along y 0 at the middle, sheer rising to bow and stern, a transom aft."""
    ns, nk = ((5, 3), (10, 5), (18, 7))[s.q]
    def sect(t, off=0):     # half a frame at t (0 the stem, 1 the transom), from keel to gunwale
        w = B/2*(math.sin(PI*min(1, .02+t*.62))**.75 if t < .8 else math.sin(PI*(.02+.8*.62))**.75*(1-.55*(t-.8)))-off; rise = D*(.18*(1-t)**3*2+.12*t**4); she = D*(1+.32*(1-t)**2+.08*t*t); pts = []
        for i in range(nk+1):
            a = i/nk; pts.append((max(.004, w)*math.sin(a*PI/2)**.72, rise+off*(1-a)+(she-rise)*(1-math.cos(a*PI/2))**1.15))
        return pts, -L/2+L*(t+.045*(1-t)**2*0)
    S = [sect(i/ns) for i in range(ns+1)]; I = [sect(i/ns, .02) for i in range(ns+1)]
    for sd in (-1, 1):
        for i in range(ns):
            for j in range(nk):
                def P(A, i, j): (p, z) = A[i]; return (sd*p[j][0], p[j][1], z-(.12*L*(p[j][1]/D)**1.0*.5 if i == 0 else 0))
                f = [P(S, i, j), P(S, i, j+1), P(S, i+1, j+1), P(S, i+1, j)]; cc = k(col, (1 if j % 2 else .9)) if j >= nk*.45 else c(bottom)
                if j == nk-1 and s.q: cc = c(0xE4DFD2)
                s.face(own or 'painted-planks-z', f if sd < 0 else f[::-1], cc)
                if s.q: f = [P(I, i, j), P(I, i, j+1), P(I, i+1, j+1), P(I, i+1, j)]; s.face('sawn-z', f[::-1] if sd < 0 else f, k(inner, .8 if j % 2 else .72))
            if s.q:
                p, q = S[i][0][nk], S[i+1][0][nk]; z0 = S[i][1]-(.06*L*p[1]/D if i == 0 else 0); s.beam((sd*p[0], p[1], z0), (sd*q[0], q[1], S[i+1][1]), .045, .035, 'sawn', trim)
    p, z = S[-1]; ring = [(-a[0], a[1], z) for a in p[::-1]]+[(a[0], a[1], z) for a in p]; s.face(own or 'painted-planks-x', ring, k(col, .92))
    if s.q:
        s.face('sawn-x', [(v[0]*.97, v[1], v[2]-.025) for v in ring][::-1], k(inner, .7))
        for t in thwarts:
            pp, zz = sect(t, .02); s.box(0, D*.62, zz, 1.72*pp[max(1, round(nk*.7))][0], .03, .19, 'sawn', k(inner, 1), bottom=True, grain='x', ch=.006)
        s.beam((0, S[0][0][0][1]+.02, S[0][1]-.02), (0, S[0][0][nk][1]+.05, S[0][1]-.075*L), .05, .06, 'sawn', trim, up=(0, 0, 1)); s.tube([(0, S[i][0][0][1]-.012, S[i][1]) for i in range(0, ns+1, 1)], .024, 4, 'sawn', trim)

def splitlog(s, x, y, z, L, r, yaw=0, tilt=0, roll=0, key='', bark=BARK, cut=CUT, axis='z'):
    """A split billet: a wedge of a round, bark on its back."""
    g = s.rng(('split', key, x, z)); n = 3 if s.q < 2 else 5; a = g.uniform(1.2, 2.0); cc = k(cut, g.uniform(.86, 1.1))
    with s.at(x, y, z, yaw, tilt, roll):
        arc = [(r*math.cos(PI/2-a/2+a*i/n), r*math.sin(PI/2-a/2+a*i/n)-r*.35) for i in range(n+1)]; A = [(0, -r*.35)]+arc
        for i in range(len(A)):
            p, q = A[i], A[(i+1) % len(A)]; isb = 1 <= i <= n; s.face('logs-z' if isb else 'sawn-z', [(p[0], p[1], L/2), (p[0], p[1], -L/2), (q[0], q[1], -L/2), (q[0], q[1], L/2)][::-1], k(bark, .95) if isb else cc)
        s.face('sawn', [(p[0], p[1], L/2) for p in A], k(cc, 1.04)); s.face('sawn', [(p[0], p[1], -L/2) for p in A][::-1], k(cc, 1.04))

def woodstack(s, x, z, h, L, D=.5, key='', r=.085, face_=-1, y=0, bark=BARK, cut=CUT, top=True):
    """Firewood stacked for the winter: billets of many sizes, end on to the road, over a dark core. `h` high, `L` along z."""
    g = s.rng(('stack', key))
    if s.q == 0: s.box(x, y, z, D, h, L, 'sawn', k(cut, .72), top=bark, grain='y'); return
    if s.q == 2: r *= .82
    pitch = 2*r*.98; rows = int(h/(pitch*.87)); n = int(L/pitch)
    s.box(x+.04, y, z, D-.12, r*1.1+(rows-1)*pitch*.87, L-2.6*r, 'logs', k(bark, .5), top=k(bark, .75), grain='x')
    for i in range(rows):
        for j in range(n+(i % 2 == 0)):
            px = z-L/2+(j+(.5 if i % 2 == 0 else 1))*pitch-pitch*.25; py = y+r*.95+i*pitch*.87
            if px > z+L/2 or (i == rows-1 and g.random() < .12): continue
            rr = r*g.uniform(.86, 1.06); half = g.random() < .55; m = (5 if half else 6) if s.q == 1 else (7 if half else 10); a0 = g.uniform(0, 6.28); span = PI*g.uniform(.9, 1.25) if half else 2*PI
            pts = [(rr*math.cos(a0+span*q/(m-1 if half else m)), rr*math.sin(a0+span*q/(m-1 if half else m))) for q in range(m)]
            if half: cx = rr*.42*math.cos(a0+span/2); cy = rr*.42*math.sin(a0+span/2); pts = [((u-cx)*1.16, (v-cy)*1.16) for u, v in pts]
            f = x-D/2+g.uniform(-.035, .03); b = f+.1; cc = k(mix(cut, 0x9A8870, g.uniform(0, .6)), g.uniform(.76, 1.12)); ends = i == rows-1 or j == 0 or j == n-1+(i % 2 == 0)
            P0 = [(f, py+v, px+u) for u, v in pts]; bb = x+D/2-.01+g.uniform(-.02, .02) if ends else b; P1 = [(bb, p[1], p[2]) for p in P0]
            s.face('sawn', P0, [k(cc, g.uniform(.86, 1.06)) for _ in P0])
            if s.q == 2: s.face('sawn', [(f-.002, py+v*.45, px+u*.45) for u, v in pts], k(cc, .82))
            for q in range(m):
                q2 = (q+1) % m; flat = half and q == m-1; s.face('sawn-x' if flat else 'logs-x', [P0[q2], P0[q], P1[q], P1[q2]], k(cc, .85) if flat else k(bark, .9))
            if ends or s.q == 2 or True:
                if (i+j) % (2 if s.q == 1 else 1) == 0: B = [(x+D/2+.02, p[1], p[2]) for p in P0]; s.face('sawn', B[::-1], k(cc, .94))

def stump(s, x, z, r, h, key='', bark=BARK, cut=CUT, y=-.1):
    """A sawn stump, its roots flaring into the ground, the felling cut's step across its top."""
    g = s.rng(('stump', key)); n = (6, 12, 22)[s.q]; ph = [g.uniform(0, 6) for _ in range(3)]
    def f(t, fl): return 1+fl*(.5+.5*math.sin(4*t+ph[0]))+.05*math.sin(3*t+ph[1])+.03*math.sin(7*t+ph[2])
    lv = [(y, 1.24, .3), (y+.14, 1.1, .16), (h*.55, 1.0, .05), (h, .97, .02)] if s.q else [(y, 1.25, .1), (h, 1, 0)]
    R = [[(x+r*w*f(2*PI*q/n, fl)*math.cos(2*PI*q/n), yy, z+r*w*f(2*PI*q/n, fl)*math.sin(2*PI*q/n)) for q in range(n)] for yy, w, fl in lv]
    for i in range(len(R)-1):
        for q in range(n): c0 = k(mix(bark, 0x6A7050, .35 if i == 0 else 0), .9+.12*math.sin(q*2.4)); s.face('logs', [R[i][(q+1) % n], R[i][q], R[i+1][q], R[i+1][(q+1) % n]], c0)
    s.disc((x, h, z), (0, 1, 0), 0, 1, cut) if False else None
    T = R[-1]; o = (x, h+.004, z)
    fs = ((1, .6), (.9, 1.02), (.45, .84), (.12, .7)) if s.q == 1 else ((1, .5), (.94, 1.04), (.74, .95), (.7, .8), (.5, .94), (.46, .78), (.24, .88), (.1, .62)) if s.q else ((1, .9),)
    for (a, ca), (b, cb) in zip(fs, fs[1:]):
        for q in range(n): s.face('sawn', [lerp(o, T[(q+1) % n], a), lerp(o, T[q], a), lerp(o, T[q], b), lerp(o, T[(q+1) % n], b)], [k(cut, ca), k(cut, ca), k(cut, cb), k(cut, cb)])
    s.face('sawn', [lerp(o, T[q], fs[-1][0]) for q in range(n)][::-1], k(cut, fs[-1][1]))

def axe(s, p, d, key='', L=.78):
    """An axe with its bit sunk at p, its helve leaning along `d`."""
    d = norm(d); u = norm(cross(d, (0, 1, 0))); h = add(p, (0, .05, 0)); tip = add(h, mul(d, L))
    s.tube([h, add(lerp(h, tip, .45), (0, .012, 0)), lerp(h, tip, .85), tip], [.016, .017, .015, .021], 6, 'sawn', 0xB08A58)
    f = norm(sub((0, -1, 0), mul(d, -d[1]*0))); A = [add(h, add(mul(d, a), mul(u, b))) for a, b in ((-.035, -.016), (.035, -.016), (.035, .016), (-.035, .016))]; B = [add(add(p, (0, -.03, 0)), mul(d, a)) for a in (-.075, .075)]
    s.face('steel', [A[0], A[1], B[1], B[0]][::-1], 0x6E7276); s.face('steel', [A[2], A[3], B[0], B[1]][::-1], 0x7C8084); s.face('steel', [A[1], A[2], B[1]][::-1], 0x5E6266); s.face('steel', [A[3], A[0], B[0]][::-1], 0x5E6266); s.face('steel', A[::-1] if dot(cross(sub(A[1], A[0]), sub(A[2], A[0])), (0, 1, 0)) < 0 else A, 0x66696D)

def lifebuoy(s, x, z, bury=.2):
    """A lifebuoy on its white board and post, facing the road, its line looped round it."""
    s.post(x, z, 1.52, .1, 'painted-planks', 0xE8E6DE, bury=bury, ch=.012)
    if s.q == 0: s.box(x-.07, .95, z, .05, .78, .78, 'painted-planks', 0xE4E2DA); s.lathe(x-.17, 1.34, z, [(.33, 0), (.33, .08)], 12, 'plain', 0xC4392F, axis=(1, 0, 0)); return
    for i in range(5): s.box(x-.065, .955+i*.156, z, .024, .148, .78, 'painted-planks', k(0xE8E6DE, (1, .96, 1.02, .98, 1)[i]), ch=.005, bottom=True)
    s.ring((x-.125, 1.34, z), (1, 0, 0), .27, .062, 20, 8, 'canvas', 0, cols=lambda t: 0xEDE9DF if abs((t*4+.5) % 1-.5) < .13 else 0xC8402E)
    if s.q: s.ring((x-.15, 1.34, z), (1, 0, 0), .335, .008, 16, 4, 'plain', 0xE8E2CE)
    s.box(x-.075, 1.6, z, .05, .03, .09, 'steel', GALV)

def rockcluster(s, x, z, r, n, mat, col, key, spread=1.):
    g = s.rng(('cluster', key))
    for i in range(n):
        a = g.uniform(0, 6.28); d = r*spread*g.uniform(.6, 1.2); q = r*g.uniform(.12, .3); s.rock(x+math.cos(a)*d, q*.25, z+math.sin(a)*d, q, q*.7, q*1.15, mat, k(col, g.uniform(.85, 1.1)), key=(key, i), sub_=(0, 1, 2)[s.q], cuts=6, sink=-.05)

def roof(s, y, hw, rise, L, mat, col, courses=5, th=.035, wood=WOOD, ridge=None, rafters=0, gable=None, gablemat='timber', snow=0, key='', boards=True, gw=None, gz=None, ridgeat=.3):
    """A pitched roof, its ridge along local z at `y`+`rise`, its eaves at x -hw and hw: laid in courses, each lapping
    the one below, on boards; a ridge; rafters under the eaves; `gable` closes the ends (`gw` half its width, `gz` its z)."""
    g = s.rng(('roof', key)); n = 1 if s.q == 0 else courses*(2 if s.q == 2 else 1); sl = math.hypot(hw, rise); ux, uy = hw/sl, rise/sl
    for sd in (-1, 1):
        nrm = (sd*uy, ux); mt = s.grain(mat, (1, 0, 0))
        def P(t, o, z): return (sd*(hw-ux*sl*t)+nrm[0]*o, y+uy*sl*t+nrm[1]*o, z)
        def F(m, a, b, cc, d, col_): s.face(m, [a, b, cc, d] if sd > 0 else [d, cc, b, a], col_)
        for i in range(n):
            t0, t1 = max(0, i/n-.03 if i else 0), (i+1)/n; cc = k(col, g.uniform(.9, 1.1)); lift = th*(.9 if n > 1 else 1); o0, o1 = th+lift*(1 if n > 1 else 0), th
            F(mt, P(t0, o0, L/2), P(t0, o0, -L/2), P(t1, o1, -L/2), P(t1, o1, L/2), cc)
            if n > 1 or i == 0: F(mt, P(t0, o1*(1 if i else 0), L/2), P(t0, o1*(1 if i else 0), -L/2), P(t0, o0, -L/2), P(t0, o0, L/2), k(cc, .7))
            for e in (-1, 1): q = [P(t0, 0, e*L/2), P(t1, 0, e*L/2), P(t1, o1, e*L/2), P(t0, o0, e*L/2)]; s.face(mt, q if (sd*e) < 0 else q[::-1], k(cc, .8))
        F(s.grain('planks', (1, 0, 0)), P(1, 0, L/2), P(1, 0, -L/2), P(0, 0, -L/2), P(0, 0, L/2), k(wood, .7))
        if s.q:
            for i in range(rafters):
                z = -L/2+.05+(L-.1)*i/(rafters-1); s.beam(P(.02, -.035, z), P(.97, -.035, z), .05, .07, 'timber', k(wood, .85), ends=k(wood, 1.05))
        if snow: 
            ns = 1 if s.q == 0 else 4 if s.q == 1 else 8; nz = 1 if s.q == 0 else max(3, round(L/.45))*(1 if s.q == 1 else 2); G = {}
            for i in range(ns+1):
                for j in range(nz+1):
                    t = i/ns; z = (j/nz-.5)*L; h = th*2+snow*(.55+.45*math.sin(PI*min(1, t*.55+.12)))*(1+.18*math.sin(z*3.3+t*2)); h = h*(.55 if j in (0, nz) and nz > 1 else 1); G[i, j] = P(-.035+1.035*t, h if t < 1 else h*.9, z*1.01)
            for i in range(ns):
                for j in range(nz): F('snow', G[i, j+1], G[i, j], G[i+1, j], G[i+1, j+1], 0xEEF3F9)
            for j in range(nz): F('snow', P(-.02, th*.6, L*((j+1)/nz-.5)), P(-.02, th*.6, L*(j/nz-.5)), G[0, j], G[0, j+1], 0xD3DEEA)
            for e, j in ((-1, 0), (1, nz)):
                for i in range(ns): q = [P(i/ns, th, e*L/2), P((i+1)/ns, th, e*L/2), G[i+1, j], G[i, j]]; s.face('snow', q if (sd*e) < 0 else q[::-1], 0xD9E3EE)
        if gable is not None:
            w = gw if gw is not None else hw*.86; z0 = gz if gz is not None else L/2*.86; h = rise*w/hw
            if sd > 0:
                for e in (-1, 1): q = [(-w, y-.03, e*z0), (w, y-.03, e*z0), (w, y+rise-h, e*z0), (0, y+rise-.004, e*z0), (-w, y+rise-h, e*z0)]; s.face(gablemat, q if e > 0 else q[::-1], gable); q = [(e*w, y-.03, z0), (e*w, y-.03, -z0), (e*w, y+rise-h, -z0), (e*w, y+rise-h, z0)]; s.face(gablemat, q if e > 0 else q[::-1], k(gable, .8))
    if not snow:
        rc = ridge if ridge is not None else k(col, .92); m = max(1, round(L/ridgeat))*(1 if s.q else 0) or 1
        for i in range(m):
            a, b = -L/2-.01+L*i/m, -L/2+L*(i+1)/m+.02; s.tube([(0, y+rise+th*.6, a), (0, y+rise+th*.6+(.012 if m > 1 else 0), b)], .055 if s.q else .06, 8, mat, k(rc, g.uniform(.9, 1.08)))

def hedge(s, a, b, y0, y1, w, col, key, fruit=None, nfruit=0, warm=0xB8B050):
    """A vine trained along a wire from a to b (x, z), between y0 and y1: leaf cards (trees_kit's) lapping down both sides
    of a dark heart, shoots standing over the wire and hanging under it, the fruit below."""
    L = math.hypot(b[0]-a[0], b[1]-a[1]); g = s.rng(('hedge', key)); H = y1-y0; ph = [g.uniform(0, 6) for _ in range(5)]
    def wave(u): return .5*math.sin(u*5.1+ph[0])+.3*math.sin(u*9.7+ph[1])+.2*math.sin(u*17+ph[2])
    def wide(u): return w*.5*(.85+.15*math.sin(u*6.3+ph[3]))
    with s.at(a[0], 0, a[1], math.atan2(-(b[1]-a[1]), b[0]-a[0])):
        E = [(0, y0+H*.3, 0), (0, y0+H*.62, .55), (0, y1-H*.12, 0), (0, y0+H*.62, -.55)]      # the heart: a diamond section
        A, B = ([(u, p[1], p[2]*w*.5) for p in E] for u in (.14, L-.14)); T = (.4, .55, .66, .55) if s.q else (.62, .8, .95, .8)
        for q in range(4): r = (q+1) % 4; s.face('foliage', [A[q], B[q], B[r], A[r]], [k(col, T[q]), k(col, T[q]), k(col, T[r]), k(col, T[r])])
        s.face('foliage', A, k(col, .5)); s.face('foliage', B[::-1], k(col, .5))
        o = Cards(s); lo, sunny, dark = c(col), mix(k(col, 1.22), warm, .2), k(col, .5)
        def light(f): 
            def h(p): t = max(0, min(1, (p[1]-y0)/H*.75+abs(p[2])/w*.45)); return k(mix(dark, lo, t*2) if t < .5 else mix(lo, sunny, t*2-1), f)
            return h
        def out(p): return add(norm((0, (p[1]-y0-H*.55)*1.1, p[2]*2.4)), (0, .25, 0))
        def put(u, y, z, f, up, S, tall, quarter): tk.card(o, (u, y, z), f, up, S, tall, quarter, light(g.uniform(.88, 1.12)), lambda p: 0., out, g, .06)
        n = max(2, round(L/(1.3 if s.q == 0 else .42 if s.q == 1 else .24))); S = (1.75, .74, .46)[s.q]
        for sd in (-1, 1):
            for i in range(n):
                u = L*(i+.5)/n; m = (1, 2, 3)[s.q]
                for j in range(m):
                    v = .52 if m == 1 else .3+.5*j/(m-1); jit = 0 if s.q == 0 else .05
                    put(u+g.uniform(-jit, jit)*1.6, y0+H*(v+.05*wave(u+j))+g.uniform(-jit, jit), sd*wide(u)*(.62+.3*math.sin(PI*min(1, v+.12))), (g.uniform(-.35, .35), .3+.35*(v-.4), sd), (g.uniform(-.35, .35), 1, 0), S*g.uniform(.9, 1.15), (H*1.12 if m == 1 else S*g.uniform(.85, 1.1)), tk.BUSH if (i+j) % 3 == 0 else tk.DENSE)
        for i in range(n if s.q else 0):         # over the wire, and shoots hanging below it
            u = L*(i+g.uniform(.3, .7))/n; put(u, y1-H*.03+.05*wave(u), g.uniform(-.06, .06), (g.uniform(-.5, .5), .5, 1 if i % 2 else -1), (g.uniform(-.4, .4), 1, 0), S*.85, S*.7, tk.BUSH)
            if i % 2: put(u, y0+H*.1, g.uniform(-.1, .1), (g.uniform(-.5, .5), .1, 1 if i % 4 == 1 else -1), (g.uniform(-.3, .3), -1, 0), S*.7, S*.7, tk.OPEN)
        for i in range(nfruit if s.q else 0):
            u = L*(i+.5)/nfruit+g.uniform(-.1, .1); sd = -1 if i % 3 else 1; y = y0+H*.24; z = sd*wide(u)*.98; m = 2 if s.q == 1 else 5
            for q in range(m): r = q/m; s.ball(u+g.uniform(-.045, .045)*(1-r), y-.19*r, z+g.uniform(-.04, .04)*(1-r), .046 if s.q == 1 else .03, k(fruit, g.uniform(.8, 1.25)), top=False, sub_=0)

def footing(s, sx, sz, top, depth, mat, col, door=None, vents=(), face=None):
    """The stone a hut stands on, in its own frame: proud of its walls, from `top` down to `depth`, so it's a wall and not
    a gap where the ground falls away; a weathered course along its top; steps down from the door (`door`: its z, the
    landing's edge, its top and width), which level ground hides; barred vents (side, along it) under the floor."""
    face = face or 'granite'; cc = k(col, .93)
    s.box(0, depth, 0, sx, top-.12-depth, sz, mat, cc, bottom=False, skip=''); s.box(0, top-.12, 0, sx+.05, .12, sz+.05, face, k(col, 1.04), ch=.018 if s.q else 0, bottom=True)
    if door:
        z, x, y, w = door
        if s.q == 0: s.box(x-.3, depth*.6, z, .6, y-.3-depth*.6, w, face, col); s.box(x-1.05, depth*.6, z, .9, y-.7-depth*.6, w+.34, face, k(col, .97))
        else:
            for i in range(5): t = y-.175*(i+1); s.box(x-.15-.3*i, depth, z, .3, t-depth, w, face, k(col, (1.05, .97, 1.02, .95, 1)[i]), ch=.014*(s.q-1), key=('st', i))
            for e in (-1, 1): s.beam((x-.02, y-.3, z+e*(w/2+.09)), (x-1.5, y-1.17, z+e*(w/2+.09)), .16, .3, face, k(col, .98), ch=.015)
    if s.q:
        for side, u in vents:
            yaw = {'x': 0, 'z': -PI/2, '-z': PI/2}[side]; d = (sx if side == 'x' else sz)/2; y1 = top-.2
            with s.at(0, 0, 0, yaw):
                s.box(d+.002, y1-.26, u, .012, .26, .46, 'plain', 0x15171A, bottom=True); s.box(d+.015, y1, u, .07, .09, .66, face, k(col, 1.08), ch=.01*(s.q-1), bottom=True); s.box(d+.015, y1-.32, u, .08, .06, .6, face, k(col, 1.02), ch=.01*(s.q-1), bottom=True)
                for q in range(4) if s.q == 2 else (0.5, 1.5, 2.5): s.box(d+.02, y1-.26, u-.165+.11*q, .016, .26, .016, 'iron', IRON, bottom=True)
