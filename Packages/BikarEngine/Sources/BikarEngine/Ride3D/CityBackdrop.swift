import Foundation
import simd
import BikarCore
import BikarModelKit

/// The city behind the streets you ride: the data's `backdrop` (outlines and heights a few streets back, out to where the
/// far view closes), raised as plain blocks so the view between the buildings and from above ends in roofs and not on
/// bare ground. No stacks, shops or gardens, nothing keeps out of them and nothing's hung on them.
///
/// About 25 triangles each, near and far. The nearest `most` to the course are drawn, fewer with little memory (3,000,
/// about 15 MB) and none on Smooth.
extension Landmarks.CityBuild {
    static func backdrop(_ w: WorldModel, _ city: CityWorld, _ look: CityLook, keep: Float, occlude: (Standing, SIMD2<Int32>, Float) -> Void,
                         _ add: (Landmarks.Kit, Landmarks.Kit, SIMD2<Float>) -> Void) {
        guard !city.backdrop.isEmpty, keep >= 0.5 else { return }
        let most = Int((MapMemory.tight ? 3000 : 6000) * min(keep, 1)), far: Float = 850
        let near = city.backdrop.compactMap { b -> (b: CityWorld.Building, c: SIMD2<Float>, dist: Float)? in
            guard b.ring.count >= 3 else { return nil }
            let c = centroid(b.ring)
            guard let hit = w.index.nearest(c, within: far), !city.buildingsIndex.contains(c), !city.inLandmark(c), !city.inRiver(c) else { return nil }
            return (b, c, hit.dist)
        }.sorted { ($0.dist, $0.c.x, $0.c.y) < ($1.dist, $1.c.x, $1.c.y) }.prefix(most)
        var cells: [SIMD2<Int32>: (kit: Landmarks.Kit, far: Landmarks.Kit)] = [:]
        for (b, c, _) in near {
            var ring = b.ring
            if signedArea(ring) < 0 { ring.reverse() }
            var low = Float.greatestFiniteMagnitude, high = -low
            for p in ring { let g = w.ground(p.x, p.y).h; low = min(low, g); high = max(high, g) }
            // Down a cliff or into the river, it's the data that's wrong.
            guard high - low < 12 else { continue }
            let key = SIMD2(Int32((c.x / Landmarks.Built.fineSize).rounded(.down)), Int32((c.y / Landmarks.Built.fineSize).rounded(.down)))
            // Its ground is only measured at its corners, so its walls go further down than a near building's.
            var kit = Landmarks.Kit()
            building(&kit, b, ring: ring, gmin: low - 1, gmax: high, hash: hash(c), look: look)
            cells[key, default: (Landmarks.Kit(), Landmarks.Kit())].kit.append(kit, matrix_identity_float4x4)
            cells[key, default: (Landmarks.Kit(), Landmarks.Kit())].far.append(kit, matrix_identity_float4x4)
            occlude(Standing(building: b, ring: ring, centre: c, low: low, high: high, base: nil), key, low + b.height - 1)
        }
        for (key, cell) in cells { add(cell.kit, cell.far, (SIMD2(Float(key.x), Float(key.y)) + SIMD2(repeating: 0.5)) * Landmarks.Built.fineSize) }
        if LaunchFlags.perf { print("[city] \(near.count) blocks of backdrop in \(cells.count) cells") }
    }
}
