import Foundation
import Observation
import BikarCore

/// Uploads rides to Strava.
///
/// Signing in needs a Strava API app's secret as well as the rider's approval. Bikar's own Strava app keeps its secret
/// in Bikar's sign-in helper on bikar.app, never in the app: the app opens Strava's sign-in page, hands the one-time
/// code to the helper, and gets the rider's tokens back. Refreshes and Disconnect go through the helper too. Rides
/// don't: the app uploads them to Strava itself.
///
/// The helper's address comes from bikar.app's status file (`helpers.strava`), so it can move without an app update,
/// but only within bikar.app's own functions (`helperPrefix`: see `helperAddress` for why). Until the file says
/// otherwise, it's `defaultHelper`.
///
/// A rider can instead use a Strava API app of their own (strava.com/settings/api, Authorization Callback Domain
/// `localhost`). That talks to Strava directly, with its secret kept in the Keychain on their device.
@MainActor @Observable
public final class StravaService {
    /// A rider's own Strava API app.
    public struct App: Equatable, Sendable { let id: String; let secret: String }

    /// Where sign-ins, refreshes and Disconnect go: straight to Strava with the rider's own app, or through the helper.
    enum Route: Equatable, Sendable { case own(App), helper(URL) }

    /// A sign-in code to exchange, or a refresh token to swap for a fresh access token.
    enum Grant: Equatable, Sendable { case code(String), refresh(String) }

    struct Tokens: Codable, Sendable {
        var access: String
        var refresh: String
        var expiresAt: Double
        var athlete: String?
        /// The Strava app that issued them (tokens only refresh with it). Nil for sign-ins from before it was kept.
        var clientID: String?
        /// Issued through Bikar's helper rather than the rider's own app. Nil for sign-ins from before it was kept.
        var viaHelper: Bool?
    }

    enum Failure: LocalizedError {
        case notConfigured, notConnected, http(Int, String), uploadError(String), timedOut, helper(String), full
        var errorDescription: String? {
            switch self {
            case .notConfigured: tr("Add your Strava Client ID and Secret first.")
            case .notConnected: tr("Connect Strava first.")
            case .http(let code, let body): tr("Strava said \(code): \(body)", comment: "An error from Strava: %1$lld is the HTTP status, %2$@ Strava's own message (in English).")
            case .uploadError(let e): e
            case .timedOut: tr("Strava is still processing the ride. It should appear shortly.")
            case .helper(let why): tr("Bikar's Strava sign-in: \(why)", comment: "Strava: %@ says what went wrong with Bikar's sign-in helper.")
            case .full: tr("Bikar's places on Strava are full for now. You can still put a ride on Strava: tap .FIT under Export ride on its results, then upload the file at strava.com/upload.", comment: "Strava: every place Strava gives Bikar is taken. 'Export ride' and .FIT are on a ride's results.")
            }
        }
    }

    public nonisolated static let callbackScheme = "bikar"
    nonisolated static let redirectURI = "bikar://localhost"

    /// Bikar's helper, until the status file names another.
    nonisolated static let defaultHelper = URL(string: "https://www.bikar.app/hs/serverless/bikar-strava")!
    enum Keys { static let helper = "bikar.strava.helper" }

    private(set) var tokens: Tokens?
    public var isConnected: Bool { tokens != nil }
    public var athleteName: String? { tokens?.athlete }

    /// Where Bikar's helper is: the address the status file gave last, or the default.
    private(set) var helper: URL
    private let defaults: UserDefaults
    /// Sends a request and gives back the body and the status (a stand-in for Strava in the tests).
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
    @ObservationIgnored private let transport: Transport
    @ObservationIgnored private let uploads: PendingUploads
    /// The sign-in that's open on Strava's page: which app it's for, where its code goes, and the random `state` its
    /// callback must bring back, so another sign-in's code is never taken for it.
    @ObservationIgnored private var pending: (clientID: String, route: Route, state: String)?

