import BikarCore

/// How a rider is built: looks alone, never how they ride. It goes with their helmet, which every phone already works out the
/// same (`HelmetShape`): climbers are lean, sprinters are big, and anyone else is one or the other, or in between, by their ID.
public enum RiderBuild: String, CaseIterable, Sendable {
    case average, lean, sprinter

    /// Bikar's own women are lean, whatever they wear. (Nobody's guessed at: a person's build is their helmet's alone.)
    public static func of(_ helmet: HelmetShape, _ gender: RiderGender? = nil) -> RiderBuild {
        if gender == .woman { return .lean }
        return switch helmet {
        case .climb: .lean
        case .aero: .sprinter
        case .road, .round: .average
        }
    }
}
