"""Plain-Python mesh helpers for London's bridges, vehicles, boats and kit parts (gen/london_3_*.py).

Reads and writes Bikar's OBJ (AGENTS.md "Models"): metres, +x east, +y up, +z south. A mesh is a list of faces, each
(material, colour or per-corner colours, points, normals or None, uvs or None). Colours are sRGB 0-1.
"""
import math, os
import numpy as np
from london_3_tidy import tidy

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
MODELS = os.path.join(ROOT, 'Content', 'Maps', 'london', 'models')
CONTENT = os.path.join(ROOT, 'Content')


def rgb(h): return ((h >> 16 & 255) / 255, (h >> 8 & 255) / 255, (h & 255) / 255)
def shade(c, k): return tuple(min(1., max(0., x * k)) for x in c)
def mix(a, b, t): return tuple(x + (y - x) * t for x, y in zip(a, b))
def V(*p): return np.array(p, float)
def unit(a):
    n = np.linalg.norm(a)
    return a / n if n > 1e-12 else a * 0


class Mesh:
    def __init__(self): self.f = []          # (mat, [corner colours], [points], [normals]|None, [uvs]|None)

    def face(self, mat, col, pts, nor=None, uv=None):
        n = len(pts)
        cols = list(col) if isinstance(col, list) else [col] * n
        self.f.append((mat, cols, [np.asarray(p, float) for p in pts], nor, uv))

    def look(self, mat, col, pts, d, uv=None):
        """A flat face turned to look towards `d`."""
        pts = [np.asarray(p, float) for p in pts]
        cols = list(col) if isinstance(col, list) else [col] * len(pts)
        if np.dot(newell(pts), d) < 0: pts, cols, uv = pts[::-1], cols[::-1], uv[::-1] if uv else None
        self.f.append((mat, cols, pts, None, uv))

    def box(self, mat, col, c, x, y, z, skip='', foot=1.0):
        """A box about `c`: half extents along the vectors x, y, z. `skip` leaves out sides (+x -x +y -y +z -z as 'XxYyZz').
        `foot` darkens the corners at -y."""
        s = {'X': (x, y, z), 'x': (-x, z, y), 'Y': (y, z, x), 'y': (-y, x, z), 'Z': (z, x, y), 'z': (-z, y, x)}
        if np.dot(np.cross(x, y), z) < 0: s = {k: (a, c2, b) for k, (a, b, c2) in s.items()}
        for k, (n, a, b) in s.items():
            if k in skip: continue
            p = [c + n - a - b, c + n + a - b, c + n + a + b, c + n - a + b]
            cols = [shade(col, foot) if np.dot(q - c, y) < 0 else col for q in p] if foot != 1 else col
            self.face(mat, cols, p)

    def lathe(self, mat, col, foot, profile, n, axis=None, ref=None, smooth=True, cap=False, phase=0., cols=None, squash=(1, 1)):
        """A turned shape: `profile` is [(radius, height)...] from `foot` up `axis`. A radius step at one height is a hard edge."""
        up = unit(axis) if axis is not None else V(0, 1, 0)
        ref = V(1, 0, 0) if ref is None else ref
        a = unit(ref - up * np.dot(ref, up)); b = np.cross(up, a)
        d = [(a * math.cos(phase + 2 * math.pi * i / n) * squash[0] + b * math.sin(phase + 2 * math.pi * i / n) * squash[1]) for i in range(n)]
        sl = []
        for (r0, h0), (r1, h1) in zip(profile, profile[1:]):
            L = math.hypot(r1 - r0, h1 - h0); sl.append(((h1 - h0) / L, -(r1 - r0) / L) if L > 1e-9 else (1, 0))
        def nr(k, s):   # the normal at ring k, seen from band s: shared with the next band unless the edge is sharp
            t = [sl[s]] + [sl[j] for j in ((k - 1) if s == k else k,) if 0 <= j < len(sl) and sl[j][0] * sl[s][0] + sl[j][1] * sl[s][1] > .7]
            x = sum(q[0] for q in t); y = sum(q[1] for q in t); L = math.hypot(x, y) or 1; return x / L, y / L
        for s, ((r0, h0), (r1, h1)) in enumerate(zip(profile, profile[1:])):
            if abs(r0 - r1) < 1e-9 and abs(h0 - h1) < 1e-9: continue
            n0, n1 = nr(s, s), nr(s + 1, s)
            c0, c1 = (cols[s], cols[s + 1]) if cols else (col, col)
            for i in range(n):
                j = (i + 1) % n
                p = [foot + up * h0 + d[i] * r0, foot + up * h0 + d[j] * r0, foot + up * h1 + d[j] * r1, foot + up * h1 + d[i] * r1]
                N = [d[i] * n0[0] + up * n0[1], d[j] * n0[0] + up * n0[1], d[j] * n1[0] + up * n1[1], d[i] * n1[0] + up * n1[1]]
                c = [c0, c0, c1, c1]
                if r0 < 1e-6: p, N, c = [p[0], p[2], p[3]], [N[0], N[2], N[3]], [c0, c1, c1]
                elif r1 < 1e-6: p, N, c = p[:3], N[:3], c[:3]
                self.face(mat, c, p, [unit(q) for q in N] if smooth else None)
        if cap:
            r, h = profile[-1]
            self.face(mat, cols[-1] if cols else col, [foot + up * h + d[i] * r for i in range(n)], [up] * n if smooth else None)

    def tube(self, mat, col, a, b, r, n=6, r1=None, smooth=True, cap=False):
        d = b - a
        self.lathe(mat, col, a, [(r, 0), (r if r1 is None else r1, np.linalg.norm(d))], n, axis=d, ref=V(0, 1, 0) if abs(unit(d)[1]) < .9 else V(1, 0, 0), smooth=smooth, cap=cap)

    def sweep(self, mat, col, frames, section, closed=False, cols=None):
        """A section [(out, up)...] carried along frames [(point, out, up)...], flat-faced. Looks to the left of the section's run."""
        rows = [[p + o * x + u * y for x, y in section] for p, o, u in frames]
        m = len(section)
        for r0, r1 in zip(rows, rows[1:]):
            for i in range(m if closed else m - 1):
                j = (i + 1) % m
                c = cols[i] if cols else col
                self.face(mat, c, [r0[i], r1[i], r1[j], r0[j]])

    def add(self, other): self.f += other.f

    def flipcheck(self): pass

    def tris(self): return sum(len(f[2]) - 2 for f in self.f)

    def write(self, path, header, ndp=3, faceted=False, cdp=3):
        """Writes the OBJ: shared points, normals and uvs, a face a line. Degenerate and duplicate faces are dropped."""
        vi, ti, ni = {}, {}, {}; vl, tl, nl = [], [], []; order = []; groups = {}; seen = set(); count = 0
        num = lambda x, d: ('%.*f' % (d, x)).rstrip('0').rstrip('.') if d else '%d' % x
        z = lambda s: '0' if s in ('-0', '') else s
        for mat, cols, pts, nor, uv in self.f:
            c = []; last = None; game = mat.split('-')[0] in ('halo', 'light', 'lamplight', 'water', 'windows')
            for k, p in enumerate(pts):
                key = ' '.join(z(num(x, ndp)) for x in p)
                if key == last and not game: continue        # a halo's and a lamplight's corners all stand at one point
                last = key; c.append((key, k))
            if len(c) > 1 and c[0][0] == c[-1][0] and not game: c.pop()
            if len(c) < 3: continue
            q = [np.array([float(x) for x in key.split()]) for key, _ in c]
            if not game:
                if np.linalg.norm(newell(q)) < 2e-6: continue
                sk = (mat, frozenset(key for key, _ in c))
                if sk in seen: continue
                seen.add(sk)
            w = []
            for key, k in c:
                ck = key + ('' if min(cols[k]) > .994 else ' ' + ' '.join(z(num(x, cdp)) for x in cols[k]))       # white needs no saying
                if ck not in vi: vi[ck] = len(vl) + 1; vl.append(ck)
                s = str(vi[ck])
                t = n = ''
                if uv is not None:
                    tk = ' '.join(z(num(x, 4)) for x in uv[k])
                    if tk not in ti: ti[tk] = len(tl) + 1; tl.append(tk)
                    t = str(ti[tk])
                if nor is not None and not faceted:
                    nk = ' '.join(z(num(x, 2)) for x in nor[k])
                    if nk not in ni: ni[nk] = len(nl) + 1; nl.append(nk)
                    n = str(ni[nk])
                w.append(s + ('/' + t if t or n else '') + ('/' + n if n else ''))
            if mat not in groups: groups[mat] = []; order.append(mat)
            for i in range(1, len(w) - 1, 6): groups[mat].append('f ' + ' '.join(w[:1] + w[i:i + 7]))        # a face has at most 8 corners
            count += len(c) - 2
        with open(path + '.tmp', 'w') as f:
            f.write(''.join('# ' + h + '\n' for h in header) + '# %d triangles.\n' % count)
            f.write('\n'.join('v ' + v for v in vl) + '\n')
            if tl: f.write('\n'.join('vt ' + v for v in tl) + '\n')
            if nl: f.write('\n'.join('vn ' + v for v in nl) + '\n')
            for m in order: f.write('usemtl ' + m + '\n' + '\n'.join(groups[m]) + '\n')
        os.replace(path + '.tmp', path); count = tidy(path)
        return count


