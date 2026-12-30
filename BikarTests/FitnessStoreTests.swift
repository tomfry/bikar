import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The app's fitness store (Storage/FitnessStore.swift): rides' analyses, stress from heart rate, threshold changes in
/// the progress ledger (and synced through it), the rise to confirm and turning it down, and new bests after a ride.
@MainActor
struct FitnessStoreTests {
    let folders = TempFolders()

    private func record(daysAgo: Double, ftp: Double = 250, tss: Double = 60, np: Double = 220, bests: [Int: Double]? = nil,
                        estimate: Double? = nil) -> RideRecord {
        RideRecord(id: UUID(), date: Date().addingTimeInterval(-daysAgo * 86_400), courseName: "Test Road", courseSubtitle: "Workout",
                   courseType: .intervals, movingTime: 3600, distance: 30_000, ascent: 100, avgPower: np - 10, normalizedPower: np,
                   maxPower: 500, avgCadence: 88, avgHR: nil, maxHR: nil, kilojoules: 700, tss: tss, intensityFactor: np / ftp,
                   ftp: ftp, placing: nil, fieldSize: 1, raceTime: nil, results: [], completed: true, powerBests: bests,
                   ftpEstimate: estimate)
    }

    private func samples(watts: Double, heart: Int?, seconds: Int) -> [RideSample] {
        (0..<seconds).map { RideSample(t: Double($0 + 1), p: Int(watts), c: watts > 0 ? 90 : 0, hr: heart, v: 8, d: Double($0) * 8, e: 0, tw: 0) }
    }

    private func make() -> (FitnessStore, RideHistory, ProgressStore, UserDefaults) {
        let folder = folders.make()
        let history = RideHistory(folder: folder.appendingPathComponent("Rides"), sync: nil)
        let progress = ProgressStore(folder: folder, device: "phone", cloud: nil)
        let defaults = UserDefaults(suiteName: "fitness-\(UUID().uuidString)")!
        let store = FitnessStore(history: history, progress: progress, folder: folder, defaults: defaults)
        store.profile = { RiderProfile(ftp: 250, weightKg: 70, maxHR: 190) }
        return (store, history, progress, defaults)
    }

    @Test func aRideWithoutPowerGetsItsStressFromHeartRate() {
        let (store, history, _, _) = make()
        var r = record(daysAgo: 1, tss: 0, np: 0)
        r.avgPower = 0
        let hr = samples(watts: 0, heart: 171, seconds: 3600)  // 90% of 190: threshold heart rate
        #expect(history.add(r, samples: hr, sync: false))
        store.analyse(r, samples: hr)
        let s = store.stress(r)
        #expect(s.source == .heart)
        #expect(abs(s.tss - 100) < 0.5)
        let ride = store.trainingRides.first
        #expect(ride?.heartBased == true)
        #expect(abs((ride?.tss ?? 0) - 100) < 0.5)
        #expect(store.model.today.fitness > 0)
    }

