#!/usr/bin/env python3
"""Velora's Mars and Neon Quarter models, and Harbour City's blocks: Jezero's buildings, Olympus Base, the starship and its launch,
Fuego Array, Pulse Tower, the city blocks. Plain Python, nothing to install.

    python3 Tools/models/gen/mars-neon.py [NAME...] [--out FOLDER] [--levels far,full,hi]

Writes Content/Maps/velora/models/<name>.obj with its .far.obj (and .hi.obj, for the names in HI), all from one builder (mars_neon_base.py,
mars_neon_ships.py, mars_neon_city.py) on mars_neon_kit.py. Their materials are Velora's (Content/Maps/velora/materials.json)."""
import os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mars_neon_kit as kit
import mars_neon_base as base
import mars_neon_ships as ships
import mars_neon_city as city

MODELS = {
    "jezero-tanks": (base.tanks, "Jezero's tank farm"), "jezero-tower": (base.tower, "Jezero's comms tower"),
    "jezero-habs": (base.habs, "Jezero's living modules"), "jezero-domes": (base.domes, "Jezero's two domes"),
    "jezero-greenhouse": (base.greenhouse, "Jezero's greenhouse"), "jezero-hangar": (base.hangar, "Jezero's hangar"),
    "jezero-pad": (base.pad, "Jezero's landing pad"), "olympus-base": (base.olympus, "Olympus Base"), "jezero-sunwheel": (base.sunwheel, "The Sunwheel, Jezero's sun-shaped collector"),
}
MODELS |= {"starship": (ships.starship, "Velora's starship"), "starship-launch": (ships.launch, "The starship on its pad, as its launch draws it (life.json lifts stage-1 and shows the flame)")}
MODELS |= {"fuego-array": (city.fuego, "Fuego Array, the radio telescope"), "pulse-tower": (city.pulse, "Pulse Tower"), "city-block": (city.block, "City block"),
                    "city-tower": (city.tower, "City tower"), "harbour-block": (city.harbour, "Harbour block with a terracotta roof")}


# Which have a .hi.obj: those where it shows beside the full version at 480 px (the engine draws a .hi only for the nearest things).
HI = {"jezero-tanks", "jezero-greenhouse", "starship-launch"}


# Which no road comes near enough to see close to: the .hi (Ultra's) is what the full version would be, and the full one leaves out
# what's under a pixel from there (Olympus Base: the road is 70 m from its edge, yet it's always drawn in full).
TRIM = {"olympus-base"}


def main():
    a = sys.argv[1:]
    def opt(n, d):
        if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
        return d
    out = opt("--out", os.path.join(HERE, "..", "..", "..", "Content", "Maps", "velora", "models")); levels = opt("--levels", "far,full,hi").split(",")
    for name in a or MODELS:
        build, title = MODELS[name]; t = time.time(); said = []
        for level in levels:
            if level == "hi" and name not in HI | TRIM: continue
            m = kit.Mesh("full" if name in TRIM and level == "hi" else level); m.trim = name in TRIM and level == "full"; build(m)
            m.write(os.path.join(out, name + {"full": "", "far": ".far", "hi": ".hi"}[level] + ".obj"),
                    title + (", far off" if level == "far" else ", in full detail" if level == "hi" else "") + " (velora:" + name + "): {n} triangles.\nWritten by Tools/models/gen/mars-neon.py: change it there. Front to the north (-z).")
            said.append("%s %d" % (level, m.count))
        print("%-18s %s  (%.1f s)" % (name, ", ".join(said), time.time() - t))


if __name__ == "__main__": main()
