# Bikar

An iPhone, iPad and Mac app for indoor training on any smart trainer. You pick a route, and its own road (its hills, its
length) is what you ride: **Just ride** it with the bunch, **Race** the computer riders over laps of it, or do a
**Workout** from a library of 107 sessions (or your own, imported or built), 20 minutes to 5 hours, or follow a
training plan of several weeks. Bikar holds the right power in ERG mode, based on
your FTP. You ride with twelve computer opponents through a retro low-poly 3D world
(coast, countryside, forest, desert, Alps, snowfields, city, the neon grid, or Mars; sunrise, day, sunset or night;
sometimes rain or a dust storm) while they chat, roast and encourage you, to a synthwave soundtrack that follows your
effort (or your own Spotify). Most roads are circuits; some offer route choices along the way. Rides earn XP, levels,
badges and kit; climbs and sprints are timed segments with leader's jerseys; power-up gates give you a boost.

Bikar is free and open source (beta, version 0.9). Anyone can make a map, with its own roads, scenery, models, kit and
riders, as one `.bikarwad` file, and race friends on it: [AGENTS.md](AGENTS.md) shows how, for people and agents
alike. Building and working on the code: [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
Licence: [Apache 2.0](LICENSE), with the OpenStreetMap-derived map data under the ODbL ([NOTICE](NOTICE),
[MAP-DATA-LICENSE.md](MAP-DATA-LICENSE.md)). Please read the [code of conduct](CODE_OF_CONDUCT.md), and report security
problems privately ([SECURITY.md](SECURITY.md)).

**Ride safely.** Bikar isn't medical advice. Some workouts, the ramp test above all, ask for everything you've got: check
with a doctor before hard exercise if you have a health condition or aren't sure, and stop if you feel unwell.

Bikar is independent. It isn't affiliated with or endorsed by the companies whose trainers, apps and services it names or
works with; their names and trademarks belong to them.

## Try it

[Download the Mac apps](https://www.bikar.app/downloads) or [build from source](CONTRIBUTING.md).
For a quick ride, switch on the demo bike in **Bike & sensors**.

```sh
git clone --recurse-submodules https://github.com/tomfry/bikar.git
cd bikar
xcodegen generate
open Bikar.xcodeproj
```

Use Xcode 26 and XcodeGen. Select the Bikar scheme and an iPhone simulator.
The recursive checkout brings in [the network and relay](https://github.com/tomfry/bikar-network)
and [the maps and models](https://github.com/tomfry/bikar-content).
The Mac tools live in [BikarMaps](BikarMaps), [Tools/ModelViewer](Tools/ModelViewer) and [Monitor](Monitor).

## Solo or with others

The switch at the top of the home screen chooses how you ride:

- **Solo.** What kind of ride comes first, right under the switch (see [Solo rides](#solo-rides)): Just ride, Race or
  Workout. Then the route, the light and weather, and (in a race) your rivals. The bike and heart-rate strap share
  one card; your threshold (FTP) is at the top of Settings.
- **With others.** You ride with other people over a peer-to-peer network, with no central game server and no accounts, on
  every map: Velora's twenty, London's five and Richmond Park. Riders find each other through the calendar, which favours the
  London Loop and the Lakeside Loop; every built-in route can be ridden together (`MapLibrary.multiplayerIDs`), so a
  route added to a pack is one more.
  - **Finding each other.** Phones meet on BitTorrent's Mainline DHT and on your Wi-Fi (Bonjour), then talk to each
    other directly. A shared peer introduces two phones, or relays between them, when they can't connect directly.
  - **What you can ride:** free rides, group rides that keep everyone together, group workouts, and races (scratch,
    points, elimination, time trial, hill climb up the Col du Géant, crit, chase).
  - **The calendar.** It's the same on every phone: an event every 30 minutes and a weekly series stage at 19:00 UTC.
    London and Lakeside take three of every five races, the group workouts and the series, so one of them has a race at
    least every two hours. The rest tour the maps in turn (all but the Tour of Velora, Isola Lunga and Isola Corvo): a
    group ride, then a race to suit the road (hill climbs on the Col du Géant, crits on the short circuits).
  - **Private races** with friends: pick the race, the map (with a preview of its shape, climbing and distance) and
    the laps, and share the code, a link or a QR code (scanned with a phone's camera, it opens the race in Bikar).
    Everyone warms up in the pen and presses Ready; the race starts 10 seconds after the last rider is ready, or once
    as many riders are in as you chose. Private races are open to everyone and earn no category points.
    - **On your own maps too.** Any map you've added (a `.bikarwad`, [AGENTS.md](AGENTS.md)) is under **Your maps**.
      Its race's code is longer (31 letters: it carries the map's ID) and needs the newest Bikar. Give a download
      address (any https link to the file) and friends without the map are offered it when they join: Bikar shows
      where it's from, downloads it only when they say so (64 MB at most, stopped as soon as it's over, within two
      minutes), refuses any file that isn't the race's map, and shows who made it, with the warning for a map Bikar
      hasn't checked, before adding it. Without an address they need the file from you: Share sends it with the race,
      and AirDrop takes it to a friend nearby. The race's ID covers the map's whole ID, so everyone rides exactly the
      same road. Races on your maps never go on the public calendar.
    - The message carries `https://www.bikar.app/race?code=<code>…` (with the map's ID and download address on your
      own maps), whose page on bikar.app offers the app and the map; the QR code holds `bikar://race/<code>…`, which
      opens Bikar directly. (The https link can't open the app itself: a universal link needs a file bikar.app's
      hosting can't serve.)
  - **Racing categories.** Everyone has a category, A (strongest) to D, shown big on the "with others" home screen
    with what moves you up: "Cat C · 6/10 podium points to B · or 20 min above 3.4 W/kg".
    - You start where your declared FTP and weight put you, and move up two ways: **podium points** from races in
      your category (3, 2, 1 in a field of 8 or more, bots included, and fewer in smaller fields; 10 points and
      you're promoted, and the next category starts at zero), or **your power**: a best 20 or 5 minutes in the last
      60 days, on any ride solo or with others, above your category's limit promotes you after that ride. The
      results say "Promoted to Cat B". Nothing moves you down.
    - **Category races.** Each race on the calendar runs as one race per category on the same road: you race,
      score and see standings only against your own category (people and bots), wait in your category's pen, and
      still ride among everyone. The event card says "Your race: Cat C"; to race a stronger category instead,
      choose **race up** there. Racing down isn't allowed. Group rides, workouts and the chase (whose head starts
      are by category) stay open to everyone, and so do private races.
    - Your category and points sync between your devices with the rest of your progress: promotions join up (the
      highest wins) and points add up, so two devices can't promote you twice or lose points.
    - **Age bands.** Within every race, each age band (U30, 30–39, 40–49, 50–59, 60–69, 70+) also has a ranking of
      its own. Give your year of birth in **Rider** (optional; the band moves on by itself each year). Only your age
      band goes on the network, never the year. The live standings and the results switch between your race and your
      age band, and the results say "4th Cat B · 1st 40–49". Category points still come from your place in your
      category's race only. Categories and rankings don't depend on gender: everyone races everyone.
  - **Never empty.** While the network is small, **bots** seed it: simulated riders that people run from the Mac app
    (or the `bikar` tool), each a real peer with its own ID, name, kit, riding style, W/kg and age band. They
    ride laps, join group rides and, if their operator lets them, race the calendar, each in its own category's race
    (from its W/kg). A fleet rides only as many maps as it can give three bots in every category, the busiest
    first, so 24 bots fill London and Lakeside and 300 reach every map. You see them as robots (silver, with a red
    visor, in their own jersey), with a chip icon in the rider list and standings, and "Bot run by 3F2A" when you tap
    one. Everyone you meet comes over the network; the only riders your phone makes up are the group ride's leader and
    your own ghost. (Solo keeps its twelve chatty rivals.)
  - **Skill.** Draft in your lane, and sit in to save watts. Watch your matches gauge, sprint, tuck on fast descents,
    pick hills or flats at forks, and look for echelons in crosswinds.
  - **Social.** You pick a name, a flag and your kit, and can give thumbs up, with no free text. Names are filtered on every
    phone, and you can hide or report them.

**Is it fair?** Bikar levels the field the way Zwift does: by watts per kilo, not watts. Your category comes from your
power over your weight: you're placed from your FTP divided by your weight, and moved up when your best 20 minutes
(or 5) divided by your weight goes over its limit, so a 60 kg and a 90 kg rider at 3.5 W/kg race each other in Cat B.
The physics uses your real weight too: uphill you're lifting yourself and the bike, so W/kg decides it and light
riders climb well; on the flat it's mostly the air, so raw watts count and heavier riders hold their speed; downhill,
weight pulls you faster. Drafting evens out the flat (sit on a wheel and you save up to 32% of the drag). And within
each race each age band has its own ranking, so a 55-year-old in Cat C sees how they did against the other 50–59s as
well as the whole field. Like everywhere, it's only as fair as what riders put in: weight and age are taken on trust, though riders who ride well above their category are caught by the
power checks.

Every map is a loop with a set lap, so everyone on a map rides the same road. There are two worlds:

- **Velora**, an island group with every kind of country, 218 km of road. The main island, 14 km by 10 km: the
  Velora Alps and the Col du Géant's hairpins in the west, Lake Velora under the pines, the Vineyard Hills and the
  Eight Hills in the middle, Fuego Flats and its mesa in the north-east, the Corniche down the east coast, Harbour
  City on the south shore. Off the south-east shore, the **Neon Quarter** on its own island; to the north, **Mars**: the western side of Jezero crater, from its real heights at true scale. Each is joined to the main island by **warp tunnels**: tubes over the sea, near black inside with
  neon rings streaming past, a portal arch at each end. Off the south-west shore, the **Three Islands** (Levante,
  Mezzo and Ponente), joined to each other and to the shore by four real bridges: stone viaducts of arches on piers
  with cutwaters, a cornice and parapets with refuges over the piers, lamps, a name post where each lands. Further
  out, **Isola Lunga** to the south-west and **Isola Corvo** to the east, each with a village and a shore road all round,
  reached by a bridge and a causeway, and chains of islets along the coast. Where a
  road flies over itself it crosses on a concrete overpass: a girder deck on round piers, retaining walls down its
  approaches. Twenty routes ride parts of it, from the 5 km Neon Circuit
  to the 38 km Grand Tour Loop (which warps out to the Neon Quarter and back), the 30 km **Col du Géant** (modelled on
  Alpe d'Huez: 13.8 km at 8.1% up twenty-one numbered hairpins, the steepest first, from the valley floor to the col at
  1,271 m, then down the north face above the lake), the 13 km **Jezero Delta** (on Mars, across the real crater's
  delta at true scale from the base where its starship stands) and the 14.3 km Three Islands
  (the islands' coast roads and bridges, with a steep lane over the top of each island from its village into the
  meadows), and the 118 km **Tour of Velora**, which takes in every country on the island in one ride: over the Col
  du Géant, round the lake, through the warp tunnel to Mars and across Jezero crater, across Fuego Flats, the whole
  Corniche, the Neon Quarter, the Eight Hills' flyover, all three leaves of the Trefoil, down Market Hill and home
  along the south shore, with two forks on the way. The Tour is off the race calendar and isn't offered for a private race. The others are
  **Cima Corona** (17 km: 10 km at 5% from the Valley Road to its summit at 638 m, through eight numbered hairpins
  where the mountain's slope puts them, a sign at each bend counting down, then along the crest to the Col du Géant and down its nine steepest
  bends), **Isola Bianca** (6 km: down a stone bridge from the Corniche's high point to the island off Capo Bianco,
  round by the fishing village of Cala Bianca and back along a 1.1 km timber causeway), and three that use the lanes joining
  the main roads: **Saddle and Shore** (the Saddle Road from the alpine
  valley to the vineyards), **Orchards to the Sea** (Orchard Lane and Sea Lane) and **Terrace and Docks** (the
  Terrace Road above Harbour City); the Dry Creek Road joins the Desert Highway to the Corniche. **Two Summits**
  (32 km) is the queen stage: up the Col du Géant's nine steepest bends, along the crest to Cima Corona, down its hairpins,
  over the Saddle Road and home round the lake. **Isola Lunga** (8 km) and **Isola Corvo** (11 km) ride round the
  two smaller islands, out over one crossing and back over the other. The island is shaped from its ground: the coast and both lakes, Lake Velora and the Lago della Corona tarn
  above Cima Corona, are the ground's own contours, rain has worn gullies into the slopes, and the roads
  follow the land (all but the harbour city's, the Neon Quarter's, Mars's, the Col du Géant's climb, the bridges and
  the tunnels, which keep lines of their own). Twenty-one designed **villages** stand on the roads, each with a square at
  its heart and streets that thin out towards the edge: pastel townhouses with shutters and balconies, shops under
  striped awnings with their names over the door, café tables and parasols, a fountain, benches, lamps and bunting;
  a campanile over the hill villages, a whitewashed chapel with a blue dome in the fishing villages, a town hall with
  a clock tower and market stalls at Otto, chalets with flowered balconies, a trough fountain, maypole and onion-domed
  church at Valle, a boathouse, jetties and rowing boats at the lakeside villages, a diner, gas canopy and water
  tower at Fuego on the highway, and along Porto Velora's quay a granite harbour wall with bollards, moored fishing
  boats, nets and crates, a dockside crane and a lighthouse. The country between is furnished too: vineyards and hay
  bales in the Vineyard Hills, cypresses and olives by the warm coasts, firs in the mountains, willows at the lake,
  poplars along the lanes; in the forest a forester's cabin, picnic clearings with a fire ring, hunters' hides,
  fallen trunks, beehives and deer at the edge of the trees, with ferns under the pines; cairns and viewpoint
  benches in the forest and the Alps, boats on the Corniche's shingle; on Mars a base of domes and tanks on the crater floor with a
  starship on its pad beyond it, rovers at work off the roads, and buggies parked where the crowds have driven out to
  the climbs; in the Neon Quarter light-cycles parked
  along the kerbs, and a translucent light-trail streams behind you as you ride. At a fork the other road
  really is another road of the island (the Headland Hill Road, the Mesa Track, the Leaf Cuts, the Lungomare
  Mezzo, the warp tunnels to Mars), so left and right take you to different places. The setup screen's 3D
  map shows the whole group with today's route lit up. The roads have their own **surfaces** (looks only: every
  one rolls the same, so a lap is the same lap for everyone): tarmac with its centre line on most; pale gravel with
  two wheel tracks and no paint on the back roads (Vine Lane, Mill Lane, Harbour Lane, the Leaf Cuts and the west
  side of the Third Leaf through the vineyards, the lower Foothill Road in the forest, the Mesa Track); setts through the heart of every village; timber planks on the two low bridges
  (Ponte di Mezzo, Ponte Ponente); concrete slabs on the two big ones, on the flyovers and under the avalanche
  galleries, which roof the Col du Géant's road where it's cut into the mountainside (a wall to the hill, columns
  open to the valley, lamps under the roof). Where each is comes from the island itself (`RoadSurface.swift`), not
  from the route.
- **London**, true to the real city, with five routes, and Richmond Park: the **London Loop**, the **Clapham Common Loop** (the loop with
  the south of the river added: round Battersea Park, up Queenstown Road and Cedars Road to a lap of Clapham Common, and
  back past the Power Station), the **Hyde Park Loop** (round the Royal Albert Hall, over the Serpentine, along Oxford
  Street and down Regent Street to Piccadilly), **Regent's Park** (the Outer Circle, nearly flat, for chain gangs and
  sprints), the **City Loop** (the Square Mile, over Tower Bridge and back over London Bridge) and **Richmond Park**
  (the park road through its gates, up Sawyer's Hill and Dark Hill, a pack of its own, `richmond`). The setup-screen map is the real city too: every building, the
  bridges, the trees, the landmarks and the station signs on the table. The railway runs through it on its brick
  viaducts, arches and all, crossing the streets on steel spans (over Queenstown Road and Battersea Park Road by
  their stations) and the river on Grosvenor and Hungerford Bridges. Every Thames bridge is drawn as itself:
  Westminster's seven green cast-iron arches with Gothic spandrels, triple lamps, the Lion and Boadicea at its ends;
  Lambeth's red arches and pine-cone obelisks; Vauxhall's red and yellow arches with its bronzes on the piers;
  Battersea's green and gold; Albert's pastel towers and stays; Chelsea's white towers and red cables; Waterloo's
  Portland stone spans; Grosvenor's pale steel arches; Hungerford's lattice girders between the Jubilee footbridges. Houses and terraces have their pitched slate
  roofs and chimney stacks, front gardens behind low walls and hedges, and back gardens; churches their towers and
  spires; the parks their woods (Battersea Park is thick with trees round the lake). The London data is refined from
  OpenStreetMap by `Content/tools/london/fetch.py` and `Content/tools/london/refine.py`. Along the ridden roads the street has its
  real furniture too, from the same map (`Content/tools/london/detail.py` writes `london-detail.json`; run it again when a
  course changes): traffic lights, zebra crossings with their beacons, bus stops and shelters, pillar boxes, phone
  boxes, benches, bollards, bins, cycle stands and cycle-hire stations, statues, the parks' black iron railings,
  walls, hedges and fences, tennis courts and pitches with their markings, playgrounds, and the shops, cafés and
  pubs with their names over the door (local ones their own, chains invented ones). It's drawn only near the camera (`Packages/BikarEngine/Sources/BikarEngine/Ride3D/CityStreetDetail.swift`).

The setup screen's 3D map behaves as a maps app does. It opens north up with the whole route in view and stays
still until you move it. Drag to move the map (it coasts when you let go); pinch, scroll or use the + and − buttons
to zoom about your fingers or the pointer. In 3D it keeps one tilt: ⌘-drag on a Mac (⌥-drag or the right button too)
turns it sideways and tilts it up and down, and on a touch screen two fingers twist to turn and drag up or down to
tilt. Double-tap zooms in a step; a two-finger tap zooms out. It's never seen from underneath or upside down.
Down the right side, as in a maps app:
- the compass, whose needle points north (tap it for north up; the arrows either side turn the map);
- **2D / 3D**, straight down or tilted;
- the whole route;
- zoom;
- **Street View**.

The top button opens the map full screen, where the title and buttons keep clear of the Dynamic Island.

**Street View** (`Packages/BikarApp/Sources/BikarUI/Home/StreetView.swift`) shows any point of the route from the
saddle, in the ride's own 3D world: the same roads, buildings, signs, sky and time of day. Tap the rider button, then
the route (or drag the rider onto it). Drag to look round and pinch to zoom. Hold the arrows, or press ↑ and ↓ on a Mac,
to roll along the road. Drag along the profile at the bottom to jump. It names the street on London's maps and shows the
gradient and how far round the lap you are. The closer you look, the more is built under the glass: finer ground, the
roads themselves with their kerbs, the trees, the buildings and the signs, today's route lit at every zoom. London's
table carries the whole city as a flat map (every block, street, park and the river) under the 3D blocks that stand
along the route.

Solo rides on every one of them are whole laps at true scale with the route's real profile. The **London Loop** is
built from OpenStreetMap: 12.2 km from Buckingham Palace up Constitution
Hill to Hyde Park Corner, down Grosvenor Place and Buckingham Palace Road to Chelsea Bridge, east past Battersea
Power Station and the US Embassy to Vauxhall, up the Albert Embankment past Lambeth Palace with Parliament across
the water, along York Road behind the London Eye, over Waterloo Bridge, along the Strand to Trafalgar Square, down
Whitehall past Horse Guards and the Cenotaph to Parliament Square, and back along Birdcage Walk to finish in front
of the Palace. Every street is the real street, every building along the way is the real building at its real
height, the Thames has its real banks, and the parks, trees, viaducts and other bridges are where they are. Solo
rides on it are whole laps with London's real (nearly flat) profile.

**Bikar Server**, a separate Mac app in `Monitor/` (not the one you ride with; that's Bikar itself, see [Mac](#mac)), is
this Mac's part in the network: a relay for riders, a window on who's riding, and the place to run bots. The internet
can reach it unasked, so it runs in the App Sandbox with network access and nothing else.

- **Relaying:** while it runs, the server is a relay node. Riders whose networks stop them linking directly (many
  mobile and office networks) meet and talk through it.
  - It carries a set number of riders at once, each with a fair share (about 64 kbit/s each way): 16 riders at the
    default 1 Mbit/s. "Carry up to" in its Settings changes it (0.5 to 10 Mbit/s). When it's full, further riders are
    told so at once and try another relay; riders on ordinary networks are never affected, because they link
    directly and only use the server to be introduced.
  - It uses UDP port 46881. Riders anywhere can only use it if the internet can reach that port, so forward it on
    your router to this Mac. The menu and the Network pane say "reachable from the internet" once it works.
  - **In the menu bar:** close the window and the server carries on in the menu bar, with no Dock icon. In that
    form only the relay runs (and your bots, if you've deployed them): it stops watching the network and draws
    nothing. The menu shows what it's doing and opens the window again.
  - **At login:** "Open at login" in Settings (⌘,) adds it to your Mac's login items, and "Start in the menu bar" starts
    it without a window. "Bring the bots back when Bikar Server opens" deploys the bots again if they were riding when
    it last stopped.
  - **Asleep:** the relay stops when the Mac sleeps. "Keep this Mac awake while it relays" stops an idle Mac sleeping.
- **Watching:** who's riding which map (people as dots, bots as diamonds), people and bots online, riders by gender
  and by age band (people and bots counted apart), bots by operator (yours marked), live races and standings, links
  and DHT health.
- **Watching races:** each calendar race grouped with its category races, A to D side by side, each with its own
  standings.
- **Your bots:** set up a fleet and deploy it from your Mac. Choose how many (1 to 300), which maps, the W/kg range
  (it shows how many bots each category gets, per map, and warns about an empty one), whether to share them evenly
  between the categories (**Fill every category, A to D** does it in one go), the mix of riding styles (climber,
  sprinter, rouleur, puncheur, time-trialist, all-rounder, pace), the share of women and the range of ages (so the
  age rankings have riders; it shows how many bots each age band gets), ride only or ride and race, what
  share turns up to each event, the network (test or main) and how they're found (Wi-Fi, internet). Then watch each bot
  live: style, W/kg, category, gender, age band, map, speed, power, what it's doing (free ride, group ride, in the pen,
  racing, finished) and its links. Settings and the bots' identities are kept in its sandbox's container (under
  `~/Library/Containers/`; macOS moves them there from `~/Library/Application Support/BikarMonitor` on the first
  sandboxed launch), so the same bots come back with the same names and IDs. Bots run
  while the app is running, in its window or in the menu bar.

The `bikar` command-line tool runs the same bots from a terminal (`bikar swarm`), a relay with no window (`bikar
node`), a check of this machine's connection to the network (`bikar doctor`), a 2,000-rider scale test, and the
moderators' signing tools.

**Keep everything in sync.** Everything that rides together must be built from the same source tree, so they
share the same maps: the iPhone/iPad/Mac app, the monitor and its bots, and any `bikar node`. After a map or rules
change, run `Tools/build-all.sh` and redeploy all of them (see `CONTRIBUTING.md`, "Keep everything in sync").

For how it all works, see `docs/ARCHITECTURE.md`, `docs/protocol.md` (the network), `AGENTS.md` (the maps) and
`CONTRIBUTING.md`.

**Workout files.** Every workout, with what the coach says through it, is a JSON file: the library's are in
`Packages/BikarCore/Sources/BikarCore/Resources/Workouts`, and riders add their own. The format is in
`docs/workout-format.md`; for AI agents writing workouts on a rider's behalf there's `docs/agents/writing-workouts.md`
and a JSON Schema, `docs/agents/workout.schema.json`. The training plans are JSON files too (`Resources/Plans` beside
them; `docs/agents/writing-plans.md` and `docs/agents/plan.schema.json`).

**Map files.** A map is a folder of data, like a Doom WAD: zipped, a `.bikarwad` holding the world, its routes, models,
textures and the books beside them, identified by a hash of its contents and signed by its author, so maps can be
shared and checked by anyone (`AGENTS.md` is the format). Only the engine is code: Bikar's own maps are three such
folders, the packs in `Content/Maps` (`velora`, `london`, `richmond`), read through the same door as a map
someone adds, and `bikar map check` passes on each. The older `.bikarmap` files (`docs/map-format.md`) still load.

## Running it on your phone

1. Set up the checkout as `CONTRIBUTING.md` says: `git submodule update --init` (the network and `Content/`, which the
   project needs), then copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and put in your team and bundle
   ID, and run `xcodegen generate` (again after adding or removing files; `Bikar.xcodeproj` is generated from
   `project.yml`).
2. Open `Bikar.xcodeproj`, plug in the iPhone, choose it as the run destination and press Run.
   Signing is automatic on the team and bundle ID in `Config/Local.xcconfig`. The first run registers the bundle ID.
3. On the phone: **Bike & sensors** → pedal to wake the trainer → tap it ([Trainers](#trainers) lists what Bikar
   drives). Close Zwift and the trainer maker's app first: only one app can hold ERG control at a time.

Requires iOS 18. The on-device AI banter needs iOS 26 on an Apple Intelligence iPhone or iPad; otherwise the riders
use their built-in lines.

### iPad

It's one universal app: the same build installs on iPhone and iPad, and one App Store listing covers both.
Layouts follow the window's size rather than the device, so an iPad in Slide Over or a third of Split View gets the
iPhone layout, and a full-screen or large Stage Manager window gets the iPad one:

- **Home:** the header across the top, your choices on the left, and today's course, your bike and the start
  button on the right. Two columns from an 11-inch iPad in portrait upwards; the iPad mini in portrait (and any
  narrower window) gets one full-width column.
- **Riding, either way up:** the world full screen, with your numbers top left, the rivals top right and the
  controls along the bottom, all kept clear of your rider. In portrait, messages come up under the panels.
- **Riding with others:** the world full screen; the controls sit bottom right in landscape and along the bottom
  in portrait.
- **Sheets:** history, trophies and results open page-sized; settings and the rest form-sized.
- **Keyboard:** ↑ and ↓ are harder and easier, space pauses, and with others ← and → change lane.
- **Text:** a size up (1.25×) on iPad, which usually sits further away on a stand than a phone in your hand.
- **3D resolution:** the ride view renders to a pixel budget rather than the screen's full resolution (about what
  an iPhone 17 Pro draws on A-series iPads, about double that on M-series ones), and steps down if the frame rate stays under
  50 fps, for example when the iPad gets hot.

Close any rider's message or a notice with its ×. To stop, tap pause, then **End ride** (there's no separate ×).
With others, pause stops your rider at the roadside while everyone else rides on; a race keeps its clock.

### Mac

The same app runs on a Mac, for a laptop on a table next to the trainer. It's built from the same code and target
with Mac Catalyst: the iPad app in a window, under the same bundle id, so it can share the App Store record
(universal purchase) and your iCloud progress with the iPhone and iPad.

- **Running it:** open `Bikar.xcodeproj`, choose the **Bikar** scheme and the destination **My Mac (Mac Catalyst)**,
  and press Run (macOS 15 or later). The first run sets signing up: automatic signing registers the Mac on the team
  and makes a Mac Catalyst profile for your bundle ID with the iCloud key-value store (sign in to the team in
  Xcode first). From a terminal:
  `xcodebuild -scheme Bikar -destination 'platform=macOS,variant=Mac Catalyst' -allowProvisioningUpdates build`.
- **Bluetooth:** Bike & sensors → pedal to wake the trainer → click it, as on the phone; macOS asks once for Bluetooth
  (System Settings → Privacy & Security → Bluetooth). Don't pair the trainer or the heart-rate sensor in System
  Settings → Bluetooth: Bikar finds them itself. Only one app can hold ERG control, so close Zwift, the trainer maker's
  app, and Bikar on your phone. A trainer with Wi-Fi or Ethernet (Wahoo Direct Connect) is listed under Smart trainers
  too, and suits a Mac across the room: macOS asks once to let Bikar use the local network.
- **The window:** the whole interface grows with it, as a game's would. Up to the size of an 11-inch iPad in landscape
  (about 910 × 630 on screen) it looks as it does on the iPad; a bigger window scales everything up to fill it (at
  most 3×): home, the rides, the results, and the settings, kit and history sheets. It's drawn at the size it's shown,
  so text stays sharp. Layouts follow the size before scaling, as on the iPad: a narrow or short window gets the
  iPhone's, and they change as you resize it. The smallest window is about an iPhone SE either way up. Full screen
  (the green button, or ⌃⌘F) suits riding. Text is the iPad's size (1.25×), because the Mac draws the iPad interface
  at 77% of its size.
- **Keyboard and menu bar:** space pauses, ↑ and ↓ are harder and easier, and with others ← and → change lane.
  The **Ride** menu has Pause or Resume, Harder and Easier.
- **What's different:**
  - While you ride, the display stays awake, and macOS doesn't slow the app down if you cover the window, so the
    ride and the trainer's ERG target keep up.
  - Riding with others stays online when you hide or minimise the window (iPhone and iPad go offline in the
    background).
  - In the results, **Export ride** opens a save panel, since the Mac's share menu has nowhere to save to.
  - The app is sandboxed, with access to Bluetooth, the network both ways (UDP, Bonjour on your Wi-Fi, the DHT)
    and files you choose to save. macOS asks once before it looks for riders on your Wi-Fi (Local Network).
  - The 3D view gets an M-series iPad's pixel budget on Apple silicon (an A-series iPad's on an Intel Mac), however
    big the window and its scale, and steps down under 50 fps like the iPad.
  - Kokoro voices are there too (FluidAudio builds for Mac Catalyst). Apple Intelligence banter needs macOS 26
    with Apple Intelligence on; otherwise the riders use their built-in lines.

### Your kit

The T-shirt button on the home screen opens the kit screen, which fills the window on iPhone, iPad and Mac: jersey
design and colour, trim, shorts, helmet, socks, shoes, bike and skin tone, with your rider turning in 3D, large. Every
colour is one of Bikar's swatches or any colour at all: the colour wheel opens the system's picker (the colour panel
on a Mac), and each colour's code can be typed over as `#RRGGBB`, `RRGGBB`, `#RGB` or `rgb(R, G, B)` (0–255 each;
anything else is refused with a word why). Bikar Maps' colour fields take the same codes (`ColourCode` in BikarCore).
There are 32 jerseys to choose from: the plain one, the classic patterns, team kits with made-up sponsors (Cadence
Cola, Spokesmith Coffee, Granny Gear Ales, Thunderhead Bikes, Velora Tyres…) and more, unlocking every few
levels up to level 50, and four earned by feats (100 rides, Everest's 8,848 m climbed in all, your first win, a weekly
series won). A locked one says what unlocks it. Each is drawn in your jersey and trim colours. You wear the kit on
every ride, and it travels in your network card, so riders you meet see it too (a version that doesn't have your
design shows a plain jersey in your colour).

The jerseys are data, not code: `Bikar/Resources/Kit/jerseys/` holds each design's two pictures (the cloth's tint and the
art over it) and `jerseys.json`, and `Bikar/Resources/Kit/tools/make_jerseys.py` draws them, so anyone can add a kit
(AGENTS.md, "Jerseys"; maps' skins use the same pictures).

**The world champion's neon jersey is won, not unlocked.** The World Championships are on the calendar on the last
Saturday of every month at 18:00 UTC, a race for each category with bots filling the field. The first person over the
line in each category wears the neon jersey (a glowing chevron in Bikar's neon on night violet) over their kit until the
next Worlds, and neon cuffs on every jersey for life.
Riders who were in that race see it too; phones that weren't can't check the claim, so they don't draw it
(docs/protocol.md, section 7.4).

### Trainers

Bikar drives any smart trainer that speaks the Bluetooth standards, and a few that need more
(`Packages/BikarTrainers`):

- **FTMS trainers**, which is most of them: ERG, simulated gradients, power and cadence.
- **Wahoo Direct Connect** over Wi-Fi or Ethernet: the same, over the network.
- **The Wattbike Atom**, with its own gears and shifters: a driver tested byte for byte against traces of the real bike.
- **Trainers without FTMS**, on their makers' own controls: an older Wahoo KICKR or SNAP, a Tacx Flux, Vortex or older
  Neo (FE-C over Bluetooth), and a Bkool Smart Pro. These are written from the published protocols and open-source
  code, and tested on a fake link rather than on the trainers.
- **Power meters** (Cycling Power) for power and cadence, for the whole ride if you choose it, otherwise standing in
  while the trainer sends none, and for the cadence alone on a trainer without one; **heart-rate straps** (below).
- **Shifters** for Bikar's gears: Zwift's Click, Play and Ride in their plain mode, and OpenBikeControl.

In ERG, a rider who stops pedalling is asked for 40 W for as long as the stop lasts, and the target comes back over six
seconds once the pedals turn (`ErgStartGuard`). A ride begun with the legs still starts the same way. This needs a trainer
that reports cadence; if the cadence sensor dies mid-ride, two minutes without cadence and then three seconds of steady watts
bring the target back.

If yours works and isn't here, add it to this list. A trainer that needs Bluetooth calls of its own gets a driver:
`Packages/BikarTrainers/Sources/BikarTrainers/Drivers/README.md` says how.

### Heart rate (Polar Verity Sense)

Bike & sensors → **Heart rate**. Wear the Verity Sense, press its button until the light shows, and tap “Polar Sense …”.
It reconnects automatically next time and always wins over heart rate relayed by the bike. If it drops out mid-ride
(flat, out of range, or connected but silent for 20 s), Bikar keeps connecting it again, less often the longer it's
away, until it's back or you forget it; meanwhile the ride shows "--" and records no heart rate.

### Strava (direct upload)

Bikar has a shared Strava API app. Its secret never goes into the app: a small sign-in helper that runs on bikar.app
holds it and finishes sign-ins, refreshes and Disconnect for the app (its code lives with bikar.app's, not in this
repository). Rides don't go through it; the app uploads them to Strava itself. The helper's address comes from the
status file (`helpers.strava`, see `docs/status-file.md`), so it can move without an app update.

**Where your Strava sign-in goes.** With Bikar's shared app, the code from Strava's sign-in page, and later your
refresh token, go to the helper at `https://www.bikar.app/hs/serverless/bikar-strava` and nowhere else. The app
accepts no other helper address: the status file can only point it at another function under
`https://www.bikar.app/hs/serverless/`, and the app refuses (and logs) anything outside that and uses its built-in
address. With your own Strava API app (below), sign-in goes straight to Strava and no helper is involved.

1. Bikar → Settings → Strava → **Connect with Strava**, sign in on Strava's page and allow uploads.
2. Upload from any ride's results, or turn on automatic upload. Rides arrive as Virtual Rides with the race result.
   An upload cut off on the way (no signal, the app closed) is tried again the next times Bikar opens, for a week; Strava
   says if it has the ride already, so it never goes up twice.

The shared app takes 10 athletes until Strava approves more. After that, a rider can still save any ride's `.fit` file
(**Export ride** on its results) and upload it at strava.com/upload. One with a paid Strava subscription, which Strava asks
for before it lets anyone make an API app, can tap **Use your own Strava API app instead**:
strava.com/settings/api → create an app with **Authorization Callback Domain** `localhost`, then paste its Client ID
and Secret, which stay in the Keychain and talk to Strava directly. Sign-ins made that way keep refreshing with that
app. `.env` (never committed) holds `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` only to set the helper's secrets;
no build reads it.

### Apple Health, intervals.icu and TrainingPeaks

Settings → Sharing (`docs/training/links.md`):

- **Apple Health** (iPhone and iPad): each ride saved as an indoor cycling workout, with its energy, distance, heart
  rate, power and cadence; Health's latest weight is offered to your profile, never taken without asking.
- **intervals.icu**: paste your athlete ID and API key; each ride goes up as a FIT file, and the workouts planned on
  its calendar come into Your workouts.
- **TrainingPeaks**: the same, through a sign-in helper on bikar.app, as Strava's. Settings says "Not available yet"
  until bikar.app's status file names the helper.

### Garmin Connect (file)

Garmin's personal API is read-only and its upload API is for approved business partners, so **Export ride** on the
results screen saves a `.fit` file (or a `.tcx`) for any training app; import it at connect.garmin.com → Import Data.

### Spotify (control it mid-ride)

1. With a Spotify Premium account: developer.spotify.com/dashboard → **Create app**, any name, Redirect URI
   `bikar://spotify-callback`, Web API if it asks. Its Client ID is under the app's **Settings**.
2. Bikar → Settings → Music: choose Spotify, paste the Client ID, Connect (PKCE, no secret stored).
3. A mini player appears on the home and ride screens: play/pause, skip, and a playlist picker that opens over the
   ride without stopping it. On the ride screen the ⌄ button shrinks it to a small bubble (art, play/pause, skip) so
   the riders' chat stays clear; tap the art to open it again. Playback control needs Spotify Premium. If Spotify is
   asleep, a green WAKE button opens it briefly and starts your last playlist.

### Maps

**Making maps: Bikar Maps.** A Mac app of its own (`BikarMaps/`) for making and changing maps: a whole map from a ride
you've recorded (a GPX file, with its real heights and OpenStreetMap's roads, buildings, trees and water), or a blank one;
then look round it in 3D, change routes, models, textures, the look and the bots, check it, test-ride it with bots, and
race friends on it with a private race's code and QR code. It also opens Bikar's own maps (to edit a copy) and riders'
`.bikarwad` files (to test them before they go in the gallery). Its guide is `BikarMaps/README.md`; the same map maker is
`bikar map from-gpx` on the command line.

The home screen shows the map you've chosen in one row; tap it for the map screen (**Choose your map**), a page of its
own with four parts:

- **Bikar's maps:** the world (**Velora**, the islands, or **London**, the real city, and **New maps** once
  bikar.app has sent some) and then the course on it, as below.
- **Map gallery:** maps riders made, looked at and ridden by a maintainer or a curator before they're listed: browse
  them, add one with a tap, race friends on it, and give it 1 to 5 stars once you've ridden 5 km on it, a full lap
  included (`docs/map-gallery.md`). **Submit to gallery** on a map of your own sends it for review.
- **Your maps:** maps you've added, and the four that come with Bikar (**Inferno Run**, a hell-fortress night ride;
  **Box Hill**, the 2012 circuit in Surrey; **Cheddar Gorge**, the climb up the gorge between its limestone cliffs; and
  **The Blocklands**, a sunny world built of blocks; their sources are in `Content/community/maps/`),
  each with its author, its routes' lengths and climbing, a **Checked by Bikar** or **Not checked by Bikar** mark, its
  menu (report or hide it) and a delete button. Your rides on a deleted map stay in your history.
- **Add or make your own:** **Add a map file** picks a `.bikarwad` from Files, and **Make maps on your Mac with Bikar
  Maps** opens its page (`https://www.bikar.app/bikar-maps`) in the browser, on an iPhone or iPad too; or write one by
  hand from `AGENTS.md`.

**The maps that come with Bikar** (every `.bikarwad` in `Content/ExampleMaps`) are added to Your maps at
launch, as if the rider had added them (`CustomMaps.addBundled`, through the same install into Application
Support/Maps/<map ID>/, so private races find them by their ID): once, on a new install and on the first launch of the
version that brings them to a rider who's been riding a while; never again once the rider deletes one (in any version),
nor while it's hidden (by the rider, in any version, or by the maintainers' hide list); and a newer version (map.json's
`version`) replaces the rider's older copy, a ride set up on it moving to the same route on the new one. A rider who
has the same version or a newer one keeps theirs. `Maps/bundled.json` keeps which copy is the rider's, and which they
deleted.

