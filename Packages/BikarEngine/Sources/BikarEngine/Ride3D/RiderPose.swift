import Foundation
import Metal
import SceneKit
import simd
import BikarCore
import BikarModelKit

/// How a rider moves on the bike, for looks alone: when they get out of the saddle, and where they look. Worked out from
/// what they're doing and a clock of their own, so no two in a bunch move together. It changes nothing about the ride.
struct RiderPose {
    /// 0 in the saddle … 1 out of it, eased.
    private(set) var stand: Float = 0
    /// The head's turn, in radians (positive to their left).
    private(set) var look: Float = 0
    private var clock: Float
    private let seed: Int32
    private var up: Float = 0
    /// Getting out of the saddle or staying out of it, and for how long they've been at it (seconds).
    private var rising = false
    private var kept: Float = 100
    /// How free they are to look round (0 in a corner).
    private var looking: Float = 1
    /// How far this rider rocks the bike, against the next (about 1).
    let style: Float
    /// Where their pedals are as they set off (radians), so a bunch's legs aren't all at the same point of the stroke.
    let start: Float
    /// How low they're riding: below 0, sat up (on a climb), to 1, tucked in (at speed). Eased.
    private(set) var low: Float = 0
    /// How low this rider likes to be, and the cadence they like (rpm), against the next.
    private let lowness: Float
    private let spin: Float
    /// Down on the drops for a sprint: 0 on the hoods … 1 all the way there, at an even pace (`drops` eases it).
    private(set) var drop: Float = 0
    /// Sprinting, for how long they have been, or haven't, and for how long they've ridden as if to change that (seconds).
    private(set) var sprinting = false
    private var sprinted: Float = 100, changing: Float = 0
    /// The cadence they ride at where nothing says (a solo ride's bots have none), and whether they're freewheeling.
    private(set) var turning: Float = 0
    private(set) var coasting = false

    private static let count = LockedBox<Int32>(0)

    init(seed: Int32? = nil) {
        let k = seed ?? Self.count.withLock { $0 &+= 1; return $0 }
        self.seed = k
        clock = Noise.cell(k, 0, 0x2D1) * 60
        style = 0.88 + 0.24 * Noise.cell(k, 0, 0x2D4)
        start = Noise.cell(k, 0, 0x2D5) * 2 * .pi
        lowness = Noise.cell(k, 0, 0x2D6) * 0.5 - 0.25
        spin = Noise.cell(k, 0, 0x2D7) * 14 - 7
    }

    /// The cadence of a rider who hasn't said theirs, eased from what it was: about 90 on the flat, each a little faster or
    /// slower, down through the gears on a climb, up in a sprint, and freewheeling down a fast hill.
    /// `held`: they've stopped for a corner (`Cornering`).
    mutating func turn(grade: Float, speed: Float, held: Bool = false, dt: Float) -> Float {
        guard speed > 0.5 else { turning = 0; coasting = false; return 0 }
        if coasting ? (grade > -0.025 || speed < 9.5) : (grade < -0.04 && speed > 11.5) { coasting.toggle() }
        var want: Float = 0
        if !coasting && !held {
            want = 88 + spin - 260 * grade.clamped(0, 0.1) + 3.4 * max(speed - 12, 0) + 3 * sin(clock * 0.23) + 2 * sin(clock * 0.61 + spin)
            want -= 6 * stand * (grade > 0.03 ? 1 : 0)
            want += 12 * drop
            // (No faster than the lowest gear turns at this speed: 2.3 m for each turn of the pedals.)
            want = min(want, 112 + 6 * drop, speed / 2.3 * 60)
        }
        turning += (want - turning).clamped(-(held ? 220 : 90) * dt, 55 * dt)
        return turning
    }

