import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Bakes a real city's bridges to models in its map folder, each where it stands, and places them in its landmark book
/// (`placed`): the decks of the crossings each route rides (with their lamps, which light the road), the structures
/// over them, and the bridges in the city's data the road doesn't cross. A bridge fits the road over it and the water
/// under it, so it's baked once per route it's on (and shared where two routes' are the same). This is `bikar map bake`
/// for the built-in maps: run it again after the road or the city's data changes.
/// The builders are BikarTests/BridgeTool.swift; which look each bridge has, by (part of) its name in the city's data,
/// is the map's own data (`Maps/<map>/tools/bridges.json`, `BridgeLooks`), so the tool names no bridge.
///
///   TEST_RUNNER_BIKAR_BAKE_BRIDGES="$PWD/Content" TEST_RUNNER_BIKAR_BAKE_BRIDGE_NOTES=/tmp/bridges.txt xcodebuild test … \
///     -only-testing:BikarTests/BridgeBake
///
/// It writes Maps/<map>/models/bridge-*.obj (their materials into the folder's materials.json) and the book's `placed`
/// list (Maps/<map>/landmarks.json, the rest of the book as it was).
///
/// It bakes at the relief the world is drawn at (`RouteMap.relief`, 2× true), so each bridge meets the
/// drawn road and water; baked at another, the decks miss the road. After a bake, look at the bridges, then put the
/// relief (`relief`) and the new files' SHA-256 in BikarTests/Fixtures/models-proved.json: `ModelSwitchTests`'
/// `theBakesAreAtTheDrawnRelief` fails while the relief there isn't the one the world is drawn at.
private let bridgesOut = ProcessInfo.processInfo.environment["BIKAR_BAKE_BRIDGES"]
private let bridgeNotes = ProcessInfo.processInfo.environment["BIKAR_BAKE_BRIDGE_NOTES"]
/// How near a route a bridge it doesn't ride must stand to be fitted to that route's own ground (metres from its line;
/// `BIKAR_BAKE_RANGE` changes it). Further off, the route draws one of the other routes' copies: the fit to the ground
/// can't be seen from there, and each copy is most of a megabyte of the map's 64 MB (1.5 km keeps London near 54 MB
/// with the City Loop's bridges; 2.5 km would take it to about 62 MB).
private let fittedRange = Double(ProcessInfo.processInfo.environment["BIKAR_BAKE_RANGE"] ?? "") ?? 1500

/// A kit as OBJ, as the world draws it: `OBJExport.kit` (lit, windows, glow, halos, what moves, water), and also what
/// a bridge has: the faces built of a building material (`build`), its pools of light (`light`) and its lamps
/// (`lamplight`, a triangle at each).
enum BakeExport {
    static func kit(_ k: Landmarks.Kit) -> OBJExport.Result {
        var plain = k
        plain.props = MeshData()
        var built: [SIMD2<Float>: MeshData] = [:]
        for t in stride(from: 0, to: k.props.indices.count, by: 3) {
            let ids = (0..<3).map { Int(k.props.indices[t + $0]) }
            let uv = k.props.uvs[ids[0]]
            let target = uv.y < -15.5 ? uv : nil
            var m = target.map { built[$0] ?? MeshData() } ?? plain.props
            let base = UInt32(m.positions.count)
            for i in ids {
                m.positions.append(k.props.positions[i])
                m.colors.append(k.props.colors[i])
                m.uvs.append(target == nil ? .zero : k.props.uvs[i])
                if k.props.normals.count == k.props.positions.count { m.normals.append(k.props.normals[i]) }
            }
            m.indices += [base, base + 1, base + 2]
            if let target { built[target] = m } else { plain.props = m }
        }
        var r = OBJExport.kit(plain)
        func mesh(_ m: MeshData, _ name: String, uv: Bool) -> OBJModel.Mesh {
            var o = OBJModel.Mesh(material: name)
            o.positions = m.positions
            o.colors = m.colors.map { simd_clamp(SIMD3($0.x, $0.y, $0.z), .zero, .one) }
            if uv { o.uvs = m.uvs }
            o.indices = m.indices
            return o
        }
        if r.model.parts.isEmpty { r.model.parts = [OBJModel.Part(name: nil)] }
        for (uv, m) in built.sorted(by: { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }) {
            let wall = Int(uv.x.rounded(.down)), roof = Int((-uv.y - 16.5).rounded())
            let seed = ((uv.x - Float(wall) - 0.25) / 0.5 * 10_000).rounded() / 10_000
            let names = ModelMaterials.buildMaterials
            let name = "build-\(names[wall])-\(names[roof])-\(Int(seed * 10_000))"
            r.model.parts[0].meshes.append(mesh(m, name, uv: false))
            r.materials[name] = ModelMaterials.Material(build: ModelMaterials.Build(wall: names[wall], roof: names[roof], seed: seed))
        }
        if !k.pools.isEmpty {
            r.model.parts[0].meshes.append(mesh(k.pools, "light", uv: true))
            r.materials["light"] = ModelMaterials.Material(doubleSided: true)
        }
        if !k.lamps.isEmpty {
            var o = OBJModel.Mesh(material: "lamplight")
            for p in k.lamps {
                let i = UInt32(o.positions.count)
                o.positions += [p, p, p]
                o.colors += [.one, .one, .one]
                o.indices += [i, i + 1, i + 2]
            }
            r.model.parts[0].meshes.append(o)
            r.materials["lamplight"] = ModelMaterials.Material()
        }
        return r
    }

