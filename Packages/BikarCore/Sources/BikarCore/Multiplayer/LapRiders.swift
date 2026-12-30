import Foundation

/// A rider moving round a set map's lap with the same physics as everyone else. The phone uses it for you,
/// the simulator for its fake riders.
public struct LapRider: Sendable {
    public var line = -1
    public var s = 0.0
    public var lap = 0
    public var speed = 0.0
    public var lane = 0
    /// Forks where this rider takes the alternative.
    public var alt: Set<Int> = []
    public var distance = 0.0

    /// Main-road-equivalent metres since the start of lap 0.
    public func progress(_ m: MapLap) -> Double { Double(lap) * m.length + m.mainEquivalent(line: line, s: s) }

    /// Main-road position within the lap.
    public func lapPosition(_ m: MapLap) -> Double { m.mainEquivalent(line: line, s: s) }

    public func grade(_ m: MapLap) -> Double { m.grade(line: line, s: s) }

    /// Advances by `dt` seconds at `power` watts. `drag` scales the aerodynamic part (draft, tuck);
    /// `speedScale` is the group ride's keep-together band. Returns true when a lap line was crossed.
    @discardableResult
    public mutating func step(_ m: MapLap, power: Double, mass: Double, dt: Double, drag: Double = 1, speedScale: Double = 1) -> Bool {
        let g = grade(m)
        speed = Physics.step(v: speed, power: power, grade: g, mass: mass, dt: dt, drag: drag)
        let ds = speed * speedScale * dt
        distance += ds
        let r = m.advance(line: line, s: s, by: ds, alt: alt)
        line = r.line
        s = r.s
        if r.lapped { lap += 1 }
        return r.lapped
    }

    public init(
        line: Int = -1, s: Double = 0.0, lap: Int = 0, speed: Double = 0.0, lane: Int = 0, alt: Set<Int> = [],
        distance: Double = 0.0) {
        self.line = line
        self.s = s
        self.lap = lap
        self.speed = speed
        self.lane = lane
        self.alt = alt
        self.distance = distance
    }
}

/// A rider whose whole ride is a table of times, worked out in advance: where they are at any moment is a
/// lookup, so every phone puts them in exactly the same place with no network traffic at all.
public struct ScriptedTrace: Sendable {
    /// Seconds to reach each 10 m of race distance (main-road metres; scripted riders never take forks).
    public let times: [Double]
    public let step = 10.0

    public var duration: Double { times.last ?? 0 }
    public var distance: Double { Double(max(times.count - 1, 0)) * step }

    /// Distance and speed at a time since the trace began.
    public func at(_ t: Double) -> (distance: Double, speed: Double) {
        guard times.count > 1 else { return (0, 0) }
        if t <= 0 { return (0, 0) }
        if t >= times[times.count - 1] { return (distance, 0) }
        var lo = 0, hi = times.count - 1
        while lo < hi - 1 {
            let mid = (lo + hi) / 2
            if times[mid] <= t { lo = mid } else { hi = mid }
        }
        let span = max(times[hi] - times[lo], 1e-6)
        return (Double(lo) * step + (t - times[lo]) / span * step, step / span)
    }

    /// Integrates a power plan along the main road from a standing start.
    public static func build(_ m: MapLap, distance: Double, mass: Double, power: (Double, Double, Double) -> Double) -> ScriptedTrace {
        var times = [0.0]
        var d = 0.0, v = 0.5, t = 0.0
        let dt = 0.25
        var next = 10.0
        while d < distance && t < 6 * 3600 {
            let pos = d.truncatingRemainder(dividingBy: m.length)
            let g = m.course.grade(at: pos)
            v = Physics.step(v: v, power: power(d, pos, g), grade: g, mass: mass, dt: dt)
            d += v * dt
            t += dt
            while d >= next && next <= distance {
                times.append(t - (d - next) / max(v, 0.1))
                next += 10
            }
        }
        return ScriptedTrace(times: times)
    }

    public init(times: [Double]) {
        self.times = times
    }
}

/// Pace partners: named riders who lapped each map around the clock at a fixed W/kg, a pure function of the map
/// and the time. Riding with others doesn't show them: bots on the network ride in their place (the `pace` style in
/// `BotBrain` rides the same plan). Kept for the determinism test.
public struct PacePartner: Sendable, Identifiable {
    public var id: String
    public var botID: String
    public var name: String
    public var wkg: Double
    public var mapID: String

    public static let mass = 75.0
    public static let crew: [(String, String, Double)] = [("lotte", "Lotte", 1.8), ("camille", "Coach Camille", 2.4), ("rocco", "Rocco", 3.0), ("sven", "Sven", 3.6)]

    public static func all(for design: RouteDesign) -> [PacePartner] {
        crew.map { PacePartner(id: "pace-\(design.id)-\($0.0)", botID: $0.0, name: $0.1, wkg: $0.2, mapID: design.id) }
    }

    private static let traces = LockedBox<[String: ScriptedTrace]>([:])

    /// One lap's trace at this partner's power (they ride the main road, every lap the same).
    public func lapTrace(_ m: MapLap) -> ScriptedTrace {
        if let t = Self.traces.withLock({ $0[id] }) { return t }
        let watts = wkg * Self.mass
        // Two laps from a standing start; the second one is the steady lap.
        let full = ScriptedTrace.build(m, distance: m.length * 2, mass: Self.mass + 9) { _, _, g in
            watts * (g > 3 ? 1.08 : (g < -3 ? 0.55 : 1.0))
        }
        let offset = Int(m.length / 10)
        var lap = Array(full.times[offset...])
        let base = lap[0]
        lap = lap.map { $0 - base }
        let t = ScriptedTrace(times: lap)
        Self.traces.withLock { $0[id] = t }
        return t
    }

    /// Where the partner is at a wall-clock time: lap position, lap count and speed.
    public func position(_ m: MapLap, at time: Date) -> (s: Double, lap: Int, speed: Double) {
        let trace = lapTrace(m)
        let T = max(trace.duration, 1)
        // Each partner starts its laps at its own point in the day so they're spread round the map.
        let phase = Double(abs(id.hashValueStable) % 10_000) / 10_000 * T
        let t = time.timeIntervalSince1970 + phase
        let lap = Int(floor(t / T))
        let at = trace.at(t - Double(lap) * T)
        return (min(at.distance, m.length - 0.01), lap, at.speed)
    }
}

/// The ride leader in a group ride: a steady pace everyone is kept near.
public enum RideLeader {
    public static let wkg = 2.3

    public static func trace(for event: EventSpec) -> ScriptedTrace? {
        guard event.mode.keepsTogether, let design = event.design else { return nil }
        let m = MapLap.of(design)
        let minutes = Double(max(event.minutes, 30))
        let watts = wkg * 75
        return ScriptedTrace.build(m, distance: minutes * 60 * 12, mass: 84) { _, _, g in watts * (g > 3 ? 1.05 : (g < -3 ? 0.6 : 1.0)) }
    }
}

extension String {
    /// A hash that's the same on every device and every launch (Swift's `hashValue` isn't).
    public var hashValueStable: Int {
        var h: UInt64 = 1469598103934665603
        for b in utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Int(truncatingIfNeeded: h & 0x7FFF_FFFF_FFFF)
    }
}
