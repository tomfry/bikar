import Foundation
import simd
import BikarCore

/// What the ground's colours are made from (`WorldModel.groundLook`): the country's own (Base/country.json), where bare
/// rock breaks out of it, and the parts of the look that aren't one country's: a real city's ground, and a village's
/// paved heart.
enum CountryLook {
    /// Bikar's own colours of the country, read once.
    static let base: CountryBook = {
        guard let data = book("country.json") else {
            print("[country] no country.json in \(BaseFolder.name)")
            return CountryBook()
        }
        do { return try CountryBook.read(data) } catch {
            print("[country] country.json: \(error)")
            return CountryBook()
        }
    }()

    /// The steepness (1 − the normal's height: 0 level, 1 sheer) over which the ground turns to its country's rock.
    struct RockSlopes: Sendable, Equatable {
        var lo: Float
        var hi: Float
        /// From degrees as drawn, blending in over `blend` degrees either side.
        init(from: Double, blend: Double) {
            func steep(_ degrees: Double) -> Float { Float(1 - cos(min(max(degrees, 0), 90) * .pi / 180)) }
            lo = steep(from - blend)
            hi = max(steep(from + blend), lo + 0.01)
        }
    }

    /// Where a world's ground turns to rock: where its rock photograph takes over (theme.json's `ground.kinds.rock`, the
    /// map's own or Bikar's), or the second of a map's own `ground.layers`, so picture and colour change together. Nil
    /// on a ground of blocks or with one texture all over: each country's plain threshold.
    static func rockSlopes(_ theme: MapTheme?) -> RockSlopes? {
        if theme?.ground.blocks != nil || theme?.ground.texture != nil { return nil }
        if let layers = theme?.ground.layers {
            guard layers.count > 1 else { return nil }
            return RockSlopes(from: layers[1].from, blend: layers[1].blend)
        }
        if let rock = theme?.ground.kinds?.looks[.rock] { return RockSlopes(from: rock.from, blend: rock.blend) }
        return baseRock
    }

    /// Bikar's own rock's (Base/theme.json).
    private static let baseRock: RockSlopes = {
        let plain = GroundKinds.Look(pictures: [])
        guard let data = book("theme.json"), let res = Bundle.main.resourceURL else { return RockSlopes(from: plain.from, blend: plain.blend) }
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: res.appendingPathComponent(BaseFolder.textures).path)) ?? [])
        let rock = MapTheme.read(data, textures: names, path: "Base/theme.json").0?.ground.kinds?.looks[.rock] ?? plain
        return RockSlopes(from: rock.from, blend: rock.blend)
    }()

    private static func book(_ file: String) -> Data? {
        Bundle.main.resourceURL.flatMap { try? Data(contentsOf: BaseFolder.book(file, in: $0)) }
    }
}

extension WorldModel {
    /// How much of the ground is its country's bare rock, 0–1, at a steepness: eased in over the rock photograph's own
    /// range, its edge broken by the noise `n` (0–1); on a ground without photographs of its own, all or nothing at `plain`.
    @inline(__always) func rockiness(_ slope: Float, _ n: Float, plain: Float) -> Float {
        guard let r = rockSlopes else { return slope > plain ? 1 : 0 }
        return sstep(r.lo, r.hi, slope + (n - 0.5) * 0.06)
    }

    /// How much of the ground at `p` is a village's paved heart, 0–1: from the road to the doors either side, in the
    /// villages that have a cobbled square, out to where the gardens start. (A town's streets have pavements of their
    /// own, and a desert's or another world's villages stand on their own dust.)
    func villagePaving(_ g: Ground, _ p: SIMD2<Float>) -> Float {
        let hw = RouteMap.halfWidth
        guard g.roadDist < hw + 10, !groundTextured, blocks == nil, g.h > (waterLevel ?? -10_000) + 0.3,
              let hit = land?.village(at: p), hit.t < 0.5, hit.village.square != nil else { return 0 }
        switch dominant(g.weights) {
        case .city, .grid, .mars, .desert: return 0
        default: return (1 - sstep(0.4, 0.5, hit.t)) * (1 - sstep(hw + 7, hw + 10, g.roadDist))
        }
    }

    // MARK: A real city's ground