A **map file** (`.bikarwad`) is a zip of one folder of plain files: `map.json` for the roads and their climbs, and
optionally `theme.json` (sky, light, fog, water, music), skins, a cast of bots, models and textures. `AGENTS.md` is the
guide and the specification. Opening one from Files, AirDrop, Mail or Safari ("Open in Bikar") opens the map screen:
the file is checked all the way through (`Packages/BikarCore/Sources/BikarCore/Maps`: Bikar's own zip reader,
`MapWad`, `MapValidation.check(wad:)`), a map the maintainer hasn't signed shows a security warning, and on your yes
its files go into Application Support/Maps/<map ID>/ and its routes join the library
(`Packages/BikarApp/Sources/BikarApp/Services/CustomMaps.swift`). They're ridden solo in every mode in their own world:
the map's scenery (`props.json`'s models and scenes, with their textures and far versions:
`Packages/BikarEngine/Sources/BikarEngine/Ride3D/MapPlacements.swift`, `MapTextures.swift`), its theme (time of day,
weather, sky, fog, the ground's and road's colours and textures, glowing water, pixel art, music), its lakes, hills and
coasts, the base scenery of its regions wherever it doesn't say, and its own riders as the bots (`cast.json`, in their
`skins/` kits, with their own lines); never on the public calendar, but in private races with friends, shared by code,
link or QR code (`AGENTS.md`, "Sharing it"). `bikar map new|check|hash|pack|unpack|preview|sign` makes
and checks them, and `bikar map models` lists the base models a map can place. The maps that come with the app are
packed from their folders (`bikar map pack Content/community/maps/inferno-run Content/ExampleMaps/inferno-run.bikarwad`,
and the same for the others), signed by the maintainer, and committed; `MapWadTests` fails if one isn't exactly its
folder (the same map ID) or isn't checked by Bikar.

