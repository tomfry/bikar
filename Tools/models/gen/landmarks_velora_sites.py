"""Velora's set pieces out in the country: the red arch, the waterfall, the container quay and the wind farm at sea."""
from landmarks_velora_kit import *
from landmarks_velora_data import BOXES
from landmarks_velora_sets import railing
from landmarks_velora_country import lattice
K, GY = 0x24272c, 0x8d949b

def grid(m, mat, rows, col, smooth=.35, wrap=True, flip=False, split=None):
    """A skin over rows of points; split(point, normal) may give a face another material."""
    n = len(rows[0]); W = [p for r in rows for p in r]; F = []
    for j in range(len(rows)-1):
        for i in range(n if wrap else n-1):
            k = (i+1) % n; q = (j*n+i, (j+1)*n+i, (j+1)*n+k, j*n+k); F.append(q[::-1] if flip else q)
    w = np.asarray(W, float); G = {}
    if split is None: return m.mesh(mat, w, F, col, smooth)
    N = np.zeros((len(w), 3)); e_ = []
    for t in F: e = np.cross(w[t[2]]-w[t[0]], w[t[3]]-w[t[1]]); e_.append(e); N[list(t)] += e
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    for t, e in zip(F, e_):
        if np.linalg.norm(e) < 1e-7: continue
        e = unit(e); mt = split(w[list(t)].mean(0), e) or mat; nn = [unit(N[i]*smooth+e*(1-smooth)) for i in t]; m.f(mt, [w[i] for i in t], [C(col(w[i], nn[k], mt)) for k, i in enumerate(t)], nn)

# Red sandstone in its beds: hard ones stand out, soft ones weather back; the same beds run through every rock.
BEDS = [0xa5502f, 0xc4693f, 0xb45a36, 0xd08a58, 0xb8603a, 0xc87a4a, 0x9c4a2c, 0xc06540]
def bed(y, x=0, z=0): y = y+.5*nz((x, 0, z), 18)+.25*nz((x, y, z), 5); i = math.floor(y/2.3); f = y/2.3-i; return i, f, ((i*37) % 11)/11
def stone(p, *_): i, f, h = bed(*[p[1], p[0], p[2]]); c = mix(BEDS[i % 8], BEDS[(i+1) % 8], max(0, f*3-2)); s_ = nz((p[0]*1.5, p[1]*.12, p[2]*1.5), 3); return C(c, 1.02+.12*nz(p, 2.5)-.2*max(0, s_)-(.16 if f < .13 else 0))
def weather(y, x=0, z=0): i, f, h = bed(y, x, z); return (.55+.6*h)*math.sin(pi*min(1, max(0, f)))**.45-.45
def spire(m, cx, cz, prof, n, k, seed, amp=1.0, cap=True):
    """A stack of beds: prof (height, radius) from its foot to its top."""
    ys = [a for a, _ in prof]; y0, y1 = ys[0], ys[-1]; rows = []; rr = [r for _, r in prof]
    for j in range(k+1):
        t = (j/k); y = y0+(y1-y0)*t; r = float(np.interp(y, ys, rr)); row = []
        for i in range(n):
            a = -tau*i/n; c = V(math.cos(a), 0, math.sin(a)); d = nz(c*1.25+V(seed*3.1, y*.05, seed), 1, 3)*r*.26+nz(c*r+V(seed*9, y*.9, 0), 2.2, 2)*.35*amp+weather(y, cx+c[0]*r, cz+c[2]*r)*.75*amp
            if j == k: d -= .5*amp
            row.append((cx+c[0]*max(.2, r+d), y+(.3*amp*nz(c*r+V(0, y, seed), 1.7) if 0 < j < k else 0), cz+c[2]*max(.2, r+d)))
        rows.append(row)
    c = np.mean(rows[-1], 0); rows += [[tuple(c+(V(*p)-c)*q+V(0, .25*(1-q)+.2*nz(p, 2), 0)) for p in rows[k]] for q in ((.6, .2) if m.q else (.2,))]+[[tuple(c+V(0, .3, 0))]*n]
    grid(m, 'rock', rows, stone, .3, flip=True)
def arco(m):
    # The arch: two legs leaning into a span, worn thin on top; its skin follows the beds.
    n, k = m.n(10, 28, 44), m.n(16, 60, 100); rows = []
    for j in range(k+1):
        t = j/k; f = -.16+(pi+.32)*t; x, y = -18.2*math.cos(f), 25.3*math.sin(f) if math.sin(f) > 0 else 25.3*math.sin(f); tx, ty = 18.2*math.sin(f), 25.3*math.cos(f); L = math.hypot(tx, ty); nx, ny = -ty/L, tx/L; h = max(0, math.sin(f))
        ri, rz = 5.6-2.5*h**1.4+.5*math.sin(f*3.1), 5.4-1.7*h**1.2+.4*math.sin(f*4+1); cz = 1.3*math.sin(f*1.7)+.6; row = []
        for i in range(n):
            a = tau*i/n; ca, sa = math.cos(a), math.sin(a); g = (abs(ca)**3+abs(sa)**3)**(-1/3); p = V(x+nx*ca*ri*g, y+ny*ca*ri*g, cz+sa*rz*g); o = unit((nx*ca, ny*ca, sa)); side = 1-abs(o[1]); d = nz(p, 9, 3)*1.0+nz(p, 2.4)*.35+weather(p[1], p[0], p[2])*.75*side
            row.append(tuple(p+o*d))
        rows.append(row)
    grid(m, 'rock', rows, stone, .3)
    # The butte behind it, a balanced rock on its neck, the three hoodoos.
    spire(m, -26, 5, [(-4, 14.2), (0, 13.2), (3, 12.0), (4, 11.4), (8, 11.0), (12, 10.0), (16.5, 9.1), (20, 7.9), (22.5, 7.6), (24, 6.7)], m.n(12, 38, 60), m.n(8, 30, 52), 2, 1.25)
    spire(m, -23.6, 4.9, [(23.4, 2.6), (24.5, 1.5), (25.2, 1.35), (26, 2.6), (27.2, 3.5), (28.6, 3.2), (29.4, 1.9)], m.n(8, 20, 32), m.n(5, 12, 20), 7, .4)
    for x, z, h, r, s in ((31, -9, 18.5, 2.9, 11), (38, 4, 12.4, 2.8, 13), (-44, -12, 14.4, 2.75, 17)):
        spire(m, x, z, [(-4, r*1.2), (-.5, r*1.06), (h*.2, r*.86), (h*.45, r*.76), (h*.68, r*.62), (h*.8, r*.5), (h*.84, r*.52), (h*.87, r*.98), (h*.96, r*1.02), (h, r*.72)], m.n(8, 20, 32), m.n(8, 24, 40), s, .5)
    # Fallen blocks at the feet, and grit round them.
    R = random.Random(4)
    for i, (x, z, r) in enumerate(((.7, -15.1, 1.4), (1.5, -11.9, 2.3), (-11.8, -13.6, 2.0), (-16.3, -10.5, 1.75), (-1.5, -14.9, 1.15), (21.5, -9.5, 2.1), (25.5, 7.6, 1.5), (-9.6, 11.8, 1.8))): m.rock('rock', (x, r*.18, z), (r, r*.75, r*.9), m.n(1, 2, 3), stone, seed=i+20, cuts=10, jit=.12, smooth=.2)
    for i in range(m.n(0, 26, 70)):
        a, d = R.uniform(0, tau), R.uniform(.6, 1.35); bx, bz, br = [(-26, 5, 14), (18, 1, 7), (-16, 1, 8), (31, -9, 4), (38, 4, 4), (-44, -12, 4), (1, -13, 5)][i % 7]; r = R.uniform(.2, .8); m.rock('rock', (bx+math.cos(a)*br*(.75+d*.35), r*.1-.1, bz+math.sin(a)*br*(.75+d*.35)), (r, r*.7, r*.85), 1 if m.q > 1 else 0, stone, seed=i+50, cuts=6, jit=.1)

