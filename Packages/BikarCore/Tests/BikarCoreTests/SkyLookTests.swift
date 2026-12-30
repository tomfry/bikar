import Foundation
import XCTest
#if canImport(simd)
import simd
#endif
@testable import BikarCore

/// theme.json's `times` and `sun.disc`, and which skies a world has by them (`SkyLook`).
final class SkyLookTests: XCTestCase {
    private func read(_ json: String) -> (MapTheme?, [MapIssue]) {
        MapTheme.read(Data(json.utf8), textures: [], routes: ["loop"])
    }

    private func luma(_ c: SIMD3<Float>) -> Float { c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722 }

    private func base() throws -> MapTheme.Times {
        let content = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")
        let textures = Set(try FileManager.default.contentsOfDirectory(atPath: content.appendingPathComponent(BaseFolder.textures).path))
        return try XCTUnwrap(MapTheme.read(try Data(contentsOf: BaseFolder.book("theme.json", in: content)), textures: textures).0?.times)
    }

    func testTimesRead() throws {
        let (t, issues) = read(##"{"times":{"sunset":{"horizon":"#f2a877","sun":{"strength":0.5,"size":2,"disc":"plain"},"ambient":{"ground":"#808080","groundStrength":0.5},"haze":0.001}}}"##)
        XCTAssertEqual(issues, [])
        let p = try XCTUnwrap(t?.times.presets[.sunset])
        XCTAssertNil(t?.times.presets[.day])
        var a = Atmosphere.make(.sunset, .clear, azimuth: 0, snowy: false)
        let was = a
        p.apply(to: &a, time: .sunset)
        XCTAssertEqual(a.horizon, Atmosphere.lin(0xf2a877))
        XCTAssertEqual(a.zenith, was.zenith, "what it leaves out stays")
        XCTAssertEqual(a.sunColor, was.sunColor * 0.5, "a strength with no colour is times Bikar's own")
        XCTAssertEqual(a.ambSky, was.ambSky)
        XCTAssertEqual(a.ambGround, Atmosphere.lin(0x808080) * 0.5)
        XCTAssertEqual(a.discRadius, .pi / 180, accuracy: 1e-6)
        XCTAssertEqual(a.discStyle, 0)
        XCTAssertEqual(a.fogDensity, 0.001)
    }

    func testWhatsWrongInThem() {
        for bad in [#"{"times":{"day":{"sun":{"size":0}}}}"#, #"{"times":{"day":{"haze":1}}}"#, #"{"times":{"day":{"zenith":"blue"}}}"#,
                    #"{"times":{"day":3}}"#, #"{"sun":{"disc":"square"}}"#,
                    #"{"zones":[{"route":"loop","from":0,"to":0.5,"sun":{"disc":"retro"}}]}"#] {
            XCTAssertTrue(read(bad).1.contains(where: \.isError), bad)
        }
        XCTAssertEqual(read(#"{"times":{"day":{"moons":2}}}"#).1.map(\.path), ["theme.json times.day.moons"])
    }

    func testWhichSkiesAWorldHas() throws {
        let base = try base()
        func style(_ biomes: [Biome], _ json: String? = nil, mars: Bool = false) -> Float {
            SkyLook(biomes: biomes, mars: mars, theme: json.flatMap { read($0).0 }, base: base).sky(.sunset, .clear, azimuth: 0, snowy: false, mars: mars).discStyle
        }
        XCTAssertEqual(style([.village, .alpine]), 0, "a round sun in real country")
        XCTAssertEqual(style([.coast, .grid]), 0, "and on a tour that passes through the grid")
        XCTAssertEqual(style([.grid]), 1, "the grid keeps its striped one")
        XCTAssertEqual(style([.village], #"{"pixelArt":true}"#), 1, "so does pixel art")
        XCTAssertEqual(style([.village], #"{"pixelArt":true,"sun":{"disc":"plain"}}"#), 0, "unless it says")
        XCTAssertEqual(style([.village], #"{"sun":{"disc":"retro"}}"#), 1)
        // The map's own go over Bikar's.
        let own = SkyLook(biomes: [.village], mars: false, theme: read(##"{"times":{"sunset":{"zenith":"#102030"}}}"##).0, base: base)
            .sky(.sunset, .clear, azimuth: 0, snowy: false, mars: false)
        XCTAssertEqual(own.zenith, Atmosphere.lin(0x102030))
        XCTAssertEqual(own.discStyle, 0)
        // Mars and the arcade keep the engine's own skies.
        for (biomes, mars) in [([Biome.mars], true), ([.grid], false)] {
            for t in TimeOfDay.allCases {
                for w in [Weather.clear, .rain] {
                    let a = SkyLook(biomes: biomes, mars: mars, theme: nil, base: base).sky(t, w, azimuth: 0.3, snowy: false, mars: mars)
                    let b = Atmosphere.make(t, w, azimuth: 0.3, snowy: false, mars: mars)
                    XCTAssertEqual(a.horizon, b.horizon)
                    XCTAssertEqual(a.ground, b.ground)
                    XCTAssertEqual(a.sunColor, b.sunColor)
                    XCTAssertEqual(a.fogDensity, b.fogDensity)
                    XCTAssertEqual(a.discRadius, b.discRadius)
                }
            }
        }
    }

    /// Past the last of the land and the sea there's haze, not a dark band: below the horizon is the horizon's colour.
    func testBelowTheHorizonIsHaze() throws {
        let look = SkyLook(biomes: [.coast], mars: false, theme: nil, base: try base())
        for t in TimeOfDay.allCases {
            for w in [Weather.clear, .rain] {
                var a = look.sky(t, w, azimuth: 0, snowy: false, mars: false)
                look.below(&a)
                XCTAssertGreaterThan(luma(a.ground), luma(a.horizon) * 0.9, "\(t) \(w)")
                XCTAssertLessThan(luma(a.ground), luma(a.horizon), "\(t) \(w)")
            }
        }
        // Mars too, a dust storm's sky as well.
        let mars = SkyLook(biomes: [.mars], mars: true, theme: nil, base: try base())
        for t in TimeOfDay.allCases {
            for w in [Weather.clear, .rain] {
                var a = mars.sky(t, w, azimuth: 0, snowy: false, mars: true)
                mars.below(&a)
                XCTAssertGreaterThan(luma(a.ground), luma(a.horizon) * 0.9, "Mars \(t) \(w)")
            }
        }
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let was = a.ground
        SkyLook.arcade.below(&a)
        XCTAssertEqual(a.ground, was)
    }

    /// By day, a wall in the shade has between a fifth and two fifths of the light of one in the sun, and isn't blue.
    func testTheShadeByDayIsLit() {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let shade = (a.ambSky + a.ambGround) / 2
        let lit = shade + a.sunColor * 0.5
        XCTAssertGreaterThan(luma(shade) / luma(lit), 0.2)
        XCTAssertLessThan(luma(shade) / luma(lit), 0.4)
        XCTAssertGreaterThan(shade.x / shade.z, 0.6)
        // On the level, bright (about 1.5 in red under this sun), and dull in the rain.
        XCTAssertEqual(a.sunColor.x * a.sunDir.y + a.ambSky.x, 1.51, accuracy: 0.05)
        XCTAssertLessThan(luma(Atmosphere.make(.day, .rain, azimuth: 0, snowy: false).ambGround), luma(a.ambGround) * 0.5)
    }

    /// How dark, how blue and how soft the shade is (`shading.shade`): as given, the standard where left out, never out of range.
    func testTheShadesNumbers() throws {
        let all = try XCTUnwrap(read(##"{"shading":{"shade":{"lift":3,"strength":0.72,"lowStrength":0.8,"sky":0.06,"lowSky":0.1,"soft":1.6,"hill":0.7}}}"##).0?.shading.shade)
        XCTAssertEqual(all.lowSky, 0.1)
        XCTAssertEqual(all.lowStrength, 0.8)
        XCTAssertEqual(all.hill, 0.7)
        XCTAssertEqual([all.lift, all.bounce, all.strength, all.sky, all.soft], [3, 0.3, 0.72, 0.06, 1.6])
        let none = try XCTUnwrap(read(##"{"shading":{"shade":{}}}"##).0?.shading.shade)
        XCTAssertEqual([none.strength, none.sky, none.soft], [0.54, 0.03, 2.5])
        XCTAssertNil(none.lowSky)
        XCTAssertNil(none.lowStrength)
        XCTAssertEqual(none.hill, 1)
        for bad in ["\"strength\":1", "\"sky\":0.5", "\"lowSky\":0.5", "\"hill\":2", "\"soft\":0"] {
            XCTAssertNil(read("{\"shading\":{\"shade\":{\(bad)}}}").0, bad)
        }
    }

    /// No stars while the sun is up, on Earth or Mars, but over the arcade's dusk.
    func testStarsWaitForTheNight() {
        for mars in [false, true] {
            let look = SkyLook(biomes: [mars ? .mars : .village], mars: mars, theme: nil, base: nil)
            for t in TimeOfDay.allCases {
                XCTAssertEqual(look.sky(t, .clear, azimuth: 0, snowy: false, mars: mars).stars > 0, t == .night, "\(t)")
            }
        }
        XCTAssertGreaterThan(SkyLook.arcade.sky(.sunset, .clear, azimuth: 0, snowy: false, mars: false).stars, 0)
    }

    /// `band` is the sky's colour between the horizon's and the zenith's, and `water` the sea's; a map with a sky of its own
    /// blends its own two evenly, and rain greys the band.
    func testTheSkysBandAndTheSea() throws {
        let (t, issues) = read(##"{"times":{"day":{"zenith":"#0000ff","horizon":"#ffffff","band":"#4080c0","water":"#0a6fae","clouds":{"cover":0.3}}}}"##)
        XCTAssertEqual(issues, [])
        let times = try XCTUnwrap(t?.times)
        func sky(_ weather: Weather, _ json: String? = nil) -> Atmosphere {
            SkyLook(biomes: [.coast], mars: false, theme: json.flatMap { read($0).0 }, base: times).sky(.day, weather, azimuth: 0, snowy: false, mars: false)
        }
        let a = sky(.clear)
        XCTAssertLessThan(simd_distance((a.zenith + a.horizon) / 2 + a.bow, Atmosphere.lin(0x4080c0)), 1e-5)
        XCTAssertEqual(a.water, Atmosphere.lin(0x0a6fae))
        XCTAssertEqual(a.clouds, 0.3)
        XCTAssertLessThan(simd_length(sky(.rain).bow), simd_length(a.bow) * 0.5)
        XCTAssertEqual(sky(.clear, ##"{"times":{"day":{"horizon":"#808080"}}}"##).bow, .zero)
        var own = a
        try XCTUnwrap(read(##"{"sky":{"zenith":"#102030"}}"##).0).apply(to: &own)
        XCTAssertEqual(own.bow, .zero)
        XCTAssertEqual(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).bow, .zero)
    }

    /// `distance` is what far country takes on and `clear` the metres before it begins; a map's own fog or horizon is all its
    /// distance has, rain greys it, and a dust storm leaves no clear air.
    func testTheDistanceAndTheClearAir() throws {
        let (t, issues) = read(##"{"times":{"day":{"horizon":"#a0d0f0","distance":"#6090d0","clear":120}}}"##)
        XCTAssertEqual(issues, [])
        let times = try XCTUnwrap(t?.times)
        func sky(_ weather: Weather, _ json: String? = nil) -> Atmosphere {
            let theme = json.flatMap { read($0).0 }
            var a = SkyLook(biomes: [.coast], mars: false, theme: theme, base: times).sky(.day, weather, azimuth: 0, snowy: false, mars: false)
            theme?.apply(to: &a)
            return a
        }
        let a = sky(.clear), wet = sky(.rain)
        XCTAssertEqual(a.air, Atmosphere.lin(0x6090d0))
        XCTAssertEqual(a.fogNear, 120)
        XCTAssertLessThan(wet.fogNear, 60)
        XCTAssertLessThan(wet.air.z - wet.air.x, (a.air.z - a.air.x) * 0.5)
        let own = sky(.clear, ##"{"fog":{"color":"#804020","far":900}}"##)
        XCTAssertEqual(own.air, Atmosphere.lin(0x804020))
        XCTAssertEqual(own.fogNear, 0)
        XCTAssertEqual(sky(.clear, ##"{"sky":{"horizon":"#ff0000"},"fog":{"color":"#00ff00","near":50}}"##).air, Atmosphere.lin(0x00ff00))
        XCTAssertEqual(sky(.clear, ##"{"times":{"day":{"horizon":"#808080"}}}"##).distance, nil)
        let plain = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        XCTAssertLessThan(simd_distance(plain.air, (plain.horizon + plain.zenith) / 2), 1e-6)
        var storm = a
        storm.addDustStorm()
        XCTAssertEqual(storm.fogNear, 0)
        for bad in [##"{"times":{"day":{"clear":-1}}}"##, ##"{"times":{"day":{"distance":"blue"}}}"##] { XCTAssertNil(read(bad).0, bad) }
    }

    /// Bikar's own day is vivid: a deep blue overhead, a blue shade, and a sun warmer than it. Its night is indigo, not black.
    func testBikarsOwnDayAndNight() throws {
        let look = SkyLook(biomes: [.coast], mars: false, theme: nil, base: try base())
        let day = look.sky(.day, .clear, azimuth: 0, snowy: false, mars: false)
        XCTAssertGreaterThan(day.zenith.z, day.zenith.x * 20)
        XCTAssertGreaterThan(day.ambSky.z, day.ambSky.x * 1.5)
        XCTAssertGreaterThan(day.sunColor.x, day.sunColor.z * 1.2)
        XCTAssertLessThan(day.sunColor.x * day.sunDir.y + day.ambSky.x, 1.75, "and pale stone isn't burnt out")
        // The sun does the lighting: the sky's own share of the light on level ground is under a quarter, and the shade blue.
        XCTAssertLessThan(luma(day.ambSky), luma(day.sunColor) * day.sunDir.y * 0.33)
        XCTAssertLessThan(luma(day.ambGround), luma(day.sunColor) * day.sunDir.y * 0.33)
        XCTAssertGreaterThan(luma(day.ambSky), 0.1, "but it's lit")
        let night = look.sky(.night, .clear, azimuth: 0, snowy: false, mars: false)
        XCTAssertGreaterThan(night.zenith.z, 0.03)
        XCTAssertGreaterThan(night.zenith.x, night.zenith.y * 0.9)
    }
}
