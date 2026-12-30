"""The models' materials (`<model>/<material>` keys only) and how each model is baked."""
def P(tex, tile, contrast=None, **k):
    d = {'texture': f'base:{tex}.png', 'project': 'box', 'normal': f'base:{tex}-n.png', 'tile': tile}
    if contrast is not None: d['contrast'] = contrast
    d.update(k); return d
b = {}
BASE = {'beach-hut', 'country-church', 'country-windmill', 'dish-mast', 'forest-cabin', 'forest-cabin-right', 'harbour-crane', 'harbour-light',
        'kiosk', 'mars-habitat', 'motel', 'roadhouse', 'watchtower', 'watchtower-right', 'wind-turbine'}
SITE = dict(ground=None, ao=3.0, dirt=None)
OPT = {'motel': dict(ground=.35, ao=1.8, dirt=(0x6a6048, .22, .6)), 'capo-bianco-light': SITE, 'cappella-del-colle': dict(ground=.2, ao=2.4), 'mulino-otto': dict(ground=.15, ao=2.4), 'osservatorio-geant': dict(ground=0, ao=3), 'rocca-di-trefoglio': dict(ground=.1, ao=3, dirt=(0x5a5040, .4, 1.6)), 'funivia-del-geant': SITE, 'arco-rosso': dict(ground=-.5, ao=7, dirt=None), 'cascata-del-lago': dict(ground=None, ao=9, aok=.7, dirt=None), 'molo-nuovo': dict(ground=None, ao=4, dirt=None), 'secca-wind-farm': SITE, 'boathouse': dict(ground=-.05), 'picnic-spot': dict(ao=.5), 'viewpoint': dict(ao=.4), 'mars-habitat': dict(dirt=(0x9a5a3c, .6, 1.3)), 'forest-cabin': dict(ground=-.3), 'forest-cabin-right': dict(ground=-.3), 'watchtower': dict(ground=-.1), 'watchtower-right': dict(ground=-.1), 'roadhouse': dict(ground=.08, dirt=(0x5a5040, .3, .6))}
v = {
 'campanile/stonework': P('stone-blocks', 2, .6), 'campanile/roof-tile': P('roof-tiles', 2.6, .8), 'campanile/door': P('planks-dark', 1.6, .8), 'campanile/louvre': P('planks-dark', 1.6, .8, grain='x'),
 'onion-dome-church/render-wall': P('render', 3, .5), 'onion-dome-church/trim': P('render-rough', 2, .5), 'onion-dome-church/shingles': P('roof-shingles', 1.4, .9), 'onion-dome-church/copper': P('painted-metal-worn', 1.6, .22, roughness=.55), 'onion-dome-church/door': P('planks-dark', 1.6, .8),
 'village-chapel/render-wall': P('render', 3, .5), 'village-chapel/copper': P('painted-metal', .7, .4, roughness=.5), 'village-chapel/stone': P('stone-blocks', 2, .6),
 'town-hall/brickwork': P('brick', 1, .8), 'town-hall/stonework': P('stone-blocks', 2, .4), 'town-hall/roof-slate': P('slates', 2, .8), 'town-hall/door': P('planks-dark', 1.6, .8), 'town-hall/pot': P('render-rough', 1, .5),
 'boathouse/boards': P('painted-planks', 1.6, .8), 'boathouse/trim': P('painted-planks', 1.6, .4), 'boathouse/roof-metal': P('corrugated-rusty', 1.8, .7), 'boathouse/stone': P('stone-wall', 2, .8), 'boathouse/oar': P('timber', .8, grain='x'),
}
for n in ('forest-cabin', 'forest-cabin-right'):
    B_ = {'logs': P('timber', .8, .9, rotate=90), 'boards': P('planks-weathered', 1, .7), 'door': P('planks-dark', 1.6, .8), 'stone': P('stone-wall', 1.5, .7), 'shingles': P('roof-shingles', 1.4, .9)}
    b.update({f'{n}/{k}': x for k, x in B_.items()})
for n in ('watchtower', 'watchtower-right'):
    B_ = {'timber-post': P('timber-weathered', .8, .8), 'boards': P('planks-weathered', 1, .7), 'stone': P('stone-wall', 1.5, .7), 'shingles': P('roof-shingles', 1.4, .9)}
    b.update({f'{n}/{k}': x for k, x in B_.items()})
