#!/usr/bin/env python3
"""The trees' Ultra versions (`<name>.hi.obj`). They're made by Tools/models/gen/trees.py, from the same plan as each
tree's other levels, so they share an outline; this runs its `--hi`.

    python3 Tools/models/trees_hi.py            # every tree
    python3 Tools/models/trees_hi.py birch fir  # some
"""
import os, runpy, sys

if __name__ == '__main__':
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gen', 'trees.py')
    sys.argv = [path, '--hi'] + sys.argv[1:]
    runpy.run_path(path, run_name='__main__')
