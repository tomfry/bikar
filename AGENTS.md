# AGENTS.md: making a Bikar map (`.bikarwad`)

This tells you, or your coding agent, how to make a map for Bikar: its roads and courses, its scenery, models and
textures, the riders' kit and the bots who race on it, all in one `.bikarwad` file that anyone can open, change and
share. A rider opens the file in Bikar and can ride it, and race friends on it, straight away.

> **Status.** `.bikarwad` is format 2 of Bikar's maps, and this file is its specification. **Working:** `bikar map
> new`, `check`, `hash`, `pack`, `unpack`, `preview` and `sign` on a map's folder or its `.bikarwad`; the app opens
> `.bikarwad` files (Files, AirDrop, Mail, Safari's "Open in Bikar", or **Add a map file** on its map screen), checks
> every file, warns before adding one the maintainer hasn't signed, and rides its routes solo in every mode.
> **Drawn:** everything below but a plain `base` height (a number) and a `world.network`: the base scenery of its
> regions and its lakes; `props.json`'s placements and the scenes they name, the models in `models/` (and Bikar's own,
> `base:`) with their far versions, their materials' colours, glows, textures and the looks below; all of `theme.json`
> (time of day, weather, sky, sun, light, fog, the ground's and road's textures and colours, the road's edge line,
> `pixelArt`, water and music); the terrain's hills, coasts and height grid (`heights.png`); the drawn map
> (`chart.json` and its picture; a painted one needs a `world.network`, so a map file's is its picture for now);
> theme.json's zones (looks that change along the lap, indoor stretches, gates) and sky pictures; doors that open; a
> map's own crowd; and the skins (with their armour) and cast, riding as the bots in solo rides. **Racing friends on
> it:** a private race on any map you've added, shared by code, link or QR code, with the map's ID in it and, if you
> give one, where to download it. Format 1 `.bikarmap` files (`docs/map-format.md`) still load, and their `map.json`
> is the same as below but for `"format": 1`. The example map is `Content/community/maps/inferno-run/`.

## What a `.bikarwad` is

A **zip of one folder of ordinary files**. Unzip it to change it, zip it again to share it. Rename one to `.zip` to
look inside. Nothing in it is code: it can't make the app do anything the app doesn't already do, and every file is
checked before it's used.

```
ember-loop/                 the folder; zipped, it's ember-loop.bikarwad
  map.json                  required: the map's name, its world and its routes (courses)
  theme.json                optional: sky, light, fog, ground, road, water, music, pixel-art look
  props.json                optional: where the models go
  materials.json            optional: how models are drawn
  models/<name>.obj         optional: 3D models, as OBJ text (and their lighter versions, <name>.far.obj and so on,
                            and their most detailed, <name>.hi.obj)
  textures/<name>.png       optional: textures
  skins/<name>.json         optional: rider kits
  scenes/<name>.json        optional: layouts of models that props.json places as one (a farmstead, a roadhouse)
  billboards/<name>.jpg     optional: pictures for the map's billboards (or .png), any shape
  roadside.json             optional: scenes the ride sets down along every road, by rules
  villages.json             optional: how the villages are built (styles, houses, squares, quays)
  life.json                 optional: what moves (balloons, boats, flocks, a launch's timeline)
  structures.json           optional: what the roads build by rule (numbered bends, avalanche galleries)
  landmarks.json            optional: what the landmarks are and where they stand (and set pieces, placed models)
  city-kit.json             optional: how a city is raised from its data's footprints (a city map)
  signs.json                optional: how the signs are drawn (a city's stations, a landmark's signs)
  viewpoints.json           optional: the roadside's viewpoints and picnic spots, and the places they point to
  heights.png               optional: the ground's heights, a greyscale grid (world.terrain.base says where)
  chart.json                optional: the drawn map: its picture (or painted by Bikar), its name and the names on it
  chart.png                 optional: the drawn map's picture, covering the map's box (or chart.jpg)
  crowds.json               optional: the map's own crowd, by country
  cast.json                 optional: the bots who ride the map
  preview.png               optional: the picture on the map's card (square, 512 px)
  signatures.json           optional: added by `bikar map sign`
  tools/                    optional: your own scripts and sources (how you made it); never part of the map
```

Only these names are read. Anything else makes the map fail its check, except `__MACOSX/` and `.DS_Store`, which are
ignored so that a Mac's **Compress** makes a working file, the pictures `bikar map preview` leaves in the folder
(`preview-profile.png`, `preview-map.png`), and a `tools/` folder of your own (the scripts or sources you made the map
with, as `Content/community/maps/inferno-run/tools/` holds the Python that draws its textures and models), which are never part
of the map, its ID or its `.bikarwad`. A `<name>` is 1–64 of `a–z 0–9 - _`,
lower case, starting with a letter or digit (`gate`, `lava-rock_2`); `models/<name>.far.obj`, `.mid.obj` and
`.distant.obj` are a model's lighter versions, and `models/<name>--<route>.obj` a copy of it baked for one route (Models,
below). No other folders, and no links.

**The zip** may be stored or deflated (any zip tool's defaults), and its files may sit at the top or all inside one
folder (compressing the folder itself), which is read as that folder. Bikar's own reader refuses anything else: encrypted
entries, links, absolute paths, `..`, backslashes, a name twice, names that aren't printable ASCII, zip64, archives
over several files, bytes that belong to no entry, a local header that disagrees with the central directory, an entry
over the limits below, or one that doesn't unzip to exactly its stated size and CRC-32.

**The map's ID** is worked out from its files, so there are no hashes to write by hand: change a file, zip again, and
it's a new version with a new ID. Riders racing each other must have the map with the same ID, so every phone rides
exactly the same road. It's the same zipped or unzipped. Precisely: take every file but `signatures.json`, write a
line for each, `<path> <size in bytes> <SHA-256 in lower-case hex>` and a line feed (`\n`), sort the lines by path
(byte order), join them with nothing between, and the ID is the SHA-256 of those bytes, in lower-case hex.
`bikar map hash` prints the lines. In Python:

```python
import hashlib, os

def map_id(folder):
    lines = []
    for root, dirs, files in os.walk(folder):
        if root == folder:
            dirs[:] = [d for d in dirs if d != "__MACOSX"]
        for f in files:
            path = os.path.relpath(os.path.join(root, f), folder).replace(os.sep, "/")
            if path in ("signatures.json", "preview-profile.png", "preview-map.png") or f == ".DS_Store" or path.startswith("tools/"):
                continue
            data = open(os.path.join(root, f), "rb").read()
            lines.append((path.encode(), b"%s %d %s\n" % (path.encode(), len(data), hashlib.sha256(data).hexdigest().encode())))
    return hashlib.sha256(b"".join(line for _, line in sorted(lines))).hexdigest()
```

## Make one, step by step

1. **Start a folder:** `bikar map new ember-loop` (a working one-route map with a climb and a sprint), or copy the
   example at the end of this file. To start from a real ride, `bikar map from-gpx ride.gpx ember-loop/` makes the
   whole map from a GPX track (its real heights, and OpenStreetMap's roads, buildings, trees and water: `bikar map
   from-gpx help`), as the Bikar Maps app does (`BikarMaps/README.md`).
2. **Lay the road and its profile** in `map.json` (below). Keep the route a closed loop and the legs closing.
3. **Check it:** `bikar map check ember-loop/` lists every error and warning, the loop's drawn length against its legs,
   and the map's climbing. Fix every error.
4. **Dress it:** `theme.json` for the look, models in `models/`, textures in `textures/`, placements in `props.json`,
   kits in `skins/`, riders in `cast.json`. `bikar map check` again after each.
5. **Look at it:** `bikar map preview ember-loop/` writes the profile and a top-down picture (`preview-profile.png`,
   `preview-map.png`) into the folder; `--card` also writes `preview.png`, the map's card picture, to keep or replace.
6. **Pack it:** `bikar map pack ember-loop/` writes `ember-loop.bikarwad` beside the folder and prints its ID; every
   file goes in as it is. (Any zip tool works too: zip the folder's contents, with `map.json` at the top of the zip,
   or the folder itself.) Open the file in Bikar (AirDrop it to your phone, or **Add a map file** on the map screen) to
   ride it; `bikar map unpack ember-loop.bikarwad ember-loop/` turns it back into the folder.
7. **Sign it (optional):** `bikar map keygen` once, then `bikar map sign ember-loop/` (or the `.bikarwad`): it puts your
   key in `map.json` as `author.key` (a new ID) and adds `signatures.json`. Signed maps show their author as checked;
   unsigned ones open after a security warning. Maps the Bikar maintainer signs show **Checked by Bikar**.

## Units and directions

Everything in metres on a flat plane: positions `[x, y]` with **x east and y south**; heights above the sea;
places along a route as **fractions of the lap** (0 at the start line, 1 back at it); gradients in percent (negative
downhill); directions in degrees clockwise from north (`90` faces east); colours as `"#rrggbb"`.

Give real heights and gradients. The 3D world draws the ground, the roads, lakes and hills twice as tall as they are
(a real 6% street drawn true looks flat on a screen), while models keep their own size and the riding (speed, the
profile, the trainer, Strava) stays true. So model to true size, and don't steepen a map to make it look hilly.

## `map.json`

The full reference is `docs/map-format.md` section 3. The parts every map needs:

| Field | What to put |
|---|---|
| `format` | `2` |
| `id` | 2–40 of `a–z 0–9 -`, e.g. `ember-loop` |
| `name`, `blurb` | The title (2–40 characters) and a description (up to 600) |
| `version` | `1`, and one more each time you share a new version |
| `author` | `{"name": "Ash"}`: 2–16 characters, a rider-style name. Add `"key"` when you sign |
| `license`, `credits` | Your licence (e.g. `CC-BY-4.0`) and anyone to credit. Map data from OpenStreetMap must say `ODbL-1.0` and `Map data © OpenStreetMap contributors (ODbL).` |
| `world.box` | `{"origin": [x, y], "size": metres}`: a square holding the whole map (its north-west corner and side) |
| `world.regions` | The base country around the roads: `{name, biome, centre, radius}`, biome one of `coast`, `village`, `forest`, `desert`, `alpine`, `snow`, `city`, `grid`, `mars`. A route with no `scenery` of its own runs through the biomes of the regions round its points (those with at least 15% of their weight, heaviest first). Optional `flavour`, the feel of its country for what grows and how it's built: `mediterranean` (cypresses, olives, vines; the default), `alpine` (firs, pastures, timber), `temperate` (oaks, willows, wheat; what a map with a height grid and no regions grows) or `other` (no farms' trees) |
| `world.terrain` | Optional hills (`{centre, sigma: [σx, σy], height}`), coasts and lakes (`{name, points, level}`: a shore, at least 3 points, and a water level, kept between 1.4 and 4 m under the ground at the shore; keep a lake 15 m or more from any road). Lakes are drawn in the theme's water; on any map, with a grid or without, a lake may give `bank` (the metres over which the ground falls into it, default 8), `depth` (how far under its level its bed lies, default 1.2) and `shore` (a `"#rrggbb"` band round its edge: shingle, mud, sand). A hill (`rotation` optional, degrees) rises from the ground away from the roads (the ground near a road follows the road); a negative `height` is a hollow. `coasts` are polygons of land (at least 3 points): outside them all the ground falls over about 70 m to a sea bed, under the sea, a little below the lowest road. `base` as an object is the ground's own heights, a grid in `heights.png` ("The ground's heights", below); as a number (a plain's height) it isn't drawn yet (a warning). A lake may also give `bank`, `depth` and `shore`, a map with a grid `islets` and `rocks`, and any map `snowline` (below) |
| `world.geo` | Optional `{"origin": [latitude, longitude]}`: where the map's metres are measured from on the Earth, for the GPS track a ride sends to Strava. A real place's map gives the real spot, so its rides land on the real roads; a made-up map can give any spot, out at sea is best (Velora sits at `[36, -42]`, in the open Atlantic). Without it, a map sits in open sea to the south-west |
| `world.followRegions` | Optional `true`: the country along each route follows the regions it passes through. Every 150 m of the lap takes the biome of the heaviest region there, stretches under 700 m merge into their neighbours, and a fork's other road takes the biome at its middle, so a route crosses from vineyards into the Alps where its road does (Velora's way). Without it, a route's biomes share its lap evenly, in order |
| `world.regionsFollowGround` | Optional `true`, on a map with a height grid (`heights.png`): the regions' borders follow the ground rather than running round their centres. Each region still reaches as far as its `radius` says, but within that its country takes the ground that suits it: farmland (`village`) the flats and gentle slopes, `forest` the steep ground and the valleys' sides, `alpine` and `snow` the heights, `coast` the low ground within a few hundred metres of the sea; `desert`, `city`, `grid` and `mars` keep their circles. The borders also wander at a finer scale (about 130 m), so a field ends at a spur and a wood climbs a gully. Velora's is on |
| `world.tightestBend` | Optional: the tightest corner the road is drawn round, as a radius in metres (5–100). Without it, 10 for a route that names its `streets`, 16 for any other. A hairpin drawn with its legs closer than that allows opens where it stands: the legs part and a half circle joins them. Only the drawn road changes: the lap rides the same |
| `world.oneRoadBothWays` | Optional `true`: where a route runs along the same road twice (a street ridden there and back), both passes are drawn at one height, so neither lies on the other. London's and Richmond Park's set it |
| `world.villages` | Optional places with houses round a square, raised where the roads reach them: `{name, kind, centre, radius}`, `kind` one of `harbour`, `hill`, `market`, `alpine`, `lakeside`, `fishing`, `desert` (which houses, square and furniture it gets), `radius` how far its houses reach (20–5,000 m), optional `square` the radius of its cobbled square (5–1,000 m: the roads within it are cobbled). Built on Bikar's own packs today (Velora's villages); a map file's are checked but not built yet (a warning) |
| `routes` | 1–32 courses, below |

Format 2 has no `world.lumps` (cities' data lumps come later), and a `world.network` is checked but not drawn yet (Bikar's
own packs draw theirs). A network road may say what it's paved with, `surface`: `tarmac` (the default), `gravel`,
`cobbles`, `boardwalk` or `concrete` (a `bridge` is concrete unless it says otherwise, and
where its line runs over level ground, with no deck to be concrete, tarmac). Looks only: every surface rides
the same. A surfaced road's own surface stops a few dozen metres short of a junction with a road of another, so the
road it meets keeps its own. Where one surface meets another, the two blend over about 16 m (a village's setts are
whole to the edge of their square, and blend into the road outside it).

## The ground's heights: `heights.png`

A map can bring its own ground: every height of it, as a grid. With one, the ground everywhere but beside the roads is
the grid's, and the country's own roughness (each region's hills, dunes and mountains, and `hills`) isn't added: the grid
is the ground, unless it asks for `roughness` (below) to be laid on top, for the crags finer than its cells. Without one, the ground rises and falls away from the roads by the regions' biomes and `hills`.

- **The file:** `heights.png` at the top of the map's folder, a **greyscale PNG** with no alpha, 16 bits a sample (8 bits
  works, with coarser steps), not interlaced, 2 to 4,096 samples a side (any width and height: it needn't be square or a
  power of two). Its first row is the north edge, and each row runs west to east.
- **Where it lies:** `world.terrain.base`, as an object instead of a number, describes it:
  ```json
  "terrain": { "base": { "origin": [-7800, -10600], "cell": 8, "low": -48, "high": 1720 } }
  ```
  Sample (i, j), column i of row j, stands at `origin + [i × cell, j × cell]` (metres, x east and y south, as everything
  in map.json); `cell` is 1 to 1,000 m. A sample's height is `low` for 0 up to `high` for the PNG's top value (65,535),
  in metres above the sea, so each step is `(high − low) / 65,535` (2.7 cm over these 1,768 m). Between samples the
  ground is bilinear; beyond the grid it keeps its edge's height.
- **Heights are above the sea:** with a grid, the sea is at 0 m, so the routes' `startHeight`s, the network's heights
  and the lakes' levels are in the grid's metres. Beyond the `coasts` the grid is the sea bed: keep it under 0 there.
- **Beside the roads the ground follows the road.** Within about 7 m of a road's centre the ground is the road's own
  height, easing to the grid's by 13 m out (the ride draws a bank there in 1.5 m cells, so a cutting comes down to the
  verge and never over the road's edge). Where the grid isn't at the road's height there (a coarse grid at a
  hairpin, a route's profile a little off its survey), the difference fades out over a bank three times as long as it is
  high (30 to 150 m), so a road never sits in a trench or on a step. Where the ground beside a road falls under the sea
  (a harbour's basin), the water comes right up to the road's edge. `bikar map check` says how far the grid strays from
  each route's road; keep it to a metre or two.
- **Lakes** dip the ground under their `level` over their `bank`, on top of the grid.
- **A river** (`world.rivers`: `[{ "name": "River Mole", "points": [[x, y], …], "width": 14 }]`, the first one drawn) runs
  at the ground's own height: its water a little under the lowest ground across it, never rising downstream, whichever
  way its points run, and the ground dipping to it over some 7 m of bank. Draw its line along the valley's floor in the
  grid. A road that crosses it keeps its own ground.
- **Making one:** from LIDAR or a DEM (resampled to your `cell`; heights above the sea, as they come), from a terrain
  tool's 16-bit heightmap, or from a script. Velora's is made by `Content/tools/velora/natural` (docs/velora-terrain.md).
- **Memory:** 2 bytes a sample, kept while the map is ridden: Velora's 2,300 × 2,430 are 10.7 MB. Use the cell your
  country needs (8 to 20 m; finer only for cliffs).

What goes with a grid in `world.terrain`:

| Field | What to put |
|---|---|
| `islets` | Land the grid raises out of the sea beyond the coasts: `{at, radius, height, wooded}` (metres). A wooded islet grows trees on its top, a bare one is rock and dry grass |
| `rocks` | Sea stacks too small for the grid: `{at, radius, height, seed}` (radius 0.5–100 m, height 0.5–300 m), drawn as piled boulders out of the water; `seed`, any whole number, shapes the pile |
| `snowline` | The height (metres above the sea) where the snow starts on high ground; without it, it's worked out from the roads' heights. A map without a grid can give it too |
| `roughness` | `{seed, origin, scale}`: lay each region's own roughness on top of the grid (its biome's crags, ridges, dunes and folds, as Bikar raises a map without a grid: faded in over 150 m from the roads, damped towards the sea and gone under it), its noise laid out in the map's metres as `(m − origin) × scale` (`scale` 0.5–2, default 1) with `seed` (0 to 4,294,967,295). The grid is then the smooth part, the roughness the detail an 8 m cell can't hold; the same map has the same crags on every route |
| `lakes[i].bank`, `.depth`, `.shore` | How far from its shore the ground falls into a lake (metres, default 8), how far under its level its bed lies (default 1.2), and `shore`, a `"#rrggbb"` band round its edge (shingle, mud). Any map's lakes may give them, with a grid or without |

A map with a grid and `coasts` gets a sea floor drawn the way the island's is: pale sand through the shallows, turquoise
over the shelf, deep blue offshore, reefs at the shelf's edge, and a beach wherever the land comes down to the water.

**A route** is a closed loop:

- `points`: the road's control points, `[x, y]`, in riding order **all the way round** (the last joins back to the
  first; at least 4, more for tight bends). The road is drawn as a smooth curve through them.
- `legs`: the lap's profile from the start line, `{"length": m, "grade": %}` each, with `"name"` on a climb and
  `"kind": "sprint"` (and a `"name"`) for a sprint. **The legs must add up to the drawn loop's length** (within 5%:
  `bikar map check` prints both) and **climb as much as they descend**, since a loop ends where it started.
- Gradients stay under 20% (every leg). (Versions before 0.9.4 refuse a map with a leg of 12% or more.)
- Optional: `startAt` (where the start line is round the loop), `forks` (a choice of road, with its own points and
  legs), `wind`, `streets` (road names round the lap), `scenery` (biomes the route insists on), `labels` (`true`: its
  small maps, Bikar Server's map cards, name its landmarks, `world.landmarks`, and the riders on it), `time` and
  `weather` (the times of day and weather this route is ridden in, as theme.json's, in place of the theme's: Velora's
  Neon Circuit is `"time": ["sunset", "night"]`), `racing` (`false`: ridden, alone or with others, but never raced,
  so not offered for a private race: Velora's Tour of Velora, which rides through Mars and the Neon Quarter).
  A fork is offered on a solo ride and a free ride with others; a race or a group ride keeps to the main road, so a fork
  can lead somewhere the race never goes (Velora's warp tunnels to Mars).
- Laps are 2–300 km.

## `theme.json`

Every field is optional; what's left out comes from the regions' base scenery.

```json
{
  "time": "night",
  "weather": "clear",
  "pixelArt": true,
  "sky": { "zenith": "#140404", "horizon": "#7a1a08", "stars": false },
  "sun": { "color": "#ff8040", "strength": 0.6, "height": 12, "from": 220 },
  "ambient": { "color": "#401812", "strength": 0.5 },
  "fog": { "color": "#2a0806", "near": 120, "far": 900 },
  "ground": { "color": "#3b2a22", "texture": "ground.png", "tile": 16 },
  "road": { "color": "#2a2626", "edge": "#b08850", "texture": "road.png", "tile": 8 },
  "water": { "color": "#ff5a00", "glow": 1.5, "flow": 0.3 },
  "music": "dark"
}
```

- `time`: `sunrise`, `day`, `sunset`, `night`, or `any` (the rider chooses); or a list of those the map may be ridden at
  (`["sunset", "night"]`): the rider chooses among them (the others are greyed out), and Auto picks among them. A fixed
  time, or a list, also stops the day moving on as you ride. `weather`: `clear`, `rain` or `any`, or a list. A route can
  give its own (map.json's route `time` and `weather`).
- `pixelArt`: the map's textures (its materials', its ground's and road's, its jerseys') drawn with hard pixels close to,
  no smoothing (the 90s look); far off they're still averaged, so they don't shimmer.
- `sky.clouds` (0–1): how much cloud drifts over, and how much of its shade crosses the ground; without it, the
  weather's. `0` is for a map with clouds of its own (a sky picture, life.json's clouds).
- `sky.stars`: `false` hides them. With `horizon` and `fog.color` both given, the world fades into the fog's colour and
  the sky fades into it too, just above the horizon (a haze over the ground under a sky of another colour); give one
  of them and it's both.
- `sun.height` (0–90) and `sun.from` (0–360): degrees above the horizon and the direction it shines from (at night,
  it's the moon). Strengths 0–2.
- `sun.disc`: `plain` or `retro`. A real country has a round sun, soft dawns and dusks, and haze below the horizon, past
  the last of the land and the sea; `retro` is the arcade's: the big striped sun and its violet dusk. Without it, a map
  is `retro` if it's `pixelArt` (or its course is all `grid` country), and `plain` otherwise. The top level's only.
- `sun.square`: `true` draws the sun (and at night the moon) square, for a world built of blocks. The top level's only.
- `times`: what each time of day changes of Bikar's own sky and light, for a map ridden at more than one:
  `"times": { "sunset": { "zenith": "#2b4170", "horizon": "#f2a877", "glow": "#ffb45e", "sun": { "color": "#ffab78",
  "strength": 1.5, "size": 2.6, "disc": "plain" }, "ambient": { "sky": "#8391bc", "skyStrength": 0.55,
  "ground": "#8a6a55", "groundStrength": 0.45 }, "clouds": { "lit": "#ffc3a0", "dark": "#6a6480" }, "haze": 0.00032 } }`,
  for any of `sunrise`, `day`, `sunset` and `night`, every field optional. `band` is the sky's colour between the
  horizon's and the zenith's (without it, halfway between the two), `water` the sea's and the lakes'. `clouds.cover`
  (0–1) is how much of the sky they fill. `glow` is the sky's round the sun; `sun.size`
  its degrees across (0.2–20; at night, the moon's); `ambient` the light from the sky and the light the ground throws
  back (an upright wall in the shade has half of each); `haze` how thick the air is near the ground, 0–0.02 a metre
  (the day's is 0.00052), `clear` the metres of clear air before it begins (0–2,000) and `distance` the colour far
  country takes on before it fades into the horizon's (without it, the sky's part of the way up): blue by day, so ridge
  stands behind ridge. Strengths are 0–4; one without its colour is times Bikar's own. The day still moves from one to
  the next. The top level's `sky`, `sun`, `ambient` and `fog` say the same of every time, and go over these. Bikar's
  own are in `Content/Base/theme.json`. The top level's only.
- `fog.far` (20–50,000 m): where it's all but closed; `fog.near` (0 up to `far`): metres of clear air before it begins.
- `ground`: its `color` tints the country's own colours; with a `texture`, the ground is that texture (one copy every
  `tile` metres, default 16) times `color` (white if left out), in the country's own light and shade, right up to the
  road; on a steep bank it stands upright, on the side the bank faces, rather than stretching down it. `road`: its `color` is the road's (instead of the country's tarmac); with a `texture`, the road is that
  texture laid across it and along it (one copy every `tile` metres, default 8; the road is 10 m wide) times `color`
  (white if left out), in place of the tarmac's grain and its centre line; `edge` paints a line just inside each
  edge; `lines` colours the glowing strips along the road's edges (without it they're the colour of the power zone
  you'll ride there). Textures named here must be in `textures/`; the ground's may be 2048 px.
- `water`: lakes and rivers; `glow` (0–4) above 0 makes them shine (lava), and makes a model's falling water (`falls`)
  fall as lava too; `flow` (0–4) how fast the surface moves (1 is Bikar's own water; Inferno Run's lava is 0.3).
- `music`: the generated soundtrack's mood: `bright`, `driving`, `dark` or `spacey`.
- `sky.texture` and `sky.height`: a sky picture, below.
- `ground.blocks`: the ground built of blocks, below. `ground.layers`: the ground in photographs, by steepness, below.
  `ground.kinds`: the ground in photographs by what it is (Bikar's own worlds' ground), below. `plants`: the map's own
  trees, plants and rocks, below.
- `shading.build`: the building materials (brick, slate, render…) drawn from photographs, each a tile of an atlas, tinted
  by the house's own colour. Bikar's own theme sets it (`Content/Base/theme.json`, docs/textures.md, "Houses"); a
  map's is checked, not drawn yet.
- `shading.road`: the roads' surfaces drawn from photographs over the road's own colour, and the cracks some lengths of
  tarmac have. Bikar's own theme sets it (docs/textures.md, "The roads"); a map's is checked, not drawn yet. A map's
  `road.texture` takes its place.
- `shading.tints`: some of the shaders' own colours (the grid country's light, the aurora, how steep rock and dry turf
  are tinted), each three numbers from -4 to 4, by name. Bikar's own theme's only; a map's is checked, not drawn.
- `shading.shade`: light given back to faces turned from the sun, where its shadows are drawn: `lift` (0–4, default
  1.6: 0 is none, 1 as much again as the sky gives them) and `bounce` (0–1, default 0.3), how far that light is the ground's
  colour. A face under a roof (a tunnel's, an avalanche gallery's) gets only `cover` of it (0–1, default 0), and an indoor
  stretch none. And the sun's shadows themselves: `strength` (0–0.95, default 0.54), the share of the light they take under
  a high clear sun; `sky` (0–0.3, default 0.03), how much of the sky's light is laid in them, blue on a clear day;
  `lowStrength` and `lowSky`, the two under a low sun (as `strength` and `sky` without them), how deep and how violet a
  sunset's long shadows are; `soft` (0.5–8, default 2.5), how soft
  their edges are; `hill` (0–1, default 1), how much of the sun a hill takes from the ground in its shade; `walls` and
  `hillside` (0–1, default 0), how much of the sky's blue a real city's walls, and what's built into a hillside out in the
  country (an avalanche gallery's concrete and stone), don't take in the shade under a high clear sun: they're as bright
  either way, in the hue of the tint `wall-shade`. Bikar's own theme's only; a map's is checked, not drawn.
- `shading.lake`: a colour, the body of a lake's water, in place of the sea's. Bikar's own theme's only; a map's is checked,
  not drawn.
- `shading.riders`: how riders take the light, each a share (0 none) but for `folds` (millimetres) and the colours:
  the light all round (`ambient`, 1 as the world has it), the sky's from the side away from the sun (`back`), how far both take
  on the sun's hue, so shaded skin is the same skin, darker (`even`), how much of
  `shade.lift` their shaded side is given (`fill`), the lamp at the
  camera (`lamp`, `lampNight`; after dark `lampOwn` more, gone by `lampReach` metres, so it's the rider you follow it lights), the dark on what faces the road (`under`), how much light the brightest dye, paint or skin
  gives back (`ink`), a colour every complexion is multiplied by (`blood`), one laid over dark shorts and gloves so that black
  reads as cloth (`charcoal`), the neon suit's faint light of its own (`suitGlow`), and the lenses riders' glasses
  come in and their hair (`lenses` and `hairs`, lists of colours, hair from dark to fair), and the sidewalls of the tan tyres half the steel bikes have (`tanwall`); and on the
  nearest two or three riders, on Spectacular and Ultra, a jersey's `folds`, the dark between them (`crease`) and its `sheen`, skin's highlight (`skinShine`) and warm
  edge (`warmth`, in `flush`), the sky in paint and glass (`lacquer`) and `metal`, the sun's `glint` in them, the low sun
  round a rider's edges (`rim`; `skinRim`, the share of it bare skin takes), and where bright cloth starts to round off rather than burn out (`knee`). Bikar's own theme's only; a map's is checked, not drawn.
- `shading.night`: the street by night, each a share: `line`, how bright the road's edge lines are against how they'd glow (1);
  `spill`, their light on the road beside them; the coloured streaks the lamps, signs and shop windows ahead leave on the
  road, `wet`, `dry` and on a neon country's `glass`; `rise`, how fast the lamps' light fades up a wall above them; and `form`,
  a neon country's walls lit in its two colours; `head`, the colour of the riders' headlights, and `pool`, how bright the
  pool each other rider's throws; `indoors` and `indoorsSize`, how bright and how big the glows (`halo`) are in a zone's
  indoor stretch, against outdoors. Bikar's own theme's only; a map's is checked, not drawn.
- `zones`: stretches of a route with a look of their own, indoor stretches and gates, below.
- Colours are `"#rrggbb"`; a value out of range, or a colour or texture that isn't one, fails the check. Unknown fields
  are warnings.

### The ground built of blocks

`"ground": { "texture": "block-top.png", "tile": 4, "blocks": { "size": 4, "side": "block-side.png" } }` builds the
whole ground of blocks, as a block-built world's is: each square of `size` metres (2–32) level all over, its height
the ground's there snapped to the nearest `step` (0.25–64 m, as the world draws it: heights are drawn twice as tall as
they are, so leave `step` out and it's `size`, and every step is a cube), with upright sides down to each lower
neighbour. Hills and the country's own roughness rise in terraces you can count the blocks of; lakes have stepped banks.

- **The grid** is laid from the map's `[0, 0]`, so a block's corners are at whole blocks of the map's metres.
- **The textures:** the ground's `texture` on each block's top (make its `tile` the block's `size`, one copy a block)
  and `side` on its sides, upright, one copy every `sideTile` metres (default `step`: one a step), its top row at the
  top of each step; without `side`, the ground's texture on its side. Both are drawn times the country's own colours
  (grass, rock, sand, snow, a field's crop, block by block, each a shade of its own), times `ground.color` if you give
  one: draw them pale (greys with a rim and a speckle), so the colours come through. Hard pixels under `pixelArt`.
- **Textures in their own colours** (`"own": true`): the textures are the blocks' colours (turf drawn green, earth
  brown under a lip of turf on the sides), each block a shade of `ground.color` rather than the country's colours. Give
  `ground.color` a mid grey (`#b4b4b4`, the default under `own`): white lights the textures past their own colours
  under a day's sun, and the picture washes out.
- **Whole plants** (`"whole": true`): the map's own plants (`plants`, below) stand at their models' size rather than each a
  little larger or smaller, so trees modelled in blocks keep to the ground's grid. Model them in whole metres round the
  origin (a trunk one block square from 0 to 1), as each stands in the middle of its block.
- **Fields** (`"fields": 0.8`, 0–1, default 0; under `own` only): in the farmland (the `village` country) the turf on the
  blocks' tops takes this much of its fields' colours, wheat, plough, hay and the hedges between them, so the country is
  a patchwork as it is on a map without blocks. Their sides, and the other kinds of block, stay as they are.
- **Kinds of block:** `stone`, `sand` and `snow`, each `{ "top": "rock.png", "side": "rock-side.png", "tile": 4 }`
  (its `side` the `top`'s if left out, `tile` the metres a copy covers, a block's `size` if left out), drawn in their
  textures' own colours wherever the country calls for them:
  - `stone` on steep ground (where the ground before its blocks is steeper than `steep`, 0 level to 1 sheer, default
    0.5), and down any side from `deep` metres under its block's top (0.5–200; left out, only on steep ground), so a
    cliff is earth under its turf and stone below;
  - `sand` by the water: the bed of a lake, and every block beside it within its `bank` whose top is no more than
    `above` metres over the water (0–20, default 2); on a map with a sea, the beaches and shallows;
  - `snow` above the snow line (the world's: `world.terrain.snowline`, or, without it, worked out from the roads'
    heights, which on a map whose routes climb high can put snow just under the top of its highest climb).
  ```json
  "blocks": { "size": 4, "side": "earth-side.png", "own": true,
              "stone": { "top": "stone.png", "deep": 8 }, "sand": { "top": "sand.png", "above": 3 },
              "snow": { "top": "snow.png", "side": "snow-side.png" } }
  ```
- **Shading:** each block's top is darker in the corners where higher blocks meet it, and the sun's shadow falls block
  by block.
- **The roads stay smooth:** a block the road runs over keeps just under it, and the road's own skirt reaches down to
  the blocks either side, so a road climbs over the steps as a ramp. Beside the road the blocks step down or up to the
  country's height: by a quarter of a `step` within 14 m of the road's centre and half of one to 22 m, so the verge keeps
  up with a climb, and by whole steps beyond (a side there starts part-way down its texture).
- **Lakes** have their beds at least 0.5 m under their water. A map built of blocks has no sea unless it has `coasts` or a
  height grid: its lakes are its water.
- **What stands on the ground** stands on the block it's on (props.json's placements, the scenes, the scatter's
  trees); the scatter's trees and rocks stand in the middle of their block, turned a quarter turn at a time.
