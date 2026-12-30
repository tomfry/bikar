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

/// A leaf card is lit by its crown's round normals, whichever side of it you see: SceneKit turns the normals of a
/// double-sided face's back round, which would light the leaves wound that way from below.
@MainActor
struct LeafLightTests {
    /// How bright (0–255, green) a square standing before the camera is drawn by the foliage's material, its corners'
    /// normals `normal`, wound to face the camera or away from it: a leaf card, or a piece of one of the crowd's people
    /// (`CrowdRig`, whose corners carry their numbers packed). `grass`: a swaying blade instead, its top this far towards
    /// the camera (m).
    static func brightness(_ normal: SIMD3<Float>, facing: Bool, crowd: Bool = false, grass: Float? = nil) throws -> Double {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        a.sunDir = SIMD3(0, 1, 0)
        a.clouds = 0
        let mats = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false)
        var m = MeshData()
        let size: Float = CrowdRig.placed(yaw: 0, scale: 1).scale
        for p in [SIMD3<Float>(-0.4, 0.4, 0), SIMD3(0.4, 0.4, 0), SIMD3(0.4, 1.2, 0), SIMD3(-0.4, 1.2, 0)] {
            if crowd {
                let q = try #require(CrowdRig.quantise(p))
                m.normals.append(SIMD3(Float(q.x << 12 | q.y), Float(q.z << 12 | 3000), Float(CrowdRig.octahedral(simd_normalize(normal)))))
                m.vertex(p * size, SIMD3(repeating: 0.5), uv: SIMD2(CrowdRig.stamp(phase: 0, yaw: 0, action: .watch, scale: 1, face: 0), -1))
            } else if let grass {
                m.normals.append(simd_normalize(normal))
                m.vertex(p + SIMD3(0, 0, p.y > 0.8 ? grass : 0), SIMD3(repeating: 0.5), uv: SIMD2(0, 1.001))
            } else {
                // (The leaf picture at one spot of it; the card's weight in the wind 0.)
                m.normals.append(simd_normalize(normal))
                m.vertex(p, SIMD3(repeating: 0.5), uv: SIMD2(0.25, 6.01))
            }
        }
        if facing { m.tri(0, 1, 2); m.tri(0, 2, 3) } else { m.tri(2, 1, 0); m.tri(3, 2, 0) }
        let scene = SCNScene()
        // Every leaf solid: only the light is measured.
        let white = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let leaf = try #require(device.makeTexture(descriptor: white))
        leaf.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 255, count: 4), bytesPerRow: 4)
        mats.animated.setValue(SCNMaterialProperty(contents: leaf), forKey: "wLeaf")
        scene.rootNode.addChildNode(try #require(m.makeGeometry()).node(mats.animated))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.1
        camera.simdPosition = SIMD3(0, 0.8, 2)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let side = 64
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .none).cgImage)
        let data = try #require(image.dataProvider?.data as Data?)
        let i = side / 2 * image.bytesPerRow + side / 2 * image.bitsPerPixel / 8
        return Double(data[i + 1])
    }

    /// A blade of grass stands nearly upright, its normals up: as bright leaning away from you as towards you, whichever
    /// way it's wound. A palm's frond, flat above you, is still dark underneath.
    @Test func grassIsLitAsTheGroundItGrowsFrom() throws {
        let up = SIMD3<Float>(0.05, 0.96, 0.1)
        var seen: [Double] = []
        for lean in [Float(-0.12), 0.12] { for facing in [true, false] { seen.append(try Self.brightness(up, facing: facing, grass: lean)) } }
        print("[leaves] grass: \(seen)")
        let (lo, hi) = (seen.min() ?? 0, seen.max() ?? 255)
        #expect(lo > 100)
        #expect(hi - lo <= 6)
    }

    @Test(arguments: [false, true]) func bothWindingsAreLitAlike(_ crowd: Bool) throws {
        let name = crowd ? "one of the crowd" : "a leaf card"
        // The top of a crown, seen from the side: its normals point up, at the sun.
        let up = SIMD3<Float>(0, 1, 0.2)
        let front = try Self.brightness(up, facing: true, crowd: crowd), back = try Self.brightness(up, facing: false, crowd: crowd)
        // And its underside.
        let under = try Self.brightness(-up, facing: true, crowd: crowd)
        print("[leaves] \(name): facing \(front), turned away \(back), its underside \(under)")
        #expect(front > 0 && under > 0, "drawn at all")
        #expect(abs(front - back) <= 2, "\(name): \(front) wound to face you, \(back) wound away")
        #expect(front > under * 1.3, "and still round: the top is lit, the underside isn't")
    }

    /// A small, far card ends where its leaves do: nothing is drawn along its edges, where the leaf picture is clear.
    /// (A pixel at the edge that read the picture a size too small would be all but solid, and dashes would float round
    /// far trees.)
    @Test func aFarCardHasNoLinesRoundIt() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        a.sunDir = SIMD3(0, 1, 0)
        a.clouds = 0
        let mats = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false)
        mats.animated.setValue(SCNMaterialProperty(contents: try #require(LeafPicture.texture(side: 1024))), forKey: "wLeaf")
        var m = MeshData()
        // The leaf picture's first quarter over a card a metre across, as the trees' files have it (`ModelLibrary.flags`).
        for (x, y) in [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)] as [(Float, Float)] {
            m.normals.append(SIMD3(0, 1, 0))
            m.vertex(SIMD3(x, y, 0), SIMD3(repeating: 0.8), uv: SIMD2((0.25 + x * 0.476) * 0.99, 6 + (0.25 - y * 0.476) * 0.98 / 16))
        }
        m.tri(0, 1, 2); m.tri(0, 2, 3)
        let scene = SCNScene()
        scene.background.contents = UIColor.black
        let node = try #require(m.makeGeometry()).node(mats.animated)
        scene.rootNode.addChildNode(node)
        let side = 64, camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.zNear = 0.1
        camera.simdPosition = SIMD3(0, 0, 2)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        var edge = 0, inside = 0
        for wide in stride(from: 14.0, through: 44, by: 2.3) {
            // The card this many pixels across.
            camera.camera?.orthographicScale = Double(side) / wide / 2
            for mode in [SCNAntialiasingMode.none, .multisampling4X] {
                let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: mode).cgImage)
                let data = try #require(image.dataProvider?.data as Data?)
                for y in 0..<side { for x in 0..<side {
                    let lit = data[y * image.bytesPerRow + x * image.bitsPerPixel / 8 + 1] > 12
                    let off = max(abs(Double(x) + 0.5 - Double(side) / 2), abs(Double(y) + 0.5 - Double(side) / 2))
                    guard lit else { continue }
                    if off > wide / 2 - 0.6 { edge += 1 } else { inside += 1 }
                } }
            }
        }
        print("[leaves] far cards: \(inside) pixels of leaf, \(edge) along their edges")
        #expect(inside > 3000)
        #expect(edge == 0, "\(edge) pixels drawn along the cards' edges")
    }
}
