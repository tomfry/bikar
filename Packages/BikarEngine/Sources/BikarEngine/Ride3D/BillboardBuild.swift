import Foundation
import simd
import BikarCore
import BikarModelKit

/// A map's billboards (props.json's `billboard`: AGENTS.md, "Billboards"), built where a copy stands: the picture on
/// its face (a texture slot of its own, `billboards/<file>`, so the picture is the map's file), in a frame, on its
/// mount: a stand's legs from the ground, or flat on the wall or bridge face behind it. A picture the placement doesn't
/// name is one of the map's `billboards/` pictures, chosen by where the board stands, so a picture dropped into the
/// folder comes up on the boards. Lit boards glow (a backlit poster, a screen) and have lamps over them.
enum BillboardBuild {
    /// The picture a board shows: its own, or one of `pictures` (the map's, in order, with their shapes) by where it
    /// stands, from those nearest the board's own shape (a wide board takes a wide picture); nil if the map has none.
    static func picture(_ b: MapProps.Billboard, at p: SIMD2<Float>, placement: Int, pictures: [(name: String, aspect: Float)]) -> (name: String, aspect: Float?)? {
        if let image = b.image { return (image, pictures.first { $0.name == image }?.aspect) }
        guard !pictures.isEmpty else { return nil }
        let want = Float(b.size.x / b.size.y)
        func off(_ a: Float) -> Float { abs(log(max(a, 0.01) / want)) }
        let best = pictures.map { off($0.aspect) }.min()!
        let fit = pictures.filter { off($0.aspect) <= best + 0.2 }
        var h: UInt64 = 1469598103934665603
        for v in [Int64((p.x * 4).rounded()), Int64((p.y * 4).rounded()), Int64(placement)] {
            h = (h ^ UInt64(bitPattern: v)) &* 1099511628211
        }
        let pick = fit[Int(h % UInt64(fit.count))]
        return (pick.name, pick.aspect)
    }

    /// One board into `sink`: its origin `t` (on the ground under the middle of its face, its front, −z, the way the
    /// picture faces), the picture's bottom `lift` metres up.
    static func add(_ b: MapProps.Billboard, picture: String?, aspect: Float? = nil, _ t: simd_float4x4, lift: Float, into sink: inout ModelLibrary.Sink) {
        let w = Float(b.size.x), h = Float(b.size.y)
        let y0 = lift, y1 = lift + h
        let depth: Float = b.mount == .stand ? 0.32 : 0.14
        let zf = -depth / 2 - 0.012, zb = depth / 2 + 0.012
        let frame = Atmosphere.lin(0x2A2D33), back = Atmosphere.lin(0x3A3D44), steel = Atmosphere.lin(0x4A4E56)
        var solid = MeshData()
        // The frame: a box round the picture, a little bigger than it.
        let border: Float = min(0.18, max(0.06, h * 0.03))
        solid.box(SIMD3(0, y0 - border, 0), SIMD3(w + 2 * border, h + 2 * border, depth), frame, top: frame)
        if b.sides == 1 { solid.panel(SIMD3(-w / 2, y0, zb), SIMD3(w / 2, y0, zb), SIMD3(-w / 2, y1, zb), SIMD3(w / 2, y1, zb), back) }
        // The mount: a stand's legs from the ground (one under a narrow board, two under a wide one) and a ledge along
        // its foot; a wall's or a bridge's board needs nothing more.
        if b.mount == .stand && y0 > 0.05 {
            let legs: [Float] = w < 3.2 ? [0] : [-w * 0.3, w * 0.3]
            let leg: Float = min(0.5, max(0.2, w * 0.05))
            for x in legs { solid.box(SIMD3(x, -0.5, b.sides == 2 ? 0 : depth * 0.2), SIMD3(leg, y0 + 0.5, leg), steel) }
            if y0 > 1.5 { solid.box(SIMD3(0, y0 - border - 0.06, b.sides == 2 ? 0 : depth / 2 + 0.25), SIMD3(w, 0.06, 0.5), steel) }
        }
        sink.props.append(solid, t)
        // The picture, on the front (and the back for two sides), in its own texture slot; a plain pale face if the
        // map has no picture for it.
        var face = MeshData()
        // A picture of another shape fills the board and is cropped evenly, never stretched.
        var u0: Float = 0, u1: Float = 1, v0: Float = 0, v1: Float = 1
        if let aspect, aspect > 0 {
            let want = w / h
            if aspect > want { let k = want / aspect; u0 = (1 - k) / 2; u1 = 1 - u0 } else { let k = aspect / want; v0 = (1 - k) / 2; v1 = 1 - v0 }
        }
        // Each face reads left to right seen from its own side. Looking at the front (from −z, towards +z) your right is
        // −x, so the picture's left edge (u0) is at +x; from behind, your right is +x. (The wrong way round, a board
        // shows its picture's mirror image, its words back to front.)
        func quad(_ z: Float, front: Bool) {
            let l: Float = front ? w / 2 : -w / 2, r: Float = -l
            let c = SIMD3<Float>(repeating: 1)
            let bl = face.vertex(SIMD3(l, y0, z), c, uv: SIMD2(u0, v1)), br = face.vertex(SIMD3(r, y0, z), c, uv: SIMD2(u1, v1))
            let tl = face.vertex(SIMD3(l, y1, z), c, uv: SIMD2(u0, v0)), tr = face.vertex(SIMD3(r, y1, z), c, uv: SIMD2(u1, v0))
            face.quad(bl, br, tl, tr)
        }
        quad(zf, front: true)
        if b.sides == 2 { quad(zb, front: false) }
        if let picture {
            sink.textured[ModelLibrary.Sink.key(MapTextures.billboardPrefix + picture, glow: b.lit), default: MeshData()].append(face, t)
        } else {
            var blank = MeshData()
            blank.append(face)
            let pale = Atmosphere.lin(0xE8E4DA)
            for i in blank.colors.indices { blank.colors[i] = SIMD4(pale, 1) }
            sink.props.append(blank, t)
        }
        // A lit board's lamps: arms over its face, each lamp a glow and a halo at night.
        if b.lit {
            let n = max(1, Int((w / 2.4).rounded()))
            for k in 0..<n {
                let x = -w / 2 + w * (Float(k) + 0.5) / Float(n)
                var arm = MeshData()
                arm.beam(SIMD3(x, y1 + border, zf + 0.02), SIMD3(x, y1 + border + 0.35, zf - 0.7), width: 0.06, steel)
                sink.props.append(arm, t)
                var lamp = MeshData()
                lamp.box(SIMD3(x, y1 + border + 0.25, zf - 0.75), SIMD3(0.5, 0.12, 0.22), Atmosphere.lin(0xFFF1D0, 1.4))
                sink.glow.append(lamp, t)
                let p = t * SIMD4(x, y1 + border + 0.3, zf - 0.75, 1)
                Landmarks.halo(&sink.halos, SIMD3(p.x, p.y, p.z), Atmosphere.lin(0xFFE2B0, 1.2), size: 0.6)
            }
        }
    }
}
