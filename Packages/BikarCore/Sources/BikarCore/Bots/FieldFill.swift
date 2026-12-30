import Foundation

/// Fill bots: the empty places in a calendar race, taken by bots, so anyone who turns up gets a race.
///
/// - **Places.** A race has numbered places for fill bots. Which cast member rides each place, and at what W/kg,
///   is a pure function of the race ID (`slots`), so every device knows who place 3 is and can check that the
///   bot riding it is what it says (`isGenuine`). Strengths are spread over the category's W/kg band, and any
///   first few places are spread over it too, so however many are filled there's a wheel near every rider.
/// - **Who fills, and to how many.** Bikar Servers first, from three minutes before the start, to a field of 24 in a
///   category race and 30 in an open one (the chase, over every category): a pack big enough that, once it splits,
///   there are still riders round every person's level. Then, if the pen is still short of 12, riders' own devices
///   from 25 seconds before (`deviceFrom`), each running at most `perDevice` (a phone's battery and bandwidth), the
///   lowest key first, the next a few seconds later if the pen is still short. Nobody has to agree on who's filling:
///   everyone counts what's in the pen.
/// - **Too many.** Two hosts can fill the same gap at once. That settles itself: a place claimed twice is kept by
///   the bot with the lower key (`keeps`), and if the pen is over the race's field (`size`, a server's) the highest
///   places leave first. Hosts apply the rule to their own bots, and the field comes back to it before the start.
/// - **Versions.** Versions up to 2.6 fill to 12 and know only places 1–20, so they race a fill bot in a later place
///   but leave it out of their standings.
/// - **Nobody in.** Fill bots only race for people: with no person in the pen, nobody fills, and fill bots leave.
public enum FieldFill {
    /// The fields a race is filled to: by Bikar Servers, a category race's and an open race's (the chase); by riders'
    /// own devices, any race's.
    public static let serverField = 24
    public static let openField = 30
    public static let deviceField = 12
    /// The field `race` is filled to: by a server, or by riders' devices.
    public static func size(_ race: EventSpec, server: Bool = true) -> Int {
        server ? (race.category == nil ? openField : serverField) : deviceField
    }
    /// Places worked out for each race: more than the biggest field, so places whose rider is already there as a
    /// fleet bot can be skipped. The first 20 are the ones versions up to 2.6 know, so they never change.
    public static let places = 40
    /// The most fill bots one rider's device runs.
    public static let perDevice = 8
    /// Servers fill from this many seconds before the start.
    public static let serverFrom = 180.0
    /// Riders' devices fill from this many seconds before the start, if the pen is still short…
    public static let deviceFrom = 25.0
    /// …the next device in line this much later, if it's still short then.
    public static let deviceStep = 6.0
    /// Seconds a host waits, seeing its bot shouldn't be there, before taking it out (riders' states come and go).
    public static let settle = 4.0

    /// One place in a race: who rides it and how strong they are.
    public struct Slot: Hashable, Sendable {
        public var index: Int
        public var member: CastMember
        public var wkg: Double
        public var category: RiderCategory
    }

    /// Calendar races are filled (category races and the chase); private races, rides and workouts aren't.
    public static func fills(_ e: EventSpec) -> Bool { e.mode.isRace && (!e.isPrivate || e.isPractice) }

    /// The W/kg a category race's fill bots spread over, kept a little inside the category's limits so rounding
    /// never tips one into the next. An open race (the chase) spreads over every category.
    public static func band(_ c: RiderCategory?) -> ClosedRange<Double> {
        switch c {
        case .d?: 1.7...2.44
        case .c?: 2.52...3.14
        case .b?: 3.22...3.94
        case .a?: 4.02...4.8
        case nil: 1.8...4.6
        }
    }

    /// The tag a fill bot's card carries for its race: the race's first 8 bytes in hex.
    public static func tag(_ race64: UInt64) -> String { String(format: "%016llx", race64) }

    private static let cache = LockedBox<[UInt64: [Slot]]>([:])

