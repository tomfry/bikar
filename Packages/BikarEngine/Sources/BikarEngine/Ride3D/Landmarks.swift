import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// A real place's landmarks, from the map's data: each spot the map lists (`RouteDesign.landmarks`) drawn with what
/// its landmark book says (`Maps/<its data>/landmarks.json`, `LandmarkBook`: the model, the ground it takes, how it
/// finds its place by the road or the river), the models the book places itself, the river crossings and the rules
/// the roadside follows so generic buildings keep out of the river and the landmarks; and the city raised from the
/// map's city data with its building kit (`CityBuild`, `city-kit.json`). Nothing here knows one map from another.
///
/// Each model is in its own frame (metres, y up, front towards -z) and placed with the spot's facing
/// (`LandmarkSpot.yaw`, clockwise from map north), or as its book's `place` turns it; landmarks are nudged clear of
/// the road so nothing stands on it.
enum Landmarks {
    private static func c(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// One landmark under construction, in its own frame.
    struct Kit {
        var props = MeshData()
        var windows = MeshData()
        var glow = MeshData()
        var halos = MeshData()
        var animated = MeshData()
        var water = MeshData()
        /// Light itself (pools of lamplight on the road), added on at night.
        var pools = MeshData()
        /// Marks laid on the road you ride (a crossing's bars): drawn on it without hiding a wheel rolling over them.
        var paint = MeshData()
        /// Where lamps light the road from.
        var lamps: [SIMD3<Float>] = []
        /// Faces in projected textures (materials.json's `project`), by their slot's key (`ModelTextures.key`).
        var textured: [String: MeshData] = [:]
        /// The pictured shop fronts just laid (`CityFacades.Front`), for whoever dresses them.
        var fronts: [CityFacades.Front] = []

        mutating func append(_ k: Kit, _ t: simd_float4x4) {
            props.append(k.props, t)
            for (key, m) in k.textured { textured[key, default: MeshData()].append(m, t) }
            windows.append(k.windows, t)
            glow.append(k.glow, t)
            halos.append(k.halos, t)
            animated.append(k.animated, t)
            water.append(k.water, t)
            pools.append(k.pools, t)
            paint.append(k.paint, t)
            for l in k.lamps {
                let p = t * SIMD4(l, 1)
                lamps.append(SIMD3(p.x, p.y, p.z))
            }
        }

        /// Its faces in projected textures drawn in their colours instead, with its lit faces (where nothing draws the
        /// pictures: the map's table, a far version).
        mutating func foldTextured() {
            for (_, var m) in textured.sorted(by: { $0.key < $1.key }) {
                m.uvs = Array(repeating: .zero, count: m.positions.count)
                props.append(m)
            }
            textured = [:]
        }

        /// A camera-facing glow (night only), like the street lamps'.
        mutating func halo(_ p: SIMD3<Float>, _ color: SIMD3<Float>, size: Float) {
            Landmarks.halo(&halos, p, color, size: size)
        }
    }

    /// Ground height in a landmark's own frame: local (x, z) to local y.
    typealias Ground = (Float, Float) -> Float

    // MARK: Where everything stands

    /// A rectangle on the ground (world x/z): centre, half extents along its own x and z, and yaw.
    struct Rect: Sendable {
        var centre: SIMD2<Float>
        var half: SIMD2<Float>
        var yaw: Float

        func local(_ p: SIMD2<Float>) -> SIMD2<Float> {
            let d = p - centre, c = cos(yaw), s = sin(yaw)
            return SIMD2(d.x * c - d.y * s, d.x * s + d.y * c)
        }
        func world(_ l: SIMD2<Float>) -> SIMD2<Float> {
            let c = cos(yaw), s = sin(yaw)
            return centre + SIMD2(l.x * c + l.y * s, -l.x * s + l.y * c)
        }
        func contains(_ p: SIMD2<Float>, margin: Float = 0) -> Bool {
            let l = local(p)
            return abs(l.x) <= half.x + margin && abs(l.y) <= half.y + margin
        }
        /// Points round the edge every `step` metres, plus a coarse grid inside.
        func samples(step: Float) -> [SIMD2<Float>] {
            var out: [SIMD2<Float>] = []
            let nx = max(Int(2 * half.x / step), 1), nz = max(Int(2 * half.y / step), 1)
            for i in 0...nx {
                let x = -half.x + 2 * half.x * Float(i) / Float(nx)
                out.append(world(SIMD2(x, -half.y)))
                out.append(world(SIMD2(x, half.y)))
            }
            for j in 1..<nz {
                let z = -half.y + 2 * half.y * Float(j) / Float(nz)
                out.append(world(SIMD2(-half.x, z)))
                out.append(world(SIMD2(half.x, z)))
            }
            let gx = max(Int(2 * half.x / (step * 3)), 1), gz = max(Int(2 * half.y / (step * 3)), 1)
            for i in 1..<max(gx, 2) {
                for j in 1..<max(gz, 2) {
                    out.append(world(SIMD2(-half.x + 2 * half.x * Float(i) / Float(max(gx, 2)), -half.y + 2 * half.y * Float(j) / Float(max(gz, 2)))))
                }
            }
            return out
        }
    }

    /// The river's centreline (world x/z, every 20 m) and half width.
    struct River: Sendable {
        let pts: [SIMD2<Float>]
        let half: Float

        func nearest(_ p: SIMD2<Float>) -> (dist: Float, foot: SIMD2<Float>, tangent: SIMD2<Float>) {
            var best = Float.greatestFiniteMagnitude
            var foot = pts.first ?? .zero
            var tan = SIMD2<Float>(1, 0)
            for k in 0..<(pts.count - 1) {
                let a = pts[k], b = pts[k + 1]
                let ab = b - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                let q = a + ab * t
                let d = simd_distance_squared(p, q)
                if d < best { best = d; foot = q; tan = ab }
            }
            let l = simd_length(tan)
            return (sqrt(best), foot, l > 1e-5 ? tan / l : SIMD2(1, 0))
        }
    }

    /// Where the road crosses water: the deck runs s0…s1 (land to land), the water is between wa and wb; a river's,
    /// or a lake's (a street the map calls a bridge, with lake under it).
    struct Crossing: Sendable {
        var s0: Double
        var s1: Double
        var wa: Double
        var wb: Double
        var mid: Double
        var overLake: Bool
        /// Where people may stand on it, either side: metres out from the road's middle, between its kerb and its parapet
        /// (the book's `footway` of the bridge placed here). Nil if the book doesn't say.
        var footway: ClosedRange<Float>?
    }

    /// A landmark in place: world origin (x/z), ground height there, facing, footprint, and any numbers its model needs;
    /// `copy` counts the copies of its kind on this route before it (for the models baked to each one's ground).
    struct Placed: Sendable {
        var kind: String
        var at: SIMD2<Float>
        var y: Float
        var low: Float
        var yaw: Float
        var rects: [Rect]
        var extra: [Float] = []
        var copy = 0
        /// Its ground before it was moved clear of the road (empty if it wasn't): the city data's own parts of it stand there.
        var surveyed: [Rect] = []

        /// Whether a building of the city's data at `p` is this landmark's own, which the landmark's model stands for.
        func replaces(_ p: SIMD2<Float>) -> Bool {
            rects.contains { $0.contains(p, margin: 1) } || surveyed.contains { $0.contains(p, margin: 1) }
        }
    }

    /// The kind the city's lake islands are placed as (`LakeIslands`).
    static let islandKind = "lakeIsland"

    /// Everything a real-world map needs to know about its places, worked out once per world.
    struct Site: Sendable {
        let placed: [Placed]
        let crossings: [Crossing]
        let river: River?
        /// A ceremonial avenue (the book's `avenue`): from this distance to the end of the lap, and the first few metres.
        let mallFrom: Double?
        let mallTo: Double
        /// Towers in a cluster: tall generic blocks are allowed round them.
        let towers: [SIMD2<Float>]
        /// Every tower landmark: generic buildings stay low right round them, so they stand clear.
        let skyscrapers: [SIMD2<Float>]
        /// The real city's data, when the map bundles it.
        let city: CityWorld?
        /// The map's landmark book, the library its models are in, and the route's id (for its baked models).
        let book: LandmarkBook
        let library: String?
        let route: String
        /// The map's building kit and sign kit.
        let look: CityLook
        let signs: SignKit?
        /// Where the book's placed models' lamps light the road from: each lamp, and where it is along which road.
        let lamps: [(p: SIMD3<Float>, line: Int, s: Float)]

        /// Real buildings come from the data; the generic blocks stay away.
        var hasBuildings: Bool { !(city?.buildings.isEmpty ?? true) }

        func onBridge(_ s: Double) -> Bool { crossings.contains { s >= $0.s0 - 2 && s <= $0.s1 + 2 } }
        /// The footway of the bridge the road's on at `s` (`Crossing.footway`); nil off a bridge, within half a metre of
        /// its ends (where its deck stops), or if the book doesn't say.
        func footway(_ s: Double) -> ClosedRange<Float>? { crossings.first { s >= $0.s0 + 0.5 && s <= $0.s1 - 0.5 }?.footway }
        func isMall(_ s: Double) -> Bool {
            guard let from = mallFrom else { return false }
            return s >= from || s < mallTo
        }

        /// The lamps beside road `line` between `a` and `b` metres along it.
        func lamps(line: Int, from a: Double, to b: Double) -> [SIMD3<Float>] {
            lamps.filter { $0.line == line && Double($0.s) >= a && Double($0.s) < b }.map(\.p)
        }

        /// Whether a generic building centred at `p` (half extents along the road and across it) would stand in
        /// the river or a landmark.
        func blocks(_ w: WorldModel, _ p: SIMD2<Float>, along: SIMD2<Float>, halfAlong: Float, halfAcross: Float) -> Bool {
            let across = SIMD2(-along.y, along.x)
            let pts = [p, p + along * halfAlong + across * halfAcross, p + along * halfAlong - across * halfAcross,
                       p - along * halfAlong + across * halfAcross, p - along * halfAlong - across * halfAcross]
            for q in pts {
                if river != nil, w.riverDist(q) < w.route.riverHalfWidth + 9 { return true }
                for pl in placed { for r in pl.rects where r.contains(q, margin: 4) { return true } }
            }
            return false
        }

        /// How tall the roadside's own blocks may be here (the book's `heights`).
        func cap(_ height: Float, at p: SIMD2<Float>) -> Float {
            guard let h = book.heights else { return height }
            if skyscrapers.contains(where: { simd_distance($0, p) < Float(h.skyscraper.y) }) { return min(height, Float(h.skyscraper.x)) }
            if towers.contains(where: { simd_distance($0, p) < Float(h.cluster.y) }) { return min(height, Float(h.cluster.x)) }
            return min(height, Float(h.cap) + height * Float(h.share))
        }

        /// The model a placed landmark is drawn with: on the map's table its `table` model, else the one baked to its
        /// ground on this route, else its own.
        func model(_ pl: Placed, table: Bool) -> String? {
            guard let lm = book.landmarks[pl.kind] else { return nil }
            if table, let t = lm.table { return t }
            if let list = lm.fitted[route], pl.copy < list.count { return list[pl.copy] }
            return lm.model
        }

        // MARK: Making it

        private static let cache = LockedBox<(key: String, site: Site)?>(nil)

        static func make(_ w: WorldModel) -> Site? {
            let design = w.design
            guard !design.landmarks.isEmpty || (w.route.riverHalfWidth > 0 && w.gridRiver == nil) else { return nil }
            if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.site }
            let site = build(w, design)
            cache.withLock { $0 = (w.key, site) }
            return site
        }

        private static func build(_ w: WorldModel, _ design: RouteDesign) -> Site {
            let route = w.route
            let line = route.main
            let entry = LandmarkModels.book(design.dataFile)
            let book = entry?.book ?? LandmarkBook()
            let routeID = String(design.id.split(separator: "@").first ?? Substring(design.id))
            let river: River? = w.gridRiver == nil && route.river.count >= 2 && route.riverHalfWidth > 0 ? River(pts: route.river, half: route.riverHalfWidth) : nil

            // River crossings, sampled every 3 m along the main road.
            var crossings: [Crossing] = []
            if let river {
                var s = 0.0
                var start: Double?
                var wa: Double?
                var wb = 0.0
                var mid = 0.0
                var best = Float.greatestFiniteMagnitude
                while s <= line.length + 3 {
                    let d = w.riverDist(line.position(min(s, line.length)))
                    if d < river.half + 5 {
                        if start == nil { start = s; best = .greatestFiniteMagnitude; wa = nil }
                        if d < river.half - 3 { if wa == nil { wa = s }; wb = s }
                        if d < best { best = d; mid = s }
                    } else if let s0 = start {
                        if let a = wa, wb - a > 25 {
                            crossings.append(Crossing(s0: s0 - 2, s1: s - 1, wa: a, wb: wb, mid: mid, overLake: false))
                        }
                        start = nil
                    }
                    s += 3
                }
            }
            // Bridges over a lake: a street the map names "… Bridge" with water under it, from the street's start to
            // its end. The water runs from where there's lake under the road to where it stops.
            if let city = w.city, !city.lakes.isEmpty, line.length > 0 {
                let spans = design.streets
                for (i, st) in spans.enumerated() where st.name.hasSuffix(" Bridge") {
                    let s0 = st.u * line.length, s1 = (i + 1 < spans.count ? spans[i + 1].u : 1) * line.length
                    guard s1 - s0 > 30, s1 - s0 < 300, !crossings.contains(where: { $0.s1 > s0 - 10 && $0.s0 < s1 + 10 }) else { continue }
                    var wa: Double?, wb = 0.0
                    var s = s0
                    while s <= s1 {
                        if city.lakes.contains(line.position(s)) { if wa == nil { wa = s }; wb = s }
                        s += 2
                    }
                    guard let a = wa, wb - a > 20 else { continue }
                    crossings.append(Crossing(s0: s0, s1: s1, wa: a, wb: wb, mid: (s0 + s1) / 2, overLake: true))
                }
            }

            // Each crossing's footway: the one of the book's bridge standing there.
            for pm in book.placed where pm.routes.isEmpty || pm.routes.contains(routeID) {
                guard let walk = pm.footway else { continue }
                let at = route.world(design.unit(metres: pm.at))
                for i in crossings.indices where simd_distance(line.position(crossings[i].mid), at) < Float(crossings[i].s1 - crossings[i].s0) / 2 {
                    crossings[i].footway = Float(walk.x)...Float(walk.y)
                }
            }

            // Landmarks: the map's spots, as the book places each kind.
            var placed: [Placed] = []
            var copies: [String: Int] = [:]
            func firstSpot(_ kind: String) -> SIMD2<Float>? { design.landmarks.first { $0.kind == kind }.map { route.world($0.at) } }
            for spot in design.landmarks {
                guard let lm = book.landmarks[spot.kind] else { continue }
                if var p = place(w, spot, lm, river: river, from: lm.from.flatMap(firstSpot)) {
                    p.copy = copies[spot.kind, default: 0]
                    copies[spot.kind] = p.copy + 1
                    placed.append(p)
                    if LaunchFlags.perf {
                        let moved = simd_distance(p.at, route.world(spot.at))
                        print(String(format: "[landmarks] %@ moved %.0f m, base %.1f (low %.1f)", p.kind, moved, p.y, p.low))
                    }
                }
            }
            // The book's landmarks that stand on one of the city's buildings.
            for (kind, lm) in book.landmarks.sorted(by: { $0.key < $1.key }) where lm.place == .building {
                if let p = onBuilding(w, kind, lm) { placed.append(p) }
            }
            // The islands in the city's lakes, built as wooded land; their rects keep the map's trees and buildings off them.
            if let city = w.city { placed += Landmarks.lakeIslands(w, city) }
            if LaunchFlags.perf {
                for x in crossings { print(String(format: "[landmarks] crossing s %.0f–%.0f water %.0f–%.0f lake %d", x.s0, x.s1, x.wa, x.wb, x.overLake ? 1 : 0)) }
                print("[landmarks] water level \(w.waterLevel ?? 0), route heights \(route.minHeight)…\(route.maxHeight)")
            }

            // The avenue: from where the road passes one landmark to the end of the lap at another.
            var mallFrom: Double?
            if let av = book.avenue, let from = design.landmarks.first(where: { $0.kind == av.from }), firstSpot(av.to) != nil,
               let hit = w.index.nearest(route.world(from.at), within: 200), hit.line < 0, hit.dist < 40 {
                mallFrom = Double(hit.s) + av.start
            }
            let towers = design.landmarks.filter { book.landmarks[$0.kind]?.cluster == true }.map { route.world($0.at) }
            let skyscrapers = design.landmarks.filter { book.landmarks[$0.kind]?.skyscraper == true }.map { route.world($0.at) }

            // The book's own placed models' lamps, and where each is along the road.
            var lamps: [(p: SIMD3<Float>, line: Int, s: Float)] = []
            if let library = entry?.library {
                for pm in book.placed where pm.routes.isEmpty || pm.routes.contains(routeID) {
                    guard let model = ModelLibrary.model(LandmarkModels.ref(pm.model, library: library)) else { continue }
                    var sink = ModelLibrary.Sink()
                    model.add(to: &sink, Self.transform(pm, w, design))
                    for p in sink.lamps {
                        if let hit = w.index.nearest(SIMD2(p.x, p.z), within: 40) { lamps.append((p, hit.line, hit.s)) }
                    }
                }
            }
            return Site(placed: placed, crossings: crossings, river: river, mallFrom: mallFrom, mallTo: book.avenue?.end ?? 0, towers: towers,
                        skyscrapers: skyscrapers, city: w.city, book: book, library: entry?.library, route: routeID,
                        look: MapKits.city(design.dataFile) ?? CityLook(library: entry?.library), signs: MapKits.signs(design.dataFile), lamps: lamps)
        }

        /// Where one of the book's placed models stands in the world.
        static func transform(_ pm: LandmarkBook.Placed, _ w: WorldModel, _ design: RouteDesign) -> simd_float4x4 {
            let at = w.route.world(design.unit(metres: pm.at))
            return .place(SIMD3(at.x, Float(pm.y), at.y), yaw: -Float(pm.yaw * .pi / 180))
        }

        private static func angle(_ v: SIMD2<Float>) -> Float { atan2(v.y, v.x) }

        private static func place(_ w: WorldModel, _ spot: LandmarkSpot, _ lm: LandmarkBook.Landmark, river: River?, from: SIMD2<Float>?) -> Placed? {
            let route = w.route
            let hw = RouteMap.halfWidth
            var p = route.world(spot.at)
            var yaw = -Float(spot.yaw * .pi / 180)
            let rects: [(SIMD2<Float>, SIMD2<Float>)] = lm.footprint.map { (SIMD2(Float($0.x), Float($0.y)), SIMD2(Float($0.z), Float($0.w))) }
            var y: Float?
            let clear = !lm.river
            var along: SIMD2<Float>?
            let need = hw + 5.5

            switch lm.place {
            case .spot, .building:
                break
            case .faceRoad:
                if let hit = w.index.nearest(p, within: 800) {
                    let right = SIMD2(-hit.direction.y, hit.direction.x)
                    yaw = yawFacing(hit.side >= 0 ? -right : right)
                }
            case .faceAway:
                if let from, simd_distance(from, p) > 1 { yaw = yawFacing(simd_normalize(p - from)) }
            case .riverFront:
                guard let river else { break }
                let side = SIMD2(Float(lm.side.x), Float(lm.side.y))
                let n = river.nearest(p)
                let toRiver = simd_normalize(n.foot - p)
                yaw = angle(side) - angle(toRiver)
                // Real data: the spot is the building's true centre; only the facing comes from the river.
                if w.city != nil {
                    along = n.tangent
                    break
                }
                let depth = abs(simd_dot(rects.first?.1 ?? .zero, SIMD2(abs(side.x), abs(side.y))))
                p = n.foot - toRiver * (river.half + Float(lm.gap) + depth)
                along = n.tangent
            case .facesRiver:
                guard let river else { break }
                let n = river.nearest(p)
                let toRiver = simd_normalize(n.foot - p)
                yaw = yawFacing(toRiver)
                if w.city == nil { p = n.foot - toRiver * (river.half - 4) }
            case .ship:
                guard let river else { break }
                let n = river.nearest(p)
                let bow = SIMD2<Float>(sin(-yaw), -cos(-yaw))
                yaw = yawFacing(simd_dot(n.tangent, bow) >= 0 ? n.tangent : -n.tangent)
                y = w.waterLevel ?? 0
            case .onRoad:
                if let hit = w.index.nearest(p, within: 300), hit.dist < 40 {
                    let right = SIMD2(-hit.direction.y, hit.direction.x)
                    p -= right * hit.side
                    yaw = yawFacing(hit.direction)
                    y = hit.height
                }
            }

            func world(_ r: (SIMD2<Float>, SIMD2<Float>)) -> Rect {
                Rect(centre: Rect(centre: p, half: .zero, yaw: yaw).world(r.0), half: r.1, yaw: yaw)
            }

            let unmoved = p, ground = rects.map(world)
            if clear {
                // Push the footprint clear of the road along one direction, so it settles; then, if that left it
                // in the river, step back towards the land as far as the road allows.
                var dir: SIMD2<Float>
                if let hit = w.index.nearest(p, within: 2000) {
                    let right = SIMD2(-hit.direction.y, hit.direction.x)
                    dir = hit.side >= 0 ? right : -right
                } else {
                    dir = SIMD2(1, 0)
                }
                if let along { dir = simd_dot(dir, along) >= 0 ? along : -along }
                func roadDeficit(_ at: SIMD2<Float>) -> Float {
                    var worst: Float = 0
                    for r in rects {
                        let rr = Rect(centre: Rect(centre: at, half: .zero, yaw: yaw).world(r.0), half: r.1, yaw: yaw)
                        for q in rr.samples(step: 6) {
                            if let hit = w.index.nearest(q, within: need) { worst = max(worst, need - hit.dist) }
                        }
                    }
                    return worst
                }
                var pushed: Float = 0
                for _ in 0..<30 {
                    let d = roadDeficit(p)
                    if d <= 0 { break }
                    // Real positions are right already: only nudge them off the tarmac.
                    if w.city != nil && pushed > 14 { break }
                    p += dir * (d + 0.5)
                    pushed += d + 0.5
                }
                if let river, along == nil {
                    var deficit: Float = 0
                    for r in rects { for q in world(r).samples(step: 8) { deficit = max(deficit, river.half + 7 - river.nearest(q).dist) } }
                    if deficit > 0 {
                        let away = simd_normalize(p - river.nearest(p).foot)
                        var step = deficit + 0.5
                        while step > 1 {
                            if roadDeficit(p + away * step) <= 0 { p += away * step; break }
                            step *= 0.5
                        }
                    }
                }
            }

            let standing = rects.map(world)
            var low = Float.greatestFiniteMagnitude, high = -Float.greatestFiniteMagnitude
            for r in standing {
                for q in r.samples(step: 12) {
                    let g = w.ground(q.x, q.y).h
                    low = min(low, g)
                    high = max(high, g)
                }
            }
            var base = y ?? w.ground(p.x, p.y).h
            if y == nil, let wl = w.waterLevel, base < wl + 1, high > base { base = high - 0.3 }
            if low == .greatestFiniteMagnitude { low = base }
            return Placed(kind: spot.kind, at: p, y: base, low: low, yaw: yaw, rects: standing, surveyed: w.city != nil && p != unmoved ? ground : [])
        }

        /// A landmark the book stands on one of the city's buildings (by its name in the data): at its footprint's middle,
        /// along its longest side, its front (local -z) to the nearest road, its ground the footprint and `margin` round
        /// it (moved `shift` towards the road), so the city's own block, trees and street furniture keep off. Nil when the
        /// data hasn't the building.
        static func onBuilding(_ w: WorldModel, _ kind: String, _ lm: LandmarkBook.Landmark) -> Placed? {
            guard let city = w.city, let name = lm.building,
                  let b = city.buildings.first(where: { $0.name == name }), b.ring.count >= 3 else { return nil }
            let centre = CityBuild.centroid(b.ring)
            var axis = CityBuild.obb(b.ring).axis
            if let hit = w.index.nearest(centre, within: 400) {
                let right = SIMD2(-hit.direction.y, hit.direction.x)
                if simd_dot(axis, -right * hit.side) < 0 { axis = -axis }
            }
            let yaw = yawFacing(axis)
            let frame = Rect(centre: centre, half: .zero, yaw: yaw)
            let ring = b.ring.map { frame.local($0) }
            var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
            for p in ring { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            let mid = SIMD2((lo.x + hi.x) / 2, (lo.y + hi.y) / 2 - Float(lm.shift))
            let rect = Rect(centre: frame.world(mid), half: SIMD2((hi.x - lo.x) / 2 + Float(lm.margin.x), (hi.y - lo.y) / 2 + Float(lm.margin.y)), yaw: yaw)
            let y = w.ground(centre.x, centre.y).h
            var low = y
            for q in rect.samples(step: 6) { low = min(low, w.ground(q.x, q.y).h) }
            return Placed(kind: kind, at: centre, y: y, low: low, yaw: yaw, rects: [rect], extra: ring.flatMap { [$0.x, $0.y] })
        }
    }

    // MARK: Building it

    struct Wheel: Sendable {
        var hub: SIMD3<Float>
        var yaw: Float
        var props: GeometryBox?
        var glow: GeometryBox?
        /// Its far version, drawn with the far version of the landmark it turns on (which of `Built.pieces`).
        var farProps: GeometryBox?
        var farGlow: GeometryBox?
        var piece: Int?
        /// How far it reaches from its hub.
        var radius: Float = 0
        /// Seconds a turn, which way, and about the way it faces (z) or upright (y): its landmark book's.
        var turn = LandmarkBook.Turn(periods: [420], direction: -1)
    }

    /// Where a video board stands: its screen's geometry (texture u along it from its left as you face it, v down it),
    /// its middle in world coordinates, what it shows (its landmark book's `board`) and the library its pictures are in.
    struct ScreenSpot: @unchecked Sendable {
        var geometry: GeometryBox?
        var centre: SIMD3<Float>
        var board: LandmarkBook.Board
        var library: String
    }

    struct Built: Sendable {
        var chunks: [RouteDressing.Chunk] = []
        /// For each chunk: its square on the ground (centre, half side), and the lighter geometry (props, foliage,
        /// windows) drawn in place of the full one when it's far from the camera; nil where the two would be the same.
        var squares: [(centre: SIMD2<Float>, half: Float)] = []
        var far: [[GeometryBox?]?] = []
        /// The full version of what has a far version, in 175 m cells (props, foliage, windows), each with the chunk
        /// it belongs to and the height of the tallest thing in it; and the same height for each chunk's far version.
        struct Fine: Sendable {
            var centre: SIMD2<Float>
            var chunk: Int
            var top: Float
            var geos: [GeometryBox?]
            /// Its faces in projected textures, by their slot's key.
            var textured: [(key: String, box: GeometryBox)] = []
        }
        var fine: [Fine] = []
        var farTops: [Float] = []
        /// Each chunk's far version's walls in the kit's facades, by their key (`CityFacades`).
        var farFacades: [[(key: String, box: GeometryBox)]] = []
        /// The buildings' roofs, for working out what they hide (CityVisibility).
        var occluders: OccluderGrid?
        static let fineSize: Float = 175, chunkSize: Float = 700
        var water: GeometryBox?
        var wheels: [Wheel] = []
        /// The names over the shops (StreetDetail), to hang on the cells of full detail.
        var signs: StreetDetail.Signs?
        /// The video boards (`VideoBoards`).
        var screens: [ScreenSpot] = []
        /// The landmarks and bridges with a far version, apart from the chunks (`LandmarkPiece`).
        var pieces: [LandmarkPiece] = []
    }

    /// One part of a city as it's built (its blocks, its trees, its railways): what it puts down, in order, with the far
    /// version of what has one; the buildings that hide what's behind them; and the names over its shops.
    private struct CityPart {
        var puts: [(kit: Kit, far: Kit?, at: SIMD2<Float>)] = []
        var stood: [(standing: CityBuild.Standing, cell: SIMD2<Int32>, top: Float)] = []
        var signs: StreetDetail.Signs?
    }

    /// `make` of each of a list, in the list's order: worked out side by side on the processor's cores, or one after
    /// another where memory's tight (`MapMemory.tight`). It empties the list as it goes, so what's been made isn't held
    /// beside what it was made from.
    private static func sideBySide<T, R>(_ list: inout [T], _ make: (T) -> R) -> [R] {
        let count = list.count, left = LockedBox<[T?]>(list.map(Optional.some))
        list = []
        func take(_ i: Int) -> T { left.withLock { l in let t = l[i]!; l[i] = nil; return t } }
        guard !MapMemory.tight, count > 1 else { return (0..<count).map { make(take($0)) } }
        let made = LockedBox<[R?]>(Array(repeating: nil, count: count))
        DispatchQueue.concurrentPerform(iterations: count) { i in
            let r = make(take(i))
            made.withLock { $0[i] = r }
        }
        return made.withLock { $0.compactMap { $0 } }
    }

    /// A thing's meshes where it's put down in a cell, until the cell's are made.
    private struct Laid {
        var props: MeshData, animated: MeshData, windows: MeshData
        var textured: [String: MeshData]
        var t: simd_float4x4

        /// The things of a cell in one, in the order they were put down.
        static func together(_ list: [Laid]) -> Laid {
            var all = Laid(props: MeshData(), animated: MeshData(), windows: MeshData(), textured: [:], t: matrix_identity_float4x4)
            for l in list {
                all.props.append(l.props, l.t)
                all.animated.append(l.animated, l.t)
                all.windows.append(l.windows, l.t)
                for (key, m) in l.textured { all.textured[key, default: MeshData()].append(m, l.t) }
            }
            return all
        }
    }

    private static func stableSeed(_ s: String) -> UInt64 {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }

    /// Builds every landmark, the book's placed models, the river's walls and boats, and the city (off the main thread).
    /// `clip` (world x/z) keeps the city's blocks and trees inside the setup screen's table.
    static func build(_ w: WorldModel, clip: (lo: SIMD2<Float>, hi: SIMD2<Float>)? = nil, trees: Float = 1) -> Built {
        guard let site = Site.make(w) else { return Built() }
        var cells: [SIMD2<Int32>: RouteDressing.Chunk] = [:]
        var water = MeshData()
        var wheels: [Wheel] = []
        var screens: [ScreenSpot] = []
        var occluders: OccluderGrid?
        var streetSigns: StreetDetail.Signs?
        func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 700).rounded(.down)), Int32((p.y / 700).rounded(.down))) }
        // The lighter version of each chunk, for when it's far from the camera (CityLOD): the same things, with
        // distant trees and plain railway. `differs` marks the chunks where it's actually lighter.
        // In the ride, what has a far version keeps its full version in 175 m cells (drawn near the camera, where the
        // buildings don't hide them) and its far version in the chunk's (drawn beyond). The rest is the chunk's own.
        // Both are lists of what's been put down, laid into meshes cell by cell once the cells are baked (below): one
        // mesh grown for every cell at once would be the city twice over, and more.
        var fineCells: [SIMD2<Int32>: [Laid]] = [:], farCells: [SIMD2<Int32>: [Laid]] = [:]
        func add(_ kit: Kit, _ t: simd_float4x4, at p: SIMD2<Float>, far: Kit? = nil) {
            var kit = kit, far = far
            // Projected textures (ModelTextures) in the ride; on the map's table, and in a far version, in their colours.
            if clip != nil { kit.foldFacades(); kit.foldTextured() }
            let facades = far?.takeFacades() ?? [:]
            far?.foldTextured()
            // (Each cell is taken out while it grows: left in the dictionary too, its meshes would be copied whole for
            // every thing added to them.)
            let k = key(p)
            var ch = cells.removeValue(forKey: k) ?? RouteDressing.Chunk()
            ch.centre = SIMD3(p.x, 0, p.y)
            ch.glow.append(kit.glow, t)
            ch.halos.append(kit.halos, t)
            ch.pools.append(kit.pools, t)
            ch.paint.append(kit.paint, t)
            water.append(kit.water, t)
            if let far, clip == nil {
                let fk = SIMD2(Int32((p.x / Built.fineSize).rounded(.down)), Int32((p.y / Built.fineSize).rounded(.down)))
                fineCells[fk, default: []].append(Laid(props: kit.props, animated: kit.animated, windows: kit.windows, textured: kit.textured, t: t))
                farCells[k, default: []].append(Laid(props: far.props, animated: far.animated, windows: far.windows, textured: facades, t: t))
            } else {
                ch.props.append(kit.props, t)
                ch.windows.append(kit.windows, t)
                ch.animated.append(kit.animated, t)
                for (key, m) in kit.textured { ch.textured[key, default: MeshData()].append(m, t) }
            }
            cells[k] = ch
        }
        // A landmark or a bridge: with a far version, apart from the chunks in the ride (its light still theirs).
        var pieces: [LandmarkPiece] = []
        func stand(_ kit: Kit, far: Kit?, _ t: simd_float4x4, at p: SIMD2<Float>) {
            guard clip == nil, let far else { return add(kit, t, at: p) }
            pieces.append(LandmarkPiece(kit, far: far, t))
            var light = kit
            (light.props, light.animated, light.windows, light.textured) = (MeshData(), MeshData(), MeshData(), [:])
            add(light, t, at: p)
        }
        func banners(_ list: [LandmarkBook.Sign], _ t: simd_float4x4, yaw: Float, at p: SIMD2<Float>) {
            guard !list.isEmpty, let library = site.library else { return }
            var ch = cells.removeValue(forKey: key(p)) ?? RouteDressing.Chunk()
            for s in list {
                let q = t * SIMD4(Float(s.at.x), Float(s.at.y), Float(s.at.z), 1)
                ch.banners.append(RouteDressing.Banner(art: .sign(library, s.style, s.text), position: SIMD3(q.x, q.y, q.z),
                                                       yaw: yaw + Float(s.yaw) * .pi / 180, width: Float(s.size.x), height: Float(s.size.y)))
            }
            cells[key(p)] = ch
        }

        let design = w.design
        for pl in site.placed {
            if pl.kind == islandKind {
                // Built in world coordinates, standing out of its lake.
                if let city = w.city, clip.map({ pl.at.x >= $0.lo.x && pl.at.x <= $0.hi.x && pl.at.y >= $0.lo.y && pl.at.y <= $0.hi.y }) ?? true {
                    var kit = Kit()
                    lakeIsland(&kit, w, city, pl, look: site.look, keep: trees)
                    if LaunchFlags.perf {
                        print("[landmarks] island \(Int(pl.extra[0])): \(kit.props.indices.count / 3) + \(kit.animated.indices.count / 3) trees + \(kit.windows.indices.count / 3) windows triangles")
                    }
                    add(kit, matrix_identity_float4x4, at: pl.at)
                }
                continue
            }
            guard let lm = site.book.landmarks[pl.kind] else { continue }
            var kit = Kit(), farKit: Kit?, turning = 0..<0
            let frame = Rect(centre: pl.at, half: .zero, yaw: pl.yaw)
            let g: Ground = { x, z in
                let q = frame.world(SIMD2(x, z))
                return w.ground(q.x, q.y).h - pl.y
            }
            let place = simd_float4x4.place(SIMD3(pl.at.x, pl.y, pl.at.y), yaw: pl.yaw)
            if let herd = lm.herd {
                // A herd of the base's (Base/herds.json), grazing round the spot.
                guard let h = Herds.base.herds[herd] else { continue }
                Herds.place(h, &kit.props, g, seed: UInt64(abs(Int(pl.at.x * 31 + pl.at.y * 17))))
            } else if let name = site.model(pl, table: clip != nil), let library = site.library,
                      let full = LandmarkModels.drawn(LandmarkModels.ref(name, library: library), turn: lm.turn, on: (w, place)) {
                // Its model (or the one baked to its ground here), and its parts that turn; on the map's table, seen from
                // far off, its far version if it has one.
                let far = LandmarkModels.drawn(LandmarkModels.ref(name, library: library), turn: lm.turn, far: true, on: (w, place))
                let drawn = clip != nil ? far ?? full : full
                kit = drawn.kit
                farKit = far?.kit
                let farParts = clip == nil ? far.map { LandmarkModels.turning(pl.kind, data: design.dataFile, model: $0.model) } ?? [] : []
                let first = wheels.count
                for part in LandmarkModels.turning(pl.kind, data: design.dataFile, model: drawn.model) {
                    let hub = place * SIMD4(part.pivot, 1)
                    var wheel = Wheel(hub: SIMD3(hub.x, hub.y, hub.z), yaw: pl.yaw, props: part.props.makeGeometry(), glow: part.glow.makeGeometry(),
                                      turn: part.turn)
                    if let f = farParts.first(where: { $0.name == part.name && $0.index == part.index }) {
                        wheel.farProps = f.props.makeGeometry()
                        wheel.farGlow = f.glow.makeGeometry()
                        wheel.piece = pieces.count
                        wheel.radius = part.props.positions.reduce(0) { max($0, simd_length($1)) }
                    }
                    wheels.append(wheel)
                }
                turning = first..<wheels.count
                // A video board: its screen shows the book's pictures in the ride (on the table, the model's own faces).
                if clip == nil, let board = lm.board, !drawn.screen.isEmpty {
                    var m = MeshData()
                    m.append(drawn.screen, place)
                    let c = place * SIMD4(Float(board.centre.x), Float(board.centre.y), Float(board.centre.z), 1)
                    screens.append(ScreenSpot(geometry: m.makeGeometry(), centre: SIMD3(c.x, c.y, c.z), board: board, library: library))
                } else {
                    kit.props.append(LandmarkModels.plain(drawn.screen))
                }
                kit.props.append(LandmarkModels.plain(drawn.falls))
                if let far { farKit?.props.append(LandmarkModels.plain(far.falls)) }
                // The signs it carries, hung in the same frame.
                banners(lm.signs.filter { $0.routes.isEmpty || $0.routes.contains(site.route) }, place, yaw: pl.yaw, at: pl.at)
            } else {
                continue
            }
            // Footings down to the lowest ground under the footprint, so nothing floats, built of what the kit says.
            if lm.footings, pl.low < pl.y - 0.6 {
                for r in pl.rects {
                    let local = Rect(centre: pl.at, half: .zero, yaw: pl.yaw).local(r.centre)
                    var footing = MeshData()
                    footing.box(SIMD3(local.x, pl.low - pl.y - 1, local.y), SIMD3(2 * r.half.x - 1, pl.y - pl.low + 0.8, 2 * r.half.y - 1),
                                c(0xB8B0A0), uv: site.look.build("landmark.footing"))
                    kit.props.append(footing)
                    farKit?.props.append(footing)
                }
            }
            stand(kit, far: farKit, place, at: pl.at)
            for i in turning where wheels[i].piece != nil { pieces[pieces.count - 1].cover(wheels[i].hub, radius: wheels[i].radius) }
        }

        // The models the book places itself (the bridges, baked to the road over them), on this route; on the map's
        // table only those it says.
        if let library = site.library {
            for pm in site.book.placed where (pm.routes.isEmpty || pm.routes.contains(site.route)) && (clip == nil || pm.table) {
                let ref = LandmarkModels.ref(pm.model, library: library)
                guard let full = LandmarkModels.drawn(ref) else { continue }
                let t = Site.transform(pm, w, design)
                let at = w.route.world(design.unit(metres: pm.at))
                let far = LandmarkModels.far(of: pm, library: library)
                stand((clip != nil ? far ?? full : full).kit, far: far?.kit, t, at: at)
            }
        }

        if let river = site.river {
            embankments(w, site, river) { kit, at in add(kit, matrix_identity_float4x4, at: at) }
        }

        // The real city: its buildings, trees, viaducts and lakes.
        if let city = w.city {
            // Over every building there is.
            var blo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), bhi = -blo
            for b in city.buildings + city.backdrop { for q in b.ring { blo = simd_min(blo, q); bhi = simd_max(bhi, q) } }
            if blo.x > bhi.x { blo = .zero; bhi = .one }
            var grid = OccluderGrid(lo: blo - SIMD2(repeating: 8), hi: bhi + SIMD2(repeating: 8))
            // Its parts, none needing another: side by side where there's the memory, then put down in this order
            // (whichever was done first), so the city's the same either way.
            var parts: [() -> CityPart] = [
                { var p = CityPart(); CityBuild.blocks(w, site, city, clip: clip, occlude: { p.stood.append(($0, $1, $2)) }) { p.puts.append(($0, $1, $2)) }; return p },
                { var p = CityPart(); CityBuild.trees(w, site, city, clip: clip, keep: trees) { p.puts.append(($0, $1, $2)) }; return p },
                { var p = CityPart(); CityBuild.walls(w, city, site.look) { p.puts.append(($0, nil, $1)) }; return p },
                { var p = CityPart(); CityBuild.streets(w, city, site.look, clip: clip) { p.puts.append(($0, nil, $1)) }; return p },
                { var p = CityPart(); CityBuild.rails(w, city, site.look, clip: clip) { p.puts.append(($0, $1, $2)) }; return p },
            ]
            if clip == nil {
                parts.insert({
                    var p = CityPart()
                    CityBuild.backdrop(w, city, site.look, keep: trees, occlude: { p.stood.append(($0, $1, $2)) }) { p.puts.append(($0, $1, $2)) }
                    return p
                }, at: 1)
                // The street furniture, railings, pitches and shop fronts: in the ride only (too small for the table).
                parts.append { var p = CityPart(); p.signs = StreetDetail.build(w, site, city) { p.puts.append(($0, $1, $2)) }; return p }
                parts.append { var p = CityPart(); SideStreets.build(w, site, city, keep: trees) { p.puts.append(($0, $1, $2)) }; return p }
            }
            func lay(_ part: CityPart) {
                var part = part
                for s in part.stood { grid.stand(s.standing, cell: s.cell, top: s.top) }
                // (Each let go of once it's down, as the cells grow.)
                for i in part.puts.indices {
                    let t = part.puts[i]
                    part.puts[i] = (Kit(), nil, t.at)
                    add(t.kit, matrix_identity_float4x4, at: t.at, far: t.far)
                }
                if let signs = part.signs { streetSigns = signs }
            }
            if MapMemory.tight {
                for part in parts { lay(part()) }
            } else {
                var made = sideBySide(&parts, { $0() })
                for i in made.indices {
                    let part = made[i]
                    made[i] = CityPart()
                    lay(part)
                }
            }
            if clip == nil { occluders = grid }
            CityBuild.lakes(w, city, &water)
        }

        // The city's stations: a sign of the station's kind on a post (the sign kit), facing the road; not where a
        // landmark carries the station's name itself.
        if let city = w.city, let kit = site.signs, let library = site.library {
            let carried = Set(site.placed.flatMap { pl in
                (site.book.landmarks[pl.kind]?.signs ?? []).filter { $0.routes.isEmpty || $0.routes.contains(site.route) }.map(\.text)
            })
            for var st in city.stations where !carried.contains(st.name) {
                guard let style = kit.styles[st.kind] else { continue }
                st.at = stationSpot(w, st.at)
                let y = w.ground(st.at.x, st.at.y).h
                let top = Float(style.post)
                var post = Kit()
                post.props.beam(SIMD3(0, 0, 0), SIMD3(0, top, 0), width: Float(kit.postWidth), kit.postColor)
                post.props.box(SIMD3(0, Float(kit.foot.y) / 2, 0), SIMD3(Float(kit.foot.x), Float(kit.foot.y), Float(kit.foot.x)), kit.postColor * 0.8)
                var t = simd_float4x4(simd_quatf(angle: st.yaw, axis: SIMD3(0, 1, 0)))
                t.columns.3 = SIMD4(st.at.x, y, st.at.y, 1)
                add(post, t, at: st.at)
                let k = key(st.at)
                var ch = cells.removeValue(forKey: k) ?? RouteDressing.Chunk()
                ch.banners.append(RouteDressing.Banner(art: .sign(library, st.kind, st.name), position: SIMD3(st.at.x, y + top + Float(style.above), st.at.y),
                                                       yaw: st.yaw, width: Float(style.board.x), height: Float(style.board.y)))
                cells[k] = ch
            }
        }

        var out = Built()
        func top(_ meshes: MeshData...) -> Float { meshes.reduce(-Float.infinity) { max($0, $1.positions.reduce(-Float.infinity) { max($0, $1.y) }) } }
        var chunkIndex: [SIMD2<Int32>: Int] = [:]
        // (Each chunk's geometry and each cell's made side by side, then gathered in order.)
        typealias Walls = [(key: String, box: GeometryBox)]
        func boxes(_ textured: [String: MeshData]) -> Walls {
            textured.sorted { $0.key < $1.key }.compactMap { k, m in m.makeGeometry().map { (key: k, box: $0) } }
        }
        func inOrder<V>(_ a: (key: SIMD2<Int32>, value: V), _ b: (key: SIMD2<Int32>, value: V)) -> Bool { (a.key.x, a.key.y) < (b.key.x, b.key.y) }
        var chunks = cells.sorted(by: inOrder).map { (chunk: $1, far: farCells[$0]) }
        let keys = cells.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        (cells, farCells) = ([:], [:])
        let baked = sideBySide(&chunks) { c -> (chunk: RouteDressing.Chunk, far: [GeometryBox?]?, walls: Walls, top: Float) in
            var ch = c.chunk
            ch.bake()
            guard let f = c.far.map(Laid.together) else { return (ch, nil, [], -.infinity) }
            return (ch, [f.props.makeGeometry(), f.animated.makeGeometry(), f.windows.makeGeometry()], boxes(f.textured),
                    f.textured.values.reduce(top(f.props, f.animated, f.windows)) { max($0, top($1)) })
        }
        for (i, b) in baked.enumerated() {
            let k = keys[i]
            chunkIndex[k] = i
            out.chunks.append(b.chunk)
            out.squares.append((SIMD2(Float(k.x) + 0.5, Float(k.y) + 0.5) * Built.chunkSize, Built.chunkSize / 2))
            out.far.append(b.far)
            out.farFacades.append(b.walls)
            out.farTops.append(b.top)
        }
        var fines = fineCells.sorted(by: inOrder).map { (key: $0, things: $1) }
        fineCells = [:]
        // (Kept squeezed: only those near the rider are opened, `CityLOD`.)
        out.fine = sideBySide(&fines) { f -> Built.Fine? in
            let centre = SIMD2(Float(f.key.x) + 0.5, Float(f.key.y) + 0.5) * Built.fineSize
            guard let ci = chunkIndex[key(centre)] else { return nil }
            let c = Laid.together(f.things)
            return Built.Fine(centre: centre, chunk: ci, top: c.textured.values.reduce(top(c.props, c.animated, c.windows)) { max($0, top($1)) },
                              geos: [c.props.makePacked(), c.animated.makePacked(), c.windows.makePacked()],
                              textured: c.textured.sorted { $0.key < $1.key }.compactMap { k, m in m.makePacked().map { (key: k, box: $0) } })
        }.compactMap { $0 }
        out.occluders = occluders
        out.signs = streetSigns
        out.water = water.makeGeometry()
        out.wheels = wheels
        out.pieces = pieces
        out.screens = screens
        return out
    }

    /// Where a station's sign post stands: where the map has it, or stepped back behind the race furniture's band
    /// (RaceZones) where the real street is narrower than the road and the post would stand in the race's boards.
    static func stationSpot(_ w: WorldModel, _ p: SIMD2<Float>) -> SIMD2<Float> {
        let zones = RaceZones.of(w)
        guard zones.blocks(w, p, radius: 0.3), let hit = w.index.nearest(p, within: 30) else { return p }
        let right = SIMD2(-hit.direction.y, hit.direction.x) * (hit.side < 0 ? -1 : 1)
        var o = hit.dist
        while o < hit.dist + 12, zones.blocks(w, p + right * (o - hit.dist), radius: 0.3) { o += 0.5 }
        return p + right * (o - hit.dist)
    }

    /// The landmarks as scene nodes, built off the main thread: one call from the ride scene.
    @MainActor static func node(_ w: WorldModel, mats: WorldMaterials, trees: Float = 1) async -> SCNNode {
        await nodes(w, mats: mats, trees: trees).root
    }

    /// The same, with the switch between each chunk's full and far versions (nil where there's nothing to switch), and
    /// the video boards to keep showing their pictures (nil on maps without them).
    @MainActor static func nodes(_ w: WorldModel, mats: WorldMaterials, trees: Float = 1) async
        -> (root: SCNNode, lod: CityLOD?, screens: VideoBoards?) {
        let root = SCNNode()
        let lod = CityLOD()
        var screens: VideoBoards?
        func done() -> (SCNNode, CityLOD?, VideoBoards?) { (root, lod.entries.isEmpty && lod.landmarks.isEmpty ? nil : lod, screens) }
        // What the map places from its data (props.json and its scenes), on any map.
        root.addChildNode(await MapPlacements.node(w, mats: mats))
        if w.city == nil, !w.design.lakes.isEmpty {
            // A map file's lakes (world.terrain.lakes): their surfaces, in the theme's water (lava, if it glows).
            var water = MeshData()
            for (i, lake) in w.lakes.polys.enumerated() where i < w.lakeLevels.count { water.cap(lake.pts, y: w.lakeLevels[i], .one, uv: LakeShore.sheet) }
            for (i, lake) in w.lakes.polys.enumerated() where i < w.lakeLevels.count { LakeShore.foam(w, bank: lake.pts, level: w.lakeLevels[i], into: &water) }
            if let geo = water.makeGeometry() { root.addChildNode(geo.node(mats.water)) }
        }
        // The river of a map with its own heights: its water, falling with its valley.
        if w.gridRiver != nil {
            var water = MeshData()
            GridRiverWater.ribbon(w, into: &water)
            if let geo = water.makeGeometry() { root.addChildNode(geo.node(mats.water)) }
        }
        guard !w.design.landmarks.isEmpty || (w.route.riverHalfWidth > 0 && w.gridRiver == nil) else { return done() }
        let built = await Task.detached(priority: .userInitiated) { build(w, trees: trees) }.value
        let materials = [mats.road, mats.glow, mats.props, mats.animated, mats.windows, mats.pools, mats.halos, mats.neon, mats.boards,
                         mats.paint, mats.paintGlow, mats.wires]
        if LaunchFlags.perf {
            var tris = 0, nodes = 0
            for c in built.chunks { for g in c.geos.compactMap({ $0 }) { tris += g.geometry.elements.first?.primitiveCount ?? 0; nodes += 1 } }
            for wh in built.wheels { tris += wh.props?.geometry.elements.first?.primitiveCount ?? 0 }
            tris += built.pieces.reduce(0) { $0 + $1.triangles }
            print("[perf] landmarks: \(built.chunks.count) chunks, \(nodes) geometry nodes, \(tris) triangles")
        }
        var lights: [SCNNode?] = []
        for (ci, c) in built.chunks.enumerated() {
            let n = SCNNode()
            for (i, box) in c.geos.enumerated() {
                guard let box, i < materials.count else { continue }
                let g = box.node(materials[i], shadow: [2, 3, 4].contains(i))
                if (5...7).contains(i) || i == 11 { g.renderingOrder = 5 }
                // Marks on the road you ride: after the road, before what stands on it (as the route's own chunks).
                if i == 9 || i == 10 { g.renderingOrder = -2 }
                n.addChildNode(g)
            }
            // Faces in projected textures, each look with its own material (ModelTextureShader).
            for t in ModelTextureShader.nodes(c, world: w, mats: mats) { n.addChildNode(t) }
            // The far version of what the chunk's cells hold in full (props, foliage, windows).
            if ci < built.far.count, let far = built.far[ci] {
                let light = SCNNode()
                light.name = "#city-far"   // `-bikar-perf` counts the far versions, the full cells and the rest apart
                for (j, box) in far.enumerated() { if let box { light.addChildNode(box.node(materials[2 + j])) } }
                for t in CityFacades.nodes(built.farFacades[ci], world: w, mats: mats, shadow: false) { light.addChildNode(t) }
                n.addChildNode(light)
                lights.append(light)
            } else {
                lights.append(nil)
            }
            // The signs on their posts and on the landmarks: clear round their plates' shapes (the lit shader draws
            // every pixel opaque, so the clear ones are cut out).
            for b in c.banners {
                let sign = MapScene.bannerNode(b, mats: mats)
                if let m = sign.geometry?.firstMaterial {
                    var mods = m.shaderModifiers ?? [:]
                    mods[.surface] = "if (_surface.diffuse.a < 0.5) { discard_fragment(); }"
                    m.shaderModifiers = mods
                }
                n.addChildNode(sign)
            }
            root.addChildNode(n)
        }
        // The full versions, cell by cell: hidden until the camera is near and the buildings don't hide them.
        var cellsByChunk = [[Int]](repeating: [], count: built.chunks.count)
        for f in built.fine {
            let n = SCNNode()
            for (j, box) in f.geos.enumerated() { if let box { n.addChildNode(box.node(materials[2 + j], shadow: true)) } }
            for t in ModelTextureShader.nodes(f.textured.filter { !CityFacades.isFacade($0.key) }, world: w, mats: mats) { n.addChildNode(t) }
            for t in CityFacades.nodes(f.textured, world: w, mats: mats, shadow: true) { n.addChildNode(t) }
            var packed: [ObjectIdentifier: PackedMesh] = [:]
            for box in f.geos.compactMap({ $0 }) + f.textured.map(\.box) { if let p = box.packed { packed[ObjectIdentifier(box.geometry)] = p } }
            let meshes = n.childNodes.compactMap { c in c.geometry.flatMap { g in packed[ObjectIdentifier(g)].map { CityLOD.Mesh(node: c, empty: g, packed: $0) } } }
            n.isHidden = true
            n.name = "#city-cell"
            root.addChildNode(n)
            cellsByChunk[f.chunk].append(lod.cells.count)
            lod.cells.append(CityLOD.Cell(centre: f.centre, node: n, meshes: meshes))
        }
        if let signs = built.signs { StreetDetail.attach(signs, cells: lod.cells.map { ($0.centre, $0.node) }, mats: mats) }
        for (ci, light) in lights.enumerated() {
            guard let light else { continue }
            lod.entries.append(CityLOD.Entry(centre: built.squares[ci].centre, half: built.squares[ci].half, far: light, cells: cellsByChunk[ci]))
        }
        if let grid = built.occluders, !built.fine.isEmpty {
            let chunkSquares = lights.indices.compactMap { ci in lights[ci] == nil ? nil : (centre: built.squares[ci].centre, top: built.farTops[ci]) }
            lod.visibility = CityVisibility(grid: grid, cells: built.fine.map { (centre: $0.centre, top: $0.top) }, cellSize: Built.fineSize,
                                            chunks: chunkSquares, chunkSize: Built.chunkSize)
            lod.world = w
        }
        if LaunchFlags.perf { print("[perf] city: \(lod.entries.count) chunks with a far version, \(lod.cells.count) cells of full detail") }
        if let water = built.water { root.addChildNode(water.node(mats.water)) }
        // The landmarks and bridges with a far version: each in full or far, by how near the camera is.
        for p in built.pieces {
            let full = SCNNode(), far = SCNNode()
            (full.name, far.name) = ("#landmark", "#landmark-far")
            for (j, box) in p.full.enumerated() { if let box { full.addChildNode(box.node(materials[2 + j], shadow: true)) } }
            for t in ModelTextureShader.nodes(p.textured, world: w, mats: mats) { full.addChildNode(t) }
            for (j, box) in p.far.enumerated() { if let box { far.addChildNode(box.node(materials[2 + j])) } }
            full.isHidden = true
            root.addChildNode(full)
            root.addChildNode(far)
            lod.landmarks.append(CityLOD.Landmark(lo: p.lo, hi: p.hi, full: [full], far: [far]))
        }
        for wheel in built.wheels {
            let holder = SCNNode()
            holder.simdPosition = wheel.hub
            holder.eulerAngles.y = wheel.yaw
            let rotor = SCNNode()
            if let g = wheel.props { rotor.addChildNode(g.node(mats.props, shadow: true)) }
            if let g = wheel.glow { rotor.addChildNode(g.node(mats.glow)) }
            if let i = wheel.piece {
                let far = SCNNode()
                if let g = wheel.farProps { far.addChildNode(g.node(mats.props)) }
                if let g = wheel.farGlow { far.addChildNode(g.node(mats.glow)) }
                for n in rotor.childNodes { n.isHidden = true }
                lod.landmarks[i].full += rotor.childNodes
                lod.landmarks[i].far.append(far)
                rotor.addChildNode(far)
            }
            turn(rotor, wheel.turn)
            holder.addChildNode(rotor)
            root.addChildNode(holder)
        }
        if let spot = built.screens.first, let s = VideoBoards(spot, mats: mats) {
            root.addChildNode(s.node)
            screens = s
        }
        return done()
    }

    /// Turns a landmark's part for ever, as its book says (a big wheel: seven minutes a turn).
    @MainActor private static func turn(_ n: SCNNode, _ t: LandmarkBook.Turn) {
        let a = CGFloat(t.direction) * .pi * 2
        n.runAction(.repeatForever(.rotateBy(x: 0, y: t.vertical ? a : 0, z: t.vertical ? 0 : a, duration: t.period(0))))
    }
}

