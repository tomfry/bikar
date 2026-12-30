# The status file

Bikar reads a small JSON file from bikar.app when it starts. The file carries:

- a welcome message,
- the latest version,
- the oldest version still supported,
- where each device downloads Bikar,
- where the helpers that finish sign-ins are (Strava's and TrainingPeaks'),
- **specials**: one-off events for the calendar,
- the rules for **riding with others**: its own minimum version, and a pause,
- the maintainers' **signed lists**: hidden names, and extra places to start finding riders,
- **maps** to download, each signed by a maintainer,
- a **featured workout**.

From these, the app greets riders, offers updates, asks anyone on a version that's too old to update before they
ride, and keeps versions with a known flaw off the network.

**The app never needs the file.** It starts and works fully without it: every part is optional, and each one only adds
to what's built into the app. Nothing waits for the file. With no file at all (offline, first launch, bikar.app down),
riders get the built-in calendar, maps, network starting points and sign-in helper, and maps downloaded before still
load from the device.

| | |
|---|---|
| Live address | `https://www.bikar.app/hubfs/bikar/app/status.json` (HubSpot File Manager, folder `bikar/app`) |
| Source | `hubspot/app/status.json` in bikar.app's own repository (private; maintainers check it out at `website/`, so the paths below start there) |
| App code | `Packages/BikarApp/Sources/BikarApp/Services/AppStatus.swift` (reading and deciding), `Packages/BikarApp/Sources/BikarUI/Home/AppStatusViews.swift` (the screens), `Packages/BikarApp/Sources/BikarApp/Services/MapDownloads.swift`, `Packages/BikarApp/Sources/BikarApp/Services/FeaturedWorkout.swift` |
| Shared code | `Packages/BikarCore/Sources/BikarCore/Multiplayer/Specials.swift`, `Packages/BikarCore/Sources/BikarCore/Multiplayer/Network/NetworkStart.swift`, `Packages/BikarCore/Sources/BikarCore/Maps/MapDownload.swift` |
| Tools | `bikar status check\|hidelist\|network\|map` (`Tools/bikar/StatusCommands.swift`), `bikar events --status` |
| Tests | `BikarTests/AppStatusTests.swift`, `BikarTests/StatusFilePartsTests.swift`, `Packages/BikarCore/Tests/BikarCoreTests/StatusPartsTests.swift`, `BikarUITests/AppStatusUITests.swift` |

## The file

A release with only a Mac download looks like this.

```json
{
  "format": "bikar-status",
  "version": 1,
  "updated": "2026-12-30",
  "welcome": {
    "id": "welcome-2026-11",
    "title": "Welcome to Bikar",
    "body": "Thanks for riding. Open Bike & sensors to pair your smart trainer, or turn on the demo bike to try everything first. Then race twelve rivals who talk back, ride an ERG workout set from your FTP, or switch to With others for a public race every 30 minutes.",
    "link": { "title": "Getting started", "url": "https://www.bikar.app/support#need" },
    "show": "once"
  },
  "latest": { "version": "0.9.12", "build": 20 },
  "minimum": { "version": "0.9.4", "build": 11 },
  "whatsNew": [
    "Ride on your power meter's watts instead of the trainer's",
    "Two new community maps"
  ],
  "devices": {
    "iphone": { "download": "" },
    "ipad": { "download": "" },
    "mac": { "download": "https://www.bikar.app/hubfs/bikar/downloads/Bikar-0.9.12-mac.dmg" }
  },
  "helpers": {
    "strava": "https://www.bikar.app/hs/serverless/bikar-strava"
  },
  "network": { "minimum": { "version": "0.9.4", "build": 11 } }
}
```

