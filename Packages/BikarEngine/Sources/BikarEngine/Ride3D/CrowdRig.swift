import Foundation
import Metal
import MetalKit
import simd
import BikarCore
import BikarModelKit

/// The crowd's people as the crowd's shader moves them (`WorldShaders.animate`, kind -1): Bikar's man, woman and child,
/// the spacesuits on Mars, and a map's own crowd where its models fit.
///
/// A crowd is thousands of copies merged into a chunk's moving mesh, so nothing about a person can move on the CPU. Each
/// corner carries instead where it is at rest in its model and what it hangs from, and each copy its own few numbers,
/// and the shader poses them every frame: it shifts the weight from foot to foot, turns the head and shoulders to
/// follow the riders as they pass, and does what the person does (`Action`): watching with arms loose, hands on hips,
/// arms folded, hands together and clapping as the riders come, palm to palm, waving with the forearm swinging at the elbow, cheering
/// with both arms up and a bounce, now and then jumping, or holding up a flag. Each in their own time, and the livelier
/// ones only as the riders come near.
///
/// What a corner carries (`appendPerson`: they ride in its normal, which the shader writes back as a real normal):
/// - its texture coordinates' y: -1 (the kind), and under it which part it's on (the body; `head`, about the top of
///   the neck; `arm-left`, `arm-right`, about the shoulders; `forearm-left`, `forearm-right`, about the elbows; `bearer`, the
///   head of someone with a child on their shoulders, which goes with the body: the head and arms are the child's) with two
///   numbers: an arm's shoulder's half-width and its elbow's drop under the shoulder, the face picture's coordinates
///   on the head, or where the body's clothes are on theirs (`clothes`); an arm has more to say, so that a clap's palms
///   meet whoever it is (`Arm`);
/// - its normal: where it is at rest in the model (12 bits each way, half a millimetre), the neck's or the shoulder's
///   height, and its normal at rest (octahedral, 12 bits each; negative on a bare upper arm).
/// - its texture coordinates' x, the same for the whole copy (`stamp`): its phase, which way it faces, its action, its
///   size and which face it wears.
///
/// A model fits if it has `arm-left` and `arm-right` (pivots at the shoulders) and stands within a metre either side of
/// its origin and two metres up; `forearm-left` and `forearm-right` (pivots at the elbows, hanging straight under the
/// shoulders) bend its elbows, and `head` (pivot at the top of the neck) turns its head (without one, whatever is above
/// the neck turns).
enum CrowdRig {
    /// What a spectator does (the shader's `act`).
    enum Action: Int, Sendable, CaseIterable {
        /// Arms loose at their sides.
        case watch = 0
        /// Hands on hips, elbows out.
        case hips = 1
        /// Hands together in front, clapping as the riders come (`clap`).
        case clap = 2
        /// Arms folded.
        case folded = 3
        /// Waving the right arm, or the left, as the riders come.
        case waveRight = 4, waveLeft = 5
        /// Both arms up, pumping, with a bounce, as the riders come.
        case cheer = 6
        /// Cheering and jumping.
        case jump = 7
        /// Holding up a flag in the right hand (the flag drawn beside them, `flagHand`), still.
        case flag = 8
        /// Leaning on the barrier in front of them, both hands on its top rail (`railOut`, `railUp`), watching.
        case lean = 9
        /// Hands in their pockets.
        case pockets = 10
        /// Holding a phone, which comes up to film as the riders come.
        case film = 11
        /// Under an umbrella, held up in the right hand.
        case umbrella = 12
        /// Holding up a hand-painted sign, or with a cassette player on their shoulder: the shader's `umbrella`, holding
        /// something else (`shown`).
        case sign = 13, stereo = 14
        /// Pointing out the riders as they come, with the right arm or the left: whichever's on the side they come from
        /// (`pointing`).
        case pointRight = 15, pointLeft = 16

        /// What the shader knows it as.
        var shown: Action { self == .sign || self == .stereo ? .umbrella : self }
        /// Its number there: four bits, so the left arm's pointing goes by one the shader never sees (`sign`'s).
        var code: UInt32 { UInt32(self == .pointLeft ? 13 : shown.rawValue) }
        /// Someone pointing, facing `toRoad` on a road that runs `along`, with the arm the riders come from.
        func pointing(toRoad f: SIMD3<Float>, along: SIMD3<Float>) -> Action {
            self == .pointRight && simd_dot(SIMD3(-f.z, 0, f.x), along) > 0 ? .pointLeft : self
        }
        /// The same for the child on someone's shoulders, who has only their own arms to do it with: watching, waving or cheering.
        var carrying: Action {
            switch self {
            case .waveRight, .waveLeft, .cheer, .flag: self
            case .jump: .cheer
            case .clap, .pointRight: .waveRight
            case .pointLeft: .waveLeft
            default: .watch
            }
        }
        /// The same for someone sitting down: hands in their lap, clapping, or arms folded, in place of what needs them on their feet.
        var sitting: Action {
            switch self {
            case .folded, .waveRight, .waveLeft, .cheer, .flag: self
            case .jump: .cheer
            default: .clap
            }
        }
        /// Whether what they hold needs a metre to itself.
        var wide: Bool { shown == .umbrella }
        /// Whether it needs the elbows to bend.
        var bends: Bool { self == .hips || self == .clap || self == .folded || self == .lean || self == .pockets || self == .film }
        /// What they hold (Base/models/people), hung from their right forearm (`CrowdRig.held`).
        var holds: String? {
            switch self {
            case .film: "base:crowd-phone"
            case .umbrella: "base:crowd-umbrella"
            case .sign: "base:crowd-sign"
            case .stereo: "base:crowd-stereo"
            default: nil
            }
        }
        /// How their right arm is while they hold it upright.
        var holding: SIMD4<Float> { self == .film ? filming : sheltered }
    }

    /// The arms' poses, as (out to the side, forward, the forearm turned in, the elbow bent), radians, for the right
    /// arm (the left mirrors it): the shader's and `flagHand`'s.
    static let relaxed = SIMD4<Float>(0.08, -0.075, 0.24, 0.19)
    static let hips = SIMD4<Float>(0.85, -0.3, 1.3, 1.8)
    static let foldedRight = SIMD4<Float>(0.15, 0.35, 1.3, 1.8)
    static let foldedLeft = SIMD4<Float>(0.17, 0.42, 1.3, 1.75)
    static let wave = SIMD4<Float>(1.25, 0.3, -1.35, 1.35)
    static let cheering = SIMD4<Float>(2.45, 0.25, -1.2, 0.3)
    static let flagPose = SIMD4<Float>(2.75, 0.12, -1.3, 0.12)
    static let pocketed = SIMD4<Float>(0.3, -0.22, 0.75, 0.62)
    static let filming = SIMD4<Float>(0.2, 0.9, 0.5, 1.6)
    static let sheltered = SIMD4<Float>(0.12, 0.35, 0.45, 2.3)
    /// Pointing: the arm level and all but straight, turned to the riders from square across the body's front (`-x`) to
    /// well out to its own side (`y`).
    static let pointed = SIMD4<Float>(1.5, 1.5708, 0, 0.1), pointReach = SIMD2<Float>(0.35, 1.25)
    /// Clapping, on a far version whose arms don't bend: both held out and in, the hands in front of the chest.
    static let straightClap = SIMD4<Float>(-0.5, 0.95, 0, 0)
    /// Where a clapper's wrists are, under the shoulders and in front of them, in upper arms' lengths, and how far the hands
    /// tip up from hanging (radians): waiting with the hands together over the belt (or the lap), and up at the chest to clap.
    static let clapWaits = SIMD3<Float>(0.95, 0.85, 1.4), claps = SIMD3<Float>(0.72, 0.95, 2.3)
    /// How far the palms part between one clap and the next (metres): this, and up to this much more by the person.
    static let clapParts = SIMD2<Float>(0.17, 0.05)
    /// Someone leaning on a barrier stands this far behind the middle of its top rail, whose top is this far over their feet.
    static let railOut: Float = 0.36, railUp: Float = 1.11