/// A real city in the ride. Each 700 m chunk has a far version of its buildings, trees and railway (distant trees,
/// plain railway), and the full version is kept in 175 m cells. Near the camera the cells are drawn, beyond it the
/// far version; and of both, only what the buildings don't hide (`CityVisibility`): in a street that's the terraces
/// either side and what shows above them, a fraction of what's inside the camera's view.
@MainActor
final class CityLOD {
    struct Entry {
        let centre: SIMD2<Float>
        let half: Float
        let far: SCNNode
        let cells: [Int]
        var near = false
    }
    struct Cell {
        let centre: SIMD2<Float>
        let node: SCNNode
        /// Its meshes, each kept squeezed but while the camera's in reach (`open`).
        var meshes: [Mesh] = []
        var state = State.shut
        enum State { case shut, opening, open }
    }
    struct Mesh {
        let node: SCNNode
        let empty: SCNGeometry
        let packed: PackedMesh
    }
    /// A landmark or a bridge (`LandmarkPiece`): the ground it covers, and its nodes in full and in its far version.
    struct Landmark {
        let lo: SIMD2<Float>, hi: SIMD2<Float>
        var full: [SCNNode], far: [SCNNode]
        var near = false
    }
    var entries: [Entry] = []
    var cells: [Cell] = []
    var landmarks: [Landmark] = []
    var visibility: CityVisibility?
    var world: WorldModel?
    /// Full within this distance of a chunk's edge; back to far a little further out, so it doesn't flip at the line.
    /// The ride sets them for its graphics level (`GraphicsProfile.cityNear`).
    var near: Float = 380, release: Float = 450
    /// What's seen is worked out per square of this size (the camera's patch of road), a square ahead of need.
    private static let patch: Float = 24
    private var seen: [SIMD2<Int32>: CityVisibility.Seen] = [:]
    private var working = Set<SIMD2<Int32>>()
    private var current: CityVisibility.Seen?
    private var currentKey: SIMD2<Int32>?
    /// A chunk's cells are opened in the background once the camera's this far inside reach of drawing them (m past
    /// `release`), and shut again `shutting` past it.
    private static let ahead: Float = 200, shutting: Float = 350
    /// Opened, waiting to be hung: a cell a frame.
    private var opened: [(cell: Int, geos: [GeometryBox?])] = []
    /// For `-bikar-perf`.
    private(set) var hiddenCells = 0, hiddenChunks = 0, openedLate = 0
    var openCells: Int { cells.reduce(0) { $0 + ($1.state == .open ? 1 : 0) } }
    var packedBytes: Int { cells.reduce(0) { $0 + $1.meshes.reduce(0) { $0 + $1.packed.bytes } } }

