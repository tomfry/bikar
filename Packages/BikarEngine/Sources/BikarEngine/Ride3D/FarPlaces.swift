import SceneKit
import simd

/// The lakes, on the graphics levels whose fog closes short of the far plane (`GraphicsProfile.fogEnd`), where the ground
/// isn't drawn past it. The fog has taken all the colour of a mountain's lake out there, but against the sky it would
/// still show, as a pale disc hanging in the air, so past the fog's end it's hidden.
@MainActor
final class FarPlaces {
    /// What a lake's node is called.
    nonisolated static let name = "#lake"

    private let places: [(node: SCNNode, lo: SIMD2<Float>, hi: SIMD2<Float>)]
    private let end: Float

    /// The nodes called `name` in `root`; nil where the fog never closes, or there are none.
    init?(_ root: SCNNode, fogEnd: Float) {
        guard fogEnd > 0 else { return nil }
        end = fogEnd
        places = root.childNodes(passingTest: { n, _ in n.name == Self.name }).map { n in
            let box = n.boundingBox
            let a = n.simdConvertPosition(SIMD3<Float>(box.min), to: nil), b = n.simdConvertPosition(SIMD3<Float>(box.max), to: nil)
            return (n, SIMD2(min(a.x, b.x), min(a.z, b.z)), SIMD2(max(a.x, b.x), max(a.z, b.z)))
        }
        if places.isEmpty { return nil }
    }

    func update(camera: SIMD3<Float>) {
        let c = SIMD2(camera.x, camera.z)
        for p in places {
            let hidden = simd_distance(c, simd_clamp(c, p.lo, p.hi)) > end
            if p.node.isHidden != hidden { p.node.isHidden = hidden }
        }
    }
}