    /// One model made ready: its parts (by tint, or material) with their colour for an outfit to replace, each corner's
    /// numbers in its mesh; whether its elbows bend; and where a flag-holder's right hand is.
    struct Person: Sendable {
        var parts: [(name: String, colour: SIMD3<Float>, mesh: MeshData)] = []
        /// The same the other way round, left for right (`mirrored`): half the crowd stand on the other leg.
        var mirrored: [(name: String, colour: SIMD3<Float>, mesh: MeshData)] = []
        var forearms = false
        var flagHand = SIMD3<Float>(0.4, 2.0, 0)
        /// Its height to its crown.
        var height: Float = 1.75
        /// What they may hold, by what they do (`Action.holds`), hung from their right arm: empty where it won't go.
        var held: [Action: [(name: String, colour: SIMD3<Float>, mesh: MeshData)]] = [:]
    }

    // MARK: Numbers

    /// The parts' numbers in the shader (`part`).
    static func partNumber(_ name: String?) -> UInt32? {
        switch name ?? "" {
        case "head": 1
        case "arm-left": 2
        case "forearm-left": 3
        case "arm-right": 4
        case "forearm-right": 5
        case "bearer": 6
        default: nil
        }
    }

    /// Texture coordinates' y for a corner's part and what else it says (23 bits): the crowd's people are from -1 up to -0.5.
    static func pack(_ q: UInt32) -> Float { -1 + Float(q) / 16_777_216 }
    static func unpack(_ y: Float) -> UInt32 { UInt32(((y + 1) * 16_777_216).rounded()) }

    /// What an arm's corners say of it, as the shader reads it back, so that its two hands meet palm to palm whatever the
    /// body's build: in the texture coordinates, its shoulder's half-width and its elbow's drop (4 mm steps), its forearm to
    /// the wrist against its upper arm (`ratios`), and how far in from the wrist the flat of the palm is (7 mm steps, never
    /// less than it is, so that no hand goes into the other); in the shoulder's height, the height of the two shoulders'
    /// middle (4 mm steps, the same for both arms, so the hands meet level) and how far over it this one is (8 mm steps).
    struct Arm: Sendable, Equatable {
        var half: UInt32, drop: UInt32, ratio: UInt32, palm: UInt32, middle: UInt32, tilt: UInt32

        static let ratios = SIMD4<Float>(0.7, 0.85, 1, 1.2)
        static let palmFrom: Float = -0.045, palmStep: Float = 0.007

        init?(half: Float, drop: Float, wrist: Float, height: Float, middle: Float) {
            guard half < 0.5, drop < 0.5, middle >= 0, middle < 2.044 else { return nil }
            self.half = UInt32((half / 0.004).rounded())
            self.drop = UInt32((drop / 0.004).rounded())
            let r = drop > 0 ? wrist / drop : 1
            ratio = UInt32((0..<4).min { abs(Self.ratios[$0] - r) < abs(Self.ratios[$1] - r) } ?? 2)
            palm = 0
            self.middle = UInt32((middle / 0.004).rounded())
            tilt = UInt32(min(max(((height - Float(self.middle) * 0.004) / 0.008).rounded(), -4), 3) + 4)
        }
        /// As the shader reads it.
        init(_ q: UInt32, height w: UInt32) {
            (half, drop, ratio, palm) = ((q >> 3) & 127, (q >> 10) & 127, (q >> 17) & 3, (q >> 19) & 15)
            (middle, tilt) = (w >> 3, w & 7)
        }
        func number(part: UInt32) -> UInt32 { part | half << 3 | drop << 10 | ratio << 17 | palm << 19 }
        var height: UInt32 { middle << 3 | tilt }

        var side: Float { Float(half) * 0.004 }
        var upper: Float { Float(drop) * 0.004 }
        var fore: Float { upper * Self.ratios[Int(ratio)] }
        var middleHeight: Float { Float(middle) * 0.004 }
        var shoulder: Float { middleHeight + (Float(tilt) - 4) * 0.008 }
        var inner: Float { Self.palmFrom + Float(palm) * Self.palmStep }
    }

    /// Where a clapper's corner is: `d` from its shoulder with the arm hanging (`hand`: on the forearm or the hand), `side` -1
    /// on the left, the palms `gap` apart, `raise` from waiting (0) to clapping (1). The shader's `act` 2, step for step.
    ///
    /// The wrist goes where the palm is half the gap from the body's middle, the elbow where the arm's two bones reach it (out,
    /// down and back a little), and the hand keeps its palm facing the other's.
    static func clap(_ d: SIMD3<Float>, arm: Arm, side: Float, hand: Bool, gap: Float, raise: Float) -> SIMD3<Float> {
        let sh = SIMD3(side * arm.side, arm.shoulder, 0), u = arm.upper, f = arm.fore
        let to = clapWaits + (claps - clapWaits) * raise
        let wrist = SIMD3(side * (arm.inner + 0.5 * gap), arm.middleHeight - to.x * u, -to.y * u) - sh
        let l = min(max(simd_length(wrist), 0.2 * u), 0.999 * (u + f)), dir = simd_normalize(wrist)
        let pole = simd_normalize(SIMD3(side * 0.55, -0.6, 0.6)), out = simd_normalize(pole - dir * simd_dot(pole, dir))
        let c = min(max((u * u + l * l - f * f) / (2 * u * l), -1), 1)
        let elbow = (dir * c + out * (1 - c * c).squareRoot()) * u
        guard hand else { return swing(d, to: elbow / u) }
        let fore = elbow + swing(d + SIMD3(0, u, 0), to: simd_normalize(wrist - elbow))
        let palm = wrist + rotX(d + SIMD3(0, u + f, 0), to.z)
        let k = min(max((0.03 - (d.y + u + f)) / 0.06, 0), 1)
        return fore + (palm - fore) * (k * k * (3 - 2 * k))
    }
    /// `v` turned the short way that brings a hanging limb to point along `to`.
    static func swing(_ v: SIMD3<Float>, to: SIMD3<Float>) -> SIMD3<Float> {
        let c = SIMD3(-to.z, 0, to.x)   // (down, across it)
        return v + simd_cross(c, v) + simd_cross(c, simd_cross(c, v)) / max(1 - to.y, 0.02)
    }

    /// Where a corner is, as the shader reads it: across and along, half a millimetre a step either side of the origin;
    /// up, three quarters of one from a metre under to 2.07 m over.
    static func quantise(_ p: SIMD3<Float>) -> (x: UInt32, y: UInt32, z: UInt32)? {
        let x = ((p.x + 1.024) / 0.0005).rounded(), y = ((p.y + 1.0) / 0.00075).rounded(), z = ((p.z + 1.024) / 0.0005).rounded()
        guard [x, y, z].allSatisfy({ $0 >= 0 && $0 <= 4095 }) else { return nil }
        return (UInt32(x), UInt32(y), UInt32(z))
    }

    /// A normal in 24 bits (octahedral, 12 bits each way), as the shader's `bkOct` reads it.
    static func octahedral(_ n: SIMD3<Float>) -> UInt32 {
        let l = abs(n.x) + abs(n.y) + abs(n.z)
        guard l > 1e-6 else { return 2047 << 12 | 4095 }
        var p = SIMD2(n.x, n.y) / l
        if n.z < 0 { p = SIMD2((1 - abs(p.y)) * (p.x >= 0 ? 1 : -1), (1 - abs(p.x)) * (p.y >= 0 ? 1 : -1)) }
        let e = simd_clamp(p * 0.5 + 0.5, SIMD2(repeating: 0), SIMD2(repeating: 1)) * 4095
        return UInt32(e.x.rounded()) << 12 | UInt32(e.y.rounded())
    }

