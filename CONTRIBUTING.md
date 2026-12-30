# Contributing to Bikar

## Build it

You need a Mac with Xcode 26, its iOS simulator, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone --recurse-submodules https://github.com/tomfry/bikar.git
cd bikar
xcodegen generate
open Bikar.xcodeproj
```

Choose the **Bikar** scheme and an iPhone simulator, and press Run. You don't need a developer account for that, or a
trainer: turn on the demo bike (Bike & sensors), or launch with `-bikar-demo`.

- **The submodules** are the network (`Packages/BikarNetwork`, tomfry/bikar-network) and the content Bikar draws
  (`Content/`, tomfry/bikar-content, several hundred megabytes). If you cloned without them, run
  `git submodule update --init`.
- **The project file is generated** from `project.yml` and isn't in the repository. Run `xcodegen generate` again after
  pulling, and after adding or removing a file.
- **For a phone, or the Mac app,** run `cp Config/Local.xcconfig.example Config/Local.xcconfig` and put in your Apple
  developer team and a bundle ID you own. Git ignores the file. The app uses iCloud and HealthKit, so the App ID needs
  both, which takes a paid developer account.
- **The simulator names** in the commands below are examples: `xcrun simctl list devices available` lists yours.
- **Python 3** runs the tools in `Tools/` and `Content/tools`. You only need them to change what they make.

### Bikar Models

The authored models come with the content submodule. To add the previews of objects built in code, run the
[model export test](BikarTests/ModelExport.swift) once. Use a simulator installed on your Mac.

```sh
TEST_RUNNER_BIKAR_MODELS="$PWD/Tools/ModelViewer/Generated" xcodebuild test \
  -project Bikar.xcodeproj -scheme Bikar -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:BikarTests/ModelExport
xcodegen generate
```

## Keep everything in sync

Everything that rides together must be built from the **same source tree**, so every copy has the same maps and
riding rules:

- the iPhone and iPad app;
- the Mac app (Mac Catalyst);
- the Mac monitor, including the bots it runs;
- `bikar swarm` and `bikar node`.

Riders on different map versions don't meet. A race's ID includes each map's physics hash, so different versions
end up in different races. Free rides place riders by lap distance, so a rider whose lap is a different length
appears in the wrong place.

**After any change to maps, `MapLap`, `CourseGenerator`'s lap fitting or the riding rules:**

1. Run `Tools/build-all.sh`. It builds all four from this tree into `build/` and writes `build/MAP-VERSION.txt`, which
   holds each map's lap length and physics hash. It's quick to compare between machines. If one won't build it stops there,
   says where that build's log is (`build/logs/`), and leaves `MAP-VERSION.txt` as it was.
2. Redeploy everything, not just one part:
   - reinstall the app on every phone, iPad and Mac from Xcode;
   - restart the monitor from `build/mac/Build/Products/Release/BikarMonitor.app` and redeploy its bots;
   - restart any `bikar node` or `swarm` from `build/mac/Build/Products/Release/bikar`. (Both are Release builds: a Debug one runs the
     network's code unoptimised.)
3. If riding changed on purpose, bump `MapLap.rulesVersion`, so old and new versions never race each other.
4. For a release (the maintainers' part), ship the iOS, iPadOS and Mac apps and update the bots and nodes on the same day.
   Riders still on the last version keep meeting each other, but not the new one.

`bikar maps` prints the same table from any build, so you can check a running bot host against `build/MAP-VERSION.txt`.

## Ride with others while developing

The test network keeps development traffic away from real riders.

### Seed the test network with bots

Either from the Mac app: run **BikarMonitor**, open **Your bots**, choose "Test network", set up the fleet and press
**Deploy**. Or from a terminal:

```sh
xcodebuild -project Bikar.xcodeproj -scheme bikar-cli -configuration Release -destination 'platform=macOS' -derivedDataPath build/mac build
build/mac/Build/Products/Release/bikar swarm --riders 30 --maps london,lakeside --race
```

`bikar swarm` takes `--wkg 2.0-4.2` (the ability range), `--mix climber=3,sprinter=1,pace=0` (style weights),
`--every-category` (share the bots evenly over categories A to D, from 2.0 to 4.6 W/kg unless `--wkg` says otherwise),
`--women 0.3` (the share of women, 30% unless you say), `--ages 20-75` (the range of racing ages), `--race` (join the calendar's races too, each bot in its own category's race), `--dht` (announce on the internet
DHT), `--no-lan`, `--network main` and `--minutes N`. Its bots live in `~/.bikar/bots`. Both share the engine in
`Packages/BikarCore/Sources/BikarCore/Bots`, so they ride the same way. To race against bots in every category, use the monitor's **Fill every
category, A to D** or `bikar swarm --every-category --race`; `bikar events` lists each race's category race IDs.

Then run the app with `-bikar-demo -bikar-mp -bikar-mp-testnet -bikar-mp-name You` and add `-bikar-mp-free` to
start a free ride straight away: the bots show up as robots. The monitor shows people, bots and who runs them. To run
the monitor with bots straight away (and save a summary picture of them after 25 seconds):

```sh
open BikarMonitor.app --args -monitor.network bikar-test-2 -bots 20 -deploy-bots -pane bots \
  -snapshot ~/Library/Containers/<your bundle ID>.monitor/Data/tmp/bots.png
