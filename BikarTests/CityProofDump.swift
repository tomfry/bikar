import Foundation
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Writes everything a real city's world draws (the city and its landmarks, the ridden bridges in the road's chunks, a
/// map's placements, and the map's table) as faces, so two versions of the engine can be compared face for face with
/// `Tools/proof/compare.swift`: a change meant to draw the same world is proved to. Only runs when asked:
///
///   TEST_RUNNER_BIKAR_PROOF=/some/dir xcodebuild test … -only-testing:BikarTests/CityProofDump
///
/// writes <dir>/<map>/<bucket>.bin (faces: 3 × position, 3 × colour, 3 × texture coordinates, all Float32) and
/// <dir>/<map>/meta.txt (the placed landmarks, crossings, banners, lamps, wheels and screens, as text).
private let proofOut = ProcessInfo.processInfo.environment["BIKAR_PROOF"]

@MainActor struct CityProofDump {
    static let maps = ["london", "clapham", "hydepark", "regents", "richmond"]
    static let slots = ["road", "glow", "props", "animated", "windows", "pools", "halos", "neon", "boards"]

    final class Writer {
        let dir: URL
        var files: [String: FileHandle] = [:]
        var counts: [String: Int] = [:]
        var meta: [String] = []
        init(_ dir: URL) throws {
            self.dir = dir
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        func handle(_ bucket: String) -> FileHandle {
            if let h = files[bucket] { return h }
            let url = dir.appendingPathComponent(bucket.replacingOccurrences(of: "/", with: "_") + ".bin")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let h = try! FileHandle(forWritingTo: url)
            files[bucket] = h
            return h
        }
        /// The faces of a geometry built by `MeshData.makeGeometry`, moved by `offset`.
        func add(_ bucket: String, _ box: GeometryBox?, offset: SIMD3<Float> = .zero) {
            guard let box else { return }
            var pos: [SIMD3<Float>] = [], col: [SIMD4<Float>] = [], uv: [SIMD2<Float>] = []
            let g = box.geometry
            for s in g.sources {
                let n = s.vectorCount
                s.data.withUnsafeBytes { raw in
                    for i in 0..<n {
                        let base = s.dataOffset + i * s.dataStride
                        func f(_ k: Int) -> Float { raw.load(fromByteOffset: base + 4 * k, as: Float.self) }
                        switch s.semantic {
                        case .vertex: pos.append(SIMD3(f(0), f(1), f(2)) + offset)
                        case .color: col.append(s.componentsPerVector == 4 ? SIMD4(f(0), f(1), f(2), f(3)) : SIMD4(f(0), f(1), f(2), 1))
                        case .texcoord: uv.append(SIMD2(f(0), f(1)))
                        default: break
                        }
                    }
                }
            }
            if col.count < pos.count { col += Array(repeating: SIMD4(1, 1, 1, 1), count: pos.count - col.count) }
            if uv.count < pos.count { uv += Array(repeating: .zero, count: pos.count - uv.count) }
            var out = Data()
            let corners = box.indices.map(Int.init)
            for t in stride(from: 0, to: corners.count - 2, by: 3) {
                let idx = corners[t..<(t + 3)]
                var face = [Float]()
                face.reserveCapacity(27)
                for k in idx { face += [pos[k].x, pos[k].y, pos[k].z] }
                for k in idx { face += [col[k].x, col[k].y, col[k].z, col[k].w] }
                for k in idx { face += [uv[k].x, uv[k].y] }
                face.withUnsafeBufferPointer { out.append(Data(buffer: $0)) }
            }
            counts[bucket, default: 0] += corners.count / 3
            handle(bucket).write(out)
        }
        func add(_ bucket: String, _ m: MeshData, offset: SIMD3<Float> = .zero) { add(bucket, m.makeGeometry(), offset: offset) }
        func line(_ s: String) { meta.append(s) }
        func close() throws {
            for (_, h) in files { try h.close() }
            let summary = counts.sorted { $0.key < $1.key }.map { "count \($0.key) \($0.value)" }
            try (meta + summary).joined(separator: "\n").appending("\n").write(to: dir.appendingPathComponent("meta.txt"), atomically: true, encoding: .utf8)
        }
    }

