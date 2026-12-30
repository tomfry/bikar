import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
import BikarTrainers
@testable import BikarWorld

/// Who rides with you: a real bunch when you Just ride (`RideCompany`), and races and workouts without it.
@MainActor
struct RideCompanyTests {
    let folders = TempFolders()

    private func engine(_ map: String, rivals: Int = 12, seed: UInt64 = 7, autoPause: Bool = false, _ change: (inout SoloPlan) -> Void) -> RideEngine {
        var plan = SoloPlan()
        plan.powerUps = false
        change(&plan)
        var req = CourseRequest(mapID: map)
        req.solo = plan
        var settings = AppSettings()
        settings.autoPause = autoPause
        let profile = RiderProfile()
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        return RideEngine(course: course, profile: profile, settings: settings, difficulty: .matched,
                          opponents: Array(BotProfile.roster.prefix(rivals)), hub: TrainerHub(), seed: seed)
    }

    /// Another map, another order, though the places are the ride's own; and nobody near you in a helmet like yours.
    @Test func theBunchIsntAlwaysInTheSameOrder() throws {
        let orders = ["lakeside", "corniche", "london", "geant", "harbour"].map { engine($0) { $0.mode = .justRide }.company!.holds }
        #expect(Set(orders).count == orders.count && orders.allSatisfy { $0.sorted() == Array(0..<12) })
        #expect(Set(orders.map { $0[0] }).count >= 3, "the same rider beside you: \(orders.map { $0[0] })")
        let plain = RideCompany(riders: 12, ftp: 250, seed: 3), mixed = RideCompany(riders: 12, ftp: 250, seed: 3, order: 9)
        #expect(plain.places == mixed.places && plain.holds == Array(0..<12))
        for (p, i) in mixed.holds.enumerated() { #expect(mixed.across(i) == mixed.places[p].across) }
        for you in HelmetShape.allCases {
            var yours = RiderLook(jersey: 0xFF00CC, helmet: 0xFFFFFF, accent: 0xFFFFFF)
            yours.helmetShape = you
            var looks = BotProfile.roster.prefix(9).map { RideEngine.look(for: $0) }
            RiderLook.mixHelmets(&looks, beside: yours)
            #expect(looks.allSatisfy { $0.helmetShape != you && $0.helmet != 0xFFFFFF })
            #expect(Set(looks.map(\.helmetShape)).count == 3)
        }
    }

    /// A picture taken with the clock held (`-bikar-timescale 0`) shows a ride: only one that has really stopped, or been
    /// paused, puts a foot down.
    @Test func aHeldClockIsNotAStop() async throws {
        let e = engine("lakeside", autoPause: true) { $0.mode = .justRide }
        e.timeScale = 0
        // Nobody can pedal while no time passes, so after three seconds the ride thinks its rider has stopped.
        for _ in 0..<120 where !e.isAutoPaused { try await Task.sleep(for: .milliseconds(40)); e.tick() }
        #expect(e.isAutoPaused)
        var f = e.sceneFrames()
        let speed = try #require(f.heldAt)
        #expect((3...15).contains(speed))
        #expect(!f.you.footDown && !f.others.isEmpty && f.others.allSatisfy { !$0.footDown })
        // The clock running, that's a real stop.
        e.timeScale = 1
        f = e.sceneFrames()
        #expect(f.heldAt == nil && f.you.footDown && f.others.allSatisfy(\.footDown))
        // Paused is paused, the clock held or not.
        e.togglePause()
        for scale in [0.0, 1] {
            e.timeScale = scale
            f = e.sceneFrames()
            #expect(e.isPaused && f.heldAt == nil && f.you.footDown && f.others.allSatisfy(\.footDown))
        }
    }

    /// Everyone's place to the millimetre every 200 m of the way, and the race's times, as one number.
    private func fingerprint(_ e: RideEngine, to end: Double) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ x: Double) { h = (h ^ UInt64(bitPattern: Int64((x * 1000).rounded()))) &* 0x100_0000_01b3 }
        var d = 0.0
        while d < end {
            d += 200
            e.fastForward(to: d)
            add(e.distance)
            add(e.elapsed)
            for b in e.bots { add(b.distance) }
        }
        for b in e.bots { add(b.finishTime ?? -1) }
        add(e.userFinishTime ?? -1)
        return String(h, radix: 16)
    }

    @Test func racesAndWorkoutsAreAsTheyWere() {
        let race = engine("lakeside") { $0.mode = .race; $0.raceLaps = 1 }
        let hills = engine("corniche", seed: 11) { $0.mode = .race; $0.raceLaps = 1 }
        let workout = engine("lakeside", rivals: 3) { $0.mode = .workout }
        let marks = [fingerprint(race, to: race.course.raceFinish + 100), fingerprint(hills, to: hills.course.raceFinish + 100),
                     fingerprint(workout, to: 8000)]
        print("[same] \(marks)")
        // Recorded without any company in the ride: the same rolls of the dice.
        #expect(marks == ["9fb38b4ad8ff0044", "1883d2b2ff187862", "39a9b0e692aade40"])
        #expect(race.company == nil && hills.company == nil && workout.company == nil)
    }

    @Test func aRideTakesAsLongAsItDid() {
        // Seconds for 15 km, recorded without company, at the road's own target.
        let was = ["corniche": (1693.4, 1734.2), "london": (1641.3, 1688.7), "summits": (2470.2, 2500.5), "lakeside": (1816.0, 1860.6)]
        for (map, before) in was {
            for n in [12, 3] {
                let e = engine(map, rivals: n) { $0.mode = .justRide; $0.rideMinutes = 240 }
                var near = 0.0, ahead = 0.0, draft = 0.0, none = 0.0, k = 0.0
                while e.distance < 15_000 {
                    e.fastForward(seconds: 5)
                    let gaps = e.bots.map { $0.distance - e.distance }
                    near += Double(gaps.count { abs($0) <= 12 })
                    ahead += Double(gaps.count { $0 > 0 && $0 <= 12 })
                    draft += e.draftSaving
                    none += e.draftSaving < 0.005 ? 1 : 0
                    k += 1
                }
                let took = e.elapsed - (e.distance - 15_000) / max(e.speed, 1), old = n == 12 ? before.0 : before.1
                #expect(abs(took / old - 1) < 0.01, "\(map) with \(n): \(took) s, \(old) s before")
                // (Over 15 km, strung out on the climbs.)
                if n == 12 { #expect(near / k > 6.3 && ahead / k > 4) }
                print(String(format: "[ride] %@ with %d: 15 km in %.1f s; within 12 m %.2f, of them ahead %.2f; draft %.4f, none %.2f",
                             map, n, took, near / k, ahead / k, draft / k, none / k))
            }
        }
    }

    /// Fewer close by on a lower graphics level: the same ride, to the hundredth of a second and the same shelter.
    @Test func howManyAreCloseChangesNothingYouFeel() {
        let rides = [8, 6, 4].map { n in
            let e = engine("corniche") { $0.mode = .justRide; $0.rideMinutes = 240 }
            e.keepClose(n)
            e.fastForward(to: 12_000)
            return e
        }
        for e in rides { #expect(abs(e.elapsed / rides[0].elapsed - 1) < 0.002, "\(e.elapsed) s, \(rides[0].elapsed) s") }
        print("[levels] \(rides.map(\.elapsed))")
    }

    /// The other road at a fork, with riders just ahead of you: they go your way, and nobody's left riding back.
    @Test func companyGoesYourWayAtAFork() throws {
        let e = try #require(MapLibrary.all.lazy.map { d in self.engine(d.id) { $0.mode = .justRide; $0.rideMinutes = 240 } }
            .first { !$0.course.forks.isEmpty && $0.course.forks[0].start < 40_000 })
        let f = e.course.forks[0]
        e.choose(f, alternative: true)
        e.fastForward(to: f.start + 60)
        #expect(e.course.forks[0].tookAlt == true)
        #expect(e.bots.allSatisfy { $0.wrongWay == nil && abs($0.distance - e.distance) < 45 })
    }

    /// A change of places waits for a stretch without a sharp bend, and every map has plenty.
    @Test func theyChangePlacesOnlyWhereTheRoadIsStraightEnough() {
        for map in ["corniche", "london", "summits", "geant"] {
            let e = engine(map) { $0.mode = .justRide; $0.rideMinutes = 240 }
            let route = RouteMap.build(base: e.baseCourse, design: e.baseCourse.request.design)
            let spots = stride(from: 0.0, to: 15_000, by: 100).map { RideTrack.isStraight(route, from: $0, for: 200, in: e.course) }
            let share = Double(spots.count { $0 }) / Double(spots.count)
            print("[straight] \(map): \(share)")
            #expect(share > 0.15 && share < 1)
        }
    }
}
