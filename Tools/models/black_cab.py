"""London's black cab, for Bikar. Run through Tools/models/build.sh, or as gen/london_3_vehicles.py.

Blender's frame: z up, the nose towards +y, the driver's side (the road side when parked) on +x. Metres.

Its side is the TX4's, measured off a side-on photograph: 4.58 m long, 1.84 m high. The bonnet is short and
high (1.0 m at the nose, rising to 1.17 m at the foot of the screen, 1.2 m back), over an upright nose. The
waistline is high too, at 1.17 m, with windows only half a metre deep under a flat roof. The roof runs level
to 1.3 m from the back, then rounds down through a raked rear window to a boot deck barely 0.15 m long and an
upright tail. Three windows a side: the front door's (its front edge raked with the screen pillar), the rear
door's, and a quarter light whose back edge leans forward.

Its face is the newer TX's: a tall chrome-framed grille with rounded corners, ringed round headlamps in dark
housings at the corners, the plate on the bumper under the grille, and a low wide TAXI light on the roof.

Its model is made by gen/london_3_vehicles.py (every level, straight to Content/Maps/london/models as OBJ).
"""
# Models folder: vehicles (build.sh makes this folder; the model itself is London's)
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))

import london_3_vehicles

if __name__ == "__main__":
    london_3_vehicles.make("black-cab")
