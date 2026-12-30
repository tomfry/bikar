import Foundation

/// What a bot operator asks for: how many bots, where, how strong, how they ride, and on which network.
/// The Mac app keeps it in Application Support; `bikar swarm` builds one from its flags.
public struct FleetSettings: Codable, Equatable, Sendable {
    /// Enough to fill London and Lakeside with three bots per category each (see `mapIDs`).
    public var count = 24
    /// The maps the operator ticked (ids from `MapLibrary.multiplayerIDs`). The bots ride as many of them as the
    /// fleet can fill, the calendar's busiest first: `mapIDs`.
    public var maps: [String] = MapLibrary.multiplayerIDs
    /// Each bot's threshold falls in this W/kg range (and keeps its place in it when the range moves).
    public var wkgLow = 2.0
    public var wkgHigh = 4.2
    /// How many of each style, as weights (0 leaves a style out).
    public var mix: [String: Double] = FleetSettings.defaultMix
    /// Race too: join the calendar's races on their map. Bots always join group rides and workouts.
    public var racing = true
    /// Share of bots on a map that turn up to each event there.
    public var turnout = 0.7
    public var network = BikarNetwork.test
    /// Find riders over the internet (BitTorrent's DHT). Every bot then announces itself there.
    public var useDHT = false
    /// Find riders on this Wi-Fi (Bonjour). The first few bots advertise; they introduce the rest.
    public var useLAN = true
    /// Share bots out evenly between the categories the W/kg range reaches (rather than evenly along the range),
    /// on every map, so each category's race has a field. Optional: older settings files don't have it.
    public var evenCategories: Bool? = nil
    /// The share of the fleet that are women (0…1), and the youngest and oldest racing ages, so every
    /// race has a mixed field and its age rankings have riders in them. Optional: older settings files don't have them.
    public var womenShare: Double? = nil
    public var ageLow: Int? = nil
    public var ageHigh: Int? = nil
    /// Fill races: when a person is in a calendar race's pen short of its field (24 riders, 30 in the chase), bots made
    /// for that race take the empty places (`FieldFill`), up to `fillMax` at once in all the races it fills. Optional:
    /// older settings files don't have them.
    public var fillRaces: Bool? = nil
    public var fillMax: Int? = nil

    public var fills: Bool { fillRaces ?? true }
    public var fillLimit: Int { (fillMax ?? 48).clamped(1, Self.maxFill) }
    public static let maxFill = 96

    public var spreadsCategories: Bool { evenCategories ?? false }
    public var womenFraction: Double { (womenShare ?? Self.defaultWomenShare).clamped(0, 1) }
    public var youngest: Int { min(ageLow ?? Self.defaultAges.lowerBound, ageHigh ?? Self.defaultAges.upperBound) }
    public var oldest: Int { max(ageLow ?? Self.defaultAges.lowerBound, ageHigh ?? Self.defaultAges.upperBound) }

    public static let defaultWomenShare = 0.3
    public static let defaultAges = 20...75
    /// The ages the settings allow.
    public static let ages = 16...85

    /// The biggest fleet: enough to give every map open to riding with others `botsPerCategory` bots in every category
    /// (24 maps: 288), so a full fleet always reaches every map however many there are; never under 200.
    public static let maxBots = max(200, MapLibrary.multiplayerIDs.count * botsPerCategory * RiderCategory.allCases.count)
    /// The W/kg range that reaches all four categories with room in each.
    public static let everyCategory = (low: 2.0, high: 4.6)
    public static let defaultMix: [String: Double] = [
        BotStyle.climber.rawValue: 2, BotStyle.sprinter.rawValue: 2, BotStyle.rouleur.rawValue: 2, BotStyle.puncheur.rawValue: 2,
        BotStyle.timeTrialist.rawValue: 1, BotStyle.allRounder.rawValue: 2, BotStyle.pace.rawValue: 1,
    ]

    public func weight(_ s: BotStyle) -> Double { max(mix[s.rawValue] ?? 0, 0) }

