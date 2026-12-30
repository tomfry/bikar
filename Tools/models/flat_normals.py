#!/usr/bin/env python3
"""Shades the thinnest pipes flat: gives a face its own normal on every corner where one leans 55 degrees or more from it.
A pipe of three sides shaded round has normals 60 degrees off its faces, which draws it in light and dark stripes and turns it dark
from far off. For hard things' far versions (pipes, cables, rails); not for animals, plants or anything meant to look round.

    flat_normals.py [--write] <.obj>..."""
import math, os, sys
from tilt_normals import SKIP, dot, gather
LEAN = math.cos(math.radians(55))
def fix(path, write):
    lines = open(path).read().split('\n'); v, vn, add, new, m, n = [], [], [], {}, '', 0
    count = sum(l.startswith('vn ') for l in lines)
    for i, l in enumerate(lines):
        w = l.split('#')[0].split()
        if not w: continue
        if w[0] == 'v': v.append(tuple(map(float, w[1:4])))
        elif w[0] == 'vn': vn.append(tuple(map(float, w[1:4])))
        elif w[0] == 'usemtl': m = w[1]
        elif w[0] == 'f' and m.split('-')[0] not in SKIP:
            c = [x.split('/') for x in w[1:]]
            if any(len(x) < 3 or not x[2] or x[0][0] == '-' or x[2][0] == '-' for x in c): continue
            p = [v[int(x[0])-1] for x in c]; g = [0., 0., 0.]
            for a, b in zip(p, p[1:] + p[:1]): g[0] += (a[1]-b[1])*(a[2]+b[2]); g[1] += (a[2]-b[2])*(a[0]+b[0]); g[2] += (a[0]-b[0])*(a[1]+b[1])
            s = math.sqrt(dot(g, g))
            if s < 1e-10: continue
            d = [dot(g, vn[int(x[2])-1]) / s for x in c]
            if min(abs(e) for e in d) >= LEAN or abs(sum(d)) < .1: continue
            key = '%.3f %.3f %.3f' % tuple((1 if sum(d) > 0 else -1) * x / s for x in g)
            if key not in new: new[key] = count + len(add) + 1; add.append('vn ' + key)
            for x in c: x[2] = str(new[key])
            n += 1; lines[i] = 'f ' + ' '.join('/'.join(x) for x in c)
    if n and write:
        open(path + '.tmp', 'w').write('\n'.join(gather(lines, add))); os.replace(path + '.tmp', path)
    return n
if __name__ == '__main__':
    for f in [a for a in sys.argv[1:] if a != '--write']: print(fix(f, '--write' in sys.argv), 'faces', f)
