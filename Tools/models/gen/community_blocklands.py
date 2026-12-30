#!/usr/bin/env python3
"""Writes the Blocklands' models (Content/community/maps/blocklands/models) from the map's own scripts (its tools/
models.py and people.py), and nothing else of the map: make_map.py there writes the rest.

    python3 Tools/models/gen/community_blocklands.py [folder to write into] [--only cottage,tower]"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MAP = os.path.join(HERE, "..", "..", "..", "Content", "community", "maps", "blocklands")
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(MAP, "tools"))

import kit  # noqa: E402
import models  # noqa: E402
import people  # noqa: E402

if __name__ == "__main__":
    args = sys.argv[1:]
    only = None
    if "--only" in args:
        at = args.index("--only")
        only = set(args[at + 1].split(","))
        del args[at:at + 2]
    out = args[0] if args else os.path.join(MAP, "models")
    os.makedirs(out, exist_ok=True)
    for m in models.all_models() + people.all_models():
        if only and m.name.split(".")[0] not in only:
            continue
        if not isinstance(m, kit.Mesh):
            m.write(os.path.dirname(os.path.abspath(out)))  # (it writes into a map's folder: its models/)
        else:
            m.write(os.path.join(out, m.name + ".obj"))
        print(f"{m.name:26} {m.triangles():6}")