Bikar's maps: **Choose your course** picks the route on the world: on Velora, twenty indexed routes with thumbnails plus Auto, which
picks one to suit the road (Lakeside Loop, Figure of Eight, Trefoil, The Corniche, Col du Géant, Harbour Circuit,
Desert Highway, Grand Tour Loop, Neon Circuit, Jezero Delta, Three Islands, Tour of Velora, Cima Corona,
Isola Bianca, Saddle and Shore, Orchards to the Sea, Terrace and Docks, Two Summits, Isola Lunga, Isola Corvo); on London, the London Loop, the Clapham Common Loop, the Hyde Park Loop, Regent's Park, the City Loop and Richmond Park. Each
Velora route runs through its own country (Lakeside is forest, the Corniche coast, Jezero Delta Mars), and the
scenery follows the course.

**Velora's shape.** The island is built by `Content/tools/velora/natural/natural.py` (its choices in `design.py` beside it): from its natural ground (`TerrainBake`'s `bakeNatural`), it shapes the coast at three scales (held still at the fishing villages, the
harbour, the lighthouse and every bridge and tunnel mouth, every strait kept 160 m wide), the lakes and the smaller islands,
erodes the land, lays every road but the kept ones by a least-effort search over the ground and presses it in, and
builds every course from its junctions. `python3 tools/velora/natural/natural.py build <work> --write` (from
`Content/`) writes the pack's `heights.png`, `map.json` and `structures.json`; then re-render the map's far view (the
pack's `chart.png`, drawn by `MapChart`, the painter of the setup map's close-ups too) with
`TEST_RUNNER_BIKAR_FABRIC="$PWD/Content/Maps/velora/chart.png"` and `-only-testing:BikarTests/FabricRender`
whenever the island, its roads, villages or landmarks change. Biome borders wander (a noise warp in `TerrainWorld.biome`), so from above the
country looks grown, not drawn. Sea stacks stand off the coast roads here and there (two on the Corniche, eight on the
Tour).

