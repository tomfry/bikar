import Foundation
import SceneKit
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The jerseys in the app: the catalogue in its bundle, drawn from data in the rider's colours; the neon cuffs on
/// the rider's model; world titles and feats in your progress, kept and merged across your devices.
@MainActor struct JerseyAppTests {
    @Test func theBundleCarriesTheCatalogueAndEveryDesignDraws() throws {
        let c = JerseyCatalogue.shared
        #expect(!c.isEmpty)
        #expect(c.folder?.path.hasPrefix(Bundle.main.bundlePath) == true, "the app's own copy: \(c.folder?.path ?? "none")")
        for d in c.designs {
            let image = JerseyArt.image(d.id, jersey: UIColor(hex: 0xE0203A), trim: UIColor(hex: 0x0B1F4A))
            if d.isPlain {
                #expect(image == nil, "the plain jersey is its colour")
            } else {
                let img = try #require(image, "\(d.id.rawValue) draws")
                #expect(img.size == CGSize(width: 512, height: 512), "\(d.id.rawValue)")
            }
        }
        #expect(JerseyArt.image(JerseyPattern(rawValue: "not-a-design")!, jersey: .red, trim: .blue) == nil)
    }

    /// The tint's channels are the jersey colour, the trim colour and white (the rest black); the art goes over them.
    @Test func theTintAndTheArtMixAsTheFormatSays() throws {
        // Four pixels of tint (jersey, trim, white, half jersey) and art with one opaque pixel and one clear.
        func bitmap(_ px: [[UInt8]]) -> JerseyArt.Bitmap {
            var b = [UInt8](repeating: 0, count: 16 * 16 * 4)
            for (i, p) in px.enumerated() { for k in 0..<4 { b[i * 4 + k] = p[k] } }
            return JerseyArt.Bitmap(side: 16, bytes: b)
        }
        let tint = bitmap([[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [128, 0, 0, 255], [0, 0, 0, 255]])
        let art = bitmap([[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [10, 200, 30, 255]])
        let image = try #require(JerseyArt.compose(tint: tint, art: art, jersey: UIColor(hex: 0xC81E32), trim: UIColor(hex: 0x1450A0)))
        let cg = try #require(image.cgImage)
        let px = try #require(JerseyArt.bitmap(cg))
        func at(_ i: Int) -> [Int] { (0..<3).map { Int(px.bytes[i * 4 + $0]) } }
        #expect(at(0) == [0xC8, 0x1E, 0x32], "red: the jersey colour")
        #expect(at(1) == [0x14, 0x50, 0xA0], "green: the trim colour")
        #expect(at(2) == [255, 255, 255], "blue: white")
        #expect(abs(at(3)[0] - 0x64) <= 1 && at(3)[1] <= 0x10, "half the jersey ink: a darker shade")
        #expect(at(4) == [10, 200, 30], "opaque art shows as drawn")
        #expect(at(5) == [0, 0, 0], "no ink: black")
        // No tint: all jersey colour under the art.
        let bare = try #require(JerseyArt.compose(tint: nil, art: art, jersey: UIColor(hex: 0xC81E32), trim: .blue))
        let bareCG = try #require(bare.cgImage)
        let bp = try #require(JerseyArt.bitmap(bareCG))
        #expect(Array(bp.bytes[0..<3]) == [0xC8, 0x1E, 0x32])
    }

    /// The cloth's picture lies on every rider's jersey by coordinates of its own, body above and sleeves below, and the skin's
    /// tints come through as colours; a rider who changes kit on a ride keeps the shader the ride gave their jersey.
    @Test func theClothAndTheTintsComeWithTheModel() throws {
        func floats(_ s: SCNGeometrySource) -> [SIMD4<Float>] {
            (0..<s.vectorCount).map { i in
                s.data.withUnsafeBytes { raw in
                    var v = SIMD4<Float>()
                    for c in 0..<min(s.componentsPerVector, 4) {
                        v[c] = raw.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + c * 4, as: Float.self)
                    }
                    return v
                }
            }
        }
        let levels = try #require(RiderModel.levels)
        for (k, level) in levels.enumerated() {
            let g = try #require(level.statics)
            let maps = g.sources(for: .texcoord)
            // (The materials' rows, the cloth, and three for where each corner goes in a sprint: `RiderModel.Mesh.Vertex.sprint`.)
            try #require(maps.count == 5, "level \(k)")
            #expect(floats(maps[2]).contains { $0.y > 0.5 }, "level \(k): the body's places on the drops")
            let down = floats(maps[1]).map(\.y)
            #expect(down.contains { $0 > 0.1 && $0 < 0.70 }, "level \(k): the body's rows")
            if k < 2 { #expect(down.contains { $0 > 0.72 }, "level \(k): the sleeves' rows") }
            let tints = floats(try #require(g.sources(for: .color).first))
            #expect(tints.contains { $0.x > $0.z * 1.1 }, "level \(k): warm skin")
            #expect(tints.allSatisfy { $0.x > 0.2 && $0.x < 1.3 }, "level \(k)")
        }
        let shown = RiderModel.showsCloth
        defer { RiderModel.showsCloth = shown }
        RiderModel.showsCloth = true
        let m = SCNMaterial()
        RiderModel.clothe(m, plain: false)
        #expect(m.name == RiderModel.clothName && m.multiply.mappingChannel == 1)
        m.shaderModifiers = [.fragment: "// the ride's\n"]
        RiderModel.clothe(m, plain: false)
        #expect(m.shaderModifiers?[.fragment] == "// the ride's\n")
    }

    /// The cuffs: the narrow trim bands round a sleeve or the collar, each with a u across it; not the waist's.
    @Test func cuffBandsAreTheSleevesAndCollarNotTheWaist() {
        func ring(_ centre: SIMD3<Float>, radius: Float, width: Float, axis: Int) -> [[SIMD3<Float>]] {
            var tris: [[SIMD3<Float>]] = []
            let n = 16
            func p(_ k: Int, _ side: Float) -> SIMD3<Float> {
                let a = Float(k % n) / Float(n) * 2 * .pi
                var v = SIMD3<Float>(radius * cos(a), radius * sin(a), side * width / 2)
                if axis == 0 { v = SIMD3(v.z, v.x, v.y) }
                return centre + v
            }
            for k in 0..<n {
                tris.append([p(k, -1), p(k + 1, -1), p(k + 1, 1)])
                tris.append([p(k, -1), p(k + 1, 1), p(k, 1)])
            }
            return tris
        }
        let sleeve = ring(SIMD3(0.3, 1.2, 0), radius: 0.045, width: 0.02, axis: 0)
        let collar = ring(SIMD3(0, 1.5, -0.3), radius: 0.065, width: 0.03, axis: 2)
        let waist = ring(SIMD3(0, 1.0, 0.2), radius: 0.15, width: 0.016, axis: 2)
        let bands = RiderModel.cuffBands(sleeve + collar + waist)
        let cuffs = bands.prefix(sleeve.count + collar.count).filter { $0.cuff }.count
        let waistCuffs = bands.suffix(waist.count).filter { $0.cuff }.count
        #expect(cuffs == sleeve.count + collar.count, "the sleeve's and the collar's bands are cuffs")
        #expect(waistCuffs == 0, "the waist's isn't")
        let us = bands.prefix(sleeve.count).flatMap(\.u)
        #expect(us.min()! < 0.01 && us.max()! > 0.99, "edge to edge across the cuff")
        // Bikar's own neon, never the UCI's bands (blue, red, black, yellow, green).
        let uci: Set<UInt32> = [0x2B59FF, 0xE0203A, 0x1A1A1A, 0xFFE45E, 0x0E9E5A, 0x005EB8, 0xE10600, 0x000000, 0xFFD700, 0x009640]
        #expect(RiderModel.neonCuffs == [0xFF2E88, 0x8B5CFF, 0x22E4FF], "the Theme's magenta, violet and cyan")
        #expect(RiderModel.neonCuffs.allSatisfy { !uci.contains($0) })
    }

    // MARK: Progress

    private func store(_ folders: TempFolders) -> ProgressStore {
        ProgressStore(folder: folders.make(), device: "test-\(UUID().uuidString.prefix(6))", cloud: nil)
    }

    @Test func aWorldTitleIsKeptAndTheNeonJerseyUnlocked() throws {
        let folders = TempFolders()
        let s = store(folders)
        var f = sampleFacts()
        f.worldTitle = "2026-11-B"
        let r = s.apply(f)
        #expect(s.progress.worldTitles["2026-11-B"] != nil)
        #expect(r.lines.contains { $0.title.hasPrefix("World champion") })
        #expect(r.unlocked.contains("Neon"))
        let worn = s.progress.worn(now: ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!)
        #expect(worn.neon?.code == "2026-11-B")
        #expect(s.progress.worn(now: ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z")!).cuffs, "cuffs for life")
        // Once: the same title again adds nothing.
        let again = s.apply(f)
        #expect(!again.lines.contains { $0.title.hasPrefix("World champion") })
        // A first win unlocks Victory, whatever the level.
        #expect(r.unlocked.contains("Victory") || s.progress.badges["first_win"] != nil)
        #expect(s.unlockedPatterns.contains(JerseyPattern(rawValue: "victory")!))
        // A series won.
        var g = sampleFacts()
        g.seriesWon = ["2026-W45"]
        let rs = s.apply(g)
        #expect(s.progress.seriesWins["2026-W45"] != nil)
        #expect(rs.unlocked.contains("Series Champion"))
    }

    @Test func titlesAndSeriesWinsMergeAcrossDevices() {
        var a = LedgerEntry(), b = LedgerEntry()
        let early = Date(timeIntervalSince1970: 1_800_000_000), late = early.addingTimeInterval(86_400)
        a.progress.worldTitles = ["2026-11-B": late]
        b.progress.worldTitles = ["2026-11-B": early, "2026-12-A": late]
        b.progress.seriesWins = ["2026-W45": late]
        let m = ProgressMerge.merge(["a": a, "b": b])
        #expect(m.worldTitles == ["2026-11-B": early, "2026-12-A": late])
        #expect(m.seriesWins == ["2026-W45": late])
        // A progress file from before they existed still loads, with none.
        let old = try? JSONDecoder().decode(Progress.self, from: Data(#"{"xp":1000,"kit":{"pattern":"rainbow","colorHex":255}}"#.utf8))
        #expect(old?.worldTitles.isEmpty == true)
        #expect(old?.kit.pattern == .solid, "the level-15 rainbow goes plain")
        #expect(old?.kit.colorHex == 255)
    }

    @Test func aCardsTitleIsDrawnOnlyFromThisPhonesWitness() {
        let key = String(repeating: "5a", count: 32)
        let card = PeerCard(name: "Pat", flag: "GB", role: .rider, jersey: 1, accent: 2, helmet: 3, pattern: "solid", category: "B", massKg: 80,
                            app: BikarNetwork.appVersion, network: BikarNetwork.test, pow: 1, nameSince: 0, worlds: ["2099-01-B"])
        #expect(WorldsBook.worn(card: card, key: key) == .none, "a claim this phone didn't see won")
        var bot = card
        bot.bot = true
        #expect(WorldsBook.worn(card: bot, key: key) == .none)
    }
}
