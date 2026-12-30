import Foundation
import Testing
import simd
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Plan mode's logic: changing JSON in place, the profile's fixes, the drawn road, and its edits to a map's files.
@MainActor
struct PlanTests {
    // MARK: JSON in place

    @Test func settingADeepValueMakesTheWayAndKeepsTheRest() throws {
        var j = try JSONValue.parse(Data(#"{"world":{"box":{"size":100},"x":1},"routes":[{"id":"a","extra":true}]}"#.utf8))
        j[plan: "world", "terrain", "hills"] = .array([])
        j[plan: "routes", 0, "name"] = .string("A")
        #expect(j[plan: "world", "x"] == .number(1))
        #expect(j[plan: "world", "terrain", "hills"] == .array([]))
        #expect(j[plan: "routes", 0, "extra"] == .bool(true))
        #expect(j[plan: "routes", 0, "name"]?.planString == "A")
        j[plan: "routes", 0, "extra"] = nil
        #expect(j[plan: "routes", 0, "extra"] == nil)
    }

    @Test func removingTheLastOfAListDropsTheListAndItsEmptyParent() throws {
        var j = try JSONValue.parse(Data(#"{"world":{"terrain":{"hills":[{"height":5}]}}}"#.utf8))
        j.planRemove(at: ["world", "terrain", "hills", 0], dropEmpty: true)
        #expect(j[plan: "world", "terrain"] == nil)
        #expect(j[plan: "world"] != nil)
    }

    // MARK: The profile

    private let hilly: [PlanLeg] = [
        PlanLeg(length: 800, grade: 0), PlanLeg(length: 400, grade: 22, name: "The Wall"),
        PlanLeg(length: 300, grade: 0), PlanLeg(length: 600, grade: -5), PlanLeg(length: 250, grade: 0, name: "Line", kind: "sprint"),
    ]

    @Test func fittingTheLegsMakesThemAddUpToTheRoad() {
        let fitted = LegsMath.fit(hilly, to: 2_930)
        #expect(LegsMath.total(fitted) == 2_930)
        #expect(fitted.map(\.grade) == hilly.map(\.grade))
    }

    @Test func balancingMakesTheLapClimbAsMuchAsItDescends() {
        let b = LegsMath.balance(hilly)
        #expect(abs(LegsMath.rise(b)) < 0.5)
        // Nothing got steeper.
        for (x, y) in zip(hilly, b) { #expect(abs(y.grade) <= abs(x.grade) + 0.01) }
        // All up and no down: the flats take the way back.
        let up = LegsMath.balance([PlanLeg(length: 1000, grade: 0), PlanLeg(length: 500, grade: 4), PlanLeg(length: 1000, grade: 0)])
        #expect(abs(LegsMath.rise(up)) < 0.5)
        #expect(up[1].grade == 4)
    }

    @Test func keepingUnderTheLimitEasesTheWallAndKeepsTheLapClosed() {
        // The check's own limit, so no climb the check allows is called too steep here.
        #expect(LegsMath.limit == MapLimits.standard.maxGrade)
        var wall = hilly
        wall[1].grade = LegsMath.limit + 6
        let k = LegsMath.keepUnder(wall)
        #expect(k.allSatisfy { abs($0.grade) <= LegsMath.safe + 0.001 })
        #expect(abs(LegsMath.rise(k)) < 0.5)
        #expect(LegsMath.steepest(k, lap: LegsMath.total(k)) < LegsMath.limit)
        #expect(k[1].name == "The Wall")
    }

    @Test func splittingAndJoiningKeepTheLengthAndTheClimb() {
        let s = LegsMath.split(hilly, at: 1)
        #expect(s.count == hilly.count + 1)
        #expect(LegsMath.total(s) == LegsMath.total(hilly))
        #expect(abs(LegsMath.rise(s) - LegsMath.rise(hilly)) < 1e-9)
        let j = LegsMath.join(s, at: 1)
        #expect(j.count == hilly.count)
        #expect(abs(LegsMath.rise(j) - LegsMath.rise(hilly)) < 0.05)
    }

    // MARK: The drawn road

    @Test func theDrawnLapIsTheChecksLap() throws {
        let wad = try MapTemplate.make(id: "plan-test")
        var w: [MapIssue] = []
        let file = try MapFile(data: wad.files["map.json"]!, warnings: &w)
        let r = file.routes[0]
        let checks = ((RouteDesign(file: file, route: r).polyline().cum.last ?? 0) * file.world.box.size / 10).rounded() * 10
        #expect(RouteCurve(points: r.points, startAt: r.startAt).lap == checks)
        // And with the start line moved round.
        var moved = r
        moved.startAt = 0.37
        let checks2 = ((RouteDesign(file: file, route: moved).polyline().cum.last ?? 0) * file.world.box.size / 10).rounded() * 10
        #expect(RouteCurve(points: moved.points, startAt: 0.37).lap == checks2)
    }

    @Test func aPointOnTheRoadMapsBackToItsSegment() {
        // A round loop from the north, clockwise (east first), x east and y south.
        let pts: [SIMD2<Double>] = (0..<8).map { k in
            let a = Double(k) / 8 * 2 * .pi
            return SIMD2(sin(a), -cos(a)) * 1000
        }
        for start in [0, 0.37] {
            let c = RouteCurve(points: pts, startAt: start)
            // Halfway between control points 2 and 3 of the raw curve, wherever the start line is.
            let raw = RouteDesign.catmullRom(pts, closed: true, samples: RouteCurve.samples)
            let q = raw[2 * c.per + c.per / 2]
            let n = c.nearest(to: q + SIMD2(3, 0))!
            #expect(n.distance < 5)
            #expect(c.segment(ofSample: n.sample) == 2)
            #expect(simd_distance(c.point(at: n.u), q) < 5)
        }
        let c = RouteCurve(points: pts, startAt: 0)
        #expect(abs(c.heading(at: 0) - 90) < 10)
        #expect(abs(c.heading(at: 0.25) - 180) < 10)
    }

    // MARK: Editing a map

    private func templateProject() throws -> MapProject {
        let wad = try MapTemplate.make(id: "plan-edit")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-plan-test-\(UUID().uuidString)")
        return MapProject(source: .folder(folder), files: wad.files)
    }

    @Test func addingAPointIsOneUndoableStep() throws {
        let p = try templateProject()
        let s = PlanState(project: p)
        let before = s.doc.routes[0].points.count
        let mid = (s.doc.routes[0].points[0] + s.doc.routes[0].points[1]) / 2
        s.insertRoutePoint(0, after: 0, at: mid)
        #expect(s.doc.routes[0].points.count == before + 1)
        #expect(s.selection == .routePoint(0, 1))
        p.undo.undo()
        s.reload()
        #expect(s.doc.routes[0].points.count == before)
    }

    @Test func movingAPointWritesOnceWhenTheDragEnds() throws {
        let p = try templateProject()
        let s = PlanState(project: p)
        let revision = p.revision
        for k in 1...20 { s.previewRoutePoint(0, 2, to: s.doc.routes[0].points[2] + SIMD2(Double(k), 0)) }
        #expect(p.revision == revision)
        s.commitRoutePoints(0, action: "Move Point")
        #expect(p.revision == revision + 1)
        #expect(p.undo.undoActionName == "Move Point")
    }

    @Test func renamingARouteTakesItsPlacementsAndZonesWithIt() throws {
        let p = try templateProject()
        let s = PlanState(project: p)
        s.addPlacement(ref: "base:hay-bale", scene: false, how: .along, at: s.doc.routes[0].points[0])
        s.addZone(route: 0, at: 0.5)
        s.renameRoute(0, to: "grand-loop")
        #expect(s.doc.routes[0].id == "grand-loop")
        #expect(s.props?[plan: "props", 0, "along", "route"]?.planString == "grand-loop")
        #expect(s.theme?[plan: "zones", 0, "route"]?.planString == "grand-loop")
        // The theme's own fields are kept.
        #expect(s.theme?[plan: "music"]?.planString == "driving")
    }

    @Test func deletingARouteTakesWhatsAlongItAndUndoBringsItBack() throws {
        let p = try templateProject()
        let s = PlanState(project: p)
        s.addRoute(at: SIMD2(0, 0))
        #expect(s.doc.routes.count == 2)
        s.addPlacement(ref: "base:hay-bale", scene: false, how: .along, at: s.curves[1].point(at: 0.5))
        #expect(s.doc.placements.count == 1)
        #expect(s.props?[plan: "props", 0, "along", "route"]?.planString == s.doc.routes[1].id)
        // In the app each change is its own event; here they'd share one undo group.
        p.undo.removeAllActions()
        s.deleteRoute(1)
        #expect(s.doc.routes.count == 1)
        #expect(s.doc.placements.isEmpty)
        p.undo.undo()
        s.reload()
        #expect(s.doc.routes.count == 2)
        #expect(s.doc.placements.count == 1)
    }

    @Test func aMapPlanEditsStillPassesTheCheck() async throws {
        let p = try templateProject()
        let s = PlanState(project: p)
        s.addRegion(at: SIMD2(300, 300))
        s.addHill(at: SIMD2(-700, 600))
        s.addLake(at: SIMD2(0, 0))
        s.addVillage(at: SIMD2(600, -300))
        s.addPlacement(ref: "base:hay-bale", scene: false, how: .at, at: SIMD2(100, 500))
        s.addPlacement(ref: "base:hay-bale", scene: false, how: .scatter, at: SIMD2(-400, 500))
        s.addPlacement(ref: "base:hay-bale", scene: false, how: .along, at: s.doc.routes[0].points[3])
        s.addZone(route: 0, at: 0.3)
        // Pull a point out and fit the legs to the new road.
        s.previewRoutePoint(0, 3, to: s.doc.routes[0].points[3] + SIMD2(0, 120))
        s.commitRoutePoints(0, action: "Move Point")
        s.setLegs(LegsMath.fit(s.legs, to: s.legsTarget), action: "Fit Legs")
        let report = MapValidation.check(wad: p.wad)
        #expect(report.errors.isEmpty, "\(report.errors)")
        #expect(abs(LegsMath.total(s.legs) - s.legsTarget) < 1)
    }

    @Test func checksIssuePathsSelectTheThingTheyName() {
        var d = PlanDoc()
        d.routes = [PlanDoc.Route(id: "a", name: "A", points: [], startAt: 0, startHeight: 0, legs: [], forks: [])]
        #expect(PlanState.selection(forIssuePath: "routes[0].points[3]", doc: d) == .routePoint(0, 3))
        #expect(PlanState.selection(forIssuePath: "routes[0].forks[1].legs", doc: d) == .fork(0, 1))
        #expect(PlanState.selection(forIssuePath: "world.terrain.lakes[2]", doc: d) == .lake(2))
        #expect(PlanState.selection(forIssuePath: "world.regions[11].biome", doc: d) == .region(11))
        #expect(PlanState.selection(forIssuePath: "props.json props[4].at", doc: d) == .placement(4))
    }
}

/// A fork's other road: it climbs what the main road does between the junctions, and isn't closed like a lap.
struct PlanForkTests {
    @Test func matchingTheMainRoadGivesTheOtherRoadItsClimb() {
        let legs = [PlanLeg(length: 400, grade: 2), PlanLeg(length: 600, grade: 0), PlanLeg(length: 300, grade: -1)]
        let m = LegsMath.match(legs, rise: 25)
        #expect(abs(LegsMath.rise(m) - 25) < 0.5)
        #expect(m.allSatisfy { abs($0.grade) <= LegsMath.safe })
        let k = LegsMath.keepUnder([PlanLeg(length: 300, grade: 24), PlanLeg(length: 700, grade: 1)], rise: 79)
        #expect(k.allSatisfy { abs($0.grade) <= LegsMath.safe + 0.001 })
        #expect(abs(LegsMath.rise(k) - 79) < 0.5)
    }

    @Test func anOpenRoadIsRiddenAsItIs() {
        let legs = [PlanLeg(length: 500, grade: 4), PlanLeg(length: 500, grade: 0)]
        #expect(LegsMath.ridden(legs, lap: 1000, closed: false).grades == [4, 0])
        #expect(LegsMath.ridden(legs, lap: 1000).grades[1] == -4)
        #expect(abs(LegsMath.profile(legs, lap: 1000, closed: false).last!.h - 20) < 1e-9)
    }
}
