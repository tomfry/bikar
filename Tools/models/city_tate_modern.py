"""Tate Modern on Bankside, facing the City across the river, for the London map.

What makes it recognisable: Giles Gilbert Scott's Bankside Power Station (1947-63), a long brown-brick block along the
river with its single square chimney rising 99 m from the middle of the river front (kept lower than St Paul's dome),
the front's tall narrow windows in a steady rhythm between brick piers, and since 2000 the "light beam", a two-storey
box of pale glass along its roof that glows at night. Behind it the Turbine Hall's long glazed roof, and to the south
the Blavatnik Building (2016): a ten-storey pyramid of perforated brick, its faces folded as it twists up to 64.5 m,
with ribbons of glass at its levels.

Sizes from OpenStreetMap's outline (way 24642569: 164 m along the river, 73 m deep, the chimney 12 m square on the
front's middle; ODbL) and the building's published heights (the chimney 99 m, the boiler house's roof about 34 m, the
Blavatnik Building 64.5 m). Modelled, not copied: nothing of the gallery's name or marks is on it.

Made by gen/london_2.py (this runs it, in Blender's Python, for its sculpture): writes tate-modern.obj and tate-modern.far.obj into the London models. Modelled with the
river front to the north (-z), its origin the outline's centroid; the map's spot turns it 4.6 degrees onto the outline.
Its materials (`tate-modern/brick` and the rest) are in the folder's materials.json.
"""
import os
import subprocess

if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    blender = os.environ.get("BLENDER", "/Applications/Blender.app/Contents/MacOS/Blender")
    subprocess.run([blender, "-b", "--factory-startup", "-noaudio", "--python-exit-code", "1", "--python",
                    os.path.join(here, "gen", "london_2.py"), "--", "tate-modern"], check=True)
