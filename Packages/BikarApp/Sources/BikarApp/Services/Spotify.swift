import CryptoKit
import Foundation
import Observation
import BikarCore

/// Controls the Spotify app on this phone through Spotify's Web API (Premium needed for playback control).
/// Sign-in uses PKCE, so only a Client ID is needed: create an app at developer.spotify.com with
/// redirect URI `bikar://spotify-callback`.
@MainActor @Observable
public final class SpotifyService {
    struct Tokens: Codable {
        var access: String
        var refresh: String
        var expiresAt: Double
    }

    public struct NowPlaying: Equatable {
        public var title: String
        public var artist: String
        public var artwork: URL?
        public var isPlaying: Bool
        var progress: Double
        var duration: Double
    }

    public struct Playlist: Identifiable, Hashable {
        public let id: String
        public let name: String
        let uri: String
        public let image: URL?
        public let tracks: Int?
    }

    enum Failure: LocalizedError {
        case noClientID, notConnected, premium, noDevice, asleep, http(Int, String)
        var errorDescription: String? {
            switch self {
            case .noClientID: tr("Add your Spotify Client ID first.")
            case .notConnected: tr("Connect Spotify first.")
            case .premium: tr("Spotify only lets apps control playback on Premium accounts.")
            case .noDevice: tr("No Spotify player is active.")
            case .asleep: tr("Spotify is asleep on this phone. Tap Wake.", comment: "Spotify: Wake is the button on the Spotify player that wakes the Spotify app.")
            case .http(let code, let body): tr("Spotify said \(code): \(body)", comment: "An error from Spotify: %1$lld is the HTTP status, %2$@ Spotify's own message (in English).")
            }
        }
    }

    public static let callbackScheme = "bikar"
    public static let redirectURI = "bikar://spotify-callback"
    private static let scopes = "user-read-playback-state user-modify-playback-state user-read-currently-playing playlist-read-private playlist-read-collaborative"
    private static let tokenKey = "spotify.tokens"
    private static let clientKey = "spotify.clientid"

    /// (Tests set their own.)
    var tokens: Tokens?
    /// Sends a request and gives back the body and the status (a stand-in for Spotify in the tests).
    @ObservationIgnored private let transport: StravaService.Transport
    public private(set) var now: NowPlaying?
    public private(set) var playlists: [Playlist] = []
    public private(set) var lastError: String?
    /// Spotify isn't running as a player on any device, so it has to be opened once.
    public private(set) var needsWake = false
    private var clientVersion = 0
    private static let lastContextKey = "bikar.spotify.lastContext"
    private var lastContext: String? {
        get { UserDefaults.standard.string(forKey: Self.lastContextKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.lastContextKey) }
    }
    /// The sign-in under way: its PKCE verifier, and the `state` its callback must bring back.
    @ObservationIgnored private var pending: (verifier: String, state: String)?
    @ObservationIgnored private var poller: Task<Void, Never>?
    @ObservationIgnored private var pollers = 0

    public var isConnected: Bool { tokens != nil }

