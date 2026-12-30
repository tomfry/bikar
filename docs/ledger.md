# The ledger: what Bikar keeps for good

Bikar has no central server, but some things should outlast a ride: how many people have ridden each course, the
stars a map was given, who won which race, the fastest laps. The ledger keeps them. Riders' devices write records and
sign them; **archive servers** (Bikar Server, `bikar node`, `bikar-relay`), run by volunteers and one by the project, keep copies of everyone's and copy each other's;
and a server the maintainer trusts adds them up once a day and signs the totals, which every device can check.

It's part of the protocol from version 2.6. The network's half is in BikarNet
(`Archive/`, `Mesh/MeshNode+Archive*.swift`) and the game's in BikarCore (`Ledger/`). Bikar Server (its relay node, and
its Ledger pane) and `bikar node` are archive servers, tallying if their key is a tally key, and `bikar ledger` reads,
tallies, checks and publishes a ledger folder (below). The app uses it through
`Packages/BikarApp/Sources/BikarApp/Multiplayer/LedgerFeed.swift`,
`Packages/BikarApp/Sources/BikarApp/Multiplayer/CourseTallies.swift` and
`Packages/BikarApp/Sources/BikarApp/Storage/CourseCounts.swift`.

## The rules it keeps

- **Bikar works without any server.** Every record is kept on the device that wrote it, in its **outbox**, until a
  server takes it. A ride, a rating or a race result never waits for the network, and the rider's own counts ("you've
  ridden the London Loop 14 times") come from the device alone. Totals from everyone show only once a trusted server
  has published some; until then, nothing shows, and nothing is broken.
- **Nothing overloads a server.** A server decides how fast it takes records in and how fast it catches up. Phones
  offer what they hold and send only what the server asks for, after a random wait, and wait as long as a busy server
  says. A server back from a week offline pulls what it missed from other servers at its own pace, a slice at a time,
  and each server it pulls from answers only as fast as its own budget allows.
- **Phones never store other riders' records.** They write their own, and fetch the few signed totals they show.
- **Nobody can forge a record.** Each is signed by its writer. Servers copy them as they are, so any server, phone or
  person can check any record, and a server can't change one.
- **Old versions are untouched.** Everything new is in link messages older versions never receive (they're sent only
  to peers whose greeting says they understand them) and in item topics they already ignore.

## Records

A record is a signed item, exactly as the network signs gossip (`MeshNode.sign`, `Wire.seal(.item, …)`): its writer's
key, when they signed it (milliseconds since 1970), a topic and a body. Records travel and are stored as these bytes,
unchanged.

**Its slot.** Each record fills a slot: `SHA-256("bikar-slot" ‖ writer ‖ topic ‖ subject)`, the first 16 bytes. The
subject is worked out from the body (below), so a writer has one slot per course, per map, per race. **A newer record
replaces an older one in its slot** (by the signed time; the same time, the larger record id), so merging two copies of
the ledger is keeping the newest of each slot. Nobody has to agree on an order, and every copy that has seen the same
records holds the same ledger.

**Its version** is its signed time alone: that's what offers and the digest tree compare. Two records a writer signs
for one slot in the same millisecond are the same version to the network, and two servers holding one each never swap
them.

**Its id.** The first 8 bytes of the SHA-256 of the whole signed record, as gossip ids are (`GossipStore.id`).

| Topic | Record | Subject | Written by |
|---|---|---|---|
| 5 `result` | A rider's result in a race (`ResultMsg`) | the race id, 8 bytes big-endian | the rider's device, at the finish (also gossiped) |
| 6 `lap` | A rider's best lap on a course (`LapMsg` with `best: true`) | the course's name on the network (`LapMsg.map`: `city`, or `<route>@<map ID>`) | the rider's device, on a new best (also gossiped: the same signed bytes) |
| 8 `rating` | A rider's stars for a map version (`RatingMsg`, protocol 7.5) | the map's ID | the rider's device (also gossiped) |
| 9 `ridden` | A rider's completions of one course (`RiddenMsg`, below) | `<map>:<course>:<version>` | the rider's device, after any ride with a whole lap |
| 10 `tally` | Signed totals and the day's chain (`TallyMsg`, below) | the tally's subject (`course:…`) | a tally server |

