import SceneKit
import Synchronization
import UIKit
import simd
import BikarCore
import BikarModelKit

/// The warp gates (`WarpGates`) on the road, and every rider dressed for the world they're riding in.
///
/// A gate is two draws: its frame (a ring of light round the road, cut off at the road, in the shared glow material)
/// and a shimmering sheet across it (additive, animated in its shader: a drifting grid of light in the Neon Quarter's
/// cyan and magenta, rolling heat-haze bands in Mars's amber and red, faint in the middle so the road ahead shows
/// through, brighter towards the frame, with lights chasing round its rim). A rider going through leaves a ripple
/// spreading out across the sheet from where they crossed.
///
/// Riders: out of a gate, each is dressed whole for the world of the road they're on (`WarpGates.realm`). Within
/// `splitReach` of a gate's plane, both looks are drawn, each cut at the plane (`RiderNode.setDressing`): the old look
/// behind it, the new one past it, with a line of light where they meet. Built on the main thread; `dressRiders` and
/// `tick` run on the render thread.
final class WarpGateRig: @unchecked Sendable {
    let root = SCNNode()
    let gates: WarpGates
    private let mats: WorldMaterials

    /// How close to a gate's plane (metres along the road) a rider is drawn in both looks. A bike reaches a metre
    /// either side of its middle (your own, drawn bigger, a little more), so past this the cut changes nothing.
    static let splitReach: Double = 1.6

    /// One gate's sheet: its material, centre and size (to put a ripple where a rider crossed), its ripples.
    private struct Sheet {
        let gate: WarpGate
        let material: SCNMaterial
        let centre: SIMD3<Float>
        let radius: Float
        let tint: SIMD3<Float>
        var ripples: [(at: SIMD2<Float>, start: Double, strength: Float)] = []
        var live = false
    }
    private var sheets: [Sheet] = []
    /// Per rider (0 you, then the others): how far past a gate they were last frame (nan: not at one), and which gate.
    private var lastOffset: [Double] = []
    private var lastGate: [Double] = []
    /// While the ride warms up (`warm`), the riders stay as they've been put; otherwise each frame dresses them.
    private let warming = Mutex<Bool>(false)
    private var lastSky: Double = -10
    private static let rippleKeys = (0..<4).map { "gRipple\($0)" }
    private static let rippleLife = 1.4

    /// The world you're dressed for (render thread): the Neon Quarter's light-trail follows it.
    private(set) var youRealm: Realm = .home

    /// The flash as you go through a map's own gate (render thread): sharp, then fading over about a second.
    private var flashAt: Double = -100
    private var flashLevel: Float = 0
    func flash(now: Double) -> Float {
        let t = Float(now - flashAt)
        guard t >= 0, t < 1.2 else { return 0 }
        return flashLevel * min(t / 0.05, 1) * exp(-t * 3.2)
    }

    /// `-bikar-no-gates`: no gates and everyone in their own kit, to compare what the gates cost.
    nonisolated static let enabled = !ProcessInfo.processInfo.arguments.contains("-bikar-no-gates")

    /// Nil when no one rides into another world and everyone starts at home (or `-bikar-no-gates`).
    @MainActor init?(_ world: WorldModel, mats: WorldMaterials) {
        let gates = WarpGates.of(world)
        guard Self.enabled, !gates.isEmpty || gates.realm(line: -1, s: 0) != .home else { return nil }
        self.gates = gates
        self.mats = mats
        root.name = "#warpGates"
        for g in gates.gates {
            let arch = Self.arch(g)
            let (primary, secondary) = g.own.map { ($0.colour, $0.accent) } ?? Self.colours(g.realm)
            if let frame = Self.frame(g, arch, primary: primary, secondary: secondary).node(mats.glow) {
                frame.castsShadow = false
                root.addChildNode(frame)
            }
            let m = Self.sheetMaterial(primary: primary, secondary: secondary, mars: g.own.map { !$0.grid } ?? (g.realm == .mars))
            if let sheet = Self.sheet(g, arch).geometry(m) {
                let n = SCNNode(geometry: sheet)
                n.castsShadow = false
                n.renderingOrder = 30
                root.addChildNode(n)
                sheets.append(Sheet(gate: g, material: m, centre: g.pos + SIMD3(0, arch.centreUp, 0), radius: arch.radius,
                                    tint: primary))
            }
        }
        tick(now: 0)
    }

    // MARK: Riders

