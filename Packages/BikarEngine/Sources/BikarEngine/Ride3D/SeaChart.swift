import Metal
import SceneKit
import simd
import BikarCore
import BikarModelKit

/// A map's sea as the water shader reads it (a map whose terrain shapes its own sea bed: shelves, reefs, islets): a
/// texture over the whole of its land and a margin round it whose red is the depth of the water
/// (the square root of depth / 48 m, so the shallows keep their detail; 0 on land) and whose green is how much reef
/// lies under it. With it the one flat sheet of sea is turquoise over the shelf, pale over the sandbars, dark over
/// the reefs and deep blue offshore, and breaks in a line of surf wherever it meets the land. Baked once per world, off
/// the main thread, from the game's own ground.
enum SeaChart {
    static let side = 2048
    static let maxDepth: Float = 48
    /// How far past a lake's edge it's still marked deep (metres): a few texels, so no sand shows at its rim, close to or
    /// in the coarser mips.
    static let lakeMargin: Float = 40

    /// Bakes the chart for a world and hands it to its water (a moment after the ride appears; until then the sea
    /// is its plain deep colour).
    @MainActor static func install(_ world: WorldModel, on water: SCNMaterial) {
        // (Not under Mars's sky, whose sea is its own colour.)
        guard world.hasSeaFloor, !world.plan.isMars, let land = world.terrainBounds, let wl = world.waterLevel else { return }
        let lo = land.lo - SIMD2(repeating: 500), hi = land.hi + SIMD2(repeating: 500)
        let box = MaterialBox(material: water)
        Task.detached(priority: .userInitiated) {
            guard let tex = bake(world, lo: lo, hi: hi, waterLevel: wl) else { return }
            let t = TextureBox(texture: tex)
            await MainActor.run {
                box.material.setValue(SCNMaterialProperty(contents: t.texture), forKey: "wSea")
                box.material.set("wSeaMap", SIMD4(lo.x, lo.y, 1 / (hi.x - lo.x), 1 / (hi.y - lo.y)))
            }
        }
    }

    private struct MaterialBox: @unchecked Sendable { let material: SCNMaterial }
    private struct TextureBox: @unchecked Sendable { let texture: MTLTexture }

    /// Depth and reef for every texel: far out to sea and well inland are settled from the coarse fields, the band
    /// round every shore and islet asks the ground itself, so the surf sits where the water really meets the land.
    static func bake(_ w: WorldModel, lo: SIMD2<Float>, hi: SIMD2<Float>, waterLevel wl: Float) -> MTLTexture? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let n = side
        let t0 = Date()
        var px = [UInt8](repeating: 0, count: n * n * 2)
        let step = (hi - lo) / Float(n)
        // Rows that hold an islet (their shoals stand in deep water, which the fields know nothing of).
        let islets = w.islets, lakes = w.lakes.polys
        px.withUnsafeMutableBufferPointer { buf in
            let base = UncheckedPointer(p: buf.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: n) { j in
                let z = lo.y + (Float(j) + 0.5) * step.y
                let near = islets.filter { abs($0.centre.y - z) < $0.radius * 2 }
                let inland = lakes.filter { z > $0.lo.y - lakeMargin && z < $0.hi.y + lakeMargin }
                for i in 0..<n {
                    let x = lo.x + (Float(i) + 0.5) * step.x
                    let p = SIMD2(x, z)
                    let f = w.fields.sample(p)
                    var depth: Float = 0, reef: Float = 0
                    let byIslet = near.contains { abs($0.centre.x - x) < $0.radius * 2 }
                    if f.shore > 60, !byIslet {
                        // Land, but for its lakes: their water reads this chart too, and reads shallow as a sandbar, so
                        // they're deep to past their edges (their own shores are LakeShore's).
                        depth = inland.contains { $0.inBounds(p, margin: lakeMargin) && $0.signedDistance(p) < lakeMargin } ? maxDepth : 0
                    } else if f.shore < -120, f.seaBed < -maxDepth * 0.8, !byIslet {
                        depth = maxDepth
                    } else {
                        depth = min(max(wl - w.ground(x, z).h, 0), maxDepth)
                        if depth > 0, depth < 12 { reef = w.reef(p, offshore: -f.shore) }
                    }
                    let o = (j * n + i) * 2
                    base.p[o] = UInt8((depth / maxDepth).squareRoot() * 255)
                    base.p[o + 1] = UInt8(min(max(reef, 0), 1) * 255)
                }
            }
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: n, height: n, mipmapped: true)
        d.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: px, bytesPerRow: n * 2)
        var level = px, size = n, mip = 1
        while size > 1 {
            let half = size / 2
            var next = [UInt8](repeating: 0, count: half * half * 2)
            for y in 0..<half {
                for x in 0..<half {
                    let r0 = ((2 * y) * size + 2 * x) * 2, r1 = ((2 * y + 1) * size + 2 * x) * 2
                    for c in 0..<2 {
                        next[(y * half + x) * 2 + c] = UInt8((Int(level[r0 + c]) + Int(level[r0 + 2 + c]) + Int(level[r1 + c]) + Int(level[r1 + 2 + c])) / 4)
                    }
                }
            }
            tex.replace(region: MTLRegionMake2D(0, 0, half, half), mipmapLevel: mip, withBytes: next, bytesPerRow: half * 2)
            level = next; size = half; mip += 1
        }
        if LaunchFlags.perf { print(String(format: "[perf] sea chart %d² baked in %.2f s", n, Date().timeIntervalSince(t0))) }
        return tex
    }

    private struct UncheckedPointer: @unchecked Sendable { let p: UnsafeMutablePointer<UInt8> }
}
