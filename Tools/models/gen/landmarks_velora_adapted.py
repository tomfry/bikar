"""Finishes the buildings Tools/models/adapt.py makes from other people's models (run after it, with Blender's Python):

  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -noaudio --python Tools/models/gen/landmarks_velora_adapted.py

Drops faces drawn twice or with no area; names the motel's painted steel, so materials.json can give it its picture, and
stands it on the ground; evens out the church roof's scan; and builds what they stand on where the ground slopes: stone
footings, steps to the doors, piles under the beach hut. Run it once on what adapt.py wrote."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from landmarks_velora_kit import *
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../Content/Base/models/buildings/'); ADDED = '# Added by landmarks_velora_adapted.py'

def church(m):
    p = [(3.88, -9.3), (-3.3, -9.42), (-3.92, 9.32), (3.45, 9.3)]
    m.footing('stone', p, 0x857f74, 0, cellar=[(3, 0)], vents=[(3, -5), (3, 5), (0, .3), (2, 0)], steps=[(1, -2.8, 1.1, 1, .04), (1, 3.75, .9, 1, -.1)], proud=.12, top=False)
    # The scan's walls end at its own ground, higher on one side than the other: made up in the same stone to meet them.
    foot = [[(-4, 1.7), (-3, 1.35), (-2, .95), (-1, .95), (0, 1.2), (1, 1.32), (2, 1.52), (3, 1.7), (4, 1.6)], [(-9.5, 1.5), (-9, 1.45), (-7, 1.1), (-5, .72), (-4, .5), (-1, .5), (1, .5), (5, .5), (9.5, .4)], [(-4, .4), (-3, .4), (-2, .45), (-1, .75), (2, .78), (4, .85)], [(-9.5, 1.45), (-9, 1.35), (-7, 1.05), (-3, 1.12), (-1, .88), (3, .74), (5, .88), (9.5, .8)]]
    for i in range(4):
        a, b = np.array(p[i]), np.array(p[(i+1) % 4]); j = 0 if i in (0, 2) else 1; l = np.linalg.norm(b-a); t = (b-a)/l; o_ = np.array((-t[1], t[0])); o_ = o_ if o_ @ a > 0 else -o_; xs, ys = zip(*foot[i])
        cuts = sorted({0, l, *[l*k/m.n(4, 24, 40) for k in range(m.n(4, 24, 40)+1)], *([(z-a[1])/t[1] for z in (-3.4, -2.2, 3.25, 4.25)] if i == 1 else [])}); q = lambda u: (a+t*u)
        for u, w in zip(cuts, cuts[1:]):
            c = q((u+w)/2)[1]
            if i == 1 and (-3.4 < c < -2.2 or 3.25 < c < 4.25): continue
            r = []
            for u_ in (u, w):
                h = float(np.interp(q(u_)[j], xs, ys))+.05*nz((u_, i, 3), .7); e = -.12 if u_ == 0 else .12 if u_ == l else 0; x = q(u_+e)+o_*.12; y = q(u_)-o_*.22; r.append((V(x[0], 0, x[1]), V(x[0], h, x[1]), V(y[0], h+.1, y[1])))
            K = [C(mix(0x857f74, 0xa09a8c, k), .95+.12*nz((u, k, i), 1.2)) for k in (0, .8, 1)]; f = [r[0][0], r[1][0], r[1][1], r[0][1]]; g = [r[0][1], r[1][1], r[1][2], r[0][2]]
            out = np.cross(f[1]-f[0], f[2]-f[0]) @ V(o_[0], 0, o_[1]) > 0; m.f('stone', f if out else f[::-1], [K[0], K[0], K[1], K[1]] if out else [K[1], K[1], K[0], K[0]]); m.f('stone', g if out else g[::-1], K[1])
def hut(m):
    # Piles under its frame, braced; steps down from the deck's gate to the sand.
    T = 0x8a7458; z_ = (-3.85, -1.6, 1.0, 3.6); n = m.n(4, 8, 12)
    for x in (-1.72, 1.72):
        for z in z_: m.rod('pile', (x, -3.2, z), (x, .02, z), .1, None, n, T)
        for a, b in zip(z_, z_[1:]): m.beam('pile', (x, -1.5, a), (x, -.12, b), .05, .13, C(T, .9)) if m.q else None
        m.box('pile', x-.05, x+.05, -.16, 0, -3.95, 3.75, T)
    for z in z_ if m.q else (): m.box('pile', -1.75, 1.75, -.3, -.15, z-.05, z+.05, C(T, .92)); m.beam('pile', (-1.72, -1.4, z), (1.72, -.35, z), .05, .13, C(T, .85))
    if m.q:
        for x in (-.55, .55): m.beam('pile', (x, .0, -4.0), (x, -1.9, -6.0), .05, .22, T)
        for i in range(8): m.box('pile', -.6, .6, -.23-.22*i, -.19-.22*i, -4.32-.232*i, -4.05-.232*i, C(T, 1.1-.05*(i % 2)), bv=.008)
    else: m.quad('pile', (-.6, -1.9, -6), (-.6, 0, -4), (.6, 0, -4), (.6, -1.9, -6), T)
def motel(m):
    p = [(17.66, 1.12), (-3.72, 1.12), (-3.72, -1.86), (-14.85, -1.86), (-16.85, 9.0), (-16.6, 12.4), (-8.45, 12.4), (-8.45, 9.6), (1.6, 9.6), (1.6, 13.3), (8.0, 13.3), (8.0, 9.6), (15.0, 9.6), (15.0, 7.4), (17.66, 7.4)]
    m.footing('skirt', p, 0xa8a49a, .02, vents=[(7, x) for x in (-6, -2.5)]+[(9, 4.8), (11, 11.5)], cellar=[(7, -.2)], proud=-.02, top=False)
BUILD = {'country-church': church, 'beach-hut': hut, 'motel': motel}

def tidy(name, lv):
    p = D+name+lv+'.obj'; L = open(p).read().split('\n'); again = any(l.startswith(ADDED) for l in L); 
    if again: raise SystemExit('Run Tools/models/adapt.py for '+name+' first: this has finished it already.')
    if 0: L = L[:next(i for i, l in enumerate(L) if l.startswith(ADDED))]
    V_, seen, out, dropped, steel, lines, sign = [], set(), [], 0, [], [], []; mat = None; Y = -.95 if name == 'motel' and not again else 0
    for l in L:
        q = l.split()
        if q[:1] == ['v']: V_.append(tuple(map(float, q[1:7])))
    roofs = roofline(V_, L) if name == 'country-church' and not again else {}
    vi, nn = 0, sum(l.startswith('vn ') for l in L); extra = []
    for l in L:
        q = l.split()
        if q[:1] == ['v']:
            v = roofs.get(vi, V_[vi]); vi += 1
            if Y or v is not V_[vi-1]: l = 'v %.4f %.4f %.4f %.3f %.3f %.3f' % (v[0], v[1]+Y, *v[2:6])
        if q[:1] == ['usemtl']: mat = q[1]
        if q[:1] == ['f']:
            I = [int(x.split('/')[0])-1 for x in q[1:]]; P = [np.array(V_[i][:3]) for i in I]; n = np.cross(P[1]-P[0], P[2]-P[0]); key = frozenset(tuple(round(float(c), 3) for c in x) for x in P)
            if n @ n < 1e-12 or key in seen or len(key) < 3: dropped += 1; continue
            seen.add(key); r, g, bl = (sum(V_[i][3+k] for i in I) for k in range(3)); c = sum(P)/len(P)
            ln = n/np.linalg.norm(n)
            if roofs and mat == 'slate' and ln[1] > .35 and abs(ln[0]) > .3 and c[1] > 2.6 and any(i in roofs for i in I): s_ = 1 if n[0] > 0 else 2; extra = roofs['n']; l = 'f '+' '.join('%s//%d' % (x.split('/')[0], nn+s_) for x in q[1:])
            if name == 'motel' and not again:
                if mat == 'plain' and g > 1.6*r and bl > 1.4*r and not (c[2] < -8 and c[0] < -5): steel.append(l); continue
                if c[2] < -1.95 and c[0] > -.5: lines.append(l); continue
                if c[2] < -8 and c[0] < -5: sign.append(('usemtl '+(mat if not (mat == 'plain' and g > 1.6*r and bl > 1.4*r) else 'steel'), l)); continue
        out.append(l)
    while out and not out[-1]: out.pop()
    if extra:
        i = max(i for i, l in enumerate(out) if l.startswith('vn '))+1; out[i:i] = ['vn %.4f %.4f %.4f' % tuple(x) for x in extra]
    if steel: out += ['usemtl steel']+steel
    if lines: out += ['usemtl drape']+lines
    if name in BUILD:
        m = Model(name, {'.far': 0, '': 1, '.hi': 2}[lv], ground=.0); BUILD[name](m); m.bake(); b = sum(l.startswith('v ') for l in out); nb = sum(l.startswith('vn ') for l in out); vs, ns, fs = [], [], []; last = None
        for _, mt, pts, c, nor, uv in sorted(m.F, key=lambda f: f[1]):
            if mt != last: fs.append('usemtl '+mt); last = mt
            for k in range(1, len(pts)-1):
                if np.linalg.norm(np.cross(pts[k]-pts[0], pts[k+1]-pts[0])) < 1e-6: continue
                t = []
                for j in (0, k, k+1): vs.append('v %.4f %.4f %.4f %.3f %.3f %.3f' % (*pts[j], *c[j])); ns.append('vn %.3f %.3f %.3f' % tuple(nor[j])); t.append(f'{b+len(vs)}//{nb+len(ns)}')
                fs.append('f '+' '.join(t))
        out += [ADDED+': its footing and steps.']+vs+ns+fs
    else: out += [ADDED+'.']
    if sign:       # the sign stands on its own ground: a `stand` part, about its foot
        PV = (-6.8, 0, -11.6); mv = {}; nv = sum(l.startswith('v ') for l in out); vs = []; fs = []; W_ = [l.split() for l in out if l.startswith('v ')]; last = None
        for mt, l in sorted(sign, key=lambda x: x[0]):
            if mt != last: fs.append(mt); last = mt
            t = []
            for x in l.split()[1:]:
                k = x.split('/')
                if k[0] not in mv: w = W_[int(k[0])-1]; mv[k[0]] = nv+len(vs)+1; vs.append('v %.4f %.4f %.4f ' % (float(w[1])-PV[0], float(w[2]), float(w[3])-PV[2])+' '.join(w[4:]))
                t.append('/'.join([str(mv[k[0]])]+k[1:]))
            fs.append('f '+' '.join(t))
        out += vs+['o stand', '# pivot %g %g %g' % PV]+fs
    n = sum(len(l.split())-3 for l in out if l.startswith('f ')); out[0] = out[0].rsplit(':', 1)[0]+f': {n} triangles.'
    open(p+'.tmp', 'w').write('\n'.join(out)+'\n'); os.replace(p+'.tmp', p); print('made', name+lv, n, 'triangles;', dropped, 'dropped;', len(steel), 'steel;', len(lines), 'lines')

def roofline(V_, L):
    """The church's slates evened out: the scan's humps drawn most of the way to each slope's plane, and its blotches to the slope's colour."""
    ids = set(); mat = None
    for l in L:
        q = l.split()
        if q[:1] == ['usemtl']: mat = q[1]
        if q[:1] == ['f'] and mat == 'slate':
            I = [int(x.split('/')[0])-1 for x in q[1:]]; P = [np.array(V_[i][:3]) for i in I]; n = np.cross(P[1]-P[0], P[2]-P[0]); l_ = np.linalg.norm(n)
            if l_ > 0 and n[1]/l_ > .35 and abs(n[0]/l_) > .3 and min(p[1] for p in P) > 2.6: ids |= {(i, n[0] > 0) for i in I}
    R = {}; N = []
    for side in (True, False):
        I = [i for i, s_ in ids if s_ == side]; X = np.array([V_[i][:3] for i in I]); C_ = np.array([V_[i][3:6] for i in I]); A = np.c_[X[:, 0], X[:, 2], np.ones(len(X))]; w = np.ones(len(X), bool)
        for _ in range(6): k, *_r = np.linalg.lstsq(A[w], X[w, 1], rcond=None); e = X[:, 1]-A@k; w = np.abs(e) < max(.12, 1.6*np.std(e[w]))
        nn = unit((-k[0], 1, -k[1])); N.append(nn); mean = np.median(C_, 0)
        for i, x, c, d, ok in zip(I, X, C_, e, w):
            if abs(d) > .8 or (i in R): continue
            y = x[1]-d*.8; q = mean+(c-mean)*.35; R[i] = (x[0], y, x[2], *q, 1 if side else -1)
    R['n'] = N; return R
if __name__ == '__main__':
    for name in ('beach-hut', 'country-church'):
        for lv in ('', '.far', '.hi'):
            if os.path.exists(D+name+lv+'.obj'): tidy(name, lv)