Subjects other than a result's are UTF-8. Results, laps and ratings travel as gossip, and the ledger
keeps them too. An archive server that hears one of these items as gossip keeps it too, so results from races it
watched go in even from riders whose devices are older. Rides and tallies never travel as gossip: their topic rule
allows no body (`GameTopic.rule`), so one sent that way is dropped unread.

What the ledger refuses (`LedgerRules`), besides anything that doesn't decode or isn't plausible: a bot's result
(`bot: true`; it counts for nothing in any tally), a result of race 0 (a free ride), a lap that isn't marked `best`
(every lap is gossiped, and a slower one kept from the gossip would put the best out of its slot) or is under 30 s, a
rating that breaks the rules every phone applies and that don't depend on when it was signed (a qualifying ride, the
key's proof of work; a tally checks its age as of its day), a `ridden` record that doesn't add up or lacks its key's proof of work
(below), and a tally record of a kind this version doesn't know or missing a figure. A body is at most 1 KB.

**On the device.** A result, a best lap and a rating are recorded and the very record is gossiped (`PeerNode.publish`):
one signature for both. A result goes out with `MeshNode.publish(signed:)`, which keeps it in the node's 20-minute
store as any durable item it sends, so it fills others' gaps and the node never asks for its own result again. A
result the ledger doesn't keep (a bot's, a free ride's) is only gossiped. A rider's place can change after
they finish (in a points race or a crit, a rider still out there can pass them on points; in any race a crossing can
arrive late), so their result is recorded and gossiped again when it does, for as long as they stay: the newer record takes
the slot, and phones go by the latest signed, not the last to arrive. Nothing is recorded for a ride on the demo bike, or for
the road to the first lap line of a ride that began part way round. Versions up to 0.9.8 could
record such a part lap: a best lap faster on average than a ride's proof may be (`RideProof.maxSpeed`) isn't counted as the
rider's best, so their next real one replaces it.

### `ridden` (topic 9)

```json
{ "map": "london", "course": "city", "version": "<the course's physics hash, 16 hex>", "rides": 14, "laps": 37, "metres": 448200,
  "days": [20407, 20405, 20401], "pow": 81234,
  "proof": { "at": 1800000000, "distance": 12110.4, "duration": 1503.2, "laps": 1, "samples": "<64 hex>" } }
```

- **Maps and courses.** A map is a world: Bikar's own packs (`velora`, `london`, `richmond`) or a map file, named by its
  ID (64 hex). A course is a route on a map (`lakeside`, `city`, `inferno-run`). `version` is the course's physics hash
  (`MapLap`), so a course whose riding changes starts counting again.
- A **completion** is a whole lap of a course: lap line to lap line.
- `rides` counts the rider's rides on the course with at least one whole lap, `laps` the whole laps, `metres` the
  distance ridden on it; running totals since the rider started counting.
- `days`: the last 14 days (days since 1970, UTC) on which the rider completed a lap, newest first, each once, so a
  server that missed a record can still put each ride on its day.