def fir(m, x, y, z, h, r, seed):
    R = random.Random(seed); T = 0x4a3a2c; G = mix(0x37603f, 0x4a6d40, R.random()); yaw = R.uniform(0, 6); y0 = y+h*.14
    m.rod('bark', (x, y-1.2, z), (x, y+h*.93, z), h*.021+.05, .03, m.n(4, 6, 9), T)
    if m.q == 0:
        for i in range(3): m.rod('foliage', (x, y0+h*.27*i, z), (x, y0+h*(.27*i+.4), z), r*(1-.27*i), .02, 6, G, caps=(0, 0))
        return
    w = m.n(0, 13, 17); b = m.n(0, 10, 13)
    m.lathe if 0 else m.rod('foliage', (x, y0, z), (x, y+h*.97, z), r*.42, .02, 7, C(G, .55), caps=(1, 0))
    for i in range(w):
        t = i/w; yy = y0+(h*.86)*t; L = r*(1-t)**.85*R.uniform(.9, 1.08)+.12; k = max(5, round(b*(1-.4*t)))
        for j in range(k):
            a = tau*(j+.5*(i % 2))/k+yaw+R.uniform(-.14, .14); d = V(math.cos(a), 0, math.sin(a)); s_ = V(-d[2], 0, d[0]); l = L*R.uniform(.85, 1.1); q = l*.36; o = V(x, yy, z); dr = .3+.18*(1-t); mid = o+d*l*.55-V(0, l*dr*.38, 0); tip = o+d*l-V(0, l*dr, 0); c0, c1 = C(G, .62), C(mix(G, 0x6f8452, R.uniform(.1, .45)), 1.15)
            for g in (1, -1): e = mid+s_*q*g-V(0, q*.35, 0); nn = unit(V(0, 1, 0)+d*.5+s_*g*.5); p = [o+V(0, l*.06, 0), tip, e]; c = [c0, c1, mix(c0, c1, .6)]; f = p if g < 0 else p[::-1]; m.f('foliage', f, c if g < 0 else c[::-1], [nn]*3)
