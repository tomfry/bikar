import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// `.bikarwad` maps (format 2, AGENTS.md): the zip reader and writer, the map's ID, reading a folder, every refusal,
/// the checks of what's in a map, the app's designs, and the example maps in the repository.
final class MapWadTests: XCTestCase {
    // MARK: Samples

    /// A small map with a bit of everything: a template route, a theme, a skin, a cast, a model and a texture.
    static func sample() throws -> MapWad {
        var files = try MapTemplate.make(id: "test-loop").files
        files["theme.json"] = Data(##"{"time":"night","weather":"clear","pixelArt":true,"sky":{"zenith":"#140404","horizon":"#7a1a08","stars":false},"water":{"color":"#ff5a00","glow":1.5,"flow":0.3},"fog":{"color":"#2a0806","near":120,"far":900},"music":"dark","ground":{"texture":"ground.png","tile":16}}"##.utf8)
        files["skins/red-team.json"] = Data(##"{"name":"Red Team","pattern":"flames","color":"#7a0c0c","accent":"#ffb000"}"##.utf8)
        files["cast.json"] = Data(##"{"riders":[{"id":"ash","name":"Ash Grey","emoji":"🔥","skin":"red-team","specialty":"all-rounder","personality":"deadpan","strength":1.02,"bio":"Rides at night.","lines":{"attack":["Heat rising, {user}."],"beatYou":["Try again."]}}]}"##.utf8)
        files["models/post.obj"] = Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".utf8)
        files["textures/ground.png"] = png(64)
        return MapWad(files: files)
    }

    /// A PNG's signature and IHDR, which is all the checks read.
    static func png(_ w: Int, _ h: Int? = nil) -> Data {
        var d = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
        for v in [w, h ?? w] { d.append(contentsOf: [UInt8(v >> 24 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]) }
        d.append(contentsOf: [8, 6, 0, 0, 0, 0, 0, 0, 0])
        return d
    }

    // MARK: The zip

    func testZipRoundTripsAndIsDeterministic() throws {
        var files: [String: Data] = ["map.json": Data(repeating: 0x41, count: 5000), "empty.txt": Data(), "models/a.obj": Data("v 0 0 0\n".utf8)]
        var rng = SeededRNG(seed: 4)
        files["textures/noise.png"] = Data((0..<3000).map { _ in UInt8.random(in: 0...255, using: &rng) })
        let zip = MapZip.write(files)
        XCTAssertEqual(try MapZip.read(zip), files)
        XCTAssertEqual(MapZip.write(files), zip, "the same files make the same bytes")
        XCTAssertTrue(MapZip.looksLikeZip(zip))
        XCTAssertLessThan(zip.count, 5000 + 3000, "the repetitive file is deflated")
    }

    func testTheSameMapHasTheSameIDZippedUnzippedAndFileByFile() throws {
        let wad = try Self.sample()
        let id = wad.contentID
        XCTAssertEqual(try MapWad.decode(wad.zipped()).contentID, id)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wad-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try wad.writeFolder(dir)
        // Things a Mac or the preview tool leave in a folder aren't part of the map.
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent(".DS_Store"))
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("preview-map.png"))
        XCTAssertEqual(try MapWad.read(folder: dir).contentID, id)
        XCTAssertEqual(try MapWad.read(contentsOf: dir).files, wad.files)
        // Signatures don't change it; any other file does.
        XCTAssertEqual(wad.countersigned(by: Identity.generate(bits: 0)).contentID, id)
        XCTAssertNotEqual(wad.replacing("theme.json", with: Data("{}".utf8)).contentID, id)
        // The exact bytes hashed: path, size and SHA-256, a line each, sorted.
        let list = String(decoding: wad.identityList, as: UTF8.self)
        let lines = list.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.map { String($0.split(separator: " ")[0]) }, wad.files.keys.filter { $0 != "signatures.json" }.sorted())
        let theme = wad.files["theme.json"]!
        XCTAssertTrue(lines.contains("theme.json \(theme.count) \(theme.sha256().hex)"))
        XCTAssertTrue(list.hasSuffix("\n"))
        XCTAssertEqual(id, wad.identityList.sha256().hex)
    }

    func testZipsFromOtherToolsRead() throws {
        let wad = try Self.sample()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wad-tools-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("test-loop")
        try wad.writeFolder(folder)
        func run(_ tool: String, _ args: [String], in cwd: URL) throws -> Bool {
            guard fm.isExecutableFile(atPath: tool) else { return false }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.currentDirectoryURL = cwd
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        }
        // Info-ZIP with the files at the top; a Mac's Compress on the folder itself (one folder round it, data
        // descriptors, __MACOSX); and Info-ZIP on the folder.
        var tried = 0
        if try run("/usr/bin/zip", ["-q", "-r", "-X", "../top.zip", "."], in: folder) {
            XCTAssertEqual(try MapWad.decode(Data(contentsOf: dir.appendingPathComponent("top.zip"))).contentID, wad.contentID)
            tried += 1
        }
        if try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", "test-loop", "mac.zip"], in: dir) {
            XCTAssertEqual(try MapWad.decode(Data(contentsOf: dir.appendingPathComponent("mac.zip"))).contentID, wad.contentID)
            tried += 1
        }
        if try run("/usr/bin/zip", ["-q", "-r", "folder.zip", "test-loop"], in: dir) {
            XCTAssertEqual(try MapWad.decode(Data(contentsOf: dir.appendingPathComponent("folder.zip"))).contentID, wad.contentID)
            tried += 1
        }
        // And ours unzips with the system's unzip.
        let ours = dir.appendingPathComponent("ours.bikarwad")
        try wad.write(to: ours)
        let out = dir.appendingPathComponent("unzipped")
        if try run("/usr/bin/unzip", ["-q", ours.path, "-d", out.path], in: dir) {
            XCTAssertEqual(try MapWad.read(folder: out).contentID, wad.contentID)
            tried += 1
        }
        if tried == 0 { throw XCTSkip("no zip tools here") }
    }

