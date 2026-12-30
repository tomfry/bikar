import Foundation
import Testing
@testable import BikarApp
import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Rides follow you between devices through iCloud Drive (RideHistorySync.swift).
@MainActor struct RideSyncTests {
    /// An iCloud container shared by the "devices" in a test.
    final class Store {
        var files: [String: (data: Data, changed: Date)] = [:]
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        func tick() -> Date { clock.addTimeInterval(1); return clock }
    }

    /// One device's view of the shared store.
    @MainActor final class FakeCloud: RideCloud {
        let store: Store
        var isReady = true
        var notDownloaded: Set<String> = []
        init(_ store: Store) { self.store = store }
        func files() -> [String: Date] { store.files.mapValues(\.changed) }
        func read(_ name: String) -> Data? { notDownloaded.contains(name) ? nil : store.files[name]?.data }
        func write(_ data: Data, _ name: String) { store.files[name] = (data, store.tick()) }
        func remove(_ name: String) { store.files[name] = nil }
        func observe(_ onChange: @escaping @MainActor () -> Void) {}
    }

    struct Device {
        let history: RideHistory
        let cloud: FakeCloud
        let sync: RideSync
    }

    func device(_ store: Store, ready: Bool = true) throws -> Device {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rides-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cloud = FakeCloud(store)
        cloud.isReady = ready
        let defaults = UserDefaults(suiteName: "ride-sync-" + UUID().uuidString)!
        let sync = RideSync(cloud: cloud, defaults: defaults)
        let history = RideHistory(folder: folder, sync: sync)
        return Device(history: history, cloud: cloud, sync: sync)
    }

    func ride(_ km: Double = 20) -> (RideRecord, [RideSample]) {
        let r = RideRecord(id: UUID(), date: Date(timeIntervalSince1970: 1_800_000_000), courseName: "Lakeside Loop",
                           courseSubtitle: "Test", courseType: .flat, movingTime: 3600, distance: km * 1000, ascent: 100,
                           avgPower: 200, normalizedPower: 210, maxPower: 400, avgCadence: 90, avgHR: nil, maxHR: nil,
                           kilojoules: 720, tss: 60, intensityFactor: 0.8, ftp: 250, placing: nil, fieldSize: 1,
                           raceTime: nil, results: [], completed: true, stravaActivityID: nil)
        let samples = [RideSample(t: 1, p: 200, c: 90, hr: nil, v: 9, d: 9, e: 0, tw: 200)]
        return (r, samples)
    }

    @Test func aRideSavedOnOneDeviceAppearsOnTheOther() throws {
        let store = Store()
        let mac = try device(store), phone = try device(store)
        let (r, s) = ride()
        mac.history.add(r, samples: s)
        phone.sync.refresh()
        #expect(phone.history.rides.map(\.id) == [r.id])
        #expect(phone.history.samples(for: r.id).count == 1)
    }

    @Test func samplesThatArriveLaterAreFilledIn() throws {
        let store = Store()
        let mac = try device(store), phone = try device(store)
        let (r, s) = ride()
        mac.history.add(r, samples: s)
        phone.cloud.notDownloaded = [RideSync.Name.samples(r.id)]
        phone.sync.refresh()
        #expect(phone.history.has(r.id))
        #expect(phone.history.samples(for: r.id).isEmpty)
        phone.cloud.notDownloaded = []
        phone.sync.refresh()
        #expect(phone.history.samples(for: r.id).count == 1)
    }

    @Test func aDeletedRideGoesEverywhereAndDoesNotComeBack() throws {
        let store = Store()
        let mac = try device(store), phone = try device(store)
        let (r, s) = ride()
        mac.history.add(r, samples: s)
        phone.sync.refresh()
        mac.history.delete(r.id)
        phone.sync.refresh()
        #expect(!phone.history.has(r.id))
        #expect(store.files[RideSync.Name.record(r.id)] == nil)
        // A third device that still had it from a backup doesn't put it back.
        let ipad = try device(store, ready: false)
        ipad.history.receive(r, samples: nil)
        ipad.cloud.isReady = true
        ipad.sync.refresh()
        #expect(!ipad.history.has(r.id))
        #expect(store.files[RideSync.Name.record(r.id)] == nil)
    }

