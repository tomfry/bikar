"""The Royal Exchange, at Bank junction, for the London map's City Loop.

What makes it recognisable: its west front on the junction, a deep temple portico of eight Corinthian columns on a
broad flight of steps under a triangular pediment full of sculpture; the long Portland-stone body behind it, wider at
the back than the front, its two upper storeys of windows framed by giant pilasters over an arcade of shopfronts,
under a cornice and balustrade; the glazed roof over the central court; and at the east end the campanile, a tower
of stages with clock faces and a lead cupola carrying the gilded grasshopper vane.

Made by gen/london_2.py (this runs it, in Blender's Python, for its sculpture): writes royal-exchange.obj and royal-exchange.far.obj into the London models. Modelled
with the portico to the north, so its yaw is about 259.5 degrees (the portico faces just south of west).
"""
import os
import subprocess

if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    blender = os.environ.get("BLENDER", "/Applications/Blender.app/Contents/MacOS/Blender")
    subprocess.run([blender, "-b", "--factory-startup", "-noaudio", "--python-exit-code", "1", "--python",
                    os.path.join(here, "gen", "london_2.py"), "--", "royal-exchange"], check=True)
