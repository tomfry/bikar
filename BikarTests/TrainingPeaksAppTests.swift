import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// TrainingPeaks in the app (Services/TrainingPeaksService.swift), against its recorded stand-in (`TrainingPeaksStub`,
/// the same one `-bikar-test-trainingpeaks` uses), which plays Bikar's sign-in helper as well as TrainingPeaks: never a
/// real account. Whatever sign-in the device had before is put back afterwards.
@MainActor
@Suite(.serialized)
struct TrainingPeaksAppTests {
    /// The stand-in, remembering what it was asked.
    static func recorded(_ seen: LockedBox<[URLRequest]>) -> TrainingPeaks.Transport {
        { r in
            seen.withLock { $0.append(r) }
            return try await TrainingPeaksStub.transport(r)
        }
    }

    /// A service on the stand-in, offered (as if the status file named the helper) unless `offered` is false.
    static func service(_ seen: LockedBox<[URLRequest]> = LockedBox([]), defaults: UserDefaults = defaults(),
                        offered: Bool = true) -> TrainingPeaksService {
        let s = TrainingPeaksService(defaults: defaults, transport: recorded(seen), pause: { _ in })
        if offered { s.useHelper(TrainingPeaksStub.helper) }
        return s
    }

    static func defaults() -> UserDefaults { UserDefaults(suiteName: "bikar-tp-\(UUID().uuidString)")! }

    /// Runs `body` with the Keychain's TrainingPeaks entry cleared, and puts back whatever was there.
    static func withCleanKeychain(_ body: () async throws -> Void) async rethrows {
        let saved = Keychain.get(Keychain.Key.trainingPeaksTokens)
        Keychain.set(nil, Keychain.Key.trainingPeaksTokens)
        defer { Keychain.set(saved, Keychain.Key.trainingPeaksTokens) }
        try await body()
    }

    /// Signs in through the stand-in, as the page does: the helper's app, then the code.
    static func connect(_ s: TrainingPeaksService) async throws {
        let page = try await s.authorizeURL()
        try await s.completeAuthorization(TrainingPeaksStub.callback(from: page))
    }

    @Test func itsOfferedOnlyWhileTheStatusFileNamesTheHelper() async throws {
        try await Self.withCleanKeychain {
            let d = Self.defaults()
            let s = Self.service(defaults: d, offered: false)
            #expect(!s.isAvailable && !s.isConnected)
            await #expect(throws: TrainingPeaks.Failure.notAvailable) { _ = try await s.authorizeURL() }
            await #expect(throws: TrainingPeaks.Failure.notAvailable) { try await s.completeAuthorization(URL(string: "bikar://trainingpeaks?code=test-code")!) }
            await #expect(throws: TrainingPeaks.Failure.notAvailable) { _ = try await s.fetchPlanned(ftp: 250) }
            // Only one of bikar.app's own functions: the helper is handed riders' codes and refresh tokens.
            s.useHelper(URL(string: "https://evil.example/hs/serverless/bikar-trainingpeaks")!)
            #expect(!s.isAvailable)
            s.useHelper(TrainingPeaksStub.helper)
            #expect(s.isAvailable && s.helper == TrainingPeaksStub.helper)
            #expect(Self.service(defaults: d, offered: false).isAvailable, "kept for the next launch")
            s.useHelper(nil)
            #expect(!s.isAvailable)
            #expect(!Self.service(defaults: d, offered: false).isAvailable)
        }
    }

