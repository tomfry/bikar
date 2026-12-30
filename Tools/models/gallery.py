#!/usr/bin/env python3
"""The emergency point set against the wall of an avalanche gallery: `gallery-sos.obj` (and its far version) in
Content/Base/models/street, which verges.json's `galleries.designs` stand on their walkways (`niche`).

    python3 Tools/models/gallery.py [--catalogue]

Plain Python, nothing to install. In metres; its origin is on the walkway at the wall's face, its front to the road (-z):
a painted surround round a door into the hill, a telephone cabinet beside it, and a lit sign standing out over them that
says SOS to riders coming either way. No operator's or country's own sign. The mesh kit is gen/street_race_kit.py; its
materials are in Content/Base/materials.json. Its triangle counts, in Content/Base/models/catalog.json, are brought up to
date with --catalogue.
"""
import json, os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gen'))
import street_race_kit as kit

HERE = os.path.dirname(os.path.abspath(__file__))
CATALOGUE = os.path.normpath(os.path.join(HERE, '..', '..', 'Content', 'Base', 'models', 'catalog.json'))

SURROUND, DOOR, SHUT, CABINET, DARK, PALE, SIGN = '#e0703a', '#2f7f86', '#256a70', '#d8432e', '#23262c', '#e9e4d6', '#ff7a2a'


def sos(q):
    m = kit.Model('gallery-sos', q, 'street', 'Gallery emergency point')
    full = q > 0
    # The surround and the door set in it.
    for x in (-.62, .62): m.box('plain', (x, 1.1, -.05), (.18, 2.2, .14), SURROUND, b=.02, skip='-y +z')
    m.box('plain', (0, 2.27, -.05), (1.42, .18, .14), SURROUND, b=.02, skip='+z')
    m.box('plain', (0, 1.09, -.01), (1.06, 2.18, .04), DOOR, skip='-y +z')
    if full:
        for y in (.55, 1.45): m.box('plain', (0, y, -.035), (.78, .72, .02), SHUT, skip='+z')
        m.box('plain', (.4, 1.02, -.07), (.05, .22, .05), PALE, skip='+z')
        m.box('plain', (0, .02, -.16), (1.3, .05, .3), DARK, skip='-y +z')
    # The telephone's cabinet, a pale panel on its front.
    m.box('plain', (1.12, 1.25, -.12), (.5, .74, .24), CABINET, b=.025, skip='+z')
    if full:
        m.box('plain', (1.12, 1.3, -.25), (.34, .4, .02), PALE, skip='+z')
        m.box('plain', (1.12, 1.24, -.27), (.09, .26, .04), DARK, b=.012, skip='+z')
        m.box('plain', (1.12, .8, -.1), (.08, .2, .08), DARK, skip='+z')
    # The sign, standing out from the wall so it's read along the road.
    m.box('plain', (.62, 2.72, -.38), (.1, .5, .74), DARK, b=.015)
    for s in (-1, 1):
        x = .62 + s * .052
        m.poly('glow-0.9', [(x, 2.52, -.71), (x, 2.92, -.71), (x, 2.92, -.05), (x, 2.52, -.05)], SIGN, (s, 0, 0))
        if full:
            with m.at((x + s * .004, 2.72, -.38), yaw=-90 * s): m.text('glow', 'SOS', .24, .045, (0, 0), 0, '#fff6e6')
    n = m.write('Tools/models/gallery.py')
    print(f'{m.name}{("  far", "")[q]}: {n} triangles')
    return n


def catalogue(counts):
    """Its line in Base/models/catalog.json (Bikar Models' list)."""
    entry = {'id': 'gallery-sos', 'name': 'Gallery emergency point', 'category': 'props', 'maps': ['*'], 'file': 'gallery-sos',
             'lods': ['', '-far'], 'source': 'generated', 'triangles': counts, 'script': 'gallery'}
    lines = open(CATALOGUE).read().rstrip('\n').split('\n')
    line = '  ' + json.dumps(entry)
    at = [i for i, l in enumerate(lines) if '"id": "gallery-sos"' in l]
    if at: lines[at[0]] = line + (',' if lines[at[0]].endswith(',') else '')
    else: lines[-2:] = [lines[-2].rstrip(',') + ',', line, lines[-1]]
    open(CATALOGUE, 'w').write('\n'.join(lines) + '\n')


if __name__ == '__main__':
    counts = [sos(1), sos(0)]
    if '--catalogue' in sys.argv: catalogue(counts)
