# The map gallery

Riders make maps (AGENTS.md), and the **Map gallery** is where good ones are found. It is a list on bikar.app that a
maintainer signs: `gallery.json`, in the same spirit as the status file (docs/status-file.md). There's no server of
Bikar's own:

- **The list** is a file on bikar.app, signed with the maintainer key, which acts as a light-touch referee.
- **The maps** are files at any https address. Each is checked by its ID, so the host doesn't matter.
- **The ratings** come from riders who finished a ride on the map, and travel between phones (docs/protocol.md
  section 7.5).

| | |
|---|---|
| Live address | `https://www.bikar.app/hubfs/bikar/app/gallery.json` (File Manager, folder `bikar/app`) |
| Source | `hubspot/app/gallery.json` in bikar.app's own repository (private; maintainers check it out at `website/`, so the paths below start there); previews in `website/hubspot/gallery/` as `<first 12 of the ID>.preview` (File Manager `bikar/gallery/`); maps in File Manager `bikar/downloads/` |
| Shared code | `Packages/BikarCore/Sources/BikarCore/Maps/MapGallery.swift` (the format, signing, reading, browsing), `MapSubmission.swift` (Submit to gallery) |
| App | `Packages/BikarApp/Sources/BikarApp/Services/GalleryService.swift` (reading, pictures, downloads, sending), `Packages/BikarApp/Sources/BikarUI/Home/MapGallery.swift` (the gallery, a map's page, an author's page), `Packages/BikarApp/Sources/BikarUI/Home/MapSubmit.swift` (Submit to gallery) |
| Tools | `bikar gallery review\|add\|remove\|curator\|countersign\|tallies\|publish\|check\|site\|ratings` (`Tools/bikar/GalleryCommands.swift`; `ratings` is `RatingsCommands.swift`) |
| Submission function | `hubspot/gallery-submit` in bikar.app's repository (with its own README and tests) |
| Tests | `Packages/BikarCore/Tests/BikarCoreTests/MapGalleryTests.swift`, `BikarTests/GalleryServiceTests.swift`, `BikarUITests/MapGalleryUITests.swift`; the submission function's own tests live beside it |

## The rules

- **To be listed,** a map needs at least one route of 5 km or more. Short circuits (a 2 km crit) are fine as extra
  routes. It must also pass `bikar map check` and the content rules (AGENTS.md, "Rules for content"), and be looked at
  and ridden by a maintainer or a curator.
- **To rate it,** a rider must have ridden 5 km on that map, including at least one full lap (docs/protocol.md
  section 7.5).
- **Checked or community:**
  - **Checked** maps are signed by a maintainer. The app shows **Checked by Bikar** and adds them with no warning.
  - **Community** maps are countersigned by a curator, a person the maintainer vouches for. The app shows
    **Reviewed by** the curator, and still gives the usual warning before adding one, because no maintainer has
    signed it.
- **Hidden maps** never show: neither those the maintainers' signed hide list names, nor those a rider hid.
- **One entry per map.** A new version replaces the old one, keeping the old one's rating as `previous`. The new version
  starts with no ratings, and its page says "The previous version was rated 4.3". Riders who have the old version
  keep it, and a card shows when a newer version is out.

## The file