    static func f(_ v: SIMD3<Float>) -> String { String(format: "%.3f %.3f %.3f", v.x, v.y, v.z) }
    static func f(_ v: SIMD2<Float>) -> String { String(format: "%.3f %.3f", v.x, v.y) }

    static func art(_ a: RouteDressing.Art) -> String {
        switch a {
        case let .neon(t, s, c, checker): "neon \(t) \(s ?? "-") \(c) \(checker)"
        case let .words(a, b, c, u, g): "words \(a) \(b ?? "-") \(c) \(u) \(g)"
        case let .flat(t, s, fill, text): "flat \(t) \(s ?? "-") \(fill) \(text)"
        case let .fork(l, ls, r, rs, h): "fork \(l) \(ls) \(r) \(rs) \(h)"
        case let .bend(n, s): "bend \(n) \(s)"
        default: "\(a)"
        }
    }

    static func banners(_ out: Writer, _ prefix: String, _ list: [RouteDressing.Banner]) {
        for b in list {
            out.line("\(prefix)banner \(art(b.art)) at \(f(b.position)) yaw \(String(format: "%.4f", b.yaw)) size \(String(format: "%.3f %.3f", b.width, b.height))")
        }
    }

    /// The city's whole build (ride, or the table's when `clip`), into buckets named `prefix` + what it is.
    static func city(_ out: Writer, _ built: Landmarks.Built, _ prefix: String) {
        for c in built.chunks {
            for (i, g) in c.geos.enumerated() where i < slots.count { out.add(prefix + "slot-" + slots[i], g) }
            banners(out, prefix, c.banners)
        }
        for far in built.far.compactMap({ $0 }) {
            for (j, g) in far.enumerated() { out.add(prefix + "far-" + ["props", "animated", "windows"][j], g) }
        }
        for fine in built.fine {
            for (j, g) in fine.geos.enumerated() { out.add(prefix + "fine-" + ["props", "animated", "windows"][j], g) }
        }
        // Landmarks with a far version: in full and far, a node each.
        for p in built.pieces {
            for (j, g) in p.full.enumerated() { out.add(prefix + "fine-" + ["props", "animated", "windows"][j], g) }
            for (key, g) in p.textured { out.add(prefix + "fine-\(key)", g) }
            for (j, g) in p.far.enumerated() { out.add(prefix + "landmark-far-" + ["props", "animated", "windows"][j], g) }
        }
        out.add(prefix + "water", built.water)
        for wh in built.wheels {
            out.line("\(prefix)wheel hub \(f(wh.hub)) yaw \(String(format: "%.4f", wh.yaw)) turn \(wh.turn.periods) \(wh.turn.direction) \(wh.turn.vertical)")
            out.add(prefix + "wheel-props", wh.props, offset: wh.hub)
            out.add(prefix + "wheel-glow", wh.glow, offset: wh.hub)
        }
        for s in built.screens {
            out.line("\(prefix)screen centre \(f(s.centre))")
            out.add(prefix + "screen", s.geometry)
        }
        if let signs = built.signs {
            for (i, page) in signs.pages.enumerated() {
                out.line("\(prefix)signs page \(i): " + page.map { "\($0.name)|\($0.fill)|\($0.text)|\($0.serif)" }.joined(separator: "; "))
            }
            for m in signs.meshes { out.add(prefix + "signs-page\(m.page)", m.geo) }
        }
        if let occ = built.occluders {
            var sum: Double = 0, n = 0
            for j in 0..<occ.h { for i in 0..<occ.w { let t = occ.tops[j * occ.w + i]; if t.isFinite { sum += Double(t); n += 1 } } }
            out.line("\(prefix)occluders \(occ.w)x\(occ.h) at \(f(occ.origin)): \(n) cells, sum \(String(format: "%.2f", sum))")
        }
    }