    /// The style of each bot, in order. The sequence doesn't depend on the count, so adding bots keeps the
    /// ones already out there as they were (a smooth weighted round robin over the mix).
    public func styles() -> [BotStyle] {
        let all = BotStyle.allCases
        let w = all.map(weight)
        let total = w.reduce(0, +)
        guard total > 0 else { return Array(repeating: .allRounder, count: count) }
        var current = [Double](repeating: 0, count: all.count)
        var out: [BotStyle] = []
        for _ in 0..<min(max(count, 0), Self.maxBots) {
            for i in all.indices { current[i] += w[i] }
            let best = current.indices.max { current[$0] < current[$1] || (current[$0] == current[$1] && $0 > $1) }!
            current[best] -= total
            out.append(all[best])
        }
        return out
    }

    /// W/kg for a bot at `seed` (0…1) in the range. Pace bots round to a tenth, as they hold it exactly.
    /// With `evenCategories`, `slot` (the bot's place among its map's bots) picks its category in turn, and the
    /// seed its place within that category's part of the range.
    public func wkg(seed: Double, style: BotStyle, slot: Int = 0) -> Double {
        let lo = min(wkgLow, wkgHigh), hi = max(wkgLow, wkgHigh)
        var v = lo + (hi - lo) * seed.clamped(0, 1)
        let bands = categoryBands
        if spreadsCategories, !bands.isEmpty {
            let b = bands[((slot % bands.count) + bands.count) % bands.count]
            v = b.low + (b.high - b.low) * seed.clamped(0, 1)
        }
        return style == .pace ? (v * 10).rounded() / 10 : (v * 100).rounded() / 100
    }

    /// The parts of the W/kg range in each category it reaches, weakest first, kept a little inside each
    /// category's top so rounding never tips a bot into the next.
    public var categoryBands: [(category: RiderCategory, low: Double, high: Double)] {
        let lo = min(wkgLow, wkgHigh), hi = max(wkgLow, wkgHigh)
        var out: [(RiderCategory, Double, Double)] = []
        for c in RiderCategory.allCases.sorted() {
            let floor: Double = switch c {
            case .d: 0
            case .c: RiderCategory.d.ceiling ?? 0
            case .b: RiderCategory.c.ceiling ?? 0
            case .a: RiderCategory.b.ceiling ?? 0
            }
            let a = max(lo, floor), b = min(hi, (c.ceiling ?? 99) - 0.06)
            if b > a { out.append((c, a, b)) }
        }
        return out
    }

    /// How many bots land in each category, for the settings screen (exact when spread by category).
    public func categoryPreview() -> [RiderCategory: Int] {
        var out: [RiderCategory: Int] = [:]
        for map in mapIDs { out.merge(categoryPreview(map: map)) { $0 + $1 } }
        return out
    }

    /// The same for one map: bots are shared out between the maps in turn (bot i rides map i % maps, and is
    /// slot i / maps there). Spread by category, a bot's slot decides its category; otherwise it's where its seed
    /// falls, taken here as evenly spaced.
    public func categoryPreview(map: String) -> [RiderCategory: Int] {
        var out: [RiderCategory: Int] = [:]
        let n = min(max(count, 0), Self.maxBots)
        let maps = mapIDs
        guard n > 0, let m = maps.firstIndex(of: map) else { return out }
        let here = m < n ? (n - m + maps.count - 1) / maps.count : 0
        let bands = categoryBands
        for slot in 0..<here {
            let c = spreadsCategories && !bands.isEmpty
                ? bands[slot % bands.count].category
                : RiderCategory.of(ftp: wkg(seed: (Double(slot) + 0.5) / Double(here), style: .allRounder), weightKg: 1)
            out[c, default: 0] += 1
        }
        return out
    }

