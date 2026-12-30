import Foundation
import Observation
import BikarCore

/// A computer opponent. Rides the same course with the same physics as you, but its power follows
/// the course plan shaped by its specialty: climbers push harder uphill, rouleurs on the flat, and so on.
/// It has an anaerobic reserve (W′) that attacks and surges burn through, so it can crack; it drafts,
/// covers your attacks, hunts the segments it's good at, and leads out a teammate for the sprint.
@MainActor @Observable
public final class BotRider: Identifiable {
    public enum Mode: String, Sendable { case sittingIn, attacking, covering, cracked, leadingOut, sprinting, boosted }

    public let profile: BotProfile
    public nonisolated var id: String { profile.id }

    public var distance: Double = 0
    var speed: Double = 0
    private(set) var power: Double = 0
    private(set) var finishTime: Double?
    private(set) var isAttacking = false
    private(set) var mode: Mode = .sittingIn
    /// Anaerobic reserve, 0…1 of capacity.
    private(set) var reserve = 1.0
    private(set) var drafting = false
    let formationOffset: Double
    /// Lasting adjustment from past races against you (positive = they've raised their game).
    let form: Double

    /// Set when you took the other branch at a fork after this rider had gone the default way: it is riding
    /// back to the junction (drawn going the wrong way up the branch it took) until it gets there.
    @ObservationIgnored var wrongWay: (junction: Double, baseJunction: Double)?

    @ObservationIgnored private var attackUntil: Double = -1
    @ObservationIgnored private var paybackUntil: Double = -1
    @ObservationIgnored private var attackBoost = 1.0
    @ObservationIgnored private var coverUntil: Double = -1
    @ObservationIgnored private var leadOutUntil: Double = -1
    @ObservationIgnored private var leadOutDone = false
    @ObservationIgnored private var crackedUntilRecovered = false
    @ObservationIgnored private var boostUntil: Double = -1
    @ObservationIgnored private(set) var heldPowerUp: PowerUp?
    @ObservationIgnored private var nextAttackCheck: Double
    @ObservationIgnored private var nextCoverCheck: Double = 0
    @ObservationIgnored private let phase: Double
    @ObservationIgnored private(set) var trail: [Double]
    @ObservationIgnored private var trailIndex = -1
    @ObservationIgnored private var rng: SeededRNG
    @ObservationIgnored private var capacityJ: Double
    @ObservationIgnored private var reserveJ: Double

    init(profile: BotProfile, formationOffset: Double, courseLength: Double, seed: UInt64, form: Double = 0) {
        self.profile = profile
        self.formationOffset = formationOffset
        self.form = form
        self.trail = [Double](repeating: .nan, count: Int(courseLength / 10) + 2)
        var rng = SeededRNG(seed: seed)
        self.phase = Double.random(in: 0...(2 * .pi), using: &rng)
        self.nextAttackCheck = Double.random(in: 20...45, using: &rng)
        self.rng = rng
        // W′: sprinters and puncheurs carry the biggest matchbooks; diesels and time-trialists the smallest.
        let base: Double = switch profile.specialty {
        case .sprinter, .puncheur: 26_000
        case .breakaway, .climber: 22_000
        case .allRounder, .rouleur: 20_000
        case .diesel, .timeTrialist: 16_000
        }
        capacityJ = base
        reserveJ = base
    }

    /// Bot was at distance `d` at this race time. NaN if it hasn't got there.
    func timeAt(_ d: Double) -> Double {
        let i = Int(d / 10)
        guard i >= 0, i < trail.count else { return .nan }
        return trail[i]
    }

    func markTrail(raceTime: Double) {
        let i = min(Int(distance / 10), trail.count - 1)
        guard i > trailIndex else { return }
        for k in max(trailIndex + 1, 0)...i { trail[k] = raceTime }
        trailIndex = i
    }

