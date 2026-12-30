import SceneKit
import Synchronization
import UIKit
import simd
import BikarCore
import BikarModelKit

/// The gantry across the road where a workout's next stage begins (`WorkoutGantry` says when, where and what colour;
/// the ride hands it over as `SceneGantry`). One gantry, moved to wherever the next change is and lit in its colour.
///
/// Its look is Base's: a model for each kind of stage (`base:workout-gantry-tough`, `-easy` and `-cool-down`, made by
/// Tools/models/workout_gantry.py), each the whole gantry in its kind's colour. Two slim graphite posts just beyond the
/// kerbs and a beam over the road, its faces lit whole with a row of dark signs on them that say the same as the colour
/// for anyone who can't tell red from green, strips up the posts and a lamp on each; a soft glow round the beam and a
/// faint veil of light under it; a dashed line of light across the road where the stage changes, and a pool of the
/// colour round it at night. The rig draws each of the model's parts its own way: the `beam` and the `post`s lit (one
/// set for every kind, each post stretched down to the ground under it), the `lights` glowing, the `glow` added onto
/// what's behind (fogged, stronger at night), the `line` as a mark on the road and the `pool` as the world's pools of
/// light are. Everything that shines is unlit, so it reads by day and at night, and on a pixel-art map (it has no
/// textures).
///
/// It stands upright on the road's centre at its place, square across it, each post down to the ground under it (or a
/// little below the road, on a bridge), and the line on the road laid along its slope. In a tunnel it's drawn smaller, to
/// fit the tube. It fades in as it goes up and out as it comes down, and fades away while the camera is right at a post
/// (the side camera rides 7.5 m out), so it's never in the camera's way. Built on the main thread; `update` runs on the
/// render thread.
final class WorkoutGantryRig: @unchecked Sendable {
    let root = SCNNode()
    /// The parts sized to fit (all but the line on the road), each kind's lights, and the posts (sized to the ground),
    /// each with the side of the road it stands on.
    private let frame = SCNNode()
    private let road = SCNNode()
    private var lights: [WorkoutGantry.Kind: (frame: SCNNode, road: SCNNode)] = [:]
    private var posts: [(node: SCNNode, side: Float)] = []
    /// How far out the posts stand, and how high their tops are (metres, the model's).
    private var postX: Float = 0
    private var top: Float = 0
    private let world: WorldModel
    /// While the ride warms up (`warm`), everything stays as it's been put, so its shaders are made.
    private let warming = Mutex<Bool>(false)

    /// The gantry being drawn (it may be fading out while the next waits), and how far it has faded in (0 to 1).
    private var showing: SceneGantry?
    private var level: Float = 0
    /// Where it was last placed, and what that worked out (so the ground and the tunnels are asked only when it moves).
    private var placedAt: SIMD3<Float>?
    private var placedFit: Float = 1

    /// Drawn this much smaller in a tunnel: posts 4.7 m out and the lamps' tops 4.4 m up fit a warp tunnel's tube.
    static let tunnelFit: Float = 0.75

    /// Each kind's model.
    static func model(_ k: WorkoutGantry.Kind) -> String {
        switch k {
        case .tough: "base:workout-gantry-tough"
        case .easy: "base:workout-gantry-easy"
        case .coolDown: "base:workout-gantry-cool-down"
        }
    }

    @MainActor init(world: WorldModel, mats: WorldMaterials) {
        self.world = world
        root.name = "#workoutGantry"
        root.addChildNode(frame)
        root.addChildNode(road)
        // The soft glow and the veil: added onto what's behind, fogged, stronger at night, faint right at the camera.
        let soft = mats.screen(RetroTextures.white)
        soft.blendMode = .add
        soft.writesToDepthBuffer = false
        soft.shaderModifiers = [.fragment: Self.softShader]
        for k in WorkoutGantry.Kind.allCases {
            guard let model = ModelLibrary.model(Self.model(k)) else { continue }
            // The graphite beam and posts are the same in every kind's model: one set, from the first. A post's own
            // frame is at its foot, so it can be stretched down to the ground.
            if frame.childNodes.isEmpty {
                for part in model.parts where part.name == "beam" || part.name == "post" {
                    let n = Self.faces(part).node(mats.props) ?? SCNNode()
                    n.simdPosition = part.pivot
                    frame.addChildNode(n)
                    guard part.name == "post" else { continue }
                    posts.append((n, part.pivot.x < 0 ? -1 : 1))
                    postX = abs(part.pivot.x)
                    top = part.pieces.flatMap(\.mesh.positions).map(\.y).max() ?? 0
                }
            }
            let lit = SCNNode(), onRoad = SCNNode()
            if let n = model.part("lights").flatMap({ Self.faces($0).node(mats.glow) }) { lit.addChildNode(n) }
            if let glow = model.part("glow").flatMap({ Self.faces($0).geometry(soft) }) {
                let g = SCNNode(geometry: glow)
                g.renderingOrder = 30
                lit.addChildNode(g)
            }
            if let line = model.part("line").flatMap({ Self.faces($0).node(mats.paintGlow) }) {
                line.renderingOrder = -2
                onRoad.addChildNode(line)
            }
            if let pool = model.part("pool").flatMap({ Self.faces($0).node(mats.pools) }) {
                pool.renderingOrder = 5
                onRoad.addChildNode(pool)
            }
            frame.addChildNode(lit)
            road.addChildNode(onRoad)
            lights[k] = (lit, onRoad)
        }
        root.enumerateHierarchy { n, _ in n.castsShadow = false }
        root.isHidden = true
    }

