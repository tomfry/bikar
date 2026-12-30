import Foundation
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Maps riders add (`.bikarwad`, AGENTS.md): installing one, keeping it across launches, deleting it, refusing a
/// damaged one, and the world a themed map builds. Uses the maps that come with the app (Inferno Run, Box Hill), by
/// their files alone; BundledMapTests has the rules for adding them to the rider's maps.
@MainActor
@Suite(.serialized)
struct CustomMapTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("custom-maps-\(UUID().uuidString)", isDirectory: true)
    }

    private var bundled: [URL] { Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil) ?? [] }
    /// Inferno Run's file: the themed one (night, lava, its own sky).
    private var inferno: URL? { bundled.first { $0.lastPathComponent == "inferno-run.\(MapWad.fileExtension)" } }

    /// The maps that come with the app (BundledMapTests.keys), each checking out and signed with the maintainer's key
    /// (so Checked by Bikar), each file named after its map. MapWadTests checks each is its folder in Content/community/maps.
    @Test func theMapsThatComeWithTheAppCheckOutAndAreCheckedByBikar() throws {
        #expect(Set(bundled.map(\.lastPathComponent)) == Set(BundledMapTests.keys.map { "\($0).bikarwad" }))
        for url in bundled {
            let r = MapValidation.check(wadData: try Data(contentsOf: url))
            #expect(r.ok, "\(url.lastPathComponent): \(r.errors)")
            #expect(!r.wadDesigns.isEmpty)
            #expect(r.checkedByBikar, "\(url.lastPathComponent) is signed with the maintainer's key")
            #expect(r.file?.id == url.deletingPathExtension().lastPathComponent)
        }
    }

    @Test func aMapInstallsSurvivesARelaunchAndDeletes() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let source = try #require(inferno)
        let maps = CustomMaps(folder: dir, bundled: { [source] })
        await maps.addBundled()
        let m = try #require(maps.installed.first)
        let first = try #require(m.routes.first?.id)
        #expect(MapLibrary.find(first) != nil, "its routes are in the library")
        #expect(MapLibrary.isCustom(first))
        #expect(!MapLibrary.isMultiplayer(first), "and never ridden with others or on the calendar")
        #expect(MapLibrary.find(first)?.index == 0)
        let sourceID = try MapWad.decode(Data(contentsOf: source)).contentID
        #expect(m.id == sourceID && m.bundled)
        #expect(m.checkedByBikar, "Inferno Run is signed with the maintainer's key")
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(m.id)/map.json").path), "its files are kept under its ID")
        #expect(try MapWad.read(folder: dir.appendingPathComponent(m.id)).contentID == m.id)
        // Adding it again changes nothing.
        #expect(try maps.install(MapValidation.check(wadData: Data(contentsOf: source))).id == m.id)
        #expect(maps.installed.count == 1)

        // Next launch: read from disk and checked again.
        MapLibrary.removeDownloaded()
        let again = CustomMaps(folder: dir, bundled: { [] })
        await again.loadInstalled()
        #expect(again.installed.map(\.id) == [m.id])
        #expect(MapLibrary.find(first) != nil)

        // A map whose files changed on disk no longer loads.
        let theme = dir.appendingPathComponent("\(m.id)/theme.json")
        let kept = try Data(contentsOf: theme)
        try Data("{}".utf8).write(to: theme)
        MapLibrary.removeDownloaded()
        let tampered = CustomMaps(folder: dir, bundled: { [] })
        await tampered.loadInstalled()
        #expect(tampered.installed.isEmpty)

        // Added again, its folder is put right, and the next launch has it.
        _ = try tampered.install(MapValidation.check(wadData: Data(contentsOf: source)))
        #expect(try Data(contentsOf: theme) == kept)
        MapLibrary.removeDownloaded()
        let mended = CustomMaps(folder: dir, bundled: { [] })
        await mended.loadInstalled()
        #expect(mended.installed.map(\.id) == [m.id])

        // Deleted: files and routes gone.
        again.remove(m.id)
        #expect(again.installed.isEmpty)
        #expect(MapLibrary.find(first) == nil)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(m.id).path))
    }

    /// Maps/loading.json as a launch that never finished reading `id` leaves it.
    private func interrupt(_ dir: URL, _ id: String, tries: Int) throws {
        try Data("{\"id\":\"\(id)\",\"tries\":\(tries)}".utf8).write(to: dir.appendingPathComponent("loading.json"))
    }

    @Test func aMapThatStopsBikarAsItLoadsIsSetAside() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let source = try #require(inferno)
        let m = try CustomMaps(folder: dir, bundled: { [] }, build: "1").install(MapValidation.check(wadData: Data(contentsOf: source)))
        func launch(build: String = "1") async -> CustomMaps {
            MapLibrary.removeDownloaded()
            let maps = CustomMaps(folder: dir, bundled: { [] }, build: build)
            #expect(!maps.loaded)
            await maps.loadInstalled(first: m.routes.first?.id)
            #expect(maps.loaded)
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("loading.json").path))
            return maps
        }

        // Closed once while it loaded: that could be anything, so it loads.
        try interrupt(dir, m.id, tries: 1)
        let once = await launch()
        #expect(once.installed.map(\.id) == [m.id] && once.failure == nil)

        // Twice running: set aside, its files kept, and the rider told.
        try interrupt(dir, m.id, tries: 2)
        let twice = await launch()
        #expect(twice.installed.isEmpty)
        #expect(twice.hidden.map(\.name) == [m.name])
        #expect(twice.failure?.contains(m.name) == true && twice.failureIsSetAside, "under Hidden maps, not \"Couldn't add this map\"")
        twice.failure = "Something else"
        #expect(!twice.failureIsSetAside)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(m.id).path))
        let next = await launch()
        #expect(next.installed.isEmpty && next.failure == nil, "said once")

        // Another build of Bikar tries it again.
        let newer = await launch(build: "2")
        #expect(newer.installed.map(\.id) == [m.id] && newer.hidden.isEmpty)
    }

    @Test func aHalfWrittenFolderIsClearedAndLookalikeIDsAreRefused() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let half = dir.appendingPathComponent(".incoming-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: half, withIntermediateDirectories: true)
        let maps = CustomMaps(folder: dir, bundled: { [] })
        await maps.loadInstalled()
        #expect(!FileManager.default.fileExists(atPath: half.path))

        // Another map whose ID has the same first 12 digits.
        let report = MapValidation.check(wadData: try Data(contentsOf: #require(inferno)))
        let id = try #require(report.contentHash?.hex)
        let other = String(id.prefix(12)) + String(repeating: "0", count: 52)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent(other), withIntermediateDirectories: true)
        #expect(throws: MapWadError.self) { try maps.install(report) }
        #expect(maps.installed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(other).path))
    }

    @Test func aCheckCanBeStopped() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let maps = CustomMaps(folder: dir, bundled: { [] })
        maps.offer(fileAt: try #require(inferno))
        #expect(maps.checking)
        maps.stopChecking()
        #expect(!maps.checking)
        try await Task.sleep(for: .seconds(2))
        #expect(maps.pending == nil && maps.failure == nil)
    }

    @Test func aFileIsCheckedThenWaitsForTheRidersYes() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let source = try #require(inferno)
        let maps = CustomMaps(folder: dir, bundled: { [] })
        maps.offer(fileAt: source)
        for _ in 0..<200 where maps.checking { try await Task.sleep(for: .milliseconds(50)) }
        let pending = try #require(maps.pending, "\(maps.failure ?? "")")
        #expect(pending.checkedByBikar, "Inferno Run is signed with the maintainer's key: no warning")
        #expect(maps.installed.isEmpty, "nothing is kept before the yes")
        let id = try #require(maps.confirm())
        #expect(MapLibrary.find(id) != nil)
        #expect(maps.installed.count == 1)

        // A damaged file is refused, with why.
        var bytes = try Data(contentsOf: source)
        bytes[bytes.count / 2] ^= 0xFF
        let broken = dir.appendingPathComponent("broken.\(MapWad.fileExtension)")
        try bytes.write(to: broken)
        maps.offer(fileAt: broken)
        for _ in 0..<200 where maps.checking { try await Task.sleep(for: .milliseconds(50)) }
        #expect(maps.failure != nil)
        #expect(maps.pending == nil)
    }

    @Test func aThemedMapBuildsItsOwnWorld() throws {
        let source = try #require(inferno)
        let report = MapValidation.check(wadData: try Data(contentsOf: source))
        let design = try #require(report.wadDesigns.first)
        MapLibrary.addCustom([design])
        defer { MapLibrary.removeDownloaded() }
        var req = CourseRequest(mapID: design.id)
        req.solo = SoloPlan()
        let course = CourseGenerator.make(req, ftp: 250, mass: 80)
        #expect(course.request.design.id == design.id)
        let world = WorldModel(course: course, choice: SceneryChoice(world: .auto, time: .auto, weather: .auto))
        if let theme = design.theme {
            if let t = theme.time { #expect(world.plan.time == t) }
            if let z = theme.sky.zenith { #expect(world.atmosphere.zenith == Atmosphere.lin(z)) }
            if let g = theme.water.glow { #expect(world.atmosphere.waterGlow == Float(g)) }
            // The day cycle keeps the theme's colours too.
            let cycle = DayCycle(world: world, shared: false)
            if let z = theme.sky.zenith { #expect(cycle.presets.allSatisfy { $0.zenith == Atmosphere.lin(z) }) }
        }
        #expect(world.lakes.polys.count == design.lakes.count)
        #expect(world.lakeLevels.count == design.lakes.count)
        // Each lake sits in the ground at its shore, never above it.
        for (k, lake) in world.lakes.polys.enumerated() {
            let g = world.ground(lake.centre.x, lake.centre.y).h
            #expect(g < world.lakeLevels[k], "lake \(k): ground \(g) under water \(world.lakeLevels[k])")
        }
        if let biome = design.lockedTo.first { #expect(world.plan.biomes == [biome]) }
    }

    // MARK: Blocks, and a map file's lakes

    /// A map file built from Bikar's template: a wood round a square lake in the middle of its loop, and `theme` (with
    /// textures `rock.png`, `sand.png`, `snow.png`, `earth.png`, headers enough for the checks).
    private func lakeWorld(theme: String?) throws -> (WorldModel, GroundPolygon, Float) {
        var files = try MapTemplate.make(id: "lake-loop").files
        var map = try JSONValue.parse(try #require(files["map.json"]))
        guard case .object(var o) = map, case .object(var world)? = o["world"] else { throw MapWadError("no world") }
        world["regions"] = .array([.object(["name": .string("Wood"), "biome": .string("forest"), "centre": .array([.number(0), .number(0)]),
                                            "radius": .number(1500)])])
        let shore: [[Double]] = [[-120, -120], [120, -120], [120, 120], [-120, 120]]
        world["terrain"] = .object(["lakes": .array([.object(["name": .string("Mere"), "level": .number(0), "bank": .number(10),
                                                              "points": .array(shore.map { .array([.number($0[0]), .number($0[1])]) })])])])
        o["world"] = .object(world)
        map = .object(o)
        files["map.json"] = map.prettyData
        if let theme { files["theme.json"] = Data(theme.utf8) }
        for name in ["rock", "sand", "snow", "earth"] { files["textures/\(name).png"] = Self.pngHeader(32) }
        let report = MapValidation.check(wad: MapWad(files: files))
        #expect(report.ok, "\(report.errors)")
        let design = try #require(report.wadDesigns.first)
        MapLibrary.addCustom([design])
        var req = CourseRequest(mapID: design.id)
        req.solo = SoloPlan()
        let course = CourseGenerator.make(req, ftp: 250, mass: 80)
        let w = WorldModel(course: course, choice: SceneryChoice(world: .auto, time: .auto, weather: .auto))
        let lake = try #require(w.lakes.polys.first)
        return (w, lake, try #require(w.lakeLevels.first))
    }

    /// A PNG's signature and header: all the checks read of a texture.
    private static func pngHeader(_ side: UInt32) -> Data {
        var d = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
        for v in [side, side] { d.append(contentsOf: [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]) }
        d.append(contentsOf: [8, 6, 0, 0, 0, 0, 0, 0, 0])
        return d
    }

    /// The vertices of a built tile's scatter (its trees, plants and rocks), in world metres.
    private func scatterPoints(_ out: TileBuilder.Output) -> [SIMD3<Float>] {
        [out.propsGeo, out.foliageGeo].compactMap { $0 }.flatMap { box -> [SIMD3<Float>] in
            guard let src = box.geometry.sources(for: .vertex).first else { return [] }
            return src.data.withUnsafeBytes { raw in
                (0..<src.vectorCount).map { i in
                    let at = src.dataOffset + i * src.dataStride
                    return SIMD3(raw.load(fromByteOffset: at, as: Float.self), raw.load(fromByteOffset: at + 4, as: Float.self),
                                 raw.load(fromByteOffset: at + 8, as: Float.self))
                }
            }
        }
    }

    /// Nothing the scatter grows stands under a map file's lake water (trees, bushes and rocks on its bed).
    @Test func nothingGrowsUnderAMapFilesLake() throws {
        defer { MapLibrary.removeDownloaded() }
        let (w, lake, level) = try lakeWorld(theme: nil)
        let c = lake.centre
        var grown = 0, under = 0
        for dj in -1...0 {
            for di in -1...0 {
                let key = TileKey(i: Int32((c.x / TileBuilder.size).rounded(.down)) + Int32(di), j: Int32((c.y / TileBuilder.size).rounded(.down)) + Int32(dj))
                for p in scatterPoints(TileBuilder.build(w, key, lod: 0, props: true)) {
                    grown += 1
                    if lake.contains(SIMD2(p.x, p.z)), lake.signedDistance(SIMD2(p.x, p.z)) < -4, p.y < level - 0.1 { under += 1 }
                }
            }
        }
        #expect(grown > 0, "the wood round the lake grows")
        #expect(under == 0, "\(under) of the scatter's \(grown) vertices stand under the lake's water")
    }

    /// Kinds of block (theme.json's `ground.blocks`): sand on a lake's bed and its bank, stone on the steep and down a
    /// cliff's side, snow above the snow line, turf (the ground's own) elsewhere; and the kind reaches the tile's corners
    /// (y = shade + 2 × kind), where a map without kinds keeps every corner's shade under 2.
    @Test func blocksOfStoneSandAndSnow() throws {
        defer { MapLibrary.removeDownloaded() }
        let theme = #"""
            {"ground":{"blocks":{"size":4,"side":"earth.png","own":true,"stone":{"top":"rock.png","steep":0.5,"deep":6},
             "sand":{"top":"sand.png","above":3},"snow":{"top":"snow.png"}}}}
            """#
        let (w, lake, level) = try lakeWorld(theme: theme)
        let b = try #require(w.blocks)
        #expect(b.own != nil && b.stoneSteep == 0.5 && b.stoneDeep == 6 && b.sandAbove == 3 && b.snow)
        let c = lake.centre
        #expect(w.blockKind(at: c, top: level - 3, slope: 0, cell: 4) == .sand, "the lake's bed")
        #expect(w.blockKind(at: c + SIMD2(124, 0), top: level + 2, slope: 0, cell: 4) == .sand, "its bank, under 3 m over the water")
        #expect(w.blockKind(at: c + SIMD2(124, 0), top: level + 8, slope: 0, cell: 4) == .turf, "higher up the bank, turf")
        let field = c + SIMD2(0, 200)
        #expect(w.blockKind(at: field, top: level + 8, slope: 0.1, cell: 4) == .turf)
        #expect(w.blockKind(at: field, top: level + 8, slope: 0.7, cell: 4) == .stone, "steep ground")
        #expect(w.blockKind(at: field, top: w.snowline + 4, slope: 0.1, cell: 4) == .snow)
        #expect(w.blockKind(at: field, top: w.snowline + 4, slope: 0.7, cell: 4) == .stone, "a steep slope is bare rock, snow line or not")

        // Over the lake the tile's corners carry sand (kind 2: y from 4).
        let key = TileKey(i: Int32((c.x / TileBuilder.size).rounded(.down)), j: Int32((c.y / TileBuilder.size).rounded(.down)))
        let mesh = TileBuilder.blockGround(w, key, lod: 0, b)
        #expect(mesh.uvs.contains { $0.y >= 4 && $0.y < 6 }, "sand by the lake")
        #expect(mesh.uvs.allSatisfy { $0.y < 128 }, "a side's phase is one of sixteen, times 8")

        // Without kinds every corner is its shade alone.
        let (plain, _, _) = try lakeWorld(theme: #"{"ground":{"blocks":{"size":4}}}"#)
        let pb = try #require(plain.blocks)
        #expect(pb.own == nil && pb.stoneSteep == nil && pb.sandAbove == nil && !pb.snow)
        #expect(TileBuilder.blockGround(plain, key, lod: 0, pb).uvs.allSatisfy { $0.y.truncatingRemainder(dividingBy: 8) <= 1.0001 })
    }
}
