#!/usr/bin/env python3
"""Bikar's rocks, every level, are made by gen/plants_rocks_rocks.py (their detailed `.hi.obj` too). This runs it.

    python3 Tools/models/rocks_hi.py
"""
import os, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gen'))
import plants_rocks_rocks

if __name__ == '__main__': plants_rocks_rocks.main()
