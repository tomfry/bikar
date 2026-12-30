#!/usr/bin/env python3
"""Gives a building's far version the lights of its full one.

Each pane of a full model lies inside one of the window picture's 256 windows, lit at night or dark. A far version's faces cover many
panes at once, so one lit window would be a panel storeys high. This makes every such face dark (the unlit window nearest its
own colour by day) and lays the full model's own lit panes over it, a hand's breadth out: the same lights in the same places.

    lit_panes.py [--write] [--textures FOLDER] [--room TRIANGLES] [--fins] <name>.obj...     (the full models; writes <name>.far.obj)

--fins narrows each pane to what shows of it past the full model's fins (the US embassy, the Walkie-Talkie). FOLDER holds window-wall.png and window-wall-lit.png. Run it last, after the far version is built; it takes its own panes out first."""
import math, os, struct, sys, zlib
MARK = '# lit-panes'; OUT = .2; LIMIT = 5000; GAME = {'halo', 'light', 'lamplight', 'leaves', 'sway', 'flutter', 'water', 'drape', 'board', 'screen', 'glow'}
def png(path):
    d = open(path, 'rb').read(); i = 8; z = b''
    while i < len(d):
        n, k = struct.unpack('>I4s', d[i:i+8]); b = d[i+8:i+8+n]; i += 12+n
        if k == b'IHDR': W, H, bits, ct, _, _, il = struct.unpack('>IIBBBBB', b); assert bits == 8 and ct in (2, 6) and not il, path
        elif k == b'IDAT': z += b
    c = {2: 3, 6: 4}[ct]; raw = zlib.decompress(z); s = W*c; prev = bytearray(s); rows = []
    for y in range(H):
        f = raw[y*(s+1)]; r = bytearray(raw[y*(s+1)+1:(y+1)*(s+1)])
        for x in range(s):
            a = r[x-c] if x >= c else 0; b = prev[x]; q = prev[x-c] if x >= c else 0
            if f == 1: r[x] = (r[x]+a) & 255
            elif f == 2: r[x] = (r[x]+b) & 255
            elif f == 3: r[x] = (r[x]+(a+b)//2) & 255
            elif f == 4: p = a+b-q; pa, pb, pc = abs(p-a), abs(p-b), abs(p-q); r[x] = (r[x]+(a if pa <= pb and pa <= pc else b if pb <= pc else q)) & 255
        rows.append(r); prev = r
    return lambda u, v: tuple(rows[min(H-1, int(v % 1*H))][min(W-1, int(u % 1*W))*c+k] for k in range(3))
def dot(a, b): return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
def normal(p):
    g = [0., 0., 0.]
    for a, b in zip(p, p[1:]+p[:1]): g[0] += (a[1]-b[1])*(a[2]+b[2]); g[1] += (a[2]-b[2])*(a[0]+b[0]); g[2] += (a[0]-b[0])*(a[1]+b[1])
    s = math.sqrt(dot(g, g)); return ([x/s for x in g], s/2) if s > 1e-9 else (None, 0)
def mean(x): return [sum(c)/len(x) for c in zip(*x)]
def read(lines):
    V, C, T, N, F, W, m, piv = [], [], [], [], [], [], '', (0, 0, 0)
    def out(c, n):       # which side is out: the file's own normals, where it gives them
        k = [N[int(x[2])-1] for x in c if len(x) > 2 and x[2]]; return not k or dot(n, [sum(z) for z in zip(*k)]) >= 0
    for i, l in enumerate(lines):
        w = l.split()
        if not w: continue
        if w[0] == 'v': V.append(tuple(map(float, w[1:4]))); C.append(' '.join(w[4:7]))
        elif w[0] == 'vt': T.append(tuple(map(float, w[1:3])))
        elif w[0] == 'vn': N.append(tuple(map(float, w[1:4])))
        elif w[0] == 'o': piv = (0, 0, 0)
        elif l.startswith('# pivot'): piv = tuple(map(float, w[2:5]))
        elif w[0] == 'usemtl': m = w[1]
        elif w[0] == 'f' and m.split('-')[0] not in GAME and m != 'windows':
            p = [tuple(a+b for a, b in zip(V[int(x.split('/')[0])-1], piv)) for x in w[1:]]; n, a = normal(p)
            if n and a > .5:
                if not out([x.split('/') for x in w[1:]], n): p, n = p[::-1], [-x for x in n]
                W.append(dict(p=p, n=n, slim=slim(p, a), col=C[int(w[1].split('/')[0])-1]))
        elif w[0] == 'f' and m == 'windows':
            c = [x.split('/') for x in w[1:]]; p = [tuple(a+b for a, b in zip(V[int(x[0])-1], piv)) for x in c]; n, a = normal(p); d = c
            if n and not out(c, n): d, p, n = c[::-1], p[::-1], [-x for x in n]
            if n: F.append(dict(i=i, c=c, p=p, n=n, a=a, t=[T[int(x[1])-1] for x in d], col=[C[int(x[0])-1] for x in d]))
    mid = mean(V); side = [dot(f['n'], [a-b for a, b in zip(mean(f['p']), mid)]) > 0 for f in F if abs(f['n'][1]) < .5]
    if side and sum(side) < len(side)*.4:        # glass built facing in: turn it round
        for f in F:      # (sloping glass, a roof's say, by its own side)
            if abs(f['n'][1]) > .15 and dot(f['n'], [a-b for a, b in zip(mean(f['p']), mid)]) > 0: continue
            f['p'], f['t'], f['col'], f['n'] = f['p'][::-1], f['t'][::-1], f['col'][::-1], [-x for x in f['n']]
    return V, T, F, W
def seen(g, W):
    """How much of a pane shows past the full model's fins and frames, from ahead and 45 degrees either side (0 to 1)."""
    n = g['n']; q = mean(g['p']); k = math.hypot(n[0], n[2]) or 1; a = [n[2]/k, 0, -n[0]/k]; hit = tot = 0
    near = [f for f in W if any(math.dist(x, q) < 12 for x in f['p'])]
    for c in g['p']:
        o = [x+(y-x)*.6+z*.02 for x, y, z in zip(q, c, n)]
        for t in (-1, 0, 1):
            d = [x+t*y for x, y in zip(n, a)]; tot += 1
            for f in near:
                m = dot(d, f['n'])
                if abs(m) < 1e-6: continue
                e = dot(f['n'], [x-y for x, y in zip(f['p'][0], o)])/m
                if .01 < e < 12 and inside([x+e*y for x, y in zip(o, d)], f['p'], f['n'], 0): hit += 1; break
    return 1-hit/tot
def lin(c): return c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4
def srgb(c): return c*12.92 if c <= .0031308 else 1.055*c**(1/2.4)-.055
def slim(p, a): return 2*a/max(math.dist(x, y) for x, y in zip(p, p[1:]+p[:1])) < 3.2      # a bar or a frame, up to 1.6 m wide
def one_cell(f): return all(max(t[k] for t in f['t'])-min(t[k] for t in f['t']) <= 1/16+1e-6 for k in (0, 1))
def inside(q, p, n, slack=.6):
    s = [dot(n, [e1[1]*e2[2]-e1[2]*e2[1], e1[2]*e2[0]-e1[0]*e2[2], e1[0]*e2[1]-e1[1]*e2[0]]) / max(1e-9, math.dist(a, b)) for a, b in zip(p, p[1:]+p[:1]) for e1, e2 in [([y-x for x, y in zip(a, b)], [y-x for x, y in zip(a, q)])]]
    return min(s) > -slack
def match(host, uv, day):
    """The pane's own colour that makes it look by day as what it lies on does (at night its light is the picture's alone)."""
    c = [float(x) for x in (host['col'][0] if isinstance(host['col'], list) else host['col']).split()] or [1, 1, 1]; at = day(*mean(host['t'])) if 't' in host else (255, 255, 255)
    return ' '.join('%.3f' % srgb(min(1, lin(x)*lin(h/255)/max(.002, lin(d/255)))) for x, h, d in zip(c, at, day(*uv)))
def run(full, day, lit, write, room, fins):
    far = full[:-4]+'.far.obj'; lines = open(far).read().rstrip('\n').split('\n')
    if MARK in lines: lines = lines[:lines.index(MARK)]
    is_lit = lambda uv: max(lit(*uv)) > 30
    V, T, F, W = read(lines); _, _, G, GW = read(open(full).read().split('\n')); had = sum(len(l.split())-3 for l in lines if l.startswith('f '))
    big = sorted(x['a'] for x in G)[len(G)//2]; cells = {}; vt = []; nvt = len(T); dark = 0
    shade = lambda f: sum(day(*mean(f['t']))); usual = sorted(shade(f) for f in G if one_cell(f)) or [0]; usual = usual[len(usual)//2]
    for f in F:            # the far faces that light up as one, and are bigger than a pane: dark; and one blind across several storeys: glass
        if not one_cell(f): continue
        uv = mean(f['t']); pale = f['a'] > 4*big and shade(f) > 1.5*usual
        if not is_lit(uv) and not pale: continue
        fu, fv = uv[0]*16 % 1, uv[1]*16 % 1; k = (round(uv[0]*16, 2), round(uv[1]*16, 2), pale); want = day(*uv) if not pale else [usual/3]*3
        if k not in cells: cells[k] = min((sum((a-b)**2 for a, b in zip(day((i+fu)/16, (j+fv)/16), want)), i, j) for i in range(16) for j in range(16) if not is_lit(((i+fu)/16, (j+fv)/16)))[1:]
        i, j = cells[k]; du, dv = i-math.floor(uv[0]*16), j-math.floor(uv[1]*16)
        if not du and not dv: continue
        pass
        for x, t in zip(f['c'], f['t']): vt.append('vt %.5g %.5g' % (t[0]+du/16, t[1]+dv/16)); x[1] = str(nvt+len(vt))
        lines[f['i']] = 'f '+' '.join('/'.join(x) for x in f['c']); dark += 1; f['t'] = [(t[0]+du/16, t[1]+dv/16) for t in f['t']]
    panes = []; lost = raised = 0
    for g in G:
        if not one_cell(g) or not is_lit(mean(g['t'])): continue
        q = mean(g['p']); best = None
        for some in F, W:      # on the far version's glass, or else on its wall
            for f in some:
                if dot(f['n'], g['n']) < .8: continue
                d = dot(f['n'], [a-b for a, b in zip(q, f['p'][0])])
                if abs(d) < 3 and (best is None or abs(d) < abs(best[0])) and inside([a-d*b for a, b in zip(q, f['n'])], f['p'], f['n']): best = (d, f)
            if best: break
        if not best: lost += 1; continue
        n, o = best[1]['n'], best[1]['p'][0]; on = [a-best[0]*b for a, b in zip(q, n)]; up = 0
        for f in F + W:        # nothing of the far version's in front of it, but its bars and frames
            if dot(f['n'], n) < .8 or f.get('slim'): continue
            d = dot(f['n'], [a-b for a, b in zip(f['p'][0], on)])
            if up < d < 1.5 and inside([a+d*b for a, b in zip(on, f['n'])], f['p'], f['n']): up = d
        o = [a+up*b for a, b in zip(o, n)]; raised += up > .05
        if fins:             # as wide as what shows of it
            w = seen(g, GW); k = math.hypot(n[0], n[2]) or 1; a = [n[2]/k, 0, -n[0]/k]
            if w < .1: continue
            def blocked(x): return any(dot(f['n'], n) > .8 and .02 < dot(f['n'], [u-v for u, v in zip(f['p'][0], x)]) < 1.5 and inside([u+dot(f['n'], [y-z for y, z in zip(f['p'][0], x)])*v for u, v in zip(x, f['n'])], f['p'], f['n'], .1) for f in W)
            foot = [x-best[0]*y for x, y in zip(q, n)]; up_ = [0, 1, 0]; ok = False
            corner = [[x-y for x, y in zip(p, mean(g['p']))] for p in g['p']]; tight = lambda c, w: [x-(1-w)*dot(c, a)*y for x, y in zip(c, a)]
            for size in (1, .75, .55, .4, .3):          # the nearest place, and the widest, that is all glass
                for gap in (0, .5, 1, 1.5, 2, 2.5, 3):
                    for way in (a, [-x for x in a], up_, [0, -1, 0]):
                        f0 = [x+gap*y for x, y in zip(foot, way)]
                        on = None                # the far version's glass there, whole under the pane
                        for f in F:
                            if dot(f['n'], n) < .8: continue
                            z = dot(f['n'], [x-y for x, y in zip(f['p'][0], f0)])
                            if abs(z) < 3 and all(inside([x+.9*y+z*v for x, y, v in zip(f0, tight(c, size), f['n'])], f['p'], f['n'], .1) for c in corner): on = z, f; break
                        if not on: continue
                        f1 = [x+on[0]*y for x, y in zip(f0, on[1]['n'])]
                        if any(blocked([x+.9*y for x, y in zip(f1, tight(c, size))]) for c in corner+[[0, 0, 0]]): continue
                        ok = True; break
                    if ok: break
                if ok: break
            if not ok: continue
            n, o = on[1]['n'], on[1]['p'][0]; best = on; g['p'] = [[x+y for x, y in zip(f1, tight(c, size))] for c in corner]
            g['p'] = [[x-(1-w)*dot([y-z for y, z in zip(p, q)], a)*b for x, b in zip(p, a)] for p in g['p']]
        g['col'] = [match(best[1], mean(g['t']), day)]*len(g['p'])
        low = OUT              # under any bar that crosses it
        for f in F + W:
            if not f.get('slim') or dot(f['n'], n) < .8: continue
            for u in (0, .3, .6, .9):
                for c in g['p']:
                    x = [k+u*(m-k) for k, m in zip(mean(g['p']), c)]; d = dot(f['n'], [k-m for k, m in zip(f['p'][0], x)]); h = dot(n, [k+d*m-j for k, m, j in zip(x, f['n'], o)])
                    if .04 < h < low/.6 and inside([k+d*m for k, m in zip(x, f['n'])], f['p'], f['n'], .02): low = h*.6
        panes.append((g['a'], [tuple(a+(low-dot(n, [x-y for x, y in zip(p, o)]))*b for a, b in zip(p, n)) for p in g['p']], g))
    panes.sort(key=lambda x: -x[0]); left = min(LIMIT-had, room); kept = []
    for x in panes:
        if len(x[1])-2 <= left: left -= len(x[1])-2; kept.append(x)
    out = [MARK]+(['o lit-panes'] if any(l.startswith('o ') for l in lines) else [])+['usemtl windows']; nv = len(V); v = []; f = []; pt = []; nd = nvt+len(vt)
    for _, p, g in kept:
        r = []
        for a, t, c in zip(p, g['t'], g['col']): v.append(('v %.3f %.3f %.3f %s' % (*a, c)).rstrip()); pt.append('vt %.5g %.5g' % t); r.append(f'{nv+len(v)}/{nd+len(pt)}')
        f.append('f '+' '.join(r))
    # the darkened faces' new `vt` go before the first face; the panes' stay under the mark, so a second run takes them out too
    at = next(i for i, l in enumerate(lines) if l.startswith('f '))
    order = [l for l in lines[at:] if l.startswith('vt ')]; body = lines[:at]+order+vt+[l for l in lines[at:] if not l.startswith('vt ')]+out+v+pt+f
    area = sum(x[0] for x in panes) or 1
    print(f'{os.path.basename(far):48s} {had:5d} -> {sum(len(l.split())-3 for l in body if l.startswith("f ")):5d} triangles; {dark} faces darkened, {len(kept)} of {len(panes)} lit panes laid ({sum(x[0] for x in kept)/area:.0%} of their area), {raised} raised past something in front, {lost} with nothing behind')
    if write: open(far+'.tmp', 'w').write('\n'.join(body)+'\n'); os.replace(far+'.tmp', far)
if __name__ == '__main__':
    a = sys.argv[1:]; write = '--write' in a; fins = '--fins' in a; a = [x for x in a if x not in ('--write', '--fins')]; tx = 'Content/Base/textures'; room = LIMIT
    if '--textures' in a: i = a.index('--textures'); tx = a[i+1]; del a[i:i+2]
    if '--room' in a: i = a.index('--room'); room = int(a[i+1]); del a[i:i+2]
    day, lit = png(os.path.join(tx, 'window-wall.png')), png(os.path.join(tx, 'window-wall-lit.png'))
    for x in a: run(x, day, lit, write, room, fins)