    @Test func theSignInIsKeptOnlyWhenItWorksAndNeverHoldsASecret() async throws {
        try await Self.withCleanKeychain {
            let seen = LockedBox<[URLRequest]>([])
            let d = Self.defaults()
            let s = Self.service(seen, defaults: d)
            #expect(s.isAvailable && !s.isConnected)
            // The app, system and redirect come from the helper.
            let url = try await s.authorizeURL()
            #expect(url.absoluteString.hasPrefix("https://oauth.sandbox.trainingpeaks.com/OAuth/Authorize?response_type=code&client_id=bikar-test"))
            #expect(url.absoluteString.contains("redirect_uri=bikar%3A%2F%2Ftrainingpeaks"))
            await #expect(throws: TrainingPeaks.Failure.http(400, "Bad code")) {
                try await s.completeAuthorization(TrainingPeaksStub.callback(from: url, code: "wrong-code"))
            }
            // A good code that isn't this sign-in's (no `state`, or another's) goes nowhere.
            for other in ["bikar://trainingpeaks?code=test-code", "bikar://trainingpeaks?code=test-code&state=other"] {
                _ = try await s.authorizeURL()
                await #expect(throws: TrainingPeaks.Failure.noCode) { try await s.completeAuthorization(URL(string: other)!) }
            }
            _ = try await s.authorizeURL()
            await #expect(throws: TrainingPeaks.Failure.declined) {
                try await s.completeAuthorization(URL(string: "bikar://trainingpeaks?error=access_denied")!)
            }
            // A callback with no sign-in sheet open for it.
            await #expect(throws: TrainingPeaks.Failure.noCode) { try await s.completeAuthorization(URL(string: "bikar://trainingpeaks?code=test-code")!) }
            #expect(!s.isConnected)
            #expect(Keychain.get(Keychain.Key.trainingPeaksTokens) == nil, "a failed sign-in keeps nothing")

            try await Self.connect(s)
            #expect(s.isConnected && s.isSandbox)
            #expect(s.athleteName == "Test Rider")
            let kept = try #require(Keychain.get(Keychain.Key.trainingPeaksTokens))
            #expect(kept.contains("test-access") && kept.contains("test-refresh"), "in the Keychain")
            // The code went to the helper as JSON; nothing the app sends or keeps has a secret in it.
            let exchange = try #require(seen.withLock { $0.last { $0.httpMethod == "POST" && $0.url == TrainingPeaksStub.helper } })
            #expect(String(decoding: exchange.httpBody ?? Data(), as: UTF8.self) == #"{"action":"code","code":"test-code"}"#)
            #expect(seen.withLock { $0.allSatisfy { !String(decoding: $0.httpBody ?? Data(), as: UTF8.self).contains("secret") } })
            #expect(!seen.withLock { $0.contains { $0.url?.path == "/oauth/token" } }, "TrainingPeaks' token endpoint is the helper's to call")
            let app = try #require(d.data(forKey: TrainingPeaksService.Keys.app))
            #expect(!String(decoding: app, as: UTF8.self).lowercased().contains("secret"))

            // After a relaunch, still signed in; while the status file names no helper, not offered, but not forgotten.
            #expect(Self.service(defaults: d).athleteName == "Test Rider")
            let withdrawn = Self.service(defaults: d, offered: false)
            withdrawn.useHelper(nil)
            #expect(!withdrawn.isConnected)
            #expect(Keychain.get(Keychain.Key.trainingPeaksTokens) != nil)
            // Tokens for another system (the helper moved to production) aren't used.
            let other = Self.defaults()
            other.set(try JSONEncoder().encode(TrainingPeaks.App(clientID: "bikar-test", environment: "production")!), forKey: TrainingPeaksService.Keys.app)
            #expect(!Self.service(defaults: other).isConnected)

