import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

struct CourseTests {
    @Test(arguments: CourseType.allCases)
    func durationsMatchRequest(type: CourseType) {
        for minutes in [20, 45, 90] {
            let req = CourseRequest(type: type, intervalStyle: .vo2, durationMin: minutes, intensity: .moderate, seed: 99)
            let c = CourseGenerator.make(req, ftp: 250, mass: 87)
            #expect(abs(c.estDuration - Double(minutes) * 60) < 5, "\(type) \(minutes) min came out at \(c.estDuration)")
            #expect(c.raceStart > 0 && c.raceFinish > c.raceStart && c.totalLength > c.raceFinish)
            #expect(c.segments.allSatisfy { $0.length > 0 && $0.targetPct > 0.3 && $0.targetPct < 1.6 })
        }
    }

    @Test(arguments: IntervalStyle.allCases)
    func intervalStylesFit(style: IntervalStyle) {
        let req = CourseRequest(type: .intervals, intervalStyle: style, durationMin: 60, intensity: .moderate, seed: 1)
        let c = CourseGenerator.make(req, ftp: 250, mass: 87)
        #expect(c.effortCount >= 1)
        #expect(abs(c.estDuration - 3600) < 5)
    }

    @Test func hillyHasClimbsAndIsDeterministic() {
        // A hilly hour on the Trefoil: three leaves, each with its climb, more than twice round.
        let req = CourseRequest(type: .hilly, durationMin: 60, seed: 1234, mapID: "trefoil")
        let a = CourseGenerator.make(req, ftp: 250, mass: 87)
        let b = CourseGenerator.make(req, ftp: 250, mass: 87)
        #expect(a.climbCount >= 3)
        #expect(a.totalLength == b.totalLength)
        #expect(a.ascent > 200)
    }

    @Test func lookups() {
        let c = CourseGenerator.make(CourseRequest(type: .rolling, durationMin: 30, seed: 5), ftp: 250, mass: 87)
        #expect(c.segmentIndex(at: 0) == 0)
        #expect(c.segmentIndex(at: c.totalLength) == c.segments.count - 1)
        #expect(c.remainingTime(from: 0) == c.estDuration)
        #expect(c.remainingTime(from: c.totalLength) == 0)
    }
}

struct PhysicsTests {
    @Test func flatSpeedIsPlausible() {
        let v = Physics.steadySpeed(power: 250, grade: 0, mass: 87)
        #expect(v > 9.5 && v < 11)
    }

    @Test func climbingIsSlowAndDescendingFast() {
        let up = Physics.steadySpeed(power: 250, grade: 7, mass: 87)
        let down = Physics.steadySpeed(power: 120, grade: -6, mass: 87)
        #expect(up > 3 && up < 4.5)
        #expect(down > 13 && down < 20)
    }

    @Test func dynamicsConvergeToSteadyState() {
        var v = 0.0
        for _ in 0..<3000 { v = Physics.step(v: v, power: 250, grade: 0, mass: 87, dt: 0.1) }
        #expect(abs(v - Physics.steadySpeed(power: 250, grade: 0, mass: 87)) < 0.05)
    }
}