def cascata(m):
    RK, MS = 0x74766f, 0x6a7a48; n = m.n(28, 104, 130); fronts = [-31.7, -29.2, -27.7, -20.7, -19.2, -17.7, -13.2, -11.7]     # just behind the water, step by step
    fw = lambda y: 4.4+5.4*(1-min(72, max(0, y))/72)
    def edge(a, y, zf):
        """The cliff's outline at a height: broad at the back and the sides, its face to the north where the water falls."""
        t = min(1, max(0, (y+12)/84)); c, s_ = math.cos(a), math.sin(a); ax = 45-27*t**1.25; zb = 40-17*t**1.5; zfr = -zf; ez = zb if s_ > 0 else zfr; g = (abs(c)**2.6+abs(s_)**2.6)**(-1/2.6); return V(c*ax*g, y, s_*ez*g)
    # Angles bunch where the falls are, so their channel is cut cleanly.
    A = []; 
    for i in range(n): u = i/n; A.append(-pi/2+tau*u-.55*math.sin(tau*u)*.9*.0+(-.72)*math.sin(tau*u)*.9)
    rows = []
    def row(y, zf, inset=0, amp=1.0, seed=0, lift=0):
        r = []
        for a in A:
            p = edge(a, y, zf); d = unit((p[0], 0, p[2])); w = fw(y); near = (1-min(1, max(0, (abs(p[0])-w-1.2)/7))) if p[2] < 0 else 0; keep = 1-near
            q = p-d*inset; b = nz((p[0]*.9, y*.55, p[2]*.9+7), 17, 3)*7.5+nz((p[0], y*1.4, p[2]), 5, 3)*2.2+abs(nz((p[0]*1.3, y*.2, p[2]*1.3), 4))*1.6; q = q+d*b*keep*amp*(1 if p[2] < 0 or 1 else 1)
            if near > 0 and p[2] < 0: q = V(p[0], y, (zf+(.3+.45*nz((p[0], y*.6, 3), 2.2, 3) if amp and m.q else 0))*near+q[2]*keep)
            r.append((q[0], y+lift*keep+(1.5*nz((p[0], y, p[2]), 6)*keep*amp if amp else 0), q[2]))
        return r
    nv = m.n(1, 3, 5); rows.append(row(-12, fronts[0]))
    for i, zf in enumerate(fronts):
        y0, y1 = 9*i, 9*(i+1); lo = -12 if i == 0 else y0
        for j in range(1, nv+1): y = lo+(y1-lo)*j/nv; rows.append(row(y-(.02 if j == nv else 0), zf, inset=0))
        if i < 7: rows.append(row(y1, fronts[i+1], inset=0, lift=.3))
    top = rows[-1]; c = V(0, 72, 6)
    def plate(q):
        r = []
        for p in top:
            v = V(*p); w = c+(v-c)*q; bank = min(1, max(0, (abs(w[0])-4.6)/3)); y = 71.9+bank*(.9+1.1*nz((w[0], 0, w[2]), 7)); r.append((w[0], y*(1-q**6)+v[1]*q**6 if bank else y, w[2]))
        return r
    rows += [plate(q) for q in ((.93, .8, .6, .4, .2) if m.q else (.8, .3))]+[[(0, 71.9, 6)]*n]
    def col(p, e, mt):
        if mt == 'moss': return C(mix(MS, 0x7d7a4c, .5+.5*nz(p, 4)), .9+.25*nz(p, 2))
        wet = max(0, 1-max(0, abs(p[0])-fw(p[1])*.9)/6) if p[2] < 0 else 0; return C(mix(mix(RK if m.q else mix(RK, 0x6c7050, .3), 0x363d3b, wet*(.82+.15*nz(p, 2))), MS, .75*(1-wet)*min(1, max(0, (e[1]-.3)/.4))), 1.0+.2*nz((p[0]*.6, p[1]*2.4, p[2]*.6), 6)-.18*max(0, nz((p[0], p[1]*.15, p[2]), 3)))
    grid(m, 'rock', rows, col, .3, split=lambda p, e: 'moss' if e[1] > .74+.05*nz(p, 5) and not (p[2] < 0 and abs(p[0]) < fw(p[1])+1.0) and not (p[1] > 70 and abs(p[0]) < 4.8) else None)
    # The water: four falls that spring clear of the ledges under them, each of several sheets with ragged edges that thin, part
    # and rejoin, the stream between them, strands that cling to the rock beside it, and foam where it all lands.
    R = random.Random(9); WH, BL = 0xe9f1f3, 0x93b4c0
    def sheet(path, wid, seed, nu, nv, bulge=.25, rough=.3, thin=0, white=.55):
        """A sheet of water down path(t) (its middle), wid(t) wide, frayed at both edges."""
        G = []
        for j in range(nv+1):
            t = j/nv; c = V(*path(t)); w = max(.03, wid(t)); L = [c[0]-w/2*(1+rough*nz((seed*7.3, t*5, 0), .8)+rough*.5*nz((seed*3, t*17, 4), 1)), c[0]+w/2*(1+rough*nz((seed*5.1, t*5, 9), .8)+rough*.5*nz((seed, t*17, 8), 1))]
            G.append([(L[0]+(L[1]-L[0])*i/nu, c[1]+(.25*nz((L[0]+i, seed, t*3), 1.3) if 0 < j < nv else 0), c[2]-bulge*math.sin(pi*i/nu)-.22*nz((i*1.7+seed, t*6, 2), 1), i/nu, t) for i in range(nu+1)])
        def cl(p): e = abs(p[3]*2-1); return C(mix(BL, WH, min(1, max(0, white+.35*p[4]-.55*e**3+.5*nz((p[0]*1.3, p[1]*.18, seed), 1)))), 1)
        if not m.q: white = 1.0
        def at(j, i): return V(*G[j][i][:3])
        def nrm(j, i): t_ = at(min(nv, j+1), i)-at(max(0, j-1), i); u = at(j, min(nu, i+1))-at(j, max(0, i-1)); n_ = unit(np.cross(u, t_)); n_ = -n_ if n_[2]-n_[1]*.8 > 0 else n_; return unit(n_+V(0, .15, 0))
        for j in range(nv):
            for i in range(nu):
                q = [(j, i), (j, i+1), (j+1, i+1), (j+1, i)]; p = [at(*k) for k in q]; nn = [nrm(*k) for k in q]; e = np.cross(p[2]-p[0], p[3]-p[1])
                if np.dot(e, nn[0]+nn[2]) < 0: q, p, nn = q[::-1], p[::-1], nn[::-1]
                m.f('falls', p, [cl(G[a_][b_]) for a_, b_ in q], nn)
    #        lip (y, z), out, foot, its width at the lip and the foot, where its middle is
    DROPS = [(72.35, -12, 3.1, 54.4, 6.0, 8.2, -.3, .3), (54.35, -18, 4.6, 27.4, 7.0, 10.6, .4, -.5), (27.35, -28, 2.9, 9.4, 9.4, 12.2, -.4, .4), (9.35, -32, 2.2, .3, 11.6, 15, .3, 0)]
    for f, (y0, z0, out, y1, w0, w1, x0, x1) in enumerate(DROPS):
        nr = m.n(2, 6, 8)
        for r in range(nr):
            u = (r+.5)/nr*2-1; own = R.uniform(-.25, .25); end = 1 if r % 3 != 2 or m.q == 0 else R.uniform(.7, .93); k_ = R.uniform(1.15, 1.7); ph = R.uniform(0, 6)
            path = lambda t, u=u, own=own, end=end: (x0+(x1-x0)*t+u*(w0+(w1-w0)*t**.7)*.5*(1-1/nr)+.35*nz((r*9+f, t*3, 0), 1)*t, y0+.1-(y0-y1)*(t*end)**1.0, z0+.5-(out+.5+own*t)*math.sqrt(t*end))
            wid = lambda t, k_=k_, ph=ph, end=end, r=r: (w0+(w1-w0)*t)/nr*k_*(1-.22*math.sin(t*7+ph)*min(1, t*4))*(1 if end == 1 else max(0, 1-(t/1.0)**5))*(1 if t < .5 or r % 2 else 1-.35*(t-.5)*2)
            sheet(path, wid, f*20+r, m.n(1, 3, 4), m.n(3, 12, 18), white=.45+.1*(r % 3))
    # The stream above, and along each ledge to the next lip.
    run = [((0, 72.35, 24), (-.3, 72.4, -11.4), 6.6, 4.8, .1)]+[((DROPS[i][7], DROPS[i][3]+.05, DROPS[i][1]-DROPS[i][2]+1.2), (DROPS[i+1][6], DROPS[i+1][0]+.1, DROPS[i+1][1]+.45), DROPS[i][5]*.95, DROPS[i+1][4]*1.05, .3) for i in range(3)]
    for i, (a_, b_, wa, wb, ro) in enumerate(run): a_, b_ = V(*a_), V(*b_); sheet(lambda t: tuple(a_+(b_-a_)*t+V(.5*nz((i*4, t*3, 1), 1)*math.sin(pi*t), 0, 0)), lambda t: wa+(wb-wa)*t, 90+i, m.n(1, 5, 7), m.n(2, 14 if i == 0 else 4, 20 if i == 0 else 6), bulge=0, rough=.16, white=.1 if i == 0 else .5)
    # Side strands, each its own way down the ledges.
    for s_, k0, k1, w, off in ((-1, 7, 3, .75, .9), (1, 6, 2, .95, 1.0), (-1, 3, 0, 1.1, .86)):
        if m.q == 0 and k1 != 2: continue
        for k in range(k0, k1-1, -1):
            ya, yb = 9*k+9+.12, 9*k+.12; za = fronts[k]; x = lambda y: s_*(fw(y)*off+.25*math.sin(y*.35)); zn = fronts[k-1] if k else za-1.5
            for h in range(m.n(1, 4, 5)):      # threads that start together at the lip and part on the way down, some spent before the foot
                fr = (h-1.5)/1.5 if m.q else 0; L = 1 if h in (1, 2) or m.q == 0 else .55+.3*((k*3+h*5) % 4)/3; tw = w*(.42 if h in (1, 2) else .26) if m.q else w
                sheet(lambda t: (x(ya+(yb-ya)*t)+w*fr*(.3+.75*t**.7)+.28*nz((k+h*3, t*4, s_), 1)*t, ya+(yb-ya)*t*L, za-.3-(.5+.12*(h % 3))*math.sqrt(t)), lambda t: tw*(1.15-.35*t+.25*math.sin(t*8+k+h*2))*(1 if L == 1 else 1-t**3), 40+k+h*31+(s_ > 0)*13+k1*50, m.n(1, 2, 2), m.n(1, 7, 10), bulge=.08, white=.12)
            if k > k1: sheet(lambda t: (x(yb), yb+.1, za-.5+(zn-za+.35)*t), lambda t: w*(1.9-.5*t), 70+k+k1*9, m.n(1, 3, 4), m.n(1, 3, 4), bulge=0, rough=.5, white=.1)
    # Foam at each landing: a low, broken heap, white in the middle and thinning to wet rock at its rim.
    def foam(x, y, z, rx, rz, h, seed):
        n_, k_ = m.n(8, 22, 32), m.n(2, 4, 6); rows = []
        for j in range(k_+1):
            q = 1-j/k_; rows.append([(x+math.cos(a)*rx*q*(1+.28*nz((math.cos(a)*2, seed, math.sin(a)*2), 1)), y+h*(1-q**1.6)*(1+.6*nz((math.cos(a)*q*4, seed+3, math.sin(a)*q*4), 1.2))-(.25 if j == 0 else 0), z+math.sin(a)*rz*q*(1+.28*nz((math.cos(a)*2, seed, math.sin(a)*2), 1))) for a in (-tau*i/n_ for i in range(n_))])
        grid(m, 'plain', rows, lambda p, e, *_: mix(0x9db6bd, 0xf7fbfc, min(1, max(0, 1.25-1.15*math.hypot((p[0]-x)/rx, (p[2]-z)/rz)**2+.35*nz(p, 1.0)))), .8, flip=True, split=lambda p, e: None)
    for i, (y0, z0, out, y1, w0, w1, x0, x1) in enumerate(DROPS): foam(x1, y1-.05, z0-out-.1, w1*.62, 1.7 if i < 3 else 3.4, .75 if i < 3 else 1.0, i*3+1)
    foam(-4.5, .2, -37.2, 3.2, 2.0, .35, 20); foam(4.2, .2, -37.6, 3.6, 2.2, .35, 24)
    # The plunge pool, its rim of broken wet stone; boulders that part the water at the lips.
    n_ = m.n(12, 36, 56); po = [(9.6*math.cos(a)*(1+.1*nz((math.cos(a)*2, 5, math.sin(a)*2), 1)), .12, -37.4+5.0*math.sin(a)*(1+.1*nz((math.cos(a)*2, 9, math.sin(a)*2), 1))) for a in (tau*i/n_ for i in range(n_))]
    for i in range(n_): m.f('water', [po[(i+1) % n_], po[i], (0, .12, -37.4)], [C(0x9fc3c6), C(0x9fc3c6), C(0xdcecee)], [V(0, 1, 0)]*3)
    wetr = lambda p, e: C(mix(0x3c433f, 0x59634a if e[1] > .8 else 0x565c56, .5+.5*nz(p, 1.3)), 1)
    for i in range(m.n(9, 34, 46)):
        a = math.pi*(1.0+(i+.5)/m.n(9, 34, 46)); r = R.uniform(.7, 1.9); x, z = 10.6*math.cos(a)*R.uniform(.97, 1.1), -37.2+5.4*math.sin(a)*R.uniform(.97, 1.06); z = max(z, -42.6); m.rock('rock', (x, R.uniform(-.35, .1), z), (r, r*.7, r*.85), m.n(0, 1, 2), wetr, seed=i+3, cuts=9, jit=.12, smooth=.15)
    for i, (x, y, z, r) in enumerate(((-3.3, 72.2, -11.6, 1.2), (3.0, 72.2, -11.3, 1.4), (-3.9, 54.2, -17.2, 1.5), (1.6, 54.2, -17.7, .9), (4.4, 54.1, -17.0, 1.3), (-5.2, 27.2, -27.1, 1.7), (-1.6, 27.2, -27.7, 1.0), (4.9, 27.2, -27.2, 1.5), (-6.2, 9.2, -31.4, 1.5), (2.6, 9.2, -31.8, 1.1), (6.4, 9.1, -31.2, 1.6), (-5.6, 54.1, -15.2, 1.1), (6.6, 27.1, -23.6, 1.6), (-7.2, 27.1, -24.4, 1.3))): m.rock('rock', (x, y, z), (r*1.1, r*.85, r), m.n(0, 1, 2), wetr, seed=i+60, cuts=10, jit=.13, smooth=.15) if m.q or r > 1.3 else None
    # Firs on the shoulders and the top.
    T = [(-14, 72, 4, 11), (-9, 72, 18, 16), (13, 72, 8, 13.5), (9.5, 72, 17, 12), (-13, 72, 12, 13)]+[(-19, 63, -4, 13.5), (-24, 54, -10, 11), (-27, 27, -18, 16), (-30, 9, -24, 13.5), (20, 60, 2, 11), (24, 50, -6, 12), (29, 34, -12, 14), (31, 18, -20, 12.5), (-34, 30, 2, 13), (33, 40, 10, 12), (-28, 52, 14, 12)]
    from mathutils import Vector as Ve
    F = [f for f in m.F if f[1] in ('rock', 'moss')]; vs, fs = [], []
    for f in F: b = len(vs); vs += [Ve(x) for x in f[2]]; fs.append(tuple(range(b, len(vs))))
    tr = BVHTree.FromPolygons(vs, fs)
    for i, (x, y, z, h) in enumerate(T+[(R.uniform(-1, 1)*30, 0, R.uniform(-8, 26), R.uniform(8, 14)) for _ in range(m.n(0, 12, 22))]):
        hit = tr.ray_cast(Ve((x, 95, z)), Ve((0, -1, 0)))
        if hit[0] is None or abs(x) < 6.5 or hit[0][1] < 2 or hit[1][1] < .35: continue
        fir(m, x, hit[0][1], z, h, h*.23, i)

