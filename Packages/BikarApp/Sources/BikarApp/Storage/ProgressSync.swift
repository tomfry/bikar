import Foundation
import Security
import BikarCore

// Progress on every device you ride on, through iCloud's key-value store.
//
// Two devices can both ride offline and both earn XP, so one shared copy of `Progress` (last writer wins)
// would lose XP. Instead each device keeps a ledger entry of its own share and only ever writes that:
// iCloud key `progress.<device id>`. What you see, and what rides are scored against, is every device's
// entry merged (`ProgressMerge.merge`). A ride records into this device's entry only what it changed
// (`ProgressMerge.record`): the XP it added, a record it set, a badge it earned.
//
// The local ledger file is the source of truth for this device's entry, so progress works offline and
// without an iCloud account; it also keeps the last copy seen of every other device's entry.

// MARK: - The ledger

/// One device's share of your progress.
///
/// - Additive fields (XP, distance, ascent, time, ride count, power-ups, wins and losses per rival, category
///   points per category) hold the running total of what this device added.
/// - Power records, segment and course bests, badges, biomes, category promotions and the challenge day hold
///   what this device set.
/// - Streak, form, kit and weekly goal are "the latest change wins", so each carries a stamp.
struct LedgerEntry: Codable, Hashable, Sendable {
    /// Goes up by one with every change, so a newer copy of the same device's entry wins over an older one.
    var rev = 0
    var progress = Progress()
    var stamps = Stamps()

    /// When each "latest change wins" value last changed on this device: seconds since 1970.
    struct Stamps: Codable, Hashable, Sendable {
        var streak = 0.0
        var kit = 0.0
        var goal = 0.0
        /// Per rival.
        var form: [String: Double] = [:]

        init() {}

        init(all t: Double, rivals: some Sequence<String>) {
            streak = t; kit = t; goal = t
            form = Dictionary(uniqueKeysWithValues: rivals.map { ($0, t) })
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
            streak = get(.streak, 0)
            kit = get(.kit, 0)
            goal = get(.goal, 0)
            form = get(.form, [:])
        }
    }

    init() {}

    /// A new rider's kit: given, not chosen, so it's stamped before any other device's, whose kit wins even if it was never
    /// changed.
    mutating func start(in kit: Kit) {
        progress.kit = kit
        stamps.kit = -1
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rev = ((try? c.decodeIfPresent(Int.self, forKey: .rev)) ?? nil) ?? 0
        progress = ((try? c.decodeIfPresent(Progress.self, forKey: .progress)) ?? nil) ?? Progress()
        stamps = ((try? c.decodeIfPresent(Stamps.self, forKey: .stamps)) ?? nil) ?? Stamps()
    }

    /// Room each device's entry may take in iCloud. The key-value store holds 1 MB and 1,024 keys in all;
    /// a typical entry is a few KB compressed, so even dozens of devices and reinstalls (each reinstall
    /// starts a new entry and leaves the old one) fit. An entry that grows past this sends its oldest
    /// segment bests to iCloud no more (they stay in this device's file, and this device still counts
    /// them). If the store does fill, iCloud stops syncing it and posts a quota-violation change; each
    /// device keeps working from its own file and the last entries it saw.
    static let cloudBudget = 64 * 1024

    /// Compressed JSON for iCloud, trimmed to the budget: riders raced with others only once go first, then the oldest
    /// segment bests, then the courses ridden longest ago (each course a rider keeps riding stays; this device still
    /// counts every one).
    func cloudData() -> Data? {
        var e = self
        guard var data = e.packed() else { return nil }
        while data.count > Self.cloudBudget {
            let once = e.progress.headToHead.filter { $0.key.hasPrefix(RaceRivals.prefix) && $0.value.wins + $0.value.losses <= 1 }.keys
            if !once.isEmpty {
                for id in once { e.progress.headToHead[id] = nil }
            } else if !e.progress.segmentBests.isEmpty {
                let oldest = e.progress.segmentBests.sorted { $0.value.date < $1.value.date }
                    .prefix(max(e.progress.segmentBests.count / 4, 1))
                for (key, _) in oldest { e.progress.segmentBests[key] = nil }
            } else if !e.progress.courses.entries.isEmpty {
                let n = e.progress.courses.entries.count
                e.progress.courses = e.progress.courses.keepingNewest(n - max(n / 4, 1))
            } else {
                break
            }
            guard let d = e.packed() else { return nil }
            data = d
        }
        return data
    }

