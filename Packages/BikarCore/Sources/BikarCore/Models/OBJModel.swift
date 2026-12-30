import Foundation
#if canImport(simd)
import simd
#endif

/// A model read from OBJ text, as AGENTS.md ("Models") specifies it: the map maker's format, and the format of every
/// model Bikar ships. Read strictly and within limits, since a map's models come from strangers: the reader never
/// traps on what's in the file, and stops with an error (the line and what's wrong) at the first thing it won't take.
///
/// What's read:
/// - `v x y z`, or `v x y z r g b` with a vertex colour (sRGB, 0–1, as `#rrggbb` colours are; handed on linear);
/// - `vt u v`, or `vt u v w` (the third number is how much that corner sways in a `sway` or `leaves` material:
///   AGENTS.md, "Materials the game draws its own way"), `vn x y z`;
/// - `f` with 3–8 corners, each `v`, `v/vt`, `v//vn` or `v/vt/vn`, counted from 1 (or back from the latest with a
///   negative number), fanned into triangles from the first corner;
/// - `usemtl name` (the faces after it are in that material), `o name` (a named part, below), `#` comments;
/// - `g`, `s` and `mtllib` are ignored, and so is any other statement (each kind noted in `warnings`).
///
/// **Parts.** `o name` starts a part. A `# pivot x y z` comment straight after it says where the part's own origin
/// sits in the model: the part's vertices are modelled round that origin (so a crank turns about 0 0 0), and the
/// pivot places it. Faces before any `o` are in an unnamed part with its pivot at the origin. Names may repeat (a wind
/// farm's turbines, each `rotor` about its own hub).
///
/// **Normals.** From `vn` where the file gives them; otherwise worked out from the faces (each vertex the area-weighted
/// mean of the faces round it), and `normalsFromFile` is false. Bikar draws a model without normals faceted, each
/// face flat, as it draws its own.
public struct OBJModel: Sendable {
    /// One part's faces in one material: shared vertices and triangles.
    public struct Mesh: Sendable {
        /// The `usemtl` name, or "" for faces before any.
        public var material: String
        /// In the part's own frame (add the part's pivot for the model's).
        public var positions: [SIMD3<Float>] = []
        /// Linear RGB, one per vertex; empty if the file gave no vertex colours. Vertices without one are white.
        public var colors: [SIMD3<Float>] = []
        /// Empty if no face in this mesh had texture coordinates.
        public var uvs: [SIMD2<Float>] = []
        /// Each vertex's `vt` third number (0 where it had none), parallel to `uvs`; empty if no `vt` in the mesh had
        /// one. In a `sway` or `leaves` material, how much the corner moves in the wind (0 still, 1 the most).
        public var sway: [Float] = []
        /// One per vertex, unit length.
        public var normals: [SIMD3<Float>] = []
        public var indices: [UInt32] = []
        /// Whether every corner had a `vn`.
        public var normalsFromFile = true

        public var triangles: Int { indices.count / 3 }
    }

    public struct Part: Sendable {
        /// The `o` name; nil for faces before any `o`.
        public var name: String?
        /// Where the part's own origin sits in the model.
        public var pivot: SIMD3<Float> = .zero
        public var meshes: [Mesh] = []
        /// How a `door` opens (`# opens <way> <amount> [reach]` after its `o`); nil: up by its own height.
        public var opens: Opening?

        public var triangles: Int { meshes.reduce(0) { $0 + $1.triangles } }
    }

    /// How a `door` part opens as riders come: sliding `up`, `down`, `left` or `right` (−x, +x) by `amount` metres in
    /// the model's own frame, or turning (`turn`) by `amount` degrees about its pivot's upright, clockwise seen from
    /// above, once a rider is within `reach` metres of its pivot.
    public struct Opening: Hashable, Sendable {
        public enum Way: String, Sendable, CaseIterable { case up, down, left, right, turn }
        public var way: Way
        public var amount: Float
        public var reach: Float = 30

        public init(way: Way, amount: Float, reach: Float = 30) {
            self.way = way
            self.amount = amount
            self.reach = reach
        }
    }

