import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The groves and vineyards stand in rows over the whole of their fields (`Forests.plantRows`), a real city's open parkland
/// has its long grass and its own trees, and a tree's bark isn't dyed with its leaves.
@Suite(.serialized)
struct PlantedRowsTests {
    /// The tiles by the main road with a field of `crop` beside it, first along the lap.
    private static func tiles(_ w: WorldModel, _ crop: WorldModel.Crop, count: Int) -> [TileKey] {
        var keys: [TileKey] = []
        for s in stride(from: 0.0, to: w.route.main.length, by: 20) where keys.count < count {
            let p = w.route.main.position(s), r = w.route.main.right(s)
            for side: Float in [-1, 1] {
                let q = p + r * side * 28
                // (Not a grove where a coast road's view of the sea is kept: nothing tall is planted there, `SeaViews`.)
                if crop == .olives, SeaViews.of(w)?.hides(w, q, top: w.ground(q.x, q.y).h + 5, roadDist: w.ground(q.x, q.y).roadDist) == true { continue }
                let plot = w.fieldPlot(q.x, q.y)
                guard plot.crop == crop, plot.edge > 12, w.ground(q.x, q.y).weights[Biome.village.rawValue] > 0.8, !w.nearVillage(q, margin: 60) else { continue }
                let key = TileKey(i: Int32((q.x / TileBuilder.size).rounded(.down)), j: Int32((q.y / TileBuilder.size).rounded(.down)))
                if !keys.contains(key) { keys.append(key) }
            }
        }
        return keys
    }

    @Test(arguments: ["islands", "lunga"]) func grovesAndVineyardsAreInRows(_ map: String) throws {
        let w = FenceRunTests.world(map)
        try Forests.$forced.withValue(true) {
            let book = try #require(Forests.planted(w))
            for (crop, kind, rows) in [(WorldModel.Crop.olives, "olive", book.olives), (.vineyard, "vine", book.vines)] {
                let keys = Self.tiles(w, crop, count: 8)
                try #require(!keys.isEmpty, "no \(kind) field by the road")
                var found = 0
                for key in keys {
                    let out = TileBuilder.build(w, key, lod: 0, props: true, record: true)
                    for f in out.footprints ?? [] where f.kind == kind {
                        let plot = w.fieldPlot(f.centre.x, f.centre.y)
                        // (An olive or two of the open country's own, or a hedge's, stands outside the groves.)
                        guard plot.crop == crop, plot.edge > 5.5, w.ground(f.centre.x, f.centre.y).weights[Biome.village.rawValue] > 0.95 else { continue }
                        found += 1
                        let row = Forests.rowFrame(w, plot, f.centre).x / rows.row
                        #expect(abs(row - row.rounded()) * rows.row <= rows.jitter + 0.02, "a \(kind) out of its row at \(f.centre)")
                        #expect(w.ground(f.centre.x, f.centre.y).roadDist > RouteMap.halfWidth + 3)
                    }
                    print("[planted] \(map) \(kind) tile (\(key.i), \(key.j)): \((out.foliageGeo?.geometry.elements.reduce(0) { $0 + $1.primitiveCount }) ?? 0) foliage triangles")
                }
                #expect(found > (crop == .olives ? 3 : 10), "\(kind)s by the road")
            }
        }
    }

    /// The parkland's ground passes for grass nearly everywhere but its bracken, and its woods are of its own trees.
    @Test func parklandHasLongGrassAndItsOwnTrees() throws {
        let w = FenceRunTests.world("richmond")
        let city = try #require(w.city)
        try Forests.$forced.withValue(true) {
            let plan = try #require(Forests.plan(w))
            let own = try #require(plan.parkland)
            for tree in plan.recipes[own].f.stands.flatMap({ $0.trees + $0.under }) + (plan.recipes[own].f.edges?.trees ?? []) {
                #expect(!tree.name.contains("spruce") && !tree.name.contains("pine"))
            }
            var park = 0, cover = 0, keys: [TileKey] = []
            for s in stride(from: 0.0, to: w.route.main.length, by: 400) {
                let p = w.route.main.position(s) + w.route.main.right(s) * 15
                guard city.inParkland(p) else { continue }
                park += 1
                #expect(Forests.recipe(plan, w, at: p) == own || !city.inParkland(((p / 32).rounded(.down) + 0.5) * 32))
                let key = TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)), j: Int32((p.y / TileBuilder.size).rounded(.down)))
                guard keys.count < 5, !keys.contains(key) else { continue }
                keys.append(key)
                let out = TileBuilder.build(w, key, lod: 0, props: true)
                let n = out.coverGeo?.geometry.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
                print("[planted] parkland tile (\(key.i), \(key.j)): \(n) cover triangles")
                if n > 1000 { cover += 1 }
            }
            #expect(park > 5)
            #expect(cover >= 3, "long grass by \(cover) of \(keys.count) stretches")
        }
    }

    /// A city tree's leaves (the form that stands at the spot: `TreeForms`) take the kit's tint; its bark is only a shade lighter or darker than its model's.
    @Test func barkKeepsItsColour() throws {
        let look = try #require(MapKits.city("richmond"))
        let (model, tint) = try #require(CityTrees.pick(6, height: 20, look, roll: TreeForms.roll(.zero)))
        #expect(tint.x < 0.9)
        for detail in [PropKit.Detail.near, .far, .distant] {
            let own = model.mesh(detail)
            for phase: Float in [0.05, 0.4, 0.9] {
                var out = MeshData()
                Landmarks.cityTree(&out, .zero, kind: 6, height: 20, spread: 0, detail: detail, phase: phase, look: look)
                try #require(out.colors.count == own.colors.count)
                var bark = 0, leaves = 0
                for i in own.colors.indices where own.colors[i].x > 0.02 {
                    let k = out.colors[i].x / own.colors[i].x
                    if CityTrees.isLeaf(own.uvs[i]) {
                        leaves += 1
                        #expect(k < 0.98)
                    } else {
                        bark += 1
                        #expect(k > 0.94 && k < 1.11)
                    }
                }
                #expect(bark > 0 && leaves > 0)
            }
        }
    }
}
