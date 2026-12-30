import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// The sky dome, the sea, and the weather: rain (snow in snowy country) and lightning.
/// Built on the main thread; `update` runs on the render thread.
final class SkyRig: @unchecked Sendable {
    let dome = SCNNode()
    private(set) var water: SCNNode?
    private let rainNode = SCNNode()
    private var rain: SCNParticleSystem?
    private var snow: SCNParticleSystem?
    private var dust: SCNParticleSystem?
    private let atmosphere: Atmosphere
    private var flash: Float = 0
    private var strikeAt: Double = 0
    private var strikeStart: Double = -100
    private var snowing = false
    /// Lightning comes with the dark (sunset on) in the rain; follows the day as it moves on.
    private var lightning: Bool
    private var darkRain: Bool

    /// Rain, snow and dust particles, against the full amount (the graphics level's `particles`).
    private let density: CGFloat

    /// How far the sheet of water reaches round you: to the end of the view where there's open sea, or just short of the
    /// last of the land where it's a river's or a lake's, so no water shows past the land.
    static func seaReach(_ w: WorldModel, _ g: GraphicsProfile) -> Float {
        let river = !w.hasSeaFloor && w.route.riverHalfWidth > 0
        let open = !river && (w.hasSeaFloor || !w.design.coasts.isEmpty || w.plan.biomes.contains(.coast))
        return open ? Float(g.zFar) : min(3600, g.terrainRanges[3] * 0.96)
    }

    @MainActor init(scene: SCNScene, materials: WorldMaterials, waterLevel: Float?, seaReach: Float = 3600, particles: Float = 1) {
        density = CGFloat(particles)
        atmosphere = materials.atmosphere
        lightning = atmosphere.lightning
        darkRain = atmosphere.night > 0.8
        let sphere = SCNSphere(radius: 300)
        sphere.segmentCount = 48
        sphere.materials = [materials.sky]
        dome.geometry = sphere
        dome.renderingOrder = -100
        dome.castsShadow = false
        dome.castsShadow = false
        scene.rootNode.addChildNode(dome)

        if let wl = waterLevel {
            // Round, so its edge is a horizon rather than a corner.
            let plane = SCNPlane(width: CGFloat(seaReach) * 2, height: CGFloat(seaReach) * 2)
            plane.cornerRadius = CGFloat(seaReach)
            plane.cornerSegmentCount = 24
            plane.materials = [materials.water]
            let node = SCNNode(geometry: plane)
            node.castsShadow = false
            node.eulerAngles.x = -.pi / 2
            node.simdPosition = SIMD3(0, wl, 0)
            node.renderingOrder = -10
            scene.rootNode.addChildNode(node)
            water = node
        }

        if atmosphere.dust > 0 {
            let d = SCNParticleSystem()
            d.particleImage = RetroTextures.snowFlake
            d.birthRate = 900 * density
            d.particleLifeSpan = 2.5
            d.emitterShape = SCNBox(width: 60, height: 24, length: 60, chamferRadius: 0)
            d.birthLocation = .volume
            d.emittingDirection = SCNVector3(1, -0.08, 0.3)
            d.particleVelocity = 22
            d.particleVelocityVariation = 8
            d.spreadingAngle = 8
            d.particleSize = 0.9
            d.particleSizeVariation = 0.6
            d.particleColor = UIColor(red: 0.85, green: 0.55, blue: 0.32, alpha: 0.16)
            d.blendMode = .alpha
            d.isLightingEnabled = false
            d.isAffectedByGravity = false
            dust = d
            rainNode.addParticleSystem(d)
            scene.rootNode.addChildNode(rainNode)
        }
        if atmosphere.rain > 0 {
            let r = SCNParticleSystem()
            r.particleImage = RetroTextures.rainStreak
            r.birthRate = Self.rainRate * density
            r.particleLifeSpan = 1.0
            r.emitterShape = SCNBox(width: 46, height: 1, length: CGFloat(Self.rainDeep), chamferRadius: 0)
            r.birthLocation = .volume
            r.emittingDirection = SCNVector3(0.08, -1, 0)
            r.particleVelocity = 24
            r.particleVelocityVariation = 4
            r.spreadingAngle = 3
            r.particleSize = 0.03
            r.stretchFactor = 0.055
            r.particleColor = UIColor(white: 0.85, alpha: darkRain ? 0.35 : 0.5)
            r.blendMode = .additive
            r.isLightingEnabled = false
            r.isAffectedByGravity = false
            rain = r
            let s = SCNParticleSystem()
            s.particleImage = RetroTextures.snowFlake
            s.birthRate = 0
            s.particleLifeSpan = 7
            s.emitterShape = SCNBox(width: 70, height: 1, length: 70, chamferRadius: 0)
            s.birthLocation = .volume
            s.emittingDirection = SCNVector3(0.2, -1, 0.05)
            s.particleVelocity = 2.6
            s.particleVelocityVariation = 1
            s.spreadingAngle = 25
            s.particleSize = 0.07
            s.particleSizeVariation = 0.03
            s.particleColor = UIColor(white: 1, alpha: 0.9)
            s.blendMode = .alpha
            s.isLightingEnabled = false
            snow = s
            rainNode.addParticleSystem(r)
            rainNode.addParticleSystem(s)
            scene.rootNode.addChildNode(rainNode)
        }
        strikeAt = ProcessInfo.processInfo.systemUptime + Double.random(in: 6...14)
    }

