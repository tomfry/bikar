import Foundation
import Observation
import BikarCore
import BikarTrainers

/// What a ride on your own (`RideEngine`) and a ride with others (`MultiplayerSession`) share, written once:
/// - the trainer's gears: ERG or GEARS, the gear you're in, shifting, and keeping a bike with gears of its own (a
///   Wattbike) in step with the app: told the app's gear, followed when it reports a gear or its shifter moves, and the
///   ride started in the gear it says it's in;
/// - the ride's record, second by second: the samples, the stats and the power bests.
/// Each ride still works out its own target; it gives the core the ways to ask for it (`attach`) when it's made.
@MainActor @Observable
final class RideCore {
    @ObservationIgnored let hub: TrainerHub
    /// The ride's own say on gears, on top of the trainer offering them (the ramp test is ridden as it's written).
    @ObservationIgnored private var gearsAllowed: () -> Bool = { true }
    /// The ride's target now, for the gear log.
    @ObservationIgnored private var target: () -> Int = { 0 }
    /// The ride works its target out again and sends it to the trainer.
    @ObservationIgnored private var retarget: () -> Void = {}

    init(hub: TrainerHub) { self.hub = hub }

    /// The ride's own parts, given once it's made.
    func attach(gearsAllowed: @escaping () -> Bool = { true }, target: @escaping () -> Int, retarget: @escaping () -> Void) {
        self.gearsAllowed = gearsAllowed
        self.target = target
        self.retarget = retarget
    }

    // MARK: ERG or GEARS

    /// ERG or GEARS (`ResistanceMode`, kept from ride to ride). The gear shows only in GEARS: in ERG the trainer holds the
    /// watts, and a gear on show would be a guess.
    private(set) var resistanceMode = ResistanceMode.saved
    private(set) var gears = VirtualGears(gear: VirtualGears.saved) { didSet { if gears.gear != oldValue.gear { VirtualGears.saved = gears.gear } } }
    /// Gears: any trainer that takes a power target, or a bike with gears of its own, if the ride allows them.
    var canUseGears: Bool { hub.gearsAvailable && gearsAllowed() }
    var inGears: Bool { resistanceMode == .gears && canUseGears }

    /// The ride starts: the bike's hooks (a target change it reports is the ride's own to judge, `onBikeTarget`), and a
    /// Wattbike that has said which gear it's in starts the ride there, as its own app does. Otherwise it's told the
    /// app's. A race starts in GEARS where the trainer can (you race on your own legs, as on the road); the rider can
    /// still switch to ERG, and other rides keep the mode last chosen.
    func start(race: Bool = false, onBikeTarget: @escaping (Int) -> Void) {
        if race, canUseGears { resistanceMode = .gears }
        hub.onBikeTarget = onBikeTarget
        hub.onBikeGear = { [weak self] g, _ in self?.adoptBikeGear(g) }
        hub.onBikeShift = { [weak self] n in self?.bikeShifted(n) }
        if let g = hub.bikeGear, (1...VirtualGears.count).contains(g) { gears.gear = g } else { hub.setBikeGear(gears.gear) }
    }

    /// The ride's over: the bike's hooks let go.
    func stop() {
        hub.onBikeTarget = nil
        hub.onBikeGear = nil
        hub.onBikeShift = nil
    }

    func setResistance(_ m: ResistanceMode) {
        guard m != resistanceMode else { return }
        resistanceMode = m
        ResistanceMode.saved = m
        if m == .gears { hub.setBikeGear(gears.gear) }
        retarget()
    }

    /// Up or down a gear (into GEARS if you were in ERG: shifting is choosing the gears). A Wattbike is told, so its
    /// own gear (its display, its shifter) stays with the app's.
    func shift(_ by: Int) {
        guard canUseGears else { return }
        if resistanceMode != .gears { resistanceMode = .gears; ResistanceMode.saved = .gears }
        gears.shift(by)
        hub.setBikeGear(gears.gear)
        retarget()
        logGear("button", by)
    }

    /// A press (or presses) of a Wattbike's shifter. In GEARS it shifts; in ERG the watts stay as they are and the gear on
    /// show follows the shifter.
    private func bikeShifted(_ presses: Int) {
        guard canUseGears else { return }
        gears.shift(presses)
        // Riding the bike's own gears, it has shifted itself: just follow. Otherwise keep the bike's gear with the app's.
        if !(inGears && hub.hasOwnGears) { hub.setBikeGear(gears.gear) }
        if inGears { retarget() }
        logGear("shifter", presses)
    }