    private func packed() -> Data? {
        guard let json = try? JSONEncoder().encode(self) else { return nil }
        return try? (json as NSData).compressed(using: .zlib) as Data
    }

    /// Reads `cloudData()` (or plain JSON).
    static func unpack(_ data: Data) -> LedgerEntry? {
        let json = (try? (data as NSData).decompressed(using: .zlib) as Data) ?? data
        return try? JSONDecoder().decode(LedgerEntry.self, from: json)
    }
}

/// This device's ledger file: its own entry, and the last copy seen of every other device's.
struct LedgerFile: Codable, Sendable {
    /// Whose entry `mine` is. If the file turns up under another id (a backup restored onto another
    /// device), its entry is kept as someone else's rather than written under the new id twice.
    var device: String
    var mine = LedgerEntry()
    var others: [String: LedgerEntry] = [:]

    init(device: String, mine: LedgerEntry = LedgerEntry(), others: [String: LedgerEntry] = [:]) {
        self.device = device
        self.mine = mine
        self.others = others
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        device = try c.decode(String.self, forKey: .device)
        mine = ((try? c.decodeIfPresent(LedgerEntry.self, forKey: .mine)) ?? nil) ?? LedgerEntry()
        others = ((try? c.decodeIfPresent([String: LedgerEntry].self, forKey: .others)) ?? nil) ?? [:]
    }
}

// MARK: - Merging

enum ProgressMerge {
    /// Every device's entry as one `Progress`:
    /// - sums: XP, totals, ride count, power-ups, wins and losses per rival;
    /// - the best: power records (highest, with its date), segment and course bests (lowest);
    /// - the union: badges, world titles and series won (earliest date), biomes, and threshold changes;
    /// - the latest: challenge day; streak with the latest ride day (ties: latest stamp);
    ///   kit, weekly goal and form per rival by stamp;
    /// - racing category: promotions joined (earliest date), so the highest category on any device wins;
    ///   category points summed per category. Your category comes from these (`CategoryLadder.category`), not
    ///   from a stored "current category", so two devices that each pass 10 points promote you once, and no
    ///   device's points are lost: they all count towards the category they were earned in.
    /// - the course log: `CourseLog.merge` (each course's larger totals and the union of its days), the same in any
    ///   order. Each device's entry holds the whole log as it last saw it, so merging them loses nothing.
    /// Entries are taken in device-id order, so every device gets the same answer from the same entries.
    /// What older versions recorded by mistake is left out (`tidy`): another device on one can go on sending it.
    static func merge(_ entries: [String: LedgerEntry]) -> Progress {
        var m = Progress()
        var kitAt = -Double.infinity, goalAt = -Double.infinity
        var streakAt = (day: Int.min, stamp: -Double.infinity)
        var formAt: [String: Double] = [:]
        for (_, e) in entries.sorted(by: { $0.key < $1.key }) {
            let p = e.progress, s = e.stamps
            m.xp += p.xp
            m.totalDistance += p.totalDistance
            m.totalAscent += p.totalAscent
            m.totalTime += p.totalTime
            m.rideCount += p.rideCount
            m.powerUpsUsed += p.powerUpsUsed
            for (id, h) in p.headToHead where !isNetworkKey(id) {
                m.headToHead[id, default: HeadToHead()].wins += h.wins
                m.headToHead[id, default: HeadToHead()].losses += h.losses
            }
            for (cat, n) in p.racing.points { m.racing.points[cat, default: 0] += n }
            for (cat, date) in p.racing.promoted { m.racing.promoted[cat] = min(m.racing.promoted[cat] ?? date, date) }
            for (w, b) in p.powerRecords {
                if let o = m.powerRecords[w], o.watts > b.watts || (o.watts == b.watts && o.date <= b.date) { continue }
                m.powerRecords[w] = b
            }
            for (key, b) in p.segmentBests where isRideable(segment: b.time) {
                if let o = m.segmentBests[key], o.time < b.time || (o.time == b.time && o.date <= b.date) { continue }
                m.segmentBests[key] = b
            }
            for (key, t) in p.courseBests { m.courseBests[key] = min(m.courseBests[key] ?? t, t) }
            for (id, date) in p.badges { m.badges[id] = min(m.badges[id] ?? date, date) }
            for (id, date) in p.worldTitles { m.worldTitles[id] = min(m.worldTitles[id] ?? date, date) }
            for (id, date) in p.seriesWins { m.seriesWins[id] = min(m.seriesWins[id] ?? date, date) }
            // One change has the same id on every device (its time), so this is the union.
            for (id, change) in p.ftpChanges { m.ftpChanges[id] = change }
            for b in p.biomesRidden where !m.biomesRidden.contains(b) { m.biomesRidden.append(b) }
            m.courses.merge(p.courses)
            if dayOrder(p.challengeDoneOn) > dayOrder(m.challengeDoneOn) { m.challengeDoneOn = p.challengeDoneOn }
            let streak = (day: dayOrder(p.lastRideDay), stamp: s.streak)
            if streak >= streakAt {
                streakAt = streak
                m.lastRideDay = p.lastRideDay
                m.streakDays = p.streakDays
            }
            if s.kit >= kitAt { kitAt = s.kit; m.kit = p.kit }
            if s.goal >= goalAt { goalAt = s.goal; m.weeklyGoalKm = p.weeklyGoalKm }
            for (id, f) in p.form where !isNetworkKey(id) {
                let at = s.form[id] ?? 0
                if at >= formAt[id, default: -.infinity] { formAt[id] = at; m.form[id] = f }
            }
        }
        // 0–0 is the same as never having raced them; no points the same as none.
        m.headToHead = m.headToHead.filter { $0.value != HeadToHead() }
        m.racing.points = m.racing.points.filter { $0.value != 0 }
        // The latest ride day is the latest on any device, even if its streak lost a tie.
        for (_, e) in entries where dayOrder(e.progress.lastRideDay) > dayOrder(m.lastRideDay) { m.lastRideDay = e.progress.lastRideDay }
        return m
    }