    /// Dresses every rider for where they are (render thread). `rider(i)` says who rider `i` is (0 you) and where
    /// along which road, or nil for one not being drawn; their node is already where it's drawn this frame.
    func dressRiders(now: Double, count: Int, _ rider: (Int) -> (node: RiderNode, line: Int, s: Double)?) {
        warming.withLock { warm in
            guard !warm else { return }
            if lastOffset.count < count {
                lastOffset += [Double](repeating: .nan, count: count - lastOffset.count)
                lastGate += [Double](repeating: .nan, count: count - lastGate.count)
            }
            for i in 0..<count {
                guard let r = rider(i) else {
                    lastOffset[i] = .nan
                    continue
                }
                let whole: Realm
                if let hit = gates.near(line: r.line, s: r.s, within: Self.splitReach) {
                    let g = hit.gate
                    whole = hit.offset < 0 ? g.before : g.after
                    if r.node.isAuthored {
                        r.node.setDressing(.split(before: g.before, after: g.after, plane: g.plane, glow: g.own.map { $0.colour * 3 } ?? Self.edge(g.realm)))
                    } else {
                        r.node.setDressing(.whole(whole))
                    }
                    // Through the plane since the last frame: a ripple across the sheet from where they went through.
                    let o = lastOffset[i]
                    if !o.isNaN, lastGate[i] == g.s, (o < 0) != (hit.offset < 0) {
                        ripple(g, at: r.node.root.simdPosition, strength: i == 0 ? 1 : 0.55, now: now)
                        // A map's own gate flashes as the watched rider goes through.
                        if i == 0, let own = g.own, own.flash > 0 { flashAt = now; flashLevel = own.flash }
                    }
                    lastOffset[i] = hit.offset
                    lastGate[i] = g.s
                } else {
                    whole = gates.realm(line: r.line, s: r.s)
                    r.node.setDressing(.whole(whole))
                    lastOffset[i] = .nan
                }
                if i == 0 {
                    youRealm = whole
                    if LaunchFlags.perf, now - lastLog > 1 { log(r.line, r.s, now: now) }
                }
            }
        }
    }

    /// `-bikar-perf`: where you are against the nearest gate on your road, once a second (to stop a rider in one).
    private var lastLog: Double = 0
    private func log(_ line: Int, _ s: Double, now: Double) {
        lastLog = now
        let near = gates.gates.filter { $0.line == line }.min { abs($0.s - s) < abs($1.s - s) }
        print(String(format: "[gates] you: road %d at %.2f m, dressed %@%@", line, s, "\(youRealm)",
                     near.map { String(format: ", %.2f m from the gate at %.1f (%@ → %@)", s - $0.s, $0.s, "\($0.before)", "\($0.after)") } ?? ""))
    }

    /// Before the ride is shown, every rider in both looks of a gate, so their shaders and buffers are ready before
    /// the first gate rather than at it; then (`on` false) back to riding, dressed for where they are next frame.
    /// Main thread.
    @MainActor func warm(_ on: Bool, riders: [RiderNode]) {
        warming.withLock { warm in
            warm = on
            guard on else { return }
            let pairs = gates.gates.isEmpty ? [(gates.realm(line: -1, s: 0), gates.realm(line: -1, s: 0))]
                : gates.gates.map { ($0.before, $0.after) }
            for (k, r) in riders.enumerated() where r.isAuthored {
                let (b, a) = pairs[k % pairs.count]
                let p = r.root.simdPosition
                // A plane through the rider's middle: half of each look shows.
                r.setDressing(.split(before: b, after: a, plane: SIMD4(0, 0, -1, p.z), glow: Self.edge(a == .home ? b : a)))
            }
        }
    }

    // MARK: Sheets

    private func ripple(_ g: WarpGate, at p: SIMD3<Float>, strength: Float, now: Double) {
        guard let k = sheets.firstIndex(where: { $0.gate == g }) else { return }
        let q = p + SIMD3(0, 1.0, 0) - sheets[k].centre
        let at = SIMD2(simd_dot(q, g.right), q.y) / sheets[k].radius
        sheets[k].ripples.append((at, now, strength))
        if sheets[k].ripples.count > Self.rippleKeys.count { sheets[k].ripples.removeFirst() }
        sheets[k].live = true
    }

    /// Per frame (render thread): the ripples spreading, and now and then the sheets' brightness for the time of day.
    func tick(now: Double) {
        if now - lastSky > 2 || now < lastSky {
            lastSky = now
            let night = mats.current.night
            for sh in sheets { sh.material.set("gLevel", SIMD4(0.75 + 0.35 * night, 0, 0, 0)) }
        }
        for k in sheets.indices where sheets[k].live {
            sheets[k].ripples.removeAll { now - $0.start > Self.rippleLife }
            for (j, key) in Self.rippleKeys.enumerated() {
                if j < sheets[k].ripples.count {
                    let r = sheets[k].ripples[j]
                    sheets[k].material.set(key, SIMD4(r.at.x, r.at.y, Float(now - r.start), r.strength))
                } else {
                    sheets[k].material.set(key, SIMD4(0, 0, -1, 0))
                }
            }
            if sheets[k].ripples.isEmpty { sheets[k].live = false }
        }
    }