```json
{
  "format": "bikar-gallery",
  "version": 1,
  "serial": 1,
  "issued": 1794614400,
  "updated": "2026-11-14",
  "maintainer": "<the signing key, hex>",
  "signature": "<hex>",
  "curators": [
    { "key": "<a curator's key>", "name": "Ash", "since": 1794614400, "maintainer": "<hex>", "signature": "<hex>" }
  ],
  "tallies": ["<a key allowed to sign the ratings>"],
  "maps": [
    {
      "id": "ed40752b0840ff8c07eb33ccd79280d3b61ef08d54af4de159d2847712ec2c4b",
      "slug": "inferno-run",
      "name": "Inferno Run",
      "version": 4,
      "author": { "name": "Bikar Maps", "key": "9833…" },
      "status": "checked",
      "license": "CC-BY-4.0",
      "added": 1794614400,
      "tags": ["climbing", "crit", "fantasy"],
      "bytes": 880780,
      "urls": ["https://www.bikar.app/hubfs/bikar/downloads/inferno-run-4.bikarwad"],
      "preview": { "url": "https://www.bikar.app/hubfs/bikar/gallery/ed40752b0840.preview", "sha256": "…" },
      "blurb": "…",
      "routes": [
        { "id": "inferno-run", "name": "Inferno Run", "length": 8100, "climb": 168, "profile": [12.5, 13.1, …],
          "segments": [ { "kind": "kom", "name": "Molten Stair", "start": 2400, "end": 3300 } ] }
      ],
      "previous": { "id": "…", "version": 3, "mean": 4.3, "count": 21 }
    }
  ],
  "ratings": {
    "issued": 1794614400,
    "maps": { "<map ID>": { "mean": 4.31, "score": 4.05, "count": 21, "weight": 15.2, "stars": [0, 1, 2, 8, 10], "rides": 140 } },
    "by": "<the tallying key>",
    "signature": "<hex>"
  }
}
```

| Field | What it is |
|---|---|
| `format`, `version` | `"bikar-gallery"`, `1`. Anything else, and the app ignores the file. Add fields instead of raising the version: apps skip fields they don't know (and the signature still covers them). |
| `serial` | Goes up with every `publish`. An app keeps the highest it has seen, so an old file can't be put back. |
| `issued`, `updated` | When it was published (seconds since 1970), and the date for people. |
| `maintainer`, `signature` | The key that signed the index, and its Ed25519 signature (see below). |
| `curators` | People the maintainer vouches for, each with a certificate the maintainer signed on its own (`bikar gallery curator`). |
| `tallies` | Keys besides the maintainers' that may sign `ratings` (a volunteer node's). |
| `maps[].id` | The map's ID (`bikar map hash`). The app refuses a download that isn't this map. |
| `maps[].slug` | map.json's own `id`: the same for every version, so a new version replaces the old. |
| `maps[].author` | The name, and the key for a map its author signed. Author pages group by the key, or by the name for maps with none. |
| `maps[].status`, `reviewer` | `checked` or `community`, and the curator's key for a community map. |
| `maps[].tags` | `climbing`, `flat`, `crit`, `real-place`, `fantasy` (below). |
| `maps[].bytes`, `urls` | The file's size, and where to download it, tried in order. Any https host works: the files are content-addressed. |
| `maps[].preview` | The card's picture and its SHA-256: the app shows only that picture (a PNG, 2 MB at most). |
| `maps[].routes` | Each route's lap and climb (metres), its profile (64 heights along the lap) and its KOMs and sprints. |
| `maps[].previous` | The version this one replaced, and how it was rated. |
| `ratings` | The ratings summary, signed on its own (below). |

### Signatures

Each signature is over a prefix and the RFC 8785 canonical JSON (`JSONValue.canonicalData`) of what it covers:

- **The index:** `bikar-gallery-v1:` followed by the canonical file without `signature` and `ratings`, signed by a
  maintainer key (`ModerationBook.maintainerKeys`). Whoever controls the HubSpot account can't change a map's address,
  its picture, its status or the serial without breaking it. The app ignores an index whose signature doesn't check
  out.
- **A curator's certificate:** `bikar-gallery-curator|<key>|<name>|<since>`, signed by the maintainer, so it can be
  checked away from the index (`bikar gallery add` does).
- **The ratings:** `bikar-gallery-ratings-v1:` followed by the canonical `ratings` without `signature`, signed by a
  maintainer or a key in `tallies`. A volunteer node can refresh the ratings without the maintainer key, and the index's
  own signature isn't touched.

Because each signature covers canonical JSON, the file's layout doesn't matter: `bikar gallery` writes it laid out for
people.

### Tags

`bikar gallery add` works tags out from the map, and `--tags` overrides them:

| Tag | When |
|---|---|
| `climbing` | A route of 5 km or more climbs at least 12 m a kilometre |
| `flat` | Every route climbs under 5 m a kilometre |
| `crit` | A route is under 5 km |
| `real-place` | The map has a place on the globe (`world.geo`) or OpenStreetMap's licence |
| `fantasy` | Not a real place, in a made-up country: Mars or the grid, or glowing water |

