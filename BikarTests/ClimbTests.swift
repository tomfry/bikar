import Foundation
import simd
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarTrainers
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Climbs, end to end. One road profile (`RoadProfile`, read through `Course.grade(at:)`) gives the gradient to the
/// physics (yours and the riders'), the trainer's target, the HUD and the 3D road, on every map; the physics turns watts
/// into believable speeds up and down it; the trainer is led up a climb smoothly, not in steps.
enum Climbs {
    static let ftp = 250.0
    static let mass = 87.0

    /// A solo ride on a map: laps of its road, paced by the road (just riding, or racing).
    static func ride(_ d: RouteDesign, mode: SoloMode = .justRide, minutes: Int = 120) -> Course {
        var req = CourseRequest(mapID: d.id)
        var plan = SoloPlan()
        plan.mode = mode
        plan.rideMinutes = minutes
        plan.raceLaps = 2
        req.solo = plan
        return CourseGenerator.make(req, ftp: ftp, mass: mass)
    }

    /// The same course with every fork's other road taken, so the alternatives are ridden too.
    static func allAlternatives(_ c: Course) -> Course {
        var c = c
        for id in c.forks.map(\.id) { c = c.resolving(id, alt: true) }
        return c
    }

    static func isLondon(_ d: RouteDesign) -> Bool { d.dataFile == "london" }

    /// Distances to sample: every 5 m over a bit more than two laps (the lap line twice, every fork's both roads).
    static func samples(_ c: Course, _ d: RouteDesign) -> StrideTo<Double> {
        stride(from: 15, to: min(c.totalLength - 25, MapLap.of(d).length * 2.3), by: 5)
    }

    /// Rides from `from` to `to` at the target the road asks for (a trainer holding its ERG target exactly), returning
    /// the time taken and the top speed. Starts at the steady speed for the target there.
    static func ride(_ c: Course, from: Double, to: Double, dt: Double = 0.1) -> (time: Double, top: Double) {
        var d = from
        var v = Physics.steadySpeed(power: ftp * c.targetPct(at: d), grade: c.grade(at: d), mass: mass)
        var t = 0.0, top = v
        while d < to && t < 8 * 3600 {
            v = Physics.step(v: v, power: ftp * c.targetPct(at: d), grade: c.grade(at: d), mass: mass, dt: dt)
            d += v * dt
            t += dt
            top = max(top, v)
        }
        return (t, top)
    }

    /// One ride from the start at the road's pace, as `ride`, noting when each of `marks` (distances) is passed: the
    /// times of every timed segment on a map in one go (the Tour of Velora's lap is over 100 km).
    static func passTimes(_ c: Course, _ marks: [Double], dt: Double = 0.1) -> [Double: Double] {
        let wanted = marks.sorted()
        var out: [Double: Double] = [:]
        var d = 0.0, t = 0.0, k = 0
        var v = Physics.steadySpeed(power: ftp * c.targetPct(at: 0), grade: c.grade(at: 0), mass: mass)
        while k < wanted.count && t < 8 * 3600 {
            v = Physics.step(v: v, power: ftp * c.targetPct(at: d), grade: c.grade(at: d), mass: mass, dt: dt)
            d += v * dt
            t += dt
            while k < wanted.count && d >= wanted[k] { out[wanted[k]] = t; k += 1 }
        }
        return out
    }
}

// MARK: - Physics

