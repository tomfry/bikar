import Metal
import SceneKit
import simd
import BikarCore

/// Triangles with linear vertex colours and a texture-coordinate channel, built off the main thread and
/// turned into SceneKit geometry on it. The UV channel doubles as animation flags for the world shaders:
/// x = phase, y = kind + weight (0 static, 1 sway, 2 crowd body, 3 crowd arm, 4 flag; -1 one of the crowd's people,
/// `appendPerson`).
public struct MeshData: Sendable {
    public init() {}
    public var positions: [SIMD3<Float>] = []
    public var colors: [SIMD4<Float>] = []
    public var uvs: [SIMD2<Float>] = []
    public var indices: [UInt32] = []
    /// Optional smooth normals (terrain, a model's `vn`); empty means faceted in the shader.
    public var normals: [SIMD3<Float>] = []
    /// The normal of a corner that has none, in a mesh where others do: up, for what's always lit by its normals (the
    /// ground, the road), but so short that the props' shader knows to draw its face flat (`WorldShaders.roundNormal`).
    public static let noNormal = SIMD3<Float>(0, 0.002, 0)
    /// An optional second texture-coordinate channel (the ground's: what it's made of, `WorldModel.groundLook`); empty
    /// means none. Missing entries are zero.
    public var uvs2: [SIMD2<Float>] = []
    /// A third, only with a second (the road's: how its country has worn it, `CountryBook.Road.wear`).
    public var uvs3: [SIMD2<Float>] = []

    /// The kind (`uvs`' y) of a card of grass: as a leaf card (kind 6), from the grasses' picture.
    static let grassKind: Float = 8

    public var isEmpty: Bool { indices.isEmpty }
    public var vertexCount: Int { positions.count }

    /// Stills what sways or is a leaf card (a flag still beats): the weights in its flags to 0, the leaves' texture, phases and
    /// normals as they are (`ModelLibrary.flags`), so it's still drawn, cut out and shaded as a plant is.
    public mutating func holdStill() {
        for i in uvs.indices {
            let kind = uvs[i].y.rounded(.down)
            if kind == 6 || kind == Self.grassKind {
                // Under the weight's sixteenth, the texture's v.
                let v = (uvs[i].y - kind) * 16
                uvs[i].y = kind + (v - v.rounded(.down)) / 16
            } else if kind == 1 {
                uvs[i].y = kind
            }
        }
    }

    @discardableResult
    @inline(__always)
    public mutating func vertex(_ p: SIMD3<Float>, _ c: SIMD3<Float>, uv: SIMD2<Float> = .zero, alpha: Float = 1) -> UInt32 {
        positions.append(p)
        colors.append(SIMD4(c, alpha))
        uvs.append(uv)
        return UInt32(positions.count - 1)
    }