    @Test(.enabled(if: proofOut != nil)) func dump() throws {
        let root = URL(fileURLWithPath: proofOut!, isDirectory: true)
        let only = ProcessInfo.processInfo.environment["BIKAR_PROOF_MAPS"].map { $0.split(separator: ",").map(String.init) }
        for id in only ?? Self.maps {
            let t0 = Date()
            let w = try #require(Atlas.world(id), "\(id)")
            let out = try Writer(root.appendingPathComponent(id))
            // Where everything stands.
            if let site = Landmarks.Site.make(w) {
                for p in site.placed {
                    out.line("placed \(p.kind) at \(Self.f(p.at)) y \(String(format: "%.3f", p.y)) low \(String(format: "%.3f", p.low)) yaw \(String(format: "%.4f", p.yaw)) rects "
                             + p.rects.map { "\(Self.f($0.centre))/\(Self.f($0.half))/\(String(format: "%.4f", $0.yaw))" }.joined(separator: " ")
                             + " extra \(p.extra.count)")
                }
                for x in site.crossings {
                    out.line(String(format: "crossing %.2f %.2f water %.2f %.2f mid %.2f", x.s0, x.s1, x.wa, x.wb, x.mid))
                }
                out.line("mall \(site.mallFrom.map { String(format: "%.2f", $0) } ?? "-") \(site.mallTo) towers \(site.towers.map { Self.f($0) }) skyscrapers \(site.skyscrapers.map { Self.f($0) })")
                out.line("park false river \(site.river != nil)")
                // The roadside's questions of it, along the route.
                let line = w.route.main
                var s = 0.0, mall = 0, bridge = 0
                var caps: [Float] = []
                while s < line.length {
                    if site.isMall(s) { mall += 1 }
                    if site.onBridge(s) { bridge += 1 }
                    let p = line.position(s)
                    caps.append(site.cap(60, at: p + SIMD2(30, 0)))
                    s += 25
                }
                out.line("roadside mall \(mall) onBridge \(bridge) caps \(caps.reduce(0, +))")
            }
            // The ride's city.
            Self.city(out, Landmarks.build(w), "")
            // The ridden bridges' road chunks (and whatever else is in them).
            if let site = Landmarks.Site.make(w), !site.crossings.isEmpty {
                let jobs = RouteDressing.jobs(w)
                for job in jobs where job.road == 0 && site.crossings.contains(where: { $0.s1 + 30 >= job.a && $0.s0 - 30 < job.b }) {
                    let ch = RouteDressing.buildChunk(w, job, units: .metric)
                    for (i, g) in ch.geos.enumerated() where i < Self.slots.count { out.add("dress-" + Self.slots[i], g) }
                    Self.banners(out, "dress-", ch.banners)
                    for l in ch.lamps { out.line("dress-lamp \(Self.f(l))") }
                }
            }
            // A map's placements (props.json).
            let placed = MapPlacements.build(w)
            for c in placed.cells {
                for (slot, box) in c.near { out.add("props-\(slot)", box, offset: c.centre) }
                for (slot, box) in c.far ?? [:] { out.add("props-far-\(slot)", box, offset: c.centre) }
                out.add("props-animated", c.animated)
            }
            out.add("props-water", placed.water)
            out.add("props-falls", placed.falls)
            for l in MapPlacementsProof.lamps(w) { out.line("props-lamp \(Self.f(l))") }
            // The table: the whole city, kept to it.
            if ["london", "richmond", "hydepark"].contains(id) {
                let r = w.route
                let lo = r.boundsLo, hi = r.boundsHi
                let pad = max((hi - lo).x, (hi - lo).y) * 0.02
                let centre = (lo + hi) / 2, half = max((hi - lo).x, (hi - lo).y) / 2 + pad
                Self.city(out, Landmarks.build(w, clip: (centre - SIMD2(repeating: half), centre + SIMD2(repeating: half)), trees: 1), "table-")
            }
            try out.close()
            print(String(format: "[proof] %@: %d buckets, %d faces, %.0f s", id, out.counts.count, out.counts.values.reduce(0, +), Date().timeIntervalSince(t0)))
        }
    }
}

/// The island's bridges, proved the same way: on each of Velora's maps, every road chunk with a bridge in it (a
/// viaduct where a road crosses the sea, an overpass where it crosses itself), all its meshes, banners and lamps; and
/// the models the map places itself (`IslandPlacedProof`), which the bridges become.
///
///   TEST_RUNNER_BIKAR_PROOF_ISLAND=/some/dir xcodebuild test … -only-testing:BikarTests/IslandProofDump
private let islandOut = ProcessInfo.processInfo.environment["BIKAR_PROOF_ISLAND"]

@MainActor struct IslandProofDump {
    /// The chunks of the map's roads that hold a bridge: a 2 m step on a bridge (and not in a tunnel), or an overpass.
    static func bridgeJobs(_ w: WorldModel) -> [RouteDressing.Job] {
        let roads = RouteDressing.roads(w)
        return RouteDressing.jobs(w).filter { job in
            let road = roads[job.road]
            var s = job.a
            while s < job.b {
                let p = road.line.point(s)
                if w.tunnelFrame(SIMD2(p.x, p.z)) == nil, w.bridgeFrame(SIMD2(p.x, p.z)) != nil { return true }
                s += 2
            }
            guard road.id < 1000 else { return false }
            let lo = road.offset + job.a, hi = road.offset + job.b
            return w.route.crossings.contains { $0.isBridge && $0.highS + Double($0.deckHalf) >= lo && $0.highS - Double($0.deckHalf) < hi }
        }
    }

