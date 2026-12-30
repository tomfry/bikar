import Foundation

/// ANT+ FE-C (fitness equipment control) data pages: 8 bytes each, the first the page's number. Tacx sends them over
/// Bluetooth inside ANT messages (`TacxFEC`), Bkool bare (`BkoolTrainer`). The layouts are the ANT+ FE-C profile's.
///
/// The pages sent are built as Incyclist's `src/ble/fe-c-pages.ts` builds them: adapted from it, Copyright (c) 2021
/// Incyclist, MIT License (github.com/incyclist/devices; the licence is in Bikar's NOTICE).
enum FEC {
    static let reserved: UInt8 = 0xFF

    enum Page: UInt8 {
        case general = 0x10, trainerData = 0x19
        case basicResistance = 0x30, targetPower = 0x31, windResistance = 0x32, trackResistance = 0x33
        case userConfiguration = 0x37
    }

    /// Page 49: hold this many watts (in quarter watts).
    static func targetPower(_ watts: Int, marker: UInt8 = reserved) -> [UInt8] {
        let q = UInt16(clamping: max(0, watts) * 4)
        return [Page.targetPower.rawValue, marker, reserved, reserved, reserved, reserved, UInt8(q & 0xFF), UInt8(q >> 8)]
    }

    /// Page 51: a road of this gradient (percent, in hundredths from −200 %) and rolling resistance (in 0.00005s).
    static func trackResistance(grade: Double, rollingResistance: Double = 0.004, marker: UInt8 = reserved) -> [UInt8] {
        let g = UInt16(clamping: Int(((min(max(grade, -200), 200) + 200) / 0.01).rounded()))
        let crr = UInt8(clamping: Int((rollingResistance / 0.00005).rounded()))
        return [Page.trackResistance.rawValue, marker, reserved, reserved, reserved, UInt8(g & 0xFF), UInt8(g >> 8), crr]
    }

    /// Page 50: wind resistance (kg/m, in hundredths), the wind (km/h, from −127) and drafting (1 is none).
    static func windResistance(coefficient: Double = 0.51, windKph: Double = 0, drafting: Double = 1, marker: UInt8 = reserved) -> [UInt8] {
        [Page.windResistance.rawValue, marker, reserved, reserved, reserved,
         UInt8(clamping: Int((coefficient / 0.01).rounded())),
         UInt8(clamping: Int(windKph.rounded()) + 127),
         UInt8(clamping: Int((drafting / 0.01).rounded()))]
    }

    /// Page 55: the rider's weight (0.01 kg), the bike's (0.05 kg, 12 bits) and the wheel (0.01 m, with its mm
    /// offset); gear ratio left out.
    static func userConfiguration(riderKg: Double, bikeKg: Double = 8, wheelMetres: Double = 0.7) -> [UInt8] {
        let rider = UInt16(clamping: Int((riderKg * 100).rounded()))
        let bike = UInt16(clamping: min(Int((bikeKg * 20).rounded()), 0xFFF))
        let mm = Int((wheelMetres * 1000).rounded())
        let offset = UInt8(mm % 10), wheel = UInt8(clamping: mm / 10)
        return [Page.userConfiguration.rawValue, UInt8(rider & 0xFF), UInt8(rider >> 8), reserved,
                UInt8((bike & 0x0F) << 4) | (offset & 0x0F), UInt8((bike >> 4) & 0xFF), wheel, 0x00]
    }

    /// What a page from the trainer says: page 25's power and cadence, page 16's speed and heart rate.
    static func reading(_ page: [UInt8]) -> BikeData? {
        guard page.count >= 8 else { return nil }
        switch page[0] {
        case Page.trainerData.rawValue:
            var d = BikeData()
            if page[2] != 0xFF { d.cadence = Double(page[2]) }
            let power = Int(page[5]) | Int(page[6] & 0x0F) << 8
            if power != 0xFFF { d.power = Double(power) }
            return d.power == nil && d.cadence == nil ? nil : d
        case Page.general.rawValue:
            var d = BikeData()
            let speed = Int(page[4]) | Int(page[5]) << 8
            if speed != 0xFFFF { d.speedKph = Double(speed) / 1000 * 3.6 }
            if page[6] != 0xFF, page[6] != 0 { d.heartRate = Double(page[6]) }
            return d.speedKph == nil && d.heartRate == nil ? nil : d
        default:
            return nil
        }
    }
}