The iPhone and iPad links are empty because the site has no TestFlight or App Store link yet. Until there is one,
iPhones and iPads get the welcome but never an update message (see [Rules that keep riders riding](#rules-that-keep-riders-riding)).

### Fields

| Field | Required | What it does |
|---|---|---|
| `format` | yes | Always `"bikar-status"`. Any other value, and the app ignores the whole file. |
| `version` | yes | The file format's version: `1`. A version the app doesn't know means it ignores the whole file, so only change this for a change old apps can't read. To add something, add a field instead, because apps skip fields they don't know. |
| `updated` | no | A date, for people. The app ignores it. It shows which copy a server is handing out. |
| `welcome.id` | yes, for a welcome | Names the message. The app remembers the ids it has shown, so a new message needs a new id. |
| `welcome.title`, `welcome.body` | yes, for a welcome | Plain text. Keep the body to two or three sentences. A longer body scrolls. |
| `welcome.link` | no | `{ "title": "…", "url": "https://…" }`: a button that opens the link. The title defaults to "Read more". Only `https` links to `www.bikar.app`, `apps.apple.com` or `testflight.apple.com` are allowed. |
| `welcome.show` | no | `"once"` (the default) shows the message once per id. `"everyLaunch"` shows it every time the app starts. |
| `latest` | for updates | The newest version: `{ "version": "1.2", "build": 7 }`, or just `"1.2"`. The build can be a number or a string. |
| `minimum` | no | The oldest version that may still be used. Below it, the app asks you to update before you ride. Written the same way as `latest`. |
| `whatsNew` | no | Short lines shown with an update. Up to 12 are shown. |
| `devices.iphone` / `.ipad` / `.mac` | yes, for updates | `download` is the link the update button opens. It must be `https`, on `www.bikar.app`, `apps.apple.com` or `testflight.apple.com`. Empty means there's no download for that device yet. |
| `devices.<device>.latest`, `.minimum`, `.whatsNew` | no | Override the file's own values for one device, for when the Mac and the iPhone release apart. |
| `helpers.strava` | no | The address of Strava's sign-in helper, which must be under `https://www.bikar.app/hs/serverless/` (see [Moving a sign-in helper](#moving-a-sign-in-helper)). Missing means the app's built-in address, `https://www.bikar.app/hs/serverless/bikar-strava`. |
| `helpers.trainingpeaks` | no | The address of TrainingPeaks' sign-in helper (on bikar.app, beside Strava's), under the same prefix: `https://www.bikar.app/hs/serverless/bikar-trainingpeaks`. **Unlike Strava's, it has no built-in address: missing means TrainingPeaks isn't offered** (Settings › Sharing says it isn't available yet). An address that can't be used keeps whatever the app had. Add it once the helper is deployed with TrainingPeaks' credentials, to switch TrainingPeaks on for every rider. |
| `helpers.gallery` | no | The address of the map gallery's submission function (docs/map-gallery.md), under the same prefix. Missing means the built-in `https://www.bikar.app/hs/serverless/bikar-gallery-submit`. |
| `specials` | no | One-off events, each taking the place of the calendar's own event in its slot (see [Specials](#specials)). |
| `network.minimum` | no | The oldest version that may ride with others. Below it, solo rides go on and riding with others is off (see [Keeping versions off the network](#keeping-versions-off-the-network)). |
| `network.paused` | no | `true` turns riding with others off for every version, with `network.message`. |
| `network.message` | no | `{ "title": "…", "body": "…" }`: what the With others screen says while it's paused. |
| `network.start` | no | Extra DHT routers and Bikar nodes to start from, signed by a maintainer. Written by `bikar status network` (see [Signed parts](#signed-parts)). |
| `hideList` | no | The maintainers' signed list of hidden names, and since 2.3 of hidden maps (`maps`, by ID: docs/protocol.md section 9). Written by `bikar status hidelist`. |
| `maps` | no | Maps to download: `{ "id", "url", "indexes" }`, each signed by a maintainer. Written by `bikar status map`. |
| `featuredWorkout` | no | `{ "id", "title", "about", "url" }`: a workout offered at the top of For you (see [Featured workout](#featured-workout)). |

### How versions compare

The app compares its own `CFBundleShortVersionString` (`MARKETING_VERSION` in `project.yml`) and `CFBundleVersion`
(`CURRENT_PROJECT_VERSION`) with the file:

- **Number by number.** `1.10` is after `1.9`. Missing numbers count as zero, so `1.0` and `1.0.0` are the same.
- **Then by build, for the same version.** `1.2` build 6 is older than `1.2` build 7.
- **A version without a build covers every build of it.** A minimum of `"1.2"` lets in any 1.2 build. A latest of
  `"1.2"` offers nothing to someone already on any 1.2.
- **Only whole numbers and dots count as a version.** `1.2-beta` or `v1.2` makes that part of the file unreadable.

## What the app does

The check runs in the background when the home screen first appears. It runs again when the app comes back to the
front after more than six hours, which matters on a Mac that stays open for days. Nothing waits for it. The request
times out after 6 seconds (10 seconds in all), and then the app uses the copy it saved last time.

| What the file says | What the rider sees |
|---|---|
| A welcome whose id this device hasn't shown | A message in the app's dialog style, with the link (if there is one) and **Let's ride**. Closing it records the id, so it doesn't come back. With `"everyLaunch"`, it comes back at the next launch, but only once per launch. |
| A newer `latest`, with a download link for this device | **Update available**: "Bikar 1.2 is out. You have 1.1.", what's new, the download button and **Later**. It's shown once per new version. After Later, it waits for the next version. |
| A welcome and an update | The welcome first, then the update. |
| Below `minimum`, read fresh from bikar.app, with a download link | **Please update to keep riding** fills the home screen and can't be closed. It shows the download button, what's new, and **Check again**, which reads the file straight from bikar.app in case it has changed. |
| Up to date | Nothing. |
| Specials | They join the With others calendar (with a star), from two weeks ahead, in place of the regular event in their slot. |
| Below `network.minimum`, or `network.paused` | The With others screen says **Update to ride with others** (or the pause message) instead of the races, and the app leaves the network. Solo rides are unaffected. |
| Below `minimum` | As well as the update screen above, riding with others is off, even on the saved copy. |
| A signed list newer than the app's | Adopted, if a maintainer key in this build signed it. Otherwise ignored. |
| Maps | Downloaded in the background on Wi-Fi, checked, and added under **New maps** (solo), to free rides and to specials. |
| A featured workout | A **Featured** card at the top of Workouts › For you, with **Add to My workouts**. Nothing is downloaded until it's tapped. |

**The download button** is labelled for where it goes:

- **On a Mac**, it's **Download for Mac**. It opens the DMG link in the browser, and the screen explains how to swap in
  the new copy.
- **On an iPhone or iPad**, a `testflight.apple.com` link reads **Open TestFlight**, an `apps.apple.com` link reads
  **Open the App Store**, and any other link reads **Download**.

**A ride is never interrupted.** Messages appear only on the home screen. One that arrives during a ride, or while
its results are open, waits until both have closed. The update screen is drawn under a ride that's already going, so
the ride finishes and saves first.

### Rules that keep riders riding

Nothing in the file can stop anyone riding by mistake:

- **The wrong format or version.** If the file is missing, unreachable, not JSON, too big (over 64 KB), or has the
  wrong `format` or `version`, it's logged and ignored. The app uses its saved copy, or shows nothing.
- **A part that doesn't make sense.** It's left out and logged, and the rest of the file still counts. A welcome
  without a body, or a link that isn't `https`, is a part like this.
- **Version numbers that don't add up.** Then the app says nothing about updates. That covers a `minimum` above
  `latest`, an unreadable `latest` or `minimum`, and a `minimum` with no `latest`.
- **No download link for the device.** Then that device gets no update message of any kind, because a block with no
  way out would be a trap. This is why iPhones and iPads aren't prompted.
- **Offline, the saved copy never blocks.** Below the saved copy's `minimum`, the rider gets the closable
  **Update available** message ("Bikar 1.0 is no longer supported. Update to 1.2 to keep riding.") instead of the
  update screen. There are three reasons:
  - The download can't work offline, so a block would be a dead end with the rider already on the bike.
  - The saved copy may be out of date. The minimum may have come down since.
  - A minimum usually exists to keep old versions off the network or the site, which needs a connection anyway.

  Once the app is online and reads the file fresh, the block applies.
- **A failed check doesn't undo one that worked.** If a check later in the same run fails, nothing changes. Going
  offline and tapping Check again doesn't get anyone past the update screen.
- **Riding with others is the exception.** Below `minimum` or `network.minimum`, or while `network.paused`, the app
  stays off the network even on the saved copy and with no download link. It's not a trap: solo rides go on. This is
  how a version with a flaw in its network code is kept off the network. A ride with others that's under way when the
  file arrives finishes first.
- **The saved copy counts from launch.** At launch the app hands over the saved copy's parts (specials, the signed
  lists, maps, the network rules) straight away, before the check, so what it learned last time holds offline.

The log lines start `[status]`: what was read, from where, and why it did or didn't prompt.

## Editing the file

Edit `website/hubspot/app/status.json`. Then:

1. Check that it reads. Run `python3 -m json.tool website/hubspot/app/status.json`, and run the unit test
   `AppStatusTests/theFileForBikarAppReads`, which reads this file and fails on any problem (it's skipped without the
   private `website/` checkout).
2. Try it in the app before uploading:
   `xcrun simctl launch <device> <your bundle id> -bikar-status "$PWD/website/hubspot/app/status.json" -bikar-status-reset`.
   Add `-bikar-app-version 1.0 -bikar-app-build 1` to pretend to be an older version.

The common changes:

- **A new welcome.** Change `id` (for example `news-2026-12-london`), `title`, `body` and `link`. If the `id` stays
  the same, riders who saw the old message won't see the new one.
- **No welcome.** Remove the `welcome` object.
- **A new release.** Set `latest` to its `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, point `devices.mac.download`
  at the new DMG (it gets a new file name, such as `Bikar-1.1-mac.dmg`), and write a few `whatsNew` lines. Upload the
  DMG first, then this file.
- **Making everyone update.** Raise `minimum` to the version they need, and keep it at or below `latest`. Do this only
  when an old version really can't be used, for example when it can't ride with newer ones. It blocks every rider
  below that version who can reach bikar.app.
- **When the iPhone and iPad are out.** Put the public TestFlight link (`https://testflight.apple.com/join/…`), and later
  the App Store link, in `devices.iphone.download` and `devices.ipad.download`. Until then, those devices get no
  update messages.
- **When the Mac and iPhone release apart.** Give one device its own `latest`, `minimum` or `whatsNew`, for example
  `"mac": { "download": "…", "latest": "1.2", "whatsNew": ["…"] }`. Values it doesn't override come from the top of
  the file.
- **Taking a message back.** Upload a new file. Don't delete the file: apps that can't read it keep using their
  saved copy.
- **Moving a sign-in helper.** See below.
- **A special event.** See [Specials](#specials).
- **Keeping a version off the network, or pausing riding with others.** See
  [Keeping versions off the network](#keeping-versions-off-the-network).
- **Hiding a name, adding a map, adding starting points.** See [Signed parts](#signed-parts).

### Moving a sign-in helper

Strava's sign-in needs Bikar's Strava API secret, which can't ship in the app. A small function on HubSpot holds it (in
bikar.app's repository, with its own README) and finishes sign-ins, refreshes and Disconnect for the app. Rides never go
through it.

TrainingPeaks' sign-in works the same way, through `helpers.trainingpeaks`, except that it has no built-in address: the
app offers TrainingPeaks only while the file names its helper, so adding `"trainingpeaks":
"https://www.bikar.app/hs/serverless/bikar-trainingpeaks"` to `helpers` switches it on, and taking it out switches it
off (riders' sign-ins are kept for when it's back). Moving it follows the steps below with `helpers.trainingpeaks`, its
four secrets, and `curl -s <new address>` answering `{"service":"trainingpeaks",…}`.

It can move to another function on bikar.app, but not off it: the app accepts a helper address only under
`https://www.bikar.app/hs/serverless/`. The helper is handed riders' sign-in codes and refresh tokens, and this file
isn't signed, so an address anywhere else is refused (and logged), and the app keeps the address it had. Moving it to
another host takes an app update that changes `StravaService.helperPrefix`.

To move it to another function:

1. Deploy the same function there, with the same two secrets, and check it with
   `curl -s <new address>`: it answers `{"service":"strava","client_id":"…"}`.
2. Set `helpers.strava` to the new address and upload the file.
3. Leave the old helper running for a few days. Apps pick up the new address at their next launch (or within 6 hours
   on a Mac that stays open), and each keeps the last address it read, so riders who are offline for a while still
   reach a helper.

The address must be `https` and under that prefix. Anything else is left out and logged, and the app keeps the address
it had. Riders'
existing Strava sign-ins carry on through the new helper as long as it holds the same Strava app.

### Specials

A special is a one-off event (a Saturday grand prix, a group ride with the maintainers) that takes the place of the
calendar's own event in its half-hour slot. Every app that reads the file works out the same race from its fields, so
riders find each other with no server, as they do for the regular calendar. An app that hasn't read the file, or doesn't
have the special's map, rides the regular event in that slot.

```json
{
  "format": "bikar-status",
  "version": 1,
  "specials": [
    {
      "id": "london-gp-2026-11",
      "title": "London Grand Prix",
      "about": "Points at every sprint. A race for each category.",
      "start": "2026-11-21T14:00:00Z",
      "ride": "points",
      "map": "london",
      "laps": 6,
      "link": "https://www.bikar.app/"
    },
    {
      "id": "sunday-social-2026-11",
      "title": "Sunday social",
      "start": "2026-11-22T09:30:00Z",
      "ride": "groupRide",
      "map": "lakeside",
      "minutes": 60
    }
  ]
}
```

| Field | What it does |
|---|---|
| `id` | Lowercase letters, digits and single hyphens. It goes into the race id, so never reuse one. |
| `title` | Up to 40 characters, shown in place of the ride type's name. |
| `about` | Optional, up to 240 characters, shown under it. |
| `start` | UTC (or with an offset), on the hour or half past: `"2026-11-21T14:00:00Z"`. 19:00 UTC is the weekly series, so it's refused. |
| `ride` | `scratch`, `points`, `elimination`, `timeTrial`, `hillClimb`, `crit`, `chase`, `groupRide`, `groupWorkout` or `freeRide`. |
| `map` | A map id: a built-in one (`bikar maps`), or a downloaded map's route (`ring@3fa2c81b09d4`). |
| `laps` or `km` | For a race: laps, or a distance the app turns into laps the calendar's way. |
| `minutes` | For a group ride, group workout or free ride: 15 to 240. |
| `workout` | For a group workout: `sweetSpot`, `threshold`, `vo2`, `overUnders`, `sprints`, `pyramid`, `tempo` or `microBursts`. |
| `link` | Optional `https` link, shown as **More about it**. |

The rules that keep riders together:

- **Publish at least a day ahead.** Apps read the file at launch, every 6 hours on a Mac that stays open, and when
  With others opens (if it's been 15 minutes). The CDN adds up to 15 minutes. Riders see specials two weeks ahead.
- **Don't change a special once it's out.** Any change to its ride, map, laps or start makes a different race, and
  riders who read the old copy would be in another one. To cancel, remove it.
- **Only use a map every supported build has.** A build without the special's map ignores the special and rides the
  regular event in that slot, so a special on a newer map (Regent's Park, Richmond Park) splits riders by build: those
  on older builds never meet the ones in the special.
- **Races split by category** like the calendar's (except the chase), and earn category points.
- **The Monitor and `bikar` follow the file too**, so their bots ride specials (the Monitor checks every 15 minutes).
  Try a file before uploading it: `bikar status check website/hubspot/app/status.json`, and
  `bikar events --status website/hubspot/app/status.json --hours 48`.

### Keeping versions off the network

There are two minimums:

- **`minimum`** is for the whole app. When bikar.app can be read, a version below it gets the **Please update to
  keep riding** screen, as described above. Use it for a security flaw: riders who are online get the update before
  they ride again. Below it, riding with others is off even when the app is offline or the device has no download link
  yet.
- **`network.minimum`** is just for riding with others. Below it, the app can still ride solo; the With others screen
  says **Update to ride with others**, with the download button if there is one. Use it when an old version can't
  ride with new ones (a change to the network protocol or the race rules).

To switch riding with others off for everyone (a flaw found in the network code, before there's a fix):

```json
{
  "format": "bikar-status",
  "version": 1,
  "network": {
    "paused": true,
    "message": { "title": "Back soon", "body": "Riding with others is off while we fix a problem. Solo rides work as usual." }
  }
}
```

Apps leave the network as soon as they read it, except during a ride with others, which finishes first. Set
`"paused": false` (or remove it) to open it again.

### Featured workout

```json
{
  "format": "bikar-status",
  "version": 1,
  "featuredWorkout": {
    "id": "hill-repeats",
    "title": "Hill repeats",
    "about": "Five climbs at threshold, with the coach on every one.",
    "url": "https://www.bikar.app/hubfs/bikar/workouts/hill-repeats.json"
  }
}
```

Upload the workout file (docs/workout-format.md) to HubSpot's File Manager first. `id` must be the file's own id: the
app refuses a download that's a different workout. It's downloaded only when a rider taps **Add to My workouts**, and
then kept in their workouts folder like any workout file.

## Signed parts

Three parts change what every app trusts or connects to, so a maintainer signs them with a key that's kept off
HubSpot. Whoever controls the HubSpot account can change the rest of the file, but not these.

| Part | What it does | Written by |
|---|---|---|
| `hideList` | Names hidden on every phone (and riders barred), and maps refused and taken off every phone. It also spreads between riders. | `bikar hide …` (`--key` for a rider, `--map` for a map), then `bikar status hidelist <file>` |
| `network.start` | Extra DHT routers and Bikar nodes (`bikar node`) to start from. They only add to the ones built in. | `bikar status network <file> --routers host:port,… --nodes host:port,…` |
| `maps[]` | A map to download. The package itself is signed. | `bikar map sign <map> --key ~/.bikar/maintainer.key --countersign`, then `bikar status map <file> <map> --url … --index route=128` |

**The maintainer key.** Make it once with `bikar keygen`. It writes the private key to `~/.bikar/maintainer.key`; keep a
copy somewhere safe and never commit it. (`bikar keygen --force` makes another, and keeps the old one beside it as
`maintainer.key.old-<date>`.) Put the public key it prints in `ModerationBook.maintainerKeys`
(`Packages/BikarCore/Sources/BikarCore/Multiplayer/Names.swift`) and ship a build: only builds that list a key trust
what it signs. Until then the list is empty, and apps ignore every signed part.

**Starting points.** Each `bikar status network` makes a new list, one version up, replacing the last. Apps keep the
newest they've seen, so a list can't be rolled back by uploading an old file.

**Maps.**
1. Countersign the map with the maintainer key. The author's own signature isn't enough, because the app installs it
   without asking.
2. Upload the `.bikarmap` to File Manager, for example to `bikar/maps/`.
3. Run `bikar status map` with its address. It checks the app would take the map and adds it to `maps` with its ID.
4. Give each route that riders should ride together a network number, 128 to 255, with `--index`. Never reuse or
   change a number: it's how apps find each other on that map. A route without one can be ridden solo and in a special.

The app downloads maps on Wi-Fi only, checks each one (the right ID, a maintainer's signature, a map it can draw:
maps with terrain wait for a later version), and shows them under **New maps**. They aren't in the regular calendar,
so every version keeps the same schedule. A map stays on the device when it's taken out of the file, since riders may
have rides and records on it.

Older apps check maps by their own rules: versions before 0.9.4 refuse a road of 12% or steeper (the limit is 20% from
0.9.4 on), so a map with a steeper leg only reaches riders on newer versions. Pair it with the file's `network.minimum`
if everyone should have it.

Run `bikar status check <file>` before uploading: it lists the specials as the calendar will ride them, and says
whether each signed part checks out and whether this build's keys trust it.

An example with everything in use, for a release that only the Mac has so far:

```json
{
  "format": "bikar-status",
  "version": 1,
  "updated": "2026-12-01",
  "welcome": {
    "id": "news-2026-12-tour",
    "title": "Bikar 1.1 for Mac",
    "body": "Bikar 1.1 is out on the Mac, with new routes and workouts.",
    "link": { "title": "What's new", "url": "https://www.bikar.app/" },
    "show": "once"
  },
  "latest": { "version": "1.0", "build": 1 },
  "minimum": "1.0",
  "devices": {
    "iphone": { "download": "" },
    "ipad": { "download": "" },
    "mac": {
      "download": "https://www.bikar.app/hubfs/bikar/downloads/Bikar-1.1-mac.dmg",
      "latest": { "version": "1.1", "build": 1 },
      "whatsNew": [
        "Voices from Kokoro, an open-source model that runs on your Mac. They're off until you turn them on.",
        "Workouts of your own, as JSON files",
        "The Tour of Velora: every country on the island in one ride"
      ]
    }
  }
}
```

## Uploading

The file goes to HubSpot's **File Manager**, like the DMG, not to the Design Manager where the site templates go.
From `website/hubspot`:

```sh
hs filemanager upload app/status.json bikar/app/status.json --account=<your-account>
```

- **Replacing the live copy.** The CLI uploads with `overwrite: true`, so a new upload replaces the file and the
  address stays the same.
- **The first upload.** HubSpot should create the folder `bikar/app` on the first upload. If it doesn't, create the
  folder in File Manager and run the command again.
- **Search engines.** The CLI marks the file "public, indexable". To keep it out of search results, as the DMG is, set
  it to "public, not indexable" in File Manager.

To replace the file by hand instead, open File Manager, open the file's menu and choose **Replace**, which keeps
the address.

### HubSpot's CDN delay

HubSpot serves File Manager files through Cloudflare. Measured:

- **A file.** It's served with `cache-control: s-maxage=2592000, max-age=1209600`: the CDN may keep a copy for 30 days,
  and a browser for 14.
- **A missing file.** A 404 is kept for 5 minutes.
- **The query string.** It's part of the CDN's address for a file: the plain address was a cache HIT while the same
  address with `?t=…` was a MISS.

The app uses that query string:

- **At launch,** it asks for `status.json?t=<number of the current quarter-hour>`, so a change reaches riders within
  about 15 minutes of the upload, whatever the CDN holds.
- **Check again,** on the update screen, uses the current second, so it goes straight to HubSpot.
- **Its own copy.** The app keeps no HTTP cache of its own. It saves only the last good file, for when it's offline.

A browser, or curl without a query string, can go on showing the old file. To see what the app will get:

```sh
curl -s "https://www.bikar.app/hubfs/bikar/app/status.json?t=$(date +%s)" | python3 -m json.tool
```

Check that `updated` is the new date.

## Testing

| Launch flag | What it does |
|---|---|
| `-bikar-status <path\|url>` | Read the status file from a local file or another address, instead of bikar.app. |
| `-bikar-status live` | Read bikar.app's file. Use it in a launch with other `-bikar-` flags, which otherwise skip the check. |
| `-bikar-status off` | Don't check. |
| `-bikar-status-reset` | Forget which welcomes and updates were shown, and the saved copy. |
| `-bikar-app-version <1.0>` / `-bikar-app-build <3>` | Pretend to be this version, to see the update messages. |
| `-status <file\|url\|off>` (Monitor) | Where the Monitor reads specials from, for its bots. Live by default. |
| `bikar events --status <file\|url\|live\|off>` | The calendar with a file's specials (starred). |

**Scripted launches.** A launch with any `-bikar-` flag (the UI tests, the screenshot tour, debugging runs) and a run
of the unit tests skip the check, unless `-bikar-status` says where to read the file. Otherwise, whatever is live on
bikar.app could get in the way of their screenshots and taps.

**The UI tests.** `BikarUITests/AppStatusUITests` launches the three states from local files: the welcome from the
real `status.json`, Update available, and update required. Each test checks the buttons and attaches a screenshot.
Set `TEST_RUNNER_BIKAR_SHOTS=<folder>` to have the PNGs written to a folder as well.

## Privacy

**What the request sends.** It's a plain HTTPS GET of a public file. It carries no cookies, no identifier, and no
settings, rides or device details. The `User-Agent` is just `Bikar`, rather than the system's default, which names
the app's build and the system's version. HubSpot and Cloudflare see what any web request shows: the IP
address it comes from.

**What stays on the device.** The ids of welcomes already shown, the last update offered, and the saved copy of the
file. They're kept in the app's own settings. Downloaded maps are kept in the app's own storage.

**Other downloads.** Maps listed in the file are downloaded in the background, on Wi-Fi only. A featured workout is
downloaded only when the rider taps **Add to My workouts**. Like the status check, these requests carry no cookies, no
identifier and nothing about the rider.
