import CoreGraphics
import Foundation
import ImageIO
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// The kit's jerseys are data (`Bikar/Resources/Kit/jerseys/jerseys.json` and its pictures; AGENTS.md, "Jerseys"):
/// the catalogue's rules, what unlocks each design, saved kits that still wear what they wore, and the design's id on a
/// rider's card, which a 0.9.0 app draws as a plain jersey in the rider's colours.
final class JerseyTests: XCTestCase {
    /// The repository's kit folder.
    static let folder: URL = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("Bikar/Resources/Kit/jerseys")
    }()

    /// A PNG's width, height and colour type, from its header.
    static func pngHeader(_ url: URL) -> (w: Int, h: Int, type: Int)? {
        guard let d = try? Data(contentsOf: url), d.count > 26, d.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
              d[12..<16] == Data("IHDR".utf8) else { return nil }
        let w = d[16..<20].reduce(0) { $0 << 8 | Int($1) }, h = d[20..<24].reduce(0) { $0 << 8 | Int($1) }
        return (w, h, Int(d[25]))
    }

    // MARK: The catalogue

    func testTheKitsCatalogueIsAllThereAndEveryPictureIs512() throws {
        let c = JerseyCatalogue.shared
        XCTAssertFalse(c.isEmpty, "the repository's jerseys.json reads")
        XCTAssertEqual(c.folder?.standardizedFileURL.path, Self.folder.standardizedFileURL.path)
        // The designs 0.9.0 knows are entries, at the levels it gives them.
        for (id, level) in [("solid", 1), ("stripes", 2), ("chevrons", 4), ("checker", 6), ("flames", 8), ("lightning", 11)] {
            XCTAssertEqual(c.design(JerseyPattern(rawValue: id)!)?.unlock, .level(level), id)
        }
        // Twenty or more others: by level every two or three up to 50, and the four feats.
        let classic = Set(JerseyPattern.known090)
        let new = c.designs.filter { !classic.contains($0.id) }
        XCTAssertGreaterThanOrEqual(new.count, 20)
        let levels = c.choosable.compactMap(\.unlock.level)
        XCTAssertEqual(levels, levels.sorted(), "listed in the order they unlock")
        XCTAssertEqual(levels.max(), 50)
        for (a, b) in zip(levels, levels.dropFirst()) { XCTAssertLessThanOrEqual(b - a, 3, "a new jersey every two or three levels: \(a) to \(b)") }
        XCTAssertGreaterThanOrEqual(levels.filter { $0 > 11 }.count, 15)
        for f in JerseyFeat.allCases { XCTAssertEqual(c.designs.filter { $0.unlock == .feat(f) }.count, 1, f.rawValue) }
        // The jerseys won on the road. The world champion's is Bikar's neon jersey: the rainbow is no level's, nor
        // anyone's (its bands are the UCI's).
        XCTAssertEqual(c.worn(.worlds), .neon)
        XCTAssertNil(c.design(.rainbow))
        XCTAssertEqual(c.worn(.kom), .polka)
        XCTAssertEqual(c.worn(.sprint), .green)
        XCTAssertNil(JerseyPattern.neon.unlockLevel)
        XCTAssertFalse(c.choosable.contains { $0.id == .neon })
        // Every picture: beside the file, a PNG, 512 px square; the tint RGB, the art RGBA.
        for d in c.designs {
            if let art = d.art {
                let h = try XCTUnwrap(Self.pngHeader(Self.folder.appendingPathComponent(art)), art)
                XCTAssertEqual([h.w, h.h, h.type], [512, 512, 6], art)
            }
            if let tint = d.tint {
                let h = try XCTUnwrap(Self.pngHeader(Self.folder.appendingPathComponent(tint)), tint)
                XCTAssertEqual([h.w, h.h], [512, 512], tint)
            }
            XCTAssertLessThanOrEqual(d.name.count, JerseyCatalogue.nameLimit)
        }
        // Nothing in the folder that the catalogue doesn't use.
        let used = Set(c.designs.flatMap { [$0.art, $0.tint].compactMap { $0 } } + ["jerseys.json"])
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: Self.folder.path)).filter { !$0.hasPrefix(".") }
        XCTAssertEqual(files, used)
    }

    func testTheSchemaRefusesWhatIsntACatalogue() {
        func body(_ jerseys: String, format: String = "bikar-jerseys", version: Int = 1, extra: String = "") -> Data {
            Data(#"{"format":"\#(format)","version":\#(version)\#(extra),"jerseys":[\#(jerseys)]}"#.utf8)
        }
        let base = #"{"id":"solid","name":"Solid","unlock":{"level":1}},{"id":"neon","name":"Neon","art":"neon.png","unlock":{"worn":"worlds"}},{"id":"polka","name":"Polka","unlock":{"worn":"kom"}},{"id":"green","name":"Green","unlock":{"worn":"sprint"}}"#
        XCTAssertNoThrow(try JerseyCatalogue.read(body(base)))
        func refuses(_ data: Data, _ phrase: String, files: Set<String>? = nil, line: UInt = #line) {
            do {
                _ = try JerseyCatalogue.read(data, files: files)
                XCTFail("should refuse: \(phrase)", line: line)
            } catch {
                XCTAssertTrue("\(error)".contains(phrase), "\(error)", line: line)
            }
        }
        refuses(Data("not json".utf8), "isn't valid JSON")
        refuses(body(base, format: "bikar-skins"), "format")
        refuses(body(base, version: 2), "version")
        refuses(body(base, extra: #","more":1"#), "isn't a field of jerseys.json")
        refuses(body(base + #",{"id":"solid","name":"Again","unlock":{"level":2}}"#), "used twice")
        refuses(body(base + #",{"id":"Bad Id","name":"Bad","unlock":{"level":2}}"#), "needs an id")
        refuses(body(base + #",{"id":"x","name":"","unlock":{"level":2}}"#), "name")
        refuses(body(base + #",{"id":"x","name":"A name far longer than any jersey's","unlock":{"level":2}}"#), "name")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{"level":0}}"#), "level should be")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{"level":2.5}}"#), "level should be")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{"feat":"marathon"}}"#), "isn't one of")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{"worn":"yellow"}}"#), "isn't one of")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{"level":2,"feat":"everest"}}"#), "unlock should be one of")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{}}"#), "unlock should be one of")
        refuses(body(base + #",{"id":"x","name":"X","art":"x.jpg","unlock":{"level":2}}"#), "PNG")
        refuses(body(base + #",{"id":"x","name":"X","colour":"red","unlock":{"level":2}}"#), "isn't a field of a jersey")
        refuses(body(base + #",{"id":"x","name":"X","unlock":{"worn":"worlds"}}"#), "exactly one design worn as \"worlds\"")
        refuses(body(#"{"id":"solid","name":"Solid","unlock":{"level":2}}"#), "needs \"solid\"")
        refuses(body(#"{"id":"solid","name":"Solid","unlock":{"level":1}}"#), "worn as")
        refuses(body(base), "isn't beside jerseys.json", files: [])
        XCTAssertNoThrow(try JerseyCatalogue.read(body(base), files: ["neon.png"]))
    }

    // MARK: Unlocks

    func testDesignsUnlockByLevelAndByFeat() throws {
        let c = JerseyCatalogue.shared
        func ids(_ f: JerseyFacts) -> Set<String> { Set(c.unlocked(f).map(\.id.rawValue)) }
        XCTAssertEqual(ids(JerseyFacts(level: 1)), ["solid", "sash"], "the plain one, and what a new rider starts in")
        let twelve = ids(JerseyFacts(level: 12))
        XCTAssertTrue(twelve.isSuperset(of: ["solid", "stripes", "chevrons", "checker", "flames", "lightning"]))
        XCTAssertFalse(twelve.contains("cadence-cola"), "level 13")
        XCTAssertEqual(c.newlyUnlocked(from: JerseyFacts(level: 12), to: JerseyFacts(level: 13)).map(\.id.rawValue), ["cadence-cola"])
        XCTAssertEqual(c.unlocked(JerseyFacts(level: 50)).filter { $0.unlock.level != nil }.count, c.choosable.filter { $0.unlock.level != nil }.count,
                       "every level design by 50")
        // The feats, whatever the level.
        XCTAssertEqual(c.newlyUnlocked(from: JerseyFacts(rides: 99), to: JerseyFacts(rides: 100)).map(\.unlock), [.feat(.rides100)])
        XCTAssertEqual(c.newlyUnlocked(from: JerseyFacts(climbed: 8_847), to: JerseyFacts(climbed: 8_848)).map(\.unlock), [.feat(.everest)])
        XCTAssertEqual(c.newlyUnlocked(from: JerseyFacts(), to: JerseyFacts(raceWins: 1)).map(\.unlock), [.feat(.firstWin)])
        XCTAssertEqual(c.newlyUnlocked(from: JerseyFacts(), to: JerseyFacts(seriesWins: 1)).map(\.unlock), [.feat(.seriesWin)])
        XCTAssertTrue(c.newlyUnlocked(from: JerseyFacts(level: 99, rides: 999), to: JerseyFacts(level: 99, rides: 1000)).isEmpty)
        // The jerseys won on the road are never unlocked, at any level or feat.
        let all = JerseyFacts(level: 99, rides: 1000, climbed: 1e6, raceWins: 9, seriesWins: 9)
        for w in c.worn { XCTAssertFalse(c.isUnlocked(w, all), w.name) }
        XCTAssertFalse(c.mayWear(.neon, all))
        XCTAssertFalse(c.mayWear(.rainbow, all))
        XCTAssertTrue(c.mayWear(.flames, JerseyFacts(level: 8)))
        XCTAssertFalse(c.mayWear(.flames, JerseyFacts(level: 7)))
        XCTAssertEqual(JerseyFeat.everest.title, "Everest")
        XCTAssertEqual(c.design(JerseyPattern(rawValue: "centurion")!)?.unlock.label, "100 rides")
        XCTAssertEqual(c.design(JerseyPattern(rawValue: "cadence-cola")!)?.unlock.label, "Level 13")
    }

    // MARK: Saved kits

    func testSavedKitsStillWearWhatTheyWore() throws {
        func kit(_ pattern: String?) throws -> Kit {
            let p = pattern.map { #","pattern":"\#($0)""# } ?? ""
            return try JSONDecoder().decode(Kit.self, from: Data(#"{"colorHex":14688314\#(p)}"#.utf8))
        }
        // A rider wearing flames still wears flames, in their colours; so with every pattern they could choose.
        for p in JerseyPattern.classic { XCTAssertEqual(try kit(p.rawValue).pattern, p) }
        XCTAssertEqual(try kit("flames").colorHex, 14688314)
        // The rainbow was level 15's in 0.9.0, and is no one's now (the world champion wears neon): kits wearing it go
        // plain. So do the jerseys that are won.
        for p in ["rainbow", "neon", "polka", "green"] { XCTAssertEqual(try kit(p).pattern, .solid, p) }
        // A design from a newer version (saved on another device) is kept, and drawn plain here.
        XCTAssertEqual(try kit("tour-de-future").pattern.rawValue, "tour-de-future")
        XCTAssertEqual(JerseyCatalogue.shared.drawn(try kit("tour-de-future").pattern), .solid)
        // Nothing, or nonsense: the plain jersey, and the rest of the kit still loads.
        XCTAssertEqual(try kit(nil).pattern, .solid)
        XCTAssertEqual(try kit("Not A Pattern!").pattern, .solid)
        XCTAssertEqual(try kit("Not A Pattern!").colorHex, 14688314)
        // And back out as it came in.
        var k = Kit()
        k.pattern = JerseyPattern(rawValue: "cadence-cola")!
        XCTAssertEqual(try JSONDecoder().decode(Kit.self, from: JSONEncoder().encode(k)), k)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(k), as: UTF8.self).contains(#""pattern":"cadence-cola""#))
    }

    // MARK: Maps' skins

    func testASkinNamesAnyDesignAndBringsItsTint() throws {
        let (skin, issues) = MapSkin.read(Data(##"{"name":"Cola Team","pattern":"cadence-cola","color":"#0b1f4a","accent":"#ffd23f","jerseyTexture":"team.png","jerseyTint":"team-tint.png"}"##.utf8),
                                         id: "cola", textures: ["team.png", "team-tint.png"])
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        XCTAssertEqual(skin?.pattern.rawValue, "cadence-cola")
        XCTAssertEqual(skin?.jerseyTint, "team-tint.png")
        let rider = MapCastRider(id: "ace", name: "Ace", emoji: "🔥", skin: "cola", specialty: .climber, personality: .deadpan)
        XCTAssertEqual(rider.bot(skin: skin).jerseyTint, "team-tint.png")
        let (missing, problems) = MapSkin.read(Data(##"{"name":"Cola Team","color":"#0b1f4a","jerseyTint":"gone.png"}"##.utf8), id: "cola", textures: [])
        XCTAssertNil(missing)
        XCTAssertTrue(problems.contains { $0.message.contains("isn't in textures/") })
        let (tartan, why) = MapSkin.read(Data(##"{"name":"Tartan","color":"#0b1f4a","pattern":"tartan"}"##.utf8), id: "t", textures: [])
        XCTAssertNil(tartan)
        XCTAssertTrue(why.contains { $0.message.contains("isn't one of") && $0.message.contains("cadence-cola") })
        // A skin made for 0.9.0 that wears the rainbow still loads, in the plain jersey, with a warning.
        let (old, warned) = MapSkin.read(Data(##"{"name":"Old Champs","color":"#0b1f4a","pattern":"rainbow"}"##.utf8), id: "o", textures: [])
        XCTAssertEqual(old?.pattern, .solid)
        XCTAssertTrue(warned.contains { !$0.isError && $0.message.contains("no longer one of Bikar's jerseys") })
    }

    // MARK: The world champion's jersey is Bikar's own

    /// The UCI's world champion bands (blue, red, black, yellow and green, in that order, on white) are the UCI's trade
    /// mark: the champion's jersey must not be them. The colours a picture shows down each column, top to bottom (runs
    /// of at least 3 px of one of the UCI's colours, by nearest colour), must never be those five in that order.
    enum UCI: String { case blue, red, black, yellow, green, white }
    static let uciColours: [(UCI, SIMD3<Double>)] = [(.blue, [0, 94, 184]), (.red, [225, 6, 0]), (.black, [0, 0, 0]),
                                                      (.yellow, [255, 215, 0]), (.green, [0, 150, 64]), (.white, [255, 255, 255])]

    static func uci(_ c: SIMD3<Double>) -> UCI? {
        let (name, ref) = uciColours.min { simd_distance($0.1, c) < simd_distance($1.1, c) }!
        return simd_distance(ref, c) < 100 ? name : nil
    }

    /// Whether the five bands, in their order, run down any column of an RGBA picture.
    static func hasUCIBands(_ px: [UInt8], side: Int, rows: Int) -> Bool {
        let order: [UCI] = [.blue, .red, .black, .yellow, .green]
        for x in stride(from: 0, to: side, by: 4) {
            var runs: [UCI] = [], current: UCI?, length = 0
            for y in 0..<rows {
                let i = (y * side + x) * 4
                let c = uci(SIMD3(Double(px[i]), Double(px[i + 1]), Double(px[i + 2])))
                if c == current { length += 1; continue }
                if let current, length >= 3, runs.last != current { runs.append(current) }
                current = c
                length = 1
            }
            if let current, length >= 3, runs.last != current { runs.append(current) }
            if runs.count >= order.count, (0...(runs.count - order.count)).contains(where: { Array(runs[$0..<($0 + order.count)]) == order }) { return true }
        }
        return false
    }

    static func rgba(_ url: URL) throws -> (px: [UInt8], side: Int) {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        let side = image.width
        var px = [UInt8](repeating: 0, count: side * side * 4)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return (px, side)
    }

    func testTheChampionsJerseyIsBikarsNeonNotTheUCIBands() throws {
        let c = JerseyCatalogue.shared
        let neon = try XCTUnwrap(c.design(.neon))
        XCTAssertEqual(neon.name, "Neon")
        XCTAssertEqual(neon.unlock, .worn(.worlds))
        XCTAssertNil(c.design(.rainbow))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent("rainbow.png").path))
        // Its art covers the jersey (it's the same on everyone), on a dark ground, not white.
        XCTAssertNil(neon.tint)
        let art = try Self.rgba(Self.folder.appendingPathComponent(try XCTUnwrap(neon.art)))
        var white = 0, total = 0, blueRedGreen = 0
        for y in 0..<353 {
            for x in 0..<art.side {
                let i = (y * art.side + x) * 4
                XCTAssertEqual(art.px[i + 3], 255)
                total += 1
                switch Self.uci(SIMD3(Double(art.px[i]), Double(art.px[i + 1]), Double(art.px[i + 2]))) {
                case .white?: white += 1
                case .blue?, .red?, .green?: blueRedGreen += 1
                default: break
                }
            }
        }
        XCTAssertLessThan(Double(white) / Double(total), 0.01, "not a white jersey")
        XCTAssertLessThan(Double(blueRedGreen) / Double(total), 0.01, "none of the UCI's blue, red or green")
        XCTAssertFalse(Self.hasUCIBands(art.px, side: art.side, rows: 353), "not the five bands in their order")
        // The check catches the bands: a white picture with them across it, as 0.9.0's rainbow was drawn.
        var bands = [UInt8](repeating: 255, count: 64 * 64 * 4)
        for (k, (_, ref)) in Self.uciColours.prefix(5).enumerated() {
            for y in (20 + k * 6)..<(26 + k * 6) {
                for x in 0..<64 { for ch in 0..<3 { bands[(y * 64 + x) * 4 + ch] = UInt8(ref[ch]) } }
            }
        }
        XCTAssertTrue(Self.hasUCIBands(bands, side: 64, rows: 64))
    }

    // MARK: The card

    /// A card as 0.9.0 reads it: the fields it knew (it ignores any others), and its patterns.
    struct Card090: Decodable {
        var name: String; var flag: String; var role: String; var jersey: UInt32; var accent: UInt32; var helmet: UInt32
        var pattern: String; var category: String; var massKg: Int; var app: String; var network: String; var pow: UInt64
        var nameSince: Double; var shorts: UInt32?; var bot: Bool?
    }
    enum Pattern090: String { case solid, stripes, chevrons, checker, flames, lightning, rainbow, polka, green }

    /// The bots' kits (bots.json): everyone in it is a bot of ours in a design riders can wear, and what goes over the network
    /// is still what every version draws.
    func testTheBotsKitsAreOnesTheCatalogueHas() throws {
        struct File: Decodable { struct Bot: Decodable { let design: String }; let bots: [String: Bot] }
        let data = try Data(contentsOf: Self.folder.deletingLastPathComponent().appendingPathComponent("bots.json"))
        let kits = try BotKits.read(data)
        XCTAssertEqual(kits.bots.count, try JSONDecoder().decode(File.self, from: data).bots.count, "no design the catalogue hasn't got")
        XCTAssertEqual(BotKits.shared.bots, kits.bots)
        for (id, wear) in kits.bots {
            XCTAssertNotNil(BotCast.find(id), id)
            XCTAssertNotNil(wear.trim, id)
            XCTAssertNotNil(wear.bike, id)
        }
        for p in BotProfile.roster { XCTAssertNotNil(kits.wear(p.id), p.id) }
        XCTAssertNil(kits.wear(nil))
        XCTAssertNil(kits.wear("nobody"))
        XCTAssertTrue(BotCast.all.allSatisfy { JerseyPattern.classic.contains($0.pattern) }, "a bot's card names what every version draws")
        XCTAssertThrowsError(try BotKits.read(Data(#"{"format":"x","version":1,"bots":{}}"#.utf8)))
    }

    func testTheCardCarriesTheDesignAndA090AppDrawsItPlain() throws {
        let card = PeerCard(name: "Sam", flag: "GB", role: .rider, jersey: 0xE0203A, accent: 0x0B1F4A, helmet: 0xFFFFFF,
                            pattern: "cadence-cola", category: "B", massKg: 88, app: BikarNetwork.appVersion, network: BikarNetwork.test,
                            pow: 7, nameSince: 0, shorts: 0x16161C, worlds: ["2026-11-B", "2026-10-C"])
        let json = PeerNode.nodeCard(card).profile
        let back = try XCTUnwrap(JSONWire.decode(PeerCard.self, json))
        XCTAssertEqual(back, card, "the design's id and the titles round-trip")
        XCTAssertEqual(back.pattern, "cadence-cola")
        XCTAssertEqual(back.worlds, ["2026-11-B", "2026-10-C"])
        XCTAssertTrue(back.isPlausible)
        // 0.9.0 reads the same card (it ignores `worlds`), doesn't know the design, and draws a plain jersey in the
        // rider's own colour.
        let old = try JSONDecoder().decode(Card090.self, from: json)
        XCTAssertEqual(old.pattern, "cadence-cola")
        XCTAssertEqual(Pattern090(rawValue: old.pattern) ?? .solid, .solid)
        XCTAssertEqual(old.jersey, 0xE0203A)
        // A pattern every version knows is drawn as it is, everywhere.
        XCTAssertEqual(Pattern090(rawValue: "flames"), .flames)
        // This version draws a design it has; a jersey that's won (which a card can't give) and one it doesn't have, plain.
        let c = JerseyCatalogue.shared
        XCTAssertEqual(c.drawn(JerseyPattern(rawValue: "cadence-cola")!).rawValue, "cadence-cola")
        XCTAssertEqual(c.drawn(.rainbow), .solid, "a 0.9.0 rider's level-15 rainbow is plain on newer phones")
        XCTAssertEqual(c.drawn(.neon), .solid, "a card can't claim the champion's jersey by its pattern")
        XCTAssertEqual(c.drawn(.polka), .solid)
        XCTAssertEqual(c.drawn(JerseyPattern(rawValue: "from-the-future")!), .solid)
        XCTAssertNil(JerseyPattern(rawValue: String(repeating: "a", count: 41)))
        // Room on the card: the longest of everything still fits the greeting's 1,024 bytes.
        var big = card
        big.name = String(repeating: "W", count: 64)
        big.flag = String(repeating: "F", count: 16)
        big.pattern = String(repeating: "p", count: 40)
        big.socks = .max; big.shoes = .max; big.bike = .max; big.skin = .max
        big.categoryPoints = 9
        big.ageBand = "30-39"
        big.hosts = true
        big.worlds = (0..<WorldTitle.maxClaims).map { "2099-12-\(["A", "B", "C", "D"][$0 % 4])" }
        let size = PeerNode.nodeCard(big).profile.count
        XCTAssertLessThan(size, 1024 - 200, "\(size) bytes")
        XCTAssertTrue(big.isPlausible)
        big.worlds = (0..<(WorldTitle.maxClaims + 1)).map { _ in "2099-12-A" }
        XCTAssertFalse(big.isPlausible, "a card claims eight titles at most")
        big.worlds = [String(repeating: "9", count: 17)]
        XCTAssertFalse(big.isPlausible)
        // Bots wear only what every version draws.
        XCTAssertEqual(JerseyPattern.classic.count, 6)
        for p in JerseyPattern.classic { XCTAssertNotNil(Pattern090(rawValue: p.rawValue)) }
    }
}