    /// The maps the bots ride, in the order they're shared out: of the maps ticked (all of them if none is), the
    /// calendar's busiest first (London and Lakeside, then the order its tour visits the rest: `EventCalendar.maps`),
    /// only as many as the fleet can give `botsPerMap` each, and always at least one. Shared over every map, a
    /// small fleet would be a bot or two to a map and most category races would be empty; this way 24 bots fill
    /// London and Lakeside, where most races are, and a full fleet (`maxBots`) reaches every map.
    public var mapIDs: [String] {
        let ticked = Set(maps.filter(MapLibrary.isMultiplayer))
        let pool = EventCalendar.maps.filter { ticked.isEmpty || ticked.contains($0) }
        let fill = max(min(max(count, 0), Self.maxBots) / botsPerMap, 1)
        return Array(pool.prefix(fill))
    }

    /// The fewest bots a map gets in each category the W/kg range reaches. With three, most category races have a
    /// woman and a man in them (at the default 30% women) and a spread of ages, even when not every bot turns up.
    public static let botsPerCategory = 3

    /// The fewest bots a map gets: `botsPerCategory` for each category the W/kg range reaches.
    public var botsPerMap: Int { Self.botsPerCategory * max(categoryBands.count, 1) }

    // MARK: Women and ages

    /// Which bots are women, in order. Bots go to the maps in turn and (shared evenly) to the categories in turn, so
    /// the share is kept within each map-and-category's bots: every category race on every map gets its women.
    /// Each of those groups starts at a different point (a golden-ratio offset), so the total stays close to the
    /// share too. Like the styles, the same whatever the count, so adding bots keeps the ones already out (while the
    /// fleet rides the same maps: enough new bots to fill another map share every bot out again, see `mapIDs`).
    public func women() -> [Bool] {
        let share = womenFraction
        let groups = max(mapIDs.count, 1) * (spreadsCategories ? max(categoryBands.count, 1) : 1)
        return (0..<min(max(count, 0), Self.maxBots)).map { i in
            let k = Double(i / groups)
            let offset = (Double(i % groups + 1) * 0.618_033_988_749_894_9).truncatingRemainder(dividingBy: 1)
            return ((k + 1) * share + offset).rounded(.down) > (k * share + offset).rounded(.down)
        }
    }

    /// A bot's racing age for its age seed (0…1, from its identity: `ageSeed`): its place in the age range, so the
    /// same bot is always the same age for the same range.
    public func age(seed: Double) -> Int {
        let span = oldest - youngest
        return youngest + min(Int(Double(span + 1) * seed.clamped(0, 1)), span)
    }

    /// Where a bot sits in the age range, fixed by its key.
    public static func ageSeed(_ key: Data) -> Double { Double(abs("\(key.hex)|age".hashValueStable) % 10_000) / 10_000 }

    /// About how many bots fall in each age band, for the settings screen (seeds taken as evenly spaced).
    public func agePreview() -> [AgeBand: Int] {
        let n = min(max(count, 0), Self.maxBots)
        var out: [AgeBand: Int] = [:]
        for i in 0..<n { out[AgeBand.of(age: age(seed: (Double(i) + 0.5) / Double(n))), default: 0] += 1 }
        return out
    }

    public init(
        count: Int = 24, maps: [String] = MapLibrary.multiplayerIDs, wkgLow: Double = 2.0, wkgHigh: Double = 4.2,
        mix: [String: Double] = FleetSettings.defaultMix, racing: Bool = true, turnout: Double = 0.7,
        network: String = BikarNetwork.test, useDHT: Bool = false, useLAN: Bool = true, evenCategories: Bool? = nil,
        womenShare: Double? = nil, ageLow: Int? = nil, ageHigh: Int? = nil, fillRaces: Bool? = nil, fillMax: Int? = nil) {
        self.count = count
        self.maps = maps
        self.wkgLow = wkgLow
        self.wkgHigh = wkgHigh
        self.mix = mix
        self.racing = racing
        self.turnout = turnout
        self.network = network
        self.useDHT = useDHT
        self.useLAN = useLAN
        self.evenCategories = evenCategories
        self.womenShare = womenShare
        self.ageLow = ageLow
        self.ageHigh = ageHigh
        self.fillRaces = fillRaces
        self.fillMax = fillMax
    }
}