**Velora's sea and mountains.** The pack's heights (`Maps/velora/heights.png`, the natural ground from
`BikarTests/TerrainBake.swift` shaped by the island tool above) hold the relief designed in away from the roads, in the island's own metres: the sea bed (a turquoise shelf round every coast, sandbars and reefs, then the drop to deep water),
forty-three offshore islets (wooded or bare) with sea rocks beside them, the Alps' nine horns with their cliff bands and a
gorge, the desert's buttes, and sea cliffs on six headlands. None of it touches the ground within 40 m of a road, and
`ReliefTests` holds it to that by building the island with and without it. The ride's sea reads its depth from a chart
baked from the ground (`SeaChart`), so the one sheet of water is pale over the sandbars, turquoise over the shelf, deep
blue offshore, and breaks in surf along the shore; the map's drawn sea uses the same colours. Fishing villages get a pier and the harbour a small marina (`Maps/velora/villages.json`). Mars's ground is Jezero crater's real heights, from the USGS's elevation model of it, laid into the same grid by `tools/velora/jezero/bake.py` (in `Content/`).

**Corners.** Every ridden road is rounded to a minimum radius as the world is built (16 m on Velora, 10 m on the
London streets): a road that doubles back opens into a loop, and fork branches leave and rejoin the main road along it.
Only the drawn road moves, so rides and multiplayer positions are unchanged; `BikarTests/CornerSurvey` checks every map.

**Mars.** A stainless starship stands on its pad on Mars, 800 m off the road (Jezero Delta at 12.8 km, the Tour at
80.7 km). It launches and lands on a 10-minute cycle off the clock (UTC), so everyone near it
sees the same thing: on the pad, engines lit at 7:00, lift-off at 7:06, gone by 8:20, back down tail first and landed
by 9:50. `-bikar-rocket pad|ignition|liftoff|climb|landing` holds it at that moment for screenshots (with `-bikar-cam rocket` or `rocketclose` to frame it).

**Warp gates.** Where a route passes into the Neon Quarter or onto Mars, a shimmering gate stands across the road
inside the warp tunnel, a little way in from the "WARP" arches at the mouth that opens onto the other world (on the
Grand Tour Loop's way to the Neon Quarter and back, into and out of both Mars and the Neon Quarter on the Tour of Velora,
and on Two Summits' fork to Mars). Riders change as they go
through it: on Mars into a white pressure suit (`rider-mars`), in the Neon Quarter onto a light-cycle in a black
suit whose lines glow in their kit colour (`rider-neon`). Half way through, the back half is still the old look and
the front half the new, with a line of light where they meet, and a ripple spreads across the gate from where they
went through. Rides that start in the Neon Quarter or on Mars start dressed for it. `WarpGates` finds the gates; `WarpGateRig` draws them and dresses everyone, you, the computer riders and riders in multiplayer (both in Ride3D);
`BikarTests/WarpGateTests` checks one gate per change on every map. `RiderModel.worldModels` says which model each
world uses; take an entry out (or launch with `-bikar-classic-looks`) to use the plain rider, with the space
helmet on Mars.

### Scenery and route choices

The scenery comes with the course: each map sets its own country (forest, Alps, the coast, the city, Mars…), and
Grand Tour runs through several. Setup → **Time & weather** picks the time of day and the weather. Mars has its own sky (a butterscotch day, blue-haloed sunsets, two moons at night), craters,
habitats, solar farms, rovers and dust storms instead of rain; the crowds there wear spacesuits. Today's course shows the whole route as a 3D map you can move, tilt and zoom like a maps app: the circuit (or point-to-point
road) across its own terrain, coloured by effort, with each fork's alternative dashed.

The day moves on as you ride: a 75-minute day of 60 minutes' daylight and 15 of night. Sunrise and sunset are the
long ones. Twelve minutes of sunrise (the dawn colours, then a warm golden morning), thirty of full day, eighteen of
golden hour into sunset (long low warm light, then the sunset palette lingering while the sun sinks), then dusk
blends into night over three and a half minutes, and dawn back out of it. The sky, sun and moon, fog, light,
stars, street lamps, bike lights and your headlamp all follow it. The time you pick is where a solo ride starts
(Sunrise at dawn, Day mid-morning, Sunset with the sun low, Night just after dusk) and the day moves on with ride
time; riding with others, the day comes from the clock, so everyone on a map sees the same sky. Weather stays as
chosen. Settings → Riding → **Time of day**: Changes as you ride (default) or Fixed.

