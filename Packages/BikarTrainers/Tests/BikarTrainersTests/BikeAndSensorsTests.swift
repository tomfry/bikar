import Foundation
import Testing
@testable import BikarTrainers

/// Bike & sensors: which devices Bikar offers (the rule `BLEManager` applies to every advert it hears), which of them
/// count as trainers, and a heart-rate strap read alongside the trainer through a ride. Connecting itself is
/// CoreBluetooth's; these test what's decided on either side of it.
@MainActor
struct BikeAndSensorsTests {
    private func device(_ name: String, ftms: Bool = false, power: Bool = false, hr: Bool = false) -> BLEManager.Device {
        .init(id: UUID(), name: name, rssi: -60, hasFTMS: ftms, hasPower: power, hasHR: hr)
    }

    // MARK: Which devices are offered

    /// The Atom is listed in Bike & sensors. Its advert doesn't always carry FTMS: it's listed by name.
    @Test func theAtomIsOfferedAsATrainer() {
        for standard in [false, true] {
            #expect(BLEManager.lists(name: "WattbikeAtom12345678", advertisesStandardService: standard, showAll: false))
        }
        #expect(device("WattbikeAtom12345678").isTrainer)
    }

    /// The AtomShifter isn't listed in Bike & sensors, so it goes on working with the bike. Never offered, so never
    /// tapped and connected to, whatever it advertises and even with "show every device" on.
    @Test func theAtomsShifterIsNeverOffered() {
        for standard in [false, true] {
            for showAll in [false, true] {
                #expect(!BLEManager.lists(name: "AtomShifter87654321", advertisesStandardService: standard, showAll: showAll))
            }
        }
    }

    /// A standard trainer is listed by its advert's FTMS or Cycling Power, whatever it's called.
    @Test func aStandardTrainerIsOfferedByItsServices() {
        #expect(BLEManager.lists(name: "Smart Trainer 1A2B", advertisesStandardService: true, showAll: false))
        #expect(BLEManager.lists(name: nil, advertisesStandardService: true, showAll: false))
        #expect(!BLEManager.lists(name: "Smart Trainer 1A2B", advertisesStandardService: false, showAll: false),
                "not by its name")
        #expect(device("Smart Trainer 1A2B", ftms: true).isTrainer)
        #expect(device("Power Meter", power: true).isTrainer)
    }

    /// A heart-rate strap is offered by its Heart Rate service, as a sensor, not a trainer, beside the trainer.
    @Test func aHeartRateStrapIsOfferedAsASensor() {
        #expect(BLEManager.lists(name: "Polar Verity Sense 0A1B2C3D", advertisesStandardService: true, showAll: false))
        let strap = device("Polar Verity Sense 0A1B2C3D", hr: true)
        #expect(!strap.isTrainer)
        #expect(device("WattbikeAtom12345678").isTrainer && device("Smart Trainer 1A2B", ftms: true).isTrainer)
    }

    /// Anything else is offered only with "show every device", and only if it has a name.
    @Test func otherDevicesOnlyWhenEveryDeviceIsShown() {
        #expect(!BLEManager.lists(name: "Headphones", advertisesStandardService: false, showAll: false))
        #expect(BLEManager.lists(name: "Headphones", advertisesStandardService: false, showAll: true))
        #expect(!BLEManager.lists(name: nil, advertisesStandardService: false, showAll: true))
        #expect(!device("Headphones").isTrainer)
    }

    // MARK: A strap alongside the trainer

    enum Trainer: CaseIterable { case atom, ftms }

    /// A heart-rate strap reads through the ride, alongside the bike. The strap's readings (Heart Rate Measurement, as
    /// `BLEManager` hands them on) and the trainer's power and cadence, both through the ride; the strap wins over a
    /// heart rate the trainer relays; the trainer dropping out doesn't take the strap with it; and a strap gone quiet
    /// shows nothing after 5 s rather than its last beat.
    @Test(arguments: Trainer.allCases)
    func aStrapReadsThroughTheRideAlongsideTheTrainer(_ trainer: Trainer) async {
        let rig = HubOnFakeLink()
        let hub = rig.hub
        switch trainer {
        case .atom: rig.control.connectAtom()
        case .ftms: rig.control.connectFTMSTrainer()
        }
        for bpm in [128, 135, 141, 150] {
            hub.ble.heartRateMeasured(Data([0x00, UInt8(bpm)]))   // flags 0: 8-bit heart rate
            rig.trainer("44 00 b8 0b b4 00 c8 00", on: StandardGATT.indoorBikeData)   // 200 W, 90 rpm
            #expect(hub.heartRate == Double(bpm) && hub.power == 200 && hub.cadence == 90)
            await rig.link.advance(by: .seconds(1))
        }
        hub.ble.heartRateMeasured(bytes("01 9a 00"))   // flags 1: 16-bit, 154
        #expect(hub.heartRate == 154)
        hub.ble.heartRateMeasured(bytes("00 00"))      // off the skin: not a reading
        #expect(hub.heartRate == 154)

        // The trainer relaying a heart rate of its own (Indoor Bike Data with heart rate, flags 0x0244: 120 bpm).
        rig.trainer("44 02 b8 0b b4 00 c8 00 78", on: StandardGATT.indoorBikeData)
        #expect(hub.heartRate == 154, "the strap wins")

        // The trainer drops out; the strap carries on.
        rig.control.reset()
        await rig.link.advance(by: .seconds(1))
        hub.ble.heartRateMeasured(bytes("00 9b"))
        #expect(hub.heartRate == 155)

        // The strap goes quiet.
        await rig.link.advance(by: .seconds(5))
        #expect(hub.heartRate == nil)
        // With no strap for more than 5 s, the trainer's own heart rate is read once it's back.
        await rig.link.advance(by: .seconds(1))
        switch trainer {
        case .atom: rig.control.connectAtom()
        case .ftms: rig.control.connectFTMSTrainer()
        }
        rig.trainer("44 02 b8 0b b4 00 c8 00 78", on: StandardGATT.indoorBikeData)
        #expect(hub.heartRate == 120 && hub.power == 200)
    }
}
