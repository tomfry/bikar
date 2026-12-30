# Trainer drivers

Most smart trainers need nothing here. Bikar speaks the Bluetooth standards itself: **FTMS** (power, cadence, ERG
target power, simulation grade), **Cycling Power** and **Heart Rate**. If your trainer works with those, add it to the
list of trainers in the main README ("Trainers") and you're done.

Two other kinds of trainer need nothing here either. One **without FTMS** at all (an older Wahoo KICKR or SNAP, a Tacx
Flux or Vortex, a Bkool Smart Pro) gets its maker's own control instead (`../MakerControls/`, listed in
`MakerControls.all`): FTMS always wins on a trainer that has it. And one **on the network** (Wahoo Direct Connect) is
the same trainer over TCP (`../DirectConnectManager.swift`), so its driver, if it has one, works there unchanged.

A **driver** is for a trainer that needs Bluetooth calls of its own on top of the standards: a set-up message at
connect, gears or a shifter on a private channel, a mode that only its maker's app switches on. It's one Swift file
in this folder, a class that conforms to `TrainerDriver` (`../TrainerDriver.swift`), listed in `TrainerDrivers.all`
(`TrainerDrivers.swift`). `WattbikeAtom.swift` is a real one: read it alongside this.

Follow this guide in order, and don't guess at bytes: every message a driver sends or reads should come from a trace of
the maker's own app talking to the trainer.

## How Bikar uses a driver

1. **Listing.** Bike & sensors lists a device as a trainer when its advert carries FTMS or Cycling Power, or when its
   name contains one of a driver's `advertisedNames`.
2. **Matching.** When a trainer connects, Bikar looks for the standard services and every driver's `service`. If the
   trainer has a driver's service, that driver is the trainer's. Bikar makes each driver once and keeps it, so a
   counter in it (a sequence number, say) runs on from one connection to the next.
3. **Connecting.** Bikar subscribes to the characteristics in `notifies`, and calls `found(_:)` for every
   characteristic it finds on the trainer, in order. This is where a driver sends its set-up.
4. **Riding.** What the trainer sends on `notifies` goes to `received(_:from:)`. The driver tells the app what it
   heard with `link.report(_:)`: a gear (`.gear`), shifter presses (`.shift`) or a reading (`.bikeData`).
