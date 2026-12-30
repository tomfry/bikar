#!/usr/bin/env python3
"""People off their feet, for the scenes by the road: the crowd's own (Content/Base/models/people), sat on a rug or knelt at a
job. Each is one of people.py's, its joints bent and its parts put together, in the same materials (so a scene tints them as
it does the others), with the same versions. Run it again after people.py: `python3 people_posed.py [names...]`."""
import os, sys
from math import sin, cos, radians
PEOPLE = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../Content/Base/models/people'))
# Heights of the joints (metres, on their feet) and how far each is bent, in degrees: a thigh and a shin forward from hanging
# straight down, the body and the head forward from upright, the upper arm and forearm forward from
# hanging, the foot against its shin.
SIT = dict(hip=.86, knee=.47, thigh=110, shin=78, body=-12, head=10, arm=(34, 40), fore=(66, 74))
KNEEL = dict(hip=.86, knee=.47, thigh=8, shin=-82, toe=-62, body=30, head=16, arm=(30, 46), fore=(58, 72))
POSED = {
    'man-sitting': ('man', SIT, 'A man sat on the ground'), 'woman-sitting': ('woman', SIT, 'A woman sat on the ground'),
    'man-kneeling': ('man', KNEEL, 'A man knelt at a job'), 'woman-kneeling': ('woman-perm', KNEEL, 'A woman knelt at a job'),
}


def smooth(t): t = max(0, min(1, t)); return t * t * (3 - 2 * t)


def turn(p, about, deg):
    """Round the x axis through `about` (y, z): what hangs down swings forward, to -z."""
    a = radians(deg); y, z = p[1] - about[0], p[2] - about[1]
    return (p[0], about[0] + y * cos(a) - z * sin(a), about[1] + y * sin(a) + z * cos(a))


def pose(p, n, part, pivots, K, k):
    """A corner and its normal, bent: `k` is how tall this one is against the joints' measures."""
    hip, knee = (K['hip'] * k, .0), (K['knee'] * k, .0); steps = []
    side = 0 if part and part.endswith('left') else 1
    if part and part.startswith('forearm'): steps.append((pivots[part][1:], K['fore'][side] - K['arm'][side]))
    if part and ('arm-' in part): steps.append((pivots['arm-' + part.split('-')[1]][1:], K['arm'][side] + K['body']))
    if part == 'head': steps.append((pivots['head'][1:], -K['head']))
    if part is None and p[1] < hip[0] + .08 * k:
        if K.get('toe') and p[1] < .13 * k: steps.append(((.09 * k, .02), K['toe'] * smooth((.13 * k - p[1]) / (.06 * k))))
        if p[1] < knee[0] + .07 * k: steps.append((knee, (K['shin'] - K['thigh']) * smooth((knee[0] + .07 * k - p[1]) / (.14 * k))))
        w = smooth((hip[0] + .08 * k - p[1]) / (.16 * k)); steps.append((hip, K['thigh'] * w - K['body'] * (1 - w)))
    else: steps.append((hip, -K['body']))
    for about, deg in steps: p = turn(p, about, deg); n = turn(n, (0, 0), deg)
    return p, n


def read(path):
    V, T, N, F, piv, part, mat = [], [], [], [], {}, None, None
    for l in open(path):
        a = l.split()
        if not a: continue
        if a[0] == 'v': V.append(tuple(map(float, a[1:])))
        elif a[0] == 'vt': T.append(tuple(a[1:]))
        elif a[0] == 'vn': N.append(tuple(map(float, a[1:])))
        elif a[0] == 'o': part = a[1]; piv[part] = (0, 0, 0)
        elif a[:2] == ['#', 'pivot']: piv[part] = tuple(map(float, a[2:5]))
        elif a[0] == 'usemtl': mat = a[1]
        elif a[0] == 'f': F.append((part, mat, [tuple(int(x) if x else 0 for x in (c + '//').split('/')[:3]) for c in a[1:]]))
    return V, T, N, F, piv


def write(name, src, K, note, level):
    V, T, N, F, piv = read(f'{PEOPLE}/{src}{level}.obj')
    head = piv.get('head') or next((p for k, p in piv.items() if k == 'head'), (0, 1.5, 0)); k = head[1] / 1.50
    out, low = [], 9
    for part, mat, C in F:
        o = piv.get(part, (0, 0, 0)); Q = []
        for v, t, n in C:
            p = tuple(V[v - 1][i] + o[i] for i in range(3)); m = N[n - 1] if n else (0, 1, 0)
            p, m = pose(p, m, part, piv, K, k); low = min(low, p[1]); Q.append((p, V[v - 1][3:], T[t - 1] if t else None, m if n else None))
        out.append((mat, Q))
    fmt = lambda x, d=4: ('%.*f' % (d, x)).rstrip('0').rstrip('.') if abs(x) > 1e-5 else '0'
    v, vt, vn, L, tris, last = {}, {}, {}, [], 0, None
    for mat, Q in sorted(out, key=lambda f: f[0]):
        if mat != last: L.append('usemtl ' + mat); last = mat
        tris += len(Q) - 2; c = []
        for p, col, t, n in Q:
            a = str(v.setdefault(' '.join([fmt(p[0]), fmt(p[1] - low), fmt(p[2])] + [fmt(x) for x in col]), len(v) + 1))
            a += '/' + (str(vt.setdefault(' '.join(t), len(vt) + 1)) if t else ''); a += '/' + str(vn.setdefault(' '.join(fmt(x, 3) for x in n), len(vn) + 1)) if n else ''
            c.append(a.rstrip('/'))
        L.append('f ' + ' '.join(c))
    open(f'{PEOPLE}/{name}{level}.obj', 'w').write('\n'.join([f'# {name}{level}: {tris} triangles. {note} ({src}).', '# Written by Tools/models/gen/people_posed.py from people.py\'s: change it there.']
        + ['v ' + x for x in v] + ['vt ' + x for x in vt] + ['vn ' + x for x in vn] + L) + '\n')
    return tris


if __name__ == '__main__':
    for name, (src, K, note) in POSED.items():
        if sys.argv[1:] and name not in sys.argv[1:]: continue
        print(f'{name:16s}', *[write(name, src, K, note, l) for l in ('', '.hi', '.far')])
