import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarTrainers
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Workout mode in the ride engine: changing the session under the clock, free sprints, how efforts are scored,
/// where the ride starts on the lap, and the heart-rate hold.
@MainActor
struct WorkoutEngineTests {
    private func engine(_ id: String, map: String = "lakeside", _ change: (inout SoloPlan) -> Void = { _ in }) -> RideEngine {
        var plan = SoloPlan()
        plan.mode = .workout
        plan.workoutID = id
        change(&plan)
        var req = CourseRequest(mapID: map)
        req.solo = plan
        let profile = RiderProfile()
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        return RideEngine(course: course, profile: profile, settings: AppSettings(), difficulty: .matched, opponents: [], hub: TrainerHub())
    }

    @Test func theSessionChangesUnderTheClock() throws {
        let e = engine("thr-45")
        let w = try #require(e.workout)
        let first = try #require(w.steps.firstIndex { $0.role == .work })
        #expect(!e.canRepeatEffort, "nothing to go again on in the warm-up")
        e.fastForward(seconds: w.starts[first] + 30)
        #expect(e.workoutStep?.index == first)
        #expect(e.canRepeatEffort)
        e.repeatEffort()
        #expect(e.workout?.workCount == 4)
        #expect(e.addedSeconds == 8 * 60 + 240)
        #expect(e.plannedSeconds == w.duration + 720)
        #expect(e.remainingTime == w.duration + 720 - e.elapsed)
        e.extendStep()
        #expect(e.workoutStep?.left == w.steps[first].seconds - 30 + 60)
        e.skipStep()
        #expect(e.workoutStep?.index == first + 1, "skipping starts the recovery now")
        #expect(e.workoutStep?.step.role == .rest)
        #expect(e.phase == .riding)
        // The effort that was cut short is still scored on what was ridden.
        e.fastForward(seconds: 5)
        #expect(e.intervalScores.map(\.rep) == [1])
        #expect(abs((e.intervalScores.first?.seconds ?? 0) - 30) <= 1)
    }

    @Test func extraTimeIsCappedAtHalfAnHour() throws {
        let e = engine("ss-30")
        e.fastForward(seconds: 60)
        for _ in 0..<40 { e.extendStep() }
        #expect(e.addedSeconds == RideEngine.maxAddedSeconds)
        #expect(!e.canExtendStep)
        let course = e.course
        #expect(course.totalLength > e.startDistance + (e.plannedSeconds ?? 0) * 16, "there's road for all of it")
    }