/// One bot an operator owns: its identity (so it comes back with the same ID), its name and flag, its style,
/// and where its ability sits in the fleet's W/kg range.
public struct BotRecord: Codable, Equatable, Sendable {
    /// `Identity.exported`, base64.
    public var key: String
    public var name: String
    public var flag: String
    public var style: BotStyle
    /// 0…1: where this bot sits in the operator's W/kg range.
    public var seed: Double
    /// The single-player rider it's named after, if any (for its colours).
    public var profile: String?
    /// Its gender, chosen with its name (optional: bots made before this was kept go by their name, see `resolvedGender`).
    public var gender: RiderGender? = nil
    /// The cast member it plays (`BotCast`; optional: older rosters go by name, see `castMember`).
    public var cast: String? = nil

    public var identity: Identity? { Data(base64Encoded: key).flatMap(Identity.init(exported:)) }

    /// The cast member it plays: the one it was made as, else the one its name is ("Mara Bot"), if its style fits.
    public var castMember: CastMember? {
        if let c = cast.flatMap(BotCast.member) { return c }
        guard let m = BotCast.find(name: name), m.style == style else { return nil }
        return m
    }

    /// The bot's gender: the one it was made with, else its name's (the roster rider's, or a first name's; UNIT-7
    /// has none), and for a name that could be either, a coin its key tosses.
    public var resolvedGender: RiderGender? {
        if let gender { return gender }
        if let p = profile.flatMap(BotProfile.find) { return p.gender }
        return BotNames.gender(of: name) ?? (abs(key.hashValueStable) % 2 == 0 ? .woman : .man)
    }
}

/// Bot names: the single-player riders first ("Mara Bot"), then plain first names. Every name passes
/// `NameRules`, says it's a bot, and is unique among one operator's bots.
public enum BotNames {
    public static let suffix = "Bot"

    public static let firstNames = [
        "Ava", "Ben", "Cleo", "Dan", "Eva", "Finn", "Gina", "Hugo", "Iris", "Jack", "Kofi", "Lena", "Max", "Nia", "Omar",
        "Pia", "Quinn", "Rosa", "Sam", "Tara", "Ugo", "Vera", "Wes", "Xena", "Yan", "Zoe", "Aled", "Bea", "Cai", "Dora",
        "Elin", "Femi", "Greta", "Hans", "Ida", "Joel", "Kai", "Lia", "Milo", "Noor", "Otto", "Pablo", "Rhys", "Sara",
        "Theo", "Uma", "Vik", "Wren", "Yara", "Zac", "Anke", "Bram", "Caro", "Dani", "Emil", "Fleur", "Gil", "Hana",
        "Ilse", "Jonas", "Kira", "Luca", "Mona", "Nils", "Olga", "Pim", "Rafa", "Sol", "Tove", "Vito",
    ]

    public static let flags = ["GB", "GB-ENG", "GB-SCT", "GB-WLS", "IE", "FR", "DE", "NL", "BE", "IT", "ES", "PT", "US", "CA", "AU",
                        "NZ", "JP", "NO", "DK", "CO", "SE", "CH", "AT", "PL", "SI"]

    /// The first names that are a woman's or a man's (the rest could be either).
    public static let womensNames: Set<String> = [
        "Ava", "Cleo", "Eva", "Gina", "Iris", "Lena", "Nia", "Pia", "Rosa", "Tara", "Vera", "Xena", "Zoe", "Bea", "Dora",
        "Elin", "Greta", "Ida", "Lia", "Noor", "Sara", "Uma", "Yara", "Anke", "Caro", "Fleur", "Hana", "Ilse", "Kira",
        "Mona", "Olga", "Tove",
    ]
    public static let mensNames: Set<String> = [
        "Ben", "Dan", "Finn", "Hugo", "Jack", "Kofi", "Max", "Omar", "Ugo", "Wes", "Yan", "Aled", "Cai", "Hans", "Joel",
        "Milo", "Otto", "Pablo", "Rhys", "Theo", "Vik", "Zac", "Bram", "Emil", "Gil", "Jonas", "Luca", "Nils", "Pim",
        "Rafa", "Vito",
    ]

