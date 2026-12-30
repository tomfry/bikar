import Foundation
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// iCloud in memory: one store shared by every "device". Offline, writes wait until it's back online.
@MainActor final class MemoryCloud: ProgressCloud {
    var status: CloudStatus = .syncing
    var online = true { didSet { if online && !oldValue { stored.merge(pending) { $1 }; pending = [:]; notify() } } }
    private(set) var stored: [String: Data] = [:]
    private var pending: [String: Data] = [:]
    private var observers: [@MainActor () -> Void] = []

    func entries() -> [String: Data] { stored }
    func put(_ data: Data, device: String) {
        if online { stored[device] = data; notify() } else { pending[device] = data }
    }
    func observe(_ onChange: @escaping @MainActor () -> Void) { observers.append(onChange) }
    private func notify() { for o in observers { o() } }

    func entry(_ device: String) -> LedgerEntry? { stored[device].flatMap(LedgerEntry.unpack) }
}

/// A fresh folder per "device", removed at the end of the test.
final class TempFolders {
    private var made: [URL] = []
    func make() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        made.append(url)
        return url
    }
    deinit { for u in made { try? FileManager.default.removeItem(at: u) } }
}

/// A ride to score: a placing against Mara, a KOM, some power.
func sampleFacts(distance: Double = 20_000, placing: Int? = 1, date: Date = Date(), kom: Double = 200,
                 power5s: Double = 600, segmentKey: String = "k0", course: String = "course-a") -> ProgressStore.RideFacts {
    let results = [ResultRow(id: "you", name: "Sam", emoji: "🫵", colorHex: 0, isUser: true, time: 1500, position: placing ?? 1),
                   ResultRow(id: "mara", name: "Mara", emoji: "🐐", colorHex: 0, isUser: false, time: 1520, position: placing == 1 ? 2 : 1)]
    let rec = RideRecord(id: UUID(), date: date, courseName: "Test Road", courseSubtitle: "Hilly · 30 min", courseType: .hilly,
                         movingTime: 1800, distance: distance, ascent: 300, avgPower: 220, normalizedPower: 230, maxPower: 500,
                         avgCadence: 90, avgHR: nil, maxHR: nil, kilojoules: 400, tss: 60, intensityFactor: 0.9, ftp: 250,
                         placing: placing, fieldSize: 2, raceTime: placing == nil ? nil : 1500, results: results, completed: placing != nil)
    return ProgressStore.RideFacts(record: rec, segmentKeys: [0: segmentKey], courseKey: course, biomes: [.coast], timeOfDay: .day,
                                   weather: .clear, isGrandTour: false, forksTakenAlt: 0, powerUpsUsed: 1,
                                   powerBests: [5: power5s, 60: 300],
                                   segments: [SegmentResult(id: 0, kind: .kom, name: "Hill", time: kom, previousBest: nil, leaderName: "Mara",
                                                            leaderTime: kom + 10, wonOverall: true)],
                                   intervals: [])
}

@MainActor
struct ProgressSyncTests {
    let folders = TempFolders()