    public var parts: [Part] = []
    /// Statements read past without effect (other than `g`, `s`, `mtllib`), each kind once.
    public var warnings: [String] = []

    public var triangles: Int { parts.reduce(0) { $0 + $1.triangles } }
    /// Whether any vertex had a colour.
    public var hasVertexColours: Bool { parts.contains { $0.meshes.contains { !$0.colors.isEmpty } } }
    /// Every material named by `usemtl`, in the order first used.
    public var materials: [String] {
        var seen = Set<String>(), out: [String] = []
        for p in parts { for m in p.meshes where seen.insert(m.material).inserted { out.append(m.material) } }
        return out
    }

    /// The model's extent, in its own frame (parts at their pivots).
    public var bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for p in parts {
            for m in p.meshes {
                for v in m.positions { lo = simd_min(lo, v + p.pivot); hi = simd_max(hi, v + p.pivot) }
            }
        }
        return lo.x > hi.x ? (.zero, .zero) : (lo, hi)
    }

    /// The names a model's moving parts must have to be moved by the game (AGENTS.md); other names are plain parts.
    public static let movingParts: Set<String> = ["crank", "wheel-front", "wheel-rear", "leg-left", "leg-right", "arm-left", "arm-right",
                                                  "sails", "rotor", "propeller", "door", "stage-1", "stage-2", "flag"]

    /// Reads a model. `limits.triangles` is 50,000 for a model and 5,000 for its `.far` version.
    public static func read(_ data: Data, limits: OBJLimits = .model) throws -> OBJModel {
        guard data.count <= limits.bytes else {
            throw OBJError(line: 0, message: "the file is \(data.count) bytes; a model may be \(limits.bytes)")
        }
        var reader = OBJReader(limits: limits)
        try data.withUnsafeBytes { try reader.read($0) }
        return try reader.finish()
    }
}

/// What a model may hold (AGENTS.md, "Limits").
public struct OBJLimits: Sendable {
    /// The file's size (any file but map.json: 16 MB).
    public var bytes = 16 << 20
    /// Triangles, after fanning faces: 50,000 a model, 5,000 its far version.
    public var triangles = 50_000
    /// Each of `v`, `vt` and `vn` lines.
    public var vertices = 250_000
    /// One line, in bytes.
    public var lineBytes = 4096
    public var parts = 1024
    /// Different `usemtl` names.
    public var materials = 256
    /// How far from the origin a coordinate may be, in metres.
    public var coordinate: Float = 100_000

    public init(bytes: Int = 16 << 20, triangles: Int = 50_000, vertices: Int = 250_000, lineBytes: Int = 4096,
                parts: Int = 1024, materials: Int = 256, coordinate: Float = 100_000) {
        self.bytes = bytes
        self.triangles = triangles
        self.vertices = vertices
        self.lineBytes = lineBytes
        self.parts = parts
        self.materials = materials
        self.coordinate = coordinate
    }

    public static let model = OBJLimits()
    public static let far = OBJLimits(triangles: 5_000)
}

/// Where a model is broken, for its maker: the line (from 1; 0 for the file as a whole) and what's wrong.
public struct OBJError: Error, CustomStringConvertible, Sendable, Equatable {
    public var line: Int
    public var message: String
    public var description: String { line > 0 ? "line \(line): \(message)" : message }
}

/// A name for a part or a material: 1–64 of A–Z a–z 0–9 `_ - .` (Blender's own names, `Material.001`, fit).
public enum ModelNames {
    public static func isValid<C: Collection>(_ s: C) -> Bool where C.Element == UInt8 {
        guard !s.isEmpty, s.count <= 64 else { return false }
        return s.allSatisfy { b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F || b == 0x2D || b == 0x2E
        }
    }

    public static func isValid(_ s: String) -> Bool { isValid(Array(s.utf8)) }
}

// MARK: - The reader

private struct OBJReader {
    let limits: OBJLimits
    var line = 0
    var positions: [SIMD3<Float>] = []
    /// sRGB as written, parallel to `positions`; nil where a `v` had none.
    var colours: [SIMD3<Float>?] = []
    var anyColour = false
    var uvs: [SIMD2<Float>] = []
    /// The third number of each `vt` (0 where it had none).
    var uvw: [Float] = []
    var anyUVW = false
    var normals: [SIMD3<Float>] = []

