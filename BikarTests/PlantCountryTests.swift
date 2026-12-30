import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Which plants grow where (`PlantCountry`), how a bush stands on a bank (`BankPlants`) and a lake's views (`LakeViews`).
@Suite(.serialized)
struct PlantCountryTests {
    static func mix(_ parts: (Biome, Float)...) -> BiomeMix {
        var out = BiomeMix(repeating: 0)
        for (b, w) in parts { out[b.rawValue] = w }
        return out
    }

    @Test func theDesertAndMarsKeepTheirOwnPlants() {
        #expect(PlantCountry.dry(0.7, noise: -1) == .desert)
        #expect(PlantCountry.dry(0.42, noise: 0) == .scrub)
        #expect(PlantCountry.dry(0.19, noise: 1) == .green)
        let cases: [(BiomeMix, PlantCountry.Dry, Biome)] = [
            (Self.mix((.desert, 0.6), (.alpine, 0.4)), .desert, .desert), (Self.mix((.desert, 0.3), (.alpine, 0.7)), .green, .alpine),
            (Self.mix((.mars, 0.6), (.forest, 0.4)), .green, .mars), (Self.mix((.mars, 0.4), (.forest, 0.6)), .green, .forest),
        ]
        for (wts, dry, own) in cases {
            var dens = BiomeMix(repeating: 0.5)
            PlantCountry.settle(&dens, wts, dry)
            let grown = wts * dens
            let grows = Biome.allCases.filter { grown[$0.rawValue] > 0 }
            #expect(grows == [own])
        }
        #expect(PlantCountry.scrub(.fir) == .bush && PlantCountry.scrub(.rock) == .rock)
        #expect(PlantCountry.offGrid(Self.mix((.village, 1))) == 1)
        #expect(PlantCountry.offGrid(Self.mix((.grid, 0.6), (.village, 0.4))) == 0)
    }

    /// The mountains' trees are green up to the snow, and laden with it above.
    @Test func snowLiesOnTreesOnlyByTheSnowLine() {
        let snowline: Float = 1120
        for k in 0..<100 {
            let r = Float(k) / 100
            #expect(TileBuilder.pick(.alpine, r, y: snowline - 150, wl: -1000, snowline: snowline, slope: 0.1) != .pineSnow)
            #expect(RoadsideTrees.kind(.alpine, .alpine, y: snowline - 150, snowline: snowline, row: nil, r) != .pineSnow)
            #expect(TileBuilder.pick(.snow, r, y: snowline - 150, wl: -1000, snowline: snowline, slope: 0.1, white: true) != .pine)
        }
        #expect(TileBuilder.pick(.snow, 0.3, y: snowline + 5, wl: -1000, snowline: snowline, slope: 0.1) == .pineSnow)
    }

    /// A dry coast is scrub and olives with a pine or a cypress here and there, by the roll the scatter gives it.
    @Test func aDryCoastIsMostlyScrubAndOlives() {
        var count: [PropKit.Kind: Int] = [:]
        let n = 4000
        for k in 0..<n {
            let x = Float(k % 80) * 47, z = Float(k / 80) * 53
            let roll = 0.35 * Noise.cell(Int32(k), 3, 77) + 0.65 * min(max(Noise.fbm(x / 90, z / 90, 21, octaves: 2) * 0.9 + 0.5, 0), 0.999)
            count[TileBuilder.pick(.coast, roll, y: 200, wl: 0, snowline: 1120, slope: 0.1, flavour: .mediterranean, palms: false), default: 0] += 1
        }
        func share(_ k: PropKit.Kind) -> Float { Float(count[k] ?? 0) / Float(n) }
        #expect(share(.bush) + share(.olive) > 0.65)
        #expect(share(.pine) < 0.2 && share(.pine) > 0.03)
        #expect(share(.cypress) > 0.03)
    }

    @Test func aDryCoastsPinesAreTheTallOnes() throws {
        for roll: Float in [0, 0.5, 0.99] {
            let pine = try #require(ScatterTrees.grow(.pine, roll: roll, size: 0.5, flavour: .mediterranean))
            #expect(pine.tall != nil && pine.scale < 0.75)
        }
        #expect(try #require(ScatterTrees.grow(.pine, roll: 0.5, size: 0.5, flavour: .alpine)).tall == nil)
    }

