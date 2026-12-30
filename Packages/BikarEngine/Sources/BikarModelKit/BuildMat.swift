import simd

/// What a wall or a roof is built of. A surface says so in its texture coordinate (see `uv(wall:roof:seed:)`); the lit
/// shader (`WorldShaders.vernacular`) lays the matching tile of the building atlas (`BuildingAtlas`) over it in
/// world metres, so bricks and stones are the same size on every house, and the house's vertex colour says what
/// colour they are.
public enum BuildMat: Int, CaseIterable, Sendable {
    case brick, flint, ashlar, rubble, render, limewash, weatherboard, logs, battens, adobe, pantile, slate, shingle, stoneSlab, plainTile, screed

    /// The texture coordinate for a surface of `wall` (where it stands upright) under `roof` (where it slopes or lies
    /// flat): the shader picks one by the way each face turns, so a whole house (gable ends and all) takes one value.
    /// The wall's number is in u, with `seed` (0…1) in its fraction to shift the pattern from house to house; the roof's
    /// is in v, below −16, a range nothing else in the props mesh uses (there uv is otherwise zero or animation flags).
    public static func uv(wall: BuildMat, roof: BuildMat, seed: Float = 0) -> SIMD2<Float> {
        SIMD2(Float(wall.rawValue) + 0.25 + min(max(seed, 0), 0.999) * 0.5, -(16.5 + Float(roof.rawValue)))
    }

    /// The shader's numbers for this material: (atlas tile, metres per repeat, how much each unit varies, relief),
    /// (joints: >0 lime mortar this strong, <0 a dark gap this deep; accent strength; warmth of the unit variation),
    /// (accent colour, linear; w 1 multiplies the surface colour, 0 replaces it).
    public var shading: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        switch self {
        case .brick: return (SIMD4(0, 1.8, 0.14, 0.9), SIMD4(0.85, 0.7, 0.5, 0), SIMD4(0.5, 0.42, 0.42, 1))
        case .flint: return (SIMD4(1, 1.2, 0.08, 1.0), SIMD4(0.95, 0.85, 0, 0), SIMD4(0.62, 0.6, 0.55, 0))
        case .ashlar: return (SIMD4(2, 2.4, 0.12, 0.9), SIMD4(0.5, 0, 0.3, 0), SIMD4(1, 1, 1, 1))
        case .rubble: return (SIMD4(3, 2.4, 0.22, 1.3), SIMD4(0.75, 0, 0.4, 0), SIMD4(1, 1, 1, 1))
        case .render: return (SIMD4(4, 4.0, 0, 0.8), SIMD4(0.6, 0.9, 0, 0), SIMD4(0.36, 0.28, 0.19, 0))
        case .limewash: return (SIMD4(3, 2.4, 0.03, 1.0), SIMD4(0, 0, 0, 0), SIMD4(1, 1, 1, 1))
        case .weatherboard: return (SIMD4(5, 2.0, 0.04, 0.9), SIMD4(-0.65, 0.5, 0, 0), SIMD4(0.55, 0.5, 0.45, 1))
        case .logs: return (SIMD4(6, 2.4, 0.2, 1.2), SIMD4(-0.8, 0.6, 0.3, 0), SIMD4(0.35, 0.33, 0.3, 1))
        case .battens: return (SIMD4(7, 2.4, 0.08, 0.9), SIMD4(-0.6, 0, 0.1, 0), SIMD4(1, 1, 1, 1))
        case .adobe: return (SIMD4(8, 3.0, 0.05, 0.8), SIMD4(-0.3, 0.5, 0, 0), SIMD4(1.3, 1.25, 1.1, 1))
        case .pantile: return (SIMD4(9, 2.4, 0.2, 1.0), SIMD4(-0.6, 0.55, 0.6, 0), SIMD4(0.45, 0.43, 0.28, 0))
        case .slate: return (SIMD4(10, 1.6, 0.1, 0.9), SIMD4(-0.65, 0, 0, 0), SIMD4(1, 1, 1, 1))
        case .shingle: return (SIMD4(11, 1.2, 0.16, 0.9), SIMD4(-0.7, 0, 0.2, 0), SIMD4(1, 1, 1, 1))
        case .stoneSlab: return (SIMD4(12, 3.0, 0.14, 1.0), SIMD4(-0.6, 0.6, 0.2, 0), SIMD4(0.5, 0.5, 0.36, 0))
        case .plainTile: return (SIMD4(13, 1.2, 0.18, 0.9), SIMD4(-0.6, 0.5, 0.5, 0), SIMD4(0.16, 0.2, 0.07, 0))
        case .screed: return (SIMD4(14, 4.0, 0, 0.6), SIMD4(-0.35, 0.4, 0, 0), SIMD4(0.85, 0.82, 0.78, 1))
        }
    }
}
