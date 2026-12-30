#!/usr/bin/env python3
"""The spacesuit crowd's arms hanging at their sides (Content/Base/models/people/spectator-mars-<n>.obj), as the crowd
poses every model's: the crowd turns `arm-left` and `arm-right` up and out about their shoulders from where they're
modelled, and these are modelled raised: left so, every suit would stand with both arms in the air whatever its pose.
Each arm is turned down about its shoulder (half a turn about the axis across the body) and in
towards the body, so it hangs as a person's does. Plain Python; run once (a file whose arms already hang is left).

    python3 Tools/models/spacesuit_arms.py

The files are proved models (BikarTests/Fixtures/models-proved.json): put their new hashes there.
"""
import math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
PEOPLE = os.path.join(HERE, "..", "..", "Content", "Base", "models", "people")
INWARD = math.radians(22)      # from the raised arm's own splay, in towards the body

def turn(path):
    lines = open(path).read().split("\n")
    part, out, changed = None, [], 0
    hands = []
    for l in lines:
        if l.startswith("o "):
            part = l.split()[1]
        elif l.startswith("v ") and part in ("arm-left", "arm-right"):
            t = l.split()
            x, y, z = map(float, t[1:4])
            hands.append(y)
            # Half a turn about x (down, its front staying its front's side), then in towards the body about z.
            x, y, z = x, -y, -z
            a = -INWARD if part == "arm-right" else INWARD
            x, y = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)
            l = "v %s %s %s %s" % (fmt(x), fmt(y), fmt(z), " ".join(t[4:]))
            changed += 1
        out.append(l)
    if hands and max(hands) < 0.1:
        return None            # its arms hang already
    open(path, "w").write("\n".join(out))
    return changed

def fmt(v):
    s = ("%.4f" % v).rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s

for n in range(1, 7):
    for lod in ("", ".mid", ".far", ".distant"):
        p = os.path.join(PEOPLE, "spectator-mars-%d%s.obj" % (n, lod))
        if not os.path.exists(p): continue
        r = turn(p)
        print("%-26s %s" % (os.path.basename(p), "arms hang already" if r is None else "%d of its arms' corners turned down" % r))