- **Cost:** close to, one block a cell (a 192 m square of ground is 48 × 48 blocks of 4 m); further out the cells
  double in size at each level of detail. Keep `size` at 3 m or more on a phone. The top level's only: a zone can't
  change it.

### The ground in photographs

`"ground": { "layers": [ … ] }` draws the smooth ground in photographs: up to three textures, each taking over from a
steepness, so a valley's meadow gives way to scree on its banks and bare rock on its cliffs.

```json
"ground": { "layers": [
  { "texture": "meadow.png", "normal": "meadow-n.png", "tile": 2.2, "contrast": 0.9 },
  { "texture": "scree.png", "normal": "scree-n.png", "tile": 2.5, "from": 48, "blend": 4, "own": true },
  { "texture": "limestone.png", "normal": "limestone-n.png", "tile": 7, "from": 56, "own": true, "color": "#b9b4aa" } ] }
```

- **The layers,** in order of steepness. The first is the level ground's; each next one takes over from `from`, its
  steepness in degrees as the world draws the ground (twice as tall as it is, so 45° drawn is a real 27°), blending in
  over `blend` degrees either side (0.5–30, default 5) and where its picture says: a rock's bright tops reach into the
  scree below before its cracks do. Each `from` is steeper than the one before.
- **How they're laid:** the first flat, one copy every `tile` metres (0.25–1000, default 4), its copies broken up so
  they don't line up in a grid; the others from the three sides, so a cliff shows its rock rather than a smear.
- **Their colours:** a layer is the country's own colours (its fields, turf and snow) with the photograph's detail laid
  over them: the picture over its own average colour, as strong as `contrast` says (0–3, default 1). Far off, where the
  detail averages away, the ground keeps its colours. An `own` layer is the photograph's own colour instead, or `color`
  with its detail: bare rock and scree, which look the same in any country.
- **Bumps:** `normal` is the layer's normal map (DirectX's, green down, as ambientCG's `NormalDX` and Poly Haven's
  `nor_dx` are), lit by the sun close to; `bump` (0–3, default 1) deepens or flattens it.
- **Pictures:** PNG, square, power-of-two sides up to 2,048 px, within the map's 64 MB of textures. Photographed
  ground from libraries that give it away (CC0: ambientCG, Poly Haven) suits it: make it seamless, and credit it.
- The top level's only, on smooth ground: not in a zone, and not with `blocks`. They take the place of the ground's
  `texture` and its grain, and of Bikar's own photographs by kind (below).

### The ground in photographs by kind