    func update(camera: SIMD3<Float>) {
        let p = SIMD2(camera.x, camera.z)
        let see = visible(from: camera)
        hiddenCells = 0; hiddenChunks = 0
        // The landmarks each by their own distance, whatever hides the streets round them.
        for i in landmarks.indices {
            let l = landmarks[i]
            let d = simd_length(simd_max(simd_max(l.lo - p, p - l.hi), .zero))
            let near = l.near ? d <= release : d < self.near
            guard near != l.near else { continue }
            landmarks[i].near = near
            for n in l.full { n.isHidden = !near }
            for n in l.far { n.isHidden = near }
        }
        if !opened.isEmpty {
            let o = opened.removeFirst()
            hang(o.cell, o.geos)
        }
        var chunk = 0
        for i in entries.indices {
            let e = entries[i]
            let d = simd_length(simd_max(simd_abs(p - e.centre) - SIMD2(repeating: e.half), .zero))
            let near = e.near ? d <= release : d < self.near
            entries[i].near = near
            if d < release + Self.ahead {
                for c in e.cells where cells[c].state == .shut { open(c) }
            } else if d > release + Self.shutting {
                for c in e.cells where cells[c].state == .open { shut(c) }
            }
            let farSeen = see?.chunks[chunk] ?? true
            let hideFar = near || !farSeen
            if !near && !farSeen { hiddenChunks += 1 }
            if e.far.isHidden != hideFar { e.far.isHidden = hideFar }
            for c in e.cells {
                let shown = near && (see?.cells[c] ?? true)
                if near && !shown { hiddenCells += 1 }
                if shown, cells[c].state != .open {
                    // Wanted before it's ready (the ride's first picture, a jump along the road): opened here and now.
                    openedLate += 1
                    hang(c, cells[c].meshes.map { $0.packed.open() })
                }
                if cells[c].node.isHidden == shown { cells[c].node.isHidden = !shown }
            }
            chunk += 1
        }
    }

