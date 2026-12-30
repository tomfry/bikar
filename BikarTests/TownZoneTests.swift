import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Where a town's shops are: each trade in the zone it belongs to (villages.json's and city-kit.json's `zones`), and no
/// shop twice within sight.
@Suite(.serialized)
struct TownZoneTests {
    struct Seen {
        var at: SIMD2<Double>
        var out: SIMD2<Float>
        var name: String
        var trade: String?
        var village: String
        var road: Int
    }

    /// Every shop that opens along a course's roads through its towns, in the map's metres.
    static func shops(_ map: String) -> (w: WorldModel, seen: [Seen], houses: [SIMD2<Double>]) {
        let w = ClashTests.world(map, race: false)
        let roads = RouteDressing.roads(w)
        let jobs = RouteDressing.jobs(w).filter { job in
            stride(from: job.a, through: job.b, by: 30).contains { s in
                let p = roads[job.road].line.position(s)
                return w.village(at: p) != nil || w.dominant(w.biomeWeights(line: roads[job.road].id, s: s)) == .city
            }
        }
        let box = LockedBox<[Seen]>([]), built = LockedBox<[SIMD2<Double>]>([])
        let land = w.land
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            let found = (ch.shops ?? []).map { s in
                Seen(at: land.map { SIMD2<Double>((s.at - $0.origin) / $0.k) } ?? .zero, out: s.out, name: s.name, trade: s.trade,
                     village: w.village(at: s.at)?.village.name ?? "-", road: roads[jobs[i].road].id)
            }
            box.withLock { $0 += found }
            let houses = (ch.footprints ?? []).filter { $0.system == .village && $0.kind == "house" }.map { h in land.map { SIMD2<Double>((h.centre - $0.origin) / $0.k) } ?? .zero }
            built.withLock { $0 += houses }
            // No house on what the map keeps clear for its own: a garage's yard, a supermarket's car park.
            let on = (ch.footprints ?? []).filter { $0.system == .village && $0.kind == "house" && MapPlacements.keepsClear(w, $0) }
            #expect(on.isEmpty, "\(map): \(on.count) houses on a placement's ground, as at \(on.first.map { ClashTests.place(w, $0.centre) } ?? "")")
        }
        return (w, box.withLock { $0 }.sorted { ($0.at.x, $0.at.y) < ($1.at.x, $1.at.y) }, built.withLock { $0 })
    }

    /// Riding each town, every shop is of a trade its zone allows (a block's shops go by where its front meets the road, so
    /// a zone's edge can fall within a block), no name is over two of a village's shops, and none of a town's comes twice
    /// within sight along a pavement. The same shop is there from every course that rides by.
    @Test func everyShopIsInItsZone() throws {
        let folder = try #require(BuiltInPacks.pack("velora")), sight = 30.0
        var opened: [String: [Seen]] = [:], rows = 0, bays: [SIMD2<Int32>: Seen] = [:], met = (same: 0, all: 0)
        for design in folder.file.routes {
            let (w, seen, _) = Self.shops(design.id)
            guard let zones = HouseStyles.styles(w).zones, let kit = MapKits.city(w.design.dataFile)?.kit else { Issue.record("no zones on \(design.id)"); continue }
            func around(_ p: SIMD2<Double>) -> Set<String> {
                Set((0..<8).flatMap { k in [12.0, 24, 40].map { d in p + SIMD2(cos(Double(k) * .pi / 4), sin(Double(k) * .pi / 4)) * d } }.compactMap(zones.zone(at:)) + [zones.zone(at: p)].compactMap { $0 })
            }
            let blocks = seen.filter { $0.name.contains("#") }, houses = seen.filter { !$0.name.contains("#") }
            rows += blocks.count
            for s in blocks {
                let near = around(s.at), ok = kit.zones.filter { near.contains($0.name) }
                #expect(s.trade.map { t in ok.contains { $0.trades.contains(t) && s.name.contains($0.ground) } } ?? false, "\(design.id): \(s.trade ?? "no trade") (\(s.name)) at \(s.at) in \(near.sorted())")
            }
            for s in houses {
                let near = around(s.at)
                #expect(s.trade.map { t in near.contains { zones.kinds[$0]?.trades.contains(t) ?? false } } ?? false, "\(design.id): \(s.name) at \(s.at) in \(near.sorted())")
            }
            for (name, all) in Dictionary(grouping: houses, by: { $0.village + " " + $0.name }) {
                for s in all where simd_distance(s.at, all[0].at) > 30 { Issue.record("\(design.id): \(name) at \(all[0].at) and \(s.at)") }
                opened[name, default: []] += [all[0]]
            }
            // (Where two courses' blocks have a bay at the same spot; how the blocks are cut along a street is each course's own.)
            for s in blocks {
                let cell = SIMD2<Int32>(Int32(s.at.x.rounded()), Int32(s.at.y.rounded()))
                if let o = bays[cell] {
                    guard simd_distance(o.at, s.at) < 0.25, simd_dot(o.out, s.out) > 0.9 else { continue }
                    met.all += 1
                    if o.name == s.name { met.same += 1 }
                } else { bays[cell] = s }
            }
            // (A corner shop's two sides face different ways; the same pavement has the same shop neither next door nor within sight.)
            var twice = 0, next = 0
            for (i, s) in blocks.enumerated() {
                for o in blocks[(i + 1)...] {
                    if o.at.x - s.at.x > sight { break }
                    let v = o.at - s.at, d = simd_length(v)
                    guard o.name == s.name, d > 0.5, d < sight, simd_dot(o.out, s.out) > 0.9 else { continue }
                    if d <= 9 { next += 1 }
                    guard d > 9, abs(simd_dot(v, SIMD2<Double>(s.out))) < 6 else { continue }
                    twice += 1
                }
            }
            #expect(Double(next) <= 0.01 * Double(blocks.count), "\(design.id): \(next) of \(blocks.count) shops are next to their double")
            #expect(Double(twice) <= 0.01 * Double(blocks.count), "\(design.id): \(twice) of \(blocks.count) shops have their double within \(Int(sight)) m")
        }
        #expect(rows > 2_000)
        print("shop fronts at one spot on two courses: \(met.same) of \(met.all) the same")
        #expect(met.all > 500 && Double(met.same) > 0.9 * Double(met.all), "\(met.same) of \(met.all) shops are the same from two courses")
        for (name, all) in opened { for s in all where simd_distance(s.at, all[0].at) > 30 { Issue.record("\(name) moves from \(all[0].at) to \(s.at) between courses") } }
    }

    /// A village's street is a street of shops: Trefoglio's parade has most of its houses near the square open and fewer
    /// towards its ends, and the small villages have a handful each.
    @Test func villagesHaveTheirShops() {
        #expect(TownPlan.thinned(4, to: 6) == [0, 1, 2, 3])
        let some = TownPlan.thinned(60, to: 20)
        #expect(some.count == 20 && some.first == 0 && some.last == 59 && Set(some).count == 20 && some[9] < 18, "all of the middle, fewer further out")
        let (w, seen, _) = Self.shops("trefoil")
        let counts = Dictionary(grouping: seen, by: \.village).mapValues(\.count)
        for (village, least) in ["Trefoglio": 16, "San Vito": 7, "Pradella": 6, "Ronco": 5, "Cala Bianca": 6, "Corvo": 6, "Boathouse": 5, "Lago": 5] {
            #expect(counts[village, default: 0] >= least, "\(village) has \(counts[village, default: 0]) shops")
        }
        // Along the lap's first leg, by its high street's hundred metres.
        let land = w.land, street = seen.filter { $0.village == "Trefoglio" }.compactMap { s -> Double? in
            guard let land, let hit = w.index.nearest(land.origin + SIMD2<Float>(s.at) * land.k, within: 30), hit.line == -1 else { return nil }
            return Double(hit.s)
        }
        #expect(street.count { $0 > 250 && $0 < 700 } >= 13, "\(street.count) on the high street")
    }

    /// Every shop London's data names has a window of its own trade: a pub's behind the Perky Nel's name, never a chemist's
    /// shelves. Where a front is painted on the block itself, that's its trade's too if its sheet has one.
    @Test func londonsNamedShopsHaveTheirOwnWindows() throws {
        let w = ClashTests.world("clapham", race: false), city = try #require(w.city), look = try #require(Landmarks.Site.make(w)).look
        let pane = try #require(look.facade("shop-window")), kinds = CityKit.Zone.shopKinds
        let trades = Dictionary(look.palette("shop.window").map { ($0[0], Set($0.dropFirst())) }, uniquingKeysWith: { a, _ in a })
        for kind in kinds.indices {
            let glass = TownPlan.window(pane, of: kind, look)
            #expect(!glass.only.isEmpty, "\(kinds[kind]) has no window")
            #expect(glass.only.allSatisfy { trades[kinds[kind]]?.contains(glass.shops[$0].trade ?? "") ?? false })
        }
        let pub = try #require(city.detail?.shops.first { $0.name == "The Perky Nel" })
        #expect(kinds[pub.kind] == "pub")
        let glass = TownPlan.window(pane, of: pub.kind, look)
        #expect(glass.only.map { glass.shops[$0].trade } == ["pub"])
        typealias Build = Landmarks.CityBuild
        let shops = Build.NamedShops(Build.GroundFloors(w, city, look))
        var painted = 0, right = 0
        for i in city.buildings.indices {
            guard let line = shops.line(i).line?.line else { continue }
            for bay in line.bays {
                guard let l = line.parts[SIMD2(bay.edge, bay.part)]?.look, l.byBay, l.pick != nil, let shop = city.detail?.shops.first(where: { simd_distance($0.at, bay.unit.at) < 3 }) else { continue }
                let c = Build.trade(bay.unit, on: l)
                guard !TownPlan.windows(l, of: shop.kind, look).isEmpty else { continue }
                painted += 1
                if trades[kinds[shop.kind]]?.contains(l.shops[c].trade ?? "") ?? false { right += 1 }
            }
        }
        print("[zones] clapham: \(right) of \(painted) named shops' painted fronts are their trade's")
        #expect(painted > 0 && right == painted)
    }

    /// Every shop on every course, for the survey: `TEST_RUNNER_BIKAR_ZONES=<folder>`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_ZONES"] != nil)) func dump() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BIKAR_ZONES"]!)
        for design in try #require(BuiltInPacks.pack("velora")).file.routes {
            let (w, seen, houses) = Self.shops(design.id)
            guard !seen.isEmpty else { continue }
            var lines = seen.map { String(format: "S\t%.1f\t%.1f\t%.2f\t%.2f\t%@\t%@\t%@\t%d", $0.at.x, $0.at.y, $0.out.x, $0.out.y, $0.name, $0.trade ?? "-", $0.village, $0.road) }
            // Where the course runs, every 20 m, with which side the water's on.
            let land = try #require(w.land), main = w.route.main
            for s in stride(from: 0.0, to: main.length, by: 20) {
                let p = main.position(s), m = (p - land.origin) / land.k
                guard w.village(at: p) != nil || w.dominant(w.biomeWeights(line: -1, s: s)) == .city else { continue }
                let f = RouteDressing.roads(w)[0].frame(s)
                let l = w.shoreDistance(p - f.r * 45, limit: 80), r = w.shoreDistance(p + f.r * 45, limit: 80)
                lines.append(String(format: "R\t%.0f\t%.1f\t%.1f\t%.0f\t%.0f\t%@", s, m.x, m.y, l, r, w.village(at: p)?.village.name ?? "-"))
            }
            // Where each planned shop would be, and the houses.
            for p in TownPlan.planned(w) { let m = (p.at - land.origin) / land.k; lines.append(String(format: "P\t%.1f\t%.1f\t%@\t%@\t%@\t%@", m.x, m.y, p.zone, p.name, p.trade, p.village)) }
            for h in houses { lines.append(String(format: "H\t%.1f\t%.1f", h.x, h.y)) }
            try lines.joined(separator: "\n").write(to: folder.appendingPathComponent(design.id + ".tsv"), atomically: true, encoding: .utf8)
        }
    }
}
