"""The starship that stands at Velora's launch site: Tools/models/gen/mars_neon_ships.py draws it (with its launch), and
gen/mars-neon.py writes its three OBJs into Content/Maps/velora/models. This runs that, from build.sh or by itself; it makes no
USDZ and no previews. It stands on y = 0, its steel side to the north (-z), its heat shield to the south.
"""
import os
import runpy
import sys

GEN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen", "mars-neon.py")

if __name__ == "__main__":
    sys.argv = [GEN, "starship"]
    runpy.run_path(GEN, run_name="__main__")
