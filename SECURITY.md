# Security

Bikar connects riders to each other directly over a peer-to-peer network, so a bug in the app can affect other
riders, not just you. Thank you for reporting one privately first.

## Reporting a vulnerability

Report it through GitHub's private vulnerability reporting: the **Security** tab of this repository, then
**Report a vulnerability**. If you can't use that, email support@bikar.app with "Security" in the subject. Please don't open a public issue, pull request or discussion about it until it's fixed.

Include what you can:

- what's affected (the app, the `bikar` command-line tool, the Mac monitor, the network protocol, the Strava
  or TrainingPeaks sign-in helper, the map gallery's submission function, or the status file) and which version or commit;
- how to reproduce it, ideally with the smallest input that shows it;
- what an attacker could do with it, and what they need first (a link to the victim, a place on the network, a file
  the victim opens).

This is a volunteer project. A maintainer will reply to say it has been received, work with you on a fix, and credit
you in the release notes if you'd like. Please give us a reasonable time to ship a fix before you publish anything.

## What's in scope

- **The network** (`Packages/BikarNetwork`, its own repository: BikarNet, BikarWire, the relay and `docs/protocol.md`; and `Packages/BikarCore/Sources/BikarCore/Multiplayer/Network`):
  anything another peer can send that crashes the app, uses up its memory, battery or bandwidth, lets one peer pose as
  another, changes race results, or turns a node against third parties.
- **Files the app reads**: map files and packages, workout files, the status file and its signed parts.
- **Sign-in and tokens**: Strava, TrainingPeaks, intervals.icu and Spotify sign-in, the sign-in helpers on bikar.app,
  and where tokens are kept. The app sends Strava's and TrainingPeaks' sign-in codes and refresh tokens only to the
  service itself or to its helper under `https://www.bikar.app/hs/serverless/`, whatever the status file says
  (`StravaService.helperAddress`), and an intervals.icu API key only to intervals.icu; anything that gets them sent
  elsewhere is in scope.
- **The map gallery's submission function** on bikar.app, which takes maps from anyone: anything that gets round its
  limits, reads or changes what others have sent, or harms the maintainer who reviews a map.
- **Riders' privacy**: what the app shares about a rider beyond what `docs/protocol.md` says it shares. A rider's card
  (name, flag, age band, mass, category) goes only to peers whose link is proved, never in a greeting to an address
  that hasn't proved itself (`docs/protocol.md`, section 4); anything that gets it out earlier is in scope.

## Out of scope

- Riders' race times being ridden on a trainer that's set up wrong or calibrated badly. Results from a physical bike
  can't be proven, and the app doesn't try.
- Denial of service that needs more bandwidth than it costs the victim.
- Bugs in Apple's frameworks or in third-party dependencies (please report those upstream; tell us if Bikar should
  work round them).

## Supported versions

Fixes go into the next release of the app, which is the only version supported. Riding with others can be paused for
older versions through the status file's minimum version, so a fix can reach everyone.
