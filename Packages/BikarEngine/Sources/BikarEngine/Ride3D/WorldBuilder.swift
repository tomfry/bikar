import SceneKit
import UIKit
import simd
import BikarModelKit

/// Accumulates triangles, then turns them into an SCNGeometry.
public struct MeshBuilder {
    public init() {
        
    }

    private(set) var positions: [SCNVector3] = []
    private var uvs: [CGPoint] = []
    private var colors: [SIMD4<Float>] = []
    private var indices: [UInt32] = []

    var vertexCount: UInt32 { UInt32(positions.count) }

    @discardableResult
    public mutating func vertex(_ p: SIMD3<Float>, uv: CGPoint = .zero, color: SIMD4<Float> = .one) -> UInt32 {
        positions.append(SCNVector3(p.x, p.y, p.z))
        uvs.append(uv)
        colors.append(color)
        return UInt32(positions.count - 1)
    }

    mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) { indices += [a, b, c] }

    public mutating func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
        indices += [a, b, c, b, d, c]
    }

    public func geometry(_ material: SCNMaterial, colored: Bool = false, textured: Bool = false) -> SCNGeometry? {
        guard !indices.isEmpty else { return nil }
        var sources = [SCNGeometrySource(vertices: positions)]
        if textured { sources.append(SCNGeometrySource(textureCoordinates: uvs)) }
        if colored {
            let data = colors.withUnsafeBufferPointer { Data(buffer: $0) }
            sources.append(SCNGeometrySource(data: data, semantic: .color, vectorCount: colors.count,
                                             usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
                                             dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride))
        }
        let g = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        g.materials = [material]
        return g
    }
}

@MainActor
public enum Materials {
    public static func unlit(_ contents: Any, doubleSided: Bool = true, repeatTexture: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = contents
        m.isDoubleSided = doubleSided
        if repeatTexture {
            m.diffuse.wrapS = .repeat
            m.diffuse.wrapT = .repeat
            m.diffuse.mipFilter = .linear
            m.diffuse.maxAnisotropy = 8
        }
        return m
    }

    public static func glow(_ color: UIColor) -> SCNMaterial {
        let m = unlit(color)
        m.emission.contents = color
        return m
    }

    static func lit(_ color: UIColor, emission: CGFloat = 0.18) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = color
        m.emission.contents = color
        m.emission.intensity = emission
        return m
    }
}

/// Helpers shared by the course diorama.
@MainActor
public enum WorldBuilder {
    /// SceneKit reads vertex colours as linear light, so convert from sRGB or neon turns pastel.
    public static func linear(_ color: UIColor, _ scale: Float = 1) -> SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func f(_ x: CGFloat) -> Float { Float(x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)) * scale }
        return SIMD4(f(r), f(g), f(b), Float(a))
    }
}
