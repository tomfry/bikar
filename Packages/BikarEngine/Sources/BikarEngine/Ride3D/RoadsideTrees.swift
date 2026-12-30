import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// The trees along farmland's and the mountains' roads, and where the woods may come up to one.
///
/// The roadside dressing builds a cottage or a chalet there now and then, up to 46 m out, wherever its chunk's dice
/// fall, so the ground's own scatter can't know where they'll be and keeps its trees out of that strip altogether.
/// These trees are the other way round: where they stand follows from the world alone (`spots`), the same whichever
/// tile asks, and it's the houses that find somewhere else (`takes`, from `RouteDressing.roomFor`). A house keeps out
/// of a wood's plots too, so the woods grow on through the strip to the verge.
///
/// They stand as a farmer leaves them: runs of one kind along the road (`row`), and the odd tree out in the fields.
enum RoadsideTrees {
    /// How far out from the road's middle its houses may stand.
    static let strip = RouteMap.halfWidth + 46

    /// The nearest road's place beside a spot: which road, how far along it, which side (1 right, −1 left) and how far
    /// beyond its edge.
    struct Beside {
        let road: RouteDressing.Road
        let s: Double
        let side: Float
        let out: Float
    }

    static func beside(_ w: WorldModel, _ p: SIMD2<Float>, within: Float = strip + 2) -> Beside? {
        guard let hit = w.index.nearest(p, within: within), let road = RouteDressing.road(w, line: hit.line) else { return nil }
        return Beside(road: road, s: Double(hit.s), side: hit.side < 0 ? -1 : 1, out: hit.dist - RouteMap.halfWidth)
    }

    // MARK: Where the scatter and the woods keep clear

    /// Whether nothing taller than a bush may grow at `p`, for the houses' sake: in a village within reach of its streets
    /// (the ground behind them grows as its country does, thinner near the middle: gardens and orchards), and in the strip
    /// along a road through country with houses of its own, but for a wood.
    static func keepsClear(_ w: WorldModel, _ p: SIMD2<Float>, roadDist: Float, _ wts: BiomeMix) -> Bool {
        guard w.land != nil else { return false }
        let country = wts[Biome.village.rawValue] + wts[Biome.alpine.rawValue] + wts[Biome.snow.rawValue]
        guard RaceZones.enabled else {
            if let hit = w.village(at: p), hit.t < 0.85 { return true }
            return country > 0.3 && roadDist < strip
        }
        if onSetPiece(w, p) { return true }
        // Nor just outside one, where its last houses' backs reach.
        if roadDist < RouteMap.halfWidth + 42, w.nearVillage(p, margin: 26) { return true }
        if let hit = w.village(at: p) {
            // A working quay is a town: its blocks stand well back from the road.
            if simd_distance(p, hit.village.centre) < 60 || quay(w, hit.village) { return true }
            if roadDist < (hit.t < 0.75 ? RouteMap.halfWidth + 40 : strip) { return true }
            if hit.t < 0.6, Noise.cell(Int32(p.x.rounded(.down)), Int32(p.y.rounded(.down)), w.seed &+ 0x6A2D) > 0.55 { return true }
        }
        guard roadDist < strip, country + wts[Biome.city.rawValue] > 0.3 else { return false }
        guard wts[Biome.city.rawValue] < 0.1, grown(w, p, wts), let b = beside(w, p) else { return true }
        return b.out < (b.side < 0 ? 9 : 4.5) || hamlet(w, b) || setPiece(w, p, b)
    }

    private static let quays = LockedBox<(key: String, known: [String: Bool])>(("", [:]))

    /// `RouteDressing.isQuay`, asked once for each village of a world: every tree near one asks, and a map without a
    /// villages.json looks for the file each time.
    private static func quay(_ w: WorldModel, _ village: TerrainWorld.Village) -> Bool {
        let key = w.key, name = village.name
        if let hit = quays.withLock({ $0.key == key ? $0.known[name] : nil }) { return hit }
        let working = RouteDressing.isQuay(w, village)
        quays.withLock {
            if $0.key != key { $0 = (key, [:]) }
            $0.known[name] = working
        }
        return working
    }