    /// A new rider starts in the starter kit; nobody who's been here before has theirs changed.
    @Test func onlyANewRiderStartsInTheStarterKit() throws {
        let cloud = MemoryCloud()
        let new = folders.make()
        #expect(ProgressStore(folder: new, device: "a", cloud: nil, starter: .starter).progress.kit == .starter)
        #expect(ProgressStore(folder: new, device: "a", cloud: nil, starter: .starter).progress.kit == .starter, "and keeps it")
        // A ledger from before, its kit never touched.
        let old = folders.make()
        _ = ProgressStore(folder: old, device: "a", cloud: nil)
        #expect(ProgressStore(folder: old, device: "a", cloud: nil, starter: .starter).progress.kit == Kit())
        // An old single-device file with no kit in it at all.
        let older = folders.make()
        try Data(#"{"xp": 300}"#.utf8).write(to: older.appendingPathComponent("progress.json"))
        #expect(ProgressStore(folder: older, device: "a", cloud: nil, starter: .starter).progress.kit == Kit())
        // A second device of someone who never changed theirs, before and after iCloud arrives, whichever id sorts last.
        let phone = ProgressStore(folder: folders.make(), device: "m", cloud: cloud)
        phone.setWeeklyGoal(70)
        for id in ["a", "z"] { #expect(ProgressStore(folder: folders.make(), device: id, cloud: cloud, starter: .starter).progress.kit == Kit(), "\(id)") }
        // Your own choice always wins.
        let mine = ProgressStore(folder: folders.make(), device: "b", cloud: nil, starter: .starter)
        mine.setKit(Kit())
        #expect(mine.progress.kit == Kit())
    }

    @Test func theStarterKitIsOneALevelOneRiderMayWear() {
        #expect(JerseyCatalogue.shared.design(Kit.starter.pattern)?.unlock == .level(1))
        #expect(Kit.starter.pattern != .solid)
    }

    /// A bot in your colour is drawn in its trim instead, and one that isn't is left alone.
    @Test func aBotInYourColourIsDrawnApart() {
        let you = RiderLook(jersey: 0x22E4FF)
        let twin = RiderLook(jersey: 0x22E4FF, accent: 0xFFFFFF).apart(from: you)
        #expect(twin.jersey == 0xFFFFFF && twin.accent == 0x22E4FF)
        #expect(RiderLook(jersey: 0x22E4FF, accent: 0x20E0FF).apart(from: you).jersey == RiderLook.Plain.shorts)
        let red = RiderLook(jersey: 0xE0203A)
        #expect(red.apart(from: you) == red)
    }

    @Test func twoDevicesRidingOfflineBothKeepTheirXP() {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        cloud.online = false
        let a = phone.apply(sampleFacts(distance: 20_000))
        let b = pad.apply(sampleFacts(distance: 30_000))
        #expect(phone.progress.xp == a.xp)
        #expect(pad.progress.xp == b.xp)

        cloud.online = true
        #expect(phone.progress.xp == a.xp + b.xp)
        #expect(pad.progress.xp == a.xp + b.xp)
        #expect(phone.progress.rideCount == 2)
        #expect(phone.progress.totalDistance == 50_000)
        #expect(phone.record(against: "mara").wins == 2)
        #expect(phone.progress == pad.progress)
        // Each device wrote only its own share.
        #expect(cloud.entry("phone")?.progress.xp == a.xp)
        #expect(cloud.entry("pad")?.progress.xp == b.xp)
    }

    @Test func ridesAreScoredAgainstEveryDevicesProgress() {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        let first = phone.apply(sampleFacts(kom: 200, power5s: 600))
        #expect(first.badges.contains("first_win"))
        #expect(pad.progress.xp == first.xp)

        // The iPad already knows about the phone's win, KOM time and 5 s power.
        let second = pad.apply(sampleFacts(kom: 210, power5s: 590))
        #expect(!second.badges.contains("first_win"))
        #expect(!second.lines.contains { $0.title == "Power records" })
        #expect(pad.progress.segmentBests["k0"]?.time == 200)
        #expect(phone.progress.xp == first.xp + second.xp)
        #expect(pad.progress.level == Levels.level(for: first.xp + second.xp))
        // The iPad's entry doesn't repeat the phone's badge or records.
        #expect(cloud.entry("pad")?.progress.badges["first_win"] == nil)
        #expect(cloud.entry("pad")?.progress.powerRecords[5] == nil)
    }

    /// A badge whose symbol the system hasn't got shows an empty ring ("100.circle.fill", say, isn't one).
    @Test func everyBadgeHasItsPicture() {
        for b in Badge.all { #expect(UIImage(systemName: b.symbol) != nil, "\(b.id): \(b.symbol)") }
    }

    @Test func mergeTakesTheBestRecordsAndEveryBadge() {
        let d1 = Date(timeIntervalSince1970: 1_700_000_000), d2 = d1.addingTimeInterval(86_400)
        var a = LedgerEntry(), b = LedgerEntry()
        a.progress.xp = 1000
        a.progress.powerRecords = [5: PowerBest(watts: 600, date: d1), 60: PowerBest(watts: 400, date: d1)]
        a.progress.segmentBests = ["s": SegmentBest(time: 200, date: d1)]
        a.progress.courseBests = ["c": 1500]
        a.progress.badges = ["first_ride": d2, "kom": d1]
        a.progress.biomesRidden = ["Coast"]
        a.progress.headToHead = ["mara": HeadToHead(wins: 2, losses: 1)]
        a.progress.lastRideDay = "2026-11-7"; a.progress.streakDays = 3; a.progress.challengeDoneOn = "2026-11-7"
        a.progress.kit.colorHex = 0xFF0000; a.stamps.kit = 10
        a.progress.weeklyGoalKm = 80; a.stamps.goal = 30
        b.progress.xp = 500
        b.progress.powerRecords = [5: PowerBest(watts: 650, date: d2), 60: PowerBest(watts: 380, date: d2)]
        b.progress.segmentBests = ["s": SegmentBest(time: 190, date: d2)]
        b.progress.courseBests = ["c": 1550]
        b.progress.badges = ["first_ride": d1, "podium": d2]
        b.progress.biomesRidden = ["Mars", "Coast"]
        b.progress.headToHead = ["mara": HeadToHead(wins: 1, losses: 3)]
        // "2026-11-10" sorts before "2026-11-7" as text; it's the later day.
        b.progress.lastRideDay = "2026-11-10"; b.progress.streakDays = 1; b.progress.challengeDoneOn = "2026-11-10"
        b.progress.kit.colorHex = 0x0000FF; b.stamps.kit = 20
        b.progress.weeklyGoalKm = 120; b.stamps.goal = 5

        let m = ProgressMerge.merge(["a": a, "b": b])
        #expect(m.xp == 1500)
        #expect(m.powerRecords[5] == PowerBest(watts: 650, date: d2))
        #expect(m.powerRecords[60] == PowerBest(watts: 400, date: d1))
        #expect(m.segmentBests["s"]?.time == 190)
        #expect(m.courseBests["c"] == 1500)
        #expect(m.badges == ["first_ride": d1, "kom": d1, "podium": d2])
        #expect(Set(m.biomesRidden) == ["Coast", "Mars"])
        #expect(m.biomesRidden.count == 2)
        #expect(m.headToHead["mara"] == HeadToHead(wins: 3, losses: 4))
        #expect(m.lastRideDay == "2026-11-10")
        #expect(m.streakDays == 1)
        #expect(m.challengeDoneOn == "2026-11-10")
        #expect(m.kit.colorHex == 0x0000FF)
        #expect(m.weeklyGoalKm == 80)
        // The same answer whichever device merges.
        #expect(ProgressMerge.merge(["b": b, "a": a]) == m)
    }

    @Test func kitAndGoalFollowTheLatestChange() {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        var kit = phone.progress.kit
        kit.colorHex = 0xFF2E88
        phone.setKit(kit)
        #expect(pad.progress.kit.colorHex == 0xFF2E88)
        kit.colorHex = 0x3DFF9A
        pad.setKit(kit)
        #expect(phone.progress.kit.colorHex == 0x3DFF9A)
        phone.setWeeklyGoal(120)
        #expect(pad.progress.weeklyGoalKm == 120)
        // Riding doesn't undo another device's kit.
        pad.apply(sampleFacts())
        #expect(phone.progress.kit.colorHex == 0x3DFF9A)
    }

    @Test func aChangeWinsEvenIfAnotherDevicesClockIsAhead() {
        var ahead = LedgerEntry()
        ahead.stamps.kit = Date().timeIntervalSince1970 + 3600
        let stamp = ProgressMerge.nextStamp(after: [ahead])
        #expect(stamp > ahead.stamps.kit)
    }

    @Test func anOldProgressFileBecomesThisDevicesFirstEntry() throws {
        let cloud = MemoryCloud()
        let phoneFolder = folders.make(), padFolder = folders.make()
        var old = Progress()
        old.xp = 1234
        old.rideCount = 9
        old.badges = ["first_ride": Date(timeIntervalSince1970: 1_700_000_000)]
        old.kit.colorHex = 0xFFE45E
        try JSONEncoder().encode(old).write(to: phoneFolder.appendingPathComponent("progress.json"))
        var padOld = Progress()
        padOld.xp = 500
        padOld.rideCount = 2
        try JSONEncoder().encode(padOld).write(to: padFolder.appendingPathComponent("progress.json"))

        let phone = ProgressStore(folder: phoneFolder, device: "phone", cloud: cloud)
        #expect(phone.progress.xp == 1234)
        #expect(phone.progress.badges["first_ride"] != nil)
        #expect(phone.progress.kit.colorHex == 0xFFE45E)
        #expect(cloud.entry("phone")?.progress.xp == 1234)
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: phoneFolder.appendingPathComponent("progress.json").path))
        #expect(fm.fileExists(atPath: phoneFolder.appendingPathComponent("progress.migrated.json").path))
        #expect(fm.fileExists(atPath: phoneFolder.appendingPathComponent("progress-ledger.json").path))

        // Opened again: migrated once, not twice.
        #expect(ProgressStore(folder: phoneFolder, device: "phone", cloud: cloud).progress.xp == 1234)

        // A second device upgrading adds its own.
        let pad = ProgressStore(folder: padFolder, device: "pad", cloud: cloud)
        #expect(pad.progress.xp == 1734)
        #expect(pad.progress.rideCount == 11)
        #expect(phone.progress.xp == 1734)
    }

    @Test func aLedgerCopiedToAnotherDeviceIsntCountedTwice() {
        let cloud = MemoryCloud()
        let folder = folders.make()
        let original = ProgressStore(folder: folder, device: "phone", cloud: cloud)
        let first = original.apply(sampleFacts())
        // The same files under a new id: a backup restored onto another device.
        let copy = ProgressStore(folder: folder, device: "new-phone", cloud: cloud)
        #expect(copy.progress.xp == first.xp)
        let second = copy.apply(sampleFacts(placing: 2))
        #expect(copy.progress.xp == first.xp + second.xp)
        #expect(cloud.entry("new-phone")?.progress.xp == second.xp)
        #expect(cloud.entry("phone")?.progress.xp == first.xp)
        // Without iCloud too: the copied entry is kept as another device's.
        let offline = ProgressStore(folder: folder, device: "third", cloud: nil)
        #expect(offline.progress.xp == first.xp + second.xp)
    }

    @Test func aLostLedgerFileComesBackFromICloud() throws {
        let cloud = MemoryCloud()
        let folder = folders.make()
        let store = ProgressStore(folder: folder, device: "phone", cloud: cloud)
        let r = store.apply(sampleFacts())
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        let again = ProgressStore(folder: folder, device: "phone", cloud: cloud)
        #expect(again.progress.xp == r.xp)
        // And carries on from there rather than starting over.
        let r2 = again.apply(sampleFacts(placing: 2))
        #expect(cloud.entry("phone")?.progress.xp == r.xp + r2.xp)
    }

    @Test func withoutICloudProgressStaysOnTheDevice() {
        let folder = folders.make()
        let store = ProgressStore(folder: folder, device: "phone", cloud: nil)
        let r = store.apply(sampleFacts())
        #expect(store.cloudStatus == .unavailable)
        #expect(ProgressStore(folder: folder, device: "phone", cloud: nil).progress.xp == r.xp)
    }

    @Test func aRideFromAnEarlierDayLeavesTheStreakAlone() {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        let today = Date()
        store.apply(sampleFacts(date: today))
        let streak = store.progress.streakDays
        store.apply(sampleFacts(date: today.addingTimeInterval(-86_400)))
        #expect(store.progress.lastRideDay == DailyChallenge.dayKey(today))
        #expect(store.progress.streakDays == streak)
        #expect(store.progress.rideCount == 2)
    }

    @Test func aStreakIsOverOnceADayGoesByWithoutARide() throws {
        let cal = Calendar.current
        let ride = try #require(cal.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 18)))
        var p = Progress()
        #expect(p.streak(on: ride) == 0)
        p.lastRideDay = DailyChallenge.dayKey(ride)
        p.streakDays = 4
        func after(_ days: Int) throws -> Int { p.streak(on: try #require(cal.date(byAdding: .day, value: days, to: ride))) }
        #expect(try after(0) == 4)
        #expect(try after(1) == 4, "today's ride can still carry it on")
        #expect(try after(2) == 0)
        #expect(try after(30) == 0)
        #expect(try after(-1) == 4, "home across the date line")
    }

    /// The day the clocks go forward is 23 hours long: a ride just after midnight the next day still follows on from
    /// it, and the day before a 25-hour day is still the day before.
    @Test func theDayBeforeIsByTheCalendarWhenTheClocksChange() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) throws -> Date {
            try #require(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min)))
        }
        // 29 March 2026 is 23 hours long in London; 25 October 2026 is 25.
        #expect(ProgressStore.dayKeyBefore(try at(2026, 3, 30, 0, 30), calendar: cal) == "2026-3-29")
        #expect(ProgressStore.dayKeyBefore(try at(2026, 10, 25, 23, 30), calendar: cal) == "2026-10-24")
        #expect(ProgressStore.dayKeyBefore(try at(2026, 10, 26, 0, 30), calendar: cal) == "2026-10-25")
    }

    /// "Since Monday", even where the calendar's week starts on Sunday.
    @Test func theWeeksDistanceCountsFromMonday() throws {
        var us = Calendar(identifier: .gregorian)
        us.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        us.firstWeekday = 1
        func ride(_ day: Int, km: Double) throws -> RideRecord {
            let date = try #require(us.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 12)))
            return RideRecord(id: UUID(), date: date, courseName: "Test", courseSubtitle: "", courseType: .hilly, movingTime: 1800,
                              distance: km * 1000, ascent: 0, avgPower: 200, normalizedPower: 200, maxPower: 300, avgCadence: 90,
                              avgHR: nil, maxHR: nil, kilojoules: 360, tss: 40, intensityFactor: 0.8, ftp: 250, placing: nil,
                              fieldSize: 1, raceTime: nil, results: [], completed: true)
        }
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        // Sunday 15 November 2026: Monday 9th's ride counts, Sunday 8th's doesn't.
        let sunday = try #require(us.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 18)))
        let rides = [try ride(8, km: 50), try ride(9, km: 20), try ride(14, km: 10)]
        #expect(abs(store.weekDistance(rides, now: sunday, calendar: us) - 30) < 0.001)
    }

    @Test func restorePutsASnapshotBack() {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: MemoryCloud())
        let before = store.progress
        store.apply(sampleFacts())
        store.restore(before)
        #expect(store.progress == before)
    }

