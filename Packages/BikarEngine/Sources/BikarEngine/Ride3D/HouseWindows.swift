import Foundation
import simd
import BikarModelKit

/// A house's windows, drawn. The house models' window faces each carry one point of the window texture (every corner
/// the same texture coordinate), so as they come a window is a flat pane of one colour: yellow, when it's lit. This
/// gives each of those faces a whole drawn window from the same texture instead (`RetroTextures.windowAtlas`: its
/// frame, the sash's glazing bars, the sky in the glass, a blind or curtains on some), one of the texture's 256 picked
/// by where the window is, so a street's windows differ and the same window is always the same. At night the windows
/// that glow are the lit texture's (`windowLit`, about a third of them, in its warm and cool colours) rather than every
/// one.
extension MeshData {
    /// The texture coordinate the house models give every corner of a window face.
    static let flatWindow = SIMD2<Float>(0.97, 0.97)

    /// Lays a whole drawn window over each face whose corners all carry `flatWindow`. A window is a rectangle standing
    /// in a wall, in two triangles; each has three of its corners, so each alone gives the window's extent across the
    /// wall and up it, and both come to the same answer for the corners they share.
    mutating func glazeFlatWindows() {
        guard uvs.count == positions.count else { return }
        func flat(_ i: Int) -> Bool { simd_distance_squared(uvs[i], Self.flatWindow) < 1e-6 }
        var laid = [SIMD2<Float>?](repeating: nil, count: uvs.count)
        let warmCells = RetroTextures.windowLitCells.filter { $0.tone != 3 && $0.tone != 4 }
        let cells = Float(RetroTextures.windowCells)
        var k = 0
        while k + 2 < indices.count {
            defer { k += 3 }
            let ia = Int(indices[k]), ib = Int(indices[k + 1]), ic = Int(indices[k + 2])
            guard flat(ia), flat(ib), flat(ic) else { continue }
            let a = positions[ia], b = positions[ib], c = positions[ic]
            let n = simd_cross(b - a, c - a)
            // Across the wall: level, at right angles to the way the window faces.
            var across = SIMD3<Float>(n.z, 0, -n.x)
            guard simd_length_squared(across) > 1e-10 else { continue }   // lying flat: a rooflight keeps its pane
            across = simd_normalize(across)
            let ts = [a, b, c].map { simd_dot($0, across) }, ys = [a.y, b.y, c.y]
            let t0 = ts.min()!, t1 = ts.max()!, y0 = ys.min()!, y1 = ys.max()!
            guard t1 - t0 > 0.05, y1 - y0 > 0.05 else { continue }
            // Which of the texture's windows: by where this one's middle is, to the nearest 10 cm.
            // (Houses are built on whole centimetres, so a middle often lies exactly half way between two steps of
            // 10 cm, where the last bit of a float would pick the step: the steps are set a little off those.)
            // (The middle of the triangle's longest side: the rectangle's diagonal, which its two triangles share.)
            let sides = [(a, b), (b, c), (c, a)].max { simd_distance_squared($0.0, $0.1) < simd_distance_squared($1.0, $1.1) }!
            let mid = (sides.0 + sides.1) / 2
            var h = UInt32(bitPattern: Int32(((mid.x + 0.0137) * 10).rounded())) &* 73_856_093
            h ^= UInt32(bitPattern: Int32(((mid.y + 0.0137) * 10).rounded())) &* 19_349_663
            h ^= UInt32(bitPattern: Int32(((mid.z + 0.0137) * 10).rounded())) &* 83_492_791
            h ^= h >> 13
            // A home's windows are lit more often than an office's: three in four take one of the texture's lit windows
            // (in a warm colour: its first three and its last), the rest any of them, a third of which are lit too.
            var cell = SIMD2(Float(h % 16), Float((h >> 8) % 16))
            if (h >> 16) % 100 < 75, !warmCells.isEmpty {
                let w = warmCells[Int((h >> 4) % UInt32(warmCells.count))]
                cell = SIMD2(Float(w.i), Float(w.j))
            }
            // The window in its cell of the texture (32 texels a cell): its frame's outer edge, without the lintel and
            // the sill, which belong to a wall the texture draws and a house builds for itself.
            let lo = (cell + SIMD2<Float>(3.5, 4.5) / 32) / cells, hi = (cell + SIMD2<Float>(28.5, 28.5) / 32) / cells
            for (i, p) in [(ia, a), (ib, b), (ic, c)] {
                let u = (simd_dot(p, across) - t0) / (t1 - t0), v = (y1 - p.y) / (y1 - y0)
                laid[i] = SIMD2(lo.x + (hi.x - lo.x) * u, lo.y + (hi.y - lo.y) * v)
            }
        }
        // The flat pane has a colour of its own (a warm yellow, lit or not); the drawn window has its own glass, so its
        // face is left white for the texture to show as drawn.
        let tinted = colors.count == positions.count
        for (i, uv) in laid.enumerated() {
            guard let uv else { continue }
            uvs[i] = uv
            if tinted { colors[i] = SIMD4(1, 1, 1, colors[i].w) }
        }
    }
}
