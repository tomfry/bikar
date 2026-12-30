# Textures on Bikar's models

How a model's materials take photographed surfaces: the format (materials.json's projected textures), the shared library
(`Base/textures`), how the engine draws them, what they cost, and the tools that set them (Bikar Models' material panel
and `Tools/textures/apply_surfaces.py`). The ground, the roads and the houses have photographs of their own, below.

The look stays data (AGENTS.md, "What `base:` means"): every picture is a file in `Base/textures` or a map's `textures/`, every number
is in a `materials.json`. The engine only reads them.

## The format

A material in any `materials.json` (Bikar's own or a map's) can lay its picture on by projection:

```json
"scene-trough-gate/drape-timber": { "texture": "base:timber.png", "project": "box", "normal": "base:timber-n.png", "tile": 0.8, "grain": "z" },
"scene-trough-gate/stone": { "texture": "base:stone-wall.png", "project": "box", "normal": "base:stone-wall-n.png", "tile": 2, "contrast": 0.7 }
```

| Field | What it does |
|---|---|
| `project` | `"box"`: on, laid in the model's metres. `"world"`: laid in the world's as it's drawn (below). Without it, `texture` follows the file's `vt`. |
| `texture`, `normal` | The picture and its normal map (DirectX's, green down): a map's `textures/<name>.png`, or Bikar's own `base:<name>.png`. |
| `tile` | Metres one copy covers, a number or `[across, along]`, 0.05–100. Default 1. |
| `grain` | The model's axis the picture's height runs along: `x`, `y` (default) or `z`. |
| `rotate` | Degrees, anticlockwise on each face as it's seen. Default 0. |
| `contrast` | How strong the picture's detail is over the colour, 0–3. Default 1. |
| `own` | The picture's own colours (its average) in place of the material's `color`. |
| `bump` | The normal map's depth, 0–3. Default 1. |

AGENTS.md ("Projected textures") is the reference for map makers. `ModelMaterials.read` reads it strictly (BikarCore);
`bikar map check` (`MapWadCheck`) also checks that a map's own pictures are in its `textures/`, and warns where a
projected material is on faces the game draws its own way.

## How it's drawn

1. **When a model is read** (`ModelLibrary.convert`), a projected material's plain and `drape` faces are laid with the
   picture in the model's own frame (`BoxProjection`, BikarCore): each triangle takes the side of a box it faces most;
   vertices shared by faces on different sides are split. Which way a face looks out, and so which way round its picture
   reads, comes from the file's normals where it gave them, else from the piece it's part of where that encloses a
   volume (its signed volume), else from the model's winding (`BoxProjection.winding`, read from its closed pieces):
   Bikar's bakes are wound clockwise, against AGENTS.md's rule, and London's bridges mix the two, so a picture laid by
   the wound normal alone came out mirrored on 84 of the 88 scenes. The coordinates go in the mesh's one texture channel, which a
   textured mesh already keeps apart from the shaders' animation flags. A `.far` or `.distant` version isn't laid at
   all: its faces keep their colour (the picture's average with `own`).
2. **When it's placed**, the faces go into a mesh of their own per look (`ModelTextures.key`: picture, normal map,
   contrast, bump), so copies of every model with that look share one mesh and one material in a square. They keep their
   coordinates through `MeshData.append`, `bend` segments and merging, because the coordinates were made before any of
   it. A map's placements (`MapPlacements`), the roadside's scenes, the villages and their parked cars, the country's
   props (`RouteDressing.Chunk.textured`), London's kerbside traffic (`VehicleModel.textured`), a map's landmarks, the
   models its book places (the bridges) and its boats (`Landmarks.Kit.textured`, in the chunk's cells and the full
   versions' 175 m cells alike), its set pieces (`SetPieces`) and what moves (`MapLife`) all keep them. Where nothing
   draws the pictures they're drawn in their colours, never left out, their coordinates kept from the shaders that would
   read them as flags: a landmark's far version, its turning parts (`LandmarkModels.turning`), the city kit's parts, the
   map's table, a herd, a flock and the ground's plants (`Model.merged`).
3. **The material** (`ModelTextureShader`, `WorldShaders.projected`) is the lit props shader with the picture read in:
   the detail is the picture over its average (read from its own smallest mipmap, so both are in one colour space),
   clamped 0–4, mixed by `contrast`, times the faces' colour. The pictures go up as `rgba8Unorm_srgb`, mipmapped by a blit
   (`MapTextures.gpu`, shared with the ground's photographs); normal maps as `rgba8Unorm`. Close to (under about 110 m),
   on Spectacular and Ultra, the normal map tilts the faceted normal, its tangents worked out from the screen-space
   slopes of the position and the coordinates (nothing stored). `pixelArt` samples with hard pixels.

**Cost.** Nothing where no material asks for it. Where one does: two more texture reads a pixel (the picture and its
average), a third for the normal map on Spectacular and Ultra; one draw call per look per square; no extra passes. A 512 px picture with its mipmaps is
about 1.4 MB on the GPU, and a ride loads only the pictures its models name. Bikar's own count against Bikar's budget,
not a map's 64 MB.

## World projections: bark, rocks and the crowd

`"project": "world"` lays the picture on as the faces are drawn, in the world's metres: for the faces `box` can't reach.
A tree's trunk is a `sway` face, whose `vt` carry its corners' weights in the wind, so there's nowhere to put texture
coordinates; and the ground's trees and rocks (`PropKit`, merged into each tile), the crowd (posed in
`RouteDressing.crowdPose`, its coordinates the crowd shader's flags) and a vehicle's or herd's meshes are copied by the
thousand into meshes that keep no texture coordinates of their own.

```json
"pine/sway":    { "texture": "base:bark.png", "project": "world", "normal": "base:bark-n.png", "tile": 1 },
"boulder/rock": { "texture": "base:rock.png", "project": "world", "normal": "base:rock-n.png", "tile": 2 },
"man/clothes":  { "texture": "base:knit.png", "color": "#2b6cb0", "project": "world", "normal": "base:knit-n.png", "tile": 0.12, "contrast": 0.6, "bump": 0.6 }
```

The same fields as `box` but `grain` and `rotate` (the picture's height runs up each face). `WorldSurfaces.swift` has it
all:

1. **When a model is read** (`ModelLibrary.convert`), a world projection's faces (plain, drape or sway) are marked with
   their look's place in the vertex colour's alpha (`WorldSurfaces.alpha`): Bikar's own looks in places 0–15, the ride's
   map's in 16–31, each library's looks (`ModelMaterials.worldLooks`: picture, normal map, tile, contrast, bump) in the
   order of their materials' names. Nothing else about the face changes, so the mark goes wherever the face is copied.
   Far and distant versions aren't marked (their colours; the picture's average with `own`).
2. **The world's lit and foliage shaders** (`WorldShaders.litShader`'s `surfaces`, the props' and the foliage's materials)
   lay the look's picture on marked faces (`WorldSurfaces.body`, `decl`): across each face, level, and up it (a face
   within 11° of flat from above, its top to the north), in metres from the face's flat normal, with `VernacularShader`'s
   frame, level of detail from the unwrapped coordinate (so the repeat's seam never picks the smallest mipmap) and fade
   to the plain colour from 80 to 190 m and where a copy would shimmer (its maths copied: that file is the houses').
   What sways or bobs (kinds 1 to 3 in `WorldShaders.animate`) is laid where it stands at rest, the same sums undone, so
   bark and cloth move with the tree and the spectator. The detail multiplies the faces' colour, so a tint keeps its
   colour; close to, on Spectacular and Ultra, the normal map bends the normal (an analytic tangent frame: no
   derivative signs to get wrong). SceneKit hands the shader the vertex colour times its alpha: the shader divides it
   out, on the props and foliage materials only (`wSurfK.z`), so a marked face keeps its colour with the looks off.
3. **The pictures** are one atlas a world (`WorldSurfaces.install`, from `RideSceneView` as the world's materials are
   made): each different picture in a 256 px cell (one copy in 240 px, 8 px of the copies round it, so mipmaps to the
   fourth have no seams), stored as its detail (each pixel over the picture's average, a quarter of it, linear), the
   normal maps in as many rows under them on Spectacular and Ultra; each place's numbers in a 32-texel float texture.
   Bikar's own pictures are read for it and let go of; a map's go through `MapTextures` and its budget.

**What it costs,** with Bikar's own looks (11 looks in 8 pictures):

- *Samples a pixel:* none on unmarked faces (one compare of the colour's alpha). On marked faces: one exact read of the
  place's numbers, one atlas sample, and a second for the normal map on Spectacular and Ultra within 110 m; a few dozen
  ALU operations for the frame and the un-sway. Bark, rocks and clothes are a small share of the pixels in a ride (the
  leaves, the ground and the sky are most of them).
- *Textures a ride loads:* the atlas alone: 1024 × 1024 px with the normal maps (5.3 MB on the GPU with its mipmaps),
  1024 × 512 without them (2.7 MB), and 512 bytes of numbers; nothing per picture. It's made in 80–110 ms as the
  world's materials are (in the simulator); the pictures it's made from are let go of.
- *Frame time:* a forest of 623 trees, plants and rocks from `PropKit`'s meshes (30k triangles) round a road at
  2556 × 1179, in the simulator (`WorldSurfaceCostTests`, `TEST_RUNNER_BIKAR_SURFACE_COST=1`): no difference off, on
  and with normal maps (about 0.6 ms a frame each; the simulator's GPU is the Mac's). Riding Velora's Lakeside forest
  in the simulator (`-bikar-perf`, with and without `-bikar-off surfaces`): 60 fps both on Spectacular (331k triangles
  in view) and on Ultra (492k, 205k of them the ground's trees), and on the Corniche's palms. A phone's numbers need a
  device: `-bikar-off surfaces` turns them off to compare.
- *By graphics level:* the pictures are drawn on every level, their normal maps on Spectacular and Ultra only. If a device
  on Balanced or Smooth is short of frame rate, `install` can be left out there (the faces keep their colours).

## The library: `Base/textures`

Forty-two surfaces, each a 512 px colour picture and its DirectX normal map (256 px for the six laid in the world's
metres), CC0 from ambientCG and Poly Haven, 36 MB on disk in all (`Base/textures/CREDITS.md` has each source, author
and real size). A 512 px picture is about 1.4 MB on the GPU with its mipmaps, and a ride loads only those its models
name, each once ("What a ride loads", below).

| Group | Surfaces | On disk |
|---|---|---|
| Shared | `timber`, `planks-weathered`, `stone-wall`, `brick`, `bark`, `thatch`, `render` (trowelled), `rust-metal`, `painted-metal` (a clean powder coat), `gravel`, `kerb`, `roof-tiles` | 11.8 MB |
| World (scenes, street, country) | `cobbles`, `concrete`, `corrugated` (galvanised corrugated iron), `painted-planks`, `stone-mossy` | 3.7 MB |
| Machines (vehicles, boats, aircraft, race, buildings, the packs' landmarks) | `stone-blocks` (ashlar: Portland stone, dressed stone), `slates`, `metal-plates` (riveted plate), `rubber`, `canvas` | 4.5 MB |
| Nature (world projections) | `bark-oak` (broadleaf trees, the olive, dead and fallen trees), `bark-palm` (the palm's rings, the birch's marks), `rock`, `cliff` (Mars's rocks, the sea stacks, the scenes' red rocks), `knit` (a fine knit: the crowd's tops, Mars's suits), `denim` (their trousers) | 3.6 MB |
| Variants (below) | `painted-metal-worn`, `corrugated-rusty`, `timber-weathered`, `planks-dark`, `brick-yellow`, `brick-old`, `render-rough`, `plaster-old`, `granite`, `roof-shingles`, `roof-tiles-old`, `stone-coursed`, `stone-rustic`, `hull-plates` | 13.1 MB |

The conifers take `bark`, the tumbleweed and the crowd's hair `thatch`, the cactus `bark-oak` lightly. `checker.png` is
a debug picture (eight squares across a copy, an arrow up each, its right half dark so a mirror shows).
`Tools/textures/fetch_base_textures.sh` downloads and makes them all again, byte for byte (checking each source's
SHA-256; `ONLY="rock cliff"` makes just some, `NORMAL_SIZE=256` the normal maps smaller; a grey source is written in
RGB, since the GPU reads a one-channel picture as red); `Tools/textures/make_checker.py` draws the checker. Every
picture runs the same way: grain, boards, bark and corrugations up it, courses and strata across it.

## Variants, and what a ride loads

**Variants** give a model another look of the same material (their sources are in `Base/textures/CREDITS.md`):

| Name | For | Taken by |
|---|---|---|
| `timber-weathered` | grey, split working timber | the farms' fences and gates, the folds, the trough gates, the pasture, the avalanche fences, the fishermen's beach, net rack and lobster pots, vine posts, the washing line, the scarecrow |
| `planks-dark` | dark weathered boards | the alpine huts, the hay barns, the wood stores' and feeding rack's roofs, the ski lift's hut, the forest cabins' boards and doors |
| `stone-coursed` | flat stones laid in courses | the temperate farm's, fold's and trough gate's dry-stone walls (the warm ones keep their rubble), Rocca di Trefoglio |
| `stone-rustic` | rock-faced blocks | the promenade's sea wall, the groynes, the summits' cairns, the harbour light's base, London's river and railway bridges |
| `granite` | grained granite | the shared `granite`: troughs, fountains, fingerpost and summit stones |
| `brick-yellow` | London stock brick | London's railway bridges and Vauxhall Bridge |
| `brick-old` | old thin red brick | the Tower, Westminster Abbey, Battersea Power Station, the park gates (London's and Richmond's) |
| `render-rough` | rough-cast render | the shrine, the harbour light, the roadhouse, Velora's lighthouses and observatory |
| `plaster-old` | limewash flaking off | the cactus stand, Mulino Otto |
| `roof-shingles` | wooden shingles | the shared `shingles` (the alpine hut, shrine and well), the onion-dome church |
| `roof-tiles-old` | old clay tiles | the vine hut, the warm well, Cappella del Colle |
| `painted-metal-worn` | chipped paint | metal out in the weather: farm gates and churns, quay bollards and tables, the ski lift, the snow cat, the wind pump, the fish stall, the harbour crane |
| `corrugated-rusty` | rusty corrugated iron | the hay barns', the sawmill's and the boathouse's roofs |
| `hull-plates` | welded, painted steel plates | the ferry's and HMS Belfast's plating, a Molo Nuovo hull, the harbour crane, the Mars habitats' panels |

**How they're assigned: by name, per model.** A variant is a `<model>/<name>` entry beside the shared name, written by
the rules files' `$materials` (`surfaces-world.json`'s are generated for the models whose OBJ uses the name), so no
OBJ changes and no code: a farm's `timber-post` is `timber-weathered` while a bench's stays `timber`. Every copy of a
model takes the same variant. Picking one for each copy by where it stands would cost a draw call a picture a square, and
most of what varies along a road is different models anyway (a farm, a fold, a well). Tile changes are free (a look is its
picture, normal map, contrast and bump): only a new contrast or picture adds a look.

**What a ride loads.** Only what its models name: `ModelTextureShader.material` makes a look's material the first time
a placed model needs it, and the picture is read then. `WorldMaterials.projectedPicture` uploads each picture once a
world, and every look that names it shares it. Measured in the simulator (Spectacular, 45–55 s into each ride; a 512 px picture with its mipmaps is 1.4 MB, its normal map the same):

| Ride (where) | Looks | Pictures (and their normal maps) | On the GPU |
|---|---|---|---|
| Velora, Lakeside's start (Lago) | 41 | 27 | 76 MB |
| Velora, Figure of Eight at Otto | 45 | 25 | 70 MB |
| Velora, Figure of Eight's farmland | 39 | 22 | 62 MB |
| Velora, Trefoil at San Vito | 40 | 23 | 64 MB |
| Velora, the Harbour Circuit (Porto) | 38 | 22 | 62 MB |
| London (a bridge, a street) | 18 | 13 | 36 MB |

`painted-metal` is the most shared (six or seven looks a Velora ride: the vehicles' paint, the race arches, the town's
iron and the farms' steel), then `planks-weathered`, `canvas` and `metal-plates` (three each). Bikar's own pictures are
read for the upload and let go of, as the atlas's are, so they take none of the base's 64 MB decoded budget; a map's own
go through `MapTextures` and its map's budget. On Balanced and Smooth there are no normal maps: half the above.

Bikar's own world projections are one atlas whatever the ride (`WorldSurfaces`, above): 12 looks in 8 pictures and
their normal maps, 1024 × 1024 px, 5.3 MB with its mipmaps. The Mars crowd's suits share the crowd's fine `knit`, at low
contrast: another picture would add a row.

## The ground: photographs by kind

The ground of Bikar's own worlds (Velora, the generated worlds, London's and Richmond's parks and verges) is drawn in
photographs by what it is, not by model: AGENTS.md "The ground in photographs by kind" has the format
(`ground.kinds` in Base/theme.json or a map's theme). The pictures are the library's `ground-*.png` (14 of them: three
grasses, three forest floors, two earths, a gravel and a dirt shoulder, two sands, snow and paving slabs, 8.9 MB on
disk; the slabs are drawn and the dirt evened out by `Tools/textures/make_ground.py`) and its
`rock`, `cliff` and `concrete`, which the ground reuses and never changes.

**How it's drawn** (`GroundPhotos.swift`):

- *What the ground is made of* rides with each vertex in a second texture channel (`WorldModel.groundLook`, beside its
  colour): how dry (snow −1, grass 0, soil ½, sand 1) and how covered (paving −1, a road's shoulder −½, open 0, forest
  floor 1). Two numbers blend between vertices as the colours do, so kinds meet without seams; the shader turns them
  into eight weights and adds rock by steepness.
- *The country's colours* under them are data too: `Base/country.json` (`CountryBook`), each kind of ground's two
  colours, by name (`coast-grass`, `pasture`, `wheat`, `lavender`, `verge`, `rock-alpine`, `city-asphalt`…). Where the ground turns to its country's
  rock follows the rock photograph's own `from` and `blend` (`CountryLook.rockSlopes`), so the two change together, and
  under a closed wood the colour goes to leaf litter and the sky's light dims (`Forests.canopyLook`).
- *Hillsides, sand and snow* (`CragShader.swift`), at every graphics level, for what reads from 100 m to 5 km: red rock
  (the desert's, Mars's) in level beds of cream, coral, red and violet; snow that lies on the ledges and leaves the
  faces; scree in gullies through steep turf. Spectacular and Ultra also lay the rock's own normal maps 41 and 150 m
  wide, so a face has ribs that catch the sun, and give sand its ripples and snow its drifts. The colours are
  `shading.tints` (`bed-…`, `scree`, `sand-…`, `snow…`, `rock-…`).
- *The pictures* are two texture arrays (colour and normal map), one slice a picture, so the ground binds two
  textures however many kinds it draws, and every kind's numbers ride in one struct argument.
- *Against repetition:* a kind's pictures come in patches tens of metres across; within them a smooth noise cuts the
  ground into pieces a few metres across, each showing its picture at an offset and a quarter turn of its own, two
  neighbouring pieces blended where their pictures say (Inigo Quilez's "texture repetition").
- *From 10 m out:* a grass photograph has little between its blades and the next copy, which is the scale the chase
  camera sees at 10 to 60 m. So the kind's first picture is laid again in broad copies, six times as big and turned an
  odd angle, fading in from 8 to 30 m. They come in pieces of their own, about 15 m across, each at an offset of its
  own, so they don't make a grid from a high camera either. On Balanced they take the close picture's place beyond
  25 m, so that level still reads one picture a pixel.
- *In clumps:* a kind's `clumps` shade it from the thin ground between its clumps to the thick of them, a few metres
  across: the scale between a blade and a field.
- *A country road's verge* is drawn by the pixel, not the vertex (the nearest ground's vertices are 6 m apart, wider than
  a verge): on the nearest ring the ground's alpha carries how far it is past the road's edge (`WorldModel.vergeOut`,
  `GroundPhotos.packed`), and the shoulder's `verge` says where its gravel ends, how ragged its line is, and how deep the
  longer grass beyond it stands. Smooth, and towns, deserts, snow and Mars, keep the verge in the ground's colours.
- *Across the land:* each kind's `tint` shades broad patches (dry grass among the green, darker litter), the ground's
  mottle runs through it all, and the country's colours are the base: the pictures are their detail.

**What it costs** (`GraphicsProfile.groundPhotos`; `-bikar-off groundphotos` turns it off to compare on a device):

| Level | Pictures | GPU memory | Texture reads a ground pixel |
|---|---|---|---|
| Smooth | none: the plain ground's grain | 0 | 3 within 190 m, 1 beyond |
| Balanced | colour at 256 px, no normal maps; one picture a pixel | 5.7 MB | 4 within 160 m, 2 beyond |
| Spectacular | colour 512 px, normal maps 256 px; the two strongest kinds; anisotropic ×4 | 28.3 MB | one kind: 9 close, 11 to 70 m, 9 to 260 m, 3 beyond; two kinds meeting: 14–18; rock (seen from two sides): 13–17 |
| Ultra | as Spectacular, normal maps to 110 m and photographs to 360 m; anisotropic ×8 | 28.3 MB | as Spectacular, further out |

The reads count the noise texture's too (the pieces, the patches, the mottle), and leave out the cloud shadows' two,
which every level draws. The memory is the two arrays with their mipmaps, for Bikar's 17 pictures, on any of
Bikar's own worlds (Velora, the generated worlds, London, Richmond): every kind is loaded, whichever the ride shows.
Beside Velora's model pictures (62–76 MB on Spectacular, "What a ride loads" above) the ground adds 28.3 MB. Its pictures
are decoded only for the upload (`WorldSurfaces.picture`, as the models' are) and let go once each is copied into its
array, so they take none of the base's 64 MB decoded budget; a map's own kinds go through `MapTextures` and its map's
budget, as all its ground's pictures do.
`GroundPhotosTests.frameTimeByLevel` (`TEST_RUNNER_BIKAR_GROUND_COST=1`) draws a strip of every kind filling a
2556 × 1179 view: in the simulator, on a Mac's GPU, a frame took 0.43 ms with the grain, 0.62 ms on Balanced, 1.39 ms on
Spectacular and 1.79 ms on Ultra (wall-clock medians; the simulator's GPU timestamps aren't usable). It hasn't been
measured on a phone yet.

## The roads

A road is the biggest thing on the screen, so on Spectacular and Ultra each surface (`RoadSurface`) is a photograph:
tarmac, gravel, setts, planks and concrete, from `Base/theme.json`'s `shading.road`.

```json
"shading": { "road": {
  "tarmac":    { "texture": "base:road-tarmac.png", "normal": "base:road-tarmac-n.png", "tile": 1.2, "contrast": 1.7, "bump": 1.4 },
  "boardwalk": { "texture": "base:timber-weathered.png", "normal": "base:timber-weathered-n.png", "tile": 1, "contrast": 0.7, "turned": true },
  "cracks":    { "texture": "base:road-cracks.png", "tile": 5, "contrast": 0.55 } } }
```

- **Parts:** `tarmac`, `gravel`, `cobbles`, `boardwalk`, `concrete` and `cracks`. All six are needed, or the roads keep
  their drawn patterns.
- **Fields:** `texture`, `normal` (DirectX's, green down), `tile`, the metres a copy covers (0.25–60, and a whole number
  of them in 240 m, where a road's coordinates start again), `contrast` and `bump` (0–3, default 1), and `turned` (a
  quarter turn, so boards up the picture lie across the deck).
- **How it's laid** (`RoadPictures.swift`): in the road's own metres, across it and along it, so it follows every bend,
  with anisotropic filtering, since a road is always seen at a low angle. The picture is its detail over its own average,
  times the road's colour, so the road is the same colour near and far, and on every graphics level.
- **Its age:** each 48 m or so of each half of a road is a shade of its own, with a joint where two meet. Some 20 m
  lengths have `road-cracks.png` laid on them: red is open cracks, green bitumen seals, blue where the surface has lost its
  stone. `Tools/textures/make_road.py` draws it. They keep off the centre line, and out of cities' and villages'
  streets and the start and finish, which are kept up (`RoadPictures.kept`). The centre line is worn thin in places.
- **Its country's:** `Base/country.json`'s `roads` give each country its tarmac's colour (every level, in the mesh's own colours, so it costs
  nothing) and its wear: dust, frost, a street's repairs or leaves (`RoadPictures.worn`, Spectacular and Ultra, in the mesh's third
  texture coordinates). A village's streets wear as a town's do. Frost makes the cracks above commoner, wears the road's stones proud, runs tar over cracks across it and along it, and breaks its edges to gravel. A little `street` (under 0.45) gives trenches and patches but no iron covers, which are a town's.
- **Its wear** (every level, `WorldShaders.road`): two wheel tracks a lane, polished paler, a line of oil between them, dust
  at its edges and patches laid in one lane, never over the centre line. Spectacular and Ultra add streaks drawn out along
  it and the joint between its two halves.
- **Pavements:** a city street's (`RouteDressing.sidewalk`) are part of the road's mesh, drawn by its shader (its kind 5) on
  every level: kerbstones 0.8 m long, then flags in rows with joints, each its own shade; on Spectacular and Ultra with the
  concrete's grain. They get wet as the road does.
- **Its colours:** `shading.tints`' `road-paint` (the white lines), `road-dust`, `road-leaf`, `road-iron` (a manhole's cover), `pavement` (linear light) and `kerbstone`
  (over the pavement's colour).
- **Its edge:** the outermost 15 cm is ragged close to (outside the coloured edge line, which stays one clean band), the verge's gravel (or sand, or snow) lying over it, except along a
  pavement, on a bridge and at a junction's mouth. The coloured edge lines are paint by day on every
  level: 20 cm wide, lit and shaded as the road is, the stone's grain showing through. At sunset they are mostly paint, with a little light in it; by night they are 37 cm strips of
  light. A map's own (`road.lines`), the grid country's, a tunnel's and an indoor road's glow all day.
- **Its shine:** dry, it takes a low sun's glow and the horizon's colour at a low angle, in the sky's own colours; wet, it
  mirrors more of the sky than Balanced's does.
- **What it costs:** two texture arrays, 10.5 MB on Spectacular and 16.8 MB on Ultra (whose normal maps are 512 px, not
  256), and 1–3 more texture reads a road pixel (colour; its normal map within 60 or 90 m; the cracks where there are
  any; one of noise for the streaks). No more triangles or draw calls. Smooth and Balanced take no pictures. `-bikar-off roadphotos` compares.

## Houses: the building atlas

The village houses, and anything else built of a building material (a material's `build` in materials.json: the
roadside farmsteads' `build-*` faces), take photographs through the building atlas rather than projected textures, so
every village keeps its style (`villages.json` says what each house is built of and what colour it is).

- **The pictures:** one per building material, in an atlas laid out as the drawn pattern's (`BuildingAtlas`): 4 × 4 tiles
  of 256 px in `ModelMaterials.buildMaterials`' order, each a 240 px repeat with 8 px of the same picture wrapped round
  it, so the GPU's mipmaps (2 × 2 boxes that never cross a tile's edge) don't bleed one material into the next.
  `Base/textures/build-photos.png` holds the colours, `build-photos-n.png` their normal maps (DirectX's).
  `Tools/textures/fetch_build_photos.sh` downloads the eleven sources that aren't already in the library (pinned by
  SHA-256), and `Tools/textures/build_atlas.swift` lays both atlases out from `Tools/textures/build-atlas.json`.
  Base/textures/CREDITS.md lists each.
- **The numbers:** `Base/theme.json`'s `shading.build`:
  ```json
  "shading": { "build": { "photos": "base:build-photos.png", "normals": "base:build-photos-n.png",
                          "materials": { "brick": { "tile": 1, "chroma": 0.6 }, "slate": { "tile": 2.5, "chroma": 0.4 } } } }
  ```
  For each material: `tile`, the metres a copy covers (0.1–50); `contrast`, how strongly its detail shows (0–3, 1 as
  photographed); `chroma`, how much of its colours' differences come through as well as its light and shade (0–1: a
  red brick's grey mortar at 1, the house's colour all over at 0); `bump`, its normal map's depth (0–3);
  `weather`, how weathered it is (0–1, 0 left out): patches the sun has faded and streaks where the rain runs down, on
  Spectacular and Ultra. A material it
  leaves out keeps the drawn pattern (flint does). A map's theme can give `shading.build` too: it's checked,
  but only Bikar's own is drawn yet.
- **How it's drawn** (`VernacularShader.swift`, `BuildPhotoAtlas.swift`): the photograph is laid on in world metres
  across each face and down it (on the level, east and south), courses level, shifted from house to house by the
  house's seed. Its colour is the picture over its own average (each tile's mean, read once from the atlas) times the
  house's colour, mixed from its light and shade towards its colours by `chroma`, by `contrast`. Its bumps tilt the
  face's normal on Spectacular and Ultra (`WorldMaterials.modelNormals`); the normal atlas isn't loaded below them.
  Like the drawn pattern it fades back to the house's colour from 80 to 190 m, and where its mipmap would be smaller
  than a few texels.
- **Cost:** two 1,024 px textures (about 5.6 MB each on the GPU with their mipmaps, the normals only on Spectacular and
  Ultra), two samples on a built face within 190 m (four on a weathered one on Spectacular and Ultra), and nothing on anything else.
- **Comparing:** `-bikar-build-photos off` draws every material's drawn pattern instead. `-bikar-perf` prints how
  many materials have photographs and whether their bumps are on.

## Bikar Models' material panel

`Tools/ModelViewer/MaterialPanel.swift`, the toolbar's palette button (or launch with `-materials`): choose any model
file (the base's, a map's as `<map>:<name>`, or one in Your Models as `your-models:<name>`; it follows the list's model when that has an OBJ file, its lighter and
Ultra versions too), one of its materials, a picture, and where it's laid (**Laid in**: the model, `box`, or the world,
`world`), its tile, grain and turn (`box`), contrast, own colours and bumps. The model shows as the app reads it, with
each change; a world projection is drawn with the world's own maths. **Checker** shows the checker in the picture's
place. **Save** writes the model's materials.json as `ModelMaterials.encoded` writes it (sorted: only the changed lines
change), as `<model>/<material>` (this model only) or the plain name: Base/materials.json for Bikar's own, Your
Models' for yours. In the app from bikar.app, Bikar's own are inside the app and read-only: **Copy to Your Models** (the
toolbar) makes the model yours to change (`YourModels`, `ModelCopy`), and Bikar Maps' Look copies it into a map from
there. A grey picture (a map's) shows grey, as the app
draws it. Launch flags for shots: `-materials-model <file> -materials-material <name> -checker -materials-zoom 0.6
-materials-height <m> -snapshot <png>`.

## The surfaces, model by model

Three rules files name every face that takes a picture (`Tools/textures/surfaces-<group>.json`, below), and the looks
those names take are in the libraries' materials.json.

**The world** (`surfaces-world.json`): every scene (`Base/models/scenes`), piece of street furniture (`street`)
and country prop (`country`). Each surface is textured
**once, under a plain name** in Base/materials.json (`stone`, `timber-post`, `planks-x`, `iron`, `straw`…), so every
model that names a face so takes the same look; a model that needs its own scale writes `<model>/<name>` beside it. A
tint keeps its name and takes its picture as `<model>/paint` (the beehive's and the flower trough's painted boards).
Contrasts are shared where they can be (one draw call a look a square at most). A farmstead's house and barn (its
`footing` parts) are kept for the villages' building materials.

| Names | Picture (`base:`) | Tile (m) | Contrast | On |
|---|---|---|---|---|
| `timber-post`, `timber-x`, `timber-z`, `drape-timber`, `drape-timber-x`, `drape-timber-z` | timber | 0.8 | 1 | posts, rails, beams, benches: the grain up, along x or along z |
| `planks`, `planks-x`, `planks-z` | planks-weathered | 1.6 (0.2 m boards) | 1 | sheds' and huts' boards, decks, crates |
| `painted-planks`, `painted-planks-x`, `painted-planks-z`, `painted-post` | painted-planks | 1.6 | 0.55 | painted boards and posts: signs and arms, boats, beach things, snow poles |
| `logs`, `logs-x`, `logs-z` | bark | 1.2 | 1 | log piles, stumps, trunks, woodpiles |
| `straw` | thatch | 0.6 | 0.8 | hay bales and stacks |
| `stone` | stone-wall | 2 | 0.7 | dry-stone and rubble walls |
| `stone-dressed` | stone-blocks | 2.4 | 0.7 | coursed cut stone: wells, a hut, kerbs, staddle stones |
| `stone-mossy` | stone-mossy | 2 | 0.75 | the alpine farmstead's walls, the alpine well |
| `granite` | granite | 1 | 0.7 | stone monoliths: troughs, fountains, markers |
| `rock` | rock | 2 | 1 | grey boulders and stepping stones, the ibex's and the marmots' rocks |
| `rock-red` | cliff | 2.5 | 1 | the desert's and Mars's rocks and stacks |
| `cobbles` | cobbles | 2 | 1 | the villages' squares |
| `concrete`, `drape-concrete` | concrete | 2.7 | 1 | pads, plinths, supports, a flat roof |
| `gravel`, `drape-gravel` | gravel | 1.9 | 1 | a burrow's mound, cairns' footings |
| `steel`, `drape-steel`, `iron`, `painted-metal` | painted-metal | 1.5 (`painted-metal` 2) | 0.6 | galvanised posts, gates and churns; cast-iron lamps and bollards; painted panels |
| `rust`, `drape-rust`, `rust-paint` | rust-metal | 1 | 1 | the rusty hoardings |
| `corrugated` | corrugated | 1.8 | 1 | the cargo yard's containers (6 m a copy: a container's ribs) |
| `tiles` | roof-tiles | 2.5 | 0.7 | the shrine's roof (never a house's; the vine hut and the warm well take `roof-tiles-old`) |
| `shingles` | roof-shingles | 1.4 | 1.1 | the alpine hut's, shrine's and well's wooden shingles |
| `slate` | slates | 1.5 | 0.8 | the well's slate roof |
| `render`, `terracotta` | render | 1.5, 0.8 | 1 | the fuel stop's and a shrine's walls; jars and a planter |
| `beehive/paint`, `flower-trough/paint` | painted-planks | 1.2 | 0.55 | tints: the hive's and the trough's painted boards in each copy's colour |

Some models take a variant of a shared name, as `<model>/<name>` in the file's `$materials` ("Variants", above):
the farms', folds', gates' and fishermen's timber is `timber-weathered`; the alpine huts', barns' and wood stores' boards
`planks-dark`; the temperate farm's, fold's and gate's walls `stone-coursed`; the sea wall, the groynes and the summits'
cairns `stone-rustic`; the shrine's whitewash `render-rough` and the cactus stand's `plaster-old`; the vine hut's and the
warm well's roofs `roof-tiles-old`; the hay barns' and the sawmill's roofs `corrugated-rusty`; and the metal out in the
weather (farm gates and churns, quay bollards and tables, the ski lift, the snow cat, the wind pump, the fish stall)
`painted-metal-worn`, while the town's (lamps, bollards, café tables, signs, railings) keep the clean `painted-metal`.

**The machines** (`surfaces-machines.json`): the vehicles, boats, aircraft, race furniture and buildings in Base,
and the built-in maps' landmarks, bridges, boats and set pieces, by `<model>/<name>` in each library's materials.json
(written from the file's `$materials`). Painted bodywork and hulls take `painted-metal` at a low contrast (0.15–0.4)
over their tint, so a pickup or a yacht stays clean; tyres `rubber`; plating and decks `metal-plates`; sails, envelopes
and bunting `canvas`; boats' boards `planks-weathered`; the barge's cargo, the roadhouse's cladding and Velora's
containers and boathouse roof `corrugated`. The race arches' frames are painted tube: `painted-metal` at 2 m a copy and
0.15. London's and Richmond's landmarks are named by colour classes, `london:*` and `richmond:*` (Portland stone in
`stone-blocks`, brick, painted iron, slate roofs on faces that look up and tile roofs on pitched ones, lead), keeping
tiny faces (figures, finials) and the modern glass towers, cars and city-kit parts as they are; Velora's by model
(render, stonework, rubble, roof tiles and slates, metalwork, plating, copper, boards).

**Nature** (`surfaces-nature.json` and Base/materials.json): world projections (above) on every tree's trunk
(its `sway` faces: `<tree>/sway`, the palm's trunk `sway-bark` apart from its fronds), the dead and fallen trees'
bark, the rocks (`<rock>/rock`: `rock` for the grey, `cliff` for Mars's and the sea stacks), the cactus, and the crowd's
clothes and hair (the tints `clothes`, `clothes-legs`… and `hair`, `knit`, `denim` and `thatch` under each copy's
colour).

## Naming surfaces: `apply_surfaces.py` and the rules files

Most of Bikar's scenery is one `plain` material in vertex colours, and it's baked from code (`BikarTests/SceneBake.swift`
for the scenes, `VillageExport.swift` for the houses, `ModelExport`, `BridgeBake`,
`Tools/models/city_*.py`), so a `usemtl` edit made by hand is lost the next time a bake runs. The names live in rules
files instead, `Tools/textures/surfaces-<group>.json`, and `Tools/textures/apply_surfaces.py` writes them into the OBJ
files: each face a model's rule matches (by its colour, its part, the way it faces, the shape of the piece it's part
of, where it is) takes the rule's material. Run it on the models you've
just baked. Many of the others have been worked on by hand since, so writing them all needs `--all`, and undoes that.

```
python3 -I Tools/textures/apply_surfaces.py --only scene-well     apply the rules to the models named (those you've just baked)
python3 -I Tools/textures/apply_surfaces.py --check           exit 1 if a file isn't as the rules make it
python3 -I Tools/textures/apply_surfaces.py --explain scene-well   each part's colours and pieces, and what they become
python3 -I Tools/textures/apply_surfaces.py --explain london:tower-bridge
python3 -I Tools/textures/test_apply_surfaces.py              its tests (CI runs them)
```

- **Only `usemtl` lines change:** an existing one renamed, or a new one inserted where the material changes. The
  vertices, the faces, their order, their colours and every other line stay byte for byte, so the model draws the same
  until materials.json gives the new name a picture. Running it twice changes nothing.
- **A model's versions** (`.hi`, `.far`, `.mid`, `.distant`) take the same rules, so a picture's own colour (`own`)
  shows on them too, unless the file says otherwise (`$versions`).
- **Its materials:** a file's `$materials` are written into each library's materials.json (its other lines as they
  are), and `--check` catches a hand edit to them.

### The rules

```json
{
  "$about": "What this file covers.",
  "$colours": { "wood": { "hsv": { "h": [18, 42], "s": [0.3, 0.75], "v": [0.2, 0.7] } } },
  "$sets": {
    "timber": [
      { "when": { "colour": "wood", "shape": "post" }, "material": "timber-post" },
      { "when": { "colour": "wood", "along": "x" }, "material": "timber-x" },
      { "when": { "colour": "wood", "along": "z" }, "material": "timber-z" }
    ]
  },
  "scene-well": [
    { "use": "timber" },
    { "when": { "colour": "#9c9380" }, "material": "stone-dressed", "note": "the well's wall and the trough" },
    { "when": { "material": "drape", "colour": "wood" }, "material": "drape-timber-x" }
  ],
  "london:*": [
    { "when": { "model": ["black-cab*", "the-shard"] }, "keep": true },
    { "when": { "colour": { "hsv": { "h": [185, 250], "s": [0.06, 0.5] }, "luma": [0.18, 0.7] }, "normal": { "y": [0.25, 1] } }, "material": "slate-roof" }
  ],
  "$materials": { "london": { "slate-roof": { "surface": "slates", "tile": 3, "contrast": 0.9 } } }
}
```

**Its keys.** A model's name (its file's name without `.obj`, as materials.json's `<model>/` prefix), or a pack's
(`london:tower-bridge`, Maps/london/models), either with `*` and `?` for several (`light-cycle-*`, `london:*`), lists
rules. A model's rules are its own key's first, then each pattern's that names it, in the file's order; every key that
names a model is in one file. The rest are optional:

| Key | What it gives |
|---|---|
| `$about` | What the file covers. |
| `$colours` | Named colours, for `colour` (below). |
| `$sets` | Shared lists of rules, used in place with `{"use": "<set>"}`. |
| `$versions` | Which of a model's versions it names: `["", ".hi"]` leaves the lighter ones in their materials. Default: all. |
| `$colour` | How a face's colour is read: `"first"`, its first corner's (the default: a bake shades some faces corner by corner, a log's cut end or a well darkening to its rim, and each face of a run starts on the same kind of corner), or `"mean"`, its corners' mean. |
| `$materials` | `{library: {"<model or pattern>/<name>" or "<name>": fields}}`: materials.json's fields, and `"surface": "<name>"` for Bikar's own picture and its normal map laid on in the model's frame (`base:<name>.png`, `base:<name>-n.png`, `"project": "box"`). A pattern gives one entry for each of the library's models it matches; an entry keeps the fields it doesn't give (a colour). |

For each face, the **first rule that matches** gives its material; a face no rule matches keeps its own, and so does
one whose rule says `"keep": true` in place of a material (a farmstead's houses, before the rules for the rest of its
yard; London's glass towers). `note` is a comment.

`when` (every key given must hold):

| Key | What it tests |
|---|---|
| `material` | The face's material in the file, by exact name, one or a list. Default `plain` and `drape`; `sway` can be named. Never a tint, `glow…`, or another look the game draws its own way. |
| `model` | The model's name (without its library), one or a list, with `*` and `?`: for a rule under a pattern. |
| `part` | The `o` part it's in, one or a list, with `*` and `?`; `""` is the root, before any `o`. |
| `colour` | Its vertex colour (`$colour`): `"#rrggbb"` (within 0.02 a channel), `{"hex": [...], "tolerance": t}`, `{"rgb": {"min": [r, g, b], "max": [r, g, b]}}` (0–1), `{"hsv": {"h": [deg, deg], "s": [lo, hi], "v": [lo, hi]}}` (`h` wraps when the first is larger), `{"luma": [lo, hi]}` (Rec. 709's weights), a name from `$colours`, or a list of these (any one). Several tests in one object must all hold. |
| `facing` | The side it looks out of (its outward normal's largest axis): `up`, `down`, `side` (either of the next two), `x`, `z`. |
| `normal` | Its outward normal, `{"x": [lo, hi], "y": …, "z": …}` (−1 to 1): `{"y": [0.25, 0.97]}` is a pitched roof's face. |
| `shape`, `ratio` | Its piece's shape: `post`, `beam`, `slab`, `panel` or `block`, elongated by `ratio` (default 3). |
| `along` | Its piece's longest axis, `x`, `y` or `z`: the grain a rail or a plank takes. |
| `size` | Its piece's extent, `{"x": [lo, hi], "y": …, "z": …}` in metres. |
| `at` | Its centre in the model's frame (its part's `# pivot` added), as `size`. |
| `span` | Its longest side, `[lo, hi]` metres (`[0, 0.5]`: a figure's or a finial's facets). |
| `not` | Another `when` (without `material`) that mustn't hold. |

**Outward.** Bikar's bakes wind their faces clockwise, and London's bridges mix the two, so the tool reads which way is
out as `BoxProjection` does: a piece that encloses a volume by its signed volume, any other by the model's closed
pieces.

**A piece** is the faces of one part with the same colour that share corners (to the millimetre): a post's box, a
rail, a plank. With `w` its wider level side, `n` its narrower and `h` its height, it's a `post` if `h ≥ ratio·w`, a
`beam` if `w ≥ ratio·max(h, n)` (long and level: a rail, a plank, a long low wall), a `slab` if `h·ratio ≤ n` (flat),
a `panel` if `n·ratio ≤ min(h, w)` (upright and thin: a board), and otherwise a `block`.

**The new name** is 1–64 of `A–Z a–z 0–9 _ - .` and keeps the face's look: a plain name only takes plain faces, a
`drape-<word>` only `drape` ones (they lie on the ground), a `sway-<word>` only `sway` ones (a palm's trunk apart from
its fronds). It's never a tint (a tint's faces keep their name; give `<model>/paint` the texture instead), `glow…`,
`build…`, or another name the game draws its own way. Rules never feed themselves: no rule may take a name a rule of
the same model makes, so a second run finds nothing to do. The tool refuses a file that breaks these (exit 2), and
warns where a new name is one of materials.json's shared names that carry a colour (`metal`, `post`, `roof`…), which
the faces would take.

## Limits

- **Houses and barns stay out of materials.json.** Village houses (and `barn-timber`) take their walls and roofs from
  `paint-*` and `build-*` per village style (`villages.json`, `VernacularShader`); a texture in Base/materials.json
  would override every style. They take photographs through the building atlas instead ("Houses", above).
- **Walls, fences, barriers and boards drawn in code** (`RouteDressing`) take no pictures: only model files do.
- **Herds, flocks and the ground's plants** (`Herds.place`, `Flocks.ring`, `Model.merged`) draw a `box` material in its
  colours, as do a landmark's turning parts and the city kit's parts. A `world` material (bark, rocks, the crowd) is drawn
  on them as it is anywhere.
- **World projections** are measured in the simulator only: measure them on a device.
- **Wood stacks** take bark on their faces; real ones show cut ends, which a tiling picture can't.
