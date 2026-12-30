import Foundation

/// The parts of riding an event that every rider works out the same way, phone or bot: how far the race runs,
/// when your start is, what a group workout asks for, and which banners you crossed.
extension EventSpec {
    /// Distance this race runs to, in main-road metres (nil for rides that aren't races).
    public var raceDistance: Double? {
        guard mode.isRace, let design else { return nil }
        let lap = MapLap.of(design)
        if mode == .hillClimb, let kom = lap.segments.first(where: { $0.kind == .kom }) { return kom.end }
        return lap.length * Double(max(laps, 1))
    }

    /// Seconds after the event's start that a rider in this category sets off: later for faster categories in a
    /// chase, and nothing in every other mode.
    public func startDelay(for category: RiderCategory) -> Double {
        guard mode == .chase, let km = distanceKm else { return 0 }
        return RiderCategory.d.chaseHeadStart(km: km) - category.chaseHeadStart(km: km)
    }

    /// The start pen a rider waits in: their race's category, or in a chase their own (each category sets off at
    /// its own time). nil for one shared pen.
    public func pen(for rider: RiderCategory) -> RiderCategory? {
        category ?? (mode == .chase ? rider : nil)
    }

    /// Where a rider waits before the start: just before the line, in their pen (pens are 24 m apart, A at the
    /// front), at a spot and in a lane picked from their key so riders don't stack up. Phones and bots both use it.
    public static func penSpot(lapLength: Double, pen: RiderCategory?, key: String) -> (s: Double, lane: Int) {
        let h = abs(key.hashValueStable)
        let back = Double(pen.map { 3 - $0.rank } ?? 0) * 24
        return (lapLength - 12 - back - Double(h % 6) * 3, h % 5 - 2)
    }

    /// A group workout's target at a time into it, as a fraction of FTP: a warm-up, the session's blocks, a cool-down.
    public func workoutPct(at t: Double) -> Double? {
        guard let style = workout else { return nil }
        let total = Double(max(minutes, 30)) * 60
        let warm = 300.0, cool = 300.0
        if t < warm { return 0.5 + 0.2 * max(t, 0) / warm }
        if t > total - cool { return 0.5 }
        let (blocks, _) = CourseGenerator.intervals(style, main: total - warm - cool, scale: 1)
        var acc = warm
        for b in blocks {
            if t < acc + b.duration { return b.pct }
            acc += b.duration
        }
        return 0.6
    }
}

public enum LapBanners {
    /// The sprint banners and summits crossed going from `a` to `b` (main-road positions on the lap), with the lap
    /// each belongs to. Across the lap line a banner can be in either part. Only riders on the main road score them.
    public static func crossed(_ lap: MapLap, from a: Double, to b: Double, lapped: Bool, onMainRoad: Bool, lapNow: Int) -> [(segment: RaceSegment, lap: Int)] {
        guard onMainRoad else { return [] }
        var out: [(RaceSegment, Int)] = []
        for seg in lap.segments {
            let inOld = lapped && a < seg.end
            let inNew = lapped ? b >= seg.end : (a < seg.end && b >= seg.end)
            guard inOld || inNew else { continue }
            out.append((seg, inOld && !inNew ? lapNow - 1 : lapNow))
        }
        return out
    }
}
