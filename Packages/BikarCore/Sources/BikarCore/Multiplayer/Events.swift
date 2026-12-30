import Foundation

/// The ways to ride with others.
public enum RideMode: UInt8, CaseIterable, Codable, Sendable, Identifiable {
    case freeRide = 0, groupRide = 1, groupWorkout = 2, scratch = 3, points = 4, elimination = 5
    case timeTrial = 6, hillClimb = 7, crit = 8, chase = 9, ghost = 10

    public var id: UInt8 { rawValue }

    /// The English name, for the wire (a race result's `mode`) and logs: never translated, so every version reads it.
    public var wireName: String {
        switch self {
        case .freeRide: "Free ride"
        case .groupRide: "Group ride"
        case .groupWorkout: "Group workout"
        case .scratch: "Scratch race"
        case .points: "Points race"
        case .elimination: "Elimination"
        case .timeTrial: "Time trial"
        case .hillClimb: "Hill climb"
        case .crit: "Crit"
        case .chase: "Chase"
        case .ghost: "Ghost race"
        }
    }

    /// The mode a result's English `wireName` names, if any (to show it in the rider's language).
    public init?(wireName: String) {
        guard let m = Self.allCases.first(where: { $0.wireName == wireName }) else { return nil }
        self = m
    }

    /// Its name on screen, in the rider's language.
    public var title: String {
        switch self {
        case .freeRide: tr("Free ride", comment: "A way to ride with others: laps of the map with whoever's there. Short.")
        case .groupRide: tr("Group ride", comment: "A way to ride with others: a no-drop ride with a leader. Short.")
        case .groupWorkout: tr("Group workout", comment: "A way to ride with others: the same workout together. Short.")
        case .scratch: tr("Scratch race", comment: "A race: first across the line after the last lap wins. Short.")
        case .points: tr("Points race", comment: "A race won on points at sprints, summits and the finish. Short.")
        case .elimination: tr("Elimination", comment: "A race where the last rider each lap is out. Short.")
        case .timeTrial: tr("Time trial", comment: "A race against the clock, no drafting. Short.")
        case .hillClimb: tr("Hill climb", comment: "A race up a climb. Short.")
        case .crit: tr("Crit", comment: "A criterium: a race of short laps. Short.")
        case .chase: tr("Chase", comment: "A handicap race: slower categories start first. Short.")
        case .ghost: tr("Ghost race", comment: "A race against your own best lap. Short.")
        }
    }

    public var blurb: String {
        switch self {
        case .freeRide: tr("Ride laps of the map with whoever's out there.")
        case .groupRide: tr("No-drop: a ride leader sets the pace and everyone stays together.")
        case .groupWorkout: tr("Everyone rides the same session at their own FTP, together.")
        case .scratch: tr("First across the line after the last lap wins.")
        case .points: tr("Points at every sprint banner and summit, and at the finish.")
        case .elimination: tr("The last rider over the line each lap is out.")
        case .timeTrial: tr("No drafting. Just you, the clock and the road.")
        case .hillClimb: tr("Valley to summit. Climbers' day.")
        case .crit: tr("Short laps, prime sprints, elbows out.", comment: "Describes a criterium race: short laps, sprints for prizes (primes), close racing.")
        case .chase: tr("Handicap start by category: everyone's in it at the end.")
        case .ghost: tr("Race your own best lap.")
        }
    }

    public var symbol: String {
        switch self {
        case .freeRide: "bicycle"
        case .groupRide: "person.3.fill"
        case .groupWorkout: "waveform.path.ecg"
        case .scratch: "flag.checkered"
        case .points: "star.circle.fill"
        case .elimination: "xmark.circle.fill"
        case .timeTrial: "stopwatch.fill"
        case .hillClimb: "mountain.2.fill"
        case .crit: "bolt.fill"
        case .chase: "hare.fill"
        case .ghost: "figure.outdoor.cycle"
        }
    }

    public var isRace: Bool { [.scratch, .points, .elimination, .timeTrial, .hillClimb, .crit, .chase].contains(self) }
    /// No drafting against the clock, or in a group workout (ridden to its watts, together).
    public var drafting: Bool { ![.timeTrial, .ghost, .groupWorkout].contains(self) }
    public var keepsTogether: Bool { [.groupRide, .groupWorkout].contains(self) }
    /// Ranked races keep power-ups off; social rides and free rides allow them.
    public var powerUps: Bool { [.freeRide, .groupRide].contains(self) }
    public var scoresPoints: Bool { [.points, .crit].contains(self) }
}