    /// You went the other way at a fork. Riders already up the default branch turn round and ride back;
    /// riders past where the branches meet carry on; everyone's trail is remapped to the new road.
    func reroute(fork f: CourseFork, newLength: Double) {
        let delta = f.altLength - f.mainLength
        let rejoin = f.start + f.mainLength
        var resetFrom: Int?
        if distance > f.start && distance < rejoin {
            let past = distance - f.start
            distance = max(f.start - past, 0)
            wrongWay = (f.start, f.baseStart)
            resetFrom = Int(distance / 10)
        } else if distance >= rejoin {
            distance += delta
        }
        let old = trail
        var fresh = [Double](repeating: .nan, count: Int(newLength / 10) + 2)
        for i in fresh.indices {
            let x = Double(i) * 10
            let src: Double
            if x < f.start {
                src = x
            } else if x < f.start + f.altLength {
                src = f.start + (x - f.start) * f.mainLength / max(f.altLength, 1)
            } else {
                src = x - delta
            }
            let j = Int(src / 10)
            if j >= 0 && j < old.count { fresh[i] = old[j] }
        }
        if let r = resetFrom {
            for i in r..<fresh.count { fresh[i] = .nan }
            trailIndex = r - 1
        } else {
            trailIndex = fresh.lastIndex { !$0.isNaN } ?? -1
        }
        trail = fresh
    }

    func clearWrongWayIfBack() {
        if let ww = wrongWay, distance >= ww.junction { wrongWay = nil }
    }

    /// Picked up a power-up at a gate. Used on the next stretch that suits it.
    func give(_ p: PowerUp) { heldPowerUp = p }

    struct StepContext {
        let course: Course
        let ftp: Double
        let mass: Double
        let difficulty: Difficulty
        let raceTime: Double
        let userDistance: Double
        let finalSprint: Bool
        var riders: [RiderPosition] = []
        var userAttacking = false
        var segments: [RaceSegment] = []
        var teammateDistance: Double? = nil
    }

    /// Advances the bot. Returns true when it launches an attack this step.
    @discardableResult
    func step(_ dt: Double, _ c: StepContext) -> Bool {
        guard distance < c.course.totalLength else { speed = 0; power = 0; return false }
        var attacked = false
        let racing = finishTime == nil
        if racing {
            attacked = considerAttack(c)
            considerCover(c)
            considerLeadOut(c)
            power = targetPower(c)
            burn(power, c, dt)
        } else {
            power = c.ftp * 0.5
            mode = .sittingIn
        }
        let g = c.course.grade(at: distance)
        let drag = Drafting.drag(for: id, at: distance, among: c.riders)
        drafting = drag < 0.97
        speed = Physics.step(v: speed, power: power, grade: g, mass: c.mass, dt: dt, drag: drag)
        let before = distance
        distance = min(distance + speed * dt, c.course.totalLength)
        clearWrongWayIfBack()
        if racing {
            markTrail(raceTime: c.raceTime)
            if before < c.course.raceFinish && distance >= c.course.raceFinish {
                let over = (distance - c.course.raceFinish) / max(speed, 0.1)
                finishTime = c.raceTime - over
                isAttacking = false
                mode = .sittingIn
            }
        }
        return attacked
    }

    /// Critical power for this rider: what it can hold all day.
    private func cp(_ c: StepContext) -> Double { c.ftp * profile.strength * (1 + form) * c.difficulty.scale }

    private func burn(_ p: Double, _ c: StepContext, _ dt: Double) {
        let critical = cp(c)
        if p > critical {
            reserveJ -= (p - critical) * dt
        } else {
            reserveJ += (critical - p) * dt * 0.42
        }
        reserveJ = reserveJ.clamped(0, capacityJ)
        reserve = reserveJ / capacityJ
        if reserve < 0.06 && !crackedUntilRecovered {
            crackedUntilRecovered = true
            attackUntil = -1
            coverUntil = -1
            isAttacking = false
        }
        if crackedUntilRecovered && reserve > 0.4 { crackedUntilRecovered = false }
    }