    /// A rider's key on the network (64 hex digits). Versions up to 0.9.8 kept a record and form under every key in a race
    /// with others, 23 new ones each time bots filled it, which nothing reads (`RaceRivals` ids start `race:`).
    static func isNetworkKey(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Whether a segment's time could be one: none is under a second long. Versions up to 0.9.8 could time a segment on Just
    /// ride at next to nothing, and no real time beats that.
    static func isRideable(segment time: Double) -> Bool { time >= 1 }

    /// Takes out of an entry what `merge` leaves out of every entry. Returns whether there was any.
    static func tidy(_ entry: inout LedgerEntry) -> Bool {
        let before = entry
        entry.progress.headToHead = entry.progress.headToHead.filter { !isNetworkKey($0.key) }
        entry.progress.form = entry.progress.form.filter { !isNetworkKey($0.key) }
        entry.stamps.form = entry.stamps.form.filter { !isNetworkKey($0.key) }
        entry.progress.segmentBests = entry.progress.segmentBests.filter { isRideable(segment: $0.value.time) }
        return entry != before
    }

    /// Writes into `entry` what changed between two merged views: the difference for sums, the new value
    /// for everything else (a removed key is removed). `stamp` dates "latest change wins" values.
    static func record(from a: Progress, to b: Progress, into entry: inout LedgerEntry, stamp: Double) {
        var e = entry.progress
        e.xp += b.xp - a.xp
        e.totalDistance += b.totalDistance - a.totalDistance
        e.totalAscent += b.totalAscent - a.totalAscent
        e.totalTime += b.totalTime - a.totalTime
        e.rideCount += b.rideCount - a.rideCount
        e.powerUpsUsed += b.powerUpsUsed - a.powerUpsUsed
        for id in Set(a.headToHead.keys).union(b.headToHead.keys) {
            let x = a.headToHead[id] ?? HeadToHead(), y = b.headToHead[id] ?? HeadToHead()
            guard x != y else { continue }
            e.headToHead[id, default: HeadToHead()].wins += y.wins - x.wins
            e.headToHead[id, default: HeadToHead()].losses += y.losses - x.losses
            if e.headToHead[id] == HeadToHead() { e.headToHead[id] = nil }
        }
        for cat in Set(a.racing.points.keys).union(b.racing.points.keys) {
            let d = (b.racing.points[cat] ?? 0) - (a.racing.points[cat] ?? 0)
            guard d != 0 else { continue }
            e.racing.points[cat, default: 0] += d
            if e.racing.points[cat] == 0 { e.racing.points[cat] = nil }
        }
        copyChanges(a.racing.promoted, b.racing.promoted, into: &e.racing.promoted)
        copyChanges(a.powerRecords, b.powerRecords, into: &e.powerRecords)
        copyChanges(a.segmentBests, b.segmentBests, into: &e.segmentBests)
        copyChanges(a.courseBests, b.courseBests, into: &e.courseBests)
        copyChanges(a.badges, b.badges, into: &e.badges)
        copyChanges(a.worldTitles, b.worldTitles, into: &e.worldTitles)
        copyChanges(a.seriesWins, b.seriesWins, into: &e.seriesWins)
        copyChanges(a.ftpChanges, b.ftpChanges, into: &e.ftpChanges)
        for biome in b.biomesRidden where !a.biomesRidden.contains(biome) && !e.biomesRidden.contains(biome) { e.biomesRidden.append(biome) }
        e.biomesRidden.removeAll { a.biomesRidden.contains($0) && !b.biomesRidden.contains($0) }
        // The log merges by taking the larger of everything, so this device's entry holds the whole of it as it is now.
        if a.courses != b.courses { e.courses = b.courses }
        if a.challengeDoneOn != b.challengeDoneOn { e.challengeDoneOn = b.challengeDoneOn }
        if a.streakDays != b.streakDays || a.lastRideDay != b.lastRideDay {
            e.streakDays = b.streakDays
            e.lastRideDay = b.lastRideDay
            entry.stamps.streak = stamp
        }
        for id in Set(a.form.keys).union(b.form.keys) where a.form[id] != b.form[id] {
            e.form[id] = b.form[id]
            entry.stamps.form[id] = b.form[id] == nil ? nil : stamp
        }
        if a.kit != b.kit { e.kit = b.kit; entry.stamps.kit = stamp }
        if a.weeklyGoalKm != b.weeklyGoalKm { e.weeklyGoalKm = b.weeklyGoalKm; entry.stamps.goal = stamp }
        entry.progress = e
    }

    private static func copyChanges<K: Hashable, V: Equatable>(_ a: [K: V], _ b: [K: V], into e: inout [K: V]) {
        for key in Set(a.keys).union(b.keys) where a[key] != b[key] { e[key] = b[key] }
    }

    /// A stamp later than any already in the ledger, so a change made now wins even if another device's
    /// clock runs ahead of this one.
    static func nextStamp(after entries: some Sequence<LedgerEntry>, now: Date = Date()) -> Double {
        var latest = 0.0
        for e in entries {
            let s = e.stamps
            latest = max(latest, s.streak, s.kit, s.goal, s.form.values.max() ?? 0)
        }
        return max(now.timeIntervalSince1970, latest + 0.001)
    }

    /// `DailyChallenge.dayKey` ("2026-11-8") as a number that sorts by date; -1 for none.
    static func dayOrder(_ key: String?) -> Int {
        guard let parts = key?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3 else { return -1 }
        return parts[0] * 10_000 + parts[1] * 100 + parts[2]
    }
}

// MARK: - iCloud

public enum CloudStatus: Equatable, Sendable {
    /// Signed in to iCloud: progress is shared by every device on the account.
    case syncing
    /// No iCloud account on this device.
    case signedOut
    /// This build can't use iCloud (it was built without the entitlement).
    case unavailable
}

/// Where ledger entries are shared. iCloud in the app; an in-memory stand-in in the tests.
@MainActor protocol ProgressCloud: AnyObject {
    var status: CloudStatus { get }
    /// Every device's entry in the cloud, by device id.
    func entries() -> [String: Data]
    func put(_ data: Data, device: String)
    /// Calls back when another device's entry arrives or the iCloud account changes.
    func observe(_ onChange: @escaping @MainActor () -> Void)
}

/// iCloud's key-value store: one key per device, `progress.<device id>`.
@MainActor final class ICloudProgress: ProgressCloud {
    static let keyPrefix = "progress."
    private let kvs = NSUbiquitousKeyValueStore.default
    private let entitled: Bool
    private var observers: [NSObjectProtocol] = []