    struct Corner: Hashable { var v: Int32; var vt: Int32; var vn: Int32 }
    struct PartBuilder {
        var name: String?
        var pivot: SIMD3<Float> = .zero
        var opens: OBJModel.Opening?
        /// Each material's corners, three a triangle, in the order the materials were first used.
        var lists: [[Corner]] = []
        var slots: [String: Int] = [:]
        var order: [String] = []
    }

    var parts: [PartBuilder] = [PartBuilder()]
    var material = ""
    var materials = Set<String>()
    var triangles = 0
    /// True from an `o` until the next statement: where its `# pivot` may be.
    var pivotDue = false
    var ignored: [String] = []

    init(limits: OBJLimits) { self.limits = limits }

    func fail(_ message: String) -> OBJError { OBJError(line: line, message: message) }

    mutating func read(_ buffer: UnsafeRawBufferPointer) throws {
        let bytes = buffer.bindMemory(to: UInt8.self)
        var start = 0
        let n = bytes.count
        while start < n {
            line += 1
            var end = start
            while end < n && bytes[end] != 0x0A { end += 1 }
            var stop = end
            if stop > start && bytes[stop - 1] == 0x0D { stop -= 1 }
            guard stop - start <= limits.lineBytes else { throw fail("the line is longer than \(limits.lineBytes) bytes") }
            try statement(UnsafeBufferPointer(rebasing: bytes[start..<stop]))
            start = end + 1
        }
    }

    // MARK: One line

