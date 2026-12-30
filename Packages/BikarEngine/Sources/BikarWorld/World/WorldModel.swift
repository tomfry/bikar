import Foundation
import simd
import BikarCore

/// Grid index of every 5 m road segment (cut shorter round a bend, to follow its curve), for "how far is the nearest
/// road?" questions.
public struct RoadIndex: Sendable {
    public struct Hit {
        public var dist: Float
        public var height: Float
        public var line: Int
        public var s: Float
        /// Signed distance to the right of the road's direction of travel.
        public var side: Float
        public var direction: SIMD2<Float>
        /// The nearest point of the road itself (beyond a bend's corner, the corner).
        public var foot: SIMD2<Float> = .zero
    }

    let cell: Float = 32
    let origin: SIMD2<Float>
    let w: Int
    let h: Int
    /// The pieces cell by cell (each in the cell its middle is in), and where each cell's start: a cell's lie together in
    /// memory, for every question about the ground reads hundreds of them.
    private let pieces: [Piece]
    private let cellStart: [Int32]
    /// The box round each cell's pieces, a little loose, so a cell whose box is out of reach needn't be looked through.
    private let boxes: [Box]
    /// Each piece's middle (x, z and its height), for `measureGaps`.
    private let middles: [SIMD3<Float>]

    private struct Piece {
        /// Its start and what's from there to its end, the square of its length (never nothing), its height there and its rise.
        var a: SIMD2<Float>, ab: SIMD2<Float>
        var square: Float, height: Float, rise: Float
        /// How far along its road it starts, how much of it it is (metres), and which road.
        var s0: Float, long: Float
        var line: Int32
    }

    private struct Box {
        var lo = SIMD2<Float>(repeating: .infinity), hi = SIMD2<Float>(repeating: -.infinity)

        /// How far off it is, squared (infinite with nothing in it).
        @inline(__always) func away(_ p: SIMD2<Float>) -> Float {
            let d = simd_max(simd_max(lo - p, p - hi), .zero)
            return simd_dot(d, d)
        }
    }
    /// A 5 m piece whose curve leaves its straight line by more than this is cut into `cuts`.
    private static let bow: Float = 0.02, cuts = 4
    /// On a map with a height grid, how far each piece of road stands over the grid under it (`measureGaps`); infinite over
    /// a span out at sea, which has no ground to meet.
    private var gap: [Float] = []

    init(route: RouteMap, margin: Float) {
        origin = route.boundsLo - SIMD2(repeating: margin)
        let span = route.boundsHi + SIMD2(repeating: margin) - origin
        w = max(1, Int(span.x / 32) + 1)
        h = max(1, Int(span.y / 32) + 1)
        var a: [SIMD2<Float>] = [], b: [SIMD2<Float>] = [], ha: [Float] = [], hb: [Float] = []
        var line: [Int16] = [], s0: [Float] = [], long: [Float] = []
        for (id, l) in route.lines {
            for i in 0..<(l.count - 1) {
                let n = l.bow(i) > Self.bow ? Self.cuts : 1, step = RoutePolyline.step / Double(n)
                for k in 0..<n {
                    let from = Double(i) * RoutePolyline.step + Double(k) * step
                    a.append(k == 0 ? l.xz[i] : b[b.count - 1]); ha.append(k == 0 ? l.h[i] : hb[hb.count - 1])
                    b.append(k == n - 1 ? l.xz[i + 1] : l.position(from + step)); hb.append(k == n - 1 ? l.h[i + 1] : l.height(from + step))
                    line.append(Int16(id)); s0.append(Float(from)); long.append(Float(step))
                }
            }
        }
        var counts = [Int32](repeating: 0, count: w * h + 1)
        var cellOf = [Int](repeating: 0, count: a.count)
        let ox = origin.x, oy = origin.y, cw = w, ch = h
        for i in a.indices {
            let m = (a[i] + b[i]) / 2
            let cx = min(max(Int((m.x - ox) / 32), 0), cw - 1), cy = min(max(Int((m.y - oy) / 32), 0), ch - 1)
            cellOf[i] = cy * cw + cx
            counts[cellOf[i] + 1] += 1
        }
        for i in 1..<counts.count { counts[i] += counts[i - 1] }
        var fill = counts
        var items = [Int32](repeating: 0, count: a.count)
        for i in a.indices {
            items[Int(fill[cellOf[i]])] = Int32(i)
            fill[cellOf[i]] += 1
        }
        cellStart = counts
        pieces = items.map { i in
            let k = Int(i), ab = b[k] - a[k]
            return Piece(a: a[k], ab: ab, square: max(simd_dot(ab, ab), 1e-6), height: ha[k], rise: hb[k] - ha[k], s0: s0[k], long: long[k], line: Int32(line[k]))
        }
        middles = items.map { SIMD3((a[Int($0)] + b[Int($0)]) / 2, (ha[Int($0)] + hb[Int($0)]) / 2) }
        boxes = (0..<(w * h)).map { c in
            var box = Box()
            for n in counts[c]..<counts[c + 1] {
                let k = Int(items[Int(n)])
                box.lo = simd_min(box.lo, simd_min(a[k], b[k]) - 0.05)
                box.hi = simd_max(box.hi, simd_max(a[k], b[k]) + 0.05)
            }
            return box
        }
    }

    /// Works out how far each piece of road stands over a map's own ground: `ground`, the grid's height at a point, or
    /// nil where the road doesn't meet it.
    mutating func measureGaps(_ ground: (SIMD2<Float>) -> Float?) {
        gap = middles.map { m in ground(SIMD2(m.x, m.y)).map { m.z - $0 } ?? .infinity }
    }