/// One event: a ride type on a map at a time. Everything about it is in its fields, so every phone that
/// reads the same calendar (or the same private code) computes the same race id with no server involved.
public struct EventSpec: Codable, Hashable, Sendable, Identifiable {
    public var mode: RideMode
    public var mapID: String
    /// 0 = ride by time (`minutes`), not laps.
    public var laps: Int
    public var start: Date
    /// A practice race its rider started early (Start now, once the bots are in the pen): when it really starts. The
    /// race keeps its ID, which comes from `start`, so the bots already in its pen stay in it.
    public var startedEarly: Date? = nil
    /// When the race starts: `start`, or earlier for a practice race started early.
    public var raceStart: Date { startedEarly ?? start }
    public var minutes: Int = 0
    public var workout: IntervalStyle? = nil
    public var isPrivate = false
    public var nonce: UInt32 = 0
    /// Weekly series this is a stage of, e.g. "2026-W45".
    public var series: String? = nil
    public var stage: Int? = nil
    /// The category this race is for; nil for an open event. Each calendar race runs as four races on the same
    /// road, one per category (`race(for:)`), each with its own ID, pen, standings and results.
    public var category: RiderCategory? = nil
    /// A private race that starts when its riders are ready rather than at `start` (which is then when its code was
    /// made): once everyone in the pen has pressed Ready, or once this many riders are in it, whichever comes
    /// first. 0: when everyone's ready, whatever the number. 1: when the rider who made it starts it ("When I start
    /// it"; `organiserStarts`). Nil: it starts at `start`.
    public var waitFor: Int? = nil

    /// A private race its organiser starts: everyone warms up in the pen, and the race is off when the rider who
    /// made the code says so (`StartMsg` from them, and only them).
    public var organiserStarts: Bool { waitFor == 1 }
    /// Who may start it: the 10 bits of the code above the riders count, from the organiser's rider key
    /// (`PrivateCode.organiserTag`).
    public var organiserTag: UInt16? { organiserStarts ? UInt16((nonce >> 6) & 0x3FF) : nil }
    /// A special from bikar.app's status file (`SpecialEvent`): its id goes into the race id, and its title is shown.
    public var special: SpecialEvent.Tag? = nil
    /// A race on a map a rider added (a `.bikarwad`): the map's whole ID (64 hex digits). It goes into the race id, so
    /// everyone in the race has exactly that map. Nil on Bikar's own maps.
    public var mapWad: String? = nil
    /// The World Championships of a month ("2026-11"; `Worlds`): only the calendar's own rules make one. It goes into the
    /// race id.
    public var worlds: String? = nil
    /// A heat (2.7): a calendar race joined after its start by a rider nobody else was racing, run again for them from
    /// `start`, a minute or so after they joined, and filled with bots like any race. `heatOf` is the scheduled race's
    /// start. It goes into the race id. Its result counts, but earns no category points.
    public var heatOf: Date? = nil
    public var isHeat: Bool { heatOf != nil }

    public var id: String { raceID.hex }
    public var design: RouteDesign? {
        guard let d = MapLibrary.find(mapID) else { return nil }
        // A race on an added map is on that map's route, not another map's with the same short id.
        if let mapWad, MapLibrary.customMapID(of: d.id) != mapWad { return nil }
        return d
    }

    /// SHA-256 of everything that defines the race, including the map's physics hash, the network and the category;
    /// on a map a rider added, its whole ID.
    ///
    /// Read for every rider many times a second, so it's worked out once for each event on a built-in map (whose lap
    /// never changes while the app runs). An added map can come and go, so its races' are worked out each time.
    public var raceID: Data {
        guard mapWad == nil, Self.builtIn.contains(mapID) else { return hashedRaceID }
        // The race keeps its ID when it's started early.
        var key = self
        key.startedEarly = nil
        if let hit = Self.raceIDs.withLock({ $0[key] }) { return hit }
        let id = hashedRaceID
        Self.raceIDs.withLock {
            if $0.count >= 4096 { $0.removeAll() }
            $0[key] = id
        }
        return id
    }

