# Writing Bikar training plans

Bikar is an indoor cycling app that works with any smart trainer. A training plan in Bikar is one small JSON file: a
run of weeks, each with a phase, how much of the rider's time it uses, and its sessions by kind, most important first.
This page is written for AI agents asked to write a plan ("eight weeks to get me up Alpe d'Huez, four days a week"),
but anyone can follow it. It has the format, the rules every plan keeps, how Bikar turns a plan into a rider's
calendar and adapts it, two complete examples and a checklist.

A plan never names days, hours or workouts. The rider chooses their days, their hours a week and their long-ride day
when they start it, and Bikar lays the plan out on them, picks a workout from its library for each session, and keeps
adjusting as the weeks go by. So write what each week should do, and leave the when and the which to Bikar.

## What you're making

One `.json` file per plan, in UTF-8. It holds:

- **who it is:** an `id`, a `name`, a `goal`, a one-line `summary` and a few sentences of `note`;
- **who it suits:** the weekly `hours` and riding `days` it's made for;
- **the weeks, in order:** each a `phase` ("Base", "Build", "Recovery"…), a `load` (the share of the rider's weekly
  hours it uses) and its `sessions`, the most important first.

The schema is [`plan.schema.json`](plan.schema.json), beside this page (JSON Schema, draft 2020-12). The six plans that
come with Bikar are in `Packages/BikarCore/Sources/BikarCore/Resources/Plans/`: read one before writing your own.

## Where the file goes

