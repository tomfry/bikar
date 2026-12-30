import Foundation
import simd
import BikarCore

/// A town's back streets laid out over its country (villages.json's `backstreets`, `BackstreetPlan`): one plan of square
/// blocks for the whole map, in the map's own metres, so it lies the same on every route and for every rider. The ground
/// is coloured by it (`WorldModel.groundLook`), and the engine's `Backstreets` builds on its blocks.
public struct BackstreetGrid: Sendable {
    public let plan: BackstreetPlan
    /// The country it's for.
    public let country: Biome
    /// The plan's own x axis in the world; the world point of the map's [0, 0], and the world's metres to one of the map's
    /// (1, or very near it).
    private let axis: SIMD2<Float>
    private let origin: SIMD2<Float>
    private let k: Float
    private let block: Float
    private let paints: Paints?
    /// The steepness at which lots give out: halfway from a fall of `blocks.fall` across the widest to one across the narrowest.
    private let steep: Float?

    private struct Paints: Sendable {
        let street, pavement, yard, park: (SIMD3<Float>, SIMD3<Float>)
        let walk: Float
    }

    /// One block: its place in the plan and its own dice.
    public struct Cell: Sendable, Hashable {
        public let i: Int32
        public let j: Int32
        public var seed: UInt32 { Noise.hash(i, j, 0xB10C) }
    }

    init(_ plan: BackstreetPlan, country: Biome, origin: SIMD2<Float>, k: Float) {
        self.plan = plan
        self.country = country
        self.origin = origin
        self.k = k
        let a = Float(plan.turn * .pi / 180)
        axis = SIMD2(cos(a), sin(a))
        block = Float(plan.block)
        steep = plan.blocks.map { b -> Float in
            func fall(_ across: Double) -> Float { Float(1 - 1 / (1 + (b.fall / max(across, 1)) * (b.fall / max(across, 1))).squareRoot()) }
            return (fall(max(b.width.upperBound, b.depth.upperBound)) + fall(min(b.width.lowerBound, b.depth.lowerBound))) / 2
        }
        paints = plan.ground.map { g in
            func pair(_ c: [UInt32]) -> (SIMD3<Float>, SIMD3<Float>) { (Atmosphere.lin(c[0]), Atmosphere.lin(c[c.count - 1])) }
            return Paints(street: pair(g.street), pavement: pair(g.pavement), yard: pair(g.yard), park: pair(g.park), walk: Float(g.walk))
        }
    }

    /// Along and across a block, in the world.
    public var along: SIMD2<Float> { axis }
    public var across: SIMD2<Float> { SIMD2(-axis.y, axis.x) }

    /// The block a world point is in, and where in it: metres from its middle, along and across.
    public func cell(at p: SIMD2<Float>) -> (cell: Cell, at: SIMD2<Float>) {
        let q = (p - origin) / k
        let u = simd_dot(q, axis) / block, v = simd_dot(q, across) / block
        let i = u.rounded(.down), j = v.rounded(.down)
        return (Cell(i: Int32(i), j: Int32(j)), SIMD2(u - i - 0.5, v - j - 0.5) * block)
    }

    /// The world point `at` metres along and across from the middle of a block.
    public func point(_ c: Cell, _ at: SIMD2<Float> = .zero) -> SIMD2<Float> {
        let q = (SIMD2(Float(c.i), Float(c.j)) + 0.5) * block + at
        return (axis * q.x + across * q.y) * k + origin
    }

    /// The blocks whose middles are within `radius` of a world point.
    public func cells(near p: SIMD2<Float>, within radius: Float) -> [Cell] {
        let c = cell(at: p).cell
        let n = Int32((radius / block).rounded(.up)) + 1
        var out: [Cell] = []
        for dj in -n...n {
            for di in -n...n {
                let k = Cell(i: c.i + di, j: c.j + dj)
                if simd_distance(point(k), p) <= radius { out.append(k) }
            }
        }
        return out
    }

    public func isPark(_ c: Cell) -> Bool { Double(c.seed & 0xFFFF) / 65536 < plan.parks }

    /// Whether a point is on a park's grass, inside its pavement.
    public func inPark(_ p: SIMD2<Float>) -> Bool {
        let (c, at) = cell(at: p)
        guard isPark(c) else { return false }
        return max(abs(at.x), abs(at.y)) < block / 2 - Float(plan.street / 2 + (plan.ground?.walk ?? 0))
    }