HI = {'picnic-spot', 'viewpoint', 'forest-cabin', 'forest-cabin-right'}     # the only ones whose .hi shows beside the full version at 480 px
b.update({
 'country-church/slate': P('slates', 3, .8, grain='x'), 'harbour-light/render': P('render-rough', 2, .5), 'harbour-light/steel': P('painted-metal', .7, .5, roughness=.5), 'harbour-light/stone': P('stone-rustic', 2.4, .8),
 'harbour-crane/steel': P('painted-metal-worn', 1, .5, roughness=.6), 'harbour-crane/plating': P('hull-plates', 2, .5, roughness=.6),
 'dish-mast/steel': P('painted-metal', 1, .4, roughness=.5),
 'mars-habitat/panels': P('hull-plates', 3, .35, roughness=.6), 'mars-habitat/shell': P('canvas', .6, .3), 'mars-habitat/steel': P('painted-metal', .7, .4, roughness=.5),
 'roadhouse/render': P('render-rough', 2, .5), 'roadhouse/steel': P('painted-metal', .7, .4, roughness=.4), 'roadhouse/cladding': P('painted-metal-worn', 1, .5, roughness=.55), 'roadhouse/concrete': P('concrete', 2.7, .8), 'roadhouse/forecourt': P('concrete', 2.7, .8), 'roadhouse/tyre': P('rubber', .75),
})
b.update({'motel/skirt': P('concrete', 2.7, .8), 'motel/boards': P('painted-planks', 1.6, .8, rotate=90), 'motel/stone': P('stone-rustic', 2, .8), 'motel/drape-tarmac': P('gravel', 2.2, .35), 'motel/roof': P('slates', 2, .6), 'motel/glass': None}); b['beach-hut/pile'] = P('timber-weathered', .8, .8); b['motel/steel'] = P('painted-metal', .7, .4, roughness=.5)
b.update({'kiosk/boards': P('painted-planks', 1.6, .4), 'kiosk/stone': P('stone-blocks', 2, .6), 'kiosk/trim': P('painted-planks', 1.6, .4), 'kiosk/roof-boards': P('canvas', .5, .8)})
v.update({
 'faro-lighthouse/render-wall': P('render-rough', 2, .5), 'faro-lighthouse/metalwork': P('painted-metal', .7, .5, roughness=.5), 'faro-lighthouse/stonework': P('stone-rustic', 2.4, .8),
 'picnic-spot/timber': P('timber-weathered', .8, .7, grain='z'), 'picnic-spot/rubble-wall': P('granite', .8, .8), 'viewpoint/timber': P('timber', .8, .7, grain='x'), 'viewpoint/metalwork': P('painted-metal', .7, .4, roughness=.5),
})
RND, STN, TILE, IRN = P('render-rough', 2.4, .5), P('stone-blocks', 2.4, .6), P('roof-tiles', 2.6, .8), P('painted-metal', .7, .4, roughness=.5)
GROUND, ROCK, DOOR, POT = P('ground-grass-dry', 5, .9), P('cliff', 9, .9), P('planks-dark', 1.6, .8), P('render-rough', 1, .5)
def add(n, **k): v.update({f"{n}/{a.replace('_', '-')}": b for a, b in k.items()})
add('capo-bianco-light', render_wall=RND, stonework=P('stone-rustic', 3, .8), roof_tile=TILE, rock=ROCK, ground=GROUND, metalwork=IRN, door=DOOR, pot=POT)
add('cappella-del-colle', render_wall=P('plaster-old', 3.4, .5), stonework=STN, rubble_wall=P('stone-wall', 2, .8), roof_tile=P('roof-tiles-old', 2.6, .8), ground=GROUND, foliage=P('ground-grass-lush', 1.3, .8), bark=P('bark', .9, .9), door=DOOR, pot=POT)
add('mulino-otto', render_wall=P('render-rough', 2.4, .6), stonework=STN, rubble_wall=P('stone-wall', 2, .9), roof_tile=TILE, ground=GROUND, boards=P('timber-weathered', .9, .7), shingles=P('roof-shingles', 1.6, .9), sack=P('canvas', .5, .8), door=DOOR, pot=POT)
add('osservatorio-geant', render_wall=P('render-rough', 2.4, .6), stonework=STN, plating=P('metal-plates', 3, .3, roughness=.45), metalwork=IRN, roof_slate=P('slates', 2, .8), rock=P('cliff', 16, .7), door=DOOR, pot=POT)
add('rocca-di-trefoglio', rubble_wall=P('stone-coursed', 2.2, .8), stonework=P('stone-blocks', 2.4, .6), earth=P('ground-dirt', 3, .7), cobbles=P('cobbles', 1.6, .9), door=DOOR)
add('funivia-del-geant', concrete=P('concrete', 2.7, .8), boards=P('timber', 1.1, .7), roof_metal=P('corrugated', 1.6, .5, roughness=.5), metalwork=P('painted-metal-worn', 1, .4, roughness=.5), render_wall=P('render', 3, .5))
add('arco-rosso', rock=P('cliff', 11, .8))
add('cascata-del-lago', rock=P('cliff', 12, .9), moss=P('ground-moss', 5, .8), bark=P('bark', .9, .9), foliage=P('ground-needles', 1.4, .6, doubleSided=True))
add('molo-nuovo', concrete=P('concrete', 5, .8), containers=P('corrugated', 2.2, .6, roughness=.6), hull=P('hull-plates', 6, .4, roughness=.6), metalwork=P('painted-metal-worn', 2, .3, roughness=.55), rubber=P('rubber', .75), plating=P('painted-metal', 1.4, .4, roughness=.5))
add('secca-wind-farm', metalwork=P('painted-metal', 2, .25, roughness=.45), plating=P('metal-plates', 2, .5, roughness=.6), rust=P('painted-metal-worn', 3.6, .35, roughness=.6))
for n in ('capo-bianco-light', 'cappella-del-colle', 'funivia-del-geant', 'mulino-otto', 'osservatorio-geant'): v[n+'/glass'] = {'color': '#ffffff', 'roughness': .15}
v['cascata-del-lago/pool'] = {'color': '#ffffff', 'roughness': .1}
MATS = {'base': b, 'velora': v}
