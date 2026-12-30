import Foundation

/// Gears for any trainer that takes a power target, so riding feels like riding a bike: the faster you pedal in a
/// gear, the faster you'd be going, and the trainer is asked for what that speed takes on the road you're on (its
/// gradient, your weight, the draft). Shift up and the same cadence asks for more; spin faster and it asks for more.
///
/// It's a mode of its own, apart from Auto and Manual (ERG): there, Harder and Easier move the power target; here,
/// the gears do. A Wattbike's shifters drive these gears: a shift on the bike nudges its target power, and the app
/// reads which way (`direction(from:to:)`) and shifts. Twenty-two gears, like a Wattbike Atom's, from a gear for the
/// steepest climb to one for a sprint downhill.
public struct VirtualGears: Codable, Equatable, Sendable {
    public static let count = 22
    /// Where you start: a middle gear for the flat.
    public static let start = 11

    /// The gear you last rode in, kept from ride to ride, so a Wattbike isn't moved at the start of the next one (it's
    /// set to the app's gear when a ride begins).
    public static var saved: Int {
        get { (UserDefaults.standard.object(forKey: "bikar.gear") as? Int).map { $0.clamped(1, count) } ?? start }
        set { UserDefaults.standard.set(newValue, forKey: "bikar.gear") }
    }

    /// Metres the bike travels for each turn of the pedals, easiest first. From about 34×34 (2.1 m) to past 53×11
    /// (9.9 m), in even steps of about 7.6%, like the jumps on a road cassette.
    public static let development: [Double] = (0..<count).map { 2.1 * pow(9.9 / 2.1, Double($0) / Double(count - 1)) }

    /// 1 … `count`.
    public var gear = start

    public var isEasiest: Bool { gear <= 1 }
    public var isHardest: Bool { gear >= Self.count }

    public mutating func up() { gear = min(gear + 1, Self.count) }
    public mutating func down() { gear = max(gear - 1, 1) }
    public mutating func shift(_ by: Int) { gear = (gear + by).clamped(1, Self.count) }

    /// The speed this gear gives at a cadence (rpm), m/s.
    public func speed(cadence: Double) -> Double { Self.speed(gear: gear, cadence: cadence) }

    public static func speed(gear: Int, cadence: Double) -> Double {
        let i: Int = min(max(gear - 1, 0), count - 1)
        let turns: Double = max(cadence, 0) / 60
        return turns * development[i]
    }

    /// What to ask the trainer for: the power that holds this gear's speed at this cadence on this road (`grade` in
    /// percent, `mass` rider and bike in kg, `drag` below 1 in the draft). Never below `floor`, so the pedals never
    /// go slack, and never above `ceiling`.
    public func target(cadence: Double, grade: Double, mass: Double, drag: Double = 1, floor: Double = 30, ceiling: Double = 1500) -> Double {
        let v = speed(cadence: cadence)
        guard v > 0.3 else { return floor }
        let p = Physics.resistance(v: v, grade: grade, mass: mass, drag: drag) * v / Physics.drivetrain
        return p.clamped(floor, ceiling)
    }

    /// "12" of 22, as the HUD shows it.
    public var title: String { "\(gear)" }

    /// A trainer's own shifters (a Wattbike's) move its ERG target when pressed; which way it moved is the shift. Nil
    /// when it didn't move enough to be a press (5 W).
    public static func direction(from old: Int, to new: Int) -> Int? {
        if new - old >= 5 { return 1 }
        if old - new >= 5 { return -1 }
        return nil
    }

    public init(gear: Int = start) {
        self.gear = gear
    }
}