### Solo rides

Pick what kind of ride (at the top of the home screen, `SoloPlan` in
`Packages/BikarCore/Sources/BikarCore/Model/SoloModes.swift`) and a route. The route's road is the course, with its real
hills, banners and forks, ridden in laps:

- **Just ride.** The bunch rides with you, nobody races, and the road sets the effort: ERG follows the gradient at an
  endurance pace (`CourseGenerator.roadPct`), the gradient where you are, so the target eases up into a climb and off
  over the top as the road does, a few watts a second; + or − makes it harder or easier. Pick how long (20 minutes to
  3 hours); the ride ends on the clock, or sooner from the pause screen. Climbs and sprints are still timed for your
  personal bests.
- **Race.** Laps of the route against the riders you pick in the peloton, at the strength you pick (Chill to Brutal).
  Only a race shows the peloton; just riding, you ride with the riders you last raced.
  A short neutral roll-out, then 1 to 20 laps to the line (the choices keep races between about 3 and 120 km), then a
  cool-down. Three formats: **Road race** (first over the line), **Points race** (5, 3, 2, 1 for the first four over
  every sprint and summit line, 10, 6, 4, 2 at the finish; most points wins) and **Elimination** (with n rivals there
  are n − 1 checkpoints, evenly spaced; the last rider over each is out, and the last two sprint for the line). Power-up
  gates can be switched off.
- **Workout.** A structured session on the clock, so an interval lasts what it says whatever the road does.
  - **Choosing one.** The home screen shows the workout you've chosen, today's pick if it's a different one, and a
    button into the menu (`Packages/BikarApp/Sources/BikarUI/Home/WorkoutMenu.swift`), which has four tabs:
    - **For you:** today's pick with its reason, your training load, and easier, harder, shorter and longer
      alternatives to the workout you have chosen.
    - **Library:** 107 sessions of 20 minutes to 5 hours, one JSON file each in
      `Packages/BikarCore/Sources/BikarCore/Resources/Workouts` (read at launch by
      `WorkoutCatalog`; drop in another file and it's in the library), filtered by
      length and by kind. Each card shows how you got on last time.
    - **My workouts:** import `.zwo`, `.erg` and `.mrc` files (`WorkoutImport`), or build a session from blocks
      (`WorkoutDraft`, `WorkoutBuilder.swift`); they're kept in `workouts.json` (`WorkoutStore`). Bikar's own `.json`
      workouts, coach's words and all, live in `Documents/Workouts` (Files › Bikar › Workouts; on the Mac, the button on
      My workouts opens it). Import one, or drop it in the folder: the menu reads the folder each time it opens, and a
      file it can't use says why.
    - **FTP test:** the ramp test, and a suggested threshold when your best 20 minutes or hour in the last 90 days
      beats the one you've set.
  - **A workout's page** has its shape, why you'd ride it and how it should feel, every step in watts, and how you'll
    ride it: intensity from 90% to 110%, with or without the bunch, sprints free or in ERG, and a heart-rate hold.
  - **Today's pick** (`WorkoutAdvisor` in `Training.swift`) comes from your ride history: easy after a big day or when
    fatigue is high, steady the day after a hard session, otherwise the kind of hard session you've gone longest
    without. Fitness is the 42-day average of daily training stress, fatigue the 7-day average, form the difference.
  - **With the bunch.** Three riders do the session with you and talk about the efforts. If you fall short of an
    effort they ease up the road until you're back on target. The ramp test is ridden alone.
  - **The road.** A workout with climbs or sprints starts partway round the lap, where riding it at target power puts
    the climbs on the hills and the sprints on the flat (`WorkoutRoute`). It drifts if you ride well off the targets
    or skip steps.
  - **ERG and free sprints.** The trainer holds each target in ERG. The targets hold: pushing hard in a recovery
    doesn't raise it. Sprints of 30 seconds or less are ridden free: the trainer switches to simulation mode (FTMS
    0x11) so you can jump, and the number on screen is what to aim for. A trainer without simulation mode stays in
    ERG at that number.
  - **Changing it as you ride.** The button at the end of the workout strip skips the step, adds a minute to it, or
    adds one more effort with its recovery (keys →, M and R). Up to half an hour can be added.
  - **When it's too hard.** After two "Dig in!" calls in ten minutes, or a cadence that has collapsed under the load,
    the screen offers to ease the rest by 5%.
  - **The screen** shows the step you're in with its countdown, watts, cadence, set and rep, and the workout as a
    strip of blocks with your own power drawn over it. A session over 30 minutes shows ten minutes at a time with the
    whole of it in miniature underneath; tap the strip to switch.
  - **The coach** (`WorkoutCoach`) follows each workout's own script, from its file: the warm-up, what each effort is
    for, focus and form through the hard work, the recoveries, a bigger push for the last set, and what you did in the
    cool-down, at fixed times (never two within 12 s, never quiet for more than 2½ minutes), plus a 3-2-1 into every
    effort. A workout without a script gets standard lines chosen from its steps. Nothing is said on the fly: falling
    short of an effort only leads to the offer to ease the session. The calls are spoken in the coach's Kokoro voice
    when voices are on.
  - **Heart-rate hold.** With a number set, the power eases in the steady and easy parts to keep your heart rate at
    or under it, and comes back slowly once you're well under. Efforts are never eased.
  - **The ramp test** (`Workout.rampTest`): five minutes easy, then from 100 W, 20 W harder every minute until you
    stop or can't hold the target (from 50 W by 10 W with a threshold under 160 W). The watts don't depend on your
    threshold, so one set wrong doesn't change the result. Your threshold is 75% of your best minute, and the summary offers to set it.
  - **Scoring.** Each effort of 30 seconds or more scores stars for time within 5% of target; a free sprint is scored
    on its average power against the power to aim for. The summary lists every effort with its target, power,
    cadence and heart rate. A finished workout earns XP of its own, and there are badges for a first workout, a ramp
    test and a three-star free sprint.

A setup saved with a road type (Hilly, say) starts as Just ride on the same map.

Forks come from the map, one at each split it designs, every lap. About nine seconds before one, a **Route
choice** card shows both roads: hills or flats, with climbs, ascent and length, and the last five seconds count
down on it. The planned road is picked;
tap the other to switch, any time before the junction. Both roads climb or drop by the same amount overall, so they
meet again at the same height. Take the other road and any rival already up the planned one turns round and rides
back to chase you.

Settings → Riding → **Graphics**: Automatic, or one of four levels (the numbers are all in
`Packages/BikarEngine/Sources/BikarEngine/Ride3D/GraphicsProfile.swift`); Ultra is offered only on the newest chips:

| | Ultra | Detailed | Moderate | Basic |
|---|---|---|---|---|
| Render pixels (iPhone) | 2.6 M, up to 3× | 1.6 M, up to 2× | 0.75 M, up to 1.4× | 0.5 M, up to 1.2× |
| Anti-aliasing | 2× MSAA | 2× MSAA | off (2× MSAA with MetalFX) | off (2× MSAA with MetalFX) |
| Below the screen's resolution | MetalFX brings it up (Apple's chips), or Core Animation stretches it | the same | the same | the same |
| HDR + bloom / film grain, colour fringe, vignette | on / on | on / on | on / off | off / off (no post-processing pass at all) |
| Terrain rings / roadside kept to | 600–4000 m / 2000 m | 430–2700 m / 1400 m | 330–1900 m / 1000 m | 260–1400 m / 750 m |
| Fog closes by | never | never | 1840 m | 1340 m |
| Trees on far tiles, cloud shadows | two rings, yes | yes, yes | no, yes | no, no |
| Riders' far / distant models from | 15 / 60 m | 15 / 60 m | 9 / 40 m | 5 / 25 m |
| Sun's shadows reach | 90 m | 90 m | 50 m, softer | none |
| Models near the road | the detailed ones (`.hi.obj`, `rider-hi.usdz`) | the full ones | the full ones | the full ones |
| Rain, snow and dust | 140% | all | 60% | 35% |
| Other riders' light pools at night | yes | yes | yes | no |

New installs start on Automatic, the level for the chip (A17 Pro, A18 and M3 and up with 8 GB Ultra, A15/M1 and up
Detailed, A14 Moderate, A12/A13 Basic; an Intel Mac Moderate with a graphics card of its own, else Basic; Settings says
which). On Automatic, in Low Power Mode or when the device is already hot, a ride starts one level lower, and the
frame-rate watchdog (`FrameGovernor`) gives up a step of what it draws if it stays under 50 fps or the device heats up
(anti-aliasing, shadows, resolution), and at the last settles at a steady 30 fps rather than juddering in the 40s. The
step it settled at is kept on the device, and the next ride at that level starts there. A level you choose stays exactly as chosen. Where a level renders below the
screen's resolution, MetalFX's spatial scaler brings the picture up to it on Apple's chips (`SceneUpscaler`), so edges
and signs stay sharp rather than stretched; `-bikar-metalfx on|off` forces it either way.
`-bikar-graphics ultra|spectacular|balanced|smooth` (the code's names for Ultra, Detailed, Moderate and Basic) forces a
level for one launch, and `-bikar-stats` shows SceneKit's counters (frame rate, draw calls, triangles) on the ride view (with the
least data, `-bikar.hud.level simple`, they sit just above the numbers).

### Training plans and fitness

A **training plan** (`docs/training/plans.md`) lays out four to twelve weeks on the days and hours you give it: FTP
Builder, Base Builder, Climbs and Sportives, Back on the Bike, Race Ready or Keep Fit. Each session is a workout from
the library, and today's is on the home screen. The plan keeps up with what you ride: a missed session moves or drops,
a tired rider's hard day is eased or swapped, your threshold is retested every four to six weeks, and a calendar race
can stand in for a hard session.

The **Fitness page** (the chart button on the home screen; `docs/training/fitness.md`) has your fitness, fatigue and
form over time, this week and last, your power curve, your threshold and its history (with a rise to confirm when a
ride shows one), and your zones with the time in each. A ride's results show its stress (TSS, intensity, normalised
power), its time in each zone and how closely each effort was ridden.

### Looking around, and the ride's data

Drag on the 3D view to look round (it orbits round you), pinch to zoom, double-tap to put it back. The camera
button cycles Chase → Front (looking back at you) → Side (a tracking shot) → Above.

The data is a dashboard (`RideDash`): you in the left-hand panel (power, target, zone, cadence, heart rate, your
place), the road in the right-hand one, the same size (the map, the gradient and what's next with its profile), and the
ride's time, speed and distance in a strip between them. A workout's steps are under the left, rivals under the right,
and everything you press is along the bottom; on a phone held upright both panels are under the world. The button with
three lines, and Settings → Riding → **Data on screen**, choose how much of it there is (`HUDLevel`):

- **Simple:** your power and target, what's next, and the one figure that matters most now (your place in a race, your
  cadence in a workout, the gradient on a climb, otherwise your speed).
- **Standard:** all of the above.
- **Everything:** that, with average and normalised power, W/kg, climbing, energy, the lap or the draft, and more rivals.

On maps that know their streets, a sign under the strip has the road you're on. Riding with others has the same
dashboard (`MPDash`).

### How the 3D stays smooth

