# Training: the workout builder, the library and in-ride coaching

The maths and data are in BikarCore, with tests; the screens are in the app.

## The library

`Packages/BikarCore/Sources/BikarCore/Resources/Workouts/` holds 107 workouts and the ramp test, one JSON file each
(docs/workout-format.md, docs/agents/writing-workouts.md). 35 of them, the ramp test included, are written by
hand. The other 73 are written by `Tools/workouts/make_library.py`, which describes each session in a few lines and
scripts every step the way the hand-written ones are scripted. It also gives those 35 their one-line notes. Run it after changing a session:

    python3 Tools/workouts/make_library.py          # writes the files
    python3 Tools/workouts/make_library.py --check  # checks them, writes nothing

It checks every call against the rules the app holds a script to: 12 seconds apart, never quiet for more than 150
seconds, a call as each effort starts, "LAST" on the last effort, and words that fit the screen. It writes each file
exactly as `WorkoutFile.encode` does, so the app reads it back byte for byte (`WorkoutTests`, `WorkoutFileTests`).

The sessions are Bikar's own. None is copied from another app's library, and their names are made up.

### Tags

Every workout carries these, and plans (`docs/training/plans.md`) choose from the library by them:

| Tag | Where it comes from | Values |
|---|---|---|
| kind | the file's `focus` (`Workout.focus`; `WorkoutFile.focusName` spells it as files and plans do) | `recovery`, `endurance`, `tempo`, `sweet-spot`, `threshold`, `vo2`, `anaerobic`, `sprint`, `cadence`, `climbing`, `mixed` (race simulations), `test` |
| length | the steps (`Workout.minutes`); for browsing, `Workout.LengthBand` | ≤ 30 min, about 45, about 1 h, 75 to 90 min, 2 h and more |
| stress | the steps (`Workout.tss`, `Workout.intensity`), at the targets; for browsing, `Workout.Stress` | light (TSS under 35), moderate (to 60), hard (to 90), very hard |
| why | the file's `note` (`Workout.why`) | one line, on every library workout |

How many of each kind:

| Kind | Count | Lengths (min) |
|---|---|---|
| recovery | 6 | 20 to 60 |
| endurance | 15 | 45 to 300 |
| tempo | 11 | 30 to 240 |
| sweet spot | 13 | 20 to 180 |
| threshold | 14 | 30 to 90 |
| VO₂ max | 13 | 20 to 90 |
| anaerobic | 8 | 30 to 90 |
| sprint | 8 | 20 to 75 |
| cadence | 6 | 20 to 75 |
| climbing | 7 | 30 to 150 |
| race sim | 5 | 30 to 90 |
| test | 1, plus the ramp test | about 60 (the ramp test about 20) |

The library's ids stay as they are: plan files may name one. `test-20`, the twenty-minute test, rides its test effort
free, and your best 20 minutes in it feeds the threshold Bikar suggests (`FTPSuggestion`). It is a library workout
(`focus` `test`), not the ramp test (`isTest`), so it's ridden like any other workout.

### Browsing

Workouts › Library has a chip for each kind and each length band. With every kind showing, the library is a section a
kind, with what that kind builds; with a kind chosen, it says how the kind should feel as well. Within a kind, workouts
go shortest first, then easier first. Each card shows the kind, TSS, stress and number of efforts; a workout's page
shows its why. The FTP test tab lists the other tests under the ramp test.

## The builder

Workouts › My workouts › Build one (`Packages/BikarApp/Sources/BikarUI/Home/WorkoutBuilder.swift`, `WorkoutDraft` in
BikarCore).

- **Blocks:** warm-up, steady, intervals, sprints, ramp, free ride and cool-down. Intervals come in sets (`sets`, with
  `setRestSeconds` easy between them, each set numbered as one), and the easy riding between the efforts has its own
  power.
- **Targets:** a share of FTP, watts or a heart-rate zone (`WorkoutDraft.Block.Target`). Watts are saved as a share
  of the FTP at the time, so the workout follows your threshold. A heart-rate zone starts at the zone's usual power
  (`HeartZone.typicalPower`), and the ride moves the power to keep your heart rate in the zone (below). Steady blocks
  and intervals can take all three; ramps and sprints take FTP or watts.
- **Cadence:** a target for steady blocks, intervals, ramps and free rides.
- **Free ride:** ridden out of ERG; the trainer rides like the road.
- **The graph and numbers** follow every change: time, TSS, efforts and kind.
- **Save** puts it in My workouts, with its blocks, so it can be edited again. Every field of a block
  has a default, so blocks saved without one still read.
- **Share:** the share button on the builder and on every workout's page sends the workout as a Bikar `.json` file
  (which another rider imports) or exports a Zwift `.zwo` file for other apps (`WorkoutZWO`).

### Heart-rate zones in the file

A heart-rate step is saved with `"heartZone": 1…5` (`WorkoutStep.heartZone`) beside its power.

### .zwo export

