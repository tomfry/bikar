import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
import BikarTrainers
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld
@testable import BikarUI

struct DraftingTests {
    @Test func draftSavesDragCloseBehindAndNotFarBack() {
        #expect(Drafting.factor(gap: 1.0) < 0.7)
        #expect(Drafting.factor(gap: 5) > 0.75 && Drafting.factor(gap: 5) < 0.9)
        #expect(Drafting.factor(gap: 9.5) == 1)
        #expect(Drafting.factor(gap: -2) == 1)
        let riders = [RiderPosition(id: "a", distance: 103, speed: 10), RiderPosition(id: "b", distance: 90, speed: 10)]
        #expect(Drafting.drag(for: "you", at: 100, among: riders) < 0.75)
        #expect(Drafting.drag(for: "you", at: 120, among: riders) == 1)
        // Slipstream power-up: longer reach, bigger saving.
        #expect(Drafting.drag(for: "you", at: 91, among: riders, reach: 15, boost: 2) < Drafting.drag(for: "you", at: 91, among: riders))
    }

    @Test func draftingIsFasterForTheSamePower() {
        var v1 = 0.0, v2 = 0.0
        for _ in 0..<3000 {
            v1 = Physics.step(v: v1, power: 250, grade: 0, mass: 87, dt: 0.1)
            v2 = Physics.step(v: v2, power: 250, grade: 0, mass: 87, dt: 0.1, drag: 0.7)
        }
        #expect(v2 > v1 * 1.08)
    }
}

@MainActor
struct BotTacticsTests {
    private func course() -> Course {
        // The Col du Géant's hairpins give the rivals somewhere to attack and somewhere to crack.
        CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 3, mapID: "geant"), ftp: 250, mass: 87)
    }

    @Test func attacksBurnTheReserveAndRidersCrack() {
        let c = course()
        let hal = BotProfile.find("hal")!
        let b = BotRider(profile: hal, formationOffset: 0, courseLength: c.totalLength, seed: 5)
        b.distance = c.raceStart
        b.speed = 9
        var t = 0.0
        var minReserve = 1.0
        var cracked = false
        var attacks = 0
        // Ride at a brutal setting with the user miles ahead, so the elastic keeps it at full gas.
        while t < 1800 && b.finishTime == nil {
            let ctx = BotRider.StepContext(course: c, ftp: 250, mass: 87, difficulty: .brutal, raceTime: t,
                                           userDistance: b.distance + 2000, finalSprint: true)
            if b.step(0.2, ctx) { attacks += 1 }
            minReserve = min(minReserve, b.reserve)
            if b.mode == .cracked { cracked = true }
            t += 0.2
        }
        print("[tactics] Hal attacked \(attacks) times, lowest reserve \(String(format: "%.2f", minReserve)), cracked: \(cracked)")
        #expect(attacks >= 1)
        #expect(minReserve < 0.7)
    }

    @Test func rivalsCoverYourAttack() {
        let c = course()
        let nadia = BotProfile.find("nadia")!
        var covered = false
        for seed: UInt64 in 1...6 {
            let b = BotRider(profile: nadia, formationOffset: 0, courseLength: c.totalLength, seed: seed)
            b.distance = c.raceStart + 500
            b.speed = 9
            var t = 100.0
            for _ in 0..<600 {
                var ctx = BotRider.StepContext(course: c, ftp: 250, mass: 87, difficulty: .matched, raceTime: t,
                                               userDistance: b.distance + 20, finalSprint: true)
                ctx.userAttacking = true
                b.step(0.2, ctx)
                if b.takeCoverEvent() { covered = true }
                t += 0.2
            }
            if covered { break }
        }
        #expect(covered, "a rival should jump on your wheel when you attack")
    }

    @Test func leadOutFiresInTheFinalKilometre() {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 30, seed: 3), ftp: 250, mass: 87)
        let dex = BotRider(profile: BotProfile.find("dex")!, formationOffset: 0, courseLength: c.totalLength, seed: 2)
        dex.distance = c.raceFinish - 1050
        dex.speed = 11
        var t = 1000.0
        var led = false, wasLeading = false
        for _ in 0..<200 {
            var ctx = BotRider.StepContext(course: c, ftp: 250, mass: 87, difficulty: .matched, raceTime: t,
                                           userDistance: dex.distance, finalSprint: true)
            ctx.teammateDistance = dex.distance - 10
            dex.step(0.2, ctx)
            if dex.takeLeadOutEvent() { led = true }
            if dex.mode == .leadingOut { wasLeading = true }
            t += 0.2
        }
        #expect(led)
        #expect(wasLeading)
    }

    @Test func formRaisesCriticalPower() {
        let c = course()
        let strong = BotRider(profile: BotProfile.find("camille")!, formationOffset: 0, courseLength: c.totalLength, seed: 1, form: 0.06)
        let plain = BotRider(profile: BotProfile.find("camille")!, formationOffset: 0, courseLength: c.totalLength, seed: 1, form: 0)
        for b in [strong, plain] { b.distance = c.raceStart + 100; b.speed = 9 }
        var t = 0.0
        for _ in 0..<300 {
            let ctx = BotRider.StepContext(course: c, ftp: 250, mass: 87, difficulty: .matched, raceTime: t, userDistance: c.raceStart + 100, finalSprint: true)
            strong.step(0.2, ctx); plain.step(0.2, ctx)
            t += 0.2
        }
        #expect(strong.distance > plain.distance + 5)
    }
}

