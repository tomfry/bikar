import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld
@testable import BikarUI

/// intervals.icu and Apple Health in the app (Services/IntervalsService.swift, Services/AppleHealth.swift), against
/// recorded replies: never a real account. Whatever key the device had before is put back afterwards.
@MainActor
@Suite(.serialized)
struct LinksAppTests {
    /// A made-up key of the right shape, belonging to nobody.
    static let key = "madeupkeymadeupkey1234"

    /// intervals.icu as recorded: athlete i123456 with the made-up key, everything else refused.
    static func recorded(seen: LockedBox<[URLRequest]>? = nil) -> IntervalsICU.Transport {
        let good = IntervalsICU.Credentials(apiKey: key, athleteID: "i123456")!.authorization
        return { r in
            seen?.withLock { $0.append(r) }
            guard r.value(forHTTPHeaderField: "Authorization") == good else { return (Data(#"{"error":"Unauthorized"}"#.utf8), 401) }
            switch r.url?.path {
            case "/api/v1/athlete/i123456": return (Data(#"{"id":"i123456","name":"Test Rider"}"#.utf8), 200)
            case "/api/v1/athlete/i123456/activities": return (Data(#"{"icu_athlete_id":"i123456","id":"i4242","activities":[{"id":"i4242"}]}"#.utf8), 200)
            case "/api/v1/athlete/i123456/events":
                let zwo = """
                <workout_file><name>Openers</name><workout><Warmup Duration="900" PowerLow="0.5" PowerHigh="0.7"/>
                <IntervalsT Repeat="3" OnDuration="60" OffDuration="120" OnPower="1.2" OffPower="0.5"/>
                <Cooldown Duration="600" PowerLow="0.6" PowerHigh="0.4"/></workout></workout_file>
                """
                let json = #"[{"id":9001,"start_date_local":"2026-11-18T00:00:00","category":"WORKOUT","type":"Ride","name":"Openers","workout_file_base64":"\#(Data(zwo.utf8).base64EncodedString())"}]"#
                return (Data(json.utf8), 200)
            default: return (Data(#"{"error":"Not found"}"#.utf8), 404)
            }
        }
    }

    /// Runs `body` with the Keychain's intervals.icu entries cleared, and puts back whatever was there.
    static func withCleanKeychain(_ body: () async throws -> Void) async rethrows {
        let saved = (Keychain.get(Keychain.Key.intervalsKey), Keychain.get(Keychain.Key.intervalsAthlete))
        Keychain.set(nil, Keychain.Key.intervalsKey)
        Keychain.set(nil, Keychain.Key.intervalsAthlete)
        defer {
            Keychain.set(saved.0, Keychain.Key.intervalsKey)
            Keychain.set(saved.1, Keychain.Key.intervalsAthlete)
        }
        try await body()
    }

    static func defaults() -> UserDefaults { UserDefaults(suiteName: "bikar-links-\(UUID().uuidString)")! }

    /// A calendar that gives the same event twice is read without trouble.
    @Test func theSameEventTwiceIsNoTrouble() async throws {
        try await Self.withCleanKeychain {
            let recorded = Self.recorded()
            let s = IntervalsService(defaults: Self.defaults(), transport: { r in
                let (data, status) = try await recorded(r)
                guard r.url?.path.hasSuffix("/events") == true else { return (data, status) }
                let one = String(decoding: data, as: UTF8.self).dropFirst().dropLast()
                return (Data("[\(one),\(one)]".utf8), status)
            })
            try await s.connect(apiKey: Self.key, athleteID: "i123456")
            _ = try await s.fetchPlanned(ftp: 250)
            #expect(s.day(of: "\(IntervalsICU.workoutPrefix)9001") == "2026-11-18")
            s.disconnect()
        }
    }

    @Test func theKeyIsKeptOnlyWhenIntervalsAcceptsIt() async throws {
        try await Self.withCleanKeychain {
            let s = IntervalsService(defaults: Self.defaults(), transport: Self.recorded())
            await #expect(throws: IntervalsICU.Failure.refusedKey) { try await s.connect(apiKey: "wrongwrongwrong", athleteID: "i123456") }
            #expect(!s.isConnected)
            #expect(Keychain.get(Keychain.Key.intervalsKey) == nil, "a refused key isn't kept")
            await #expect(throws: IntervalsICU.Failure.notSetUp) { try await s.connect(apiKey: Self.key, athleteID: "someone") }

            try await s.connect(apiKey: "  \(Self.key)\n", athleteID: "123456")
            #expect(s.isConnected)
            #expect(s.athleteName == "Test Rider")
            #expect(s.athleteID == "i123456")
            #expect(Keychain.get(Keychain.Key.intervalsKey) == Self.key, "trimmed, and in the Keychain")
            s.disconnect()
            #expect(!s.isConnected && s.athleteName == nil)
            #expect(Keychain.get(Keychain.Key.intervalsKey) == nil && Keychain.get(Keychain.Key.intervalsAthlete) == nil)
        }
    }

    /// A ride's results offer Share your ride (Strava, intervals.icu, Health, the file); a demo-bike ride's don't, as
    /// it's never saved and has nothing to share.
    @Test func onlyARealRideOffersSharing() throws {
        let ride = RideRecord(id: UUID(), date: Date(), courseName: "Test", courseSubtitle: "", courseType: .rolling,
                              movingTime: 600, distance: 5000, ascent: 0, avgPower: 200, normalizedPower: 200, maxPower: 400,
                              avgCadence: 90, kilojoules: 120, tss: 15, intensityFactor: 0.8, ftp: 250, fieldSize: 1, results: [], completed: true)
        #expect(RideSummaryView.offersSharing(ride))
        // A ride saved before the mark existed reads as a real ride.
        let saved = try JSONDecoder().decode(RideRecord.self, from: JSONEncoder().encode(ride))
        #expect(saved.demo == nil && RideSummaryView.offersSharing(saved))
        var demo = ride
        demo.demo = true
        #expect(!RideSummaryView.offersSharing(demo))
    }

    @Test func anUploadIsTheRidesFITFile() async throws {
        try await Self.withCleanKeychain {
            let seen = LockedBox<[URLRequest]>([])
            let s = IntervalsService(defaults: Self.defaults(), transport: Self.recorded(seen: seen))
            try await s.connect(apiKey: Self.key, athleteID: "i123456")
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("links-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let history = RideHistory(folder: folder)
            let record = StravaUploadTests.record("Box Hill Circuit"), samples = StravaUploadTests.samples(300)
            #expect(history.add(record, samples: samples, sync: false))
            let fit = try #require(history.exportFIT(record))
            #expect(fit.pathExtension == "fit")

            let id = try await s.upload(fit: fit, record: record)
            #expect(id == "i4242")
            let upload = try #require(seen.withLock { $0.last })
            #expect(upload.httpMethod == "POST" && upload.url?.path == "/api/v1/athlete/i123456/activities")
            let query = URLComponents(url: upload.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(query.first { $0.name == "name" }?.value == "Bikar - Box Hill Circuit")
            #expect(query.first { $0.name == "external_id" }?.value == "bikar-\(record.id.uuidString)")
            #expect(!upload.url!.absoluteString.contains(Self.key), "the key never goes in an address")
            // The file inside the form is the FIT file, whole: its CRC comes out at zero and it has every second.
            let body = try #require(upload.httpBody)
            let start = try #require(body.range(of: Data("\r\n\r\n".utf8))).upperBound
            let end = try #require(body.range(of: Data("\r\n--".utf8), options: .backwards)).lowerBound
            let file = body.subdata(in: start..<end)
            #expect(file == (try Data(contentsOf: fit)))
            #expect(FIT.crc(file) == 0)
            #expect(try FITReader.read(file).count(of: 20) == samples.count)
            history.setIntervalsActivity(record.id, activity: id)
            #expect(history.rides.first?.intervalsActivityID == "i4242")
            s.disconnect()
        }
    }

    @Test func plannedWorkoutsKeepTheirDays() async throws {
        try await Self.withCleanKeychain {
            let d = Self.defaults()
            let s = IntervalsService(defaults: d, transport: Self.recorded())
            await #expect(throws: IntervalsICU.Failure.notSetUp) { _ = try await s.fetchPlanned(ftp: 250) }
            try await s.connect(apiKey: Self.key, athleteID: "i123456")
            let got = try await s.fetchPlanned(ftp: 250)
            #expect(got.workouts.map(\.workout.id) == ["icu-9001"])
            #expect(got.workouts.first?.workout.name == "Openers")
            #expect(s.day(of: "icu-9001") == "2026-11-18")
            // After a relaunch, the day is still known.
            #expect(IntervalsService(defaults: d, transport: Self.recorded()).day(of: "icu-9001") == "2026-11-18")
            let title = IntervalsService.dayTitle("2026-11-18")
            #expect(!title.isEmpty && title != "2026-11-18")
            // Read as the Gregorian day it is, whatever calendar the device keeps.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .current
            let day = try #require(IntervalsService.date(ofDay: "2026-11-18"))
            #expect(gregorian.dateComponents([.year, .month, .day], from: day) == DateComponents(year: 2026, month: 11, day: 18))
            #expect(IntervalsService.date(ofDay: "soon") == nil)
            s.disconnect()
        }
    }

    @Test func healthsWeightIsOfferedUntilTheRiderSaysNo() {
        let h = HealthService(defaults: Self.defaults())
        #if targetEnvironment(macCatalyst)
        #expect(!h.isAvailable, "a Mac has no Health store")
        #endif
        #expect(h.weightOffer(profileKg: 78) == nil)
        h.pretendWeight(76.43)
        #expect(h.weightOffer(profileKg: 78) == 76.4)
        #expect(h.weightOffer(profileKg: 76.5) == nil, "close enough already")
        h.declineWeight()
        #expect(h.weightOffer(profileKg: 78) == nil, "the same reading isn't offered again")
        h.pretendWeight(75, measured: Date())
        #expect(h.weightOffer(profileKg: 78) == 75, "a newer one is")
    }

    /// Only where Health has said yes (a simulator LinksUITests ran on with BIKAR_LINKS_ALLOW_HEALTH=1): a ride goes in
    /// once, and the second time Health has it already.
    @Test func aRideSavedToHealthIsThereOnce() async throws {
        let h = HealthService(defaults: Self.defaults())
        guard h.canSave else { return }
        var r = StravaUploadTests.record("Health check", seconds: 600)
        r.date = Date().addingTimeInterval(-3600)
        #expect(try await h.save(r, samples: StravaUploadTests.samples(600)))
        #expect(h.isSaved(r.id))
        #expect(try await !h.save(r, samples: StravaUploadTests.samples(600)), "already in Health")
    }

    @Test func aRideIsntSavedToHealthWithoutLeave() async {
        let h = HealthService(defaults: Self.defaults())
        guard !h.canSave else { return }   // a simulator someone has said yes on: nothing to check here
        await #expect(throws: (any Error).self) { try await h.save(StravaUploadTests.record(), samples: StravaUploadTests.samples(60)) }
        #expect(!h.isSaved(UUID()))
    }
}