SceneKit draws on its own thread (or, brought up by MetalFX, on the upscaler's), so the scene is updated from
SceneKit's per-frame callback rather than a main thread timer: there's no chance of a frame picking up two updates or none. The engine ticks ten times a second;
the renderer carries every rider forward at their speed between ticks and eases onto each new tick, so a tick
never shows as a jump. Terrain tiles are built, baked into GPU buffers and uploaded on background threads and
only swapped into the scene once they're ready, one per frame; everything along the road is pre-warmed (shaders
compiled, textures uploaded) behind the loading screen. Far ground uses tiles two and four times the size, so the
whole world is about 1,200 scene nodes; a tile changing detail stays on screen until the tiles replacing it are
showing, so the ground never opens a hole. Each rider's frame, body, head and arms are merged into one mesh (and each
wheel and the crank into one), so a rider is about 30 draw calls, and the village start of the
Trefoil about 306. The street-lamp and headlight maths in the world's shaders is skipped by day, the
lamps' light pools are hidden, banner images are drawn once per design, and terrain and roadside builds run below
the render and main threads. Launch with `-bikar-perf` to log main-thread stalls, node counts and the render frame
rate.

### Racing: drafting, segments, jerseys, power-ups

- **Drafting.** Sit within a few metres of a wheel and you save up to 32% of the drag (the HUD shows DRAFT −n%). The
  rivals draft too, move across the road to pass, and tuck in behind each other.
- **Segments.** Every real climb is a KOM and every short hard effort a sprint. A timer runs while you're on one,
  against your personal best; the fastest rider on the latest KOM wears the polka-dot jersey, the fastest sprinter the
  green one, and the riders' chat follows who's got them.
- **Power-ups.** Ride through a glowing gate (one every 2.5 km of racing) to pick up Featherweight (15 kg lighter,
  30 s), Aero Tuck (25% less drag, 30 s), Slipstream (double draft, 30 s) or Nitro (12% more virtual power, 15 s).
  Tap the boost button to use it. They change your virtual speed, never the ERG target: your training is untouched.
  The rivals pick them up too.
- **Intervals** score each rep by the share of seconds within 5% of target: 45%, 72% and 90% for one, two and
  three stars.

### The rivals

Twelve riders, each with a specialty (climber, rouleur, sprinter, puncheur, time-trialist, diesel, breakaway,
all-rounder) and a personality (roaster, friendly, show-off, coach, deadpan robot, rival, chaotic, philosopher).
Each has an anaerobic reserve (W′): attacks, surges and covering your moves burn it, and a rider who empties it
cracks and fades until it recovers. When you attack (well over target for a few seconds), the competitive ones
jump on your wheel. Rocco and Dex are a team: Dex leads out the sprint in the last kilometre and swings off. A rival
you keep beating raises their game by a percent or two next time; the one who's beaten you most is marked as your
nemesis.

### Progression

- **XP and levels** for distance, climbing, finishing, placings, rivals beaten, segment PBs, KOMs and sprints won,
  interval stars, power records, badges, the daily challenge and course records. Levels unlock jerseys every two or
  three levels up to 50, and feats unlock four more (Rider → Kit); the KOM and sprint jerseys are only ever won on the
  road, and the neon jersey only at the Worlds (500 XP for the title).
- **Badges** (36): first ride, first win, podium, KOM, sprint king, the other road at a fork, night, sunrise, rain,
  Mars, dust storm, grand tour, every biome, century, Everester, 1,000 m in a ride, iron legs, perfect intervals, a
  seven-day streak, a first workout, a ramp test, a three-star free sprint, ten power-ups, level 10, and one for
  beating each rival.
- **Records.** Best 5 s / 30 s / 1 min / 5 min / 20 min / 1 hour power (a "new record" toast mid-ride), personal
  bests on every segment, and course records per road.
- **Daily challenge** (+250 XP) and a **weekly distance goal** on the setup screen; the trophy room (🏆) has the lot.
- The results screen puts the top three on a 3D podium.

### One set of progress on all your devices (iCloud)

Ride on an iPhone and an iPad and your XP, level, badges, records, rivalries, racing category and kit are the same on both, through
iCloud's key-value store (no account or server of Bikar's own). Each device keeps a ledger of its own share and only
ever writes that, so two devices can both ride offline and both keep their XP: when they sync, XP and totals add up,
records take the best, badges and biomes join up, and kit, weekly goal and form follow the latest change. Rides are
scored against everything from every device, so a badge won on one isn't won again on the other. Without an iCloud
account it all stays on the device. Settings → Progress shows whether it's syncing. Progress saved
by a version without the ledger becomes the device's first entry in it, so nobody loses XP. How it works:
`Storage/ProgressSync.swift`.

### If the app closes mid-ride

Every 30 seconds of a ride over a minute old (less often as it goes past an hour, down to every two minutes; and whenever the app goes to the background), Bikar saves a checkpoint:
what "End and save" would save at that moment. If the app crashes, is closed or the phone dies, the home screen shows
the ride next time with **Save ride** and **Discard**. Saving scores it, adds it to history and shows its results
(marked "Recovered after the app closed"), so it can go to Strava or a file like any other ride. Starting a new
ride doesn't overwrite it. `Storage/RideCheckpoint.swift`.

### Voices

Voices are **Kokoro** only, and **off by default**: nothing is downloaded until you turn on Settings → Banter →
Riders speak out loud. Kokoro is an open-source neural voice model (Apache-2.0) that runs on the Neural Engine
through the FluidAudio package; each rider has a British or American Kokoro voice cast to suit, and the workout
coach has its own. Turning voices on downloads the models once from Hugging Face (a few hundred MB, best on Wi-Fi);
they compile on first load, which takes a few minutes, and after that they load at the start of each ride. Every
line is generated the first time it's said and kept, so repeats are instant. There's no other voice: until Kokoro is
ready, or if a line isn't ready in time, it shows in the chat without being said. Settings → Rider voices plays each
rider's voice, clears the generated lines and removes the downloaded models.

### Languages

Bikar's screens are in 30 languages (Settings → Language; it switches at once). Each is one plain-text file in
`Bikar/Resources/Languages/`, whose README says how to improve a translation, with no Xcode needed.

## How it works

The code is five Swift packages, each built on the ones before it: `Packages/BikarNetwork` (the peer-to-peer network,
a repository of its own), `Packages/BikarCore` (the shared code: courses, physics, workouts, the calendar, race rules,
bots; it also builds on Linux), `Packages/BikarTrainers` (Bluetooth and the trainers) and `Packages/BikarEngine` (the
world's data in `BikarWorld`, the models' reader `BikarModelKit`, and the drawing in `BikarEngine`), then
`Packages/BikarApp`: `BikarApp`, what the app does, with no UI framework in it, and `BikarUI`, what you see. Bikar and
Bikar Maps link it. `docs/ARCHITECTURE.md` has the rest.

Paths below are in `Packages/<package>/Sources/`: `BikarApp/…`, `BikarUI/…`, `BikarCore/…`, `BikarTrainers/…`,
`BikarEngine/…`, `BikarWorld/…` and `BikarModelKit/…`. The app's own target is `Bikar/`: its `@main` and its
resources.