    public var clientID: String {
        get { _ = clientVersion; return Keychain.get(Self.clientKey) ?? "" }
        set { Keychain.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), Self.clientKey); clientVersion += 1 }
    }

    init(transport: StravaService.Transport? = nil) {
        self.transport = transport ?? { request in
            let (data, response) = try await Self.session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        if let json = Keychain.get(Self.tokenKey), let data = json.data(using: .utf8) {
            tokens = try? JSONDecoder().decode(Tokens.self, from: data)
        }
    }

    /// No cookies or cache: what's playing, and the sign-in, aren't left on disk.
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config)
    }()

    // MARK: Sign-in (PKCE)

    public func makeAuthorizeURL() -> URL? {
        guard !clientID.isEmpty else { return nil }
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let v = String((0..<64).map { _ in chars.randomElement()! })
        let state = StravaService.newState()
        pending = (v, state)
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "scope", value: Self.scopes),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.challenge(for: v)),
            .init(name: "state", value: state),
        ]
        return c.url
    }

    nonisolated static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public func completeAuthorization(_ callback: URL) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value, let pending else {
            throw Failure.http(0, items.first(where: { $0.name == "error" })?.value ?? tr("No sign-in code"))
        }
        self.pending = nil
        // Another sign-in's callback, or one nobody asked for: its code goes nowhere.
        guard StravaService.isReply(callback, to: Self.redirectURI, state: pending.state) else {
            throw Failure.http(0, tr("Tap Connect to start again."))
        }
        try await token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirectURI, "code_verifier": pending.verifier])
    }

    public func disconnect() {
        stopPolling(force: true)
        tokens = nil
        now = nil
        playlists = []
        Keychain.set(nil, Self.tokenKey)
    }

    private func token(_ fields: [String: String]) async throws {
        guard !clientID.isEmpty else { throw Failure.noClientID }
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var all = fields
        all["client_id"] = clientID
        r.httpBody = StravaService.formBody(all)
        let refreshing = fields["grant_type"] == "refresh_token"
        let (data, status) = try await transport(r)
        // Disconnected while this was in flight, or signed in again (another account, perhaps): this reply is the old
        // sign-in's, so it neither replaces the tokens there now nor forgets them.
        if refreshing && tokens?.refresh != fields["refresh_token"] { throw Failure.notConnected }
        if refreshing && (status == 400 || status == 401) {
            // Access was revoked: disconnect, instead of retrying the refresh every few seconds.
            disconnect()
            throw Failure.notConnected
        }
        guard status == 200 else { throw Failure.http(status, String(data: data.prefix(200), encoding: .utf8) ?? "") }
        struct Reply: Decodable { let access_token: String; let refresh_token: String?; let expires_in: Double }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        let t = Tokens(access: reply.access_token, refresh: reply.refresh_token ?? tokens?.refresh ?? "",
                       expiresAt: Date().timeIntervalSince1970 + reply.expires_in)
        tokens = t
        if let json = try? JSONEncoder().encode(t) { Keychain.set(String(data: json, encoding: .utf8), Self.tokenKey) }
    }

    /// One refresh at a time, shared by the poller and button taps.
    @ObservationIgnored private var refreshing: Task<Void, Error>?

    private func refresh() async throws {
        if let pending = refreshing { return try await pending.value }
        guard let t = tokens else { throw Failure.notConnected }
        let task = Task { try await self.token(["grant_type": "refresh_token", "refresh_token": t.refresh]) }
        refreshing = task
        defer { refreshing = nil }
        try await task.value
    }

    private func accessToken() async throws -> String {
        guard let t = tokens else { throw Failure.notConnected }
        if t.expiresAt - Date().timeIntervalSince1970 < 60 {
            try await refresh()
        }
        guard let a = tokens?.access else { throw Failure.notConnected }
        return a
    }

    // MARK: Web API

    @discardableResult
    private func call(_ method: String, _ path: String, body: [String: Any]? = nil, retry: Bool = true) async throws -> (Data, Int) {
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        r.httpMethod = method
        r.timeoutInterval = 10
        r.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else if method != "GET" {
            r.httpBody = Data()
        }
        let (data, status) = try await transport(r)
        if status == 401 && retry, tokens != nil {
            try await refresh()
            return try await call(method, path, body: body, retry: false)
        }
        if status == 403 { throw Failure.premium }
        if status == 404 { throw Failure.noDevice }
        guard (200..<300).contains(status) else { throw Failure.http(status, String(data: data.prefix(200), encoding: .utf8) ?? "") }
        return (data, status)
    }

    func refreshNowPlaying() async {
        guard isConnected else { return }
        do {
            let (data, status) = try await call("GET", "/me/player")
            guard status != 204, !data.isEmpty else { now = nil; return }
            struct Player: Decodable {
                let is_playing: Bool
                let progress_ms: Double?
                let item: Item?
                struct Item: Decodable {
                    let name: String
                    let duration_ms: Double
                    let artists: [Named]?
                    let album: Album?
                    let show: Named?
                }
                struct Named: Decodable { let name: String }
                struct Album: Decodable { let images: [Image]? }
                struct Image: Decodable { let url: String; let width: Int? }
            }
            let p = try JSONDecoder().decode(Player.self, from: data)
            guard let item = p.item else { now = nil; return }
            let art = item.album?.images?.sorted { ($0.width ?? 0) < ($1.width ?? 0) }.first { ($0.width ?? 0) >= 120 } ?? item.album?.images?.first
            now = NowPlaying(title: item.name,
                             artist: item.artists?.map(\.name).joined(separator: ", ") ?? item.show?.name ?? "",
                             artwork: art.flatMap { URL(string: $0.url) }, isPlaying: p.is_playing,
                             progress: (p.progress_ms ?? 0) / 1000, duration: item.duration_ms / 1000)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func togglePlay() { perform { s in
        if s.now?.isPlaying == true {
            s.now?.isPlaying = false
            try? await s.call("PUT", "/me/player/pause")
        } else {
            s.now?.isPlaying = true
            try await s.startPlayback(context: nil)
        }
    } }

    public func next() { perform { s in try await s.onPlayer { try await s.call("POST", "/me/player/next\($0)") } } }
    public func previous() { perform { s in try await s.onPlayer { try await s.call("POST", "/me/player/previous\($0)") } } }

    public func play(_ playlist: Playlist) {
        lastContext = playlist.uri
        perform { s in try await s.startPlayback(context: playlist.uri) }
    }

    /// Plays on the active player, or hands playback to this phone's Spotify if nothing is active.
    private func startPlayback(context: String?) async throws {
        let body: [String: Any]? = context.map { ["context_uri": $0] }
        do {
            try await call("PUT", "/me/player/play", body: body)
        } catch Failure.noDevice {
            let id = try await phoneDeviceID()
            let resume: [String: Any]? = body ?? lastContext.map { ["context_uri": $0] }
            do {
                try await call("PUT", "/me/player/play?device_id=\(id)", body: resume)
            } catch Failure.noDevice {
                try await call("PUT", "/me/player", body: ["device_ids": [id], "play": true])
            }
        }
    }

    /// Runs a player command, moving playback to this phone first if no player is active.
    private func onPlayer(_ command: (String) async throws -> Void) async throws {
        do {
            try await command("")
        } catch Failure.noDevice {
            let id = try await phoneDeviceID()
            try await command("?device_id=\(id)")
        }
    }

    private func phoneDeviceID() async throws -> String {
        let (data, _) = try await call("GET", "/me/player/devices")
        struct List: Decodable { let devices: [Device] }
        struct Device: Decodable { let id: String?; let type: String; let is_active: Bool }
        let list = try JSONDecoder().decode(List.self, from: data).devices
        let pick = list.first(where: { $0.is_active }) ?? list.first(where: { $0.type == "Smartphone" }) ?? list.first
        guard let id = pick?.id else { throw Failure.asleep }
        return id
    }

    var spotifyInstalled: Bool { AppPlatform.canOpen(URL(string: "spotify:")!) }

    /// iOS puts Spotify to sleep when it isn't playing, and then the Web API can't reach it.
    /// Open it for a moment; as soon as it comes online we start the music (the ride keeps running meanwhile).
    public func wake() {
        needsWake = false
        lastError = nil
        let target = lastContext.flatMap { URL(string: $0) } ?? URL(string: "spotify:")!
        AppPlatform.open(target)
        Task {
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(750))
                guard let id = try? await phoneDeviceID() else { continue }
                let body: [String: Any]? = lastContext.map { ["context_uri": $0] }
                if (try? await call("PUT", "/me/player/play?device_id=\(id)", body: body)) == nil {
                    try? await call("PUT", "/me/player", body: ["device_ids": [id], "play": true])
                }
                break
            }
            await refreshNowPlaying()
        }
    }

    public func loadPlaylists() async {
        guard isConnected else { return }
        do {
            let (data, _) = try await call("GET", "/me/playlists?limit=50")
            struct Page: Decodable { let items: [Item?] }
            struct Item: Decodable {
                let id: String; let name: String; let uri: String
                let images: [Img]?; let tracks: Count?; let items: Count?
                struct Img: Decodable { let url: String }
                struct Count: Decodable { let total: Int? }
            }
            playlists = try JSONDecoder().decode(Page.self, from: data).items.compactMap { $0 }.map {
                Playlist(id: $0.id, name: $0.name, uri: $0.uri, image: $0.images?.first.flatMap { URL(string: $0.url) },
                         tracks: $0.tracks?.total ?? $0.items?.total)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func perform(_ action: @escaping @MainActor (SpotifyService) async throws -> Void) {
        Task {
            do {
                try await action(self)
                lastError = nil
                needsWake = false
            } catch Failure.asleep {
                needsWake = true
                lastError = Failure.asleep.errorDescription
            } catch {
                lastError = error.localizedDescription
            }
            try? await Task.sleep(for: .milliseconds(700))
            await refreshNowPlaying()
        }
    }

    // MARK: Polling

    /// Keeps "now playing" fresh while a screen that shows it is open.
    /// Each call is matched by a `stopPolling` (a screen appearing and disappearing).
    public func startPolling() {
        pollers += 1
        resumePolling()
    }

    /// Starts the poll for the screens that already asked for it, if it isn't running: after signing in, say. It
    /// doesn't count as another screen, so their `stopPolling` still stops it.
    public func resumePolling() {
        guard pollers > 0, poller == nil, isConnected else { return }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshNowPlaying()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    public func stopPolling(force: Bool = false) {
        pollers = force ? 0 : max(pollers - 1, 0)
        guard pollers == 0 else { return }
        poller?.cancel()
        poller = nil
    }

    /// The screens polling now, and whether the poll is running (for tests).
    var pollerCount: Int { pollers }
    var isPolling: Bool { poller != nil }
}