The smooth ground of Bikar's own worlds is drawn in photographs by what it is: grass, forest floor, bare soil, a
road's shoulder, sand, snow, paving, and rock where it's steep. `Content/Base/theme.json` gives Bikar's pictures
for every kind, and a map that says nothing of its ground gets them. A map's `ground.kinds` gives its own for any kind
(the kinds it leaves out stay Bikar's), or `"kinds": "none"` for the plain ground.

```json
"ground": { "kinds": {
  "grass": { "pictures": [ { "texture": "meadow.png", "normal": "meadow-n.png", "tile": 1.6, "share": 0.6 },
                           { "texture": "dry-grass.png", "normal": "dry-grass-n.png", "tile": 2.5, "share": 0.4 } ],
             "contrast": 1.1, "patches": 26, "tint": { "color": "#f2e4a6", "amount": 0.3 } },
  "forest": { "texture": "litter.png", "normal": "litter-n.png", "tile": 2, "own": 0.45 },
  "rock": { "texture": "crag.png", "normal": "crag-n.png", "tile": 4, "own": 0.3, "from": 44, "blend": 8 } } }
```

- **Where each kind is** follows the country, as its colours do. Grass is pasture, hay and lawns; soil lies between a
  vineyard's rows and in a ploughed field. `forest` is wherever the regions' forest is, and under hedgerows. `sand`
  is beaches and desert flats, `snow` is above the snow line, and `paving` is a city's pavements and streets.
  `shoulder` is the verge either side of every road: gravel and dirt, sandy by the sea, sand in the desert, snow
  above the snow line, pavement in a city. `rock` is wherever the ground is steeper than `from` (degrees as drawn,
  1–89, default 44), blending in over `blend` degrees either side (default 8); a face steeper than its `sheer`'s `from` (default 60) is drawn with
  that one picture (`"sheer": { "texture", "normal", "tile", "from" }`), its beds level, for its light, dark and bumps alone: the colour
  stays the rock's. A map's rock without a `sheer` is given Bikar's bedded cliff, so scree never papers a wall; the country's own colour turns to its
  bare rock over the same range. Two kinds meet where their pictures say: the gravel's bright stones reach into the
  grass before its dark gaps do.
- **A kind's pictures:** `pictures` lists 1–3 of them, or a kind gives one picture's `texture`, `normal` and `tile`
  directly. `tile` is the metres a copy covers (0.25–100, default 2). Each picture covers its `share` of the kind's
  ground (0–1, against the others' shares), in patches `patches` metres across (2–2,000, default 30). Within them the
  ground is cut into irregular pieces a few metres across, each showing its picture at an offset and a quarter turn
  of its own, so a field or a verge never shows one picture repeating in rows. From about 10 m out the kind's first
  picture is laid again in broad copies, six times as big, for what reads at a distance: put first the picture with
  the broadest patches (worn grass with bare earth, not an even lawn). `soften` (0–0.25, default 0) blurs those broad
  copies to details no smaller than that share of a picture: about 0.042 (a twenty-fourth) for fallen leaves, which six
  times as big would be a giant's, leaves only their light and dark patches.
- **Their colours:** a kind is the country's own colours with its pictures' detail over them, so a field keeps its
  crop's colour and the snow its white. The detail is each picture over its own average, as strong as `contrast`
  says (0–3, default 1); grass's `banks` (0–1, default 1) is how much of that is left on a slope, which faces you and
  shows its every speck. `own` (0–1, default 0) takes that much of the pictures' own colour instead: a forest floor's
  brown litter. `tint` shades broad patches of the kind toward `color` (a multiplier: white leaves it), `amount` of
  the way (0–1, default 0.3): dry grass among the green. Far off, where the detail averages away, the ground is its
  colours and its patches. `rock` loses its detail sooner than the rest, so a far cliff doesn't look woven, and on
  Spectacular and Ultra a streak cooler than its picture's average shows as light rather than blue.
- **Clumps:** `"clumps": { "thin": [1.2, 1.08, 0.86], "thick": [0.6, 0.78, 0.6] }` shades the kind in clumps a few metres
  across: what its colours are multiplied by (linear red, green and blue, 0–4) in the thin ground between them and in the
  thick of them. Balanced has broader ones.
- **A country road's verge:** the shoulder's `"verge": { "from": 0.6, "to": 1.4, "ragged": 0.6, "own": 0.8, "reach": 2.2,
  "grass": [0.7, 0.86, 0.6] }` draws the gravel beside a road by the sea, in farmland, woods, parkland and mountains
  exactly: whole to `from` metres past the road's edge and gone by `to`, its line wandering `ragged` metres, in the pictures'
  own colours by `own` (0–1); then longer grass `reach` metres deep, its colours times `grass`. Without it the verge is in
  the ground's own colours, a soft band.
- **Bumps:** `normal` is the picture's normal map (DirectX's, green down), lit by the sun close to; `bump` (0–3,
  default 1) deepens or flattens it.
- **Mars's own:** `"mars": { "rock": …, "soil": … }` inside `kinds` gives Mars's ground (a region whose biome is `mars`)
  its own rock and soil, each a kind's look as above but for rock's `from` and `blend`, which are `rock`'s own. Their
  pictures count toward the 24.
- **Dunes:** `sand` can give `"dunes": { "wind": 60, "length": 17, "ripples": 0.62, "steep": 0.2, "shade": 1 }`: open
  sand drawn in dunes, a pale crest and a shaded lee face every `length` metres (4–200) down the `wind` (degrees, the way
  it blows), rippled every `ripples` metres. Only their light: the ground keeps its shape.
- **Sheep tracks:** `grass` can give `"tracks": { "every": 1.5, "amount": 0.75, "from": 13, "to": 42 }`: lines trodden level
  across a steep pasture, one every `every` metres of its height (0.5–20), on ground from `from` to `to` degrees steep as drawn, in the
  colour of its thick `clumps` by `amount` (0–1). Spectacular and Ultra only.
- **By graphics level:** Smooth draws the plain ground. Balanced draws one picture a pixel at 256 px, without normal
  maps. Spectacular and Ultra draw the two strongest kinds blended, at 512 px, with their normal maps close in (Ultra
  further out).
- **Pictures:** PNG in `textures/`, square with power-of-two sides, within the map's 64 MB; at most 3 a kind and 24 in
  all. Every kind's pictures are copied into one array, so they're drawn at one size: the level's, or the smallest
  picture's.
- The top level's only, and the smooth ground's. A map with a ground `texture`, `layers` or `blocks` of its own, or a
  zone that gives the ground, draws none (a map giving both kinds and one of those fails the check). Bikar's pictures
  are `Content/Base/textures/ground-*.png` (and the library's `rock`, `cliff` and `concrete`), credited in its
  `CREDITS.md` and fetched by `Tools/textures/fetch_base_textures.sh`.

### The map's own plants

`"plants": { "pine": "cube-pine", "broadleaf-tree": "cube-oak", "deer": "none" }` changes the ground's own scenery,
the trees, plants and rocks Bikar scatters over the country (thick in a forest, along the hedges between fields, rocks
on the steep), kind by kind: the map's model (by its name in `models/`) grows wherever Bikar's kind would, or nothing
does (`"none"`). A kind left out is Bikar's own. The kinds are Bikar's models' names: `pine`, `pine-snow`, `fir`,
`broadleaf-tree`, `autumn-tree`, `birch`, `poplar`, `willow`, `olive`, `cypress`, `palm`, `cactus`, `dead-tree`,
`bush`, `fern`, `reeds`, `hay-bale`, `rock`, `boulder`, `snow-rock`, `mars-rock`, `mars-boulder` and `deer`.

- They're baked into the ground's own meshes, many to a square, so keep them light: a few hundred triangles near, in
  vertex colours and materials' colours (no textures: a plant's textured faces are drawn in their colours), with a
  `.far.obj` (from 70 m off the road) and a `.distant.obj` (from 240 m); a level a model hasn't got is the next nearer.
  Faces in `sway` or `leaves` move in the wind, as Bikar's trees do.
- Each copy is sized from 0.7 to 1.4 times the model (or left at its size: `blocks.whole`, above) and shaded a little lighter or darker; it stands on the ground,
  its origin a quarter of a metre into it (on blocks, on its block's top).
- They keep off the roads by their width: a crown's edge stays 2.6 m or more from the road's (4 m on a map built of
  blocks), so a wide tree leaves the verge, its fence and its lamps clear.
- A name that isn't in `models/` fails the check. The models a map's plants name count as placed (no "nothing places
  these models" warning for them). The top level's only.

### A sky picture

`"sky": { "texture": "skyline.png", "height": 20 }` wraps a picture round the horizon: a painted skyline of peaks,
mesas or towers, drawn behind everything (in front of the sun, moon, stars and clouds, which show only where it's
transparent).

- **Layout:** one strip once round the horizon. Its left edge is north, and it runs clockwise (east a quarter of the
  way across, south half way). Its bottom row sits on the horizon and its top row `height` degrees up (2–90, default
  20); the bottom row carries on down below the horizon, so paint the lowest rows in the haze. Transparent pixels show
  the sky's own colours behind; partly transparent ones blend.
- **Size:** power-of-two sides, at least as wide as it's tall, at most 2,048 px wide and 16–1,024 px tall: 1024 × 128 or
  2048 × 256 suits pixel art (hard pixels under `pixelArt`). It counts toward the map's 64 MB of textures. Only a sky
  picture may be wider than it's tall.
- With a fog colour of the map's own, its lowest few degrees fade into the fog, as the far ground does.

### Zones

A route can change its look along the lap: an outpost's dusky waste that turns into a blood-red hellscape and back, a
desert into a city, the inside of a building. `zones` is a list, each a stretch of one route:

```json
"zones": [
  { "route": "loop", "from": 0.30, "to": 0.90, "blend": 6,
    "gate": { "at": "both", "color": "#ff5a1c", "accent": "#ffc040", "radius": 6, "flash": 0.8 },
    "sky": { "zenith": "#1a0202", "horizon": "#a01808", "stars": false, "texture": "hell-skyline.png", "height": 24 },
    "sun": { "color": "#ff6a28", "strength": 0.5 }, "ambient": { "color": "#5a2214", "strength": 0.8 },
    "fog": { "color": "#4a0c06", "near": 150, "far": 1400 },
    "ground": { "texture": "cracked-earth.png", "tile": 10 }, "road": { "texture": "hell-road.png", "tile": 5 },
    "water": { "color": "#ff5a00", "glow": 1.6, "flow": 0.3 }, "music": "dark" },
  { "route": "loop", "from": 0.95, "to": 0.10, "blend": 12,
    "indoors": { "light": "#aeb8c0", "strength": 0.8, "lamps": "#dfe8ff", "ceiling": 7, "width": 14, "clear": 30 },
    "fog": { "color": "#0a0c0e", "far": 220 }, "road": { "texture": "floor-plate.png", "tile": 4, "edge": "#e0b020" } }
]
```

- `route` (a route's id), `from` and `to`: fractions of the lap, as props.json's (`to` below `from` runs on through the
  start line; 0 to 1 is the whole lap). `blend`: metres (0–2,000, default 40) over which the world changes, centred on
  each edge, half before it and half after.
- A zone gives any of `sky`, `sun`, `ambient`, `fog`, `ground`, `road`, `water` and `music`, with the same fields as
  the top level's; what it leaves out stays as it is outside it. Where zones overlap, the later in the list wins.
- **What follows the rider, and what's by place.** The sky (its colours and picture), the sun, the light, the fog and
  the music follow the rider the camera watches, blending as they ride into the zone and out of it: the same at the
  same place on every phone. The ground and the water are by place: the ground beside a stretch of road, and each lake,
  are in the zone of the road nearest them, so a lava lake seen from outside its zone stays lava. The road takes its
  zone's road exactly from the zone's edge (a line across it).
- Limits: 32 zones; on each route, at most 2 zones that give the ground or the water, and at most 3 different roads
  (zones that give the same road share it). A zone's ground colour is against the top level's ground colour, and its
  water's pace (`flow`) is the top level's: a zone gives its water's `color` and `glow`.
- **Indoors** (`indoors`): a stretch inside a building you've modelled round the road (walls and a ceiling, as bent
  segments: props.json). Inside there's no sky, sun, stars, rain or lightning. The light is `light` (a colour) times
  `strength` (0–2). The night's lamps are on whatever the time: every `lamplight` triangle in a placed model lights the
  road and the walls round it (the eight nearest just ahead at once, about 40 m each, in the `lamps` colour), and
  `light` pools, glowing materials and windows show as they do at night. Give it a short `fog` (`far` 100–300 m) in the
  colour you want to see down a corridor; without one it's dark, 160 m, or the fog of the indoor stretch round it (a
  hall off a corridor). `ceiling` (2.5–40 m above the road, default 6) and `width` (4–100 m wall to wall, default 14)
  keep the camera inside: it comes in closer and lower, and stays under the ceiling and between the walls. `clear`
  (0–200 m, default 30) keeps Bikar's own scenery off the road either side (the crowd, boards, trees and rocks). Ride
  in through a door and out again: the light blends over `blend`.
- **Gates** (`gate`): a portal across the road at the zone's start (`"at": "start"`), its end (`"end"`) or both
  (`"both"`): a ring of light round the road with a shimmering sheet in `color` and `accent`, `look` `haze` (rolling
  bands, the default) or `grid`. `radius` 3–12 m (default 6): the ring's centre is 0.27 of it above the road, so the
  default ring is 7.6 m tall and 11.6 m across at the road; build at least that much room round it. As the watched
  rider goes through, the screen flashes (`flash` 0–1, default 0.7) and the zone's look takes over: give a zone with
  gates a short `blend` (0–10 m). A gate changes the look, not what riders wear.

## Models: `models/<name>.obj`

Plain OBJ text. Make them in Blender (File > Export > Wavefront OBJ), any 3D tool, or write them directly.

- **Units and axes:** metres; **+x east, +y up, +z south**. The origin is the point that sits on the ground where the
  model is placed, so its lowest point (its feet, its base; a part with a `# pivot` counts where its pivot puts it)
  belongs at y 0, or a little under for footings on a slope. `bikar map check` warns about a model the map stands on
  the ground (no `lift`) whose lowest point is well under its origin (sunk to its knees) or above it (floating), and
  Bikar Maps' Check mode puts its feet on the ground in one click. At `yaw` 0 the model's front faces north (−z).
- **Read:** `v x y z` (optionally `v x y z r g b`, vertex colours 0–1, in sRGB as `#rrggbb` colours are), `vt u v`
  (or `vt u v w`: the third number is how much the corner sways, below), `vn x y z`, `f` with `v`, `v/vt`, `v//vn` or `v/vt/vn` (faces of 3–8 corners, counter-clockwise seen from
  outside; numbered from 1, or back from the latest with a negative number), `usemtl name`, `o name` (a named part,
  below) and `#` comments (a `#` ends any line). `g`, `s` and `mtllib` are ignored, and so are other statements
  (`l`, `p`…), with a warning. Numbers are plain decimals (`-1.25`, `3e-4`), within 100 km of the origin. Names are
  1–64 of `A–Z a–z 0–9 _ - .`. A plain face with normals (`vn`) is shaded
  round by them, turned to whichever side you see; one without is drawn faceted, flat, as is one in a building material
  (`build`). Give a barrel, a hull or an animal normals, and leave a crate's out.
- **Named parts:** `o <name>` starts a part. Parts the game moves have fixed names, each turning about its own
  origin (put the part's pivot at `0 0 0` in its own `o` block by modelling it there and placing it with a
  `# pivot x y z` comment line straight after `o`; the faces in the block are read in the part's own frame):
  `crank`, `wheel-front`, `wheel-rear`, `leg-left`, `leg-right` (riders), `arm-left`, `arm-right` (a spectator's,
  raised and waved), `forearm-left`, `forearm-right` (a spectator's, bent at the elbow), `sails`, `rotor`, `propeller` (turn), `door` (opens: below), `stage-1`, `stage-2` (lift off), `flag`
  (waves), `head` (a grazing animal's, dipped to graze: life.json's `graze`; a spectator's, turned to watch; its pivot at the top of the neck). A name may be used again (a wind farm's `rotor`s, each about its own pivot). `stand` (or `stand-<word>`)
  stands on the ground under its pivot wherever the model is placed, raised or lowered by how much the ground there
  differs from the ground under the model's origin: one file can hold a whole yard (a barn, a wall in lengths, a cart,
  the hens), each thing on its own ground and level, as a scene's pieces are. `footing` (or `footing-<word>`) stands
  on the lowest of the ground under its pivot and under the two ends of its extent along x, level with the pivot (put
  the pivot on the line across the house, its walls down to the footing), so it doesn't float: a house or a barn set
  into a slope. (A `stand` or
  `footing` part with a seat, villages.json's `seats`, stands by its front door instead.) Other names are kept as plain parts.
- **Doors:** a part named `door` on a copy props.json places (with `at`, or `along` without `bend`, and in a
  scene) opens as a rider comes within reach of its pivot and closes again once none is, over a second and a half. A
  `# opens <way> <amount> [reach]` comment line after its `o` (with its `# pivot`) says how: `up`, `down`, `left` or
  `right` (−x, +x) slides it that many metres in the model's own frame; `turn` swings it that many degrees about its
  pivot's upright (clockwise seen from above; negative the other way). `reach` is metres (2–200, default 30). Without
  the line it slides up by its own height. A blast door in two halves is two `door` parts:
  ```
  o door
  # pivot -3.4 0 0
  # opens left 6.8 45
  ```
  Put the pivot at a swinging door's hinge, or anywhere on a sliding one. A door on a `bend` copy stays shut.
- **Colours the game sets:** faces using a material named `kit`, `accent`, `skin`, `hair`, `clothes`, `paint`, `shorts`
  or `socks` are tinted per copy (a rider's kit, a spectator's clothes, a car's paint), so one file makes a varied crowd. A model
  that needs more than one of a kind adds a hyphen and a word (`clothes-legs`, `skin-hand`, `paint-sail`), each
  tinted on its own. The tint multiplies the faces' vertex colours, so they can shade it.
- **A far version:** `<name>.far.obj` (5,000 triangles at most; aim for a tenth of the full one's). Copies are drawn
  in 350 m squares; a square's copies switch to their far versions when you're more than about 400 m from its middle,
  so anything within 150 m of you is always in full. A tree or a plant (every face of it in `sway` or `leaves`) goes by
  the road as well, as Bikar's own do: in full within 70 m of one, its `.far.obj` out to 240 m, its `.distant.obj`
  beyond. Optional, but use one for anything you place many of, and for
  anything big (a model without one is drawn in full at any distance). Lighter still, where Bikar draws many of a
  thing: `<name>.mid.obj` (the crowd's back rows) and `<name>.distant.obj` (the furthest riders and trees), 5,000
  triangles each, as Bikar's own riders, people and trees have (props.json's copies use the full and far versions, and a
  tree's distant one).
- **A detailed version:** `<name>.hi.obj` (50,000 triangles at most, as the full one) is drawn in the full version's
  place on Ultra, the graphics level of the newest chips (A17 Pro, A18, M3 and later); every other level draws the full
  one, and the far and lighter versions are the same on all of them. Model it at the same size, origin and materials as
  the full version, with the detail the full one leaves out (a tree's limbs and many small leaf cards, a rock's facets).
  Optional: Ultra draws the full version of a model without one. It's for the few copies you ride close by: of
  props.json's, those within 40 m of a road, nearest first, up to 2 million triangles of them; a crowd's people and the
  ground's scattered plants are drawn in it only if it has 1,100 triangles or fewer. Bikar's own trees and rocks have them
  (`Tools/models/trees_hi.py`, `rocks_hi.py`).
- **Baked for a route:** `<name>--<route>.obj` is the model fitted to the ground where it stands on one route
  (landmarks.json's `fitted`; Bikar bakes London's this way). A ride draws one of a model's bakes, so the limits count
  them, and its lighter versions, as one model.
- **Base models:** a map can also place Bikar's own, by name: `"model": "base:tractor"`. `bikar map models` lists them
  all, each with its triangles (full, and each lighter version), its size, the tint materials a copy can be coloured by,
  its named parts, and what Bikar's catalogue calls it.
- **Bikar's trees vary:** a kind of tree has several forms (`base:plane-tree`, `base:plane-tree-2`…: `Base/forests.json`'s
  `forms`), and a copy placed as `base:plane-tree` is drawn as one of them, by where it stands: the same one near and far,
  and on every phone. To have one form in particular, name it (`base:plane-tree-3`).
- **Changing one of Bikar's:** copy it into the map, under a name of its own, and change the copy. Bikar Models'
  **Copy to Your Models** puts it, every version with its materials, in `~/Documents/Bikar Models` (laid out as a
  map's folder is), to change in Blender or its material panel; Bikar Maps' **Your Models** copies it from there into a
  map, and **Update the Map's Copy** brings a newer version in. The map carries its copy, so riders get it with the map.
- **What `base:` means:** Bikar's own folder, `Content/Base`, laid out as a map's folder is: its models in
  `models/` (in folders by kind, `models/trees-and-plants/pine.obj`, but named as a map's are, `base:pine`), their
  materials in its `materials.json`, its textures in `textures/` (`base:<name>.png`, as the engine names them; a map's
  theme.json names its own textures only), and its books (`country.json`, the ground's colours by country,
  `crowds.json`, `flocks.json`, `forests.json`, `herds.json`, `hills.json`, `houses.json`, `outfits.json`, `furniture.json`, which says which models the street lamps, what stands across a road (a free ride's line, a workout's rep, the race's arches), the
  bunting and the warning signs are, `theme.json`, `verges.json`) at its top. A base model's materials are always the base's, and a map's own model's always the map's: a map's `materials.json` never
  changes Bikar's models, and Base's never changes a map's.
- **The road's own country** is `country.json`'s `roads` (`CountryBook.Road`; it's Bikar's own, a map can't bring one yet): for each biome (`village` is
  needed, and stands in for any left out) its `tarmac` colour, and how it has worn, 0–1 each: `dust` (the verge's sand
  blown over it, bleached patches) or `frost` (cracks run over with tar, stones worn proud, gravel eating into its edges), and `street` (repairs and trenches, and over 0.45 manholes) or
  `leaves` (leaves along it, damp patches): one of each pair, not both. Where countries meet they blend over the whole border. The colour is
  drawn on every graphics level, the wear on Spectacular and Ultra. Looks only: every surface rides the same.
- **What the roadside builds by rule** looks as `Content/Base/verges.json` says (`VergeBook` in BikarCore lists its
  fields): the dry-stone walls (their stone, cope and ends), hedges and fences along farmland's roads, with the share of
  each by a region's `flavour`; how a vine and its post look (`vines`; Mediterranean country only); the
  sea stacks (`world.terrain.rocks`, and those off a coast road); the avalanche galleries' concrete and walkways
  (`galleries`; `away`, how light the road under the roof is by the hill against its open side) and how they're built (`galleries.designs`, up to 12, below); and the warp tunnels' outside (`tunnels`: their panels' colour by country, their collars, and the bank of
  earth against them where they run on land). It's Bikar's own: a map can't bring one yet.
- **A gallery's design** (`verges.json`'s `galleries.designs`; `GalleryDesign` in BikarCore lists its fields): each
  gallery takes one by where it stands, among those that suit its height (`snowy`: only above the snow line, only below
  it, or either), so a climb's galleries differ. All but its `name` is optional. Metres; heights are over the road. Its
  `concrete`, `material`, `top` and `frame` (its columns', beam's and portal's building material); its `column`s every
  `bay` (4, 8, 10 or 16) on a `sill`: `rows` of [how far up (0–1), across, along], `lean`, `chamfer`, `shade` and a
  `buttress` down the slope; the `beam`, `thick`, `drop`ping at each column from `reach` away, or `arched` between them;
  the `ceiling` as [across (0 the wall, 1 the beam), down], and `ribs` across it; `bands` painted along the wall (`from`,
  `to`, `colour`); its `lamps` (`every`, `long`, `wide`, `out`, `under`, `colour`, `strength`, `halo`, `pool`, `light`,
  `housing`: keep them long or close together, so their light doesn't pulse over a rider at speed) and every how many
  metres one `lights` the road; a slim `line` of light along the wall and, with `portal`, round its mouths; its `portal`
  (`proud`, `splay`, `crown`, `jamb`, `shade`, `stones` for a ring of cut ones, `colour`, `steps` and `cope` for its wing
  wall, `bands` to paint the wall's bands along it, `blocks` for
  courses of cut stone so high, a `cornice`, a `buttress` either side, its middle `raised` over the name, and `turf` hanging over it); a `board` with the gallery's name and length; `icicles`; a `niche` (a model on the walkway, `every` so often);
  a `parapet` (0: turf hangs over the roof's edge); `streaks`, `moss`, a `tray` and `studs`; and how much lighter it is
  near its mouths (`mouth`) and darker towards the hill (`deep`). A design that leaves less than 3.9 m over the road, or
  4.7 over its middle, is refused. The gallery's walls, columns and roof stand where the engine keeps the crowd out of,
  whatever the design.
- **What stands on the hillsides** is `Content/Base/hills.json`'s (`HillBook` in BikarCore lists its fields): the ledges
  that step the steep slopes and cliffs (`ledges`: how many by steepness, how long, tall and proud, how much of that is left on a `cliff`, the shortest
  drawn at each distance, how `clear` of a road they keep, and how `near` one on a sheer wall, where they're smaller and grass grows on them), the patches of the open grass (`patches`: what its colour is multiplied by where it's scrubby
  and where it's dry; and `broad`: patches `size` metres across, each one of its `tones`, darker in a `hollow`, `level` of it on the flat) and the drifts of scrub and stones in the hollows (`drifts`: a few big, more of a middle size, many
  small, by country, the biggest `beyond` so many metres of the road; and `scree`, the stones at the foot of a sheer bank by a road) and each country's own stone (`stones`: what its loose
  rocks' colour is multiplied by, and how thickly its ground has blown over their feet). Two more are optional: `stock`, a few cows or sheep
  at grass on the open slopes, by country, and `walls`, dry-stone walls running up them (a `model`'s lengths, `run` of them; `beyond` is how far off the road both are). Only looks: the ground's heights are the map's. A map's blocks or ground picture has none of it.
- **What the country grows** is `Content/Base/forests.json`'s (`ForestBook` in BikarCore lists its fields): the woods by a
  region's `flavour`, the `meadows` (and `meadows.parkland`, the long grass of a real city's open parkland), a real city's
  mown `park`s and its open `parkland`, the `hedges`, and the `planted` fields of the Mediterranean farms, olive groves
  and vineyards in rows over the whole field (`row` metres apart, a plant every `spacing`, `near` a road in full, `thin`ned
  further off, and past `reach` only the ground's colours). A plant's `leans` (0–1) tilts a low round one with the bank
  it's on; `banks` (optional), by `flavour`, is the low growth on a bank beside a road through the woods: within `reach` metres of the road,
  on ground of the `slope` given (0 level, 1 sheer, as drawn), a spot every `spacing` metres, `fill` of them grown, in clumps of one of its `kinds`
  (ivy, brambles, ferns, leaves; one whose `leans` is 1 lies flat on the bank), not on Smooth; `water.views` leaves gaps in a wood between a lake and the roads by it (within `road` metres of its shore, one
  every `every` metres and `length` wide, `keep` of the trees left in it and nothing under them over `low` metres); and a
  scattered tree's `flavours` gives a feel of country its own `share` of the taller models and their `size` (a dry
  coast's pines are all tall ones). It's Bikar's own too.
- **On a real place's map** (`world.geo`, with its buildings placed by `props.json`: 20 or more of Bikar's houses, or
  `from-gpx`'s building tiles, `osm-<x>-<y>`), the roadside makes up no villages, cottages, bunting or vineyards of its
  own between them.

## `materials.json`

What `usemtl` names mean:

```json
{
  "materials": {
    "stone":   { "texture": "stone.png", "color": "#ffffff", "roughness": 0.9 },
    "iron":    { "color": "#3a3a40", "roughness": 0.4 },
    "flame":   { "color": "#ffb030", "glow": 2.0 },
    "banner":  { "texture": "banner.png", "doubleSided": true }
  }
}
```

`texture` is a file in `textures/` (or one of Bikar's, below): the faces' `vt` (u across, v up, as Blender and most tools write them) say which
part of the picture each corner shows, repeating outside 0–1, so `vt` in metres over 2 tiles a texture every 2 m.
`color` tints the texture (or is the colour, with no texture); `glow` 0–4 makes it give light (with a texture, the
picture shines: its dark parts stay dark, so runes, screens and cracks of magma glow on a dark ground); `doubleSided`
draws both faces (flags, leaves, signs); a texture's transparent pixels (alpha under a half) are cut out. Textures are
for plain materials; the ones the game draws its own way (below) take their own. A face is its vertex colour (white without one) times its material's `color` (or,
for a tint, the copy's colour; `color` is the colour when the game sets none). A face with no material, or one not in
`materials.json`, is drawn in its vertex colours, or grey.

`roughness` 0–1 is how sharply a face shines: about 0.1 for glass, 0.15 for a car's lacquer or a boat's hull, 0.4 for worn
paint and iron; from 0.8 up, or left out, it doesn't. The sun makes a highlight on it, and it mirrors the sky's colours
overhead and the ground's below, more so at a slant; close to at night, the street lamps too. `"metal": true` beside it is
bare metal (chrome, steel, gilt): it mirrors the sky in its own colour, so give it a light one. Both are for faces in
their colours or with a projected picture (below), not a picture laid by `vt`, a `build` material or one that glows.
(Builds up to 0.9.10 refuse a file with `metal`.)

A name `model/material` is that material for that one model only: `"pickup/paint": { "color": "#2e5a8a" }` beside
`"paint"` gives the pickup its own paint while the folder's other models share theirs. It's used before the plain one.

A texture can also be one of Bikar's own, `base:<name>.png` (in `Content/Base/textures`, listed in its
`CREDITS.md`: timber, planks-weathered, painted-planks, bark, bark-oak, bark-palm, thatch, stone-wall, stone-blocks,
stone-mossy, brick, render, concrete, kerb, cobbles, gravel, rock, rock-cracked (Mars's), cliff, roof-tiles, slates,
painted-metal, rust-metal, corrugated, metal-plates, rubber, canvas, knit and denim, each with a normal map
`<name>-n.png`). Bikar's own count against Bikar's budget, not the map's 64 MB.

Bikar's own have variants too, for a model that wants another look of the same material: `timber-weathered` (grey,
split), `planks-dark`, `brick-yellow` (yellow stock), `brick-old`, `stone-coursed` (flat stones in courses),
`stone-rustic` (rock-faced blocks), `granite`, `render-rough` (rough-cast), `plaster-old` (limewash flaking off),
`roof-shingles` (wood), `roof-tiles-old`, `painted-metal-worn` (chipped), `corrugated-rusty` and `hull-plates`
(welded steel plates). `painted-metal` is a clean coat and `corrugated` clean galvanised iron.

### Projected textures

A material can lay its picture on the model's faces by itself, at its real size, whatever shape they are and whether
the file has `vt` or not: a fence's planks, a wall's stones, a bench's grain.

```json
"rail":  { "texture": "base:timber.png", "normal": "base:timber-n.png", "project": "box", "tile": 0.8, "grain": "z" },
"wall":  { "texture": "base:stone-wall.png", "normal": "base:stone-wall-n.png", "project": "box", "tile": 2, "contrast": 0.7 },
"crate": { "texture": "crate.png", "project": "box", "tile": [0.5, 1], "rotate": 90, "own": true }
```

- `"project": "box"` switches it on (without it, `texture` follows the file's `vt` as above). Each face takes the side
  of a box round the model it faces most: faces facing up or down take the top's (the picture's top to the model's
  north, −z), upright ones the side they face, and reads the right way round from outside. It's laid in the model's own
  frame (a part's pivot added) when the model is read, so it follows each copy wherever it's placed, turned, bent along
  a road or merged with others, and a door's or a rotor's picture moves with it. A face's outside is the side its
  normals (`vn`) face where the file gives them; otherwise the way its corners run counter-clockwise, as above, though a
  model wound the other way all through (as Bikar's own bakes are), or a closed piece of one, reads right too.
- `tile`: metres one copy of the picture covers, a number or `[across, along]` (across its width, along its height),
  0.05–100 (default 1). It's in the model's metres, so a copy placed at `scale` 1.4 (a scatter's plant) shows it 1.4
  times as big.
- `grain`: the model's axis the picture's height runs along, `x`, `y` (the default: up a wall, so its courses are level)
  or `z` (front to back). A face that holds that axis takes it (the side of a fence that runs along z, with `"grain": "z"`,
  shows its planks along it); one that doesn't (the fence's end) takes the picture upright. Draw a picture with its
  grain up it: Bikar's own run that way (wood, bark, thatch and corrugated iron's ridges up the picture; brick, stone, slate
  and tile courses across it).
- `rotate`: degrees the picture is turned on each face, anticlockwise as you look at it (−360 to 360, default 0).
- Its colours: the picture's detail (the picture over its own average) times the faces' colour, its vertex colours and
  the material's `color` (or a copy's tint), so a material keeps the colour it had and a tinted crowd stays varied;
  `contrast` (0–3, default 1) is how strong the detail is. `own: true` takes the picture's own colours instead (the
  faces' colour is the picture's average; their vertex colours still shade it), and leaves out `color`.
- `normal`: the picture's normal map (DirectX's, green down, as ambientCG's `NormalDX` and Poly Haven's `nor_dx` are),
  its bumps lit by the sun close to, on the Spectacular and Ultra settings; `bump` (0–3, default 1) deepens or flattens
  them.
- Plain and `drape` faces take it; faces the game draws its own way (`leaves`, windows, water…) keep their colours (a
  warning), and a `sway` face takes `"project": "world"` (below). A `build` material can't be projected too. A model's `.far.obj` and `.distant.obj` are drawn in
  their colours (the picture's average with `own`), with nothing to load. `pixelArt` draws it in hard pixels.
- Faces of one model often share a colour but not a surface (Bikar's scenes are one `plain` material in vertex colours):
  name the faces you want textured with a material of their own (`usemtl stone`), which draws the same until
  materials.json gives it a picture. Bikar Models' material panel (`Tools/ModelViewer`) shows and saves all of this,
  with a checker for each copy's size and which way is up; docs/textures.md has more.

`"project": "world"` lays the picture on as the faces are drawn, in the world's metres rather than the model's: a tree's
bark, a rock, a crowd's clothes.

```json
"pine/sway":    { "texture": "base:bark.png", "normal": "base:bark-n.png", "project": "world", "tile": 1 },
"boulder/rock": { "texture": "base:rock.png", "normal": "base:rock-n.png", "project": "world", "tile": 2 },
"clothes":      { "texture": "base:knit.png", "normal": "base:knit-n.png", "project": "world", "tile": 0.12, "contrast": 0.6, "color": "#8b5cff" }
```

- Across each face, level, and up it (a face lying flat takes it from above, its top to the north), so bark runs up a
  trunk and a rock's strata lie level however it's turned, at the same size on every copy whatever its `scale`.
- It's for faces whose `vt` carry the game's own numbers, and for what the game copies by the thousand: a `sway` face
  (a trunk's corners carry their weights in the wind) takes only `world`; the ground's trees, plants and rocks
  (`plants`), the crowd (`crowds.json`) and the props.json copies all draw it, still swaying, bobbing and cheering, the
  picture moving with them. `box` is better where it can go (a door, a sign, anything turned or bent along a road with its
  picture).
- `tile`, `contrast`, `own`, `normal` and `bump` as above (no `grain` or `rotate`: the picture's height runs up each
  face). Faces of a tint (`clothes`, `paint`) keep each copy's colour, the picture's detail over it.
- A map has 16 looks laid in the world (its materials' different pictures, tiles, contrasts and bumps; the first 16 by
  material name are drawn). Each picture is drawn at 240 px a copy, its normal map close to, on the Spectacular and
  Ultra settings, and fades to the plain colour from 80 m off; the far and distant versions are in their colours.

### Materials the game draws its own way

Like the tints, some material names tell the game how to draw their faces: the name alone, or the name, a hyphen and
a word (`sway-crown`). materials.json can still give them a colour.

| Name | How the game draws it |
|---|---|
| `sway` | Moves in the wind: a tree's trunk and crown, reeds, a palm's fronds. Each corner moves by the third number of its `vt` (`vt 0 0 0.6`): 0 still (at the root), 1 the most (the tips). Give these faces normals (`vn`) to have them shaded round, as Bikar's trees are; without, they're faceted. Its bark takes a picture with `"project": "world"` (Projected textures, above): `sway-bark` names a trunk apart from a crown that sways too. |
| `leaves` | Leaf cards: flat quads showing the world's leaf texture through their `vt` u and v, swaying as `sway` does, each card by its corners' third number. The texture's quarters are three sprays: dense broadleaf (u and v under 0.5), light and open (u over 0.5, v under), a bush's (u under 0.5, v over). Cards are seen from both sides. |
| `leaves-grass` | Cards of grass standing on the ground, their picture's bottom edge at its roots: as `leaves`, showing the world's grass texture instead. Its quarters: low sward (u and v under 0.5), tall hay in seed (u over 0.5, v under), a bunch grass (u under 0.5, v over), broad-leaved herbs. Give them normals pointing up, so they're lit as the ground is, and all of a card's corners one third number: it bends in the wind from its foot. |
| `windows` | Windows: the world's window texture through their `vt` (panes and frames; lit from inside at night), times their colour. |
| `water` | Still water (a fountain's basin, a pond), drawn as the world's lakes and rivers are. |
| `falls` | Falling water (a waterfall's sheet), streaming down. |
| `halo` | A glow round a light at night that always faces you. Each glow is one quad whose four corners are all at the glow's middle; their `vt` are the corners (`0 0`, `1 0`, `0 1`, `1 1`) and the third number its size in hundreds of metres (`vt 1 1 0.032` for 3.2 m). `halo-1.4` with `"glow": 1.4` makes it brighter. |
| `flutter` | Beats in the wind as a flag does: a flag's cloth (put it in a part named `flag`, its pivot at the hoist), a gull's wing tips. Each corner by its `vt`'s third number (0 still, at the pole or the body; up to 0.98 at the free end), its `vt` u when it beats (corners with the same u beat together). Seen from both sides. |
| `board` | A hoarding: the world's sponsor-board texture through their `vt`. |
| `drape` | Lies on the ground wherever the model is placed (a lawn, paving, a path): each corner's y is its height above the ground under it. A face props.json places is cut up by the ride where the ground bends under it, so a side road can be long quads; give it 0.1 m or so of height. |
| `light` | Light itself, added onto what's behind it at night: a pool of lamplight on the road, a beam. Its `vt` say where in the light each corner is (`0.5 0.5` its brightest). |
| `lamplight` | Where a lamp lights the road from at night: a triangle with all three corners at the lamp. It isn't drawn; the ride lights the road round it as it does round its own street lamps. |
| `screen` | A video board's screen: shows the pictures its landmark's `board` lists, one after another, through its `vt` (u across, v up, each picture over the whole screen). See "City maps" below. |

A material can be built of one of the world's building materials, its courses, joints and grain drawn on it the way
Bikar's villages are: `"build": { "wall": "ashlar", "roof": "stone-slab", "seed": 0.37 }`, the `wall` where a face
stands upright and the `roof` where it slopes or lies flat, each one of `brick`, `flint`, `ashlar`, `rubble`,
`render`, `limewash`, `weatherboard`, `logs`, `battens`, `adobe`, `pantile`, `slate`, `shingle`, `stone-slab`,
`plain-tile` or `screed`; `seed` (0–1) shifts the pattern so two things built of the same don't line up.

Bikar's own trees, plants and rocks are made this way (`base:pine`, `base:broadleaf-tree`, `base:reeds`…: in
`Content/Base/models/trees-and-plants` and `rocks`): copy one into your map to change it.

## Textures: `textures/<name>.png`

PNG, **square with power-of-two sides** (16 to 1024 px; the ground's, in `theme.ground` and its zones', may be 2048;
a sky picture, `sky.texture`, may be wider than it's tall: "A sky picture" above), 64 MB of a
map's textures once decoded (4 bytes a pixel: a 1024 px texture is 4 MB). The app reads each one's size from its
header before decoding it, and doesn't draw one that breaks these rules or would take the map over its 64 MB (its
faces keep their colours); a map's textures are let go of with its world. Transparent pixels are see-through (for
`doubleSided` cut-outs). A grey PNG (one channel, or grey and alpha) is fine: it's drawn grey, as an RGB one of the
same greys would be. Pixel art at 64 or 128 px with `pixelArt: true` looks crisp: Inferno Run's are drawn by a
Python script beside it (`Content/community/maps/inferno-run/tools/textures.py`).

## `props.json`: where models go

```json
{
  "props": [
    { "model": "gate", "at": [0, -260], "yaw": 0, "scale": 1, "clear": 15 },
    { "scene": "roadhouse", "at": [420, 80], "yaw": 90, "clear": 30 },
    { "model": "brazier", "along": { "route": "loop", "from": 0.0, "to": 1.0, "every": 40, "side": "both", "offset": 7 } },
    { "model": "wall", "along": { "route": "loop", "from": 0.2, "to": 0.3, "side": "left", "offset": 9, "bend": true } },
    { "model": "rock", "scatter": { "centre": [0, 0], "radius": 450, "count": 150, "seed": 7, "scale": [0.7, 1.5] } }
  ]
}
```

Each placement is a `model` (a name in `models/`, or `base:<name>`) or a `scene` (a name in `scenes/`), and one of:

- `at`: one copy at a spot, turned `yaw` degrees clockwise (0 faces its front north). `clear` (m, up to 500): no base
  scenery inside that radius (trees, rocks, houses, the countries' roadside things, the crowd and its boards); a bent
  segment's copy keeps it clear round the middle of the road where the copy starts, so a run of wall clears its stretch.
  A copy is drawn where you put it, on the road too: `bikar map check` warns of one that stands on the tarmac (a real
  junction's signpost, say: the ride's road, 10 m wide, is wider than the real one), and leaves alone what spans the road
  (9 m wide or more) or hangs over it.
  Without a `clear`, the crowd still never stands in a copy: wherever a model has a face between knee and head height
  (a wall, a fence, a crate, a trunk), and in a scene's pieces and a billboard's stand, it stands a step aside.
- `along`: copies along a route (its `id`), between two fractions of the lap (`from`, `to`, 0–1; `to` below `from`
  runs on through the start line), every `every` metres, on the `left`, `right` or `both` (the default is `right`)
  sides, `offset` metres from the road's centre (the road is 10 m wide, and riders ride up to about 4.5 m out from its middle;
keep `offset` over 6, or 5.5 for something low at the very edge). A copy's front
  (−z) points the way the riders go and its +x away from the road; on the left it's turned round, so its +x still
  points away from the road. `yaw` turns it further (180 faces the riders coming).
- `along` with `"bend": true`: the model is a segment of something that follows the road (a wall, a fence, a crowd
  barrier, a row of boards, a gallery or a tunnel): copies laid end to end (or `every` metres apart, start to
  start), each bent to the road's curve and its rise, every corner at its distance along the road and across it
  from where the copy starts. Model the segment straight, its length along z (its front at the smallest z), its
  base at y 0 at the road's height (`lift` raises it), x across (away from the road), centred on x 0 for something
  that spans the road (`offset` 0). For a wall or a fence leave `every` out, so it runs on unbroken (an `every`
  longer than the segment leaves a gap after each copy, and `bikar map check` warns of it), and give the segment a
  post at one end only: the next copy's stands where this one ends, so two would stand together at every join.
- `scatter`: `count` copies at random (the same every time for a `seed`) in a circle (`centre`, `radius`), turned at
  random, at random sizes in `scale`, never on a road.
- **Woods.** Where Bikar's own trees that a map places (`base:broadleaf-tree`, `base:birch`, `base:pine`, `base:fir`,
  `base:poplar`, `base:bush` and the rest) stand close enough for their crowns to cover most of the ground (a tree every
  10 m or so), the ride grows a wood round them: saplings, bushes and ferns between them, grass and flowers at the
  wood's edge by the road, logs and stumps, and a few younger trees, never on one of yours. Open ground, a park's lone
  trees and an avenue are left as they are. `bikar map from-gpx` fills OpenStreetMap's woods this thickly near the
  route. Make a wood of trees of a wood's height: `base:forest-beech` (24 m), `base:forest-oak` (20 m),
  `base:forest-pine` (26 m) and `base:forest-spruce` (30 m) at 0.5 to 1.1 of their size, 10 to 12 m apart (their crowns are
  wide), rather than `base:broadleaf-tree`, a 6 m roadside tree whose trunk grows as thick as a hut at three times its size. A map that brings its own `plants` (theme.json) grows none of this. (On a real city's mown lawns it's only short
  grass and daisies.)
- **Farmland and mountain roads** grow trees of their own beside them, and hedgerows along the fields' boundaries: they keep
  off what your placements stand on and their `clear`, so give a house or a yard near the road a `clear`.
- Everything stands on the ground; `"lift": m` raises it; `scale` sizes it (0.01–100).
- `vary` (with `along` or `scatter`): how each copy differs from the next, drawn the same every time. `scale` is the
  range a copy's size comes from (0.1–10, 1 the model's own), and `tint` gives each tint material (`clothes`,
  `paint`…: "Colours the game sets" above) a palette of 1–64 colours, one drawn for each copy:
  ```json
  { "model": "brazier", "along": { "route": "loop", "from": 0, "to": 1, "every": 40, "side": "both", "offset": 7 },
    "vary": { "scale": [0.9, 1.15], "tint": { "paint": ["#7a0c0c", "#3a3a40"] } } }
  ```
  Bikar's own crowds vary the same way: `Base/crowds.json` gives a country (`mars`) its own crowd, a few models
  (`spectator-mars-1` to `-6`) with a `vary` and the share of those with an arm up who hold a flag (`"flags": 0.22`).

### Billboards: `billboard` placements and `billboards/`

A placement can be a billboard instead of a model: a board showing a picture from the map's `billboards/` folder.

```json
{ "billboard": { "size": [6.1, 3.05], "mount": "stand", "sides": 2, "lit": true }, "at": [420, 80], "yaw": 200, "lift": 2.4 }
{ "billboard": { "size": [12.2, 3.05], "mount": "wall", "image": "fizzwheel-cola-wide.jpg" }, "at": [610, -40], "yaw": 95, "lift": 4 }
```

- `size`: the picture's width and height in metres (0.5–40 by 0.5–20). A 48-sheet is 6.1 × 3.05, a 96-sheet 12.2 × 3.05.
- `mount`: what holds it. `stand` is on its own legs from the ground; `wall` is flat on a wall behind it; `bridge` is on
  a bridge's face, its height measured from the road under it.
- `lift`: how high the picture's bottom edge is, in metres.
- `yaw`: the way the picture faces (degrees clockwise from north).
- `sides`: 2 puts the picture on the back too. `lit` adds lamps over it, and the picture glows (a backlit poster, a screen).
- `image`: names the board's picture. Without it, a board shows one of the folder's pictures, chosen by where it stands,
  from those nearest its own shape. So a picture dropped into `billboards/` comes up on the boards, and a wide board
  takes a wide picture. A picture of another shape is cropped evenly to fit, never stretched.
- Pictures are JPEG or PNG, 16–2048 px each way, any shape, named like any file (`spring-sale.jpg`). They count in the
  map's 64 MB of decoded textures, so keep them small: 768 × 384 is plenty for a 48-sheet.
- A landmark's video board (`landmarks.json`, `board`) can show them too: a `"billboard"` slide in its program shows the
  next picture from the folder.

Bikar's London places its boards with `Content/tools/london/billboards.py`: OpenStreetMap's real billboards near the courses,
railway bridges over them, end walls facing the riders, and stands at junctions. Its pictures are drawn by
`Content/Maps/london/tools/billboard_art.swift`, every brand on them invented.

### `scenes/<name>.json`: models laid out together

A scene is a few models arranged as one thing (a farmstead, a café's terrace, a roadhouse), placed by props.json like
a model (`"scene": "<name>"`, with `at`, `along` or `scatter`, `yaw`, `scale`, `clear` and `lift`; a scene doesn't
`vary`).

```json
{ "pieces": [
    { "model": "base:fountain", "at": [0, 0] },
    { "model": "base:village-bench", "at": [4, -2], "yaw": 90 },
    { "model": "crate", "at": [2, 3], "lift": 0.9, "flat": true },
    { "model": "base:pickup", "at": [-8, 3], "yaw": 200, "tint": { "paint": "#2e5a8a" } }
] }
```

- `at`: the piece's spot in the scene's own frame, in metres: x to the right and y towards the back when the scene
  faces north (as a model's x and z). `yaw` (degrees clockwise) and `scale` turn and size the piece in the scene.
- Each piece stands on the ground under its own spot, `lift` above it; `"flat": true` stands it at the height of the
  ground at the scene's middle instead (for a piece that sits on another); `"slope": true` leans it with the ground
  under it instead, so both ends of a parked car, van or scooter have their wheels on a slope.
- `tint` sets the piece's tint materials' colours (`paint`, `clothes`…).
- `from` is the lowest graphics level that draws the piece, `balanced`, `spectacular` or `ultra` (every level draws it
  without one): mark a scene's extras (the second car, half the flock) so it stays light on older devices. What it's
  for must read without them. Builds before 0.9.11 refuse a scene that has one.
- 1–2,000 pieces; a piece is within 2,000 m of the middle. A scene's pieces are models (scenes don't nest).

### `roadside.json`: scenes along every road

Where props.json puts a scene at a spot you choose, roadside.json lets the ride set scenes down along every road of the
map by rules: a farm with its yard every few hundred metres of farmland, a fishermen's beach where the road runs by
the sea, a fingerpost at each junction, a cross on top of each climb. The ride plans them once for the world, where the
ground suits each (level enough, dry, clear of the roads, the villages, the landmarks, the race's furniture and each
other), the trees keep off their ground, and each is drawn from its scene file (`scenes/<name>.json`) as props.json
draws one.

```json
{ "scenes": {
    "farmstead": { "radius": 16, "setback": [5, 8], "rise": 3.6, "step": 3, "big": true,
                   "variants": [ { "flavour": ["alpine"], "scenes": ["farmstead-alpine"] }, { "scenes": ["farmstead"] } ] },
    "well": { "radius": 2, "setback": [3.4, 6], "rise": 1.2, "step": 1.4, "variants": [ { "scenes": ["well"] } ] },
    "fishers-beach": { "radius": 9, "setback": [4, 7], "rise": 2.4, "step": 2.6, "side": "sea", "beach": true, "big": true,
                       "variants": [ { "scenes": ["fishers-beach"] } ] },
    "fingerpost": { "radius": 1.7, "setback": [2.4, 2.4], "rise": 1.4, "step": 2,
                    "variants": [ { "scenes": ["fingerpost"], "arms": { "model": "fingerpost-arm", "first": 2.3, "step": 0.26 } } ] } },
  "decks": [ { "biome": ["village"], "big": [["farmstead", 3]], "small": [["well", 2]] },
             { "biome": ["coast"], "big": [["fishers-beach", 3]], "small": [["well", 1]] } ],
  "spacing": { "village": [320, 150], "coast": [330, 120] },
  "villageEdges": { "fishing": ["fishers-beach", "well"] },
  "junctions": "fingerpost", "summits": "well", "bridgeheads": "well", "farDetail": 25 }
```

- **A kind of scene** (`scenes`, its name 1–64 of `a–z 0–9 - _`): `radius` (m) the ground it takes; `setback` [least,
  most] metres of clear verge between the road's edge and it; `rise` the most the ground may rise or fall across it;
  `step` the most its middle may stand above or below the road; `"shadow": false` throws none (slats on a steep bank); `big` for a yard or a clearing (dealt from a deck's
  `big` list) rather than something on the verge; `open` for one that needs open ground (a paddock, a pasture): it never
  stands in a wood.
- Where it goes: `side` `either` (the default), `sea` (the side the sea is on; `anySide` lets it stand either side
  where there's no sea near), `inland`, `uphill` or `downhill`; `beach` lets it come right down to the water;
  `straight` (m) needs the road straight that far either way (a sea wall, a pipe run that follows it); `water` `sea`
  or `lake` stands it at that water's edge, found out from the road, and builds it level with the water (a jetty, a
  groyne): its scene's spots are metres above the water, every piece `flat`; `slopeAbove` (m) wants the ground across it
  to rise that much above the road; `aboveRoad` (m) its middle that much above the road; `landmarks` (m, default 55)
  how far it keeps from a landmark; `line` a line of things running out across the ground (a lift's pylons, tracks into
  the dust): checked every `every` metres from `from` to `to` out, `clear` metres off every road and `margin` off the
  other scenes, bending `curve` × x² / `bend` sideways (straight without `bend`), each point keeping `block` metres, the
  ground at `climbAt` out at least `climb` above the scene, and `end` [x, metres] kept clear.
- A scene of just one of Bikar's models needs no file: name the model, `"scenes": ["base:scene-well"]`. It stands at the
  scene's middle, and doesn't count against the map's 128 scenes.
- `variants`: how it's drawn, by the country it stands in: the first whose `flavour` (`mediterranean`, `alpine`,
  `temperate`, `other`: the feel of the map's regions), `biome` (as `map.json`'s) and `snowy` (above the snow line)
  match, and `side` (`left` or `right`, the side of the road it's on: a board whose face is turned to the riders coming
  needs a mirrored one on the other side) (each left out matches anything), and of its `scenes` the site's own (each site draws one at random, the same
  every time). A line's scenes bend in turn: the first the variant's `curve` (1, or -1), the next the other way.
  `arms` (a junction's scene): an arm (`model`) down each road that leaves the junction, up to `most` (4), the first
  `first` metres up the post and each next `step` lower, its tint materials coloured from `tints` in turn
  (`{ "paint": ["#22e4ff", "#ff2e88"] }`).
- **Decks** (`decks`, the first that matches a country): for `biome` (one or more), and if given a `flavour` and
  `snowy`, the `big` and `small` kinds dealt, each with how often (`["farmstead", 3]`): a larger scene every
  `spacing[biome][0]` metres or so (from 0.55 to 1.45 times it) and a small one every `spacing[biome][1]` (0.45 to
  1.55 times), never the same kind as one of the last three.
- **Places that deserve one:** `junctions` (where three or more of the map's roads meet), `summits` (the top of each
  climb of 20 m or more, at most one in 260 m) and `bridgeheads` (each land end of a bridge) name a kind each;
  `villageEdges` the kinds tried in turn just outside each kind of village (`map.json`'s villages' kinds).
- `farDetail` (m, default 25): a scene's pieces further than this from the road's edge are drawn in their far versions.
- A scene's model can hold a whole yard: its things each a `stand` part (on its own ground) and the faces between
  them `drape` (Models: "Named parts", "Materials the game draws its own way"). Bikar's island
  (`Content/Maps/velora/roadside.json`) has its scenes baked this way by a test
  (`BikarTests/SceneBake.swift`; its models are the base's `scene-<name>`).

### `villages.json`: how the villages are built

A map's villages are its places with a kind (map.json's villages: a name, a `kind`, a centre and a reach; 0 at the
middle, 1 at the edge). Wherever a road runs through one, the ride builds its street from `villages.json`: houses tight
at the kerb in its heart (`core`, out to 0.4 of its reach), in gardens further out (`inner`, to 0.75) and the odd farm
or shed at its edge, each built the way its place builds, with lamps, bunting, benches and its square.

```json
{ "styles": {
    "honey-stone": { "walls": [{ "material": "ashlar", "colours": ["#d9bf8e", "#d4b47f"] }],
                     "odd": [{ "material": "render", "colours": ["#e8b888"] }], "oddChance": 0.15,
                     "roofs": [{ "material": "pantile", "colours": ["#b4613f"] }], "flat": { "material": "screed", "colours": ["#c8b496"] },
                     "shutters": ["#5e7452"], "trim": ["#e8dcc4"], "forms": ["hip", "gable", "gable"], "pitch": [0.32, 0.42],
                     "eaves": 0.35, "roof": "low-plain" } },
  "styleOf": { "villages": { "Hillton": "honey-stone" }, "regions": { "The Vale": "honey-stone" }, "otherwise": "honey-stone" },
  "chalets": "honey-stone",
  "kinds": {
    "hill": { "core": [{ "share": 0.3, "houses": ["townhouse-2-shop"], "shop": true }, { "share": 0.7, "houses": ["townhouse-2", "townhouse-3"] }],
              "inner": [{ "share": 1, "houses": ["villa"] }], "edge": [{ "share": 0.45, "houses": ["farmhouse"] }],
              "shops": ["BAKERY", "BIKAR CYCLES"], "lamp": "base:street-lamp-ornate", "kerb": "base:planter", "lane": "wall",
              "square": "square-hill", "cars": ["base:pickup"] } },
  "squares": { "Hillton": "square-hill" },
  "shops": { "townhouse-2-shop": { "sign": [0, 3.45, -4.08], "size": [5.76, 0.6], "fill": "#2a2a2a", "fills": { "render": "#1a3a6a" } } },
  "signs": { "square-desert": [{ "text": "DINER", "sub": "OPEN 24 H", "at": [5.4, 5, -8], "yaw": 90, "size": [7, 1.8], "fill": "#ff2e88", "neon": true }] },
  "town": { "colours": ["#e8c890", "#e0a880", "#f0e2c8", "#d89a6a", "#e6d2a8", "#c9b8a0"], "below": 30, "pitched": 0.55, "pitchedBelow": 24 } }
```

- **Styles** (ways of building): `walls`, most houses' materials and the colours they come in (`material` one of
  `brick`, `flint`, `ashlar`, `rubble`, `render`, `limewash`, `weatherboard`, `logs`, `battens`, `adobe`, `pantile`,
  `slate`, `shingle`, `stone-slab`, `plain-tile`, `screed`, laid over the faces by the building shader in true size),
  `odd` the odd one out's (`oddChance` of houses), `roofs`, `flat` (a flat roof's finish), `socle` (a plinth, on
  `socleChance` of them), `shutters`, `trim`, `surrounds` (window surrounds in the trim), the roof `forms` dealt,
  `pitch` (rise over half the span), `eaves`, `chimney`, and `roof`: the family of house models whose roofs suit it.
  Each house's look is drawn from its style by where it stands, so the same house is always the same: its own shade of
  the colours, its materials, its roof's form.
- **Where:** `styleOf` gives each village's style (and the lanes' round it, to a bit over twice its reach), each
  region's further off, and `otherwise`; `chalets` the style the roadside's chalets are built in anywhere. A map
  without a `villages.json` builds in the base's (`Base/houses.json`: brick and slate).
- **Kinds:** each zone's `core`, `inner` and `edge` choices: a `share` of the plots (what's left is an empty plot),
  one of `houses` (a house model, below), a `shop` with one of the kind's `shops` over it, `walls` to keep a choice to
  houses of those materials. `lamp` and `kerb` (bollards or planters in the heart) are models; `bunting` (true);
  `lights`, a string of lights across its street every 32 m (a model that spans the road, its poles 6.5 m out:
  `base:festoon-mixed`, `-warm` or `-neon`); `neon`, the colours (up to 64) its shops' signs light their fronts and the
  pavement with at night;
  `lane`, `wall` or `fence` along the kerb in the gardens; `square`, the scene laid out as the square where the road
  comes nearest the middle (`squares` gives a village one of its own); `pier`, a timber pier out over the sea where
  its road runs by the water; `jetties`, on a lake shore; `quay`, a working harbour (a quay wall, bollards, moored
  boats, crates, cranes, a marina, and `light`, its lighthouse) round which the city's own blocks stand; `boats`
  (boats on trailers at the kerb) and `cars` (a model with a `paint` tint, one picked for each) for its street life;
  `flowers` and `washing` at the houses (each of the three on unless it's `false`: `streetLife`, `flowers`, `washing`);
  `fronts`, up to 16 models that the houses in its heart which aren't shops set out before their fronts now and then (a
  bench, a bicycle, a table: the back of each at −x, its front to +x, its `paint` in a colour of the boards about it).
  A quay's `yards` (up to 16 scenes, each within 17 m of its middle) are laid on
  the empty blocks of the back streets round it, one to a block, where it's level, dry and off the roads: a container
  yard, a car park, a lawn under trees.
- **Zones** (`zones`, optional): which shops open where, so that a town's bakers are in its parade and its garage at its
  edge. Without it a village's shops are its kind's, by chance.
  ```json
  "zones": {
    "kinds": { "parade": { "trades": ["baker", "cafe", "books"], "every": 13, "boards": [["#7a1f2b", "#fff4dc"]], "neon": ["#ffb03a"] },
               "works": { "trades": ["garage", "tyres"], "every": 26 }, "homes": { "trades": ["grocer", "pub"], "every": 90 } },
    "otherwise": "homes",
    "places": { "Hillton": { "zones": [{ "zone": "parade", "at": [440, -640], "radius": 90 }, { "zone": "works", "at": [610, -500], "radius": 60 }],
                             "shops": { "baker": ["PANE E SOLE"], "cafe": ["CAFFÈ DEL COLLE", "BAR CENTRALE"], "garage": ["AUTOFFICINA"] } } } }
  ```
  `kinds` (up to 16) are the kinds of place: the `trades` that open there (up to 64, any words of `a–z 0–9 -`), a shop on
  each side of the street `every` so many metres (6–1,000, default 14), and the colours of its shops' `boards` (each its
  fill and its letters) and signs (`neon`); left out, the house's and the village's own. A place's `zones` are circles of
  the map's metres, the first that holds a spot its zone, and `otherwise` is everywhere else. `shops` are the names over a
  village's shops by trade, each opened once, from the middle of the village out, the zone's trades in turn: most of the
  street by its middle, thinning out to the zone's ends, so give a high street as many names as you want shops (most
  open; a few places are on the square or by a bend); a house with no shop left for it is a home. The places are measured along the map's roads, so a shop is the same from
  either direction and on every course. A made-up town's blocks take theirs from the building kit's zones of the
  same names (city-kit.json's `zones`).
- **House models** are named `<house>-<form>-<roof>` (`townhouse-3-hip-low`), or `<house>-flat` under a flat roof; a
  kind names them without the suffix, and each copy takes the one for its look. A house faces the road with its front
  (−z), its frontage along x; a cottage or chalet stands end-on, its front along the road. Its walls' extent (the faces in
  `paint-wall…` materials) is its plot. A house whose walls run down below its origin (footings) stands with its floor
  at the high side of its plot.
- **Paints:** a house model's faces take their colour and building material from the house's look by their material's
  name: `paint-<colour>` (`wall`, `roof`, `flat`, `socle`, `shutter`, `trim`, `chimney`) the look's colour and that
  colour's own building material; `paint-<colour>-<build>` the colour with another (`wr` walls under the roof, `wf`
  walls under a flat roof, `ws` walls under snow, `rr` the roof's own on a steep face, `ss` the plinth's, `cf` the
  chimney's, `boards`, `stone` a garden wall's, `none`); `build-<build>` keeps its own colour and takes only the
  material. What the look leaves out (shutters, a plinth) takes the walls' colour and material, so it melts into them.
  Bikar's base has a set (`Content/Base/models/houses`, baked by `BikarTests/VillageExport.swift`): `townhouse-2`,
  `townhouse-3`, `townhouse-3w`, `townhouse-4w` and their `-shop`s, `villa`, `stone-cottage`, `farmhouse`, `barn-timber`,
  `boat-shed`, `cottage`, `cottage-b`, `chalet`, `chalet-snow`, `alpine-house`, `alpine-house-2`, `alpine-house-shop`,
  `timber-house`, `timber-house-l`, `timber-house-shop`, `cabin`, `adobe`, `adobe-2`, `adobe-s`, and
  `deco-2-shop` (a seaside front with a stepped parapet and fins), in the roof families
  `low`, `low-plain`, `steep`, `steep-plain`, `mid` and `wide`.
- `alike` lists houses that take each other's plots, `"alpine-house": ["alpine-house-2", "chalet", "cottage"]`: a plot
  dealt the first may get any of them, never the same as the house next door, and about one in five stands side on to the
  road. `snow`, a material and its colours, is what lies on the roofs in mountain and snow country above the snow line
  (`world.terrain.snowline`), on a house without a `<house>-snow` model of its own. What a map leaves out of either is the
  base's. Behind some of a street's houses, where the ground allows, stands a second row: houses of the kind's `inner` and
  `edge` choices, across a yard. Roofs never cut into each other: a plot is as wide as its house's eaves.
- `seats` says how a house model meets the ground, by its name without the roof's suffix: `"cottage": { "front": "+x",
  "door": [3.4, -1.9], "steps": [3.4, -2.6, 4.4, 0.9], "sill": 1, "footing": 4.5 }`: the way its front faces (`-z`, the
  default, `+x`, `-x` or `+z`), its front door (x, z), the ground its own steps take (least x and z, most x and z) and
  how far under the door they come down (`reach`, default 1.8 m), and three heights from its origin: its door's sill
  (`floor`, default 0), its lowest window's (`sill`) and the foot of its walls (`footing`, metres down); what's left out
  is read from the model. A house stands with its door 0.15 m or more over the highest ground along its front, its back
  and sides no more than 0.8 m into a slope and never to a window, and its door no higher than its steps reach; where it
  can't, another spot or house is tried, then the plot is left empty. A house with no footings of its own gets a plinth,
  and one with no steps gets some, where the ground falls away. A house a map places itself (props.json, a scene) is
  seated the same way, as near as its spot allows, and is built as its country builds (`styleOf`, or the base's style),
  but for the colours its placement gives (`vary`'s or a piece's `tint`); one of props.json's on a bank so steep that its
  door would stand more than 1.2 m up turns half round where it stands, its front uphill. A building that is one `stand` or `footing` part of a model (a
  farmyard's house) is seated so too if it has a seat, by the model's and the part's names: `"scene-farmstead/footing-1":
  { "front": "-x" }`; `"with": "stand-1"` keeps another part level with that one. Bikar's own are in `Base/houses.json`.
- `shops` puts a shop's sign on a house model (its middle in the model's frame, its size, its colours, by wall
  material in `fills`); `signs` puts signs on a square's scene (in its frame: x away from the road, y up from the
  square's level, z along it; `yaw` degrees clockwise from facing the road); `town`, a map's own town's lower blocks'
  colours and how many have a pitched roof.
- **Behind the roads:** `backstreets` lays a town out behind the row of blocks along its roads, for `city` country (where
  no real city's data covers it) and `grid` country. One plan of square blocks covers the whole of the country, the same
  on every route; a map's own takes the place of the base's (`Base/houses.json`) for the countries it gives. (An added map
  of a real place, with a `world.geo`, has only its own: its streets and buildings are the ones it places.)
  ```json
  "backstreets": { "city": { "block": 96, "street": 12, "turn": 17, "parks": 0.09, "parkTrees": 0.4,
      "ground": { "street": ["#4a4c52", "#54565c"], "pavement": ["#a8a49b"], "yard": ["#86837c", "#a09b91"], "park": ["#5a8646", "#7aa355"], "walk": 3.5 },
      "blocks": { "share": [0.55, 0.95], "clumps": 420, "clear": 42, "height": [9, 27], "tall": 0.03, "tallest": 46, "fall": 4,
                  "depth": [13, 19], "width": [16, 34], "colours": ["#d9cbb2", "#b98f74"], "pitched": 0.5, "pitchedBelow": 20 },
      "trees": { "model": "base:broadleaf-tree", "every": 26, "size": [1, 1.6] } } }
  ```
  - `block` (40–400 m) is from one street's middle to the next, `street` a street's width, `turn` the degrees the plan is
    turned, `parks` the share of blocks that are parks and `parkTrees` how thickly trees grow in them (0–1).
  - `ground` (without it, the country's own): the colours of the streets, pavements (`walk` metres wide), yards and parks;
    the first and last of each list are the two a slow noise moves between.
  - `blocks` (without it, nothing is built): two rows on each block, facing its streets, `share` of the plots built on
    where the town is thinnest and thickest (patches `clumps` metres across, and thickest within `centre` metres of a
    set piece); no wall within `clear` metres of a road's edge; `height` in metres, `tall` of them up to `tallest`;
    nothing where the ground falls more than `fall` across one. `colours` are their walls' (a map's `town` colours
    first), `pitched` of those lower than `pitchedBelow` under a pitched roof. `edges` lights their corners and the tops of
    their walls in one of its colours, `line` metres wide and `glow` (0–4) bright: a city of light on dark walls. `heroes` (0–1, all) of them shine that
    bright and the rest `dim` (0–1) of it, so a few are seen first.
  - `trees`: a street tree every `every` metres along the pavements, `size` times its model.
  - Nothing of it stands in a village, a lake or the sea, on a slope too steep, or by a set piece, a scene or a placement's
    `clear`. It's built within 460 m of a road, about 30 triangles a building.

## `life.json`: what moves

Things that move on their own: drifting, going round a course or along a line, flocks wheeling over a spot, placed
copies that move where they stand, and timelines (a model's parts moved by keys over a cycle, such as a launch). Every
one moves off the shared clock (the time in UTC), so riders in the same place see the same thing at the same moment.
Every list is optional; Velora's (`Content/Maps/velora/life.json`) is a full example.

```json
{ "movers": [
    { "name": "balloon", "model": "base:balloon-1", "tint": { "paint": "#d8342e", "accent": "#f4e9d0" },
      "height": 210, "drift": { "centre": [1200, 3400], "reach": [300, 240], "rise": 22,
                 "periods": [760, 190, 910], "phases": [0, 0, 0.3] }, "spin": 240 },
    { "name": "yacht", "model": "base:yacht-sailing", "scale": 1.5, "height": { "water": 0 },
      "circuit": { "centre": [1000, 4850], "radii": [260, 120], "period": 340, "phase": 0, "clockwise": true },
      "bob": { "height": 0.2, "period": 7 }, "lean": { "angle": 9, "sway": 0.15 } },
    { "name": "cabin", "model": "cabin", "count": 8, "tints": [{ "paint": "#c8322e" }, { "paint": "#e8b820" }],
      "path": { "points": [[0, 0, 900], [600, -40, 1400], [600, -48, 1400], [0, -8, 900]], "closed": false, "speed": 6 },
      "facing": 90 } ],
  "flocks": [{ "name": "gulls", "flock": "gulls", "at": [200, 4455], "height": { "surface": 26 }, "radius": 30 }],
  "moving": [{ "model": "base:tumbleweed", "roll": { "distance": 6, "period": 14, "radius": 0.45 } },
             { "model": "cow", "graze": { "radius": 5, "pace": 0.4, "pause": [10, 40], "dip": 50 } }],
  "timelines": [{ "name": "rocket", "model": "rocket", "at": [400, -900], "period": 600,
      "parts": [
        { "part": "stage-1", "keys": [[0, 0], [426, 0], [500, 15000, "in"], [500, 0], [520, 0], [520, 9000], [590, 0, "out"]],
          "shown": [[0, 500], [520, 600]], "hideAbove": 12000 },
        { "part": "flame", "with": "stage-1", "shown": [[420, 500], [555, 590]], "flicker": [0.9, 0.12], "additive": true } ],
      "effects": [{ "kind": "dust", "with": "flame", "below": 300, "color": "#c76b42", "opacity": 0.35, "radius": 14,
                    "rate": 260, "size": 6, "life": 5, "speed": 16 }] }] }
```

- **Movers** (`movers`): a `model` (the map's own, or `base:<name>`) moving one of three ways:
  - `drift`: wandering about `centre` by up to `reach` metres east and south and `rise` up and down, each a wave of
    its own: `periods` (seconds: across, up, along) and `phases` (0–1). A balloon.
  - `circuit`: round an ellipse about `centre`, `radii` east and south, once every `period` seconds, starting `phase`
    (0–1) of the way round from its east end, `clockwise` (seen from above; the default) or not. A yacht, an airship.
  - `path`: along `points` (`[x, y]`, or `[x, y, height]` to give each its height) at `speed` metres a second (or
    once every `period` seconds: where along it is then the share of the lap the clock has run), round
    and round: `closed` (the default) joins the last point back to the first; otherwise it starts again from the
    first. `smooth` draws a curve through the points. `count` copies are spaced evenly along it (a cable car's
    cabins), coloured from `tints` in turn. `follow` names lines a set piece carries (landmarks.json's `paths`, a
    cable car's `"up"` and `"down"` ropes), joined in turn: where the world has them they're the line, ridden at
    `speed`, so the cabins stay on the ropes, each facing along the first line (start to end) unless it has a
    `facing`; `points` are for where it hasn't.
  - `height`: metres above the sea; `{ "surface": m }`, metres above whatever is under it (the ground, or the water
    where it's over a lake or the sea: a flock); `{ "water": m }`, metres above the water (the lake it's over, or the
    sea: a boat, whatever the bed under it); or `{ "clear": m, "least": m }`, over the highest ground under its
    course by `clear`, never below `least`. `surface` and `water` are read at the middle of its course (a drift's or
    a circuit's centre, a path's first point). A path's points with heights keep theirs.
  - It faces the way it goes, unless it has a `facing` (degrees clockwise from north, always) or a `spin` (seconds a
    turn about its upright). `bob` (`height`, `period`, `phase`) moves it up and down; `lean` (`angle` degrees, to its
    left; negative to its right) leans it about the way it goes, swinging by `sway` (a share of itself) with its bob:
    a yacht heeling into the wind.
  - `tint` colours its tint materials (`paint`, `accent`…: "Colours the game sets" above), or `tints` each copy in
    turn; `scale` sizes it; `routes` (map.json's ids) puts it only on those courses; `name` is what the screenshot
    camera calls it (`-bikar-sight <name>`).
- **Flocks** (`flocks`): one of Bikar's flocks (`gulls`: `Base/flocks.json`, its rings, birds and bob) wheeling over
  `at`, `height` as a mover's, `radius` metres across; over a city it rises clear of the roofs under it
  (keep it off bridges and landmarks yourself); `slower` adds seconds to each ring's turn, `phase` (0–1) and
  `seed` make one flock unlike the next.
- **Placed copies that move** (`moving`): every copy of `model` the map places (props.json, scenes, the roadside's
  scenes) moves where it stands, each in its own time: `pop` (`depth` metres down out of sight for `hidden`, a share
  of every `period` seconds, then up again: a marmot), `roll` (`distance` metres out along its own x and back every
  `period` seconds, turning as a ball of `radius`: a tumbleweed) or `graze` (a grazing animal: it turns to face
  somewhere within `radius` metres of where it stands, 0.1–100, walks there at `pace` metres a second, 0.05–10, on the
  ground, and stands for `pause` seconds, a number or [least, most] up to 3,600, a little longer after a short walk,
  with its `head` part dipped `dip` degrees, 0–90, default 40, looking up now and then in a long pause; then turns and
  walks again. A model without a `head` part wanders and stands with its head still). These copies are nodes of their
  own, not baked into the map's squares, so keep them to a few hundred.
- **Timelines** (`timelines`): a model whose named parts (`o stage-1`, `o flame`: "Named parts" above) move by keys over
  a cycle of `period` seconds, with effects. It stands `at` a spot (the map's metres, on the ground there, turned
  `yaw`), or in `places` (`[{ "routes": ["loop"], "at": [x, y] }]`, a spot for each course). It runs on the clock
  (`"start": "clock"`, the default: every `period` seconds since 1 January 1970 UTC, so every rider sees the same
  moment), or from when you first come within so many metres (`"start": { "near": 300 }`).
  - Each part: `keys` (`[seconds, metres up]`, or with an ease from the key before: `"in"`, speeding up from rest, the
    share of the way the share of the time squared; `"out"`, slowing to rest, 1 − (1 − share)³; `"linear"`, the
    default; two keys at one moment jump), `shown` (spans `[from, to)` of seconds it's seen; always, if none),
    `hideAbove` (out of sight once lifted higher), `with` (another part it rides on, given before it), `flicker`
    (`[size, by]`: drawn at `size` of itself, flickering by up to `by`: a flame), `stretch` (`[metres, times]`: drawn
    that many times as long while what it rides on is lifted above that) and `additive` (drawn as light added to
    what's behind it: a flame, an exhaust). The model's parts a timeline doesn't name stand still (a pad).
  - Effects: `dust` thrown up round the model's foot while the part `with` is seen and lifted less than `below`
    metres: `color`, `opacity`, `radius` (metres round), `rate` (a second), `size`, `life` (seconds) and `speed`.
- **Turning parts** of a map's landmarks (the book's `turn`, a set piece's parts) turn off the same clock.
- For screenshots: `-bikar-life-time <seconds since 1970>` holds the clock, and `-bikar-rocket <moment>` holds every
  timeline at that moment of its cycle: seconds into it, or one of the timeline's `moments`
  (`"moments": { "ignition": 423, "liftoff": 429 }`).

## `structures.json`: what the roads build by rule

What the engine builds along a map's roads where the road's own shape calls for it. All are optional.

```json
{ "bends": { "climbs": [{ "name": "Col du Géant", "bends": [[4210.5, -812.2], [4302.1, -760.5], [4290.8, -655]] }] },
  "galleries": { "countries": ["alpine", "snow"], "names": ["Galerie du Balcon", "Galleria Luna"] },
  "avenues": [{ "model": "base:palm-tall", "villages": ["fishing"], "every": 24, "out": 2.4, "least": 0.75, "most": 0.95 },
              { "model": "base:palm-tall", "countries": ["coast"], "every": 24, "out": 3.2, "share": 0.6, "above": 40, "shore": 150 }],
  "sea": { "countries": ["coast"], "shore": 200, "reach": 60, "low": 0.8, "wall": { "model": "base:sea-wall", "length": 4, "out": 1.3 } } }
```

- **Numbered bends** (`bends`): a board on two posts on the outside of each hairpin of a climb, about 16 m before its
  apex, facing the riders coming up: the bend's number, counting down to the summit, and the height there (as the
  Alpe d'Huez's are). `climbs` lists each climb's bends, their apexes in the map's metres from the foot to the summit
  (the last is bend 1), so the numbers are the same from every route; a road that passes within 9 m of an apex gets
  its board. A climb may list the `routes` it's for (map.json's ids; all, if none), where a course needs its own.
  Or `"find": true`: the engine finds the hairpins on the map's roads (where the road turns back on itself
  within about 90 m), and numbers each run of three or more up a climb (each higher than the last, no more than
  1.2 km apart) down to its top.
- **Avalanche galleries** (`galleries`): a concrete roof over the road, the hill behind a wall on one side and columns
  open to the valley on the other, lit inside, in the `countries` named (`alpine`, `snow`…), wherever the road is cut
  into a steep slope: along a whole 160 m stretch, 35 m out the ground is 6 m or more above the road on one side and
  4 m or more below it on the other. Never on a bridge or in a tunnel, in a village, or near a junction.
  Each is built in one of Bikar's designs (`Content/Base/verges.json`), chosen by where it stands. `names` (up to 64, as a
  road's name: 1–48 characters; optional) are painted with the gallery's length over its portals, each in turn along a
  road, so give a long climb a couple of dozen; without them the portals have no boards.
- **Avenues** (`avenues`, up to 16): a row of trees beside the road, as a coast road's palms. At any spot the first that
  suits it is planted: `countries` outside the villages, `villages` the kinds of village it runs through (one of the two
  at least). `model` is the map's or Bikar's (`base:<name>`; its forms vary along the row), a tree with a far version; one
  stands `every` metres (8–500, default 20), `out` metres from the road's edge (1.5–30, default 3), on `sides`: `both`
  (the default), `alternate`, or `sea` (the side the sea is on; both where there's none near). `share` (0–1, default 1)
  is how much of the road has them, in stretches of 300 m; `above` how high above the sea they grow at most, as the
  world draws it; `shore` (10–320 m) how far from the sea; `least` and `most` (0.3–3) the sizes they come in. They keep
  off junctions, bridges, tunnels, water and the race's furniture, and stand only where there's room. Not in a city built
  from data, nor in grid or Mars country. `lean` (0–20 degrees, default 0) is the most one leans out from the road.
- **The view of the sea** (`sea`): on roads through the `countries` named, wherever the sea is within `shore` metres
  (10–300, default 200) on one side and the ground doesn't hide it, that side is kept open. For `reach` metres out (5–150,
  default 60) nothing dense that the ride plants stands higher than `low` metres above the road (0.3–5, default 0.8; a
  little more further out; `rows`, 0.3–5, the same for a vineyard's rows, `low` if left out), and roadside.json's scenes with no `side` of their own go on the hill's side; palms and the
  scenes whose side is `sea` stay. `wall`, optional, is a low wall along it: a `model` that is one length of it, `length`
  metres (1–20, default 4) down its own +z with +x to the sea and its base at the road's height, its middle `out` metres
  from the road's edge (0.8–6, default 1.3). The lengths meet end to end, and stop only at junctions, bridges,
  tunnels, villages' streets, and where the race has barriers, a crowd or an arch. Its foot should go well below 0, for the ground that falls away behind it.

### Portals

Where a route crosses into neon-grid (`grid`) or Mars (`mars`) country, or out of it, a portal stands across the road:
a ring of light with a shimmering sheet, and everyone riding through it changes there, the Neon Quarter's riders to a
light-cycle and a suit with glowing seams, Mars's to a pressure suit, cut cleanly at the portal's plane both ways. The
country is read along the road every 10 m, with stretches under 300 m merged into their neighbours, so a border that
wanders makes one portal. Where a tunnel carries the road within 2.5 km of the border, the portal stands inside it,
near the mouth that opens onto the changed country (clear of the race's own arches); otherwise at the border itself.
A map that brings skins has none: everyone stays in kit all the way round. They change what riders wear
and, to Mars and back, the sky, its light and its haze (over the 40 m round the portal), never the race. A map can also stand its own gates at the edges of its theme's zones (theme.json's `gate`: "Zones" above),
in its own colours: they flash as you ride through and the zone's look takes over, and nobody changes what they wear.

### The sea's colours

A map whose terrain shapes its own sea bed (shelves, sandbars, reefs and islets, as Velora's does) has its sea drawn
by depth: turquoise over the shelf, pale over the sandbars, dark over the reefs, deep blue offshore, and a line of
surf wherever it meets the land, worked out once per ride from the ground itself (not under a Mars sky).

## City maps: the landmark book, the building kit and the sign kit

A map built on a real city's data (a city lump: footprints, heights, trees, streets, stations; today Bikar's own London
and Richmond Park, `Content/Maps/london/` and `…/richmond/`) has three more files beside its models. The
engine raises the city and places its landmarks from them; nothing of the city is code.

### `landmarks.json`: what a landmark is and where it stands

```json
{ "landmarks": {
    "clock-tower": { "model": "clock-tower", "footprint": [[0, 0, 7.5, 7.5]] },
    "wheel":   { "model": "big-wheel", "turn": { "rotor": { "period": 420, "direction": -1 } }, "footprint": [[0, 40, 36, 58]],
                 "place": "facesRiver", "river": true, "footings": false },
    "palace":  { "model": "palace", "fitted": { "loop": ["palace--loop"] }, "footprint": [[-2, 23, 58, 65]] },
    "memorial": { "model": "memorial", "place": "faceAway", "from": "palace", "sight": false, "clearTrees": 85 },
    "station": { "model": "station", "place": "building", "building": "Market Street station",
                 "signs": [{ "style": "tube", "text": "Market Street", "at": [0, 5.9, -9], "yaw": 0, "size": [4.8, 4] }] },
    "screens": { "model": "screens", "table": "screens-lit", "footprint": [[0, 0, 0.5, 0.5]],
                 "board": { "textures": ["board-1.png", "board-2.png"], "frames": 2, "program": [0, "go", 1, 2, "standing", 3],
                            "dwell": 4, "here": "MARKET SQUARE", "centre": [-11, 16.5, -2] } },
    "deer": { "herd": "deer" } },
  "boats": ["tour-boat", "barge"],
  "avenue": { "from": "arch", "to": "palace", "start": 22, "end": 45 },
  "heights": { "cap": 30, "share": 0.12, "cluster": [95, 520], "skyscraper": [32, 150] },
  "placed": [{ "model": "river-bridge", "routes": ["loop"], "at": [1520.3, 840.2], "y": 0, "table": false }] }
```

- A **landmark** (by the kind the map's data names at a spot) is its `model` (the map's own, or `library:name`), the
  parts of it that `turn` (`period` seconds a turn, `phase`, `axis` `z` or `y`, `direction`, `facing`), and the ground
  it takes up (`footprint`: `[x, z, half x, half z]` in its own frame), which the city's own buildings, trees and
  street furniture keep off. `place` is how it finds its spot: `spot` (where the map puts it, nudged off the road),
  `faceRoad`, `faceAway` (from the landmark of kind `from`), `riverFront` (its `side` to the river, `gap` metres
  from the water), `facesRiver`, `ship` (afloat along the river; the boats keep 140 m off), `onRoad` (the road runs
  through it), or `building` (on the city data's building named `building`, its front to the road, its ground the
  footprint and `margin` round it, moved `shift` towards the road). `river: true` leaves it where the map puts it
  rather than pushing it clear of the road and the water; `footings: false` leaves out the walls down to the lowest
  ground under it; `sight: false` lets trees stand between it and the road; `clearTrees` keeps that many metres round
  it free of trees; `skyscraper` keeps the city's plain blocks low round it, and `cluster` lets them be tall round it
  (with `heights`).
- **Fitted to its ground:** `fitted` gives, for a route, a model per copy of the kind on it (in the order the map lists
  them), baked to the ground where it stands there (the ground under a landmark can differ by a few metres from one
  course to another, where the terrain follows each course's road). Elsewhere it's the plain `model`.
- **On the map's table** (the overview) a landmark is drawn with `table` if it has one.
- **Far off:** landmarks, placed bridges and set pieces are drawn in full within about 380 m of their edge (less at the
  lower graphics levels) and in their models' far versions (`<name>.far.obj`) beyond, and on the map's table; the river's
  `boats` always in theirs. A model without one is drawn in full at any distance.
- **Signs** it carries are drawn from the map's sign kit (below), at points in its own frame, turned `yaw` degrees,
  on the `routes` a sign lists (all, if none: a fitted landmark's can differ by route); a station whose name a
  landmark's sign carries gets no sign post of its own.
- **A video board** (`board`): its model's `screen` faces show the pictures in `textures` in turn, each texture
  holding `frames` pictures one above another (a 1024 px texture holds two 1024 × 512 pictures). `program` is the
  order, `dwell` seconds each: a picture by its number, or the ride's own panels: `go` (your name and your watts),
  `standing` (your place in a race, or the ride's clock), and, as you pass within 70 m of the board's `centre`,
  `here` ("you are here" and the board's `here` words). It runs while you're within `range` metres (900).
- A **herd** (`herd`: one of the base's herds, `Base/herds.json`) grazes round its spot instead of a model.
- `boats` are moored along the river in turn; `avenue` is the ceremonial road the race finishes along (from where
  the road passes the landmark `from` to `end` metres after the line, when the map has `to` too); `heights` caps the
  roadside's own blocks (`cap` metres plus `share` of the rest, `cluster` near a cluster tower, `skyscraper` near any).
- **Placed models** (`placed`) stand where the book says, on the `routes` it lists (all, if none): their origin at
  `at` (the map's metres) and `y` metres up, turned `yaw` degrees, with a `far` version for far off (its own
  `<name>.far.obj` without one), and not on the map's table with `"table": false`. A bridge is one: baked to the road over it and the water under it (its deck's
  lamps, `lamplight`, light the road at night). One a course rides over says where the crowd may stand on it,
  `"footway": [6, 8.1]`: from how far to how far out from the road's middle (metres, 5–50, the same either side),
  clear of its kerb and its parapet; without one, nobody stands on it. Bikar bakes its own (BikarTests/BridgeBake.swift); run it again when
  a course or the city's data changes. Any map's book can place models this way, with or without a city's data.
- **Set pieces** (`sites`, on any map, a city or not): a landmark of one of the book's kinds standing at a fixed place
  of the map, drawn from the kind's model with its parts turning as the kind says (a lighthouse's `beam`, in the
  `light` material, turns about `axis` `y`):
  `{ "kind": "lighthouse", "at": [6520, 1385], "y": 35.2, "yaw": -96.5, "height": 55 }`. Its origin is at `at` (the
  map's metres) and `y` metres up, or, with no `y`, `lift` metres above the ground under `at` (a negative `lift` sinks
  it in); turned `yaw` degrees clockwise; `height` metres tall (for the map's badges and the cameras); on the `routes`
  it lists (all, if none). A model whose things each stand on their own ground (a base's domes and tanks) gives each a
  `stand` part (Named parts, above). `paths` are lines of points in its own frame that things travel along, by name
  (a cable car's ropes: `"paths": { "up": [[0, 7.5, 3.8], …], "down": […] }`). A set piece standing on the ground
  keeps to it.

### `city-kit.json`: the building kit

```json
{ "styles": [ { "name": "stucco", "colors": ["#f1ece2"] },
              { "name": "brick", "colors": ["#a8604a", "#b8926a", "#b8926a"] },
              { "name": "glass", "colors": ["#8fb0c8"], "roof": "#4a5058" },
              { "name": "church-stone", "colors": ["#c6bfb0"], "windows": false } ],
  "colours": { "roof": "#5a5c62", "slate": "#4d555f", "house.slate": "#4a525c", "street": "#44464c" },
  "numbers": { "shade.from": 0.92, "shade.steps": 17, "shade.per": 100, "windows.bay": 2.2, "windows.storey": 3 },
  "parts": { "house-stack": "house-stack", "dormer": "dormer", "mast": "mast", "flag": "flag", "phone-box": "phone-box" },
  "trees": [ { "model": "broadleaf-tree" }, { "model": "pine", "tint": [0.9, 0.95, 0.9] } ],
  "traffic": { "bus": "double-decker", "cab": "taxi" },
  "bridges": [ { "name": "Market", "half": 9 } ],
  "palettes": { "fascia.other": [["#1f3a5f", "#ffffff"]], "fascia.chains": [["corner shop", "#2e5e4e", "#ffffff"]] } }
```

The city's generator raises every building from its footprint and dresses the streets; the kit says what they look like:

- `styles`: the city data's building styles, by number in this order: each a list of wall colours (a building takes one
  by its hash; a colour listed twice comes up twice as often), whether its walls carry the window texture (`windows`),
  its own `roof` (a flat roof) and `slate` (a hipped one) where they differ from the kit's, and `parades`: its terraces'
  shops are built out over the old front gardens as a shop parade, a single storey to the back of the pavement (a
  Victorian high street's; default false), and `period`: its plain blocks of a terrace's height and depth are period
  terraces and mansion blocks, drawn as one with gardens round them (default false). Three more name one of the kit's
  `facades`: `facade`, what its plain blocks' storeys are drawn in (without it, the world's sash windows); `ground`, up
  to four for its plain blocks' ground floors along the streets: the last away from any shops; where there are shops
  round about, one of the others, each block its own, and always the first on a block with a named shop on it, so give
  that one a `sign` (without `ground`, the windows run down to the pavement); `front`, its houses' ground floors on the street's
  side (without it, windows like the rest); and `house`, its houses' and period blocks' storeys (without it, the world's
  sash windows). `battlements` (1–20) makes its blocks a castle's: the part `merlon` every so many metres along the tops
  of their walls. `fronts` names the kit's `fronts` its long walls along the streets are divided into.
- `fronts` (up to 32, by name): a long wall along the road you ride is drawn as the houses it's made of, a line every
  dozen metres or so and a front between each two, chosen by the building's own hash (so the same on every phone).
  ```json
  "fronts": { "brick-bays": { "facade": "windows-brick", "storey": 3.3, "accent": "#f6ecd6",
      "first": ["tall"], "middle": ["sash", "paired"], "top": ["small"], "oriels": 3,
      "parts": { "course": "front.course", "sill": "front.sill", "cornice": "front.cornice", "crown": "front.gable" },
      "crown-width": 6 } }
  ```
  `facade` is its storeys' (its style's without one) and `storey` how high they are (2–6 m). `first`, `middle` and `top`
  are the kinds of window (its facade's `kinds`) on its first storey over the ground floor, those between and its top
  one: each front takes one of each list. `between` and `every` (2–20) make every so many bays, never an end one, a stack
  of another kind up to its top storey (`"between": ["balcony"], "every": 3`). `colors` (up to 16; its style's without any) are its walls', `accent` its
  dressings'. `parts` are the kit's parts that stand out from it: `course` over the ground floor, `pier` down its party
  walls, `sill` and `hood` at its windows, `balcony` across its first storey, `cornice` along its top, `crown` on the
  roof's edge (a parapet, a gable, a mansard; as wide as the front, or `crown-width` metres at most each, on a building
  at least `crown-depth` deep) with a `dormer` to each bay, `stack` on the party walls and `top` on the roof behind.
  `oriels` puts a canted bay window up its storeys every so many bays, its panes the facade's kind `wide`, between the
  parts `foot` and `cap`. Model each part facing north with the wall at z 0 and a metre wide (it's stretched to its
  front, window or bay), a `pier` a metre high too, `foot` and `cap` a metre deep; `paint` is the wall's colour,
  `accent` the dressings', `paint-top` the slates'. Keep them to a dozen or two triangles. A kit with fronts gives their
  `numbers`: `front.least`, the shortest wall that's divided; `front.width`, a front's usual width; `front.reach` and
  `front.near`, how far from the road walls are divided and have parts; `front.block`, the share of buildings that are
  one block of two kinds of bay in one colour (0–1); `front.oriel.out`, how far a bay window stands out,
  `front.oriel.cant`, the share of its width each canted side takes, and `front.oriel.light`, the share of its picture
  each side shows. The parts aren't drawn on the Smooth graphics level. A made-up town's blocks (its style `town`) wear a
  front each, whole: along the road they have its `course`, `cornice`, `crown`, a `balcony` at each storey of its
  `between` stacks, and its `top` standing on the roof behind the edge (a water tank, a stair's head, letters on a
  frame). `town.drop` in `numbers` makes the town's blocks that many metres lower near a working quay, within
  `town.drop.reach` metres of its middle.
- `facades` (up to 20, by name): how one bay of one storey looks: a curtain wall, a ribbon window, a shop front, a door
  beside a window.
  ```json
  "facades": { "curtain": { "bay": 1.5, "storey": 3.8, "cells": 16, "pixels": 512, "wall": ["#8d9296"],
      "parts": [ { "at": [0, 0, 1, 0.18], "colors": ["#8b949a", "#929ba0"] },
                 { "at": [0.05, 0.18, 0.95, 1], "colors": ["#b4c2ca", "#a7b6bf"], "foot": "#82929c", "glass": true } ],
      "reflect": 0.3, "lights": ["#ffe9b0"], "lit": 0.3 } }
  ```
  `bay` and `storey` are its size in metres (0.5–20, 1.5–12): a wall takes a whole number of bays. The engine draws a
  sheet of `cells` × `cells` bays (2, 4, 8 or 16; default 16), `pixels` a side (128–1,024; default 512, 1.8 MB on the
  GPU; 1,024 is 7 MB), each bay with its own of the colours. `wall` is what's round the parts (1–16 colours), in blocks
  if `courses` says how many across a bay and up a storey. `parts` (up to 64) are drawn in order, each `at` left, top,
  right and bottom in shares of the bay, in one of its `colors`, running down to `foot` if it has one, with `bars`
  (`[upright, level]`) across it in the colour `bar`. A `glass` part (up to 6 on a row) takes the sky, `reflect` of it seen square
  on, and a share `lit` of the bays (0–1) light theirs at night in one of `lights`. The sheet is times the building's
  colour, so draw it pale, or `"own": true` keeps its own. A part can be `own` too: glass, white frames and painted doors
  keep their colours on a red brick wall. A part that's `inside` is behind the glass before it (goods, curtains, people):
  the glass's bars are drawn over it, and a lit room shows it at night. `grid` (`[across, up]`, 96 in all at most) makes
  a part many things, each in a colour of its own, `gap` of each one's share left clear and up to `uneven` of its
  height shorter than the next (both 0–0.95): a shelf of goods, a row of lamps. `round` makes them ellipses. `share`
  (0–1) is how many of the bays have it, and parts with the same `key` (0–999) come and go together. `fine` (256, 512 or
  1,024) is the day sheet's side on Spectacular and Ultra, and `depth` (metres, 0–1, default 0.12) how far the glass stands
  back in the wall, for the sun's shade across it there. `day` (0–1, default 0) is how much of the lit bays' light shows
  by day too: a shop's lamps at noon. A facade named `shop-window` is what's drawn behind the glass of
  the data's shops and the parades'. `door` (0–1 across the bay) is where a front garden has its gate.
  `sign` (`[top, bottom]`, shares of the storey from its top) says where a shop front's painted board is: a named shop's
  own sign covers it, however tall the ground floor is drawn.
  `picture` draws the bays from one of the map's textures instead (`cells` × `cells` of them, as you'd see them from the
  street, brought down to `pixels` where `fine` isn't drawn), and `night` from another, the same bays lit, black
  where nothing is; the `parts` then only say where the glass is. `greys` (true) says the picture's greys are the wall, in
  the building's colour, and whatever has a colour in it is in its own (needs a `picture`). `shops`, one for each bay in rows from the top left,
  says what each has: `door` (0–1 across the bay from the left), `awning` (its two colours), `outside`, the
  part that stands by its window, and its `trade` and `neon` (`zones`, below). A sheet of up to 4 × 4 bays is walked through along a block, so all of them come up
  before one repeats. `kinds` says which of a `picture`'s rows have which kind of window, the usual kind first:
  `[{ "name": "sash", "rows": [0, 1], "at": [0.28, 0.19, 0.72, 0.76] }]`, `rows` the first and last (or the one) and `at`
  the box round its windows in the bay. Walls then take a kind at a time, each storey from another bay along the row. A
  part of such a sheet gives the `rows` it's on, and `arch` (0–1) the share of its height that's a round head. London's
  two, eight kinds and eight rooms of each, are drawn by `Content/tools/streets/windows.py`. Velora's and London's sixteen shops are drawn by `Content/tools/streets/shopfronts.py`.
- `zones` (up to 16, optional): the shop fronts of one kind of place. Without them a style's are its `ground`'s, by chance.
  ```json
  "zones": [ { "name": "nightlife", "ground": "shopfront-night", "trades": ["club", "bar", "restaurant"], "share": 1, "people": 0.9 },
             { "name": "arches", "ground": "shopfront-late", "trades": ["garage", "tyres"], "rails": 16 },
             { "name": "evening", "ground": "shopfront-late", "trades": ["pub", "restaurant"], "near": ["pub", "bar"], "nearShare": 0.45 } ]
  ```
  `ground` is a pictured facade whose `shops` give their `trade` (and `neon`, 0–7, the row of the neon sign one lights
  over its front); those of the zone's `trades` open there. On a made-up town's blocks the zone is the one of that `name`
  where they stand (villages.json's `zones`): `share` of its blocks have shops (0–1, default 1), its pavements have
  `people` (0–1), and the shops run in order along the map's own road. In a real city, only the fronts the data has no
  name for are filled: the first zone they suit, by `rails` (within so many metres of a railway up on its arches) and
  `near` (where shops of these kinds, `shop`, `pub`, `cafe`, `restaurant`, `bar`, `takeaway`, `bank` or `chemist`, are at
  least `nearShare` of the data's round about); one with neither suits anywhere. The palette `shop.window` gives each
  kind of the data's shops the trades its window (the facade `shop-window`) may be.
- `colours` and `numbers`: the generator's colours and measures by name: `roof`, `slate`; `shade.from`, `shade.steps`,
  `shade.per` (each building a shade lighter or darker by its hash); `windows.bay` and `windows.storey` (the window
  texture's spacing on a plain block); `cornice.above` and `cornice.shade`; `mast.above` (blocks this tall carry the
  `mast` part); a house's `house.*` (its slate, back roof, soffit, `house.depth` of its main range, `house.stacks`
  between its stacks); a church's `church.*`; a front garden's `garden.*`; a terrace's `terrace.*` (its dressing,
  `terrace.stucco`, the style that's rendered, `terrace.grand` and `terrace.mansard`, the heights from which it's grand
  and gets a mansard, its bay and storeys, `terrace.stacks` between its stacks); a shop parade's measures `parade.*` (a
  kit with `parades` gives all nine: `parade.height`, a unit's; `parade.pavement`; `parade.depth.min` and `.max`, how
  far a unit comes forward; `parade.unit`, a plain unit's width; `parade.join`, the widest gap one run spans;
  `parade.run`, how far it carries on past its end shops; `parade.terrace.low` and `.high`, the terraces' heights that
  get one) and its fronts' `shop.*` (`shop.paints` paint colours `shop.paint.0`…); which blocks are period ones,
  `period.*` (a kit with `period` gives all four: `period.low` and `.high`, the heights; `period.depth`, the footprint's
  area over its length at most; `period.length`, its length at least; and `period.carries`: one with a part this much taller on its roof is a podium, not a terrace); the streets' `street.*` (`street.verge` the worn edge of a road through open
  parkland, which has no `street.kerb`); the railway's `rail.*` and its stations' `platform.*`; walled grounds'
  `grounds.*`; the river walls' `river.*`; the lake islands' `island.*`; the street furniture's `detail.*`;
  `bridge.half`; `fascia.glow`, how brightly the shops' names are lit at night (0.22); the widest footprint one hipped roof goes over and how high it climbs, `hip.max` (half its width) and
  `hip.rise`, and the ridges over a low, wider one, `ridge.bay` and `ridge.rise`; how many greys the flat roofs come in,
  `roofs` (the colours `roof.0`, `roof.1`…, each building one of them, unless its style has a `roof`); the plant on big
  flat ones, `plant.*` (`plant.area`, the least roof in m², and `plant.least`, the least height, that has any;
  `plant.reach`, from the road you ride; `plant.edge`, how far in from the roof's edges it stands; `plant.length` and
  `plant.width`, shares of the roof's half length and width, and `plant.height`, the plant room's; `plant.unit`, a small
  unit's size); which blocks and walls get a ground
  floor, `ground.*` (`ground.least`, a block's height; `ground.reach`, from the road you ride; `ground.road` and
  `ground.street`, how near that road or a street a wall stands; a low block with a tower on it counts as tall; `ground.shops` shops within `ground.near` make a
  shopping street, and `ground.some` is the share of a divided wall's fronts with a shop where there are fewer); `trees.near`, how near the road a tree is drawn in full; and the parked cars' `parked.*` (`share` of
  the bays filled, 0–1; `slot`, a bay's length; `street`, the least half width of a street with any; `reach`, from the
  road you ride; `most`, to a 175 m square). Bikar's London kit has every one (`Content/Maps/london/city-kit.json`).
- **A made-up town** (a map with no city data, where a `city` region's blocks are the roadside's own) wears a kit too, if
  it has a style named `town`: its blocks keep their colours (villages.json's `town`), with that style's `ground` on
  their fronts, the first its shop front (on a share `town.shops` of them, and all in a harbour's heart, `town.heart` of
  its reach) and the last its lobby. Blocks `town.tower` metres tall or more take one of the styles whose names start
  with `tower`, colours and facade, in one of three shapes (a slab, a tower set in `town.podium` metres on a podium, a
  top set in `town.step`), a share `town.mast` with a mast. `town.signs` of the shop fronts have a lit sign
  (`town.sign.width` metres wide at most, on the fascia from `town.fascia.top` to `town.fascia.foot` of the shop front
  from its top, on a board of colour `town.sign`; at night it lights the wall and the
  pavement, `town.sign.glow` strong, in the colour the palette `town.sign.light` lists for its sign, or without one not at all); `town.parapet` and `town.roof` are a setback's colours. Along its
  pavements stand the kit's `trees` (`town.tree` times their own size), the parts `town.bench` and `town.planter`,
  and `traffic`'s `car` (and any `car-<word>` beside it, one drawn for each place) at a share `town.cars` of the places for one, painted from the palette `traffic.car`; `town.scooters` of the
  places left have one to three of the part `town.scooter`. Its shop fronts' awnings are the part `shop.awning` (modelled
  over a bay 5.5 m wide and 4.2 m high, `shop.awning.reach` metres out, in the tints `paint` and `accent`), and
  `town.people` (0–1) is how often, every 9 m of pavement, two people stand on it, talking, side by side or at a window. Where a
  harbour's water is 44 to 130 m from the road, a quay runs along it in `quay.wall`, `quay.cap` and `quay.paving`, its
  boats' hulls from the palette `quay.hulls`. Velora's is `Content/Maps/velora/city-kit.json`.
- `parts`: the models the generator places again and again: `house-stack` (a house's chimney stack and pot, its
  `paint` in the walls' colour), `stack`, `stack-cap` and `chimney-pot` (a terrace's, the stack and cap sized to each:
  a metre each way), `dormer` and `pavilion-dormer` (`paint` the walls' dressing, `paint-top` the slate), `mast`, `flag`
  and `flag-small` (flying with the wind, so placed unturned), `phone-box`, `statue`, `memorial`, `bust` and `sculpture` (the
  city data's statues, facing the road; `<part>.2` another taken in turn), `merlon` (a castle style's battlements, its outer face to the front,
  its `paint` the walls'), `roof-plant` (a plant room on a flat roof, a
  metre each way, its `paint` near the roof's grey; without it, no roof has any), `island.cottage` (a cottage on a lake
  island; with `island.cottage.<word>` beside it, an island takes the one whose size, the numbers `<part>.x` and
  `<part>.z`, is nearest its small buildings'), and the island's trees and reeds by the base's names.
- `trees`: the city data's tree kinds, by number: which of the base's trees, a tint for its leaves, and `sizes`, the
  trees that stand for it from a height up (`[{ "from": 9, "model": "broadleaf-mid" }, { "from": 16, "model":
  "plane-tree" }]`, metres, lowest first, up to 8), so a tall tree is a tall model and not a small one stretched.
- `traffic`: the bus and the cab parked at the kerb (`traffic.bus.width`, `height`, `length` in `numbers` say how much
  room each takes), and the `car` parked in the side streets, its `paint` one of the palette `traffic.car`'s colours.
- `bridges`: the city data's bridges by part of their name and how far their decks reach either side (the river walls
  give way to them).
- `palettes`: lists to pick from: the fascias' colours by trade (`fascia.1` pubs… `fascia.other`), a chain's own
  (`fascia.chains`: its name in lower case, its fill, its lettering), the light fascias that get a dark awning
  (`fascia.light`), a bus shelter's posters (`detail.stop.posters`), the parked cars' paints (`traffic.car`),
  what the walls are built of (`build`: `["grounds.wall", "brick"]`, a colour's name and a building
  material, as materials.json's `build` names them: the garden and park walls, the mapped street walls `detail.wall`,
  `detail.wall.retaining` and `detail.wall.coping`, a viaduct's `rail.brick`, `rail.pier`, `rail.coping`, `rail.arch.infill` and `rail.arch.shutter`, and
  `facade.<name>`, the plain wall under and beside that facade's storeys), and what's
  in a railway viaduct's arches (`rail.arches`: `["shutter", "#4c5f58"]`, each arch near the road taking one by where
  it stands: `shutter`, a roller shutter of that colour under a fanlight; `brick`, walled up with a door of that colour
  and a window; `glazed`, a glass front in a frame of it; `open`, the dark behind).

The names over the shop fronts are the city data's (`<city>-detail.json`), and like everything else in a map they keep to
the rules for content: a chain or a brand gets a made-up name and colours of its own, never a real one's. Bikar's
London does this when its data is written (`Content/tools/london/shop_names.py`: every chain and brand on its streets has an
invented name, Freewheel Express, Saddlebag Sandwiches, Kestrel Bank…, and the kit's `fascia.chains` gives 36 of them
their colours); local shops, pubs and cafés keep their own names, as the streets do.

### `signs.json`: the sign kit

```json
{ "post": { "color": "#3a3c42", "width": 0.12, "foot": [0.5, 0.16] },
  "signs": { "tube": { "plate": "sign-tube.png", "size": [512, 428], "post": 3.2, "above": 0.75, "board": [1.5, 1.25],
                       "text": { "x": 40, "y": 213, "width": 432, "fit": 412, "font": 64, "least": 24, "step": 4,
                                 "color": "#f2ead3", "align": "center", "upper": true, "nudge": -1, "pad": 4 } } } }
```

A station in the city data puts up a sign of its kind's style (`tube`, `rail`) with its name on a post. The `plate` is
the sign without its name, a texture in `textures/` (the picture `size` pixels from its top left); the name is written
on it centred on `y`, from `x` across `width` (`align` `left`, `center` or `right`), in a bold face of `font` pixels,
`step` smaller until it's narrower than `fit` (no smaller than `least`), in `color`, in capitals with `upper`; `nudge`
moves it down (up, negative), `pad` gives it room below. On its post, `post` metres high, the sign's middle is `above`
that and the sign `board` metres across and high.

A plate is the map's own, never a transport operator's mark, colours or lettering. Bikar's London draws its two with a
plain-Python script beside them (`Content/Maps/london/tools/make_signs.py`, nothing to install): the underground's a
bottle-green enamel plate with a cream rule, a train's front in a tunnel's arch above the name and a length of track
below it; the railway's a cream plate edged in green with the train on its track in a green tile beside the name.

The kit can also say how the ride shows the street you're on (on maps whose routes name their streets): `street` is
its plate's colours and corners, and `areas` the area each street is in, written after the name in `area`'s colour.

```json
{ "street": { "plate": "#f7f5ef", "edge": "#151517", "ink": "#151517", "area": "#c8102e", "corners": "notched" },
  "areas": { "Tooley Street": "SE1", "Cannon Street": "EC4" } }
```

`corners` is `notched` (a nameplate's ends, cut in), `round` or `square`; an area is 1–8 capitals, digits or spaces. A
map without `street` shows the street on a plain white plate. Bikar's London is its nameplate with each street's postcode
district in red (`Content/tools/london/postcodes.py` reads them from the addresses beside each street where its courses ride).

## `viewpoints.json`: the roadside's viewpoints and picnic spots

```json
{ "viewpoints": { "coast": { "model": "viewpoint", "names": ["The Point", "Old Harbour"] },
                  "alpine": { "model": "viewpoint", "names": ["High Col", "Upper Valley"] } },
  "picnics": { "forest": { "model": "picnic-spot", "names": ["Lake Trail", "The Mill"] } } }
```

Now and then along a coast road, through a forest and in the mountains, the roadside sets down a viewpoint: a bench
looking out, with a fingerpost beside it; and in a forest, a picnic table by a fire ring with a trail's fingerpost. A
map says, for each country (`coast`, `forest`, `alpine`… as `map.json`'s biomes), which model stands there (its own, or
`library:name`) and the two places the fingerpost's arms name: the first on the arm to the right as you face the
model's front, the second on the left (1–48 characters each, as a road's name). The arms' words are written when the
ride draws them. Modelled facing north, its origin on the ground; a picnic spot's fire ring and post are `stand` parts
on their own ground. A map without the file, or without a country in it, has no viewpoints or picnic spots there
(Bikar's Velora: `Content/Maps/velora/viewpoints.json`).

## `skins/<name>.json`: rider kits

```json
{ "name": "Ash Legion", "pattern": "flames", "color": "#7a0c0c", "accent": "#ffb000", "helmet": "#1a1a1a",
  "shorts": "#111111", "socks": "#7a0c0c", "shoes": "#111111", "bike": "#2a2a2a", "skin": "#c88a6a",
  "jerseyTexture": "legion-jersey.png" }
```

`name` (2–40 characters, the map-name rules) and `color` are required, the other colours optional.
`pattern`: any jersey design in Bikar's kit, by its id (`solid`, `stripes`, `chevrons`, `checker`, `flames`,
`lightning`, `cadence-cola`, `night-ride`… every id in `Bikar/Resources/Kit/jerseys/jerseys.json`, below), tinted with
the skin's `color` and `accent`. `jerseyTexture` (optional) replaces the pattern with a picture of the map's own: a 512 px
texture in `textures/`, the jersey's **art** (below); `jerseyTint` (optional) is another, its **tint**, colouring the
cloth under the art in the skin's `color` and `accent`. Without a tint the cloth is `color`. Both are drawn with hard
pixels under `pixelArt`. Riders keep Bikar's own rider model, so they still pedal, sprint and tuck. `cast.json` names a
skin by its file name (`ash-legion` for `skins/ash-legion.json`).

**A map that brings skins dresses everyone in kit all the way round:** a country's own dressing (the pressure suit on
Mars, the Neon Quarter's light-cycle and suit) is off on it, and its roadside crowd is Bikar's people in its skins'
colours rather than the country's own (Mars's spacesuits), unless it has a crowd of its own (`crowds.json`, below). The
bots ride in their skins; you ride in your own kit, unless theme.json says `"youWear": "<skin>"`: then you ride in that
skin on this map, and everyone else who isn't in the cast (friends in a private race, bots that join it, your ghost, a
group ride's leader, Bikar's own riders on a map without a cast) in another of its skins, chosen by who they are, so it's
the same one every time: make a few that are easy to tell apart. It's only how each phone draws them: nothing is sent, and
their name tags keep their own colours. A rider who'd rather see everyone's own kit turns off **Ride in the map's kit** in
Settings (the cast keep their skins). The podium after a race is dressed the same way.

### Armour: models worn on the rider

A skin can put models from the map's `models/` on Bikar's rider, `attach` by the part of the body they go on:

```json
{ "name": "Plate Iron", "color": "#3a3e44", "accent": "#e0b020", "helmet": "#2a2c30",
  "attach": { "helmet": "trooper-helmet", "torso": "trooper-chest", "shoulder-left": "pauldron-l",
              "shoulder-right": "pauldron-r", "forearm-left": "bracer-l", "forearm-right": "bracer-r",
              "shin-left": "greave-l", "shin-right": "greave-r" } }
```

- **Parts:** `helmet`, `torso`, `shoulder-left`, `shoulder-right`, `forearm-left` and `forearm-right` are fixed to the
  body (its hands on the hoods); `thigh-left`, `thigh-right`, `shin-left` and `shin-right` follow the pedalling legs. Each
  part once.
- **In a sprint** the rider gets out of the saddle and down on the drops, and the armour goes with the body under it: model it
  on the hoods, as below, and Bikar works out the rest. The `torso` bends at the waist and leans forward, a `shoulder` turns with
  the upper arm, and a `forearm` with the forearm, its corners past the wrist with the hand. A part that reaches over a joint (a
  pauldron over the chest) turns as one with its own bone, so leave a little room there. A rider on the map's own bike (`gear`'s
  `bike`, below), whose bars may be any shape, stays as modelled.
- **Model each on Bikar's own rider,** `base:rider` (`Content/Base/models/riders/rider.obj`): the body's parts in the
  rider's own frame, exactly where its `body` part sits (metres; forward −z, up +y, its origin on the road between the
  wheels): the head's centre at (0, 1.505, −0.425), tipped 0.22 rad chin-down, the shoulder joints at (±0.178, 1.352,
  −0.262), the hands on the hoods about (±0.22, 0.90, −0.62), the hips at (±0.088, 1.10, 0.245); left is −x. The legs'
  in their bones' own frames, as `base:rider`'s `thigh-left`, `thigh-right`, `shin-left` and `shin-right` are: a thigh's
  origin at the hip, a shin's at the knee, +y down the bone (0.45 m to the knee, 0.44 m to the ankle), +z to the back
  of the leg (the calf), x across (the same way for both legs, not mirrored: model each on its own part). The rider's
  own helmet stays on under a `helmet`, so make one that encloses it: always the road one (`helmet-road`), though riders
  without armour on their heads wear one of four shapes (`helmet-road`, `-aero`, `-climb`, `-round`), each rider their own.
- **The helmet turns.** Close to, a `helmet` turns with the head about the neck, (0, 1.41, −0.37), as the rider levels it in
  a bend (not on Smooth): keep its lower edge clear of the collar.
- **Colours:** its tint materials take the skin's: `kit` its `color`, `accent` its `accent`, `paint` its `helmet` (or
  its `color`), `skin` its `skin`, `shorts` its `shorts` and `socks` its `socks` (Bikar's kit's own where the skin gives
  none). Other materials keep their own colours; one with `glow` glows (a visor's slit). Armour takes no textures:
  vertex colours and materials' colours.
- **Detail:** in full within 15 m of the camera, its `.far.obj` from 15 to 60 m and its `.distant.obj` beyond (nothing,
  without one): so a field of riders stays light. (On Moderate from 9 and 40 m, on Basic from 5 and 25 m.) A skin's armour is at most 2,500 triangles together in full, 500 in its
  far versions and 250 in its distant ones (`bikar map check` adds them up).
- **Standing in for the rider:** `"hides": "rider"` leaves out Bikar's own rider wherever the armour covers it, so
  nothing pokes through and the armour needn't enclose it: its body (head, torso, arms and hands) where the skin wears
  all six of `helmet`, `torso`, the shoulders and the forearms, and each thigh or shin under its own part. Only what the
  armour showing at that distance covers goes (a part without a far or distant version leaves Bikar's under it from 15 m
  or 60 m), and the shoes and bike stay (unless `gear` replaces them), so no rider is ever left without a body. `bikar map check` says what of
  Bikar's rider still shows, close to and at each distance.
- **Its own bike:** under armour that stands in for the whole body, `gear` draws the map's models in place of Bikar's
  bike and shoes, any of them:
  ```json
  "hides": "rider", "gear": { "bike": "block-bike", "wheel": "block-wheel", "crank": "block-crank", "shoe": "block-shoe" }
  ```
  - `bike` is the frame, fork, saddle and bars, in the rider's own frame (the wheels' middles 0.34 m up, at z 0.50 and
    −0.52). `wheel` is drawn on both axles and turns about its own origin, x its axle (0.34 m to the road). `crank` turns
    about its origin at the bottom bracket, (0, 0.29, 0.06), its right arm up, 0.17 m to the pedals. `shoe` is drawn on
    both pedals, its origin at the pedal, its toe to −z.
  - Its tints are the armour's, but `paint` is the skin's `bike`. The bike and the riding are the same: only looks.
  - `.far.obj` and `.distant.obj` as armour's; at a distance a piece has no version for, Bikar's is drawn. At most 2,000
    triangles together in full, 400 far and 160 distant, both wheels and both shoes counted.
  - A Bikar without `gear` (0.9.10 and before) warns that it doesn't know the field and draws its own bike.

## `crowds.json`: the map's own crowd

```json
{ "crowds": { "mars": { "models": ["cinderhulk", "sootling"], "flags": 0.1,
                        "vary": { "scale": [0.9, 1.15], "tint": { "skin": ["#5a1a10", "#3a0c08"] } } },
              "all": { "models": ["base:man", "base:woman"] } } }
```

By country (a biome, as `world.regions` names them: `mars`, `desert`…, or `all` for every country the map has), the
models the crowd is made of (the map's own, or Bikar's, `base:<name>`), how each copy varies (props.json's `vary`) and
the share of those with an arm up who hold a flag (0–1). The crowd stands where the ride puts its own spectators (the
climbs, the sprints, the start and the finish), never in anything solid (the map's placements and set pieces, an
avalanche gallery, a span: props.json, above); this changes who they are. The crowd's shader moves each one in its
own time: they shift their weight from foot to foot and turn their head, and their shoulders a little, to follow the
riders as they pass. They come alone, in twos and in small families (a child always with someone), turned to each other
and up the road, and where there's a barrier the front row stands at it. Many watch, their arms loose, folded, on their
hips or in their pockets, or leaning on the barrier; a third have their hands together and clap as the riders come, palm to palm (the engine measures each model's arms and hands so that they meet), and one in ten points the riders out with the arm on the side they come from (nobody does on the Smooth graphics level); one in twenty waves an arm, its forearm swinging at the elbow, and one in fifty cheers
with both arms up and a bounce (two in five of those jumping too), as the riders come near; and of those with an arm
up, the `flags` share hold up a flag instead. Give it `arm-left` and `arm-right` parts (`o arm-left`, `# pivot` at the
shoulder), the arms hanging straight down at its sides; `forearm-left` and `forearm-right` (`# pivot` at the elbow,
straight under the shoulder) bend its elbows (without them it only watches, waves or cheers, its arms straight); and
`head` (`# pivot` at the top of the neck) turns its head (without one, all of it above the shoulders turns). A model of two
people, a child on someone's shoulders, gives the `head` and arms to the child, and the head of whoever's carrying them is a
part named `bearer`, which goes with their body and wears a face too. Its
origin at its feet, facing −z (the road), and all of it within a metre either side of its origin and two metres up (a
bigger one stands more simply: arms down, waving or cheering, its arms turned up about their shoulders and pumped).
Its normals (`vn`) shade it smooth; without them they're worked out, smooth. A face in the material `skin-face` (a
tint in the skin's colour), with its `vt` in the top-left quarter of Bikar's `base:faces.png` as Bikar's people's are
(`Tools/textures/make_faces.py` has the layout), wears one of its four faces as the crowd does, smiling or shouting.
The front row is the full models; the rows behind are their `.mid.obj` (or the full ones). Glowing materials are kept,
drawn as bright as they glow (lit with the rest). Keep each under about 700 triangles.

A country's crowd can gather round the map's set pieces instead of lining every climb (`gather`), as people would round
a base in country nobody lives in (Velora's Mars, `Content/Maps/velora/crowds.json`):

```json
"mars": { "models": ["base:spectator-mars-1"],
          "gather": { "at": ["marsbase"], "within": 600, "watch": 220, "turnout": 0.35, "parked": ["mars-buggy"], "groups": 2,
                      "tints": [{ "paint": "#d8d4cc", "accent": "#2a2c32" }, { "paint": "#c8322e", "accent": "#3a3c42" }] } }
```

- `at`: the kinds of set piece it gathers round (landmarks.json's `sites`, 1–8 kinds).
- `within` (50–5,000 m, default 600): in this country the race's crowds (the start's, the finish's, the climbs') stand only
  this close to one of them.
- `watch` (0 to `within`, default a third of it): wherever a ridden road passes this close to one, a crowd stands along it
  to watch, whatever's raced there.
- `turnout` (0–1, default 1): the share of a full crowd that comes out within reach (the race's crowds and the watchers;
  a base's few hundred people make a thin crowd).
- On Mars, what the ride builds there by itself keeps near the base too: its solar farms, dishes and habitats stand within
  1 km of a set piece `at` names (and one lone habitat 600 m into the lap), and its marker lights, every 20 m within 500 m,
  are every 60 m beyond. Without a `gather` for Mars they come round all the way.
- Out of reach, each climb's crowd is `groups` small groups at its top (0–4, default 2: one just over the top on the left,
  one back down the climb on the right), each beside one of the vehicles they came in, `parked` (the map's models or
  Bikar's, `base:<name>`), parked out beyond them with its nose swung away from the road. `tints` colours them, one set
  of tint materials' colours (`paint`, `accent`…: "Colours the game sets") for each in turn (up to 16 sets; without
  them, the model's own colours). Model it as any vehicle, its front to the north (−z) and its wheels on the ground at
  y 0.

Without a crowd of its own, a map's crowd is Bikar's people: men and women, and one in ten a child (`base:man`,
`base:woman`, `base:child`), each in a top, trousers or shorts, a complexion and hair from `Base/outfits.json` and a
face drawn over their skin (`Base/textures/faces.png`), and in its skins' colours if it has skins. They come out in what the weather calls for (`outfits.json`'s `crowd`:
caps, sun hats and summer dresses on a fair day, jackets at night and in the mountains, coats and woolly hats in the
snow, raincoats and umbrellas in the rain), and a few film on their phones. On Bikar's own island a good part of a fair-weather
crowd is in the eighties' clothes (`"retro"`: windbreakers, shell suits, bold stripes, headbands, visors, leg warmers, big hair), and
one or two have a cassette player on their shoulder; anywhere else a few wear them (`outfits.json`'s
`eighties`), and nobody in a map's skins' colours does. Anywhere, a few hold up a painted sign or have a child on their shoulders, and where there's no barrier some have brought a
folding chair and a cooler. `base:spectator`, a plain figure, placed by props.json or a scene, is
drawn as one of those people too (chosen by where it stands, in the placement's `clothes` and `clothes-legs`).

## Jerseys: the art and the tint

Every jersey in Bikar is the same two pictures, whether it's a design in Bikar's kit or a map's skin: the kit's live in
`Bikar/Resources/Kit/jerseys/` (each named in `jerseys.json`), a map's in its `textures/` (named by its skin). Both are
square PNGs, 512 px, wrapped round the rider's jersey:

- **The tint** (`<id>-tint.png`; a skin's `jerseyTint`) is the cloth, in three inks: its **red** channel is the rider's
  jersey colour, its **green** their trim colour, its **blue** white, and what's left of 255 is black. They mix:
  `(255, 0, 0)` is the jersey colour, `(0, 255, 0)` the trim, `(0, 0, 255)` white, `(0, 0, 0)` black, `(150, 0, 0)` a
  darker shade of the jersey colour, `(128, 127, 0)` half and half. Whoever wears it brings the colours: a rider their
  kit's jersey and trim, a skin its `color` and `accent`.
- **The art** (`<id>.png`; a skin's `jerseyTexture`) goes over the cloth: logos, numbers, panels in colours of their
  own. Opaque shows as drawn, clear shows the cloth, and edges blend.

Without a tint the cloth is all jersey colour; without art it's just the cloth; with neither, the plain jersey.

**Where things go on it.** Across the picture is round the body: x = 0 is the middle of the chest, 128 the rider's left
side, 256 the middle of the back, 384 the right side, and 512 the chest again (what runs off one edge comes back on the
other). Down it is down the jersey: the collar at the top, the hem at y = 353; below that is never seen. Each sleeve
takes the rows from y = 61 to 140 all the way round the arm, the same rows as the shoulders, so a band there is on both.
The rider leans over the bike, so the back (x = 256) is what riders behind see most: put the sponsor there.

**`jerseys.json`**, the kit's catalogue:

```json
{ "format": "bikar-jerseys", "version": 1, "jerseys": [
    { "id": "solid", "name": "Solid", "unlock": { "level": 1 } },
    { "id": "cadence-cola", "name": "Cadence Cola", "art": "cadence-cola.png", "tint": "cadence-cola-tint.png", "unlock": { "level": 13 } },
    { "id": "centurion", "name": "Centurion", "art": "centurion.png", "tint": "centurion-tint.png", "unlock": { "feat": "rides-100" } },
    { "id": "neon", "name": "Neon", "art": "neon.png", "unlock": { "worn": "worlds" } }
] }
```

- `id`: 1–40 of `a–z 0–9` in words joined by single hyphens, each once. It's what a rider's kit and card say they wear
  (a version that doesn't have the design draws a plain jersey in the rider's colours) and what a skin's `pattern` names.
- `name`: 1–24 characters, shown on the Kit page.
- `art`, `tint` (optional): the pictures, beside the file.
- `unlock`, one of: `{"level": n}` (1–99); `{"feat": …}`, one of `rides-100` (100 rides), `everest` (8,848 m climbed in
  all), `first-win` (a race won) or `series-win` (a weekly series won); or `{"worn": …}`, a jersey worn over the rider's
  own while they hold it and never chosen: `worlds` (the world champion's neon jersey), `kom` and `sprint` (the
  leaders' in a race). The catalogue needs `solid` (no pictures, level 1) and one design for each `worn`. The world
  champion's jersey and cuffs are Bikar's own neon: never the UCI's rainbow bands (blue, red, black, yellow and green
  on white), which are the UCI's trade mark, nor anything that looks like them. A skin that still names 0.9.0's
  `rainbow` loads with a warning, in the plain jersey.

`Bikar/Resources/Kit/tools/make_jerseys.py` draws every picture and writes the file, in plain Python with nothing to
install: to add a kit, write a function that draws it, add it to the list with its name and unlock, and run the
script. Sponsors are made up (Cadence Cola, Spokesmith Coffee, Granny Gear Ales…): never a real brand's name, logo or
look.

## `cast.json`: the bots

```json
{
  "riders": [
    { "id": "gorehound", "name": "Gorehound", "emoji": "🔥", "skin": "ash-legion",
      "specialty": "climber", "personality": "deadpan", "strength": 1.03, "aggression": 0.7, "chattiness": 0.5,
      "bio": "Climbs like the floor is lava. It is.",
      "lines": { "attack": ["Heat's rising, {user}."], "beatYou": ["Respawn and try again."] } }
  ]
}
```

- `id` (2–40 of `a–z 0–9 -`, each once), `name`, `emoji` (one emoji, not a rude one: 🖕 and 🔞 are refused),
  `specialty` and `personality` are required.
- `specialty`: `climber`, `sprinter`, `rouleur`, `puncheur`, `all-rounder`, `time-trialist`, `diesel` or `breakaway`.
  `personality`: `roaster`, `friendly`, `hype`, `coach`, `deadpan`, `rival`, `chaotic` or `philosopher`.
- `bio` (optional): up to 200 characters, under the blurb rules.
- `strength` 0.8–1.2 (1 is your match), `aggression` and `chattiness` 0–1.
- `lines` (optional) add to the personality's own, keyed by event: `warmup`, `start`, `passedYou`, `youPassed`,
  `climbAhead`, `attack`, `coverAttack`, `cracked`, `leading`, `trailing`, `halfway`, `finalKm`, `beatYou`,
  `lostToYou`, `segmentTaken`, `segmentLost`, `powerUp`, `leadOut`, `forkAhead`, `idle`. Placeholders: `{user}`
  (the rider's name), `{gap}`, `{grade}`, `{len}`, `{cad}`, `{left}`. Up to 20 lines an event, 140 characters each,
  under the blurb rules (no links, with a path or without: even `AGENTS.md` reads as one). A word split by a placeholder (`fu{gap}ck`) is
  read without it, and one spelt out a letter at a time (`f u c k`) as the word, in lines, bios and blurbs alike.
- Up to 32 riders. Names follow the rider-name rules (2–16 characters, nothing rude).

**In solo rides on the map, the bots are its cast:** in the cast's order, as many as the ride would have had (the
rivals you chose for a race, all twelve of Bikar's own unless you chose fewer to just ride, three in a workout), the whole cast at most. Each rides
Bikar's rider in its skin (or a colour of Bikar's, without one), races as its specialty, strength and aggression say,
and talks as its personality does: its own `lines` are said beside the personality's (each twice as likely as one of
those), in the voice of Bikar's own rider of that personality, as often as its `chattiness` says. A line needing a
value the moment hasn't got (`{gap}` with no gap) isn't said then.

## `chart.json`: the drawn map

The setup screen's map table and the home screen's card lay a drawn map over the map's ground: a picture of the map,
or the world painted as a chart by Bikar. `chart.json` says which, how it's drawn and what's named on it. Without one
the table shows the ground in its own colours, with no names.

```json
{
  "title": "EMBER ISLES",
  "subtitle": "THE ISLES · {route}",
  "picture": "chart.png",
  "painted": true,
  "brightness": 1,
  "card": { "saturation": 1.2 },
  "labels": { "regions": "#e8e2f0", "villages": "#1e2a3a", "hide": ["The Shelf"] },
  "squares": ["fishing", "hill"],
  "landmarks": {
    "beacon": { "name": "Ash Light", "color": "#e84a3c", "badge": ["light.beacon.max.fill", "lightbulb.fill"], "mark": "lighthouse" },
    "lift": { "name": "Cinder Lift", "color": "#e84a3c", "badge": ["cablecar.fill"], "mark": "none", "rope": "up" },
    "turbines": { "name": "Vent Farm", "color": "#bfe8ff", "badge": ["wind"], "mark": "none", "turning": { "rotor": "turbine" } }
  }
}
```

- `title` (required, 1–24 characters) is the big name in the full map's corner; `subtitle` the line under it, with
  `{route}` for the route's name in capitals. Both follow the label rules (as map.json's names do; ` · ` is allowed).
- `picture`: `chart.png` (a PNG) or `chart.jpg` (a baseline JPEG, for a big busy picture), beside chart.json. It's
  square, 256–4,096 px a side, north up, and covers the map's box (`world.box`, or a route's own `box`) edge to edge:
  its top-left corner is the box's `origin`. Draw it flat (no hill shading of its own) and the card shades it for the
  slopes if `card.shade` says so. It's decoded once, at up to 4,096 px (2,048 on a 4 GB iPad), straight onto the GPU.
- `painted: true`: Bikar paints the map itself from the world, in its own chart style: the sea in bands of depth with
  surf, the land by its country (farms, woods, meadow, rock and snow, desert strata, Mars, a grid country), hill shading
  and contours every 20 m (of the true heights, however tall the ride draws them), the lakes, the roads by their surface, the villages' houses (a kind of village with a `quay` in
  villages.json as a town's blocks), and the landmarks' marks. It needs a road network (`world.network`); the picture,
  if there is one, is drawn when it can't be. A chart needs a picture, or `painted`, or both.
- `brightness` (0.25–2) and `saturation` (0–3; 1 is as drawn) for the full map, and `card` (`brightness`, `saturation`,
  `shade`) for the home screen's card where it differs. A picture drawn quiet to sit under a city's 3D buildings can be
  brought up on the card, where nothing stands over it. On the card the water is laid flat at its level, and so is a
  painted map's everywhere.
- `labels`: the colours the regions' names (big signs in the overview) and the villages' names are drawn in (left out:
  not named), and `hide`, regions and villages not named.
- `squares`: the kinds of village (villages.json's `kinds`) whose squares the painter draws, a paved circle with a
  fountain; left out, every kind with a `square`. A quay's never.
- `landmarks`, by kind (landmarks.json's `sites` kinds): `name` and `color` give it a badge on the map, a round badge
  in a ring of that colour showing `badge`, SF Symbols' names (the first the system has; 1–4 of `a–z 0–9 .`), with the
  name beside it close in. `mark` is what the painter draws where it stands, seen from above: `lighthouse`, `castle`,
  `chapel`, `windmill` (its sails across the way it faces), `observatory`, `waterfall` (the way it faces), `quay` (a mole
  with stacks of containers), `dishes`, `arch`, `tower`, `domes`, `turbine`, `dot` (the default) or `none`. `rope` names
  one of its sites' `paths` (a cable car's `up`): drawn as a rope with a pylon at each end, with the badge halfway along
  it. `turning` marks each of its turning parts (landmarks.json's `turn`, by part name) at its hub.

`bikar map check` reads chart.json strictly, checks the picture's header (its type and size), and warns about a
landmark or kind of village the map hasn't got, a painter with no network to paint, and a picture nothing names.

## Limits

| What | Limit |
|---|---|
| The `.bikarwad` file | 64 MB; 512 files (2,048 zip entries, counting a Mac's extras); 128 MB unzipped |
| `map.json` | 4 MB |
| `theme.json`, a skin | 64 KB |
| `cast.json` | 4 MB |
| Any other file | 16 MB |
| A model | 50,000 triangles (its `.hi` version 50,000 too; its `.far`, `.mid` and `.distant` versions 5,000 each); 250,000 each of `v`, `vt` and `vn`; 256 materials; lines of 4 KB |
| Models | 128, each counted once with its lighter and detailed versions and its bakes for routes (`<name>--<route>.obj`): a ride draws one of them, so 128 bounds what a ride loads |
| `materials.json` | 4,096 materials |
| Placements | 20,000 in `props.json`; a `scatter` makes up to 5,000 copies, and all of them together 50,000 |
| Placed triangles | 5,000,000 of the map's own models on any one route, counting every copy in full (props.json's, its scenes' pieces, life.json's movers and landmarks.json's `placed` and `sites`). Over it is a warning, not an error: a ride may leave copies out. The Blocklands, thick with trees and flowers, comes to half a million |
| Scenes | 128; 2,000 pieces each; 1 MB each |
| `life.json` | 4 MB; 512 movers, flocks and timelines in all; 4,000 points a path; 64 copies a mover; 16 parts and 8 effects a timeline |
| `structures.json` | 1 MB; 64 climbs of 1–99 numbered bends |
| `villages.json` | 1 MB; 64 styles (16 materials and 64 colours each), 64 kinds (16 choices a zone, 16 houses a choice, 64 shop names); a plan of `backstreets` for `city` and one for `grid` |
| `landmarks.json` | 1 MB; 4,096 placed models, 1,024 sites (16 paths of 4,096 points each); 64 boats; a landmark's board 16 pictures and 64 slides |
| `city-kit.json` | 1 MB; 64 styles of 1–16 colours; 20 facades of up to 64 parts; 32 fronts; palettes of 256 entries |
| `signs.json`, `viewpoints.json` | 256 KB and 32 sign styles; 64 KB |
| Textures | 128; 16–1024 px square, power-of-two sides (2048 for the ground's, `theme.ground.texture` and its zones'; a sky picture may be wider than it's tall, up to 2048 × 1024); 64 MB of textures once decoded |
| World projections | 16 looks (`"project": "world"`: pictures, tiles, contrasts and bumps) |
| Billboard pictures | 128; JPEG or PNG, 16–2048 px each way, any shape; within the 64 MB of textures once decoded |
| Zones | 32; on each route, 2 that give the ground or the water and 3 different roads |
| `ground.kinds` | 8 kinds; 1–3 pictures each, 24 in all |
| `preview.png` | square, 64–1024 px (512 is best) |
| `chart.json`, `chart.png` or `chart.jpg` | 256 KB and 256 landmarks; the picture square, 256–4,096 px (16 MB as any file) |
| `heights.png` | greyscale, 2–4,096 samples a side (16 MB as any file); `cell` 1–1,000 m; 256 islets and 1,024 rocks |
| Skins / cast | 32 / 32; a skin's armour 2,500 triangles together (500 in far versions, 250 in distant ones); its gear 2,000 (400, 160) |
| Routes | 32; laps 2–300 km; gradients under 20% (12% for versions before 0.9.4) |

The app scales a map down to the ride's graphics level. All its placements together (each copy's full and far versions)
may come to 6 million triangles on Ultra, 4 on Spectacular, 2.5 on Balanced and 1.5 on Smooth, and half of that on a
device with little memory; past it, the copies furthest from the roads are drawn in their far versions near to as well,
and past that left out. What life.json moves has half as much again, and its timelines' dust 20,000 particles at once. So
stay well inside these, and give what you place many of a far version, for a map that's whole and smooth on a phone.

## Rules for content

- **Make it yours.** No models, textures, sounds, characters, names, logos or levels taken from other games, films or
  brands, renamed or not. Inspired-by is fine; copies aren't. Say where anything you didn't make comes from in
  `credits`, under a licence that allows it.
- **Text** (names, places, blurbs, the cast's names, bios and lines, the skins' names) goes through the same rules as
  riders' names: nothing hateful, sexual or abusive. Pictures are checked by people before a map is signed by the
  maintainer, and riders can report a map and hide it (Hidden maps, below).
- **Real places** from OpenStreetMap: `license` `ODbL-1.0` and the credit, as above.

## Sharing it

- **Send the file.** Send the `.bikarwad` itself (AirDrop, Messages, email, or put it at any https address).
  Opening it in Bikar checks every file in it and asks before adding it, with a warning if the Bikar maintainer
  hasn't signed it.
- **Race your friends on it.** In Bikar: With others → **Private race**, choose your map under **Your maps**, and
  **Make the code**. Give a **download address** (any `https://` address where you've put the `.bikarwad`), or leave it
  empty. A map that came to you from a race's link offers the address it came from.
  - The race's code carries the first 12 bytes of the map's ID (it's 31 letters, `BK4Q-7MZ9-H2X-2ABCD-EFGHJ-KMNPQ-RSTVW`,
    and needs the newest Bikar). Its link, `https://www.bikar.app/race?code=<code>&map=<map ID>&get=<download address>`,
    carries the whole ID and the address, and its QR code holds the same as `bikar://race/…`, which opens Bikar.
  - **Share** sends the message with the link and the QR code, and the map's file too; AirDrop sends just the file,
    so a friend nearby adds the map and then scans the code on your screen.
  - A friend without the map who opens the link (or types the code) sees where the map comes from. Bikar downloads it
    only when they say so (`https` only, 64 MB at most, stopped as soon as it's over, within two minutes), refuses a
    file whose ID isn't the race's, then shows who made it, its size and where it's from, with the warning if it
    applies, and adds it when they say yes. Without a download address, they're told to ask you for the file.
  - **Everyone rides the same map.** The race's ID covers the map's whole ID, so a friend with another version of
    your map is in another race: share the version you're racing. Change a file and it's a new map, with a new ID.
  - Races on your maps are private: never on the public calendar, and they earn no category points. Lap records on
    them are kept per map ID.
- **Put it in the Map gallery.** The gallery (in Bikar: the map screen, **Map gallery**; on the web,
  bikar.app/maps) lists maps a maintainer or a curator has looked at and ridden. Every rider can browse it, download
  from it with one tap, rate what they've ridden, and race friends on it. docs/map-gallery.md has all of it.
  - **What it asks:**
    - at least one route of **5 km or more** (a short crit is fine as an extra route);
    - `bikar map check` with no errors;
    - the rules for content above.

    Sign the map (`bikar map sign`) so it's listed under your name and key, with an author page of all your maps.
  - **Send it** in any of three ways:
    - **Submit to gallery** on its card under **Your maps** sends the `.bikarwad` (4 MB at most) and a short note to
      bikar.app's review queue, and nothing about you;
    - email the file to `support@bikar.app`;
    - open a pull request adding the `.bikarwad` and its folder under `community/maps/` in tomfry/bikar-content, Bikar's
      content repository (`Content/` in this one). Bikar's own tests check its maps when Bikar takes them in.
  - **Reviewers** ride it and sign it:
    - a maintainer's signature makes it **Checked by Bikar**;
    - a curator's countersignature makes it a community map, **Reviewed by** the curator, which riders add after the
      usual warning.

    Then `bikar gallery add` and `bikar gallery publish` list it in `gallery.json`, signed by the maintainer.
  - **Ratings:**
    - only riders who rode 5 km on the map, including a full lap, can give it 1 to 5 stars;
    - each version is rated on its own: a new version starts fresh, showing what the last one was rated;
    - share a new version by changing the map and its `version`; it replaces the old one in the gallery.

### Hidden maps

Riders can report a map and hide it (App Store rule 1.2), from the menu on its card (under **Your maps**, where the maps
that come with Bikar are too):

- **Hide this map** takes it out of the rider's maps, and Bikar doesn't offer it again: not when its file is opened,
  not from a race's link or code, not as one of the maps that come with Bikar (in any version of it). It's hidden by its **ID**, so every copy of that file is hidden,
  and a changed file (a new ID) isn't. Its files stay on the device, and **Settings > Hidden maps > Unhide** brings it
  back as it was.
- **Report this map** asks why (offensive pictures or text, copied from elsewhere, broken), keeps the report on the
  device, and opens an email to `support@bikar.app` with the map's name, author, ID and the reason, for the rider to
  send: the app sends nothing by itself. Then it offers to hide the map.
- **A map that won't load** is set aside the same way: if Bikar closes twice running while it's reading a map at launch, or
  the map can't be read within a minute, it joins the hidden maps and Bikar says so. **Unhide** tries it again, and so
  does the next version of Bikar.
- **The maintainers' hide list** (signed, the same list that hides riders' names) can name maps by ID too
  (`bikar hide --map <ID>`; docs/protocol.md section 9). A map on it is refused at install and when a race's link
  offers it, never joined in a race, and taken off every device that has it, with a short note under Your maps.

## Example: Ember Loop

A 2 km loop round a lava pit, with a ramp and a sprint, one model placed along the road.

`map.json`
```json
{
  "format": 2,
  "id": "ember-loop",
  "name": "Ember Loop",
  "blurb": "Two kilometres round a lava pit: a short ramp, a fast descent and a sprint past the braziers.",
  "version": 1,
  "author": { "name": "Ash" },
  "license": "CC-BY-4.0",
  "world": {
    "box": { "origin": [-500, -500], "size": 1000 },
    "regions": [{ "name": "Ashlands", "biome": "mars", "centre": [0, 0], "radius": 800 }],
    "terrain": { "lakes": [{ "name": "The Pit", "points": [[-120, -60], [120, -60], [120, 60], [-120, 60]], "level": -2 }] }
  },
  "routes": [{
    "id": "loop",
    "name": "Ember Loop",
    "points": [[-300, -200], [0, -220], [300, -200], [320, 0], [300, 200], [0, 220], [-300, 200], [-320, 0]],
    "legs": [
      { "length": 800, "grade": 0 },
      { "length": 400, "grade": 6, "name": "Brimstone Ramp" },
      { "length": 200, "grade": 0, "kind": "sprint", "name": "Brazier Sprint" },
      { "length": 400, "grade": -6 },
      { "length": 200, "grade": 0 }
    ]
  }]
}
```

`theme.json`
```json
{ "time": "night", "pixelArt": true, "water": { "color": "#ff5a00", "glow": 1.5, "flow": 0.3 }, "music": "dark",
  "fog": { "color": "#2a0806", "near": 120, "far": 900 } }
```

`props.json`
```json
{ "props": [{ "model": "brazier", "along": { "route": "loop", "from": 0, "to": 1, "every": 40, "side": "both", "offset": 7 } }] }
```

`materials.json`
```json
{ "materials": { "iron": { "color": "#3a3a40", "roughness": 0.4 }, "flame": { "color": "#ffb030", "glow": 2.0 } } }
```

`models/brazier.obj`: an iron post 2 m tall with a burning top
```
# brazier: 0.3 m iron post, flame block on top
v -0.15 0 -0.15
v  0.15 0 -0.15
v  0.15 2 -0.15
v -0.15 2 -0.15
v -0.15 0  0.15
v  0.15 0  0.15
v  0.15 2  0.15
v -0.15 2  0.15
v -0.25 2 -0.25
v  0.25 2 -0.25
v  0.25 2.4 -0.25
v -0.25 2.4 -0.25
v -0.25 2  0.25
v  0.25 2  0.25
v  0.25 2.4  0.25
v -0.25 2.4  0.25
usemtl iron
f 5 6 7 8
f 2 1 4 3
f 6 2 3 7
f 1 5 8 4
usemtl flame
f 13 14 15 16
f 10 9 12 11
f 14 10 11 15
f 9 13 16 12
f 16 15 11 12
```

Then `bikar map check ember-loop/`, `bikar map pack ember-loop/`, and open `ember-loop.bikarwad` in Bikar.

## A checklist before you share

- [ ] `bikar map check` shows no errors (and you've read the warnings)
- [ ] Every route closes, its legs add up to its drawn length, and it climbs as much as it descends
- [ ] Everything is yours, or credited under a licence that allows it
- [ ] It rides smoothly on a phone (`bikar map check` prints the triangle and texture totals against the limits)
- [ ] `preview.png` shows what the map is like

## Bikar's own maps (the built-in packs)

Bikar's own maps are packs too, read through the same door as yours (`MapFile`, then `MapFile.rideDesigns`): nothing
about a map is code. Each is a folder in `Content/Maps/` (the app's `Maps/` folder), its name the pack's
(`velora`, `london`, `richmond`), with a map.json as above beside its models, materials and the rest.

`Content/Maps/maps.json`, the index, says which packs are built in and in what order:

```json
{ "format": 1, "packs": ["velora", "london", "richmond"],
  "calendar": { "home": ["london", "lakeside"], "tour": ["lakeside", "eight", "…"] },
  "worlds": [{ "id": "velora", "name": "Velora", "blurb": "The islands: …", "symbol": "map.fill", "packs": ["velora"],
               "auto": true, "thumbnail": "all" }] }
```

- **`packs`**: the folders, in order. Their routes, each pack's in its map.json's order, are the app's list of maps.
- **`calendar`**: the routes the event calendar rides. `home` holds its everyday races: the weekly series (Monday,
  Wednesday and Friday on the second, the rest of the week on the first), the Worlds (each month on the next), and the
  first choices for practice and a private race. `tour` holds the maps its tours visit in turn. Race IDs are made from
  these ids, so changing either list changes the calendar every build works out.
- **`worlds`**: the map screen's tiles, in order. Each has an `id` (its tile is `world_<id>`), a `name` (the map-name
  rules), a `blurb`, a `symbol` (an SF Symbol's name), the `packs` whose courses are its, `auto` (it offers Auto, a
  course picked to suit the road, and its tile chooses it; otherwise the tile chooses its first course), and
  `thumbnail`: the tile's little chart draws every course thin (`all`) or its first course bright (`first`), over the
  packs' coasts and lakes and the first course's river.

Each pack's folder passes `bikar map check` as any map's does, within the same limits: Bikar's own get no exemptions
(BuiltInPacksTests checks every pack). A built-in pack differs from a map file in three ways:

- **Its routes keep their ids and their `index`.** The `index` is the map's number on the network (1–31), and every
  route has its own. Phones on every version race by the id, the number and the lap's physics hash, so none of these
  may ever change. A new route takes a new id and the next free number.
- **Its routes' data is its folder.** A route's `dataFile` is the pack's name: the city data, models and textures the
  world builder reads for it are the folder's.
- **Its world is drawn by the world builder from the pack.** That covers the terrain, coasts, lake, network and
  villages, by `BuiltInPacks.pack(of:)`, rather than copied onto each route as a map file's hills and coasts are.

**Each pack's map.json is its source.** Nothing else holds its world or its routes: change them there. The map tools
in the content repository (`Content/tools`, run from `Content/`) change a pack's map.json in place, keeping every field
and route they don't write, and write it as Bikar does (keys sorted, two spaces an indent: `Content/tools/mapjson.py`),
so a run that changes nothing leaves the file byte for byte as it was:

- `tools/london/course.py <id> --write` traces a London or Richmond Park course along OpenStreetMap's streets and writes
  its points, legs (from the Environment Agency's LIDAR) and street names into the route with that id (`relegs <id>
  --write` measures an existing course's legs again); `river.py` carries the Thames on (`world.rivers`), and
  `areas.py <lat> <lon>` gives a place in the map's metres (a landmark's `at`). The rest of `tools/london` builds the
  cities' data (`Content/Cities`) and the packs' books.
- `tools/velora/natural/natural.py build <work> --write` builds Velora's island: its ground (`heights.png`), coasts,
  lakes and islands shaped from its natural ground, every road but the kept ones laid over it, and every course built from
  its junctions (with `roads.py`'s route builder), its choices in `natural/design.py` (docs/velora-terrain.md).
- `tools/velora/natural/level.py --write` levels the ground a landmark stands on (the castle's), and presses in a road whose
  drawn line has moved (`--lines`), in heights.png alone.
- Anything else (a landmark, a route's blurb or winds, a world's field) is edited in map.json itself, keeping its layout
  (`python3 tools/mapjson.py --write <map.json>` lays out a hand edit).

`bikar map check --packs` checks them all as they stand: the index, every pack's folder as any map's is checked, each
map.json's layout, and every route's id, network number and physics hash (`bikar maps` lists those too). Compare them
before and after a change: a route's legs, forks, winds and banners are its race. `Content/README.md` has the tools'
setup.

## Other guides

- **Workouts** are JSON files too: `docs/agents/writing-workouts.md` and `docs/agents/workout.schema.json`.
- **Working on Bikar's code:** `CONTRIBUTING.md` (building, tests, ground rules) and `docs/ARCHITECTURE.md`. Every
  test run launches the app with `-bikar-mute`.
- **Adding a trainer** with Bluetooth calls of its own (a driver): `Packages/BikarTrainers/Sources/BikarTrainers/Drivers/README.md`.
