import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A stand-in for the node: what the ledger feed writes to its outbox.
final class FakeLedger: LedgerWriter {
    let writer: Data
    let ledgerNetwork: String
    var ridden: [RiddenMsg] = []
    var laps: [LapMsg] = []

    init(writer: Data = Data(repeating: 7, count: 32), network: String = BikarNetwork.test) {
        self.writer = writer
        ledgerNetwork = network
    }

    func record(_ r: RiddenMsg) -> Data? {
        ridden.append(r)
        return Data(r.key.utf8)
    }

    func recordBest(_ lap: LapMsg) -> Data? {
        laps.append(lap)
        return Data(lap.map.utf8)
    }
}

/// The course log and the ledger in the app (docs/ledger.md): a saved ride feeding the rider's log, the log syncing
/// between devices, the records written from it when the node runs (and not with Count my rides off), the marks that
/// keep them from being written twice, and what a course's card says.
@Suite(.serialized) @MainActor
struct CourseLogTests {
    let folders = TempFolders()
    let design = MapLibrary.all[0]

    /// A saved ride on a built-in course: so many metres, and the lap lines it crossed.
    private func facts(metres: Double, laps: Int?, on design: RouteDesign? = MapLibrary.all[0]) -> ProgressStore.RideFacts {
        var f = sampleFacts(distance: metres)
        f.record.movingTime = 40 * 60
        f.designID = design?.id
        f.wholeLaps = laps
        return f
    }

