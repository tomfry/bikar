#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import BikarCore

/// TrainingPeaks (Links/TrainingPeaks.swift): the sign-in, the requests, the replies and planned workouts' structures,
/// from the examples in TrainingPeaks' Partner API documentation (github.com/TrainingPeaks/PartnersAPI/wiki). No network,
/// no real account: the client runs on recorded replies.
final class TrainingPeaksTests: XCTestCase {
    /// A made-up partner app, belonging to nobody, as Bikar's sign-in helper would describe it.
    private let app = TrainingPeaks.App(clientID: "bikar-test", environment: "sandbox")!

    // MARK: The app, from the sign-in helper

    func testTheAppIsWhatTheHelperSaysAndNeverHasASecret() throws {
        XCTAssertEqual(app.environment, .sandbox)
        XCTAssertEqual(app.redirectURI, "bikar://trainingpeaks")
        // The helper's GET, as Bikar's sign-in helper on bikar.app answers it.
        let info = #"{"service":"trainingpeaks","client_id":"bikar-test","environment":"production","redirect_uri":"bikar://trainingpeaks","scopes":["athlete:profile","workouts:read","file:write"]}"#
        let fromHelper = try TrainingPeaks.App.fromHelper(Data(info.utf8))
        XCTAssertEqual(fromHelper, TrainingPeaks.App(clientID: "bikar-test", environment: "production"))
        XCTAssertEqual(fromHelper.environment, .production)
        // What the app keeps for refreshes: no secret anywhere in it.
        let kept = String(decoding: try JSONEncoder().encode(fromHelper), as: UTF8.self)
        XCTAssertFalse(kept.lowercased().contains("secret"))
        XCTAssertEqual(try JSONDecoder().decode(TrainingPeaks.App.self, from: Data(kept.utf8)), fromHelper)
        for bad in [#"{"service":"strava","client_id":"123"}"#, #"{"service":"trainingpeaks"}"#, #"{"service":"trainingpeaks","client_id":"a b"}"#,
                    #"{"service":"trainingpeaks","client_id":"x","environment":"staging"}"#, "<html>Not found</html>", ""] {
            XCTAssertThrowsError(try TrainingPeaks.App.fromHelper(Data(bad.utf8)), bad) {
                guard case .helper = $0 as? TrainingPeaks.Failure else { return XCTFail("\($0)") }
            }
        }
        XCTAssertNil(TrainingPeaks.App(clientID: "", environment: nil), "no ID")
        XCTAssertNil(TrainingPeaks.App(clientID: String(repeating: "x", count: 201), environment: nil))
        XCTAssertEqual(TrainingPeaks.App(clientID: " id\n", environment: "")?.environment, .sandbox, "sandbox unless it says")
        XCTAssertEqual(TrainingPeaks.App(clientID: "id", environment: nil, redirectURI: "https://www.bikar.app/tp")?.redirectURI, "https://www.bikar.app/tp")
        XCTAssertEqual(TrainingPeaks.App(clientID: "id", environment: nil, redirectURI: "nonsense")?.redirectURI, "bikar://trainingpeaks")
        XCTAssertEqual(TrainingPeaks.App(clientID: "id", environment: nil, redirectURI: "javascript:alert(1)")?.redirectURI, "bikar://trainingpeaks")
        XCTAssertEqual(TrainingPeaks.Environment.sandbox.api.absoluteString, "https://api.sandbox.trainingpeaks.com")
        XCTAssertEqual(TrainingPeaks.Environment.production.api.absoluteString, "https://api.trainingpeaks.com")
        XCTAssertEqual(TrainingPeaks.Environment.production.oauth.absoluteString, "https://oauth.trainingpeaks.com")
    }

    // MARK: Signing in

    func testTheAuthorizePageAsksForBikarsScopesOnly() {
        // As the OAuth page's example: response_type, client_id, a space-delimited scope, redirect_uri, all encoded.
        XCTAssertEqual(TrainingPeaks.authorizeURL(app).absoluteString,
                       "https://oauth.sandbox.trainingpeaks.com/OAuth/Authorize?response_type=code&client_id=bikar-test"
                       + "&scope=athlete%3Aprofile%20workouts%3Aread%20file%3Awrite&redirect_uri=bikar%3A%2F%2Ftrainingpeaks")
    }

    func testTheCallbackGivesTheCodeOrSaysWhy() throws {
        XCTAssertEqual(try TrainingPeaks.code(from: URL(string: "bikar://trainingpeaks?code=ABC123")!), "ABC123")
        // "The code passed to your application will be url encoded and typically must be url decoded."
        XCTAssertEqual(try TrainingPeaks.code(from: URL(string: "bikar://trainingpeaks?code=a%2Bb%21c")!), "a+b!c")
        XCTAssertThrowsError(try TrainingPeaks.code(from: URL(string: "bikar://trainingpeaks?error=access_denied")!)) {
            XCTAssertEqual($0 as? TrainingPeaks.Failure, .declined)
        }
        XCTAssertThrowsError(try TrainingPeaks.code(from: URL(string: "bikar://trainingpeaks")!)) {
            XCTAssertEqual($0 as? TrainingPeaks.Failure, .noCode)
        }
    }