    private func targetPower(_ c: StepContext) -> Double {
        let seg = c.course.segment(at: distance)
        let g = c.course.grade(at: distance)
        let raceLength = max(c.course.raceFinish - c.course.raceStart, 1)
        let progress = ((distance - c.course.raceStart) / raceLength).clamped(0, 1)
        let feature = c.course.feature(containing: distance)
        let toFinish = c.course.raceFinish - distance

        var f = 1.0
        switch profile.specialty {
        case .climber:
            if g >= 3 {
                f = 1.07 + min(0.05, (g - 3) * 0.012)
            } else if g <= 1 {
                f = 0.95
            } else {
                f = lerp(0.95, 1.07, (g - 1) / 2)
            }
        case .rouleur:
            if g <= 1.5 {
                f = 1.13
            } else if g >= 4 {
                f = 0.92
            } else {
                f = lerp(1.13, 0.92, (g - 1.5) / 2.5)
            }
        case .sprinter:
            if seg.targetPct >= 1.05 { f = 1.10 } else if g >= 4, (feature?.length ?? 0) > 1500 { f = 0.93 } else { f = 1.01 }
            if toFinish < 450 && toFinish > 0 { f *= 1.45 }
        case .puncheur:
            if g >= 3, let feat = feature, feat.length < 1300 { f = 1.12 } else if g >= 3 { f = 0.98 } else { f = 0.99 }
        case .allRounder:
            f = 1.0
        case .diesel:
            f = 0.93 + 0.14 * progress
        case .breakaway:
            f = 1.10 - 0.19 * progress
        case .timeTrialist:
            f = g <= 2 ? 1.09 : 0.96
        }

        // Segment hunting: the specialists dig in on the segments that are theirs.
        if let s = c.segments.first(where: { distance >= $0.start - 60 && distance < $0.end }) {
            switch (s.kind, profile.specialty) {
            case (.kom, .climber): f *= 1.04
            case (.kom, .puncheur) where s.length < 1300: f *= 1.05
            case (.sprint, .sprinter): f *= 1.07
            case (.sprint, .rouleur), (.sprint, .puncheur): f *= 1.03
            default: break
            }
        }

        // Everyone finds a little extra in the last few hundred metres.
        if c.finalSprint && toFinish < 400 && toFinish > 0 && profile.specialty != .sprinter { f *= 1.08 }

        // Gentle elastic so the race stays visible; Brutal bots don't wait for you.
        let gap = distance - c.userDistance
        if gap > 400 && c.difficulty != .brutal { f *= max(0.86, 1 - (gap - 400) / 4000) }
        if gap < -400 { f *= min(1.14, 1 + (-gap - 400) / 4000) }

        // Tactics: attacks, covering, lead-outs, power-ups, and the price of all of them.
        var m: Mode = .sittingIn
        if crackedUntilRecovered {
            f *= 0.8
            m = .cracked
        } else if c.raceTime < attackUntil {
            f *= attackBoost
            m = .attacking
        } else if c.raceTime < leadOutUntil {
            f *= 1.24
            m = .leadingOut
        } else if c.raceTime < coverUntil {
            f *= 1.09
            m = .covering
        } else if c.raceTime < paybackUntil {
            f *= 0.93
            isAttacking = false
        } else {
            isAttacking = false
        }
        if leadOutDone && c.raceTime < leadOutUntil + 40 { f *= 0.82 }
        if c.raceTime < boostUntil { f *= 1.08; if m == .sittingIn { m = .boosted } }
        if toFinish < 450 && toFinish > 0 && m == .sittingIn { m = .sprinting }
        mode = m

        // Drafting means the same speed for less power.
        if drafting && m == .sittingIn { f *= 0.9 }

        let wobbleAmp = profile.specialty == .timeTrialist ? 0.4 : 1.0
        let t = c.raceTime
        let wobble = 1 + wobbleAmp * (0.03 * sin(t * 0.21 + phase) + 0.02 * sin(t * 0.53 + 2 * phase))

        // The road's pace where it is (the same smoothed gradient as yours), shaped by its style and tactics.
        return max(cp(c) * c.course.targetPct(at: distance) * f * wobble, 40)
    }