struct ClimbPhysicsTests {
    /// The steady speed is the speed at which the power you put in is what the road, the air and the tyres take.
    @Test(arguments: Array(stride(from: -10.0, through: 15.0, by: 1.0)))
    func steadySpeedBalancesThePowerEquation(grade: Double) {
        for power in [120.0, 250.0, 400.0] {
            let v = Physics.steadySpeed(power: power, grade: grade, mass: Climbs.mass)
            guard v > 0.6, v < Physics.maxSpeed - 0.01 else { continue }
            let used = Physics.resistance(v: v, grade: grade, mass: Climbs.mass) * v
            #expect(abs(used - power * Physics.drivetrain) / (power * Physics.drivetrain) < 0.002,
                    "\(Int(power)) W at \(grade)%: \(used) W used at \(v) m/s")
        }
    }

    /// The ride's integration (inertia, 0.1 s steps) settles on that speed, from above or below, on every gradient.
    @Test(arguments: Array(stride(from: -10.0, through: 15.0, by: 1.0)))
    func theRideSettlesOnTheSteadySpeed(grade: Double) {
        for power in [150.0, 300.0] {
            let target = Physics.steadySpeed(power: power, grade: grade, mass: Climbs.mass)
            for start in [target * 0.5, min(target * 1.5, Physics.maxSpeed)] {
                var v = start
                for _ in 0..<2400 { v = Physics.step(v: v, power: power, grade: grade, mass: Climbs.mass, dt: 0.1) }
                #expect(abs(v - target) / target < 0.01, "\(Int(power)) W at \(grade)% from \(start): \(v) m/s, steady \(target)")
            }
        }
    }

    /// Speeds as riders know them on real roads. A 70 kg rider on an 8 kg bike: Alpe d'Huez (13.8 km at 8.1%) in about
    /// 57 minutes at 4 W/kg and 38 at the record pace (6.4 W/kg), and the climbing rate (VAM) within 10% of the coaches'
    /// rule of thumb (W/kg = VAM / (200 + 10 × gradient)) on the gradients it's meant for (6% and up: it leaves out the
    /// air, which matters on gentler roads). On the flat, 200 W is a little over 30 km/h.
    @Test func speedsMatchTheRealWorld() {
        func alpe(_ wkg: Double) -> Double { 13_800 / Physics.steadySpeed(power: wkg * 70, grade: 8.1, mass: 78) / 60 }
        #expect(alpe(4) > 54 && alpe(4) < 61, "Alpe d'Huez at 4 W/kg: \(alpe(4)) min")
        #expect(alpe(6.4) > 36 && alpe(6.4) < 40, "Alpe d'Huez at 6.4 W/kg: \(alpe(6.4)) min")
        for grade in [6.0, 8, 10] {
            for wkg in [3.0, 4, 5, 6] {
                let v = Physics.steadySpeed(power: wkg * 70, grade: grade, mass: 78)
                let vam = v * sin(atan(grade / 100)) * 3600
                let rule = wkg * (200 + 10 * grade)
                #expect(abs(vam - rule) / rule < 0.1, "\(wkg) W/kg up \(grade)%: VAM \(Int(vam)) m/h, the rule says \(Int(rule))")
            }
        }
        let flat = Physics.steadySpeed(power: 200, grade: 0, mass: 87) * 3.6
        #expect(flat > 31 && flat < 36, "200 W on the flat: \(flat) km/h")
    }

    /// You carry speed into a climb and lose it over seconds, not at once; over a crest you pick it up again.
    @Test func inertiaCarriesSpeedIntoAClimbAndOverTheTop() {
        let flat = Physics.steadySpeed(power: 250, grade: 0, mass: Climbs.mass)
        let up = Physics.steadySpeed(power: 250, grade: 8, mass: Climbs.mass)
        var v = flat
        for _ in 0..<50 { v = Physics.step(v: v, power: 250, grade: 8, mass: Climbs.mass, dt: 0.1) }
        #expect(v > up * 1.6, "5 s into an 8% climb you're still carrying speed: \(v) m/s, steady \(up)")
        for _ in 0..<1200 { v = Physics.step(v: v, power: 250, grade: 8, mass: Climbs.mass, dt: 0.1) }
        #expect(abs(v - up) < 0.05)
        // Over the top onto a descent.
        var t = 0.0
        while v < 10, t < 60 { v = Physics.step(v: v, power: 250, grade: -6, mass: Climbs.mass, dt: 0.1); t += 0.1 }
        #expect(t > 3 && t < 20, "from a climbing speed to 36 km/h down a 6% descent in \(t) s")
    }

    /// Easing off on the flat sheds speed in seconds rather than rolling on as if downhill (400 W to 30 W mustn't roll
    /// far); down a descent you still roll; and whatever the road, a steady power holds its steady speed.
    @Test func easingOffShedsSpeedUnlessItsDownhill() {
        func ride(from p0: Double, to p1: Double, grade: Double, seconds: Double) -> Double {
            var v = Physics.steadySpeed(power: p0, grade: grade, mass: Climbs.mass)
            for _ in 0..<Int(seconds * 10) { v = Physics.step(v: v, power: p1, grade: grade, mass: Climbs.mass, dt: 0.1) }
            return v * 3.6
        }
        let five = ride(from: 400, to: 30, grade: 0, seconds: 5), twenty = ride(from: 400, to: 30, grade: 0, seconds: 20)
        let held = Physics.steadySpeed(power: 30, grade: 0, mass: Climbs.mass) * 3.6
        #expect(five < 31, "400 W to 30 W on the flat: \(five) km/h five seconds later")
        #expect(twenty - held < 3, "and \(twenty) km/h after twenty, near the \(held) km/h 30 W holds")
        // Down a 6% descent, stopping pedalling barely slows you.
        let down = ride(from: 300, to: 0, grade: -6, seconds: 5), before = Physics.steadySpeed(power: 300, grade: -6, mass: Climbs.mass) * 3.6
        #expect(before - down < 4, "down 6%: \(before) to \(down) km/h")
        for grade in [-6.0, -2, -1, 0, 2, 8] {
            for power in [100.0, 250, 400] {
                let v = Physics.steadySpeed(power: power, grade: grade, mass: Climbs.mass)
                let after = (0..<200).reduce(v) { u, _ in Physics.step(v: u, power: power, grade: grade, mass: Climbs.mass, dt: 0.1) }
                #expect(abs(after - v) < 0.02, "\(power) W at \(grade)%: holds \(v) m/s, rode \(after)")
            }
        }
    }

    /// Downhill: freewheeling you reach a terminal speed where gravity meets the air, and it's a believable one.
    @Test func descentsReachSaneSpeeds() {
        func terminal(_ grade: Double, _ power: Double) -> Double {
            var v = 5.0
            for _ in 0..<6000 { v = Physics.step(v: v, power: power, grade: grade, mass: Climbs.mass, dt: 0.1) }
            return v * 3.6
        }
        let coast3 = terminal(-3, 0), coast6 = terminal(-6, 0), coast10 = terminal(-10, 0)
        #expect(coast3 > 25 && coast3 < 45, "freewheeling down 3%: \(coast3) km/h")
        #expect(coast6 > 45 && coast6 < 65, "freewheeling down 6%: \(coast6) km/h")
        #expect(coast10 > 60 && coast10 < 85, "freewheeling down 10%: \(coast10) km/h")
        #expect(coast3 < coast6 && coast6 < coast10)
        // Pedalling helps a little, not a lot; nothing passes the cap.
        let pedal10 = terminal(-10, 300)
        #expect(pedal10 > coast10 && pedal10 < coast10 * 1.15)
        #expect(terminal(-25, 1000) <= Physics.maxSpeed * 3.6 + 1e-9)
        // The cap stays far inside what the network accepts from a peer (speeds under 200 m/s).
        #expect(Physics.maxSpeed <= 30)
        // Freewheeling on the flat you slow down and stop.
        var v = 10.0
        for _ in 0..<3000 { v = Physics.step(v: v, power: 0, grade: 0, mass: Climbs.mass, dt: 0.1) }
        #expect(v < 6)
    }

    /// On every map's descents, riding the road's pace: fast, and never silly.
    @Test func everyMapsDescentsAreRideable() {
        for d in MapLibrary.all {
            let c = Climbs.ride(d)
            let r = Climbs.ride(c, from: 0, to: min(c.totalLength - 100, MapLap.of(d).length * 1.05), dt: 0.2)
            // The steepest 300 m of descent: a short pitch (Hyde Park's 50 m at 4.3% beside the Albert Hall) can't carry
            // anyone to 45 km/h, a real descent can.
            let steepest = Climbs.samples(c, d).map { (c.elevation(at: $0 + 300) - c.elevation(at: $0)) / 3 }.min() ?? 0
            #expect(r.top * 3.6 < 85, "\(d.id): top speed \(r.top * 3.6) km/h")
            if steepest < -4 { #expect(r.top * 3.6 > 45, "\(d.id): top speed \(r.top * 3.6) km/h down \(steepest)%") }
        }
    }

    /// The app's promise: a climb planned to take four minutes at target power takes about four minutes. Ridden from
    /// the foot at its own speed, exactly; rolling in off the flat you carry speed into it and gain a few seconds (up to
    /// about 4%: the kinetic energy of the faster flat speed, spent on the first hundred metres), never lose any.
    @Test func aFourMinuteClimbTakesFourMinutes() {
        for grade in [3.0, 6.0, 9.0] {
            let power = Climbs.ftp * CourseGenerator.pctForGrade(grade)
            let length = Physics.steadySpeed(power: power, grade: grade, mass: Climbs.mass) * 240
            // Rolling in off the flat at the flat's target, carrying its speed into the climb.
            var v = Physics.steadySpeed(power: Climbs.ftp * 0.7, grade: 0, mass: Climbs.mass)
            var d = 0.0, t = 0.0
            while d < length {
                v = Physics.step(v: v, power: power, grade: grade, mass: Climbs.mass, dt: 0.1)
                d += v * 0.1
                t += 0.1
            }
            #expect(t <= 240 && t > 240 * 0.95, "a 4-minute climb at \(grade)% rolled into off the flat took \(t) s")
            // From the foot at the climb's own speed.
            v = Physics.steadySpeed(power: power, grade: grade, mass: Climbs.mass)
            d = 0; t = 0
            while d < length {
                v = Physics.step(v: v, power: power, grade: grade, mass: Climbs.mass, dt: 0.1)
                d += v * 0.1
                t += 0.1
            }
            #expect(abs(t - 240) < 0.5, "a 4-minute climb at \(grade)% took \(t) s")
        }
    }

    /// The same on the maps: every timed climb (KOM) ridden at the road's pace takes the time the course says it will
    /// (what the HUD counts down to the top), carrying speed in off the road before it as a rider does.
    @Test func everyKOMTakesTheTimeTheCourseSays() {
        for d in MapLibrary.all {
            let c = Climbs.ride(d, minutes: 300)
            let koms = c.raceSegments.filter { $0.kind == .kom && $0.end < c.totalLength - 500 && $0.end < MapLap.of(d).length * 1.5 }
            let times = Climbs.passTimes(c, koms.flatMap { [$0.start, $0.end] })
            for seg in koms {
                let planned = c.remainingTime(from: seg.start) - c.remainingTime(from: seg.end)
                guard let a = times[seg.start], let b = times[seg.end] else {
                    Issue.record("\(d.id) \(seg.name): the ride never reached it"); continue
                }
                let ridden = b - a
                #expect(abs(ridden - planned) / planned < 0.02, "\(d.id) \(seg.name): ridden in \(Int(ridden)) s, planned \(Int(planned)) s")
            }
        }
    }
}

