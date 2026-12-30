import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The crowd keeps out of everything solid the ride builds beside its roads (`RouteDressing.crowdZone`, `KeepOut`).
/// Checked first against what's built, not against the record the crowd reads, so the two can't agree by mistake: the
/// avalanche galleries as `galleryStep` builds them (nobody under a roof, in a wall or among the columns, nor under a
/// roof's slab where it runs back over the hillside, where a hairpin's upper leg can pass above it), the ground (nobody
/// sunk in a cutting's bank) and the maps' own placements by their models (Blocklands' fences and lanterns, Box Hill's own
/// crowd, Cheddar Gorge's bushes). `TEST_RUNNER_BIKAR_CROWD_ANYWHERE=1` stands the crowd anywhere, to see these fail.
/// Then every spectator against the record itself, and the record against what a gallery builds.
@Suite(.serialized)
struct CrowdKeepOutTests {
    /// Velora's courses (`TEST_RUNNER_CROWD_MAPS=geant,corona` checks just those).
    static let velora = ProcessInfo.processInfo.environment["CROWD_MAPS"].map { $0.split(separator: ",").map(String.init) }
        ?? MapLibrary.all.filter { $0.dataFile == "velora" }.map(\.id)

    /// Every spectator of the chunks where the race's crowds stand (as `RaceZones` has them), with the road and the
    /// chunk each was built for.
    static func crowd(_ w: WorldModel) -> [Footprint] {
        let roads = RouteDressing.roads(w)
        let zones = RaceZones.of(w)
        let jobs = RouteDressing.jobs(w).filter { job in
            let road = roads[job.road]
            return road.id < 1000 && zones.spans(road: road.id).contains { $0.kind == .crowd && $0.s1 + 2 > job.a && $0.s0 - 2 < job.b }
        }
        let box = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            box.withLock { $0 += (ch.footprints ?? []).filter { $0.kind == "spectator" } }
        }
        return box.withLock { $0 }
    }

    /// Where `f` stands in a gallery of any road near it, described, or nil.
    static func inGallery(_ w: WorldModel, _ f: Footprint, _ cache: inout [SIMD2<Int>: RouteDressing.Galleries]) -> String? {
        let hw = RouteMap.halfWidth
        let roads = RouteDressing.roads(w)
        // Its wall, its columns and the kerb wall under them (`galleryStep`: the wall hw + 1 towards the hill, the columns
        // hw + 1.5 towards the valley with the kerb wall 0.15 beyond), and its roof back over the slope to where the
        // hillside comes up to it (`Galleries.reach`, hw + 30 at most).
        let wall = hw + 1, open = hw + 1.5 + 0.15 + 0.3, furthest = hw + 30, height: Float = 5.8
        for piece in w.index.pieces(near: f.centre, within: furthest + f.radius + 1) {
            guard let road = roads.first(where: { $0.id == piece.line }) else { continue }
            let fr = road.frame(Double(piece.s))
            let along = simd_dot(f.centre - SIMD2(fr.p.x, fr.p.z), fr.d)
            // Beside this point of the road, not further along it (a piece's nearest point is its end).
            guard abs(along) < 1.5 else { continue }
            /// Which side the hill is on where the road at `x` is under a gallery, as `roadside` builds it: in 2 m steps
            /// from each chunk's start, by the chunk's own `Galleries`.
            func covered(_ x: Double) -> Float? {
                guard x >= 0, x < road.line.length else { return nil }
                let k = Int(x / RouteDressing.chunkLength)
                let a = Double(k) * RouteDressing.chunkLength
                let key = SIMD2(piece.line, k)
                let g = cache[key] ?? RouteDressing.Galleries(w, road, a, min(a + RouteDressing.chunkLength, road.line.length))
                cache[key] = g
                return g.side(a + ((x - a) / 2).rounded(.down) * 2)
            }
            // Where it stands along the road, and as far either way as it reaches and the columns and pilasters astride a
            // step's start do (0.3 m).
            let at = Double(piece.s + along), reach = Double(f.radius) + 0.3
            guard let hill = covered(at) ?? covered(at - reach) ?? covered(at + reach) else { continue }
            let across = simd_dot(f.centre - SIMD2(fr.p.x, fr.p.z), fr.r) * hill
            let back = RouteDressing.Galleries.reach(w, road, at, hill: hill)
            guard across > -(open + f.radius), across < back + f.radius else { continue }
            if across < wall + f.radius {
                // Under its roof (and not on a road far above or below it).
                guard f.y0 < fr.p.y + height + 0.9, f.y1 > fr.p.y - 3 else { continue }
                return String(format: "road %d s %.0f, %.1f m across (under the roof)", piece.line, piece.s, across)
            }
            // Over the hillside, under the roof's slab: it runs from the wall's top to its back, which sits on the slope.
            let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (back * hill)
            let top = min(max(w.ground(q.x, q.z).h - 0.4, fr.p.y + height + 0.9), fr.p.y + height + 12)
            let t = (across - wall) / (back - wall)
            let slab = (fr.p.y + height + 0.9) * (1 - t) + top * t
            if f.y0 < slab - 0.05 {
                return String(format: "road %d s %.0f, %.1f m across, %.1f m under its roof's slab", piece.line, piece.s, across, slab - f.y0)
            }
        }
        return nil
    }

    @Test(arguments: CrowdKeepOutTests.velora)
    func nobodyStandsInAGallery(_ map: String) {
        let w = ClashTests.world(map, race: true)
        let crowd = Self.crowd(w)
        var cache: [SIMD2<Int>: RouteDressing.Galleries] = [:]
        let inside = crowd.compactMap { f in Self.inGallery(w, f, &cache).map { "\(f.system.rawValue) spectator at \($0)" } }
        // Nor sunk in the ground: in a cutting's bank beside the road. (The people; a dog beside one stands at its owner's
        // height.)
        // Against the ground as it's drawn (flat between points a few metres apart), which is what they'd be seen to sink in.
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        let sunk = crowd.filter { $0.y1 - $0.y0 > 1 }.compactMap { f -> String? in
            let below = drawn.at(f.centre) - f.y0
            return below > 0.3 ? String(format: "%@, %.1f m down", ClashTests.place(w, f.centre), below) : nil
        }
        print("[crowd-walls] \(map): \(crowd.count) spectators, \(inside.count) in a gallery, \(sunk.count) sunk in the ground")
        #expect(inside.isEmpty, "\(map): \(inside.count) of \(crowd.count) spectators in a gallery: \(inside.prefix(4))")
        #expect(sunk.isEmpty, "\(map): \(sunk.count) of \(crowd.count) spectators sunk in the ground: \(sunk.prefix(4))")
    }

    /// The maps that come with Bikar, by their files' names (`Content/ExampleMaps`).
    static let mapFiles = ["blocklands", "inferno-run", "box-hill", "cheddar-gorge"]

    /// A map that comes with Bikar, added as a rider adds one (unless the app has it already), for `body`.
    static func withMap(_ name: String, _ body: (RouteDesign) throws -> Void) throws {
        // `TEST_RUNNER_BIKAR_MAPS=<Content/community/maps>` reads the map's folder as it stands, before it's packed.
        let wad: MapWad
        if let folders = ProcessInfo.processInfo.environment["BIKAR_MAPS"] {
            // (Without its signature, which an edited map has outgrown until it's signed again.)
            let folder = try MapWad.read(folder: URL(fileURLWithPath: folders).appendingPathComponent(name))
            wad = MapWad(files: folder.files.filter { $0.key != "signatures.json" })
        } else {
            wad = try MapWad.decode(Data(contentsOf: #require(Bundle.main.url(forResource: name, withExtension: MapWad.fileExtension))))
        }
        let report = MapValidation.check(wad: wad)
        let design = try #require(report.wadDesigns.first)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Maps").appendingPathComponent(wad.contentID)
        let wrote = !FileManager.default.fileExists(atPath: dir.path)
        if wrote { try wad.writeFolder(dir) }
        let added = !MapLibrary.isCustom(design.id)
        if added { MapLibrary.addCustom(report.wadDesigns) }
        defer {
            if added { MapLibrary.removeCustom(ids: report.wadDesigns.map(\.id)) }
            if wrote { try? FileManager.default.removeItem(at: dir) }
        }
        try body(design)
    }

    /// No spectator in what the map places itself (props.json), checked against each copy's own faces where it stands
    /// (turned and sized, or bent along the road): none of a model's solid faces passes through a spectator's body (from
    /// half a metre above their feet to 1.8 m) within 0.2 m of their middle.
    @Test(arguments: CrowdKeepOutTests.mapFiles)
    func nobodyStandsInThePlacements(_ name: String) throws {
        try Self.withMap(name) { design in
            let w = ClashTests.world(design.id, race: true)
            let crowd = Self.crowd(w)
            let plan = MapPlacements.plan(w)
            let content = try #require(plan.content)
            // The spectators by 4 m square, to find the copies near any.
            var near: [SIMD2<Int32>: [Int]] = [:]
            func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 4).rounded(.down)), Int32((p.y / 4).rounded(.down))) }
            for (i, f) in crowd.enumerated() { near[key(f.centre), default: []].append(i) }
            var inside: [Int: String] = [:]
            var copies = 0
            for c in plan.copies {
                guard case .model(let model) = c.thing, let m = ModelLibrary.model(MapPlacements.ref(model, content)) else { continue }
                let box = m.bounds
                let reach = max(simd_length(SIMD2(box.lo.x, box.lo.z)), simd_length(SIMD2(box.hi.x, box.hi.z))) * c.scale + 1
                // Where its frame's points stand in the world.
                let t = simd_float4x4.place(SIMD3(c.at.x, w.ground(c.at.x, c.at.y).h + c.lift, c.at.y), yaw: c.yaw, scale: c.scale)
                func world(_ v: SIMD3<Float>) -> SIMD3<Float> {
                    if let b = c.bend { return bentPoint(v, road: w.route.main, bend: b, z: box.lo.z...box.hi.z, scale: c.scale, lift: c.lift) }
                    let q = t * SIMD4(v, 1)
                    return SIMD3(q.x, q.y, q.z)
                }
                let middle = world(SIMD3((box.lo.x + box.hi.x) / 2, 0, (box.lo.z + box.hi.z) / 2))
                let span = c.bend == nil ? reach : (box.hi.z - box.lo.z) * c.scale / 2 + 12
                let k0 = key(SIMD2(middle.x, middle.z) - span), k1 = key(SIMD2(middle.x, middle.z) + span)
                var who: [Int] = []
                for j in k0.y...k1.y { for i in k0.x...k1.x { who += near[SIMD2(i, j)] ?? [] } }
                guard !who.isEmpty else { continue }
                copies += 1
                for part in m.parts {
                    for piece in part.pieces where ![ModelMaterials.Look.light, .halo, .lamplight, .flutter].contains(piece.look) {
                        let pts = piece.mesh.positions.map { world($0 + part.pivot) }
                        for tri in stride(from: 0, to: piece.mesh.indices.count - 2, by: 3) {
                            let a = pts[Int(piece.mesh.indices[tri])], b = pts[Int(piece.mesh.indices[tri + 1])], d = pts[Int(piece.mesh.indices[tri + 2])]
                            let lo = min(a.y, b.y, d.y), hi = max(a.y, b.y, d.y)
                            for i in who where inside[i] == nil {
                                let f = crowd[i]
                                guard hi > f.y0 + 0.5, lo < f.y0 + 1.8 else { continue }
                                if Self.distance(f.centre, SIMD2(a.x, a.z), SIMD2(b.x, b.z), SIMD2(d.x, d.z)) < 0.2 {
                                    inside[i] = "in \(model)\(c.bend == nil ? "" : " (bent)") at \(ClashTests.place(w, f.centre))"
                                }
                            }
                        }
                    }
                }
            }
            let list = inside.keys.sorted().compactMap { inside[$0] }
            print("[crowd-walls] \(name): \(crowd.count) spectators, \(copies) placements near them, \(list.count) spectators in them")
            #expect(list.isEmpty, "\(name): \(list.count) of \(crowd.count) spectators in the map's placements: \(list.prefix(4))")
        }
    }

    /// How far `p` is from the triangle `a`, `b`, `c` on the ground: 0 inside it.
    static func distance(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
        let d1 = cross(b - a, p - a), d2 = cross(c - b, p - b), d3 = cross(a - c, p - c)
        if abs(cross(b - a, c - a)) > 1e-6, (d1 >= 0 && d2 >= 0 && d3 >= 0) || (d1 <= 0 && d2 <= 0 && d3 <= 0) { return 0 }
        func seg(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float {
            let d = v - u
            let t = min(max(simd_dot(p - u, d) / max(simd_dot(d, d), 1e-9), 0), 1)
            return simd_distance(p, u + d * t)
        }
        return min(seg(a, b), seg(b, c), seg(c, a))
    }

    /// Every spectator stands clear of the record the crowd keeps out of (`KeepOut`), on the maps that build or place the
    /// most beside their roads: Velora's galleries, tunnels, bridges and set pieces (Jezero's base, where its crowd
    /// gathers), and the maps' own placements. The crowds are still there: moved aside, not sent home.
    @Test(arguments: ["geant", "corona", "jezero", "islands", "blocklands", "box-hill", "cheddar-gorge"])
    func everyoneKeepsOutOfTheRecord(_ map: String) throws {
        func check(_ w: WorldModel) {
            let keep = KeepOut.of(w)
            let crowd = Self.crowd(w)
            let inside = crowd.compactMap { f in keep.first(KeepOut.body(f)).map { "\($0.system.rawValue)/\($0.kind) at \(ClashTests.place(w, f.centre))" } }
            let t0 = Date()
            _ = KeepOut.make(w)
            print(String(format: "[crowd-walls] %@: %d footprints kept out of (%.0f ms to work out), %d spectators, %d in them",
                         map, keep.count, Date().timeIntervalSince(t0) * 1000, crowd.count, inside.count))
            #expect(crowd.count > 100, "\(map): \(crowd.count) spectators")
            #expect(inside.isEmpty, "\(map): \(inside.count) of \(crowd.count) spectators in what's built: \(inside.prefix(4))")
        }
        if Self.mapFiles.contains(map) {
            try Self.withMap(map) { check(ClashTests.world($0.id, race: true)) }
        } else {
            check(ClashTests.world(map, race: true))
        }
    }

    /// Everyone beside a road stands on the ground as the terrain draws it: nobody in the air over a bank or a low block, or
    /// buried in a slope between the terrain's points. (Behind a climb's barriers too, where the road's height isn't
    /// the ground's.) Ploughed snow and a city's pavements are over it.
    @Test(arguments: ["lakeside", "corvo", "summits", "blocklands", "box-hill", "cheddar-gorge"])
    func everyoneStandsOnTheGround(_ map: String) throws {
        func check(_ w: WorldModel) {
            let drawn = Landmarks.CityBuild.DrawnGround(w)
            var off: [String] = [], worst: Float = 0, n = 0
            for f in Self.crowd(w) where f.y1 - f.y0 > 1 {
                let ground = drawn.at(f.centre), over = f.y0 - ground
                n += 1
                worst = max(worst, abs(over))
                // (Up to the bank's 0.75 m in snow country.)
                let snow = w.index.pieces(near: f.centre, within: 12).contains { w.dominant(w.biomeWeights(line: $0.line, s: Double($0.s))) == .snow }
                // (On blocks, by the blocks themselves too, under both feet: nobody hangs in front of a block's side.)
                let hung = w.blocks != nil && [SIMD2<Float>(0, 0), SIMD2(0.2, 0), SIMD2(-0.2, 0), SIMD2(0, 0.2), SIMD2(0, -0.2)].contains {
                    f.y0 - w.ground(f.centre.x + $0.x, f.centre.y + $0.y).h > 0.15
                }
                if over < -0.2 || over > (snow ? 0.8 : 0.1) || hung { off.append(String(format: "%@, %.1f m %@", ClashTests.place(w, f.centre), abs(over), over > 0 ? "up" : "down")) }
            }
            print("[crowd-ground] \(map): \(n) spectators, \(off.count) off the ground, the furthest \(worst) m")
            #expect(n > 60)
            #expect(off.isEmpty, "\(map): \(off.count) of \(n) spectators off the ground: \(off.prefix(4))")
        }
        if Self.mapFiles.contains(map) { try Self.withMap(map) { check(ClashTests.world($0.id, race: true)) } } else { check(ClashTests.world(map, race: true)) }
    }

    /// On a bridge the crowd stands on its footway, by the bridge's own model as it's drawn: something to stand on right under
    /// each of them and a quarter of a metre either way, at their feet's height, and over the road's level (not in the
    /// bridge's outer lane, nor in the air beyond its parapet). Nobody stands on a bridge the book gives no `footway`.
    @Test(arguments: ["city", "london", "clapham", "hydepark", "regents"]) func theCrowdKeepsToABridgesFootway(_ map: String) throws {
        let w = ClashTests.world(map, race: true)
        let design = w.course.request.design
        let site = try #require(Landmarks.Site.make(w))
        let library = try #require(site.library), road = try #require(RouteDressing.roads(w).first)
        for x in site.crossings {
            // The faces of the models placed round the bridge.
            let middle = road.line.position(x.mid), reach = Float(x.s1 - x.s0) / 2 + 40
            var faces: [[SIMD3<Float>]] = []
            for pm in site.book.placed where pm.routes.isEmpty || pm.routes.contains(site.route) {
                let t = Landmarks.Site.transform(pm, w, design)
                guard simd_distance(SIMD2(t.columns.3.x, t.columns.3.z), middle) < reach else { continue }
                let model = try #require(ModelLibrary.model(LandmarkModels.ref(pm.model, library: library)))
                for part in model.parts {
                    for piece in part.pieces {
                        let at = piece.mesh.positions.map { p -> SIMD3<Float> in
                            let q = t * SIMD4(part.pivot + p, 1)
                            return SIMD3(q.x, q.y, q.z)
                        }
                        let ix = piece.mesh.indices.map(Int.init)
                        for k in stride(from: 0, to: ix.count - 2, by: 3) { faces.append([at[ix[k]], at[ix[k + 1]], at[ix[k + 2]]]) }
                    }
                }
            }
            /// The heights of what's drawn at `p`, from the lowest.
            func heights(_ p: SIMD2<Float>) -> [Float] {
                faces.compactMap { f in
                    let a = SIMD2(f[0].x, f[0].z), u = SIMD2(f[1].x, f[1].z) - a, v = SIMD2(f[2].x, f[2].z) - a, d = p - a
                    let area = u.x * v.y - u.y * v.x
                    guard abs(area) > 1e-6 else { return nil }
                    let i = (d.x * v.y - d.y * v.x) / area, j = (u.x * d.y - u.y * d.x) / area
                    return i >= 0 && j >= 0 && i + j <= 1 ? f[0].y + i * (f[1].y - f[0].y) + j * (f[2].y - f[0].y) : nil
                }.sorted()
            }
            let jobs = RouteDressing.jobs(w).filter { $0.road == 0 && $0.b > x.s0 && $0.a < x.s1 }
            var people: [Footprint] = []
            for job in jobs { people += (RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints ?? []).filter { $0.kind == "spectator" && $0.y1 - $0.y0 > 1 } }
            var wrong: [String] = [], ends: [String] = [], on = 0, nearest: Float = 99, furthest: Float = 0
            for f in people {
                guard let hit = w.index.nearest(f.centre, within: 20), hit.line == road.id, Double(hit.s) > x.s0 - 1.9, Double(hit.s) < x.s1 + 1.9 else { continue }
                // (Nobody at its very ends, where the deck stops.)
                if Double(hit.s) < x.s0 + 0.4 || Double(hit.s) > x.s1 - 0.4 { ends.append(String(format: "%.1f m, %.1f m out", hit.s, hit.dist)) }
                on += 1
                nearest = min(nearest, hit.dist)
                furthest = max(furthest, hit.dist)
                let level = road.frame(Double(hit.s)).p.y
                let stands = [SIMD2<Float>(0, 0), SIMD2(0.25, 0), SIMD2(-0.25, 0), SIMD2(0, 0.25), SIMD2(0, -0.25)].allSatisfy { o in
                    guard let foot = heights(f.centre + o).last(where: { $0 < f.y0 + 1.5 }) else { return false }
                    return abs(foot - f.y0) < 0.1 && foot > level + 0.06
                }
                if !stands { wrong.append(String(format: "%.0f m, %.1f m out", hit.s, hit.dist)) }
            }
            print(String(format: "[crowd-bridge] %@: %.0f–%.0f m, footway %@, %d spectators %.1f–%.1f m out, %d off it, %d at its ends", map, x.s0, x.s1,
                         x.footway.map { "\($0)" } ?? "none", on, nearest, furthest, wrong.count, ends.count))
            #expect(wrong.isEmpty, "\(map) at \(Int(x.s0)) m: \(wrong.count) of \(on) spectators off the footway: \(wrong.prefix(4))")
            #expect(ends.isEmpty, "\(map) at \(Int(x.s0)) m: \(ends.count) spectators at the ends of the deck: \(ends.prefix(4))")
            if x.footway != nil { #expect(on > 0, "\(map) at \(Int(x.s0)) m: nobody on the footway") }
            if x.footway == nil { #expect(on == 0, "\(map) at \(Int(x.s0)) m: \(on) spectators on a bridge with no footway given") }
        }
    }

    /// A gallery's ground (`galleryGround`) covers what `galleryStep` builds: its wall, its columns and the kerb wall
    /// under them, and its roof's slab back over the hillside up to the slab's height, and nothing above the slab.
    @Test func aGallerysGroundIsWhatItBuilds() throws {
        let w = ClashTests.world("geant", race: true)
        let roads = RouteDressing.roads(w)
        var found: (road: RouteDressing.Road, s: Double, hill: Float)?
        search: for road in roads {
            var a = 0.0
            while a < road.line.length {
                let g = RouteDressing.Galleries(w, road, a, min(a + RouteDressing.chunkLength, road.line.length))
                var s = a
                while s < min(a + RouteDressing.chunkLength, road.line.length) {
                    if let hill = g.side(s), g.side(s - 2) != nil { found = (road, s, hill); break search }
                    s += 2
                }
                a += RouteDressing.chunkLength
            }
        }
        let (road, s, hill) = try #require(found, "no gallery on the Col du Géant's roads")
        let ground = RouteDressing.galleryGround(w, road, s, hill: hill)
        let f = road.frame(s + 1)
        func person(_ o: Float, up: Float = 0) -> Footprint {
            let p = f.p + SIMD3(f.r.x, 0, f.r.y) * (o * hill)
            return .round(.race, "spectator", SIMD3(p.x, f.p.y + up, p.z), radius: 0.3, height: 1.9)
        }
        let hw = RouteMap.halfWidth
        let back = RouteDressing.Galleries.reach(w, road, s + 1, hill: hill)
        #expect(back > hw + 1 && back <= hw + 30.01)
        for o in [-(hw + 1.6), -(hw + 1.0), hw + 0.95, hw + 3, (hw + back) / 2, back - 1] {
            #expect(ground.contains { $0.overlaps(person(o)) }, "nobody stands \(o) m across a gallery")
        }
        // Well above the roof's slab (a road higher up the slope), and out beyond its back.
        #expect(!ground.contains { $0.overlaps(person(hw + 4, up: RouteDressing.Galleries.height + 13)) })
        #expect(!ground.contains { $0.overlaps(person(back + 2.5)) })
    }
}
