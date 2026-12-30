import Foundation
import Metal
import SceneKit
import Testing
import UIKit
import Vision
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The roads' furniture from its models (`Furniture`, `Base/furniture.json`): every arch the race plans is up with its own
/// words, on the ground at both feet and over the whole road; the lamps light the road where they did; and each piece is
/// drawn by how near it is.
@Suite(.serialized) struct FurnitureTests {
    static func world(_ map: String, _ mode: SoloMode) -> WorldModel {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: map)
        var plan = SoloPlan()
        plan.mode = mode
        plan.raceLaps = 2
        req.solo = plan
        return WorldModel(course: CourseGenerator.make(req, ftp: 250, mass: 80), choice: SceneryChoice())
    }

    /// The arch kind and the words an overhead should have, nil for one no arch's model says (a fork's gantry).
    static func words(_ k: RouteDressing.Overhead.Kind, _ course: Course) -> (kind: FurnitureBook.ArchKind, title: String, under: String?)? {
        switch k {
        case .line: (.line, course.request.design.name.uppercased(), nil)
        case .effort(let i) where course.features[i].rep != nil && course.features[i].repCount != nil:
            (.effort, "REP \(course.features[i].rep!)/\(course.features[i].repCount!)", Format.clock(course.features[i].estDuration))
        case .rollOut: (.rollOut, "ROLL OUT", course.request.design.name.uppercased())
        case .raceStart: (.raceStart, "RACE START", "KM 0")
        case .finish: (.finish, "FINISH", nil)
        case .flammeRouge: (.flammeRouge, "1 KM", "FLAMME ROUGE")
        case .summit(let i): (.summit, "KING OF THE HILL", (course.features[i].name ?? "SUMMIT").uppercased())
        case .effort(let i):
            (.sprint, (course.features[i].name ?? "SPRINT").uppercased(), Format.clock(course.features[i].estDuration))
        default: nil
        }
    }

    /// Every arch planned on every map, racing and just riding: there once, with the words it should have, and no other's.
    @Test(arguments: MapLibrary.all.map(\.id)) func everyArchIsUpWithItsWords(_ map: String) throws {
        for mode in [SoloMode.race, .justRide] {
            let w = Self.world(map, mode), race = RouteDressing.Race.solo(w.course), roads = RouteDressing.roads(w)
            var seen = 0
            for job in RouteDressing.jobs(w) where roads[job.road].id < 1000 {
                let road = roads[job.road]
                let planned = RouteDressing.overheads(w, road, race: race).filter { $0.s >= job.a && $0.s < job.b }.compactMap { o in Self.words(o.kind, road.course).map { (o.s, $0) } }
                guard !planned.isEmpty else { continue }
                let ch = RouteDressing.buildChunk(w, job, units: .metric, race: race, record: true)
                for (s, want) in planned {
                    seen += 1
                    let at = road.frame(s).p
                    let arch = try #require(Furniture.arch(want.kind), "no model for \(want.kind)")
                    let up = ch.furnitureFar.filter { $0.copy.arch && simd_distance($0.copy.at, at) < 1.5 }
                    #expect(up.map(\.copy.model) == [arch.model], "\(map) \(want.kind) at \(Int(s)) m")
                    #expect(up.allSatisfy { !$0.faces.isEmpty })
                    let signs = ch.banners.filter { simd_distance(SIMD2($0.position.x, $0.position.z), SIMD2(at.x, at.z)) < 1.5 }
                    if arch.words != nil {
                        #expect(up.first?.copy.without == Furniture.words, "\(want.kind): the model's own words are still on it")
                        #expect(signs.count == 1)
                        if case let .words(title, under, _, _, _)? = signs.first?.art { #expect(title == want.title && under == want.under, "\(title) / \(under ?? "")") } else {
                            Issue.record("\(map): \(want.kind) at \(Int(s)) m says nothing")
                        }
                    } else {
                        #expect(signs.isEmpty, "words over the model's own")
                    }
                    // Both feet kept clear for (the crowd, the barriers, the trees).
                    #expect((ch.footprints ?? []).filter { $0.kind == "arch" && simd_distance($0.centre, SIMD2(at.x, at.z)) < 8 }.count == 2)
                }
            }
            print("[furniture] \(map) \(mode): \(seen) arches")
            if mode == .race { #expect(seen >= 1) }
        }
    }

    /// What the banner of an arch's model says, read off its faces as the riders coming see them (without the part `without`):
    /// drawn flat from in front, then read as text.
    static func reads(_ copy: Furniture.Copy, _ level: ModelLibrary.Level = .near) throws -> String {
        var sink = ModelLibrary.Sink()
        Furniture.pour(Furniture.Copy(model: copy.model, transform: matrix_identity_float4x4, without: copy.without), level, into: &sink)
        struct Face { var z: Float; var points: [CGPoint]; var colour: SIMD3<Float> }
        var faces: [Face] = []
        let scale: CGFloat = 200, area = CGRect(x: -3, y: 3.8, width: 6, height: 1.8)
        for m in [sink.props, sink.glow] + sink.textured.values {
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let at = (0..<3).map { m.positions[Int(m.indices[t + $0])] }
                guard at.allSatisfy({ abs($0.z) < 0.25 && $0.y > 3.6 }) else { continue }
                let c = m.colors[Int(m.indices[t])]
                // (The riders' left is at +x.)
                faces.append(Face(z: (at[0].z + at[1].z + at[2].z) / 3, points: at.map { CGPoint(x: (-CGFloat($0.x) - area.minX) * scale, y: (area.maxY - CGFloat($0.y)) * scale) },
                                  colour: simd_min(SIMD3(c.x, c.y, c.z), .one)))
            }
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: area.width * scale, height: area.height * scale), format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: CGSize(width: area.width * scale, height: area.height * scale)))
            for f in faces.sorted(by: { $0.z > $1.z }) {
                let path = UIBezierPath()
                path.move(to: f.points[0]); path.addLine(to: f.points[1]); path.addLine(to: f.points[2]); path.close()
                UIColor(red: CGFloat(sqrt(f.colour.x)), green: CGFloat(sqrt(f.colour.y)), blue: CGFloat(sqrt(f.colour.z)), alpha: 1).setFill()
                path.fill()
            }
        }
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .fast
        ask.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try #require(image.cgImage)).perform([ask])
        return (ask.results ?? []).compactMap { $0.topCandidates(1).first?.string.uppercased() }.joined(separator: " / ")
    }

    /// The arches whose words are their model's say the right thing, and the ones the ride writes on leave their banner empty
    /// (no words under its own).
    @Test func theModelsSayWhatTheyShould() throws {
        for (kind, words) in [(FurnitureBook.ArchKind.finish, "FINISH"), (.raceStart, "RACE START"), (.flammeRouge, "1 KM")] {
            let arch = try #require(Furniture.arch(kind)), says = try Self.reads(Furniture.Copy(model: arch.model, transform: matrix_identity_float4x4))
            print("[furniture] \(arch.model) says \(says)")
            // (The reader can miss a space between words: every letter and figure must be there.)
            #expect(says.filter { $0 != " " }.contains(words.filter { $0 != " " }), "\(kind) says \(says)")
        }
        for kind in FurnitureBook.ArchKind.allCases where kind.changes {
            let arch = try #require(Furniture.arch(kind))
            let bare = try Self.reads(Furniture.Copy(model: arch.model, transform: matrix_identity_float4x4, without: Furniture.words))
            let whole = try Self.reads(Furniture.Copy(model: arch.model, transform: matrix_identity_float4x4))
            print("[furniture] \(arch.model) says \(whole), and without its words \(bare)")
            #expect(whole.filter(\.isLetter).count > 3, "the reader doesn't see its words")
            #expect(bare.filter(\.isLetter).count <= 1, "\(kind) still says \(bare)")
        }
    }

    /// An arch spans the road, and each foot stands on the ground (or the pavement) where it comes down.
    @Test(arguments: MapLibrary.all.map(\.id)) func archesStandOnTheGround(_ map: String) throws {
        let w = Self.world(map, .race), race = RouteDressing.Race.solo(w.course), hw = RouteMap.halfWidth
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var worst: Float = 0, tilt: Float = 0
        for road in RouteDressing.roads(w) where road.id < 1000 {
            for o in RouteDressing.overheads(w, road, race: race) {
                guard let want = Self.words(o.kind, road.course), let arch = Furniture.arch(want.kind), let model = Furniture.solid(arch.model, .near, without: Furniture.words) else { continue }
                let t = RouteDressing.archStand(w, road, o.s), f = road.frame(o.s)
                // (Its two feet either side, where the model's lowest faces are: outside the road, clear of its edges.)
                let low = model.parts.flatMap { p in p.pieces.flatMap { $0.mesh.positions.map { $0 + p.pivot } } }.filter { $0.y < 0.5 }
                let xs: [Float] = low.map(\.x)
                #expect(xs.allSatisfy { abs($0) > hw })
                #expect(xs.max()! > hw + 1)
                #expect(xs.min()! < -hw - 1)
                for x in [-RouteDressing.archFoot, RouteDressing.archFoot] {
                    let foot = t * SIMD4(x, 0, 0, 1), p = SIMD3(foot.x, foot.y, foot.z)
                    let side: Float = simd_dot(SIMD2(p.x - f.p.x, p.z - f.p.z), f.r) > 0 ? 1 : -1
                    #expect(abs(simd_distance(SIMD2(p.x, p.z), SIMD2(f.p.x, f.p.z)) - RouteDressing.archFoot) < 0.01)
                    let ground = RouteDressing.kerbside(w, road, o.s, drawn, RouteDressing.off(f, side, RouteDressing.archFoot)).y
                    worst = max(worst, abs(foot.y - ground))
                }
                tilt = max(tilt, abs(t.columns.0.y))
                // Its front to the riders coming, and room for them under it.
                #expect(simd_dot(SIMD2(-t.columns.2.x, -t.columns.2.z), f.d) < -0.99)
            }
        }
        print("[furniture] \(map): feet within \(worst) m of the ground, tilted \(tilt) at most")
        #expect(worst < 0.01)
        #expect(tilt < 0.13)
    }

    /// A start's arch keeps both feet off every road's tarmac, its own lap's other stretches too: where three roads run through one
    /// start, a leg could stand in the next one.
    @Test(arguments: MapLibrary.all.map(\.id)) func aStartsArchStandsOffTheRoads(_ map: String) {
        for mode in [SoloMode.race, .justRide] {
            let w = Self.world(map, mode), race = mode == .race ? RouteDressing.Race.solo(w.course) : nil
            for road in RouteDressing.roads(w) where road.id < 1000 {
                for o in RouteDressing.overheads(w, road, race: race) {
                    switch o.kind { case .line, .rollOut, .raceStart: break; default: continue }
                    for side: Float in [-1, 1] {
                        #expect(RouteDressing.offTarmac(w, RouteDressing.off(road.frame(o.s), side, RouteDressing.archFoot), 0.5), "\(map) \(o.kind) at \(o.s)")
                    }
                }
            }
        }
    }

    /// The roll-out's arch, which no built-in map has today (a race that starts and finishes on its own line does): the
    /// route's name under it, in the model's place.
    @Test func theRollOutSaysTheRoute() throws {
        let w = Self.world("richmond", .race), road = try #require(RouteDressing.roads(w).first)
        var ch = RouteDressing.Chunk()
        RouteDressing.raceArch(&ch, w, road, 100, .rollOut, "ROLL OUT", "RICHMOND PARK")
        #expect(ch.furniture.map(\.without) == [Furniture.words] && ch.banners.count == 1)
        if case let .words(title, under, _, _, _)? = ch.banners.first?.art { #expect(title == "ROLL OUT" && under == "RICHMOND PARK") } else { Issue.record("it says nothing") }
    }

    /// Content from before the models (no far version, or no `words` to leave out): the arch drawn in code, saying the same.
    @Test func olderContentStillHasItsArches() throws {
        var old = FurnitureBook()
        old.arches[.finish] = .init(model: "base:log-pile", words: nil)
        old.arches[.sprint] = .init(model: "base:street-lamp-city", words: .init(color: 0, under: 0, glow: 0))
        old.arches[.rollOut] = .init(model: "base:no-such-model", words: .init(color: 0, under: 0, glow: 0))
        let w = Self.world("richmond", .race), road = try #require(RouteDressing.roads(w).first)
        for (kind, title, under) in [(FurnitureBook.ArchKind.finish, "FINISH", nil), (.sprint, "ROEHAMPTON", "0:42"), (.rollOut, "ROLL OUT", "RICHMOND PARK"), (.summit, "KING OF THE HILL", "BROOMFIELD")] as [(FurnitureBook.ArchKind, String, String?)] {
            #expect(Furniture.arch(kind, in: old) == nil, "\(kind)")
            var ch = RouteDressing.Chunk()
            RouteDressing.raceArch(&ch, w, road, 100, kind, title, under, book: old)
            #expect(!ch.props.isEmpty && ch.furniture.isEmpty && ch.banners.count == 1)
            if case let .neon(t, u, _, _)? = ch.banners.first?.art { #expect(t == title && u == under) } else { Issue.record("\(kind) says nothing") }
        }
    }

    // MARK: The words

    /// How wide the banner's cloth is (half) at a height.
    static func cloth(_ y: CGFloat) -> CGFloat {
        let c = ArchWords.cloth
        guard let i = c.indices.dropLast().first(where: { y <= c[$0 + 1].y }) else { return 0 }
        let k = (y - c[i].y) / (c[i + 1].y - c[i].y)
        return c[i].half + (c[i + 1].half - c[i].half) * max(k, 0)
    }

    /// Every route's, climb's and sprint's name in every map, and longer ones and accents, fit inside the cloth whole.
    @Test func everyNameFitsTheCloth() throws {
        var names = Set(["COL DE L'ÉCHAUGUETTE-SUR-LÈZE", "ÅÄÖ ÉÈÊ ÇÑŸ", "ŽĎÁR NAD SÁZAVOU", String(repeating: "W", count: 40), "A", "SUMMIT", "SPRINT", "KING OF THE HILL", "ROLL OUT"])
        for d in MapLibrary.all {
            names.insert(d.name.uppercased())
            for mode in [SoloMode.race, .justRide] {
                for road in RouteDressing.roads(Self.world(d.id, mode)) { names.formUnion(road.course.features.compactMap { $0.name?.uppercased() }) }
            }
        }
        print("[furniture] \(names.count) names, the longest \(names.sorted { $0.count > $1.count }.prefix(6))")
        for n in names {
            for l in ArchWords.lines(n, n) {
                #expect(l.text == n)
                for y in [l.box.minY, l.box.maxY] { #expect(l.box.width / 2 <= Self.cloth(y) - 0.2, "\(n): \(l.box)") }
                // Its accents and tails are in the picture too.
                #expect(l.box.minY + l.font.ascender / ArchWords.pixels <= ArchWords.area.maxY + 0.02 && l.box.minY + l.font.descender / ArchWords.pixels >= ArchWords.area.minY, "\(n)")
                #expect(l.box.minX >= ArchWords.area.minX && l.box.maxX <= ArchWords.area.maxX)
            }
            let two = ArchWords.lines(n, n)
            #expect(two[0].box.minY > two[1].box.maxY, "the two lines touch")
        }
    }

    // MARK: Lamps

    /// Each country's lamp lights the road once, from its lens's place over the kerb.
    @Test func lampsLightTheRoadAsTheyDid() throws {
        let f = (p: SIMD3<Float>(0, 10, 0), d: SIMD2<Float>(0, -1), r: SIMD2<Float>(1, 0))
        for (country, height) in [(Biome.city, Float(7.5)), (.village, 6), (.coast, 6.5)] {
            let kind = try #require(Furniture.book.lamps[country])
            for side: Float in [-1, 1] {
                var ch = RouteDressing.Chunk()
                RouteDressing.lamp(&ch, f, side: side, kind)
                #expect(ch.lamps.count == 1)
                #expect(simd_distance(ch.lamps[0], SIMD3(side * 4.3, 10 + height - 0.45, 0)) < 0.001, "\(country) \(ch.lamps)")
                #expect(ch.pools.indices.count == 6 && ch.halos.indices.count == 6)
                let copy = try #require(ch.furniture.first)
                // (The lamp, and the banner on its post where it has one: out over the pavement, not the road.)
                #expect(ch.furniture.map(\.model) == [kind.model] + (kind.banner.map { [$0] } ?? []))
                if ch.furniture.count > 1, let cloth = Furniture.solid(ch.furniture[1].model, .near, without: nil) {
                    let xs = cloth.parts.flatMap(\.pieces).flatMap(\.mesh.positions).map { side * (ch.furniture[1].transform * SIMD4($0, 1)).x }
                    #expect(xs.min()! > RouteMap.halfWidth + 0.8 && xs.max()! < RouteDressing.pavement.upperBound - 1)
                }
                // Its lens is over the road, just above its light; its post outside the kerb, on the ground.
                let model = try #require(Furniture.solid(copy.model, .far, without: nil))
                func placed(_ shining: Bool) -> [SIMD3<Float>] {
                    var out: [SIMD3<Float>] = []
                    for part in model.parts {
                        for piece in part.pieces where !shining || piece.glow > 0 {
                            for v in piece.mesh.positions { let q = copy.transform * SIMD4(v + part.pivot, 1); out.append(SIMD3(q.x, q.y, q.z)) }
                        }
                    }
                    return out
                }
                let glow = placed(true), all = placed(false)
                #expect(!glow.isEmpty)
                #expect(glow.allSatisfy { abs($0.x - side * 4.3) < 0.6 && $0.y > ch.lamps[0].y && $0.y < ch.lamps[0].y + 0.4 }, "\(country)")
                #expect(all.filter { $0.y < 11 }.allSatisfy { side * $0.x > 6 })
                #expect(all.map(\.y).min()! < 10)
            }
        }
    }

    /// A village's own lamps (Velora's) keep the light their models have, at any distance.
    @Test func villageLampsKeepTheirLight() throws {
        for ref in ["base:street-lamp-ornate", "base:street-lamp-alpine"] {
            var ch = RouteDressing.Chunk()
            #expect(RouteDressing.furnish(&ch, ref, .place(SIMD3(1, 2, 3))))
            #expect(ch.lamps.count == 1 && !ch.pools.isEmpty && !ch.halos.isEmpty && ch.props.isEmpty && ch.furniture.count == 1)
        }
    }

    // MARK: By distance

    /// A chunk with a lamp, bunting, a sign and an arch: their far versions are in its meshes, and folding one away leaves
    /// the rest as they were; SceneKit draws what the buffer says.
    @MainActor @Test func farVersionsFoldAway() throws {
        var ch = RouteDressing.Chunk()
        let f = (p: SIMD3<Float>.zero, d: SIMD2<Float>(0, -1), r: SIMD2<Float>(1, 0))
        ch.props.box(SIMD3(0, -2, 0), SIMD3(1, 1, 1), SIMD3(1, 1, 1))
        RouteDressing.lamp(&ch, f, side: 1, try #require(Furniture.book.lamps[.city]))
        var rng = SeededRNG(seed: 1)
        RouteDressing.bunting(&ch, f, rng: &rng)
        RouteDressing.warningSign(&ch, f, side: 1)
        RouteDressing.furnish(&ch, try #require(Furniture.arch(.finish)).model, .place(.zero), arch: true)
        let hung = try #require(Furniture.book.lamps[.city]).banner == nil ? 0 : 1
        #expect(ch.furniture.count == 4 + hung)
        ch.bake()
        #expect(ch.furnitureFar.count == 4 + hung && ch.furnitureFar.allSatisfy { !$0.faces.isEmpty })
        // The arch alone against nothing: seen, folded away, and back.
        let arch = try #require(ch.furnitureFar.last { $0.copy.arch }), scene = SCNScene(), camera = SCNNode()
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.isDoubleSided = true
        m.diffuse.contents = UIColor.white
        for i in Furniture.meshes { if let g = ch.geos[i] { scene.rootNode.addChildNode(g.node(m)) } }
        scene.background.contents = UIColor.black
        camera.camera = SCNCamera()
        camera.simdPosition = SIMD3(0, 3, 14)
        scene.rootNode.addChildNode(camera)
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene
        r.pointOfView = camera
        /// How much of the picture is drawn on.
        func lit() -> Int {
            let cg = r.snapshot(atTime: 0, with: CGSize(width: 200, height: 150), antialiasingMode: .none).cgImage!
            var px = [UInt8](repeating: 0, count: 200 * 150 * 4)
            px.withUnsafeMutableBytes { b in
                let into = CGContext(data: b.baseAddress, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 800, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                into.draw(cg, in: CGRect(x: 0, y: 0, width: 200, height: 150))
            }
            return stride(from: 0, to: px.count, by: 4).filter { px[$0] > 40 }.count
        }
        func show(_ on: Bool) { for x in arch.faces { ch.furnitureIndices[x.mesh]!.set(x.indices, from: x.from, shown: on) } }
        let all = lit()
        show(false)
        let without = lit()
        show(true)
        let back = lit()
        print("[furniture] pixels drawn: \(all), without the arch \(without), back \(back)")
        #expect(all > 500 && without < all / 2 && without > 0 && back == all)
    }

    /// Nearer is finer, with a gap between stepping up and stepping down; Smooth never leaves the far versions and only Ultra
    /// draws the most detailed.
    @Test func whatIsDrawnWhere() {
        let ultra = GraphicsProfile.FurnitureReach(near: 110, arch: 160, hi: 30), none = GraphicsProfile.FurnitureReach(near: 0, arch: 0)
        #expect(FurnitureLevels.level(10, arch: false, ultra, now: nil) == .hi)
        #expect(FurnitureLevels.level(31, arch: false, ultra, now: nil) == .near)
        #expect(FurnitureLevels.level(31, arch: false, ultra, now: .hi) == .hi)
        #expect(FurnitureLevels.level(115, arch: false, ultra, now: nil) == nil)
        #expect(FurnitureLevels.level(115, arch: false, ultra, now: .near) == .near)
        #expect(FurnitureLevels.level(150, arch: true, ultra, now: nil) == .near)
        #expect(FurnitureLevels.level(300, arch: true, ultra, now: .near) == nil)
        #expect(FurnitureLevels.level(0, arch: true, none, now: nil) == nil)
    }

    /// Bunting beats in the wind: still along the string, the most at its pennants' tips; the same dice whether it's built.
    @Test func buntingBeats() throws {
        for level in [ModelLibrary.Level.near, .far, .hi] {
            let ref = try #require(Furniture.book.bunting)
            let model = try #require(Furniture.solid(ref, level, without: nil)), flag = try #require(model.part("flag"))
            let uvs = flag.pieces.flatMap(\.mesh.uvs), ys = flag.pieces.flatMap(\.mesh.positions).map(\.y)
            #expect(flag.pieces.allSatisfy { $0.look == .flutter && $0.texture == nil })
            #expect(uvs.allSatisfy { $0.y >= 4 && $0.y < 5 } && uvs.map(\.y).min()! < 4.05 && uvs.map(\.y).max()! > 4.9)
            let low = ys.indices.min { ys[$0] < ys[$1] }!
            #expect(uvs[low].y > 4.7)
        }
        let f = (p: SIMD3<Float>.zero, d: SIMD2<Float>(0, -1), r: SIMD2<Float>(1, 0))
        var a = SeededRNG(seed: 5), b = SeededRNG(seed: 5), ch = RouteDressing.Chunk()
        RouteDressing.bunting(&ch, f, rng: &a)
        _ = Float.random(in: 0...1, using: &b)
        #expect(a.next() == b.next())
    }

    // MARK: Along the course

    /// A length laid along the road reaches from one end to the other whichever side it's on: its uprights upright, its +x
    /// away from the road, turned round and never mirrored (a mirrored model's faces would be culled).
    @Test func lengthsReachFromEndToEnd() {
        let r = SIMD2<Float>(1, 0), a = SIMD3<Float>(6, 1, 0), b = SIMD3<Float>(6.4, 2, -5)
        for side: Float in [-1, 1] {
            let t = RouteDressing.length(a, b, across: r, side: side, long: 4)
            let ends = [Float(0), 4].map { z in let p = t * SIMD4(0, 0, z, 1); return SIMD3(p.x, p.y, p.z) }
            #expect(ends.allSatisfy { min(simd_distance($0, a), simd_distance($0, b)) < 1e-4 } && simd_distance(ends[0], ends[1]) > 5)
            #expect(t.columns.0.x == side && t.columns.1 == SIMD4(0, 1, 0, 0))
            #expect(simd_determinant(t) > 0, "mirrored on side \(side)")
            #expect(simd_determinant(RouteDressing.upright(a, out: r * side)) > 0.99)
        }
    }

    /// Whatever lines the course is a model: a race's sponsors' boards each on their stand, the distances and the climbs on
    /// boards on their own legs, a free ride's line under its gantry.
    @Test func theCourseIsLinedWithModels() throws {
        let w = Self.world("lakeside", .race), race = RouteDressing.Race.solo(w.course)
        var copies: [String: Int] = [:], boards = 0, posts = 0, neon = 0
        for job in RouteDressing.jobs(w) where job.road == 0 {
            let ch = RouteDressing.buildChunk(w, job, units: .metric, race: race, record: true)
            for f in ch.furnitureFar { copies[f.copy.model, default: 0] += 1; #expect(!f.faces.isEmpty) }
            boards += (ch.footprints ?? []).filter { $0.kind == "board" }.count
            posts += (ch.footprints ?? []).filter { $0.kind == "post" && $0.system == .race }.count
            neon += ch.banners.filter { if case .neon = $0.art { true } else { false } }.count
        }
        print("[furniture] lakeside: \(copies)")
        let livery = try #require(Furniture.book.livery), pylon = try #require(livery.distance).model
        let markers = copies[pylon] ?? 0, climbs = copies["base:climb-board"] ?? 0
        #expect(boards > 20 && copies["base:sponsor-board"] == boards)
        #expect(markers >= 2 && climbs >= 1 && posts == 2 * climbs)
        #expect(neon >= climbs, "a board says nothing")
    }

    // MARK: The livery

    /// The distances' numbers are written on their pylons and on the road past them, in kilometres or miles, inside the box
    /// the book gives them and reading from left to right for the riders coming up.
    @Test func distancesAreWritten() throws {
        let livery = try #require(Furniture.book.livery), box = try #require(livery.distance).number
        for text in ["7", "12", "108", "9%"] {
            let m = try #require(RouteDressing.figures(text, in: box), "\(text)"), xs = m.positions.map(\.x), ys = m.positions.map(\.y)
            #expect(xs.min()! >= box.middle - box.width / 2 - 1e-3 && xs.max()! <= box.middle + box.width / 2 + 1e-3)
            #expect(abs(ys.min()! - box.foot) < 0.03 && abs(ys.max()! - box.foot - box.height) < 0.03)
        }
        // (Seen from -z, its left is +x: 1 is narrower than 8, so 18's right half is the busier.)
        let m = try #require(RouteDressing.figures("18", in: box)), mid = box.middle
        #expect(m.positions.filter { $0.x < mid }.count > m.positions.filter { $0.x > mid }.count)
        let w = Self.world("lakeside", .race)
        for units in [Units.metric, .imperial] {
            let chunks = RouteDressing.jobs(w).filter { $0.road == 0 }.map { RouteDressing.buildChunk(w, $0, units: units, race: nil) }
            #expect(chunks.contains { $0.geos[9] != nil })
        }
    }

    /// The paint lies on the road: every corner of it between the road's edges and a few centimetres over it.
    @Test func theLiverysPaintLiesOnTheRoad() throws {
        for map in ["lakeside", "geant", "city"] {
            let w = Self.world(map, .justRide), road = RouteDressing.roads(w)[0]
            var painted = 0
            for d in stride(from: 500.0, to: min(road.line.length - 200, 12000), by: 250) {
                var ch = RouteDressing.Chunk()
                RouteDressing.roadPaint(&ch, w, road, RouteDressing.Mark(s: d, number: "12", unit: "km", full: Int(d) % 500 == 0))
                guard !ch.paint.isEmpty else { continue }
                painted += 1
                let marks = RoadJunctions.of(w).marks(road.id)
                for p in ch.paint.positions {
                    let near = try #require(w.index.nearest(SIMD2(p.x, p.z), within: RouteMap.halfWidth))
                    #expect(near.dist < RouteMap.halfWidth - 0.5)
                }
                for (i, p) in ch.paint.positions.enumerated() where i % 9 == 0 {
                    let s = stride(from: d, through: d + 40, by: 0.5).min { simd_distance(road.line.position($0), SIMD2(p.x, p.z)) < simd_distance(road.line.position($1), SIMD2(p.x, p.z)) }!
                    let x = simd_dot(SIMD2(p.x, p.z) - road.line.position(s), road.line.right(s)) / RouteMap.halfWidth
                    #expect(abs(p.y - (road.line.point(s).y - marks.drop(s, x)) - RouteDressing.paintLift) < 0.09, "\(map) at \(d)")
                }
            }
            print("[livery] \(map): \(painted) stretches painted")
            #expect(painted > 3)
        }
    }

    /// The whole stripes are painted past the start, before the finish and at each climb's foot; the other kilometres have the
    /// flash; and no two paints run into each other.
    @Test func theWholeStripesAreWhereItsRaced() throws {
        for map in ["lakeside", "geant", "orchard"] {
            let w = Self.world(map, .race), road = RouteDressing.roads(w)[0], race = RouteDressing.Race.preview(w.course)
            let marks = RouteDressing.paintMarks(w, road, units: .metric, race: race), climbs = RouteDressing.climbs(w, road)
            #expect(marks.filter { $0.full && $0.number == nil }.count == 2, "\(map): the start's and the finish's")
            #expect(marks.filter { $0.full }.count <= 2 + climbs.count)
            #expect(marks.filter { !$0.full }.allSatisfy { $0.unit == "km" && $0.number != nil } && marks.contains { !$0.full })
            let at = marks.map(\.s).sorted()
            #expect(zip(at, at.dropFirst()).allSatisfy { $1 - $0 > 60 })
        }
    }

    /// The lamps' banners hang by the start, the finish and the climbs, and nowhere else.
    @Test func lampBannersHangWhereItsRaced() throws {
        let reach = Double(try #require(Furniture.book.livery?.banners)), banner = try #require(Furniture.book.lamps[.city]?.banner)
        let w = Self.world("london", .justRide), road = RouteDressing.roads(w)[0], len = road.line.length
        let climbs: [Double] = RouteDressing.climbs(w, road).flatMap { [$0.start, $0.end] }
        let places: [Double] = [0, len] + climbs
        var hung = 0
        for job in RouteDressing.jobs(w) where job.road == 0 {
            let ch = RouteDressing.buildChunk(w, job, units: .metric, race: nil), n = ch.furnitureFar.filter { $0.copy.model == banner }.count
            hung += n
            let middle: Double = (job.a + job.b) / 2, near: Double = reach + job.b - job.a
            let raced = places.contains { (place: Double) -> Bool in
                let at = place > len ? place - len : place
                return abs(at - middle) < near
            }
            // (And a real city's streets dressed here and there: `RouteDressing.bannersHang`.)
            let dressed = Furniture.book.livery?.streets.map { streets -> Bool in
                let every = Double(streets.every), at = (middle / every).rounded() * every
                return at > 0 && abs(at - middle) < Double(streets.length) / 2 + job.b - job.a
            } ?? false
            if !raced && !dressed { #expect(n == 0, "at \(job.a)") }
        }
        print("[livery] london: \(hung) banners on its lamps")
        #expect(hung > 0)
    }

    /// A sharp bend's boards stand round its outside, off every road, pointing the way it turns; a straight has none.
    @Test func bendBoardsStandOutsideTheBend() throws {
        let rule = try #require(Furniture.book.livery?.bends)
        for map in ["lakeside", "islands"] {
            let w = Self.world(map, .justRide), road = RouteDressing.roads(w)[0], bends = RouteDressing.bends(w, road, rule)
            #expect(!bends.isEmpty)
            var boards = 0
            for job in RouteDressing.jobs(w) where job.road == 0 {
                let ch = RouteDressing.buildChunk(w, job, units: .metric, race: nil)
                for c in ch.furnitureFar.map(\.copy) where c.model == rule.left || c.model == rule.right {
                    boards += 1
                    let at = SIMD2(c.transform.columns.3.x, c.transform.columns.3.z)
                    let way: Float = c.model == rule.right ? 1 : -1
                    #expect(w.index.nearest(at, within: RouteMap.halfWidth + 0.8) == nil, "\(map): a board on the road")
                    #expect(bends.contains { b in
                        b.way == way && stride(from: max(b.from - 4, 0), through: min(b.to + 6, road.line.length), by: 1).contains { s in
                            let d = at - road.line.position(s)
                            return simd_length(d) < 12 && simd_dot(d, road.line.right(s)) * way < 0
                        }
                    }, "\(map): a board on the inside, or on no bend")
                }
            }
            print("[livery] \(map): \(bends.count) bends, \(boards) boards")
            #expect(boards > bends.count / 2)
        }
        for b in [RouteDressing.Bend(from: 10, to: 12, way: 1), .init(from: 0, to: 40, way: 1), .init(from: 0, to: 300, way: -1)] {
            let at = RouteDressing.boardPlaces(b, rule)
            #expect(!at.isEmpty && at.count <= rule.most && at.allSatisfy { $0 >= b.from && $0 <= b.to + 2.1 })
        }
    }

    /// The grid country, Mars and the maps with a look of their own keep it.
    @Test func theLiveryStaysOffOtherWorlds() {
        for map in ["neon", "jezero"] {
            let w = Self.world(map, .justRide), road = RouteDressing.roads(w)[0]
            for s in stride(from: 0, to: road.line.length, by: 50) where [.grid, .mars].contains(w.dominant(w.biomeWeights(line: road.id, s: s))) {
                #expect(!RouteDressing.wearsLivery(w, road, s))
            }
        }
    }

    /// Lengths of one row near each other step up together, so what's near isn't built afresh at each.
    @Test func rowsStepUpTogether() {
        func at(_ x: Float, row: Bool) -> SIMD3<Float> { Furniture.Copy(model: "base:post-rail-fence", transform: .place(SIMD3(x, 0, 1)), row: row).at }
        #expect(Set(stride(from: Float(0), to: 240, by: 4).map { at($0, row: true).x }).count == 10)
        #expect(at(5, row: false).x == 5)
        #expect(stride(from: Float(-60), to: 60, by: 1).allSatisfy { abs(at($0, row: true).x - $0) <= 12 })
    }

    /// A crowd barrier's frame is no heavier than eight square beams: a city's lap has thousands, at every level.
    @Test func aBarriersFrameIsLight() throws {
        let frame = try #require(ModelLibrary.model("base:crowd-barrier", exactly: .near))
        #expect(frame.triangles <= 64)
        #expect(frame.part("feet") != nil, "it can't leave its feet out beside a power-up ring")
        #expect(frame.parts.flatMap(\.pieces).allSatisfy { $0.texture == nil && $0.surface == nil })
        #expect(abs(frame.bounds.hi.y - 1.1) < 0.03 && abs(frame.bounds.hi.z - frame.bounds.lo.z - 2.4) < 0.05)
    }

    /// What each piece costs, for the record: triangles at each level, and what's near in full.
    @Test func costs() throws {
        for ref in Furniture.book.lamps.values.map(\.model).sorted() + ["base:street-lamp-ornate", "base:street-lamp-alpine", Furniture.book.bunting!, Furniture.book.warning!,
            "base:sponsor-board", "base:distance-marker", "base:climb-board", "base:distance-pylon", "base:bend-board-left", "base:bend-board-right", "base:lamp-banner", "base:fork-marker", "base:post-rail-fence", "base:solar-table", "base:telegraph-pole"] + Furniture.book.arches.values.map(\.model).sorted() {
            func n(_ l: ModelLibrary.Level) -> Int { Furniture.solid(ref, l, without: Furniture.words)?.triangles ?? 0 }
            print("[furniture] \(ref): far \(n(.far)), full \(n(.near)), hi \(n(.hi))")
            #expect(n(.far) > 0 && n(.far) <= 600 && n(.near) > n(.far) && n(.hi) >= n(.near))
        }
    }

    /// The town's kerbs take every car its kit parks, `car` and each `car-<word>` beside it, all with a far version.
    @Test func theTownParksEveryCarOfItsKit() throws {
        let url = Bundle.main.bundleURL.appendingPathComponent("Maps/velora/city-kit.json"), kit = try CityKit.read(Data(contentsOf: url))
        let parked = Set((0..<64).compactMap { RouteDressing.parkedCar(kit, UInt32($0) << 16) })
        #expect(parked == Set(kit.traffic.values) && parked.count == 4)
        for car in parked { #expect(ModelLibrary.model(LandmarkModels.ref(car, library: "velora"), exactly: .far) != nil, "\(car)") }
    }
}