    @Test func aBigEntryIsTrimmedToFitICloud() throws {
        var e = LedgerEntry()
        e.progress.xp = 99_999
        for i in 0..<6000 {
            e.progress.segmentBests["hilly|vo2|45|hard|\(UInt64.random(in: 1...9_999_999))|seg\(i)"] =
                SegmentBest(time: Double.random(in: 30...900), date: Date(timeIntervalSince1970: 1_700_000_000 + Double(i)))
        }
        let data = try #require(e.cloudData())
        #expect(data.count <= LedgerEntry.cloudBudget)
        let back = try #require(LedgerEntry.unpack(data))
        #expect(back.progress.xp == 99_999)
        #expect(back.progress.segmentBests.count < 6000)
        // The newest bests are the ones kept.
        #expect(back.progress.segmentBests.values.map(\.date).min()! > Date(timeIntervalSince1970: 1_700_000_000))
    }

    // MARK: What older versions left behind

    private static func key(_ i: Int) -> String { String(repeating: "0", count: 60) + String(format: "%04x", i) }

    /// Races with others that bots fill bring riders with new keys each time: none is kept as a solo rival, and iCloud's
    /// copy keeps the segment bests.
    @Test func racesWithOthersKeepNoRecordUnderRidersKeys() throws {
        let cloud = MemoryCloud()
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        store.apply(sampleFacts())
        for i in 0..<40 {
            var f = sampleFacts(course: "mp|lakeside")
            f.segments = []
            f.record.results = [f.record.results[0]] + (0..<23).map { k in
                ResultRow(id: Self.key(i * 23 + k), name: "Bot", emoji: "", colorHex: 0, isUser: false, time: 1600, position: k + 2)
            }
            f.raceRivals = ["race:cast:mara": true]
            store.apply(f)
        }
        #expect(Set(store.progress.headToHead.keys) == ["mara", "race:cast:mara"])
        #expect(store.progress.headToHead["race:cast:mara"]?.wins == 40)
        #expect(Set(store.progress.form.keys) == ["mara"])
        let sent = try #require(cloud.entry("phone"))
        #expect(sent.progress.segmentBests["k0"]?.time == 200)
    }

