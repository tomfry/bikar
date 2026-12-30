# Workout files

Every workout in Bikar is a small JSON file: its steps (warm-up, efforts, recoveries, cool-down) and what the coach
says through it, at set times. The 107 workouts that come with the app and the ramp test are files like this, in
`Packages/BikarCore/Sources/BikarCore/Resources/Workouts`. You can write your own and the app picks them up.

Writing one for someone else, or asking an AI to? See [the guide for agents](agents/writing-workouts.md). It is
self-contained and has a [JSON Schema](agents/workout.schema.json).

## Where the files go

- **iPhone and iPad:** in the Files app, under On My iPhone (or iPad) › Bikar › Workouts. Or open Workouts › My
  workouts › Import a file, and pick the `.json` file. Bikar copies it into that folder.
- **Mac:** Workouts › My workouts › Open workouts folder opens the folder in the Finder. It's inside the app's
  container: `~/Library/Containers/<Bikar's bundle id>/Data/Documents/Workouts`.
- **The app's own workouts:** `Packages/BikarCore/Sources/BikarCore/Resources/Workouts` in the source. Add a file there
  and it's in the library from the next build, with no project change.

Bikar reads the folder each time the workouts menu opens. A file it can't use is listed on My workouts with what's
wrong, for example: `my-hills.json: step 3: unknown type "wrk". Use warmup, work, rest, steady, cooldown, ramp, set.`

## An example

Thirty-seven minutes: a ten-minute warm-up, four 3-minute efforts at 110% with three easy minutes between, and a
cool-down. The coach talks the rider through all of it.

```json
{
  "format": "bikar-workout",
  "version": 1,
  "id": "lunchtime-threes",
  "name": "Lunchtime Threes",
  "focus": "vo2",
  "summary": "4 × 3 min at 110%, 3 min easy between",
  "steps": [
    {
      "type": "warmup", "duration": "10:00", "from": 45, "to": 75,
      "calls": [
        { "at": 3, "text": "WARM UP", "detail": "Four 3-minute efforts today. Start easy", "say": "Warm up easy. Four three-minute efforts today." },
        { "at": "2:00", "text": "SPIN THE LEGS", "detail": "Light gear, quick feet" },
        { "at": "4:00", "text": "LOOSEN UP", "detail": "Shoulders down, soft hands" },
        { "at": "6:00", "text": "BREATHE DEEP", "detail": "Long breaths as the effort builds" },
        { "at": "8:00", "text": "NEARLY TIME", "detail": "First effort in two minutes" }
      ]
    },
    {
      "type": "set", "repeat": 4,
      "steps": [
        {
          "type": "work", "duration": "3:00", "power": 110, "label": "VO₂",
          "calls": [
            { "before": 15, "text": "EFFORT {rep} OF {reps}", "detail": "3 min at 110%. Smooth start", "say": "Effort {rep} in fifteen." },
            { "at": 0, "text": "GO!", "detail": "110% for three minutes", "say": "Go!" },
            { "at": "1:30", "text": "HALFWAY", "detail": "Breathe deep. Stay seated" },
            { "toGo": 30, "text": "30 SECONDS", "detail": "Hold the power to the end" }
          ],
          "lastCalls": [
            { "before": 15, "text": "LAST ONE", "detail": "3 minutes. Everything you have left", "say": "Last one in fifteen. Everything you have left." },
            { "at": 0, "text": "LAST ONE · GO!", "detail": "Leave nothing in the legs", "say": "Last one! Go!" },
            { "at": "1:30", "text": "HALFWAY", "detail": "90 seconds of work left. Dig in" },
            { "toGo": 30, "text": "30 SECONDS!", "detail": "Empty the tank", "say": "Thirty seconds! Empty the tank!" }
          ]
        }
      ],
      "between": [
        {
          "type": "rest", "duration": "3:00", "power": 50,
          "calls": [
            { "at": 3, "text": "SPIN EASY", "detail": "Effort {rep} done. Breathe it all out" },
            { "at": "1:30", "text": "DRINK", "detail": "A sip while it's easy" }
          ]
        }
      ]
    },
    {
      "type": "cooldown", "duration": "6:00", "from": 60, "to": 40,
      "calls": [
        { "at": 3, "text": "WORK DONE", "detail": "12 minutes at 110% in the bank", "say": "That's the work done." },
        { "at": "2:00", "text": "SPIN IT OUT", "detail": "Easy gear. Let your heart rate fall" },
        { "at": "3:30", "text": "WHAT YOU BUILT", "detail": "Hard threes raise your aerobic ceiling" },
        { "toGo": 60, "text": "ALMOST DONE", "detail": "One minute to go" }
      ]
    }
  ],
  "finish": { "text": "WORKOUT COMPLETE", "detail": "Lunchtime Threes · done", "say": "Workout complete. Well ridden." }
}
```

## The workout

| Field | | What it is |
|---|---|---|
| `format` | required | Always `"bikar-workout"`. |
| `version` | required | Always `1`. |
| `id` | required | Lowercase letters, digits and single hyphens, like `"lunchtime-threes"`. It must be unique, and can't be the id of a workout that comes with Bikar. |
| `name` | required | What the rider sees, up to 60 characters. |
| `focus` | optional | What kind of session it is: `recovery`, `endurance`, `tempo`, `sweet-spot`, `threshold`, `vo2`, `anaerobic`, `sprint`, `cadence`, `climbing`, `mixed` or `test` (a fitness test ridden like any workout). If it's left out, Bikar works it out from the steps. |
| `summary` | optional | One line on what it is, like `"4 × 3 min at 110%, 3 min easy between"`. If it's left out, Bikar writes one. |
| `note` | optional | Why you'd ride it, shown on the workout's page instead of the usual words for its focus. |
| `order` | optional | Where it sits among workouts of the same length in the library (the app's own files use it). |
| `steps` | required | The session, in order: steps and sets. |
| `finish` | optional | The coach's last word as the clock runs out: `{ "text": …, "detail": …, "say": … }`. Without one it's "WORKOUT COMPLETE". |

The app's ramp test also has `"test": "ramp"`. What makes it a test (it ends when the rider can't hold the target, and
gives a threshold) is in the app, so a rider's own file can't be a test.

