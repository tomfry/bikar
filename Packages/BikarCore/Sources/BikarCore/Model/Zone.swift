import Foundation

/// Coggan-style power zones, coloured from cool to hot.
public enum Zone: Int, CaseIterable, Sendable {
    case z1 = 1, z2, z3, z4, z5, z6, z7

    public init(pct: Double) {
        switch pct {
        case ..<0.56: self = .z1
        case ..<0.76: self = .z2
        case ..<0.91: self = .z3
        case ..<1.06: self = .z4
        case ..<1.21: self = .z5
        case ..<1.50: self = .z6
        default: self = .z7
        }
    }

    /// Its colour, as 0xRRGGBB.
    public var hex: UInt32 {
        switch self {
        case .z1: 0x7A8CFF
        case .z2: 0x22E4FF
        case .z3: 0x3DFF9A
        case .z4: 0xFFE45E
        case .z5: 0xFF8A3D
        case .z6: 0xFF2E88
        case .z7: 0xC04BFF
        }
    }

    public var name: String {
        switch self {
        case .z1: tr("Recovery", comment: "Power zone 1's name (the easiest). Short.")
        case .z2: tr("Endurance", comment: "Power zone 2's name. Short.")
        case .z3: tr("Tempo", comment: "Power zone 3's name. Short.")
        case .z4: tr("Threshold", comment: "Power zone 4's name (around your FTP). Short.")
        case .z5: tr("VO₂", comment: "Power zone 5's name (VO₂ max efforts). Short.")
        case .z6: tr("Anaerobic", comment: "Power zone 6's name. Short.")
        case .z7: tr("Sprint", comment: "Power zone 7's name (the hardest: sprinting). Short.")
        }
    }
}