    /// Keys and impossible segment bests already saved go from this device's entry, here and in iCloud, and are left out
    /// of an entry another device on an older version goes on sending.
    @Test func whatOlderVersionsSavedByMistakeIsClearedOut() throws {
        let cloud = MemoryCloud(), folder = folders.make()
        func entry(rev: Int, real: Double) -> LedgerEntry {
            var e = LedgerEntry()
            e.rev = rev
            e.progress.xp = 500
            e.progress.headToHead = ["mara": HeadToHead(wins: 2, losses: 1), Self.key(1): HeadToHead(wins: 1, losses: 0)]
            e.progress.form = ["mara": 0.02, Self.key(1): 0.012]
            e.stamps.form = ["mara": 5, Self.key(1): 6]
            e.progress.segmentBests = ["solo|ride|x|seg@100": SegmentBest(time: 0.05, date: Date(timeIntervalSince1970: 1_790_000_000)),
                                       "k": SegmentBest(time: real, date: Date(timeIntervalSince1970: 1_790_000_000))]
            return e
        }
        try JSONEncoder().encode(LedgerFile(device: "phone", mine: entry(rev: 7, real: 200))).write(to: folder.appendingPathComponent("progress-ledger.json"))
        let mine = try #require(entry(rev: 7, real: 200).cloudData())
        cloud.put(mine, device: "phone")
        var pad = entry(rev: 3, real: 190)
        pad.progress.segmentBests["solo|ride|x|seg@100"] = SegmentBest(time: 200, date: Date(timeIntervalSince1970: 1_790_000_000))
        let theirs = try #require(pad.cloudData())
        cloud.put(theirs, device: "pad")

        let store = ProgressStore(folder: folder, device: "phone", cloud: cloud)
        #expect(store.progress.xp == 1000)
        #expect(store.progress.headToHead == ["mara": HeadToHead(wins: 4, losses: 2)])
        #expect(Set(store.progress.form.keys) == ["mara"])
        #expect(store.progress.segmentBests["solo|ride|x|seg@100"]?.time == 200, "the real time, not the one no ride could beat")
        #expect(store.progress.segmentBests["k"]?.time == 190)
        let sent = try #require(cloud.entry("phone"))
        #expect(sent.rev == 8 && sent.progress.xp == 500, "a newer entry, which older versions take as any other")
        #expect(Set(sent.progress.headToHead.keys) == ["mara"] && Set(sent.stamps.form.keys) == ["mara"])
        #expect(Set(sent.progress.segmentBests.keys) == ["k"])
        // Once: opened again, there's nothing to clear.
        _ = ProgressStore(folder: folder, device: "phone", cloud: cloud)
        #expect(cloud.entry("phone")?.rev == 8)
        // And a new one isn't kept.
        store.apply(sampleFacts(kom: 0.04, segmentKey: "new"))
        #expect(store.progress.segmentBests["new"] == nil)
    }

