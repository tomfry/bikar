# How Velora's island is made

Velora is a made-up island, and its ground, shores, lakes, roads and courses come from one pipeline in the content
repository: `Content/tools/velora/natural/`. Its ideas are drawn from how real coasts, lakes and mountain roads form. This
is what each step does and the rules the result keeps. AGENTS.md has the map format it writes ("The ground's heights",
"Bikar's own maps").

## Running it

From `Content/`:

```sh
python3 tools/velora/natural/natural.py shape <work>            # the coast, islands, lakes and erosion
python3 tools/velora/natural/natural.py build <work> --write    # all of it, into Maps/velora (without --write, nothing is changed there)
```

`<work>` is a scratch folder. It needs `natural.f32` and `rough.f32` from the app's repository (`bakeNatural` in
`BikarTests/TerrainBake.swift`), and `land`, the tool built from `land.swift` with `swiftc -O`. The build reads the
island's first design from the content repository's history (`ORIGINAL` in `natural.py`), so it needs a full clone, and it
can be run again: the shores are traced in a fixed order, so the same design gives the same island. It writes heights.png,
map.json's terrain, regions, villages, network and routes, and Cima Corona's numbered bends in structures.json, and leaves
everything else alone. Run `level.py` after a build: it repairs heights.png, which a build writes afresh.

| File | What it holds |
|---|---|
| `design.py` | Every choice: the coast's scales, the islands, the lakes, the kinds of road, what's kept, the crossings |
| `natural.py` | The steps, in order |
| `land.swift` | The heavy work on the grid: shaping, erosion, laying roads, pressing them in |
| `level.py` | Repairs to heights.png alone: level ground under a landmark, the sea bed's seams, the desert's buttes, one road pressed in |
| `wildlife.py` | The animals along the roads |
| `../roads.py` | The route builder the courses are made with |

## The steps

1. **The natural ground.** `bakeNatural` writes the island's relief with no roads in it (the far hills, mountains, cliffs
   and each country's roughness) as a grid of 8 m cells:
   `TEST_RUNNER_BIKAR_BAKE_NATURAL=<work> xcodebuild test … -only-testing:BikarTests/TerrainBake/bakeNatural`.
2. **The shape** (`land.swift shape`). The shore moves out along ridges and in up valleys, at three scales: bays about a
   kilometre across, coves of a few hundred metres, and rocky points. It's held still at the fishing villages, the harbour,
   the lighthouse, and the ends of bridges and tunnels. The islands of `design.py` rise in three chains. Each lake fills a
   basin to its level, so its shore is a contour of the ground. Droplet erosion then cuts gullies and valleys into the
   land. The coasts and lakes are traced off the finished grid, so the polygons and the ground agree.
3. **The roads** (`land.swift route`). Each road is laid from junction to junction by least effort: gradient, side slope
   and every turn cost something, a hairpin most. Each kind of road weighs them its own way (`KINDS`): main roads sweep,
   lanes twist, mountain roads take their hairpins where the spur is, and coast and lake roads keep to the water. Roads
   stay clear of the landmarks, the water and each other, and run through their villages.
4. **The press** (`land.swift press`). The grid is brought to meet every road at its height, as the engine does.
5. **The courses** are built from the roads by `roads.py`: their legs, sprints, climbs, forks and winds.
6. **The country** follows the ground: map.json's `world.regionsFollowGround` (AGENTS.md).
7. **The animals** (`wildlife.py`, run on its own) are scenes dealt along the roads by roadside.json: flocks with a dog, cows, deer, ibex,
   hens and herons.

The engine draws each course's road as a smooth curve, a few metres off the network's own line on the bends. For the
closest fit, export the drawn lines after a build that moves a road (`bakeLines` in `BikarTests/TerrainBake.swift`, saved
as `<work>/lines.json`) and build again: the roads come out the same, and the grid meets each where it's drawn.

**Kept as they're drawn,** road and ground: Mars, the Neon Quarter, the harbour city's streets, the tunnels, the bridges,
the Col du Géant's climb (its bends are Alpe d'Huez's), and the two crossing roads of the Figure of Eight, which passes
over itself on a flyover.

## The rules it keeps

- **Gradients change gently.** At most 1.2% from one 20 m piece to the next, and no steeper than 3% into a junction, so the
  trainer is never kicked from one gradient to another (`ClimbTests`).
- **Forks part level.** A road at a fork comes in over a 60 m landing of 0.3% or less, or at the main road's own gradient
  where that road is one of the kept ones. It leaves and rejoins within 40° of the main road's direction.
- **Legs follow the road** to within 0.4 m of height, so the ground meets it.
- **Islet climbs wind.** They aim for 6.5% and never pass 9.5%.
- **Hill climbs start with their climb.** The roads that lead to the Col du Géant and Cima Corona keep a steady gradient.
- **Villages are level.** The ground is level with the road for 30 m either side, so the houses have room.
- **Water stays open.** Straits are at least 160 m wide, and no new shore comes within 40 m of a bridge's span over water.
- **Islets and rocks keep clear:** 320 m and 210 m from any road. The sea bed falls to deep water over the grid's last
  500 m, since the ground beyond a grid keeps its edge's height.
- Where two roads cross at different heights, the ground is the lower one's.

## The island in numbers

Wiggle is a shore's length over that of a circle of the same area.

| What | |
|---|---|
| Main island | 94 km², 58 km of shore, wiggle 1.69 |
| Coasts | 11, with 43 islets and 31 sea rocks |
| Lake Velora | 1.9 km², wiggle 1.97 (a narrows, three arms and two bays) |
| Lago della Corona | 0.08 km², a tarn in the cirque above Cima Corona |
| Courses | 20 |

## Limits

- The shore is drawn on the 8 m grid, and anything thinner than about 30 m is cleaned away, so the coast can't be more
  ragged than this without a finer grid.
- Streams aren't drawn. The engine draws one river a map, and bridges only where a course crosses itself or the network
  has one.
- A change to a road's line changes its course's lap and physics hash, so it's a new race course and lap records start
  again. Ship it in a release that raises the oldest version allowed (`minimum`, docs/status-file.md).