    /// The rider's own API app, saved in the Keychain. It wins over Bikar's for a new sign-in; existing tokens
    /// refresh with whichever app issued them.
    public var clientID: String {
        get { _ = clientIDVersion; return Keychain.get(Keychain.Key.stravaClientID) ?? "" }
        set { Keychain.set(newValue.trimmingCharacters(in: .whitespaces), Keychain.Key.stravaClientID); clientIDVersion += 1 }
    }
    public var clientSecret: String {
        get { _ = clientIDVersion; return Keychain.get(Keychain.Key.stravaSecret) ?? "" }
        set { Keychain.set(newValue.trimmingCharacters(in: .whitespaces), Keychain.Key.stravaSecret); clientIDVersion += 1 }
    }
    private var clientIDVersion = 0
    public var usesOwnApp: Bool { _ = clientIDVersion; return !clientID.isEmpty && !clientSecret.isEmpty }
    /// The rider's own app, if they've set one up.
    var ownApp: App? { usesOwnApp ? App(id: clientID, secret: clientSecret) : nil }

    /// Forgets the rider's own API app, so Bikar's is used from the next sign-in.
    public func forgetOwnApp() {
        Keychain.set(nil, Keychain.Key.stravaClientID)
        Keychain.set(nil, Keychain.Key.stravaSecret)
        clientIDVersion += 1
    }

