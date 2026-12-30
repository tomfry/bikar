import Foundation

/// One phone's plausibility check on another rider (docs/protocol.md section 10): a position that jumps further than
/// their speed allows, or a speed that stays above anything their power could have brought them to.
///
/// The speed is held against a rider ridden alongside theirs with the same physics: on the same road with a little more
/// power than they claim, always in the best draft there is, from the speed they were first seen at. So speed carried
/// off a descent into a climb is theirs to keep, as it is on the road; the speed their power would hold on the climb
/// isn't the test. Strikes build with every second over and fade with every second under: ten flag the rider, and one
/// who rides on plausibly is cleared again.
public struct RiderCheck: Sendable {
    /// Left out of the standings.
    public private(set) var flagged = false
    private var last: (progress: Double, power: Double, at: Double)?
    /// The fastest they could be going by now, m/s.
    private var ceiling = 0.0
    private var strikes = 0.0

    static let flagsAt = 10.0
    static let clearsAt = 5.0
    static let most = 20.0
    /// How far over the ceiling still passes, m/s: rounding, and power sent as a three-second average.
    static let margin = 1.5
    /// Seconds without word after which the ceiling starts again from the speed they come back at.
    static let gap = 6.0

    public init() {}

    /// They're stopped or in the pen: nothing to check, and the ride starts afresh when they set off.
    public mutating func rest() { last = nil }

    /// A state of theirs, at `at` (seconds, any steady clock). `grade` is the road's gradient that many metres behind
    /// them.
    public mutating func note(progress: Double, speed: Double, power: Double, mass: Double, mode: RideMode, at: Double, grade: (Double) -> Double) {
        guard let last else {
            self.last = (progress, power, at)
            ceiling = speed
            return
        }
        let dt = at - last.at
        guard dt > 0.4 else { return }
        self.last = (progress, power, at)
        let banded = mode.keepsTogether
        let jump = progress - last.progress
        if jump > (speed * (banded ? 1.7 : 1.3) + 6) * dt + 40 || jump < -60 { strikes += 4 }
        if banded || dt > Self.gap {
            // A group ride's band moves riders along whatever their power.
            ceiling = speed
        } else {
            let steps = Int((dt / 0.25).rounded(.up)), h = dt / Double(steps)
            for i in 0..<steps {
                let back = jump.clamped(0, 200) * (1 - (Double(i) + 0.5) / Double(steps))
                // The easiest gradient near there: positions are a moment out.
                let g = min(grade(back), grade(back + 20), grade(back - 20))
                ceiling = Self.faster(ceiling, power: max(power, last.power, 30), grade: g, mass: mass, powerUps: mode.powerUps, dt: h)
            }
            if speed > ceiling + Self.margin { strikes += dt } else { strikes -= dt * 0.5 }
        }
        strikes = strikes.clamped(0, Self.most)
        if strikes > Self.flagsAt { flagged = true } else if strikes < Self.clearsAt { flagged = false }
    }

    /// A step of the rider ridden alongside: everything in their favour. Without `Physics.easing`, which slows a rider
    /// who eases off sooner (versions before it roll on for longer).
    private static func faster(_ v: Double, power: Double, grade: Double, mass: Double, powerUps: Bool, dt: Double) -> Double {
        // The best draft, tucked down a descent; with power-ups, twice the draft and more power, or 15 kg less.
        let draft = 1 - Drafting.maxSaving * (powerUps ? 2 : 1)
        let drag = draft * (grade < -2 ? 0.88 : 1)
        let mass = grade > 0 ? max(mass - (powerUps ? 17 : 2), 40) : mass + 2
        let drive = power * 1.15 * (powerUps ? 1.12 : 1) * Physics.drivetrain / max(v, 1)
        let net = drive - Physics.resistance(v: v, grade: grade, mass: mass, drag: drag)
        return (v + net / (mass + 1.5) * dt).clamped(0, Physics.maxSpeed)
    }
}

extension MapLap {
    /// No lap is quicker: the whole of it at the fastest a ride's proof may claim, as Bikar Server has it.
    public var quickestLap: Double { length / RideProof.maxSpeed }

    /// Whether a lap time on a map, by its name on the network (`LapMsg.map`), could have been ridden. A map this device
    /// hasn't got can't be told.
    public static func isRideable(_ time: Double, on map: String) -> Bool {
        guard let design = MapLibrary.find(map) ?? MapLibrary.design(wireName: map) else { return true }
        return time >= MapLap.of(design).quickestLap
    }
}

extension ScriptedTrace {
    /// Whether a recorded lap could have been ridden from the line: every 10 m reached no sooner than the physics' top
    /// speed allows (give or take one long step of the ride). A lap timed from part way round reaches its first
    /// kilometres in no time.
    public var isRideable: Bool {
        times.indices.allSatisfy { times[$0] + 3 >= Double($0) * step / Physics.maxSpeed }
    }
}