    @inline(__always) public mutating func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        indices.append(a); indices.append(b); indices.append(c)
    }

    /// a–b is one edge, c–d the opposite one, in the same order.
    @inline(__always) public mutating func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
        indices.append(a); indices.append(b); indices.append(c)
        indices.append(b); indices.append(d); indices.append(c)
    }

    /// Puts each face's corner normals on one side of it. The props' shader turns a normal to the side you see, so a face
    /// whose corners disagree about which side is out (a mistake in its file) would show a hard line across it. The
    /// side most of them point to is the face's; a corner on the other gets a corner of its own, its normal turned
    /// round if it points well away, or laid along the face if it's only just past its edge. Done once, as a model is
    /// read.
    public mutating func settleNormals() {
        guard normals.count == positions.count else { return }
        for t in stride(from: 0, to: indices.count - 2, by: 3) {
            let i = (0..<3).map { Int(indices[t + $0]) }
            var face = simd_cross(positions[i[1]] - positions[i[0]], positions[i[2]] - positions[i[0]])
            let size = simd_length(face)
            guard size > 1e-12 else { continue }
            face /= size
            let lean = i.map { simd_dot(normals[$0], face) }
            guard lean.min()! < 0, lean.max()! > 0 else { continue }
            let side: Float = lean.reduce(0, +) < 0 ? -1 : 1
            for k in 0..<3 where lean[k] * side < 0 {
                let n = normals[i[k]]
                let own = abs(lean[k]) > 0.3 ? -n : n - face * lean[k] * 1.02
                indices[t + k] = UInt32(positions.count)
                positions.append(positions[i[k]])
                colors.append(colors[i[k]])
                uvs.append(uvs[i[k]])
                if i[k] < uvs3.count, uvs3.count == normals.count { uvs3.append(uvs3[i[k]]) }
                if i[k] < uvs2.count, uvs2.count == normals.count { uvs2.append(uvs2[i[k]]) }
                normals.append(simd_normalize(own))
            }
        }
    }

    /// Room in `a` for `more`: at least twice what it holds when it has to grow. (Asking for exactly what's needed at every
    /// copy would keep it from growing by doubling, and a mesh of thousands of copies would then be copied whole at
    /// nearly every one; asking for nothing has it grow a dozen times over for one big copy.)
    private static func room<T>(_ a: inout [T], _ more: Int) {
        let need = a.count + more
        if a.capacity < need { a.reserveCapacity(max(need, a.count * 2)) }
    }

    private mutating func room(for m: MeshData, normals withNormals: Bool) {
        let n = m.positions.count
        Self.room(&positions, n); Self.room(&colors, n); Self.room(&uvs, n); Self.room(&indices, m.indices.count)
        if withNormals { Self.room(&normals, positions.count - normals.count + n) }
    }

    /// Adds `more` to `a`, then changes each as `change` says where it now is: far quicker than adding them one at a time.
    @inline(__always) private static func add<T>(_ more: ArraySlice<T>, to a: inout [T], _ change: (inout T) -> Void) {
        let start = a.count
        a.append(contentsOf: more)
        a.withUnsafeMutableBufferPointer { b in for i in start..<b.count { change(&b[i]) } }
    }

    /// Copies `m` in at `t`, tinted.
    public mutating func append(_ m: MeshData, _ t: simd_float4x4, tint: SIMD3<Float> = .one, phase: Float? = nil) {
        guard !m.positions.isEmpty else { return }
        let base = UInt32(positions.count), n = m.positions.count
        room(for: m, normals: !normals.isEmpty || !m.normals.isEmpty)
        if !normals.isEmpty || !m.normals.isEmpty {
            while normals.count < positions.count { normals.append(Self.noNormal) }
            Self.add(m.normals.prefix(n), to: &normals) { n in
                guard simd_length_squared(n) > 1e-4 else { n = Self.noNormal; return }
                let r = t * SIMD4(n, 0)
                n = simd_normalize(SIMD3(r.x, r.y, r.z))
            }
            if m.normals.count < n { normals.append(contentsOf: repeatElement(Self.noNormal, count: n - m.normals.count)) }
        }
        Self.add(m.positions[...], to: &positions) { p in
            let q = t * SIMD4(p, 1)
            p = SIMD3(q.x, q.y, q.z)
        }
        let shade = SIMD4(tint, 1)
        Self.add(m.colors.prefix(n), to: &colors) { $0 *= shade }
        if let phase {
            // A leaf card (kind 6, see PropKit.leafCards) keeps its texture coordinate in the fraction, under the phase.
            Self.add(m.uvs.prefix(n), to: &uvs) { uv in uv.x = uv.y >= 6 ? (phase * 8).rounded(.down) + (uv.x - uv.x.rounded(.down)) : phase }
        } else {
            uvs.append(contentsOf: m.uvs.prefix(n))
        }
        Self.add(m.indices[...], to: &indices) { $0 += base }
    }

    /// Copies `m` in where it is, as it is.
    public mutating func append(_ m: MeshData) { append(m, matrix_identity_float4x4) }

    /// Copies one of the crowd's people (`CrowdRig`) in at `t`, tinted: its texture coordinates' y as they are, `stamp`
    /// in their x (the person's own numbers), and its normals as they are, unturned, for they carry numbers rather than
    /// directions (where each corner is at rest in its model, and its normal there): the crowd's shader works the
    /// real normal out from them.
    public mutating func appendPerson(_ m: MeshData, _ t: simd_float4x4, tint: SIMD3<Float>, stamp: Float) {
        let base = UInt32(positions.count)
        while normals.count < positions.count { normals.append(SIMD3(0, 1, 0)) }
        for i in m.positions.indices {
            let p = t * SIMD4(m.positions[i], 1)
            positions.append(SIMD3(p.x, p.y, p.z))
            let c = m.colors[i]
            colors.append(SIMD4(c.x * tint.x, c.y * tint.y, c.z * tint.z, c.w))
            uvs.append(SIMD2(stamp, m.uvs[i].y))
            normals.append(i < m.normals.count ? m.normals[i] : .zero)
        }
        for i in m.indices { indices.append(i + base) }
    }

    // MARK: Primitives (local frame: y up, yaw about y)

    /// A box standing on `base` (bottom centre). `size` is width (x), height (y), depth (z).
    public mutating func box(_ base: SIMD3<Float>, _ size: SIMD3<Float>, yaw: Float = 0, _ color: SIMD3<Float>,
                      top: SIMD3<Float>? = nil, uv: SIMD2<Float> = .zero) {
        let hx = size.x / 2, hz = size.z / 2, h = size.y
        let c = cos(yaw), s = sin(yaw)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * c + z * s, y, -x * s + z * c) }
        let corners = [p(-hx, 0, -hz), p(hx, 0, -hz), p(hx, 0, hz), p(-hx, 0, hz),
                       p(-hx, h, -hz), p(hx, h, -hz), p(hx, h, hz), p(-hx, h, hz)]
        let faces: [(Int, Int, Int, Int)] = [(0, 1, 4, 5), (1, 2, 5, 6), (2, 3, 6, 7), (3, 0, 7, 4)]
        for f in faces {
            let a = vertex(corners[f.0], color, uv: uv), b = vertex(corners[f.1], color, uv: uv)
            let cc = vertex(corners[f.2], color, uv: uv), d = vertex(corners[f.3], color, uv: uv)
            quad(a, b, cc, d)
        }
        let t = top ?? color
        let a = vertex(corners[4], t, uv: uv), b = vertex(corners[5], t, uv: uv)
        let cc = vertex(corners[7], t, uv: uv), d = vertex(corners[6], t, uv: uv)
        quad(a, b, cc, d)
    }

    /// A cylinder, cone or frustum with `sides` faces, standing on `base`.
    public mutating func prism(_ base: SIMD3<Float>, r0: Float, r1: Float, height: Float, sides: Int, _ color: SIMD3<Float>,
                        top: SIMD3<Float>? = nil, uv: SIMD2<Float> = .zero, uvTop: SIMD2<Float>? = nil, twist: Float = 0, cap: Bool = true) {
        let tc = top ?? color
        let ut = uvTop ?? uv
        var ring0: [UInt32] = [], ring1: [UInt32] = []
        for k in 0...sides {
            let a = Float(k) / Float(sides) * 2 * .pi + twist
            let dir = SIMD3<Float>(cos(a), 0, sin(a))
            ring0.append(vertex(base + dir * r0, color, uv: uv))
            ring1.append(vertex(base + dir * r1 + SIMD3(0, height, 0), tc, uv: ut))
        }
        for k in 0..<sides { quad(ring0[k], ring0[k + 1], ring1[k], ring1[k + 1]) }
        if cap && r1 > 0.001 {
            let centre = vertex(base + SIMD3(0, height, 0), tc, uv: ut)
            for k in 0..<sides { tri(ring1[k], ring1[k + 1], centre) }
        }
    }

    /// A tapered tube from `a` to `b` at any angle.
    public mutating func frustum(_ a: SIMD3<Float>, _ b: SIMD3<Float>, r0: Float, r1: Float, sides: Int, _ color: SIMD3<Float>,
                          top: SIMD3<Float>? = nil, uv: SIMD2<Float> = .zero, uvTop: SIMD2<Float>? = nil) {
        let axis = b - a
        let len = simd_length(axis)
        guard len > 1e-4 else { return }
        let f = axis / len
        var u = simd_cross(f, abs(f.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0))
        u = simd_normalize(u)
        let v = simd_cross(u, f)
        let tc = top ?? color, ut = uvTop ?? uv
        var ring0: [UInt32] = [], ring1: [UInt32] = []
        for k in 0...sides {
            let ang = Float(k) / Float(sides) * 2 * .pi
            let d = u * cos(ang) + v * sin(ang)
            ring0.append(vertex(a + d * r0, color, uv: uv))
            ring1.append(vertex(b + d * r1, tc, uv: ut))
        }
        for k in 0..<sides { quad(ring0[k], ring0[k + 1], ring1[k], ring1[k + 1]) }
    }

    /// A pitched roof over a w × d footprint whose eaves are at `base.y`, ridge along the width.
    public mutating func gable(_ base: SIMD3<Float>, width w: Float, depth d: Float, rise: Float, yaw: Float, _ color: SIMD3<Float>,
                        gableColor: SIMD3<Float>, overhang o: Float = 0.4, uv: SIMD2<Float> = .zero) {
        let c = cos(yaw), s = sin(yaw)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * c + z * s, y, -x * s + z * c) }
        let hw = w / 2 + o, hd = d / 2 + o
        let r0 = p(-hw, rise, 0), r1 = p(hw, rise, 0)
        // Two roof slopes.
        for z: Float in [-hd, hd] {
            let a = vertex(p(-hw, -0.05, z), color, uv: uv), b = vertex(p(hw, -0.05, z), color, uv: uv)
            let e = vertex(r0, color, uv: uv), f = vertex(r1, color, uv: uv)
            quad(a, b, e, f)
        }
        // Gable ends.
        for x: Float in [-w / 2, w / 2] {
            let a = vertex(p(x, 0, -d / 2), gableColor, uv: uv), b = vertex(p(x, 0, d / 2), gableColor, uv: uv)
            let e = vertex(p(x, rise - o * rise / hd, 0), gableColor, uv: uv)
            tri(a, b, e)
        }
    }

    /// A low-poly lump (icosahedron) with per-face colour variation and jittered vertices.
    public mutating func blob(_ centre: SIMD3<Float>, radius: SIMD3<Float>, _ color: SIMD3<Float>, rng: inout SeededRNG,
                       jitter: Float = 0.18, uv: SIMD2<Float> = .zero, uvTop: SIMD2<Float>? = nil, topColor: SIMD3<Float>? = nil) {
        let t: Float = (1 + sqrt(5)) / 2
        var v: [SIMD3<Float>] = [
            SIMD3(-1, t, 0), SIMD3(1, t, 0), SIMD3(-1, -t, 0), SIMD3(1, -t, 0),
            SIMD3(0, -1, t), SIMD3(0, 1, t), SIMD3(0, -1, -t), SIMD3(0, 1, -t),
            SIMD3(t, 0, -1), SIMD3(t, 0, 1), SIMD3(-t, 0, -1), SIMD3(-t, 0, 1),
        ]
        for i in v.indices {
            let j = 1 + Float.random(in: -jitter...jitter, using: &rng)
            v[i] = simd_normalize(v[i]) * j
        }
        let f: [(Int, Int, Int)] = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4),
                                    (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8),
                                    (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
        for (a, b, c) in f {
            let shade = 1 + Float.random(in: -0.09...0.09, using: &rng)
            let pa = v[a], pb = v[b], pc = v[c]
            let up = (pa.y + pb.y + pc.y) / 3
            var col = color * shade
            if let topColor, up > 0.35 { col = topColor * shade }
            let uvA = (uvTop != nil && pa.y > 0) ? uvTop! : uv
            let uvB = (uvTop != nil && pb.y > 0) ? uvTop! : uv
            let uvC = (uvTop != nil && pc.y > 0) ? uvTop! : uv
            let ia = vertex(centre + pa * radius, col, uv: uvA)
            let ib = vertex(centre + pb * radius, col, uv: uvB)
            let ic = vertex(centre + pc * radius, col, uv: uvC)
            tri(ia, ib, ic)
        }
    }

    /// A thin vertical panel facing ±z in the local frame, for signs, flags and leaves.
    public mutating func panel(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ color: SIMD3<Float>,
                        uv: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>) = (.zero, .zero, .zero, .zero), alpha: Float = 1) {
        let ia = vertex(a, color, uv: uv.0, alpha: alpha), ib = vertex(b, color, uv: uv.1, alpha: alpha)
        let ic = vertex(c, color, uv: uv.2, alpha: alpha), id = vertex(d, color, uv: uv.3, alpha: alpha)
        quad(ia, ib, ic, id)
    }

    /// Marks every corner added since there were `corners` as under cover (`WorldSurfaces.covered`).
    public mutating func cover(from corners: Int) {
        for i in corners..<max(colors.count, corners) { colors[i].w = WorldSurfaces.covered }
    }

    /// Marks every plain corner added since there were `corners` (its alpha 1, saying nothing of its own) with `mark`
    /// (`WorldSurfaces.roofed`, `hewn`).
    public mutating func mark(from corners: Int = 0, as mark: Float) {
        for i in corners..<max(colors.count, corners) where colors[i].w == 1 { colors[i].w = mark }
    }

    /// A flat cap over a simple polygon (ear clipping), facing up at `y`. The ring may wind either way.
    public mutating func cap(_ ring: [SIMD2<Float>], y: Float, _ color: SIMD3<Float>, uv: SIMD2<Float> = .zero, down: Bool = false) {
        guard ring.count >= 3 else { return }
        var area: Float = 0
        for i in ring.indices {
            let p = ring[i], q = ring[(i + 1) % ring.count]
            area += p.x * q.y - q.x * p.y
        }
        // Work counter-clockwise in (x, z) seen from above (+y): that's negative signed area in x/z.
        var idx = Array(ring.indices)
        if area > 0 { idx.reverse() }
        let base = UInt32(positions.count)
        for p in ring { _ = vertex(SIMD3(p.x, y, p.y), color, uv: uv) }
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        func inTri(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool {
            let d1 = cross(a, b, p), d2 = cross(b, c, p), d3 = cross(c, a, p)
            let neg = d1 < 0 || d2 < 0 || d3 < 0, pos = d1 > 0 || d2 > 0 || d3 > 0
            return !(neg && pos)
        }
        var guardCount = 0
        while idx.count > 3 && guardCount < 4000 {
            guardCount += 1
            var clipped = false
            for k in idx.indices {
                let ia = idx[(k + idx.count - 1) % idx.count], ib = idx[k], ic = idx[(k + 1) % idx.count]
                let a = ring[ia], b = ring[ib], c = ring[ic]
                // Convex corner for a counter-clockwise (in x/z, from above) ring has negative cross.
                guard cross(a, b, c) < -1e-6 else { continue }
                var ear = true
                for j in idx where j != ia && j != ib && j != ic {
                    if inTri(ring[j], a, b, c) { ear = false; break }
                }
                guard ear else { continue }
                if down { tri(base + UInt32(ia), base + UInt32(ic), base + UInt32(ib)) } else { tri(base + UInt32(ia), base + UInt32(ib), base + UInt32(ic)) }
                idx.remove(at: k)
                clipped = true
                break
            }
            if !clipped {
                // Degenerate (self-touching) ring: fan what's left so nothing is left open.
                for k in 1..<(idx.count - 1) {
                    if down { tri(base + UInt32(idx[0]), base + UInt32(idx[k + 1]), base + UInt32(idx[k])) } else { tri(base + UInt32(idx[0]), base + UInt32(idx[k]), base + UInt32(idx[k + 1])) }
                }
                return
            }
        }
        if idx.count == 3 {
            if down { tri(base + UInt32(idx[0]), base + UInt32(idx[2]), base + UInt32(idx[1])) } else { tri(base + UInt32(idx[0]), base + UInt32(idx[1]), base + UInt32(idx[2])) }
        }
    }

    /// A tube between two points (square section), for poles, wires and frames.
    public mutating func beam(_ a: SIMD3<Float>, _ b: SIMD3<Float>, width: Float, _ color: SIMD3<Float>, uv: SIMD2<Float> = .zero) {
        let dir = b - a
        let len = simd_length(dir)
        guard len > 1e-4 else { return }
        let f = dir / len
        var side = simd_cross(f, SIMD3(0, 1, 0))
        if simd_length(side) < 0.1 { side = simd_cross(f, SIMD3(1, 0, 0)) }
        side = simd_normalize(side) * (width / 2)
        let up = simd_normalize(simd_cross(side, f)) * (width / 2)
        let offs = [side + up, -side + up, -side - up, side - up]
        var r0: [UInt32] = [], r1: [UInt32] = []
        for o in offs + [offs[0]] {
            r0.append(vertex(a + o, color, uv: uv))
            r1.append(vertex(b + o, color, uv: uv))
        }
        for k in 0..<4 { quad(r0[k], r0[k + 1], r1[k], r1[k + 1]) }
    }
}

