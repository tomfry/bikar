import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What country the ground is and what colour (`WorldModel.groundLook`, Base/country.json): an added map's regions reach
/// its ground, rock is rock's colour where its photograph is, a town's border isn't a gravel road's, a village's heart is
/// paved to its doors, a real city's empty land isn't a plain of paving, and a closed wood stands on a dark floor.
@MainActor @Suite(.serialized) struct CountryTests {
    private static func world(_ map: String) -> WorldModel {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 30, seed: 9, mapID: map), ftp: 250, mass: 80)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    /// Points beside the main road, `offs` metres either side of it every `step` metres of the lap.
    private static func beside(_ w: WorldModel, _ offs: [Float], step: Double = 40) -> [SIMD2<Float>] {
        stride(from: 0, to: w.route.main.length, by: step).flatMap { s in
            let p = w.route.main.position(s), r = w.route.main.right(s)
            return offs.flatMap { [p + r * $0, p - r * $0] }
        }
    }

    @Test func theColoursAreTheBases() {
        #expect(CountryLook.base != CountryBook(), "Base/country.json didn't read")
        // Rock's colour comes in over its photograph's own range: 36 to 52 degrees as drawn.
        let r = CountryLook.rockSlopes(nil)
        #expect(abs((r?.lo ?? 0) - 0.191) < 0.002 && abs((r?.hi ?? 0) - 0.384) < 0.002, "\(String(describing: r))")
    }

    /// An added map with a height grid has its map.json's regions: their country and their feel.
    @Test(arguments: ["box-hill", "cheddar-gorge"]) func anAddedMapsRegionsReachItsGround(_ name: String) throws {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: MapWad.fileExtension))
        let wad = try MapWad.decode(Data(contentsOf: url))
        let design = try #require(MapValidation.check(wad: wad).wadDesigns.first)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("country-\(UUID().uuidString)", isDirectory: true)
        try wad.writeFolder(dir)
        let id = String(wad.contentID.prefix(12))
        MapFolders.shown.withLock { $0[id] = dir }
        MapLibrary.addCustom([design])
        defer {
            MapLibrary.removeCustom(ids: [design.id])
            MapFolders.shown.withLock { $0[id] = nil }
            try? FileManager.default.removeItem(at: dir)
        }
        var warnings: [MapIssue] = []
        let file = try MapFile(data: try #require(wad.files[MapWad.mapEntry]), warnings: &warnings)
        let w = Self.world(design.id)
        let land = try #require(w.land)
        #expect(land.regions.count == file.world.regions.count && !land.regions.isEmpty)
        #expect(land.villages.isEmpty, "its houses are the map's own")
        for r in land.regions {
            let nearest = try #require(land.regions.min { simd_distance(r.centre, $0.centre) / $0.radius < simd_distance(r.centre, $1.centre) / $1.radius })
            #expect(land.flavour(r.centre) == nearest.flavour ?? .mediterranean, "\(r.name)")
        }
        // Nothing of the Mediterranean in an English field.
        for p in Self.beside(w, [60, 200], step: 200) {
            #expect(w.flavour(p) == .temperate)
            #expect(![.olives, .vineyard, .lavender, .sunflowers].contains(w.fieldPlot(p.x, p.y).crop))
        }
        if file.world.regions.filter({ $0.biome == "forest" }).count > 5 {
            let wooded = land.regions.filter { $0.biome == .forest && w.dominant(w.ground($0.centre.x, $0.centre.y).weights) == .forest }
            #expect(wooded.count > 3, "the forest regions are forest")
        }
    }

    /// Between farmland and a town the ground is one or the other, not a road's shoulder for hundreds of metres.
    @Test func aTownsBorderIsNotGravel() {
        let w = Self.world("saddle")
        var border = 0, gravel = 0
        for p in Self.beside(w, [25, 50, 90, 140, 200], step: 15) {
            let g = w.ground(p.x, p.y)
            guard g.roadDist > 20, g.weights[Biome.village.rawValue] > 0.15, g.weights[Biome.city.rawValue] > 0.15 else { continue }
            let plot = w.fieldPlot(p.x, p.y)
            if plot.track, plot.edge < 3 { continue }
            border += 1
            let cover = w.groundLook(g, x: p.x, z: p.y, slope: 0.02).surface.y
            if cover > -0.75, cover < -0.25 { gravel += 1 }
        }
        print("[country] saddle: \(border) spots on the town's border, \(gravel) gravel")
        #expect(border > 50)
        #expect(gravel * 10 < border, "\(gravel) of \(border) spots on the town's border are drawn as a road's shoulder")
    }

    /// Where the rock photograph is all there is, the ground under it isn't green.
    @Test(arguments: ["geant", "lakeside", "corniche"]) func steepGroundIsRock(_ map: String) {
        let w = Self.world(map)
        for p in Self.beside(w, [30, 80], step: 300) {
            let g = w.ground(p.x, p.y)
            let desertish = g.weights[Biome.desert.rawValue] + g.weights[Biome.mars.rawValue] + g.weights[Biome.grid.rawValue] + g.weights[Biome.city.rawValue]
            guard g.roadDist > 15, desertish < 0.02, g.sea < 0.001, g.h > (w.waterLevel ?? -10_000) + 12 else { continue }
            let steep = w.groundLook(g, x: p.x, z: p.y, slope: 0.45)
            #expect(steep.colour.y < steep.colour.x * 1.3, "green rock at \(p): \(steep.colour)")
        }
    }

    /// The desert is sand on the level and red rock on the steep, easing from one to the other: the shader lays the beds on
    /// ground this red (`CragShader`), and a triangle that jumped from bed to bed was a smear of all of them.
    @Test func theDesertsCliffsAreRedRock() throws {
        let w = Self.world("highway")
        let p = try #require(Self.beside(w, [60, 90], step: 200).first { w.ground($0.x, $0.y).weights[Biome.desert.rawValue] > 0.98 })
        let g = w.ground(p.x, p.y)
        let looks = stride(from: Float(0), through: 0.6, by: 0.02).map { w.groundLook(g, x: p.x, z: p.y, slope: $0) }
        #expect(looks[0].surface.x > 0.8 && looks.last!.surface.x < 0.55)
        #expect(looks.last!.colour.x / looks.last!.colour.y > 2.5, "\(looks.last!.colour)")
        for (a, b) in zip(looks, looks.dropFirst()) { #expect(simd_length(a.colour - b.colour) < 0.09, "\(a.colour) to \(b.colour)") }
        #expect(looks.allSatisfy { $0.colour.x / $0.colour.y > 1.55 }, "too green for its beds")
    }

    /// Above the snow line rock and snow are marked for the shader (`CragShader`), so it grows no turf where they meet, and
    /// all that goes from one to the other is grey; below it the ground keeps its own mark.
    @Test func rockAndSnowMeetWithNoTurf() throws {
        let w = Self.world("geant")
        var high = 0, low = 0
        for p in Self.beside(w, [30, 80, 140], step: 100) {
            let g = w.ground(p.x, p.y)
            guard g.roadDist > 20, g.weights[Biome.alpine.rawValue] > 0.98, g.h > (w.waterLevel ?? -10_000) + 12 else { continue }
            let above = g.h > w.snowline + 40
            guard above || g.h < w.snowline - 60 else { continue }
            for slope in stride(from: Float(0.02), through: 0.6, by: 0.06) {
                let look = w.groundLook(g, x: p.x, z: p.y, slope: slope)
                let mark = w.marked(look.surface, g)
                #expect(mark.x == look.surface.x)
                if above {
                    #expect(mark.y > 0.95)
                    #expect((look.colour.y - look.colour.z) / look.colour.y < 0.3, "green at \(p), slope \(slope): \(look.colour)")
                } else { #expect(abs(mark.y - look.surface.y) < 0.001) }
            }
            if above { high += 1 } else { low += 1 }
        }
        print("[country] geant: \(high) spots above the snow line, \(low) below")
        #expect(high > 5 && low > 5)
    }

    /// In a village's heart the ground is paved between the road and the doors; in the gardens further out it isn't.
    @Test func aVillagesHeartIsPaved() {
        let w = Self.world("corniche")
        var heart = 0, paved = 0, gardens = 0, green = 0
        for p in Self.beside(w, [8, 9.5], step: 10) {
            guard let hit = w.village(at: p), hit.village.square != nil else { continue }
            let g = w.ground(p.x, p.y)
            guard g.roadDist > 7, g.roadDist < RouteMap.halfWidth + 6, g.h > (w.waterLevel ?? -10_000) + 0.5,
                  ![.city, .grid, .mars, .desert].contains(w.dominant(g.weights)) else { continue }
            let cover = w.groundLook(g, x: p.x, z: p.y, slope: 0.02).surface.y
            if hit.t < 0.35 { heart += 1; if cover < -0.75 { paved += 1 } }
            if hit.t > 0.55 { gardens += 1; if cover > -0.75 { green += 1 } }
        }
        print("[country] corniche: \(paved) of \(heart) spots paved in the villages' hearts, \(green) of \(gardens) open further out")
        #expect(heart > 5 && paved == heart)
        #expect(green == gardens)
    }

    /// A real city's ground away from its streets and buildings isn't pale paving.
    @Test func aCitysEmptyLandIsRoughGround() throws {
        let w = Self.world("london")
        let city = try #require(w.city)
        var rough = 0
        for p in Self.beside(w, [40, 80, 130], step: 60) where w.isRoughCityGround(p) {
            rough += 1
            #expect(!city.paved.contains(p) || city.gardens.contains(p))
            let look = w.cityLook(city, p, footprint: 6)
            #expect(look.colour.max() < 0.3, "\(look.colour) at \(p)")
        }
        print("[country] london: \(rough) spots of rough ground")
        #expect(rough > 0)
    }

    /// Under a closed wood the ground is litter in less of the sky's light, and beside the road it isn't.
    @Test func aClosedWoodDarkensItsFloor() throws {
        try Forests.$forced.withValue(true) {
            let w = Self.world("lakeside")
            let plan = try #require(Forests.plan(w))
            var closed = 0
            for p in Self.beside(w, [6.5, 40], step: 25) {
                let g = w.ground(p.x, p.y)
                let look = w.groundLook(g, x: p.x, z: p.y, slope: 0.05)
                let under = Forests.canopyLook(plan, w, p, g, slope: 0.05, look)
                if g.roadDist <= RouteMap.halfWidth + 2 {
                    #expect(under.sky == 1 && under.colour == look.colour)
                } else if under.sky < 0.7 {
                    closed += 1
                    #expect(under.colour.y < look.colour.y)
                }
            }
            print("[country] lakeside: \(closed) spots under a closed wood")
            #expect(closed > 10)
        }
    }
}