    @Test func aBigEntryLosesOneOffRivalsBeforeSegmentBests() throws {
        var e = LedgerEntry()
        e.progress.segmentBests = ["k": SegmentBest(time: 200, date: Date(timeIntervalSince1970: 1_700_000_000))]
        e.progress.headToHead["race:often"] = HeadToHead(wins: 3, losses: 2)
        for _ in 0..<3000 { e.progress.headToHead["race:\(UUID().uuidString)\(UUID().uuidString)"] = HeadToHead(wins: 1, losses: 0) }
        let data = try #require(e.cloudData())
        let back = try #require(LedgerEntry.unpack(data))
        #expect(back.progress.segmentBests["k"] != nil)
        #expect(Set(back.progress.headToHead.keys) == ["race:often"])
    }

    // MARK: Racing categories across devices

    /// A finish in a calendar category race, by a rider declared at 225 W and 78 kg (2.9 W/kg: placed in Cat C).
    func raceFacts(_ category: RiderCategory = .c, place: Int, field: Int = 10, best20: Double = 0, date: Date = Date()) -> ProgressStore.RideFacts {
        var f = sampleFacts(date: date)
        f.record.ftp = 225
        f.weightKg = 78
        f.categoryRace = ProgressStore.CategoryRaceFacts(category: category, raced: category, place: place, field: field)
        if best20 > 0 { f.powerBests[1200] = best20 }
        return f
    }

