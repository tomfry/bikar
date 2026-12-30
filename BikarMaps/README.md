# Bikar Maps: the guide

Bikar Maps is the Mac app for making maps for Bikar. Start from a ride you've recorded (a GPX file) and it builds the
map for you, with the roads, heights, buildings, trees and water from OpenStreetMap. Then look round it in 3D, change
anything, test-ride it with bots, and race your friends on it.

It also opens any map: Bikar's own, the examples, and maps riders send you, so you can try them before they go in the
gallery. Everything it makes is an ordinary `.bikarwad` map, as `AGENTS.md` describes, and it opens in Bikar on a
phone, an iPad or a Mac.

## Contents

- [Start here](#start-here)
- [The window](#the-window)
- [Your maps: saving, undo and the library](#your-maps-saving-undo-and-the-library)
- [New Map from GPX](#new-map-from-gpx)
- [OpenStreetMap scenery](#openstreetmap-scenery)
- [New Blank Map](#new-blank-map)
- [Plan](#plan)
- [Street View](#street-view)
- [Look](#look)
- [Check](#check)
- [Ride & Race](#ride--race)
- [Settings](#settings)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [For developers](#for-developers)

## Start here

- **Make a map from a ride:** File › New Map from GPX… (⌘N), or drop a `.gpx` file on the window.
- **Start from scratch:** File › New Blank Map… (⇧⌘N): a loop with a climb and a sprint, in the country and the look
  you choose.
- **Test a rider's map:** open their `.bikarwad` (⌘O, double-click it in Finder, or drop it on the window), then open
  **Check** for the verdict.
- **Change one of Bikar's maps:** pick it in the sidebar and click **Edit a Copy**.

The welcome screen (with no map open) has the same three ways to start, and the maps you opened last.

## The window

- **The sidebar** lists your maps (**My Maps**, kept in `~/Documents/Bikar Maps`), **Bikar's Maps** (Velora, London
  and Richmond), the **Examples** (the maps that come with Bikar, packed in `Content/ExampleMaps`: Inferno Run, Box
  Hill Circuit, Cheddar Gorge and The Blocklands; a community map in `Content/community/maps/` without a packed copy
  there is packed into the app when it's built), and **Opened Files** (maps you've opened from elsewhere, still
  there next time). Right-click a map for Rename, Duplicate, Edit a Copy, Show in Finder, Export and Move to Trash.
- **The toolbar** picks the mode (⌘1 to ⌘5):
  - **Plan**: the map from above: routes and their profiles, the country, and where things go.
  - **Street View**: the map in 3D: ride along a route or fly round it, and move what's placed.
  - **Look**: sky, light, ground, textures, models, kit and the bots.
  - **Check**: what's wrong with it, what it weighs, its files and its details.
  - **Ride & Race**: test rides, private races, signing and sharing.
- **The map's status** is always in the toolbar:
  - The check's verdict: **Checks out**, or how many errors (red) and warnings (yellow). Click it to open Check.
  - The map's **ID**, short (`#3f9a12c4`). Click it to copy the whole ID. Races know a map by its ID, which changes with
    every edit.
  - **Edit a Copy**, for a map that's read-only (Bikar's own, an example, or a rider's file).
- **The title bar** says whether your changes are saved: **Saved**, **Edited**, **Saving…**, or **Read-only**.
- **Drop** a `.bikarwad`, a map's folder or a `.gpx` file anywhere in the window to open it.

## Your maps: saving, undo and the library

- **Saving is automatic.** Every change is saved a moment after you make it, into the map's folder. File › Save (⌘S)
  saves at once.
- **Undo** (⌘Z) undoes anything, in any mode, and Redo (⇧⌘Z) does it again. The Edit menu says what it'll undo. It
  also undoes Move to Trash and Duplicate (a copy you've worked on since is kept).
- **Revert to Opened…** puts the map back as it was when you opened it (and you can undo that too).
- **Files changed by something else** (a script, a text editor) are taken in when you come back to Bikar Maps, open the
  map again, or choose **Reload from Disk**, as one step you can undo. A file changed there and here is never written
  over: Bikar Maps asks whether to **Keep Mine** or **Use the Folder's**, and puts the other in the map's `tools/kept/`
  folder. If the app quits before you've chosen, your version goes there.
- **A JSON file that doesn't read** (a stray comma) is never written over, in any mode: fix it in a text editor first
  (Check says where it goes wrong).
- **If a save doesn't work**, the window says why and it's tried again every so often. If the map's folder has been moved
  or thrown away, **Save It Again** writes the whole map back where it was.
- **If you quit (or take the map off the list) and it still can't be saved**, the whole map is kept in Bikar Maps' own
  Application Support folder, `Recovered Maps/<name> <when>/`. Bikar Maps says so when it next opens: **Open** puts it in
  My Maps, **Show in Finder** shows its files, and **Discard…** throws it away (it asks first). If it can't be kept there
  either (a full disk), Bikar Maps doesn't quit: it says why, and you can export the map somewhere else first.
- **Each map is a folder** of ordinary files (`map.json`, `theme.json`, `models/`, `textures/` and so on). Your own
  scripts and sources can live in its `tools/` folder: they're kept, but never packed into the map.
- **Export .bikarwad…** (⌘E) packs the map into one file to share, or to open in Bikar.
- **Rename…** changes the name riders see, and the map's folder to match.
- **Duplicate** (⇧⌘S) makes a copy with a name and an ID of its own. For a read-only map the same command is **Edit a
  Copy**: a copy in My Maps that's the same map until you change it.
- **Move to Trash** moves the map's folder to the Trash. Undo, or the notice's Undo button, puts it back.
- **Show in Finder** (⇧⌘R) shows the map's folder.
- **A signed map loses its signature when you change it**, because the signature is over the map's ID. Sign it again
  in Ride & Race when you're done.

## New Map from GPX

Turn a ride you've recorded, or a route you've planned, into a whole map: its real roads, its real heights, the
country round it, named climbs and sprints, ready to ride and race.

1. **Open the GPX.** File › New Map from GPX… (⌘N), then drop a `.gpx` file on the sheet or click **Choose GPX
   File…**. Dropping a `.gpx` on the window, or opening one from Finder, starts here too. Tracks (`trk`) and planned
   routes (`rte`) both work; heights (`ele`) are used if the file has them.
2. **Look it over.** The track is drawn on Apple's map, with its profile underneath and its length, climbing and shape
   (a loop, out and back, or one way). The dashed blue line is the way back to the start, if it needs one. **Choose
   Another…** swaps the file.
3. **Name it.** The track's own name is filled in; change it to anything of 2 to 40 letters. It's saved in
   `~/Documents/Bikar Maps/<name>`.
4. **Choose the way back to the start.** A lap has to come back round, so a track that doesn't end where it started
   needs a way back. The suggested one is marked.
   - **It's already a loop:** ridden as recorded; its end joins its start.
   - **Back the same way:** turn round at the end and ride the same road back (ridden both ways, it's one road). For
     a track that already goes out and back, its own way out is used both ways, so the two passes are exactly one road.
   - **Back by the shortest roads:** the shortest way back on OpenStreetMap's roads (never a motorway, and one-way
     streets the right way). It's found as soon as you choose it and drawn on the map, with its length.
   - **A straight line back:** a straight road from the end to the start. If that's steeper than 15% (11% with
     the GPX file's heights), it says so: the road is levelled to that.
5. **Choose the heights.** **From the terrain** downloads the real ground all round the route (AWS Terrain Tiles,
   no account needed) and keeps it in the map as `heights.png`: the hills you see are the real ones. **From the GPX
   file** uses the heights the file recorded, with Bikar's own country round the route; it needs no internet.
6. **Choose what comes from OpenStreetMap** (each is explained under [OpenStreetMap scenery](#openstreetmap-scenery)),
   and **Road names**: climbs and sprints are named after the roads they're on, and the ride shows the street you're
   on. A map made with any of it carries OpenStreetMap's licence (ODbL) and credit, as it must.
7. **Choose a look and the time of day.** The looks are the same as New Blank Map's; **Rider's choice** lets each
   rider pick the time and the weather.
8. **Make Map.** The bar at the foot shows each step (downloading the terrain, fitting the profile, bringing in
   OpenStreetMap…), and **Stop** stops it without leaving anything behind. The new map opens in Plan. If something
   couldn't be brought in (OpenStreetMap busy, say), the sheet says what, and the map is made without it.

What the map maker does with the track:

- **The road** is the track cleaned of GPS glitches and stops, smoothed of its wobble and simplified to the fewest
  points that keep every bend within 2 m. Where a road is ridden twice (out and back, or a stem out to a loop), the
  second pass is laid exactly on the first. The map is placed on the Earth (`world.geo`), so rides on it upload to
  Strava on the real roads.
- **The profile** is the heights along the road as the ride draws it, smoothed, and fitted with legs that add up to the
  lap and climb exactly as much as they descend. On the terrain's heights nothing is steeper than 15%; on a GPX file's
  own, which stray by metres beside a cliff, 11% (Plan can take a leg up to a map's 20%). A steeper stretch is spread
  over the road either side, half above the real ground and half below. Climbs that ease for a hairpin are still timed as
  one climb.
- **Climbs** of 500 m or more at 2.5% or more are timed (KOMs), named after their road, a waypoint at the top, or what
  they're like (The Wall, The Long Climb…). **Sprints** go on flat straights, spread round the lap: one up to the
  finish line if the lap ends on one.
- **The country** comes from OpenStreetMap's land use if you chose it, and from the heights: mountains and snow higher
  up (lower further from the equator).
- **The card** (`preview.png`) is the ground from above with the route, its climbs in red and sprints in green, and
  the profile.
- The finished map is checked by Bikar's own check before it's saved: every map made this way rides in Bikar.

From the command line, the same maker is `bikar map from-gpx`:

```
bikar map from-gpx ride.gpx ~/Documents/Bikar\ Maps/my-ride --name "My Ride" --back same --osm all --time sunset --pack
```

`--back loop|same|roads|straight` (the way back; the suggested one if left out), `--heights terrain|gpx`, `--osm
all|none|buildings,roads,trees,water,landuse,places,chart`, `--no-names`, `--author <name>`, `--time`, `--weather`,
`--music`, `--pack` (also writes the `.bikarwad`) and `--offline` (the GPX's heights, nothing downloaded). `bikar map
from-gpx help` lists them all. Downloads are kept in `~/.bikar/cache`.

## OpenStreetMap scenery

A new map from a GPX track can bring in what's round the route from OpenStreetMap. Choose the layers in the wizard;
each is made into the map's own files, so the map works anywhere, offline, like any other.

- **Buildings**: every building within about 260 m of the route, at its mapped height (or its number of storeys,
  or a height guessed from what it is and the land it stands in), with gabled or hipped roofs on houses and flat roofs
  on bigger blocks, in the colours it's tagged with or the country's own. They're models of the map (`models/osm-*.obj`),
  one for each 350 m square of the ride's world, each building standing on its own ground, with a lighter far version.
  Nothing is built on the route's own road.
- **Side roads, car parks and walls**: the roads, lanes, tracks and paths that meet the route, laid on the ground by kind
  (`models/osm-roads-*.obj`). The road you ride is Bikar's own; whatever runs along it is left out.
- **Car parks and lay-bys**, with the side roads: their tarmac or gravel, the lines between their bays, and cars standing in
  some of them (`models/osm-car.obj`).
- **Walls and hedges**, with the side roads: the ones OpenStreetMap has within 60 m of the route, at their mapped height (or
  1.1 m for a wall, 1.5 m for a hedge). One that hugs the road stands at the verge, where Bikar's own field walls do, and
  takes their place there. They open for the lanes and paths that go through.
- **Trees and woods**: Bikar's own trees where OpenStreetMap has woods, parks, orchards, tree rows and single trees,
  the kind of tree from the tags or the country (oaks and birches, pines and firs, olives and cypresses, palms).
- **Lakes and the sea**: lakes and ponds (kept 15 m off the road, a little under the ground at their shore), and the
  coast where the map reaches the sea. With the terrain's heights, the river with the most of its length in sight of the road
  too, falling with its valley.
- **Country**: woods, farmland, towns, moors and coast set each part of the map's country (its regions), so the
  route crosses from fields into forest where the real road does.
- **Town and village names**: the places along the route, for the map's villages and the drawn map's names.
- **Drawn map**: a picture of the area (roads, water, woods, buildings and the route) for the map table and the map's
  card (`chart.png`, `chart.json`).

A map with OpenStreetMap's data is licensed `ODbL-1.0` and credits "Map data © OpenStreetMap contributors (ODbL).": the
maker sets both. Everything stays within the map format's limits (at most 100 of the 128 models, a model's triangles,
the placements), nearest the road first. On a long route through towns there are more squares of buildings than a map
may have models: the busiest squares get their own, and the buildings by the road in the rest stand in as plain stock
blocks, turned and sized to fit (`models/osm-block-*`, `osm-house-*`, laid out by `scenes/osm-town-*.json`).

Bikar's own country would otherwise put its cottages, town blocks and trees among the real buildings, so the map keeps
them off: an invisible model, `osm-clear`, placed with a `clear` circle wherever there are buildings, and along the town
roads' verges (not over the road itself, so the lamps, pavements and crowds stay; only where a road turns back on
itself, at the end of an out-and-back, does a verge's circle reach it). Plan hides these.

OpenStreetMap's data comes from the public Overpass servers, which are free and shared by everyone: Bikar Maps asks
politely (a server at most once a second, waiting longer after each busy reply, trying the next server, and leaving one
that says when to come back alone until then, or for two minutes if it says longer). It sends only the places it's asking
about and "Bikar Maps", never your name or the map's. It keeps every answer for 30 days in its cache (in the app's own
Caches folder; `bikar map from-gpx` keeps them in `~/.bikar/cache/osm`), so making the same place again soon asks the
servers nothing. The window says how old the data is, as you make the map and when it's made. A map takes a few minutes the first
time, and longer when the servers are busy: the progress line says when it's waiting for one ("OpenStreetMap's server
is busy … asking another"). A server that hasn't answered within 200 s is given up on for the next. One that says there's no road by a stretch of the route is checked with a second, and believed
if they agree (a straight line back over a lake).

## New Blank Map

File › New Blank Map… (⇧⌘N) makes the map `bikar map new` makes: a loop of about 2.7 km with a named climb and a
sprint, whose legs already add up to its drawn length.

- **Name**: what riders see. The map's folder and ID are made from it.
- **Country**: what the land round the road is like: countryside, green fields, coast, forest, mountains, snow,
  desert, city, a neon grid, or Mars.
- **Look**: the time of day, the weather and the sky: Rider's choice (the rider picks), Sunny day, Sunrise, Golden
  hour, Misty morning, Rain, Night, Neon night, Red planet, Hell, or Pixel retro. Look mode offers the same looks, and
  every setting behind them.

The new map opens in Plan, with your name (from Settings) as its author.

## Plan

The map from above: draw and change its routes and their profiles, the country round them, what's placed on it and
where its zones are. The map fills the middle, the **profile** of the route you're working on is under it, and the
**inspector** on the right shows the fields of whatever you've selected (with nothing selected, the map's world and
its routes).

**Moving round the map.** Drag empty ground, or scroll with two fingers, to move it. Pinch, use a mouse's wheel, or
hold ⌘ while you scroll to zoom (⌘= and ⌘-; ⌘0 shows the whole map). Double-click empty ground to zoom in there
(⌥ to zoom out). The map is always north up, with a scale bar in its corner.

**Under the map** (the button in the bar over it) is one of:
- **Apple Map** or **Satellite**, for a map placed on the Earth (`world.geo`): the real place, to draw your roads on.
  It's only shown here: nothing of Apple's goes into your map. A made-up place at sea (Velora) shows nothing but
  ocean, so Plan goes on to the next.
- **The Map's Drawn Picture**: its `chart.json` picture.
- **Ground Heights**: its `heights.png`, shaded, the sea in blues.
- **Plain Country**: the land coloured by its regions' biomes.

**Strength** fades it so your drawing stands out. **Show** chooses what the map shows: regions, hills, water,
villages, the road network, placed models, zones, the other routes and the names. **Trees and OpenStreetMap
Scenery** (the trees, the squares of buildings and side roads a map made from OpenStreetMap places by the thousand)
starts hidden on such a map; shown, its trees are small green dots. Names that would run into each other are left
out, the most important (the start, the climbs, the villages) first.

**Routes.** Pick the route to work on in the bar (or click it). It's drawn thick, with arrows the way it's ridden, a
chequered **start line**, its **forks** dashed beside it, and its named climbs (red) and sprints (green) under it.
- **Drag a point** to move it. Points show when the route is selected, or when you're close enough in.
- **Click the road** of the selected route to add a point there (a **+** shows where), or drag the road to pull a
  new point out.
- **Delete** removes the selected point, and the arrow keys nudge it a metre (⇧ for ten).
- The bar says the **lap**, drawn as it is, with a green tick when the legs add up to it (within 5%), or how far
  they're out.
- The inspector has the route's name, id (changing it takes its placements and zones along), its blurb, where its
  **start line** is, its start height, its **scenery**, and its forks: **Add a Fork** puts a second road beside the
  lap from the selected point, climbing as much as the main road between the junctions. **Duplicate**, **Ride It
  the Other Way** and **Delete** are there too.

**The profile.** The chart shows the lap's heights as it's ridden, each leg coloured by its gradient. **Drag a leg up
or down** to change its gradient; click one to find it in the table and on the map (and point at the chart to see
where you are on the road). In the table, type a leg's length and gradient, **name a leg** to make it a climb, click
its flag to make it a sprint, and split, join or delete it from its **…** menu. A route with forks picks which road's
profile to show: a fork's other road has **Match the Main Road** in place of Balance Climbing, since it must climb
what the main road does between the junctions. The three checks are always shown, each with its fix:
- **Fit Legs to the Drawn Length**: stretches every leg by the same share so they add up to the road as drawn.
- **Balance Climbing**: the lap must climb as much as it descends; this eases the bigger side to match the other.
- **Keep Under 20%**: eases any leg over 19.5% and gives the height it loses to the legs beside it.

**The country.** Regions (circles of a biome: drag the middle to move, the edge handle to resize, pick the biome and
its feel in the inspector), hills (drag the top; the two handles stretch it each way; a negative height makes a
hollow), lakes (drag their shore's points, click their edge to add one; level, bank, depth and a shore colour in the
inspector), coasts (the same) and villages (the middle, the reach and the square).

**Placed models.** A model placed **at a spot** is a dot with a tick the way it faces: drag it to move it, drag the
round handle (or ⌥-drag the dot) to turn it, with ⇧ for steps of 15°. **Along a road** is a dotted line beside the
road on its side, with its copies where they'd stand: drag its square handles along the road to change where it starts
and ends. **Scattered** is a circle: drag its middle and its edge. The inspector has every field, including changing
the model and how it's placed.

**Zones** are coloured stretches along their route: select one and drag its square handles along the road. Its look
is set in Look (**Edit Its Look in Look…**).

**Adding.** **Add** in the bar (or the Plan menu, or right-click the map): **Model…** opens a list of the map's own
models and scenes and all of Bikar's (search it), and asks how to place it (one here, along a road, or scattered);
then click the map. **Region**, **Hill**, **Lake**, **Village**, **Zone** (click a route) and **Route** (a new loop
round where you click) work the same way. Hold ⇧ as you click to place more than one; Esc stops. A model chosen in
Look with **Place on the Map** arrives here ready to click.

**Right-click** anything for what you can do with it: add a point or a zone on a road, duplicate or delete, and
**Show in Street View**, which opens Street View looking at that spot (riding the route there, if it's on one).
Everything undoes (⌘Z), one step per change: a drag is one step.

Bikar's own maps and files you've opened are read-only: Plan shows them, and **Edit a Copy** makes one you can change.

| Keys | What it does |
|---|---|
| Delete | Delete the selected point or thing |
| Esc | Stop adding; or select nothing |
| Arrow keys | Nudge the selection 1 m (⇧: 10 m); with nothing selected, move the map |
| ⌘= / ⌘- / ⌘0 | Zoom in, zoom out, show the whole map |
| ⇧⌘M | Add a model… |
| ⌥⌘P / ⌥⌘I | Show or hide the profile, the inspector |
| ⇧ while placing | Place another |
| ⌥-drag | Turn a placed model |

## Street View

The map in 3D, exactly as Bikar draws it: Street View builds the world with Bikar's own world builder from the map as
it is now (not a copy you added to Bikar), so what you see is what riders will ride through. Change something in
another mode and it's there when you come back.

**Three ways to look round**, along the top:

- **Ride Along**: a rider's eye on the road, anywhere round the lap. Drag the slider, or press ← and → to step along
  (hold them to roll; Shift rolls faster), and **Play** (Space) to roll at the speed you pick. Drag to look round. The
  bar under the view says how far round the lap you are, the gradient there, and the climb or sprint you're on. Ride
  through a zone and its sky, light, fog and music change as they will in a ride; ride into an indoor stretch and its
  lamps come on.
- **Fly**: go anywhere. W A S D move you, Q and E down and up, hold Shift to go faster, ↑ ↓ ← → move and turn too, and
  drag to look round. The scroll wheel moves you along the way you're looking.
- **Orbit**: an overview, going round a point on the ground. Drag to go round and tilt, scroll (or pinch) to come
  nearer or go further, and W A S D to move the point across the map.

Switching between them keeps where you are: Fly starts from where you were riding, Ride Along from the road nearest
where you were flying.

**The time of day and the weather** menus show the map at sunrise, by day, at sunset or at night, and in the dry or
the rain. They're only for looking: they don't change the map. **Map's Own Time** is the time the map's theme sets (or
day, if it leaves the rider to choose). A time of day changes at once; the weather builds the world again.

**The route** menu (on a map with more than one) picks which route's world to build. Each route has a world of its
own, as it does in Bikar.

**Changing what's placed** (your own maps; Bikar's maps and opened files are read-only, with **Edit a Copy** to make
one of yours):

- **Click** a model to select it: a yellow box shows round it (round every copy, for one placed along the road or
  scattered) and the inspector on the right shows what it is, where, and how it's turned and sized. Where one thing
  stands in another (a sign on a gateway), the click picks the smaller; click again for the next. Click the ground to
  select nothing. **Look at It** in the inspector flies to where you can see it.
- **Drag** a selected model to move it across the ground; **⌥-drag** it to turn it. You see it where it's going; let
  go and it's moved. **[** and **]** turn it 15° at a time; **⌫** deletes it. Only models placed at a spot move this
  way: ones placed along the road or scattered move in Plan.
- **Add Model** (top right) chooses a model, one of the map's own, its scenes, or Bikar's own by kind, then a click
  on the ground places it there, facing north ([ and ] turn it first; Esc cancels). Look's **Place on the map** comes
  here the same way.
- **Right-click** a model to turn it, duplicate it, delete it or show it in Plan; right-click the ground to **Add Model
  Here**, **Ride from Here**, **Orbit Around Here**, **Fly Here** or **Show in Plan**.
- The inspector types exact numbers: where it stands (metres east and south), its turn, scale, lift, and how far round
  it Bikar's own trees, rocks, houses and crowd keep off (**Clear round**).

Every change is written to `props.json` as one step: ⌘Z undoes it.

**Building the world.** The first time takes a moment (a few seconds for a big map like Velora), with what it's doing
under a spinner. After a change only what changed is built again: the models when you move, add or delete one, just
the sky when only the theme's sky, sun, light, fog or time changed, otherwise the whole world, which builds behind the
one on screen and takes its place when it's ready (**Cancel** keeps the old one). **Rebuild** (⌥⌘R) builds it all
again from the map's files.

**From other modes:** Plan's **Show in Street View** rides along to that point of the lap, or flies to look at the
spot; Check's **Ride it in Street View** does the same. Look's live preview is Street View's world, seen from the
saddle at the zone you're editing, in the map's own time of day.

| Keys (in the 3D view) | What it does |
|---|---|
| W A S D | Fly: move. Ride Along: S and W roll back and on, A and D look left and right. Orbit: move the point you go round |
| Q / E | Fly: down and up. Orbit: further and nearer |
| Shift | Faster |
| ← / → | Ride Along: step back and on (hold to roll). Fly and Orbit: turn |
| ↑ / ↓ | Forward and back |
| Space | Ride Along: play or stop |
| ⌫ | Delete the selected model |
| [ / ] | Turn the selected model (or the one you're placing) 15° |
| ⌥-drag | Turn the selected model |
| Esc | Stop placing, or select nothing |
| ⌥⌘R | Rebuild the world |

## Look

How the map looks, and who rides it. The list down the side has its parts: **Theme**, **Zones**, **Textures** and
**Materials**; **Models**, **Your Models** and **Bikar's Models**; **Skins** and **Cast**. Every change shows at once, is saved a
moment later, and undoes with ⌘Z. A map that's read-only (Bikar's own, or a file you opened) shows everything but
changes nothing: **Edit a Copy** in its banner makes it yours.

- **Theme**: the whole map's sky, sun (at night, the moon), ambient light, fog, ground, road, water and music, the
  time of day and the weather (or the rider's choice), pixel art, the ground built of blocks, the map's own trees
  and rocks in place of Bikar's, and the kit riders wear here.
  - Every field shows what Bikar draws without it, dimmed ("from the country"). Change it and it's the map's own;
    the round arrow beside it gives it back to Bikar.
  - **Presets** along the top lay a ready-made look over the theme (Sunny day, Golden hour, Night, Rain, Hell and
    the rest, the same as New Blank Map's), keeping its textures, zones and kit. **Clear the Look** takes them all off.
  - **Preview**: **The map in 3D** is Street View's world from the start line, a moment after each change; **Quick
    look** draws the theme at once on a test road, with Bikar's trees and a rider in the kit you wear here.
- **Zones**: stretches of a route with a look of their own. Each route's lap is a bar with its zones on it. Pick a
  zone for its route, where it starts and ends (a share of the lap, with the kilometres), how long its edges blend,
  **Indoors** (its light, lamps, ceiling and walls) and a **Gate** at its edges, then its look: the same fields as the
  theme's, dimmed where it leaves the outside's as they are. The presets work on a zone too, and the preview stands in
  the middle of it. Where zones overlap the later one wins: the arrows move one up or down. Right-click to
  duplicate or delete.
- **Textures**: every picture as a grid, with the budget they take (64 MB once decoded, 128 files). Drop PNG or JPEG
  files on the grid, or **Add Pictures…**: Look fits each to the rules (square, 16 to 1,024 px a side in powers of
  two; the ground's up to 2,048; a sky picture a strip round the horizon), crops or squashes one that isn't square,
  and can make it pixel art (fewer, bigger pixels and fewer colours, with Pixel art turned on for the map). The
  picture's panel says where the map uses it (click one to go there), and has **Replace…**, **Rename…** (everything
  naming it follows), **Make Pixel Art…** and **Delete**.
- **Materials**: materials.json, what each `usemtl` name in the models means: its colour, texture, glow, roughness,
  both sides, or a building material (brick, slate, ashlar…). Names the models use that the file hasn't got are
  listed apart, with **Add**. Tints (`paint`, `clothes`…) and the game's own looks (`sway`, `windows`, `halo`…) say
  what they do. **Give One Model Its Own…** makes a `model/material` copy for one model.
- **Models**: the map's own models with their triangles (full, far, mid and distant) against the limits, on a
  turntable (drag to turn, scroll to zoom; **Night** shows what glows) at any of their versions, with their size,
  tints, parts, materials and where the map places them.
  - **Import** (+, or drop files): choose a model's OBJ with its `.far`, `.mid`, `.distant` and `.hi` versions and its
    `.mtl`, and they come in as one model, read as the ride reads them, with the `.mtl`'s colours offered as
    materials. **Add a Lighter Version…** adds a far version to one already there, **Replace…** puts another OBJ in its
    place under the same name, and **Rename…** renames it everywhere the map names it (its bakes for routes too).
  - **Place on the Map** hands it to Plan or Street View: click where it goes.
  - **Add to Your Models** copies it (every version, its materials and their textures) to Your Models, for Bikar
    Models and your other maps; **Update Your Models' Copy** puts this version in place of the one there.
- **Your Models**: the models in `~/Documents/Bikar Models`, the folder Bikar Models shares (laid out as a map's:
  `models/`, `materials.json`, `textures/`). It's read again every second or so, so a model copied there in Bikar
  Models, or saved there from Blender, shows up and reloads on its turntable at once. **Copy into This Map** makes it
  the map's own, with its materials and textures (under a new name if the map has one of that name); for one the map
  has, **Update the Map's Copy** puts the new version in its place, wherever the map places it. A map carries its
  copies, as it carries all its models, so they go to riders with it (a `.bikarwad`, or the gallery).
- **Bikar's Models**: every model that comes with Bikar, by kind, with a search. **Place on the Map** places it as
  `base:<name>`; **Copy into This Map** makes it the map's own (with its materials, every field of them), to change.
- **Skins**: the map's rider kits. Name (with the name filter's verdict), jersey design, every colour (the trim,
  helmet, shorts, socks, shoes, bike and skin dimmed where they're Bikar's), the jersey's **Art** and **Tint**
  pictures, **Armour** by part with its triangles against the limits, and **Riders wear it on this map**. Beside it,
  Bikar's rider wears it on a turntable, armour and all, and the jersey's picture is laid flat.
- **Cast**: the bots who ride the map, in the order they join a ride (the arrows reorder them): name, emoji, ID,
  skin, specialty, personality, strength (1 is your match), aggression and chattiness, a bio, and lines of their own
  for each moment of a race. Every piece of text has the filter's verdict beside it, as the map's check will judge
  it. **The crowd** (under Spectators) is crowds.json: who the spectators are, country by country, how many wave a
  flag and how much they vary in size.

Look opens straight to the right place from Check's **Show** on an issue (a zone, a texture, a model, a skin, a rider).

## Check

Is the map ready to ride? Check says so across the top, always: **Ready to ride** in green, or **Not ready to ride**
in red with what stops it (errors in Bikar's check, text the name filter refuses). Beside it, whether the **Map
gallery** could list it. Click any line of the verdict to go where it's explained. Under it, six tabs:

- **Overview**: the map's card, name, author, version and licence; its **ID** (what races, ratings and hiding know it
  by: change any file and it's a new ID), with **Copy**; its **signatures** (**Checked by Bikar**, **Signed by**
  its author, or **Unsigned**, with each key that signed it); its size and what's in it; and each **route**, drawn
  from above, with its lap, climbing, profile, climbs and sprints, and buttons to show it in Plan, ride it in Street
  View or test-ride it.
- **Review**: how you test a rider's map before it goes anywhere. A map file you open starts here.
  - **The checklist**: Bikar's check, the text, the pictures, the models, a test ride, the gallery's rule (a route of
    5 km or more), the signature and the size. Tick **I've looked at every picture**, **I've looked at the models**
    and **I've ridden it** as you go: the ticks are kept for this exact map (by its ID), so a changed map is looked at
    afresh. **Copy Review** copies the verdict, the errors and the text the filter refuses, to send to the map's maker.
  - **Pictures**: every picture in the map in a grid (the card, the drawn map, the textures, the billboards' pictures
    and the ground's heights), with its size and what uses it; a texture nothing uses is marked. Click one to see it
    larger; right-click for its file or Look.
  - **Text**: every name, blurb, bio and bot line a rider could read, from every file, grouped (the map, each route,
    the world, each bot, the skins, the signs…), each with the name filter's verdict: **passes** (green), **refused**
    (red: a word Bikar doesn't allow, or a link), or breaks a rule of its kind (orange: too long, characters that
    aren't allowed). Ids and names riders never read (a model's, a file's) are listed too if they hold a word the filter
    refuses. Search it, or tick **Only problems**. The button at the end of a row goes where that text is edited.
- **Issues**: everything Bikar's check found, by file, errors first. Search them, show only errors or warnings, and
  **Copy All** (as `bikar map check` prints them). Each has a button that goes where it's fixed: a route's leg or point
  in **Plan**, a placement selected in Plan, the theme, a zone, a texture, a model, a skin or the cast in **Look**,
  the signature in **Ride & Race**, the name or blurb in **Details**, and anything else in **Files**.
  - A model that stands sunk into the ground or floats over it wherever the map places it (its lowest point well under
    or over its origin) has **Put Its Feet on the Ground**: one click moves it, and its lighter versions by the same
    amount, so its lowest point is at its origin, as one step you can undo. Look's model panel has the same button.
- **Budgets**: a bar for each of Bikar's limits (the file, its files, models, the largest model and lighter version,
  textures and their memory, placements, copies placed, scenes, skins, the cast, materials), green, orange past
  four-fifths, red over. **Submit from Bikar** shows whether it's small enough (4 MB) for Bikar's own **Submit to
  gallery**; bigger maps come by email.
- **Files**: every file of the map, by folder, with its size and any issues in it. Pick one to look inside: a picture
  as it is, a JSON file's text, a model's size, parts and materials and its text.
- **Details**: the map's name, blurb, author, version, licence and credits, checked as you type with the same rules as
  Bikar's check. A change is kept when you press Return or leave the field, and ⌘Z undoes it. **New Version** adds
  one to the version (do it each time you share a changed map). **Choose** offers the usual licences; a map of a real
  place offers **Use OpenStreetMap's** licence and credit. Changing a signed map takes its signatures off: sign it
  again in Ride & Race. Bikar's own maps and files you've opened are read-only: **Edit a Copy** makes one of yours.

**Testing a rider's map**, step by step: open its `.bikarwad` (⌘O, or drop it on the window), go to Check (⌘4), and
read the verdict. On **Review**, look at every picture and read the text the filter flags (and skim the rest: the
filter can't catch everything); look at its models in Look; ride it in Ride & Race. Tick each as you go. **Ready to
ride**, with every box ticked, is a map you can sign. Check remembers its tab and what it worked out while you're in
another mode.

## Ride & Race

Ride the map in Bikar's own ride screen, race friends on it, and sign and share it. Three tabs along the top:
**Test Ride**, **Private Race** and **Sign & Share**.

### Test Ride

Ride the map exactly as riders will: in Bikar's ride screen, with the map's own cast as the bots.

1. Pick the **route**, and where round the lap to **start** (the slider, or **Start Where Plan Is Looking** after
   you've picked a spot in Plan).
2. Pick **Just ride** (for so many minutes) or **Race** (laps, and how it's won), the **speed**, and how many
   **bots** ride with you. A map with a `cast.json` brings its own riders, in the cast's order; one without has
   Bikar's.
3. Choose where the **power** comes from:
   - **Simulated rider**, for riding with no trainer: **Autopilot** rides each stretch at the power Bikar asks of a
     rider with your **threshold** (harder up the climbs, easier down them), and **Steady watts** holds the power you
     set. While you ride, ↑ and ↓ change the steady watts by 10 W (on the autopilot they're Bikar's Harder and Easier).
   - **Smart trainer**: **Find Trainers** looks for one over Bluetooth; **Connect** it, and ride.
4. **Start Test Ride** (⌘R). The map is checked first: Bikar rides only a map with no errors. Then the ride screen
   fills the window, with a panel beside it:
   - the **3D view's frame rate**, the average and longest time between frames, and the ride's lowest so far
     (**SceneKit statistics** lays SceneKit's own counters over the view);
   - the **speed**: 1×, 2× or 4× (⌥⌘1 to ⌥⌘3). Ride time runs that much faster than the clock, riders, physics
     and the day with it, so a 20-minute lap takes 5;
   - **Skip 500 m** (⌘]) and **Skip 2 km**, to ride on at once to further round the lap;
   - the power, and what you're riding: speed, distance, lap, time, place and gradient.
5. **End Test Ride** (⌘.) when you've seen enough. Test rides are never saved. The card under the setup then says
   how it went, with the 3D view's frame rate over the whole ride.

The map is ridden as it was when you pressed Start: change it meanwhile and the change comes in on the next ride.
Leaving Ride & Race ends the ride. Riders' voices stay off here (they'd download a voice model); the soundtrack and the
crowd can be turned off in **Light and sound**.

### Private Race

Race friends on the map. They join from Bikar on their phones, exactly as for a race made in Bikar.

1. Pick the **route**, the **kind of race** and the **laps**.
2. Pick **the start**: when everyone in the pen is ready, when so many riders have joined, or at a set time. A code
   that waits for its riders works for three hours.
3. Give a **download address** if you've put the map's `.bikarwad` on the web (it must start with https://), or leave
   it empty: friends without the map then need its file from you.
4. **Make the Code**. You get:
   - the **QR code**: riders scan it with their phone's camera and it opens the race in Bikar (right-click it to copy
     it);
   - the **code**, to type into Bikar's Private race page, and the **link** for messages (**Copy Code**, **Copy
     Link**);
   - **Share…**: the message with the link and code, the QR code and the map's file (to Messages, Mail and the rest);
   - **AirDrop the Map…**: just the `.bikarwad`, to a phone nearby, which then scans the QR code;
   - **Open Map in Bikar** and **Open Race in Bikar**, to add the map to Bikar on this Mac and join from there.

The code names this version of the map by its ID. Change the map and it's a new map with a new ID: make a new code
and share the new file, or your friends will be riding another map.

On Bikar's own maps a race goes by the route's network number, so every rider already has the map.

**Public races.** Only maps checked by Bikar (signed by Bikar's maintainers) can be in public races. Bikar Maps makes
private races only: they're never on the public calendar and earn no category points. Each tab shows where your map
stands.

### Sign & Share

- **Signature**: whether the map is unsigned, signed by you, signed by someone else, changed since it was signed, or
  checked by Bikar.
  - **Sign with Your Key** puts your key in map.json as the author's and signs it, as `bikar map sign` does. The map
    gets a new ID, and any change afterwards needs signing again. Undo takes it back.
  - No key yet? **Make My Key** (kept in your Keychain), or import the one `bikar map keygen` made in **Settings…**.
  - Bikar's own maps and opened files are read-only: **Edit a Copy** first.
- **Share the map**: its ID and file size; **Export .bikarwad…** (⌘E), **Share…** (AirDrop it to your phone, or send
  it), and **Open in Bikar** on this Mac.
- **Map gallery**: the gallery's requirements, ticked off (a route of 5 km or more, no errors, signed by you, small
  enough to send). Sending a map from the app to the gallery's queue isn't open yet, so **Email to Bikar…** writes an
  email to support@bikar.app with the file attached (or opens the share menu, with the address copied, if Mail isn't
  set up). You can also open a pull request adding the map under `Content/community/maps/` in Bikar's repository.

| Keys | What it does |
|---|---|
| ⌘R | Start Test Ride |
| ⌘. | End Test Ride |
| ↑ / ↓ | While riding: steady watts up or down 10 W (or Bikar's Harder and Easier) |
| ⌥⌘1 to ⌥⌘3 | Speed 1×, 2×, 4× |
| ⌘] | Skip ahead 500 m |

## Settings

Bikar Maps › Settings… (⌘,):

- **Author**: your name as a map's author (2–16 characters, a rider-style name). New maps are made with it.
- **Signing Key**: the key you sign your maps with, so riders see them as yours.
  - **Make My Key** makes one and keeps it in your Keychain. (A build of the app signed only to run on this Mac,
    without a developer team, can't use the Keychain: it keeps the key in its own private folder instead, readable
    only by you, and moves it into the Keychain once a build can.) It's never put in a map.
  - If the Keychain is locked, or won't let the app in, it says your key couldn't be read, with **Try Again**: it never
    makes a new key in place of one it can't read.
  - **Export Key File…** saves it as a file, to keep a copy somewhere safe, or to sign from the command line with
    `bikar map sign --key <file>`.
  - **Import Key File…** uses a key made by `bikar map keygen` instead.
  - **Delete Key…** forgets it. Maps you've signed stay signed.
- **Library**: where your maps are kept, with a button to show the folder in Finder.

Only maps checked by Bikar (signed by its maintainer) can be in public races. Any map, signed or not, can be in a
private race.

## Keyboard shortcuts

| Keys | What it does |
|---|---|
| ⌘N | New Map from GPX… |
| ⇧⌘N | New Blank Map… |
| ⌘O | Open… (a `.bikarwad`, a map's folder or a `.gpx` file) |
| ⌘S | Save now (changes save by themselves a moment after you make them) |
| ⇧⌘S | Duplicate (Edit a Copy, for a read-only map) |
| ⌘E | Export .bikarwad… |
| ⇧⌘R | Show in Finder |
| ⌘Z / ⇧⌘Z | Undo / Redo |
| ⌘1 to ⌘5 | Plan, Street View, Look, Check, Ride & Race |
| ⌘, | Settings |

Each mode adds its own: they're in its section above, and in the menus.

## For developers

- **Build:** the `BikarMaps` scheme in `Bikar.xcodeproj` (set up as `CONTRIBUTING.md` says, submodules and all, and
  run `xcodegen generate` first), for **My Mac (Mac Catalyst)**. It compiles only `BikarMaps/` and links Bikar's own
  code, the `BikarApp` package (`BikarApp`, what the app does, and `BikarUI`, its screens), with Bikar's resources
  beside it, so a map looks and rides here exactly as in Bikar. At launch it sets `AppConfiguration.addsBundledMaps`
  off: the maps that come with Bikar don't join yours.
- **Tests:** the same scheme's tests (`BikarMapsTests`, Swift Testing). Every test run launches the app with
  `-bikar-mute`. A test run opens an app with an empty window (`App/TestHost.swift`): it never opens your maps, your
  opened files' bookmarks, your settings or the kept maps. It still runs in the app's own sandbox container; for one
  of its own, give `xcodebuild` another ID, `BIKAR_BUNDLE_ID=org.example.tests`.
- **Pictures of rarely seen screens** (the kept maps, their questions, how old OpenStreetMap's data is), light and
  dark: `TEST_RUNNER_BIKAR_MAPS_SHOTS=1 xcodebuild test … -resultBundlePath <file>`, then `xcrun xcresulttool export
  attachments --path <file> --output-path <folder>` (`BikarMapsTests/ScreenShots.swift`).
- **Sandbox:** the app is sandboxed. `~/Documents/Bikar Maps` is let in by name; anything else is opened through the
  Open panel or a drop, and remembered with a security-scoped bookmark.
- **The icon** is drawn by `Tools/icons/maps-icon.swift`; `Tools/icons/make-maps-icon.sh` writes every size into
  `BikarMaps/Assets.xcassets`.
- **Launch flags** (for screenshots and checks; pass `-bikar-mute` too):

| Flag | What it does |
|---|---|
| `-maps-open <what>` | Opens a map: `builtin:<pack>`, `example:<name>`, a folder under `~/Documents/Bikar Maps`, or a path |
| `-maps-mode <mode>` | `plan`, `street`, `look`, `check` or `ride` |
| `-maps-route <id>` | The route to work on |
| `-maps-sheet <sheet>` | Opens `new` (New Blank Map), `gpx` (New Map from GPX), `settings` or `open` |
| `-maps-notice <text>` | Shows a notice at the foot of the window |
| `-maps-rename YES` | Starts renaming the open map |
| `-maps-new-name <name>`, `-maps-new-country <id>`, `-maps-new-look <id>` | Fill in New Blank Map (with `-maps-sheet new`): the name, the country (`countryside`, `green`, `coast`, `forest`, `alpine`, `snow`, `desert`, `city`, `grid`, `mars`) and the look (`LookPreset`'s id) |
| `-maps-new-create YES` | Makes that blank map at once (it opens in Plan) |
| `-maps-open <file.gpx>` | Opens New Map from GPX with that track read (the file must be under `~/Documents/Bikar Maps`, the sandbox's door) |
| `-maps-gpx-back <way>` | The wizard's way back: `loop`, `same`, `roads` or `straight` |
| `-maps-gpx-heights <source>` | The wizard's heights: `terrain` or `gpx` |
| `-maps-gpx-look <id>` / `-maps-gpx-time <time>` / `-maps-gpx-name <name>` | The wizard's look (`LookPreset` id), time of day and name |
| `-maps-gpx-osm <layers>` / `-maps-gpx-names YES\|NO` | The wizard's OpenStreetMap layers (`all`, `none`, or `buildings,trees,…`) and road names |
| `-maps-gpx-make YES` | Makes the map straight away (for screenshots of the progress) |
| `-maps-ride-tab <tab>` | Ride & Race's tab: `ride`, `race` or `share` |
| `-maps-ride-start` | Starts a test ride on the simulated rider (with `-maps-ride-speed 1\|2\|4`, `-maps-ride-bots <n>`, `-maps-ride-at <fraction of the lap>`, `-maps-ride-style steady\|autopilot`, `-maps-ride-end <seconds>` to end it again) |
| `-maps-ride-power <power>` | The test ride's power: `simulated` or `trainer` |
| `-maps-ride-press <n>` | Presses ↑ n times (↓ if negative) 15 s into a `-maps-ride-start` ride |
| `-maps-ride-scroll <part>` | Scrolls the Test Ride setup to `power` or `look` |
| `-maps-test-key <64 hex>` | Debug builds: signs with this throwaway key instead of yours (the Keychain is never touched); with `-maps-sign-now`, Sign & Share signs the open map at once |
| `-maps-race-make` | Makes a race's code on the Private Race tab (and `-maps-race-share` opens its share menu) |
| `-maps-check-tab <tab>` | Check's tab: `overview`, `review`, `issues`, `budgets`, `files` or `details` |
| `-maps-check-file <path>` | The file Check's Files tab shows (`map.json`, `textures/lava.png`) |
| `-maps-check-scroll <part>` | Scrolls Check's Review tab to its `pictures` or its `text` |
| `-maps-check-problems YES` | Review's text list shows only what the filter refuses or a rule breaks |
| `-maps-look-tab <tab>` | Look's tab: `theme`, `zones`, `textures`, `materials`, `models`, `catalogue`, `skins` or `cast` |
| `-maps-look-select <what>` | What Look selects in it: a zone's or rider's number, a texture's, model's or skin's name, or `crowd` |
| `-maps-look-preview quick` | Look's preview shows the quick look rather than the map in 3D |
| `-maps-look-preset <id>` | Lays one of the presets (`hell`, `night`, `golden-hour`…) over the theme when Theme opens |
| `-maps-look-import <path>` | Opens Look's import sheet with a picture (on Textures) or an OBJ and the versions and .mtl beside it (on Models) |
| `-maps-look-pixel YES` | With `-maps-look-import`, the picture's sheet starts with Make It Pixel Art on |
| `-maps-look-place <ref>` | Look's Place on the Map with a model (`base:tractor`, or the map's own), into Plan (or Street View with `-maps-look-place-in street`) |
| `-maps-plan-select <what>` | What Plan selects: `route:0`, `point:0:3`, `fork:0:0`, `region:1`, `hill:0`, `lake:2`, `coast:0`, `village:0`, `placement:4` or `zone:1` |
| `-maps-plan-look <x,y[,metres]>` | Plan looks at a spot of the map (metres east, south), so many metres across |
| `-maps-plan-underlay <kind>` | What's under Plan's map: `appleMap`, `satellite`, `chart`, `terrain` or `plain` |
| `-maps-plan-leg <n>` | Selects a leg in Plan's profile |
| `-maps-plan-add <what>` | Starts adding a `region`, `hill`, `lake`, `village`, `zone` or `route` |
| `-maps-plan-picker YES` | Opens Plan's model picker |
| `-maps-street-cam <how>` | Street View's camera: `ride`, `fly` or `orbit` |
| `-maps-street-lap <fraction>` | Street View rides along to that fraction of the lap (0–1) |
| `-maps-street-look <degrees>` | Riding along, looks that far round from up the road (90 is to the right) |
| `-maps-street-orbit <metres>` | Orbiting, that far from the point it goes round |
| `-maps-street-time <time>` | Street View's time of day: `sunrise`, `day`, `sunset` or `night` |
| `-maps-street-weather <weather>` | Street View's weather: `clear` or `rain` |
| `-maps-street-select <n>` | Selects props.json's placement number `n` (from 0) in Street View |
| `-maps-street-place <model>` | Starts placing a model (`base:pickup`, or one of the map's) with the next click |
| `-maps-street-script "<steps>"` | Acts in Street View as the pointer and keys do, once the world's up, a step every 1.5 s, logging each (`click x y`, `drag x y x y [opt]`, `right x y`, `hover x y`, `key <name>`, `hold <name> <s>`, `scroll x y dy`, `theme <path> <JSON>`, `wait <s>`; x and y are fractions of the view) |
| `-maps-street-log YES` | Logs what Street View builds and why |

<!-- Each mode adds its own flags to this table. -->
