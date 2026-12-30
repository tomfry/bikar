#!/usr/bin/env python3
"""Puts an arch's lettering in a part of its own, `words`, so the ride can leave it out and write its own (a route's name, a climb's, a
sprint's). Nothing else changes, and a map that places the arch still shows it.   arch_words.py [--write] <arch>.obj...
Run it last on arch-roll-out, arch-flamme-rouge, arch-king-of-the-hill and arch-sprint (full, .hi, .far) whenever they're generated again."""
import sys
def half(y):        # the banner's half width, less its edge line
    t = [(3.95, 4.31), (4.2, 4.07), (4.5, 3.75), (4.8, 3.38), (5.1, 2.92), (5.3, 2.56), (5.5, 2.13)]
    for (a, p), (b, q) in zip(t, t[1:]):
        if a <= y <= b: return p+(q-p)*(y-a)/(b-a)-.4
    return -1
def run(path, write):
    L = open(path).read().rstrip('\n').split('\n')
    if 'o words' in L: print(path.split('/')[-1], 'has its words already'); return
    if any(l.startswith('o ') for l in L): sys.exit(path+': has parts already')
    V = [tuple(map(float, l.split()[1:4])) for l in L if l.startswith('v ')]; m = ''; keep = []; words = {}; n = 0; box = []
    for l in L:
        if l.startswith('usemtl '): m = l.split()[1]
        if l.startswith('f '):
            p = [V[int(x.split('/')[0])-1] for x in l.split()[1:]]
            if m != 'frame' and all(.028 < abs(v[2]) < .04 and v[1] < 5.2 and abs(v[0]) < half(v[1]) for v in p) and len({v[2] > 0 for v in p}) == 1:
                words.setdefault(m, []).append(l); n += 1; box += p; continue
        keep.append(l)
    print(path.split('/')[-1], n, 'faces of lettering', {k: len(v) for k, v in words.items()}, 'x %.2f..%.2f y %.2f..%.2f' % (min(v[0] for v in box), max(v[0] for v in box), min(v[1] for v in box), max(v[1] for v in box)))
    # a `usemtl` left with no faces goes
    out = [l for i, l in enumerate(keep) if not (l.startswith('usemtl ') and (i+1 == len(keep) or keep[i+1].startswith('usemtl ')))]
    out += ['o words', '# pivot 0 0 0'] + [x for k, v in words.items() for x in ['usemtl '+k]+v]
    if write: open(path, 'w').write('\n'.join(out)+'\n')
if __name__ == '__main__':
    for a in sys.argv[1:]:
        if a != '--write': run(a, '--write' in sys.argv)
