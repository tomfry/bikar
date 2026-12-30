import Foundation
import ModelIO
import simd
#if canImport(Bikar)
@testable import Bikar
@testable import BikarModelKit
#else
import BikarModelKit
#endif

/// The Blender-made models read from their USDZ (through ModelIO, each material's colour on its faces, the emissive
/// ones glowing): what Bikar Models shows of a USDZ, and what `ModelParityTests` and `ModelExport` (which compile this
/// file too) check the files against and convert them from. The app itself reads only OBJ (`ModelLibrary`; the rider
/// still reads its USDZ).
extension ModelAsset {
    struct Meshes: Sendable {
        var props = MeshData()
        var glow = MeshData()
        /// The same faces by the name of their material ("shirt", "skin", "paint"…), lit ones included, for
        /// models whose colours change from one to the next.
        var parts: [String: MeshData] = [:]

        /// The painted faces with the named parts in other colours (linear): a car resprayed, a person given
        /// their own shirt and skin. Parts not named keep the model's colour.
        func painted(_ colours: [String: SIMD3<Float>]) -> MeshData {
            guard !colours.isEmpty else { return props }
            var out = MeshData()
            for (name, part) in parts.sorted(by: { $0.key < $1.key }) where !lit.contains(name) {
                var part = part
                if let c = colours[name] { part.colors = part.colors.map { SIMD4(c, $0.w) } }
                out.append(part)
            }
            return out
        }

        /// The names of the parts that glow.
        var lit: Set<String> = []
    }

    /// (`leavingOut`: the parts not to read, by name.)
    static func load(_ url: URL, leavingOut: (String) -> Bool = { _ in false }) -> Meshes? {
        let asset = MDLAsset(url: url)
        let zUp = asset.upAxis.z > 0.5
        var out = Meshes()
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) {
            guard !leavingOut(mesh.name.isEmpty ? mesh.parent?.name ?? "" : mesh.name) else { continue }
            guard let pos = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { continue }
            let t = MDLTransform.globalTransform(with: mesh, atTime: 0)
            let points = (0..<mesh.vertexCount).map { i -> SIMD3<Float> in
                let f = pos.dataStart.advanced(by: i * pos.stride).assumingMemoryBound(to: Float.self)
                let p = t * SIMD4(f[0], f[1], f[2], 1)
                return zUp ? SIMD3(p.x, p.z, -p.y) : SIMD3(p.x, p.y, p.z)
            }
            for case let sub as MDLSubmesh in mesh.submeshes ?? [] where sub.geometryType == .triangles {
                let lit = colour(sub.material, .emission)
                let glows = simd_reduce_max(lit) > 0.001
                let c = glows ? lit : colour(sub.material, .baseColor)
                let buffer = sub.indexBuffer(asIndexType: .uInt32)
                let raw = buffer.map().bytes.assumingMemoryBound(to: UInt32.self)
                // Only the vertices this material's faces use, so each carries one colour.
                var copies: [UInt32: UInt32] = [:]
                func add(to m: inout MeshData) {
                    for k in 0..<sub.indexCount {
                        let i = raw[k]
                        guard Int(i) < points.count else { continue }
                        if let j = copies[i] { m.indices.append(j); continue }
                        let j = m.vertex(points[Int(i)], c)
                        copies[i] = j
                        m.indices.append(j)
                    }
                    m.indices.removeLast(m.indices.count % 3)
                }
                if glows { add(to: &out.glow) } else { add(to: &out.props) }
                let name = sub.material?.name ?? mesh.name
                copies = [:]
                add(to: &out.parts[name, default: MeshData()])
                if glows { out.lit.insert(name) }
            }
        }
        return out.props.isEmpty && out.glow.isEmpty ? nil : out
    }

    private static func colour(_ material: MDLMaterial?, _ semantic: MDLMaterialSemantic) -> SIMD3<Float> {
        guard let p = material?.property(with: semantic) else { return .zero }
        switch p.type {
        case .float3, .color: return p.float3Value
        case .float4: return SIMD3(p.float4Value.x, p.float4Value.y, p.float4Value.z)
        case .float: return SIMD3(repeating: p.floatValue)
        default: return .zero
        }
    }
}
