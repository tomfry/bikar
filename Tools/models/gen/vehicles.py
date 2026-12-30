"""Bikar's own vehicles, boats and aircraft, made in code: writes their OBJs (far and full) into Content.

  Blender -b --factory-startup -noaudio --python Tools/models/gen/vehicles.py -- [name...]      (every one when none is named)

vehicles_lib.py is the mesh kit; vehicles_land.py, vehicles_boats.py and vehicles_air.py hold the models; vehicles_fix.py
mends the ones adapted from credited artists' models (Tools/models/adapt.py made those; run it after adapt.py).
"""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vehicles_lib as L
ALL = {}
for mod in ('vehicles_land', 'vehicles_eighties', 'vehicles_boats', 'vehicles_air', 'vehicles_fix', 'vehicles_rowing'):
    try: ALL.update(__import__(mod).MODELS)
    except ModuleNotFoundError as e:
        if mod not in str(e): raise
names = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
only = [n[7:] for n in names if n.startswith('--only=')]; names = [n for n in names if not n.startswith('--')]
for n in names or ALL:
    t = time.time(); spec = ALL[n]
    if callable(spec): spec(); continue
    folder, build, head, kw = spec
    for level in (0, 1):    # no .hi: beside the full one it shows no difference at the size a ride draws it
        if only and str(level) not in only[0]: continue
        m = L.M(level); shade = build(m, **kw) or {}
        if shade.get('reach'): m.shade(shade['reach'], shade.get('strength', .75), 24 if level == 0 else 40, shade.get('ground'))
        if shade.get('dirt'): m.dirt(*shade['dirt'])
        if getattr(m, 'after', None): m.after()
        c = {}
        for f in m.F: c[f[0]] = c.get(f[0], 0) + len(f[1]) - 2
        print('   ', c)
        m.write(n, folder, head + ["Made by Tools/models/gen/vehicles.py: change it there. Its materials are in the folder's materials.json."])
    print(f'  {n}: {time.time() - t:.1f} s', flush=True)