    /// Whether the ground at `p` is a wood's, where no house stands: the forest's own, or a farm's wood.
    static func wood(_ w: WorldModel, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Bool {
        wts[Biome.forest.rawValue] > 0.5 || (wts[Biome.village.rawValue] > 0.4 && w.fieldPlot(p.x, p.y).crop == .wood)
    }

    /// The same, or a planted field's (an olive grove, a vineyard), whose rows come down to the road as a wood does.
    static func grown(_ w: WorldModel, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Bool {
        if wts[Biome.forest.rawValue] > 0.5 { return true }
        guard wts[Biome.village.rawValue] > 0.4 else { return false }
        let crop = w.fieldPlot(p.x, p.y).crop
        return crop == .wood || (inRows(crop) && Forests.planted(w) != nil)
    }

    /// Whether a crop is one that's planted in rows (`Forests.plantRows`).
    static func inRows(_ crop: WorldModel.Crop) -> Bool { crop == .olives || crop == .vineyard }

    /// Whether the road there runs through one of its hamlets (`RouteDressing.inVillage`), whose cottages stand in a row
    /// close behind the kerb.
    private static func hamlet(_ w: WorldModel, _ b: Beside) -> Bool {
        guard RouteDressing.inVillage(w, b.road.id, max(b.s - 20, 0)) || RouteDressing.inVillage(w, b.road.id, b.s + 20) else { return false }
        return w.dominant(w.biomeWeights(line: b.road.id, s: b.s)) == .village
    }

    /// Whether the spot is on the ground of something the roadside builds at set places along farmland's roads (a vineyard,
    /// a hay meadow, a windmill), or under an avalanche gallery's roof.
    private static func setPiece(_ w: WorldModel, _ p: SIMD2<Float>, _ b: Beside) -> Bool {
        switch w.dominant(w.biomeWeights(line: b.road.id, s: b.s)) {
        case .village:
            func along(_ period: Double, _ phase: Double) -> Double {
                let m = (b.s - phase).truncatingRemainder(dividingBy: period)
                return m > period / 2 ? m - period : (m < -period / 2 ? m + period : m)
            }
            let vines = along(700, 350)
            if vines > -14, vines < 32, b.out > 3, b.side == ((Int((b.s - vines) / 700) + b.road.id) % 2 == 0 ? -1 : 1),
               Forests.planted(w) == nil { return true }
            let hay = along(900, 120)
            if abs(hay) < 37, b.out > 10, b.side == ((Int((b.s - hay) / 900) + b.road.id) % 2 == 0 ? 1 : -1) {
                // (No bale lies in a grove or a vineyard: its rows run on.)
                return !(inRows(w.fieldPlot(p.x, p.y).crop) && Forests.planted(w) != nil)
            }
            return b.side > 0 && b.out > 40 && abs(along(2300, 1500)) < 14
        case .alpine, .snow:
            return gallery(w, b.road, b.s - 12) || gallery(w, b.road, b.s + 12)
        default:
            return false
        }
    }

    private static let galleries = LockedBox<(key: String, known: [SIMD2<Int32>: Bool])>(("", [:]))

    /// Whether the road is under a gallery at `s`, worked out once for each of the lengths they're built in.
    private static func gallery(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double) -> Bool {
        guard s >= 0 else { return false }
        let k = SIMD2(Int32(road.id), Int32(s / RouteDressing.Galleries.window))
        let key = w.key
        if let hit = galleries.withLock({ $0.key == key ? $0.known[k] : nil }) { return hit }
        let under = RouteDressing.Galleries(w, road, s, s).side(s) != nil
        galleries.withLock {
            if $0.key != key { $0 = (key, [:]) }
            $0.known[k] = under
        }
        return under
    }

    /// Whether a spot beside the road (within a couple of metres of its edge) is under an avalanche gallery's roof, on its
    /// floor or in its wall: nothing grows there, however short.
    static func inGallery(_ w: WorldModel, _ p: SIMD2<Float>) -> Bool {
        guard let hit = w.index.nearest(p, within: RouteMap.halfWidth + 2), let road = RouteDressing.road(w, line: hit.line) else { return false }
        // (A hand's breadth either way: a spot right at its mouth is in it.)
        return gallery(w, road, Double(hit.s) - 0.25) || gallery(w, road, Double(hit.s) + 0.25)
    }

    // MARK: The trees

    struct Spot: Sendable {
        let at: SIMD2<Float>
        let kind: PropKit.Kind
        /// Dice of its own, 0–1.
        let size: Float
        let roll: Float
        let turn: Float
    }

    /// The squares the trees are worked out in.
    static let cell: Float = 24
    /// Along a run by the road, metres from one tree to the next; and the lengths of road that have a run or don't.
    private static let gap = 11.0
    private static let length = 200.0

    /// Every tree standing in the squares from `lo` to `hi` (metres; whole squares).
    static func spots(_ w: WorldModel, from lo: SIMD2<Float>, to hi: SIMD2<Float>, roads: [RouteDressing.Road]) -> [Spot] {
        guard RaceZones.enabled, w.land != nil, w.blocks == nil, w.city == nil else { return [] }
        var out: [Spot] = []
        for cj in Int32((lo.y / cell).rounded(.down))...Int32((hi.y / cell).rounded(.up)) - 1 {
            for ci in Int32((lo.x / cell).rounded(.down))...Int32((hi.x / cell).rounded(.up)) - 1 { square(w, ci, cj, roads, into: &out) }
        }
        return out
    }

    private static func square(_ w: WorldModel, _ ci: Int32, _ cj: Int32, _ roads: [RouteDressing.Road], into out: inout [Spot]) {
        let seed = w.seed &+ 0x7EE5
        let corner = SIMD2(Float(ci), Float(cj)) * cell
        // (A square's corner is 17 m from its middle.)
        guard let near = beside(w, corner + cell / 2, within: strip + 17) else { return }
        let biome = w.dominant(w.biomeWeights(line: near.road.id, s: near.s))
        guard [.village, .alpine, .snow].contains(biome) else { return }
        func roll(_ a: Int32, _ b: Int32, _ salt: UInt32) -> Float { Float(Noise.hash(a, b, seed &+ salt) & 0xFFFF) / 65536 }

        // The runs along the road: whichever of their trees fall in this square.
        if near.out < 30 {
            let id = Int32(near.road.id)
            let first = Int(((near.s - 20) / gap).rounded(.up)), last = Int(((near.s + 20) / gap).rounded(.down))
            for k in first...max(first, last) {
                let s = Double(k) * gap
                guard s > 20, s < near.road.line.length - 20 else { continue }
                let stretch = Int32(s / length)
                // Half the lengths have one: where in the length it starts and ends, which side, and what it's of.
                guard roll(id, stretch, 1) < 0.5 else { continue }
                let from = Double(roll(id, stretch, 2)) * 70, to = from + 60 + Double(roll(id, stretch, 3)) * 120
                let along = s - Double(stretch) * length
                guard along >= from, along <= to else { continue }
                let sides = roll(id, stretch, 4)
                for side: Float in [-1, 1] where sides < 0.25 || (sides < 0.65 ? side > 0 : side < 0) {
                    let n = Int32(k) &* 2 &+ (side > 0 ? 1 : 0)
                    // One in eight has gone.
                    guard roll(id, n, 5) > 0.12 else { continue }
                    let at = s + Double(roll(id, n, 6) - 0.5) * 4
                    // (Clear of the telegraph line on the left.)
                    let offset = RouteMap.halfWidth + (side < 0 ? 10.5 : 7) + roll(id, n, 7) * 1.5
                    let p = near.road.line.position(at) + near.road.line.right(at) * (side * offset)
                    guard p.x >= corner.x, p.x < corner.x + cell, p.y >= corner.y, p.y < corner.y + cell else { continue }
                    add(w, p, row: roll(id, stretch, 8), biome, roads, Noise.hash(id, n, seed &+ 9), into: &out)
                }
            }
        }
        // And out in the fields: one here and there, sometimes with another beside it.
        guard roll(ci, cj, 10) < 0.4 else { return }
        let p = corner + SIMD2(0.15 + 0.7 * roll(ci, cj, 11), 0.15 + 0.7 * roll(ci, cj, 12)) * cell
        add(w, p, row: nil, biome, roads, Noise.hash(ci, cj, seed &+ 13), into: &out)
        if roll(ci, cj, 14) < 0.35 {
            let a = roll(ci, cj, 15) * 2 * .pi
            let q = p + SIMD2(cos(a), sin(a)) * (5 + 3 * roll(ci, cj, 16))
            if q.x >= corner.x, q.x < corner.x + cell, q.y >= corner.y, q.y < corner.y + cell {
                add(w, q, row: nil, biome, roads, Noise.hash(ci, cj, seed &+ 17), into: &out)
            }
        }
    }

    /// Adds a tree at `p` if one may stand there: `row` is its run's own roll (what the run is of), nil out in a field.
    private static func add(_ w: WorldModel, _ p: SIMD2<Float>, row: Float?, _ biome: Biome, _ roads: [RouteDressing.Road], _ h: UInt32, into out: inout [Spot]) {
        guard let b = beside(w, p), b.out > (b.side < 0 ? 9.5 : (row == nil ? 8 : 6)), b.out < 46 else { return }
        let g = w.ground(p.x, p.y)
        let wts = g.weights
        guard wts[Biome.village.rawValue] + wts[Biome.alpine.rawValue] + wts[Biome.snow.rawValue] > 0.3,
              wts[Biome.city.rawValue] + wts[Biome.grid.rawValue] + wts[Biome.mars.rawValue] < 0.1,
              PlantCountry.dry(w, p, wts) == .green else { return }
        // Not above the trees' own limit, on the water, on a steep bank, or on anything built over the ground.
        guard g.h < w.snowline - 60, g.h > (w.waterLevel ?? -100_000) + 1.5, w.lakes.isEmpty || w.lakes.signedDistance(p, band: 6) > 4 else { return }
        let dx = (w.ground(p.x + 3, p.y).h - w.ground(p.x - 3, p.y).h) / 6, dz = (w.ground(p.x, p.y + 3).h - w.ground(p.x, p.y - 3).h) / 6
        guard 1 - 1 / (dx * dx + dz * dz + 1).squareRoot() < 0.35, !w.inTunnel(p, within: 14), !w.onDeck(p, within: 14),
              w.gridRiver?.holds(p, margin: 3) != true else { return }
        guard !w.nearVillage(p, margin: 25), !hamlet(w, b), !setPiece(w, p, b) else { return }
        // Round a hairpin the ground stays open, so a climb's next leg shows.
        let line = b.road.line
        guard simd_dot(line.direction(max(b.s - 18, 0)), line.direction(min(b.s + 18, line.length))) > 0.3 else { return }
        // A wood grows its own (`Forests`), and a planted plot has no tree in it.
        guard !wood(w, p, wts) else { return }
        if wts[Biome.village.rawValue] > 0.4 {
            let plot = w.fieldPlot(p.x, p.y)
            // (Nor a run of trees along the road in front of a grove or a vineyard: its own rows come down to the verge.)
            let rows = inRows(plot.crop)
            if row == nil ? plot.edge > 5 && (rows || [.lavender, .sunflowers].contains(plot.crop)) : plot.edge > 3 && rows && Forests.planted(w) != nil { return }
        }
        // Off everything already spoken for: a scene's ground, the race's band, what a map's placements keep clear, and
        // where a set piece stands.
        guard !RoadsideScenes.blocks(w, p, margin: 4), !RaceZones.of(w).blocks(w, p, radius: 1.2), !placed(w, p),
              !RouteDressing.inClearing(w, roads, p), !onSetPiece(w, p) else { return }
        // Nor in the way of a lake's view.
        if !w.lakes.isEmpty, let views = Forests.plan(w)?.views, views.share(p) < 0.5 { return }
        func dice(_ k: UInt32) -> Float { Float(Noise.hash(Int32(bitPattern: h), Int32(bitPattern: k), w.seed) & 0xFFFF) / 65536 }
        out.append(Spot(at: p, kind: kind(biome, w.flavour(p) ?? .temperate, y: g.h, snowline: w.snowline, row: row, dice(1)), size: dice(2), roll: dice(3), turn: dice(4) * 2 * .pi))
    }

    /// What stands there, by its country: a run is all of one kind.
    static func kind(_ b: Biome, _ flavour: TerrainWorld.Flavour, y: Float, snowline: Float, row: Float?, _ r: Float) -> PropKit.Kind {
        if b == .snow || (b == .alpine && (row ?? r) < PlantCountry.snowy(y, snowline: snowline)) { return .pineSnow }
        if b == .alpine || flavour == .alpine {
            let t = row ?? r
            return row != nil ? (t < 0.6 ? .birch : .fir) : (t < 0.4 ? .fir : (t < 0.7 ? .pine : .birch))
        }
        if flavour == .mediterranean {
            if let row { return row < 0.45 ? .cypress : (row < 0.75 ? .oak : .poplar) }
            return r < 0.45 ? .oak : (r < 0.75 ? .olive : (r < 0.9 ? .pine : .cypress))
        }
        if let row { return row < 0.35 ? .poplar : (row < 0.75 ? .oak : .birch) }
        return r < 0.65 ? .oak : (r < 0.8 ? .autumn : .birch)
    }

    /// What the roadside stands along a coast road at `p`: palms on the low ground by the sea, the scrub's own trees above it.
    static func coastal(_ w: WorldModel, _ p: SIMD2<Float>, roll: Float) -> PropKit.Kind {
        let g = w.ground(p.x, p.y)
        let low = g.h < (w.waterLevel ?? -100_000) + 25
        // (Without a sea at all it's the map's own coast country, and keeps its palms.)
        guard w.waterLevel != nil, !low || (w.hasSeaFloor && w.fields.sample(p).shore > 180) else { return .palm }
        if PlantCountry.dry(w, p, g.weights) != .green { return .bush }
        if w.flavour(p) == .mediterranean { return roll < 0.45 ? .olive : (roll < 0.75 ? .cypress : .bush) }
        return roll < 0.5 ? .pine : .bush
    }

    private static let copies = LockedBox<(key: String, cells: Set<SIMD2<Int32>>)?>(nil)

    /// Whether the map's own placements have something at `p`, or keep its ground clear.
    private static func placed(_ w: WorldModel, _ p: SIMD2<Float>) -> Bool {
        let plan = MapPlacements.plan(w)
        if plan.clears(p) { return true }
        guard !plan.copies.isEmpty else { return false }
        func cell(_ q: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((q.x / 10).rounded(.down)), Int32((q.y / 10).rounded(.down))) }
        let taken = copies.withLock { hit -> Set<SIMD2<Int32>> in
            if let hit, hit.key == w.key { return hit.cells }
            let made = Set(plan.copies.map { cell($0.at) })
            hit = (w.key, made)
            return made
        }
        let c = cell(p)
        for dj: Int32 in -1...1 { for di: Int32 in -1...1 where taken.contains(SIMD2(c.x + di, c.y + dj)) { return true } }
        return false
    }

    private static let pieces = LockedBox<(key: String, cells: Set<SIMD2<Int32>>)?>(nil)
    private static let pieceCell: Float = 4

    /// Whether one of the map's set pieces (its landmark book's `sites`: a chapel, a castle, a mill) stands at `p` or
    /// within a couple of metres of it. Worked out once a world, from the faces near the ground.
    static func onSetPiece(_ w: WorldModel, _ p: SIMD2<Float>) -> Bool {
        func cell(_ q: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((q.x / pieceCell).rounded(.down)), Int32((q.y / pieceCell).rounded(.down))) }
        let taken = pieces.withLock { hit -> Set<SIMD2<Int32>> in
            if let hit, hit.key == w.key { return hit.cells }
            var made = Set<SIMD2<Int32>>()
            for piece in SetPieces.plan(w).pieces {
                let t = piece.transform
                var meshes = [piece.kit.props, piece.kit.windows, piece.kit.water]
                meshes += piece.kit.textured.keys.sorted().compactMap { piece.kit.textured[$0] }
                for i in meshes.indices {
                    for k in meshes[i].positions.indices {
                        let q = t * SIMD4(meshes[i].positions[k], 1)
                        meshes[i].positions[k] = SIMD3(q.x, q.y, q.z)
                    }
                }
                for sq in KeepOut.squares(meshes, ground: { q in w.ground(q.x, q.y).h }) { made.insert(cell(sq.mid)) }
            }
            hit = (w.key, made)
            return made
        }
        guard !taken.isEmpty else { return false }
        for dy: Float in [-2, 2] { for dx: Float in [-2, 2] where taken.contains(cell(p + SIMD2(dx, dy))) { return true } }
        return false
    }

