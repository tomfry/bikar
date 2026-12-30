#!/usr/bin/env python3
"""Paints the whole of the tractor's wheel discs red. adapt.py takes the shaded outer part of each disc for tyre by its dark colour,
which leaves the disc with a ragged edge. Plain Python, from the repository's root; run again, it changes nothing."""
AT = 'Content/Base/models/vehicles/tractor.obj'
lines = open(AT).read().split('\n'); vs = [i for i, l in enumerate(lines) if l.startswith('v ')]; v = [tuple(map(float, lines[i].split()[1:7])) for i in vs]
out, add, new, m, now, n = [], [], {}, '', '', 0
def use(name):
    global now
    if now != name: out.append('usemtl ' + name); now = name
for l in lines:
    if l.startswith('usemtl '): m = l.split()[1]; continue
    if not l.startswith('f '): out.append(l); continue
    c = [x.split('/') for x in l.split()[1:]]; p = [v[int(x[0]) - 1] for x in c]; r, g, b = (sum(q[k] for q in p) / len(p) for k in (3, 4, 5))
    if m == 'tyre' and r > 1.45 * max(g, b) and all(.95 < abs(q[0]) < 1.05 for q in p):
        for x, q in zip(c, p):
            k = 'v %g %g %g 0.74 0.74 0.74' % q[:3]
            if k not in new: new[k] = len(v) + len(add) + 1; add.append(k)
            x[0] = str(new[k])
        n += 1; use('paint'); out.append('f ' + ' '.join('/'.join(x) for x in c))
    else: use(m); out.append(l)
if n:
    i = max(i for i, l in enumerate(out) if l.startswith('v ')) + 1; open(AT, 'w').write('\n'.join(out[:i] + add + out[i:]))
print(n, 'faces painted')