// MARK: - The ride screen

struct ClimbAnnouncementTests {
    /// Every climb on every map is announced by name (its own, or the street it's on), never as just "Climb", on the
    /// main road; and every timed climb (KOM) has one.
    @Test func everyClimbHasAName() {
        for d in MapLibrary.all {
            let lap = MapLap.of(d)
            for f in lap.course.features where f.kind == .climb {
                #expect(f.name?.isEmpty == false, "\(d.id): the climb at \(Int(f.start)) m has no name")
            }
            for s in lap.segments where s.kind == .kom {
                #expect(s.name != "Climb", "\(d.id): the KOM at \(Int(s.start)) m has no name")
            }
            // A solo ride's climbs are the lap's, named the same.
            let ride = Climbs.ride(d)
            for f in ride.features where f.kind == .climb && f.end < lap.length {
                #expect(f.name == lap.course.features.first { $0.kind == .climb && abs($0.start - f.start) < 1 }?.name, "\(d.id) at \(Int(f.start)) m")
            }
        }
    }

    /// The countdowns follow your pace: ride a stretch in the plan's time and they stay as planned; take longer (easier by
    /// hand, or a trainer that doesn't hold the target) and they stretch, eased in, within sane bounds.
    @Test func countdownsFollowYourPace() {
        #expect(RideEngine.easedPace(1, took: 60, planned: 60) == 1)
        var f = 1.0
        for _ in 0..<12 { f = RideEngine.easedPace(f, took: 72, planned: 60) }
        #expect(abs(f - 1.2) < 0.001, "a fifth slower: \(f)")
        #expect(RideEngine.easedPace(1, took: 600, planned: 60) == 1.5, "one stretch moves it half way, capped at twice")
        #expect(RideEngine.easedPace(1, took: 1, planned: 60) == 0.75)
    }
}

