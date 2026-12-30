#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import BikarCore

/// intervals.icu (Links/IntervalsICU.swift) against recorded replies, never a real account, and what a ride puts in
/// Apple Health (Links/HealthRide.swift).
final class LinksTests: XCTestCase {
    /// A made-up key: the shape of a real one, belonging to nobody.
    private let key = "3k9xq2m7v8p1zt5w6r4y0n"
    private var credentials: IntervalsICU.Credentials { IntervalsICU.Credentials(apiKey: key, athleteID: "i123456")! }

    // MARK: Credentials

    func testAthleteIDsAreReadAsTheSiteShowsThem() {
        XCTAssertEqual(IntervalsICU.athleteID("i123456"), "i123456")
        XCTAssertEqual(IntervalsICU.athleteID("  I123456 \n"), "i123456")
        XCTAssertEqual(IntervalsICU.athleteID("123456"), "i123456")
        for bad in ["", "i", "abc", "i12 34", "i-5", "i1234567890123", "١٢٣"] {
            XCTAssertNil(IntervalsICU.athleteID(bad), bad)
        }
    }

    func testAPIKeysAreTrimmedAndCheckedForShape() {
        XCTAssertEqual(IntervalsICU.apiKey("  \(key)\n"), key)
        XCTAssertNil(IntervalsICU.apiKey("short"))
        XCTAssertNil(IntervalsICU.apiKey("has a space in it"))
        XCTAssertNil(IntervalsICU.apiKey("ключключключключ"))
        XCTAssertNil(IntervalsICU.Credentials(apiKey: key, athleteID: "nobody"))
        XCTAssertNil(IntervalsICU.Credentials(apiKey: "", athleteID: "i1"))
    }

    func testTheKeyGoesInBasicAuthAsTheAPIDocumentationSays() {
        let header = credentials.authorization
        XCTAssertTrue(header.hasPrefix("Basic "))
        let decoded = String(data: Data(base64Encoded: String(header.dropFirst(6)))!, encoding: .utf8)
        XCTAssertEqual(decoded, "API_KEY:\(key)")
    }

    // MARK: Requests

