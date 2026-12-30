import AppKit
import ModelIO
import SceneKit
import SceneKit.ModelIO
import simd

/// The rider and bike (Tools/models/rider.py → rider.usdz), which comes in parts: body, bike, wheel, crank, and a
/// thigh, shin and shoe for each leg. This stands them where the app's rider stands its own (RiderNode: the same
/// joints, lengths and pedalling), so what pedals here is what would pedal in a ride.
///
/// The file is in Blender's axes (z up, forward +y); the app's are y up, forward -z. Each part hangs under a
/// node that the rig moves in the app's axes, turned once to match.
final class RiderRig: @unchecked Sendable {
    let root = SCNNode()
    private(set) var triangles = 0
    private var parts: [String: SCNNode] = [:]
    private var frontWheel = SCNNode()
    private var materials: [SCNMaterial] = []
    private var paints: [String: (base: SIMD3<Float>, glow: SIMD3<Float>)] = [:]

    /// On Mars: the closed helmet over the head.
    var spaceHelmet = false { didSet { parts["space_helmet"]?.isHidden = !spaceHelmet } }

    // RiderNode's rider.
    private static let wheelRadius: Float = 0.34
    private static let rearAxle = SIMD3<Float>(0, 0.34, 0.5), frontAxle = SIMD3<Float>(0, 0.34, -0.52)
    private static let bottomBracket = SIMD3<Float>(0, 0.29, 0.06)
    private static let crankLength: Float = 0.17
    private static let legHip = SIMD3<Float>(0.088, 1.10, 0.245)
    private static let thighLength: Float = 0.45, shinLength: Float = 0.44
    private static let footX: Float = 0.12, ankleUp: Float = 0.10, ankleBack: Float = 0.135
    private static let toeDownMean: Float = 12 * .pi / 180, toeDownSwing: Float = 10 * .pi / 180
    private static let toeDownPhase = SIMD2<Float>(cos(245 * .pi / 180), sin(245 * .pi / 180))
    /// Stopped: the bike leans left onto the left foot, on its toes on the road; the right pedal waits forward and up.
    private static let footDownLean: Float = 14 * .pi / 180, footDownToe: Float = 45 * .pi / 180
    static let footDownCrank: Float = -.pi / 4

