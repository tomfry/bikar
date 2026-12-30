# Bikar map files (`.bikarmap`), format 1

A Bikar map can live in a file that anyone can make, share and ride, like a Doom WAD. This is everything a map maker
needs to write one, in any language, without reading Bikar's Swift: the container, every field of `map.json`, the units,
how the app turns the file into the lap everyone rides, the validation rules, hashing and signing, and the compatibility
rules. The reference implementation is `Packages/BikarCore/Sources/BikarCore/Maps/` (`MapFile`, `MapPackage`,
`MapValidation`, `MapConversion`), and `bikar map …` (below) packs, checks, hashes and signs files.

A file holds one **world** (its ground, country, water, landmarks, road network and data) and one or more
**routes** on it. Each route is a loop with a **set lap**: a fixed length and profile that every rider rides the
same, so people riding together are on the same road. Velora is one file with twenty routes on one island box;
London is one file with five routes on one box, sharing one lump of real buildings (the whole city).

## 1. The package

A `.bikarmap` file is a magic, a count, and length-prefixed entries. All integers are unsigned big-endian.

```
offset  size  field
0       8     magic: ASCII "BIKARMAP"
8       4     container version: 1
12      4     entry count, 1–32
then, for each entry:
        2     name length n, 1–64
        n     name: ASCII a–z 0–9 . _ - (not starting with . or -)
        1     encoding: 0 stored, 1 deflate (raw RFC 1951, no zlib or gzip header)
        4     stored length s (the bytes that follow)
        4     raw length r (after inflating; equal to s when stored)
        s     the bytes
```

- The **first entry is `map.json`**. Then the lumps it names (`world.lumps`), in that order, then
  `signatures.json` if the map is signed. Nothing may follow the last entry.
- Every entry other than `map.json` and `signatures.json` must be named in `world.lumps`, which records its SHA-256
  and size: that's how the map's ID covers it. Unknown entries are refused.
- No name appears twice. Deflate an entry only if it makes it smaller; readers accept either.
- A deflated entry must inflate to exactly `r` bytes.

The container is only an envelope: the map's identity is the hash of `map.json` (section 6), and lumps are checked
by their own hashes, so a peer can send `map.json` and the lumps separately, by hash, with no container at all.

**Why not a zip?** A zip needs a library on every platform (iOS has no zip API), carries timestamps that make the
same map pack to different bytes, and its two directories (local headers and central directory) can disagree,
which has been used to smuggle content past checks. This layout takes about twenty lines to write and thirty to
read safely, in any language (Python below), and nothing in it can be read two ways. `bikar map unpack` and
`bikar map pack` turn it into a folder and back for hand editing.

```python
import hashlib, struct, zlib

def pack(map_json: bytes, lumps: dict, signatures: bytes = None) -> bytes:
    entries = [("map.json", map_json)] + list(lumps.items())
    if signatures:
        entries.append(("signatures.json", signatures))
    out = bytearray(b"BIKARMAP") + struct.pack(">II", 1, len(entries))
    for name, raw in entries:
        c = zlib.compressobj(9, zlib.DEFLATED, -15)          # -15: raw deflate
        packed = c.compress(raw) + c.flush()
        enc, stored = (1, packed) if len(packed) < len(raw) else (0, raw)
        n = name.encode("ascii")
        out += struct.pack(">H", len(n)) + n + struct.pack(">BII", enc, len(stored), len(raw)) + stored
    return bytes(out)

def unpack(data: bytes) -> dict:
    assert data[:8] == b"BIKARMAP"
    version, count = struct.unpack_from(">II", data, 8)
    assert version == 1
    i, out = 16, {}
    for _ in range(count):
        (n,) = struct.unpack_from(">H", data, i); i += 2
        name = data[i:i + n].decode("ascii"); i += n
        enc, s, r = struct.unpack_from(">BII", data, i); i += 9
        stored = data[i:i + s]; i += s
        out[name] = zlib.decompress(stored, -15) if enc == 1 else stored
        assert len(out[name]) == r
    assert i == len(data)
    return out

map_id = hashlib.sha256(map_json).hexdigest()   # the map's ID (section 6)
```

## 2. Units and coordinates

| Quantity | Unit |
|---|---|
| Positions | **metres** on a flat local plane: `[x, y]`, x east, y **south**, from the world's origin |
| Heights | metres above the sea; `[x, y, height]` where a point has one |
| Places along a route | **fractions of the lap**, 0 at the start line, 1 back at it |
| Gradients | percent, negative downhill (`-4` is 4% down) |
| Directions | degrees clockwise from map north (`90` faces east) |
| Lengths | metres; wind speed m/s |