| Area | Files |
| --- | --- |
| Courses: timed blocks turned into road distance with the physics, so a "4 minute climb" takes about 4 minutes at target | `BikarCore/Model/CourseGenerator.swift`, `BikarCore/Model/Course.swift`, `BikarCore/Model/Physics.swift` |
| ERG: Bluetooth FTMS (Request Control, Set Target Power, status), Cycling Power fallback, heart-rate straps, auto-reconnect | `BikarTrainers/FTMS.swift`, `BikarTrainers/TrainerControl.swift`, `BikarTrainers/BLEManager.swift`, `BikarTrainers/TrainerHub.swift`, `BikarTrainers/SensorConnection.swift` |
| Trainers with Bluetooth calls of their own: one driver each (the Wattbike Atom's gears and shifter), and how to add one | `BikarTrainers/Drivers/*` (its `README.md`) |
| Trainers without FTMS, on their makers' own controls (FTMS always wins where a trainer has it): an older Wahoo KICKR or SNAP (`A026E005`, 2 s between ERG targets), Tacx FE-C over Bluetooth (a Flux, a Vortex, an older Neo) and a Bkool Smart Pro | `BikarTrainers/MakerControl.swift`, `BikarTrainers/MakerControls/*` |
| Trainers on the network: Wahoo Direct Connect (Bonjour `_wahoo-fitness-tnp._tcp`, then the trainer's services over TCP), driven by the same `TrainerControl`; the hub rides whichever trainer is chosen, Bluetooth or network (`TrainerSource`) | `BikarTrainers/DirectConnect.swift`, `BikarTrainers/DirectConnectManager.swift`, `BikarTrainers/TrainerSource.swift` |
| A trainer gone quiet: said after 10 s, reconnected after 60 s in a ride (`SilenceWatch`); a power meter of its own (pedals, a crank) stands in for power and cadence while the trainer sends none; Bike & sensors' hints (`PairingHint`) | `BikarTrainers/TrainerHub.swift`, `BikarTrainers/TrainerSource.swift`, `BikarTrainers/PairingHints.swift`, `BikarUI/Settings/DevicesView.swift` |
| Shifters for Bikar's gears: Zwift's Click, Play and Ride in the plain mode any app can use ("RideOn", no key; Click v2 and Ride on firmware 1.3 or later talk only to Zwift's app), and OpenBikeControl over Bluetooth or the network. Right harder, left easier | `BikarTrainers/Shifters.swift`, `BikarTrainers/ShifterManager.swift` |
| The ride: physics ticks, neutral roll-out → race → cool-down, Harder/Easier bias, gaps, standings, auto-pause (stop pedalling for 3 s: the rider brakes and puts a foot down, no pause screen; the foot-down pose is in `BikarEngine/Ride3D/RiderNode.swift`) | `BikarApp/Ride/RideEngine.swift`; ERG or GEARS and the per-second record, shared with a ride with others, in `BikarApp/Ride/RideCore.swift` |
| Opponents: same physics, power shaped by specialty, an anaerobic reserve (W′) that attacks burn through, drafting, covering your attacks, lead-outs, segment hunting, form that adapts to your record | `BikarCore/Model/Opponents.swift`, `BikarApp/Ride/BotRider.swift` |
| Progression: XP, levels, badges, power and segment records, rivalries, daily challenge, kit | `BikarCore/Model/Gamification.swift`, `BikarApp/Storage/Progress.swift`, `BikarUI/Summary/RewardsViews.swift`, `BikarUI/Home/ProgressViews.swift` |
| Progress on every device: per-device ledger entries in iCloud's key-value store, merged | `BikarApp/Storage/ProgressSync.swift` |
| Banter: when they speak, canned lines per personality, Apple Foundation Models for fresh ones, per-rider voices | `BikarApp/Ride/BanterEngine.swift`, `BikarCore/Model/BanterLines.swift`, `BikarApp/Ride/VoiceBox.swift` |
| The maps: the packs' designed routes (Catmull-Rom through hand-placed points, with designed splits and locks); the course is warped onto its map so forks land on the splits; self-crossings get bridges | the packs `Content/Maps/<pack>/map.json` (read by `BikarCore/Maps/BuiltInPacks.swift`), `BikarCore/Model/MapLibrary.swift`, `BikarWorld/World/RouteMap.swift` |
| The ground: coarse fields (regional height, biome blend, which side the sea is) plus exact nearest-road carving; biome relief and colours; noise | `BikarWorld/World/WorldModel.swift`, `BikarWorld/World/Noise.swift`, `BikarCore/Model/Scenery.swift` |
| 3D: terrain streamed in tiles at four levels of detail with trees and rocks; roadside per biome (buildings, cottages, palms, poles, snow banks, lamps), arches, banners, sponsor boards, crowds; low-poly riders | `BikarEngine/Ride3D/*` |
| Shading: Metal shader modifiers; terrain is smooth-shaded with baked sun shadows and cavity shading, drifting cloud shadows, near-ground detail and a wet/snow sheen; props stay faceted; height fog tinted by the sun; procedural sky (striped sun, moons, stars, aurora, clouds); sea; asphalt grain and wet reflections; street lamps and your headlight; animated trees and crowds; sun-cast rider shadows; a camera that leans into bends | `BikarEngine/Ride3D/WorldShaders.swift`, `BikarEngine/Ride3D/SkyRig.swift`, `BikarEngine/Ride3D/TerrainStreamer.swift` |
| Setup screen with the 3D course map and the elevation profile | `BikarUI/Home/*` |
| Soundtrack: a song written per seed (minor-key progressions, a 2-bar hook, verse/chorus/breakdown/build/drop sections, fills) played by a realtime synth whose layers follow effort and whose tempo follows cadence | `BikarApp/Audio/SongPlan.swift`, `BikarApp/Audio/SynthCore.swift`, `BikarApp/Audio/Soundtrack.swift` |
| Riding with others: identity, peer node, the multiplayer session and screens | `BikarApp/Multiplayer/*`, `BikarUI/Multiplayer/*`, `BikarCore/Multiplayer/*`, `BikarCore/Maps/*` |
| Network bots: styles and power, fleets and their saved IDs, one bot as a peer, the engine (shared by the Mac app and `bikar swarm`) | `BikarCore/Bots/*`, `Monitor/BotsPane.swift` (at the top of the repository) |
| Set maps: fixed laps built from each map's legs, the same on every phone; London from real coordinates | `BikarCore/Model/MapLap.swift`, `BikarCore/Model/MapLibrary.swift`, the built-in packs `Content/Maps/<pack>/map.json` (read by `BikarCore/Maps/BuiltInPacks.swift`; each its own source, written by the tools in `Content/tools`) |
| Strava, Apple Health, intervals.icu and TrainingPeaks, Spotify control, the map gallery, Keychain | `BikarApp/Services/*`, `BikarCore/Links/*` |
| History, results, FIT and TCX export (Strava, intervals.icu, Garmin, any training app) | `BikarApp/Storage/RideHistory.swift`, `BikarApp/Storage/FIT.swift`, `BikarUI/Summary/RideSummaryView.swift` |
| Fitness (stress, fitness, fatigue and form, power curve, threshold history, zones) and training plans | `BikarCore/Training/*`, `BikarCore/Plans/*`, `BikarApp/Storage/FitnessStore.swift`, `BikarApp/Storage/PlanStore.swift`, `BikarUI/Fitness/*`, `BikarUI/Plans/*` |
| Ride checkpoints and saving a ride the app closed during | `BikarApp/Storage/RideCheckpoint.swift`, `BikarApp/App/AppModel.swift`, `BikarUI/Home/InterruptedRideCard.swift` |
| The Mac (Mac Catalyst): window size, keeping awake while riding, the Ride menu, window snapshots; Mac-only code is behind `#if targetEnvironment(macCatalyst)` | `BikarApp/App/MacApp.swift`, `BikarUI/App/MacWindows.swift`, `BikarUI/App/RideCommands.swift`, `BikarUI/App/DebugSnapshot.swift`, `Bikar/App/BikarApp.swift` |
| Launch: iOS's launch screen is the wordmark on the night colour (`LaunchLogo` in the asset catalogue, drawn by `swift Tools/launch/launch-logo.swift`); the app's first frame is the startup screen, the same wordmark in the same place with the sunset coming up behind it (on the Mac too, which has no launch screen); the app model is made and the home screen built under it, then it fades into the home screen, at most 5 s after it appeared. The launch log (`bikar-launch:` lines, from the process starting) times each step | `BikarApp/App/Startup.swift`, `BikarUI/Components/StartupView.swift`, `BikarApp/App/LaunchClock.swift`, `Bikar/App/BikarApp.swift` |
| Authored models: the Blender scripts in `Tools/models` (`rider.py`, `people.py`, `black_cab.py`…) each build a model (`Tools/models/build.sh [name…]`, needs `brew install --cask blender`) and write `Content/Base/models/<kind>/<name>.usdz` (the folder its script's `# Models folder:` line names) and a light `<name>-far.usdz` for the distance (budgets: a vehicle about 2,000 triangles near and 300 far; a person 600 and 60). The app reads them as OBJ files (converted by `ModelExport`, or written directly with `BIKAR_OBJ=1`; the rider alone still reads its USDZ) into the world's flat-coloured meshes: `ModelAsset.place("tractor", far:, &props, &glow, p, yaw:, colours:)` (`"velora:velora-car"` for a map's own), where `colours` repaints named parts (a car's `paint`; a person's `shirt`, `trousers`, `skin`, `hair`). Others are plain Python that writes OBJ directly (`forest.py`, `trees_hi.py`, `rocks_hi.py`, the City of London's `city_*.py`), and others still are adapted from openly licensed models, each with its source, author and licence (`adapt.py` and `adapted.json`: the tractor, the dog, the farm animals, boats, balloons and more). `Tools/models/view.sh` opens Bikar Models, a window for looking at them (drag to turn; scroll, pinch or +/- to zoom; arrows to move; 0 to reset), which reloads when a file changes. Built in Blender: black-cab and routemaster (both placed in London), velora-car, yacht, river-bus, barge, starship, man, woman and child (in the crowds, below; `outfits.json` beside them lists their outfits and complexions), and the rider (`rider.py`; `rider_mars.py` and `rider_neon.py` for Mars and the Neon Quarter, `rider_hi.py` for Ultra): the rider and bike in moving parts on `RiderNode`'s joints, smooth-shaded, at three levels (rider about 9,400 triangles with both wheels, rider-far 2,500 for the pack, rider-distant 580), read by `RiderModel` for every rider in the world, and shown in Bikar Models pedalling, with a jersey pattern, the robot look and the space helmet, through `Tools/ModelViewer/RiderRig.swift` | `Tools/models/`, `Tools/ModelViewer/`, `BikarModelKit/ModelAsset.swift`, `BikarModelKit/ModelLibrary.swift`, `BikarEngine/Ride3D/RiderModel.swift` |
| The models drawn in code, each as a file of its own for Bikar Models: every landmark, bridge, building, vehicle, boat, animal, tree, prop and roadside scene the world builds (`Packages/BikarEngine/Sources/BikarEngine/Ride3D`), built on its own with typical fixed parameters and written to `Tools/ModelViewer/Generated/<id>.usdz` (with `-far` and `-distant` where the game has lighter versions), listed in `Tools/ModelViewer/Generated/catalog.json` with its category, the maps it appears on and its triangles. Regenerate after changing a builder: `TEST_RUNNER_BIKAR_MODELS="$PWD/Tools/ModelViewer/Generated" xcodebuild test -project Bikar.xcodeproj -scheme Bikar -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:BikarTests/ModelExport` | `BikarTests/ModelExport.swift`, `BikarTests/ModelExportList.swift` |
| The crowds: a third of each crowd's front row (`RouteDressing.frontRow`, `fullShare`) is the man, woman and child (the base's `man.obj`, `woman.obj`, `child.obj`, read by `ModelLibrary`), in outfits and complexions from `outfits.json` (their clothes, skin and hair are the files' tint materials), cheering with both arms up, waving one or arms down (their `arm-left` and `arm-right` turned up about the shoulders, and waved by the crowd shader), some with a flag (`crowd-flag.obj`), with the odd dog (`dog.obj`); the rest of the front row and the rows behind are the same people's middle versions (`.mid.obj`). On Mars they're the six spacesuited `spectator-mars` models, from `Content/Base/crowds.json` (Velora's own `crowds.json` gathers them round Jezero's base). `-bikar-coded-crowd` draws them all with the figure made in code | `BikarEngine/Ride3D/RouteDressing.swift` (`spectator`, `crowdPerson`, `crowdFigure`), `BikarModelKit/ModelLibrary.swift`, `Content/Base` |
| Where the crowd stands: along the climbs, at the start and the finish and round a gathering's set pieces, in the race furniture's band (`RaceZones`), and never in anything solid. It keeps out of what its chunk has placed (houses, garden walls, fences, lamps, posts, parked cars: `Chunk.solids`), of the race's own arches, gates and posts, and of what's built anywhere else beside the roads (`KeepOut`): the avalanche galleries (none under a roof, in a wall or among the columns), the warp tunnels, the island's bridges and the overpasses, the map's own placements (props.json, by every face of a model between knee and head height) and its set pieces. A spectator whose spot is taken stands a step or two away, and nobody is sunk in the ground: in a cutting they stand up its bank, in snow country on the ploughed bank. `-bikar-crowd-anywhere` turns this off, to see the difference | `BikarEngine/Ride3D/RouteDressing.swift` (`crowdZone`), `KeepOut.swift`, `RoadGalleries.swift` (`galleryGround`), `RaceZones.swift`, `Footprints.swift`; BikarTests' `CrowdKeepOutTests` |

Every ERG target is `FTP × segment target % × (1 + bias)`: that is the **automatic** gear, and the badge by the
target reads AUTO. Harder/Easier (or ↑/↓ on a keyboard, or the Atom's shifters) are the paddles: each step
shifts the bias (2% by default; 1% or 5% in Settings), the badge reads MANUAL ±n%, and a tap on it (or A) hands
back to auto. The ERG also uses its judgement on what it asks the trainer for: if your cadence collapses under
the load (below 70 rpm with the power short of the target) it backs the target off, to 55% at 45 rpm, holds
while you spin back up and returns over several seconds, so the trainer never pins you in the "spiral" of
holding its watts at a crawl; and in auto, if you hold a surge more than 20% over the target for a couple of
seconds, the target comes up to meet you (to +40%) so the resistance doesn't fall away under you, then slides
back down once you stop pushing. The HUD shows when either is happening and the watts actually asked for.

One road profile (`Packages/BikarCore/Sources/BikarCore/Model/RoadProfile.swift`) gives every gradient: the physics (yours and the riders'), the trainer's
target, the HUD, the profile strip and the 3D road all read it, through `Course.grade(at:)`, `MapLap.grade(line:s:)` and
`MapLap.road`. A map's legs are smoothed into it as a road eases between gradients (a joint becomes a curve about
120 m long); a lap is smoothed as a loop, so the start line has no step; a fork's other road leaves and rejoins the main
road at its height and gradient. The 3D road is drawn true to scale from it, unexaggerated. Stop pedalling downhill
and you freewheel (gravity against the air, to a terminal speed); on the flat or uphill you brake to a stop after 3 s.
`BikarTests/ClimbTests.swift` pins all of this down.

## Testing without the bike

Turn on **Demo bike** in Bike & sensors (set the power it holds, and whether it follows the course's ERG targets or
just holds that power). A ride that used the demo bike at any point is never saved. It earns no XP, levels, badges, records,
form or Strava upload, and it gets no recovery checkpoint. Riding with others, it publishes no result, lap or ghost and counts towards no
race tallies, series or category points, or rankings, and in a calendar race the others don't see it (a private race shows it
as ever). Or use launch arguments (Debug
builds, Xcode scheme → Arguments):

| Argument | Effect |
| --- | --- |
| `-bikar-demo` | Use the demo bike |
| `-bikar-autoride` | Start a ride straight away |
| `-bikar-mode <justRide\|race\|workout>` | Pick the solo mode |
| `-bikar-skiptime <seconds>` | Fast-forward this much ride time (into a workout) |
| `-bikar-workout <id>` | Pick a workout by id (`thr-45`, `ss-60`…), in Workout mode |
| `-bikar-workout ramp-test` | The ramp test |
| `-bikar-hrcap <bpm>` | Hold your heart rate at this in a workout's steady parts |
| `-bikar-sheet workouts` / `-bikar-workout-tab <forYou\|library\|mine\|test>` | Open the workout menu on a tab (Workout mode) |
| `-bikar-workout-kind <recovery\|endurance\|…\|sweetSpot\|…\|cadence\|test>` / `-bikar-workout-length <0–4>` | Open the library filtered to a kind (`Workout.Focus`) and a length band (0 up to 30 min, 1 about 45, 2 about an hour, 3 75 to 90 min, 4 two hours and more) |
| `-bikar-workout-build` | Open the workout menu straight into the workout builder (with `-bikar-sheet workouts`) |
| `-bikar-race-format <road\|points\|elimination>` / `-bikar-laps <n>` | Pick a race's format and laps |
| `-bikar-course <flat\|rolling\|hilly\|mountain\|intervals>` | A road type (used by tests and the setup's Auto map choice) |
| `-bikar-skip <metres>` / `-bikar-skipfrac <0–1>` | Fast-forward into the ride |
| `-bikar-timescale <n>` | Run the ride n× faster |
| `-bikar-landscape` | Rotate to landscape on launch (iPhone; iPads rotate with the device) |
| `-bikar-solo` | Start in Solo (the Solo / With others choice is remembered between launches) |
| `-bikar-window <points>` | Lay the app out as if the window were this wide (check Slide Over and Split View on an iPad) |
| `-bikar-autoresults` | Open results automatically when the ride ends |
| `-bikar-scroll <peloton\|preview>` | Scroll the setup screen |
| `-bikar-sheet <devices\|settings\|profile\|history\|kit\|maps>` | Open a sheet (or the Kit page or the map screen, which fill the window) on launch |
| `-bikar-kit-try` | The Kit page tries kits on without keeping them (nothing saved, synced or sent): for screenshots of a Mac or device whose kit is someone's own. `-bikar-kit <design>`, `-bikar-kit-angle <degrees>`, `-bikar-level <n>` and `-bikar-feats <feats>` show it as if worn, turned, at a level or after feats |
| `-bikar-language <code>` | Start in this language (`en`, `ja`, `ar`, `zh-Hans`, `pt-BR`…; Bikar/Resources/Languages). UI tests pass `-bikar-language en`; `-bikar-sheet language` opens Settings › Language |
| `-bikar-forget-maps` | Delete the maps added before (Your maps), and forget which were hidden and which that come with Bikar were deleted: as a new install, so the maps that come with Bikar are added again |
| `-bikar-no-bundled-maps` | Don't add the maps that come with Bikar on this launch (a device without them, for a test that downloads one) |
| `-bikar-test-map-download <file>` | Debug builds only: every race map download is answered with this file (one of the app's own, `inferno-run.bikarwad`, or a full path), so a test joins a race on a map it hasn't got without going online. Release builds ignore it |
| `-bikar-world <auto\|tour\|coast\|village\|forest\|desert\|alpine\|snow\|city\|grid\|mars>` | Scenery |
| `-bikar-time <auto\|sunrise\|day\|sunset\|night>` / `-bikar-weather <auto\|clear\|rain>` | Time of day, weather |
| `-bikar-dayclock <minutes>` | Start this far into the 75-minute day: 0 sunrise, 12–42 full day (27 noon), 42–60 golden hour and sunset, 60.5–64 dusk, 64–71.5 night, 71.5–75 dawn. Add `-bikar-timescale 30` to watch it move |
| `-bikar-seed <n>` | Fix the course seed |
| `-bikar-map <auto\|lakeside\|eight\|trefoil\|corniche\|geant\|harbour\|highway\|grandtour\|neon\|jezero\|islands\|tour\|corona\|bianca\|saddle\|orchard\|terrace\|summits\|lunga\|corvo\|london\|clapham\|hydepark\|regents\|city\|richmond>` | The map (any map's id) |
| `-bikar-mp`, `-bikar-mp-testnet`, `-bikar-mp-free`, `-bikar-mp-quickrace`, … | Riding with others: see `CONTRIBUTING.md` |
| `-bikar-voices <on\|off>` | Riders speak (Kokoro) or not |
| `-bikar-mute` | No sound at all (soundtrack, crowd, voices, coach). **Use it for every test run** |
| `-bikar.hud.level <simple\|standard\|everything>` | How much data the ride screen shows |
| `-bikar-message <text>` | A rider's message held on the ride screen, to see how its words fit |
| `-bikar-skipfork <metres>` | Fast-forward to just before the first fork |
| `-bikar-skipgate <metres>` / `-bikar-skipseg <metres>` | Fast-forward to before the first power-up gate / timed segment |
| `-bikar-fork-alt` | Take the alternative at every fork |
| `-bikar-cam gate` / `gatefront` | Close beside you (or in front, to one side), inside a warp tunnel's tube: for a rider half way through a warp gate. With `-bikar-perf`, `[gates]` lines say how far you are from the nearest gate |
| `-bikar-no-gates` / `-bikar-classic-looks` | No warp gates and everyone as the plain rider (to compare the cost) / the gates, but the plain rider in every world (the space helmet on Mars) |
| `-bikar-cam <high\|side\|rside\|back\|front\|sidev\|above\|crowd\|crowdclose\|rocket\|rocketclose\|bridge\|bridgeclose>` | Debug camera (`crowd`: the crowd on your right from the road at eye height; `crowdclose`: its front row from the kerb; `rocket`: behind the rider with the Mars starship beside them; `rocketclose`: the starship from near its pad; `bridge`, `bridgeclose`: the Serpentine Bridge side on from the water, on the Hyde Park Loop) |
| `-bikar-relief <1–3>` | Draw the 3D world's heights this many times true (default 2: `RouteMap.relief`); riding stays true. Bakes fitted to the drawn ground (London's bridges) assume the default |
| `-bikar-fov <degrees>` | Hold the chase camera's landscape view at this many degrees top to bottom (by default about 78° across, at most 48° tall) |
| `-bikar-mapzoom <0–1>` / `-bikar-mapfocus <0–1>` / `-bikar-mapyaw <degrees>` | Open the setup screen's map zoomed in on a point of the lap, turned |
| `-bikar-map2d` / `-bikar-mapfull` | Open the setup screen's map in 2D / full screen |
| `-bikar-maptour <0–1>` | Run the setup map's camera on a 30 s loop: in on that point of the lap, along the road, right in, out again (for recording it) |
| `-bikar-mapcycle <seconds>` | Step the setup screen through the map's courses, one every so many seconds (for watching the map change route) |
| `-bikar-streetview <0–1>` | Open Street View at that fraction of the lap once the map is drawn |
| `-bikar-perf` | Log main-thread stalls, node count, render fps and drawable size every 5 s |
| `-bikar-climblog` | Log every ride second: the gradient the physics, the HUD and the 3D road have, the trainer's target and what was sent to it, power and speed (`[climb]` lines) |
| `-bikar-no-street-detail` | Leave out London's street furniture, railings and shop fronts (to measure what they cost) |
| `-bikar-coded-crowd` | Draw every spectator with the figure made in code (to see or measure what the modelled people cost) |
| `-bikar-crowd-anywhere` | Let the crowd stand in what's built beside the roads (`KeepOut`: galleries, spans, the map's placements and set pieces) and in everything its chunk placed but lamps and signs, to see what keeping out of them changes |
| `-bikar-sprint <seconds>` | With `-bikar-timescale 0`: everyone's been sprinting this long (5: down on the drops; 0.3: on the way there) |
| `-bikar-shader-clock <seconds>` | Hold the world shaders' clock at that moment (trees, crowds, flags, water, cloud shadows and stars stopped), so two screenshots can be compared pixel for pixel; with `-bikar-timescale 0` and `-bikar-life-time` the whole view holds still |
| `-bikar-checkpoints` | Checkpoint scripted rides too (rides started by `-bikar-autoride` or the `-bikar-mp-…` hooks don't, so tests never leave a recovery card behind) |
| `-bikar-mac-window <w>x<h>[+<x>+<y>]` | Mac: size (and place) the window, in Mac points, e.g. `760x500` for the iPhone landscape layouts |
| `-bikar-snapshot <png> <seconds>` | Write the window, 3D view included, to a PNG that long after launch (repeatable). The sandboxed Mac build writes it to its container's `tmp` folder (`~/Library/Containers/<bundle ID>/Data/tmp/`); the log says where |
| `-bikar-status <path\|url\|live\|off>` | Where to read the status file (welcome and update messages, `docs/status-file.md`): a local file, another URL, bikar.app, or nowhere. Launches with other `-bikar-` flags skip the check unless this is given |
| `-bikar-status-reset` | Forget which welcome messages and updates were shown, and the saved copy of the status file |
| `-bikar-app-version <1.0>` / `-bikar-app-build <n>` | Pretend to be this version, to see the update messages |
| `-bikar-startup` / `-bikar-startup hold` | Show the startup screen (`Packages/BikarApp/Sources/BikarApp/App/Startup.swift`), which launches with other `-bikar-` flags skip, opening straight on the home screen; `hold` keeps it up, for screenshots. Every launch also logs its steps, timed from the process starting, as `bikar-launch:` lines on standard error and as signposts (`LaunchClock`) |

**Screenshot tour.** `ScreenshotTourUITests` launches every main screen in portrait and landscape and saves a PNG of
each, for checking layouts on each device size. It's skipped unless you give it a folder:

```sh
TEST_RUNNER_BIKAR_SHOTS=/tmp/shots xcodebuild test -project Bikar.xcodeproj -scheme Bikar \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)' \
  -only-testing:BikarUITests/ScreenshotTourUITests
```

`TEST_RUNNER_BIKAR_TOUR=home,ride` picks screens; `TEST_RUNNER_BIKAR_ORIENT=portrait` or `landscape` picks one
orientation. Landscape PNGs come out rotated (the simulator captures the portrait buffer); `sips -r 270` puts them
upright.

`swift test` in `Packages/BikarTrainers` runs the trainers' tests on a fake Bluetooth link: FTMS parsing, the Wattbike
Atom driver byte for byte from traces of the real bike, the makers' own controls, Direct Connect, the shifters, and
whole rides through the hub. `xcodebuild test` runs course and physics tests, fork and map-layout tests (branches meet
at the same height, circuits close, nearest-road search matches brute force), drafting and bot-tactics tests (attacks
burn the reserve, rivals cover you, the lead-out fires, form matters), segment and gate tests, XP/level/badge tests, a
headless race that prints how each opponent finishes against a rider holding target power, and UI tests that drive the
pause/exit flows and a fork.

## What only hardware shows

Most of Bikar is tested in the simulator with the demo bike. The trainers are tested on a fake Bluetooth link, the
Wattbike Atom's driver with the bytes of traces of the real bike (`WattbikeAtomTests`, `WattbikeAtomRideTests`), and
releases never wait on someone riding a trainer. Worth checking on real hardware when you can:

- ERG control is granted and the trainer follows target changes (watch the connection log in Bike & sensors).
- The FTMS "target power changed" status a trainer sends when its own shifters change the target (the bias
  follow-along relies on it).
- Background behaviour: the ride keeps ticking from Bluetooth notifications if you switch to a music app.
- Voices duck your music (and Spotify) and come back up afterwards.
- The soundtrack on the phone speaker/headphones, and that it keeps playing with the screen locked.
- Strava and Spotify sign-in and uploads/controls (need your own developer apps; not exercised here).
- iCloud progress sync between two devices signed in to the same Apple Account (the merge is unit-tested with an
  in-memory iCloud; the real key-value store needs the iCloud capability on the App ID, which automatic signing
  should add the first time you run on a device).
- Polar Verity Sense pairing and reconnection.
- Kokoro on the phone: download and first-load compile time, and synthesis latency (Settings shows the last line's ms).
- 3D frame rate and heat over a long ride on each graphics level, especially Basic on an A12/A13 phone (the
  simulator holds 60 fps on every level, so only a device shows the difference). On an iPad, run
  with `-bikar-perf` and check the drawable size and whether the frame-rate watchdog steps the resolution down.
- The launch on a phone and an iPad: the launch screen's wordmark, the startup screen taking over from it without a
  jump, and how long each takes (run from Xcode, the `bikar-launch:` lines show it), especially the first launch after
  installing.
- On the Mac: Bluetooth to a trainer and the Verity Sense, and ERG over a long ride with the window covered; iCloud
  progress sync (needs the signed build, see [Mac](#mac)); Strava and Spotify sign-in; Kokoro's download and first
  compile; the Local Network prompt; staying online with the window minimised; and the Ride menu.

To listen to the soundtrack without the app, compile `Packages/BikarApp/Sources/BikarApp/Audio/SynthCore.swift` with a small
`main.swift` for macOS and render to WAV.
