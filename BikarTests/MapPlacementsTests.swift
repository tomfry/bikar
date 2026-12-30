import Foundation
import SceneKit
import Testing
import simd
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The placement engine on an added map (`MapPlacements`): a `.bikarwad`'s props.json and scenes, its own models and
/// the base's, drawn in its world: at a spot, along its route (and bent to it), scattered, a scene's pieces, and the
/// ground's scenery kept out of their clearings.
@MainActor struct MapPlacementsTests {
    /// The roadside sets nothing down where the map has put something of its own and keeps the ground clear: the filling
    /// station by the desert road stands alone.
    @Test func theRoadsideKeepsOffTheMapsOwn() throws {
        let w = try #require(Atlas.world("corniche")), placed = MapPlacements.plan(w)
        #expect(placed.copies.contains { $0.clear > 20 })
        for site in RoadsideScenes.plan(w).sites { #expect(!placed.clears(site.p), "\(site.kind) at \(site.p)") }
    }

    /// The example map (Inferno Run) with a props.json and a scene of its own, added as a rider adds a map.
    @Test func anAddedMapsPropsAreDrawn() throws {
        let url = try #require(Bundle.main.url(forResource: "inferno-run", withExtension: MapWad.fileExtension))
        var files = try MapWad.decode(Data(contentsOf: url)).files
        // Changing a signed map makes another map: its signature (by the maintainer, on the example) no longer matches,
        // so it's dropped here, as a maker editing a copy would before signing it again.
        files[MapWad.signaturesEntry] = nil
        files["models/post.obj"] = Data("""
        v -0.2 0 -1
        v 0.2 0 -1
        v 0.2 2 -1
        v -0.2 2 -1
        v -0.2 0 1
        v 0.2 0 1
        v 0.2 2 1
        v -0.2 2 1
        usemtl stone
        f 1 2 3 4
        f 6 5 8 7
        f 2 6 7 3
        f 5 1 4 8
        """.utf8)
        files["materials.json"] = Data(##"{ "materials": { "stone": { "color": "#808080" }, "flame": { "color": "#ffb030", "glow": 2 } } }"##.utf8)
        files["scenes/yard.json"] = Data(#"{ "pieces": [ { "model": "post", "at": [0, 0] }, { "model": "base:village-bench", "at": [3, 1], "yaw": 90 } ] }"#.utf8)
        var warnings: [MapIssue] = []
        let first = try #require(try MapFile(data: files["map.json"]!, warnings: &warnings).routes.first?.id)
        files["props.json"] = Data("""
        { "props": [
          { "model": "post", "along": { "route": "\(first)", "from": 0, "to": 0.2, "every": 50, "side": "both", "offset": 9 } },
          { "model": "post", "along": { "route": "\(first)", "from": 0.3, "to": 0.35, "side": "left", "offset": 8, "bend": true } },
          { "scene": "yard", "at": [0, 0], "clear": 20 },
          { "model": "base:rock", "scatter": { "centre": [0, 0], "radius": 300, "count": 40, "seed": 2 } }
        ] }
        """.utf8)
        let wad = MapWad(files: files)
        let report = MapValidation.check(wad: wad)
        #expect(report.errors.isEmpty, "\(report.errors)")
        let design = try #require(report.wadDesigns.first)
        // Where the app keeps an added map: Application Support/Maps/<its ID>/.
        let maps = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Maps")
        let dir = maps.appendingPathComponent(wad.contentID)
        try wad.writeFolder(dir)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(MapPlacements.installedFolder(design.id)?.standardizedFileURL.path == dir.standardizedFileURL.path)
        MapLibrary.addCustom(report.wadDesigns)
        defer { MapLibrary.removeCustom(ids: report.wadDesigns.map(\.id)) }
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 20, seed: 3, mapID: design.id), ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let plan = MapPlacements.plan(w)
        let content = try #require(plan.content)
        #expect(content.scenes["yard"]?.pieces.count == 2)
        // Along a fifth of the lap both sides every 50 m, the bent segments end to end (2 m each) for a twentieth,
        // the scene, and the rocks (never on the road).
        let along = plan.copies.filter { $0.placement == 0 }.count, bent = plan.copies.filter { $0.bend != nil }.count
        let L = w.route.main.length
        #expect(abs(along - 2 * (Int(L * 0.2 / 50) + 1)) <= 2, "\(along) along \(L) m")
        #expect(abs(bent - Int((L * 0.05 / 2).rounded(.up))) <= 1, "\(bent) bent")
        #expect(plan.copies.filter { $0.placement == 3 }.count == 40)
        let yard = try #require(plan.copies.first { $0.placement == 2 })
        #expect(plan.clears(yard.at + SIMD2(5, 5)) && !plan.clears(yard.at + SIMD2(30, 0)))
        let built = MapPlacements.build(w)
        let post = try #require(ModelLibrary.model(content.library + ":post"))
        #expect(built.triangles >= (along + bent + 1) * post.triangles + 40)
        // A bent post's corners follow the road: each copy's foot within its offset (and half its width) of the road.
        for copy in plan.copies.prefix(40) where copy.bend != nil {
            let b = copy.bend!
            let p = bentPoint(SIMD3(0, 0, 0), road: w.route.main, bend: b, z: -1...1, scale: 1, lift: 0)
            let s = (b.s + 1).truncatingRemainder(dividingBy: L)
            #expect(abs(simd_distance(SIMD2(p.x, p.z), w.route.main.position(s)) - 8) < 0.05)
            #expect(abs(p.y - w.route.main.height(s)) < 1e-3)
        }
    }

    /// The example map as it comes (Inferno Run): its own textures on its models, ground and road, within
    /// its budget; its cells drawn in full near and in their far versions beyond; its riders in their skins and
    /// their armour, and no pressure suits on its Mars.
    @Test func anAddedMapsTexturesFarVersionsAndRiders() throws {
        let url = try #require(Bundle.main.url(forResource: "inferno-run", withExtension: MapWad.fileExtension))
        let wad = try MapWad.decode(Data(contentsOf: url))
        let report = MapValidation.check(wad: wad)
        #expect(report.errors.isEmpty, "\(report.errors)")
        let design = try #require(report.wadDesigns.first)
        let maps = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Maps")
        let dir = maps.appendingPathComponent(wad.contentID)
        try wad.writeFolder(dir)
        defer { try? FileManager.default.removeItem(at: dir); ModelLibrary.release() }
        MapLibrary.addCustom(report.wadDesigns)
        defer { MapLibrary.removeCustom(ids: report.wadDesigns.map(\.id)) }
        ModelLibrary.release()
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 20, seed: 3, mapID: design.id), ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let library = try #require(MapPlacements.library(design))
        // Textures: decoded once each, within the map's budget; one past the rules isn't drawn. (The keep's scorched
        // brick, and Hell's cracked earth, the top level's ground.)
        let brick = try #require(MapTextures.image(library, "scorched-brick.png"))
        #expect(brick.width == 64 && brick.height == 64)
        #expect(MapTextures.image(library, "cracked-earth.png", ground: true)?.width == 128)
        #expect(MapTextures.image(library, "no-such.png") == nil)
        #expect(MapTextures.used(library) > 0 && MapTextures.used(library) <= MapWadLimits.standard.textureBytes)
        let built = MapPlacements.build(w)
        #expect(!built.cells.isEmpty)
        let slots = Set(built.cells.flatMap { $0.near.keys })
        #expect(slots.contains(.textured(ModelLibrary.Sink.key("keep-brick.png", glow: false))), "brick walls in their texture")
        // The small glowing pictures (screens, ceiling lights, runes, door signs) share one atlas.
        #expect(slots.contains(.textured(ModelLibrary.Sink.key("glows.png", glow: true))), "runes and screens burning in theirs")
        // Far versions where a cell's models have them, much lighter than the full ones.
        #expect(built.cells.contains { $0.far != nil })
        #expect(built.farTriangles > 0 && built.farTriangles < built.triangles / 2, "\(built.farTriangles) of \(built.triangles)")
        // The lava falls fall as lava.
        #expect(!built.falls.isEmpty)
        // Riders in their skins: the cast, their bodysuits' picture, and no Mars pressure suit anywhere.
        let bots = design.castBots(count: 6)
        #expect(bots.count == 6)
        let servo = try #require(bots.first { $0.name == "Servo" })
        // The ride names the skin's pictures (`RiderLook`); the engine reads them from the map's textures.
        let look = RiderNode.Look(RideEngine.look(for: servo, design: design))
        #expect(look.jerseyImage != nil && look.pixelArt)
        // Everyone's in trooper armour: the cast, one of Bikar's own riders and everyone on the podium.
        let mara = try #require(BotProfile.find("mara"))
        for bot in bots + [mara] {
            let look = RiderNode.Look(RideEngine.look(for: bot, design: design))
            #expect(look.jerseyImage != nil && look.armour.count == 8, "\(bot.name)")
            // Seen on them close to, in the pack and up the road: eight pieces on the body and the two shins, and close to
            // the helmet on its own, which turns with the head.
            let rider = RiderNode(look: look, label: nil)
            for d: Float in [5, 30, 120] {
                for _ in 0..<2 { rider.setCameraDistance(d) }
                var shown = 0
                rider.root.enumerateHierarchy { n, _ in if n.name == "armour", !n.isHidden { shown += 1 } }
                #expect(shown == (d == 5 ? 4 : 3), "\(bot.name) at \(d) m")
            }
        }
        #expect(RideEngine.look(for: mara, design: design, mapKit: false).armour.isEmpty, "unless you keep your own kit")
        #expect(RideEngine.look(for: servo, design: design, mapKit: false).armour.count == 8, "the cast's skins are theirs")
        let rows = ["cast-rivet", "you", "0a1b"].enumerated().map { ResultRow(id: $1, name: $1, emoji: "", colorHex: 0, isUser: $1 == "you", time: nil, position: $0 + 1) }
        var record = RideRecord(id: UUID(), date: Date(), courseName: "", courseSubtitle: "", courseType: .rolling, movingTime: 600, distance: 5000, ascent: 0,
                                avgPower: 200, normalizedPower: 200, maxPower: 400, avgCadence: 90, kilojoules: 120, tss: 15, intensityFactor: 0.8, ftp: 250,
                                fieldSize: 3, results: rows, completed: true)
        #expect(record.mapLook(rows[0], mapKit: true) == nil, "a ride whose map isn't known")
        record.courseKey = "solo|race|\(design.id)|1"
        #expect(rows.allSatisfy { record.mapLook($0, mapKit: true)?.armour.count == 8 })
        #expect(rows.map { record.mapLook($0, mapKit: false) != nil } == [true, false, false], "the cast alone")
        #expect(w.plan.isMars, "Inferno Run's country is Mars")
        #expect(WarpGates.of(w).realms == [.home], "but a map with skins keeps its riders in them")
        // Its road and ground: the theme's colour and texture. (The top level, Hell, leaves its road white: the
        // road is hell-road.png's own colours.)
        #expect(w.groundTextured)
        #expect(w.roadColour(.tarmac, .mars) == Atmosphere.lin(0xFFFFFF))
        // Let go of with its world (the app's release hook): its models and textures.
        ModelLibrary.release()
        #expect(MapTextures.used(library) == 0)
        #expect(!ModelLibrary.isLoaded(library + ":rampart"))
    }

    /// A moving model (life.json's `moving`) placed by props.json, at a spot, scattered or in a scene, moves where it
    /// stands: each copy a node of its own, not baked into the cells. A grazing one wanders round its spot, on the
    /// ground, and dips its `head` part (a node of its own at its pivot) while it stands.
    @Test func placedCopiesOfAMovingModelGraze() throws {
        var files = try MapTemplate.make(id: "graze-test").files
        files["models/grazer.obj"] = Data("""
        v -0.3 0.5 -0.5
        v 0.3 0.5 -0.5
        v 0.3 1 -0.5
        v -0.3 1 -0.5
        f 1 2 3 4
        o head
        # pivot 0 1 -0.5
        v -0.1 0 -0.3
        v 0.1 0 -0.3
        v 0.1 0.2 -0.3
        v -0.1 0.2 -0.3
        f 5 6 7 8
        """.utf8)
        files["life.json"] = Data(#"{ "moving": [{ "model": "grazer", "graze": { "radius": 3, "pace": 1, "pause": 2, "dip": 45 } }] }"#.utf8)
        files["scenes/pen.json"] = Data(#"{ "pieces": [ { "model": "grazer", "at": [2, 0] }, { "model": "base:village-bench", "at": [-2, 0] } ] }"#.utf8)
        files["props.json"] = Data(#"""
        { "props": [ { "model": "grazer", "scatter": { "centre": [0, 0], "radius": 200, "count": 5, "seed": 3 } },
                     { "scene": "pen", "at": [60, 60] } ] }
        """#.utf8)
        let wad = MapWad(files: files)
        let report = MapValidation.check(wad: wad)
        #expect(report.errors.isEmpty, "\(report.errors)")
        let design = try #require(report.wadDesigns.first)
        let maps = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Maps")
        let dir = maps.appendingPathComponent(wad.contentID)
        try wad.writeFolder(dir)
        defer { try? FileManager.default.removeItem(at: dir); ModelLibrary.release() }
        MapLibrary.addCustom(report.wadDesigns)
        defer { MapLibrary.removeCustom(ids: report.wadDesigns.map(\.id)) }
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 20, seed: 3, mapID: design.id), ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let library = try #require(MapPlacements.library(design))
        let built = MapPlacements.build(w)
        #expect(built.moving.count == 6, "five scattered and the pen's")
        #expect(built.moving.allSatisfy { $0.model == library + ":grazer" })
        #expect(built.triangles > 0, "the pen's bench, baked as ever")
        // A copy: its head at its pivot; over a minute it wanders (never further than its radius), stands with its head
        // down, and keeps to the ground.
        let m = try #require(built.moving.first)
        let mats = WorldMaterials(w.atmosphere, fogBase: 0, grid: false)
        let parent = SCNNode()
        let copy = MapLife.Copies.copy(m.model, m.transform, design: design, mats: mats, ground: { w.ground($0, $1).h })
        parent.addChildNode(copy)
        let head = try #require(copy.childNode(withName: "head", recursively: false))
        #expect(simd_distance(head.simdPosition, SIMD3(0, 1, -0.5)) < 1e-5)
        let home = m.transform.columns.3, size = simd_length(SIMD3(m.transform.columns.0.x, m.transform.columns.0.y, m.transform.columns.0.z))
        var moved: Float = 0, dipped: Float = 0
        for i in 0..<240 {
            MapLife.Copies.update(1_763_000_000 + Double(i) / 4)
            let p = copy.simdTransform.columns.3
            let away = simd_distance(SIMD2(p.x, p.z), SIMD2(home.x, home.z))
            #expect(away <= 3 * size + 1e-3)
            moved = max(moved, away)
            #expect(abs(p.y - w.ground(p.x, p.z).h) < 0.15, "on the ground where it is")
            dipped = max(dipped, 2 * acos(min(1, abs(head.simdOrientation.real))))
        }
        #expect(moved > 0.2, "it wanders")
        #expect(abs(dipped - .pi / 4) < 0.01, "and grazes, its head down 45°")
    }

    /// A texture whose header breaks the rules is refused before it's decoded, and the map's others still draw.
    @Test func aTextureOverItsLimitsIsRefused() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("textures"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir); MapTextures.release() }
        // A real 32 px PNG, and one claiming 2048 px (too big for anything but the ground).
        let ok = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .pngData { $0.cgContext.setFillColor(UIColor.red.cgColor); $0.cgContext.fill(CGRect(x: 0, y: 0, width: 32, height: 32)) }
        try ok.write(to: dir.appendingPathComponent("textures/ok.png"))
        var big = ok
        big.replaceSubrange(16..<24, with: [0, 0, 8, 0, 0, 0, 8, 0])
        try big.write(to: dir.appendingPathComponent("textures/big.png"))
        ModelLibrary.register("test-textures", folder: dir)
        #expect(MapTextures.image("test-textures", "ok.png")?.width == 32)
        #expect(MapTextures.image("test-textures", "big.png") == nil)
        #expect(MapTextures.used("test-textures") == 32 * 32 * 4, "the refused one took nothing")
    }

    /// A billboard's picture reads left to right, the right way up, from wherever it's seen: from in front of every
    /// board, and from behind a two-sided one, whichever way it faces and however it's mounted.
    @Test func aBillboardsPictureReadsLeftToRight() throws {
        let origin = SIMD3<Float>(40, 3, -25)
        for (mount, sides) in [(MapProps.Billboard.Mount.wall, 1), (.bridge, 1), (.stand, 1), (.stand, 2)] {
            for bearing: Float in [0, 90, 205.3, 337.6] {
                let board = MapProps.Billboard(size: [6.1, 3.05], mount: mount, sides: sides)
                var sink = ModelLibrary.Sink()
                BillboardBuild.add(board, picture: "fizzwheel.jpg", aspect: 2, .place(origin, yaw: -bearing * .pi / 180), lift: 2.4, into: &sink)
                let face = try #require(sink.textured.values.first)
                #expect(face.positions.count == 4 * sides, "a face for each side")
                // The way the board faces: `bearing` degrees clockwise from north, x east and z south.
                let facing = SIMD3<Float>(sin(bearing * .pi / 180), 0, -cos(bearing * .pi / 180))
                for f in 0..<face.positions.count / 4 {
                    let corners = Array(f * 4..<f * 4 + 4)
                    let middle = corners.map { face.positions[$0] }.reduce(.zero, +) / 4
                    // Seen from the side this face is on: the front from in front, the back from behind.
                    let looking = simd_dot(middle - origin, facing) > 0 ? -facing : facing
                    let right = simd_cross(looking, SIMD3(0, 1, 0))
                    for i in corners {
                        let p = face.positions[i] - middle, uv = face.uvs[i]
                        #expect((uv.x - 0.5) * simd_dot(p, right) > 0,
                                "\(mount) board, \(sides) sides, facing \(bearing)°, face \(f): the picture's left edge on the viewer's left")
                        #expect((0.5 - uv.y) * p.y > 0, "and its top at the top")
                    }
                }
            }
        }
    }
}