    public static func name(_ base: String) -> String { "\(base) \(suffix)" }

    /// A bot name's gender, from its first name or the roster rider it's named after (nil if it could be either).
    public static func gender(of botName: String) -> RiderGender? {
        if let m = BotCast.find(name: botName) { return m.gender }
        guard let first = botName.split(separator: " ").first.map(String.init) else { return nil }
        if let p = BotProfile.roster.first(where: { $0.short == first }) { return p.gender }
        if womensNames.contains(first) { return .woman }
        if mensNames.contains(first) { return .man }
        return nil
    }

    /// A roster rider's flag code, from their flag emoji.
    public static func flagCode(for profile: BotProfile) -> String {
        FlagChoice.all.first { $0.emoji == profile.emoji }?.code ?? "CHEQUERED"
    }

    /// The next free name for a bot of this style (and gender, if given): a cast member of that style if one's
    /// free (the solo rivals first), else a first name.
    public static func next(for style: BotStyle, gender: RiderGender? = nil, taken: Set<String>) -> (name: String, flag: String, profile: String?, cast: String?) {
        for m in BotCast.all where style != .pace && m.style == style && (gender == nil || m.gender == gender) {
            if !taken.contains(m.name) && NameRules.isAcceptable(m.name) { return (m.name, m.flag, m.profile, m.id) }
        }
        let fits: (String) -> Bool = switch gender {
        case .woman: { womensNames.contains($0) }
        case .man: { mensNames.contains($0) }
        case nil: { _ in true }
        }
        var round = 1
        while true {
            for (i, f) in firstNames.enumerated() where fits(f) {
                let n = round == 1 ? name(f) : "\(f) \(suffix) \(round)"
                if !taken.contains(n) && NameRules.isAcceptable(n) && BotCast.find(name: n) == nil { return (n, flags[(i + round) % flags.count], nil, nil) }
            }
            round += 1
        }
    }
}

/// The bots an operator has made, kept on disk so the same bots come back with the same IDs and names.
/// Making a bot's identity costs proof of work, so they're worth keeping.
public struct BotRoster: Codable, Sendable {
    public var bots: [BotRecord] = []

    public static let fileName = "bots.json"

    private enum CodingKeys: String, CodingKey { case bots }
    /// What went wrong reading the file, if it was there and couldn't be read, for the log.
    public private(set) var problem: String?
    /// The file that couldn't be read is still in place: `save` leaves it alone.
    private var keepsOff = false

    /// Brings every bot's identity up to `bits` of proof of work, keeping its key (so it's the same bot to
    /// everyone). Bots made when the network asked for less need a new nonce; the rest are untouched. True if any
    /// changed (save the roster).
    public mutating func meetWork(bits: Int) -> Bool {
        let stale = bots.indices.filter { bots[$0].identity.map { !$0.meetsWork(bits: bits) } ?? false }
        guard !stale.isEmpty else { return false }
        let found = LockedBox<[Int: String]>([:])
        let records = bots
        DispatchQueue.concurrentPerform(iterations: stale.count) { k in
            let i = stale[k]
            guard let id = records[i].identity?.meetingWork(bits: bits) else { return }
            found.withLock { $0[i] = id.exported.base64EncodedString() }
        }
        for (i, key) in found.withLock({ $0 }) { bots[i].key = key }
        return true
    }

