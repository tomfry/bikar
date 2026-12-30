import BikarCore
import Foundation
import simd

/// One run of `OSMScenery.make`: fetch, read, then each layer into the map's files and world.
struct OSMBuild: Sendable {
    let request: OSMScenery.Request
    let progress: @Sendable (Double, String) -> Void

    /// The ride draws a map's placed models in 350 m squares of its world; each building square is one of them.
    static let square = 350.0
    /// Side roads go in blocks of this many squares a side (drawn in full everywhere: they're light).
    static let block = 5
    /// Triangles in a model, and in its far version (AGENTS.md's limits, with room to spare).
    static let fullTriangles = 48_000
    static let farTriangles = 4_800
    /// The most scenes of parked cars (a map may have 128 scenes in all).
    static let carScenes = 40
    /// The most building and road bytes written, so the map stays well inside 128 MB unzipped.
    static let modelBytes = 70 << 20

    func run() async throws -> OSMScenery.Result {
        let r = request
        let L = r.layers
        let routes = r.routes.filter { $0.count >= 2 }
        guard !L.isEmpty, !routes.isEmpty else { return OSMScenery.Result() }
        // How far along, kept so a busy server's notice shows at the same place on the bar.
        let at = OSMProgress()
        let report = self.progress
        let progress: @Sendable (Double, String) -> Void = { f, s in at.set(f); report(f, s) }
        let fetcher = OSMFetcher(client: OverpassClient(cache: r.cache, age: r.age) { report(at.get(), $0) }, geo: OSMGeo(origin: r.geo))
        let reach = r.reach

        // 1. Fetch.
        let needNear = !L.isDisjoint(with: [.buildings, .roads, .trees, .chart])
        progress(0.02, "Asking OpenStreetMap for what's along the route…")
        let near = needNear ? try await fetcher.near(routes, radius: reach + 40, buildings: L.contains(.buildings) || L.contains(.chart),
                                                     roads: L.contains(.roads) || L.contains(.chart), trees: L.contains(.trees)) { f in
            progress(0.02 + 0.4 * f, "Fetching buildings, roads and trees along the route…")
        } : OSMData()
        try Task.checkCancellation()
        let needCover = !L.isDisjoint(with: [.water, .landuse, .places, .chart, .trees])
        let margin = 300.0
        let rect = (lo: r.box.origin - P2(margin, margin), hi: r.box.origin + P2(r.box.size + margin, r.box.size + margin))
        let cover = needCover ? try await fetcher.cover(box: rect, routes: routes) { f in
            progress(0.42 + 0.3 * f, "Fetching land, water and places…")
        } : OSMData()
        try Task.checkCancellation()
        progress(0.73, "Reading the data…")
        return try build(fetcher.world(near: near, cover: cover))
    }