def contain(m, x, y, z, c, L=12.2, H=2.55, Wd=2.5, ends=True):
    """A container along x: corrugated sides in a frame of posts and rails, its doors at one end."""
    c = C(mix(c, 0x8a8378, .16), m.r.uniform(.88, 1.04)); f = C(c, .82)
    if m.q < 2: m.box('containers', x+.04, x+L-.04, y+.05, y+H-.02, z+.04, z+Wd-.04, c, skip='y-'); 
    if m.q == 0: return
    if m.q == 1:       # frame, as slim proud rails on the long sides and the ends
        for z_, g in ((z, -1), (z+Wd, 1)):
            for y0, y1 in ((y, y+.17), (y+H-.12, y+H)): q = [(x, y0, z_), (x+L, y0, z_), (x+L, y1, z_), (x, y1, z_)]; m.f('plating', q[::g], f)
            for x0 in (x, x+L-.18): q = [(x0, y, z_), (x0+.18, y, z_), (x0+.18, y+H, z_), (x0, y+H, z_)]; m.f('plating', q[::g], f)
        for x_, g in ((x, 1), (x+L, -1)): q = [(x_, y, z), (x_, y, z+Wd), (x_, y+H, z+Wd), (x_, y+H, z)]; m.f('plating', q[::g], C(c, .94))
        return
    m.box('containers', x+.06, x+L-.06, y+.1, y+H-.03, z+.05, z+Wd-.05, c, skip='y-')
    for z0 in (z, z+Wd-.12):
        for y0, h in ((y, .16), (y+H-.12, .12)): m.box('plating', x, x+L, y0, y0+h, z0, z0+.12, f, skip='')
        for x0 in (x, x+L-.16): m.box('plating', x0, x0+.16, y, y+H, z0, z0+.12, f, skip='y-')
    for i in (1, 2): m.box('plating', x+L-.03, x+L+.012, y+.12, y+H-.1, z+.1+(i-1)*(Wd-.2)/2+.02, z+.1+i*(Wd-.2)/2-.02, C(c, .96))
