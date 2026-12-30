"""A Thames river bus: a 38 m commuter catamaran, the kind that runs between the piers. Run through
Tools/models/build.sh, or as gen/london_3_vehicles.py.

Two slim hulls under a long glazed cabin with the wheelhouse on top at the front. The waterline is z = 0; the
bow is towards +y.

Its model is made by gen/london_3_vehicles.py (every level, straight to Content/Maps/london/models as OBJ).
"""
# Models folder: boats (build.sh makes this folder; the model itself is London's)
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen"))

import london_3_vehicles

if __name__ == "__main__":
    london_3_vehicles.make("river-bus")