    /// A copy's own numbers (the texture coordinates' x of all its corners): `phase` (0–63), facing `yaw` (in steps of
    /// a 128th of a turn), its `action`, its size (0.85 to 1.15 in steps of 0.02) and its `face` (0–3, faces.png's).
    /// `nearest`: the most detailed version of someone near you, drawn in place of their ordinary one (`CrowdLevels`).
    static func stamp(phase: Int, yaw: Float, action: Action, scale: Float, face: Int, nearest: Bool = false) -> Float {
        let y = UInt32((Self.yawStep(yaw) % 128 + 128) % 128)
        let s = UInt32(min(max(((scale - 0.85) / 0.02).rounded(), 0), 15))
        return Float(UInt32(phase & 63) | y << 6 | action.code << 13 | s << 17 | UInt32(face & 3) << 21 | (nearest ? 1 << 23 : 0))
    }

    /// The facing in a 128th of a turn, and the size in 0.02 steps, as the copy is placed (so the shader's numbers are
    /// the copy's own).
    static func yawStep(_ yaw: Float) -> Int { Int((yaw / (2 * .pi) * 128).rounded()) }
    static func placed(yaw: Float, scale: Float) -> (yaw: Float, scale: Float) {
        (Float(yawStep(yaw)) * 2 * .pi / 128, 0.85 + min(max(((scale - 0.85) / 0.02).rounded(), 0), 15) * 0.02)
    }

    // MARK: Making a model ready

    /// `m` made ready for the shader, or nil if it doesn't fit (no arms, or too big for its numbers): then the crowd
    /// poses it part by part (`RouteDressing.crowdPose`). `glows`: its glowing pieces too (a map's crowd: an ember,
    /// lava cracks), as bright as they glow.
    static func make(_ m: ModelLibrary.Model, glows: Bool = false) -> Person? {
        guard let armL = m.part("arm-left"), let armR = m.part("arm-right") else { return nil }
        let foreL = m.part("forearm-left"), foreR = m.part("forearm-right"), head = m.part("head")
        var out = Person()
        out.forearms = foreL != nil && foreR != nil
        out.height = m.parts.flatMap { part in part.pieces.flatMap { $0.mesh.positions.map { $0.y + part.pivot.y } } }.max() ?? 1.75
        // Where the head turns: the head's own pivot, or a little over the shoulders.
        let neck = head?.pivot.y ?? min(max(armL.pivot.y, armR.pivot.y) + 0.09 * out.height / 1.78, out.height * 0.9)
        func drop(_ arm: ModelLibrary.Part, _ fore: ModelLibrary.Part?) -> Float { fore.map { max(arm.pivot.y - $0.pivot.y, 0) } ?? 0 }
        // The body's own neck: under the head of whoever's carrying a child, not the child's.
        let bodyNeck = m.part("bearer")?.pivot.y ?? neck
        let middle = 0.5 * (armL.pivot.y + armR.pivot.y)
        guard let left = Self.arm(armL, foreL, drop: drop(armL, foreL), middle: middle),
              let right = Self.arm(armR, foreR, drop: drop(armR, foreR), middle: middle) else { return nil }
        // (Bikar's people, by their sleeves: a pressure suit has no hem or pockets.)
        let dressed = m.parts.contains { $0.pieces.contains { $0.material == "clothes-sleeve" } }
        for part in m.parts {
            let named = partNumber(part.name)
            var arm: ModelLibrary.Part?
            if let n = named, (2...5).contains(n) { arm = n >= 4 ? armR : armL }
            for piece in part.pieces where piece.glow == 0 || glows {
                var mesh = MeshData()
                mesh.indices = piece.mesh.indices
                mesh.colors = piece.mesh.colors
                if piece.glow > 0 { for k in mesh.colors.indices { mesh.colors[k] *= SIMD4(piece.glow, piece.glow, piece.glow, 1) } }
                let normals = piece.mesh.normals.count == piece.mesh.positions.count ? piece.mesh.normals : smoothNormals(piece.mesh)
                let face = piece.material == "skin-face" && piece.texture != nil
                // The middle of each shin, left and right.
                let legs = [false, true].map { right in
                    let x = piece.mesh.positions.map { $0.x + part.pivot.x }.filter { ($0 > 0) == right }
                    return x.isEmpty ? 0 : x.reduce(0, +) / Float(x.count)
                }
                for k in piece.mesh.positions.indices {
                    var p = part.pivot + piece.mesh.positions[k]
                    // The part it hangs from: a named one, or the body (and, on a model with no head of its own, what's
                    // above the neck is its head, and the whole of its face, or the picture would run off it at the neck).
                    let number = named ?? (head == nil && (p.y > neck || face) ? 1 : 0)
                    var a: UInt32 = 0, b: UInt32 = 0
                    let w = number == 1 ? neck : bodyNeck, limb = number >= 4 ? right : left
                    if let arm {
                        // The arm as if its shoulder were on the body's middle front to back (the shader turns it about there).
                        p.z -= arm.pivot.z
                    } else if number == 1 || number == 6, face, k < piece.mesh.uvs.count {
                        // Face 0 of the picture is its top-left quarter: the copy picks its own face (`stamp`).
                        let uv = simd_clamp(piece.mesh.uvs[k] * 2, SIMD2(repeating: 0), SIMD2(repeating: 1))
                        a = UInt32((uv.x * 511).rounded())
                        b = UInt32((uv.y * 511).rounded())
                    }
                    if dressed, number == 0, arm == nil, let at = clothes(piece.material, p, neck: bodyNeck, legs: legs) { (a, b) = (at.x, at.y) }
                    // (Bare skin with no picture on it: `bkSkin` in the shader.)
                    if arm == nil, a == 0, b == 0, piece.material.hasPrefix("skin") { if number == 0 { b = 1 } else { a = 1 } }
                    guard let q = quantise(p), w >= 0, w < 2.047 else { return nil }
                    // Bake soft occlusion into the shared parts once, before
                    // outfit tints. Ground contact and the shade under the chin
                    // survive even on the lightest shadow setting.
                    if piece.glow == 0 {
                        let height = p.y / max(0.01, out.height)
                        let shoe = max(0, 1 - height * 10)
                        let collar = number == 0 ? max(0, 1 - abs(p.y - bodyNeck) * 9) : 0
                        // Less of the sky reaches what faces the ground, the sides under the arms and the insides of the legs.
                        let n = simd_normalize(normals[k]), up = p.y / max(bodyNeck, 0.01)
                        let beneath = max(0, -n.y) * 0.3
                        let arms = number == 0 && up > 0.6 && up < 0.92 ? 0.22 * abs(n.x) : 0
                        let between = number == 0 && up < 0.52 && n.x * p.x < 0 ? 0.3 * abs(n.x) : 0
                        var shade = (1 - 0.32 * shoe - 0.24 * collar) * (1 - max(beneath, max(arms, between)))
                        // (Skin is one soft tone from light to shade.)
                        if piece.material.hasPrefix("skin") { shade = 1 - 0.4 * (1 - shade) }
                        mesh.colors[k] *= SIMD4(shade, shade, shade, 1)
                    }
                    let packed = arm == nil ? number | a << 3 | b << 12 : limb.number(part: number)
                    let height = arm == nil ? UInt32((w / 0.0005).rounded()) : limb.height
                    mesh.positions.append(part.pivot + piece.mesh.positions[k])
                    mesh.uvs.append(SIMD2(0, pack(packed)))
                    mesh.normals.append(SIMD3(Float(q.x << 12 | q.y), Float(q.z << 12 | height),
                                              Float(octahedral(simd_normalize(normals[k])))))
                }
                out.parts.append((piece.tint ?? piece.material, piece.tint == nil ? .one : piece.colour, mesh))
            }
        }
        out.flagHand = hand(of: m, arm: armR, fore: foreR, pose: flagPose)
        out.mirrored = out.parts.map { ($0.name, $0.colour, mirrored($0.mesh)) }
        for action in Action.allCases {
            guard let ref = action.holds, out.forearms || !action.bends else { continue }
            // (A middle version holds the far one too: a dozen triangles.)
            let light = out.parts.reduce(0) { $0 + $1.mesh.indices.count / 3 } < 400
            guard let thing = (light ? ModelLibrary.model(ref, .far) : nil) ?? ModelLibrary.model(ref) else { continue }
            out.held[action] = held(thing, by: m, arm: armR, fore: foreR, pose: action.holding, height: out.height)
        }
        return out
    }

