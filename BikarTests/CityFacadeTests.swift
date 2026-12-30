import Foundation
import Testing
import os
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The city's walls from its building kit (`CityBuild.walls`): rows of windows that follow a slope, facades where a style
/// names one and the world's windows where it doesn't, ground floors along the streets, and roofs that fit wide buildings.
struct CityFacadeTests {
    private static let one = SIMD3<Float>(repeating: 1)

    /// A 100 m wall down a drawn slope of 4%: its windows step down with the ground, none under it, with never more than a
    /// storey and a little of blank wall below them, and their columns running on across the steps.
    @Test func windowsStepDownASlope() throws {
        let ring: [SIMD2<Float>] = [[0, 0], [100, 0], [100, 12], [0, 12]]
        func ground(_ x: Float) -> Float { 4 - x * 0.04 }
        var kit = Landmarks.Kit()
        Landmarks.CityBuild.walls(&kit, ring, y0: -1, y1: 19, windows: true, tint: Self.one, hash: 0,
                                  sill: { max(ground($0.x), ground($1.x)) })
        let pos = kit.windows.positions, uv = kit.windows.uvs
        let long = stride(from: 0, to: pos.count, by: 4).filter { pos[$0].z == 0 && pos[$0 + 1].z == 0 }
        try #require(long.count > 1, "one line of windows for the whole wall")
        for i in long {
            let foot = pos[i].y, high = max(ground(pos[i].x), ground(pos[i + 1].x)), low = min(ground(pos[i].x), ground(pos[i + 1].x))
            #expect(foot >= high - 0.001, "windows in the ground")
            #expect(foot - low < 3.6 + 0.04 * 40, "\(foot - low) m of blank wall")
            #expect(foot - high < 3.01)
        }
        for (i, j) in zip(long, long.dropFirst()) {
            #expect(simd_distance(pos[i + 1], SIMD3(pos[j].x, pos[i + 1].y, 0)) < 0.001, "the stretches meet")
            #expect(abs(uv[i + 1].x - uv[j].x) < 0.0001, "the windows run on")
        }
        #expect(kit.textured.isEmpty)
    }

    /// On level ground a long wall is still one stretch.
    @Test func aLevelWallIsOnePiece() {
        let rows = Landmarks.CityBuild.rows([0, 0], [100, 0], y0: -0.6, y1: 15, bays: 45, storey: 3, sill: { _, _ in 0 })
        #expect(rows.count == 1 && rows[0].y == 0 && rows[0].t1 == 1)
    }