- **iPhone and iPad:** the Files app, On My iPhone (or iPad) › Bikar › Plans.
- **Mac:** Bikar's container, `~/Library/Containers/<Bikar's bundle id>/Data/Documents/Plans`.
- Name the file after its id, like `alpine-eight.json`. Bikar reads the folder each time the plans page opens; a file it
  can't use is listed there with the reason (`alpine-eight.json: week 3, session 2: unknown kind "vo3"…`).

## Every field

### The plan

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `format` | string | yes | `"bikar-plan"` |
| `version` | integer | yes | `1` |
| `id` | string | yes | Lowercase letters, digits and single hyphens, up to 60 characters. Not one of Bikar's own: `ftp-builder`, `base-builder`, `climbs-and-sportives`, `back-on-the-bike`, `race-ready`, `keep-fit`. |
| `name` | string | yes | Up to 40 characters, title case: `"Alpine Eight"`. |
| `goal` | string | yes | `ftp`, `base`, `climbing`, `sportive`, `comeback`, `race` or `maintain`. |
| `summary` | string | no | One line, up to 120 characters. |
| `note` | string | no | Who it's for and how it works, up to 600 characters. |
| `order` | integer | no | Only for Bikar's own plans (sorting). Leave it out. |
| `hours` | [number, number] | no | The weekly hours it's made for, fewest first, each 1 to 30. Default `[3, 12]`. Riders can choose others; the picker says when they do. |
| `days` | [integer, integer] | no | Riding days a week it's made for, fewest first, each 1 to 7. Default `[3, 6]`. |
| `repeat` | boolean | no | `true`: when the last week ends, it starts again from week 1 (a maintenance plan). Default `false`. |
| `weeks` | array | yes | 1 to 24 weeks, in order. |

### A week

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `phase` | string | yes | Up to 24 characters, shown on the calendar: `Base`, `Build`, `Recovery`, `Peak`, `Taper`, `Test`, `Race week`… |
| `load` | number | yes | 0.3 to 1.5: how much of the rider's weekly hours the week uses. `1` is all of them, `0.6` an easier week, `1.1` a big one. |
| `note` | string | no | What the week is for, up to 300 characters. |
| `sessions` | array | yes | 1 to 7 sessions, **most important first**. |

### A session

| Field | Type | Required | Allowed values, units, default |
|---|---|---|---|
| `kind` | string | yes | `recovery`, `endurance`, `tempo`, `sweet-spot`, `threshold`, `vo2`, `anaerobic`, `sprint`, `cadence`, `climbing`, `mixed` (race simulation) or `test` (an FTP test). The same words as a workout file's `focus`. |
| `share` | number | no | 0.1 to 5: its share of the week's time against the week's other sessions. Default `1`. A long ride is usually `2`, a recovery ride `0.6`. A test's length is its own, whatever its share. |
| `long` | boolean | no | The week's long ride: it goes on the rider's long-ride day. Only `endurance`, and one a week. |
| `minutes` | [integer, integer] | no | Shortest and longest it may be, each 15 to 360. Default: the kind's own range (below). |
| `workout` | string | no | A workout's id (`"ss-60"`) to ride that one rather than one Bikar chooses. Rarely needed. |
| `race` | boolean | no | A race on Bikar's calendar can be ridden as this session. Use it for `vo2`, `anaerobic`, `mixed` and `sprint`. Not for a test. |
| `day` | string | no | `first` or `last`: where in the week it goes. A test goes first (ridden fresh) unless you say `last`. |
| `note` | string | no | Why it's there this week, up to 200 characters. |

Each kind's own range, in minutes: recovery 20–60, endurance 45–300, tempo and sweet spot 30–120, threshold 30–100, VO₂
and anaerobic 30–90, sprint 20–75, cadence 30–75, climbing 30–150, race simulation 30–120, test 20–75.

## The rules

Bikar refuses a file that breaks these, and says which.

1. **Three weeks on, one easier.** In every four weeks in a row (going round, for a plan that repeats), at least one
   week's `load` is at most 85% of the hardest of the four. A plan shorter than four weeks is free of this.
2. **An FTP test every four to six weeks.** A plan longer than six weeks (or one that repeats) has `"kind": "test"`
   sessions: the first in week 1 or 2, then each 4 to 6 weeks after the one before, and the last no more than 6 weeks
   before the end (or, going round, 4 to 6 weeks before the first again). A test is one session of its week, at most one
   a week.
3. **One long ride a week, at most,** and only an `endurance` one.
4. **Unknown fields are errors.** Spell the fields exactly as above.
5. **Most important first.** A rider with three days rides a week's first three sessions (and its test, if it has one,
   whatever its place). Put the week's key session first, the long ride second or third, and the extras (recovery, a
   second endurance ride) last.

## How Bikar uses it

You don't write any of this, but knowing it helps you write a plan that works.

- **Days and hours.** The rider picks their riding days, hours a week and long-ride day. Each week's time is `hours ×
  load`; a test takes its own 25 minutes or so, and the rest is shared out by `share`, each session within its kind's
  range, to the nearest five minutes.
- **Which day.** The long ride goes on the long-ride day; a test first in the week (or last); hard sessions on days
  apart, never the day before a test, with an easy day after a hard one where it can.
- **Which workout.** The library's workout of that kind nearest the session's length (taking turns week by week among
  those about as near). A steady session with nothing in the library within a quarter of its length is a ride of that
  length with the bunch.
- **A session missed.** A hard one (or the long ride) moves to a later free or easy day of its week, if there's one
  not next to another hard day; a test can move into the next week. Otherwise, and for an easy one, it's dropped. A
  ride on a free day that would do for the missed session counts as it.
- **Form.** On the day, with form (fitness minus fatigue) under −20, a hard session's targets are eased 5%; under −30 (or
  under −20 for a test) it becomes an easy ride, and the hard session moves later in the week if there's room.
- **Back from a break.** Eight days or more without riding, and the rest of the week's hard sessions are a step easier
  and shorter.
- **The threshold.** Every target is a percentage of the rider's FTP, so a new FTP moves every session with it. A test
  within three weeks of the FTP being set (by a test, by hand, or by confirming a rise Bikar spotted) is an easy ride
  instead; an FTP six weeks old with no test that week gets one added.
- **Races.** A `race` session, today or in the week ahead, offers a race on the calendar of a suitable kind within two
  hours of the rider's usual time and about the session's length; a race ridden that day counts as the session.

## Examples

### Alpine Eight

Eight weeks for a mountain trip, for four to ten hours a week: tests in weeks 1 and 5, an easier fourth and eighth week,
and the long ride growing.

```json
{
  "format": "bikar-plan",
  "version": 1,
  "id": "alpine-eight",
  "name": "Alpine Eight",
  "summary": "Eight weeks of long climbs and long rides for the mountains",
  "note": "For a week in the Alps. Seated climbing and sweet spot for the long cols, a long ride every weekend, and an easier week in every four.",
  "goal": "climbing",
  "hours": [4, 10],
  "days": [3, 5],
  "weeks": [
    { "phase": "Base", "load": 0.85, "sessions": [
      { "kind": "test", "note": "Sets every target in the plan." },
      { "kind": "climbing" },
      { "kind": "endurance", "long": true, "share": 2 },
      { "kind": "tempo" },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Build", "load": 0.95, "sessions": [
      { "kind": "climbing" },
      { "kind": "endurance", "long": true, "share": 2.2 },
      { "kind": "sweet-spot" },
      { "kind": "tempo" },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Build", "load": 1.05, "sessions": [
      { "kind": "climbing" },
      { "kind": "endurance", "long": true, "share": 2.4 },
      { "kind": "threshold" },
      { "kind": "sweet-spot" },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Recovery", "load": 0.6, "sessions": [
      { "kind": "sweet-spot", "minutes": [30, 60] },
      { "kind": "endurance", "long": true, "share": 1.5 },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Build", "load": 0.95, "sessions": [
      { "kind": "test" },
      { "kind": "climbing" },
      { "kind": "endurance", "long": true, "share": 2.4 },
      { "kind": "threshold" },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Peak", "load": 1.05, "sessions": [
      { "kind": "climbing" },
      { "kind": "endurance", "long": true, "share": 2.6 },
      { "kind": "vo2", "note": "For the steep ramps." },
      { "kind": "sweet-spot" },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Peak", "load": 1.1, "sessions": [
      { "kind": "climbing" },
      { "kind": "endurance", "long": true, "share": 2.8 },
      { "kind": "threshold" },
      { "kind": "vo2" },
      { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Taper", "load": 0.55, "note": "Fresh legs for the trip.", "sessions": [
      { "kind": "vo2", "minutes": [30, 45] },
      { "kind": "endurance", "long": true, "share": 1.2 },
      { "kind": "recovery", "share": 0.6 } ] }
  ]
}
```

### The least you can write: Two Weeks Steady

Under four weeks, no easier week or test is needed.

```json
{
  "format": "bikar-plan",
  "version": 1,
  "id": "two-weeks-steady",
  "name": "Two Weeks Steady",
  "goal": "base",
  "weeks": [
    { "phase": "Base", "load": 0.8, "sessions": [ { "kind": "endurance", "long": true, "share": 2 }, { "kind": "tempo" }, { "kind": "recovery", "share": 0.6 } ] },
    { "phase": "Base", "load": 0.9, "sessions": [ { "kind": "endurance", "long": true, "share": 2 }, { "kind": "sweet-spot" }, { "kind": "recovery", "share": 0.6 } ] }
  ]
}
```

## Before you hand it over

- [ ] `"format": "bikar-plan"`, `"version": 1`, and a `goal`.
- [ ] The `id` is lowercase with hyphens, new, not one of Bikar's own, and the file is named `<id>.json`.
- [ ] Every week has a `phase`, a `load` from 0.3 to 1.5, and 1 to 7 sessions, the most important first.
- [ ] One week in every four is easier (its load at most 85% of the hardest of the four).
- [ ] Over six weeks long: a test in week 1 or 2, then every 4 to 6 weeks, the last within 6 weeks of the end.
- [ ] At most one long ride a week, and it's `endurance`; at most one test a week.
- [ ] Field names spelled exactly as in the schema; valid JSON (no trailing commas, no comments).
- [ ] The words are your own: plain, warm and short, like the plans that come with Bikar.