`WorkoutZWO.encode` writes each step as an element: `Warmup` and `Cooldown` ramps, `SteadyState`, `Ramp`, `FreeRide`,
and `MaxEffort` for a short free sprint. Two or more identical pairs of an effort and its recovery become one
`IntervalsT`, and the workout's own calls are written as text events at their times. Zwift has no heart-rate targets,
so a heart-zone step is written at its power with a text event naming the zone. A test reads every library workout
back through `WorkoutImport` and checks it's the same session second by second.

## In-ride coaching

`CoachHints` (BikarCore) is the coach's live layer on top of each workout's script (`WorkoutCoach`). `RideEngine`
feeds it a reading every tick and says what it returns through the same `say` as the script: shown big, and spoken in
the coach's voice when voices are on (silent under `-bikar-mute`).

- **Coming up:** about 20 seconds before a change into different riding, where the script gives no warning (a built
  or imported workout's steps; the library's scripts warn of everything already). Not before a recovery or the
  cool-down.
- **Cadence:** a step asks for a cadence and you're 8 rpm under it (or 10 over) for 10 seconds; or you're grinding
  under 65 rpm through a hard effort held in ERG.
- **Pacing, when nothing holds the power for you** (a free step, GEARS, a trainer without ERG): ease into it (over the
  target early in a long effort), "HOLD IT" (over the target), bring it up (well under it), easy now (pushing in a
  recovery). In ERG the trainer holds the watts, so pacing is left to it. Sprints get none: flat out is the target.

Keeping it from chattering:

- never within 12 seconds of anything else said, the script's next call included;
- at least 45 seconds between hints, the same hint at least two minutes apart, and each at most twice a step;
- a condition has to last (10 to 20 seconds) before it's mentioned, and nothing in a step's first 10 or last 12 seconds;
- nothing in the ramp test.

**Heart-rate zones:** in a step with a `heartZone`, `RideEngine.updateHeartHold` moves the power by
`CoachHints.zoneFactor`: down quickly while your heart rate is over the zone, up slowly while it's well under it,
between half and one and a quarter times the step's power. The ERG note on the ride screen says "HOLDING HEART ZONE n"
while it's moving it. Without a heart-rate strap the step rides at its power.

**Free steps:** free rides and a test's long effort are always ridden free; the "sprints ridden free" option governs
only short free efforts (`WorkoutStep.isShortFree`: 30 seconds or less).

## The gantry at each new stage

A glowing gantry stands across the road where the next stage begins, so you ride through it as the stage changes
(`WorkoutGantry` in BikarCore works out when, where and what colour; `WorkoutGantryRig` in the engine draws it, from
Base's models `workout-gantry-tough`, `-easy` and `-cool-down`, made by `Tools/models/workout_gantry.py`). Only your own
ride shows it: in a group workout each phone shows its own rider's (`EventSpec.workoutPct`'s stages).

- **Its colour** is the new stage's. **Red** into a tough stretch: an effort (a `work` step, or a step of the ramp test)
  at 76% of FTP or more (tempo and up), or any step at 88% or more (an opener in a warm-up). **Green** into the
  cool-down. **Yellow** into anything else: a recovery, steady riding, an easy effort (a recovery ride's spin-up, a
  cadence drill at endurance power). Its beam carries signs that say the same for anyone who can't tell red from green:
  chevrons up, level bars, chevrons down.
- **Where:** a workout runs on the clock, so its place is forecast: your speed (smoothed over 4 s) times the time left in
  the step. It goes up 30 seconds before the change, once you're moving at a steady speed (setting off, the smoothed
  speed trails the real one and the forecast would fall short, so it waits, and lets the change go if you haven't
  settled 8 seconds before it). After that it moves only gently as your speed changes (a fifth of your speed at most, a
  little more while it's far off), and not at all in its last 4 seconds or 35 metres. It comes down once you're 15 m
  through it, or 3 seconds after its change if you haven't reached it.
- **Short steps:** one at a time, and never closer than 8 seconds when it could first go up. Changes less than 20
  seconds apart keep the cool-down, then each effort's start, then the easy stretches where there's room. So a Tabata
  has a red gantry for each effort and none for its 10-second rests; 30 seconds on, 30 off has red and yellow in turn.
- **Changing the session:** skip a step, stretch one or go again and the gantry follows the new timing.

## Tests

- BikarCore `WorkoutBuilderTests`: blocks, sets and targets build the steps they describe; old drafts read; heart
  zones round-trip through files; every library workout and a built one export as `.zwo` and read back the same; the
  hints say the right thing and keep every rule against chatter.
- BikarCore `WorkoutTests`: the library has every kind at every length a plan asks for, every workout has its why,
  and every file is exactly as the writer writes it.
- BikarCore `WorkoutGantryTests`: the gantry's colours (every library warm-up ends red into its first effort, every
  cool-down green), its forecast and how gently it moves, short steps, group workouts, pauses and changes to the
  session.
- BikarTests `WorkoutFileTests`, `WorkoutCoachTests`: every script keeps the coach's rules (spacing, silences, a last
  push), the 34 hand-written ones keep their order and their scripts word for word.
- UI: `WorkoutMenuUITests` browses by kind and length and builds a workout.
