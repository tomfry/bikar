# Training links: Apple Health, intervals.icu and Export ride

Rides go out to where riders keep their training, and what Bikar needs comes back in. Garmin Connect needs partner
approval first, and isn't built.

| Link | Out of Bikar | Into Bikar | Where |
|---|---|---|---|
| Apple Health (iPhone, iPad) | each ride, as an indoor cycling workout | body weight, offered to the profile | Settings › Sharing › Apple Health; the ride's results |
| intervals.icu | each ride, as a FIT file | the workouts planned on its calendar, into Your workouts | Settings › Sharing › intervals.icu; the ride's results |
| TrainingPeaks (once its helper is in the status file) | each ride, as a FIT file | the workouts planned on its calendar, into Your workouts | Settings › Sharing › TrainingPeaks; the ride's results |
| Export ride | the ride as a .fit (or .tcx) file, through the share sheet, for any app | | the ride's results |
| Strava | each ride, as a FIT file | | Settings › Sharing › Strava |

## The code

The maths and the formats are in BikarCore, tested, with no UI; the app has the services and the screens.

- `Packages/BikarCore/Sources/BikarCore/Links/IntervalsICU.swift`: the requests (HTTP Basic, user `API_KEY`,
  password the rider's key, as intervals.icu's OpenAPI document at `https://intervals.icu/api/v1/docs` says), what the
  replies mean, and a planned workout turned into one of Bikar's. The network is a `Transport` handed in.
- `Packages/BikarCore/Sources/BikarCore/Links/HealthRide.swift`: what a ride puts in Health (energy from work, readings
  every five seconds) and when Health's weight is worth offering.
- `Packages/BikarApp/Sources/BikarApp/Services/IntervalsService.swift`: the key and athlete ID in the Keychain, uploads,
  fetching the calendar.
- `Packages/BikarApp/Sources/BikarApp/Services/AppleHealth.swift`: HealthKit, compiled for iPhone and iPad only
  (`#if canImport(HealthKit) && !targetEnvironment(macCatalyst)`); on a Mac it says Health isn't there and links
  nothing.
- `Packages/BikarApp/Sources/BikarApp/App/AppModel+Links.swift`: after a ride is saved (the three places Strava's
  automatic upload is), the ride goes to Health and intervals.icu if the rider has set them up; the results page's
  buttons; fetching planned workouts into the workout store; taking Health's weight.
- `Packages/BikarApp/Sources/BikarApp/Services/PendingUploads.swift`: uploads that were cut off, tried again when Bikar
  opens or comes to the front, further apart each time, for a week. Strava's and TrainingPeaks' whenever the answer was
  lost (both say if they have the ride already); intervals.icu's only when the request never left the device.
- `Packages/BikarApp/Sources/BikarUI/Settings/LinkSettingsViews.swift`: the Apple Health and intervals.icu pages and the
  weight card. The results page (`RideSummaryView`) has an intervals.icu row, a Health row and Export ride.

## Apple Health

**Written:** an `HKWorkout` (cycling, indoor, `HKMetadataKeyIndoorWorkout`, `HKMetadataKeyExternalUUID` = the ride's ID,
brand "Bikar") from the ride's start for its moving time, with:

- active energy: the ride's work in kJ, divided by 4.184 and by a gross efficiency of 24%, so about 1 kcal a kJ, the rule
  bike computers use (`HealthRide.kilocalories`);
- cycling distance: the ride's virtual distance;
- heart rate, cycling power, cadence and speed: one reading every five seconds, each the average of the samples in it,
  leaving out seconds with no strap or no pedalling (`HealthRide.readings`). About 720 readings an hour for each.

Before saving, Bikar asks Health for a workout with the ride's ID, so a ride saved from the rider's other device (Health
syncs between iPhone and iPad) isn't saved twice. That's why it asks to read workouts as well as weight.

**Read:** the latest body weight. If it's from the last 90 days, at least 0.3 kg from the profile's, and within the
profile's range (35–160 kg), the top of Settings and the Health page offer it ("Health has you at 76.4 kg on 12 Nov.
Your profile says 78.0 kg." **Use 76.4 kg** / **Not now**). Not now remembers that reading, so it's offered again only
when Health has a new one. Bikar never changes the weight by itself.

