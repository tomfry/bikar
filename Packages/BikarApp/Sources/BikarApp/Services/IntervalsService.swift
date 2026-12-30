import Foundation
import Observation
import BikarCore

/// Sends rides to intervals.icu and fetches the workouts planned on its calendar. `IntervalsICU` (BikarCore) makes the
/// requests and reads the replies; this keeps the rider's API key and athlete ID in the Keychain and talks to the site.
///
/// The key goes only to intervals.icu, in the Authorization header, and is never printed, logged or shown again once
/// saved (the page shows that one is saved, not what it is). Disconnect forgets it.
@MainActor @Observable
public final class IntervalsService {
    public enum State: Equatable { case working, done(String), failed(String) }

    /// The athlete's name as intervals.icu gave it when they connected (not a secret, so kept in UserDefaults).
    public private(set) var athleteName: String?
    /// Each ride's upload this session: going, its activity, or why it failed.
    public var uploads: [UUID: State] = [:]
    /// The planned workouts last fetched, by day, and when they were fetched.
    private(set) var planned: [IntervalsICU.Planned] = []
    private(set) var fetchedAt: Date?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let base: URL
    @ObservationIgnored private let transport: IntervalsICU.Transport
    @ObservationIgnored private let pending: PendingUploads
    private var version = 0

    enum Keys {
        static let name = "bikar.intervals.name"
        /// Each fetched workout's day ("icu-101" → "2026-11-18"), so the page can list them after a relaunch.
        static let days = "bikar.intervals.days"
    }

    init(defaults: UserDefaults = .standard, base: URL = IntervalsICU.site, transport: IntervalsICU.Transport? = nil,
         pending: PendingUploads? = nil) {
        self.defaults = defaults
        self.base = base
        self.transport = transport ?? Self.makeTransport()
        self.pending = pending ?? .shared
        athleteName = defaults.string(forKey: Keys.name)
    }

    /// The saved key and ID, if there are both and they're the right shape.
    var credentials: IntervalsICU.Credentials? {
        _ = version
        guard let key = Keychain.get(Keychain.Key.intervalsKey), let id = Keychain.get(Keychain.Key.intervalsAthlete) else { return nil }
        return IntervalsICU.Credentials(apiKey: key, athleteID: id)
    }

    public var isConnected: Bool { credentials != nil }
    /// The athlete ID, to show (it's on the rider's intervals.icu pages, so not a secret).
    var athleteID: String? { credentials?.athleteID }

    private var client: IntervalsICU.Client? {
        credentials.map { IntervalsICU.Client(credentials: $0, base: base, transport: transport) }
    }

    // MARK: Connecting

    /// Checks the key and ID with intervals.icu and keeps them only if it accepts them.
    public func connect(apiKey: String, athleteID: String) async throws {
        guard let c = IntervalsICU.Credentials(apiKey: apiKey, athleteID: athleteID) else { throw IntervalsICU.Failure.notSetUp }
        let athlete = try await IntervalsICU.Client(credentials: c, base: base, transport: transport).athlete()
        Keychain.set(c.apiKey, Keychain.Key.intervalsKey)
        Keychain.set(c.athleteID, Keychain.Key.intervalsAthlete)
        let name = athlete.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        athleteName = (name?.isEmpty ?? true) ? nil : name
        defaults.set(athleteName, forKey: Keys.name)
        version += 1
    }

    /// Forgets the key and ID (the app also drops the workouts fetched with them: `AppModel.disconnectIntervals`).
    func disconnect() {
        Keychain.set(nil, Keychain.Key.intervalsKey)
        Keychain.set(nil, Keychain.Key.intervalsAthlete)
        defaults.removeObject(forKey: Keys.name)
        athleteName = nil
        pending.forget(.intervals)
        planned = []
        fetchedAt = nil
        version += 1
    }

    // MARK: Rides

    /// Uploads a ride's FIT file and returns the new activity's ID. Named and described as on Strava.
    func upload(fit: URL, record: RideRecord) async throws -> String {
        guard var client else { throw IntervalsICU.Failure.notSetUp }
        let data = try Data(contentsOf: fit)
        // Tried again later only if it never left the device: how intervals.icu treats a second copy isn't known.
        let unsent = LockedBox(false)
        client.transport = { [transport] request in
            do {
                return try await transport(request)
            } catch {
                unsent.withLock { $0 = PendingUploads.neverSent(error) }
                throw error
            }
        }
        do {
            let activity = try await BackgroundTime.hold("Uploading a ride") {
                try await client.upload(fit: data, fileName: fit.lastPathComponent, name: StravaService.title(record),
                                        description: StravaService.description(record), externalID: "bikar-\(record.id.uuidString)")
            }
            pending.done(record.id, .intervals)
            return activity
        } catch {
            if unsent.withLock({ $0 }) { pending.tried(record.id, .intervals) } else { pending.done(record.id, .intervals) }
            throw error
        }
    }

    // MARK: Planned workouts

