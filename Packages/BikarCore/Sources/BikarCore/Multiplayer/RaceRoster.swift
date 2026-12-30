import Foundation

/// Everyone a device has seen racing in one race, and what it has settled about them: the standings of a race on the
/// road, where riders go quiet, come back and go home.
///
/// - **Going quiet isn't going out.** In an elimination, a rider this device has stopped hearing (a lost link, an app in
///   the background) is still in the race: they just haven't crossed yet, and only the 60 s rule settles a lap without
///   them. Worked out from whoever was being heard at that moment, a lap could look finished and put the next rider out.
/// - **A settled lap stays settled** (`EliminationRecord`).
/// - **A finish counts whoever has left since**: a rider heard racing whose signed finish arrived keeps their place, with
///   or without a RESULT.
/// - **A rider who has gone home is who they were on the road**: a bot's host, and whether a fill bot is what its place
///   says, which a RESULT doesn't carry.
public struct RaceRoster: Sendable {
    /// Everyone heard racing, as they last were, and when (race time).
    private var seen: [String: (entrant: Entrant, at: Double)] = [:]
    private var record = EliminationRecord()

    public init() {}

    /// The race's standings now. `riding` is you and everyone heard racing (not those still in the pen, in an
    /// elimination), `left` those known only by their RESULT, `crossings` everyone's crossings by id, and `leavesOut`
    /// says whose riders don't count (barred, or failing the plausibility checks).
    public mutating func standings(_ event: EventSpec, riding: [Entrant], left: [Entrant], crossings: (String) -> [CrossingMsg],
                                   leavesOut: (String) -> Bool, now raceTime: Double) -> [Standing] {
        let rules = CrossingRules(event)
        /// Only the lines they could have got to by now, from where they were last heard.
        func reached(_ cs: [CrossingMsg], by id: String) -> [CrossingMsg] {
            guard let rules, let s = seen[id] else { return cs }
            let progress = s.entrant.progress + max(raceTime - s.at, 0) * Physics.maxSpeed
            return cs.filter { rules.isReached($0, at: progress) }
        }
        var entrants = riding.map { e in
            // You are never noted: this device always has you, and your id changes if your rider key is made mid-ride.
            guard !e.isYou else { return e }
            seen[e.id] = (e, raceTime)
            var e = e
            e.crossings = reached(e.crossings, by: e.id)
            return e
        }
        var ids = Set(entrants.map(\.id))
        for var e in left where ids.insert(e.id).inserted {
            if let s = seen[e.id]?.entrant { (e.host, e.genuine) = (s.host, s.genuine) }
            e.crossings = reached(e.crossings, by: e.id)
            entrants.append(e)
        }
        for (id, s) in seen where !ids.contains(id) && !leavesOut(id) {
            var e = s.entrant
            e.crossings = reached(crossings(id), by: id)
            guard event.mode == .elimination || e.crossings.contains(where: { $0.kind == .finish }) else { continue }
            if e.crossings.contains(where: { $0.kind == .finish }) { e.progress = max(e.progress, event.raceDistance ?? 0) }
            entrants.append(e)
        }
        return RaceScoring.standings(event, entrants, now: raceTime, record: &record)
    }
}

/// What an elimination has settled, lap by lap. Once a lap's outcome has stood for `settles` seconds it's never worked
/// out again: a rider who leaves the standings later (gone, or left out) can't put the next one out in their place.
/// Until then it follows the crossings, so one that arrives late still counts.
public struct EliminationRecord: Sendable {
    public static let settles = 20.0
    /// Who went out at each lap line, the first lap's first.
    public private(set) var laps: [Set<String>] = []
    private var pending: [Int: (out: Set<String>, since: Double)] = [:]

    public init() {}

    mutating func note(lap: Int, out: Set<String>, now: Double) {
        guard let p = pending[lap], p.out == out else {
            pending[lap] = (out, now)
            return
        }
        guard now - p.since >= Self.settles, lap == laps.count + 1 else { return }
        laps.append(out)
        pending[lap] = nil
    }
}

/// Which crossings could have happened in a race: anyone can sign one, so a banner the course hasn't got, a lap beyond
/// the race, or a line reached sooner than anyone can ride counts for nothing. Honest crossings always pass.
struct CrossingRules {
    private let lap: Double
    private let total: Double
    private let laps: Int
    private let banners: [Int: (kind: CrossingMsg.Kind, end: Double)]

    /// How far ahead of our clock a crossing may say it was: other devices' clocks aren't quite ours.
    static let clockSlack = 30.0
    /// How far short of a line a rider's last known position may be when their crossing of it has already arrived.
    static let behind = 500.0
    /// Two seconds at full speed, the most one step of a ride covers: a banner this close after the last line can be
    /// crossed in the same step as the finish.
    static let step = 2 * Physics.maxSpeed

    /// Nil for a race on a map this device hasn't got.
    init?(_ event: EventSpec) {
        guard let design = event.design, let total = event.raceDistance else { return nil }
        let m = MapLap.of(design)
        lap = m.length
        self.total = total
        laps = max(event.laps, 1)
        var banners: [Int: (kind: CrossingMsg.Kind, end: Double)] = [:]
        for s in m.segments { banners[s.id] = (s.kind == .kom ? .kom : .sprint, s.end) }
        self.banners = banners
    }

    /// How far into the race the crossing is, in main-road metres; nil if the race has no such line.
    private func distance(_ c: CrossingMsg) -> Double? {
        switch c.kind {
        case .finish: return total
        case .lap: return (1...laps).contains(c.lap) ? Double(c.lap) * lap : nil
        case .sprint, .kom:
            // Laps count from 0 at the banners (`LapBanners`).
            guard let b = banners[c.index], b.kind == c.kind, (0..<laps).contains(c.lap) || (c.lap == laps && b.end < Self.step) else { return nil }
            return Double(c.lap) * lap + b.end
        }
    }

    func allows(_ c: CrossingMsg, now: Double) -> Bool {
        guard let d = distance(c) else { return false }
        return c.time >= d / Physics.maxSpeed && c.time <= now + Self.clockSlack
    }

    /// Whether a rider heard at `progress` metres has got to the crossing's line.
    func isReached(_ c: CrossingMsg, at progress: Double) -> Bool {
        guard let d = distance(c) else { return false }
        return progress >= d - Self.behind
    }
}