    /// A kit without facades builds with the world's windows alone; the same block in one wears it, near and far alike.
    @Test func onlyAStyleWithAFacadeWearsOne() throws {
        let facade = ##"{ "bay": 1.5, "storey": 3.8, "wall": ["#8d9296"], "parts": [{ "at": [0.1, 0.2, 0.9, 1], "colors": ["#b4c2ca"], "glass": true }] }"##
        let kit = try CityKit.read(Data(##"{ "styles": [{ "name": "plain", "colors": ["#a8604a"] }, { "name": "glass", "colors": ["#8c989b"], "facade": "curtain" }], "facades": { "curtain": \##(facade) } }"##.utf8))
        let look = CityLook(kit: kit, library: nil)
        let ring: [SIMD2<Float>] = [[0, 0], [30, 0], [30, 20], [0, 20]]
        func block(_ style: Int) -> Landmarks.Kit {
            var out = Landmarks.Kit()
            let b = CityWorld.Building(ring: ring, height: 38, minHeight: 0, style: style, hipped: false, name: nil, kind: 0)
            Landmarks.CityBuild.building(&out, b, ring: ring, gmin: 0, gmax: 0, hash: 0, sill: { _, _ in 0 }, look: look)
            return out
        }
        let plain = block(0), glass = block(1)
        #expect(plain.textured.isEmpty && plain.windows.positions.count == 16)
        #expect(glass.windows.isEmpty && Array(glass.textured.keys) == ["facade:curtain|16"])
        // Put back in windows for the map's table, bay for bay.
        var table = glass
        table.foldFacades()
        #expect(table.textured.isEmpty && table.windows.positions.count == 16)
        let across = (table.windows.uvs[1].x - table.windows.uvs[0].x) * 16
        #expect(abs(across - 20) < 0.001, "30 m in bays of 1.5: \(across)")
    }

    /// Each facade of London's kit has a shader with its own glass in place of the sash window's.
    @Test func theFacadesHaveTheirOwnGlass() throws {
        let look = try #require(MapKits.city("london"))
        #expect(Set(look.kit.facades.keys) == ["curtain", "ribbon", "shopfront", "shopfront-late", "stone-shop", "lobby", "house-front", "castle", "windows-brick", "windows-stone", "shop-window"])
        for (name, f) in look.kit.facades {
            let s = CityFacades.shader(f)
            #expect(s.contains("fcGlass") && !s.contains("bayUV"), "\(name)")
        }
    }

    /// Every kit's glass keeps its own colour rather than its wall's, and by night what's behind it is lit and the wall is dark.
    @MainActor @Test(arguments: ["london", "richmond", "velora"]) func glassIsNotThePaintOfItsWall(_ map: String) throws {
        let look = try #require(MapKits.city(map))
        for (name, f) in look.kit.facades where name != "curtain" && !f.own && f.reflect > 0 {
            let tinted = f.parts.filter { $0.glass && !$0.own }.count
            #expect(tinted == 0, "\(map): \(name)'s glass is times its wall's colour")
            #expect(!CityFacades.bareParts(f).isEmpty && CityFacades.shader(f).contains("in.bkTint"), "\(map): \(name)")
        }
        for (name, f) in look.kit.facades {
            let inside = f.parts.filter { $0.inside }.count, panes = f.parts.filter { $0.glass }.count
            #expect(inside == 0 || panes > 0, "\(map): \(name) has things inside and no glass")
            let night = try #require(CityFacades.night(f).cgImage)
            #expect(night.width == f.pixels / 2)
        }
    }

    /// A long front along the road is several houses: divided the same way twice, end to end, each unlike the next, a window
    /// never under its like, and the shop fronts under them in the same places.
    @Test func aLongFrontIsManyHouses() throws {
        typealias Build = Landmarks.CityBuild
        let w = WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: "london"), ftp: 250, mass: 87), choice: SceneryChoice())
        let look = try #require(MapKits.city("london")), line = w.route.main
        var s = 300.0
        while simd_dot(line.direction(s - 60), line.direction(s + 60)) < 0.9995 { s += 10 }
        // (To the left of its walls, facing the road.)
        let p = line.position(s), d = line.direction(s), r = SIMD2(-d.y, d.x)
        let ring: [SIMD2<Float>] = [p + r * 14 + d * 35, p + r * 14 - d * 35, p + r * 34 - d * 35, p + r * 34 + d * 35]
        let turned = Build.signedArea(ring) > 0 ? ring : [ring[1], ring[0], ring[3], ring[2]]
        let b = CityWorld.Building(ring: turned, height: 21, minHeight: 0, style: 9, hipped: false, name: nil, kind: 0)
        var kinds = Set<String>()
        for hash: UInt32 in [1, 77_777, 0x3b0000, 4_000_000_123] {
            let fronts = try #require(Build.Fronts(w, look, b, centre: Build.centroid(turned), hash: hash))
            let all = fronts.sections(turned[0], turned[1]), again = fronts.sections(turned[0], turned[1])
            #expect((4...10).contains(all.count), "\(all.count) fronts in 70 m")
            #expect(all.map(\.a) == again.map(\.a) && all.map(\.hash) == again.map(\.hash))
            #expect(all.first?.a == turned[0] && all.last?.b == turned[1])
            for (x, y) in zip(all, all.dropFirst()) { #expect(x.b == y.a && x.front != y.front) }
            #expect(all.allSatisfy { simd_distance($0.a, $0.b) > 4 && simd_distance($0.a, $0.b) < 22 })
            #expect(fronts.sections(turned[2], turned[3]).count == 1, "its back is one wall")
            for s in all {
                let facade = try #require(s.facade), storeys = s.storeys(5, facade, floored: true)
                #expect(storeys.reduce(0) { $0 + $1.count } == 5)
                for q in storeys { if let k = s.kind(q.from, of: 5, facade, floored: true) { kinds.insert(k.name); #expect(k.rows.contains(q.row) && k.rows.contains(q.row + q.count - 1)) } }
            }
        }
        #expect(kinds.count >= 4, "\(kinds)")
    }

    /// Every front's parts are there, and small: they're placed by the thousand.
    @Test func theFrontsPartsAreSmall() throws {
        let look = try #require(MapKits.city("london"))
        #expect(look.kit.fronts.count >= 8)
        for (name, f) in look.kit.fronts {
            for (slot, part) in f.parts {
                let model = try #require(look.part(part), "\(name): \(part)")
                let n = model.parts.flatMap(\.pieces).reduce(0) { $0 + $1.mesh.indices.count / 3 }
                #expect(n <= (["sill", "hood", "course", "cornice", "pier"].contains(slot) ? 30 : 200), "\(name): \(part) has \(n) triangles")
            }
        }
    }

    /// A shop's window laid over a rectangle is whole bays, its picture the right way up.
    @Test func aShopWindowIsWholeBays() throws {
        let look = CityFacades.Look(key: CityFacades.key("shop-window", cells: 4), cells: 4, bay: 3, storey: 2.1, own: true)
        var kit = Landmarks.Kit()
        CityFacades.lay(&kit, look, SIMD3(0, 0.5, 0), SIMD3(6.4, 0.5, 0), height: 2, hash: 12_345)
        let m = try #require(kit.textured[look.key])
        #expect(m.positions.count == 4 && m.positions.map(\.y).max() == 2.5)
        #expect(abs((m.uvs[1].x - m.uvs[0].x) * 4 - 2) < 0.001 && m.uvs[0].y > m.uvs[2].y)
    }

    /// A long block of a pictured sheet goes through all sixteen shops before one comes again, each the right way round, and
    /// says where each is.
    @Test(arguments: ["velora", "london"]) func aLongBlockHasManyShops(_ map: String) throws {
        let kit = try #require(MapKits.city(map)), front = try #require(kit.facade("shopfront"))
        #expect(front.pictured && front.shops.count == 16)
        for part in Set(front.shops.compactMap(\.outside)) { #expect(kit.part(part) != nil, "\(part)") }
        #expect(kit.part("shop.awning") != nil)
        let f = try #require(kit.kit.facades["shopfront"])
        let picture = try #require(f.picture), night = try #require(f.night)
        #expect(MapTextures.image(map, picture)?.width == 1024)
        #expect(MapTextures.image(map, night)?.width == 512)
        let floor = Landmarks.CityBuild.GroundFloor(look: front, height: 4.2) { a, b in a.y == 0 && b.y == 0 }
        var out = Landmarks.Kit()
        Landmarks.CityBuild.walls(&out, [[0, 0], [88, 0], [88, 10], [0, 10]], y0: -0.6, y1: 16.2, windows: true, tint: Self.one, hash: 4711,
                                  sill: { _, _ in 0 }, floor: floor)
        let m = try #require(out.textured[front.key])
        #expect(m.positions.count == 64 && out.fronts.count == 16)
        var seen = Set<SIMD2<Int>>()
        for i in stride(from: 0, to: 64, by: 4) {
            // From its right-hand end as you face it (a) to its left, the picture runs backwards.
            #expect(abs(m.uvs[i].x - m.uvs[i + 1].x - 0.25) < 0.001 && m.uvs[i].y > m.uvs[i + 2].y)
            seen.insert(SIMD2(Int((m.uvs[i + 1].x * 4).rounded()), Int((m.uvs[i + 2].y * 4).rounded())))
        }
        #expect(seen.count == 16)
        #expect(out.fronts.allSatisfy { $0.out.y < -0.99 && abs($0.yaw) < 0.001 })
    }

    /// A ground floor stands on the pavement under the windows, in whole bays, with nothing of it in the ground.
    @Test func aGroundFloorStandsOnThePavement() throws {
        let front = CityFacades.Look(key: CityFacades.key("shop", cells: 8), cells: 8, bay: 5.5, storey: 4.2, own: true)
        let floor = Landmarks.CityBuild.GroundFloor(look: front, height: 4.2) { a, b in a.y == 0 && b.y == 0 }
        var kit = Landmarks.Kit()
        Landmarks.CityBuild.walls(&kit, [[0, 0], [22, 0], [22, 10], [0, 10]], y0: -0.6, y1: 16.2, windows: true, tint: Self.one, hash: 0,
                                  sill: { _, _ in 0 }, floor: floor)
        let shop = try #require(kit.textured[front.key])
        #expect(shop.positions.count == 4)
        #expect(shop.positions.map(\.y).min() == 0 && abs(shop.positions.map(\.y).max()! - 4.2) < 0.001)
        #expect(abs((shop.uvs[1].x - shop.uvs[0].x) * 8 - 4) < 0.001, "four bays of 5.5 m")
        #expect(abs((shop.uvs[0].y - shop.uvs[2].y) * 8 - 1) < 0.001, "one storey of the sheet")
    }

    /// No hipped roof over a wide building climbs into a pyramid; a low one has ridges under 3 m on it.
    @Test(arguments: [("plain", Float(12)), ("shed", Float(68))]) func wideBuildingsHaveNoPyramids(_ name: String, _ deep: Float) throws {
        let look = try #require(MapKits.city("london"))
        let ring: [SIMD2<Float>] = [[0, 0], [80, 0], [80, deep], [0, deep]]
        let b = CityWorld.Building(ring: ring, height: 7.6, minHeight: 0, style: 6, hipped: true, name: nil, kind: 0)
        var kit = Landmarks.Kit()
        Landmarks.CityBuild.building(&kit, b, ring: ring, gmin: 0, gmax: 0, hash: 0, look: look)
        let top = kit.props.positions.map(\.y).max() ?? 0
        #expect(top > 8.2 && top <= 7.6 + 5.51, "\(name): a roof \(top - 7.6) m high")
        if name == "shed" { #expect(top <= 7.6 + 3.01) }
    }

    /// A footprint that reaches the road's lanes at its edge is cut back to the pavement; one that stands across it isn't
    /// touched (and is left out).
    @Test func buildingsAreCutBackFromTheRoad() throws {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: "hydepark"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let line = w.route.main
        // A straight of the course.
        var s = 100.0
        while s < line.length - 100, simd_dot(line.direction(s - 40), line.direction(s + 40)) < 0.9995 { s += 10 }
        let p = line.position(s), d = line.direction(s), r = SIMD2(-d.y, d.x)
        func block(_ near: Float, _ far: Float) -> [SIMD2<Float>] { [p + r * near - d * 10, p + r * near + d * 10, p + r * far + d * 10, p + r * far - d * 10] }
        let cut = CityWorld.RoadTrim.trimmed(block(2.5, 40), w.index)
        #expect(cut.allSatisfy { (w.index.nearest($0, within: 60)?.dist ?? 60) > 6 })
        #expect(abs(GroundPolygon(cut).area) > 0.7 * 750)
        let across = block(-20, 20)
        #expect(CityWorld.RoadTrim.trimmed(across, w.index) == across)
        let clear = block(8, 40)
        #expect(CityWorld.RoadTrim.trimmed(clear, w.index) == clear)
    }

    /// A tall tree is a tall model: the kit's sizes choose it by height, and only by height.
    @Test func tallTreesAreTallModels() throws {
        let look = try #require(MapKits.city("london"))
        let plane = look.trees[0]
        #expect(plane.models(height: 6) == ["broadleaf-tree"])
        #expect(plane.models(height: 12) == ["broadleaf-mid", "broadleaf-tree"])
        #expect(plane.models(height: 25) == ["plane-tree", "broadleaf-mid", "broadleaf-tree"])
        for (kind, t) in look.trees.enumerated() {
            for h: Float in [5, 12, 20, 28] {
                let m = try #require(CityTrees.pick(kind, height: h, look)?.model, "\(t.model) at \(h) m")
                #expect(m.height > 1 && !m.near.isEmpty)
                #expect(CityTrees.model(t.models(height: h)[0]) != nil, "the base hasn't \(t.models(height: h)[0])")
            }
        }
    }

    /// What's parked in London's side streets keeps to them: behind the barriers of the road you ride, out of the buildings
    /// and clear of the street furniture.
    @Test func parkedCarsKeepToTheSideStreets() throws {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: "london"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let city = try #require(w.city), site = try #require(Landmarks.Site.make(w))
        let list = Landmarks.SideStreets.parked(w, site, city)
        print("[city] \(list.count) parked in London's side streets")
        #expect(list.count > 50 && list.count < 2000)
        let taken = Landmarks.StreetDetail.occupancy(w, site, city)
        for p in list {
            #expect(p.roadDist > RouteMap.halfWidth + 12)
            #expect(!taken.blocks(p.footprint))
            #expect(!p.footprint.corners.contains { city.buildingsIndex.contains($0) })
        }
        for (i, a) in list.enumerated() { for b in list[(i + 1)...] where simd_distance(a.footprint.centre, b.footprint.centre) < 6 { #expect(!a.footprint.overlaps(b.footprint)) } }
    }

    /// London's pictures all fit its budget, and one asked for by many threads at once is taken from it once.
    @Test func londonsPicturesFitItsBudget() throws {
        let dir = try #require(Bundle.main.resourceURL).appendingPathComponent("Maps/london/textures")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".png") }
        let all = names + MapTextures.pictures("london").map { MapTextures.billboardPrefix + $0 }
        let missing = OSAllocatedUnfairLock(initialState: Set<String>())
        DispatchQueue.concurrentPerform(iterations: all.count * 6) { i in
            let name = all[i / 6]
            if MapTextures.image("london", name) == nil { missing.withLock { _ = $0.insert(name) } }
        }
        #expect(missing.withLock { $0 }.isEmpty)
        let taken = all.compactMap { MapTextures.image("london", $0) }.reduce(0) { $0 + $1.width * $1.height * 4 }
        #expect(MapTextures.used("london") == taken)
    }
}