def crane(m, x, trolley, load, load_c, load_y):
    """A ship-to-shore gantry: a portal on rails, a boom out over the ship with its stays, a trolley and its spreader."""
    T, W = 0x3c8486, 0xe4e1d8
    for z in (-13, 9):
        for s_ in (-1, 1):
            m.box('metalwork', x+s_*9-.85, x+s_*9+.85, 4.4, 39.8, z-.8, z+.8, T, bv=.12 if m.q > 1 else 0)
            if m.q:      # bogies: wheels in pairs under each corner
                m.box('metalwork', x+s_*9-2.6, x+s_*9+2.6, 3.55, 4.1, z-.45, z+.45, C(T, .7)); [m.rod('plain', (x+s_*9+w, 3.25, z-.3), (x+s_*9+w, 3.25, z+.3), .42, None, m.n(6, 12, 18), K) for w in (-2.1, -.9, .9, 2.1)]
        m.box('metalwork', x-10, x+10, 3.9, 5.3, z-1.0, z+1.0, C(T, .93), bv=.1 if m.q > 1 else 0); m.box('metalwork', x-9, x+9, 21, 22.4, z-.65, z+.65, T); 
        m.beam('metalwork', (x-8.6, 22, z), (x+8.6, 38.2, z), .7, .8, T) if z > 0 or m.q == 0 else [m.beam('metalwork', (x+s*8.6, 22.2, z), (x, 37.8, z), .6, .7, T) for s in (-1, 1)]
        m.box('metalwork', x-9, x+9, 37.6, 39.2, z-.7, z+.7, T)
    for s_ in (-1, 1):
        m.box('metalwork', x+s_*9-.75, x+s_*9+.75, 37.5, 39.8, -14, 10, T); m.box('metalwork', x+s_*9-.55, x+s_*9+.55, 20.9, 22.3, -12.4, 8.4, T); m.beam('metalwork', (x+s_*9, 22, 8.4), (x+s_*9, 37.8, -12.2), .55, .6, T) if m.q else None
        # The boom's twin girders, their walkway, the stays over the A-frame.
        m.box('metalwork', x+s_*1.75-.42, x+s_*1.75+.42, 39.9, 42.3, -58, 24, T, bv=.08 if m.q > 1 else 0)
        for z0 in (-13, 9): m.beam('metalwork', (x+s_*8.6, 39.7, z0*.98), (x+s_*1.1, 60.0, -9), .62, .62, T)
        for z0, y0 in ((-56, 42.3), (-34, 42.3), (22, 42.3)): m.rod('plain', (x+s_*1.6, y0, z0), (x+s_*1.15, 60.1, -9), .13 if m.q else .17, None, m.n(3, 5, 8), K, caps=(0, 0))
        if m.q:
            m.box('plain', x+s_*2.9-.45, x+s_*2.9+.45, 41.3, 41.36, -57, 23, 0x5a6168)
            for i in range(m.n(0, 17, 33)): z_ = -57+80*i/m.n(1, 16, 32); m.rod('plain', (x+s_*3.3, 41.36, z_), (x+s_*3.3, 42.4, z_), .035, None, 3 if m.q == 1 else 5, 0xd8b030, caps=(0, 0))
            for y_ in (41.9, 42.4): m.rod('plain', (x+s_*3.3, y_, -57), (x+s_*3.3, y_, 23), .035, None, 3 if m.q == 1 else 5, 0xd8b030, caps=(0, 0))
    if m.q:
        for i in range(12): z_ = -57+7.2*i; m.box('metalwork', x-1.4, x+1.4, 41.5, 42.0, z_-.25, z_+.25, T)
        nb = m.n(0, 9, 9)
        for i in range(9):       # a stair up one leg, in flights
            a, b = (0, 1) if i % 2 else (1, 0); y0 = 5.3+3.7*i; m.beam('plain', (x+10.2, y0, 7+2.4*a), (x+10.2, y0+3.7, 7+2.4*b), .7, .12, 0x5a6168); m.beam('plain', (x+10.55, y0+1, 7+2.4*a), (x+10.55, y0+4.7, 7+2.4*b), .04, .04, 0xd8b030); m.box('plain', x+9.8, x+10.6, y0+3.64, y0+3.7, 6.4 if b == 0 else 9.4, 7.0 if b == 0 else 10.0, 0x5a6168)
    m.box('metalwork', x-1.6, x+1.6, 59.6, 60.25, -9.5, -8.5, T); m.box('plating', x-3.5, x+3.5, 42.4, 47.2, 9, 19, W, bv=.15 if m.q else 0)
    if m.q: m.box('plain', x-3.7, x+3.7, 47.2, 47.4, 8.8, 19.2, 0x8f949a); [m.box('plain', x-3.54, x+3.54, 44.0+.45*i, 44.2+.45*i, 11, 14, 0x5a6168) for i in range(5)]; m.box('plain', x-1.2, x-.2, 42.4, 44.6, 8.94, 9.0, 0x3c8486)
    m.rod('metalwork', (x, 60.25, -9), (x, 60.35, -9), .1, .1, 5, K); m.box('glow-1.4', x-.35, x+.35, 60.3, 60.9, -9.35, -8.65, 0xff3030, bv=.1 if m.q else 0); m.halo('halo-1.4', (x, 60.6, -9), .03, 0xff2030); m.halo('halo', (x, 38.6, -55), .05, 0xf3dca8)
    if m.q: m.box('plain', x-.5, x+.5, 39.3, 39.7, -55.3, -54.7, K)
    # The trolley, the driver's cab under it, the falls and the spreader with its box.
    zt = trolley; m.box('plain', x-2.3, x+2.3, 38.4, 39.8, zt-2.5, zt+2.5, K, bv=.08 if m.q else 0); cz = zt+3
    m.box('plating', x+1.7, x+4.3, 35.2, 38.2, cz-1.5, cz+1.5, W, bv=.12 if m.q else 0); m.box('glow', x+1.85, x+4.15, 35.7, 37.4, cz-1.56, cz-1.5, 0x26384a); 
    if m.q: m.beam('metalwork', (x+2.2, 38.1, cz), (x+2.0, 39.4, cz-1), .3, .3, T); [m.box('plain', x+1.85+.766*i-.03, x+1.85+.766*i+.03, 35.7, 37.4, cz-1.6, cz-1.55, K) for i in range(4)]
    for s_ in (-1, 1):
        for g in (-1, 1): m.rod('plain', (x+s_*1.1, 38.4, zt+g*1.7), (x+s_*1.1, load_y+2.95, zt+g*3.4), .05 if m.q else .08, None, m.n(3, 4, 6), K, caps=(0, 0))
    m.box('plain', x-1.3, x+1.3, load_y+2.6, load_y+3.0, zt-6.2, zt+6.2, 0xd8a92c, bv=.04 if m.q else 0)
    with m.at(x, 0, zt, yaw=90): contain(m, -6.1, load_y, -1.25, load_c)