    /// The ground here: its colour (linear) and what it's made of (`WorldModel.groundLook`). `n` (0–1) is the slow noise the
    /// colours move by, `footprint` how much ground the colour stands for: a street narrower than that is averaged in. `town`
    /// and `level` (`built`): past the town's edge there's only grass, and on ground too steep to build on its streets run
    /// through grass, without yards or pavements.
    func look(at p: SIMD2<Float>, n: Float, footprint: Float, town: Float = 1, level: Float = 1) -> (colour: SIMD3<Float>, surface: SIMD2<Float>)? {
        guard let paints else { return nil }
        let (c, at) = cell(at: p)
        // Metres to the nearest street's centre line each way, and how much of the footprint a band round it covers.
        let e = SIMD2(repeating: block / 2) - simd_abs(at)
        let f = max(footprint, 0.35)
        func covered(_ half: Float) -> Float {
            func band(_ e: Float) -> Float { max(0, min(half, e + f / 2) - max(-half, e - f / 2)) / f }
            let a = min(band(e.x), 1), b = min(band(e.y), 1)
            return 1 - (1 - a) * (1 - b)
        }
        let half = Float(plan.street / 2)
        let street = covered(half) * town, paved = max(covered(half + paints.walk) * level * town, street)
        let park = isPark(c)
        // Each yard a shade of its own, as each block's paving is its own.
        let own = Float((c.seed >> 16) & 0xFF) / 255
        let yard = park ? 0 : town * level
        let inside = mix3(mix3(paints.park.0, paints.park.1, n), mix3(paints.yard.0, paints.yard.1, own * 0.7 + n * 0.3), yard)
        var colour = mix3(inside, mix3(paints.pavement.0, paints.pavement.1, n), paved)
        colour = mix3(colour, mix3(paints.street.0, paints.street.1, n), street)
        let hard = SIMD2<Float>(0.5, -1)
        return (colour, mix2(.zero, hard, max(paved, yard)))
    }

    /// How far the ground is the town's, as its buildings go (`Backstreets.plot`): `town`, by its country's weight, in as far
    /// as the last lots stand; and `level`, by its steepness (1 − the normal's height), as far as the ground falls no more
    /// across a lot than one may (`blocks.fall`). Each is one or the other in a ragged edge (`ragged`, a noise of ±1), never
    /// halfway for long: halfway between paving and grass is drawn as a road's gravel shoulder.
    public func built(weight: Float, slope: Float, ragged: Float = 0) -> (town: Float, level: Float) {
        let town = sstep(Self.builtFrom - 0.02, Self.builtFrom + 0.02, weight + ragged * 0.05)
        guard let steep else { return (town, 1) }
        return (town, 1 - sstep(steep * 0.92, steep * 1.08, slope * (1 + ragged * 0.3)))
    }

    /// The weight of its country from which a town is built on.
    public static let builtFrom: Float = 0.6
}

/// The towns' books as the world reads them: a map's own villages.json, else the base's houses.json.
enum BackstreetBooks {
    private static let cache = LockedBox<[String: [String: BackstreetPlan]]>([:])

    private static let base: [String: BackstreetPlan] = {
        guard let url = Bundle.main.url(forResource: "houses", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "houses", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? VillageBook.read(data))?.backstreets ?? [:]
    }()

    /// The map's own plan for each country it gives one for, over the base's. (Only its own on an added map of a real place,
    /// map.json's `world.geo`: its streets and buildings are the ones that are there, as `bikar map from-gpx` places them.)
    static func plans(_ design: RouteDesign) -> [String: BackstreetPlan] {
        let own = own(design)
        return design.dataFile == nil && design.geoOrigin != nil ? own : base.merging(own) { $1 }
    }

    private static func own(_ design: RouteDesign) -> [String: BackstreetPlan] {
        let url: URL?, key: String?
        if let dir = MapFolders.installed(design.id) {
            // (Not kept: the map may be the working copy Bikar Maps is editing.)
            url = dir.appendingPathComponent("villages.json")
            key = nil
        } else if let data = design.dataFile, ModelNames.isValid(data) {
            url = Bundle.main.url(forResource: "villages", withExtension: "json", subdirectory: "Maps/" + data)
            key = data
        } else {
            return [:]
        }
        if let key, let hit = cache.withLock({ $0[key] }) { return hit }
        let read = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? VillageBook.read($0) }?.backstreets ?? [:]
        if let key { cache.withLock { $0[key] = read } }
        return read
    }
}
