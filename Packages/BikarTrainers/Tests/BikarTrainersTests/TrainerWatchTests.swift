import Foundation
import Testing
import BikarCore
@testable import BikarTrainers

/// A trainer gone quiet (`SilenceWatch`, `TrainerHub.checkSilence`), and a power meter of its own standing in while it
/// sends no power.
@MainActor
struct TrainerWatchTests {
    // MARK: Gone quiet

    @Test func quietAfterTenSecondsReconnectedAfterSixty() {
        var w = SilenceWatch()
        #expect(w.check(at: 0, ready: true, riding: true) == (nil, false), "just connected")
        w.heard(at: 1, moving: true)
        #expect(w.check(at: 10.9, ready: true, riding: true).quietFor == nil)
        #expect(w.check(at: 11, ready: true, riding: true) == (10, false))
        #expect(w.check(at: 61, ready: true, riding: true) == (60, true), "a minute: reconnect")
        // Once a minute at most, and counted from when it's ready again.
        #expect(w.check(at: 62, ready: false, riding: true) == (nil, false))
        #expect(w.check(at: 70, ready: true, riding: true) == (nil, false))
        #expect(w.check(at: 125, ready: true, riding: true).restart == false, "55 s since it was ready again")
        #expect(w.check(at: 130, ready: true, riding: true).restart == true)
    }

    @Test func notReconnectedWhenTheRiderHadStoppedOrNoRideIsOn() {
        var stopped = SilenceWatch()
        stopped.heard(at: 0, moving: false)
        _ = stopped.check(at: 0, ready: true, riding: true)
        #expect(stopped.check(at: 90, ready: true, riding: true) == (90, false), "said, but not reconnected: its flywheel's still")
        var idle = SilenceWatch()
        idle.heard(at: 0, moving: true)
        _ = idle.check(at: 0, ready: true, riding: false)
        #expect(idle.check(at: 90, ready: true, riding: false) == (90, false), "no ride using it")
    }

    @Test func theHubSaysSoAndForgetsItWhenReadingsCome() async {
        let rig = HubOnFakeLink()
        let hub = rig.hub
        rig.control.connectFTMSTrainer()
        rig.reply("80 00 01")
        rig.reply("80 07 01")
        // The link is ready only when BLEManager says so; a fake connection's never "ready", so the hub's quiet check
        // is tried on the watch itself above. Here: readings clear it.
        rig.trainer("44 00 00 0a b4 00 c8 00", on: StandardGATT.indoorBikeData)
        #expect(hub.trainerQuietFor == nil)
        #expect(hub.power == 200)
    }

    // MARK: A power meter of its own

    @Test func thePowerMeterStandsInWhileTheTrainerSendsNoPower() async {
        let rig = HubOnFakeLink()
        let hub = rig.hub
        rig.control.connectFTMSTrainer()
        rig.trainer("44 00 00 0a b4 00 c8 00", on: StandardGATT.indoorBikeData)
        #expect(hub.power == 200 && !hub.powerFromMeter)
        // The meter's reading while the trainer's are coming is left alone.
        hub.ble.onMeterData?(BikeData(power: 215, cadence: 91))
        #expect(hub.power == 200)
        // 3 s without the trainer's power: the meter's power and cadence are the ride's.
        await rig.link.advance(by: .seconds(3.5))
        hub.ble.onMeterData?(BikeData(power: 215, cadence: 91))
        #expect(hub.power == 215 && hub.cadence == 91 && hub.powerFromMeter)
        #expect(hub.isFresh)
        // The trainer's back: its own again.
        rig.trainer("44 00 00 0a b4 00 d2 00", on: StandardGATT.indoorBikeData)
        #expect(hub.power == 210 && !hub.powerFromMeter)
    }