/// SceneKit geometry built on a background thread, handed to the main thread to put in the scene.
public struct GeometryBox: @unchecked Sendable {
    public init(geometry: SCNGeometry) {
        self.geometry = geometry
        indexed = nil
        packed = nil
    }

    /// `indices`: the buffer `geometry`'s one element is drawn from, `bytes` to an index.
    public init(geometry: SCNGeometry, indices: any MTLBuffer, bytes: Int) {
        self.geometry = geometry
        indexed = (indices, bytes)
        packed = nil
    }

    /// A mesh kept squeezed: `geometry` is empty (one triangle of no size) until whoever draws it opens `packed`.
    init?(packed: PackedMesh) {
        guard let empty = packed.empty() else { return nil }
        (geometry, indexed, self.packed) = (empty, nil, packed)
    }

    public let geometry: SCNGeometry
    /// The buffer its triangles' corners are in and the bytes of each (SceneKit hands back no `data` for one drawn from a
    /// buffer); nil for a geometry made some other way.
    private let indexed: (buffer: any MTLBuffer, bytes: Int)?
    /// The mesh itself, where it's kept squeezed (`MeshData.makePacked`).
    public let packed: PackedMesh?

    /// Its triangles' corners, three to a triangle.
    public var indices: [UInt32] {
        if let packed { return packed.open()?.indices ?? [] }
        var out: [UInt32] = []
        guard let indexed else {
            for e in geometry.elements where e.primitiveType == .triangles {
                e.data.withUnsafeBytes { raw in
                    let n = min(e.primitiveCount * 3, raw.count / max(e.bytesPerIndex, 1))
                    for k in 0..<n {
                        out.append(e.bytesPerIndex == 2 ? UInt32(raw.loadUnaligned(fromByteOffset: 2 * k, as: UInt16.self)) : raw.loadUnaligned(fromByteOffset: 4 * k, as: UInt32.self))
                    }
                }
            }
            return out
        }
        let n = (geometry.elements.first?.primitiveCount ?? 0) * 3, raw = indexed.buffer.contents()
        out.reserveCapacity(n)
        for k in 0..<n {
            out.append(indexed.bytes == 2 ? UInt32(raw.load(fromByteOffset: 2 * k, as: UInt16.self)) : raw.load(fromByteOffset: 4 * k, as: UInt32.self))
        }
        return out
    }
}

