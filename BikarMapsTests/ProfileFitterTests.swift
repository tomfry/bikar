import Foundation
import simd
import Testing
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The lap's profile from heights (legs, climbs, sprints), and the roads (the way back, their names).
struct ProfileFitterTests {
    /// A lap of `n` samples 10 m apart: flat, a climb of `rise` metres over `climb` samples, a top, the same way down.
    static func hill(n: Int = 800, climb: Int = 150, rise: Double = 60) -> [Double] {
        (0..<n).map { i in
            let a = 200, b = a + climb, c = b + 60, d = c + climb
            switch i {
            case ..<a: return 50
            case ..<b: return 50 + rise * Double(i - a) / Double(climb)
            case ..<c: return 50 + rise
            case ..<d: return 50 + rise - rise * Double(i - c) / Double(climb)
            default: return 50
            }
        }
    }

    @Test func fitsLegsThatCloseAndAddUp() {
        let h = Self.hill()
        let legs = ProfileFitter.finish(ProfileFitter.fit(h, step: 10), target: 8000)
        #expect(abs(legs.reduce(0) { $0 + $1.length } - 8000) < 0.01)
        #expect(abs(legs.reduce(0) { $0 + $1.grade / 100 * $1.length }) < 0.3)
        // The climb is 4%, as drawn.
        #expect(legs.contains { abs($0.grade - 4) < 0.2 && $0.length > 1000 })
        let climbs = ProfileFitter.climbs(legs)
        #expect(climbs.count == 1)
        #expect(abs(climbs[0].rise - 60) < 2)
    }

