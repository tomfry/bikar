import Foundation
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What a map's landmark book draws keeps every face of its models, whatever they're drawn with.
@MainActor @Suite(.serialized) struct LandmarkFarTests {
    /// A folder of models as a map's is, registered as the library `name`: a square metre of each material named.
    static func library(_ name: String, _ models: [String: [String]], materials: String = "{}") throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        try Data("{ \"materials\": \(materials) }".utf8).write(to: dir.appendingPathComponent("materials.json"))
        for (file, faces) in models {
            var obj = "vt 0 0\nvt 1 0\nvt 1 1\nvt 0 1\n"
            for (i, material) in faces.enumerated() {
                let x = Double(i) * 2, v = i * 4
                obj += "v \(x) 0 0\nv \(x + 1) 0 0\nv \(x + 1) 1 0\nv \(x) 1 0\n"
                obj += "usemtl \(material)\nf \(v + 1)/1 \(v + 2)/2 \(v + 3)/3 \(v + 4)/4\n"
            }
            try Data(obj.utf8).write(to: dir.appendingPathComponent("models/\(file).obj"))
        }
        ModelLibrary.release()
        ModelLibrary.register(name, folder: dir)
        return dir
    }

    /// Pictures as materials.json names them: one by the file's `vt`, one glowing, one laid on by projection.
    static let pictured = """
    { "poster": { "texture": "poster.png", "color": "#ff0000" }, "runes": { "texture": "runes.png", "color": "#00ff00", "glow": 2 },
      "wall": { "texture": "base:brick.png", "project": "box", "tile": 1 } }
    """

    static func triangles(_ g: [GeometryBox?]) -> Int { g.reduce(0) { $0 + ($1?.geometry.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0) } }

    /// A placed model (a bridge on a map file) is drawn whole, its textured faces, water and boards too, and its lamps
    /// aren't counted twice.
    @Test func aPlacedModelKeepsAllItsFaces() throws {
        let faces = ["plain", "poster", "runes", "wall", "water", "falls", "screen", "board", "windows", "sway", "light", "halo", "lamplight"]
        let dir = try Self.library("placed-test", ["bridge": faces], materials: Self.pictured)
        defer { ModelLibrary.release(); try? FileManager.default.removeItem(at: dir) }
        let placed = PlacedModels(items: [.init(ref: "placed-test:bridge", transform: .place(SIMD3(100, 5, -40)))], lamps: [])
        let ch = try #require(placed.chunks().first)
        // Two triangles a face, all but the lamp's, which isn't drawn.
        #expect(Self.triangles(ch.geos) + Self.triangles(ch.texturedGeos.map(\.box)) == 2 * (faces.count - 1))
        #expect(ch.texturedGeos.count == 1, "the projected picture has a mesh of its own")
        #expect(ch.lamps.isEmpty, "its lamps light the road through the road's chunks")
    }

    /// A landmark's model is drawn whole too: a face with a picture by its `vt` in its material's colour, a glowing one
    /// with the glow, boards without the coordinates a lit mesh would read as flags.
    @Test func aLandmarkKeepsAllItsFaces() throws {
        let faces = ["plain", "poster", "runes", "wall", "water", "falls", "screen", "board", "windows", "sway", "light", "halo"]
        let dir = try Self.library("landmark-test", ["tower": faces], materials: Self.pictured)
        defer { ModelLibrary.release(); try? FileManager.default.removeItem(at: dir) }
        let d = try #require(LandmarkModels.drawn("landmark-test:tower"))
        let k = d.kit
        let meshes = [k.props, k.windows, k.glow, k.halos, k.animated, k.water, k.pools, d.falls, d.screen] + k.textured.values
        #expect(meshes.reduce(0) { $0 + $1.indices.count / 3 } == 2 * faces.count)
        #expect(k.props.colors.contains { $0.x > 0.99 && $0.y < 0.01 && $0.z < 0.01 }, "the poster, red as its material")
        #expect(k.glow.colors.contains { $0.y > 1.9 && $0.x < 0.01 }, "the runes, glowing green")
        #expect(k.props.uvs.allSatisfy { $0 == .zero })
        #expect(k.textured.count == 1)
    }

    /// A landmark's paving (`drape`) lies on the ground drawn under it wherever the landmark stands and however it's
    /// turned, and its `stand` parts stand on their own ground; the rest stays level with its origin.
    @Test func aLandmarksPavingLiesOnTheGround() throws {
        let dir = try Self.library("drape-test", ["square": ["drape"]])
        defer { ModelLibrary.release(); try? FileManager.default.removeItem(at: dir) }
        let obj = """
        usemtl plain
        v 0 3 0\nv 1 3 0\nv 1 3 1
        f 1 2 3
        usemtl drape
        v -20 0.1 -20\nv -20 0.1 20\nv 20 0.1 20\nv 20 0.1 -20
        f 4 5 6 7
        o stand-lamp
        # pivot 15 0 15
        usemtl iron
        v 0 0 0\nv 0 5 0\nv 0.1 5 0
        f 8 9 10
        """
        try Data(obj.utf8).write(to: dir.appendingPathComponent("models/square.obj"))
        ModelLibrary.release()
        ModelLibrary.register("drape-test", folder: dir)
        let w = WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: "geant"), ftp: 250, mass: 87), choice: SceneryChoice())
        let road = RouteDressing.roads(w)[0], f = road.frame(road.line.length * 0.4)
        let t = simd_float4x4.place(f.p + SIMD3(f.r.x, 0, f.r.y) * 45, yaw: 0.6)
        let d = try #require(LandmarkModels.drawn("drape-test:square", on: (w, t)))
        let ground = Landmarks.CityBuild.DrawnGround(w)
        var paved = 0, lamp = 0, level = 0
        for p in d.kit.props.positions {
            let q = t * SIMD4(p, 1), over = q.y - ground.at(SIMD2(q.x, q.z))
            if abs(p.y - 3) < 0.001, p.x <= 1.001, p.x >= 0, p.z >= 0 { level += 1; continue }
            if abs(p.x - 15) < 0.11, abs(p.z - 15) < 0.01, over > 4 || over < 0.05 { lamp += 1; continue }
            #expect(over > -0.05 && over < 0.6, "paving \(over) m over the ground at \(p)")
            paved += 1
        }
        #expect(level == 3 && lamp >= 2 && paved >= 4)
    }

    /// A placed bridge's far version is the one its entry names, even beside a `.far.obj` of its model's; without a name
    /// it's the model's own, and with neither it has none. A name that isn't there isn't stood in for.
    @Test func aPlacedModelsFarVersionIsTheOneItsEntryNames() throws {
        let dir = try Self.library("far-test", ["bridge": ["plain", "plain", "plain", "plain"], "bridge.far": ["plain", "plain", "plain"],
                                                "bridge-low": ["plain"], "arch": ["plain", "plain"]])
        defer { ModelLibrary.release(); try? FileManager.default.removeItem(at: dir) }
        func far(_ model: String, _ named: String?) -> Int? {
            LandmarkModels.far(of: .init(model: model, far: named, routes: [], at: .zero, y: 0, yaw: 0, table: true), library: "far-test")
                .map { $0.kit.props.indices.count / 3 }
        }
        #expect(far("bridge", "bridge-low") == 2, "the one it names")
        #expect(far("bridge", nil) == 6, "its model's own")
        #expect(far("arch", nil) == nil && far("bridge", "missing") == nil)
    }

    /// A box `size` metres a side, its foot at the origin.
    static func kit(_ size: Float) -> Landmarks.Kit {
        var k = Landmarks.Kit()
        k.props.box(.zero, SIMD3(repeating: size), .one)
        return k
    }

    /// A city's landmark is drawn in full near the camera and in its far version beyond, each by its own distance; it
    /// doesn't flip on the line; and what turns on it changes with it.
    @Test func aLandmarkFarOffIsDrawnInItsFarVersion() {
        var piece = LandmarkPiece(Self.kit(40), far: Self.kit(38), .place(SIMD3(1000, 0, 500)))
        #expect(piece.lo == SIMD2(980, 480) && piece.hi == SIMD2(1020, 520))
        piece.cover(SIMD3(1000, 60, 500), radius: 60)
        #expect(piece.lo == SIMD2(940, 440) && piece.hi == SIMD2(1060, 560))
        #expect(piece.triangles == piece.farTriangles && piece.triangles > 0)
        let lod = CityLOD(), full = SCNNode(), far = SCNNode()
        full.isHidden = true
        (lod.near, lod.release) = (380, 450)
        lod.landmarks = [.init(lo: piece.lo, hi: piece.hi, full: [full], far: [far])]
        for (x, near) in [(100.0, false), (550, false), (561, true), (520, true), (480, false), (520, false), (1000, true)] as [(Float, Bool)] {
            lod.update(camera: SIMD3(x, 5, 500))
            #expect(full.isHidden != near && far.isHidden == near, "at \(x)")
        }
    }

    /// A set piece the same, by SceneKit's levels of detail: every mesh changes at the same distance (one middle and size
    /// for them all), its textured faces to nothing (the far version's are lit faces); on the map's table it's the far one.
    @Test func aSetPieceFarOffIsDrawnInItsFarVersion() throws {
        let w = try #require(Atlas.world("tour"))
        let mats = WorldMaterials(w.atmosphere, fogBase: 0, grid: false)
        var p = SetPieces.Piece(name: "tower", origin: .zero, height: 40)
        p.kit.textured[ModelTextures.key("base:brick.png", .init(space: .box))] = Self.kit(40).props
        p.kit.halos.quad(p.kit.halos.vertex(.zero, .one), p.kit.halos.vertex(.zero, .one), p.kit.halos.vertex(.zero, .one), p.kit.halos.vertex(.zero, .one))
        p.kit.glow.box(SIMD3(0, 40, 0), SIMD3(repeating: 2), .one)
        p.far = (Self.kit(40), MeshData())
        let ride = SetPieces.nodes(p, near: 380, world: w, mats: mats)
        #expect(ride.count == 4, "lit (the far version's), glow, halos, the picture's")
        let changing = ride.compactMap(\.geometry).filter { !($0.levelsOfDetail ?? []).isEmpty }
        #expect(changing.count == 3)
        let radius = simd_length(SIMD3<Float>(20, 21, 20))
        #expect(changing.allSatisfy { abs(Float($0.levelsOfDetail![0].worldSpaceDistance) - 380 - radius) < 0.01 })
        #expect(Set(ride.map { "\($0.simdPosition) \($0.boundingBox)" }).count == 1)
        func triangles(_ g: SCNGeometry?) -> Int { g?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0 }
        #expect(changing.reduce(0) { $0 + triangles($1.levelsOfDetail![0].geometry) } == triangles(changing[0].levelsOfDetail![0].geometry) + 2)
        let table = SetPieces.nodes(p, near: nil, world: w, mats: mats)
        #expect(table.count == 2 && table.allSatisfy { ($0.geometry?.levelsOfDetail ?? []).isEmpty })
    }

    /// `-bikar-perf` counts what's drawn: a far version from where it changes, by the distance to the middle of the box
    /// wherever the node stands, nothing where the level has nothing, and a geometry with no levels as it is.
    @Test func thePerfCountTakesTheVersionDrawn() throws {
        func box() -> SCNGeometry { SCNBox(width: 2, height: 2, length: 2, chamferRadius: 0) }
        let full = box(), far = box(), farther = box()
        let n = SCNNode(geometry: full), parent = SCNNode()
        parent.addChildNode(n)
        parent.simdPosition = SIMD3(1000, 0, 0)
        n.simdPosition = SIMD3(0, 50, 0)
        let eye = { (d: Float) in SIMD3<Float>(1000 - d, 50, 0) }
        #expect(n.geometryDrawn(from: eye(500)) === full, "no levels of detail")
        full.levelsOfDetail = [SCNLevelOfDetail(geometry: far, worldSpaceDistance: 100), SCNLevelOfDetail(geometry: farther, worldSpaceDistance: 300)]
        for (d, g) in [(0, full), (99, full), (101, far), (299, far), (301, farther), (5000, farther)] as [(Float, SCNGeometry)] {
            #expect(n.geometryDrawn(from: eye(d)) === g, "\(d) m off")
        }
        full.levelsOfDetail = [SCNLevelOfDetail(geometry: nil, worldSpaceDistance: 100)]
        #expect(n.geometryDrawn(from: eye(50)) === full && n.geometryDrawn(from: eye(150)) == nil)
        #expect(SCNNode().geometryDrawn(from: .zero) == nil)
    }

    /// A bus or a cab at the kerb is in full only near you: its far version from about 60 m, not flipping on the line.
    @Test func aParkedCabIsInFullOnlyNearYou() throws {
        let w = try #require(Atlas.world("london"))
        let mats = WorldMaterials(w.atmosphere, fogBase: 0, grid: false)
        let look = try #require(MapKits.city("london"))
        let ref = try #require(look.vehicle("cab"))
        MapLife.Copies.release()
        defer { MapLife.Copies.release() }
        let n = MapLife.Copies.copy(ref, .place(SIMD3(100, 0, 0)), design: w.course.request.design, mats: mats)
        #expect(n.childNodes.count == 2, "in full, and far")
        func triangles(_ n: SCNNode) -> Int { n.childNodes.reduce(0) { $0 + ($1.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0) } }
        let full = n.childNodes[0], far = n.childNodes[1]
        #expect(triangles(far) > 0 && triangles(far) * 2 < triangles(full))
        for (x, near) in [(0.0, false), (39, false), (41, true), (165, true), (171, false), (165, false), (100, true)] as [(Float, Bool)] {
            MapLife.Copies.show(from: SIMD3(x, 0, 0))
            #expect(full.isHidden != near && far.isHidden == near, "from \(x)")
        }
    }

    /// The facades' pictures and the tyres' shade are the base's, and in the app: without one it's drawn plain white. The
    /// lit picture glows at the windows a house picks its lit ones from (`windowLitCells`), and is dark at the others.
    @Test func thePicturesOfWindowsAreTheBases() throws {
        for (name, w, h) in [("window-wall", 1024, 1024), ("window-wall-lit", 512, 512), ("tyre-contact", 96, 192), ("rider-shadow", 256, 256)] {
            let i = try #require(RetroTextures.base(name).cgImage)
            #expect(i.width == w && i.height == h, "\(name).png: \(i.width) x \(i.height)")
        }
        let lit = try #require(RetroTextures.windowLit.cgImage), n = RetroTextures.windowCells
        var px = [UInt8](repeating: 0, count: 512 * 512 * 4)
        px.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 2048, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(lit, in: CGRect(x: 0, y: 0, width: 512, height: 512))
        }
        let glowing = Set(RetroTextures.windowLitCells.map { $0.j * n + $0.i })
        for cell in 0..<n * n {
            // Low on the glass, beside its bar: clear of any blind.
            let x = (cell % n) * 32 + 20, y = (cell / n) * 32 + 25
            #expect((px[(y * 512 + x) * 4] > 40) == glowing.contains(cell), "window \(cell % n), \(cell / n)")
        }
    }

    /// What each course's landmarks come to, in full and in their far versions. `TEST_RUNNER_BIKAR_LANDMARK_COUNT=1`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_LANDMARK_COUNT"] != nil)) func count() throws {
        for d in MapLibrary.all {
            guard let w = Atlas.world(d.id) else { continue }
            if let site = Landmarks.Site.make(w) {
                let b = Landmarks.build(w), library = site.library ?? "base"
                // Every landmark and bridge on the course, its turning parts too.
                var all = 0, far = 0
                for name in site.placed.compactMap({ site.model($0, table: false) }) {
                    let ref = LandmarkModels.ref(name, library: library)
                    let full = ModelLibrary.model(ref)?.triangles ?? 0
                    all += full
                    far += ModelLibrary.model(ref, exactly: .far)?.triangles ?? full
                }
                let bridges = site.book.placed.filter { $0.routes.isEmpty || $0.routes.contains(site.route) }
                for pm in bridges {
                    let full = ModelLibrary.model(LandmarkModels.ref(pm.model, library: library))?.triangles ?? 0
                    all += full
                    far += LandmarkModels.far(of: pm, library: library)?.model.triangles ?? full
                }
                let names = site.placed.count + bridges.count
                // As the ride draws them, every 50 m of the lap: in full within 380 m.
                let line = w.route.main, still = all - b.pieces.reduce(0) { $0 + $1.triangles }
                var s = 0.0, worst = 0, sum = 0, n = 0
                while s < line.length {
                    let p = line.position(s)
                    let now = still + b.pieces.reduce(0) { $0 + (simd_length(simd_max(simd_max($1.lo - p, p - $1.hi), .zero)) < 380 ? $1.triangles : $1.farTriangles) }
                    worst = max(worst, now); sum += now; n += 1
                    s += 50
                }
                print("[count] \(d.id): \(names) landmarks and bridges (\(b.pieces.count) with a far version), \(all) in full, \(far) far; as drawn along the lap \(sum / max(n, 1)) on average, \(worst) at most (\(still) always)")
                var parked: [String: Int] = [:]
                for job in RouteDressing.jobs(w) where job.road == 0 {
                    for f in RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints ?? [] where ["bus", "cab"].contains(f.kind) { parked[f.kind, default: 0] += 1 }
                }
                print("[count] \(d.id): parked \(parked.sorted { $0.key < $1.key }) on \(Int(line.length)) m")
            } else {
                let plan = SetPieces.plan(w)
                guard !plan.pieces.isEmpty else { continue }
                let turning = plan.spinners.reduce((0, 0)) { ($0.0 + $1.mesh.indices.count / 3, $0.1 + ($1.far?.mesh ?? $1.mesh).indices.count / 3) }
                print("[count] \(d.id): \(plan.pieces.count) set pieces, \(plan.pieces.reduce(0) { $0 + $1.triangles }) full, \(plan.pieces.reduce(0) { $0 + $1.farTriangles }) far, turning \(turning.0) full \(turning.1) far")
                if d.id == "tour" { for p in plan.pieces { print("[count]   \(p.name): \(p.triangles) full, \(p.farTriangles) far") } }
            }
        }
    }
}