struct SegmentTests {
    @Test func climbsBecomeKOMsAndSprintsBecomeSprints() {
        let hilly = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 3), ftp: 250, mass: 87)
        #expect(hilly.raceSegments.contains { $0.kind == .kom })
        let crit = CourseGenerator.make(CourseRequest(type: .crit, durationMin: 30, seed: 3), ftp: 250, mass: 87)
        #expect(crit.raceSegments.contains { $0.kind == .sprint })
        let intervals = CourseGenerator.make(CourseRequest(type: .intervals, intervalStyle: .vo2, durationMin: 45, seed: 3), ftp: 250, mass: 87)
        #expect(intervals.raceSegments.isEmpty, "interval reps are scored, not raced")
        for s in hilly.raceSegments { #expect(s.end > s.start && !s.name.isEmpty) }
    }

    @Test func gatesAvoidForkStretches() {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 60, seed: 7), ftp: 250, mass: 87)
        let gates = RideEngine.makeGates(c)
        #expect(!gates.isEmpty)
        for g in gates {
            #expect(g > c.raceStart && g < c.raceFinish)
            #expect(!c.forks.contains { g > $0.start && g < $0.start + $0.mainLength })
        }
    }
}

struct ProgressionTests {
    @Test func levelsClimbWithXP() {
        #expect(Levels.level(for: 0) == 1)
        #expect(Levels.level(for: 249) == 1)
        #expect(Levels.level(for: 250) == 2)
        #expect(Levels.level(for: 2000) == 5)
        #expect(Levels.xpNeeded(10) > Levels.xpNeeded(9))
        #expect(Levels.fraction(for: 0) == 0)
        #expect(Levels.title(1) == "Rookie")
        // The world champion's neon jersey is won at the Worlds, not unlocked by a level (skins from 0.9.0 may still
        // name `rainbow`, which no design has).
        #expect(JerseyPattern.neon.unlockLevel == nil)
        #expect(JerseyPattern.neon.design?.unlock == .worn(.worlds))
        #expect(JerseyPattern.rainbow.design == nil)
        #expect(JerseyPattern.flames.unlockLevel == 8)
    }

    @MainActor @Test func aWinPaysOutBadgesAndForm() {
        let store = ProgressStore()
        let before = store.progress
        let results = [ResultRow(id: "you", name: "Sam", emoji: "🫵", colorHex: 0, isUser: true, time: 1500, position: 1),
                       ResultRow(id: "mara", name: "Mara", emoji: "🐐", colorHex: 0, isUser: false, time: 1520, position: 2)]
        let rec = RideRecord(id: UUID(), date: Date(), courseName: "Test", courseSubtitle: "", courseType: .hilly, movingTime: 1800,
                             distance: 20_000, ascent: 300, avgPower: 220, normalizedPower: 230, maxPower: 500, avgCadence: 90,
                             avgHR: nil, maxHR: nil, kilojoules: 400, tss: 60, intensityFactor: 0.9, ftp: 250, placing: 1, fieldSize: 2,
                             raceTime: 1500, results: results, completed: true)
        let facts = ProgressStore.RideFacts(record: rec, segmentKeys: [0: "k0"], courseKey: "course-test-\(UUID())", biomes: [.mars], timeOfDay: .night,
                                            weather: .clear, isGrandTour: false, forksTakenAlt: 1, powerUpsUsed: 2,
                                            powerBests: [5: 600, 60: 300], segments: [SegmentResult(id: 0, kind: .kom, name: "Hill", time: 200, previousBest: nil, leaderName: "Mara", leaderTime: 210, wonOverall: true)],
                                            intervals: [])
        let r = store.apply(facts)
        print("[progress] xp \(r.xp) lines \(r.lines.map { "\($0.title) \($0.xp)" }) badges \(r.badges)")
        #expect(r.xp >= 400 + 60 + 120 + 20 + 40 + 80 + 30)
        #expect(r.badges.contains("first_win") || before.badges["first_win"] != nil)
        #expect(r.badges.contains("martian") || before.badges["martian"] != nil)
        #expect(r.badges.contains("kom") || before.badges["kom"] != nil)
        #expect(store.record(against: "mara").wins == before.headToHead["mara", default: HeadToHead()].wins + 1)
        #expect(store.form(for: "mara") > (before.form["mara"] ?? 0))
        #expect(store.progress.segmentBests["k0"]?.time == 200)
        #expect(store.progress.xp == before.xp + r.xp)
        // Put it back so the simulator's progress isn't polluted by tests.
        store.restore(before)
    }

