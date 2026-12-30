import Foundation
import Testing
import simd
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A city's look is its map's data, not the engine's code: the generator raises the city from the map's building kit
/// (`city-kit.json`), puts up its signs from its sign kit (`signs.json`) and places its landmarks, fitted landmarks and
/// baked bridges from its landmark book (`landmarks.json`). These check London's and Richmond Park's books are whole,
/// and that the engine has no builders for what they hold.
@MainActor struct CityBooksTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// Every colour and number the city's generator asks its kit for (`look.c("…")`, `look.n("…")` in the engine) is in
    /// London's kit and Richmond Park's, and every part each kit names reads.
    @Test func theKitsHaveWhatTheGeneratorAsksFor() throws {
        let dir = Self.root.appendingPathComponent("Packages/BikarEngine/Sources/BikarEngine/Ride3D")
        var asked = Set<String>()
        let pattern = try NSRegularExpression(pattern: #"look\.(c|n)\("([a-z0-9.\-]+)""#)
        for file in try FileManager.default.contentsOfDirectory(atPath: dir.path) where file.hasSuffix(".swift") {
            let text = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            for m in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                asked.insert(String(text[Range(m.range(at: 2), in: text)!]))
            }
        }
        #expect(asked.count > 100, "the generator's names: \(asked.count)")
        for data in ["london", "richmond"] {
            let look = try #require(MapKits.city(data), "Maps/\(data)/city-kit.json")
            let missing = asked.filter { look.kit.colours[$0] == nil && look.kit.numbers[$0] == nil }.sorted()
            #expect(missing.isEmpty, "\(data)'s kit hasn't \(missing)")
            // The island's trees and reeds are the base's kinds, by their files' names; every other part is a model.
            let trees: Set<String> = ["island.reeds", "island.shrub", "island.willow", "island.birch", "island.tree"]
            for (name, file) in look.parts {
                if trees.contains(name) { #expect(PropKit.Kind.named(file) != nil, "\(data)'s \(name) isn't one of the base's kinds") }
                else { #expect(look.part(name) != nil, "\(data)'s part \(name) doesn't read") }
            }
            for kind in look.kit.traffic.keys { #expect(look.vehicle(kind) != nil, "\(data)'s \(kind) doesn't read") }
            #expect(!look.palette("fascia.other").isEmpty)
        }
        let signs = try #require(MapKits.signs("london"))
        #expect(Set(signs.styles.keys) == ["tube", "rail"])
    }

    /// London's signs and shop fronts are Bikar's own (AGENTS.md, "Rules for content"). The plates are drawn by
    /// `Maps/london/tools/make_signs.py`, never a transport operator's roundel or arrow, and every chain and brand over a
    /// shop front has an invented name (`Content/tools/london/shop_names.py`), the kits' `fascia.chains` colouring the
    /// invented chains. So: no plate has the roundel's or the arrow's colours in it, the kits colour 36 chains and each
    /// of them trades on London's streets, and none of the labels the tool renames is left in the city's data.
    @Test func theSignsAndShopFrontsAreBikarsOwn() throws {
        let kit = try #require(MapKits.signs("london"))
        // The roundel's red and blue and the arrow's red (219,18,36; 0,26,120; 214,13,33).
        let marks: [SIMD3<Int>] = [SIMD3(0xdc, 0x24, 0x1f), SIMD3(0x00, 0x19, 0xa8), SIMD3(0xd6, 0x00, 0x1c)]
        for (style, s) in kit.styles {
            let url = try #require(Bundle.main.url(forResource: s.plate, withExtension: nil, subdirectory: "Maps/london/textures"), "\(s.plate)")
            let image = try #require(UIImage(contentsOfFile: url.path)?.cgImage)
            let w = image.width, h = image.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            let drawn = px.withUnsafeMutableBytes { buf -> Bool in
                guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            #expect(drawn)
            var opaque = 0, hits = 0
            for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 {
                opaque += 1
                let c = SIMD3(Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
                if marks.contains(where: { abs($0.x - c.x) + abs($0.y - c.y) + abs($0.z - c.z) < 90 }) { hits += 1 }
            }
            #expect(opaque > s.size.x * s.size.y / 2, "\(style)'s plate is there")
            #expect(hits == 0, "\(style)'s plate has \(hits) pixels in an operator's red or blue")
        }

        let root = Self.root
        let detail = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Content/Cities/London/london-detail.json"))) as? [String: Any])
        let names = try #require(detail["names"] as? [String])
        let shops = try #require(detail["shops"] as? [[Double]])
        let fronts = Set(shops.compactMap { s -> String? in
            guard s.count > 5, Int(s[5]) >= 0, Int(s[5]) < names.count else { return nil }
            return names[Int(s[5])]
        })
        #expect(fronts.count > 300, "London's shop fronts: \(fronts.count) names")
        let lower = fronts.map { $0.lowercased() }
        for data in ["london", "richmond"] {
            let chains = try #require(MapKits.city(data)).palette("fascia.chains")
            #expect(chains.count == 36, "\(data)'s kit colours as many chains as before")
            for e in chains {
                #expect(lower.contains { $0.hasPrefix(e[0]) || $0.contains(" " + e[0]) }, "\(data)'s chain \(e[0]) trades nowhere in London")
            }
        }
        let tool = try String(contentsOf: root.appendingPathComponent("Content/tools/london/shop_names.py"), encoding: .utf8)
        let rule = try NSRegularExpression(pattern: #"^    ['"](.+?)['"]: ['"]"#, options: .anchorsMatchLines)
        let renamed = Set(rule.matches(in: tool, range: NSRange(tool.startIndex..., in: tool)).map { String(tool[Range($0.range(at: 1), in: tool)!]) })
        #expect(renamed.count > 200, "the tool's chains and brands: \(renamed.count)")
        let left = fronts.intersection(renamed)
        #expect(left.isEmpty, "the city's data still names \(left.sorted())")
    }

    /// Every model a book names reads: its landmarks', the fitted ones per route, the table's, the placed bridges and
    /// their far versions; the signs a landmark carries are in the sign kit; a board's pictures are there.
    @Test func theBooksModelsRead() throws {
        for data in ["london", "richmond"] {
            let (library, book) = try #require(LandmarkModels.book(data), "Maps/\(data)/landmarks.json")
            var names: [String] = []
            for lm in book.landmarks.values {
                names += [lm.model, lm.table].compactMap { $0 } + lm.fitted.values.flatMap { $0 }
                for s in lm.signs { #expect(MapKits.signs(data)?.styles[s.style] != nil, "\(data): sign style \(s.style)") }
                if let board = lm.board {
                    for t in board.textures {
                        #expect(Bundle.main.url(forResource: t, withExtension: nil, subdirectory: "Maps/\(data)/textures") != nil, "\(t)")
                    }
                }
            }
            for p in book.placed { names += [p.model] + (p.far.map { [$0] } ?? []) }
            #expect(!names.isEmpty)
            for n in Set(names) { #expect(ModelLibrary.model(LandmarkModels.ref(n, library: library)) != nil, "\(data): \(n) doesn't read") }
        }
        let london = try #require(LandmarkModels.book("london")).book
        #expect(london.placed.count >= 10, "London's bridges: \(london.placed.count)")
        // London's landmarks stand on their plain models (the book's footings fit them to each route's ground); Richmond's
        // gates are still fitted, so a fitted landmark is still read.
        let richmond = try #require(LandmarkModels.book("richmond")).book
        #expect(richmond.landmarks.values.contains { !$0.fitted.isEmpty })
    }

    /// The bridge bake's builders name no bridge: which look each has is London's data (Maps/london/tools/bridges.json).
    @Test func theBridgeToolNamesNoBridge() throws {
        let tool = try String(contentsOf: Self.root.appendingPathComponent("BikarTests/BridgeTool.swift"), encoding: .utf8)
        let looks = try BridgeLooks.of("london", resources: Self.root.appendingPathComponent("Content"))
        let names = looks.named.map { $0.name } + looks.ridden.map { $0.name } + looks.cableStayed + looks.lowSuspension
        #expect(names.count >= 7)
        for n in names { #expect(!tool.contains(n), "BridgeTool.swift names \(n)") }
        for word in ["Thames", "London", "Serpentine"] { #expect(!tool.contains(word), "BridgeTool.swift names \(word)") }
    }

    /// The engine has no landmark builders: the fitted landmarks, the board, the cottage, the signs and the
    /// bridges are files and data.
    @Test func theCodeIsGone() throws {
        let dir = Self.root.appendingPathComponent("Packages/BikarEngine/Sources/BikarEngine/Ride3D")
        for file in ["LondonPalace.swift", "LondonLandmarks.swift", "LondonParks.swift", "LondonSigns.swift", "LondonIslands.swift",
                     "PiccadillyScreens.swift", "SerpentineBridge.swift"] {
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(file).path), "\(file) is back")
        }
    }
}