// MARK: - One profile

struct RoadProfileTests {
    /// The physics, the HUD, the trainer and the 3D road have one gradient at every point of every map, on the main road,
    /// on every fork's other road, and across the lap line; and the lap the multiplayer riders share is the same road.
    @Test func everyoneSeesOneGradient() {
        for d in MapLibrary.all {
            let base = Climbs.ride(d)
            let route = RouteMap.build(base: base, design: d)
            let lap = MapLap.of(d)
            let c = Climbs.allAlternatives(base)
            // London levels the two sides of a street ridden both ways in the 3D road (`RouteMap.levelled`); a touch.
            let tolerance = Climbs.isLondon(d) ? 1.0 : 0.3
            // Where the lap meets itself on the level (a crossing, its start line, a fork's two ends) the drawn road is
            // brought to one height and eased back (`RouteMap.levelCrossings`, `settle`): a little off there, by design.
            let main = route.main
            var joins: [(at: SIMD2<Float>, reach: Float)] = [(main.position(0), 290)]
            for c in RouteMap.findCrossings(main) where c.drop < 0.05 { joins.append((c.point, 95)) }
            for f in route.lapForkTemplates { joins += [(main.position(f.start), 160), (main.position(f.start + f.mainLength), 160)] }
            var worst = 0.0, joined = (off: 0.0, x: 0.0)
            for x in Climbs.samples(c, d) {
                let physics = c.grade(at: x)
                // The 3D road the rider rides through, 10 m either side (the slope the bike is drawn at), as ridden: it's
                // drawn `relief` times as steep (`RouteMap.relief`), the same road made taller.
                let road = Double(route.point(x + 10, in: c).y - route.point(x - 10, in: c).y) / 20 * 100 / route.relief
                let here = route.point(x, in: c), off = abs(road - physics)
                if joins.contains(where: { simd_distance($0.at, SIMD2(here.x, here.z)) < $0.reach }) {
                    if off > joined.off { joined = (off, x) }
                } else {
                    worst = max(worst, off)
                }
                // The lap the riders share (multiplayer, the network bots): the same road, exactly.
                let p = c.place(x)
                let line = p.line < 0 ? -1 : p.line % max(lap.forks.count, 1)
                #expect(abs(lap.grade(line: line, s: p.s) - physics) < 1e-9, "\(d.id) at \(x): lap \(lap.grade(line: line, s: p.s)), ride \(physics)")
                // The trainer's target comes from the same gradient.
                let s = c.segment(at: x)
                if s.kind != .effort {
                    #expect(abs(c.targetPct(at: x) - CourseGenerator.roadPct(grade: physics, kind: s.kind, mode: .justRide)) < 1e-12)
                }
            }
            print("[slope] \(d.id): \(worst)% off at most, \(joined.off)% where it meets itself (at \(joined.x) m)")
            #expect(worst < tolerance, "\(d.id): the 3D road's slope is \(worst)% off the physics somewhere")
            #expect(joined.off < 3, "\(d.id): \(joined.off)% off the physics where it meets itself, at \(joined.x) m")
        }
    }

