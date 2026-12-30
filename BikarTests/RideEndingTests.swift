import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
import BikarTrainers
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What a solo ride's record says: a timed climb's time in Just ride, which has no race clock, and whether the course was
/// finished, by a rider who stops in the cool-down and by one knocked out of an elimination race.
@MainActor
struct RideEndingTests {
    let folders = TempFolders()

    private func engine(_ map: String = "lakeside", rivals: Int = 0, _ change: (inout SoloPlan) -> Void) -> RideEngine {
        var plan = SoloPlan()
        change(&plan)
        var req = CourseRequest(mapID: map)
        req.solo = plan
        var settings = AppSettings()
        settings.autoPause = false
        let profile = RiderProfile()
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        return RideEngine(course: course, profile: profile, settings: settings, difficulty: .brutal,
                          opponents: Array(BotProfile.roster.prefix(rivals)), hub: TrainerHub())
    }

    @Test func aClimbInJustRideIsTimedByTheRidesClock() throws {
        // Any map with a timed climb or sprint in the first two hours.
        let e = try #require(MapLibrary.all.lazy.map { d in self.engine(d.id) { $0.mode = .justRide; $0.rideMinutes = 180 } }
            .first { ($0.raceSegments.first?.start ?? .infinity) < 30_000 })
        let seg = try #require(e.raceSegments.first)
        e.fastForward(to: seg.start - 30)
        #expect(e.activeSegment == nil)
        e.fastForward(to: (seg.start + seg.end) / 2)
        let started = try #require(e.activeSegment).startTime
        #expect(e.segmentClock - started > 1, "the timer on screen runs")
        e.fastForward(to: seg.end + 30)
        let time = try #require(e.segmentResults.first { $0.id == seg.id }).time
        // As long as the ride took over it, by the samples either side.
        let at = { (d: Double) in e.samples.first { $0.d >= d }?.t ?? .nan }
        #expect(abs(time - (at(seg.end) - at(seg.start))) < 2.5, "\(time) s")
        #expect(time > (seg.end - seg.start) / Physics.maxSpeed)
    }

    @Test func stoppingInTheCoolDownIsFinishing() {
        let e = engine { $0.mode = .race; $0.raceLaps = 1 }
        e.fastForward(to: e.course.raceFinish + 10)
        #expect(e.phase == .cooldown && e.reachedTheEnd)
        e.end()
        #expect(!e.endedEarly && e.reachedTheEnd)
        let record = e.makeRecord()
        #expect(record.completed && record.raceTime != nil && record.placing == 1)

        let short = engine { $0.mode = .race; $0.raceLaps = 1 }
        short.fastForward(to: short.course.raceFinish - 200)
        short.end()
        #expect(!short.makeRecord().completed && !short.reachedTheEnd)
    }

    /// Once a ride's closed nobody speaks: not a line being generated as it closes, nor one written afterwards.
    private func saysNothingOnceClosed(_ voice: VoiceBox, close: () -> Void) async throws {
        let line = LateLine()
        voice.enabled = true
        voice.source = line.source
        var spoke = false
        voice.onSpeaking = { if $0 { spoke = true } }
        voice.speak("On your left.", as: BotProfile.roster[0])
        try await line.asked(1)
        close()
        line.finish()
        voice.speak("Anyone there?", as: BotProfile.roster[0])
        try await Task.sleep(for: .milliseconds(200))
        #expect(line.count == 1 && !spoke)
    }

    @Test func nobodySpeaksOnceTheRideIsClosed() async throws {
        let e = engine { $0.mode = .justRide }
        try await saysNothingOnceClosed(e.banter.voice) { e.shutdown() }
    }

    @Test func nobodySpeaksOnceARideWithOthersIsClosed() async throws {
        var settings = AppSettings()
        settings.music = .off
        settings.voiceEnabled = true
        func session() -> MultiplayerSession {
            MultiplayerSession(event: EventSpec(mode: .freeRide, mapID: "lakeside", laps: 0, start: Date(), minutes: 30),
                               profile: RiderProfile(), settings: settings, kit: Kit(), mp: MultiplayerProfile(), hub: TrainerHub(), net: NetworkService())
        }
        let s = session()
        try await saysNothingOnceClosed(s.voices) { s.shutdown() }
        // The next ride has its voices.
        let next = session()
        next.start()
        #expect(next.voices.enabled)
        next.shutdown()
    }

    @Test func knockedOutIsNotAFinish() throws {
        let e = engine(rivals: 4) { $0.mode = .race; $0.raceLaps = 2; $0.raceFormat = .elimination }
        e.fastForward(to: e.course.raceStart + 100)
        // No power from here: the rivals ride away, and the first checkpoint takes the last rider.
        e.timeScale = 600
        for _ in 0..<60 where e.phase != .finished {
            usleep(35_000)
            e.tick()
        }
        #expect(e.phase == .finished && e.eliminated["you"] == 5)
        let record = e.makeRecord()
        #expect(record.placing == 5, "the place stands")
        #expect(!record.completed && record.raceTime == nil && !e.reachedTheEnd)
        let store = ProgressStore(folder: folders.make(), device: "a", cloud: nil)
        store.apply(e.rideFacts(record))
        #expect(store.progress.courseBests.isEmpty)
        #expect(store.progress.badges["first_ride"] == nil)
    }
}