    /// A road chunk's meshes (what a bridge's deck drew) as a kit.
    static func kit(_ ch: RouteDressing.Chunk) -> Landmarks.Kit {
        var k = Landmarks.Kit()
        k.props = ch.props
        k.glow = ch.glow
        k.halos = ch.halos
        k.windows = ch.windows
        k.animated = ch.animated
        k.pools = ch.pools
        k.lamps = ch.lamps
        return k
    }

    /// A kit moved by `t`.
    static func moved(_ k: Landmarks.Kit, _ t: simd_float4x4) -> Landmarks.Kit {
        var out = Landmarks.Kit()
        out.append(k, t)
        return out
    }

    /// A bake kit as OBJ: its kit as `kit(_:)` writes it, then its faces by what they're made of, each mesh in its own
    /// material (its faces' vertex colours their shade).
    static func kit(_ b: BakeKit) -> OBJExport.Result {
        var r = kit(b.kit)
        if r.model.parts.isEmpty { r.model.parts = [OBJModel.Part(name: nil)] }
        for name in b.named.keys.sorted() {
            guard let m = b.named[name], !m.isEmpty else { continue }
            var o = OBJModel.Mesh(material: name)
            o.positions = m.positions
            o.colors = m.colors.map { simd_clamp(SIMD3($0.x, $0.y, $0.z), .zero, .one) }
            o.indices = m.indices
            r.model.parts[0].meshes.append(o)
            r.materials[name] = b.materials[name] ?? ModelMaterials.Material()
        }
        return r
    }

    /// A bake kit moved by `t`.
    static func moved(_ b: BakeKit, _ t: simd_float4x4) -> BakeKit {
        var out = BakeKit(kit: moved(b.kit, t), materials: b.materials)
        for (name, m) in b.named {
            var moved = MeshData()
            moved.append(m, t)
            out.named[name] = moved
        }
        return out
    }
}

/// What the bake writes for a model whose faces are sorted by what they're made of: `kit` as any landmark's (its
/// windows, glows, halos and pools of light, and `props` for faces in the folder's `plain`), and `named`, the lit faces
/// by material, each drawn in `materials`' colour (or built of its building material) times its faces' vertex colours,
/// which only shade it. The bake writes those materials into the folder's materials.json as the model's own
/// (`<model>/<name>`), so nothing else in the folder changes with them, and changing one there repaints the model.
struct BakeKit {
    var kit = Landmarks.Kit()
    var named: [String: MeshData] = [:]
    var materials: [String: ModelMaterials.Material] = [:]
}

