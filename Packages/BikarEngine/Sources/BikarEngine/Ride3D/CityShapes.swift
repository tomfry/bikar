import Foundation
import simd
import BikarCore
import BikarModelKit

/// Shapes the city's generators and the roadside build from: patches laid on the ground, walls with the window atlas,
/// roofs, discs and turned forms, camera-facing glows, a flag that flies; and the city's trees from their kinds.
extension Landmarks {
    private static func shapeColour(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    static func halo(_ m: inout MeshData, _ p: SIMD3<Float>, _ color: SIMD3<Float>, size: Float) {
        let a = m.vertex(p, color, uv: SIMD2(0, 0), alpha: size / 10)
        let b = m.vertex(p, color, uv: SIMD2(1, 0), alpha: size / 10)
        let cc = m.vertex(p, color, uv: SIMD2(0, 1), alpha: size / 10)
        let d = m.vertex(p, color, uv: SIMD2(1, 1), alpha: size / 10)
        m.quad(a, b, cc, d)
    }

    /// A flat-coloured patch (lawn, paving, gravel) laid over the ground in cells, lifted clear of the terrain.
    static func patch(_ m: inout MeshData, _ g: Ground, x0: Float, z0: Float, x1: Float, z1: Float, step: Float = 8, lift: Float = 0.25,
                      _ col: SIMD3<Float>, shade: Float = 0) {
        let nx = max(Int(((x1 - x0) / step).rounded(.up)), 1), nz = max(Int(((z1 - z0) / step).rounded(.up)), 1)
        func p(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let x = x0 + (x1 - x0) * Float(i) / Float(nx), z = z0 + (z1 - z0) * Float(j) / Float(nz)
            return SIMD3(x, g(x, z) + lift, z)
        }
        for i in 0..<nx {
            for j in 0..<nz {
                let k = 1 + shade * (Float((i * 7 + j * 3) % 5) / 4 - 0.5)
                m.panel(p(i, j), p(i + 1, j), p(i, j + 1), p(i + 1, j + 1), col * k)
            }
        }
    }

    /// Keep mullions out of corners. An integral number of bays also keeps
    /// the geometry of terrace piers aligned with the window texture.
    static func facadeBays(_ length: Float, spacing: Float) -> Float {
        max(1, (length / max(spacing, 0.1)).rounded())
    }

    /// The walls of a box with the facade atlas on them (no top), standing on `base`.
    static func facade(_ m: inout MeshData, _ base: SIMD3<Float>, _ size: SIMD3<Float>, yaw: Float = 0, tint: SIMD3<Float>,
                       cell: Float = 2.2, floor: Float = 3.0, seed: Int = 0) {
        let cs = cos(yaw), sn = sin(yaw)
        func p(_ x: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * cs + z * sn, 0, -x * sn + z * cs) }
        let hx = size.x / 2, hz = size.z / 2, h = size.y
        let corners = [p(-hx, -hz), p(hx, -hz), p(hx, hz), p(-hx, hz)]
        let lengths = [size.x, size.z, size.x, size.z]
        let n = Float(RetroTextures.windowCells)
        var u = Float(seed % 16) / 16
        let v0 = Float((seed / 16) % 16) / 16
        let vb = v0 + facadeBays(h, spacing: floor) / n
        let top = SIMD3<Float>(0, h, 0)
        for k in 0..<4 {
            let a = corners[k], b = corners[(k + 1) % 4]
            let du = facadeBays(lengths[k], spacing: cell) / n
            let i0 = m.vertex(a, tint, uv: SIMD2(u, vb)), i1 = m.vertex(b, tint, uv: SIMD2(u + du, vb))
            let i2 = m.vertex(a + top, tint, uv: SIMD2(u, v0)), i3 = m.vertex(b + top, tint, uv: SIMD2(u + du, v0))
            m.quad(i0, i1, i2, i3)
            u += du
        }
    }

