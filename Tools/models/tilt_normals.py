#!/usr/bin/env python3
"""Tilts a corner's normal (`vn`) that points past its face's plane, or nearly, back to the side the face shows.
Bikar turns a normal to the side you see, pixel by pixel, so a face whose corners disagree about which side is out is drawn with
a hard line across it. Each such corner keeps the way it leans, at 80 degrees from the face at most; nothing else changes.

    tilt_normals.py [--write] [--backup FOLDER] <folder or .obj>..."""
import math, os, shutil, sys
SKIP = {'leaves', 'sway', 'halo', 'light', 'lamplight', 'drape', 'flutter', 'falls', 'water', 'windows', 'board', 'screen'}
LEAST = math.cos(math.radians(80)); FLAT = math.sqrt(1 - LEAST * LEAST)
def dot(a, b): return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]
def gather(lines, add=()):
    """All the file's `vn` in one block (in order, so their numbers hold) before its first face, `add` after them."""
    at = next(i for i, l in enumerate(lines) if l.startswith(('vn ', 'f ')))
    return [l for l in lines[:at]] + [l for l in lines[at:] if l.startswith('vn ')] + list(add) + [l for l in lines[at:] if not l.startswith('vn ')]
def fix(path, write, backup):
    text = open(path).read()
    if '\nvn ' not in text: return 0
    lines = text.split('\n'); v, vn, faces, m = [], [], [], ''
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
            if s > 1e-10: faces.append((i, c, [x/s for x in g], [dot([x/s for x in g], vn[int(x[2])-1]) for x in c], s))
    way = 1 if sum(sum(f[3]) * f[4] for f in faces) >= 0 else -1; new, add, n = {}, [], 0
    for i, c, g, d, _ in faces:
        t = sum(d); s = (1 if t > 0 else -1) if abs(t) > .5 else way
        if min(s*x for x in d) >= LEAST - .02: continue
        for x, e in zip(c, d):
            if s*e >= LEAST - .02: continue
            r = [a - e*b for a, b in zip(vn[int(x[2])-1], g)]; k = math.sqrt(dot(r, r))
            q = [s*b*LEAST + a/k*FLAT for a, b in zip(r, g)] if k > .05 else [s*b for b in g]
            key = '%.3f %.3f %.3f' % tuple(q)
            if key not in new: new[key] = len(vn) + len(add) + 1; add.append('vn ' + key)
            x[2] = str(new[key]); n += 1
        lines[i] = 'f ' + ' '.join('/'.join(x) for x in c)
    if n and write:
        if backup: to = os.path.join(backup, os.path.relpath(path)); os.makedirs(os.path.dirname(to), exist_ok=True); shutil.copy2(path, to)
        lines = gather(lines, add)
        open(path + '.tmp', 'w').write('\n'.join(lines)); os.replace(path + '.tmp', path)
    return n
if __name__ == '__main__':
    a = sys.argv[1:]; write = '--write' in a; a = [x for x in a if x != '--write']; backup = None
    if '--backup' in a: i = a.index('--backup'); backup = a[i+1]; del a[i:i+2]
    files = [os.path.join(d, f) for x in a if os.path.isdir(x) for d, _, fs in os.walk(x) for f in fs if f.endswith('.obj')] + [x for x in a if not os.path.isdir(x)]
    r = {f: fix(f, write, backup) for f in sorted(files)}; hit = {f: n for f, n in r.items() if n}
    print(f"{len(files)} files read; {sum(hit.values())} corners {'tilted' if write else 'to tilt'} in {len(hit)}")
    if '-v' in os.environ.get('SHOW', ''): [print(n, f) for f, n in sorted(hit.items(), key=lambda x: -x[1])[:25]]
