import Foundation

/// Road-bike physics used for the virtual speed of you and the computer riders.
/// Indoors the bike holds power (ERG); this turns that power into speed on the virtual terrain.
public enum Physics {
    public static let g = 9.81
    public static let airDensity = 1.225
    public static let rollingResistance = 0.004
    public static let dragArea = 0.32          // CdA on the hoods, m²
    public static let drivetrain = 0.97
    public static let maxSpeed = 28.0          // m/s, about 100 km/h

    /// Total resisting force at speed `v` (m/s) on a `grade` (percent) for a system mass in kg.
    /// `drag` scales the aerodynamic part: under 1 in a draft or an aero tuck.
    public static func resistance(v: Double, grade: Double, mass: Double, drag: Double = 1) -> Double {
        let theta = atan(grade / 100)
        return mass * g * (rollingResistance * cos(theta) + sin(theta))
            + 0.5 * airDensity * dragArea * drag * v * v
    }

    /// Steady-state speed for a power on a gradient. Bisection, so it is robust on descents.
    public static func steadySpeed(power: Double, grade: Double, mass: Double, halvings: Int = 60) -> Double {
        func surplus(_ v: Double) -> Double { power * drivetrain - resistance(v: v, grade: grade, mass: mass) * v }
        var lo = 0.05, hi = maxSpeed
        if surplus(lo) <= 0 { return 0.5 }          // can't move: stalls on the climb
        if surplus(hi) > 0 { return maxSpeed }
        for _ in 0..<halvings {
            let mid = (lo + hi) / 2
            if surplus(mid) > 0 { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    /// One integration step with inertia, so you carry speed into a climb and down a descent.
    public static func step(v: Double, power: Double, grade: Double, mass: Double, dt: Double, drag: Double = 1) -> Double {
        let drive = power * drivetrain / max(v, 1.0)
        let climb = mass * g * sin(atan(grade / 100))
        let losses = resistance(v: v, grade: grade, mass: mass, drag: drag) - climb
        var net = drive - losses - climb
        // Easing off, the air's and the tyres' share of the slowing bites four times as hard (the climb's stays as it
        // is): see `easing`.
        if net < 0 { net -= (1 / easing - 1) * min(max(losses - drive, 0), -net) * easingShare(grade: grade) }
        return min(max(v + net / (mass + 1.5) * dt, 0), maxSpeed)
    }

    /// How hard the air and the tyres slow you when you ease off, against life (1): a quarter of the momentum. True to
    /// life, easing from 400 W to 30 W on the flat you'd still be doing 28 km/h twenty seconds later, rolling on as if
    /// downhill; here it's 28 after five seconds and 21 after ten. Only the slowing past what you push against changes:
    /// the speed any power holds on any road is the same, you carry speed into a climb (the climb slows you, not the
    /// air), and as you come down to the steady speed the extra fades to nothing, so it settles smoothly.
    public static let easing = 0.25

    /// Where easing off sheds speed faster: on the flat and uphill (from −1%), not on a descent of 3% or more, where
    /// you roll.
    public static func easingShare(grade: Double) -> Double { interpolate(grade, [(-3, 0), (-1, 1)]) }
}

/// Deterministic random numbers so a course seed always builds the same road.
public struct SeededRNG: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension Comparable {
    @inlinable public func clamped(_ lo: Self, _ hi: Self) -> Self { Swift.min(Swift.max(self, lo), hi) }
}

@inlinable public func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Piecewise-linear lookup over (x, y) points sorted by x.
public func interpolate(_ x: Double, _ table: [(Double, Double)]) -> Double {
    guard let first = table.first, let last = table.last else { return 0 }
    if x <= first.0 { return first.1 }
    if x >= last.0 { return last.1 }
    for i in 1..<table.count where x <= table[i].0 {
        let (x0, y0) = table[i - 1], (x1, y1) = table[i]
        return lerp(y0, y1, (x - x0) / (x1 - x0))
    }
    return last.1
}