/// When a ramp test is over (`RampWatch`), a tenth of a second at a time.
struct RampWatchTests {
    /// `seconds` of the ramp at `target`; the time it was over, if it was, and how long its clock waited.
    private func ride(_ w: inout RampWatch, from start: Double, seconds: Double, fresh: Bool = true, power: Double, cadence: Double,
                      target: Double = 300) -> (over: Double?, waited: Double) {
        var waited = 0.0
        for i in 0..<Int(seconds * 10) {
            let now = start + Double(i) / 10
            switch w.check(at: now, fresh: fresh, power3s: power, power: power, cadence: cadence, target: target) {
            case .over: return (now, waited)
            case .waiting: waited += 0.1
            case .riding: break
            }
        }
        return (nil, waited)
    }

    @Test func stoppingEndsIt() throws {
        var w = RampWatch()
        #expect(ride(&w, from: 0, seconds: 30, power: 300, cadence: 90).over == nil)
        let over = try #require(ride(&w, from: 30, seconds: 30, power: 0, cadence: 0).over)
        #expect(over > 35 && over < 35.5)
        var grinding = RampWatch()
        #expect(ride(&grinding, from: 0, seconds: 30, power: 290, cadence: 45).over != nil, "under 50 rpm and short of it")
    }

    /// Ten seconds of silence, then easy watts while ERG comes back: the test goes on.
    @Test func aDropoutHoldsItAndItGoesOn() {
        var w = RampWatch()
        _ = ride(&w, from: 0, seconds: 30, power: 300, cadence: 90)
        let quiet = ride(&w, from: 30, seconds: 10, fresh: false, power: 0, cadence: 0)
        #expect(quiet.over == nil && quiet.waited > 9.5)
        #expect(ride(&w, from: 40, seconds: 6.5, power: 120, cadence: 80).over == nil)
        #expect(ride(&w, from: 46.5, seconds: 30, power: 300, cadence: 88).over == nil)
        #expect(ride(&w, from: 76.5, seconds: 30, power: 120, cadence: 80).over != nil, "and falling short later still ends it")
    }

    /// A trainer that says nothing once its wheel stops: half a minute of that is a rider who has stopped.
    @Test func silenceDoesntHoldItForEver() throws {
        var w = RampWatch()
        let r = ride(&w, from: 0, seconds: 60, fresh: false, power: 0, cadence: 0)
        let over = try #require(r.over)
        #expect(over > 35 && over < 35.5)
    }

    @Test func aTrainerWithoutCadenceIsJudgedOnItsWatts() {
        var w = RampWatch()
        #expect(ride(&w, from: 0, seconds: 60, power: 298, cadence: 0).over == nil, "2 W under, and no cadence to say")
        #expect(ride(&w, from: 60, seconds: 10, power: 240, cadence: 0).over != nil)
    }
}

/// Lines that take as long to generate as the test says (`finish`), and never make a sound.
@MainActor
final class LateLine {
    private(set) var count = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var source: VoiceBox.Source {
        var s = VoiceBox.Source()
        s.muted = false
        s.ready = { true }
        s.clip = { [self] _, _ in
            count += 1
            await withCheckedContinuation { waiting.append($0) }
            return URL(fileURLWithPath: "/nowhere.wav")
        }
        return s
    }

    /// Every line being generated is done.
    func finish() {
        let done = waiting
        waiting = []
        done.forEach { $0.resume() }
    }

    /// Waits (up to five seconds) until this many lines have been started.
    func asked(_ n: Int) async throws {
        for _ in 0..<250 where count < n { try await Task.sleep(for: .milliseconds(20)) }
        #expect(count == n)
    }
}

/// The riders' voices, one line at a time (`VoiceBox`).
@MainActor
struct VoiceBoxTests {
    private let bot = BotProfile.roster[0]

    @Test func aLateLineIsDroppedAndTheNextWaitsForItToEnd() async throws {
        let line = LateLine(), voice = VoiceBox()
        voice.source = line.source
        voice.source.limit = .seconds(1)
        var spoken = 0
        voice.onSpeaking = { if $0 { spoken += 1 } }
        voice.speak("One", as: bot)
        try await line.asked(1)
        voice.speak("Two", as: bot)
        try await Task.sleep(for: .seconds(2))
        #expect(line.count == 1, "never two generated at once")
        voice.speak("Three", as: bot)
        line.finish()
        try await line.asked(2)
        #expect(spoken == 0, "One came too late to say, and Two waited too long")
        line.finish()
        for _ in 0..<100 where spoken == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(spoken == 1 && line.count == 2, "Three is said")
        voice.stop()
    }

    @Test func aLineThatNeverEndsDoesNotSilenceTheVoices() async throws {
        let line = LateLine(), voice = VoiceBox()
        voice.source = line.source
        voice.source.limit = .milliseconds(100)
        voice.source.patience = .milliseconds(200)
        voice.speak("One", as: bot)
        try await line.asked(1)
        try await Task.sleep(for: .milliseconds(700))
        voice.speak("Two", as: bot)
        try await line.asked(2)
        voice.stop()
        line.finish()
    }

    /// The music comes back up while the next line's generated.
    @Test func theMusicComesUpBetweenLines() async throws {
        let line = LateLine(), voice = VoiceBox()
        voice.source = line.source
        var down = false, dips = 0
        voice.onSpeaking = { down = $0; if $0 { dips += 1 } }
        voice.speak("One", as: bot)
        voice.speak("Two", as: bot)
        try await line.asked(1)
        #expect(!down, "not down while it's generated")
        line.finish()
        try await line.asked(2)
        #expect(dips == 1)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!down)
        voice.stop()
        line.finish()
    }
}