    /// The ride engine's own numbers: the HUD's gradient is the physics' gradient, and the target sent to the trainer
    /// is the road's pace at the gradient where you are.
    @MainActor
    @Test func theRideEngineUsesTheOneGradient() {
        let d = MapLibrary.find("geant")!
        var req = CourseRequest(mapID: d.id)
        var plan = SoloPlan()
        plan.mode = .justRide
        req.solo = plan
        let profile = RiderProfile()
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        let e = RideEngine(course: course, profile: profile, settings: AppSettings(), difficulty: .matched, opponents: [], hub: TrainerHub())
        for stop in [1200.0, 3100.0, 5000.0, 8800.0, 9100.0] {
            e.fastForward(to: stop)
            let g = e.course.grade(at: e.distance)
            #expect(abs(e.basePct - CourseGenerator.roadPct(grade: g, kind: e.currentSegment.kind, mode: .justRide)) < 1e-12)
        }
    }

    /// No steps in the gradient anywhere: a road eases from one gradient to the next. Over any 10 m of any map (lap
    /// lines and junctions included) the gradient changes by no more than 1.5%.
    @Test func noStepsInTheGradient() {
        for d in MapLibrary.all {
            let c = Climbs.allAlternatives(Climbs.ride(d))
            var worst = (0.0, 0.0)
            for x in Climbs.samples(c, d) {
                let step = abs(c.grade(at: x + 10) - c.grade(at: x))
                if step > worst.0 { worst = (step, x) }
            }
            #expect(worst.0 <= 1.5, "\(d.id): the gradient changes \(worst.0)% in 10 m at \(worst.1) m")
            let main = MapLap.of(d).road.main
            for x in stride(from: -50.0, to: main.length + 50, by: 5) {
                #expect(abs(main.grade(at: x + 10) - main.grade(at: x)) <= 1.5, "\(d.id) lap at \(x)")
            }
        }
    }