- `proof`: the latest such ride's `RideProof` (protocol 7.5): plausible, or the record is refused.
- `pow`: the proof-of-work nonce of the key that signs it (its card's), as a rating carries: it must give 20 zero
  bits with that key (fixed at 20, as ratings' is), so a crowd of throwaway keys claiming rides costs what their cards
  would. `PeerNode.record` fills it in; a record without it is refused.
- Written after every ride with a whole lap, solo or with others; it replaces the last one. Bots don't write them.
- It must add up, or it's refused: a map (a pack's name or a map file's ID), a course id and a 16-hex version; `rides`
  1 or more, `laps` at least `rides`, no more `days` than `rides`; the days newest first, each once, at most 14, the first
  within a day of the proof's (a ride that ended at midnight); a proof of at least one whole lap and no more than `laps`.
- On the device it comes from the rider's `CourseLog` (per course version: rides, laps, metres, the days, the latest
  proof), which syncs through iCloud with the rest of their progress. Merging two copies takes the larger totals and the
  union of the days (each day at least a ride), so it's the same in any order.

### `tally` (topic 10)

Written by a **tally server**: a server whose key is a maintainer's (`ModerationBook.maintainerKeys`) or in the map
gallery's `tallies` (docs/map-gallery.md), which the maintainer signs. A device takes no notice of a tally record
signed by any other key (`TallyTrust`). Each is a JSON object with sorted keys, its `subject` and `issued` (the moment it
counts up to, seconds since 1970: the end of its day) and its figures. Riders are counted as ratings count them
(`RatingWeight`): a sum of weights to two decimal places, so a crowd of throwaway keys counts for little; a key the
server's witness saw as a bot isn't counted at all. Subjects:

- `course:<map>:<course>:<version>`: everyone's totals for one version of a course: `riders` (weighted) and `keys` (how
  many keys that was); `rides` (each rider's claim capped at 20, as ratings cap rides), `laps` and `metres` (each
  rider's scaled down with their rides when those were capped, so one rider's claim can't outweigh twenty rides);
  `riders30` (weighted, with a lap here in the 30 days up to the day); `days`, `[day, riders]` (weighted) for each of the
  14 days up to the day that had any, newest first, from the records' `days`.
- `map:<map>`: a map's totals over its courses, every version: `courses` (with a ride counted), `riders` and `riders30`
  (each rider once, however many courses), `keys`, `rides`, `laps`, `metres`; and for a map file, `ratings`
  (`RatingTally`'s `mean`, `score`, `count`, `weight`, `stars`, `rides`; its author's own rating left out, as
  `bikar gallery ratings` leaves it out).
- `rider:<first 16 hex of the key>`: one rider's `races`, `wins` and `podiums` (from results; below).
- `day:<yyyy-mm-dd>`: the day's link in the chain: `prev` (the id, 16 hex, of the server's previous day record; none for
  its first), `root` (the Merkle root of every record counted, each as its slot and version, 24 bytes, in slot order),
  `records` (how many), `totals` (the Merkle root of that day's course, map and rider records' bodies, in subject order)
  and `tallies` (how many). Changing any past day breaks every day after it. The day names the bodies rather than the
  signed records' ids because two servers counting the same records write the same bodies but sign them differently,
  and the records rather than their ids because the network itself tells records apart by slot and version. (There
  are thousands of tally records a day: their ids wouldn't fit one record.)
- `attest:<yyyy-mm-dd>:<the first 16 hex of the key whose day it checks>`: another server's check. It counted the day
  from its own copy and got the same `root`, `records` and `totals` (`agrees: true`), or didn't (`agrees: false`); either
  way it says what it got, and `of` names the day record it checked by id. Any server may write one; a device shows a
  day as checked when a trusted key's day record has an agreeing attestation from another trusted key (`TallyBook`).

The **Merkle root** (`LedgerMerkle`) is SHA-256 over a binary tree of the items in order: each leaf `SHA-256(0x00 ‖
item)`, each node `SHA-256(0x01 ‖ left ‖ right)`, a lone last node carried up as it is; an empty list's root is
`SHA-256` of nothing.

**What a day counts** (`LedgerTally`): every record signed before the end of the day (00:00 UTC), the newest of each
slot, tally records aside. A slot whose newest record came after midnight (the rider rode again before the tally ran)
drops out of that day and is counted the next; the tally runs at 00:15, so few do. Two servers holding the same records
and the same witness write byte-for-byte the same bodies.

**Wins.** A race's results are its finishers' own records: each says the rider's time, points, and the place their
phone gave them from everyone's signed crossings. The tally can't see the crossings, so it orders the results by the
race's own rules and believes a result only where it agrees with the others:

- A race is its id, which covers its category, so each category's race is its own. Its mode is the one most of its
  results name (ties: the first by name); results naming another, and rides that aren't races, count for nothing.
- Only people count: bots' results aren't kept, and a key the witness saw as a bot is left out.
- Finishers are ordered as `RaceScoring` orders them: on points first in a race that scores them, then by time, then by
  key. Each has finished a race.
- The first three are on the podium and the first wins, but only if their result is **consistent**: it gives a place,
  and no other contradicts it. Two results contradict each other when one claims a place no worse than the other's yet
  is behind it in the race's order by more than a second (or on fewer points). A contradicted result keeps its place in
  the order but counts for nothing: a made-up win, or a phone that missed crossings, credits nobody with that place
  rather than the wrong rider. (Honest phones agree once each has sent its settled result: "On the device", above.)

A rider's `rider:` record then says how many races they finished, won and were on the podium in.

Each tally record is small (well under 1 KB), so there are many: one per course, map and rider with results. A device
fetches only the ones for what it's showing, by slot (`TallyTrust.slots`: it knows the tally keys and the subjects), and
keeps what it was given (`TallyBook`).

## Who does what

**A device** (the app, a bot's node: anything with `archives` off):

- Keeps its own records in its outbox (`<Application Support>/Ledger/<network>/`): the newest of each slot. Bounded:
  results beyond the newest 2,000 drop out of the outbox (they're still in the ride's history).
- When it links to an archive server (a peer whose greeting has flag 32), waits a random 10–90 s, then offers it up to
  40 of the records it hasn't had taken by two servers yet (an **offer**: their slots and versions). Writing a record
  while linked offers it after a random wait too, so thousands finishing a race don't all offer at once.
- Sends the records the server asks for (a **want**), at most 5 packets a second, and marks each as taken by that server
  when the server's **ack** names it. A server that holds a newer version of a slot than the device offered offers that
  back, and the device counts its own as taken by that server. A record taken by two servers (or by one whose ack is a
  week old) isn't offered again until a newer one replaces it in its slot. One offered and not taken is offered again
  two minutes later.
- A server that answers **busy** isn't offered anything for as long as it says, times a random 1 to 1.5.
- Fetches tally records by slot from linked archive servers (**get**, in batches of up to 16 slots, a few packets a
  second, asking the next server when one doesn't answer in 10 s, three times at most), and keeps the ones it was given
  for next time. A record it already holds is handed back at once.

**An archive server** (Bikar Server's relay node, `bikar node`; `archives` on):

- Keeps every valid record it's offered or hears, the newest of each slot, on disk (an append-only log, rewritten
  without old versions when it's twice the size of what's live), and in memory.
- Takes records in only as fast as its **intake budget**: by default 200 records a second, 20 from any one link, and
  at most 64 offers waiting (one per link: a later offer joins it). Over it, an offer gets **busy** with how long to
  wait, worked out from the queue. What it already holds at the version offered is acked at once.
- Acks only devices' records (a peer whose greeting lacks flag 32): servers find out what each other holds by comparing.
- Tells other archive servers what's new every 5 s (an offer of the new slots, up to 25 packets), and they ask for what
  they lack.
- Every 60 s compares its ledger with one other archive server, by the **digest tree** (below), and pulls what it
  lacks. A server that has been offline, or is new, does the same until it has caught up: at most 4 requests out at
  once, at most 20 a second, from up to 3 servers at a time, each a different part of the tree. The slots it wants are
  asked for in gets of up to 16. Catching up is charged only to its overall intake (it chose the pace), not to any
  one link's.
- Answers others' requests (digests, entries, gets) only as fast as its **serve budget**: by default 100 packets a
  second, 20 for any one link. Over it: **busy**. A get that runs over the budget part way is answered as far as it
  goes, then busy for the rest.
- Validates every record before keeping it: the signature, the topic's subject and shape (the app's rules, below),
  not dated more than 10 minutes ahead, and the writer's allowance (5,000 records each; 2,000,000 for a tally key,
  which writes one per course, map and rider: `ArchivePolicy.exempt`, asked only once a writer reaches 5,000, from the
  keys the server's copy of the gallery names, `TallyKeys`).
- A tally server also adds up the ledger once a day, at 00:15 UTC, for the day before, and writes the tally records
  (`LedgerServer`, running `TallyDuty`). Its day record's `prev` is its latest earlier day record in the ledger, so
  nothing is kept on the side. When another tally key's day record arrives (within a week), it checks that day against
  what it counted at the time (kept in `tally-counts.json` beside the log) and writes an `attest:`. A server just
  started, or back from time away, waits 10 minutes to catch up from the others before it adds anything up. A server
  whose key isn't a tally key keeps and copies everything and signs nothing.

## The digest tree

Slots are spread evenly, so the ledger is split by the slot's first 12 bits into 4,096 leaves, grouped in two levels of
16 above them. A digest of a part of the tree is how many records it holds and the sum (wrapping, 64-bit) of the first
8 bytes of `SHA-256(slot ‖ version)` of each, so two servers holding the same records in it give the same digest, in any
order.

1. One server asks another for the 16 digests under a node of the tree (the root first).
2. For each that differs, it asks for the 16 below it, down to the leaves.
3. For a leaf that differs, it asks for the leaf's **entries**: (slot, version) pairs, 40 a packet, in slot order,
   from a cursor (inclusive: the first entry may be the cursor's own slot; the next page starts from the slot after
   the last one given).
4. It asks (**get**) for the slots where the other's version is newer, and offers the ones where its own is.

Two servers that agree exchange one packet each way. A server missing everything walks the whole tree, a leaf at a
time, at the pace it sets.

## Link messages (protocol 2.6)

New link kinds, sent only to peers whose greeting says they understand them: flag 32 (`archives`: an archive server,
which keeps the ledger) or flag 64 (`ledgerClient`: a device that keeps an outbox and sends its records). Older versions
set neither, so they never see one. All numbers are big-endian; slots 16 bytes, versions u64 milliseconds (the signed
time, nothing else), ids 8 bytes.

| Kind | Name | Payload |
|---|---|---|
| 19 | offer | u8 n, n × (slot, version) |
| 20 | want | u8 n, n × slot (the records the sender wants: an answer to an offer, or to entries) |
| 21 | records | u8 n, n × (u16 length, signed record) |
| 22 | ack | u8 n, n × id (records kept, or already held at this version or newer) |
| 23 | digests | u8 0 ask / 1 answer, u8 level (0–2), u16 node; an answer adds 16 × (u32 count, u64 sum) |
| 24 | entries | u8 0 ask / 1 answer, u16 leaf, slot cursor (16 zero bytes from the start); an answer adds u8 more, u8 n, n × (slot, version) |
| 25 | busy | u8 the kind it answers, u16 seconds to wait |

`get` is a want sent unasked. Every packet stays under 1,200 bytes; a record bigger than 1,100 bytes is refused.

## The app's rules (BikarCore)

In `Packages/BikarCore/Sources/BikarCore/Ledger/`, so BikarNet keeps no knowledge of cycling:

- `LedgerRules` is the `ArchivePolicy` Bikar gives the network (`LedgerRules.policy()`): the topics, each record's
  subject, the checks above, 5,000 slots a writer and the outbox's 2,000 results. `LedgerRecord` opens a record as a
  server would.
- `RiddenMsg` is the `ridden` record; `CourseLog` keeps the rider's own completions on the device and writes it
  (`apply(ride:)` returns the entry and the record, nil for a ride without a whole lap).
- `TallySubject` and `TallyMsg` read and write tally records; `TallyTrust` says whose to believe (the maintainers' keys
  and the gallery's `tallies`) and which slots to fetch; `TallyBook` keeps what a device fetched.
- `LedgerTally` adds a ledger up for a day: pure, from the signed records and a `RatingWitness`. `TallyDuty` says
  what a tally server signs and when (the day's totals and day record, attestations of others' days); `LedgerServer`
  runs it on a live archive server, with a `LedgerSurvey` of what the ledger holds for its screens.
- `LedgerSurvey` reads a ledger's records: counts by topic and writer, the tally keys' latest totals, every day chain
  and attestation. `RiddenSummary` is `ridden.json`, the totals for bikar.app. `TallyKeys` holds the trusted keys a
  server's policy exempts, kept current from the gallery (`GalleryFeed`).
- `PeerNode` carries it: `Config.archive`, `.archives`, `.archiveDirectory`; `record(_:)` for a ride or a tally,
  `publish` for results, best laps and ratings (which record them too), `keep(raw:)` for a record it signed earlier (a
  rating given offline, kept unchanged), `fetch(slots:)`, `archivedEntries` (the slots and versions the outbox holds),
  `archiveStatus` (also `NetSnapshot.archive`); and
  `NetEvent.archived` (a record fetched, or on a server, kept) and `.delivered` (a server took the device's records).

## Servers and `bikar ledger`

**Bikar Server** keeps the ledger on its relay node (Settings: **Keep the ledger**, beside the relay's; on by default),
in its container's `Application Support/Ledger/<network>/`. **`bikar node`** keeps it in `~/.bikar/ledger/<network>/`
(`--no-ledger` turns it off). One server to a folder: each holds a lock on `server.lock` there while it runs, which macOS
lets go of if it crashes. A second Bikar Server on the same network keeps its relay off, says why, and tries again every
15 seconds; a second `bikar node` stops and says so (`BIKAR_HOME` gives it a folder and an identity of its own). Neither
ever writes over an identity file it can't read: a damaged one is moved aside as `….unreadable-<date>`, and it says so. Both read bikar.app's gallery every hour for the tally keys, and weigh riders with the
witness they keep for ratings. Bikar Server's **Ledger** pane shows the records kept, the archive servers linked,
catching up, intake and busy figures, disk use, the last tally and who checked it, and the latest totals per course,
map by map.

`bikar ledger` works on a ledger folder (`--folder`, `~/.bikar/ledger` by default; `--network test` for the test
network's; Bikar Server's is in its container). It reads the log without changing it, so a node can be running.

| Command | What it does |
|---|---|
| `status` | Records by topic, writers, bytes live and on disk, the latest day record and who checked it. |
| `tally --day yyyy-mm-dd [--sign]` | Adds a day up and prints its totals, map by map. With `--sign` and this machine's key a tally key, signs the totals, the day record and any attestations into the folder, as a server would (not while a node has the folder: it tallies by itself). |
| `verify` | Each writer's day chain (each day names the one before), each tally key's days counted again from this copy (a day can be recounted exactly only until riders ride again), and the attestations. Exits 1 on a broken chain or a forged record. |
| `publish --out ridden.json` | The tally keys' latest totals as `RiddenSummary`: per map and course, riders, rides, laps, metres and riders in the last 30 days, the day and whether it's attested. It prints the `hs filemanager upload` command; it uploads nothing. |
| `key` | This machine's public key, for the gallery's `tallies` (`bikar gallery tallies --add <key>`, signed with the maintainer's key). |
| `seed --network test` | Test riders who record a ride and a best lap as the app does and offer them to the servers they find, for trying servers out. |

`--gallery live|none|<file>` says whose tallies to believe (live by default); `--witness <file>` how much each rider
counts (`bikar node`'s, in `~/.bikar/ratings`, by default). On the test network only, `--trust <hex,…>` (and Bikar
Server's `-ledger-trust`) trusts more tally keys, and `bikar node --tally-clock-ahead <hours> --tally-settle <s>`
(Bikar Server's `-ledger-clock-ahead`, `-ledger-settle`) lets a day be added up now.

Two tally servers' attestations agree only if they counted the same records with the same witness. Each server's
witness is what it has seen itself, so the riders' weights, and with them the totals, can differ between two servers
even when the records are the same: `verify` and the attestation say which (`root` and `records` the same, `totals`
not).

## Privacy

What leaves the device, and only when it rides with others (the network never runs in the background): the rider's
`ridden` records (per course: totals, the days of the last 14 rides, the latest ride's proof), as well as the results,
laps and ratings it already sends. They're signed with the rider's network key, like everything else they send. The
totals published are per course, map and rider key. **Settings › Privacy › Count my rides** (on by default) stops
`ridden` records being written; the rider's own counts still work. There's no way yet to
ask servers to forget a rider's records.

## How it grows

Steps 1 and 2 are built; step 3 is the design for when it's needed.

1. **Step 1 (10,000 riders):** the outbox and `ridden` records, devices offering records to servers and servers
   acknowledging them, Bikar Server and `bikar node` keeping the ledger on disk, the daily tally, devices fetching and
   showing tally records, `bikar ledger` (status, tally, verify, publish: the totals as `ridden.json` on bikar.app).
2. **Step 2 (100,000 riders):** servers copying each other (new slots every 5 s, the digest tree every 60 s, catch-up
   at the puller's pace), the day chain, attestations, and optional OpenTimestamps stamps of each day's root.
3. **Step 3 (a million riders and more):** each server keeping a share of the slots (rendezvous hashing, five copies of
   each), and ratings moved off flooding onto the ledger alone.

## Sizes

A record is 200–600 bytes signed. With 1,000,000 riders each riding five courses and racing now and then: about 10
million records, 3–4 GB on a server that keeps them all, and about 500,000 new ones a day (6 a second, peaks of about
50): around 400 MB a day in for each server, however many servers there are. A phone sends one record per ride, and
fetches a few KB of totals.