def molo(m):
    CON = 0x9c9991
    # The quay: its deck, a coping, a wall in panels weeping rust, fenders, bollards, the cranes' rails.
    nx, nz_ = m.n(1, 40, 70), m.n(1, 7, 12); m.quad('concrete', (-125, 2.8, 18), (125, 2.8, 18), (125, 2.8, -18), (-125, 2.8, -18), CON, nx, nz_, lambda p: C(CON, .98+.16*nz(p, 11)+.08*nz(p, 3)-.12*max(0, nz((p[0], 0, p[2]*3), 9))))
    m.quad('concrete', (125, -9, -18), (-125, -9, -18), (-125, 2.8, -18), (125, 2.8, -18), CON, nx, m.n(1, 4, 8), lambda p: C(mix(CON, 0x4c5145, min(1, max(0, (.6-p[1])/2.2))), .95+.12*nz((p[0], p[1]*.2, 0), 3)))
    m.box('concrete', -125, 125, -9, 2.8, -18, 18, C(CON, .92), skip='y+y-z-')
    if m.q:
        m.box('concrete', -125.1, 125.1, 2.75, 3.1, -18.15, -17.2, C(CON, 1.08), bv=.05); 
        for z in (-14.4, -11.6, 7.6, 10.4): m.box('plain', -124, 124, 2.8, 2.95, z-.06, z+.06, 0x5c5450, skip='y-')
        for z in (-15.6, 12.3): m.box('plain', -124, 124, 2.8, 2.815, z-.1, z+.1, 0xd0b040, skip='y-')
        for i in range(21): x = -115+11.5*i; m.box('concrete', x-1.4, x+1.4, -1.0, 2.8, -18.2, -18, C(CON, .9)); m.rod('rubber', (x-.75, 1.35, -18.5), (x+.75, 1.35, -18.5), .75, None, m.n(8, 14, 22), K); m.rod('rubber', (x-.76, 1.35, -18.5), (x-.755, 1.35, -18.5), .3, None, 8, 0x0c0d0f); [m.rod('plain', (x+g*.6, 2.7, -18.15), (x+g*.6, 1.9, -18.5), .035, None, 4, 0x6a4a38) for g in (-1, 1)]
        for i in range(20): x = -109.25+11.5*i; m.lathe if 0 else None; m.rod('plain', (x, 3.05, -17.2), (x, 3.7, -17.2), .3, .24, m.n(5, 10, 16), 0xc8a02c); m.rod('plain', (x, 3.62, -17.2), (x, 3.9, -17.2), .42, .36, m.n(5, 10, 16), 0xc8a02c)
        for i in range(5): x = -100+50*i; [m.box('plain', x+g*.25-.03, x+g*.25+.03, -4, 3, -18.1, -18.04, 0x7a6a40) for g in (-1, 1)]; [m.box('plain', x-.25, x+.25, -3.8+.4*j, -3.75+.4*j, -18.1, -18.05, 0x7a6a40) for j in range(16)]
    else: [m.box('plain', -115+11.5*i-.8, -115+11.5*i+.8, .2, 2.6, -18.65, -17.95, K) for i in range(21)]
    for x, y, z, c in BOXES: contain(m, x, y, z, c)
    # The lighting masts.
    for x in (-118, -8, 112):
        m.rod('metalwork', (x, 2.8, 14), (x, 33, 14), .36, .16, m.n(5, 10, 16), GY)
        if m.q: m.box('concrete', x-.8, x+.8, 2.8, 3.5, 13.2, 14.8, 0xd0a83c, bv=.08)
        m.box('plain', x-2, x+2, 33.2, 33.5, 13.5, 14.5, K)
        for i in range(m.n(1, 5, 5)): u = x-1.55+.775*i if m.q else x; w_ = .32 if m.q else 1.7; m.box('plain', u-w_, u+w_, 32.65, 33.25, 13.4, 13.75, K); m.box('glow-1.4', u-w_+.04, u+w_-.04, 32.7, 33.2, 13.3, 13.4, 0xfff0d0, skip='z+')
        m.halo('halo', (x, 33, 13), .07, 0xffe6b0)
    crane(m, -52, -34, 0, 0xb8503c, 17.0); crane(m, 38, -30, 0, 0x41709c, 24.0)
    ship(m)