    /// A Wattbike says which gear it's in: a press of its own shifter, or confirming one the app set. In GEARS that's
    /// the gear you ride in; in ERG the watts stay as they are and the gear on show follows the bike.
    private func adoptBikeGear(_ gear: Int) {
        guard (1...VirtualGears.count).contains(gear), gear != gears.gear else { return }
        gears.gear = gear
        if inGears { retarget() }
    }

    /// `-bikar-blelog`: each shift, where it came from, and what it did.
    private func logGear(_ from: String, _ by: Int) {
        guard ProcessInfo.processInfo.arguments.contains("-bikar-blelog") else { return }
        print("[gear] \(from) \(by > 0 ? "+" : "")\(by) → gear \(gears.gear) · \(resistanceMode == .gears ? "GEARS" : "ERG")\(canUseGears ? "" : " (gears not available)") · target \(target()) W")
    }

    /// GEARS, to the trainer. A Wattbike rides its own gears (`TrainerHub.hasOwnGears`): its own gear mode, or with
    /// `-bikar-wb-sim` the road's gradient in simulation mode, its shifter and gears setting the resistance (the target
    /// shown is what the gear would take). Any other trainer: Bikar's gears, as a target.
    func sendGears(grade: Double, target: Int) {
        if hub.hasOwnGears { TrainerHub.ownGearsBySimulation ? hub.setGrade(grade) : hub.rideOwnGears(gear: gears.gear) } else { hub.setTarget(target) }
    }

    // MARK: The record

    @ObservationIgnored private(set) var stats = RideStats()
    @ObservationIgnored private(set) var samples: [RideSample] = []
    @ObservationIgnored private(set) var powerBests: [Int: Double] = [:]
    @ObservationIgnored private var secondSums = SecondAverager()
    @ObservationIgnored private var powerPrefix: [Double] = [0]

    /// A tick of riding, `dt` seconds at this power and cadence. For each whole second it completes (`SecondAverager`):
    /// the second into the stats, a sample (the ride makes it, `sample`, from the second's power and cadence), the best
    /// average power over each window (`Progress.powerWindows`), and then `second`, with the second's power, cadence and
    /// each window's average ending there.
    func record(_ dt: Double, power: Double, cadence: Double, heartRate: Double?,
                sample: (_ power: Double, _ cadence: Double) -> RideSample,
                second: (_ power: Double, _ cadence: Double, _ windows: [(window: Int, average: Double)]) -> Void = { _, _, _ in }) {
        for (p, c) in secondSums.add(dt, power: power, cadence: cadence) {
            stats.addSecond(power: p, cadence: c, heartRate: heartRate)
            samples.append(sample(p, c))
            powerPrefix.append(powerPrefix[powerPrefix.count - 1] + p)
            let n = powerPrefix.count - 1
            var windows: [(window: Int, average: Double)] = []
            for w in Progress.powerWindows where n >= w {
                let avg = (powerPrefix[n] - powerPrefix[n - w]) / Double(w)
                if avg > (powerBests[w] ?? 0) { powerBests[w] = avg }
                windows.append((w, avg))
            }
            second(p, c, windows)
        }
    }
}

/// Ticks of riding summed into whole seconds, for the ride's per-second record: each second's average power and
/// cadence over exactly one second. The tick that crosses a second's end is split there, and the part past it carried
/// into the next second with its power (carried with none, at ten ticks a second, every second would read about 5% low:
/// average power, NP, TSS, records and the file sent to Strava).
struct SecondAverager {
    private var power = 0.0, cadence = 0.0, time = 0.0

    /// Adds a tick of `dt` seconds; returns the averages of every second it completed (usually none or one).
    mutating func add(_ dt: Double, power p: Double, cadence c: Double) -> [(power: Double, cadence: Double)] {
        guard dt > 0 else { return [] }
        power += p * dt; cadence += c * dt; time += dt
        var done: [(power: Double, cadence: Double)] = []
        while time >= 1 {
            let over = time - 1
            done.append((max(power - p * over, 0), max(cadence - c * over, 0)))
            power = p * over; cadence = c * over; time = over
        }
        return done
    }
}
