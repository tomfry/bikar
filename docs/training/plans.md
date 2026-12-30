# Training plans

Multi-week plans that adapt. A rider picks a plan, their riding days and hours a week, and Bikar lays every session out
on those days, picks each workout from the library, and keeps the plan honest as the weeks go by: sessions missed are
moved or dropped, a tired rider's hard day is eased or swapped, the FTP is retested every four to six weeks, and
calendar races can stand in for hard sessions.

## Where it lives

| What | Where |
|---|---|
| The format, read and checked | `Packages/BikarCore/Sources/BikarCore/Plans/TrainingPlan.swift`, `PlanFile.swift` |
| The engine (layout and adaptation) | `Plans/PlanSchedule.swift` |
| What it reads from the rest of Bikar | `Plans/PlanInputs.swift` (`PlanFitness`, `PlanLibrary`, `PlanRaces`), `Plans/PlanFitnessModel.swift` |
| The six plans | `Packages/BikarCore/Sources/BikarCore/Resources/Plans/*.json` |
| The format for agents and people | `docs/agents/writing-plans.md`, `docs/agents/plan.schema.json` |
| The rider's enrolment, synced | `Packages/BikarApp/Sources/BikarApp/Storage/PlanStore.swift` (UserDefaults and iCloud's key-value store, `bikar.trainingPlan`) |
| Screens | `Packages/BikarApp/Sources/BikarUI/Plans/` (`TodaySessionCard` on Home, `PlansPage`: calendar, chooser, setup, a day) |
| Tests | `Packages/BikarCore/Tests/BikarCoreTests/PlanTests.swift` |

## The plans

| Id | Name | Weeks | Hours | Days | Tests |
|---|---|---|---|---|---|
| `ftp-builder` | FTP Builder | 6 | 4–10 | 3–6 | weeks 1 and 6 (last day) |
| `base-builder` | Base Builder | 8 | 3–12 | 3–6 | weeks 1 and 5 |
| `climbs-and-sportives` | Climbs and Sportives | 12 | 5–12 | 3–6 | weeks 1, 5 and 9 |
| `back-on-the-bike` | Back on the Bike | 4 | 2–8 | 2–5 | week 2 (none in the first week back) |
| `race-ready` | Race Ready | 6 | 4–10 | 3–6 | weeks 1 and 5; races as sessions, a race to finish |
| `keep-fit` | Keep Fit | 4, repeating | 2–8 | 2–5 | each time round (skipped if FTP set in the last 3 weeks) |

Every plan keeps three weeks on and one easier (checked when it's read), and tests every four to six weeks.

## Design

**Only the enrolment is kept** (`PlanEnrolment`: plan id, start day, riding days, hours, long-ride day, usual ride
hour, FTP at the start, and the rider's own skips and moves). The calendar (`PlanSchedule`) is worked out from it, the
rides (`TrainingRide`, from the fitness store) and the fitness model each time, so it can never drift from what was
ridden, and a change of days or hours re-lays the rest of the plan at once. `PlanStore` caches it by the rides, the FTP,
the enrolment and the hour.

**Layout.** Weeks run Monday to Sunday. A week's time is `hours × load` (the first week, started midweek, only uses the
days left). A test takes its own length; the rest is shared by `share`, each within its kind's range, to 5 minutes. A
rider with fewer days than sessions rides the first ones, and always the test. Days are chosen by scoring every way of
placing the week's sessions (7! at most): the long ride on the long-ride day, tests first (or last), hard days apart
(Sunday to Monday counts), never a hard day before a test, recovery after a hard day.

**Workouts** come from the library by kind and length, taking turns week by week among those about as near (within 5
minutes or 15%). An endurance, recovery or cadence session with nothing within 25% of its length is a ride of that
length with the bunch (Just ride). A kind the library hasn't got falls back to its neighbours.

**Adaptation**, in this order:

1. A test within 21 days after the FTP was set (test, by hand, or a confirmed rise) becomes an easy ride.
2. An FTP over 42 days old with no test that week gets one, on the week's first riding day still to come.
3. The rider's skips and moves (a move onto a day with a session swaps them).
4. Each day in turn: ridden (its workout, 60% of its stress, or 75% of its time and 40% of its stress; a race for a
   raceable session; a test only by a test workout or the FTP being set that day) is done. Missed: a hard session or
   the long ride moves to a later free (or easy) riding day of its week with no hard day either side (a test, within
   seven days), preferring a day already ridden that would do for it; otherwise it's dropped.
5. Today: after 8 or more days without riding, the rest of the week's hard sessions go a step easier and 20% shorter.
   Form under −20 eases a hard session 5% (`SoloPlan.workoutBias`); under −30 (or −20 for a test) it becomes an easy
   ride and the session moves later in the week if there's room.
6. Races: a raceable session today or in the coming week offers the calendar race of a suitable kind within two hours of
   the rider's usual time and 60–160% of the session's length (only while riding with others is open).

## Interfaces

- **fitness** (`FitnessModel`, Training/Fitness.swift) conforms to `PlanFitness`: `form(on:)`, `fitness(on:)`, `ftp`,
  `ftpSetOn`. The app passes `app.fitness.model` and `app.trainingRides`.
- **workouts**: kinds are the workout file's `focus` spellings (`WorkoutFile.focusName`/`focusNamed`), plus `cadence`
  and `test`. Library tests (`focus` test) count as tests; the ramp test is a plan's default test, counted as 25 minutes.
- **The weekly summary** reads `app.planProgress(weekStarting:)` → `PlanProgress` (plan name, week of weeks, phase,
  sessions done/planned, stress done/planned).
- **Launch flags** for tests and screenshots: `-bikar-plan <id>` (start that plan this week on Tue/Thu/Sat/Sun, 6 h;
  `none` leaves it), `-bikar-sheet plans` (open the plan page), `-bikar-plan-setup <id>` (open a plan's setup),
  `-bikar-plan-day today` (open today's day).

## Limits

- intervals.icu's planned workouts (`icu-<event>` in Your workouts) aren't merged into the plan's days.
- The plan doesn't project form forward (`FitnessModel.project`) to ease future days; it adapts on the day.
- Plan names, notes and phases come from the JSON files and are shown through `trData` (translated once the language
  files have them).