    private static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 }

    /// The line's words (runs of anything but spaces and tabs).
    private static func words(_ s: UnsafeBufferPointer<UInt8>) -> [Range<Int>] {
        var out: [Range<Int>] = []
        out.reserveCapacity(8)
        var i = 0
        while i < s.count {
            while i < s.count && isSpace(s[i]) { i += 1 }
            guard i < s.count else { break }
            let a = i
            while i < s.count && !isSpace(s[i]) { i += 1 }
            out.append(a..<i)
            if out.count > 64 { break }
        }
        return out
    }

    private static func equal(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>, _ word: StaticString) -> Bool {
        guard r.count == word.utf8CodeUnitCount else { return false }
        let w = word.utf8Start
        for k in 0..<r.count where s[r.lowerBound + k] != w[k] { return false }
        return true
    }

    private func text(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) -> String {
        String(decoding: UnsafeBufferPointer(rebasing: s[r]), as: UTF8.self)
    }

    private static let tens: [Double] = [1, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15]

    /// A number written plainly (`-12.345`, up to 15 digits), read without making a string of it: the same `Float` to the
    /// last bit, or nil where it can't be sure of that. Up to 15 digits and a power of ten are whole numbers a `Double`
    /// holds exactly, so their quotient is the nearest `Double`; that rounds to the nearest `Float` too unless it lies
    /// just half way between two.
    private static func plain(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) -> Float? {
        var i = r.lowerBound
        guard i < r.upperBound, r.count <= 17 else { return nil }
        let minus = s[i] == 0x2D
        if minus { i += 1 }
        var whole = 0, digits = 0, after = 0
        var point = false
        while i < r.upperBound {
            let b = s[i]
            if b >= 0x30 && b <= 0x39 {
                whole = whole * 10 + Int(b - 0x30)
                digits += 1
                if point { after += 1 }
            } else if b == 0x2E && !point && digits > 0 {
                point = true
            } else {
                return nil
            }
            i += 1
        }
        guard digits > 0, digits <= 15, !point || after > 0 else { return nil }
        let x = Double(whole) / tens[after]
        guard x == 0 || x > 1e-30, x.bitPattern & 0x1FFF_FFFF != 0x1000_0000 else { return nil }
        return minus ? -Float(x) : Float(x)
    }

    private func number(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) throws -> Float {
        if let x = Self.plain(s, r) { return x }
        // Digits, signs, a point and an exponent only: no "inf", "nan" or hex floats.
        guard r.count <= 40, s[r].allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2B || $0 == 0x2D || $0 == 0x2E || $0 == 0x65 || $0 == 0x45 }),
              let x = Float(text(s, r)), x.isFinite else {
            throw fail("\"\(text(s, r.prefix(40)))\" isn't a number")
        }
        return x
    }

    private func coordinate(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) throws -> Float {
        let x = try number(s, r)
        guard abs(x) <= limits.coordinate else { throw fail("\(x) is further than \(Int(limits.coordinate)) m from the origin") }
        return x
    }

    private mutating func statement(_ s: UnsafeBufferPointer<UInt8>) throws {
        var i = 0
        while i < s.count && Self.isSpace(s[i]) { i += 1 }
        guard i < s.count else { return }
        if s[i] == 0x23 {
            if pivotDue { try pivot(UnsafeBufferPointer(rebasing: s[(i + 1)...])) }
            return
        }
        // A comment after a statement ends it.
        var end = i
        while end < s.count && s[end] != 0x23 { end += 1 }
        let w = Self.words(UnsafeBufferPointer(rebasing: s[..<end]))
        guard let key = w.first else { return }
        let args = Array(w.dropFirst())
        pivotDue = false
        if Self.equal(s, key, "v") {
            guard args.count == 3 || args.count == 6 else { throw fail("v takes x y z, or x y z r g b") }
            guard positions.count < limits.vertices else { throw fail("more than \(limits.vertices) vertices") }
            positions.append(SIMD3(try coordinate(s, args[0]), try coordinate(s, args[1]), try coordinate(s, args[2])))
            if args.count == 6 {
                var c = SIMD3<Float>.zero
                for k in 0..<3 {
                    let x = try number(s, args[3 + k])
                    guard x >= -0.001 && x <= 1.001 else { throw fail("vertex colours are 0–1 (sRGB), not \(x)") }
                    c[k] = min(max(x, 0), 1)
                }
                colours.append(c)
                anyColour = true
            } else {
                colours.append(nil)
            }
        } else if Self.equal(s, key, "vt") {
            guard args.count == 2 || args.count == 3 else { throw fail("vt takes u v, or u v w") }
            guard uvs.count < limits.vertices else { throw fail("more than \(limits.vertices) texture coordinates") }
            uvs.append(SIMD2(try coordinate(s, args[0]), try coordinate(s, args[1])))
            if args.count == 3 {
                let w = try number(s, args[2])
                guard w >= -0.001 && w <= 1.001 else { throw fail("a texture coordinate's third number (how much it sways) is 0–1, not \(w)") }
                uvw.append(min(max(w, 0), 1))
                anyUVW = true
            } else {
                uvw.append(0)
            }
        } else if Self.equal(s, key, "vn") {
            guard args.count == 3 else { throw fail("vn takes x y z") }
            guard normals.count < limits.vertices else { throw fail("more than \(limits.vertices) normals") }
            let n = SIMD3(try coordinate(s, args[0]), try coordinate(s, args[1]), try coordinate(s, args[2]))
            let l = simd_length(n)
            normals.append(l > 1e-12 && l.isFinite ? n / l : SIMD3(0, 1, 0))
        } else if Self.equal(s, key, "f") {
            try face(s, args)
        } else if Self.equal(s, key, "usemtl") {
            guard args.count == 1, ModelNames.isValid(UnsafeBufferPointer(rebasing: s[args[0]])) else {
                throw fail("usemtl takes one name: 1–64 of A–Z a–z 0–9 _ - .")
            }
            material = text(s, args[0])
            if materials.insert(material).inserted, materials.count > limits.materials {
                throw fail("more than \(limits.materials) materials")
            }
        } else if Self.equal(s, key, "o") {
            guard args.count == 1, ModelNames.isValid(UnsafeBufferPointer(rebasing: s[args[0]])) else {
                throw fail("o takes one name: 1–64 of A–Z a–z 0–9 _ - .")
            }
            guard parts.count < limits.parts else { throw fail("more than \(limits.parts) parts") }
            parts.append(PartBuilder(name: text(s, args[0])))
            pivotDue = true
        } else if Self.equal(s, key, "g") || Self.equal(s, key, "s") || Self.equal(s, key, "mtllib") {
            return
        } else {
            let word = text(s, key.prefix(16))
            if !ignored.contains(word), ignored.count < 16 { ignored.append(word) }
        }
    }

    /// `# pivot x y z` and `# opens <way> <amount> [reach]`, straight after an `o`. Any other comment there is just a
    /// comment.
    private mutating func pivot(_ s: UnsafeBufferPointer<UInt8>) throws {
        let w = Self.words(s)
        guard let first = w.first else { return }
        if Self.equal(s, first, "pivot") {
            guard w.count == 4 else { throw fail("# pivot takes x y z") }
            parts[parts.count - 1].pivot = SIMD3(try coordinate(s, w[1]), try coordinate(s, w[2]), try coordinate(s, w[3]))
        } else if Self.equal(s, first, "opens") {
            guard w.count == 3 || w.count == 4, let way = OBJModel.Opening.Way(rawValue: text(s, w[1].prefix(8))) else {
                throw fail("# opens takes up, down, left, right or turn, how far (metres, or degrees for turn), and optionally how near a rider comes (metres)")
            }
            let amount = try number(s, w[2])
            guard way == .turn ? abs(amount) <= 360 : (amount > 0 && amount <= 50) else {
                throw fail(way == .turn ? "a door turns at most 360 degrees" : "a door slides 0–50 m")
            }
            var o = OBJModel.Opening(way: way, amount: amount)
            if w.count == 4 {
                o.reach = try number(s, w[3])
                guard o.reach >= 2 && o.reach <= 200 else { throw fail("a door opens for riders within 2–200 m") }
            }
            parts[parts.count - 1].opens = o
        }
    }

    /// A whole number in digits alone (up to 10 of them), or nil.
    private static func whole(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) -> Int? {
        var k = 0
        for i in r {
            guard s[i] >= 0x30 && s[i] <= 0x39 else { return nil }
            k = k * 10 + Int(s[i] - 0x30)
        }
        return k
    }

    private func index(_ s: UnsafeBufferPointer<UInt8>, _ r: Range<Int>, count: Int, what: String) throws -> Int32 {
        guard !r.isEmpty, r.count <= 10, let k = Self.whole(s, r) ?? Int(text(s, r)) else { throw fail("\"\(text(s, r.prefix(16)))\" isn't a \(what) number") }
        // From 1; a negative number counts back from the latest (-1 is the one just before).
        let i = k > 0 ? k - 1 : count + k
        guard k != 0, i >= 0, i < limits.vertices else { throw fail("\(what) \(k) doesn't exist (there are \(count) so far)") }
        return Int32(i)
    }

    private mutating func face(_ s: UnsafeBufferPointer<UInt8>, _ args: [Range<Int>]) throws {
        guard args.count >= 3 && args.count <= 8 else { throw fail("a face has 3 to 8 corners, not \(args.count)") }
        var corners: [Corner] = []
        corners.reserveCapacity(args.count)
        for r in args {
            // v, v/vt, v//vn or v/vt/vn.
            var fields = (0..<0, 0..<0, 0..<0), count = 0
            var a = r.lowerBound
            for k in r where s[k] == 0x2F {
                switch count { case 0: fields.0 = a..<k; case 1: fields.1 = a..<k; default: fields.2 = a..<k }
                count += 1
                a = k + 1
                if count > 2 { break }
            }
            switch count { case 0: fields.0 = a..<r.upperBound; case 1: fields.1 = a..<r.upperBound; default: fields.2 = a..<r.upperBound }
            count += 1
            guard count <= 3, !fields.0.isEmpty else { throw fail("a corner is v, v/vt, v//vn or v/vt/vn") }
            let v = try index(s, fields.0, count: positions.count, what: "vertex")
            var vt: Int32 = -1, vn: Int32 = -1
            if count >= 2, !fields.1.isEmpty { vt = try index(s, fields.1, count: uvs.count, what: "texture coordinate") }
            if count == 3 {
                guard !fields.2.isEmpty else { throw fail("a corner is v, v/vt, v//vn or v/vt/vn") }
                vn = try index(s, fields.2, count: normals.count, what: "normal")
            }
            corners.append(Corner(v: v, vt: vt, vn: vn))
        }
        let added = corners.count - 2
        guard triangles + added <= limits.triangles else { throw fail("more than \(limits.triangles) triangles") }
        triangles += added
        let p = parts.count - 1
        let slot: Int
        if let k = parts[p].slots[material] {
            slot = k
        } else {
            slot = parts[p].lists.count
            parts[p].slots[material] = slot
            parts[p].order.append(material)
            parts[p].lists.append([])
        }
        for k in 1..<(corners.count - 1) {
            parts[p].lists[slot].append(corners[0])
            parts[p].lists[slot].append(corners[k])
            parts[p].lists[slot].append(corners[k + 1])
        }
    }

    // MARK: The model

    mutating func finish() throws -> OBJModel {
        line = 0
        var model = OBJModel()
        for builder in parts {
            var part = OBJModel.Part(name: builder.name, pivot: builder.pivot)
            part.opens = builder.opens
            for (k, name) in builder.order.enumerated() where !builder.lists[k].isEmpty {
                part.meshes.append(try mesh(name, builder.lists[k]))
            }
            if !part.meshes.isEmpty { model.parts.append(part) }
        }
        guard model.triangles > 0 else { throw fail("the model has no faces") }
        model.warnings = ignored.map { "\"\($0)\" lines were ignored" }
        return model
    }

    private func srgbToLinear(_ c: SIMD3<Float>) -> SIMD3<Float> {
        func f(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return SIMD3(f(c.x), f(c.y), f(c.z))
    }

    private func mesh(_ material: String, _ corners: [Corner]) throws -> OBJModel.Mesh {
        var out = OBJModel.Mesh(material: material)
        var seen: [Corner: UInt32] = [:]
        var fromFile: [Bool] = []
        let textured = corners.contains { $0.vt >= 0 }
        for c in corners {
            guard Int(c.v) < positions.count else { throw fail("a face uses vertex \(c.v + 1), but there are \(positions.count)") }
            guard Int(c.vt) < uvs.count else { throw fail("a face uses texture coordinate \(c.vt + 1), but there are \(uvs.count)") }
            guard Int(c.vn) < normals.count else { throw fail("a face uses normal \(c.vn + 1), but there are \(normals.count)") }
            if let i = seen[c] { out.indices.append(i); continue }
            let i = UInt32(out.positions.count)
            seen[c] = i
            out.positions.append(positions[Int(c.v)])
            if anyColour { out.colors.append(colours[Int(c.v)].map(srgbToLinear) ?? .one) }
            if textured { out.uvs.append(c.vt >= 0 ? uvs[Int(c.vt)] : .zero) }
            if textured && anyUVW { out.sway.append(c.vt >= 0 ? uvw[Int(c.vt)] : 0) }
            out.normals.append(c.vn >= 0 ? normals[Int(c.vn)] : .zero)
            fromFile.append(c.vn >= 0)
            out.indices.append(i)
        }
        out.normalsFromFile = !fromFile.contains(false)
        if !out.normalsFromFile {
            // Each vertex without one: the mean of the faces round it, weighted by their areas.
            var sum = [SIMD3<Float>](repeating: .zero, count: out.positions.count)
            for t in stride(from: 0, to: out.indices.count, by: 3) {
                let a = Int(out.indices[t]), b = Int(out.indices[t + 1]), c = Int(out.indices[t + 2])
                let n = simd_cross(out.positions[b] - out.positions[a], out.positions[c] - out.positions[a])
                for k in [a, b, c] where !fromFile[k] { sum[k] += n }
            }
            for k in sum.indices where !fromFile[k] {
                let l = simd_length(sum[k])
                out.normals[k] = l > 1e-20 && l.isFinite ? sum[k] / l : SIMD3(0, 1, 0)
            }
        }
        return out
    }
}