## Submitting a map

1. **From the app.** Under Your maps, **Submit to gallery** on the map's card says what the gallery asks and checks the
   map against the rules: it checks out, a route of 5 km or more, and at most 4 MB. It then sends the `.bikarwad` and a
   short note (500 characters) to the submission function on bikar.app. The function checks the file is the map it says,
   limits how often (5 a day from one place, 200 a day in all), and keeps it privately in File Manager's
   `/bikar/submissions/`. The rider gets a ticket. The map's author name, the note and the app's version go with it; nothing else about the rider does: no rider ID, no settings, no
   rides, and the function never keeps the address the request came from. The app reads the function's address from the
   status file's `helpers.gallery`, which must be under `https://www.bikar.app/hs/serverless/`.
2. **By email.** Send the file to support@bikar.app. The app offers this for a map over 4 MB, when the function can't
   be reached, and when today's limits are reached. It writes the email with the file attached.
3. **By pull request.** Add the map's folder and `.bikarwad` under `community/maps/` in tomfry/bikar-content (`Content/` in
   Bikar's repository). Run `bikar map check` on it first: that repository has no checks of its own, and Bikar's tests
   check the map once Bikar takes the change in.

## Reviewing and listing (maintainers and curators)

```sh
hs filemanager fetch bikar/submissions ~/.bikar/gallery-queue --account <your-account>   # emailed and PR'd maps go here too
bikar gallery review                         # each map: its note, bikar map check, the content rules, the 5 km rule
```

Then, for a map to list:

1. **Look at it and ride it.** Software can't judge pictures, or spot a copy of someone else's work. Look at the
   preview, the textures (in Bikar Models), the names, the cast's lines, the licence and the credits.
2. **Sign it,** in one of two ways:
   - as a maintainer: `bikar map sign <map> --key ~/.bikar/maintainer.key --countersign` makes it **checked**;
   - as a curator: `bikar gallery countersign <map> --key <curator key>` makes it **community**.