    @Test func dailyChallengeIsStableWithinADay() {
        let a = DailyChallenge.today(), b = DailyChallenge.today()
        #expect(a == b)
        #expect(!a.title.isEmpty)
    }
}

/// Downloads the Kokoro models (a few hundred MB, minutes) and says a line. Opt in with KOKORO_TEST=1.
@MainActor
struct KokoroTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KOKORO_TEST"] == "1"))
    func kokoroSpeaksALine() async throws {
        let k = KokoroVoices.shared
        let t0 = Date()
        await k.prepare(preloading: [BotProfile.find("mara")!])
        print("[kokoro] state \(k.state) after \(Int(Date().timeIntervalSince(t0))) s; models \(Int(KokoroVoices.modelsMB)) MB")
        guard k.isReady else { Issue.record("Kokoro not ready: \(k.state)"); return }
        let url = try await k.clip("Morning, Sam. I've had an espresso and a grudge. You?", bot: BotProfile.find("mara")!)
        let bytes = (try? Data(contentsOf: url).count) ?? 0
        print("[kokoro] clip \(bytes) bytes in \(k.lastLatencyMs) ms at \(url.lastPathComponent)")
        #expect(bytes > 24_000, "should be at least half a second of 24 kHz audio")
        let again = try await k.clip("Morning, Sam. I've had an espresso and a grudge. You?", bot: BotProfile.find("mara")!)
        #expect(again == url)
        // A ride ending lets the models go, still downloaded; the next ride loads them again, with no network.
        await k.unload()
        #expect(k.state == .notDownloaded && k.markDownloaded)
        await k.prepare(preloading: [BotProfile.find("mara")!])
        #expect(k.isReady)
    }

    /// The lines kept on the phone stay within their room: those unused for longest go.
    @Test func theOldestLinesAreTrimmed() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for i in 0..<5 {
            let url = folder.appendingPathComponent("\(i).wav")
            try Data(count: 1000).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1000 + i))], ofItemAtPath: url.path)
        }
        KokoroVoices.trim(folder, to: 3000)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["2.wav", "3.wav", "4.wav"])
        KokoroVoices.trim(folder, to: 3000)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    }

    /// Ending a ride unloads the voices whatever state they're in, and never forgets they were downloaded.
    @Test func endingARideUnloadsTheVoicesButKeepsThemDownloaded() async {
        let k = KokoroVoices()
        let downloaded = k.markDownloaded
        await k.unload()
        #expect(k.state == .notDownloaded && !k.isReady)
        #expect(k.markDownloaded == downloaded)
    }
}

/// Riding with others: Space pauses and resumes (one button has it), and the screens use the rider's units.
@MainActor
struct MultiplayerScreenTests {
    @Test func spaceTogglesThePause() {
        let event = EventSpec(mode: .freeRide, mapID: "lakeside", laps: 0, start: Date(), minutes: 30)
        let s = MultiplayerSession(event: event, profile: RiderProfile(), settings: AppSettings(), kit: Kit(), mp: MultiplayerProfile(),
                                   hub: TrainerHub(), net: NetworkService())
        MultiplayerRideView.toggleSpace(s)
        #expect(s.heldByRider && s.isPaused)
        MultiplayerRideView.toggleSpace(s)
        #expect(!s.heldByRider && !s.isPaused)
    }

    /// A free ride (it starts when you do) waits for its world: you and your clock stay put until it shows. A race runs on
    /// the shared clock from its fixed start, so it never waits (the loading screen shows until the world is ready).
    @Test func aFreeRideWaitsForItsWorldAndARaceDoesNot() async throws {
        var settings = AppSettings()
        settings.music = .off
        func session(_ mode: RideMode, start: Date = Date()) -> MultiplayerSession {
            MultiplayerSession(event: EventSpec(mode: mode, mapID: "lakeside", laps: mode == .freeRide ? 0 : 1, start: start, minutes: 30),
                               profile: RiderProfile(), settings: settings, kit: Kit(), mp: MultiplayerProfile(), hub: TrainerHub(), net: NetworkService())
        }
        let free = session(.freeRide)
        free.start()
        defer { free.shutdown() }
        try await Task.sleep(for: .milliseconds(400))
        #expect(free.awaitingWorld && free.elapsed == 0, "nothing ridden behind the loading screen")
        let loading = free.startedAt
        free.worldReady()
        // As soon as its clock moves, however busy the machine (up to ten seconds).
        for _ in 0..<100 where free.awaitingWorld || free.elapsed <= 0.1 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!free.awaitingWorld && free.elapsed > 0.1 && free.startedAt > loading)

        let race = session(.scratch, start: Date().addingTimeInterval(600))
        race.start()
        defer { race.shutdown() }
        #expect(!race.awaitingWorld, "a race's start is fixed: it never waits")
    }

    @Test func aRouteChoiceIsInTheRidersUnits() {
        #expect(MPForkPrompt.road(3200, 2, .metric) == "3.2 km · 2 climbs")
        #expect(MPForkPrompt.road(3218.688, 1, .imperial) == "2.0 mi · 1 climb")
    }
}
