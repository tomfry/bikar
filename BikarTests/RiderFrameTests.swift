import SceneKit
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarUI
@testable import BikarWorld

/// The bikes' frames (`BikeFrame`) and their paint (`BikeLivery`): the same on every phone, looks alone, and nothing more to draw.
@MainActor @Suite(.serialized) struct RiderFrameTests {
    @Test func everyPhoneChoosesTheSame() {
        // Fixed for good: a change here puts riders on other bikes.
        #expect(BikeFrame.allCases.map(\.rawValue) == ["aero", "steel", "climb", "endurance"])
        #expect(BikeLivery.allCases.map(\.rawValue) == ["plain", "panel", "fade", "stripes", "rear", "front"], "their order chooses")
        let ids = ["mara", "gus", "0123456789abcdef", ""]
        print("[frames] \(ids.map { "\(BikeFrame.of(id: $0, helmet: .of(id: $0))) \(BikeLivery.of(id: $0))" })")
        #expect(ids.map { BikeFrame.of(id: $0, helmet: .of(id: $0)) } == Self.frames)
        #expect(ids.map { BikeLivery.of(id: $0) } == Self.liveries)
        var a = RiderLook(jersey: 0xFF0000), b = a
        #expect(a.frame == .aero && a.livery == .plain, "anyone's nothing's known about")
        a.mount(id: "gus"); b.mount(id: "gus")
        #expect(a == b && a.livery != .plain)
        #expect(RiderNode.Look(a).frame == a.frame && RiderNode.Look(a).livery == a.livery)
    }
    static let frames: [BikeFrame] = [.endurance, .steel, .climb, .aero]
    static let liveries: [BikeLivery] = [.rear, .fade, .panel, .front]

