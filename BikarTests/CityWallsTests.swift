import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A city's blocks as whole buildings: podiums with ground floors, stepped towers in one shade, the shops' signs over the
/// boards painted on their fronts, and what's on the flat roofs.
struct CityWallsTests {
    private static func world(_ map: String) -> WorldModel {
        WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: map), ftp: 250, mass: 87), choice: SceneryChoice())
    }
    private static let city = world("city")
    private static let london = world("london")

    private static func block(_ ring: [SIMD2<Float>], _ height: Float, style: Int = 2) -> CityWorld.Building {
        CityWorld.Building(ring: ring, height: height, minHeight: 0, style: style, hipped: false, name: nil, kind: 0)
    }

    /// A named shop's fascia covers the whole of the board painted on its bay, however tall the ground floor is drawn.
    @Test(arguments: [Float(6), 9, 11.3, 17, 23.5]) func aShopsSignCoversThePaintedBoard(_ height: Float) throws {
        typealias Build = Landmarks.CityBuild
        let w = Self.city, look = try #require(MapKits.city("london"))
        let front = try #require(look.facade("shopfront")), sign = try #require(front.sign)
        // Wherever it is on the map, the block is built and measured on the same drawn ground.
        let p = w.route.main.position(900) + SIMD2(60, 60)
        let ring: [SIMD2<Float>] = [p, p + SIMD2(22, 0), p + SIMD2(22, 14), p + SIMD2(0, 14)]
        let floor = Build.GroundFloor(look: front, height: front.storey) { a, b in a == ring[0] && b == ring[1] }
        let drawn = Build.DrawnGround(w), ground = drawn.along(ring), b = Self.block(ring, height)
        var kit = Landmarks.Kit()
        Build.building(&kit, b, ring: ring, gmin: ground.low - Build.footing + 0.4, gmax: ground.high, hash: 0, sill: { drawn.along($0, $1).high }, floor: floor, look: look)
        let shop = try #require(kit.textured[front.key])
        let on = [true, false, false, false], line = Build.shopLine(ring, on: on, sections: ring.indices.map { [Build.Section(ring[$0], ring[($0 + 1) % 4])] }, floor: floor, hash: 0,
                                                                  y0: ground.low - Build.footing, y1: ground.high + height, storey: { _ in
            Build.rowHeight(b, look.n("windows.storey"), top: ground.high + height, ground: ground.high, floor: floor)
        }) { drawn.along($0, $1).high }
        let boards = line.bays.compactMap { Build.board(line, $0, floor, y0: ground.low - Build.footing, y1: ground.high + height, storey: Build.rowHeight(b, look.n("windows.storey"), top: ground.high + height, ground: ground.high, floor: floor), sill: { drawn.along($0, $1).high }) }
        #expect(boards.count == 4)
        let board = (low: try #require(boards.map(\.low).min()), high: try #require(boards.map(\.high).max()))
        for i in stride(from: 0, to: shop.positions.count, by: 4) {
            let foot = shop.positions[i].y, head = shop.positions[i + 2].y
            #expect(head - sign.x * (head - foot) <= board.high + 0.002 && head - sign.y * (head - foot) >= board.low - 0.002)
        }
        let y0 = ground.low
        let fascia = Build.ShopSigns.fascia(board, over: y0, plate: 0.5)
        #expect(y0 + fascia.top < board.low && y0 + fascia.top + fascia.high > board.high && fascia.high >= 0.5)
        #expect(Build.ShopSigns.fascia(nil, over: y0, plate: 0.5).top == 2.62)
    }

    /// Windows over a ground floor are never squashed into what's left: a podium has none there.
    @Test func aPodiumsWindowsArentSquashed() throws {
        typealias Build = Landmarks.CityBuild
        let look = try #require(MapKits.city("london")), front = try #require(look.facade("shopfront"))
        let ring: [SIMD2<Float>] = [[0, 0], [30, 0], [30, 20], [0, 20]]
        let floor = Build.GroundFloor(look: front, height: front.storey) { _, _ in true }
        for h: Float in [6, 7, 8, 12, 20] {
            let storey = Build.rowHeight(Self.block(ring, h), 3, top: h, ground: 0, floor: floor)
            #expect(storey > 2.2 && storey < 4.2, "\(h) m: storeys of \(storey) m")
        }
        #expect(Build.rowHeight(Self.block(ring, 6), 3, top: 6, ground: 0, floor: floor) == 3)
    }

    /// The podiums under towers beside the road have ground floors, and every tier of a tower the podium's shade.
    @Test func podiumsHaveGroundFloorsAndTowersOneShade() throws {
        let w = Self.london, city = try #require(w.city), site = try #require(Landmarks.Site.make(w))
        let floors = Landmarks.CityBuild.GroundFloors(w, city, site.look)
        var a = 0, b = 0, c = 0
        let standing = Landmarks.CityBuild.standing(w, site, city, clip: nil, drawn: Landmarks.CityBuild.DrawnGround(w), inLandmark: &a, inRect: &b, grounded: &c)
        let podiums = standing.filter { $0.carries && $0.building.minHeight < 0.5 && $0.building.height < 9 }
        let fronted = podiums.filter { floors.of($0.building, $0.ring) != nil }
        #expect(fronted.count >= 8, "\(fronted.count) of \(podiums.count) podiums with a ground floor")
        #expect(fronted.allSatisfy { !$0.building.period })
        let middles = Set(standing.filter { $0.building.minHeight < 0.5 }.map(\.centre))
        let on = standing.compactMap(\.on)
        #expect(on.count > 50 && on.allSatisfy { middles.contains($0) })
    }

    /// The block over Cannon Street's station stands on the street, and hides where its tracks start.
    @Test func theStationsBlockStands() throws {
        let w = Self.city, city = try #require(w.city), site = try #require(Landmarks.Site.make(w))
        var a = 0, b = 0, c = 0
        let standing = Landmarks.CityBuild.standing(w, site, city, clip: nil, drawn: Landmarks.CityBuild.DrawnGround(w), inLandmark: &a, inRect: &b, grounded: &c)
        let near = standing.filter { $0.building.height == 35 && abs(GroundPolygon($0.ring).area) > 5000 && abs(GroundPolygon($0.ring).area) < 6500 }
        let hidden = near.map { s -> Int in
            let block = GroundPolygon(s.ring)
            return city.rails.filter { r in [r.line.first, r.line.last].compactMap { $0 }.contains { block.contains($0) } }.count
        }
        #expect((hidden.max() ?? 0) >= 5, "tracks that start inside it: \(hidden)")
    }

    /// A big flat roof's plant stands inside it, clear of its edges; a small roof and a courtyard's thin wings have none.
    @Test func roofPlantKeepsInside() throws {
        let look = try #require(MapKits.city("london")), edge = look.n("plant.edge")
        let wide: [SIMD2<Float>] = [[0, 0], [50, 0], [50, 26], [0, 26]]
        let ell: [SIMD2<Float>] = [[0, 0], [60, 0], [60, 20], [24, 20], [24, 60], [0, 60]]
        for ring in [wide, ell] {
            let poly = GroundPolygon(ring)
            for h: UInt32 in [0, 77_777, 0x3b0000, 4_000_000_123] {
                let (boxes, _) = Landmarks.CityBuild.plantBoxes(ring, hash: h, look)
                #expect((1...3).contains(boxes.count))
                for b in boxes {
                    #expect(poly.contains(b.centre) && poly.edgeDistance(b.centre) > edge * 0.8)
                    #expect(b.height > 0.5 && b.height < 4 && b.half.x <= 8)
                }
            }
        }
        #expect(Landmarks.CityBuild.plantBoxes([[0, 0], [18, 0], [18, 18], [0, 18]], hash: 1, look).boxes.isEmpty)
        #expect(Landmarks.CityBuild.plantBoxes([[0, 0], [90, 0], [90, 7], [0, 7]], hash: 1, look).boxes.isEmpty)
    }

    /// A rounded corner drawn as many short edges keeps its windows, running on from edge to edge; a lone return has none.
    @Test func aCurvedWallHasWindows() throws {
        typealias Build = Landmarks.CityBuild
        let look = try #require(MapKits.city("london")), facade = try #require(look.facade("windows-stone"))
        let bend: [SIMD2<Float>] = (0...16).map { let a = Float($0) / 16 * .pi / 2; return SIMD2(20 + 8 * sin(a), 8 - 8 * cos(a)) }
        let ring = [SIMD2<Float>(0, 0)] + bend + [SIMD2(28, 20), SIMD2(0, 20)]
        let curve = Build.curves(ring, bay: facade.bay)
        #expect(curve.count == 16)
        #expect(Build.curves([[0, 0], [20, 0], [20, 1], [21, 1], [21, 20], [0, 20]], bay: facade.bay).isEmpty)
        // Pilasters along a wall go, and the wall is one; the curve and a plain block stay as they were.
        let pilasters: [SIMD2<Float>] = (0..<8).flatMap { k in let x = Float(k) * 2; return [SIMD2(x, 0), SIMD2(x, -0.3), SIMD2(x + 0.8, -0.3), SIMD2(x + 0.8, 0)] }
        let plain = Build.straightened(pilasters + [SIMD2(20, 0), SIMD2(20, 15), SIMD2(0, 15)])
        #expect(plain.count < 8 && abs(Build.signedArea(plain) - 300) < 6)
        #expect(Build.straightened(ring) == ring)
        var kit = Landmarks.Kit()
        Build.walls(&kit, ring, y0: 0, y1: 15, windows: true, tint: .one, hash: 5, bay: facade.bay, storey: 3, facade: facade)
        let m = try #require(kit.textured[facade.key])
        // Every edge of it has a pane, each beginning in the picture where the last ended.
        var ends: [SIMD2<Float>: Set<Float>] = [:]
        for i in m.positions.indices { ends[SIMD2(m.positions[i].x, m.positions[i].z), default: []].insert(m.uvs[i].x) }
        for p in bend.dropFirst().dropLast() { #expect((ends[p]?.count ?? 0) > 0) }
        for p in bend.dropFirst().dropLast() {
            let at = m.positions.indices.filter { m.positions[$0].x == p.x && m.positions[$0].z == p.y && m.positions[$0].y == 0 }.map { m.uvs[$0].x }
            #expect(at.count == 2 && abs((at.max() ?? 0) - (at.min() ?? 1)) < 0.001)
        }
    }

    /// The flat roofs come in the kit's greys, each building one.
    @Test func flatRoofsDiffer() throws {
        for map in ["london", "richmond"] {
            let look = try #require(MapKits.city(map))
            let greys = Set((0..<200).map { Landmarks.CityBuild.flatRoof(Noise.hash(Int32($0), 7, 4099), look) })
            #expect(greys.count == Int(look.n("roofs")), "\(map)")
            #expect(look.part("roof-plant") != nil)
        }
    }

    /// The Tower of London's walls are a castle's: merlons all along their tops, a kit's model each, and none on an office.
    @Test func aCastlesWallsHaveBattlements() throws {
        let look = try #require(MapKits.city("london")), castle = try #require(look.kit.styles.firstIndex { $0.battlements != nil })
        let every = Float(try #require(look.kit.styles[castle].battlements)), each = try #require(look.part("merlon")).parts.flatMap(\.pieces).reduce(0) { $0 + $1.mesh.indices.count / 3 }
        let ring: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(13, 0), SIMD2(13, 26), SIMD2(0, 26)]
        func tops(_ style: Int) -> MeshData {
            var kit = Landmarks.Kit(), b = Self.block(ring, 12)
            b.style = style
            Landmarks.CityBuild.battlements(&kit, b, ring, y: 12, hash: 1, look: look)
            return kit.props
        }
        #expect(tops(castle).indices.count / 3 == Int((78 / every).rounded()) * each)
        #expect(tops(castle).positions.allSatisfy { $0.x > -0.2 && $0.x < 13.2 && $0.z > -0.2 && $0.z < 26.2 && $0.y > 11 }, "on the walls, not off them")
        #expect(tops(2).indices.isEmpty)
        #expect(CityWallsTests.city.city!.buildings.filter { $0.style == castle }.count > 15)
    }
}
