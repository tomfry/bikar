# Writing Bikar workouts

Bikar is an indoor cycling app that works with any smart trainer. Every workout in it is one small JSON file: the
steps of the session (warm-up, efforts, recoveries, cool-down) and what the coach says through it, at set times. This
page is written for AI agents asked to write a workout for a rider ("give me 5 × 4 at 110% with a long warm-up"), but
anyone can follow it. It has everything needed: the format and its schema, the rules, how to turn a coach's
description into steps and calls, three complete examples, and a checklist. The shorter reference for people is
[Workout files](../workout-format.md).

## What you're making

One `.json` file per workout, in UTF-8. It holds:

- **who it is:** an `id`, a `name`, and optionally a `focus` and a one-line `summary`;
- **the steps, in order:** each one a stretch of riding at a target power (a percentage of the rider's FTP), for a
  duration;
- **the calls:** what the coach shows and says in each step, anchored to that step: so many seconds after it starts,
  before it ends, or before it starts.

Bikar sets every target from the rider's own FTP, holds the power on the trainer, counts the rider into each effort
3-2-1, and says the calls at their times. On the road, a glowing gantry marks where each new step starts: red into an
effort, green into the cool-down, yellow into anything else (so give the warm-up and cool-down their own types).

## Where the file goes

- **iPhone and iPad:** the Files app, On My iPhone (or iPad) › Bikar › Workouts. Or in Bikar: Workouts › My workouts ›
  Import a file, and pick the `.json` (Bikar copies it into that folder).
- **Mac:** in Bikar, Workouts › My workouts › Open workouts folder opens it in the Finder. It's inside the app's
  container, `~/Library/Containers/<Bikar's bundle id>/Data/Documents/Workouts`.
- Name the file after its id, like `five-by-four.json`. Bikar reads the folder each time the workouts menu opens. A
  file it can't use is listed on My workouts with the reason (`five-by-four.json: step 2, call 3: needs "text"…`).

## The schema

This is the whole format as a JSON Schema (draft 2020-12). It's also saved as
[`workout.schema.json`](workout.schema.json) beside this page.

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "title": "Bikar workout",
  "description": "One structured indoor-cycling workout for Bikar, with what the coach says through it. Power is a percentage of the rider's FTP; times are seconds or \"m:ss\".",
  "type": "object",
  "required": ["format", "version", "id", "name", "steps"],
  "additionalProperties": false,
  "properties": {
    "format": { "const": "bikar-workout" },
    "version": { "const": 1 },
    "id": { "type": "string", "pattern": "^[a-z0-9]+(-[a-z0-9]+)*$", "maxLength": 60, "description": "Unique; lowercase letters, digits and single hyphens. Not the id of a built-in workout." },
    "name": { "type": "string", "minLength": 1, "maxLength": 60 },
    "focus": { "enum": ["recovery", "endurance", "tempo", "sweet-spot", "threshold", "vo2", "anaerobic", "sprint", "cadence", "climbing", "mixed", "test"], "description": "The kind of session. Worked out from the steps if left out. \"test\" is a fitness test ridden like any workout (the ramp test is marked with \"test\": \"ramp\" instead)." },
    "summary": { "type": "string", "description": "One line, like \"4 × 3 min at 110%, 3 min easy between\". Written for you if left out." },
    "note": { "type": "string", "description": "Why you'd ride it." },
    "order": { "type": "integer", "description": "Where it sits among workouts of the same length (built-in workouts)." },
    "test": { "const": "ramp", "description": "Only Bikar's own ramp test. A rider's file can't be a test." },
    "steps": { "type": "array", "minItems": 1, "items": { "oneOf": [{ "$ref": "#/$defs/step" }, { "$ref": "#/$defs/set" }] } },
    "finish": { "$ref": "#/$defs/finish" }
  },
  "$defs": {
    "time": {
      "description": "Seconds as a number (90), or minutes and seconds as text (\"1:30\", \"1:05:00\").",
      "oneOf": [{ "type": "number", "minimum": 0 }, { "type": "string", "pattern": "^[0-9]+:[0-5][0-9](:[0-5][0-9])?$" }]
    },
    "percent": { "type": "number", "minimum": 20, "maximum": 300, "description": "Percent of FTP: 95, not 0.95." },
    "calls": { "type": "array", "items": { "$ref": "#/$defs/call" } },
    "step": {
      "type": "object",
      "required": ["type", "duration"],
      "additionalProperties": false,
      "properties": {
        "type": { "enum": ["warmup", "work", "rest", "steady", "cooldown", "ramp"], "description": "\"ramp\" only in Bikar's own ramp test." },
        "duration": { "$ref": "#/$defs/time" },
        "power": { "$ref": "#/$defs/percent" },
        "from": { "$ref": "#/$defs/percent" },
        "to": { "$ref": "#/$defs/percent" },
        "cue": { "enum": ["effort", "sprint", "climb", "spin", "steady"], "description": "Default: effort for work, steady otherwise. A warmup with cue spin is an opener." },
        "cadence": { "type": "integer", "minimum": 30, "maximum": 200, "description": "rpm to aim for." },
        "heartZone": { "type": "integer", "minimum": 1, "maximum": 5, "description": "A heart-rate zone to ride the step in (1 to 5, by share of maximum heart rate). The power starts at the step's target and moves to keep the heart rate in the zone." },
        "label": { "type": "string", "description": "Shown on screen. Default: Warm up, Effort, Easy, Steady, Cool down (Opener for a spin warmup)." },
        "free": { "type": "boolean", "description": "Ride out of ERG (sprints of 30 s or less)." },
        "calls": { "$ref": "#/$defs/calls", "description": "What the coach says in this step. Leave out for the standard lines; [] for none." },
        "firstCalls": { "$ref": "#/$defs/calls", "description": "In a set: used instead of calls the first time round." },
        "lastCalls": { "$ref": "#/$defs/calls", "description": "In a set: used instead of calls the last time round." }
      },
      "oneOf": [
        { "required": ["power"], "not": { "anyOf": [{ "required": ["from"] }, { "required": ["to"] }] } },
        { "required": ["from", "to"], "not": { "required": ["power"] } }
      ]
    },
    "set": {
      "type": "object",
      "required": ["type", "steps"],
      "additionalProperties": false,
      "properties": {
        "type": { "const": "set" },
        "repeat": { "type": "integer", "minimum": 1, "maximum": 50, "default": 1 },
        "steps": { "type": "array", "minItems": 1, "items": { "$ref": "#/$defs/step" }, "description": "Ridden each time round; at least one work step." },
        "between": { "type": "array", "items": { "$ref": "#/$defs/step" }, "description": "Ridden between the reps, not after the last." }
      }
    },
    "call": {
      "type": "object",
      "required": ["text"],
      "additionalProperties": false,
      "properties": {
        "at": { "$ref": "#/$defs/time", "description": "Seconds after the step starts." },
        "toGo": { "$ref": "#/$defs/time", "description": "Seconds before the step ends." },
        "before": { "$ref": "#/$defs/time", "description": "Seconds before the step starts." },
        "text": { "type": "string", "minLength": 1, "maxLength": 22, "description": "The big words on screen." },
        "detail": { "type": "string", "maxLength": 48, "description": "One line under them." },
        "say": { "type": "string", "maxLength": 240, "description": "Spoken aloud when voices are on." },
        "style": { "enum": ["go", "push", "info", "relax", "done"], "description": "Default: go as an effort starts, push in efforts, info before efforts and in warm-ups and steady riding, relax in rests and cool-downs." }
      },
      "oneOf": [{ "required": ["at"] }, { "required": ["toGo"] }, { "required": ["before"] }]
    },
    "finish": {
      "type": "object",
      "required": ["text"],
      "additionalProperties": false,
      "properties": {
        "text": { "type": "string", "minLength": 1, "maxLength": 22 },
        "detail": { "type": "string", "maxLength": 48 },
        "say": { "type": "string", "maxLength": 240 }
      }
    }
  }
}
```

## Every field

### The workout

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `format` | string | yes | `"bikar-workout"` |
| `version` | integer | yes | `1` |
| `id` | string | yes | Lowercase letters, digits and single hyphens (`^[a-z0-9]+(-[a-z0-9]+)*$`), up to 60 characters. Unique. Not a built-in id (see the rules). |
| `name` | string | yes | Up to 60 characters. Title case, like `"Five by Four"`. |
| `focus` | string | no | `recovery`, `endurance`, `tempo`, `sweet-spot`, `threshold`, `vo2`, `anaerobic`, `sprint`, `cadence`, `climbing`, `mixed`, `test`. The kind of session: the library is browsed by it and training plans ask for it. `test` is a fitness test ridden like any workout (a 20-minute test); the ramp test is `"test": "ramp"` instead. Default: worked out from the steps. |
| `summary` | string | no | One line, like `"5 × 4 min at 110%, 3 min easy between"`. Default: written from the steps. |
| `note` | string | no | Why you'd ride it, up to a few sentences. Default: the focus's own words. |
| `order` | integer | no | Only for the app's built-in files (sorting). Leave it out. |
| `test` | string | no | Only `"ramp"`, and only for Bikar's own ramp test. Leave it out. |
| `steps` | array | yes | At least one step or set, in riding order. |
| `finish` | object | no | `{ "text", "detail", "say" }`, said as the clock runs out. Default: "WORKOUT COMPLETE" and the workout's name. |

### A step

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `type` | string | yes | `warmup`, `work` (an effort), `rest` (a recovery between efforts), `steady` (steady riding that isn't an effort), `cooldown`. (`ramp` belongs to the ramp test.) |
| `duration` | number or string | yes | Seconds (`240`) or `"m:ss"` / `"h:mm:ss"` (`"4:00"`, `"1:05:00"`). More than 0. The whole workout is at most 6 hours. |
| `power` | number | one of `power`, or `from` and `to` | Percent of FTP, 20 to 300. `110` means 110% of FTP. Decimals are fine (`92.5`). |
| `from`, `to` | number | | A ramp: percent of FTP at the start and at the end, 20 to 300. Use for warm-ups (45 → 75) and cool-downs (60 → 40). |
| `cue` | string | no | `effort`, `sprint`, `climb`, `spin`, `steady`. Default: `effort` for `work`, `steady` otherwise. `warmup` + `spin` is an opener (a short quick-feet burst). |
| `cadence` | integer | no | rpm to aim for, 30 to 200. Shown on screen; also say it in the step's calls. |
| `heartZone` | integer | no | A heart-rate zone to ride the step in, 1 to 5 (by share of maximum heart rate: under 60%, 60–70, 70–80, 80–90, 90 and over). The step starts at its `power` and the ride moves the power to keep the rider's heart rate in the zone. Give the zone's usual power as `power` (zone 1 45%, zone 2 65%, zone 3 82%, zone 4 96%, zone 5 110%), which is what's ridden without a heart-rate strap. Best for steady steps of 5 minutes and more. |
| `label` | string | no | Shown on screen, like `"VO₂"`, `"Sweet spot"`, `"Climb"`. Default: Warm up, Effort, Easy, Steady, Cool down (Opener). |
| `free` | boolean | no | `true` lets go of ERG so the rider can sprint freely. Only for sprints of 30 s or less. Default: off. |
| `calls` | array | no | The calls in this step. Leave out for Bikar's standard lines; `[]` for silence. |
| `firstCalls`, `lastCalls` | array | no | In a set only: used instead of `calls` on the first and the last time round. |

### A set

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `type` | string | yes | `"set"` |
| `repeat` | integer | no | 1 to 50. Default 1. |
| `steps` | array | yes | Steps ridden each time round (no sets inside a set). At least one `work` step. |
| `between` | array | no | Steps ridden between reps, not after the last: the recoveries. |

Inside a set's calls, `{rep}` is replaced by the rep number and `{reps}` by the number of reps; in a `between` step,
`{rep}` is the rep just finished. All the efforts in a set count as one set, so the screen shows "set 1 · rep 3 of 5".

### A call

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `at` | number or string | exactly one of `at`, `toGo`, `before` | Seconds after the step starts. `0` is the moment it starts. |
| `toGo` | number or string | | Seconds before the step ends. |
| `before` | number or string | | Seconds before the step starts (getting ready for an effort: use 15). |
| `text` | string | yes | Capitals, up to 22 characters: `"LAST ONE · GO!"`. |
| `detail` | string | no | One line, sentence case, no full stop, up to 48 characters. |
| `say` | string | no | Spoken aloud when voices are on. A sentence or two; numbers as words where symbols would read oddly ("a hundred and ten percent", "ninety rpm"). Without it the call is shown only. |
| `style` | string | no | `go`, `push`, `info`, `relax`, `done`. Default: `go` for `"at": 0` in a work step; `push` elsewhere in work; `info` for `before`, warm-ups and steady steps; `relax` in rests and cool-downs. Usually leave it out. |

## The rules

1. **Power is a percentage of FTP.** `95` is 95% of the rider's threshold. Never write watts, and never write 0.95.
2. **Cadence is in rpm**, a whole number.
3. **The id** is lowercase with hyphens (`five-by-four`). It must be unique among the rider's workouts, and can't be
   one of Bikar's own: the file names in `Packages/BikarCore/Sources/BikarCore/Resources/Workouts` (`ss-60`, `vo2-45`,
   `ramp-test` and so on). A file with a built-in id is listed with that problem and not loaded.
4. **Calls are at least 12 seconds apart**, counting across steps (a `before` call in the rest before an effort, the
   `toGo` calls at the end of an effort, the first call of the next step). Bikar drops the less urgent of two calls
   that are closer.
5. **No silence over 150 seconds.** Long steady stretches get a call every 60 to 120 seconds. (Bikar fills a longer
   gap with a short check-in of its own, but a good file never needs one.)
6. **Text fits the screen:** `text` 22 characters at most, `detail` 48 at most.
7. **Anchors stay inside their step:** an `at` call must come before the step ends, and a `toGo` call after it starts.
   A call that doesn't fit isn't said.
8. **Warm up first, cool down last:** start with a `warmup` (5 to 15 minutes, ramping from about 45% to 75%) and end
   with a `cooldown` (at least 3 minutes, from about 60% to 40%).
9. **Unknown fields are errors.** Spell field names exactly as above; Bikar rejects a file with a field it doesn't
   know, naming it.

## From a coach's description to steps and calls

Take: *"15 min warm-up, then 5 × 4 min at 110% with 3 min rest, and cool down."*

1. **List the steps and their times.** Warm-up 15:00 (45 → 75%). A set of 5 × 4:00 at 110%, with 3:00 at 50% between
   (four recoveries, none after the last effort). Cool-down: the description doesn't say, so give it 8:00 (60 → 40%).
   The total is 15 + 5 × 4 + 4 × 3 + 8 = 55 minutes. Set `focus` from the efforts (110% for 4 minutes is `vo2`) and
   write a `summary` like `"5 × 4 min at 110%, 3 min easy between"`.
   - Typical targets: recovery 50–55%, endurance 65–75%, tempo 76–87%, sweet spot 88–94%, threshold 95–105%, VO₂ max
     106–120%, anaerobic 121–150%, sprints 150% and up (with `"cue": "sprint"`).
2. **Use a set for repeats.** `"type": "set", "repeat": 5`, the effort in `steps`, the recovery in `between`.
3. **Plan the calls on a timeline,** step by step, keeping them 12 to 120 seconds apart:
   - **Warm-up (15:00):** a line at 0:03, then about every 2 minutes (2:00, 4:00 … 12:00), and one at 13:30 so the gap
     to the first effort's "get ready" is short.
   - **Each effort (4:00):** `before` 15 (what this effort is, "EFFORT {rep} OF {reps}"), `at` 0 (GO), `at` 1:00,
     2:00 and 3:00 (focus, form, breathing, push), `toGo` 30 and `toGo` 10.
   - **The last effort:** the same times in `lastCalls`, with a clearly bigger push ("LAST ONE · GO!", "LAST MINUTE!",
     "Empty the tank").
   - **Each recovery (3:00):** `at` 3 (spin easy: 13 s after the effort's `toGo` 10), `at` 1:10 (drink), `at` 2:10
     (reset). The next effort's `before` 15 lands at 2:45.
   - **The recovery before the last effort:** use its `lastCalls` ("ONE LEFT", "LAST ONE NEXT").
   - **Cool-down (8:00):** `at` 3 (what was achieved), then every 100 seconds or so, and `toGo` 60 ("ALMOST DONE").
   - **`finish`:** the last word.
4. **Check the spacing where steps meet:** an effort's `toGo` 10 and the next recovery's `at` 3 are 13 seconds apart:
   fine. A recovery call at `toGo` 20 and the next effort's `before` 15 would be 5 seconds apart: too close, so move
   one.

The result is the first example below.

## Writing the calls

Write like the coach in Bikar's own workouts: short, warm, specific to this session.

- **Warm-up:** spin the legs, loosen up, settle the breathing, and what's coming ("Five 4-minute efforts today. Start
  easy"). Mention the cadence if the session has one.
- **Before each effort (`before` 15):** what this effort is for and how to start it ("4 min at 110%. Controlled
  start").
- **The GO (`at` 0):** a verb and the target ("GO!", "CLIMB!", "SPRINT!", "SPIN IT UP!"; detail "110% for four
  minutes").
- **Through the hard work:** focus, form, breathing and push. "SETTLE", "HALFWAY", "LAST MINUTE", "Count pedal
  strokes, not seconds", "Quiet upper body. Power from the legs".
- **The last set and the last effort:** a clearly bigger push. Titles like "LAST SET · GO!" and "LAST ONE · GO!",
  "30 SECONDS!" with an exclamation mark, details like "Leave nothing in the legs" and "Empty the tank".
- **Recoveries:** spin easy, drink, reset; say how many are left ("ONE LEFT").
- **Cool-down:** what the rider achieved ("20 minutes at 110%. Brilliant") and what it builds ("Hard fours raise your
  aerobic ceiling").
- **Spoken lines (`say`):** natural and brief, the way a coach would say it out loud. Not every call needs one: give
  one to the get-ready, GO, halfway, last-30 and last-set calls, and to the first lines of the warm-up and cool-down.
- **Words to avoid:** don't name trainer brands, and don't promise numbers you can't know (watts, heart rates).

## Examples

### Intervals: Five by Four

The worked example above: 55 minutes, five efforts at 110%, every step scripted, a bigger push on the last effort.

```json
{
  "format": "bikar-workout",
  "version": 1,
  "id": "five-by-four",
  "name": "Five by Four",
  "focus": "vo2",
  "summary": "5 × 4 min at 110%, 3 min easy between",
  "steps": [
    {
      "type": "warmup", "duration": "15:00", "from": 45, "to": 75,
      "calls": [
        { "at": 3, "text": "WARM UP", "detail": "Five 4-minute efforts today. Start easy", "say": "Warm up easy. Five four-minute efforts today." },
        { "at": "2:00", "text": "SPIN THE LEGS", "detail": "Light gear, quick and easy" },
        { "at": "4:00", "text": "LOOSEN UP", "detail": "Shoulders down, soft hands on the bars" },
        { "at": "6:00", "text": "BREATHE DEEP", "detail": "Long, slow breaths as it warms up" },
        { "at": "8:00", "text": "DRINK", "detail": "A few sips before the work starts" },
        { "at": "10:00", "text": "FIND YOUR RHYTHM", "detail": "Smooth pedalling, 85 to 95 rpm" },
        { "at": "12:00", "text": "THE PLAN", "detail": "4 min at 110%, 3 min easy. Five times", "say": "Four minutes hard, three easy, five times." },
        { "at": "13:30", "text": "NEARLY TIME", "detail": "First effort in 90 seconds" }
      ]
    },
    {
      "type": "set", "repeat": 5,
      "steps": [
        {
          "type": "work", "duration": "4:00", "power": 110, "label": "VO₂",
          "calls": [
            { "before": 15, "text": "EFFORT {rep} OF {reps}", "detail": "4 min at 110%. Controlled start", "say": "Effort {rep} in fifteen." },
            { "at": 0, "text": "GO!", "detail": "110% for four minutes", "say": "Go!" },
            { "at": "1:00", "text": "SETTLE", "detail": "Deep, rhythmic breathing. Stay seated" },
            { "at": "2:00", "text": "HALFWAY", "detail": "Two minutes done. Hold it", "say": "Halfway. Hold it." },
            { "at": "3:00", "text": "LAST MINUTE", "detail": "Count pedal strokes, not seconds" },
            { "toGo": 30, "text": "30 SECONDS", "detail": "Hold the power", "say": "Thirty seconds." },
            { "toGo": 10, "text": "10 SECONDS", "detail": "Nearly there" }
          ],
          "lastCalls": [
            { "before": 15, "text": "LAST ONE", "detail": "4 minutes. Everything you have left", "say": "Last one in fifteen. Everything you have left." },
            { "at": 0, "text": "LAST ONE · GO!", "detail": "Leave nothing in the legs", "say": "Last one! Leave nothing. Go!" },
            { "at": "1:00", "text": "SETTLE IN", "detail": "Same as the others. Smooth start" },
            { "at": "2:00", "text": "HALFWAY", "detail": "2 minutes left of the hard work", "say": "Halfway. Two minutes left of the hard work." },
            { "at": "3:00", "text": "LAST MINUTE!", "detail": "Of the whole workout. All of it", "say": "Last minute! All of it!" },
            { "toGo": 30, "text": "30 SECONDS!", "detail": "Dig deep. Don't let it drop", "say": "Thirty seconds! Dig deep!" },
            { "toGo": 10, "text": "10 SECONDS!", "detail": "Empty the tank", "say": "Ten seconds! Empty the tank!" }
          ]
        }
      ],
      "between": [
        {
          "type": "rest", "duration": "3:00", "power": 50,
          "calls": [
            { "at": 3, "text": "EFFORT {rep} DONE", "detail": "Spin easy. Three minutes to recover", "say": "Effort {rep} done. Spin easy." },
            { "at": "1:10", "text": "DRINK", "detail": "Sip while it's easy" },
            { "at": "2:10", "text": "RESET", "detail": "Heart rate down, mind on the next one" }
          ],
          "lastCalls": [
            { "at": 3, "text": "ONE LEFT", "detail": "Recover well. The last is the big one", "say": "One left. Recover well." },
            { "at": "1:10", "text": "DRINK", "detail": "Sip, then settle your breathing" },
            { "at": "2:10", "text": "LAST ONE NEXT", "detail": "Four minutes and you're done" }
          ]
        }
      ]
    },
    {
      "type": "cooldown", "duration": "8:00", "from": 60, "to": 40,
      "calls": [
        { "at": 3, "text": "WORK DONE", "detail": "20 minutes at 110%. Brilliant", "say": "That's the work done. Twenty minutes at a hundred and ten percent." },
        { "at": "1:40", "text": "SPIN IT OUT", "detail": "Easy gear. Let your heart rate fall" },
        { "at": "3:20", "text": "WHAT YOU BUILT", "detail": "Hard fours raise your aerobic ceiling" },
        { "at": "5:00", "text": "STRETCH", "detail": "Sit up tall, roll your shoulders" },
        { "toGo": 60, "text": "ALMOST DONE", "detail": "One minute. Breathe out" }
      ]
    }
  ],
  "finish": { "text": "WORKOUT COMPLETE", "detail": "Five by Four · done", "say": "Workout complete. Five by four, done." }
}
```

### Endurance with cadence work: Cadence Builder

Forty minutes: a steady block at 70% and 90 rpm with a call every 100 seconds, then three spin-ups at 110 rpm.

```json
{
  "format": "bikar-workout",
  "version": 1,
  "id": "cadence-builder",
  "name": "Cadence Builder",
  "focus": "endurance",
  "summary": "20 min steady at 90 rpm, then three spin-ups",
  "steps": [
    {
      "type": "warmup", "duration": "8:00", "from": 45, "to": 65,
      "calls": [
        { "at": 3, "text": "EASY START", "detail": "Steady riding and quick feet today", "say": "Easy start. Steady riding and quick feet today." },
        { "at": "1:40", "text": "SPIN THE LEGS", "detail": "Light gear. Let them turn over" },
        { "at": "3:20", "text": "LOOSEN UP", "detail": "Drop your shoulders, soft grip" },
        { "at": "5:00", "text": "BREATHE EASY", "detail": "If you can't chat, ease off" },
        { "at": "6:40", "text": "FIND 90 RPM", "detail": "Steady block next, at 90 rpm", "say": "Find ninety rpm. The steady block is next." }
      ]
    },
    {
      "type": "steady", "duration": "20:00", "power": 70, "cadence": 90, "label": "Endurance",
      "calls": [
        { "at": 0, "text": "ENDURANCE", "detail": "70%, 90 rpm. All-day pace", "say": "Endurance now. All-day pace." },
        { "at": "1:40", "text": "FIND A RHYTHM", "detail": "Every stroke the same" },
        { "at": "3:20", "text": "RELAX", "detail": "Loose hands, soft elbows" },
        { "at": "5:00", "text": "DRINK", "detail": "Little and often" },
        { "at": "6:40", "text": "BREATHE", "detail": "Calm and steady. You could chat" },
        { "at": "8:20", "text": "FORM CHECK", "detail": "Knees in line, smooth circles" },
        { "at": "10:00", "text": "HALFWAY", "detail": "Ten steady minutes to go", "say": "Halfway through the steady block." },
        { "at": "11:40", "text": "STAY SMOOTH", "detail": "Even pressure through every stroke" },
        { "at": "13:20", "text": "DRINK", "detail": "Another sip" },
        { "at": "15:00", "text": "90 RPM", "detail": "Hold the cadence. Round, even strokes", "say": "Ninety rpm. Hold it there." },
        { "at": "16:40", "text": "RELAX", "detail": "Unclench your jaw" },
        { "at": "18:20", "text": "SPIN-UPS NEXT", "detail": "Three 1-minute spin-ups at 110 rpm", "say": "Spin-ups next. Three of them, a minute each." }
      ]
    },
    {
      "type": "set", "repeat": 3,
      "steps": [
        {
          "type": "work", "duration": "1:00", "power": 75, "cue": "spin", "cadence": 110, "label": "Spin-up",
          "calls": [
            { "before": 15, "text": "SPIN-UP {rep} OF {reps}", "detail": "1 min at 110 rpm. Speed, not force", "say": "Spin-up in fifteen. Speed, not force." },
            { "at": 0, "text": "SPIN IT UP!", "detail": "110 rpm · light pressure", "say": "Spin it up! Quick feet." },
            { "at": 30, "text": "STAY SMOOTH", "detail": "No bouncing in the saddle" }
          ],
          "lastCalls": [
            { "before": 15, "text": "LAST SPIN-UP", "detail": "The smoothest one yet", "say": "Last spin-up in fifteen. Smoothest one yet." },
            { "at": 0, "text": "LAST ONE · SPIN IT UP!", "detail": "110 rpm, smooth as you can", "say": "Last one! Spin it up!" },
            { "at": 30, "text": "HOLD THE SPEED", "detail": "Quick and smooth to the end", "say": "Hold the speed, smooth to the end." }
          ]
        }
      ],
      "between": [
        {
          "type": "rest", "duration": "2:00", "power": 55,
          "calls": [
            { "at": 3, "text": "EASE BACK", "detail": "Normal cadence. Nice and easy", "say": "Ease back." },
            { "at": "1:00", "text": "SHAKE OUT", "detail": "Loose hands, relaxed shoulders" }
          ]
        }
      ]
    },
    {
      "type": "cooldown", "duration": "5:00", "from": 60, "to": 40,
      "calls": [
        { "at": 3, "text": "COOL DOWN", "detail": "Steady miles and quick feet. Done", "say": "Cool down. Steady miles and quick feet, done." },
        { "at": "1:40", "text": "WHAT YOU BUILT", "detail": "Smooth, quick legs for long rides" },
        { "at": "2:50", "text": "STRETCH", "detail": "Sit up tall, roll your shoulders" },
        { "toGo": 60, "text": "ALMOST DONE", "detail": "One minute. Easy spin" }
      ]
    }
  ],
  "finish": { "text": "RIDE COMPLETE", "detail": "Cadence Builder · done", "say": "Ride complete. Quick legs." }
}
```

### The least you can write: Sweet Spot 2 × 15

No calls at all: Bikar gives every step its standard lines (warm-up chat, a GO and countdowns for each effort,
recovery prompts, a cool-down). A good start when the rider only wants the session.

```json
{
  "format": "bikar-workout",
  "version": 1,
  "id": "sweet-spot-2x15",
  "name": "Sweet Spot 2 × 15",
  "focus": "sweet-spot",
  "steps": [
    { "type": "warmup", "duration": "10:00", "from": 45, "to": 75 },
    {
      "type": "set", "repeat": 2,
      "steps": [ { "type": "work", "duration": "15:00", "power": 90, "label": "Sweet spot" } ],
      "between": [ { "type": "rest", "duration": "5:00", "power": 55 } ]
    },
    { "type": "cooldown", "duration": "5:00", "from": 60, "to": 40 }
  ]
}
```

## Before you hand it over

- [ ] `"format": "bikar-workout"` and `"version": 1`.
- [ ] The `id` is lowercase with hyphens, new, not a built-in id, and the file is named `<id>.json`.
- [ ] Every step has a `type` and a `duration`, and either `power` or `from` and `to`, as percent of FTP (20 to 300).
- [ ] It starts with a `warmup` and ends with a `cooldown`.
- [ ] Repeats are a `set`, with the recoveries in `between`.
- [ ] Every call has exactly one of `at`, `toGo` or `before`, and its time falls inside its step.
- [ ] Walking the whole timeline, no two calls are under 12 seconds apart, and none are more than 150 seconds apart
      (aim for 120).
- [ ] Each effort has a get-ready (`before` 15) and a GO (`at` 0); the last effort (and the first of the last set,
      if there are sets) says "LAST".
- [ ] Titles are capitals and at most 22 characters; details at most 48 characters.
- [ ] Field names are spelled exactly as in the schema, and the file is valid JSON (no trailing commas, no
      comments).
- [ ] The total time matches what the rider asked for.
