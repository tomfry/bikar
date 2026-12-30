import SceneKit
import simd
import BikarModelKit

/// A light-trail behind the rider in the Neon Quarter: a translucent ribbon of light from the back wheel that
/// follows the road for a few seconds and fades, drawn additively so it glows without hiding anything.
final class Slipstream: @unchecked Sendable {
    let node = SCNNode()
    private var samples: [(p: SIMD3<Float>, t: Double)] = []
    private var lastBuilt: Double = 0
    private var strength: Float = 0
    private let material: SCNMaterial
    private static let life = 2.6
    private static let height: Float = 0.75  // Neon tail lamp, above the contact line

    init() {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.blendMode = .add
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = true
        m.diffuse.contents = UIColor.white
        material = m
        node.renderingOrder = 30
        node.castsShadow = false
    }

    /// Called every frame on the render thread with the rider's position and heading. `active` is whether the
    /// country wants a trail (it fades in and out over a second or so).
    func update(position: SIMD3<Float>, forward: SIMD3<Float>, active: Bool, speed: Float, now: Double, dt: Float) {
        strength += ((active ? 1 : 0) - strength) * min(1, dt * 1.8)
        if strength < 0.02 {
            if node.geometry != nil { node.geometry = nil }
            samples.removeAll(keepingCapacity: true)
            return
        }
        // The trail starts at the back tyre's contact patch.
        let tail = position - forward * 0.55 + SIMD3(0, 0.02, 0)
        // No light across a replay seek or a jump to a different rider.
        if let last = samples.last, simd_distance_squared(last.p, tail) > 144 {
            samples.removeAll(keepingCapacity: true)
        }
        samples.removeAll { now - $0.t > Self.life }
        if speed > 0.1, samples.last.map({ simd_distance_squared($0.p, tail) > 0.35 * 0.35 }) ?? true {
            samples.append((tail, now))
        }
        guard samples.count >= 2 else {
            if node.geometry != nil { node.geometry = nil }
            return
        }
        guard now - lastBuilt >= 1.0 / 30 - 1e-6 else { return }
        lastBuilt = now
        node.geometry = build(now: now, head: tail, sprint: min(1, max(0, (speed - 3) / 11)))
    }

    private func build(now: Double, head: SIMD3<Float>, sprint: Float) -> SCNGeometry? {
        // A bright contact line and a translucent, violet-tipped wake
        // share one draw. Read the recorded path in place, including an
        // interpolated tip only if the wheel has moved since the last sample.
        let tip = samples.last.map { simd_distance_squared(head, $0.p) > 0.0001 } ?? false
        let n = samples.count + (tip ? 1 : 0)
        var positions: [SIMD3<Float>] = []
        var colors: [SIMD4<Float>] = []
        var indices: [UInt32] = []
        let rows = 4
        positions.reserveCapacity(n * rows)
        colors.reserveCapacity(n * rows)
        indices.reserveCapacity((n - 1) * (rows - 1) * 6)
        for i in 0..<n {
            let (p, time) = i < samples.count ? samples[i] : (head, now)
            let life = max(0, 1 - Float(now - time) / Float(Self.life))
            let a = life * life * strength
            // A thin line at lamp height pulls out into a long taper at speed.
            let h = Self.height * (0.36 + 0.64 * life)
            let edge = sprint * a * life
            positions.append(p)
            positions.append(p + SIMD3(0, 0.12 * h, 0))
            positions.append(p + SIMD3(0, h - 0.052 * life, 0))
            positions.append(p + SIMD3(0, h, 0))
            colors.append(SIMD4(0.32 * a, 1.32 * a, 1.60 * a, 1))
            colors.append(SIMD4(0.06 * a, 0.55 * a, 0.72 * a, 1))
            colors.append(SIMD4(0.14 * a, 0.05 * a, 0.30 * a, 1))
            colors.append(SIMD4(0.18 * a + 0.35 * edge, 0.05 * a + 0.95 * edge, 0.34 * a + 1.15 * edge, 1))
            if i > 0 {
                for j in 0..<(rows - 1) {
                    let k = UInt32((i - 1) * rows + j)
                    indices.append(k)
                    indices.append(k + UInt32(rows))
                    indices.append(k + 1)
                    indices.append(k + 1)
                    indices.append(k + UInt32(rows))
                    indices.append(k + UInt32(rows) + 1)
                }
            }
        }
        let v = positions.withUnsafeBufferPointer { Data(buffer: $0) }
        let col = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let idx = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let sources = [
            SCNGeometrySource(data: v, semantic: .vertex, vectorCount: positions.count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride),
            SCNGeometrySource(data: col, semantic: .color, vectorCount: colors.count, usesFloatComponents: true,
                              componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride),
        ]
        let element = SCNGeometryElement(data: idx, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: sources, elements: [element])
        g.materials = [material]
        return g
    }
}
