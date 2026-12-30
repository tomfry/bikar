# Heads

Three heads from Blender Studio's **Human Base Meshes** bundle, version 1.4.1 ("by Blender Studio and community
contributions"), which is released under **CC0** (public domain).

- Bundle page: https://www.blender.org/download/demo-files/ (Asset Libraries, "Human Base Meshes")
- File: https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip (50,643,039 bytes)

| File | Object in the bundle | Faces | Used for |
|---|---|---|---|
| `male.obj` | `GEO-body_male_realistic`, base level, cut through the neck | 3,658 | the rider's head (cut down to about 1,400 triangles, or 4,200 for Ultra's `rider_hi.py`) |
| `planar.obj` | `Head - Planar`, base level | 316 | the pack's riders (and the crowd man's joints are measured from its chin) |
| `generic.obj` | `Head - Generic Topology`, base level | 316 | the man, the woman and the child of the crowd (reshaped in `heads.py`) |

Each was turned to face +y with z up and moved so the underside of the chin is at z = 0, the middle of the face
at x = 0 and the ears at y = 0. Metres. Nothing else was changed: these are the bundle's own faces.

`marks.json` gives where the features are on each, in the same coordinates: `eye` (the right eye's centre, the
left is its mirror), `nose` (its tip), `mouth` (the height of the line between the lips), `chin` (its front),
`menton` (its underside), `ear` (the right ear's middle) and `ear_z` (its bottom and top), `crown`,
`half_width` (of the skull above the ears), `front` and `back` (of the skull above the brow), and `neck` (where
a neck comes up into it).

`../heads.py` reads these, cuts them down to each model's triangle budget, and paints the lips, brows, eyes
and hair by position. The big bundle is not needed to build.
