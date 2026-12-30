#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// Map files (docs/map-format.md): the canonical JSON, the package, signing, validation, and every built-in map going
/// design → file → design without a change to how it rides.
final class MapFileTests: XCTestCase {
    static let resources = MapFile.findResources(from: URL(fileURLWithPath: #filePath))
    static let exports: [MapExport]? = resources.flatMap { try? MapFile.builtIns(resources: $0) }

    func builtIns() throws -> [MapExport] {
        try XCTUnwrap(Self.exports, "couldn't export the built-in maps (Content not found from \(#filePath)?)")
    }

    // MARK: Canonical JSON

    func testNumbersAreWrittenAsRFC8785Says() {
        // RFC 8785 appendix B, by bit pattern.
        let vectors: [(UInt64, String)] = [
            (0x0000_0000_0000_0000, "0"), (0x8000_0000_0000_0000, "0"), (0x0000_0000_0000_0001, "5e-324"),
            (0x8000_0000_0000_0001, "-5e-324"), (0x7FEF_FFFF_FFFF_FFFF, "1.7976931348623157e+308"),
            (0xFFEF_FFFF_FFFF_FFFF, "-1.7976931348623157e+308"), (0x4340_0000_0000_0000, "9007199254740992"),
            (0xC340_0000_0000_0000, "-9007199254740992"), (0x4430_0000_0000_0000, "295147905179352830000"),
            (0x44B5_2D02_C7E1_4AF5, "9.999999999999997e+22"), (0x44B5_2D02_C7E1_4AF6, "1e+23"),
            (0x44B5_2D02_C7E1_4AF7, "1.0000000000000001e+23"), (0x444B_1AE4_D6E2_EF4E, "999999999999999700000"),
            (0x444B_1AE4_D6E2_EF4F, "999999999999999900000"), (0x444B_1AE4_D6E2_EF50, "1e+21"),
            (0x3EB0_C6F7_A0B5_ED8C, "9.999999999999997e-7"), (0x3EB0_C6F7_A0B5_ED8D, "0.000001"),
            (0x41B3_DE43_5555_5553, "333333333.3333332"), (0x41B3_DE43_5555_5554, "333333333.33333325"),
            (0x41B3_DE43_5555_5555, "333333333.3333333"), (0x41B3_DE43_5555_5556, "333333333.3333334"),
            (0x41B3_DE43_5555_5557, "333333333.33333343"), (0xBECB_F647_612F_3696, "-0.0000033333333333333333"),
            (0x4314_3FF3_C1CB_0959, "1424953923781206.2"),
        ]
        for (bits, text) in vectors {
            XCTAssertEqual(JSONValue.canonicalNumber(Double(bitPattern: bits)), text, String(bits, radix: 16))
        }
        XCTAssertEqual(JSONValue.canonicalNumber(0.3515), "0.3515")
        XCTAssertEqual(JSONValue.canonicalNumber(-2450.25), "-2450.25")
        XCTAssertEqual(JSONValue.canonicalNumber(160), "160")
        XCTAssertEqual(JSONValue.canonicalNumber(1e-7), "1e-7")
        XCTAssertEqual(JSONValue.canonicalNumber(0.1 + 0.2), "0.30000000000000004")
        // Every one reads back to the same double.
        for x in [0.3515, -2450.25, 1e-7, 0.1 + 0.2, 123_456.789, 5e-324, 9.999999999999997e22] {
            XCTAssertEqual(Double(JSONValue.canonicalNumber(x)), x)
        }
    }

    func testStringsAndKeysAreCanonical() throws {
        let v = JSONValue.object(["b": .num(1), "a": .array([.bool(true), .null]), "€": .string("x"), "B": .num(2.5),
                                  "s": .string("\u{8}\t\n\u{c}\r\u{1f}\"\\/é😀")])
        let text = String(decoding: v.canonicalData, as: UTF8.self)
        XCTAssertEqual(text, #"{"B":2.5,"a":[true,null],"b":1,"s":"\b\t\n\f\r\u001f\"\\/é😀","€":"x"}"#)
        XCTAssertEqual(try JSONValue.parse(v.canonicalData), v)
        XCTAssertEqual(try JSONValue.parse(v.prettyData), v)
    }

    func testTheParserIsStrict() {
        let bad: [(String, String)] = [
            ("{\"a\":1,}", "expected a key"), ("[1,2,]", "unexpected character"), ("{\"a\":1 // hi\n}", "expected ',' or '}'"),
            ("{\"a\":1,\"a\":2}", "appears twice"), ("[01]", "leading zero"), ("[NaN]", "unexpected character"),
            ("[1e999]", "too big"), ("[\"\\ud800\"]", "lone surrogate"), ("[\"a\nb\"]", "control character"),
            ("\u{FEFF}[1]", "byte order mark"), ("[1] 2", "after the end"), ("[\"\\x\"]", "unknown escape"),
            (String(repeating: "[", count: 100) + String(repeating: "]", count: 100), "nested more than"), ("", "ends too soon"),
            ("{\"a\" 1}", "expected ':'"), ("[1.]", "digits after the decimal point"),
        ]
        for (text, phrase) in bad {
            XCTAssertThrowsError(try JSONValue.parse(Data(text.utf8)), text) { e in
                XCTAssertTrue("\(e)".contains(phrase), "\(text): \(e)")
            }
        }
        XCTAssertThrowsError(try JSONValue.parse(Data([0x5B, 0x22, 0xFF, 0x22, 0x5D]))) // not UTF-8
        XCTAssertThrowsError(try JSONValue.parse(Data("{\n  \"a\": [1,\n  x]\n}".utf8))) { e in
            XCTAssertEqual((e as? JSONParseError)?.line, 3, "says where")
        }
        XCTAssertEqual(try JSONValue.parse(Data(#" {"a" : [ -0.5e+2 , "\u00e9\ud83d\ude00\/" ] } "#.utf8)),
                       .object(["a": .array([.number(-50), .string("é😀/")])]))
    }

    // MARK: Built-in maps

    /// For every map in the library: design → package bytes → design gives the same route and the same set lap.
    func testEveryBuiltInMapRoundTripsAndRidesTheSame() throws {
        let exports = try builtIns()
        var decoded: [String: MapFile] = [:]
        for e in exports {
            let bytes = try e.package().encoded()
            let (file, warnings) = try MapPackage.decode(bytes).file()
            XCTAssertEqual(warnings, [], e.file.id)
            XCTAssertEqual(file, e.file.withLumpHashes(e.lumps), e.file.id)
            for r in file.routes { decoded[r.id] = file }
        }
        XCTAssertEqual(Set(decoded.keys), Set(MapLibrary.all.map(\.id)), "every map, nothing else")
        var exactPoints = 0, nearPoints = 0, worst = 0.0
        for d in MapLibrary.all {
            let file = try XCTUnwrap(decoded[d.id])
            let route = try XCTUnwrap(file.routes.first { $0.id == d.id })
            let back = RouteDesign(file: file, route: route)

            // Everything but the drawn coordinates comes back to the bit.
            XCTAssertEqual(back.id, d.id)
            XCTAssertEqual(back.index, d.index, d.id)
            XCTAssertEqual(back.name, d.name)
            XCTAssertEqual(back.blurb, d.blurb)
            XCTAssertEqual(back.isLoop, d.isLoop)
            XCTAssertEqual(back.lockedTo, d.lockedTo, d.id)
            XCTAssertEqual(back.suits, d.suits, d.id)
            XCTAssertEqual(back.startAt, d.startAt)
            XCTAssertEqual(back.legs, d.legs, d.id)
            XCTAssertEqual(back.wind, d.wind, d.id)
            XCTAssertEqual(back.metresPerUnit, d.metresPerUnit, d.id)
            XCTAssertEqual(back.riverWidth, d.riverWidth)
            XCTAssertEqual(back.dataFile, d.dataFile, d.id)
            XCTAssertEqual(back.dataLo, d.dataLo, d.id)
            XCTAssertEqual(back.dataSize, d.dataSize, d.id)
            XCTAssertEqual(back.streets, d.streets, d.id)
            XCTAssertEqual(back.nodes, d.nodes, d.id)
            XCTAssertEqual(back.startHeight, d.startHeight, d.id)
            XCTAssertEqual(back.splits.map { [$0.u0, $0.u1] }, d.splits.map { [$0.u0, $0.u1] }, d.id)
            XCTAssertEqual(back.splits.map(\.altLegs), d.splits.map(\.altLegs), d.id)
            XCTAssertEqual(back.splits.map(\.altName), d.splits.map(\.altName), d.id)
            XCTAssertEqual(back.splits.map(\.altNodes), d.splits.map(\.altNodes), d.id)
            XCTAssertEqual(back.landmarks.map(\.kind), d.landmarks.map(\.kind))
            XCTAssertEqual(back.landmarks.map(\.yaw), d.landmarks.map(\.yaw))

            // The drawn coordinates: files hold metres, so a unit coordinate comes back exactly or within an ulp or two.
            var pairs: [(SIMD2<Double>, SIMD2<Double>)] = Array(zip(back.points, d.points))
            pairs += Array(zip(back.splits.flatMap(\.alt), d.splits.flatMap(\.alt)))
            pairs += Array(zip(back.river, d.river))
            pairs += Array(zip(back.landmarks.map(\.at), d.landmarks.map(\.at)))
            XCTAssertEqual(back.points.count, d.points.count)
            XCTAssertEqual(back.splits.flatMap(\.alt).count, d.splits.flatMap(\.alt).count)
            XCTAssertEqual(back.river.count, d.river.count)
            for (a, b) in pairs {
                if a == b { exactPoints += 1 } else { nearPoints += 1 }
                worst = max(worst, simd_reduce_max(simd_abs(a - b)))
            }
            if d.dataFile != "velora" { XCTAssertEqual(back, d, "London's routes come back to the bit") }

            // The set lap: the same length, profile, forks, banners and wind, so the same physics hash. (The hash is
            // a function of the rules version, the id and exactly these; MapLap caches by id, so the round trip is
            // built under its own id and compared ingredient by ingredient.)
            let lap = MapLap.of(d)
            let lapBack = MapLap.of(RouteDesign(file: file, route: route, id: "\(d.id)@roundtrip"))
            XCTAssertTrue(lapBack.ridesLike(lap), "\(d.id) rides the same")
            XCTAssertEqual(lapBack.length, lap.length, d.id)
            XCTAssertEqual(lapBack.segments.map(\.name), lap.segments.map(\.name), d.id)
            XCTAssertEqual(lapBack.segments.map(\.start), lap.segments.map(\.start), d.id)
            XCTAssertEqual(lapBack.forks.count, lap.forks.count, d.id)
            XCTAssertEqual(lapBack.forks.map(\.altLength), lap.forks.map(\.altLength), d.id)
            XCTAssertEqual(lapBack.forks.map(\.altTitle), lap.forks.map(\.altTitle), d.id)
            XCTAssertEqual(lapBack.forks.map(\.mainTitle), lap.forks.map(\.mainTitle), d.id)
            XCTAssertEqual(lapBack.forks.map(\.altSide), lap.forks.map(\.altSide), d.id)
            XCTAssertNotEqual(lapBack.physicsHash, lap.physicsHash, "a namespaced id is a different map on the network")
        }
        XCTAssertLessThan(worst, 1e-15, "within an ulp or two of the unit box")
        print("[maps] coordinates exact: \(exactPoints), within \(worst): \(nearPoints)")
    }

    func testTheExportIsDeterministicAndCanonical() throws {
        let a = try builtIns()
        let resources = try XCTUnwrap(Self.resources)
        let b = try MapFile.builtIns(resources: resources)
        for (x, y) in zip(a, b) {
            let px = try x.package(), py = try y.package()
            XCTAssertEqual(px.contentID, py.contentID, "same tree, same map ID")
            // Decode and encode again: the same bytes.
            let (file, _) = try px.file()
            XCTAssertEqual(file.canonicalData, px.mapJSON, x.file.id)
            // Through the container, compressed or not: the same ID.
            XCTAssertEqual(try MapPackage.decode(px.encoded()).contentID, px.contentID)
            XCTAssertEqual(try MapPackage.decode(px.encoded(compress: false)).contentID, px.contentID)
            XCTAssertLessThan(px.encoded().count, px.encoded(compress: false).count)
            // Through Codable too.
            let viaCodable = try JSONDecoder().decode(MapFile.self, from: JSONEncoder().encode(file))
            XCTAssertEqual(viaCodable.canonicalData, px.mapJSON)
            // London is drawn in its own metres, so it comes back to the bit; Velora's unit coordinates have 4
            // decimals, and near the box's west and north edges metres can't hit every one (an ulp off, above).
            if x.file.id == "london" { XCTAssertEqual(x.inexact, 0) } else { XCTAssertLessThan(x.inexact, 2000, x.file.id) }
            XCTAssertEqual(x.notes, [], "\(x.file.id): every route gets back its river, landmarks and data file")
        }
    }

    func testBuiltInPackagesCheckOut() throws {
        for e in try builtIns() {
            let bytes = try e.package().encoded()
            for bundled in [true, false] {
                let r = MapValidation.check(data: bytes, bundled: bundled)
                XCTAssertEqual(r.errors, [], "\(e.file.id) bundled: \(bundled)")
                XCTAssertTrue(r.canonical)
                XCTAssertEqual(r.routes.count, e.file.routes.count)
                for s in r.routes {
                    let built = MapLap.of(try XCTUnwrap(MapLibrary.find(s.id)))
                    XCTAssertTrue(s.lap.ridesLike(built), s.id)
                    XCTAssertEqual(s.designID == s.id, bundled, "community maps get namespaced ids")
                    XCTAssertEqual(s.multiplayer, MapLibrary.isMultiplayer(s.id))
                }
                // Unsigned, so flagged; nothing else worth a warning apart from community-only notes.
                XCTAssertFalse(r.isSigned)
                let other = r.warnings.filter { !$0.message.contains("unsigned") && !$0.message.contains("index") && !$0.message.contains("reserved")
                    && !$0.message.contains("word filter") }
                XCTAssertEqual(other, [], e.file.id)
            }
        }
    }

    func testVeloraWorldAndLondonDataSurvive() throws {
        let exports = try builtIns()
        let velora = try XCTUnwrap(exports.first { $0.file.id == "velora" })
        let back = try MapPackage.decode(try velora.package().encoded()).file().0
        let island = try XCTUnwrap(back.world.island)
        let pack = try XCTUnwrap(BuiltInPacks.pack("velora")).file.world
        XCTAssertEqual(island.lo, pack.box.origin)
        XCTAssertEqual(island.size, pack.box.size)
        XCTAssertEqual(island.base, pack.terrain?.base)
        XCTAssertEqual(island.coasts, pack.terrain?.coasts)
        XCTAssertEqual(island.lake, pack.terrain?.lakes.first?.points)
        XCTAssertEqual(island.lakeLevel, pack.terrain?.lakes.first?.level)
        XCTAssertEqual(island.hills, pack.terrain?.hills)
        XCTAssertEqual(island.regions.map(\.name), pack.regions.map(\.name))
        XCTAssertEqual(island.regions.map(\.biome.fileName), pack.regions.map(\.biome))
        XCTAssertEqual(island.regions.map(\.centre), pack.regions.map(\.centre))
        XCTAssertEqual(island.regions.map(\.radius), pack.regions.map(\.radius))
        // The road network, in the road builder's own layout: every road and junction as the pack has them (but the
        // roads' surfaces, which that layout doesn't hold).
        let network = try MapFile.network(fromRoadsJSON: island.networkJSON)
        let packNetwork = try XCTUnwrap(pack.network)
        XCTAssertEqual(network.nodes, packNetwork.nodes)
        XCTAssertEqual(network.roads, packNetwork.roads.map { var r = $0; r.surface = nil; return r })
        XCTAssertGreaterThan(packNetwork.roads.filter { $0.surface != nil }.count, 0, "some roads have a surface of their own")
        XCTAssertGreaterThan(back.world.network?.roads.count ?? 0, 100)
        XCTAssertTrue(back.routes.allSatisfy { $0.box == nil && $0.city == nil }, "Velora's routes share the island's box")
        XCTAssertEqual(back.routes.map(\.id), BuiltInPacks.pack("velora")?.designs.map(\.id))

        // London: one city, its two routes on the city's one box and sharing its one lump of buildings, kept once.
        let london = try XCTUnwrap(exports.first { $0.file.id == "london" })
        let pkg = try MapPackage.decode(try london.package().encoded())
        let file = try pkg.file().0
        let londonPack = try XCTUnwrap(BuiltInPacks.pack("london"))
        XCTAssertEqual(file.routes.map(\.id), londonPack.designs.map(\.id))
        XCTAssertEqual(file.world.geo?.origin, SIMD2(51.4950, -0.1330))
        XCTAssertEqual(file.license, "ODbL-1.0")
        XCTAssertEqual(file.world.rivers.count, 1)
        XCTAssertEqual(file.world.landmarks.count, londonPack.file.world.landmarks.count)
        let city = try Data(contentsOf: XCTUnwrap(Self.resources).appendingPathComponent("Cities/London/london.json"))
        XCTAssertEqual(file.world.lumps.map(\.name), ["london.json"], "one city lump, named once")
        XCTAssertEqual(file.world.lumps.first?.kind, "city")
        XCTAssertEqual(file.world.lumps.first?.sha256, city.sha256().hex)
        XCTAssertEqual(Array(pkg.lumps.keys), ["london.json"])
        XCTAssertEqual(pkg.lumps["london.json"], city, "london.json is the bundled file, byte for byte")
        XCTAssertEqual(file.world.box, londonPack.file.world.box)
        for (d, r) in zip(londonPack.designs, file.routes) {
            XCTAssertEqual(d.dataFile, "london", d.id)
            XCTAssertNil(r.city, "\(d.id): the world's only city lump, so the route needn't name it")
            XCTAssertNil(r.box, "\(d.id): on the city's box")
            XCTAssertEqual(r.unitBox(in: file.world), MapFile.Box(origin: d.dataLo, size: d.dataSize), d.id)
            let back = RouteDesign(file: file, route: r)
            XCTAssertEqual(back.dataFile, "london", "\(d.id) reads the shared lump")
            XCTAssertEqual(back.landmarks.map(\.kind), d.landmarks.map(\.kind), "\(d.id) sees the landmarks in its box")
        }
    }

    // MARK: Signing

    func testSignaturesProveTheAuthorAndCatchTampering() throws {
        let author = Identity.generate(bits: 0), curator = Identity.generate(bits: 0)
        let unsigned = try Self.samplePackage()
        let r0 = MapValidation.check(package: unsigned)
        XCTAssertTrue(r0.ok, "\(r0.errors)")
        XCTAssertFalse(r0.isSigned)
        XCTAssertTrue(r0.warnings.contains { $0.message.contains("unsigned") })

        let signed = try unsigned.signed(by: author)
        XCTAssertNotEqual(signed.contentID, unsigned.contentID, "naming the author's key makes a new map.json")
        XCTAssertEqual(try signed.file().0.author.key, author.publicKey.hex)
        let r1 = MapValidation.check(data: signed.encoded())
        XCTAssertTrue(r1.ok, "\(r1.errors)")
        XCTAssertEqual(r1.signedBy, author.publicKey)
        XCTAssertFalse(r1.warnings.contains { $0.message.contains("unsigned") })
        XCTAssertEqual(try signed.signed(by: author).contentID, signed.contentID, "re-signing keeps the ID")

        // A curator vouches for it without changing it.
        let vouched = signed.countersigned(by: curator)
        XCTAssertEqual(vouched.contentID, signed.contentID)
        let r2 = MapValidation.check(data: vouched.encoded())
        XCTAssertEqual(r2.signedBy, author.publicKey)
        XCTAssertEqual(r2.endorsedBy, [curator.publicKey])

        // Change one byte of map.json: the signature no longer matches.
        var json = [UInt8](signed.mapJSON)
        let at = try XCTUnwrap(String(decoding: json, as: UTF8.self).range(of: "Ring Road")).lowerBound.utf16Offset(in: String(decoding: json, as: UTF8.self))
        json[at] = UInt8(ascii: "W")
        let tampered = MapPackage(mapJSON: Data(json), lumps: signed.lumps, signatures: signed.signatures)
        let r3 = MapValidation.check(data: tampered.encoded())
        XCTAssertFalse(r3.ok)
        XCTAssertTrue(r3.errors.contains { $0.message.contains("changed after it was signed") }, "\(r3.errors)")
        XCTAssertNil(r3.signedBy)

        // Change a lump: its hash in map.json catches it, signed or not.
        var lumps = signed.lumps
        lumps["city.json"]!.append(0x20)
        let r4 = MapValidation.check(data: MapPackage(mapJSON: signed.mapJSON, lumps: lumps, signatures: signed.signatures).encoded())
        XCTAssertFalse(r4.ok)
        XCTAssertTrue(r4.errors.contains { $0.message.contains("has been changed or damaged") }, "\(r4.errors)")

        // A forged signature, and one from someone who isn't the author.
        var forged = signed.signatures
        forged[0].signature[5] ^= 1
        XCTAssertFalse(MapValidation.check(package: MapPackage(mapJSON: signed.mapJSON, lumps: signed.lumps, signatures: forged)).ok)
        let byOther = unsigned.countersigned(by: curator)
        let r5 = MapValidation.check(package: byOther)
        XCTAssertTrue(r5.ok)
        XCTAssertNil(r5.signedBy, "only the author's key makes it signed")
        XCTAssertEqual(r5.endorsedBy, [curator.publicKey])
    }

    // MARK: Validation

    func testValidationRejectsBrokenMapsWithUsefulMessages() throws {
        func check(_ change: (inout MapFile) -> Void, limits: MapLimits = .standard) throws -> MapReport {
            var f = try Self.sampleFile()
            change(&f)
            return MapValidation.check(package: try MapPackage(file: f, lumps: ["city.json": Self.cityLump]), limits: limits)
        }
        func expect(_ path: String, _ phrase: String, limits: MapLimits = .standard, _ change: (inout MapFile) -> Void,
                    file: StaticString = #filePath, line: UInt = #line) throws {
            let r = try check(change, limits: limits)
            XCTAssertFalse(r.ok, "expected an error at \(path)", file: file, line: line)
            XCTAssertTrue(r.errors.contains { $0.path == path && $0.message.contains(phrase) },
                          "expected “\(phrase)” at \(path), got \(r.errors)", file: file, line: line)
        }
        XCTAssertTrue(try check { _ in }.ok, "the sample is fine")

        // An open loop: the points stop half way round.
        try expect("routes[0].points", "doesn't come back to where it starts") { $0.routes[0].points.removeLast(20) }
        // A 20% climb (and the matching descent, so the loop still closes).
        try expect("routes[0].legs[1]", "20.0%") { $0.routes[0].legs[1].grade = 20; $0.routes[0].legs[2].grade = -20 }
        try expect("routes[0].legs[1]", "20.0% limit") { $0.routes[0].legs[1].grade = 20; $0.routes[0].legs[2].grade = -20 }
        // A profile that doesn't come back to its start height.
        try expect("routes[0].legs", "doesn't come back to the height it starts at") { $0.routes[0].legs[1].grade = 8 }
        // A fork whose other road climbs where the main road doesn't.
        try expect("routes[0].forks[0].legs", "meet again at the same height") { $0.routes[0].forks[0].legs[1].grade = 0 }
        // Overlapping forks.
        try expect("routes[0].forks[1]", "mustn't overlap") { $0.routes[0].forks.append($0.routes[0].forks[0]) }
        // Legs nothing like the road's length.
        try expect("routes[0].legs", "add up to") { $0.routes[0].legs[0].length *= 6 }
        // Bad names.
        try expect("name", "no links") { $0.name = "Ride www.spam.com" }
        try expect("routes[0].name", "word Bikar doesn't allow") { $0.routes[0].name = "Shit Hill" }
        try expect("routes[0].streets[0].name", "isn't allowed") { $0.routes[0].streets[0].name = "Ring 🚲" }
        try expect("author.name", "Please choose a different name") { $0.author.name = "Fuckface" }
        try expect("routes[0].id", "isn't allowed") { $0.routes[0].id = "Ring Road" }
        try expect("routes[0].legs[0].kind", "isn't a kind of leg") { $0.routes[0].legs[0].kind = "teleport" }
        try expect("routes[0].nodes[1]", "isn't a junction") { $0.routes[0].nodes = ["N", "Nowhere"] }
        // City lumps: a route naming one that isn't there; two lumps and a route that doesn't say which.
        try expect("routes[0].city", "isn't a city lump") { $0.routes[0].city = "paris.json" }
        let two = try { () throws -> MapReport in
            var f = try Self.sampleFile()
            f.world.lumps.append(MapFile.Lump(name: "more.json", kind: "city", sha256: "", bytes: 0))
            return MapValidation.check(package: try MapPackage(file: f, lumps: ["city.json": Self.cityLump, "more.json": Self.cityLump]))
        }()
        XCTAssertTrue(two.errors.contains { $0.path == "routes[0].city" && $0.message.contains("say which") }, "\(two.errors)")
        // A route with its own box: its lap is measured in it.
        let boxed = try check { $0.routes[0].box = MapFile.Box(origin: .zero, size: 2000) }
        XCTAssertTrue(boxed.ok, "\(boxed.errors)")
        // Too many points, for the limits given.
        var few = MapLimits.standard
        few.routePoints = 10
        try expect("routes[0].points", "needs 4 to 10 points", limits: few) { _ in }

        // Things that are only flagged.
        // (A format 1 map's landmarks are drawn from the data it rides, which this check can't see: their kinds are checked
        // against a map's own landmarks.json in format 2, MapWadTests.)
        let flagged = try check { $0.routes[0].scenery = ["volcano"]; $0.world.landmarks = [MapFile.Landmark(kind: "eiffelTower", at: SIMD2(900, 900))] }
        XCTAssertTrue(flagged.ok)
        XCTAssertTrue(flagged.warnings.contains { $0.path == "routes[0].scenery[0]" })
        XCTAssertFalse(flagged.warnings.contains { $0.path == "world.landmarks[0].kind" })
    }

    func testFilesFromNewerVersionsAndUnknownFieldsAreHandled() throws {
        let base = try JSONValue.parse(Self.samplePackage().mapJSON)
        func with(_ edit: (inout [String: JSONValue]) -> Void) -> MapReport {
            guard case .object(var o) = base else { return MapReport() }
            edit(&o)
            return MapValidation.check(package: MapPackage(mapJSON: JSONValue.object(o).canonicalData, lumps: ["city.json": Self.cityLump]))
        }
        let newer = with { $0["format"] = .num(3) }
        XCTAssertTrue(newer.errors.contains { $0.path == "format" && $0.message.contains("newer Bikar") }, "\(newer.errors)")
        // Format 2 is read, but it's a .bikarwad's: a .bikarmap holds format 1.
        let two = with { $0["format"] = .num(2) }
        XCTAssertTrue(two.errors.contains { $0.path == "format" && $0.message.contains(".bikarwad") }, "\(two.errors)")
        let needs = with { $0["requires"] = .array([.string("holograms")]) }
        XCTAssertTrue(needs.errors.contains { $0.path == "requires" && $0.message.contains("holograms") })
        let missing = with { $0["routes"] = nil }
        XCTAssertTrue(missing.errors.contains { $0.path == "routes" && $0.message.contains("missing") })
        let wrongType = with { o in
            guard case .array(var rs) = o["routes"], case .object(var r) = rs[0] else { return }
            r["legs"] = .string("flat")
            rs[0] = .object(r)
            o["routes"] = .array(rs)
        }
        XCTAssertTrue(wrongType.errors.contains { $0.path == "routes[0].legs" && $0.message.contains("expected a list") }, "\(wrongType.errors)")
        // A field from a newer map maker: ignored, with a warning, and the map still loads.
        let extra = with { o in
            guard case .array(var rs) = o["routes"], case .object(var r) = rs[0] else { return }
            r["colour"] = .string("red")
            rs[0] = .object(r)
            o["routes"] = .array(rs)
        }
        XCTAssertTrue(extra.ok, "\(extra.errors)")
        XCTAssertTrue(extra.warnings.contains { $0.path == "routes[0].colour" })
    }

    func testBrokenPackagesAreRefused() throws {
        let good = try Self.samplePackage().encoded()
        func refuses(_ data: Data, _ phrase: String, limits: MapLimits = .standard, line: UInt = #line) {
            let r = MapValidation.check(data: data, limits: limits)
            XCTAssertFalse(r.ok, line: line)
            XCTAssertTrue(r.errors.contains { $0.message.contains(phrase) }, "expected “\(phrase)”, got \(r.errors)", line: line)
        }
        XCTAssertTrue(MapValidation.check(data: good).ok)
        var bad = good
        bad[0] = UInt8(ascii: "X")
        refuses(bad, "isn't a Bikar map")
        refuses(good.prefix(good.count - 5), "cut short")
        refuses(good + Data([0]), "after the last entry")
        var small = MapLimits.standard
        small.packageBytes = 1000
        refuses(good, "packages can be at most", limits: small)
        small = .standard
        small.lumpBytes = 10
        refuses(good, "it can be at most", limits: small)

        let json = try Self.samplePackage().mapJSON
        refuses(MapPackage(mapJSON: json, lumps: ["city.json": Self.cityLump, "extra.txt": Data("hello".utf8)]).encoded(), "not named in world.lumps")
        refuses(MapPackage(mapJSON: json, lumps: [:]).encoded(), "has no city.json")
        func container(_ entries: [(String, UInt8, Data, Int)]) -> Data {
            var d = Data(MapPackage.magic)
            d.appendBE(UInt32(1))
            d.appendBE(UInt32(entries.count))
            for (name, enc, bytes, raw) in entries {
                d.appendBE(UInt16(name.utf8.count))
                d.append(Data(name.utf8))
                d.append(enc)
                d.appendBE(UInt32(bytes.count))
                d.appendBE(UInt32(raw))
                d.append(bytes)
            }
            return d
        }
        refuses(container([("city.json", 0, Self.cityLump, Self.cityLump.count), ("map.json", 0, json, json.count)]), "first entry must be map.json")
        refuses(container([("map.json", 0, json, json.count), ("map.json", 0, json, json.count)]), "appears twice")
        refuses(container([("map.json", 1, Data([1, 2, 3, 4]), json.count)]), "damaged")
        refuses(container([("map.json", 0, json, json.count + 1)]), "sizes differ")
        refuses(container([("map.json", 7, json, json.count)]), "unknown encoding")
        refuses(container([("../map.json", 0, json, json.count)]), "isn't allowed")
        // A deflate stream that unpacks to more than it says.
        let packed = try XCTUnwrap(MapPackage.deflate(json))
        refuses(container([("map.json", 1, packed, json.count - 10)]), "damaged")
        XCTAssertNotNil(try? MapPackage.decode(container([("map.json", 1, packed, json.count), ("city.json", 0, Self.cityLump, Self.cityLump.count)])))
    }

    func testMapTextRules() {
        // Every name and blurb in the built-in maps passes.
        for d in MapLibrary.all {
            XCTAssertNil(MapText.problem(d.name, .title), d.name)
            XCTAssertNil(MapText.problem(d.blurb, .blurb), d.blurb)
            for s in d.streets { XCTAssertNil(MapText.problem(s.name, .label), s.name) }
            for l in d.legs { if let n = l.name { XCTAssertNil(MapText.problem(n, .label), n) } }
        }
        XCTAssertNil(MapText.problem("York Road", .label), "a k is fine")
        XCTAssertNil(MapText.problem("Col du Géant", .title))
        XCTAssertNotNil(MapText.problem("Fuck Road", .label))
        XCTAssertNotNil(MapText.problem("KKK Lane", .label))
        XCTAssertNotNil(MapText.problem("Ride at bikar.app now", .blurb))
        XCTAssertNotNil(MapText.problem("Mail me@example", .blurb))
        XCTAssertNotNil(MapText.problem("Two  spaces", .title))
        XCTAssertNotNil(MapText.problem("x", .title))
        XCTAssertNil(MapText.problem("U.S. Embassy, e.g. the Strand", .blurb))
        XCTAssertTrue(MapText.isIdentifier("mars-warp2"))
        XCTAssertFalse(MapText.isIdentifier("Mars"))
        XCTAssertTrue(MapText.isDate("2026-11-08"))
        XCTAssertTrue(MapText.isDate("2026-11-08T19:00:00Z"))
        XCTAssertFalse(MapText.isDate("8 Nov 2026"))
    }

    // MARK: A small map to break

    static let cityLump = Data(#"{"lap":0,"route":[],"thames":[],"thamesCentre":[],"lakes":[],"buildings":[{"p":[[0,0],[10,0],[10,10]],"h":12,"s":1,"r":0,"n":"York House"}],"greens":[],"trees":[[5,5]],"bridges":[],"rails":[],"footprints":[]}"#.utf8)

    /// A 5 km ring road round the middle of a 2 km box: a climb and its descent, a sprint, and a fork through the
    /// middle that climbs and drops as much as the main road (nothing).
    static func sampleFile() throws -> MapFile {
        let n = 40
        let pts = (0..<n).map { i -> SIMD2<Double> in
            let a = Double(i) / Double(n) * 2 * .pi
            return SIMD2(1000 + 800 * cos(a), 1000 + 800 * sin(a))
        }
        var route = MapFile.Route(id: "ring", name: "Ring Road", blurb: "Round and round.", scenery: ["village"], suits: ["rolling"],
                                  points: pts, legs: [], streets: [MapFile.Street(start: 0, name: "Ring Road")], nodes: ["N", "S", "N"])
        route.forks = [MapFile.Fork(start: 0.7, end: 0.85, points: [SIMD2(1000, 1000)], legs: [], name: "The Cut", nodes: ["S", "N"])]
        let world = MapFile.World(box: MapFile.Box(origin: .zero, size: 2000),
                                  network: MapFile.Network(nodes: [MapFile.Node(id: "N", at: SIMD2(1800, 1000), height: 20), MapFile.Node(id: "S", at: SIMD2(200, 1000), height: 20)],
                                                           roads: [MapFile.Road(name: "Ring Road", kind: "tarmac", from: "N", to: "S", points: [SIMD3(1800, 1000, 20), SIMD3(200, 1000, 20)]),
                                                                   MapFile.Road(name: "Ring Road", kind: "tarmac", from: "S", to: "N", points: [SIMD3(200, 1000, 20), SIMD3(1800, 1000, 20)])]),
                                  lumps: [MapFile.Lump(name: "city.json", kind: "city", sha256: "", bytes: 0)])
        var file = MapFile(id: "ring", name: "Ring", blurb: "A test.", author: MapFile.Author(name: "Tester"), world: world, routes: [route])
        let d = RouteDesign(file: file, route: route)
        let lap = ((d.polyline().cum.last ?? 0) * 2000 / 10).rounded() * 10
        route.legs = [MapFile.Leg(length: 0.3 * lap, grade: 0), MapFile.Leg(length: 0.15 * lap, grade: 4, name: "Ring Hill"),
                      MapFile.Leg(length: 0.15 * lap, grade: -4), MapFile.Leg(length: 300, grade: 0, name: "Ring Sprint", kind: "sprint"),
                      MapFile.Leg(length: 0.4 * lap - 300, grade: 0)]
        let branch = d.branch(d.splits[0], main: d.polyline())
        let altLength = zip(branch, branch.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } * 2000
        route.forks[0].legs = [MapFile.Leg(length: altLength / 2, grade: 3, name: "Cut Hill"), MapFile.Leg(length: altLength / 2, grade: -3)]
        file.routes = [route]
        return file
    }

    static func samplePackage() throws -> MapPackage { try MapPackage(file: sampleFile(), lumps: ["city.json": cityLump]) }
}

private extension MapFile {
    /// The file as packaged: lumps' hashes and sizes filled in.
    func withLumpHashes(_ lumps: [String: Data]) -> MapFile {
        var f = self
        for i in f.world.lumps.indices {
            if let d = lumps[f.world.lumps[i].name] { f.world.lumps[i].sha256 = d.sha256().hex; f.world.lumps[i].bytes = d.count }
        }
        return f
    }
}