    private func ride(laps: Int, extra: Double = 0.3, end: Date = Date()) throws -> CourseRide {
        let length = MapLap.of(design).length
        return try #require(CourseCounting.ride(facts(metres: length * (Double(laps) + extra), laps: laps), design: design,
                                                samples: Data("samples".utf8), end: end))
    }

    private var names: (map: String, course: String) { RiddenMsg.names(of: design) }

    // MARK: Feeding the log

    @Test func aSavedRideWithAWholeLapGoesIntoTheLog() throws {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        let first = try ride(laps: 2)
        #expect(first.laps == 2 && first.proof.laps == 2)
        #expect(first.proof.samples == RideProof.hash(Data("samples".utf8)), "the same proof a rating makes")
        #expect(first.map == names.map && first.course == names.course && first.version == MapLap.of(design).physicsHash)
        let msg = try #require(store.count(first))
        #expect(msg.rides == 1 && msg.laps == 2 && msg.isPlausible)
        store.count(try ride(laps: 1))
        let totals = store.progress.courses.totals(map: names.map, course: names.course)
        #expect(totals.rides == 2 && totals.laps == 3)
        // Kept with the rest of progress: a new store on the same folder has it.
        let folder = folders.make()
        let a = ProgressStore(folder: folder, device: "phone", cloud: nil)
        a.count(try ride(laps: 1))
        let b = ProgressStore(folder: folder, device: "phone", cloud: nil)
        #expect(b.progress.courses.totals(map: names.map, course: names.course).rides == 1)
    }

    @Test func noWholeLapOrNoMapCountsNothing() throws {
        let length = MapLap.of(design).length
        let none = Date()
        #expect(CourseCounting.ride(facts(metres: length * 0.8, laps: 0), design: design, samples: nil, end: none) == nil)
        #expect(CourseCounting.ride(facts(metres: length * 3, laps: nil), design: design, samples: nil, end: none) == nil,
                "a generated course, or an older checkpoint")
        #expect(CourseCounting.ride(facts(metres: length * 3, laps: 3, on: nil), design: nil, samples: nil, end: none) == nil)
        // A proof never claims more laps than the ride crossed lap lines for (a workout started part way round).
        let partWay = try #require(CourseCounting.ride(facts(metres: length * 2.2, laps: 1), design: design, samples: nil, end: none))
        #expect(partWay.laps == 1 && partWay.proof.laps == 1)
    }

    @Test func wholeLapsAreLapLineToLapLine() {
        #expect(CourseCounting.wholeLaps(from: 0, to: 2_500, lapLength: 1_000) == 2)
        #expect(CourseCounting.wholeLaps(from: 300, to: 2_500, lapLength: 1_000) == 1, "started part way round")
        #expect(CourseCounting.wholeLaps(from: 0, to: 999.5, lapLength: 1_000) == 1, "a metre's grace at the line")
        #expect(CourseCounting.wholeLaps(from: 1_000.5, to: 2_000, lapLength: 1_000) == 1)
        #expect(CourseCounting.wholeLaps(from: 0, to: 900, lapLength: 1_000) == 0)
        #expect(CourseCounting.wholeLaps(from: 500, to: 100, lapLength: 1_000) == 0)
        #expect(CourseCounting.wholeLaps(from: 0, to: 5_000, lapLength: 0) == 0)
    }

    @Test func theLogSyncsBetweenDevices() throws {
        let cloud = MemoryCloud()
        let phone = ProgressStore(folder: folders.make(), device: "phone", cloud: cloud)
        let pad = ProgressStore(folder: folders.make(), device: "pad", cloud: cloud)
        cloud.online = false
        phone.count(try ride(laps: 1, end: Date().addingTimeInterval(-86_400 * 2)))
        pad.count(try ride(laps: 2))
        cloud.online = true
        for store in [phone, pad] {
            let t = store.progress.courses.totals(map: names.map, course: names.course)
            #expect(t.rides == 2, "two rides on two days")
            #expect(t.laps >= 2)
        }
        #expect(phone.progress.courses == pad.progress.courses)
    }

    @Test func iCloudsCopyKeepsTheNewestCoursesWhenItsFull() {
        var log = CourseLog()
        for i in 0..<CourseLog.maxEntries {
            let proof = RideProof(distance: 5_000, duration: 600, laps: 1, samples: RideProof.hash(Data("\(i)".utf8)), at: 1_800_000_000 + Double(i))
            log.apply(ride: CourseRide(map: "velora", course: "c\(i)", version: "0123456789abcdef", laps: 1, metres: 5_000, proof: proof,
                                       date: Date(timeIntervalSince1970: proof.at)))
        }
        var entry = LedgerEntry()
        entry.progress.courses = log
        let data = entry.cloudData()
        let back = data.flatMap(LedgerEntry.unpack)
        #expect((data?.count ?? .max) <= LedgerEntry.cloudBudget)
        let kept = back?.progress.courses.entries.count ?? 0
        #expect(kept > 0 && kept < CourseLog.maxEntries)
        #expect(back?.progress.courses.entries["velora:c\(CourseLog.maxEntries - 1):0123456789abcdef"] != nil, "the newest stays")
        #expect(log.keepingNewest(3).entries.count == 3)
    }

    // MARK: The ledger feed

    @Test func theFeedRecordsEachCourseOnceUntilItChanges() throws {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        store.count(try ride(laps: 1))
        let feed = LedgerFeed(folder: nil)
        feed.log = { store.progress.courses }
        let node = FakeLedger()
        #expect(feed.catchUp(node) == 1)
        #expect(node.ridden.first?.rides == 1)
        #expect(feed.catchUp(node) == 0, "nothing new since")
        store.count(try ride(laps: 2))
        #expect(feed.catchUp(node) == 1)
        #expect(node.ridden.last?.rides == 2 && node.ridden.last?.laps == 3)
        // Another key's outbox (or another network's) has none of them yet.
        #expect(feed.catchUp(FakeLedger(writer: Data(repeating: 9, count: 32))) == 1)
        #expect(feed.catchUp(FakeLedger(network: BikarNetwork.main)) == 1)
    }

    @Test func theMarksLastFromLaunchToLaunch() throws {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        store.count(try ride(laps: 1))
        let folder = folders.make()
        let first = LedgerFeed(folder: folder)
        first.log = { store.progress.courses }
        #expect(first.catchUp(FakeLedger()) == 1)
        let next = LedgerFeed(folder: folder)
        next.log = { store.progress.courses }
        #expect(next.catchUp(FakeLedger()) == 0)
    }

    /// Deleting your rider ID: what the old key signed, waiting in the outbox, goes with it.
    @Test func aDeletedKeysOutboxAndMarksGo() throws {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        store.count(try ride(laps: 1))
        let folder = folders.make(), node = FakeLedger()
        let outbox = ArchiveLog.folder(base: folder, network: node.ledgerNetwork).appendingPathComponent("records.log")
        try FileManager.default.createDirectory(at: outbox.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("signed".utf8).write(to: outbox)
        let feed = LedgerFeed(folder: folder)
        feed.log = { store.progress.courses }
        #expect(feed.catchUp(node) == 1)
        feed.forget(key: node.writer, network: node.ledgerNetwork)
        #expect(!FileManager.default.fileExists(atPath: outbox.path))
        #expect(feed.marks.isEmpty && LedgerFeed(folder: folder).marks.isEmpty)
        #expect(!store.progress.courses.entries.isEmpty, "the rider's own log stays")
    }

    @Test func countMyRidesOffWritesNoRidesButTheLogStillCounts() throws {
        let store = ProgressStore(folder: folders.make(), device: "phone", cloud: nil)
        var counting = false
        let feed = LedgerFeed(folder: nil)
        feed.log = { store.progress.courses }
        feed.counting = { counting }
        store.count(try ride(laps: 1))
        let node = FakeLedger()
        #expect(feed.catchUp(node) == 0 && node.ridden.isEmpty)
        #expect(store.progress.courses.totals(map: names.map, course: names.course).rides == 1, "your own counts still work")
        #expect(CourseCount.of(design, log: store.progress.courses, tally: nil).rides == 1)
        counting = true
        #expect(feed.catchUp(node) == 1)
        // The setting is on unless turned off, and profiles saved before it load with it on.
        #expect(MultiplayerProfile().countsRides)
        let old = try JSONDecoder().decode(MultiplayerProfile.self, from: JSONEncoder().encode(MultiplayerProfile()))
        #expect(old.countRides == nil && old.countsRides)
    }

    @Test func bestLapsKeptFromBeforeAreRecordedOnce() {
        let me = Identity.generate(bits: 0)
        func kept(_ t: Double) -> LapRecord {
            let msg = LapMsg(map: design.id, lapTime: t, at: Date().timeIntervalSince1970, name: "Sam", flag: "GB", category: "C", avgPower: 250)
            return LapRecord(key: me.publicKey.hex, name: "Sam", flag: "GB", category: "C", lapTime: t, at: msg.at,
                             raw: PeerNode.signed(msg, map: 1, identity: me))
        }
        let feed = LedgerFeed(folder: nil)
        let node = FakeLedger(writer: me.publicKey)
        #expect(feed.catchUp(node, bestLaps: [kept(900)]) == 1)
        #expect(node.laps.first?.best == true && node.laps.first?.lapTime == 900)
        #expect(feed.catchUp(node, bestLaps: [kept(900)]) == 0)
        #expect(feed.catchUp(node, bestLaps: [kept(930)]) == 0, "slower than the best recorded")
        #expect(feed.recordedBest(on: design.id, by: node) == 900)
        // One recorded as it was ridden counts as recorded.
        feed.recorded(best: LapMsg(map: design.id, lapTime: 840, at: 0, name: "", flag: "", category: "", avgPower: 0), by: node)
        #expect(feed.catchUp(node, bestLaps: [kept(870)]) == 0)
        #expect(feed.recordedBest(on: design.id, by: node) == 840)
        // A part lap that an older version recorded as a whole one isn't the best: the next real one takes its place.
        let other = FakeLedger(writer: Identity.generate(bits: 0).publicKey)
        feed.recorded(best: LapMsg(map: design.id, lapTime: 100, at: 0, name: "", flag: "", category: "", avgPower: 0), by: other)
        #expect(feed.recordedBest(on: design.id, by: other) == nil)
        #expect(feed.catchUp(other, bestLaps: [kept(900)]) == 1)
        #expect(feed.recordedBest(on: design.id, by: other) == 900)
    }

    // MARK: What a course's card says

    @Test func aCardShowsNothingYourOwnOrYourOwnAndEveryones() {
        let (map, course) = names
        let version = MapLap.of(design).physicsHash
        let none = CourseCount.of(rides: 0, tally: nil)
        #expect(none.isEmpty && none.sentence == nil)

        let own = CourseCount.of(rides: 14, tally: nil)
        #expect(!own.isEmpty && own.riders == nil)
        #expect(own.sentence?.contains("14") == true)

        let tally = CourseTally(map: map, course: course, version: version, riders: 311.6, keys: 400, rides: 2_000, laps: 1_204,
                                metres: 9_000_000, riders30: 40, issued: 1_800_000_000)
        let both = CourseCount.of(rides: 14, tally: tally)
        #expect(both.riders == 312 && both.laps == 1_204)
        let sentence = both.sentence ?? ""
        #expect(sentence.contains("14") && sentence.contains("312"))
        #expect(sentence.range(of: "14")!.lowerBound < sentence.range(of: "312")!.lowerBound, "your own first")

        let theirs = CourseCount.of(rides: 0, tally: tally)
        #expect(!theirs.isEmpty && theirs.sentence?.contains("312") == true && theirs.sentence?.contains("14") == false)

        var few = tally
        few.riders = 0.3
        #expect(CourseCount.of(rides: 0, tally: few).isEmpty, "under half a rider is nobody yet")
    }

    // MARK: Everyone's totals

    private func signedTally(_ t: TallyMsg, by id: Identity) -> Data {
        MeshNode.sign(GossipItem(topic: GameTopic.tally.rawValue, scope: [], channel: 0, body: t.encoded()), identity: id,
                      time: UInt64(Date().timeIntervalSince1970 * 1000))
    }

    @Test func talliesFromTrustedKeysOnlyAndFetchedNowAndThen() {
        let server = Identity.generate(bits: 0), stranger = Identity.generate(bits: 0)
        let tallies = CourseTallies(folder: nil, trust: TallyTrust(maintainers: [server.publicKey.hex]))
        let subject = CourseTallies.subject(design)
        guard case .course(let map, let course, let version) = subject else { Issue.record("a course's subject"); return }
        let t = CourseTally(map: map, course: course, version: version, riders: 42, keys: 50, rides: 300, laps: 700, metres: 1_000_000,
                            riders30: 10, issued: 1_800_000_000)
        tallies.received(signedTally(.course(t), by: stranger))
        #expect(tallies.course(design) == nil, "nobody believes a stranger's totals")
        tallies.received(signedTally(.course(t), by: server))
        #expect(tallies.course(design)?.riders == 42)

        tallies.want([design])
        let now = Date().timeIntervalSince1970
        let slots = tallies.due(now: now)
        #expect(slots == tallies.trust.slots(subject))
        #expect(tallies.due(now: now + 60).isEmpty, "asked for lately")
        #expect(tallies.due(now: now + CourseTallies.refetchAfter).count == slots.count)

        // A key the trust no longer has: its records go.
        tallies.adopt(gallery: nil, keys: [])
        #expect(tallies.course(design) == nil)
    }

    @Test func aMapsTallyCanCarryItsStars() {
        let map = String(repeating: "ab", count: 32)
        let figures = RatingFigures(mean: 4.5, score: 4.2, count: 12, weight: 9.5, stars: [0, 0, 1, 4, 7], rides: 30)
        let tally = MapTally(map: map, courses: 1, riders: 12, keys: 12, rides: 30, laps: 40, metres: 300_000, riders30: 5,
                             ratings: figures, issued: 1_800_000_000)
        let fromTally = MapRatings.summary(gallery: nil, tally: tally, map: map)
        #expect(fromTally?.maps[map]?.mean == 4.5 && fromTally?.issued == 1_800_000_000)
        let older = GalleryRatings(issued: 1_700_000_000, maps: [map: .init(mean: 3, score: 3, count: 2, weight: 2, stars: [0, 0, 2, 0, 0], rides: 2)])
        #expect(MapRatings.summary(gallery: older, tally: tally, map: map)?.maps[map]?.mean == 4.5, "the later count wins")
        let newer = GalleryRatings(issued: 1_900_000_000, maps: older.maps)
        #expect(MapRatings.summary(gallery: newer, tally: tally, map: map)?.maps[map]?.mean == 3)
        #expect(MapRatings.summary(gallery: older, tally: nil, map: map) == older)
    }

    // MARK: Ratings given offline

    @Test func aRatingGivenOfflineIsSignedAgainWhenTheNodeStarts() throws {
        let me = Identity.generate()
        let mapID = String(repeating: "cd", count: 32)
        let ratings = MapRatings(folder: folders.make())
        ratings.ownKey = me.publicKey
        let proof = RideProof(distance: 8_000, duration: 1_200, laps: 1, samples: RideProof.hash(Data("s".utf8)), at: Date().timeIntervalSince1970 - 600)
        ratings.offer = MapRatings.Offer(ride: UUID(), mapID: mapID, route: "loop", mapName: "Loop", proof: proof)
        let first = try #require(ratings.rate(4, identity: me))
        #expect(ratings.unsent == [mapID])

        var published: [RatingMsg] = []
        ratings.sendUnsent { m in
            published.append(m)
            return PeerNode.signed(m, identity: me, at: Date().addingTimeInterval(1))
        }
        #expect(published.map(\.stars) == [4] && ratings.unsent.isEmpty)
        let held = try #require(ratings.book.rating(by: me.publicKey, map: mapID))
        #expect(held.raw != first, "the node's new signature replaces the first")

        // Given while the node runs: signed and sent by it there and then, nothing left to send.
        let online = MapRatings(folder: folders.make())
        online.ownKey = me.publicKey
        online.offer = MapRatings.Offer(ride: UUID(), mapID: mapID, route: "loop", mapName: "Loop", proof: proof)
        var sent = 0
        online.rate(5, identity: me) { m in
            sent += 1
            return PeerNode.signed(m, identity: me)
        }
        #expect(sent == 1 && online.unsent.isEmpty)
    }
}