    /// `grade`: the road's true slope (0.05 for 5%). `cornering`: leaning into a bend, they stay in the saddle and look round it.
    /// `effort`: how near a sprint they're riding, 1 for one (`SprintEffort`). `reach`: whether they can get down on the drops.
    mutating func move(grade: Float, speed: Float, cadence: Float, footDown: Bool, cornering: Bool = false, effort: Float = 0, reach: Bool = true, dt: Float) {
        guard dt > 0 else { return }
        clock += dt
        if clock > 100_000 { clock -= 100_000 }
        // Up and down take different speeds and cadences, and last a while, so a live reading hovering at one of them
        // doesn't bob a rider up and down.
        kept += dt
        let pushing = !footDown && !cornering && cadence > (rising ? 28 : 35) && speed > (rising ? 0.9 : 1.2)
        sprinted += dt
        if !pushing {
            if sprinting { sprinting = false; sprinted = 0 }
        } else if sprints(grade: grade, speed: speed, cadence: cadence, effort: effort) == sprinting {
            changing = 0
        } else {
            // (Quick to go, and slow to give up on it: one low reading isn't the end of a sprint.)
            changing += dt
            if sprinted > 2.5, changing > (sprinting ? 1.2 : 0.15) {
                sprinting.toggle()
                (sprinted, changing) = (0, 0)
            }
        }
        drop = (drop + (sprinting && reach ? dt : -dt) / Self.dropTime).clamped(0, 1)
        if !pushing {
            if rising { rising = false; kept = 0 }
        } else if kept > 2.5 || sprinting && !rising, stands(grade: grade, speed: speed, cadence: cadence) != rising {
            rising.toggle()
            kept = 0
        }
        up += ((rising ? 1 : 0) - up).clamped(-dt * 1.5, dt * 1.1)
        stand = up * up * (3 - 2 * up)
        looking = (looking + (cornering ? -2 : 1) * dt).clamped(0, 1)
        look = footDown ? 0 : glance() * looking
        // Down out of the wind at speed, sat up on a climb, each to their own taste.
        let want = footDown || !pushing && speed < 6 ? 0 : (0.14 * (speed - 9) + lowness - 7 * grade.clamped(0, 0.08)).clamped(-0.6, 1)
        low += (want * (1 - stand) - low) * min(1, dt * 0.9)
    }

    /// A sprint: a sprinter's effort, or, whatever we know of that, a sprint's speed and cadence. Easier to stay in than to
    /// begin; and never up a climb, where they get out of the saddle with their hands on the hoods.
    private func sprints(grade: Float, speed: Float, cadence: Float, effort: Float) -> Bool {
        if sprinting { return effort > 0.82 && grade < 0.05 || speed > 13.3 && cadence > 92 && grade > -0.02 }
        return effort >= 1 && grade < 0.04 || speed > 14.5 && cadence > 100 && grade > -0.01
    }

    /// On a climb, ten seconds or so in every minute, longer the steeper it is; in a sprint, all through it.
    private func stands(grade: Float, speed: Float, cadence: Float) -> Bool {
        if sprinting { return true }
        guard grade > (rising ? 0.038 : 0.045) else { return false }
        let t = clock / 47, cell = Int32(t.rounded(.down))
        let share = min(0.16 + max(grade - 0.045, 0) * 4, 0.5), from = Noise.cell(cell, seed, 0x2D2) * (1 - share)
        let at = t - Float(cell)
        return at > from && at < from + share
    }

    /// Now and then, over a second or two, a look to one side.
    private func glance() -> Float {
        let t = clock / 6.5, cell = Int32(t.rounded(.down)), h = Noise.cell(cell, seed, 0x2D3)
        guard h < 0.3 else { return 0 }
        let at = t - Float(cell)
        func ease(_ a: Float, _ b: Float) -> Float { let x = ((at - a) / (b - a)).clamped(0, 1); return x * x * (3 - 2 * x) }
        return (h < 0.15 ? -1 : 1) * (0.25 + 1.6 * h) * ease(0.1, 0.2) * (1 - ease(0.36, 0.48))
    }

    // MARK: The drops

    /// How long it takes to get from the hoods to the drops, or back (seconds).
    static let dropTime: Float = 0.8

    /// How far down the back and each hand are (0…1, eased): the back all the while, one hand and then the other (which goes
    /// first is the rider's own way), the last to go down the first to come back.
    var drops: (back: Float, left: Float, right: Float) {
        func ease(_ a: Float, _ b: Float) -> Float { let x = ((drop - a) / (b - a)).clamped(0, 1); return x * x * (3 - 2 * x) }
        let first = ease(0.05, 0.60), then = ease(0.45, 1)
        return seed & 1 == 0 ? (ease(0, 1), first, then) : (ease(0, 1), then, first)
    }

    /// Where the hips go in a sprint, up and forward of the saddle, and what the head turns about there (`RiderBones`).
    static let sprintHips = RiderBones.pelvis.to - RiderBones.pelvis.at
    static let sprintNeck = SIMD2(RiderBones.neck.to.y, RiderBones.neck.to.z)
    /// How far out a hand swings on its way between the hood and the drop, clear of both (metres).
    static let swing: Float = 0.055

    // MARK: The body

    /// How far the bike rocks each way (radians), `stand` out of the saddle (0…1): a little in it, about 1.6° on a climb
    /// and 1.9° in a sprint out of it. The faster the pedals go round, the less there's time for, so it never shimmers.
    static func rock(stand: Float, cadence: Float, style: Float) -> Float {
        let turning = max(cadence, 1) / 60 * 2 * .pi
        return 0.008 + (min(0.034, 0.38 / turning) * style - 0.008) * stand
    }