**The box.** `world.box` is a square: `origin` is its north-west corner (in the same metres) and `size` its side.
The app works in **unit coordinates** inside it: `unit = (metres − origin) / size`, so the box runs from (0, 0) to
(1, 1). Routes are drawn true to scale: a route's lap is as long as its road is drawn. Everything should lie in the
box; points may spill up to a quarter of its size over each side (Velora's Neon Quarter does), and no further.

**A route's own box.** A route may give its own `box` when its scale differs from the world's (London's routes share the world's box, so none does).
Its points, forks, the world's river and landmarks are then converted into the app's unit coordinates with the
route's box instead of the world's: everything stays in the same metres, only the square changes.

**Real places.** A file made from latitude and longitude says where its origin is in `world.geo.origin`
(`[latitude, longitude]`, degrees) and uses the equirectangular projection the app's London uses:

```
x (east)  = (longitude − originLongitude) × cos(originLatitude in radians) × 111 320
y (south) = (originLatitude − latitude) × 110 574
```

Data lumps (a city's buildings) use the same metres, so `box` maps them into the app too.

## 3. `map.json`

UTF-8 JSON (RFC 8259) without a byte order mark. Field names are case-sensitive. Fields marked *optional* may be
left out (the default applies); canonical form (section 5) leaves out fields at their default. Every number is
finite. An explicit `null` counts as left out.

### The file

| Field | Type | Meaning |
|---|---|---|
| `format` | integer | **1.** Readers refuse a higher number (section 9). |
| `requires` | list of strings, *optional* | Features a reader must understand to load the file; a reader refuses a file needing one it doesn't know. None exist in format 1: leave it out. |
| `id` | string | The map's own name for itself: 2–40 of `a–z 0–9 -`, not starting with `-` (`velora`, `london`). Not unique by itself: the content hash is the map's ID. |
| `name` | string | Title, 2–40 characters (text rules, section 7). |
| `blurb` | string, *optional* | Up to 600 characters. |
| `version` | integer ≥ 1 | The author's revision number. |
| `created` | string, *optional* | RFC 3339: `2026-11-08` or `2026-11-08T19:00:00Z`. |
| `author` | object | `name`: 2–16 characters under the rider-name rules. `key` (*optional*): the author's Ed25519 public key, 64 lower-case hex characters (section 6). |
| `license` | string, *optional* | E.g. `ODbL-1.0`, `CC-BY-4.0`. Up to 200 characters. |
| `credits` | string, *optional* | Attribution, up to 200 characters, e.g. `Map data © OpenStreetMap contributors (ODbL).` |
| `world` | object | Below. |
| `routes` | list | 1–32 routes. Below. |

### `world`

| Field | Type | Meaning |
|---|---|---|
| `box` | `{origin: [x, y], size}` | The unit square (section 2). `size` 200 m to 200 km. |
| `geo` | `{origin: [lat, lon]}`, *optional* | Where the metres' origin is on Earth: a real place's real origin, or a made-up map's chosen spot (Velora's is `[36, -42]`, at sea). A ride's GPS track for Strava is placed by it; without one, a map sits in open sea at `[32, -47]`. |
| `terrain` | object, *optional* | The ground away from the roads. Below. |
| `regions` | list, *optional* | The country (biomes). Below. |
| `rivers` | list, *optional* | `{name?, points: [[x, y], …], width}`: a river's centreline (2+ points) and width in metres (1–5,000). This version draws the first river. On a map with a height grid its water falls with the ground along it; on any other it lies a little under the lowest road. |
| `landmarks` | list, *optional* | `{kind, at: [x, y], yaw?}`: a hand-built model at a spot, facing `yaw` degrees. Each route shows the landmarks in sight of its box (unit coordinates strictly between −0.03 and 1.03); London's routes share one box, so each shows them all. Kinds this version draws: `buckinghamPalace`, `victoriaMemorial`, `wellingtonArch`, `batterseaPowerStation`, `usEmbassy`, `parliament`, `bigBen`, `westminsterAbbey`, `londonEye`, `somersetHouse`, `nelsonsColumn`, `admiraltyArch`, `peacePagoda`, `horseGuards`, `cenotaph`. Others are carried but not drawn. |
| `network` | object, *optional* | Junctions and roads. Below. |
| `lumps` | list, *optional* | `{name, kind, sha256, bytes}`: each data file in the package (section 8). |
| `followRegions` | boolean, *optional* | `true`: each route's country follows the regions along its road (below). Default `false`: a route's biomes share its lap evenly. |
| `tightestBend` | number, *optional* | The tightest corner the road is drawn round, a radius in metres (5–100). Default: 10 for a route with `streets`, 16 otherwise. The lap rides the same. |
| `oneRoadBothWays` | boolean, *optional* | `true`: where a route runs along the same road twice, both passes are drawn at one height. Default: `true` for a route on a city lump, `false` otherwise. |
| `villages` | list, *optional* | `{name, kind, centre: [x, y], radius}`: a village the village builder raises where the roads reach it. `kind`: `harbour`, `hill`, `market`, `alpine`, `lakeside`, `fishing` or `desert`; `radius` 20–5,000 m. Built for Bikar's own maps; carried but not built from other files yet. How they're built, and the back streets of `city` and `grid` country (`backstreets`), are villages.json's (AGENTS.md). |

**`terrain`** (all optional):

| Field | Meaning |
|---|---|
| `base` | Height of the plain above the sea, metres (default 0); or, in format 2, an object `{origin: [x, y], cell, low, high}` describing the ground's own heights as a greyscale grid in the map's `heights.png` (AGENTS.md, "The ground's heights"). |
| `islets`, `rocks`, `snowline` | With a height grid: `{at, radius, height, wooded?}` islets it raises out of the sea, `{at, radius, height, seed?}` sea stacks, and the height where the snow starts (AGENTS.md). |
| `hills` | `{centre: [x, y], sigma: [σx, σy], rotation?, height}`: a Gaussian hill, `height × exp(−(u²/2σx² + v²/2σy²))`, where (u, v) is the offset from the centre rotated by `rotation` degrees. Heights add up; a negative height is a hollow (Mars's crater). |
| `coasts` | Polygons `[[x, y], …]` (3+ points each). Land is inside any of them; the sea is everything outside them all. No coasts: no sea. |
| `lakes` | `{name?, points: [[x, y], …], level, bank?, depth?, shore?}`: a lake's shore and its water level, metres; how far from the shore the ground falls into it (default 8 m), how far under its level its bed lies (default 1.2 m), and a colour round its edge. On a map with a road network the drawn shore has its corners worn round, never more than 6 m from these points (a lake of 8 points or fewer, or one in a ground of blocks, is drawn as given). |

The ground near a road follows the road; away from roads it's the plain plus the hills, falling to the sea bed
outside the coasts, or, with a height grid, the grid's.

**`regions`**: `{name, biome, centre: [x, y], radius}`. The biome at a point blends every region by distance,
weight `exp(−2.2 (d / radius)²)`, so borders are soft; with no regions the country is `village`. Biomes: `coast`,
`village` (countryside), `forest`, `desert`, `alpine`, `snow`, `city`, `grid` (the neon grid), `mars`. A biome
this version doesn't know is treated as `village`, with a warning.

With `followRegions`, a route's country is read off the regions along its road: the lap is sampled every 150 m
(at least 8 samples), each sample taking the biome with the most weight there; stretches shorter than 700 m merge
into the one before them, and neighbours of the same biome join, giving the zones a ride passes through lap after
lap. A fork's other road takes the biome at the middle point of its `points`. (`RegionField.zones`.)

**`network`**: every road of the world, drawn whichever route you ride (the routes' own roads are laid from their
legs; the rest from here).

| Field | Meaning |
|---|---|
| `nodes` | `{id, at: [x, y], height}`: a junction. `id`: 1–40 of letters, digits, `_` and `-`; unique. |
| `roads` | `{name, kind, from, to, points: [[x, y, height], …]}`: a road from junction `from` to junction `to`, its centreline with heights (2+ points; Velora's are every 20 m). `kind`: `tarmac`, `dirt`, `tunnel` (a warp tunnel: a tube over the sea, the sea bed left under it) or `bridge` (a span over water: the ground stays sea under it; the game draws the deck, parapets and piers along the stretches where the ground 10 m either side falls away, and a plain road where its line runs over level ground). Its ends should be within 25 m of its junctions. |

### `routes[]`

| Field | Type | Meaning |
|---|---|---|
| `id` | string | 2–40 of `a–z 0–9 -`; unique in the file. |
| `index` | integer 1–31, *optional* | The number maps bundled with the app use on the wire. Community maps leave it out (it's ignored for them, with a warning). |
| `name` | string | Title, 2–40 characters. |
| `blurb` | string, *optional* | Up to 600 characters. |
| `scenery` | list of biomes, *optional* | Biomes the route insists on (the first is its default); empty means any. |
| `suits` | list, *optional* | Solo road types that pick this route on Auto: `flat`, `rolling`, `hilly`, `mountain`, `intervals`, `timeTrial`, `crit`, `hillRepeats`, `granFondo`, `recovery`. |
| `multiplayer` | boolean, *optional* | The author offers it for riding with others (the app decides; section 6). |
| `time` | string or list, *optional* | The times of day the route is ridden at, in place of theme.json's: `sunrise`, `day`, `sunset`, `night` or `any`, or a list of them (`["sunset", "night"]`). The rider chooses among them, Auto picks among them, and the day doesn't move on as it's ridden. |
| `weather` | string or list, *optional* | The same for the weather: `clear`, `rain` or `any`, or a list. |
| `points` | list of `[x, y]` | The road: control points of a **closed** centripetal Catmull-Rom loop, in riding order (4–20,000). The loop joins the last point back to the first, so take the points all the way round. |
| `startAt` | number 0 ≤ s < 1, *optional* | Where the lap starts, as a fraction round the drawn loop. |
| `startHeight` | number, *optional* | Height of the start line above the sea, metres. On a world with terrain, make the profile meet the junctions' heights. |
| `legs` | list of legs | The set lap's profile from the start line (1–2,000). |
| `forks` | list, *optional* | Choices of road (0–16). |
| `wind` | list, *optional* | `{start, end, speed, from}`: an exposed stretch (fractions of the lap, `start < end`), the wind's speed (0–30 m/s) and where it blows from (degrees). It moves the draft pocket sideways. |
| `streets` | list, *optional* | `{start, name}`: the road's names round the lap, each from its fraction, in order. The road sign shows the last one at or before where you are. |
| `nodes` | list of junction ids, *optional* | On a world with a network: the junctions the route passes, in order, the first repeated at the end. Their roads aren't drawn again as extras. |
| `box` | `{origin: [x, y], size}`, *optional* | The route's own unit square (section 2), when it isn't the world's. |
| `city` | lump name, *optional* | The `city` lump this route uses. Needed when the world has more than one; with one (London's whole city, shared by all its routes), every route uses it. |

**A leg** is `{length, grade, name?, kind?}`: metres (1 m to 100 km), percent, and `kind` `road` (default) or
`sprint`. A road leg's `name` names a climb; a sprint leg's names the sprint.

**A fork** is `{start, end, points?, legs, name?, nodes?}`: the main road runs from `start` to `end` (fractions of
the lap, `0 ≤ start < end < 1`, at least 100 m apart); the other road leaves the main road at `start`, passes
through `points` (0–5,000 control points, between the two junctions) and rejoins at `end`. `legs` is the other
road's own profile (its length is what riders ride; make it match its drawn length). `name` is the other road's
name on the fork sign. `nodes`: the junctions it passes, on a network. Forks are in order round the lap and don't
overlap.

## 4. How the app builds the set lap

Every phone does exactly this, so every rider rides the same road (reference: `MapLap.swift`). Write legs that
already add up and close, and these adjustments are invisible.

1. **The drawn road.** Convert the points to unit coordinates (in the route's box). Draw a closed centripetal Catmull-Rom spline through
   them (α = 0.5), `max(1600 / n, 4)` samples per span for n points; rotate it to start at `startAt`; close it.
2. **The lap's length** is the drawn length in metres, rounded to 10 m.
3. **Stretching.** Every leg is scaled by `lap length ÷ sum of the legs`.
4. **Closing the loop.** The net rise `Σ grade × length` must come back to zero: every *flat* road leg
   (|grade| < 1.5%) is tilted by `−rise ÷ total flat length`; with no flats, the longest leg takes it all.
5. **Forks.** The legs are cut at `round(start × lap)` and `round(end × lap)` metres. The other road's legs are
   tilted the same way so it climbs exactly as much as the main road between the junctions: the two meet at the
   same height. Its drawn line runs from the main road at `start`, through its points, to the main road at `end`.
6. **Riding.** Each leg is a segment: a sprint leg is a hard effort; a road leg is a climb above 1.5%, a descent
   below −1.5%, else flat. Heights are the integrated gradients sampled every 5 m and smoothed twice over ±30 m;
   the gradient you ride is taken from that smoothed profile over ±10 m (`RoadProfile`). The lap is smoothed as a
   loop (the road before the start line is the end of the lap), so the line has no step. A fork's other road is
   smoothed with the main road either side of it, starts and ends at the main road's height and gradient at the
   junctions (the small difference eased out over its first and last 150 m), and is the main road beyond its ends.
   Physics, the trainer's target, the HUD and the 3D road all read this one profile (rules version 3).
7. **Banners.** A run of climb segments at least 500 m long averaging at least 2.5% is a KOM, named after the first
   leg of the run if it has a name (else "Climb"); so put a climb's name on its first leg. A run of sprint legs up
   to 1.5 km is a sprint banner. The lap line is the finish.
8. **The physics hash** (16 hex digits) covers the rules version, the route's id in the app, and every segment's
   length and gradient, every fork's position and other road, every banner and every wind zone. It's part of every
   race ID, so a map whose riding changes races separately from the old one. Names, scenery, the drawing and the
   world aren't in it.

Positions on a lap are `(line, s)`: line −1 is the main road, otherwise the fork (by its index) whose other road
you're on.

## 5. Canonical JSON

Bikar writes `map.json` in the canonical form of **RFC 8785** (JSON Canonicalization Scheme): no whitespace,
object keys sorted by their UTF-16 code units, strings with only the required escapes (`\"`, `\\`, `\b`, `\f`,
`\n`, `\r`, `\t`, other control characters as `\u00xx`), and numbers as ECMAScript writes them (the shortest digits
that read back to the same double; `5`, not `5.0`; `1e-7`, not `1e-07`; `0.000001`). Fields at their default are
left out. So the same map always makes the same bytes, and the same ID.

Canonical form is recommended, not required: the ID is the hash of the bytes as stored, so a reader never has to
re-encode anything. A file that isn't canonical gets a warning, because `bikar map pack` (or any canonical writer)
would re-save it with a new ID. RFC 8785 libraries exist for most languages (`rfc8785` on PyPI, `canonicalize` on
npm). Python's `json.dumps(v, sort_keys=True, separators=(",", ":"), ensure_ascii=False)` matches except in how it
writes some numbers.

Readers parse strictly: no comments, trailing commas, NaN, infinities, leading zeros, duplicate keys, unescaped
control characters, invalid UTF-8 or lone surrogates, and no nesting deeper than 48.

## 6. Identity, hashing and signing

- **The map's ID** is the SHA-256 of the `map.json` bytes exactly as stored in the package (64 hex digits). Every
  lump is named in `map.json` with its own SHA-256 and size, so the one hash covers the whole map. Change anything,
  even a space, and it's a different map.
- **Route ids in the app.** A route from a community map is known in the app as `<route id>@<first 12 hex digits
  of the map's ID>` (`ring@3fa2c81b09d4`), so it can never stand in for a built-in map or another file's route.
  Maps bundled with the app keep their ids. The physics hash includes this id.
- **Signing.** The author signs the ASCII string `bikar-map-v1:` followed by the map's ID in lower-case hex, with
  Ed25519 (RFC 8032), using the key named in `author.key`. Signatures live outside `map.json` (they couldn't be
  inside what they sign), in `signatures.json`:

  ```json
  {"signatures":[{"key":"<64 hex: public key>","signature":"<128 hex>"}]}
  ```

  Others may add signatures over the same message (a curator vouching for the map): they don't change the ID.
- **Checking.** Every signature must verify; one that doesn't is an error (the map was changed after it was
  signed). The map is **signed** when one verifies under `author.key`. An unsigned map is allowed (for trying a map
  on your own device) but flagged. The author's name `Bikar` (and the other reserved names) is flagged unless a
  maintainer key signs the map.
- **Keys.** `bikar map keygen` makes an author key (`~/.bikar/map-author.key`, 64 hex characters of the private key,
  the same format as the maintainers' moderation key). Signing a map whose `author.key` is someone else's (or
  missing) sets it to yours, which makes a new `map.json` and so a new ID.

## 7. Validation

Files come from strangers, so the app checks everything before using anything, and never runs anything from a
file. Errors refuse the file; warnings flag it. Every message says where (`routes[0].legs[5].grade`) and what to
do. `bikar map check` prints them.

**Errors:**

- The package: wrong magic or container version, truncated or trailing bytes, a duplicate or badly named entry,
  `map.json` not first, a deflate stream that's damaged or the wrong size, anything over the limits below.
- The JSON: not strict JSON (section 5), a missing field, a field of the wrong type, `format` above 1, an unknown
  `requires`.
- Hashes and signatures: a lump that's missing, not named in `world.lumps`, or whose size or SHA-256 differ; a
  signature that doesn't verify.
- Text (section 7.1) that breaks the rules; ids that aren't allowed; ids used twice.
- Geometry: counts outside the limits; points more than a quarter of the box outside it; a box under 200 m or over
  200 km.
- Routes:
  - **the loop doesn't close**: the step from the last point back to the first is over 500 m and over three times
    any other step (the points stop part of the way round);
  - the lap (its drawn length) is under 2 km or over 300 km, or the legs add up to under half or over twice it;
  - **the profile doesn't close**: the legs climb or drop more than 10 m net;
  - **too steep**: any leg, once the loop is closed, at 20% or more (the same limit the built-in maps are held
    to), or any segment of the built lap, forks included. Versions before 0.9.4 hold this at 12%, so a map with
    a leg at 12% or steeper won't open in them;
  - **forks**: out of order or overlapping, junctions under 100 m apart, the other road climbing more than 10 m more
    or less than the main road between the junctions (they must meet at the same height), or a fork the lap can't
    place;
  - a leg kind other than `road` or `sprint`; wind or street fractions out of range;
  - junction ids that aren't in the network;
  - a `city` that isn't a city lump, or no `city` on a route of a world with several city lumps.

**Warnings:** unsigned; a reserved author name without a maintainer's signature; `map.json` not canonical; fields
this version doesn't know (they're ignored, so newer map makers can add things); an unknown biome, road type,
landmark, road kind or lump kind; an `index` on a community map; legs stretched by more than 5%; a fork's other
road whose legs and drawing differ in length by more than 25%; a route step between junctions with no road; a road
end more than 25 m from its junction; network roads steeper than 15%; more than one river; names in a city lump
on the word filter.

### 7.1 Text

Names and blurbs are shown to every rider who meets the map, so they're held to the rider-name rules: Latin letters
(with accents), digits and spaces, plus a little punctuation; no links, addresses or handles; no doubled or
leading/trailing spaces; nothing on the word filter (each word, and short names whole).

| Text | Length | Punctuation allowed |
|---|---|---|
| Map and route names | 2–40 | `- ' ’ . & , ( ) !` |
| Road, street, climb, sprint, fork, region, lake and river names | 1–48 | `- ' ’ . & , ( ) /` |
| Blurbs | 0–600 | `. , ; : ! ? ' ’ " “ ” ( ) - – — / & % + °` |
| Licence and credits | 0–200 | as blurbs, and `©` |
| Author name | 2–16 | the rider-name rules exactly |

Strings inside a `city` lump (building, lake, park, bridge and station names) come from map data, not the author:
a link refuses the map, and a name on the word filter is flagged (real places trip it: Clapham Common's Cock Pond)
and shown without its name.

### 7.2 Limits

| What | Limit |
|---|---|
| Package | 24 MB; 32 entries; 40 MB unpacked |
| `map.json` | 4 MB |
| A lump | 16 MB |
| Routes | 32 |
| Route points / legs / forks | 20,000 / 2,000 / 16 |
| A fork's points / legs | 5,000 / 1,000 |
| Wind zones / streets | 32 / 1,000 |
| Landmarks / regions / hills | 256 / 64 / 256 |
| Coasts / lakes / rivers | 16 / 32 / 8, each up to 20,000 points |
| Junctions / roads / road points | 4,000 / 4,000 / 250,000 |
| A city's buildings / trees / other features | 60,000 / 200,000 / 20,000 of each |
| Lap | 2–300 km |
| Gradient | under 20% (versions before 0.9.4 refuse 12% or more) |

## 8. Lumps

A lump is a data file in the package, named in `world.lumps` as `{name, kind, sha256, bytes}`: `sha256` is the
SHA-256 of its uncompressed bytes (64 lower-case hex digits) and `bytes` its size. Lumps of a kind a reader
doesn't know are carried and ignored, with a warning. Format 1 has one kind:

**`city`** (one per map, or one per route named by the route's `city`): a city's real-world detail, from OpenStreetMap or anything like it. JSON, in the
world's metres (section 2):

| Key | Shape | Meaning |
|---|---|---|
| `lap` | number | The route's real length, metres (informational). |
| `route` | `[[x, y], …]` | The route's centreline. |
| `thames` | `[[[x, y], …], …]` | The river's water, as polygons (the name is historical; any river). |
| `thamesCentre` | `[[x, y], …]` | The river's centreline. |
| `lakes`, `greens` | `[{p: [[x, y], …], n?}]` | Lakes, and parks and gardens, as polygons with names. |
| `buildings` | `[{p, h, s, r, m?, n?, k?}]` | Footprint `p`, height `h` (m), style `s` (its number in the `styles` of the pack's building kit, `city-kit.json`: in London's, 0 stucco, 1 London brick, 2 Portland stone, 3 glass, 4 concrete, 5 church, 6 industrial brick, 7 station, 8 new apartments, 9 stone, 10 red brick and 11 stock brick offices, and in Richmond Park's also 12 dressed brick; new ones go at the end), `r` 1 for a hipped roof, `m` the height its walls start at, `n` its name, `k` *optional* its kind: 1 a house or a terrace of houses (`h` is then the eaves; the game adds a pitched roof and chimney stacks, and a storey-lower back addition behind a ten-metre main range), 2 a church (nave, tower and spire). |
| `backdrop` | `[{p, h, s, r?}]`, *optional* | The blocks behind the streets' own buildings, out to where the far view closes: footprint `p`, height `h` (m), style `s` and `r` as a building's. The game draws the nearest 6,000 to the course as plain blocks (fewer on small devices) with nothing hung on them and nothing keeping out of them, so none belongs within sight of a pavement. |
| `trees` | `[[x, y, h?, r?, k?], …]` | Trees: street trees, park trees, garden trees and the trees of woods. `h` *optional* the height (m) and `r` the crown's reach from the trunk (m); without them (or with `h` 0) the game picks a size. `k` *optional* the kind: 0 a London plane (the default), 1 another large broadleaf (lime, maple, ash), 2 a small ornamental (cherry, pear, hawthorn), 3 columnar (poplar), 4 birch, 5 conifer, 6 a heavy dark broadleaf (oak, horse chestnut, beech), 7 willow. |
| `bridges` | `[{n, k, p, ridden}]` | Bridges: name, kind, deck centreline, and whether the route crosses it. |
| `rails` | `[{p, n?, z?, b?, s?}]` | Railway lines, one per track: centreline `p`; `z` *optional*, the height of the formation (the deck, or the ground under the ballast) above the ground at each point (without it, 6.5 m everywhere); `b` 1 where it's on a bridge or viaduct; `s` 1 for a siding or yard track. The game draws brick viaducts with arches where it's high, steel spans over streets, embankments where it's low, and leaves the river crossings to the bridges. |
| `platforms` | `[{p, z, c?}]`, *optional* | Station platforms: ring `p`, the formation height `z` of the tracks beside it, `c` 1 if it's all under a roof. |
| `gardens`, `paved` | `[[[x, y], …], …]`, *optional* | Residential land (the ground behind a street's pavement is gardens) and paved land (yards, forecourts, playgrounds, car parks). |
| `footprints` | `[{k, p}]` | The footprints of hand-built landmarks (kind, polygon), so buildings keep clear of them. |
| `stations` | `[{k, n, x, y, yaw}]`, *optional* | Railway and underground stations: `k` is `tube` (an underground station's sign) or `rail` (a railway station's sign), each drawn from the map's sign kit (AGENTS.md, "City maps"; Bikar's own London plates, no operator's mark), `n` the station's name, `x`, `y` its entrance and `yaw` the way it faces (degrees). The game draws the sign with the station building. |

## 9. Versions and compatibility

- **`format`** is the major version. A reader refuses a file with a higher format ("made for a newer Bikar").
  Format 1 readers read format 1.
- **New optional fields** may be added within a format. Readers ignore fields they don't know (with a warning),
  so an older app can still load a newer map maker's file. A new field may only be added this way if ignoring it
  leaves the map riding the same.
- **Anything that changes riding** (a new leg kind, a new rule for laps) needs either a new `format` or an entry in
  `requires` that older readers will refuse. The set-lap rules themselves (section 4) belong to the app; when they
  change, `MapLap.rulesVersion` goes up and races split by version, whatever the file.
- **The container version** (1) changes only if the byte layout does.
- **A map's own versions.** Any change makes a new ID; `version` and `created` say which is newer. Riders on
  different versions of a map are on different maps.

## 10. An example

A 5 km loop by a river, with a named climb, a sprint, a fork through the middle, and a crosswind. Pretty-printed
and commented here; comments aren't JSON, and a real file is one line (`bikar map pack` writes it).

```jsonc
{
  "format": 1,
  "id": "riverside",
  "name": "Riverside Ring",
  "blurb": "A small loop by the Mill River, over Bridge Hill, with Mill Lane cutting through the middle.",
  "version": 1,
  "created": "2026-11-08",
  "author": {"name": "Jo Rider"},                     // add "key" when you sign it
  "world": {
    "box": {"origin": [0, 0], "size": 2000},          // metres: x east, y south; a 2 km square
    "terrain": {
      "base": 10,                                      // the plain, 10 m above the sea
      "hills": [{"centre": [1500, 500], "sigma": [300, 200], "height": 40}]
    },
    "regions": [
      {"name": "Mill Valley", "biome": "village", "centre": [1000, 1000], "radius": 1500},
      {"name": "Mill Woods", "biome": "forest", "centre": [400, 400], "radius": 500}
    ],
    "rivers": [{"name": "Mill River", "points": [[0, 1750], [1000, 1700], [2000, 1800]], "width": 40}]
  },
  "routes": [
    {
      "id": "ring",
      "name": "Riverside Ring",
      "scenery": ["village", "forest"],               // countryside by default; forest allowed
      "suits": ["rolling", "flat"],
      "points": [[400, 400], [1000, 300], [1600, 400], [1700, 1000],
                 [1600, 1500], [1000, 1550], [400, 1500], [300, 1000]],
      "legs": [                                         // add up to the drawn length (here 4,760 m)
        {"length": 960, "grade": 0},
        {"length": 600, "grade": 5, "name": "Bridge Hill"},   // ≥ 500 m at ≥ 2.5%: a KOM
        {"length": 600, "grade": -5},
        {"length": 300, "grade": 0, "kind": "sprint", "name": "Mill Sprint"},
        {"length": 2300, "grade": 0}
      ],
      "forks": [{
        "start": 0.6, "end": 0.85,                     // on the last flat leg: the main road climbs 0 m here
        "points": [[1000, 1000]],                      // the other road cuts through the middle
        "legs": [{"length": 750, "grade": 3, "name": "Mill Lane"}, {"length": 750, "grade": -3}],  // 0 m net too
        "name": "Mill Lane"
      }],
      "wind": [{"start": 0.6, "end": 0.8, "speed": 5, "from": 240}],
      "streets": [{"start": 0, "name": "North Road"}, {"start": 0.2, "name": "Bridge Hill"},
                  {"start": 0.45, "name": "Mill Road"}]
    }
  ]
}
```

`bikar map check` on it says what the app will ride (a 4.76 km lap with 29 m of climbing, a KOM on Bridge Hill
from 1.0 to 1.6 km, the Mill Sprint at 2.2 km, one fork, the physics hash) and that it's unsigned.

## 11. Tools

```sh
bikar map export <dir>                  # every built-in pack as a package (velora.bikarmap, london.bikarmap, richmond.bikarmap)
bikar map check --packs                 # the built-in packs as they stand: every folder, the index, ids, numbers, hashes (AGENTS.md)
bikar map check <file> [--bundled]      # validate, print routes, laps, banners, hashes and every problem
bikar map hash <file>                   # the map's ID and its lumps' SHA-256
bikar map keygen                        # an author key: ~/.bikar/map-author.key
bikar map sign <file> [--key <file>] [--countersign] [--out <file>]
bikar map unpack <file> <dir> [--pretty]    # map.json, lumps and signatures.json into a folder
bikar map pack <dir> <file>             # and back: re-saved canonically, lump hashes filled in; signatures kept if still valid
```

From Swift: `MapPackage.decode(data)` reads a package, `MapValidation.check(data:)` checks one,
`RouteDesign(file:route:id:)`, `MapFile.designs(contentHash:)` and `MapFile.rideDesigns(_:)` give the app's designs
(`BuiltInPacks` reads Bikar's own), `MapFile.export(design:)` and `MapFile.builtIns(resources:)` go the other way, and `MapPackage(file:lumps:)`, `.signed(by:)` and `.encoded()`
write one.
