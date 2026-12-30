"""Makes Bikar's village, country and harbour buildings and Velora's landmarks.

  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -noaudio --python Tools/models/gen/landmarks-velora.py -- [--full] [NAME ...]

Each is written as NAME.obj and NAME.far.obj, and those in HI (landmarks_velora_mats.py) as NAME.hi.obj (Ultra) too.
Its numbers are already rounded; if you compact the files further, keep the halo and lamplight faces, whose corners share one point. Its materials are MATS in
landmarks_velora_mats.py (--mats FILE writes them as JSON, by library)."""
import sys, os, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import landmarks_velora_kit as kit
import importlib
from landmarks_velora_mats import MATS, OPT, BASE, HI
a = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../..')); ALL = {}
for mod in ('villages', 'country', 'sets', 'sites', 'motel'):
    try: ALL.update(importlib.import_module('landmarks_velora_'+mod).ALL)
    except ModuleNotFoundError as e: print('--', e)
if '--mats' in a:
    i = a.index('--mats'); p = a[i+1]; del a[i:i+2]; open(p+'.tmp', 'w').write(json.dumps(MATS, indent=1)); os.replace(p+'.tmp', p)
lv = [1] if '--full' in a else [0, 1, 2]; a = [x for x in a if x != '--full']
for name in a or ALL:
    if name not in ALL: continue
    t = time.time(); n = []
    for q in [x for x in lv if x < 2 or name in HI]:
        m = kit.Model(name, q, **OPT.get(name, {})); ALL[name](m); m.bake(); lib = 'base' if name in BASE else 'velora'
        n.append(m.write(ROOT+('/Content/Base/models/buildings' if lib == 'base' else '/Content/Maps/velora/models'), lib))
    print(f'made {name}: {n} triangles, {time.time()-t:.1f} s')