    /// How far the body goes across in the bike's frame (metres) as the bike rolls by `rock` radians (positive to their
    /// left, which carries a point `y` metres up `y * rock` to the left on the road: so this is to the right). In the
    /// saddle, most of the shoulders' height; out of it a little over the head's, so the head stays over the road and the
    /// hips go a little over the foot that's pushing, as the bike leans away from it.
    static func across(rock: Float, stand: Float) -> Float { (0.75 + 0.95 * stand) * rock }
    /// How much further the toes point down out of the saddle (radians): enough that the leg still reaches the
    /// pedal at the bottom of the stroke.
    static let toes: Float = 0.27

    /// Where the shoulders go in the saddle when a rider's tucked right in (metres: up, and back towards the saddle):
    /// down over the bars, the elbows bending with them. Sat up, the other way.
    static let tuck = SIMD4<Float>(-0.055, -0.012, 0, 0)

    /// Where the hips go: with the shoulders, and forward over the pedals (as the shader's `seat`).
    /// `sprint`: how far they're down on the drops, where they're a little lower.
    static func hips(_ b: SIMD4<Float>, sprint: Float = 0) -> SIMD3<Float> {
        simd_mix(SIMD3(b.x * b.y, 0.045 * b.y, -0.18 * b.y), sprintHips + SIMD3(b.x, 0, 0), SIMD3(repeating: sprint))
    }

    private static func shader(_ v: SIMD3<Float>) -> String { "float3(\(v.x), \(v.y), \(v.z))" }

    /// Read from the rider's row of `PoseRows` (`wPose`: which row, and whether these materials have the pose now):
    /// `wLow`: how far the shoulders go down over the bars in the saddle (metres up, and back), the head's roll and the bars'
    /// turn (radians, + left): the fork, the bars and the hands on them go round the steering's axis with the front wheel,
    /// the forearms giving (`wPose.z`, in every world's kit).
    /// `wBody`: the shoulders' shift to the side (metres), out of the saddle (0…1), the head's turn and its dip (radians).
    /// `wDrop`, in a sprint: how far the back, the left hand and the right are down (0…1, `drops`). Every corner of the body goes
    /// from there to its own place in a sprint, which the model has beside it (`RiderModel.Mesh.Vertex.sprint`: two hands
    /// closed round the drops, the arms and back to suit), as shares of the way.
    /// The body's corners move by where they are in the rider's own frame: the hands stay on the hoods, the arms give, and
    /// in the saddle the hips stay put. Everything else in these materials is under 0.93 in its own frame, or the bike's
    /// (marked at u = -1: `RiderModel`).
    static let shader = shader(tucks: false)

    /// The neon rider's tuck (Tools/models/rider_neon.py's `SPRINT`): their trunk and head, down over the bars about the hips.
    static let tuck22: Float = 22 * .pi / 180
    /// A point of the ordinary rider's (up, back), where the tuck takes it; `way`, a direction.
    static func tucked(_ p: SIMD2<Float>, way: Bool = false) -> SIMD2<Float> {
        let hips = way ? SIMD2<Float>.zero : SIMD2(1.10, 0.245), q = p - hips, c = cos(tuck22), s = sin(tuck22)
        return hips + SIMD2(q.x * c + q.y * s, q.y * c - q.x * s)
    }
    /// Where the head turns (up, back), and the plane it begins at: a point on it, and its way out.
    static let neck = SIMD2<Float>(1.41, -0.37), collar = SIMD2<Float>(1.37, -0.32), above = SIMD2<Float>(0.67, -0.742)

