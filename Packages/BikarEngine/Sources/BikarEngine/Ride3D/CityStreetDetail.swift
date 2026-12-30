import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// The small things along a real city's ridden roads (`CityDetail`, from OpenStreetMap): traffic signals, crossings
/// and their beacons, bus stops, post boxes, benches, bollards, cycle stands and hire stations, bins, statues, park
/// railings, walls and hedges, pitches with their markings, playgrounds, and the shops and pubs with their names over
/// the door. Their colours, the fascias' palettes and the parts (a phone box, a flag) are the map's building kit's
/// (`city-kit.json`: `detail.*`, `fascia.*`).
///
/// All of it is near-only: it goes into each 175 m cell's full version and the far version gets nothing, so beyond
/// about 400 m it costs nothing. Nothing stands in the ridden road's carriageway or inside a building (shop fronts
/// are on the wall). The names are drawn into a few atlas textures (`Signs`), one fascia a tile.
extension Landmarks {
    enum StreetDetail {
        static func col(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }
        static func hash(_ p: SIMD2<Float>) -> UInt32 { Noise.hash(Int32((p.x * 2).rounded()), Int32((p.y * 2).rounded()), 7717) }

        // MARK: Names on signs

        /// One name on a fascia: the text and its colours.
        struct Tile: Hashable, Sendable {
            var name: String
            var fill: UInt32
            var text: UInt32
            var serif: Bool
        }

        /// The textured part: pages of name tiles, and for each cell the fascia fronts that use each page.
        struct Signs: Sendable {
            var pages: [[Tile]] = []
            var meshes: [(centre: SIMD2<Float>, page: Int, geo: GeometryBox)] = []
            /// How brightly they're lit at night (the kit's `fascia.glow`); by day they aren't.
            var glow: Float = 0.22
        }

        static let tileW = 320, tileH = 40, columns = 4, rows = 32
        static var pageSize: Int { columns * rows }

        /// A page of names: each tile its fascia's colour with the name across it.
        @MainActor static func atlas(_ tiles: [Tile]) -> UIImage {
            let size = CGSize(width: tileW * columns, height: tileH * rows)
            return RetroTextures.render(size, scale: 1) { r in
                let c = r.cgContext
                c.setFillColor(UIColor(hex: 0x202020).cgColor)
                c.fill(CGRect(origin: .zero, size: size))
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                style.lineBreakMode = .byClipping
                for (i, t) in tiles.enumerated() {
                    let rect = CGRect(x: (i % columns) * tileW, y: (i / columns) * tileH, width: tileW, height: tileH)
                    c.setFillColor(UIColor(hex: t.fill).cgColor)
                    c.fill(rect)
                    // A thin line round the board, in the lettering's colour.
                    c.setStrokeColor(UIColor(hex: t.text).withAlphaComponent(0.45).cgColor)
                    c.setLineWidth(1)
                    c.stroke(rect.insetBy(dx: 3.5, dy: 3.5))
                    let text = t.name as NSString
                    var fontSize: CGFloat = 25
                    func font() -> UIFont {
                        t.serif ? (UIFont(name: "Georgia-Bold", size: fontSize) ?? .systemFont(ofSize: fontSize, weight: .bold))
                                : .systemFont(ofSize: fontSize, weight: .bold)
                    }
                    var attrs: [NSAttributedString.Key: Any] = [.font: font(), .foregroundColor: UIColor(hex: t.text), .paragraphStyle: style]
                    while text.size(withAttributes: attrs).width > CGFloat(tileW) - 18, fontSize > 9 {
                        fontSize -= 1
                        attrs[.font] = font()
                    }
                    let h = text.size(withAttributes: attrs).height
                    text.draw(in: CGRect(x: rect.minX + 6, y: rect.midY - h / 2, width: rect.width - 12, height: h + 2), withAttributes: attrs)
                }
            }
        }

