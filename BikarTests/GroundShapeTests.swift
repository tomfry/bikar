import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The ground's shape beside what's cut into it: a bank never stands on a road (`FineGround`), a hairpin opens where it
/// is (`RouteMap.openHairpins`), a river falls with its valley (`GridRiver`), and a block-built map's verges and lakes.
@MainActor @Suite(.serialized) struct GroundShapeTests {
    private static func world(_ map: String) -> WorldModel {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 30, seed: 9, mapID: map), ftp: 250, mass: 80)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    /// A map that comes with the app, its folder unpacked for its height grid while `body` runs: each of its routes.
    private static func added(_ name: String, _ body: (WorldModel) throws -> Void) throws {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: MapWad.fileExtension))
        let wad = try MapWad.decode(Data(contentsOf: url))
        let designs = MapValidation.check(wad: wad).wadDesigns
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shape-\(UUID().uuidString)", isDirectory: true)
        try wad.writeFolder(dir)
        let id = String(wad.contentID.prefix(12))
        MapFolders.shown.withLock { $0[id] = dir }
        MapLibrary.addCustom(designs)
        defer {
            MapLibrary.removeCustom(ids: designs.map(\.id))
            MapFolders.shown.withLock { $0[id] = nil }
            try? FileManager.default.removeItem(at: dir)
        }
        #expect(!designs.isEmpty)
        for d in designs { try body(world(d.id)) }
    }

    // MARK: Banks

    /// The ground as it's drawn close to is under the road all the way across it, every 3 m of every road ridden.
    private static func nothingOnTheRoad(_ w: WorldModel) {
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var over = 0, seen = 0, worst = -Float.greatestFiniteMagnitude, at = 0.0
        for (id, line) in w.route.lines where id < 1000 {
            for s in stride(from: 0, to: line.length, by: 3) {
                let p = line.position(s), r = line.right(s)
                for across: Float in [-4.9, -3, 0, 3, 4.9] {
                    let q = p + r * across
                    // (The road nearest the spot: across a bend's inside it may be a little further along.)
                    guard let hit = w.index.nearest(q, within: RouteMap.halfWidth + 1) else { continue }
                    seen += 1
                    let poke = drawn.at(q) - hit.height
                    if poke > 0 { over += 1 }
                    if poke > 0.1 { print("[banks]   \(w.course.request.mapID) line \(id) at \(s), \(across) across: \(poke) m over line \(hit.line) at \(hit.s), \(hit.dist) m off") }
                    if poke > worst { worst = poke; at = s }
                }
            }
        }
        print("[banks] \(w.course.request.mapID): \(over) of \(seen) spots under the ground, the worst \(worst) m at \(Int(at)) m")
        #expect(Double(over) < Double(seen) * 0.0005, "the ground covers the road at \(over) of \(seen) spots, by \(worst) m at \(Int(at)) m")
        #expect(worst < 0.3)
    }

    @Test(arguments: ["corona", "lakeside", "geant"]) func noBankStandsOnVelorasRoads(_ map: String) { Self.nothingOnTheRoad(Self.world(map)) }

    @Test(arguments: ["cheddar-gorge", "box-hill"]) func noBankStandsOnAnAddedMapsRoads(_ map: String) throws {
        try Self.added(map) { Self.nothingOnTheRoad($0) }
    }

    /// The tile's mesh is what everything seated on the ground is told it is: along the gorge road, each vertex of a tile
    /// on a road bank stands at `DrawnGround`'s height, and the fine cells add no more than they may to a tile.
    @Test func theTilesAndWhatStandsOnThemAgree() throws {
        try Self.added("cheddar-gorge") { w in
            let drawn = Landmarks.CityBuild.DrawnGround(w)
            var most = 0
            for s in stride(from: 200.0, to: 4600, by: 400) {
                let p = w.route.main.position(s)
                let key = TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)), j: Int32((p.y / TileBuilder.size).rounded(.down)))
                let sp = TileBuilder.spacing[0], n = Int(key.size / sp)
                var grounds: [WorldModel.Ground] = [], mesh = MeshData()
                for j in -1...(n + 1) { for i in -1...(n + 1) { grounds.append(w.ground(key.origin.x + Float(i) * sp, key.origin.y + Float(j) * sp)) } }
                for j in 0...n {
                    for i in 0...n {
                        mesh.normals.append(SIMD3(0, 1, 0))
                        mesh.vertex(SIMD3(key.origin.x + Float(i) * sp, grounds[(j + 1) * (n + 3) + i + 1].h, key.origin.y + Float(j) * sp), .one, uv: .one)
                        mesh.uvs2.append(.zero)
                    }
                }
                let plain = mesh.vertexCount
                guard let fine = FineGround.lay(w, x0: key.origin.x, z0: key.origin.y, sp: sp, n: n, lod: 0, grounds: grounds,
                                                slopes: [Float](repeating: 0, count: (n + 1) * (n + 1)), into: &mesh) else { continue }
                most = max(most, mesh.indices.count / 3)
                for v in mesh.positions[plain...] where v.x < key.origin.x + key.size && v.z < key.origin.y + key.size {
                    let q = SIMD2(v.x + 0.01, v.z + 0.01)
                    #expect(abs(drawn.at(q) - (fine.surface(q.x, q.y) ?? .nan)) < 0.02 || fine.surface(q.x, q.y) == nil)
                }
            }
            print("[banks] the most fine triangles in a tile: \(most)")
            #expect(most > 0 && most < 16_000)
        }
    }

    /// A level verge beside a drop is lit as level ground, the drop's own face as its own; and an even slope as it lies.
    @Test func aDropsLipIsLitAsTheLevel() {
        let lip = FineGround.normal(10, west: 10, east: 3, north: 10, south: 4, apart: 1.5)
        #expect(lip.y > 0.9)
        let face = FineGround.normal(10, west: 14, east: 6, north: 10, south: 10, apart: 1.5)
        #expect(abs(face.y - 1 / sqrt(1 + 16 / 2.25)) < 0.001 && face.x > 0.9)
        // A cell across a slope is cut along its level, and an even one as its place says.
        #expect(FineGround.splits(0, 3, 3, 6, even: false) && !FineGround.splits(3, 0, 6, 3, even: true))
        #expect(FineGround.splits(1, 1, 1, 1, even: true) && !FineGround.splits(1, 1, 1, 1, even: false))
    }

    // MARK: Hairpins

    /// Legs 12 m apart up a mountain: the bend opens where it's drawn, not a hundred metres short of it.
    @Test func aTightHairpinOpensWhereItStands() {
        let R: Float = 16
        var road: [SIMD2<Float>] = []
        for k in 0...60 { road.append(SIMD2(-6 - Float(60 - k) * 0.4, Float(k) * 5)) }
        road.append(SIMD2(0, 304))
        for k in (0...60).reversed() { road.append(SIMD2(6 + Float(60 - k) * 0.4, Float(k) * 5)) }
        let out = RouteMap.roundCorners(road, minRadius: R)
        #expect(out.count == road.count, "the points keep their distances along the course")
        let tip = out.map(\.y).max() ?? 0
        #expect(tip > 285 && tip < 312, "the bend's far side is at \(tip) m; it was drawn at 304")
        for j in 4..<(out.count - 4) { #expect(RouteMap.circleRadius(out[j - 2], out[j], out[j + 2]) > R * 0.95) }
        for (a, b) in zip(road, out) { #expect(simd_distance(a, b) < 45) }
    }

    /// Every bend of the Cima Corona is ridden within reach of its numbered board, on the ground graded for it.
    @Test(arguments: ["corona", "summits"]) func theCimaCoronasBendsAreWhereTheyreNumbered(_ map: String) throws {
        let w = Self.world(map)
        let land = try #require(w.land)
        let folder = try #require(BuiltInPacks.pack(of: w.course.request.design)).folder
        let book = try JSONValue.parse(Data(contentsOf: folder.appendingPathComponent("structures.json")))
        guard case .object(let o) = book, case .object(let bends)? = o["bends"], case .array(let climbs)? = bends["climbs"] else { Issue.record("no bends"); return }
        for case .object(let c) in climbs {
            guard case .string("Cima Corona")? = c["name"], case .array(let pins)? = c["bends"] else { continue }
            #expect(pins.count == 8)
            for case .array(let p) in pins {
                guard case .number(let x) = p[0], case .number(let y) = p[1] else { continue }
                let q = w.route.world(w.course.request.design.unit(metres: SIMD2(x, y)))
                let hit = try #require(w.index.nearest(q, within: 60), "no road near the bend at \(x), \(y)")
                #expect(hit.dist < 9, "the bend at \(x), \(y) is \(hit.dist) m from its road")
                if let g = land.gridHeight(hit.foot) { #expect(abs(g - hit.height) < 8, "and the road \(hit.height - g) m off its ground, as drawn") }
            }
        }
    }

    // MARK: Water

    /// Box Hill's Mole: water falling with its valley, the ground dipping to it and no further.
    @Test func theMoleRunsThroughItsMeadows() throws {
        try Self.added("box-hill") { w in
            let river = try #require(w.gridRiver), land = try #require(w.land)
            #expect(Landmarks.Site.make(w)?.river == nil, "and no London river wall along it")
            let falls = zip(river.levels, river.levels.dropFirst()).map { $1 - $0 }
            #expect(falls.allSatisfy { $0 <= 0.001 } || falls.allSatisfy { $0 >= -0.001 }, "it never runs uphill")
            var wet = 0, seen = 0
            for i in stride(from: 2, to: river.line.count - 2, by: 3) {
                let p = river.line[i], d = simd_normalize(river.line[i + 1] - river.line[i - 1]), r = SIMD2(-d.y, d.x)
                for off in stride(from: Float(-40), through: 40, by: 5) {
                    let q = p + r * off
                    let g = w.ground(q.x, q.y), own = land.gridHeight(q) ?? 0
                    // Its banks fall to its bed and never under it, however high the ground it cuts through (a hill's foot, a
                    // railway's embankment); past them the ground is the survey's.
                    guard g.roadDist > 40 else { continue }
                    let bed = river.near(q).map { $0.dist < river.half + GridRiver.bank ? $0.level - GridRiver.depth : .infinity } ?? .infinity
                    #expect(g.h > min(own - 9, bed - 0.1), "\(own - g.h) m under the survey, \(off) m from the river")
                }
                guard w.ground(p.x, p.y).roadDist > 30 else { continue }
                seen += 1
                if w.ground(p.x, p.y).h < river.levels[i] { wet += 1 }
            }
            #expect(wet == seen, "the bed's under the water at \(wet) of \(seen)")
        }
    }

    // MARK: Blocks

    /// The Blocklands: no pit beside a road, no lake standing dry, and no accidental sea in the meadows.
    @Test func theBlocklandsVergesAndLakes() throws {
        try Self.added("blocklands") { w in
            let b = try #require(w.blocks)
            #expect(w.waterLevel == nil)
            #expect(w.lakeLevels.count == w.lakes.polys.count)
            var deepest: Float = 0
            for s in stride(from: 0, to: w.route.main.length, by: 10) {
                let p = w.route.main.position(s), r = w.route.main.right(s)
                for side: Float in [-7, 7] {
                    let q = p + r * side
                    guard let hit = w.index.nearest(q, within: 12), !w.lakes.contains(q) else { continue }
                    let g = w.ground(q.x, q.y)
                    deepest = max(deepest, hit.height - g.h)
                    #expect(g.h < hit.height + b.step * 0.75)
                }
            }
            print("[blocks] \(w.course.request.mapID): the verge at most \(deepest) m under its road")
            #expect(deepest < 3.2)
            for (k, lake) in w.lakes.polys.enumerated() {
                var x = lake.lo.x
                while x < lake.hi.x {
                    var y = lake.lo.y
                    while y < lake.hi.y {
                        let c = b.origin + (SIMD2(((x - b.origin.x) / b.size).rounded(.down), ((y - b.origin.y) / b.size).rounded(.down)) + 0.5) * b.size
                        if lake.contains(c), w.smoothGround(c.x, c.y).roadDist > RouteMap.halfWidth + 5 {
                            #expect(w.ground(c.x, c.y).h <= w.lakeLevels[k] - 0.5, "a block of \(lake.name) stands out of its water")
                        }
                        y += b.size
                    }
                    x += b.size
                }
            }
        }
    }

    // MARK: Level ground

    /// The castle stands on level ground, so none of its walls hangs or drowns.
    @Test func theCastlesGroundIsLevel() throws {
        let w = Self.world("trefoil")
        let land = try #require(w.land)
        let at = w.route.world(w.course.request.design.unit(metres: SIMD2(519.999, -1156.6655)))
        let middle = try #require(land.gridHeight(at))
        for k in 0..<24 {
            let a = Float(k) / 24 * 2 * .pi
            for r: Float in [15, 30, 41] { #expect(abs((land.gridHeight(at + SIMD2(cos(a), sin(a)) * r) ?? 0) - middle) < 0.1) }
        }
    }

    // MARK: Bends and edges

    /// A road's middle turns a little at a time round a hairpin, not in 5 m straights: no metre of it turns more than a
    /// 16 m bend does, and the index that says how far the road is follows the same curve.
    @Test(arguments: ["geant", "islands"]) func aHairpinIsACurveNotAFewStraights(_ map: String) {
        let w = Self.world(map), line = w.route.main
        var worst: Float = 0, off: Float = 0
        for s in stride(from: 20.0, to: line.length - 20, by: 1) {
            let a = simd_normalize(line.position(s) - line.position(s - 0.5)), b = simd_normalize(line.position(s + 0.5) - line.position(s))
            worst = max(worst, acos(min(simd_dot(a, b), 1)) * 180 / .pi)
            if let hit = w.index.nearest(line.position(s + 0.5), within: 2) { off = max(off, hit.dist) } else { Issue.record("no road at \(s) m") }
        }
        print("[bends] \(map): the sharpest half metre turns \(worst) degrees; the index is \(off) m off the curve")
        #expect(worst < 6, "\(worst) degrees in half a metre")
        #expect(off < 0.05, "the straight pieces were 20 cm off it")
    }

    /// Someone on the inside of a climbing bend goes up a steeper slope than the road's middle does, on the outside a
    /// gentler one, and on the middle or a straight the road's own.
    @Test func aRiderPitchesToTheirOwnPath() {
        func frame(_ a: Float) -> RouteMap.Frame {
            let r: Float = 16
            return (SIMD3(r * sin(a), 1.6 * a, -r * cos(a)), simd_normalize(SIMD3(cos(a), 0.1, sin(a))), simd_normalize(SIMD3(-sin(a), 0, cos(a))))
        }
        let e: Float = 0.5 / 16
        func climb(_ lane: Float) -> Float {
            let f = RouteMap.forward(lane: lane, back: frame(-e), here: frame(0), on: frame(e))
            return f.y / simd_length(SIMD2(f.x, f.z))
        }
        #expect(abs(climb(0) - 0.1) < 0.001)
        #expect(abs(climb(4) - 1.6 / 12) < 0.002)
        #expect(abs(climb(-4) - 1.6 / 20) < 0.002)
    }

    /// A tile's skirts all face out of it: one that faces in is lit from below and rules a dark line across the ground.
    @Test func aTilesSkirtsFaceOut() throws {
        let w = Self.world("highway"), p = w.route.main.position(1820)
        for lod in 0...2 {
            let key = TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)) + 2, j: Int32((p.y / TileBuilder.size).rounded(.down)))
            let box = try #require(TileBuilder.build(w, key, lod: lod, props: false).groundGeo)
            let src = try #require(box.geometry.sources(for: .vertex).first)
            let at: [SIMD3<Float>] = src.data.withUnsafeBytes { raw in
                (0..<src.vectorCount).map { i in
                    func v(_ k: Int) -> Float { raw.loadUnaligned(fromByteOffset: src.dataOffset + i * src.dataStride + k * 4, as: Float.self) }
                    return SIMD3(v(0), v(1), v(2))
                }
            }
            let index = box.indices.map(Int.init)
            #expect(!index.isEmpty)
            let mid = SIMD2(key.origin.x, key.origin.y) + SIMD2(repeating: key.size / 2)
            var out = 0, inward = 0
            for t in stride(from: 0, to: index.count, by: 3) {
                let a = at[index[t]], b = at[index[t + 1]], c = at[index[t + 2]], n = simd_cross(b - a, c - a)
                guard simd_length(n) > 0.01, abs(n.y) < 0.001 * simd_length(n) else { continue }
                // Only what stands along one of the tile's edges: a hill's ledges have upright faces too, looking any way.
                guard [\SIMD3<Float>.x, \SIMD3<Float>.z].contains(where: { axis in
                    let low = axis == \SIMD3<Float>.x ? key.origin.x : key.origin.y
                    return [low, low + key.size].contains { edge in [a, b, c].allSatisfy { abs($0[keyPath: axis] - edge) < 0.01 } }
                }) else { continue }
                if n.x * (a.x - mid.x) * (abs(n.x) > abs(n.z) ? 1 : 0) + n.z * (a.z - mid.y) * (abs(n.x) > abs(n.z) ? 0 : 1) > 0 { out += 1 } else { inward += 1 }
            }
            #expect(out > 0 && inward == 0, "level \(lod): \(inward) of \(out + inward) skirt faces turn in")
        }
    }
}