    /// What an arm's corners say of it (`Arm`), its wrist and the flat of its palm measured on the model.
    private static func arm(_ arm: ModelLibrary.Part, _ fore: ModelLibrary.Part?, drop: Float, middle: Float) -> Arm? {
        guard let fore, drop > 0 else { return Arm(half: abs(arm.pivot.x), drop: 0, wrist: 0, height: arm.pivot.y, middle: middle) }
        let down = fore.pieces.flatMap { $0.mesh.positions.map(\.y) }.min() ?? -0.35
        // The wrist: the hand's top (its cuff's a little up the sleeve), or two thirds of the way to the fingertips.
        let hand = fore.pieces.filter { $0.material.hasPrefix("skin-hand") }.flatMap { $0.mesh.positions.map(\.y) }.max()
        guard var out = Arm(half: abs(arm.pivot.x), drop: drop, wrist: hand.map { 0.015 - $0 } ?? -0.62 * down, height: arm.pivot.y, middle: middle)
        else { return nil }
        // How far towards the other hand it reaches: found by clapping it, so that nothing of it goes past the middle
        // (a thick coat's cuffs press together a little behind it).
        let side: Float = arm.pivot.x < 0 ? -1 : 1, down0 = arm.pivot.y - fore.pivot.y
        let points = fore.pieces.flatMap(\.mesh.positions).map { $0 + SIMD3(fore.pivot.x - side * out.side, -down0, fore.pivot.z - arm.pivot.z) }
            .filter { $0.y < -(out.upper + out.fore) - 0.03 }
        for raise: Float in [1, 0, 1] {
            let shy = points.map { out.side + side * clap($0, arm: out, side: side, hand: true, gap: 0, raise: raise).x }.min() ?? 0
            if shy < -0.001 { out.palm = min(out.palm + UInt32((-shy / Arm.palmStep).rounded(.up)), 15) }
        }
        return out
    }

    /// Where a corner of the body's clothes is on crowd-prints.png's square for a top or for trousers, straight from the front:
    /// across (1–511) and down (0–255 on a top, 256–511 on trousers), or nil on anything else. `legs`: the shins' middles.
    static func clothes(_ material: String, _ p: SIMD3<Float>, neck: Float, legs: [Float]) -> SIMD2<UInt32>? {
        let up = p.y / max(neck, 0.01), wide = 0.48 * neck / 1.53
        var u = 0.5 + p.x / wide, v: Float, from: Float = 0
        switch material {
        case "clothes", "clothes-stripe":
            v = (1 - up) / 0.42
            if v > 1.02 { v = 0.9 }   // (a long coat's skirts, a dress's: under the hem there's none)
        case "clothes-shins" where legs.count == 2:
            let right = p.x > 0
            u = 0.5 + (p.x - legs[right ? 1 : 0]) / wide + (right ? 0.18 : -0.18)
            fallthrough
        case "clothes-legs":
            v = (0.62 - up) / 0.61
            from = 256
        default: return nil
        }
        return SIMD2(UInt32((min(max(u, 0), 1) * 510 + 1).rounded()), UInt32((min(max(v, 0), 1) * 255 + from).rounded()))
    }
    /// The bit of a copy's phase that says there's a print on their top; which one is in the three bits round it.
    static let printed = 4

    /// Something held upright in the right hand (its grip at its origin) with the arm in `pose`, as part of that forearm: each
    /// corner where it is with the arm hanging at rest, so that the shader's pose brings it upright into the hand and it moves
    /// as the arm does. On a far version, whose arm doesn't bend, it's where a hand would be. Nil if it's out of the numbers' reach.
    private static func held(_ thing: ModelLibrary.Model, by m: ModelLibrary.Model, arm: ModelLibrary.Part, fore: ModelLibrary.Part?,
                             pose: SIMD4<Float>, height: Float) -> [(name: String, colour: SIMD3<Float>, mesh: MeshData)]? {
        // (On a far version, no higher than the numbers reach: a tall man's umbrella.)
        let top = thing.parts.flatMap { part in part.pieces.flatMap { $0.mesh.positions.map { $0.y + part.pivot.y } } }.max() ?? 0
        let grip = fore != nil ? hand(of: m, arm: arm, fore: fore, pose: pose) : SIMD3(arm.pivot.x, min(0.76 * height, 2.06 - top), -0.24)
        let drop = fore.map { max(arm.pivot.y - $0.pivot.y, 0) } ?? 0, elbow = SIMD3<Float>(0, -drop, 0)
        guard let limb = Arm(half: abs(arm.pivot.x), drop: drop, wrist: drop, height: arm.pivot.y, middle: arm.pivot.y) else { return nil }
        let packed = limb.number(part: fore == nil ? 4 : 5)
        // The pose undone: out, forward and in at the shoulder, then the elbow's bend.
        func rest(_ v: SIMD3<Float>) -> SIMD3<Float> { rotY(rotX(rotZ(v, -pose.x), -pose.y), -pose.z) }
        func straight(_ v: SIMD3<Float>) -> SIMD3<Float> { fore == nil ? v : rotX(v, -pose.w) }
        var out: [(name: String, colour: SIMD3<Float>, mesh: MeshData)] = []
        for part in thing.parts {
            for piece in part.pieces where piece.glow == 0 {
                var mesh = MeshData()
                mesh.indices = piece.mesh.indices
                mesh.colors = piece.mesh.colors
                let normals = piece.mesh.normals.count == piece.mesh.positions.count ? piece.mesh.normals : smoothNormals(piece.mesh)
                for k in piece.mesh.positions.indices {
                    // From the shoulder, which the shader has on the body's middle front to back.
                    let d = rest(grip + part.pivot + piece.mesh.positions[k] - arm.pivot)
                    let p = elbow + straight(d - elbow) + SIMD3(arm.pivot.x, arm.pivot.y, 0)
                    guard let q = quantise(p) else { return nil }
                    mesh.positions.append(p + SIMD3(0, 0, arm.pivot.z))
                    mesh.uvs.append(SIMD2(0, pack(packed)))
                    mesh.normals.append(SIMD3(Float(q.x << 12 | q.y), Float(q.z << 12 | limb.height),
                                              Float(octahedral(straight(rest(simd_normalize(normals[k])))))))
                }
                out.append((piece.tint ?? piece.material, piece.tint == nil ? .one : piece.colour, mesh))
            }
        }
        return out
    }

    /// A piece of a person made ready for the shader, left for right: its corners and their packed numbers (where they rest,
    /// which arm they're on, the way they face), its triangles wound the other way so they still face out.
    static func mirrored(_ m: MeshData) -> MeshData {
        var out = m
        for k in m.positions.indices {
            out.positions[k].x = -m.positions[k].x
            let n = m.normals[k]
            let xy = UInt32(n.x), o = UInt32(n.z)
            out.normals[k] = SIMD3(Float(min(4096 - (xy >> 12), 4095) << 12 | (xy & 4095)), n.y, Float((4095 - (o >> 12)) << 12 | (o & 4095)))
            // Left arm (2, 3) for right (4, 5).
            let q = unpack(m.uvs[k].y), part = q & 7
            let other = part < 2 || part > 5 ? part : (part < 4 ? part + 2 : part - 2)
            out.uvs[k].y = pack((q & ~7) | other)
        }
        for t in stride(from: 0, to: m.indices.count - 2, by: 3) { out.indices.swapAt(t + 1, t + 2) }
        return out
    }

