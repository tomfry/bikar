// compare.swift: two dumps of a world's faces (BikarTests/CityProofDump.swift), compared face for face.
//
//   swiftc -O Tools/proof/compare.swift -o /tmp/compare && /tmp/compare <before>/<map> <after>/<map> [tolerance metres]
//
// The faces are grouped by how they're drawn and when (the near view: the city's chunks and cells, the road's chunks
// and a map's placements; the far view; the map's table), so a thing that moves from one part of the engine to another
// (a bridge from the road's chunks to a placed model) is still the same faces. Each face of one dump must have a face
// in the other with the same corners in the same turn (from any corner), colours and texture coordinates, to within
// the tolerance; what's left over on either side is listed by where it is, in 50 m squares.
import Foundation
import simd

struct Face {
    var v: [Float]   // 27: 3 × xyz, 3 × rgba, 3 × uv
    var centre: SIMD3<Float> { SIMD3((v[0] + v[3] + v[6]) / 3, (v[1] + v[4] + v[7]) / 3, (v[2] + v[5] + v[8]) / 3) }
    func p(_ k: Int) -> SIMD3<Float> { SIMD3(v[3 * k], v[3 * k + 1], v[3 * k + 2]) }
    func c(_ k: Int) -> SIMD4<Float> { SIMD4(v[9 + 4 * k], v[10 + 4 * k], v[11 + 4 * k], v[12 + 4 * k]) }
    func t(_ k: Int) -> SIMD2<Float> { SIMD2(v[21 + 2 * k], v[22 + 2 * k]) }
}

func load(_ url: URL) -> [Face] {
    guard let data = try? Data(contentsOf: url) else { return [] }
    let n = data.count / 108
    var out: [Face] = []
    out.reserveCapacity(n)
    data.withUnsafeBytes { raw in
        let f = raw.bindMemory(to: Float.self)
        for i in 0..<n { out.append(Face(v: Array(f[(27 * i)..<(27 * i + 27)]))) }
    }
    return out
}

/// Which view and material a bucket's faces belong to.
func group(_ bucket: String) -> String {
    var b = bucket
    var view = "near"
    if b.hasPrefix("table-") { view = "table"; b.removeFirst(6) }
    for pre in ["slot-", "fine-", "dress-", "props-far-", "props-"] where b.hasPrefix(pre) {
        if pre == "props-far-" { view = view == "table" ? "table-far" : "far" }
        b.removeFirst(pre.count)
        break
    }
    if b.hasPrefix("far-") { view = view == "table" ? "table-far" : "far"; b.removeFirst(4) }
    return view + ":" + b
}

/// Whether `b`'s corners, taken from `rot` (and backwards with `flip`: the engine draws both sides of every face, so a
/// face turned over is the same face), match `a`'s.
func same(_ a: Face, _ b: Face, rot: Int, flip: Bool = false, tol: Float) -> Bool {
    for k in 0..<3 {
        let j = flip ? (rot - k + 3) % 3 : (k + rot) % 3
        let d = a.p(k) - b.p(j)
        if max(abs(d.x), abs(d.y), abs(d.z)) > tol { return false }
        let ca = a.c(k), cb = b.c(j)
        let dc = ca - cb
        let scale = max(1, max(abs(ca.x), abs(ca.y), abs(ca.z), abs(ca.w)))
        if max(abs(dc.x), abs(dc.y), abs(dc.z), abs(dc.w)) > 3e-3 * scale { return false }
        let ta = a.t(k), tb = b.t(j)
        let dt = ta - tb
        let ts = max(1, max(abs(ta.x), abs(ta.y))) * 2e-4 + 2e-3
        if max(abs(dt.x), abs(dt.y)) > ts { return false }
    }
    return true
}