KEEP = ('halo', 'light', 'lamplight', 'glow', 'water', 'windows')


def weld(m, ax, tol=.008):
    """Quads that run on from one another along `ax`, flat and straight to `tol` metres and in one shade, made one."""
    key = lambda p: tuple(np.round(p, 3)); Q = {}; out = []; ends = {}
    for i, f in enumerate(m.f):
        if len(f[2]) != 4 or f[3] is not None or f[4] is not None or f[0].split('-')[0] in KEEP: continue
        P = f[2]; e = [abs(np.dot(unit(P[(k + 1) % 4] - P[k]), ax)) for k in range(4)]; k = 0 if e[0] + e[2] > e[1] + e[3] else 1
        if min(e[k], e[k + 2]) < .8: continue
        o = [k, (k + 1) % 4, (k + 2) % 4, (k + 3) % 4]
        if np.dot(P[o[1]] - P[o[0]], ax) < 0: o = o[2:] + o[:2]           # 0-1 runs forwards, 2-3 back
        q = Q[i] = ([P[x] for x in o], [np.array(f[1][x], float) for x in o]); ends.setdefault((f[0], key(q[0][0]), key(q[0][3])), []).append(i)
    dead = set(); new = {}
    line = lambda p, a, b: np.linalg.norm(np.cross(p - a, b - a)) / max(np.linalg.norm(b - a), 1e-9)
    for i in sorted(Q, key=lambda i: np.dot(Q[i][0][0], ax)):
        if i in dead: continue
        (a, b, c, d), (ca, cb, cc, cd) = Q[i]; n = unit(newell([a, b, c, d])); mid = []; mat = m.f[i][0]; dead.add(i)
        while True:
            j = next((x for x in ends.get((mat, key(b), key(c)), ()) if x not in dead), None)
            if j is None: break
            (_, b2, c2, _), (_, cb2, cc2, _) = Q[j]
            if np.dot(unit(newell(Q[j][0])), n) < .9998 or max(np.abs(cb2 - ca).max(), np.abs(cc2 - cd).max(), np.abs(cb - ca).max(), np.abs(cc - cd).max()) > .07: break
            if any(line(p, a, b2) > tol or line(q, d, c2) > tol for p, q in mid + [(b, c)]): break
            mid.append((b, c)); b, c = b2, c2; dead.add(j)
        new[i] = (mat, [tuple(x) for x in (ca, ca, cd, cd)] if mid else [tuple(x) for x in (ca, cb, cc, cd)], [a, b, c, d], None, None)
    m.f = [new.get(i, f) for i, f in enumerate(m.f) if i not in dead or i in new]


