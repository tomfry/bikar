import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// A sea stack: one column of rock standing out of the water, as Base/verges.json's `stacks` shapes it (`VergeBook`):
/// wide at its foot, undercut where the waves reach, cliffs stepped in ledges above, and grass on top. The coast roads'
/// (`RouteDressing.seaStacks`) and a map's own (`world.terrain.rocks`, `TileBuilder.seaRocks`) are the same rock.
enum SeaStack {
    /// The place of the projected rock its faces take (`WorldSurfaces`), as the book's `rock` model's `paint` faces do: 1
    /// (none) where that model or its picture isn't there.
    private static func rock(_ look: VergeBook.Stacks) -> Float {
        guard let model = ModelLibrary.model(look.rock) else { return 1 }
        for part in model.parts { for piece in part.pieces where piece.material == "paint" { return piece.mesh.colors.first?.w ?? 1 } }
        return 1
    }

    /// Adds a stack to a lit mesh: its middle at `at`, from the sea bed's height `bed` to `height` over the water's
    /// (`sea`), about `radius` across half way up. `seed` shapes it. `coarse`: a third of the faces, for far off.
    static func add(_ m: inout MeshData, _ look: VergeBook.Stacks, at: SIMD2<Float>, bed: Float, sea: Float, height: Float, radius: Float, seed: UInt64, coarse: Bool = false) {
        var rng = SeededRNG(seed: seed)
        let sides = coarse ? max(look.sides / 2, 6) : look.sides, rings = coarse ? max(look.rings / 2, 4) : look.rings
        let alpha = rock(look)
        let oval = Float.random(in: look.oval, using: &rng), turn = Float.random(in: 0...6.28, using: &rng)
        let lean = SIMD2(Float.random(in: -look.lean...look.lean, using: &rng), Float.random(in: -look.lean...look.lean, using: &rng))
        let salt = UInt32(truncatingIfNeeded: rng.next())
        let stone = look.colours[Int(rng.next() % UInt64(look.colours.count))], other = look.colours[Int(rng.next() % UInt64(look.colours.count))]
        let grass = look.top[Int(rng.next() % UInt64(look.top.count))]
        // From just under the water to the top; under that, one skirt down into the bed.
        let low = sea - 1.5, high = sea + height
        let scale = max(radius, 1)

        /// A corner of the rock at `t` of its height (below 0 the skirt's foot), `a` round it, and how wet it is.
        func corner(_ t: Float, _ a: Float) -> SIMD3<Float> {
            let up = max(t, 0), y = t < 0 ? min(bed - 1, low - 1) : low + (high - low) * t
            let round = SIMD2(cos(a), sin(a))
            // Buttresses and gullies that run down it, and lumps the size of a car.
            let gully = Noise.gradient(round.x * 1.7 + 11, round.y * 1.7 + up * 0.7, salt)
            let lump = Noise.gradient(round.x * 3.1 + up * 2.3, round.y * 3.1 + (y - low) / scale * 1.4 + 5, salt &+ 1)
            // Strata: it steps in and out up its height, the beds dipping across it.
            let beds = (y - low) / (scale * 0.55) + round.x * 0.35
            let ledge = beds - beds.rounded(.down) - 0.5
            let wide = radius * look.width(up) * (t < 0 ? 1.15 : 1)
            let r = wide * (1 + look.rough * (gully + lump * 0.6) + look.ledges * ledge)
            let c = cos(turn), s = sin(turn)
            let local = SIMD2(round.x, round.y * oval) * r
            let turned = SIMD2(local.x * c + local.y * s, local.y * c - local.x * s)
            let p = at + turned + lean * max(y - low, 0)
            return SIMD3(p.x, y, p.y)
        }
        func colour(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let n = Noise.gradient(p.x / scale * 1.3 + p.y * 0.12, p.z / scale * 1.3 + p.y * 0.31, salt &+ 2) * 0.5 + 0.5
            let mixed = stone + (other - stone) * min(max(n, 0), 1)
            let dry = mixed * (0.9 + 0.2 * n)
            // Dark with weed and spray up to a couple of metres over the water.
            return look.wet + (dry - look.wet) * sstep(sea + 0.4, sea + 2.6 + n, p.y)
        }

        var last: [UInt32] = [], top: [SIMD3<Float>] = []
        for j in -1...rings {
            // The rings aren't level, nor evenly spaced: closer at the foot and the brow, where it turns.
            let even = Float(j) / Float(rings)
            let eased = 0.5 - 0.5 * cos(even * .pi)
            let t: Float = j < 0 ? -1 : eased * 0.55 + even * 0.45
            var ring: [UInt32] = []
            top = []
            for k in 0..<sides {
                let a = Float(k) / Float(sides) * 2 * .pi
                var p = corner(t, a)
                if j > 0, j < rings { p.y += Noise.cell(Int32(k), Int32(j), salt &+ 3) * (high - low) / Float(rings) * 0.35 }
                if j == rings { p.y -= Noise.cell(Int32(k), 0, salt &+ 4) * radius * 0.16 }
                top.append(p)
                ring.append(m.vertex(p, colour(p), alpha: alpha))
            }
            ring.append(ring[0])
            if !last.isEmpty { for k in 0..<sides { m.quad(last[k], last[k + 1], ring[k], ring[k + 1]) } }
            last = ring
        }
        // Its top: turf domed a little over the brow.
        var middle = top.reduce(SIMD3<Float>.zero, +) / Float(sides)
        middle.y = high + radius * 0.1
        let brow = top.map { m.vertex($0 + SIMD3(0, 0.02, 0), grass * 0.85) }, crown = m.vertex(middle, grass)
        for k in 0..<sides { m.tri(brow[k], brow[(k + 1) % sides], crown) }
    }
}