    @Test func ridesFromBeforeSyncAreCopiedUpOnceConnected() throws {
        let store = Store()
        let phone = try device(store, ready: false)
        let (r, s) = ride()
        phone.history.add(r, samples: s)
        #expect(store.files.isEmpty)
        phone.cloud.isReady = true
        phone.sync.refresh()
        #expect(store.files[RideSync.Name.record(r.id)] != nil)
        #expect(store.files[RideSync.Name.samples(r.id)] != nil)
    }

    @Test func aRideDeletedOfflineIsDeletedEverywhereOnceConnected() throws {
        let store = Store()
        let mac = try device(store), phone = try device(store)
        let (r, s) = ride()
        mac.history.add(r, samples: s)
        phone.sync.refresh()
        phone.cloud.isReady = false
        phone.history.delete(r.id)
        phone.cloud.isReady = true
        phone.sync.refresh()
        mac.sync.refresh()
        #expect(!mac.history.has(r.id))
        #expect(!phone.history.has(r.id))
    }

    @Test func aStravaUploadOnOneDeviceShowsOnTheOther() throws {
        let store = Store()
        let mac = try device(store), phone = try device(store)
        let (r, s) = ride()
        phone.history.add(r, samples: s)
        mac.sync.refresh()
        phone.history.setStravaActivity(r.id, activity: 4242)
        mac.sync.refresh()
        #expect(mac.history.rides.first?.stravaActivityID == 4242)
    }

    // MARK: Heart rate never goes to iCloud (App Review Guideline 5.1.3)

    /// A ride with heart rate all through it.
    private func rideWithHeartRate(seconds: Int = 1) -> (RideRecord, [RideSample]) {
        var (r, _) = ride()
        r.avgHR = 141
        r.maxHR = 172
        return (r, (1...seconds).map { RideSample(t: Double($0), p: 200, c: 90, hr: 141, v: 9, d: 9 * Double($0), e: 0, tw: 200) })
    }

    private func heartRateFiles(_ store: Store) -> [String] {
        store.files.filter { RideSync.Shared.hasHeartRate($0.value.data) }.map(\.key)
    }

    @Test func heartRateStaysOnTheDeviceThatRecordedIt() throws {
        let store = Store()
        let mac = try device(store), phone = try device(store)
        let (r, s) = rideWithHeartRate()
        phone.history.add(r, samples: s)
        mac.sync.refresh()
        #expect(store.files.count == 2)
        #expect(heartRateFiles(store).isEmpty)
        #expect(mac.history.rides.first?.avgHR == nil)
        #expect(mac.history.samples(for: r.id).map(\.p) == [200], "everything else goes")
        // The other device changes the ride: the phone takes the change and keeps its heart rate.
        mac.history.setStravaActivity(r.id, activity: 4242)
        phone.sync.refresh()
        mac.history.setStravaActivity(r.id, activity: 4243)
        phone.sync.refresh()
        let own = try #require(phone.history.rides.first)
        #expect(own.stravaActivityID == 4243)
        #expect(own.avgHR == 141 && own.maxHR == 172)
        #expect(phone.history.samples(for: r.id).map(\.hr) == [141])
        #expect(heartRateFiles(store).isEmpty)
    }

    @Test func copiesFromEarlierVersionsLoseTheirHeartRateAndTheDeviceKeepsIt() async throws {
        let store = Store()
        // More files than a refresh looks through at once.
        let rides = (0..<RideSync.filesAtOnce).map { _ in rideWithHeartRate(seconds: 3) }
        for (r, s) in rides {
            store.files[RideSync.Name.record(r.id)] = (try JSONEncoder().encode(r), store.tick())
            store.files[RideSync.Name.samples(r.id)] = (try JSONEncoder().encode(s), store.tick())
        }
        #expect(heartRateFiles(store).count == rides.count * 2)
        let phone = try device(store)
        for _ in 0..<100 where !heartRateFiles(store).isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(heartRateFiles(store).isEmpty)
        #expect(store.files.count == rides.count * 2)
        phone.sync.refresh()
        for (r, _) in rides {
            #expect(phone.history.rides.first { $0.id == r.id }?.maxHR == 172)
            #expect(phone.history.samples(for: r.id).map(\.hr) == [141, 141, 141])
        }
    }

