import Foundation
import HealthKit
import Testing
@testable import BikarApp
@testable import BikarCore

/// Sending rides out when things go wrong on the way (Services/PendingUploads.swift, Strava.swift): never the same ride
/// twice, never a lost one, and never another account's tokens. Against stand-ins: no real account, and whatever sign-in
/// the device had is put back.
@MainActor
@Suite(.serialized)
struct PendingUploadTests {
    static func defaults() -> UserDefaults { UserDefaults(suiteName: "bikar-pending-\(UUID().uuidString)")! }

    static func withCleanKeychain(_ body: () async throws -> Void) async rethrows {
        let saved = Keychain.get(Keychain.Key.stravaTokens)
        Keychain.set(nil, Keychain.Key.stravaTokens)
        defer { Keychain.set(saved, Keychain.Key.stravaTokens) }
        try await body()
    }

    static func tokens(_ name: String, expiresIn: Double = 3600) -> String {
        let t = StravaService.Tokens(access: "\(name)-access", refresh: "\(name)-refresh", expiresAt: Date().timeIntervalSince1970 + expiresIn,
                                     athlete: name, clientID: "1", viaHelper: true)
        return String(decoding: try! JSONEncoder().encode(t), as: UTF8.self)
    }

    static func fit() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).fit")
        try Data("fit".utf8).write(to: url)
        return url
    }

    // MARK: Duplicates

    @Test func aDuplicateIsFoundHoweverStravaSaysIt() {
        #expect(StravaService.duplicateActivity("ride.fit duplicate of activity 12345678") == 12345678)
        #expect(StravaService.duplicateActivity("ride.fit duplicate of <a href='/activities/987' target='_blank'>Morning Ride 2</a>") == 987)
        #expect(StravaService.duplicateActivity(#"{"id":1,"error":"ride.fit duplicate of \u003ca href='\/activities\/987'\u003eRide\u003c\/a\u003e"}"#) == 987)
        #expect(StravaService.duplicateActivity("Bad Request: /activities/987 is private") == nil)
        #expect(StravaService.duplicateActivity("duplicate of something else") == nil)
    }

    @Test(arguments: [400, 409]) func aRideStravaRefusesAsADuplicateIsDone(_ status: Int) async throws {
        try await Self.withCleanKeychain {
            Keychain.set(Self.tokens("a"), Keychain.Key.stravaTokens)
            let pending = PendingUploads(defaults: Self.defaults())
            let s = StravaService(defaults: Self.defaults(), transport: { _ in
                (Data(#"{"message":"Bad Request","error":"ride.fit duplicate of activity 4242"}"#.utf8), status)
            }, uploads: pending)
            let fit = try Self.fit()
            let activity = try await s.upload(fit: fit, record: StravaUploadTests.record())
            #expect(activity == 4242)
            #expect(pending.entries.isEmpty)
        }
    }

    // MARK: Trying again

    @Test func anUploadCutOffIsKeptAndARefusedOneIsnt() async throws {
        try await Self.withCleanKeychain {
            Keychain.set(Self.tokens("a"), Keychain.Key.stravaTokens)
            let pending = PendingUploads(defaults: Self.defaults()), ride = StravaUploadTests.record(), fit = try Self.fit()
            let reply = LockedBox<Result<(Data, Int), Error>>(.failure(URLError(.networkConnectionLost)))
            let during = LockedBox(0)
            let s = StravaService(defaults: Self.defaults(), transport: { _ in
                let kept = await pending.entries.count
                during.withLock { $0 = kept }
                return try reply.withLock { $0 }.get()
            }, uploads: pending)
            await #expect(throws: URLError.self) { _ = try await s.upload(fit: fit, record: ride) }
            #expect(during.withLock { $0 } == 1, "kept before it starts, in case the app closes on the way")
            #expect(pending.entries.map(\.ride) == [ride.id] && pending.entries[0].tries == 1)
            reply.withLock { $0 = .success((Data("busy".utf8), 503)) }
            await #expect(throws: StravaService.Failure.self) { _ = try await s.upload(fit: fit, record: ride) }
            #expect(pending.entries.first?.tries == 2)
            reply.withLock { $0 = .success((Data("not a ride".utf8), 400)) }
            await #expect(throws: StravaService.Failure.self) { _ = try await s.upload(fit: fit, record: ride) }
            #expect(pending.entries.isEmpty, "Strava said no: not tried again")
        }
    }

    @Test func triesGetFurtherApartAndStop() {
        let clock = LockedBox(1_000_000.0)
        let d = Self.defaults(), ride = UUID()
        let p = PendingUploads(defaults: d, now: { clock.withLock { $0 } })
        p.tried(ride, .strava)
        #expect(p.due().isEmpty, "not straight away: the first may still be on its way")
        clock.withLock { $0 += 121 }
        #expect(p.due().map(\.ride) == [ride])
        #expect(PendingUploads(defaults: d, now: { clock.withLock { $0 } }).due().count == 1, "after a relaunch too")
        p.tried(ride, .strava)
        clock.withLock { $0 += 121 }
        #expect(p.due().isEmpty)
        clock.withLock { $0 += 120 }
        #expect(p.due().count == 1)
        clock.withLock { $0 += PendingUploads.longest }
        #expect(p.due().isEmpty && p.entries.isEmpty, "a week on, it's left to the rider")
        for _ in 0..<PendingUploads.mostTries { p.tried(ride, .strava) }
        clock.withLock { $0 += 86_400 }
        #expect(p.due().isEmpty && p.entries.isEmpty)
        p.tried(ride, .strava)
        p.tried(ride, .trainingPeaks)
        p.forget(.strava)
        #expect(p.entries.map(\.service) == [.trainingPeaks])
    }

    /// intervals.icu: how it treats a second copy isn't known, so only a request that never left is kept.
    @Test func intervalsIsTriedAgainOnlyWhenNothingWasSent() async throws {
        try await LinksAppTests.withCleanKeychain {
            let failing = LockedBox<URLError.Code?>(nil)
            let pending = PendingUploads(defaults: Self.defaults()), ride = StravaUploadTests.record(), fit = try Self.fit()
            let recorded = LinksAppTests.recorded()
            let s = IntervalsService(defaults: Self.defaults(), transport: { r in
                if let code = failing.withLock({ $0 }) { throw URLError(code) }
                return try await recorded(r)
            }, pending: pending)
            try await s.connect(apiKey: LinksAppTests.key, athleteID: "i123456")
            failing.withLock { $0 = .timedOut }
            await #expect(throws: IntervalsICU.Failure.offline) { _ = try await s.upload(fit: fit, record: ride) }
            #expect(pending.entries.isEmpty, "it may have got there")
            failing.withLock { $0 = .notConnectedToInternet }
            await #expect(throws: IntervalsICU.Failure.offline) { _ = try await s.upload(fit: fit, record: ride) }
            #expect(pending.entries.map(\.ride) == [ride.id])
            failing.withLock { $0 = nil }
            let activity = try await s.upload(fit: fit, record: ride)
            #expect(activity == "i4242")
            #expect(pending.entries.isEmpty)
            s.disconnect()
        }
    }

    // MARK: Signing in

    @Test func onlyTheReplyToThisSignInCounts() {
        func ok(_ s: String, to r: String = StravaService.redirectURI) -> Bool { StravaService.isReply(URL(string: s)!, to: r, state: "abc") }
        #expect(ok("bikar://localhost?state=abc&code=1&scope=read"))
        #expect(!ok("bikar://localhost?code=1"), "no state")
        #expect(!ok("bikar://localhost?state=abd&code=1"), "another sign-in's")
        #expect(!ok("bikar://localhost?state=abc&state=x&code=1"))
        #expect(!ok("bikar://race?state=abc&code=1"), "another address")
        #expect(StravaService.newState() != StravaService.newState() && StravaService.newState().count >= 32)
    }

    @Test func aStravaCallbackWithoutItsStateIsRefused() async throws {
        try await Self.withCleanKeychain {
            let asked = LockedBox(0)
            let s = StravaService(defaults: Self.defaults(), transport: { r in
                if r.httpMethod == "POST" {
                    asked.withLock { $0 += 1 }
                    return (Data(#"{"access_token":"x","refresh_token":"y","expires_at":4000000000}"#.utf8), 200)
                }
                return (Data(#"{"client_id":"1"}"#.utf8), 200)
            }, uploads: PendingUploads(defaults: Self.defaults()))
            _ = try await s.authorizeURL()
            await #expect(throws: StravaService.Failure.self) { try await s.completeAuthorization(URL(string: "bikar://localhost?code=theirs")!) }
            #expect(asked.withLock { $0 } == 0 && !s.isConnected, "the code goes nowhere")
            guard !s.usesOwnApp else { return }
            let page = try await s.authorizeURL()
            let state = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value)
            try await s.completeAuthorization(URL(string: "bikar://localhost?code=mine&state=\(state)")!)
            #expect(s.isConnected)
        }
    }

    /// A refresh under way when the rider disconnects and signs in to another account: its answer, a yes or a no, belongs
    /// to the old account.
    @Test(arguments: [200, 400]) func aLateRefreshLeavesANewerSignInAlone(_ status: Int) async throws {
        try await Self.withCleanKeychain {
            Keychain.set(Self.tokens("old", expiresIn: -10), Keychain.Key.stravaTokens)
            let (started, start) = AsyncStream<Void>.makeStream()
            let (released, release) = AsyncStream<Void>.makeStream()
            let s = StravaService(defaults: Self.defaults(), transport: { r in
                let body = String(decoding: r.httpBody ?? Data(), as: UTF8.self)
                if body.contains(#""action":"refresh""#) {
                    start.yield()
                    for await _ in released { break }
                    return (Data((status == 200 ? #"{"access_token":"old2","refresh_token":"old2-refresh","expires_at":4000000000}"#
                                  : #"{"from":"strava","message":"invalid"}"#).utf8), status)
                }
                if body.contains(#""action":"code""#) { return (Data(#"{"access_token":"new","refresh_token":"new-refresh","expires_at":4000000000}"#.utf8), 200) }
                return (Data(#"{"client_id":"1"}"#.utf8), 200)
            }, uploads: PendingUploads(defaults: Self.defaults()))
            guard !s.usesOwnApp else { return }
            let fit = try Self.fit()
            let upload = Task { try await s.upload(fit: fit, record: StravaUploadTests.record()) }
            for await _ in started { break }
            s.disconnect()
            let page = try await s.authorizeURL()
            let state = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value)
            try await s.completeAuthorization(URL(string: "bikar://localhost?code=mine&state=\(state)")!)
            release.yield()
            await #expect(throws: StravaService.Failure.self) { _ = try await upload.value }
            #expect(s.tokens?.access == "new" && s.tokens?.refresh == "new-refresh")
        }
    }

    // MARK: Apple Health

    @Test func onlyReadingsTheRiderAllowsAreSaved() {
        let now = Date()
        func sample(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) -> HKSample {
            HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: 100), start: now, end: now)
        }
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let all = [sample(.heartRate, perMinute), sample(.cyclingPower, .watt()), sample(.heartRate, perMinute)]
        let kept = HealthService.allowed(all) { $0 != HKQuantityType(.heartRate) }
        #expect(kept.map(\.sampleType) == [HKQuantityType(.cyclingPower)])
    }

    // MARK: The privacy manifest

    @Test func theAppCarriesItsPrivacyManifest() throws {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let d = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        #expect(d["NSPrivacyTracking"] as? Bool == false)
        let reasons = Dictionary(uniqueKeysWithValues: try #require(d["NSPrivacyAccessedAPITypes"] as? [[String: Any]]).map {
            ($0["NSPrivacyAccessedAPIType"] as? String ?? "", $0["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
        })
        #expect(reasons == ["NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"], "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1"],
                            "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"]])
    }
}