    @Test func aPreferredPowerMeterIsTheRidesPowerUntilItGoesQuiet() async {
        let rig = HubOnFakeLink()
        let hub = rig.hub
        rig.control.connectFTMSTrainer()
        let trainer200 = { rig.trainer("44 00 00 0a b4 00 c8 00", on: StandardGATT.indoorBikeData) }
        hub.prefersMeter = true
        // Preferred but silent: the trainer's.
        trainer200()
        #expect(hub.power == 200 && !hub.powerFromMeter)
        // Sending, it's the ride's, and the trainer's readings in between don't show.
        hub.ble.onMeterData?(BikeData(power: 215, cadence: 91))
        trainer200()
        #expect(hub.power == 215 && hub.cadence == 91 && hub.powerFromMeter)
        // A meter that sends power alone leaves the cadence to the trainer.
        await rig.link.advance(by: .seconds(3.5))
        hub.ble.onMeterData?(BikeData(power: 220))
        trainer200()
        #expect(hub.power == 220 && hub.cadence == 90)
        // 3 s without the meter: the trainer's again, and the meter's once it's back.
        await rig.link.advance(by: .seconds(3.5))
        trainer200()
        #expect(hub.power == 200 && !hub.powerFromMeter && hub.isFresh)
        hub.ble.onMeterData?(BikeData(power: 225))
        #expect(hub.power == 225 && hub.powerFromMeter)
        // Switched off: the trainer's at its next reading.
        hub.prefersMeter = false
        trainer200()
        #expect(hub.power == 200 && !hub.powerFromMeter)
    }
}

/// Bike & sensors' hints (`PairingHint`).
struct PairingHintTests {
    private func situation(_ change: (inout PairingHint.Situation) -> Void = { _ in }) -> PairingHint.Situation {
        var s = PairingHint.Situation(bluetooth: .poweredOn, lookedAWhile: false, trainersFound: 0, trainerConnected: false,
                                      control: .none, quietFor: nil, localNetworkDenied: false, silentShifters: [], demo: false)
        change(&s)
        return s
    }

    @Test func nothingWhenAllIsWell() {
        #expect(PairingHint.hints(situation()).isEmpty)
        #expect(PairingHint.hints(situation { $0.trainerConnected = true; $0.control = .granted }).isEmpty)
    }

    /// Only what the rider hasn't allowed gets the button to Settings.
    @Test func onlyPermissionsAreForSettings() {
        let denied = PairingHint.hints(situation { $0.bluetooth = .unauthorized; $0.localNetworkDenied = true })
        #expect(denied.map { $0.isPermission } == [true, true])
        let others: [PairingHint] = [.bluetoothOff, .noBluetooth, .nothingFound, .controlElsewhere, .powerOnly, .quiet(seconds: 5), .shifterSilent(name: "")]
        #expect(others.filter { $0.isPermission }.isEmpty)
    }

    @Test func eachHintWhenItApplies() {
        #expect(PairingHint.hints(situation { $0.bluetooth = .poweredOff }) == [.bluetoothOff])
        #expect(PairingHint.hints(situation { $0.bluetooth = .unauthorized; $0.localNetworkDenied = true }) == [.bluetoothDenied, .localNetworkDenied])
        #expect(PairingHint.hints(situation { $0.lookedAWhile = true }) == [.nothingFound])
        #expect(PairingHint.hints(situation { $0.lookedAWhile = true; $0.trainersFound = 1 }).isEmpty)
        #expect(PairingHint.hints(situation { $0.trainerConnected = true; $0.control = .denied("refused") }) == [.controlElsewhere])
        #expect(PairingHint.hints(situation { $0.trainerConnected = true; $0.control = .unsupported }) == [.powerOnly])
        #expect(PairingHint.hints(situation { $0.trainerConnected = true; $0.control = .granted; $0.quietFor = 15 }) == [.quiet(seconds: 15)])
        #expect(PairingHint.hints(situation { $0.silentShifters = ["Zwift Click"] }) == [.shifterSilent(name: "Zwift Click")])
    }

    @Test func theDemoBikeNeedsNoTrainer() {
        #expect(PairingHint.hints(situation { $0.demo = true; $0.lookedAWhile = true; $0.bluetooth = .unsupported }).isEmpty)
    }
}
