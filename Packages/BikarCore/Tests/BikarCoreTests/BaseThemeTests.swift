import Foundation
import XCTest
@testable import BikarCore

/// The blocks of theme.json that Bikar's own theme fills: `textures`, `times`, `rain`, `worlds`, `post`, `biomes` and
/// `shading`. `textures`, `rain`, `worlds` and `biomes` hold no fields yet, so what's inside them is a warning,
/// as any field this version doesn't know is, and nothing changes what a map looks like. Base/theme.json, Bikar's own,
/// reads clean.
final class BaseThemeTests: XCTestCase {
    private func read(_ json: String) -> (MapTheme?, [MapIssue]) {
        MapTheme.read(Data(json.utf8), textures: [], routes: ["loop"])
    }

    func testTheBlocksAreKnownAndEmpty() throws {
        let (t, issues) = read(#"{"textures":{},"times":{},"rain":{},"worlds":{},"post":{},"biomes":{},"shading":{}}"#)
        XCTAssertEqual(issues, [])
        XCTAssertEqual(t, MapTheme(), "empty blocks are the theme with nothing in it")
    }

    func testWhatsInThemIsAWarning() throws {
        let (t, issues) = read(##"{"times":{"noon":{}},"shading":{"mortar":"#8f8775"},"fog":{"far":900},"sparkle":1}"##)
        XCTAssertEqual(t?.fog.far, 900, "the rest of the theme reads as before")
        XCTAssertEqual(Set(issues.map(\.path)), ["theme.json times.noon", "theme.json shading.mortar", "theme.json sparkle"])
        XCTAssertFalse(issues.contains(where: \.isError))
        // A block that isn't an object is wrong, as a look's are.
        XCTAssertTrue(read(#"{"biomes":3}"#).1.contains(where: \.isError))
    }

    /// `post.grade`: each time of day's colour grade, in range; a time or a number left out keeps the engine's own.
    func testTheGradeReads() throws {
        XCTAssertNil(read(#"{"post":{}}"#).0?.post.grade, "without one, the engine's grade")
        let (t, issues) = read(#"{"post":{"grade":{"sunset":{"saturation":1.2,"contrast":0.1,"warmth":0.3},"rain":{"saturation":0.95},"basic":0.8}}}"#)
        XCTAssertEqual(issues, [])
        let g = try XCTUnwrap(t?.post.grade)
        XCTAssertEqual(g.sunset.saturation, 1.2)
        XCTAssertEqual(g.sunset.contrast, 0.1)
        XCTAssertEqual(g.sunset.warmth, 0.3)
        XCTAssertEqual(g.day, MapTheme.Grade.Look(), "a time left out is the engine's own")
        XCTAssertEqual(g.rain?.saturation, 0.95)
        XCTAssertEqual(g.rain?.contrast, 0.085)
        XCTAssertEqual(g.basic, 0.8)
        XCTAssertEqual(g.shoulder, 0.75)
        XCTAssertNil(g.grid)
        for bad in [#"{"post":{"grade":{"day":{"vibrance":4}}}}"#, #"{"post":{"grade":{"day":{"blacks":-0.1}}}}"#,
                    #"{"post":{"grade":{"day":{"exposure":3}}}}"#, #"{"post":{"grade":{"shoulder":0.1}}}"#, #"{"post":{"vignette":2}}"#,
                    #"{"post":{"grade":{"day":{"saturation":2}}}}"#, #"{"post":{"grade":{"night":{"warmth":-1.5}}}}"#,
                    #"{"post":{"grade":{"rain":{"contrast":0.6}}}}"#, #"{"post":{"grade":{"basic":2}}}"#, #"{"post":{"grade":3}}"#] {
            XCTAssertTrue(read(bad).1.contains(where: \.isError), bad)
        }
        XCTAssertEqual(Set(read(#"{"post":{"grade":{"noon":{},"day":{"tint":1}},"grain":1}}"#).1.map(\.path)),
                       ["theme.json post.grade.noon", "theme.json post.grade.day.tint", "theme.json post.grain"])
    }

    /// The finish's other numbers: the dull colours, the darks, exposure and glow, the grid's own look, and the brightest's end.
    func testTheFinishReads() throws {
        let (t, issues) = read(#"{"post":{"grade":{"day":{"vibrance":0.7,"blacks":0.25,"exposure":1.1,"bloom":0.7},"grid":{"bloom":1.3},"shoulder":0.8,"hue":0.6},"vignette":0.2}}"#)
        XCTAssertEqual(issues, [])
        let g = try XCTUnwrap(t?.post.grade)
        XCTAssertEqual([g.day.vibrance, g.day.blacks, g.day.exposure, g.day.bloom], [0.7, 0.25, 1.1, 0.7])
        XCTAssertEqual([g.grid?.bloom, g.shoulder, g.hue, t?.post.vignette], [1.3, 0.8, 0.6, 0.2])
        XCTAssertEqual(g.sunset, MapTheme.Grade.Look())
        XCTAssertEqual(g.day.towards(g.sunset, 0.5).vibrance, 0.35, accuracy: 1e-9)
    }

    /// `shading.lake`: the colour of a lake's water; without it, the sea's.
    func testTheLakesColourReads() {
        let (t, issues) = read(##"{"shading":{"lake":"#325558"}}"##)
        XCTAssertEqual(issues, [])
        XCTAssertEqual(t?.shading.lake, 0x325558)
        XCTAssertNil(read(#"{"shading":{}}"#).0?.shading.lake)
        XCTAssertTrue(read(#"{"shading":{"lake":"blue"}}"#).1.contains(where: \.isError))
    }

    /// `shading.tints`: the shaders' own colours, three numbers each; one left out is Bikar's own.
    func testTheShadersTintsRead() throws {
        let (t, issues) = read(#"{"shading":{"tints":{"grid-line":[0.2,1,0.3],"dry-turf":[1,0.5,-1]}}}"#)
        XCTAssertEqual(issues, [])
        XCTAssertEqual(t?.shading.tint(.gridLine), [0.2, 1, 0.3])
        XCTAssertEqual(t?.shading.tint(.dryTurf), [1, 0.5, -1])
        XCTAssertEqual(t?.shading.tint(.gridWide), MapTheme.Shading.Tint.gridWide.standard)
        XCTAssertFalse(read(#"{"shading":{"tints":{"grid-lime":[0,1,0]}}}"#).1.isEmpty)
        for bad in ["[1,1]", "[1,1,9]", "\"#ffffff\"", "[1,1,\"a\"]"] {
            XCTAssertTrue(read(#"{"shading":{"tints":{"aurora":"# + bad + "}}}").1.contains(where: \.isError), bad)
        }
    }

    /// `shading.build`: the building materials' photographs, by material, each with its numbers in range.
    func testBuildPhotosRead() throws {
        let (t, issues) = read(#"{"shading":{"build":{"photos":"base:build-photos.png","normals":"base:build-photos-n.png","materials":{"brick":{"tile":1,"chroma":0.6,"weather":0.35},"stone-slab":{"tile":4.5,"bump":0}}}}}"#)
        XCTAssertEqual(issues, [])
        let b = try XCTUnwrap(t?.shading.build)
        XCTAssertEqual(b.photos, "base:build-photos.png")
        XCTAssertEqual(b.normals, "base:build-photos-n.png")
        XCTAssertEqual(b.materials["brick"], BuildPhoto(tile: 1, contrast: 1, chroma: 0.6, bump: 1, weather: 0.35))
        XCTAssertEqual(b.materials["stone-slab"]?.bump, 0)
        XCTAssertEqual(b.materials["stone-slab"]?.weather, 0, "no weather unless it says so")
        XCTAssertNil(b.materials["flint"], "a material left out keeps its drawn pattern")
        // A material that isn't one, a number out of range, a picture that isn't one, or no atlas, is an error.
        for bad in [#"{"shading":{"build":{"photos":"base:a.png","materials":{"marble":{}}}}}"#,
                    #"{"shading":{"build":{"photos":"base:a.png","materials":{"brick":{"tile":0}}}}}"#,
                    #"{"shading":{"build":{"photos":"base:a.png","materials":{"brick":{"chroma":2}}}}}"#,
                    #"{"shading":{"build":{"photos":"a.jpg"}}}"#,
                    #"{"shading":{"build":{"materials":{}}}}"#] {
            XCTAssertTrue(read(bad).1.contains(where: \.isError), bad)
        }
        // A field it doesn't know is a warning.
        XCTAssertEqual(read(#"{"shading":{"build":{"photos":"base:a.png","sheen":1}}}"#).1.map(\.path), ["theme.json shading.build.sheen"])
    }

    /// `shading.road`: the roads' pictures, by what they're of, each going a whole number of times into the length after
    /// which a road's pattern starts again (or its pieces would show a seam where they join).
    func testRoadPhotosRead() throws {
        let (t, issues) = read(#"{"shading":{"road":{"tarmac":{"texture":"base:road-tarmac.png","normal":"base:road-tarmac-n.png","tile":1.2,"contrast":0.9},"boardwalk":{"texture":"base:planks-weathered.png","tile":1,"bump":0.5,"turned":true}}}}"#)
        XCTAssertEqual(issues, [])
        let r = try XCTUnwrap(t?.shading.road)
        XCTAssertEqual(r.looks[.tarmac], RoadPhotos.Look(texture: "base:road-tarmac.png", normal: "base:road-tarmac-n.png", tile: 1.2, contrast: 0.9))
        XCTAssertEqual(r.looks[.boardwalk]?.turned, true)
        XCTAssertNil(r.looks[.gravel])
        for bad in [#"{"tile":2}"#, #"{"texture":"a.jpg","tile":2}"#, #"{"texture":"base:a.png","tile":7}"#, #"{"texture":"base:a.png","tile":2,"bump":9}"#] {
            XCTAssertTrue(read(#"{"shading":{"road":{"tarmac":"# + bad + "}}}").1.contains(where: \.isError), bad)
        }
        XCTAssertEqual(read(#"{"shading":{"road":{"ice":{}}}}"#).1.map(\.path), ["theme.json shading.road.ice"])
    }

    /// Its pictures (the ground's kinds) are Base's own textures, as a map's theme names its own.
    func testBasesOwnThemeReads() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")
        let textures = Set(try FileManager.default.contentsOfDirectory(atPath: resources.appendingPathComponent(BaseFolder.textures).path))
        let (t, issues) = MapTheme.read(try Data(contentsOf: BaseFolder.book("theme.json", in: resources)), textures: textures)
        XCTAssertEqual(issues, [])
        XCTAssertNotNil(t)
        XCTAssertEqual(Set(t?.ground.kinds?.looks.keys.map(\.rawValue) ?? []), Set(GroundKinds.Kind.allCases.map(\.rawValue)),
                       "Base gives every kind of ground its pictures")
        XCTAssertEqual(Set(t?.shading.road?.looks.keys.map(\.rawValue) ?? []), Set(RoadPhotos.Part.allCases.map(\.rawValue)), "and every road")
        for look in (t?.shading.road?.looks ?? [:]).values {
            for name in [look.texture, look.normal].compactMap({ $0 }) { XCTAssertTrue(textures.contains(String(name.dropFirst(5))), name) }
        }
    }
}
