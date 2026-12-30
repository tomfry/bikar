import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// TrainingPeaks, where many riders and their coaches plan training: Bikar uploads rides to it as FIT files and reads the
/// workouts planned on its calendar, as it does for intervals.icu (`IntervalsICU`).
///
/// TrainingPeaks' Partner API (github.com/TrainingPeaks/PartnersAPI/wiki) is for approved partners only: each app gets a
/// client ID and secret, a fixed set of scopes, and sandbox credentials before production ones. A rider signs in with
/// OAuth 2's authorization code flow; access tokens last minutes (`expires_in`, 600 s in the documentation's example) and
/// are refreshed with the refresh token. Both the code's exchange and refreshes need the app's secret, which no build of
/// Bikar carries: a sign-in helper on bikar.app holds it, as Strava's does. The helper also says which app, system and
/// redirect to use (`App.fromHelper`), and the status file says where it is (`helpers.trainingpeaks`): without one,
/// TrainingPeaks isn't offered.
///
/// This is the part that can be tested without a network: the requests, what the replies mean, and turning a planned
/// workout's structure into one of Bikar's. The network is a `Transport`: the app's is URLSession, tests hand in their own.
public enum TrainingPeaks {
    /// The scopes Bikar asks for, and only these (TrainingPeaks checks for unused ones before it issues production
    /// credentials): the rider's name, their calendar's workouts with their structure, and uploading ride files.
    public static let scopes = ["athlete:profile", "workouts:read", "file:write"]

    /// Workouts Bikar keeps from TrainingPeaks have IDs that start with this: `tp-<TrainingPeaks' workout ID>`.
    public static let workoutPrefix = "tp-"

    // MARK: Where it is

    /// TrainingPeaks' test system (its database copied from production every weekend) or the real one. Partners start
    /// on the sandbox; TrainingPeaks checks the integration there before it promotes the credentials to production.
    public enum Environment: String, Codable, Sendable, CaseIterable {
        case sandbox, production

        /// Sign-in and tokens.
        public var oauth: URL {
            URL(string: self == .sandbox ? "https://oauth.sandbox.trainingpeaks.com" : "https://oauth.trainingpeaks.com")!
        }
        /// The API.
        public var api: URL {
            URL(string: self == .sandbox ? "https://api.sandbox.trainingpeaks.com" : "https://api.trainingpeaks.com")!
        }

        /// The sign-in helper's word for it: empty (or "sandbox") is the sandbox, "production" the real one; anything
        /// else is a mistake (nil).
        public init?(setting: String?) {
            switch (setting ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "", "sandbox", "test", "uat": self = .sandbox
            case "production", "prod", "live": self = .production
            default: return nil
            }
        }
    }

    /// Bikar's partner app on TrainingPeaks, as its sign-in helper describes it (`GET` on the helper: `fromHelper`): its
    /// client ID, which system it's for, and the redirect registered with TrainingPeaks. Never its secret, which only the
    /// helper holds.
    public struct App: Codable, Equatable, Sendable, CustomStringConvertible {
        public let clientID: String
        public let environment: Environment
        /// Where TrainingPeaks sends the rider back with the sign-in code. It must be registered with TrainingPeaks as
        /// it is here. Bikar's own scheme by default; an https address must send the rider on to it (`callbackScheme`).
        public let redirectURI: String

        public static let defaultRedirect = "bikar://trainingpeaks"
        /// The scheme the sign-in sheet waits for, whatever the redirect: an https redirect page passes the code on to
        /// `bikar://trainingpeaks?code=…`.
        public static let callbackScheme = "bikar"

        /// Nil for an ID that can't be one (empty, spaces, over 200 characters) or a system that isn't one. A redirect
        /// that isn't an address with a scheme is Bikar's own.
        public init?(clientID: String?, environment: String?, redirectURI: String? = nil) {
            func clean(_ s: String?) -> String? {
                let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty, t.count <= 200, t.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else { return nil }
                return t
            }
            guard let id = clean(clientID), let env = Environment(setting: environment) else { return nil }
            self.clientID = id
            self.environment = env
            if let r = clean(redirectURI), let url = URL(string: r), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "bikar" {
                self.redirectURI = r
            } else {
                self.redirectURI = Self.defaultRedirect
            }
        }

        /// The helper's `GET` reply: `{"service": "trainingpeaks", "client_id", "environment", "redirect_uri", "scopes"}`.
        /// Bikar asks for its own scopes (`TrainingPeaks.scopes`) whatever the helper lists.
        public static func fromHelper(_ data: Data) throws -> App {
            struct Info: Decodable { let service: String?; let client_id: String?; let environment: String?; let redirect_uri: String? }
            guard let info = try? JSONDecoder().decode(Info.self, from: data), info.service == "trainingpeaks",
                  let app = App(clientID: info.client_id, environment: info.environment, redirectURI: info.redirect_uri) else {
                throw Failure.helper(tr("it sent something Bikar couldn't read.", comment: "TrainingPeaks: follows Bikar's TrainingPeaks sign-in: … (the sign-in helper's reply was wrong)."))
            }
            return app
        }