    /// Where the right hand is with the arm in `pose`, in the model's frame (a flag's pole goes through it): about 70%
    /// of the way from the elbow to the fingertips, or 85% down an arm that doesn't bend.
    static func hand(of m: ModelLibrary.Model, arm: ModelLibrary.Part, fore: ModelLibrary.Part?, pose: SIMD4<Float>) -> SIMD3<Float> {
        var d: SIMD3<Float>
        if let fore {
            let reach = fore.pieces.flatMap(\.mesh.positions).map { simd_length($0) }.max() ?? 0.35
            let e = SIMD3<Float>(0, -(arm.pivot.y - fore.pivot.y), 0)
            d = e + rotX(SIMD3(0, -0.7 * reach, 0), pose.w)
        } else {
            let reach = arm.pieces.flatMap(\.mesh.positions).map { simd_length($0) }.max() ?? 0.7
            d = SIMD3(0, -0.85 * reach, 0)
        }
        return arm.pivot + shoulder(d, pose, side: 1)
    }

    static func rotX(_ v: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        let c = cos(a), s = sin(a)
        return SIMD3(v.x, v.y * c - v.z * s, v.y * s + v.z * c)
    }
    static func rotY(_ v: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        let c = cos(a), s = sin(a)
        return SIMD3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c)
    }
    static func rotZ(_ v: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        let c = cos(a), s = sin(a)
        return SIMD3(v.x * c - v.y * s, v.x * s + v.y * c, v.z)
    }

    /// An arm's point `d` (from its shoulder) turned by `pose` at the shoulder: in about its own length, forward, out.
    static func shoulder(_ d: SIMD3<Float>, _ pose: SIMD4<Float>, side: Float) -> SIMD3<Float> {
        rotZ(rotX(rotY(d, side * pose.z), pose.y), side * pose.x)
    }

    /// Normals for a mesh that has none: each corner's the area-weighted normals of the faces round its position.
    static func smoothNormals(_ m: MeshData) -> [SIMD3<Float>] {
        var sum = [SIMD3<Int32>: SIMD3<Float>]()
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>(p * 2000, rounding: .toNearestOrEven) }
        for t in stride(from: 0, to: m.indices.count - 2, by: 3) {
            let a = m.positions[Int(m.indices[t])], b = m.positions[Int(m.indices[t + 1])], c = m.positions[Int(m.indices[t + 2])]
            let n = simd_cross(b - a, c - a)
            for p in [a, b, c] { sum[key(p), default: .zero] += n }
        }
        return m.positions.map { p in
            let n = sum[key(p)] ?? SIMD3(0, 1, 0)
            return simd_length(n) > 1e-9 ? simd_normalize(n) : SIMD3(0, 1, 0)
        }
    }

    // MARK: Putting a copy in

    /// A copy of `person` standing at `p`, facing `yaw`, `scale` its size, each part in its tint's colour from `tints`
    /// (or its own), into `mesh` (a chunk's moving mesh). Returns the copy's transform, its facing and size as the
    /// shader has them.
    @discardableResult
    static func put(_ person: Person, into mesh: inout MeshData, at p: SIMD3<Float>, yaw: Float, scale: Float, tints: [String: SIMD3<Float>],
                    phase: Int, action: Action, face: Int, nearest: Bool = false, mirrored: Bool = false) -> simd_float4x4 {
        let (y, s) = placed(yaw: yaw, scale: scale)
        let t = simd_float4x4.place(p, yaw: y, scale: s)
        let st = stamp(phase: phase, yaw: y, action: action, scale: s, face: face, nearest: nearest)
        for part in (mirrored ? person.mirrored : person.parts) + (person.held[action] ?? []) {
            let first = mesh.uvs.count, tint = tints[part.name] ?? part.colour
            mesh.appendPerson(part.mesh, t, tint: tint, stamp: st)
            let cover = part.name.hasPrefix("skin-forearm") || part.name.hasPrefix("clothes-shins")
            if part.name.hasPrefix("skin-hand") || cover && tints["skin"].map({ simd_distance($0, tint) < 1e-3 }) == true { bared(&mesh, from: first) }
        }
        return t
    }

    // MARK: The shader

    /// The shader's helpers (`WorldShaders.animate`'s declaration).
    static let shaderDecl = """
    inline float3 bkRotX(float3 v, float a) { float c = cos(a), s = sin(a); return float3(v.x, v.y * c - v.z * s, v.y * s + v.z * c); }
    inline float3 bkRotY(float3 v, float a) { float c = cos(a), s = sin(a); return float3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c); }
    inline float3 bkRotZ(float3 v, float a) { float c = cos(a), s = sin(a); return float3(v.x * c - v.y * s, v.x * s + v.y * c, v.z); }
    inline float3 bkSwing(float3 v, float3 to) {
        float3 c = float3(-to.z, 0.0, to.x);   // (down, across it)
        return v + cross(c, v) + cross(c, cross(c, v)) / max(1.0 - to.y, 0.02);
    }
    inline float3 bkOct(float2 e) {
        float2 f = e * 2.0 - 1.0;
        float3 n = float3(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
        float k = saturate(-n.z);
        n.x += n.x >= 0.0 ? -k : k;
        n.y += n.y >= 0.0 ? -k : k;
        return normalize(n);
    }
    \(skinFacing)
    """

    /// The way bare skin is lit from, in its owner's frame (they face -z), for a corner that faces `n`: mostly the way they
    /// face, wherever the skin is. A face, a neck, a forearm and a hand are few triangles each: lit by their own
    /// corners, a hand in the sun would be orange beside a face in the shade, and light would turn on a face in
    /// hard-edged patches.
    static let skinFacing = "inline float3 bkSkinFacing(float3 n) { n.y += 1.2; n.z -= 4.2; return normalize(n); }"
    /// How much of the sun bare skin that faces it by `d` (their normals' dot) takes: it comes in from the far side on, slowly, with no edge
    /// where the sun only grazes a cheek. How much of the light in the shade it's given back (`wSunCol.w`), as slowly: less than the world's
    /// faces, as nobody's own shadow is laid on them. The light on it (evened towards its own grey: a warm sun on a
    /// warm skin comes out orange) and the lit skin, a little less strong than the picture's finish would have it.
    static let skinLight = """
    inline float bkSkinSun(float d) { float x = saturate(d * 0.5 + 0.5); return x * sqrt(x); }
    inline float bkSkinShade(float d) { return 0.22 * (1.0 - smoothstep(-0.9, 0.3, d)); }
    inline float3 bkSkinLight(float3 l) { return mix(l, float3(\(WorldShaders.grey("l"))), 0.6); }
    inline float3 bkSkinTone(float3 c) { return mix(c, float3(\(WorldShaders.grey("c"))), 0.2); }
    """

    /// Part 7 is a bare forearm or hand, of the arm on its side of the body.
    static let bare: UInt32 = 7
    /// A copy's corners from `first` on that are bare skin whatever they're made of: the arms, hands and shins of someone in
    /// short sleeves or shorts (a long sleeve or trousers colour them otherwise).
    private static func bared(_ mesh: inout MeshData, from first: Int) {
        for k in first..<mesh.uvs.count {
            let q = unpack(mesh.uvs[k].y), part = q & 7
            if part == 3 || part == 5 { mesh.uvs[k].y = pack((q & ~7) | bare) } else if part == 0 { mesh.uvs[k].y = pack(1 << 12) }
            // (An upper arm's part has no number to spare: its normal's is negative.)
            if part == 2 || part == 4 { mesh.normals[k].z = min(-mesh.normals[k].z, -0.5) }
        }
    }

    /// Where a grown-up leaning on a barrier bows from.
    private static let hipHeight: Float = 0.94

    private static func f3(_ v: SIMD3<Float>) -> String { "float3(\(v.x), \(v.y), \(v.z))" }
    private static func f4(_ v: SIMD4<Float>) -> String { "float4(\(v.x), \(v.y), \(v.z), \(v.w))" }

    /// Where pointing goes in the shader, and what it is: left out on Smooth, where nobody points (`RouteDressing.crowdAction`).
    static let pointsMark = "/* points */"
    static let points = """
    } else if (act == 15u || act == 13u) {
                // The arm goes out to the riders while they come, stays with them, and drops once they're by.
                bool right = act == 15u;
                float4 out4 = \(f4(pointed));
                out4.y -= clamp(0.8 * (right ? look : -look), -\(pointReach.x), \(pointReach.y));
                out4.w += 0.05 * breath;
                float lift = smoothstep(0.04, 0.3, near) * (1.0 - smoothstep(1.35, 1.95, abs(look))) * (0.12 + 0.88 * burst);
                if (right) { armR = mix(armR, out4, lift); } else { armL = mix(armL, out4, lift); }
    """

    /// The shader's part for one corner of a person (kind -1), with `fl` (its texture coordinates), `wp` (where it
    /// stands at rest) and `t` (the clock) in hand. Keep the numbers as `make` and `stamp` write them.
    static let shaderBody = """
    {
        uint cu = uint(fl.x);
        uint q = uint((fl.y + 1.0) * 16777216.0 + 0.5);
        float3 pk = _geometry.normal;
        uint pxy = uint(pk.x), pzw = uint(pk.y), pn = uint(abs(pk.z));
        float3 p = float3(float(pxy >> 12) * 0.0005 - 1.024, float(pxy & 4095u) * 0.00075 - 1.0, float(pzw >> 12) * 0.0005 - 1.024);
        float pw = float(pzw & 4095u) * 0.0005;
        float3 n = bkOct(float2(float(pn >> 12), float(pn & 4095u)) / 4095.0);
        uint part = q & 7u;
        bool bkSkin = part == \(bare)u || pk.z < 0.0;
        if (part == \(bare)u) { part = p.x < 0.0 ? 3u : 5u; }
        float qa = float((q >> 3) & 511u), qb = float((q >> 12) & 511u);
        // An arm's shoulder and elbow in millimetres, and what a clap needs of it (`CrowdRig.Arm`).
        float middle = 0.0, fore = 0.0, inner = 0.0;
        if (part >= 2u && part < 6u) {
            qa = float((q >> 3) & 127u) * 4.0;
            qb = float((q >> 10) & 127u) * 4.0;
            uint hw = pzw & 4095u;
            middle = float(hw >> 3) * 0.004;
            pw = middle + (float(hw & 7u) - 4.0) * 0.008;
            fore = qb * 0.001 * (\(f4(Arm.ratios)))[(q >> 17) & 3u];
            inner = \(Arm.palmFrom) + float((q >> 19) & 15u) * \(Arm.palmStep);
        }
        float raise = 0.0, gap = 0.0;
        float pr = float(cu & 63u) / 64.0;
        float yaw = float((cu >> 6) & 127u) * (6.2831853 / 128.0);
        uint act = (cu >> 13) & 15u;
        float sc = 0.85 + float((cu >> 17) & 15u) * 0.02;
        uint face = (cu >> 21) & 3u;
        // The model's frame in the world's: x its right, z its back (it faces -z).
        float3 ax = float3(cos(yaw), 0.0, -sin(yaw)), az = float3(sin(yaw), 0.0, cos(yaw));
        float3 origin = wp - sc * (ax * p.x + float3(0.0, p.y, 0.0) + az * p.z);
        // Cull by camera distance, but react to the actual passing rider.
        // (In the sun's own pass, which draws the shadows, the view is the sun's: the camera's place is with the numbers every
        // frame sets, so that a shadow does what its owner does.)
        bool sunPass = scn_frame.projectionTransform[3][3] > 0.5;
        float2 cam = sunPass ? (\(WorldShaders.dynRead(WorldShaders.coverTexel))).xy : scn_frame.inverseViewTransform[3].xz;
        float rangeM = distance(cam, origin.xz);
        float3 q3 = p, nn = n;
        // Someone the ride draws in their most detailed version just now (`CrowdLevels`): this, their ordinary one, folds away.
        if ((cu >> 23) == 0u) {
            for (int i = 0; i < 4; i++) {
                if (wHiders[i].z > 0.5 && distance(wHiders[i].xy, origin.xz) < 0.1) { _geometry.position.xyz = float3(origin.x, origin.y - 500.0, origin.z); }
            }
        }
        // Fade into the mesh's standing pose before bypassing animation.
        // Keep the flag hand locked to its pole, and umbrellas up, even on the horizon.
        if (rangeM < 82.0 || act == 8u || act == 12u) {
            float motion = act == 8u || act == 12u ? 1.0 : 1.0 - smoothstep(54.0, 82.0, rangeM);
            float r1 = fract(pr * 7.37 + 0.13), r2 = fract(pr * 3.19 + 0.71), r3 = fract(pr * 11.3 + 0.37);
            // A stable choice per spectator. When alone both slots follow the player.
            float2 target = pr < 0.42 ? wWind.zw : (pr < 0.71 ? wField.xy : wField.zw);
            float2 to = target - origin.xz;
            float near = 1.0 - smoothstep(8.0, 70.0, length(to));
            float look = atan2(dot(to, ax.xz) + (r2 - 0.5) * 0.65, -dot(to, az.xz));
            float tt = t + pr * 37.0;
            float excite = smoothstep(0.18 + 0.25 * r1, 0.62 + 0.27 * r1, near);
            // Bursts with real rests between them. The slow breath also
            // modulates the wrist rhythm so the beats don't loop in lockstep.
            float breath = sin(tt * (1.25 + 0.56 * r1));
            float burst = smoothstep(-0.86, -0.14, sin(tt * (1.09 + 0.62 * r3) + r2 * 5.0));
            float effort = excite * burst;
            float shift = sin(tt * (0.68 + 0.38 * r2) + breath * 0.25);
            float sway = (r1 - 0.5) * 0.034 + shift * (0.009 + 0.012 * r3);
            // Their weight goes from one leg to the other: the hips move out over it, the shoulders hardly, the feet stay.
            float hipShift = shift * (0.012 + 0.014 * r1);
            float bounce = 0.0, jump = 0.0;
            float bow = 0.0;
            float pitch = 0.006 * breath - excite * (0.013 + 0.025 * r1);
            float gesture = 0.0;
            // Loose arms, each person's a little their own: out from the sides, the elbows bent, the hands forward.
            float4 armL = \(f4(relaxed)) + float4(0.05 * r1, 0.06 * r3, 0.2 * r2, 0.17 * r2), armR = \(f4(relaxed)) + float4(0.05 * r1, 0.06 * r2, 0.2 * r3, 0.17 * r3);
            armL.x += sway * 1.5; armR.x -= sway * 1.5;
            armL.y += 0.035 * sin(tt * 0.9 + r3 * 3.0); armR.y += 0.035 * sin(tt * 0.9 + r3 * 3.0 + 1.4);
            if (act == 1u) {
                armL = \(f4(hips)); armR = armL;
            } else if (act == 2u) {
                // Two to three claps a second, each their own: the palms meet flat for a moment, part and meet again, and
                // rest together between bursts.
                float beat = 3.14159 * (tt * (2.15 + 0.7 * r2)) + 0.2 * breath;
                float open = max(0.0, abs(sin(beat)) * 1.12 - 0.12);
                gesture = open * effort;
                gap = open * (\(clapParts.x) + \(clapParts.y) * r3) * smoothstep(0.1, 0.45, effort);
                raise = smoothstep(0.0, 0.7, excite) * (0.8 + 0.2 * burst);
                armL = \(f4(straightClap)) + float4(gap * 1.4, 0.0, 0.0, 0.0); armR = armL;
                bounce = 0.006 * effort * open;
            } else if (act == 3u) {
                armL = \(f4(foldedLeft)); armR = \(f4(foldedRight));
            } else if (act == 4u || act == 5u) {
                float beat = tt * (6.2 + 2.6 * r3) + 0.46 * breath;
                gesture = sin(beat) * effort;
                float4 w = \(f4(wave)) + float4(0.12 * sin(beat - 0.7), 0.07 * breath, 0.0, 0.42 * sin(beat)) * burst;
                float lift = excite * (0.19 + 0.81 * burst);
                if (act == 4u) { armR = mix(armR, w, lift); } else { armL = mix(armL, w, lift); }
                sway += (act == 4u ? -0.024 : 0.024) * lift;
            } else if (act == 6u || act == 7u) {
                float beat = tt * (4.5 + 2.0 * r1) + 0.35 * breath;
                float lead = sin(beat), lag = sin(beat - 0.42 - 0.66 * r2);
                gesture = lead * effort;
                float4 high = \(f4(cheering));
                // One arm leads and stays high while the other takes a rest.
                float lift = excite * (0.32 + 0.68 * burst);
                float follow = lift * (0.80 + 0.20 * r3);
                armL = mix(armL, high + float4(0.18 * lead, 0.0, 0.0, -0.20 * lead), r2 < 0.5 ? lift : follow);
                armR = mix(armR, high + float4(0.18 * lag, 0.0, 0.0, -0.20 * lag), r2 < 0.5 ? follow : lift);
                // Half way up, the fists are bent up in front of them, not out into the people either side.
                float midway = 4.0 * lift * (1.0 - lift);
                armL += float4(-0.35, 0.75, 0.0, 1.5) * midway; armR += float4(-0.35, 0.75, 0.0, 1.5) * midway;
                bounce = 0.023 * effort * max(-lead, 0.0);
                if (act == 7u) {
                    // A 0.34 s flight under gravity, bookended by a dip to
                    // push off and a softer one to absorb the landing.
                    float sec = fract(tt / (1.7 + r1)) * (1.7 + r1);
                    float air = saturate((sec - 0.23) / 0.34);
                    jump = 0.567 * air * (1.0 - air) * excite;
                    float bend = min(abs(sec - 0.15), abs(sec - 0.66));
                    bounce = 0.058 * excite * (1.0 - smoothstep(0.0, 0.10, bend));
                }
            } else if (act == 10u) {
                armL = \(f4(pocketed)) + float4(0.06 * r2, 0.0, 0.0, 0.08 * r3); armR = armL;
            } else if (act == 9u) {
                // Leaning on the rail: bowed from the hips, further as the riders come, each arm bent so that its hand
                // stays where it is on the rail (the two bones' angles to a point in front of the shoulder).
                bow = (0.13 + 0.09 * r3 + 0.1 * excite + 0.006 * breath) * motion;
                float bone = qb * 0.001, over = pw - \(hipHeight);
                float3 sh = float3(0.0, \(hipHeight) + over * cos(bow), -over * sin(bow));
                float3 v = bkRotX(float3(0.0, \(railUp) / sc, -\(railOut) / sc) - sh, bow);
                float reach = clamp(length(v), 0.2 * bone, 1.96 * bone);
                float upper = atan2(-v.z, -v.y) - acos(clamp(0.5 * reach / max(bone, 0.01), -1.0, 1.0));
                float bend = 3.14159 - acos(clamp(1.0 - 0.5 * reach * reach / max(bone * bone, 0.0001), -1.0, 1.0));
                armL = float4(0.1, upper, 0.1, bend); armR = armL;
                sway *= 0.2; hipShift *= 0.6;
            } else if (act == 11u) {
                // The phone comes up as they come, and follows them past.
                armR = mix(armR, \(f4(filming)), 0.35 + 0.65 * smoothstep(0.02, 0.3, near));
                sway *= 0.4; hipShift *= 0.5;
            \(pointsMark)
            } else if (act == 12u) {
                armR = \(f4(sheltered));
                sway = 0.0; pitch = 0.0;
            } else if (act == 8u) {
                armR = \(f4(flagPose));
                sway = 0.0; pitch = 0.0; hipShift = 0.0;
            }
            // The head, and the shoulders a little, turn to follow the riders as they come and go; away from them, the eyes
            // wander. Cheering, the chin comes up.
            float idle = 0.35 * sin(tt * 0.23 + r3 * 6.0) + 0.15 * sin(tt * 0.61 + r1 * 6.0);
            float follow = clamp(look, -1.3, 1.3) * (1.0 - smoothstep(1.7, 2.4, abs(look)));
            float turn = mix(idle, follow, smoothstep(0.05, 0.4, near)) * motion;
            // The feet and flags stay aligned to the road. Vary the shoulders.
            float twist = act == 8u || act == 9u || act == 12u ? 0.0 : turn * (act == 11u ? 0.5 : 0.22) + (r3 - 0.5) * 0.28 * motion;
            float headYaw = turn * (act == 9u ? 0.85 : 0.58 + 0.19 * r3);
            float nod = 0.044 * sin(tt * 0.47 + r2 * 6.0) + 0.036 * gesture
                      + (act == 6u || act == 7u ? 0.11 * effort : 0.0) + 0.75 * bow;
            float tilt = 0.05 * sin(tt * 0.31 + r3 * 4.0);
            if (part == 1u) {
                nod *= motion;
                tilt *= motion;
                float3 nk = float3(0.0, pw, 0.0);
                q3 = nk + bkRotY(bkRotX(bkRotZ(p - nk, tilt), nod), -headYaw);
                nn = bkRotY(bkRotX(bkRotZ(n, tilt), nod), -headYaw);
            } else if (part >= 2u && part < 6u) {
                float side = part <= 3u ? -1.0 : 1.0;
                float4 a = (part <= 3u ? armL : armR) * motion;
                float3 sh = float3(side * qa * 0.001, pw, 0.0);
                float3 d = p - sh;
                // The elbow is one ring of corners on both halves of the arm: it's lit halfway between them, so no edge shows as it bends.
                float joint = qb > 0.5 ? 0.5 - 0.5 * smoothstep(0.0, 0.1, abs(d.y + qb * 0.001)) : 0.0;
                if (act == 2u && qb > 0.5) {
                    // Clapping (`CrowdRig.clap`): the wrist to where the palms are `gap` apart on the body's middle, the elbow
                    // where the two bones reach it, the hand with its palm to the other's.
                    float u = qb * 0.001;
                    float3 aim = mix(\(f3(clapWaits)), \(f3(claps)), raise);
                    float3 wrist = float3(side * (inner + 0.5 * gap), middle - aim.x * u, -aim.y * u) - sh;
                    wrist = mix(float3(0.0, -(u + fore), 0.0), wrist, motion);
                    float l = clamp(length(wrist), 0.2 * u, 0.999 * (u + fore));
                    float3 dir = normalize(wrist), pole = normalize(float3(side * 0.55, -0.6, 0.6));
                    float3 bend = normalize(pole - dir * dot(pole, dir));
                    float c = clamp((u * u + l * l - fore * fore) / (2.0 * u * l), -1.0, 1.0);
                    float3 elbow = (dir * c + bend * sqrt(1.0 - c * c)) * u;
                    if (part == 3u || part == 5u) {
                        float3 along = normalize(wrist - elbow);
                        float tip = aim.z * motion;
                        float k = 1.0 - smoothstep(-0.03, 0.03, d.y + u + fore);
                        d = mix(elbow + bkSwing(d + float3(0.0, u, 0.0), along), wrist + bkRotX(d + float3(0.0, u + fore, 0.0), tip), k);
                        nn = normalize(mix(mix(bkSwing(nn, along), bkSwing(nn, elbow / u), joint), bkRotX(nn, tip), k));
                    } else {
                        d = bkSwing(d, elbow / u);
                        nn = normalize(mix(bkSwing(nn, elbow / u), bkSwing(nn, normalize(wrist - elbow)), joint));
                    }
                    a = float4(0.0);
                } else if (part == 3u || part == 5u) {
                    float3 el = float3(0.0, -qb * 0.001, 0.0);
                    d = el + bkRotX(d - el, a.w);
                    nn = bkRotX(nn, a.w * (1.0 - joint));
                } else {
                    nn = bkRotX(nn, a.w * joint);
                }
                d = bkRotZ(bkRotX(bkRotY(d, side * a.z), a.y), side * a.x);
                nn = bkRotZ(bkRotX(bkRotY(nn, side * a.z), a.y), side * a.x);
                q3 = sh + d;
            }
            // Let builds vary independently of height. Apply after the arm
            // rotations so hands still meet in a clap. Leave flag grips alone.
            if (act != 8u && act != 9u && act != 12u && part != 1u && part != 6u) {
                float build = (r1 * 0.16 - 0.05) * motion;
                q3.xz *= float2(1.0 + build, 1.0 + build * 0.78);
            }
            // The knees give a little with a bounce; above the hips the body turns with the head; the whole person sways and
            // leans about the feet, and now and then leaves the ground.
            // Give at the knees, with the shins travelling forwards as
            // the hips drop. Keep the top of the body rigid above the waist.
            float knee = smoothstep(0.08, 0.42, p.y) * (1.0 - smoothstep(0.46, 0.78, p.y));
            q3.z -= bounce * motion * knee * 0.85;
            q3.y -= bounce * motion * smoothstep(0.05, 0.61, p.y);
            // (The arms and head go with the shoulders.)
            float at = part == 0u ? p.y / max(pw, 0.1) : 1.0;
            q3.x += hipShift * motion * smoothstep(0.03, 0.55, at) * (1.0 - 0.8 * smoothstep(0.62, 0.97, at));
            if (bow > 0.0) {
                float3 hp = float3(0.0, \(hipHeight), 0.0);
                float b = bow * (part == 0u ? smoothstep(0.84, 1.06, p.y) : 1.0);
                q3 = hp + bkRotX(q3 - hp, -b);
                nn = bkRotX(nn, -b);
            }
            float tw = part == 0u ? smoothstep(0.5 * pw, 0.95 * pw, p.y) : 1.0;
            q3 = bkRotY(q3, -twist * tw);
            nn = bkRotY(nn, -twist * tw);
            // Plant heels and toes while the hips move. Only a jump lifts the soles.
            sway *= motion;
            pitch *= motion;
            float planted = smoothstep(0.04, 0.38, p.y);
            q3 = mix(q3, bkRotZ(bkRotX(q3, pitch), sway), planted);
            nn = bkRotZ(bkRotX(nn, pitch), sway);
            q3.y += jump * motion;
        }
        float3 dl = q3 - p;
        _geometry.position.xyz += sc * (ax * dl.x + float3(0.0, dl.y, 0.0) + az * dl.z);
        // What throws the shadow stands a little further from the sun than what's lit, the head by most of itself: the hard-edged
        // shadow of their own nose and hair split a face down the middle. It falls on the ground, and on whoever's behind, the same.
        if (sunPass) {
            float4 seen = scn_node.modelViewTransform * float4(_geometry.position.xyz, 1.0);
            seen.z -= (part == 1u || part == 6u ? 0.65 : 0.4) * smoothstep(0.05, 0.6, p.y);
            _geometry.position.xyz = (scn_node.inverseModelViewTransform * seen).xyz;
        }
        // Bare skin: an arm's says so in its part, a head's has a place on the face picture, a neck's or a leg's no print.
        bkSkin = bkSkin || ((part == 1u || part == 6u) && qa + qb > 0.5) || (part == 0u && qa < 0.5 && qb > 0.5);
        if (bkSkin) {
            nn = bkSkinFacing(nn);
            out.bkFace = float2(-1.0, 0.25);
        }
        _geometry.normal = normalize(ax * nn.x + float3(0.0, nn.y, 0.0) + az * nn.z);
        if ((part == 1u || part == 6u) && qa + qb > 0.5) {
            // The same picture sits a little wider or longer on each: eyes closer or further apart, a longer or a shorter face.
            float2 fit = 1.0 + 0.13 * (fract(pr * float2(5.13, 9.71) + float2(0.27, 0.61)) - 0.5);
            float2 at = clamp((float2(qa, qb) / 511.0 - 0.5) * fit + 0.5, 0.004, 0.996);
            out.bkFace = (float2(float(face & 1u), float(face >> 1)) + at) * float2(0.5, 0.25);
        } else if (part == 0u && qa > 0.5) {
            // Their clothes: a plain top (square 0) or a print (1 to 8), and trousers of three kinds (9 to 11).
            bool low = qb > 255.5;
            uint print = (cu & 4u) == 0u ? 0u : 1u + (cu & 3u) + ((cu >> 1) & 4u);
            uint square = low ? 9u + (cu >> 3) % 3u : print;
            float2 at = clamp(float2((qa - 1.0) / 510.0, (low ? qb - 256.0 : qb) / 255.0), 0.02, 0.98);
            out.bkFace = (float2(float(square & 3u), float(square >> 2)) + at) * float2(0.25, 0.125) + float2(0.0, 0.5);
        }
    }
    """
}