    // MARK: Building

    /// A gate's arch: a circle of `radius` round a point `centreUp` above the road, cut off at the road. In a warp
    /// tunnel it's a ring set into the tube (radius 5.6 round 3.2 m up), meeting the floor just outside the outermost
    /// riders' lines; out on the road its feet stand on footings just beyond the kerbs.
    struct Arch {
        var radius: Float
        var centreUp: Float
        /// The angle (from the right, round over the top) where it meets the road on the right; the left is π minus it.
        var foot: Float { -asin(min(centreUp / radius, 1)) }
    }

    static func arch(_ g: WarpGate) -> Arch {
        if let own = g.own { return Arch(radius: own.radius, centreUp: own.radius * 0.267) }
        return g.inTunnel ? Arch(radius: 5.42, centreUp: 3.2) : Arch(radius: 6.0, centreUp: 1.6)
    }

    /// The world's colours (linear): the light of the frame and sheet, and the second colour through them.
    static func colours(_ r: Realm) -> (SIMD3<Float>, SIMD3<Float>) {
        r == .mars ? (Atmosphere.lin(0xFF9A30), Atmosphere.lin(0xFF3A1C)) : (Atmosphere.lin(0x22E4FF), Atmosphere.lin(0xFF2E88))
    }

    /// The line of light along a rider's cut, as they ride through.
    static func edge(_ r: Realm) -> SIMD3<Float> { colours(r).0 * 3 }

    /// A point in the gate's frame: `x` to the right, `y` up, `z` along the road.
    private static func at(_ g: WarpGate, _ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        g.pos + g.right * x + SIMD3(0, y, 0) + g.normal * z
    }

    /// The frame: a thick ring of light, a thin one inside it in the second colour, lamps round it and (out on the road)
    /// a footing either side. About 900 triangles.
    static func frame(_ g: WarpGate, _ arch: Arch, primary: SIMD3<Float>, secondary: SIMD3<Float>) -> MeshData {
        var m = MeshData()
        func ring(radius: Float, pipe: Float, sides: Int, segs: Int, z: Float, _ c: SIMD3<Float>) {
            let a0 = -asin(min(arch.centreUp / radius, 1)), a1 = Float.pi - a0
            var prev: [UInt32]?
            for k in 0...segs {
                let a = a0 + (a1 - a0) * Float(k) / Float(segs)
                let radial = SIMD2(cos(a), sin(a))
                let centre = radial * radius + SIMD2(0, arch.centreUp)
                var cur: [UInt32] = []
                for j in 0..<sides {
                    let b = Float(j) / Float(sides) * 2 * .pi
                    let o = radial * (cos(b) * pipe)
                    cur.append(m.vertex(at(g, centre.x + o.x, centre.y + o.y, z + sin(b) * pipe), c))
                }
                if let prev { for j in 0..<sides { m.quad(prev[j], prev[(j + 1) % sides], cur[j], cur[(j + 1) % sides]) } }
                prev = cur
            }
        }
        ring(radius: arch.radius, pipe: 0.15, sides: 6, segs: 40, z: 0, primary * 2.2)
        ring(radius: arch.radius - 0.42, pipe: 0.05, sides: 4, segs: 40, z: 0, secondary * 1.8)
        // Lamps round the ring, and a footing at each foot where it stands on the road.
        let a0 = arch.foot
        for k in 1...6 {
            let a = a0 + (Float.pi - 2 * a0) * Float(k) / 7
            let p = SIMD2(cos(a), sin(a)) * (arch.radius - 0.2) + SIMD2(0, arch.centreUp)
            let c = at(g, p.x, p.y, 0)
            m.frustum(c - g.normal * 0.32, c + g.normal * 0.32, r0: 0.2, r1: 0.2, sides: 4, mix3(primary, SIMD3(repeating: 1), 0.6) * 2.4)
        }
        for side: Float in [-1, 1] where !g.inTunnel {
            let x = side * arch.radius * cos(a0)
            let base = at(g, x, -0.05, 0)
            m.frustum(base, base + SIMD3(0, 0.35, 0), r0: 0.3, r1: 0.2, sides: 6, secondary * 0.9)
        }
        return m
    }