    /// The bike workouts planned for today and the next `days - 1` days, as Bikar workouts, and how many couldn't be
    /// read (heart-rate-only steps, say).
    func fetchPlanned(ftp: Double, days: Int = 14, now: Date = Date()) async throws -> (workouts: [IntervalsICU.Planned], skipped: Int) {
        guard let client else { throw IntervalsICU.Failure.notSetUp }
        let cal = Calendar.current
        let last = cal.date(byAdding: .day, value: max(days - 1, 0), to: now) ?? now
        let got = try await client.planned(first: IntervalsICU.day(now, calendar: cal), last: IntervalsICU.day(last, calendar: cal), ftp: ftp)
        planned = got.workouts
        fetchedAt = now
        defaults.set(Dictionary(got.workouts.map { ($0.workout.id, $0.day) }) { a, _ in a }, forKey: Keys.days)
        return got
    }

    /// The day a fetched workout is planned for ("2026-11-18"), if it came from the calendar.
    func day(of workoutID: String) -> String? {
        if let p = planned.first(where: { $0.workout.id == workoutID }) { return p.day }
        return (defaults.dictionary(forKey: Keys.days) as? [String: String])?[workoutID]
    }

    /// "Tue 18 Nov" for "2026-11-18", in the rider's language.
    public static func dayTitle(_ day: String) -> String {
        guard let date = date(ofDay: day) else { return day }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Localizer.shared.locale))
    }

    /// The start of a calendar's day ("2026-11-18") where the rider is. The sites write Gregorian days, so they're read as
    /// that whatever calendar the device keeps: 2026 in the Buddhist or the Persian one is another year altogether.
    nonisolated static func date(ofDay day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    // MARK: The network

    private static func makeTransport() -> IntervalsICU.Transport {
        #if DEBUG
        // Tests and screenshots only (`-bikar-test-intervals`): intervals.icu is played by `IntervalsStub`, so no real
        // account is ever used. Release builds don't have this.
        if LaunchFlags.arguments.contains("-bikar-test-intervals") { return IntervalsStub.transport }
        #endif
        return { request in
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    /// No cookies or cache: intervals.icu sees nothing but the request.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()
}

#if DEBUG
/// intervals.icu as recorded, for UI tests and screenshots (`-bikar-test-intervals`): any key of the right shape with
/// athlete `i123456` connects, uploads make activity `i4242`, and the calendar has two workouts planned.
enum IntervalsStub {
    static let athlete = "i123456"

    static let transport: IntervalsICU.Transport = { request in
        try await Task.sleep(for: .milliseconds(300))
        let path = request.url?.path ?? ""
        guard path.hasPrefix("/api/v1/athlete/\(athlete)") else { return (Data(#"{"error":"Not found"}"#.utf8), 404) }
        switch String(path.dropFirst("/api/v1/athlete/\(athlete)".count)) {
        case "": return (Data(#"{"id":"i123456","name":"Test Rider"}"#.utf8), 200)
        case "/activities": return (Data(#"{"icu_athlete_id":"i123456","id":"i4242","activities":[{"id":"i4242"}]}"#.utf8), 200)
        case "/events": return (events(), 200)
        default: return (Data(#"{"error":"Not found"}"#.utf8), 404)
        }
    }

    private static func events() -> Data {
        let cal = Calendar.current
        func day(_ n: Int) -> String { IntervalsICU.day(cal.date(byAdding: .day, value: n, to: Date()) ?? Date(), calendar: cal) }
        let sweetSpot = """
        <workout_file><name>Sweet spot</name><workout><Warmup Duration="600" PowerLow="0.45" PowerHigh="0.70"/>
        <IntervalsT Repeat="3" OnDuration="720" OffDuration="240" OnPower="0.90" OffPower="0.50"/>
        <Cooldown Duration="420" PowerLow="0.60" PowerHigh="0.40"/></workout></workout_file>
        """
        let openers = """
        <workout_file><name>Openers</name><workout><Warmup Duration="900" PowerLow="0.5" PowerHigh="0.7"/>
        <IntervalsT Repeat="3" OnDuration="60" OffDuration="120" OnPower="1.2" OffPower="0.5"/>
        <Cooldown Duration="600" PowerLow="0.6" PowerHigh="0.4"/></workout></workout_file>
        """
        let list: [[String: Any]] = [
            ["id": 9001, "start_date_local": "\(day(1))T00:00:00", "category": "WORKOUT", "type": "Ride", "name": "Openers",
             "workout_file_base64": Data(openers.utf8).base64EncodedString()],
            ["id": 9002, "start_date_local": "\(day(3))T00:00:00", "category": "WORKOUT", "type": "Ride", "name": "Sweet spot 3x12",
             "description": "Smooth and seated.", "workout_file_base64": Data(sweetSpot.utf8).base64EncodedString()],
            ["id": 9003, "start_date_local": "\(day(2))T00:00:00", "category": "WORKOUT", "type": "Run", "name": "Easy run"],
        ]
        return (try? JSONSerialization.data(withJSONObject: list)) ?? Data("[]".utf8)
    }
}
#endif
