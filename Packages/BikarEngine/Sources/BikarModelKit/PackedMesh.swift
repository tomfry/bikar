import Compression
import Foundation
import Metal
import SceneKit
import simd

/// A mesh kept squeezed in memory while nothing draws it, to the last bit what `MeshData.makeGeometry` would have made: a
/// city's streets in full, all but the few round the rider (`CityLOD`). Each number is kept as its difference from the corner
/// before's (walls and roofs share most of theirs, so they're mostly noughts), then squeezed (LZ4: quick to open).
public final class PackedMesh: Sendable {
    private let layout: MeshData.Corners
    private let corners: Data, faces: Data
    private let triangles: Int
    private let lo: SIMD3<Float>, hi: SIMD3<Float>

    /// What it takes up squeezed, in bytes.
    public var bytes: Int { corners.count + faces.count }

    init?(_ m: MeshData, device: any MTLDevice) {
        layout = MeshData.Corners(m)
        triangles = m.indices.count / 3
        let floats = layout.floats, n = layout.count
        let laid = UnsafeMutablePointer<Float>.allocate(capacity: n * floats)
        defer { laid.deallocate() }
        (lo, hi) = m.fill(laid, layout)
        let words = UnsafeMutablePointer<UInt32>.allocate(capacity: max(n * floats, m.indices.count))
        defer { words.deallocate() }
        for f in 0..<floats {
            var before: UInt32 = 0
            let column = words + f * n
            for i in 0..<n {
                let v = laid[i * floats + f].bitPattern
                column[i] = v &- before
                before = v
            }
        }
        guard let c = Self.squeeze(words, n * floats) else { return nil }
        var before: UInt32 = 0
        for (i, v) in m.indices.enumerated() {
            words[i] = v &- before
            before = v
        }
        guard let t = Self.squeeze(words, triangles * 3) else { return nil }
        (corners, faces) = (c, t)
    }

    /// The mesh as the GPU draws it, on any thread.
    public func open() -> GeometryBox? {
        let n = layout.count, floats = layout.floats, count = triangles * 3, bytes = n <= Int(UInt16.max) ? 2 : 4
        guard let device = MeshData.device,
              let to = device.makeBuffer(length: n * layout.stride, options: .storageModeShared),
              let marks = device.makeBuffer(length: count * bytes, options: .storageModeShared) else { return nil }
        let words = UnsafeMutablePointer<UInt32>.allocate(capacity: max(n * floats, count))
        defer { words.deallocate() }
        guard Self.loosen(corners, into: words, n * floats) else { return nil }
        let out = to.contents().bindMemory(to: UInt32.self, capacity: n * floats)
        for f in 0..<floats {
            var v: UInt32 = 0
            let column = words + f * n
            for i in 0..<n {
                v &+= column[i]
                out[i * floats + f] = v
            }
        }
        guard Self.loosen(faces, into: words, count) else { return nil }
        var v: UInt32 = 0
        if bytes == 2 {
            let out = marks.contents().bindMemory(to: UInt16.self, capacity: count)
            for i in 0..<count { v &+= words[i]; out[i] = UInt16(truncatingIfNeeded: v) }
        } else {
            let out = marks.contents().bindMemory(to: UInt32.self, capacity: count)
            for i in 0..<count { v &+= words[i]; out[i] = v }
        }
        let element = SCNGeometryElement(buffer: marks, primitiveType: .triangles, primitiveCount: triangles, bytesPerIndex: bytes)
        return GeometryBox(geometry: layout.geometry(to, faces: element, bounds: (lo, hi)), indices: marks, bytes: bytes)
    }

    /// One triangle of no size laid out as the mesh is, so what draws the mesh (its shaders) can be made ready without it.
    func empty() -> SCNGeometry? {
        guard let blank = Self.blank else { return nil }
        let element = SCNGeometryElement(buffer: blank, primitiveType: .triangles, primitiveCount: 1, bytesPerIndex: 2)
        return layout.geometry(blank, count: 3, faces: element, bounds: (lo, hi))
    }

    /// Noughts enough for three corners of any layout.
    nonisolated(unsafe) private static let blank: (any MTLBuffer)? = {
        guard let b = MeshData.device?.makeBuffer(length: 256, options: .storageModeShared) else { return nil }
        memset(b.contents(), 0, 256)
        return b
    }()

    private static func squeeze(_ words: UnsafePointer<UInt32>, _ count: Int) -> Data? {
        let size = count * 4, room = size + size / 100 + 4096
        let out = UnsafeMutablePointer<UInt8>.allocate(capacity: room)
        defer { out.deallocate() }
        let n = words.withMemoryRebound(to: UInt8.self, capacity: size) { compression_encode_buffer(out, room, $0, size, nil, COMPRESSION_LZ4) }
        return n > 0 ? Data(bytes: out, count: n) : nil
    }

    private static func loosen(_ data: Data, into words: UnsafeMutablePointer<UInt32>, _ count: Int) -> Bool {
        let size = count * 4
        return data.withUnsafeBytes { from in
            words.withMemoryRebound(to: UInt8.self, capacity: size) {
                compression_decode_buffer($0, size, from.bindMemory(to: UInt8.self).baseAddress!, from.count, nil, COMPRESSION_LZ4) == size
            }
        }
    }
}