    /// The roster kept in `dir`, or an empty one if there's none. The file holds the bots' private keys, so one that's
    /// there and can't be read is never lost: a damaged one is set aside (`bots.unreadable-<time>.json`), and if it can't
    /// be moved, or can't be opened at all, this roster isn't saved over it.
    public static func load(from dir: URL) -> BotRoster {
        let file = dir.appendingPathComponent(fileName), fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return BotRoster() }
        let data = try? Data(contentsOf: file)
        if let r = data.flatMap({ try? JSONDecoder().decode(BotRoster.self, from: $0) }) { return r }
        var empty = BotRoster()
        let aside = dir.appendingPathComponent("bots.unreadable-\(Int(Date().timeIntervalSince1970)).json")
        if data != nil, (try? fm.moveItem(at: file, to: aside)) != nil {
            empty.problem = "\(fileName) is damaged: set aside as \(aside.lastPathComponent), and starting with new bots"
        } else {
            empty.keepsOff = true
            empty.problem = "\(fileName) can't be read: left as it is, and these bots won't be kept"
        }
        return empty
    }

    public func save(to dir: URL) {
        guard !keepsOff else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? e.encode(self) else { return }
        // The bots' private keys: readable by this user only from the moment the file exists (written and then made
        // private, it could be read in between), and swapped in whole, as `bikar`'s `writePrivate` does.
        let file = dir.appendingPathComponent(Self.fileName)
        let tmp = dir.appendingPathComponent(".\(Self.fileName).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: tmp.path, contents: d, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(tmp.path, file.path) != 0 { try? FileManager.default.removeItem(at: tmp) }
    }

    /// The bots for these styles (and, if given, whether each is a woman), in order: the same records as last time
    /// where they still match, new ones (with fresh identities from `spare` or proof of work, and a name to suit)
    /// where they don't. `progress` is told how many it's making.
    public mutating func assign(_ styles: [BotStyle], women: [Bool]? = nil, bits: Int = Identity.powBits, spare: [Identity] = [],
                         progress: (@Sendable (Int, Int) -> Void)? = nil) -> [BotRecord] {
        var used = Set<Int>()
        var picks = [Int?](repeating: nil, count: styles.count)
        func wanted(_ i: Int) -> RiderGender? { women.flatMap { i < $0.count ? ($0[i] ? .woman : .man) : nil } }
        func fits(_ j: Int, _ i: Int) -> Bool {
            guard bots[j].style == styles[i], bots[j].identity != nil else { return false }
            guard let g = wanted(i) else { return true }
            return (bots[j].resolvedGender == .woman) == (g == .woman)
        }
        // Keep each slot's bot if it still matches, then hand out other unused bots that do.
        for i in styles.indices where i < bots.count && fits(i, i) {
            picks[i] = i
            used.insert(i)
        }
        for i in styles.indices where picks[i] == nil {
            if let j = bots.indices.first(where: { !used.contains($0) && fits($0, i) }) {
                picks[i] = j
                used.insert(j)
            }
        }
        // New bots for the rest.
        let need = picks.filter { $0 == nil }.count
        var fresh = Array(spare.filter { id in !bots.contains { $0.identity?.publicKey == id.publicKey } }.prefix(need))
        if fresh.count < need {
            let made = LockedBox<[Identity]>([])
            let total = need - fresh.count
            DispatchQueue.concurrentPerform(iterations: total) { _ in
                let id = Identity.generate(bits: bits)
                let n = made.withLock { $0.append(id); return $0.count }
                progress?(n, total)
            }
            fresh += made.withLock { $0 }
        }
        var taken = Set(bots.map(\.name))
        var rng = SystemRandomNumberGenerator()
        for (i, s) in styles.enumerated() where picks[i] == nil {
            let id = fresh.removeFirst()
            let g = wanted(i)
            let n = BotNames.next(for: s, gender: g, taken: taken)
            taken.insert(n.name)
            bots.append(BotRecord(key: id.exported.base64EncodedString(), name: n.name, flag: n.flag, style: s,
                                  seed: Double.random(in: 0...1, using: &rng), profile: n.profile, gender: g, cast: n.cast))
            picks[i] = bots.count - 1
        }
        // Slot order first, so next time each slot finds its own bot; spares after, but not without end when the
        // mix keeps changing.
        let chosen = picks.map { bots[$0!] }
        let picked = Set(picks.compactMap { $0 })
        bots = chosen + bots.indices.filter { !picked.contains($0) }.map { bots[$0] }.prefix(Self.keepSpare)
        return chosen
    }

    public static let keepSpare = 300
}