extension RetroTextures {
    /// The crowd's faces (Base/textures/faces.png, Tools/textures/make_faces.py): four faces, each laid over a person's
    /// own skin by the crowd's shader (`WorldShaders`, `bkFace`), with their mipmaps, so they stay steady far off. Nil
    /// where the picture isn't in the app. Under them, what's on their clothes (crowd-prints.png, make_crowd_prints.py): one
    /// picture for the two, so a person takes one sample whatever they show.
    nonisolated(unsafe) static let faces: MTLTexture? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let halves = ["faces", "crowd-prints"].compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "png", subdirectory: BaseFolder.textures).flatMap {
                try? MTKTextureLoader(device: device).newTexture(URL: $0, options: [.SRGB: true, .textureUsage: MTLTextureUsage.shaderRead.rawValue])
            }
        }
        guard halves.count == 2, halves[0].width == halves[1].width, halves[0].height == halves[1].height, halves[0].pixelFormat == halves[1].pixelFormat
        else { return nil }
        let (w, h) = (halves[0].width, halves[0].height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: halves[0].pixelFormat, width: w, height: 2 * h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .private
        guard let whole = device.makeTexture(descriptor: d), let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return nil }
        for (i, half) in halves.enumerated() {
            blit.copy(from: half, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                      to: whole, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: i * h, z: 0))
        }
        blit.generateMipmaps(for: whole)
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        return whole
    }()
}