extension MeshData {
    /// The GPU its geometry is drawn by.
    nonisolated(unsafe) static let device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()

    /// Turns the data into SceneKit geometry without a material, on any thread. `buffer`: a buffer holding `indices`, for the
    /// GPU to draw from as it is, so whoever keeps it can change which triangles are drawn.
    ///
    /// Its corners go straight into one Metal buffer the GPU draws from, so the mesh is held once: given `Data`, SceneKit
    /// keeps that for as long as the geometry lives and makes itself a Metal copy of it when it's drawn, and both count
    /// against the app's memory. The numbers are the same floats; places and normals take 12 bytes rather than 16, and a
    /// mesh of under 65,536 corners has 16-bit indices.
    ///
    /// `passing`: one of the thousands of small meshes made along the road as it's ridden and soon let go of. Its triangles stay
    /// in `Data` (held twice, but a sixteenth of the mesh), for a second buffer each takes as long to make as the mesh
    /// to fill.
    public func makeGeometry(indexedBy buffer: (any MTLBuffer)? = nil, passing: Bool = false) -> GeometryBox? {
        guard !isEmpty else { return nil }
        let layout = Corners(self), n = layout.count
        guard let device = Self.device, let corners = device.makeBuffer(length: n * layout.stride, options: .storageModeShared) else { return nil }
        let bounds = fill(corners.contents().bindMemory(to: Float.self, capacity: n * layout.floats), layout)
        let short = buffer == nil && n <= Int(UInt16.max), bytes = short ? 2 : 4
        if passing, buffer == nil {
            let count = indices.count / 3 * 3
            let data = indices.withUnsafeBufferPointer { from in
                guard short else { return Data(buffer: UnsafeBufferPointer(rebasing: from.prefix(count))) }
                let to = UnsafeMutablePointer<UInt16>.allocate(capacity: count)
                for k in 0..<count { to[k] = UInt16(truncatingIfNeeded: from[k]) }
                return Data(bytesNoCopy: to, count: count * 2, deallocator: .custom { p, _ in p.deallocate() })
            }
            let faces = SCNGeometryElement(data: data, primitiveType: .triangles, primitiveCount: count / 3, bytesPerIndex: bytes)
            return GeometryBox(geometry: layout.geometry(corners, faces: faces, bounds: bounds))
        }
        guard let faces = buffer ?? device.makeBuffer(length: indices.count * bytes, options: .storageModeShared) else { return nil }
        if buffer == nil {
            indices.withUnsafeBufferPointer { from in
                if short {
                    let to = faces.contents().bindMemory(to: UInt16.self, capacity: from.count)
                    for k in 0..<from.count { to[k] = UInt16(truncatingIfNeeded: from[k]) }
                } else {
                    faces.contents().copyMemory(from: from.baseAddress!, byteCount: from.count * 4)
                }
            }
        }
        let element = SCNGeometryElement(buffer: faces, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: bytes)
        return GeometryBox(geometry: layout.geometry(corners, faces: element, bounds: bounds), indices: faces, bytes: bytes)
    }

