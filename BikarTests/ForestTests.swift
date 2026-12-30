import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The forests grown in layers (`Forests`, Base/forests.json) on the Lakeside Loop's wood: they grow, keep the road and
/// the verge as the recipe says, grow the same wherever they're built from, and give way to the plain scatter when off.
/// Prints each tile's build time and triangles, the scatter's (`old`) against the forest's (`new`) (`[forest]`).
@Suite(.serialized)
struct ForestTests {
    @Test func variationKeepsThePlantFootAndClearance() {
        for kind in PropKit.Kind.allCases {
            for seed: Float in [0, 0.5, 1] {
                let original = simd_float4x4.place(SIMD3(25, 19, -40), yaw: 1.4, scale: 1.2)
                var t = original
                let colour = PropKit.vary(kind, &t, seed: seed)
                #expect(t.columns.3 == original.columns.3)
                #expect(simd_length(t.columns.0) <= simd_length(original.columns.0))
                #expect(simd_length(t.columns.2) <= simd_length(original.columns.2))
                #expect(colour.min() > 0.8 && colour.max() < 1.2)
            }
        }
    }

    static let world: WorldModel = {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "lakeside")
        req.solo = SoloPlan()
        return WorldModel(course: CourseGenerator.make(req, ftp: 250, mass: 80), choice: SceneryChoice())
    }()

    /// Tiles along the loop where the road runs through forest, nearest first along the lap.
    static func forestTiles(_ w: WorldModel, count: Int) -> [TileKey] {
        var keys: [TileKey] = []
        var s = 0.0
        while s < w.route.main.length, keys.count < count {
            let p = w.route.main.position(s)
            if w.ground(p.x, p.y + 30).weights[Biome.forest.rawValue] > 0.8 {
                let key = TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)), j: Int32((p.y / TileBuilder.size).rounded(.down)))
                if !keys.contains(key) { keys.append(key) }
            }
            s += 60
        }
        return keys
    }

    static func triangles(_ out: TileBuilder.Output) -> (props: Int, foliage: Int, cover: Int) {
        func count(_ g: GeometryBox?) -> Int { g?.geometry.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0 }
        return (count(out.propsGeo), count(out.foliageGeo), count(out.coverGeo))
    }

    static func build(_ w: WorldModel, _ key: TileKey, lod: Int = 0, on: Bool, record: Bool = false) -> (TileBuilder.Output, Double) {
        Forests.$forced.withValue(on) {
            let t0 = Date()
            let out = TileBuilder.build(w, key, lod: lod, props: true, record: record)
            return (out, Date().timeIntervalSince(t0) * 1000)
        }
    }

    /// Where the loop runs through forest (both sides of the road), for screenshots: `-bikar-skip <s>`
    /// (TEST_RUNNER_FOREST_SPOTS=1: it prints, and checks nothing).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOREST_SPOTS"] != nil, "a report, run when asked for")) func whereTheForestIs() {
        let w = Self.world
        var runs: [(Double, Double)] = []
        var s = 0.0
        while s < w.route.main.length {
            let p = w.route.main.position(s), r = w.route.main.right(s)
            let sides: [SIMD2<Float>] = [p + r * 25, p - r * 25]
            let both = sides.allSatisfy { q in w.ground(q.x, q.y).weights[Biome.forest.rawValue] > 0.85 }
            if both { if let last = runs.last, last.1 >= s - 20 { runs[runs.count - 1].1 = s } else { runs.append((s, s)) } }
            s += 20
        }
        print("[forest] lakeside \(Int(w.route.main.length)) m, forest both sides: " + runs.map { "\(Int($0.0))–\(Int($0.1))" }.joined(separator: ", "))
    }

    @Test func theRecipeIsRead() throws {
        let book = try #require(Forests.book)
        #expect(Set(book.forests.keys) == Set(ForestBook.flavours))
        let plan = try #require(Forests.$forced.withValue(true) { Forests.plan(Self.world) })
        // Every plant the recipe names grows (its model, or its stand-in).
        for (name, plant) in zip(plan.names, plan.plants) { #expect(!plant.isEmpty, "\(name)") }
        #expect(Forests.$forced.withValue(false) { Forests.plan(Self.world) } == nil)
    }

    @Test func forestsGrowInLayersAndKeepTheRoad() throws {
        let w = Self.world
        let keys = Self.forestTiles(w, count: 6)
        try #require(!keys.isEmpty, "no forest along the Lakeside Loop")
        let book = try #require(Forests.book)
        let side = try #require(book.forests["temperate"]).roadside
        let hw = RouteMap.halfWidth
        var oldMs = 0.0, newMs = 0.0, cover = 0, trees = 0
        for key in keys {
            let (old, tOld) = Self.build(w, key, on: false)
            let (new, tNew) = Self.build(w, key, on: true, record: true)
            oldMs += tOld
            newMs += tNew
            let a = Self.triangles(old), b = Self.triangles(new)
            print(String(format: "[forest] tile (%d, %d): old %.0f ms, %d + %d triangles; new %.0f ms, %d + %d + %d cover", key.i, key.j,
                         tOld, a.props, a.foliage, tNew, b.props, b.foliage, b.cover))
            #expect(a.cover == 0, "the old scatter grows no cover")
            cover += b.cover
            // Every trunk stands where the roadside's trees start, or further (the grid's road distance is a metre or so out).
            for f in new.footprints ?? [] where f.kind == "tree" {
                trees += 1
                let d = w.ground(f.centre.x, f.centre.y).roadDist - hw
                #expect(d > side.trees - 1.2, "a trunk \(d) m from the road's edge at \(f.centre)")
            }
            // Nothing of the cover is on the road.
            if let src = new.coverGeo?.geometry.sources(for: .vertex).first {
                var onRoad = 0
                src.data.withUnsafeBytes { raw in
                    for i in Swift.stride(from: 0, to: src.vectorCount, by: 7) {
                        let at = src.dataOffset + i * src.dataStride
                        let x = raw.load(fromByteOffset: at, as: Float.self), z = raw.load(fromByteOffset: at + 8, as: Float.self)
                        if w.ground(x, z).roadDist < hw - 0.4 { onRoad += 1 }
                    }
                }
                #expect(onRoad == 0, "\(onRoad) blades of grass on the road in tile (\(key.i), \(key.j))")
            }
        }
        print(String(format: "[forest] %d tiles: old %.0f ms, new %.0f ms in all; %d trunks by the road, %d cover triangles", keys.count, oldMs, newMs, trees, cover))
        #expect(cover > 0, "grass by the road")
        #expect(trees > 0, "trees by the road")
    }

    /// The same tile grows the same wood every time, and a far tile's trees stand where the near tiles' do.
    @Test func theSameWoodFromEveryTile() throws {
        let w = Self.world
        let keys = Self.forestTiles(w, count: 6)
        let key = try #require(keys.first)
        let (a, _) = Self.build(w, key, on: true)
        let (b, _) = Self.build(w, key, on: true)
        #expect(Self.triangles(a) == Self.triangles(b))
        // Each one's parent, a level-1 tile at far detail: the trunks it grows by the road are ones its children grow.
        var matched = 0, far = 0, nearCount = 0
        for parent in Set(keys.map(\.parent)) {
            let farTrees = (Self.build(w, parent, lod: 1, on: true, record: true).0.footprints ?? []).filter { $0.kind == "tree" }
            var near: [Footprint] = []
            for dj: Int32 in 0...1 {
                for di: Int32 in 0...1 {
                    near += (Self.build(w, TileKey(i: parent.i * 2 + di, j: parent.j * 2 + dj), on: true, record: true).0.footprints ?? []).filter { $0.kind == "tree" }
                }
            }
            far += farTrees.count
            nearCount += near.count
            matched += farTrees.filter { f in near.contains { simd_distance($0.centre, f.centre) < 0.01 } }.count
        }
        // (A few at the margins may differ: the far tile reads its ground on a coarser grid.)
        print("[forest] far tiles: \(matched) of \(far) trunks by the road stand where the near tiles' do (\(nearCount) near)")
        #expect(far > 0)
        #expect(Float(matched) >= Float(far) * 0.9)
    }

    /// The trees along farmland's and the mountains' roads (`RoadsideTrees`): the same from whichever squares are asked, clear
    /// of the road and of the villages, and nowhere a house of the roadside's could stand.
    @Test func theRoadsidesTreesKeepTheirPlaces() throws {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "eight")
        req.solo = SoloPlan()
        let w = WorldModel(course: CourseGenerator.make(req, ftp: 250, mass: 80), choice: SceneryChoice())
        let roads = RouteDressing.roads(w)
        let size = TileBuilder.size
        var tiles = Set<TileKey>(), s = 0.0
        while s < w.route.main.length {
            let p = w.route.main.position(s)
            tiles.insert(TileKey(i: Int32((p.x / size).rounded(.down)), j: Int32((p.y / size).rounded(.down))))
            s += 90
        }
        var count = 0
        for key in tiles {
            let lo = key.origin, hi = lo + SIMD2(repeating: size)
            let whole = RoadsideTrees.spots(w, from: lo, to: hi, roads: roads)
            count += whole.count
            // Half the tile at a time gives the same trees.
            let mid = lo.x + RoadsideTrees.cell * 4
            let halves = RoadsideTrees.spots(w, from: lo, to: SIMD2(mid, hi.y), roads: roads) + RoadsideTrees.spots(w, from: SIMD2(mid, lo.y), to: hi, roads: roads)
            #expect(Set(whole.map(\.at)) == Set(halves.map(\.at)))
            for spot in whole {
                let d = try #require(w.index.nearest(spot.at, within: RoadsideTrees.strip + 1)).dist
                #expect(d > RouteMap.halfWidth + 5.9, "a tree \(d) m from the road's middle at \(spot.at)")
                #expect(!w.inVillage(spot.at))
                #expect(!RoadsideTrees.onSetPiece(w, spot.at), "a tree in a set piece at \(spot.at)")
                let house = Footprint.box(.town, "house", SIMD3(spot.at.x, w.ground(spot.at.x, spot.at.y).h, spot.at.y), SIMD3(9, 6, 9), yaw: 0.4)
                #expect(RoadsideTrees.takes(w, house), "a house could stand on the tree at \(spot.at)")
            }
        }
        print("[forest] eight: \(count) roadside trees in \(tiles.count) tiles")
        #expect(count > tiles.count, "farmland's roads have trees by them")
    }

    /// A scattered tree stands near the height the book gives its kind, and never blown up past what its model bears.
    @Test func scatteredTreesGrowToTheirHeight() throws {
        let book = try #require(Forests.book)
        for (name, grown) in book.scatter {
            let kind = try #require(PropKit.Kind.named(name), "\(name) isn't one of the scatter's kinds")
            let own = try #require(ModelLibrary.model("base:" + name, exactly: .near)).bounds.hi.y
            for size: Float in [0, 0.5, 1] {
                let copy = try #require(ScatterTrees.grow(kind, roll: 0.999, size: size))
                #expect(copy.tall == nil || grown.share > 0.999)
                #expect(own * copy.scale <= grown.height * 1.21 && copy.scale <= grown.most * 1.21, "\(name)")
            }
        }
        #expect(ScatterTrees.grow(.bush, roll: 0, size: 0.5) == nil)
    }

    /// The far versions reach as far as the nearest ring of ground on the full graphics levels, and not as far on the
    /// lighter ones.
    @Test func farTreesKeepTheirShapeWhereTheLevelCan() {
        for q in [GraphicsQuality.ultra, .spectacular] {
            let g = GraphicsProfile(q)
            #expect(PropKit.Detail.at(roadDist: g.terrainRanges[0] - 1, far: g.forestDetail.far, outer: g.forestDetail.outer) == .far)
        }
        #expect(GraphicsProfile(.balanced).forestDetail.far == 170 && GraphicsProfile(.smooth).forestDetail.outer == 70)
        #expect(PropKit.Detail.at(roadDist: 239) == .far && PropKit.Detail.at(roadDist: 241) == .distant && PropKit.Detail.at(roadDist: 71, lod: 1) == .distant)
    }
}