**Asking:** only when the rider taps **Connect Apple Health**. Health shows its sheet once; after that the page says
where to change it (the Health app › profile › Apps › Bikar). Saving is on by default once allowed (**Save every ride
automatically**), and any ride can be saved from its results.

**Signing:** `project.yml` adds `com.apple.developer.healthkit` and the two usage strings. Mac profiles never carry
HealthKit, so the Mac Catalyst build signs with `Bikar/Bikar-Mac.entitlements` (the same iCloud entries, without
HealthKit) through `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]`. Keep the two files' iCloud entries in step. To run on a phone,
your own App ID needs the HealthKit capability: add it in Xcode's Signing & Capabilities, or in your developer account.

## intervals.icu

- **Connecting:** the rider pastes their **Athlete ID** and **API Key** from intervals.icu › Settings › Developer
  Settings. Bikar checks them with `GET /api/v1/athlete/{id}` and keeps them in the Keychain (`intervals.apikey`,
  `intervals.athlete`) only if intervals.icu accepts them. The key goes only to intervals.icu, in the Authorization
  header; it's never in an address, a log or on screen. Disconnect forgets both, and the workouts fetched with them.
- **Uploading:** `POST /api/v1/athlete/{id}/activities`, multipart, field `file`: the same FIT file Strava gets
  (`FIT.activity`), named and described as on Strava, `external_id` `bikar-<ride ID>`, `device_name` Bikar. The reply's
  activity ID is kept on the ride (`RideRecord.intervalsActivityID`, synced with the ride), and the results link to
  `https://intervals.icu/activities/<id>`. Automatic upload is on by default once connected.
- **Planned workouts:** **Get planned workouts** lists the calendar from today for two weeks
  (`GET /api/v1/athlete/{id}/events?oldest=…&newest=…&category=WORKOUT&ext=zwo`), keeps the bike workouts, and reads
  each one's `.zwo` (`workout_file_base64`, or `GET …/events/{eventId}/download.zwo` when it didn't come) with
  `WorkoutImport`. They go into Your workouts with the ID `icu-<event>`, so fetching again replaces them, and a workout
  gone from the calendar goes from Bikar. Workouts with no power steps (heart rate or pace only) are left out, and the
  page says so.

A fetched workout's day is `IntervalsService.day(of:)` ("2026-11-18"). `AppModel.plannedWorkouts` lists both calendars' workouts together, in date
order, each with its source (`PlannedSource`) and day.

## TrainingPeaks

TrainingPeaks' Partner API (github.com/TrainingPeaks/PartnersAPI/wiki) is for approved partners only, and its sign-in
needs Bikar's client secret, which no build of Bikar carries: a sign-in helper on bikar.app holds it, as Strava's helper
does. The app offers TrainingPeaks only while the status file names that helper (`helpers.trainingpeaks`,
docs/status-file.md); without it, Settings › Sharing › TrainingPeaks says it isn't available yet, and the results page
has no TrainingPeaks row. There's no TrainingPeaks setting in the app or its build.

- **Connecting:** the app asks the helper which app, system (sandbox or production) and redirect to use (`GET`), opens
  `oauth[.sandbox].trainingpeaks.com/OAuth/Authorize` in the browser's sign-in sheet (`ASWebAuthenticationSession`) with
  the scopes `athlete:profile workouts:read file:write` and that redirect (`bikar://trainingpeaks`), and hands the code
  to the helper (`POST {"action":"code"}`), which adds the secret and gets the rider's tokens from TrainingPeaks. The
  tokens and the rider's name (`GET /v1/athlete/profile`) are kept in the Keychain (`trainingpeaks.tokens`), and the
  helper's app (no secret) in UserDefaults for refreshes. Access tokens last minutes: they're refreshed through the
  helper (`POST {"action":"refresh"}`) a minute before they run out, or after a 401, one refresh at a time. TrainingPeaks
  refusing a refresh (`"from":"trainingpeaks"`, 400 or 401) signs the rider out; the helper's own trouble (a wrong
  secret, TrainingPeaks down) keeps the sign-in. Disconnect forgets the tokens and the workouts fetched
  with them, refreshes the access token if it has run out, and calls TrainingPeaks' `POST /oauth/deauthorize` directly
  (it needs only the access token); if that fails, the page asks the rider to remove Bikar on TrainingPeaks too. The
  sign-in page is sent a random `state`, and a callback that doesn't bring it back is refused.