            s.disconnect()
            #expect(!s.isConnected && s.athleteName == nil)
            #expect(Keychain.get(Keychain.Key.trainingPeaksTokens) == nil)
            #expect(d.data(forKey: TrainingPeaksService.Keys.app) == nil)
            try await Task.sleep(for: .milliseconds(600))
            let gone = try #require(seen.withLock { $0.last { $0.url?.path == "/oauth/deauthorize" } }, "Bikar is taken off the account")
            #expect(gone.url?.host == "oauth.sandbox.trainingpeaks.com" && gone.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
        }
    }

    @Test func aRefreshTrainingPeaksRefusesSignsOutButTheHelpersTroubleDoesnt() async throws {
        try await Self.withCleanKeychain {
            let app = TrainingPeaksStub.app
            @MainActor func signedIn(_ refresh: String) throws -> TrainingPeaksService {
                let d = Self.defaults()
                d.set(try JSONEncoder().encode(app), forKey: TrainingPeaksService.Keys.app)
                let t = TrainingPeaks.Tokens(access: "old-access", refresh: refresh, expiresAt: Date().timeIntervalSince1970 - 10,
                                             environment: app.environment, clientID: app.clientID, athleteID: 123456, athleteName: "Test Rider")
                Keychain.set(String(decoding: try JSONEncoder().encode(t), as: UTF8.self), Keychain.Key.trainingPeaksTokens)
                return Self.service(defaults: d)
            }
            let s = try signedIn("test-refresh")
            #expect(s.isConnected)
            #expect(try await s.accessToken() == "test-access", "refreshed before use, through the helper")
            #expect(s.athleteName == "Test Rider", "and still the same rider")
            #expect(Keychain.get(Keychain.Key.trainingPeaksTokens)?.contains("old-access") == false)

            // The helper's own trouble (a wrong secret, say) keeps the sign-in.
            let trouble = try signedIn("helper-trouble")
            await #expect(throws: TrainingPeaks.Failure.helper("TrainingPeaks turned down Bikar's app. The helper's TrainingPeaks secret may need updating.")) {
                _ = try await trouble.accessToken()
            }
            #expect(trouble.isConnected)
            #expect(Keychain.get(Keychain.Key.trainingPeaksTokens) != nil)

            // TrainingPeaks refusing the refresh token (the rider took Bikar off their account) signs out.
            let gone = try signedIn("revoked-token")
            await #expect(throws: TrainingPeaks.Failure.signedOut) { _ = try await gone.accessToken() }
            #expect(!gone.isConnected, "says so rather than Connected")
            #expect(Keychain.get(Keychain.Key.trainingPeaksTokens) == nil)
        }
    }

    /// An access token lasts ten minutes, so by the time a rider disconnects it's usually run out: it's refreshed first, or
    /// TrainingPeaks would turn the request down and keep Bikar on the account.
    @Test(arguments: [true, false]) func disconnectingRefreshesATokenThatHasRunOut(_ known: Bool) async throws {
        try await Self.withCleanKeychain {
            let app = TrainingPeaksStub.app, d = Self.defaults(), seen = LockedBox<[URLRequest]>([])
            d.set(try JSONEncoder().encode(app), forKey: TrainingPeaksService.Keys.app)
            // Run out by its own time, or (the phone's clock is wrong) only TrainingPeaks knows.
            let t = TrainingPeaks.Tokens(access: "old-access", refresh: "test-refresh", expiresAt: Date().timeIntervalSince1970 + (known ? -10 : 500),
                                         environment: app.environment, clientID: app.clientID, athleteID: 123456, athleteName: "Test Rider")
            Keychain.set(String(decoding: try JSONEncoder().encode(t), as: UTF8.self), Keychain.Key.trainingPeaksTokens)
            let s = TrainingPeaksService(defaults: d, transport: { r in
                seen.withLock { $0.append(r) }
                if r.url?.path == "/oauth/deauthorize", r.value(forHTTPHeaderField: "Authorization") != "Bearer test-access" { return (Data(), 401, [:]) }
                return try await TrainingPeaksStub.transport(r)
            }, pause: { _ in })
            s.useHelper(TrainingPeaksStub.helper)
            #expect(s.isConnected)
            s.disconnect()
            #expect(!s.isConnected && Keychain.get(Keychain.Key.trainingPeaksTokens) == nil, "forgotten at once")
            try await Task.sleep(for: .milliseconds(1_500))
            let last = try #require(seen.withLock { $0.last })
            #expect(last.url?.path == "/oauth/deauthorize" && last.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
            #expect(!s.revokeFailed && !s.isConnected && Keychain.get(Keychain.Key.trainingPeaksTokens) == nil, "and the new tokens aren't kept")
        }
    }

    @Test func aDisconnectTrainingPeaksNeverHeardOfSaysSo() async throws {
        try await Self.withCleanKeychain {
            let s = TrainingPeaksService(defaults: Self.defaults(), transport: { r in
                if r.url?.path == "/oauth/deauthorize" { throw URLError(.notConnectedToInternet) }
                return try await TrainingPeaksStub.transport(r)
            }, pause: { _ in })
            s.useHelper(TrainingPeaksStub.helper)
            try await Self.connect(s)
            s.disconnect()
            try await Task.sleep(for: .milliseconds(300))
            #expect(s.revokeFailed)
        }
    }

    @Test func anUploadIsTheRidesFITFile() async throws {
        try await Self.withCleanKeychain {
            let seen = LockedBox<[URLRequest]>([])
            let s = Self.service(seen)
            try await Self.connect(s)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tp-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let history = RideHistory(folder: folder)
            // A ride of a workout fetched from TrainingPeaks: the upload completes it.
            let record = StravaUploadTests.record("Box Hill Circuit", workout: "tp-3000000101"), samples = StravaUploadTests.samples(300)
            #expect(history.add(record, samples: samples, sync: false))
            let fit = try #require(history.exportFIT(record))

            let id = try await s.upload(fit: fit, record: record)
            #expect(id == "3000004242")
            let upload = try #require(seen.withLock { $0.first { $0.url?.path == "/v3/file" } })
            #expect(upload.httpMethod == "POST")
            #expect(upload.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
            #expect(upload.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Bikar") == true)
            let body = try #require(try JSONSerialization.jsonObject(with: upload.httpBody ?? Data()) as? [String: Any])
            let file = try #require((body["Data"] as? String).flatMap { Data(base64Encoded: $0) })
            // The file inside is the FIT file, whole: its CRC comes out at zero and it has every second.
            #expect(file == (try Data(contentsOf: fit)))
            #expect(FIT.crc(file) == 0)
            #expect(try FITReader.read(file).count(of: 20) == samples.count)
            #expect(body["Title"] as? String == "Bikar - Workout: Box Hill Circuit")
            #expect(body["UploadClient"] as? String == "Bikar")
            #expect((body["Filename"] as? String)?.hasSuffix(".fit") == true)
            #expect((body["Filename"] as? String)?.dropLast(4).contains(".") == false)
            #expect((body["WorkoutId"] as? NSNumber)?.int64Value == 3_000_000_101)
            #expect(seen.withLock { $0.contains { $0.url?.path == "/v3/status/test-file" } }, "followed until TrainingPeaks read it")
            history.setTrainingPeaksWorkout(record.id, workout: id)
            #expect(history.rides.first?.trainingPeaksWorkoutID == "3000004242")
            s.disconnect()
        }
    }

    @Test func plannedWorkoutsKeepTheirDaysAndSayWhatWasLeftOut() async throws {
        try await Self.withCleanKeychain {
            let d = Self.defaults()
            let s = Self.service(defaults: d)
            await #expect(throws: TrainingPeaks.Failure.notConnected) { _ = try await s.fetchPlanned(ftp: 250) }
            try await Self.connect(s)
            let got = try await s.fetchPlanned(ftp: 250)
            #expect(got.workouts.map(\.workout.id) == ["tp-3000000101", "tp-3000000102"])
            #expect(got.workouts.map(\.workout.name) == ["Openers", "Threshold 2x10"])
            #expect(got.skipped == 1, "the long ride outside has no structure")
            #expect(got.unreadSteps == 1, "the threshold session's heart-rate cool-down")
            #expect(got.workouts[1].workout.note == "Coach: stay seated.")
            let day = try #require(s.day(of: "tp-3000000102"))
            #expect(day.count == 10)
            // After a relaunch, the day is still known.
            #expect(Self.service(defaults: d).day(of: "tp-3000000102") == day)
            s.disconnect()
        }
    }

    @Test func bothCalendarsWorkoutsAreListedTogetherInDateOrder() {
        func w(_ id: String) -> Workout {
            Workout(id: id, name: id, focus: .endurance, summary: "", steps: [WorkoutStep(role: .steady, seconds: 600, from: 0.6, to: 0.6, label: "x")])
        }
        let days = ["icu-1": "2026-11-18", "tp-2": "2026-11-16", "tp-3": "2026-11-18", "icu-4": "2026-11-20"]
        let list = PlannedWorkout.list([w("icu-1"), w("built-x"), w("tp-2"), w("tp-3"), w("import-y"), w("icu-4"), w("tp-5")]) { _, id in days[id] }
        #expect(list.map(\.id) == ["tp-2", "icu-1", "tp-3", "icu-4", "tp-5"], "by day, then calendar; an unknown day last; others aren't planned")
        #expect(list.map(\.source) == [.trainingPeaks, .intervals, .trainingPeaks, .intervals, .trainingPeaks])
        #expect(PlannedSource.of("tp-9") == .trainingPeaks && PlannedSource.of("icu-9") == .intervals && PlannedSource.of("import-9") == nil)
        #expect(PlannedSource.trainingPeaks.name == "TrainingPeaks")
    }
}