    /// The same geometry from `Data`, held twice, for the small flat shades multiplied over the ground: SceneKit puts those
    /// before what stands on them only so (from a buffer it draws them after, over the feet of walls and people).
    public func makeShade() -> GeometryBox? {
        guard !isEmpty else { return nil }
        func source<T>(_ a: [T], _ s: SCNGeometrySource.Semantic, _ parts: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: a.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: s, vectorCount: a.count, usesFloatComponents: true,
                              componentsPerVector: parts, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let faces = SCNGeometryElement(data: indices.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                                       primitiveCount: indices.count / 3, bytesPerIndex: 4)
        return GeometryBox(geometry: SCNGeometry(sources: [source(positions, .vertex, 3), source(colors, .color, 4), source(uvs, .texcoord, 2)], elements: [faces]))
    }

    /// The same geometry kept squeezed (`PackedMesh`), for what's seldom drawn: its box holds an empty geometry laid out the
    /// same until it's opened.
    public func makePacked() -> GeometryBox? {
        guard !isEmpty, let device = Self.device else { return nil }
        return PackedMesh(self, device: device).flatMap { GeometryBox(packed: $0) } ?? makeGeometry()
    }

    /// How a mesh's corners lie in their buffer, in floats: a corner's place, colour and texture coordinates, its second ones,
    /// its third (never without a second, or they'd be taken for it), its normal.
    struct Corners: Sendable {
        let count: Int
        let second: Bool, third: Bool, turned: Bool
        var atThird: Int { second ? 11 : 9 }
        var atNormal: Int { atThird + (third ? 2 : 0) }
        var floats: Int { atNormal + (turned ? 3 : 0) }
        var stride: Int { floats * 4 }

        init(_ m: MeshData) {
            (count, second, third) = (m.positions.count, !m.uvs2.isEmpty, !m.uvs2.isEmpty && !m.uvs3.isEmpty)
            turned = !m.normals.isEmpty && m.normals.count <= m.positions.count
        }

        func geometry(_ corners: any MTLBuffer, count: Int? = nil, faces: SCNGeometryElement,
                      bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>)) -> SCNGeometry {
            func source(_ s: SCNGeometrySource.Semantic, _ f: MTLVertexFormat, _ at: Int) -> SCNGeometrySource {
                SCNGeometrySource(buffer: corners, vertexFormat: f, semantic: s, vertexCount: count ?? self.count, dataOffset: at * 4, dataStride: stride)
            }
            var sources = [source(.vertex, .float3, 0), source(.color, .float4, 3), source(.texcoord, .float2, 7)]
            if second { sources.append(source(.texcoord, .float2, 9)) }
            if third { sources.append(source(.texcoord, .float2, atThird)) }
            if turned { sources.append(source(.normal, .float3, atNormal)) }
            let geometry = SCNGeometry(sources: sources, elements: [faces])
            // (Given, so SceneKit needn't read the buffer back for them.)
            geometry.boundingBox = (SCNVector3(bounds.lo.x, bounds.lo.y, bounds.lo.z), SCNVector3(bounds.hi.x, bounds.hi.y, bounds.hi.z))
            return geometry
        }
    }