    @Test func keepsEverySlopeUnderTheLimit() {
        // 30 m up in 100 m: far too steep.
        var h = [Double](repeating: 0, count: 300)
        for i in 100..<110 { h[i] = Double(i - 100) * 3 }
        for i in 110..<300 { h[i] = 30 }
        for i in 200..<210 { h[i] = 30 - Double(i - 200) * 3 }
        for i in 210..<300 { h[i] = 0 }
        let lim = ProfileFitter.limitSlopes(h, step: 10, maxGrade: 11)
        for i in lim.indices { #expect(abs(lim[(i + 1) % lim.count] - lim[i]) <= 1.1 + 1e-6) }
        // It stays as close to the real heights as it can: up as much before as after.
        #expect(lim[105] > 3 && lim[105] < 27)
        let legs = ProfileFitter.finish(ProfileFitter.fit(lim, step: 10), target: 3000)
        #expect(legs.allSatisfy { abs($0.grade) <= ProfileFitter.maxGrade + 1e-9 })
    }

    @Test func joinsAClimbThatEasesForAHairpin() {
        let legs: [ProfileFitter.Leg] = [
            .init(length: 1000, grade: 0), .init(length: 800, grade: 8), .init(length: 60, grade: -4), .init(length: 900, grade: 8),
            .init(length: 1000, grade: 0), .init(length: 1700 + 60 + 900 - 1000, grade: -9.2), .init(length: 1000, grade: 0),
        ]
        #expect(ProfileFitter.climbs(legs).count == 2)
        let joined = ProfileFitter.joinClimbs(legs)
        #expect(ProfileFitter.climbs(joined).count == 1)
        // The heights at the climb's ends don't move.
        let (s0, h0) = ProfileFitter.heights(legs), (s1, h1) = ProfileFitter.heights(joined)
        #expect(s0 == s1)
        #expect(abs(h0[4] - h1[4]) < 1e-9 && abs(h0[1] - h1[1]) < 1e-9)
    }

    @Test func laysSprintsOnFlatStraightsWithoutMovingTheHeights() {
        // A straight road east, 6 km, with a climb in the middle.
        let drawn = (0..<600).map { SIMD2(Double($0) * 10, 0) }
        let legs: [ProfileFitter.Leg] = [.init(length: 2000, grade: 0.4), .init(length: 1000, grade: 5), .init(length: 1000, grade: -5), .init(length: 2000, grade: -0.4)]
        let spans = ProfileFitter.sprintSpans(legs: legs, drawn: drawn, step: 10, count: 2, length: 300)
        #expect(!spans.isEmpty)
        for s in spans { #expect(s.upperBound <= 2000 || s.lowerBound >= 4000, "never on the climb or the descent") }
        let with = ProfileFitter.insertSprints(legs, spans, names: spans.indices.map { "Sprint \($0 + 1)" })
        #expect(with.filter(\.sprint).count == spans.count)
        #expect(abs(with.reduce(0) { $0 + $1.length } - 6000) < 0.01)
        for d in stride(from: 0.0, through: 6000, by: 250) {
            #expect(abs(ProfileFitter.height(with, at: d) - ProfileFitter.height(legs, at: d)) < 0.05)
        }
    }

    @Test func routesOnTheRoadsAndHonoursOneWayStreets() {
        // A square of roads 1 km a side; the north side one way, east to west.
        let a = SIMD2(0.0, 0), b = SIMD2(1000.0, 0), c = SIMD2(1000.0, 1000), d = SIMD2(0.0, 1000)
        func way(_ id: Int64, _ p: SIMD2<Double>, _ q: SIMD2<Double>, _ ids: (Int64, Int64), _ tags: [String: String]) -> RoadWay {
            RoadWay(id: id, tags: ["highway": "residential"].merging(tags) { $1 }, nodes: [ids.0, ids.1], points: [p, q])
        }
        let ways = [way(1, a, b, (1, 2), ["oneway": "-1", "name": "North Road"]), way(2, b, c, (2, 3), ["name": "East Road"]),
                    way(3, c, d, (3, 4), ["name": "South Road"]), way(4, d, a, (4, 1), ["name": "West Road"])]
        // From a to b the one-way north side can't be ridden: round the other three sides.
        let r = RoadRouter.route(from: a + SIMD2(5, 5), to: b, ways: ways)
        #expect(r?.count == 4)
        #expect(r?.contains(c) == true)
        // From b to a it can.
        #expect(RoadRouter.route(from: b, to: a, ways: ways)?.count == 2)
        // Motorways are never ridden.
        #expect(RoadRouter.route(from: a, to: b, ways: [way(9, a, b, (1, 2), ["highway": "motorway"])]) == nil)
    }

    @Test func namesTheRoadsAlongTheLap() {
        let ways = [RoadWay(id: 1, tags: ["highway": "secondary", "name": "Zig Zag Road"], nodes: [1, 2], points: [SIMD2(0, 0), SIMD2(1000, 0)]),
                    RoadWay(id: 2, tags: ["highway": "tertiary", "ref": "B2032"], nodes: [2, 3], points: [SIMD2(1000, 0), SIMD2(1000, 1000)]),
                    // A road across the route: not the one it's on.
                    RoadWay(id: 3, tags: ["highway": "residential", "name": "Cross Lane"], nodes: [4, 5], points: [SIMD2(500, -50), SIMD2(500, 50)])]
        let road = (0..<100).map { SIMD2(Double($0) * 10, 2) } + (0..<100).map { SIMD2(1000 - 2, Double($0) * 10) }
        let names = RoadNames.along(road, ways: ways)
        #expect(names[50] == "Zig Zag Road")
        #expect(names[150] == "B2032")
        let streets = RoadNames.streets(names, step: 10)
        #expect(streets.map(\.name) == ["Zig Zag Road", "B2032"])
        #expect(streets[0].start == 0 && abs(streets[1].start - 0.5) < 0.02)
    }

    @Test func cleansNamesForTheMap() {
        #expect(RoadNames.clean("Route de l'Alpe d'Huez") == "Route de l'Alpe d'Huez")
        #expect(RoadNames.clean("Οδός Αθηνάς").map { MapText.problem($0, .label) == nil } == true)
        #expect(RoadNames.clean("Rue du Général: Nord") == "Rue du Général Nord")
        #expect(RoadNames.clean("   ") == nil)
        #expect((RoadNames.clean(String(repeating: "Long Name ", count: 8)) ?? "").count <= 48)
    }
}