/// Keep each side of the bunch in a stable slot when two riders swap places.
/// All spectators share the same two targets, independent of crowd size.
struct CrowdFocus {
    private struct Pick {
        var slot = -1
        var cost = Float.infinity
        var point = SIMD2<Float>.zero
    }
    private var first = Pick(), second = Pick()
    private var previous = SIMD2(-1, -1)
    private var last: SIMD4<Float>?

    mutating func begin() {
        first = Pick()
        second = Pick()
    }

    mutating func consider(slot: Int, at p: SIMD3<Float>, player: SIMD3<Float>) {
        let delta = p - player
        guard abs(delta.y) < 5 else { return }
        let d = simd_length_squared(delta)
        guard d < 32 * 32 else { return }
        let cost = d * (slot == previous.x || slot == previous.y ? 0.60 : 1)
        guard cost < second.cost else { return }
        let candidate = Pick(slot: slot, cost: cost, point: SIMD2(p.x, p.z))
        if cost < first.cost { second = first; first = candidate } else { second = candidate }
    }

    mutating func targets(player: SIMD3<Float>, dt: Double) -> SIMD4<Float> {
        if second.slot >= 0, second.slot == previous.x || first.slot == previous.y {
            let tmp = first; first = second; second = tmp
        }
        previous = SIMD2(first.slot, second.slot)
        let a = first.slot < 0 ? SIMD2(player.x, player.z) : first.point
        let b = second.slot < 0 ? a : second.point
        var result = SIMD4(a.x, a.y, b.x, b.y)
        if let last, simd_distance_squared(last, result) < 80 * 80 {
            result = last + (result - last) * Float(1 - exp(-dt * 10))
        }
        last = result
        return result
    }
}
