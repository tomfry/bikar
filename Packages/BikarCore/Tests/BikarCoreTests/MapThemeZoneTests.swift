import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// theme.json's zones (AGENTS.md, "Zones"): read strictly, blended along the lap the same way on every phone, indoor
/// stretches without a sky, sky pictures, gates at their edges, and `bikar map check` against the map's routes and
/// textures.
final class MapThemeZoneTests: XCTestCase {
    private static let textures: Set<String> = ["hell.png", "floor.png", "earth.png", "peaks.png"]

    private func read(_ json: String, routes: Set<String>? = ["loop"]) -> (MapTheme?, [MapIssue]) {
        MapTheme.read(Data(json.utf8), textures: Self.textures, routes: routes)
    }

    private static let theme = ##"""
    { "time": "sunset", "sky": { "horizon": "#806040", "texture": "peaks.png", "height": 18 },
      "water": { "color": "#30ff40", "glow": 0.6 },
      "zones": [
        { "route": "loop", "from": 0.3, "to": 0.9, "blend": 10,
          "gate": { "at": "both", "color": "#ff4010", "accent": "#ffc040", "radius": 7, "flash": 0.9, "look": "grid" },
          "sky": { "zenith": "#200000", "horizon": "#a01808", "texture": "hell.png" },
          "fog": { "color": "#4a0c06", "far": 1400 }, "ground": { "texture": "earth.png", "tile": 10 },
          "water": { "color": "#ff5a00", "glow": 1.6 }, "music": "dark" },
        { "route": "loop", "from": 0.95, "to": 0.1, "blend": 20,
          "indoors": { "light": "#c0c8d0", "strength": 0.8, "lamps": "#e0e8ff", "ceiling": 5, "width": 10, "clear": 25 },
          "fog": { "color": "#06080a", "far": 200 }, "road": { "texture": "floor.png", "tile": 4, "edge": "#e0b020" } }
      ] }
    """##

    // MARK: Reading

    func testZonesRead() throws {
        let (t, issues) = read(Self.theme)
        XCTAssertEqual(issues, [])
        let theme = try XCTUnwrap(t)
        XCTAssertEqual(theme.sky.texture, "peaks.png")
        XCTAssertEqual(theme.sky.height, 18)
        XCTAssertEqual(theme.zones.count, 2)
        let hell = theme.zones[0], inside = theme.zones[1]
        XCTAssertEqual(hell.route, "loop")
        XCTAssertEqual(hell.from, 0.3)
        XCTAssertEqual(hell.blend, 10)
        XCTAssertEqual(hell.gate?.at, .both)
        XCTAssertEqual(hell.gate?.look, .grid)
        XCTAssertEqual(hell.gate?.radius, 7)
        XCTAssertEqual(hell.look.sky.texture, "hell.png")
        XCTAssertEqual(hell.look.music, .dark)
        XCTAssertTrue(hell.placesGround)
        XCTAssertFalse(hell.placesRoad)
        XCTAssertNil(hell.indoors)
        XCTAssertEqual(inside.indoors?.ceiling, 5)
        XCTAssertEqual(inside.indoors?.lamps, 0xE0E8FF)
        XCTAssertTrue(inside.placesRoad)
        XCTAssertEqual(inside.span, 0.15, accuracy: 1e-9, "from 0.95 round through the start to 0.1")
        XCTAssertEqual(theme.textures, ["peaks.png", "hell.png", "earth.png", "floor.png"])
        XCTAssertEqual(theme.skyTextures, ["peaks.png", "hell.png"])
        XCTAssertEqual(theme.groundTextures, ["earth.png"])
        // A theme without zones reads too.
        let (plain, plainIssues) = read(##"{"time":"night","sky":{"zenith":"#140404"}}"##)
        XCTAssertEqual(plain?.zones, [])
        XCTAssertEqual(plainIssues, [])
    }

    func testBadZonesAreRefusedWithWhere() {
        let cases: [(String, String)] = [
            (##"{"zones":[{"route":"nowhere","from":0,"to":0.5}]}"##, "isn't one of the map's routes"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":1.5}]}"##, "fractions of the lap"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":0.2}]}"##, "empty"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":0.4,"blend":5000}]}"##, "outside"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":0.4,"gate":{"at":"middle"}}]}"##, "isn't start, end or both"),
            (##"{"zones":[{"route":"loop","from":0,"to":1,"gate":{}}]}"##, "no edge"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":0.4,"indoors":{"ceiling":1}}]}"##, "outside"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":0.4,"sky":{"texture":"nope.png"}}]}"##, "isn't in textures/"),
            (##"{"zones":[{"route":"loop","from":0.2,"to":0.4,"fog":{"color":"red"}}]}"##, "isn't a colour"),
            (##"{"sky":{"height":95}}"##, "outside"),
            (##"{"zones":{"route":"loop"}}"##, "list"),
        ]
        for (json, phrase) in cases {
            let (t, issues) = read(json)
            XCTAssertNil(t, json)
            XCTAssertTrue(issues.contains { $0.isError && $0.message.contains(phrase) }, "\(json): \(issues)")
            XCTAssertTrue(issues.contains { $0.path.hasPrefix("theme.json") }, "\(json): \(issues)")
        }
        // Too many zones giving the ground on one route; unknown fields are warnings.
        let five = (0..<5).map { ##"{"route":"loop","from":0.\##($0)1,"to":0.\##($0)5,"ground":{"color":"#202020"}}"## }.joined(separator: ",")
        XCTAssertNil(read("{\"zones\":[\(five)]}").0)
        let (t, issues) = read(##"{"zones":[{"route":"loop","from":0.2,"to":0.4,"colour":"#ffffff"}]}"##)
        XCTAssertNotNil(t)
        XCTAssertTrue(issues.contains { ($0.severity == .warning) && $0.path.contains("zones[0].colour") }, "\(issues)")
        // Without the map's routes (reading theme.json on its own), any route is taken.
        XCTAssertNotNil(read(##"{"zones":[{"route":"anywhere","from":0.2,"to":0.4}]}"##, routes: nil).0)
    }

    // MARK: Along the lap

    func testAZoneBlendsInOverItsEdgesAndWrapsThroughTheStart() {
        var z = MapTheme.Zone(route: "loop", from: 0.3, to: 0.6)
        z.blend = 100
        let L = 1000.0
        XCTAssertEqual(z.weight(at: 450, lap: L), 1)
        XCTAssertEqual(z.weight(at: 100, lap: L), 0)
        XCTAssertEqual(z.weight(at: 300, lap: L), 0.5, accuracy: 1e-9, "half way in at the edge")
        XCTAssertEqual(z.weight(at: 250, lap: L), 0, accuracy: 1e-9, "the blend starts half of it before the edge")
        XCTAssertEqual(z.weight(at: 350, lap: L), 1, accuracy: 1e-9)
        XCTAssertEqual(z.weight(at: 600, lap: L), 0.5, accuracy: 1e-9)
        XCTAssertLessThan(z.weight(at: 290, lap: L), z.weight(at: 310, lap: L))
        // Through the start line, and more than one lap on.
        var w = MapTheme.Zone(route: "loop", from: 0.9, to: 0.1)
        w.blend = 0
        XCTAssertEqual(w.weight(at: 950, lap: L), 1)
        XCTAssertEqual(w.weight(at: 50, lap: L), 1)
        XCTAssertEqual(w.weight(at: 500, lap: L), 0)
        XCTAssertTrue(w.contains(0, lap: L))
        XCTAssertTrue(w.contains(900, lap: L), "from is in")
        XCTAssertFalse(w.contains(100, lap: L), "to is out")
        let zones = ThemeZones(theme: { var t = MapTheme(); t.zones = [w]; return t }(), route: "loop", length: L)!
        XCTAssertEqual(zones.weights(at: 2050), [1], "two laps on")
        XCTAssertEqual(zones.weights(at: -30), [1])
        XCTAssertNil(ThemeZones(theme: { var t = MapTheme(); t.zones = [w]; return t }(), route: "other", length: L))
        XCTAssertNil(ThemeZones(theme: MapTheme(), route: "loop", length: L))
    }

    /// A hall that opens off a corridor, both indoor stretches: the hall's roof and walls inside it, the corridor's outside
    /// it, and between the two over its edge, so the camera doesn't jump.
    func testAHallOffACorridorHasItsOwnRoofAndWalls() throws {
        var corridor = MapTheme.Zone(route: "loop", from: 0.1, to: 0.9), hall = MapTheme.Zone(route: "loop", from: 0.4, to: 0.6)
        corridor.blend = 0
        hall.blend = 20
        corridor.indoors = { var i = MapTheme.Indoors(); i.ceiling = 7; i.width = 14; return i }()
        hall.indoors = { var i = MapTheme.Indoors(); i.ceiling = 11; i.width = 32; return i }()
        let zones = try XCTUnwrap(ThemeZones(theme: { var t = MapTheme(); t.zones = [corridor, hall]; return t }(), route: "loop", length: 1000))
        func at(_ s: Double) -> [Double] { let i = zones.indoors(zones.weights(at: s)); return [i.weight, i.ceiling, i.width] }
        XCTAssertEqual(at(200), [1, 7, 14])
        XCTAssertEqual(at(500), [1, 11, 32])
        XCTAssertEqual(at(400), [1, 9, 23], "half way at its edge")
        XCTAssertEqual(at(50)[0], 0)
    }

    func testTheLookFollowsTheZonesAndIsTheSameEverywhere() throws {
        let theme = try XCTUnwrap(read(Self.theme).0)
        let L = 2000.0
        let zones = try XCTUnwrap(ThemeZones(theme: theme, route: "loop", length: L))
        var base = Atmosphere.make(.sunset, .clear, azimuth: 0, snowy: false)
        theme.apply(to: &base)
        // Outside every zone: the theme's own look.
        let outside = zones.atmosphere(base, zones.weights(at: 0.2 * L))
        XCTAssertEqual(outside.zenith, base.zenith)
        XCTAssertEqual(outside.fogDensity, base.fogDensity)
        // In Hell: its sky and fog; the water stays the theme's (it's drawn by place).
        let hell = zones.atmosphere(base, zones.weights(at: 0.6 * L))
        XCTAssertEqual(hell.zenith, Atmosphere.lin(0x200000))
        XCTAssertEqual(hell.fogColor, Atmosphere.lin(0x4a0c06))
        XCTAssertEqual(hell.water, base.water)
        XCTAssertEqual(hell.waterGlow, base.waterGlow)
        // Half way through Hell's edge: half way between.
        let edge = zones.atmosphere(base, zones.weights(at: 0.3 * L))
        let mid = (base.zenith + hell.zenith) / 2
        XCTAssertLessThan(simd_distance(edge.zenith, mid), 1e-4)
        // Inside: no sky, sun or weather, its own light, the lamps on, a short fog.
        let inside = zones.atmosphere(base, zones.weights(at: 0.0))
        XCTAssertEqual(inside.sunColor, .zero)
        XCTAssertEqual(inside.stars, 0)
        XCTAssertEqual(inside.rain, 0)
        XCTAssertEqual(inside.night, 1)
        XCTAssertEqual(inside.ambSky, Atmosphere.lin(0xc0c8d0) * 0.8)
        XCTAssertEqual(inside.lampColor, Atmosphere.lin(0xe0e8ff) * 2)
        XCTAssertGreaterThan(inside.fogDensity, base.fogDensity * 3)
        let (w, ceiling, width) = zones.indoors(zones.weights(at: 0.0))
        XCTAssertEqual(w, 1)
        XCTAssertEqual(ceiling, 5)
        XCTAssertEqual(width, 10)
        XCTAssertEqual(zones.indoors(zones.weights(at: 0.5 * L)).weight, 0)
        XCTAssertEqual(zones.clear(at: 0.0), 25)
        XCTAssertEqual(zones.clear(at: 0.5 * L), 0)
        // The same everywhere: worked out twice, the same to the bit.
        for s in stride(from: 0.0, to: L, by: 37) {
            let a = zones.atmosphere(base, zones.weights(at: s)), b = zones.atmosphere(base, zones.weights(at: s))
            XCTAssertEqual(a.zenith, b.zenith)
            XCTAssertEqual(a.sunColor, b.sunColor)
        }
        // Music: Hell's mood once you're more than half in it; the theme's own elsewhere.
        XCTAssertEqual(zones.music(zones.weights(at: 0.6 * L)), .dark)
        XCTAssertNil(zones.music(zones.weights(at: 0.2 * L)))
    }

    func testSkyPicturesGroundRoadAndGates() throws {
        let theme = try XCTUnwrap(read(Self.theme).0)
        let L = 2000.0
        let zones = try XCTUnwrap(ThemeZones(theme: theme, route: "loop", length: L))
        XCTAssertEqual(zones.allSkyPictures, ["peaks.png", "hell.png"])
        XCTAssertEqual(zones.skyPictures(zones.weights(at: 0.2 * L)), ["peaks.png": 1])
        XCTAssertEqual(zones.skyPictures(zones.weights(at: 0.6 * L)), ["hell.png": 1])
        XCTAssertEqual(zones.skyPictures(zones.weights(at: 0.0)), ["": 1], "inside, no picture")
        let edge = zones.skyPictures(zones.weights(at: 0.3 * L))
        XCTAssertEqual(edge["peaks.png"] ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(edge["hell.png"] ?? 0, 0.5, accuracy: 1e-9)
        // The ground by place: Hell's (slot 1) from its edges, with the blend; the indoor zone gives none.
        XCTAssertEqual(zones.placing, [0])
        XCTAssertEqual(zones.placedWeights(at: 0.6 * L), [1])
        XCTAssertEqual(zones.placedWeights(at: 0.2 * L), [0])
        XCTAssertEqual(Double(zones.placedWeights(at: 0.3 * L)[0]), 0.5, accuracy: 1e-6)
        // The road: the indoor zone's floor from its edges exactly.
        XCTAssertEqual(zones.roads.map(\.texture), ["floor.png"])
        XCTAssertEqual(zones.roadSlots, [0, 1])
        XCTAssertEqual(zones.roadSlot(at: 0.95 * L), 1)
        XCTAssertEqual(zones.roadSlot(at: 0.95 * L - 0.01), 0)
        XCTAssertEqual(zones.roadSlot(at: 0.05 * L), 1)
        XCTAssertEqual(zones.roadSlot(at: 0.1 * L), 0)
        // Gates at both of Hell's edges: in at 0.3, out at 0.9.
        let gates = zones.gates
        XCTAssertEqual(gates.map(\.s), [0.3 * L, 0.9 * L])
        XCTAssertEqual(gates.map(\.into), [true, false])
    }

    func testAtmospheresMixFieldByField() {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let b = Atmosphere.make(.night, .rain, azimuth: 1, snowy: false)
        XCTAssertEqual(Atmosphere.mix(a, b, 0).zenith, a.zenith)
        XCTAssertEqual(Atmosphere.mix(a, b, 1).zenith, b.zenith)
        let m = Atmosphere.mix(a, b, 0.25)
        XCTAssertLessThan(simd_distance(m.horizon, a.horizon + (b.horizon - a.horizon) * 0.25), 1e-5)
        XCTAssertEqual(m.night, a.night + (b.night - a.night) * 0.25, accuracy: 1e-5)
        XCTAssertEqual(simd_length(m.sunDir), 1, accuracy: 1e-4)
        XCTAssertEqual(m.lightning, a.lightning, "switches from the nearer")
    }

    // MARK: Checking a map

    func testTheCheckReadsZonesAgainstTheMapAndSkyPicturesMayBeWide() throws {
        var files = try MapWadTests.sample().files
        files["textures/peaks.png"] = MapWadTests.png(2048, 256)
        files["theme.json"] = Data(##"{"sky":{"texture":"peaks.png","height":20},"zones":[{"route":"loop","from":0.2,"to":0.5,"indoors":{},"gate":{"at":"start"}}]}"##.utf8)
        var report = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(report.ok, "\(report.issues.filter { $0.isError })")
        XCTAssertEqual(report.theme?.zones.count, 1)
        XCTAssertEqual(report.textures["peaks.png"], 2048)
        // A zone on a route the map hasn't got.
        files["theme.json"] = Data(##"{"zones":[{"route":"other","from":0.2,"to":0.5}]}"##.utf8)
        report = MapValidation.check(wad: MapWad(files: files))
        XCTAssertFalse(report.ok)
        // A wide texture that isn't a sky picture, and a sky picture that's too wide or not a power of two.
        for (w, h, sky) in [(2048, 256, false), (4096, 256, true), (1000, 250, true), (256, 512, true)] {
            files["textures/peaks.png"] = MapWadTests.png(w, h)
            files["theme.json"] = Data((sky ? ##"{"sky":{"texture":"peaks.png"}}"## : ##"{"ground":{"texture":"peaks.png"}}"##).utf8)
            XCTAssertFalse(MapValidation.check(wad: MapWad(files: files)).ok, "\(w)×\(h) as \(sky ? "sky" : "ground")")
        }
    }

    // MARK: Doors and crowds

    func testADoorSaysHowItOpens() throws {
        let obj = try OBJModel.read(Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\no door\n# pivot -3.4 0 0\n# opens left 6.8 45\nv 0 0 0\nv 1 0 0\nv 0 1 0\nf 4 5 6\no door\n# opens turn -100\nv 0 0 0\nv 1 0 0\nv 0 1 0\nf 7 8 9\n".utf8))
        let doors = obj.parts.filter { $0.name == "door" }
        XCTAssertEqual(doors.count, 2)
        XCTAssertEqual(doors[0].pivot, SIMD3(-3.4, 0, 0))
        XCTAssertEqual(doors[0].opens, OBJModel.Opening(way: .left, amount: 6.8, reach: 45))
        XCTAssertEqual(doors[1].opens, OBJModel.Opening(way: .turn, amount: -100, reach: 30))
        XCTAssertNil(obj.parts[0].opens)
        for bad in ["# opens sideways 2", "# opens up 80", "# opens up 2 500", "# opens up"] {
            XCTAssertThrowsError(try OBJModel.read(Data("o door\n\(bad)\nv 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".utf8)), bad)
        }
    }

    func testAMapsOwnCrowdIsChecked() throws {
        var files = try MapWadTests.sample().files
        files["crowds.json"] = Data(##"{"crowds":{"mars":{"models":["post","base:man"],"flags":0.1},"all":{"models":["post"]}}}"##.utf8)
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: files)).ok)
        for bad in [##"{"crowds":{"moon":{"models":["post"]}}}"##, ##"{"crowds":{"all":{"models":["nobody"]}}}"##, ##"{"crowds":{"all":{"models":[]}}}"##] {
            files["crowds.json"] = Data(bad.utf8)
            XCTAssertFalse(MapValidation.check(wad: MapWad(files: files)).ok, bad)
        }
    }

    func testASkinsArmourAndTheRidersOwnKitAreChecked() throws {
        var files = try MapWadTests.sample().files
        files["skins/red-team.json"] = Data(##"{"name":"Red Team","color":"#7a0c0c","attach":{"helmet":"post","shin-left":"post"}}"##.utf8)
        files["theme.json"] = Data(##"{"youWear":"red-team"}"##.utf8)
        let report = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(report.ok, "\(report.errors)")
        XCTAssertEqual(report.skins["red-team"]?.attach, [.helmet: "post", .shinLeft: "post"])
        XCTAssertEqual(report.theme?.youWear, "red-team")
        // The bots in that skin wear it.
        let cast = try XCTUnwrap(report.cast.first)
        XCTAssertEqual(cast.bot(skin: report.skins["red-team"]).attach[.helmet], "post")
        for (skin, theme) in [(##"{"name":"Red Team","color":"#7a0c0c","attach":{"tail":"post"}}"##, "{}"),
                              (##"{"name":"Red Team","color":"#7a0c0c","attach":{"helmet":"nobody"}}"##, "{}"),
                              (##"{"name":"Red Team","color":"#7a0c0c"}"##, ##"{"youWear":"blue-team"}"##)] {
            files["skins/red-team.json"] = Data(skin.utf8)
            files["theme.json"] = Data(theme.utf8)
            XCTAssertFalse(MapValidation.check(wad: MapWad(files: files)).ok, skin + theme)
        }
        // Too heavy for a field of riders.
        let big = (0..<900).map { "v \($0) 0 0\nv \($0) 1 0\nv \($0) 0 1\nf \(3 * $0 + 1) \(3 * $0 + 2) \(3 * $0 + 3)\n" }.joined()
        files["models/plate.obj"] = Data(big.utf8)
        files["skins/red-team.json"] = Data(##"{"name":"Red Team","color":"#7a0c0c","attach":{"helmet":"plate","torso":"plate","shin-left":"plate"}}"##.utf8)
        files["theme.json"] = Data("{}".utf8)
        XCTAssertFalse(MapValidation.check(wad: MapWad(files: files)).ok, "2,700 triangles of armour")
    }

    func testSkyPicturesAdmittedWithinTheirLimits() throws {
        var budget = MapTextureBudget()
        let size = try budget.admit(MapWadTests.png(2048, 256), name: "sky.png", sky: true)
        XCTAssertEqual(size.width, 2048)
        XCTAssertEqual(size.height, 256)
        XCTAssertEqual(budget.used, 2048 * 256 * 4)
        XCTAssertThrowsError(try budget.admit(MapWadTests.png(2048, 256), name: "wide.png"), "only a sky picture may be wide")
        XCTAssertNil(MapTextureBudget.problem(width: 1024, height: 1024, sky: true))
        XCTAssertNotNil(MapTextureBudget.problem(width: 128, height: 8, sky: true))
    }
}