/// Writes models into a map folder (`Maps/<folder>/models/`), their materials merged into the folder's materials.json.
final class BakeFolder {
    let dir: URL
    var materials: ModelMaterials
    var written: [String: String] = [:]
    init(_ resources: URL, _ folder: String) throws {
        dir = resources.appendingPathComponent("Maps").appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        materials = (try? Data(contentsOf: dir.appendingPathComponent("materials.json"))).flatMap { try? ModelMaterials.read($0) } ?? ModelMaterials()
    }

    /// The model's text without its header (to tell two bakes apart).
    static func body(_ model: OBJModel) -> String { OBJWriter.write(model, header: [], precision: .decimals(4)) }

    /// A model's text with each vertex written once: the writer gives every face its own corners, and a baked bridge
    /// or landmark repeats most of them (the faces are drawn flat either way, so sharing them changes nothing drawn).
    static func compact(_ text: String) -> String {
        var index: [Substring: Int] = [:]
        var remap: [Int] = [0]
        var out: [Substring] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        out.reserveCapacity(lines.count)
        for line in lines {
            if line.hasPrefix("v ") {
                if let had = index[line] { remap.append(had) } else {
                    index[line] = index.count + 1
                    remap.append(index.count)
                    out.append(line)
                }
            } else if line.hasPrefix("f ") {
                let corners = line.dropFirst(2).split(separator: " ").map { c -> String in
                    let parts = c.split(separator: "/", omittingEmptySubsequences: false)
                    guard let v = Int(parts[0]), v > 0, v < remap.count else { return String(c) }
                    return ([String(remap[v])] + parts.dropFirst().map(String.init)).joined(separator: "/")
                }
                out.append(Substring("f " + corners.joined(separator: " ")))
            } else {
                out.append(line)
            }
        }
        return out.joined(separator: "\n")
    }

    /// `own`: the materials that are the model's own (`BakeKit.named`), written as `<name>/<material>`.
    func write(_ name: String, _ r: OBJExport.Result, header: [String], own: Set<String> = []) throws {
        let text = Self.compact(OBJWriter.write(r.model, header: header, precision: .decimals(4)))
        try text.write(to: dir.appendingPathComponent("models").appendingPathComponent(name + ".obj"), atomically: true, encoding: .utf8)
        // It reads back as the game reads it.
        _ = try OBJModel.read(Data(text.utf8))
        written[name] = text
        for (m, mat) in r.materials {
            if own.contains(m) {
                materials.materials[name + "/" + m] = mat
            } else if let had = materials.materials[m] {
                if had != mat { materials.materials[name + "/" + m] = mat }
            } else {
                materials.materials[m] = mat
            }
        }
    }

    func finish() throws {
        let data = materials.encoded()
        _ = try ModelMaterials.read(data)
        try data.write(to: dir.appendingPathComponent("materials.json"), options: .atomic)
    }
}

@MainActor struct BridgeBake {
    static let london = ["london", "clapham", "hydepark", "regents", "city"]

    /// A baked model's name without the number that tells its copies apart (`battersea-bridge-3` → `battersea-bridge`).
    static func family(_ model: String) -> String {
        guard let dash = model.lastIndex(of: "-"), Int(model[model.index(after: dash)...]) != nil else { return model }
        return String(model[..<dash])
    }

    /// The nearest a route's line comes to a point, in the map's metres.
    static func distance(_ line: [SIMD2<Double>], _ p: SIMD2<Double>) -> Double {
        var best = Double.greatestFiniteMagnitude
        for i in line.indices {
            let a = line[i], b = line[(i + 1) % line.count], d = b - a
            let t = simd_clamp(simd_dot(p - a, d) / max(simd_length_squared(d), 1e-9), 0, 1)
            best = min(best, simd_distance(a + d * t, p))
        }
        return best
    }