5. **Gears of its own.** If `hasOwnGears` is true, GEARS rides the trainer's own gears: Bikar stops sending FTMS power
   targets, hands back the FTMS control if it held it (an FTMS reset), and calls `rideOwnGears(gear:afterFTMSReset:)`.
   Shifting in the app calls `setGear(_:)`. Going back to ERG calls `leaveOwnGears()`: drop anything still waiting to
   be sent for GEARS (the Atom's gear waiting for the reset to go through), so nothing lands after the ERG target. A
   grant of the FTMS control that comes after the switch to GEARS is handed straight back. Gears are in Bikar's
   numbering, 1 to `VirtualGears.count` (22): convert in the driver if the trainer counts differently.
6. **Gone.** On a disconnect, `disconnected()`: forget what was found, and drop anything still waiting to be sent. A
   trainer with gears of its own that drops (not one forgotten, or another chosen) keeps them on offer until it's back,
   so a ride in GEARS stays in GEARS meanwhile and asks nothing of it when it's back.

FTMS itself (ERG, simulation, taking and handing back control) stays in `TrainerControl`, whatever the driver. By
default Bikar asks for the FTMS control as soon as a trainer connects; set `takesFTMSControlAtConnect` to `false` if
the trainer misbehaves while an app holds it (the Atom's gears do), and Bikar takes it only when ERG needs it.

A driver never touches CoreBluetooth. It talks to the trainer through its `TrainerLink`:

| Call | What it does |
|---|---|
| `link.write(data, to: characteristic, withResponse: true)` | A write the trainer acknowledges (a write request). Use `false` (a write command) only if the maker's app does |
| `link.report(.gear(8, fromShifter: true))` | Tells the app something the trainer said |
| `link.log("…")` | A line in the Bluetooth log (`-bikar-blelog`), built only when it's on |
| `try? await link.sleep(for: .milliseconds(700))` | A pause (after an FTMS reset, say). Never `Task.sleep`: the link's clock is what lets a test run the pause without waiting |
| `link.now` | The time in seconds, on the same clock |

That's what makes a driver testable: a test gives it a fake link that records every write, hands it notifications, and
moves its clock on when the test says.

## Adding a trainer

1. Capture the maker's app talking to the trainer (below).
2. Copy the template into `Drivers/<Trainer>.swift` and fill in its name, advertised names, service and
   characteristics, and the bytes from your trace. Write down in its doc comment what each message means and where
   you saw it (the trace, its date, what you did on the bike).
3. Add it to `TrainerDrivers.all`.
4. Write its tests from the recorded bytes (below), covering everything in "What the tests must cover" at the end.
5. Run `swift test` in `Packages/BikarTrainers`: the whole package, every trainer's tests, must pass. That's the check
   on a driver: no release waits on someone riding a trainer through a list, so anything a ride would show has to be
   a test.
6. Add the trainer to the main README's list of trainers ("Trainers").

### The template

```swift
import Foundation

/// The Example Trainer 3 (made-up, for the template): a smart trainer whose app turns on its shifter with a message
/// of its own. From a PacketLogger trace of the maker's app (date): what each message is, and what you did to see it.
/// - At connect the app writes `01 00` to `toTrainer`; without it the shifter is silent.
/// - A shift: the trainer notifies `20 <gear>` on `fromTrainer`, gears 1 … 22 as its display shows them.
/// - The app sets the gear with `21 <gear>`.
@MainActor
public final class ExampleTrainer: TrainerDriver {
    public static let name = "Example Trainer 3"
    /// Pieces of its advertised name, lower case. Leave this out if its advert lists FTMS or Cycling Power.
    public static let advertisedNames = ["example trainer"]
    /// Its accessories Bikar must never list or connect to (a shifter that pairs to it). Leave out if it has none.
    public static let neverConnect = ["example shifter"]
    /// Its own service and characteristics, as the trace shows them.
    public static let service = BluetoothUUID("E9A10001-5A1E-4B1D-8C5A-0123456789AB")
    public static let fromTrainer = BluetoothUUID("E9A10002-5A1E-4B1D-8C5A-0123456789AB")
    public static let toTrainer = BluetoothUUID("E9A10003-5A1E-4B1D-8C5A-0123456789AB")
    public static let notifies = [fromTrainer]

    private let link: any TrainerLink
    /// `toTrainer` has been found on the connected trainer.
    private var canWrite = false

    public init(link: any TrainerLink) { self.link = link }

    public func found(_ characteristic: BluetoothUUID) {
        guard characteristic == Self.toTrainer else { return }
        canWrite = true
        write([0x01, 0x00])   // the maker's app's set-up, byte for byte
    }

    public func received(_ data: Data, from characteristic: BluetoothUUID) {
        let b = [UInt8](data)
        guard characteristic == Self.fromTrainer, b.count >= 2, b[0] == 0x20 else { return }
        link.log("Example Trainer gear \(b[1]) from its shifter")
        link.report(.gear(Int(b[1]), fromShifter: true))
    }

    public func disconnected() { canWrite = false }

    // Gears of its own: leave these out if it has none.
    public var hasOwnGears: Bool { canWrite }
    public func setGear(_ gear: Int) { write([0x21, UInt8(clamping: gear)]) }
    public func rideOwnGears(gear: Int, afterFTMSReset: Bool) { setGear(gear) }

    private func write(_ bytes: [UInt8]) {
        guard canWrite else { return }
        let d = Data(bytes)
        link.log("write Example Trainer \(d.map { String(format: "%02x", $0) }.joined(separator: " "))")
        link.write(d, to: Self.toTrainer, withResponse: true)
    }
}
```

### Matching rules

- **`service`** decides which trainer gets the driver. Use the maker's own service, the one its private
  characteristics live on, never a standard one (FTMS `1826`, Cycling Power `1818`, Heart Rate `180D`): a driver on a
  standard service would take every trainer.
- **UUIDs** are written as CoreBluetooth reports them: the Bluetooth SIG's short form for numbers on the SIG's base
  (`xxxxxxxx-0000-1000-8000-00805F9B34FB` is written `"xxxx"`, like `"2AD9"`), the full 128-bit form for anything
  else. Case doesn't matter.
- **`advertisedNames`** only lists the trainer in Bike & sensors when its advert lacks FTMS and Cycling Power. Make each
  piece specific to the trainer.
- **`neverConnect`** names the trainer's accessories (a shifter, a remote) that Bikar must never list or connect to.
  It wins over `advertisedNames` and over "show every device": the Atom's `"atom"` would otherwise list its own
  "AtomShifter…" as a trainer, so the Atom's driver says `neverConnect = ["atomshifter"]`.
- `found(_:)` is called for **every** characteristic on the trainer, not just the driver's: act on yours and ignore the
  rest.
- One driver per trainer. If two drivers' services are both on a trainer, the first in `TrainerDrivers.all` wins.

## Capturing a trainer's traffic

The Atom was decoded this way: watch the maker's own app talk to the trainer, do one thing at a time on the bike, and
note what changes.

1. Get **PacketLogger**. It's in Apple's *Additional Tools for Xcode* (developer.apple.com, More downloads, search
   "Additional Tools"); it's in the download's `Hardware` folder.
2. On an iPhone, install Apple's **Bluetooth logging profile** (developer.apple.com, Bug Reporter, Profiles and Logs,
   "Bluetooth for iOS"), restart the phone, connect it to the Mac with a cable, and in PacketLogger choose
   File, New iOS Trace. (On a Mac, PacketLogger can trace the Mac's own Bluetooth directly.)
3. Close Bikar, Zwift and every other training app. Open **the maker's app**, connect it to the trainer, and do one
   thing at a time, noting the time of each: connect; ride a minute; change gear on screen, up three then down three;
   the same on the trainer's shifter; ERG at a target, then change it; switch modes; disconnect.
4. In PacketLogger, filter to ATT, find the trainer's private service, and read the writes (from the app) and
   notifications (from the trainer) around each moment you noted. Work out each message's shape: a type byte, a
   sequence number, the values. Save the trace with your notes; quote the bytes in the driver's doc comment and test.
5. Then run Bikar with `-bikar-blelog` (Xcode, Edit Scheme, Arguments). It prints every service and characteristic on
   the trainer and every value it sends Bikar (`[ble]` lines), and your driver's own `link.log` lines, so you can check
   Bikar sees what the maker's app saw.

## Writing the tests

Add `Tests/BikarTrainersTests/<Trainer>Tests.swift`. `FakeTrainerLink` records every write, report and log line, and
keeps a clock that moves only when the test moves it (`await link.advance(by: .milliseconds(700))`), so a pause in the
driver takes no real time; `bytes("20 05")` turns a trace's hex into `Data`. Use the bytes from your trace, and say
where they came from.

```swift
import Foundation
import Testing
@testable import BikarTrainers

@MainActor
struct ExampleTrainerTests {
    let link = FakeTrainerLink()

    @Test func connectingSendsTheMakersSetUp() {
        let trainer = ExampleTrainer(link: link)
        trainer.found(ExampleTrainer.fromTrainer)
        trainer.found(ExampleTrainer.toTrainer)
        #expect(link.sent(to: ExampleTrainer.toTrainer) == ["01 00"])
    }

    @Test func aShiftFromTheTrace() {
        let trainer = ExampleTrainer(link: link)
        trainer.found(ExampleTrainer.toTrainer)
        trainer.received(bytes("20 05"), from: ExampleTrainer.fromTrainer)   // the trace at 18:03:11: shifter up to 5
        #expect(link.events == [.gear(5, fromShifter: true)])
    }
}
```

To test it with FTMS as well (whether control is taken at connect, what entering GEARS sends), drive a
`TrainerControl(link: link)` the way `BLEManager` does: `servicesFound`, `found` for each characteristic,
`serviceFound`, `controlPointNotifying`, then `received(_:from:)` for what the trainer says. `WattbikeAtomTests.swift`
does this for the Atom (`TrainerControl.connectAtom()`, in `FakeTrainerLink.swift`: add a `connect…` of your own
beside it).

To test a ride, drive the whole hub the app rides with: `HubOnFakeLink` is a `TrainerHub` whose trainer is a
`FakeTrainerLink`. Call it as the ride does (`setTarget` for ERG, `rideOwnGears` and `setBikeGear` for GEARS, `setFree`
for a free sprint) and check what reaches the trainer and what the hub hands back (its `bikeGear`, and `heard`: the
gears and targets it passed on to the ride). `WattbikeAtomRideTests.swift` is a whole ride on the Atom;
`FTMSTrainerRideTests.swift` one on a trainer with no driver.

## Safety

- **Never write to a firmware-update (DFU, OTA) characteristic**, or anything you haven't seen the maker's app write
  in normal use. Nordic's DFU service (`FE59`, or `00001530-1212-EFDE-1523-785FEABCD123`), Silicon Labs' OTA service
  (`1D14D6EE-FD63-4FA1-BFA4-8F47B42119F0`) and any characteristic named for an update, bootloader or reset can leave
  the trainer unusable. If in doubt, don't write.
- **Never connect to accessories that pair to the trainer**: shifters, remotes, sensors the trainer itself connects to.
  Most answer one connection at a time, so Bikar connecting takes them from the trainer. The Atom's "AtomShifter…" is
  one: read the gear from the trainer instead, and name the accessory in `neverConnect`.
- Send only the messages the maker's app sends, byte for byte, in the same order. Don't try values to see what
  happens.
- Write with a response (`withResponse: true`) unless the maker's app uses write commands.
- Leave FTMS alone in the driver: `TrainerControl` owns it. If the trainer needs FTMS handled differently, change
  `TrainerDriver` (with a default that keeps every other trainer as it is) rather than writing FTMS from a driver.

## What the tests must cover

A driver's tests are the check on it: releases never wait on someone riding a trainer through a list. Your trace is
how you learn the trainer; the tests, from its bytes, are what keep Bikar working with it. Cover each of these, with
the trainer's own messages from the trace:

- **Listing.** It's offered in Bike & sensors (`BLEManager.lists`), and its accessories (a shifter, a remote) never
  are, even with "show every device": Bikar never connecting to them is what keeps them working with the trainer.
- **Connecting.** The set-up written byte for byte as in the trace, in order, with a response; the FTMS control asked
  for at connect, or not if the driver says `takesFTMSControlAtConnect = false` (and no "ERG control granted" then);
  whatever the trainer reports after the set-up (its gear) reaching the app.
- **Power and cadence** read from what it sends.
- **ERG.** The control granted, the target sent once it is, held without being sent every tick, and each change of
  target sent.
- **GEARS.** A ride starting in the gear the trainer reports without moving it; each gear button one write, both ways,
  and the trainer's confirmation; its shifter moving the ride's gear one step a press, both ways, with nothing written
  back; a minute of riding (the ride sends GEARS every tick, the trainer talks all the time) with no gear change.
- **Switching** between ERG and GEARS a few times, both ways: the exact messages each time, and nothing late (move the
  clock past every pause), even switching back inside a pause. A gear tapped straight after a switch is the one the
  trainer ends in. The FTMS control and GEARS crossing (a grant that comes after the switch) leave it on its own gears.
- **Reconnecting** after a drop (`TrainerControl.reset()`, then connecting again): the set-up again, and the ride's mode
  carried on: in ERG the control asked for again; in GEARS its gears on offer while it's away, and no FTMS control
  when it's back.
- **A heart-rate strap** read alongside it, through a ride and through a drop of the trainer.

`WattbikeAtomRideTests.swift` covers all of these for the Atom, `FTMSTrainerRideTests.swift` for a trainer with no
driver, and `BikeAndSensorsTests.swift` the listing and the strap. A test that shows a real bug is kept, marked
`withKnownIssue` with what's wrong, until the bug is fixed.