    /// No bush hangs in the air: on every slope one grows on, the lowest of its leaves on the downhill side is near the ground.
    @Test func aBushSitsOnItsBank() throws {
        let bush = try #require(ModelLibrary.model("base:bush", exactly: .near))
        let half = max(bush.bounds.hi.x, bush.bounds.hi.z), height = BankPlants.bush.height
        #expect(BankPlants.bush.leans > 0 && height > 0)
        #expect(BankPlants.stand(.zero, leans: 0.7).size == 1)
        for slope: Float in [0.1, 0.2, 0.3, 0.42, 0.55] {
            let steep = (1 / ((1 - slope) * (1 - slope)) - 1).squareRoot()
            let stand = BankPlants.stand(SIMD2(steep, 0), leans: BankPlants.bush.leans)
            let up = stand.lean.columns.1
            #expect(up.x < 0 && up.y > 0, "it leans downhill, off the slope")
            // The foot of its downhill side, a third of its reach out, against the ground there.
            let foot = stand.lean * SIMD4(-half * 0.33 * stand.size, 0, 0, 1)
            let gap = foot.y - height * stand.size * stand.sink - foot.x * steep
            #expect(gap < 0.3, "slope \(slope): \(gap)")
            let upright = half * 0.33 * steep - 0.25
            if slope > 0.3 { #expect(gap < upright, "nearer the ground than upright") }
        }
    }

    /// No tree stands in the sea round Isola Lunga: the fields' hedges, whose pattern runs on under the water, end at the shore.
    @Test func nothingGrowsOutOfTheSea() throws {
        let w = ClashTests.world("lunga", race: false), sea = try #require(w.waterLevel)
        var tiles = Set<TileKey>(), wet = 0, bad = 0, grown = 0
        for s in stride(from: 0.0, to: w.route.main.length, by: 900) {
            for side: Float in [-260, 260] {
                let p = w.route.main.position(s) + w.route.main.right(s) * side
                tiles.insert(TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)), j: Int32((p.y / TileBuilder.size).rounded(.down))))
            }
        }
        for (n, key) in tiles.sorted(by: { ($0.i, $0.j) < ($1.i, $1.j) }).enumerated() {
            let out = TileBuilder.build(w, key, lod: n % 2, props: true)
            for box in [out.foliageGeo].compactMap({ $0 }) {
                guard let src = box.geometry.sources(for: .vertex).first else { continue }
                src.data.withUnsafeBytes { raw in
                    for i in 0..<src.vectorCount {
                        let at = src.dataOffset + i * src.dataStride
                        let x = raw.load(fromByteOffset: at, as: Float.self), y = raw.load(fromByteOffset: at + 4, as: Float.self), z = raw.load(fromByteOffset: at + 8, as: Float.self)
                        grown += 1
                        // (A crown may hang over the water from the bank; its trunk doesn't stand in it.)
                        if w.ground(x, z).h < sea - 6, y > sea { bad += 1 }
                    }
                }
            }
            for i in 0..<64 where w.ground(key.origin.x + Float(i % 8) * 24, key.origin.y + Float(i / 8) * 24).h < sea - 6 { wet += 1 }
        }
        print("[sea] \(tiles.count) squares, \(wet) of \(tiles.count * 64) spots under the sea, \(grown) vertices, \(bad) out of it")
        #expect(wet > 40 && grown > 1000)
        #expect(bad == 0, "\(bad) of the plants' \(grown) vertices stand out of the sea")
    }

    /// The Lakeside Loop sees its lake: gaps in the wood along the shore road, each onto the water, and trees between them.
    @Test func theLakesideLoopSeesItsLake() throws {
        let w = ForestTests.world
        let rule = try #require(Forests.book?.forests["temperate"]?.water?.views)
        let views = try #require(LakeViews.find(w) { _ in rule })
        #expect(views.gaps.count >= 5 && views.gaps.count <= 25)
        for gap in views.gaps {
            #expect(w.lakes.contains(gap.from + gap.way * (gap.reach + 3)))
            #expect(!w.nearVillage(gap.from, margin: 26))
            #expect(abs(views.share(gap.from + gap.way * gap.reach * 0.5) - rule.keep) < 0.01)
            #expect(views.tallest(gap.from + gap.way * gap.reach * 0.5) == rule.low)
        }
        #expect(views.share(views.gaps[0].from - views.gaps[0].way * 60) == 1, "the wood behind the road stays")
        #expect(LakeViews.find(w) { _ in nil } == nil)
        #expect(LakeViews.find(w) { _ in rule }?.gaps.map(\.from) == views.gaps.map(\.from), "the same every time")
    }

    /// The paddocks' scenes and the bales keep out of the woods.
    @Test func paddocksAndBalesStandInTheOpen() {
        let w = ForestTests.world
        let open = RoadsideScenes.plan(w).sites.filter { ["horses", "cow-pasture", "cows-meadow", "cows-alpine", "flock-hillside", "hay-cart", "sheep-fold", "horses-fence", "tractor-work"].contains($0.kind) }
        for s in open { #expect(!PlantCountry.wooded(w, s.p, w.ground(s.p.x, s.p.y).weights), "\(s.kind) at \(s.p)") }
        var s = 0.0
        while s < w.route.main.length {
            let p = w.route.main.position(s) + w.route.main.right(s) * 40
            if PlantCountry.bales(w, p) { #expect([.hay, .pasture, .wheat, .barley].contains(w.fieldPlot(p.x, p.y).crop)) }
            s += 100
        }
    }

    /// Quiet country has somebody in it: people, animals or something at work every few hundred metres, close to the road.
    @Test func quietCountryHasLife() {
        let lively: Set = ["puncture", "rug-picnic", "camper", "horses-fence", "tractor-work", "picnic", "campsite", "cafe-terrace", "gelato-stop", "beach-day", "parasol-beach", "volleyball",
                           "surf-spot", "fishers-beach", "scooters", "horses", "goats", "donkeys", "pigs", "hens-verge", "flock-small", "flock-hillside", "cows-meadow", "cow-pasture", "cows-alpine",
                           "sheep-fold", "deer-glade", "fox", "hares", "boar", "ducks", "swan", "stork", "herons", "farmstead", "timber-landing"]
        for map in ["lakeside", "orchard", "islands"] {
            let w = FurnitureTests.world(map, .justRide)
            let sites = RoadsideScenes.plan(w).sites.filter { $0.road == -1 }.sorted { $0.s < $1.s }
            let life = sites.filter { lively.contains($0.kind) }.map(\.s)
            let gaps = zip(life.dropFirst(), life).map { $0 - $1 }
            print("[quiet] \(map): \(sites.count) scenes, \(life.count) with life in \(Int(w.route.main.length)) m, widest gap \(Int(gaps.max() ?? 0))")
            for s in sites { print("[scene] \(map) \(s.kind) \(Int(s.s)) \(s.side > 0 ? "R" : "L") \(s.biome)") }
            #expect(w.route.main.length / Double(max(1, life.count)) <= 300, "\(map) is empty")
        }
    }
}