def ship(m):
    """A feeder ship alongside, its bow to the east: a flared hull, a bulb, hatch coamings, the house aft and its funnel."""
    NV, RD, W = 0x2b3c52, 0x8a3a30, 0xe6e3da; zc = -29.5; n = m.n(12, 40, 68)
    def beam_(t, y):      # half-breadth at t along (0 stern, 1 stem) and height y
        full = 9.2; f = 1.0
        bow = .74+.10*min(1, max(0, (y+4)/14)); 
        if t > bow: e = (t-bow)/(1.0-bow); f = max(0, 1-e**1.9)**(.8)
        if t < .14: f = min(f, (.62 if y > 3 else .3+.32*max(0, (y+4)/7))+(1-(.62 if y > 3 else .3+.32*max(0, (y+4)/7)))*(t/.14)**.7)
        b = .9+.1*min(1, max(0, (y+4)/3)); return full*f*b
    deck = lambda t: 6.8+max(0, (t-.86)/.14)**1.0*3.4*(1 if t > .86 else 0)
    def P(t, y): x = -65+118*t; rake = max(0, t-.9)/.1; return x-rake*max(0, (6-y))*.45
    lv = [-4, -2, 0, 1.3] ; T = [i/n for i in range(n+1)]; T = [t+(.06*math.sin(2*pi*t)*-1 if 0 else 0) for t in T]
    for s_ in (-1, 1):
        def strip(ys, mat, c):
            for i in range(n):
                for y0, y1 in zip(ys, ys[1:]):
                    q = []
                    for t, y in ((T[i], y0), (T[i+1], y0), (T[i+1], y1), (T[i], y1)): Y = deck(t)+.9*(1 if 1 else 0) if y == 'd' else y; q.append((P(t, Y), Y, zc+s_*beam_(t, Y)))
                    m.f(mat, q if s_ > 0 else q[::-1], [C(c, .96+.12*nz((p[0], p[1]*.25, 0), 4)) for p in (q if s_ > 0 else q[::-1])])
        strip(lv if m.q else [-4, 1.3], 'hull', RD); strip([1.3, 1.75], 'hull', 0xe0ddd4) if m.q else None; strip([1.75 if m.q else 1.3, 4.2, 6.2, 'd'] if m.q else [1.3, 'd'], 'hull', NV)
        if m.q:      # the bulwark's inside and its cap
            for i in range(n):
                a, b = T[i], T[i+1]; q = [(P(t, deck(t)+.9), y, zc+s_*(beam_(t, deck(t)+.9)-.12)) for t, y in ((a, deck(a)-.1), (b, deck(b)-.1), (b, deck(b)+.9), (a, deck(a)+.9))]; m.f('plating', q[::-1] if s_ > 0 else q, 0xb0653c)
    for i in range(n):
        a, b = T[i], T[i+1]; q = [(P(t, deck(t)+.9), deck(t), zc+g*beam_(t, deck(t)+.9)) for t, g in ((a, 1), (b, 1), (b, -1), (a, -1))]; m.f('plating', q, 0x9a5a3e)
    yy = [-4, -1, 1.3, 4.2, 6.2, 7.7]; 
    for y0, y1 in zip(yy, yy[1:]): q = [(P(0, y), y, zc+g*beam_(0, y)) for y, g in ((y0, -1), (y0, 1), (y1, 1), (y1, -1))]; m.f('hull', q, RD if y1 <= 1.3 else NV)
    if m.q:
        m.rock('hull', (49.5, -2.2, zc), (4.2, 1.7, 1.6), m.n(1, 2, 3), RD, seed=2, cuts=0, jit=0, smooth=1)
        for s_ in (-1, 1): m.box('plain', 44.6, 45.5, 5.2, 6.6, zc+s_*5.0-.15, zc+s_*5.0+.15, 0x3a3d42)
        for i in range(8): x = -33+9.6*i if i < 7 else 41; m.box('plating', x-5.4+4, x+5.4-1.2, 6.8, 7.42, zc-7.0, zc+7.0, 0x8f4e38, skip='y-') if x < 34 else None
        for i in range(7): x = -39.3+13*i; [m.box('plain', x-.12, x+.12, 7, 12.4, zc+s_*8.35-.12, zc+s_*8.35+.12, 0x8a9096) for s_ in (-1, 1)] if x < 42 else None
        # Containers' lashing bridge at the bow, a breakwater, windlasses, the fore mast.
        m.box('plating', 40.3, 40.6, 8.2, 10.6, zc-5.0, zc+5.0, W); [m.rod('metalwork', (45.5, 9.7, zc+g*1.6-.6), (45.5, 9.7, zc+g*1.6+.6), .55, None, m.n(6, 12, 18), 0x4f7a5c) for g in (-1, 1)]
    m.rod('metalwork', (44, 8.4, zc), (44, 21, zc), .22, .13, m.n(4, 8, 12), W); m.halo('halo', (44, 21.3, -29.5), .025, 0xf3f3f3)
    # The house: decks with their galleries, the bridge and its wings, the funnel in the line's colours, a radar mast.
    ys = [7.2, 10.0, 12.9, 15.7, 18.3]
    m.box('plating', -57.5, -42.5, 6.8, 18.3, zc-7.75, zc+7.75, W)
    for i, y in enumerate(ys):
        if i and m.q: m.box('plating', -58.3, -41.7, y-.1, y+.08, zc-8.7, zc+8.7, C(W, .94)); [m.rod('plain', (-58.2, y+h_, zc+s_*8.6), (-41.8, y+h_, zc+s_*8.6), .03, None, 3 if m.q == 1 else 5, W, caps=(0, 0)) for s_ in (-1, 1) for h_ in (.55, 1.05)]; [m.rod('plain', (-58.2+2.05*j, y, zc+s_*8.6), (-58.2+2.05*j, y+1.05, zc+s_*8.6), .03, None, 3 if m.q == 1 else 5, W, caps=(0, 0)) for s_ in (-1, 1) for j in range(9)]
    for y in (10.3, 13.3, 16.0):
        nw = m.n(1, 7, 7)
        for j in range(nw): z0 = zc-6.4+12.8*(j+.5)/nw; w_ = .55 if m.q else 6.4; m.box('glow', -42.5, -42.44, y+.25, y+.95, z0-w_, z0+w_, 0x1d3044); m.box('plain', -42.49, -42.4, y+.16, y+.25, z0-w_-.05, z0+w_+.05, 0xb8b6ae) if m.q else None
        if m.q:
            for s_ in (-1, 1): [m.box('plain', -56+2.3*j-.4, -56+2.3*j+.4, y+.25, y+.95, zc+s_*7.75-.03, zc+s_*7.75+.03, 0x2a3a48) for j in range(6)]
    m.box('plating', -53.5, -43.5, 18.3, 21.5, zc-6.5, zc+6.5, W, bv=.1 if m.q else 0); m.box('plating', -49.0, -43.6, 18.3, 19.2, zc-9.75, zc+9.75, W); m.box('glow', -43.52, -43.42, 19.35, 20.75, zc-6.3, zc+6.3, 0x1f364e); m.box('plating', -53.8, -43.0, 21.5, 21.75, zc-6.9, zc+6.9, C(W, .92))
    if m.q:
        [m.box('plain', -43.44, -43.38, 19.3, 20.8, zc-6.3+1.4*j-.05, zc-6.3+1.4*j+.05, W) for j in range(10)]; [m.box('plain', -51+2.2*j-.75, -51+2.2*j+.75, 19.4, 20.7, zc+s_*6.5-.04, zc+s_*6.5+.04, 0x24384a) for s_ in (-1, 1) for j in range(4)]
        for s_ in (-1, 1): [m.rod('plain', (x, 20.2, zc+s_*z0), (x, 20.2, zc+s_*9.7), .03, None, 5, W) for x, z0 in ((-49, 6.5), (-43.7, 6.5))]
        # An orange lifeboat a side in its davits.
        for s_ in (-1, 1): m.rock('plating', (-53.0, 14.6, zc+s_*8.9), (3.3, 1.05, 1.05), m.n(1, 2, 3), 0xd9602c, seed=3, cuts=0, jit=.02, smooth=1); [m.beam('metalwork', (x, 13, zc+s_*7.8), (x, 16.2, zc+s_*8.9), .18, .2, W) for x in (-55, -51)]
    k = m.n(8, 20, 32)
    with m.at(-54.6+.6, 18.3, zc):
        E = lambda r, y: [(r*1.25*math.cos(tau*i/k), y, r*math.sin(tau*i/k)) for i in range(k)]
        for y0, y1, r0, r1, c in ((0, 4, 2.6, 2.45, 0x3c8486), (4, 5.6, 2.45, 2.4, W), (5.6, 7.0, 2.4, 2.3, 0x3c8486), (7.0, 7.4, 2.45, 2.4, K)):
            grid(m, 'plating', [E(r0, y0), E(r1, y1)], lambda p, *_: C(c), 1)
        m.poly('plain', E(2.4, 7.38), 0x15171a, flip=True)
        if m.q: [m.rod('plain', (a, 7.3, b), (a-.3, 8.3, b), .3, .28, 8, 0x3a3d42) for a, b in ((-.8, .7), (-.8, -.7), (.8, 0))]
    m.rod('metalwork', (-47, 21.7, zc), (-47, 31, zc), .22, .1, m.n(4, 8, 12), W); m.box('plain', -47.15, -46.85, 28.0, 28.35, zc-3, zc+3, W)
    if m.q: m.box('plain', -47.1, -46.6, 25.2, 25.45, zc-1.6, zc+1.6, W); m.rod('plain', (-47, 24.4, zc), (-47, 25.2, zc), .3, .2, 8, GY); m.rock('plain', (-50.5, 23.0, zc+3.5), (1.0, 1.15, 1.0), 2, W, cuts=0, jit=0, smooth=1); m.rod('plain', (-50.5, 21.7, zc+3.5), (-50.5, 22.2, zc+3.5), .4, .5, 10, W)
    # The gangways and the lines to the bollards.
    for x0, x1 in ((-64, -70), (44, 50)): m.rod('plain', (x0, 7.6, -22 if x0 < 0 else -23.0), (x1, 3.6, -17.6), .06 if m.q else .1, None, m.n(3, 5, 7), 0xc8b88a, caps=(0, 0))
    if m.q:
        for x0, x1, z0 in ((-63.5, -58, -22.2), (-60, -80, -21.5), (42, 34, -22.4), (46, 60, -24.4)): m.rod('plain', (x0, 7.6, z0), (x1, 3.6, -17.4), .05, None, 5, 0xc8b88a, caps=(0, 0))
        m.beam('plain', (-38, 7.7, -20.4), (-30.5, 3.2, -17.0), .9, .12, 0x9aa0a6); [m.beam('plain', (-38+g*0, 8.7, -20.4+g*.4), (-30.5, 4.2, -17.0+g*.4), .04, .04, 0xd8b030) for g in (-1, 1)]