    // MARK: Growing them

    /// Stands a tile's trees on its ground (`TileBuilder.scatter`).
    static func plant(_ w: WorldModel, _ key: TileKey, lod: Int, ground g: Forests.TileGround, roads: [RouteDressing.Road], into out: inout TileBuilder.Output) {
        guard !roads.isEmpty, g.inner.contains(where: { $0.roadDist < strip }) else { return }
        let kit = MapPlants.kit(w)
        let lib = PropKit.library
        let config = Forests.config, sea = SeaViews.of(w)
        for spot in spots(w, from: key.origin, to: key.origin + SIMD2(repeating: key.size), roads: roads) {
            let s = g.sample(spot.at.x, spot.at.y)
            // Only the slim ones between a coast road and its sea: it shows between their trunks.
            if let sea, spot.kind != .palm, spot.kind != .cypress, sea.hides(w, spot.at, top: s.y + 5, roadDist: s.roadDist) { continue }
            var copy = ScatterTrees.grow(spot.kind, roll: spot.roll, size: spot.size, flavour: w.flavour(spot.at))
            let detail = ScatterTrees.detail(copy, roadDist: s.roadDist, lod: lod, config)
            let mesh: MeshData, sways: Bool
            if let own = kit?.kinds[spot.kind] {
                guard let own else { continue }
                mesh = own.mesh(detail)
                sways = own.sways
                copy = nil
            } else if let model = copy?.model {
                mesh = model.mesh(detail)
                sways = model.sways
            } else {
                mesh = TileBuilder.scattered(spot.kind, detail, lib)
                sways = PropKit.sways(spot.kind)
            }
            guard !mesh.isEmpty else { continue }
            let scale = copy?.scale ?? 1
            var t = simd_float4x4.place(SIMD3(spot.at.x, s.y - 0.25 * min(scale, 1), spot.at.y), yaw: spot.turn, scale: scale)
            let tint = PropKit.vary(spot.kind, &t, seed: spot.size) * (0.88 + spot.roll * 0.24)
            if sways { out.foliage.append(mesh, t, tint: tint, phase: spot.roll * 7.3) } else { out.props.append(mesh, t, tint: tint) }
            if out.footprints != nil, s.roadDist < RouteMap.halfWidth + 50 {
                out.footprints!.append(.round(.terrain, "\(spot.kind)", SIMD3(spot.at.x, s.y - 0.3, spot.at.y), radius: 0.35 * scale, height: 3))
            }
        }
    }