    func category(_ s: ProgressStore, ftp: Double = 225) -> CategoryStatus { s.progress.category(ftp: ftp, weightKg: 78) }

    @Test func twoDevicesPassingTenPointsOfflinePromoteOnce() {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        phone.apply(raceFacts(place: 1))
        pad.apply(raceFacts(place: 1))
        #expect(category(phone).category == .c)
        #expect(category(phone).points == 6)

        // Both offline, both win twice: each passes 10 on its own and shows the promotion.
        cloud.online = false
        phone.apply(raceFacts(place: 1))
        let p = phone.apply(raceFacts(place: 1))
        pad.apply(raceFacts(place: 1))
        let q = pad.apply(raceFacts(place: 1))
        #expect(p.lines.contains { $0.title == "Promoted to Cat B" })
        #expect(q.lines.contains { $0.title == "Promoted to Cat B" })
        #expect(category(phone).category == .b)

        // Together: one promotion, to B (18 points in C don't count twice, and B starts at zero).
        cloud.online = true
        for s in [phone, pad] {
            #expect(category(s).category == .b)
            #expect(category(s).points == 0)
            #expect(s.progress.racing.points["C"] == 18)
            #expect(Set(s.progress.racing.promoted.keys) == ["B"])
        }
        #expect(phone.progress == pad.progress)
        // Each device wrote only its own points.
        #expect(cloud.entry("phone")?.progress.racing.points["C"] == 9)
        #expect(cloud.entry("pad")?.progress.racing.points["C"] == 9)
        // The next points are B's, and a podium in B moves towards A.
        let r = pad.apply(raceFacts(.b, place: 2))
        #expect(r.lines.contains { $0.title == "Cat B points (2/10)" })
        #expect(category(phone).points == 2)
        #expect(category(phone).next == .a)
    }