    @Test(.enabled(if: islandOut != nil)) func dump() throws {
        let root = URL(fileURLWithPath: islandOut!, isDirectory: true)
        let only = ProcessInfo.processInfo.environment["BIKAR_PROOF_MAPS"].map { $0.split(separator: ",").map(String.init) }
        for id in only ?? MapLibrary.all.filter(\.isVelora).map(\.id) {
            let t0 = Date()
            let w = try #require(Atlas.world(id), "\(id)")
            let out = try CityProofDump.Writer(root.appendingPathComponent(id))
            let jobs = Self.bridgeJobs(w)
            out.line("jobs \(jobs.map { "\($0.road):\($0.k)" }.joined(separator: " "))")
            for job in jobs {
                let ch = RouteDressing.buildChunk(w, job, units: .metric)
                for (i, g) in ch.geos.enumerated() where i < CityProofDump.slots.count { out.add("dress-" + CityProofDump.slots[i], g) }
                CityProofDump.banners(out, "dress-", ch.banners)
                for l in ch.lamps { out.line("dress-lamp \(CityProofDump.f(l))") }
            }
            for ch in IslandPlacedProof.chunks(w) {
                for (i, g) in ch.geos.enumerated() where i < CityProofDump.slots.count { out.add("slot-" + CityProofDump.slots[i], g) }
            }
            try out.close()
            print(String(format: "[proof] %@: %d bridge chunks, %d buckets, %d faces, %.0f s", id, jobs.count, out.counts.count,
                         out.counts.values.reduce(0, +), Date().timeIntervalSince(t0)))
        }
    }
}

/// The models the island's maps place themselves (its baked bridges).
enum IslandPlacedProof {
    static func chunks(_ w: WorldModel) -> [RouteDressing.Chunk] { PlacedModels.make(w)?.chunks() ?? [] }
}

/// Lamps the map's placed models light the road with.
enum MapPlacementsProof {
    static func lamps(_ w: WorldModel) -> [SIMD3<Float>] { [] }
}
