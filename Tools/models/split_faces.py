#!/usr/bin/env python3
"""Splits the faces Bikar's reader can't take as they are into triangles, by ear clipping: those of more than 8 corners (it
refuses the whole file) and concave ones (it fans every face from its first corner, which spills outside a concave one).
Run it on whatever a generator or Blender wrote, last of all.

    split_faces.py [--write] [--backup FOLDER] <folder or .obj>...

Everything else in the files stays as it is. Without --write it only counts, and exits 1 if there's anything to split."""
import os, shutil, sys

def sub(a, b): return [a[i] - b[i] for i in range(3)]
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def dot(a, b): return sum(x*y for x, y in zip(a, b))
def total(ts): return [sum(t[i] for t in ts) for i in range(3)]
def fan(p): return [cross(sub(p[k], p[0]), sub(p[k+1], p[0])) for k in range(1, len(p)-1)]

def spills(p):
    """Whether a fan from the first corner has a triangle facing the other way."""
    ts = fan(p); s = total(ts); a = dot(s, s) ** .5
    return a > 1e-6 and any(dot(t, s) / a < min(-.01 * a, -1e-4) for t in ts)

def ears(p):
    n = total(fan(p)); left, out = list(range(len(p))), []
    while len(left) > 3:
        best = None
        for k in range(len(left)):
            a, b, c = left[k-1], left[k], left[(k+1) % len(left)]
            turn = dot(cross(sub(p[b], p[a]), sub(p[c], p[b])), n)
            if turn <= 0: continue
            def inside(q): return all(dot(cross(sub(p[v], p[u]), sub(q, p[u])), n) >= -1e-12 for u, v in ((a, b), (b, c), (c, a)))
            if any(inside(p[q]) and p[q] not in (p[a], p[b], p[c]) for q in left if q not in (a, b, c)): continue
            shape = turn / max(max(dot(d, d) for d in (sub(p[b], p[a]), sub(p[c], p[b]), sub(p[a], p[c]))), 1e-12)
            if best is None or shape > best[0]: best = (shape, k)
        if best is None:  # only corners in a line are left: drop the one that adds the least
            k = min(range(len(left)), key=lambda k: abs(dot(cross(sub(p[left[k]], p[left[k-1]]), sub(p[left[(k+1) % len(left)]], p[left[k]])), n)))
        else: k = best[1]
        out.append((left[k-1], left[k], left[(k+1) % len(left)])); del left[k]
    return out + [tuple(left)]

def fix(path, write, backup):
    v, out, many, concave, off = [], [], 0, 0, 0
    for line in open(path):
        w = line.split('#')[0].split()
        if w[:1] == ['v']: v.append([float(x) for x in w[1:4]])
        if w[:1] == ['f'] and len(w) > 4:
            c = w[1:]; p = [v[i-1] if i > 0 else v[i] for i in (int(x.split('/')[0]) for x in c)]
            if len(c) > 8 or spills(p):
                ts = ears(p); s = total(fan(p)); whole = dot(s, s) ** .5
                parts = sum(dot(x, x) ** .5 for x in (cross(sub(p[b], p[a]), sub(p[c_], p[a])) for a, b, c_ in ts))
                fanned = sum(dot(x, x) ** .5 for x in fan(p))
                if len(c) > 8: many += 1
                elif parts < .98 * fanned: concave += 1
                else: out.append(line); continue  # a twisted face, not a concave one: no split is better than the fan
                if abs(parts - whole) > .02 * whole + 1e-4: off += 1; print(f'  {path}:{len(out)+1} area {whole/2:.4f} -> {parts/2:.4f} m2, {len(c)} corners')
                out += ['f %s %s %s\n' % tuple(c[i] for i in t) for t in ts]; continue
        out.append(line)
    if (many or concave) and write:
        if backup:
            to = os.path.join(backup, os.path.relpath(path)); os.makedirs(os.path.dirname(to), exist_ok=True); shutil.copy2(path, to)
        open(path + '.tmp', 'w').writelines(out); os.replace(path + '.tmp', path)
    return many, concave, off

if __name__ == '__main__':
    a = sys.argv[1:]; write = '--write' in a; a = [x for x in a if x != '--write']; backup = None
    if '--backup' in a: i = a.index('--backup'); backup = a[i+1]; del a[i:i+2]
    files = [os.path.join(d, f) for x in a if os.path.isdir(x) for d, _, fs in os.walk(x) for f in fs if f.endswith('.obj')] + [x for x in a if not os.path.isdir(x)]
    r = [fix(f, write, backup) for f in sorted(files)]
    print(f"{len(files)} files read; {sum(1 for x in r if x[0] or x[1])} {'split' if write else 'to split'}: {sum(x[0] for x in r)} faces over 8 corners, {sum(x[1] for x in r)} concave; {sum(x[2] for x in r)} whose area changed")
    sys.exit(0 if write or not any(x[0] or x[1] for x in r) else 1)