let args = CommandLine.arguments
guard args.count >= 3 else { print("compare <dirA> <dirB> [tolerance]"); exit(2) }
let dirA = URL(fileURLWithPath: args[1]), dirB = URL(fileURLWithPath: args[2])
let tol = args.count > 3 ? Float(args[3]) ?? 0.005 : 0.005
let fm = FileManager.default
func buckets(_ d: URL) -> [String] {
    ((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).filter { $0.hasSuffix(".bin") }.map { String($0.dropLast(4)) }
}
var groups: [String: (a: [String], b: [String])] = [:]
for b in buckets(dirA) { groups[group(b), default: ([], [])].a.append(b) }
for b in buckets(dirB) { groups[group(b), default: ([], [])].b.append(b) }
var bad = 0
for (name, g) in groups.sorted(by: { $0.key < $1.key }) {
    let A = g.a.flatMap { load(dirA.appendingPathComponent($0 + ".bin")) }
    let B = g.b.flatMap { load(dirB.appendingPathComponent($0 + ".bin")) }
    let cell: Float = max(tol * 4, 0.02)
    func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)), Int32((p.z / cell).rounded(.down))) }
    var grid: [SIMD3<Int32>: [Int]] = [:]
    grid.reserveCapacity(B.count)
    for (i, f) in B.enumerated() { grid[key(f.centre), default: []].append(i) }
    var used = [Bool](repeating: false, count: B.count)
    var missing: [Int] = []
    for (i, f) in A.enumerated() {
        let k = key(f.centre)
        var found = false
        search: for dx: Int32 in -1...1 { for dy: Int32 in -1...1 { for dz: Int32 in -1...1 {
            for j in grid[k &+ SIMD3(dx, dy, dz)] ?? [] where !used[j] {
                for rot in 0..<6 where same(f, B[j], rot: rot % 3, flip: rot >= 3, tol: tol) {
                    used[j] = true
                    found = true
                    break search
                }
            }
        } } }
        if !found { missing.append(i) }
    }
    var extra = used.indices.filter { !used[$0] }
    // A quad split along its other diagonal (a part turned round) is the same quad: pair the leftover triangles of each
    // side into quads (two that share an edge) and match the quads by their four corners.
    func quads(_ faces: [Face], _ idx: [Int]) -> [(Int, Int, [(SIMD3<Float>, SIMD4<Float>, SIMD2<Float>)])] {
        var out: [(Int, Int, [(SIMD3<Float>, SIMD4<Float>, SIMD2<Float>)])] = []
        var taken = Set<Int>()
        // Triangles by their corners (on a grid as fine as the tolerance), to find the one sharing an edge.
        var byCorner: [SIMD3<Int32>: [Int]] = [:]
        let vc = max(tol * 2, 0.002)
        func ck(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>(Int32((p.x / vc).rounded(.down)), Int32((p.y / vc).rounded(.down)), Int32((p.z / vc).rounded(.down))) }
        for i in idx { for q in 0..<3 { byCorner[ck(faces[i].p(q)), default: []].append(i) } }
        for i in idx where !taken.contains(i) {
            var partner: Int?
            var seen = Set<Int>()
            outer: for q in 0..<3 {
                let k = ck(faces[i].p(q))
                for dx: Int32 in -1...1 { for dy: Int32 in -1...1 { for dz: Int32 in -1...1 {
                    for j in byCorner[k &+ SIMD3(dx, dy, dz)] ?? [] where j != i && !taken.contains(j) && seen.insert(j).inserted {
                        var shared = 0
                        for p in 0..<3 { for r in 0..<3 where simd_distance(faces[i].p(p), faces[j].p(r)) <= tol { shared += 1 } }
                        if shared == 2 { partner = j; break outer }
                    }
                } } }
            }
            guard let j = partner else { continue }
            taken.insert(i); taken.insert(j)
            var corners: [(SIMD3<Float>, SIMD4<Float>, SIMD2<Float>)] = (0..<3).map { (faces[i].p($0), faces[i].c($0), faces[i].t($0)) }
            for q in 0..<3 where !corners.contains(where: { simd_distance($0.0, faces[j].p(q)) <= tol }) { corners.append((faces[j].p(q), faces[j].c(q), faces[j].t(q))) }
            if corners.count == 4 { out.append((i, j, corners)) }
        }
        return out
    }
    if !missing.isEmpty && !extra.isEmpty && missing.count < 200_000 {
        let qa = quads(A, missing), qb = quads(B, extra)
        var usedB = [Bool](repeating: false, count: qb.count)
        var goneA = Set<Int>(), goneB = Set<Int>()
        for (i, j, ca) in qa {
            for (n, (k, l, cb)) in qb.enumerated() where !usedB[n] {
                let all = ca.allSatisfy { a in cb.contains { b in simd_distance(a.0, b.0) <= tol && max(abs(a.1.x - b.1.x), abs(a.1.y - b.1.y), abs(a.1.z - b.1.z)) <= 3e-3 * max(1, a.1.x, a.1.y, a.1.z) } }
                if all { usedB[n] = true; goneA.insert(i); goneA.insert(j); goneB.insert(k); goneB.insert(l); break }
            }
        }
        missing.removeAll { goneA.contains($0) }
        extra.removeAll { goneB.contains($0) }
    }
    let ok = missing.isEmpty && extra.isEmpty
    if !ok { bad += 1 }
    print("\(ok ? "same" : "DIFF") \(name): \(A.count) before, \(B.count) after\(ok ? "" : ", \(missing.count) gone, \(extra.count) new")")
    if !ok {
        func where_(_ faces: [Face], _ idx: [Int], _ label: String) {
            var cells: [SIMD2<Int32>: (Int, SIMD3<Float>)] = [:]
            for i in idx {
                let c = faces[i].centre
                let k = SIMD2<Int32>(Int32((c.x / 50).rounded(.down)), Int32((c.z / 50).rounded(.down)))
                let e = cells[k] ?? (0, c)
                cells[k] = (e.0 + 1, e.1)
            }
            for (k, e) in cells.sorted(by: { $0.value.0 > $1.value.0 }).prefix(8) {
                print(String(format: "     %@ %d faces in the square at %d, %d (e.g. %.2f %.2f %.2f)", label, e.0, k.x * 50, k.y * 50, e.1.x, e.1.y, e.1.z))
            }
            if let i = idx.first {
                let f = faces[i]
                print("     \(label) sample: " + (0..<3).map { k in String(format: "(%.3f %.3f %.3f | %.3f %.3f %.3f %.3f | %.4f %.4f)", f.p(k).x, f.p(k).y, f.p(k).z, f.c(k).x, f.c(k).y, f.c(k).z, f.c(k).w, f.t(k).x, f.t(k).y) }.joined(separator: " "))
            }
        }
        where_(A, missing, "gone")
        where_(B, extra, "new ")
    }
}
print(bad == 0 ? "ALL SAME (\(groups.count) groups, tolerance \(tol) m)" : "\(bad) of \(groups.count) groups differ")
exit(bad == 0 ? 0 : 1)