    func testRequestsGoToTheRidersAthleteWithTheKeyInTheHeaderOnly() {
        let r = IntervalsICU.eventsRequest(first: "2026-11-14", last: "2026-11-27", credentials: credentials)
        XCTAssertEqual(r.url?.absoluteString,
                       "https://intervals.icu/api/v1/athlete/i123456/events?oldest=2026-11-14&newest=2026-11-27&category=WORKOUT&ext=zwo")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), credentials.authorization)
        XCTAssertFalse(r.url!.absoluteString.contains(key), "the key never goes in an address")
        XCTAssertEqual(IntervalsICU.athleteRequest(credentials).url?.absoluteString, "https://intervals.icu/api/v1/athlete/i123456")
        XCTAssertEqual(IntervalsICU.downloadRequest(eventID: 77, credentials: credentials).url?.absoluteString,
                       "https://intervals.icu/api/v1/athlete/i123456/events/77/download.zwo")
        // A stub server's address, with or without its slash.
        let local = IntervalsICU.athleteRequest(credentials, base: URL(string: "http://127.0.0.1:8123/")!)
        XCTAssertEqual(local.url?.absoluteString, "http://127.0.0.1:8123/api/v1/athlete/i123456")
    }

    func testAnUploadIsTheFITFileAsMultipartWithTheRideNamedInTheQuery() throws {
        let fit = Data([14, 0x10, 0x84, 0x08, 0, 0, 0, 0] + Array(".FIT".utf8))
        let r = IntervalsICU.uploadRequest(fit: fit, fileName: "Bikar-London Loop-1.fit", name: "Bikar - Race: A + B & C",
                                           description: "Line one\nNP 250 W", externalID: "bikar-ABC",
                                           credentials: credentials, boundary: "XYZ")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Content-Type"), "multipart/form-data; boundary=XYZ")
        let comps = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(comps.path, "/api/v1/athlete/i123456/activities")
        let q = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(q["name"], "Bikar - Race: A + B & C", "a + or & in a name stays itself")
        XCTAssertEqual(q["description"], "Line one\nNP 250 W")
        XCTAssertEqual(q["external_id"], "bikar-ABC")
        XCTAssertEqual(q["device_name"], "Bikar")
        XCTAssertFalse(comps.percentEncodedQuery!.contains("+"), "a + would read as a space")
        let body = try XCTUnwrap(r.httpBody)
        let head = String(decoding: body.prefix(160), as: UTF8.self)
        XCTAssertTrue(head.hasPrefix("--XYZ\r\nContent-Disposition: form-data; name=\"file\"; filename=\"Bikar-London-Loop-1.fit\""), head)
        XCTAssertNotNil(body.range(of: fit))
        XCTAssertTrue(body.suffix(10) == Data("\r\n--XYZ--\r\n".utf8).suffix(10))
    }

    // MARK: Replies

    func testUploadRepliesGiveTheNewActivity() throws {
        let reply = #"{"icu_athlete_id":"i123456","id":"i98765","activities":[{"icu_athlete_id":"i123456","id":"i98765"}]}"#
        XCTAssertEqual(try JSONDecoder().decode(IntervalsICU.Upload.self, from: Data(reply.utf8)).activityID, "i98765")
        XCTAssertEqual(try JSONDecoder().decode(IntervalsICU.Upload.self, from: Data(#"{"id":555}"#.utf8)).activityID, "555")
        XCTAssertNil(try JSONDecoder().decode(IntervalsICU.Upload.self, from: Data("{}".utf8)).activityID)
        XCTAssertEqual(IntervalsICU.activityPage("i98765")?.absoluteString, "https://intervals.icu/activities/i98765")
        XCTAssertNil(IntervalsICU.activityPage("../evil"))
    }

    func testFailuresSayWhatToDo() {
        XCTAssertEqual(IntervalsICU.failure(status: 401, body: Data()), .refusedKey)
        XCTAssertEqual(IntervalsICU.failure(status: 403, body: Data()), .refusedKey)
        XCTAssertEqual(IntervalsICU.failure(status: 404, body: Data()), .noSuchAthlete)
        XCTAssertEqual(IntervalsICU.failure(status: 422, body: Data(#"{"error":"File is empty"}"#.utf8)), .http(422, "File is empty"))
        XCTAssertEqual(IntervalsICU.failure(status: 502, body: Data("<html>Bad gateway</html>".utf8)), .http(502, ""))
        for f: IntervalsICU.Failure in [.notSetUp, .refusedKey, .noSuchAthlete, .offline, .http(500, "x"), .unreadable] {
            XCTAssertFalse((f.errorDescription ?? "").isEmpty)
        }
    }

    /// A week of the calendar as intervals.icu lists it with `ext=zwo` (trimmed to the fields Bikar reads, plus a few it
    /// ignores).
    private static func events(zwo: String) -> String {
        let b64 = Data(zwo.utf8).base64EncodedString()
        return """
        [ { "id": 101, "start_date_local": "2026-11-18T00:00:00", "category": "WORKOUT", "type": "Ride",
            "name": "Sweet spot 3x12", "description": "Keep it smooth.", "moving_time": 3600, "icu_training_load": 70,
            "workout_filename": "Sweet_spot_3x12.zwo", "workout_file_base64": "\(b64)" },
          { "id": 102, "start_date_local": "2026-11-16T00:00:00", "category": "WORKOUT", "type": "VirtualRide",
            "name": "Openers", "moving_time": 2700 },
          { "id": 103, "start_date_local": "2026-11-17T00:00:00", "category": "WORKOUT", "type": "Run", "name": "Easy run" },
          { "id": 104, "start_date_local": "2026-11-19T00:00:00", "category": "NOTE", "name": "Rest day" },
          { "id": 105, "start_date_local": "2026-11-20T00:00:00", "category": "WORKOUT", "type": "Ride", "name": "HR only",
            "workout_file_base64": "\(Data("<workout_file><workout></workout></workout_file>".utf8).base64EncodedString())" } ]
        """
    }

    private static let sweetSpot = """
    <workout_file><name>Sweet spot</name><sportType>bike</sportType><workout>
      <Warmup Duration="600" PowerLow="0.45" PowerHigh="0.70"/>
      <IntervalsT Repeat="3" OnDuration="720" OffDuration="240" OnPower="0.90" OffPower="0.50"/>
      <Cooldown Duration="420" PowerLow="0.60" PowerHigh="0.40"/>
    </workout></workout_file>
    """

    func testEventsAreReadAndOnlyBikeWorkoutsCount() throws {
        let events = try JSONDecoder().decode([IntervalsICU.Event].self, from: Data(Self.events(zwo: Self.sweetSpot).utf8))
        XCTAssertEqual(events.count, 5)
        XCTAssertEqual(events.map(\.isRide), [true, true, false, false, true])
        XCTAssertEqual(events[0].day, "2026-11-18")
        XCTAssertEqual(events[0].zwo.map { String(decoding: $0, as: UTF8.self) }, Self.sweetSpot)
        XCTAssertNil(events[1].zwo)
    }

    func testAPlannedWorkoutBecomesOneOfBikarsKeyedByItsEvent() throws {
        let e = IntervalsICU.Event(id: 101, startDateLocal: "2026-11-18T00:00:00", name: "Sweet spot 3x12", description: "Keep it smooth.")
        let p = try IntervalsICU.planned(e, zwo: Data(Self.sweetSpot.utf8), ftp: 250)
        XCTAssertEqual(p.workout.id, "icu-101")
        XCTAssertEqual(p.workout.name, "Sweet spot 3x12")
        XCTAssertEqual(p.workout.note, "Keep it smooth.")
        XCTAssertEqual(p.workout.origin, .imported)
        XCTAssertEqual(p.day, "2026-11-18")
        XCTAssertEqual(p.workout.duration, 600 + 3 * (720 + 240) + 420, accuracy: 0.5)
        XCTAssertEqual(p.workout.steps.filter { $0.role == .work }.count, 3)
        XCTAssertEqual(p.workout.focus, .sweetSpot)
        XCTAssertTrue(p.workout.id.hasPrefix(IntervalsICU.workoutPrefix))
        // The same event again is the same workout, so fetching twice replaces rather than adds.
        XCTAssertEqual(try IntervalsICU.planned(e, zwo: Data(Self.sweetSpot.utf8), ftp: 300).workout.id, p.workout.id)
    }

    // MARK: The client, on recorded replies

    /// A transport that answers from a table by path, and remembers what it was asked.
    private func stub(_ table: [String: (Int, String)]) -> (IntervalsICU.Transport, LockedBox<[URLRequest]>) {
        let seen = LockedBox<[URLRequest]>([])
        let transport: IntervalsICU.Transport = { r in
            seen.withLock { $0.append(r) }
            let path = r.url!.path
            guard let (status, body) = table[path] else { return (Data("not found".utf8), 404) }
            return (Data(body.utf8), status)
        }
        return (transport, seen)
    }

    func testConnectingReadsTheAthlete() async throws {
        let (t, seen) = stub(["/api/v1/athlete/i123456": (200, #"{"id":"i123456","name":"Test Rider","sportSettings":[]}"#)])
        let a = try await IntervalsICU.Client(credentials: credentials, transport: t).athlete()
        XCTAssertEqual(a, IntervalsICU.Athlete(id: "i123456", name: "Test Rider"))
        XCTAssertEqual(seen.withLock { $0.count }, 1)
    }

    func testAWrongKeyOrIDOrNoNetworkSaysSo() async {
        let (refused, _) = stub(["/api/v1/athlete/i123456": (401, #"{"status":401,"error":"Unauthorized"}"#)])
        await XCTAssertThrows(.refusedKey) { _ = try await IntervalsICU.Client(credentials: self.credentials, transport: refused).athlete() }
        let (missing, _) = stub([:])
        await XCTAssertThrows(.noSuchAthlete) { _ = try await IntervalsICU.Client(credentials: self.credentials, transport: missing).athlete() }
        let offline: IntervalsICU.Transport = { _ in throw URLError(.notConnectedToInternet) }
        await XCTAssertThrows(.offline) { _ = try await IntervalsICU.Client(credentials: self.credentials, transport: offline).athlete() }
    }

    func testUploadingGivesTheActivity() async throws {
        let (t, seen) = stub(["/api/v1/athlete/i123456/activities": (201, #"{"icu_athlete_id":"i123456","id":"i42","activities":[{"id":"i42"}]}"#)])
        let id = try await IntervalsICU.Client(credentials: credentials, transport: t)
            .upload(fit: Data([1, 2, 3]), fileName: "ride.fit", name: "Bikar - Loop", description: "", externalID: "bikar-1")
        XCTAssertEqual(id, "i42")
        XCTAssertEqual(seen.withLock { $0.first?.httpMethod }, "POST")
    }

    func testPlannedWorkoutsComeInDateOrderAndAMissingFileIsDownloaded() async throws {
        let (t, seen) = stub([
            "/api/v1/athlete/i123456/events": (200, Self.events(zwo: Self.sweetSpot)),
            // The one event that came without its file: fetched on its own.
            "/api/v1/athlete/i123456/events/102/download.zwo": (200, """
                <workout_file><name>Openers</name><workout><Warmup Duration="900" PowerLow="0.5" PowerHigh="0.7"/>
                <IntervalsT Repeat="3" OnDuration="60" OffDuration="120" OnPower="1.2" OffPower="0.5"/>
                <Cooldown Duration="600" PowerLow="0.6" PowerHigh="0.4"/></workout></workout_file>
                """),
        ])
        let got = try await IntervalsICU.Client(credentials: credentials, transport: t).planned(first: "2026-11-14", last: "2026-11-27", ftp: 250)
        XCTAssertEqual(got.workouts.map(\.workout.id), ["icu-102", "icu-101"], "in date order: the 16th, then the 18th")
        XCTAssertEqual(got.workouts.map(\.workout.name), ["Openers", "Sweet spot 3x12"])
        XCTAssertEqual(got.skipped, 1, "the workout with no power steps can't be ridden in ERG")
        let paths = seen.withLock { $0.map { $0.url!.path } }
        XCTAssertEqual(paths, ["/api/v1/athlete/i123456/events", "/api/v1/athlete/i123456/events/102/download.zwo"],
                       "the run and the note aren't fetched")
        XCTAssertTrue(seen.withLock { $0.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == self.credentials.authorization } })
    }

    func testDaysAreLocalDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        // 11:30 UTC on 14 November is already the 15th in Auckland.
        XCTAssertEqual(IntervalsICU.day(Date(timeIntervalSince1970: 1_794_655_800), calendar: cal), "2026-11-15")
        // Whatever calendar the device keeps (2569 in Thailand, year 8 in Japan), the day is the API's, in the same time zone.
        for other in [Calendar.Identifier.buddhist, .japanese] {
            var local = Calendar(identifier: other)
            local.timeZone = cal.timeZone
            XCTAssertEqual(IntervalsICU.day(Date(timeIntervalSince1970: 1_794_655_800), calendar: local), "2026-11-15")
        }
    }

    // MARK: Apple Health

    func testEnergyFromWorkIsAboutOneKilocalorieAKilojoule() {
        XCTAssertEqual(HealthRide.kilocalories(workKJ: 1000), 995.9, accuracy: 0.1)
        XCTAssertEqual(HealthRide.kilocalories(workKJ: 0), 0)
        XCTAssertEqual(HealthRide.kilocalories(workKJ: -5), 0)
        XCTAssertEqual(HealthRide.kilocalories(workKJ: .nan), 0)
    }

    func testTracesBecomeAReadingEveryFiveSeconds() {
        // 12 seconds of power: 100 W for 5 s, 200 W for 5 s, then 300 W; heart rate missing for the first two seconds.
        let power: [(t: Double, value: Double?)] = (0..<12).map { (Double($0), Double([100, 200, 300][$0 / 5])) }
        XCTAssertEqual(HealthRide.readings(power, duration: 12), [
            .init(start: 0, end: 5, value: 100), .init(start: 5, end: 10, value: 200), .init(start: 10, end: 12, value: 300),
        ])
        let heart: [(t: Double, value: Double?)] = (0..<10).map { (Double($0), $0 < 2 ? 0 : ($0 < 4 ? nil : 140)) }
        XCTAssertEqual(HealthRide.readings(heart, duration: 10), [.init(start: 4, end: 5, value: 140), .init(start: 5, end: 10, value: 140)])
        // Nothing past the ride's end, nothing broken, nothing at all from nothing.
        XCTAssertEqual(HealthRide.readings([(t: 9.5, value: 90), (t: 30, value: 90), (t: .nan, value: 90), (t: 2, value: .infinity)], duration: 10),
                       [.init(start: 9.5, end: 10, value: 90)])
        XCTAssertEqual(HealthRide.readings([], duration: 60), [])
        XCTAssertEqual(HealthRide.readings(power, duration: 0), [])
    }

    func testHealthsWeightIsOfferedOnlyWhenItsNewsworthy() {
        let now = Date(timeIntervalSince1970: 1_794_600_000)
        let yesterday = now.addingTimeInterval(-86_400)
        XCTAssertEqual(HealthRide.weightOffer(profileKg: 78, healthKg: 76.43, measured: yesterday, now: now), 76.4)
        XCTAssertNil(HealthRide.weightOffer(profileKg: 78, healthKg: 77.9, measured: yesterday, now: now), "too close to bother")
        XCTAssertNil(HealthRide.weightOffer(profileKg: 78, healthKg: 70, measured: now.addingTimeInterval(-100 * 86_400), now: now), "too old")
        XCTAssertNil(HealthRide.weightOffer(profileKg: 78, healthKg: 20, measured: yesterday, now: now), "not a weight the profile takes")
        XCTAssertNil(HealthRide.weightOffer(profileKg: 78, healthKg: .nan, measured: yesterday, now: now))
    }
}

/// Awaits `body` and checks it throws exactly `expected`.
private func XCTAssertThrows(_ expected: IntervalsICU.Failure, file: StaticString = #filePath, line: UInt = #line,
                             _ body: () async throws -> Void) async {
    do {
        try await body()
        XCTFail("didn't throw \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? IntervalsICU.Failure, expected, file: file, line: line)
    }
}