    private static let builtIn = Set(MapLibrary.all.map(\.id))
    private static let raceIDs = LockedBox<[EventSpec: Data]>([:])

    private var hashedRaceID: Data {
        let lap = design.map { MapLap.of($0).physicsHash } ?? "-"
        let s = "bikar-race|\(BikarNetwork.main)|\(MapLap.rulesVersion)|\(mapID)|\(lap)|\(mode.rawValue)|\(laps)|\(Int(start.timeIntervalSince1970))|\(minutes)|\(workout?.rawValue ?? "-")|\(nonce)|\(series ?? "-")|\(category?.rawValue ?? "open")"
            + (waitFor.map { "|waits \($0)" } ?? "")
            + (special.map { "|special \($0.id)" } ?? "")
            + (worlds.map { "|worlds \($0)" } ?? "")
            + ((mapWad ?? MapLibrary.customMapID(of: mapID)).map { "|wad \($0)" } ?? "")
            + (heatOf.map { "|heat \(Int($0.timeIntervalSince1970))" } ?? "")
        return Data(s.utf8).sha256()
    }

    public var race64: UInt64 { raceID.readBE(UInt64.self, at: 0) }

    public var title: String {
        let base: String
        if isPractice { base = tr("Practice race", comment: "A short private race against bots, with a coach. Short.") }
        else if worlds != nil { base = tr("World Championships", comment: "The monthly world championship race. Short.") }
        else if let special { base = special.title }
        else if let series, let stage {
            base = tr("\(series) · Stage \(stage) · \(mode.title)",
                      comment: "A stage of the weekly series. Placeholders: the series' code (2026-W45), the stage's number, the kind of race.")
        } else { base = mode.title }
        let named = isHeat ? tr("\(base) · Your heat", comment: "A race joined late, run again for one rider with bots: the race's title, then this. Short.") : base
        guard let category else { return named }
        return tr("\(named) · Cat \(category.rawValue)", comment: "An event's title and its category: the title, then the category's letter (A–D).")
    }

    // MARK: Categories

    /// Calendar races split by category. Group rides and workouts stay open to everyone, the chase is one open
    /// race (its handicap is by category), and private races are open unless their code names a category.
    public var splitsByCategory: Bool { mode.isRace && mode != .chase && !isPrivate }

    /// This event's race for riders of a category (unchanged if it doesn't split).
    public func race(for c: RiderCategory) -> EventSpec {
        guard splitsByCategory else { return self }
        var e = self
        e.category = c
        return e
    }

    /// Every race this event runs: one per category, or just itself.
    public var categoryRaces: [EventSpec] { splitsByCategory && category == nil ? RiderCategory.allCases.map(race(for:)) : [self] }

    /// The same event with no category (what the calendar lists).
    public var open: EventSpec {
        var e = self
        if splitsByCategory { e.category = nil }
        return e
    }

    /// Whether a rider whose card says category `c` ("A"…"D") takes part: in a category race, that category or a
    /// weaker one racing up; never a stronger one racing down. Open events take everyone.
    public func admits(_ c: String) -> Bool {
        guard let mine = category, let theirs = RiderCategory(rawValue: c) else { return true }
        return theirs <= mine
    }

    /// Only the calendar's category races earn category points (private races don't, so they can't be farmed).
    public var scoresCategoryPoints: Bool { category != nil && !isPrivate && mode.isRace && !isHeat }

    /// A practice race: private, against fill bots, with a coach (`EventSpec.practice`). Never scores.
    public var isPractice: Bool { isPrivate && nonce == Self.practiceNonce }
    public static let practiceNonce: UInt32 = 0x00B1_CA00