    /// The scenery from data already read (what `run` fetched, or a test's).
    func build(_ world: OSMWorld) throws -> OSMScenery.Result {
        let r = request
        let L = r.layers
        var result = OSMScenery.Result()
        let routes = r.routes.filter { $0.count >= 2 }
        guard !L.isEmpty, !routes.isEmpty else { return result }
        let geo = OSMGeo(origin: r.geo)
        let reach = r.reach
        let progress = self.progress
        let margin = min(300.0, r.box.size * 0.2)
        let rect = (lo: r.box.origin - P2(margin, margin), hi: r.box.origin + P2(r.box.size + margin, r.box.size + margin))
        let route = SegmentIndex(lines: routes, cell: 50, closed: true)
        let groundFn = r.ground
        let ground: (P2) -> Double? = { groundFn($0) }
        let middle = routes[0].reduce(P2.zero, +) / Double(routes[0].count)
        let feel = OSMLand.feel(latitude: r.geo.x, longitude: r.geo.y, altitude: ground(middle))
        let areas = AreaIndex(world.areas)

        // 2. Water, the country and places.
        if L.contains(.water) {
            progress(0.75, "Laying out the water…")
            result.coasts = OSMWater.coasts(world, rect: rect, routes: routes)
            result.lakes = OSMWater.lakes(world, route: route, routes: routes, box: rect, ground: ground)
            if let river = OSMWater.river(world, route: route, box: rect) {
                result.rivers = [river]
                if let n = river.name { result.notes.append(n) }
            }
            if !result.coasts.isEmpty { result.notes.append("The coast") }
            if !result.lakes.isEmpty { result.notes.append(result.lakes.count == 1 ? "A lake" : "\(result.lakes.count) lakes") }
        }
        if L.contains(.landuse) {
            result.regions = OSMLand.regions(world, box: r.box, coasts: result.coasts, geo: geo, ground: ground)
            result.followRegions = !result.regions.isEmpty
            let kinds = Set(result.regions.map(\.biome)).sorted()
            if !kinds.isEmpty { result.notes.append("The country: \(kinds.joined(separator: ", "))") }
        }
        if L.contains(.places) {
            result.villages = OSMLand.villages(world, box: r.box, route: route, coastline: SegmentIndex(lines: world.coastline, cell: 200),
                                               lakes: result.lakes, ground: ground)
            if !result.villages.isEmpty { result.notes.append("\(result.villages.count) towns and villages named") }
        }
        try Task.checkCancellation()

        // 3. Buildings and side roads.
        progress(0.8, "Raising the buildings…")
        var shapes: [OSMBuildings.Shape] = []
        if L.contains(.buildings) {
            var rng = OSMRandom(seed: 42)
            // Every road there is, the routes' and the rest: a house's door faces the nearest.
            let streets = SegmentIndex(lines: routes + world.highways.map(\.pts), cell: 50)
            for b in world.buildings {
                let c = Geo2.centroid(b.ring)
                let (lo, hi) = Geo2.bounds(b.ring)
                let half = simd_length(hi - lo) / 2
                let d = route.distance(c, within: reach + half + 1)
                guard d <= reach + half else { continue }
                // Never on the ride's road: no corner, no edge within 6 m of it.
                if d < half + 8 {
                    let edge = Geo2.densify(b.ring + [b.ring[0]], step: 1.5)
                    if edge.contains(where: { route.distance($0, within: 6.5) < 6.5 }) { continue }
                    if let hit = route.nearest(c, within: half + 8), Geo2.contains(b.ring, hit.point) { continue }
                }
                if let s = OSMBuildings.shape(b, feel: feel, landuse: areas.kind(at: c), distance: d,
                                               street: streets.nearest(c, within: 120)?.point, ground: ground, rng: &rng) { shapes.append(s) }
            }
        }
        var ribbons: [OSMRoads.Ribbon] = []
        var lots: [OSMParking.Lot] = [], barriers: [OSMBarriers.Run] = []
        if L.contains(.roads) {
            ribbons = OSMRoads.ribbons(world.highways, route: route, reach: reach)
            let walls = RingIndex(world.buildings.map(\.ring))
            lots = OSMParking.lots(world.parking, route: route, ribbons: ribbons, reach: reach, ground: ground) { walls.near($0, margin: 1.2) }
            barriers = OSMBarriers.runs(world.barriers, route: route, ribbons: ribbons) { walls.near($0, margin: 0.4) }
        }

        let origin = r.worldOrigin ?? middle
        func key(_ p: P2) -> SIMD2<Int> { SIMD2(Int(((p.x - origin.x) / Self.square).rounded(.down)), Int(((p.y - origin.y) / Self.square).rounded(.down))) }
        func centre(_ k: SIMD2<Int>) -> P2 { origin + (P2(Double(k.x), Double(k.y)) + 0.5) * Self.square }
        func name(_ prefix: String, _ k: SIMD2<Int>) -> String { "\(prefix)-\(k.x + 5000)-\(k.y + 5000)" }

        var files: [String: Data] = [:]
        var props: [JSONLike] = []
        var bytes = 0

        // Side roads: a model a block, drawn in full everywhere.
        var roadModels = 0, roadMetres = 0.0
        if !ribbons.isEmpty || !lots.isEmpty {
            let B = Self.block
            var blocks: [SIMD2<Int>: [String: (pos: [SIMD3<Double>], tri: [Int])]] = [:]
            func blockKey(_ k: SIMD2<Int>) -> SIMD2<Int> { SIMD2(Int((Double(k.x) / Double(B)).rounded(.down)), Int((Double(k.y) / Double(B)).rounded(.down))) }
            func blockCentre(_ b: SIMD2<Int>) -> P2 { centre(SIMD2(b.x * B + B / 2, b.y * B + B / 2)) }
            // Wider roads last, so they're drawn over the paths where they cross.
            for rb in ribbons.sorted(by: { $0.lift < $1.lift }) {
                roadMetres += Geo2.length(rb.pts)
                let (lo, hi) = Geo2.bounds(rb.pts)
                let b0 = blockKey(key(lo)), b1 = blockKey(key(hi))
                for bx in b0.x...b1.x {
                    for by in b0.y...b1.y {
                        let bk = SIMD2(bx, by)
                        let c = blockCentre(bk)
                        let half = Double(B) * Self.square / 2
                        for piece in Geo2.clip(rb.pts, lo: c - half, hi: c + half) {
                            var piece2 = rb
                            piece2.pts = piece
                            var entry = blocks[bk]?[rb.material] ?? ([], [])
                            OSMRoads.draw(piece2, origin: c, positions: &entry.pos, triangles: &entry.tri)
                            blocks[bk, default: [:]][rb.material] = entry
                        }
                    }
                }
            }
            // The car parks and their bays' lines.
            for lot in lots {
                let (lo, hi) = Geo2.bounds(lot.ring)
                let b0 = blockKey(key(lo)), b1 = blockKey(key(hi)), half = Double(B) * Self.square / 2
                for bx in b0.x...b1.x {
                    for by in b0.y...b1.y {
                        let bk = SIMD2(bx, by), c = blockCentre(bk)
                        var surface = OSMBarriers.Mesh(), marks = OSMBarriers.Mesh()
                        OSMParking.draw(lot, origin: c, lo: c - half, hi: c + half, route: route, ground: ground, into: &surface)
                        OSMParking.drawLines(lot, origin: c, lo: c - half, hi: c + half, into: &marks)
                        for (mat, m) in [(lot.gravel ? OSMParking.loose : OSMParking.tarmac, surface), (OSMParking.lines, marks)] where !m.triangles.isEmpty {
                            var entry = blocks[bk]?[mat] ?? ([], [])
                            let base = entry.pos.count
                            entry.pos += m.positions
                            entry.tri += m.triangles.map { $0 + base }
                            blocks[bk, default: [:]][mat] = entry
                        }
                    }
                }
            }
            if !lots.isEmpty { result.notes.append(lots.count == 1 ? "A car park" : "\(lots.count) car parks and lay-bys") }
            for (bk, meshes) in blocks.sorted(by: { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }) {
                var obj = OBJText(header: ["Roads and paths from OpenStreetMap (ODbL), laid on the ground by Bikar Maps."])
                obj.part("roads")
                var tris = 0
                for (mat, m) in meshes.sorted(by: { $0.key < $1.key }) {
                    // A block that would be too heavy keeps what fits.
                    if tris + m.tri.count / 3 > Self.fullTriangles { continue }
                    tris += m.tri.count / 3
                    obj.mesh(mat, positions: m.pos, colours: [], uvs: [], triangles: m.tri)
                }
                guard obj.triangles > 0 else { continue }
                let n = name("osm-roads", bk)
                let data = obj.data
                bytes += data.count
                files["models/\(n).obj"] = data
                props.append(["model": .s(n), "at": .pt(blockCentre(bk))])
                roadModels += 1
            }
            if roadMetres > 0 { result.notes.append(String(format: "%.0f km of side roads and paths", roadMetres / 1000)) }
        }

        // The cars in the car parks: a scene a square.
        var carScenes: [SIMD2<Int>: [JSONLike]] = [:]
        for lot in lots {
            for k in Set(lot.bays.filter(\.car).map { key($0.centre) }) {
                let c = centre(k)
                carScenes[k, default: []] += OSMParking.pieces(lot, origin: c, lo: c - Self.square / 2, hi: c + Self.square / 2)
            }
        }
        for (k, pieces) in carScenes.sorted(by: { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }).prefix(Self.carScenes) {
            let n = name("osm-cars", k)
            files["scenes/\(n).json"] = Data(("{ \"pieces\": [\n  " + pieces.map(\.text).joined(separator: ",\n  ") + "\n] }\n").utf8)
            props.append(["scene": .s(n), "at": .pt(centre(k))])
        }
        if !carScenes.isEmpty {
            files["models/\(OSMParking.car).obj"] = OSMParking.carModel(far: false)
            files["models/\(OSMParking.car).far.obj"] = OSMParking.carModel(far: true)
            roadModels += 1
        }

        // Buildings, and the walls and hedges round them: a model a square, the squares with the most building near the road
        // first, within the models left.
        var buildingCount = 0, squareCount = 0, walled = 0.0, hedged = 0.0
        var drawnShapes: [OSMBuildings.Shape] = [], drawnRuns: [OSMBarriers.Run] = []
        if !shapes.isEmpty || !barriers.isEmpty {
            var bySquare: [SIMD2<Int>: [OSMBuildings.Shape]] = [:]
            for s in shapes { bySquare[key(s.centre), default: []].append(s) }
            var runsIn: [SIMD2<Int>: [OSMBarriers.Run]] = [:]
            for run in barriers {
                let (lo, hi) = Geo2.bounds(run.pts)
                let a = key(lo), b = key(hi)
                for i in a.x...b.x {
                    for j in a.y...b.y {
                        let k = SIMD2(i, j), c = centre(k)
                        for pts in Geo2.clip(run.pts, lo: c - Self.square / 2, hi: c + Self.square / 2) where Geo2.length(pts) > 0.5 {
                            runsIn[k, default: []].append(OSMBarriers.Run(hedge: run.hedge, height: run.height, pts: pts))
                        }
                    }
                }
            }
            // (A square with walls and no buildings counts for a little.)
            for k in runsIn.keys where bySquare[k] == nil { bySquare[k] = [] }
            func weight(_ s: OSMBuildings.Shape) -> Double { s.area * (s.distance < 60 ? 1 : (s.distance < 150 ? 0.5 : 0.2)) }
            let ranked = bySquare.map { ($0.key, $0.value.reduce(0) { $0 + weight($1) }) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : ($0.0.x, $0.0.y) < ($1.0.x, $1.0.y) }
            var room = max(0, r.maxModels - roadModels - 1)
            // More squares than models: the rest get stock buildings (a scene a square), so room is kept for them.
            let overflow = ranked.count { !bySquare[$0.0]!.isEmpty } > room
            if overflow { room = max(0, room - OSMBuildings.stock.count) }
            for (k, _) in ranked.prefix(room) {
                guard bytes < Self.modelBytes else { break }
                // The nearest the road first, within the triangles a model may have.
                let list = bySquare[k]!.sorted { $0.distance < $1.distance }
                let c = centre(k)
                var obj = OBJText(header: ["Buildings from OpenStreetMap (ODbL), raised by Bikar Maps: each a stand part on its own ground."])
                var kept: [OSMBuildings.Shape] = []
                for s in list {
                    if obj.triangles + s.triangles > Self.fullTriangles { break }
                    OSMBuildings.draw(s, index: kept.count, origin: c, far: false, into: &obj)
                    kept.append(s)
                }
                var walls = OSMBarriers.Mesh(), hedges = OSMBarriers.Mesh(), leaves: [OSMBarriers.Leaves] = [], part = 0
                var left = Self.fullTriangles - obj.triangles
                var runs: [OSMBarriers.Run] = []
                for r in runsIn[k] ?? [] {
                    let cost = OSMBarriers.triangles(r, far: false)
                    if cost > left { continue }
                    left -= cost
                    OSMBarriers.draw(r, origin: c, route: route, far: false, part: &part, walls: &walls, hedges: &hedges, leaves: &leaves)
                    runs.append(r)
                    if r.hedge { hedged += Geo2.length(r.pts) } else { walled += Geo2.length(r.pts) }
                }
                guard !kept.isEmpty || !runs.isEmpty else { continue }
                if !runs.isEmpty {
                    obj.part("walls")
                    obj.mesh(OSMBarriers.wall, positions: walls.positions, colours: walls.colours, uvs: [], triangles: walls.triangles)
                    obj.mesh(OSMBarriers.hedge, positions: hedges.positions, colours: hedges.colours, uvs: [], triangles: hedges.triangles)
                    for l in leaves { l.write(&obj, origin: c) }
                    drawnRuns += runs
                }
                // The far version: the biggest first, within its triangles, each under its own roof while that leaves room for
                // the rest as plain blocks.
                var far = OBJText(header: ["The far version: walls and roofs."])
                for (rank, (i, s)) in kept.enumerated().sorted(by: { $0.element.area > $1.element.area }).enumerated() {
                    let plain = far.triangles + s.shell + 10 * (kept.count - rank - 1) > Self.farTriangles
                    if far.triangles + (plain ? 10 : s.shell) > Self.farTriangles { break }
                    if s.area < 30 && kept.count > 120 { continue }
                    OSMBuildings.draw(s, index: i, origin: c, far: true, plain: plain, into: &far)
                }
                var farHedges = OSMBarriers.Mesh()
                for r in runs where far.triangles + farHedges.triangles.count / 3 + OSMBarriers.triangles(r, far: true) <= Self.farTriangles {
                    OSMBarriers.draw(r, origin: c, route: route, far: true, part: &part, walls: &walls, hedges: &farHedges, leaves: &leaves)
                }
                if !farHedges.triangles.isEmpty {
                    far.part("walls")
                    far.mesh(OSMBarriers.hedge, positions: farHedges.positions, colours: farHedges.colours, uvs: [], triangles: farHedges.triangles)
                }
                let n = name("osm", k)
                let data = obj.data
                files["models/\(n).obj"] = data
                bytes += data.count
                if far.triangles > 0 {
                    let fd = far.data
                    files["models/\(n).far.obj"] = fd
                    bytes += fd.count
                }
                props.append(["model": .s(n), "at": .pt(c)])
                buildingCount += kept.count
                squareCount += kept.isEmpty ? 0 : 1
                drawnShapes += kept
            }
            // The squares past the models: their buildings by the road as stock buildings, turned and sized to fit.
            var stockCount = 0, stockUsed = Set<String>()
            if overflow {
                for (k, _) in ranked.dropFirst(room).prefix(120 - min(carScenes.count, Self.carScenes)) {
                    let list = bySquare[k]!.filter { $0.distance < 160 }.sorted { $0.distance < $1.distance }.prefix(1500)
                    guard !list.isEmpty else { continue }
                    let c = centre(k)
                    var pieces: [JSONLike] = []
                    for s in list {
                        let p = OSMBuildings.stockPiece(s)
                        stockUsed.insert(p.name)
                        pieces.append(["model": .s(p.name), "at": .pt(s.centre - c), "yaw": .n(p.yaw), "scale": .n(p.scale)])
                    }
                    let n = name("osm-town", k)
                    files["scenes/\(n).json"] = Data(("{ \"pieces\": [\n  " + pieces.map(\.text).joined(separator: ",\n  ") + "\n] }\n").utf8)
                    props.append(["scene": .s(n), "at": .pt(c)])
                    stockCount += list.count
                    drawnShapes += list
                }
                for s in OSMBuildings.stock where stockUsed.contains(s.name) { files["models/\(s.name).obj"] = OSMBuildings.stockModel(s, feel: feel) }
            }
            if buildingCount > 0 { result.notes.insert("\(buildingCount.formatted()) buildings in \(squareCount) squares", at: 0) }
            if stockCount > 0 {
                result.notes.insert("\(stockCount.formatted()) more as plain blocks (the map's limit on models)", at: 1)
            }
        }

        if hedged + walled >= 100 {
            let bits = [(walled, "walls"), (hedged, "hedges")].filter { $0.0 >= 50 }.map { String(format: "%.1f km of ", $0.0 / 1000) + $0.1 }
            result.notes.append(bits.joined(separator: " and "))
        }

        // What the buildings, the car parks, the walls and the hedges keep clear of Bikar's own scenery (its trees, houses
        // and roadside), never the road itself; and the verges of the town country's roads, where Bikar would raise
        // blocks of its own (only with buildings).
        if !drawnShapes.isEmpty || !drawnRuns.isEmpty || !lots.isEmpty {
            let clears = Self.clearings(drawnShapes, route: route, limit: 3000)
                + (drawnShapes.isEmpty ? [] : OSMLand.townVerges(result.regions, routes: routes, route: route).prefix(3000))
                + OSMParking.clearings(lots, route: route, limit: 800) + OSMBarriers.clearings(drawnRuns, route: route, limit: 2500)
            if !clears.isEmpty {
                files["models/osm-clear.obj"] = Data("# Nothing to see: a placement that keeps Bikar's own scenery off the map's buildings.\nv 0 -3 0\nv 0.01 -3 0\nv 0 -3 0.01\nf 1 3 2\n".utf8)
                for (p, radius) in clears {
                    props.append(["model": .s("osm-clear"), "at": .pt(p), "clear": .n((radius * 10).rounded() / 10)])
                }
            }
        }
        try Task.checkCancellation()

        // 4. Trees.
        if L.contains(.trees) {
            progress(0.88, "Planting the trees…")
            let blockers = OSMTrees.Blockers(roads: SegmentIndex(lines: ribbons.map(\.pts), cell: 40), buildings: RingIndex(drawnShapes.map(\.ring) + lots.map(\.ring)))
            let (rlo, rhi) = Geo2.bounds(routes.flatMap { $0 })
            let items = OSMTrees.items(world, route: route, corridor: (rlo - reach - 30, rhi + reach + 30), blockers: blockers, reach: reach,
                                       feel: feel, houses: drawnShapes, latitude: r.geo.x, maxCopies: 7000, maxPlacements: 7000)
            props += items.map(\.json)
            let copies = items.reduce(0) { $0 + $1.copies }
            if copies > 0 { result.notes.append("\(copies.formatted()) trees") }
        }

        if !props.isEmpty {
            files["props.json"] = Data(("{ \"props\": [\n  " + props.map(\.text).joined(separator: ",\n  ") + "\n] }\n").utf8)
            files["materials.json"] = Self.materials().encoded()
        }

        // 5. The drawn map.
        if L.contains(.chart) {
            progress(0.93, "Drawing the map…")
            var named = Set<String>()
            let places = world.places.compactMap { p -> (name: String, kind: String, at: P2)? in
                guard p.kind != "quarter", let n = OSMNames.label(p.name), named.insert(n).inserted else { return nil }
                return (n, p.kind, p.at)
            }
            if let chart = OSMChart.draw(world, box: r.box, coasts: result.coasts, lakes: result.lakes, routes: routes, title: r.name,
                                         places: places) {
                files["chart.png"] = chart.png
                files["chart.json"] = chart.json
                result.notes.append("A drawn map")
            }
        }
        result.files = files
        progress(1, "Done")
        return result
    }