    /// The sheet: a fan across the arch, its texture coordinates the point's place round the centre (in radii).
    static func sheet(_ g: WarpGate, _ arch: Arch) -> MeshData {
        var m = MeshData()
        let rs = arch.radius - 0.1
        let centre = m.vertex(at(g, 0, arch.centreUp, 0), .one, uv: .zero)
        let a0 = -asin(min(arch.centreUp / rs, 1)), a1 = Float.pi - a0
        let segs = 40
        var rim: [UInt32] = []
        for k in 0...segs {
            let a = a0 + (a1 - a0) * Float(k) / Float(segs)
            let d = SIMD2(cos(a), sin(a)) * rs
            rim.append(m.vertex(at(g, d.x, arch.centreUp + d.y, 0), .one, uv: d / arch.radius))
        }
        for k in 0..<segs { m.tri(centre, rim[k], rim[k + 1]) }
        // The road between the feet.
        m.tri(centre, rim[segs], rim[0])
        return m
    }

    @MainActor static func sheetMaterial(primary: SIMD3<Float>, secondary: SIMD3<Float>, mars: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.blendMode = .add
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = true
        // A texture, so the shader is handed the texture coordinate (the point's place on the sheet).
        m.diffuse.contents = RetroTextures.white
        m.shaderModifiers = [.fragment: sheetShader]
        m.set("gA", SIMD4(primary, mars ? 1 : 0))
        m.set("gB", SIMD4(secondary, 0))
        m.set("gLevel", SIMD4(1, 0, 0, 0))
        for key in rippleKeys { m.set(key, SIMD4(0, 0, -1, 0)) }
        return m
    }

    /// The sheet's light. `gA` the world's colour (w: 1 on Mars), `gB` the second colour, `gLevel.x` the brightness for
    /// the time of day, `gRipple0…3` a rider's ripple each (xy where on the sheet, z its age in seconds, w how strong).
    static let sheetShader = """
    #pragma arguments
    float4 gA;
    float4 gB;
    float4 gLevel;
    float4 gRipple0;
    float4 gRipple1;
    float4 gRipple2;
    float4 gRipple3;
    #pragma declaration
    inline float gkRipple(float2 uv, float4 r) {
        if (r.w <= 0.0 || r.z < 0.0 || r.z > 1.4) { return 0.0; }
        float d = length(uv - r.xy);
        float e = (d - r.z * 1.4) * 8.0;
        float ring = exp(-e * e) * (1.0 - r.z / 1.4);
        float flash = exp(-d * d * 30.0) * max(1.0 - r.z * 2.5, 0.0);
        return (ring * 0.9 + flash * 2.2) * r.w;
    }
    #pragma body
    float2 uv = _surface.diffuseTexcoord;
    float r = length(uv);
    float t = scn_frame.time;
    float ang = atan2(uv.y, uv.x);
    float rim = smoothstep(0.8, 0.995, r);
    float3 col;
    if (gA.w < 0.5) {
        // The Neon Quarter: a grid of light drifting up through the sheet, wobbling, with rings rippling out.
        float2 q = uv * 6.5;
        q.y -= t * 0.4;
        q += 0.07 * sin(float2(q.y, q.x) * 2.1 + t * 2.3);
        float2 gl = abs(fract(q) - 0.5);
        float line = smoothstep(0.42, 0.5, max(gl.x, gl.y));
        float wave = 0.5 + 0.5 * sin(r * 24.0 - t * 4.5);
        col = gA.rgb * (0.015 + 0.05 * wave * (1.0 - r) + 0.7 * rim * rim) + gB.rgb * line * (0.035 + 0.16 * rim);
    } else {
        // Mars: heat haze, bands of amber rolling round and rippling inward.
        float swirl = 0.5 + 0.5 * sin(ang * 5.0 - t * 1.3 + r * 7.0);
        float wave = 0.5 + 0.5 * sin(r * 17.0 + t * 3.2 + sin(ang * 3.0 + t * 0.9) * 1.6);
        col = gA.rgb * (0.02 + 0.08 * wave * swirl * (1.0 - 0.5 * r) + 0.7 * rim * rim) + gB.rgb * (0.04 * swirl * (1.0 - r) + 0.15 * rim * wave);
    }
    // Lights chasing round the rim.
    float chase = pow(0.5 + 0.5 * sin(ang * 9.0 - t * 6.0), 6.0) * smoothstep(0.84, 0.99, r);
    col += (gA.rgb + gB.rgb) * 0.5 * chase;
    float rip = gkRipple(uv, gRipple0) + gkRipple(uv, gRipple1) + gkRipple(uv, gRipple2) + gkRipple(uv, gRipple3);
    col += (gA.rgb * 1.5 + float3(0.5)) * rip;
    // Faint from afar, and never a wall of light right in front of the camera as it goes through.
    float dist = length(_surface.position);
    float fade = (1.0 - smoothstep(350.0, 1100.0, dist)) * smoothstep(0.6, 4.5, dist);
    _output.color = float4(col * gLevel.x * fade, 1.0);
    """
}