PIV = [(165.5886, 93.9, -520.3701), (45.5881, 93.9, -260.3691), (5.5879, 93.9, -.3677), (45.5881, 93.9, 259.6333), (165.5886, 93.9, 469.6343)]
def secca(m):
    W, Y, GR = 0xe9ebe9, 0xd9ab2a, 0x8b9299; n = m.n(10, 24, 36)
    for i, ((cx, cz), pv) in enumerate(zip(((160, -520), (40, -260), (0, 0), (40, 260), (160, 470)), PIV)):
        ax = unit(V(pv[0]-cx, 0, pv[2]-cz)); yaw = 90+.0*i+math.degrees(math.atan2(ax[2], ax[0]))
        with m.at(cx, 0, cz):
            m.lathe('rust', [(3.55, -8, 0x4e5140), (3.55, -.6, 0x4e5140), (3.55, .9, 0x6e6a3c), (3.55, 2.2, Y), (3.55, 7.5, Y), (3.3, 8.3, Y), (3.3, 10.9, Y)], n, Y, crease=30)
            m.lathe('plating', [(3.3, 10.75), (5.0, 11.0), (5.12, 11.06), (5.12, 11.42), (5.0, 11.5), (2.9, 11.52)] if m.q else [(3.3, 11), (5.12, 11.1), (5.12, 11.5), (2.9, 11.5)], n, GR)
            railing(m, 'metalwork', 4.95, 11.5, 1.2, m.n(8, 18, 28), Y, t=.045)
            if m.q:
                for g in (-1, 1): m.rod('metalwork', (4.2, -4, g*.55), (4.2, 11.4, g*.55), .16, None, m.n(4, 8, 12), Y); [m.rod('metalwork', (3.4, y, g*.55), (4.2, y, g*.55), .1, None, 6, Y) for y in (1.5, 8)]
                for j in range(m.n(0, 28, 36)): y = -2+13.2*j/m.n(1, 28, 36); m.rod('metalwork', (4.05, y, -.35), (4.05, y, .35), .03, None, 4, Y, caps=(0, 0))
                m.box('plating', -4.4, -3.2, 11.5, 13.0, -.7, .7, 0x5e666e, bv=.05); m.rod('metalwork', (-2.6, 11.5, 3.2), (-2.6, 14.4, 3.2), .12, None, 8, Y); m.rod('metalwork', (-2.6, 14.4, 3.2), (-4.9, 15.2, 4.6), .1, .07, 8, Y)
            # The tower, its flanges and door.
            r = lambda y: 2.95-1.15*((y-11.5)/81)**1.15; k = m.n(2, 9, 14); m.lathe('metalwork', [(r(11.5+81*j/k), 11.5+81*j/k, C(W, .93+.07*j/k)) for j in range(k+1)], n, W, crease=60)
            if m.q:
                for y in (11.55, 36, 64): m.lathe('metalwork', [(r(y)+.01, y), (r(y)+.09, y+.04), (r(y)+.09, y+.26), (r(y)+.01, y+.3)], n, C(W, .9))
                P, N = mdrum(2.93, r); d = Op(-.5, .5, 11.9, 14.1, .6, 0); m.poly('plating', [P(u, v, -.05) for u, v in m.outline(d)], 0x8d959c); m.ring('metalwork', P, d, -.1, 0, -.09, 0, C(W, .9))
        # The nacelle, along the shaft: a rounded box with its cooler, hatch lines and a wind vane.
        with m.at(cx, 93.9, cz, yaw=yaw):
            z0, z1 = -4.1, 9.0; sec = lambda z, k_: [(k_*2.35*math.copysign(abs(math.cos(a))**.5, math.cos(a)), .15+k_*2.2*math.copysign(abs(math.sin(a))**.5, math.sin(a)), z) for a in [tau*j/m.n(8, 20, 28) for j in range(m.n(8, 20, 28))]]
            R_ = [(-4.1, .78), (-3.7, .93), (-2.6, 1), (3.5, 1), (7.6, .96), (8.7, .86), (9.1, .7)] if m.q else [(-4.1, .8), (-3, 1), (7.5, .97), (9.1, .7)]; grid(m, 'metalwork', [sec(z, k_) for z, k_ in R_], lambda p, *_: C(W, .93+.07*min(1, max(0, (p[1]+2)/3))), .9); m.poly('metalwork', sec(-4.1, .78)[::1], C(W, .9), flip=True) if 0 else m.poly('metalwork', sec(-4.1, .78)[::-1], C(W, .9)); m.poly('metalwork', sec(9.1, .7), C(W, .88))
            m.lathe if 0 else m.rod('metalwork', (0, -2.6, 0), (0, -1.9, 0), 1.85, 2.0, m.n(8, 20, 30), C(W, .92))
            m.box('plating', -1.8, 1.8, 2.3, 3.7, 6.2, 6.9, GR, bv=.06 if m.q else 0)
            if m.q: [m.box('plain', -1.75, 1.75, 2.45+.2*j, 2.52+.2*j, 6.12, 6.2, 0x4a5157) for j in range(6)]; m.box('plating', -1.3, 1.3, 2.3, 2.42, .2, 3.4, C(W, .85), bv=.03); m.rod('plain', (-1.2, 2.3, 5.2), (-1.2, 3.6, 5.2), .04, None, 5, GR); m.rod('plain', (1.2, 2.3, 5.2), (1.2, 3.5, 5.2), .04, None, 5, GR); m.beam('plain', (1.2, 3.5, 4.9), (1.2, 3.5, 5.7), .05, .16, GR)
        hx, hz = [(158.0051, -519.8712), (38.0046, -259.8702), (-1.9957, .1313), (38.0046, 260.1323), (158.0051, 470.1332)][i]
        if m.q: m.rod('plating', (hx, 95.9, hz), (hx, 96.4, hz), .16, None, 8, GR)
        with m.at(hx, 96.6, hz): m.lathe('glow-1.5', [(.22, -.3), (.3, -.2), (.28, .15), (0, .32)] if m.q else [(.3, -.3), (.3, .3), (0, .3)], m.n(5, 10, 16), 0xff3030)
        m.halo('halo-1.5', (hx, 96.8, hz), .04, 0xff2030)
        with m.named('rotor', pv):
            with m.at(pitch=-90): m.lathe('metalwork', [(2.0, -1.4), (2.15, -.9), (2.2, .2), (1.95, 1.1), (1.35, 1.95), (.6, 2.45), (0, 2.6)] if m.q else [(2.1, -1.4), (2.1, .5), (0, 2.5)], m.n(8, 20, 30), 0xf0f1ee, crease=70); m.poly('metalwork', [(2.0*math.cos(tau*j/10), -1.4, 2.0*math.sin(tau*j/10)) for j in range(10)], C(W, .8), flip=False)
            for b in range(3):
                c, s_ = math.cos(tau*b/3), math.sin(tau*b/3)
                with m.at(R=np.array([[c, -s_, 0], [s_, c, 0], [0, 0, 1.0]])): blade(m, W)
def blade(m, W):
    """A 45 m blade: round at its root, broad at a fifth of its span, thinning and untwisting to a swept tip with red bands."""
    ys = [1.4, 3.2, 5.5, 8.5, 12, 18, 24, 30, 34, 34.02, 38, 38.02, 42, 44.5, 46] if m.q else [1.4, 8.5, 34, 34.02, 46]; ys = sorted(ys+([6.8, 10, 15, 21, 27, 45.4] if m.q > 1 else [])); k = m.n(6, 12, 20); rows = []
    for y in ys:
        t = (y-1.4)/44.6; rd = max(0, 1-(y-1.4)/7.0); ch = float(np.interp(y, [1.4, 3.2, 9, 20, 34, 44, 46], [1.9, 2.1, 4.0, 2.9, 1.75, .9, .25])); th = float(np.interp(y, [1.4, 3.2, 9, 20, 34, 46], [.95, .9, .5, .3, .16, .05])); tw = math.radians(float(np.interp(y, [1.4, 9, 20, 34, 46], [16, 14, 6, 2, 0]))); row = []
        for i in range(k):
            a = tau*i/k; x, z = math.cos(a), math.sin(a); xa = x*ch/2+ch*.18*(1-rd); za = z*th*(1-.62*(1-rd)*max(0, x))*(1 if rd > .99 else 1); row.append((xa*math.cos(tw)-za*math.sin(tw), y, xa*math.sin(tw)+za*math.cos(tw)-.6*t*t))
        rows.append(row)
    grid(m, 'metalwork', rows, lambda p, *_: 0xc23f33 if 34.01 <= p[1] <= 38.001 or p[1] > 41.9 else W, .9, flip=False) if 0 else [grid(m, 'metalwork', rows[i:i+2], (lambda c: lambda p, *_: c)(C(0xb9402f) if (34.01 < (ys[i]+ys[i+1])/2 < 38) or ys[i] > 41.9 else C(W)), 1, flip=True) for i in range(len(rows)-1)]
    m.poly('metalwork', rows[-1], 0xb9402f, flip=True)
ALL = {'arco-rosso': arco, 'cascata-del-lago': cascata, 'molo-nuovo': molo, 'secca-wind-farm': secca}
