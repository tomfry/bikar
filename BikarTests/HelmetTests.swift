import SceneKit
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarUI
@testable import BikarWorld

/// The shapes of helmet (`HelmetShape`): who wears which, and each one there at every level of detail. Run on models not
/// yet in the app with TEST_RUNNER_BIKAR_RIDER_MODELS=<folder>.
@MainActor @Suite(.serialized) struct HelmetTests {
    @Test func everyPhoneChoosesTheSame() {
        // Fixed for good: a change here changes the helmet on every rider's head.
        #expect(["mara", "gus", "you", "0123456789abcdef", ""].map { HelmetShape.of(id: $0) } == [.round, .road, .climb, .aero, .aero])
        #expect(HelmetShape.allCases.map(\.rawValue) == ["road", "aero", "climb", "round"], "their order chooses too")
        #expect(HelmetShape.of(id: "x", style: .climber) == .climb)
        #expect(HelmetShape.of(id: "x", style: .sprinter) == .aero && HelmetShape.of(id: "x", style: .timeTrialist) == .aero)
        #expect(HelmetShape.of(id: "x", style: .rouleur) == HelmetShape.of(id: "x"))
    }

    /// The podium shows the helmet a bot raced in: its style chooses that, so the results carry the style.
    @Test func thePodiumsHelmetIsTheRacedOne() throws {
        for (style, shape) in [(BotStyle.climber, HelmetShape.climb), (.sprinter, .aero)] {
            // (A key whose own helmet is another shape.)
            let id = try #require(["mara", "gus", "you"].first { HelmetShape.of(id: $0) != shape })
            var bot = MultiplayerSession.Rider(id: id, key: Data([1]), name: "Bot", flag: "", category: "B", jersey: 0, accent: 0, helmet: 0, pattern: .solid, kind: .bot)
            bot.botStyle = style
            #expect(MultiplayerSession.helmet(bot) == shape)
            let row = ResultRow(id: id, name: "Bot", emoji: "", colorHex: 0, isUser: false, time: 1, position: 2, helmet: MultiplayerSession.helmet(bot).rawValue)
            let record = RideRecord(id: UUID(), date: Date(), courseName: "", courseSubtitle: "", courseType: .rolling, movingTime: 600, distance: 5000, ascent: 0,
                                    avgPower: 200, normalizedPower: 200, maxPower: 400, avgCadence: 90, kilojoules: 120, tss: 15, intensityFactor: 0.8, ftp: 250,
                                    fieldSize: 1, results: [row], completed: true)
            let scene = PodiumScene.make(record, kit: Kit(), mapKit: true)
            let worn = try #require(scene.rootNode.childNode(withName: "statics", recursively: true)?.geometry)
            let level = try #require(RiderModel.levels?.first)
            // (On the frame that goes with it.)
            let raced = level.frames[.of(id: id, helmet: shape)] ?? level.helmets, own = level.frames[.of(id: id, helmet: .of(id: id))] ?? level.helmets
            #expect(worn.elements.last?.data == raced[shape]?.elements.last?.data)
            #expect(worn.elements.last?.data != own[.of(id: id)]?.elements.last?.data)
        }
        // Results saved before have none, and open as they did.
        let old = Data(#"{"id": "a", "name": "A", "emoji": "", "colorHex": 1, "isUser": false, "position": 1}"#.utf8)
        #expect(try JSONDecoder().decode(ResultRow.self, from: old).helmet == nil)
    }

    @Test func theFieldWearsAllOfThem() {
        var count: [HelmetShape: Int] = [:]
        var rng = SeededRNG(seed: 7)
        for _ in 0..<4000 {
            let key = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
            count[.of(id: key), default: 0] += 1
        }
        for s in HelmetShape.allCases { #expect((count[s] ?? 0) > 850 && (count[s] ?? 0) < 1150, "\(s): \(count[s] ?? 0) of 4,000") }
        let roster = Dictionary(grouping: BotProfile.roster) { HelmetShape.of($0) }.mapValues(\.count)
        #expect(roster.count >= 3 && roster.values.allSatisfy { $0 <= BotProfile.roster.count / 2 }, "Bikar's own twelve: \(roster)")
    }

    @Test func aLookCarriesItButASkinsHelmetIsModelledRoundTheRoadOne() {
        var look = RiderLook(jersey: 0xFF0000)
        look.helmetShape = .climb
        #expect(RiderNode.Look(look).helmetWorn == .climb)
        var engine = RiderNode.Look(look)
        engine.armour = [.torso: "x:chest"]
        #expect(engine.helmetWorn == .climb)
        engine.armour = [.helmet: "x:visor"]
        #expect(engine.helmetWorn == .road)
    }

    /// Triangles showing, and draws, of a rider at a distance.
    private func shown(_ r: RiderNode, _ d: Float) -> (triangles: Int, draws: Int, statics: SCNGeometry?) {
        for _ in 0..<2 { r.setCameraDistance(d) }
        var t = 0, n = 0
        r.root.enumerateHierarchy { node, _ in
            guard !node.isHidden, node.name != nil else { return }
            for e in node.geometry?.elements ?? [] { t += e.primitiveCount; n += 1 }
        }
        return (t, n, r.root.childNode(withName: "statics", recursively: true)?.geometry)
    }

    @Test func everyShapeIsThereAtEveryLevelInOneDraw() throws {
        let was = ModelLibrary.prefersHi
        defer { ModelLibrary.prefersHi = was }
        for hi in [false, true] {
            ModelLibrary.prefersHi = hi
            guard let levels = RiderModel.levels else { return }
            // (Models from before the shapes have one helmet, in the body: every rider wears it.)
            let old = levels[0].helmets.isEmpty
            let limits = hi ? [42_500, 3200, 900] : [15_000, 3200, 900]
            let riders = HelmetShape.allCases.map { RiderNode(look: .init(jersey: .red, helmetShape: $0), label: nil) }
            for (k, level) in levels.enumerated() {
                #expect(level.helmets.count == (old ? 0 : 4), "level \(k): all of them or none")
                let distance: Float = [5, 30, 120][k]
                let seen = riders.map { shown($0, distance) }
                for (s, x) in zip(HelmetShape.allCases, seen) {
                    #expect(x.triangles > 0 && x.triangles < limits[k], "\(s) at level \(k)\(hi ? " (Ultra)" : ""): \(x.triangles)")
                    #expect(x.draws == seen[0].draws)
                }
                if !old {
                    // One set of vertices between them, each with its own triangles.
                    #expect(level.helmets.values.allSatisfy { $0.sources(for: .vertex)[0].vectorCount == level.statics?.sources(for: .vertex)[0].vectorCount })
                    #expect(Set(level.helmets.values.map { $0.elements.last!.data }).count == 4)
                }
            }
        }
    }

    @Test func aRiderHandedAnothersNodeWearsTheirHelmet() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        guard let levels = RiderModel.levels, !levels[0].helmets.isEmpty else { return }
        for (k, d) in [Float(5), 30, 120].enumerated() {
            for s in HelmetShape.allCases {
                r.setLook(.init(jersey: .blue, helmetShape: s))
                let worn = try #require(shown(r, d).statics)
                #expect(worn.elements.last?.data == levels[k].helmets[s]?.elements.last?.data, "\(s) at level \(k)")
            }
        }
        // In and out of another world, in the same helmet.
        r.setCameraDistance(5)
        let before = shown(r, 5).statics
        r.dress(for: [.home, .neon])
        r.setDressing(.whole(.neon))
        #expect(shown(r, 5).statics !== before)
        r.setDressing(.split(before: .neon, after: .home, plane: SIMD4(0, 0, 1, 0), glow: .one))
        r.setDressing(.whole(.home))
        #expect(shown(r, 5).statics === before)
        #expect(before?.materials.count == 2)
    }

    /// Every corner of every helmet turns with the head (`RiderPose.shader`'s part of it), so no helmet bends.
    @Test func helmetsTurnWithTheHead() throws {
        guard let levels = RiderModel.levels else { return }
        for level in levels {
            guard let road = level.helmets[.road], let round = level.helmets[.round] else { continue }
            func corners(_ g: SCNGeometry) -> Set<Int> {
                let d = g.elements.last!.data
                return d.withUnsafeBytes { Set($0.bindMemory(to: UInt16.self).map(Int.init)) }
            }
            let source = road.sources(for: .vertex)[0]
            let all = HelmetShape.allCases.compactMap { level.helmets[$0].map(corners) }
            let shared = all.dropFirst().reduce(all[0]) { $0.intersection($1) }
            #expect(corners(round).count > shared.count)
            source.data.withUnsafeBytes { raw in
                for i in all.reduce(Set()) { $0.union($1) }.subtracting(shared) {
                    let o = source.dataOffset + i * source.dataStride
                    let y = raw.loadUnaligned(fromByteOffset: o + 4, as: Float.self), z = raw.loadUnaligned(fromByteOffset: o + 8, as: Float.self)
                    let t = min(max(((y - 1.37) * 0.67 - (z + 0.32) * 0.742 - 0.02) / 0.05, 0), 1)
                    if t * t * (3 - 2 * t) < 0.88 { Issue.record("a helmet's corner at y \(y), z \(z) hardly turns with the head") }
                }
            }
        }
    }

    /// Heads close to, one of each shape with its own build, drawn by the real renderer from the front, the side and behind, near and
    /// Ultra's: `TEST_RUNNER_BIKAR_HEAD_PICTURES=<folder>`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_HEAD_PICTURES"] != nil)) func drawHeads() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BIKAR_HEAD_PICTURES"] ?? "")
        let was = ModelLibrary.prefersHi
        defer { ModelLibrary.prefersHi = was }
        for hi in [false, true] {
            ModelLibrary.prefersHi = hi
            let kits: [(HelmetShape, UInt32, UInt32, UInt32, UInt32)] = [(.road, 0x2E7DFF, 0xFFE45E, 0xF4F4F6, 0xE9C4A8), (.aero, 0xFF2E88, 0xFFD21E, 0xFFF1D0, 0xE0B090),
                                                                        (.climb, 0x19C3A6, 0xFF7A1E, 0xF4F4F6, 0x7A4A32), (.round, 0xD8342E, 0xF4E9D0, 0x1A1A22, 0xC98E68)]
            let eyes: [SIMD3<Float>] = [SIMD3(1.5, 1.52, -0.75), SIMD3(0.75, 1.55, -1.75), SIMD3(0.7, 1.75, 1.1)]
            let size = CGSize(width: 560, height: 480)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            var shots: [(UIImage, CGPoint)] = []
            for (i, (shape, jersey, accent, helmet, skin)) in kits.enumerated() {
                var look = RiderNode.Look(jersey: UIColor(hex: jersey), skin: UIColor(hex: skin), helmet: UIColor(hex: helmet), accent: UIColor(hex: accent), helmetShape: shape)
                look.build = .of(shape)
                let r = RiderNode(look: look, label: nil), scene = SCNScene(), ambient = SCNNode(), camera = SCNNode()
                let lights = RiderLights(Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), cycling: false, shadows: nil)
                scene.background.contents = UIColor(white: 0.55, alpha: 1)
                ambient.light = SCNLight()
                ambient.light?.type = .ambient
                ambient.light?.intensity = 500
                camera.camera = SCNCamera()
                camera.camera?.fieldOfView = 17
                camera.camera?.zNear = 0.05
                for n in [r.root, lights.sun, ambient, camera] { scene.rootNode.addChildNode(n) }
                r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 9, cadence: 85, dt: 1.0 / 60)
                r.setCameraDistance(2)
                let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                renderer.scene = scene
                renderer.pointOfView = camera
                for (k, eye) in eyes.enumerated() {
                    camera.simdPosition = eye
                    camera.simdLook(at: SIMD3(0, 1.49, -0.40), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
                    shots.append((renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X), CGPoint(x: size.width * CGFloat(k), y: size.height * CGFloat(i))))
                }
            }
            let picture = UIGraphicsImageRenderer(size: CGSize(width: size.width * 3, height: size.height * 4), format: format).image { _ in for (p, at) in shots { p.draw(in: CGRect(origin: at, size: size)) } }
            try #require(picture.pngData()).write(to: folder.appendingPathComponent("heads-\(hi ? "hi" : "near").png"))
        }
    }
}
