"""London's New Routemaster bus, for Bikar. Run through Tools/models/build.sh, or as gen/london_3_vehicles.py.

11.2 m long, 2.5 m wide, 4.4 m high, every corner rounded and the back rounder still. What makes it this bus
and no other, from photographs of it:

  - a dark band of glass right round each deck, the upper one wrapping the back as the rear window;
  - at the back, a glazed column on the nearside half joining the two decks (the rear stairs behind it), while
    the offside back corner is solid red with the engine's louvres low down;
  - on the offside, a ribbon of glass climbing forwards from the lower deck to the front of the top deck (the
    front stairs);
  - at the front, a windscreen that sweeps down into a black panel on the nearside corner, round lamps low on
    both corners, and a wide black destination blind between the decks;
  - round tail lamps stacked low on each back corner; pillars between the windows; an advert between the decks;
  - three doors on the nearside, the last at the very back; a red roof carrying two white pods.

Front towards +y; the doors are on the kerb side (-x), the driver on +x.

Its model is made by gen/london_3_vehicles.py (every level, straight to Content/Maps/london/models as OBJ).
"""
# Models folder: vehicles (build.sh makes this folder; the model itself is London's)
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))

import london_3_vehicles

if __name__ == "__main__":
    london_3_vehicles.make("routemaster")