def tint(k):
    """A face's shade in tenths; a face of one shade that's nearly full is full (the light does the rest), so its corners say nothing."""
    if np.ptp(k) < .12: u = float(np.mean(k)); return np.full(len(k), 1. if u > .84 else round(u, 1))
    q = np.minimum(1, np.round(k, 1)); q[k > .94] = 1; return q


def economy(m, white=lambda mat: True, least=40, most=4):
    """Paints moved out of the corners into materials: each material's commonest colours become materials of their own (`-a`, `-b`...),
    their corners keeping only a grey shade, and none where it's full. The same picture in two thirds of the bytes.
    Returns {material: (the one it came from, its colour)}."""
    looks = {}; by = {}
    for i, f in enumerate(m.f):
        if f[0].split('-')[0] not in KEEP and f[0] not in KEEP: by.setdefault(f[0], []).append(i)
    for mat, ix in by.items():
        C = [np.array(m.f[i][1], float) for i in ix]; left = list(range(len(ix)))
        for name in 'abcdefgh'[:most]:
            hue = {}
            for j in left:
                c = C[j].mean(0); hue.setdefault(tuple(np.round(c / max(c.max(), .02), 1)), []).append(j)
            if not hue: break
            g = max(hue.values(), key=len)
            if len(g) < least: break
            B = np.array([C[j].mean(0) for j in g]); lum = B.mean(1); top = lum >= np.quantile(lum, .5); base = B[top].mean(0); base = base * min(1 / base.max(), max(1., np.quantile(np.concatenate([(C[j] @ base) / (base @ base) for j in g]), .93)))
            took = set()
            for j in left:
                k = C[j] @ base / (base @ base)
                if np.abs(C[j] - k[:, None] * base).max() < .035 and k.max() < 1.12:
                    q = tint(k); f = m.f[ix[j]]; m.f[ix[j]] = (mat + '-' + name, [(x, x, x) for x in q], f[2], f[3], f[4]); took.add(j)
            left = [j for j in left if j not in took]
            if took: looks[mat + '-' + name] = (mat, '#%02x%02x%02x' % tuple(int(round(min(1, x) * 255)) for x in base))
            if not took: break
    return looks