    /// A zip made by hand, with any field wrong.
    struct RawEntry {
        var name: String
        var data: Data
        var deflate = false
        var flags: UInt16 = 0
        var method: UInt16? = nil
        var mode: UInt32 = 0o100644
        var crc: UInt32? = nil
        var rawSize: UInt32? = nil
        var storedSize: UInt32? = nil
        var localName: String? = nil
        var descriptor = false
    }

    static func rawZip(_ entries: [RawEntry], prefix: Data = Data(), gap: Data = Data(), trailing: Data = Data()) -> Data {
        var out = prefix
        var central = Data()
        func le16(_ d: inout Data, _ v: UInt16) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
        func le32(_ d: inout Data, _ v: UInt32) { le16(&d, UInt16(v & 0xFFFF)); le16(&d, UInt16(v >> 16)) }
        for (k, e) in entries.enumerated() {
            if k == 1 { out.append(gap) }
            let body = e.deflate ? MapPackage.deflate(e.data)! : e.data
            let method = e.method ?? (e.deflate ? 8 : 0)
            let flags = e.flags | (e.descriptor ? 8 : 0)
            let crc = e.crc ?? MapZip.crc32(e.data)
            let raw = e.rawSize ?? UInt32(e.data.count)
            let stored = e.storedSize ?? UInt32(body.count)
            let offset = UInt32(out.count)
            let local = Data((e.localName ?? e.name).utf8), name = Data(e.name.utf8)
            le32(&out, 0x0403_4B50); le16(&out, 20); le16(&out, flags); le16(&out, method); le16(&out, 0); le16(&out, 0x21)
            le32(&out, e.descriptor ? 0 : crc); le32(&out, e.descriptor ? 0 : stored); le32(&out, e.descriptor ? 0 : raw)
            le16(&out, UInt16(local.count)); le16(&out, 0)
            out.append(local)
            out.append(body)
            if e.descriptor { le32(&out, 0x0807_4B50); le32(&out, crc); le32(&out, stored); le32(&out, raw) }
            le32(&central, 0x0201_4B50); le16(&central, 0x0314); le16(&central, 20); le16(&central, flags); le16(&central, method)
            le16(&central, 0); le16(&central, 0x21); le32(&central, crc); le32(&central, stored); le32(&central, raw)
            le16(&central, UInt16(name.count)); le16(&central, 0); le16(&central, 0); le16(&central, 0); le16(&central, 0)
            le32(&central, e.mode << 16); le32(&central, offset)
            central.append(name)
        }
        out.append(trailing)
        let cd = UInt32(out.count)
        out.append(central)
        le32(&out, 0x0605_4B50); le16(&out, 0); le16(&out, 0); le16(&out, UInt16(entries.count)); le16(&out, UInt16(entries.count))
        le32(&out, UInt32(central.count)); le32(&out, cd); le16(&out, 0)
        return out
    }