    /// The materials the models use: the walls and roofs in the world's building materials, glass, doors, and the ribbons'
    /// colours.
    static func materials() -> ModelMaterials {
        var m = ModelMaterials()
        m.materials["osm-roof-flat"] = .init(build: .init(wall: "render", roof: "screed", seed: 0.21))
        m.materials["osm-roof-slate"] = .init(build: .init(wall: "render", roof: "slate", seed: 0.37))
        m.materials["osm-roof-tile"] = .init(build: .init(wall: "render", roof: "plain-tile", seed: 0.53))
        m.materials["osm-roof-pantile"] = .init(build: .init(wall: "render", roof: "pantile", seed: 0.61))
        m.materials["osm-roof-shingle"] = .init(build: .init(wall: "render", roof: "shingle", seed: 0.17))
        for w in OSMBuildings.wallMaterials { m.materials[w.name] = .init(build: .init(wall: w.build, roof: "screed", seed: w.seed)) }
        m.materials["osm-door"] = .init(hex: "#ffffff", roughness: 0.6)
        m.materials["osm-glass"] = .init(hex: "#e6eeee", roughness: 0.15)
        // A wall's stones at their real size, over its own colour.
        m.materials[OSMBarriers.wall] = .init(texture: "base:stone-wall.png", roughness: 0.95,
                                              project: .init(tile: SIMD2(1.6, 1.6), contrast: 0.9, normal: "base:stone-wall-n.png"))
        m.materials[OSMBarriers.hedge] = .init(hex: "#ffffff", roughness: 0.95)
        m.materials[OSMBarriers.leaves] = .init(doubleSided: true)
        m.materials[OSMParking.tarmac] = .init(hex: "#5c5b5c", roughness: 0.9)
        m.materials[OSMParking.loose] = .init(hex: "#918876", roughness: 0.95)
        m.materials[OSMParking.lines] = .init(hex: "#d4d2c8", roughness: 0.8)
        m.materials["osm-car-glass"] = .init(hex: "#ffffff", roughness: 0.15)
        m.materials["osm-car-trim"] = .init(hex: "#ffffff", roughness: 0.6)
        for (name, hex) in OSMRoads.materials { m.materials[name] = .init(hex: hex, roughness: 0.9) }
        return m
    }