    /// Which bridge a crossing is: the ridden bridge in the city's data nearest its middle (its look by that name, else
    /// the map's ridden default), or a lake's.
    static func crossings(_ w: WorldModel, _ site: Landmarks.Site, _ looks: BridgeLooks) -> [(x: Landmarks.BridgeCrossing, name: String)] {
        site.crossings.map { x in
            var r = looks.riddenDefault
            var name = "river crossing"
            let p = w.route.main.position(x.mid)
            if x.overLake {
                r.style = Landmarks.lakeBridgeStyle
                let design = w.course.request.design
                let u = x.s0 / w.route.main.length
                name = design.streets.last(where: { $0.u <= u + 1e-6 })?.name ?? "lake bridge"
            } else if let city = w.city {
                func mid2(_ l: [SIMD2<Float>]) -> SIMD2<Float> { l.isEmpty ? .zero : (l[0] + l[l.count - 1]) / 2 }
                if let br = city.bridges.filter({ $0.ridden }).min(by: { simd_distance(mid2($0.line), p) < simd_distance(mid2($1.line), p) }) {
                    if simd_distance(mid2(br.line), p) < 220, let own = looks.ridden(named: br.name) { r = own }
                    if simd_distance(mid2(br.line), p) < 300 { name = br.name }
                }
            }
            return (Landmarks.BridgeCrossing(s0: x.s0, s1: x.s1, wa: x.wa, wb: x.wb, mid: x.mid, style: r.style,
                                             carriage: r.carriage, outside: r.outside, extras: r.extras), name)
        }
    }

    /// The map's metres (its data's) for a point of the route's world.
    static func metres(_ w: WorldModel, _ p: SIMD2<Float>) -> SIMD2<Double> {
        let design = w.course.request.design
        let u = (SIMD2<Double>(Double(p.x), Double(p.y)) + w.route.centre) / w.route.scale
        return u * design.dataSize + design.dataLo
    }