@MainActor
struct RaceBalanceTests {
    /// A rider holding target power should finish near the matched bots. Prints the margins.
    @Test(arguments: [CourseType.flat, .hilly, .mountain, .intervals, .crit, .timeTrial, .hillRepeats])
    func matchedBotsFinishClose(type: CourseType) {
        let ftp = 250.0, mass = 87.0
        let course = CourseGenerator.make(CourseRequest(type: type, intervalStyle: .vo2, durationMin: 60, seed: 77), ftp: ftp, mass: mass)
        let bots = BotProfile.roster.enumerated().map { i, p in
            BotRider(profile: p, formationOffset: 0, courseLength: course.totalLength, seed: UInt64(i + 1))
        }
        var d = course.raceStart, v = 9.0, t = 0.0, userFinish: Double?
        for b in bots { b.distance = d; b.speed = v }
        let dt = 0.2
        while (userFinish == nil || bots.contains { $0.finishTime == nil }) && t < 3 * 3600 {
            let p = ftp * course.segment(at: d).targetPct
            let riders = [RiderPosition(id: "you", distance: d, speed: v)] + bots.map { RiderPosition(id: $0.id, distance: $0.distance, speed: $0.speed) }
            v = Physics.step(v: v, power: p, grade: course.grade(at: d), mass: mass, dt: dt, drag: Drafting.drag(for: "you", at: d, among: riders))
            d += v * dt
            t += dt
            if userFinish == nil && d >= course.raceFinish { userFinish = t }
            var ctx = BotRider.StepContext(course: course, ftp: ftp, mass: mass, difficulty: .matched, raceTime: t,
                                           userDistance: d, finalSprint: true)
            ctx.riders = riders
            ctx.segments = course.raceSegments
            for b in bots { b.step(dt, ctx) }
        }
        guard let you = userFinish else { Issue.record("user never finished"); return }
        var lines: [String] = []
        for b in bots {
            let gap = (b.finishTime ?? .infinity) - you
            lines.append("\(b.profile.short): \(gap >= 0 ? "+" : "")\(Int(gap))s")
            // Real routes (Velora's Col du Géant, the Corniche) spread the field more than made-up terrain does. Hill
            // repeats ride the Col du Géant, which is Alpe d'Huez's shape: an hour's climbing, where riders a few percent
            // apart finish minutes apart, as they do on the real climb.
            let allowed: Double = type == .hillRepeats ? 450 : 300
            #expect(abs(gap) < allowed, "\(b.profile.short) finished \(Int(gap)) s from you on \(type)")
        }
        print("[\(type)] you \(Int(you))s · " + lines.joined(separator: ", "))
    }
}

struct SettingsAndSharingTests {
    @Test func oldSettingsStillDecode() throws {
        let old = #"{"units":"imperial","voiceEnabled":false,"voiceVolume":0.5,"aiBanter":true,"chat":"chatty","biasStep":0.05,"autoPause":false,"demoBike":true}"#
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        #expect(s.units == .imperial && s.chat == .chatty && s.demoBike)
        #expect(s.soundtrack && !s.voiceEnabled && !s.stravaAutoUpload)
    }