    /// A part's faces as one mesh in its own frame, each in the colour it's drawn in: its file's colour times its
    /// material's, and a glowing face's times its strength.
    static func faces(_ part: ModelLibrary.Part) -> MeshData {
        var m = MeshData()
        for piece in part.pieces { m.append(piece.mesh, matrix_identity_float4x4, tint: SIMD3(repeating: piece.glow > 0 ? piece.glow : 1)) }
        return m
    }

    /// Before the ride is shown, every kind's lights on show, so their shaders are ready before the first gantry rather
    /// than at it; then (`on` false) back to riding. Main thread.
    @MainActor func warm(_ on: Bool) {
        warming.withLock { warm in
            warm = on
            root.isHidden = !on
            for (_, l) in lights {
                l.frame.isHidden = !on
                l.road.isHidden = !on
            }
            if !on { showing = nil; level = 0 }
        }
    }

    // MARK: Each frame

    /// Puts the gantry where the ride says (render thread): `g` the one to show now (nil for none), `place` where a
    /// gantry stands (the road's centre there, the way along it and to its right), `camera` where the camera is.
    func update(_ g: SceneGantry?, place: (SceneGantry) -> (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>),
                camera: SIMD3<Float>, dt: Double) {
        warming.withLock { warm in
            guard !warm else { return }
            let step = Float(min(max(dt, 0), 0.1))
            if let s = showing, g?.mark == s.mark, g?.kind == s.kind {
                // The same gantry: up, and where it now stands.
                showing = g
                level = min(level + step / 0.8, 1)
            } else if showing != nil, level > 0 {
                // Another, or none: this one fades out where it stood first.
                level = max(level - step / 0.45, 0)
            } else {
                showing = g
                level = 0
                placedAt = nil
                if let g { for (k, l) in lights { l.frame.isHidden = k != g.kind; l.road.isHidden = k != g.kind } }
            }
            guard let s = showing else {
                root.isHidden = true
                return
            }
            let f = place(s)
            var along = SIMD3(f.forward.x, 0, f.forward.z)
            along = simd_length(along) > 1e-4 ? simd_normalize(along) : SIMD3(0, 0, -1)
            let right = SIMD3(-along.z, 0, along.x)
            // Upright and square across the road; its own +z back towards the rider coming.
            root.simdTransform = simd_float4x4(columns: (SIMD4(right, 0), SIMD4(0, 1, 0, 0), SIMD4(-along, 0), SIMD4(f.pos, 1)))
            if placedAt.map({ simd_distance($0, f.pos) > 0.5 }) ?? true { fit(f.pos, right: right) }
            // The line and the pool on the road lie along its slope (uphill is the gantry's own -z).
            let rise = f.forward.y / max(simd_length(SIMD2(f.forward.x, f.forward.z)), 1e-3)
            road.simdOrientation = simd_quatf(angle: atan(rise), axis: SIMD3(1, 0, 0))
            // Faded away while the camera is right at a post.
            let local = root.simdConvertPosition(camera, from: nil)
            let byPost = simd_length(SIMD2(abs(local.x) - postX * placedFit, local.z))
            let clear = local.y < top * placedFit + 1.5 ? smooth(byPost, from: 1.4, to: 3.2) : 1
            let shown = smooth(level, from: 0, to: 1) * clear
            root.isHidden = shown <= 0.001
            root.opacity = CGFloat(shown)
        }
    }

    private func smooth(_ x: Float, from a: Float, to b: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Sizes it to where it stands: smaller in a tunnel, and each post down to the ground under it (no further than a
    /// little below the road, on a bridge or an embankment).
    private func fit(_ p: SIMD3<Float>, right: SIMD3<Float>) {
        placedAt = p
        let k: Float = world.tunnelFrame(SIMD2(p.x, p.z)) != nil ? Self.tunnelFit : 1
        placedFit = k
        frame.simdScale = SIMD3(repeating: k)
        for (post, side) in posts where top > 0 {
            let at = p + right * (side * postX * k)
            let ground = k < 1 ? p.y : world.ground(at.x, at.z).h
            // In the gantry's own (scaled) frame: from the ground (between 2.5 m below the road and 4 m above it) to the
            // top, the model's post (from its foot to the top) stretched to fit.
            let foot = (min(max(ground - p.y, -2.5), 4) - 0.25) / k
            post.simdPosition = SIMD3(side * postX, foot, 0)
            post.simdScale = SIMD3(1, (top - foot) / top, 1)
        }
    }

    /// The glow and the veil: their colours added onto what's behind, faded by the fog, brighter at night, and faint
    /// within a few metres of the camera (so riding under the beam is never a wall of light).
    static let softShader = """
    #pragma arguments
    float4 wFog;
    float4 wGlowK;
    #pragma declaration
    \(WorldShaders.fogDecl)
    #pragma body
    \(WorldShaders.surfaceSetup)
    float fa = bkFog(C, V, dist, wFog);
    float k = (0.6 + 0.9 * wGlowK.y) * (1.0 - fa) * smoothstep(1.5, 7.0, dist);
    _output.color = float4(_surface.diffuse.rgb * k, 1.0);
    """
}
