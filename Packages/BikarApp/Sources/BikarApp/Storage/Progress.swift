import Foundation
import Observation
import BikarCore

public struct PowerBest: Codable, Hashable, Sendable {
    public var watts: Double
    public var date: Date
}

struct SegmentBest: Codable, Hashable, Sendable {
    var time: Double
    var date: Date
}

/// Everything you've earned: XP and level, badges, power and segment records, your record against each
/// rival (and how much they've raised their game in reply), totals, streaks, and the kit you wear.
public struct Progress: Codable, Hashable, Sendable {
    public var xp = 0
    public var badges: [String: Date] = [:]
    public var powerRecords: [Int: PowerBest] = [:]
    var segmentBests: [String: SegmentBest] = [:]
    var courseBests: [String: Double] = [:]
    var headToHead: [String: HeadToHead] = [:]
    var form: [String: Double] = [:]
    public var totalDistance = 0.0
    public var totalAscent = 0.0
    public var totalTime = 0.0
    public var rideCount = 0
    var biomesRidden: [String] = []
    var lastRideDay: String?
    public var streakDays = 0
    public var weeklyGoalKm = 50.0
    public var kit = Kit()
    var challengeDoneOn: String?
    var powerUpsUsed = 0
    /// Your earned racing category: promotions and category points (see `CategoryLadder`).
    var racing = RacingRecord()
    /// World titles won ("2026-11-B": the month's Worlds and the category; `WorldTitle`), with when. Each is the neon
    /// jersey until the next Worlds, and neon cuffs for life.
    var worldTitles: [String: Date] = [:]
    /// Weekly series won ("2026-W45"), with when it was seen: a feat that unlocks a jersey.
    var seriesWins: [String: Date] = [:]
    /// Your threshold's changes (ramp tests, by hand, rises you confirmed), by `FTPChange.id`: the Fitness page's
    /// history, and when a training plan's retest clock starts. Each device keeps the ones made on it.
    var ftpChanges: [String: FTPChange] = [:]
    /// Your rides on each map's courses (docs/ledger.md): how many with a whole lap, the laps, how far, and the days of
    /// the latest. "You've ridden it 14 times" comes from it, and so do the `ridden` records the ledger keeps
    /// (`LedgerFeed`). It merges as `CourseLog.merge` does, so every device holds the same.
    var courses = CourseLog()

    public static let powerWindows = [5, 30, 60, 300, 1200, 3600]
    var level: Int { Levels.level(for: xp) }

    init() {}

    /// Field by field, with a default for anything missing or unreadable, so adding a field in an update
    /// never makes an older file unreadable (and never costs anyone their XP).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Progress()
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
        xp = get(.xp, d.xp)
        badges = get(.badges, d.badges)
        powerRecords = get(.powerRecords, d.powerRecords)
        segmentBests = get(.segmentBests, d.segmentBests)
        courseBests = get(.courseBests, d.courseBests)
        headToHead = get(.headToHead, d.headToHead)
        form = get(.form, d.form)
        totalDistance = get(.totalDistance, d.totalDistance)
        totalAscent = get(.totalAscent, d.totalAscent)
        totalTime = get(.totalTime, d.totalTime)
        rideCount = get(.rideCount, d.rideCount)
        biomesRidden = get(.biomesRidden, d.biomesRidden)
        lastRideDay = get(.lastRideDay, d.lastRideDay)
        streakDays = get(.streakDays, d.streakDays)
        weeklyGoalKm = get(.weeklyGoalKm, d.weeklyGoalKm)
        kit = get(.kit, d.kit)
        challengeDoneOn = get(.challengeDoneOn, d.challengeDoneOn)
        powerUpsUsed = get(.powerUpsUsed, d.powerUpsUsed)
        racing = get(.racing, d.racing)
        worldTitles = get(.worldTitles, d.worldTitles)
        seriesWins = get(.seriesWins, d.seriesWins)
        ftpChanges = get(.ftpChanges, d.ftpChanges)
        courses = get(.courses, d.courses)
    }

    /// The days in a row you've ridden as they stand on `date`: none once a whole day has gone by without a ride
    /// (`streakDays` is only counted again at the next one).
    public func streak(on date: Date = Date()) -> Int {
        ProgressMerge.dayOrder(lastRideDay) >= ProgressMerge.dayOrder(ProgressStore.dayKeyBefore(date)) ? streakDays : 0
    }

    /// Your racing category for a declared FTP and weight (placement), raised by everything you've earned.
    func category(ftp: Double, weightKg: Double) -> CategoryStatus {
        CategoryStatus(racing, placement: RiderCategory.of(ftp: ftp, weightKg: weightKg), weightKg: weightKg)
    }
}