```

The monitor runs in the App Sandbox, so it can only write the picture inside its own container: give a path there
(its bundle ID is `BIKAR_BUNDLE_ID` from `Config/Local.xcconfig` with `.monitor` added). Anywhere else, such as
`/tmp/bots.png`, it writes nothing and shows no error.

For a picture of the window itself, find its window number and use `screencapture -x -o -l <number> window.png`,
which captures that window and nothing else.

To ride a whole calendar race in the simulator against the bots, hands off, with pictures of the pen, the race,
the results and your category card afterwards (`bikar events` gives the start; run it in the 10 minutes before):

```sh
TEST_RUNNER_BIKAR_RACE_SHOTS=/tmp/race TEST_RUNNER_BIKAR_RACE_START=<start, Unix seconds> xcodebuild test \
  -project Bikar.xcodeproj -scheme Bikar -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -only-testing:BikarUITests/ScreenshotTourUITests/testCategoryRace
```

Add `TEST_RUNNER_BIKAR_RACE_HARDER=50` to tap the effort + button 50 times in the pen (+100%: a rider stronger
than their category, to see a promotion), or `TEST_RUNNER_BIKAR_RACE_QUICK=1` for a one-lap private race 40 s after
launch instead of the calendar's next race.

For the women's and age rankings, give the simulator's rider a year of birth and gender in **Rider**, then run
`testRankingsInARace` the same way with `TEST_RUNNER_BIKAR_RANK_SHOTS=/tmp/rank` (and the race's start): it switches
the live standings to Women and to your age band, then the results, and saves the ride. `TEST_RUNNER_BIKAR_RACE_QUICK=1`
rides a private race instead, `TEST_RUNNER_BIKAR_RANK_PRESELECT=women` starts on the women's ranking and
`TEST_RUNNER_BIKAR_RANK_LIVE_ONLY=1` stops after the live standings. `testRankingsInASavedRide` opens the latest ride
from history and switches its results.

| Launch argument | Effect |
|---|---|
| `-bikar-mp` | Start in "with others" mode |
| `-bikar-mp-testnet` | Use the test network |
| `-bikar-mp-name <name>` | Set your rider name |
| `-bikar-mp-map <id>` | The free-ride map |
| `-bikar-mp-free` | Start a free ride on launch |
| `-bikar-mp-skip <m>` | Start the free ride this far round the lap |
| `-bikar-mp-quickrace` | A one-lap private scratch race starting in 40 s |
| `-bikar-mp-practice` | A practice race against fill bots your device runs, with the coach, starting in 75 s |
| `-bikar-mp-event` | Join the calendar's next open race |
| `-bikar-mp-ranking <women\|age>` | Show the standings and results as the women's or your age band's ranking to begin with |

## Tests

```sh
(cd Packages/BikarNetwork && swift test)                                                             # the network, on a simulated internet
(cd Packages/BikarCore && swift test)                                                                # the shared code (maps, rules, workouts, bots)
(cd Packages/BikarTrainers && swift test)                                                            # trainers: FTMS and each driver, on a fake link
xcodebuild -project Bikar.xcodeproj -scheme BikarSharedTests -destination 'platform=macOS' test     # the same BikarCore tests, from Xcode
xcodebuild -project Bikar.xcodeproj -scheme Bikar -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project Bikar.xcodeproj -scheme BikarToolsTests -destination 'platform=macOS' test      # Bikar Server's and the bikar tool's own files (starts neither)
build/mac/Build/Products/Release/bikar scale --riders 1000 --seconds 40                              # network at scale
```

The shared code (courses, maps, physics, workouts, the calendar, race rules, bots, Bikar's messages) is the local
package `Packages/BikarCore`, which the app, the monitor and the CLI link (`import BikarCore`). Bluetooth and the
trainers are `Packages/BikarTrainers` (`import BikarTrainers`), which the app links. The graphics and game engine is
`Packages/BikarEngine` (`import BikarEngine`), which the app and Bikar Maps link: it builds a ride's world from a map
and draws it, and holds no map or model (those are `Content/`). Its models' reader, `BikarModelKit`, is a library of
its own for Bikar Models, and so is `BikarWorld`: the world's data and what a ride tells the scene (`SceneFeed`, a
rider's look and name tag as plain values), with no drawing, which `BikarEngine` re-exports. The app itself is
`Packages/BikarApp`, which Bikar and Bikar Maps link: `BikarApp` is what it does (the app's model, rides, the
services, sound and storage) and `BikarUI` is what you see (every screen). **The logic imports no drawing:** nothing
under `Sources/BikarApp` imports `BikarUI`, `BikarEngine`, UIKit, SceneKit or SwiftUI, so it can be built for another
platform. It uses `BikarWorld` for the world, describes kit and name tags as numbers and names for the engine to
draw, and asks the screens' side for anything of the device's through `AppPlatform` (set in `AppShell.start()`).
Code that needs UIKit or the engine belongs in `BikarUI`. The `Bikar` target keeps only its `@main`, Info.plist, entitlements and resources, and Bikar Maps
compiles only `BikarMaps/`. Its tests reach the app's code with `@testable import BikarApp` (and `BikarUI` for a
screen's). Anything an app, the monitor or the CLI uses from a package has to be `public`, and so does anything
`BikarUI` uses from `BikarApp`.

## Adding things

- **A map:** a folder of data, never code (`AGENTS.md`). A new route on a built-in map goes in its pack's map.json
  (`Content/Maps/<pack>/map.json`, its source: written by the tools in `Content/tools`, London's courses by
  `course.py`, Velora's by `natural/natural.py` with its courses in `natural/design.py`, or by hand) with a new id and the next free `index`; `bikar map check
  --packs` must pass, and `BuiltInPacksTests` must keep every route's physics hash.
- **A ride type:** add a `RideMode`, its rules in `RaceScoring`, and where it appears in `EventCalendar`.
- **A message:** see `docs/protocol.md`. A game message is a `GameTopic` and its payload in BikarWire
  (`Packages/BikarNetwork/Sources/BikarWire/BikarWire.swift`), with how far it travels (`scope`); the network's own
  packets are `Wire.SignedKind` and `Wire.LinkKind` in BikarNet. Old clients must be able to ignore it: a topic they
  don't know is passed on once, on its writer's map, and goes no further.
- **A trainer:** FTMS is a standard, so most smart trainers should already work, over Bluetooth or (Wahoo Direct
  Connect) the network; older Wahoo, Tacx and Bkool trainers without it have their makers' controls
  (`MakerControls/`). If yours works, add it to the README's list ("Trainers").
  If it needs Bluetooth calls of its own (a set-up message, gears or a shifter on a private channel), it gets a driver:
  one file in `Packages/BikarTrainers/Sources/BikarTrainers/Drivers/`, listed in `TrainerDrivers.all`, with tests
  from bytes recorded on the real trainer. That folder's README has the template, how to capture the trainer's
  traffic, what the tests must cover, and the safety rules. Then run `(cd Packages/BikarTrainers && swift test)`: it
  must pass, as after any change to the trainers. Releases never wait on someone riding a trainer.

## Languages

Bikar's screens are in 30 languages, one plain-text file each in `Bikar/Resources/Languages/<code>.lproj/`. Its
`README.md` says how to improve a translation (no Xcode needed) and how to write text in code:

- **Improving a language:** edit the text right of `=` in your language's `Localizable.strings`, run
  `python3 Tools/languages/check.py <code>`, and open a pull request saying which language you speak.
- **Writing text in code:** the key is the English. SwiftUI's own `Text("…")`, `Button("…")` and the like are looked up
  by themselves; any other String a rider reads goes through `tr("…", comment: "…")` from BikarCore. Never localise
  anything that feeds an ID, a hash, a saved key or the wire.
- **After adding or changing text:** run `Tools/languages/sync.sh`. It builds with the compiler's string extraction,
  writes the English file with a comment for each string, and brings the other 29 languages up to date (new strings in
  English until someone translates them). `BikarCoreTests`' `LanguageFilesTests` fails on a missing or extra key, a
  placeholder that doesn't match, an empty translation or a malformed file.
- **Testing in a language:** launch with `-bikar-language <code>` (`ja`, `ar`, `de`…); UI tests launch with
  `-bikar-language en`, since they find buttons by their English words.

## Your contribution's licence

What you contribute is under the licence of what it's part of: the code, and Bikar's own models, textures and maps, under
the [Apache License 2.0](LICENSE) (its section 5 says so for anything you send in), and map data made from OpenStreetMap
under the ODbL ([MAP-DATA-LICENSE.md](MAP-DATA-LICENSE.md)). A community map keeps the licence in its own `map.json`.
Only send work that's yours, or that its licence lets Bikar share. Credit anyone else's in [NOTICE](NOTICE), a texture's
in `Content/Base/textures/CREDITS.md`.

## Ground rules

- **Riding rules.** Anything that changes riding (gradients, banners, scoring, physics constants) must be
  deterministic, with `MapLap.rulesVersion` bumped. Every phone has to agree.
- **No free text between riders.** No chat and no custom event names. Names go through `NameRules` on every phone.
- **Never run the network in the background.** Never execute anything that came from a peer.
- **Keep it free to run.** No servers that cost money.
- **Moderation keys.** The maintainers hold the moderation key (`bikar keygen`) and publish hide lists with
  `bikar hide` and `bikar publish-hidelist`. Never commit `~/.bikar/maintainer.key`.