## Steps

Each step is one stretch of riding at one target, or a ramp from one target to another.

| Field | | What it is |
|---|---|---|
| `type` | required | `warmup`, `work` (an effort), `rest` (a recovery between efforts), `steady`, `cooldown`, or `set` (below). |
| `duration` | required | Seconds (`90`) or minutes and seconds (`"1:30"`, `"1:05:00"`). |
| `power` | one of these | The target, as a percentage of the rider's FTP: `95`, not `0.95`. From 20 to 300. |
| `from`, `to` | | A ramp instead: the target at the start and at the end, like a warm-up from 45 to 75. |
| `cue` | optional | How an effort is ridden: `effort` (the default for `work`), `sprint`, `climb`, `spin` (quick feet), or `steady` (the default for everything else). A `warmup` step with `"cue": "spin"` is an opener. |
| `cadence` | optional | A cadence to aim for, in rpm. It shows on screen; say it in the step's calls too. |
| `heartZone` | optional | A heart-rate zone to ride the step in, 1 to 5. The step starts at its `power` and the power moves to keep your heart rate in the zone (with a heart-rate strap). |
| `label` | optional | The step's name on screen, like `"Sweet spot"` or `"Climb"`. Without one: Warm up, Effort, Easy, Steady, Cool down (or Opener). |
| `free` | optional | `true` lets go of the trainer's ERG so the rider can sprint freely. For sprints of 30 seconds or less. |
| `calls` | optional | What the coach says in this step (below). |

On the road, each new step is marked by a glowing gantry across the road, where the rider will be as it starts. It's
red into an effort (a `work` step at 76% or more, or any step at 88% or more, like an opener), green into the
`cooldown`, and yellow into anything else. So give the warm-up and cool-down their own types.

## Sets

A set repeats its steps, so ten reps don't have to be written out ten times. All its efforts count as one set: the
screen shows "set 2 · rep 3 of 5", and the coach knows which is the last.

| Field | | What it is |
|---|---|---|
| `type` | required | `"set"`. |
| `repeat` | optional | How many times round, 1 to 50. The default is 1, which just groups steps into a set. |
| `steps` | required | What to ride each time round. |
| `between` | optional | Steps between the reps, but not after the last one: the recoveries. |

Steps in a set can also have `firstCalls` and `lastCalls`, which are used instead of `calls` on the first and the last
time round. That's where the last rep's bigger push goes. In a set's calls, `{rep}` becomes the rep number and
`{reps}` the number of reps. In a `between` step, `{rep}` is the rep just finished.

## Calls

A call is what the coach shows across the screen, and says aloud when voices are on:

```json
{ "at": "1:30", "text": "HALFWAY", "detail": "Breathe deep. Stay seated", "say": "Halfway. Breathe deep." }
```

Each call hangs on its step, by one of three anchors:

| Anchor | Means |
|---|---|
| `"at": 30` | 30 seconds after the step starts. `"at": 0` is the moment it starts. |
| `"toGo": 30` | 30 seconds before the step ends. |
| `"before": 15` | 15 seconds before the step starts, to get ready for an effort. |

Because calls hang on steps, they move with them when a rider skips a step, adds a minute or goes again.

| Field | | What it is |
|---|---|---|
| `text` | required | The big words, about 22 characters at most: `"LAST ONE · GO!"`. |
| `detail` | optional | One line under them, about 48 characters at most. |
| `say` | optional | What the coach says aloud. Without it the call is only shown. Write numbers as words when they'd read oddly, like "a hundred and ten percent". |
| `style` | optional | Its colour: `go` (yellow, an effort starting), `push` (orange, through the hard work), `info` (cyan), `relax` (green, recoveries and the cool-down), `done`. If it's left out, the style follows the step and anchor: `go` as an effort starts, `push` in an effort, `info` before an effort and in warm-ups and steady riding, `relax` in recoveries and the cool-down. |

A step without `calls` gets the coach's standard lines for that kind of step: warm-up chat, a GO and countdowns for
efforts, recovery prompts and the rest. A file with no calls at all still coaches the whole way. `"calls": []` keeps a
step quiet.

### Timing

- **Spacing:** keep calls at least 12 seconds apart. If two are closer, Bikar drops the less urgent one (a GO beats a
  push, which beats a recovery line, which beats an info line).
- **Gaps:** don't leave more than about two minutes without a call; a line every 60 to 120 seconds is right for long
  steady stretches. After 2½ minutes of quiet, Bikar adds a short check-in of its own.
- **Getting ready:** put an effort's "get ready" call 15 seconds before it (`"before": 15`). The screen counts 3-2-1 by
  itself.

### Writing them

Match the coach's voice in the built-in workouts:
- the warm-up is about spinning the legs, loosening up and what's coming
- before an effort, say what it's for
- through hard work, talk about focus, form, breathing and push
- recoveries are about spinning easy, drinking and resetting
- the last set and the last effort get a clearly bigger push
- the cool-down says what the rider achieved

Titles are capitals, details are short sentences without a full stop, and spoken lines are natural and brief.