    /// A short practice race for a first-timer, starting in a minute, at their own category's strength: its own race
    /// (nobody else's ID), filled with bots by their device.
    public static func practice(map: String, category: RiderCategory, km: Double = 8, now: Date = Date()) -> EventSpec {
        let lap = MapLibrary.find(map).map { MapLap.of($0).length } ?? 8_000
        let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 + 75).rounded())
        var e = EventSpec(mode: .scratch, mapID: map, laps: max(1, Int((km * 1000 / lap).rounded())), start: start, isPrivate: true,
                          nonce: practiceNonce)
        // Shorter than a lap (testing): a lap race that finishes part-way round would need a finish line of its own,
        // so the race is still one lap; `-bikar-practice-km` under a lap only sets that.
        e.category = category
        return e
    }

    public var subtitle: String {
        let map = design?.name ?? mapID
        if laps > 0 {
            return laps == 1 ? tr("\(map) · 1 lap", comment: "An event's map and length: the map's name, one lap.")
                : tr("\(map) · \(laps) laps", comment: "An event's map and length: the map's name, then the number of laps.")
        }
        if let workout {
            return tr("\(map) · \(workout.title) · \(minutes) min", comment: "A group workout: the map's name, the workout's name, its length in minutes.")
        }
        return tr("\(map) · \(minutes) min", comment: "An event's map and length: the map's name, then minutes.")
    }

    /// Kilometres for lap races.
    public var distanceKm: Double? {
        guard laps > 0, let d = design else { return nil }
        if mode == .hillClimb, let kom = MapLap.of(d).segments.first(where: { $0.kind == .kom }) { return kom.end / 1000 }
        return MapLap.of(d).length * Double(laps) / 1000
    }

    /// Riders may join from this long before the start (and, for social rides, any time while it runs).
    public static let lobbyOpens: TimeInterval = 10 * 60
    /// How long after its start a race can still be joined as itself.
    public static let joinsUntil: TimeInterval = 20

    // MARK: Heats

    /// Whether a rider joining at `now` could race this calendar race as a heat of their own (2.7): a race, not
    /// private, already under way (past `joinsUntil`), and the calendar's next race not started yet. (Whether anyone
    /// else is racing it is the joiner's to see: with someone racing it, they ride along.)
    public func allowsHeat(at now: Date) -> Bool {
        guard mode.isRace, !isPrivate, !isHeat, waitFor == nil else { return false }
        return now.timeIntervalSince(raceStart) >= Self.joinsUntil && now < EventCalendar.nextRaceStart(after: start)
    }

    /// This race run as a heat starting at `heatStart` (a whole minute).
    public func heat(at heatStart: Date) -> EventSpec {
        var e = self
        e.heatOf = start
        e.start = heatStart
        e.startedEarly = nil
        return e
    }

    /// When the heat of a rider joining at `now` starts: the next whole minute at least `heatPen` away, time for the
    /// servers to fill its pen.
    public static func heatStart(joining now: Date) -> Date {
        Date(timeIntervalSince1970: ((now.timeIntervalSince1970 + heatPen) / 60).rounded(.up) * 60)
    }
    public static let heatPen: TimeInterval = 40
    /// A race that waits for its riders can be joined for this long after its code was made.
    public static let waitingCodeLasts: TimeInterval = 3 * 3600

    public func isJoinable(at now: Date) -> Bool {
        let t = now.timeIntervalSince(start)
        if waitFor != nil { return t > -60 && t < Self.waitingCodeLasts }
        if mode.isRace { return t > -Self.lobbyOpens && t < Self.joinsUntil }
        let length = Double(max(minutes, 30) * 60)
        return t > -Self.lobbyOpens && t < length - 120
    }

    public init(
        mode: RideMode, mapID: String, laps: Int, start: Date, minutes: Int = 0, workout: IntervalStyle? = nil,
        isPrivate: Bool = false, nonce: UInt32 = 0, series: String? = nil, stage: Int? = nil,
        category: RiderCategory? = nil, waitFor: Int? = nil, special: SpecialEvent.Tag? = nil) {
        self.mode = mode
        self.mapID = mapID
        self.laps = laps
        self.start = start
        self.minutes = minutes
        self.workout = workout
        self.isPrivate = isPrivate
        self.nonce = nonce
        self.series = series
        self.stage = stage
        self.category = category
        self.waitFor = waitFor
        self.special = special
    }
}