    // MARK: What the roadside's houses ask

    /// Whether the ground `f` would stand on is a tree's or a wood's: a house looks elsewhere, and so do the country's
    /// set pieces (a vineyard, a hay meadow's bales, a deer). A hamlet's cottages only have the trees beyond its ends to mind.
    static func takes(_ w: WorldModel, _ f: Footprint) -> Bool {
        let house = f.system == .town
        guard house || f.system == .country, RaceZones.enabled, w.land != nil, w.blocks == nil, w.city == nil else { return false }
        guard let b = beside(w, f.centre, within: strip + f.radius) else { return false }
        let reach = f.radius + 4
        let y = f.y0
        for spot in spots(w, from: f.centre - SIMD2(repeating: reach), to: f.centre + SIMD2(repeating: reach), roads: RouteDressing.roads(w))
        where f.overlaps(.round(.terrain, "tree", SIMD3(spot.at.x, y, spot.at.y), radius: house ? 3 : 0.8, height: max(f.y1 - y, 0.5))) { return true }
        guard house else {
            // Nor a set piece in the olives or the vines (bales belong in a hay meadow).
            let wts = w.ground(f.centre.x, f.centre.y).weights
            return f.kind != "vines" && wts[Biome.village.rawValue] > 0.4 && [.olives, .vineyard].contains(w.fieldPlot(f.centre.x, f.centre.y).crop)
        }
        let edge = f.corners.map { $0 + simd_normalize($0 - f.centre) * 4 }
        let around = [f.centre] + edge + edge.indices.map { (edge[$0] + edge[($0 + 1) % edge.count]) / 2 }
        // A hamlet's end cottages: not where the wood beyond may grow.
        if hamlet(w, b) {
            return around.contains { q in
                let g = w.ground(q.x, q.y)
                return grown(w, q, g.weights) && !keepsClear(w, q, roadDist: g.roadDist, g.weights)
            }
        }
        // A farm's fields: not in its wood, its olives or its vines, nor across a hedge.
        if around.contains(where: { grown(w, $0, w.ground($0.x, $0.y).weights) }) { return true }
        guard w.ground(f.centre.x, f.centre.y).weights[Biome.village.rawValue] > 0.4 else { return false }
        let plot = w.fieldPlot(f.centre.x, f.centre.y)
        return plot.hedge && plot.edge < max(f.half.x, f.half.y) + 1
    }
}