    /// Opens a cell's meshes in the background, to hang when they're ready.
    private func open(_ c: Int) {
        guard !cells[c].meshes.isEmpty else { cells[c].state = .open; return }
        cells[c].state = .opening
        let packed = cells[c].meshes.map(\.packed)
        Task.detached(priority: .utility) { [weak self] in
            let geos = packed.map { $0.open() }
            await MainActor.run { [weak self] in self?.opened.append((c, geos)) }
        }
    }

    /// Hangs a cell's meshes on its nodes in place of the empty ones, each in the same material.
    private func hang(_ c: Int, _ geos: [GeometryBox?]) {
        guard cells[c].state != .open else { return }
        cells[c].state = .open
        for (m, box) in zip(cells[c].meshes, geos) {
            guard let g = box?.geometry else { continue }
            g.materials = m.empty.materials
            m.node.geometry = g
        }
    }

    private func shut(_ c: Int) {
        cells[c].state = .shut
        for m in cells[c].meshes { m.node.geometry = m.empty }
    }

    /// What can be seen from the camera's patch of road, or nil for "everything" (a high or wandering camera, or
    /// nothing worked out yet). Patches are worked out in the background, the ones round the camera ahead of need;
    /// until a new patch's answer arrives the last one stands, with the new one's neighbours' added as they come.
    private func visible(from camera: SIMD3<Float>) -> CityVisibility.Seen? {
        guard let visibility, let world else { return nil }
        let p = SIMD2(camera.x, camera.z)
        // Only from about the saddle: within the eye height the answer allows for, and near a road.
        guard camera.y - world.ground(p.x, p.y).h < CityVisibility.eyeHeight - 0.5, world.index.nearest(p, within: 18) != nil else {
            current = nil; currentKey = nil
            return nil
        }
        let key = SIMD2(Int32((p.x / Self.patch).rounded(.down)), Int32((p.y / Self.patch).rounded(.down)))
        for dj in -1...1 {
            for di in -1...1 { request(key &+ SIMD2(Int32(di), Int32(dj)), visibility, world) }
        }
        if key != currentKey, let here = seen[key] {
            // What was seen from the last patch stays a moment longer: nothing goes at the instant of crossing.
            var both = here
            if let currentKey, let before = seen[currentKey] { both.formUnion(before) }
            current = both
            currentKey = key
            // Keep the answers round here; drop the ones left behind.
            if seen.count > 80 { seen = seen.filter { abs($0.key.x - key.x) <= 3 && abs($0.key.y - key.y) <= 3 } }
        }
        return key == currentKey ? current : nil
    }