    /// A hipped roof over a w × d footprint whose eaves are at `base.y`.
    static func hipRoof(_ m: inout MeshData, _ base: SIMD3<Float>, w: Float, d: Float, rise: Float, yaw: Float = 0, _ col: SIMD3<Float>) {
        let cs = cos(yaw), sn = sin(yaw)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        let hx = w / 2, hz = d / 2
        let a = p(-hx, 0, -hz), b = p(hx, 0, -hz), cc = p(hx, 0, hz), dd = p(-hx, 0, hz)
        let ia = m.vertex(a, col), ib = m.vertex(b, col), ic = m.vertex(cc, col), id = m.vertex(dd, col)
        if hx >= hz {
            let r = hx - hz
            let r1 = m.vertex(p(-r, rise, 0), col), r2 = m.vertex(p(r, rise, 0), col)
            let s1 = m.vertex(p(-r, rise, 0), col * 0.92), s2 = m.vertex(p(r, rise, 0), col * 0.92)
            let ja = m.vertex(a, col * 0.92), jb = m.vertex(b, col * 0.92), jc = m.vertex(cc, col * 0.92), jd = m.vertex(dd, col * 0.92)
            m.quad(ia, ib, r1, r2)
            m.quad(id, ic, r1, r2)
            m.tri(ja, jd, s1)
            m.tri(jb, jc, s2)
        } else {
            let r = hz - hx
            let r1 = m.vertex(p(0, rise, -r), col), r2 = m.vertex(p(0, rise, r), col)
            let s1 = m.vertex(p(0, rise, -r), col * 0.92), s2 = m.vertex(p(0, rise, r), col * 0.92)
            let ja = m.vertex(a, col * 0.92), jb = m.vertex(b, col * 0.92), jc = m.vertex(cc, col * 0.92), jd = m.vertex(dd, col * 0.92)
            m.quad(ia, id, r1, r2)
            m.quad(ib, ic, r1, r2)
            m.tri(ja, jb, s1)
            m.tri(jd, jc, s2)
        }
    }

    /// Merlons along a wall top from `a` to `b`.
    static func battlements(_ m: inout MeshData, _ a: SIMD3<Float>, _ b: SIMD3<Float>, merlon: Float = 1.1, height: Float = 1.0,
                            thick: Float = 0.8, _ col: SIMD3<Float>) {
        let l = simd_distance(a, b)
        guard l > merlon else { return }
        let n = max(Int(l / (merlon * 2)), 1)
        let d = b - a
        let yaw = yawFacing(simd_normalize(SIMD2(d.x, d.z)))
        for i in 0..<n {
            let t = (Float(i) + 0.5) / Float(n)
            m.box(a + d * t, SIMD3(thick, height, merlon), yaw: yaw, col)
        }
    }

    /// A surface of revolution through (radius, height) rings, coloured per quad.
    static func lathe(_ m: inout MeshData, _ base: SIMD3<Float>, _ rings: [SIMD2<Float>], sides: Int, twist: Float = 0,
                      color: (Int, Int) -> SIMD3<Float>) {
        for j in 0..<(rings.count - 1) {
            let r0 = rings[j].x, y0 = rings[j].y, r1 = rings[j + 1].x, y1 = rings[j + 1].y
            for i in 0..<sides {
                let a0 = Float(i) / Float(sides) * 2 * .pi + twist, a1 = Float(i + 1) / Float(sides) * 2 * .pi + twist
                let col = color(i, j)
                let ia = m.vertex(base + SIMD3(cos(a0) * r0, y0, sin(a0) * r0), col)
                let ib = m.vertex(base + SIMD3(cos(a1) * r0, y0, sin(a1) * r0), col)
                let ic = m.vertex(base + SIMD3(cos(a0) * r1, y1, sin(a0) * r1), col)
                let id = m.vertex(base + SIMD3(cos(a1) * r1, y1, sin(a1) * r1), col)
                m.quad(ia, ib, ic, id)
            }
        }
    }

    /// A flat disc (fan), e.g. a clock face or a pool's water, facing up (or along `normal`'s plane).
    static func disc(_ m: inout MeshData, _ centre: SIMD3<Float>, radius: Float, sides: Int = 16, u: SIMD3<Float> = SIMD3(1, 0, 0),
                     v: SIMD3<Float> = SIMD3(0, 0, 1), _ col: SIMD3<Float>) {
        let ci = m.vertex(centre, col)
        var ring: [UInt32] = []
        for i in 0...sides {
            let a = Float(i) / Float(sides) * 2 * .pi
            ring.append(m.vertex(centre + (u * cos(a) + v * sin(a)) * radius, col))
        }
        for i in 0..<sides { m.tri(ci, ring[i], ring[i + 1]) }
    }