/// The app's racing record (merged across your devices), published by the app's progress store for the parts of
/// the app that have no store at hand: your network card, and the ride with others.
@MainActor enum RacingBook {
    static var record = RacingRecord()
    /// Your records against riders you've raced with others (`RaceRivals`), for the ride's rivals.
    static var rivals: [String: HeadToHead] = [:]
    /// Your world titles (`Progress.worldTitles`): your card claims them, and you wear them (`WorldsBook`).
    static var worldTitles: [String: Date] = [:]
}

/// Saving files so a crash can't cost you them: written atomically (the old file stays until the new one
/// is complete), with the previous version kept as a backup, and an unreadable file moved aside rather
/// than overwritten.
enum SafeFile {
    static func write(_ data: Data, to url: URL, backup: Bool = true) {
        let fm = FileManager.default
        if backup, fm.fileExists(atPath: url.path) {
            let bak = url.appendingPathExtension("bak")
            try? fm.removeItem(at: bak)
            try? fm.copyItem(at: url, to: bak)
        }
        try? data.write(to: url, options: .atomic)
    }

    /// The file, or its backup if the file won't decode. If neither will, the file is moved aside (so it
    /// can still be recovered) and this returns nil.
    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        func decode(_ u: URL) -> T? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        if let v = decode(url) { return v }
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            // Moved aside first, so the next save can't copy it over the good backup.
            let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? fm.moveItem(at: url, to: aside)
        }
        return decode(url.appendingPathExtension("bak"))
    }
}

/// Your progress on this device and, through iCloud, every other device you ride on (see `ProgressSync.swift`).
/// `progress` is every device's ledger entry merged; rides are scored against it, and what they change is
/// recorded into this device's entry, which is saved to `progress-ledger.json` and sent to iCloud.
@MainActor @Observable
public final class ProgressStore {
    /// Your progress across all your devices: what the app shows and awards against.
    public private(set) var progress: Progress
    /// Whether progress is syncing through iCloud.
    public private(set) var cloudStatus: CloudStatus = .unavailable
    @ObservationIgnored private let url: URL
    @ObservationIgnored private let device: String
    @ObservationIgnored private var mine: LedgerEntry
    @ObservationIgnored private var others: [String: LedgerEntry]
    @ObservationIgnored private let cloud: ProgressCloud?
    /// The app's store keeps `RacingBook` up to date; test stores don't.
    @ObservationIgnored private let publishesRacing: Bool
    /// Your declared FTP and weight, for your category's placement and W/kg, when a ride's facts don't carry them
    /// (solo rides). The app's saved profile; tests set their own.
    @ObservationIgnored var rider: () -> RiderProfile? = ProgressStore.savedProfile

