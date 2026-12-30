import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// A map's own scenery and riders (AGENTS.md): its textures within their limits, its models' far versions, the rest of
/// theme.json, its hills and coasts, its skins as Bikar's kit and its cast as the bots, and the maker's own tools/
/// folder beside it.
final class MapSceneryTests: XCTestCase {
    private func png(_ w: Int, _ h: Int? = nil) -> Data { MapWadTests.png(w, h) }

    // MARK: Textures

    func testTexturesWithinTheirLimitsAreAdmittedAndOthersRefused() throws {
        var budget = MapTextureBudget()
        XCTAssertEqual(try budget.admit(png(64), name: "stone.png"), 64)
        XCTAssertEqual(try budget.admit(png(16), name: "tiny.png"), 16)
        XCTAssertEqual(try budget.admit(png(1024), name: "big.png"), 1024)
        XCTAssertEqual(budget.used, (64 * 64 + 16 * 16 + 1024 * 1024) * 4)
        // Square, power-of-two sides, 16 to 1024 px (2048 for the ground's one), and a PNG.
        for (data, ground, phrase) in [(png(64, 32), false, "square"), (png(100), false, "power-of-two"), (png(8), false, "from 16"),
                                       (png(2048), false, "to 1024"), (Data("not a png".utf8), false, "isn't a PNG")] {
            XCTAssertThrowsError(try budget.admit(data, name: "x.png", ground: ground)) { XCTAssertTrue("\($0)".contains(phrase), "\($0)") }
        }
        XCTAssertEqual(try budget.admit(png(2048), name: "ground.png", ground: true), 2048)
        // The map's budget: 64 MB decoded. A refused texture takes nothing.
        var small = MapTextureBudget(limit: 64 * 64 * 4 * 2)
        try small.admit(png(64), name: "a.png")
        try small.admit(png(64), name: "b.png")
        XCTAssertThrowsError(try small.admit(png(64), name: "c.png")) { XCTAssertTrue("\($0)".contains("at most"), "\($0)") }
        XCTAssertEqual(small.used, 64 * 64 * 4 * 2)
        small.release(side: 64)
        XCTAssertNoThrow(try small.admit(png(64), name: "c.png"))
        // The standard budget holds sixteen 1024 px textures, and no more.
        var full = MapTextureBudget()
        for i in 0..<16 { try full.admit(png(1024), name: "t\(i).png") }
        XCTAssertThrowsError(try full.admit(png(16), name: "one-more.png"))
    }

    /// Fuzzed headers: whatever the bytes, the texture check never traps, and admits only what the rules allow.
    func testTheTextureCheckTakesAnyBytes() {
        var rng = SeededRNG(seed: 99)
        var budget = MapTextureBudget()
        for i in 0..<3000 {
            var d = png([16, 64, 1024, 2048, 100, 0][i % 6], [16, 64, 1024, 2048, 100, 0][(i / 6) % 6])
            for _ in 0..<Int.random(in: 0...4, using: &rng) {
                let at = Int.random(in: 0..<d.count, using: &rng)
                d[d.startIndex + at] = UInt8.random(in: 0...255, using: &rng)
            }
            if i % 7 == 0 { d = d.prefix(Int.random(in: 0...d.count, using: &rng)) }
            let before = budget.used
            if let side = try? budget.admit(d, name: "f.png", ground: i % 2 == 0) {
                XCTAssertTrue(side >= 16 && side <= 2048 && side & (side - 1) == 0, "\(side)")
                XCTAssertEqual(budget.used - before, side * side * 4)
                budget.release(side: side)
            } else {
                XCTAssertEqual(budget.used, before)
            }
        }
    }

