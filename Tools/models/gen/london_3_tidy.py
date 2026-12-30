"""Leaves out an OBJ's flat (arealess) and doubled faces, by its written points: the last step of the london_3 scripts."""
import os


def tidy(path):
    P, out, seen, n, cut = [], [], set(), 0, 0; mat = ''
    for l in open(path).read().split('\n'):
        if l.startswith('v '): P.append(tuple(map(float, l.split()[1:4])))
        elif l.startswith('usemtl '): mat = l[7:]
        elif l.startswith('f ') and mat.split('-')[0] not in ('halo', 'light', 'lamplight'):
            w = l.split()[1:]; c = [P[int(x.split('/')[0]) - 1] for x in w]; keep = [i for i in range(len(c)) if c[i] != c[i - 1]]; w, c = [w[i] for i in keep], [c[i] for i in keep]
            parts = []
            for i in range(1, len(c) - 1):
                a, b = [[c[k][q] - c[0][q] for q in range(3)] for k in (i, i + 1)]; x = (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]); parts.append(sum(q * q for q in x) ** .5 / 2 > 2e-7)
            faces = [w] if parts and all(parts) else [[w[0], w[i + 1], w[i + 2]] for i, ok in enumerate(parts) if ok]
            for f in faces:
                q = [[f[0], f[i], f[i + 1]] for i in range(1, len(f) - 1)]; k = [frozenset(P[int(x.split('/')[0]) - 1] for x in t) for t in q]
                for w in ([f] if not any(x in seen for x in k) else [t for t, x in zip(q, k) if x not in seen]): out.append('f ' + ' '.join(w)); n += len(w) - 2
                seen.update(k)
            continue
        if l.startswith('f '): n += len(l.split()) - 3
        out.append(l)
    import re
    t = '\n'.join(out); t = re.sub(r'(?m)^(# (?:[\w.-]+: )?)\d+ triangles\.$', lambda m: m[1] + '%d triangles.' % n, t, count=0)
    open(path + '.tmp', 'w').write(t); os.replace(path + '.tmp', path); return n