    /// Gradients within what real roads have: London's streets up to 7% (Cedars Road's steep start is 6.9% over its
    /// steepest 25 m on the Environment Agency's terrain model; its legs, measured by the city's rule, reach 6.3%); the
    /// island's mountain roads and Richmond Park's road up to 12% (the Col du Géant is Alpe d'Huez's
    /// shape, 11% at its steepest with 13% passages in the real climb; Richmond's LIDAR has Broomfield Hill at 11.7% over
    /// 100 m, the climb databases 11.6%). And the smoothing never makes a road steeper than its steepest leg.
    @Test func gradientsStayWithinRealLimits() {
        for d in MapLibrary.all {
            let lap = MapLap.of(d)
            let legMax = (lap.course.segments + lap.forks.flatMap(\.altSegments)).map { abs($0.grade) }.max() ?? 0
            // (Jezero's roads, on Mars, are the real crater's ground graded to 14.5% at most: Jezero Delta's steepest leg, up
            // the delta front, is 9%.)
            let limit = Climbs.isLondon(d) ? 7.0 : (d.lockedTo == [.mars] ? 14.5 : 12.0)
            #expect(legMax <= limit, "\(d.id): a leg of \(legMax)%")
            let c = Climbs.allAlternatives(Climbs.ride(d))
            let steepest = Climbs.samples(c, d).map { abs(c.grade(at: $0)) }.max() ?? 0
            #expect(steepest <= legMax + 0.05, "\(d.id): the road reaches \(steepest)% where its legs are at most \(legMax)%")
        }
    }

    /// The lap line is seamless: the road comes back to the height it left at with the gradient it left at, and every
    /// lap of a ride has the same gradients as the first.
    @Test func theLapLineIsSeamless() {
        for d in MapLibrary.all {
            let lap = MapLap.of(d)
            let main = lap.road.main
            #expect(abs(main.elevation(at: main.length) - main.elevation(at: 0)) < 0.001, "\(d.id)")
            #expect(abs(main.grade(at: main.length - 0.01) - main.grade(at: 0.01)) < 0.01, "\(d.id)")
            let c = Climbs.ride(d)
            guard c.totalLength > lap.length * 3 else { continue }
            for s in stride(from: 0.0, to: lap.length, by: 7) where c.forks.allSatisfy({ $0.tookAlt != true }) {
                #expect(abs(c.grade(at: s) - c.grade(at: s + lap.length)) < 1e-9)
                #expect(abs(c.grade(at: s + lap.length) - c.grade(at: s + 2 * lap.length)) < 1e-9)
            }
            // Before the start line is the end of the lap.
            #expect(abs(c.grade(at: 0) - main.grade(at: 0)) < 1e-9)
        }
    }

    /// A fork's other road leaves and rejoins the main road at its height and gradient.
    @Test func forksMeetTheMainRoad() {
        for d in MapLibrary.all {
            let lap = MapLap.of(d)
            for f in lap.forks {
                let b = lap.road.profile(f.id), main = lap.road.main
                #expect(abs(b.elevation(at: 0) - main.elevation(at: f.start)) < 0.01, "\(d.id) fork \(f.id) leaves off the road")
                #expect(abs(b.elevation(at: f.altLength) - main.elevation(at: f.start + f.mainLength)) < 0.01, "\(d.id) fork \(f.id) rejoins off the road")
                #expect(abs(b.grade(at: 0) - main.grade(at: f.start)) < 0.25, "\(d.id) fork \(f.id): a kink leaving")
                #expect(abs(b.grade(at: f.altLength) - main.grade(at: f.start + f.mainLength)) < 0.25, "\(d.id) fork \(f.id): a kink rejoining")
            }
        }
    }

    /// Where a route rides the same street twice, in either direction (an out-and-back like Clapham's Cedars Road and
    /// Queenstown Road), the two passes have the same heights: within 0.5 m all along, before the 3D road levels them.
    @Test func sameStreetAgreesBothWays() {
        for d in MapLibrary.all {
            let lap = MapLap.of(d)
            let line = RouteMap.build(base: lap.course, design: d).main
            let n = line.count
            let cell: Float = 12
            var grid: [SIMD2<Int32>: [Int]] = [:]
            func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down))) }
            for i in 0..<n { grid[key(line.xz[i]), default: []].append(i) }
            let apart = Int(150 / RoutePolyline.step)
            var run = 0
            var worst = (0.0, 0.0, 0.0)
            for i in 0..<n {
                // The nearest point of the road at least 150 m away along it, running alongside (either direction).
                var best: (d: Float, j: Int)?
                for dj in -1...1 {
                    for di in -1...1 {
                        for j in grid[key(line.xz[i]) &+ SIMD2(Int32(di), Int32(dj))] ?? [] where abs(j - i) > apart && n - abs(j - i) > apart {
                            let dist = simd_distance(line.xz[i], line.xz[j])
                            if dist < 12, best == nil || dist < best!.d { best = (dist, j) }
                        }
                    }
                }
                guard let best else { run = 0; continue }
                let si = Double(i) * RoutePolyline.step, sj = Double(best.j) * RoutePolyline.step
                guard abs(simd_dot(line.direction(si), line.direction(sj))) > 0.9 else { run = 0; continue }
                run += 1
                // A street, not a junction brushing past: 60 m alongside.
                guard run >= 12 else { continue }
                let gap = abs(lap.road.main.elevation(at: si) - lap.road.main.elevation(at: sj))
                if gap > worst.0 { worst = (gap, si, sj) }
            }
            #expect(worst.0 <= 0.5, "\(d.id): \(d.roadName(atFraction: worst.1 / lap.length) ?? "the road") at \(Int(worst.1)) m and \(Int(worst.2)) m differ by \(worst.0) m")
        }
    }
}

