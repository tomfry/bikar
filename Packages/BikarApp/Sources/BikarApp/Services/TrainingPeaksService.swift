import Foundation
import Observation
import BikarCore

/// Sends rides to TrainingPeaks and fetches the workouts planned on its calendar. `TrainingPeaks` (BikarCore) makes the
/// requests and reads the replies; this keeps the rider's sign-in in the Keychain, refreshes it, and talks to the site.
///
/// TrainingPeaks lets in approved partners only, and its sign-in needs Bikar's client secret, which no build of Bikar
/// carries: a sign-in helper on bikar.app holds it, as Strava's helper does. The status file says where the helper is
/// (`helpers.trainingpeaks`, applied by `useHelper`); without it TrainingPeaks isn't offered (`isAvailable` is false
/// and Settings says it isn't available yet). When a rider connects, the helper says which app, system and redirect to
/// use (kept for refreshes), and exchanges the code; refreshes go through it too. Everything else (uploads, the
/// calendar, Disconnect) goes straight to TrainingPeaks. The tokens are never printed, logged or shown.
@MainActor @Observable
public final class TrainingPeaksService {
    public enum State: Equatable { case working, done(String), failed(String) }

    /// Where Bikar's sign-in helper is, or nil: TrainingPeaks isn't offered.
    private(set) var helper: URL?
    /// Bikar's partner app as the helper described it when the rider connected: its system and client, for refreshes and
    /// the API.
    private(set) var app: TrainingPeaks.App?
    /// Each ride's upload this session: going, done (the workout's ID, or empty), or why it failed.
    public var uploads: [UUID: State] = [:]
    /// The planned workouts last fetched, and when.
    private(set) var planned: [TrainingPeaks.Planned] = []
    private(set) var fetchedAt: Date?
    private(set) var tokens: TrainingPeaks.Tokens?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let transport: TrainingPeaks.Transport
    @ObservationIgnored private let pause: @Sendable (Double) async throws -> Void
    /// One refresh at a time: a second refresh with a refresh token TrainingPeaks has just replaced would fail.
    @ObservationIgnored private var refreshing: Task<TrainingPeaks.Tokens, Error>?
    /// The app the sign-in sheet is open for (from the helper) and the random `state` its callback must bring back, until
    /// it does.
    @ObservationIgnored private var pending: (app: TrainingPeaks.App, state: String)?
    @ObservationIgnored private let pendingUploads: PendingUploads
    /// The last Disconnect couldn't take Bikar off the rider's TrainingPeaks account (no connection, say): the page asks
    /// them to do it there.
    public private(set) var revokeFailed = false

    enum Keys {
        /// Each fetched workout's day ("tp-3000000001" → "2026-11-18"), so the lists can show it after a relaunch.
        static let days = "bikar.trainingpeaks.days"
        /// The helper's address the status file gave last, so it holds before the file is read again.
        static let helper = "bikar.trainingpeaks.helper"
        /// The app the helper described when the rider connected (no secret: there isn't one in the app).
        static let app = "bikar.trainingpeaks.app"
    }

    /// The scheme the sign-in sheet waits for (`TrainingPeaks.App.callbackScheme`).
    public nonisolated static let callbackScheme = TrainingPeaks.App.callbackScheme

    init(defaults: UserDefaults = .standard, transport: TrainingPeaks.Transport? = nil,
         pause: (@Sendable (Double) async throws -> Void)? = nil, pendingUploads: PendingUploads? = nil) {
        self.defaults = defaults
        self.transport = transport ?? Self.makeTransport()
        self.pause = pause ?? Self.defaultPause
        self.pendingUploads = pendingUploads ?? .shared
        helper = StravaService.helperAddress(defaults.string(forKey: Keys.helper))
        #if DEBUG
        // Tests and screenshots only (`-bikar-test-trainingpeaks`): offered without a status file, through the recorded
        // stand-in (`TrainingPeaksStub`), whatever the file says.
        if Self.testing { helper = TrainingPeaksStub.helper }
        #endif
        app = defaults.data(forKey: Keys.app).flatMap { try? JSONDecoder().decode(TrainingPeaks.App.self, from: $0) }
        if let app, let json = Keychain.get(Keychain.Key.trainingPeaksTokens), let data = json.data(using: .utf8),
           let saved = try? JSONDecoder().decode(TrainingPeaks.Tokens.self, from: data), saved.belong(to: app) {
            tokens = saved
        }
    }