    init() {
        // Fetches anything waiting; false means the app has no key-value store entitlement.
        entitled = kvs.synchronize()
    }

    var status: CloudStatus {
        guard entitled else { return .unavailable }
        return FileManager.default.ubiquityIdentityToken == nil ? .signedOut : .syncing
    }

    func entries() -> [String: Data] {
        var out: [String: Data] = [:]
        for (key, value) in kvs.dictionaryRepresentation where key.hasPrefix(Self.keyPrefix) {
            if let data = value as? Data { out[String(key.dropFirst(Self.keyPrefix.count))] = data }
        }
        return out
    }

    func put(_ data: Data, device: String) {
        kvs.set(data, forKey: Self.keyPrefix + device)
        kvs.synchronize()
    }

    func observe(_ onChange: @escaping @MainActor () -> Void) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: kvs, queue: .main) { note in
            if note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int == NSUbiquitousKeyValueStoreQuotaViolationChange {
                print("[progress] iCloud key-value store is full; this device keeps its own copy")
            }
            MainActor.assumeIsolated { onChange() }
        })
        observers.append(center.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onChange() }
        })
    }
}

// MARK: - This device's id

/// The id of this device's ledger entry: a UUID made on first launch and kept in UserDefaults.
///
/// A reinstall clears UserDefaults and the app's files, so it gets a fresh id and a fresh, empty entry;
/// the old entry stays in iCloud and still counts, so nothing is lost, and nothing is counted twice.
/// (Reusing the old id after a reinstall would risk writing an empty entry over it before iCloud had
/// delivered it.) A backup restored onto a second device would bring the same id with it, and two
/// devices writing one entry would overwrite each other's XP, so the id is also kept in this device's
/// Keychain, "this device only" (never restored onto another device): if it's missing there, this is a
/// copy, and it takes a new id. Its old entry is then kept as another device's (see `LedgerFile.device`).
enum DeviceID {
    private static let key = "bikar.progress.device"
    private static let markedKey = "bikar.progress.deviceMarked"

