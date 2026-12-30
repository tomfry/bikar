import Foundation
import Testing
import simd
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// OpenStreetMap scenery (BikarMaps/Create/OSM): Overpass's replies read, the plane geometry, buildings raised and
/// written as models that read back, the coast closed round the box, and a whole map made from real replies (kept in
/// Fixtures/) that passes the map check.
struct OSMGeometryTests {
    @Test func replyReads() throws {
        let json = #"""
        {"version":0.6,"elements":[
          {"type":"node","id":1,"lat":52.0,"lon":-2.0,"tags":{"natural":"tree","leaf_type":"needleleaved"}},
          {"type":"way","id":2,"nodes":[10,11,12,13,10],"geometry":[{"lat":52.0,"lon":-2.0},{"lat":52.0,"lon":-1.9999},
            {"lat":52.0001,"lon":-1.9999},{"lat":52.0001,"lon":-2.0},{"lat":52.0,"lon":-2.0}],"tags":{"building":"house"}},
          {"type":"relation","id":3,"members":[{"type":"way","ref":5,"role":"outer","geometry":[{"lat":52.0,"lon":-2.0},{"lat":52.001,"lon":-2.0}]},
            {"type":"way","ref":6,"role":"outer","geometry":[{"lat":52.001,"lon":-2.0},{"lat":52.001,"lon":-1.999},{"lat":52.0,"lon":-2.0}]}],
           "tags":{"type":"multipolygon","natural":"wood"}}
        ],"remark":"fine"}
        """#
        #expect(OverpassClient.problem(Data(json.utf8)) == nil)
        #expect(OverpassClient.problem(Data("<html>busy</html>".utf8)) != nil)
        #expect(OverpassClient.problem(Data(#"{"elements":[],"remark":"runtime error: Query timed out"}"#.utf8)) != nil)
        let d = try OSMData.read(Data(json.utf8))
        #expect(d.nodes.count == 1 && d.ways.count == 1 && d.relations.count == 1)
        #expect(d.ways[0].closed && d.ways[0].nodes.count == d.ways[0].geometry.count)
        let geo = OSMGeo(origin: SIMD2(52.0, -2.0))
        let w = OSMFetcher(client: OverpassClient(cache: nil), geo: geo).world(near: d, cover: d)
        #expect(w.buildings.count == 1 && w.trees.count == 1)
        #expect(w.areas.contains { $0.kind == .wood && $0.outers.count == 1 })
        // The house is about 6.9 m by 11 m.
        #expect(abs(Geo2.area(w.buildings[0].ring) - 6.85 * 11.06) < 2)
        #expect(Geo2.signedArea(w.buildings[0].ring) < 0)
    }

    @Test func geoAgreesWithTheMapFormat() {
        let geo = OSMGeo(origin: SIMD2(50.2, -5.48))
        let ll = SIMD2(50.21, -5.47)
        let m = geo.metres(ll)
        // MapFile.Geo.metres's formula (its initialiser is BikarCore's own).
        let expected = SIMD2((ll.y - geo.origin.y) * cos(geo.origin.x * .pi / 180) * 111_320, (geo.origin.x - ll.x) * 110_574)
        #expect(simd_distance(m, expected) < 1e-6)
        #expect(simd_distance(geo.latLon(m), ll) < 1e-9)
        #expect(m.x > 0 && m.y < 0) // east and north of the origin
    }

    @Test func planeGeometry() {
        let square: [P2] = [P2(0, 0), P2(10, 0), P2(10, 10), P2(0, 10)]
        #expect(abs(Geo2.area(square) - 100) < 1e-9)
        let a = Geo2.anticlockwise(square)
        #expect(Geo2.signedArea(a) < 0)
        #expect(Geo2.contains(a, P2(5, 5)) && !Geo2.contains(a, P2(15, 5)))
        // An L, triangulated whole.
        let l = Geo2.anticlockwise([P2(0, 0), P2(20, 0), P2(20, 8), P2(8, 8), P2(8, 20), P2(0, 20)])
        let t = Geo2.triangulate(l)
        #expect(t.count == (l.count - 2) * 3)
        var area = 0.0
        for k in stride(from: 0, to: t.count, by: 3) { area += Geo2.signedArea([l[t[k]], l[t[k + 1]], l[t[k + 2]]]) }
        #expect(abs(abs(area) - Geo2.area(l)) < 1e-6 && area < 0)
        // A turned rectangle's box.
        let c = cos(0.5), s = sin(0.5)
        let turned = [P2(-6, -3), P2(6, -3), P2(6, 3), P2(-6, 3)].map { P2($0.x * c - $0.y * s, $0.x * s + $0.y * c) + P2(100, 50) }
        let box = Geo2.orientedBox(turned)
        #expect(abs(box.half.x - 6) < 1e-6 && abs(box.half.y - 3) < 1e-6)
        #expect(simd_distance(box.centre, P2(100, 50)) < 1e-6)
        // Clipping a line through a box.
        let pieces = Geo2.clip([P2(-5, 5), P2(15, 5)], lo: P2(0, 0), hi: P2(10, 10))
        #expect(pieces.count == 1 && simd_distance(pieces[0][0], P2(0, 5)) < 1e-9 && simd_distance(pieces[0][1], P2(10, 5)) < 1e-9)
        // Rings from pieces.
        #expect(Geo2.rings([[P2(0, 0), P2(10, 0)], [P2(10, 10), P2(10, 0)], [P2(10, 10), P2(0, 0)]]).count == 1)
        // Distances.
        let index = SegmentIndex(lines: [[P2(0, 0), P2(1000, 0)]], cell: 50)
        #expect(abs(index.distance(P2(500, 30), within: 100) - 30) < 1e-9)
        #expect(index.distance(P2(500, 3000), within: 100) == 100)
        #expect(abs(index.distance(P2(500, 3000), within: 10_000) - 3000) < 1e-9)
    }

    @Test func numbersAreWrittenShort() {
        #expect(OBJText.n(12, 2) == "12")
        #expect(OBJText.n(12.3, 2) == "12.3")
        #expect(OBJText.n(-0.05, 2) == "-0.05")
        #expect(OBJText.n(0.004, 2) == "0")
        #expect(OBJText.n(1234.5678, 2) == "1234.57")
    }

    @Test func namesFitTheLabelRules() {
        #expect(OSMNames.label("St Ives") == "St Ives")
        #expect(OSMNames.label("Zürich") == "Zürich")
        #expect(OSMNames.label("Αθήνα").map { MapText.problem($0, .label) == nil } == true)
        #expect(OSMNames.label("  ") == nil)
        #expect(OSMNames.label("Café #1") == "Café 1")
    }
}

struct OSMBuildingTests {
    func building(_ tags: [String: String], w: Double = 8, d: Double = 12) -> OSMWorld.Building {
        OSMWorld.Building(id: 1, ring: Geo2.anticlockwise([P2(0, 0), P2(w, 0), P2(w, d), P2(0, d)].map { $0 + P2(100, 100) }), tags: tags)
    }

    @Test func aHouseWithAWingHasARoofOnEach() throws {
        // An L: 12 by 8 m, with a wing 5 m wide out of one end of its long side, turned on its spot.
        let c = cos(0.4), n = sin(0.4)
        let l = [P2(0, 0), P2(12, 0), P2(12, 8), P2(5, 8), P2(5, 13), P2(0, 13)].map { P2($0.x * c - $0.y * n, $0.x * n + $0.y * c) + P2(60, 40) }
        var rng = OSMRandom(seed: 3)
        let house = try #require(OSMBuildings.shape(.init(id: 7, ring: Geo2.anticlockwise(l), tags: ["building": "house"]), feel: .temperate, landuse: .residential,
                                                    distance: 30, ground: { _ in nil }, rng: &rng))
        #expect(house.roof == .winged && house.wings.count == 2 && house.wings.map(\.gables) == [2, 1])
        #expect(abs(house.wings[0].rise - 3) < 0.01 && abs(house.wings[1].rise - 1.875) < 0.01)
        // The wing's ridge runs back to where it meets the main roof's slope: 5 m, and 2.5 m in.
        #expect(abs(house.wings[1].half.x * 2 - 7.5) < 0.01 && abs(house.wings[1].half.y * 2 - 5) < 0.01)
        var obj = OBJText()
        OSMBuildings.draw(house, index: 0, origin: .zero, far: false, into: &obj)
        #expect(obj.triangles == house.triangles)
        // A round one isn't made of wings.
        let round = (0..<24).map { P2(cos(Double($0) * .pi / 12), sin(Double($0) * .pi / 12)) * 6 }
        #expect(OSMBuildings.wings(Geo2.anticlockwise(round), box: Geo2.orientedBox(round), pitch: 0.75).isEmpty)
    }

    @Test func heightsAndRoofsFromTags() throws {
        var rng = OSMRandom(seed: 1)
        let house = OSMBuildings.shape(building(["building": "house"]), feel: .temperate, landuse: .residential, distance: 30, ground: { _ in nil }, rng: &rng)!
        #expect(house.roof == .gabled && house.rise > 1 && abs(house.wall - 6) < 0.5)
        // Its walls and roof, its base, its windows and door, and a chimney.
        let holes = OSMBuildings.openings(house)
        #expect(house.front == .house && holes.filter(\.door).count == 1 && holes.count > 4)
        #expect(house.triangles == 14 + 8 + holes.count * 2 + 10)
        // Its ends are long enough for windows (7 m or more); a narrower house's are blind, under the ridge, but for the front.
        #expect(Set(holes.map(\.wall)).count == 4)
        let narrow = OSMBuildings.shape(building(["building": "house"], w: 6), feel: .temperate, landuse: .residential, distance: 30, ground: { _ in nil }, rng: &rng)!
        let few = OSMBuildings.openings(narrow)
        let door = try #require(few.first { $0.door })
        #expect(narrow.roof == .gabled && few.allSatisfy { $0.wall % 2 == 0 || $0.wall == door.wall })
        let tall = OSMBuildings.shape(building(["building": "apartments", "height": "24 m"], w: 20, d: 30), feel: .temperate, landuse: nil,
                                      distance: 30, ground: { _ in nil }, rng: &rng)!
        #expect(tall.roof == .flat && abs(tall.wall - 24) < 1e-9)
        let levels = OSMBuildings.shape(building(["building": "yes", "building:levels": "5", "roof:shape": "flat"], w: 20, d: 30), feel: .temperate,
                                        landuse: .commercial, distance: 30, ground: { _ in nil }, rng: &rng)!
        #expect(abs(levels.wall - 15.4) < 0.01)
        let red = OSMBuildings.shape(building(["building": "yes", "building:colour": "#ff0000"]), feel: .other, landuse: nil, distance: 30,
                                     ground: { _ in nil }, rng: &rng)!
        #expect(red.wallColour == SIMD3(1, 0, 0))
        #expect(OSMBuildings.shape(building(["building": "roof"]), feel: .temperate, landuse: nil, distance: 30, ground: { _ in nil }, rng: &rng) == nil)
        // On a slope its walls reach down to the lowest ground under it (drawn twice as tall).
        let sloped = OSMBuildings.shape(building(["building": "house"]), feel: .temperate, landuse: nil, distance: 30,
                                        ground: { $0.x * 0.1 }, rng: &rng)!
        #expect(sloped.skirt > 0.8 + 2 * 0.3 && abs(sloped.raise) < 1e-9)
        // On a steep one its floor's up out of the hill behind, never more than its sills deep in it, its base down to the
        // lowest ground; and one across a cliff isn't drawn.
        let steep = OSMBuildings.shape(building(["building": "house"]), feel: .temperate, landuse: nil, distance: 60,
                                       ground: { $0.x * 0.3 }, rng: &rng)!
        let rise = 2 * 0.3 * 4.0
        #expect(abs(steep.raise - (rise - OSMBuildings.cutIn)) < 0.05 && steep.skirt >= steep.raise + rise + 0.9)
        #expect(OSMBuildings.shape(building(["building": "house"]), feel: .temperate, landuse: nil, distance: 60, ground: { $0.x }, rng: &rng) == nil)
        #expect(OSMBuildings.metres("40 ft").map { abs($0 - 12.192) < 1e-6 } == true)
    }

    /// A square's model: each building a stand part, pivoted at its middle, and the model reads back through Bikar's
    /// own OBJ reader with the triangles the shapes promise.
    @Test func modelsReadBack() throws {
        var rng = OSMRandom(seed: 2)
        var obj = OBJText(header: ["test"])
        var promised = 0
        let shapes = [building(["building": "house"]), building(["building": "yes", "roof:shape": "hipped"], w: 9, d: 14),
                      building(["building": "commercial"], w: 30, d: 18)].compactMap {
            OSMBuildings.shape($0, feel: .mediterranean, landuse: nil, distance: 20, ground: { _ in 3 }, rng: &rng)
        }
        for (i, s) in shapes.enumerated() {
            OSMBuildings.draw(s, index: i, origin: P2(90, 90), far: false, into: &obj)
            promised += s.triangles
        }
        let model = try OBJModel.read(obj.data)
        #expect(model.triangles == promised && obj.triangles == promised)
        #expect(model.parts.compactMap(\.name) == ["stand-0", "stand-1", "stand-2"])
        let pivot = model.parts[0].pivot
        #expect(abs(pivot.x - Float(shapes[0].centre.x - 90)) < 0.01 && abs(pivot.z - Float(shapes[0].centre.y - 90)) < 0.01)
        var far = OBJText()
        for (i, s) in shapes.enumerated() { OSMBuildings.draw(s, index: i, origin: P2(90, 90), far: true, into: &far) }
        // Far off, each keeps its roof: a hip on the first two, a flat top on the last. In a crowded square it's a plain block.
        #expect(try OBJModel.read(far.data).triangles == 14 + 14 + 10 && shapes.map(\.shell) == [14, 14, 10])
        var plain = OBJText()
        for (i, s) in shapes.enumerated() { OSMBuildings.draw(s, index: i, origin: P2(90, 90), far: true, plain: true, into: &plain) }
        #expect(try OBJModel.read(plain.data).triangles == shapes.count * 10)
    }

    /// A small mapped building is a hut: low walls of boards or brick, a door, windows and a roof with eaves.
    @Test func aSmallBuildingIsAHut() throws {
        var rng = OSMRandom(seed: 5)
        func hut(_ tags: [String: String], w: Double, d: Double, landuse: OSMWorld.AreaKind? = nil) -> OSMBuildings.Shape? {
            OSMBuildings.shape(building(tags, w: w, d: d), feel: .temperate, landuse: landuse, distance: 14, street: P2(80, 103), ground: { _ in nil }, rng: &rng)
        }
        for (shape, roof) in [("gabled", OSMBuildings.Roof.gabled), ("skillion", .mono)] {
            let s = try #require(hut(["building": "yes", "roof:shape": shape], w: 3, d: 4))
            #expect(s.hut && s.roof == roof && s.wall == OSMBuildings.hutEaves && s.wallMaterial == "osm-wall-boards")
            let holes = OSMBuildings.openings(s)
            #expect(holes.filter(\.door).count == 1 && holes.count == 3)
            var obj = OBJText(), far = OBJText()
            OSMBuildings.draw(s, index: 0, origin: .zero, far: false, into: &obj)
            OSMBuildings.draw(s, index: 0, origin: .zero, far: true, into: &far)
            let model = try OBJModel.read(obj.data)
            #expect(model.triangles == s.triangles && obj.triangles == s.triangles)
            #expect(try OBJModel.read(far.data).triangles == s.shell)
            // Its roof reaches past its walls all round.
            var roofOnly = OBJText()
            roofOnly.part("roof")
            OSMBuildings.drawHutRoof(s, s.ring.map { $0 - s.centre }, top: s.wall, into: &roofOnly)
            let v = String(decoding: roofOnly.data, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("v ") }.map { $0.split(separator: " ").dropFirst().compactMap { Double($0) } }
            let e = OSMBuildings.hutOverhang
            #expect(abs((v.map { $0[0] }.max() ?? 0) - 1.5 - e) < 0.02 && abs((v.map { $0[2] }.min() ?? 0) + 2 + e) < 0.02)
        }
        // A little one drawn with a corner off is a rectangle of its size.
        let odd = [P2(0, 0), P2(1.7, 2.1), P2(3.6, 2.5), P2(1.3, 3.9), P2(-0.7, 2.6)]
        let board = try #require(OSMBuildings.shape(.init(id: 9, ring: Geo2.anticlockwise(odd), tags: ["building": "yes"]), feel: .temperate, landuse: nil, distance: 14,
                                                    ground: { _ in nil }, rng: &rng))
        #expect(board.hut && board.ring.count == 4 && abs(Geo2.area(board.ring) - Geo2.area(odd)) < 0.3)
        // Not a house, a works' shed-sized block, a tower or one tagged with a flat roof.
        #expect(hut(["building": "yes"], w: 8, d: 6)?.hut == false)
        #expect(hut(["building": "yes"], w: 5, d: 6, landuse: .industrial)?.hut == false)
        #expect(hut(["building": "yes", "man_made": "tower", "height": "8"], w: 4, d: 5)?.hut == false)
        #expect(hut(["building": "shed", "roof:shape": "flat"], w: 3, d: 3)?.hut == false)
    }

    @Test func clearingsKeepOffTheRoad() {
        var rng = OSMRandom(seed: 3)
        let route = SegmentIndex(lines: [[P2(0, -500), P2(0, 500)]], cell: 50)
        var shapes: [OSMBuildings.Shape] = []
        for i in 0..<20 {
            for j in 0..<10 {
                let b = OSMWorld.Building(id: Int64(i * 10 + j), ring: Geo2.anticlockwise([P2(0, 0), P2(9, 0), P2(9, 9), P2(0, 9)].map { $0 + P2(Double(j) * 14 + 12, Double(i) * 14 - 140) }),
                                          tags: ["building": "house"])
                if let s = OSMBuildings.shape(b, feel: .temperate, landuse: nil, distance: 20, ground: { _ in nil }, rng: &rng) { shapes.append(s) }
            }
        }
        let clears = OSMBuild.clearings(shapes, route: route, limit: 8000)
        #expect(!clears.isEmpty)
        // None reaches the road's middle, and nearly every building's middle is in one (all of those by the road).
        #expect(clears.allSatisfy { abs($0.0.x) - $0.1 > 0.5 })
        let covered = shapes.filter { s in clears.contains { simd_distance($0.0, s.centre) <= $0.1 } }
        #expect(Double(covered.count) >= Double(shapes.count) * 0.85)
        #expect(shapes.filter { $0.centre.x < 50 }.allSatisfy { s in clears.contains { simd_distance($0.0, s.centre) <= $0.1 } })
        // Coarse away from the road: fewer circles than buildings.
        #expect(clears.count < shapes.count)
    }
}

/// What stands beside the road: walls, hedges and car parks.
struct OSMRoadsideTests {
    /// A straight road north, 600 m of it.
    let route = SegmentIndex(lines: [[P2(0, -300), P2(0, 300)]], cell: 50)

    func line(_ kind: String, _ pts: [P2], _ tags: [String: String] = [:]) -> OSMWorld.Line { .init(id: 1, kind: kind, pts: pts, tags: tags) }

    @Test func aWallThatHugsTheRoadStandsAtTheVerge() throws {
        // 3 m from the middle of a real lane: inside the road as Bikar draws it.
        let lane = OSMRoads.Ribbon(kind: "unclassified", material: "drape-osm-road", width: 5.2, lift: 0.14, pts: [P2(0, 50), P2(120, 50)])
        let runs = OSMBarriers.runs([line("wall", [P2(3, -100), P2(3, 100)], ["height": "1.4"])], route: route, ribbons: [lane]) { _ in false }
        #expect(runs.count == 2, "it opens for the lane")
        #expect(runs.allSatisfy { !$0.hedge && $0.height == 1.4 && $0.pts.allSatisfy { abs($0.x - OSMBarriers.verge) < 0.01 } })
        #expect(runs.flatMap(\.pts).allSatisfy { abs($0.y - 50) >= 2.6 })
        // One across the road leaves the road open; one far off isn't brought in; one through a house stops at it.
        let over = OSMBarriers.runs([line("hedge", [P2(-40, 0), P2(40, 0)])], route: route, ribbons: []) { _ in false }
        #expect(over.count == 2 && over.flatMap(\.pts).allSatisfy { abs($0.x) >= OSMBarriers.verge - 0.01 })
        #expect(OSMBarriers.runs([line("hedge", [P2(90, -50), P2(90, 50)])], route: route, ribbons: []) { _ in false }.isEmpty)
        let house = OSMBarriers.runs([line("wall", [P2(20, -50), P2(20, 50)])], route: route, ribbons: []) { abs($0.y) < 8 }
        #expect(house.count == 2 && house.flatMap(\.pts).allSatisfy { abs($0.y) >= 8 })
        // It keeps Bikar's own off its verge, never off the road.
        let clears = OSMBarriers.clearings(runs, route: route, limit: 500)
        #expect(!clears.isEmpty && clears.allSatisfy { abs($0.0.x) - $0.1 > 3 })
    }

    @Test func wallsAndHedgesReadBack() throws {
        let runs = OSMBarriers.runs([line("wall", [P2(12, -30), P2(12, 0), P2(30, 20)]), line("hedge", [P2(-12, -30), P2(-12, 30)])], route: route, ribbons: []) { _ in false }
        var obj = OBJText(), part = 0
        var walls = OSMBarriers.Mesh(), hedges = OSMBarriers.Mesh(), leaves: [OSMBarriers.Leaves] = []
        for r in runs { OSMBarriers.draw(r, origin: .zero, route: route, far: false, part: &part, walls: &walls, hedges: &hedges, leaves: &leaves) }
        obj.part("walls")
        obj.mesh(OSMBarriers.wall, positions: walls.positions, colours: walls.colours, uvs: [], triangles: walls.triangles)
        obj.mesh(OSMBarriers.hedge, positions: hedges.positions, colours: hedges.colours, uvs: [], triangles: hedges.triangles)
        for l in leaves { l.write(&obj, origin: .zero) }
        let model = try OBJModel.read(obj.data)
        #expect(model.triangles == obj.triangles && obj.triangles <= runs.reduce(0) { $0 + OSMBarriers.triangles($1, far: false) })
        #expect(!leaves.isEmpty && model.parts.count == leaves.count + 1)
        // The wall's faces look outward: up on top, away from its line on each side.
        for k in stride(from: 0, to: walls.triangles.count, by: 3) {
            let p = (0..<3).map { walls.positions[walls.triangles[k + $0]] }
            let n = simd_cross(p[1] - p[0], p[2] - p[0]), c = (p[0] + p[1] + p[2]) / 3
            // (Its ends' faces are upright.)
            if p.allSatisfy({ $0.y > 0.95 }), abs(n.y) > 1e-9 { #expect(n.y > 0) }
            if c.z < -3, c.z > -27, abs(n.x) > abs(n.y) { #expect((n.x > 0) == (c.x > 12)) }
        }
    }

    @Test func carParksKeepOffTheRoad() throws {
        // A yard that OpenStreetMap draws right up to the road's middle, and a lay-by.
        let yard = OSMWorld.Building(id: 7, ring: [P2(0, -30), P2(60, -30), P2(60, 30), P2(0, 30)], tags: ["amenity": "parking", "surface": "asphalt"])
        let layby = OSMWorld.Building(id: 8, ring: [P2(-10, -40), P2(-6, -40), P2(-6, 40), P2(-10, 40)], tags: ["amenity": "parking", "surface": "gravel"])
        let lots = OSMParking.lots([yard, layby], route: route, ribbons: [], reach: 260) { _ in false }
        #expect(lots.count == 2)
        let big = try #require(lots.first { !$0.gravel }), small = try #require(lots.first { $0.gravel })
        #expect(big.bays.count > 30 && big.bays.contains(where: \.car) && big.bays.contains { !$0.car })
        for b in big.bays + small.bays { #expect(abs(b.centre.x) >= 7.9) }
        for (i, a) in big.bays.enumerated() { for b in big.bays[(i + 1)...] { #expect(simd_distance(a.centre, b.centre) > 2.3) } }
        var m = OSMBarriers.Mesh()
        OSMParking.draw(big, origin: .zero, lo: P2(-100, -100), hi: P2(100, 100), route: route, into: &m)
        #expect(m.positions.allSatisfy { $0.x >= OSMParking.edge - 0.01 })
        // One across the foot of a cliff keeps to its level part, and its cars too.
        let cliff: (P2) -> Double? = { max($0.x - 40, 0) * 2 }
        let half = try #require(OSMParking.lots([yard], route: route, ribbons: [], reach: 260, ground: cliff) { _ in false }.first)
        #expect(!half.bays.isEmpty && half.bays.allSatisfy { $0.centre.x < 40 })
        var low = OSMBarriers.Mesh()
        OSMParking.draw(half, origin: .zero, lo: P2(-100, -100), hi: P2(100, 100), route: route, ground: cliff, into: &low)
        #expect(!low.positions.isEmpty && low.positions.allSatisfy { $0.x <= 42 })
        #expect(OSMParking.lots([yard], route: route, ribbons: [], reach: 260, ground: { $0.y }) { _ in false }.isEmpty)
        // Whole, but for the road's half: its faces add up to it and look up.
        var area = 0.0
        for k in stride(from: 0, to: m.triangles.count, by: 3) {
            let p = (0..<3).map { m.positions[m.triangles[k + $0]] }
            let up = simd_cross(p[1] - p[0], p[2] - p[0]).y / 2
            #expect(up > 0)
            area += up
        }
        #expect(abs(area - 60 * (60 - OSMParking.edge)) < 1)
        // Not a building's own car park, nor one underground.
        #expect(!OSMParking.isCarPark(["amenity": "parking", "parking": "multi-storey"]) && OSMParking.isCarPark(["amenity": "parking", "parking": "layby"]))
        for far in [false, true] {
            let car = try OBJModel.read(OSMParking.carModel(far: far))
            #expect(car.triangles < (far ? 120 : 420))
        }
    }
}

struct OSMWaterTests {
    @Test func theRiverByTheRoadIsWhole() throws {
        var w = OSMWorld()
        func river(_ name: String, _ pts: [P2]) -> OSMWorld.Line { .init(id: 1, kind: "river", pts: pts, tags: ["name": name, "width": "9"]) }
        // Three ways of one river, one drawn backwards, and a longer one out of sight.
        w.waterways = [river("Mole", [P2(100, 0), P2(120, 400)]), river("Mole", [P2(90, -900), P2(120, -400)].reversed()),
                       river("Mole", [P2(120, -400), P2(100, 0)]), river("Wey", [P2(1500, -2000), P2(1500, 2000)])]
        let route = SegmentIndex(lines: [[P2(0, -1000), P2(0, 1000)]], cell: 50)
        let r = try #require(OSMWater.river(w, route: route, box: (P2(-2000, -2000), P2(2000, 2000))))
        #expect(r.name == "Mole" && r.width == 9)
        #expect(abs(Geo2.length(r.points) - 1302) < 5)
        #expect(OSMWater.river(OSMWorld(), route: route, box: (P2(-2000, -2000), P2(2000, 2000))) == nil)
    }

    /// A coast drawn west to east with the land to its left (north): the land closes round the box's northern half.
    @Test func coastClosesRoundTheBox() {
        var w = OSMWorld()
        w.coastline = [[P2(-2000, 10), P2(-500, 0), P2(500, 20), P2(2000, 0)]]
        let route = [P2(-300, -400), P2(300, -400), P2(300, -100), P2(-300, -100)]
        let lands = OSMWater.coasts(w, rect: (P2(-1000, -1000), P2(1000, 1000)), routes: [route])
        #expect(lands.count == 1)
        #expect(Geo2.contains(lands[0], P2(0, -500)) && !Geo2.contains(lands[0], P2(0, 500)))
        // The same coast the other way round puts the land to the south, and the route at sea: no coasts at all.
        w.coastline = [w.coastline[0].reversed()]
        #expect(OSMWater.coasts(w, rect: (P2(-1000, -1000), P2(1000, 1000)), routes: [route]).isEmpty)
        // An island inside the box.
        let ring = Geo2.anticlockwise([P2(-600, -600), P2(600, -600), P2(600, 600), P2(-600, 600)])
        w.coastline = [ring + [ring[0]]]
        let island = OSMWater.coasts(w, rect: (P2(-1000, -1000), P2(1000, 1000)), routes: [route])
        #expect(island.count == 1 && abs(Geo2.area(island[0]) - 1_440_000) < 1)
    }

    @Test func lakesKeepOffTheRoad() {
        var w = OSMWorld()
        // A pond whose edge comes to 5 m from the road.
        let pond = Geo2.anticlockwise([P2(5, -60), P2(80, -60), P2(80, 60), P2(5, 60)])
        w.areas = [OSMWorld.Area(id: 1, kind: .water, outers: [pond], holes: [], tags: ["natural": "water", "name": "Mill Pond"])]
        let road = [P2(0, -500), P2(0, 500)]
        let lakes = OSMWater.lakes(w, route: SegmentIndex(lines: [road], cell: 50), routes: [road], box: (P2(-1000, -1000), P2(1000, 1000)),
                                   ground: { _ in 40 })
        #expect(lakes.count == 1)
        #expect(lakes[0].points.allSatisfy { abs($0.x) >= 15 })
        #expect(lakes[0].level == 38.5 && lakes[0].name == "Mill Pond")
    }
}

/// The test bundle, for its fixtures.
final class OSMFixtures {}

/// A whole map from real Overpass replies (a loop round Ludlow's centre, kept in Fixtures/): every layer made, merged
/// into a map, and the map passes the check with room to spare.
struct OSMSceneryTests {
    /// A fixture from the test bundle's resources (or, failing that, beside this file).
    static func fixture(_ name: String) throws -> OSMData {
        let base = (name as NSString).deletingPathExtension
        let bundle = Bundle(for: OSMFixtures.self)
        let url = bundle.url(forResource: base, withExtension: "json")
            ?? bundle.url(forResource: base, withExtension: "json", subdirectory: "Fixtures")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
        return try OSMData.read(Data(contentsOf: url))
    }

    @Test func sceneryMakesAMapThatChecks() throws {
        var near = try Self.fixture("osm-ludlow-near.json"), cover = try Self.fixture("osm-ludlow-cover.json")
        let origin = SIMD2(52.3672, -2.7186)
        let geo = OSMGeo(origin: origin)
        // The loop: Corve Street, Old Street, Broad Street and back (control points in the map's metres).
        let control = [SIMD2(52.3706, -2.7197), SIMD2(52.3690, -2.7160), SIMD2(52.3660, -2.7150), SIMD2(52.3640, -2.7185),
                       SIMD2(52.3655, -2.7230), SIMD2(52.3685, -2.7225)].map { geo.metres($0) }
        let boxOrigin = SIMD2(-1100.0, -1100.0), size = 2200.0
        func map(_ legs: [JSONValue], _ world: [String: JSONValue]) -> Data {
            var w = world
            w["box"] = .object(["origin": .pt(boxOrigin), "size": .number(size)])
            w["geo"] = .object(["origin": .pt(origin)])
            return JSONValue.object(["format": .number(2), "id": .string("osm-test"), "name": .string("OSM Test"), "version": .number(1),
                                     "author": .object(["name": .string("Tester")]), "license": .string(OSMScenery.license),
                                     "credits": .string(OSMScenery.credit), "world": .object(w),
                                     "routes": .array([.object(["id": .string("loop"), "name": .string("Loop"), "points": .pts(control), "legs": .array(legs)])])]).prettyData
        }
        var warnings: [MapIssue] = []
        let first = try MapFile(data: map([.object(["length": .number(1000), "grade": .number(0)])], [:]), warnings: &warnings)
        let poly = first.designs()[0].polyline()
        let drawn = poly.pts.map { $0 * size + boxOrigin }
        let lap = ((poly.cum.last ?? 0) * size / 10).rounded() * 10
        let req = OSMScenery.Request(name: "Ludlow", routeNames: ["Loop"], geo: origin, box: first.world.box, routes: [drawn],
                                     ground: { _ in 80 }, cache: nil,
                                     worldOrigin: boxOrigin + poly.pts.reduce(.zero, +) / Double(poly.pts.count) * size, reach: 200)
        // A car park by the road, and a wall and a hedge along it, which these replies haven't got.
        func way(_ id: Int, _ pts: [P2], _ tags: String) -> String {
            let g = pts.map { geo.latLon($0) }.map { "{\"lat\":\($0.x),\"lon\":\($0.y)}" }.joined(separator: ",")
            let n = pts.indices.map { "\(id * 100 + ($0 == pts.count - 1 && pts.first == pts.last ? 0 : $0))" }.joined(separator: ",")
            return "{\"type\":\"way\",\"id\":\(id),\"nodes\":[\(n)],\"geometry\":[\(g)],\"tags\":{\(tags)}}"
        }
        let mid = drawn[drawn.count / 3], next = drawn[drawn.count / 3 + 1], t = simd_normalize(next - mid), out = P2(t.y, -t.x)
        let ring = [P2(-25, 3), P2(25, 3), P2(25, 40), P2(-25, 40), P2(-25, 3)].map { mid + t * $0.x + out * $0.y }
        let line = [P2(-40, -4), P2(40, -4)].map { mid + t * $0.x + out * $0.y }, hedge = [P2(-40, -20), P2(40, -20)].map { mid + t * $0.x + out * $0.y }
        let extra = "{\"elements\":[" + [way(9_001, ring, "\"amenity\":\"parking\",\"surface\":\"asphalt\""), way(9_002, line, "\"barrier\":\"wall\""),
                                         way(9_003, hedge, "\"barrier\":\"hedge\",\"height\":\"2\"")].joined(separator: ",") + "]}"
        near.merge(try OSMData.read(Data(extra.utf8)))
        let s = try OSMScenery.make(req, near: near, cover: cover)
        #expect(s.notes.contains("A car park"))
        #expect(s.files.keys.contains { $0.hasPrefix("models/osm-") && $0.hasSuffix(".far.obj") })
        #expect(s.files["props.json"] != nil && s.files["materials.json"] != nil && s.files["chart.png"] != nil && s.files["chart.json"] != nil)
        #expect(!s.regions.isEmpty && s.followRegions)
        #expect(s.notes.first?.contains("buildings") == true)

        var world: [String: JSONValue] = ["followRegions": .bool(true)]
        world["regions"] = .array(s.regions.map { .object(["name": .string($0.name), "biome": .string($0.biome), "centre": .pt($0.centre), "radius": .number($0.radius)]) })
        if !s.lakes.isEmpty { world["terrain"] = .object(["lakes": .array(s.lakes.map { .object(["points": .pts($0.points), "level": .number($0.level)]) })]) }
        var legs: [JSONValue] = []
        var left = lap
        while left > 0.5 { let l = min(500, left); legs.append(.object(["length": .number(l), "grade": .number(0)])); left -= l }
        var files = s.files
        files["map.json"] = map(legs, world)
        let report = MapValidation.check(wad: MapWad(files: files))
        #expect(report.errors.isEmpty, "\(report.errors.map { "\($0.path): \($0.message)" })")
        #expect(report.modelFamilies <= 100)
        #expect(report.triangles.values.allSatisfy { $0 <= 50_000 } && report.farTriangles.values.allSatisfy { $0 <= 5_000 })
        #expect(files["models/osm-car.obj"] != nil && files.keys.contains { $0.hasPrefix("scenes/osm-cars-") })
        #expect(files.contains { $0.key.hasPrefix("models/osm-") && $0.value.range(of: Data("usemtl drape-osm-wall\n".utf8)) != nil })
        // Nothing of OpenStreetMap's on the ride's own road.
        let road = SegmentIndex(lines: [drawn], cell: 50, closed: true)
        let props = try MapProps.read(files["props.json"]!)
        for p in props.props {
            guard case .at(let at) = p.place, case .model(let m) = p.thing, m.hasPrefix("base:") else { continue }
            #expect(road.distance(at, within: 10) >= 6.5)
        }
    }
}