    /// Voices are Kokoro only and off until turned on: they stay on only for someone who had chosen Kokoro.
    @Test func voicesStayOnOnlyForKokoro() throws {
        func decode(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }
        #expect(!AppSettings().voiceEnabled)
        #expect(try decode(#"{"voiceEnabled":true,"voiceProvider":"kokoro"}"#).voiceEnabled)
        #expect(try !decode(#"{"voiceEnabled":true,"voiceProvider":"device"}"#).voiceEnabled)
        #expect(try !decode(#"{"voiceEnabled":true,"voiceProvider":"openAI"}"#).voiceEnabled)
        #expect(try !decode(#"{"voiceEnabled":false,"voiceProvider":"kokoro"}"#).voiceEnabled)
        #expect(try !decode(#"{"voiceEnabled":true}"#).voiceEnabled)
        // Turned on in this version, they're on at the next launch.
        var on = AppSettings()
        on.voiceEnabled = true
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(on)) == on)
    }

    @Test func stravaMultipartIsWellFormed() {
        let body = StravaService.multipart(boundary: "B", fields: ["data_type": "tcx", "trainer": "1"],
                                           file: Data("<xml/>".utf8), fileName: "ride.tcx")
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.hasPrefix("--B\r\nContent-Disposition: form-data; name=\"data_type\"\r\n\r\ntcx\r\n"))
        #expect(text.contains("filename=\"ride.tcx\"\r\nContent-Type: application/xml\r\n\r\n<xml/>\r\n--B--\r\n"))
        #expect(String(decoding: StravaService.formBody(["code": "a b&c", "grant_type": "x"]), as: UTF8.self) == "code=a%20b%26c&grant_type=x")
    }

    /// Bikar's Strava app signs in through Bikar's sign-in helper: an https address on bikar.app (and nowhere else:
    /// it's handed riders' tokens), asked in JSON.
    @Test func stravaHelperRequests() throws {
        #expect(StravaService.helperAddress(" https://www.bikar.app/hs/serverless/bikar-strava-2 ")
                == URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2"))
        #expect(StravaService.helperAddress("https://helper.example/strava") == nil, "only bikar.app")
        #expect(StravaService.helperAddress("http://www.bikar.app/hs/serverless/bikar-strava") == nil)
        #expect(StravaService.helperAddress("www.bikar.app/hs/serverless/bikar-strava") == nil)
        #expect(StravaService.helperAddress(nil) == nil)
        #expect(StravaService.helperAddress(StravaService.defaultHelper.absoluteString) == StravaService.defaultHelper)
        #expect(StravaService.helperBody(.code("c0de"), clientID: "123") == ["action": "code", "code": "c0de", "client_id": "123"])
        #expect(StravaService.helperBody(.refresh("r1"), clientID: nil) == ["action": "refresh", "refresh_token": "r1"])
        let get = StravaService.helperRequest(StravaService.defaultHelper, body: nil)
        #expect(get.httpMethod == "GET")
        #expect(get.httpBody == nil)
        let post = StravaService.helperRequest(StravaService.defaultHelper, body: ["action": "code", "code": "c0de"])
        #expect(post.httpMethod == "POST")
        #expect(post.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let sent = try JSONSerialization.jsonObject(with: try #require(post.httpBody)) as? [String: String]
        #expect(sent == ["action": "code", "code": "c0de"])
        // Strava's sign-in page is for whichever app's id it's given, and comes back to the app.
        let page = URLComponents(url: StravaService.authorizeURL(clientID: "123", state: "abc"), resolvingAgainstBaseURL: false)
        #expect(page?.queryItems?.first { $0.name == "client_id" }?.value == "123")
        #expect(page?.queryItems?.first { $0.name == "redirect_uri" }?.value == "bikar://localhost")
    }

    /// Only Strava turning down the rider's token ends their sign-in. The helper's own trouble, or a web host's error
    /// page while it moves, mustn't disconnect everyone.
    @Test func onlyStravaEndsASignIn() {
        let helper = StravaService.Route.helper(StravaService.defaultHelper)
        let own = StravaService.Route.own(.init(id: "1", secret: "s"))
        let strava = Data(#"{"from":"strava","message":"Bad Request","errors":[]}"#.utf8)
        let itself = Data(#"{"from":"helper","message":"This helper has no Strava app set up."}"#.utf8)
        let page = Data("<html>Not found</html>".utf8)
        #expect(StravaService.signInIsGone(400, strava, route: helper))
        #expect(StravaService.signInIsGone(401, strava, route: helper))
        #expect(!StravaService.signInIsGone(400, itself, route: helper))
        #expect(!StravaService.signInIsGone(400, page, route: helper))
        #expect(!StravaService.signInIsGone(502, strava, route: helper))
        #expect(!StravaService.signInIsGone(429, strava, route: helper))
        // With the rider's own app it's Strava answering directly.
        #expect(StravaService.signInIsGone(400, page, route: own))
        #expect(!StravaService.signInIsGone(500, page, route: own))

        func says(_ status: Int, _ body: Data, _ route: StravaService.Route) -> String {
            StravaService.failure(status, body, route: route).errorDescription ?? ""
        }
        let full = Data(#"{"from":"strava","message":"Limit of connected athletes exceeded","errors":[]}"#.utf8)
        #expect(says(403, full, helper).contains("full"))
        #expect(says(403, full, own).contains("full"))
        #expect(says(403, Data(#"{"from":"strava","message":"Too many athletes"}"#.utf8), helper).contains("full"))
        #expect(says(503, itself, helper) == "Bikar's Strava sign-in: This helper has no Strava app set up.")
        #expect(says(404, page, helper) == "Bikar's Strava sign-in: it isn't answering (404). Try again shortly.")
        #expect(says(400, strava, helper) == "Strava said 400: Bad Request")
    }

    /// Strava sign-ins saved by versions without the helper still read: they name no app and no helper.
    @Test func olderStravaSignInsStillRead() throws {
        let old = #"{"access":"a","refresh":"r","expiresAt":1,"athlete":"A Rider"}"#
        let t = try JSONDecoder().decode(StravaService.Tokens.self, from: Data(old.utf8))
        #expect(t.clientID == nil)
        #expect(t.viaHelper == nil)
        #expect(t.athlete == "A Rider")
    }

    /// The helper's address from the status file is kept for next launch; no address, or one off bikar.app, means the
    /// built-in one.
    @MainActor @Test func theStravaHelperAddressIsKept() {
        let name = "bikar.tests.strava.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let strava = StravaService(defaults: defaults)
        #expect(strava.helper == StravaService.defaultHelper)
        strava.useHelper(URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2"))
        #expect(strava.helper.absoluteString == "https://www.bikar.app/hs/serverless/bikar-strava-2")
        #expect(StravaService(defaults: defaults).helper.absoluteString == "https://www.bikar.app/hs/serverless/bikar-strava-2")
        strava.useHelper(URL(string: "https://helper.example/strava"))
        #expect(strava.helper == StravaService.defaultHelper, "another host is refused")
        strava.useHelper(URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2"))
        strava.useHelper(URL(string: "http://insecure.example/strava"))
        #expect(strava.helper == StravaService.defaultHelper)
        strava.useHelper(nil)
        #expect(StravaService(defaults: defaults).helper == StravaService.defaultHelper)
    }

    /// A retried upload Strava already has counts as done, with the existing activity's id.
    @Test func stravaDuplicateIsTheExistingActivity() {
        #expect(StravaService.duplicateActivity("Bikar-Lakeside.tcx duplicate of activity 12345678") == 12345678)
        #expect(StravaService.duplicateActivity("Bikar-Lakeside.tcx duplicate of activity 42.") == 42)
        #expect(StravaService.duplicateActivity("Error parsing file") == nil)
    }

    /// Notes are escaped, a ride without samples has no (invalid) empty track, and file names are plain.
    @Test @MainActor func tcxIsWellFormed() throws {
        let r = RideRecord(id: UUID(), date: Date(timeIntervalSince1970: 1_800_000_000), courseName: "Race of Truth: <Saltmarsh> & Co",
                           courseSubtitle: "Test", courseType: .flat, movingTime: 3600, distance: 20_000, ascent: 100,
                           avgPower: 200, normalizedPower: 210, maxPower: 400, avgCadence: 90, avgHR: nil, maxHR: nil,
                           kilojoules: 720, tss: 60, intensityFactor: 0.8, ftp: 250, placing: nil, fieldSize: 1,
                           raceTime: nil, results: [], completed: true, stravaActivityID: nil)
        let empty = TCX.document(r, samples: [])
        #expect(!empty.contains("<Track>"))
        #expect(empty.contains("Race of Truth: &lt;Saltmarsh&gt; &amp; Co"))
        let full = TCX.document(r, samples: [RideSample(t: 1, p: 200, c: 90, hr: nil, v: 9, d: 9, e: 0, tw: 200)])
        #expect(full.contains("<Track>") && full.contains("<Trackpoint>"))
        #expect(XMLParser(data: Data(full.utf8)).parse())
        #expect(XMLParser(data: Data(empty.utf8)).parse())

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = RideHistory(folder: folder, sync: nil)
        #expect(history.add(r, samples: [RideSample(t: 1, p: 200, c: 90, hr: nil, v: 9, d: 9, e: 0, tw: 200)]))
        let a = try #require(history.exportTCX(r)), b = try #require(history.exportTCX(r))
        #expect(a.lastPathComponent == "Bikar-Race-of-Truth-Saltmarsh-Co-1800000000.tcx")
        #expect(a != b) // each export in its own folder, so moving one can't take the other
    }
}

struct SoundtrackTests {
    /// A song that takes over mid-ride (a zone's mood) starts as the last one stood.
    @Test func aNewMoodTakesOverTheControls() {
        let old = SynthCore(sampleRate: 48000, seed: 3), new = SynthCore(sampleRate: 48000, seed: 3, mood: .dark)
        old.intensity.set(0.8); old.tempo.set(92); old.duck.set(0.3); old.crowd.set(0.6)
        new.follow(old)
        #expect(new.intensity.value == 0.8 && new.tempo.value == 92 && new.duck.value == 0.3 && new.crowd.value == 0.6)
    }

    /// With the music off the band isn't played, not even as the ride starts, and the crowd still cheers.
    @Test func withTheMusicOffThereIsOnlyTheCrowd() {
        let core = SynthCore(sampleRate: 48000, seed: 3)
        core.volume.set(0.7)
        core.music.set(0)
        core.intensity.set(1)
        let n = 4800
        let l = UnsafeMutablePointer<Float>.allocate(capacity: n), r = UnsafeMutablePointer<Float>.allocate(capacity: n)
        defer { l.deallocate(); r.deallocate() }
        func loudest(_ seconds: Int) -> Float {
            var peak: Float = 0
            for _ in 0..<(seconds * 10) {
                core.render(n, l, r)
                for k in 0..<n { peak = max(peak, abs(l[k]), abs(r[k])) }
            }
            return peak
        }
        #expect(loudest(2) == 0)
        #expect(core.songBar == -1, "the band isn't worked out")
        core.crowd.set(1)
        #expect(loudest(3) > 0.05)
        core.crowd.set(0)
        _ = loudest(8)
        #expect(loudest(1) == 0)
    }

    @Test func rendersCleanlyAtEveryIntensity() {
        let core = SynthCore(sampleRate: 48000, seed: 3)
        core.volume.set(0.7)
        let n = 4800
        let l = UnsafeMutablePointer<Float>.allocate(capacity: n), r = UnsafeMutablePointer<Float>.allocate(capacity: n)
        defer { l.deallocate(); r.deallocate() }
        var lastRMS = 0.0
        for level in [0.1, 0.4, 0.7, 1.0] {
            core.intensity.set(level)
            var sum = 0.0, peak: Float = 0
            for _ in 0..<40 {   // 4 s per level, enough for layers to change on the bar
                core.render(n, l, r)
                for k in 0..<n {
                    #expect(l[k].isFinite && r[k].isFinite)
                    peak = max(peak, abs(l[k]), abs(r[k]))
                    sum += Double(l[k] * l[k])
                }
            }
            let rms = (sum / Double(n * 40)).squareRoot()
            #expect(peak < 1.0, "clipping at intensity \(level)")
            #expect(rms > lastRMS * 0.9, "should get busier as intensity rises")
            lastRMS = rms
        }
        #expect(lastRMS > 0.05)
    }

    @Test func songsMoveThroughChordsAndBringTheHookBack() {
        var hooks = Set<[Int]>()
        for seed in UInt64(1)...12 {
            let plan = SongPlan(seed: seed)
            let chorus = SongPlan.Block.chorusA.rawValue
            let degrees = Set((0..<SongPlan.barsPerBlock).map { plan.chords[chorus * SongPlan.barsPerBlock + $0].degree })
            #expect(degrees.count >= 3, "the chorus should move through at least three chords")
            let tune = (0..<SongPlan.stepsPerBlock).map { plan.melody[chorus * SongPlan.stepsPerBlock + $0].midi }
            #expect(tune.filter { $0 > 0 }.count >= 16)
            #expect(Array(tune[0..<32]) == Array(tune[64..<96]), "the two-bar hook comes back within the chorus")
            #expect(tune.allSatisfy { $0 == 0 || (52...96).contains($0) }, "the tune stays in a lead's range")
            hooks.insert(Array(tune[0..<32]))
        }
        #expect(hooks.count == 12, "every seed should write its own hook")
    }
}

struct SpotifyTests {
    @Test func pkceChallengeMatchesRFC7636() {
        #expect(SpotifyService.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    /// A callback that doesn't bring back the sign-in's own `state` is refused, and its code is never sent.
    @MainActor @Test func aSpotifyCallbackNobodyAskedForIsRefused() async throws {
        let sent = LockedBox(0)
        let spotify = SpotifyService { _ in
            sent.withLock { $0 += 1 }
            return (Data(#"{"access_token":"a","refresh_token":"b","expires_in":3600}"#.utf8), 200)
        }
        let had = spotify.clientID
        spotify.clientID = "test-client"
        defer {
            spotify.disconnect()
            spotify.clientID = had
        }
        for reply in ["code=theirs", "code=theirs&state=wrong"] {
            _ = try #require(spotify.makeAuthorizeURL())
            let callback = try #require(URL(string: "\(SpotifyService.redirectURI)?\(reply)"))
            await #expect(throws: SpotifyService.Failure.self) { try await spotify.completeAuthorization(callback) }
        }
        #expect(sent.withLock { $0 } == 0)
        let page = try #require(spotify.makeAuthorizeURL())
        let state = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value)
        try await spotify.completeAuthorization(try #require(URL(string: "\(SpotifyService.redirectURI)?code=mine&state=\(state)")))
        #expect(sent.withLock { $0 } == 1)
    }

    /// The Spotify screen: it appears (one poller), you sign in (the poll starts, still one poller), it goes: nothing
    /// is left polling.
    @MainActor @Test func signingInDoesNotLeaveThePollRunning() {
        let spotify = SpotifyService()
        spotify.startPolling()
        spotify.resumePolling()
        spotify.stopPolling()
        #expect(spotify.pollerCount == 0)
        #expect(!spotify.isPolling)
    }

    /// Signed in to another account while the old one's refresh was on its way: whatever comes back is the old sign-in's.
    @MainActor @Test(arguments: [200, 400]) func aRefreshThatComesBackLateLeavesTheNewSignInAlone(status: Int) async throws {
        let sent = LockedBox(0)
        let spotify = SpotifyService { _ in
            sent.withLock { $0 += 1 }
            try await Task.sleep(for: .milliseconds(200))
            return (Data(#"{"access_token":"old-2","refresh_token":"old-refresh-2","expires_in":3600}"#.utf8), status)
        }
        let had = spotify.clientID
        spotify.clientID = "test-client"
        defer { spotify.clientID = had }
        spotify.tokens = .init(access: "old", refresh: "old-refresh", expiresAt: 0)
        let poll = Task { await spotify.refreshNowPlaying() }
        while sent.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        spotify.tokens = .init(access: "new", refresh: "new-refresh", expiresAt: Date().timeIntervalSince1970 + 3600)
        await poll.value
        #expect(spotify.tokens?.refresh == "new-refresh")
        #expect(sent.withLock { $0 } == 1, "only the refresh went out")
    }
}

/// The ERG's judgement: it backs off when the cadence collapses, holds while you recover, follows a surge in auto,
/// and never follows one in manual.
struct ErgSmartsTests {
    private func run(_ seconds: Double, from start: Double = 1, cadence: Double, power: Double, target: Double = 200,
                     manual: Bool = false, surgeHeld: Bool = false) -> Double {
        var f = start
        var t = 0.0
        while t < seconds {
            f = RideEngine.ergFactor(current: f, cadence: cadence, power: power, target: target, manual: manual, surgeHeld: surgeHeld, dt: 0.25)
            t += 0.25
        }
        return f
    }

    @Test func cadenceCollapseEasesTheTargetThenRecovers() {
        let eased = run(3, cadence: 52, power: 150)
        #expect(eased < 0.75 && eased >= 0.55, "a grind at 52 rpm under the target backs it off: \(eased)")
        let held = run(4, from: eased, cadence: 73, power: 150)
        #expect(abs(held - eased) < 0.02, "between 70 and 76 rpm it holds: \(held)")
        let back = run(12, from: eased, cadence: 90, power: 190)
        #expect(back > 0.97, "spinning again it comes back over several seconds: \(back)")
        let soon = run(1, from: eased, cadence: 90, power: 190)
        #expect(soon < 0.8, "but not all at once: \(soon)")
    }

    @Test func aHeldSurgeIsFollowedInAutoOnly() {
        let auto = run(4, cadence: 92, power: 280, surgeHeld: true)
        #expect(auto > 1.25 && auto <= 1.4, "the target comes up to meet a 40% surge: \(auto)")
        let eased = run(10, from: auto, cadence: 92, power: 215, surgeHeld: false)
        #expect(eased <= 1.001 && eased < auto - 0.2, "and slides all the way back once you stop pushing: \(eased)")
        let manual = run(4, cadence: 92, power: 280, manual: true, surgeHeld: true)
        #expect(manual == 1, "in manual the paddles are the only gear change")
        #expect(RideEngine.ergFactor(current: 1, cadence: 90, power: 200, target: 200, manual: false, surgeHeld: false, dt: 0.25) == 1)
    }
}
