"""The rider and the bike in the most detail, for Ultra: rider-hi.usdz, beside rider.usdz. Run through
Tools/models/build.sh rider_hi.

The same rider as rider.py (its parts, joints, paints and pose: everything RiderNode.swift moves), built from a finer
table: rounder limbs and tubes (more sides, sections twice as close), the face from more of the source head, and
wheels with twenty spokes. Ultra draws it where rider.usdz would be (the near level: yours and anyone within about
15 m, RiderModel.levels); the far and distant riders are the same at every level. rider.py and its three files are
left as they are.
"""
# Models folder: riders
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import kit
import rider

# About three times the near rider's triangles, where the eye is: legs, arms, head and wheels.
HI = dict(face=("male", 3500), ear=10, arm=12, hem=True, finger=10, sides=24, step=0.0220, cap=(0.22, 0.46, 0.68, 0.86, 0.97), torso=40,
          helmet=66, neck=16, shoe=14, tube=12, ring=52, wheel=50, tyre=6, spokes=20, space=(24, 13), extras=True)


def build(out, previews):
    views = {k: rider.VIEWS[k] for k in ("rear", "profile", "legs", "face", "face-side", "neck", "neck-under")}
    # The right hand on its hood, from above the bars and from the side.
    views.update({"hand": ((0.62, 0.98, 1.12), (0.21, 0.60, 0.93)), "hand-side": ((0.95, 0.62, 0.98), (0.21, 0.58, 0.90)),
                  "chin": ((0.62, 0.40, 1.36), (0.0, 0.42, 1.40))})
    rider.write(rider.model("rider-hi", HI), out, previews, views, rider.pose(-1.1))


if __name__ == "__main__":
    kit.run(build)