    @Test func analysesAreKeptAndWorkedOutForOlderRides() async throws {
        let folder = folders.make()
        let history = RideHistory(folder: folder.appendingPathComponent("Rides"), sync: nil)
        let progress = ProgressStore(folder: folder, device: "phone", cloud: nil)
        let r = record(daysAgo: 3)
        #expect(history.add(r, samples: samples(watts: 200, heart: 140, seconds: 600), sync: false))
        // A ride saved before the store existed: worked out from its samples on disk.
        let store = FitnessStore(history: history, progress: progress, folder: folder, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.profile = { RiderProfile(ftp: 250, maxHR: 190) }
        #expect(store.analysis(for: r.id) == nil)
        store.catchUp()
        for _ in 0..<200 where store.catchingUp { try await Task.sleep(for: .milliseconds(20)) }
        let a = try #require(store.analysis(for: r.id))
        #expect(a.bests[600] == 200)
        #expect(a.powerZones[2] == 600, "200 W of 250 is tempo")
        // Kept: a new store reads it back without working anything out.
        let again = FitnessStore(history: history, progress: progress, folder: folder, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        #expect(again.analysis(for: r.id) == a)
        // A deleted ride's analysis goes.
        history.delete(r.id)
        again.catchUp()
        #expect(again.analysis(for: r.id) == nil)
    }

    /// The maximum heart rate's stepper goes up a beat a tap: the analyses end up at the last of them.
    @Test func analysesFollowAMaximumHeartRateChangedWhileCatchingUp() async throws {
        let (store, history, _, _) = make()
        let r = record(daysAgo: 3)
        #expect(history.add(r, samples: samples(watts: 200, heart: 140, seconds: 600), sync: false))
        store.catchUp()
        store.profile = { RiderProfile(ftp: 250, weightKg: 70, maxHR: 194) }
        store.catchUp()
        for _ in 0..<200 where store.catchingUp { try await Task.sleep(for: .milliseconds(20)) }
        #expect(store.analysis(for: r.id)?.maxHR == 194)
    }

    @Test func thresholdChangesAreKeptInTheLedgerAndSynced() {
        let cloud = MemoryCloud()
        let folderA = folders.make(), folderB = folders.make()
        let historyA = RideHistory(folder: folderA.appendingPathComponent("Rides"), sync: nil)
        let progressA = ProgressStore(folder: folderA, device: "phone", cloud: cloud)
        let progressB = ProgressStore(folder: folderB, device: "pad", cloud: cloud)
        let a = FitnessStore(history: historyA, progress: progressA, folder: folderA, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        a.ftpChanged(to: 255, source: .manual)
        a.ftpChanged(to: 260, source: .manual)  // moments later: the same change
        a.ftpChanged(to: 270, source: .test)
        #expect(a.ftpHistory.changes.map(\.watts) == [260, 270])
        #expect(a.ftpHistory.lastSet?.source == .test)
        // The other device sees them through the ledger.
        progressB.cloudDidChange()
        #expect(Set(progressB.progress.ftpChanges.values.map(\.watts)) == [260, 270])
    }

    @Test func aRiseIsSuggestedUntilTurnedDownOrTaken() {
        let (store, history, _, defaults) = make()
        // A ride whose best 20 minutes was 280 W: 266 W is 95% of it, over 2% above 250.
        let r = record(daysAgo: 2, bests: [1200: 280, 60: 380])
        #expect(history.add(r, samples: [], sync: false))
        #expect(store.rise?.watts == 266)
        store.decline(store.rise!)
        #expect(store.rise == nil)
        #expect(defaults.double(forKey: "bikar.ftpRiseDeclined") == 266)
        // A bigger effort since: offered again.
        #expect(history.add(record(daysAgo: 1, bests: [1200: 292]), samples: [], sync: false))
        #expect(store.rise?.watts == 277)
        // Taken: set now, so the efforts before it no longer count.
        store.ftpChanged(to: 277, source: .detected)
        #expect(store.rise == nil)
        #expect(store.declinedRise == nil)
    }

    @Test func aRideSetsNewBestsAgainstTheRidesBeforeIt() {
        let (store, history, _, _) = make()
        let old = record(daysAgo: 200, bests: [60: 400, 300: 300])
        let recent = record(daysAgo: 30, bests: [60: 350, 300: 290])
        for r in [old, recent] { #expect(history.add(r, samples: [], sync: false)) }
        let now = record(daysAgo: 0, bests: [60: 380, 300: 310, 1200: 260])
        let bests = store.newBests(now, bests: now.powerBests ?? [:])
        let byLength = Dictionary(uniqueKeysWithValues: bests.map { ($0.duration, $0) })
        #expect(byLength[60]?.allTime == false, "380 beats the 90 days' 350, not the old 400")
        #expect(byLength[60]?.previous == 350)
        #expect(byLength[300]?.allTime == true)
        #expect(byLength[300]?.previous == 300)
        #expect(byLength[1200]?.allTime == true)
        #expect(byLength[1200]?.previous == nil, "the first ride long enough")
        // The very first ride sets no "bests": there's nothing to beat.
        let (fresh, _, _, _) = make()
        #expect(fresh.newBests(now, bests: [60: 380]).isEmpty)
    }

    @Test func historyIsReadBackFromOlderRides() {
        let (store, history, _, _) = make()
        for r in [record(daysAgo: 40, ftp: 240), record(daysAgo: 30, ftp: 240, estimate: 252), record(daysAgo: 20, ftp: 252)] {
            #expect(history.add(r, samples: [], sync: false))
        }
        let h = store.ftpHistory
        #expect(h.changes.map(\.watts) == [240, 252])
        #expect(h.changes.map(\.source) == [.ridden, .test])
        #expect(store.model.ftpSetOn != nil)
    }
}
