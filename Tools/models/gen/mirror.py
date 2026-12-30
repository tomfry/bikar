#!/usr/bin/env python3
"""A model turned left for right (x to -x), for what stands on the other side of a road: mirror.py <base model> <its new name>.
Every version of it (full, far, detailed) and its materials.json entries. Run it again after the first is made again."""
import json, os, sys
BASE = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'Content', 'Base'))


def neg(t): return t[1:] if t.startswith('-') else ('0' if float(t) == 0 else '-' + t)


def mirror(src, dst, name, new):
    out = []
    for i, line in enumerate(open(src)):
        t = line.split()
        if i == 1: line = f'# Made from {name} by Tools/models/gen/mirror.py: change that one.\n'
        elif t[:1] in (['v'], ['vn']): line = ' '.join([t[0], neg(t[1])] + t[2:]) + '\n'
        elif t[:2] == ['#', 'pivot']: line = ' '.join(['# pivot', neg(t[2])] + t[3:]) + '\n'
        elif t[:1] == ['f']: line = ' '.join(['f', t[1]] + t[:1:-1]) + '\n'
        elif i == 0: line = line.replace(name, new)
        out.append(line)
    with open(dst, 'w') as f: f.writelines(out)


if __name__ == '__main__':
    name, new = sys.argv[1:3]
    for d, _, files in os.walk(os.path.join(BASE, 'models')):
        for f in files:
            if f.split('.')[0] == name and f.endswith('.obj'):
                mirror(os.path.join(d, f), os.path.join(d, new + f[len(name):]), name, new); print(new + f[len(name):])
    # materials.json: an entry a line, in the order of their names (as `encoded` writes it).
    def key(l): return l.split('"')[1] if l.startswith('    "') else None
    p = os.path.join(BASE, 'materials.json'); lines = open(p).read().split('\n'); at = [i for i, l in enumerate(lines) if key(l)]
    own = [lines[i].rstrip(',') for i in at if not key(lines[i]).startswith(new + '/')]
    own = sorted(own + [l.replace(f'"{name}/', f'"{new}/', 1) for l in own if key(l).startswith(name + '/')], key=key)
    s = '\n'.join(lines[:at[0]] + [',\n'.join(own)] + lines[at[-1] + 1:]); json.loads(s)
    with open(p, 'w') as f: f.write(s)