    /// `tucks`: with the neon rider's head too, which is further down and forward (`wPose.w`), its arms either side left out.
    static func shader(tucks: Bool) -> String {
        func f2(_ v: SIMD2<Float>) -> String { "float2(\(v.x), \(v.y))" }
        let place = tucks ? """
        bool low = wPose.w > 0.5;
        float2 neck = low ? \(f2(tucked(neck))) : \(f2(neck));
        float head = smoothstep(0.02, 0.07, low ? dot(bp.yz - \(f2(tucked(collar))), \(f2(tucked(above, way: true)))) : dot(bp.yz - \(f2(collar)), \(f2(above))));
        if (low) { head *= 1.0 - smoothstep(0.116, 0.130, abs(bp.x)); }
        """ : """
        float2 neck = \(f2(neck));
        float head = smoothstep(0.02, 0.07, dot(bp.yz - \(f2(collar)), \(f2(above))));
        """
        return """
    #pragma arguments
    float4 wPose;
    texture2d<float> wPoses;
    #pragma body
    float3 bp = _geometry.position.xyz;
    float3x3 looks = float3x3(1.0);
    float looked = 0.0;
    if (wPose.z > 0.5 && bp.z < -0.36 && bp.y < 1.2) {
        float turn = wPoses.read(uint2(1, uint(wPose.x))).w;
        if (turn != 0.0) {
            float3 r = bp - \(shader(Cornering.pivot)), up = \(shader(Cornering.axis));
            turn *= smoothstep(-0.015, 0.015, dot(r, \(shader(Cornering.ahead))));
            turn *= _geometry.texcoords[0].x < -0.5 ? 1.0 : 1.0 - smoothstep(0.97, 1.2, bp.y);
            float ct = cos(turn), st = sin(turn);
            float3 n = _geometry.normal;
            bp += (r - up * dot(up, r)) * (ct - 1.0) + cross(up, r) * st;
            _geometry.normal = n + (n - up * dot(up, n)) * (ct - 1.0) + cross(up, n) * st;
            _geometry.position.xyz = bp;
        }
    }
    if (wPose.y > 0.5 && bp.y > 0.93 && _geometry.texcoords[0].x > -0.5) {
        float4 wBody = wPoses.read(uint2(0, uint(wPose.x))), wLow = wPoses.read(uint2(1, uint(wPose.x)));
        float seat = smoothstep(-0.12, 0.08, bp.z);
        float arm = smoothstep(0.98, 1.22, bp.y);
        \(place)
        if (head > 0.0) {
            float ty = wBody.z * head, tx = wBody.w * head;
            float cy = cos(ty), sy = sin(ty), cx = cos(tx), sx = sin(tx);
            float3 q = float3(bp.x, bp.yz - neck), n = _geometry.normal;
            q = float3(q.x, cx * q.y - sx * q.z, sx * q.y + cx * q.z);
            n = float3(n.x, cx * n.y - sx * n.z, sx * n.y + cx * n.z);
            bp = float3(cy * q.x + sy * q.z, q.y + neck.x, cy * q.z - sy * q.x + neck.y);
            n = float3(cy * n.x + sy * n.z, n.y, cy * n.z - sy * n.x);
            float tz = wLow.z * head, cz = cos(tz), sz = sin(tz), hy = bp.y - neck.x;
            bp.xy = float2(cz * bp.x - sz * hy, sz * bp.x + cz * hy + neck.x);
            _geometry.normal = float3(cz * n.x - sz * n.y, sz * n.x + cz * n.y, n.z);
            looked = 1.0;
            looks = float3x3(float3(cz, sz, 0.0), float3(-sz, cz, 0.0), float3(0.0, 0.0, 1.0)) * float3x3(float3(cy, 0.0, -sy), float3(0.0, 1.0, 0.0), float3(sy, 0.0, cy))
                * float3x3(float3(1.0, 0.0, 0.0), float3(0.0, cx, sx), float3(0.0, -sx, cx));
        }
        float sitting = arm * (1.0 - smoothstep(-0.25, 0.15, bp.z));
        float standing = max(arm, seat);
        bp.x += wBody.x * mix(sitting, standing, wBody.y);
        bp.yz += wLow.xy * sitting;
        bp.yz += wBody.y * standing * mix(float2(0.10, -0.16), float2(0.045, -0.18), seat);
        _geometry.position.xyz = bp;
    }
    // (Nothing else drawn in these materials has a place in a sprint: 0.)
    if (wPose.z > 0.5 && _geometry.texcoords[2].y > 0.5) {
        float4 wDrop = wPoses.read(uint2(2, uint(wPose.x)));
        if (wDrop.x + wDrop.y + wDrop.z > 0.0) {
            float3 to = float3(_geometry.texcoords[2].xy, _geometry.texcoords[3].x);
            float2 o = float2(_geometry.texcoords[3].y, _geometry.texcoords[4].x);
            float side = _geometry.texcoords[4].y;
            float3 way = float3(o, 1.0 - abs(o.x) - abs(o.y));
            if (way.z < 0.0) { way.xy = (1.0 - abs(way.yx)) * float2(way.x < 0.0 ? -1.0 : 1.0, way.y < 0.0 ? -1.0 : 1.0); }
            way = normalize(way);
            float4 wBody = wPoses.read(uint2(0, uint(wPose.x)));
            if (looked > 0.5) {
                float3 about = float3(0.0, \(sprintNeck.x), \(sprintNeck.y));
                to = about + looks * (to - about);
                way = looks * way;
            }
            float turn = wPoses.read(uint2(1, uint(wPose.x))).w;
            if (turn != 0.0 && to.y < 1.1 && to.z < -0.36) {
                float3 r = to - \(shader(Cornering.pivot)), up = \(shader(Cornering.axis));
                turn *= smoothstep(-0.015, 0.015, dot(r, \(shader(Cornering.ahead)))) * (1.0 - smoothstep(0.90, 1.05, to.y));
                to += (r - up * dot(up, r)) * (cos(turn) - 1.0) + cross(up, r) * sin(turn);
            }
            to.x += wBody.x * smoothstep(0.90, 1.16, to.y);
            float far = mix(wDrop.x, side < 0.0 ? wDrop.y : wDrop.z, abs(side));
            _geometry.position.xyz = mix(_geometry.position.xyz, to, far);
            _geometry.position.x += side * side * side * 4.0 * far * (1.0 - far) * \(swing);
            _geometry.normal = normalize(mix(_geometry.normal, way, far));
        }
    }
    """
    }