    @Test func aWholeWorkoutScoresEveryEffortWithWhatWasRidden() throws {
        let e = engine("thr-45")
        let w = try #require(e.workout)
        e.fastForward(seconds: w.duration + 5)
        #expect(e.phase == .finished)
        #expect(e.intervalScores.count == 3)
        for s in e.intervalScores {
            #expect(s.label == "Threshold")
            #expect(abs((s.seconds ?? 0) - 480) <= 1)
            #expect(abs((s.target ?? 0) - 250) < 1)
            #expect(abs((s.avgPower ?? 0) - 250) < 1)
            #expect(s.stars == 3)
            #expect(s.free == nil)
        }
        let record = e.makeRecord()
        #expect(record.workoutID == "thr-45")
        #expect(record.completed)
        #expect(record.ftpEstimate == nil)
        #expect(record.distance == e.ridden)
        // Scores survive being saved and read back, and old ones (rep and share only) still read.
        let back = try JSONDecoder().decode([IntervalScore].self, from: JSONEncoder().encode(e.intervalScores))
        #expect(back == e.intervalScores)
        let old = try JSONDecoder().decode(IntervalScore.self, from: Data(#"{"rep":2,"onTarget":0.8}"#.utf8))
        #expect(old.stars == 2 && old.avgPower == nil)
    }

    @Test func sprintsAreRiddenFreeUnlessYouTurnThatOff() throws {
        let free = engine("sprint-20")
        let w = try #require(free.workout)
        let first = try #require(w.steps.firstIndex { $0.role == .work })
        free.fastForward(seconds: w.starts[first] - 5)
        #expect(!free.isFreeStep, "the recovery before it is held in ERG")
        free.fastForward(seconds: 10)
        #expect(free.isFreeStep)
        #expect(free.ergNote == nil)
        free.fastForward(seconds: 20)
        #expect(!free.isFreeStep)
        #expect(free.intervalScores.first?.free == true, "a 15 s sprint is scored, as a free one")
        #expect((free.intervalScores.first?.peakPower ?? 0) > 400)

        let held = engine("sprint-20") { $0.freeSprints = false }
        held.fastForward(seconds: w.starts[first] + 5)
        #expect(!held.isFreeStep)
    }

    @Test func theChosenIntensityStartsTheRideAndTheTestIgnoresIt() {
        let eased = engine("ss-30") { $0.workoutBias = -0.05 }
        #expect(eased.bias == -0.05)
        #expect(eased.isManual)
        let test = engine("ramp-test") { $0.workoutBias = -0.05; $0.hrCap = 140 }
        #expect(test.bias == 0)
        test.harder()
        #expect(test.bias == 0, "the ramp test is ridden as written")
        #expect(test.heartRateCap == nil)
        #expect(!test.canEditWorkout)
        #expect(test.workout?.isTest == true)
    }

    @Test func aWorkoutStartsWhereTheRoadSuitsItAndCountsDistanceFromThere() throws {
        let e = engine("hills-30", map: "london")
        let lap = MapLap.of(try #require(MapLibrary.find("london")))
        #expect(e.startDistance >= 0 && e.startDistance < lap.length)
        #expect(e.distance == e.startDistance)
        #expect(e.ridden == 0)
        e.fastForward(seconds: 120)
        #expect(e.ridden > 500 && e.ridden < 2500)
        #expect(e.samples.last.map { abs($0.d - e.ridden) < 20 } == true, "samples count from the start, not the lap line")
        // A session with nothing to place starts on the line.
        #expect(engine("ss-60", map: "london").startDistance == 0)
    }

    @Test func theHeartRateHoldEasesWhenOverAndComesBackSlowly() {
        var f = 1.0
        for _ in 0..<120 { f = RideEngine.heartFactor(current: f, heartRate: 150, cap: 140, dt: 0.5) }
        #expect(f < 0.6 && f >= 0.5, "ten beats over for a minute: well eased, never below half")
        var g = 0.8
        for _ in 0..<40 { g = RideEngine.heartFactor(current: g, heartRate: 139, cap: 140, dt: 0.5) }
        #expect(g == 0.8, "just under the cap: hold")
        for _ in 0..<120 { g = RideEngine.heartFactor(current: g, heartRate: 128, cap: 140, dt: 0.5) }
        #expect(g > 0.8 && g <= 1)
        var h = 0.99
        for _ in 0..<200 { h = RideEngine.heartFactor(current: h, heartRate: 110, cap: 140, dt: 0.5) }
        #expect(h == 1, "never above the plan")
        #expect(SoloPlan.holdsHeartRate(WorkoutStep(role: .steady, seconds: 60, from: 0.7, to: 0.7, label: "Endurance")))
        #expect(!SoloPlan.holdsHeartRate(WorkoutStep(role: .work, seconds: 60, from: 1, to: 1, label: "Threshold")))
    }

    @Test func workoutsEarnTheirOwnRewards() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-workout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Your own workouts are kept, replaced by id, and deleted.
        let store = WorkoutStore(url: folder.appendingPathComponent("workouts.json"))
        let built = WorkoutDraft().build(id: "built-1")
        store.save(built, draft: WorkoutDraft())
        store.save(built, draft: WorkoutDraft())
        #expect(store.saved.count == 1)
        let again = WorkoutStore(url: folder.appendingPathComponent("workouts.json"))
        #expect(again.saved.first?.workout == built)
        #expect(again.saved.first?.draft != nil)
        again.delete("built-1")
        #expect(WorkoutStore(url: folder.appendingPathComponent("workouts.json")).saved.isEmpty)
        // A file on disk comes in through the same door.
        let file = folder.appendingPathComponent("two.zwo")
        try Data(#"<workout_file><name>Two</name><workout><Warmup Duration="300" PowerLow="0.5" PowerHigh="0.7"/><IntervalsT Repeat="2" OnDuration="120" OffDuration="60" OnPower="1.1" OffPower="0.5"/><Cooldown Duration="300" PowerLow="0.4" PowerHigh="0.6"/></workout></workout_file>"#.utf8).write(to: file)
        let imported = try store.importFile(file, ftp: 250)
        #expect(imported.name == "Two" && imported.workCount == 2)
        #expect(store.saved.first?.id == imported.id)
        #expect(Badge.find("first_workout") != nil && Badge.find("ramp_tester") != nil && Badge.find("sprint_star") != nil)
    }
}

/// The ride's gears (`RideCore`) on a bike with gears of its own (the Wattbike Atom's driver, on a hub with no radio): a
/// drop mid-ride in GEARS. The ride stays in GEARS while the bike is away, so it never sends an ERG target that would
/// take the bike's FTMS control on the reconnect, and when the bike is back the ride follows the gear it reports.
@MainActor
struct RideCoreTrainerTests {
    /// What the hub writes to the bike. Nothing here waits on the clock.
    final class BikeLog: TrainerLink {
        var writes: [(bytes: Data, to: BluetoothUUID)] = []
        func write(_ data: Data, to characteristic: BluetoothUUID, withResponse: Bool) { writes.append((data, characteristic)) }
        func report(_ event: TrainerEvent) {}
        func log(_ line: @autoclosure () -> String) {}
        func sent(to characteristic: BluetoothUUID) -> [String] {
            writes.filter { $0.to == characteristic }.map { $0.bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }
        }
    }

    /// The Atom connecting, as `BLEManager` tells the hub's control what it finds.
    private func connectAtom(_ control: TrainerControl) {
        control.servicesFound([StandardGATT.ftms, StandardGATT.cyclingPower, WattbikeAtom.service])
        for c in [StandardGATT.machineFeature, StandardGATT.indoorBikeData, StandardGATT.powerRange, StandardGATT.controlPoint,
                  StandardGATT.machineStatus] {
            control.found(c)
        }
        control.serviceFound(StandardGATT.ftms)
        for c in [WattbikeAtom.fromBike, WattbikeAtom.toBike] { control.found(c) }
        control.serviceFound(WattbikeAtom.service)
        control.controlPointNotifying()
    }

    /// The bike says it's in this gear (`seq 03 b6 gear 01`), as it does after the set-up.
    private func bikeSays(_ gear: UInt8, _ control: TrainerControl) {
        control.received(Data([0x0c, 0x03, 0xb6, gear, 0x01, 0, 0, 0]), from: WattbikeAtom.fromBike)
    }

    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    @Test func aDropInGearsStaysInGearsAndComesBackWithoutERG() async {
        let defaults = UserDefaults.standard
        let kept = (mode: defaults.object(forKey: "bikar.resistanceMode"), gear: defaults.object(forKey: "bikar.gear"))
        defer {
            if let m = kept.mode { defaults.set(m, forKey: "bikar.resistanceMode") } else { defaults.removeObject(forKey: "bikar.resistanceMode") }
            if let g = kept.gear { defaults.set(g, forKey: "bikar.gear") } else { defaults.removeObject(forKey: "bikar.gear") }
        }
        ResistanceMode.saved = .erg

        let hub = TrainerHub()
        let bike = BikeLog()
        hub.ble.radio.tap = bike
        let control = hub.ble.trainerControl
        connectAtom(control)
        bikeSays(8, control)

        let core = RideCore(hub: hub)
        // Every tick of the ride (`RideEngine.updateTarget`): GEARS to the trainer, or the ride's ERG target.
        let tick: () -> Void = { [unowned core] in
            if core.inGears { core.sendGears(grade: 0, target: 150) } else { hub.setTarget(150) }
        }
        core.attach(target: { 150 }, retarget: tick)
        core.start(onBikeTarget: { _ in })
        #expect(core.gears.gear == 8, "the ride starts in the bike's gear")
        core.setResistance(.gears)
        await settle()
        #expect(core.inGears && hub.onOwnGears)
        #expect(bike.sent(to: StandardGATT.controlPoint).isEmpty)

        // The bike drops: BLEManager resets the control and connects again when it's back.
        control.reset()
        #expect(core.inGears, "still GEARS while the bike is away")
        for _ in 0..<50 { tick() }
        await settle()
        #expect(bike.sent(to: StandardGATT.controlPoint).isEmpty, "no ERG target while it's away")

        // Back: the set-up again, no FTMS control, and the gear the bike reports is the ride's.
        connectAtom(control)
        bikeSays(10, control)
        for _ in 0..<50 { tick() }
        await settle()
        #expect(bike.sent(to: StandardGATT.controlPoint).isEmpty, "no FTMS control on the reconnect in GEARS")
        #expect(control.control == .none && !hub.ergReady)
        #expect(core.inGears && core.gears.gear == 10 && hub.onOwnGears)
        #expect(bike.sent(to: WattbikeAtom.toBike).suffix(2) == ["45 03 c1 0f 00", "46 03 39 03 01 00"])
    }
}

/// The ride screen's engine: the ride waits for its world, and the camera's notices replace each other.
@MainActor
struct RideEngineScreenTests {
    private func engine() -> RideEngine {
        var settings = AppSettings()
        settings.music = .off
        settings.voiceEnabled = false
        settings.autoPause = false
        var req = CourseRequest(mapID: "lakeside")
        req.solo = SoloPlan()
        let profile = RiderProfile()
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        return RideEngine(course: course, profile: profile, settings: settings, difficulty: .matched, opponents: [], hub: TrainerHub())
    }

    /// Started, nothing moves until the world shows: the clock, you, and the ride's start time all wait for `worldReady`.
    @Test func theRideWaitsForItsWorld() async throws {
        let e = engine()
        e.start()
        defer { e.shutdown() }
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(60))
            e.tick()
        }
        #expect(e.awaitingWorld && !e.isRunning)
        #expect(e.elapsed == 0, "no clock behind the loading screen")
        #expect(e.distance == e.startDistance && e.speed == 0)
        let loading = e.startedAt
        try await Task.sleep(for: .milliseconds(50))
        e.worldReady()
        #expect(!e.awaitingWorld && e.isRunning)
        #expect(e.startedAt > loading, "the ride (and Strava's start time) begins when the world shows")
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(60))
            e.tick()
        }
        #expect(e.elapsed > 0.2 && e.elapsed < 1, "the clock runs from the world showing, not from the start: \(e.elapsed)")
    }

    /// The camera's notices replace each other, with their seconds starting again on each press; the others stack.
    @Test func aCameraNoticeReplacesTheLastOne() async throws {
        let e = engine()
        e.toast("NEW KOM", symbol: "mountain.2.fill", color: 0xFF8A3D)
        e.toast("CAMERA · FRONT", symbol: "person.fill.viewfinder", color: 0x22E4FF, kind: .camera)
        let shown = try #require(e.toasts.last?.id)
        e.toast("CAMERA · SIDE", symbol: "rectangle.portrait.and.arrow.right", color: 0x22E4FF, kind: .camera)
        e.toast("CAMERA · ABOVE", symbol: "arrow.down.to.line", color: 0x22E4FF, kind: .camera)
        #expect(e.toasts.map(\.title) == ["NEW KOM", "CAMERA · ABOVE"], "one camera notice, the latest view")
        #expect(e.toasts.last?.id == shown, "changed where it is, not a new one")
        e.toast("SPRINT WON", symbol: "bolt.fill", color: 0x3DFF9A)
        e.toast("NEW RECORD", symbol: "star.fill", color: 0xFFE45E)
        #expect(e.toasts.map(\.title) == ["CAMERA · ABOVE", "SPRINT WON", "NEW RECORD"], "the rest stack, three at most")
        // Pressed again three seconds on, it stays its full five seconds from then: still there when the others' five are up.
        // On a machine so busy that its own five have passed too by the time anyone looks, that says nothing: look again.
        var looked = false
        for _ in 0..<5 where !looked {
            for t in e.toasts { e.dismissToast(t.id) }
            e.toast("CAMERA · ABOVE", symbol: "arrow.down.to.line", color: 0x22E4FF, kind: .camera)
            e.toast("SPRINT WON", symbol: "bolt.fill", color: 0x3DFF9A)
            try await Task.sleep(for: .seconds(3))
            let pressed = ContinuousClock.now
            e.toast("CAMERA · CHASE", symbol: "video.fill", color: 0x22E4FF, kind: .camera)
            try await Task.sleep(for: .seconds(3))
            let titles = e.toasts.map(\.title)
            guard pressed.duration(to: .now) < .seconds(4.5) else { continue }
            looked = true
            #expect(titles == ["CAMERA · CHASE"], "its timer started again; the others have gone")
        }
        #expect(looked, "the machine was too busy to tell, five times over")
    }
}