    /// Under a roof (a theme zone's indoor stretch): no rain, snow, dust or lightning. Render thread.
    private var sheltered = false
    func shelter(_ on: Bool) {
        guard on != sheltered else { return }
        sheltered = on
        rainNode.isHidden = on
    }

    /// The day has moved on: lightning only once it's dark enough, rain dimmer at night. Render thread.
    func setAtmosphere(_ a: Atmosphere) {
        lightning = a.lightning
        if (a.night > 0.8) != darkRain {
            darkRain = a.night > 0.8
            rain?.particleColor = UIColor(white: 0.85, alpha: darkRain ? 0.35 : 0.5)
        }
    }

    /// Where the camera was, when, and how fast it's been going (metres a second, eased).
    private var rainSeen: (camera: SIMD3<Float>, now: Double, speed: Float) = (.zero, .infinity, 0)
    /// The rain falls from a box this deep ahead of the camera, this many drops a second.
    static let rainDeep: Float = 33
    private static let rainRate: CGFloat = 1870
    /// How near the camera a drop may come down: nearer, it's a long pale bar over your rider.
    static let rainClear: Float = 5

    /// Where the rain's box hangs and which way it's turned: all of it ahead of the camera, by as much again as the camera
    /// covers while a drop falls to its height.
    static func rainAt(camera: SIMD3<Float>, forward: SIMD3<Float>, speed: Float) -> (position: SIMD3<Float>, yaw: Float) {
        let level = SIMD2(forward.x, forward.z), l = simd_length(level)
        let f = l > 1e-3 ? level / l : SIMD2(0, -1)
        let out = rainClear + speed * 0.8 + rainDeep / 2
        return (camera + SIMD3(f.x * out, 16, f.y * out), atan2(-f.x, -f.y))
    }

    /// Moves the sky, sea and weather with the camera. Returns the lightning flash level (0…1).
    func update(camera: SIMD3<Float>, forward: SIMD3<Float>, snowy: Bool, now: Double) -> Float {
        dome.simdPosition = camera
        if let water {
            let snap: Float = 50
            water.simdPosition.x = (camera.x / snap).rounded() * snap
            water.simdPosition.z = (camera.z / snap).rounded() * snap
        }
        if dust != nil { rainNode.simdPosition = camera + forward * 20 + SIMD3(0, 6, 0) }
        if rain != nil {
            let speed = now > rainSeen.now ? min(simd_distance(camera, rainSeen.camera) / Float(now - rainSeen.now), 25) : 0
            rainSeen = (camera, now, rainSeen.speed + (speed - rainSeen.speed) * 0.05)
            if snowing {
                rainNode.simdPosition = camera + forward * 14 + SIMD3(0, 16, 0)
            } else {
                let at = Self.rainAt(camera: camera, forward: forward, speed: rainSeen.speed)
                rainNode.simdPosition = at.position
                rainNode.simdOrientation = simd_quatf(angle: at.yaw, axis: SIMD3(0, 1, 0))
            }
            if snowy != snowing {
                snowing = snowy
                rain?.birthRate = snowy ? 0 : Self.rainRate * density
                snow?.birthRate = snowy ? 1100 * density : 0
            }
        }
        guard lightning, !sheltered else { return 0 }
        if now >= strikeAt {
            strikeStart = now
            strikeAt = now + Double.random(in: 7...22)
        }
        let t = now - strikeStart
        if t < 0.6 {
            let a = max(0, 1 - t / 0.12)
            let b = t > 0.18 && t < 0.42 ? (1 - abs(t - 0.26) / 0.16) * 0.8 : 0
            flash = Float(max(a, b))
        } else {
            flash = 0
        }
        return flash
    }
}