- **Uploading:** straight to TrainingPeaks, `POST /v3/file`, JSON with the FIT file in base64 (`UploadClient` Bikar, a
  file name without spaces or dots, the title and description Strava gets, `Type` Bike, `WorkoutDay` and `StartTime`
  with the device's offset, and `WorkoutId` when the ride was a workout fetched from TrainingPeaks, so it completes it).
  TrainingPeaks reads the file in its own time: the app asks `GET /v3/status/{id}` (the `Location` it gave, only on the
  API's own host) for up to about half a minute. The workout's ID is kept on the ride
  (`RideRecord.trainingPeaksWorkoutID`; empty when TrainingPeaks hadn't said yet, or had the file already, 422).
  Automatic upload is on by default once connected.
- **Planned workouts:** **Get planned workouts** reads `GET /v2/workouts/{today}/{in 13 days}?includeDescription=true`
  (scope `workouts:read`), keeps the bike and mountain-bike workouts not yet ridden, and turns each one's `Structure` into
  steps (`TrainingPeaks.convert`): `Step` and `Repetition` blocks, lengths in seconds (or minutes), targets as
  `PercentOfFtp` or watts, a range ridden at its middle, cadence targets, and the workout builder's own form (lower-case
  keys, `targets` lists with `primaryIntensityMetric`, `rampUp` and `rampDown` blocks, ridden as ramps). Steps with
  heart-rate, pace, RPE or no targets, or a distance, are left out and counted; a workout with nothing left (or no
  structure) is skipped. They go into Your workouts as `tp-<id>`, beside intervals.icu's, and Workouts › My workouts
  shows both calendars' first, labelled with where each came from and its day.

## Export ride

The results page's **Export ride** shares the ride's `.fit` file (and, smaller, its `.tcx`) through the share sheet:
Files, AirDrop, Garmin Connect, TrainingPeaks or any app that takes the file. On a Mac it's a save panel.
The FIT file is the one Strava and intervals.icu get: a virtual ride with the track, the heights and every second of
power, heart rate, cadence and speed.

## Tests

- `Packages/BikarCore/Tests/BikarCoreTests/LinksTests.swift` (17): credentials, requests (the key in the header and
  never the address, the query encoding, the multipart body), replies, failures, planned workouts from recorded
  calendars, energy, readings and the weight offer.
- `BikarTests/LinksAppTests.swift`: the service on recorded replies (a refused key isn't kept; the uploaded body is the
  ride's FIT file, whole; planned workouts keep their days after a relaunch), the weight offer, and, on a simulator where
  Health has said yes, a ride saved once and found the second time. The Keychain's intervals.icu entries are put back
  as they were.
- `Packages/BikarCore/Tests/BikarCoreTests/TrainingPeaksTests.swift` (23): the app from the helper (never a secret), the
  sign-in and its helper requests, which helper errors sign out, the API requests (the token in the header only), the
  upload's body, following its status, refreshing after a 401, structures from the Partner API's documented examples
  and the builder's form, and the client on recorded calendars.
- `BikarTests/TrainingPeaksAppTests.swift`: the service on the recorded helper and TrainingPeaks (`TrainingPeaksStub`,
  also behind `-bikar-test-trainingpeaks`, which offers it without a status file): offered only while the status file
  names the helper, a sign-in kept only when it works and never holding a secret, a refresh refused by TrainingPeaks
  signing out but the helper's trouble not, the uploaded FIT file, planned workouts' days, and both calendars listed
  together.
- `BikarUITests/TrainingPeaksUITests.swift`: connect, fetch and disconnect on the recorded TrainingPeaks, and "not
  available yet" while the status file names no helper.
- `BikarUITests/LinksUITests.swift`: connect, fetch and disconnect on the recorded intervals.icu
  (`-bikar-test-intervals`, a Debug-only stand-in); a wrong athlete; the Health page and the weight offer
  (`-bikar-test-health-weight 72.5`). `TEST_RUNNER_BIKAR_LINKS_ALLOW_HEALTH=1` says yes on Health's sheet.

Nothing here talks to a real intervals.icu account.