    /// TrainingPeaks is offered: the status file names Bikar's sign-in helper.
    public var isAvailable: Bool { helper != nil }
    public var isConnected: Bool { isAvailable && app != nil && tokens != nil }
    public var athleteName: String? { tokens?.athleteName }
    /// Talking to TrainingPeaks' test system: shown on its page, so a sandbox sign-in is never mistaken for the real one.
    public var isSandbox: Bool { isConnected && app?.environment == .sandbox }

    // MARK: The helper's address

    /// The status file's address for the helper, or nil when it names none: TrainingPeaks isn't offered. Only an address
    /// on bikar.app's own functions is taken (`StravaService.helperAddress` says why); it's kept for the next launch.
    func useHelper(_ url: URL?) {
        #if DEBUG
        if Self.testing { return }
        #endif
        let next = url.flatMap { StravaService.helperAddress($0.absoluteString) }
        if let url, next == nil { print("[trainingpeaks] refused sign-in helper \(url.absoluteString): only \(StravaService.helperPrefix) is accepted") }
        guard next != helper else { return }
        helper = next
        if let next { defaults.set(next.absoluteString, forKey: Keys.helper) } else { defaults.removeObject(forKey: Keys.helper) }
        print("[trainingpeaks] sign-in helper: \(next?.absoluteString ?? "none, so TrainingPeaks isn't offered")")
    }

    // MARK: Signing in

    /// The page to open in the sign-in sheet: TrainingPeaks' Authorize for the app the helper names.
    public func authorizeURL() async throws -> URL {
        guard let helper else { throw TrainingPeaks.Failure.notAvailable }
        let data: Data, status: Int
        do {
            (data, status, _) = try await transport(TrainingPeaks.helperRequest(helper, body: nil, userAgent: Self.userAgent))
        } catch {
            throw TrainingPeaks.Failure.helperDown
        }
        guard status == 200 else { throw TrainingPeaks.helperFailure(status: status, body: data) }
        let app = try TrainingPeaks.App.fromHelper(data)
        let state = StravaService.newState()
        pending = (app, state)
        revokeFailed = false
        // Added as text: URL's own way would write the redirect's %3A%2F%2F afresh as "://".
        guard let page = URL(string: TrainingPeaks.authorizeURL(app).absoluteString + "&state=\(state)") else { throw TrainingPeaks.Failure.notAvailable }
        return page
    }

    /// Finishes signing in with the `bikar://trainingpeaks?code=…` callback: the helper exchanges the code, then the
    /// rider's profile is read (the check that it worked, and their name). Nothing is kept unless both work.
    public func completeAuthorization(_ callback: URL) async throws {
        guard isAvailable else { throw TrainingPeaks.Failure.notAvailable }
        // One callback per sign-in sheet, whatever it says (a "no" included).
        let opened = pending
        pending = nil
        let code = try TrainingPeaks.code(from: callback)
        // Only the reply to this sign-in: its redirect, with the `state` it was sent.
        guard let app = opened?.app, let state = opened?.state,
              StravaService.isReply(callback, to: app.redirectURI, state: state) else { throw TrainingPeaks.Failure.noCode }
        var fresh = try await exchange(.code(code), app: app, previous: nil, helper: helper)
        let client = TrainingPeaks.Client(environment: app.environment, userAgent: Self.userAgent, transport: transport,
                                          token: { [access = fresh.access] _ in access })
        let athlete = try await client.athlete()
        fresh.athleteID = athlete.id
        fresh.athleteName = athlete.name
        keep(app)
        save(fresh)
    }

    /// Takes Bikar off the rider's TrainingPeaks account (its deauthorize needs only the access token, so it goes there
    /// directly) and forgets the sign-in. The app also drops the workouts fetched with it (`AppModel.disconnectTrainingPeaks`).
    func disconnect() {
        if let app, let t = tokens {
            let helper = helper, running = refreshing
            Task { revokeFailed = !(await revoke(t, app: app, helper: helper, running: running)) }
        }
        refreshing = nil
        pending = nil
        pendingUploads.forget(.trainingPeaks)
        save(nil)
        keep(nil)
        planned = []
        fetchedAt = nil
    }

    /// Tells TrainingPeaks to forget Bikar, and whether it did. An access token lasts about ten minutes, so usually it
    /// has to be refreshed first (a refresh already `running` has the newest tokens). None of these tokens are kept.
    private func revoke(_ old: TrainingPeaks.Tokens, app: TrainingPeaks.App, helper: URL?,
                        running: Task<TrainingPeaks.Tokens, Error>?) async -> Bool {
        var t = old, fresh = false
        func refresh() async {
            if let next = try? await exchange(.refresh(t.refresh), app: app, previous: t, helper: helper) { t = next }
            fresh = true
        }
        if let next = try? await running?.value { (t, fresh) = (next, true) } else if t.expiresSoon() { await refresh() }
        func deauthorize() async -> Int {
            (try? await transport(TrainingPeaks.deauthorizeRequest(app: app, accessToken: t.access, userAgent: Self.userAgent)))?.1 ?? 0
        }
        var status = await deauthorize()
        if status == 401, !fresh {
            await refresh()
            status = await deauthorize()
        }
        return (200...299).contains(status)
    }

    private func save(_ t: TrainingPeaks.Tokens?) {
        tokens = t
        let json = t.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        Keychain.set(json, Keychain.Key.trainingPeaksTokens)
    }

    private func keep(_ a: TrainingPeaks.App?) {
        app = a
        if let data = a.flatMap({ try? JSONEncoder().encode($0) }) { defaults.set(data, forKey: Keys.app) } else { defaults.removeObject(forKey: Keys.app) }
    }

    /// Tokens from the helper, for a code or a refresh. Only TrainingPeaks itself refusing a refresh (`from:
    /// trainingpeaks`, 400 or 401) signs the rider out; the helper's own trouble keeps the sign-in.
    private func exchange(_ grant: TrainingPeaks.Grant, app: TrainingPeaks.App, previous: TrainingPeaks.Tokens?,
                          helper: URL?) async throws -> TrainingPeaks.Tokens {
        guard let helper else { throw TrainingPeaks.Failure.notAvailable }
        let r = TrainingPeaks.helperRequest(helper, body: TrainingPeaks.helperBody(grant), userAgent: Self.userAgent)
        let data: Data, status: Int
        do {
            (data, status, _) = try await transport(r)
        } catch {
            throw TrainingPeaks.Failure.helperDown
        }
        guard status == 200 else {
            if case .refresh = grant, TrainingPeaks.signInIsGone(status: status, body: data) { throw TrainingPeaks.Failure.signedOut }
            throw TrainingPeaks.helperFailure(status: status, body: data)
        }
        return try TrainingPeaks.tokens(from: data, app: app, previous: previous)
    }

    /// An access token that's good now, refreshed first if it's about to run out (or `fresh`: TrainingPeaks said it had).
    /// A refresh TrainingPeaks refuses signs the rider out, so the page says so rather than "Connected".
    func accessToken(fresh: Bool = false) async throws -> String {
        guard let app, let t = tokens else { throw TrainingPeaks.Failure.notConnected }
        guard fresh || t.expiresSoon() else { return t.access }
        let task: Task<TrainingPeaks.Tokens, Error>
        if let running = refreshing {
            task = running
        } else {
            task = Task { [weak self] () throws -> TrainingPeaks.Tokens in
                guard let self else { throw TrainingPeaks.Failure.notConnected }
                do {
                    let next = try await self.exchange(.refresh(t.refresh), app: app, previous: t, helper: self.helper)
                    // Disconnected while this was in flight, or signed in again (another account, perhaps): these are the
                    // old sign-in's, so they don't replace what's there now.
                    if self.tokens?.refresh == t.refresh { self.save(next) }
                    return next
                } catch TrainingPeaks.Failure.signedOut {
                    if self.tokens?.refresh == t.refresh { self.save(nil) }
                    throw TrainingPeaks.Failure.signedOut
                }
            }
            refreshing = task
        }
        defer { if refreshing == task { refreshing = nil } }
        let next = try await task.value
        guard tokens?.refresh == next.refresh else { throw TrainingPeaks.Failure.notConnected }
        return next.access
    }

    private var client: TrainingPeaks.Client? {
        guard isConnected, let app else { return nil }
        return TrainingPeaks.Client(environment: app.environment, userAgent: Self.userAgent, transport: transport,
                                    token: { [weak self] fresh in
                                        guard let self else { throw TrainingPeaks.Failure.notConnected }
                                        return try await self.accessToken(fresh: fresh)
                                    }, pause: pause)
    }

    // MARK: Rides

    /// Uploads a ride's FIT file and returns the workout it became ("" when TrainingPeaks hasn't said yet, or had it
    /// already). Named and described as on Strava; a ride of a workout planned on TrainingPeaks completes that workout.
    func upload(fit: URL, record: RideRecord) async throws -> String {
        guard let client else { throw isAvailable ? TrainingPeaks.Failure.notConnected : TrainingPeaks.Failure.notAvailable }
        let data = try Data(contentsOf: fit)
        // Held open if the app goes to the background, and kept to try again if it's cut off (`PendingUploads`).
        return try await pendingUploads.run(record.id, .trainingPeaks, again: Self.worthAnotherTry) {
            let done = try await client.upload(fit: data, fileName: fit.lastPathComponent, title: StravaService.title(record),
                                               comment: StravaService.description(record), start: record.date,
                                               plannedWorkout: TrainingPeaks.calendarID(of: record.workoutID))
            return done.workoutID.map(String.init) ?? ""
        }
    }

    /// A failure that says nothing about the ride itself: no connection, or a busy server.
    nonisolated static func worthAnotherTry(_ error: Error) -> Bool {
        switch error {
        case TrainingPeaks.Failure.http(let status, _): PendingUploads.busy(status)
        case TrainingPeaks.Failure.offline, TrainingPeaks.Failure.helperDown, is CancellationError: true
        default: false
        }
    }

    // MARK: Planned workouts

    /// The bike workouts planned for today and the next `days - 1` days, as Bikar workouts; how many couldn't be read;
    /// and how many steps of those kept were left out (heart-rate or pace targets, say).
    func fetchPlanned(ftp: Double, days: Int = 14, now: Date = Date()) async throws -> (workouts: [TrainingPeaks.Planned], skipped: Int, unreadSteps: Int) {
        guard let client else { throw isAvailable ? TrainingPeaks.Failure.notConnected : TrainingPeaks.Failure.notAvailable }
        let cal = Calendar.current
        let last = cal.date(byAdding: .day, value: min(max(days - 1, 0), 44), to: now) ?? now
        let got = try await client.planned(first: TrainingPeaks.day(now, calendar: cal), last: TrainingPeaks.day(last, calendar: cal), ftp: ftp)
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

    // MARK: The network

    #if DEBUG
    /// Launched with `-bikar-test-trainingpeaks`: TrainingPeaks and its helper are played by `TrainingPeaksStub`.
    public nonisolated static var testing: Bool { LaunchFlags.arguments.contains("-bikar-test-trainingpeaks") }
    #endif

    /// "Bikar/0.9.2", as TrainingPeaks asks every request to say.
    nonisolated static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return version.isEmpty ? "Bikar" : "Bikar/\(version)"
    }()

    /// How long to wait between asking how an upload is going (none for the recorded stand-in).
    private nonisolated static var defaultPause: @Sendable (Double) async throws -> Void {
        #if DEBUG
        if LaunchFlags.arguments.contains("-bikar-test-trainingpeaks") { return { _ in } }
        #endif
        return { try await Task.sleep(for: .seconds($0)) }
    }

    private static func makeTransport() -> TrainingPeaks.Transport {
        #if DEBUG
        // Tests and screenshots only (`-bikar-test-trainingpeaks`): TrainingPeaks is played by `TrainingPeaksStub`, so
        // no real account is ever used. Release builds don't have this.
        if LaunchFlags.arguments.contains("-bikar-test-trainingpeaks") { return TrainingPeaksStub.transport }
        #endif
        return { request in
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            var headers: [String: String] = [:]
            for (k, v) in http?.allHeaderFields ?? [:] { if let k = k as? String, let v = v as? String { headers[k] = v } }
            return (data, http?.statusCode ?? 0, headers)
        }
    }

    /// No cookies or cache: TrainingPeaks sees nothing but the request.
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
/// TrainingPeaks and Bikar's sign-in helper as recorded, for tests and screenshots (`-bikar-test-trainingpeaks`): the
/// helper describes a made-up partner app on the sandbox; the sign-in code `test-code` signs in "Test Rider"; the
/// refresh token `test-refresh` refreshes, `helper-trouble` meets the helper's own trouble and any other is refused by
/// TrainingPeaks; uploads make workout 3000004242; and the calendar has two bike workouts planned (one with a heart-rate
/// cool-down Bikar leaves out), one with no structure, and a run.
public enum TrainingPeaksStub {
    /// Where the helper is in this mode (no status file needed).
    static let helper = URL(string: "https://www.bikar.app/hs/serverless/bikar-trainingpeaks")!
    static let app = TrainingPeaks.App(clientID: "bikar-test", environment: "sandbox")!
    /// The callback the page uses instead of the sign-in sheet in this mode: the code, and the sign-in page's `state`
    /// back again, as TrainingPeaks would send it.
    public static func callback(from page: URL, code: String = "test-code") -> URL {
        let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
        return URL(string: "bikar://trainingpeaks?code=\(code)&state=\(state)")!
    }

    static let transport: TrainingPeaks.Transport = { request in
        try await Task.sleep(for: .milliseconds(300))
        let url = request.url
        let path = url?.path ?? ""
        if url?.host == helper.host && path == helper.path {
            guard request.httpMethod == "POST" else {
                return (Data(#"{"service":"trainingpeaks","client_id":"bikar-test","environment":"sandbox","redirect_uri":"bikar://trainingpeaks","scopes":["athlete:profile","workouts:read","file:write"]}"#.utf8), 200, [:])
            }
            let body = (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: String]) ?? [:]
            let tokens = #"{"access_token":"test-access","refresh_token":"test-refresh","expires_in":600,"scope":"athlete:profile workouts:read file:write","client_id":"bikar-test","environment":"sandbox"}"#
            switch (body["action"], body["code"] ?? body["refresh_token"]) {
            case ("code", "test-code"), ("refresh", "test-refresh"): return (Data(tokens.utf8), 200, [:])
            case ("refresh", "helper-trouble"):
                return (Data(#"{"from":"helper","message":"TrainingPeaks turned down Bikar's app. The helper's TrainingPeaks secret may need updating."}"#.utf8), 502, [:])
            case ("code", _): return (Data(#"{"from":"trainingpeaks","message":"Bad code"}"#.utf8), 400, [:])
            case ("refresh", _): return (Data(#"{"from":"trainingpeaks","message":"invalid_grant"}"#.utf8), 400, [:])
            default: return (Data(#"{"from":"helper","message":"The action must be code or refresh."}"#.utf8), 400, [:])
            }
        }
        if url?.host == app.environment.oauth.host {
            return path == "/oauth/deauthorize" ? (Data(), 200, [:]) : (Data(), 404, [:])
        }
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access" else { return (Data(), 401, [:]) }
        switch (request.httpMethod ?? "GET", path) {
        case ("GET", "/v1/athlete/profile"):
            return (Data(#"{"Id":123456,"FirstName":"Test","LastName":"Rider","IsPremium":true}"#.utf8), 200, [:])
        case ("POST", "/v3/file"):
            return (Data(), 202, ["Location": app.environment.api.absoluteString + "/v3/status/test-file"])
        case ("GET", "/v3/status/test-file"):
            return (Data(#"{"Completed":true,"Status":"Success","WorkoutIds":[3000004242]}"#.utf8), 200, [:])
        case ("GET", _) where path.hasPrefix("/v2/workouts/"):
            return (calendar(), 200, [:])
        default:
            return (Data(), 404, [:])
        }
    }

    private static func calendar() -> Data {
        let cal = Calendar.current
        func day(_ n: Int) -> String { TrainingPeaks.day(cal.date(byAdding: .day, value: n, to: Date()) ?? Date(), calendar: cal) + "T00:00:00" }
        func step(_ cls: String, _ seconds: Int, _ pct: Int, unit: String = "PercentOfFtp") -> [String: Any] {
            ["Type": "Step", "IntensityClass": cls, "Length": ["Unit": "Second", "Value": seconds], "IntensityTarget": ["Unit": unit, "Value": pct]]
        }
        let threshold: [[String: Any]] = [
            step("WarmUp", 600, 60),
            ["Type": "Repetition", "Length": ["Unit": "Repetition", "Value": 2],
             "Steps": [step("Active", 600, 100), step("Rest", 300, 55)]],
            step("CoolDown", 600, 70, unit: "PercentOfThresholdHr"),
        ]
        let openers: [String: Any] = ["structure": [
            ["type": "rampUp", "length": ["value": 1, "unit": "repetition"], "steps": [
                ["length": ["value": 300, "unit": "second"], "targets": [["minValue": 45, "maxValue": 60]], "intensityClass": "warmUp"],
                ["length": ["value": 300, "unit": "second"], "targets": [["minValue": 60, "maxValue": 75]], "intensityClass": "warmUp"]]],
            ["type": "repetition", "length": ["value": 3, "unit": "repetition"], "steps": [
                ["length": ["value": 60, "unit": "second"], "targets": [["minValue": 115, "maxValue": 125]], "intensityClass": "active"],
                ["length": ["value": 120, "unit": "second"], "targets": [["minValue": 50, "maxValue": 50]], "intensityClass": "rest"]]],
        ], "primaryIntensityMetric": "percentOfFtp", "primaryLengthMetric": "duration"]
        func string(_ o: Any) -> String { (try? JSONSerialization.data(withJSONObject: o)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        let list: [[String: Any]] = [
            ["Id": 3000000101, "WorkoutDay": day(1), "Title": "Openers", "WorkoutType": "Bike", "Completed": false, "Structure": string(openers)],
            ["Id": 3000000102, "WorkoutDay": day(3), "Title": "Threshold 2x10", "WorkoutType": "Bike", "Completed": false,
             "Description": "Coach: stay seated.", "Structure": string(threshold)],
            ["Id": 3000000103, "WorkoutDay": day(2), "Title": "Easy run", "WorkoutType": "Run", "Completed": false],
            ["Id": 3000000104, "WorkoutDay": day(4), "Title": "Long ride outside", "WorkoutType": "Bike", "Completed": false, "TotalTimePlanned": 3],
        ]
        return (try? JSONSerialization.data(withJSONObject: list)) ?? Data("[]".utf8)
    }
}
#endif
