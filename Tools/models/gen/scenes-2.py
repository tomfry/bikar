#!/usr/bin/env python3
"""Bikar's roadside scenes from scene-jetty to scene-wood-store: python3 scenes-2.py [names...] [--levels 01] [--out FOLDER]
[--materials FILE]. Writes scene-<name>.obj and .far.obj (and .hi.obj for level 2) into Content/Base/models/scenes, and with
--materials the scenes' own entries of materials.json (`<model>/<material>`) into FILE. Plain Python."""
import importlib, json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import scenes2_parts as sp
SCENES = {}
for m in ('scenes2_farm', 'scenes2_wild', 'scenes2_mars'):
    if os.path.exists(os.path.join(HERE, m+'.py')): SCENES.update(importlib.import_module(m).SCENES)
SEED = {'marmots-snow': 'marmots', 'wood-store-snow': 'wood-store', 'way-sign-snow': 'way-sign', 'ski-lift-snow': 'ski-lift', 'summit-snow': 'summit-alpine', 'rover-tracks-left': 'rover-tracks', 'sheep-fold-warm': 'sheep-fold', 'trough-gate-warm': 'trough-gate', 'well-warm': 'well', 'well-alpine': 'well'}
# The steepest ground each scene is set on, metres a metre: its `rise` over the ring it's measured round (roadside.json, 1.8 radii).
SLOPE = {'vine-hut': .21, 'ski-lift': .33, 'sawmill': .13, 'sheep-fold': .21, 'orchard': .19, 'shrine': .3, 'trough-gate': .22, 'milk-stand': .28, 'scarecrow': .37, 'well': .34, 'produce-stall': .24, 'timber-landing': .18, 'mushroom-bank': .28, 'stumps': .26, 'net-rack': .23, 'lobster-pots': .26, 'promenade': .23, 'marmots': .36, 'way-sign': .37, 'wood-store': .28, 'snowman': .37, 'wind-pump': .21, 'rock-stacks': .35, 'rusty-truck': .19, 'tumbleweeds': .26, 'mile-marker': .35, 'pipe-rack': .23, 'sign-cluster': .31, 'vent-stack': .28, 'landing-pad': .13, 'pipe-run': .26, 'weather-station': .31, 'rover-tracks': .3, 'sample-cache': .34, 'summit': .42, 'snow-cat': 0, 'jetty': 0}
# How much rounder the detailed version is than the full one, where the usual 1.7 is more than its triangles buy.
FINE = {'pipe-rack': 1.3, 'timber-landing': 1.35, 'sawmill': 1.4, 'ski-lift': 1.3}
# The smallest face a far version keeps, square metres, where it has too many.
FARMIN = {'sawmill': .07, 'ski-lift': .065, 'landing-pad': .025, 'orchard': .012, 'vine-hut': .03, 'pipe-rack': .012, 'promenade': .012, 'sheep-fold': .012}
KEEP_HI = ('mushroom-bank', 'net-rack', 'wood-store')      # the others' detailed version shows nothing the full one doesn't
def slope(n):
    return next(v for a, v in sorted(SLOPE.items(), key=lambda p: -len(p[0])) if n.startswith(a))
def opt(a, d):
    if a in sys.argv: i = sys.argv.index(a); v = sys.argv[i+1]; del sys.argv[i:i+2]; return v
    return d
def main():
    levels, out, mats = opt('--levels', '01'), opt('--out', sp.OUT), opt('--materials', None); names = sys.argv[1:] or sorted(SCENES)
    shared = json.load(open(os.path.join(sp.ROOT, 'Content', 'Base', 'materials.json')))['materials']; own = {}
    for n in names:
        f, kw = SCENES[n]; t = time.time(); counts = []
        for q in map(int, levels if n.startswith(KEEP_HI) else levels.replace('2', '')):
            s = sp.Scene('scene-'+n, q, title='Scene '+n, seed=SEED.get(n, n)); s.folder = out; s.slope = slope(n); s.fine = FINE.get(SEED.get(n, n), 1.7); s.farmin = next((v for a, v in FARMIN.items() if n.startswith(a)), 0); s.fruitsub = 0 if 'orchard' in n else 1
            f(s, **kw); s.parts.sort(key=lambda p: p[0] != ''); 
            if q == 1:
                for m, v in s.materials().items():
                    if shared.get(m) != v: own[f'scene-{n}/{m}'] = v
            counts.append(s.write(out))
        print(f'{n}: {counts} {time.time()-t:.1f}s', flush=True)
    if mats:
        d = {'base': {}}
        if os.path.getsize(mats) if os.path.exists(mats) else 0: d = json.load(open(mats))
        pre = tuple(f'scene-{n}/' for n in names); d['base'] = {a: b for a, b in d['base'].items() if not a.startswith(pre)}
        d['base'].update({a: dict(sorted(b.items())) for a, b in own.items()})
        with open(mats+'.tmp', 'w') as f: json.dump({'base': dict(sorted(d['base'].items()))}, f, indent=1)
        os.replace(mats+'.tmp', mats)
main()