    convenience init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(folder: base, device: DeviceID.current(), cloud: ICloudProgress(), publishesRacing: true, starter: .starter)
    }

    /// `starter` is what a rider with nothing saved here starts in; `folder` holds the ledger file; `device` is this device's ledger id; `cloud` is nil to stay local.
    init(folder: URL, device: String, cloud: ProgressCloud?, publishesRacing: Bool = false, starter: Kit? = nil) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("progress-ledger.json")
        self.device = device
        self.cloud = cloud
        self.publishesRacing = publishesRacing
        let fresh = !Self.hasRidden(folder: folder, ledger: url)
        var file = SafeFile.read(LedgerFile.self, from: url) ?? Self.migrate(folder: folder, device: device, to: url)
        if file.device != device {
            // Another install's file (a backup restored here): keep its entry as that device's, start our own.
            if file.mine.rev > file.others[file.device]?.rev ?? -1 { file.others[file.device] = file.mine }
            file = LedgerFile(device: device, others: file.others)
        }
        mine = file.mine
        others = file.others
        if let starter, fresh { mine.start(in: starter) }
        progress = Progress()
        _ = pull()
        // What older versions left in this device's own entry that never counts: gone from the file and from iCloud, which
        // needs a newer entry to take its place.
        if ProgressMerge.tidy(&mine) { mine.rev += 1 }
        progress = ProgressMerge.merge(entries)
        writeFile()
        publishRacing()
        if let cloud {
            cloudStatus = cloud.status
            if mine.rev > 0, mine.rev > cloud.entries()[device].flatMap(LedgerEntry.unpack)?.rev ?? -1 { push() }
            cloud.observe { [weak self] in self?.cloudDidChange() }
        }
    }

    private func publishRacing() {
        if publishesRacing {
            RacingBook.record = progress.racing
            RacingBook.rivals = progress.headToHead.filter { $0.key.hasPrefix(RaceRivals.prefix) }
            RacingBook.worldTitles = progress.worldTitles
        }
    }

    /// Whether there's anything of a rider's here already: a ledger, or an older version's progress, even one that can't be read.
    private static func hasRidden(folder: URL, ledger: URL) -> Bool {
        [ledger, ledger.appendingPathExtension("bak"), folder.appendingPathComponent("progress.json"), folder.appendingPathComponent("progress.json.bak")]
            .contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The profile the app last saved (it keeps it in UserDefaults as JSON).
    nonisolated static func savedProfile() -> RiderProfile? {
        UserDefaults.standard.data(forKey: "bikar.profile").flatMap { try? JSONDecoder().decode(RiderProfile.self, from: $0) }
    }

    /// Older versions keep a single-device `progress.json`: it becomes this device's first ledger entry, so nobody
    /// loses XP. It's then renamed, so it's never counted twice.
    private static func migrate(folder: URL, device: String, to url: URL) -> LedgerFile {
        let legacy = folder.appendingPathComponent("progress.json")
        let fm = FileManager.default
        guard let old = SafeFile.read(Progress.self, from: legacy) else { return LedgerFile(device: device) }
        // Its kit, goal, streak and form date from when it was last saved: on a second device that's also
        // upgrading, the one used most recently wins.
        let saved = (try? fm.attributesOfItem(atPath: legacy.path)[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 1)
        var mine = LedgerEntry()
        mine.rev = 1
        mine.progress = old
        mine.stamps = LedgerEntry.Stamps(all: saved.timeIntervalSince1970, rivals: old.form.keys)
        let file = LedgerFile(device: device, mine: mine)
        guard let data = try? JSONEncoder().encode(file) else { return file }
        SafeFile.write(data, to: url)
        for (from, to) in [("progress.json", "progress.migrated.json"), ("progress.json.bak", "progress.migrated.json.bak")] {
            let src = folder.appendingPathComponent(from), dst = folder.appendingPathComponent(to)
            guard fm.fileExists(atPath: src.path) else { continue }
            try? fm.removeItem(at: dst)
            try? fm.moveItem(at: src, to: dst)
        }
        return file
    }

    private var entries: [String: LedgerEntry] {
        var all = others
        all[device] = mine
        return all
    }

    /// Takes in other devices' newer entries from the cloud. Returns whether anything changed.
    private func pull() -> Bool {
        guard let cloud else { return false }
        var changed = false
        for (id, data) in cloud.entries() {
            guard let e = LedgerEntry.unpack(data) else { continue }
            if id == device {
                // Our own entry, newer than our file: the file was lost or fell back to its backup.
                if e.rev > mine.rev { mine = e; changed = true }
            } else if e.rev > others[id]?.rev ?? -1 {
                others[id] = e
                changed = true
            }
        }
        return changed
    }

    /// Another device's progress arrived, or the iCloud account changed.
    func cloudDidChange() {
        cloudStatus = cloud?.status ?? .unavailable
        guard pull() else { return }
        progress = ProgressMerge.merge(entries)
        writeFile()
        publishRacing()
    }

    /// Records the change from `before` to `after` (both merged views) into this device's entry, then
    /// saves it here and sends it to iCloud.
    private func commit(from before: Progress, to after: Progress) {
        let stamp = ProgressMerge.nextStamp(after: entries.values)
        ProgressMerge.record(from: before, to: after, into: &mine, stamp: stamp)
        mine.rev += 1
        progress = ProgressMerge.merge(entries)
        writeFile()
        push()
        publishRacing()
    }

    private func writeFile() {
        guard let data = try? JSONEncoder().encode(LedgerFile(device: device, mine: mine, others: others)) else { return }
        SafeFile.write(data, to: url)
    }

    private func push() {
        guard let cloud, let data = mine.cloudData() else { return }
        cloud.put(data, device: device)
    }

    public var level: Int { progress.level }
    public var title: String { Levels.title(level) }

    func setKit(_ kit: Kit) { var p = progress; p.kit = kit; commit(from: progress, to: p) }
    /// For tests: put a snapshot back. This device's entry takes the difference, so with no other
    /// device's progress in the ledger, `progress` becomes exactly `p`.
    func restore(_ p: Progress) { commit(from: progress, to: p) }
    func setWeeklyGoal(_ km: Double) { var p = progress; p.weeklyGoalKm = km; commit(from: progress, to: p) }

    /// Keeps a change of threshold (`FitnessStore.ftpChanged`), in place of `replacing` (a change by hand moments
    /// before, which it updates).
    func recordFTP(_ change: FTPChange, replacing: FTPChange? = nil) {
        var p = progress
        if let replacing { p.ftpChanges[replacing.id] = nil }
        p.ftpChanges[change.id] = change
        commit(from: progress, to: p)
    }

    /// Jersey designs you've unlocked so far, by level and by feat (`JerseyCatalogue`).
    var unlockedPatterns: [JerseyPattern] {
        JerseyCatalogue.shared.unlocked(progress.jerseyFacts).map(\.id)
    }

    /// Counts a saved ride on a map's course into the course log (`CourseLog.apply`), on this device and, through
    /// iCloud, every other. The record the ledger is to keep for it, or nil for a ride without a whole lap.
    @discardableResult
    func count(_ ride: CourseRide) -> RiddenMsg? {
        var p = progress
        guard let message = p.courses.apply(ride: ride)?.message else { return nil }
        commit(from: progress, to: p)
        return message
    }

    public func record(against botID: String) -> HeadToHead { progress.headToHead[botID] ?? HeadToHead() }
    public func form(for botID: String) -> Double { progress.form[botID] ?? 0 }
    func powerRecord(_ window: Int) -> Double? { progress.powerRecords[window]?.watts }
    func segmentBest(_ key: String) -> Double? { progress.segmentBests[key]?.time }

    /// The rival who has beaten you most.
    public var nemesis: String? {
        progress.headToHead.filter { $0.value.losses > $0.value.wins }.max { $0.value.losses - $0.value.wins < $1.value.losses - $1.value.wins }?.key
    }

    // MARK: Rewards

    /// Everything a ride is scored on. Codable so a ride in progress can be checkpointed and scored later.
    struct RideFacts: Codable, Sendable {
        var record: RideRecord
        var segmentKeys: [Int: String]
        var courseKey: String
        var biomes: [Biome]
        var timeOfDay: TimeOfDay
        var weather: Weather
        var isGrandTour: Bool
        var forksTakenAlt: Int
        var powerUpsUsed: Int
        var powerBests: [Int: Double]
        var segments: [SegmentResult]
        var intervals: [IntervalScore]
        /// Riding with others: the category race you finished, for category points (nil otherwise, and in older
        /// checkpoints).
        var categoryRace: CategoryRaceFacts? = nil
        /// Your weight on the day, for W/kg (nil from solo rides: the saved profile's is used).
        var weightKg: Double? = nil
        /// Riding with others: who you beat (true) and who beat you in the race, by rival id (`RaceRivals`).
        var raceRivals: [String: Bool]? = nil
        /// Riding with others: the world title this ride won ("2026-11-B"), by this phone's standings of the Worlds.
        var worldTitle: String? = nil
        /// Riding with others: weekly series this phone's results show you won outright, once they were over.
        var seriesWon: [String]? = nil
        /// The map's course it was ridden on (`RouteDesign.id`) and its whole laps, lap line to lap line, for the
        /// course log (`CourseCounting`). Nil for a ride that isn't on a map's course, and in older checkpoints.
        var designID: String? = nil
        var wholeLaps: Int? = nil
    }

    /// A finish in a calendar category race.
    public struct CategoryRaceFacts: Codable, Sendable, Hashable {
        /// Your category when you raced (the points go to it).
        var category: RiderCategory
        /// The race's category (above yours if you raced up).
        var raced: RiderCategory
        var place: Int
        /// Riders in that category's race, bots included.
        var field: Int
        var points: Int { CategoryLadder.points(place: place, field: field) }
    }

    /// Scores a finished ride: XP, level, badges, records, challenge, rivalries, against your progress on
    /// every device. Records what it changed into this device's ledger entry and saves.
    @discardableResult
    func apply(_ f: RideFacts) -> RideRewards {
        let before = progress
        var p = before
        var r = RideRewards(levelBefore: p.level)
        let rec = f.record
        func add(_ title: String, _ xp: Int) { if xp > 0 { r.lines.append(RewardLine(title: title, xp: xp)) } }

        add(tr("Distance", comment: "Ride results: XP for the distance ridden. Short."), Int(rec.distance / 1000 * 20))
        add(tr("Climbing", comment: "Ride results: XP for the height climbed. Short."), Int(rec.ascent / 8))
        if rec.completed { add(tr("Finished the course"), 60) }
        if let place = rec.placing {
            if place == 1 { add(tr("Won the race"), 120) } else if place <= 3 { add(tr("Podium", comment: "Ride results: XP for finishing in the first three."), 60) }
            let beaten = rec.results.filter { !$0.isUser && $0.position > place }.count
            add(tr("Rivals beaten"), beaten * 20)
        }
        let pbs = f.segments.filter(\.isPB).count
        add(tr("Segment PBs", comment: "Ride results: XP for personal bests on climbs and sprints."), pbs * 40)
        let won = f.segments.filter(\.wonOverall).count
        add(tr("KOMs and sprints won", comment: "Ride results: KOM is king of the mountains (a timed climb)."), won * 80)
        // A workout ridden to the end is worth more the longer it is; the ramp test has a reward of its own.
        if rec.workoutID != nil, rec.completed {
            if rec.ftpEstimate != nil { add(tr("Ramp test", comment: "Ride results: XP for finishing the ramp test (the FTP test)."), 120) } else { add(tr("Workout complete"), 40 + Int(rec.movingTime / 60)) }
        }
        if !f.intervals.isEmpty {
            add(tr("Interval stars"), f.intervals.reduce(0) { $0 + $1.stars } * 10)
            if f.intervals.allSatisfy({ $0.stars == 3 }) { add(tr("Perfect session"), 100) }
        }
        add(tr("Power-ups used"), min(f.powerUpsUsed * 5, 30))
        add(tr("Took the other road", comment: "Ride results: XP for taking the other road at a fork."), f.forksTakenAlt * 30)

        // Power records.
        var prs = 0
        for (w, watts) in f.powerBests where watts > 0 {
            if let old = p.powerRecords[w]?.watts, watts < old + 1 { continue }
            if p.powerRecords[w] == nil && w > Int(rec.movingTime) { continue }
            p.powerRecords[w] = PowerBest(watts: watts, date: rec.date)
            prs += 1
        }
        add(tr("Power records"), prs * 80)

        // Racing category: points from a category race, then a promotion if the points or your power say so.
        // Power counts from this ride and any record set in the last 60 days, against your weight today.
        let weight = f.weightKg ?? rider()?.weightKg
        let placement = weight.map { RiderCategory.of(ftp: rec.ftp, weightKg: $0) } ?? f.categoryRace?.category ?? .d
        let cutoff = rec.date.addingTimeInterval(-CategoryLadder.window)
        func recent(_ w: Int) -> Double {
            max(f.powerBests[w] ?? 0, p.powerRecords[w].map { $0.date >= cutoff ? $0.watts : 0 } ?? 0)
        }
        let race = f.categoryRace
        let ladder = CategoryLadder.apply(p.racing, placement: placement, points: race?.points ?? 0, pointsIn: race?.category,
                                          best20: recent(1200), best5: recent(300), weightKg: weight, on: rec.date)
        p.racing = ladder.record
        if let race, race.points > 0 {
            let have = ladder.record.points[race.category.rawValue] ?? 0
            add(tr("Cat \(race.category.rawValue) points (\(min(have, CategoryLadder.pointsToPromotion))/\(CategoryLadder.pointsToPromotion))", comment: "Ride results: racing category points: %1$@ is the category (A to D), then points so far out of the points to move up."),
                race.points * CategoryLadder.pointXP)
        }
        if ladder.after > ladder.before { add(tr("Promoted to Cat \(ladder.after.rawValue)", comment: "Ride results: %@ is the racing category (A to D)."), CategoryLadder.promotionXP) }

        // Segment bests and course record.
        for s in f.segments {
            guard let key = f.segmentKeys[s.id], ProgressMerge.isRideable(segment: s.time) else { continue }
            if let old = p.segmentBests[key]?.time, s.time >= old { continue }
            p.segmentBests[key] = SegmentBest(time: s.time, date: rec.date)
        }
        if let t = rec.raceTime, rec.completed {
            if let old = p.courseBests[f.courseKey] {
                if t < old { p.courseBests[f.courseKey] = t; r.courseRecord = true; add(tr("Course record"), 100) }
            } else {
                p.courseBests[f.courseKey] = t
            }
        }

        // Rivals from riding with others: the record against each, synced like the solo rivals'.
        for (id, beat) in f.raceRivals ?? [:] {
            var h = p.headToHead[id] ?? HeadToHead()
            if beat { h.wins += 1 } else { h.losses += 1 }
            p.headToHead[id] = h
        }

        // Rivalries: a rival who loses to you raises their game next time, and vice versa.
        // Only solo rivals: a race with others has its own records (`raceRivals`), and its riders' keys are new each time
        // bots fill it.
        if let place = rec.placing, !f.courseKey.hasPrefix("mp|") {
            for row in rec.results where !row.isUser {
                var h = p.headToHead[row.id] ?? HeadToHead()
                let beat = row.position > place
                if beat { h.wins += 1 } else { h.losses += 1 }
                p.headToHead[row.id] = h
                p.form[row.id] = ((p.form[row.id] ?? 0) + (beat ? 0.012 : -0.008)).clamped(-0.05, 0.08)
            }
        }

        // The World Championships: the neon jersey until the next Worlds, neon cuffs for life.
        if let code = f.worldTitle, let title = WorldTitle(code: code), p.worldTitles[title.code] == nil {
            p.worldTitles[title.code] = rec.date
            add(tr("World champion, Cat \(title.category.rawValue)", comment: "Ride results: %@ is the racing category (A to D)."), 500)
            r.unlocked.append(JerseyCatalogue.shared.worn(.worlds).title)
        }
        for s in f.seriesWon ?? [] where p.seriesWins[s] == nil { p.seriesWins[s] = rec.date }

        // Totals, streak, places.
        p.totalDistance += rec.distance
        p.totalAscent += rec.ascent
        p.totalTime += rec.movingTime
        p.rideCount += 1
        p.powerUpsUsed += f.powerUpsUsed
        for b in f.biomes where !p.biomesRidden.contains(b.name) { p.biomesRidden.append(b.name) }
        let today = DailyChallenge.dayKey(rec.date)
        let dayOrder = ProgressMerge.dayOrder(today)
        // A ride recovered after a later one (or saved on another device after a later one) leaves the
        // streak and the last ride day alone.
        if dayOrder >= ProgressMerge.dayOrder(p.lastRideDay) {
            if let last = p.lastRideDay, last != today {
                let yesterday = Self.dayKeyBefore(rec.date)
                p.streakDays = last == yesterday ? p.streakDays + 1 : 1
            } else if p.lastRideDay == nil {
                p.streakDays = 1
            }
            p.lastRideDay = today
        }

        // Daily challenge: that day's, if no later day's is already done.
        if dayOrder > ProgressMerge.dayOrder(p.challengeDoneOn), Self.meets(DailyChallenge.today(rec.date), f) {
            p.challengeDoneOn = today
            r.challengeDone = true
            add(tr("Daily challenge"), DailyChallenge.xp)
        }

        // Badges.
        func earn(_ id: String, _ when: Bool) {
            guard when, p.badges[id] == nil, Badge.find(id) != nil else { return }
            p.badges[id] = rec.date
            r.badges.append(id)
        }
        earn("first_ride", rec.completed)
        earn("first_win", rec.placing == 1)
        earn("podium", (rec.placing ?? 9) <= 3)
        earn("kom", f.segments.contains { $0.kind == .kom && $0.wonOverall })
        earn("sprint_king", f.segments.contains { $0.kind == .sprint && $0.wonOverall })
        earn("road_less_travelled", f.forksTakenAlt > 0)
        earn("night_owl", f.timeOfDay == .night && rec.completed)
        earn("early_bird", f.timeOfDay == .sunrise && rec.completed)
        earn("rain_rider", f.weather == .rain && rec.completed && !f.biomes.contains(.mars))
        earn("martian", f.biomes.contains(.mars) && rec.completed)
        earn("dust_devil", f.biomes.contains(.mars) && f.weather == .rain && rec.completed)
        earn("grand_tourist", f.isGrandTour && rec.completed)
        earn("globetrotter", Set(p.biomesRidden).isSuperset(of: Biome.allCases.map(\.name)))
        earn("century", p.totalDistance >= 100_000)
        earn("everester", p.totalAscent >= 8848)
        earn("big_day", rec.ascent >= 1000)
        earn("iron_legs", rec.tss >= 150)
        earn("perfect_intervals", !f.intervals.isEmpty && f.intervals.allSatisfy { $0.stars == 3 })
        earn("streak_7", p.streakDays >= 7)
        earn("first_workout", rec.workoutID != nil && rec.completed && rec.ftpEstimate == nil)
        earn("ramp_tester", rec.ftpEstimate != nil)
        earn("sprint_star", f.intervals.contains { $0.free == true && $0.stars == 3 })
        earn("boost_junkie", p.powerUpsUsed >= 10)
        if let place = rec.placing {
            for row in rec.results where !row.isUser && row.position > place { earn("beat_\(row.id)", true) }
        }
        add("Badges", r.badges.count * 100)

        p.xp += r.xp
        if p.level >= 10, p.badges["level_10"] == nil {
            p.badges["level_10"] = rec.date
            r.badges.append("level_10")
            p.xp += 100
            if let i = r.lines.firstIndex(where: { $0.title == "Badges" }) { r.lines[i].xp += 100 } else { r.lines.append(RewardLine(title: "Badges", xp: 100)) }
        }
        r.levelAfter = p.level
        // Jerseys this ride unlocked: by the level it took you to, and by feats (100 rides, Everest, a win, a series).
        r.unlocked += JerseyCatalogue.shared.newlyUnlocked(from: before.jerseyFacts, to: p.jerseyFacts).map(\.name)
        commit(from: before, to: p)
        return r
    }

    private static func meets(_ c: DailyChallenge, _ f: RideFacts) -> Bool {
        let rec = f.record
        switch c.goal {
        case .win: return rec.placing == 1
        case .podium: return (rec.placing ?? 9) <= 3
        case .beat(let id):
            guard let place = rec.placing, let row = rec.results.first(where: { $0.id == id }) else { return false }
            return row.position > place
        case .distance(let m): return rec.distance >= m
        case .ascent(let m): return rec.ascent >= m
        case .takeFork: return f.forksTakenAlt > 0
        case .segmentWin: return f.segments.contains(where: \.wonOverall)
        case .night: return f.timeOfDay == .night && rec.completed
        case .rain: return f.weather == .rain && rec.completed
        case .perfectIntervals: return !f.intervals.isEmpty && f.intervals.allSatisfy { $0.stars == 3 }
        case .mars: return f.biomes.contains(.mars) && rec.completed
        }
    }

    /// The day before `date`'s, named as `DailyChallenge.dayKey` names days. By the calendar, not 24 hours back: the
    /// days the clocks change are 23 or 25 hours long, and a ride just after midnight would otherwise look two days
    /// on from the last (or the same day).
    nonisolated static func dayKeyBefore(_ date: Date, calendar cal: Calendar = .current) -> String {
        let before = cal.date(byAdding: .day, value: -1, to: date) ?? date.addingTimeInterval(-86_400)
        let c = cal.dateComponents([.year, .month, .day], from: before)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Kilometres ridden since Monday, wherever the week starts in the rider's region (Sunday in the US).
    public func weekDistance(_ rides: [RideRecord], now: Date = Date(), calendar: Calendar = .current) -> Double {
        var cal = calendar
        cal.firstWeekday = 2
        guard let start = cal.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        return rides.filter { $0.date >= start }.reduce(0) { $0 + $1.distance } / 1000
    }

    public var challengeDoneToday: Bool { progress.challengeDoneOn == DailyChallenge.dayKey() }
}