    /// Every piece nearer `p` than the square root of `r2`, among the cells within `reach` of its own, in order: which it is,
    /// how far along it (0…1) its nearest point is, and how far off that is, squared.
    @inline(__always) private func each(_ p: SIMD2<Float>, cells reach: Int, under r2: Float, _ body: (Int, Piece, Float, Float) -> Void) {
        let cx = Int(((p.x - origin.x) / cell).rounded(.down)), cy = Int(((p.y - origin.y) / cell).rounded(.down))
        let i0 = max(cx - reach, 0), i1 = min(cx + reach, w - 1), j0 = max(cy - reach, 0), j1 = min(cy + reach, h - 1)
        guard i0 <= i1, j0 <= j1 else { return }
        pieces.withUnsafeBufferPointer { pieces in
            cellStart.withUnsafeBufferPointer { cellStart in
                boxes.withUnsafeBufferPointer { boxes in
                    for j in j0...j1 {
                        for c in (j * w + i0)...(j * w + i1) where boxes[c].away(p) < r2 {
                            for k in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                                let piece = pieces[k]
                                let t = min(max(simd_dot(p - piece.a, piece.ab) / piece.square, 0), 1)
                                let q = piece.a + piece.ab * t - p
                                let d2 = simd_dot(q, q)
                                if d2 < r2 { body(k, piece, t, d2) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// The roads' height at a point between roads: every road within `radius` weighs in by its nearness, so
    /// the ground between two stacked hairpins ramps from one to the other instead of stepping where the
    /// nearest road changes. Right beside a road it's that road's height. And, on a map with a height grid, how far the
    /// roads there stand over it, weighed the same way (nil without one, or with no road that meets it).
    func blended(_ p: SIMD2<Float>, within radius: Float) -> (height: Float, gap: Float?)? {
        var sum: Float = 0, weight: Float = 0, gapSum: Float = 0, gapWeight: Float = 0
        gap.withUnsafeBufferPointer { gap in
            each(p, cells: Int(ceil((radius + 3) / cell)), under: radius * radius) { k, piece, t, d2 in
                let wgt = 1 / (d2 + 60)
                sum += wgt * (piece.height + piece.rise * t)
                weight += wgt
                if !gap.isEmpty, gap[k].isFinite { gapSum += wgt * gap[k]; gapWeight += wgt }
            }
        }
        return weight > 0 ? (sum / weight, gapWeight > 0 ? gapSum / gapWeight : nil) : nil
    }

    /// The lowest road within `radius` of `p` (at a junction two roads overlap, and the ground must stay under
    /// the lower one so no bank stands on a carriageway), or nil when none is that close.
    public func lowestHeight(_ p: SIMD2<Float>, within radius: Float) -> Float? {
        var lowest: Float?
        each(p, cells: Int(ceil(radius / cell)), under: radius * radius) { _, piece, t, _ in
            let hgt = piece.height + piece.rise * t
            lowest = min(lowest ?? hgt, hgt)
        }
        return lowest
    }

    /// How far the second nearest road (or the other pass of one) is from `p`, within `reach`, at much the same height.
    func second(_ p: SIMD2<Float>, reach: Float, height y: Float) -> Float {
        var first: (line: Int, s: Float, height: Float, dist: Float)?, second = reach
        each(p, cells: Int(ceil(reach / cell)) + 1, under: reach * reach) { _, piece, t, d2 in
            let q = (line: Int(piece.line), s: piece.s0 + t * piece.long, height: piece.height + piece.rise * t, dist: d2.squareRoot())
            guard abs(q.height - y) < 3 else { return }
            guard let f = first else { first = q; return }
            let same = q.line == f.line && abs(q.s - f.s) < 2.2 * reach
            if q.dist < f.dist { if !same { second = f.dist }; first = q } else if !same { second = min(second, q.dist) }
        }
        return second
    }

    /// The lower of the roads that overlap at `p` (within `radius`), each by its height where it passes nearest: the
    /// road under `p` at its own height, another (a junction's) by its lowest within reach; nil when none is that
    /// close. `lowestHeight` takes every piece in reach, and up a steep road its own surface a few metres downhill is
    /// in reach too: up a 20 % climb (as drawn) it's a metre lower 5 m on, so the ground beside the road would drop by
    /// a metre in a step every 5 m (each piece coming into reach), and the night's lamps light it as a field of tilted
    /// triangles.
    ///
    /// `join`: how far past `radius` another road at much the same height still draws this one down towards its own. A
    /// road that gives way is drawn that way (`RoadJunctions`), and the ground keeps under it.
    public func lowestPass(_ p: SIMD2<Float>, within radius: Float, join: Float = 0) -> Float? {
        let wide = radius + join, reach = Int(ceil(wide / cell)), r2 = wide * wide
        // The nearest piece is the road under p; its own pieces within 20 m of it along the road are that road too.
        var near = (line: Int32(0), s: Float(0), h: Float(0), d2: Float.greatestFiniteMagnitude)
        each(p, cells: reach, under: r2) { _, piece, t, d2 in
            if d2 < near.d2 { near = (piece.line, piece.s0 + t * piece.long, piece.height + piece.rise * t, d2) }
        }
        let own = near
        guard own.d2 < radius * radius else { return nil }
        var lowest = own.h
        each(p, cells: reach, under: r2) { _, piece, t, d2 in
            let hgt = piece.height + piece.rise * t
            guard hgt < lowest, piece.line != own.line || abs(piece.s0 + t * piece.long - own.s) >= 20 else { return }
            if d2 < radius * radius { lowest = hgt; return }
            let share = (1 - sstep(radius, wide, d2.squareRoot())) * (1 - sstep(0.8, 1.5, own.h - hgt))
            lowest = min(lowest, own.h + (hgt - own.h) * share)
        }
        return lowest
    }

    /// How close the nearest *other* road is to `p`, within `radius`: a different road, or this same road `span` metres
    /// or more further along it (a hairpin's other leg; `period` makes a lap's start and end the same place). Nil when
    /// none is that close. Roadside things use it so that one road's walls, houses and crowds don't stand on another.
    public func otherRoad(_ p: SIMD2<Float>, within radius: Float, line self_: Int, s: Float, span: Float = 40, period: Float? = nil) -> Float? {
        otherRoadHit(p, within: radius, line: self_, s: s, span: span, period: period)?.dist
    }

    /// The same, and which road it is and how far along it the nearest point is.
    public func otherRoadHit(_ p: SIMD2<Float>, within radius: Float, line self_: Int, s: Float, span: Float = 40,
                      period: Float? = nil) -> (line: Int, s: Float, dist: Float)? {
        var best = radius * radius
        var found: (piece: Piece, t: Float)?
        each(p, cells: Int(ceil(radius / cell)) + 1, under: best) { _, piece, t, d2 in
            guard d2 < best else { return }
            if Int(piece.line) == self_ {
                var ds = abs(piece.s0 - s)
                if let period { ds = min(ds, period - ds) }
                if ds < span { return }
            }
            best = d2
            found = (piece, t)
        }
        return found.map { (Int($0.piece.line), $0.piece.s0 + $0.t * $0.piece.long, best.squareRoot()) }
    }

    /// Every road within `radius` of `p` (each 5 m piece of it that's that close): which road, how far along it the
    /// nearest point of the piece is, and that point's height. `RoadJunctions` sorts them into the roads meeting there.
    public func pieces(near p: SIMD2<Float>, within radius: Float) -> [(line: Int, s: Float, height: Float, dist: Float)] {
        var out: [(line: Int, s: Float, height: Float, dist: Float)] = []
        each(p, cells: Int(ceil(radius / cell)) + 1, under: radius * radius) { _, piece, t, d2 in
            out.append((Int(piece.line), piece.s0 + t * piece.long, piece.height + piece.rise * t, d2.squareRoot()))
        }
        return out
    }

    /// Nearest road within `radius`, searching outward ring by ring.
    public func nearest(_ p: SIMD2<Float>, within radius: Float) -> Hit? {
        let cx = Int(((p.x - origin.x) / cell).rounded(.down)), cy = Int(((p.y - origin.y) / cell).rounded(.down))
        let rings = Int(ceil((radius + 3) / cell))
        var best = radius * radius
        var bestIndex = -1
        var bestT: Float = 0
        pieces.withUnsafeBufferPointer { pieces in
            cellStart.withUnsafeBufferPointer { cellStart in
                boxes.withUnsafeBufferPointer { boxes in
                    for k in 0...rings {
                        for j in (cy - k)...(cy + k) where j >= 0 && j < h {
                            // (The ring's top and bottom rows whole, of those between only the two ends.)
                            let step = j == cy - k || j == cy + k ? 1 : max(2 * k, 1)
                            for i in stride(from: cx - k, through: cx + k, by: step) where i >= 0 && i < w {
                                let c = j * w + i
                                guard boxes[c].away(p) < best else { continue }
                                for n in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                                    let piece = pieces[n]
                                    let t = min(max(simd_dot(p - piece.a, piece.ab) / piece.square, 0), 1)
                                    let q = piece.a + piece.ab * t - p
                                    let d2 = simd_dot(q, q)
                                    if d2 < best { best = d2; bestIndex = n; bestT = t }
                                }
                            }
                        }
                        if bestIndex >= 0 {
                            let reach = Float(k) * cell - 3
                            if reach > 0 && best < reach * reach { break }
                        }
                    }
                }
            }
        }
        guard bestIndex >= 0 else { return nil }
        let piece = pieces[bestIndex]
        let dir = simd_length(piece.ab) > 1e-5 ? simd_normalize(piece.ab) : SIMD2(0, -1)
        let right = SIMD2(-dir.y, dir.x)
        let foot = piece.a + piece.ab * bestT
        return Hit(dist: sqrt(best), height: piece.height + piece.rise * bestT, line: Int(piece.line), s: piece.s0 + bestT * piece.long,
                   side: simd_dot(p - foot, right), direction: dir, foot: foot)
    }
}

/// Coarse 40 m fields over the whole map: the regional ground height, the blend of biomes, where the
/// sea is, and roughly how far the nearest road is. Sampled bilinearly, so everything is smooth.
public struct FieldGrid: Sendable {
    public struct Value {
        var base: Float
        public var weights: BiomeMix
        public var sea: Float
        var roadDist: Float
        var riverDist: Float
        /// On a map with coasts: metres to the water's edge (positive on land), and the sea bed's height against the water.
        public var shore: Float = 0
        public var seaBed: Float = -10
        /// How much of the land is there (`FieldGrid.sinks`): 1 as the map has it, 0 sunk under the sea.
        public var keep: Float = 1
    }

    let cell: Float
    let origin: SIMD2<Float>
    let w: Int
    let h: Int
    let base: [Float]
    let weights: [BiomeMix]
    let sea: [Float]
    let roadDist: [Float]
    /// Distance to a river's centreline (empty when the map has none).
    var riverDist: [Float] = []
    /// On a map with coasts: signed distance to the shore (positive on land, to 900 m) and the sea bed (its height grid's).
    var shore: [Float] = []
    var seaBed: [Float] = []
    /// On a ride that's Mars all the way round (`WorldModel.ridden`): the country that isn't Mars's, or a desert like it, is
    /// sunk under the sea, and what's left is Mars.
    var sinks = false

    public func sample(_ p: SIMD2<Float>) -> Value {
        let gx = min(max((p.x - origin.x) / cell, 0), Float(w - 1) - 0.001)
        let gy = min(max((p.y - origin.y) / cell, 0), Float(h - 1) - 0.001)
        let i = Int(gx), j = Int(gy)
        let fx = gx - Float(i), fy = gy - Float(j)
        let i00 = j * w + i, i10 = i00 + 1, i01 = i00 + w, i11 = i01 + 1
        @inline(__always) func bl(_ v: [Float]) -> Float {
            let a = v[i00] + (v[i10] - v[i00]) * fx
            let b = v[i01] + (v[i11] - v[i01]) * fx
            return a + (b - a) * fy
        }
        let wa = weights[i00] + (weights[i10] - weights[i00]) * fx
        let wb = weights[i01] + (weights[i11] - weights[i01]) * fx
        var v = Value(base: bl(base), weights: wa + (wb - wa) * fy, sea: bl(sea), roadDist: bl(roadDist),
                      riverDist: riverDist.isEmpty ? .greatestFiniteMagnitude : bl(riverDist))
        if !shore.isEmpty {
            v.shore = bl(shore)
            v.seaBed = bl(seaBed)
        }
        if sinks {
            v.keep = Self.keep(v.weights)
            v.weights = WorldModel.allMars
        }
        return v
    }
}

/// Everything about the world a course runs through: the road on the map, the ground either side,
/// biomes, water, and the sky. Built once per course and shared (read-only) with background threads.
public final class WorldModel: Sendable {
    public struct Ground {
        public var h: Float
        public var weights: BiomeMix
        public var roadDist: Float
        public var sea: Float
        public var nearLine: Int
        /// How far the ground stands over (or, negative, under) the level it keeps beneath the road here: 0 under the road
        /// and on its flat verge, and growing up (or down) a bank beside it. Where it does, the tiles draw the ground in
        /// finer cells (`FineGround`), so no triangle from the road to the bank passes over the road's edge.
        public var rise: Float = 0
        /// Whether it's by a joint between roads (`RoadIndex.second`): drawn in finer cells too, as the roads there
        /// climb away from one another.
        public var joint = false
    }

    public let course: Course
    public let plan: WorldPlan
    public let route: RouteMap
    public let atmosphere: Atmosphere
    public let waterLevel: Float?
    public let snowline: Float
    public let seed: UInt32
    public let index: RoadIndex
    public let fields: FieldGrid
    public let key: String
    /// The map it's of (`course.request.design`, which looks the map up afresh each time it's asked).
    public let design: RouteDesign
    /// A real city's buildings, water and parks, on true-scale maps that bundle them.
    public let city: CityWorld?
    /// A whole map's land, on maps whose world has one (a road network, a height grid): every other road, the coasts,
    /// lakes, regions, villages and the ground's heights (TerrainWorld.swift).
    public let land: TerrainWorld?
    /// What the land's roads are made of (RoadSurface.swift).
    public let surfaces: RoadSurfaces?
    /// Where the land's bridges have a deck, once worked out (BridgeDecks.swift).
    let bridgeDecks = LockedBox<BridgeDecks?>(nil)
    /// Lakes (a city's, the land's, or a map file's) and each one's water level, by index.
    public let lakes: PolygonIndex
    public let lakeLevels: [Float]
    /// The river of a map with its own heights, falling with its valley (nil for a city's, which lies at `waterLevel`).
    public let gridRiver: GridRiver?
    /// The lakes the ride crosses on a bridge, and any they meet: they lie in a valley well below the road (see
    /// `bridgedLakes`), so their banks fall over a wider rim.
    public let deepLakes: Set<Int>
    /// A map's theme.json `ground.color` (linear), which the ground's colours are drawn in.
    let groundTint: SIMD3<Float>?
    /// The country's own colours (Base/country.json), and the steepness over which they turn to its bare rock.
    public let country: CountryBook
    let rockSlopes: CountryLook.RockSlopes?
    /// Whether the ground has a map's own texture (theme.json's `ground.texture`): then its colour is `groundTint` (or
    /// white) in the country's light and shade, and the texture, drawn over it (`WorldMaterials.setGround`), its pattern.
    public let groundTextured: Bool
    /// A map's theme.json road colour (linear): white under a texture of its own with no colour given.
    let roadTint: SIMD3<Float>?
    /// A map file's hills (world metres: centre, 1/(2σ²) along its own axes, the axes' turn, height) and coasts (land
    /// inside them all; the sea is outside).
    let hills: [(centre: SIMD2<Float>, k: SIMD2<Float>, turn: SIMD2<Float>, height: Float)]
    let coasts: PolygonIndex
    /// The theme's zones on this route (theme.json's `zones`: its looks along the lap, its indoor stretches, its gates),
    /// over the main road's lap; nil when it has none.
    public let zones: ThemeZones?
    /// The road's own colour (linear) in each zone that gives the road (`zones.roads`, in order): its `color`, white
    /// under a texture of its own, or nil for the theme's.
    let zoneRoadTints: [SIMD3<Float>?]
    /// The ground built of blocks (theme.json's `ground.blocks`): each block's side and the steps its heights snap to,
    /// in the world's metres as drawn, and the world point of the map's [0, 0], where the blocks' grid is laid from (so
    /// a block's corners are at whole blocks of the map's metres). Nil for the smooth ground every other map has.
    public let blocks: Blocks?
    /// The towns' back streets (villages.json's `backstreets`), a plan for each country that has one: none in a real city,
    /// whose data has its own streets, nor on a map built of blocks.
    public let backstreets: [BackstreetGrid]
    public func backstreets(_ b: Biome) -> BackstreetGrid? { backstreets.first { $0.country == b } }
    public struct Blocks: Sendable {
        public let size: Float
        public let step: Float
        public let origin: SIMD2<Float>
        /// The colour (linear) the blocks are drawn in under textures of their own colours (`own`), or nil for the
        /// country's colours; and the one the kinds of block below are drawn in.
        public var own: SIMD3<Float>? = nil
        public var kindColour = SIMD3<Float>(repeating: 0.456)
        /// How much of its fields' colours the farmland's turf takes under textures of their own colours, 0–1 (`turf`).
        var fields: Float = 0
        /// The map's own plants stand at their models' size.
        public var whole = false
        /// Stone from this steepness of the smooth ground (0 level, 1 sheer), and down a side from this many metres
        /// under its block's top; sand up to this many metres over the water beside it; snow above the snow line.
        var stoneSteep: Float? = nil
        public var stoneDeep: Float? = nil
        var sandAbove: Float? = nil
        var snow = false
    }

    /// A map's lakes' banks (how far from the shore the ground dips, how deep the bed, the colour round the edge), by
    /// index as `lakes`: the land's, or a map file's own (`world.terrain.lakes`); none for a city's.
    let lakeBanks: [TerrainWorld.Lake]

    /// `w` with the country that isn't Mars's sunk (`WorldModel.ridden`, which says when): `land` is what's left of its land.
    /// Everything it has in common with `w` is shared, not copied.
    init(_ w: WorldModel, land: TerrainWorld) {
        var route = w.route
        route.extras = land.extras(for: w.design, meeting: route.ridden)
        var index = RoadIndex(route: route, margin: Self.margin + 200)
        index.measureGaps { land.inSpan($0) && land.coastFactor($0) < 0 ? nil : land.gridHeight($0) }
        var fields = w.fields
        fields.sinks = true
        course = w.course; design = w.design; plan = w.plan; atmosphere = w.atmosphere
        waterLevel = w.waterLevel; snowline = w.snowline; seed = w.seed
        key = w.key + "|ridden"
        city = w.city; gridRiver = w.gridRiver; deepLakes = w.deepLakes
        groundTint = w.groundTint; country = w.country; rockSlopes = w.rockSlopes; groundTextured = w.groundTextured
        roadTint = w.roadTint; hills = w.hills; coasts = w.coasts; zones = w.zones; zoneRoadTints = w.zoneRoadTints
        blocks = w.blocks; backstreets = w.backstreets
        self.route = route
        self.land = land
        self.index = index
        self.fields = fields
        surfaces = RoadSurfaces(land)
        lakes = PolygonIndex(land.lakes)
        lakeLevels = land.lakeInfo.map(\.level)
        lakeBanks = land.lakeInfo
    }

    static let margin: Float = 2800
    /// How far past the road's edge the ground keeps to the road before it rises or falls to the country's: a little over
    /// a metre more on a map with a height grid, whose banks can be as steep as the real ones, so that everything within a
    /// fine cell's reach (`FineGround`, 1.5 m, 2.1 across) of the road's edge is under it.
    static let verge: Float = 0.8, gridVerge: Float = 2.2
    /// How far past another road's edge one that gives way to it is drawn at that one's height, easing back to its own
    /// (`RoadJunctions`).
    public static let join: Float = 10
    /// How much further under the roads the ground keeps where they join.
    static let jointSink: Float = 0.24

    /// `relief`: how many times taller than true its heights are drawn (`RouteMap.relief`; 1 for some of the tests'
    /// proofs).
    public init(course: Course, choice: SceneryChoice, relief: Double = RouteMap.relief) {
        self.course = course
        let design = course.request.design
        self.design = design
        key = Self.cacheKey(course, choice, relief: relief)
        let theme = design.theme
        groundTint = theme?.ground.color.map { Atmosphere.lin($0) }
        groundTextured = theme?.ground.texture != nil
        country = CountryLook.base
        rockSlopes = CountryLook.rockSlopes(theme)
        roadTint = theme?.road.color.map { Atmosphere.lin($0) } ?? (theme?.road.texture != nil ? .one : nil)
        let plan = WorldPlan.make(course: course, choice: choice)
        self.plan = plan
        var route = RouteMap.build(base: course, design: design, relief: relief)
        let land = TerrainWorld.load(design, map: route)
        if let land {
            // The whole map is the world: its other roads are laid out too, and the country reaches its coast.
            route.extras = land.extras(for: design, meeting: route.ridden)
            route.worldLo = land.lo
            route.worldHi = land.hi
        }
        self.land = land
        surfaces = land.map(RoadSurfaces.init)
        let city = CityData.load(design).map { CityWorld($0, design: design, map: route) }
        if city != nil {
            // The whole city is the world: the setup map shows all of it, whichever course is lit.
            let lo = route.world(design.unit(metres: design.dataLo)), hi = route.world(design.unit(metres: design.dataLo + SIMD2(repeating: design.dataSize)))
            route.worldLo = simd_min(lo, hi)
            route.worldHi = simd_max(lo, hi)
        }
        self.route = route
        self.city = city
        let zones = ThemeZones(theme: design.theme, route: String(design.id.split(separator: "@").first ?? Substring(design.id)),
                               length: route.main.length)
        self.zones = zones
        zoneRoadTints = zones.map { z in
            z.roads.map { road in road.color.map { Atmosphere.lin($0) } ?? (road.texture != nil ? .one : nil) }
        } ?? []
        // A city's lakes, the land's, or a map file's own (theme.json may make them lava).
        lakes = city?.lakes ?? (land.flatMap { $0.lakes.isEmpty ? nil : PolygonIndex($0.lakes) }
            ?? PolygonIndex(design.lakes.map { GroundPolygon($0.points.map(route.world), name: $0.name ?? "") }))
        // Their banks: the land's, or a map file's own lakes' (bank, depth and shore as map.json gives them).
        lakeBanks = city != nil ? [] : (land.flatMap { $0.lakes.isEmpty ? nil : $0.lakeInfo } ?? design.lakes.map {
            TerrainWorld.Lake(level: Float($0.level), bank: Float($0.bank ?? 8), depth: Float($0.depth ?? 1.2),
                              shore: $0.shore.map { Atmosphere.lin($0) })
        })
        // A map file's hills and coasts, from its box into the world.
        let o = route.world(.zero), ex = route.world(SIMD2(1, 0)), ey = route.world(SIMD2(0, 1))
        let perUnit = SIMD2(simd_distance(o, ex), simd_distance(o, ey))
        hills = design.hills.map { h in
            let sigma = SIMD2<Float>(Float(h.sigma.x), Float(h.sigma.y)) * perUnit
            let a = Float(h.rotation * .pi / 180)
            // As tall as the roads are drawn (`route.relief`).
            return (route.world(h.centre), 1 / (2 * simd_max(sigma * sigma, SIMD2(repeating: 1))), SIMD2(cos(a), sin(a)),
                    Float(h.height * route.relief))
        }
        coasts = PolygonIndex(design.coasts.map { GroundPolygon($0.map(route.world)) })
        // The ground built of blocks: its grid laid from the map's [0, 0], in the world's metres (a map box's metre is
        // `perUnit / dataSize` of the world's).
        blocks = theme?.ground.blocks.map { b in
            let k = Float(design.dataSize) > 0 ? perUnit.x / Float(design.dataSize) : 1
            var out = Blocks(size: Float(b.size) * k, step: Float(b.stepHeight), origin: route.world(design.unit(metres: .zero)))
            // Textures in their own colours: each block a shade of the ground's colour, a mid grey without one (white
            // would light them past their own colours under a day's sun). The kinds of block are drawn the same way.
            out.kindColour = theme?.ground.color.map { Atmosphere.lin($0) } ?? Atmosphere.lin(0xB4B4B4)
            if b.own { out.own = out.kindColour }
            out.fields = Float(b.fields)
            out.whole = b.whole
            out.stoneSteep = b.stone.map { Float($0.steep ?? 0.5) }
            out.stoneDeep = b.stone?.deep.map { Float($0) }
            out.sandAbove = b.sand.map { Float($0.above ?? 2) }
            out.snow = b.snow != nil
            return out
        }
        let plans = city == nil && blocks == nil ? BackstreetBooks.plans(design) : [:]
        // (Laid from the map's [0, 0], as the blocks are; a course on no map, whose box is one unit, has the world's own.)
        let onMap = design.dataSize > 1
        let mapOrigin = land?.origin ?? (onMap ? route.world(design.unit(metres: .zero)) : .zero)
        let mapMetre = land?.k ?? (onMap ? perUnit.x / Float(design.dataSize) : 1)
        backstreets = [Biome.city, .grid].compactMap { b in plans["\(b)"].map { BackstreetGrid($0, country: b, origin: mapOrigin, k: mapMetre) } }
        seed = UInt32(truncatingIfNeeded: course.request.seed &* 0x2545_F491)
        let dir = route.main.direction(0)
        let skies = SkyLook(biomes: plan.biomes, mars: plan.isMars, theme: design.theme)
        var atmos = skies.sky(plan.time, plan.weather, azimuth: atan2(dir.x, -dir.y),
                              snowy: plan.biomes.contains(.snow) || plan.biomes.contains(.alpine), mars: plan.isMars)
        // A city river runs dark and deep, not holiday blue.
        if city != nil { atmos.water = atmos.water * SIMD3(0.55, 0.62, 0.72) }
        // A map file's theme.json: its sky, light, fog and water (MapTheme.apply).
        design.theme?.apply(to: &atmos)
        skies.below(&atmos)
        atmosphere = atmos
        // By the sea the water sits just below the lowest road, so you can see it from the saddle. A map with a height
        // grid has its heights above the sea itself.
        if land?.grid != nil {
            waterLevel = 0
        } else if route.riverHalfWidth > 0 {
            waterLevel = route.minHeight - 3.2
        } else if !design.coasts.isEmpty {
            // A map file's coasts: the sea round them, a little below the lowest road.
            waterLevel = route.minHeight - 2.5
        } else {
            // (None on a map built of blocks: a plane a whole step under the lowest road lies in the tops of the blocks a step
            // down, and flickers through them. Its lakes have their own water.)
            waterLevel = blocks != nil ? nil : plan.hasWater ? route.minHeight - (plan.biomes.contains(.coast) ? 1.3 : 4) : nil
        }
        // The grid's snow line, or a map file's own (as tall as the roads are drawn), or one from the roads' heights.
        snowline = land?.snowline ?? design.snowline.map { Float($0 * route.relief) }
            ?? route.minHeight + 0.62 * (route.maxHeight - route.minHeight) + 150
        var index = RoadIndex(route: route, margin: Self.margin + 200)
        if let land, land.grid != nil {
            index.measureGaps { land.inSpan($0) && land.coastFactor($0) < 0 ? nil : land.gridHeight($0) }
        }
        self.index = index
        fields = Self.buildFields(route: route, plan: plan, course: course, land: land)
        gridRiver = city == nil && land?.grid != nil && route.riverHalfWidth > 0
            ? GridRiver(route.river, half: route.riverHalfWidth, sea: land.flatMap { $0.coasts.isEmpty ? nil : 0 }) { land?.gridHeight($0) ?? 0 } : nil
        // Lakes sit a little below the ground round them; worked out before `ground` can be asked about them.
        var levels: [Float] = []
        if let land, !land.lakes.isEmpty {
            levels = land.lakeInfo.map(\.level)
        } else if let city {
            for lake in city.lakes.polys {
                let c = lake.centre
                let rim = [SIMD2(lake.lo.x, c.y), SIMD2(lake.hi.x, c.y), SIMD2(c.x, lake.lo.y), SIMD2(c.x, lake.hi.y)]
                var h = Float.greatestFiniteMagnitude
                for q in rim { h = min(h, Self.baseGround(fields: fields, index: index, route: route, between: city.betweenRoads(q), q)) }
                levels.append(h - 1.4)
            }
        }
        if city == nil, land?.lakes.isEmpty ?? true {
            // A map file's lakes: at the level it gives them, kept between 1.4 and 4 m under the ground at their shores (the
            // ground here is the regions' scenery, not the file's heights, so a lake mustn't float or sit in a pit).
            for (k, lake) in lakes.polys.enumerated() where k < design.lakes.count {
                let c = lake.centre
                let rim = [SIMD2(lake.lo.x, c.y), SIMD2(lake.hi.x, c.y), SIMD2(c.x, lake.lo.y), SIMD2(c.x, lake.hi.y)]
                var h = Float.greatestFiniteMagnitude
                for q in rim { h = min(h, Self.baseGround(fields: fields, index: index, route: route, q)) }
                levels.append(min(max(Float(design.lakes[k].level * route.relief), h - 4), h - 1.4))
            }
        }
        var deep = Set<Int>()
        if let city { (levels, deep) = Self.bridgedLakes(route: route, design: design, lakes: city.lakes, levels: levels) }
        lakeLevels = levels
        deepLakes = deep
        if LaunchFlags.perf {
            // How long the terrain sampler takes: every tile vertex pays this twice (height and colour).
            let t0 = Date()
            var acc: Float = 0
            var s = 0.0
            while s < route.main.length {
                let p = route.main.position(s)
                for off: Float in [-80, -30, 30, 80] {
                    let q = p + route.main.right(s) * off
                    let g = ground(q.x, q.y)
                    acc += g.h + groundColor(g, x: q.x, z: q.y, slope: 0.1).x
                }
                s += 10
            }
            let n = Int(route.main.length / 10) * 4
            print(String(format: "[perf] ground()+groundColor(): %.1f µs each over %d samples (%.0f)", Date().timeIntervalSince(t0) * 1e6 / Double(max(n, 1)), n, acc))
        }
        if LaunchFlags.perf, let city {
            // A probe of the ground either side of the road, to catch water where there should be none.
            var s = 0.0
            while s < route.main.length {
                let p = route.main.position(s), r = route.main.right(s), rh = route.main.height(s)
                var line = String(format: "[probe] s %5.0f road %6.1f", s, rh)
                for off: Float in [-60, -20, 20, 60] {
                    let q = p + r * off
                    let g = ground(q.x, q.y).h
                    line += String(format: " | %+3.0f: h %6.1f bank %5.1f%@", off, g, city.bankDistance(q), city.lakes.contains(q) ? " LAKE" : "")
                }
                print(line + String(format: " | wl %.1f", waterLevel ?? 0))
                s += 250
            }
        }
    }

    /// How far below a bridge's deck the lake under it lies: the Serpentine Bridge's road is 5.3 m over the water
    /// (the Environment Agency's LIDAR), where the ground's own blend of road heights would put it barely 2 m down.
    static let bridgeClearance: Float = 5.0
    /// How wide the bank of such a lake is, falling from the ground to the water.
    static let deepRim: Float = 36
    /// How wide the bank of a city's other water may be, where it lies well under the ground beside it (a canal's cutting).
    static let cuttingRim: Float = 24

    /// Lakes the ride crosses on a bridge (a street the map names "… Bridge" over the water) are set `bridgeClearance`
    /// below the deck's lowest point over them, and so is every lake that meets them (the Long Water runs under the
    /// Serpentine Bridge to meet the Serpentine), so they share one surface. Returns the levels and those lakes.
    private static func bridgedLakes(route: RouteMap, design: RouteDesign, lakes: PolygonIndex, levels: [Float]) -> ([Float], Set<Int>) {
        var levels = levels
        var deep = Set<Int>()
        let line = route.main
        guard line.length > 0, !lakes.isEmpty else { return (levels, deep) }
        let spans = design.streets
        for (i, st) in spans.enumerated() where st.name.hasSuffix(" Bridge") {
            let s0 = st.u * line.length, s1 = (i + 1 < spans.count ? spans[i + 1].u : 1) * line.length
            guard s1 - s0 > 30, s1 - s0 < 300 else { continue }
            var group = Set<Int>()
            var deck = Float.greatestFiniteMagnitude
            var s = s0
            while s <= s1 {
                if let k = lakes.first(containing: line.position(s)) { group.insert(k); deck = min(deck, line.height(s)) }
                s += 2
            }
            guard !group.isEmpty else { continue }
            var grew = true
            while grew {
                grew = false
                for k in lakes.polys.indices where !group.contains(k) {
                    let b = lakes.polys[k]
                    let meets = group.contains { j in
                        let a = lakes.polys[j]
                        guard a.inBounds(b.lo, margin: max(b.hi.x - b.lo.x, b.hi.y - b.lo.y) + 2) else { return false }
                        return b.pts.contains { a.edgeDistance($0) < 1.5 }
                    }
                    if meets { group.insert(k); grew = true }
                }
            }
            for k in group where k < levels.count {
                levels[k] = min(levels[k], deck - bridgeClearance)
                deep.insert(k)
            }
        }
        return (levels, deep)
    }

    /// The ground's height before any city water is carved: the field blended toward the nearest road.
    /// `between`: how far it ramps between the roads near rather than keeping to the nearest (`CityWorld.betweenRoads`).
    private static func baseGround(fields: FieldGrid, index: RoadIndex, route: RouteMap, between: Float = 0, _ p: SIMD2<Float>) -> Float {
        let c = fields.sample(p)
        if let hit = index.nearest(p, within: 300) {
            let blend = sstep(240, 300, hit.dist)
            let d = mix(hit.dist, max(hit.dist, c.roadDist), blend)
            var h = hit.height
            if between > 0, hit.dist > 12, let blended = index.blended(p, within: 220) {
                h = mix(h, blended.height, sstep(12, 40, hit.dist) * between)
            }
            let roadH = mix(h, c.base, blend)
            return mix(roadH, c.base, sstep(30, 280, d))
        }
        return c.base
    }

    /// Distance to the river's centreline, as the terrain understands it: on maps with real banks it's the
    /// river's half width plus the signed distance to the bank, so the water's edge is exactly where it is.
    public func riverDist(_ p: SIMD2<Float>) -> Float {
        if let gridRiver { return gridRiver.near(p)?.dist ?? .greatestFiniteMagnitude }
        guard let city, city.riverField != nil else { return fields.sample(p).riverDist }
        return riverDist(p, roadHit: index.nearest(p, within: RouteMap.halfWidth + 14), city: city)
    }

    /// The same, with the nearest road already looked up. A road is land unless it's at one of the map's bridges
    /// (where it really is over the water: Chelsea, Waterloo, and the Lambeth Bridge abutment the Albert
    /// Embankment roundabout stands on); anywhere else the data's water stops at the kerb.
    private func riverDist(_ p: SIMD2<Float>, roadHit: RoadIndex.Hit?, city: CityWorld) -> Float {
        var rd = route.riverHalfWidth + city.bankDistance(p)
        if rd < route.riverHalfWidth + 12, let hit = roadHit, hit.dist < RouteMap.halfWidth + 14, !city.nearBridge(p, within: 60) {
            rd = max(rd, route.riverHalfWidth + 2.5 + (RouteMap.halfWidth + 14 - hit.dist))
        }
        return rd
    }

    public static func cacheKey(_ course: Course, _ choice: SceneryChoice, relief: Double = RouteMap.relief) -> String {
        "\(course.id)|\(choice.world.rawValue)|\(choice.time.rawValue)|\(choice.weather.rawValue)" + (relief == RouteMap.relief ? "" : "|relief \(relief)")
    }

    // MARK: Biomes along the road

    public func biomeWeights(line: Int, s: Double) -> BiomeMix {
        if fields.sinks { return Self.allMars }
        // On a map of regions the country is wherever the road is.
        if let land, !land.regions.isEmpty { return land.biome(route.line(line).position(s)) }
        guard line >= 0, let f = course.forks.first(where: { $0.id == line }), let b = plan.branchBiome[f.id] else {
            return plan.weights(at: s)
        }
        var own = BiomeMix(repeating: 0)
        own[b.rawValue] = 1
        let toEnd = min(s, f.altLength - s)
        let t = Float(smooth01(toEnd / 500))
        let end = s < f.altLength / 2 ? plan.weights(at: f.baseStart) : plan.weights(at: f.baseStart + f.mainLength)
        return end + (own - end) * t
    }

    public func dominant(_ w: BiomeMix) -> Biome {
        var best = 0
        for i in 1..<Biome.count where w[i] > w[best] { best = i }
        return Biome(rawValue: best) ?? .village
    }

    // MARK: Ground

    /// Height and context of the ground at a map point. Roads are carved flat, hills rise away from them,
    /// and coastal country falls away into the sea on the far side of the road. On a map built of blocks
    /// (`blocks`), the block the point stands on (`block(at:cell:)`).
    public func ground(_ x: Float, _ z: Float) -> Ground {
        guard let b = blocks else { return smoothGround(x, z) }
        let i = ((x - b.origin.x) / b.size).rounded(.down), j = ((z - b.origin.y) / b.size).rounded(.down)
        return block(at: b.origin + (SIMD2(i, j) + 0.5) * b.size, cell: b.size).ground
    }

    // MARK: Blocks

    /// The block of ground (theme.json's `ground.blocks`) whose middle is `c`, `cell` metres across (a block, or a square
    /// of them in the distance): level all over at the smooth ground's height at its middle snapped to the nearest step,
    /// and `smooth`, that height before it's snapped. One the road runs over keeps just under the lowest of it there,
    /// unsnapped, so no block stands on the carriageway and the road's skirt reaches down to the blocks either side.
    /// Close to, the blocks beside a road step by a quarter and then half as much (`blockStep`), so its verge follows it up a
    /// climb rather than dropping a whole block below it and standing one above. In a lake they're its bed, a step or
    /// less under its water.
    public func block(at c: SIMD2<Float>, cell: Float) -> (ground: Ground, smooth: Float) {
        var g = smoothGround(c.x, c.y)
        let smooth = g.h
        guard let b = blocks else { return (g, smooth) }
        let own = cell <= b.size * 1.001
        let step = own ? Self.blockStep(b.step, roadDist: g.roadDist) : b.step
        let snapped = (g.h / step).rounded() * step
        let reach = RouteMap.halfWidth + 0.8 + cell * 0.7072
        if g.roadDist < reach, let low = index.lowestHeight(c, within: reach) {
            if g.roadDist < RouteMap.halfWidth {
                g.h = low - 0.2
            } else if own {
                // (One the road only passes near keeps the verge's height.)
                g.h = roadBeside(c, cell: cell).map { min(snapped, (($0 - 0.2) / step).rounded(.down) * step) } ?? snapped
            } else {
                g.h = min(snapped, low - 0.2)
            }
        } else {
            g.h = snapped
            // A lake's bed: snapped to the nearest step it could stand out of its own water.
            if city == nil, !lakes.isEmpty, let k = lakes.first(containing: c), k < lakeLevels.count {
                g.h = min(snapped, ((lakeLevels[k] - 0.6) / b.step).rounded(.down) * b.step)
            }
        }
        return (g, smooth)
    }

    /// The step a block's height snaps to, `roadDist` metres from a road: a quarter of the map's within 14 m, half to 22.
    static func blockStep(_ step: Float, roadDist: Float) -> Float { roadDist < 14 ? step / 4 : roadDist < 22 ? step / 2 : step }

    /// The lowest the road stands where it runs over a block (at its middle and its corners), or nil where it doesn't: not
    /// the lowest within reach of it, which up a climb is the road's own surface metres further down.
    private func roadBeside(_ c: SIMD2<Float>, cell: Float) -> Float? {
        let e = cell / 2
        var low: Float?
        for q in [c, c + SIMD2(-e, -e), c + SIMD2(e, -e), c + SIMD2(-e, e), c + SIMD2(e, e)] {
            if let h = index.lowestPass(q, within: RouteMap.halfWidth + 0.8) { low = min(low ?? h, h) }
        }
        return low
    }

    /// Whether a point is at a lake's edge on a map built of blocks, its block's top no more than a step over the water:
    /// where its reeds grow (elsewhere the water's own level says).
    public func onBlockShore(_ p: SIMD2<Float>, top: Float) -> Bool {
        guard let b = blocks, city == nil, !lakes.isEmpty else { return false }
        var found = false
        lakes.forEachCandidate(p, margin: 6) { k in
            guard !found, Int(k) < lakeLevels.count, lakes.polys[Int(k)].inBounds(p, margin: 6) else { return }
            let sd = lakes.polys[Int(k)].signedDistance(p)
            if sd >= 0, sd < 6, top <= lakeLevels[Int(k)] + b.step { found = true }
        }
        return found
    }

    /// Which kind of block (theme.json's `ground.blocks`: `stone`, `sand`, `snow`) a block whose middle is `c` is, with
    /// its top at `top` on ground of steepness `slope` (0 level, 1 sheer) and `cell` metres across: sand by the water (a
    /// lake it's in, or beside within its bank, up to `sandAbove` over its level; the sea's shallows and beaches), stone
    /// on steep ground, snow above the snow line, or the ground's own (turf). 0 on a map without kinds.
    public func blockKind(at c: SIMD2<Float>, top: Float, slope: Float, cell: Float) -> BlockKind {
        guard let b = blocks else { return .turf }
        if let above = b.sandAbove {
            var sandy = false
            lakes.forEachCandidate(c, margin: 40 + cell) { k in
                guard !sandy, Int(k) < lakeLevels.count else { return }
                let lake = lakes.polys[Int(k)]
                let bank = Int(k) < lakeBanks.count ? lakeBanks[Int(k)].bank : 8
                guard lake.inBounds(c, margin: bank + cell) else { return }
                let sd = lake.signedDistance(c)
                if sd < 0 || (sd < bank + cell * 0.75 && top <= lakeLevels[Int(k)] + above) { sandy = true }
            }
            if sandy { return .sand }
            if let wl = waterLevel, land?.grid != nil || !coasts.polys.isEmpty, top <= wl + above, top > wl - 6 { return .sand }
        }
        if let steep = b.stoneSteep, slope > steep { return .stone }
        if b.snow, top > snowline { return .snow }
        return .turf
    }

    /// A block's kind (`blockKind`), as the terrain's shader reads it (`TerrainStreamer.blockGround`).
    public enum BlockKind: Int, Sendable { case turf = 0, stone, sand, snow }

    /// The ground as it would be without blocks: smooth, carved for the roads (`ground` on every other map). `under`: how
    /// far along the road either way the ground beneath it looks for its lowest, half the spacing the ground is drawn at.
    public func smoothGround(_ x: Float, _ z: Float, under: Double = 3) -> Ground {
        let p = SIMD2(x, z)
        let c = fields.sample(p)
        var d = c.roadDist
        var roadH = c.base
        var line = -2
        // In a warp tunnel or on a bridge the road runs over the sea: out at sea the ground below stays the sea bed
        // (on land the span runs through a cutting like any road).
        let overSea = land.map { $0.inSpan(p, within: 60) && $0.coastFactor(p) < 0 } ?? false
        let roadHit = overSea ? nil : index.nearest(p, within: 300)
        let verge = land?.grid != nil ? Self.gridVerge : Self.verge
        // How far the roads round here stand over the map's height grid, by nearness (`RoadIndex.blended`).
        var gapAround: Float?
        var joint = false
        if let hit = roadHit {
            let blend = sstep(240, 300, hit.dist)
            d = mix(hit.dist, max(hit.dist, c.roadDist), blend)
            var h = hit.height
            if hit.dist < RouteMap.halfWidth + 0.8 {
                // Under the carriageway the ground keeps below the road over the half of a terrain cell either way along
                // it (the tiles draw the ground every 6 m, so up a climb or round a hairpin a straight line between two
                // of their points would otherwise cut through the road), easing with the road rather than stepping.
                let own = route.line(hit.line)
                let s = Double(hit.s), reach = under
                h = min(h, own.height(s - reach), own.height(s + reach))
                var k = ((s - reach) / RoutePolyline.step).rounded(.up)
                while k * RoutePolyline.step < s + reach { h = min(h, own.height(k * RoutePolyline.step)); k += 1 }
                // At a junction, where two roads at different heights overlap, the ground keeps to the lower one: the
                // higher road stands on its own skirt rather than a bank standing on the lower road.
                if let low = index.lowestPass(p, within: RouteMap.halfWidth + verge, join: Self.join - verge), low < h - 0.05 { h = low }
            } else if hit.dist < RouteMap.halfWidth + verge, let low = index.lowestPass(p, within: RouteMap.halfWidth + verge, join: Self.join - verge), low < h - 0.05 {
                h = low
            }
            // Where roads join, the tiles' straight lines run between points under different roads, and the corners are paved
            // out past both: the ground keeps a little further down there. (A city's streets are their own ground.)
            if land != nil, hit.dist < RouteMap.halfWidth + 7.5 {
                let wide = RouteMap.halfWidth + Self.join, second = index.second(p, reach: wide + 9, height: hit.height)
                joint = second < wide + 9
                // (And round a road's end, bent tightly onto the one it meets, under its lower side as well as its higher.)
                let near = 1 - sstep(wide, wide + 8, second)
                if near > 0, let low = index.lowestHeight(p, within: RouteMap.halfWidth + 1.5), low < h, h - low < 1.5 { h = mix(h, low, near) }
                h -= Self.jointSink * (1 - sstep(wide - 5, wide, second))
            }
            // Between roads (a stack of hairpins, a junction's two arms, two sides of a park) the ground ramps from one to
            // the other. (In a real city only in its open parkland: a street's ground is its own.)
            if hit.dist > 10 {
                let between: Float = land != nil ? 1 : (city?.betweenRoads(p) ?? 0)
                if between > 0, let blended = index.blended(p, within: 220) {
                    h = mix(hit.height, blended.height, sstep(12, 40, hit.dist) * between)
                    gapAround = blended.gap
                }
            }
            roadH = mix(h, c.base, blend)
            line = hit.line
        } else {
            d = max(d, 300)
        }
        // Where the road crosses itself, the ground follows the lower road; the upper one gets a bridge.
        let uncrossed = roadH
        for x in route.crossings {
            let dc = simd_distance(p, x.point)
            let reach = x.groundReach
            // Beside the lower road itself the ground already follows it; pulling it to the crossing's height there
            // would leave that road floating on its uphill side.
            if let hit = roadHit, hit.line == -1, abs(Double(hit.s) - x.lowS) < Double(reach) { continue }
            if dc < reach {
                let w = 1 - sstep(reach * 0.3, reach, dc)
                // Only ever down to the lower road: where that road has dropped below the crossing's height, raising the
                // ground towards it would bury it.
                roadH = min(roadH, mix(roadH, x.lowHeight, w))
            }
        }
        var h: Float
        var carve = sstep(RouteMap.halfWidth + verge, RouteMap.halfWidth + 7.5, d)
        if let grid = land?.gridHeight(p) {
            // A map's own heights (its height grid): the ground everywhere, but beside a road it meets the road. Where the
            // grid and the road disagree at the road (another route's profile, a coarse grid), the difference fades out
            // over a bank three times as long as it's high (30 m at least), so the road never sits in a trench or on a step.
            h = grid
            // The roughness it carries on top, if the map gives it some: the crags, dunes and folds finer than its cells.
            if let land, let r = land.roughness, let q = land.roughnessFrame(p) { h += roughness(c, near: d, seed: r.seed, frame: q) }
            // (Not under a crossing's upper road, where the ground keeps to the lower road and the deck stands over it, nor
            // beside a bridge or tunnel out over the water, which has no ground under it to meet.)
            if let land, let hit = roadHit, hit.dist < 240, roadH > uncrossed - 0.5 {
                // (The road's own nearest point: stepping back across it by `side` lands off the road beyond a bend's
                // corner, and the bank stepped there.)
                let foot = hit.foot
                if !(land.inSpan(foot) && land.coastFactor(foot) < 0) {
                    // The road's height there as the ground under it has it: at a junction, the lower road's.
                    var road = hit.height
                    if let low = index.lowestPass(foot, within: RouteMap.halfWidth + 0.8), low < road - 0.05 { road = low }
                    var gap = road - (land.gridHeight(foot) ?? grid)
                    // Away from the road's own shoulder, every road near has its say: between a hairpin's two legs, one
                    // over the grid and one under, the bank would step where the nearest changes, and stand up in
                    // spikes.
                    if let around = gapAround { gap = mix(gap, around, sstep(10, 28, hit.dist)) }
                    let open = 1 - sstep(0.02, 0.5, uncrossed - roadH)
                    let raised = h + gap * open * (1 - sstep(RouteMap.halfWidth + 3, RouteMap.halfWidth + 3 + min(max(30, 3 * abs(gap)), 150), hit.dist))
                    // The bank only ever brings the ground towards the roads' height, never past it: where the grid steps
                    // between two roads a few metres apart, the gap at the road's foot stands on ground that's up already.
                    h = gap > 0 ? max(h, min(raised, uncrossed)) : min(h, max(raised, uncrossed))
                }
            }
            // A quay: where the ground falls under the water beside a road (a harbour's basin), the water comes right up
            // to the road's edge rather than a bank rising to it (by 6 m under the water the basin's floor is its own).
            if let wl = waterLevel, d > RouteMap.halfWidth + 4, h < roadH - 0.5, h < wl + 2 {
                carve = max(carve, min(max((roadH - h) / max(roadH - (wl - 6), 1), 0), 1))
            }
        } else {
            let base = mix(roadH, c.base, sstep(30, 280, d))
            var relief: Float = 0
            for b in 0..<Biome.count where c.weights[b] > 0.015 {
                relief += c.weights[b] * self.relief(Biome(rawValue: b)!, x, z, near: d, far: c.roadDist)
            }
            if c.sea > 0.001 { relief *= 1 - 0.92 * sstep(0.2, 0.6, c.sea) }
            // A map file's hills, rising away from the roads as the country's own relief does.
            if !hills.isEmpty {
                var hill: Float = 0
                for k in hills {
                    let o = p - k.centre
                    let u = o.x * k.turn.x + o.y * k.turn.y, v = -o.x * k.turn.y + o.y * k.turn.x
                    hill += k.height * exp(-(u * u * k.k.x + v * v * k.k.y))
                }
                relief += hill * sstep(RouteMap.halfWidth + 3, 150, d)
            }
            h = base + relief
            // A map file's coasts: outside them all the ground falls to a sea bed under the water, over 70 m of shore.
            if !coasts.isEmpty, let wl = waterLevel {
                var sd = coasts.signedDistance(p, band: 90)
                if sd >= 90 { sd = coasts.contains(p) ? -90 : 90 }
                let m = sstep(-25, 45, sd) * sstep(16, 85, d)
                if m > 0 { h = mix(h, wl - 8, m) }
            }
            if let wl = waterLevel, c.sea > 0.001 {
                let m = sstep(0.3, 0.62, c.sea + Noise.fbm(x / 320, z / 320, seed &+ 77) * 0.2) * sstep(16, 85, d)
                h = mix(h, wl - 10, m)
            }
        }
        if let gridRiver {
            h = gridRiver.carved(h, at: p, roadDist: d)
        } else if route.riverHalfWidth > 0, let wl = waterLevel {
            let rd: Float
            if let city, city.riverField != nil {
                rd = riverDist(p, roadHit: roadHit, city: city)
            } else {
                rd = c.riverDist
            }
            if rd < route.riverHalfWidth + 30 {
                // The river: a channel with stone embankments. Roads cross it on bridges, so the ground stays down.
                let channel = 1 - sstep(route.riverHalfWidth - 4, route.riverHalfWidth + 2, rd)
                h = mix(h, wl - 7, channel)
                carve = max(carve, channel)
            }
        }
        if !lakes.isEmpty {
            // A lake: the ground dips below its water over a few metres of bank (a map's lake may say how many, and how deep).
            let banks = lakeBanks
            let rim: Float = banks.first.map { banks.reduce($0.bank) { max($0, $1.bank) } } ?? 8
            let reach = deepLakes.isEmpty ? rim : max(rim, Self.deepRim)
            let bare = h
            let onIsland = city?.islands.contains(p) ?? false
            lakes.forEachCandidate(p, margin: reach) { k in
                // A lake under a ridden bridge lies in a valley: its bank falls over a wider rim.
                let deep = deepLakes.contains(Int(k))
                let own = Int(k) < banks.count ? banks[Int(k)] : nil
                let rimK = deep ? Self.deepRim : (own?.bank ?? rim)
                let lake = lakes.polys[Int(k)]
                guard lake.inBounds(p, margin: rimK) else { return }
                var sd = lake.signedDistance(p)
                // An island is land: the dip stops at its shore.
                // On an island the water is as far away as its shore (islands.signedDistance is negative inside).
                if onIsland { sd = max(sd, -(city?.islands.signedDistance(p, band: rimK) ?? -sd)) }
                guard sd < rimK, Int(k) < lakeLevels.count else { return }
                let level = lakeLevels[Int(k)]
                var dip = 1 - sstep(-rimK * (deep ? 0.4 : 0.75), rimK, sd)
                // On land the road keeps its ground (its embankment to the bridge), so nothing beside it sinks; only the
                // water under the bridge reaches in under it.
                if deep && sd > 0 { dip *= sstep(RouteMap.halfWidth + 3, RouteMap.halfWidth + 16, d) }
                h = min(h, mix(h, level - (own?.depth ?? 1.2), dip))
                carve = max(carve, dip)
            }
            // A city's water well under the ground round it (a canal in its cutting) lies between banks as wide as they're
            // high, slopes grass and trees stand on rather than an 8 m cliff; not by a road or a building, which keep theirs.
            let open = city == nil || onIsland ? 0 : sstep(RouteMap.halfWidth + 10, RouteMap.halfWidth + 24, d)
            if let city, open > 0 {
                var cut = h
                lakes.forEachCandidate(p, margin: Self.cuttingRim) { k in
                    guard Int(k) < lakeLevels.count, !deepLakes.contains(Int(k)) else { return }
                    let level = lakeLevels[Int(k)], wide = min(1.6 * (bare - level), Self.cuttingRim)
                    guard wide > rim, lakes.polys[Int(k)].inBounds(p, margin: wide) else { return }
                    let sd = lakes.polys[Int(k)].signedDistance(p)
                    guard sd < wide else { return }
                    let bank = rim + (wide - rim) * open * sstep(3, 15, city.buildingsIndex.signedDistance(p, band: 15))
                    guard sd < bank else { return }
                    cut = min(cut, mix(bare, level - 1.2, 1 - sstep(-rim * 0.75, bank, sd)))
                }
                h = cut
            }
        }
        // Country that isn't this world's (`FieldGrid.sinks`), under the sea.
        if c.keep < 1, let wl = waterLevel { h = mix(min(h, wl - Self.sunk), h, c.keep) }
        h = mix(roadH - 0.18, h, carve)
        // (A bank down to water beside a road starts from higher ground, and brought it back up to the road's surface.)
        if roadHit != nil, d < RouteMap.halfWidth + verge { h = min(h, roadH - 0.18) }
        return Ground(h: h, weights: c.weights, roadDist: d, sea: c.sea, nearLine: line, rise: h - (roadH - 0.18), joint: joint)
    }

    /// The roughness a height grid carries on top (`world.terrain.roughness`): each region's biome roughness, as a map
    /// without a grid has it (faded in from the roads, damped towards the sea and gone under it), its noise laid out in
    /// the map's own frame (`q`) with the map's seed, so it's the same whichever route the map is ridden on.
    func roughness(_ c: FieldGrid.Value, near d: Float, seed base: UInt32, frame q: SIMD2<Float>) -> Float {
        var r: Float = 0
        for b in 0..<Biome.count where c.weights[b] > 0.015 {
            let biome = Biome(rawValue: b)!
            r += c.weights[b] * (biome == .mars ? marsDetail(q.x, q.y, near: d, seed: base)
                                                : relief(biome, q.x, q.y, near: d, far: c.roadDist, seed: base))
        }
        if c.sea > 0.001 {
            r *= 1 - 0.92 * sstep(0.2, 0.6, c.sea)
            if waterLevel != nil { r *= 1 - sstep(0.3, 0.62, c.sea + Noise.fbm(q.x / 320, q.y / 320, base &+ 77) * 0.2) * sstep(16, 85, d) }
        }
        return r
    }

    /// Mars on a map's own heights: a real place's ground (Velora's is Jezero crater, from its survey), whose craters, mesas
    /// and rolls are in the grid already. Only what's finer than its cells goes on top: a few metres of rubble and ripple.
    private func marsDetail(_ x: Float, _ z: Float, near d: Float, seed base: UInt32) -> Float {
        let r = sstep(RouteMap.halfWidth + 3, 150, d)
        let s = base &+ UInt32(Biome.mars.rawValue) &* 7919
        return (Noise.fbm(x / 90, z / 90, s &+ 1) * 3 + Noise.fbm(x / 28, z / 28, s &+ 5) * 0.8) * r
    }

    private func relief(_ b: Biome, _ x: Float, _ z: Float, near d: Float, far: Float, seed base: UInt32? = nil) -> Float {
        let r = sstep(RouteMap.halfWidth + 3, 150, d)
        let s = (base ?? seed) &+ UInt32(b.rawValue) &* 7919
        switch b {
        case .coast:
            let dunes = Noise.ridged(x / 140, z / 140, s &+ 1, octaves: 2) * 6
            return (Noise.fbm(x / 260, z / 260, s) * 14 + 9 + dunes) * r
        case .village:
            return (Noise.fbm(x / 520, z / 520, s) * 28 + Noise.fbm(x / 150, z / 150, s &+ 1) * 6) * r
        case .forest:
            return (Noise.fbm(x / 420, z / 420, s) * 46 + Noise.ridged(x / 300, z / 300, s &+ 2, octaves: 3) * 36) * r
        case .desert:
            let n = Noise.fbm(x / 760, z / 760, s, octaves: 3) * 1.7 + 0.4
            let lv = max(n, 0) * 3
            let fl = lv.rounded(.down)
            let terrace = fl + sstep(0.78, 1, lv - fl)
            let mesa = terrace * 46 * sstep(60, 420, far)
            let dunes = Noise.ridged(x / 95, z / 95, s &+ 3, octaves: 2) * 7
            return (mesa + dunes) * r
        case .alpine:
            let m = Noise.ridged(x / 950, z / 950, s, octaves: 5)
            return (pow(m, 1.7) * 580 * sstep(40, 760, far) + Noise.fbm(x / 210, z / 210, s &+ 4) * 18) * r
        case .snow:
            let m = Noise.ridged(x / 860, z / 860, s, octaves: 4)
            return (pow(m, 1.5) * 470 * sstep(40, 660, far) + Noise.fbm(x / 240, z / 240, s &+ 5) * 22) * r
        case .city:
            return Noise.fbm(x / 600, z / 600, s) * 2 * r
        case .grid:
            let n = Noise.fbm(x / 380, z / 380, s, octaves: 3)
            return pow(abs(n), 1.15) * 150 * sstep(20, 320, far) * r
        case .mars:
            // Rolling regolith, impact craters of two sizes with raised rims, and far-off mesas.
            let roll = Noise.fbm(x / 380, z / 380, s) * 22 + Noise.fbm(x / 90, z / 90, s &+ 1) * 3
            let mesa = Noise.fbm(x / 900, z / 900, s &+ 2, octaves: 3)
            let mesas = pow(max(mesa - 0.15, 0), 0.9) * 170 * sstep(200, 700, far)
            let craters = Self.craters(x, z, s, size: 420, depth: 16) * sstep(60, 260, far) + Self.craters(x, z, s &+ 9, size: 130, depth: 5) * sstep(25, 110, far)
            return (roll + mesas + craters) * r
        }
    }

    /// Bowls with raised rims, one every few cells of `size` metres, in [-depth, +depth*0.35].
    static func craters(_ x: Float, _ z: Float, _ seed: UInt32, size: Float, depth: Float) -> Float {
        let cx = (x / size).rounded(.down), cz = (z / size).rounded(.down)
        var h: Float = 0
        for j in -1...1 {
            for i in -1...1 {
                let ci = Int32(cx) + Int32(i), cj = Int32(cz) + Int32(j)
                let k = Noise.hash(ci, cj, seed)
                guard k % 5 < 2 else { continue }
                let ox = Float((k >> 8) & 0xFF) / 255, oz = Float((k >> 16) & 0xFF) / 255
                let r = size * (0.14 + Float((k >> 24) & 0xFF) / 255 * 0.22)
                let centre = SIMD2((cx + Float(i) + ox) * size, (cz + Float(j) + oz) * size)
                let d = simd_distance(SIMD2(x, z), centre)
                guard d < r * 1.6 else { continue }
                let bowl = d < r ? -(1 - (d / r) * (d / r)) : 0
                let rim = exp(-pow((d - r) / (r * 0.22), 2)) * 0.35
                h += (bowl + rim) * depth
            }
        }
        return h
    }

    // MARK: Colour

    private static func c(_ hex: UInt32) -> SIMD3<Float> { Atmosphere.lin(hex) }
    private static let strata: [SIMD3<Float>] = [0xF0C987, 0xE39A5A, 0xC9693C, 0xB4523A, 0xE7B27C, 0xD27A48].map(c)

    /// Albedo of the ground (linear), from height, steepness (0 flat … 1 cliff) and biome. `footprint`: how much ground
    /// (metres) the colour stands for, the spacing of the vertices or texels it goes on, so detail finer than that
    /// (a hedgerow, a field's rows) is averaged in rather than caught or missed sample by sample.
    public func groundColor(_ g: Ground, x: Float, z: Float, slope: Float, footprint: Float = 0) -> SIMD3<Float> {
        groundLook(g, x: x, z: z, slope: slope, footprint: footprint).colour
    }

    /// The ground's colour (`groundColor`), and what it's made of for its photographs (`GroundPhotos`): `surface.x` how
    /// dry it is (snow −1, grass 0, soil ½, sand 1), `surface.y` how covered (paving −1, a road's shoulder −½, open
    /// ground 0, forest floor 1). Both blend between the ground's vertices as its colours do, and follow the colours'
    /// own reasons: a field's crop, a beach's height over the sea, the snow line, a city's parks and pavements.
    /// `bare`: without a country road's verge or its tarmac, where the ground's shader draws the verge itself (`vergeOut`).
    public func groundLook(_ g: Ground, x: Float, z: Float, slope: Float, footprint: Float = 0,
                           bare: Bool = false) -> (colour: SIMD3<Float>, surface: SIMD2<Float>) {
        var col = SIMD3<Float>(repeating: 0)
        // Paved countries (a town's streets) apart from the open ones: halfway between paving and grass would be a road's
        // shoulder, and a town's whole wide border gravel. Each spot is one or the other, in a ragged edge.
        var surf = SIMD2<Float>(repeating: 0), pavedSurf = surf
        var open: Float = 0, pavedShare: Float = 0
        for b in 0..<Biome.count where g.weights[b] > 0.015 {
            var s = SIMD2<Float>(repeating: 0)
            col += g.weights[b] * biomeColor(Biome(rawValue: b)!, g, x, z, slope, footprint, surface: &s)
            if s.y <= -0.75 { pavedSurf += g.weights[b] * s; pavedShare += g.weights[b] } else { surf += g.weights[b] * s; open += g.weights[b] }
        }
        let total = g.weights.sum()
        if total > 0 { col /= total }
        if open > 0 { surf /= open }
        if pavedShare > 0 {
            pavedSurf /= pavedShare
            let share = pavedShare / (pavedShare + open)
            surf = open > 0 ? mix2(surf, pavedSurf, sstep(0.46, 0.54, share + Noise.gradient(x / 19, z / 19, seed &+ 613) * 0.18)) : pavedSurf
        }
        let soil = SIMD2<Float>(0.5, 0), sand = SIMD2<Float>(1, 0), paved = SIMD2<Float>(0.5, -1)
        // A real city: its streets, parks, gardens and yards (`cityLook`), and mud at the lakes' edges.
        // (`bare`: parkland is grass right up to the road you ride, and under it.)
        let lawn = bare && g.roadDist < RouteMap.halfWidth + 2 && city?.inParkland(SIMD2(x, z)) ?? false
        if let city, g.roadDist > RouteMap.halfWidth || lawn {
            let p = SIMD2(x, z)
            (col, surf) = cityLook(city, p, footprint: footprint, streets: !lawn)
            // Mud at the water's edge: round the lake, and round an island's shore (an island is otherwise grass).
            let onIsland = city.islands.contains(p)
            if onIsland {
                if city.islands.signedDistance(p, band: 6) > -2.5 { col = col + (Self.c(0x6A5F52) - col) * 0.8; surf = mix2(surf, soil, 0.8) }
            } else if !lakes.isEmpty, lakes.signedDistance(p, band: 10) < 4 {
                col = col + (Self.c(0x6A5F52) - col) * 0.8
                surf = mix2(surf, soil, 0.8)
            }
        } else if !lakeBanks.isEmpty, g.roadDist > RouteMap.halfWidth {
            // A lake's shore in its own colour (shingle, mud, sand) at the water's edge: the land's lakes, or a map file's.
            let p = SIMD2(x, z)
            for (k, lake) in lakes.polys.enumerated() where k < lakeBanks.count {
                guard let shore = lakeBanks[k].shore, lake.inBounds(p, margin: 12) else { continue }
                let sd = lake.signedDistance(p)
                if sd < 12 { col = col + (shore - col) * (1 - sstep(2, 12, sd)); surf = mix2(surf, soil, 1 - sstep(2, 12, sd)) }
            }
        }
        // A map's own sea floor (its height grid under the sea): the sea bed in the sea's own colours (the map looks
        // down through the water), the islets' rock and green, and a beach wherever the land comes down to the sea: wet
        // sand, then pale dry sand.
        if hasSeaFloor, let v = land, let wl = waterLevel, g.roadDist > RouteMap.halfWidth + 3 {
            let above = g.h - wl
            let n = Noise.gradient(x / 37, z / 37, seed &+ 901) * 0.5 + 0.5
            if above < 0.25, g.sea > 0.001 || (fields.sinks && fields.sample(SIMD2(x, z)).keep < 0.5) {
                // (Mars's shore is its own dust running down into dark basalt, not a beach and a turquoise shelf.)
                let mars = sstep(0.3, 0.6, g.weights[Biome.mars.rawValue]), own = col
                if above < -0.2 {
                    let p = SIMD2(x, z)
                    col = Self.seaColor(depth: -above, reef: above > -9 ? v.reef(p, offshore: -fields.sample(p).shore) : 0)
                } else {
                    col = Self.c(0xF1EEE2)
                }
                if mars > 0 { col = mix3(col, above < -0.2 ? Self.asphalt(.mars) * 0.5 : own, mars) }
                surf = mix2(sand, soil, mars)
            } else if g.sea > 0.8 {
                let wooded = v.islet(at: SIMD2(x, z))?.wooded ?? false
                if above < 0.9 {
                    col = Self.c(0x5C574E)
                    surf = soil
                } else if slope > 0.3 || above < 2 {
                    if g.weights[Biome.desert.rawValue] > 0.4 {
                        col = Self.strata[(Int((g.h / 7 + n * 0.6).rounded(.down)) & 0x7FFF) % Self.strata.count] * 0.85
                    } else {
                        col = mix3(Self.c(0x8D8474), Self.c(0x6C645A), n)
                    }
                    surf = soil
                } else {
                    col = wooded ? mix3(Self.c(0x4E7F3A), Self.c(0x6E9A48), n) : mix3(Self.c(0x9BA25F), Self.c(0xB8AB7A), n)
                    surf = wooded ? SIMD2(0, 1) : SIMD2(0.15, 0)
                }
            } else if slope < 0.4 {
                let top = 2.7 + n * 1.3
                let wild = g.weights[Biome.mars.rawValue] + g.weights[Biome.grid.rawValue]
                if above < top, wild < 0.5 {
                    let sandColour = mix3(Self.c(0xC6AC7C), mix3(Self.c(0xF3E2B6), Self.c(0xEBD6A2), n), sstep(0.35, 1.0, above))
                    let k = max(sstep(top - 0.9, top, above), wild * 2)
                    col = mix3(sandColour, col, k)
                    surf = mix2(sand, surf, k)
                }
            }
        }
        // A river's channel: wet foreshore mud and shingle where the bank shows above the water.
        if route.riverHalfWidth > 0 {
            let rd = riverDist(SIMD2(x, z))
            col = col + (Self.c(0x6A5F52) - col) * (1 - sstep(route.riverHalfWidth - 3, route.riverHalfWidth + 1, rd))
            surf = mix2(surf, soil, 1 - sstep(route.riverHalfWidth - 3, route.riverHalfWidth + 1, rd))
        }
        // A map's theme.json ground colour: the country keeps its own light and shade, in the theme's colour. Under a
        // texture of the map's own, the colour (white if none) in that light and shade alone: the texture is the ground.
        // Built of blocks, the country keeps its colours under the texture (each block grass, rock, sand or snow as the
        // country is there), the texture the blocks' pattern.
        if groundTextured, blocks == nil {
            let lum = simd_dot(col, SIMD3(0.2126, 0.7152, 0.0722))
            col = (groundTint ?? .one) * (0.72 + 0.56 * min(lum / 0.25, 1))
        } else if let tint = groundTint {
            let lum = simd_dot(col, SIMD3(0.2126, 0.7152, 0.0722))
            col = mix3(col, tint * (0.6 + 0.8 * min(lum / 0.2, 1.5)), 0.8)
        }
        // A village's heart: paving from the road to the doors, in its setts' colour, in place of the verge.
        let heart = villagePaving(g, SIMD2(x, z))
        if heart > 0 {
            col = mix3(col, Self.roadColor(.cobbles, dominant(g.weights)) * 0.92, heart)
            surf = mix2(surf, paved, heart)
        }
        // Verge: a strip of gravel, sand, snow or pavement either side of the tarmac (not on a map's own ground texture).
        let drawn = bare && vergeOut(g, SIMD2(x, z)) != nil
        let verge = groundTextured || drawn ? 0 : (1 - sstep(RouteMap.halfWidth + 1.2, RouteMap.halfWidth + 3.2, g.roadDist)) * (1 - heart)
        // A real city's open parkland (Richmond Park) has park roads: a country road's worn edge, not a pavement.
        var edge = dominant(g.weights)
        if edge == .city, g.roadDist < RouteMap.halfWidth + 3.2, city?.inParkland(SIMD2(x, z)) ?? false { edge = .village }
        var shoulder = Self.vergeSurface(edge, aboveSnowline: g.h > snowline)
        // By the sea the verge is sand; on the hills behind it, a country road's gravel and dirt.
        var beach: Float = 1
        if edge == .coast, g.roadDist < RouteMap.halfWidth + 3.2 {
            beach = beachy(g, SIMD2(x, z))
            shoulder = mix2(Self.vergeSurface(.village, aboveSnowline: false), shoulder, beach)
        }
        if verge > 0 {
            let shade = Noise.gradient(x / 37, z / 37, seed &+ 901) * 0.5 + 0.5
            var v = Self.vergeColor(edge, aboveSnowline: g.h > snowline, shade)
            if beach < 1 { v = mix3(country.verge.at(shade), v, beach) }
            col = col + (v - col) * verge
            surf = mix2(surf, shoulder, verge)
        }
        // Under the road itself: its tarmac, so a road beyond the roadside's reach (drawn only so far ahead) still
        // reads as a road in the distance, not a pale strip that turns dark as it arrives. (Its photographs are the
        // shoulder's: the road's own mesh lies over it close to, and the ground just past its edge is the shoulder.)
        let tar = drawn ? 0 : 1 - sstep(RouteMap.halfWidth - 0.8, RouteMap.halfWidth + 0.6, g.roadDist)
        if tar > 0 {
            col = col + (roadColour(roadSurface(at: SIMD2(x, z), height: g.h), g.weights) - col) * tar
            if !groundTextured { surf = mix2(surf, shoulder, tar) }
        }
        return (col, surf)
    }

    /// Metres beyond the edge of the nearest country road (negative under it), where its verge is grass and gravel that the
    /// ground's photographs can draw to the centimetre (`GroundPhotos`' `verge`): by the sea, in farmland, in woods and in
    /// the mountains below the snow. Nil in towns, deserts, snow and other worlds, whose verges are in the ground's colours.
    public func vergeOut(_ g: Ground, _ p: SIMD2<Float>) -> Float? {
        guard !groundTextured, blocks == nil else { return nil }
        switch dominant(g.weights) {
        case .coast, .village, .forest: break
        case .alpine: if g.h > snowline { return nil }
        case .city: guard city?.inParkland(p) ?? false else { return nil }
        default: return nil
        }
        // (A village's paved heart runs to its doors.)
        let out = g.roadDist - RouteMap.halfWidth
        // (Nor is there gravel at the foot of a bank, well under the road: its turf runs on into the field.)
        if out > -1.5, out < 5, let hit = index.nearest(p, within: RouteMap.halfWidth + 5), hit.height - g.h > 0.35 {
            return out + (hit.height - g.h - 0.35) * 6
        }
        return out + villagePaving(g, p) * 12
    }

    /// What the ground's shader is told of the country a spot is in (`GroundPhotos.country`), added to `groundLook`'s
    /// `surface.x` as it's put in a mesh: 4 on Mars, 4 off in the grid country, whose grounds it draws their own way.
    public static func countryMark(_ weights: BiomeMix) -> Float {
        weights[Biome.mars.rawValue] >= 0.5 ? 4 : (weights[Biome.grid.rawValue] >= 0.5 ? -4 : 0)
    }

    /// `groundLook`'s `surface` as it's put in a mesh: the country's mark on it, and on open ground above the snow line its
    /// cover up to 1, which is how the shader knows bare rock there from a green country's (`CragShader`).
    public func marked(_ surface: SIMD2<Float>, _ g: Ground) -> SIMD2<Float> {
        var out = surface
        if surface.y >= 0 {
            out.y = max(out.y, min(1, g.weights[Biome.snow.rawValue] + g.weights[Biome.alpine.rawValue] * sstep(-45, 5, g.h - snowline)))
        }
        out.x += Self.countryMark(g.weights)
        return out
    }

    /// What the verge either side of the tarmac is made of in each biome (`groundLook`'s surface): a shoulder of gravel
    /// and dirt, sandy by the sea and in the desert, snow above the snow line, pavement in a city.
    static func vergeSurface(_ b: Biome, aboveSnowline: Bool) -> SIMD2<Float> {
        switch b {
        case .desert: SIMD2(0.8, -0.5)
        case .snow: SIMD2(-1, 0)
        case .alpine where aboveSnowline: SIMD2(-1, 0)
        case .city, .grid: SIMD2(0.5, -1)
        case .coast: SIMD2(0.6, -0.5)
        case .mars: SIMD2(0.5, -0.5)
        default: SIMD2(0, -0.5)
        }
    }

    /// The road's colour (linear albedo) here: the map's own (theme.json's `road.color`), or the surface's in its country.
    public func roadColour(_ kind: RoadSurface, _ b: Biome) -> SIMD3<Float> { roadTint ?? Self.roadColor(kind, b) }

    /// The same where countries mix (`biomeWeights`): the tarmac blends from one's to the next's over the whole border.
    /// Other surfaces are the dominant one's.
    public func roadColour(_ kind: RoadSurface, _ mix: BiomeMix) -> SIMD3<Float> {
        roadTint ?? (kind == .tarmac ? CountryLook.base.road(mix).tarmac : Self.roadColor(kind, dominant(mix)))
    }

    public func roadColour(_ kind: RoadSurface, _ mix: BiomeMix, slot: Int) -> SIMD3<Float> {
        if slot > 0, slot <= zoneRoadTints.count, let t = zoneRoadTints[slot - 1] { return t }
        return roadColour(kind, mix)
    }

    /// How the tarmac at `p` has worn (`CountryBook.Road.wear`): its countries', or a village street's.
    public func roadWear(_ mix: BiomeMix, at p: SIMD2<Float>) -> SIMD2<Float> {
        let own = CountryLook.base.road(mix).wear
        guard let hit = land?.village(at: p), hit.t < 1 else { return own }
        let town = CountryLook.base.roads[Biome.city.rawValue].wear.x
        return SIMD2(own.x + (max(own.x, town) - own.x) * (1 - sstep(0.7, 1, hit.t)), own.y)
    }

    /// The road's colour in a zone's road (`slot` from `roadSlot`; 0 the theme's own).
    public func roadColour(_ kind: RoadSurface, _ b: Biome, slot: Int) -> SIMD3<Float> {
        if slot > 0, slot <= zoneRoadTints.count, let t = zoneRoadTints[slot - 1] { return t }
        return roadColour(kind, b)
    }

    // MARK: Zones

    /// Metres round the lap (along the main road) of a point `s` metres along road `line`: a fork's alternative stands
    /// for the stretch of the main road it leaves, in proportion.
    public func lapS(line: Int, s: Double) -> Double {
        guard line >= 0, route.main.length > 0 else { return s }
        guard let f = course.forks.first(where: { $0.id == line }), f.altLength > 0 else { return s }
        return f.baseStart.truncatingRemainder(dividingBy: route.main.length) + s / f.altLength * f.mainLength
    }

    /// The next edge of a zone's road along road `line` after `s` (the main road's only), within 4 m; nil if none.
    public func roadEdge(line: Int, after s: Double) -> Double? {
        guard let zones, !zones.roads.isEmpty, line == -1 else { return nil }
        let L = zones.length, base = (s / L).rounded(.down) * L
        var best: Double?
        for edge in zones.roadEdges {
            for e in [base + edge, base + L + edge] where e > s + 0.05 && e < s + 4 { best = min(best ?? e, e) }
        }
        return best
    }

    /// The colour (linear, as bright as the power zones' are drawn) of the glowing lines along a road's edges here: the
    /// theme's `road.lines`, or its zone road's; nil for the power zones' colours. The island's other roads keep theirs.
    public func roadLines(line: Int, s: Double) -> SIMD3<Float>? {
        guard line < 1000, let theme = design.theme else { return nil }
        var c = theme.road.lines
        let slot = roadSlot(line: line, s: s)
        if slot > 0, let z = zones, slot <= z.roads.count, let own = z.roads[slot - 1].lines { c = own }
        return c.map { Atmosphere.lin($0, 1.6) }
    }

    /// Which zone's road a point of road `line` has (theme.json's zones: 0 the theme's own, else 1 + its place among
    /// the zones that give the road), its edges exact. The island's other roads keep the theme's.
    public func roadSlot(line: Int, s: Double) -> Int {
        guard let zones, !zones.roads.isEmpty, line < 1000 else { return 0 }
        return zones.roadSlot(at: lapS(line: line, s: s))
    }

    /// The verge either side of the tarmac in each biome: gravel, sand, snow or pavement.
    public static func vergeColor(_ b: Biome, aboveSnowline: Bool, _ n: Float = 0.5) -> SIMD3<Float> {
        switch b {
        case .desert: c(0xD9B07A)
        case .snow: c(0xF4F8FC)
        case .city: c(0xB8B4AE)
        case .coast: CountryLook.base.vergeCoast.at(n)
        case .grid: c(0x1A0A30)
        case .mars: c(0x9A5A3A)
        case .alpine where aboveSnowline: c(0xF0F4F8)
        default: CountryLook.base.verge.at(n)
        }
    }

    /// The road's tarmac in each biome (Base/country.json's `roads`).
    public static func asphalt(_ b: Biome) -> SIMD3<Float> { CountryLook.base.roads[b.rawValue].tarmac }

    /// A biome's colour here, and in `surface` what its ground is made of (`groundLook`).
    private func biomeColor(_ b: Biome, _ g: Ground, _ x: Float, _ z: Float, _ slope: Float, _ footprint: Float,
                            surface: inout SIMD2<Float>) -> SIMD3<Float> {
        let n = Noise.gradient(x / 37, z / 37, seed &+ 901) * 0.5 + 0.5
        let wl = waterLevel ?? -10_000
        let above = g.h - wl
        let soil = SIMD2<Float>(0.5, 0), sand = SIMD2<Float>(1, 0)
        switch b {
        case .coast:
            surface = sand
            if above < -1.5 { return Self.c(0x2A9AA8) }
            if above < 0.5 { return Self.c(0xF4F1E6) }
            if above < 1.2 { return Self.c(0xD8BE8A) }
            if above < 4.5 + n * 2 { return Self.c(0xF2DDA8) }
            surface = soil
            let bare = rockiness(slope, n, plain: 0.45)
            if bare >= 1 { return country.rockCoast.at(n) }
            // Grass, drying out in drifts a hundred metres across, and low scrub in dark clumps through the drier ground
            // (its average share where the ground's drawn too coarsely to show a clump).
            let broad = Noise.fbm(x / 110, z / 110, seed &+ 907, octaves: 2)
            var cover = mix3(country.coastGrass.at(n), country.coastDry.at(n), sstep(-0.15, 0.45, broad) * 0.7)
            let clump = mix(sstep(0.12, 0.42, Noise.gradient(x / 16, z / 16, seed &+ 911)), 0.28, sstep(10, 30, footprint))
            let scrub = clump * sstep(-0.3, 0.2, broad) * 0.85
            cover = mix3(cover, country.coastScrub.at(n), scrub)
            let dune = sstep(0.05, 0.5, g.sea)
            surface = mix2(mix2(SIMD2(dune * 0.9, 0), SIMD2(0.1, 0.6), scrub * (1 - dune)), soil, bare)
            return mix3(mix3(cover, Self.c(0xD9CC8E), dune * 0.7), country.rockCoast.at(n), bare)
        case .village:
            surface = soil
            if above < 1.2 { return Self.c(0xBFAE82) }
            let bare = rockiness(slope, n, plain: 0.55)
            if bare >= 1 { return country.rockVillage.at(n) }
            var cover = fieldColor(x, z, n: n, roadDist: g.roadDist, footprint: footprint, slope: slope, surface: &surface)
            // Along a village's street the ground is gardens and greens, not crops: no lavender or wheat under the
            // houses. Behind the gardens, and towards the village's edge, the fields carry on.
            let gardens = villageGardens(g, SIMD2(x, z))
            if gardens > 0 {
                surface = mix2(surface, .zero, gardens)
                cover = mix3(cover, country.gardens.at(n), gardens)
            }
            surface = mix2(surface, soil, bare)
            return mix3(cover, country.rockVillage.at(n), bare)
        case .forest:
            surface = soil
            if above < 1.2 { return Self.c(0x9C9070) }
            // Most of the way to rock on the steep, never all: moss and roots hold on in a wood. (The canopy darkens the
            // floor where the wood's closed: `Forests.canopyLook`.)
            let bare = rockiness(slope, n, plain: 0.55) * 0.8
            // And in a village in the woods, gardens and greens along its streets, as in any other.
            let gardens = villageGardens(g, SIMD2(x, z))
            // (Its floor is litter and moss up all but the steepest banks: called soil, they're drawn as rock breaking through turf.)
            surface = mix2(SIMD2(0, 1 - gardens), soil, rockSlopes == nil ? bare : bare * sstep(0.26, 0.4, slope))
            return mix3(mix3(country.forestFloor.at(n), country.gardens.at(n), gardens), country.rockForest.at(n), bare)
        case .desert:
            surface = soil
            // The steep in the red rock's one colour: its beds are the shader's (`CragShader`), which a triangle is too
            // big to show.
            let cut = sstep(0.14, 0.32, slope)
            surface = mix2(SIMD2(0.85, 0), soil, cut)
            return mix3(country.desertSand.at(n), country.rockDesert.at(n), cut)
        case .alpine:
            let snowLine = snowline + (n - 0.5) * 60
            surface = SIMD2(-1, 0)
            let rock = country.rockAlpine.at(n)
            if g.h > snowLine {
                // Snow lies until the slope's too steep to hold it: in the gullies longest, and off the ribs first.
                let bare = rockiness(slope + ribs(x, z, slope: slope, footprint: footprint), n, plain: 0.62)
                surface = mix2(SIMD2(-1, 0), soil, bare)
                return mix3(Self.c(0xF2F6FA), rock, bare)
            }
            surface = soil
            // (Under the cliffs some of it is scree: `CragShader` gathers that into gullies.)
            // (Kilometres off it's rock: a wash of turf in that much haze is turquoise.)
            let bare = max(rockiness(slope, n, plain: 0.5), rockSlopes == nil ? 0 : sstep(0.1, 0.24, slope) * 0.42, sstep(30, 60, footprint) * sstep(0.06, 0.17, slope))
            if bare >= 1 { return rock }
            if above < 1.2 { return Self.c(0x8A9070) }
            surface = mix2(.zero, soil, bare)
            // Exposed spurs dry out first. Cooler, darker folds make a
            // hillside readable from across the valley without extra geometry.
            let cover = Noise.gradient(x / 39, z / 21, seed &+ 81)
            let grass = mix3(country.alpineGrass.at(n), country.alpineDry.at(n), sstep(0.12, 0.4, slope + cover * 0.17))
            return mix3(grass, rock, bare)
        case .snow:
            let bare = rockiness(slope + ribs(x, z, slope: slope, footprint: footprint), n, plain: 0.58)
            surface = mix2(SIMD2(-1, 0), soil, bare)
            return mix3(mix3(Self.c(0xF4F8FC), Self.c(0xD6E4F4), n * 0.7), country.rockSnow.at(n), bare)
        case .city:
            // The town's back streets, its yards and parks between them (`BackstreetGrid`); plain paving without a plan.
            // Out past the last of its blocks, and on slopes too steep to build on, it's grass, not paving.
            if let grid = backstreets(.city) {
                let built = grid.built(weight: g.weights[Biome.city.rawValue], slope: slope, ragged: Noise.gradient(x / 19, z / 19, seed &+ 613))
                if let look = grid.look(at: SIMD2(x, z), n: n, footprint: footprint, town: built.town, level: built.level) {
                    surface = look.surface
                    return look.colour
                }
            }
            surface = SIMD2(0.5, -1)
            return mix3(Self.c(0x6E7078), Self.c(0x8D8F96), n)
        case .grid:
            surface = SIMD2(0.5, -1)
            return Self.c(0x12061F)
        case .mars:
            surface = soil
            let cut = sstep(0.20, 0.36, slope)
            // Cliffs in beds: basalt, red rock and a thin pale one, each a few metres thick and wandering a little.
            var rock = country.rockMars.at(n)
            if cut > 0 {
                let bed = (g.h / 11 + n * 0.7) - (g.h / 11 + n * 0.7).rounded(.down)
                rock = mix3(rock, country.marsBasalt.at(n), sstep(0.30, 0.38, bed) * (1 - sstep(0.62, 0.70, bed)) * 0.85)
                rock = mix3(rock, country.marsPale.at(n), sstep(0.78, 0.83, bed) * (1 - sstep(0.92, 0.97, bed)) * 0.6)
                if cut >= 1 { return rock }
            }
            // The floor: red soil under drifts of dust; dark basalt swept bare in broad flats and on every rise; and the
            // palest dust in the level hollows, drawn out down the wind.
            let broad = Noise.fbm(x / 150, z / 150, seed &+ 71, octaves: 3)
            let wind = Noise.fbm((x + z * 0.35) / 90, (z - x * 0.35) / 22, seed &+ 73, octaves: 2)
            var floor = mix3(country.marsSoil.at(n), country.marsDust.at(n), sstep(-0.35, 0.45, broad * 0.5 + wind * 0.7))
            let bare = sstep(-0.05, 0.15, -broad + wind * 0.45 + sstep(0.08, 0.26, slope) * 0.35)
            floor = mix3(floor, country.marsBasalt.at(n), bare * 0.92)
            floor = mix3(floor, country.marsPale.at(n), sstep(0.10, 0.34, broad * 0.8 + wind * 0.55) * (1 - sstep(0.05, 0.16, slope)) * 0.75)
            return mix3(floor, rock, cut)
        }
    }

    // MARK: The countryside's fields

    /// What a field grows, or that it's a wood: its colour and rows on the ground, and what the trees put in it.
    public enum Crop: Sendable { case pasture, hay, wheat, barley, ploughed, greenCrop, rapeseed, vineyard, olives, sunflowers, lavender, wood }

    /// The field at a point of the countryside. Farms are irregular plots (a jittered Voronoi, its edges gently
    /// warped so none runs ruler-straight for long), and each farm is cut into rectangular fields along its own lie,
    /// some big and some small, so the country is a patchwork of shapes and sizes rather than a grid.
    public struct FieldPlot: Sendable {
        public var crop: Crop
        /// A random number for the field (its shade).
        public var id: UInt32
        /// Metres to the field's nearest boundary.
        public var edge: Float
        /// What runs along that boundary: a hedgerow, a farm track, or (neither) a grass margin.
        public var hedge: Bool
        public var track: Bool
        /// The way the field's rows run (unit, world x/z).
        public var rows: SIMD2<Float>
    }

    public func fieldPlot(_ x: Float, _ z: Float) -> FieldPlot { fieldPlot(at: SIMD2(x, z) + fieldShift, world: SIMD2(x, z)) }

    /// Where the fields are laid out from: on the island, its own fixed ground (whichever route laid the island into
    /// this world, and whatever the course's seed), so its farms are the same every ride, on the map and in the drawn
    /// map's image; elsewhere the course's world.
    public var fieldShift: SIMD2<Float> { land != nil ? SIMD2(Float(route.centre.x), Float(route.centre.y)) : .zero }
    private var fieldSeed: UInt32 { land != nil ? 0x0B1C_A5E5 : seed }

    /// A 32-bit mix (MurmurHash3's finaliser), so neighbouring fields' numbers have nothing in common.
    @inline(__always) private static func scramble(_ v: UInt32) -> UInt32 {
        var h = v
        h ^= h >> 16
        h = h &* 0x85EB_CA6B
        h ^= h >> 13
        h = h &* 0xC2B2_AE35
        h ^= h >> 16
        return h
    }

    /// The field at `q` on the fields' own ground; `world` is the same point in the world (for the region's feel).
    private func fieldPlot(at q: SIMD2<Float>, world: SIMD2<Float>) -> FieldPlot {
        let s = fieldSeed &+ 4441
        let x = q.x, z = q.y
        let wx = x + Noise.gradient(x / 260, z / 260, s) * 16 + Noise.gradient(x / 70, z / 70, s &+ 1) * 3
        let wz = z + Noise.gradient(x / 260 + 17.3, z / 260 - 4.1, s &+ 2) * 16 + Noise.gradient(x / 70 - 9.2, z / 70 + 3.3, s &+ 3) * 3
        let p = SIMD2(wx, wz)
        // The farm: the nearest of a jittered lattice of points; its boundary runs halfway to the next nearest.
        let size: Float = 330
        let ci = Int32((wx / size).rounded(.down)), cj = Int32((wz / size).rounded(.down))
        var d1 = Float.greatestFiniteMagnitude, d2 = d1
        var p1 = SIMD2<Float>.zero, p2 = p1
        var h1: UInt32 = 0, h2: UInt32 = 0
        for dj in Int32(-1)...1 {
            for di in Int32(-1)...1 {
                let i = ci &+ di, j = cj &+ dj
                let h = Noise.hash(i, j, s &+ 5)
                let q = SIMD2((Float(i) + 0.1 + 0.8 * Float(h & 0xFFFF) / 65536) * size,
                              (Float(j) + 0.1 + 0.8 * Float(h >> 16) / 65536) * size)
                let d = simd_distance_squared(p, q)
                if d < d1 {
                    d2 = d1; p2 = p1; h2 = h1
                    d1 = d; p1 = q; h1 = h
                } else if d < d2 {
                    d2 = d; p2 = q; h2 = h
                }
            }
        }
        var edge = (d2 - d1) / (2 * max(simd_distance(p1, p2), 1))
        var edgeID = Self.scramble(Noise.hash(Int32(bitPattern: min(h1, h2)), Int32(bitPattern: max(h1, h2)), s &+ 6))
        var inner = false
        // The farm's fields: a box in the farm's own lie, cut across its longer side again and again.
        let angle = Float((h1 >> 8) & 0xFF) / 256 * .pi
        let along = SIMD2(cos(angle), sin(angle)), across = SIMD2(-along.y, along.x)
        let l = SIMD2(simd_dot(p - p1, along), simd_dot(p - p1, across))
        var lo = SIMD2<Float>(repeating: -size), hi = SIMD2<Float>(repeating: size)
        var path = h1
        for depth in 0..<7 {
            let ext = hi - lo
            let long = max(ext.x, ext.y)
            let r = Self.scramble(path ^ (UInt32(depth) &* 0x27D4_EB2F) ^ s)
            if long < 120 || (long < 290 && r % 4 == 0) { break }
            let cutX = ext.x > ext.y * 1.3 ? true : (ext.y > ext.x * 1.3 ? false : (r & 0x100) != 0)
            let t = 0.32 + 0.36 * Float((r >> 16) & 0xFF) / 255
            if cutX {
                let cut = lo.x + ext.x * t
                if l.x < cut { hi.x = cut; path = path &* 0x9E37_79B1 &+ 1 } else { lo.x = cut; path = path &* 0x9E37_79B1 &+ 2 }
            } else {
                let cut = lo.y + ext.y * t
                if l.y < cut { hi.y = cut; path = path &* 0x9E37_79B1 &+ 3 } else { lo.y = cut; path = path &* 0x9E37_79B1 &+ 4 }
            }
        }
        // The nearest of the field's own cuts, if nearer than the farm's boundary (the box's outer sides aren't cuts).
        func cut(_ dist: Float, _ coord: Float, _ isCut: Bool, _ axis: Int32) {
            guard isCut, dist < edge else { return }
            edge = dist
            edgeID = Self.scramble(Noise.hash(Int32(bitPattern: h1), Int32(coord * 8) &+ axis, s &+ 8))
            inner = true
        }
        cut(l.x - lo.x, lo.x, lo.x > -size, 0)
        cut(hi.x - l.x, hi.x, hi.x < size, 0)
        cut(l.y - lo.y, lo.y, lo.y > -size, 1 << 20)
        cut(hi.y - l.y, hi.y, hi.y < size, 1 << 20)

        let id = Self.scramble(path ^ s)
        let r = Float(Self.scramble(id ^ 0x68E3_1DA4) & 0xFFFF) / 65536
        // Woods gather where the country is wilder; a livestock farm is all grass.
        let wild = Noise.fbm(x / 1100, z / 1100, s &+ 10, octaves: 2)
        let woods = 0.05 + 0.4 * sstep(0.05, 0.55, wild)
        let livestock = Self.scramble(h1) % 3 == 0
        let crop: Crop
        if Float(Self.scramble(id ^ 0xB529_7A4D) & 0xFFFF) / 65536 < woods {
            crop = .wood
        } else {
            switch land?.flavour(world) ?? .temperate {
            case .alpine:
                crop = r < 0.6 ? .pasture : (r < 0.88 ? .hay : (r < 0.95 ? .greenCrop : .ploughed))
            case .mediterranean:
                if livestock {
                    crop = r < 0.6 ? .pasture : .hay
                } else {
                    crop = r < 0.2 ? .vineyard : r < 0.32 ? .olives : r < 0.52 ? .wheat : r < 0.64 ? .ploughed
                        : r < 0.745 ? .sunflowers : r < 0.82 ? .lavender : r < 0.92 ? .pasture : .hay
                }
            default:
                if livestock {
                    crop = r < 0.7 ? .pasture : (r < 0.92 ? .hay : .greenCrop)
                } else {
                    crop = r < 0.24 ? .wheat : r < 0.38 ? .barley : r < 0.52 ? .ploughed : r < 0.68 ? .greenCrop
                        : r < 0.75 ? .rapeseed : r < 0.9 ? .pasture : .hay
                }
            }
        }
        let track = edgeID % 7 == 0
        let hedge = !track && (edgeID >> 8) % 100 < (inner ? 55 : 88)
        return FieldPlot(crop: crop, id: id, edge: edge, hedge: hedge, track: track, rows: (id >> 16) & 1 == 0 ? along : across)
    }

    /// How much of a footprint `f` metres wide, at `e` from a line, a band of half width `hw` along that line covers.
    @inline(__always) private static func band(_ e: Float, _ hw: Float, _ f: Float) -> Float {
        let w = max(f, 0.35)
        return max(0, min(hw, e + w / 2) - max(-hw, e - w / 2)) / w
    }

    /// The colour of the countryside's fields at a point: each field its crop's colour and rows, a grass margin round
    /// the arable ones, and along the boundaries hedgerows, farm tracks or a strip of rough grass.
    func fieldColor(_ wx: Float, _ wz: Float, n: Float, roadDist: Float, footprint f: Float, slope: Float = 0, surface: inout SIMD2<Float>) -> SIMD3<Float> {
        let q = SIMD2(wx, wz) + fieldShift
        let plot = fieldPlot(at: q, world: SIMD2(wx, wz))
        let x = q.x, z = q.y, fs = fieldSeed
        let mottle = Noise.gradient(x / 23, z / 23, fs &+ 12) * 0.5 + 0.5
        let shade = (0.93 + 0.14 * Float(plot.id >> 24) / 255) * (0.96 + 0.08 * n)
        let across = SIMD2(-plot.rows.y, plot.rows.x)
        let u = simd_dot(SIMD2(x, z), across)
        /// How much of the footprint the rows cover: rows `width` wide every `period` metres, averaged out when finer
        /// than the footprint.
        func rows(_ period: Float, _ width: Float) -> Float {
            let t = u / period
            let d = abs(t - t.rounded()) * period
            return mix(Self.band(d, width / 2, f), width / period, sstep(period * 0.4, period, f))
        }
        var col: SIMD3<Float>
        var margin: Float = 3
        // What each crop's ground is for its photographs: grass, the stubble and soil between rows, or a wood's floor.
        switch plot.crop {
        case .pasture: surface = .zero
        case .hay: surface = SIMD2(0.08, 0)
        case .greenCrop: surface = SIMD2(0.1, 0)
        case .rapeseed: surface = SIMD2(0.12, 0)
        case .wheat, .barley: surface = SIMD2(0.18, 0)
        case .sunflowers: surface = SIMD2(0.2, 0)
        case .lavender, .olives: surface = SIMD2(0.3, 0)
        case .vineyard: surface = SIMD2(0.38, 0)
        case .ploughed: surface = SIMD2(0.5, 0)
        case .wood: surface = SIMD2(0, 1)
        }
        switch plot.crop {
        case .pasture:
            // Pasture keeps long tonal bands of grazed and rough grass.
            col = country.pasture.at(mottle)
            col *= 1 - 0.1 * rows(22, 10)
            margin = 0
        case .hay:
            // Mown in wide stripes, up the field and back, wide enough for the ground's grid to hold them.
            col = country.hay.at(mottle) * (1 - 0.16 * rows(24, 12))
        case .wheat, .barley:
            col = (plot.crop == .wheat ? country.wheat : country.barley).at(mottle)
            col *= (1 - 0.05 * rows(2.4, 1)) * (1 - 0.1 * rows(24, 12))
            // The tractor's tramlines: a pair of wheel tracks every 24 m.
            let t = u / 24, d = abs(t - t.rounded()) * 24
            col = mix3(col, country.tramlines.at(mottle), Self.band(abs(d - 0.9), 0.25, f) * 0.8)
        case .ploughed:
            // Furrows, in broad lands: turned earth, and between them last year's stubble, wide enough to read across a valley.
            col = mix3(country.plough.at(mottle), country.tramlines.at(mottle), rows(36, 17) * 0.6) * (1 - 0.3 * rows(1.8, 0.8))
        case .greenCrop:
            col = country.greenCrop.at(mottle)
            col = mix3(col, country.cropSoil.at(mottle), (1 - rows(1.2, 0.7)) * 0.3)
        case .rapeseed:
            col = country.rapeseed.at(mottle)
        case .sunflowers:
            col = country.sunflowers.at(mottle)
            col = mix3(col, country.sunflowerLeaves.at(mottle), (1 - rows(1.4, 0.9)) * 0.35)
        case .lavender:
            col = mix3(country.lavenderSoil.at(mottle), country.lavender.at(mottle), rows(1.6, 1.1))
        case .vineyard:
            // Too far off to tell its rows, it's in broad blocks: old vines, thick and green, and young ones, mostly their soil.
            col = mix3(country.vineSoil.at(mottle), country.vines.at(mottle), mix(rows(2.6, 1), 0.12 + 0.68 * rows(38, 19), sstep(1, 2.6, f)))
        case .olives:
            col = country.oliveGround.at(mottle)
            margin = 0
        case .wood:
            // A canopy of crowns, seen from above.
            let crowns = Noise.gradient(x / 7, z / 7, fs &+ 13) * 0.5 + 0.5
            col = country.fieldWood.at(mix(mottle, crowns, 1 - sstep(3, 10, f)))
            margin = 0
        }
        col *= shade
        // Nobody ploughs a bank: where a field climbs too steeply its crop, or its hay, gives way to rough grazing, dry on the spurs.
        let bank = margin > 0 && plot.crop != .vineyard ? sstep(0.06, 0.13, slope + (mottle - 0.5) * 0.03) : 0
        if bank > 0 {
            let dry = sstep(-0.25, 0.3, Noise.fbm(x / 95, z / 95, fs &+ 15, octaves: 2))
            col = mix3(col, mix3(country.pasture.at(mottle), country.hay.at(mottle), dry * 0.75), bank)
            surface = mix2(surface, SIMD2(0.05, 0), bank)
        }
        // A margin of rough grass round an arable field.
        if margin > 0 {
            var rough = Self.band(plot.edge, margin, f)
            // And between the road and the crop, wherever crops are sown to the hedge (not among the vineyards).
            let hw = RouteMap.halfWidth
            if roadDist < hw + 9, land?.flavour(SIMD2(wx, wz)) ?? .temperate != .mediterranean {
                rough = max(rough, 1 - sstep(hw + 5, hw + 9, roadDist))
            }
            col = mix3(col, country.fieldMargin.at(n), rough)
            surface = mix2(surface, .zero, rough)
        }
        if plot.track {
            // A farm track along the boundary: two wheel ruts of dirt with grass between.
            let dirt = Self.band(plot.edge, 1.7, f) - Self.band(plot.edge, 0.35, f)
            col = mix3(col, country.track.at(mottle), dirt)
            col = mix3(col, country.fieldEdge.at(n), Self.band(plot.edge, 0.35, f))
            surface = mix2(surface, SIMD2(0, -0.5), dirt)
            surface = mix2(surface, .zero, Self.band(plot.edge, 0.35, f))
        } else if plot.hedge, plot.crop != .wood {
            // The hedgerow: a dark, ragged band of bushes along the boundary.
            let ragged = 2.2 + Noise.gradient(x / 9, z / 9, fs &+ 14) * 0.9
            col = mix3(col, country.hedgerow.at(mottle), Self.band(plot.edge, ragged, f))
            surface = mix2(surface, SIMD2(0, 1), Self.band(plot.edge, ragged, f))
        } else {
            col = mix3(col, country.fieldEdge.at(n), Self.band(plot.edge, 0.6, f) * 0.7)
            surface = mix2(surface, .zero, Self.band(plot.edge, 0.6, f) * 0.7)
        }
        return col
    }

    // MARK: Fields

    private static func buildFields(route: RouteMap, plan: WorldPlan, course: Course, land: TerrainWorld? = nil) -> FieldGrid {
        let cell: Float = 40
        let origin = route.boundsLo - SIMD2(repeating: margin + 200)
        let span = route.boundsHi + SIMD2(repeating: margin + 200) - origin
        let w = max(2, Int(span.x / cell) + 2), h = max(2, Int(span.y / cell) + 2)

        // Road samples every 40 m with their height, biome blend, right-hand direction.
        struct S { var p: SIMD2<Float>; var h: Float; var w: BiomeMix }
        var samples: [S] = []
        for (id, line) in route.lines {
            var s = 0.0
            while s <= line.length {
                let weights: BiomeMix
                if id < 0 {
                    weights = plan.weights(at: s)
                } else if let f = course.forks.first(where: { $0.id == id }), let b = plan.branchBiome[f.id] {
                    var own = BiomeMix(repeating: 0)
                    own[b.rawValue] = 1
                    let t = Float(smooth01(min(s, f.altLength - s) / 500))
                    let end = s < f.altLength / 2 ? plan.weights(at: f.baseStart) : plan.weights(at: f.baseStart + f.mainLength)
                    weights = end + (own - end) * t
                } else {
                    weights = plan.weights(at: s)
                }
                let q = line.position(s)
                if land?.inSpan(q, within: 12) != true { samples.append(S(p: q, h: line.height(s), w: weights)) }
                s += 40
            }
        }
        let meanH = samples.reduce(Float(0)) { $0 + $1.h } / Float(max(samples.count, 1))
        // Far from any road the country takes the course's main biome (an average of all would be grey mush).
        var lengths = BiomeMix(repeating: 0)
        for s in samples { lengths += s.w }
        var background = BiomeMix(repeating: 0)
        var top = 0
        for i in 1..<Biome.count where lengths[i] > lengths[top] { top = i }
        background[top] = 1

        // Bucket samples so each cell only looks at nearby road.
        let R: Float = 1300
        let bucket: Float = 150
        let bw = Int(span.x / bucket) + 2, bh = Int(span.y / bucket) + 2
        var buckets = [[Int32]](repeating: [], count: bw * bh)
        for (i, s) in samples.enumerated() {
            let bx = min(max(Int((s.p.x - origin.x) / bucket), 0), bw - 1)
            let by = min(max(Int((s.p.y - origin.y) / bucket), 0), bh - 1)
            buckets[by * bw + bx].append(Int32(i))
        }

        // Which side of the road is the sea: outside a circuit, or to the right of a point-to-point road.
        let outside = outsideMask(route: route, origin: origin, cell: cell, w: w, h: h)

        var base = [Float](repeating: meanH, count: w * h)
        var weights = [BiomeMix](repeating: background, count: w * h)
        var sea = [Float](repeating: 0, count: w * h)
        var roadDist = [Float](repeating: 1500, count: w * h)
        let coasted = !(land?.coasts.isEmpty ?? true)
        var shore = [Float](repeating: 900, count: coasted ? w * h : 0)
        var seaBed = [Float](repeating: -10, count: coasted ? w * h : 0)
        let reachB = Int(ceil(R / bucket))
        let bgW: Float = 2.2e-7
        for j in 0..<h {
            for i in 0..<w {
                let p = origin + SIMD2(Float(i), Float(j)) * cell
                let bx = Int((p.x - origin.x) / bucket), by = Int((p.y - origin.y) / bucket)
                var sw = bgW, sh = bgW * meanH
                var sb = background * bgW
                var minD: Float = 1500
                for y in max(by - reachB, 0)...min(by + reachB, bh - 1) {
                    for x in max(bx - reachB, 0)...min(bx + reachB, bw - 1) {
                        for k in buckets[y * bw + x] {
                            let s = samples[Int(k)]
                            let d = simd_distance(p, s.p)
                            guard d < R else { continue }
                            minD = min(minD, d)
                            let wt = 1 / (d * d + 3600) * (1 - sstep(0.65 * R, R, d))
                            sw += wt
                            sh += wt * s.h
                            sb += s.w * wt
                        }
                    }
                }
                let idx = j * w + i
                base[idx] = sh / sw
                let bl = sb / sw
                weights[idx] = bl
                roadDist[idx] = minD
                sea[idx] = outside[idx] * bl[Biome.coast.rawValue]
                if let land {
                    // A whole map's land: the country is its region map, and the sea is everything beyond its coasts,
                    // whose bed is its height grid's.
                    if !land.regions.isEmpty { weights[idx] = land.biome(p) }
                    if coasted {
                        let sd = land.shoreDistance(p, limit: 900)
                        let c = land.coastFactor(p)
                        sea[idx] = c < 0 ? min(1, -c * 1.6 + 0.35) : 0
                        shore[idx] = sd
                        seaBed[idx] = sd < 0 ? (land.gridHeight(p) ?? -10) : -2.6
                    }
                }
            }
        }
        var grid = FieldGrid(cell: cell, origin: origin, w: w, h: h, base: base, weights: weights, sea: sea, roadDist: roadDist)
        grid.shore = shore
        grid.seaBed = seaBed
        if !route.river.isEmpty {
            var rd = [Float](repeating: 1e9, count: w * h)
            let river = route.river
            for j in 0..<h {
                for i in 0..<w {
                    let p = origin + SIMD2(Float(i), Float(j)) * cell
                    var best: Float = 1e9
                    for k in 0..<(river.count - 1) {
                        let a = river[k], b = river[k + 1]
                        let ab = b - a
                        let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                        best = min(best, simd_distance(p, a + ab * t))
                    }
                    rd[j * w + i] = best
                }
            }
            grid.riverDist = rd
        }
        return grid
    }

    /// 1 where a cell is outside the circuit (or right of a point-to-point road), else 0. Scanline fill.
    private static func outsideMask(route: RouteMap, origin: SIMD2<Float>, cell: Float, w: Int, h: Int) -> [Float] {
        var poly: [SIMD2<Float>] = []
        var s = 0.0
        while s <= route.main.length { poly.append(route.main.position(s)); s += 30 }
        if !route.isLoop {
            // Close the road with a far loop round its left-hand side: inside that shape is "left".
            let end = route.main.position(route.main.length), start = route.main.position(0)
            let le = -route.main.right(route.main.length), ls = -route.main.right(0)
            let far: Float = 40_000
            poly.append(end + route.main.direction(route.main.length) * 2000)
            poly.append(end + le * far)
            poly.append(start + ls * far)
            poly.append(start - route.main.direction(0) * 2000)
        }
        var mask = [Float](repeating: 1, count: w * h)
        for j in 0..<h {
            let y = origin.y + Float(j) * cell
            var xs: [Float] = []
            for k in poly.indices {
                let a = poly[k], b = poly[(k + 1) % poly.count]
                if (a.y <= y && b.y > y) || (b.y <= y && a.y > y) {
                    xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
                }
            }
            xs.sort()
            var k = 0
            while k + 1 < xs.count {
                let i0 = max(Int(ceil((xs[k] - origin.x) / cell)), 0), i1 = min(Int(floor((xs[k + 1] - origin.x) / cell)), w - 1)
                if i0 <= i1 { for i in i0...i1 { mask[j * w + i] = 0 } }
                k += 2
            }
        }
        return mask
    }
}

@inlinable @inline(__always) public func mix3(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
@inline(__always) func mix2(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> { a + (b - a) * t }