    @Test func aBunchRidesAllOfThem() {
        var rng = SeededRNG(seed: 11)
        func share(_ style: BotStyle?) -> [BikeFrame: Double] {
            var n: [BikeFrame: Double] = [:]
            for _ in 0..<4000 {
                let id = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
                n[.of(id: id, helmet: .of(id: id, style: style)), default: 0] += 1 / 4000
            }
            return n
        }
        let all = share(nil), climbers = share(.climber), sprinters = share(.sprinter)
        for f in BikeFrame.allCases { #expect((all[f] ?? 0) > 0.14, "\(f): \(all)") }
        #expect((climbers[.climb] ?? 0) > 0.5 && (sprinters[.aero] ?? 0) > 0.5)
        #expect((climbers[.steel] ?? 0) > 0.1 && (sprinters[.steel] ?? 0) > 0.1)
        let twelve = BotProfile.roster.map { BikeFrame.of(id: $0.id, helmet: .of($0)) }
        print("[frames] Bikar's own twelve: \(zip(BotProfile.roster, twelve).map { "\($0.id) \($1)" })")
        #expect(Set(twelve).count == 4)
    }

    /// Whichever the frame, a rider is one set of vertices, the same draws, and few enough triangles.
    @Test func aFrameCostsNoDraws() throws {
        let was = ModelLibrary.prefersHi
        defer { ModelLibrary.prefersHi = was }
        for hi in [false, true] {
            ModelLibrary.prefersHi = hi
            guard let levels = RiderModel.levels, levels[0].frames.count > 1 else { return }
            for (k, level) in levels.enumerated() {
                #expect(level.frames.count == 4 && level.frames.values.allSatisfy { $0.count == 4 } && level.bikes.count == 4)
                let all = level.frames.values.flatMap(\.values)
                #expect(Set(all.map { $0.sources(for: .vertex)[0].data }).count == 1)
                #expect(Set(all.map(\.elements.count)).count == 1)
                #expect(all.allSatisfy { $0.elements.last!.bytesPerIndex == 2 }, "at most 65,535 corners")
                func count(_ f: BikeFrame) -> Int { level.frames[f]?[.road]?.elements.last?.primitiveCount ?? 0 }
                let aero = count(.aero), most = [150, 16, 0][k] + (hi && k == 0 ? 650 : 0)
                let bytes = all[0].sources.map(\.data.count).reduce(0, +) + all.map { $0.elements.last!.data.count }.reduce(0, +)
                print("[frames] \(hi ? "Ultra" : "level") \(k): \(BikeFrame.allCases.map { "\($0) \(count($0))" }), rider \(level.triangles), corners \(all[0].sources(for: .vertex)[0].vectorCount), \(bytes) bytes")
                for f in BikeFrame.allCases { #expect(count(f) <= aero + most, "\(f) at level \(k)") }
                // (The near rider's own limit, `HelmetTests`', on the dearest frame.)
                if k == 0, !hi { #expect(level.triangles + BikeFrame.allCases.map(count).max()! - aero < 15_000) }
            }
        }
    }

    /// Every design meets the same saddle, bar, pedals and wheels, and keeps out of the tyres.
    @Test func everyFrameKeepsTheContactPoints() throws {
        guard let levels = RiderModel.levels, levels[0].frames.count > 1 else { return }
        let rear = SIMD3<Float>(0, 0.34, 0.5), front = SIMD3<Float>(0, 0.34, -0.52), crank = SIMD3<Float>(0, 0.29, 0.06)
        for (k, level) in levels.enumerated() {
            var corners: [BikeFrame: Set<Int>] = [:]
            var at: [SIMD3<Float>] = []
            for (f, bike) in level.bikes {
                let v = bike.sources(for: .vertex)[0], d = bike.elements[0].data
                #expect(bike.elements[0].bytesPerIndex == 2)
                corners[f] = d.withUnsafeBytes { Set($0.bindMemory(to: UInt16.self).map(Int.init)) }
                at = v.data.withUnsafeBytes { raw in (0..<v.vectorCount).map { i in
                    let o = v.dataOffset + i * v.dataStride
                    return SIMD3(raw.loadUnaligned(fromByteOffset: o, as: Float.self), raw.loadUnaligned(fromByteOffset: o + 4, as: Float.self),
                                 raw.loadUnaligned(fromByteOffset: o + 8, as: Float.self))
                } }
                let points = corners[f]!.map { at[$0] }
                // What the rider holds, sits on and turns: one and the same on them all.
                let top = points.filter { $0.y > 1.0 && $0.z > 0.05 }.map(\.y).max() ?? 0
                #expect(abs(top - 1.0378) < 0.04, "\(f) level \(k): the saddle's at \(top)")
                let wide = points.filter { $0.z < -0.45 && $0.y > 0.8 }.map { abs($0.x) }.max() ?? 0
                #expect(wide > 0.18, "\(f) level \(k): its bar")
                for (name, p, reach) in [("rear axle", rear, Float(0.09)), ("front axle", front, 0.09), ("cranks", crank, 0.07)] {
                    #expect(points.contains { simd_distance($0, p) < reach }, "\(f) level \(k) doesn't reach the \(name)")
                }
                // No corner in a tyre (its middle 34 cm from the axle, 1.3 cm either side).
                for hub in [rear, front] {
                    let inside = points.filter { let d = $0 - hub; return abs(d.x) < 0.012 && abs((d.y * d.y + d.z * d.z).squareRoot() - 0.326) < 0.012 }
                    #expect(inside.isEmpty, "\(f) level \(k) runs through a tyre: \(inside.prefix(2))")
                }
            }
        }
        // On a rider: the hands, the wheels and the cranks are where they are on any.
        let riders = BikeFrame.allCases.map { f in var l = RiderNode.Look(jersey: .red); l.frame = f; return RiderNode(look: l, label: nil) }
        let parts = ["wheel", "crank", "shin", "shoe"]
        func places(_ r: RiderNode) -> [SIMD3<Float>] {
            var out: [SIMD3<Float>] = []
            r.root.enumerateHierarchy { n, _ in if let name = n.name, parts.contains(where: name.hasPrefix) { out.append(n.simdWorldPosition) } }
            return out
        }
        #expect(riders.allSatisfy { places($0) == places(riders[0]) })
    }

    /// A pooled rider handed another's look rides their bike, and one nothing's known about is in plain paint.
    @Test func aRiderHandedAnothersNodeRidesTheirBike() throws {
        guard let levels = RiderModel.levels, levels[0].frames.count > 1 else { return }
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        for f in BikeFrame.allCases + [.aero] {
            var l = RiderNode.Look(jersey: .blue, helmetShape: .climb)
            l.frame = f
            r.setLook(l)
            for (k, d) in [Float(5), 30, 120].enumerated() {
                for _ in 0..<2 { r.setCameraDistance(d) }
                let g = try #require(r.root.childNode(withName: "statics", recursively: true)?.geometry)
                #expect(g.elements.last?.data == levels[k].frames[f]?[.climb]?.elements.last?.data, "\(f) at level \(k)")
            }
        }
        let plain = RiderNode.Look(jersey: .red).bikePaint(carbon: .black)
        #expect(plain.zones["paint_top"] == .red && plain.zones["paint_fork"] == .red && Set(plain.down) == [plain.zones["paint_head"]!])
    }

    /// Every way of painting shows: something on the bike stands out from its own colour, whatever the colours.
    @Test func everyLiveryStandsOut() {
        let colours: [UIColor] = [.red, .blue, .white, .black, .yellow]
        for frame in BikeFrame.allCases { for livery in BikeLivery.allCases.dropFirst() { for bike in colours { for jersey in colours {
            var l = RiderNode.Look(jersey: jersey)
            l.bike = bike; l.frame = frame; l.livery = livery
            let paint = l.bikePaint(carbon: .black)
            #expect(paint.zones.count == 6 && paint.down.count == RiderModel.columns)
            #expect(paint.down.contains { !$0.isEqual(bike) }, "\(frame) \(livery)")
        } } } }
        // A fade goes from one colour to the other a little at a time: no step you could see.
        var l = RiderNode.Look(jersey: .red)
        l.bike = .blue; l.livery = .fade
        let reds = l.bikePaint(carbon: .black).down.map { c in var r: CGFloat = 0; c.getRed(&r, green: nil, blue: nil, alpha: nil); return r }
        #expect(reds.first! < 0.01 && reds.last! > 0.99 && zip(reds, reds.dropFirst()).allSatisfy { $1 >= $0 && $1 - $0 < 0.05 })
    }

    /// About half the steel bikes have tan sidewalls and silver rims, whatever the kit; that's paint, on the same wheel as anyone's.
    @Test func halfTheSteelHasTanSidewalls() throws {
        #expect(RiderFinish.look.tanwall != nil)
        let ids = (0..<4000).map { "rider \($0)" }
        for f in BikeFrame.allCases {
            let tan = Double(ids.count { BikeFrame.tanWalls(id: $0, frame: f) }) / 4000
            #expect(f == .steel ? abs(tan - 0.5) < 0.05 : tan == 0, "\(f): \(tan)")
        }
        print("[frames] tan walls: \(BotProfile.roster.map(\.id).filter { BikeFrame.tanWalls(id: $0, frame: .steel) })")
        func rows(_ f: BikeFrame, tan: Bool) throws -> Data {
            var l = RiderNode.Look(jersey: .red)
            (l.frame, l.tanWalls) = (f, tan)
            let m = SCNMaterial()
            RiderModel.paint(m, for: l)
            return try #require((m.diffuse.contents as? UIImage)?.pngData())
        }
        #expect(try rows(.steel, tan: true) != rows(.aero, tan: false))
        #expect(try rows(.steel, tan: false) == rows(.aero, tan: false))
    }

    /// Your own rider is on the bike everyone else sees you on, on the road, the Kit page and the podium; on the aero one until you have a key.
    @Test func youRideTheBikeOthersSee() throws {
        let was = MyHelmet.id
        defer { MyHelmet.use(id: was) }
        MyHelmet.use(id: nil)
        var mine = RiderLook(Kit())
        MyHelmet.dress(&mine)
        #expect(mine.frame == .aero && mine.livery == .plain && !mine.tanWalls && mine.helmetShape == .road)
        let key = Data(repeating: 7, count: 32)
        var seen = Set<BikeFrame>()
        for id in (0..<24).map({ String(format: "%064x", $0 * 7919) }) {
            MyHelmet.use(id: id)
            mine = RiderLook(Kit())
            MyHelmet.dress(&mine)
            // (As another phone works you out: `MultiplayerSession.look`.)
            let r = MultiplayerSession.Rider(id: id, key: key, name: "You", flag: "", category: "B", jersey: 0, accent: 0, helmet: 0, pattern: .solid, kind: .human)
            var theirs = RiderLook(Kit())
            theirs.helmetShape = MultiplayerSession.helmet(r)
            theirs.mount(id: r.id)
            #expect((mine.helmetShape, mine.frame, mine.livery) == (theirs.helmetShape, theirs.frame, theirs.livery) && mine.tanWalls == theirs.tanWalls)
            seen.insert(mine.frame)
            guard let level = RiderModel.levels?.first, level.frames.count > 1 else { continue }
            let row = ResultRow(id: "you", name: "You", emoji: "", colorHex: 0, isUser: true, time: 1, position: 1, helmet: mine.helmetShape.rawValue)
            let record = RideRecord(id: UUID(), date: Date(), courseName: "", courseSubtitle: "", courseType: .rolling, movingTime: 600, distance: 5000, ascent: 0,
                                    avgPower: 200, normalizedPower: 200, maxPower: 400, avgCadence: 90, kilojoules: 120, tss: 15, intensityFactor: 0.8, ftp: 250,
                                    fieldSize: 1, results: [row], completed: true)
            let bike = PodiumScene.make(record, kit: Kit(), mapKit: true).rootNode.childNode(withName: "statics", recursively: true)?.geometry
            #expect(bike?.elements.last?.data == level.frames[mine.frame]?[mine.helmetShape]?.elements.last?.data)
        }
        #expect(seen.count == 4)
    }

    /// Pictures for looking at: TEST_RUNNER_BIKAR_FRAME_PICTURES=<folder>.
    @Test func pictures() throws {
        guard let folder = ProcessInfo.processInfo.environment["BIKAR_FRAME_PICTURES"] else { return }
        let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), lights = RiderLights(a, cycling: false, shadows: nil)
        let mats = WorldMaterials(a, fogBase: 0, grid: false), scene = SCNScene()
        scene.background.contents = UIColor.lightGray
        for n in [lights.ambient, lights.sun, lights.rim] { scene.rootNode.addChildNode(n) }
        let kits: [(UIColor, UIColor, UIColor)] = [(.magenta, .black, .cyan), (.systemTeal, .systemBlue, .systemYellow), (.systemGreen, .white, .black), (.orange, .purple, .white)]
        let paint: [BikeLivery] = [.fade, .panel, .front, .fade]
        let riders = zip(BikeFrame.allCases, zip(kits, paint)).map { f, k in
            var l = RiderNode.Look(jersey: k.0.0)
            l.bike = k.0.1; l.accent = k.0.2; l.frame = f; l.livery = k.1; l.tanWalls = f == .steel
            let r = RiderNode(look: l, label: nil)
            r.eachLitMaterial { mats.fog($0) }
            r.setCameraDistance(3)
            return r
        }
        let camera = SCNNode()
        camera.camera = SCNCamera()
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        func shoot(_ name: String, _ eye: SIMD3<Float>, _ to: SIMD3<Float>, _ fov: CGFloat, _ size: CGSize) throws {
            camera.camera?.fieldOfView = fov
            camera.simdPosition = eye
            camera.simdLook(at: to, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            _ = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
            try renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        for (f, r) in zip(BikeFrame.allCases, riders) {
            scene.rootNode.addChildNode(r.root)
            try shoot("\(f)", SIMD3(4.2, 1.05, 0.9), SIMD3(0, 0.62, 0), 24, CGSize(width: 1400, height: 1100))
            r.root.removeFromParentNode()
        }
        // The four in a row, and from behind.
        for (i, r) in riders.enumerated() {
            r.root.simdPosition = SIMD3(0, 0, (Float(i) - 1.5) * 2.0)
            scene.rootNode.addChildNode(r.root)
        }
        try shoot("row", SIMD3(13, 1.3, 0), SIMD3(0, 0.82, 0), 13, CGSize(width: 2600, height: 640))
        for (i, r) in riders.enumerated() { r.root.simdPosition = SIMD3((Float(i) - 1.5) * 0.9, 0, 0) }
        try shoot("behind", SIMD3(0, 1.7, 7.5), SIMD3(0, 0.8, 0), 18, CGSize(width: 1800, height: 1000))
    }
}
