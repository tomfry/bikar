import SceneKit
import Testing
import simd
@testable import BikarEngine
@testable import BikarModelKit

/// A city's streets in full are kept squeezed (`PackedMesh`): what's opened is what would have been drawn, to the bit, and
/// they're open wherever they're shown.
@MainActor
struct PackedMeshTests {
    private func mesh(corners: Int, normals: Bool, second: Bool, third: Bool = false) -> MeshData {
        var m = MeshData()
        for i in 0..<corners {
            let t = Float(i)
            m.positions.append(SIMD3(sin(t) * 900, t * 0.37 - 40, -cos(t * 1.7) * 3000))
            m.colors.append(SIMD4(Float(i / 40 % 7) / 7, 0.3, .leastNonzeroMagnitude * t, 1))
            m.uvs.append(SIMD2(t / 3, -t * 1e-6))
            if normals { m.normals.append(simd_normalize(SIMD3(sin(t), 1, cos(t)))) }
            if second { m.uvs2.append(SIMD2(-0.0, t * 1e7)) }
            if third { m.uvs3.append(SIMD2(t / 9, -t)) }
        }
        for i in 0..<(corners - 2) { m.indices += [UInt32(i), UInt32(corners - 1 - i), UInt32(i + 1)] }
        return m
    }

    private func bytes(_ g: SCNGeometry) -> [[UInt8]] {
        g.sources.map { s in
            (0..<s.vectorCount).flatMap { i in [UInt8](s.data[(s.dataOffset + i * s.dataStride)...].prefix(s.componentsPerVector * s.bytesPerComponent)) }
        }
    }

    @Test(arguments: [(3, false, false, false), (5000, true, false, false), (5000, false, true, false), (70_000, true, true, false), (5000, true, true, true)])
    func openedItsTheSameToTheBit(_ corners: Int, _ normals: Bool, _ second: Bool, _ third: Bool) throws {
        let m = mesh(corners: corners, normals: normals, second: second, third: third)
        let plain = try #require(m.makeGeometry()), box = try #require(m.makePacked()), open = try #require(box.packed?.open())
        #expect(bytes(open.geometry) == bytes(plain.geometry))
        // What's made for a stretch of road is the same too, its triangles held another way.
        let passing = try #require(m.makeGeometry(passing: true))
        #expect(bytes(passing.geometry) == bytes(plain.geometry) && passing.indices == m.indices)
        #expect(open.indices == m.indices && plain.indices == m.indices && box.indices == m.indices)
        #expect(open.geometry.elements[0].bytesPerIndex == plain.geometry.elements[0].bytesPerIndex)
        #expect(simd_equal(SIMD3<Float>(open.geometry.boundingBox.min), SIMD3<Float>(plain.geometry.boundingBox.min)))
        #expect(simd_equal(SIMD3<Float>(open.geometry.boundingBox.max), SIMD3<Float>(plain.geometry.boundingBox.max)))
        // What stands in for it is laid out the same, so its shaders are the same ones.
        #expect(box.geometry.sources.map { [$0.dataOffset, $0.dataStride, $0.componentsPerVector] } == plain.geometry.sources.map { [$0.dataOffset, $0.dataStride, $0.componentsPerVector] })
        #expect(box.geometry.elements[0].primitiveCount == 1)
    }

    @Test func aStreetIsOpenWhereverItsShown() async throws {
        let box = try #require(mesh(corners: 300, normals: true, second: false).makePacked()), packed = try #require(box.packed)
        let material = SCNMaterial(), cell = SCNNode(), street = box.node(material, shadow: true)
        cell.isHidden = true
        cell.addChildNode(street)
        let lod = CityLOD()
        (lod.near, lod.release) = (200, 250)
        lod.cells = [CityLOD.Cell(centre: .zero, node: cell, meshes: [CityLOD.Mesh(node: street, empty: box.geometry, packed: packed)])]
        lod.entries = [CityLOD.Entry(centre: .zero, half: 350, far: SCNNode(), cells: [0])]
        func triangles() -> Int { street.geometry?.elements[0].primitiveCount ?? 0 }
        // Set down in the middle of it: there at once.
        lod.update(camera: SIMD3(0, 2, 0))
        #expect(!cell.isHidden && triangles() == 298 && lod.openedLate == 1)
        #expect(street.geometry?.firstMaterial === material && street.castsShadow)
        // Far off: squeezed again. Coming back: opened before it's in sight.
        lod.update(camera: SIMD3(2000, 2, 0))
        #expect(cell.isHidden && triangles() == 1 && lod.openCells == 0)
        for _ in 0..<400 where triangles() == 1 {
            lod.update(camera: SIMD3(780, 2, 0))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(cell.isHidden && triangles() == 298)
        lod.update(camera: SIMD3(500, 2, 0))
        #expect(!cell.isHidden && lod.openedLate == 1)
    }
}