3. **Add it:** `bikar gallery add <map> [--url <https://…>]… [--tags …]`.
   - It writes the entry: routes, profile, KOMs and sprints, tags, size, and the preview's hash.
   - It copies the preview to `website/hubspot/gallery/<first 12 of the ID>.preview`: a PNG, named so because the file
     host re-encodes images as it serves them (new bytes on every request, which would never match the entry's SHA-256)
     and serves other files byte for byte.
   - It replaces an older version of the same map, keeping its rating as `previous`.
   - `--url` defaults to `https://www.bikar.app/hubfs/bikar/downloads/<slug>-<version>.bikarwad`.
   - It refuses a map that isn't signed by a maintainer or a curator this gallery vouches for, one under 5 km, one that
     doesn't check out, and one the hide list names.
4. **Upload** the `.bikarwad` (with its signatures) to the URL, and the preview to `bikar/gallery/` under the same
   name: `hs filemanager upload gallery/<id>.preview bikar/gallery/<id>.preview --account <your-account>`, from
   `website/hubspot`.
5. **Publish:** `bikar gallery publish` puts the serial up by one, dates the file, and signs it with the maintainer key.
   It refuses a community map whose curator this key doesn't vouch for.
6. **Check, then upload the index:**
   - `bikar gallery check --download` fetches every map and preview and checks each is the one named;
   - `hs filemanager upload app/gallery.json bikar/app/gallery.json --account <your-account>`, from `website/hubspot`.

Curators:

- `bikar gallery curator <their public key> --name <name>` adds a curator, signed with the maintainer key.
- `--remove` takes one out.
- A curator makes their key with `bikar map keygen --out ~/.bikar/curator.key`.

Other commands: `bikar gallery remove <map ID>` takes a map out, and `bikar gallery tallies --add <key>` lets a
volunteer node sign the ratings.

**Taking a map down.** `bikar gallery remove` and publish. For a map that must also go from every phone that has it,
add it to the maintainers' hide list (`bikar hide --map <ID>`, docs/status-file.md). The gallery never shows a map
that list names.

## Ratings

After a ride that meets the minimum, the app offers 1 to 5 stars. Ratings travel over the network, and every phone
adds up what it has seen. `bikar gallery ratings` (or a volunteer node) adds them up too, and writes the signed
`ratings` part, so a new phone sees ratings at once. docs/protocol.md section 7.5 has the full rules: the ride proof,
the gossip topic, the weights, the Bayesian score, and what `mean`, `score`, `count`, `weight`, `stars` and `rides`
mean. The gallery uses them like this:

- it sorts by `score`, so an unrated map counts as 3 stars, where a rated map's score starts;
- **most ridden** sorts by `rides`;
- the cards and pages show `mean` and `count`, merged with the ratings the phone holds that were signed after `issued`
  (`MapRatings.summary(for:)`).

## In the app

**Map gallery** is near the top of the map screen (Choose your map). Opening it shows the saved copy at once, and
reads bikar.app's again if it's been 15 minutes; pulling down reads it now. The app never needs the file: offline,
or with a bad signature, it shows the saved copy, or says it can't reach the gallery.

- **Browse:**
  - by tag (Climbing, Flat, Crit, Real place, Fantasy);
  - sort by Top rated, Newest or Most ridden;
  - search names, authors, blurbs, routes and tags, ignoring case and accents.
- **Cards** show the picture (or the profile until it comes), name, author, **Checked by Bikar** or **Reviewed by**,
  stars, the main route's lap and climb, its profile and tags. A tick marks a map the rider has, and an arrow a new
  version of one they have.
- **A map's page** shows every route with its profile, KOMs and sprints, the size and licence, and the previous
  version's rating. **Get it** downloads the map from the first of its addresses that works, through the same checked
  path as a race's map (https only, 64 MB and two minutes at most, refused unless it's this map's ID). Then the rider
  sees Bikar's check or the warning, who reviewed it, who made it, its size and where it came from, and says yes before
  it's added. Once it's added:
  - **Ride it** chooses it;
  - **Race friends on it** opens the private race page on it. The race's link offers the gallery's address as the
    map's download.
- **An author's page** lists every map by that author: by their key if they sign their maps, or by name if they don't.
- **Report and hide** are on a map's page, as on the map screen.

The gallery's pictures and saved copy are kept in Application Support/Gallery. Its requests carry nothing about the
rider: no cookies, no identifier, and the user agent is just `Bikar`.

### Testing

| Launch flag | What it does |
|---|---|
| `-bikar-gallery <file\|url\|live\|off>` | Where the gallery is read from. Launches with any `-bikar-` flag, and the tests, read nothing unless told. |
| `-bikar-gallery-key <hex>` | Debug builds only: also trust this key, so a test can sign its own gallery. |
| `-bikar-gallery-reset` | Forget the saved copy and the pictures. |
| `-bikar-test-map-download <file>` | Debug builds only: every map download comes from this file (shared with private races). |
| `-bikar-test-submit <queued\|already\|busy\|big>` | Debug builds only: Submit to gallery answers without the network. |

A gallery read from a file finds its pictures beside it, or in `../gallery/`, which is where `bikar gallery add` leaves
them.

## bikar.app/maps

`bikar gallery site` writes the page's cards from a signed `gallery.json`, as an HTML partial in the markup and
classes of `templates/maps.html` and `css/maps.css`. By default it writes
`website/hubspot/bikar-site/templates/partials/gallery-maps.html`. Include it in the page in place of the
hand-written cards:

```
{% include "./partials/gallery-maps.html" %}
```

Each card has the picture, name, author, Checked by Bikar or Reviewed by, licence, version, lap, climbing, the other
routes, the rating, the blurb, tags and KOMs, and the download with its size. Run it after each publish, and upload the
site as usual.

## Hosting

The files are content-addressed, so any host will do. bikar.app (HubSpot File Manager) hosts them. For a
mirror (GitHub Releases, say), add its address as a second `--url`: the app tries each in turn. It has to be public: the
app downloads without signing in.
