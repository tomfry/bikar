import Foundation
import simd
import BikarCore
import BikarModelKit

/// The town behind its ridden roads: the buildings on the blocks between its back streets, and the trees along their
/// pavements (villages.json's `backstreets`: `BackstreetPlan`, laid out by `BackstreetGrid`). The roadside's own row of
/// blocks (`RouteDressing.roadside`) stands along each road; these stand behind it, each in the same place on every
/// route. One plan a world, worked out block by block as it's asked for, from any thread: the road nearest a building
/// builds it with its chunk, the ground's scatter keeps its trees out of it, and the drawn map shows it. Nothing here
/// knows one map from another.
enum Backstreets {
    /// One building's plot.
    struct Lot: Sendable {
        var centre: SIMD2<Float>
        /// Half its width along its street and half its depth, and the street's direction.
        var half: SIMD2<Float>
        var along: SIMD2<Float>
        /// Which side of its street it stands on, going that way (1 right, −1 left): its front faces the other.
        var side: Float
        var height: Float
        /// The lowest and highest ground along its walls, as it's drawn.
        var low: Float
        var high: Float
        var seed: UInt32
        /// The road nearest it, and where along it: whose chunk builds it.
        var line: Int
        var s: Double

        /// Whether a point is within `margin` of its walls.
        func contains(_ p: SIMD2<Float>, margin: Float) -> Bool {
            let d = p - centre
            return abs(simd_dot(d, along)) < half.x + margin && abs(simd_dot(d, SIMD2(-along.y, along.x))) < half.y + margin
        }
    }

    /// How far from a road the town is built: what's further is beyond what a rider makes out between the buildings.
    static let reach: Float = 460

    private final class Town: @unchecked Sendable {
        let landmarks: [SIMD2<Float>]
        private let lock = NSLock()
        private var lots: [Int: [BackstreetGrid.Cell: [Lot]]] = [:]

        init(_ w: WorldModel) { landmarks = RoadsideScenes.landmarkSpots(w) }

        func lots(_ w: WorldModel, _ grid: BackstreetGrid, _ cell: BackstreetGrid.Cell) -> [Lot] {
            let country = grid.country.rawValue
            lock.lock()
            let hit = lots[country]?[cell]
            lock.unlock()
            if let hit { return hit }
            // (Outside the lock: two threads may work out the same block, to the same answer.)
            let made = Backstreets.plot(w, grid, cell, landmarks: landmarks)
            lock.lock()
            lots[country, default: [:]][cell] = made
            lock.unlock()
            return made
        }
    }

    private static let cache = LockedBox<(key: String, town: Town)?>(nil)

