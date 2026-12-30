#!/usr/bin/env python3
"""Puts whole sails, lines and lashings on yacht-sailing.obj. Thinning tears slits in the jib and drops most of the rigging.
Plain Python; run it after vehicles_fix.py's mend, from the repository's root. yacht-rig.obj holds the new parts. A file that
already has them is left alone."""
import collections, math, os
AT = 'Content/Base/models/boats/yacht-sailing.obj'; RIG = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'yacht-rig.obj'); DONE = '# Sails and rigging by Tools/models/gen/yacht_rig.py.'
def load(path):
    v, vn, F, m = [], [], [], ''
    for l in open(path):
        w = l.split('#')[0].split()
        if not w: continue
        if w[0] == 'v': v.append(tuple(map(float, w[1:])))
        elif w[0] == 'vn': vn.append(tuple(map(float, w[1:])))
        elif w[0] == 'usemtl': m = w[1]
        elif w[0] == 'f': F.append((m, [(v[int(a) - 1], vn[int(b) - 1]) for a, b in (x.split('//') for x in w[1:])]))
    return F
def groups(F):
    """Faces joined corner to corner."""
    root = {}
    def find(a):
        root.setdefault(a, a)
        while root[a] != a: root[a] = root[root[a]]; a = root[a]
        return a
    for _, f in F:
        k = [tuple(round(x, 3) for x in p[:3]) for p, _ in f]
        for b in k[1:]: root[find(k[0])] = find(b)
    g = collections.defaultdict(list)
    for q in F: g[find(tuple(round(x, 3) for x in q[1][0][0][:3]))].append(q)
    return g.values()
def off(p, a, b):
    """How far p is from the line between a and b."""
    d = [y - x for x, y in zip(a, b)]; t = max(0, min(1, sum((x - y) * z for x, y, z in zip(p, a, d)) / sum(z * z for z in d)))
    return math.dist(p[:3], [x + t * z for x, z in zip(a, d)])
def write(path, name, head, F):
    F = sorted(F, key=lambda q: q[0]); V, NN, out, m = {}, {}, [], None
    for mat, f in F:
        if mat != m: out.append('usemtl ' + mat); m = mat
        out.append('f ' + ' '.join('%d//%d' % (V.setdefault('v ' + ' '.join('%g' % x for x in p), len(V) + 1), NN.setdefault('vn ' + ' '.join('%g' % x for x in n), len(NN) + 1)) for p, n in f))
    t = sum(len(f) - 2 for _, f in F)
    open(path, 'w').write('\n'.join([f'# {name}: {t} triangles.'] + head + [DONE] + list(V) + list(NN) + out) + '\n'); print(name, t, 'triangles')
def start(path):
    if DONE in open(path).read(): print('already rigged:', path); return None
    return [l.rstrip('\n') for l in open(path) if l.startswith('#') and 'triangles' not in l], load(path)
if __name__ == '__main__':
    rig = load(RIG); lines = []; full = start(AT); far = start(AT.replace('.obj', '.far.obj'))
    for q in groups([q for q in rig if q[0] == 'plain']):
        p = [c[0][:3] for f in q for c in f[1]]; a = p[0]; b = max(p, key=lambda x: math.dist(a, x)); a = max(p, key=lambda x: math.dist(b, x))
        if len(q) == 4 and math.dist(a, b) > .5: lines.append((a, b))
    if full:
        keep = [q for q in full[1] if q[0] not in ('plain', 'paint-sail')]
        for q in groups([q for q in full[1] if q[0] == 'plain']):
            p = [c[0][:3] for f in q for c in f[1]]; n = sum(len(f[1]) - 2 for f in q); span = max(math.dist(p[0], x) for x in p)
            if not ((n <= 40 or span > .8) and any(all(off(x, a, b) < .06 for x in p) for a, b in lines)) and not (max(x[1] for x in p) > 9 and span > 3): keep += q
        write(AT, 'yacht-sailing', full[0], keep + rig)
    if far: write(AT.replace('.obj', '.far.obj'), 'yacht-sailing.far', far[0], [q for q in far[1] if q[0] != 'paint-sail'] + [q for q in rig if q[0] == 'paint-sail'])
