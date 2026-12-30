import Foundation
import simd
import BikarCore
import BikarModelKit

/// What a harbour town's empty blocks near the road are used for: one of its kind's `yards` (villages.json: a container
/// yard, a car park, a lawn under trees) on each block of its back streets (`BackstreetGrid`) with no building on it and
/// level, dry ground enough. The same block has the same one on every route, laid square to the streets.
enum TownYards {
    /// Half the ground one takes, either way, and how far from a road they're laid.
    static let half: Float = 18
    static let reach: Float = 170

    struct Yard {
        var centre: SIMD2<Float>
        var yaw: Float
        var scene: String
        var roadDist: Float
    }

    /// The yard on a block, or nil: near its middle, or a little to one side where that has more room.
    static func plan(_ w: WorldModel, _ grid: BackstreetGrid, _ cell: BackstreetGrid.Cell, ground: Landmarks.CityBuild.DrawnGround, zones: RaceZones) -> Yard? {
        let middle = grid.point(cell)
        guard !grid.isPark(cell), w.fields.sample(middle).weights[grid.country.rawValue] >= BackstreetGrid.builtFrom,
              let village = w.village(at: middle)?.village, let kind = HouseStyles.styles(w).kinds[village.place.rawValue], kind.quay, !kind.yards.isEmpty,
              Backstreets.lots(w, grid, cell).isEmpty else { return nil }
        let hw = RouteMap.halfWidth, placed = MapPlacements.plan(w), sea = w.waterLevel ?? -100_000
        for shift in [SIMD2<Float>(0, 0), SIMD2(15, 0), SIMD2(-15, 0), SIMD2(0, 15), SIMD2(0, -15)] {
            let centre = grid.point(cell, shift)
            var low = Float.greatestFiniteMagnitude, high = -low, room = true
            for i in 0..<9 where room {
                let p = grid.point(cell, shift + SIMD2(Float(i % 3) - 1, Float(i / 3) - 1) * half)
                let y = ground.at(p)
                low = min(low, y); high = max(high, y)
                let shore = w.shoreDistance(p, limit: 80)
                // Behind the road's own row of blocks, or nearer it where the water's side is left open.
                let near = w.index.nearest(p, within: hw + (shore < 75 ? 14 : 40)) != nil
                room = high - low <= 3.5 && low > sea + 1 && shore > WaterQuay.strip + 3 && !near && !placed.clears(p) && !zones.blocks(w, p, radius: 4)
            }
            guard room, !RoadsideScenes.blocks(w, centre, margin: half * 1.4), !w.inSpan(centre, within: half * 1.5),
                  w.lakes.isEmpty || w.lakes.signedDistance(centre, band: half * 2) > half * 1.5,
                  let road = w.index.nearest(centre, within: reach + half * 2) else { continue }
            return Yard(centre: centre, yaw: yawFacing(grid.along), scene: kind.yards[Int((cell.seed >> 7) % UInt32(kind.yards.count))], roadDist: road.dist)
        }
        return nil
    }

    /// Lays the yards of the blocks nearest road `road` from `a` to `b`, clear of what the stretch already has.
    static func dress(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ road: RouteDressing.Road, _ a: Double, _ b: Double,
                      ground: Landmarks.CityBuild.DrawnGround, zones: RaceZones) {
        guard let grid = w.backstreets(.city), grid.plan.blocks != nil,
              w.villages.contains(where: { !(HouseStyles.styles(w).kinds[$0.place.rawValue]?.yards ?? []).isEmpty }) else { return }
        let last = b >= road.line.length - 0.01
        for cell in grid.cells(near: road.line.position((a + b) / 2), within: reach + Float(b - a) / 2) {
            guard let near = w.index.nearest(grid.point(cell), within: reach), near.line == road.id, Double(near.s) >= a, Double(near.s) < b || last,
                  let yard = plan(w, grid, cell, ground: ground, zones: zones),
                  let scene = VillageScenes.scene(w.design, yard.scene) else { continue }
            RouteDressing.place(&ch, w, zones) { lay(&$0, w, yard, scene) }
        }
    }

    private static func lay(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ yard: Yard, _ scene: PropScene) {
        let plot = RouteDressing.Plot(SIMD3(yard.centre.x, 0, yard.centre.y), yaw: yard.yaw)
        let ground: (Float, Float) -> Float = { w.ground($0, $1).h }
        let level = ground(yard.centre.x, yard.centre.y)
        for piece in scene.pieces {
            let q = plot.at(Float(piece.at.x), 0, Float(piece.at.y)), ref = VillageSquares.ref(piece.model, w)
            guard let m = ModelLibrary.model(ref, exactly: .far) ?? ModelLibrary.model(ref) else { continue }
            let y = (piece.flat ? level : ground(q.x, q.z)) + Float(piece.lift)
            let t = simd_float4x4.place(SIMD3(q.x, y, q.z), yaw: yard.yaw - Float(piece.yaw * .pi / 180), scale: Float(piece.scale))
            // Nobody rides within 30 m of one.
            ch.village.put(ref, t, tints: piece.tint, phase: m.sways ? Float(Int(abs(q.x)) % 7) : nil, ground: ground, farOnly: yard.roadDist > 60 || !m.sways, still: false)
            // (A lawn takes no room of its own.)
            if m.bounds.hi.y - m.bounds.lo.y > 0.5 { ch.note(RouteDressing.footprint(m, t, .village, "yard")) }
        }
    }
}