    @Test func pointsFromBothDevicesAddUpAndNoneAreLost() {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        cloud.online = false
        // Neither device reaches 10 on its own...
        phone.apply(raceFacts(place: 1))                 // 3
        phone.apply(raceFacts(place: 2))                 // 2
        pad.apply(raceFacts(place: 1, field: 6))         // 2 (a smaller field)
        pad.apply(raceFacts(place: 1))                   // 3
        #expect(category(phone).points == 5)
        #expect(category(pad).points == 5)
        #expect(category(pad).category == .c)
        // ...but together they do: every point counts, on both devices.
        cloud.online = true
        #expect(phone.progress.racing.points["C"] == 10)
        #expect(category(phone).category == .b)
        #expect(category(pad).category == .b)
        // A last place and a tiny field add nothing; a two-rider win adds one.
        pad.apply(raceFacts(.b, place: 4, field: 4))
        pad.apply(raceFacts(.b, place: 1, field: 2))
        #expect(category(phone).points == 1)
    }

    @Test func aPromotionByPowerReachesTheOtherDeviceAndIsNeverUndone() {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        // A solo ride (no race) with 20 minutes at 270 W, 3.46 W/kg: over C's limit.
        var solo = sampleFacts()
        solo.record.ftp = 225
        solo.weightKg = 78
        solo.powerBests[1200] = 270
        let r = phone.apply(solo)
        #expect(r.lines.contains { $0.title == "Promoted to Cat B" })
        #expect(category(pad).category == .b)
        // Weaker rides on the iPad, a lower declared FTP, or an older effort don't bring it back down.
        pad.apply(raceFacts(.b, place: 9, best20: 200))
        #expect(category(pad, ftp: 180).category == .b)
        #expect(category(phone).category == .b)
        // A 20-minute record already there counts after your next ride if it's from the last 60 days,
        // and not if it's older.
        for (daysAgo, promoted) in [(70.0, false), (10.0, true)] {
            let store = ProgressStore(folder: folders.make(), device: "mac-\(daysAgo)", cloud: nil)
            var p = store.progress
            p.powerRecords[1200] = PowerBest(watts: 270, date: Date().addingTimeInterval(-daysAgo * 86_400))
            store.restore(p)
            var today = sampleFacts()
            today.record.ftp = 225
            today.weightKg = 78
            let t = store.apply(today)
            #expect(t.lines.contains { $0.title == "Promoted to Cat B" } == promoted)
            #expect(category(store).category == (promoted ? .b : .c))
        }
    }

    @Test func categoryStateSurvivesTheLedgerAndCheckpoints() throws {
        var e = LedgerEntry()
        e.progress.racing.points = ["C": 7]
        e.progress.racing.promoted = ["C": Date(timeIntervalSince1970: 1_800_000_000)]
        let packed = try #require(e.cloudData())
        let back = try #require(LedgerEntry.unpack(packed))
        #expect(back.progress.racing == e.progress.racing)
        // An entry from before categories decodes with none.
        let old = try JSONDecoder().decode(LedgerEntry.self, from: Data(#"{"rev":3,"progress":{"xp":120}}"#.utf8))
        #expect(old.progress.xp == 120)
        #expect(old.progress.racing == RacingRecord())
        // A ride saved after the app closed mid-race keeps its category finish.
        let f = raceFacts(place: 2, field: 12)
        let decoded = try JSONDecoder().decode(ProgressStore.RideFacts.self, from: JSONEncoder().encode(f))
        #expect(decoded.categoryRace == f.categoryRace)
        #expect(decoded.categoryRace?.points == 2)
        #expect(decoded.weightKg == 78)
    }
}