    /// The ground of a real city at a point off the road you ride: its streets' tarmac, its parks and gardens, pavement
    /// along the streets, worn asphalt across its yards and car parks, and, where the data has nothing standing, rough
    /// ground rather than a plain of paving. `streets`: whether the streets' tarmac shows.
    func cityLook(_ city: CityWorld, _ p: SIMD2<Float>, footprint: Float, streets: Bool = true) -> (colour: SIMD3<Float>, surface: SIMD2<Float>) {
        let c = country, x = p.x, z = p.y
        let paved = SIMD2<Float>(0.5, -1)
        let n = Noise.gradient(x / 23, z / 23, seed &+ 311) * 0.5 + 0.5
        let street = city.streets.nearest(p, within: 14)
        if streets, let street, street.dist < street.halfWidth {
            // A real street: tarmac, a shade lighter than the road you ride.
            return (c.cityStreet.at(n), paved)
        }
        let parkland = city.inParkland(p)
        if parkland || city.greens.contains(p) || city.islands.contains(p) {
            let drift = Noise.gradient(x / 61, z / 61, seed &+ 523) * 0.5 + 0.5
            if !parkland {
                // Mown grass, gone to straw in broad patches where it dries out first.
                let dry = sstep(0.5, 0.85, drift) * 0.35
                return (mix3(c.cityLawn.at(n), c.cityLawnDry.at(n), dry), SIMD2(dry * 0.2, 0))
            }
            // Open parkland: rough grass, paler and tawnier than a lawn, and the bracken in dull drifts across it, the grass
            // showing through.
            let bracken = min(max((drift - 0.58) * 5, 0), 0.7)
            // (The noise keeps near its middle, so it's stretched to reach the green and the straw at either end.)
            return (mix3(c.cityParkland.at(sstep(0.28, 0.72, n * 0.7 + drift * 0.3)), c.cityBracken.at(n), bracken),
                    mix2(SIMD2(0.08 + drift * 0.1, 0), SIMD2(0.3, 0.6), bracken))
        }
        // How far behind the street's edge, and what the land is behind its pavement.
        let behind = street.map { $0.dist - $0.halfWidth } ?? 99
        let patch = Noise.gradient(x / 7, z / 7, seed &+ 977) * 0.5 + 0.5
        let land = cityLand(city, p, behind: behind)
        if land == .garden {
            // Round the houses we have: front gardens, and the back gardens between the rows of houses, lawns and beds and
            // the odd paved yard.
            let yard: Float = patch > 0.78 ? 0.7 : 0
            return (mix3(c.cityGarden.at(n * 0.6 + patch * 0.4), c.cityYard.at(n), yard), mix2(.zero, paved, yard))
        }
        var col: SIMD3<Float>, surf = paved
        switch land {
        case .rough, .waste:
            // Tired grass, scrub in dark lines through it, and (on land that's lived on) yards between.
            let coarse = Noise.gradient(x / 19, z / 19, seed &+ 1201)
            let fine = 1 - sstep(8, 24, footprint)
            let hedge = (1 - sstep(0.05, 0.2, abs(coarse))) * 0.65 * fine + 0.15 * (1 - fine)
            let yard = land == .rough ? sstep(0.58, 0.7, Noise.gradient(x / 12, z / 12, seed &+ 1217) * 0.5 + 0.5) * 0.75 : 0
            col = mix3(mix3(c.cityRough.at(n * 0.5 + patch * 0.5), c.cityHedge.at(n), hedge), c.cityYard.at(patch), yard)
            surf = mix2(mix2(SIMD2(0.12, 0), SIMD2(0.1, 0.7), hedge), paved, yard)
        case .asphalt:
            // Patched and stained a few metres at a time, and weeds coming through in places.
            let weeds = sstep(0.62, 0.8, n) * sstep(0.5, 0.75, patch) * 0.45
            col = mix3(c.cityAsphalt.at(n * 0.45 + patch * 0.55), c.cityRough.at(n), weeds)
            surf = mix2(paved, SIMD2(0.12, 0), weeds)
        default:
            col = c.cityYard.at(n * 0.5 + patch * 0.5)
        }
        // The pavement along every street, and its kerb line.
        let pavement = 1 - sstep(3.5, 5.5, behind)
        if pavement > 0 {
            var slabs = c.cityPavement.at(n)
            if behind < 0.6 { slabs = mix3(slabs, c.cityKerb.at(n), 0.5) }
            col = mix3(col, slabs, pavement)
            surf = mix2(surf, paved, pavement)
        }
        return (col, surf)
    }

    /// What a real city's land is behind its pavements: a garden (residential land round a house we know), rough
    /// ground (residential land with no house we know), a yard (by a building), asphalt (paved land away from them) or
    /// waste (land the data says nothing of, away from every street and building).
    enum CityLand { case garden, rough, yard, asphalt, waste }

    private func cityLand(_ city: CityWorld, _ p: SIMD2<Float>, behind: Float) -> CityLand {
        if city.paved.contains(p) { return city.builtGround.contains(p) ? .yard : .asphalt }
        if city.gardens.contains(p) {
            if behind > 2.6, city.houseGround.contains(p) { return .garden }
            return city.houseGround.contains(p) ? .yard : .rough
        }
        return behind < 12 || city.builtGround.contains(p) ? .yard : .waste
    }

    /// Whether the ground at `p` is a real city's rough ground, clear of its streets, where the odd tree and bush grows by
    /// itself (`TileBuilder.scatter`).
    public func isRoughCityGround(_ p: SIMD2<Float>) -> Bool {
        guard let city, !city.greens.contains(p), !city.islands.contains(p), !city.inParkland(p) else { return false }
        let behind = city.streets.nearest(p, within: 14).map { $0.dist - $0.halfWidth } ?? 99
        guard behind > 6 else { return false }
        let land = cityLand(city, p, behind: behind)
        return land == .rough || land == .waste
    }
}
