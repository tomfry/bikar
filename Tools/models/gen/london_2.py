"""London's landmarks, second half (St Paul's, the Abbey, the Tower, the Shard, Piccadilly...) and Richmond Park's gates.

  blender -b --factory-startup -noaudio --python Tools/models/gen/london_2.py -- [--lod 012] [name ...]

Writes each model's full version (lod 1), its .hi (2, for those in HI) and its .far (0) into Content/Maps/london/models (and the gates
fitted to Richmond's ground into Content/Maps/richmond/models). london_2_kit.py is the kit, london_2_statues.py the
sculpture; the buildings are in london_2_monuments.py, _towers.py, _churches.py, _palaces.py and _gates.py."""
import sys, os, json, time, importlib
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import london_2_kit as kit
a = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
lods = a.pop(a.index('--lod')+1) if '--lod' in a else '102'
HI = ('the-cenotaph', 'the-monument', 'victoria-memorial', 'a-richmond-park-gate', 'richmond-gate')   # a .hi only where it shows beside the full version (a map is 128 MB at most)
if '--lod' in a: a.remove('--lod')
ALL = {}; CAP = {0: 2450, 1: 37000, 2: 25000}


def trim(k, cap):
    """Drops whole small pieces (a crocket, a dentil), smallest first, until the model is within `cap` triangles."""
    n = sum(len(f[1])-2 for f in k.faces); w = sum(len(f[1])-2 for f in k.faces if f[0] in ('sway', 'leaves')); cap = cap+w if cap > 5000 else min(cap, 4980-w)+w   # trees come on top
    if n <= cap: return
    print(f'   {n} tris over {cap}')
    top = max(p[1] for f in k.faces for p in f[1]); sky = 0 if cap > 5000 else .84*top   # a .far keeps its skyline
    par = {}
    def find(p):
        while par.setdefault(p, p) != p: par[p] = par[par[p]]; p = par[p]
        return p
    key = lambda p: tuple(round(c, 3) for c in p); keep = ('halo', 'flutter', 'glow', 'screen', 'light', 'sway', 'leaves', 'falls', 'water') + (('plain', 'gilt', 'windows', 'bronze') if cap > 5000 else ())
    for f in k.faces:
        r = find(key(f[1][0]))
        for p in f[1][1:]: par[find(key(p))] = r
    G = {}
    for i, f in enumerate(k.faces): G.setdefault(find(key(f[1][0])), []).append(i)
    size = {}
    for r, I in G.items():
        P = [p for i in I for p in k.faces[i][1]]; size[r] = 1e9 if any(k.faces[i][0].split('-')[0] in keep for i in I) or sky and max(p[1] for p in P) > sky else sorted(max(p[a] for p in P)-min(p[a] for p in P) for a in range(3))[1:]
        if size[r] != 1e9: size[r] = round(size[r][0]*size[r][1], 2)*(1.6 if k.faces[I[0]][0] == 'windows' else 1)
    out = set(); S = sorted(G, key=lambda r: size[r]); i = 0
    while n > cap and i < len(S):
        s = size[S[i]]
        while i < len(S) and size[S[i]] == s: n -= sum(len(k.faces[j][1])-2 for j in G[S[i]]); out |= set(G[S[i]]); i += 1
    k.faces = [f for j, f in enumerate(k.faces) if j not in out]; print(f'   trimmed pieces under {s} m2 to {n} tris')


MATCH = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'london_2_match.json')))

GLASS = ('the-shard', 'the-gherkin-30-st-mary-axe', 'the-walkie-talkie-20-fenchurch-street', 'us-embassy')   # all windows, so they take it too


def matched(k):
    """A .far's walls and roofs brought to the full version's average colour from afar (london_2_match.json: linear red,
    green and blue, measured by drawing both), so the change from one to the other doesn't show."""
    if k.tier or k.name not in MATCH: return
    lin = lambda c: c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4; srgb = lambda x: x*12.92 if x <= .0031308 else 1.055*x**(1/2.4)-.055
    own = ('halo', 'light', 'lamplight', 'glow', 'screen', 'flutter', 'sway', 'leaves', 'water') + (() if k.name in GLASS else ('windows',))
    k.faces = [(m, P, C if m.split('-')[0] in own else [tuple(srgb(min(1, lin(c[j])*MATCH[k.name][j])) for j in range(3)) for c in C], *q) for m, P, C, *q in k.faces]


for m in ('monuments', 'towers', 'churches', 'palaces', 'gates'):
    if os.path.exists(os.path.join(os.path.dirname(os.path.abspath(__file__)), f'london_2_{m}.py')): ALL.update(importlib.import_module('london_2_'+m).ALL)
for name in a or ALL:
    f, title, *o = ALL[name]; o = o[0] if o else {}
    for l in lods:
        if int(l) not in o.get('lods', (0, 1, 2)) or l == '2' and name not in HI: continue
        t = time.time(); l = int(l); big = o.get('big') and l; k = kit.K(name, 1 if big or l and o.get('fine') else l, title); k.tier = l; k.q = l if big else 2; f(k); trim(k, 4900 if (o.get('big') or name in ('peace-pagoda', 'us-embassy', 'the-walkie-talkie-20-fenchurch-street')) and not l else o.get('cap', CAP[l]) if l == 1 else CAP[l]); t1 = time.time(); k.bake(**o.get('bake', {})); matched(k)
        if 'write' in o: o['write'](k)
        else: k.write()
        print(f'   built {t1-t:.1f}s baked {time.time()-t1:.1f}s')