    /// Writes its corners at `out` as `layout` lays them, and gives their bounds.
    func fill(_ out: UnsafeMutablePointer<Float>, _ layout: Corners) -> (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        let n = layout.count, stride = layout.stride
        // (Filled out to a number a corner first, where any's short: seldom.)
        func whole<T>(_ a: [T], _ rest: T) -> [T] { a.count >= n ? a : a + Array(repeating: rest, count: n - a.count) }
        let colors = whole(colors, .one), uvs = whole(uvs, .zero)
        // Corners added one at a time (`vertex`) after some with normals have none: they point up.
        let normals = layout.turned ? whole(normals, Self.noNormal) : []
        let first = SIMD4(positions[0], 0), to = UnsafeMutableRawPointer(out)
        var lo = first, hi = first
        // Four numbers written at a time, each over the last one's spare: a third of the work of one by one, and a world has
        // tens of millions of corners.
        positions.withUnsafeBytes { p in
            colors.withUnsafeBytes { c in
                uvs.withUnsafeBytes { t in
                    for i in 0..<n {
                        let o = to + i * stride, at = p.load(fromByteOffset: i * 16, as: SIMD4<Float>.self)
                        lo = simd_min(lo, at); hi = simd_max(hi, at)
                        o.storeBytes(of: at, as: SIMD4<Float>.self)
                        (o + 12).storeBytes(of: c.load(fromByteOffset: i * 16, as: SIMD4<Float>.self), as: SIMD4<Float>.self)
                        (o + 28).storeBytes(of: t.load(fromByteOffset: i * 8, as: SIMD2<Float>.self), as: SIMD2<Float>.self)
                    }
                }
            }
        }
        for (there, more, start) in [(layout.second, uvs2, 9), (layout.third, uvs3, layout.atThird)] where there {
            whole(more, .zero).withUnsafeBytes { t in
                for i in 0..<n { (to + i * stride + start * 4).storeBytes(of: t.load(fromByteOffset: i * 8, as: SIMD2<Float>.self), as: SIMD2<Float>.self) }
            }
        }
        if layout.turned {
            normals.withUnsafeBytes { m in
                for i in 0..<n {
                    let v = m.load(fromByteOffset: i * 16, as: SIMD4<Float>.self), o = to + i * stride + layout.atNormal * 4
                    o.storeBytes(of: v.lowHalf, as: SIMD2<Float>.self)
                    (o + 8).storeBytes(of: v.z, as: Float.self)
                }
            }
        }
        return (SIMD3(lo.x, lo.y, lo.z), SIMD3(hi.x, hi.y, hi.z))
    }

