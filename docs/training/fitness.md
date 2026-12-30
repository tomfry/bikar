# Fitness: the model, the Fitness page and what a ride did

Everything here is worked out on the device from your rides; the maths is in BikarCore
(`Packages/BikarCore/Sources/BikarCore/Training/`, tested in `FitnessTests.swift`), the store and screens in the app.

## What's worked out

| What | How | Where |
|---|---|---|
| Power zones | Coggan-style, as shares of FTP: Z1 under 56%, Z2 56–75, Z3 76–90, Z4 91–105, Z5 106–120, Z6 121–150, Z7 over 150 | `PowerZone` (Zones.swift) |
| Heart-rate zones | Shares of maximum heart rate: under 60%, 60s, 70s, 80s, 90% up (as `HeartTrace` and the ride's tile) | `HeartZone` |
| A ride's stress | Normalised power (fourth-power mean of 30-second averages), intensity (NP / FTP), TSS (`hours × IF² × 100`) and work, at the FTP it was ridden with. Without power: from heart rate, each second's intensity being how far it is from resting (60) to threshold (90% of maximum), squared like power's, so an hour at threshold heart rate is 100 | `RideStress` (RideAnalysis.swift) |
| A ride's analysis | Its stress, seconds in each power and heart-rate zone, and its best power over 1 s to 2 h | `RideAnalysis` |
| Fitness, fatigue, form | Each day's stress moves fitness a 42nd and fatigue a 7th of the way towards it (`TrainingLoad`); form = fitness − fatigue. Form and fitness "on a day" are at its start, before its riding, and nil for the first 14 days | `FitnessModel`, `FitnessDay`, `FormState` (Fitness.swift) |
| Power curve | The best of every ride's bests at each length: all time and the last 90 days | `PowerCurve` |
| Threshold history | Every change (ramp tests, set by hand, rises confirmed). Changes from before the history was kept are read back from the FTP each ride was ridden with (a change to a ramp test's result is dated at the test) | `FTPHistory`, `FTPChange` (FTPHistory.swift) |
| The twenty-minute test | The library's `test-20`: 95% of its free effort of (nearly) twenty minutes; its results offer it as your threshold, up or down, and the history counts it as a test | `FTPTest` (FTPHistory.swift) |
| A rise in threshold | 95% of the best 20 minutes, or the best hour, ridden since the threshold was last set and in the last 90 days, when it's at least 2% above the threshold (and 2% above a rise turned down). Never used without the rider's yes | `FTPDetector`, `FTPRise` |
| How closely efforts went | Each workout effort's average power against its target; over the efforts, weighted by length, the mean distance off and the share of time within 5% (spot on ≤ 3%, close ≤ 7%) | `IntervalAccuracy` |
| The week | Monday to Sunday: rides, races, time, stress, distance, fitness on Monday morning and at the end, form at the end | `WeekSummary` (WeekSummary.swift) |

## Stored and synced

- **Rides** are in `RideHistory`, synced with their samples by RideHistorySync. A ride's TSS, NP and IF are worked out as
  it's ridden, and kept in its `RideRecord`.
- **Analyses** are derived, so never synced: `Application Support/fitness-analyses.json` (`{version, analyses: {ride
  id: RideAnalysis}}`), made when a ride is saved and, for older rides or rides from another device, worked through in
  the background (`FitnessStore.catchUp`, at launch after 8 s and when the Fitness page opens). A new
  `RideAnalysis.version`, a change of maximum heart rate or a ride's FTP works them out again.
- **Threshold changes** are in the progress ledger (`Progress.ftpChanges`, keyed by the change's time in ms), so
  they follow you through iCloud as XP does: merged as a union. Changes by hand within 15 minutes of each other are
  one (the Settings steppers).
- **A rise turned down** is per device (UserDefaults `bikar.ftpRiseDeclined`).
- The threshold itself is the profile's, on each device; every change to it goes into the history,
  with its source when it comes from a test (`AppModel.setFTP(_, source: .test)`) or a rise (`.detected`).

## For training plans

`FitnessModel` has what `PlanFitness` (Plans/PlanInputs.swift) asks for: `form(on:)`, `fitness(on:)`, `ftp`,
`ftpSetOn`; also `fatigue(on:)`, `days(from:through:)` and `FitnessModel.project(from:plannedTSS:)` (form ahead if a
plan is ridden). In the app: `app.fitness.model` and `app.trainingRides` (per ride: date, stress, minutes, workout id,
race or not, course key, heart-rate based, distance, ride id).

## Screens

- **Fitness page** (Home's chart button, or the fitness line on the progress card; `-bikar-sheet fitness`): today's
  fitness, fatigue and form with their week's change and what the form means; the form chart over 6 weeks, 3 months
  or a year with each day's TSS (drag to read); this week and last; the power curve (all time and 90 days, drag to
  read, five named lengths with W/kg); your threshold, a rise to confirm, its history as a chart and a list; your zones
  in watts and beats with the time in each over four weeks. With a training plan, each week also shows the plan's week,
  sessions ridden of those planned, and its stress against the plan's (`app.planProgress(weekStarting:)`).
- **A ride's results** (`RideTrainingCard`): stress (TSS, intensity, NP, work; heart-rate based said so), time in each
  power zone, how closely each effort was ridden (a bar over or under the line per effort), the new best efforts
  (best ever or of 90 days, with the old one), and fitness, fatigue and form after the day's riding with the week so far.
- **The suggestion card** (`FTPSuggestionCard`): says which effort and when, with *Use* and *Not now*.
- **The twenty-minute test's results** (`TwentyMinuteTestCard`): its threshold, with *Make it my threshold*.

## Testing

- `swift test --filter FitnessTests` in Packages/BikarCore.
- `BikarTests/FitnessStoreTests.swift`: the store against a folder of its own.
- `BikarUITests/FitnessUITests.swift`: the page from Home, and a workout's results (on the demo history below).
- Debug builds: `-bikar-fitness-demo` fills an empty history with 16 weeks of made-up rides (not sent to iCloud), and
  `-bikar-last-ride` opens the newest ride's results (`-bikar-last-ride efforts`: the newest workout's);
  `-bikar-sheet fitness -bikar-scroll curve` (or `weeks`, `threshold`, `zones`) opens the page at a card.

## Limits

- Heart-rate zones by threshold heart rate (LTHR) rather than maximum: the profile has no LTHR.
- The threshold isn't synced between devices (the profile isn't); only its history is.