    func testCodesAndRefreshesGoToTheHelperWithoutASecret() throws {
        let helper = URL(string: "https://www.bikar.app/hs/serverless/bikar-trainingpeaks")!
        let info = TrainingPeaks.helperRequest(helper, body: nil, userAgent: "Bikar/0.9.2")
        XCTAssertEqual(info.httpMethod, "GET")
        XCTAssertNil(info.httpBody)
        let code = TrainingPeaks.helperRequest(helper, body: TrainingPeaks.helperBody(.code("a+b!c")), userAgent: "Bikar/0.9.2")
        XCTAssertEqual(code.url, helper)
        XCTAssertEqual(code.httpMethod, "POST")
        XCTAssertEqual(code.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(code.value(forHTTPHeaderField: "User-Agent"), "Bikar/0.9.2")
        XCTAssertEqual(String(decoding: try XCTUnwrap(code.httpBody), as: UTF8.self), #"{"action":"code","code":"a+b!c"}"#)
        let refresh = TrainingPeaks.helperRequest(helper, body: TrainingPeaks.helperBody(.refresh("i7ne!IAAA")))
        XCTAssertEqual(String(decoding: try XCTUnwrap(refresh.httpBody), as: UTF8.self), #"{"action":"refresh","refresh_token":"i7ne!IAAA"}"#)
        let gone = TrainingPeaks.deauthorizeRequest(app: app, accessToken: "tok")
        XCTAssertEqual(gone.url?.absoluteString, "https://oauth.sandbox.trainingpeaks.com/oauth/deauthorize")
        XCTAssertEqual(gone.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    /// The helper's errors: TrainingPeaks refusing the rider's token signs the rider out; the helper's own trouble
    /// never does.
    func testOnlyTrainingPeaksRefusingTheRidersTokenSignsThemOut() {
        let theirs = Data(#"{"from":"trainingpeaks","message":"The refresh token is no longer valid"}"#.utf8)
        let ours = Data(#"{"from":"helper","message":"TrainingPeaks turned down Bikar's app. The helper's TrainingPeaks secret may need updating."}"#.utf8)
        XCTAssertTrue(TrainingPeaks.signInIsGone(status: 400, body: theirs))
        XCTAssertTrue(TrainingPeaks.signInIsGone(status: 401, body: theirs))
        XCTAssertFalse(TrainingPeaks.signInIsGone(status: 403, body: theirs))
        XCTAssertFalse(TrainingPeaks.signInIsGone(status: 502, body: ours), "a wrong secret mustn't sign every rider out")
        XCTAssertFalse(TrainingPeaks.signInIsGone(status: 400, body: Data(#"{"from":"helper","message":"No refresh token."}"#.utf8)))
        XCTAssertFalse(TrainingPeaks.signInIsGone(status: 400, body: Data("<html>Bad request</html>".utf8)), "a web host's error page")
        XCTAssertEqual(TrainingPeaks.helperFailure(status: 400, body: theirs), .http(400, "The refresh token is no longer valid"))
        XCTAssertEqual(TrainingPeaks.helperFailure(status: 502, body: ours),
                       .helper("TrainingPeaks turned down Bikar's app. The helper's TrainingPeaks secret may need updating."))
        XCTAssertEqual(TrainingPeaks.helperFailure(status: 503, body: Data("<html>down</html>".utf8)), .helperDown)
        XCTAssertEqual(TrainingPeaks.helperFailure(status: 500, body: Data(#"{"from":"helper"}"#.utf8)), .helperDown)
    }

    func testTheTokenReplyBecomesTokens() throws {
        // The OAuth page's example reply.
        let reply = #"{"access_token":"gAAAAMYien...","token_type":"bearer","expires_in":600,"refresh_token":"i7ne!IAAA...","scope":"scopes granted"}"#
        let now = Date(timeIntervalSince1970: 1_794_600_000)
        let t = try TrainingPeaks.tokens(from: Data(reply.utf8), app: app, now: now)
        XCTAssertEqual(t.access, "gAAAAMYien...")
        XCTAssertEqual(t.refresh, "i7ne!IAAA...")
        XCTAssertEqual(t.expiresAt, 1_794_600_600)
        XCTAssertEqual(t.environment, .sandbox)
        XCTAssertTrue(t.belong(to: app))
        XCTAssertFalse(t.belong(to: TrainingPeaks.App(clientID: "bikar-test", environment: "production")!),
                       "sandbox tokens don't work on production")
        XCTAssertFalse(t.expiresSoon(now: now))
        XCTAssertTrue(t.expiresSoon(now: now.addingTimeInterval(560)), "refreshed a minute early")
        XCTAssertFalse(String(describing: t).contains("gAAAA"), "tokens never print")

        // A refresh without a new refresh token keeps the old one, and who it's for.
        var named = t
        named.athleteID = 123456
        named.athleteName = "Test Rider"
        let fresh = try TrainingPeaks.tokens(from: Data(#"{"access_token":"new","expires_in":3600}"#.utf8), app: app, previous: named, now: now)
        XCTAssertEqual(fresh.access, "new")
        XCTAssertEqual(fresh.refresh, "i7ne!IAAA...")
        XCTAssertEqual(fresh.athleteName, "Test Rider")
        XCTAssertEqual(fresh.expiresAt, 1_794_603_600)
        XCTAssertThrowsError(try TrainingPeaks.tokens(from: Data(#"{"error":"invalid_grant"}"#.utf8), app: app))
        XCTAssertThrowsError(try TrainingPeaks.tokens(from: Data(#"{"access_token":"a"}"#.utf8), app: app), "no refresh token at all")
    }

    // MARK: Requests

    func testRequestsCarryTheTokenInTheHeaderOnly() {
        let p = TrainingPeaks.profileRequest(environment: .production, accessToken: "secret-token", userAgent: "Bikar/0.9.2")
        XCTAssertEqual(p.url?.absoluteString, "https://api.trainingpeaks.com/v1/athlete/profile")
        XCTAssertEqual(p.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
        XCTAssertEqual(p.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(p.value(forHTTPHeaderField: "User-Agent"), "Bikar/0.9.2")
        let w = TrainingPeaks.workoutsRequest(first: "2026-11-15", last: "2026-11-28", environment: .sandbox, accessToken: "secret-token")
        XCTAssertEqual(w.url?.absoluteString, "https://api.sandbox.trainingpeaks.com/v2/workouts/2026-11-15/2026-11-28?includeDescription=true")
        XCTAssertFalse(w.url!.absoluteString.contains("secret-token"))
    }

    func testAnUploadIsTheFITFileInBase64WithItsDay() throws {
        let fit = Data((0..<300).map { UInt8($0 % 251) })
        let start = Date(timeIntervalSince1970: 1_794_655_800)   // 14 Nov 2026, 11:30 UTC
        let r = TrainingPeaks.uploadRequest(fit: fit, fileName: "Bikar-Box Hill: Loop.v2-1794655800.fit", title: "Bikar - Box Hill",
                                            comment: "Solo ride on Bikar.\nNP 210 W", start: start, plannedWorkout: 3_000_000_001,
                                            environment: .sandbox, accessToken: "tok",
                                            timeZone: TimeZone(identifier: "America/Denver")!)
        XCTAssertEqual(r.url?.absoluteString, "https://api.sandbox.trainingpeaks.com/v3/file")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(body["UploadClient"] as? String, "Bikar")
        // No spaces, colons or dots before the extension.
        XCTAssertEqual(body["Filename"] as? String, "Bikar-Box-Hill-Loop-v2-1794655800.fit")
        XCTAssertEqual((body["Data"] as? String).flatMap { Data(base64Encoded: $0) }, fit, "the file, whole")
        XCTAssertEqual(body["Title"] as? String, "Bikar - Box Hill")
        XCTAssertEqual(body["Comment"] as? String, "Solo ride on Bikar.\nNP 210 W")
        XCTAssertEqual(body["Type"] as? String, "Bike")
        // Local to the rider, with the offset, as "WorkoutDay and StartTime overrides" asks.
        XCTAssertEqual(body["WorkoutDay"] as? String, "2026-11-14")
        XCTAssertEqual(body["StartTime"] as? String, "2026-11-14T04:30:00-07:00")
        XCTAssertEqual((body["WorkoutId"] as? NSNumber)?.int64Value, 3_000_000_001)
        let unplanned = try XCTUnwrap(JSONSerialization.jsonObject(with: TrainingPeaks.uploadBody(
            fit: fit, fileName: "ride.fit", title: "t", comment: "", start: nil, plannedWorkout: nil)) as? [String: Any])
        XCTAssertNil(unplanned["WorkoutId"])
        XCTAssertNil(unplanned["StartTime"])
        XCTAssertEqual(TrainingPeaks.safeFileName("..."), "bikar-ride.fit")
        XCTAssertEqual(TrainingPeaks.safeFileName("Bikar-Côte d'Azur-1.fit"), "Bikar-C-te-d-Azur-1.fit")
    }

    func testTheUploadStatusIsOnlyAskedOfTheAPI() {
        XCTAssertEqual(TrainingPeaks.statusURL("https://api.sandbox.trainingpeaks.com/v3/status/abc-123", environment: .sandbox)?.absoluteString,
                       "https://api.sandbox.trainingpeaks.com/v3/status/abc-123")
        XCTAssertEqual(TrainingPeaks.statusURL("/v3/status/abc-123", environment: .production)?.absoluteString,
                       "https://api.trainingpeaks.com/v3/status/abc-123")
        XCTAssertNil(TrainingPeaks.statusURL("https://evil.example/v3/status/abc", environment: .sandbox), "the token goes nowhere else")
        XCTAssertNil(TrainingPeaks.statusURL("https://api.trainingpeaks.com/v3/status/abc", environment: .sandbox), "the other system")
        XCTAssertNil(TrainingPeaks.statusURL("http://api.sandbox.trainingpeaks.com/v3/status/abc", environment: .sandbox))
        XCTAssertNil(TrainingPeaks.statusURL("/v1/athlete/profile", environment: .sandbox))
        XCTAssertNil(TrainingPeaks.statusURL(nil, environment: .sandbox))
    }

    // MARK: Replies

    func testFailuresSayWhatTrainingPeaksSaid() {
        XCTAssertEqual(TrainingPeaks.failure(status: 400, body: Data(#"{"error":"invalid_grant","error_description":"The code has expired"}"#.utf8)),
                       .http(400, "The code has expired"))
        XCTAssertEqual(TrainingPeaks.failure(status: 403, body: Data(#"{"Message":"Athlete is not premium"}"#.utf8)), .http(403, "Athlete is not premium"))
        XCTAssertEqual(TrainingPeaks.failure(status: 400, body: Data(#"["Date range cannot exceed 45 days"]"#.utf8)),
                       .http(400, "Date range cannot exceed 45 days"))
        XCTAssertEqual(TrainingPeaks.failure(status: 503, body: Data("<html>down</html>".utf8)), .http(503, ""))
        XCTAssertEqual(TrainingPeaks.failure(status: 500, body: Data("Server error".utf8)), .http(500, "Server error"))
        for f: TrainingPeaks.Failure in [.notAvailable, .notConnected, .declined, .noCode, .signedOut, .offline, .http(500, ""), .http(400, "x"),
                                         .unreadable, .upload("Bad file"), .helper("x"), .helperDown] {
            XCTAssertFalse((f.errorDescription ?? "").isEmpty, "\(f)")
        }
    }

    func testTheProfileGivesTheName() throws {
        // Athlete Get Profile's example.
        let json = try XCTUnwrap(TrainingPeaks.JSON.parse(Data("""
            {"Id": 123456, "FirstName": "John", "LastName": "Doe", "Email": "someone@example.com", "TimeZone": "America/Denver",
             "BirthMonth": "1980-10", "Sex": "m", "CoachedBy": 987654, "Weight": 87.5223617553711, "IsPremium": true, "PreferredUnits": "English"}
            """.utf8)))
        XCTAssertEqual(TrainingPeaks.Athlete(json), TrainingPeaks.Athlete(id: 123456, name: "John Doe"))
        XCTAssertEqual(TrainingPeaks.Athlete(.object([:])), TrainingPeaks.Athlete(id: nil, name: nil))
    }

    func testTheCalendarsWorkoutsAreReadAndOnlyBikeWorkoutsToRideCount() throws {
        let list = try XCTUnwrap(TrainingPeaks.JSON.parse(Data(Self.calendar.utf8))?.array).compactMap(TrainingPeaks.CalendarWorkout.init)
        XCTAssertEqual(list.map(\.id), [1234567890, 139283664, 3000000001, 3000000002, 3000000003, 3000000004])
        // The Workout Object page's example says Completed false with a ride's data in it: what was ridden counts as done.
        XCTAssertEqual(list.map(\.isPlannedRide), [false, false, true, true, false, true], "done, done, bike, bike, run, mtb")
        XCTAssertEqual(list[2].day, "2026-11-18")
        XCTAssertEqual(list[2].title, "Sweet spot 3x12")
        XCTAssertEqual(list[2].description, "Smooth and seated.")
        XCTAssertNotNil(list[2].structure, "a structure sent as a JSON string")
        XCTAssertNotNil(list[3].structure, "and one sent as an object")
        XCTAssertNil(list[5].structure)
    }

    // MARK: Structured workouts

    /// The structure on the "Workout Structure Object" page (and in "Planned Workouts Get"'s reply), targets as a share
    /// of threshold heart rate.
    private static let documentedStructure = """
    {"Structure": [
      {"IntensityClass": "WarmUp", "Name": "Warm up", "Length": {"Unit": "Second", "Value": 600}, "Type": "Step",
       "IntensityTarget": {"Unit": "PercentOfThresholdHr", "Value": 75, "MinValue": 70, "MaxValue": 80}},
      {"IntensityClass": "Active", "Name": "Active", "Length": {"Unit": "Second", "Value": 2095}, "Type": "Step",
       "IntensityTarget": {"Unit": "PercentOfThresholdHr", "Value": 90, "MinValue": 80, "MaxValue": 100}},
      {"Type": "Repetition", "Length": {"Unit": "Repetition", "Value": 3}, "Steps": [
        {"IntensityClass": "Active", "Name": "Hard", "Length": {"Unit": "Second", "Value": 60}, "Type": "Step",
         "IntensityTarget": {"Unit": "PercentOfThresholdHr", "Value": 115}, "CadenceTarget": {"Unit": "rpm", "MinValue": 70, "MaxValue": 80}},
        {"IntensityClass": "Rest", "Name": "Easy", "Length": {"Unit": "Second", "Value": 60}, "Type": "Step",
         "IntensityTarget": {"Unit": "PercentOfThresholdHr", "Value": 70}}]},
      {"IntensityClass": "CoolDown", "Name": "Cool Down", "Length": {"Unit": "Second", "Value": 600}, "Type": "Step",
       "IntensityTarget": {"Unit": "PercentOfThresholdHr", "Value": 75}, "OpenDuration": true}
    ]}
    """

    private func structure(_ s: String) throws -> TrainingPeaks.JSON { try XCTUnwrap(TrainingPeaks.JSON.parse(Data(s.utf8))) }

    func testHeartRateStepsCantBeRiddenInERG() throws {
        let c = TrainingPeaks.convert(structure: try structure(Self.documentedStructure), ftp: 250)
        XCTAssertTrue(c.steps.isEmpty)
        XCTAssertEqual(c.unread, 5, "five steps as written: the repeat's two count once")
        let w = TrainingPeaks.CalendarWorkout(id: 7, day: "2026-11-18", title: "HR only", structure: try structure(Self.documentedStructure))
        XCTAssertThrowsError(try TrainingPeaks.planned(w, ftp: 250)) { XCTAssertEqual($0 as? WorkoutImport.Failure, .empty) }
        XCTAssertThrowsError(try TrainingPeaks.planned(TrainingPeaks.CalendarWorkout(id: 8, day: "2026-11-18", title: "No steps"), ftp: 250))
    }

    func testAPowerStructureBecomesBikarsSteps() throws {
        // The same structure with its targets a share of FTP.
        let ftp = Self.documentedStructure.replacingOccurrences(of: "PercentOfThresholdHr", with: "PercentOfFtp")
        let c = TrainingPeaks.convert(structure: try structure(ftp), ftp: 250)
        XCTAssertEqual(c.unread, 0)
        XCTAssertEqual(c.steps.map(\.role), [.warmup, .work, .work, .rest, .work, .rest, .work, .rest, .cooldown])
        XCTAssertEqual(c.steps.map(\.seconds), [600, 2095, 60, 60, 60, 60, 60, 60, 600])
        // A range is ridden at its middle (TrainingPeaks' Value), not as a ramp.
        XCTAssertEqual(c.steps[0].from, 0.75, accuracy: 1e-9)
        XCTAssertEqual(c.steps[0].to, 0.75, accuracy: 1e-9)
        XCTAssertEqual(c.steps[1].from, 0.90, accuracy: 1e-9)
        XCTAssertEqual(c.steps[2].from, 1.15, accuracy: 1e-9)
        XCTAssertEqual(c.steps[2].cadence, 75, "the middle of 70 to 80 rpm")
        XCTAssertEqual(c.steps[3].from, 0.70, accuracy: 1e-9)
        XCTAssertNil(c.steps[1].set, "a lone effort is a set of its own")
        XCTAssertEqual(Set([c.steps[2].set, c.steps[4].set, c.steps[6].set]).count, 1, "the repeats are one set")

        let w = TrainingPeaks.CalendarWorkout(id: 3_000_000_001, day: "2026-11-18", title: "  Threshold + openers ",
                                              description: "Seated for the long one.", structure: try structure(ftp))
        let p = try TrainingPeaks.planned(w, ftp: 250)
        XCTAssertEqual(p.workout.id, "tp-3000000001")
        XCTAssertEqual(p.workout.name, "Threshold + openers")
        XCTAssertEqual(p.workout.note, "Seated for the long one.")
        XCTAssertEqual(p.workout.origin, .imported)
        XCTAssertEqual(p.day, "2026-11-18")
        XCTAssertEqual(p.unreadSteps, 0)
        XCTAssertEqual(p.workout.duration, 600 + 2095 + 3 * 120 + 600, accuracy: 0.5)
        XCTAssertEqual(p.workout.workCount, 4)
        XCTAssertEqual(p.workout.steps.filter { $0.role == .work }.map(\.repCount), [1, 3, 3, 3])
        XCTAssertFalse(p.workout.summary.isEmpty, "described, as an imported workout is")
        XCTAssertTrue(p.workout.id.hasPrefix(TrainingPeaks.workoutPrefix))
        XCTAssertEqual(TrainingPeaks.calendarID(of: p.workout.id), 3_000_000_001)
        XCTAssertNil(TrainingPeaks.calendarID(of: "icu-9001"))
        // The same workout again is the same Bikar workout, so fetching twice replaces rather than adds.
        XCTAssertEqual(try TrainingPeaks.planned(w, ftp: 300).workout.id, p.workout.id)
        // Untitled: named for its day.
        let untitled = TrainingPeaks.CalendarWorkout(id: 9, day: "2026-11-19", title: nil, structure: try structure(ftp))
        XCTAssertEqual(try TrainingPeaks.planned(untitled, ftp: 250).workout.name, "TrainingPeaks 2026-11-19")
    }

    func testStepsThatCantBeReadAreCountedAndLeftOut() throws {
        let mixed = """
        [ {"Type": "Step", "IntensityClass": "WarmUp", "Length": {"Unit": "Second", "Value": 600},
           "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 55}},
          {"Type": "Step", "IntensityClass": "Active", "Length": {"Unit": "Meter", "Value": 5000},
           "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 95}},
          {"Type": "Step", "IntensityClass": "Active", "Length": {"Unit": "Second", "Value": 1200},
           "IntensityTarget": {"Unit": "PercentOfMaxHr", "Value": 80}},
          {"Type": "Step", "IntensityClass": "Active", "Length": {"Unit": "Second", "Value": 300},
           "IntensityTarget": {"Unit": "Rpe", "Value": 7}},
          {"Type": "Step", "IntensityClass": "Active", "Length": {"Unit": "Second", "Value": 300}},
          {"Type": "Step", "IntensityClass": "Active", "Length": {"Unit": "Second", "Value": 600},
           "IntensityTarget": {"Unit": "Watt", "Value": 250}},
          {"Type": "Step", "IntensityClass": "CoolDown", "Length": {"Unit": "Second", "Value": 300},
           "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 50}} ]
        """
        let c = TrainingPeaks.convert(structure: try structure(mixed), ftp: 250)
        XCTAssertEqual(c.unread, 4, "a distance, a heart rate, an RPE and no target at all")
        XCTAssertEqual(c.steps.map(\.seconds), [600, 600, 300])
        XCTAssertEqual(c.steps[1].from, 1.0, accuracy: 1e-9, "250 W at an FTP of 250")
        XCTAssertEqual(c.steps[1].role, .work)
        let p = try TrainingPeaks.planned(TrainingPeaks.CalendarWorkout(id: 5, day: "2026-11-20", title: "Mixed",
                                                                        structure: .string(mixed)), ftp: 250)
        XCTAssertEqual(p.unreadSteps, 4)
        XCTAssertEqual(p.workout.steps.count, 3)
    }

    /// TrainingPeaks' own workout builder writes lower-case keys, wraps each step in a block of one repetition, puts the
    /// unit once at the top, and has ramp blocks.
    func testTheBuildersFormWithRampsIsReadToo() throws {
        let builder = """
        {"structure": [
          {"type": "rampUp", "length": {"value": 1, "unit": "repetition"}, "steps": [
            {"name": "Warm up", "length": {"value": 300, "unit": "second"}, "targets": [{"minValue": 40, "maxValue": 55}], "intensityClass": "warmUp"},
            {"name": "Warm up", "length": {"value": 300, "unit": "second"}, "targets": [{"minValue": 55, "maxValue": 70}], "intensityClass": "warmUp"}]},
          {"type": "repetition", "length": {"value": 4, "unit": "repetition"}, "steps": [
            {"name": "On", "length": {"value": 240, "unit": "second"},
             "targets": [{"minValue": 105, "maxValue": 110}, {"minValue": 95, "maxValue": 105, "unit": "roundOrStridePerMinute"}],
             "intensityClass": "active"},
            {"name": "Off", "length": {"value": 2, "unit": "minute"}, "targets": [{"minValue": 50, "maxValue": 50}], "intensityClass": "rest"}]},
          {"type": "step", "length": {"value": 1, "unit": "repetition"}, "steps": [
            {"name": "Tempo", "length": {"value": 600, "unit": "second"}, "targets": [{"minValue": 76, "maxValue": 80}], "intensityClass": "active"}]},
          {"type": "rampDown", "length": {"value": 1, "unit": "repetition"}, "steps": [
            {"name": "Cool down", "length": {"value": 300, "unit": "second"}, "targets": [{"minValue": 40, "maxValue": 60}], "intensityClass": "coolDown"}]}
        ],
        "polyline": [[0, 0], [0, 0.4]], "primaryLengthMetric": "duration", "primaryIntensityMetric": "percentOfFtp",
        "primaryIntensityTargetOrRange": "range"}
        """
        let c = TrainingPeaks.convert(structure: try structure(builder), ftp: 250)
        XCTAssertEqual(c.unread, 0)
        let roles: [WorkoutStep.Role] = [.warmup, .warmup, .work, .rest, .work, .rest, .work, .rest, .work, .rest, .steady, .cooldown]
        XCTAssertEqual(c.steps.map(\.role), roles)
        // A ramp up runs low to high in each of its steps; a ramp down high to low.
        XCTAssertEqual(c.steps[0].from, 0.40, accuracy: 1e-9)
        XCTAssertEqual(c.steps[0].to, 0.55, accuracy: 1e-9)
        XCTAssertEqual(c.steps[1].from, 0.55, accuracy: 1e-9)
        XCTAssertEqual(c.steps[1].to, 0.70, accuracy: 1e-9)
        XCTAssertEqual(c.steps.last?.from ?? 0, 0.60, accuracy: 1e-9)
        XCTAssertEqual(c.steps.last?.to ?? 0, 0.40, accuracy: 1e-9)
        // Outside a ramp, a range is ridden at its middle.
        XCTAssertEqual(c.steps[2].from, 1.075, accuracy: 1e-9)
        XCTAssertEqual(c.steps[2].to, 1.075, accuracy: 1e-9)
        XCTAssertEqual(c.steps[2].cadence, 100, "the cadence target isn't the power target")
        XCTAssertEqual(c.steps[3].seconds, 120, "minutes are read too")
        XCTAssertEqual(c.steps[10].from, 0.78, accuracy: 1e-9)
        XCTAssertEqual(c.steps.reduce(0) { $0 + $1.seconds }, 600 + 4 * 360 + 600 + 300)
        XCTAssertEqual(Set(c.steps.filter { $0.role == .work }.map(\.set)).count, 1, "the four efforts are one set")

        // Without the metric at the top, the builder's targets have no unit: not guessed.
        let unitless = builder.replacingOccurrences(of: #""primaryIntensityMetric": "percentOfFtp","#, with: "")
        XCTAssertEqual(TrainingPeaks.convert(structure: try structure(unitless), ftp: 250).steps.count, 0)
        // Nor are heart-rate ones.
        let heart = builder.replacingOccurrences(of: "percentOfFtp", with: "percentOfThresholdHr")
        XCTAssertEqual(TrainingPeaks.convert(structure: try structure(heart), ftp: 250).unread, 6)
    }

    func testNonsenseIsNeverAStep() throws {
        let bad = """
        [ {"Type": "Step", "Length": {"Unit": "Second", "Value": -60}, "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 90}},
          {"Type": "Step", "Length": {"Unit": "Second", "Value": 99999}, "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 90}},
          {"Type": "Step", "Length": {"Unit": "Second", "Value": 60}, "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 0}},
          {"Type": "Step", "Length": {"Unit": "Second", "Value": 60}, "IntensityTarget": {"Unit": "PercentOfFtp", "Value": "1e400"}},
          {"Type": "Repetition", "Length": {"Unit": "Repetition", "Value": 1000000}, "Steps": [
            {"Type": "Step", "Length": {"Unit": "Second", "Value": 1}, "IntensityTarget": {"Unit": "PercentOfFtp", "Value": 120}}]},
          "nonsense", 42, null ]
        """
        let c = TrainingPeaks.convert(structure: try structure(bad), ftp: 250)
        XCTAssertEqual(c.steps.count, 100, "a repeat is capped at 100")
        XCTAssertEqual(c.unread, 7)
        XCTAssertEqual(TrainingPeaks.convert(structure: .string("not json"), ftp: 250), TrainingPeaks.Conversion(steps: [], unread: 0))
        XCTAssertEqual(TrainingPeaks.convert(structure: .null, ftp: 250).steps.count, 0)
    }

    // MARK: The client, on recorded replies

    /// The calendar for two weeks, as `GET /v2/workouts/{start}/{end}?includeDescription=true` lists it: the Workout Object
    /// page's example (done), Workouts Get's (done), two bike workouts to ride, a run, and a mountain-bike ride with no
    /// structure.
    private static var calendar: String {
        let sweetSpot = """
        [{"Type":"Step","IntensityClass":"WarmUp","Length":{"Unit":"Second","Value":600},"IntensityTarget":{"Unit":"PercentOfFtp","Value":60,"MinValue":45,"MaxValue":75}},
         {"Type":"Repetition","Length":{"Unit":"Repetition","Value":3},"Steps":[
           {"Type":"Step","IntensityClass":"Active","Length":{"Unit":"Second","Value":720},"IntensityTarget":{"Unit":"PercentOfFtp","Value":90}},
           {"Type":"Step","IntensityClass":"Rest","Length":{"Unit":"Second","Value":240},"IntensityTarget":{"Unit":"PercentOfFtp","Value":50}}]},
         {"Type":"Step","IntensityClass":"CoolDown","Length":{"Unit":"Second","Value":420},"IntensityTarget":{"Unit":"PercentOfThresholdHr","Value":60}}]
        """
        let escaped = String(data: try! JSONSerialization.data(withJSONObject: sweetSpot, options: .fragmentsAllowed), encoding: .utf8)!
        return """
        [ {"AthleteId": 1234567, "CadenceAverage": 81, "Completed": false, "Distance": 39647.4609375, "Id": 1234567890,
           "NormalizedPower": 187.0, "StartTime": "2014-04-15T12:57:59", "TotalTime": 1.2443747520446777, "TssActual": 108.16,
           "WorkoutDay": "2014-04-15T00:00:00", "WorkoutType": "Bike"},
          {"Distance": 100000, "Id": 139283664, "StartTime": "2014-04-15T12:57:59", "TotalTime": 1.25, "WorkoutType": "Bike"},
          {"AthleteId": 1234567, "Id": 3000000001, "Title": "Sweet spot 3x12", "Description": "Smooth and seated.",
           "WorkoutDay": "2026-11-18T00:00:00", "WorkoutType": "Bike", "Completed": false, "TotalTimePlanned": 1.25,
           "Structure": \(escaped)},
          {"AthleteId": 1234567, "Id": 3000000002, "Title": "Openers", "WorkoutDay": "2026-11-16T00:00:00", "WorkoutType": "bike",
           "Completed": false, "Structure": {"Structure": [
             {"Type":"Step","IntensityClass":"WarmUp","Length":{"Unit":"Second","Value":900},"IntensityTarget":{"Unit":"PercentOfFtp","Value":60}},
             {"Type":"Repetition","Length":{"Unit":"Repetition","Value":3},"Steps":[
               {"Type":"Step","IntensityClass":"Active","Length":{"Unit":"Second","Value":60},"IntensityTarget":{"Unit":"PercentOfFtp","Value":120}},
               {"Type":"Step","IntensityClass":"Rest","Length":{"Unit":"Second","Value":120},"IntensityTarget":{"Unit":"PercentOfFtp","Value":50}}]}]}},
          {"Id": 3000000003, "Title": "Easy run", "WorkoutDay": "2026-11-17T00:00:00", "WorkoutType": "Run", "Completed": false},
          {"Id": 3000000004, "Title": "Gravel spin", "WorkoutDay": "2026-11-19T00:00:00", "WorkoutType": "MTB", "Completed": false,
           "TotalTimePlanned": 2, "Structure": null} ]
        """
    }

    /// A transport that answers from a table by method and path, and remembers what it was asked.
    private func stub(_ table: [String: (Int, String, [String: String])]) -> (TrainingPeaks.Transport, LockedBox<[URLRequest]>) {
        let seen = LockedBox<[URLRequest]>([])
        let transport: TrainingPeaks.Transport = { r in
            seen.withLock { $0.append(r) }
            guard let (status, body, headers) = table["\(r.httpMethod ?? "GET") \(r.url!.path)"] else { return (Data("not found".utf8), 404, [:]) }
            return (Data(body.utf8), status, headers)
        }
        return (transport, seen)
    }

    private func client(_ t: @escaping TrainingPeaks.Transport, tokens: LockedBox<[Bool]> = LockedBox([])) -> TrainingPeaks.Client {
        TrainingPeaks.Client(environment: .sandbox, userAgent: "Bikar/test", transport: t, token: { fresh in
            tokens.withLock { $0.append(fresh) }
            return fresh ? "fresh-token" : "old-token"
        }, pause: { _ in })
    }

    func testConnectingReadsTheProfile() async throws {
        let (t, seen) = stub(["GET /v1/athlete/profile": (200, #"{"Id":123456,"FirstName":"Test","LastName":"Rider","IsPremium":false}"#, [:])])
        let a = try await client(t).athlete()
        XCTAssertEqual(a, TrainingPeaks.Athlete(id: 123456, name: "Test Rider"))
        XCTAssertEqual(seen.withLock { $0.first?.value(forHTTPHeaderField: "Authorization") }, "Bearer old-token")
        XCTAssertEqual(seen.withLock { $0.first?.value(forHTTPHeaderField: "User-Agent") }, "Bikar/test")
    }

    func testAnExpiredTokenIsRefreshedOnceAndThenItsASignOut() async throws {
        // Refused with the old token, fine with the fresh one.
        let seen = LockedBox<[URLRequest]>([])
        let t: TrainingPeaks.Transport = { r in
            seen.withLock { $0.append(r) }
            return r.value(forHTTPHeaderField: "Authorization") == "Bearer fresh-token"
                ? (Data(#"{"Id":1,"FirstName":"A"}"#.utf8), 200, [:]) : (Data(), 401, [:])
        }
        let asked = LockedBox<[Bool]>([])
        let a = try await client(t, tokens: asked).athlete()
        XCTAssertEqual(a.name, "A")
        XCTAssertEqual(asked.withLock { $0 }, [false, true])
        XCTAssertEqual(seen.withLock { $0.count }, 2)

        let (refused, _) = stub(["GET /v1/athlete/profile": (401, "", [:])])
        await XCTAssertTPThrows(.signedOut) { _ = try await self.client(refused).athlete() }
        let offline: TrainingPeaks.Transport = { _ in throw URLError(.notConnectedToInternet) }
        await XCTAssertTPThrows(.offline) { _ = try await self.client(offline).athlete() }
        let (forbidden, _) = stub(["GET /v1/athlete/profile": (403, #"{"Message":"No access"}"#, [:])])
        await XCTAssertTPThrows(.http(403, "No access")) { _ = try await self.client(forbidden).athlete() }
        let noToken = TrainingPeaks.Client(environment: .sandbox, transport: t, token: { _ in throw TrainingPeaks.Failure.notConnected })
        await XCTAssertTPThrows(.notConnected) { _ = try await noToken.athlete() }
    }

    func testPlannedWorkoutsComeInDateOrderAndWhatCantBeReadIsCounted() async throws {
        let (t, seen) = stub(["GET /v2/workouts/2026-11-15/2026-11-28": (200, Self.calendar, [:])])
        let got = try await client(t).planned(first: "2026-11-15", last: "2026-11-28", ftp: 250)
        XCTAssertEqual(got.workouts.map(\.workout.id), ["tp-3000000002", "tp-3000000001"], "the 16th, then the 18th")
        XCTAssertEqual(got.workouts.map(\.workout.name), ["Openers", "Sweet spot 3x12"])
        XCTAssertEqual(got.workouts.map(\.day), ["2026-11-16", "2026-11-18"])
        XCTAssertEqual(got.skipped, 1, "the mountain-bike ride with no structure can't be ridden in ERG")
        XCTAssertEqual(got.unreadSteps, 1, "the sweet spot's heart-rate cool-down")
        XCTAssertEqual(got.workouts[1].workout.steps.filter { $0.role == .work }.count, 3)
        XCTAssertEqual(seen.withLock { $0.first?.url?.query }, "includeDescription=true")

        let (broken, _) = stub(["GET /v2/workouts/2026-11-15/2026-11-28": (200, #"{"not":"a list"}"#, [:])])
        await XCTAssertTPThrows(.unreadable) { _ = try await self.client(broken).planned(first: "2026-11-15", last: "2026-11-28", ftp: 250) }
    }

    func testAnUploadIsFollowedUntilTrainingPeaksHasReadIt() async throws {
        let status = "https://api.sandbox.trainingpeaks.com/v3/status/f-42"
        let (t, seen) = stub([
            "POST /v3/file": (202, "", ["location": status]),
            // File Upload V4's FileStatus example, with the workout this upload made.
            "GET /v3/status/f-42": (200, #"{"Completed": true, "Status": "Success", "WorkoutIds": [3000000009], "StrengthWorkoutIds": []}"#, [:]),
        ])
        let up = try await client(t).upload(fit: Data([1, 2, 3]), fileName: "ride.fit", title: "Bikar - Loop", comment: "",
                                             start: nil, plannedWorkout: nil)
        XCTAssertEqual(up, TrainingPeaks.Uploaded(workoutID: 3_000_000_009))
        XCTAssertEqual(seen.withLock { $0.map { "\($0.httpMethod ?? "GET") \($0.url!.path)" } }, ["POST /v3/file", "GET /v3/status/f-42"])
        XCTAssertTrue(seen.withLock { $0.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer old-token" } })
    }

    func testAnUploadThatsThereAlreadyOrRefusedSaysSo() async throws {
        let (dup, _) = stub(["POST /v3/file": (422, #"{"Message":"Duplicate file"}"#, [:])])
        let d = try await client(dup).upload(fit: Data([1]), fileName: "r.fit", title: "t", comment: "", start: nil, plannedWorkout: nil)
        XCTAssertEqual(d, TrainingPeaks.Uploaded(workoutID: nil, duplicate: true))

        let (bad, _) = stub([
            "POST /v3/file": (202, "", ["Location": "/v3/status/f-1"]),
            "GET /v3/status/f-1": (200, #"{"Completed": true, "Status": "Could not read file", "WorkoutIds": []}"#, [:]),
        ])
        await XCTAssertTPThrows(.upload("Could not read file")) {
            _ = try await self.client(bad).upload(fit: Data([1]), fileName: "r.fit", title: "t", comment: "", start: nil, plannedWorkout: nil)
        }
        let (unsupported, _) = stub(["POST /v3/file": (415, "Unsupported file", [:])])
        await XCTAssertTPThrows(.http(415, "Unsupported file")) {
            _ = try await self.client(unsupported).upload(fit: Data([1]), fileName: "r.fit", title: "t", comment: "", start: nil, plannedWorkout: nil)
        }
    }

    func testAnUploadStillBeingReadIsOnItsWayAndAStrangeLocationIsntFollowed() async throws {
        let (slow, seen) = stub([
            "POST /v3/file": (202, "", ["Location": "/v3/status/f-9"]),
            "GET /v3/status/f-9": (200, #"{"Completed": false, "Status": "Processing", "WorkoutIds": []}"#, [:]),
        ])
        let up = try await client(slow).upload(fit: Data([1]), fileName: "r.fit", title: "t", comment: "", start: nil, plannedWorkout: nil)
        XCTAssertEqual(up, TrainingPeaks.Uploaded(workoutID: nil))
        XCTAssertEqual(seen.withLock { $0.count }, 11, "the upload, then ten asks")

        let (elsewhere, asked) = stub(["POST /v3/file": (202, "", ["Location": "https://evil.example/v3/status/f-9"])])
        _ = try await client(elsewhere).upload(fit: Data([1]), fileName: "r.fit", title: "t", comment: "", start: nil, plannedWorkout: nil)
        XCTAssertEqual(asked.withLock { $0.count }, 1, "the token isn't sent to another host")
    }
}

/// Awaits `body` and checks it throws exactly `expected`.
private func XCTAssertTPThrows(_ expected: TrainingPeaks.Failure, file: StaticString = #filePath, line: UInt = #line,
                               _ body: () async throws -> Void) async {
    do {
        try await body()
        XCTFail("didn't throw \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? TrainingPeaks.Failure, expected, file: file, line: line)
    }
}