    func testTheCheckHoldsTexturesToTheSameRules() throws {
        var files = try MapWadTests.sample().files
        files["textures/huge.png"] = png(2048)
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: files)).errors.contains { "\($0)".contains("to 1024") })
        // The one the theme's ground names may be 2048 px.
        files["theme.json"] = Data(##"{"ground":{"texture":"huge.png","tile":20}}"##.utf8)
        let r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(r.textures["huge.png"], 2048)
        // Over 64 MB decoded together.
        for i in 0..<16 { files["textures/t\(i).png"] = png(1024) }
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: files)).errors.contains { "\($0)".contains("MB decoded") })
    }

    // MARK: Models and their far versions

    func testModelsAreReadForTheirTrianglesAndFarVersionsKeptLight() throws {
        var files = try MapWadTests.sample().files
        files["models/post.far.obj"] = Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".utf8)
        var r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(r.triangles["post"], 1)
        XCTAssertEqual(r.farTriangles["post"], 1)
        // A far version is 5,000 triangles at most; a model that doesn't read refuses the map, with its line.
        var big = "v 0 0 0\nv 1 0 0\nv 0 1 0\n"
        for _ in 0..<5001 { big += "f 1 2 3\n" }
        files["models/post.far.obj"] = Data(big.utf8)
        r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.errors.contains { $0.path == "models/post.far.obj" && "\($0)".contains("5,000") || "\($0)".contains("5000") }, "\(r.errors)")
        files["models/post.far.obj"] = nil
        files["models/post.obj"] = Data("v 0 0 0\nf 1 2 9\n".utf8)
        let broken = MapValidation.check(wad: MapWad(files: files)).errors
        XCTAssertTrue(broken.contains { $0.path == "models/post.obj" && $0.message.contains("vertex 2") }, "\(broken)")
    }

    // MARK: The rest of theme.json

    func testTheRestOfTheThemeReachesTheWorld() throws {
        var files = try MapWadTests.sample().files
        files["textures/road.png"] = png(64)
        files["theme.json"] = Data(##"""
        {"fog":{"color":"#3a0c08","near":150,"far":1400},"sky":{"horizon":"#6e1606"},"water":{"color":"#ff5a00","glow":1.6,"flow":0.3},
         "road":{"color":"#d2c6be","edge":"#d0601c","texture":"road.png","tile":5},"ground":{"color":"#c8aa9c","texture":"ground.png","tile":10}}
        """##.utf8)
        let r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.ok, "\(r.errors)")
        let t = try XCTUnwrap(r.theme)
        XCTAssertEqual(t.road.color, 0xD2C6BE)
        XCTAssertEqual(t.road.edge, 0xD0601C)
        XCTAssertEqual(t.road.texture, "road.png")
        XCTAssertEqual(t.road.tile, 5)
        XCTAssertEqual(t.ground.texture, "ground.png")
        var a = Atmosphere.make(.night, .clear, azimuth: 0, snowy: false)
        t.apply(to: &a)
        XCTAssertEqual(a.horizon, Atmosphere.lin(0x6E1606), "the sky keeps its horizon")
        XCTAssertEqual(a.fogColor, Atmosphere.lin(0x3A0C08), "and the fog has its own colour")
        XCTAssertEqual(a.fogNear, 150)
        XCTAssertEqual(a.fogDensity, Float(3.0 / 1250), accuracy: 1e-7)
        XCTAssertEqual(a.waterFlow, 0.3, accuracy: 1e-6)
        // A fog colour alone is the horizon's too; the built-in worlds keep their water's pace.
        var b = Atmosphere.make(.night, .clear, azimuth: 0, snowy: false)
        let (fogOnly, _) = MapTheme.read(Data(##"{"fog":{"color":"#3a0c08"}}"##.utf8), textures: [])
        fogOnly?.apply(to: &b)
        XCTAssertEqual(b.horizon, Atmosphere.lin(0x3A0C08))
        XCTAssertNil(b.fogColor)
        XCTAssertEqual(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).waterFlow, 1)
    }

    /// A map can keep to some times of day and weather (theme.json's `time` and `weather`, or a route's own): one, `any`,
    /// or a list of them.
    func testTimesAndWeatherAreOneAnyOrAList() throws {
        func theme(_ json: String) -> (MapTheme?, [MapIssue]) { MapTheme.read(Data(json.utf8), textures: []) }
        XCTAssertEqual(theme(#"{"time":"night"}"#).0?.timesOfDay, [.night])
        XCTAssertEqual(theme(#"{"time":"night"}"#).0?.time, .night)
        XCTAssertEqual(theme(#"{"time":"any","weather":"any"}"#).0?.timesOfDay, [])
        let both = theme(#"{"time":["sunset","night","sunset"],"weather":["clear"]}"#).0
        XCTAssertEqual(both?.timesOfDay, [.sunset, .night], "each once")
        XCTAssertNil(both?.time, "two times: neither is fixed")
        XCTAssertEqual(both?.weather, .clear)
        XCTAssertTrue(theme(#"{"time":[]}"#).1.contains { $0.message.contains("lists none") })
        XCTAssertTrue(theme(#"{"time":["dusk"]}"#).1.contains { $0.message.contains("dusk") })
        // A route's own, round its map.json and onto its design, where it takes the theme's place.
        var files = try MapWadTests.sample().files
        var v = try JSONValue.parse(files["map.json"]!)
        guard case .object(var o) = v, case .array(var routes)? = o["routes"], case .object(var r) = routes[0] else { return XCTFail("no route") }
        r["time"] = .array([.string("sunset"), .string("night")])
        routes[0] = .object(r)
        o["routes"] = .array(routes)
        v = .object(o)
        files["map.json"] = v.prettyData
        let check = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(check.ok, "\(check.errors)")
        let d = try XCTUnwrap(check.wadDesigns.first)
        XCTAssertEqual(d.routeTimes, [.sunset, .night])
        XCTAssertEqual(d.allowedTimes, [.sunset, .night], "the route's own, over its theme's night")
        XCTAssertTrue(d.keepsTime)
        var issues: [MapIssue] = []
        let route = try MapFile.Route(.object(r), "routes[0]", &issues)
        XCTAssertEqual(try MapFile.Route(route.json, "routes[0]", &issues).time, [.sunset, .night], "and written back")
    }

    // MARK: Hills and coasts

    func testHillsAndCoastsReachTheDesigns() throws {
        var files = try MapWadTests.sample().files
        var v = try JSONValue.parse(files["map.json"]!)
        guard case .object(var o) = v, case .object(var world)? = o["world"], case .object(let box)? = world["box"],
              case .array(let origin)? = box["origin"], case .number(let size)? = box["size"],
              case .number(let ox) = origin[0], case .number(let oy) = origin[1] else { return XCTFail("no box") }
        let c = SIMD2(ox + size / 2, oy + size / 2)
        world["terrain"] = .object([
            "hills": .array([.object(["centre": .array([.number(c.x), .number(c.y)]), "sigma": .array([.number(200), .number(100)]), "height": .number(40)])]),
            "coasts": .array([.array([[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]].map { .array([.number(c.x + $0[0] * size * 0.45), .number(c.y + $0[1] * size * 0.45)]) })]),
        ])
        o["world"] = .object(world)
        v = .object(o)
        files["map.json"] = v.prettyData
        let r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertFalse(r.warnings.contains { $0.path.hasPrefix("world.terrain") }, "hills and coasts are drawn now: \(r.warnings)")
        let d = try XCTUnwrap(r.wadDesigns.first)
        let hill = try XCTUnwrap(d.hills.first)
        XCTAssertEqual(hill.centre.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(hill.centre.y, 0.5, accuracy: 1e-9)
        XCTAssertEqual(hill.sigma.x, 200 / size, accuracy: 1e-9)
        XCTAssertEqual(hill.height, 40)
        XCTAssertEqual(d.coasts.first?.count, 4)
        XCTAssertEqual(d.coasts.first?.first?.x ?? 0, 0.05, accuracy: 1e-9)
        // A base height isn't drawn yet, and says so.
        world["terrain"] = .object(["base": .number(10)])
        o["world"] = .object(world)
        files["map.json"] = JSONValue.object(o).prettyData
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: files)).warnings.contains { $0.path == "world.terrain.base" })
    }

    // MARK: Skins and the cast

    func testASkinIsBikarsKit() throws {
        let (skin, issues) = MapSkin.read(Data(##"{"name":"Ember Host","pattern":"flames","color":"#7a0c0c","accent":"#ffb000","helmet":"#1a0606","shorts":"#120404","socks":"#7a0c0c","shoes":"#120404","bike":"#2a0a0a","skin":"#a0402a"}"##.utf8),
                                         id: "ember-host", textures: [])
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        let kit = try XCTUnwrap(skin).kit
        XCTAssertEqual(kit.pattern, .flames)
        XCTAssertEqual(kit.colorHex, 0x7A0C0C)
        XCTAssertEqual(kit.accentHex, 0xFFB000)
        XCTAssertEqual(kit.helmetHex, 0x1A0606)
        XCTAssertEqual(kit.shortsHex, 0x120404)
        XCTAssertEqual(kit.socksHex, 0x7A0C0C)
        XCTAssertEqual(kit.shoesHex, 0x120404)
        XCTAssertEqual(kit.bikeHex, 0x2A0A0A)
        XCTAssertEqual(kit.skinHex, 0xA0402A)
        // Its name shows in the brighter of its colours; what it leaves out is Bikar's own (the helmet its jersey's).
        XCTAssertEqual(skin?.nameColour, 0xFFB000)
        let plain = MapSkin(id: "plain", name: "Plain", color: 0x3366FF)
        XCTAssertEqual(plain.kit.helmetHex, 0x3366FF)
        XCTAssertEqual(plain.kit.shortsHex, Kit().shortsHex)
        XCTAssertEqual(plain.kit.pattern, .solid)
    }

    func testTheCastRidesAsTheBots() throws {
        let r = MapValidation.check(wad: try MapWadTests.sample())
        let d = try XCTUnwrap(r.wadDesigns.first)
        XCTAssertEqual(d.skins.map(\.id), ["red-team"])
        XCTAssertTrue(d.ridersKeepKit, "a map with skins dresses its riders in them everywhere")
        XCTAssertEqual(d.cast.map(\.id), ["ash"])
        let bots = d.castBots(count: 4)
        XCTAssertEqual(bots.count, 1, "the whole cast, at most")
        let ash = try XCTUnwrap(bots.first)
        XCTAssertEqual(ash.id, "cast-ash")
        XCTAssertNil(BotProfile.find(ash.id), "kept apart from Bikar's riders")
        XCTAssertEqual(ash.name, "Ash Grey")
        XCTAssertEqual(ash.short, "Ash Grey")
        XCTAssertEqual(ash.emoji, "🔥")
        XCTAssertEqual(ash.specialty, .allRounder)
        XCTAssertEqual(ash.personality, .deadpan)
        XCTAssertEqual(ash.strength, 1.02)
        XCTAssertEqual(ash.bio, "Rides at night.")
        XCTAssertEqual(ash.lines["attack"], ["Heat rising, {user}."])
        XCTAssertEqual(ash.kit?.colorHex, 0x7A0C0C)
        XCTAssertEqual(ash.pattern, .flames)
        XCTAssertEqual(ash.colorHex, 0xFFB000)
        // A voice of its personality, from Bikar's own riders.
        let deadpan = try XCTUnwrap(BotProfile.roster.first { $0.personality == .deadpan })
        XCTAssertEqual(ash.kokoroVoice, deadpan.kokoroVoice)
        XCTAssertEqual(d.castBots(count: 0), [])
        // Its lines are for the events the banter has, with the placeholders it fills.
        for (event, lines) in ash.lines {
            XCTAssertNotNil(BanterEvent(rawValue: event), event)
            for line in lines { XCTAssertNil(MapCastRider.lineProblem(line), line) }
        }
        // A map without a cast keeps the rider's own choice.
        XCTAssertEqual(MapValidation.check(wad: try MapTemplate.make(id: "plain-loop")).wadDesigns.first?.castBots(count: 4), [])
    }

    /// A map that dresses its riders (theme.json's `youWear`) dresses everyone: whoever has no skin from the cast wears one
    /// of the others, always the same one.
    func testAMapThatDressesItsRidersDressesEveryone() throws {
        var d = try XCTUnwrap(MapValidation.check(wad: try MapWadTests.sample()).wadDesigns.first)
        d.skins = ["ash", "bone", "coal", "dust"].enumerated().map { MapSkin(id: $1, name: $1, color: UInt32($0)) }
        d.theme?.youWear = nil
        XCTAssertNil(d.yourSkin)
        XCTAssertNil(d.skin(forRider: "mara"), "a map that doesn't say so leaves riders in their own kit")
        var theme = d.theme ?? MapTheme()
        theme.youWear = "coal"
        d.theme = theme
        XCTAssertEqual(d.yourSkin?.id, "coal")
        let ids = (0..<300).map { "rider-\($0)" }
        let worn = ids.compactMap { d.skin(forRider: $0)?.id }
        XCTAssertEqual(worn, ids.compactMap { d.skin(forRider: $0)?.id })
        XCTAssertEqual(Set(worn), ["ash", "bone", "dust"], "all of them but yours")
        for s in Set(worn) { XCTAssertGreaterThan(worn.filter { $0 == s }.count, 60, s) }
        d.skins = [MapSkin(id: "coal", name: "Coal", color: 0)]
        XCTAssertEqual(d.skin(forRider: "mara")?.id, "coal", "a map's only skin is everyone's")
    }

    /// Inferno Run (Content/community/maps/inferno-run): three routes, each with a KOM and a sprint; its seven skins
    /// (four of its riders' own and three of trooper armour) and six riders ride as the bots, in the cast's order; the
    /// rider wears the olive trooper's.
    func testInfernoRunsCastRides() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/community/maps/inferno-run")
        guard FileManager.default.fileExists(atPath: folder.path) else { throw XCTSkip("no Content/community/maps/inferno-run") }
        let r = MapValidation.check(wad: try MapWad.read(folder: folder))
        XCTAssertTrue(r.ok, "\(r.errors)")
        // Inferno Run, the Reactor Ring and the Ashfall Ascent (17.4 km), each with its own KOM and sprint.
        XCTAssertEqual(r.routes.map(\.id), ["inferno-run", "reactor-ring", "ashfall-ascent"])
        for s in r.routes {
            let kinds = s.lap.course.raceSegments.map(\.kind)
            XCTAssertEqual(kinds.filter { $0 == .kom }.count, 1, "\(s.id) has a KOM")
            XCTAssertEqual(kinds.filter { $0 == .sprint }.count, 1, "\(s.id) has a sprint")
        }
        XCTAssertEqual(r.routes.last.map { Int($0.lapLength / 100) }, 174, "the Ashfall Ascent is 17.4 km")
        let d = try XCTUnwrap(r.wadDesigns.first)
        // Every skin is the trooper's, one colourway for you and one each for the cast.
        XCTAssertEqual(d.skins.count, 7)
        let six = d.castBots(count: 12)
        XCTAssertEqual(six.map(\.name), ["Rivet", "Brazen", "Smolder", "Servo", "Vexa", "Grim Tally"])
        XCTAssertEqual(d.castBots(count: 4).map(\.name), ["Rivet", "Brazen", "Smolder", "Servo"])
        XCTAssertTrue(six.allSatisfy { $0.kit != nil }, "each in a skin")
        // Everyone rides in the armour: the bodysuit's picture and tint, and the eight pieces, each there close to, in the
        // pack and up the road.
        XCTAssertEqual(r.textures["trooper-undersuit.png"], 512)
        for skin in d.skins {
            XCTAssertEqual(skin.jerseyTexture, "trooper-undersuit.png", skin.id)
            XCTAssertEqual(skin.jerseyTint, "trooper-undersuit-tint.png", skin.id)
            XCTAssertEqual(skin.attach[.helmet], "trooper-helmet", skin.id)
            XCTAssertEqual(skin.attach.count, 8, skin.id)
            for model in skin.attach.values {
                XCTAssertGreaterThan(r.triangles[model] ?? 0, 0, model)
                XCTAssertGreaterThan(r.farTriangles[model] ?? 0, 0, "\(model) in the pack")
                XCTAssertGreaterThan(r.lighterTriangles[model + MapWad.ModelLevel.distant.rawValue] ?? 0, 0, "\(model) up the road")
            }
        }
        for bot in six { XCTAssertEqual(bot.attach.count, 8, bot.name) }
        XCTAssertEqual(d.theme?.youWear, "trooper-olive", "the rider wears the olive trooper's armour here")
        // Told apart: no two in one colour, of armour or of name, nor any in yours.
        XCTAssertEqual(Set(six.compactMap { $0.kit?.colorHex } + [d.yourSkin?.color ?? 0]).count, 7)
        XCTAssertEqual(Set(six.map(\.colorHex)).count, 6)
        // And anyone else who rides here is a trooper too.
        XCTAssertEqual(d.skin(forRider: "ghost")?.attach.count, 8)
        // Every line reads with its placeholders filled.
        for bot in six {
            for (event, lines) in bot.lines {
                XCTAssertNotNil(BanterEvent(rawValue: event), "\(bot.name): \(event)")
                for line in lines {
                    let filled = line.replacingOccurrences(of: "{user}", with: "Sam").replacingOccurrences(of: "{gap}", with: "12 seconds")
                        .replacingOccurrences(of: "{grade}", with: "7")
                    XCTAssertFalse(filled.contains("{"), "\(bot.name): \(line)")
                    XCTAssertLessThanOrEqual(filled.count, 160, "\(bot.name): \(line)")
                }
            }
        }
        // Its models: each within its limit, and every one placed in many copies has a far version.
        XCTAssertTrue(r.triangles.values.allSatisfy { $0 <= 50_000 })
        XCTAssertTrue(r.farTriangles.values.allSatisfy { $0 <= 5_000 })
        // The rocks, stakes and barriers, the base's halls, Hell's scenery and the creatures.
        for name in ["lava-boulder", "boulder", "stake", "dead-tree", "rampart", "barrier", "corridor", "slime-hall", "cinderhulk", "sootling"] {
            XCTAssertNotNil(r.farTriangles[name], name)
        }
        XCTAssertEqual(d.theme?.pixelArt, true)
        XCTAssertNotNil(d.theme?.ground.texture)
        XCTAssertNotNil(d.theme?.road.texture)
        // Each route's story in zones: Hell at the top level; the outpost a zone of each route (gated at both ends on
        // Inferno Run and the Ashfall Ascent); indoors, the base's halls (6 on Inferno Run), the Turbine Hall (the
        // Reactor Ring) and the South Depot and the lava tube (the Ashfall Ascent); and the Ashfall, gated, of its own.
        let zones = try XCTUnwrap(d.theme?.zones)
        for (route, indoors, gated) in [("inferno-run", 6, 1), ("reactor-ring", 1, 0), ("ashfall-ascent", 2, 2)] {
            let mine = zones.filter { $0.route == route }
            XCTAssertEqual(mine.filter { $0.indoors != nil }.count, indoors, "\(route): indoor zones")
            XCTAssertEqual(mine.filter { $0.gate != nil }.count, gated, "\(route): zones with gates")
        }
        for name in ["lava-tube", "depot-hall", "obsidian-spire", "ash-tree", "floodlight"] { XCTAssertNotNil(r.farTriangles[name], name) }
        // The Slime Hall's handrail runs the length of the hall in the lamps' amber: lit, but far under a lamp's glow,
        // which the bloom spreads into a bar across the view. The lamps keep theirs.
        let mats = try ModelMaterials.read(Data(contentsOf: folder.appendingPathComponent("materials.json")))
        let rail = try XCTUnwrap(mats.material("lamp-amber", model: "slime-hall"))
        XCTAssertTrue((0.1...0.8).contains(rail.glow), "the handrail's glow is \(rail.glow)")
        XCTAssertGreaterThan(try XCTUnwrap(mats.material("lamp-amber", model: "console")).glow, 2)
    }

    /// A skin's own bike and shoes (`gear`): read, carried by the bots, kept light with both wheels and both shoes counted,
    /// and warned about without armour on the whole body. A piece this version doesn't know is left out, not refused.
    func testASkinCanBringItsOwnBike() throws {
        let json = ##"{"name":"Block Crew","color":"#2f5cc4","hides":"rider","gear":{"bike":"b","wheel":"w","bell":"x"}}"##
        let (skin, issues) = MapSkin.read(Data(json.utf8), id: "block", textures: [])
        XCTAssertEqual(skin?.gear, [.bike: "b", .wheel: "w"])
        XCTAssertEqual(issues.map(\.path), ["skins/block.json gear.bell"])
        XCTAssertNil(MapSkin.read(Data(##"{"name":"Block Crew","color":"#2f5cc4","gear":{"bike":"../b"}}"##.utf8), id: "block", textures: []).0)
        XCTAssertEqual(MapSkin.read(Data(##"{"name":"Plain","color":"#2f5cc4"}"##.utf8), id: "p", textures: []).0?.gear, [:], "none unless given")

        let tri = Data("v 0 0 0\nv 0.1 0 0\nv 0 0.1 0\nusemtl kit\nf 1 2 3\n".utf8)
        func check(hides: Bool, wheel: Int, gear: String = ##""wheel": "a-wheel""##) throws -> MapReport {
            var files = try MapWadTests.sample().files
            var attach: [String] = []
            for part in MapSkin.Part.allCases {
                files["models/a-\(part.rawValue).obj"] = tri
                attach.append("\"\(part.rawValue)\": \"a-\(part.rawValue)\"")
            }
            files["models/a-wheel.obj"] = Data(("v 0 0 0\nv 0.1 0 0\nv 0 0.1 0\nusemtl paint\n" + String(repeating: "f 1 2 3\n", count: wheel)).utf8)
            files["skins/red-team.json"] = Data((##"{"name": "Red Team", "color": "#7a0c0c", "## + (hides ? ##""hides": "rider", "## : "")
                + ##""gear": {"## + gear + ##"}, "attach": {"## + attach.joined(separator: ", ") + "}}").utf8)
            return MapValidation.check(wad: MapWad(files: files))
        }
        let good = try check(hides: true, wheel: 1_000)
        XCTAssertTrue(good.errors.isEmpty, "\(good.errors)")
        XCTAssertFalse(good.warnings.contains { $0.path.contains("gear") })
        XCTAssertEqual(good.wadDesigns.first?.castBots(count: 1).first?.gear, [.wheel: "a-wheel"])
        XCTAssertTrue(try check(hides: true, wheel: 1_001).errors.contains { $0.path == "skins/red-team.json gear" }, "two wheels: 2,002")
        XCTAssertTrue(try check(hides: false, wheel: 1).warnings.contains { $0.path == "skins/red-team.json gear" })
        XCTAssertTrue(try check(hides: true, wheel: 1, gear: ##""bike": "nowhere""##).errors.contains { $0.path == "skins/red-team.json gear.bike" })
    }

    /// A skin whose armour stands in for Bikar's rider (`hides`): read strictly; the body goes only under all six of the
    /// helmet, torso, shoulders and forearms, a thigh or shin under its own part; the bots carry it; the check says what
    /// still shows close to and at each distance, and keeps the armour's distant versions light.
    func testASkinsArmourCanStandInForTheRider() throws {
        let (skin, issues) = MapSkin.read(Data(##"{"name":"Block Crew","color":"#2f5cc4","hides":"rider"}"##.utf8), id: "block", textures: [])
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        XCTAssertEqual(skin?.hides, .rider)
        let (none, why) = MapSkin.read(Data(##"{"name":"Block Crew","color":"#2f5cc4","hides":"body"}"##.utf8), id: "block", textures: [])
        XCTAssertNil(none)
        XCTAssertTrue(why.contains { $0.path.contains("hides") }, "\(why)")
        XCTAssertNil(MapSkin.read(Data(##"{"name":"Plain","color":"#2f5cc4"}"##.utf8), id: "p", textures: []).0?.hides, "dormant unless asked for")
        // What covers what: never the body without all six, so no rider is left without one.
        let all = Set(MapSkin.Part.allCases)
        XCTAssertEqual(MapSkin.covers(all), Set(MapSkin.Piece.allCases))
        XCTAssertEqual(MapSkin.covers(all.subtracting([.forearmLeft])), [.thighLeft, .thighRight, .shinLeft, .shinRight])
        XCTAssertEqual(MapSkin.covers([.helmet, .torso, .shinRight]), [.shinRight])
        XCTAssertEqual(MapSkin.covers([]), [])
        // The check: armour on every part, far versions of the body's pieces only, a distant version of the helmet's.
        var files = try MapWadTests.sample().files
        let tri = Data("v 0 0 0\nv 0.1 0 0\nv 0 0.1 0\nusemtl kit\nf 1 2 3\n".utf8)
        var attach: [String] = []
        for part in MapSkin.Part.allCases {
            files["models/a-\(part.rawValue).obj"] = tri
            if MapSkin.bodyParts.contains(part) { files["models/a-\(part.rawValue).far.obj"] = tri }
            attach.append("\"\(part.rawValue)\": \"a-\(part.rawValue)\"")
        }
        files["models/a-helmet.distant.obj"] = tri
        files["skins/red-team.json"] = Data((##"{"name": "Red Team", "color": "#7a0c0c", "hides": "rider", "attach": {"## + attach.joined(separator: ", ") + "}}").utf8)
        let r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.errors.isEmpty, "\(r.errors)")
        let hides = r.warnings.filter { $0.path == "skins/red-team.json hides" }
        XCTAssertEqual(hides.count, 2, "close to, all of it covered; from 15 m the legs show; beyond 60 m all of it: \(hides)")
        XCTAssertTrue(hides.first.map { $0.message.contains("from 15 m") && $0.message.contains("thigh-left") && !$0.message.contains("body") } ?? false)
        XCTAssertTrue(hides.last.map { $0.message.contains("beyond 60 m") && $0.message.contains("body") } ?? false)
        XCTAssertEqual(r.wadDesigns.first?.castBots(count: 1).first?.hides, .rider)
        // The distant versions together: at most 250 triangles a rider.
        var heavy = ""
        for i in 0..<300 { heavy += "v \(i) 0 0\nv \(i) 1 0\nv \(i) 0 1\n" }
        heavy += "usemtl kit\n"
        for i in 0..<300 { heavy += "f \(3 * i + 1) \(3 * i + 2) \(3 * i + 3)\n" }
        files["models/a-helmet.distant.obj"] = Data(heavy.utf8)
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: files)).errors.contains { $0.message.contains("distant versions") })
    }

    // MARK: What moves

    /// A grazing animal (life.json's `moving`, `graze`): read strictly; it stays within its circle, walks the way it
    /// faces, stands between walks for its pause (longer after a short walk), dips its head only while it stands, and
    /// is in the same place at the same moment for the same seed: the shared clock.
    func testAGrazingAnimalWandersAndGrazes() throws {
        let book = try LifeBook.read(Data(#"""
        {"moving": [{"model": "cow", "graze": {"radius": 5, "pace": 0.5, "pause": [10, 40], "dip": 50}},
                    {"model": "base:hen", "graze": {"radius": 2, "pace": 0.3, "pause": 3}}]}
        """#.utf8))
        guard case .graze(let cow) = book.moving[0].way, case .graze(let hen) = book.moving[1].way else { return XCTFail("\(book.moving)") }
        XCTAssertEqual(cow, LifeBook.Graze(radius: 5, pace: 0.5, pause: 10...40, dip: 50))
        XCTAssertEqual(hen.pause, 3...3)
        XCTAssertEqual(hen.dip, 40)
        for bad in [#"{"radius": 6, "pace": 0.4}"#, #"{"radius": 6, "pace": 0.4, "pause": [9, 2]}"#, #"{"radius": 0, "pace": 0.4, "pause": 4}"#,
                    #"{"radius": 6, "pace": 0.4, "pause": 4, "dip": 120}"#, #"{"radius": 6, "pace": 0.4, "pause": 4, "trot": 1}"#] {
            XCTAssertThrowsError(try LifeBook.read(Data((#"{"moving": [{"model": "cow", "graze": "# + bad + "}]}").utf8)), bad)
        }
        XCTAssertThrowsError(try LifeBook.read(Data(#"{"moving": [{"model": "cow", "graze": {"radius": 6, "pace": 0.4, "pause": 4}, "pop": {"depth": 1, "period": 4, "hidden": 0.5}}]}"#.utf8)))
        for (g, longest) in [(cow, 40.0), (hen, 3 + hen.longestWalk)] {
            // Two hours of moments, every quarter of a second.
            let t0 = 1_763_000_000.0, seed: UInt64 = 0x5EED
            var walking = 0, still = 0, dipped = 0, pauses: [Double] = [], began: Double?
            var last = g.pose(at: t0, seed: seed)
            for i in 1...(4 * 7200) {
                let t = t0 + Double(i) / 4
                let p = g.pose(at: t, seed: seed)
                XCTAssertEqual(p, g.pose(at: t, seed: seed))
                XCTAssertLessThanOrEqual((p.x * p.x + p.z * p.z).squareRoot(), g.radius + 1e-9)
                if p.walking { walking += 1 } else { still += 1 }
                if p.walking { XCTAssertEqual(p.dip, 0) }
                if p.dip > 0 { dipped += 1 }
                XCTAssertLessThanOrEqual(p.dip, g.dip * .pi / 180 + 1e-9)
                // It goes the way it faces (its front, -z, turned by its yaw).
                let dx = p.x - last.x, dz = p.z - last.z, d = (dx * dx + dz * dz).squareRoot()
                if p.walking, last.walking, d > 0.01 { XCTAssertGreaterThan((-dx * sin(p.yaw) - dz * cos(p.yaw)) / d, 0.98) }
                if !p.walking, last.walking { began = t }
                if p.walking, !last.walking, let b = began { pauses.append(t - b); began = nil }
                last = p
            }
            XCTAssertGreaterThan(walking, 0)
            XCTAssertGreaterThan(dipped, still / 2, "head down for most of a pause")
            XCTAssertGreaterThan(pauses.count, 40)
            XCTAssertGreaterThanOrEqual(pauses.min() ?? 0, g.pause.lowerBound - 0.3)
            XCTAssertLessThanOrEqual(pauses.max() ?? 0, longest + 0.3)
        }
        XCTAssertGreaterThan(cow.longestWalk, 0)
        XCTAssertNotEqual(cow.pose(at: 1_763_000_000, seed: 1), cow.pose(at: 1_763_000_000, seed: 2), "each copy its own way")
    }

    // MARK: The maker's own folder

    func testAMakersToolsFolderIsNeverPartOfTheMap() throws {
        let wad = try MapWadTests.sample()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wad-tools-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        try wad.writeFolder(dir)
        try fm.createDirectory(at: dir.appendingPathComponent("tools/sub"), withIntermediateDirectories: true)
        try Data("print('hello')".utf8).write(to: dir.appendingPathComponent("tools/make.py"))
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("tools/sub/source.blend"))
        let read = try MapWad.read(folder: dir)
        XCTAssertEqual(read.contentID, wad.contentID)
        XCTAssertNil(read.files["tools/make.py"])
        // In a zip too.
        var files = wad.files
        files["tools/make.py"] = Data("print('hello')".utf8)
        let zipped = MapZip.write(files)
        XCTAssertEqual(try MapWad.decode(zipped).contentID, wad.contentID)
        XCTAssertTrue(MapWad.isSkipped("tools/make.py"))
        XCTAssertFalse(MapWad.isSkipped("toolsy.json"))
        XCTAssertNotNil(MapWad.pathProblem("toolsy.json"))
    }
}
