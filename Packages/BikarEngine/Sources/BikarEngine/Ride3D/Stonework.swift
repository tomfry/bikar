import simd
import BikarModelKit

/// What the roadside builds of stone in plain faces (a viaduct; a field wall lays its own, `RouteDressing.wall`) drawn as
/// stone: its courses and joints at their real size, as the houses' walls are (`BuildMat`), over the faces' own colours.
/// No more triangles, and no texture the houses haven't loaded.
enum Stonework {
    /// A viaduct's: dressed blocks, its copings, footways and soffits slabs.
    static let viaduct = BuildMat.uv(wall: .ashlar, roof: .stoneSlab, seed: 0.61)

    /// Builds the vertices added to `m` from `first` on of stone, but any already marked as something else.
    static func lay(_ m: inout MeshData, from first: Int, _ stone: SIMD2<Float>) {
        guard first < m.uvs.count else { return }
        for i in first..<m.uvs.count where m.uvs[i] == .zero { m.uvs[i] = stone }
    }
}