    /// (x, y, z) in the file is (x, z, -y) in the app.
    private static let toApp = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 0, -1, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 0, 1)))

    init?(url: URL) {
        let asset = MDLAsset(url: url)
        // Colours as the file holds them (linear), by material name: what SceneKit makes of a USD material varies.
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) {
            for case let sub as MDLSubmesh in mesh.submeshes ?? [] {
                guard let material = sub.material else { continue }
                paints[material.name] = (material.property(with: .baseColor)?.float3Value ?? .one,
                                         material.property(with: .emission)?.float3Value ?? .zero)
            }
        }
        let scene = SCNScene(mdlAsset: asset)
        var found: [(String, SCNNode)] = []
        scene.rootNode.enumerateHierarchy { node, _ in
            guard node.geometry != nil, let name = node.name ?? node.parent?.name else { return }
            found.append((name, node))
        }
        guard !found.isEmpty else { return nil }
        for (name, node) in found {
            node.removeFromParentNode()
            node.simdTransform = Self.toApp
            node.castsShadow = true
            for material in node.geometry?.materials ?? [] {
                Self.style(material, paints)
                materials.append(material)
            }
            triangles += node.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
            let holder = SCNNode()
            holder.name = name
            holder.addChildNode(node)
            root.addChildNode(holder)
            parts[name] = holder
        }
        // (Of the shapes of helmet and the frames the app chooses from, the road one and the aero one show.)
        for (name, part) in parts where name == "space_helmet" || (name.hasPrefix("helmet_") && name != "helmet_road") || (name.hasPrefix("frame_") && name != "frame_aero") {
            part.isHidden = true
            triangles -= part.childNodes.first?.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
        }
        if let wheel = parts["wheel"] {
            frontWheel = wheel.clone()
            root.addChildNode(frontWheel)
            triangles += wheel.childNodes.first?.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
        }
        update(crankAngle: -1.1, wheelAngle: 0)
    }

    private static func colour(_ c: SIMD3<Float>) -> NSColor {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        return NSColor(cgColor: CGColor(colorSpace: space, components: [CGFloat(c.x), CGFloat(c.y), CGFloat(c.z), 1])!) ?? .white
    }

    /// The kit's look: a pattern over the jersey (its sleeves too), and the robot rider (metal skin, a lit visor).
    func setLook(pattern: NSImage?, robot: Bool) {
        for material in materials {
            Self.style(material, paints)
            let name = material.name ?? ""
            if name == "jersey", let pattern {
                material.diffuse.contents = pattern
                material.diffuse.wrapS = .repeat
                material.diffuse.wrapT = .clamp
            }
            guard robot else { continue }
            if ["skin", "lip", "mouth", "hair"].contains(name) {
                material.diffuse.contents = NSColor(srgbRed: 0.725, green: 0.761, blue: 0.827, alpha: 1)
                material.specular.contents = NSColor(white: 0.8, alpha: 1)
                material.shininess = 80
            } else if name == "glasses" {
                material.diffuse.contents = NSColor.black
                material.emission.contents = NSColor(srgbRed: 1, green: 0.18, blue: 0.30, alpha: 1)
            }
        }
    }

    private static func style(_ material: SCNMaterial, _ paints: [String: (base: SIMD3<Float>, glow: SIMD3<Float>)]) {
        let name = material.name ?? ""
        let paint = paints[name]
        material.lightingModel = .blinn
        if let paint { material.diffuse.contents = colour(paint.base) }
        material.emission.contents = colour(paint?.glow ?? .zero)
        // Cloth and skin are matt; the bike, helmet, glasses and shoes shine.
        let shiny: Set<String> = ["frame", "accent", "carbon", "metal", "helmet", "glasses", "shoes", "vent", "space_shell", "space_visor", "space_ring"]
        material.specular.contents = NSColor(white: shiny.contains(name) ? 0.55 : 0.06, alpha: 1)
        material.shininess = shiny.contains(name) ? 60 : 8
        material.isDoubleSided = true
        material.metalness.contents = 0
    }

    /// The app's frame for a limb from joint `a` to joint `b`: +y along it, +z to the back of the limb.
    private static func bone(_ a: SIMD3<Float>, _ b: SIMD3<Float>, hinge: SIMD3<Float>) -> simd_float4x4 {
        let y = simd_normalize(b - a)
        let z = simd_normalize(simd_cross(y, hinge))
        let x = simd_cross(y, z)
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(a, 1)))
    }

    private static func turnedAboutX(_ angle: Float, at p: SIMD3<Float>) -> simd_float4x4 {
        var t = simd_float4x4(simd_quatf(angle: angle, axis: SIMD3(1, 0, 0)))
        t.columns.3 = SIMD4(p, 1)
        return t
    }

    /// Where everything is with the cranks and wheels at these angles (radians; pedalling forward both go down).
    /// `footDown` (0…1) leans the bike left and takes the left foot off its pedal to the road, as when stopped.
    /// Called from the render thread: plain maths and transforms.
    func update(crankAngle: Float, wheelAngle: Float, footDown e: Float = 0) {
        parts["wheel"]?.simdTransform = Self.turnedAboutX(wheelAngle, at: Self.rearAxle)
        frontWheel.simdTransform = Self.turnedAboutX(wheelAngle, at: Self.frontAxle)
        parts["crank"]?.simdTransform = Self.turnedAboutX(crankAngle, at: Self.bottomBracket)
        let lt = Self.thighLength, ls = Self.shinLength
        // The road's up, in the leaning rider's frame (it leans about its forward axis).
        let theta = Self.footDownLean * e
        root.simdEulerAngles = SIMD3(0, 0, theta)
        let roadUp = SIMD3<Float>(sin(theta), cos(theta), 0)
        for (side, tag) in [(Float(-1), "L"), (Float(1), "R")] {
            let hip = SIMD3<Float>(Self.legHip.x * side, Self.legHip.y, Self.legHip.z)
            // The left pedal is down when the crank angle is zero.
            let a = crankAngle + (side > 0 ? 0 : .pi)
            let ca = cos(a), sa = sin(a)
            var origin = Self.bottomBracket + SIMD3(Self.footX * side, Self.crankLength * ca, Self.crankLength * sa)
            // Ankling: the heel drops over the top and front; the toes point down most at the bottom and back.
            var toeDown = Self.toeDownMean + Self.toeDownSwing * (ca * Self.toeDownPhase.x - sa * Self.toeDownPhase.y)
            var footY = SIMD3<Float>(0, 1, 0)
            if side < 0 && e > 0 {
                // On the road under the hip, a little forward of it, the sole just above the tarmac.
                let hipRoadX = hip.x * cos(theta) - hip.y * sin(theta)
                let groundX = hipRoadX - 0.03
                let ground = SIMD3<Float>(groundX * cos(theta), -groundX * sin(theta), hip.z - 0.1) + roadUp * 0.015
                origin += (ground - origin) * e
                toeDown += (Self.footDownToe - toeDown) * e
                footY = simd_normalize(footY + (roadUp - footY) * e)
            }
            let back = SIMD3<Float>(0, 0, 1)
            let footUp = footY * cos(toeDown) - back * sin(toeDown)
            let footBack = footY * sin(toeDown) + back * cos(toeDown)
            let footAcross = simd_cross(footY, back)
            parts["shoe_" + tag]?.simdTransform = simd_float4x4(columns: (SIMD4(footAcross, 0), SIMD4(footUp, 0), SIMD4(footBack, 0), SIMD4(origin, 1)))
            let ankle = origin + footUp * Self.ankleUp + footBack * Self.ankleBack
            // Two bones from hip to ankle, the knee pushed forward in their plane so it tracks over the pedal.
            let toFoot = ankle - hip
            let reach = max(simd_length(toFoot), 0.001)
            let dir = toFoot / reach
            let dist = min(max(reach, abs(lt - ls) + 0.01), lt + ls - 0.002)
            let along = (lt * lt - ls * ls + dist * dist) / (2 * dist)
            let lift = sqrt(max(lt * lt - along * along, 0))
            let bend = simd_normalize(SIMD3<Float>(0, -dir.z, dir.y))
            let knee = hip + dir * along + bend * lift
            let hinge = simd_cross(dir, bend)
            parts["thigh_" + tag]?.simdTransform = Self.bone(hip, knee, hinge: hinge)
            parts["shin_" + tag]?.simdTransform = Self.bone(knee, hip + dir * dist, hinge: hinge)
        }
    }
}

/// Turns the rig's cranks and wheels as the view draws: 90 rpm at about 32 km/h. Stopped, it rolls to a halt,
/// back-pedals the right pedal round to two o'clock and puts the left foot down, as the app's rider does.
final class Pedaller: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    var rig: RiderRig?
    var pedalling = true
    var stopped = false
    private var last: TimeInterval?
    private var crank: Float = -1.1
    private var wheel: Float = 0
    private var footDown: Float = 0

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = Float(max(min(time - (last ?? time), 0.1), 0))
        last = time
        advance(dt)
    }

    /// Moves the rider on by `dt` seconds.
    func advance(_ dt: Float) {
        guard let rig else { return }
        footDown = stopped ? min(footDown + dt * 2.2, 1) : max(footDown - dt * 2.2, 0)
        if stopped {
            crank += remainder(RiderRig.footDownCrank - crank, 2 * .pi) * min(dt * 5, 1)
        } else if pedalling {
            crank -= dt * 90 / 60 * 2 * .pi
            wheel -= dt * 9 / 0.34
        }
        rig.update(crankAngle: crank, wheelAngle: wheel, footDown: footDown * footDown * (3 - 2 * footDown))
    }
}