    init(defaults: UserDefaults = .standard, transport: Transport? = nil, uploads: PendingUploads? = nil) {
        self.defaults = defaults
        self.transport = transport ?? { request in
            let (data, response) = try await Self.session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        self.uploads = uploads ?? .shared
        helper = Self.helperAddress(defaults.string(forKey: Keys.helper)) ?? Self.defaultHelper
        if let json = Keychain.get(Keychain.Key.stravaTokens), let data = json.data(using: .utf8) {
            tokens = try? JSONDecoder().decode(Tokens.self, from: data)
        }
    }

    // MARK: The helper's address

    /// The status file's address for the helper (nil when it gives none: the default). It's kept for next launch,
    /// so a move holds even before the file is read again.
    func useHelper(_ url: URL?) {
        if let url, Self.helperAddress(url.absoluteString) == nil {
            print("[strava] refused sign-in helper \(url.absoluteString): only \(Self.helperPrefix) is accepted")
        }
        let next = Self.helperAddress(url?.absoluteString) ?? Self.defaultHelper
        guard next != helper else { return }
        helper = next
        if next == Self.defaultHelper { defaults.removeObject(forKey: Keys.helper) } else { defaults.set(next.absoluteString, forKey: Keys.helper) }
        print("[strava] sign-in helper: \(next.absoluteString)")
    }

    /// Where Bikar's sign-in helpers live: HubSpot serverless functions on bikar.app.
    nonisolated static let helperPrefix = "https://www.bikar.app/hs/serverless/"

    /// A helper address the app will use, or nil: only one under `helperPrefix`.
    ///
    /// Why so strict: the helper is handed the code from Strava's sign-in page, and afterwards every refresh token, and
    /// either is enough to act on a rider's Strava account. Its address comes from the status file, which isn't signed,
    /// so a file changed by anyone who got at it (or an address saved from one) could otherwise send riders' tokens
    /// to any host. The helper can still move without an app update, as long as it stays on bikar.app; anything else
    /// is refused (with a line in the log), and the built-in address is used instead.
    nonisolated static func helperAddress(_ s: String?) -> URL? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), let url = URL(string: s),
              url.scheme?.lowercased() == "https", url.host?.lowercased() == "www.bikar.app", url.port == nil, url.user == nil,
              url.password == nil, url.absoluteString.hasPrefix(helperPrefix), !url.path.contains("..") else { return nil }
        return url
    }

    /// Where the refresh and Disconnect for these tokens go: the rider's own app if it issued them, else the helper.
    func route(for t: Tokens) -> Route {
        if let own = ownApp, t.viaHelper != true, t.clientID == nil || t.clientID == own.id { return .own(own) }
        return .helper(helper)
    }

    // MARK: Auth

    /// The page to open in a web authentication session: Strava's sign-in for the rider's own app, or else Bikar's,
    /// whose id comes from the helper.
    public func authorizeURL() async throws -> URL {
        let id: String, route: Route
        if let own = ownApp {
            (id, route) = (own.id, .own(own))
        } else {
            (id, route) = (try await sharedClientID(), .helper(helper))
        }
        let state = Self.newState()
        pending = (id, route, state)
        return Self.authorizeURL(clientID: id, state: state)
    }

    /// 128 random bits, for a sign-in's `state`.
    nonisolated static func newState() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "") + String(UInt32.random(in: 0 ... .max), radix: 16) }

    /// Whether a sign-in's callback is the one asked for: it brings back `state`, to the redirect's own host (a redirect
    /// that's a web page sends the rider on to Bikar itself, so then there's only the `state`).
    nonisolated static func isReply(_ callback: URL, to redirect: String, state: String) -> Bool {
        guard let c = URLComponents(url: callback, resolvingAgainstBaseURL: false), let r = URLComponents(string: redirect) else { return false }
        return (r.scheme?.lowercased() != callbackScheme || c.host?.lowercased() == r.host?.lowercased())
            && c.scheme?.lowercased() == callbackScheme && c.queryItems?.filter { $0.name == "state" }.map(\.value) == [state]
    }

    public nonisolated static func authorizeURL(clientID: String, state: String) -> URL {
        var c = URLComponents(string: "https://www.strava.com/oauth/mobile/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "approval_prompt", value: "auto"),
            .init(name: "scope", value: "activity:write,read"),
            .init(name: "state", value: state),
        ]
        return c.url!
    }

    /// Bikar's Strava app id, as the helper gives it.
    private func sharedClientID() async throws -> String {
        struct Info: Decodable { let client_id: String }
        let data: Data, status: Int
        do {
            (data, status) = try await transport(Self.helperRequest(helper, body: nil))
        } catch {
            throw Failure.helper(tr("it isn't answering. Check your connection and try again.", comment: "Strava: follows Bikar's Strava sign-in: … (the sign-in helper)."))
        }
        guard status == 200, let info = try? JSONDecoder().decode(Info.self, from: data), !info.client_id.isEmpty else {
            throw Self.failure(status, data, route: .helper(helper))
        }
        return info.client_id
    }

    /// Finishes sign-in with the `bikar://localhost?code=…` callback.
    public func completeAuthorization(_ callback: URL) async throws {
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else {
            let err = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "error" })?.value
            throw Failure.uploadError(err == "access_denied" ? tr("You declined access on Strava.") : tr("Strava didn't return a sign-in code."))
        }
        guard let pending else { throw Failure.uploadError(tr("Tap Connect to start again.")) }
        self.pending = nil
        guard Self.isReply(callback, to: Self.redirectURI, state: pending.state) else {
            throw Failure.uploadError(tr("Tap Connect to start again."))
        }
        try await tokenRequest(.code(code), route: pending.route, clientID: pending.clientID)
    }

    public func disconnect() {
        if let t = tokens {
            let route = route(for: t)
            Task { [transport] in await Self.revoke(t, route: route, transport: transport) }
        }
        tokens = nil
        uploads.forget(.strava)
        Keychain.set(nil, Keychain.Key.stravaTokens)
    }

    /// Tells Strava to forget Bikar: its revoke call (through the helper for Bikar's app, which holds the secret it
    /// needs), or, if that fails, the older deauthorize, which Strava keeps until June 2027.
    private nonisolated static func revoke(_ t: Tokens, route: Route, transport: Transport) async {
        let r: URLRequest
        switch route {
        case .own(let app):
            var own = URLRequest(url: URL(string: "https://www.strava.com/oauth/revoke")!)
            own.httpMethod = "POST"
            own.setValue("Basic " + Data("\(app.id):\(app.secret)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
            own.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            own.httpBody = formBody(["token": t.refresh, "token_type_hint": "refresh_token"])
            r = own
        case .helper(let url):
            var body = ["action": "revoke", "token": t.refresh]
            if let id = t.clientID { body["client_id"] = id }
            r = helperRequest(url, body: body)
        }
        if let (_, status) = try? await transport(r), status == 200 { return }
        var old = URLRequest(url: URL(string: "https://www.strava.com/oauth/deauthorize")!)
        old.httpMethod = "POST"
        old.setValue("Bearer \(t.access)", forHTTPHeaderField: "Authorization")
        _ = try? await transport(old)
    }

    private func tokenRequest(_ grant: Grant, route: Route, clientID: String?) async throws {
        let refreshing = if case .refresh = grant { true } else { false }
        let r: URLRequest
        var viaHelper = false
        switch route {
        case .own(let app):
            var fields = ["client_id": app.id, "client_secret": app.secret]
            switch grant {
            case .code(let c): fields["code"] = c; fields["grant_type"] = "authorization_code"
            case .refresh(let t): fields["refresh_token"] = t; fields["grant_type"] = "refresh_token"
            }
            var own = URLRequest(url: URL(string: "https://www.strava.com/oauth/token")!)
            own.httpMethod = "POST"
            own.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            own.httpBody = Self.formBody(fields)
            r = own
        case .helper(let url):
            r = Self.helperRequest(url, body: Self.helperBody(grant, clientID: clientID))
            viaHelper = true
        }
        let data: Data, status: Int
        do {
            (data, status) = try await transport(r)
        } catch where viaHelper {
            throw Failure.helper(tr("it isn't answering. Check your connection and try again.", comment: "Strava: follows Bikar's Strava sign-in: … (the sign-in helper)."))
        }
        // Disconnected while this was in flight, or signed in again (another account, perhaps): this reply is the old
        // sign-in's, so it neither replaces the tokens there now nor forgets them.
        if case .refresh(let old) = grant, tokens?.refresh != old { throw Failure.notConnected }
        if refreshing && Self.signInIsGone(status, data, route: route) {
            // The grant was revoked (or the refresh token is no longer valid): say so rather than "Connected".
            tokens = nil
            Keychain.set(nil, Keychain.Key.stravaTokens)
            throw Failure.uploadError(tr("Strava sign-in has expired. Connect Strava again in Settings."))
        }
        guard status == 200 else { throw Self.failure(status, data, route: route) }
        struct Reply: Decodable {
            let access_token: String
            let refresh_token: String
            let expires_at: Double
            let athlete: Athlete?
            /// Only from the helper: the app the tokens belong to.
            let client_id: String?
            struct Athlete: Decodable { let firstname: String?; let lastname: String? }
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        let name = [reply.athlete?.firstname, reply.athlete?.lastname].compactMap { $0 }.joined(separator: " ")
        let t = Tokens(access: reply.access_token, refresh: reply.refresh_token, expiresAt: reply.expires_at,
                       athlete: name.isEmpty ? tokens?.athlete : name,
                       clientID: reply.client_id ?? clientID ?? tokens?.clientID, viaHelper: viaHelper)
        tokens = t
        if let json = try? JSONEncoder().encode(t) { Keychain.set(String(data: json, encoding: .utf8), Keychain.Key.stravaTokens) }
    }

    // MARK: Talking to the helper

    /// What the helper is asked to do with a code or a refresh token.
    nonisolated static func helperBody(_ grant: Grant, clientID: String?) -> [String: String] {
        var body: [String: String]
        switch grant {
        case .code(let c): body = ["action": "code", "code": c]
        case .refresh(let t): body = ["action": "refresh", "refresh_token": t]
        }
        if let clientID, !clientID.isEmpty { body["client_id"] = clientID }
        return body
    }

    /// A GET (no body) or a JSON POST to the helper.
    nonisolated static func helperRequest(_ url: URL, body: [String: String]?) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        return r
    }

    /// The helper's error replies: `from` is "strava" when Strava refused the rider's code or token, "helper" otherwise.
    struct Refusal: Decodable, Equatable { let from: String?; let message: String? }

    nonisolated static func refusal(_ data: Data) -> Refusal? { try? JSONDecoder().decode(Refusal.self, from: data) }

    /// A refresh that failed because the rider's sign-in is no longer good, so it should be forgotten. Through the
    /// helper, only Strava's own refusal counts: the helper's trouble, or a web host's error page, isn't the rider's.
    nonisolated static func signInIsGone(_ status: Int, _ data: Data, route: Route) -> Bool {
        guard status == 400 || status == 401 else { return false }
        if case .own = route { return true }
        return refusal(data)?.from == "strava"
    }

    /// What to tell the rider about a reply that wasn't a success.
    nonisolated static func failure(_ status: Int, _ data: Data, route: Route) -> Failure {
        let refused = refusal(data)
        let message = refused?.message ?? String(data: data.prefix(300), encoding: .utf8) ?? ""
        let words = message.lowercased()
        if words.contains("athlete"), ["limit", "too many", "exceed"].contains(where: words.contains) { return .full }
        guard case .helper = route else { return .http(status, message) }
        switch refused?.from {
        case "strava": return .http(status, message)
        case "helper": return .helper(message)
        default: return .helper(tr("it isn't answering (\(status)). Try again shortly.", comment: "Strava: follows Bikar's Strava sign-in: … %lld is the HTTP status."))
        }
    }

    /// No cookies or cache: the helper and Strava's sign-in see nothing but the request.
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config)
    }()

    /// One refresh at a time: Strava rotates the refresh token, so a second refresh with the old one would fail.
    @ObservationIgnored private var refreshing: Task<Void, Error>?

    private func accessToken() async throws -> String {
        guard let t = tokens else { throw Failure.notConnected }
        if t.expiresAt - Date().timeIntervalSince1970 < 120 {
            if let pending = refreshing {
                try await pending.value
            } else {
                let route = route(for: t)
                let task = Task { try await self.tokenRequest(.refresh(t.refresh), route: route, clientID: t.clientID) }
                refreshing = task
                defer { refreshing = nil }
                try await task.value
            }
        }
        guard let fresh = tokens?.access else { throw Failure.notConnected }
        return fresh
    }

    // MARK: Upload

    /// Uploads a FIT file (`FIT`), waits for Strava to process it, makes sure it's a Virtual Ride, and returns the new
    /// activity's id. Not marked as a trainer ride: Strava drops the climbing from those, and a Virtual Ride is
    /// already indoors.
    ///
    /// Held open if the app goes to the background, and kept to try again if it's cut off (`PendingUploads`).
    func upload(fit: URL, record: RideRecord) async throws -> Int {
        try await uploads.run(record.id, .strava, again: Self.worthAnotherTry) { try await send(fit: fit, record: record) }
    }

    /// A failure that says nothing about the ride itself: no connection, a busy server, or Strava still working on it
    /// (a second try then finds the activity, as a duplicate).
    nonisolated static func worthAnotherTry(_ error: Error) -> Bool {
        switch error {
        case Failure.http(let status, _): PendingUploads.busy(status)
        case Failure.timedOut, Failure.helper, is URLError, is CancellationError: true
        default: false
        }
    }

    private func send(fit: URL, record: RideRecord) async throws -> Int {
        let token = try await accessToken()
        let boundary = "bikar-\(UUID().uuidString)"
        var r = URLRequest(url: URL(string: "https://www.strava.com/api/v3/uploads")!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        r.httpBody = Self.multipart(boundary: boundary, fields: [
            "data_type": "fit",
            "name": Self.title(record),
            "description": Self.description(record),
            "external_id": "bikar-\(record.id.uuidString)",
        ], file: try Data(contentsOf: fit), fileName: fit.lastPathComponent, contentType: "application/octet-stream")
        r.timeoutInterval = 60
        let (data, status) = try await transport(r)
        guard status == 201 || status == 200 else {
            // Already on Strava (an earlier try got there after all): for some accounts it says so with an error status.
            if status == 400 || status == 409, let existing = Self.duplicateActivity(String(decoding: data, as: UTF8.self)) { return existing }
            throw Failure.http(status, String(data: data.prefix(300), encoding: .utf8) ?? "")
        }

        struct UploadStatus: Decodable { let id: Int; let error: String?; let activity_id: Int? }
        var upload = try JSONDecoder().decode(UploadStatus.self, from: data)
        var wait = 3.0
        for _ in 0..<25 {
            if let err = upload.error, !err.isEmpty {
                // Already on Strava (an earlier try got there after all): that's a success.
                if let existing = Self.duplicateActivity(err) { return existing }
                throw Failure.uploadError(err)
            }
            if let activity = upload.activity_id {
                try? await markVirtual(activity, token: token)
                return activity
            }
            try await Task.sleep(for: .seconds(wait))
            var poll = URLRequest(url: URL(string: "https://www.strava.com/api/v3/uploads/\(upload.id)")!)
            poll.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            // A rate limit, a server hiccup or a dropped connection while polling isn't a failed upload: wait longer
            // and ask again. Only a reply Strava actually sent about the upload counts.
            guard let (pd, ps) = try? await transport(poll), ps == 200,
                  let next = try? JSONDecoder().decode(UploadStatus.self, from: pd) else {
                wait = min(wait * 2, 30)
                continue
            }
            upload = next
            wait = 3
        }
        throw Failure.timedOut
    }

    /// "ride.tcx duplicate of activity 12345678" → 12345678; or a link in place of the number, in a reply's raw JSON too
    /// ("ride.fit duplicate of <a href='/activities/12345678'>Morning Ride</a>").
    nonisolated static func duplicateActivity(_ error: String) -> Int? {
        guard let r = error.range(of: "duplicate of ", options: .caseInsensitive) else { return nil }
        let rest = error[r.upperBound...].replacingOccurrences(of: "\\/", with: "/")
        for lead in ["activity ", "/activities/"] {
            guard let at = rest.range(of: lead, options: .caseInsensitive) else { continue }
            if let id = Int(rest[at.upperBound...].prefix { $0.isASCII && $0.isNumber }) { return id }
        }
        return nil
    }

    private func markVirtual(_ activity: Int, token: String) async throws {
        var r = URLRequest(url: URL(string: "https://www.strava.com/api/v3/activities/\(activity)")!)
        r.httpMethod = "PUT"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["sport_type": "VirtualRide"])
        _ = try await transport(r)
    }

    /// The activity's name, as other virtual worlds name theirs: "Bikar - London Loop", "Bikar - Workout: Sweet Spot
    /// 3x10", "Bikar - Scratch race: London Loop", "Bikar - Race · Cat B: London Loop". A ride's name is its map, or
    /// what it was and the map ("Group ride · London Loop"); a solo workout's is the workout's.
    nonisolated static func title(_ r: RideRecord) -> String {
        if r.workoutID != nil { return tr("Bikar - Workout: \(r.courseName)", comment: "A Strava activity's name for a workout: %@ is the workout's name.") }
        let parts = r.courseName.components(separatedBy: " · ")
        guard parts.count > 1 else { return "Bikar - \(r.courseName)" }
        return "Bikar - \(parts.dropLast().joined(separator: " · ")): \(parts[parts.count - 1])"
    }

    static func description(_ r: RideRecord) -> String {
        var lines = [tr("\(r.courseSubtitle) on Bikar.", comment: "A Strava activity's description: %@ is what the ride was (a solo ride on a map, a race).")]
        if let p = r.placing {
            let podium = r.results.sorted { $0.position < $1.position }.prefix(3)
                .map { "\(Format.integer($0.position)). \($0.isUser ? tr("Me", comment: "A Strava activity's description: you, in the list of the first three.") : $0.name)" }.joined(separator: ", ")
            lines.append(tr("Finished \(Format.ordinal(p)) of \(r.fieldSize) (\(podium)).", comment: "A Strava activity's description: %1$@ is your place (3rd), %2$lld how many raced, %3$@ the first three."))
        }
        lines.append(tr("NP \(Format.integer(Int(r.normalizedPower))) W · TSS \(Format.integer(Int(r.tss.rounded()))) · IF \(Format.number(r.intensityFactor, decimals: 2))",
                        comment: "A Strava activity's description: NP normalised power, TSS training stress score, IF intensity factor (keep the abbreviations as riders know them)."))
        return lines.joined(separator: "\n")
    }

    nonisolated static func formBody(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }

    nonisolated static func multipart(boundary: String, fields: [String: String], file: Data, fileName: String,
                                      contentType: String = "application/xml") -> Data {
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        for (k, v) in fields.sorted(by: { $0.key < $1.key }) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\nContent-Type: \(contentType)\r\n\r\n")
        body.append(file)
        add("\r\n--\(boundary)--\r\n")
        return body
    }
}