    /// The head's turn, dip and roll as the shader makes them, for what's worn on it as a model of its own (a helmet of armour).
    static func head(turn: Float, dip: Float, roll: Float) -> simd_quatf {
        simd_quatf(angle: roll, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: turn, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: dip, axis: SIMD3(1, 0, 0))
    }
}

/// Every rider's pose on the bike, a row each of one small texture their shaders read (`RiderPose.shader`), written as they
/// move. A number put on a material makes SceneKit make all that material's numbers again for every part of the rider drawn
/// in it, for a whole bunch every frame: it would be the dearest thing a ride's processor does.
final class PoseRow: @unchecked Sendable {
    static let rows = 256
    private static let free = LockedBox(Array((0..<rows).reversed()))
    /// (Made once; each rider writes their own row alone.)
    nonisolated(unsafe) private static let texture: MTLTexture? = {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 3, height: rows, mipmapped: false)
        d.usage = .shaderRead
        return MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: d)
    }()
    nonisolated(unsafe) private static let property = SCNMaterialProperty(contents: texture as Any)

    /// This rider's row, theirs until they're gone; nil past the last (they'd sit still).
    let row: Int?

    init() {
        row = Self.texture == nil ? nil : Self.free.withLock { $0.popLast() }
        put(.zero, .zero, .zero)
    }

    deinit { if let row { Self.free.withLock { $0.append(row) } } }

    /// Where the body is now: `RiderPose.shader`'s `wBody`, `wLow` and `wDrop`. Any thread.
    func put(_ body: SIMD4<Float>, _ low: SIMD4<Float>, _ drop: SIMD4<Float> = .zero) {
        guard let row, let t = Self.texture else { return }
        withUnsafeBytes(of: (body, low, drop)) { t.put($0, width: 3, height: 1, from: row) }
    }

    /// Has a material sit as this rider does (`on`), or still: the bars turn either way.
    func pose(_ m: SCNMaterial, _ on: Bool, tucked: Bool = false) {
        m.set("wPose", SIMD4(Float(row ?? 0), on && row != nil ? 1 : 0, row != nil ? 1 : 0, tucked ? 1 : 0))
    }

    /// Readies a material for `RiderPose.shader`, sitting still.
    func ready(_ m: SCNMaterial) {
        m.setValue(Self.property, forKey: "wPoses")
        pose(m, false)
    }
}

/// The riders drawn in the most detailed model on Ultra, besides yours: the two nearest the camera. Each rider asks as
/// it's told how far off it is; one takes a place from another only once it's clearly nearer, so two abreast don't swap
/// back and forth.
enum Nearest {
    static let places = 2
    private struct Holder: @unchecked Sendable { weak var rider: RiderNode?; var distance: Float }
    private static let holders = LockedBox<[Holder]>([])

    static func claims(_ r: RiderNode, _ d: Float) -> Bool {
        holders.withLock { h in
            h.removeAll { $0.rider == nil }
            // (Past the ordinary model's own first step there's nothing to be nearest for.)
            if let i = h.firstIndex(where: { $0.rider === r }) {
                if d > 16 { h.remove(at: i); return false }
                h[i].distance = d
                return true
            }
            guard d < 14 else { return false }
            if h.count >= places {
                guard let i = h.indices.max(by: { h[$0].distance < h[$1].distance }), h[i].distance > d * 1.15 + 0.3 else { return false }
                h.remove(at: i)
            }
            h.append(Holder(rider: r, distance: d))
            return true
        }
    }
}
