import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A shop on a street corner is one shop: the same name, colours, trade and window on both its sides, its fascia level
/// round it (`CityBuild.ShopLine`, `NamedShops`).
@Suite(.serialized)
struct CornerShopTests {
    typealias Build = Landmarks.CityBuild

    private static func world(_ map: String) -> WorldModel {
        WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: map), ftp: 250, mass: 87), choice: SceneryChoice())
    }

    /// Where a corner is, for its picture: the way along the course and how far off.
    private static func spot(_ w: WorldModel, _ p: SIMD2<Float>) -> String {
        w.index.nearest(p, within: 60).map { String(format: "%.0f m, %.0f m off", $0.s, $0.dist) } ?? "out of sight"
    }

    /// Two bays of one wall and the next, as they're laid.
    private static func meet(_ fronts: [CityFacades.Front]) -> [(CityFacades.Front, CityFacades.Front)] {
        fronts.flatMap { f in fronts.compactMap { g in
            let turn = atan2(f.out.x * g.out.y - f.out.y * g.out.x, simd_dot(f.out, g.out))
            return simd_distance(f.b, g.a) < 0.1 && turn > 0.45 && turn < 2.7 ? (f, g) : nil
        } }
    }

    /// Every corner of London's blocks whose two walls have shop fronts shows one painted shop, and every named shop at a
    /// corner is on both its sides, on every course.
    @Test(arguments: ["london", "clapham", "hydepark", "regents", "city"]) func londonsCornersAreOneShop(_ map: String) throws {
        let w = Self.world(map), city = try #require(w.city), site = try #require(Landmarks.Site.make(w)), look = site.look
        let floors = Build.GroundFloors(w, city, look), shops = Build.NamedShops(floors)
        var painted = 0, apart = 0, cuts = 0, picks: [String] = []
        for i in city.buildings.indices where floors.of(city.buildings[i], city.buildings[i].ring) != nil {
            let (ring, floor) = shops.line(i)
            guard let line = floor?.line, !line.corners.isEmpty else { continue }
            let h = Build.hash(Build.centroid(ring))
            for c in line.corners {
                let a = try #require(line.bays.last { $0.edge == c.before }), b = try #require(line.bays.first { $0.edge == c.after })
                let la = try #require(line.parts[SIMD2(a.edge, a.part)]?.look), lb = try #require(line.parts[SIMD2(b.edge, b.part)]?.look)
                #expect(la.key == lb.key, "one kind of front round a corner")
                guard la.byBay else { continue }
                painted += 1
                cuts += c.cut.isEmpty ? 0 : 1
                #expect(Build.trade(a.unit, on: la) == Build.trade(b.unit, on: lb) && a.unit == b.unit, "\(map): \(Self.spot(w, c.at))")
                #expect(a.ground != nil && a.ground == b.ground && a.head == b.head)
                #expect(c.cut.allSatisfy { line.cuts[$0] != nil })
                // (As each wall once picked for itself.)
                let was = (Int(h >> 7) + a.edge * 5 + line.bays.filter { $0.edge == a.edge }.count - 1) % la.sheet, next = (Int(h >> 7) + b.edge * 5) % la.sheet
                if was != next { apart += 1 }
            }
        }
        // The names: what hangs over the end of one wall hangs over the end of the next.
        let names = Landmarks.StreetDetail.names(w, site, city).filter { $0.shop != nil }
        let byShop = Dictionary(grouping: names) { $0.shop! }
        var named = 0, one = 0
        for p in shops.places({ w.index.nearest($0.at, within: 110) != nil }) where p.corner {
            named += 1
            let signs = byShop[p.shop.at] ?? []
            guard let first = signs.first else { continue }
            #expect(signs.allSatisfy { $0.tile == first.tile && abs($0.a.y - first.a.y) < 0.001 && abs($0.c.y - first.c.y) < 0.001 }, "\(p.shop.name)")
            guard signs.count > 1 else { print("[corners] \(map): \(p.shop.name) has one side up, \(p.faces)"); continue }
            one += 1
            if let hit = w.index.nearest(p.shop.at, within: 30) { picks.append(String(format: "%.0f:%@ (%.0f m)", hit.s, p.shop.name, hit.dist)) }
        }
        // Nothing painted or named shares the end of a wall with another shop's sign round the corner from it.
        for (s, list) in byShop { for q in list {
            let left = SIMD2(q.a.x, q.a.z)
            for (o, more) in byShop where o != s { for r in more where simd_distance(SIMD2(r.b.x, r.b.z), left) < 0.8 {
                let u = SIMD2(q.b.x - q.a.x, q.b.z - q.a.z), v = SIMD2(r.b.x - r.a.x, r.b.z - r.a.z), turn = atan2(u.x * v.y - u.y * v.x, simd_dot(u, v))
                #expect(abs(turn) < 0.42 || turn < 0, "\(map): \(q.tile.name) and \(r.tile.name) either side of a corner, \(Self.spot(w, left))")
            } }
        } }
        print("[corners] \(map): \(painted) painted (\(cuts) cut off), \(apart) were two shops; \(named) named, \(one) with both sides up; \(shops.crowded) shops without room")
        print("[corners] \(map) named at \(picks.sorted().prefix(60).joined(separator: ", "))")
    }

    /// The walls as they're drawn, in the towns: wherever two shop fronts meet at a corner they're one shop.
    @Test(arguments: ["harbour", "terrace"]) func aTownsCornersAreOneShop(_ map: String) throws {
        let w = Self.world(map)
        var n = 0, fronts = 0, picks: [String] = []
        for job in RouteDressing.jobs(w) {
            let ch = RouteDressing.buildChunk(w, job, units: .metric, record: true)
            fronts += ch.fronts.count
            for (f, g) in Self.meet(ch.fronts) {
                n += 1
                #expect(f.bay == g.bay && f.shop == g.shop && f.unit == g.unit && f.ground == g.ground && f.head == g.head, "\(map): \(Self.spot(w, f.b))")
                if let hit = w.index.nearest(f.b, within: 25) { picks.append(String(format: "%.0f (%.0f m)", hit.s, hit.dist)) }
            }
        }
        #expect(fronts > 50)
        print("[corners] \(map): \(n) corners of \(fronts) bays at \(picks.prefix(150).joined(separator: ", "))")
    }

    /// A made-up block with a cut-off corner on a slope: one shop round it, level, its fascia across the cut, and the shops
    /// after it all different from their neighbours.
    @Test func aCutOffCornerIsOneShop() throws {
        let look = try #require(MapKits.city("london")), front = try #require(look.facade("shopfront"))
        let ring: [SIMD2<Float>] = [[0, 0], [22, 0], [24, 2], [24, 24], [0, 24]]
        let floor = Build.GroundFloor(look: front, height: front.storey) { a, b in (a.y == 0 && b.y == 0) || (a.x == 24 && b.x == 24) }
        for h: UInt32 in [0, 77_777, 0x3b0000, 4_000_000_123] {
            var kit = Landmarks.Kit()
            Build.walls(&kit, ring, y0: -1, y1: 19, windows: true, tint: .one, hash: h, sill: { max($0.x, $1.x) / 48 + max($0.y, $1.y) / 40 }, floor: floor)
            #expect(kit.fronts.count == 8)
            let a = kit.fronts[3], b = kit.fronts[4]
            #expect(a.bay == b.bay && a.unit == b.unit && a.ground == b.ground && a.head == b.head)
            for (p, q) in zip(kit.fronts, kit.fronts.dropFirst()) where p.unit != q.unit { #expect(p.bay != q.bay) }
            // Across the cut: its window, and its fascia up to the same head.
            let m = try #require(kit.textured[front.key])
            let across = m.positions.filter { $0.x > 21.99 && $0.z < 2.01 && abs($0.x - $0.z - 22) < 0.01 }
            #expect(across.contains { abs($0.y - a.head) < 0.001 } && across.contains { abs($0.y - a.ground) < 0.001 })
        }
    }

    /// A building's corners are the outsides of it alone, sharp or cut off: not a doorway's, nor where one side has no street.
    @Test func cornersAreOutsideCorners() {
        let ell: [SIMD2<Float>] = [[0, 0], [40, 0], [40, 10], [20, 10], [20, 30], [0, 30]]
        #expect(Build.corners(ell, on: Array(repeating: true, count: 6)).map(\.before) == [0, 1, 3, 4, 5])
        #expect(Build.corners(ell, on: [true, false, false, false, false, false]).isEmpty)
        let round: [SIMD2<Float>] = [[0, 0], [20, 0], [21.5, 0.4], [22.6, 1.5], [23, 3], [23, 20], [0, 20]]
        let c = Build.corners(round, on: [true, false, false, false, true, false, false])
        #expect(c.count == 1 && c[0].cut == [1, 2, 3])
    }
}