/// The public schedule: a pure function of the clock, the same on every phone. While the player base is small
/// the slots are few, so everyone ends up in the same places.
///
/// Every map is on it, but London and Lakeside get the most. Each four hours (eight slots) has five races and three
/// social rides. London and Lakeside take turns at three of the races (a scratch race, then a points race, an
/// elimination or a time trial, then the chase) and at the group workout, so one of them has a race at least every
/// two hours. The other slots tour every map in turn, two a cycle: a group ride, then a race on the same road of a
/// kind that suits it (`tourRace`: the Col du Géant gets hill climbs, the short circuits crits). The weekly series
/// stays on London and Lakeside. Bot fleets fill the maps in the same order (`maps`). Once a month the World
/// Championships take the 18:00 UTC race (`Worlds`): a slot no special can have.
public enum EventCalendar {
    public static let slot: TimeInterval = 30 * 60

    // MARK: Specials

    private static let specialsBox = LockedBox<[SpecialEvent]>([])

    /// The specials from bikar.app's status file. Each takes the place of the regular event in its slot, on apps that
    /// have its map; with none (no file read yet, or none in it), the calendar is the clock's alone.
    public static var specials: [SpecialEvent] {
        get { specialsBox.withLock { $0 } }
        set { specialsBox.withLock { $0 = newValue } }
    }

    /// The special in the slot starting at `start`, as the calendar rides it, if this app has its map. Never in the
    /// World Championships' slot (`Worlds`), which only the calendar's own rules fill.
    public static func special(at start: Date) -> EventSpec? {
        guard !Worlds.isSlot(start) else { return nil }
        return specialsBox.withLock { list in list.first { $0.start == start } }?.resolved?.event
    }

    /// Specials still to come or under way, soonest first, that this app can ride.
    public static func upcomingSpecials(after now: Date, within: TimeInterval = 14 * 86_400) -> [EventSpec] {
        specials.filter { $0.start.timeIntervalSince(now) < within && !Worlds.isSlot($0.start) }.compactMap(\.resolved).map(\.event)
            .filter { $0.start.addingTimeInterval(Double(max($0.minutes, 40) * 60)) > now }
            .sorted { $0.start < $1.start }
    }

    /// 19:00 UTC: a stage of the weekly series, every day. Specials can't take it.
    public static func isSeriesSlot(_ start: Date) -> Bool {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.component(.hour, from: start) == 19 && cal.component(.minute, from: start) == 0
    }

    /// The maps with the most on (London and Lakeside): the built-in packs' index, maps.json's `calendar.home`.
    public static var homeMaps: [String] {
        let home = BuiltInPacks.index.calendarHome.filter(MapLibrary.isMultiplayer)
        return home.isEmpty ? Array(MapLibrary.multiplayerIDs.prefix(2)) : home
    }

    /// The maps the tour visits, in its order: the built-in packs' index, maps.json's `calendar.tour`, an explicit
    /// list. Every build works out the same calendar from the clock alone, so a map joins the tour only when a
    /// maintainer adds it there, never by being added to the library: a new map moves every tour slot, and builds with
    /// different lists disagree on the schedule. Maps outside the list are still open to riding with others (free
    /// rides, private races, specials) and the bots ride them after these (`maps`).
    public static var tourMaps: [String] { BuiltInPacks.index.calendarTour }

    /// The tour's maps that this app has and that are open to riding with others.
    private static var touring: [String] {
        let have = tourMaps.filter(MapLibrary.isMultiplayer)
        return have.isEmpty ? MapLibrary.multiplayerIDs : have
    }

    /// Every map open to riding with others, the busiest first: London and Lakeside, then the rest in the order the
    /// tour visits them, then any map the tour doesn't visit yet. Bot fleets fill maps in this order
    /// (`FleetSettings.mapIDs`), so a fleet that doesn't reach every map keeps to the busiest.
    public static var maps: [String] {
        let toured = homeMaps + touring.filter { !homeMaps.contains($0) }
        return toured + MapLibrary.multiplayerIDs.filter { !toured.contains($0) }
    }

    /// When the calendar's next race after the one starting at `start` begins (looking a day ahead at most).
    public static func nextRaceStart(after start: Date) -> Date {
        let k = Int(floor(start.timeIntervalSince1970 / slot))
        for j in (k + 1)...(k + 48) {
            let e = event(slot: j)
            if e.mode.isRace, e.start > start { return e.start }
        }
        return Date(timeIntervalSince1970: Double(k + 1) * slot)
    }