    /// A race's places, in order. Pure: the race ID seeds everything, with arithmetic of our own (not the standard
    /// library's shuffles), so every version on every device makes the same list.
    public static func slots(_ race: EventSpec) -> [Slot] {
        let id = race.race64
        if let hit = cache.withLock({ $0[id] }) { return hit }
        var rng = SeededRNG(seed: id)
        func unit() -> Double { Double(rng.next() >> 11) / Double(UInt64(1) << 53) }
        // Fisher–Yates over the cast.
        var members = BotCast.all
        for i in stride(from: members.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            members.swapAt(i, j)
        }
        let b = band(race.category)
        let start = unit()
        var out: [Slot] = []
        for i in 0..<min(places, members.count) {
            // A golden-ratio walk over the band: any first few places are spread across it.
            let f = (start + Double(i) * 0.618_033_988_75).truncatingRemainder(dividingBy: 1)
            let wkg = ((b.lowerBound + (b.upperBound - b.lowerBound) * f) * 100).rounded() / 100
            let cat = race.category ?? RiderCategory.of(ftp: wkg, weightKg: 1)
            out.append(Slot(index: i + 1, member: members[i], wkg: wkg, category: cat))
        }
        cache.withLock {
            if $0.count > 200 { $0.removeAll() }
            $0[id] = out
        }
        return out
    }

    /// Whether a rider's card is honest about being a fill bot for this race. Riders who aren't fill bots pass. A
    /// fill bot passes only if it rides a place of this race as the place says: the same cast member, style and
    /// W/kg. Standings leave out any that don't, so a host can't fill a race with soft opponents.
    public static func isGenuine(_ card: PeerCard, race: EventSpec) -> Bool {
        isGenuine(fill: card.botFill, slot: card.botSlot, cast: card.botCast, style: card.botStyle, wkg: card.botWkg, isBot: card.isBot, race: race)
    }

    /// The same, from the card's fields.
    public static func isGenuine(fill: String?, slot: Int?, cast: String?, style: String?, wkg: Double?, isBot: Bool, race: EventSpec) -> Bool {
        guard let t = fill else { return true }
        guard isBot, t == tag(race.race64), let i = slot, let s = slots(race).first(where: { $0.index == i }) else { return false }
        return cast == s.member.id && style == s.member.style.rawValue && abs((wkg ?? -1) - s.wkg) < 0.006
    }

    /// Someone in a race's pen, as filling counts them.
    public struct PenRider: Sendable, Hashable {
        public var key: Data
        public var isPerson: Bool
        /// The place a fill bot rides (nil for people and fleet bots).
        public var slot: Int?
        /// The cast member a bot is (nil for people, and bots outside the cast).
        public var cast: String?
    }

    /// The fill bots in a pen that keep their places: one per place (the lowest key), and no more than the race's
    /// field has room for (a server's, the lowest places first). Empty when no person is in the pen.
    public static func kept(_ pen: [PenRider], race: EventSpec) -> [PenRider] {
        kept(pen, size: size(race))
    }

    static func kept(_ pen: [PenRider], size: Int) -> [PenRider] {
        guard pen.contains(where: \.isPerson) else { return [] }
        let others = pen.filter { $0.slot == nil }.count
        var best: [Int: PenRider] = [:]
        for r in pen {
            guard let s = r.slot else { continue }
            if let b = best[s], b.key.lexicographicallyPrecedes(r.key) { continue }
            best[s] = r
        }
        let room = max(0, size - others)
        return Array(best.keys.sorted().prefix(room).compactMap { best[$0] })
    }

    /// Whether this fill bot keeps its place in the pen.
    public static func keeps(key: Data, slot: Int, pen: [PenRider], race: EventSpec) -> Bool {
        kept(pen, race: race).contains { $0.key == key && $0.slot == slot }
    }

    /// The places a host should fill now: none unless a person is in the pen; otherwise enough to bring the field
    /// to the race's size for a server (`size`), or for a rider's device, from the first places nobody holds whose
    /// rider isn't already in the pen (as a fleet bot).
    public static func open(_ race: EventSpec, pen: [PenRider], server: Bool) -> [Slot] {
        guard fills(race), pen.contains(where: \.isPerson) else { return [] }
        let keep = kept(pen, race: race)
        let field = pen.filter { $0.slot == nil }.count + keep.count
        let need = size(race, server: server) - field
        guard need > 0 else { return [] }
        let held = Set(keep.compactMap(\.slot))
        let present = Set(pen.compactMap(\.cast))
        return Array(slots(race).filter { !held.contains($0.index) && !present.contains($0.member.id) }.prefix(need))
    }

    /// When a rider's device may fill, in seconds before the start: hosts (people in the pen whose cards say they
    /// host) take turns by key, `deviceStep` apart. Nil if this device isn't one of them.
    public static func deviceTurn(me: Data, hosts: [Data]) -> Double? {
        let order = hosts.sorted { $0.lexicographicallyPrecedes($1) }
        guard let i = order.firstIndex(of: me) else { return nil }
        return max(deviceFrom - Double(i) * deviceStep, 3)
    }
}
