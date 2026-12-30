#!/usr/bin/env python3
"""How many metres one copy of the window picture covers, across and up, on a model's lighter versions against its full one: they should
match (within 0.8 to 1.25), or a far tower's lit windows are huge at night.   window_scale.py <folder>...   (exits 1 if any don't)"""
import math, os, sys
def median(x):
    x.sort(); h = sum(w for _, w in x)/2; t = 0
    for v, w in x:
        t += w
        if t >= h: return v
def scale(path):
    """(metres a copy across, up, square metres of windows) of the `windows` faces, by area."""
    V, T, m, A, B = [], [], '', [], []
    for l in open(path):
        w = l.split()
        if not w: continue
        if w[0] == 'v': V.append(tuple(map(float, w[1:4])))
        elif w[0] == 'vt': T.append(tuple(map(float, w[1:3])))
        elif w[0] == 'usemtl': m = w[1]
        elif w[0] == 'f' and m.split('-')[0] == 'windows':
            c = [x.split('/') for x in w[1:]]
            if len(c[0]) < 2 or not c[0][1]: continue
            for i in range(1, len(c)-1):
                p, q, r = (V[int(x[0])-1] for x in (c[0], c[i], c[i+1])); a, b, d = (T[int(x[1])-1] for x in (c[0], c[i], c[i+1]))
                e, f = [y-x for x, y in zip(p, q)], [y-x for x, y in zip(p, r)]; du, dv, eu, ev = b[0]-a[0], b[1]-a[1], d[0]-a[0], d[1]-a[1]; k = du*ev-dv*eu
                n = math.dist((0, 0, 0), (e[1]*f[2]-e[2]*f[1], e[2]*f[0]-e[0]*f[2], e[0]*f[1]-e[1]*f[0]))/2
                if abs(k) < 1e-12 or n < 1e-6: continue
                A.append((math.dist((0, 0, 0), [(x*ev-y*dv)/k for x, y in zip(e, f)]), n)); B.append((math.dist((0, 0, 0), [(y*du-x*eu)/k for x, y in zip(e, f)]), n))
    return (median(A), median(B), sum(w for _, w in A)) if A else None
if __name__ == '__main__':
    bad = n = 0; every = '-a' in sys.argv
    for root in [a for a in sys.argv[1:] if a != '-a']:
        for d, _, fs in os.walk(root):
            for f in sorted(fs):
                for lv in ('.far.obj', '.mid.obj', '.distant.obj', '.hi.obj', '-far.obj'):
                    full = os.path.join(d, f[:-len(lv)]+'.obj')
                    if not f.endswith(lv) or not os.path.exists(full): continue
                    a, b = scale(full), scale(os.path.join(d, f))
                    if not a and not b: continue
                    n += 1
                    if not a or not b: print('only in one' if every else '', f if every else '', end='\n' if every else ''); continue
                    r = b[0]/a[0], b[1]/a[1]
                    if not all(.8 <= x <= 1.25 for x in r): bad += 1; print(f'{f:52s} across x{r[0]:.2f} up x{r[1]:.2f}   full {a[0]:.1f} x {a[1]:.1f} m a copy, {a[2]:.0f} m2; this {b[0]:.1f} x {b[1]:.1f} m, {b[2]:.0f} m2')
    print(f'{n} versions with windows, {bad} out of scale'); sys.exit(bad > 0)