    static func current(_ defaults: UserDefaults = .standard) -> String {
        if let id = defaults.string(forKey: key) {
            // Only trust a missing marker if it was ever written: the Keychain can be unavailable.
            guard defaults.bool(forKey: markedKey) else { return id }
            switch Marker.read() {
            case .found(let m) where m == id: return id
            case .unreadable: return id
            case .found, .missing: break
            }
        }
        let id = UUID().uuidString
        defaults.set(id, forKey: key)
        defaults.set(Marker.write(id), forKey: markedKey)
        return id
    }

    private enum Marker {
        enum Read { case found(String), missing, unreadable }

        private static var query: [String: Any] {
            [kSecClass as String: kSecClassGenericPassword,
             kSecAttrService as String: Keychain.service,
             kSecAttrAccount as String: "progress.device"]
        }

        static func read() -> Read {
            var q = query
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            switch SecItemCopyMatching(q as CFDictionary, &out) {
            case errSecSuccess:
                guard let data = out as? Data, let s = String(data: data, encoding: .utf8) else { return .missing }
                return .found(s)
            case errSecItemNotFound: return .missing
            default: return .unreadable
            }
        }

        static func write(_ id: String) -> Bool {
            SecItemDelete(query as CFDictionary)
            var add = query
            add[kSecValueData as String] = Data(id.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
    }
}