        /// Hangs each cell's fascia fronts on that cell's node, so they come and go with the rest of its detail.
        @MainActor static func attach(_ signs: Signs, cells: [(centre: SIMD2<Float>, node: SCNNode)], mats: WorldMaterials) {
            func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / Built.fineSize).rounded(.down)), Int32((p.y / Built.fineSize).rounded(.down))) }
            var nodes: [SIMD2<Int32>: SCNNode] = [:]
            for c in cells { nodes[key(c.centre)] = c.node }
            var materials: [Int: SCNMaterial] = [:]
            for m in signs.meshes where m.page < signs.pages.count {
                guard let node = nodes[key(m.centre)] else { continue }
                let material: SCNMaterial
                if let made = materials[m.page] {
                    material = made
                } else {
                    material = mats.sign(atlas(signs.pages[m.page]), glow: CGFloat(signs.glow))
                    materials[m.page] = material
                }
                node.addChildNode(m.geo.node(material))
            }
        }

        /// A fascia's colours, from the map's building kit: a chain's own where the kit knows it (`fascia.chains`: name, fill,
        /// lettering), else one of its trade's (`fascia.<kind>`, or `fascia.other`); a pub's lettering in a serif face
        /// (`fascia.serif`, the kind).
        static func tile(_ name: String, kind: Int, hash h: UInt32, look: CityLook) -> Tile {
            let lower = name.lowercased()
            for e in look.palette("fascia.chains") where e.count == 3 && (lower.hasPrefix(e[0]) || lower.contains(" " + e[0])) {
                return Tile(name: name, fill: look.hex(e[1]), text: look.hex(e[2]), serif: false)
            }
            var set = look.palette("fascia.\(kind)")
            if set.isEmpty { set = look.palette("fascia.other") }
            guard !set.isEmpty else { return Tile(name: name, fill: 0x222222, text: 0xFFFFFF, serif: false) }
            let pick = set[Int(h % UInt32(set.count))]
            return Tile(name: name, fill: look.hex(pick[0]), text: look.hex(pick.count > 1 ? pick[1] : "#ffffff"), serif: kind == Int(look.n("fascia.serif", -1)))
        }

        // MARK: Building it

        /// Everything the data has within reach of this course, into `add` cell by cell (full version only), and the
        /// fascia fronts to hang on the cells afterwards.
        static func build(_ w: WorldModel, _ site: Site, _ city: CityWorld, _ add: (Kit, Kit, SIMD2<Float>) -> Void) -> Signs? {
            guard let b = run(w, site, city, record: false) else { return nil }
            return finish(b, add)
        }

        /// Where everything `build` stands, for the clash check (the meshes are thrown away).
        static func footprints(_ w: WorldModel, _ site: Site, _ city: CityWorld) -> [Footprint] {
            run(w, site, city, record: true)?.store.footprints ?? []
        }

        // MARK: What's taken

        /// Footprints by 8 m cell, for asking whether something would stand in any of them.
        struct Occupancy: Sendable {
            private var cells: [SIMD2<Int32>: [Footprint]] = [:]
            private static let size: Float = 8

            init(_ list: [Footprint] = []) { for f in list { add(f) } }

            mutating func add(_ f: Footprint) {
                let r = f.radius
                guard r < 40 else { return }
                let lo = Self.key(f.centre - SIMD2(repeating: r)), hi = Self.key(f.centre + SIMD2(repeating: r))
                for j in lo.y...hi.y { for i in lo.x...hi.x { cells[SIMD2(i, j), default: []].append(f) } }
            }

            func blocks(_ f: Footprint) -> Bool {
                guard !cells.isEmpty else { return false }
                let r = f.radius
                let lo = Self.key(f.centre - SIMD2(repeating: r)), hi = Self.key(f.centre + SIMD2(repeating: r))
                for j in lo.y...hi.y {
                    for i in lo.x...hi.x {
                        if let list = cells[SIMD2(i, j)], list.contains(where: { $0.overlaps(f) }) { return true }
                    }
                }
                return false
            }

            private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / size).rounded(.down)), Int32((p.y / size).rounded(.down))) }
        }

        private static let placedCache = LockedBox<(key: String, list: [Footprint])?>(nil)
        private static let linesCache = LockedBox<(key: String, lines: Occupancy)?>(nil)

        /// The mapped walls, fences, railings and hedges near the course (as `build` puts them): the race's crowd
        /// stands either side of them, never in them.
        static func lines(_ w: WorldModel, _ site: Site, _ city: CityWorld) -> Occupancy {
            if let hit = linesCache.withLock({ $0 }), hit.key == w.key { return hit.lines }
            let lines = Occupancy(placed(w, site, city).filter { ["wall", "fence", "railing", "hedge"].contains($0.kind) })
            linesCache.withLock { $0 = (w.key, lines) }
            return lines
        }
        private static let occupancyCache = LockedBox<(key: String, occupancy: Occupancy)?>(nil)
        private static let working = NSRecursiveLock()

        /// Where the mapped street furniture stands near this course (as `build` puts it, without building it): worked
        /// out once per world.
        static func placed(_ w: WorldModel, _ site: Site, _ city: CityWorld) -> [Footprint] {
            if let hit = placedCache.withLock({ $0 }), hit.key == w.key { return hit.list }
            working.lock()
            defer { working.unlock() }
            if let hit = placedCache.withLock({ $0 }), hit.key == w.key { return hit.list }
            let list = run(w, site, city, record: true, meshes: false)?.store.footprints ?? []
            placedCache.withLock { $0 = (w.key, list) }
            return list
        }

        /// What's taken on a real city's pavements near the course: the mapped street furniture and the trees by the
        /// road (where `CityBuild.trees` stands them). What's placed along the road afterwards (parked buses and cabs,
        /// phone boxes, lamps, the locals) keeps out of it. Worked out once per world, without building any meshes.
        static func occupancy(_ w: WorldModel, _ site: Site, _ city: CityWorld) -> Occupancy {
            if let hit = occupancyCache.withLock({ $0 }), hit.key == w.key { return hit.occupancy }
            working.lock()
            defer { working.unlock() }
            if let hit = occupancyCache.withLock({ $0 }), hit.key == w.key { return hit.occupancy }
            var list = placed(w, site, city)
            CityBuild.trees(w, site, city, positionsOnly: true, note: { list.append($0) }) { _, _, _ in }
            let occupancy = Occupancy(list)
            occupancyCache.withLock { $0 = (w.key, occupancy) }
            return occupancy
        }

        private static func run(_ w: WorldModel, _ site: Site, _ city: CityWorld, record: Bool, meshes: Bool = true) -> Builder? {
            // `-bikar-no-street-detail` leaves it all out, for measuring what it costs.
            guard let whole = city.detail, !ProcessInfo.processInfo.arguments.contains("-bikar-no-street-detail") else { return nil }
            // Only what's within sight of this course's road (the data covers every course in the city).
            var detail = whole
            func near(_ p: SIMD2<Float>) -> Bool { w.index.nearest(p, within: 110) != nil }
            detail.signals.removeAll { !near($0.at) }
            detail.crossings.removeAll { !near($0.at) }
            for list in [\CityDetail.World.stops, \.postboxes, \.benches, \.bollards, \.bikeParking, \.bins, \.cabinets, \.lamps, \.flagpoles,
                         \.clocks, \.phones, \.fountains, \.hire, \.statues, \.bandstands, \.kiosks] {
                detail[keyPath: list].removeAll { !near($0.at) }
            }
            detail.pitches.removeAll { !near($0.centre) }
            detail.playgrounds.removeAll { ring in !ring.contains(where: near) }
            let b = Builder(w: w, site: site, city: city)
            if record { b.store.footprints = [] }
            b.store.meshes = meshes
            b.signals(detail.signals)
            b.crossings(detail.crossings)
            b.busStops(detail.stops)
            b.furniture(detail)
            b.statues(detail.statues)
            b.barriers(detail.barriers)
            b.pitches(detail.pitches)
            b.parks(detail)
            if meshes { b.shops(near) }
            return b
        }

        private static func finish(_ b: Builder, _ add: (Kit, Kit, SIMD2<Float>) -> Void) -> Signs? {
            // The fascias' names into pages, cell by cell so a cell's names sit together.
            var signs = Signs()
            signs.glow = b.look.n("fascia.glow", signs.glow)
            var slots: [Tile: Int] = [:]
            for (key, quads) in b.store.fronts.sorted(by: { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }) {
                var meshes: [Int: MeshData] = [:]
                for q in quads {
                    if signs.pages.isEmpty || (slots[q.tile] == nil && signs.pages[signs.pages.count - 1].count >= pageSize) {
                        signs.pages.append([])
                        slots.removeAll()
                    }
                    let page = signs.pages.count - 1
                    let slot: Int
                    if let s = slots[q.tile] {
                        slot = s
                    } else {
                        slot = signs.pages[page].count
                        signs.pages[page].append(q.tile)
                        slots[q.tile] = slot
                    }
                    let u0 = (Float(slot % columns * tileW) + 1) / Float(tileW * columns), u1 = (Float((slot % columns + 1) * tileW) - 1) / Float(tileW * columns)
                    let v0 = (Float(slot / columns * tileH) + 0.5) / Float(tileH * rows), v1 = (Float((slot / columns + 1) * tileH) - 0.5) / Float(tileH * rows)
                    meshes[page, default: MeshData()].panel(q.a, q.b, q.c, q.d, .one, uv: (SIMD2(u0, v1), SIMD2(u1, v1), SIMD2(u0, v0), SIMD2(u1, v0)))
                }
                let centre = SIMD2(Float(key.x) + 0.5, Float(key.y) + 0.5) * Built.fineSize
                for (page, mesh) in meshes.sorted(by: { $0.key < $1.key }) {
                    if let geo = mesh.makeGeometry() { signs.meshes.append((centre, page, geo)) }
                }
            }
            var most = 0, total = 0
            for (key, kit) in b.store.cells {
                let tris = (kit.props.indices.count + kit.animated.indices.count + kit.glow.indices.count + kit.halos.indices.count) / 3
                    + (b.store.fronts[key]?.count ?? 0) * 2
                most = max(most, tris)
                total += tris
                add(kit, Kit(), SIMD2(Float(key.x) + 0.5, Float(key.y) + 0.5) * Built.fineSize)
            }
            if LaunchFlags.perf {
                let list = b.store.counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                print("[detail] \(list)")
                print("[detail] \(total) triangles in \(b.store.cells.count) cells, the busiest \(most); \(signs.pages.count) pages of names (\(signs.pages.reduce(0) { $0 + $1.count }))")
            }
            return signs
        }

        /// The front of one fascia: bottom left, bottom right, top left, top right as you face it.
        struct Front {
            var a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>, d: SIMD3<Float>
            var tile: Tile
            /// Whose it is, for a shop's: where the map has it.
            var shop: SIMD2<Float>? = nil
        }

        /// The names over the shops near this course, as `build` hangs them.
        static func names(_ w: WorldModel, _ site: Site, _ city: CityWorld) -> [Front] {
            run(w, site, city, record: false)?.store.fronts.values.flatMap { $0 } ?? []
        }

        /// Somewhere a thing can stand: on the pavement or the grass, off every carriageway, outside every building.
        struct Stand {
            var p: SIMD2<Float>
            var y: Float
            /// Along the nearest road, and straight away from it.
            var along: SIMD2<Float>
            var out: SIMD2<Float>
            /// To the ridden road's centreline (99 when it's out of reach).
            var roadDist: Float
            var at: SIMD3<Float> { SIMD3(p.x, y, p.y) }
            func point(_ a: Float, _ o: Float, _ up: Float = 0) -> SIMD3<Float> {
                let q = p + along * a + out * o
                return SIMD3(q.x, y + up, q.y)
            }
        }

        struct Builder {
            let w: WorldModel
            let site: Site
            let city: CityWorld
            let hw = RouteMap.halfWidth
            /// What's been built so far (a class, so the pieces can add to it while they ask the builder questions).
            final class Store {
                var cells: [SIMD2<Int32>: Kit] = [:]
                var fronts: [SIMD2<Int32>: [Front]] = [:]
                var counts: [String: Int] = [:]
                /// Where something already stands, on a 1.2 m grid, so two things don't share a spot.
                var taken: Set<SIMD2<Int32>> = []
                var signalSpots: [SIMD2<Float>] = []
                /// What stands where, for the clash check: nil unless a test asked (`footprints`).
                var footprints: [Footprint]?
                /// False to work out only where things go (`placed`).
                var meshes = true
            }
            let store = Store()
            let wallRings: [GroundPolygon]
            /// Where the race's furniture stands: the street's furniture keeps out of its band.
            let zones: RaceZones
            /// The map's building kit: the furniture's colours, the fascias' palettes, the parts.
            var look: CityLook { site.look }

            init(w: WorldModel, site: Site, city: CityWorld) {
                self.w = w
                self.site = site
                self.city = city
                wallRings = city.walls.map { GroundPolygon($0) }
                zones = RaceZones.of(w)
            }

            func note(_ f: @autoclosure () -> Footprint) {
                if store.footprints != nil { store.footprints!.append(f()) }
            }

            /// A box as `obox` stands one: its width (size.x) along a ground direction.
            func nbox(_ kind: String, _ base: SIMD3<Float>, along: SIMD2<Float>, _ size: SIMD3<Float>) -> Footprint {
                .box(.detail, kind, base, size, yaw: atan2(-along.y, along.x))
            }

            static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> {
                SIMD2(Int32((p.x / Built.fineSize).rounded(.down)), Int32((p.y / Built.fineSize).rounded(.down)))
            }

            func kit(_ p: SIMD2<Float>, _ body: (inout Kit) -> Void) {
                guard store.meshes else { return }
                let k = Self.key(p)
                var kit = store.cells.removeValue(forKey: k) ?? Kit()
                body(&kit)
                store.cells[k] = kit
            }

            func count(_ what: String) { store.counts[what, default: 0] += 1 }

            // MARK: Where things can go

            func ground(_ p: SIMD2<Float>) -> Float { w.ground(p.x, p.y).h }

            func reserved(_ p: SIMD2<Float>, margin: Float = 1.5) -> Bool {
                if city.inRiver(p) || city.inLandmark(p, margin: margin) { return true }
                return site.placed.contains { pl in pl.rects.contains { $0.contains(p, margin: margin) } }
            }

            /// The way straight away from the nearest street's centreline, or nil on the line itself or far from any.
            func streetAway(_ p: SIMD2<Float>) -> SIMD2<Float>? {
                func d(_ q: SIMD2<Float>) -> Float { city.streets.nearest(q, within: 40)?.dist ?? 40 }
                let e: Float = 0.7
                let g = SIMD2(d(p + SIMD2(e, 0)) - d(p - SIMD2(e, 0)), d(p + SIMD2(0, e)) - d(p - SIMD2(0, e)))
                let l = simd_length(g)
                return l > e * 0.8 ? g / l : nil
            }

            /// Distance to the ridden road's centreline (99 beyond `within`).
            func ridden(_ p: SIMD2<Float>, within: Float = 20) -> Float { w.index.nearest(p, within: within)?.dist ?? 99 }

            /// A place for something mapped at `p0` that keeps `off` metres from a kerb: moved out of the ridden road
            /// onto its own side's pavement if the map has it in the carriageway; nil in a side street's mouth, a
            /// building, the river or a hand-built landmark.
            func stand(_ p0: SIMD2<Float>, off: Float = 0.9) -> Stand? {
                var p = p0
                if reserved(p) { return nil }
                var along = SIMD2<Float>(1, 0), out = SIMD2<Float>(0, 1)
                var roadDist: Float = 99
                var roadHeight: Float?
                if let hit = w.index.nearest(p, within: 45) {
                    let right = SIMD2(-hit.direction.y, hit.direction.x)
                    let sign: Float = hit.side < 0 ? -1 : 1
                    if hit.dist < hw + off {
                        p += right * sign * (hw + off - hit.dist)
                        // A bend or a junction can leave it on the tarmac still.
                        if ridden(p, within: hw + off + 1) < hw + 0.6 { return nil }
                    }
                    along = hit.direction
                    out = right * sign
                    roadDist = max(hit.dist, hw + off)
                    roadHeight = hit.height
                }
                if let st = city.streets.nearest(p, within: 30) {
                    let away = streetAway(p)
                    // The ridden road is one of the streets too: a street that runs along it here is the same road.
                    let sameRoad = roadDist < hw + 9 && (away.map { abs(simd_dot($0, out)) > 0.8 } ?? true)
                    if !sameRoad {
                        if st.dist < st.halfWidth + 0.4 {
                            // In another street's carriageway: onto its pavement, if there's a way out of it.
                            guard let away, roadDist > hw + 9 else { return nil }
                            p += away * (st.halfWidth + 0.5 - st.dist)
                        }
                        if roadDist > 14, let away {
                            out = away
                            along = SIMD2(-away.y, away.x)
                        }
                    }
                }
                if city.buildingsIndex.contains(p) || reserved(p) { return nil }
                // Race furniture wins (RaceZones): nothing of the street's in its band.
                if roadDist < zones.maxReach + 2, zones.blocks(w, p, radius: 1.2) { return nil }
                var y = ground(p)
                if let roadHeight, roadDist < hw + 4 { y = max(y, roadHeight - 0.1) }
                return Stand(p: p, y: y - 0.04, along: along, out: out, roadDist: roadDist)
            }

            /// Takes the spot, or the next one along if something's there already; nil if that's taken too.
            func claim(_ s: Stand) -> Stand? {
                func cell(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 1.2).rounded(.down)), Int32((p.y / 1.2).rounded(.down))) }
                if store.taken.insert(cell(s.p)).inserted { return s }
                var t = s
                t.p += s.along * 1.3
                if city.buildingsIndex.contains(t.p) || ridden(t.p) < hw + 0.6 { return nil }
                return store.taken.insert(cell(t.p)).inserted ? t : nil
            }

            // MARK: Signals and crossings

            /// A traffic signal (the kit's `traffic-signal`, or `traffic-signal-red` at red), its lamps to `face`.
            static func signalPole(_ k: inout Kit, _ p: SIMD3<Float>, face: SIMD2<Float>, green: Bool, look: CityLook) {
                look.put(green ? "traffic-signal" : "traffic-signal-red", &k, .place(p, yaw: yawFacing(face)))
            }

            /// The road a signal or crossing is on: the ridden one if it's within a few metres, else its own street.
            func frame(_ a: CityDetail.World.Aligned) -> (c: SIMD2<Float>, along: SIMD2<Float>, half: Float, ridden: Bool) {
                if let hit = w.index.nearest(a.at, within: hw + 2) {
                    let right = SIMD2(-hit.direction.y, hit.direction.x)
                    return (a.at - right * hit.side, hit.direction, hw, true)
                }
                return (a.at, a.along, min(max(a.halfWidth, 2.5), 6), false)
            }

            /// A pole either side of the road at `c`, each facing the traffic that comes up on its own (left) side.
            func poles(_ c: SIMD2<Float>, along: SIMD2<Float>, half: Float, ridden onRidden: Bool, green: Bool) -> Int {
                let right = SIMD2(-along.y, along.x)
                var n = 0
                for side: Float in [-1, 1] {
                    let p = c + right * side * (half + 0.9)
                    if reserved(p) || city.buildingsIndex.contains(p) || ridden(p) < hw + 0.7 { continue }
                    // Race furniture wins (RaceZones): no signal in its band.
                    if zones.blocks(w, p, radius: 0.4) { continue }
                    var y = ground(p)
                    if onRidden, let hit = w.index.nearest(p, within: hw + 3) { y = max(y, hit.height - 0.1) }
                    kit(p) { Self.signalPole(&$0, SIMD3(p.x, y, p.y), face: along * side, green: green, look: look) }
                    note(.round(.detail, "signal", SIMD3(p.x, y - 0.2, p.y), radius: 0.12, height: 3.6))
                    note(.box(.detail, "signal", SIMD3(p.x, y, p.y) + SIMD3(along.x, 0, along.y) * side * 0.2 + SIMD3(0, 1.85, 0), SIMD3(0.36, 1.5, 0.36), yaw: 0))
                    n += 1
                }
                return n
            }

            func signals(_ list: [CityDetail.World.Aligned]) {
                for s in list {
                    // The map has a node for every stop line: one pair of poles for each few metres of junction.
                    if store.signalSpots.contains(where: { simd_distance_squared($0, s.at) < 49 }) { continue }
                    let f = frame(s)
                    // On the road you ride the lights are with you.
                    let green = f.ridden || hash(s.at) % 2 == 0
                    if poles(f.c, along: f.along, half: f.half, ridden: f.ridden, green: green) > 0 {
                        store.signalSpots.append(s.at)
                        count("signals")
                    }
                }
            }

            /// A zebra crossing's Belisha beacon (the kit's `belisha-beacon`).
            static func beacon(_ k: inout Kit, _ p: SIMD3<Float>, look: CityLook) {
                look.put("belisha-beacon", &k, .place(p))
            }

            func crossings(_ list: [CityDetail.World.Aligned]) {
                var done: [SIMD2<Float>] = []
                let white = look.c("detail.crossing")
                for x in list {
                    let f = frame(x)
                    if done.contains(where: { simd_distance_squared($0, f.c) < 100 }) || reserved(f.c, margin: 0) { continue }
                    // On a side street, only clear of where it meets the ridden road.
                    if !f.ridden, ridden(f.c) < hw + 4 { continue }
                    let right = SIMD2(-f.along.y, f.along.x)
                    // The paint lies on the surface that's there: the ridden road's own height, or the street's on the ground.
                    func surface(_ q: SIMD2<Float>) -> SIMD3<Float> {
                        if f.ridden { return SIMD3(q.x, (w.index.nearest(q, within: hw + 3)?.height ?? ground(q)) + 0.05, q.y) }
                        return SIMD3(q.x, ground(q) + 0.11, q.y)
                    }
                    // On the road you ride the bars are road paint (`Kit.paint`): drawn over the road without hiding
                    // the bottom of a wheel rolling across them, as props 5 cm up would.
                    func stripe(_ k: inout Kit, a0: Float, a1: Float, o0: Float, o1: Float) {
                        let q = [surface(f.c + f.along * a0 + right * o0), surface(f.c + f.along * a0 + right * o1),
                                 surface(f.c + f.along * a1 + right * o0), surface(f.c + f.along * a1 + right * o1)]
                        if f.ridden { k.paint.panel(q[0], q[1], q[2], q[3], white) } else { k.props.panel(q[0], q[1], q[2], q[3], white) }
                    }
                    let half = f.half
                    switch x.kind {
                    case 0:
                        kit(f.c) { k in
                            var o = -half + 0.4
                            while o + 0.6 <= half - 0.3 {
                                stripe(&k, a0: -1.5, a1: 1.5, o0: o, o1: o + 0.6)
                                o += 1.25
                            }
                        }
                        for side: Float in [-1, 1] {
                            let p = f.c + right * side * (half + 0.8) - f.along * side * 1.8
                            if reserved(p) || city.buildingsIndex.contains(p) || ridden(p) < hw + 0.7 || zones.blocks(w, p, radius: 0.3) { continue }
                            let y = f.ridden ? max(ground(p), surface(p).y - 0.15) : ground(p)
                            kit(p) { Self.beacon(&$0, SIMD3(p.x, y, p.y), look: look) }
                            note(.round(.detail, "beacon", SIMD3(p.x, y - 0.1, p.y), radius: 0.1, height: 2.6))
                        }
                        count("zebra crossings")
                    default:
                        // The two lines of studs, and (where it's signalled and no junction's lights are beside it) its own lights.
                        kit(f.c) { k in
                            for a: Float in [-1.6, 1.6] {
                                var o = -half + 0.3
                                while o + 0.5 <= half - 0.2 {
                                    stripe(&k, a0: a - 0.06, a1: a + 0.06, o0: o, o1: o + 0.5)
                                    o += 0.9
                                }
                            }
                        }
                        if x.kind == 1, !store.signalSpots.contains(where: { simd_distance_squared($0, x.at) < 196 }) {
                            if poles(f.c - f.along * 2.4, along: f.along, half: half, ridden: f.ridden, green: f.ridden || hash(x.at) % 2 == 0) > 0 {
                                store.signalSpots.append(x.at)
                            }
                        }
                        count(x.kind == 1 ? "signal crossings" : "marked crossings")
                    }
                    done.append(f.c)
                }
            }

            // MARK: Bus stops

            func busStops(_ list: [CityDetail.World.Spot]) {
                let grey = look.c("detail.stop.post"), dark = look.c("detail.stop.frame"), red = look.c("detail.stop.sign"), white = look.c("detail.stop.plate"), glass = look.c("detail.stop.glass"), bench = look.c("detail.stop.bench")
                for stop in list {
                    guard let s0 = stand(stop.at, off: 1.1), let s = claim(s0), s.roadDist < 30 else { continue }
                    note(.round(.detail, "busStop", s.point(0, 0, -0.2), radius: 0.3, height: 3.2))
                    kit(s.p) { k in
                        // The flag: a red badge and the routes' plate on a post, square to the road so you see it coming.
                        k.props.beam(s.point(0, 0, -0.2), s.point(0, 0, 2.95), width: 0.09, grey)
                        Self.obox(&k.props, s.point(0, 0.3, 2.42), along: s.out, SIMD3(0.52, 0.5, 0.05), white)
                        Self.obox(&k.props, s.point(0, 0.3, 2.5), along: s.out, SIMD3(0.36, 0.34, 0.08), red)
                        Self.obox(&k.props, s.point(0, 0.3, 2.02), along: s.out, SIMD3(0.52, 0.34, 0.05), white)
                    }
                    // The shelter, a few metres on, where the pavement has room for it.
                    let c = s.p + s.along * 3.2 + s.out * 0.8
                    if stop.a > 0, !city.buildingsIndex.contains(c), !city.buildingsIndex.contains(c + s.out * 0.9), ridden(c) > hw + 1.2,
                       !city.buildingsIndex.contains(c + s.along * 1.8), !city.buildingsIndex.contains(c - s.along * 1.8),
                       !zones.blocks(w, c, radius: 2.0) {
                        var sh = s
                        sh.p = c
                        note(nbox("shelter", sh.point(0, 0.6, -0.1), along: sh.along, SIMD3(3.8, 2.6, 1.6)))
                        let posters = look.palette("detail.stop.posters")
                        let poster = posters.isEmpty ? look.c("detail.stop.frame") : look.colour(posters[Int(hash(c) % UInt32(posters.count))][0])
                        kit(c) { k in
                            // The back is clear glass, so it's what holds it that's drawn: its posts, the bars that divide it into
                            // three, its rails, and the pale band across it at eye height. The street shows through.
                            for (a, thick) in [(-1.7, 0.08), (-0.57, 0.04), (0.57, 0.04), (1.7, 0.08)] as [(Float, Float)] {
                                k.props.beam(sh.point(a, 0.62, -0.1), sh.point(a, 0.62, 2.45), width: thick, dark)
                            }
                            for (y, high, colour) in [(0.27, 0.05, dark), (1.36, 0.1, glass), (2.28, 0.05, dark)] as [(Float, Float, SIMD3<Float>)] {
                                Self.obox(&k.props, sh.point(0, 0.62, y), along: sh.along, SIMD3(3.4, high, 0.02), colour)
                            }
                            Self.obox(&k.props, sh.point(0, 0.05, 2.45), along: sh.along, SIMD3(3.7, 0.07, 1.4), dark)
                            Self.obox(&k.props, sh.point(1.75, 0, 0.3), along: sh.out, SIMD3(1.2, 1.9, 0.08), dark)
                            // The poster in the end panel, both faces.
                            for a: Float in [1.7, 1.8] {
                                k.props.panel(sh.point(a, -0.5, 0.45), sh.point(a, 0.5, 0.45), sh.point(a, -0.5, 2.05), sh.point(a, 0.5, 2.05), poster)
                            }
                            Self.obox(&k.props, sh.point(-0.2, 0.38, 0.45), along: sh.along, SIMD3(2.2, 0.06, 0.28), bench)
                        }
                        count("bus shelters")
                    }
                    count("bus stops")
                }
            }

            // MARK: Furniture

            func furniture(_ d: CityDetail.World) {
                let black = look.c("detail.black"), iron = look.c("detail.iron"), red = look.c("detail.postbox"), stone = look.c("detail.stone")
                for spot in d.postboxes {
                    guard let s0 = stand(spot.at, off: 1.2), let s = claim(s0) else { continue }
                    note(.round(.detail, "postbox", s.at, radius: 0.27, height: 1.5))
                    kit(s.p) { k in
                        k.props.prism(s.at, r0: 0.25, r1: 0.25, height: 0.12, sides: 8, black, cap: false)
                        k.props.prism(s.at + SIMD3(0, 0.12, 0), r0: 0.23, r1: 0.23, height: 1.2, sides: 8, red, cap: false)
                        k.props.prism(s.at + SIMD3(0, 1.32, 0), r0: 0.27, r1: 0.12, height: 0.16, sides: 8, red)
                        // The slot, towards the road.
                        k.props.panel(s.point(-0.11, -0.235, 1.02), s.point(0.11, -0.235, 1.02), s.point(-0.11, -0.235, 1.08), s.point(0.11, -0.235, 1.08), black)
                    }
                    count("post boxes")
                }
                let wood = look.c("detail.bench")
                for spot in d.benches {
                    guard let s0 = stand(spot.at, off: 1.5), let s = claim(s0) else { continue }
                    note(nbox("bench", s.point(0, 0.2, 0), along: s.along, SIMD3(1.7, 0.9, 0.6)))
                    kit(s.p) { k in
                        Self.obox(&k.props, s.point(0, 0, 0.4), along: s.along, SIMD3(1.7, 0.07, 0.46), wood)
                        Self.obox(&k.props, s.point(0, 0.24, 0.45), along: s.along, SIMD3(1.7, 0.42, 0.06), wood * 0.9)
                        for a: Float in [-0.72, 0.72] { Self.obox(&k.props, s.point(a, 0.02, -0.05), along: s.along, SIMD3(0.07, 0.45, 0.44), iron) }
                    }
                    count("benches")
                }
                for spot in d.bollards {
                    guard let s0 = stand(spot.at, off: 0.7), let s = claim(s0) else { continue }
                    note(.round(.detail, "bollard", s.at, radius: 0.1, height: 1.0))
                    kit(s.p) { k in
                        k.props.prism(s.at - SIMD3(0, 0.05, 0), r0: 0.1, r1: 0.075, height: 0.95, sides: 5, iron, cap: false)
                        k.props.prism(s.at + SIMD3(0, 0.9, 0), r0: 0.095, r1: 0.03, height: 0.12, sides: 5, iron)
                    }
                    count("bollards")
                }
                let steel = look.c("detail.stand")
                for spot in d.bikeParking {
                    guard let s0 = stand(spot.at, off: 1.3), let s = claim(s0) else { continue }
                    let n = min(max(Int(spot.a / 2), 1), 5)
                    note(nbox("cycleStands", s.at, along: s.along, SIMD3(Float(n - 1) * 0.9 + 0.1, 0.85, 0.8)))
                    kit(s.p) { k in
                        for i in 0..<n {
                            let a = (Float(i) - Float(n - 1) / 2) * 0.9
                            if city.buildingsIndex.contains(s.p + s.along * a) { continue }
                            k.props.beam(s.point(a, -0.35, -0.05), s.point(a, -0.35, 0.8), width: 0.05, steel)
                            k.props.beam(s.point(a, 0.35, -0.05), s.point(a, 0.35, 0.8), width: 0.05, steel)
                            k.props.beam(s.point(a, -0.37, 0.8), s.point(a, 0.37, 0.8), width: 0.05, steel)
                        }
                    }
                    count("cycle stands")
                }
                for spot in d.bins {
                    guard let s0 = stand(spot.at, off: 1.0), let s = claim(s0) else { continue }
                    note(nbox("bin", s.at, along: s.along, SIMD3(0.48, 1.0, 0.48)))
                    kit(s.p) { k in
                        Self.obox(&k.props, s.at, along: s.along, SIMD3(0.46, 0.95, 0.46), black, top: look.c("detail.bin.top"))
                        Self.obox(&k.props, s.point(0, 0, 0.68), along: s.along, SIMD3(0.48, 0.07, 0.48), look.c("detail.bin.band"))
                    }
                    count("litter bins")
                }
                for spot in d.cabinets {
                    guard let s0 = stand(spot.at, off: 1.6), let s = claim(s0) else { continue }
                    note(nbox("cabinet", s.at, along: s.along, SIMD3(1.1, 1.25, 0.36)))
                    kit(s.p) { Self.obox(&$0.props, s.at, along: s.along, SIMD3(1.1, 1.25, 0.36), look.c("detail.cabinet"), top: look.c("detail.cabinet.top")) }
                    count("street cabinets")
                }
                // Mapped lamps away from the ridden road's own (which stand every thirty metres along it): the parks'
                // and squares' lanterns on their iron posts.
                for spot in d.lamps {
                    guard ridden(spot.at, within: hw + 6) > hw + 5, let s0 = stand(spot.at, off: 0.9), let s = claim(s0) else { continue }
                    let warm = look.c("detail.lamp")
                    note(.round(.detail, "lamp", s.at - SIMD3(0, 0.1, 0), radius: 0.12, height: 4.2))
                    kit(s.p) { k in
                        k.props.prism(s.at - SIMD3(0, 0.1, 0), r0: 0.1, r1: 0.05, height: 3.7, sides: 5, iron, cap: false)
                        k.props.prism(s.at + SIMD3(0, 3.6, 0), r0: 0.12, r1: 0.2, height: 0.36, sides: 4, warm * 1.1, cap: false)
                        k.props.prism(s.at + SIMD3(0, 3.96, 0), r0: 0.25, r1: 0.02, height: 0.2, sides: 4, iron, cap: false)
                        k.halo(s.at + SIMD3(0, 3.78, 0), warm * 0.5, size: 0.5)
                    }
                    count("lamps")
                }
                for spot in d.flagpoles {
                    guard let s0 = stand(spot.at, off: 1.2), let s = claim(s0) else { continue }
                    let h = hash(s.p)
                    note(.round(.detail, "flag", s.at - SIMD3(0, 0.2, 0), radius: 0.1, height: 9.4))
                    kit(s.p) { k in
                        k.props.prism(s.at - SIMD3(0, 0.2, 0), r0: 0.08, r1: 0.045, height: 9.2, sides: 5, look.c("detail.flagpole"), cap: false)
                        k.props.box(s.at + SIMD3(0, 9.0, 0), SIMD3(0.16, 0.16, 0.16), look.c("detail.flagpole.finial"))
                        look.put("flag-small", &k, .place(s.at + SIMD3(0, 8.9, 0)), phase: Float(h % 97) / 97)
                    }
                    count("flagpoles")
                }
                for spot in d.clocks {
                    guard let s0 = stand(spot.at, off: 1.2), let s = claim(s0) else { continue }
                    note(.round(.detail, "clock", s.point(0, 0, -0.1), radius: 0.12, height: 3.4))
                    note(nbox("clock", s.point(0, 0, 3.3), along: s.out, SIMD3(0.74, 0.74, 0.3)))
                    kit(s.p) { k in
                        k.props.beam(s.point(0, 0, -0.1), s.point(0, 0, 3.3), width: 0.12, iron)
                        Self.obox(&k.props, s.point(0, 0, 3.3), along: s.out, SIMD3(0.74, 0.74, 0.3), iron)
                        for a: Float in [-0.16, 0.16] {
                            k.props.panel(s.point(a, -0.3, 3.37), s.point(a, 0.3, 3.37), s.point(a, -0.3, 3.97), s.point(a, 0.3, 3.97), look.c("detail.clock.face"))
                        }
                    }
                    count("clocks")
                }
                for spot in d.phones {
                    guard let s0 = stand(spot.at, off: 1.6), let s = claim(s0) else { continue }
                    note(spot.a > 0 ? nbox("phoneBox", s.at, along: s.along, SIMD3(0.95, 2.8, 0.95)) : nbox("phoneKiosk", s.at, along: s.along, SIMD3(0.95, 2.4, 0.26)))
                    kit(s.p) { k in
                        if spot.a > 0 {
                            look.put("phone-box", &k, .place(s.at + SIMD3(0, 0.04, 0), yaw: yawFacing(s.along)))
                        } else {
                            // A modern kiosk: a dark slab with its screen towards the pavement.
                            Self.obox(&k.props, s.at, along: s.along, SIMD3(0.95, 2.4, 0.26), look.c("detail.kiosk"))
                            k.props.panel(s.point(-0.36, 0.14, 0.9), s.point(0.36, 0.14, 0.9), s.point(-0.36, 0.14, 2.1), s.point(0.36, 0.14, 2.1), look.c("detail.kiosk.screen"))
                        }
                    }
                    count(spot.a > 0 ? "red phone boxes" : "phone kiosks")
                }
                for spot in d.fountains {
                    guard let s0 = stand(spot.at, off: spot.a > 0 ? 2.4 : 1.2), let s = claim(s0) else { continue }
                    let water = look.c("detail.fountain.water")
                    note(spot.a > 0 ? .round(.detail, "fountain", s.at - SIMD3(0, 0.1, 0), radius: 1.75, height: 2.4)
                                    : nbox("fountain", s.at, along: s.along, SIMD3(0.36, 0.95, 0.36)))
                    kit(s.p) { k in
                        if spot.a > 0 {
                            k.props.prism(s.at - SIMD3(0, 0.1, 0), r0: 1.7, r1: 1.75, height: 0.6, sides: 10, stone, top: water)
                            k.props.prism(s.at + SIMD3(0, 0.45, 0), r0: 0.28, r1: 0.2, height: 1.1, sides: 6, stone, cap: false)
                            k.props.prism(s.at + SIMD3(0, 1.55, 0), r0: 0.2, r1: 0.75, height: 0.22, sides: 8, stone, top: water)
                            k.props.prism(s.at + SIMD3(0, 1.77, 0), r0: 0.12, r1: 0.04, height: 0.5, sides: 5, stone)
                        } else {
                            Self.obox(&k.props, s.at, along: s.along, SIMD3(0.36, 0.95, 0.36), look.c("detail.tap"), top: look.c("detail.tap.top"))
                        }
                    }
                    count(spot.a > 0 ? "fountains" : "drinking fountains")
                }
                // Cycle-hire stations: the terminal with the station's name on a plate, and the row of docks with
                // their red bikes.
                for spot in d.hire {
                    guard let s0 = stand(spot.at, off: 1.4), let s = claim(s0) else { continue }
                    let n = min(max(Int(spot.a), 4), 10)
                    // The whole row of docks off a landmark's ground, not just its middle.
                    if reserved(s.p + s.along * (-Float(n) * 0.375 - 0.9)) || reserved(s.p + s.along * (Float(n) * 0.375 + 0.2)) { continue }
                    let h = hash(s.p)
                    let navy = look.c("detail.hire.terminal"), dock = look.c("detail.hire.dock"), tyre = look.c("detail.hire.tyre")
                    let first = -Float(n) * 0.75 / 2
                    note(nbox("hire", s.point(first + (Float(n - 1) * 0.75 - 0.7) / 2, 0, 0), along: s.along, SIMD3(Float(n - 1) * 0.75 + 1.2, 1.95, 0.7)))
                    kit(s.p) { k in
                        Self.obox(&k.props, s.point(first - 0.7, 0, 0), along: s.along, SIMD3(0.42, 1.95, 0.24), navy)
                        for i in 0..<n {
                            let a = first + Float(i) * 0.75
                            if city.buildingsIndex.contains(s.p + s.along * a + s.out * 0.9) { continue }
                            Self.obox(&k.props, s.point(a, 0, 0), along: s.along, SIMD3(0.18, 0.72, 0.3), dock)
                            guard (h >> UInt32(i)) & 3 != 0 else { continue }
                            k.props.beam(s.point(a, 0.3, 0.62), s.point(a, 1.3, 0.56), width: 0.07, red)
                            for o: Float in [0.5, 1.4] {
                                let c = k.props.vertex(s.point(a, o, 0.33), tyre)
                                var ring: [UInt32] = []
                                for j in 0...6 {
                                    let t = Float(j) / 6 * 2 * .pi
                                    ring.append(k.props.vertex(s.point(a, o + cos(t) * 0.33, 0.33 + sin(t) * 0.33), tyre))
                                }
                                for j in 0..<6 { k.props.tri(c, ring[j], ring[j + 1]) }
                            }
                        }
                    }
                    if let name = spot.name {
                        // The name plate over the terminal, read from the road.
                        let y: Float = 2.0, a0 = first - 1.5, a1 = first + 0.1
                        let tile = Landmarks.StreetDetail.tile(name, kind: 9, hash: h, look: look)
                        kit(s.p) { Self.obox(&$0.props, s.point((a0 + a1) / 2, 0, y - 0.02), along: s.along, SIMD3(a1 - a0 + 0.04, 0.24, 0.05), navy) }
                        // From the road you look along `out`, and your right is `out` turned a quarter.
                        let leftIsA0 = simd_dot(SIMD2(-s.out.y, s.out.x), s.along) > 0
                        let (x0, x1) = leftIsA0 ? (a0, a1) : (a1, a0)
                        store.fronts[Self.key(s.p), default: []].append(Front(a: s.point(x0, -0.03, y), b: s.point(x1, -0.03, y), c: s.point(x0, -0.03, y + 0.2),
                                                                           d: s.point(x1, -0.03, y + 0.2), tile: tile))
                        store.fronts[Self.key(s.p), default: []].append(Front(a: s.point(x1, 0.03, y), b: s.point(x0, 0.03, y), c: s.point(x1, 0.03, y + 0.2),
                                                                           d: s.point(x0, 0.03, y + 0.2), tile: tile))
                    }
                    count("cycle-hire stations")
                }
            }

            // MARK: Statues and memorials

            /// The city's statues as its kit's parts (`statue`, `memorial`, `bust`, `sculpture`; `<part>.2` another it takes
            /// in turn), each facing the road it stands beside.
            func statues(_ list: [CityDetail.World.Spot]) {
                for spot in list {
                    guard let s0 = stand(spot.at, off: 1.8), let s = claim(s0) else { continue }
                    let h = hash(s.p), kind = [1: "memorial", 2: "bust", 3: "sculpture"][Int(spot.a)] ?? "statue"
                    let other = kind + ".2", part = h % 2 == 1 && look.part(other) != nil ? other : kind
                    guard let b = look.part(part)?.bounds, b.hi.y > 0 else { continue }
                    let wide = max(b.hi.x - b.lo.x, b.hi.z - b.lo.z)
                    note(nbox("statue", s.point(0, 0, -0.1), along: s.along, SIMD3(wide, b.hi.y + 0.1, wide)))
                    kit(s.p) { look.put(part, &$0, .place(s.at, yaw: yawFacing(-s.out))) }
                    count("statues and memorials")
                }
            }

            // MARK: Railings, walls, hedges and fences

            func barriers(_ list: [CityDetail.World.Barrier]) {
                let brick = look.c("detail.wall"), coping = look.c("detail.wall.coping"), retaining = look.c("detail.wall.retaining")
                let brickwork = look.build("detail.wall"), copingwork = look.build("detail.wall.coping"), retainingwork = look.build("detail.wall.retaining")
                let hedge = look.c("detail.hedge"), plinth = look.c("detail.railing.plinth"), iron = look.c("detail.railing"), mesh = look.c("detail.fence")
                var metres: [Float] = [0, 0, 0, 0, 0]
                // The walled grounds' own walls (`CityBuild.walls` builds them): noted, so nothing grows or stands in them.
                if store.footprints != nil {
                    for ring in city.walls where ring.count >= 3 {
                        for p in CityBuild.wallPieces(w, ring) {
                            let mid = (p.a + p.b) / 2
                            guard ridden(mid, within: 110) < 99, !reserved(mid, margin: 0.5), !zones.blocks(w, mid, radius: 0.3) else { continue }
                            note(.run(.detail, "wall", from: p.a, to: p.b, thick: 0.6, y0: p.base, y1: p.top))
                        }
                    }
                }
                for b in list where b.kind >= 0 && b.kind <= 4 {
                    for i in 0..<(b.line.count - 1) {
                        let a = b.line[i], e = b.line[i + 1]
                        let len = simd_distance(a, e)
                        guard len > 0.4 else { continue }
                        let dir = (e - a) / len
                        let pieces = max(1, Int((len / 6).rounded(.up)))
                        let step = len / Float(pieces)
                        for n in 0..<pieces {
                            let p0 = a + dir * (Float(n) * step), p1 = p0 + dir * step
                            let mid = (p0 + p1) / 2
                            // A gap where the ridden road goes through; nothing where a landmark is built by hand (or
                            // where the Palace's garden wall already stands), in the water or through a building.
                            let roadDist = ridden(mid, within: 80)
                            if roadDist > 80 { continue }
                            if roadDist < hw + 0.9 || ridden(p0) < hw + 0.7 || ridden(p1) < hw + 0.7 { continue }
                            // A piece is up to 6 m: none of it on a landmark's ground, its ends as well as its middle.
                            if reserved(mid, margin: 1) || reserved(p0, margin: 0.5) || reserved(p1, margin: 0.5) || city.buildingsIndex.contains(mid) { continue }
                            // Not through the race's boards, barriers and posts (RaceZones), where the real street's
                            // narrower than the road or where a park's hedge runs as far out as a distance post (Regent's
                            // Park's west side), nor through a station's sign post.
                            if roadDist < zones.maxReach + 1.5, zones.blocks(w, mid, radius: step / 2 + 0.5) { continue }
                            if city.stations.contains(where: { simd_distance($0.at, mid) < step / 2 + 0.5 }) { continue }
                            if walledAlready(mid, dir, kind: b.kind) { continue }
                            // A park's railings open where a street goes in (its gates).
                            if b.kind == 3, let st = city.streets.nearest(mid, within: 10), st.dist < st.halfWidth + 0.3 { continue }
                            let g0 = ground(p0), g1 = ground(p1)
                            let base = min(g0, g1) - 0.25, foot = max(g0, g1)
                            // One shade the length of a wall or hedge: its pieces overlap a little where they meet (to
                            // close the corners), and pieces of two shades would flicker there.
                            let shade = 0.92 + Float(hash(b.line[0]) % 16) / 100
                            metres[b.kind] += step
                            note(.run(.detail, ["wall", "fence", "hedge", "railing", "wall"][b.kind], from: p0, to: p1, thick: [0.32, 0.09, 0.9, 0.3, 0.32][b.kind], y0: base, y1: foot + 1.2))
                            kit(mid) { k in
                                switch b.kind {
                                case 0, 4:
                                    let h = b.height > 0 ? min(max(b.height, 0.6), 4) : (b.kind == 4 ? 1.3 : 1.9)
                                    Self.obox(&k.props, SIMD3(mid.x, base, mid.y), along: dir, SIMD3(step + 0.04, foot + h - base, 0.32),
                                              (b.kind == 4 ? retaining : brick) * shade, top: coping, uv: b.kind == 4 ? retainingwork : brickwork)
                                    // Its coping, a little wider than the wall, where you're near enough to see its edge.
                                    if roadDist < 45 {
                                        Self.obox(&k.props, SIMD3(mid.x, foot + h, mid.y), along: dir, SIMD3(step + 0.04, 0.08, 0.42), coping, uv: copingwork)
                                    }
                                case 1:
                                    // A mesh or paling fence, as its posts and rails.
                                    let h = b.height > 0 ? min(max(b.height, 0.8), 4) : 1.8
                                    Self.obox(&k.props, SIMD3(p0.x, base, p0.y), along: dir, SIMD3(0.09, g0 + h - base, 0.09), mesh)
                                    for f: Float in [0.12, 0.55, 1] {
                                        k.props.beam(SIMD3(p0.x, g0 + h * f, p0.y), SIMD3(p1.x, g1 + h * f, p1.y), width: 0.05, mesh)
                                    }
                                case 2:
                                    let h = b.height > 0 ? min(max(b.height, 0.8), 3) : 1.5
                                    Self.obox(&k.props, SIMD3(mid.x, base, mid.y), along: dir, SIMD3(step + 0.1, foot + h - base, 0.9), hedge * shade, top: hedge * (shade + 0.14))
                                default:
                                    // Black iron railings on a low stone plinth.
                                    Self.obox(&k.props, SIMD3(mid.x, base, mid.y), along: dir, SIMD3(step + 0.04, foot + 0.28 - base, 0.3), plinth)
                                    Self.obox(&k.props, SIMD3(p0.x, g0 + 0.2, p0.y), along: dir, SIMD3(0.09, 1.22, 0.09), iron)
                                    k.props.beam(SIMD3(p0.x, g0 + 1.25, p0.y), SIMD3(p1.x, g1 + 1.25, p1.y), width: 0.05, iron)
                                    k.props.beam(SIMD3(p0.x, g0 + 0.42, p0.y), SIMD3(p1.x, g1 + 0.42, p1.y), width: 0.04, iron)
                                    // The bars, close to: every half metre near the road, sparser further off.
                                    let gap: Float = roadDist < 26 ? 0.5 : (roadDist < 45 ? 1.5 : 0)
                                    if gap > 0 {
                                        var t = gap / 2
                                        while t < step {
                                            let q = p0 + dir * t, y = g0 + (g1 - g0) * t / step
                                            k.props.panel(SIMD3(q.x - dir.x * 0.02, y + 0.28, q.y - dir.y * 0.02), SIMD3(q.x + dir.x * 0.02, y + 0.28, q.y + dir.y * 0.02),
                                                          SIMD3(q.x - dir.x * 0.02, y + 1.36, q.y - dir.y * 0.02), SIMD3(q.x + dir.x * 0.02, y + 1.36, q.y + dir.y * 0.02), iron)
                                            t += gap
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                for (i, name) in ["m of wall", "m of fence", "m of hedge", "m of railing", "m of retaining wall"].enumerated() where metres[i] > 0 {
                    store.counts[name] = Int(metres[i])
                }
            }

            // MARK: Pitches

            func pitches(_ list: [CityDetail.World.Pitch]) {
                let white = look.c("detail.pitch.lines")
                for pitch in list {
                    let c = pitch.centre
                    if reserved(c, margin: 2) || city.buildingsIndex.contains(c) || ridden(c, within: 30) < hw + 3 { continue }
                    let u = pitch.along, v = SIMD2(-u.y, u.x)
                    let hl = pitch.halfLength, hwd = pitch.halfWidth
                    // Nothing painted over a road.
                    var clear = true
                    for corner in [c + u * hl + v * hwd, c + u * hl - v * hwd, c - u * hl + v * hwd, c - u * hl - v * hwd] where ridden(corner) < hw + 1 {
                        clear = false
                    }
                    guard clear else { continue }
                    func at(_ a: Float, _ o: Float, _ lift: Float) -> SIMD3<Float> {
                        let q = c + u * a + v * o
                        return SIMD3(q.x, ground(q) + lift, q.y)
                    }
                    /// A painted line from (a0, o0) to (a1, o1), in pieces short enough to lie on the ground.
                    func line(_ k: inout Kit, _ a0: Float, _ o0: Float, _ a1: Float, _ o1: Float, width: Float = 0.1) {
                        let len = simd_length(SIMD2(a1 - a0, o1 - o0))
                        guard len > 0.05 else { return }
                        let d = SIMD2(a1 - a0, o1 - o0) / len, n = SIMD2(-d.y, d.x) * (width / 2)
                        let steps = max(1, Int((len / 14).rounded(.up)))
                        for s in 0..<steps {
                            let t0 = Float(s) / Float(steps), t1 = Float(s + 1) / Float(steps)
                            let p = SIMD2(a0, o0) + d * (len * t0), q = SIMD2(a0, o0) + d * (len * t1)
                            k.props.panel(at(p.x - n.x, p.y - n.y, 0.16), at(p.x + n.x, p.y + n.y, 0.16), at(q.x - n.x, q.y - n.y, 0.16), at(q.x + n.x, q.y + n.y, 0.16), white)
                        }
                    }
                    func rect(_ k: inout Kit, _ a0: Float, _ o0: Float, _ a1: Float, _ o1: Float) {
                        line(&k, a0, o0, a1, o0); line(&k, a1, o0, a1, o1); line(&k, a1, o1, a0, o1); line(&k, a0, o1, a0, o0)
                    }
                    let h = hash(c)
                    var fill: SIMD3<Float>?
                    switch pitch.surface {
                    case 1: fill = look.c("detail.pitch.1")
                    case 2: fill = h % 2 == 0 ? look.c("detail.pitch.2") : look.c("detail.pitch.2b")
                    case 3: fill = look.c("detail.pitch.3")
                    case 4: fill = look.c("detail.pitch.4")
                    case 5: fill = look.c("detail.pitch.5")
                    default: fill = pitch.sport == 7 ? look.c("detail.pitch.grass") : nil
                    }
                    kit(c) { k in
                        if let fill {
                            let na = max(1, Int((2 * hl / 12).rounded(.up))), no = max(1, Int((2 * hwd / 12).rounded(.up)))
                            for i in 0..<na {
                                for j in 0..<no {
                                    let a0 = -hl + 2 * hl * Float(i) / Float(na), a1 = -hl + 2 * hl * Float(i + 1) / Float(na)
                                    let o0 = -hwd + 2 * hwd * Float(j) / Float(no), o1 = -hwd + 2 * hwd * Float(j + 1) / Float(no)
                                    k.props.panel(at(a0, o0, 0.1), at(a1, o0, 0.1), at(a0, o1, 0.1), at(a1, o1, 0.1), fill)
                                }
                            }
                        }
                        switch pitch.sport {
                        case 1:
                            // Tennis: one court along the box, or a row of them side by side across a long one.
                            var courts: [(centre: SIMD2<Float>, turned: Bool)] = []
                            if 2 * hl < 45 {
                                if 2 * hl >= 24.5, 2 * hwd >= 11.5 { courts = [(.zero, false)] }
                            } else if 2 * hwd >= 24.5 {
                                let n = max(1, Int((2 * hl / 17.5).rounded()))
                                for i in 0..<n { courts.append((SIMD2(-hl + 2 * hl * (Float(i) + 0.5) / Float(n), 0), true)) }
                            }
                            for court in courts {
                                // (x along the court, y across it) into the pitch's own (a, o).
                                func m(_ x: Float, _ y: Float) -> (Float, Float) { court.turned ? (court.centre.x + y, court.centre.y + x) : (court.centre.x + x, court.centre.y + y) }
                                func l(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float) {
                                    let p = m(x0, y0), q = m(x1, y1)
                                    line(&k, p.0, p.1, q.0, q.1, width: 0.07)
                                }
                                l(-11.885, -5.485, 11.885, -5.485); l(-11.885, 5.485, 11.885, 5.485)
                                l(-11.885, -5.485, -11.885, 5.485); l(11.885, -5.485, 11.885, 5.485)
                                l(-11.885, -4.115, 11.885, -4.115); l(-11.885, 4.115, 11.885, 4.115)
                                l(-6.4, -4.115, -6.4, 4.115); l(6.4, -4.115, 6.4, 4.115); l(-6.4, 0, 6.4, 0)
                                // The net: its posts, the mesh and the white band along the top.
                                let n0 = m(0, -6.4), n1 = m(0, 6.4)
                                let a = at(n0.0, n0.1, 0), b = at(n1.0, n1.1, 0)
                                k.props.beam(a, a + SIMD3(0, 1.1, 0), width: 0.08, look.c("detail.pitch.fence.post"))
                                k.props.beam(b, b + SIMD3(0, 1.1, 0), width: 0.08, look.c("detail.pitch.fence.post"))
                                k.props.panel(a + SIMD3(0, 0.12, 0), b + SIMD3(0, 0.12, 0), a + SIMD3(0, 0.98, 0), b + SIMD3(0, 0.98, 0), look.c("detail.pitch.fence"))
                                k.props.panel(a + SIMD3(0, 0.98, 0), b + SIMD3(0, 0.98, 0), a + SIMD3(0, 1.07, 0), b + SIMD3(0, 1.07, 0), white)
                            }
                            if courts.isEmpty { rect(&k, -hl, -hwd, hl, hwd) }
                        case 2, 5:
                            rect(&k, -hl, -hwd, hl, hwd)
                            line(&k, 0, -hwd, 0, hwd)
                            let small = hwd < 14
                            if !small {
                                let r: Float = min(9.15, hwd * 0.3)
                                for j in 0..<12 {
                                    let t0 = Float(j) / 12 * 2 * .pi, t1 = Float(j + 1) / 12 * 2 * .pi
                                    line(&k, cos(t0) * r, sin(t0) * r, cos(t1) * r, sin(t1) * r)
                                }
                            }
                            let boxDepth = min(16.5, hl * 0.33), boxHalf = min(20.15, hwd * 0.62)
                            let goalHalf: Float = small ? 1.8 : 3.66, goalHigh: Float = small ? 1.9 : 2.44
                            for e: Float in [-1, 1] {
                                if pitch.sport == 2 {
                                    line(&k, e * hl, -boxHalf, e * (hl - boxDepth), -boxHalf)
                                    line(&k, e * (hl - boxDepth), -boxHalf, e * (hl - boxDepth), boxHalf)
                                    line(&k, e * (hl - boxDepth), boxHalf, e * hl, boxHalf)
                                }
                                let a = at(e * hl, -goalHalf, 0), b = at(e * hl, goalHalf, 0)
                                let tall: Float = pitch.sport == 5 ? 9 : goalHigh, bar: Float = pitch.sport == 5 ? 3 : goalHigh
                                k.props.beam(a - SIMD3(0, 0.1, 0), a + SIMD3(0, tall, 0), width: 0.11, white)
                                k.props.beam(b - SIMD3(0, 0.1, 0), b + SIMD3(0, tall, 0), width: 0.11, white)
                                k.props.beam(a + SIMD3(0, bar, 0), b + SIMD3(0, bar, 0), width: 0.11, white)
                            }
                        case 3:
                            // The square: a mown strip in the middle with the stumps at each end.
                            let strip = look.c("detail.pitch.strip")
                            k.props.panel(at(-10.06, -1.52, 0.1), at(10.06, -1.52, 0.1), at(-10.06, 1.52, 0.1), at(10.06, 1.52, 0.1), strip)
                            for e: Float in [-1, 1] {
                                line(&k, e * 8.84, -1.52, e * 8.84, 1.52, width: 0.06)
                                let s = at(e * 10.06, 0, 0)
                                k.props.box(s, SIMD3(0.22, 0.71, 0.04), yaw: atan2(-v.y, v.x), look.c("detail.pitch.stumps"))
                            }
                        case 4:
                            rect(&k, -hl, -hwd, hl, hwd)
                            line(&k, 0, -hwd, 0, hwd)
                            for e: Float in [-1, 1] {
                                let foot = at(e * (hl + 0.3), 0, 0)
                                k.props.beam(foot - SIMD3(0, 0.1, 0), foot + SIMD3(0, 3.3, 0), width: 0.12, look.c("detail.pitch.goal"))
                                let q = at(e * (hl - 0.5), 0, 0)
                                k.props.beam(foot + SIMD3(0, 3.2, 0), SIMD3(q.x, foot.y + 3.2, q.z), width: 0.09, look.c("detail.pitch.goal"))
                                k.props.box(SIMD3(q.x, foot.y + 2.75, q.z), SIMD3(1.5, 1.0, 0.06), yaw: atan2(-v.y, v.x), white)
                            }
                        default:
                            rect(&k, -hl, -hwd, hl, hwd)
                        }
                    }
                    count(["other pitches", "tennis courts", "football pitches", "cricket squares", "basketball courts", "rugby pitches",
                           "multi-sport pitches", "bowling greens"][min(max(pitch.sport, 0), 7)])
                }
            }

            // MARK: Playgrounds, bandstands, kiosks

            func parks(_ d: CityDetail.World) {
                let steel = look.c("detail.park.steel"), slate = look.c("detail.park.slate"), stone = look.c("detail.park.stone")
                for ring in d.playgrounds {
                    let poly = GroundPolygon(ring)
                    let c = CityBuild.centroid(ring)
                    guard poly.contains(c), !reserved(c), !city.buildingsIndex.contains(c), ridden(c, within: 30) > hw + 3 else { continue }
                    let h = hash(c)
                    let turn = Float(h % 628) / 100
                    let u = SIMD2(cos(turn), sin(turn)), v = SIMD2(-u.y, u.x)
                    let y = ground(c)
                    func ok(_ q: SIMD2<Float>) -> Bool { poly.contains(q) && poly.edgeDistance(q) > 1.5 && !city.buildingsIndex.contains(q) }
                    func at(_ q: SIMD2<Float>, _ up: Float) -> SIMD3<Float> { SIMD3(q.x, ground(q) + up, q.y) }
                    kit(c) { k in
                        // The soft surface.
                        if abs(poly.area) < 4000 { k.props.cap(ring, y: y + 0.08, look.c("detail.park.surface")) }
                        // A swing frame: two A-frames, the bar and two seats.
                        let sw = c + u * 3.2
                        if ok(sw), ok(sw + v * 1.8), ok(sw - v * 1.8) {
                            for e: Float in [-1.6, 1.6] {
                                k.props.beam(at(sw + v * e + u * 0.9, -0.1), at(sw + v * e, 2.3), width: 0.08, steel)
                                k.props.beam(at(sw + v * e - u * 0.9, -0.1), at(sw + v * e, 2.3), width: 0.08, steel)
                            }
                            k.props.beam(at(sw - v * 1.6, 2.3), at(sw + v * 1.6, 2.3), width: 0.08, steel)
                            for e: Float in [-0.6, 0.6] {
                                k.props.beam(at(sw + v * e, 2.3), at(sw + v * e, 0.5), width: 0.03, look.c("detail.swing.chain"))
                                Self.obox(&k.props, at(sw + v * e, 0.45), along: v, SIMD3(0.45, 0.05, 0.18), look.c("detail.swing.seat"))
                            }
                        }
                        // A slide: the steps' tower and the chute.
                        let sl = c - u * 3.0 + v * 1.5
                        if ok(sl), ok(sl + u * 3.2) {
                            Self.obox(&k.props, at(sl, -0.1), along: u, SIMD3(0.9, 1.9, 0.9), look.c("detail.slide.tower"))
                            let top = at(sl + u * 0.45, 1.75), foot = at(sl + u * 3.2, 0.2)
                            let side = SIMD3(v.x, 0, v.y) * 0.3
                            k.props.panel(top - side, top + side, foot - side, foot + side, look.c("detail.slide"))
                        }
                        // A roundabout.
                        let rd = c - u * 1.0 - v * 3.4
                        if ok(rd) {
                            k.props.prism(at(rd, 0.1), r0: 1.0, r1: 1.0, height: 0.14, sides: 8, look.c("detail.roundabout"))
                            k.props.beam(at(rd, 0.2), at(rd, 1.0), width: 0.07, steel)
                        }
                    }
                    count("playgrounds")
                }
                for spot in d.bandstands {
                    let c = spot.at
                    guard !reserved(c), !city.buildingsIndex.contains(c), ridden(c, within: 30) > hw + 8 else { continue }
                    let r = max(spot.a, 3.5)
                    let y = ground(c) - 0.2
                    let base = SIMD3(c.x, y, c.y)
                    note(.round(.detail, "bandstand", base, radius: r + 0.9, height: 7.5))
                    kit(c) { k in
                        k.props.prism(base, r0: r + 0.3, r1: r + 0.3, height: 1.1, sides: 8, stone, top: look.c("detail.bandstand.floor"))
                        for i in 0..<8 {
                            let t = Float(i) / 8 * 2 * .pi
                            let p = base + SIMD3(cos(t) * (r - 0.1), 1.1, sin(t) * (r - 0.1))
                            k.props.beam(p, p + SIMD3(0, 3.2, 0), width: 0.14, look.c("detail.bandstand.column"))
                        }
                        k.props.prism(base + SIMD3(0, 4.3, 0), r0: r + 0.9, r1: r * 0.25, height: 2.1, sides: 8, slate, cap: false)
                        k.props.prism(base + SIMD3(0, 6.4, 0), r0: r * 0.25, r1: 0.02, height: 1.1, sides: 8, slate * 1.15, cap: false)
                    }
                    count("bandstands")
                }
                for spot in d.kiosks {
                    // The city's own buildings already have most of them.
                    guard let s = stand(spot.at, off: 2.2), !city.buildingsIndex.contains(s.p), ridden(s.p, within: 12) > hw + 2.5 else { continue }
                    guard !city.buildingsIndex.candidates(s.p, margin: 2.5).contains(where: { city.buildingsIndex.polys[Int($0)].edgeDistance(s.p) < 2.5 }) else { continue }
                    note(nbox("kiosk", s.at - SIMD3(0, 0.1, 0), along: s.along, SIMD3(2.6, 3.5, 2.6)))
                    kit(s.p) { k in
                        Self.obox(&k.props, s.at - SIMD3(0, 0.1, 0), along: s.along, SIMD3(2.6, 2.6, 2.6), look.c("detail.park.kiosk"))
                        k.props.panel(s.point(-0.9, -1.33, 1.0), s.point(0.9, -1.33, 1.0), s.point(-0.9, -1.33, 2.1), s.point(0.9, -1.33, 2.1), look.c("detail.park.kiosk.window"))
                        k.props.prism(s.at + SIMD3(0, 2.5, 0), r0: 2.2, r1: 0.1, height: 1.0, sides: 4, look.c("detail.park.kiosk.roof"), twist: atan2(s.along.y, s.along.x) + .pi / 4, cap: false)
                    }
                    count("kiosks")
                }
            }

            // MARK: Shop fronts

            func shops(_ near: (SIMD2<Float>) -> Bool) {
                for place in CityBuild.NamedShops(CityBuild.GroundFloors(w, city, look)).places({ near($0.at) }) {
                    let shop = place.shop, h = hash(shop.at)
                    // (Its own trade's window.)
                    let shopWindow = look.facade("shop-window").map { TownPlan.window($0, of: shop.kind, look) }
                    // There has to be the wall the data put it on, standing clear of the carriageway, with open air in front.
                    // (A corner shop's other side is on the wall wherever that shows, so no other shop's painted there.)
                    func stands(_ f: CityBuild.ShopPlace.Face, first: Bool) -> CityWorld.Building? {
                        let c = f.at, n = f.out
                        guard let bi = city.buildingsIndex.first(containing: c - n * 0.7), !city.buildingsIndex.contains(c + n * 0.9) else { return nil }
                        let building = city.buildings[bi]
                        return building.height >= 4 && building.minHeight < 0.5 && (!first || (!reserved(c, margin: 1) && ridden(c) > hw - 0.8)) ? building : nil
                    }
                    guard let building = stands(place.faces[0], first: true) else { continue }
                    let faces = place.faces.filter { stands($0, first: false) != nil }
                    // As you face it, your right.
                    func right(_ f: CityBuild.ShopPlace.Face) -> SIMD2<Float> { SIMD2(f.out.y, -f.out.x) }
                    func foot(_ f: CityBuild.ShopPlace.Face) -> Float {
                        let c = f.at, n = f.out, r = right(f), wd = f.width
                        let g = min(ground(c + n * 0.6), ground(c - r * (wd / 2) + n * 0.3), ground(c + r * (wd / 2) + n * 0.3))
                        return max(g, ridden(c) < hw + 3 ? (w.index.nearest(c, within: hw + 4)?.height ?? g) - 0.1 : g) - 0.05
                    }
                    // Round a corner its glass, its fascia and its awning are level, on the higher pavement.
                    let feet = faces.map(foot), y0 = feet.max()!, corner = faces.count > 1
                    let tile = Landmarks.StreetDetail.tile(shop.name, kind: shop.kind, hash: h, look: look)
                    let fill = look.colour(tile.fill)
                    let frame = shop.kind == 6 ? look.c("detail.shop.frame") : fill * 0.85 + SIMD3(repeating: 0.01)
                    let glass = look.c("detail.shop.glass") * (0.9 + Float(h % 20) / 100), door = frame * 0.6
                    // Its sign is as high as its name asks, on a fascia that covers the front's own painted board.
                    let plate = min(0.7, max((faces.filter(\.whole).map(\.width).min() ?? faces[0].width) / 8, 0.32))
                    let (top, fasciaHigh) = CityBuild.ShopSigns.fascia(place.board, over: y0, plate: plate)
                    let sign = top + (fasciaHigh - plate) / 2
                    // An awning over a café's window (and some others'), where the pavement's wide enough on every side of it.
                    let shaded = (shop.kind == 2 || (shop.kind == 3 && h % 2 == 0) || (shop.kind == 0 && h % 5 == 0))
                        && faces.filter(\.whole).allSatisfy { ridden($0.at + $0.out * 1.5) > hw + 0.5 && !city.buildingsIndex.contains($0.at + $0.out * 1.5) }
                    for (i, face) in faces.enumerated() {
                        let c = face.at, n = face.out, r = right(face), wd = face.width
                        func q(_ x: Float, _ y: Float, _ o: Float) -> SIMD3<Float> {
                            let p = c + r * x + n * o
                            return SIMD3(p.x, y0 + y, p.y)
                        }
                        let half = wd / 2, doorLeft = h % 2 == 0
                        // How far its glass and its fascia go, to meet the next side's round a corner.
                        let o: Float = 0.1, f: Float = 0.2
                        let g0 = -half - face.left * o, g1 = half + face.right * o, f0 = -half - face.left * f, f1 = half + face.right * f
                        kit(c) { k in
                            // One plane, a hand's breadth proud of the wall: the stall riser, the pilasters, the glass
                            // in two panes with a mullion between, and the door at one end.
                            func pane(_ x0: Float, _ x1: Float, _ ya: Float, _ yb: Float, _ colour: SIMD3<Float>, out: Float = 0) {
                                k.props.panel(q(x0, ya, o + out), q(x1, ya, o + out), q(x0, yb, o + out), q(x1, yb, o + out), colour)
                            }
                            pane(g0, g1, feet[i] - y0 - 0.2, 0.55, frame)
                            let post = min(0.2, wd * 0.15), d0 = doorLeft ? -half + 0.2 : half - 1.15, d1 = d0 + 0.95
                            pane(g0, -half + post, 0.55, top, frame)
                            pane(half - post, g1, 0.55, top, frame)
                            let w0 = !face.whole ? -half + post : doorLeft ? d1 : -half + 0.2, w1 = !face.whole ? half - post : doorLeft ? half - 0.2 : d0
                            if face.whole {
                                pane(d0, d1, 0.55, top, door)
                                pane(d0 + 0.12, d1 - 0.12, 0.75, 2.3, glass * 1.25)
                            }
                            // The glass, with the shop behind it where the kit draws one (`shop-window`).
                            func glazed(_ x0: Float, _ x1: Float) {
                                guard let shopWindow else { return pane(x0, x1, 0.55, top, glass) }
                                CityFacades.lay(&k, shopWindow, q(x1, 0.55, o), q(x0, 0.55, o), height: top - 0.55, hash: h)
                            }
                            if w1 - w0 > 3 {
                                let m = (w0 + w1) / 2
                                glazed(w0, m - 0.05)
                                pane(m - 0.05, m + 0.05, 0.55, top, frame)
                                glazed(m + 0.05, w1)
                            } else {
                                glazed(w0, w1)
                            }
                            // Under a tall fascia the door keeps its size: a transom across at its head, glass over it.
                            if top > 2.95 {
                                if face.whole { pane(d0 + 0.12, d1 - 0.12, 2.62, top - 0.08, glass, out: 0.01) }
                                pane(w0, w1, 2.44, 2.54, frame, out: 0.02)
                            }
                            // The fascia board: its sides here, its front the name (the textured mesh).
                            if !face.whole {
                                pane(f0, f1, top, top + fasciaHigh, fill, out: f - o)
                            } else {
                                if fasciaHigh > plate + 0.01 {
                                    pane(f0, f1, top, sign, fill, out: f - o)
                                    pane(f0, f1, sign + plate, top + fasciaHigh, fill, out: f - o)
                                }
                                if f0 < -half { pane(f0, -half, sign, sign + plate, fill, out: f - o) }
                                if f1 > half { pane(half, f1, sign, sign + plate, fill, out: f - o) }
                            }
                            k.props.panel(q(-half, top + fasciaHigh, 0), q(half, top + fasciaHigh, 0), q(f0, top + fasciaHigh, f), q(f1, top + fasciaHigh, f), fill * 1.1)
                            k.props.panel(q(-half, top, 0), q(half, top, 0), q(f0, top, f), q(f1, top, f), fill * 0.6)
                            if face.left == 0 { k.props.panel(q(-half, top, 0), q(-half, top, f), q(-half, top + fasciaHigh, 0), q(-half, top + fasciaHigh, f), fill * 0.8) }
                            if face.right == 0 { k.props.panel(q(half, top, 0), q(half, top, f), q(half, top + fasciaHigh, 0), q(half, top + fasciaHigh, f), fill * 0.8) }
                            if shaded, face.whole {
                                let light = look.palette("fascia.light").contains { look.hex($0[0]) == tile.fill }
                                let canvas = light ? look.c("detail.shop.awning") : fill * 1.15 + SIMD3(repeating: 0.02)
                                k.props.panel(q(-half, top - 0.02, 0.12), q(half, top - 0.02, 0.12), q(-half, top - 0.45, 1.3), q(half, top - 0.45, 1.3), canvas)
                                k.props.panel(q(-half, top - 0.45, 1.3), q(half, top - 0.45, 1.3), q(-half, top - 0.68, 1.3), q(half, top - 0.68, 1.3), canvas * 0.82)
                            }
                            // A pub's hanging sign on its bracket, away from a corner's other side.
                            if i == 0, shop.kind == 1, building.height >= 6.5 {
                                let x = (corner ? face.right == 0 : doorLeft) ? half - 0.5 : -half + 0.5
                                let arm = max(4.15, top + fasciaHigh + 0.1)
                                k.props.beam(q(x, arm, 0), q(x, arm, 1.05), width: 0.06, look.c("detail.shop.bracket"))
                                let b = q(x, arm - 1, 0.62)
                                Self.obox(&k.props, b, along: n, SIMD3(0.72, 0.95, 0.07), fill)
                                Self.obox(&k.props, b + SIMD3(0, 0.16, 0), along: n, SIMD3(0.5, 0.62, 0.1), look.colour(tile.text) * 0.9)
                            }
                        }
                        guard face.whole else { continue }
                        store.fronts[Self.key(c), default: []].append(Front(a: q(-half, sign, f), b: q(half, sign, f), c: q(-half, sign + plate, f),
                                                                         d: q(half, sign + plate, f), tile: tile, shop: shop.at))
                    }
                    count(["shops", "pubs", "cafés", "restaurants", "bars", "takeaways", "banks", "pharmacies"][min(max(shop.kind, 0), 7)])
                    if corner { count("corner shops") }
                }
            }

            // MARK: Pieces

            /// A box standing on `base` with its width (size.x) along a ground direction.
            static func obox(_ m: inout MeshData, _ base: SIMD3<Float>, along: SIMD2<Float>, _ size: SIMD3<Float>, _ color: SIMD3<Float>, top: SIMD3<Float>? = nil,
                             uv: SIMD2<Float> = .zero) {
                m.box(base, size, yaw: atan2(-along.y, along.x), color, top: top, uv: uv)
            }

            static func col(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }
            func hash(_ p: SIMD2<Float>) -> UInt32 { Landmarks.StreetDetail.hash(p) }
        }
    }
}