// MARK: - The trainer

struct TrainerTargetTests {
    @Test func ergSendsAreRateLimited() {
        // A big step goes at once; a small one waits for the second; nothing changes, nothing goes (until the refresh).
        #expect(ErgSendPolicy.shouldSend(200, last: nil, sinceLast: 0, ready: true))
        #expect(ErgSendPolicy.shouldSend(230, last: 200, sinceLast: 0.1, ready: true))
        #expect(!ErgSendPolicy.shouldSend(205, last: 200, sinceLast: 0.5, ready: true))
        #expect(ErgSendPolicy.shouldSend(205, last: 200, sinceLast: 1.0, ready: true))
        #expect(!ErgSendPolicy.shouldSend(200, last: 200, sinceLast: 10, ready: true))
        #expect(ErgSendPolicy.shouldSend(200, last: 200, sinceLast: 15, ready: true))
        #expect(ErgSendPolicy.shouldSend(200, last: 200, sinceLast: 1, ready: false))
    }

    /// Up and over every climb on every map, the trainer is led smoothly: the target follows the road's gradient, so it
    /// changes a few watts a second, never in a jump. Sent at most once a second unless the change is big, and never
    /// more than about a second behind.
    @Test(arguments: [SoloMode.justRide, .race])
    func trainerTargetsFollowTheRoadSmoothly(mode: SoloMode) {
        for d in MapLibrary.all {
            let c = Climbs.ride(d, mode: mode)
            let dt = 0.1
            var x = 0.0, v = 8.0, clock = 0.0
            var last: Int?, lastAt = -100.0
            var onRoad = false
            var worstJump = 0, worstLag = 0, sends = 0, fast = 0
            let end = min(c.totalLength - 200, MapLap.of(d).length * 1.1)
            while x < end {
                let s = c.segment(at: x)
                let want = Int((Climbs.ftp * c.targetPct(at: x)).rounded())
                // A sprint, the race starting, the cool-down: steps by design. Everything else is the road.
                let road = s.kind != .effort && s.kind != .warmup && s.kind != .cooldown
                let wasOnRoad = onRoad
                onRoad = road
                if ErgSendPolicy.shouldSend(want, last: last, sinceLast: clock - lastAt, ready: true) {
                    if road, wasOnRoad, let l = last {
                        worstJump = max(worstJump, abs(want - l))
                        if clock - lastAt < ErgSendPolicy.interval { fast += 1 }
                    }
                    last = want
                    lastAt = clock
                    sends += 1
                }
                if road, wasOnRoad, let l = last { worstLag = max(worstLag, abs(want - l)) }
                // The rider holds what the trainer was sent.
                v = Physics.step(v: v, power: Double(last ?? want), grade: c.grade(at: x), mass: Climbs.mass, dt: dt)
                x += v * dt
                clock += dt
            }
            #expect(worstJump <= 20, "\(d.id) \(mode): the target jumped \(worstJump) W on the road")
            #expect(worstLag <= 20, "\(d.id) \(mode): the trainer was \(worstLag) W behind the road")
            #expect(Double(sends) <= clock / ErgSendPolicy.interval + Double(fast) + 5, "\(d.id) \(mode): \(sends) sends in \(clock) s")
        }
    }

    /// Freewheeling down a hill you keep rolling; stop pedalling on the flat or uphill and you brake to a stop after 3 s.
    @Test func freewheelingDownhillKeepsRolling() {
        #expect(!RideEngine.brakesWhenIdle(idleFor: 2, grade: 0, speed: 8))
        #expect(RideEngine.brakesWhenIdle(idleFor: 3.5, grade: 0, speed: 8))
        #expect(RideEngine.brakesWhenIdle(idleFor: 3.5, grade: 4, speed: 3))
        #expect(!RideEngine.brakesWhenIdle(idleFor: 10, grade: -5, speed: 15), "coasting down a 5% descent")
        #expect(RideEngine.brakesWhenIdle(idleFor: 10, grade: -5, speed: 1), "stopped on a descent: a foot down")
        #expect(RideEngine.brakesWhenIdle(idleFor: 25, grade: -5, speed: 15), "off the bike")
    }
}

