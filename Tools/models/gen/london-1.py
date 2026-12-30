#!/usr/bin/env python3
"""Writes the london-1 landmarks' models (Content/Maps/london/models) in all their versions.

  python3 Tools/models/gen/london-1.py [name ...] [--lod 0|1|2]     without a name, every one

The kit is london_1_kit.py; london-1-src/ holds the source models whose flags and trees are kept."""
import glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import london_1_kit as kit
sys.path.insert(1, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MODELS = {}
def add(module, **names):
    m = __import__(module)
    for fn, (file, title) in names.items():
        if hasattr(m, fn): MODELS[file] = (getattr(m, fn), title)
add("london_1_arches", horse_guards=("horse-guards-clock-tower", "Horse Guards clock tower"), marble_arch=("marble-arch", "Marble Arch"), admiralty_arch=("admiralty-arch", "Admiralty Arch"),
    eros=("eros-shaftesbury-memorial-fountain", "Shaftesbury Memorial Fountain (Eros)"), albert_memorial=("albert-memorial", "Albert Memorial"))
add("london_1_river", county_hall=("county-hall", "County Hall"), trafalgar=("nelson-s-column-and-trafalgar-square", "Trafalgar Square: Nelson's Column, the fountains and the National Gallery"), belfast=("hms-belfast", "HMS Belfast"))
add("london_1_towers", big_ben=("big-ben-elizabeth-tower", "The Elizabeth Tower (Big Ben)"), bt_tower=("bt-tower", "BT Tower"), mosque=("london-central-mosque-dome-and-minaret", "London Central Mosque: its dome and minaret"), london_eye=("london-eye", "The London Eye"))
# The City Loop's have scripts of their own (Tools/models/city_*.py), built with the same kit.
for m, f, t in (("city_bank_of_england", "bank-of-england", "Bank of England"), ("city_mansion_house", "mansion-house", "Mansion House"), ("city_city_hall", "city-hall", "City Hall (More London)"),
                ("city_leadenhall_building", "leadenhall-building", "The Leadenhall Building (122 Leadenhall Street)"), ("city_lloyds_building", "lloyds-building", "Lloyd's building (1 Lime Street)")): add(m, build=(f, t))
add("london_1_palaces", parliament=("houses-of-parliament", "The Houses of Parliament"), palace=("buckingham-palace", "Buckingham Palace"), battersea=("battersea-power-station", "Battersea Power Station"))
add("london_1_cottage", tube=("battersea-power-station-tube-station", "Battersea Power Station tube station"), duck_island=("duck-island-cottage", ""), island_5=("island-cottage-5", ""))
# A detailed version is written only where it shows beside the full one: a map is 128 MB at most, all its files together.
DETAILED = {"horse-guards-clock-tower", "eros-shaftesbury-memorial-fountain", "battersea-power-station-tube-station", "big-ben-elizabeth-tower", "buckingham-palace"}
RICH = {"buckingham-palace"}                      # its .hi is drawn at level 1 with b.detail; the full version leaves out what the road can't show
if __name__ == "__main__":
    a = sys.argv[1:]; lods = (0, 1, 2)
    if "--lod" in a: i = a.index("--lod"); lods = [int(a[i + 1])]; del a[i:i + 2]
    for name in a or MODELS:
        fn, title = MODELS[name]; every = lods; lods = [l for l in lods if l < 2 or name in DETAILED]
        if name not in DETAILED:
            for f in glob.glob(os.path.join(kit.MODELS, name + ".hi.obj")) + glob.glob(os.path.join(kit.MODELS, name + "--*.hi.obj")): os.remove(f)
        if fn.__name__ in ("duck_island", "island_5"): fn(name, title, lods); lods = every; continue
        for l in lods:
            b = kit.B(name, 1 if name in RICH and l == 2 else l); b.detail = l == 2; fn(b); b.write(title + (", far" if l == 0 else ", detailed" if l == 2 else ""))
        lods = every