    /// The heats of race `e` that riders joining now could be about to start (`EventSpec.heat`): one at each whole
    /// minute over the next `minutes`. Bikar Servers fill these as they fill the calendar's races.
    public static func heats(of e: EventSpec, around now: Date, minutes: Int = 4) -> [EventSpec] {
        guard e.allowsHeat(at: now) else { return [] }
        let first = (now.timeIntervalSince1970 / 60).rounded(.up) * 60
        return (0..<minutes).map { e.heat(at: Date(timeIntervalSince1970: first + Double($0) * 60)) }
    }

    public static func events(around now: Date, before: Int = 1, after: Int = 8) -> [EventSpec] {
        let k = Int(floor(now.timeIntervalSince1970 / slot))
        return ((k - before)...(k + after)).map(event(slot:))
    }

    /// The event in slot `k` (half-hours since 1970): a special if the status file has one there, otherwise the
    /// clock's own (`regular`).
    public static func event(slot k: Int) -> EventSpec {
        special(at: Date(timeIntervalSince1970: Double(k) * slot)) ?? regular(slot: k)
    }

    /// The calendar's own event in slot `k`, worked out from the clock alone.
    public static func regular(slot k: Int) -> EventSpec {
        let start = Date(timeIntervalSince1970: Double(k) * slot)
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let hour = cal.component(.hour, from: start), minute = cal.component(.minute, from: start)
        // The last Saturday of every month, 18:00 UTC: the World Championships.
        if Worlds.isSlot(start) { return Worlds.event(at: start) }
        // 19:00 UTC every day is a stage of the weekly series.
        if hour == 19 && minute == 0 { return seriesStage(start, cal) }
        let home = homeMaps
        let rot = k / 8
        switch ((k % 8) + 8) % 8 {
        case 0: return race(.scratch, pick(home, rot), km: 20, start)
        case 1: return social(.groupRide, tourStop(rot, 0).map, 45, start)
        case 2: return tourRace(tourStop(rot, 0), start)
        case 3:
            var e = social(.groupWorkout, pick(home, rot + 1), 45, start)
            e.workout = [.sweetSpot, .threshold, .overUnders, .vo2, .tempo, .pyramid][((rot % 6) + 6) % 6]
            return e
        case 4:
            let (mode, km) = [(RideMode.points, 24.0), (.elimination, 18), (.timeTrial, 16)][((rot % 3) + 3) % 3]
            return race(mode, pick(home, rot + 1), km: km, start)
        case 5: return social(.groupRide, tourStop(rot, 1).map, 60, start)
        case 6: return tourRace(tourStop(rot, 1), start)
        default: return race(.chase, pick(home, rot), km: 16, start)
        }
    }

    /// The tour's `stop`th visit (0 or 1) in cycle `rot`: the map, and how many times the tour has been round, which
    /// turns its races (`tourRace`). Twelve visits a day over fourteen maps, so each map comes round four hours
    /// later each day, and the 19:00 series stage takes the race from a different one each day.
    private static func tourStop(_ rot: Int, _ stop: Int) -> (map: String, round: Int) {
        let all = touring, n = 2 * rot + stop
        return (pick(all, n), n >= 0 ? n / all.count : (n + 1) / all.count - 1)
    }

    /// A race of a kind that suits the map: a hill climb where the road climbs far from the line to its first summit
    /// (the Col du Géant, which never gets a crit); otherwise one of a rotation that turns each time the tour comes
    /// round. Crits, points and elimination on short circuits (Neon, Harbour); points, time trial, elimination and
    /// scratch on laps up to 10 km; points, time trial and scratch on longer ones, where an elimination would run long.
    private static func tourRace(_ stop: (map: String, round: Int), _ start: Date) -> EventSpec {
        guard let d = MapLibrary.find(stop.map) else { return race(.scratch, stop.map, km: 20, start) }
        let lap = MapLap.of(d)
        if summitRise(lap) >= hillClimbRise { return EventSpec(mode: .hillClimb, mapID: stop.map, laps: 1, start: start) }
        let modes: [(RideMode, Double)] = lap.length < 6_500 ? [(.crit, 25), (.points, 24), (.elimination, 18)]
            : lap.length <= 10_000 ? [(.points, 24), (.timeTrial, 16), (.elimination, 18), (.scratch, 20)]
            : [(.points, 24), (.timeTrial, 16), (.scratch, 20)]
        let (mode, km) = modes[((stop.round % modes.count) + modes.count) % modes.count]
        return race(mode, stop.map, km: km, start)
    }