    func testTheZipReaderRefusesEveryTrick() throws {
        let map = Data(##"{"format":2}"##.utf8)
        let ok = RawEntry(name: "map.json", data: map)
        // Made by hand the right way, it reads, with or without data descriptors.
        XCTAssertEqual(try MapZip.read(Self.rawZip([ok, RawEntry(name: "cast.json", data: Data(repeating: 7, count: 900), deflate: true, descriptor: true)])).count, 2)

        func refuses(_ zip: Data, _ phrase: String, limits: MapZip.Limits = .standard, line: UInt = #line) {
            XCTAssertThrowsError(try MapWad.decode(zip, limits: { var l = MapWadLimits(); l.zip = limits; return l }()), line: line) { e in
                XCTAssertTrue("\(e)".contains(phrase), "expected “\(phrase)”, got “\(e)”", line: line)
            }
        }
        refuses(Data(), "isn't a zip")
        refuses(Data(repeating: 0x50, count: 200), "isn't a zip")
        refuses(Self.rawZip([ok, RawEntry(name: "theme.json", data: map, flags: 1)]), "encrypted")
        refuses(Self.rawZip([ok, RawEntry(name: "theme.json", data: Data("map.json".utf8), mode: 0o120777)]), "link")
        refuses(Self.rawZip([ok, RawEntry(name: "/etc/passwd", data: map)]), "absolute")
        refuses(Self.rawZip([ok, RawEntry(name: "../map.json", data: map)]), "“..”")
        refuses(Self.rawZip([ok, RawEntry(name: "models/../map.json", data: map)]), "“..”")
        refuses(Self.rawZip([ok, RawEntry(name: "models\\a.obj", data: map)]), "backslash")
        refuses(Self.rawZip([ok, RawEntry(name: "models//a.obj", data: map)]), "empty part")
        refuses(Self.rawZip([ok, ok]), "appears twice")
        refuses(Self.rawZip([ok, RawEntry(name: "m\u{E4}p.json", data: map)]), "printable ASCII")
        refuses(Self.rawZip([ok, RawEntry(name: "readme.txt", data: map)]), "isn't part of a map")
        refuses(Self.rawZip([ok, RawEntry(name: "models/sub/a.obj", data: map)]), "isn't part of a map")
        refuses(Self.rawZip([ok, RawEntry(name: "Theme.json", data: map)]), "lower case")
        refuses(Self.rawZip([ok, RawEntry(name: "theme.json", data: map, method: 12)]), "method 12")
        refuses(Self.rawZip([ok], prefix: Data(repeating: 0, count: 10)), "bytes before")
        refuses(Self.rawZip([ok, ok.renamed("theme.json")], gap: Data(repeating: 0, count: 5)), "bytes before theme.json")
        refuses(Self.rawZip([ok], trailing: Data(repeating: 0, count: 5)), "bytes after the last entry")
        refuses(Self.rawZip([RawEntry(name: "map.json", data: map, crc: 1234)]), "CRC-32")
        refuses(Self.rawZip([RawEntry(name: "map.json", data: map, localName: "cast.json")]), "local header names another file")
        refuses(Self.rawZip([RawEntry(name: "map.json", data: map, rawSize: 0xFFFF_FFFF)]), "zip64")
        refuses(Self.rawZip([RawEntry(name: "map.json", data: map, rawSize: 99)]), "two sizes differ")
        refuses(Self.rawZip([RawEntry(name: "map.json", data: map, descriptor: true)]).replacingLast4(of: 0x0807_4B50), "match its directory record")
        // A zip bomb: megabytes of zeros that say they're small, or that say they're huge.
        let zeros = Data(repeating: 0, count: 8 << 20)
        refuses(Self.rawZip([ok, RawEntry(name: "cast.json", data: zeros, deflate: true, rawSize: 1000)]), "doesn't unzip to")
        refuses(Self.rawZip([ok, RawEntry(name: "cast.json", data: Data(repeating: 0, count: 100), deflate: true, rawSize: 20 << 20)]), "at most")
        // A file that inflates to less than it says.
        refuses(Self.rawZip([ok, RawEntry(name: "cast.json", data: Data(repeating: 1, count: 500), deflate: true, rawSize: 600)]), "doesn't unzip to")
        // Damaged deflate data.
        var broken = RawEntry(name: "cast.json", data: Data(repeating: 1, count: 500), deflate: true)
        broken.storedSize = 3
        refuses(Self.rawZip([ok, broken]), "entry")
        // Limits.
        var few = MapZip.Limits()
        few.files = 2
        refuses(Self.rawZip([ok, ok.renamed("theme.json"), ok.renamed("cast.json")]), "at most 2", limits: few)
        var small = MapZip.Limits()
        small.totalRawBytes = 20
        refuses(Self.rawZip([ok, ok.renamed("theme.json")]), "unzips to more than", limits: small)
        var tiny = MapZip.Limits()
        tiny.fileBytes = 50
        refuses(Self.rawZip([ok, ok.renamed("theme.json")]), "a map can be at most", limits: tiny)

        // A Mac's extras are skipped, and one folder round everything comes off.
        let mac = Self.rawZip([RawEntry(name: "my-map/", data: Data()), RawEntry(name: "my-map/map.json", data: map),
                               RawEntry(name: "my-map/.DS_Store", data: Data([0, 1])), RawEntry(name: "__MACOSX/my-map/._map.json", data: Data([9]))])
        XCTAssertEqual(try MapWad.decode(mac).files, ["map.json": map])
    }

    func testAFolderIsReadUnderTheSameRules() throws {
        let wad = try Self.sample()
        let fm = FileManager.default
        func folder(_ edit: (URL) throws -> Void) throws -> URL {
            let dir = fm.temporaryDirectory.appendingPathComponent("wad-folder-\(UUID().uuidString)")
            try wad.writeFolder(dir)
            try edit(dir)
            return dir
        }
        func refuses(_ dir: URL, _ phrase: String, line: UInt = #line) {
            defer { try? fm.removeItem(at: dir) }
            XCTAssertThrowsError(try MapWad.read(folder: dir), line: line) { e in
                XCTAssertTrue("\(e)".contains(phrase), "expected “\(phrase)”, got “\(e)”", line: line)
            }
        }
        refuses(try folder { try fm.createSymbolicLink(at: $0.appendingPathComponent("cast.json.link"), withDestinationURL: $0.appendingPathComponent("cast.json")) }, "link")
        refuses(try folder { try Data().write(to: $0.appendingPathComponent("notes.txt")) }, "isn't part of a map")
        refuses(try folder { try fm.createDirectory(at: $0.appendingPathComponent("music"), withIntermediateDirectories: true) }, "isn't a folder a map has")
        refuses(try folder { try Data().write(to: $0.appendingPathComponent("textures/Rock.png")) }, "lower case")
        refuses(try folder { try fm.removeItem(at: $0.appendingPathComponent("theme.json")); try fm.createSymbolicLink(at: $0.appendingPathComponent("theme.json"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts")) }, "link")
    }

    // MARK: What's in a map

    func testASampleChecksOutAndCarriesItsParts() throws {
        let r = MapValidation.check(wad: try Self.sample())
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(r.routes.count, 1)
        XCTAssertEqual(r.theme?.time, .night)
        XCTAssertEqual(r.theme?.water.glow, 1.5)
        XCTAssertEqual(r.theme?.music, .dark)
        XCTAssertEqual(r.skins["red-team"]?.pattern, .flames)
        XCTAssertEqual(r.cast.first?.specialty, .allRounder)
        XCTAssertEqual(r.cast.first?.lines["attack"], ["Heat rising, {user}."])
        XCTAssertEqual(r.models, ["post"])
        XCTAssertEqual(r.textures["ground.png"], 64)
        XCTAssertFalse(r.checkedByBikar)
        XCTAssertTrue(r.warnings.contains { $0.message.contains("unsigned") })
        // Its designs: namespaced ids, solo only, the regions' country, the theme.
        let d = try XCTUnwrap(r.wadDesigns.first)
        XCTAssertEqual(d.id, "loop@\(r.contentHash!.prefix(6).hex)")
        XCTAssertEqual(d.index, 0)
        XCTAssertEqual(d.lockedTo, [.village])
        XCTAssertEqual(d.theme?.time, .night)
        XCTAssertNil(d.dataFile)
    }

    func testTheTemplateChecksOut() throws {
        let r = MapValidation.check(wad: try MapTemplate.make(id: "my-first-map"))
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(r.file?.name, "My First Map")
        let lap = try XCTUnwrap(r.routes.first)
        XCTAssertEqual(lap.banners.count, 2, "a climb and a sprint: \(lap.banners)")
        XCTAssertGreaterThan(lap.ascent, 20)
        XCTAssertFalse(r.warnings.contains { $0.path.hasSuffix("legs") }, "the legs fit the drawn loop: \(r.warnings)")
    }

    func testChecksRefuseBrokenParts() throws {
        let base = try Self.sample()
        func errors(_ edit: (inout [String: Data]) -> Void) -> [MapIssue] {
            var files = base.files
            edit(&files)
            return MapValidation.check(wad: MapWad(files: files)).errors
        }
        func refuses(_ phrase: String, line: UInt = #line, _ edit: (inout [String: Data]) -> Void) {
            let e = errors(edit)
            XCTAssertTrue(e.contains { "\($0)".contains(phrase) }, "expected “\(phrase)”, got \(e)", line: line)
        }
        refuses("is missing") { $0["map.json"] = nil }
        refuses("isn't part of a map") { $0["notes.txt"] = Data() }
        refuses("isn't a colour") { $0["theme.json"] = Data(##"{"sky":{"zenith":"red"}}"##.utf8) }
        refuses("outside") { $0["theme.json"] = Data(##"{"water":{"glow":9}}"##.utf8) }
        refuses("isn't sunrise") { $0["theme.json"] = Data(##"{"time":"noon"}"##.utf8) }
        refuses("isn't in textures/") { $0["theme.json"] = Data(##"{"ground":{"texture":"lava.png"}}"##.utf8) }
        refuses("nearer than far") { $0["theme.json"] = Data(##"{"fog":{"near":900,"far":100}}"##.utf8) }
        refuses("isn't valid JSON") { $0["theme.json"] = Data("{".utf8) }
        refuses("isn't one of") { $0["skins/red-team.json"] = Data(##"{"name":"Red","color":"#ff0000","pattern":"tartan"}"##.utf8) }
        refuses("isn't in skins/") { $0["skins/red-team.json"] = nil }
        refuses("isn't one emoji") { $0["cast.json"] = Data(##"{"riders":[{"id":"a1","name":"Ash","emoji":"AB","specialty":"climber","personality":"deadpan"}]}"##.utf8) }
        refuses("{nope}") { $0["cast.json"] = Data(##"{"riders":[{"id":"a1","name":"Ash","emoji":"🔥","specialty":"climber","personality":"deadpan","lines":{"attack":["Go {nope}"]}}]}"##.utf8) }
        refuses("links") { $0["cast.json"] = Data(##"{"riders":[{"id":"a1","name":"Ash","emoji":"🔥","specialty":"climber","personality":"deadpan","bio":"See www.example.com"}]}"##.utf8) }
        refuses("used by two riders") { $0["cast.json"] = Data(##"{"riders":[{"id":"a1","name":"Ash","emoji":"🔥","specialty":"climber","personality":"deadpan"},{"id":"a1","name":"Cinder","emoji":"🔥","specialty":"climber","personality":"deadpan"}]}"##.utf8) }
        refuses("Letters, numbers") { $0["cast.json"] = Data(##"{"riders":[{"id":"a1","name":"Ash_99","emoji":"🔥","specialty":"climber","personality":"deadpan"}]}"##.utf8) }
        refuses("isn't a PNG") { $0["textures/ground.png"] = Data("not a png".utf8) }
        refuses("square") { $0["textures/ground.png"] = Self.png(64, 32) }
        refuses("power-of-two") { $0["textures/ground.png"] = Self.png(100) }
        refuses("which isn't there") { $0["models/rock.far.obj"] = Data() }
        refuses("models/rock.distant.obj") { $0["models/rock.distant.obj"] = Data() }
        // A city's books and the viewpoints: everything they name is in the map.
        refuses("landmarks.json landmarks.tower.model") { $0["landmarks.json"] = Data(##"{"landmarks":{"tower":{"model":"tower"}}}"##.utf8) }
        refuses("isn't one of the map's routes") { $0["landmarks.json"] = Data(##"{"landmarks":{"tower":{"model":"post","fitted":{"nope":["post"]}}}}"##.utf8) }
        refuses("needs the map's sign kit") {
            $0["landmarks.json"] = Data(##"{"landmarks":{"stop":{"model":"post","signs":[{"style":"tube","text":"Market","at":[0,3,0],"size":[1,1]}]}}}"##.utf8)
        }
        refuses("isn't a field of a landmark") { $0["landmarks.json"] = Data(##"{"landmarks":{"tower":{"model":"post","colour":"red"}}}"##.utf8) }
        let signs = ##"{"signs":{"tube":{"plate":"sign.png","size":[64,48],"board":[1.5,1.2],"text":{"x":2,"y":24,"width":60,"fit":56,"font":20,"least":8,"color":"#ffffff"}}}}"##
        refuses("signs.json signs.tube.plate") { $0["signs.json"] = Data(signs.utf8) }
        refuses("doesn't fit in sign.png") { $0["signs.json"] = Data(signs.utf8); $0["textures/sign.png"] = Self.png(32) }
        XCTAssertTrue(errors { $0["signs.json"] = Data(signs.utf8); $0["textures/sign.png"] = Self.png(64) }.isEmpty)
        refuses("city-kit.json parts.mast") { $0["city-kit.json"] = Data(##"{"styles":[{"name":"brick","colors":["#a8604a"]}],"parts":{"mast":"mast"}}"##.utf8) }
        XCTAssertTrue(errors { $0["city-kit.json"] = Data(##"{"styles":[{"name":"brick","colors":["#a8604a"]}],"parts":{"mast":"post","flag":"base:flag"}}"##.utf8) }.isEmpty)
        refuses("viewpoints.json viewpoints.coast.model") { $0["viewpoints.json"] = Data(##"{"viewpoints":{"coast":{"model":"bench","names":["The Point","Old Harbour"]}}}"##.utf8) }
        refuses("isn't a field of viewpoints.json") { $0["viewpoints.json"] = Data(##"{"lookouts":{}}"##.utf8) }
        refuses("make it square") { $0["preview.png"] = Self.png(512, 256) }
        refuses("says \"format\": 2") { files in
            files["map.json"] = String(decoding: files["map.json"]!, as: UTF8.self).replacingOccurrences(of: "\"format\": 2", with: "\"format\": 1").data(using: .utf8)!
        }
        refuses("isn't in models/") { $0["props.json"] = Data(##"{"props":[{"model":"gate","at":[0,0]}]}"##.utf8) }
        XCTAssertTrue(errors { $0["props.json"] = Data(##"{"props":[{"model":"post","at":[0,0]},{"model":"base:bench","at":[1,1]}]}"##.utf8) }.isEmpty)
        // Scenes: a layout of models, placed by props.json like one.
        let scene = Data(##"{"pieces":[{"model":"post","at":[0,0]},{"model":"base:bench","at":[3,1],"yaw":90}]}"##.utf8)
        XCTAssertTrue(errors {
            $0["scenes/yard.json"] = scene
            $0["props.json"] = Data(##"{"props":[{"scene":"yard","at":[10,10],"clear":12}]}"##.utf8)
        }.isEmpty)
        refuses("isn't in scenes/") { $0["props.json"] = Data(##"{"props":[{"scene":"yard","at":[10,10]}]}"##.utf8) }
        refuses("scenes/yard.json pieces[0].model") { $0["scenes/yard.json"] = Data(##"{"pieces":[{"model":"gate","at":[0,0]}]}"##.utf8) }
        refuses("isn't a field of a piece") { $0["scenes/yard.json"] = Data(##"{"pieces":[{"model":"post","at":[0,0],"spin":1}]}"##.utf8) }
        refuses("isn't one of the map's routes") { $0["props.json"] = Data(##"{"props":[{"model":"post","along":{"route":"nope","every":10}}]}"##.utf8) }
        refuses("one of \"at\", \"along\" or \"scatter\"") { $0["props.json"] = Data(##"{"props":[{"model":"post"}]}"##.utf8) }
    }

    /// A baseline JPEG's start and frame header, which is all the checks read.
    static func jpeg(_ w: Int, _ h: Int? = nil) -> Data {
        var d = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00])
        let hh = h ?? w
        d.append(contentsOf: [0xFF, 0xC0, 0x00, 0x11, 0x08, UInt8(hh >> 8), UInt8(hh & 0xFF), UInt8(w >> 8), UInt8(w & 0xFF), 0x03])
        d.append(contentsOf: [0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9])
        return d
    }

    /// The drawn map (chart.json and its picture) and the world's landmarks are checked against what's in the map.
    func testTheDrawnMapAndTheLandmarksAreTheMapsOwn() throws {
        let base = try Self.sample()
        func check(_ edit: (inout [String: Data]) throws -> Void) rethrows -> MapReport {
            var files = base.files
            try edit(&files)
            return MapValidation.check(wad: MapWad(files: files))
        }
        let chart = ##"{"title":"TEST LOOP","subtitle":"THE LOOP · {route}","picture":"chart.png","card":{"saturation":1.35,"shade":true},"labels":{"regions":"#e8e2f0","hide":["The Shelf"]},"landmarks":{"tower":{"name":"The Tower","color":"#e84a3c","badge":["bolt.fill"],"mark":"tower"}}}"##
        let landmarks = Data(##"{"landmarks":{"tower":{"model":"post"}},"sites":[{"kind":"tower","at":[0,0]}]}"##.utf8)
        let ok = check { $0["chart.json"] = Data(chart.utf8); $0["chart.png"] = Self.png(512); $0["landmarks.json"] = landmarks }
        XCTAssertTrue(ok.errors.isEmpty, "\(ok.errors)")
        XCTAssertFalse(ok.warnings.contains { $0.path.hasPrefix("chart") }, "\(ok.warnings)")
        let book = try ChartBook.read(Data(chart.utf8))
        XCTAssertEqual(book.subtitle(route: "Lap"), "THE LOOP · LAP")
        XCTAssertEqual(book.tone, ChartBook.Tone())
        XCTAssertEqual(book.card, ChartBook.Tone(brightness: 1, saturation: 1.35, shade: true))
        XCTAssertEqual(book.landmarks["tower"]?.mark, "tower")
        // A JPEG will do as well as a PNG; the picture's size is read from its header.
        XCTAssertEqual(JPEGHeader.size(Self.jpeg(3072))?.width, 3072)
        let jpg = chart.replacingOccurrences(of: "chart.png", with: "chart.jpg")
        XCTAssertTrue(check { $0["chart.json"] = Data(jpg.utf8); $0["chart.jpg"] = Self.jpeg(3072); $0["landmarks.json"] = landmarks }.errors.isEmpty)
        func refuses(_ phrase: String, line: UInt = #line, _ edit: (inout [String: Data]) -> Void) {
            let e = check(edit).errors
            XCTAssertTrue(e.contains { "\($0)".contains(phrase) }, "expected “\(phrase)”, got \(e)", line: line)
        }
        refuses("chart.png isn't in the map") { $0["chart.json"] = Data(chart.utf8) }
        refuses("square, 256–4096 px") { $0["chart.json"] = Data(chart.utf8); $0["chart.png"] = Self.png(512, 256) }
        refuses("isn't a JPEG") { $0["chart.json"] = Data(jpg.utf8); $0["chart.jpg"] = Self.png(512) }
        refuses("isn't a field of chart.json") { $0["chart.json"] = Data(##"{"title":"X Y","painted":true,"colour":"#ffffff"}"##.utf8) }
        refuses("or is painted") { $0["chart.json"] = Data(##"{"title":"X Y"}"##.utf8) }
        refuses("isn't a mark") { $0["chart.json"] = Data(##"{"title":"X Y","painted":true,"landmarks":{"tower":{"mark":"pyramid"}}}"##.utf8) }
        refuses("isn't a symbol's name") { $0["chart.json"] = Data(##"{"title":"X Y","painted":true,"landmarks":{"tower":{"badge":["Bolt Fill"]}}}"##.utf8) }
        refuses("isn't part of a map") { $0["chart.gif"] = Data() }
        // A picture nothing names, a painter with no network and a landmark the map hasn't got are only flagged.
        let flagged = check { $0["chart.json"] = Data(##"{"title":"X Y","painted":true,"landmarks":{"spire":{"name":"Spire"}}}"##.utf8); $0["chart.png"] = Self.png(512) }
        XCTAssertTrue(flagged.errors.isEmpty, "\(flagged.errors)")
        for path in ["chart.png", "chart.json painted", "chart.json landmarks"] {
            XCTAssertTrue(flagged.warnings.contains { $0.path == path }, "\(path): \(flagged.warnings)")
        }

        // map.json's landmarks are drawn from the map's own landmark book: a kind it hasn't got is flagged.
        func landmarked(_ kind: String, book: Data?) throws -> MapReport {
            try check { files in
                var w: [MapIssue] = []
                var file = try MapFile(data: files["map.json"]!, warnings: &w)
                file.world.landmarks = [MapFile.Landmark(kind: kind, at: SIMD2(0, 0))]
                files["map.json"] = file.canonicalData
                files["landmarks.json"] = book
            }
        }
        XCTAssertFalse(try landmarked("tower", book: landmarks).warnings.contains { $0.path == "world.landmarks[0].kind" })
        XCTAssertTrue(try landmarked("castle", book: landmarks).warnings.contains { $0.path == "world.landmarks[0].kind" })
        XCTAssertTrue(try landmarked("tower", book: nil).warnings.contains { $0.path == "world.landmarks[0].kind" && $0.message.contains("no landmarks.json") })

        // A route's `labels` (its small maps name its landmarks and riders) is the map's to say, and comes through.
        var w: [MapIssue] = []
        var file = try MapFile(data: base.files["map.json"]!, warnings: &w)
        XCTAssertFalse(file.routes[0].labels)
        file.routes[0].labels = true
        let back = try MapFile(data: file.canonicalData, warnings: &w)
        XCTAssertTrue(back.routes[0].labels)
        XCTAssertTrue(RouteDesign(file: back, route: back.routes[0]).labels)
        XCTAssertEqual(BuiltInPacks.designs.filter(\.labels).map(\.id), ["london"], "London's card names its landmarks, as it did")
    }

    /// A model's lighter versions (`.far`, `.mid`, `.distant`) and its bakes for particular routes (`<name>--<route>`)
    /// count as one model against the limit: a ride draws one of them.
    func testAModelCountsOnceWithItsVersionsAndBakes() throws {
        XCTAssertEqual(MapWad.kind(of: "models/tree.mid.obj"), .model(name: "tree", level: .mid))
        XCTAssertEqual(MapWad.kind(of: "models/tree.distant.obj"), .model(name: "tree", level: .distant))
        XCTAssertEqual(MapWad.kind(of: "models/palace--loop.obj"), .model(name: "palace--loop", level: .near))
        XCTAssertNil(MapWad.kind(of: "models/tree.near.obj"))
        XCTAssertNil(MapWad.kind(of: "models/.far.obj"))
        for name in ["landmarks.json", "city-kit.json", "signs.json", "viewpoints.json"] { XCTAssertNil(MapWad.pathProblem(name), name) }
        XCTAssertEqual(MapWad.family("palace--loop"), "palace")
        XCTAssertEqual(MapWad.family("lava-rock_2"), "lava-rock_2")
        let tri = Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".utf8)
        var files = try Self.sample().files
        var limits = MapWadLimits.standard
        limits.models = 3
        // post, and the palace with its far version and two bakes: two models.
        for name in ["palace", "palace.far", "palace--loop", "palace--ring", "tree", "tree.mid", "tree.distant"] { files["models/\(name).obj"] = tri }
        var r = MapValidation.check(wad: MapWad(files: files), wadLimits: limits)
        XCTAssertEqual(r.modelFamilies, 3)
        XCTAssertFalse(r.errors.contains { $0.path == "models" }, "\(r.errors)")
        XCTAssertEqual(r.lighterTriangles, ["tree.mid": 1, "tree.distant": 1])
        files["models/gate.obj"] = tri
        r = MapValidation.check(wad: MapWad(files: files), wadLimits: limits)
        XCTAssertTrue(r.errors.contains { $0.path == "models" && $0.message.contains("this map has 4") }, "\(r.errors)")
    }

    /// `bikar map models`: every base model a map can place, read as a map's models are, with its versions, tints,
    /// named parts, size and the catalogue's name.
    func testTheBaseModelsAreListed() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/" + BaseFolder.models)
        guard FileManager.default.fileExists(atPath: folder.path) else { throw XCTSkip("no Content/\(BaseFolder.models)") }
        let list = try ModelListing.list(folder: folder)
        // The models sit in folders by kind (`ModelFolder`), each file name once, none loose at the top (its data files).
        let tree = ModelFolder(folder)
        XCTAssertEqual(tree.twice, [], "a file in two folders")
        let loose = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".obj") || $0.hasSuffix(".usdz") }
        XCTAssertEqual(loose, [], "models at the top of Base/models, not in a folder by kind")
        let files = tree.files.keys.filter { $0.hasSuffix(".obj") }
        XCTAssertEqual(list.count, Set(files.map { MapWad.family(String($0.dropLast(4)).components(separatedBy: ".")[0]) }).count)
        XCTAssertEqual(list.filter { $0.problem != nil }.map(\.name), [], "every base model reads")
        // Each has its full version, and some extent (a lawn that lies on the ground is flat).
        XCTAssertEqual(list.filter { $0.triangles[.near] == nil || simd_reduce_max($0.size) <= 0 }.map(\.name), [])
        let man = try XCTUnwrap(list.first { $0.name == "man" })
        XCTAssertEqual(man.title, "Man")
        XCTAssertTrue(man.tints.contains("clothes"), "\(man.tints)")
        XCTAssertEqual(man.parts.map(\.name), ["arm-left", "arm-right", "forearm-left", "forearm-right", "head"])
        XCTAssertNotNil(man.triangles[.mid])
        let turbine = try XCTUnwrap(list.first { $0.name == "wind-turbine" })
        XCTAssertEqual(turbine.parts.map(\.name), ["rotor"])
        XCTAssertTrue(turbine.line(library: "base").hasPrefix("base:wind-turbine  "))
        print("[models] \(list.count) base models; e.g. " + man.line(library: "base"))
    }

    /// A map's folder may hold scenes/<name>.json; a scene's name follows the other files' rules.
    func testScenesAreAMapsFiles() throws {
        XCTAssertEqual(MapWad.kind(of: "scenes/fuel-stop.json"), .scene(name: "fuel-stop"))
        XCTAssertNil(MapWad.kind(of: "scenes/Fuel Stop.json"))
        XCTAssertNil(MapWad.kind(of: "scenes/a/b.json"))
        XCTAssertNotNil(MapWad.pathProblem("scenes/-yard.json"))
        XCTAssertTrue(MapWad.pathProblem("scenes/Yard.json")?.contains("lower case") ?? false)
        var files = try Self.sample().files
        files["scenes/yard.json"] = Data(##"{"pieces":[{"model":"base:bench","at":[0,0]}]}"##.utf8)
        let wad = try MapWad.decode(MapWad(files: files).zipped())
        XCTAssertEqual(wad.files["scenes/yard.json"], files["scenes/yard.json"])
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("scenes-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        try wad.writeFolder(dir)
        XCTAssertEqual(try MapWad.read(folder: dir).contentID, wad.contentID)
        files["scenes/Yard.json"] = files.removeValue(forKey: "scenes/yard.json")
        XCTAssertThrowsError(try MapWad.decode(MapWad(files: files).zipped())) { XCTAssertTrue("\($0)".contains("lower case"), "\($0)") }
    }

    func testSignaturesProveTheAuthorAndCatchTampering() throws {
        let key = Identity.generate(bits: 0)
        var files = try Self.sample().files
        var v = try JSONValue.parse(files["map.json"]!)
        guard case .object(var o) = v, case .object(var a)? = o["author"] else { return XCTFail() }
        a["key"] = .string(key.publicKey.hex)
        o["author"] = .object(a)
        v = .object(o)
        files["map.json"] = v.prettyData
        let signed = MapWad(files: files).countersigned(by: key)
        let r = MapValidation.check(wad: signed)
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(r.signedBy, key.publicKey)
        XCTAssertFalse(r.checkedByBikar)
        XCTAssertTrue(MapValidation.check(wad: signed, maintainerKeys: [key.publicKey.hex]).checkedByBikar, "a maintainer's signature is Checked by Bikar")
        // Changed after signing: the signature no longer matches.
        var tampered = signed.files
        tampered["theme.json"] = Data("{}".utf8)
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: tampered)).errors.contains { $0.message.contains("changed after it was signed") })
    }

    func testThemeDrivesTheWorld() throws {
        let r = MapValidation.check(wad: try Self.sample())
        let theme = try XCTUnwrap(r.theme)
        var a = Atmosphere.make(.night, .clear, azimuth: 0, snowy: false)
        theme.apply(to: &a)
        XCTAssertEqual(a.zenith, Atmosphere.lin(0x140404))
        XCTAssertEqual(a.horizon, Atmosphere.lin(0x7A1A08))
        XCTAssertEqual(a.stars, 0)
        // Clouds as the weather has them unless the theme says how many.
        XCTAssertEqual(a.clouds, Atmosphere.make(.night, .clear, azimuth: 0, snowy: false).clouds)
        for (n, said) in [("0", Float(0)), ("0.4", 0.4)] {
            var sky = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
            let (cloudy, issues) = MapTheme.read(Data(#"{"sky":{"clouds":\#(n)}}"#.utf8), textures: [])
            try XCTUnwrap(cloudy).apply(to: &sky)
            XCTAssertTrue(issues.isEmpty)
            XCTAssertEqual(sky.clouds, said)
        }
        XCTAssertEqual(a.water, Atmosphere.lin(0xFF5A00))
        XCTAssertEqual(a.waterGlow, 1.5)
        // Closed by `far`, counted from `near`, where it begins; its own colour beside the horizon's; the lava's pace.
        XCTAssertEqual(a.fogDensity, Float(3.0 / (900 - 120)), accuracy: 1e-7)
        XCTAssertEqual(a.fogNear, 120)
        XCTAssertEqual(a.fogColor, Atmosphere.lin(0x2A0806))
        XCTAssertEqual(a.waterFlow, 0.3, accuracy: 1e-6)
        // A fixed time and weather win over the rider's choice.
        let d = try XCTUnwrap(r.wadDesigns.first)
        MapLibrary.addDownloaded([d])
        defer { MapLibrary.removeDownloaded() }
        var req = CourseRequest(mapID: d.id)
        req.solo = SoloPlan()
        let course = CourseGenerator.make(req, ftp: 250, mass: 80)
        XCTAssertEqual(course.request.design.id, d.id)
        let plan = WorldPlan.make(course: course, choice: SceneryChoice(world: .auto, time: .day, weather: .rain))
        XCTAssertEqual(plan.time, .night)
        XCTAssertEqual(plan.weather, .clear)
        XCTAssertEqual(plan.biomes, [.village])
    }

    func testRegionsGiveARouteItsCountry() {
        let route = MapFile.Route(id: "r", name: "Road", points: [SIMD2(0, 0), SIMD2(100, 0), SIMD2(100, 100), SIMD2(0, 100)], legs: [])
        var world = MapFile.World(box: MapFile.Box(origin: SIMD2(-500, -500), size: 1000))
        XCTAssertEqual(MapFile.regionScenery(world, route), [])
        world.regions = [MapFile.Region(name: "Red", biome: "mars", centre: SIMD2(50, 50), radius: 800),
                         MapFile.Region(name: "Far", biome: "snow", centre: SIMD2(5000, 5000), radius: 100),
                         MapFile.Region(name: "Odd", biome: "moon", centre: SIMD2(50, 50), radius: 800)]
        XCTAssertEqual(MapFile.regionScenery(world, route), ["mars"])
    }

    // MARK: The maps in the repository

    /// Every map folder in Content/community/maps checks out, and any copy of it in the app's example maps is the same map
    /// (repack it with `bikar map pack` after changing the folder).
    func testTheCommunityMapsCheckOutAndTheirPacksAreCurrent() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let maps = repo.appendingPathComponent("Content/community/maps")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: maps.path))?.filter { !$0.hasPrefix(".") }.sorted() ?? []
        if names.isEmpty { throw XCTSkip("no Content/community/maps in \(repo.path)") }
        for name in names {
            let wad = try MapWad.read(folder: maps.appendingPathComponent(name))
            let r = MapValidation.check(wad: wad)
            XCTAssertTrue(r.ok, "\(name): \(r.errors)")
            XCTAssertEqual(r.file?.id, name, "the folder is named after the map's id")
            XCTAssertLessThan(r.placedTriangles, MapWadLimits.standard.placedTriangles / 2, "\(name) is well inside the limit on what a map places")
            XCTAssertFalse(r.warnings.contains { $0.path.hasSuffix(".legs") }, "\(name): legs and drawn loops agree: \(r.warnings)")
            for s in r.routes {
                let steepest = s.lap.course.segments.map { abs($0.grade) }.max() ?? 0
                XCTAssertLessThan(steepest, 12, "\(name) \(s.id)")
            }
            let pack = repo.appendingPathComponent("Content/ExampleMaps/\(name).bikarwad")
            if FileManager.default.fileExists(atPath: pack.path) {
                XCTAssertEqual(try MapWad.decode(Data(contentsOf: pack)).contentID, wad.contentID,
                               "\(pack.lastPathComponent) is out of date: run `bikar map pack Content/community/maps/\(name) \(pack.path)`")
            }
        }
    }

    /// The maps that come with Bikar (every `.bikarwad` in `Content/ExampleMaps`, added to every rider's maps):
    /// each is exactly its folder in Content/community/maps (the same map ID, so a rider's copy and the gallery's are the same
    /// map), named after its map, and signed with the maintainer's key, so it shows Checked by Bikar.
    func testTheMapsThatComeWithBikarAreTheirFoldersAndCheckedByBikar() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let shipped = repo.appendingPathComponent("Content/ExampleMaps")
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: shipped.path)) ?? []).filter { $0.hasSuffix(".\(MapWad.fileExtension)") }.sorted()
        if files.isEmpty { throw XCTSkip("no Content/ExampleMaps in \(repo.path)") }
        XCTAssertEqual(files, ["blocklands.bikarwad", "box-hill.bikarwad", "cheddar-gorge.bikarwad", "inferno-run.bikarwad"],
                       "Bikar comes with Box Hill, Cheddar Gorge, Inferno Run and The Blocklands")
        for name in files {
            let stem = String(name.dropLast(MapWad.fileExtension.count + 1))
            let source = repo.appendingPathComponent("Content/community/maps/\(stem)")
            guard FileManager.default.fileExists(atPath: source.appendingPathComponent(MapWad.mapEntry).path) else {
                XCTFail("\(name) has no folder in Content/community/maps/\(stem): every map Bikar comes with is made from one")
                continue
            }
            let packed = try MapWad.decode(Data(contentsOf: shipped.appendingPathComponent(name)))
            XCTAssertEqual(packed.contentID, try MapWad.read(folder: source).contentID,
                           "\(name) isn't its folder: run `bikar map pack Content/community/maps/\(stem) Content/ExampleMaps/\(name)`")
            let r = MapValidation.check(wad: packed)
            XCTAssertTrue(r.ok, "\(name): \(r.errors)")
            XCTAssertEqual(r.file?.id, stem, "\(name) is named after its map's id")
            XCTAssertTrue(r.checkedByBikar, "\(name) is signed with the maintainer's key (`bikar map sign`), so it's Checked by Bikar")
        }
    }
}

private extension MapWadTests.RawEntry {
    func renamed(_ name: String) -> Self {
        var e = self
        e.name = name
        return e
    }
}

private extension Data {
    /// Breaks a data descriptor's CRC (just after its signature).
    func replacingLast4(of signature: UInt32) -> Data {
        var d = self
        let sig = [UInt8(signature & 0xFF), UInt8(signature >> 8 & 0xFF), UInt8(signature >> 16 & 0xFF), UInt8(signature >> 24)]
        let bytes = [UInt8](d)
        guard let at = (0...(bytes.count - 4)).first(where: { Array(bytes[$0..<($0 + 4)]) == sig }) else { return d }
        d[d.startIndex + at + 4] ^= 0xFF
        return d
    }
}