    private func request(_ key: SIMD2<Int32>, _ visibility: CityVisibility, _ world: WorldModel) {
        guard seen[key] == nil, !working.contains(key) else { return }
        working.insert(key)
        let patch = Self.patch
        Task.detached(priority: .userInitiated) { [weak self] in
            // Eyes over the patch: its middle and corners, and the road nearest each (both sides of it).
            let lo = SIMD2(Float(key.x), Float(key.y)) * patch
            var spots: [SIMD2<Float>] = []
            for (u, v) in [(0.5, 0.5), (0, 0), (1, 0), (0, 1), (1, 1)] as [(Float, Float)] {
                let q = lo + SIMD2(u, v) * patch
                spots.append(q)
                if let hit = world.index.nearest(q, within: 40) {
                    let right = SIMD2(-hit.direction.y, hit.direction.x)
                    let foot = q - right * hit.side
                    spots.append(foot + right * 4)
                    spots.append(foot - right * 4)
                }
            }
            let eyes = spots.map { SIMD3($0.x, world.ground($0.x, $0.y).h + CityVisibility.eyeHeight, $0.y) }
            let out = visibility.seen(from: eyes)
            await MainActor.run { [weak self] in
                self?.working.remove(key)
                self?.seen[key] = out
            }
        }
    }
}