    /// How far a hill climb must rise, from the start line to the summit it finishes on.
    public static let hillClimbRise = 200.0

    /// How far the road rises from the start line to the top of the lap's first climb (its first KOM), in metres;
    /// 0 if it has none. A hill climb finishes there (`raceDistance`).
    public static func summitRise(_ lap: MapLap) -> Double {
        guard let kom = lap.segments.first(where: { $0.kind == .kom }) else { return 0 }
        var at = 0.0, rise = 0.0
        for s in lap.course.segments where at < kom.end {
            rise += s.grade / 100 * min(s.length, kom.end - at)
            at += s.length
        }
        return rise
    }

    /// The weekly series running at `date` ("2026-W45": its ISO week, in UTC).
    public static func series(at date: Date) -> String {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return String(format: "%04d-W%02d", cal.component(.yearForWeekOfYear, from: date), cal.component(.weekOfYear, from: date))
    }

    /// Whether `name` is one of the series of the last `weeks` weeks (or next week's): the only series results worth
    /// keeping from the network.
    public static func isRecentSeries(_ name: String, now: Date, weeks: Int) -> Bool {
        (-1...weeks).contains { name == series(at: now.addingTimeInterval(-Double($0) * 7 * 86_400)) }
    }

    private static func seriesStage(_ start: Date, _ cal: Calendar) -> EventSpec {
        let week = cal.component(.weekOfYear, from: start), year = cal.component(.yearForWeekOfYear, from: start)
        let weekday = (cal.component(.weekday, from: start) + 5) % 7 + 1 // Monday = 1
        let series = String(format: "%04d-W%02d", year, week)
        // The series rides the home maps (maps.json's `calendar.home`): Monday, Wednesday and Friday on the second, the
        // rest of the week (the Sunday long race too) on the first.
        let home = homeMaps
        let first = home.first ?? "", second = home.isEmpty ? "" : pick(home, 1)
        var e: EventSpec
        switch weekday {
        case 1: e = race(.scratch, second, km: 25, start)
        case 2: e = race(.crit, first, km: 22, start)
        case 3: e = race(.points, second, km: 38, start)
        case 4: e = race(.elimination, first, km: 33, start)
        case 5: e = race(.chase, second, km: 25, start)
        case 6: e = race(.timeTrial, first, km: 22, start)
        default: e = race(.scratch, first, km: 44, start)
        }
        e.series = series
        e.stage = weekday
        return e
    }

    private static func pick(_ maps: [String], _ rot: Int) -> String { maps[((rot % maps.count) + maps.count) % maps.count] }

    public static func race(_ mode: RideMode, _ map: String, km: Double, _ start: Date) -> EventSpec {
        let lap = MapLibrary.find(map).map { MapLap.of($0).length } ?? 10_000
        var laps = max(1, Int((km * 1000 / lap).rounded()))
        // A crit is laps of a short circuit: at least five when the lap is short, otherwise just the distance.
        if mode == .crit && lap < 5_000 { laps = max(laps, 5) }
        // An elimination needs a lap line before the finish to cut at.
        if mode == .elimination { laps = max(laps, 2) }
        return EventSpec(mode: mode, mapID: map, laps: laps, start: start)
    }

    public static func social(_ mode: RideMode, _ map: String, _ minutes: Int, _ start: Date) -> EventSpec {
        EventSpec(mode: mode, mapID: map, laps: 0, start: start, minutes: minutes)
    }
}

/// Private races travel as a short code (or a `bikar://race/<code>` link, or a QR code holding the link). The code
/// carries every field, so the race id needs no server: "BK4Q-7MZ9-H2X". 55 bits, from the top: whether the race
/// waits for its riders (1), the mode (4), the map (5), laps (6), the minute (23: the start, or when the code was
/// made for a race that waits), and 16 bits that tell apart races made the same minute; for a race that waits,
/// the lowest 6 of those are how many riders it waits for (0: until everyone's ready; 1: until the organiser starts
/// it, the 10 above then marking who that is, `organiserTag`).
///
/// Private races are open to everyone. (Older versions' codes end in a category letter, "BK4Q-7MZ9-H2X-C"; the letter
/// is read and ignored.)
public enum PrivateCode {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    public static let epoch = 1_767_225_600.0 // 2026-01-01T00:00:00Z

