import SceneKit
import SwiftUI
import UIKit
import simd
import BikarCore
import BikarEngine
import BikarApp

/// The course as a glowing 3D slab on a reflective neon grid, slowly turning. Drag to spin it.
struct CourseDiorama: UIViewRepresentable {
    let course: Course

    final class Coordinator { var courseID: UUID? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero)
        v.backgroundColor = UIColor(hex: 0x0A0618)
        // A map stays as it is in Arabic, Urdu and Persian.
        v.semanticContentAttribute = .forceLeftToRight
        v.antialiasingMode = .multisampling4X
        v.allowsCameraControl = true
        v.defaultCameraController.interactionMode = .orbitTurntable
        v.defaultCameraController.minimumVerticalAngle = 5
        v.defaultCameraController.maximumVerticalAngle = 60
        v.isPlaying = true
        let scene = DioramaScene.make(course)
        v.scene = scene
        v.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        context.coordinator.courseID = course.id
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        guard context.coordinator.courseID != course.id else { return }
        context.coordinator.courseID = course.id
        let scene = DioramaScene.make(course)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        v.scene = scene
        v.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        SCNTransaction.commit()
    }
}

@MainActor
enum DioramaScene {
    static func make(_ course: Course) -> SCNScene {
        let scene = SCNScene()
        let length: Float = 24
        let depth: Float = 2.6
        let minE = course.minElevation
        let range = max(course.maxElevation - minE, 60)
        func x(_ d: Double) -> Float { Float(d / course.totalLength) * length - length / 2 }
        func y(_ e: Double) -> Float { 0.5 + Float((e - minE) / range) * 4.2 }

        var mb = MeshBuilder()
        let columns = 260
        var prevTop: (UInt32, UInt32, UInt32, UInt32)?
        for i in 0...columns {
            let d = Double(i) / Double(columns) * course.totalLength
            let px = x(d), py = y(course.elevation(at: d))
            let zone = Zone(pct: course.segment(at: min(d, course.totalLength - 0.1)).targetPct).uiColor
            let top = WorldBuilder.linear(zone, 0.9)
            let wallTop = WorldBuilder.linear(zone, 0.35)
            let wallBottom = SIMD4<Float>(0.01, 0.003, 0.02, 1)
            let t0 = mb.vertex(SIMD3(px, py, depth / 2), color: top)
            let t1 = mb.vertex(SIMD3(px, py, -depth / 2), color: top)
            let f0 = mb.vertex(SIMD3(px, py, depth / 2), color: wallTop)
            let f1 = mb.vertex(SIMD3(px, 0, depth / 2), color: wallBottom)
            if let (pt0, pt1, pf0, pf1) = prevTop {
                mb.quad(pt0, pt1, t0, t1)
                mb.quad(pf0, pf1, f0, f1)
            }
            prevTop = (t0, t1, f0, f1)
        }
        // Back wall, mirrored.
        var prevBack: (UInt32, UInt32)?
        for i in 0...columns {
            let d = Double(i) / Double(columns) * course.totalLength
            let b0 = mb.vertex(SIMD3(x(d), y(course.elevation(at: d)), -depth / 2), color: SIMD4(0.05, 0.01, 0.09, 1))
            let b1 = mb.vertex(SIMD3(x(d), 0, -depth / 2), color: SIMD4(0.01, 0.003, 0.02, 1))
            if let (p0, p1) = prevBack { mb.quad(p0, p1, b0, b1) }
            prevBack = (b0, b1)
        }
        let slab = SCNNode()
        if let g = mb.geometry(Materials.unlit(UIColor.white), colored: true) { slab.addChildNode(SCNNode(geometry: g)) }

        // Neon edge along the top, and markers every kilometre.
        var edge = MeshBuilder()
        for i in 0..<columns {
            let d0 = Double(i) / Double(columns) * course.totalLength
            let d1 = Double(i + 1) / Double(columns) * course.totalLength
            let p0 = SIMD3<Float>(x(d0), y(course.elevation(at: d0)) + 0.02, depth / 2 + 0.01)
            let p1 = SIMD3<Float>(x(d1), y(course.elevation(at: d1)) + 0.02, depth / 2 + 0.01)
            let w = SIMD4<Float>(1, 1, 1, 1)
            let a = edge.vertex(p0, color: w), b = edge.vertex(p0 + SIMD3(0, 0.07, 0), color: w)
            let c = edge.vertex(p1, color: w), dd = edge.vertex(p1 + SIMD3(0, 0.07, 0), color: w)
            edge.quad(a, b, c, dd)
        }
        var km = 1000.0
        while km < course.totalLength {
            let px = x(km), top = y(course.elevation(at: km))
            let col = WorldBuilder.linear(UIColor(hex: 0x8B5CFF))
            let a = edge.vertex(SIMD3(px - 0.015, 0, depth / 2 + 0.012), color: col)
            let b = edge.vertex(SIMD3(px + 0.015, 0, depth / 2 + 0.012), color: col)
            let c = edge.vertex(SIMD3(px - 0.015, top, depth / 2 + 0.012), color: col)
            let d = edge.vertex(SIMD3(px + 0.015, top, depth / 2 + 0.012), color: col)
            edge.quad(a, b, c, d)
            km += 1000
        }
        if let g = edge.geometry(Materials.unlit(UIColor.white), colored: true) { slab.addChildNode(SCNNode(geometry: g)) }

        for (d, color) in [(course.raceStart, UIColor(hex: 0xFFE45E)), (course.raceFinish, UIColor(hex: 0xFF2E88))] where d > 0 {
            let pole = SCNNode(geometry: SCNBox(width: 0.06, height: 1.4, length: 0.06, chamferRadius: 0))
            pole.geometry?.materials = [Materials.glow(color)]
            pole.simdPosition = SIMD3(x(d), y(course.elevation(at: d)) + 0.7, 0)
            let flag = SCNNode(geometry: SCNBox(width: 0.5, height: 0.3, length: 0.03, chamferRadius: 0))
            flag.geometry?.materials = [Materials.glow(color)]
            flag.simdPosition = SIMD3(0.25, 0.55, 0)
            pole.addChildNode(flag)
            slab.addChildNode(pole)
        }

        let turntable = SCNNode()
        turntable.addChildNode(slab)
        if !UIAccessibility.isReduceMotionEnabled { turntable.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 60))) }
        scene.rootNode.addChildNode(turntable)

        let floor = SCNFloor()
        floor.reflectivity = 0.35
        floor.reflectionFalloffEnd = 6
        let floorMat = Materials.unlit(RetroTextures.floorGrid, repeatTexture: true)
        floorMat.diffuse.contentsTransform = SCNMatrix4MakeScale(40, 40, 1)
        floor.materials = [floorMat]
        scene.rootNode.addChildNode(SCNNode(geometry: floor))

        let cam = SCNCamera()
        cam.fieldOfView = 40
        cam.wantsHDR = true
        cam.bloomIntensity = 0.7
        cam.bloomThreshold = 0.8
        cam.bloomBlurRadius = 8
        cam.vignettingIntensity = 0.6
        cam.vignettingPower = 0.8
        cam.colorFringeStrength = 0.5
        cam.colorFringeIntensity = 0.4
        let camNode = SCNNode()
        camNode.name = "camera"
        camNode.camera = cam
        camNode.simdPosition = SIMD3(0, 9, 24)
        camNode.simdLook(at: SIMD3(0, 1.8, 0))
        scene.rootNode.addChildNode(camNode)
        scene.background.contents = UIColor(hex: 0x0A0618)
        scene.fogColor = UIColor(hex: 0x0A0618)
        scene.fogStartDistance = 25
        scene.fogEndDistance = 60
        return scene
    }
}