    /// Circles that keep Bikar's own scenery (its trees, cottages and town blocks) off the buildings, none reaching the
    /// ride's road (which would take its roadside away): by the road, where Bikar puts its own houses, a circle for each
    /// 15 m cell with a building in it (30 m from 30 m out); further out, one for each 120 m cell. The nearest the road
    /// first, at most `limit`.
    static func clearings(_ shapes: [OSMBuildings.Shape], route: SegmentIndex, limit: Int) -> [(P2, Double)] {
        let band = 60.0
        func cells(_ size: Double) -> Set<SIMD2<Int>> {
            var out = Set<SIMD2<Int>>()
            for s in shapes {
                let (lo, hi) = Geo2.bounds(s.ring)
                for i in Int(((lo.x - 3) / size).rounded(.down))...Int(((hi.x + 3) / size).rounded(.down)) {
                    for j in Int(((lo.y - 3) / size).rounded(.down))...Int(((hi.y + 3) / size).rounded(.down)) { out.insert(SIMD2(i, j)) }
                }
            }
            return out
        }
        var out: [(d: Double, p: P2, r: Double)] = []
        for (size, from, to) in [(15.0, 0.0, 30.0), (30.0, 30.0, band), (120.0, band, Double.infinity)] {
            for k in cells(size) {
                let c = (P2(Double(k.x), Double(k.y)) + 0.5) * size
                let d = route.distance(c, within: band + size)
                guard d >= from, d < to else { continue }
                let radius = min(size * 0.7072, d - 1.5)
                guard radius >= 4 else { continue }
                out.append((d, c, radius))
            }
        }
        return out.sorted { $0.d < $1.d }.prefix(limit).map { ($0.p, $0.r) }
    }
}