// MARK: - The riders

@MainActor
struct BotClimbingTests {
    /// The computer riders climb at the speed their power implies, by the same physics as yours: up the Col du Géant,
    /// each rider's average speed is the steady speed for its average power within a few percent, and a rider at the
    /// same power as you climbs at your speed.
    @Test func botsClimbAtTheSpeedTheirPowerImplies() throws {
        let d = MapLibrary.find("geant")!
        let c = Climbs.ride(d, mode: .race)
        let kom = try #require(c.raceSegments.first { $0.kind == .kom })
        for p in BotProfile.roster.prefix(6) {
            let b = BotRider(profile: p, formationOffset: 0, courseLength: c.totalLength, seed: 3)
            b.distance = kom.start + 500
            b.speed = 4.5
            var ctx = BotRider.StepContext(course: c, ftp: Climbs.ftp, mass: Climbs.mass, difficulty: .matched, raceTime: 0,
                                           userDistance: b.distance, finalSprint: false)
            var t = 0.0, sumV = 0.0, sumSteady = 0.0, n = 0.0
            while b.distance < kom.end - 500 && t < 3600 {
                ctx = BotRider.StepContext(course: c, ftp: Climbs.ftp, mass: Climbs.mass, difficulty: .matched, raceTime: t,
                                           userDistance: b.distance, finalSprint: false)
                b.step(0.1, ctx)
                t += 0.1
                if t > 60 {
                    sumV += b.speed
                    sumSteady += Physics.steadySpeed(power: b.power, grade: c.grade(at: b.distance), mass: Climbs.mass)
                    n += 1
                }
            }
            let avg = sumV / max(n, 1), implied = sumSteady / max(n, 1)
            #expect(abs(avg - implied) / implied < 0.04, "\(p.short): climbs at \(avg * 3.6) km/h, its power says \(implied * 3.6)")
            #expect(avg * 3.6 > 8 && avg * 3.6 < 30, "\(p.short): \(avg * 3.6) km/h up the Col du Géant")
        }
    }
}

/// The ride's per-second record: each second averages exactly one second of riding, whatever the ticks. (The part of a
/// tick past a second's end counts too: carried with no power, it would make every second read about 5% low.)
struct SecondAveragerTests {
    @Test func everySecondReadsThePowerRidden() {
        // Ten uneven ticks a second, as the ride's loop gives.
        let ticks = [0.1, 0.104, 0.097, 0.113, 0.1, 0.09, 0.15, 0.1, 0.12, 0.101]
        var a = SecondAverager()
        var got: [(power: Double, cadence: Double)] = []
        var ridden = 0.0
        for i in 0..<600 {
            got += a.add(ticks[i % ticks.count], power: 200, cadence: 90)
            ridden += ticks[i % ticks.count]
        }
        #expect(got.count == Int(ridden))
        for s in got {
            #expect(abs(s.power - 200) < 1e-6)
            #expect(abs(s.cadence - 90) < 1e-6)
        }
    }

    @Test func aChangeOfPowerLandsInTheSecondItHappened() {
        // 0.15 s ticks: 100 W for 1.2 s, then 300 W. The second to 2 s is 0.2 s at 100 W and 0.8 s at 300 W.
        var a = SecondAverager()
        var got: [Double] = []
        for _ in 0..<8 { got += a.add(0.15, power: 100, cadence: 0).map(\.power) }
        for _ in 0..<13 { got += a.add(0.15, power: 300, cadence: 0).map(\.power) }
        #expect(got.count == 3)
        #expect(abs(got[0] - 100) < 1e-6)
        #expect(abs(got[1] - 260) < 1e-6)
        #expect(abs(got[2] - 300) < 1e-6)
    }

    @Test func aLongTickFillsEverySecondItCovers() {
        // Half a second at 100 W, then a 2 s tick (the loop held up) at 250 W.
        var a = SecondAverager()
        let got = a.add(0.5, power: 100, cadence: 80) + a.add(2, power: 250, cadence: 80)
        #expect(got.count == 2)
        #expect(abs(got[0].power - 175) < 1e-6)
        #expect(abs(got[1].power - 250) < 1e-6)
        #expect(a.add(0, power: 999, cadence: 0).isEmpty)
    }
}