        public var description: String { "TrainingPeaks app \(clientID) (\(environment.rawValue))" }
    }

    // MARK: Signing in

    /// The page that asks the rider to let Bikar in: TrainingPeaks' Authorize, for the code flow.
    public static func authorizeURL(_ app: App) -> URL {
        var s = app.environment.oauth.absoluteString + "/OAuth/Authorize?"
        s += [("response_type", "code"), ("client_id", app.clientID), ("scope", scopes.joined(separator: " ")),
              ("redirect_uri", app.redirectURI)].map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
        return URL(string: s)!
    }

    /// What came back to the redirect: the sign-in code, or why there isn't one.
    public static func code(from callback: URL) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty { return code }
        if items.first(where: { $0.name == "error" })?.value == "access_denied" { throw Failure.declined }
        throw Failure.noCode
    }

    /// A sign-in code to exchange, or a refresh token to swap for a fresh access token.
    public enum Grant: Equatable, Sendable { case code(String), refresh(String) }

    /// What the sign-in helper is asked to do with a code or a refresh token. It adds the app's secret and asks
    /// TrainingPeaks' token endpoint (form-encoded, the code's exchange repeating the redirect, as TrainingPeaks' OAuth
    /// page sets out).
    public static func helperBody(_ grant: Grant) -> [String: String] {
        switch grant {
        case .code(let c): ["action": "code", "code": c]
        case .refresh(let t): ["action": "refresh", "refresh_token": t]
        }
    }

    /// A GET (no body: which app, system and redirect) or a JSON POST (a code or a refresh) to the sign-in helper.
    public static func helperRequest(_ url: URL, body: [String: String]?, userAgent: String = "Bikar") -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        return r
    }

    /// The helper's error replies (`{"from", "message"}`): `from` is "trainingpeaks" when TrainingPeaks refused the
    /// rider's code or token, "helper" for anything else.
    static func helperRefusal(_ data: Data) -> (from: String?, message: String?)? {
        guard let json = JSON.parse(data), case .object = json else { return nil }
        return (json["from"]?.string, json["message"]?.string)
    }

    /// A refresh that failed because the rider's sign-in is no longer good, so it should be forgotten: only
    /// TrainingPeaks' own refusal (400 or 401), never the helper's trouble or a web host's error page.
    public static func signInIsGone(status: Int, body: Data) -> Bool {
        (status == 400 || status == 401) && helperRefusal(body)?.from == "trainingpeaks"
    }

    /// What to tell the rider about a helper reply that wasn't a success.
    public static func helperFailure(status: Int, body: Data) -> Failure {
        let refused = helperRefusal(body)
        let message = String((refused?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        switch refused?.from {
        case "trainingpeaks": return .http(status, message)
        case "helper" where !message.isEmpty: return .helper(message)
        default: return .helperDown
        }
    }

    /// Takes Bikar off the rider's account: TrainingPeaks' deauthorize, with the access token.
    public static func deauthorizeRequest(app: App, accessToken: String, userAgent: String = "Bikar") -> URLRequest {
        var r = URLRequest(url: app.environment.oauth.appendingPathComponent("oauth/deauthorize"),
                           cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    /// A rider's sign-in: the tokens, which app and system issued them, and who they belong to.
    public struct Tokens: Codable, Sendable, Equatable, CustomStringConvertible {
        public var access: String
        public var refresh: String
        /// When the access token runs out, in seconds since 1970.
        public var expiresAt: Double
        public var scope: String?
        public var environment: Environment
        public var clientID: String
        public var athleteID: Int?
        public var athleteName: String?

        public init(access: String, refresh: String, expiresAt: Double, scope: String? = nil, environment: Environment,
                    clientID: String, athleteID: Int? = nil, athleteName: String? = nil) {
            self.access = access
            self.refresh = refresh
            self.expiresAt = expiresAt
            self.scope = scope
            self.environment = environment
            self.clientID = clientID
            self.athleteID = athleteID
            self.athleteName = athleteName
        }

        /// Refreshed a minute early, so no request goes out with a token about to run out.
        public func expiresSoon(now: Date = Date()) -> Bool { expiresAt - now.timeIntervalSince1970 < 60 }
        /// Good for this app: tokens from the sandbox don't work on production, or from another app's ID.
        public func belong(to app: App) -> Bool { environment == app.environment && clientID == app.clientID }
        /// Never the tokens themselves.
        public var description: String { "TrainingPeaks tokens (\(environment.rawValue), athlete \(athleteID.map(String.init) ?? "?"))" }
    }

    /// The token endpoint's reply as tokens. A refresh that comes without a new refresh token keeps the old one, and
    /// the athlete it belongs to.
    public static func tokens(from data: Data, app: App, previous: Tokens? = nil, now: Date = Date()) throws -> Tokens {
        struct Reply: Decodable { let access_token: String?; let refresh_token: String?; let expires_in: Double?; let scope: String? }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), let access = reply.access_token, !access.isEmpty,
              let refresh = reply.refresh_token ?? previous?.refresh, !refresh.isEmpty else { throw Failure.unreadable }
        let life = reply.expires_in.flatMap { $0.isFinite && $0 > 0 ? min($0, 86_400 * 30) : nil } ?? 600
        return Tokens(access: access, refresh: refresh, expiresAt: now.timeIntervalSince1970 + life, scope: reply.scope ?? previous?.scope,
                      environment: app.environment, clientID: app.clientID, athleteID: previous?.athleteID, athleteName: previous?.athleteName)
    }

    // MARK: Requests

    /// A request to the API, with the rider's access token. `path` starts with a slash (`/v1/athlete/profile`).
    public static func request(_ path: String, query: [(String, String)] = [], environment: Environment, accessToken: String,
                               userAgent: String = "Bikar", timeout: TimeInterval = 30) -> URLRequest {
        var s = environment.api.absoluteString + path
        if !query.isEmpty { s += "?" + query.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&") }
        return request(URL(string: s)!, accessToken: accessToken, userAgent: userAgent, timeout: timeout)
    }

    static func request(_ url: URL, accessToken: String, userAgent: String, timeout: TimeInterval = 30) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        // "[Name of your application or client_identifier]/[version number]", as the API's home page asks.
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    /// The rider's profile: the check that the sign-in worked, and the name to show.
    public static func profileRequest(environment: Environment, accessToken: String, userAgent: String = "Bikar") -> URLRequest {
        request("/v1/athlete/profile", environment: environment, accessToken: accessToken, userAgent: userAgent)
    }

    /// The workouts on the rider's calendar from `first` to `last` (local days, both included; at most 45 days apart),
    /// with their descriptions and, where a coach or plan built one, their structure.
    public static func workoutsRequest(first: String, last: String, environment: Environment, accessToken: String,
                                       userAgent: String = "Bikar") -> URLRequest {
        request("/v2/workouts/\(first)/\(last)", query: [("includeDescription", "true")], environment: environment,
                accessToken: accessToken, userAgent: userAgent)
    }

    /// A ride, as a FIT file, uploaded as a new workout (`POST /v3/file`, which TrainingPeaks reads in its own time).
    /// The FIT file marks it a virtual ride, so its GPS track doesn't decide the day; `start` does, with its time zone.
    /// `plannedWorkout` is the calendar's workout the ride was, so the ride completes it rather than sitting beside it.
    public static func uploadRequest(fit: Data, fileName: String, title: String, comment: String, start: Date?,
                                     plannedWorkout: Int64?, environment: Environment, accessToken: String,
                                     userAgent: String = "Bikar", timeZone: TimeZone = .current) -> URLRequest {
        var r = request("/v3/file", environment: environment, accessToken: accessToken, userAgent: userAgent, timeout: 90)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = uploadBody(fit: fit, fileName: fileName, title: title, comment: comment, start: start,
                                plannedWorkout: plannedWorkout, timeZone: timeZone)
        return r
    }

    /// The upload's JSON: the file in base64 and what TrainingPeaks shows with it ("Uploaded Workout File Data").
    public static func uploadBody(fit: Data, fileName: String, title: String, comment: String, start: Date?,
                                  plannedWorkout: Int64?, timeZone: TimeZone = .current) -> Data {
        var body: [String: Any] = [
            "UploadClient": "Bikar",
            "Filename": safeFileName(fileName),
            "Data": fit.base64EncodedString(),
            "Title": String(title.prefix(500)),
            "Comment": comment,
            "Type": "Bike",
        ]
        if let start {
            body["WorkoutDay"] = stamp(start, timeZone: timeZone, time: false)
            body["StartTime"] = stamp(start, timeZone: timeZone, time: true)
        }
        if let plannedWorkout { body["WorkoutId"] = plannedWorkout }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// A file name TrainingPeaks takes: letters, digits, `-` and `_` before a single `.fit` (it refuses `/ \ ? % * : | "
    /// < > .` and spaces in the name).
    public static func safeFileName(_ name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        let kept = String(base.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "-" })
        let tidy = kept.split(separator: "-", omittingEmptySubsequences: true).joined(separator: "-")
        return (tidy.isEmpty ? "bikar-ride" : String(tidy.prefix(80))) + ".fit"
    }

    /// "2026-11-15" (a day) or "2026-11-15T07:30:05+01:00" (a moment), in `timeZone`.
    static func stamp(_ date: Date, timeZone: TimeZone, time: Bool) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let day = String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
        guard time else { return day }
        let offset = timeZone.secondsFromGMT(for: date) / 60
        return day + String(format: "T%02d:%02d:%02d%@%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0,
                            offset < 0 ? "-" : "+", abs(offset) / 60, abs(offset) % 60)
    }

    /// Where to ask how an upload is going: the `Location` TrainingPeaks gave, if it's on the API's own host (the
    /// rider's token goes nowhere else).
    public static func statusURL(_ location: String?, environment: Environment) -> URL? {
        guard let location = location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty,
              let url = URL(string: location, relativeTo: environment.api)?.absoluteURL,
              url.scheme == "https", url.host?.lowercased() == environment.api.host, url.user == nil, url.port == nil,
              url.path.hasPrefix("/v3/status/"), !url.path.contains("..") else { return nil }
        return url
    }

    /// A local day as the API writes it: "2026-11-18".
    public static func day(_ date: Date, calendar: Calendar = .current) -> String { IntervalsICU.day(date, calendar: calendar) }

    /// Percent-encoding for a query or a form: everything but letters, digits and `-._~`.
    static func encode(_ s: String) -> String { IntervalsICU.encode(s) }

    // MARK: Replies

    /// JSON as it comes, for the replies whose shape varies: a workout's structure is a JSON string in the documented
    /// replies and an object in TrainingPeaks' own builder, and its keys are capitalised in one and not the other.
    public indirect enum JSON: Decodable, Sendable, Equatable {
        case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let b = try? c.decode(Bool.self) { self = .bool(b) }
            else if let n = try? c.decode(Double.self) { self = .number(n) }
            else if let s = try? c.decode(String.self) { self = .string(s) }
            else if let a = try? c.decode([JSON].self) { self = .array(a) }
            else { self = .object(try c.decode([String: JSON].self)) }
        }

        public static func parse(_ data: Data) -> JSON? { try? JSONDecoder().decode(JSON.self, from: data) }

        /// A member, whatever the case of its key (`Steps` or `steps`).
        public subscript(_ key: String) -> JSON? {
            guard case .object(let o) = self else { return nil }
            if let v = o[key] { return v }
            let k = key.lowercased()
            return o.first { $0.key.lowercased() == k }?.value
        }

        public var string: String? { if case .string(let s) = self { s } else { nil } }
        public var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
        public var array: [JSON]? { if case .array(let a) = self { a } else { nil } }
        /// A number, finite and within reason, written as one or as text.
        public var number: Double? {
            let d: Double?
            switch self {
            case .number(let n): d = n
            case .string(let s): d = Double(s.trimmingCharacters(in: .whitespaces))
            default: d = nil
            }
            guard let d, d.isFinite, abs(d) <= 1e9 else { return nil }
            return d
        }
        /// A whole-number ID (TrainingPeaks' workout IDs are 64-bit).
        public var id: Int64? {
            if case .string(let s) = self { return Int64(s.trimmingCharacters(in: .whitespaces)) }
            guard case .number(let n) = self, n.isFinite, n == n.rounded(), abs(n) < 9e15 else { return nil }
            return Int64(n)
        }
        /// Itself, or the JSON inside it when it's a string of JSON.
        var unwrapped: JSON {
            if case .string(let s) = self, let inner = JSON.parse(Data(s.utf8)) { return inner }
            return self
        }
    }

    /// The rider's profile: only what Bikar uses.
    public struct Athlete: Sendable, Equatable {
        public let id: Int?
        public let name: String?

        public init(id: Int?, name: String?) { self.id = id; self.name = name }

        public init?(_ json: JSON) {
            guard case .object = json else { return nil }
            id = json["Id"]?.id.flatMap { Int(exactly: $0) }
            let parts = [json["FirstName"]?.string, json["LastName"]?.string]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            name = parts.isEmpty ? nil : parts.joined(separator: " ")
        }
    }

    /// A workout on the rider's calendar ("Workout Object"), planned or done: only what Bikar uses.
    public struct CalendarWorkout: Sendable, Equatable {
        public let id: Int64
        public let day: String
        public let title: String?
        public let type: String?
        public let completed: Bool
        public let description: String?
        /// Its steps, if it has any (`Workout Structure Object`).
        public let structure: JSON?

        public init(id: Int64, day: String, title: String?, type: String? = "Bike", completed: Bool = false,
                    description: String? = nil, structure: JSON? = nil) {
            self.id = id
            self.day = day
            self.title = title
            self.type = type
            self.completed = completed
            self.description = description
            self.structure = structure
        }

        public init?(_ json: JSON) {
            guard let id = json["Id"]?.id else { return nil }
            self.id = id
            day = String((json["WorkoutDay"]?.string ?? "").prefix(10))
            title = json["Title"]?.string
            type = json["WorkoutType"]?.string
            // Done if it says so, or if it has time ridden: the Workout Object page's own example is a ride with its
            // power and heart rate that says `Completed: false`. A planned workout's time is `TotalTimePlanned`.
            completed = json["Completed"]?.bool == true || (json["TotalTime"]?.number ?? 0) > 0
            description = json["Description"]?.string
            let s = json["Structure"]?.unwrapped
            structure = (s == nil || s == .null || s == .string("")) ? nil : s
        }

        /// A bike workout still to ride (not a run or a swim, and not one already done).
        public var isPlannedRide: Bool {
            guard !completed else { return false }
            let t = (type ?? "").trimmingCharacters(in: .whitespaces).lowercased()
            return t == "bike" || t == "mtb"
        }
    }

    /// How an upload went: the workout TrainingPeaks made of it, if it said; `duplicate` when it had the file already.
    public struct Uploaded: Sendable, Equatable {
        public var workoutID: Int64?
        public var duplicate: Bool
        public init(workoutID: Int64?, duplicate: Bool = false) { self.workoutID = workoutID; self.duplicate = duplicate }
    }

    /// An upload's progress ("FileStatus").
    public struct FileStatus: Sendable, Equatable {
        public let completed: Bool
        public let status: String
        public let workoutIDs: [Int64]

        public init?(_ json: JSON) {
            guard case .object = json, let done = json["Completed"]?.bool else { return nil }
            completed = done
            status = json["Status"]?.string ?? ""
            workoutIDs = json["WorkoutIds"]?.array?.compactMap(\.id) ?? []
        }

        public var succeeded: Bool { !workoutIDs.isEmpty || status.lowercased().hasPrefix("success") }
        public var isDuplicate: Bool { status.lowercased().contains("duplicate") || status.lowercased().contains("already") }
    }

    // MARK: Structured workouts

    /// A workout's structure as Bikar's steps, and how many of its steps couldn't be ridden.
    public struct Conversion: Sendable, Equatable {
        public var steps: [WorkoutStep]
        /// Steps (as written: a repeated step counts once) with a target Bikar can't hold in ERG: heart rate, pace, RPE
        /// or none, or a distance rather than a time.
        public var unread: Int
    }

    /// Turns a structure into steps. It reads TrainingPeaks' documented form (`Type` `Step` or `Repetition`,
    /// `Length` in seconds or repetitions, `IntensityTarget` with its `Unit`) and the form its own workout builder writes
    /// (lower-case keys, a `targets` list whose unit is the structure's `primaryIntensityMetric`, `rampUp` and
    /// `rampDown` blocks). Targets are a share of FTP (`PercentOfFtp`, 90 for 90%) or watts. A target given as a range
    /// is ridden at its middle (TrainingPeaks' `Value`), except in a ramp, which runs from one end to the other.
    public static func convert(structure: JSON, ftp: Double) -> Conversion {
        let top = structure.unwrapped
        let blocks = top.array ?? top["Structure"]?.unwrapped.array ?? []
        var reader = StructureReader(ftp: ftp, metric: top["PrimaryIntensityMetric"]?.string)
        for b in blocks { reader.block(b, ramp: nil) }
        return Conversion(steps: reader.steps, unread: reader.unread)
    }

    private struct StructureReader {
        enum Ramp { case up, down }

        let ftp: Double
        let metric: String?
        var steps: [WorkoutStep] = []
        var unread = 0
        var set = 0

        init(ftp: Double, metric: String?, set: Int = 0) {
            self.ftp = ftp
            self.metric = metric
            self.set = set
        }

        /// A block: a step of its own, or steps repeated (a set), or a ramp's steps.
        mutating func block(_ node: JSON, ramp inherited: Ramp?) {
            let type = (node["Type"]?.string ?? "step").lowercased()
            let ramp: Ramp? = type == "rampup" ? .up : (type == "rampdown" ? .down : inherited)
            guard let children = node["Steps"]?.array, !children.isEmpty else { leaf(node, ramp: ramp); return }
            let reps = repetitions(node["Length"])
            let isSet = type == "repetition"
            if isSet { set += 1 }
            let mine = set
            var inner = StructureReader(ftp: ftp, metric: metric, set: set)
            for c in children { inner.block(c, ramp: ramp) }
            set = inner.set
            unread += inner.unread
            for _ in 0..<reps {
                steps += inner.steps.map { s in
                    var s = s
                    if isSet && s.role == .work { s.set = mine }
                    return s
                }
            }
        }

        /// How many times a block repeats: its length in repetitions (1 to 100), or once.
        private func repetitions(_ length: JSON?) -> Int {
            guard let length, (length["Unit"]?.string ?? "").lowercased().hasPrefix("repetition"),
                  let n = length["Value"]?.number, n >= 1 else { return 1 }
            return min(Int(n.rounded()), 100)
        }

        private mutating func leaf(_ node: JSON, ramp: Ramp?) {
            guard let seconds = duration(node["Length"]), let target = power(node) else { unread += 1; return }
            let (from, to): (Double, Double) = switch ramp {
            case .up: (target.low, target.high)
            case .down: (target.high, target.low)
            case nil: (target.mid, target.mid)
            }
            let cadence = cadence(node)
            let top = max(from, to)
            switch (node["IntensityClass"]?.string ?? "").lowercased() {
            case "warmup":
                steps.append(WorkoutStep(role: .warmup, seconds: seconds, from: from, to: to, cadence: cadence, label: "Warm up"))
            case "cooldown":
                steps.append(WorkoutStep(role: .cooldown, seconds: seconds, from: from, to: to, cadence: cadence, label: "Cool down"))
            case "rest", "recovery":
                steps.append(WorkoutStep(role: .rest, seconds: seconds, from: from, to: to, cadence: cadence, label: "Easy"))
            default:
                // An effort when it's hard enough to count as one, as `WorkoutImport` reads a `.zwo` block.
                if top >= 0.88 && seconds <= 3600 {
                    steps.append(WorkoutStep(role: .work, seconds: seconds, from: from, to: to, cue: .effort, cadence: cadence,
                                             label: Workout.zoneLabel(top)))
                } else {
                    steps.append(WorkoutStep(role: top < 0.6 ? .rest : .steady, seconds: seconds, from: from, to: to,
                                             cadence: cadence, label: top < 0.6 ? "Easy" : Workout.zoneLabel(top)))
                }
            }
        }

        /// A step's length in seconds, if it's a time (a distance can't be ridden in ERG).
        private func duration(_ length: JSON?) -> Double? {
            guard let length, let v = length["Value"]?.number, v > 0 else { return nil }
            let unit = (length["Unit"]?.string ?? "").lowercased()
            let seconds: Double
            switch unit {
            case "second", "seconds", "sec", "s": seconds = v
            case "minute", "minutes", "min": seconds = v * 60
            case "hour", "hours", "h": seconds = v * 3600
            default: return nil
            }
            return seconds <= 6 * 3600 ? seconds : nil
        }

        /// The step's power target as fractions of FTP: its low end, high end and middle.
        private func power(_ node: JSON) -> (low: Double, high: Double, mid: Double)? {
            var candidates: [JSON] = []
            if let t = node["IntensityTarget"] { candidates.append(t) }
            candidates += node["Targets"]?.array ?? []
            guard let target = candidates.first(where: { !Self.isCadence($0["Unit"]?.string) }) else { return nil }
            let unit = (target["Unit"]?.string ?? metric ?? "").lowercased()
            let scale: (Double) -> Double
            switch unit {
            // "Percentages are decimals": 90 or 92.5 for 92.5%. A fraction (0.9) is read as one too.
            case "percentofftp": scale = { $0 > 5 ? $0 / 100 : $0 }
            case "watt", "watts", "power", "absolutepower": guard ftp > 0 else { return nil }; scale = { $0 / ftp }
            default: return nil
            }
            let value = target["Value"]?.number, lo = target["MinValue"]?.number, hi = target["MaxValue"]?.number
            guard let low = lo ?? value ?? hi, let high = hi ?? value ?? lo else { return nil }
            let mid = value ?? (low + high) / 2
            let out = (low: scale(min(low, high)), high: scale(max(low, high)), mid: scale(mid))
            guard out.low > 0, out.high > 0, out.mid > 0, out.high < 10 else { return nil }
            return out
        }

        /// The step's cadence, if it asks for one: the middle of its range.
        private func cadence(_ node: JSON) -> Int? {
            var candidates: [JSON] = []
            if let t = node["CadenceTarget"] { candidates.append(t) }
            candidates += (node["Targets"]?.array ?? []).filter { Self.isCadence($0["Unit"]?.string) }
            guard let t = candidates.first else { return nil }
            let value = t["Value"]?.number, lo = t["MinValue"]?.number, hi = t["MaxValue"]?.number
            guard let rpm = value ?? (lo.flatMap { l in hi.map { (l + $0) / 2 } } ?? lo ?? hi), (20...200).contains(rpm) else { return nil }
            return Int(rpm.rounded())
        }

        static func isCadence(_ unit: String?) -> Bool {
            let u = (unit ?? "").lowercased()
            return u == "rpm" || u.contains("cadence") || u.contains("perminute")
        }
    }

    /// A workout planned on the rider's calendar, as one of Bikar's.
    public struct Planned: Sendable, Identifiable, Equatable {
        public let workoutID: Int64
        /// The local day it's planned for: "2026-11-18".
        public let day: String
        public let workout: Workout
        /// Its steps Bikar couldn't ride, left out (`Conversion.unread`).
        public let unreadSteps: Int
        public var id: Int64 { workoutID }
    }

    /// The Bikar workout a calendar workout plans, from its structure. Its ID comes from TrainingPeaks' (`tp-<id>`), so
    /// fetching the calendar again replaces it rather than adding another. Throws `WorkoutImport.Failure.empty` when
    /// nothing in it can be ridden (no structure, or heart-rate targets only).
    public static func planned(_ w: CalendarWorkout, ftp: Double) throws -> Planned {
        guard let structure = w.structure else { throw WorkoutImport.Failure.empty }
        let read = convert(structure: structure, ftp: ftp)
        let steps = WorkoutImport.tidy(read.steps)
        guard !steps.isEmpty else { throw WorkoutImport.Failure.empty }
        guard steps.reduce(0, { $0 + $1.seconds }) <= 6 * 3600 else { throw WorkoutImport.Failure.tooLong }
        let title = (w.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        let note = (w.description?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : String($0.prefix(400)) }
        let workout = Workout(id: workoutPrefix + String(w.id), name: String((title ?? "TrainingPeaks \(w.day)").prefix(60)), focus: .mixed,
                              summary: "", steps: Workout.numbered(steps), origin: .imported, note: note)
        return Planned(workoutID: w.id, day: w.day, workout: workout.described(), unreadSteps: read.unread)
    }

    /// The TrainingPeaks workout a Bikar workout came from (`tp-123` → 123), if it did.
    public static func calendarID(of workoutID: String?) -> Int64? {
        guard let workoutID, workoutID.hasPrefix(workoutPrefix) else { return nil }
        return Int64(workoutID.dropFirst(workoutPrefix.count))
    }

    // MARK: Failures

    public enum Failure: Error, Equatable, LocalizedError, Sendable {
        case notAvailable, notConnected, declined, noCode, signedOut, offline, http(Int, String), unreadable, upload(String)
        /// Bikar's sign-in helper had trouble (its message), or couldn't be reached or read.
        case helper(String), helperDown

        public var errorDescription: String? {
            switch self {
            case .notAvailable:
                tr("TrainingPeaks isn't available in Bikar yet.",
                   comment: "TrainingPeaks: error while Bikar can't connect to TrainingPeaks (no sign-in helper).")
            case .notConnected:
                tr("Connect TrainingPeaks first.", comment: "TrainingPeaks: error when something needs a sign-in and there isn't one.")
            case .declined:
                tr("You didn't allow Bikar on TrainingPeaks.", comment: "TrainingPeaks: error when the rider says no on TrainingPeaks' sign-in page.")
            case .noCode:
                tr("TrainingPeaks didn't send a sign-in code. Try connecting again.",
                   comment: "TrainingPeaks: error when the sign-in page comes back without a code.")
            case .signedOut:
                tr("Your TrainingPeaks sign-in has expired. Connect TrainingPeaks again in Settings.",
                   comment: "TrainingPeaks: error when the sign-in can't be refreshed (the rider took Bikar off their account).")
            case .offline:
                tr("Bikar couldn't reach TrainingPeaks. Check your connection and try again.",
                   comment: "TrainingPeaks: error when the network fails.")
            case .http(let code, let why):
                why.isEmpty
                    ? tr("TrainingPeaks said \(code).", comment: "TrainingPeaks: error with only an HTTP status. %lld is the status code (e.g. 500).")
                    : tr("TrainingPeaks said \(code): \(why)", comment: "TrainingPeaks: error from the site. %1$lld is the HTTP status code, %2$@ the site's own message (in English).")
            case .unreadable:
                tr("TrainingPeaks sent something Bikar couldn't read. Try again shortly.",
                   comment: "TrainingPeaks: error when the reply can't be read.")
            case .upload(let why):
                tr("TrainingPeaks couldn't read the ride: \(why)",
                   comment: "TrainingPeaks: error when it refuses an uploaded ride file. %@ is TrainingPeaks' own message (in English).")
            case .helper(let why):
                tr("Bikar's TrainingPeaks sign-in: \(why)",
                   comment: "TrainingPeaks: error from Bikar's sign-in helper on bikar.app. %@ says what went wrong (in English, or a phrase in your language starting in lower case).")
            case .helperDown:
                tr("Bikar's TrainingPeaks sign-in isn't answering. Check your connection and try again shortly.",
                   comment: "TrainingPeaks: error when Bikar's sign-in helper on bikar.app can't be reached or sent something wrong.")
            }
        }
    }

    /// What a reply that wasn't a success means. Its message is shown as TrainingPeaks wrote it (an OAuth
    /// `error_description`, a `Message`, or the start of the text), never the request.
    public static func failure(status: Int, body: Data) -> Failure {
        let json = JSON.parse(body)
        var text = json?["error_description"]?.string ?? json?["Message"]?.string ?? json?["error"]?.string
        if text == nil, let errors = json?.array ?? json?["Errors"]?.array {
            text = errors.compactMap { $0.string ?? $0["Message"]?.string }.joined(separator: " ")
        }
        if text == nil, json == nil, body.first != UInt8(ascii: "<") {
            text = String(data: body.prefix(200), encoding: .utf8)
        }
        return .http(status, String((text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)))
    }

    // MARK: Talking to it

    /// Sends a request and gives back the body, the status and the reply's headers.
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int, [String: String])

    /// The API, for a signed-in rider. `token` gives an access token that's good now; asked with `true`, a new one
    /// (after TrainingPeaks said the last had run out). The service behind it keeps the tokens and refreshes them.
    public struct Client: Sendable {
        public var environment: Environment
        public var transport: Transport
        public var token: @Sendable (_ fresh: Bool) async throws -> String
        public var userAgent: String
        /// Waits between asking how an upload is going (tests don't).
        public var pause: @Sendable (Double) async throws -> Void

        public init(environment: Environment, userAgent: String = "Bikar", transport: @escaping Transport,
                    token: @escaping @Sendable (_ fresh: Bool) async throws -> String,
                    pause: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
            self.environment = environment
            self.userAgent = userAgent
            self.transport = transport
            self.token = token
            self.pause = pause
        }

        /// The rider's profile.
        public func athlete() async throws -> Athlete {
            let (data, _, _) = try await send { TrainingPeaks.profileRequest(environment: environment, accessToken: $0, userAgent: userAgent) }
            guard let json = JSON.parse(data), let a = Athlete(json) else { throw Failure.unreadable }
            return a
        }

        /// The bike workouts planned from `first` to `last` (local days, both included), in date order; how many
        /// couldn't be read as a workout (no structure, or heart-rate or pace targets only); and how many steps of
        /// those kept were left out.
        public func planned(first: String, last: String, ftp: Double) async throws -> (workouts: [Planned], skipped: Int, unreadSteps: Int) {
            let (data, _, _) = try await send {
                TrainingPeaks.workoutsRequest(first: first, last: last, environment: environment, accessToken: $0, userAgent: userAgent)
            }
            guard let list = JSON.parse(data)?.array else { throw Failure.unreadable }
            var out: [Planned] = [], skipped = 0, unread = 0
            for w in list.compactMap(CalendarWorkout.init) where w.isPlannedRide {
                guard let p = try? TrainingPeaks.planned(w, ftp: ftp) else { skipped += 1; continue }
                out.append(p)
                unread += p.unreadSteps
            }
            return (out.sorted { ($0.day, $0.workoutID) < ($1.day, $1.workoutID) }, skipped, unread)
        }

        /// Uploads a FIT file, then asks how it went until TrainingPeaks has read it (about half a minute at most;
        /// after that the ride is on its way, and shows up when TrainingPeaks gets to it).
        public func upload(fit: Data, fileName: String, title: String, comment: String, start: Date?,
                           plannedWorkout: Int64?) async throws -> Uploaded {
            let (data, status, headers) = try await send(allowing: [422]) {
                TrainingPeaks.uploadRequest(fit: fit, fileName: fileName, title: title, comment: comment, start: start,
                                            plannedWorkout: plannedWorkout, environment: environment, accessToken: $0, userAgent: userAgent)
            }
            // "The uploaded file has already been uploaded to the athlete's account": an earlier try got there.
            if status == 422 { return Uploaded(workoutID: nil, duplicate: true) }
            if let s = JSON.parse(data).flatMap(FileStatus.init), s.completed { return try Self.outcome(s) }
            let location = headers.first { $0.key.lowercased() == "location" }?.value
            guard let url = TrainingPeaks.statusURL(location, environment: environment) else { return Uploaded(workoutID: nil) }
            for attempt in 0..<10 {
                try await pause(attempt == 0 ? 2 : 3)
                // A dropped connection or a hiccup while asking isn't a failed upload: ask again.
                guard let (d, _, _) = try? await send({ TrainingPeaks.request(url, accessToken: $0, userAgent: userAgent) }),
                      let s = JSON.parse(d).flatMap(FileStatus.init) else { continue }
                if s.completed { return try Self.outcome(s) }
            }
            return Uploaded(workoutID: nil)
        }

        private static func outcome(_ s: FileStatus) throws -> Uploaded {
            if s.succeeded { return Uploaded(workoutID: s.workoutIDs.first) }
            if s.isDuplicate { return Uploaded(workoutID: nil, duplicate: true) }
            throw Failure.upload(String(s.status.prefix(200)))
        }

        /// Sends a request made with a good token; if TrainingPeaks says the token has run out, once more with a new one.
        private func send(allowing extra: Set<Int> = [], _ make: (String) -> URLRequest) async throws -> (Data, Int, [String: String]) {
            var reply = try await attempt(make(try await token(false)))
            if reply.1 == 401 {
                reply = try await attempt(make(try await token(true)))
                if reply.1 == 401 { throw Failure.signedOut }
            }
            guard (200...299).contains(reply.1) || extra.contains(reply.1) else { throw TrainingPeaks.failure(status: reply.1, body: reply.0) }
            return reply
        }

        private func attempt(_ r: URLRequest) async throws -> (Data, Int, [String: String]) {
            do {
                return try await transport(r)
            } catch {
                throw Failure.offline
            }
        }
    }
}
