# Architecture

## Targets

| Target | What it is | Sources |
|---|---|---|
| `Bikar` | The rider app: one universal build for iPhone and iPad (iOS 18), and the same target built for the Mac with Mac Catalyst (the iPad interface in a window, macOS 15, sandboxed) | `Bikar/` (its `@main`, Info.plist, entitlements and resources), the `BikarApp` package (`BikarApp` and `BikarUI`), and through it the `BikarCore`, `BikarTrainers` and `BikarEngine` packages |
| `BikarMaps` | Bikar Maps, the map studio: a Mac Catalyst app (Optimize for Mac) that opens, edits, checks and test-rides maps | `BikarMaps/`, Bikar's resources, the `BikarApp` package and the others it links |
| `BikarMonitor` | A native Mac app: watches the peer-to-peer network (who's riding where, people and bots, races, links) and runs a fleet of bots (macOS 15) | `Monitor/`, the `BikarCore` package |
| `bikar` | Command-line tools: bots (`swarm`), scale test, maps, events, private codes, moderation keys | `Tools/bikar/`, the `BikarCore` package |
| `BikarCoreTests` (scheme `BikarSharedTests`) | Fast Mac tests of everything shared (protocol, maps, rules, workouts, three peers talking in memory, bots racing in memory) | `Packages/BikarCore/Tests/BikarCoreTests/` |
| `BikarNetTests`, `BikarWireTests`, `RelayKitTests` | The network on a simulated internet, the wire format and the relay (`swift test` in `Packages/BikarNetwork`, its own repository) | `Packages/BikarNetwork/Tests/` |
| `BikarTrainersTests` | Trainers without a radio: FTMS parsing, and each driver byte for byte on a fake link (`swift test` in `Packages/BikarTrainers`) | `Packages/BikarTrainers/Tests/` |
| `BikarTests`, `BikarUITests` | Tests of the app (courses, physics, bots, soundtrack, UI flows); `BikarTests` also runs on the Mac (Mac Catalyst) | `BikarTests/`, `BikarUITests/` |
| `BikarMapsTests` (scheme `BikarMaps`) | Tests of Bikar Maps: making maps from GPX and OpenStreetMap, the editors' changes to a map's files | `BikarMapsTests/` |

Everything the app, the monitor and the CLI share is one local Swift package, `Packages/BikarCore` (`import
BikarCore`): courses, maps and set laps, physics, solo modes and workouts, the calendar, race rules, names, bots, and
Bikar's messages on the network. It's plain Foundation and simd (`Profile.swift` uses UIKit where there is one), so it
builds and tests on the Mac with `swift test`, and builds with open-source Swift on Linux ("BikarCore on Linux", below). It depends on `Packages/BikarNetwork` (BikarNet and BikarWire, the network's own repository, as a submodule) and re-exports both, so `import
BikarCore` brings the network types too. The trainers are a package of their own, `Packages/BikarTrainers` (`import
BikarTrainers`), which the app links: Bluetooth (`BLEManager`, the only code that touches CoreBluetooth), the standard
control (`TrainerControl`: FTMS ERG, simulation grade, Cycling Power, heart rate), the hub the rides read
(`TrainerHub`, and the demo bike), and a driver for each trainer with Bluetooth calls of its own (`Drivers/`, one file
each, listed in `TrainerDrivers`; its README says how to add one). Drivers and the control talk to the trainer through a
`TrainerLink`, so their tests run on a fake one. The graphics and game engine is `Packages/BikarEngine`, three
libraries:

- **`BikarWorld`**, the world with no drawing in it: a map's world as data (`World/`: `WorldModel`, `RouteMap`,
  `RideTrack`, the city's data, the day's clock), what a ride tells whatever draws it (`Scene/`: `SceneFeed` and its
  plain values, `RiderFrame`, `RiderLook`, `RiderTag`, `SceneShots`), and the race's own furniture as places along
  the road (`Race/`: `RouteDressing.Race`, its arches and power-up gates). It imports Foundation, simd, os and
  BikarCore only: never SceneKit, UIKit or SwiftUI.
- **`BikarEngine`** (`Ride3D/` and `MapTable/`), the drawing: it builds a ride's world from a map, streams its
  terrain and roadside, draws the riders a `SceneFeed` gives it, and the home screen's map table. It re-exports
  `BikarWorld` and `BikarModelKit`, so `import BikarEngine` brings both.
- **`BikarModelKit`**, the models' reader: OBJ, textures, materials, no UIKit, so Bikar Models links it alone.

The app's screens and Bikar Maps link the engine; the app's logic links only `BikarWorld`. What only the app knows
(your kit, the soundtrack, screenshots) it answers through `SceneFeed` and `SceneShots`. A rider's kit and name tag
cross as plain values: colours as numbers, a jersey by its design's id, a map skin's pictures and armour by name
(`RiderLook`), a tag as its emoji, name and colour (`RiderTag`); the engine makes its colours, pictures and models from
them in one place (`RiderNode.Look.init(_: RiderLook)`, `RetroTextures.label(_: RiderTag)`). `AppShell.start()` at
launch starts the engine (`Engine.start()` connects the models' reader to the engine's pictures). The engine holds no
map and no model: everything it draws is the content, `Content/` (tomfry/bikar-content, a submodule): `Base/`,
`Maps/`, `Cities/`, `ExampleMaps/` and `community/maps/`, copied into the apps as they're built. The project is generated from `project.yml` with XcodeGen. Signing comes
from `Config/Local.xcconfig`, which isn't shared; copy `Config/Local.xcconfig.example`.

The app itself is `Packages/BikarApp`, which Bikar and Bikar Maps both link, as two libraries:

- **`BikarApp`**, what the app does: its model (`AppModel`: your profile and settings, rides, progress, workouts and
  plans, and the services that reach the outside world: Strava, Health, intervals.icu, TrainingPeaks, Spotify,
  bikar.app's status file and gallery, the maps you add), a ride on your own (`RideEngine`) and with others
  (`NetworkService`, `MultiplayerSession`), the soundtrack and the riders' voices, and what's kept on the device and in
  iCloud. It has no screens and no drawing, so another front end (an Android app, say) could drive it. **The rule:
  nothing under `Sources/BikarApp` imports `BikarUI`, `BikarEngine`, UIKit, SceneKit or SwiftUI**, and its target
  depends on `BikarWorld`, not on the engine. What it needs of the device's screens it asks through `AppPlatform`
  (statics the screens' side sets at launch, in `AppShell.start()`: mirroring for right-to-left languages, opening
  another app, phone or tablet), and the ride's screenshots come to `RideShots` through `SceneCamera`. What's left
  of Apple's in it is below UIKit: Observation, AVFoundation (the soundtrack and voices), HealthKit, Photos,
  CryptoKit, Security and `os`.
- **`BikarUI`**, what you see: every screen and its parts (`Theme`, the home screen, the map screen, the ride screen
  and its HUDs, the summaries, Settings), the window's root (`LaunchView`, `RootView`) and the Ride menu, drawn from
  `BikarApp`'s model. It holds what is really UIKit's too: `AppShell` (what each app does first at launch), the
  share sheet (`RaceShare.swift`) and the Mac's windows (`MacWindows.swift`).

The `Bikar` target keeps only its `@main` (`Bikar/App/BikarApp.swift`, the `BikarMain` struct), its Info.plist and
entitlements, and its resources (`Bikar/Resources`: the languages, the asset catalogue and the icon, the kit's
jerseys, and `PrivacyInfo.xcprivacy`, what the App Store is told it collects and why it uses Apple's restricted calls). The code reads those from the running app's own bundle (`Bundle.main`: `tr()`, SwiftUI's strings, `Image`
and `Color` by name), so each app that links the package carries them. What differs between the two apps is set at
launch, before the model is made (`AppConfiguration`: Bikar Maps doesn't add the maps that come with Bikar). Only what
another module uses is `public`.

Screens pick their layout from the window's size, not the device (`Room` in `BikarUI/Components/Theme.swift`): an
iPad in Slide Over gets the iPhone layout, and a big Stage Manager window gets the iPad one, and the same goes for
a Mac window as it's resized. The ride view renders to a pixel budget (`BudgetedSCNView` in `RideSceneView.swift`)
and steps its resolution down if the frame rate sags. Below the screen's resolution, on a GPU that can run MetalFX's
spatial scaler (Apple's chips; not an Intel Mac or the simulator), the picture is brought up to the screen's pixels by
it rather than stretched by Core Animation (`SceneUpscaler`, decided by `GraphicsProfile.upscaled`): SceneKit's
`SCNRenderer` draws the same scene, delegate and camera into an anti-aliased texture (4× on Smooth, which has no sun's shadows to lose by it, 2× otherwise; `-bikar-aa` sets it) at the render scale, on a
thread of its own at the display's pace, and the scaler writes the drawable of a Metal layer laid under the view's
overlays. The SCNView then draws nothing itself. It keeps the gestures and the overlays, and answers what's asked of the
3D view from the upscaler: `projectPoint` and `unprojectPoint` (the name tags, Bikar Maps' pointer) worked out from the
camera as SceneKit does, hit tests, `prepare`, `snapshot` (the screenshots, `-bikar-snapshot`) and SceneKit's counters.
SceneKit reads the view's own properties on its render queue, so they aren't overridden: the scene, the anti-aliasing
and the frame rate go through `BudgetedSCNView.show`, `drawnAntialiasing` and `drawnFramesPerSecond`.
`-bikar-metalfx on|off` forces it either way for comparisons.

The world is made and lit in sRGB, and shown in Display P3 where the screen has it (`WideColour`). The last step of the
picture's finish (`WorldShaders.gradeDecl`) turns its numbers into P3's: the same colours, but those already at sRGB's
edge (deep skies, the sea, kit, neon) go on towards P3's; skin, stone, greys and whites stay put. It's in the table the
camera's effects already read, and the pixels stay 8 bits a colour, so it costs no pass and no
bandwidth: the layer is tagged P3. (MetalFX's spatial scaler takes no 32-bit format wider than that.) Snapshots and ride pictures are
tagged P3 too. On an sRGB screen, and on Smooth, the picture stays sRGB; `-bikar-wide off` shows that anywhere.

The Mac build is the iOS target with `SUPPORTS_MACCATALYST` and the iOS bundle id (one App Store record, one iCloud
key-value store). Its sandbox entitlements (Bluetooth, network client and server, user-selected files) come from
`ENABLE_*[sdk=macosx*]` build settings in `project.yml`, so `Bikar.entitlements` stays as the iOS app has it.
Bikar Server (`BikarMonitor`) runs in the App Sandbox with the hardened runtime, with network access and nothing
else (`Monitor/BikarMonitor.entitlements`): it's the one Bikar app the internet can reach unasked, as a relay on a
forwarded port. Its identities, bots and settings live in its container; `Monitor/container-migration.plist`
has macOS bring them in from `~/Library/Application Support/BikarMonitor`, where an unsandboxed build kept them, on the
first sandboxed launch.

Bikar Maps (`BikarMaps/`, the map maker's Mac app) is a Mac Catalyst target of its own (Optimize for Mac) that compiles
only `BikarMaps/` and links the app's own code (`BikarApp` and `BikarUI`) and the engine, with Bikar's resources
beside it; at launch it sets `AppConfiguration.addsBundledMaps` off. Its Street View and test rides are Bikar's own
`RideScene` and `RideEngine`, and its test rides Bikar's ride screen (`RideView`), with a few hooks they leave alone in
Bikar (a free camera, `RideEngine.timeScale` and `takesNudge`, `MapPlacements.shownFolders`,
`TrainerHub.demoTimeScale`). It's
sandboxed (`BikarMaps/BikarMaps.entitlements`: network, Bluetooth, user-selected files, Downloads, and
`~/Documents/Bikar Maps/`, where its maps live as folders). Its map maker (`BikarMaps/Create/Core`) and OpenStreetMap
scenery (`BikarMaps/Create/OSM`) use only Foundation and BikarCore, so the `bikar` tool builds them too (`bikar map
from-gpx`). Its tests are `BikarMapsTests` (scheme `BikarMaps`).

What differs on the Mac is in `BikarApp/App/MacApp.swift` (keeping awake and out of App Nap while riding),
`BikarUI/App/MacWindows.swift` (the minimum window), `BikarUI/App/RideCommands.swift` (the Ride menu) and a few `#if targetEnvironment(macCatalyst)` lines: the
network stays up when the window is hidden, the TCX file is saved with a save panel, and `SynthCore` imports CoreAudio.
Two Catalyst quirks are handled for every platform: the ride's full-screen covers are given the `AppModel` explicitly
(on the Mac a cover doesn't inherit it), and the home screen's 3D preview is taken down while a ride covers it (on the
Mac the home screen stays in the window underneath and would go on drawing).

## BikarCore on Linux

BikarCore builds with open-source Swift for Linux, as the stand-in for Android and Windows: the same toolchain, the
same Foundation (swift-corelibs-foundation), none of Apple's frameworks. To check, from a Mac, with the swift.org
toolchain of Xcode's Swift version and its Static Linux SDK (the two the relay is built with:
`Packages/BikarNetwork/docs/relay.md`):

```sh
cd Packages/BikarCore
BIKAR_LINUX=1 TOOLCHAINS=swift swift build --target BikarCore --swift-sdk aarch64-swift-linux-musl
# x86_64: --swift-sdk x86_64-swift-linux-musl. On Linux itself: swift build, and swift test for its tests
# (the Static Linux SDK has no XCTest, so the tests can't be cross-built from a Mac)
```

Nothing changes on Apple's platforms: every stand-in is behind `#if`, and Apple builds call Apple's own.

| Apple's | Elsewhere | Where |
|---|---|---|
| CryptoKit (SHA-256, signatures) | swift-crypto, the same API; a dependency only of a Linux build (`BIKAR_LINUX`, as BikarNetwork's manifest has it) | `Package.swift`; `#if canImport(CryptoKit)` at each import |
| Compression (a `.bikarwad`'s deflate) | zlib, behind the same two functions, `MapPackage.deflate` and `inflate` | `Maps/MapPackage.swift`, `Sources/CZlib` |
| simd's free functions (`simd_distance`, `simd_cross`…) | BikarCore's own, which compute what Apple's do on arm64 bit for bit: the same order, fused where Apple's are fused, and Float `normalize` through NEON's reciprocal square root as the Arm manual defines it. SimdParityTests checks each against Apple's on the Mac | `Model/PortableSimd.swift` |
| `String.LocalizationValue` and the bundle's string tables (`tr`) | `PortableLocalizationValue` makes the same keys from the same literals, and `StringsTable` reads the same `Localizable.strings` files, from a folder the app there gives `Localizer.shared.stringsFolder`. Without the files it's the English | `Language/PortableLocalization.swift`, `Language/Language.swift` |
| Metal (which graphics level suits the chip) | no chip is known: the middle level, no Ultra | `Model/Profile.swift` |

The vector types (`SIMD2`, `SIMD3`) are Swift's own, and Observation and Synchronization come with the toolchain. The
platform's maths library (`sin`, `pow`, `exp`…) is called as it is everywhere, and whether those agree bit for bit
across platforms isn't known: IEEE 754 fixes the four operations and square root, but each platform's maths
library may round `sin` or `pow` differently in the last bit, and a lap's physics hash or a close finish mustn't
depend on the chip. So before anything off Apple's platforms (or an Intel Mac, whose `cross`, `mix` and Float
`normalize` differ from arm64's) rides with others, it has to be shown to agree with an Apple silicon Mac to the exact bit:
every course's id, index and physics hash, rides of each course from a fixed seed, and the maths functions over many
inputs. If anything differs, the code that decides a course or a ride needs maths functions of Bikar's own, brought in by a
release every rider must have.

## Folders

```
Bikar/          the app target: its @main (App/BikarApp.swift), Info.plist, entitlements, and Resources/ (the
                languages, the asset catalogue and icon, the kit's jerseys)
BikarMaps/      Bikar Maps, the map studio (its README)
Content/Maps/   the built-in packs (velora, london, richmond) and their index, maps.json
Content/Base/   Bikar's own look as data (`base:`), laid out as a map's folder: models/ in folders by kind (riders/,
                people/, trees-and-plants/, houses/, scenes/…), OBJ and the Blender-made USDZ, with catalog.json;
                materials.json, theme.json and the base's books (country, crowds, herds, flocks, houses, outfits) at its top.
                `BaseFolder` (BikarCore) says where
Packages/
  BikarApp/     the app itself, which Bikar and Bikar Maps link (Package.swift)
    Sources/BikarApp/   what the app does, with no screens or drawing (it never imports BikarUI, BikarEngine, UIKit,
                        SceneKit or SwiftUI)
      App/          the app model (solo vs with others, settings, the services), the launch (Startup, LaunchClock,
                    FirstRun), the rider's language, the Mac's differences (MacApp), what each app sets
                    (AppConfiguration), what the screens' side answers for it (AppPlatform)
      Ride/         single-player engine (race formats, the workout clock), the chatty bots, the coach's voice, the
                    riders' voices, the 3D scene's feeds, and RideCore: what both kinds of ride share (the trainer's
                    gears, ERG or GEARS, and the per-second record)
      Multiplayer/  NetworkService (identity, node), MultiplayerSession (the ride with others), the ledger's feeds,
                    map ratings, hosting fill bots
      Services/     Strava, Health, intervals.icu, TrainingPeaks, Spotify, bikar.app's status file and gallery, the
                    maps you add and download, the ride's screenshots, uploads to try again
      Audio/        the generated soundtrack (SongPlan writes the song, SynthCore plays it)
      Storage/      progress (a per-device ledger, merged across devices through iCloud), ride history, ride
                    checkpoints, fitness, workouts and plans
    Sources/BikarUI/    what you see: the SwiftUI screens
      App/          launch (AppShell), the window's root (LaunchView, RootView), the Ride menu, the Mac's windows,
                    window snapshots
      Components/   Theme, dialogs, headers, the startup screen, the Mac's scaling, the rider's language
      Home/, Ride/, Multiplayer/, Summary/, Settings/, Fitness/, Plans/   the screens, by where they show
  BikarEngine/  the graphics and game engine (Package.swift): BikarWorld (World/, Scene/, Race/: the world's data
                and what a ride tells the scene, no drawing), BikarEngine (Ride3D/, MapTable/: the drawing) and
                BikarModelKit (the models' reader)
  BikarCore/    the shared code as a Swift package (Package.swift; its tests in Tests/BikarCoreTests)
    Sources/BikarCore/
      Model/        courses, maps and set laps (MapLibrary, MapLap; the packs: Maps/BuiltInPacks), solo modes (SoloModes: Just ride,
                    Race, Workout, each laid on laps of the route's own road), workouts and the coach (Workouts; each
                    workout and its script is a JSON file read by WorkoutFile and WorkoutCatalog, see
                    docs/workout-format.md), physics, drafting, scenery, gamification
      Resources/Workouts/   the workouts that come with the app, one JSON file each (a package resource)
      Maps/         map files: the canonical JSON, packages, signing, validation, downloads (docs/map-format.md), and
                    .bikarwad maps (AGENTS.md): Bikar's own zip reader and writer (MapZip), the map's folder and ID
                    (MapWad), theme.json, skins and cast, and their checks (MapWadCheck); the built-in packs
                    (BuiltInPacks); the ground's heights (HeightGrid)
      Models/       the readers of a map's books and models: OBJ, materials, props and scenes, the landmark book, the
                    city and sign kits, villages, roadside, life, structures, viewpoints, the drawn map (ChartBook)
      Multiplayer/Network/  Bikar's messages on the network: cards, rider state, PeerNode (the game's view of a MeshNode)
      Multiplayer/  events and calendar, race rules and scoring, names and flags and moderation, lap riders, the
                    ride leader
      Bots/         network bots: styles and the power model (BotBrain), fleets and the roster of bot IDs (BotFleet),
                    one bot as a peer (NetBot), and the engine that runs a fleet (BotEngine)
  BikarTrainers/ smart trainers and heart-rate sensors over Bluetooth as a Swift package (its tests in
                Tests/BikarTrainersTests, run without a radio)
    Sources/BikarTrainers/
      BLEManager    CoreBluetooth: scanning, connecting, finding services; the connected trainer as a TrainerLink
      TrainerControl  the standard control (FTMS ERG, simulation, taking and handing back control), what the
                    trainer sends, and its driver
      TrainerHub    the live power, cadence and heart rate the rides read, the ERG send policy, the demo bike
      SensorConnection  the trainer, power meter and heart-rate strap kept connected: again when one drops, fails to
                    connect or (not the trainer: SilenceWatch) goes quiet in a ride, with waits that grow
                    (ReconnectWatch)
      BonjourBrowser  looking for trainers and shifters on the network, started again if the system fails it
      FTMS          the standard messages (FTMS, Cycling Power, Heart Rate)
      TrainerDriver, TrainerLink   what a driver is, and how it talks to the trainer
      Drivers/      one file per trainer with calls of its own (WattbikeAtom), the registry (TrainerDrivers), and
                    README.md: how to add a trainer
  BikarNetwork/ the peer-to-peer network, a repository of its own (tomfry/bikar-network, a submodule) with no cycling
                in it: BikarNet (addresses, IPv4 and IPv6, the UDP socket, identities and link codes, the wire format,
                the DHT and Bonjour, reliable gossip, and MeshNode: links, hole punching, relays, presence), BikarWire
                (what Bikar's apps say over it), RelayKit and bikar-relay (a relay for a server). Its README, docs and
                tests are in the folder
Monitor/        the Mac monitor, and its Bots pane
Tools/bikar/    the CLI
docs/           this, the protocol, the map formats, the map gallery, the status file, the ledger, textures, workouts
                and training
```

## The engine and the maps

Only the engine is code. Every map, Bikar's own included, is a folder of data in the `.bikarwad` format (AGENTS.md is
its specification), and no engine code is there for one map only.

- **The packs.** Bikar's maps are three folders in `Content/Maps/` (the app's `Maps/`): `velora`, `london` and
  `richmond`, each a map's folder like anyone's (map.json, models, textures, scenes and the books beside them), and
  `maps.json`, the index of the packs' order and the calendar's maps. Each map.json is its pack's source, changed in
  place by the map tools in the content repository (`Content/tools`: London's courses, Velora's roads) and checked by
  `bikar map check --packs`.
- **`BuiltInPacks`** (BikarCore) finds the folder (the app's bundle, `BIKAR_MAPS`, or a checkout), reads the index and
  each pack, and turns its routes into the app's maps through `MapFile.rideDesigns`, the door a map someone adds goes
  through too; `MapLibrary.all` is their routes in order. The world builder takes a route's world from
  `BuiltInPacks.pack(of:)`, and models by `library:name` through `ModelLibrary` (`base:` is `Content/Base`,
  a pack's name its own folder).
- **The engine** (`Packages/BikarEngine`: `BikarWorld/World/`, `BikarEngine/Ride3D/`) is features any map can use, each driven by a file in the
  folder: terrain (`heights.png`, coasts, lakes), villages (`villages.json`), roadside scenes (`roadside.json`), what
  moves (`life.json`), what the roads build (`structures.json`), a city from its data's footprints (`city-kit.json`,
  `signs.json`), landmarks and set pieces (`landmarks.json`), viewpoints (`viewpoints.json`), props and scenes, and the
  drawn map on the setup screen's table and the home card (`chart.json` with its picture, or painted by `MapChart`). The
  map screen's worlds (their tiles, blurbs and which packs' courses are theirs) are `maps.json`'s `worlds`.
- **The guards.** `EngineNamesNoPlaceTests` fails if engine code (all of the app's, the server's, Bikar Models' and the
  packages' Swift) names a map or a place. `BuiltInPacksTests` holds
  every route's id, network number and physics hash, and checks each pack's folder as `bikar map check` checks anyone's.

## How a ride with others works

```
Trainer ─power─▶ MultiplayerSession ──RiderState──▶ NetworkService ─▶ PeerNode ─UDP─▶ other riders
                   │  ▲                                                  ▲   │
                   │  └──── riders, crossings, thumbs (NetEvent) ────────┘   └─ DHT / Bonjour / peer exchange
                   ▼
             SceneFeed ─▶ RideScene / SceneRenderer (pooled rider nodes, placed by road and lane)
```

- **`PeerNode`** runs everything network-side on one serial queue: discovery, hole punching, relays, state fan-out by
  distance, gossip, clock offsets. The app reads a thread-safe `NetSnapshot` and receives `NetEvent`s.
- **`MultiplayerSession`** (main actor) owns your rider:
  - physics on the set lap (`LapRider`), with lanes and drafting (`LaneDraft`);
  - the matches gauge (`WPrimeBalance`), sitting in, the sprint, the tuck, forks and power-ups;
  - the ERG target;
  - crossings and standings (`RaceScoring`);
  - recording, and plausibility checks on other riders.

  It extrapolates remote riders between updates (people and bots alike: a bot's card says it's a bot, and it's
  drawn as a robot) and adds the two riders worked out on the phone: the group ride's leader and your ghost.
- **The 3D world** takes riders through the `SceneFeed` protocol, so single-player (`RideEngine`) and multiplayer use
  the same renderer. Multiplayer gives it a fixed pool of 24 rider nodes, re-skinned (`RiderNode.setLook/setLabel`)
  as riders come and go, and places each by `(line, s, lane)`.

## Determinism

Anything that must match across phones is data or a pure function:
- the set lap and its physics hash;
- race IDs, the calendar and private codes;
- the ride leader, from its trace;
- scoring, from signed crossings;
- the women's and age rankings within a race (`RaceRankings`), from the standings and what riders' cards say.

Rendering and scenery are free to differ between versions. Bump `MapLap.rulesVersion` when a change would move a
gradient or a banner.

## Progress across devices

`ProgressStore` (`BikarApp/Storage/Progress.swift`) shows and scores against `progress`: every device's ledger entry
merged (`ProgressMerge` in `BikarApp/Storage/ProgressSync.swift`). Each device writes only its own entry, to its file
(`progress-ledger.json`) and to iCloud's key-value store as `progress.<device id>`, so nothing one device writes can
overwrite another's. A change is recorded as the difference between two merged views: XP and totals as deltas,
records, bests, badges and biomes as new values, kit, goal, streak and form with a stamp (latest wins).

| Field | Merged as |
|---|---|
| XP, distance, ascent, time, rides, power-ups, wins and losses per rival | sum |
| Power records | highest (with its date) |
| Segment and course bests | lowest |
| Badges, biomes | union (a badge keeps its earliest date) |
| Last ride day, challenge day | latest |
| Streak | the one with the latest ride day |
| Kit, weekly goal, form per rival | latest change |
| Racing category: category points per category | sum |
| Racing category: promotions | union (earliest date) |

Your racing category isn't stored as such: it's worked out from the merged record (`CategoryLadder.category`):
placement from declared W/kg, raised to the highest promotion, then up one for each category where the points
reach 10. So two devices that each pass 10 points offline promote you once, and points earned on either count.

The device id is a UUID made on first launch. A reinstall gets a new one; the old entry stays in iCloud and still
counts. The id is also kept in the Keychain "this device only", so a backup restored onto a second device notices
and takes a new id instead of sharing an entry.

## Ride checkpoints

While a ride is running, `AppModel` saves a `RideCheckpoint` every 30 seconds (once the ride is over a minute old)
and when the app goes to the background: the record, the `RideFacts` it's scored on, and the samples, written off
the main thread to `current-ride.json`. Ending a ride normally deletes it. At launch a leftover one moves to
`Interrupted rides/`, and the home screen offers to save it (scored, added to history, summary shown, Strava if
automatic) or discard it.

## Testing at scale

- **Bots** (`Packages/BikarCore/Sources/BikarCore/Bots`): the Mac app's Bots pane and `bikar swarm` run the same engine.
  Each bot is a peer with its own identity (kept on disk), UDP socket and `PeerNode`; the engine rides them all ten
  times a second on one queue: power from W/kg and style (`BotBrain`), drafting and sitting in, the calendar's group
  rides and races (pen, crossings, results), then back to laps. Run the app with `-bikar-mp-testnet` and the monitor on
  "Test network" to ride with them.
- **`bikar scale --riders 2000`** runs thousands of riders over an in-memory network with latency and loss, and
  reports bandwidth, links, and how many nearby riders each rider can actually see.