    @Test func aCopyThatHasntDownloadedIsLeftUntilItHas() throws {
        let store = Store()
        let (r, s) = rideWithHeartRate()
        store.files[RideSync.Name.record(r.id)] = (try JSONEncoder().encode(r), store.tick())
        store.files[RideSync.Name.samples(r.id)] = (try JSONEncoder().encode(s), store.tick())
        let phone = try device(store, ready: false)
        phone.cloud.notDownloaded = [RideSync.Name.samples(r.id)]
        phone.cloud.isReady = true
        phone.sync.refresh()
        #expect(heartRateFiles(store) == [RideSync.Name.samples(r.id)])
        phone.cloud.notDownloaded = []
        phone.sync.refresh()
        #expect(heartRateFiles(store).isEmpty)
        #expect(phone.history.samples(for: r.id).map(\.hr) == [141])
    }
}

/// What a phone keeps from the network (NetworkService): lap records on maps it knows, recent and the size of real
/// ones, and the last few weeks' series results, so many each.
struct NetworkKeepsTests {
    private let now = 1_794_000_000.0

    private func lap(_ map: String, at: Double) -> LapMsg {
        LapMsg(map: map, lapTime: 900, at: at, name: "Rider", flag: "", category: "C", avgPower: 200)
    }

    @Test func lapRecordsOnlyForKnownMapsRecentAndSmall() {
        #expect(NetworkService.keeps(lap("london", at: now - 60), raw: Data(count: 300), now: now))
        #expect(!NetworkService.keeps(lap("no-such-map-\(UUID().uuidString)", at: now - 60), raw: Data(count: 300), now: now), "a map nobody has")
        #expect(!NetworkService.keeps(lap("london", at: now - 400 * 86_400), raw: Data(count: 300), now: now), "over a year old")
        #expect(!NetworkService.keeps(lap("london", at: now + 5 * 86_400), raw: Data(count: 300), now: now), "from the future")
        #expect(!NetworkService.keeps(lap("london", at: now - 60), raw: Data(count: 50_000), now: now), "bigger than a lap record is")
        var part = lap("lakeside", at: now - 60)
        part.lapTime = 100
        #expect(!NetworkService.keeps(part, raw: Data(count: 300), now: now), "the last kilometre isn't a lap")
        let kept = NetworkService.keptRecords([
            "lakeside": [LapRecord(key: "a", name: "A", flag: "", category: "C", lapTime: 100, at: now - 60, raw: Data(count: 300))],
            "london": [LapRecord(key: "a", name: "A", flag: "", category: "C", lapTime: 900, at: now - 60, raw: Data(count: 300))],
            "junk": [LapRecord(key: "b", name: "B", flag: "", category: "C", lapTime: 900, at: now - 60, raw: Data(count: 300))],
        ], now: now)
        #expect(Set(kept.keys) == ["london"])
    }

    @Test func seriesResultsOnlyForRecentSeriesAndCapped() {
        let date = Date(timeIntervalSince1970: now)
        let thisWeek = EventCalendar.series(at: date)
        let old = EventCalendar.series(at: date.addingTimeInterval(-100 * 86_400))
        func result(_ i: Int) -> ResultMsg {
            ResultMsg(race: UInt64(i), map: "london", mode: "scratch", name: "R\(i)", flag: "", category: "C", laps: 1, place: 1,
                                points: 0, avgPower: 200, best20: 200, best5: 200, series: thisWeek)
        }
        var big: [String: ResultMsg] = [:]
        for i in 0..<(NetworkService.maxSeriesResults + 50) { big["k|\(i)"] = result(i) }
        let kept = NetworkService.keptSeries([thisWeek: big, old: ["k|1": result(1)], "W99": ["k|1": result(1)]], now: date)
        #expect(Set(kept.keys) == [thisWeek])
        #expect(kept[thisWeek]?.count == NetworkService.maxSeriesResults)
    }
}