    private static func town(_ w: WorldModel) -> Town {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.town }
        let made = Town(w)
        return cache.withLock { hit in
            if let hit, hit.key == w.key { return hit.town }
            hit = (w.key, made)
            return made
        }
    }

    // MARK: Asking

    /// Whether something at `p` reaching `margin` round it would stand in one of the town's buildings.
    static func blocks(_ w: WorldModel, _ p: SIMD2<Float>, margin: Float) -> Bool {
        guard !w.backstreets.isEmpty else { return false }
        let weights = w.fields.sample(p).weights
        for grid in w.backstreets where grid.plan.blocks != nil && weights[grid.country.rawValue] > 0.3 {
            let town = town(w)
            // Its own block, and the ones its reach touches.
            var seen: [BackstreetGrid.Cell] = []
            for q in [p, p + SIMD2(margin, 0), p - SIMD2(margin, 0), p + SIMD2(0, margin), p - SIMD2(0, margin)] {
                let cell = grid.cell(at: q).cell
                guard !seen.contains(cell) else { continue }
                seen.append(cell)
                if town.lots(w, grid, cell).contains(where: { $0.contains(p, margin: margin) }) { return true }
            }
        }
        return false
    }

    /// How thickly the ground's scatter grows a town's trees at a point: a park's in its parks, none on its streets and
    /// yards, and past its edge or on slopes too steep to build on (`BackstreetGrid.built`) as the farmland grows (`open`).
    /// Nil away from a town, or in one without a plan of its own.
    static func density(_ w: WorldModel, _ p: SIMD2<Float>, _ weights: BiomeMix, slope: Float, open: Float) -> Float? {
        guard weights[Biome.city.rawValue] > 0.02, let grid = w.backstreets(.city) else { return nil }
        let built = grid.built(weight: weights[Biome.city.rawValue], slope: slope)
        return mix(open, grid.inPark(p) ? Float(grid.plan.parkTrees) : 0, built.town * built.level)
    }

    /// Every building of a country's towns, for the drawn map.
    static func all(_ w: WorldModel, _ country: Biome) -> [Lot] {
        guard let grid = w.backstreets(country), grid.plan.blocks != nil else { return [] }
        let town = town(w)
        var seen = Set<BackstreetGrid.Cell>(), out: [Lot] = []
        for region in w.regions where region.biome == country {
            for cell in grid.cells(near: region.centre, within: region.radius * 1.4) where seen.insert(cell).inserted {
                out += town.lots(w, grid, cell)
            }
        }
        return out
    }

    /// The buildings on one of a town's blocks.
    static func lots(_ w: WorldModel, _ grid: BackstreetGrid, _ cell: BackstreetGrid.Cell) -> [Lot] { town(w).lots(w, grid, cell) }

    // MARK: Laying it out

    /// The buildings on one block: a row along each of two facing streets, each plot's dice its own, so one that finds no
    /// room changes none of the others.
    private static func plot(_ w: WorldModel, _ grid: BackstreetGrid, _ cell: BackstreetGrid.Cell, landmarks: [SIMD2<Float>]) -> [Lot] {
        guard let b = grid.plan.blocks, !grid.isPark(cell) else { return [] }
        let country = grid.country.rawValue
        let middle = grid.point(cell)
        guard w.fields.sample(middle).weights[country] > 0.45 else { return [] }
        let hw = RouteMap.halfWidth
        // How closely it's built up here.
        let size = Float(grid.plan.block) / Float(b.clumps)
        var thick = sstep(-0.1, 0.3, Noise.fbm(Float(cell.i) * size, Float(cell.j) * size, 0xB10D, octaves: 2))
        if b.centre > 0, landmarks.contains(where: { simd_distance($0, middle) < Float(b.centre) }) { thick = 1 }
        let share = mix(Float(b.share.lowerBound), Float(b.share.upperBound), thick)
        let inside = Float(grid.plan.block / 2 - grid.plan.street / 2 - (grid.plan.ground?.walk ?? 2))
        // Half the blocks face the plan's streets one way, half the other.
        let turned = cell.seed & 0x10000 != 0
        let along = turned ? grid.across : grid.along
        let ground = Landmarks.CityBuild.DrawnGround(w)
        let water = w.waterLevel ?? -100_000
        var out: [Lot] = []
        for (row, sign) in [Float(-1), 1].enumerated() {
            var rng = SeededRNG(seed: UInt64(cell.seed) &* 31 &+ UInt64(row))
            func roll(_ r: ClosedRange<Double>) -> Float { Float.random(in: Float(r.lowerBound)...Float(r.upperBound), using: &rng) }
            var at = -inside
            while true {
                let width = roll(b.width), depth = roll(b.depth), gap = Float.random(in: 1...5, using: &rng)
                let stands = Float.random(in: 0..<1, using: &rng) < share
                let tall = Float.random(in: 0..<1, using: &rng) < Float(b.tall) * thick
                let height = tall ? roll(b.height.upperBound...b.tallest) : roll(b.height) * mix(0.75, 1, thick)
                let seed = UInt32(truncatingIfNeeded: rng.next())
                guard at + width <= inside else { break }
                let u = at + width / 2, v = sign * (inside - depth / 2)
                at += width + gap
                guard stands else { continue }
                let centre = grid.point(cell, turned ? SIMD2(-v, u) : SIMD2(u, v))
                let half = SIMD2(width, depth) / 2
                let deep = SIMD2(-along.y, along.x)
                let ring = [centre - along * half.x - deep * half.y, centre + along * half.x - deep * half.y,
                            centre + along * half.x + deep * half.y, centre - along * half.x + deep * half.y]
                let radius = simd_length(half)
                guard ring.allSatisfy({ w.fields.sample($0).weights[country] > 0.6 }),
                      let road = w.index.nearest(centre, within: reach), road.dist > hw + Float(b.clear) + half.y else { continue }
                // Behind every road's own row and its race's furniture, by its corners and the middles of its walls.
                let edge = ring + ring.indices.map { (ring[$0] + ring[($0 + 1) % 4]) / 2 }
                guard !edge.contains(where: { w.index.nearest($0, within: hw + Float(b.clear)) != nil }) else { continue }
                // Dry land, clear of the lakes, the spans, the villages (a working quay is part of its town) and the landmarks.
                let quay = w.village(at: centre)
                if let quay, !RouteDressing.isQuay(w, quay.village) { continue }
                guard w.shoreDistance(centre, limit: radius + 60) > radius + (quay == nil ? 10 : 36), !w.inSpan(centre, within: radius + 24),
                      w.gridRiver?.holds(centre, margin: radius + 8) != true,
                      w.lakes.isEmpty || (!w.lakes.contains(centre) && w.lakes.signedDistance(centre, band: radius + 12) > radius + 8),
                      !landmarks.contains(where: { simd_distance($0, centre) < radius + 80 }) else { continue }
                // … and of what the map places, its roadside's scenes and the race's band.
                let placed = MapPlacements.plan(w), zones = RaceZones.of(w)
                guard !(edge + [centre]).contains(where: { placed.clears($0) || RoadsideScenes.blocks(w, $0, margin: 3) || zones.blocks(w, $0, radius: 1) }) else { continue }
                let lot = ground.along(ring)
                guard lot.high - lot.low <= Float(b.fall), lot.low > water + 0.8 else { continue }
                out.append(Lot(centre: centre, half: half, along: along, side: -sign, height: height, low: lot.low, high: lot.high, seed: seed,
                               line: road.line, s: Double(road.s)))
            }
        }
        return out
    }

    // MARK: Building it

    /// Builds the town's buildings and street trees nearest road `road` from `a` to `b` (its chunk's stretch) into the chunk.
    static func dress(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, road: RouteDressing.Road, from a: Double, to b: Double) {
        guard !w.backstreets.isEmpty else { return }
        let kit = TownBlock.kit(w)
        lazy var ground = Landmarks.CityBuild.DrawnGround(w)
        let last = b >= road.line.length - 0.01
        func mine(_ line: Int, _ s: Double) -> Bool { line == road.id && s >= a && (s < b || last) }
        let middle = road.line.position((a + b) / 2)
        for grid in w.backstreets {
            // A look along the stretch first: most roads of most maps run nowhere near a town.
            let near = stride(from: a, through: b, by: 100).contains { s in
                let p = road.line.position(s), r = road.line.right(s) * reach * 0.7
                return [p, p + r, p - r].contains { w.fields.sample($0).weights[grid.country.rawValue] > 0.3 }
            }
            guard near else { continue }
            let town = town(w)
            for cell in grid.cells(near: middle, within: reach + Float(b - a) / 2 + Float(grid.plan.block)) {
                if let spec = grid.plan.blocks {
                    for lot in town.lots(w, grid, cell) where mine(lot.line, lot.s) { build(&ch, w, lot, spec, kit, ground) }
                }
                if let trees = grid.plan.trees { plant(&ch, w, grid, cell, trees, mine) }
            }
            // Its streets nearest the road, on the ground as it's drawn (BackstreetRibbons).
            if grid.plan.ground != nil {
                let line = stride(from: a, through: b, by: 25).map { road.line.position($0) }
                let close = ribbonReach + Float(grid.plan.block)
                let cells = grid.cells(near: middle, within: close + Float(b - a) / 2).filter { c in
                    let p = grid.point(c)
                    return line.contains { simd_distance_squared($0, p) < close * close }
                }
                ribbons(&ch, w, grid, cells, ground: ground, mine: mine)
            }
        }
    }

    /// One building, as the roadside's own blocks are built (`RouteDressing.building`): its walls down to the lowest ground
    /// along them, its rows of windows to the ground beside them, over a plain ground floor where the town isn't a lit one.
    private static func build(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ lot: Lot, _ spec: BackstreetPlan.Blocks, _ kit: CityLook?,
                              _ ground: Landmarks.CityBuild.DrawnGround) {
        var rng = SeededRNG(seed: UInt64(lot.seed))
        let base = SIMD3(lot.centre.x, lot.low - 0.5, lot.centre.y)
        let width = lot.half.x * 2, depth = lot.half.y * 2, height = lot.height + lot.high - lot.low + 0.5
        let yaw = yawFacing(lot.along)
        let lit = !spec.edges.isEmpty
        // A map's own town's colours, where it gives them; a lit town keeps its dark ones.
        let own = lit ? nil : HouseStyles.book(w.design)?.town?.colours
        let colours = own ?? spec.colours
        let tint = colours[Int.random(in: 0..<colours.count, using: &rng)]
        let pitched = lot.height < Float(spec.pitchedBelow) && Double.random(in: 0..<1, using: &rng) < spec.pitched
        let block = TownBlock(kit: lit ? nil : kit, ground: ground, low: lot.low, high: lot.high, hash: lot.seed)
        RouteDressing.building(&ch, base: base, width: width, depth: depth, height: height, yaw: yaw, tint: tint, facing: lot.side,
                               pitched: pitched, on: block, rng: &rng)
        ch.note(.oblong(.town, "building", base, SIMD3(depth, height, width), yaw: yaw))
        if lit {
            var colour = Atmosphere.lin(spec.edges[Int.random(in: 0..<spec.edges.count, using: &rng)], Float(spec.glow))
            if Double.random(in: 0..<1, using: &rng) < spec.heroes {
                // One of the few that lead: its light on the road too.
                // (Off the lit corners at its front, where it's seen to come from, not its middle.)
                let front = SIMD2(lot.along.y, -lot.along.x) * lot.side * lot.half.y
                for end: Float in [-1, 1] {
                    let p = front + lot.along * (lot.half.x * end)
                    ch.smears.append(NightSmear(at: base + SIMD3(p.x, min(height * 0.4, 6), p.y), colour: colour, half: 0.25, pull: 1.4))
                }
            } else {
                colour *= Float(spec.dim)
            }
            edges(&ch.glow, base: base, width: width, depth: depth, height: height, yaw: yaw, line: Float(spec.line), colour)
        }
    }

    /// A line of light up each corner of a building and round the top of its walls, just proud of them: 24 triangles.
    private static func edges(_ m: inout MeshData, base: SIMD3<Float>, width: Float, depth: Float, height: Float, yaw: Float, line: Float,
                              _ colour: SIMD3<Float>) {
        let cs = cos(yaw), sn = sin(yaw), out: Float = 0.06
        let hx = depth / 2 + out, hz = width / 2 + out
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        let corners = [p(-hx, 0, -hz), p(hx, 0, -hz), p(hx, 0, hz), p(-hx, 0, hz)]
        func strip(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ y0: Float, _ y1: Float) {
            let lo = SIMD3<Float>(0, y0, 0), hi = SIMD3<Float>(0, y1, 0)
            let i0 = m.vertex(a + lo, colour), i1 = m.vertex(b + lo, colour), i2 = m.vertex(a + hi, colour), i3 = m.vertex(b + hi, colour)
            m.quad(i0, i1, i2, i3)
        }
        for k in 0..<4 {
            let a = corners[k], b = corners[(k + 1) % 4]
            let d = simd_normalize(b - a) * line
            strip(a, a + d, 0, height - line)
            strip(b - d, b, 0, height - line)
            strip(a, b, height - line, height)
        }
    }

    private static let trees = LockedBox<[String: (far: MeshData, distant: MeshData, sways: Bool)]>([:])

    /// A street tree's lighter versions, each one mesh.
    private static func tree(_ ref: String) -> (far: MeshData, distant: MeshData, sways: Bool)? {
        if let hit = trees.withLock({ $0[ref] }) { return hit }
        guard let far = ModelLibrary.model(ref, exactly: .far) ?? ModelLibrary.model(ref) else { return nil }
        let made = (far: far.merged, distant: (ModelLibrary.model(ref, exactly: .distant) ?? far).merged, sways: far.sways)
        trees.withLock { $0[ref] = made }
        return made
    }

    /// The street trees along two of a block's pavements, in their lighter versions: nobody rides within 40 m of one.
    private static func plant(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ grid: BackstreetGrid, _ cell: BackstreetGrid.Cell,
                              _ trees: BackstreetPlan.Trees, _ mine: (Int, Double) -> Bool) {
        let country = grid.country.rawValue
        guard w.fields.sample(grid.point(cell)).weights[country] > 0.5 else { return }
        let hw = RouteMap.halfWidth
        let kerb = Float(grid.plan.block / 2 - grid.plan.street / 2) - 0.9
        let ref = trees.model.contains(":") ? trees.model : (MapPlacements.library(w.design) ?? "base") + ":" + trees.model
        guard let (far, distant, sways) = tree(ref) else { return }
        let water = w.waterLevel ?? -100_000
        for (side, sign) in [Float(-1), 1].enumerated() {
            var u = -kerb + Float(trees.every) / 2, k: Int32 = 0
            while u < kerb {
                defer { u += Float(trees.every); k += 1 }
                let h = Noise.hash(Int32(side), k, cell.seed)
                // One in five has gone.
                guard h % 5 != 0 else { continue }
                let p = grid.point(cell, SIMD2(u, sign * kerb))
                guard let road = w.index.nearest(p, within: reach), road.dist > hw + 40, mine(road.line, Double(road.s)),
                      w.fields.sample(p).weights[country] > 0.6, w.village(at: p).map({ RouteDressing.isQuay(w, $0.village) }) ?? true,
                      w.shoreDistance(p, limit: 30) > 12, !w.inSpan(p, within: 20), !MapPlacements.plan(w).clears(p),
                      w.lakes.isEmpty || w.lakes.signedDistance(p, band: 8) > 4 else { continue }
                let y = w.ground(p.x, p.y).h
                guard y > water + 0.8 else { continue }
                let r = Float((h >> 8) & 0xFF) / 255
                let scale = mix(Float(trees.size.lowerBound), Float(trees.size.upperBound), r)
                let mesh = road.dist < 110 ? far : distant
                let t = simd_float4x4.place(SIMD3(p.x, y - 0.2, p.y), yaw: r * 6.28, scale: scale)
                let shade = SIMD3<Float>(repeating: 0.88 + 0.24 * Float((h >> 16) & 0xFF) / 255)
                if sways { ch.animated.append(mesh, t, tint: shade, phase: r * 7.3) } else { ch.props.append(mesh, t, tint: shade) }
            }
        }
    }
}