    private func considerAttack(_ c: StepContext) -> Bool {
        guard c.raceTime >= nextAttackCheck else { return false }
        nextAttackCheck = c.raceTime + 15
        guard c.raceTime > 30, c.raceTime > paybackUntil, !crackedUntilRecovered, reserve > 0.45,
              distance < c.course.raceFinish - 250 else { return false }
        let g = c.course.grade(at: distance)
        let seg = c.course.segment(at: distance)
        let progress = ((distance - c.course.raceStart) / max(c.course.raceFinish - c.course.raceStart, 1)).clamped(0, 1)
        var affinity = 1.0
        switch profile.specialty {
        case .climber: affinity = g >= 3.5 ? 3 : 0.3
        case .puncheur:
            let shortClimb = g >= 3 && (c.course.feature(containing: distance)?.length ?? 9999) < 1300
            affinity = shortClimb ? 3.5 : 0.4
        case .sprinter: affinity = seg.targetPct >= 1.05 ? 2.5 : (c.course.raceFinish - distance < 1200 ? 4 : 0.6)
        case .rouleur: affinity = g < 1.5 ? 1.5 : 0.2
        case .breakaway: affinity = progress < 0.4 ? 3 : 0.5
        case .diesel: affinity = progress > 0.6 ? 2 : 0.3
        case .allRounder: affinity = 0.6
        case .timeTrialist: affinity = 0
        }
        // Attacks from the draft are the ones that stick.
        if drafting { affinity *= 1.4 }
        let chance = profile.aggression * 0.07 * affinity
        guard Double.random(in: 0...1, using: &rng) < chance else { return false }
        let length = Double.random(in: 15...35, using: &rng)
        attackBoost = Double.random(in: 1.15...1.28, using: &rng)
        attackUntil = c.raceTime + length
        paybackUntil = attackUntil + 25
        isAttacking = true
        return true
    }

    /// You've gone: the competitive ones jump on your wheel, if they're close and have the legs.
    private func considerCover(_ c: StepContext) {
        guard c.userAttacking, c.raceTime >= nextCoverCheck, c.raceTime > coverUntil, !crackedUntilRecovered,
              reserve > 0.35, c.raceTime > attackUntil else { return }
        nextCoverCheck = c.raceTime + 6
        let gap = c.userDistance - distance
        guard gap > -15, gap < 80 else { return }
        let eagerness: Double = switch profile.personality {
        case .rival: 0.75
        case .roaster, .hype: 0.55
        case .coach, .philosopher: 0.35
        case .chaotic: 0.3
        case .friendly: 0.25
        case .deadpan: 0.15
        }
        guard Double.random(in: 0...1, using: &rng) < eagerness * (0.5 + profile.aggression) else { return }
        coverUntil = c.raceTime + 20
        justCovered = true
    }
    @ObservationIgnored private(set) var justCovered = false
    func takeCoverEvent() -> Bool { defer { justCovered = false }; return justCovered }

    /// A lead-out rider winds it up for the sprinter in the last kilometre, then swings off.
    private func considerLeadOut(_ c: StepContext) {
        guard profile.leadsOut != nil, !leadOutDone, let mate = c.teammateDistance else { return }
        let toFinish = c.course.raceFinish - distance
        guard toFinish < 1100, toFinish > 350, abs(mate - distance) < 45, reserve > 0.3 else { return }
        leadOutUntil = c.raceTime + 28
        leadOutDone = true
        justLedOut = true
    }
    @ObservationIgnored private(set) var justLedOut = false
    func takeLeadOutEvent() -> Bool { defer { justLedOut = false }; return justLedOut }

    /// Uses a held power-up when the road suits it. Returns it if used.
    func usePowerUpIfSensible(_ c: StepContext) -> PowerUp? {
        guard let p = heldPowerUp, c.raceTime > boostUntil, finishTime == nil else { return nil }
        let g = c.course.grade(at: distance)
        let sensible: Bool = switch p {
        case .feather: g > 3
        case .aero: g < 1
        case .slipstream: drafting
        case .nitro: c.course.raceFinish - distance < 900 || Double.random(in: 0...1, using: &rng) < 0.02
        }
        guard sensible else { return nil }
        heldPowerUp = nil
        boostUntil = c.raceTime + p.duration
        return p
    }
}
