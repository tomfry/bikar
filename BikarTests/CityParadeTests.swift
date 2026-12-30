import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// London's shop parades (`CityWorld.ShopParades`) and its period terraces (`CityWorld.Building.period`), on the Clapham
/// loop where Queenstown Road's parade and the Cedars Terraces are.
struct CityParadeTests {
    private static let world: WorldModel = {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: "clapham"), ftp: 250, mass: 87)
        return WorldModel(course: c, choice: SceneryChoice())
    }()

    private func at(_ x: Double, _ y: Double) -> SIMD2<Float> {
        let w = Self.world
        return w.route.world(w.course.request.design.unit(metres: SIMD2(x, y)))
    }

    /// Santa Maria del Sur and Bowloom Limited on Queenstown Road: their house stands 25 m back from the road, and their
    /// shops come forward on a single-storey extension to the back of the pavement, the fronts moved onto it.
    @Test func queenstownRoadShopsStandAtThePavement() throws {
        let w = Self.world
        let city = try #require(w.city)
        let shops = try #require(city.detail?.shops)
        for name in ["Santa Maria del Sur", "Bowloom Limited"] {
            let shop = try #require(shops.first { $0.name == name })
            let road = try #require(w.index.nearest(shop.at, within: 60))
            #expect(road.dist > RouteMap.halfWidth + 2.8, "\(name) stays off the carriageway and leaves a pavement")
            #expect(road.dist < RouteMap.halfWidth + 6, "\(name) is at the back of the pavement, not \(road.dist - RouteMap.halfWidth) m back")
            let ext = try #require(city.buildingsIndex.first(containing: shop.at - shop.out * 0.7))
            #expect(city.buildings[ext].kind == 3, "\(name) is on an extension")
            #expect(city.buildings[ext].height < 5)
        }
        // The house behind is still there, behind the extension.
        let house = try #require(city.buildingsIndex.first(containing: at(-1180, 2745)))
        #expect(city.buildings[house].kind != 3)
    }

    /// No extension reaches the carriageway, a side street or another building anywhere on the loop.
    @Test func extensionsKeepOffTheRoads() throws {
        let w = Self.world
        let city = try #require(w.city)
        let extensions = city.buildings.filter { $0.kind == 3 }
        #expect(extensions.count >= 4, "Queenstown Road and Clapham's parades have extensions")
        for b in extensions {
            #expect(b.ring.count == 4 && b.height < 5)
            for p in b.ring {
                if let r = w.index.nearest(p, within: 30) { #expect(r.dist > RouteMap.halfWidth + 3, "an extension corner \(r.dist) m from the road") }
                if let s = city.streets.nearest(p, within: 20) { #expect(s.dist > s.halfWidth + 1.5, "an extension on a side street") }
            }
        }
    }

    /// The Cedars Terraces at the top of Cedars Road are period terraces (with an attic and pavilions), not office blocks.
    @Test func cedarsTerracesArePeriodTerraces() throws {
        let w = Self.world
        let city = try #require(w.city)
        for p in [at(-1141, 3690), at(-1078, 3682)] {
            let i = try #require(city.buildingsIndex.first(containing: p))
            var ring = city.buildings[i].ring
            if Landmarks.CityBuild.signedArea(ring) < 0 { ring.reverse() }
            #expect(city.buildings[i].period)
            #expect(Landmarks.CityBuild.inset(ring, 1.5) != nil, "the mansard has room")
        }
    }

    /// The inset that makes a mansard's slope: a rectangle shrinks evenly; a ring too thin to take it gives nil.
    @Test func insetShrinksOrRefuses() throws {
        let box: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(20, 0), SIMD2(20, 10), SIMD2(0, 10)]
        let r = try #require(Landmarks.CityBuild.inset(box, 1))
        #expect(abs(Landmarks.CityBuild.signedArea(r) - 18 * 8) < 0.01)
        let sliver: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(20, 0), SIMD2(20, 1.5), SIMD2(0, 1.5)]
        #expect(Landmarks.CityBuild.inset(sliver, 1) == nil)
    }
}