def newell(p):
    p = np.asarray(p, float); q = np.roll(p, -1, 0)
    return np.array([((p[:, 1] - q[:, 1]) * (p[:, 2] + q[:, 2])).sum(), ((p[:, 2] - q[:, 2]) * (p[:, 0] + q[:, 0])).sum(), ((p[:, 0] - q[:, 0]) * (p[:, 1] + q[:, 1])).sum()])


def read(text):
    m = Mesh(); v = []; t = []; n = []; mat = 'plain'; head = []
    for s in text.splitlines():
        p = s.split()
        if not p: continue
        if p[0] == 'v': v.append((np.array(list(map(float, p[1:4]))), tuple(map(float, p[4:7])) if len(p) > 6 else (1., 1., 1.)))
        elif p[0] == 'vt': t.append(tuple(map(float, p[1:])))
        elif p[0] == 'vn': n.append(np.array(list(map(float, p[1:4]))))
        elif p[0] == 'usemtl': mat = p[1]
        elif p[0] == '#': head.append(s[2:])
        elif p[0] == 'f':
            c = [(w.split('/') + ['', ''])[:3] for w in p[1:]]; g = lambda x, L: L[int(x) - 1 if int(x) > 0 else int(x)]
            m.f.append((mat, [g(x[0], v)[1] for x in c], [g(x[0], v)[0] for x in c], [g(x[2], n) for x in c] if c[0][2] else None, [g(x[1], t) for x in c] if c[0][1] else None))
    return m, head


def components(faces):
    """Splits a list of faces into runs that touch: faces sharing a corner (to a millimetre) with the same material."""
    par = list(range(len(faces)))
    def find(i):
        while par[i] != i: par[i] = par[par[i]]; i = par[i]
        return i
    at = {}
    for i, f in enumerate(faces):
        for p, c in zip(f[2], f[1]):
            k = (f[0], tuple(np.round(c, 2)), tuple(np.round(p, 3)))
            if k in at: par[find(i)] = find(at[k])
            else: at[k] = i
    out = {}
    for i, f in enumerate(faces): out.setdefault(find(i), []).append(f)
    return list(out.values())


def corners(faces):
    return np.array(sorted({tuple(np.round(p, 4)) for f in faces for p in f[2]}))