    /// The way flags fly (a steady westerly).
    static let wind = simd_normalize(SIMD3<Float>(0.85, 0, -0.35))

    /// A big plane tree on the swaying (animated) mesh.
    static func planeTree(_ animated: inout MeshData, _ p: SIMD3<Float>, scale: Float, near: Bool, phase: Float) {
        planeTree(&animated, p, scale: scale, detail: near ? .near : .far, phase: phase)
    }

    static func planeTree(_ animated: inout MeshData, _ p: SIMD3<Float>, scale: Float, detail: PropKit.Detail, phase: Float) {
        // (Its kind's own model unless another of its forms stands here.)
        let form = TreeForms.pick(TreeForms.of("broadleaf-tree"), TreeForms.roll(SIMD2(p.x, p.z)))
        let mesh = form == "broadleaf-tree" ? nil : CityTrees.model(form)?.mesh(detail)
        streetTree(&animated, p, mesh ?? PropKit.library.mesh(.oak, detail), phase: phase, up: scale, out: scale, tint: .one)
    }

    /// A real city's tree at its real size: `height` to the top of the crown and `spread` from the trunk to the
    /// crown's edge, in metres, as the city's kit draws its kind (`CityData.Tree.kind`) at that height (`CityTrees`). The
    /// model is stretched to both, within what still looks like that kind of tree (its trunk widens with its crown).
    static func cityTree(_ animated: inout MeshData, _ p: SIMD3<Float>, kind: Int, height: Float, spread: Float,
                         detail: PropKit.Detail, phase: Float, look: CityLook) {
        guard let (model, tint) = CityTrees.pick(kind, height: height, look, roll: TreeForms.roll(SIMD2(p.x, p.z))) else { return }
        let up = height / model.height
        let out = spread > 0 ? min(max(spread / model.radius, up * 0.7), up * 1.4) : up
        streetTree(&animated, p, model.mesh(detail), phase: phase, up: up, out: out, tint: tint)
    }

    /// Keep the surveyed foot, height and maximum reach. Break up avenues
    /// of identical crowns, using the same variation at every detail level.
    private static func streetTree(_ mesh: inout MeshData, _ p: SIMD3<Float>, _ tree: MeshData, phase: Float, up: Float, out: Float, tint: SIMD3<Float>) {
        let seed = Int(phase * 997)
        let width = Float(seed % 17) / 16
        let warm = Float(seed % 13) / 12
        let shade = 0.81 + Float(seed % 11) * 0.025
        let colour = SIMD3<Float>(0.90 + 0.26 * warm, 0.97, 1.05 - 0.23 * warm) * shade
        let scale = SIMD3(out * (0.82 + 0.18 * width), up, out * (1 - 0.12 * width))
        // The kit's tint and the warmth are the leaves': the bark is only a little lighter or darker from tree to tree.
        let leaf = tint * colour, bark = CityTrees.barkShade(shade)
        let first = mesh.colors.count
        // None stands dead straight: most up to three degrees off, about its foot, and one in five up to six.
        let off = TreeForms.again(phase) * 2 * .pi, tilt = TreeForms.again(phase + 0.5) * (seed % 5 == 0 ? 6 : 3) * .pi / 180
        var t = simd_float4x4(simd_quatf(angle: tilt, axis: SIMD3(cos(off), 0, sin(off)))) * .place(.zero, yaw: phase * 6.28, scale: scale)
        t.columns.3 = SIMD4(p, 1)
        mesh.append(tree, t, tint: leaf, phase: phase)
        for i in tree.uvs.indices where !CityTrees.isLeaf(tree.uvs[i]) {
            let c = tree.colors[i]
            mesh.colors[first + i] = SIMD4(c.x * bark, c.y * bark, c.z * bark, c.w)
        }
    }
}
