import Foundation
import Metal
import SceneKit
import Testing
import UIKit
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A model's own normals (its file's `vn`) shade it round; whatever has none is drawn faceted.
@MainActor
struct OwnNormalTests {
    static let side = 256

    /// The mesh before a camera, in the sun from up, left and behind you, by the props' material; `old`: by the faceted
    /// shader alone, which takes no notice of a model's normals.
    static func picture(_ m: MeshData, old: Bool = false, from eye: SIMD3<Float> = SIMD3(0, 0.6, 3.2), at target: SIMD3<Float> = .zero, side: Int = side) throws -> UIImage {
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        a.sunDir = simd_normalize(SIMD3(-0.6, 0.7, 0.5))
        a.clouds = 0
        let mats = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false)
        if old { mats.props.shaderModifiers = [.fragment: WorldShaders.lit] }
        let scene = SCNScene()
        scene.background.contents = UIColor.gray
        scene.rootNode.addChildNode(try #require(m.makeGeometry()).node(mats.props))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.05
        camera.camera?.zFar = 5000                                      // or a big model, stood well back from, is cut away
        camera.camera?.fieldOfView = 45
        camera.simdPosition = eye
        camera.simdLook(at: target)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        mats.props.set("wMisc", SIMD4(0, 0, 0, 0))
        return renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .none)
    }

    static func bytes(_ i: UIImage, colour: Bool = false) throws -> [UInt8] {
        let c = try #require(i.cgImage), d = try #require(c.dataProvider?.data as Data?)
        if colour { return (0..<c.height).flatMap { y in (0..<c.width * 4).map { d[y * c.bytesPerRow + $0] } } }
        return (0..<c.height).flatMap { y in (0..<c.width).map { d[y * c.bytesPerRow + $0 * c.bitsPerPixel / 8 + 1] } }
    }

    /// The most two pictures differ at any pixel, and on average.
    static func apart(_ a: UIImage, _ b: UIImage) throws -> (most: Int, mean: Double) {
        let p = try bytes(a), q = try bytes(b)
        let d = zip(p, q).map { abs(Int($0) - Int($1)) }
        return (d.max() ?? 0, Double(d.reduce(0, +)) / Double(max(d.count, 1)))
    }

    /// The same picture, but for rounding: the longer shader puts a pixel or so one level (of 255) out, never a face.
    static func same(_ a: UIImage, _ b: UIImage) throws -> Bool {
        let d = zip(try bytes(a), try bytes(b)).map { abs(Int($0) - Int($1)) }
        return (d.max() ?? 0) <= 1 && d.count { $0 > 0 } <= 4
    }

    /// A ball of flat faces; `normals`: 1 out, -1 in, 0 none; `inward`: its faces wound the other way.
    static func ball(normals k: Float, inward: Bool = false, at c: SIMD3<Float> = .zero) -> MeshData {
        var m = MeshData()
        func p(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let u = Float(i) / 10 * 2 * .pi, v = Float(j) / 6 * .pi
            return SIMD3(cos(u) * sin(v), cos(v), sin(u) * sin(v))
        }
        for i in 0..<10 { for j in 0..<6 {
            let q = [p(i, j), p(i + 1, j), p(i, j + 1), p(i + 1, j + 1)]
            let v = q.map { n in
                if k != 0 { m.normals.append(n * k) }
                return m.vertex(c + n, SIMD3(repeating: 0.5))
            }
            if inward { m.quad(v[1], v[0], v[3], v[2]) } else { m.quad(v[0], v[1], v[2], v[3]) }
        } }
        return m
    }

    @Test func whatHasNoNormalsIsDrawnAsBefore() throws {
        var town = MeshData()
        town.box(SIMD3(-0.7, -0.8, 0), SIMD3(0.8, 1.2, 0.8), yaw: 0.5, SIMD3(0.6, 0.3, 0.2))
        town.prism(SIMD3(0.7, -0.8, 0), r0: 0.4, r1: 0.2, height: 1.2, sides: 9, SIMD3(0.2, 0.5, 0.3))
        let was = try Self.picture(town, old: true), alone = try Self.picture(town)
        #expect(try Self.apart(was, alone).most == 0, "a mesh without normals")
        // The same beside something with normals, out of sight behind the camera: the corners without are marked so.
        for first in [true, false] {
            var both = MeshData()
            if first { both.append(Self.ball(normals: 1, at: SIMD3(0, 0, 9))); both.append(town, .place(.zero)) } else { both.append(town); both.append(Self.ball(normals: 1, at: SIMD3(0, 0, 9))) }
            #expect(both.normals.count == both.positions.count)
            let now = try Self.picture(both), before = try Self.picture(both, old: true)
            print("[vn] beside one with normals (\(first ? "after" : "before") it): \(try Self.apart(before, now)) from the same mesh as it was, \(try Self.apart(was, before)) between it and the mesh alone, both as they were")
            #expect(try Self.same(before, now), "beside one with normals")
        }
        // And corners added one at a time after some with normals.
        var after = Self.ball(normals: 1, at: SIMD3(0, 0, 9))
        after.box(SIMD3(-0.7, -0.8, 0), SIMD3(0.8, 1.2, 0.8), yaw: 0.5, SIMD3(0.6, 0.3, 0.2))
        after.prism(SIMD3(0.7, -0.8, 0), r0: 0.4, r1: 0.2, height: 1.2, sides: 9, SIMD3(0.2, 0.5, 0.3))
        let now = try Self.picture(after), before = try Self.picture(after, old: true)
        print("[vn] added after one with normals: \(try Self.apart(before, now))")
        #expect(try Self.same(before, now), "added after one with normals")
    }

    /// Normals round a ball off, and it looks the same whichever way its faces or its normals point.
    @Test func aModelsNormalsRoundIt() throws {
        let flat = try Self.picture(Self.ball(normals: 0)), round = try Self.picture(Self.ball(normals: 1))
        // The biggest step between neighbours along the middle row, inside the ball.
        func step(_ i: UIImage) throws -> Int {
            let b = try Self.bytes(i), w = try #require(i.cgImage).width, y = w / 2
            return (w / 4..<w * 3 / 4).map { abs(Int(b[y * w + $0]) - Int(b[y * w + $0 + 1])) }.max() ?? 0
        }
        let edges = (try step(flat), try step(round))
        print("[vn] a ball's biggest step across its middle: \(edges.0) flat, \(edges.1) round")
        #expect(edges.1 * 2 < edges.0)
        for (k, inward) in [(Float(1), true), (-1, false), (-1, true)] {
            let d = try Self.apart(round, Self.picture(Self.ball(normals: k, inward: inward)))
            print("[vn] normals \(k), wound \(inward ? "in" : "out"): at most \(d.most) apart, \(d.mean) on average")
            #expect(d.mean < 0.5)
        }
    }

    /// Appended copies' normals turn with them, and a corner's place among the marked ones holds through copies of copies.
    @Test func normalsFollowACopy() {
        var m = MeshData()
        m.append(Self.ball(normals: 1), .place(SIMD3(5, 0, 0), yaw: 1.1, scale: 2))
        for (p, n) in zip(m.positions, m.normals) { #expect(simd_distance(simd_normalize(p - SIMD3(5, 0, 0)), n) < 1e-3) }
        m.append(Self.ball(normals: 0))
        var again = MeshData()
        again.append(m, .place(.zero, yaw: 0.3, scale: 3))
        #expect(again.normals.suffix(Self.ball(normals: 0).positions.count).allSatisfy { $0 == MeshData.noNormal })
    }

    /// A face whose corners disagree about which side is out is all on one side once read: no line across it, and only
    /// the corners at fault get one of their own. A face that agrees is left alone.
    @Test func aFaceIsAllOnOneSide() throws {
        func sheet(_ wrong: SIMD3<Float>?) -> MeshData {
            var m = MeshData()
            for (k, p) in [SIMD3<Float>(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(-1, 1, 0), SIMD3(1, 1, 0)].enumerated() {
                m.normals.append(k == 3 ? wrong ?? SIMD3(0, 0, 1) : SIMD3(0, 0, 1))
                m.vertex(p, SIMD3(repeating: 0.5))
            }
            m.quad(0, 1, 2, 3)
            return m
        }
        let right = try Self.picture(sheet(nil))
        let wrongs: [SIMD3<Float>] = [simd_normalize(SIMD3<Float>(0.3, 0, -1)), simd_normalize(SIMD3<Float>(0.2, -0.5, -1))]
        for wrong in wrongs {
            var m = sheet(wrong)
            let was = try Self.apart(right, Self.picture(m))
            m.settleNormals()
            let now = try Self.apart(right, Self.picture(m))
            print("[vn] a corner facing the wrong way: \(was) from the right picture as it came, \(now) settled")
            #expect(m.positions.count == 5 && m.colors.count == 5 && m.uvs.count == 5 && m.normals.count == 5)
            #expect(was.most > 20 && now.most < was.most / 2)
        }
        var ball = Self.ball(normals: 1)
        let before = ball
        ball.settleNormals()
        #expect(ball.positions == before.positions && ball.indices == before.indices && ball.normals == before.normals)
    }

    /// A model's faces, all its materials together, plain.
    private static func mesh(_ url: URL, _ mats: ModelMaterials) -> MeshData? {
        guard let model = ModelLibrary.load(url, name: url.deletingPathExtension().lastPathComponent, materials: mats) else { return nil }
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, matrix_identity_float4x4)
        var m = sink.props
        for t in sink.textured.values { m.append(t) }
        for t in [sink.glow, sink.windows, sink.boards] { m.append(t) }
        for i in m.uvs.indices { m.uvs[i] = .zero }
        for i in m.colors.indices { m.colors[i].w = 1 }
        return m.isEmpty ? nil : m
    }

    /// Pictures of a folder of models with normals of their own: `TEST_RUNNER_BIKAR_VN_IN` their folder,
    /// `TEST_RUNNER_BIKAR_VN_OUT` where the pictures go.
    @Test func pictures() throws {
        let env = ProcessInfo.processInfo.environment
        guard let from = env["BIKAR_VN_IN"], let to = env["BIKAR_VN_OUT"] else { return }
        let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/Base").resolvingSymlinksInPath()
        // `TEST_RUNNER_BIKAR_VN_WAS`, a folder of an earlier version of the models: drawn beside these, both with their
        // own normals.
        let was = env["BIKAR_VN_WAS"].map { URL(fileURLWithPath: $0) }
        let own = URL(fileURLWithPath: from).appendingPathComponent("materials.json")
        let mats = try ModelMaterials.read(Data(contentsOf: FileManager.default.fileExists(atPath: own.path) ? own : base.appendingPathComponent("materials.json")))
        var urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: from), includingPropertiesForKeys: nil).filter { $0.pathExtension == "obj" }
        if was == nil { for n in ["animals/cow-friesian", "animals/horse", "animals/deer", "people/spectator-mars-1"] { urls.append(base.appendingPathComponent("models/\(n).obj")) } }
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = url.deletingPathExtension().lastPathComponent
            guard let m = Self.mesh(url, mats) else { print("[vn] \(name): not read"); continue }
            var before = m
            if let was {
                guard let w = Self.mesh(was.appendingPathComponent(url.lastPathComponent), mats) else { print("[vn] \(name): nothing to put beside it"); continue }
                before = w
            }
            let lo = m.positions.reduce(m.positions[0]) { simd_min($0, $1) }, hi = m.positions.reduce(m.positions[0]) { simd_max($0, $1) }
            let mid = (lo + hi) / 2, r = simd_length(hi - lo) / 2
            let way = simd_normalize(SIMD3(-0.7, 0.45, 1)) * r
            let then = try Self.picture(before, old: was == nil, from: mid + way * 2.6, at: mid, side: 512), now = try Self.picture(m, from: mid + way * 2.6, at: mid, side: 512)
            // And from as far as a far version is first drawn (400 m), at a phone's own pixels, enlarged.
            let away = max(400, r * 2.6), wide = min(Int(1170 / 2 / tan(Float.pi / 8) * r / away) * 2, 1170)
            let wasFar = try Self.picture(before, old: was == nil, from: mid + simd_normalize(way) * away, at: mid, side: 1170)
            let nowFar = try Self.picture(m, from: mid + simd_normalize(way) * away, at: mid, side: 1170)
            print("[vn] \(name): \(m.positions.count) corners, \(m.normals.filter { simd_length_squared($0) > 0.01 }.count) with normals; \(try Self.apart(then, now))")
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let pair = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 1024), format: format).image { _ in
                then.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512)); now.draw(in: CGRect(x: 512, y: 0, width: 512, height: 512))
                for (i, far) in [wasFar, nowFar].enumerated() {
                    guard let cg = far.cgImage?.cropping(to: CGRect(x: (1170 - wide) / 2, y: (1170 - wide) / 2, width: wide, height: wide)) else { continue }
                    UIImage(cgImage: cg).draw(in: CGRect(x: i * 512, y: 512, width: 512, height: 512))
                }
            }
            try pair.pngData()?.write(to: URL(fileURLWithPath: to).appendingPathComponent("vn-\(name).png"))
        }
    }
}