    @Test(.enabled(if: bridgesOut != nil)) func bake() throws {
        let res = URL(fileURLWithPath: bridgesOut!, isDirectory: true)
        let folder = try BakeFolder(res, "london")
        let looks = try BridgeLooks.of("london", resources: res)
        var notes: [String] = []
        // Every model baked, by its text without a header, so two routes' the same are one file.
        var byBody: [String: String] = [:]
        var placed: [(model: String, far: String?, routes: [String], at: SIMD2<Double>, y: Double, table: Bool)] = []
        // The bridges left for another route's copy: out of the route's range.
        var far: [(name: String, kit: Landmarks.Kit, at: SIMD2<Float>, route: String, w: WorldModel, d: Double)] = []
        var used = Set<String>()
        func emit(_ kit: Landmarks.Kit, far: Landmarks.Kit? = nil, at: SIMD2<Float>, name: String, route: String, w: WorldModel, table: Bool) throws {
            try emitBaked(BakeKit(kit: kit), far: far.map { BakeKit(kit: $0) }, at: at, name: name, route: route, w: w, table: table)
        }
        func emitBaked(_ kit: BakeKit, far: BakeKit? = nil, at: SIMD2<Float>, name: String, route: String, w: WorldModel, table: Bool) throws {
            let origin = simd_float4x4.place(SIMD3(-at.x, 0, -at.y))
            let r = BakeExport.kit(BakeExport.moved(kit, origin))
            let body = BakeFolder.body(r.model)
            let m = Self.metres(w, at)
            var farName: String?
            if let far {
                let fr = BakeExport.kit(BakeExport.moved(far, origin))
                let fb = BakeFolder.body(fr.model)
                if let had = byBody[fb] { farName = had } else {
                    var n = ModelExportList.slug(name) + "-far"
                    var k = 2
                    while used.contains(n) { n = ModelExportList.slug(name) + "-far-\(k)"; k += 1 }
                    used.insert(n)
                    try folder.write(n, fr, header: ["\(n): \(name), its far version, baked where it stands (BikarTests/BridgeBake.swift)."],
                                     own: Set(far.named.keys))
                    byBody[fb] = n
                    farName = n
                }
            }
            if let had = byBody[body], let i = placed.firstIndex(where: { $0.model == had && simd_distance($0.at, m) < 0.01 }) {
                placed[i].routes.append(route)
                return
            }
            var n = ModelExportList.slug(name)
            var k = 2
            while used.contains(n) { n = ModelExportList.slug(name) + "-\(k)"; k += 1 }
            used.insert(n)
            try folder.write(n, r, header: [
                "\(n): \(name), baked where it stands over the water and under the road (BikarTests/BridgeBake.swift).",
                "\(r.model.triangles) triangles; its materials are in the folder's materials.json.",
            ], own: Set(kit.named.keys))
            byBody[body] = n
            placed.append((n, farName, [route], m, 0, table))
            notes.append("\(n) (\(r.model.triangles) triangles\(farName.map { ", far \($0)" } ?? "")) on \(route) at \(m)")
        }
        for id in Self.london {
            let w = try #require(Atlas.world(id), "\(id)")
            let site = try #require(Landmarks.Site.make(w), "\(id): no site")
            let jobs = RouteDressing.jobs(w)
            for (x, name) in Self.crossings(w, site, looks) {
                // The deck: what the road's chunks drew over the water, chunk by chunk.
                var ch = RouteDressing.Chunk()
                for job in jobs where job.road == 0 && x.s1 + 30 >= job.a && x.s0 - 30 < job.b {
                    Landmarks.riverBridge(&ch, w, w.route.main, x, looks: looks, from: job.a, to: job.b)
                }
                let mid = w.route.main.position(x.mid)
                let deck = BakeExport.kit(ch)
                if !(deck.props.isEmpty && deck.glow.isEmpty && deck.halos.isEmpty) {
                    try emit(deck, at: mid, name: name + " deck", route: id, w: w, table: false)
                }
                // What the city drew over it: a suspension bridge's towers and cables, a lake bridge whole.
                if x.style == "suspension" {
                    var kit = Landmarks.Kit()
                    Landmarks.CityBuild.suspensionBridge(&kit, w, [Float(x.mid), Float(x.wa), Float(x.wb)])
                    try emit(kit, at: mid, name: name, route: id, w: w, table: true)
                } else if x.style == "bascule" {
                    var kit = BakeKit(), lite = BakeKit()
                    Landmarks.CityBuild.towerBridge(&kit, far: &lite, w, x)
                    try emitBaked(kit, far: lite, at: mid, name: name, route: id, w: w, table: true)
                } else if x.style == Landmarks.lakeBridgeStyle {
                    var kit = Landmarks.Kit(), lite = Landmarks.Kit()
                    Landmarks.lakeBridge(&kit, far: &lite, w, x)
                    try emit(kit, far: lite, at: mid, name: name, route: id, w: w, table: true)
                }
            }
            // The bridges the road doesn't cross, from the city's data: fitted to this route's ground if they stand
            // within `fittedRange` of its line; further off, left for another route's copy (below).
            if let city = w.city {
                var kits: [(Landmarks.Kit, SIMD2<Float>)] = []
                Landmarks.CityBuild.otherBridges(w, city, looks: looks) { kit, at in kits.append((kit, at)) }
                let named = city.bridges.filter { !$0.ridden && $0.line.count >= 2 }
                var line: [SIMD2<Double>] = []
                var s = 0.0
                while s < w.route.main.length { line.append(Self.metres(w, w.route.main.position(s))); s += 20 }
                for (i, (kit, at)) in kits.enumerated() {
                    let name = i < named.count ? named[i].name : "railway bridge"
                    let d = Self.distance(line, Self.metres(w, at))
                    if d > fittedRange {
                        far.append((name.isEmpty ? "river bridge" : name, kit, at, id, w, d))
                        continue
                    }
                    try emit(kit, at: at, name: name.isEmpty ? "river bridge" : name, route: id, w: w, table: true)
                }
            }
        }
        // A bridge out of every route's range is still baked once, for the route nearest it.
        for f in far where !placed.contains(where: { Self.family($0.model) == ModelExportList.slug(f.name) && simd_distance($0.at, Self.metres(f.w, f.at)) < 60 }) {
            let nearest = far.filter { $0.name == f.name && simd_distance(Self.metres($0.w, $0.at), Self.metres(f.w, f.at)) < 60 }.min { $0.d < $1.d }!
            if nearest.route == f.route {
                try emit(f.kit, at: f.at, name: f.name, route: f.route, w: f.w, table: true)
            }
        }
        // Every route draws every bridge: where it has no copy of its own (a bridge out of its range, or one another
        // route rides), it draws the first route's copy, its deck and what stands on it alike.
        var shared: [String] = []
        for i in placed.indices {
            let fam = Self.family(placed[i].model)
            let copies = placed.indices.filter { Self.family(placed[$0].model) == fam && simd_distance(placed[$0].at, placed[i].at) < 60 }
            guard copies.first == i else { continue }
            let have = Set(copies.flatMap { placed[$0].routes })
            let missing = Self.london.filter { !have.contains($0) }
            if !missing.isEmpty {
                placed[i].routes += missing
                shared.append("\(placed[i].model) also on \(missing.joined(separator: ", "))")
            }
        }
        try folder.finish()
        // The copies no route draws any more: the last bake's that this one didn't write.
        let oldBook = try? LandmarkBook.read(Data(contentsOf: res.appendingPathComponent("Maps/london/landmarks.json")))
        let kept = Set(placed.flatMap { [$0.model] + ($0.far.map { [$0] } ?? []) })
        var gone: [String] = []
        for p in oldBook?.placed ?? [] {
            for m in [p.model] + (p.far.map { [$0] } ?? []) where !kept.contains(m) && !gone.contains(m) {
                try? FileManager.default.removeItem(at: folder.dir.appendingPathComponent("models").appendingPathComponent(m + ".obj"))
                gone.append(m)
            }
        }
        notes += shared + gone.map { "\($0) removed: no route draws it now" }
        // The book's placed list: written into landmarks.json, the rest of the book as it is.
        let bookURL = res.appendingPathComponent("Maps/london/landmarks.json")
        var text = try String(contentsOf: bookURL, encoding: .utf8)
        func n(_ x: Double) -> String { JSONValue.canonicalNumber((x * 10_000).rounded() / 10_000) }
        let lines = placed.map { p -> String in
            let far = p.far.map { ", \"far\": \"\($0)\"" } ?? ""
            let routes = p.routes.map { "\"\($0)\"" }.joined(separator: ", ")
            let table = p.table ? "" : ", \"table\": false"
            // (Its footway's measured by hand: kept from the book as it was.)
            let walk = oldBook?.placed.first { $0.model == p.model }?.footway
            let footway = walk.map { ", \"footway\": [\(n($0.x)), \(n($0.y))]" } ?? ""
            return "    { \"model\": \"\(p.model)\"\(far), \"routes\": [\(routes)], \"at\": [\(n(p.at.x)), \(n(p.at.y))], \"y\": \(n(p.y))\(table)\(footway) }"
        }
        let list = "  \"placed\": [\n" + lines.joined(separator: ",\n") + "\n  ]"
        if let a = text.range(of: "  \"placed\": [") {
            let end = text.range(of: "\n  ]", range: a.upperBound..<text.endIndex)!
            text.replaceSubrange(a.lowerBound..<end.upperBound, with: list)
        } else {
            let close = text.range(of: "}", options: .backwards)!
            let body = text[..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            text = body + ",\n" + list + "\n}\n"
        }
        _ = try LandmarkBook.read(Data(text.utf8))
        try text.write(to: bookURL, atomically: true, encoding: .utf8)
        if let out = bridgeNotes { try notes.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8) }
        for l in notes { print("[bridges] \(l)") }
        print("[bridges] baked at relief \(RouteMap.relief): put it in BikarTests/Fixtures/models-proved.json (`relief`) with the new hashes")
    }
}
