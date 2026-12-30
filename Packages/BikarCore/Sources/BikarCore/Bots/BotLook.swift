import Foundation

/// What a person can read off a bot from what's on the wire: what it's doing, and the reserve light on its back.
/// No extra traffic: it's the bot's power, flags and reserve, which every rider's state carries.
public enum BotLook {
    public enum State: String, Sendable, Equatable {
        case riding, sittingIn, onFront, attacking, sprinting, cracked

        public var title: String {
            switch self {
            case .riding: tr("Riding", comment: "What a bot is doing, on its sheet. Short.")
            case .sittingIn: tr("Sitting in", comment: "What a bot is doing: riding in the draft behind others. Short.")
            case .onFront: tr("On the front", comment: "What a bot is doing: leading the group into the wind. Short.")
            case .attacking: tr("Attacking", comment: "What a bot is doing. Short.")
            case .sprinting: tr("Sprinting", comment: "What a bot is doing. Short.")
            case .cracked: tr("Cracked", comment: "What a bot is doing: exhausted, dropping back. Short.")
            }
        }

        public var symbol: String {
            switch self {
            case .riding: "bicycle"
            case .sittingIn: "arrow.down.right.and.arrow.up.left"
            case .onFront: "wind"
            case .attacking: "bolt.fill"
            case .sprinting: "flag.checkered"
            case .cracked: "battery.0percent"
            }
        }

        /// 0xRRGGBB.
        public var color: UInt32 {
            switch self {
            case .riding: 0x9AA6FF
            case .sittingIn: 0x22E4FF
            case .onFront: 0xFFD166
            case .attacking: 0xFF2E88
            case .sprinting: 0xFF8A3D
            case .cracked: 0xFF2E4D
            }
        }
    }

    /// What a bot is doing, from its 3-second power against its threshold, its flags and its reserve.
    public static func state(power: Int, ftp: Double?, flags: RiderState.Flags, matches: Double) -> State {
        if flags.contains(.sprinting) { return .sprinting }
        let k = ftp.map { Double(power) / max($0, 50) } ?? 0
        if matches < 0.06 && k < 1.02 { return .cracked }
        if k >= 1.15 { return .attacking }
        if flags.contains(.sittingIn) { return .sittingIn }
        if !flags.contains(.drafting) && k >= 0.88 { return .onFront }
        return .riding
    }

    /// The reserve light's colour: green when full, amber at half, red when nearly empty (0xRRGGBB).
    public static func reserveColor(_ fraction: Double) -> UInt32 {
        let f = fraction.clamped(0, 1)
        let (a, b, t): ((Double, Double, Double), (Double, Double, Double), Double) = f > 0.5
            ? ((255, 196, 61), (61, 255, 154), (f - 0.5) * 2)
            : ((255, 46, 77), (255, 196, 61), f * 2)
        func mix(_ x: Double, _ y: Double) -> UInt32 { UInt32((x + (y - x) * t).rounded()) }
        return mix(a.0, b.0) << 16 | mix(a.1, b.1) << 8 | mix(a.2, b.2)
    }
}