    /// `waitFor`: the race starts when its riders are ready, or when this many are in (0: whenever everyone's ready);
    /// `start` is then when the code was made. Nil: it starts at `start`.
    ///
    /// Five bits hold the map, so only Bikar's own (1–31) fit (`carries`): any other gives a code that every version
    /// refuses, never one that names another map.
    public static func make(mode: RideMode, mapIndex: Int, laps: Int, start: Date, nonce: UInt16 = .random(in: 0...UInt16.max),
                     waitFor: Int? = nil) -> String {
        let minute = UInt64(max(0, (start.timeIntervalSince1970 - epoch) / 60))
        var v: UInt64 = (waitFor != nil ? 1 << 4 : 0) | UInt64(mode.rawValue & 0xF)
        v = v << 5 | UInt64((0...31).contains(mapIndex) ? mapIndex : 0)
        v = v << 6 | UInt64(min(max(laps, 0), 63))
        v = v << 23 | (minute & 0x7F_FFFF)
        let tail = waitFor.map { UInt64(nonce & 0xFFC0) | UInt64(min(max($0, 0), 63)) } ?? UInt64(nonce)
        v = v << 16 | tail
        var chars: [Character] = []
        for _ in 0..<11 {
            chars.append(alphabet[Int(v & 31)])
            v >>= 5
        }
        let s = String(chars.reversed())
        return "\(s.prefix(4))-\(s.dropFirst(4).prefix(4))-\(s.suffix(3))"
    }

    /// Whether a private race's code can name the map with this network number: a downloaded map's (128 and up) doesn't fit.
    public static func carries(mapIndex: Int) -> Bool { (1...31).contains(mapIndex) }

    /// The organiser's mark in a race they start themselves: 10 bits of their rider key (random, so as good as a
    /// fingerprint among a race's riders). A start from anyone else is ignored.
    public static func organiserTag(_ key: Data) -> UInt16 {
        guard key.count >= 2 else { return 0 }
        let a = UInt16(key[key.startIndex]), b = UInt16(key[key.startIndex + 1])
        return (a << 2 | b >> 6) & 0x3FF
    }

    /// A race its organiser starts ("When I start it"), made by the rider with this key.
    public static func makeOrganiserStarts(mode: RideMode, mapIndex: Int, laps: Int, made: Date, organiserKey: Data) -> String {
        make(mode: mode, mapIndex: mapIndex, laps: laps, start: made, nonce: organiserTag(organiserKey) << 6, waitFor: 1)
    }

    public static func decode(_ code: String) -> EventSpec? {
        var clean = code.uppercased().replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "L", with: "1").filter { alphabet.contains($0) }
        // An older code's category letter: private races are open to everyone, so it's ignored.
        if clean.count == 12 {
            guard RiderCategory(rawValue: String(clean.removeLast())) != nil else { return nil }
        }
        guard clean.count == 11 else { return nil }
        var v: UInt64 = 0
        for c in clean { v = v << 5 | UInt64(alphabet.firstIndex(of: c)!) }
        let nonce = UInt32(v & 0xFFFF); v >>= 16
        let minute = v & 0x7F_FFFF; v >>= 23
        let laps = Int(v & 0x3F); v >>= 6
        let mapIndex = Int(v & 0x1F); v >>= 5
        let waits = v >> 4 & 1 == 1
        guard let mode = RideMode(rawValue: UInt8(v & 0xF)), let design = MapLibrary.find(index: mapIndex),
              MapLibrary.isMultiplayer(design.id) else { return nil }
        let start = Date(timeIntervalSince1970: epoch + Double(minute) * 60)
        var e = EventSpec(mode: mode, mapID: design.id, laps: laps, start: start, minutes: laps == 0 ? 45 : 0,
                          isPrivate: true, nonce: nonce)
        if waits { e.waitFor = Int(nonce & 0x3F) }
        return e
    }
}