/// The progress bar's place, shared with the Overpass client's notices.
final class OSMProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var fraction = 0.0
    func set(_ f: Double) { lock.lock(); fraction = f; lock.unlock() }
    func get() -> Double { lock.lock(); defer { lock.unlock() }; return fraction }
}

/// Land-use areas bucketed for "what land is this point on?".
struct AreaIndex: Sendable {
    let areas: [OSMWorld.Area]
    private var buckets: [SIMD2<Int32>: [Int32]] = [:]
    let cell = 250.0

    init(_ areas: [OSMWorld.Area]) {
        self.areas = areas
        for (k, a) in areas.enumerated() {
            let b = Geo2.bounds(a.outers.flatMap { $0 })
            guard b.lo.x <= b.hi.x else { continue }
            let i0 = Int32((b.lo.x / cell).rounded(.down)), i1 = Int32((b.hi.x / cell).rounded(.down))
            let j0 = Int32((b.lo.y / cell).rounded(.down)), j1 = Int32((b.hi.y / cell).rounded(.down))
            guard (i1 - i0 + 1) * (j1 - j0 + 1) < 40_000 else { continue }
            for i in i0...i1 { for j in j0...j1 { buckets[SIMD2(i, j), default: []].append(Int32(k)) } }
        }
    }

    /// The land use at a point: the smallest area containing it of residential, commercial, industrial or farmland
    /// kinds (what decides how a building is built).
    func kind(at p: P2) -> OSMWorld.AreaKind? {
        let k = SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)))
        var best: (OSMWorld.AreaKind, Double)?
        for i in buckets[k] ?? [] {
            let a = areas[Int(i)]
            guard [.residential, .commercial, .industrial, .farmland, .meadow].contains(a.kind), a.contains(p) else { continue }
            let size = a.area
            if best == nil || size < best!.1 { best = (a.kind, size) }
        }
        return best?.0
    }
}
