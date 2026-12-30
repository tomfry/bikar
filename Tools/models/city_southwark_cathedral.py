"""Southwark Cathedral, beside London Bridge, for the London map's City Loop.

What makes it recognisable: the square Gothic crossing tower, about 50 m to the tops of its four corner pinnacles,
with tall paired belfry openings under a battlemented parapet, standing over a cross-shaped church of grey flint and
stone: an aisled nave to the west with a big west window, transepts with their own gabled windows, the aisled choir
to the east and, at the very east end, the low retrochoir under its row of four small gables. Buttresses step down the
aisle walls between lancet windows; the roofs are lead grey.

Made by gen/london_2.py (this runs it, in Blender's Python, for its sculpture): writes southwark-cathedral.obj and southwark-cathedral.far.obj into the London models.
Modelled with the west front to the north and the altar end to the south, so its yaw is about 291 degrees (the west
front faces west-north-west).
"""
import os
import subprocess

if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    blender = os.environ.get("BLENDER", "/Applications/Blender.app/Contents/MacOS/Blender")
    subprocess.run([blender, "-b", "--factory-startup", "-noaudio", "--python-exit-code", "1", "--python",
                    os.path.join(here, "gen", "london_2.py"), "--", "southwark-cathedral"], check=True)