    /// Turns the data into SceneKit geometry with a material. Main thread.
    @MainActor public func geometry(_ material: SCNMaterial) -> SCNGeometry? {
        guard let box = makeGeometry() else { return nil }
        box.geometry.materials = [material]
        return box.geometry
    }

    @MainActor public func node(_ material: SCNMaterial) -> SCNNode? {
        geometry(material).map { SCNNode(geometry: $0) }
    }
}

extension GeometryBox {
    /// `shadow`: whether it throws a shadow (the sun's shadow map draws it a second time, so only what stands up
    /// near the road: buildings, trees, props; never the ground, the road, water or anything that glows).
    @MainActor public func node(_ material: SCNMaterial, shadow: Bool = false) -> SCNNode {
        geometry.materials = [material]
        let n = SCNNode(geometry: geometry)
        n.castsShadow = shadow
        return n
    }
}

extension simd_float4x4 {
    public static func place(_ p: SIMD3<Float>, yaw: Float = 0, scale: Float = 1) -> simd_float4x4 {
        let c = cos(yaw) * scale, s = sin(yaw) * scale
        return simd_float4x4(columns: (SIMD4(c, 0, -s, 0), SIMD4(0, scale, 0, 0), SIMD4(s, 0, c, 0), SIMD4(p, 1)))
    }

    public static func place(_ p: SIMD3<Float>, yaw: Float, scale: SIMD3<Float>) -> simd_float4x4 {
        let c = cos(yaw), s = sin(yaw)
        return simd_float4x4(columns: (SIMD4(c * scale.x, 0, -s * scale.x, 0), SIMD4(0, scale.y, 0, 0),
                                       SIMD4(s * scale.z, 0, c * scale.z, 0), SIMD4(p, 1)))
    }
}

/// Yaw that turns local -z to face along a ground direction.
@inline(__always) public func yawFacing(_ dir: SIMD2<Float>) -> Float { atan2(-dir.x, -dir.y) }
